-- 2.8.4 (mega audit): a capture held back by defenders we cannot see (ZoneDefense HeldBack, the
-- 120 s wait after NoteWaveFailed) is not carried on by taking over the capture of an ally on
-- that point either: two allies took it from each other every few seconds, a new wave each
-- time. The three ways ZoneControl takes an ally's capture over: a silent official capturer
-- (MaybeTakeOverStaleAllyCaptureAuthority), a relief (ReliefDue), and the promote of a player
-- stepping on a point under capture (ZoneTickOne). (The fourth, his release, is
-- CaptureLease:ReceiveRelease, in forever_zone_defense.)
assert(loadfile("tests/forever_leaderboard.test.lua"))()
local ZC = Overlord.ZoneControl
local mine = Overlord.PlayerFaction
local enemy = mine == "Horde" and "Alliance" or "Horde"

local clock = 5000
GetTime = function() return clock end
UnitIsPVP = function() return true end
UnitIsPVPFreeForAll = function() return false end
IsMounted = function() return false end
IsFlying = function() return false end
IsStealthed = function() return false end
UnitIsDead = function() return false end
UnitIsGhost = function() return false end
UnitInVehicle = UnitInVehicle or function() return false end
UnitOnTaxi = UnitOnTaxi or function() return false end
UnitExists = UnitExists or function(unit) return unit == "player" end
UnitBuff = UnitBuff or function() return nil end
UnitAura = UnitAura or function() return nil end

local kept = { Defense = Overlord.ZoneDefense, Lease = Overlord.CaptureLease, Sync = Overlord.Sync,
    GuildLane = Overlord.GuildLane, Database = Overlord.ZoneDatabase, Scan = ZC.ScanNearbyPlayers,
    Current = Overlord.Zones.GetCurrentPlayerZone, Enemy = Overlord.Zones.GetEnemyFaction,
    Print = Overlord.PrintNotification, CanStart = Overlord.CanStartLocalCapture }

local heldBack = false
Overlord.ZoneDefense = { HeldBack = function() return heldBack end }
local promoted, tookOver = 0, 0
Overlord.CaptureLease = {
    PromoteRemoteToLocal = function() promoted = promoted + 1; return "wtaken" end,
    NoteStanding = function() end,
    ReliefDue = function() return true end,
    TakeOverStanding = function(_, zone) tookOver = tookOver + 1; zone.holdAuthorityLocal = true; return true, 0, "Ally Mate" end,
    IsFreshDirect = function() return false end,
    DisplayName = function(_, name) return name end,
}
Overlord.Sync = {
    GetPlayerFullName = function() return "Local Hero" end,
    GetCaptureContributorDedupKey = function(_, name) return type(name) == "string" and name:lower() or nil end,
    BroadcastZoneState = function() end,
}
Overlord.GuildLane = nil
Overlord.PrintNotification = function() end
Overlord.CanStartLocalCapture = function() return true end
ZC.ScanNearbyPlayers = function() return 2, 0 end
Overlord.Zones.GetEnemyFaction = function() return enemy end

local zone
Overlord.Zones.GetCurrentPlayerZone = function() return zone end
-- Our faction's capture of a point, led by an ally: we stand on it and follow his timer.
local function allyCapture(officialSeenAgo)
    zone = { id = "heldback", name = "Held Back", status = "in_progress", owner = mine, previousOwner = enemy,
        isHolding = true, holdTimeElapsed = 30, holdTimeRequired = 120,
        zsOfficialCapturerName = "Ally Mate", _zsOfficialCapturerSeenAt = clock - officialSeenAgo }
    promoted, tookOver = 0, 0
    return zone
end

-- A silent official capturer (75 s): taken over, unless held back.
for _, held in ipairs({ true, false }) do
    heldBack = held
    allyCapture(100)
    clock = clock + 1
    ZC:UpdateHoldTimer(zone, 1)
    if held then
        assert(promoted == 0 and tookOver == 0 and zone.holdAuthorityLocal ~= true,
            "held back, we took the capture of a silent ally over")
    else
        assert(promoted == 1 and zone.holdAuthorityLocal == true, "fixture: a silent ally's capture is taken over")
    end
end

-- A relief (the capturer, a member of our group, gave way): taken over, unless held back.
for _, held in ipairs({ true, false }) do
    heldBack = held
    allyCapture(1)
    clock = clock + 1
    ZC:UpdateHoldTimer(zone, 1)
    if held then
        assert(tookOver == 0 and zone.holdAuthorityLocal ~= true, "held back, we relieved an ally's capture")
    else
        assert(tookOver == 1 and zone.holdAuthorityLocal == true, "fixture: a relief is taken")
    end
end

-- Stepping on a point under a capture of our faction that nobody leads (ZoneTickOne).
for _, held in ipairs({ true, false }) do
    heldBack = held
    allyCapture(0)
    zone.isHolding, zone.zsOfficialCapturerName, zone._zsOfficialCapturerSeenAt = false, nil, nil
    Overlord.ZoneDatabase = { zone }
    clock = clock + 1
    ZC:Update(1)
    if held then
        assert(promoted == 0 and zone.holdAuthorityLocal ~= true, "held back, we took a capture over by stepping on its point")
    else
        assert(promoted == 1 and zone.holdAuthorityLocal == true, "fixture: stepping on a point takes its capture over")
    end
end

Overlord.ZoneDefense, Overlord.CaptureLease, Overlord.Sync = kept.Defense, kept.Lease, kept.Sync
Overlord.GuildLane, Overlord.ZoneDatabase, ZC.ScanNearbyPlayers = kept.GuildLane, kept.Database, kept.Scan
Overlord.Zones.GetCurrentPlayerZone, Overlord.Zones.GetEnemyFaction = kept.Current, kept.Enemy
Overlord.PrintNotification, Overlord.CanStartLocalCapture = kept.Print, kept.CanStart
print("Held back by unseen defenders: no takeover of an ally's capture (silent capturer, relief, stepping on the point)")
