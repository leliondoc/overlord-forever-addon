-- SyncAux.lua - Mines (MS/MN), whispers communaute, appel de faction (FC),
-- rattrapage passif SR, filtre whisper hors-ligne et anti-spoof ZS.
-- Fichier separe de Sync.lua pour respecter la limite WoW de 200 locals par chunk.
Overlord = Overlord or {}
Overlord.Sync = Overlord.Sync or {}
Overlord.SyncTuning = Overlord.SyncTuning or {}
local TUNING = Overlord.SyncTuning

-- Reglages de Sync.lua centralises ici pour garder son chunk nettement sous la limite
-- WoW de 200 locales. SyncAux est charge avant tout evenement ADDON_LOADED.
TUNING.MAX_SYNC_KILLS = 9999
TUNING.MAX_SYNC_HOLD_TIME = 600
TUNING.OBSERVER_CAPTURE_CONFIRMATION_COOLDOWN = 8
TUNING.STALE_FRIENDLY_CAPTURE_HEAL_MAX_AGE = 7200
TUNING.STALE_CAPITAL_FRIENDLY_CAPTURE_HEAL_MAX_AGE = 300
TUNING.LOGIN_FRIENDLY_CAPTURE_HEAL_MAX_AGE = 8 * 3600
TUNING.SYNC_GATE_REMOTE_PROGRESS_SECONDS = 45
TUNING.BNET_KILL_INTERVAL = 10
TUNING.KILL_BROADCAST_INTERVAL = 2
TUNING.KILL_BROADCAST_INTERVAL_LARGE = 3
TUNING.BNET_ZS_INTERVAL = 15
TUNING.LB_CLASS_REFRESH_FROM_NP_INTERVAL = 2
TUNING.PERIODIC_SYNC_INTERVAL = 30

local L = Overlord.L


local lastStaleObserverPoll = 0
local STALE_OBSERVER_POLL_INTERVAL = 22
local STALE_OBSERVER_POLL_INTERVAL_LARGE = 32
local STALE_CAPITAL_OBSERVER_POLL_INTERVAL = 55
local lastObserverFinalStatePoll = 0
local OBSERVER_FINAL_STATE_POLL_INTERVAL = 8

local CONSULT_FRONT_SR_COOLDOWN = 60
local lastConsultFrontSR = {}

local ACTIVE_ZA_COOLDOWN = 75
local ACTIVE_ZA_CAPTURE_COOLDOWN = 24
local PASSIVE_ZA_COOLDOWN = 90
local PASSIVE_STATE_BUNDLE_COOLDOWN = 120
local CONTROLLED_ZA_JITTER_MIN = 1.5
local CONTROLLED_ZA_JITTER_MAX = 6.0
local activeZaLastSentAt = 0
local passiveZaLastSentAt = 0
local controlledZaPending = false
local controlledZaToken = 0
local passiveStateBundleLastSentAt = 0


-- Appel aux armes (1.2.1) : un appel toutes les 4 h pour toute la faction, depuis un front.
local FC_COOLDOWN_FACTION = 4 * 3600
local FC_COOLDOWN_RECV = 600
local FC_COOLDOWN_EPOCH_MIN = 1000000000


-- Heure serveur : le delai partage est compare entre clients dont l'horloge PC differe.
local function FactionCallCooldownNow()
    if GetServerTime then return math.floor(tonumber(GetServerTime()) or time()) end
    return time()
end

local function NormalizeFactionCallTimestamp(raw)
    local t = tonumber(raw) or 0
    if t <= 0 then return 0 end
    if t < FC_COOLDOWN_EPOCH_MIN then return 0 end
    return t
end

-- Surcharge les versions de base de Sync.lua pour garder la logique passif/communaute
-- hors du chunk principal, deja proche de la limite WoW des 200 locals.
function Overlord.Sync:SendTargetedObserverMapRequest(zone, payload)
    local remote = zone and zone._remoteCaptureLease
    local origin = remote and remote.originName or (zone and zone.lastZSSender)
    local beta = Overlord.Relay
    if not origin or not payload or payload == "" or not beta or not beta.IsPeer
        or not beta:IsPeer(origin) or not self.SendWhisper
        or not self.IsValidWhisperTarget or not self:IsValidWhisperTarget(origin)
        or (self.ForeverIdentitiesMatch and self:ForeverIdentitiesMatch(
            origin, self:GetPlayerFullName())) then return false end
    return self:SendWhisper("SR", payload, origin) == true
end

function Overlord.Sync:PollIfStaleObserverInProgress(secondsSinceZs, zone)
    local isLarge = self.IsLargeEvent and self:IsLargeEvent()
    local pollInterval
    if zone and zone.isCapital then
        pollInterval = STALE_CAPITAL_OBSERVER_POLL_INTERVAL
    elseif isLarge then
        pollInterval = STALE_OBSERVER_POLL_INTERVAL_LARGE
    else
        pollInterval = STALE_OBSERVER_POLL_INTERVAL
    end
    -- Gros event : le relais n'envoie un tick que toutes les 60 s et le bail tolere
    -- 75 s de silence. Sonder des 32 s faisait demander l'etat a chaque observateur
    -- relais, a chaque cycle (300 observateurs d'un siege = ~5 SR/s sur le capteur).
    if isLarge and zone and zone._remoteCaptureLease then
        pollInterval = math.max(pollInterval, 75)
    end
    if Overlord.InstanceSuspended or not secondsSinceZs or secondsSinceZs < pollInterval then return end
    -- 2.4.0: a wave of the other faction now stays until its clock ends (CaptureLease
    -- FollowedByClock) instead of 150 s of silence: nothing more is asked about it than before.
    -- (Counted from its start: a siege told again is renewed each time, and would be asked about
    -- for its whole length.)
    local followed = zone and zone._remoteCaptureLease
    if followed and GetTime() - (tonumber(followed.openedAt) or GetTime()) >= 150 and Overlord.CaptureLease
        and Overlord.CaptureLease.FollowedByClock and Overlord.CaptureLease:FollowedByClock(zone) then return end
    local now = GetTime()
    if now - lastStaleObserverPoll < pollInterval then return end
    if Overlord.GuildLane and not Overlord.GuildLane:AsksAboutWave(zone) then return end
    lastStaleObserverPoll = now
    local payload = self.GetSRPayload and self:GetSRPayload("T")
    if payload then self:SendTargetedObserverMapRequest(zone, payload) end
    self:SendSyncRequest({
        criticalChannel = true,
    })
end


-- Timer observateur a 100% : on demande une vraie reponse reseau.
-- Aucun etat local n'est promu ici, la correction vient uniquement de C, ZS captured ou ZA.
function Overlord.Sync:RequestObserverCaptureConfirmationIfComplete(zone)
    if not zone or zone.status ~= "in_progress" then
        if zone then zone._observerFinalStatePollCount = nil end
        return
    end
    if zone.isHolding then return end
    if not Overlord.Zones or not Overlord.Zones.GetObserverHoldTimeElapsed then return end
    -- 2.1.1: a clock at 100 % proves nothing, and those of a whole guild get there together, a
    -- second before the final. A wave that outlives it is asked about by the stale poll.
    if Overlord.GuildLane and Overlord.GuildLane:WaveClock(zone) then return end

    local req = tonumber(zone.holdTimeRequired) or 120
    local stored = tonumber(zone.holdTimeElapsed) or 0
    local elapsed = Overlord.Zones:GetObserverHoldTimeElapsed(zone)
    local remote = zone._remoteCaptureLease
    local nearExpectedFinish = remote and remote.lastHold
        and remote.lastHold >= req - 5
        and GetTime() - (remote.lastSeen or GetTime())
            >= math.max(0, req - remote.lastHold)
    if math.max(elapsed or 0, stored) < req and not nearExpectedFinish then
        zone._observerFinalStatePollCount = nil
        return
    end
    if Overlord.InstanceSuspended then return end

    local now = GetTime()
    if now - (zone._observerFinalStatePollAt or 0) < OBSERVER_FINAL_STATE_POLL_INTERVAL then return end
    if now - lastObserverFinalStatePoll < OBSERVER_FINAL_STATE_POLL_INTERVAL then return end

    -- Quatre demandes au plus par fin attendue : au-dela, la finale arrive par le
    -- relais ou le rattrapage de carte (bail tenu 150 s), sans relance en boucle.
    if (zone._observerFinalStatePollCount or 0) >= 4 then return end
    zone._observerFinalStatePollAt = now
    lastObserverFinalStatePoll = now
    zone._observerFinalStatePollCount = (zone._observerFinalStatePollCount or 0) + 1

    local payload = self.GetSRPayload and self:GetSRPayload("T")
    if not payload or payload == "" then return end

    -- At 100% (or a near-final stale heartbeat), ask the known origin first.
    -- The read-only request never grants capture authority.
    self:SendTargetedObserverMapRequest(zone, payload)
    -- 2.0.3: the relay copy first, like SendSyncRequest. The raw group and channel
    -- copies that follow are then recognised as carried (RelayAlreadyCarries) and not
    -- sent again: one ask was two or three copies, and every group mate answered the
    -- raw RAID/PARTY one with a whole map. Without the relay they still go out.
    if Overlord.InActiveFront then
        self:BroadcastToRelay("SR", payload)
    end
    self:Send("SR", payload)
    if IsInRaid() or IsInGroup() then
        self:SendToChannel("SR", payload, true)
    end
end

-- Rattrapage incoherence prerequis : une capture/siege ennemi observe (in_progress distant)
-- implique que l'assaillant tient sa chaine de prerequis (toutes les zones pour une capitale).
-- Si notre carte locale dit le contraire (ex. capitale assiegee par la Horde alors qu'un
-- prerequis est affiche allie), nous avons rate un C / ZS captured cross-faction : l'etat
-- "captured" stale n'est jamais re-verifie par les polls (ils ne surveillent que in_progress).
-- Observateur : on ne corrige RIEN localement (regle dure), on force un SR canal + communaute,
-- seule passerelle cross-faction ; la verite revient via ZS/ZA avec un ts plus recent.
local PREREQ_MISMATCH_SR_COOLDOWN = 20
local PREREQ_MISMATCH_MAX_ZS_AGE = 120
-- 2.0.3: a few rounds per siege wave, not one every 20 s for the whole siege. A capturer
-- whose chain can never match ours (a client with another layout of the front) kept
-- every enemy observer asking, and himself answering, for 8 minutes (24 rounds). The
-- rounds of a wave go out at these seconds after its first one: spread, so that a slow
-- relay does not swallow them all. The wave is the remote capture lease (a new one per
-- wave); without one, the capturing faction on the zone, forgotten after a quiet minute
-- and a half or when the zone changes state (Zones:ClearCaptureFinalUnattestedState).
local PREREQ_MISMATCH_ROUND_AT = { 0, 20, 60 }
local PREREQ_MISMATCH_WAVE_FORGET = 90
local lastPrereqMismatchSR = 0

function Overlord.Sync:RequestPrereqMismatchCatchup(zone)
    if not zone or zone.status ~= "in_progress" or zone.isHolding then return end
    local owner = zone.owner
    local pf = Overlord.PlayerFaction
    -- Seulement une capture ENNEMIE observee : pour les captures alliees, le canal
    -- same-faction (critical) garantit deja la coherence des prerequis.
    if not owner or not pf or owner == pf then return end
    if Overlord.InstanceSuspended then return end
    -- Login or instance-exit quarantine: our own prerequisites are not confirmed yet, a
    -- mismatch would be an artefact (and the login requests are asking already).
    if Overlord.WaitingForSync or (Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending()) then return end
    local now = GetTime()
    if now - lastPrereqMismatchSR < PREREQ_MISMATCH_SR_COOLDOWN then return end
    local remoteLease = zone._remoteCaptureLease
    local wave = remoteLease
    if not wave then
        if zone._prereqMismatchOwner ~= owner
            or now - (zone._prereqMismatchLastAt or 0) > PREREQ_MISMATCH_WAVE_FORGET then
            zone._prereqMismatchOwner, zone._prereqMismatchRounds = owner, 0
            zone._prereqMismatchFirstAt, zone._prereqMismatchWhispered = nil, nil
        end
        zone._prereqMismatchLastAt = now
        wave = zone
    end
    local rounds = wave._prereqMismatchRounds or 0
    local due = PREREQ_MISMATCH_ROUND_AT[rounds + 1]
    if not due or (rounds > 0 and now - (wave._prereqMismatchFirstAt or now) < due) then return end
    -- Capture activement entretenue par le reseau : un in_progress orphelin/stale est
    -- deja couvert par PollIfStaleObserverInProgress (pas de double source de SR).
    local age = (Overlord.ServerNow and Overlord.ServerNow() or time()) - (tonumber(zone.updatedAt) or 0)
    if age > PREREQ_MISMATCH_MAX_ZS_AGE then return end
    local Z = Overlord.Zones
    if not Z or not Z.FactionMeetsPrereqsForZoneCapture then return end
    -- (No shared check slot before this test any more: a healthy siege polled first
    -- kept a mismatched zone from ever reaching it. The 20 s cooldown bounds the asks.)
    if Z:FactionMeetsPrereqsForZoneCapture(zone.id, owner) then return end
    -- 2.4.0: a chain broken only by captures of our own faction in progress is a capture that
    -- waits for them on its client (ZoneDefense): our map misses nothing.
    if Overlord.ZoneDefense and Overlord.ZoneDefense.ChainBrokenOnlyByOurWaves
        and Overlord.ZoneDefense:ChainBrokenOnlyByOurWaves(zone, owner) then return end
    if rounds == 0 then wave._prereqMismatchFirstAt = now end
    wave._prereqMismatchRounds = rounds + 1
    lastPrereqMismatchSR = now
    -- La meilleure source est l'auteur direct du ZS de capitale : il vient de
    -- franchir la chaine et possede donc la photo qui contient le C manque.
    -- Un SR territorial whisper est garanti et conserve l'identite gameplay,
    -- contrairement a un nouvel echantillonnage aleatoire de la communaute.
    -- (Once per wave, on the first round where the capturer is known first hand; the
    -- other rounds only ask the channel.)
    local directOrigin = not wave._prereqMismatchWhispered and remoteLease
        and remoteLease.directValidated == true and remoteLease.originName or nil
    -- A capturer outside the map exchange (an older release) would answer a whole map
    -- that is refused: only the channel is asked then.
    if directOrigin and self.IsOutdatedMapPeer and self:IsOutdatedMapPeer(directOrigin) then directOrigin = nil end
    local srPayload = self.GetSRPayload and self:GetSRPayload("T") or nil
    if directOrigin and directOrigin ~= "" and srPayload and srPayload ~= ""
        and self.IsValidWhisperTarget and self:IsValidWhisperTarget(directOrigin)
        and self.SendWhisper then
        -- Spent only once it really left (a refused relay route tries again next round).
        if self:SendWhisper("SR", srPayload, directOrigin) then wave._prereqMismatchWhispered = true end
    end
    self:SendSyncRequest({
        criticalChannel = true,
    })
end

function Overlord.Sync:ScheduleDeferredConsultFrontRetry()
    if Overlord._loginConsultFrontRetryPending
        or not C_Timer or not C_Timer.After then return end
    local delay = math.max(1, math.min(8,
        tonumber(Overlord._loginConsultFrontRetryDelay) or 1))
    Overlord._loginConsultFrontRetryDelay = math.min(8, delay * 2)
    Overlord._loginConsultFrontRetryPending = true
    C_Timer.After(delay, function()
        Overlord._loginConsultFrontRetryPending = nil
        if not Overlord.IsInitialized or not Overlord._deferredModuleInitDone then return end
        local deferred = Overlord._loginConsultFrontDeferred
        if not deferred or not Overlord.Sync then return end
        Overlord._loginConsultFrontDeferred = nil
        Overlord.Sync:RequestConsultFrontSync(deferred)
    end)
end

function Overlord.Sync:RequestConsultFrontSync(frontId)
    if not frontId or type(frontId) ~= "string" or frontId == "" then return end
    -- MapMarkers peut etre initialise par le timer PLAYER_LOGIN +3 alors que les
    -- sanitizers requis travaillent encore. Ne consommer ni cooldown ni transport
    -- avant LoginSync : garder uniquement le dernier front consulte, puis le runner
    -- Core le rejoue une fois toutes les barrieres terminees.
    if not Overlord._deferredModuleInitDone then
        Overlord._loginConsultFrontDeferred = frontId
        return false
    end
    if Overlord.InstanceSuspended then
        Overlord._loginConsultFrontDeferred = frontId
        self:ScheduleDeferredConsultFrontRetry()
        return false
    end
    if Overlord.WaitingForSync
        or (Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending()) then
        -- Le commit des sanitizers precede volontairement le burst de capture.
        -- Conserver l'intent jusqu'a la levee de ce second gate ; le retry possede
        -- utilise un backoff borne et ne consomme pas le cooldown d'envoi.
        if Overlord._deferredModuleInitDone then
            Overlord._loginConsultFrontDeferred = frontId
            self:ScheduleDeferredConsultFrontRetry()
        end
        return false
    end
    -- Un appel direct plus recent gagne contre une ancienne relance programmee.
    Overlord._loginConsultFrontDeferred = nil
    Overlord._loginConsultFrontRetryDelay = nil
    local isLarge = self.IsLargeEvent and self:IsLargeEvent()
    local activeId = Overlord.Fronts and Overlord.Fronts.activeFrontId
    if activeId and frontId == activeId then return end
    local now = GetTime()
    local last = lastConsultFrontSR[frontId] or 0
    -- 0 signifie "jamais envoye", pas "envoye au chargement": sinon le consult
    -- differe a t<60 s serait consomme sans transport apres la barriere.
    if last > 0 and now - last < CONSULT_FRONT_SR_COOLDOWN then return end
    lastConsultFrontSR[frontId] = now
    self:SendSyncRequest({
    })
end

local function CanSendControlledZoneSnapshot()
    if Overlord.InstanceSuspended or IsInInstance() then return false end
    if Overlord.WaitingForSync then return false end
    if Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending() then return false end
    if Overlord.LocalFrontAwaitingNetworkSnapshot and Overlord:LocalFrontAwaitingNetworkSnapshot() then
        return false
    end
    return true
end

local function GetElectionName(sync)
    if sync and sync.GetPlayerFullName then
        local full = sync:GetPlayerFullName()
        if full and full ~= "" then return full end
    end
    return UnitName and (UnitName("player") or "") or ""
end

local function IsControlledZoneSnapshotSender(sync, windowSec, pct)
    pct = tonumber(pct) or 0
    if pct >= 100 then return true end
    if pct <= 0 then return false end
    local now = GetTime()
    local bucket = math.floor(now / math.max(1, windowSec or ACTIVE_ZA_COOLDOWN))
    local name = GetElectionName(sync)
    local hash = bucket * 37
    for i = 1, #name do
        hash = (hash + (string.byte(name, i) or 0) * (i + 11)) % 9973
    end
    return (hash % 100) < pct
end

-- Share of clients that emit a ZA per window. The fixed 12-25 % made the number of
-- snapshots grow with the crowd (about one full map per second received at 500
-- players, each re-parsed by every client). Aim for about five senders per window
-- whatever the population, never above the configured share.
function Overlord.Sync:ControlledZaElectionPct(opts, isLarge)
    local pct = opts.electionPct
        or (isLarge and (opts.largeElectionPct or 12) or (opts.smallElectionPct or 100))
    local net = Overlord.Relay
    local population = net and net.CountDirectPeers and net:CountDirectPeers() or 0
    if population > 5 then
        pct = math.min(pct, math.max(2, math.ceil(500 / population)))
    end
    return pct
end

function Overlord.Sync:ScheduleControlledZoneSnapshot(reason, opts)
    opts = opts or {}
    if not self.BroadcastCompactZoneSnapshot then return false end
    if controlledZaPending then
        if not opts.force then return false end
        controlledZaToken = controlledZaToken + 1
        controlledZaPending = false
    end
    if not CanSendControlledZoneSnapshot() then return false end

    local now = GetTime()
    local active = Overlord.InActiveFront
    local cooldown = opts.cooldown
    if not cooldown then
        if not active then
            cooldown = PASSIVE_ZA_COOLDOWN
        elseif reason == "capture" then
            cooldown = ACTIVE_ZA_CAPTURE_COOLDOWN
        else
            cooldown = ACTIVE_ZA_COOLDOWN
        end
    end

    local last = active and activeZaLastSentAt or passiveZaLastSentAt
    if now - last < cooldown then return false end

    if active and not opts.force then
        local isLarge = self.IsLargeEvent and self:IsLargeEvent()
        local pct = self:ControlledZaElectionPct(opts, isLarge)
        if not IsControlledZoneSnapshotSender(self, cooldown, pct) then return false end
    end

    controlledZaPending = true
    controlledZaToken = controlledZaToken + 1
    local token = controlledZaToken
    local jitterMin = opts.jitterMin or CONTROLLED_ZA_JITTER_MIN
    local jitterMax = opts.jitterMax or CONTROLLED_ZA_JITTER_MAX
    local delay = jitterMin + math.random() * math.max(0, jitterMax - jitterMin)
    C_Timer.After(delay, function()
        if token ~= controlledZaToken then return end
        if not Overlord.Sync or not Overlord.Sync.BroadcastCompactZoneSnapshot then
            controlledZaPending = false
            return
        end
        if not CanSendControlledZoneSnapshot() then
            controlledZaPending = false
            return
        end
        local t = GetTime()
        local currentlyActive = Overlord.InActiveFront
        local lastSent = currentlyActive and activeZaLastSentAt or passiveZaLastSentAt
        if t - lastSent < cooldown then
            controlledZaPending = false
            return
        end
        if currentlyActive and not opts.force then
            local isLarge = Overlord.Sync.IsLargeEvent and Overlord.Sync:IsLargeEvent()
            local pct = Overlord.Sync:ControlledZaElectionPct(opts, isLarge)
            if not IsControlledZoneSnapshotSender(Overlord.Sync, cooldown, pct) then
                controlledZaPending = false
                return
            end
        end
        local sent = Overlord.Sync:BroadcastCompactZoneSnapshot()
        if sent then
            if currentlyActive then
                activeZaLastSentAt = t
            else
                passiveZaLastSentAt = t
            end
        end
        controlledZaPending = false
    end)
    return true
end

function Overlord.Sync:ShouldRunPassiveStateBundle(opts)
    if Overlord.InstanceSuspended or IsInInstance() then return false end
    if Overlord.WaitingForSync then return false end
    if Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending() then return false end
    opts = opts or {}
    local cooldown = opts.cooldown or PASSIVE_STATE_BUNDLE_COOLDOWN
    local now = GetTime()
    if now - passiveStateBundleLastSentAt < cooldown then return false end
    local isLarge = self.IsLargeEvent and self:IsLargeEvent()
    local pct = opts.electionPct
        or (isLarge and (opts.largeElectionPct or 10) or (opts.smallElectionPct or 25))
    if not IsControlledZoneSnapshotSender(self, cooldown, pct) then return false end
    passiveStateBundleLastSentAt = now
    return true
end

local function SanitizeFactionCallSavedTimestamps(fac)
    if not OverlordDB then return end
    OverlordDB.factionCallSharedAt = OverlordDB.factionCallSharedAt or {}
    if fac and OverlordDB.factionCallSharedAt[fac]
        and NormalizeFactionCallTimestamp(OverlordDB.factionCallSharedAt[fac]) <= 0 then
        OverlordDB.factionCallSharedAt[fac] = nil
    end
    if OverlordDB.factionCallLastAt
        and NormalizeFactionCallTimestamp(OverlordDB.factionCallLastAt) <= 0 then
        OverlordDB.factionCallLastAt = nil
    end
end


-- ============ Stock mine (MS) ============

function Overlord.Sync:MaybeBroadcastMineStock(mineId)
    if not mineId or Overlord.WaitingForSync then return end
    if Overlord.InstanceSuspended or IsInInstance() then return end
    local p = self:GetPriv()
    if not p then return end
    local res = Overlord.Ressources
    if not res or not res.GetMineStock then return end
    local now = GetTime()
    if (p.mineStockLast[mineId] or 0) + p.mineStockInterval > now then return end
    p.mineStockLast[mineId] = now
    local stock = res:GetMineStock(mineId)
    local cap = (res.GetMineStockMax and res:GetMineStockMax()) or 100
    stock = math.max(0, math.min(cap, math.floor(tonumber(stock) or 0)))
    local payload = mineId .. ":" .. stock
    self:SendToChannel("MS", payload)
    if IsInGroup() or IsInRaid() then
        self:Send("MS", payload)
    end
    if not self.IsLargeEvent or not self:IsLargeEvent() then
        if (p.mineStockBNetLast[mineId] or 0) + p.mineStockBNetInterval <= now then
            p.mineStockBNetLast[mineId] = now
            self:SendToBNetFriends("MS", payload)
        end
    end
end

function Overlord.Sync:OnReceiveMineStock(payload, sender)
    if not payload or payload == "" then return end
    local mineId, stockStr = strsplit(":", payload, 2)
    if not mineId or not stockStr then return end
    -- MS ne porte ni campagne ni date : un stock de la semaine passee, relaye ou envoye
    -- par un client en retard de reset, viderait les mines neuves. Ignore pendant les
    -- premieres minutes de campagne (TTL du relais 120 s + marge).
    local start = Overlord.GetCurrentCampaignStartTs and Overlord:GetCurrentCampaignStartTs() or 0
    local serverNow = Overlord.ServerNow and Overlord.ServerNow() or time()
    if start > 0 and serverNow - start < 180 then return end
    if Overlord.Ressources and Overlord.Ressources.ApplyRemoteMineStock then
        Overlord.Ressources:ApplyRemoteMineStock(mineId, stockStr)
    end
end

-- ============ Minage (MN) ============

function Overlord.Sync:BroadcastMining(mineId)
    if not mineId then return end
    if Overlord.InstanceSuspended or IsInInstance() then return end
    if Overlord.WaitingForSync then return end
    if not self:GetChannelId() then
        local now = GetTime()
        if not self._lastMineChannelJoinAttempt or now - self._lastMineChannelJoinAttempt > 20 then
            self._lastMineChannelJoinAttempt = now
            self:JoinChannel(1)
        end
    end
    local factionCode = (Overlord.PlayerFaction == "Alliance") and "A" or "H"
    local payload = mineId .. ":" .. factionCode
    -- 2.2.2: our layer too, for the alert ("..., layer #12"); 2.2.1 reads the first two fields.
    local shard = Overlord.Shard and Overlord.Shard.GetCurrentShardID and tonumber(Overlord.Shard:GetCurrentShardID())
    if shard and shard >= 0 and shard < 1e9 then payload = payload .. ":" .. math.floor(shard) end
    local extraWhispers = nil
    local res = Overlord.Ressources
    if res and res.GetMineStock then
        local stock = res:GetMineStock(mineId)
        local cap = (res.GetMineStockMax and res:GetMineStockMax()) or 100
        stock = math.max(0, math.min(cap, math.floor(tonumber(stock) or 0)))
        extraWhispers = { { type = "MS", payload = mineId .. ":" .. stock } }
    end
    self:SendToGroup("MN", payload)
    self:SendToChannel("MN", payload)
    if not self.IsLargeEvent or not self:IsLargeEvent() then
        self:BroadcastToRelay("MN", payload, nil, nil, nil, extraWhispers)
        self:SendToBNetFriends("MN", payload)
        if extraWhispers and extraWhispers[1] and extraWhispers[1].payload ~= "" then
            self:SendToBNetFriends(extraWhispers[1].type, extraWhispers[1].payload)
        end
    end
end




-- "Ce nom est un client Overlord entendu dans les 300 s" (route relais connue).
-- Ce n'est PAS une authentification : une origine relayee est ecrite par la passerelle et
-- peut etre n'importe quel nom.
function Overlord.Sync:IsKnownRelayPeer(sender)
    local net = Overlord.Relay
    return net ~= nil and net:IsPeer(sender) == true
end

local function BroadcastViaBeta(msgType, payload, extras)
    if not Overlord.Relay then return 0 end
    return Overlord.Relay:Broadcast(msgType, payload or "", extras) or 0
end


-- Diffusion a tous les clients Overlord par le relais (canal de faction, groupe,
-- ponts Battle.net vers l'autre faction). Les payloads "extras" partent dans le
-- meme ordre. Les anciens parametres de fan-out (max, delai, force)
-- sont acceptes et ignores.
function Overlord.Sync:BroadcastToRelay(msgType, payload, _, _, _, extras)
    return BroadcastViaBeta(msgType, payload, extras)
end

-- Message adresse aux joueurs nommes, par le relais (route connue exigee quand
-- knownPeersOnly : une revalidation de guilde ne cherche pas un joueur hors ligne).
function Overlord.Sync:SendToNamedPeers(msgType, payload, contributorNames, _, _, knownPeersOnly)
    local net = Overlord.Relay
    if not net then return 0 end
    local sent = 0
    for i, name in ipairs(contributorNames or {}) do
        if i > 12 then break end
        if not knownPeersOnly or net:IsPeer(name) then
            if net:Send(msgType, payload, name) then sent = sent + 1 end
        end
    end
    return sent
end

-- File LR : cadence les observations de race sans creer une closure par joueur visible.
local leaderboardRaceQueue = {}
local leaderboardRacePumpScheduled = false
local LEADERBOARD_RACE_QUEUE_MAX = 128
local LEADERBOARD_RACE_GAP = 0.25

local function PumpLeaderboardRaceQueue()
    leaderboardRacePumpScheduled = false
    if not Overlord.Sync or Overlord.InstanceSuspended then
        wipe(leaderboardRaceQueue)
        return
    end
    local item = table.remove(leaderboardRaceQueue, 1)
    if not item then return end

    Overlord.Sync:Send("LR", item.payload)
    if item.sendChannel and Overlord.Sync.SendToChannel then
        Overlord.Sync:SendToChannel("LR", item.payload, false)
    end
    if item.relayWide and Overlord.Sync.BroadcastToRelay then
        Overlord.Sync:BroadcastToRelay("LR", item.payload)
    end

    if #leaderboardRaceQueue > 0 then
        leaderboardRacePumpScheduled = true
        C_Timer.After(LEADERBOARD_RACE_GAP, PumpLeaderboardRaceQueue)
    end
end

function Overlord.Sync:EnqueueLeaderboardRaceBroadcast(payload, relayWide, sendChannel)
    if not payload or payload == "" or Overlord.InstanceSuspended then return false end
    local subject = payload:match("^([^:]+)")
    if not subject or subject == "" then return false end

    for i = #leaderboardRaceQueue, 1, -1 do
        local queued = leaderboardRaceQueue[i]
        if queued and queued.subject == subject then
            queued.payload = payload
            queued.relayWide = relayWide == true
            queued.sendChannel = sendChannel == true
            return true
        end
    end
    if #leaderboardRaceQueue >= LEADERBOARD_RACE_QUEUE_MAX then return false end

    leaderboardRaceQueue[#leaderboardRaceQueue + 1] = {
        subject = subject,
        payload = payload,
        relayWide = relayWide == true,
        sendChannel = sendChannel == true,
    }
    if not leaderboardRacePumpScheduled then
        leaderboardRacePumpScheduled = true
        C_Timer.After(0, PumpLeaderboardRaceQueue)
    end
    return true
end

-- Relais communauté Général de faction (same-faction, cache TTL long, exclusion groupe).

-- ============ Appel de faction (FC) ============

function Overlord.Sync:GetFactionCallCooldownRemaining()
    local fac = Overlord.PlayerFaction
    if not fac or not OverlordDB then return 0 end
    SanitizeFactionCallSavedTimestamps(fac)
    local last = NormalizeFactionCallTimestamp(OverlordDB.factionCallSharedAt[fac])
    if last <= 0 then
        last = NormalizeFactionCallTimestamp(OverlordDB.factionCallLastAt)
    end
    if last <= 0 then return 0 end
    local rem = FC_COOLDOWN_FACTION - (FactionCallCooldownNow() - last)
    if rem <= 0 then return 0 end
    return math.min(rem, FC_COOLDOWN_FACTION)
end

function Overlord.Sync:SetFactionCallSharedCooldown(at)
    local fac = Overlord.PlayerFaction
    if not fac or not OverlordDB then return end
    OverlordDB.factionCallSharedAt = OverlordDB.factionCallSharedAt or {}
    local t = tonumber(at) or FactionCallCooldownNow()
    if NormalizeFactionCallTimestamp(t) <= 0 then
        t = FactionCallCooldownNow()
    end
    -- Un appel lance avant le reset hebdomadaire (relaye en retard) ne bloque pas la
    -- nouvelle campagne.
    local start = Overlord.GetCurrentCampaignStartTs and Overlord:GetCurrentCampaignStartTs() or 0
    if start > 0 and NormalizeFactionCallTimestamp(t) < start then return end
    local prev = NormalizeFactionCallTimestamp(OverlordDB.factionCallSharedAt[fac])
    if t >= prev then
        OverlordDB.factionCallSharedAt[fac] = t
    end
    if Overlord.Button and Overlord.Button.Refresh then
        Overlord.Button:Refresh()
    end
end

-- Our map and our position on it in whole percents; 0 for what the game does not say.
local function CallerSpot()
    local mapID, x, y = 0, 0, 0
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, best = pcall(C_Map.GetBestMapForUnit, "player")
        if ok and type(best) == "number" then
            mapID = best
            local okPos, pos = pcall(C_Map.GetPlayerMapPosition, best, "player")
            if okPos and pos and pos.GetXY then
                local px, py = pos:GetXY()
                if px and py then
                    x, y = math.floor(px * 100 + 0.5), math.floor(py * 100 + 0.5)
                end
            end
        end
    end
    return mapID, x, y
end

function Overlord.Sync:BuildFactionCallPayload()
    local fac = (Overlord.PlayerFaction == "Horde") and "H" or "A"
    local zone = Overlord.Zones and Overlord.Zones:GetCurrentPlayerZone()
    local zoneId = (zone and zone.id) or ""
    local frontId = (Overlord.Fronts and Overlord.Fronts.activeFrontId) or ""
    -- (2.12.1: where he stands, "<map>.<x>.<y>": between two points his call named no place.)
    local mapID, x, y = CallerSpot()
    local spot = x > 0 and y > 0 and mapID .. "." .. x .. "." .. y or tostring(math.floor(GetTime()))
    -- (2.9.0: ":j", this caller answers "On my way" and "Join": CallAnswer.lua.)
    return fac .. ":" .. zoneId .. ":" .. frontId .. ":" .. spot .. ":j"
end

-- Canal Overlord de la faction (tous les joueurs Overlord du royaume) + relais (amis
-- Battle.net, multi-sauts) + groupe. Plus de communaute ni de condition d'ennemis.
function Overlord.Sync:BroadcastFactionCall(payload)
    if not payload or payload == "" then return 0 end
    if Overlord.InstanceSuspended or IsInInstance() then return 0 end
    if not Overlord.InActiveFront then return 0 end
    if self:GetFactionCallCooldownRemaining() > 0 then return 0 end
    if not Overlord.PlayerFaction then return 0 end
    -- (Nobody can hear it: the faction's four hours do not start.)
    local help = Overlord.HelpCall
    if help and help.Road and not help:Road(1) then return 0 end
    local sent = BroadcastViaBeta("FC", payload)
    if self:SendToChannel("FC", payload) then sent = sent + 1 end
    if (IsInRaid() or IsInGroup()) and self:SendToGroup("FC", payload) then sent = sent + 1 end
    if sent > 0 then
        self:SetFactionCallSharedCooldown(FactionCallCooldownNow())
        if Overlord.CallAnswer then Overlord.CallAnswer:NoteOwnCall("f") end
    end
    return sent
end

function Overlord.Sync:ResolveFactionCallPlace(zoneId, frontId)
    local zoneName = ""
    if zoneId and zoneId ~= "" then
        -- The call may be for another front than the one shown here: look in every
        -- front, then the translated names; never print the raw id
        -- ("redridge_three_corners" -> "Three Corners").
        local z = Overlord.Zones and Overlord.Zones:GetZone(zoneId)
        if not z and Overlord.Fronts and Overlord.Fronts.GetZone then
            z = Overlord.Fronts:GetZone(zoneId)
        end
        zoneName = (z and z.name) or (L.ZONE_NAMES and L.ZONE_NAMES[zoneId]) or ""
        if zoneName == "" and zoneId:match("^[%w_%-]+$") then
            local words = {}
            local raw = zoneId:gsub("^[^_]+_", "", 1)
            for word in raw:gmatch("[^_]+") do
                words[#words + 1] = word:sub(1, 1):upper() .. word:sub(2)
            end
            zoneName = table.concat(words, " ")
        end
    end
    local frontName = ""
    if frontId and frontId ~= "" and Overlord.Fronts then
        local front = Overlord.Fronts:GetFront(frontId)
        frontName = (front and front.mapName) or ""
        if frontName == "" then
            local words = {}
            for word in frontId:gmatch("[^_]+") do
                words[#words + 1] = word:sub(1, 1):upper() .. word:sub(2)
            end
            frontName = table.concat(words, " ")
        end
    end
    return zoneName, frontName
end

-- 1.4.1 diagnostics: enemy capture finals (C, ZS captured) that reached this client,
-- by outcome. Live report: Horde captures seen in progress but not turning red on
-- Alliance maps. Counters only: no message sent, no behaviour change.
function Overlord.Sync:NoteEnemyCaptureFinal(faction, kind, outcome)
    if faction ~= "Alliance" and faction ~= "Horde" or faction == Overlord.PlayerFaction then return end
    local stats = self._enemyFinalStats
    if not stats then
        stats = {}
        self._enemyFinalStats = stats
    end
    local key = kind .. " " .. outcome
    stats[key] = (stats[key] or 0) + 1
    self._enemyFinalAt = GetTime() -- (a link to the other side, whatever became of it: Relay NoLinkToOtherFaction)
end

-- Captures ennemies vues en cours puis terminees sans finale chez nous : expirees
-- faute de nouvelles, ou fermees par une carte globale. Meme tableau, compteurs seuls.
function Overlord.Sync:NoteEnemyCaptureLeaseEnd(faction, outcome)
    self:NoteEnemyCaptureFinal(faction, "lease", outcome)
end

function Overlord.Sync:GetEnemyCaptureFinalDiagnostics()
    local stats = self._enemyFinalStats
    local refused = tonumber(self._frontMarkRefused) or 0
    -- Copies, not captures: each transport's copy and each retry is counted, unmarked ones
    -- (older versions) included.
    local tail = refused > 0 and (" Copies from another version or front layout ignored: " .. refused .. ".") or ""
    if not stats or next(stats) == nil then return "Enemy capture finals: none received yet." .. tail end
    local keys = {}
    for key in pairs(stats) do keys[#keys + 1] = key end
    table.sort(keys)
    local parts = {}
    for _, key in ipairs(keys) do parts[#parts + 1] = key .. " " .. stats[key] end
    return "Enemy capture finals (C / ZS captured / lease end): " .. table.concat(parts, ", ") .. "." .. tail
end

-- 2.0.8: front mark. A capture (C), a zone state (ZS) and a victory (TV) end with
-- ":~f<mark><token>". token (3.0.0): the last step of that continent's front line, 9 characters
-- (Campaign.lua), heard before anything may refuse the message (HearFrontToken). mark: the mark
-- of the sender's front: its point ids, order-free, the front id and FRONT_RULES. The
-- SAME data as the map layout "~y" (Relay LocalMapLayout: every point id), front by
-- front: when two versions refuse each other's maps (other point ids), they now also
-- ignore each other's live captures on the front that differs, instead of seeing
-- impossible sieges there (Hillsbrad 2 -> 10 points: a capital taken with half the front
-- enemy, 2026-10). Routes are left out on purpose (a redrawn front says layoutRev, below): a version that only changes routes
-- keeps "~y", so its maps still cross; refusing its live captures would split live from
-- maps. An unmarked message (2.0.7 and older) is ignored as well: 2.0.8 is the launch
-- floor (FrontMarkRefuses). Every C and ZS we send must therefore carry the mark: a copy
-- that would not fit is not sent at all (WithFrontMark returns nil). The mark goes
-- last, after any optional field, so an older reader finds it in a slot it ignores
-- (ZS 14-17: not a Q or W, not a number). Only the mark refuses a message, never the token: a
-- client one step behind or ahead still takes it. FRONT_RULES cuts live captures between versions:
-- raise it only together with a change of "~y" (Relay MAP_LAYOUT_SALT, or the zone ids),
-- never alone.
Overlord.Sync.FRONT_RULES = 1
Overlord.Sync._frontMarks = {}

function Overlord.Sync:GetFrontMark(zoneId)
    local fronts = Overlord.Fronts
    local front = zoneId and fronts and fronts.GetZone and select(2, fronts:GetZone(zoneId))
    if type(front) ~= "table" or type(front.id) ~= "string" or type(front.zones) ~= "table" then return nil end
    local cached = self._frontMarks[front.id]
    if cached then return cached end
    -- Order-free sum of one string per point, as "~y" (no routes: see above).
    local hash, count = 0, 0
    local function add(text)
        local h = 5381
        for i = 1, #text do h = (h * 33 + text:byte(i)) % 2147483647 end
        hash = (hash + h) % 2147483647
    end
    for _, zone in ipairs(front.zones) do
        add(tostring(type(zone) == "table" and zone.id or ""))
        count = count + 1
    end
    if count == 0 then return nil end
    -- (2.9.0: layoutRev, a front redrawn on the same point ids: other capitals, other routes.)
    add(front.id .. "#" .. tostring(self.FRONT_RULES) .. (front.layoutRev and ("." .. front.layoutRev) or ""))
    local n, digits, out = hash % 1679616, "0123456789abcdefghijklmnopqrstuvwxyz", ""
    for _ = 1, 4 do
        local d = n % 36
        out = digits:sub(d + 1, d + 1) .. out
        n = math.floor(n / 36)
    end
    self._frontMarks[front.id] = out
    return out
end

-- Our payload with our front's mark and the last step of its continent; nil when the zone is on no
-- front or they would not fit: an unmarked copy is ignored everywhere, so it is not sent (sizes are
-- pinned by tests/forever_front_mark.test.lua).
function Overlord.Sync:WithFrontMark(zoneId, payload, limit)
    if type(payload) ~= "string" then return nil end
    local mark = self:GetFrontMark(zoneId)
    if not mark then return nil end
    local campaign = Overlord.Campaign
    local marked = payload .. ":~f" .. mark
        .. (campaign and campaign:Token(select(2, Overlord.Fronts:GetZone(zoneId)).id) or "000000000")
    if #marked > (limit or 250) then return nil end
    return marked
end

-- Splits a received payload: the payload as an unmarked sender would have sent it,
-- the mark and the token (nil without them).
function Overlord.Sync:TakeFrontMark(payload)
    if type(payload) ~= "string" or #payload < 16 or payload:byte(-15) ~= 126 then return payload, nil end
    local body, mark, token = payload:match("^(.*):~f(%w%w%w%w)(%w%w%w%w%w%w%w%w%w)$")
    if not body then return payload, nil end
    return body, mark, token
end

-- The step a capture or a state carries, heard whatever becomes of the message itself (an echo, a
-- late copy, a closed front). faction: its author's side.
function Overlord.Sync:HearFrontToken(zoneId, mark, token, faction)
    local campaign = Overlord.Campaign
    if not campaign or not token or self:GetFrontMark(zoneId) ~= mark then return end
    local front = select(2, Overlord.Fronts:GetZone(zoneId))
    local enemy = (faction == "Alliance" or faction == "Horde") and faction ~= Overlord.PlayerFaction
    -- (Nearly every tick of an assault says the step we hold: nothing is decoded for it.)
    if token == campaign:Token(front.id) then
        if enemy then campaign:NoteEnemyHeard() end
        return
    end
    campaign:Hear(campaign:ContinentOf(front.id), token, enemy)
end

-- True when a marked message comes from another layout of this zone's front.
-- 2.0.8 is the floor of the launch (the game opens on 2026-11-04, every client
-- installed afresh in its own folder): an UNMARKED message (2.0.7 and older,
-- the 2-point Hillsbrad of 2.0.2 included) is ignored too. Those versions are also out
-- of the map exchange (Relay map layout salt), so live and maps cut together.
function Overlord.Sync:FrontMarkRefuses(zoneId, mark)
    local ours = self:GetFrontMark(zoneId)
    if not ours or ours == mark then return false end
    self._frontMarkRefused = (tonumber(self._frontMarkRefused) or 0) + 1
    return true
end

-- The moving front (Campaign.lua): does this fact leave the map as it is? Judged by its own date
-- against the opening of its front, never by its arrival: the same answer at every client. What only
-- passes (an assault under way, a defence report) must also be about a front open now.
-- owner: for a point said held (the capital of the other side never is: taken, it moved the line).
function Overlord.Sync:DayRefusesFact(zoneId, rawTs, ts, owner)
    local fronts = Overlord.Fronts
    if not fronts or not fronts.IsEntryOpen or not fronts.GetZone then return false end
    if owner then
        return not (fronts:IsEntryOpen(zoneId, owner, rawTs) and fronts:IsEntryOpen(zoneId, owner, ts))
    end
    local front = select(2, fronts:GetZone(zoneId))
    return front ~= nil and not fronts:IsRemoteFactOpen(front.id, rawTs, ts)
end
function Overlord.Sync:IsPointClosedToday(zoneId)
    local fronts = Overlord.Fronts
    if not fronts or not fronts.IsFrontClosed or not fronts.GetZone then return false end
    local front = select(2, fronts:GetZone(zoneId))
    return front ~= nil and fronts:IsFrontClosed(front.id)
end

-- 2.0.8: where our channel lands. The game never saves it (chat-cache.txt keeps server
-- channels only): every login joins it again, and a join takes the lowest free number.
-- Joined before the server channels, it took their numbers: they slid, the game saved the
-- slide and the player's colours (one per number) moved (report 2026-10-18). So the join waits
-- for the player's channel list (GetChannelList) to be the same three times in a row, read every
-- second (2 s of calm), 30 s at most (2.5.4: longer while a number below the player's channels
-- is free, see CHANNEL_CALM_HOLE_SEC). A channel of ours already joined is never moved.
-- 2.3.1: the temporary "pad" channels (2.0.8-2.3.0) that filled the free numbers below the
-- player's last channel are gone: only a matter of number, they cost up to a dozen channel joins
-- and leaves per try, and the game answers those with a red "You're doing that too fast".
-- 2.2.1: seconds between two channel joins or leaves of ours. Joined or left in one go, the
-- pads met the server's "you are going too fast" at login (seen 2026-11-06, the game's own
-- channels joining at the same moment), and a pad stayed; a channel whose join is cut that way
-- is a suspect for the one the game then keeps suspended for days.
Overlord.Sync.CHANNEL_OP_GAP = 1.5
-- 2.2.2: the game joins and leaves its own zone channels (General, LocalDefense) as the player
-- changes zone, and its own "you are going too fast" comes in pairs right then (measured
-- 2026-11-07, Overlord disabled too). Ours never meets that moment: no join, leave or member-list
-- fetch of ours within CHANNEL_ZONE_QUIET of a zone change or a loading screen, and every join or
-- leave of ours one CHANNEL_OP_GAP after the previous one, whatever sequence it belongs to (pads,
-- our join, sweeps and releases each spaced only themselves).
Overlord.Sync.CHANNEL_ZONE_QUIET = 6
-- A join chain that ends refused (four tries) is tried again after CHANNEL_RETRY_BASE, doubled at
-- each refusal up to CHANNEL_RETRY_MAX: a refused client ran the whole chain (pads, joins, leaves:
-- up to 16 channel operations) every minute for the session.
Overlord.Sync.CHANNEL_RETRY_BASE, Overlord.Sync.CHANNEL_RETRY_MAX = 60, 900

function Overlord.Sync:NoteZoneSwap()
    self._zoneSwapAt = GetTime()
end

function Overlord.Sync:ChannelZoneQuiet()
    return GetTime() - (self._zoneSwapAt or -1e9) >= self.CHANNEL_ZONE_QUIET
end

-- Seconds before a channel operation of ours may go.
function Overlord.Sync:ChannelOpWait()
    local at = GetTime()
    return math.max(0, (self._channelOpAt or -1e9) + self.CHANNEL_OP_GAP - at,
        (self._zoneSwapAt or -1e9) + self.CHANNEL_ZONE_QUIET - at)
end

-- True (and the operation counted) when one may go now; the caller tries again later otherwise.
function Overlord.Sync:TakeChannelOp()
    if self:ChannelOpWait() > 0 then return false end
    self._channelOpAt = GetTime()
    return true
end

-- 2.3.0: our channel joins and leaves, for /ov network: the game answers too many of them with a
-- red "You're doing that too fast", and players asked whether it came from Overlord. The last 32.
function Overlord.Sync:NoteChannelOp(kind)
    local ops = self._channelOps or {}
    self._channelOps = ops
    ops[#ops + 1] = { at = GetTime(), kind = kind }
    if #ops > 32 then table.remove(ops, 1) end
end

function Overlord.Sync:GetChannelOpDiagnostics()
    local ops, now = self._channelOps, GetTime()
    if not ops or #ops == 0 then return "Channel joins/leaves by Overlord: none this session." end
    local recent = 0
    for _, op in ipairs(ops) do if now - op.at <= 600 then recent = recent + 1 end end
    local last = ops[#ops]
    return string.format("Channel joins/leaves by Overlord: %d in the last 10 min; last: %s %d s ago",
        recent, last.kind, math.floor(now - last.at))
end

-- 2.3.0: a refusal is remembered this long across logins and /reloads (OverlordDB), so their
-- chain is a single plain join too (Sync:JoinChannel); a join that works forgets it.
Overlord.Sync.CHANNEL_REFUSED_MEMORY = 6 * 3600

function Overlord.Sync:ChannelRefusedLately()
    -- (2.3.1: the server refusing what we send there counts too, SyncGuild NoteChannelRefused.)
    if (tonumber(self._joinChainFailures) or 0) > 0 or self._channelRefusedAt then return true end
    local at = OverlordDB and tonumber(OverlordDB.channelRefusedAt)
    local clock = type(time) == "function" and time() or nil
    return at ~= nil and clock ~= nil and clock >= at and clock - at < self.CHANNEL_REFUSED_MEMORY
end

function Overlord.Sync:NoteJoinChainEnd(seated)
    -- 2.3.1: a seat in a channel whose server refuses what we send is no success. Live since
    -- 2026-11-05: the join takes a number, our messages are refused (code 7, NOT_MEMBER) and the
    -- channel goes; counted a success, it cleared the backoff and the saved refusal, and the
    -- 60 s ticker ran the whole chain (pads, join, leaves) every minute: 21 channel operations in
    -- 10 min on his client the day 2.3.0 came out.
    if seated and self._channelRefusedAt then seated = false end
    if seated then
        self._joinChainFailures, self._joinRetryAt = 0, nil
        if OverlordDB then OverlordDB.channelRefusedAt = nil end
        return
    end
    if OverlordDB and type(time) == "function" then OverlordDB.channelRefusedAt = time() end
    self._joinChainFailures = (self._joinChainFailures or 0) + 1
    self._joinRetryAt = GetTime() + math.min(self.CHANNEL_RETRY_MAX,
        self.CHANNEL_RETRY_BASE * 2 ^ (self._joinChainFailures - 1))
end

function Overlord.Sync:JoinRetryHeld()
    return (self._joinRetryAt or 0) > GetTime()
end

-- Exactly the names the pads of 2.0.8-2.3.0 had ("OvPad" .. 6 hex .. a digit; one may outlive a
-- /reload after the update); a protected value is never read.
function Overlord.Sync:IsChannelPad(name)
    if type(name) ~= "string" or (canaccessvalue and not canaccessvalue(name)) then return false end
    return name:upper():find("^OVPAD%x%x%x%x%x%x%d$") ~= nil
end

-- Ours or one of our pads (a method, not a local: this chunk is close to 200 locals).
function Overlord.Sync:IsOwnSeatChannel(name)
    if type(name) ~= "string" or (canaccessvalue and not canaccessvalue(name)) then return false end
    local pools = Overlord.RealmPools
    local ours = "OverlordF" .. (pools and pools.GetChannelSuffix and pools:GetChannelSuffix() or "")
    return type(name) == "string" and (name:upper() == ours:upper() or self:IsChannelPad(name))
end

-- The player's channels as the game lists them (ours and our pads left out), and the
-- highest number one of them holds, the ones the game keeps for later included.
function Overlord.Sync:ReadPlayerChannels()
    local used, parts, top = {}, {}, 0
    if type(GetChannelList) == "function" then
        local list = { GetChannelList() }
        for i = 1, #list, 3 do
            local id, name = tonumber(list[i]), list[i + 1]
            if id and not self:IsOwnSeatChannel(name) then
                used[id] = true
                parts[#parts + 1] = id .. "=" .. tostring(name) .. (list[i + 2] and "*" or "")
                if id > top then top = id end
            end
        end
    end
    if type(GetNumDisplayChannels) == "function" and type(GetChannelDisplayInfo) == "function" then
        for i = 1, (tonumber(GetNumDisplayChannels()) or 0) do
            local name, header, _, number = GetChannelDisplayInfo(i)
            number = tonumber(number)
            if number and not header and not self:IsOwnSeatChannel(name) then
                used[number] = true
                if number > top then top = number end
            end
        end
    end
    return table.concat(parts, ","), used, top
end

-- Leaves our pads; sweep = also any pad left by a /reload in the middle of a seat (a
-- temporary channel outlives a /reload, not a logout). Idempotent.
function Overlord.Sync:ReleaseChannelPads(sweep)
    local leave = type(LeaveChannelByName) == "function" and LeaveChannelByName
    if not leave then self._channelPads = nil return end
    local going, seen = {}, {}
    for _, name in ipairs(self._channelPads or {}) do
        if (tonumber((GetChannelName(name))) or 0) > 0 then going[#going + 1], seen[name] = name, true end
    end
    self._channelPads = nil
    if sweep and type(GetChannelList) == "function" then
        -- 2.2.0: swept every minute too (the retry ticker); a pad the server put aside cannot
        -- be left ("wrong channel name"), and each name is tried twice per session at most,
        -- so a refused leave never turns into a notice a minute.
        self._padSweepTries = self._padSweepTries or {}
        local list = { GetChannelList() }
        for i = 1, #list, 3 do
            local name, disabled = list[i + 1], list[i + 2]
            if self:IsChannelPad(name) and not seen[name] and not (canaccessvalue and not canaccessvalue(disabled))
                and disabled ~= true and (self._padSweepTries[name] or 0) < 2 then
                self._padSweepTries[name] = (self._padSweepTries[name] or 0) + 1
                going[#going + 1], seen[name] = name, true
            end
        end
    end
    -- 2.2.1: one leave every CHANNEL_OP_GAP. A later one waits for no seat to hold pads (pad
    -- names are kept for the session: a newer seat's own are its to leave).
    -- 2.2.2: spaced from every other channel operation of ours, off a zone change (TakeChannelOp).
    local function step(k, later)
        local sync, name = Overlord.Sync, going[k]
        if not sync or not name then return end
        if later and (sync._channelPads or (tonumber((GetChannelName(name))) or 0) <= 0) then
            if sync._channelPads then return end
            return step(k + 1, true)
        end
        if not sync:TakeChannelOp() then
            C_Timer.After(math.max(0.1, sync:ChannelOpWait()), function() step(k, true) end)
            return
        end
        securecall(leave, name)
        sync:NoteChannelOp("leave pad")
        if going[k + 1] then C_Timer.After(sync.CHANNEL_OP_GAP, function() step(k + 1, true) end) end
    end
    step(1, false)
end

-- 2.5.4: the calm the join waits for. CHANNEL_CALM_SEC (2 s, as since 2.0.8) when the player's
-- channels hold every number up to their last one; CHANNEL_CALM_HOLE_SEC while a number below
-- it is free; CHANNEL_CALM_MAX seconds in all at most. Report of 2026-11-16: a full list (General
-- /1 to Trade /7) and ours still at /1 at every login, General pushed to /2: the game joins some
-- of its channels (Trade, LookingForGroup) before others (General), the list was calm for 2 s in
-- between, and ours took the number of a channel on its way. The wait is not free (the
-- member-list directory reads OUR channel's members: everything a login starts leaves that
-- much later, measured on whole clients), so only a list with a free number pays it, and only
-- once: a free number that outlasted the whole wait AND is still free CHANNEL_HOLE_CONFIRM_SEC
-- after our join is the player's own choice (a channel left), remembered per character with the
-- numbers held (OverlordDB.channelHoles) until that list changes. (Still free a minute later:
-- a channel of the game that came after our join, a very slow login, changes the list, and a
-- list remembered too early would cut the wait to 2 s at every later login, the fault itself.)
Overlord.Sync.CHANNEL_CALM_SEC, Overlord.Sync.CHANNEL_CALM_HOLE_SEC, Overlord.Sync.CHANNEL_CALM_MAX = 2, 10, 30
Overlord.Sync.CHANNEL_HOLE_CONFIRM_SEC = 60

-- The numbers the player's channels hold ("2,3,5") when one below the highest is free, nil
-- when they hold them all (or when there is no channel at all).
function Overlord.Sync:ChannelHoleNumbers(used, top)
    top = tonumber(top) or 0
    if type(used) ~= "table" or top < 2 then return nil end
    local held, hole = {}, false
    for n = 1, top do
        if used[n] then held[#held + 1] = n else hole = true end
    end
    return hole and table.concat(held, ",") or nil
end

function Overlord.Sync:IsKnownChannelHole(numbers)
    local saved = OverlordDB and OverlordDB.channelHoles
    local me = self.GetPlayerFullName and self:GetPlayerFullName()
    return numbers ~= nil and me ~= nil and type(saved) == "table" and saved[me] == numbers
end

-- numbers: the list our join goes with (nil: every number held, nothing to remember).
function Overlord.Sync:RememberChannelHole(numbers)
    local me = self.GetPlayerFullName and self:GetPlayerFullName()
    if type(OverlordDB) ~= "table" or type(me) ~= "string" or me == "" then return end
    local saved = OverlordDB.channelHoles
    if numbers == nil then
        if type(saved) == "table" then
            saved[me] = nil
            if next(saved) == nil then OverlordDB.channelHoles = nil end
        end
        return
    end
    if type(saved) ~= "table" then saved = {}; OverlordDB.channelHoles = saved end
    if saved[me] == nil then
        -- (One line per character; a save with many of them starts again.)
        local count = 0
        for _ in pairs(saved) do count = count + 1 end
        if count >= 40 then saved = {}; OverlordDB.channelHoles = saved end
    end
    saved[me] = numbers
end

-- The list our join went with, read again CHANNEL_HOLE_CONFIRM_SEC later: remembered only if the
-- player's channels still hold the same numbers (ours is never counted). One check at a time:
-- a newer join's check replaces it. Never in an instance.
function Overlord.Sync:ConfirmChannelHoleLater(numbers)
    local check = (tonumber(self._channelHoleCheck) or 0) + 1
    self._channelHoleCheck = check
    C_Timer.After(self.CHANNEL_HOLE_CONFIRM_SEC, function()
        local sync = Overlord.Sync
        if not sync or sync._channelHoleCheck ~= check or sync:InsideInstance() then return end
        local ok, _, used, top = pcall(sync.ReadPlayerChannels, sync)
        if not ok then return end
        if sync:ChannelHoleNumbers(used, top) == numbers then
            sync:RememberChannelHole(numbers)
        elseif sync:IsKnownChannelHole(numbers) then
            -- (A remembered list that no longer holds, a channel taken back since: forgotten, and
            -- the next login waits in full again. Kept, it cut the wait to 2 s for good.)
            sync:RememberChannelHole(nil)
        end
    end)
end

-- One step of the seat for JoinChannel's first try: true when the join may go now;
-- false when a later step was scheduled (it calls JoinChannel(1, generation) again).
function Overlord.Sync:ChannelSeatStep(generation)
    local seat = self._channelSeat
    if not seat or seat.generation ~= generation then
        seat = { generation = generation, samples = 0, stable = 0, phase = "calm" }
        self._channelSeat = seat
    end
    if seat.phase == "go" then return true end
    local delay
    if seat.phase == "calm" then
        local signature, used, top = self:ReadPlayerChannels()
        seat.samples = seat.samples + 1
        seat.stable = (signature ~= "" and signature == seat.last) and seat.stable + 1 or 0
        seat.last = signature
        -- 2.5.4: a free number below the player's channels is most often a channel of the game
        -- still to come (see CHANNEL_CALM_HOLE_SEC): the calm must last longer, unless this very
        -- list was already waited for in full at an earlier login.
        local numbers = self:ChannelHoleNumbers(used, top)
        local need = (numbers and not self:IsKnownChannelHole(numbers)) and self.CHANNEL_CALM_HOLE_SEC
            or self.CHANNEL_CALM_SEC
        if seat.stable < need and seat.samples < self.CHANNEL_CALM_MAX then
            delay = 1
        else
            -- (Ended by its longest wait, the list never calm: nothing is learnt from it.)
            if seat.stable >= need then
                if numbers == nil then
                    self:RememberChannelHole(nil)
                else
                    -- (Waited for in full, or known from an earlier login: looked at again later.)
                    self:ConfirmChannelHoleLater(numbers)
                end
            end
            seat.phase = "go"
            return true
        end
    end
    C_Timer.After(delay, function()
        local sync = Overlord.Sync
        if not sync or sync._joinChannelAttemptPending ~= generation then
            return
        end
        if sync:InsideInstance() then
            sync._joinChannelAttemptPending = nil
            return
        end
        sync:JoinChannel(1, generation)
    end)
    return false
end

-- 2.8.7: General given back its /1 (CurseForge report 2026-12-08: "your channel as number 1
-- messed up my chat macros"). One join of ours before General (any version, any slow login)
-- pushes General to /2, the game saves that, and /1 then stays free for good: the wait above sees
-- a free number that never fills and ours takes /1 at every login. Seen on a character of ours
-- (chat-cache: General slot 2, slot 1 empty). So, right after a join of ours that landed on /1
-- with the game's General (zoneChannelID 1) on /2, the two swap, the way the game's channel
-- settings reorder by drag (a swap between two joined channels works in game, 2026-10-20), and
-- General keeps the colour it had. The game saves the new order: once per character. Nothing
-- else moves (Trade and the rest keep their numbers, macros adapted since included). id: the
-- number our join got.
function Overlord.Sync:GiveBackGeneralSeat(id)
    if id ~= 1 or self:InsideInstance() then return false end
    local chat = C_ChatInfo
    local swap = chat and chat.SwapChatChannelsByChannelIndex
    local describe = chat and chat.GetChannelInfoFromIdentifier
    if type(swap) ~= "function" or type(describe) ~= "function" then return false end
    local readable = canaccessvalue or function() return true end
    local ok, number, name = pcall(GetChannelName, 2)
    if not ok or not readable(number) or not readable(name) or number ~= 2 or type(name) ~= "string" then
        return false
    end
    local known, info = pcall(describe, name)
    if not known or type(info) ~= "table" or not readable(info) or not readable(info.zoneChannelID)
        or info.zoneChannelID ~= 1 then
        return false
    end
    local function Colour(n)
        local entry = ChatTypeInfo and ChatTypeInfo["CHANNEL" .. n]
        if type(entry) == "table" and entry.r and entry.g and entry.b then return { entry.r, entry.g, entry.b } end
    end
    local generalColour, ourColour = Colour(2), Colour(1)
    securecall(swap, 1, 2)
    -- (3.0.1: only when the two differ: the game stores these colours from our call, and every
    -- later line of General reads them.)
    local differ = generalColour and ourColour and (generalColour[1] ~= ourColour[1]
        or generalColour[2] ~= ourColour[2] or generalColour[3] ~= ourColour[3])
    if differ and type(ChangeChatColor) == "function" then
        ChangeChatColor("CHANNEL1", generalColour[1], generalColour[2], generalColour[3])
        ChangeChatColor("CHANNEL2", ourColour[1], ourColour[2], ourColour[3])
    end
    return true
end

-- Message chat de victoire totale, avec le front concerne quand il est connu.
function Overlord.Sync:FormatTotalVictoryMessage(factionName, frontId)
    local known = frontId and frontId ~= "" and Overlord.Fronts and Overlord.Fronts.GetFront
        and Overlord.Fronts:GetFront(frontId)
    local frontName = known and select(2, self:ResolveFactionCallPlace("", frontId)) or ""
    if frontName ~= "" and L.TOTAL_VICTORY_FRONT_MSG then
        return string.format(L.TOTAL_VICTORY_FRONT_MSG, factionName, frontName)
    end
    return string.format(L.TOTAL_VICTORY_MSG, factionName)
end

-- The place of a call sounded between two points; nil when it names a point or says no position.
local function CallSpot(zoneId, spot)
    if zoneId and zoneId ~= "" then return nil end
    local map, x, y = tostring(spot or ""):match("^(%d%d?%d?%d?%d?%d?)%.(%d%d?%d?)%.(%d%d?%d?)$")
    map, x, y = tonumber(map), tonumber(x), tonumber(y)
    if not map or x < 1 or y < 1 or x > 100 or y > 100 or not (C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, map)
    return ok and info and { mapID = map, x = x, y = y } or nil
end

function Overlord.Sync:OnReceiveFactionCall(payload, sender, channel)
    if not payload or payload == "" or not sender then return end
    local facCode, zoneId, frontId, spot, answers = strsplit(":", payload, 5)
    local senderFaction = nil
    if facCode == "A" then senderFaction = "Alliance"
    elseif facCode == "H" then senderFaction = "Horde" end
    if not senderFaction or senderFaction ~= Overlord.PlayerFaction then return end
    if Overlord.InstanceSuspended then return end
    -- A call for a front closed today (an older version, a late copy) must not use up the
    -- faction's own.
    if frontId and frontId ~= "" and Overlord.Fronts and Overlord.Fronts.IsFrontClosed
        and Overlord.Fronts:IsFrontClosed(frontId) then return end
    local myName = self.GetPlayerFullName and self:GetPlayerFullName()
    if myName and sender:lower() == myName:lower() then return end

    local p = self:GetPriv()
    if not p then return end
    local senderKey = sender:lower()
    local now = GetTime()
    local lastFromSender = p.fcRecvLast[senderKey]
    if lastFromSender and lastFromSender + FC_COOLDOWN_RECV > now then return end
    -- Un seul appel par delai de faction : les copies canal/relais du meme appel, et tout
    -- appel envoye pendant le delai, sont ignores.
    if self:GetFactionCallCooldownRemaining() > 0 then return end
    p.fcRecvLast[senderKey] = now

    self:SetFactionCallSharedCooldown(FactionCallCooldownNow())

    local senderShort = sender:match("^([^%-]+)") or sender
    local zoneName, frontName = self:ResolveFactionCallPlace(zoneId or "", frontId or "")
    local msg
    if zoneName ~= "" and frontName ~= "" then
        msg = string.format(L.FACTION_CALL_RECEIVED, senderShort, zoneName, frontName)
    elseif frontName ~= "" then
        msg = string.format(L.FACTION_CALL_RECEIVED_NO_ZONE, senderShort, frontName)
    else
        msg = string.format(L.FACTION_CALL_RECEIVED_GENERIC, senderShort)
    end
    -- Alerte de raid au centre de l'ecran (comme le commandant), sans fenetre. Les liens ne sont
    -- que dans la ligne de chat, et seulement si l'appelant sait y repondre.
    local links = answers == "j" and Overlord.CallAnswer and Overlord.CallAnswer:HornLinks("f", sender,
        CallSpot(zoneId, spot) or { zoneId = zoneId, frontId = frontId ~= "" and frontId or nil },
        channel and self.WordSaidAt and GetTime() - self:WordSaidAt(channel) or 0) or ""
    Overlord:PrintNotification("|cFFFFD100[Overlord]|r |cFFFF4444" .. msg .. "|r" .. links)
    Overlord:PrintRaidWarning(msg)
end

-- ============ Appel a la guilde (CG) ============
-- Le cor de la guilde : le meme avertissement de raid, pour les membres de sa guilde qui ont
-- Overlord, n'importe ou hors instance. Un seul message GUILD : le serveur ne le donne qu'a la
-- guilde et nomme lui-meme l'expediteur. Un appel toutes les 10 minutes pour toute la guilde
-- (recevoir un appel lance le delai, comme pour la faction : un seul heraut a la fois).
local GUILD_CALL = { COOLDOWN = 600, PER_SENDER = 600 }

local function GuildCallKey()
    if not (IsInGuild and IsInGuild()) then return nil end
    local guild = GetGuildInfo and GetGuildInfo("player")
    if type(guild) ~= "string" or guild == "" then return nil end
    return guild:lower()
end

function Overlord.Sync:GetGuildCallCooldownRemaining()
    local key = GuildCallKey()
    local saved = OverlordDB and OverlordDB.guildCallAt
    if not key or type(saved) ~= "table" then return 0 end
    local last = NormalizeFactionCallTimestamp(saved[key])
    if last <= 0 then return 0 end
    local now = FactionCallCooldownNow()
    -- A date beyond the delay itself (a clock set back) blocks nothing.
    if last > now + GUILD_CALL.COOLDOWN then return 0 end
    local rem = GUILD_CALL.COOLDOWN - (now - last)
    if rem <= 0 then return 0 end
    return math.min(rem, GUILD_CALL.COOLDOWN)
end

function Overlord.Sync:SetGuildCallCooldown(at)
    local key = GuildCallKey()
    if not key or not OverlordDB then return end
    -- Une ligne par guilde (les persos du compte partagent OverlordDB : le delai d'une guilde
    -- survit a l'appel d'un alt dans une autre) ; les lignes dont le delai est fini sont
    -- purgees a chaque ecriture, donc la table reste a quelques lignes.
    local now = FactionCallCooldownNow()
    local saved = type(OverlordDB.guildCallAt) == "table" and OverlordDB.guildCallAt or {}
    for k, v in pairs(saved) do
        local t = NormalizeFactionCallTimestamp(v)
        if t <= 0 or now - t >= GUILD_CALL.COOLDOWN or t > now + GUILD_CALL.COOLDOWN then saved[k] = nil end
    end
    saved[key] = tonumber(at) or now
    OverlordDB.guildCallAt = saved
    if Overlord.Button and Overlord.Button.Refresh then
        Overlord.Button:Refresh()
    end
end

-- <carte>:<point Overlord>:<x>:<y> ; la carte est un uiMapID, nomme par chaque client dans sa
-- langue, la position en pourcents entiers.
function Overlord.Sync:BuildGuildCallPayload()
    local mapID, x, y = CallerSpot()
    local zone = Overlord.Zones and Overlord.Zones.GetCurrentPlayerZone and Overlord.Zones:GetCurrentPlayerZone()
    local zoneId = (zone and type(zone.id) == "string") and zone.id or ""
    return mapID .. ":" .. zoneId .. ":" .. x .. ":" .. y .. ":j"
end

function Overlord.Sync:BroadcastGuildCall(payload)
    if type(payload) ~= "string" or payload == "" then return false end
    if Overlord.InstanceSuspended or IsInInstance() then return false end
    if not GuildCallKey() then return false end
    if self:GetGuildCallCooldownRemaining() > 0 then return false end
    if self:SendAddonChecked("CG:" .. payload, "GUILD") ~= true then return false end
    self:SetGuildCallCooldown(FactionCallCooldownNow())
    if Overlord.CallAnswer then Overlord.CallAnswer:NoteOwnCall("g") end
    return true
end

-- Lu seulement sur GUILD (Sync:OnAddonMessage) : l'expediteur est un membre de notre guilde.
-- Le lieu n'est fait que de ce que ce client connait (nom de carte du jeu, points Overlord,
-- deux nombres) : rien du texte recu n'est affiche tel quel.
function Overlord.Sync:OnReceiveGuildCall(payload, sender)
    if type(payload) ~= "string" or type(sender) ~= "string" or sender == "" then return end
    if Overlord.InstanceSuspended or IsInInstance() then return end
    if self:IsSenderLocalPlayer(sender) then return end
    -- Guild name not known yet (just after login): no delay could be kept, so nothing shown.
    if not GuildCallKey() then return end
    local p = self:GetPriv()
    if not p then return end
    p.cgRecvLast = p.cgRecvLast or {}
    local senderKey, now = sender:lower(), GetTime()
    local last = p.cgRecvLast[senderKey]
    if last and now - last < GUILD_CALL.PER_SENDER then return end
    if self:GetGuildCallCooldownRemaining() > 0 then return end
    p.cgRecvLast[senderKey] = now
    self:SetGuildCallCooldown(FactionCallCooldownNow())

    local mapField, zoneId, xField, yField, answers = strsplit(":", payload, 6)
    local mapName = ""
    local mapID = tonumber(mapField)
    if mapID and mapID > 0 and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, math.floor(mapID))
        if ok and type(info) == "table" and type(info.name) == "string" then mapName = info.name end
    end
    local pointName = ""
    if type(zoneId) == "string" and zoneId ~= "" then
        local z = Overlord.Zones and Overlord.Zones.GetZone and Overlord.Zones:GetZone(zoneId)
        if not z and Overlord.Fronts and Overlord.Fronts.GetZone then z = Overlord.Fronts:GetZone(zoneId) end
        pointName = (z and type(z.name) == "string") and z.name or ""
    end
    local place = mapName
    if pointName ~= "" and pointName ~= mapName then
        place = (mapName ~= "") and (pointName .. ", " .. mapName) or pointName
    end
    local x, y = tonumber(xField), tonumber(yField)
    if place ~= "" and mapName ~= "" and x and y and x > 0 and y > 0 and x <= 100 and y <= 100 then
        place = string.format("%s (%d, %d)", place, math.floor(x), math.floor(y))
    end
    local senderShort = sender:match("^([^%-]+)") or sender
    local msg
    if place ~= "" then
        msg = string.format(L.GUILD_CALL_RECEIVED, senderShort, place)
    else
        msg = string.format(L.GUILD_CALL_RECEIVED_GENERIC, senderShort)
    end
    local spot = mapName ~= "" and x and y and x > 0 and y > 0 and x <= 100 and y <= 100
    local links = answers == "j" and Overlord.CallAnswer and Overlord.CallAnswer:HornLinks("g", sender,
        spot and { mapID = math.floor(mapID), x = x, y = y } or { zoneId = zoneId }) or ""
    Overlord:PrintNotification("|cFFFFD100[Overlord]|r |cFFFF4444" .. msg .. "|r" .. links)
    Overlord:PrintRaidWarning(msg)
end

function Overlord.Sync:OnReceiveMining(payload, sender)
    if not payload or payload == "" then return end
    if not Overlord.Zones then return end

    local mineId, factionCode, shardField = strsplit(":", payload, 4)
    mineId = mineId and mineId:match("^%s*(.-)%s*$") or mineId
    if not mineId or mineId == "" then return end
    -- Only mines this addon knows: an invented id went straight into the chat line
    -- (escape codes included) and into a cooldown table never pruned.
    local mine = Overlord.Zones.GetMine and Overlord.Zones:GetMine(mineId)
    if not mine then return end

    local senderFaction = nil
    if factionCode == "A" then senderFaction = "Alliance"
    elseif factionCode == "H" then senderFaction = "Horde" end

    if not senderFaction or senderFaction == Overlord.PlayerFaction then return end
    -- 2.3.2: the player's zone by default, like capture alerts (hidden: no cooldown taken).
    if Overlord.ShouldShowPlaceAlert and not Overlord:ShouldShowPlaceAlert(mine.mapID, false, mine.mapIDs) then
        return
    end

    local p = self:GetPriv()
    if not p then return end
    local now = GetTime()
    if (p.mineAlertLast[mineId] or 0) + p.mineAlertCooldown > now then return end
    p.mineAlertLast[mineId] = now
    local mineName = mine.name or mineId
    -- 2.2.2: who mines and on which layer ("Darrow Hill (Name, layer #12)"). The name is the
    -- message's author (the relay's origin), shown short and without escape codes.
    local who = type(sender) == "string" and sender:sub(1, 5) ~= "BNet-" and sender:sub(1, 7) ~= "Bridge-"
        and sender:match("^([^%-]+)") or nil
    who = who and who:gsub("[|%c]", ""):sub(1, 24) or nil
    if who == "" or (who and who:find("#", 1, true)) then who = nil end
    local sid = type(shardField) == "string" and #shardField <= 9 and shardField:match("^%d+$") or nil
    local tag = ""
    if sid then
        -- 2.7.0 (Layers OL): the miner's mark by its code, as in a capture alert; nothing for a
        -- mark without a number.
        local shardMod = Overlord.Shard
        local code = shardMod and shardMod.DisplayCode and shardMod:DisplayCode(sid) or nil
        if code then
            local ours = shardMod.IsOurLayer and shardMod:IsOurLayer(sid)
            tag = string.format((L and ((ours and L.SHARD_ALERT_NAME_TAG_OURS) or L.SHARD_ALERT_NAME_TAG
                or L.SHARD_ALERT_TAG)) or ", layer #%s", code)
        end
    elseif who and self.GetShardAlertTagForPlayer then
        tag = self:GetShardAlertTagForPlayer(sender) or ""
    end
    if who then
        mineName = mineName .. " (" .. who .. tag .. ")"
    elseif tag ~= "" then
        mineName = mineName .. " (" .. (tag:gsub("^[%s,，]+", "")) .. ")"
    end
    local line = (senderFaction == "Horde" and L and L.ENEMY_MINING_HORDE)
        or (senderFaction == "Alliance" and L and L.ENEMY_MINING_ALLIANCE)
    if line then
        Overlord:PrintNotification(string.format("|cFFFF4444[Overlord]|r " .. line, mineName))
    end
end

-- ============ Filtre whisper hors-ligne (CHAT_MSG_SYSTEM) ============

local whisperOfflineFilterInstalled = false
local whisperOfflineFilterAttempts = 0

local WHISPER_FAIL_NEEDLES = {
    "ne joue actuellement",
    "no player named",
    "currently playing",
}

local function matchesLocalizedPlayerNotFound(msg)
    local fmt = _G and _G.ERR_CHAT_PLAYER_NOT_FOUND_S
    if type(fmt) ~= "string" or fmt == "" then return false end
    local a, b = fmt:find("%%[%d%$]*s")
    if not a then return false end
    local lowered = msg:lower()
    local prefix = fmt:sub(1, a - 1):lower()
    local suffix = fmt:sub(b + 1):lower()
    return (prefix == "" or lowered:find(prefix, 1, true) ~= nil)
        and (suffix == "" or lowered:find(suffix, 1, true) ~= nil)
end

-- (2.6.0: also the quotes of other languages, « » and " " and „ ": a Ukrainian line,
-- «Name», was not read, so the offline partner was never noted and was whispered for
-- minutes, one line every few seconds; report 2026-11-18. Paired quotes first: "ім'я"
-- holds a lone apostrophe. A field, not a local: this chunk is close to 200 locals.)
Overlord.Sync.QUOTE_PATTERNS = {
    "\194\171([^\194]+)\194\187",
    "\226\128\152([^\226\128\153]+)\226\128\153",
    "\226\128\156([^\226\128\157]+)\226\128\157",
    "\226\128\158([^\226]+)\226\128[\156\157]",
    "'([^']+)'",
    "\"([^\"]+)\"",
}
local function firstQuotedToken(msg)
    if not msg then return nil end
    for _, pat in ipairs(Overlord.Sync.QUOTE_PATTERNS) do
        local q = msg:match(pat)
        if q then return q:match("^%s*(.-)%s*$") or q end
    end
    return nil
end

local function hasAnyRecentAddonWhisper(maxAge)
    local p = Overlord.Sync and Overlord.Sync.GetPriv and Overlord.Sync:GetPriv()
    local newest = p and p.recentAddonWhisperTail
    return newest and GetTime() - (newest.timestamp or 0) <= maxAge or false
end

local function recentWhisperLooksLikeFailedTarget(quoted)
    local p = Overlord.Sync and Overlord.Sync.GetPriv and Overlord.Sync:GetPriv()
    local aliases = p and p.recentAddonWhisperAliases
    if not aliases then return false end
    local now = GetTime()
    local ql = quoted:lower()
    local qb = ql:match("^([^%-]+)") or ql
    local seenAt = math.max(tonumber(aliases[ql]) or 0, tonumber(aliases[qb]) or 0)
    -- 1.3.6: 120 s (was 18 s). Live, an error for a relay whisper still slipped through.
    return seenAt > 0 and now - seenAt <= 120
end

local function SuppressAddonWhisperOfflineSystem(_, _, msg)
    -- No addon whisper is ever sent in an instance, and there chat text can be a
    -- 12.x secret value that addon code must not read: leave every line alone.
    if Overlord.InstanceSuspended then return false end
    if issecretvalue and issecretvalue(msg) then return false end
    if not msg or type(msg) ~= "string" then return false end
    local lowered = msg:lower()
    local hit = matchesLocalizedPlayerNotFound(msg)
    for _, needle in ipairs(WHISPER_FAIL_NEEDLES) do
        if lowered:find(needle, 1, true) then
            hit = true
            break
        end
    end
    local quoted = firstQuotedToken(msg)
    -- 2.6.0: a line in a language the game's string does not give (a translation addon
    -- rewrites it before us): a system line naming, between quotes and with no link, a
    -- player we whispered in the last two minutes is that whisper's failure.
    if not hit and not (quoted and not msg:find("|H", 1, true)
        and recentWhisperLooksLikeFailedTarget(quoted)) then
        return false
    end
    if quoted and recentWhisperLooksLikeFailedTarget(quoted) then
        local directory = Overlord.ChannelDirectory
        if directory and directory.NoteUnreachable then pcall(directory.NoteUnreachable, directory, quoted) end
        local answer = Overlord.CallAnswer
        if answer and answer.ask then pcall(answer.NoteOffline, answer, quoted) end
        return true
    end
    -- (2.3.0: a real name we did not whisper is the player's own /w: always shown. The mesh
    -- whispers every few seconds, so the window below hid every offline error of the session.)
    if quoted then
        -- (Forever names hold a space, "First Last": letters and spaces, a realm after "-".)
        local bare = quoted:gsub("%-", ""):gsub(" ", "")
        if bare ~= "" and not bare:find("[%p%d%c]") then return false end
    end
    -- Rafale /ov sync : masque aussi les cibles corrompues (ex. bruit API Club ')g]').
    return hasAnyRecentAddonWhisper(8)
end

-- 2.2.2: the game's notices about our channel and our pads ("left channel", "not allowed"
-- while the server refuses it). The default chat never shows them (the channel sits in no
-- chat window); chat addons that show every channel notice (reported with Chattynator) printed
-- a pair every minute. Hidden for any chat that goes through the game's message filters.
-- (Methods, not locals: this chunk is close to 200 locals. A protected value is never read.)
function Overlord.Sync.SuppressSeatChannelNotice(_, _, text, _, _, channelName, _, _, _, _, baseName)
    -- (2.5.4: removed in an instance, RemoveChatFilters; where the game cannot remove a filter,
    -- nothing is read there.)
    if Overlord.InstanceSuspended then return false end
    local sync = Overlord.Sync
    if not (issecretvalue and issecretvalue(baseName)) and baseName ~= nil and sync:IsOwnSeatChannel(baseName) then
        return true
    end
    if type(channelName) ~= "string" or (issecretvalue and issecretvalue(channelName))
        or (canaccessvalue and not canaccessvalue(channelName)) then return false end
    local bare = channelName:match("^%d+%.%s*(.+)$") or channelName
    return sync:IsOwnSeatChannel(bare)
end

-- 2.5.4: in an instance none of our chat filters stays installed. A filter that reads nothing
-- is still a function of ours the game calls while it handles a chat line: from there on its
-- own handling of that line runs "tainted by Overlord", and in a battleground its grouping of
-- the "... joined the battle" lines then fails on every line of the window ("attempted to
-- iterate a table that cannot be accessed while tainted", thousands of times; report
-- 2026-11-16). Taken out on the way in (Sync:Suspend), put back on the way out (Sync:Resume);
-- a login or a /reload inside an instance installs nothing until the way out.
-- Second result: true when only the game says "instance" (a login inside one before our own
-- suspension, or a way out the game has not finished): worth asking again in a moment.
function Overlord.Sync:ChatFiltersAllowed()
    if Overlord.InstanceSuspended then return false, false end
    if type(IsInInstance) == "function" then
        local ok, inside = pcall(IsInInstance)
        if ok and inside then return false, true end
    end
    return true
end

function Overlord.Sync:RemoveChatFilters()
    whisperOfflineFilterAttempts = 0
    local remove = ChatFrameUtil and ChatFrameUtil.RemoveMessageEventFilter
    if type(remove) ~= "function" then remove = ChatFrame_RemoveMessageEventFilter end
    if type(remove) ~= "function" then return false end
    if whisperOfflineFilterInstalled then
        pcall(remove, "CHAT_MSG_SYSTEM", SuppressAddonWhisperOfflineSystem)
        whisperOfflineFilterInstalled = false
    end
    -- (Both, whatever our flag says: it is set only when both were installed, and one of the
    -- two installed alone would stay.)
    pcall(remove, "CHAT_MSG_CHANNEL_NOTICE", self.SuppressSeatChannelNotice)
    pcall(remove, "CHAT_MSG_CHANNEL_NOTICE_USER", self.SuppressSeatChannelNotice)
    self._seatNoticeFilter = nil
    return true
end

-- Our own suspension, or the game already saying "instance" before it (the moments between the
-- two): the timers of the channel join stop on either.
function Overlord.Sync:InsideInstance()
    return not self:ChatFiltersAllowed()
end

function Overlord.Sync:InstallSeatNoticeFilter()
    if self._seatNoticeFilter then return true end
    if not self:ChatFiltersAllowed() then return false end
    local add = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter
    if type(add) ~= "function" then add = ChatFrame_AddMessageEventFilter end
    if type(add) ~= "function" then return false end
    local ok = pcall(add, "CHAT_MSG_CHANNEL_NOTICE", self.SuppressSeatChannelNotice)
    ok = pcall(add, "CHAT_MSG_CHANNEL_NOTICE_USER", self.SuppressSeatChannelNotice) and ok
    self._seatNoticeFilter = ok or nil
    return ok
end

function Overlord.Sync:InstallWhisperOfflineChatFilter()
    -- (2.5.4: never inside an instance; Sync:Resume calls this again on the way out.)
    local allowed, askAgain = self:ChatFiltersAllowed()
    if not allowed and not askAgain then return end
    if allowed then self:InstallSeatNoticeFilter() end
    if whisperOfflineFilterInstalled then return end
    local ok = false
    -- (Not allowed yet: nothing is installed, the bounded retry below asks again.)
    -- Current clients expose the filter on ChatFrameUtil; the old global is
    -- optional. Keep the legacy path for clients with the earlier chat API.
    local add = allowed and ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter
    if type(add) == "function" then
        ok = select(1, pcall(add, "CHAT_MSG_SYSTEM", SuppressAddonWhisperOfflineSystem))
    end
    if allowed and not ok and type(ChatFrame_AddMessageEventFilter) == "function" then
        ok = select(1, pcall(ChatFrame_AddMessageEventFilter,
            "CHAT_MSG_SYSTEM", SuppressAddonWhisperOfflineSystem))
    end
    if allowed and not ok and type(Chat_AddMessageEventFilter) == "function" then
        ok = select(1, pcall(Chat_AddMessageEventFilter, SuppressAddonWhisperOfflineSystem))
    end
    if ok then
        whisperOfflineFilterInstalled = true
    elseif whisperOfflineFilterAttempts < 6 then
        whisperOfflineFilterAttempts = whisperOfflineFilterAttempts + 1
        C_Timer.After(5, function()
            if Overlord.Sync and Overlord.Sync.InstallWhisperOfflineChatFilter then
                Overlord.Sync:InstallWhisperOfflineChatFilter()
            end
        end)
    end
end

-- ============ Anti-spoof : detection de captures fantomes (ZS) ============

local BoundSecurityEvidenceTable, ReleaseSecurityEvidenceKey, PruneSecurityEvidenceTable
local senderBroadcastHistory = {}
local spoofBlacklist = {}
local ANTISPOOF_WINDOW = 30
local ANTISPOOF_ACTIVE_THRESHOLD = 6
local ANTISPOOF_RECENT = 8
local ANTISPOOF_MIN_ACTIVE_ZONES = 3
local ANTISPOOF_BLACKLIST_DURATION = 300
local spoofDetectedNotified = {}

local function ZsSenderMatchesCapturer(sender, capturerName)
    if not capturerName or capturerName == "" then return true end
    if not sender or sender == "" then return false end
    if sender == capturerName then return true end
    local sync = Overlord.Sync
    if sync and sync.CaptureContributorMatchesSender
        and sync:CaptureContributorMatchesSender(capturerName, sender) then
        return true
    end
    if sync and sync.GetCaptureContributorDedupKey then
        local senderKey = sync:GetCaptureContributorDedupKey(sender)
        local capturerKey = sync:GetCaptureContributorDedupKey(capturerName)
        return senderKey and capturerKey and senderKey == capturerKey
    end
    return false
end

local function AntiSpoofCleanSender(sender)
    local now = GetTime()
    local h = senderBroadcastHistory[sender]
    if not h then return end
    for zid, d in pairs(h) do
        if now - d.lastSeen > ANTISPOOF_WINDOW then
            h[zid] = nil
        end
    end
end

local function AntiSpoofRevertZones(sender)
    local reverted = 0
    for _, zone in ipairs(Overlord.ZoneDatabase) do
        if zone.status == "in_progress" and zone.lastZSSender == sender then
            -- Le bail connait exactement l'etat confirme precedent. Le restaurer
            -- localement evite l'ancien rewrite available/captured + SaveState.
            if Overlord.CaptureLease and Overlord.CaptureLease.ExpireRemote
                and Overlord.CaptureLease:ExpireRemote(zone, "anti_spoof") then
                reverted = reverted + 1
            else
                zone.lastZSSender = nil
            end
        end
    end
    return reverted
end

-- Un snapshot ZA pagine est une seule unite logique : chaque destinataire doit
-- recevoir toutes ses pages, dans le meme ordre. Selectionner les membres page
-- par page faisait tourner le curseur et produisait des lots impossibles a
-- reassembler des qu'il y avait plus de membres que la limite d'un broadcast.
-- Pages ZA d'un snapshot : une diffusion relais par page.
function Overlord.Sync:BroadcastZoneSnapshotPages(pages)
    local sent = 0
    for _, page in ipairs(type(pages) == "table" and pages or {}) do
        sent = sent + BroadcastViaBeta("ZA", page)
    end
    return sent
end

-- Petit fan-out synchrone reserve aux releases de bail juste avant un loading.
-- La file normale utilise C_Timer.After et peut etre suspendue avant son premier
-- item ; quelques whispers immediats donnent au ZR une vraie voie cross-faction.
-- Release de bail juste avant un chargement : envoi relais immediat (budget respecte).
function Overlord.Sync:SendReleaseImmediate(msgType, payload)
    local net = Overlord.Relay
    if msgType ~= "ZR" or not net then return 0 end
    return net:Send(msgType, payload, nil, true) and 1 or 0
end

function Overlord.Sync:AntiSpoofCheck(sender, zoneId, capturerName)
    if not sender or sender == "" then return false end
    local now = GetTime()

    local bl = spoofBlacklist[sender]
    if bl then
        if now < bl then
            BoundSecurityEvidenceTable(spoofBlacklist, 500, sender)
            return true
        end
        ReleaseSecurityEvidenceKey(spoofBlacklist, sender)
    end

    -- Un ZS relaye par SR/communaute peut porter le capteur officiel d'un autre joueur.
    -- Il ne doit pas compter comme une capture simultanee du relais lui-meme.
    -- La blacklist existante reste appliquee avant cette exemption.
    if not ZsSenderMatchesCapturer(sender, capturerName) then return false end
    -- Origine relayee : nom potentiellement usurpe, ne jamais l'accumuler vers une quarantaine.
    if self:IsUnauthenticatedRelayOrigin(sender) then return false end

    BoundSecurityEvidenceTable(senderBroadcastHistory, 500, sender)
    if not senderBroadcastHistory[sender] then
        senderBroadcastHistory[sender] = {}
    end
    AntiSpoofCleanSender(sender)

    local h = senderBroadcastHistory[sender]
    local d = h[zoneId]
    if not d then
        h[zoneId] = { count = 1, firstSeen = now, lastSeen = now }
    else
        d.count = d.count + 1
        d.lastSeen = now
    end

    local activeZones = 0
    for _, data in pairs(h) do
        if data.count >= ANTISPOOF_ACTIVE_THRESHOLD
            and (now - data.lastSeen) < ANTISPOOF_RECENT then
            activeZones = activeZones + 1
        end
    end

    if activeZones >= ANTISPOOF_MIN_ACTIVE_ZONES then
        BoundSecurityEvidenceTable(spoofBlacklist, 500, sender)
        spoofBlacklist[sender] = now + ANTISPOOF_BLACKLIST_DURATION
        AntiSpoofRevertZones(sender)
        local senderShort = tostring(sender):match("^(.-)%-") or tostring(sender)
        local notifiedUntil = tonumber(spoofDetectedNotified[sender]) or 0
        if now >= notifiedUntil then
            BoundSecurityEvidenceTable(spoofDetectedNotified, 500, sender)
            spoofDetectedNotified[sender] = now + ANTISPOOF_BLACKLIST_DURATION
            Overlord:PrintNotification("|cFFFF4444[Overlord]|r " .. string.format(L.SPOOF_DETECTED, senderShort))
        end
        return true
    end

    return false
end

local function AntiSpoofPeriodicCleanup()
    PruneSecurityEvidenceTable(senderBroadcastHistory, ANTISPOOF_WINDOW, 32)
    PruneSecurityEvidenceTable(spoofBlacklist, ANTISPOOF_BLACKLIST_DURATION, 32)
    PruneSecurityEvidenceTable(spoofDetectedNotified, ANTISPOOF_BLACKLIST_DURATION, 32)
end

C_Timer.NewTicker(60, function()
    if Overlord.InstanceSuspended then return end
    AntiSpoofPeriodicCleanup()
end)


-- ==================== Sync Passive (hors instance) ====================
-- Ticker lent (2 min) : SR canal + scan communaute + rattrapages hors front.
-- Les snapshots ZA tous fronts passent par ScheduleControlledZoneSnapshot (election +
-- cooldown) pour eviter les rafales 40 joueurs sans laisser les observateurs attendre
-- plusieurs minutes.
local passiveSyncTicker = nil
local PASSIVE_SYNC_INTERVAL = 120

function Overlord.Sync:StartPassiveSync()
    self:StopPassiveSync()
    self._passiveSyncToken = (self._passiveSyncToken or 0) + 1
    local token = self._passiveSyncToken
    local function runPassiveSync()
        if token ~= Overlord.Sync._passiveSyncToken then return end
        if not Overlord.IsInitialized or Overlord.InstanceSuspended then return end
        -- Une seule decision d'echantillonnage gouverne le bundle local. Ce n'est pas
        -- une election universelle : plusieurs royaumes peuvent choisir un diffuseur,
        -- mais les clients refuses s'arretent avant tout SR.
        local passiveBroadcaster = self.ShouldRunPassiveStateBundle
            and self:ShouldRunPassiveStateBundle()
        if not passiveBroadcaster then return end
        -- En front actif, l'election territoriale de Sync.lua couvre deja la SR.
        -- Garder ici uniquement les heartbeats held/outpost evite une seconde vague SR
        -- complete toutes les deux minutes.
        if not Overlord.InActiveFront then
            local skipDuplicateSr = Overlord.UI and Overlord.UI.IsSpectatorSyncActive
                and Overlord.UI:IsSpectatorSyncActive()
            if not skipDuplicateSr and self.SendToChannel then
                -- Rattrapage lent mais important : ne pas le laisser tomber sur budget canal sature.
                self:SendToChannel("SR", self:GetSRPayload("T"), true)
            end
            if self.ScheduleControlledZoneSnapshot then
                self:ScheduleControlledZoneSnapshot("passive", {
                    cooldown = 90,
                    electionPct = 100,
                    jitterMin = 1.0,
                    jitterMax = 5.0,
                })
            end
        end
        if self.BroadcastHeldOutpostStates then
            self:BroadcastHeldOutpostStates()
        end
    end

    C_Timer.After(math.random(10, 45), function()
        if token ~= Overlord.Sync._passiveSyncToken then return end
        runPassiveSync()
        passiveSyncTicker = C_Timer.NewTicker(PASSIVE_SYNC_INTERVAL, runPassiveSync)
    end)
end

function Overlord.Sync:StopPassiveSync()
    self._passiveSyncToken = (self._passiveSyncToken or 0) + 1
    if passiveSyncTicker then
        passiveSyncTicker:Cancel()
        passiveSyncTicker = nil
    end
end

-- ============ Anti-triche : injection de kills (K / LK / EK) ============
-- Le canal addon WoW n'est pas authentifie : un client modifie peut forger des K
-- pour autrui ou diffuser un faux classement via LK (totaux 9999, etc.). On compte
-- les lignes de kills aberrantes par expediteur dans une fenetre ; au-dela d'un seuil,
-- l'expediteur est mis en quarantaine silencieuse et ses messages kills sont ignores un moment.
local killSpoofCounts = {}        -- sender -> { count, firstSeen, lastSeen }
local killSpoofBlacklist = {}     -- sender -> expiration (GetTime)
local KILLSPOOF_WINDOW = 30
local KILLSPOOF_THRESHOLD = 5
local KILLSPOOF_BLACKLIST_DURATION = 300
-- Plafond plausible d'un total de kills sur une campagne hebdo : au-dela on REFUSE la
-- valeur (pas de clamp, qui figeait les injections au plafond). 10000 depuis 1.1.11 :
-- des joueurs honnetes depassaient 5000 en fin de semaine (6017) et disparaissaient
-- alors de toute la synchro. 15000 depuis 1.4.2 : sur la beta (niveau 30 maximum)
-- des honnetes approchent 6000 des le dimanche, 10000 avant le reset devenait
-- possible. Ce seuil ne change ni le nombre de lignes du classement, ni les
-- budgets/cadences de synchronisation.
local PLAUSIBLE_KILL_CEILING = 15000
-- Expose le plafond pour la defense en profondeur cote Leaderboard et Sync.
Overlord.PLAUSIBLE_SYNC_KILL_CEILING = PLAUSIBLE_KILL_CEILING
-- Forever : tous les niveaux participent. Le champ K/LK reste valide et
-- obligatoire, sans exiger le niveau maximum du client Retail ou de la beta.

-- Incident OL2 (2026-07-15) : cette ligne a injecte 480 kills. Depuis 1.7.5 la liste
-- compare l'identite canonique "prenom nom" (toute autre graphie est refusee avant),
-- ce qui permet une purge deterministe sur chaque SavedVariables deja contaminee.
local BLOCKED_KILL_CONTRIBUTOR_BASES = {
    sfvsafqw = true,
    -- 2026-10-09 : ligne injectee une seconde fois (deja retiree le 2026-09-22),
    -- refusee desormais sur toutes les campagnes.
    ["asmon gold"] = true,
    -- 2026-09-29 : niveau 14 a 5000 VH quelques heures apres le reset (retire cette
    -- semaine-la), refuse desormais sur toutes les campagnes.
    ["ender zero"] = true,
}

-- Moderation d'un classement hebdomadaire precis (campaignId -> base-names). Un ancien
-- pair peut encore relayer son total maximal : la ligne reste refusee jusqu'au reset
-- suivant, puis le nom peut de nouveau etre credite normalement.
-- (La ligne retiree le 2026-09-22 avec celle-ci est refusee en permanence plus haut.)
local CAMPAIGN_KILL_ROW_REMOVALS = {
    [20260922] = {
        ["roxymigurdia greyrat"] = true,
    },
    -- 2026-10-06 : Empire Sucks (1088 VH injectes via un indice de guilde puis un LK
    -- diffuses sur le canal, guilde "EMPIRE HACKS").
    [20261006] = {
        ["empire sucks"] = true,
    },
    -- 2026-12-14 : total d'une autre semaine recredite apres un changement d'ordinateur (le
    -- joueur le confirme). Cette semaine seulement : il revient au reset.
    [20261209] = {
        ["makaren pro"] = true,
    },
}

-- The running campaign, as its rows are filed.
local function RunningCampaignId()
    local campaignId = OverlordDB and tonumber(OverlordDB.campaignId)
    if not campaignId and Overlord.TimestampToCampaignId
        and Overlord.GetCurrentCampaignStartTs then
        campaignId = Overlord:TimestampToCampaignId(Overlord:GetCurrentCampaignStartTs())
    end
    return campaignId
end

-- The names set aside for the running week, as a row writes them ("Prenom Nom"), or nil.
function Overlord.Sync:CampaignRemovedNames()
    local campaignId = RunningCampaignId()
    local removed = campaignId and CAMPAIGN_KILL_ROW_REMOVALS[campaignId]
    if not removed then return nil end
    local names = {}
    for name in pairs(removed) do
        names[#names + 1] = name:gsub("%a+", function(word) return word:sub(1, 1):upper() .. word:sub(2) end)
    end
    return names
end

function Overlord.Sync:IsDeniedKillContributor(playerName)
    if type(playerName) ~= "string" or playerName == "" then return false end
    local normalized = self.NormalizeContributorFullName
        and self:NormalizeContributorFullName(playerName) or playerName
    if type(normalized) ~= "string" or normalized == "" then return false end
    -- 1.7.5 : une ligne porte le nom canonique ("Prenom Nom", un seul espace, sans
    -- suffixe). "Prenom  Nom" ou "Prenom Nom-x" designaient le meme joueur sous une
    -- autre cle et echappaient a la liste ci-dessous. Regle pure, la meme partout ;
    -- le nettoyage v10 retire les copies deja sauvegardees.
    local canonical = self.CanonicalForeverName and self:CanonicalForeverName(normalized)
    if canonical ~= normalized then return true end
    -- A name no character can have ("EMPIRE SUCKS", invisible or mixed-script letters)
    -- is never a ladder row, on every client alike.
    if self.HasForeverNameCase and not self:HasForeverNameCase(normalized) then return true end
    local lowerBase = normalized:lower()
    if BLOCKED_KILL_CONTRIBUTOR_BASES[lowerBase] == true then return true end
    local campaignId = RunningCampaignId()
    local removed = campaignId and CAMPAIGN_KILL_ROW_REMOVALS[campaignId]
    return removed ~= nil and removed[lowerBase] == true
end

-- 1.7.5 : 60 au plus (plafond Classic de Forever ; la beta s'arrete a 30). Les lignes
-- forgees annoncaient le niveau 90. Seule valeur a relever si Forever monte un jour
-- au-dela de 60 (reseau, avertissement /ov network et nettoyage v10 la lisent).
Overlord.Sync.MAX_LADDER_LEVEL = 60
function Overlord.Sync:IsEligibleKillContributorLevel(level)
    level = tonumber(level)
    return level ~= nil and level >= 1 and level <= self.MAX_LADDER_LEVEL and level == math.floor(level)
end

-- 1.7.5 : une ligne de classement porte toujours une classe : le K du joueur envoie
-- UnitClass("player") et les pages la recopient. Une ligne sans classe (nom gris) ne
-- vient que d'un client modifie ; elle est refusee partout de la meme facon.
function Overlord.Sync:IsLadderRowClass(class)
    return type(class) == "string" and class ~= "" and class ~= "UNKNOWN"
        and self:IsValidCaptureClassToken(class) == true
end

-- K wire (9.7.3+) :
-- name:zoneId:totalKills:class:faction:epoch:guild:locale:guildAt:BbucketEpoch:level
-- La race vient en priorite du cache Communaute et, a defaut, du message LR dedie.
-- Le parseur accepte encore le K 9.7.2 a 13 champs pour la compatibilite descendante.
-- Les deux derniers champs sont volontairement obligatoires pour toute mutation de score.
-- BbucketEpoch atteste
-- l'epoch reel du bucket SavedVariables, distinct de l'epoch calendrier recalcule au moment
-- d'envoyer. Un client qui a manque son wipe ne peut ainsi plus re-etiqueter son ancien total
-- avec la nouvelle campagne. Les anciens formats restent parsables pour compatibilite du code,
-- mais Sync.lua les refuse avant toute mutation/vote faute de jeton BbucketEpoch.
-- LR wire : name:raceFile:raceSex:epoch (meta race compacte, hors LK)
-- Limite SendAddonMessage 255 octets (PREFIX + "K:" inclus cote receveur).
local MAX_KILL_PAYLOAD_BYTES = 250
local MAX_LR_PAYLOAD_BYTES = 120

local VALID_RACE_FILE = {
    Human = true, Dwarf = true, NightElf = true, Gnome = true, Draenei = true,
    Worgen = true, Orc = true, Scourge = true, Tauren = true, Troll = true,
    BloodElf = true, Goblin = true, Pandaren = true, Nightborne = true,
    HighmountainTauren = true, VoidElf = true, LightforgedDraenei = true,
    ZandalariTroll = true, KulTiran = true, DarkIronDwarf = true, Vulpera = true,
    MagharOrc = true, Mechagnome = true, Dracthyr = true, Earthen = true,
    EarthenDwarf = true, Haranir = true, Harronir = true, Haronir = true,
    -- Forever's ninth race, in both factions (1.8.1: it was missing, so ~16 % of the
    -- ranking had no race anywhere: own row, K, LR, pages, display).
    Skyborne = true,
}

-- Alias orthographiques / typos joueurs (Haronir) vers le clientFileString canonique.
local RACE_FILE_ALIASES = {
    Harronir = "Haranir",
    Haronir = "Haranir",
    haranir = "Haranir",
    harronir = "Haranir",
    haronir = "Haranir",
}

local function normalizeRaceSexCode(sex)
    sex = math.floor(tonumber(sex) or 0)
    if sex == 2 or sex == 3 then return sex end
    return 0
end

function Overlord.Sync:NormalizeRaceFileToken(race)
    if not race or race == "" then return nil end
    race = race:match("^%s*(.-)%s*$") or race
    if race == "" then return nil end
    race = RACE_FILE_ALIASES[race] or race
    if not VALID_RACE_FILE[race] then
        -- Match insensible a la casse sur la table connue (GUID / commu parfois en camelCase).
        local lower = race:lower()
        for token in pairs(VALID_RACE_FILE) do
            if token:lower() == lower then
                race = token
                break
            end
        end
    end
    race = RACE_FILE_ALIASES[race] or race
    -- Skyborne: race ids 95 (High Order, Alliance) and 96 (Windshaper, Horde) share
    -- the file token "Skyborne"; any other spelling containing it is that race too.
    if not VALID_RACE_FILE[race] and race:lower():find("skyborne", 1, true) then race = "Skyborne" end
    if race == "" or not VALID_RACE_FILE[race] then return nil end
    return race
end

-- Race field of a v7 ranking page row (LK): one letter for the Classic races, the
-- file token otherwise, then the sex digit ("o2" = male orc). Fixed letters: they
-- are part of the wire format (bucket digests leave the race out).
do
    local RACE_WIRE_LETTER = { Human = "h", Dwarf = "d", NightElf = "n", Gnome = "g",
        Orc = "o", Scourge = "u", Tauren = "t", Troll = "r" }
    local RACE_WIRE_FILE = {}
    for race, letter in pairs(RACE_WIRE_LETTER) do RACE_WIRE_FILE[letter] = race end

    function Overlord.Sync:EncodeRaceWireField(raceFile, raceSex)
        local race = self:NormalizeRaceFileToken(raceFile)
        if not race or not race:match("^[A-Za-z]+$") then return nil end
        return (RACE_WIRE_LETTER[race] or race) .. tostring(normalizeRaceSexCode(raceSex))
    end

    function Overlord.Sync:DecodeRaceWireField(field)
        if type(field) ~= "string" or #field > 41 then return nil end
        local token, sex = field:match("^([A-Za-z]+)([023])$")
        if not token then return nil end
        local race = #token == 1 and RACE_WIRE_FILE[token] or self:NormalizeRaceFileToken(token)
        if not race then return nil end
        return race, tonumber(sex)
    end
end
local MAX_KILL_PAYLOAD_GUILD_LEN = 24

local function normalizeKillPayloadGuildAt(ts)
    ts = math.floor(tonumber(ts) or 0)
    -- "nan" et "inf" passent tonumber : jamais une date.
    if ts ~= ts or ts < 0 or ts == math.huge then return 0 end
    return ts
end

local function sanitizeKillPayloadGuild(guild)
    if type(guild) ~= "string" or guild == "" then return "" end
    guild = (guild:gsub("[|=:,]", ""):match("^%s*(.-)%s*$") or "")
    if guild == "" then return "" end
    if #guild > MAX_KILL_PAYLOAD_GUILD_LEN then
        guild = guild:sub(1, MAX_KILL_PAYLOAD_GUILD_LEN)
    end
    return guild
end

local function looksLikeSyncLocaleTag(s)
    if not s or s == "" then return false end
    return s:match("^[a-z][a-z][a-z]?[a-z]?[a-z]?$") ~= nil
end

local function buildLeaderboardBucketEpochToken(epoch)
    epoch = math.floor(tonumber(epoch) or 0)
    if epoch <= 0 then return nil end
    return "B" .. tostring(epoch)
end

-- Parse un payload K (retro-compat ; bucketEpoch + niveau obligatoires pour le score moderne).
function Overlord.Sync:ParseKillPayload(payload)
    if not payload or payload == "" then return nil end
    local name, zoneId, kills, class, faction, epochStr, field7, field8, field9,
        field10, field11, field12, field13 = strsplit(":", payload, 13)
    if not name or name == "" then return nil end
    local guild, locTag = "", ""
    if field8 and field8 ~= "" then
        if field8 == "-" then
            guild = sanitizeKillPayloadGuild(field7 or "")
            locTag = ""
        else
            guild = sanitizeKillPayloadGuild(field7 or "")
            locTag = field8
        end
    elseif field7 and field7 ~= "" then
        if looksLikeSyncLocaleTag(field7) then
            locTag = field7
        end
    end
    local guildAt = normalizeKillPayloadGuildAt(field9)
    local race, raceSex = "", 0
    local bucketEpochToken, levelToken
    if field12 ~= nil then
        -- K 9.7.2 : race et sexe etaient encore repetes dans chaque score.
        race = self:NormalizeRaceFileToken(field10) or ""
        raceSex = normalizeRaceSexCode(field11)
        bucketEpochToken = field12
        levelToken = field13
    else
        -- K 9.7.3+ : race fournie par la Communaute ou le fallback LR.
        bucketEpochToken = field10
        levelToken = field11
    end
    return name, zoneId, kills, class, faction, epochStr, guild, locTag, guildAt,
        race, raceSex, bucketEpochToken, levelToken
end

function Overlord.Sync:ParseLeaderboardRacePayload(payload)
    if not payload or payload == "" then return nil end
    local name, raceField, raceSexField, epochStr, observedAtStr = strsplit(":", payload, 5)
    if not name or name == "" then return nil end
    local race = self:NormalizeRaceFileToken(raceField)
    if not race then return nil end
    local observedAt = math.floor(tonumber(observedAtStr) or 0)
    return name, race, normalizeRaceSexCode(raceSexField), epochStr, observedAt
end

function Overlord.Sync:BuildLeaderboardRacePayload(playerName, raceFile, raceSex, epoch, observedAt)
    playerName = tostring(playerName or "")
    raceFile = self:NormalizeRaceFileToken(raceFile) or ""
    epoch = tostring(epoch or "0")
    if playerName == "" or raceFile == "" then return nil end
    local sex = normalizeRaceSexCode(raceSex)
    observedAt = math.floor(tonumber(observedAt) or 0)
    local payload = string.format(
        "%s:%s:%d:%s:%d", playerName, raceFile, sex, epoch, observedAt)
    if #payload > MAX_LR_PAYLOAD_BYTES then return nil end
    return payload
end

function Overlord.Sync:BuildKillBroadcastPayload(playerName, zoneId, totalKills, class, faction,
    epoch, guild, locale, guildAt, bucketEpoch, playerLevel, raceFile, raceSex)
    playerName = tostring(playerName or "")
    zoneId = tostring(zoneId or "")
    totalKills = tostring(totalKills or "0")
    class = tostring(class or "")
    faction = tostring(faction or "")
    epoch = tostring(epoch or "0")
    guild = sanitizeKillPayloadGuild(guild or "")
    locale = tostring(locale or "")
    guildAt = normalizeKillPayloadGuildAt(guildAt)
    local bucketEpochToken = buildLeaderboardBucketEpochToken(bucketEpoch)
    playerLevel = math.floor(tonumber(playerLevel) or 0)
    if playerName == "" or not bucketEpochToken
        or not self:IsEligibleKillContributorLevel(playerLevel) then return nil end
    local function pack(g, loc, ga)
        return string.format("%s:%s:%s:%s:%s:%s:%s:%s:%d:%s:%d",
            playerName, zoneId, totalKills, class, faction, epoch, g or "", loc or "",
            normalizeKillPayloadGuildAt(ga), bucketEpochToken, playerLevel)
    end
    -- Optional race + sex (13-field K, the 9.7.2 layout every client still parses):
    -- the owner's own race, sent now and then by the caller so that players who
    -- missed the weekly race beacon learn it from a kill, at ~10 bytes. Dropped
    -- first if the payload is too long.
    local raceToken = raceFile and self.NormalizeRaceFileToken and self:NormalizeRaceFileToken(raceFile)
    if raceToken and not raceToken:find(":", 1, true) then
        local sexCode = math.floor(tonumber(raceSex) or 0)
        if sexCode ~= 2 and sexCode ~= 3 then sexCode = 0 end
        local withRace = string.format("%s:%s:%s:%s:%s:%s:%s:%s:%d:%s:%d:%s:%d",
            playerName, zoneId, totalKills, class, faction, epoch, guild or "", locale or "",
            normalizeKillPayloadGuildAt(guildAt), raceToken, sexCode, bucketEpochToken, playerLevel)
        if #withRace <= MAX_KILL_PAYLOAD_BYTES then return withRace end
    end
    local payload = pack(guild, locale, guildAt)
    if #payload <= MAX_KILL_PAYLOAD_BYTES then return payload end
    payload = pack(guild, "", guildAt)
    if #payload <= MAX_KILL_PAYLOAD_BYTES then return payload end
    -- Payload trop long : retirer la classe, conserver la guilde autoritaire.
    class = ""
    payload = pack(guild, "", guildAt)
    if #payload <= MAX_KILL_PAYLOAD_BYTES then return payload end
    guild = ""
    payload = pack("", "", 0)
    if #payload <= MAX_KILL_PAYLOAD_BYTES then return payload end
    return nil
end

function Overlord.Sync:KillAntiSpoofIsBlacklisted(sender)
    if not sender or sender == "" then return false end
    local exp = killSpoofBlacklist[sender]
    if not exp then return false end
    if GetTime() < exp then
        BoundSecurityEvidenceTable(killSpoofBlacklist, 500, sender)
        return true
    end
    ReleaseSecurityEvidenceKey(killSpoofBlacklist, sender)
    return false
end

-- Enregistre une forge directe de kills (ex. K qui credite un autre joueur). Les valeurs
-- trop hautes heritees d'anciens clients sont refusees ailleurs sans punir l'expediteur.
-- Retourne true si l'expediteur vient d'etre mis en quarantaine.
function Overlord.Sync:KillAntiSpoofRecord(sender)
    if not sender or sender == "" then return false end
    local now = GetTime()
    BoundSecurityEvidenceTable(killSpoofCounts, 500, sender)
    local d = killSpoofCounts[sender]
    if not d or (now - (d.firstSeen or now)) > KILLSPOOF_WINDOW then
        d = { count = 0, firstSeen = now, lastSeen = now }
        killSpoofCounts[sender] = d
    end
    d.count = d.count + 1
    d.lastSeen = now
    if d.count >= KILLSPOOF_THRESHOLD then
        BoundSecurityEvidenceTable(killSpoofBlacklist, 500, sender)
        killSpoofBlacklist[sender] = now + KILLSPOOF_BLACKLIST_DURATION
        return true
    end
    return false
end

-- Origine Relay a plus d'un saut : nom ecrit par la passerelle, pas par WoW.
-- Faille exploitee jusqu'en 1.0.18 : path = "Victime,Forgeur" faisait passer un K
-- forge pour un K proprietaire (ex. Asmon Gold 4999). Aucun score ni credit ne
-- doit en dependre ; l'etat de carte reste relaye normalement.
function Overlord.Sync:IsUnauthenticatedRelayOrigin(sender)
    local net = Overlord.Relay
    return net ~= nil and net.IsRelayedOrigin ~= nil and net:IsRelayedOrigin(sender) == true
end

-- Compare sender et nom credite (canal direct). Retourne true si l'expediteur est le proprietaire.
function Overlord.Sync:KillSyncSenderOwnsPlayer(sender, playerName)
    if not sender or sender == "" or not playerName or playerName == "" then return false end
    if sender:sub(1, 5) == "BNet-" or sender:sub(1, 7) == "Bridge-" then return false end
    if self:IsUnauthenticatedRelayOrigin(sender) then return false end
    local normSender = self:NormalizeContributorFullName(sender)
    local normPlayer = self:NormalizeContributorFullName(playerName)
    if normSender and normPlayer and normSender == normPlayer then return true end
    local sk = self:GetCaptureContributorDedupKey(sender)
    local nk = self:GetCaptureContributorDedupKey(playerName)
    if sk and nk and sk == nk then return true end
    return self:ForeverIdentitiesMatch(sender, playerName)
end

-- LRU generique des preuves de securite transitoires. Chaque admission/touch est
-- O(1), l'eviction retire la ligne la moins recente sans materialiser ni trier la
-- table a saturation. Les nettoyages TTL consomment eux aussi un quota fixe.
local securityEvidenceTableMeta = setmetatable({}, { __mode = "k" })
BoundSecurityEvidenceTable = function(tbl, maxRows, incomingKey)
    if incomingKey == nil then return end
    maxRows = math.max(1, math.floor(tonumber(maxRows) or 1))
    local meta = securityEvidenceTableMeta[tbl]
    if not meta then
        meta = { nodes = {}, head = nil, tail = nil, count = 0 }
        securityEvidenceTableMeta[tbl] = meta
    end
    local now = GetTime()
    local node = meta.nodes[incomingKey]
    if node then
        node.touchedAt = now
        if node ~= meta.tail then
            if node.previous then node.previous.next = node.next else meta.head = node.next end
            if node.next then node.next.previous = node.previous end
            node.previous, node.next = meta.tail, nil
            if meta.tail then meta.tail.next = node end
            meta.tail = node
            if not meta.head then meta.head = node end
        end
        return
    end
    if meta.count >= maxRows and meta.head then
        local evicted = meta.head
        meta.head = evicted.next
        if meta.head then meta.head.previous = nil else meta.tail = nil end
        meta.nodes[evicted.key] = nil
        tbl[evicted.key] = nil
        meta.count = meta.count - 1
    end
    node = { key = incomingKey, touchedAt = now, previous = meta.tail, next = nil }
    if meta.tail then meta.tail.next = node else meta.head = node end
    meta.tail = node
    meta.nodes[incomingKey] = node
    meta.count = meta.count + 1
end

ReleaseSecurityEvidenceKey = function(tbl, key)
    local meta = securityEvidenceTableMeta[tbl]
    local node = meta and meta.nodes[key]
    if node then
        if node.previous then node.previous.next = node.next else meta.head = node.next end
        if node.next then node.next.previous = node.previous else meta.tail = node.previous end
        meta.nodes[key] = nil
        meta.count = math.max(0, meta.count - 1)
    end
    tbl[key] = nil
end

PruneSecurityEvidenceTable = function(tbl, maxAge, budget)
    local meta = securityEvidenceTableMeta[tbl]
    if not meta then return end
    local cutoff = GetTime() - math.max(0, tonumber(maxAge) or 0)
    local removed = 0
    while meta.head and meta.head.touchedAt < cutoff
        and removed < math.max(1, math.floor(tonumber(budget) or 1)) do
        ReleaseSecurityEvidenceKey(tbl, meta.head.key)
        removed = removed + 1
    end
end

local function GetDirectEvidenceSenderKey(sender)
    if not sender or sender == "" then return nil end
    if sender:match("^BNet%-%d+$") or sender:match("^Bridge%-%d+$") then return nil end
    local sync = Overlord.Sync
    return sync and sync.GetCaptureContributorDedupKey
        and sync:GetCaptureContributorDedupKey(sender) or nil
end

-- K/LK transportent un compteur cumulatif. Apres validation de l'identite K et
-- du bucket de campagne dans Sync.lua, toute replique plausible doit rejoindre
-- le max local. Un quorum ici rendait le resultat dependant des messages recus
-- par chaque client et bloquait notamment le rattrapage BNet/cross-realm.
-- Plafond par niveau (1.4.2) : 350 par niveau au-dela du premier, 2000 au moins
-- (niveau 14 : 4550, niveau 20 : 6650, plafond global des le niveau 30). La beta est
-- plafonnee au niveau 30 et des joueurs legit y approchent 6000 kills : le niveau
-- maximum garde tout le plafond global. Un personnage de niveau 14 avec 5000 kills
-- dans la semaine etait la triche observee. Le niveau voyage dans le paquet K/LK
-- lui-meme : la regle est identique chez tous les receveurs, donc sans divergence.
function Overlord.Sync:MaxPlausibleKillsForLevel(level)
    level = tonumber(level)
    if not level or level >= 30 then return PLAUSIBLE_KILL_CEILING end
    return math.min(PLAUSIBLE_KILL_CEILING, math.max(2000, (math.floor(level) - 1) * 350))
end

-- Retourne le total retenu et true s'il a ete ecrete au plafond du niveau. Au-dela
-- du plafond global (ou NaN) : nil, refuse. Le plafond par niveau ecrete au lieu de
-- refuser : tous les clients retiennent la meme valeur (le plafond), et les pages
-- et digests de l'emetteur restent identiques aux leurs.
function Overlord.Sync:SanitizeSyncedKillTotal(total, level)
    total = tonumber(total)
    if not total or total ~= total then return nil end
    total = math.floor(total)
    if total <= 0 then return 0 end
    if total > PLAUSIBLE_KILL_CEILING then
        -- Donnee refusee, mais pas de quarantaine : des joueurs legit peuvent relayer
        -- un vieux total contamine jusqu'au reset hebdomadaire.
        return nil
    end
    if level ~= nil then
        local ceiling = self:MaxPlausibleKillsForLevel(level)
        if total > ceiling then return ceiling, true end
    end
    return total, false
end

-- Plafond plausible des captures LC. Le bucket hebdomadaire obligatoire bloque
-- les replays d'une ancienne campagne ; le plafond bloque les totaux absurdes.
-- 500 etait l'ancienne valeur sentinelle acceptee par erreur (test strictement >).
-- Elle circule maintenant dans des clients modifies : la borne est donc exclusive.
local PLAUSIBLE_CAPTURE_CEILING = 500
Overlord.PLAUSIBLE_SYNC_CAPTURE_CEILING = PLAUSIBLE_CAPTURE_CEILING

local lastLbCaptureBatchTsByZoneId = {}
local captureCreditProgressEvidence = {}
local lastDirectCaptureCreditAt = {}
-- Un seul scan nameplate/groupe par fenetre : evite N x 40 unites par rafale LK/LC
-- (regression 9.4+ : IsObservedPlayer* appelait GetObservedPlayerIdentity a chaque message).
local observedUnitsSnapshot = nil
local observedUnitsSnapshotAt = 0
-- 8 s (was 3): the scan (~81 unit tokens, ~1-1.5 ms) ran every 3 s through any fight;
-- it only backs level/faction/guild hints when the ladder row lacks them.
local OBSERVED_UNITS_SNAPSHOT_INTERVAL = 8

local function RefreshObservedUnitsSnapshot()
    local now = GetTime()
    if observedUnitsSnapshot and (now - observedUnitsSnapshotAt) < OBSERVED_UNITS_SNAPSHOT_INTERVAL then
        return observedUnitsSnapshot
    end
    local snapshot = {}
    local sync = Overlord.Sync
    local function readUnit(unit)
        if not UnitExists(unit) or not UnitIsPlayer(unit) then return end
        local unitName = Overlord:SafeGetUnitName(unit, true)
        if not unitName or not sync or not sync.GetCaptureContributorDedupKey then return end
        local targetKey = sync:GetCaptureContributorDedupKey(unitName)
        if not targetKey or snapshot[targetKey] then return end
        local _, classToken = UnitClass(unit)
        local faction = UnitFactionGroup(unit)
        local _, raceFile = UnitRace(unit)
        local raceSex = UnitSex(unit)
        local level = Overlord.SafeUnitLevel and (Overlord:SafeUnitLevel(unit) or 0) or 0
        local guild = Overlord.SafeGetGuildInfo and (Overlord:SafeGetGuildInfo(unit) or "") or ""
        guild = guild:match("^%s*(.-)%s*$") or ""
        snapshot[targetKey] = {
            class = classToken, faction = faction,
            race = raceFile, raceSex = raceSex, guild = guild, level = level,
        }
    end
    readUnit("player")
    if IsInRaid() then
        for i = 1, 40 do readUnit("raid" .. i) end
    elseif IsInGroup() then
        for i = 1, 4 do readUnit("party" .. i) end
    end
    for i = 1, 40 do readUnit("nameplate" .. i) end
    observedUnitsSnapshot = snapshot
    observedUnitsSnapshotAt = now
    return snapshot
end
local CAPTURE_CREDIT_MIN_OBSERVED_SEC = 45
local CAPTURE_CREDIT_MIN_HOLD_SEC = 30
local CAPTURE_CREDIT_SENDER_GAP_SEC = 60

-- Payload C : zoneId:declencheur:faction:ts. Garde une marge sous la limite WoW de 255 octets.
Overlord.Sync.MAX_CAPTURE_PAYLOAD_BYTES = 250

local VALID_CAPTURE_CLASS = {
    WARRIOR = true, MAGE = true, ROGUE = true, DRUID = true, HUNTER = true,
    SHAMAN = true, PRIEST = true, WARLOCK = true, PALADIN = true, DEATHKNIGHT = true,
    MONK = true, DEMONHUNTER = true, EVOKER = true,
}

function Overlord.Sync:IsValidCaptureClassToken(token)
    return token and VALID_CAPTURE_CLASS[token] or false
end

-- Classe connue pour un contributeur : cache LB puis lookup O(1) dans la meme
-- photo bornee groupe/nameplates que toutes les autres preuves d'identite.
function Overlord.Sync:ResolveContributorClassToken(fullName)
    if not fullName or fullName == "" then return nil end
    local targetKey = self:GetCaptureContributorDedupKey(fullName)
    local lb = Overlord.Leaderboard
    if lb then
        -- Handler LC : ne jamais appeler GetExportPlayerMeta ici. Une faction recue juste
        -- avant peut avoir invalide l'index ; le getter reconstruirait alors tout playerInfo
        -- pour chaque paquet de la rafale. Lire seulement la ligne exacte et l'index s'il est chaud.
        local exact = lb.playerInfo and lb.playerInfo[fullName]
        local cachedClass = exact and exact.class or ""
        if (not cachedClass or cachedClass == "") and targetKey
            and type(lb._dedupMetaIndex) == "table" then
            local bucket = lb._dedupMetaIndex[targetKey:lower()]
            cachedClass = bucket and bucket.class or ""
        end
        if cachedClass and cachedClass ~= "" and self:IsValidCaptureClassToken(cachedClass) then
            return cachedClass
        end
    end
    local observed = targetKey and RefreshObservedUnitsSnapshot()[targetKey]
    local token = observed and observed.class
    if token and self:IsValidCaptureClassToken(token) then
        if Overlord.Leaderboard and Overlord.Leaderboard.SetPlayerClassFromSync then
            Overlord.Leaderboard:SetPlayerClassFromSync(fullName, token)
        end
        return token
    end
    return nil
end

-- Prefere Prenom Nom Forever, jamais un suffixe -Royaume.
function Overlord.Sync:ChooseRicherCaptureContributorName(prev, new)
    local prevCanon = self:CanonicalForeverName(prev)
    local newCanon = self:CanonicalForeverName(new)
    if newCanon and not prevCanon then return newCanon end
    if prevCanon and not newCanon then return prevCanon end
    if newCanon and prevCanon then
        if #newCanon > #prevCanon then return newCanon end
        return prevCanon
    end
    if not prev then return new end
    if not new then return prev end
    if #new > #prev then return new end
    return prev
end

-- Anti double-comptage captures : la cle zone+contributeur+timestamp absorbe les copies
-- multi-canaux sans bloquer un co-capteur legitime de la meme zone dans la meme seconde.
function Overlord.Sync:ShouldSkipDuplicateLbCaptureBatch(zoneId, eventTs, contributor)
    if not zoneId or not eventTs or eventTs <= 0 then return false end
    local lb = Overlord.Leaderboard
    if lb and lb.IsTakeCounted and lb:IsTakeCounted(zoneId, eventTs, contributor) then return true end
    local bucket = lastLbCaptureBatchTsByZoneId[zoneId]
    if not bucket then return false end
    local contributorKey = contributor and self:GetCaptureContributorDedupKey(contributor) or "*"
    return bucket[contributorKey or "*"] == eventTs
end

function Overlord.Sync:MarkLbCaptureBatchCredited(zoneId, eventTs, contributor)
    if zoneId and eventTs and eventTs > 0 then
        local bucket = lastLbCaptureBatchTsByZoneId[zoneId]
        if not bucket then
            bucket = {}
            lastLbCaptureBatchTsByZoneId[zoneId] = bucket
        end
        local contributorKey = contributor and self:GetCaptureContributorDedupKey(contributor) or "*"
        bucket[contributorKey or "*"] = eventTs
        for key, seenTs in pairs(bucket) do
            if eventTs - (tonumber(seenTs) or 0) > 600 then bucket[key] = nil end
        end
    end
end

-- Le ZS terminal direct contient le capteur authentifie et la meme claim que C.
-- Il peut donc reparer le point de classement si le payload C a ete perdu. La
-- preuve longue de CanCreditDirectCapture et le dedup d'evenement restent
-- obligatoires : un simple ZS final isole ne gagne jamais un point.
function Overlord.Sync:CreditDirectCaptureFromFinalState(
    claimKey, originName, sender)
    if not self.ParseCaptureFinalClaimKey then return false end
    local parsed = self:ParseCaptureFinalClaimKey(claimKey)
    local originKey = self.GetCaptureContributorDedupKey
        and self:GetCaptureContributorDedupKey(originName) or nil
    if not parsed or not originKey or parsed.originKey ~= originKey
        or not self.CaptureContributorMatchesSender
        or not self:CaptureContributorMatchesSender(originName, sender) then return false end
    if self:ShouldSkipDuplicateLbCaptureBatch(
        parsed.zoneId, parsed.captureTs, originName) then return true end
    local faction = parsed.ownerCode == "A" and "Alliance" or "Horde"
    if not self.CanCreditDirectCapture
        or not self:CanCreditDirectCapture(
            sender, originName, parsed.zoneId, faction) then return false end
    if not Overlord.Leaderboard or not Overlord.Leaderboard.AddPlayerCapture then return false end
    if Overlord.Leaderboard.SetPlayerFaction then
        -- La faction appartient a la claim finale emise par le capteur direct.
        Overlord.Leaderboard:SetPlayerFaction(originName, faction)
    end
    Overlord.Leaderboard:AddPlayerCapture(originName, parsed.zoneId, true)
    self:MarkLbCaptureBatchCredited(parsed.zoneId, parsed.captureTs, originName)
    if self.MarkFreshCaptureLeaderboardRow then
        self:MarkFreshCaptureLeaderboardRow(originName)
    end
    return true
end

-- Invalide le marqueur quand le proprietaire change : une recapture doit pouvoir etre creditee.
function Overlord.Sync:ClearLbCaptureBatchDedup(zoneId)
    if zoneId then
        lastLbCaptureBatchTsByZoneId[zoneId] = nil
    end
end

-- Forever : Prenom Nom vs compact PrenomNom. Le seul prenom ne match jamais le nom complet.
function Overlord.Sync:ForeverIdentitiesMatch(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or a == "" or b == "" then
        return false
    end
    -- Same string (almost every call on the relay receive path): same answer as below.
    if a == b then
        if a:match("^BNet%-") or a:match("^Bridge%-") then return false end
        return self:CanonicalForeverName(a) ~= nil
    end
    if a:match("^BNet%-") or b:match("^BNet%-") then return false end
    if a:match("^Bridge%-") or b:match("^Bridge%-") then return false end
    local ca = self:CanonicalForeverName(a)
    local cb = self:CanonicalForeverName(b)
    if ca and cb then return ca:lower() == cb:lower() end
    local function compact(n)
        local base = self:ForeverCharacterBase(n)
        return base and base:gsub("%s", ""):lower() or nil
    end
    local xa, xb = compact(a), compact(b)
    if not xa or not xb or xa ~= xb then return false end
    return ca ~= nil or cb ~= nil
end

-- Un message addon direct porte une identite WoW non choisie par le payload. Seul ce joueur
-- peut donc gagner un point via C. Les bridges/BNet restent utiles pour l'etat de carte, mais
-- ne constituent pas une preuve d'identite suffisante pour modifier le classement.
-- Methode placee dans SyncAux pour ne pas ajouter de local au chunk Sync.lua (limite WoW: 200).
function Overlord.Sync:CaptureContributorMatchesSender(contributor, sender)
    if not contributor or not sender or sender == "" then return false end
    if sender:match("^BNet%-%d+$") or sender:match("^Bridge%-%d+$") then return false end
    local contributorKey = self:GetCaptureContributorDedupKey(contributor)
    local senderKey = self:GetCaptureContributorDedupKey(sender)
    if contributorKey and senderKey and contributorKey == senderKey then return true end
    return self:ForeverIdentitiesMatch(contributor, sender)
end

function Overlord.Sync:GetObservedPlayerIdentity(playerName)
    if not playerName then return nil end
    local targetKey = self:GetCaptureContributorDedupKey(playerName)
    if not targetKey then return nil end
    -- Le snapshot est deja un cache indexe par cle dedup. Un second cache par nom
    -- dupliquait les lignes positives et conservait sans borne chaque miss distant.
    return RefreshObservedUnitsSnapshot()[targetKey]
end

-- Current faction for layer guidance only. Ranking metadata is a historical,
-- convergent merge (not a live roster), so it must not color live players.
-- Reuse one bounded unit snapshot for the whole list.
function Overlord.Sync:GetLivePlayerFaction(playerName)
    if Overlord.InstanceSuspended or not playerName or playerName == "" then return nil end
    local observed = self:GetObservedPlayerIdentity(playerName)
    if observed then
        if Overlord:SafeStringEquals(observed.faction, "Alliance") then return "Alliance" end
        if Overlord:SafeStringEquals(observed.faction, "Horde") then return "Horde" end
    end
    return self.GetOnlineBNetPlayerFaction and self:GetOnlineBNetPlayerFaction(playerName) or nil
end

function Overlord.Sync:IsObservedPlayerFaction(playerName, faction)
    if not playerName or (faction ~= "Alliance" and faction ~= "Horde") then return false end
    local row = self:GetObservedPlayerIdentity(playerName)
    return row and Overlord:SafeStringEquals(row.faction, faction) or false
end

function Overlord.Sync:RecordCaptureCreditProgressEvidence(sender, capturer, zoneId, faction, holdTime)
    if self:IsUnauthenticatedRelayOrigin(sender) then return end
    if not self:CaptureContributorMatchesSender(capturer, sender) then return end
    if not zoneId or zoneId == "" or (faction ~= "Alliance" and faction ~= "Horde") then return end
    -- Le sender WoW doit etre le capteur et maintenir une progression coherente pendant 45 s.
    -- Cela conserve la convergence des captures solo/cross-faction tout en bloquant les +1 instantanes.
    local remoteHold = tonumber(holdTime) or 0
    local senderKey = GetDirectEvidenceSenderKey(sender)
    if not senderKey then return end
    local key = senderKey .. ":" .. zoneId .. ":" .. faction
    local now = GetTime()
    -- One row per capturer of a running siege: a launch-size siege (hundreds of
    -- players on the point) overflowed 256 and lost capture credit.
    BoundSecurityEvidenceTable(captureCreditProgressEvidence, 2000, key)
    local row = captureCreditProgressEvidence[key]
    if not row or now - (row.lastSeen or 0) > 180 then
        row = { firstSeen = now, lastSeen = now, firstHold = remoteHold, maxHold = remoteHold, lastHold = remoteHold }
        captureCreditProgressEvidence[key] = row
    end
    if remoteHold + 5 < (row.lastHold or remoteHold) then return end
    row.lastSeen = now
    row.lastHold = math.max(row.lastHold or 0, remoteHold)
    row.maxHold = math.max(row.maxHold or 0, remoteHold)
end

function Overlord.Sync:CanCreditDirectCapture(sender, contributor, zoneId, faction)
    if self:IsUnauthenticatedRelayOrigin(sender) then return false end
    if not self:CaptureContributorMatchesSender(contributor, sender) then return false end
    local senderKey = GetDirectEvidenceSenderKey(sender)
    if not senderKey then return false end
    local now = GetTime()
    local creditGapKey = senderKey .. ":" .. tostring(zoneId or "")
    local lastCreditAt = lastDirectCaptureCreditAt[creditGapKey] or 0
    if now - lastCreditAt < CAPTURE_CREDIT_SENDER_GAP_SEC then
        BoundSecurityEvidenceTable(lastDirectCaptureCreditAt, 500, creditGapKey)
        return false
    end
    if lastCreditAt > 0 and now - lastCreditAt > 300 then
        ReleaseSecurityEvidenceKey(lastDirectCaptureCreditAt, creditGapKey)
    end
    local key = senderKey .. ":" .. tostring(zoneId or "") .. ":" .. tostring(faction or "")
    local row = captureCreditProgressEvidence[key]
    if (not row or now - (row.firstSeen or now) < CAPTURE_CREDIT_MIN_OBSERVED_SEC
        or (row.maxHold or 0) < CAPTURE_CREDIT_MIN_HOLD_SEC
        or (row.maxHold or 0) - (row.firstHold or 0) < CAPTURE_CREDIT_MIN_HOLD_SEC
        or now - (row.lastSeen or 0) > 30)
        and not (Overlord.GuildLane and Overlord.GuildLane:ProvesWave(sender, zoneId, faction,
            CAPTURE_CREDIT_MIN_OBSERVED_SEC, CAPTURE_CREDIT_MIN_HOLD_SEC)) then
        return false
    end
    ReleaseSecurityEvidenceKey(captureCreditProgressEvidence, key)
    BoundSecurityEvidenceTable(lastDirectCaptureCreditAt, 500, creditGapKey)
    lastDirectCaptureCreditAt[creditGapKey] = now
    return true
end

function Overlord.Sync:GetSecuritySenderKey(sender)
    return GetDirectEvidenceSenderKey(sender)
end

-- C et ZS terminal transportent la meme affirmation minimale. Les compteurs,
-- classe et shard restent hors de cette cle. La duree finale y est incluse pour
-- lier le contrat 60/120/180 (ou la duree canonique d'une capitale) a la vague.
function Overlord.Sync:BuildCaptureFinalClaimKey(zoneId, ownerCode, captureTs,
    originName, waveId, originGuid, finalRequirement)
    local originKey = self.GetCaptureContributorDedupKey
        and self:GetCaptureContributorDedupKey(originName) or nil
    local ts = math.floor(tonumber(captureTs) or 0)
    if not zoneId or zoneId == "" or (ownerCode ~= "A" and ownerCode ~= "H")
        or ts <= 0 or not originKey or type(waveId) ~= "string"
        or waveId == "" or #waveId > 48 or not waveId:match("^[%w_-]+$")
        or type(originGuid) ~= "string" or originGuid == "" or #originGuid > 80
        or not originGuid:match("^[%w-]+$") then return nil end
    local zone = (Overlord.Zones and Overlord.Zones.GetZone
        and Overlord.Zones:GetZone(zoneId))
        or (Overlord.Fronts and Overlord.Fronts.GetZone
            and select(1, Overlord.Fronts:GetZone(zoneId)))
    local owner = ownerCode == "A" and "Alliance" or "Horde"
    local requirement = Overlord.CaptureLease
        and Overlord.CaptureLease.NormalizeCaptureRequirement
        and Overlord.CaptureLease:NormalizeCaptureRequirement(
            zone, owner, finalRequirement) or nil
    if not requirement then return nil end
    local epoch = (Overlord.GetCurrentCampaignWireEpoch
        and Overlord:GetCurrentCampaignWireEpoch())
        or (OverlordDB and OverlordDB.lastResetTimestamp) or 0
    return table.concat({
        tostring(math.floor(tonumber(epoch) or 0)), tostring(zoneId), ownerCode,
        tostring(ts), originKey, waveId, originGuid, tostring(requirement),
    }, ":")
end

-- Retourne nil si l'unite n'est pas visible, sinon le verdict issu de l'API WoW.
-- Tous les niveaux valides sont acceptes, y compris ceux observes sur les rerolls.
function Overlord.Sync:IsObservedPlayerKillLevelEligible(playerName)
    if not playerName then return nil end
    local row = self:GetObservedPlayerIdentity(playerName)
    if row and (tonumber(row.level) or 0) > 0 then
        return self:IsEligibleKillContributorLevel(row.level)
    end
    return nil
end

function Overlord.Sync:ParseCaptureFinalClaimKey(claimKey)
    if type(claimKey) ~= "string" or claimKey == "" or #claimKey > 320 then return nil end
    local epoch, zoneId, ownerCode, captureTs, originKey, waveId, originGuid,
        finalRequirement = claimKey:match(
            "^([^:]+):([^:]+):([AH]):([^:]+):([^:]+):([^:]+):([^:]+):([^:]+)$")
    if not epoch then return nil end
    local rebuilt = self:BuildCaptureFinalClaimKey(
        zoneId, ownerCode, captureTs, originKey, waveId, originGuid,
        finalRequirement)
    if rebuilt ~= claimKey then return nil end
    return {
        epoch = tonumber(epoch), zoneId = zoneId, ownerCode = ownerCode,
        captureTs = tonumber(captureTs), originKey = originKey,
        waveId = waveId, originGuid = originGuid,
        finalRequirement = tonumber(finalRequirement),
    }
end

-- LC suit le meme merge monotone que LK : une replique valide suffit, puis
-- Leaderboard:SetPlayerCaptureCount conserve le maximum connu.
function Overlord.Sync:SanitizeSyncedCaptureCount(total)
    total = math.floor(tonumber(total) or 0)
    if total ~= total then return nil end
    if total <= 0 then return 0 end
    if total >= PLAUSIBLE_CAPTURE_CEILING then
        return nil
    end
    return total
end

-- ============ Quarantaine anti-burst (messages mutateurs de score) ============
-- Les paquets de classement LK/LC/LR sont cadences par les pompes SR/HR : 80
-- lignes par type sur cinq secondes laisse une marge superieure au debit legitime
-- (~42) tout en coupant les rafales avant les allocations et mutations suivantes.
-- Les snapshots territoriaux (OP/LO/LOC/ZA/ZS...) gardent leurs propres bornes.
local SCORE_BURST_TYPES = { K = true, EK = true, LK = true, LC = true, LR = true, AC = true, BC = true, LW = true, CH = true, PS = true }
-- K : un proprietaire honnete emet son total au plus toutes les 30 s (trois copies
-- directes au plus) ; 8 par 5 s coupe un flood de totaux sans toucher au legitime.
-- AC (Gurubashi Arena capture): one every 4 min at most on a whole pool; 8 per 5 s is a flood. BC (a city leader slain): one piece of a guild list each, and an answer to a map request holds up to 40 (CityBosses ANSWER_PIECES). LW (who sees an enemy capturer): one per place and 90 s. CH (a call for help): one per caller and 5 min. PS (the count of a front, FrontPush.lua): one per road and 5 s.
local SCORE_BURST_MAX = { K = 8, EK = 40, LK = 80, LC = 80, LR = 80, AC = 8, BC = 40, LW = 8, CH = 4, PS = 12 }
local senderBurstWindow = {}      -- sender -> { counts = { K=.. }, windowStart }
local senderBurstQuarantine = {}  -- sender -> msgType -> expiration (GetTime)
local BURST_WINDOW = 5
local BURST_QUARANTINE_DURATION = 120

-- Retourne true si le message doit etre ignore (expediteur en quarantaine de rafale).
function Overlord.Sync:SenderBurstShouldDrop(sender, msgType)
    if not sender or sender == "" then return false end
    local burstMax = SCORE_BURST_MAX[msgType]
    if not SCORE_BURST_TYPES[msgType] or not burstMax then return false end
    local now = GetTime()
    local quarantines = senderBurstQuarantine[sender]
    local exp = quarantines and quarantines[msgType]
    if exp then
        if now < exp then
            BoundSecurityEvidenceTable(senderBurstQuarantine, 500, sender)
            return true
        end
        quarantines[msgType] = nil
        if not next(quarantines) then
            ReleaseSecurityEvidenceKey(senderBurstQuarantine, sender)
            quarantines = nil
        end
    end
    BoundSecurityEvidenceTable(senderBurstWindow, 500, sender)
    local w = senderBurstWindow[sender]
    if not w or (now - (w.windowStart or now)) > BURST_WINDOW then
        w = { counts = {}, windowStart = now }
        senderBurstWindow[sender] = w
    end
    w.counts[msgType] = (w.counts[msgType] or 0) + 1
    -- Cle "via:<passerelle>" (paquets relayes) : un relais honnete peut porter le
    -- flood d'un tiers ; on laisse passer quatre fois plus et on ecarte seulement
    -- l'excedent, sans jamais mettre la passerelle en quarantaine.
    if sender:sub(1, 4) == "via:" then
        return w.counts[msgType] > burstMax * 4
    end
    if w.counts[msgType] > burstMax then
        quarantines = senderBurstQuarantine[sender]
        if not quarantines then
            BoundSecurityEvidenceTable(senderBurstQuarantine, 500, sender)
            quarantines = {}
            senderBurstQuarantine[sender] = quarantines
        end
        quarantines[msgType] = now + BURST_QUARANTINE_DURATION
        return true
    end
    return false
end

-- Nettoyage periodique des tables anti-triche kills / rafale (evite la croissance en session longue).
C_Timer.NewTicker(120, function()
    if Overlord.InstanceSuspended then return end
    PruneSecurityEvidenceTable(killSpoofCounts, KILLSPOOF_WINDOW, 32)
    PruneSecurityEvidenceTable(killSpoofBlacklist, KILLSPOOF_BLACKLIST_DURATION, 32)
    PruneSecurityEvidenceTable(senderBurstWindow, BURST_WINDOW, 32)
    PruneSecurityEvidenceTable(senderBurstQuarantine, BURST_QUARANTINE_DURATION, 32)
    PruneSecurityEvidenceTable(captureCreditProgressEvidence, 180, 32)
    PruneSecurityEvidenceTable(lastDirectCaptureCreditAt, 300, 32)
end)

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["SyncAux.lua"] = function() return { TUNING = TUNING, lastStaleObserverPoll = lastStaleObserverPoll, STALE_OBSERVER_POLL_INTERVAL = STALE_OBSERVER_POLL_INTERVAL, STALE_OBSERVER_POLL_INTERVAL_LARGE = STALE_OBSERVER_POLL_INTERVAL_LARGE, STALE_CAPITAL_OBSERVER_POLL_INTERVAL = STALE_CAPITAL_OBSERVER_POLL_INTERVAL, lastObserverFinalStatePoll = lastObserverFinalStatePoll, OBSERVER_FINAL_STATE_POLL_INTERVAL = OBSERVER_FINAL_STATE_POLL_INTERVAL, CONSULT_FRONT_SR_COOLDOWN = CONSULT_FRONT_SR_COOLDOWN, lastConsultFrontSR = lastConsultFrontSR, ACTIVE_ZA_COOLDOWN = ACTIVE_ZA_COOLDOWN, ACTIVE_ZA_CAPTURE_COOLDOWN = ACTIVE_ZA_CAPTURE_COOLDOWN, PASSIVE_ZA_COOLDOWN = PASSIVE_ZA_COOLDOWN, PASSIVE_STATE_BUNDLE_COOLDOWN = PASSIVE_STATE_BUNDLE_COOLDOWN, CONTROLLED_ZA_JITTER_MIN = CONTROLLED_ZA_JITTER_MIN, CONTROLLED_ZA_JITTER_MAX = CONTROLLED_ZA_JITTER_MAX, activeZaLastSentAt = activeZaLastSentAt, passiveZaLastSentAt = passiveZaLastSentAt, controlledZaPending = controlledZaPending, controlledZaToken = controlledZaToken, passiveStateBundleLastSentAt = passiveStateBundleLastSentAt, FC_COOLDOWN_FACTION = FC_COOLDOWN_FACTION, FC_COOLDOWN_RECV = FC_COOLDOWN_RECV, FC_COOLDOWN_EPOCH_MIN = FC_COOLDOWN_EPOCH_MIN, GUILD_CALL = GUILD_CALL, PREREQ_MISMATCH_SR_COOLDOWN = PREREQ_MISMATCH_SR_COOLDOWN, PREREQ_MISMATCH_MAX_ZS_AGE = PREREQ_MISMATCH_MAX_ZS_AGE, PREREQ_MISMATCH_ROUND_AT = PREREQ_MISMATCH_ROUND_AT, PREREQ_MISMATCH_WAVE_FORGET = PREREQ_MISMATCH_WAVE_FORGET, lastPrereqMismatchSR = lastPrereqMismatchSR, leaderboardRaceQueue = leaderboardRaceQueue, leaderboardRacePumpScheduled = leaderboardRacePumpScheduled, LEADERBOARD_RACE_QUEUE_MAX = LEADERBOARD_RACE_QUEUE_MAX, LEADERBOARD_RACE_GAP = LEADERBOARD_RACE_GAP, whisperOfflineFilterInstalled = whisperOfflineFilterInstalled, whisperOfflineFilterAttempts = whisperOfflineFilterAttempts, WHISPER_FAIL_NEEDLES = WHISPER_FAIL_NEEDLES, BoundSecurityEvidenceTable = BoundSecurityEvidenceTable, ReleaseSecurityEvidenceKey = ReleaseSecurityEvidenceKey, PruneSecurityEvidenceTable = PruneSecurityEvidenceTable, senderBroadcastHistory = senderBroadcastHistory, spoofBlacklist = spoofBlacklist, ANTISPOOF_WINDOW = ANTISPOOF_WINDOW, ANTISPOOF_ACTIVE_THRESHOLD = ANTISPOOF_ACTIVE_THRESHOLD, ANTISPOOF_RECENT = ANTISPOOF_RECENT, ANTISPOOF_MIN_ACTIVE_ZONES = ANTISPOOF_MIN_ACTIVE_ZONES, ANTISPOOF_BLACKLIST_DURATION = ANTISPOOF_BLACKLIST_DURATION, spoofDetectedNotified = spoofDetectedNotified, passiveSyncTicker = passiveSyncTicker, PASSIVE_SYNC_INTERVAL = PASSIVE_SYNC_INTERVAL, killSpoofCounts = killSpoofCounts, killSpoofBlacklist = killSpoofBlacklist } end
Overlord.MemoryParts["SyncAux.lua#2"] = function() return { KILLSPOOF_WINDOW = KILLSPOOF_WINDOW, KILLSPOOF_THRESHOLD = KILLSPOOF_THRESHOLD, KILLSPOOF_BLACKLIST_DURATION = KILLSPOOF_BLACKLIST_DURATION, PLAUSIBLE_KILL_CEILING = PLAUSIBLE_KILL_CEILING, BLOCKED_KILL_CONTRIBUTOR_BASES = BLOCKED_KILL_CONTRIBUTOR_BASES, CAMPAIGN_KILL_ROW_REMOVALS = CAMPAIGN_KILL_ROW_REMOVALS, MAX_KILL_PAYLOAD_BYTES = MAX_KILL_PAYLOAD_BYTES, MAX_LR_PAYLOAD_BYTES = MAX_LR_PAYLOAD_BYTES, VALID_RACE_FILE = VALID_RACE_FILE, RACE_FILE_ALIASES = RACE_FILE_ALIASES, MAX_KILL_PAYLOAD_GUILD_LEN = MAX_KILL_PAYLOAD_GUILD_LEN, securityEvidenceTableMeta = securityEvidenceTableMeta, PLAUSIBLE_CAPTURE_CEILING = PLAUSIBLE_CAPTURE_CEILING, lastLbCaptureBatchTsByZoneId = lastLbCaptureBatchTsByZoneId, captureCreditProgressEvidence = captureCreditProgressEvidence, lastDirectCaptureCreditAt = lastDirectCaptureCreditAt, observedUnitsSnapshot = observedUnitsSnapshot, observedUnitsSnapshotAt = observedUnitsSnapshotAt, OBSERVED_UNITS_SNAPSHOT_INTERVAL = OBSERVED_UNITS_SNAPSHOT_INTERVAL, CAPTURE_CREDIT_MIN_OBSERVED_SEC = CAPTURE_CREDIT_MIN_OBSERVED_SEC, CAPTURE_CREDIT_MIN_HOLD_SEC = CAPTURE_CREDIT_MIN_HOLD_SEC, CAPTURE_CREDIT_SENDER_GAP_SEC = CAPTURE_CREDIT_SENDER_GAP_SEC, VALID_CAPTURE_CLASS = VALID_CAPTURE_CLASS, SCORE_BURST_TYPES = SCORE_BURST_TYPES, SCORE_BURST_MAX = SCORE_BURST_MAX, senderBurstWindow = senderBurstWindow, senderBurstQuarantine = senderBurstQuarantine, BURST_WINDOW = BURST_WINDOW, BURST_QUARANTINE_DURATION = BURST_QUARANTINE_DURATION } end
