-- The moving front: how two clients come back to one line and one map. An answer without map pages
-- still carries the step, the same map is read again once the step it needed is taken, a late map
-- never takes the advanced one back; and on the relay, the late client pulls and the advanced one
-- does not, equal maps at another step are not equal, a front just opened is not asked for.
local T = assert(loadfile("tests/campaign_prelude.lua"))()
local turn = Overlord.CheckCampaignTurn -- (the real one, for the exchange of maps)
local fronts, C, zones, sync = T.fronts, T.C, T.zones, T.sync
local START, HOUR = T.START, T.HOUR
Overlord.CheckCampaignTurn = function() end
Overlord._deferredModuleInitDone = true
sync.GetChannelId = function() return 5 end

local made = START + 5000
T.at(made + 500)
local step = T.step("EK", nil, "Horde", made, true) -- arathi taken by the Horde: loch_modan opens
local full, token = C:Encode(step, true), C:Encode(step)
local ZEROS = "000000000"

-- 1. The answer to a request: the step first, also when the asker already holds our map.
do
    T.blank()
    assert(C:Hear("EK", full) == "ahead")
    T.take(T.point("loch_modan"), "Horde", made + 20)
    local said, tickers = {}, {}
    local realTicker, realRelay = C_Timer.NewTicker, Overlord.Relay
    C_Timer.NewTicker = function(_, run)
        local ticker = { run = run, Cancel = function(self) self.off = true end }
        tickers[#tickers + 1] = ticker
        return ticker
    end
    sync.SendWhisper = function(_, kind, data) said[#said + 1] = { kind, data } return true end
    local held
    Overlord.Relay = setmetatable({
        IsDispatching = function() return true end,
        IsTargetedDispatch = function() return true end,
        context = { hops = 0, session = "s1", transport = "WHISPER" }, stats = {},
        PeerHoldsOurMap = function() return held end,
    }, { __index = function() return function() end end })
    local function run()
        for _ = 1, 400 do
            T.go(1)
            for _, ticker in ipairs(tickers) do if not ticker.off then ticker.run() end end
        end
    end
    local function answer(asker, saidEK)
        said = {}
        T.go(500)
        sync:GetPriv().pendingDirectSR, sync:GetPriv().pendingDirectSRCount = {}, 0
        sync:OnSyncRequest(asker, "Alliance:3.0.1~5:2=" .. saidEK .. ":2=" .. ZEROS .. "::T", "BETA")
        run()
        local count = {}
        for i, row in ipairs(said) do count[row[1]] = (count[row[1]] or 0) + 1; count["first" .. row[1]] = count["first" .. row[1]] or i end
        return count
    end
    Overlord.Version = "3.0.1"
    held = true
    local got = answer("Held Map", ZEROS)
    assert(got.TV == 1 and got.firstTV == 1, "a held map: the step is not first in the answer (TV " .. tostring(got.TV) .. ")")
    assert(not got.ZA, "fixture: the map pages went to one who holds it")
    held = false
    got = answer("Blank Asker", ZEROS)
    assert(got.TV == 1 and got.ZA and got.firstTV < got.firstZA, "the step does not go before the map")
    held = true
    got = answer("Up To Date", full)
    assert(not got.TV, "a step said to one who holds it")
    got = answer("Short Only", token)
    assert(got.TV == 1, "one who lacks the story is not given it")
    C_Timer.NewTicker, Overlord.Relay = realTicker, realRelay
end

-- 2. A map read with a step we could not take yet, then the same map within 30 s, once it can be.
do
    T.blank()
    assert(C:Hear("EK", full) == "ahead")
    local point = T.point("loch_modan")
    T.take(point, "Horde", made + 20)
    local front = fronts:GetFront("loch_modan").zones
    local first = sync:BuildZoneAllSnapshotPages(front, "D")
    local second = sync:BuildZoneAllSnapshotPages(front, "D")
    assert(first[1]:find("=" .. full .. ".", 1, true), "a map of whole fronts says no step: " .. first[1])
    T.blank()
    sync._lastAcceptedZaPayload = nil
    local right = T.wall
    T.wall = made - 90 -- (our clock is 90 s behind the step: it is "dated ahead")
    for _, page in ipairs(first) do sync:OnReceiveZoneAll(page, "Map Giver") end
    assert(C:Get("EK") == nil and point.owner == nil, "fixture: taken before its time")
    T.wall = right
    T.go(5)
    for _, page in ipairs(second) do sync:OnReceiveZoneAll(page, "Other Giver") end
    assert(C:Get("EK") and C:Get("EK").ts == made, "the second copy taught no step")
    assert(point.owner == "Horde", "the same map, read again after the step, was skipped as identical")
end

-- 3. The advanced and the late client exchange their whole maps: one line, one map.
do
    local function snapshot()
        local map = {}
        for _, zone in ipairs(T.allZones()) do
            map[zone.id] = { zone.owner, zone.status, zone.capturedTime }
        end
        return map
    end
    local function same(a, b, label)
        for id, row in pairs(a) do
            assert(row[1] == b[id][1] and (row[1] == nil or row[3] == b[id][3]), label .. ": " .. id .. " is "
                .. tostring(b[id][1]) .. " at " .. tostring(b[id][3]) .. ", not " .. tostring(row[1]) .. " at " .. tostring(row[3]))
        end
    end
    local function pages()
        return sync:BuildZoneAllSnapshotPages(T.allZones(), "G")
    end
    local function receive(map, from)
        T.go(60)
        sync._lastAcceptedZaPayload = nil
        for _, page in ipairs(map) do sync:OnReceiveZoneAll(page, from) end
    end
    -- Each client turns its own map as the real one does.
    Overlord.CheckCampaignTurn, Overlord.FrontActivity = turn, nil
    -- The late one still fights for Arathi: its sum of capture dates is the higher one.
    local function late()
        T.blank()
        turn(Overlord)
        for i = 1, 8 do T.take(T.point("arathi", i), i % 2 == 0 and "Horde" or "Alliance", made - 100 - i) end
    end
    local function advanced()
        T.blank()
        turn(Overlord)
        assert(C:Hear("EK", full) == "ahead")
        T.take(T.point("loch_modan", 1), "Horde", made + 30)
        T.take(T.point("loch_modan", 2), "Alliance", made + 90)
        T.take(T.point("durotar", 1), nil, nil)
    end
    advanced()
    local mapA, wantA = pages(), snapshot()
    late()
    local mapL = pages()
    advanced()
    receive(mapL, "Late One")
    same(wantA, snapshot(), "the late map changed the advanced client")
    assert(C:Get("EK").ts == made)
    late()
    receive(mapA, "Advanced One")
    assert(C:Get("EK") and C:Get("EK").ts == made, "the map taught the late client no step")
    same(wantA, snapshot(), "the late client does not have the advanced map")
    Overlord.CheckCampaignTurn = function() end
end

-- 4. On the relay: real Fronts, Campaign and SyncRelay, one environment per client.
local now, pending = 1000, {}
local WALL0 = START + 6 * HOUR - 1000
function GetTime() return now end
function time() return WALL0 + math.floor(now) end
GetServerTime = time
function IsInInstance() return false end
function IsInGroup() return false end
C_Map = { GetMapInfo = function() return nil end }
function strsplit(separator, value, limit)
    local fields, from = {}, 1
    while not limit or #fields < limit - 1 do
        local at = value:find(separator, from, true)
        if not at then break end
        fields[#fields + 1] = value:sub(from, at - 1)
        from = at + #separator
    end
    fields[#fields + 1] = value:sub(from)
    return unpack(fields)
end
C_Timer = { After = function(delay, run) pending[#pending + 1] = { at = now + delay, run = run } end,
    NewTicker = function() return {} end }
local function runFor(seconds)
    local stop = now + seconds
    while #pending > 0 do
        table.sort(pending, function(a, b) return a.at < b.at end)
        if pending[1].at > stop then break end
        local item = table.remove(pending, 1)
        now = math.max(now, item.at)
        item.run()
    end
    now = stop
end
local G = _G
local function client(name)
    local env = setmetatable({}, { __index = G })
    env._G = env
    local a = { Version = "3.0.0", RelayEnabled = true, CommunityModeEnabled = true, PlayerFaction = "Alliance",
        KillingBlows = {}, L = { ZONE_NAMES = {} }, Sync = {},
        RealmPools = { GetOverlordPoolTag = function() return "global" end,
            NormalizeRegionPool = function(_, v) return v == "global" and "global" or "" end } }
    env.Overlord, env.OverlordDB = a, { config = {} }
    function a:GetCurrentCampaignStartTs() return START end
    function a:IsCampaignWeekGuessed() return false end
    function a:GetCurrentLeaderboardSavedVarsPool() return "global" end
    a.ServerNow = time
    function a:CheckCampaignTurn() end
    a.name, a.pulls, a.out = name, {}, {}
    local s = a.Sync
    function s:CanonicalForeverName(n) return type(n) == "string" and n:match("^%a+ %a+$") and n or nil end
    function s:ForeverIdentitiesMatch(x, y) return type(x) == "string" and type(y) == "string" and x:lower() == y:lower() end
    function s:GetPlayerFullName() return name end
    function s:GetChannelId() return 1 end
    function s:SendToGroup() return false end
    function s:SendToChannel(_, f) a.out[#a.out + 1] = f return true end
    function s:GetBetaBNetTargets() return {} end
    function s:GetBetaPeerFaction() return nil end
    function s:SendWhisper() return true end
    function s:OnAddonMessage() end
    function s:SendSyncRequest(o) a.pulls[#a.pulls + 1] = o.betaTarget return true end
    function s:SayVictoryNews() end
    function s:GetOutpostMapStamps() return 0, 0 end
    for _, file in ipairs({ "Fronts.lua", "Campaign.lua" }) do
        local run = assert(loadfile(file)); setfenv(run, env); run()
    end
    a.Fronts.CAMPAIGN = true
    function s:GetFrontMark(id) local _, front = a.Fronts:GetZone(id); return front and ("m" .. front.id:sub(1, 3)) end
    local run = assert(loadfile("SyncRelay.lua")); setfenv(run, env); run()
    a.Relay.BridgeChannelHold = { 0, 0 }
    return a
end
-- The presence a client would send now, and its delivery to another one.
local function presence(a)
    runFor(3)
    local queue, said = a.Relay.Queue, nil
    a.Relay.Queue = function(self, p, ...) if p.kind == "NH" then said = p end return true end
    assert(a.Relay:Send("NH", a.Version))
    a.Relay.Queue = queue
    return assert(said)
end
local function deliver(from, to)
    local p = presence(from)
    local wire = table.concat({ p.region, p.id, p.at, "*", from.name, "NH", p.payload }, "|")
    assert(#wire <= 255, "a presence of " .. #wire .. " bytes")
    to.Relay:Receive(wire, from.name, "CHANNEL")
    assert(not to.Relay.stats.lastError, tostring(to.Relay.stats.lastError))
    return wire:match("^[^|]*|(.-)%-") -- the sender's session
end
local function zone(a, id) return (a.Fronts:GetZone(id)) end
local function take(a, id, owner, ago) local z = zone(a, id); z.status, z.owner, z.capturedTime = "captured", owner, time() - ago end
local function idsOf(a, frontId)
    local ids = {}
    for _, z in ipairs(a.Fronts.Registry[frontId].zones) do ids[#ids + 1] = z.id end
    return ids
end
local function copyFront(from, to, ids)
    for _, id in ipairs(ids) do
        local a, b = zone(from, id), zone(to, id)
        b.owner, b.status, b.capturedTime = a.owner, a.status, a.capturedTime
    end
end

local A, L = client("Adam Ahead"), client("Lara Late")
local loch, arathi = idsOf(A, "loch_modan"), idsOf(A, "arathi")
assert(A.Relay.LocalMapLayout() == L.Relay.LocalMapLayout())
assert(A.Campaign:Win("arathi", "Horde", time() - 600), "fixture: no step")
for i, id in ipairs(arathi) do take(L, id, "Horde", 7000 + i) end -- the higher sum is the late one's
take(A, loch[2], "Horde", 60)
runFor(10)
deliver(L, A); runFor(400); deliver(L, A)
assert(#A.pulls == 0, "the advanced client asks the map of the late one: " .. #A.pulls)
deliver(A, L)
assert(L.Campaign:Token("arathi") == A.Campaign:Token("arathi"), "the presence taught no step")
assert(#L.pulls == 1, "the late client does not ask the map: " .. #L.pulls)

-- Equal maps at one step: nothing asked, and held to be the same.
copyFront(A, L, arathi); copyFront(A, L, loch)
runFor(400)
deliver(A, L)
assert(#L.pulls == 1, "equal maps and steps, and a map is asked")
local session = deliver(L, A)
assert(A.Relay:PeerHoldsOurMap("Lara Late", session), "equal maps and steps are not seen as equal")
-- One step: a capture missed is still asked for, by the one who lacks it.
take(A, loch[3], "Horde", 3)
runFor(400)
deliver(L, A)
assert(#A.pulls == 0, "the one with more asks")
deliver(A, L)
assert(#L.pulls == 2, "same step, a capture missed: no map asked")
copyFront(A, L, loch)

-- The same points under another register are not the same map.
runFor(4000)
session = deliver(L, A)
assert(A.Relay:PeerHoldsOurMap("Lara Late", session), "fixture")
assert(A.Campaign:Win("loch_modan", "Alliance", time() - 20), "fixture: no second step")
assert(not A.Relay:PeerHoldsOurMap("Lara Late", session), "equal points under another step pass for the same map")

-- A front open for less than a minute can hold nothing worth asking; the next presence asks.
take(A, loch[4], "Horde", 1) -- (something the late one lacks: its sum is the lower)
deliver(A, L)
assert(L.Campaign:Token("arathi") == A.Campaign:Token("arathi") and #L.pulls == 2, "asked for a front just opened")
take(A, arathi[2], "Alliance", 1)
runFor(200)
deliver(A, L)
assert(#L.pulls == 3, "the next presence does not ask")
print("forever_campaign_repair ok")
