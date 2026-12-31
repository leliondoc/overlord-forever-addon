-- Regression tests for ZoneCaptureLease.lua.
-- Run with a Lua 5.1-compatible runtime (the local validation uses Fengari).

local mono = 0
local wallBase = 1800000000
function GetTime() return mono end
function time() return wallBase + math.floor(mono) end

function strsplit(separator, value)
    local fields, start = {}, 1
    while true do
        local pos = string.find(value, separator, start, true)
        if not pos then
            fields[#fields + 1] = string.sub(value, start)
            break
        end
        fields[#fields + 1] = string.sub(value, start, pos - 1)
        start = pos + #separator
    end
    return (unpack or table.unpack)(fields)
end

Enum = { PvPFaction = { Alliance = 1, Horde = 0 } }
local scheduled = {}
C_Timer = {
    NewTicker = function() return { Cancel = function() end } end,
    After = function(_, callback) scheduled[#scheduled + 1] = callback end,
}

local physicalEnabled = false
local physicalName = "Alice"
local physicalFaction = "Alliance"
C_Map = {
    GetBestMapForUnit = function() return 1 end,
    GetPlayerMapPosition = function(_, unit)
        if not physicalEnabled or unit ~= "party1" then return nil end
        return { GetXY = function() return 0.50, 0.50 end }
    end,
}
function UnitExists(unit) return physicalEnabled and unit == "party1" end
function UnitIsPlayer(unit) return UnitExists(unit) end
function UnitFactionGroup(unit) return UnitExists(unit) and physicalFaction or nil end
function UnitIsDead() return false end
function UnitIsGhost() return false end
function UnitIsConnected(unit) return UnitExists(unit) end
function UnitInPhase(unit) return UnitExists(unit) end
function UnitIsVisible(unit) return UnitExists(unit) end
function UnitGUID(unit)
    if unit == "player" then return "Player-1-LOCALHERO" end
    return UnitExists(unit) and ("Player-1-" .. string.upper(physicalName)) or nil
end

local function runScheduled()
    local pending = scheduled
    scheduled = {}
    for _, callback in ipairs(pending) do callback() end
end

local sent, refreshes, mapRefreshes, consumed, availabilityRefreshes = {}, 0, 0, 0, 0
local barricadeActive = true
local observedFaction = {
    alice = "Alliance",
    bob = "Horde",
    charlie = "Horde",
    localhero = "Alliance",
}

local zone = {
    id = "test_zone", status = "captured", owner = "Alliance",
    capturedTime = wallBase - 50, updatedAt = wallBase - 50,
    killsCurrent = 4, allyKillsCurrent = 3, enemyKillsCurrent = 1,
    holdTimeElapsed = 0, holdTimeRequired = 120, isCapital = false,
    center = { 50, 50 }, radius = 5,
}

Overlord = {
    PlayerFaction = "Alliance",
    InActiveFront = true,
    UI = { RequestRefresh = function() refreshes = refreshes + 1 end },
    MapMarkers = { RequestOverlayRefresh = function() mapRefreshes = mapRefreshes + 1 end },
    Ressources = {
        IsBarricadeActive = function() return barricadeActive end,
        ConsumeBarricade = function()
            consumed = consumed + 1
            return 60
        end,
    },
}
function Overlord:SafeGetUnitName(unit)
    return UnitExists(unit) and physicalName or nil
end

Overlord.Sync = {
    GetCaptureContributorDedupKey = function(_, name)
        if type(name) ~= "string" or name == "" then return nil end
        return string.lower(name)
    end,
    CaptureContributorMatchesSender = function(self, contributor, sender)
        return self:GetCaptureContributorDedupKey(contributor)
            == self:GetCaptureContributorDedupKey(sender)
    end,
    IsObservedPlayerFaction = function(_, name, faction)
        return observedFaction[string.lower(name or "")] == faction
    end,
    GetOnlineCommunityMemberFactionIfFresh = function(_, name)
        local faction = observedFaction[string.lower(name or "")]
        return faction and Enum.PvPFaction[faction] or nil
    end,
    GetPlayerFullName = function() return "LocalHero" end,
    ResolveCaptureNetworkWitnessRoute = function(
        _, zoneId, owner, origin, wave, guid, candidate, routeId)
        if candidate ~= "LocalHero" or type(routeId) ~= "string"
            or not routeId:match("^[0-9a-f]+$") then return nil end
        if wave == "wopeningretry" then
            return {
                seed = table.concat({ zoneId, owner, origin, wave, guid }, "|"),
                routeId = routeId,
                slot = 3, size = 3,
                baseline = 0,
                openedAt = wave == "wsecondround" and GetTime() - 6 or GetTime(),
                targets = { "WitnessOne", "WitnessTwo", "LocalHero" },
                keySet = { witnessone = true, witnesstwo = true, localhero = true },
                predecessorName = "WitnessTwo", predecessorKey = "witnesstwo",
                successorName = "WitnessOne", successorKey = "witnessone",
            }
        end
        return {
            seed = table.concat({ zoneId, owner, origin, wave, guid }, "|"),
            routeId = routeId,
            slot = 1, size = 2,
            baseline = 0,
            openedAt = wave == "wsecondround" and GetTime() - 6 or GetTime(),
            targets = { "LocalHero", "WitnessTwo" },
            keySet = { localhero = true, witnesstwo = true },
            predecessorName = "WitnessTwo", predecessorKey = "witnesstwo",
            successorName = "WitnessTwo", successorKey = "witnesstwo",
        }
    end,
    Send = function(_, kind, payload) sent[#sent + 1] = kind .. ":" .. payload return true end,
    SendToChannel = function(_, kind, payload) sent[#sent + 1] = kind .. ":" .. payload return true end,
    BroadcastToRelay = function(_, kind, payload) sent[#sent + 1] = kind .. ":" .. payload return true end,
    BroadcastZoneState = function() sent[#sent + 1] = "ZS" end,
    BroadcastCaptureBarrier = function(_, _, _, origin, wave, guid, required)
        sent[#sent + 1] = table.concat({ "CB", origin, wave, guid, required }, ":")
    end,
    OnRemoteCaptureLeaseEnded = function() end,
}

Overlord.Zones = {
    GetZone = function(_, id) return id == zone.id and zone or nil end,
    GetBaseZoneFixedOwner = function() return nil end,
    GetCurrentPlayerZone = function() return physicalEnabled and zone or nil end,
    GetMapAspectRatio = function() return 1 end,
    UpdateAvailableZones = function() availabilityRefreshes = availabilityRefreshes + 1 end,
}
Overlord.Fronts = {
    Order = { "test" },
    GetFront = function() return { zones = { zone } } end,
    GetZone = function(_, id)
        if id == zone.id then return zone, { id = "test" } end
        return nil
    end,
    GetMapID = function() return 1 end,
}
Overlord.ZoneControl = {
    IsPlayerInNonCaptureStateForSync = function() return false end,
    ScanNearbyPlayers = function() return 2, 0 end,
}

local function expect(condition, message)
    if not condition then error(message or "expectation failed", 2) end
end

local function resetZone()
    zone.status = "captured"
    zone.owner = "Alliance"
    zone.capturedTime = wallBase - 50
    zone.updatedAt = wallBase - 50
    zone.killsCurrent = 4
    zone.allyKillsCurrent = 3
    zone.enemyKillsCurrent = 1
    zone.holdTimeElapsed = 0
    zone.holdTimeRequired = 120
    zone.previousOwner = nil
    zone._assaultFromAvailable = nil
    zone.isHolding = false
    zone.isPaused = false
    zone.isContested = false
    zone.holdStartTime = nil
    zone.holdAuthorityLocal = nil
    zone._remoteCaptureLease = nil
    zone._localCaptureWaveId = nil
    zone._localCaptureOpenedAt = nil
    zone._localCaptureBase = nil
    zone._captureReleaseSentWave = nil
    zone._loginSyncUnconfirmed = nil
end

dofile("ZoneCaptureLease.lua")
local Lease = Overlord.CaptureLease

-- Le sender direct est canonique sans dependre d'un cache de faction local.
local wrongFaction = Lease:ValidateProgress(
    zone.id, "Horde", "Alice", "wfaction", wallBase, 5, 0, 120, nil, "Alice")
expect(wrongFaction and wrongFaction.direct,
    "direct packet depended on receiver-local faction evidence")

-- Le capteur direct correctement lie au sender et a sa faction ouvre le bail.
local direct = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wdirect", wallBase, 10, 2, 120, 7, "Bob")
expect(direct and direct.direct, "valid direct progress rejected")
expect(direct.kills == 0 and direct.holdReq == 120 and direct.proofRequired == 120,
    "direct packet did not keep normalized gameplay fields")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", direct), "direct lease was not adopted")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
zone.holdTimeElapsed, zone.updatedAt = 10, wallBase
local persisted = Lease:GetPersistableView(zone)
expect(persisted.status == "captured" and persisted.owner == "Alliance",
    "remote overlay leaked into persistable state")

-- Soft expiry fige l'affichage ; hard expiry restaure exactement le snapshot, local-only.
mono = 76
expect(Lease:IsSoftExpired(zone), "soft expiry missing")
-- Trois relais d'une version identique ne renouvellent ni le TTL ni l'autorite.
mono = 50
local echoOne = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wdirect", wallBase, 10, 2, 120, 7, "EchoOne")
local echoTwo = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wdirect", wallBase, 10, 2, 120, 7, "EchoTwo")
local echoThree = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wdirect", wallBase, 10, 2, 120, 7, "EchoThree")
expect(echoOne == nil and echoTwo == nil and echoThree == nil,
    "a relayed ZS entered the direct lease")
expect(zone._remoteCaptureLease.lastSeen == 0,
    "identical replay renewed lease liveness")
mono = 151
local sentBeforeExpire = #sent
-- 2.4.0: told as it began, a wave of the other faction is followed by its clock (120 s here, from a
-- hold of 10) and two more minutes, whatever the silence: only its start and its end cross.
expect(zone._remoteCaptureLease.toldLive == true and Lease:FollowedByClock(zone),
    "a wave of the other faction heard as it began is not followed by its clock")
expect(not Lease:MaybeExpire(zone), "150 s of silence ended a wave of the other faction still inside its clock")
mono = 229
expect(not Lease:MaybeExpire(zone), "a wave of the other faction ended before its clock and two minutes")
mono = 151
-- A copy told late keeps the short grace of 2.2.2 (its clock ended at 110 + 15).
zone._remoteCaptureLease.toldLive = nil
expect(Lease:MaybeExpire(zone), "hard expiry missing")
expect(zone.status == "captured" and zone.owner == "Alliance" and zone.killsCurrent == 4,
    "hard expiry did not restore the confirmed snapshot")
expect(#sent == sentBeforeExpire, "hard expiry broadcast a state")
expect(refreshes > 0 and mapRefreshes > 0, "hard expiry did not refresh visuals")
local availabilityBefore = availabilityRefreshes
runScheduled()
expect(availabilityRefreshes == availabilityBefore + 1,
    "hard expiry did not recompute dependent availability")
expect(not Lease:AdoptRemote(zone, "Horde", "Bob", direct), "expired wave resurrected")
-- A wave stopped for lack of news (timeout) is not erased: its final stays valid,
-- and a newer tick of the same capturer brings the orange back.
expect(not Lease:ShouldRejectFinal(zone, "Bob", "wdirect"),
    "a final was rejected because its wave had only timed out")
local revived = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wdirect", wallBase + 100, 100, 2, 120, 7, "Bob")
expect(revived and Lease:AdoptRemote(zone, "Horde", "Bob", revived),
    "a newer tick of a timed-out wave was refused")
Lease:ExpireRemote(zone, "release")
expect(Lease:ShouldRejectFinal(zone, "Bob", "wdirect"),
    "a released wave's final was still accepted")
-- 1.8.2: whatever that final says (another owner, a later date): only a wave closed
-- by a capture ending on the zone may still give another capture.
do
    local owner, status, at = zone.owner, zone.status, zone.capturedTime
    zone.owner, zone.status, zone.capturedTime = "Alliance", "captured", wallBase + 100
    expect(Lease:ShouldRejectFinal(zone, "Bob", "wdirect", "Horde", wallBase + 5000),
        "a wave closed without a capture (release, anti-spoof) was reopened by its final")
    zone.owner, zone.status, zone.capturedTime = owner, status, at
end
-- A wave replaced by another capturer keeps a valid final until the zone is really
-- taken; after that no second capturer can be credited for the same capture.
mono = 160
local first = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wreplaced", wallBase + 160, 30, 0, 120, 7, "Bob")
expect(first and Lease:AdoptRemote(zone, "Horde", "Bob", first), "replaced-wave fixture missing")
mono = 236
local second = Lease:ValidateProgress(
    zone.id, "Horde", "Dave", "wsecond", wallBase + 236, 0, 0, 120, 7, "Dave")
expect(second and Lease:AdoptRemote(zone, "Horde", "Dave", second),
    "a silent capturer was not replaced after 75 s")
expect(not Lease:ShouldRejectFinal(zone, "Bob", "wreplaced"),
    "the replaced capturer's final was refused before the zone was taken")
expect(Lease:FinalSatisfiesLocalRequirement(zone, "Horde", "Bob", "wreplaced", 120),
    "the replaced capturer's final did not satisfy the current lease")
-- 1.8.2: another capturer's final ends the capture we follow (a group's point is
-- often finished by another player than the one whose timer we follow).
expect(Lease:FinalSatisfiesLocalRequirement(zone, "Horde", "Eve", "wunknown", 120),
    "another capturer's final was refused while a capture of the same point is followed")
expect(not Lease:FinalSatisfiesLocalRequirement(zone, "Horde", "Eve", nil, 120)
    and not Lease:FinalSatisfiesLocalRequirement(zone, "Horde", nil, "wunknown", 120),
    "a final without its wave or its capturer was accepted")
-- Still refused, because they could only cancel the assault on every observer: a
-- final naming the very wave we follow for another owner, and one that gives the
-- point to the faction already holding it under the assault.
do
    local lease = zone._remoteCaptureLease
    expect(lease and lease.owner == "Horde" and lease.base and lease.base.owner == "Alliance",
        "fixture: a Horde assault over an Alliance point is followed")
    expect(not Lease:FinalSatisfiesLocalRequirement(zone, "Alliance", lease.originKey, lease.waveId, 120),
        "the followed wave's own name was accepted for another owner")
    expect(not Lease:FinalSatisfiesLocalRequirement(zone, "Alliance", "Mallory", "wforged", 120),
        "a final for the faction already holding the point ended the assault")
    -- 2.0.1: not when the followed wave is that faction's own (a wave over a point our
    -- map already gives to its faction: we missed the enemy's capture in between). Its
    -- final is a real capture; refused, the point kept its old date here only.
    lease.base.owner = "Horde"
    expect(Lease:FinalSatisfiesLocalRequirement(zone, "Horde", lease.originKey, lease.waveId, 120)
        and Lease:FinalSatisfiesLocalRequirement(zone, "Horde", "Eve", "wunknown", 120),
        "the final of a wave followed over its own faction's point was refused")
    expect(not Lease:FinalSatisfiesLocalRequirement(zone, "Alliance", lease.originKey, lease.waveId, 120),
        "the followed wave's own name was accepted for another owner (own-faction base)")
    lease.base.owner = "Alliance"
end
Lease:Complete(zone)
expect(Lease:ShouldRejectFinal(zone, "Bob", "wreplaced"),
    "a replaced wave could still be finalized after the capture completed")
-- 1.8.2: unless that final comes at a later date: it is then another capture, not a
-- repeat of the one completed (2.1.1: by the same side too, every client keeps the latest date).
do
    local owner, status, at = zone.owner, zone.status, zone.capturedTime
    zone.owner, zone.status, zone.capturedTime = "Alliance", "captured", wallBase + 300
    expect(not Lease:ShouldRejectFinal(zone, "Bob", "wreplaced", "Horde", wallBase + 420),
        "a closed wave's later capture from another owner was refused")
    expect(Lease:ShouldRejectFinal(zone, "Bob", "wreplaced", "Horde", wallBase + 300),
        "a closed wave's final not later than the capture it follows was accepted")
    expect(not Lease:ShouldRejectFinal(zone, "Bob", "wreplaced", "Alliance", wallBase + 420),
        "a closed wave's later date for the side holding the zone was refused")
    expect(Lease:ShouldRejectFinal(zone, "Bob", "wreplaced", "Alliance", wallBase + 300),
        "a closed wave's final for the side holding the zone was accepted at the same date (a repeat)")
    zone.status = "in_progress"
    -- (2.12.1: over a followed assault, judged on the owner beneath it; never over a wave without one.)
    expect(Lease:ShouldRejectFinal(zone, "Bob", "wreplaced", "Horde", wallBase + 420),
        "a closed wave's final was accepted over an assault nobody is known to run")
    local lease = zone._remoteCaptureLease
    zone._remoteCaptureLease = { base = { owner = "Alliance", status = "captured", capturedTime = wallBase + 300 }, owner = "Horde" }
    expect(not Lease:ShouldRejectFinal(zone, "Bob", "wreplaced", "Horde", wallBase + 420),
        "a closed wave's later capture was refused under another assault we follow")
    expect(Lease:ShouldRejectFinal(zone, "Bob", "wreplaced", "Horde", wallBase + 300),
        "a closed wave's final not later than the owner under the assault was accepted")
    zone._remoteCaptureLease = lease
    zone.owner, zone.status, zone.capturedTime = owner, status, at
end
-- The wave whose own final completed the capture is not one of those: it cannot
-- complete a second time, whatever a later copy of its final says.
do
    local own = Lease:ValidateProgress(zone.id, "Horde", "Frank", "wown", wallBase + 500, 0, 0, 120, 7, "Frank")
    expect(own and Lease:AdoptRemote(zone, "Horde", "Frank", own), "own-wave fixture missing")
    Lease:Complete(zone)
    Lease:TombstoneFinalWave(zone.id, "Frank", "wown")
    local owner, status, at = zone.owner, zone.status, zone.capturedTime
    zone.owner, zone.status, zone.capturedTime = "Alliance", "captured", wallBase + 700
    expect(Lease:ShouldRejectFinal(zone, "Frank", "wown", "Horde", wallBase + 900),
        "the wave whose final completed the capture was accepted a second time")
    zone.owner, zone.status, zone.capturedTime = owner, status, at
end

-- Aucun nombre de relais frais ne peut fabriquer une autorite receiver-local.
mono = 100
local relay1 = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wrelay", wallBase + 100, 90, 9, 180, 3, "RelayOne")
local relay2 = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wrelay", wallBase + 99, 80, 8, 180, 3, "RelayTwo")
local relay3 = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wrelay", wallBase + 98, 70, 7, 180, 3, "RelayThree")
expect(relay1 == nil and relay2 == nil, "relay quorum accepted too early")
expect(relay3 == nil, "third relay fabricated a local quorum")

-- Le capteur direct reste canonique meme apres deux relais ignores.
local thirdDirect1 = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wthird", wallBase + 110, 40, 4, 180, 4, "RelayFour")
local thirdDirect2 = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wthird", wallBase + 109, 30, 3, 180, 4, "RelayFive")
local thirdDirect3 = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wthird", wallBase + 999, 999, 99, 900, 9, "Bob")
expect(thirdDirect1 == nil and thirdDirect2 == nil, "third-direct quorum accepted too early")
expect(thirdDirect3 and thirdDirect3.direct,
    "direct origin was blocked by ignored relays")
expect(thirdDirect3.hold == 999 and thirdDirect3.kills == 0
    and thirdDirect3.holdReq == nil and thirdDirect3.shard == 9,
    "direct origin did not apply deterministic field sanitization")

-- Trois transports du meme fait ne sont pas trois identites independantes.
local syntheticBNet = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wtransport", wallBase + 111, 10, 0, 120, nil, "BNet-42")
local syntheticBridge = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wtransport", wallBase + 111, 10, 0, 120, nil, "Bridge-43")
local transportDirect = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wtransport", wallBase + 111, 10, 0, 120, nil, "Bob")
expect(syntheticBNet == nil and syntheticBridge == nil
    and transportDirect and transportDirect.direct,
    "synthetic transports bypassed direct origin identity")

-- Une meme wave ne melange jamais les observations Alliance/Horde.
local mix1 = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", "wmixed", wallBase + 101, 10, 0, 120, nil, "MixOne")
local mix2 = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", "wmixed", wallBase + 101, 10, 0, 120, nil, "MixTwo")
local mix3 = Lease:ValidateProgress(
    zone.id, "Horde", "Alice", "wmixed", wallBase + 101, 10, 0, 120, nil, "MixThree")
expect(mix1 == nil and mix2 == nil and mix3 == nil, "owner observations were mixed")

-- Un ZR doit correspondre a la fois a l'origine et a la wave.
resetZone()
mono = 200
local releaseDecision = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wrelease", wallBase + 200, 12, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", releaseDecision), "release lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
expect(not Lease:ReceiveRelease(zone.id .. ":wrelease:Bob", "Mallory"), "forged ZR accepted")
expect(zone.status == "in_progress", "forged ZR changed state")
expect(Lease:ReceiveRelease(zone.id .. ":wrelease:Bob", "Bob"), "valid ZR rejected")
expect(zone.status == "captured" and zone.owner == "Alliance", "valid ZR did not restore base")
expect(Lease:ShouldRejectFinal(zone, "Bob", "wrelease"), "a direct ZR no longer blocks its wave")
expect(zone.owner == "Alliance" and Lease:ShouldRejectFinal(zone, "Bob", "wrelease", "Horde", wallBase + 5000),
    "a wave its capturer released was reopened by a later final")

-- 1.8.1: a release relayed for its origin (gateway-written name, not authenticated)
-- ends the orange state too, but only softly: the origin's genuine final of that
-- wave stays accepted (one forged ZR used to make it refused everywhere).
resetZone()
mono = 205
local relayedDecision = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wrelayrel", wallBase + 205, 12, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", relayedDecision), "relayed release lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
local realRelayedOrigin = Overlord.Sync.IsUnauthenticatedRelayOrigin
Overlord.Sync.IsUnauthenticatedRelayOrigin = function(_, who) return who == "Bob" end
expect(Lease:ReceiveRelease(zone.id .. ":wrelayrel:Bob", "Bob"), "relayed ZR rejected")
Overlord.Sync.IsUnauthenticatedRelayOrigin = realRelayedOrigin
expect(zone.status == "captured" and zone.owner == "Alliance", "relayed ZR did not end the orange state")
expect(not Lease:ShouldRejectFinal(zone, "Bob", "wrelayrel"), "a relayed ZR blocked the genuine final")

-- A tick the relayed release overtook (terminals jump the queues: stamped after the
-- last tick seen, before the release arrived) does not reopen the wave on the other
-- faction; the origin's newer ticks still do (a forged release cannot end it).
resetZone()
mono = 206
local overtakeDecision = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wovertake", wallBase + 200, 12, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", overtakeDecision), "overtaken-tick lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
Overlord.Sync.IsUnauthenticatedRelayOrigin = function(_, who) return who == "Bob" end
expect(Lease:ReceiveRelease(zone.id .. ":wovertake:Bob", "Bob"), "relayed ZR rejected")
Overlord.Sync.IsUnauthenticatedRelayOrigin = realRelayedOrigin
expect(zone.status == "captured", "relayed ZR did not end the orange state")
expect(Lease:ValidateProgress(zone.id, "Horde", "Bob", "wovertake", wallBase + 204, 16, 0, 120, nil, "Bob") == nil,
    "a tick the relayed release overtook reopened the wave")
mono = 216
expect(Lease:ValidateProgress(zone.id, "Horde", "Bob", "wovertake", wallBase + 215, 27, 0, 120, nil, "Bob") ~= nil,
    "a newer tick of the origin was refused after a relayed release")

-- A relayed release does not take a fresh first-hand wave away from an ally on the
-- point either: only the origin's own release hands it over at once.
resetZone()
mono = 220
zone.owner = "Horde"
local coRelayed = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", "wcorelay", wallBase + 220, 12, 0, 120, nil, "Alice")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", coRelayed), "relayed co-capturer lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
zone.isHolding = true
expect(Lease:IsFreshDirect(zone), "relayed co-capturer lease was not fresh/direct")
Overlord.Sync.IsUnauthenticatedRelayOrigin = function(_, who) return who == "Alice" end
expect(not Lease:ReceiveRelease(zone.id .. ":wcorelay:Alice", "Alice"), "a relayed ZR took a fresh first-hand wave over")
Overlord.Sync.IsUnauthenticatedRelayOrigin = realRelayedOrigin
expect(zone._remoteCaptureLease and zone._remoteCaptureLease.waveId == "wcorelay"
    and not zone.holdAuthorityLocal, "the first-hand lease was not kept after a relayed ZR")
expect(not Lease._IsTombstoned(zone.id, zone._remoteCaptureLease.originKey, "wcorelay"),
    "the kept first-hand wave was marked (its Barricade would be refused)")
expect(not Lease:ShouldRejectFinal(zone, "Alice", "wcorelay"), "a relayed ZR blocked the first-hand wave's final")
-- 2.8.4: a name for a chat line is the name itself, whatever was written after it.
expect(Lease:DisplayName("Ally Mate") == "Ally Mate" and Lease:DisplayName("Ally Mate-Some free text") == "Ally Mate"
    and Lease:DisplayName("Ally Mate |cFF00FF00x") == "Ally Mate" and Lease:DisplayName("-x") == "?",
    "a chat line shows what was written after a name")
-- 2.8.4: nor when unseen defenders hold us back (ZoneDefense HeldBack): we take nothing over, and
-- the first-hand wave stays; the origin's own release ends it.
local realDefense = Overlord.ZoneDefense
Overlord.ZoneDefense = { HeldBack = function() return true end }
Overlord.Sync.IsUnauthenticatedRelayOrigin = function(_, who) return who == "Alice" end
expect(not Lease:ReceiveRelease(zone.id .. ":wcorelay:Alice", "Alice"), "held back, a relayed ZR was taken")
Overlord.Sync.IsUnauthenticatedRelayOrigin = realRelayedOrigin
expect(zone._remoteCaptureLease and zone._remoteCaptureLease.waveId == "wcorelay" and zone.isHolding
    and zone.status == "in_progress" and not zone.holdAuthorityLocal, "held back, a relayed ZR ended a first-hand wave")
expect(not Lease._IsTombstoned(zone.id, zone._remoteCaptureLease.originKey, "wcorelay"),
    "held back, the kept first-hand wave was marked")
expect(Lease:ReceiveRelease(zone.id .. ":wcorelay:Alice", "Alice"), "held back, the origin's own release was refused")
expect(zone._remoteCaptureLease == nil and not zone.holdAuthorityLocal and not zone._localCaptureWaveId
    and zone.status == "captured" and zone.owner == "Horde", "held back, the origin's own release did not end its capture")
Overlord.ZoneDefense = realDefense

-- Un ZR direct autorise immediatement le co-capteur local deja sur le disque
-- a reprendre avec une nouvelle generation, meme pendant le soft-TTL.
resetZone()
mono = 210
zone.owner = "Horde"
local coRelease = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", "wcorelease", wallBase + 210,
    12, 0, 120, nil, "Alice")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", coRelease),
    "co-capturer release lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
zone.holdTimeElapsed, zone.holdTimeRequired, zone.killsCurrent = 77, 500, 99
zone.isHolding = true
expect(Lease:IsFreshDirect(zone), "co-capturer release lease was not fresh/direct")
local sentBeforeCoRelease = #sent
expect(Lease:ReceiveRelease(zone.id .. ":wcorelease:Alice", "Alice"),
    "direct ZR did not hand off to the local co-capturer")
local coTakeoverWave = zone._localCaptureWaveId
expect(zone._remoteCaptureLease == nil and zone.holdAuthorityLocal == true
    and zone.isHolding == true, "ZR handoff did not install local authority")
expect(type(coTakeoverWave) == "string" and coTakeoverWave ~= ""
    and coTakeoverWave ~= "wcorelease", "ZR handoff reused the released generation")
expect(zone.status == "in_progress" and zone.owner == "Alliance"
    and zone.previousOwner == "Horde", "ZR handoff changed the assault base")
expect(zone.holdTimeElapsed == 0 and zone.holdTimeRequired == 120
    and zone.killsCurrent == 4 and zone._localCaptureBase
    and zone._localCaptureBase.owner == "Horde",
    "ZR handoff inherited remote gameplay values")
expect(zone.zsOfficialCapturerName == "LocalHero"
    and zone._zsOfficialCapturerSeenAt == mono,
    "ZR handoff did not elect the local capturer")
expect(#sent == sentBeforeCoRelease + 1 and sent[#sent] == "ZS",
    "ZR handoff did not publish exactly one fresh local state")
mono = 211
expect(Lease:ValidateProgress(zone.id, "Alliance", "Alice", "wcorelease",
    wallBase + 211, 13, 0, 120, nil, "Alice") == nil,
    "released remote generation was not tombstoned")
Lease:ClearLocal(zone)
zone.zsOfficialCapturerName, zone._zsOfficialCapturerSeenAt = nil, nil

-- Le plan ZA global est prepare/valide avant le commit atomique. Une wave
-- encore legale conserve strictement son identite et son TTL.
resetZone()
mono = 240
local preserveDecision = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wplanpreserve", wallBase + 240,
    9, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", preserveDecision),
    "preserve-plan lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
zone.holdTimeElapsed, zone.updatedAt = 9, wallBase + 240
local preservedLease = zone._remoteCaptureLease
local preservedLastSeen = preservedLease.lastSeen
local preservePlan = Lease:PrepareRemoteStablePlan(
    zone.id, "A", "Alliance", wallBase - 50, wallBase - 50, "preserve")
expect(preservePlan and Lease:ValidateRemoteStablePlan(preservePlan),
    "legal preserve plan was not stable through the dry-run")
Lease:CommitRemoteStablePlan(preservePlan)
expect(zone._remoteCaptureLease == preservedLease
    and zone._remoteCaptureLease.lastSeen == preservedLastSeen
    and zone.status == "in_progress" and zone.owner == "Horde",
    "preserve plan renewed, replaced, or closed the legal wave")

-- Le builder ZA canonicalise un socle neutre sans horloge sur l'epoch campagne.
-- Le plan ne doit pas revalider les champs bruts N:0 et vetoer ce wire exact.
resetZone()
mono = 245
zone.status, zone.owner, zone.capturedTime, zone.updatedAt = "locked", nil, nil, 0
local neutralDecision = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wplanneutral", wallBase + 245,
    9, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", neutralDecision),
    "neutral-plan lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", nil
local neutralLease = zone._remoteCaptureLease
expect(Lease:RemoteStableNeedsCanonicalRebase(
    zone, "N", nil, wallBase - 40, 0),
    "raw N:0 was not detected behind its canonical epoch wire")
local neutralPlan = Lease:PrepareRemoteStablePlan(
    zone.id, "N", nil, wallBase - 40, 0, "preserve")
expect(neutralPlan and Lease:ValidateRemoteStablePlan(neutralPlan),
    "canonical neutral epoch was rechecked against raw N:0 and vetoed")
Lease:CommitRemoteStablePlan(neutralPlan)
expect(zone._remoteCaptureLease == neutralLease and zone.status == "in_progress",
    "neutral preserve plan changed the live wave")
local neutralCleanupPlan = Lease:PrepareRemoteStablePlan(
    zone.id, "N", nil, wallBase - 40, 0, "cleanup")
expect(neutralCleanupPlan and Lease:ValidateRemoteStablePlan(neutralCleanupPlan),
    "global neutral cleanup plan failed validation")
Lease:CommitRemoteStablePlan(neutralCleanupPlan)
expect(zone._remoteCaptureLease == neutralLease
    and Lease:GetPersistableView(zone).updatedAt == wallBase - 40,
    "global cleanup did not canonicalize N:0 under the live wave")

-- Cas migration critique : owner A/H sans aucune horloge. Le login peut voter
-- epoch/epoch, mais ce socle doit etre reellement installe avant de lever le flag,
-- sinon ZR/expiration le rend a nouveau non serialisable hors quarantaine.
resetZone()
mono = 247
zone.status, zone.owner, zone.capturedTime, zone.updatedAt = "captured", "Alliance", nil, 0
local ownerClockDecision = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wplanownerclock", wallBase + 247,
    9, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", ownerClockDecision),
    "owner-clock cleanup lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
zone._loginSyncUnconfirmed = true
local ownerEpoch = wallBase - 35
expect(Lease:RemoteStableNeedsCanonicalRebase(
    zone, "A", "Alliance", ownerEpoch, ownerEpoch),
    "owner clock0 was not detected behind its epoch/epoch login wire")
local ownerClockPlan = Lease:PrepareRemoteStablePlan(
    zone.id, "A", "Alliance", ownerEpoch, ownerEpoch, "cleanup")
expect(ownerClockPlan and Lease:ValidateRemoteStablePlan(ownerClockPlan),
    "exact G could not prepare owner-clock cleanup")
Lease:CommitRemoteStablePlan(ownerClockPlan)
local ownerClockView = Lease:GetPersistableView(zone)
expect(ownerClockView.owner == "Alliance" and ownerClockView.capturedTime == ownerEpoch
    and ownerClockView.updatedAt == ownerEpoch and zone._remoteCaptureLease,
    "exact G did not canonicalize owner clock0 without closing its wave")
zone._loginSyncUnconfirmed = nil
expect(Lease:ReceiveRelease(zone.id .. ":wplanownerclock:Bob", "Bob"),
    "owner-clock release was rejected after cleanup")
expect(zone.status == "captured" and zone.owner == "Alliance"
    and zone.capturedTime == ownerEpoch and zone.updatedAt == ownerEpoch,
    "ZR restored the non-serializable owner clock0 after global cleanup")

-- Un rebase legal remplace seulement le socle SavedVariables stale. La wave,
-- ses preuves et son TTL ne sont jamais regeneres.
resetZone()
mono = 250
zone.status, zone.owner, zone.capturedTime = "locked", nil, nil
zone.updatedAt = wallBase - 60
local plannedRebaseDecision = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wplanrebase", wallBase + 250,
    10, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", plannedRebaseDecision),
    "rebase-plan lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
zone.holdTimeElapsed, zone.updatedAt = 10, wallBase + 250
zone._loginSyncUnconfirmed = true
local plannedRebaseLease = zone._remoteCaptureLease
local plannedRebaseLastSeen = plannedRebaseLease.lastSeen
local rebasePlan = Lease:PrepareRemoteStablePlan(
    zone.id, "A", "Alliance", wallBase + 245, wallBase + 245, "rebase")
expect(rebasePlan and Lease:ValidateRemoteStablePlan(rebasePlan),
    "legal rebase plan was not stable through the dry-run")
Lease:CommitRemoteStablePlan(rebasePlan)
expect(zone._remoteCaptureLease == plannedRebaseLease
    and zone._remoteCaptureLease.lastSeen == plannedRebaseLastSeen
    and zone.status == "in_progress" and zone.owner == "Horde"
    and zone.previousOwner == "Alliance",
    "rebase plan renewed, replaced, or closed the legal wave")
local plannedRebasedView = Lease:GetPersistableView(zone)
expect(plannedRebasedView.status == "captured" and plannedRebasedView.owner == "Alliance"
    and plannedRebasedView.updatedAt == wallBase + 245,
    "rebase plan did not install the exact certified stable base")

-- Un ancien final uniquement visuel sous une nouvelle wave n'est pas un vrai
-- conflit de carte. Un G exact nettoie ce socle sans login, sans renouveler ni
-- fermer la tentative distante legitime.
resetZone()
mono = 255
local cleanupDecision = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wplancleanup", wallBase + 255,
    10, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", cleanupDecision),
    "cleanup-plan lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
zone.holdTimeElapsed, zone.updatedAt = 10, wallBase + 255
zone._captureFinalUnattested = true
zone._remoteCaptureLease.base.status = "captured"
zone._remoteCaptureLease.base.owner = "Horde"
zone._remoteCaptureLease.base.capturedTime = wallBase + 250
zone._remoteCaptureLease.base.updatedAt = wallBase + 250
zone._remoteCaptureLease.base._captureFinalUnattested = true
zone._remoteCaptureLease.base._captureFinalUnattestedOriginKey = "old"
zone._remoteCaptureLease.base._captureFinalUnattestedWaveId = "oldwave"
local cleanupLease = zone._remoteCaptureLease
local cleanupLastSeen = cleanupLease.lastSeen
expect(Lease:RemoteStableNeedsCanonicalRebase(
    zone, "A", "Alliance", wallBase - 50, wallBase - 50),
    "visual-final base divergence was not classified for cleanup")
local partialFinalPlan = Lease:PrepareRemoteStablePlan(
    zone.id, "A", "Alliance", wallBase - 50, wallBase - 50, "preserve")
expect(partialFinalPlan and Lease:ValidateRemoteStablePlan(partialFinalPlan),
    "a partial exact wire let raw visual-final fields veto the live wave")
Lease:CommitRemoteStablePlan(partialFinalPlan)
expect(cleanupLease.base.owner == "Horde"
    and cleanupLease.base._captureFinalUnattested,
    "partial preserve unexpectedly certified or rewrote the visual-final base")
local cleanupPlan = Lease:PrepareRemoteStablePlan(
    zone.id, "A", "Alliance", wallBase - 50, wallBase - 50, "cleanup")
expect(cleanupPlan and Lease:ValidateRemoteStablePlan(cleanupPlan),
    "certified cleanup plan required login or failed validation")
Lease:CommitRemoteStablePlan(cleanupPlan)
expect(zone._remoteCaptureLease == cleanupLease
    and cleanupLease.lastSeen == cleanupLastSeen and zone.status == "in_progress"
    and zone.owner == "Horde" and zone.previousOwner == "Alliance"
    and not zone._captureFinalUnattested
    and not cleanupLease.base._captureFinalUnattested,
    "cleanup plan closed/renewed the wave or retained the old visual final")

-- Si les prerequis du snapshot staged interdisent la capture, Sync choisit
-- close : le module restaure le socle, tombstone la wave, et n'emet rien.
resetZone()
mono = 260
local prereqCloseDecision = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wprereqclose", wallBase + 260,
    11, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", prereqCloseDecision),
    "prerequisite-close lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
zone.holdTimeElapsed, zone.updatedAt = 11, wallBase + 260
local sentBeforePrereqClose = #sent
local prereqClosePlan = Lease:PrepareRemoteStablePlan(
    zone.id, "A", "Alliance", wallBase - 50, wallBase - 50, "close")
expect(prereqClosePlan and Lease:ValidateRemoteStablePlan(prereqClosePlan),
    "prerequisite-close plan was not stable through the dry-run")
local leaseEnds = {}
Overlord.Sync.NoteEnemyCaptureLeaseEnd = function(_, faction, outcome)
    leaseEnds[#leaseEnds + 1] = tostring(faction) .. " " .. tostring(outcome)
end
Lease:CommitRemoteStablePlan(prereqClosePlan)
Overlord.Sync.NoteEnemyCaptureLeaseEnd = nil
expect(#leaseEnds == 1 and leaseEnds[1] == "Horde closedByMapSnapshot",
    "a snapshot close was not counted for /ov network: " .. table.concat(leaseEnds, ","))
expect(not zone._remoteCaptureLease and zone.status == "captured"
    and zone.owner == "Alliance" and #sent == sentBeforePrereqClose,
    "close plan did not restore the stable base locally and silently")
expect(Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wprereqclose", wallBase + 261,
    12, 0, 120, nil, "Bob") == nil,
    "closed prerequisite-invalid wave was not tombstoned")
-- Notre carte a pu rater la prise precedente : la finale authentifiee de cette
-- vague reste acceptee (ses ticks non), jusqu'a la vraie marque definitive.
expect(not Lease:ShouldRejectFinal(zone, "Bob", "wprereqclose"),
    "a snapshot-closed wave's final was refused")
Lease:TombstoneFinalWave(zone.id, "Bob", "wprereqclose")
expect(Lease:ShouldRejectFinal(zone, "Bob", "wprereqclose"),
    "a finalized wave could be finalized again after a snapshot close")

-- Si le owner stable exact est deja l'attaquant, l'orange est obsolete. Le
-- rebase_close installe d'abord ce terminal certifie, puis ferme/tombstone la
-- tentative sans inventer de capture locale ni de recompense.
resetZone()
mono = 270
local ownerCloseDecision = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wownerclose", wallBase + 270,
    12, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", ownerCloseDecision),
    "owner-close lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
zone.holdTimeElapsed, zone.updatedAt = 12, wallBase + 270
zone._loginSyncUnconfirmed = true
local sentBeforeOwnerClose = #sent
local consumedBeforeOwnerClose = consumed
local ownerClosePlan = Lease:PrepareRemoteStablePlan(
    zone.id, "H", "Horde", wallBase + 265, wallBase + 265, "rebase_close")
expect(ownerClosePlan and Lease:ValidateRemoteStablePlan(ownerClosePlan),
    "owner-close plan was not stable through the dry-run")
Lease:CommitRemoteStablePlan(ownerClosePlan)
expect(not zone._remoteCaptureLease and zone.status == "captured"
    and zone.owner == "Horde" and zone.capturedTime == wallBase + 265
    and #sent == sentBeforeOwnerClose and consumed == consumedBeforeOwnerClose,
    "rebase_close did not install the terminal silently or leaked a reward")
expect(Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wownerclose", wallBase + 271,
    13, 0, 120, nil, "Bob") == nil,
    "owner-completed wave was not tombstoned")

-- Une Barricade exige une position exacte puis un ack ZS 180 du capteur. La
-- proposition seule n'est pas une consommation irreversible.
resetZone()
mono = 300
physicalEnabled, physicalName, physicalFaction = true, "Bob", "Horde"
local barricadeDecision = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wbarricade", wallBase + 300, 15, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", barricadeDecision), "barricade lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
expect(not Lease:MaybeConsumeBarricade(
    zone, "Horde", "Bob", barricadeDecision, false),
    "single direct packet consumed Barricade")
expect(consumed == 0, "Barricade consumption counter changed without corroboration")
barricadeActive = false
expect(not Lease:MaybeConsumeBarricade(
    zone, "Horde", "Bob", barricadeDecision, true),
    "inactive Barricade was consumed")
barricadeActive = true
zone.holdTimeRequired = 30
local sentBeforeBarrier = #sent
expect(not Lease:MaybeConsumeBarricade(
    zone, "Horde", "Bob", barricadeDecision, true),
    "Barricade was consumed before capper ack")
expect(consumed == 0 and #sent == sentBeforeBarrier + 1,
    "Barricade proposal was not emitted without consumption")
mono = 305
local barrierAck = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wbarricade", time(), 20, 0, 180, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", barrierAck), "Barricade ack was rejected")
zone._remoteCaptureLease.barrierAcknowledged = true -- simule le CB A lie au defenseur selectionne
expect(Lease:MaybeConsumeBarricade(
    zone, "Horde", "Bob", barrierAck, true),
    "acknowledged Barricade was not consumed")
expect(consumed == 1, "Barricade consumption was not one-shot")
expect(zone.holdTimeRequired == 180,
    "Barricade increase started from an untrusted wire requirement")

-- Une Barricade vue trop tard ne depense rien et ne modifie pas le contrat.
resetZone()
mono = 330
local lateBarrier = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wlatebarrier", time(), 25, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", lateBarrier), "late wave missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
local consumedBeforeLate = consumed
expect(not Lease:MaybeConsumeBarricade(
    zone, "Horde", "Bob", lateBarrier, true), "late Barricade was proposed")
expect(consumed == consumedBeforeLate and zone.holdTimeRequired == 120,
    "late Barricade consumed or changed the timer")
physicalEnabled = false

-- Un quorum ancien ne blanchit jamais les valeurs directes suivantes.
resetZone()
mono = 350
Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wsticky", wallBase + 350, 20, 0, 120, nil, "RelaySix")
Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wsticky", wallBase + 350, 20, 0, 120, nil, "RelaySeven")
local stickyOrigin = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wsticky", wallBase + 350, 20, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", stickyOrigin), "direct sticky lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
mono = 351
local stickyDirect = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wsticky", wallBase + 351, 21, 0, 120, nil, "Bob")
expect(stickyDirect and stickyDirect.direct, "fresh direct value rejected")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", stickyDirect), "fresh direct value rejected")
local consumedBeforeSticky = consumed
expect(not Lease:MaybeConsumeBarricade(
    zone, "Horde", "Bob", stickyDirect, false),
    "ignored relays authorized a new irreversible value")
expect(consumed == consumedBeforeSticky, "ignored relays consumed Barricade")

-- Apres le soft-TTL, prendre localement la releve d'un overlay non corrobore
-- restaure la base et demarre une vraie tentative locale, sans heriter les
-- timer/kills/requis injectes. Un bail direct encore frais reste protege.
resetZone()
mono = 380
zone.owner = "Horde"
local untrustedTakeover = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", "wtakeover", wallBase + 380, 80, 99, 500, nil, "Alice")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", untrustedTakeover),
    "untrusted takeover lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
zone.holdTimeElapsed, zone.holdTimeRequired, zone.killsCurrent = 80, 500, 99
expect(Lease:PromoteRemoteToLocal(zone) == nil,
    "a fresh direct lease allowed an unauthenticated local takeover")
mono = 456
local takeoverWave = Lease:PromoteRemoteToLocal(zone)
expect(takeoverWave and zone.status == "in_progress" and zone.owner == "Alliance"
    and zone.previousOwner == "Horde", "takeover did not start a fresh local attempt")
expect(zone.holdTimeElapsed == 0 and zone.holdTimeRequired == 120 and zone.killsCurrent == 4,
    "takeover inherited uncorroborated gameplay values")
expect(zone._localCaptureBase and zone._localCaptureBase.owner == "Horde",
    "takeover lost its confirmed base")

-- La fin locale tombstone sa generation : un relais tardif ne la ressuscite pas.
Lease:ClearLocal(zone)
mono = 457
local lateLocal = Lease:ValidateProgress(
    zone.id, "Alliance", "LocalHero", takeoverWave, wallBase + 457, 1, 0, 120, nil, "LocalHero")
expect(lateLocal == nil, "cleared local wave was not tombstoned")

-- Kills/requis corroborés restent sûrs, mais un hold ancien ne survit jamais a
-- un tick direct non corrobore : il a pu reculer pendant une contestation.
resetZone()
mono = 470
zone.owner = "Horde"
Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", "wtrusted", wallBase + 470, 70, 7, 180, nil, "WitnessOne")
Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", "wtrusted", wallBase + 470, 65, 6, 180, nil, "WitnessTwo")
local trustedOrigin = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", "wtrusted", wallBase + 470, 60, 5, 180, nil, "Alice")
expect(trustedOrigin and trustedOrigin.direct, "direct takeover origin missing")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", trustedOrigin),
    "direct takeover lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
zone.holdTimeElapsed, zone.holdTimeRequired, zone.killsCurrent = 60, 180, 5
mono = 471
local laterUntrusted = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", "wtrusted", wallBase + 471, 65, 99, 30, nil, "Alice")
expect(laterUntrusted and laterUntrusted.direct
    and laterUntrusted.kills == 0 and laterUntrusted.holdReq == nil,
    "later direct tick did not retain normalized fields")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", laterUntrusted),
    "later direct tick was rejected")
zone.holdTimeElapsed = 65
expect(Lease:PromoteRemoteToLocal(zone) == nil,
    "a fresh direct tick allowed an unauthenticated local takeover")
mono = 547
Lease:PromoteRemoteToLocal(zone)
expect(zone.holdTimeElapsed == 0 and zone.killsCurrent == 4
    and zone.holdTimeRequired == 120,
    "takeover reused network hold/kills/requirement")
Lease:ClearLocal(zone)

-- Un autre capteur ne peut pas evincer un bail frais sur un simple restart a 0.
-- Si le ZR a ete rate, le handoff direct devient possible apres le soft-TTL.
resetZone()
mono = 560
local incumbent = Lease:ValidateProgress(
    zone.id, "Horde", "Bob", "wfresh", wallBase + 560, 50, 0, 120, nil, "Bob")
expect(Lease:AdoptRemote(zone, "Horde", "Bob", incumbent), "incumbent lease missing")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Horde", "Alliance"
zone.holdTimeElapsed = 50
mono = 561
local freshEviction = Lease:ValidateProgress(
    zone.id, "Horde", "Charlie", "wfresh2", wallBase + 561, 0, 0, 120, nil, "Charlie")
expect(not Lease:AdoptRemote(zone, "Horde", "Charlie", freshEviction),
    "fresh lease was evicted by another direct origin")
mono = 636
local softHandoff = Lease:ValidateProgress(
    zone.id, "Horde", "Charlie", "wfresh2", wallBase + 636, 51, 0, 120, nil, "Charlie")
expect(Lease:AdoptRemote(zone, "Horde", "Charlie", softHandoff),
    "soft-expired direct handoff was rejected")

-- Une finale directe terminee rend sa vague non rejouable sans vote temoin.
resetZone()
physicalEnabled = true
physicalName, physicalFaction = "Alice", "Alliance"
zone.owner = "Horde"
local witnessedWave = "wwitnessed"
mono = 700
local directSample = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", witnessedWave, time(), 0, 0, 120,
    nil, "Alice")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", directSample),
    "direct wave was rejected")
expect(Lease:TombstoneFinalWave(zone.id, "Alice", witnessedWave),
    "final wave could not be tombstoned")
expect(Lease:ShouldRejectFinal(zone, "Alice", witnessedWave),
    "tombstoned final replay was accepted")

-- Une exigence locale prolongee (Barricade) survit a la finale directe : le dernier
-- sample et la duree observee doivent eux aussi approcher 180.
resetZone()
mono = 800
zone._remoteCaptureLease = {
    owner = "Alliance", originKey = "alice", waveId = "wrequired",
    localRequired = 180, lastHold = 110, openedAt = 800, openedHold = 0,
}
expect(not Lease:FinalSatisfiesLocalRequirement(
    zone, "Alliance", "Alice", "wrequired", 180),
    "local 180 requirement accepted a terminal at 120")
mono = 970
zone._remoteCaptureLease.lastHold = 170
expect(Lease:FinalSatisfiesLocalRequirement(
    zone, "Alliance", "Alice", "wrequired", 180),
    "mature local 180 requirement rejected the terminal")
-- A Barricade consumed here still binds the capture: another capturer's final does
-- not end it (1.8.2 only opened the case without a Barricade).
expect(not Lease:FinalSatisfiesLocalRequirement(zone, "Alliance", "Bob", "wother", 180),
    "another capturer's final ended a capture held back by our Barricade")
-- 1.4.2: the hold is projected since the last tick (cross-faction ticks arrive every
-- 15-60 s), bounded by the observed duration. Without a tick date, no projection.
mono = 900
zone._remoteCaptureLease = {
    owner = "Alliance", originKey = "alice", waveId = "wproj",
    localRequired = 120, lastHold = 70, openedAt = 790, openedHold = 0,
}
expect(not Lease:FinalSatisfiesLocalRequirement(zone, "Alliance", "Alice", "wproj", 120),
    "stale hold without tick date accepted a terminal")
zone._remoteCaptureLease.lastSeen = 850
expect(Lease:FinalSatisfiesLocalRequirement(zone, "Alliance", "Alice", "wproj", 120),
    "hold projected since the last tick rejected the terminal")
zone._remoteCaptureLease.openedAt = 860 -- observed 40 s only: projection cannot exceed it
expect(not Lease:FinalSatisfiesLocalRequirement(zone, "Alliance", "Alice", "wproj", 120),
    "projection exceeded the observed duration")
zone.holdAuthorityLocal = true
zone._localCaptureWaveId = "wlocal"
expect(Lease:ShouldRejectFinal(zone, "Alice", "wforeign"),
    "foreign final overwrote local physical authority")
zone._remoteCaptureLease = nil
zone.holdAuthorityLocal = nil
zone._localCaptureWaveId = nil
physicalEnabled = false

-- Un temoin designe peut etre hors du front : le GUID/wave/requis et la duree
-- sont lies aux heartbeats directs, sans jamais fabriquer une preuve physique.
resetZone()
zone.owner = "Horde"
local networkWave = "wnetwork"
mono = 1199
local wrongNetworkSlot = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", networkWave, time(), 0, 0, 120,
    nil, "Alice", "Player-1-ALICE", "W2", "a1b2c3d4")
expect(wrongNetworkSlot and wrongNetworkSlot.direct
    and not wrongNetworkSlot.networkDesignated,
    "a receiver accepted a W slot that did not match its deterministic rank")
for hold = 0, 120, 15 do
    mono = 1200 + hold
    local sample = Lease:ValidateProgress(
        zone.id, "Alliance", "Alice", networkWave, time(), hold, 0, 120,
        nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3d4")
    expect(sample and sample.direct and sample.networkDesignated
        and sample.networkOriginGuid == "Player-1-ALICE"
        and sample.networkWitnessSlot == 1
        and sample.networkWitnessPeer == "WitnessTwo"
        and sample.networkWitnessRouteSize == 2
        and sample.networkWitnessBaseline == 0
        and sample.networkWitnessPredecessorKey == "witnesstwo"
        and sample.networkWitnessSuccessorKey == "witnesstwo",
        "designated remote heartbeat did not derive and bind the frozen ring")
    expect(Lease:AdoptRemote(zone, "Alliance", "Alice", sample),
        "designated remote heartbeat was rejected")
    zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
    zone.holdTimeElapsed, zone.updatedAt = hold, time()
end
expect(zone._remoteCaptureLease.networkProof ~= nil,
    "complete designated network progress was not retained")

-- Le ZS large peut arriver avant son W de meme version. Le W ouvre quand meme
-- la preuve, un paquet ordinaire ne la casse pas, une perte et une livraison en
-- rafale restent valides, et le final n'exige pas un artificiel sample hold=120.
resetZone()
zone.owner = "Horde"
local delayedWave = "wdelayednetwork"
mono = 2000
local broadStart = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", delayedWave, wallBase + 2000, 0, 0, 120,
    nil, "Alice", "Player-1-ALICE")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", broadStart),
    "ordinary opening heartbeat was rejected")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
mono = 2001
local markedStart = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", delayedWave, wallBase + 2000, 0, 0, 120,
    nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3d5")
expect(Lease:ObserveNetworkProgress(zone, "Alliance", markedStart),
    "same-version W did not open its independent proof")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", markedStart),
    "same-version W was not accepted idempotently")

mono = 2016
local marked15 = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", delayedWave, wallBase + 2015, 15, 0, 120,
    nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3d5")
Lease:ObserveNetworkProgress(zone, "Alliance", marked15)
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", marked15),
    "second W was rejected")

-- Un ZS non marque plus recent ne doit pas effacer le GUID/slot W.
mono = 2031
local broad30 = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", delayedWave, wallBase + 2030, 30, 0, 120,
    nil, "Alice")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", broad30),
    "ordinary progress update was rejected")
expect(zone._remoteCaptureLease.networkProof
    and zone._remoteCaptureLease.networkProof.peerName == "WitnessTwo",
    "ordinary ZS or peer omission destroyed network routing proof")

-- W30 a ete retarde jusqu'a W45 : gap de 30 s puis deux callbacks meme frame.
mono = 2046
for _, row in ipairs({ { 2030, 30 }, { 2045, 45 } }) do
    local sample = Lease:ValidateProgress(
        zone.id, "Alliance", "Alice", delayedWave, wallBase + row[1], row[2], 0, 120,
        nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3d5")
    expect(Lease:ObserveNetworkProgress(zone, "Alliance", sample),
        "delayed/batched W did not advance its proof")
    Lease:AdoptRemote(zone, "Alliance", "Alice", sample)
end
for _, row in ipairs({ { 2061, 2060, 60 }, { 2076, 2075, 75 },
    { 2091, 2090, 90 }, { 2106, 2105, 105 } }) do
    mono = row[1]
    local sample = Lease:ValidateProgress(
        zone.id, "Alliance", "Alice", delayedWave, wallBase + row[2], row[3], 0, 120,
        nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3d5")
    Lease:ObserveNetworkProgress(zone, "Alliance", sample)
    Lease:AdoptRemote(zone, "Alliance", "Alice", sample)
end
mono = 2121
expect(zone._remoteCaptureLease.networkProof
    and zone._remoteCaptureLease.networkProof.lastHold >= 105,
    "one missed W discarded otherwise valid progress evidence")

-- Si seul le retry d'ouverture du dernier slot arrive (+1 s + jitter 0,24),
-- le C synchrone peut preceder le W final sans effacer une preuve quasi mature.
resetZone()
zone.owner = "Horde"
local retryWave = "wopeningretry"
mono = 2601.24
local retryStart = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", retryWave, wallBase + 2600, 0, 0, 120,
    nil, "Alice", "Player-1-ALICE", "W3", "a1b2c3d6")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", retryStart),
    "opening retry could not start network proof")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
for hold = 15, 105, 15 do
    mono = 2600 + hold
    local sample = Lease:ValidateProgress(
        zone.id, "Alliance", "Alice", retryWave, wallBase + 2600 + hold,
        hold, 0, 120, nil, "Alice", "Player-1-ALICE", "W3", "a1b2c3d6")
    Lease:AdoptRemote(zone, "Alliance", "Alice", sample)
end
mono = 2720
expect(zone._remoteCaptureLease.networkProof ~= nil,
    "opening retry jitter lost the targeted progress evidence")

-- Une Barricade force un W 120->180 avec retry. La preuve conserve le contrat
-- augmente puis exige bien les 180 secondes completes.
resetZone()
zone.owner = "Horde"
local barrierWave = "wnetworkbarrier"
for _, row in ipairs({ { 2800, 2800, 0, 120 }, { 2815, 2815, 15, 120 },
    { 2820, 2820, 20, 180 }, { 2845, 2845, 45, 180 },
    { 2860, 2860, 60, 180 }, { 2875, 2875, 75, 180 },
    { 2890, 2890, 90, 180 }, { 2905, 2905, 105, 180 },
    { 2920, 2920, 120, 180 }, { 2935, 2935, 135, 180 },
    { 2950, 2950, 150, 180 }, { 2965, 2965, 165, 180 } }) do
    mono = row[1]
    local sample = Lease:ValidateProgress(
        zone.id, "Alliance", "Alice", barrierWave, wallBase + row[2], row[3], 0,
        row[4], nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3d7")
    expect(Lease:AdoptRemote(zone, "Alliance", "Alice", sample),
        "network Barricade heartbeat was rejected")
    zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
end
mono = 2980
expect(zone._remoteCaptureLease.networkProof
    and zone._remoteCaptureLease.networkProof.required == 180,
    "retried 120->180 network contract was not retained")

-- Un Renfort a 60 s reste certifiable avec seulement l'ouverture et un second
-- sample : la duree totale vient de l'horloge locale, pas d'un compteur de paquets.
resetZone()
zone.owner = "Horde"
mono = 3200
local shortWave = "wshortnetwork"
local shortStart = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", shortWave, wallBase + 3200, 0, 0, 60,
    nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3da")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", shortStart),
    "short network proof did not start")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
mono = 3245
local shortLate = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", shortWave, wallBase + 3245, 45, 0, 60,
    nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3da")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", shortLate),
    "short network proof did not accept its second sample")
mono = 3260
expect(zone._remoteCaptureLease.networkProof
    and zone._remoteCaptureLease.networkProof.lastHold == 45,
    "60 second progress evidence required an impossible third heartbeat")

-- Le deuxieme round Q/NR peut retarder le premier W d'environ six secondes.
-- Le chrono part de la sonde locale deja validee, pas de la fin de negociation.
resetZone()
zone.owner = "Horde"
local secondRoundWave = "wsecondround"
mono = 4006
local secondRoundStart = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", secondRoundWave, wallBase + 4000, 0, 0, 120,
    nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3db")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", secondRoundStart),
    "second-round negotiation could not start the network proof")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
for hold = 15, 105, 15 do
    mono = 4000 + hold
    local sample = Lease:ValidateProgress(
        zone.id, "Alliance", "Alice", secondRoundWave, wallBase + 4000 + hold,
        hold, 0, 120, nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3db")
    Lease:AdoptRemote(zone, "Alliance", "Alice", sample)
end
mono = 4120
expect(zone._remoteCaptureLease.networkProof ~= nil,
    "probe negotiation time discarded the progress evidence")

-- Deux heartbeats consecutifs absents (45 s) restent toleres ; un trou de
-- transport strictement superieur a 50 s ferme la preuve.
resetZone()
zone.owner = "Horde"
mono = 2400
local gapStart = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", "wlonggap", wallBase + 2400, 0, 0, 120,
    nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3d8")
expect(Lease:AdoptRemote(zone, "Alliance", "Alice", gapStart),
    "long-gap proof did not start")
zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
mono = 2445
local toleratedGap = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", "wlonggap", wallBase + 2445, 45, 0, 120,
    nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3d8")
Lease:AdoptRemote(zone, "Alliance", "Alice", toleratedGap)
expect(zone._remoteCaptureLease.networkProof ~= nil,
    "two missed 15 second heartbeats destroyed network proof")
mono = 2496
local gapEnd = Lease:ValidateProgress(
    zone.id, "Alliance", "Alice", "wlonggap", wallBase + 2496, 90, 0, 120,
    nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3d8")
Lease:AdoptRemote(zone, "Alliance", "Alice", gapEnd)
expect(zone._remoteCaptureLease.networkProof == nil,
    "a gap over 50 seconds retained network proof")

-- Sans marquage W, la meme observation reste seulement visuelle.
resetZone()
zone.owner = "Horde"
for hold = 0, 120, 15 do
    mono = 1400 + hold
    local sample = Lease:ValidateProgress(
        zone.id, "Alliance", "Alice", "wundesigned", time(), hold, 0, 120,
        nil, "Alice", "Player-1-ALICE")
    expect(Lease:AdoptRemote(zone, "Alliance", "Alice", sample),
        "ordinary visual heartbeat was rejected")
    zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
end
expect(zone._remoteCaptureLease.networkProof == nil,
    "an undesignated observer opened network progress evidence")

-- Une progression acceleree ou un trou de transport invalide toute la preuve.
resetZone()
zone.owner = "Horde"
for _, row in ipairs({ { 1600, 0 }, { 1605, 50 }, { 1615, 60 }, { 1625, 70 } }) do
    mono = row[1]
    local sample = Lease:ValidateProgress(
        zone.id, "Alliance", "Alice", "wfastnetwork", time(), row[2], 0, 120,
        nil, "Alice", "Player-1-ALICE", "W1", "a1b2c3d9")
    expect(Lease:AdoptRemote(zone, "Alliance", "Alice", sample),
        "accelerated visual heartbeat was not adopted")
    zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
end
expect(zone._remoteCaptureLease.networkProof == nil,
    "accelerated network progress retained trusted evidence")

-- Un terminal oublie le snapshot : une expiration tardive ne peut pas le reverter.
zone.status, zone.owner, zone.capturedTime = "captured", "Horde", wallBase + 300
Lease:Complete(zone)
mono = 1000
expect(not Lease:MaybeExpire(zone), "completed lease still expired")
expect(zone.status == "captured" and zone.owner == "Horde", "completed capture reverted")

-- La capture locale emet un ZR idempotent avec un identifiant stable.
resetZone()
mono = 1100
local localWave = Lease:BeginLocal(zone)
zone.holdAuthorityLocal = true
expect(type(localWave) == "string" and localWave ~= "", "local wave missing")
local beforeRelease = #sent
expect(Lease:BroadcastLocalRelease(zone), "local ZR not sent")
expect(#sent > beforeRelease and string.find(sent[beforeRelease + 1], "ZR:", 1, true) == 1,
    "local release payload missing")
expect(not Lease:BroadcastLocalRelease(zone), "local ZR was not idempotent")

-- Une barriere login doit pouvoir conserver le ZR immutable meme si la
-- suspension nettoie ensuite la vague locale avant que Sync soit disponible.
resetZone()
mono = 1105
local deferredWave = Lease:BeginLocal(zone)
zone.holdAuthorityLocal = true
local deferredSnapshot = Lease:SnapshotLocalRelease(zone)
expect(deferredSnapshot and deferredSnapshot.waveId == deferredWave,
    "local release snapshot did not retain the wave")
local oldSend, oldChannel, oldCommunity = Overlord.Sync.Send,
    Overlord.Sync.SendToChannel, Overlord.Sync.BroadcastToRelay
Overlord.Sync.Send = function() return false end
Overlord.Sync.SendToChannel = function() return false end
Overlord.Sync.BroadcastToRelay = function() return false end
expect(not Lease:BroadcastReleaseSnapshot(deferredSnapshot)
    and zone._captureReleaseSentWave == nil,
    "failed release transport tombstoned the local wave")
zone._localCaptureWaveId = nil
zone.holdAuthorityLocal = false
Overlord.Sync.Send, Overlord.Sync.SendToChannel, Overlord.Sync.BroadcastToRelay =
    oldSend, oldChannel, oldCommunity
local deferredBefore = #sent
expect(Lease:BroadcastReleaseSnapshot(deferredSnapshot),
    "immutable release snapshot was not replayed after cleanup")
expect(#sent > deferredBefore
    and sent[deferredBefore + 1] == "ZR:" .. deferredSnapshot.payload,
    "deferred release replay changed its exact payload")
resetZone()
mono = 1110
Lease:BeginLocal(zone)
zone.holdAuthorityLocal = true
expect(Lease:BroadcastLocalRelease(zone), "local ZR setup for rotation failed")

-- Un loading hors instance conserve la capture, mais tourne la generation que
-- les observateurs viennent de tombstone via ZR.
local releasedWave = zone._localCaptureWaveId
local sentBeforeRotate = #sent
Lease:RotateReleasedLocalWaves()
expect(zone._localCaptureWaveId and zone._localCaptureWaveId ~= releasedWave,
    "released local wave was not rotated")
expect(zone._captureReleaseSentWave == nil and #sent == sentBeforeRotate + 1,
    "rotated local wave was not rebroadcast")
expect(Lease:ValidateProgress(
    zone.id, "Alliance", "LocalHero", releasedWave, wallBase + 1100,
    10, 0, 120, nil, "LocalHero") == nil,
    "rotated local wave was not tombstoned")

-- 2.1.1: the guild hears one copy of a capture. For our own side, dated after our wave opened,
-- it ends our wave too; anywhere else our wave goes on, as it always did.
resetZone()
mono = 2000
Lease:BeginLocal(zone)
zone.holdAuthorityLocal, zone.owner = true, "Alliance"
local heardThere, fromAuthor = false, false
Overlord.GuildLane = { IsActive = function() return true end, HeardHere = function() return heardThere end,
    HeardFromAuthor = function() return fromAuthor end, KeepFollowing = function() return nil end,
    NoteWaveClosed = function() end }
local dated = wallBase + 2030
mono = 2035
expect(Lease:ShouldRejectFinal(zone, "Bob", "wother", "Alliance", dated),
    "told anywhere else (anybody can whisper), another wave's final must leave ours alone")
heardThere = true
expect(Lease:ShouldRejectFinal(zone, "Bob", "wother", "Alliance", dated),
    "a copy relayed in the guild is a name anybody wrote: ours goes on")
fromAuthor = true
expect(not Lease:ShouldRejectFinal(zone, "Bob", "wother", "Alliance", dated),
    "a final said in the guild by its author ends our wave")
expect(Lease:ShouldRejectFinal(zone, "Bob", "wother", "Horde", dated),
    "the enemy's final must never end our wave")
expect(Lease:ShouldRejectFinal(zone, "Bob", "wother", "Alliance", wallBase + 1900),
    "an older final of our side must not end a wave opened since")
expect(not Lease:ShouldRejectFinal(zone, "Bob", "wother", "Alliance", wallBase + 1995),
    "a final made just before our wave opened is the same capture")
expect(Lease:ShouldRejectFinal(zone, "Bob", "wother", "Alliance", nil), "a final without a date proves nothing")
Overlord.GuildLane = nil
expect(Lease:ShouldRejectFinal(zone, "Bob", "wother", "Alliance", dated), "without the lane, as before")

-- 2.1.1: told in the guild by its author, a wave has no ticks to refute a forged release, and its
-- end comes the same way. Told there by somebody else, a relayed release ends it as before.
do
    local author = true
    Overlord.GuildLane = { HeardHere = function() return true end, HeardFromAuthor = function() return author end,
        KeepFollowing = function() return nil end, NoteWaveClosed = function() end }
    local realRelayed = Overlord.Sync.IsUnauthenticatedRelayOrigin
    local relayedNow = true
    Overlord.Sync.IsUnauthenticatedRelayOrigin = function() return relayedNow end
    local function told(wave, byAuthor)
        resetZone()
        mono = mono + 1000
        author = byAuthor
        expect(Lease:AdoptRemote(zone, "Alliance", "Bob",
            { originKey = "bob", waveId = wave, ts = wallBase + mono, hold = 5, direct = true }), "adoption failed")
        zone.status = "in_progress"
        expect(zone._remoteCaptureLease.viaGuild == true and zone._remoteCaptureLease.guildAuthor == (byAuthor or nil),
            "where the wave was told was not kept")
    end
    told("wtold1", true)
    expect(not Lease:ReceiveRelease(zone.id .. ":wtold1:Bob", "Bob"), "a relayed release was taken for its author's")
    expect(zone._remoteCaptureLease and zone._remoteCaptureLease.waveId == "wtold1", "a relayed release ended a wave told by its author")
    expect(not Lease._IsTombstoned(zone.id, "bob", "wtold1"), "a relayed release left a mark on that wave")
    relayedNow = false
    expect(Lease:ReceiveRelease(zone.id .. ":wtold1:Bob", "Bob"), "its author's release was refused")
    expect(not zone._remoteCaptureLease, "its author's release must end the wave")
    relayedNow = true
    told("wtold2", false)
    expect(Lease:ReceiveRelease(zone.id .. ":wtold2:Bob", "Bob"), "a relayed release of a relayed wave was refused")
    expect(not zone._remoteCaptureLease, "a relayed release must end a wave told by somebody else")
    Overlord.Sync.IsUnauthenticatedRelayOrigin = realRelayed
    Overlord.GuildLane = nil
end

-- 2.1.1: a sweep asks the lane too, for whoever is off the fronts: a wave told in the guild has no
-- ticks, and would die at 150 s however long it still has to run.
resetZone()
mono = 3000
expect(Lease:AdoptRemote(zone, "Alliance", "Bob",
    { originKey = "bob", waveId = "wsilent", ts = wallBase + 3000, hold = 10 }), "adoption failed")
zone.status = "in_progress"
local stillFollowed = 160
Overlord.GuildLane = { KeepFollowing = function() return stillFollowed end, NoteWaveClosed = function() end }
mono = 3000 + 151
expect(not Lease:MaybeExpire(zone), "a wave the lane still follows must not expire")
-- Any later tick of the wave, a carrier's answer to a poll, corrects its clock.
expect(zone._remoteCaptureLease.tickAt == 3000 and zone._remoteCaptureLease.tickHold == 10, "the clock starts with the wave")
expect(Lease:AdoptRemote(zone, "Alliance", "Bob",
    { originKey = "bob", waveId = "wsilent", ts = wallBase + 3100, hold = 5 }), "same wave refused")
expect(zone._remoteCaptureLease.tickAt == 3151 and zone._remoteCaptureLease.tickHold == 5, "a later tick must correct the clock")
expect(zone._remoteCaptureLease.openedAt == 3000, "the wave still opened when it opened")
Lease:AdoptRemote(zone, "Alliance", "Bob", { originKey = "bob", waveId = "wsilent", ts = wallBase + 3050, hold = 70 })
expect(zone._remoteCaptureLease.tickHold == 5, "an older copy must not move the clock")
stillFollowed = nil
mono = 3151 + 151
expect(Lease:MaybeExpire(zone), "past its end, silence counts again")
Overlord.GuildLane = nil

-- 2.2.2: a copy told late (hands of the member list, an answer to a pull) starts the clock from its
-- projected hold, and a wave past its clock that nobody renews ends after SOFT_TTL of silence, not
-- HARD_TTL: a finished siege told late stayed orange for minutes.
resetZone()
mono = 4000
expect(Lease:AdoptRemote(zone, "Alliance", "Bob",
    { originKey = "bob", waveId = "wlate", ts = wallBase + 3940, hold = 10, observerDisplayHold = 70 }), "late adoption failed")
zone.status = "in_progress"
expect(zone._remoteCaptureLease.tickHold == 70 and zone._remoteCaptureLease.openedHold == 70,
    "the clock must start from the projected hold")
-- (the clock reaches 120 + 15 at 4000 + 65: before that, silence is not an end)
mono = 4000 + 60
expect(not Lease:MaybeExpire(zone), "a wave still inside its clock expired")
mono = 4000 + 66
expect(Lease:MaybeExpire(zone), "a wave past its clock and silent must end before HARD_TTL")
-- A wave that keeps ticking keeps its clock young.
resetZone()
mono = 5000
expect(Lease:AdoptRemote(zone, "Alliance", "Bob",
    { originKey = "bob", waveId = "wtick", ts = wallBase + 5000, hold = 10, observerDisplayHold = 10 }), "adoption failed")
zone.status = "in_progress"
mono = 5130
expect(Lease:AdoptRemote(zone, "Alliance", "Bob",
    { originKey = "bob", waveId = "wtick", ts = wallBase + 5130, hold = 140, observerDisplayHold = 140 }), "tick refused")
mono = 5140
expect(not Lease:MaybeExpire(zone), "a ticking wave expired")
-- A projection that is not a number changes nothing.
resetZone()
mono = 6000
expect(Lease:AdoptRemote(zone, "Alliance", "Bob",
    { originKey = "bob", waveId = "wnan", ts = wallBase + 6000, hold = 10, observerDisplayHold = 0 / 0 }), "adoption failed")
expect(zone._remoteCaptureLease.tickHold == 10, "a NaN projection moved the clock")

-- A sender's date and display hold buy no more than the time the state really spent on the way:
-- the lag is bounded by the age of the stamp and by what is left of the required hold.
resetZone()
mono = 7000
expect(Lease:AdoptRemote(zone, "Alliance", "Bob",
    { originKey = "bob", waveId = "wforge1", ts = wallBase + 6995, hold = 10, observerDisplayHold = 110,
      observerDisplayAt = wallBase + 7000 }), "adoption failed")
expect(zone._remoteCaptureLease.tickHold == 15 and zone._remoteCaptureLease.openedHold == 15,
    "an inflated display hold moved the clock past the age of the stamp: " .. tostring(zone._remoteCaptureLease.tickHold))
-- Late by 90 s with 100 s of hold: the lag stops at the required hold, never past it.
resetZone()
mono = 7100
expect(Lease:AdoptRemote(zone, "Alliance", "Bob",
    { originKey = "bob", waveId = "wforge2", ts = wallBase + 7010, hold = 100, observerDisplayHold = 190,
      observerDisplayAt = wallBase + 7100 }), "adoption failed")
local forged = zone._remoteCaptureLease
expect(forged.tickHold <= forged.effectiveRequired,
    "a late copy completed the wave on its own: " .. tostring(forged.tickHold) .. "/" .. tostring(forged.effectiveRequired))
-- No stamp: no age, no lag. The same wave ticking again keeps the same bound.
resetZone()
mono = 7200
expect(Lease:AdoptRemote(zone, "Alliance", "Bob",
    { originKey = "bob", waveId = "wforge3", ts = 0, hold = 10, observerDisplayHold = 90 }), "adoption failed")
expect(zone._remoteCaptureLease.tickHold == 10, "a copy without a date got a lag")
expect(Lease:AdoptRemote(zone, "Alliance", "Bob",
    { originKey = "bob", waveId = "wforge3", ts = wallBase + 7195, hold = 20, observerDisplayHold = 120,
      observerDisplayAt = wallBase + 7200 }), "tick refused")
expect(zone._remoteCaptureLease.tickHold == 25, "a tick's inflated display hold moved the clock: "
    .. tostring(zone._remoteCaptureLease.tickHold))

-- 2.12.1: a capture finished on another layer while we run our own on the same point.
do
    local GRP = { ["Mate"] = true }
    local realGroup, realRelayed = Lease.IsGroupMember, Overlord.Sync.IsUnauthenticatedRelayOrigin
    Lease.IsGroupMember = function(_, name) return GRP[name] == true end
    local relayed = false
    Overlord.Sync.IsUnauthenticatedRelayOrigin = function() return relayed end
    local function ours()
        resetZone()
        mono = 9000
        zone.status, zone.owner, zone.previousOwner = "captured", "Horde", nil
        zone._localCaptureBase = { status = "captured", owner = "Horde", capturedTime = wallBase - 50 }
        zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
        zone.holdAuthorityLocal, zone._localCaptureWaveId, zone._localCaptureOpenedAt = true, "wours", 8950
        zone.isHolding = true
    end
    local dated = wallBase + 8990
    -- A member of our group, first-hand, dated since ours opened: his capture ends ours.
    ours()
    expect(not Lease:ShouldRejectFinal(zone, "Mate", "wmate", "Alliance", dated), "a group mate's capture was refused")
    expect(Lease:ShouldRejectFinal(zone, "Mate", "wmate", "Horde", dated), "the other side's capture ended ours")
    expect(Lease:ShouldRejectFinal(zone, "Mate", "wmate", "Alliance", wallBase + 8900), "a capture from before ours ended it")
    expect(Lease:ShouldRejectFinal(zone, "Somebody", "wsome", "Alliance", dated), "a stranger's capture ended ours")
    relayed = true
    expect(Lease:ShouldRejectFinal(zone, "Mate", "wmate", "Alliance", dated), "a relayed copy, that anybody can write, ended ours")
    relayed = false
    -- Anybody else's: ours goes on, on the new owner and date.
    expect(Lease:MoveLocalBase(zone, "Alliance", dated), "the owner under our capture did not move")
    expect(zone.status == "in_progress" and zone.holdAuthorityLocal and zone._localCaptureWaveId == "wours", "our capture stopped")
    expect(zone._localCaptureBase.owner == "Alliance" and zone._localCaptureBase.capturedTime == dated
        and zone.previousOwner == "Alliance" and zone.capturedTime == dated, "the point would go back to the former owner")
    expect(not Lease:MoveLocalBase(zone, "Horde", dated), "an entry not newer moved it")
    expect(not Lease:MoveLocalBase(zone, "Horde", nil) and not Lease:MoveLocalBase(zone, nil, dated + 5), "no owner or no date moved it")
    zone.holdAuthorityLocal = nil
    expect(not Lease:MoveLocalBase(zone, "Horde", dated + 5), "a point we are not capturing moved")
    -- The same under an assault of the other side we follow: the point keeps its owner, on the later date.
    resetZone()
    mono = 9000
    zone.status, zone.owner, zone.previousOwner, zone.capturedTime = "in_progress", "Alliance", "Horde", wallBase + 8900
    zone._remoteCaptureLease = { owner = "Alliance", originKey = "al", waveId = "wal", lastSeen = mono, openedAt = mono - 5,
        base = { status = "captured", owner = "Horde", capturedTime = wallBase + 8900 } }
    expect(not Lease:FinalSatisfiesLocalRequirement(zone, "Horde", "Wade", "wwade", 120), "it ended the assault we follow")
    expect(not Lease:MoveFollowedBase(zone, "Wade", "Alliance", dated), "the assailant's own side moved the base")
    expect(not Lease:MoveFollowedBase(zone, "Al", "Horde", dated), "the followed player named for the other side")
    expect(not Lease:MoveFollowedBase(zone, "Wade", "Horde", wallBase + 8900), "a date not newer")
    expect(Lease:MoveFollowedBase(zone, "Wade", "Horde", dated), "the later capture of the holder's side was dropped")
    expect(zone.status == "in_progress" and zone.owner == "Alliance" and zone._remoteCaptureLease.waveId == "wal", "the assault stopped")
    expect(zone._remoteCaptureLease.base.capturedTime == dated and zone.capturedTime == dated
        and Lease:GetPersistableView(zone).capturedTime == dated, "the map keeps the former date")
    Lease.IsGroupMember, Overlord.Sync.IsUnauthenticatedRelayOrigin = realGroup, realRelayed
    resetZone()
end

print("zone_capture_lease: ok")
