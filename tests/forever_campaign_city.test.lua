-- 3.0.0: a city's leader slain during its siege: a step of the line, back to the middle front. A raid
-- without any guild tells it; forty witnesses, each with his own second, send a few messages and end on
-- one register and one map; heard late or twice it changes nothing more; outside the siege, nothing.
-- Real Core, Fronts, Campaign, Zones, CityBosses, Sync, SyncAux.
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
local L = Overlord.L
setmetatable(L, { __index = function(_, key) return tostring(key) end })
for _, n in ipairs({ "UnitIsDead", "UnitIsDeadOrGhost", "UnitIsGhost" }) do _G[n] = function() return false end end
FACTION_ALLIANCE, FACTION_HORDE = "Alliance", "Horde"
Overlord.PlayerFaction = "Horde"
local WEEK, HOUR = 604800, 3600
local START = 1578384000 + 365 * WEEK + 20 * HOUR
local wall, clock = START + 30, 1000
Overlord.GetCurrentCampaignStartTs = function() return START end
Overlord.IsCampaignWeekGuessed = function() return false end
Overlord.ServerNow = function() return wall end
function GetTime() return clock end
function time() return wall end
function GetServerTime() return wall end
date = date or os.date
local timers, who = {}, 0
C_Timer = { After = function(delay, fn) timers[#timers + 1] = { at = clock + delay, fn = fn, who = who, n = #timers } end,
    NewTimer = function() return { Cancel = function() end } end,
    NewTicker = function() return { Cancel = function() end } end }
C_Map.GetMapInfo = function(id) return { mapID = id, name = "map" .. id, mapType = 3, parentMapID = 0 } end
for _, f in ipairs({ "Fronts.lua", "Campaign.lua", "Zones.lua", "ZoneCaptureLease.lua", "Outpost.lua",
    "SideBoards.lua", "CityBosses.lua" }) do assert(loadfile(f))() end
local C, F, Z, CB, sync = Overlord.Campaign, Overlord.Fronts, Overlord.Zones, Overlord.CityBosses, Overlord.Sync
F.CAMPAIGN = true
Overlord.CheckCampaignTurn = function() CB:RecallDeaths() end
Overlord.InstanceSuspended = false
sync.GetMapPeerFaction = function() return "Horde" end
local outbox = {}
Overlord.PrintRaidWarning = function() end
Overlord.PrintNotification = function() end
for _, name in ipairs({ "SendToGroup", "SendToChannel", "SendToBNetFriends", "BroadcastToRelay" }) do
    sync[name] = function(_, kind, data)
        if name == "BroadcastToRelay" and kind == "TV" then outbox[#outbox + 1] = { from = who, data = data } end
        return true
    end
end
Overlord.GetLocalGuildIdentity = function() return "" end -- a raid without any guild
GetGuildInfo = function() return nil end
IsInRaid = function() return true end
IsInGroup = IsInRaid
UnitExists = function() return false end
local raidIndex = 1
UnitInRaid = function() return raidIndex end
-- The relay, for the guild lists (BC): taken, nothing else.
Overlord.Relay = { Send = function() return true end, Broadcast = function() return 1 end, IsEnabled = function() return true end, IsTargetedDispatch = function() return false end }
UIErrorsFrame = { AddMessage = function() end }
for _, front in pairs(F.Registry) do for _, z in ipairs(front.zones) do z.name = z.name or z.id end end
Z:ApplyFactionConfig("Horde")

local BOLVAR, MAGNI, MEKKA, SYLVANAS = 1748, 2784, 7937, 10181
assert(CB.byId[MAGNI].main and not CB.byId[MEKKA].main, "fixture")

-- The Horde wins Arathi, Loch Modan and Dun Morogh: Ironforge is besieged.
local steps, r = {}, nil
for i, frontId in ipairs({ "arathi", "loch_modan", "dun_morogh" }) do
    r = assert(C:StepFrom("EK", r, frontId, "Horde", START + 2 * i * HOUR, false))
    steps[i] = r
end
local from, to = r.ts, r.ts + C.SIEGE_SEC
wall = from + 10

-- One client: its own saved table and what CityBosses keeps in memory.
local function client()
    local session = {}
    for key, value in pairs(CB.session) do if type(value) == "table" then session[key] = {} end end
    return { db = { config = {} }, session = session }
end
local function wear(c, index)
    if c.worn then return end
    OverlordDB, who, raidIndex = c.db, index, index
    CB.session, CB._fold, CB.checked, CB.paintDue = c.session, nil, nil, nil
end
local function onClient(c, index, fn)
    wear(c, index)
    fn()
end
local function besieged(c, index)
    onClient(c, index, function() assert(C:Hear("EK", C:Encode(steps[#steps], true)) == "ahead") end)
end
local function mapOf()
    local out = { C:Pair(), tostring(C:Key("EK")), tostring(C:Key("K")) }
    for _, id in ipairs(F.Order) do
        for _, z in ipairs(F:GetFront(id).zones) do
            out[#out + 1] = tostring(z.owner) .. tostring(z.status) .. tostring(z.capturedTime) .. tostring(z.updatedAt)
        end
    end
    return table.concat(out, " ")
end
local function wipeSaid() outbox, timers = {}, {} end
-- (The 4th character of a register: y or z, a leader slain.)
local function isFall(text) return text:match("^E%w%w%w[s-w]%w+:") ~= nil end

-- 1. Forty of a guildless raid see Magni die. Every message reaches the others a second later.
do
    wipeSaid()
    local raid = {}
    for i = 1, 40 do raid[i] = client(); besieged(raid[i], i) end
    wall = from + 600
    -- (Each client dates the death with its own clock: three seconds apart here.)
    for i = 1, 40 do
        wall = from + 600 + i % 3
        onClient(raid[i], i, function() CB:OnFall(MAGNI) end)
    end
    wall = from + 602
    local inFlight, sentCount = {}, 0
    local function collect()
        for _, m in ipairs(outbox) do
            if isFall(m.data) then inFlight[#inFlight + 1] = { at = clock + 1, from = m.from, data = m.data }; sentCount = sentCount + 1 end
        end
        outbox = {}
    end
    collect()
    local stop = clock + 120
    while clock < stop do
        clock, wall = clock + 0.5, wall + 0.5
        for i = #inFlight, 1, -1 do
            local m = inFlight[i]
            if m.at <= clock then
                table.remove(inFlight, i)
                for other = 1, 40 do
                    if other ~= m.from then
                        onClient(raid[other], other, function() sync:OnReceiveTotalVictory(m.data, "Raid Mate", "BETA") end)
                    end
                end
            end
        end
        local due, rest = {}, {}
        for _, t in ipairs(timers) do
            if t.at <= clock then due[#due + 1] = t else rest[#rest + 1] = t end
        end
        timers = rest
        for _, t in ipairs(due) do onClient(raid[t.who], t.who, t.fn) end
        collect()
    end
    assert(sentCount >= 2, "a guildless raid did not tell the kill, or only once: " .. sentCount)
    assert(sentCount <= 12, "forty witnesses sent " .. sentCount .. " messages")
    local many, map = {}, nil
    for i = 1, 40 do many[i] = "Guild " .. i end
    for i = 1, 40 do
        onClient(raid[i], i, function()
            for _, piece in ipairs(CB:Pieces({ boss = MAGNI, ts = wall - 1, names = (function() local set = {} for _, n in ipairs(many) do set[n] = 1 end return set end)() })) do
                CB:OnReceive("BC", "2:" .. Overlord.SideBoards.Pool() .. ":" .. piece, "Raid Mate", "BETA")
            end
            assert(#CB:Fold().list == 1 and #CB:Fold().list[1].names == 40, "client " .. i .. " lacks guilds")
            local city, ts = C:FallenCity("EK")
            assert(city == 1455 and ts == from + 600, "client " .. i .. " holds another fall: " .. tostring(ts))
            map = map or mapOf()
            assert(mapOf() == map, "another map at client " .. i)
            assert(C:State("EK").city == nil and C:State("EK").front == "arathi", "the siege goes on after the fall")
        end)
    end
end

-- 2. The text on the wire: the register, its 4th character, no guild, no count.
local function tellIt(ts)
    local teller = client()
    besieged(teller, 1)
    wipeSaid()
    local text
    onClient(teller, 1, function()
        sync:BroadcastStep("EK", assert(C:Fall("EK", ts)))
        text = outbox[1] and outbox[1].data
    end)
    wipeSaid()
    return text
end
wall = from + 600
local fallen = tellIt(wall)
assert(fallen and isFall(fallen) and not fallen:find("Guild"), "the text of the fall: " .. tostring(fallen))

-- Five raids see him die, each with its own second: one fact for the guilds that pass it on.
do
    assert(loadfile("SyncGuild.lua"))()
    local lane, key = Overlord.GuildLane, nil
    for i = 0, 4 do
        wall = math.floor(from / 900) * 900 + 900 + i * 7
        local k, seconds = lane:CoverKey({ kind = "TV", payload = tellIt(wall), path = { "Raid Mate" } })
        assert(k and seconds == lane.FALL_COVER_SEC and (key == nil or k == key), "raid " .. i .. ": " .. tostring(k))
        key = k
    end
end

-- 3. Heard late, by a client that had not heard of the siege: the step, the map of the others, no answer.
for _, late in ipairs({ 30, 900, 3 * HOUR }) do
    local behind = client()
    onClient(behind, 1, function()
        wall = from + 600 + late
        wipeSaid()
        for _ = 1, 2 do
            sync:OnReceiveTotalVictory(fallen, "Some Ally", "CHANNEL")
            assert(C:Get("EK") and C:Get("EK").ts == from + 600 and C:FallenCity("EK") == 1455, "the fall taught no step")
            assert(C:State("EK").front == "arathi" and C:State("EK").openedAt == from + 600)
            assert(#outbox == 0, "a listener answered")
        end
    end)
end
-- He who still holds the siege after its hour (the city held out: one front back) takes the fall when it comes.
do
    local one = client()
    besieged(one, 1)
    onClient(one, 1, function()
        wall = to + 60
        assert(C:State("EK").front == "loch_modan", "the city held out")
        sync:OnReceiveTotalVictory(fallen, "Some Ally", "CHANNEL")
        assert(C:State("EK").front == "arathi" and C:FallenCity("EK") == 1455, "two fronts for two clients")
    end)
end

-- 4. Outside the siege, or not the leader of the besieged city: nothing at all.
do
    local one = client()
    besieged(one, 1)
    onClient(one, 1, function()
        wall = to + 30
        wipeSaid()
        local map = mapOf()
        for _, ts in ipairs({ to, to + 20, from - 1 }) do assert(not C:Fall("EK", ts), "a kill outside the siege") end
        assert(not C:Fall("K", from + 60), "another continent")
        for _, id in ipairs({ MEKKA, BOLVAR }) do
            assert(not CB:TellFallen(CB.byId[id], from + 60), "not the leader of the besieged city")
        end
        assert(mapOf() == map and not C:FallenCity("EK"))
        -- The last second of the siege, heard after it ended: it counts.
        assert(C:Fall("EK", to - 1) and C:FallenCity("EK") == 1455, "a kill at the last second is lost")
    end)
    -- A kill made now that the siege is over (the register is still that step).
    local two = client()
    wall = from + 10
    besieged(two, 1)
    onClient(two, 1, function()
        wall = to + 100
        wipeSaid()
        CB:OnFall(MAGNI)
        for _, t in ipairs(timers) do if t.at <= clock + 60 then t.fn() end end
        for _, m in ipairs(outbox) do assert(not isFall(m.data), "a kill after the siege was told as the city's") end
        assert(not C:FallenCity("EK"))
    end)
    -- No siege at all, and our own leader during theirs.
    local three = client()
    onClient(three, 1, function()
        wall = START + 100
        wipeSaid()
        CB:OnFall(MAGNI)
        CB:OnFall(SYLVANAS)
        for _, t in ipairs(timers) do if t.at <= clock + 60 then t.fn() end end
        for _, m in ipairs(outbox) do assert(not isFall(m.data), "told without a siege") end
        assert(C:Get("EK") == nil)
    end)
    -- A second kill within the quarter of an hour of an earlier one still takes the siege.
    local four = client()
    wall = from + 10
    besieged(four, 1)
    onClient(four, 1, function()
        wall = from + 60
        wipeSaid()
        CB:OnReceive("BC", "2:" .. Overlord.SideBoards.Pool() .. ":" .. MAGNI .. ":" .. from - 300 .. ":0:Before It", "Some Ally", "BETA")
        assert(not C:FallenCity("EK"), "slain before the siege, taken as in it")
        CB:OnFall(MAGNI)
        assert(C:FallenCity("EK") == 1455, "a kill of the same quarter of an hour hid the fall of the city")
        local told
        for _, t in ipairs(timers) do if t.at <= clock + 10 then t.fn() end end
        for _, m in ipairs(outbox) do told = told or isFall(m.data) end
        assert(told, "and nobody is told")
    end)
end
-- 6. The same fall on a line corrected later (the last front taken on two layers) is said once; a witness who
-- reloaded makes it again; a city that held out is another fight than the same step slain.
do
    local five = client()
    wall = from + 10
    besieged(five, 1)
    onClient(five, 1, function()
        local function said()
            local kinds = {}
            for _ = 1, 9 do local kind = C:TakeNews("EK") if not kind then break end kinds[#kinds + 1] = kind end
            return table.concat(kinds, ",")
        end
        assert(said() == "won", "fixture")
        wall = from + 600
        CB:OnFall(MAGNI)
        assert(C:FallenCity("EK") == 1455 and said() == "fallen", "the fall is not said")
        local won = steps[#steps]
        local other = C:StepFrom("EK", steps[#steps - 1], "dun_morogh", "Horde", won.ts + 1, true)
        assert(C:Hear("EK", C:Encode(other, true)) == "ahead" and C:SiegeOf("EK") == 1455, "fixture: the corrected win")
        said()
        for key, value in pairs(CB.session) do if type(value) == "table" then CB.session[key] = {} end end -- (a /reload)
        CB:RecallDeaths()
        assert(C:FallenCity("EK") == 1455, "a witness who reloaded does not mend the line")
        assert(said() == "", "the same fall is told twice")
        local held, slain = C:StateOf("EK", won, to + 1), C:StateOf("EK", C:Get("EK"), to + 1)
        assert(held.held and not slain.held and held.n == slain.n, "held out and slain are the same fight")
        -- No city can fall before its third front.
        assert(not C:Valid("EK", { k = 0, n = 3, o = 29, ts = START + 5 * HOUR }) and C:Valid("EK", { k = 0, n = 4, o = 29, ts = START + 9 * HOUR }))
    end)
end
-- 7. A point being taken, heard from afar or held here: the same defender for everybody, in every score.
do
    local zone = F:GetZone("loch_the_loch")
    local keep = {}
    for k, v in pairs(zone) do keep[k] = v end
    zone.status, zone.owner, zone.previousOwner, zone.holdAuthorityLocal = "in_progress", "Horde", nil, nil
    zone._remoteCaptureLease = { base = { status = "captured", owner = "Alliance" } }
    assert(Z:GetInterruptedCaptureRevertOwner(zone) == "Alliance" and Z:GetPointSide(zone) == "Alliance",
        "seen from afar, a point of the Alliance is taken from nobody")
    zone._remoteCaptureLease.base.owner = nil
    zone.previousOwner = "Horde" -- (a second start heard over the first)
    assert(Z:GetPointSide(zone) == nil, "a neutral point counts for its attacker")
    zone._remoteCaptureLease, zone.holdAuthorityLocal, zone.previousOwner = nil, true, "Alliance"
    assert(Z:GetPointSide(zone) == "Alliance")
    zone.status, zone.owner = "captured", "Horde"
    assert(Z:GetPointSide(zone) == "Horde")
    for k in pairs(zone) do zone[k] = nil end
    for k, v in pairs(keep) do zone[k] = v end
end
print("Forever campaign city: guildless raid, forty witnesses, one register and one map, late and outside the siege OK")
