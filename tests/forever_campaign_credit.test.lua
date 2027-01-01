-- 3.0.0: credits depend on the week and the evidence, never on the line. The capture and the
-- victory in either order give one state; the same point taken again in a later opening counts
-- again; a front emptied by the turn gives nobody anything; the captures of a closing front,
-- the capital among them, stay in Recent activity and in the battle report.
-- Real Core (the turn), Fronts, Campaign, Zones, Sync, SyncAux, Leaderboard, FrontActivity,
-- BattleReport.
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
setmetatable(Overlord.L, { __index = function(_, key) return tostring(key) end })
Overlord.PlayerFaction = "Alliance"
for _, n in ipairs({ "UnitIsDead", "UnitIsDeadOrGhost", "UnitIsGhost" }) do _G[n] = function() return false end end
local WEEK, HOUR = 604800, 3600
local START = 1578384000 + 365 * WEEK + 20 * HOUR
local wall, clock = START + 2 * HOUR, 1000
Overlord.GetCurrentCampaignStartTs = function() return START end
Overlord.IsCampaignWeekGuessed = function() return false end
Overlord.ServerNow = function() return wall end
function GetTime() return clock end
function time() return wall end
function GetServerTime() return wall end
date = date or os.date
for _, file in ipairs({ "Fronts.lua", "Campaign.lua", "Leaderboard.lua", "Zones.lua", "ZoneCaptureLease.lua",
    "Outpost.lua", "FrontActivity.lua", "BattleReport.lua" }) do assert(loadfile(file))() end
local fronts, zones, sync, lb, C = Overlord.Fronts, Overlord.Zones, Overlord.Sync, Overlord.Leaderboard, Overlord.Campaign
local FA, BR = Overlord.FrontActivity, Overlord.BattleReport
fronts.CAMPAIGN = true
OverlordDB.zones, OverlordDB.frontVictories, OverlordDB.frontTruceResetEpoch = {}, {}, {}
OverlordDB.lastResetTimestamp, OverlordDB.pointHolders, OverlordDB.pointTakes = START, {}, nil
OverlordDB.campaignLine, OverlordDB.lastCampaignStats = nil, nil
OverlordCharDB = { battles = { list = {} } }
lb.GetCurrentCampaignStart = function() return START end
lb.EnsureWritableCampaignBucket = function() return true end
fronts:Activate("arathi")
zones:ApplyFactionConfig("Alliance")
Overlord:RestoreZoneState()
Overlord.PrintNotification, Overlord.PrintRaidWarning = function() end, function() end
Overlord.SaveState, Overlord.MarkDirty = function() end, function() end
Overlord.CheckWeeklyReset, Overlord.CheckActiveFrontZone = function() end, function() end
Overlord.RefreshCaptureSyncGameplayAvailability = function() end
Overlord.UI = setmetatable({}, { __index = function() return function() end end })
Overlord._deferredModuleInitDone, Overlord.InstanceSuspended = true, false
local timers = {}
C_Timer.After = function(delay, fn) timers[#timers + 1] = { delay, fn } end
C_Timer.NewTimer = function() return { Cancel = function() end } end
for _, front in pairs(fronts.Registry) do
    for _, zone in ipairs(front.zones) do zone.name, zone._loginSyncUnconfirmed = zone.name or zone.id, nil end
end
if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived(true) end
Overlord.WaitingForSync = nil
C_ChatInfo = C_ChatInfo or { SendAddonMessage = function() return 0 end }
securecall = securecall or function(f, ...) return f(...) end
sync.GetChannelId = function() return 5 end
sync.CanCreditDirectCapture = function() return true end

local function count(who) return lb:GetMaxCapturesForDedupName(who) end
local function points(frontId)
    local front, out = fronts:GetFront(frontId), {}
    for _, z in ipairs(front.zones) do
        if z.id ~= front.allianceCapitalId and z.id ~= front.hordeCapitalId then out[#out + 1] = z end
    end
    return out
end
local function text(zoneId, owner, who, ts, token)
    local capital = (select(1, fronts:GetZone(zoneId))).isCapital
    return table.concat({ zoneId, who .. "|WARRIOR", owner, ts, "w" .. ts .. zoneId, "Player-1-0000ABCD",
        capital and 480 or 120, "Some Guild" }, ":") .. ":~f" .. sync:GetFrontMark(zoneId) .. token
end
local function hear(zoneId, owner, who, ts, token)
    wall, clock = math.max(wall, ts + 1), clock + 60
    sync:OnReceiveCapture(text(zoneId, owner, who, ts, token or string.rep("0", 9)), who)
end
-- A client that has heard nothing of the week yet.
local function fresh(at)
    OverlordDB.campaignLine, OverlordDB.lastCampaignStats = nil, nil
    OverlordDB.pointHolders, OverlordDB.pointTakes = {}, nil
    wall, clock, timers = at, clock + 100000, {}
    local priv = sync:GetPriv()
    priv.victoryNews, priv.victoryHeard, priv.captureDedup, priv.captureDedupCount = nil, nil, {}, 0
    for _, front in pairs(fronts.Registry) do
        for _, z in ipairs(front.zones) do
            local home = z.id == front.allianceCapitalId and "Alliance" or z.id == front.hordeCapitalId and "Horde" or nil
            z.owner, z.capturedTime, z.updatedAt = home, home and START or nil, home and START or 0
            z.status = home == "Alliance" and "captured" or "locked"
        end
    end
    Overlord:CheckCampaignTurn()
end
local function snapshot()
    local out = {}
    for _, id in ipairs(fronts.Order) do
        for _, z in ipairs(fronts:GetFront(id).zones) do
            if z.owner then out[#out + 1] = z.id .. "=" .. z.owner .. "@" .. tostring(z.capturedTime) end
        end
    end
    return table.concat(out, " ")
end

local arathi = fronts:GetFront("arathi")
local T = START + 3 * HOUR
fresh(T - HOUR)
local step = assert(C:StepFrom("EK", nil, "arathi", "Horde", T, false))
local token = C:Encode(step)
local tv = "E" .. C:Encode(step, true) .. ":12:34:~f" .. sync:GetFrontMark(arathi.allianceCapitalId) .. token

-- 1. A point, the capital and the victory in every order: one register, one map, the same totals.
do
    local point = points("arathi")[1]
    local messages = {
        point = function(suffix) hear(point.id, "Horde", "Point " .. suffix, T - 200, string.rep("0", 9)) end,
        capital = function(suffix) hear(arathi.allianceCapitalId, "Horde", "Capital " .. suffix, T, token) end,
        victory = function() wall, clock = math.max(wall, T + 2), clock + 60 sync:OnReceiveTotalVictory(tv, "Some Ally", "CHANNEL") end,
    }
    local first
    for i, order in ipairs({ { "point", "capital", "victory" }, { "point", "victory", "capital" },
        { "capital", "point", "victory" }, { "capital", "victory", "point" },
        { "victory", "point", "capital" }, { "victory", "capital", "point" } }) do
        fresh(T - 100)
        local suffix = "Order" .. string.char(96 + i)
        for _, name in ipairs(order) do messages[name](suffix) end
        for _, name in ipairs(order) do messages[name](suffix) end -- (the repeats)
        local what = table.concat(order, ", ")
        local a, h = C:Counts()
        local got = table.concat({ C:Pair(), a, h, count("Point " .. suffix), count("Capital " .. suffix), snapshot() }, "|")
        assert(C:Get("EK") and C:Get("EK").ts == T, what .. ": the line did not move")
        assert(count("Point " .. suffix) == 1, what .. ": the point counts " .. count("Point " .. suffix))
        assert(count("Capital " .. suffix) == 1, what .. ": the capital counts " .. count("Capital " .. suffix))
        assert(not got:find(point.id .. "=", 1, true), what .. ": a point of the closed front stayed on the map")
        assert((select(1, fronts:GetZone(arathi.allianceCapitalId))).owner == "Alliance", what .. ": a capital is shown fallen")
        local holder = OverlordDB.pointHolders[arathi.allianceCapitalId]
        assert(holder and holder.name == "Capital " .. suffix, what .. ": the taker of the capital is not known")
        first = first or got:gsub("Order%l", "")
        assert(got:gsub("Order%l", "") == first, what .. ": " .. got .. " ~= " .. first)
    end
end

-- 2. The same player, the same point, in two openings of its front: two captures. Said again in
-- one opening (a repeat, a map): one.
do
    fresh(START + 2 * HOUR)
    local point = points("arathi")[1]
    hear(point.id, "Horde", "Twice Taker", START + 2 * HOUR)
    hear(point.id, "Horde", "Twice Taker", START + 2 * HOUR)
    assert(count("Twice Taker") == 1, "the first opening: " .. count("Twice Taker"))
    -- The Horde takes Arathi, the Alliance takes Loch Modan back: Arathi opens again.
    local first = assert(C:StepFrom("EK", nil, "arathi", "Horde", START + 3 * HOUR, false))
    wall = first.ts + 2
    assert(C:Hear("EK", C:Encode(first, true)) == "ahead")
    assert(count("Twice Taker") == 1, "the turn changed a total")
    local second = assert(C:StepFrom("EK", first, "loch_modan", "Alliance", START + 5 * HOUR, false))
    wall = second.ts + 2
    assert(C:Hear("EK", C:Encode(second, true)) == "ahead")
    local state = C:State("EK")
    assert(state.front == "arathi" and state.openedAt == second.ts and point.owner == nil, "arathi did not open again, empty")
    -- (A map still naming the first take gives nothing.)
    OverlordDB.pointHolders[point.id] = { owner = "Horde", at = START + 2 * HOUR, name = "Twice Taker" }
    lb:NoteKnownTake(point.id)
    assert(count("Twice Taker") == 1, "the take of the first opening counted again")
    -- Taken again, known by the map alone.
    OverlordDB.pointHolders[point.id] = { owner = "Horde", at = second.ts + 300, name = "Twice Taker" }
    wall = second.ts + 400
    assert(lb:NoteKnownTake(point.id), "the same point in a later opening is refused")
    assert(count("Twice Taker") == 2, "two openings: " .. count("Twice Taker"))
    OverlordDB.pointHolders[point.id] = { owner = "Horde", at = second.ts + 350, name = "Twice Taker" }
    assert(not lb:NoteKnownTake(point.id) and count("Twice Taker") == 2, "said again in one opening")
    -- And live.
    local other = points("arathi")[2]
    fresh(START + 2 * HOUR)
    hear(other.id, "Horde", "Live Taker", START + 2 * HOUR)
    wall = first.ts + 2
    C:Hear("EK", C:Encode(first, true))
    wall = second.ts + 2
    C:Hear("EK", C:Encode(second, true))
    hear(other.id, "Horde", "Live Taker", second.ts + 300, C:Encode(second))
    assert(other.owner == "Horde" and count("Live Taker") == 2, "live in a later opening: " .. count("Live Taker"))
end

-- 3. What the turn empties is nobody's capture.
do
    fresh(START + 2 * HOUR)
    hear(points("arathi")[1].id, "Horde", "Only Taker", START + 2 * HOUR)
    local before = {}
    for name, n in pairs(lb.captureCount) do before[name] = n end
    local first = assert(C:StepFrom("EK", nil, "arathi", "Horde", START + 3 * HOUR, false))
    wall = first.ts + 2
    C:Hear("EK", C:Encode(first, true))
    lb:RaiseAllKnownCaptures()
    for _, front in pairs(fronts.Registry) do
        for _, z in ipairs(front.zones) do lb:NoteKnownTake(z.id) end
    end
    for name, n in pairs(lb.captureCount) do assert(n == (before[name] or 0), "a wipe gave " .. name .. " " .. n) end
    assert(count("Only Taker") == 1)
end

-- 4. A front closed here: the capture counts for its taker and changes nothing on the map.
do
    fresh(START + 2 * HOUR)
    local first = assert(C:StepFrom("EK", nil, "arathi", "Horde", START + 3 * HOUR, false))
    wall = first.ts + 2
    C:Hear("EK", C:Encode(first, true))
    local late = points("arathi")[3]
    hear(late.id, "Horde", "Late Taker", first.ts - 300)
    assert(late.owner == nil and count("Late Taker") == 1, "late capture: " .. count("Late Taker"))
    -- (Dated before the opening of the front now open: counted, not painted.)
    local early = points("loch_modan")[1]
    hear(early.id, "Horde", "Early Taker", first.ts - 900, C:Encode(first))
    assert(early.owner == nil and count("Early Taker") == 1, "capture from before the opening: " .. count("Early Taker"))
    -- The final state of a zone, then the capture itself: once.
    local other = points("arathi")[4]
    local ts = first.ts - 40
    clock = clock + 60
    sync:OnReceiveZoneState(table.concat({ other.id, "captured", 0, 0, "H", ts, 0, 120, "Final Taker", "", "w" .. ts .. other.id,
        "Player-1-0000ABCD", 120 }, ":") .. ":~f" .. sync:GetFrontMark(other.id) .. string.rep("0", 9), "Final Taker", "CHANNEL")
    assert(other.owner == nil, "the final state of a closed front is painted")
    hear(other.id, "Horde", "Final Taker", ts)
    assert(count("Final Taker") == 1, "final state and capture: " .. count("Final Taker"))
end

-- 5. Recent activity and the battle report keep a closing front: its points and its capital.
do
    fresh(START + 2 * HOUR)
    FA:ResetForCampaign()
    local at = START + 4 * HOUR
    wall = at
    local p = points("arathi")
    for i, ts in ipairs({ at - 200, at - 100 }) do
        p[i].owner, p[i].capturedTime, p[i].updatedAt, p[i].status = "Horde", ts, ts, "captured"
    end
    OverlordCharDB = { battles = { list = {}, open = { key = "arathi", start = at - 300, last = at - 150, takesAt = at - 160,
        hk = 9, blows = 0, deaths = 0, victims = {}, killers = {}, allies = {}, spots = {}, count = 0 } } }
    local win = assert(C:StepFrom("EK", nil, "arathi", "Horde", at, false))
    assert(C:Hear("EK", C:Encode(win, true)) == "ahead")
    assert(p[1].owner == nil and p[2].owner == nil, "the turn left the points")
    assert(FA:GetRecentCaptureCount("arathi") == 3, "recent captures of the closed front: " .. FA:GetRecentCaptureCount("arathi"))
    local takes = OverlordCharDB.battles.open and OverlordCharDB.battles.open.takes or BR:List()[1].taken
    assert(#takes == 3, "the battle report holds " .. #takes .. " takes")
    local capital
    for _, take in ipairs(takes) do
        if take.zone == arathi.allianceCapitalId and take.at == at and take.faction == "Horde" then capital = true end
    end
    assert(capital, "the capital is not in the battle report")
    -- A second turn of the same front a moment later does not double them, and they age out.
    Overlord.FrontActivity:KeepClosing("arathi")
    assert(FA:GetRecentCaptureCount("arathi") == 3, "kept twice")
    wall = at + 400
    assert(FA:GetRecentCaptureCount("arathi") == 0, "never aged out")
end
print("Forever campaign credit: any order, two openings, wipes, closed fronts, recent activity and battle report OK")
