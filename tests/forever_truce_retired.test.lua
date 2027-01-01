-- The truce after a victory was retired from a date (2.0.2, Zones.TRUCELESS_FROM: the weekly reset of
-- Tuesday 2026-10-20, 08:00 UTC, since 2.0.3). From the same day a client that does not say it runs
-- the rule ("~t0" in its presence) is left out of the map exchange. (3.0.0: the victories, their
-- proofs and their six hours are gone with the moving front; what is left is the date and the exchange.)
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
Overlord.L.FRONT_TRUCE_ENDED_KEPT = "%s truce over, conquest kept"
Overlord.L.FRONT_CAPITAL_LIBERATED = "Liberated %s (%s)"
Overlord.L.FRONT_VICTORY_TOO_SOON = "%s too soon until %s"
Overlord.L.TOTAL_VICTORY_MSG = Overlord.L.TOTAL_VICTORY_MSG or "%s total victory"
Overlord.L.TOTAL_VICTORY_FRONT_MSG = Overlord.L.TOTAL_VICTORY_FRONT_MSG or "%s total victory on %s"
Overlord.L.VICTORY_FACTION_ALLIANCE = Overlord.L.VICTORY_FACTION_ALLIANCE or "Alliance"
Overlord.L.VICTORY_FACTION_HORDE = Overlord.L.VICTORY_FACTION_HORDE or "Horde"
Overlord.PlayerFaction = "Alliance"
assert(loadfile("Fronts.lua"))()
assert(loadfile("Zones.lua"))()
local sync, zones = Overlord.Sync, Overlord.Zones
sync.MAP_LAYOUT_VERSION = "0.0.0" -- the stated versions below are about the truce; the 2.0.3 layout floor has its own test
local campaign = Overlord:GetCurrentCampaignStartTs()
local clock = campaign + 200000
time = function() return clock end
GetServerTime = function() return clock end
Overlord.InstanceSuspended = false
Overlord.SaveState = function() end
Overlord.MarkDirty = function() end
local printed = {}
Overlord.PrintNotification = function(_, text) printed[#printed + 1] = text end
local sent = {}
for _, name in ipairs({ "Send", "SendToGroup", "SendToChannel", "BroadcastToRelay", "SendWhisper" }) do
    sync[name] = function(_, kind) sent[#sent + 1] = kind end
end
local journal = nil
Overlord.GetLatestDominationVictoryForFront = function()
    if type(journal) == "table" then return journal[1], journal[2] end
    return journal
end
OverlordDB.zones, OverlordDB.frontVictories, OverlordDB.frontTruceResetEpoch = {}, {}, {}
Overlord.Fronts:Activate("elwynn")
zones:ApplyFactionConfig(Overlord.PlayerFaction)
Overlord:RequireCaptureSync("login")
Overlord:RestoreZoneState()
for _, front in pairs(Overlord.Fronts.Registry) do
    for _, zone in ipairs(front.zones) do zone._loginSyncUnconfirmed = nil end
end
local elwynn = Overlord.Fronts:GetFront("elwynn")
local hordeCap = Overlord.Fronts:GetZone(elwynn.hordeCapitalId, "elwynn")
local allianceCap = Overlord.Fronts:GetZone(elwynn.allianceCapitalId, "elwynn")
local branches = {}
for _, zone in ipairs(elwynn.zones) do
    if zone.id ~= hordeCap.id and zone.id ~= allianceCap.id then branches[#branches + 1] = zone end
end
local function before(ts)
    for i, zone in ipairs(elwynn.zones) do
        zone.owner, zone.status = zone.id == hordeCap.id and "Horde" or "Alliance", "captured"
        zone.capturedTime, zone.updatedAt = ts - 5000 + i, ts - 5000 + i
    end
end

-- 1. The date: a Tuesday, 08:00 UTC, one week after the reset of 2026-10-13 (2.0.3; 2.0.2
-- had 2026-10-27). One second before it the truce is whole; from it on there is none.
local FROM = zones.TRUCELESS_FROM
assert(FROM == 1792483200 and FROM % 604800 == 460800, "The date is not the weekly reset of 2026-10-20: " .. tostring(FROM))
assert(not zones:IsTruceRetired(FROM - 1) and zones:GetVictoryCooldownSeconds(FROM - 1) == 900,
    "The truce is gone before its date")
assert(zones:IsTruceRetired(FROM) and zones:GetVictoryCooldownSeconds(FROM) == 0, "The truce is still there at its date")
assert(clock < FROM and not zones:IsTruceRetired() and zones:GetVictoryCooldownSeconds() == 900,
    "Test setup: the clock of the test suite is past the date")

-- 5. The map exchange: from the same day, a neighbour whose presence does not say "~t0"
-- is outside it; before that day nobody is.
function GetChannelName() return 5 end
function securecall(fn, ...) return fn(...) end
function strsplit(sep, value, limit)
    local fields, start = {}, 1
    while not limit or #fields < limit - 1 do
        local at = value:find(sep, start, true)
        if not at then break end
        fields[#fields + 1] = value:sub(start, at - 1); start = at + #sep
    end
    fields[#fields + 1] = value:sub(start)
    return (unpack or table.unpack)(fields)
end
C_Club = { GetSubscribedClubs = function() return {} end }
Enum = Enum or {}; Enum.ClubType = Enum.ClubType or { Character = 1 }
local frames = 1000
function GetTime() return frames end
C_Timer = { After = function() end, NewTicker = function() return {} end }
function IsInInstance() return false end
function IsInGroup() return false end
assert(loadfile("SyncRelay.lua"))()
local net = Overlord.Relay
Overlord.RelayEnabled = true
function sync:GetChannelId() return 5 end
function sync:GetPlayerFullName() return "Abri Bridger" end
function sync:GetBetaBNetTargets() return {} end
sync.OnAddonMessage = function() end
local asked = {}
function sync:SendSyncRequest(opts) asked[#asked + 1] = opts and opts.betaTarget; return true end
local serial = 0
local function presence(name, payload)
    serial = serial + 1
    frames, clock = frames + 130, clock + 130 -- a later presence, by both clocks
    return net:Receive("eu|r" .. serial .. "|" .. time() .. "|*|" .. name .. "|NH|" .. payload, name, "CHANNEL")
end
local OLD = "2.0.1~m1~o1~z0000zz1zzzzzzz~l9~ld~lr~lp6"
-- (2.0.3, layout cut: the updated neighbour also says the map layout of this build; the
-- older one, which says neither, is outside the map exchange from install.)
local NEW = "2.0.2~t0~y" .. net.LocalMapLayout() .. "~m1~o1~z0000zz2zzzzzzz~l9~ld~lr~lp6"
-- Our own presence says the mark, where older readers still find theirs.
local queued
local realQueue = net.Queue
net.Queue = function(_, packet) queued = packet; return true end
net:Send("NH", tostring(Overlord.Version or ""))
net.Queue = realQueue
assert(queued and queued.payload:find("~t0~y" .. net.LocalMapLayout() .. "~m", 1, true) and queued.payload:match("~l9~ld~lr~lp6$"),
    "Our presence does not say the mark: " .. tostring(queued and queued.payload))
-- Before the day: both neighbours are in the exchange.
zones.TRUCELESS_FROM = clock + 100000 -- the day is ahead
asked = {}
presence("Olda Client", OLD)
assert(#asked == 0, "An older client (no map layout) was asked for its map before the day")
presence("Newa Client", NEW)
assert(net:IsOutdatedMapPeer("Olda Client") and not net:IsOutdatedMapPeer("Newa Client"),
    "Before the day: an older client (no map layout) is in the map exchange, or an updated one is out")
assert(not sync:IsOutdatedMapPeer("Olda Client", "2.0.1"), "A 2.0.1 request is refused before the day")
-- From the day on: the one without the mark is out, by its presence or by the version
-- its request states; a stated 2.0.2 is in even before its new presence is heard.
zones.TRUCELESS_FROM = clock - 100 -- the day has come
asked = {}
net.requested, net.requestOrder, net.pullWindow, net.mapDiffs = nil, nil, nil, nil -- as if never asked
presence("Olda Client", OLD)
assert(#asked == 0, "A client that still runs the truce was asked for its map")
presence("Newa Client", NEW)
assert(asked[1] == "Newa Client", "An updated neighbour with another map is no longer asked")
assert(net:IsOutdatedMapPeer("Olda Client"), "A client that still runs the truce stays in the map exchange")
assert(not net:IsOutdatedMapPeer("Newa Client"), "An updated client is left out of the map exchange")
assert(sync:IsOutdatedMapPeer("Olda Client", "2.0.1"), "A 2.0.1 request is still answered after the day")
assert(not sync:IsOutdatedMapPeer("Olda Client", "2.0.2"), "A request that states 2.0.2 is refused on an old presence")
-- A neighbour never heard: it may be a client that still runs the truce, whose map pages
-- would bring its re-dated front in blind. Out too, until its presence says the mark.
assert(net:IsOutdatedMapPeer("Neva Heard") and sync:IsOutdatedMapPeer("Neva Heard"),
    "A neighbour never heard is in the map exchange after the day")
assert(sync:IsOutdatedMapPeer("Neva Heard", "2.0.1"), "A never-heard 2.0.1 request is answered after the day")
presence("Neva Heard", NEW)
assert(not net:IsOutdatedMapPeer("Neva Heard"), "A neighbour whose presence says the mark stays out")
-- The login burst from that day: no broadcast (its answers would come from neighbours not
-- heard yet, and be thrown away); one request per wave to a neighbour heard as updated.
do
    local timers, catchups = {}, 0
    local realAfter, realGate = C_Timer.After, Overlord.IsLoginCaptureSyncGateActive
    local realPeriodic, realHistory, realCatchup = sync.SchedulePeriodicMapCatchup,
        sync.ScheduleLoginLeaderboardHistoryCatchUp, sync.SendLoginCatchupSync
    C_Timer.After = function(delay, fn) timers[#timers + 1] = { delay, fn } end
    Overlord.IsLoginCaptureSyncGateActive = function() return true end
    sync.SchedulePeriodicMapCatchup, sync.ScheduleLoginLeaderboardHistoryCatchUp = function() end, function() end
    sync.SendLoginCatchupSync = function() catchups = catchups + 1 end
    asked = {}
    sync:StartLoginCaptureSyncBurst()
    for _, timer in ipairs(timers) do
        if timer[1] == 0.25 or timer[1] == 2.5 or timer[1] == 6.5 or timer[1] == 12.0 then timer[2]() end
    end
    local targets = {}
    for i = 1, #asked do
        assert(asked[i] ~= nil, "A login wave was broadcast after the day")
        assert(asked[i] ~= "Olda Client", "A login wave asked a client that still runs the truce")
        assert(not targets[asked[i]], "A login wave asked the same neighbour twice")
        targets[asked[i]] = true
    end
    assert(targets["Newa Client"] and targets["Neva Heard"], "The login waves did not ask the updated neighbours")
    assert(catchups == 1, "The last wave lost its point-to-point catch-up")
    -- Drawn at random among the neighbours heard as updated (players logging in together
    -- hear the same presences: the first names of a sorted list served them all).
    local seen = {}
    for _ = 1, 40 do
        local name = sync:PickLoginMapPeer({})
        if name then seen[name] = true end
    end
    assert(seen["Newa Client"] and seen["Neva Heard"] and not seen["Olda Client"],
        "The login neighbour is not drawn at random among the updated ones")
    C_Timer.After, Overlord.IsLoginCaptureSyncGateActive = realAfter, realGate
    sync.SchedulePeriodicMapCatchup, sync.ScheduleLoginLeaderboardHistoryCatchUp, sync.SendLoginCatchupSync =
        realPeriodic, realHistory, realCatchup
end
assert(not sync:IsOutdatedMapPeer("Newa Client", "2.0.1"), "A client that says the mark is refused on its stated version")
-- A presence heard once keeps what it said (an instance, two lost presences): ten minutes
-- later the updated neighbour is still in, the older one still out.
frames = frames + 600
assert(not net:IsOutdatedMapPeer("Newa Client"), "An updated neighbour was put out ten minutes after its presence")
assert(net:IsOutdatedMapPeer("Olda Client"), "An older client came back into the map exchange once its presence aged")
frames = frames - 600
assert(sync:IsOutdatedMapPeer("Olda Client", "1.6.3") and sync:IsOutdatedMapPeer("Newa Client", "1.6.3"),
    "The floor of 1.7.0 moved")
zones.TRUCELESS_FROM = clock + 100000 -- the day is ahead again
assert(not net:IsOutdatedMapPeer("Ever Unknown"), "A neighbour never heard is out of the map exchange before the day")
zones.TRUCELESS_FROM = nil
assert(net:IsOutdatedMapPeer("Olda Client") and not net:IsOutdatedMapPeer("Ever Unknown") and not zones:IsTruceRetired(),
    "nil does not mean never (an older client stays out by its map layout)")
print("Truce retired: from the same day a client that still runs the truce is outside the map exchange")
