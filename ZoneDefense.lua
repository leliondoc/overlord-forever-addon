-- ZoneDefense.lua (2.4.0): captures that wait for each other, and defenders a capturer cannot see.
--
-- 1. What becomes of a capture when its chain breaks behind it (ChainFate, 3.0.1). A capture needs
--    its prerequisites to start; once begun it is finished, whatever happens behind it. Before, an
--    enemy stepping on a back point held it, and taking that point cancelled it: with layers, one
--    enemy nobody could reach held up a whole front. Exceptions: a siege of an enemy capital waits
--    while more than SPARE_POINTS points are missing; a siege of our own capital cancels a capture
--    that needs it and began after it, no other. Which one began first is read from the waves' ids
--    (CaptureLease WaveBeganAt: the server's second), the same on both clients.
--
-- 2. Defenders a capturer cannot see. A capture is pushed back by the defenders its capturer sees
--    (enemy nameplates, ZoneControl ScanNearbyPlayers). On Forever the same point exists on
--    several layers: a capturer alone on his layer took a point in two minutes while five
--    defenders stood on it on theirs, nobody able to see or stop him (Ashenvale, 2026-11-10).
--    * Always: a defender standing on a point of his faction that is being captured, with no
--      enemy in sight, is told so in the chat (once per NOTICE_GAP and point). Nothing is sent.
--    * With HOLDS_CAPTURES (on since 2.8.4): the defenders also say how many they are
--      ("ZD zone:wave:capturer:count:layer", an "s" after the layer when the one who says it sees
--      the capturer: an ally can then reach that layer through him, LayerGate.lua. A few of them,
--      once per GAP seconds and wave); it
--      travels like the start of the capture did, back to the other faction, and nobody answers
--      it. The capturer's client counts them as enemies on the point for TTL seconds, never more
--      than his own side (the timer goes back at its plain pace at most), and a capture lost
--      that way is not started again for LOCK seconds, nor an ally's taken over meanwhile
--      (HeldBack). A report is counted from when it was said, not from its arrival. Never on a
--      capital (holdsOn): a siege gives the victory.
--
--    Nothing proves that the author of a "ZD" stands on the point: across factions only
--    Battle.net friends are named by the game, every other name is written by a relay, so anybody
--    could stall the captures of the other faction from anywhere. Off from 2.4.0 to 2.8.3 for that
--    reason; turned on in 2.8.4 by the author's decision (2026-12-02, Kaelith's report: a node
--    taken from another layer must meet its defenders): nobody cheats over front points, the
--    forgers went after keeps and outposts, which this file never touches. Not on capitals, the
--    same day: that is where a forged report would pay most.
--
-- Nothing here is sent or read inside an instance. Local only: no saved data.
Overlord = Overlord or {}
Overlord.ZoneDefense = Overlord.ZoneDefense or {}
local Defense = Overlord.ZoneDefense

Defense.HOLDS_CAPTURES = true
-- TTL: how long a report counts for the capturer. GAP: between two reports of one wave.
-- LOCK: no new capture of ours on a point just held against us by unseen defenders.
-- FIRST_WAIT + SPREAD: before the first report. SPEAKERS: how many of the defenders speak, on
-- average, in one round. NOTICE_GAP: between two chat lines about one point. MUTE_SEC: how long
-- the attack alerts of a capturer held back that way (by two or more) stay quiet after the last report (he tries
-- again every LOCK seconds while he stands there).
Defense.TTL, Defense.GAP, Defense.LOCK, Defense.MAX_COUNT = 45, 30, 120, 40
Defense.FIRST_WAIT, Defense.SPREAD, Defense.SPEAKERS = 1.5, 6, 3
Defense.NOTICE_GAP, Defense.MUTE_SEC = 300, 165
Defense.HANDOVER = 10
Defense.stats = { said = 0, heard = 0, applied = 0, held = 0, frozen = 0, told = 0, unseen = 0, stale = 0, tolled = 0 }

local held = {}      -- capturer: zone id -> { count, at, seen, from (who said it -> when) }
local tolls = {}     -- capturer: zone id -> { wave, spent (seconds stood still for one unseen defender) }
local locks = {}     -- capturer: zone id -> { untilAt, layer, held (by unseen defenders), count (of them) }
local said = {}      -- defender: zone id -> { wave, firstAt, dueAt, heardAt, heardCount, otherAt }
local muted = {}     -- defending faction: zone id -> { key, untilAt }
local noticeAt = {}  -- "<role>|<zone id>" -> GetTime() of the last chat line

local function layerNow()
    return Overlord.Shard and tonumber(Overlord.Shard.currentShardID) or nil
end

-- 2.7.0 (Layers OL): a mark changes when two groups of one layer meet, which is no layer change.
-- The waits below end on a sign of a real one (Shard:NoteHop: a group joined, a phase change).
local function hopEpoch()
    return Overlord.Shard and tonumber(Overlord.Shard.layerEpoch) or 0
end

-- Do unseen defenders hold captures of this point? Front points only, never a capital.
local function holdsOn(zone)
    return Defense.HOLDS_CAPTURES and not zone.isCapital
end

local function zoneOf(zoneId)
    local zones, fronts = Overlord.Zones, Overlord.Fronts
    return (zones and zones.GetZone and zones:GetZone(zoneId))
        or (fronts and fronts.GetZone and (fronts:GetZone(zoneId))) or nil
end

local function noticeDue(role, zone)
    return GetTime() - (noticeAt[role .. "|" .. tostring(zone.id)] or -1e9) >= Defense.NOTICE_GAP
end

local function notice(role, zone, text)
    if not noticeDue(role, zone) then return false end
    noticeAt[role .. "|" .. tostring(zone.id)] = GetTime()
    if Overlord.PrintNotification then Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. text) end
    return true
end

-- Is this lease a capture by the other faction of a point our map gives to ours?
local function enemyWaveOverOurs(zone)
    local remote = zone and zone._remoteCaptureLease
    local mine = Overlord.PlayerFaction
    if not remote or zone.holdAuthorityLocal or zone.status ~= "in_progress" or not mine
        or remote.owner == mine or type(remote.base) ~= "table" or remote.base.owner ~= mine then
        return nil
    end
    return remote
end

-- A wave id as CaptureLease writes them or as an older client did: short, no separator of ours.
local function saneWave(wave)
    return type(wave) == "string" and #wave >= 1 and #wave <= 48 and wave:match("^[%w_]+$") ~= nil
end

-- ---------------------------------------------------------------------------
-- Defenders
-- ---------------------------------------------------------------------------

local function hashFrac(text)
    local net = Overlord.Relay
    return net and net.HashFrac and net.HashFrac(text) or math.random()
end

function Defense:Spread(wave)
    local sync = Overlord.Sync
    local me = sync and sync.GetPlayerFullName and sync:GetPlayerFullName() or ""
    return hashFrac(tostring(me):lower() .. "|" .. tostring(wave)) * self.SPREAD
end

-- Once a second for the point the player stands on (ZoneControl:Update).
function Defense:TickDefender(zone)
    if not zone or Overlord.InstanceSuspended then return false end
    local remote = enemyWaveOverOurs(zone)
    if not remote or not remote.waveId or not remote.originName then
        if zone and said[zone.id] and not zone._remoteCaptureLease then said[zone.id] = nil end
        return false
    end
    local control, sync = Overlord.ZoneControl, Overlord.Sync
    if not control or not sync or control:IsPlayerInNonCaptureStateForSync() then return false end
    local now = GetTime()
    local L = Overlord.L or {}
    if not holdsOn(zone) then
        -- Told, nothing more: a few seconds after the capture began (its capturer may walk into
        -- sight), and only with no enemy at all in sight (one in sight is fought on the spot).
        if not noticeDue("defender", zone) or now - (tonumber(remote.openedAt) or now) < self.FIRST_WAIT + self.SPREAD then
            return false
        end
        -- 2.7.0 (Layers OL): no layer can be read any more. Said as likely, never as known, and
        -- only when both sides carry a mark and his is not proven on our layer: a capturer we
        -- saw, or whose mark became ours, is on our layer.
        local theirs, ours = tonumber(zone.zsRelayCapturerShard), layerNow()
        local shard = Overlord.Shard
        if not theirs or not ours or theirs == ours or not shard or not shard.IsOurLayer
            or (shard.ValidMark and not shard:ValidMark(theirs)) or shard:IsOurLayer(theirs) then return false end
        control:ScanNearbyPlayers(zone)
        local scan = control.GetCachedScan and control:GetCachedScan() or nil
        if scan and (tonumber(scan.visibleEnemy) or 0) > 0 then return false end
        local lease = Overlord.CaptureLease
        if notice("defender", zone, string.format(
            L.DEFENSE_UNSEEN_ATTACKER_INFO or "%s: %s is capturing here and you see no enemy: probably another layer, where you cannot see or stop each other.",
            zone.name or zone.id, lease and lease.DisplayName and lease:DisplayName(remote.originName) or "?")) then
            self.stats.told = self.stats.told + 1
        end
        return false
    end
    if not sync.BroadcastToRelay or not saneWave(remote.waveId) then return false end
    local row = said[zone.id]
    if not row or row.wave ~= remote.waveId then
        local first = now + self.FIRST_WAIT + self:Spread(remote.waveId)
        row = { wave = remote.waveId, firstAt = first, dueAt = first }
        said[zone.id] = row
    end
    if now < row.dueAt then return false end
    local quiet = row.heardAt and now - row.heardAt < self.GAP
    if quiet and row.heardCount ~= 1 then
        row.dueAt = row.heardAt + self.GAP + self:Spread(remote.waveId)
        return false
    end
    local count = math.max(1, math.min(tonumber((control:ScanNearbyPlayers(zone))) or 1, self.MAX_COUNT))
    -- 3.0.1: each counts only himself (no group, or two layers), and another said he is here too:
    -- that makes two, and one is not two for the capturer (UnseenDefenders).
    if count == 1 and row.otherAt and now - row.otherAt <= self.TTL then count = 2 end
    if quiet and count == 1 then
        row.dueAt = row.heardAt + self.GAP + self:Spread(remote.waveId)
        return false
    end
    -- A few of those standing here speak in each round, the same draw for nobody twice: without
    -- the channel most of them do not hear each other in time to keep quiet.
    local round = math.floor((now - row.firstAt) / self.GAP)
    local me = sync.GetPlayerFullName and sync:GetPlayerFullName() or ""
    row.dueAt = row.firstAt + (round + 1) * self.GAP
    if hashFrac(tostring(me):lower() .. "|" .. remote.waveId .. "|" .. round) >= self.SPEAKERS / count then
        return false
    end
    -- (The "s" only from one who has a place to give: LayerGate CanHost.)
    local gate, seesHim = Overlord.LayerGate, false
    if gate then
        local okSee, sees = pcall(function()
            local lease = Overlord.CaptureLease
            if lease and lease.CapturerInSight and lease:CapturerInSight(zone, remote) then
                gate:Meet(sync:CanonicalForeverName(remote.originName))
            end
            return gate:Hosts("z." .. zone.id, remote.originName) and gate:CanHost()
        end)
        seesHim = okSee and sees == true
    end
    local payload = table.concat({ zone.id, remote.waveId, remote.originName, count,
        (layerNow() or 0) .. (seesHim and "s" or "") }, ":")
    -- (2.9.0: on a front redrawn on the same point ids, its mark: an older version's point of that
    -- name stands elsewhere, and its defenders are not on ours.)
    if Overlord.FrontLayoutOf and Overlord:FrontLayoutOf(zone.id) then
        payload = payload .. ":" .. tostring(sync:GetFrontMark(zone.id))
    end
    row.heardAt, row.heardCount = now, nil
    sync:BroadcastToRelay("ZD", payload)
    self.stats.said = self.stats.said + 1
    if count >= 2 then self:Mute(zone, remote) end
    -- A capturer in sight is fought on the spot: nothing to explain.
    local scan = control.GetCachedScan and control:GetCachedScan() or nil
    if not scan or (tonumber(scan.visibleEnemy) or 0) == 0 then
        notice("defender", zone, string.format(
            L.DEFENSE_UNSEEN_ATTACKER or "%s: %s is capturing from where you cannot see them (another layer). Alone, you delay a lone attacker by 1 minute; two or more of you, at least as many as they are, push them back. Defenders reported: %d.",
            zone.name or zone.id, Overlord.CaptureLease and Overlord.CaptureLease:DisplayName(remote.originName) or "?", count))
    end
    return true
end

-- 2.8.4: a point the player stands on while somebody he cannot see captures it (Kaelith,
-- 2026-12-01: "someone on another layer"). His client starts no capture of its own there (one
-- capture per point, ZoneControl CheckPlayerPosition) and the chat said nothing: an ally only
-- saw a timer run, an enemy read "contest the zone" and could not. Now one line per capture:
-- an ally's (he follows its timer) or the other faction's (over a point of ours, where unseen
-- defenders hold, holdsOn: our presence still pushes it back; else nobody can stop it from here). Only
-- when its capturer is out of sight (CaptureLease: a group member or a unit the game shows us,
-- on the disc) and, for the other faction, with no enemy in sight at all (one in sight is fought
-- on the spot), and not when his layer code is proven ours. Out of sight is no proof of another
-- layer (a disc is wider than nameplate range): the line says both. zone._captureUnseen tells the
-- panel (UI RefreshActiveZone). Local only: nothing is sent. The sight check runs every
-- UNSEEN_CHECK seconds, on the point the player stands on only.
Defense.UNSEEN_WAIT, Defense.UNSEEN_CHECK, Defense.UNSEEN_GAP = 5, 2, 300
local unseen = {}    -- zone id -> { wave, since, tickAt, checkedAt, out, told, toldAt }

function Defense:CaptureUnseen(zone)
    return zone ~= nil and zone._captureUnseen ~= nil and GetTime() - zone._captureUnseen < 3
end

function Defense:TickUnseenCapture(zone)
    if not zone or zone._outpost then return false end
    local remote = zone._remoteCaptureLease
    local mine = Overlord.PlayerFaction
    local control = Overlord.ZoneControl
    local row = unseen[zone.id]
    if Overlord.InstanceSuspended or not remote or not remote.waveId or not remote.originName or not mine
        or zone.holdAuthorityLocal or zone.status ~= "in_progress"
        or remote.owner ~= zone.owner or not control then
        zone._captureUnseen = nil
        if row and row.wave then unseen[zone.id] = { toldAt = row.toldAt } end
        return false
    end
    local now = GetTime()
    if not row or row.wave ~= remote.waveId then
        row = { wave = remote.waveId, since = now, toldAt = row and row.toldAt or nil }
        unseen[zone.id] = row
    end
    -- Back on the point after leaving it: the wait starts again (he may be in sight by now).
    if row.tickAt and now - row.tickAt > 10 then
        row.since, row.checkedAt, row.out = now, nil, nil
    end
    row.tickAt = now
    -- Mounted, dead or in stealth: no capture of his could start anyway; the clock waits.
    if control:IsPlayerInNonCaptureStateForSync() then
        zone._captureUnseen = nil
        row.since = now
        return false
    end
    if now - row.since < self.UNSEEN_WAIT or now - (tonumber(remote.openedAt) or now) < self.UNSEEN_WAIT then
        return false
    end
    if row.checkedAt and now - row.checkedAt < self.UNSEEN_CHECK then
        if row.out then zone._captureUnseen = now end
        return false
    end
    row.checkedAt = now
    local lease = Overlord.CaptureLease
    local inSight = lease ~= nil and lease.CapturerInSight ~= nil and lease:CapturerInSight(zone, remote)
    local enemy = remote.owner ~= mine
    if not inSight and enemy then
        control:ScanNearbyPlayers(zone)
        local scan = control.GetCachedScan and control:GetCachedScan() or nil
        inSight = scan ~= nil and scan.zoneId == zone.id and (tonumber(scan.visibleEnemy) or 0) > 0
    end
    if not inSight then
        local shard, theirs = Overlord.Shard, tonumber(zone.zsRelayCapturerShard)
        inSight = theirs ~= nil and shard ~= nil and shard.IsOurLayer ~= nil and shard:IsOurLayer(theirs) == true
    end
    row.out = not inSight
    zone._captureUnseen = row.out and now or nil
    if inSight or row.told then return false end
    row.told = true
    -- (A relief opens a new wave of the same capture, a lease may drop and come back: not told
    -- again within UNSEEN_GAP, the same gap as the other lines of a point.)
    if row.toldAt and now - row.toldAt < self.UNSEEN_GAP then return false end
    -- (The other faction's: the defender's line of TickDefender says the same, one of the two.)
    if enemy and not noticeDue("defender", zone) then return false end
    row.toldAt = now
    local L = Overlord.L or {}
    local name = lease and lease.DisplayName and lease:DisplayName(remote.originName) or "?"
    local text
    if enemy and holdsOn(zone) and enemyWaveOverOurs(zone) then
        noticeAt["defender|" .. tostring(zone.id)] = now
        text = string.format(L.CAPTURE_UNSEEN_DEFEND
            or "%s: %s is capturing this point and you do not see them: out of sight on the point, or on another layer. Your presence still counts: stay on the point and their capture goes back.",
            zone.name or zone.id, name)
    elseif enemy then
        noticeAt["defender|" .. tostring(zone.id)] = now
        text = string.format(L.CAPTURE_UNSEEN_ENEMY
            or "%s: %s is capturing this point and you do not see them: out of sight on the point, or on another layer, where you cannot see or stop each other. No capture can start here while theirs runs.",
            zone.name or zone.id, name)
    else
        text = string.format(L.CAPTURE_UNSEEN_ALLY
            or "%s: %s is already capturing this point, out of your sight: elsewhere on the point, or on another layer. You follow their timer; your own capture cannot start while theirs runs.",
            zone.name or zone.id, name)
    end
    if Overlord.PrintNotification then Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. text) end
    self.stats.unseen = (self.stats.unseen or 0) + 1
    return true
end

-- Tests and the bench: the same as the constant, and the relay carries "ZD" or not with it.
function Defense:SetHoldsCaptures(on)
    self.HOLDS_CAPTURES = on == true
    local net = Overlord.Relay
    if net and net.CarryZoneDefense then net:CarryZoneDefense(self.HOLDS_CAPTURES) end
end

function Defense:Mute(zone, remote)
    muted[zone.id] = { key = remote.originKey, untilAt = GetTime() + self.MUTE_SEC }
end

-- Sync TryPrintEnemyCapturingAlert: an attacker our defenders hold back unseen tries again every
-- LOCK seconds for as long as he stands there; said once, not every time. Ends MUTE_SEC after the
-- last report: defenders who left no longer hold anything.
function Defense:AlertMuted(zone, capturerName)
    local row = zone and muted[zone.id]
    if not row then return false end
    if GetTime() >= row.untilAt then
        muted[zone.id] = nil
        return false
    end
    local sync = Overlord.Sync
    local key = sync and sync.GetCaptureContributorDedupKey and sync:GetCaptureContributorDedupKey(capturerName) or nil
    return key ~= nil and key == row.key
end

-- ---------------------------------------------------------------------------
-- A report heard ("ZD"): zone:wave:capturer:count:layer, then the front's mark on a redrawn front
-- ---------------------------------------------------------------------------

-- channel: "BETA" for a copy the relay delivers, dated by its packet (Sync:WordSaidAt): a copy
-- that waited in a busy queue is counted from when it was said, and not at all once older than
-- TTL (the defenders it names may be gone).
function Defense:OnReport(payload, sender, channel)
    if not self.HOLDS_CAPTURES or Overlord.InstanceSuspended or type(payload) ~= "string" then return false end
    local zoneId, wave, capturer, rawCount, layer, mark = strsplit(":", payload)
    local count = tonumber(rawCount)
    if not zoneId or not saneWave(wave) or not capturer or capturer == "" or #capturer > 60
        or not count or count < 1 or count ~= math.floor(count) then return false end
    count = math.min(count, self.MAX_COUNT)
    local zone = zoneOf(zoneId)
    if not zone or not holdsOn(zone) then return false end
    local sync, mine, now = Overlord.Sync, Overlord.PlayerFaction, GetTime()
    if sync and sync.IsPointClosedToday and sync:IsPointClosedToday(zoneId) then return false end
    if Overlord.FrontLayoutOf and Overlord:FrontLayoutOf(zoneId) and mark ~= sync:GetFrontMark(zoneId) then return false end
    local saidAt = math.min(now, sync and sync.WordSaidAt and tonumber(sync:WordSaidAt(channel)) or now)
    if now - saidAt > self.TTL then
        self.stats.stale = (self.stats.stale or 0) + 1
        return false
    end
    self.stats.heard = self.stats.heard + 1
    -- Our own capture of a point the other faction held when it began. Whatever wave the report
    -- names: several of us may have begun one, and theirs is the one the defenders heard of.
    if zone.holdAuthorityLocal and zone.isHolding and zone.status == "in_progress" and zone.owner == mine
        and zone.previousOwner ~= nil and zone.previousOwner ~= mine
        and sync and sync.IsSenderLocalPlayer and not sync:IsSenderLocalPlayer(sender) then
        -- The defenders of one round (several may speak) count once, by their highest number;
        -- a later round says how many are left.
        -- (A copy of an older round that arrives after a newer one says nothing new.)
        local row = held[zone.id]
        if row and saidAt < row.at - self.GAP / 2 then return true end
        if row and math.abs(saidAt - row.at) < self.GAP / 2 then count = math.max(count, row.count) end
        -- (3.0.1: several who each count only themselves are several.)
        local from, speakers = row and row.from or {}, 0
        from[sync.GetCaptureContributorDedupKey and sync:GetCaptureContributorDedupKey(sender) or tostring(sender)] = saidAt
        for name, at in pairs(from) do
            if now - at > self.TTL then from[name] = nil else speakers = speakers + 1 end
        end
        if count == 1 and speakers > 1 then count = 2 end
        held[zone.id] = { count = count, at = math.max(saidAt, row and row.at or saidAt), seen = row and row.seen or nil, from = from }
        self.stats.applied = self.stats.applied + 1
        return true
    end
    -- A capture we follow over a point of ours: somebody of our side holds it.
    local remote = enemyWaveOverOurs(zone)
    if remote and remote.waveId == wave then
        -- (One defender only delays him: the alert of his next capture stays due.)
        if count >= 2 then self:Mute(zone, remote) end
        local row = said[zone.id]
        if row and row.wave == wave and saidAt >= (row.heardAt or 0) then
            row.heardAt, row.heardCount = saidAt, count
            if not (sync and sync.IsSenderLocalPlayer and sync:IsSenderLocalPlayer(sender)) then
                row.otherAt = saidAt
                -- (Said at our next second, not at our next round: see TickDefender.)
                if count == 1 then row.dueAt = math.min(row.dueAt, now + 1 + self:Spread(wave) / 2) end
            end
        end
        local gate = Overlord.LayerGate
        if gate and type(layer) == "string" and layer:sub(-1) == "s" then
            pcall(gate.HearWitness, gate, "z." .. zoneId, remote.originName, sender, saidAt)
        end
        return true
    end
    return false
end

-- ---------------------------------------------------------------------------
-- The capturer
-- ---------------------------------------------------------------------------

-- ZoneControl:UpdateHoldTimer, each second on the point: defenders reported on it, counted as
-- enemies. Never more than our own side: unseen, they push the timer back at its plain pace at
-- most (a number nobody can check must not empty a siege in seconds).
-- 3.0.1: ONE defender nobody here sees, against a capturer who counts only himself, no longer
-- denies the point for ever (Big Sapper, 2027-01-02: forty players spread over a front, each
-- alone on his point, all stopped by one enemy on another layer): the timer stands still,
-- TOLL_SEC seconds at most per capture, then goes on. Two defenders still push him back.
-- Returns the enemies to count, and true while the timer stands still.
Defense.TOLL_SEC = 60
function Defense:UnseenDefenders(zone, seen, friends, seconds)
    local row = zone and held[zone.id]
    if not row or not self.HOLDS_CAPTURES then return 0, false end
    if GetTime() - row.at > self.TTL then
        held[zone.id] = nil
        return 0, false
    end
    seen, friends = tonumber(seen) or 0, math.max(1, tonumber(friends) or 1)
    row.seen = seen
    if row.count <= seen then return row.count, false end
    local L, name = Overlord.L or {}, zone.name or zone.id
    if row.count == 1 and friends == 1 then
        local toll = tolls[zone.id]
        if not toll or toll.wave ~= zone._localCaptureWaveId then
            toll = { wave = zone._localCaptureWaveId, spent = 0 }
            tolls[zone.id] = toll
        end
        if toll.spent >= self.TOLL_SEC then return 0, false end
        if toll.spent == 0 then self.stats.tolled = self.stats.tolled + 1 end
        toll.spent = toll.spent + (tonumber(seconds) or 1)
        notice("toll", zone, string.format(L.DEFENSE_UNSEEN_DELAY
            or "%s: a defender you cannot see stands on this point (another layer). Alone, they delay your capture by 1 minute at most; a second member of your group on the point ends the wait.", name))
        zone._unseenDelayAt = GetTime()
        return 0, true
    end
    if row.count >= friends then
        notice("capturer", zone, string.format(L.DEFENSE_UNSEEN_DEFENDERS
            or "%s: %d defenders you cannot see hold this point (another layer). Your capture goes back: be more than they are on the point, in one group.", name, row.count))
    end
    return math.min(row.count, math.max(seen, friends)), false
end

-- Our capture just fell back to nothing (ZoneControl): held by defenders we could not see? Not
-- when we saw as many enemies as were reported: that fight was fought on the spot.
function Defense:NoteWaveFailed(zone)
    local row = zone and held[zone.id]
    if not row or not self.HOLDS_CAPTURES or GetTime() - row.at > self.TTL then return false end
    held[zone.id] = nil
    if row.count <= (tonumber(row.seen) or 0) then return false end
    locks[zone.id] = { untilAt = GetTime() + self.LOCK, layer = hopEpoch(), held = true, count = row.count }
    self.stats.held = self.stats.held + 1
    return true
end

-- (UI, ZoneIndicator: our timer stands still for one defender we cannot see.)
function Defense:IsDelayed(zone)
    return zone ~= nil and zone._unseenDelayAt ~= nil and GetTime() - zone._unseenDelayAt < 2
end

-- 3.0.1: that wait is over as soon as more of us stand on the point than they were.
function Defense:EndLockWhenStronger(zone, friends)
    local row = zone and locks[zone.id]
    if not row or not row.held or (tonumber(friends) or 1) <= (row.count or self.MAX_COUNT) then return false end
    locks[zone.id] = nil
    return true
end

-- Our capture was pushed back to nothing with allies standing on the point (ZoneControl): one of
-- them takes it over on our release; ours is not started again for HANDOVER seconds, long enough
-- to hear his and follow it. A wait already running (unseen defenders) is kept.
function Defense:NoteHandOver(zone)
    if not zone or self:IsLocked(zone) then return false end
    locks[zone.id] = { untilAt = GetTime() + self.HANDOVER, layer = hopEpoch() }
    return true
end

-- ZoneControl:CheckPlayerPosition: not started again at once. Another layer is another fight.
function Defense:IsLocked(zone)
    local row = zone and locks[zone.id]
    if not row then return false end
    if GetTime() >= row.untilAt or hopEpoch() ~= row.layer then
        locks[zone.id] = nil
        return false
    end
    return true
end

-- Held back by unseen defenders (NoteWaveFailed), not a handover's short wait: nor do we take
-- over the capture of an ally on that point (his release, a relief, a silent capturer) while the
-- wait runs. Without it two allies took the capture from each other every few seconds, a new
-- wave each time, where one alone tries once per LOCK.
function Defense:HeldBack(zone)
    return self:IsLocked(zone) and locks[zone.id].held == true
end

-- ---------------------------------------------------------------------------
-- Two captures that forbid each other
-- ---------------------------------------------------------------------------

-- When a wave began, on the server's clock: its id says it (the same second on every client,
-- kept through a /reload). An id of an older shape: what this client saw of it.
local function waveBegan(waveId, fallback)
    local lease = Overlord.CaptureLease
    local began = lease and lease.WaveBeganAt and lease:WaveBeganAt(waveId) or nil
    return began or (fallback and math.floor(fallback)) or nil
end

local function ownWaveStart(zone)
    local opened = tonumber(zone._localCaptureOpenedAt)
    local seen = opened and ((Overlord.ServerNow and Overlord.ServerNow() or time()) - (GetTime() - opened)) or nil
    return waveBegan(zone._localCaptureWaveId, seen)
end

-- Is `ours` (a capture begun at ownStart) the first of the two? The same answer on both clients:
-- the earlier second, then the point's name.
local function oursIsFirst(ours, ownStart, theirs, theirStart)
    if ownStart ~= theirStart then return ownStart < theirStart end
    return tostring(ours.id) < tostring(theirs.id)
end

-- The points a capture of `zone` by `faction` needs (its prerequisites; every point for the other
-- faction's capital) and whether it is that siege. nil when the map does not say.
local function chainPoints(zone, faction)
    local zones = Overlord.Zones
    local prereqs = zones and zones.GetPrereqZoneIdsForAttacker and zones:GetPrereqZoneIdsForAttacker(zone.id, faction)
    if not prereqs then return nil end
    local points, known = {}, {}
    for _, id in ipairs(prereqs) do
        local point = zones:GetZone(id)
        if point and not known[point] then points[#points + 1] = point; known[point] = true end
    end
    local capital = Overlord.Fronts and Overlord.Fronts.GetEnemyCapitalId and Overlord.Fronts:GetEnemyCapitalId(faction)
    if zone.id ~= capital then return points, false end
    for _, point in ipairs(Overlord.ZoneDatabase or {}) do
        if point ~= zone and not known[point] then points[#points + 1] = point; known[point] = true end
    end
    return points, true
end

-- 3.0.1 (Big Sapper, 2027-01-02: a guild of forty held up by one enemy on a layer nobody could
-- reach). A capture needs its chain to START. Once begun it is finished:
--   * a point behind it that is only under attack changes nothing;
--   * a point TAKEN behind it after it began does not stop an ordinary capture, nor a siege while
--     SPARE_POINTS at most are missing. With more of them missing the siege waits, its time kept,
--     RETAKE_WAIT seconds from the last one taken (RETAKE_GRACE more while all are being retaken);
--   * our own capital under siege: a capture that began before the siege goes on, one that began
--     after it is cancelled (the news of the siege came late);
--   * a point that was not ours when it began: our map was wrong, the capture is cancelled.
-- START_SLACK: news that were still on their way when it began. A relief (CaptureLease: a capture
-- carried on by another player) is dated from him: the length of the capture is added.
Defense.SPARE_POINTS, Defense.START_SLACK = 1, 30
Defense.RETAKE_WAIT, Defense.RETAKE_GRACE = 300, 150

-- Taken by the other faction after `start` (it was ours then), or being retaken by us since (then
-- true second). Its date is the server's, the same on every client.
local function takenBehind(point, mine, start)
    local taken = tonumber(point.capturedTime)
    if not taken or taken <= start then return nil end
    if point.status == "in_progress" then
        -- (Or one of theirs was taking it on foot when it fell by the kills: FrontPush.lua.)
        if point.previousOwner and point.previousOwner ~= mine then return taken, point.owner == mine end
        return nil
    end
    if point.owner and point.owner ~= mine then return taken, false end
    return nil
end

local function slackOf(waveId, required)
    local lease = Overlord.CaptureLease
    local relief = lease and lease.IsReliefWave and lease:IsReliefWave(waveId)
    return Defense.START_SLACK + (relief and (tonumber(required) or 120) or 0)
end

-- What becomes of a capture of `mine` (begun at `start`) whose chain our map shows broken:
-- "go", "hold" or "cancel", the point to name, and when it was taken (nil: under attack).
-- (carriedSince: when the capture we took over began, CaptureLease.)
local function chainFate(zone, start, mine, waveId, required, carriedSince)
    local points, siege = chainPoints(zone, mine)
    if not points or not start then return "cancel" end
    local since = math.min(start, tonumber(carriedSince) or start) - slackOf(waveId, required)
    local attacked, lastTaken, retaking, missing = nil, nil, true, 0
    local takenPoint, retakenPoint
    for _, point in ipairs(points) do
        if not (point.owner == mine and point.status ~= "in_progress") then
            local remote = enemyWaveOverOurs(point)
            if remote then
                -- (No point named then: the capital is still ours, "not yours" would be false.)
                local began = point.isCapital and waveBegan(remote.waveId, tonumber(remote.startedTs))
                if point.isCapital and not (began and oursIsFirst(zone, start, point, began)) then return "cancel" end
                attacked = attacked or point
            else
                local taken, being = takenBehind(point, mine, since)
                if not taken then return "cancel", point end
                missing = missing + 1
                lastTaken = math.max(lastTaken or taken, taken)
                retaking = retaking and being
                if being then retakenPoint = retakenPoint or point else takenPoint = takenPoint or point end
            end
        end
    end
    -- (Nothing breaks it here: what does is no longer ours to read, the login's wait for one.)
    if not (attacked or lastTaken) then return "cancel" end
    if siege and missing > Defense.SPARE_POINTS then
        local now = Overlord.ServerNow and Overlord.ServerNow() or time()
        if now - lastTaken > Defense.RETAKE_WAIT + (retaking and Defense.RETAKE_GRACE or 0) then
            return "cancel", takenPoint or retakenPoint
        end
        return "hold", takenPoint or retakenPoint, lastTaken
    end
    return "go", takenPoint or retakenPoint or attacked, lastTaken
end

-- Zones:_DoUpdateAvailableZones and ZoneControl, for a capture of ours whose chain is broken.
function Defense:ChainFate(zone)
    local mine = Overlord.PlayerFaction
    if not zone or not mine or not zone.holdAuthorityLocal or zone.owner ~= mine
        or zone.status ~= "in_progress" then return "cancel" end
    local carried = zone._chainSince
    return chainFate(zone, ownWaveStart(zone), mine, zone._localCaptureWaveId, zone.holdTimeRequired,
        carried and carried.wave == zone._localCaptureWaveId and carried.at or nil)
end

-- SyncAux RequestPrereqMismatchCatchup: a capture by `owner` (the other faction) whose chain our
-- map shows broken only by captures of our own faction, under way or done since it began, is one
-- that goes on, or waits, on its client (the rule above): our map misses nothing, nothing is asked.
function Defense:ChainBrokenOnlyByOurWaves(zone, owner)
    local mine = Overlord.PlayerFaction
    if not zone or not mine or not owner or owner == mine then return false end
    local points = chainPoints(zone, owner)
    if not points then return false end
    local remote = zone._remoteCaptureLease
    local began = remote and remote.owner == owner and waveBegan(remote.waveId, tonumber(remote.startedTs)) or nil
    if began then
        began = began - slackOf(remote.waveId,
            math.max(tonumber(remote.effectiveRequired) or 0, tonumber(zone.holdTimeRequired) or 0))
    end
    local ours = false
    for _, point in ipairs(points) do
        if not (point.owner == owner and point.status ~= "in_progress") then
            if not (point.status == "in_progress" and point.owner == mine)
                and not (began and takenBehind(point, owner, began)) then return false end
            ours = true
        end
    end
    return ours
end

-- Zones:GetObserverHoldTimeElapsed (the timer shown, called at every refresh): a capture of our
-- faction we only follow, on hold on its capturer's client by the same rule. Between two words its
-- timer was run on by the clock and jumped back at the next one (Kaelith, 2026-12-01: "timers
-- resetting with no explanation"); on hold it shows the time last told. Looked at once a second.
local followedHold = setmetatable({}, { __mode = "k" })
function Defense:FollowedOnHold(zone)
    local mine = Overlord.PlayerFaction
    local remote = zone and not Overlord.InstanceSuspended and zone._remoteCaptureLease
    if not remote or zone.holdAuthorityLocal or zone.status ~= "in_progress" or zone.owner ~= mine
        or remote.owner ~= mine then return false end
    local now = GetTime()
    local row = followedHold[zone]
    if row and row.wave == remote.waveId and now - row.at < 1 then return row.held end
    local fate, blocker, taken = chainFate(zone, waveBegan(remote.waveId, tonumber(remote.startedTs)), mine, remote.waveId,
        math.max(tonumber(remote.effectiveRequired) or 0, tonumber(zone.holdTimeRequired) or 0))
    local held = fate == "hold"
    if row then
        row.wave, row.at, row.held, row.blocker, row.taken = remote.waveId, now, held, blocker, taken
    else
        followedHold[zone] = { wave = remote.waveId, at = now, held = held, blocker = blocker, taken = taken }
    end
    return held
end

-- ZoneControl, a capture of our group we only follow: is it on hold on its capturer's client? The
-- capturer is told; the others saw their timer stop with no word (Kaelith, 2026-12-01). Same rule
-- read on our own map (FollowedOnHold's answer of this second), said once per NOTICE_GAP.
function Defense:NoteFollowedHold(zone)
    if not self:FollowedOnHold(zone) then return false end
    local row = followedHold[zone]
    return self:SayHold(zone, row and row.blocker, row and row.taken)
end

-- The chat line of a siege on hold (its capturer, or a member who follows it): what to retake, and
-- how long it waits. Once per NOTICE_GAP.
function Defense:SayHold(zone, blocker, taken)
    local L = Overlord.L or {}
    local name = blocker and (blocker.name or blocker.id) or "?"
    if not noticeDue("retake", zone) then return false end
    -- (What is left of the wait, counted from the point taken: the news may come late, a member
    -- may step on the point late. Without the grace, which only a retake begun in time gets.)
    local now = Overlord.ServerNow and Overlord.ServerNow() or time()
    local left = self.RETAKE_WAIT - math.max(0, now - (tonumber(taken) or now))
    return notice("retake", zone, string.format(
        L.CAPTURE_ON_HOLD_RETAKE or "%s: siege on hold, several points were taken behind it. Retake them, %s first, within %d min: with one missing at most, it resumes where it stood.",
        zone.name or zone.id, name, math.max(1, math.ceil(left / 60))))
end

-- Our capture goes on over a point taken behind it: said to its capturer, once per NOTICE_GAP.
function Defense:SayTakenBehind(zone, point)
    if not zone or not point then return false end
    local L = Overlord.L or {}
    return notice("behind", zone, string.format(
        L.CAPTURE_TAKEN_BEHIND or "%s: %s was taken behind you. Your capture goes on: send a few players to retake it.",
        zone.name or zone.id, point.name or point.id))
end

-- Zones: our siege now waits (true) or not (false). Said once per wave.
function Defense:SetFrozen(zone, frozen, blocker, taken)
    if not zone then return end
    if not frozen then
        zone._chainFrozen = nil
        return
    end
    -- (Kept per wave: a mark left by an earlier capture of the point is not this one's.)
    local wave = zone._localCaptureWaveId or true
    if zone._chainFrozen == wave then return end
    zone._chainFrozen = wave
    self.stats.frozen = self.stats.frozen + 1
    self:SayHold(zone, blocker, taken)
end

-- ZoneControl:UpdateHoldTimer: does our capture still wait? Looked at again every second, so a
-- map change that nobody announced cannot leave it on hold. The second it stops waiting it still
-- waits: the map is looked at first (a chain really lost cancels it there).
function Defense:IsFrozen(zone)
    if not zone or not zone._chainFrozen then return false end
    if zone._chainFrozen ~= (zone._localCaptureWaveId or true) then
        zone._chainFrozen = nil
        return false
    end
    if self:ChainFate(zone) == "hold" then return true end
    zone._chainFrozen = nil
    if Overlord.Zones and Overlord.Zones.UpdateAvailableZones then Overlord.Zones:UpdateAvailableZones() end
    return true
end

-- /ov network and tests.
-- One line of the network report (Commands.lua): what the capture rules of 2.4.0 did since
-- login. After an evening on a busy front it says whether each of them was met in play.
function Defense:GetDiagnostics()
    local s = self.stats
    local lease = Overlord.CaptureLease
    local l = lease and lease.stats or {}
    return string.format("Captures since login: %d sieges put on hold until a point is retaken, "
        .. "%d of ours given to the first capture of the point (one timer), %d carried on by us after the capturer left, "
        .. "%d of ours carried on by a group mate%s; told %d times of an attacker we cannot see (another layer); "
        .. "unseen defenders %s: %d reports said, %d heard, %d counted, %d captures held back, %d delayed by one defender.",
        s.frozen, tonumber(l.yielded) or 0, tonumber(l.relieved) or 0, tonumber(l.handedOn) or 0,
        (lease and lease.RELIEF_ON == false) and " (carrying on switched off)" or "",
        s.told, self.HOLDS_CAPTURES and "counted" or "not counted (switch off)",
        s.said, s.heard, s.applied, s.held, s.tolled)
end

function Defense:_Reset()
    held, locks, said, muted, noticeAt, unseen, tolls = {}, {}, {}, {}, {}, {}, {}
    for key in pairs(self.stats) do self.stats[key] = 0 end
    for zone in pairs(followedHold) do followedHold[zone] = nil end
end

function Defense._Peek()
    return held, locks, said, muted
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["ZoneDefense.lua"] = function() return { Defense = Defense, held = held, tolls = tolls, locks = locks, said = said, muted = muted, noticeAt = noticeAt, unseen = unseen } end
