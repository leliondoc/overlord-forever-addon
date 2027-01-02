-- 2.4.0: defenders a capturer cannot see, captures that wait for each other, and a capture of the
-- other faction followed by its clock (ZoneDefense.lua, ZoneCaptureLease.lua).
-- Ashenvale, 2026-11-10: five defenders on Dor'danil, a capturer on another layer, a siege of
-- Splintertree cancelled again and again.
local mono, wall = 1000, 1800000000
function GetTime() return mono end
function time() return wall + math.floor(mono) end
function strsplit(sep, value)
    local fields, start = {}, 1
    while true do
        local at = value:find(sep, start, true)
        if not at then break end
        fields[#fields + 1] = value:sub(start, at - 1)
        start = at + #sep
    end
    fields[#fields + 1] = value:sub(start)
    return unpack(fields)
end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end,
    NewTimer = function() return { Cancel = function() end } end }
C_Map = { GetBestMapForUnit = function() return 1 end, GetPlayerMapPosition = function() return nil end }
function UnitExists() return false end
function UnitIsPlayer() return false end
function UnitFactionGroup() return nil end
function UnitGUID(unit) return unit == "player" and "Player-1-LOCALHERO" or nil end

local printed, sent, refreshes = {}, {}, 0
local blocked, friendly, visibleEnemy = false, 3, 0
local function point(id, owner, extra)
    local z = { id = id, name = id, status = "captured", owner = owner, capturedTime = wall - 500,
        updatedAt = wall - 500, holdTimeElapsed = 0, holdTimeRequired = 120, center = { 50, 50 }, radius = 5 }
    for k, v in pairs(extra or {}) do z[k] = v end
    return z
end
-- Our capital, two back points of ours, the other faction's capital (needs every other point).
local home, back, flank = point("home", "Alliance", { isCapital = true }), point("back", "Alliance"), point("flank", "Alliance")
local capital = point("zcapital", "Horde", { isCapital = true })
local zones = { home = home, back = back, flank = flank, zcapital = capital }
local prereqs = { home = {}, back = { "home" }, flank = { "home" }, zcapital = { "back", "flank" } }

Overlord = { PlayerFaction = "Alliance", L = {}, InActiveFront = true,
    UI = { RequestRefresh = function() end }, Shard = { currentShardID = 7000, layerEpoch = 0, proven = {},
        IsOurLayer = function(self, id) return id == self.currentShardID or self.proven[id] == true end,
        ValidMark = function(_, id) return type(id) == "number" and id >= 1000 and id or nil end },
    ZoneDatabase = { home, back, flank, capital } }
function Overlord:PrintNotification(text) printed[#printed + 1] = text end
Overlord.ServerNow = function() return wall + mono end
Overlord.Sync = {
    GetCaptureContributorDedupKey = function(_, name) return type(name) == "string" and name ~= "" and name:lower() or nil end,
    CaptureContributorMatchesSender = function(self, a, b)
        return self:GetCaptureContributorDedupKey(a) == self:GetCaptureContributorDedupKey(b)
    end,
    GetPlayerFullName = function() return "Local Hero" end,
    IsSenderLocalPlayer = function(_, name) return name == "Local Hero" end,
    BroadcastToRelay = function(_, kind, payload) sent[#sent + 1] = kind .. ":" .. payload; return 1 end,
    OnRemoteCaptureLeaseEnded = function() end,
}
Overlord.Zones = {
    GetZone = function(_, id) return zones[id] end,
    GetBaseZoneFixedOwner = function() return nil end,
    GetCurrentPlayerZone = function() return nil end,
    GetMapAspectRatio = function() return 1 end,
    GetPrereqZoneIdsForAttacker = function(_, id) return prereqs[id] end,
    UpdateAvailableZones = function() refreshes = refreshes + 1 end,
}
Overlord.Fronts = {
    Order = { "test" },
    GetFront = function() return { zones = Overlord.ZoneDatabase } end,
    GetZone = function(_, id) return zones[id], { id = "test" } end,
    GetMapID = function() return 1 end,
    GetEnemyCapitalId = function() return "zcapital" end,
}
Overlord.ZoneControl = {
    IsPlayerInNonCaptureStateForSync = function() return blocked end,
    ScanNearbyPlayers = function() return friendly, 0 end,
    GetCachedScan = function() return { visibleEnemy = visibleEnemy } end,
}
dofile("ZoneCaptureLease.lua")
dofile("ZoneDefense.lua")
local Lease, Defense = Overlord.CaptureLease, Overlord.ZoneDefense
assert(Lease and Defense, "the modules did not load")

-- A capture of `zone` by the other faction, as Sync materialises it.
local function enemyWave(zone, capturer, wave, hold, sender)
    local decision = Lease:ValidateProgress(zone.id, "Horde", capturer, wave, wall + mono - 0, hold, 0, 120, 3, sender or capturer)
    assert(decision, "fixture: the capturer's progress was refused")
    assert(Lease:AdoptRemote(zone, "Horde", capturer, decision), "fixture: the lease was not opened")
    zone.status, zone.owner, zone.previousOwner, zone.holdTimeElapsed = "in_progress", "Horde", "Alliance", hold
    return zone._remoteCaptureLease
end
local function restore(zone, owner)
    Lease:ExpireRemote(zone, "release")
    zone._remoteCaptureLease = nil
    zone.status, zone.owner, zone.previousOwner, zone.holdTimeElapsed = "captured", owner, nil, 0
    zone.holdAuthorityLocal, zone.isHolding, zone._localCaptureWaveId, zone._localCaptureOpenedAt = nil, nil, nil, nil
    zone._chainFrozen = nil
end

-- ---------------------------------------------------------------------------
-- A capture of the other faction is followed by its clock
-- ---------------------------------------------------------------------------
do
    local lease = enemyWave(back, "Hugo Sky", "wclock", 5)
    assert(lease.toldLive == true, "a wave heard as it began must count as told live")
    assert(lease.startedTs == wall + 1000 - 5, "the wave's start on the server's clock: " .. tostring(lease.startedTs))
    assert(Lease:FollowedByClock(back), "a wave of the other faction is followed by its clock")
    -- Its clock ends at 1000 + 120 - 5 = 1115, and two minutes of overtime.
    mono = 1160
    assert(not Lease:MaybeExpire(back), "160 s of silence ended a wave inside its overtime")
    mono = 1234
    assert(not Lease:MaybeExpire(back), "ended before its clock and two minutes")
    mono = 1236
    assert(Lease:MaybeExpire(back), "past its clock and two minutes, still followed")
    assert(back.status == "captured" and back.owner == "Alliance", "the point did not go back to its owner")
    -- Told again along the way (a siege): the clock runs from that word.
    mono = 2000
    lease = enemyWave(back, "Hugo Sky", "wbeat", 5)
    mono = 2060
    local later = Lease:ValidateProgress(back.id, "Horde", "Hugo Sky", "wbeat", wall + 2060, 20, 0, 120, 3, "Hugo Sky")
    assert(later and Lease:AdoptRemote(back, "Horde", "Hugo Sky", later), "a later word of the same wave was refused")
    -- 2060 + 120 - 20 = 2160, and two minutes: 2280. Silence alone (150 s at 2210) proves nothing.
    mono = 2215
    assert(not Lease:MaybeExpire(back), "150 s after its last word ended a wave whose clock still runs")
    mono = 2281
    assert(Lease:MaybeExpire(back), "a wave told again must still end with its clock")
    -- A wave of our own faction keeps the rule it had (15 s past its clock when never renewed), and the
    -- minute an unseen defender may have stopped it.
    mono = 3000
    local ally = Lease:ValidateProgress(flank.id, "Alliance", "Ally Mate", "wally", wall + 3000, 5, 0, 120, 3, "Ally Mate")
    assert(ally and Lease:AdoptRemote(flank, "Alliance", "Ally Mate", ally), "fixture: ally wave")
    flank.status = "in_progress"
    assert(not Lease:FollowedByClock(flank), "a wave of our own faction is not under the new rule")
    mono = 3000 + 120 - 5 + 16
    assert(not Lease:MaybeExpire(flank), "a wave delayed by one defender was dropped by those who follow it")
    mono = mono + Defense.TOLL_SEC
    assert(Lease:MaybeExpire(flank), "our own faction's wave lost its short grace")
    restore(flank, "Alliance")
    restore(back, "Alliance")
    mono = 4000
end

-- ---------------------------------------------------------------------------
-- Defenders a capturer cannot see: told by default, counted only when switched on
-- ---------------------------------------------------------------------------
local draw, asked = 0, 0
Overlord.Relay = { HashFrac = function() return draw end }
Overlord.Sync.SendSyncRequest = function() asked = asked + 1 end
do
    Defense:_Reset()
    sent, printed = {}, {}
    -- 2.8.4: on by default (the author's decision, 2026-12-02); this section checks the switch off.
    assert(Defense.HOLDS_CAPTURES == true, "unseen defenders do not hold captures by default")
    Defense:SetHoldsCaptures(false)
    enemyWave(back, "Hugo Sky", "wdef", 3)
    assert(not Defense:TickDefender(back) and #printed == 0, "told before the capturer could walk into sight")
    mono = mono + Defense.FIRST_WAIT + Defense.SPREAD + 0.1
    visibleEnemy = 2
    assert(not Defense:TickDefender(back) and #printed == 0, "a chat line for an attacker in plain sight")
    visibleEnemy = 0
    -- 2.7.0 (Layers O): "another layer" is said only when both sides carry a mark and his is
    -- not proven on our layer (ours is 7000).
    back.zsRelayCapturerShard = nil
    assert(not Defense:TickDefender(back) and #printed == 0, "another layer was said of an attacker whose mark nobody told")
    back.zsRelayCapturerShard = 0
    assert(not Defense:TickDefender(back) and #printed == 0, "another layer was said of an attacker who holds no mark")
    back.zsRelayCapturerShard = 7000
    assert(not Defense:TickDefender(back) and #printed == 0, "another layer was said of an attacker of our own mark, out of sight")
    Overlord.Shard.currentShardID = nil
    back.zsRelayCapturerShard = 9000
    assert(not Defense:TickDefender(back) and #printed == 0, "another layer was said without a mark of our own")
    Overlord.Shard.currentShardID = 7000
    Overlord.Shard.proven[9000] = true
    assert(not Defense:TickDefender(back) and #printed == 0, "another layer was said of a mark proven on our layer")
    Overlord.Shard.proven[9000] = nil
    assert(not Defense:TickDefender(back) and #sent == 0, "a report left although unseen defenders hold nothing")
    assert(#printed == 1 and printed[1]:find("Hugo Sky", 1, true) and printed[1]:find("another layer", 1, true),
        "the defender was not told that the capturer is on another layer: " .. tostring(printed[1]))
    mono = mono + 60
    Defense:TickDefender(back)
    assert(#printed == 1 and #sent == 0, "the chat line is said once per point, and nothing is sent")
    assert(not Defense:OnReport("back:wdef:Hugo Sky:4:7", "Ally Mate") and not Defense:AlertMuted(back, "Hugo Sky"),
        "a report was read although unseen defenders hold nothing")
    blocked = true
    Defense:_Reset()
    printed = {}
    assert(not Defense:TickDefender(back) and #printed == 0, "a player who cannot hold a point was told")
    blocked = false
    restore(back, "Alliance")

    -- Switched on: the defenders say how many they are.
    Defense:SetHoldsCaptures(true)
    Defense:_Reset()
    sent, printed = {}, {}
    local lease = enemyWave(back, "Hugo Sky", "wdef2", 3)
    assert(not Defense:TickDefender(back) and #sent == 0, "a report left before its turn")
    mono = mono + Defense.FIRST_WAIT + Defense.SPREAD + 0.1
    assert(Defense:TickDefender(back), "a defender standing on the point said nothing")
    local firstSaid = mono
    assert(#sent == 1 and sent[1] == "ZD:back:wdef2:Hugo Sky:3:7000", "the report: " .. tostring(sent[1]))
    assert(#printed == 1 and printed[1]:find("Hugo Sky", 1, true) and printed[1]:find("3", 1, true),
        "the defender was not told that an unseen capturer is held: " .. tostring(printed[1]))
    assert(Defense:AlertMuted(back, "Hugo Sky") and not Defense:AlertMuted(back, "Jack Sky")
        and not Defense:AlertMuted(flank, "Hugo Sky"), "the attack alerts of that capturer on that point go quiet, no other")
    -- One report per GAP, whoever says it.
    mono = firstSaid + 10
    assert(not Defense:TickDefender(back) and #sent == 1, "a second report inside the gap")
    mono = firstSaid + 20
    -- (2.8.4: a copy the relay delivers late is dated when it was said: it moves nothing on.)
    Overlord.Sync.WordSaidAt = function(_, channel) return channel == "BETA" and GetTime() - 25 or GetTime() end
    assert(Defense:OnReport("back:wdef2:Hugo Sky:4:7", "Ally Mate", "BETA"), "a late copy of a report was not heard")
    assert(select(3, Defense._Peek()).back.heardAt == firstSaid, "a late copy dated the last report from its arrival")
    Overlord.Sync.WordSaidAt = nil
    assert(Defense:OnReport("back:wdef2:Hugo Sky:4:7", "Ally Mate"), "a report of a group mate was not heard")
    -- 2026-12-21: an "s" after the layer: he sees the capturer (LayerGate). Without it, nothing.
    do
        local heard = {}
        Overlord.LayerGate = { HearWitness = function(_, place, enemy, name) heard[#heard + 1] = place .. "|" .. enemy .. "|" .. name end }
        assert(Defense:OnReport("back:wdef2:Hugo Sky:4:7", "Ally Mate") and #heard == 0, "a defender who sees nobody passes for a witness")
        assert(Defense:OnReport("back:wdef2:Hugo Sky:4:482100137s", "Ally Mate"), "a report with the sight mark was refused")
        assert(heard[1] == "z.back|Hugo Sky|Ally Mate", "the witness of a report was lost: " .. tostring(heard[1]))
        Overlord.LayerGate = nil
    end
    -- 2.9.0: on a redrawn front the report carries the front's mark, and one without ours is another map's.
    Overlord.FrontLayoutOf = function() return 2 end
    local markOf = Overlord.Sync.GetFrontMark
    Overlord.Sync.GetFrontMark = function() return "wxyz" end
    assert(not Defense:OnReport("back:wdef2:Hugo Sky:4:7", "Ally Mate")
        and not Defense:OnReport("back:wdef2:Hugo Sky:4:7:abcd", "Ally Mate"), "a report about the former map was taken")
    assert(Defense:OnReport("back:wdef2:Hugo Sky:4:7:wxyz", "Ally Mate"), "a report about our map was refused")
    Overlord.FrontLayoutOf, Overlord.Sync.GetFrontMark = nil, markOf
    mono = firstSaid + Defense.GAP + 1
    assert(not Defense:TickDefender(back) and #sent == 1, "we spoke although a group mate just did")
    mono = firstSaid + 20 + Defense.GAP + 0.1
    assert(Defense:TickDefender(back) and #sent == 2, "the next turn never came")
    assert(#printed == 1, "the chat line is said once, not at every report")
    -- The alerts come back MUTE_SEC after the last report: defenders who left hold nothing.
    mono = mono + Defense.MUTE_SEC - 1
    assert(Defense:AlertMuted(back, "Hugo Sky"), "the alerts came back early")
    mono = mono + 2
    assert(not Defense:AlertMuted(back, "Hugo Sky"), "the alerts of a capturer stayed quiet for good")
    -- Many defenders: a few of them speak in each round, on a draw each makes alone.
    restore(back, "Alliance")
    Defense:_Reset()
    sent, friendly, draw = {}, 500, 0.5
    enemyWave(back, "Hugo Sky", "wmany", 3)
    Defense:TickDefender(back)
    mono = mono + 10
    assert(not Defense:TickDefender(back) and #sent == 0, "every defender of a crowd spoke")
    draw = 0.01
    mono = mono + Defense.GAP
    assert(Defense:TickDefender(back) and sent[1] == "ZD:back:wmany:Hugo Sky:" .. Defense.MAX_COUNT .. ":7000",
        "an unbounded count, or nobody of a crowd spoke: " .. tostring(sent[1]))
    friendly, draw = 3, 0
    -- Not able to hold a point (dead, mounted, stealthed, unflagged), or inside an instance: nothing.
    restore(back, "Alliance")
    Defense:_Reset()
    sent, blocked = {}, true
    lease = enemyWave(back, "Hugo Sky", "wdef3", 3)
    Defense:TickDefender(back)
    mono = mono + 10
    assert(not Defense:TickDefender(back) and #sent == 0, "a player who cannot hold a point reported")
    blocked, Overlord.InstanceSuspended = false, true
    assert(not Defense:TickDefender(back) and #sent == 0, "a report left from inside an instance")
    assert(not Defense:OnReport("back:wdef3:Hugo Sky:4:7", "Ally Mate"), "a report was read inside an instance")
    Overlord.InstanceSuspended = nil
    -- Only for a point of ours under a capture of the other faction.
    lease.base.owner = nil
    Defense:TickDefender(back)
    mono = mono + 10
    assert(not Defense:TickDefender(back) and #sent == 0, "a report for a point that was nobody's")
    lease.base.owner = "Alliance"
    restore(back, "Alliance")
    assert(not Defense:TickDefender(back) and #sent == 0, "a report without any capture to hold back")
end

-- ---------------------------------------------------------------------------
-- The capturer counts them (switched on)
-- ---------------------------------------------------------------------------
do
    Defense:_Reset()
    printed = {}
    -- Our own capture of a point the other faction holds.
    local target = point("ztarget", "Horde")
    zones.ztarget = target
    target.status, target.owner, target.previousOwner = "in_progress", "Alliance", "Horde"
    target.isHolding, target.holdAuthorityLocal, target._localCaptureWaveId, target._localCaptureOpenedAt = true, true, "wmine", mono
    assert(Defense:UnseenDefenders(target, 0, 1) == 0, "defenders out of nowhere")
    for _, bad in ipairs({ "ztarget:w bad:Hugo Sky:5:3", "ztarget:wmine:Local Hero:0:3", "ztarget:wmine:Local Hero:x:3",
        "ztarget:wmine:Local Hero:2.5:3", "nowhere:wmine:Local Hero:5:3", "ztarget:wmine", "",
        "ztarget:" .. string.rep("w", 60) .. ":Local Hero:5:3", "ztarget::Local Hero:5:3" }) do
        assert(not Defense:OnReport(bad, "Enemy One"), "a report that is not ours to take was taken: " .. bad)
    end
    assert(not Defense:OnReport("ztarget:wmine:Local Hero:5:3", "Local Hero"), "our own word counted against us")
    assert(Defense:UnseenDefenders(target, 0, 1) == 0, "a refused report was counted")
    -- Whatever wave of ours on this point the defenders heard of (several of us may have begun one).
    assert(Defense:OnReport("ztarget:wother:Ally Mate:5:3", "Enemy One"), "the report of the defenders was refused")
    assert(Defense:UnseenDefenders(target, 1, 8) == 5 and #printed == 0, "the defenders were not counted, or said to go back while we are more than they are")
    assert(Defense:UnseenDefenders(target, 1, 5) == 5, "as many as we are")
    assert(#printed == 1 and printed[1]:find("5", 1, true), "the capturer was not told why his capture goes back")
    assert(Defense:UnseenDefenders(target, 1, 8) == 5 and #printed == 1, "said twice")
    -- Never more than our own side: a number nobody can check pushes the timer at its plain pace.
    assert(Defense:UnseenDefenders(target, 1, 2) == 2 and Defense:UnseenDefenders(target, 0, 0) == 1,
        "unseen defenders counted for more than our own side")
    assert(Defense:UnseenDefenders(target, 6, 2) == 5 and #printed == 1, "nothing to say when we see more than were reported")
    -- Several speakers of one round count once, by the highest number; a later round replaces it.
    Defense:OnReport("ztarget:wmine:Local Hero:2:3", "Enemy Two")
    assert(Defense:UnseenDefenders(target, 0, 8) == 5, "a second speaker of the same round lowered the count")
    mono = mono + Defense.GAP / 2 + 1
    Defense:OnReport("ztarget:wmine:Local Hero:2:3", "Enemy Two")
    assert(Defense:UnseenDefenders(target, 0, 8) == 2, "defenders who left were still counted at the next round")
    mono = mono + Defense.GAP
    Defense:OnReport("ztarget:wmine:Local Hero:900:3", "Enemy Two")
    assert(Defense:UnseenDefenders(target, 0, 100) == Defense.MAX_COUNT, "the count is bounded on arrival too")
    -- Only while it is fresh.
    mono = mono + Defense.TTL + 1
    assert(Defense:UnseenDefenders(target, 0, 8) == 0, "an old report still counted")
    -- A point that was nobody's when our capture began is nobody's to defend.
    target.previousOwner = nil
    assert(not Defense:OnReport("ztarget:wmine:Local Hero:5:3", "Enemy One"), "defenders of a point that was nobody's")
    target.previousOwner = "Horde"
    -- Held back that way: not started again at once, unless we changed layer.
    assert(not Defense:NoteWaveFailed(target) and not Defense:IsLocked(target), "a capture lost for another reason is not locked")
    Defense:OnReport("ztarget:wmine:Local Hero:5:3", "Enemy One")
    Defense:UnseenDefenders(target, 5, 8)
    assert(not Defense:NoteWaveFailed(target) and not Defense:IsLocked(target),
        "a fight lost against enemies in plain sight locked the point")
    Defense:OnReport("ztarget:wmine:Local Hero:5:3", "Enemy One")
    Defense:UnseenDefenders(target, 0, 8)
    assert(Defense:NoteWaveFailed(target) and Defense:IsLocked(target), "a capture held back by unseen defenders started again at once")
    mono = mono + Defense.LOCK - 1
    assert(Defense:IsLocked(target), "the wait ended early")
    mono = mono + 2
    assert(not Defense:IsLocked(target), "the wait never ends")
    Defense:OnReport("ztarget:wmine:Local Hero:5:3", "Enemy One")
    Defense:UnseenDefenders(target, 0, 8)
    Defense:NoteWaveFailed(target)
    -- (2.7.0: a mark that changes is two groups of one layer meeting; the wait ends on a sign
    -- of a layer change, Shard:NoteHop.)
    Overlord.Shard.currentShardID = 8000
    assert(Defense:IsLocked(target), "a change of our mark ended the wait")
    Overlord.Shard.currentShardID = 7000
    Overlord.Shard.layerEpoch = Overlord.Shard.layerEpoch + 1
    assert(not Defense:IsLocked(target), "on another layer the fight is another one")
    -- 2.8.4: a copy the relay delivers (it may have waited in a busy queue) counts from when it
    -- was said (Sync:WordSaidAt), and not at all once older than TTL: its defenders may be gone.
    local age = 0
    Overlord.Sync.WordSaidAt = function(_, channel) return channel == "BETA" and GetTime() - age or GetTime() end
    age = Defense.TTL + 1
    assert(not Defense:OnReport("ztarget:wmine:Local Hero:5:3", "Enemy One", "BETA") and Defense.stats.stale == 1
        and Defense:UnseenDefenders(target, 0, 8) == 0, "a copy older than TTL counted")
    age = Defense.TTL - 5
    assert(Defense:OnReport("ztarget:wmine:Local Hero:5:3", "Enemy One", "BETA")
        and Defense:UnseenDefenders(target, 0, 8) == 5, "a late copy within TTL was not counted")
    mono = mono + 6
    assert(Defense:UnseenDefenders(target, 0, 8) == 0, "a late copy counted from its arrival")
    -- An older round heard after a newer one says nothing new; a late speaker of the same
    -- round counts by the highest number.
    age = 0
    Defense:OnReport("ztarget:wmine:Local Hero:2:3", "Enemy Two", "BETA")
    age = Defense.GAP
    Defense:OnReport("ztarget:wmine:Local Hero:5:3", "Enemy One", "BETA")
    assert(Defense:UnseenDefenders(target, 0, 8) == 2, "an older round replaced a newer one")
    age = 3
    Defense:OnReport("ztarget:wmine:Local Hero:4:3", "Enemy One", "BETA")
    assert(Defense:UnseenDefenders(target, 0, 8) == 4, "a late speaker of the same round was not counted")
    mono = mono + Defense.TTL - 1
    assert(Defense:UnseenDefenders(target, 0, 8) == 4, "a late speaker pulled the round's time back")
    -- (Rounds are told apart by when they were said, not by when they arrive.)
    age = 0
    Defense:OnReport("ztarget:wmine:Local Hero:3:3", "Enemy One", "BETA")
    mono = mono + 20
    age = 19
    Defense:OnReport("ztarget:wmine:Local Hero:1:3", "Enemy Two", "BETA")
    assert(Defense:UnseenDefenders(target, 0, 8) == 3, "a late speaker of a round was taken for the next round")
    Overlord.Sync.WordSaidAt = nil
    do
        local file = assert(io.open("Sync.lua", "rb"))
        local text = file:read("*a")
        file:close()
        assert(text:find('pcall(Overlord.ZoneDefense.OnReport, Overlord.ZoneDefense, payload or "", sender, channel)', 1, true),
            "Sync does not say how a report reached us")
    end
    -- Held back (unseen defenders), not a handover's short wait.
    Defense:OnReport("ztarget:wmine:Local Hero:5:3", "Enemy One")
    Defense:UnseenDefenders(target, 0, 8)
    Defense:NoteWaveFailed(target)
    assert(Defense:HeldBack(target), "a capture held back by unseen defenders is not held back")
    Overlord.Shard.layerEpoch = Overlord.Shard.layerEpoch + 1
    assert(not Defense:HeldBack(target) and Defense:NoteHandOver(target) and Defense:IsLocked(target)
        and not Defense:HeldBack(target), "a handover's wait holds us back")
    Overlord.Shard.layerEpoch = Overlord.Shard.layerEpoch + 1
    -- 2.8.4: never on a capital (a siege gives the victory): neither counted, nor heard of.
    do
        capital.status, capital.owner, capital.previousOwner = "in_progress", "Alliance", "Horde"
        capital.isHolding, capital.holdAuthorityLocal, capital._localCaptureWaveId, capital._localCaptureOpenedAt = true, true, "wsiege", mono
        local heard = Defense.stats.heard
        assert(not Defense:OnReport("zcapital:wsiege:Local Hero:5:3", "Enemy One") and Defense.stats.heard == heard
            and Defense:UnseenDefenders(capital, 0, 8) == 0 and not Defense:NoteWaveFailed(capital)
            and not Defense:HeldBack(capital), "a siege was held back by unseen defenders")
        capital.isHolding, capital.holdAuthorityLocal, capital._localCaptureWaveId, capital._localCaptureOpenedAt = nil, nil, nil, nil
        restore(capital, "Horde")
        -- Our own capital besieged: nothing is sent, a report mutes no alert; the defender is
        -- told, as before, that probably nobody can stop each other.
        local keptSent, keptPrinted = sent, printed
        sent, printed = {}, {}
        enemyWave(home, "Hugo Sky", "wcap", 3)
        home.zsRelayCapturerShard = 9000
        Defense:TickDefender(home)
        mono = mono + Defense.FIRST_WAIT + Defense.SPREAD + 0.1
        assert(not Defense:TickDefender(home) and #sent == 0, "the defenders of a capital reported themselves")
        assert(#printed == 1 and printed[1]:find("stop each other", 1, true) and not printed[1]:find("still counts", 1, true),
            "wrong line for the defender of a capital: " .. tostring(printed[1]))
        assert(not Defense:OnReport("home:wcap:Hugo Sky:4:7", "Ally Mate") and not Defense:AlertMuted(home, "Hugo Sky"),
            "a report muted the alerts of a siege")
        home.zsRelayCapturerShard = nil
        restore(home, "Alliance")
        sent, printed = keptSent, keptPrinted
    end
    -- Switched off: nothing counts.
    Defense:OnReport("ztarget:wmine:Local Hero:5:3", "Enemy One")
    Defense:SetHoldsCaptures(false)
    assert(Defense:UnseenDefenders(target, 0, 8) == 0 and not Defense:NoteWaveFailed(target), "switched off, a report still counted")
    zones.ztarget = nil
end

-- ---------------------------------------------------------------------------
-- 3.0.1: a capture needs its chain to start, not to finish (Big Sapper, 2027-01-02)
-- ---------------------------------------------------------------------------
local function waveId(at) return string.format("w%x_1_1", wall + at) end
-- (A wave that ended is never heard again: each of the other faction has its own id.)
local waves = 1
local function newWave(at) waves = waves + 1; return string.format("w%x_1_%x", wall + at, waves) end
local function ourCapture(zone, at, required)
    zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
    zone.isHolding, zone.holdAuthorityLocal, zone._localCaptureWaveId, zone._localCaptureOpenedAt = true, true, waveId(at), at
    zone.holdTimeRequired = required or 120
end
local function taken(zone, at)
    zone._remoteCaptureLease = nil
    zone.owner, zone.status, zone.previousOwner, zone.capturedTime = "Horde", "captured", nil, wall + at
end
local function beingRetaken(zone) zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde" end
local function ours(zone)
    zone._remoteCaptureLease = nil
    zone.owner, zone.status, zone.previousOwner, zone.capturedTime = "Alliance", "captured", nil, wall - 500
end
local function is(zone, fate, point, why)
    local got, blocker = Defense:ChainFate(zone)
    assert(got == fate and (point == nil or blocker == point),
        why .. " (" .. tostring(got) .. ", " .. tostring(blocker and blocker.id) .. ")")
end
do
    Defense:_Reset()
    printed = {}
    mono = 10000
    -- An ordinary capture, the point behind it attacked, then taken, then retaken.
    local plain = point("zplain", "Horde")
    zones.zplain, prereqs.zplain = plain, { "back" }
    ourCapture(plain, 10000)
    is(plain, "cancel", nil, "a whole chain is not this rule's business")
    mono = 10020
    enemyWave(back, "Hugo Sky", newWave(10020), 0)
    is(plain, "go", back, "a point only under attack stopped a capture begun before")
    restore(back, "Alliance")
    enemyWave(back, "Hugo Sky", newWave(9900), 0)
    is(plain, "go", back, "whoever began first, an attack behind it stops no capture")
    restore(back, "Alliance")
    taken(back, 10050)
    mono = 10060
    is(plain, "go", back, "a point taken behind it stopped a capture already begun")
    assert(Defense:SayTakenBehind(plain, back) and #printed == 1 and printed[1]:find("back", 1, true), "its capturer is not told")
    assert(not Defense:SayTakenBehind(plain, back) and #printed == 1, "said twice")
    beingRetaken(back)
    is(plain, "go", back, "our own retake of the point stopped the capture")
    -- News still on their way when it began: START_SLACK, no more. A point not ours: cancelled, named.
    taken(back, 10000 - Defense.START_SLACK + 1)
    is(plain, "go", back, "a loss told late cancelled a capture begun in good faith")
    taken(back, 10000 - Defense.START_SLACK)
    is(plain, "cancel", back, "a point lost before the capture began let it go on")
    -- A capture carried on from an ally who fell began with his wave, also after a /reload; the age of
    -- another wave counts for nothing.
    plain._chainSince = { wave = plain._localCaptureWaveId, at = wall + 9900 }
    is(plain, "go", back, "a capture taken over from an ally lost its age")
    assert(Lease:RestoreLocalWave(plain, plain._localCaptureWaveId, wall + 9900) and plain._chainSince.at == wall + 9900)
    is(plain, "go", back, "a /reload took the age of a capture taken over")
    -- ... and when the capture is taken up again after it, under a new id.
    plain.holdAuthorityLocal = nil
    Lease:PromoteRemoteToLocal(plain)
    plain.holdAuthorityLocal = true
    assert(plain._localCaptureWaveId ~= waveId(10000) and plain._chainSince.at == wall + 9900, "the start of a restored capture is lost")
    is(plain, "go", back, "a capture taken up again after a /reload is cancelled for a point taken since it began")
    plain._localCaptureWaveId = waveId(10000)
    plain._chainSince = { wave = "another", at = wall + 9900 }
    is(plain, "cancel", back, "the age of another wave was believed")
    plain._chainSince = nil
    back.capturedTime = nil
    is(plain, "cancel", back, "a loss without a date let it go on")
    back.owner, back.capturedTime = nil, wall + 10050
    is(plain, "cancel", back, "a point that is nobody's let it go on")
    -- Carried on by another player: dated from him, the length of the capture is added.
    taken(back, 10000 - 100)
    is(plain, "cancel", back, "fixture: 100 s before, our own wave")
    local isRelief = Lease.IsReliefWave
    Lease.IsReliefWave = function() return true end
    is(plain, "go", back, "a capture carried on by another player lost its start")
    taken(back, 10000 - Defense.START_SLACK - 120)
    is(plain, "cancel", back, "a relief goes back further than the length of a capture")
    Lease.IsReliefWave = isRelief
    -- Only for a capture we hold ourselves.
    taken(back, 10050)
    plain.holdAuthorityLocal = nil
    is(plain, "cancel", nil, "a capture we only follow is not ours to judge")
    plain.holdAuthorityLocal = true
    -- Our own capital under siege: ours goes on if it was first, and is cancelled if it began after.
    ours(back)
    prereqs.zplain = { "back", "home" }
    mono = 10060
    enemyWave(home, "Hugo Sky", newWave(10060), 0)
    is(plain, "go", home, "a siege begun after our capture froze it: a retake under way could not be finished")
    restore(home, "Alliance")
    enemyWave(home, "Hugo Sky", newWave(9990), 0)
    is(plain, "cancel", nil, "a siege of our capital begun before our capture must still cancel it")
    assert(select(2, Defense:ChainFate(plain)) == nil, "our besieged capital is said not to be ours")
    restore(home, "Alliance")
    -- The same second: the same answer on both clients, by the point's name ("home" before "zplain").
    enemyWave(home, "Hugo Sky", newWave(10000), 0)
    is(plain, "cancel", nil, "a tie must go to the same capture on both sides")
    plain.id = "aplain"
    zones.aplain, prereqs.aplain = plain, prereqs.zplain
    is(plain, "go", home, "a tie must go to the same capture on both sides (the other way)")
    plain.id = "zplain"
    zones.aplain, prereqs.aplain = nil, nil
    restore(home, "Alliance")
    -- A mark left by an earlier capture of the point is not this one's.
    plain._chainFrozen = "wearlier"
    assert(not Defense:IsFrozen(plain) and plain._chainFrozen == nil, "an old mark froze a new capture")
    restore(home, "Alliance")
    zones.zplain, prereqs.zplain = nil, nil
    -- A capture of the other faction whose chain only captures of ours break: our map misses nothing.
    local theirs = { id = "theirs", status = "in_progress", owner = "Horde" }
    prereqs.theirs = { "back", "flank" }
    back.owner, flank.owner = "Horde", "Horde"
    assert(not Defense:ChainBrokenOnlyByOurWaves(theirs, "Horde"), "a whole chain is not a broken one")
    back.status, back.owner = "in_progress", "Alliance"
    assert(Defense:ChainBrokenOnlyByOurWaves(theirs, "Horde"), "a chain broken by our own capture in progress")
    flank.owner = "Alliance"
    assert(not Defense:ChainBrokenOnlyByOurWaves(theirs, "Horde"), "a point of ours for good is a real difference between the maps")
    assert(not Defense:ChainBrokenOnlyByOurWaves(theirs, "Alliance"), "only for a capture of the other faction")
    prereqs.theirs = nil
    ours(back) ours(flank)
end

-- ---------------------------------------------------------------------------
-- 3.0.1: one defender nobody sees against one capturer: the timer stands still a minute, no more
-- ---------------------------------------------------------------------------
do
    Defense:_Reset()
    printed = {}
    mono = 15000
    local wasOn = Defense.HOLDS_CAPTURES
    Defense:SetHoldsCaptures(true)
    local target = point("ztoll", "Horde")
    zones.ztoll = target
    ourCapture(target, 15000)
    local function report(count, who) assert(Defense:OnReport("ztoll:" .. waveId(15000) .. ":Local Hero:" .. count .. ":3", who or "Enemy One"), "refused") end
    local function second(friends, seen)
        mono = mono + 1
        return Defense:UnseenDefenders(target, seen or 0, friends or 1, 1)
    end
    local still = 0
    for i = 1, 150 do
        if i % 30 == 1 then report(1) end
        local count, wait = second()
        assert(count == 0, "one unseen defender pushed a capturer back")
        if wait then
            still = still + 1
            assert(still == i and Defense:IsDelayed(target), "the wait is not one block, or not shown")
        end
    end
    assert(still == Defense.TOLL_SEC, "one unseen defender stopped the capture for " .. still .. " s")
    assert(not Defense:IsDelayed(target) and #printed == 1 and Defense.stats.tolled == 1, "said or counted more than once, or still shown")
    Defense:_Reset()
    -- A second member of our group on the point: no wait at all.
    report(1)
    local count, wait = second(2)
    assert(count == 1 and not wait, "two of us against one unseen defender waited")
    -- Two defenders who each count themselves: two, and two push back.
    Defense:_Reset()
    report(1)
    report(1, "Enemy Two")
    count, wait = second()
    assert(count == 1 and not wait, "two unseen defenders did not push a lone capturer back: " .. count)
    -- An enemy in plain sight is counted as before.
    Defense:_Reset()
    report(1)
    count, wait = second(1, 1)
    assert(count == 1 and not wait, "an enemy we see only delayed us")
    -- A new capture of the point pays its own minute.
    Defense:_Reset()
    report(1)
    for _ = 1, 40 do second() end
    target._localCaptureWaveId = waveId(15100)
    report(1)
    count, wait = second()
    assert(count == 0 and wait, "a new capture of the point is not delayed")
    -- Held back (two defenders): the wait ends as soon as more of us than of them stand there.
    Defense:_Reset()
    report(2)
    second()
    assert(Defense:NoteWaveFailed(target) and Defense:HeldBack(target), "fixture: held back by two")
    assert(not Defense:EndLockWhenStronger(target, 2) and Defense:HeldBack(target), "as many as they were: still held")
    assert(Defense:EndLockWhenStronger(target, 3) and not Defense:IsLocked(target), "more of us than of them: still held")
    assert(Defense:NoteHandOver(target) and not Defense:EndLockWhenStronger(target, 9) and Defense:IsLocked(target),
        "a handover's short wait is not this one")
    Defense:SetHoldsCaptures(wasOn)
    zones.ztoll = nil
end

-- ---------------------------------------------------------------------------
-- One timer per point: of two captures of one faction, the first one is followed
-- ---------------------------------------------------------------------------
do
    Defense:_Reset()
    mono = 20000
    local function wave(at, tail) return string.format("w%x_%x_1", wall + at, tail or 1) end
    -- The id says when the wave began, the same for everybody.
    assert(Lease:WaveBeganAt(wave(20000)) == wall + 20000 and Lease:WaveBeganAt("wlegacy") == nil
        and Lease:WaveBeganAt(nil) == nil, "the start of a wave is read from its id")
    assert(Lease:IsElderWave(wave(20000), "bob", wave(20001), "alice"), "the earlier wave is the elder")
    assert(not Lease:IsElderWave(wave(20001), "alice", wave(20000), "bob"), "the later wave is not")
    assert(Lease:IsElderWave(wave(20000), "alice", wave(20000), "bob")
        and not Lease:IsElderWave(wave(20000), "bob", wave(20000), "alice"), "the same second: by the name of the capturer, one way only")
    assert(not Lease:IsElderWave("wlegacy", "alice", wave(20000), "bob")
        and not Lease:IsElderWave(wave(19000), "alice", "wlegacy", "bob")
        and not Lease:IsElderWave(wave(19000), "alice", wave(20000), "alice"), "an id without a date, or one capturer, decides nothing")

    -- We hold a capture; an ally heard first-hand holds one that began a second before.
    local target = capital
    local function ourWave(at)
        restore(target, "Horde")
        target.status, target.owner, target.previousOwner, target.holdTimeElapsed = "in_progress", "Alliance", "Horde", 12
        target.isHolding, target.holdAuthorityLocal = true, true
        target._localCaptureWaveId, target._localCaptureOpenedAt = wave(at, 2), mono - 12
        target._localCaptureBase = { status = "captured", owner = "Horde", capturedTime = wall - 500, updatedAt = wall - 500,
            holdTimeElapsed = 0, holdTimeRequired = 120 }
    end
    -- (As the game shows it for a group mate standing inside the disc with us.)
    local function allyTick(name, began, hold, tail, away)
        local tick = Lease:ValidateProgress(target.id, "Alliance", name, wave(began, tail), wall + mono, hold, 0, 120, 3, name)
        if tick and not away then tick.physicalPresenceGuid = "Player-1-" .. name:upper() end
        return tick
    end
    ourWave(20001)
    mono = 20013
    local elder = allyTick("Ally Mate", 20000, 13)
    assert(elder, "fixture: the tick of the ally")
    assert(not Lease:YieldToElderWave(target, "Alliance", "Ally Mate", elder, false) and target.holdAuthorityLocal == true,
        "a name written by a relay made us give up our capture")
    -- Nor a capturer who does not stand on the point with us (a guild mate on another layer, a
    -- late copy): our capture runs, his word is no reason to give it up.
    local elsewhere = allyTick("Ally Mate", 20000, 13, nil, true)
    assert(not Lease:YieldToElderWave(target, "Alliance", "Ally Mate", elsewhere, true) and target.holdAuthorityLocal == true,
        "we gave up our capture for a capturer who is not on the point with us")
    -- Nor from a shorter capture of ours (a gold attack spent on it), nor over a Barricade.
    target.holdTimeRequired = 60
    assert(not Lease:YieldToElderWave(target, "Alliance", "Ally Mate", elder, true), "a gold attack was thrown away by yielding")
    target.holdTimeRequired = 120
    target._captureBarrierCommitted = true
    assert(not Lease:YieldToElderWave(target, "Alliance", "Ally Mate", elder, true), "yielded over a Barricade already raised")
    target._captureBarrierCommitted = nil
    assert(Lease:YieldToElderWave(target, "Alliance", "Ally Mate", elder, true), "we kept our own timer next to an elder one")
    assert(target.holdAuthorityLocal == nil and target._localCaptureWaveId == nil and target.isHolding == true
        and target.status == "in_progress" and target.owner == "Alliance", "after yielding we stand on the point as a co-capturer")
    assert(target._remoteCaptureLease and target._remoteCaptureLease.waveId == wave(20000)
        and target.zsOfficialCapturerName == "Ally Mate" and target.holdTimeElapsed == 13, "we do not follow the timer of the elder")
    assert(target._remoteCaptureLease.base.owner == "Horde" and target._remoteCaptureLease.base.status == "captured",
        "the state of the point under the capture was lost")
    assert(Lease._IsTombstoned(target.id, "local hero", wave(20001, 2)), "our own wave is over")
    -- Ours began first: his is the one that yields, on his client.
    ourWave(20000)
    local younger = allyTick("Ally Mate", 20001, 5)
    assert(not Lease:YieldToElderWave(target, "Alliance", "Ally Mate", younger, true) and target.holdAuthorityLocal == true,
        "the first capture gave way to a later one")
    -- The same second: the name decides ("ally mate" comes before "local hero").
    ourWave(20000)
    assert(Lease:YieldToElderWave(target, "Alliance", "Ally Mate", allyTick("Ally Mate", 20000, 12, 7), true), "the same second, by name")
    ourWave(20000)
    assert(not Lease:YieldToElderWave(target, "Alliance", "Zed Mate", allyTick("Zed Mate", 20000, 12), true), "the same second, the other way")
    -- A made-up id: older than the hour, or a timer further on than its age allows.
    ourWave(20001)
    for _, forged in ipairs({ allyTick("Ally Mate", 20000 - 4000, 13), allyTick("Ally Mate", 20000, 60) }) do
        assert(forged and not Lease:YieldToElderWave(target, "Alliance", "Ally Mate", forged, true), "a made-up elder wave was believed")
    end
    -- Never to a capture of the other faction, nor when we only follow one.
    assert(not Lease:YieldToElderWave(target, "Horde", "Hugo Sky", elder, true), "yielded to the other faction")
    target.holdAuthorityLocal = nil
    assert(not Lease:YieldToElderWave(target, "Alliance", "Ally Mate", elder, true), "nothing of ours to yield")
    restore(target, "Horde")

    -- Those who only follow switch to the elder wave too, whichever they heard first; never back.
    mono = 21000
    local first = Lease:ValidateProgress(back.id, "Horde", "Jack Sky", wave(21001), wall + 21002, 1, 0, 120, 3, "Jack Sky")
    assert(first and Lease:AdoptRemote(back, "Horde", "Jack Sky", first), "fixture: the younger wave heard first")
    back.status, back.owner, back.previousOwner = "in_progress", "Horde", "Alliance"
    mono = 21003
    local second = Lease:ValidateProgress(back.id, "Horde", "Hugo Sky", wave(21000), wall + 21003, 3, 0, 120, 3, "Hugo Sky")
    -- Only on the capturer's own word: the origin of a relayed word is written by its relay.
    assert(not Lease:AdoptRemote(back, "Horde", "Hugo Sky", second) and back._remoteCaptureLease.originKey == "jack sky",
        "a word through a relay took the place of the capture followed")
    second.firstHand = true
    local adopted, opened = Lease:AdoptRemote(back, "Horde", "Hugo Sky", second)
    assert(adopted and opened and back._remoteCaptureLease.originKey == "hugo sky", "a follower kept the later of two captures")
    back.status, back.owner, back.previousOwner = "in_progress", "Horde", "Alliance"
    mono = 21006
    local again = Lease:ValidateProgress(back.id, "Horde", "Jack Sky", wave(21001), wall + 21006, 5, 0, 120, 3, "Jack Sky")
    assert(not (again and Lease:AdoptRemote(back, "Horde", "Jack Sky", again)) and back._remoteCaptureLease.originKey == "hugo sky",
        "a follower went back to the later capture")
    -- Its timer goes up between two ticks: said for the display of the co-capturers.
    mono = 21008
    local up = Lease:ValidateProgress(back.id, "Horde", "Hugo Sky", wave(21000), wall + 21008, 8, 0, 120, 3, "Hugo Sky")
    assert(Lease:AdoptRemote(back, "Horde", "Hugo Sky", up) and back._remoteCaptureLease.rising == true, "a rising timer is not marked")
    mono = 21013
    local down = Lease:ValidateProgress(back.id, "Horde", "Hugo Sky", wave(21000), wall + 21013, 4, 0, 120, 3, "Hugo Sky")
    assert(Lease:AdoptRemote(back, "Horde", "Hugo Sky", down) and back._remoteCaptureLease.rising == false, "a falling timer is marked rising")
    assert(back._remoteCaptureLease.retold == nil, "words of its first 45 s are not a siege told again")
    -- An older word of the elder wave never takes the lease (a late copy of a wave that ended).
    restore(back, "Alliance")
    mono = 21100
    local live = Lease:ValidateProgress(back.id, "Horde", "Jack Sky", wave(21091), wall + 21100, 9, 0, 120, 3, "Jack Sky")
    assert(live and Lease:AdoptRemote(back, "Horde", "Jack Sky", live), "fixture: the wave that runs")
    back.status, back.owner, back.previousOwner = "in_progress", "Horde", "Alliance"
    local stale = Lease:ValidateProgress(back.id, "Horde", "Kurt Sky", wave(21050), wall + 21090, 40, 0, 120, 3, "Kurt Sky")
    assert(not (stale and Lease:AdoptRemote(back, "Horde", "Kurt Sky", stale)) and back._remoteCaptureLease.originKey == "jack sky",
        "an older word of an elder wave took the lease of the wave that runs")
    -- A made-up id (older than the hour, or a timer further on than its age allows) takes
    -- nobody's place: an id is written by its sender.
    mono = 21101
    local tooOld = Lease:ValidateProgress(back.id, "Horde", "Kurt Sky", wave(21100 - 4000), wall + 21101, 5, 0, 120, 3, "Kurt Sky")
    local tooFar = Lease:ValidateProgress(back.id, "Horde", "Kurt Sky", wave(21080), wall + 21101, 60, 0, 120, 3, "Kurt Sky")
    assert(tooOld and tooFar, "fixture: the made-up waves")
    tooOld.firstHand, tooFar.firstHand = true, true
    assert(not Lease:AdoptRemote(back, "Horde", "Kurt Sky", tooOld) and back._remoteCaptureLease.originKey == "jack sky",
        "a wave older than the hour took the place of the capture followed")
    assert(not Lease:AdoptRemote(back, "Horde", "Kurt Sky", tooFar) and back._remoteCaptureLease.originKey == "jack sky",
        "a wave further on than its age allows took the place of the capture followed")
    -- The release of an elder wave ends the one we follow only when both began in the same
    -- instant and ours was never heard again (it gave way in silence). A wave that ticks, a
    -- takeover, a capture begun later are alive.
    assert(Lease:ReceiveRelease(back.id .. ":" .. wave(21050) .. ":Kurt Sky", "Kurt Sky") and back._remoteCaptureLease ~= nil,
        "the release of a wave begun long before ended a capture that runs")
    assert(Lease:ReceiveRelease(back.id .. ":" .. wave(21090) .. ":Ivan Sky", "Ivan Sky") and back._remoteCaptureLease == nil,
        "the release of the elder of two waves begun together left the other one on the map")
    back.status, back.owner, back.previousOwner = "captured", "Alliance", nil
    mono = 21200
    live = Lease:ValidateProgress(back.id, "Horde", "Jack Sky", wave(21191), wall + 21200, 9, 0, 120, 3, "Jack Sky")
    assert(live and Lease:AdoptRemote(back, "Horde", "Jack Sky", live), "fixture: a wave that runs")
    back.status, back.owner, back.previousOwner = "in_progress", "Horde", "Alliance"
    mono = 21205
    local tick = Lease:ValidateProgress(back.id, "Horde", "Jack Sky", wave(21191), wall + 21205, 14, 0, 120, 3, "Jack Sky")
    assert(Lease:AdoptRemote(back, "Horde", "Jack Sky", tick), "fixture: heard again")
    assert(Lease:ReceiveRelease(back.id .. ":" .. wave(21190) .. ":Ivan Sky", "Ivan Sky") and back._remoteCaptureLease ~= nil,
        "a wave heard again since its start was ended by the release of another one")
    restore(back, "Alliance")
    -- A siege told again while it runs (a word of its later time), then silent, ends before its
    -- eight minutes; its first words alone never start that count.
    mono = 22000
    local siegeTick = Lease:ValidateProgress(back.id, "Horde", "Hugo Sky", wave(22000), wall + 22000, 5, 0, 120, 3, "Hugo Sky")
    assert(siegeTick and Lease:AdoptRemote(back, "Horde", "Hugo Sky", siegeTick), "fixture")
    back.status, back.owner, back.previousOwner = "in_progress", "Horde", "Alliance"
    mono = 22060
    local later = Lease:ValidateProgress(back.id, "Horde", "Hugo Sky", wave(22000), wall + 22060, 65, 0, 120, 3, "Hugo Sky")
    assert(Lease:AdoptRemote(back, "Horde", "Hugo Sky", later) and back._remoteCaptureLease.retold == true, "a word of its later time")
    restore(back, "Alliance")

    -- A capture pushed back to nothing with allies on the point: left to one of them for a moment.
    assert(Defense:NoteHandOver(capital) and Defense:IsLocked(capital), "our capture started again in the same second")
    mono = mono + Defense.HANDOVER + 1
    assert(not Defense:IsLocked(capital), "the hand-over wait never ends")
end

-- ---------------------------------------------------------------------------
-- Relief: a player standing on the point carries the capture on when its capturer gives way
-- ---------------------------------------------------------------------------
do
    Defense:_Reset()
    mono = 30000
    local target = capital
    -- A point that is no capital (a Barricade told by ticks is read there).
    local outpost = point("zoutpost", "Horde")
    zones.zoutpost, prereqs.zoutpost = outpost, {}
    local function wave(at, tail) return string.format("w%x_%x_1", wall + at, tail or 1) end
    local function reliefWave(at, tail) return string.format("w%x_%x_1r", wall + at, tail or 1) end

    -- A relief says so in its id, and when its capturer began to stand on the point.
    local plain, dated = Lease:NewWaveId(), Lease:NewWaveId(wall + mono - 40)
    assert(not Lease:IsReliefWave(plain) and Lease:WaveBeganAt(plain) == wall + mono, "a capture's id changed")
    assert(Lease:IsReliefWave(dated) and Lease:WaveBeganAt(dated) == wall + mono - 40, "a relief does not say when it began: " .. dated)
    assert(Lease:WaveBeganAt(Lease:NewWaveId(wall + mono + 50)) == wall + mono
        and Lease:WaveBeganAt(Lease:NewWaveId(wall + mono - 4000)) == wall + mono, "a relief dated from the future, or from before the hour")
    assert(not Lease:IsElderWave(wave(29990), "zed", dated, "abel") and Lease:IsElderWave(dated, "abel", wave(29990), "zed")
        and Lease:IsElderWave(dated, "abel", wave(30001), "zed"), "a relief has no place among the captures of a point")
    assert(not Lease:IsReliefWave("wlegacy") and not Lease:IsReliefWave(nil) and not Lease:IsReliefWave("wr"), "anything is a relief")

    -- The members of our raid as the game shows them: on the disc, off it, or without a position.
    local members, here = {}, true
    local kept = { UnitExists, UnitIsPlayer, UnitFactionGroup, UnitGUID, C_Map.GetPlayerMapPosition, Overlord.Zones.GetCurrentPlayerZone }
    local function member(unit)
        local index = type(unit) == "string" and tonumber(unit:match("^raid(%d+)$"))
        return index and members[index] or nil
    end
    local function place(index, name, at, flags)
        members[index] = name and { name = name, at = at, dead = flags and flags.dead, offline = flags and flags.offline } or nil
    end
    UnitExists = function(unit) return member(unit) ~= nil end
    UnitIsPlayer = UnitExists
    UnitFactionGroup = function(unit) return member(unit) and "Alliance" or nil end
    UnitGUID = function(unit)
        if unit == "player" then return "Player-1-LOCALHERO" end
        local m = member(unit)
        return m and ("Player-1-" .. (m.name:upper():gsub(" ", ""))) or nil
    end
    GetUnitName = function(unit) local m = member(unit); return m and m.name or nil end
    UnitIsDead = function(unit) local m = member(unit); return m ~= nil and m.dead == true end
    UnitIsConnected = function(unit) local m = member(unit); return not (m and m.offline) end
    IsInRaid = function() return true end
    C_Map.GetPlayerMapPosition = function(_, unit)
        local m = member(unit)
        if m and m.at == "on" then return { GetXY = function() return 0.5, 0.5 end } end
        if m and m.at == "off" then return { GetXY = function() return 0.9, 0.9 end } end
    end
    local standOn = target
    Overlord.Zones.GetCurrentPlayerZone = function() return here and standOn or nil end

    -- A word of an ally's capture of a point, as Sync applies it.
    local function followOn(zone, name, id, hold, required)
        local tick = Lease:ValidateProgress(zone.id, "Alliance", name, id, wall + mono, hold, 0, required or 120, 3, name)
        -- (Words of the group: the capturer's own.)
        if tick then tick.firstHand = true end
        if not tick or not Lease:AdoptRemote(zone, "Alliance", name, tick) then return nil end
        zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
        zone.holdTimeElapsed, zone.isHolding = hold, true
        return zone._remoteCaptureLease
    end
    local function follow(name, id, hold) return followOn(target, name, id, hold) end
    local function stand(from, to) for at = from, to do mono = at; Lease:NoteStanding(target) end end
    local function fresh()
        restore(target, "Horde")
        target._standSince, target._standSeenAt, target._reliefSince = nil, nil, nil
    end

    -- The time stood on the point: counted second by second, lost with a break.
    fresh()
    assert(Lease:StandingSeconds(target) == nil, "stood before standing")
    stand(30000, 30010)
    assert(Lease:StandingSeconds(target) == 10, "ten seconds stood: " .. tostring(Lease:StandingSeconds(target)))
    mono = 30014
    assert(Lease:StandingSeconds(target) == nil, "a break of four seconds is still standing")
    stand(30014, 30016)
    assert(Lease:StandingSeconds(target) == 2, "the time stood before a break was kept")

    -- When does a capturer give way? He is a member of our group and says he is off the point.
    fresh()
    local A = wave(30100)
    place(1, "Ally Mate", "on")
    mono = 30110
    assert(follow("Ally Mate", A, 10), "fixture: the ally's capture")
    Lease:NoteFirstHand(target)
    assert(not Lease:ShouldRelieve(target), "one word of a capture is no reason to take it")
    mono = 30115; follow("Ally Mate", A, 15); Lease:NoteFirstHand(target)
    assert(not Lease:ShouldRelieve(target), "a capture that runs was taken over")
    place(1, "Ally Mate", "off")
    mono = 30120; follow("Ally Mate", A, 18); Lease:NoteFirstHand(target, true)
    local lease = target._remoteCaptureLease
    assert(lease.away == true and Lease:ShouldRelieve(target), "a capturer gone from the point keeps a capture nobody carries")
    -- A copy of that same state (a witness whisper, his answer to a map request) is no news:
    -- it neither counts as a tick nor takes back what he said.
    local ticks = lease.firstHandTicks
    Lease:NoteFirstHand(target)
    assert(lease.firstHandTicks == ticks and lease.away == true, "a copy of a state counted as a tick, or cleared what it said")
    -- He says so, but the game shows him standing on the disc (his position, on any layer).
    place(1, "Ally Mate", "on")
    assert(not Lease:ShouldRelieve(target), "a capturer whom the game shows on the point was relieved")
    -- No position to judge by (another map): his word is enough.
    place(1, "Ally Mate", nil)
    assert(Lease:ShouldRelieve(target), "a capturer who says he left, without a position, keeps his capture")
    -- Dead on the disc.
    place(1, "Ally Mate", "on", { dead = true })
    assert(Lease:ShouldRelieve(target), "a dead capturer keeps a capture nobody carries")
    -- Not a member of our group: never, whatever he says and however long his silence.
    place(1, nil)
    assert(not Lease:ShouldRelieve(target), "the capture of a player outside our group was taken over")
    place(1, "Ally Mate", "off")
    -- His last word came through a relay: nothing is decided on it.
    mono = 30127; follow("Ally Mate", A, 17)
    assert(not Lease:ShouldRelieve(target), "a relayed word decided a relief")
    -- His timer goes down by his own ticks and he does not say he left: enemies push him back
    -- where he stands. A contest, not an absence, even if we cannot see him (another layer).
    mono = 30130; follow("Ally Mate", A, 14); Lease:NoteFirstHand(target)
    assert(lease.rising == false and lease.lastHold == 14 and lease.away == nil and not Lease:ShouldRelieve(target),
        "a capturer pushed back by enemies was relieved (a contest dodged)")
    -- Silence of a capturer whose ticks came: only when the game itself shows him gone.
    mono = 30135; follow("Ally Mate", A, 20); Lease:NoteFirstHand(target)
    assert(not Lease:ShouldRelieve(target), "fixture: it runs again")
    mono = 30135 + Lease.RELIEF_SILENCE - 1
    assert(not Lease:ShouldRelieve(target), "a tick or two late is silence")
    mono = 30135 + Lease.RELIEF_SILENCE + 1
    assert(Lease:ShouldRelieve(target), "a capturer gone silent and standing off the point keeps his capture")
    place(1, "Ally Mate", "on")
    assert(not Lease:ShouldRelieve(target), "a silent capturer standing on the point (out of sight, or his ticks late) was relieved")
    place(1, "Ally Mate", nil)
    assert(not Lease:ShouldRelieve(target), "a silent capturer without a position was relieved on no evidence")
    place(1, "Ally Mate", nil, { offline = true })
    assert(Lease:ShouldRelieve(target), "a disconnected capturer keeps a capture nobody carries")
    place(1, "Ally Mate", "off")
    -- Never over a Barricade we validated.
    lease.barrierCommitted = true
    assert(not Lease:ShouldRelieve(target), "a relief would shed a Barricade")
    lease.barrierCommitted = nil
    assert(Lease:ShouldRelieve(target), "fixture: relievable again")
    -- Nor over one only his ticks tell of (we did not see the defender raise it).
    standOn = outpost
    mono = 30180
    assert(followOn(outpost, "Ally Mate", wave(30170), 10, 180), "fixture: a capture under a Barricade")
    Lease:NoteFirstHand(outpost)
    mono = 30185; followOn(outpost, "Ally Mate", wave(30170), 15, 180); Lease:NoteFirstHand(outpost, true)
    assert(outpost._remoteCaptureLease.toldRequired == 180 and outpost._remoteCaptureLease.away == true,
        "fixture: the ticks tell the longer hold: " .. tostring(outpost._remoteCaptureLease.toldRequired))
    assert(not Lease:ShouldRelieve(outpost), "a relief would shed a Barricade its capturer's ticks told of")
    outpost._standSince, outpost._standSeenAt = mono - 30, mono
    assert(not Lease:TakeOverStanding(outpost), "a capture under a told Barricade was taken over")
    Lease:ExpireRemote(outpost, "release")
    outpost._remoteCaptureLease, outpost.status, outpost.owner, outpost.isHolding = nil, "captured", "Horde", nil
    standOn = target
    -- Never a capture of the other faction.
    mono = 30200
    enemyWave(back, "Hugo Sky", wave(30200), 5)
    Lease:NoteFirstHand(back, true)
    mono = 30201
    assert(not Lease:ShouldRelieve(back), "the other faction's capture was to be relieved")
    restore(back, "Alliance")

    -- Whose turn: members of the group standing on the point go by name, a step apart.
    place(2, "Abel One", "on"); place(3, "Zed Last", "on")
    mono = 30210
    assert(Lease:StandingRank(target) == 1, "rank among those standing: " .. Lease:StandingRank(target))
    target._standSince, target._standSeenAt, target._reliefSince = nil, nil, nil
    assert(Lease:ShouldRelieve(target) and not Lease:ReliefDue(target), "a relief by a player who does not stand on the point")
    -- (We stood through the capture: our own time covers what the timer shows.)
    target._standSince, target._standSeenAt = 30100, 30209
    stand(30210, 30210)
    assert(not Lease:ReliefDue(target), "the second in line went first")
    stand(30211, 30211)
    assert(not Lease:ReliefDue(target), "the second in line went within the step")
    stand(30212, 30212)
    assert(Lease:ReliefDue(target), "the second in line never goes")
    place(2, nil); place(3, nil)
    target._reliefSince = nil
    stand(30213, 30215)
    assert(Lease:StandingRank(target) == 0 and Lease:ReliefDue(target), "the first in line waits")
    -- Came late, or came back (stood for less time than the timer shows): taking the capture
    -- over would set it back. After the whole line, whatever the name; still, in the end.
    target._standSince, target._standSeenAt, target._reliefSince = nil, nil, nil
    stand(30216, 30216)
    assert(not Lease:ReliefDue(target), "a late comer set the capture back at once")
    stand(30217, 30223)
    assert(not Lease:ReliefDue(target), "a late comer went before those who stood through the capture could")
    stand(30224, 30224)
    assert(Lease:ReliefDue(target), "a late comer never carries on a capture nobody else does")

    -- The relief itself: from what the timer showed, never from more than the time we stood.
    fresh()
    A = wave(30300)
    mono = 30310; follow("Ally Mate", A, 10); Lease:NoteFirstHand(target)
    assert(not Lease:TakeOverStanding(target), "a relief without standing on the point")
    stand(30318, 30330)
    mono = 30330; follow("Ally Mate", A, 30); Lease:NoteFirstHand(target, true)
    local lastTs = target._remoteCaptureLease.lastRemoteTs
    target._remoteCaptureLease.barrierCommitted = true
    assert(not Lease:TakeOverStanding(target), "a relief over a Barricade")
    target._remoteCaptureLease.barrierCommitted = nil
    local took, hold, previous = Lease:TakeOverStanding(target)
    assert(took and hold == 12 and previous == "Ally Mate", "stood 12 s under a timer at 30: " .. tostring(hold))
    assert(target.holdAuthorityLocal == true and target.isHolding == true and target._remoteCaptureLease == nil
        and target.holdTimeElapsed == 12 and target.holdTimeRequired == 120 and target.status == "in_progress"
        and target.owner == "Alliance" and target.zsOfficialCapturerName == "Local Hero", "the relief is not our capture")
    assert(Lease:IsReliefWave(target._localCaptureWaveId) and Lease:WaveBeganAt(target._localCaptureWaveId) == wall + 30318,
        "the relief is not dated from when we began to stand: " .. tostring(target._localCaptureWaveId))
    assert(Lease._IsTombstoned(target.id, "ally mate", A, lastTs), "a late copy of the relieved capture would take the point back")
    -- Stood longer than the timer showed: nothing is added to it.
    fresh()
    A = wave(30400)
    stand(30380, 30410)
    mono = 30410; follow("Ally Mate", A, 10); Lease:NoteFirstHand(target)
    stand(30411, 30420)
    mono = 30420; follow("Ally Mate", A, 20); Lease:NoteFirstHand(target, true)
    took, hold = Lease:TakeOverStanding(target)
    assert(took and hold == 20 and target.holdTimeElapsed == 20, "a relief went further than the capture it relieves: " .. tostring(hold))

    -- A capture of ours given up to an elder one: the time we stood is what it earned, not its
    -- age (pushed back for a while, its timer says less).
    fresh()
    mono = 30500
    target.status, target.owner, target.previousOwner, target.holdTimeElapsed = "in_progress", "Alliance", "Horde", 12
    target.isHolding, target.holdAuthorityLocal = true, true
    target._localCaptureWaveId, target._localCaptureOpenedAt = wave(30460, 2), mono - 40
    target._localCaptureBase = { status = "captured", owner = "Horde", capturedTime = wall - 500, updatedAt = wall - 500,
        holdTimeElapsed = 0, holdTimeRequired = 120 }
    local elder = Lease:ValidateProgress(target.id, "Alliance", "Ally Mate", wave(30455), wall + mono, 20, 0, 120, 3, "Ally Mate")
    elder.physicalPresenceGuid = "Player-1-ALLYMATE"
    assert(Lease:YieldToElderWave(target, "Alliance", "Ally Mate", elder, true), "fixture: we give way to the elder capture")
    assert(Lease:StandingSeconds(target) == 12, "a capture 40 s old with 12 s on its timer stood " .. tostring(Lease:StandingSeconds(target)))

    -- Those who watch (members of the group away from the point): told first-hand that the
    -- capturer is away, they follow the capture carried on, from no further than his stood.
    here = false
    fresh()
    A = wave(31000)
    mono = 31010; follow("Ally Mate", A, 10); Lease:NoteFirstHand(target)
    mono = 31015; follow("Ally Mate", A, 15); Lease:NoteFirstHand(target)
    mono = 31020; follow("Ally Mate", A, 12); Lease:NoteFirstHand(target)
    -- (Begun within two seconds of the relieved one, as a mate who stepped on the point with
    -- its capturer: the very case in which a release ends a silent younger capture.)
    local B = wave(31001, 7)
    mono = 31021
    assert(not follow("Other Mate", B, 13) and target._remoteCaptureLease.originKey == "ally mate",
        "a timer going down alone (a contest) let another capture take its place")
    mono = 31022; follow("Ally Mate", A, 11); Lease:NoteFirstHand(target, true)
    mono = 31023
    assert(not follow("Other Mate", B, 60) and target._remoteCaptureLease.originKey == "ally mate",
        "a capture far ahead of the relieved one took its place")
    assert(follow("Other Mate", B, 14) and target._remoteCaptureLease.originKey == "other mate",
        "a capture carried on was not followed")
    mono = 31024
    assert(not follow("Ally Mate", A, 9) and target._remoteCaptureLease.originKey == "other mate",
        "the relieved capture took the point back while the relief runs")
    -- The relief went silent and the relieved capturer ticks again (he came back before he
    -- heard of it, and the relief gave way to him): his capture is followed again.
    mono = 31034
    assert(follow("Ally Mate", A, 19) and target._remoteCaptureLease.originKey == "ally mate",
        "a capturer who came back left us on the timer of a relief nobody holds")
    -- The release of the relieved capture does not end the relief.
    fresh()
    A = wave(31100)
    mono = 31110; follow("Ally Mate", A, 10); Lease:NoteFirstHand(target)
    mono = 31115; follow("Ally Mate", A, 15); Lease:NoteFirstHand(target, true)
    mono = 31116
    assert(follow("Other Mate", wave(31101, 7), 14), "fixture: the relief is followed")
    assert(Lease:ReceiveRelease(target.id .. ":" .. A .. ":Ally Mate", "Ally Mate") and target._remoteCaptureLease ~= nil
        and target._remoteCaptureLease.originKey == "other mate", "the release of the relieved capture ended the relief")
    -- The relieved capturer is seen back on the point: his capture is followed again at once.
    here = true
    fresh()
    A = wave(31200)
    place(1, "Ally Mate", "on")
    mono = 31210; follow("Ally Mate", A, 10); Lease:NoteFirstHand(target)
    mono = 31215; follow("Ally Mate", A, 15); Lease:NoteFirstHand(target, true)
    mono = 31216
    assert(follow("Other Mate", wave(31201, 7), 14), "fixture: the relief is followed")
    mono = 31219
    assert(follow("Ally Mate", A, 16) and target._remoteCaptureLease.originKey == "ally mate",
        "a capturer seen back on the point did not get his followers back")
    place(1, "Ally Mate", "off")
    here = false

    -- Those who only hold the relieved capture's clock know a relief by its id.
    fresh()
    A = wave(32000)
    mono = 32005; follow("Ally Mate", A, 5)
    mono = 32035
    assert(not follow("Other Mate", wave(32003, 7), 33), "another capture begun later took the clock of the first")
    assert(not follow("Other Mate", reliefWave(32003, 8), 80), "a relief far ahead of the clock it relieves")
    -- Through a relay, a relief dated before the capture it relieves is no relief of it.
    local early = Lease:ValidateProgress(target.id, "Alliance", "Other Mate", reliefWave(31980, 8), wall + mono, 33, 0, 120, 3, "Other Mate")
    assert(early and not Lease:AdoptRemote(target, "Alliance", "Other Mate", early) and target._remoteCaptureLease.originKey == "ally mate",
        "a relief dated before the capture it relieves took its place")
    -- A name from a packet, for a chat line: no colour, link or texture code, no line break, 48 bytes.
    assert(Lease:DisplayName("Hugo Sky|cFFFF0000red|r") == "Hugo Sky" and Lease:DisplayName("A|Hlink|h") == "A"
        and Lease:DisplayName("Two\nLines") == "Two" and Lease:DisplayName(nil) == "?" and Lease:DisplayName("|T1|t") == "?"
        and #Lease:DisplayName(string.rep("x", 300)) == 48 and Lease:DisplayName("\195\137lodie Sky") == "\195\137lodie Sky",
        "a name from a packet reaches the chat with its codes")
    assert(follow("Other Mate", reliefWave(32001, 9), 33) and target._remoteCaptureLease.originKey == "other mate",
        "a relief was not followed by those who hold the clock of the relieved capture")
    assert(Lease:ReceiveRelease(target.id .. ":" .. A .. ":Ally Mate", "Ally Mate") and target._remoteCaptureLease ~= nil,
        "the release of the relieved capture ended a relief followed by its id")
    -- Of two reliefs heard, the elder is followed, as of any two captures (not the last heard).
    mono = 32037
    assert(not follow("Third Mate", reliefWave(32002, 4), 34) and target._remoteCaptureLease.originKey == "other mate",
        "a younger relief took the place of the one followed")
    assert(follow("First Mate", reliefWave(32000, 4), 34) and target._remoteCaptureLease.originKey == "first mate",
        "the elder of two reliefs was not followed")
    -- A capture that ticks is not replaced because an id says "relief": only when it is silent.
    fresh()
    A = wave(32100)
    mono = 32105; follow("Ally Mate", A, 5)
    mono = 32110; follow("Ally Mate", A, 10)
    mono = 32113
    assert(not follow("Other Mate", reliefWave(32101, 9), 11) and target._remoteCaptureLease.originKey == "ally mate",
        "an id saying relief took the place of a capture that ticks")
    mono = 32120
    assert(follow("Other Mate", reliefWave(32101, 9), 18) and target._remoteCaptureLease.originKey == "other mate",
        "a relief was not followed over a capture gone silent")

    -- The other side: we left the point of our capture, a member of our group standing on it
    -- carries it on.
    local grouped = {}
    Overlord.Sync.SendToGroup = function(_, kind, payload) grouped[#grouped + 1] = kind .. ":" .. payload; return true end
    local function ourCapture(at)
        fresh()
        target.status, target.owner, target.previousOwner, target.holdTimeElapsed = "in_progress", "Alliance", "Horde", 30
        target.isHolding, target.holdAuthorityLocal = true, true
        target._localCaptureWaveId, target._localCaptureOpenedAt = wave(at, 2), mono - 30
        target._localCaptureBase = { status = "captured", owner = "Horde", capturedTime = wall - 500, updatedAt = wall - 500,
            holdTimeElapsed = 0, holdTimeRequired = 120 }
    end
    local function word(name, id, hold)
        return Lease:ValidateProgress(target.id, "Alliance", name, id, wall + mono, hold, 0, 120, 3, name)
    end
    place(4, "Other Mate", "on")
    mono = 33040
    ourCapture(33000)
    local relief = word("Other Mate", reliefWave(33005, 9), 28)
    assert(relief, "fixture: the relief's word")
    assert(not Lease:YieldAwayWave(target, "Alliance", "Other Mate", relief, false) and target.holdAuthorityLocal == true,
        "a name written by a relay made us give up our capture")
    here = true
    assert(not Lease:YieldAwayWave(target, "Alliance", "Other Mate", relief, true), "we gave up a capture we stand on")
    here = false
    target._captureBarrierCommitted = true
    assert(not Lease:YieldAwayWave(target, "Alliance", "Other Mate", relief, true), "gave way over a Barricade")
    target._captureBarrierCommitted = nil
    -- Any other capture of the point is not carrying ours on: one begun before ours, one begun
    -- after it (a guild mate's on another layer), a relief by a player outside our group.
    local older = word("Other Mate", wave(32990, 4), 28)
    assert(older and not Lease:YieldAwayWave(target, "Alliance", "Other Mate", older, true) and target.holdAuthorityLocal == true,
        "a capture begun before ours passed for its relief")
    local younger = word("Other Mate", wave(33020, 4), 15)
    assert(younger and not Lease:YieldAwayWave(target, "Alliance", "Other Mate", younger, true) and target.holdAuthorityLocal == true,
        "we gave up our capture for another one begun while we were off the point")
    local stranger = word("Far Stranger", reliefWave(33005, 3), 28)
    assert(stranger and not Lease:YieldAwayWave(target, "Alliance", "Far Stranger", stranger, true) and target.holdAuthorityLocal == true,
        "we gave up our capture to a relief by a player outside our group")
    local relayed = #sent
    assert(Lease:YieldAwayWave(target, "Alliance", "Other Mate", relief, true), "we kept a capture we left while an ally carries it on")
    assert(target.holdAuthorityLocal == nil and target._localCaptureWaveId == nil and target.isHolding == false
        and target._remoteCaptureLease and target._remoteCaptureLease.originKey == "other mate"
        and target.zsOfficialCapturerName == "Other Mate" and target.status == "in_progress", "we do not follow the relief")
    assert(#grouped == 1 and grouped[1] == "ZR:" .. target.id .. ":" .. wave(33000, 2) .. ":Local Hero" and #sent == relayed,
        "the capture given up is released to the group, and to the group only: " .. tostring(grouped[1]) .. " / " .. (#sent - relayed))
    assert(Lease._IsTombstoned(target.id, "local hero", wave(33000, 2)), "a late copy of our capture given up would come back")
    -- A relief dated before our capture (its capturer stood on the point under the capture
    -- that ours relieved) is one all the same.
    mono = 33140
    ourCapture(33100)
    relief = word("Other Mate", reliefWave(33080, 9), 28)
    assert(relief and Lease:YieldAwayWave(target, "Alliance", "Other Mate", relief, true)
        and target._remoteCaptureLease.originKey == "other mate", "a relief dated before our capture was not followed")

    -- The capturer's own release (he left the front, logged out): the capture goes on from the
    -- time we stood there; without it, from nothing as before.
    here = true
    fresh()
    A = wave(34000)
    mono = 34010; follow("Ally Mate", A, 10)
    target._standSince, target._standSeenAt = 33995, 34009
    stand(34010, 34030)
    mono = 34030; follow("Ally Mate", A, 30)
    assert(Lease:ReceiveRelease(target.id .. ":" .. A .. ":Ally Mate", "Ally Mate"), "fixture: his release")
    assert(target.holdAuthorityLocal == true and target.holdTimeElapsed == 30 and Lease:IsReliefWave(target._localCaptureWaveId),
        "his release handed the capture over from " .. tostring(target.holdTimeElapsed))
    -- We stood there for less time than his timer shows: not at once (somebody may have stood
    -- through it), then from our own time.
    fresh()
    A = wave(34050)
    mono = 34060; follow("Ally Mate", A, 10)
    stand(34060, 34080)
    mono = 34080; follow("Ally Mate", A, 30)
    assert(Lease:ReceiveRelease(target.id .. ":" .. A .. ":Ally Mate", "Ally Mate") and target.holdAuthorityLocal ~= true
        and target._remoteCaptureLease and target._remoteCaptureLease.releasedAt, "a late comer took the released capture at once")
    stand(34081, 34085)
    assert(not Lease:ReliefDue(target), "a late comer went before the line")
    -- (Standing on, his own time comes within three seconds of the timer: nothing to lose.)
    stand(34086, 34087)
    assert(Lease:ReliefDue(target), "a late comer never takes a released capture")
    took, hold = Lease:TakeOverStanding(target)
    assert(took and hold == 27, "a late comer carries the capture on from his own time: " .. tostring(hold))
    fresh()
    A = wave(34100)
    mono = 34110; follow("Ally Mate", A, 10)
    mono = 34130; follow("Ally Mate", A, 30)
    assert(Lease:ReceiveRelease(target.id .. ":" .. A .. ":Ally Mate", "Ally Mate"), "fixture: his release")
    assert(target.holdAuthorityLocal == true and target.holdTimeElapsed == 0 and not Lease:IsReliefWave(target._localCaptureWaveId),
        "a hand-over without the time stood did not start from nothing")
    -- 2.8.4: held back on this point by unseen defenders (ZoneDefense HeldBack): his release is
    -- not taken over, it ends here; a handover's short wait takes it over as before.
    local _, locks = Defense._Peek()
    for _, heldBack in ipairs({ true, false }) do
        fresh()
        A = wave(heldBack and 34140 or 34145)
        mono = 34150; follow("Ally Mate", A, 10)
        mono = 34160; follow("Ally Mate", A, 20)
        locks[target.id] = { untilAt = GetTime() + Defense.LOCK, layer = tonumber(Overlord.Shard.layerEpoch) or 0,
            held = heldBack or nil }
        assert(Lease:ReceiveRelease(target.id .. ":" .. A .. ":Ally Mate", "Ally Mate"), "fixture: his release")
        if heldBack then
            assert(target.holdAuthorityLocal ~= true and target._remoteCaptureLease == nil and target._localCaptureWaveId == nil,
                "held back by unseen defenders, we took an ally's capture over")
        else
            assert(target.holdAuthorityLocal == true, "a handover's wait refused an ally's capture")
        end
        locks[target.id] = nil
    end

    -- One player at a time: not the first in line, we keep the released capture on screen for
    -- our turn, follow whoever takes it first, and let it go if nobody does.
    fresh()
    place(2, "Abel One", "on")
    A = wave(34200)
    mono = 34210; follow("Ally Mate", A, 10)
    target._standSince, target._standSeenAt = 34200, 34209
    stand(34210, 34230)
    mono = 34230; follow("Ally Mate", A, 30)
    assert(Lease:ReceiveRelease(target.id .. ":" .. A .. ":Ally Mate", "Ally Mate"), "fixture: his release")
    assert(target.holdAuthorityLocal ~= true and target._remoteCaptureLease and target._remoteCaptureLease.releasedAt == mono
        and target.status == "in_progress", "the second in line took the capture at once")
    assert(Lease:ShouldRelieve(target) and not Lease:ReliefDue(target), "the second in line did not wait his turn")
    -- The first in line is heard: his capture is followed, whatever its id.
    mono = 34231
    assert(follow("Abel One", wave(34212, 5), 20) and target._remoteCaptureLease.originKey == "abel one"
        and target._remoteCaptureLease.releasedAt == nil, "the capture taken by the first in line was not followed")
    -- Nobody is heard: our turn comes.
    fresh()
    A = wave(34300)
    mono = 34310; follow("Ally Mate", A, 10)
    target._standSince, target._standSeenAt = 34300, 34309
    stand(34310, 34330)
    mono = 34330; follow("Ally Mate", A, 30)
    assert(Lease:ReceiveRelease(target.id .. ":" .. A .. ":Ally Mate", "Ally Mate"), "fixture: his release")
    stand(34331, 34331)
    assert(not Lease:ReliefDue(target), "our turn came at once")
    stand(34332, 34332)
    assert(not Lease:ReliefDue(target), "our turn came within the step")
    stand(34333, 34333)
    assert(Lease:ReliefDue(target), "our turn never comes")
    took, hold = Lease:TakeOverStanding(target)
    assert(took and hold == 30 and Lease:IsReliefWave(target._localCaptureWaveId)
        and Lease._IsTombstoned(target.id, "ally mate", A), "our turn: the capture goes on from " .. tostring(hold))
    -- We left the point before our turn: the released capture does not stay on the map.
    fresh()
    A = wave(34400)
    mono = 34410; follow("Ally Mate", A, 10)
    target._standSince, target._standSeenAt = 34400, 34409
    stand(34410, 34430)
    mono = 34430; follow("Ally Mate", A, 30)
    assert(Lease:ReceiveRelease(target.id .. ":" .. A .. ":Ally Mate", "Ally Mate") and target._remoteCaptureLease, "fixture: kept for our turn")
    mono = 34445
    assert(not Lease:MaybeExpire(target) and target._remoteCaptureLease, "a capture kept for the last in line was dropped before his turn")
    mono = 34449
    assert(Lease:MaybeExpire(target) and target._remoteCaptureLease == nil, "a released capture nobody took stayed on the map")
    -- Over a Barricade nobody waits: the hand-over starts from nothing at once, as it always
    -- did (waiting, nobody could take it and the timer stayed on a capture nobody held).
    fresh()
    A = wave(34500)
    mono = 34510; follow("Ally Mate", A, 10)
    target._standSince, target._standSeenAt = 34500, 34509
    stand(34510, 34530)
    mono = 34530; follow("Ally Mate", A, 30)
    target._remoteCaptureLease.barrierCommitted = true
    assert(Lease:ReceiveRelease(target.id .. ":" .. A .. ":Ally Mate", "Ally Mate") and target.holdAuthorityLocal == true
        and target.holdTimeElapsed == 0 and not Lease:IsReliefWave(target._localCaptureWaveId),
        "a capture under a Barricade, released, was kept for a turn nobody can take")
    place(2, nil)

    -- The network report (/ov network) says what these rules did since login.
    local report = Defense:GetDiagnostics()
    assert(Lease.stats.relieved == 5 and Lease.stats.handedOn == 2 and Lease.stats.yielded >= 1,
        "reliefs are not counted: " .. Lease.stats.relieved .. "/" .. Lease.stats.handedOn .. "/" .. Lease.stats.yielded)
    assert(report:find("5 carried on by us after the capturer left", 1, true)
        and report:find("2 of ours carried on by a group mate;", 1, true)
        and report:find(Lease.stats.yielded .. " of ours given to the first capture of the point", 1, true)
        and report:find("not counted (switch off)", 1, true), "the report does not say what the capture rules did: " .. report)

    -- The rule switched off (RELIEF_ON): no time stood is counted, so nothing is carried on,
    -- a hand-over starts from nothing as before, and no capture of ours is given up.
    Lease.RELIEF_ON = false
    fresh()
    A = wave(35000)
    mono = 35010; follow("Ally Mate", A, 10); Lease:NoteFirstHand(target)
    stand(35010, 35030)
    mono = 35030; follow("Ally Mate", A, 30); Lease:NoteFirstHand(target, true)
    assert(Lease:StandingSeconds(target) == nil and not Lease:ReliefDue(target) and not Lease:TakeOverStanding(target),
        "switched off, a capture was carried on")
    mono = 35032
    assert(not follow("Other Mate", reliefWave(35012, 3), 30) and target._remoteCaptureLease.originKey == "ally mate",
        "switched off, a relief was followed")
    assert(Lease:ReceiveRelease(target.id .. ":" .. A .. ":Ally Mate", "Ally Mate") and target.holdAuthorityLocal == true
        and target.holdTimeElapsed == 0 and not Lease:IsReliefWave(target._localCaptureWaveId), "switched off, a hand-over did not start from nothing")
    here = false
    mono = 35140
    ourCapture(35100)
    relief = word("Other Mate", reliefWave(35105, 9), 28)
    assert(relief and not Lease:YieldAwayWave(target, "Alliance", "Other Mate", relief, true) and target.holdAuthorityLocal == true,
        "switched off, we gave up our capture")
    Lease.RELIEF_ON = true

    fresh()
    zones.zoutpost, prereqs.zoutpost = nil, nil
    UnitExists, UnitIsPlayer, UnitFactionGroup, UnitGUID, C_Map.GetPlayerMapPosition, Overlord.Zones.GetCurrentPlayerZone = unpack(kept, 1, 6)
    GetUnitName, IsInRaid, UnitIsDead, UnitIsConnected, Overlord.Sync.SendToGroup = nil, nil, nil, nil, nil
end

-- ---------------------------------------------------------------------------
-- 2.8.3: followers of a capture on hold are told (Kaelith, 2026-12-01)
-- ---------------------------------------------------------------------------
do
    local function wid(at) return string.format("w%x_1_1", wall + at) end
    -- A capture of our group on hold on its capturer's client: those who follow it are told too.
    Defense:_Reset()
    printed = {}
    mono = 92000
    local ally = Lease:ValidateProgress(capital.id, "Alliance", "Ally Mate", wid(92000), wall + 92000, 30, 0, 480, 3, "Ally Mate")
    assert(ally and Lease:AdoptRemote(capital, "Alliance", "Ally Mate", ally), "fixture: our group's siege")
    capital.status, capital.owner, capital.previousOwner = "in_progress", "Alliance", "Horde"
    assert(not Defense:NoteFollowedHold(capital) and #printed == 0, "a hold said with nothing in the way")
    mono = 92060
    enemyWave(back, "Hugo Sky", wid(92060), 0)
    assert(not Defense:NoteFollowedHold(capital) and #printed == 0, "a point only attacked behind it holds no siege")
    restore(back, "Alliance")
    mono = 92062
    taken(back, 92061)
    taken(flank, 92061)
    assert(Defense:NoteFollowedHold(capital) and #printed == 1 and printed[1]:find("back", 1, true),
        "a follower was not told why the timer stopped")
    assert(not Defense:NoteFollowedHold(capital) and #printed == 1, "the follower is told again at once")
    ours(back)
    ours(flank)
    Lease:ExpireRemote(capital, "release")
    capital._remoteCaptureLease = nil
    restore(capital, "Horde")
end

-- ---------------------------------------------------------------------------
-- A siege (an enemy capital): one point missing is no matter; from two on it waits RETAKE_WAIT
-- seconds from the last one taken, its time kept
-- ---------------------------------------------------------------------------
do
    Defense:_Reset()
    printed = {}
    local siege = capital
    mono = 93000
    ourCapture(siege, 93000, 480)
    mono = 93100
    enemyWave(back, "Hugo Sky", newWave(93050), 0)
    is(siege, "go", back, "a point under attack stopped a siege")
    enemyWave(flank, "Hugo Sky", newWave(93050), 0)
    is(siege, "go", nil, "two points under attack stopped a siege")
    restore(flank, "Alliance")
    ours(flank)
    taken(back, 93100)
    is(siege, "go", back, "one point taken stopped a siege")
    enemyWave(flank, "Hugo Sky", newWave(93050), 0)
    is(siege, "go", back, "one point taken and another attacked stopped a siege; or the one attacked is named")
    restore(flank, "Alliance")
    ours(flank)
    taken(back, 92900)
    is(siege, "cancel", back, "a point lost before the siege began let it go on")
    -- Two missing: on hold, the point named, and what is left to retake it.
    taken(back, 93100)
    taken(flank, 93110)
    mono = 93110
    is(siege, "hold", nil, "two points taken did not hold the siege")
    local _, blocker, at = Defense:ChainFate(siege)
    assert(blocker == back and at == wall + 93110, "the wait counts from the last point taken")
    Defense:SetFrozen(siege, true, blocker, at)
    Defense:SetFrozen(siege, true, blocker, at)
    assert(Defense:IsFrozen(siege) and #printed == 1 and printed[1]:find("back", 1, true) and printed[1]:find("5 min", 1, true),
        "the raid is not told what to retake, and how long it has: " .. tostring(printed[1]))
    assert(Defense.stats.frozen == 1 and Defense:GetDiagnostics():find("1 sieges put on hold", 1, true), "said or counted twice: " .. Defense:GetDiagnostics())
    -- Retaking one is enough; while it is being retaken the siege still waits, and names the other.
    beingRetaken(back)
    is(siege, "hold", flank, "a retake under way: the point nobody retakes is the one to name")
    ours(back)
    is(siege, "go", flank, "one point retaken, the siege must go on")
    -- (The map is looked at first, the second it stops waiting.)
    refreshes = 0
    assert(Defense:IsFrozen(siege) and refreshes == 1 and siege._chainFrozen == nil and not Defense:IsFrozen(siege),
        "the siege stayed on hold, or went on before the map was looked at")
    taken(back, 93100)
    -- RETAKE_WAIT from the last one taken; RETAKE_GRACE more only while all of them are being retaken.
    mono = 93110 + Defense.RETAKE_WAIT
    is(siege, "hold", nil, "the wait ended early")
    mono = mono + 1
    is(siege, "cancel", back, "the wait never ends")
    beingRetaken(back)
    is(siege, "cancel", flank, "one point being retaken stretched the wait for another nobody retakes")
    beingRetaken(flank)
    is(siege, "hold", nil, "retakes begun in time were cut off by the wait")
    mono = 93110 + Defense.RETAKE_WAIT + Defense.RETAKE_GRACE + 1
    is(siege, "cancel", nil, "a retake stretched the wait for good")
    taken(back, 93100)
    taken(flank, 93110)
    mono = 93150
    -- Those who follow the siege are told the same.
    Defense:_Reset()
    printed = {}
    siege.holdAuthorityLocal, siege.isHolding = nil, nil
    local follow = Lease:ValidateProgress(siege.id, "Alliance", "Ally Mate", waveId(93000), wall + 93150, 60, 0, 480, 3, "Ally Mate")
    assert(follow and Lease:AdoptRemote(siege, "Alliance", "Ally Mate", follow), "fixture: a followed siege")
    siege.status, siege.owner, siege.previousOwner = "in_progress", "Alliance", "Horde"
    assert(Defense:NoteFollowedHold(siege) and #printed == 1 and printed[1]:find("back", 1, true) and printed[1]:find("5", 1, true),
        "a follower was not told what to retake: " .. tostring(printed[1]))
    -- Followers' timer stops on hold, and falls as told when its capturer's time falls (enemies on
    -- the capital, or the capturer gone to retake the point).
    do
        -- (Zones.lua's own function, loaded beside this harness's map.)
        local stub, activate = Overlord.Zones, Overlord.Fronts.Activate
        Overlord.Fronts.Activate = activate or function() end
        wipe = wipe or function(t) for k in pairs(t) do t[k] = nil end return t end
        dofile("Zones.lua")
        local realZones = Overlord.Zones
        Overlord.Zones, Overlord.Fronts.Activate = stub, activate
        siege.holdTimeElapsed, siege._observerDisplayHold, siege._observerDisplayNetworkFloor = 300, nil, nil
        siege._observerHoldFrozen, siege.updatedAt = nil, wall + mono
        assert(Defense:FollowedOnHold(siege), "fixture: the followed siege is on hold")
        local shown = realZones:GetObserverHoldTimeElapsed(siege)
        assert(shown >= 300, "a followed siege on hold showed less than told: " .. shown)
        mono = mono + 20
        assert(realZones:GetObserverHoldTimeElapsed(siege) == shown, "a followed siege on hold ran on with the clock")
        siege.holdTimeElapsed = 250
        assert(realZones:GetObserverHoldTimeElapsed(siege) == 250,
            "the capturer's time fell on hold and followers still showed the frozen value: " .. realZones:GetObserverHoldTimeElapsed(siege))
        siege.holdTimeElapsed = 240
        assert(realZones:GetObserverHoldTimeElapsed(siege) == 240, "the second fall was not shown")
        mono = mono + 5
        assert(realZones:GetObserverHoldTimeElapsed(siege) == 240, "after a fall, the hold ran on again")
        siege.holdTimeElapsed, siege._observerHoldFrozen = 0, nil
        mono = 93150
    end
    -- The time left to retake, not always five minutes: told 3 minutes after the point was taken, 2.
    Defense:_Reset()
    printed = {}
    mono = 93100 + 180
    Defense:SayHold(siege, back, wall + 93100)
    assert(#printed == 1 and printed[1]:find("2 min", 1, true), "the line did not say what is left: " .. tostring(printed[1]))
    mono = 93150
    -- The other faction (the back point's taker) asks for no map: ours misses nothing.
    Overlord.PlayerFaction = "Horde"
    assert(Defense:ChainBrokenOnlyByOurWaves(siege, "Alliance"), "a siege going on over points we took made us ask for maps")
    taken(back, 92900)
    assert(not Defense:ChainBrokenOnlyByOurWaves(siege, "Alliance"), "a point we took before the siege is a real difference")
    Overlord.PlayerFaction = "Alliance"
    ours(back)
    ours(flank)
    Lease:ExpireRemote(siege, "release")
    siege._remoteCaptureLease = nil
    restore(siege, "Horde")
    siege.holdTimeRequired = 120
end

-- Every language has the six lines, with their slots.
do
    local files = { "Locales.lua", "GuideLocales.lua", "Locales_ptBR.lua", "Locales_zhCN.lua" }
    local function slots(text) local n = 0 for _ in text:gmatch("%%[sd]") do n = n + 1 end return n end
    for _, loc in ipairs({ "enUS", "frFR", "esES", "deDE", "ruRU", "ptBR", "zhCN" }) do
        local kept = Overlord
        Overlord = { L = {} }
        GetLocale = function() return loc end
        for _, file in ipairs(files) do assert(loadfile(file))() end
        local L = Overlord.L
        assert(type(L.DEFENSE_UNSEEN_ATTACKER) == "string" and slots(L.DEFENSE_UNSEEN_ATTACKER) == 3, loc .. ": DEFENSE_UNSEEN_ATTACKER")
        assert(type(L.DEFENSE_UNSEEN_ATTACKER_INFO) == "string" and slots(L.DEFENSE_UNSEEN_ATTACKER_INFO) == 2
            and string.format(L.DEFENSE_UNSEEN_ATTACKER_INFO, "Z", "N"), loc .. ": DEFENSE_UNSEEN_ATTACKER_INFO")
        assert(type(L.DEFENSE_UNSEEN_DEFENDERS) == "string" and slots(L.DEFENSE_UNSEEN_DEFENDERS) == 2, loc .. ": DEFENSE_UNSEEN_DEFENDERS")
        assert(string.format(L.DEFENSE_UNSEEN_ATTACKER, "Z", "N", 3) and string.format(L.DEFENSE_UNSEEN_DEFENDERS, "Z", 3)
            and string.format(L.CAPTURE_ON_HOLD_RETAKE, "Z", "B", 3), loc .. ": a line does not format")
        assert(type(L.CAPTURE_RELIEVED) == "string" and slots(L.CAPTURE_RELIEVED) == 2 and string.format(L.CAPTURE_RELIEVED, "Z", "N"),
            loc .. ": CAPTURE_RELIEVED")
        assert(type(L.CAPTURE_HANDED_ON) == "string" and slots(L.CAPTURE_HANDED_ON) == 2 and string.format(L.CAPTURE_HANDED_ON, "Z", "N"),
            loc .. ": CAPTURE_HANDED_ON")
        -- 2.8.3
        assert(type(L.CAPTURE_ON_HOLD_RETAKE) == "string" and slots(L.CAPTURE_ON_HOLD_RETAKE) == 3
            and string.format(L.CAPTURE_ON_HOLD_RETAKE, "Z", "B", 5), loc .. ": CAPTURE_ON_HOLD_RETAKE")
        -- 3.0.1
        local new = { CAPTURE_CANCELLED_BY = { "Z", "B" }, CAPTURE_TAKEN_BEHIND = { "Z", "B" }, DEFENSE_UNSEEN_DELAY = { "Z" },
            CAPTURE_LOST_HELD = { "Z", 2 }, UI_UNSEEN_DELAY = {}, CAPTURE_UNSEEN_DEFEND = { "Z", "N" } }
        for key, args in pairs(new) do
            assert(type(L[key]) == "string" and slots(L[key]) == #args and string.format(L[key], unpack(args)), loc .. ": " .. key)
        end
        if loc ~= "enUS" then
            local english = { L = {} }
            Overlord, GetLocale = english, function() return "enUS" end
            for _, file in ipairs(files) do assert(loadfile(file))() end
            for key in pairs(new) do assert(L[key] ~= english.L[key], loc .. ": still in English: " .. key) end
            assert(L.CAPTURE_ON_HOLD_RETAKE ~= english.L.CAPTURE_ON_HOLD_RETAKE, loc .. ": the 2.8.3 line is still in English")
            assert(L.DEFENSE_UNSEEN_ATTACKER_INFO ~= english.L.DEFENSE_UNSEEN_ATTACKER_INFO
                and L.CAPTURE_RELIEVED ~= english.L.CAPTURE_RELIEVED and L.CAPTURE_HANDED_ON ~= english.L.CAPTURE_HANDED_ON,
                loc .. ": a line is still in English")
        end
        Overlord = kept
    end
end

-- ---------------------------------------------------------------------------
-- 2.8.4: standing on a point somebody we cannot see captures (Kaelith: another layer)
-- ---------------------------------------------------------------------------
do
    Defense:_Reset()
    printed = {}
    mono = mono + 1000
    local savedScan, savedSight = Overlord.ZoneControl.GetCachedScan, Lease.CapturerInSight
    local sight, scanZone = false, back.id
    Lease.CapturerInSight = function() return sight end
    Overlord.ZoneControl.GetCachedScan = function() return { zoneId = scanZone, visibleEnemy = visibleEnemy } end
    visibleEnemy, blocked = 0, false
    back.zsRelayCapturerShard = nil
    -- The other faction's capture of our point.
    enemyWave(back, "Hugo Sky", "wunseen", 3)
    -- (ZoneTickOne marks a player standing on a point under capture holding, without leading it.)
    back.isHolding = true
    assert(not Defense:TickUnseenCapture(back) and #printed == 0, "unseen: told before the capturer could walk into sight")
    mono = mono + Defense.UNSEEN_WAIT + 0.1
    sight = true
    assert(not Defense:TickUnseenCapture(back) and #printed == 0 and not Defense:CaptureUnseen(back),
        "unseen: a line for a capturer in sight")
    sight, visibleEnemy = false, 1
    mono = mono + Defense.UNSEEN_CHECK
    assert(not Defense:TickUnseenCapture(back) and #printed == 0, "unseen: a line with an enemy in sight")
    visibleEnemy = 0
    back.zsRelayCapturerShard = 7000
    mono = mono + Defense.UNSEEN_CHECK
    assert(not Defense:TickUnseenCapture(back) and #printed == 0, "unseen: a line for a capturer proven on our layer")
    back.zsRelayCapturerShard = nil
    blocked = true
    mono = mono + Defense.UNSEEN_CHECK
    assert(not Defense:TickUnseenCapture(back) and #printed == 0 and not Defense:CaptureUnseen(back),
        "unseen: a player who cannot capture was told")
    blocked = false
    mono = mono + Defense.UNSEEN_CHECK
    assert(not Defense:TickUnseenCapture(back) and #printed == 0, "unseen: told at once after dismounting")
    mono = mono + Defense.UNSEEN_WAIT + 0.1
    assert(Defense:TickUnseenCapture(back), "unseen: the enemy capture out of sight was not told")
    assert(#printed == 1 and printed[1]:find("Hugo Sky", 1, true) and printed[1]:find("another layer", 1, true)
        and printed[1]:find("No capture can start", 1, true), "unseen: wrong enemy line: " .. tostring(printed[1]))
    assert(Defense:CaptureUnseen(back), "unseen: the panel was not told")
    mono = mono + Defense.UNSEEN_CHECK
    assert(not Defense:TickUnseenCapture(back) and #printed == 1, "unseen: told twice for one capture")
    -- The defender's own line (TickDefender, marks differ) is not said on top of it.
    back.zsRelayCapturerShard = 9000
    mono = mono + Defense.FIRST_WAIT + Defense.SPREAD
    Defense:TickDefender(back)
    assert(#printed == 1, "unseen: the defender's line came on top of it")
    back.zsRelayCapturerShard = nil
    -- Nobody ticks (the player left the point): the panel flag fades.
    mono = mono + 4
    assert(not Defense:CaptureUnseen(back), "unseen: the panel flag outlived its tick")
    restore(back, "Alliance")
    assert(not Defense:TickUnseenCapture(back) and back._captureUnseen == nil, "unseen: a point no longer captured kept its flag")

    -- An ally's capture: enemies in sight do not matter, the line says we follow its timer.
    printed, scanZone, visibleEnemy = {}, flank.id, 3
    mono = mono + 10
    local ally = Lease:ValidateProgress(flank.id, "Alliance", "Ally Mate", "wallyunseen", wall + mono, 5, 0, 120, 3, "Ally Mate")
    assert(ally and Lease:AdoptRemote(flank, "Alliance", "Ally Mate", ally), "fixture: unseen ally wave")
    flank.status, flank.isHolding = "in_progress", true
    Defense:TickUnseenCapture(flank)
    mono = mono + Defense.UNSEEN_WAIT + 0.1
    assert(Defense:TickUnseenCapture(flank), "unseen: the ally capture out of sight was not told")
    assert(#printed == 1 and printed[1]:find("Ally Mate", 1, true) and printed[1]:find("follow their timer", 1, true),
        "unseen: wrong ally line: " .. tostring(printed[1]))
    -- A relief opens a new wave of the same capture: not told again inside UNSEEN_GAP.
    flank._remoteCaptureLease.waveId, flank._remoteCaptureLease.openedAt = "wallyrelief", mono
    Defense:TickUnseenCapture(flank)
    mono = mono + Defense.UNSEEN_WAIT + 0.1
    assert(not Defense:TickUnseenCapture(flank) and #printed == 1, "unseen: a relief was told again at once")
    assert(Defense:CaptureUnseen(flank), "unseen: the panel lost the relief's flag")
    -- Past the gap, a new capture is told again.
    mono = mono + Defense.UNSEEN_GAP
    flank._remoteCaptureLease.waveId, flank._remoteCaptureLease.openedAt = "wallylater", mono
    Defense:TickUnseenCapture(flank)
    mono = mono + Defense.UNSEEN_WAIT + 0.1
    assert(Defense:TickUnseenCapture(flank) and #printed == 2, "unseen: a later capture was not told")
    -- One capture is told once, however long it runs.
    mono = mono + Defense.UNSEEN_GAP + 1
    assert(not Defense:TickUnseenCapture(flank) and #printed == 2, "unseen: one capture told again after the gap")
    -- (Back on the point after a while away: the wait starts again, and it is still told once.)
    assert(not Defense:CaptureUnseen(flank), "unseen: back on the point, flagged before the wait")
    mono = mono + Defense.UNSEEN_WAIT + 0.1
    assert(not Defense:TickUnseenCapture(flank) and #printed == 2, "unseen: told again after coming back")
    -- Inside an instance: nothing, and the panel flag goes.
    assert(Defense:CaptureUnseen(flank), "fixture: the flag should be up before the instance")
    Overlord.InstanceSuspended = true
    mono = mono + Defense.UNSEEN_CHECK
    assert(not Defense:TickUnseenCapture(flank) and flank._captureUnseen == nil, "unseen: flagged inside an instance")
    Overlord.InstanceSuspended = nil
    -- Our own capture of the point: nothing.
    Defense:TickUnseenCapture(flank)
    mono = mono + Defense.UNSEEN_WAIT + 0.1
    Defense:TickUnseenCapture(flank)
    assert(Defense:CaptureUnseen(flank), "fixture: the flag should be up before our own capture")
    flank.holdAuthorityLocal = true
    mono = mono + Defense.UNSEEN_CHECK
    assert(not Defense:TickUnseenCapture(flank) and flank._captureUnseen == nil, "unseen: our own capture was flagged")
    flank.holdAuthorityLocal = nil
    restore(flank, "Alliance")
    -- Switched on (2.8.4 default), over a point of ours: the line says our presence still counts.
    Defense:SetHoldsCaptures(true)
    Defense:_Reset()
    printed, scanZone, visibleEnemy = {}, back.id, 0
    mono = mono + 10
    enemyWave(back, "Hugo Sky", "wdefend", 3)
    back.isHolding = true
    Defense:TickUnseenCapture(back)
    mono = mono + Defense.UNSEEN_WAIT + 0.1
    assert(Defense:TickUnseenCapture(back), "unseen: the defended point was not told")
    assert(#printed == 1 and printed[1]:find("still counts", 1, true) and not printed[1]:find("No capture can start", 1, true),
        "unseen: wrong line over a defended point: " .. tostring(printed[1]))
    -- The defenders' own line (TickDefender, which reports them) is not said on top of it.
    sent = {}
    Defense:TickDefender(back)
    mono = mono + Defense.FIRST_WAIT + Defense.SPREAD + 0.1
    Defense:TickDefender(back)
    assert(#sent == 1 and #printed == 1, "unseen: the defenders' line came on top of it, or no report left: " .. #sent .. "/" .. #printed)
    restore(back, "Alliance")
    -- Over our own capital our presence counts for nothing from here: the plain line.
    printed, scanZone = {}, home.id
    mono = mono + 10
    enemyWave(home, "Hugo Sky", "wcapital", 3)
    home.isHolding = true
    Defense:TickUnseenCapture(home)
    mono = mono + Defense.UNSEEN_WAIT + 0.1
    assert(Defense:TickUnseenCapture(home), "unseen: the besieged capital was not told")
    assert(#printed == 1 and printed[1]:find("No capture can start", 1, true) and not printed[1]:find("still counts", 1, true),
        "unseen: wrong line over a capital: " .. tostring(printed[1]))
    restore(home, "Alliance")
    Defense:SetHoldsCaptures(false)
    Lease.CapturerInSight, Overlord.ZoneControl.GetCachedScan = savedSight, savedScan
    visibleEnemy = 0
end

print("Zone defense: first capture goes on, one timer per point, relief by a player standing on the point, enemy capture followed by its clock, unseen defenders told (counted only when switched on) OK")
