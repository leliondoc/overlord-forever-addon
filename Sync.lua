-- Sync.lua - Synchronisation peer-to-peer entre joueurs via Addon Messages
-- Protocole : messages courts (<255 octets), faction-filtres
-- Tout joueur peut repondre aux sync requests (progression additive, jamais de recul)
-- Seuls les admins peuvent envoyer des commandes destructives (reset, force capture)
-- BRIDGE : relais cross-server cross-faction via amis BNet (inspire de Cross RP)
Overlord = Overlord or {}
-- Ne pas ecraser : chunks WoW / fichiers Sync*.lua ajoutent des methodes au meme table.
Overlord.Sync = Overlord.Sync or {}
Overlord.SyncTuning = Overlord.SyncTuning or {}
local TUNING = Overlord.SyncTuning

local L = Overlord.L

local PREFIX = "OverlordF"
-- 1.4.0: one channel per Forever ruleset. PvP keeps "OverlordF" (the current
-- population and 1.3.x clients); Normal/RP/Hardcore use OverlordFE/FRP/FHC (1.4.1),
-- Roleplay PvP OverlordFRPP (2.1.0).
local function ChannelName()
    local rp = Overlord.RealmPools
    return "OverlordF" .. (rp and rp.GetChannelSuffix and rp:GetChannelSuffix() or "")
end
-- Forever : canal royaume + groupe + communaute + BNet (cross-faction, pas de Warmode).
local syncFrame = CreateFrame("Frame")
local pendingSync = false
local MAX_CLOCK_SKEW = 300           -- 5 min de tolerance pour le decalage d'horloge entre joueurs
local POST_VICTORY_SYNC_GUARD = 60   -- Ignore les anciens C/ZS/ZA qui arrivent juste apres un TV

-- Flag anti-doublon victoire + garde post-TV (dans priv : limite 200 locals WoW)
local priv = {
    totalVictoryAnnounced = {},
    totalVictoryDeliveredAt = {},
    postVictorySyncGuardUntil = {},
    -- FR (d'un client d'avant la 2.0.2) recu avant sa preuve : un par front, rejoue.
    pendingTruceRelease = {},
    captureDedup = {},
    captureDedupCount = 0,
    captureDedupMax = 128,
    captureDedupBlockedUntil = 0,
    captureChatDedup = {},
    captureChatDedupTs = {},
    captureChatDedupTsCount = 0,
    captureChatDedupTsMax = 256,
    captureDedupSec = 10,
    captureChatDedupSec = 30,
    captureChatDedupCapitalSec = 45,
    enemyAlertLast = {},
    enemyAlertSkipUntil = {},
    enemyAlertEmitted = {},
    enemyAlertWaveKey = {},
    enemyAlertCooldown = 90,
    zsPayloadDedup = nil,
    zsPayloadDedupSec = 4,
    prereqGraceUntil = {},
    prereqGraceSec = 14,
    mineStockLast = {},
    mineStockBNetLast = {},
    mineStockInterval = 2.5,
    mineStockBNetInterval = 30,
    mineAlertLast = {},
    mineAlertCooldown = 60,
    staleSameSecHoldSec = 20,
    fcRecvLast = {},
    recentAddonWhispers = {},
    recentAddonWhisperAliases = {},
    recentAddonWhisperNodes = {},
    recentAddonWhisperHead = nil,
    recentAddonWhisperTail = nil,
    recentAddonWhisperCount = 0,
    recentAddonWhisperMax = 1024,
    pendingDirectSR = {},
    pendingDirectSRRetryScheduled = false,
    pendingDirectSRCount = 0,
    syncResponseDeadline = 0,
    raidLateJoinSrMaxTargets = 2,
    raidLateJoinSrBurstMax = 3,
    raidLateJoinSrBurstWindow = 90,
    raidLateJoinSrGlobalCooldown = 90,
    lastRaidLateJoinSr = 0,
    raidLateJoinSrBurstCount = 0,
    raidLateJoinSrBurstStart = 0,
    raidLateJoinCatchUpPending = false,
    raidLateJoinForceNext = false,
    raidLateJoinTargetCursor = 0,
    raidLateJoinExpectedResponders = {},
    groupSyncStatePrimed = false,
    wasGroupedForSync = false,
    captureOriginSrLast = {},
    syncCampaignCacheAt = 0,
    syncCampaignStart = 0,
    syncCampaignId = 0,
    syncCampaignWireEpoch = 0,
    recentCaptureLeaderboardRows = {},
    observedRaceBroadcastEpoch = 0,
    observedRaceBroadcast = {},
    -- Admission des lignes de classement tierces. SR:F n'a pas de nonce dans
    -- les anciens clients : une reservation courte, liee au whisper cible et
    -- plafonnee par type, est la seule autorite temporaire accordee.
    expectedFullLeaderboardResponses = {},
    -- ZA v2 : les pages d'un snapshot de carte ne sont jamais appliquees
    -- separement. Le cache est borne et ephemere (anti-spam / anti-rejeu).
    pendingZaSnapshotPages = {},
    completedZaSnapshots = {},
    zaPendingSenderWindows = nil,
}

-- Ledger ephemere fail-closed : une cle encore dans sa fenetre de dedup n'est
-- jamais evincee pour admettre un nouvel evenement. Le scan O(N) ne se produit
-- qu'a l'expiration la plus proche; entre-temps la saturation est O(1).
local function EnsureCaptureDedupCapacity(deliveryKey, now)
    if priv.captureDedup[deliveryKey] ~= nil then return true end
    if priv.captureDedupCount < priv.captureDedupMax then return true end
    if now < (tonumber(priv.captureDedupBlockedUntil) or 0) then return false end
    local count, earliestExpiry = 0, math.huge
    for key, seenAt in pairs(priv.captureDedup) do
        seenAt = tonumber(seenAt) or 0
        if now - seenAt > priv.captureDedupSec then
            priv.captureDedup[key] = nil
        else
            count = count + 1
            earliestExpiry = math.min(earliestExpiry, seenAt + priv.captureDedupSec)
        end
    end
    priv.captureDedupCount = count
    if count >= priv.captureDedupMax then
        priv.captureDedupBlockedUntil = earliestExpiry + 0.01
        return false
    end
    priv.captureDedupBlockedUntil = 0
    return true
end

local function RememberCaptureDelivery(deliveryKey, now)
    if priv.captureDedup[deliveryKey] ~= nil then return true end
    if not EnsureCaptureDedupCapacity(deliveryKey, now) then return false end
    priv.captureDedup[deliveryKey] = now
    priv.captureDedupCount = priv.captureDedupCount + 1
    return true
end

-- Etat interne partage avec SyncAux.lua / SyncStrategicSites (pas d'export direct de la table).
function Overlord.Sync:GetPriv()
    return priv
end

local function MarkPostVictorySyncGuard(frontId)
    if not frontId or frontId == "" then return end
    priv.postVictorySyncGuardUntil[frontId] = GetTime() + POST_VICTORY_SYNC_GUARD
end

function Overlord.Sync:MarkPostVictorySyncGuard(frontId)
    MarkPostVictorySyncGuard(frontId)
end

-- Horodatage distant : nil au-dela de MAX_CLOCK_SKEW (paquet casse ou forge).
-- Entre +5 s et +300 s, le timestamp est ramene a l'heure serveur locale : un
-- emetteur en avance (PC decale, ou ts choisi a now+299 pour bloquer la zone)
-- ne gagne plus l'ordre LWW pendant cinq minutes contre les vraies captures.
local FUTURE_CLAMP_SKEW = 5
local function NormalizeRemoteTimestamp(ts)
    ts = tonumber(ts) or 0
    if ts ~= ts then return nil end
    if ts <= 0 then return 0 end
    local now = Overlord.ServerNow and Overlord.ServerNow() or time()
    if ts > now + MAX_CLOCK_SKEW then return nil end
    if ts > now + FUTURE_CLAMP_SKEW then return now end
    return math.floor(ts)
end
Overlord.Sync.NormalizeRemoteTimestamp = NormalizeRemoteTimestamp

function Overlord.Sync:DeterministicCaptureTieOwner(zoneId, capturedAt)
    -- Les anciens formats n'ont pas d'eventId. Pour deux captures opposees dans
    -- la meme seconde, tous les transports doivent choisir le meme resultat,
    -- independamment de l'ordre des paquets.
    local hash = math.floor(tonumber(capturedAt) or 0)
    for i = 1, #(zoneId or "") do
        hash = (hash + string.byte(zoneId, i) * i) % 2147483647
    end
    return (hash % 2 == 0) and "Alliance" or "Horde"
end

local function IsStaleCampaignTimestamp(ts)
    local lastReset = (Overlord.GetCurrentCampaignStartTs and Overlord:GetCurrentCampaignStartTs())
        or (OverlordDB and tonumber(OverlordDB.lastResetTimestamp)) or 0
    return ts and ts > 0 and lastReset > 0 and ts < lastReset
end

-- Login quarantine (1.8.2): a saved capture dated in this campaign keeps its date
-- against the first map received. The quarantine used to compare it as never
-- captured: a neighbour that had missed a capture gave its older owner back to every
-- client that logged in or reloaded next to it, and the newer capture was lost there
-- (seen in game: a keep retaken at 11:57 back to its 10:42 owner after a /reload).
-- A save without a date, or from another campaign, still yields to any map.
function Overlord.Sync:LoginSaveKeepsItsDate(zone)
    if not zone or zone._loginSyncUnconfirmed ~= true or zone._captureFinalUnattested then return false end
    if not zone.owner or zone.status == "in_progress" then return false end
    local capturedAt = tonumber(zone.capturedTime) or 0
    return capturedAt > 0 and not IsStaleCampaignTimestamp(capturedAt)
end

-- Pendant la treve post-victoire (15 min), ignorer les assauts et changements de proprietaire.
-- ZA/ZS anterieurs a la fin de treve : ne pas re-appliquer l'etat « tout Alliance » de la victoire.
local function ShouldRejectStaleTruceResetZone(zoneId, ts)
    if not OverlordDB or not zoneId or not ts or ts <= 0 then return false end
    if not Overlord.Fronts then return false end
    local _, front = Overlord.Fronts:GetZone(zoneId)
    local frontId = front and front.id
    if not frontId then return false end
    local resetEpoch = OverlordDB.frontTruceResetEpoch and tonumber(OverlordDB.frontTruceResetEpoch[frontId]) or 0
    return resetEpoch > 0 and ts < resetEpoch
end

-- Un snapshot neutre est destructeur : sans preuve de reset il ne peut pas
-- effacer une capture canonique de la campagne courante. La quarantaine login
-- et les anciens finals visuels ne sont pas des tombstones de reset.
local function CanNeutralZaReplaceCanonicalCapture(zoneId, zone, ts)
    -- L'owner d'un lease orange est un overlay, pas le socle que ZA transporte.
    -- Comparer N au snapshot stable permet de garder la wave visible sans traiter
    -- son attaquant transitoire comme une capture canonique a neutraliser.
    if zone and zone.status == "in_progress" and zone._remoteCaptureLease
        and not zone.holdAuthorityLocal and Overlord.CaptureLease
        and Overlord.CaptureLease.GetPersistableView then
        local stable = Overlord.CaptureLease:GetPersistableView(zone)
        if stable and stable ~= zone then zone = stable end
    end
    if not zone then return true end
    local capturedAt = tonumber(zone.capturedTime) or 0
    -- Owner vide mais horloge de campagne : ApplyFactionConfig a pu nil l'owner
    -- avant Restore. Un ZA N ne doit pas effacer cette capture.
    if not zone.owner and capturedAt <= 0 then return true end

    local localClock = math.max(capturedAt, tonumber(zone.updatedAt) or 0)
    local campaignStart = (Overlord.GetCurrentCampaignStartTs
        and Overlord:GetCurrentCampaignStartTs())
        or (OverlordDB and tonumber(OverlordDB.lastResetTimestamp)) or 0
    -- Donnee disque d'une ancienne campagne : le reset hebdomadaire courant
    -- suffit, notamment pendant la restauration/login. Un owner sans horloge
    -- n'est en revanche jamais efface sur la seule parole d'un ZA.
    if localClock > 0 and campaignStart > 0 and localClock < campaignStart then
        return true
    end
    if not OverlordDB or not Overlord.Fronts then return false end
    local _, front = Overlord.Fronts:GetZone(zoneId)
    local frontId = front and front.id
    local resetEpoch = frontId and OverlordDB.frontTruceResetEpoch
        and tonumber(OverlordDB.frontTruceResetEpoch[frontId]) or 0
    -- Hors login, seul un tombstone de fin de treve deja derive localement peut
    -- rendre neutre une capture courante. Depuis la conquete persistante, la
    -- fin de treve re-horodate la conquete a cet epoch : seuls les N d'anciens
    -- clients (reset complet) arrivent ici, et ils sont ecartes.
    return resetEpoch > localClock and math.abs((tonumber(ts) or 0) - resetEpoch) <= 5
end

local function ShouldRejectFrontTruceZoneChange(zoneId, owner, status, ct)
    if not OverlordDB or not zoneId or not Overlord.Fronts or not Overlord.Zones then return false end
    local _, front = Overlord.Fronts:GetZone(zoneId)
    local frontId = front and front.id
    if not frontId then return false end
    local onCooldown, _, winner = Overlord.Zones:IsOnVictoryCooldown(frontId)
    if not onCooldown or not winner then return false end
    if status == "in_progress" then return true end
    if status == "captured" and owner and owner ~= winner then return true end
    -- Pas de ZS « available » : evite de rouvrir la carte pendant la treve.
    if status == "available" then return true end
    -- Aucune capture pendant la treve : une zone du vainqueur ne peut pas avancer apres
    -- l'heure de la victoire avant la fin de treve. Un tel tampon (capitale a V + 1, la
    -- signature d'une capitale gardee) privait les retardataires de la victoire.
    ct = tonumber(ct)
    local victory = OverlordDB.frontVictories and OverlordDB.frontVictories[frontId]
    local victoryTs = victory and tonumber(victory.timestamp)
    if status == "captured" and owner == winner and ct and victoryTs then
        local cooldown = Overlord.Zones.GetVictoryCooldownSeconds
            and tonumber(Overlord.Zones:GetVictoryCooldownSeconds(victoryTs)) or 900
        -- La fenetre part du plus ancien de l'heure de victoire et du socle stable de la
        -- capitale tombee : un paquet distant ne peut pas les avancer tous les deux.
        local low = victoryTs
        local capId = Overlord.Fronts.GetEnemyCapitalId and Overlord.Fronts:GetEnemyCapitalId(winner, frontId)
        local cap = capId and select(1, Overlord.Fronts:GetZone(capId, frontId))
        local sv = cap and (Overlord.Zones.GetStableZoneView and Overlord.Zones:GetStableZoneView(cap) or cap)
        local capCt = sv and tonumber(sv.capturedTime)
        if capCt and capCt > 0 and capCt < low then low = capCt end
        if ct > low and ct < victoryTs + cooldown - 5 then return true end
    end
    return false
end

local function ShouldRejectPostVictoryZoneOwner(zoneId, owner, status, ts, source)
    -- ZA : l'entree concernee est seulement ecartee plus bas (un lot atomique refuse
    -- entier priverait les autres fronts d'un instantane honnete pendant 15 min).
    local stampCt = source ~= "ZA" and ts or nil
    if ShouldRejectFrontTruceZoneChange(zoneId, owner, status, stampCt) then return true end
    if not OverlordDB or not zoneId or not owner or not ts or ts <= 0 then return false end
    if owner ~= "Alliance" and owner ~= "Horde" then return false end
    if not Overlord.Fronts then return false end

    local _, front = Overlord.Fronts:GetZone(zoneId)
    local frontId = front and front.id
    if not frontId then return false end

    local victory = OverlordDB.frontVictories and OverlordDB.frontVictories[frontId]
    local victoryTs = victory and tonumber(victory.timestamp)
    local winner = victory and victory.faction
    if (not victoryTs or not winner) and OverlordDB.lastVictoryFrontId == frontId then
        victoryTs = tonumber(OverlordDB.lastVictoryTimestamp)
        winner = OverlordDB.lastVictoryFaction
    end
    if not victoryTs or not winner or owner == winner then return false end
    -- 2.0.2, no truce: the loser may take a point back at once; only a state dated at or
    -- before the victory (in flight from before it) is still held back.
    if ts > victoryTs and Overlord.Zones.GetVictoryCooldownSeconds
        and Overlord.Zones:GetVictoryCooldownSeconds(victoryTs) == 0 then return false end
    local inLocalGuard = GetTime() <= (priv.postVictorySyncGuardUntil[frontId] or 0)
    if not inLocalGuard then return false end

    return true
end

local srEvidencePageNonce = 0

-- Payload SR : faction + version + victoire + page de preuves demandee.
-- Modes :
--   T = territorial leger (defaut, y compris pour les clients legacy sans mode)
--   S = etats gameplay secondaires bornes, sans classement
--   F = historique complet, uniquement honore en transport direct
-- Le nonce final est ignore par les anciennes versions, mais force tous les repondeurs
-- d'une meme requete a choisir le meme bloc de lignes LOC au lieu de curseurs divergents.
local function SRPayload(requestMode, noFrontMarks)
    local vts = (OverlordDB and OverlordDB.lastVictoryTimestamp) or 0
    local vf = OverlordDB and OverlordDB.lastVictoryFaction
    local vfront = (OverlordDB and OverlordDB.lastVictoryFrontId) or ""
    local vfCode = ""
    if vf == "Alliance" then vfCode = "A"
    elseif vf == "Horde" then vfCode = "H" end
    local persistedNonce = OverlordDB and tonumber(OverlordDB.syncEvidencePageNonce)
    if persistedNonce and persistedNonce >= 0 and persistedNonce <= 2147483646 then
        srEvidencePageNonce = math.floor(persistedNonce)
    end
    srEvidencePageNonce = (srEvidencePageNonce + 1) % 2147483647
    if OverlordDB then OverlordDB.syncEvidencePageNonce = srEvidencePageNonce end
    local versionField = (Overlord.Version or "") .. "~" .. srEvidencePageNonce
    -- H (1.2.4) : historique avant-postes/forteresses seul (LO + LOC), sans carte.
    local mode = (requestMode == "F" and "F")
        or (requestMode == "S" and "S") or (requestMode == "H" and "H") or "T"
    -- 2.0.2: before the mode of a territorial request, "k" + one mark per keep or outpost
    -- we hold whole (SyncOutpost BuildOutpostKnownMarks): the answer leaves those out.
    -- Older answerers read "k...:T" as their sixth field, a territorial request.
    local marks = mode == "T" and Overlord.Sync.BuildOutpostKnownMarks
        and Overlord.Sync:BuildOutpostKnownMarks(srEvidencePageNonce) or nil
    -- 2.3.2: then "f~" + one mark per front of our map (Sync BuildFrontMarks): the answer
    -- carries only the fronts whose mark differs. Older answerers read it as their keep-marks
    -- field and the mode stays "T": a whole map, as before.
    local fronts = mode == "T" and not noFrontMarks and Overlord.Sync.BuildFrontMarks
        and Overlord.Sync:BuildFrontMarks(srEvidencePageNonce) or nil
    if fronts then mode = "f~" .. fronts .. ":" .. mode end
    if marks then mode = "k" .. marks .. ":" .. mode end
    return (Overlord.PlayerFaction or "") .. ":" .. versionField .. ":" .. vts
        .. ":" .. vfCode .. ":" .. vfront .. ":" .. mode
end

-- Accesseur public pour SRPayload (utilise par Commands.lua pour /ov sync <target>)
function Overlord.Sync:GetSRPayload(requestMode, noFrontMarks)
    return SRPayload(requestMode, noFrontMarks)
end

-- 2.0.2: a request copy the whole group or channel hears is answered to all, so the keep
-- marks are left out of it (the relay broadcast and whispers keep them: their answers go
-- to the requester alone). Done after the relay dedup, which matches the marked payload.
function Overlord.Sync:WithoutKeepMarks(data)
    if type(data) ~= "string" then return data end
    -- (2.3.2: the front marks too, "f~...", right before the mode.)
    data = data:gsub(":f~[0-9a-z]*:(%u)$", ":%1", 1)
    return (data:gsub(":k[0-9a-z]*:(%u)$", ":%1", 1))
end

-- 2.3.2: one mark per front of the map we would serve, three base-36 characters salted with the
-- request's nonce (a mark that collides once does not collide at the next request): a hash of
-- every point's served entry (BuildZoneAllSnapshotPart, the entry the map stamp reads). Fronts
-- in id order. Only outside the login and instance-exit gates: a map still waiting for its
-- first answer asks the whole map. A point with no served entry (in progress, unconfirmed)
-- hashes as "-" on both sides: its wave travels by ZS, not in the map.
Overlord.Sync.FRONT_MARK_CHARS = 3
function Overlord.Sync:FrontMarkIds()
    local ids = {}
    for id, front in pairs(Overlord.Fronts and Overlord.Fronts.Registry or {}) do
        if type(front) == "table" and type(front.zones) == "table" then ids[#ids + 1] = tostring(id) end
    end
    table.sort(ids)
    return ids
end
-- Per front: the last body hashed (see FrontMark). Weak keys: a front table dropped goes with it.
Overlord.Sync._frontMarkMemo = setmetatable({}, { __mode = "k" })
function Overlord.Sync:FrontMark(front, nonce)
    local parts = {}
    for _, zone in ipairs(front.zones or {}) do
        if zone and zone.id then
            parts[#parts + 1] = tostring(zone.id) .. "=" .. (self:BuildZoneAllSnapshotPart(zone) or "-")
        end
    end
    table.sort(parts)
    local body = table.concat(parts, ",")
    -- The hash of nonce .. "|" .. body (h = h * 33 + byte, mod M, from 5381), by parts: only the
    -- nonce changes from one call to the next, so the body's own hash (from 0) and 33^#body are
    -- kept per front until the body changes, and the prefix is folded in by one modular product
    -- (16-bit split: every step stays under 2^53). Same mark as the byte loop over the whole text.
    local M = 2147483647
    local memo = self._frontMarkMemo[front]
    if not memo or memo.body ~= body then
        local h, p = 0, 1
        for i = 1, #body do
            h = (h * 33 + body:byte(i)) % M
            p = (p * 33) % M
        end
        memo = { body = body, h = h, p = p }
        self._frontMarkMemo[front] = memo
    end
    local prefix = tostring(math.floor(tonumber(nonce) or 0)) .. "|"
    local hash = 5381
    for i = 1, #prefix do hash = (hash * 33 + prefix:byte(i)) % M end
    local high, low = math.floor(memo.p / 65536), memo.p % 65536
    hash = (((hash * high) % M * 65536 + hash * low) % M + memo.h) % M
    local size = 36 ^ self.FRONT_MARK_CHARS
    hash = hash % size
    local digits, out = "0123456789abcdefghijklmnopqrstuvwxyz", ""
    for _ = 1, self.FRONT_MARK_CHARS do
        local d = hash % 36
        out = digits:sub(d + 1, d + 1) .. out
        hash = math.floor(hash / 36)
    end
    return out
end
function Overlord.Sync:BuildFrontMarks(nonce)
    if Overlord.WaitingForSync or (Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending()) then
        return nil
    end
    -- Still waiting for a map of the network (the login gate gave up): marks equal to a
    -- neighbour's would leave it without the whole map it needs.
    if Overlord.LocalFrontAwaitingNetworkSnapshot and Overlord:LocalFrontAwaitingNetworkSnapshot() then
        return nil
    end
    local registry = Overlord.Fronts and Overlord.Fronts.Registry
    local ids = self:FrontMarkIds()
    if #ids == 0 then return nil end
    local marks = {}
    for i, id in ipairs(ids) do marks[i] = self:FrontMark(registry[id], nonce) end
    return table.concat(marks)
end
-- Answerer: the points of the fronts whose mark differs from ours, in the answer's usual order
-- (CollectSrResponseZones), or nil when the field is absent or malformed (a whole map).
function Overlord.Sync:ZonesOfDifferingFronts(field, nonce, zones)
    if type(field) ~= "string" or field:sub(1, 2) ~= "f~" then return nil end
    local body, size = field:sub(3), self.FRONT_MARK_CHARS
    local ids = self:FrontMarkIds()
    if #ids == 0 or #body ~= #ids * size or body:find("[^0-9a-z]") then return nil end
    local registry, differing = Overlord.Fronts.Registry, {}
    for i, id in ipairs(ids) do
        local front = registry[id]
        if body:sub((i - 1) * size + 1, i * size) ~= self:FrontMark(front, nonce) then
            for _, zone in ipairs(front.zones or {}) do
                if zone and zone.id then differing[zone.id] = true end
            end
        end
    end
    local subset = {}
    for _, zone in ipairs(zones or {}) do
        if zone and differing[zone.id] then subset[#subset + 1] = zone end
    end
    return subset
end
-- Receiver of a "D" map: every point of the fronts its entries name (a set of zone ids), or nil
-- when an entry names no known front (the map is refused, as a whole map with a stranger point).
function Overlord.Sync:FrontsOfZaEntries(entries)
    local fronts, points = Overlord.Fronts, {}
    if not fronts or not fronts.GetZone then return nil end
    for _, entry in ipairs(entries or {}) do
        local zoneId = tostring(entry):match("^([^:]+)")
        local _, front = fronts:GetZone(zoneId)
        if type(front) ~= "table" or type(front.zones) ~= "table" then return nil end
        for _, zone in ipairs(front.zones) do
            if zone and zone.id then points[zone.id] = true end
        end
    end
    return next(points) and points or nil
end

-- Comparaison semver simple (retourne >0 si v1 > v2, 0 si egal, <0 si v1 < v2)
local function CompareVersions(v1, v2)
    local a1, b1, c1 = tostring(v1 or ""):match("^(%d+)%.(%d+)%.?(%d*)")
    local a2, b2, c2 = tostring(v2 or ""):match("^(%d+)%.(%d+)%.?(%d*)")
    if not a1 or not a2 then return 0 end
    if c1 == "" then c1 = "0" end
    if c2 == "" then c2 = "0" end
    a1, b1, c1 = tonumber(a1), tonumber(b1), tonumber(c1)
    a2, b2, c2 = tonumber(a2), tonumber(b2), tonumber(c2)
    if a1 ~= a2 then return a1 - a2 end
    if b1 ~= b2 then return b1 - b2 end
    return c1 - c2
end

-- Message chat one-shot quand une version plus recente est vue sur le reseau.
local versionNotified = false

local function CheckRemoteVersion(remoteVersion)
    -- A plain x.y.z only: the field was printed raw, so a forged request could put a
    -- multi-line "official" notice (escape codes, a link) on every channel listener.
    if type(remoteVersion) ~= "string" or #remoteVersion > 11
        or not remoteVersion:match("^%d+%.%d+%.%d+$") then return end
    if not Overlord.Version then return end
    if CompareVersions(remoteVersion, Overlord.Version) > 0 then
        if not versionNotified then
            versionNotified = true
            Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. string.format(L.VERSION_OUTDATED, remoteVersion))
        end
    end
end
-- 2.12.1: also from a neighbour's own presence (Relay:Receive). A map request reaches few players
-- while the channel is refused, and nobody asks an older client for its map.
Overlord.Sync.CheckRemoteVersion = CheckRemoteVersion

-- 1.8.2: a client from before 1.7.0 is no longer part of the map exchange (see
-- Relay.MAP_MIN_PROTOCOL): known by its own presence, or by the version its
-- request states.
Overlord.Sync.MAP_MIN_VERSION = "1.7.0"
-- 2.0.2: from the day the truce is retired (Zones.TRUCELESS_FROM), a client that still
-- runs it is outside the map exchange too: it refuses the loser's captures for fifteen
-- minutes after a victory, then serves the whole front with a newer date, which erased
-- those captures everywhere (bench, 2026-10-14). Known by its presence ("~t0", see
-- Relay:IsOutdatedMapPeer) or by a stated version that runs the rule for sure.
Overlord.Sync.TRUCELESS_VERSION = "2.0.2"
-- 2.0.3: Hillsbrad has 10 points; an older client's maps hold another zone set and
-- each side refuses the other's whole map (see Relay map layout, "~y"). A request
-- that states an older version is not answered. Raise it with every layout change,
-- together with what moves "~y" (the zone ids, or Relay MAP_LAYOUT_SALT).
-- 2.0.8: the launch floor (Relay MAP_LAYOUT_SALT, front marks required on C and ZS).
-- 2.6.0: Tanaris, the eighth front (10 more zone ids in "~y").
-- 2.9.0: Riverglades, the ninth front; Arathi (layoutRev 2) and Tanaris redrawn.
-- 2.12.0: one front per day (Fronts DAY_TOKEN).
Overlord.Sync.MAP_LAYOUT_VERSION = "2.12.0"
-- The oldest version whose keep and outpost history request (SR "H") is answered.
Overlord.Sync.HISTORY_MIN_VERSION = "2.6.0"
function Overlord.Sync:IsOutdatedMapPeer(name, version)
    -- The version a request states decides alone (2.0.3: unless the requester's own
    -- presence says another map layout): a player who has just updated is still known
    -- by its previous presence until its next one is heard.
    if type(version) == "string" and version:match("^%d+%.%d+%.%d+$") then
        if CompareVersions(version, self.MAP_MIN_VERSION) < 0 then return true end
        if CompareVersions(version, self.MAP_LAYOUT_VERSION) < 0 then return true end
        -- At or above the floor, a later layout change (its presence says another
        -- layout) is still outside: its maps and ours would be refused both ways.
        local relay = Overlord.Relay
        if relay and relay.PeerLayoutDiffers and relay:PeerLayoutDiffers(name) then return true end
        -- (With this floor at or above TRUCELESS_VERSION, the truce line below can only
        -- return false; it stays so the truce rule still reads, and is tested, on its own.)
        local retired = Overlord.Zones and Overlord.Zones.IsTruceRetired and Overlord.Zones:IsTruceRetired()
        if not retired or CompareVersions(version, self.TRUCELESS_VERSION) >= 0 then return false end
    end
    local net = Overlord.Relay
    return net ~= nil and net.IsOutdatedMapPeer ~= nil and net:IsOutdatedMapPeer(name) == true
end
local function NoteOutdated(what)
    local stats = Overlord.Relay and Overlord.Relay.stats
    if stats then stats[what] = (stats[what] or 0) + 1 end
end

-- Capture vue en observateur distant : dernier ZS peut manquer (throttle BNet/canaux).
-- Un SR groupe/canal rafraichit ZA/ZS sans attendre approach-proximity (throttle global anti-spam).
local lastStaleObserverPoll = 0
local STALE_OBSERVER_POLL_INTERVAL = 22
local STALE_OBSERVER_POLL_INTERVAL_LARGE = 32
local STALE_CAPITAL_OBSERVER_POLL_INTERVAL = 55

function Overlord.Sync:PollIfStaleObserverInProgress(secondsSinceZs, zone)
    local pollInterval
    if zone and zone.isCapital then
        pollInterval = STALE_CAPITAL_OBSERVER_POLL_INTERVAL
    elseif self:IsLargeEvent() then
        pollInterval = STALE_OBSERVER_POLL_INTERVAL_LARGE
    else
        pollInterval = STALE_OBSERVER_POLL_INTERVAL
    end
    if Overlord.InstanceSuspended or not secondsSinceZs or secondsSinceZs < pollInterval then return end
    local now = GetTime()
    if now - lastStaleObserverPoll < pollInterval then return end
    lastStaleObserverPoll = now
    self:SendSyncRequest()
end

-- Filtre CHAT_MSG_SYSTEM restreint (voir InstallWhisperOfflineChatFilter) : masque uniquement les erreurs
-- Blizzard du type hors-ligne correlees aux whispers addon Overlord (recentAddonWhispers).
-- Le canal de faction et les amis Battle.net (ponts du relais) completent la couverture.


local EK_DEDUP_WINDOW    = 8

-- Dedup croisee K/EK a cout strictement borne. L'ancien sweep des deux tables
-- toutes les 30 s pouvait visiter des dizaines de milliers de cles apres une
-- rafale multi-emetteurs. Une liste TTL ordonnee garde lookup/admission O(1),
-- purge au plus un petit quota, et n'evince jamais une preuve encore valide.
function Overlord.Sync:NewBoundedSessionLedger(maxEntries, reserve, ttl)
    local state = {
        nodes = {}, head = nil, tail = nil, count = 0,
        max = math.max(1, math.floor(tonumber(maxEntries) or 1)),
        reserve = math.max(0, math.floor(tonumber(reserve) or 0)),
        ttl = math.max(0.01, tonumber(ttl) or EK_DEDUP_WINDOW),
        maintenanceVisits = 0,
    }
    function state:Remove(node)
        if not node then return end
        if node.previous then node.previous.next = node.next else self.head = node.next end
        if node.next then node.next.previous = node.previous else self.tail = node.previous end
        self.nodes[node.key] = nil
        self.count = math.max(0, self.count - 1)
        node.previous, node.next = nil, nil
    end
    function state:Prune(now, budget)
        local removed = 0
        local limit = math.max(1, math.floor(tonumber(budget) or 1))
        while self.head and removed < limit do
            self.maintenanceVisits = self.maintenanceVisits + 1
            if now - (tonumber(self.head.timestamp) or 0) < self.ttl then break end
            self:Remove(self.head)
            removed = removed + 1
        end
        return removed
    end
    function state:Get(key, now, maxAge)
        local node = self.nodes[key]
        if not node then return nil end
        if now - (tonumber(node.timestamp) or 0) >= (tonumber(maxAge) or self.ttl) then
            self:Remove(node)
            return nil
        end
        return node.value
    end
    function state:CanRemember(key, now, allowReserve)
        if self.nodes[key] then return true end
        self:Prune(now, 8)
        local limit = self.max + (allowReserve and self.reserve or 0)
        return self.count < limit
    end
    function state:Remember(key, value, now, allowReserve)
        local node = self.nodes[key]
        if node then
            node.timestamp, node.value = now, value
            if node ~= self.tail then
                if node.previous then node.previous.next = node.next else self.head = node.next end
                if node.next then node.next.previous = node.previous end
                node.previous, node.next = self.tail, nil
                if self.tail then self.tail.next = node end
                self.tail = node
            end
            return true
        end
        if not self:CanRemember(key, now, allowReserve) then return false end
        node = { key = key, value = value, timestamp = now, previous = self.tail }
        if self.tail then self.tail.next = node else self.head = node end
        self.tail = node
        self.nodes[key] = node
        self.count = self.count + 1
        return true
    end
    function state:HasAtLeast(now, threshold)
        local count = 0
        local node = self.tail
        while node and now - (tonumber(node.timestamp) or 0) < self.ttl do
            count = count + 1
            if count >= threshold then return true end
            node = node.previous
        end
        return false
    end
    function state:Clear()
        wipe(self.nodes)
        self.head, self.tail, self.count = nil, nil, 0
    end
    return state
end

local recentEKs = Overlord.Sync:NewBoundedSessionLedger(1000, 0, EK_DEDUP_WINDOW)
priv.zsPayloadDedup = Overlord.Sync:NewBoundedSessionLedger(500, 0, priv.zsPayloadDedupSec)
priv.zaPendingSenderWindows = Overlord.Sync:NewBoundedSessionLedger(500, 0, 30)

-- Compteur de joueurs Overlord actifs a proximite (incremente par chaque message addon recu)
-- Sert a detecter les events massifs SANS raid (80 joueurs sans groupe)
local NEARBY_WINDOW = 60
local LARGE_EVENT_THRESHOLD = 15
local nearbyAddonTimestamps = Overlord.Sync:NewBoundedSessionLedger(576, 0, NEARBY_WINDOW)


-- Cache du resultat IsLargeEvent : evite d'iterer ~200 entries 10-20x/s en 100v100
local cachedIsLarge = false
local cachedIsLargeTime = 0
local IS_LARGE_CACHE_TTL = 2

-- Cache du nom complet du joueur (ne change jamais en session)
local cachedPlayerFullName = nil

local function RecordNearbySender(sender)
    if not sender or sender == "" then return end
    local key = tostring(sender):lower()
    if Overlord.Sync.GetCaptureContributorDedupKey then
        local dedupKey = Overlord.Sync:GetCaptureContributorDedupKey(sender)
        if dedupKey and dedupKey ~= "" then key = dedupKey:lower() end
    end
    local now = GetTime()
    nearbyAddonTimestamps:Remember(key, now, now, false)
end

function Overlord.Sync:Initialize()
    if Overlord.Relay then Overlord.Relay:Start() end
    -- Restaure le flag de victoire depuis la DB (TV-2 : evite le re-fire apres /reload).
    -- Si une victoire a eu lieu apres le dernier reset hebdo, la campagne est terminee.
    if OverlordDB then
        local front = Overlord.Fronts and Overlord.Fronts:GetCurrentFront()
        local frontVictory = front and OverlordDB.frontVictories and OverlordDB.frontVictories[front.id]
        local lastVts   = (frontVictory and frontVictory.timestamp) or 0
        local lastReset = OverlordDB.lastResetTimestamp   or 0
        if front and lastVts > 0 and lastVts >= lastReset then
            priv.totalVictoryAnnounced[front.id] = true
        end
        for frontId, victory in pairs(OverlordDB.frontVictories or {}) do
            local victoryTs = math.floor(tonumber(victory and victory.timestamp) or 0)
            if victoryTs > 0 and victoryTs >= lastReset then
                -- Une victoire deja persistee avant ce chargement ne doit pas
                -- refaire apparaitre l'ecran via le replay TV d'une future SR.
                priv.totalVictoryDeliveredAt[frontId] = victoryTs
            end
        end
    end

    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)

    -- Installer avant le burst login (+0,25 s). Attendre une seconde laissait toutes les
    -- cibles communautaires stale produire le spam Blizzard "No player named ...".
    -- Le helper possede deja son propre retry si ChatFrame n'est pas encore pret.
    if self.InstallWhisperOfflineChatFilter then
        self:InstallWhisperOfflineChatFilter()
    end

    priv.groupSyncStatePrimed = true
    priv.wasGroupedForSync = IsInGroup and IsInGroup() or false
    -- CHAT_MSG_CHANNEL_NOTICE (2.1.1, seul moyen de voir un refus du serveur) : en arene/BG,
    -- ses arguments peuvent etre proteges et une simple comparaison Lua peut ouvrir une
    -- erreur. Jamais lu en instance (voir plus bas), et jamais compare avant canaccessvalue
    -- (Sync:OnChannelNotice). La boucle StartChannelRetryLoop() rejoint le canal si necessaire.
    syncFrame:SetScript("OnEvent", function(_, event, ...)
        -- Every addon's messages arrive here: drop the other prefixes before any
        -- other work (IsInInstance included).
        if event == "CHAT_MSG_ADDON" or event == "BN_CHAT_MSG_ADDON" then
            local prefix = ...
            -- A protected value cannot be ours (and comparing it may raise).
            if canaccessvalue and not canaccessvalue(prefix) then return end
            if prefix ~= PREFIX or Overlord.RulesetHold then return end
        end
        -- Une entree en instance pendant une migration ferme le transport
        -- immediatement, avant que le pipeline puisse appeler Suspend().
        if Overlord.InstanceSuspended or IsInInstance() then return end
        if event == "CHAT_MSG_ADDON" then
            Overlord.Sync:OnAddonMessage(...)
        elseif event == "BN_CHAT_MSG_ADDON" then
            local prefix, text, _, senderID = ...
            if prefix == PREFIX and text and text ~= "" then
                Overlord.Sync:OnBNetMessage(text, senderID)
            end
        elseif event == "GROUP_ROSTER_UPDATE" then
            Overlord.Sync:OnGroupChanged()
        elseif event == "NAME_PLATE_UNIT_ADDED" then
            Overlord.Sync:OnNameplateAdded(...)
        elseif event == "CHANNEL_PASSWORD_REQUEST" then
            Overlord.Sync:OnChannelJoinRefused(...)
        elseif event == "CHAT_MSG_CHANNEL_NOTICE" or event == "CHAT_MSG_CHANNEL_NOTICE_USER" then
            if Overlord.Sync.OnChannelNotice then Overlord.Sync:OnChannelNotice(...) end
        end
    end)
    -- Cold /reload en arene : preparer le protocole mais ne jamais ouvrir ses
    -- handlers avant la sortie autoritaire. Resume() reinstalle ces events.
    if not Overlord.InstanceSuspended and not IsInInstance() then
        syncFrame:RegisterEvent("CHAT_MSG_ADDON")
        syncFrame:RegisterEvent("BN_CHAT_MSG_ADDON")
        syncFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
        syncFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
        pcall(syncFrame.RegisterEvent, syncFrame, "CHANNEL_PASSWORD_REQUEST")
        pcall(syncFrame.RegisterEvent, syncFrame, "CHAT_MSG_CHANNEL_NOTICE")
        pcall(syncFrame.RegisterEvent, syncFrame, "CHAT_MSG_CHANNEL_NOTICE_USER")
        -- Seat pads of 2.0.8-2.3.0 left by a /reload (a temporary channel outlives a
        -- /reload, not a logout): swept once the network is set up, outside instances only,
        -- and never able to stop the rest of the start.
        if self.ReleaseChannelPads then pcall(self.ReleaseChannelPads, self, true) end
    end
end

-- Rejoint le canal Overlord (avec retry exponentiel, max 4 tentatives)
-- Au succes : envoie un SR immediat + 2 SR différés (15s, 35s) pour maximiser les chances d'avoir une reponse
-- frameID = 0 : canal invisible (pas attache a un onglet chat), sync uniquement via addon messages
function Overlord.Sync:JoinChannel(attempt, generation)
    -- The game answered our join with a request of its own: no join is tried again by
    -- itself (see OnChannelJoinRefused). Inside anyway: forgotten.
    if priv.channelClosed then
        if (GetChannelName(ChannelName()) or 0) > 0 then
            priv.channelClosed = nil
        else
            return
        end
    end
    -- 2026-12-07: no campaign channel while the campaign is still being confirmed at login (the
    -- hold's end joins it, Core StartLoginSync): the wrong one's member list never shows us.
    if Overlord.RulesetHold then return end
    attempt = attempt or 1
    if not generation then
        local existingId = GetChannelName(ChannelName())
        if existingId and existingId > 0 then return end
        -- Core, Resume et le ticker peuvent tous demander un join au meme moment.
        -- Une seule chaine possede les retries et les SR +15/+35.
        if self._joinChannelAttemptPending then return end
        -- 2.2.2: a chain refused lately waits its turn (NoteJoinChainEnd), whoever asks.
        if self.JoinRetryHeld and self:JoinRetryHeld() then return end
        self._joinChannelGeneration = (tonumber(self._joinChannelGeneration) or 0) + 1
        generation = self._joinChannelGeneration
        self._joinChannelAttemptPending = generation
        -- 2.3.0: once the channel was refused (this session, or saved within CHANNEL_REFUSED_MEMORY:
        -- a login, a /reload, an instance left), a chain is a single plain join: no pads, no leaves,
        -- no second try. A refused chain is up to 16 joins and leaves, and the game answers them
        -- with a red "You're doing that too fast" (players' reports, 2026-11-08). The calm wait for
        -- the game's own channels stays: it reads the list and joins nothing.
        self._joinChainLight = self.ChannelRefusedLately and self:ChannelRefusedLately() or false
    elseif self._joinChannelAttemptPending ~= generation then
        return
    end

    local function FinishJoinAttempt()
        if self._joinChannelAttemptPending == generation then
            self._joinChannelAttemptPending = nil
        end
    end
    if attempt > (self._joinChainLight and 1 or 4) then
        FinishJoinAttempt()
        if self.NoteJoinChainEnd then self:NoteJoinChainEnd(false) end
        return
    end
    -- 2.0.8: where it lands (SyncAux ChannelSeatStep): after the player's channels (their
    -- list calm for 2 s, 30 s at most), so ours never takes a number of theirs.
    -- An unexpected error in the seat never holds the join: plain join.
    if attempt == 1 then
        local seated, go = pcall(self.ChannelSeatStep, self, generation)
        if seated and not go then return end
        if not seated then
            if self._channelSeat and self._channelSeat.generation == generation then
                self._channelSeat.phase = "go"
            end
        end
    end
    -- 2.2.2: spaced from our other channel operations and kept off a zone change.
    if self.TakeChannelOp and not self:TakeChannelOp() then
        C_Timer.After(math.max(0.1, self:ChannelOpWait()), function()
            local sync = Overlord.Sync
            if sync._joinChannelAttemptPending ~= generation then return end
            -- (2.5.4: or the game already says "instance", before our own suspension.)
            if Overlord.InstanceSuspended or (sync.InsideInstance and sync:InsideInstance()) then
                FinishJoinAttempt()
                return
            end
            sync:JoinChannel(attempt, generation)
        end)
        return
    end
    -- frameID 0 = canal invisible (les joueurs ne voient pas le canal dans leur chat)
    -- WoW 12.0.5 : securecall pour ne pas taint le systeme de chat
    securecall(JoinChannelByName, ChannelName(), nil, 0, 0)
    if self.NoteChannelOp then self:NoteChannelOp("join channel") end
    C_Timer.After(3 * attempt, function()
        if Overlord.Sync._joinChannelAttemptPending ~= generation then return end
        if Overlord.InstanceSuspended or (Overlord.Sync.InsideInstance and Overlord.Sync:InsideInstance()) then
            FinishJoinAttempt()
            return
        end
        local id = GetChannelName(ChannelName())
        if id and id > 0 then
            FinishJoinAttempt()
            if Overlord.Sync.NoteJoinChainEnd then Overlord.Sync:NoteJoinChainEnd(true) end
            -- 2.8.7: landed on /1 ahead of the game's General: General gets its /1 back (SyncAux).
            pcall(Overlord.Sync.GiveBackGeneralSeat, Overlord.Sync, id)
            -- (2.0.2: after the truce's retirement, one neighbour heard as updated instead
            -- of a broadcast, see SendLoginMapPeerRequest.)
            if not Overlord.Sync:SendLoginMapPeerRequest() then Overlord.Sync:SendSyncRequest() end
            -- Relances SR a 15s et 35s pour les late-joiners (au cas ou personne ne repond au premier)
            C_Timer.After(15, function()
                if Overlord.InstanceSuspended
                    or Overlord.Sync._joinChannelGeneration ~= generation then return end
                if (Overlord.Sync:GetChannelId() or Overlord.Sync._channelRefusedAt)
                    and not Overlord.Sync:SendLoginMapPeerRequest() then
                    Overlord.Sync:SendSyncRequest()
                end
            end)
            C_Timer.After(35, function()
                if Overlord.InstanceSuspended
                    or Overlord.Sync._joinChannelGeneration ~= generation then return end
                if (Overlord.Sync:GetChannelId() or Overlord.Sync._channelRefusedAt)
                    and not Overlord.Sync:SendLoginMapPeerRequest() then
                    Overlord.Sync:SendSyncRequest()
                end
            end)
        else
            Overlord.Sync:JoinChannel(attempt + 1, generation)
        end
    end)
end

-- The game answered a join of our channel with a request of its own, shown to the
-- player in a dialog that takes the keyboard, once per try. Joining stops there for
-- the session: the next tries are a login, a /reload or the way out of an instance,
-- never a timer. Any other channel's request is none of our business.
function Overlord.Sync:OnChannelJoinRefused(name)
    if canaccessvalue and not canaccessvalue(name) then return end
    if type(name) ~= "string" or name:upper() ~= ChannelName():upper() then return end
    if (GetChannelName(ChannelName()) or 0) > 0 then return end
    if priv.channelClosed then return end
    priv.channelClosed = true
    self._joinChannelAttemptPending = nil
    if not priv.channelClosedTold then
        priv.channelClosedTold = true
        Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. ((L and L.CHANNEL_CLOSED_NOTICE)
            or "Overlord cannot reach the other players of this realm right now. Leaving an instance, or /reload later, tries again."))
    end
    local finder = Overlord.GroupFinder
    if finder and finder.Touch then finder:Touch() end
end

-- Refused that way and still outside, or (2.1.1) inside and refused by the server.
function Overlord.Sync:IsChannelClosed()
    return self._channelRefusedAt ~= nil or (priv.channelClosed == true and not self:GetChannelId())
end

-- Relance periodique du join canal (toutes les 60s) si on n'est pas dedans (evite de rester desync si le join a rate au chargement)
local channelRetryTicker = nil
function Overlord.Sync:StartChannelRetryLoop()
    if channelRetryTicker then channelRetryTicker:Cancel() end
    channelRetryTicker = C_Timer.NewTicker(60, function()
        if not Overlord.IsInitialized then return end
        -- 2.2.0: a seat pad whose leave the server refused ("you are going too fast") stayed in
        -- the player's channel list for the session (seen in game 2026-11-06): swept again here
        -- while no join is under way.
        -- (2.2.2: seated, even while the server refuses what we send there: GetChannelId is nil
        -- then, and the sweep never ran for the very players whose pad leaves were refused.)
        if Overlord.Sync:GetJoinedChannelId() then
            -- (Only while seated: a sweep never meets a join started in the same tick.)
            if not Overlord.InstanceSuspended and not Overlord.Sync._joinChannelAttemptPending
                and not Overlord.Sync._channelPads then
                pcall(Overlord.Sync.ReleaseChannelPads, Overlord.Sync, true)
            end
            priv.channelClosed = nil    -- inside: a refusal met earlier no longer stands
            return
        end
        Overlord.Sync:JoinChannel(1)
    end)
end

function Overlord.Sync:StopChannelRetryLoop()
    if channelRetryTicker then
        channelRetryTicker:Cancel()
        channelRetryTicker = nil
    end
end

-- Cooldown global BNet SR : evite d'envoyer 50 msgs BNet en 35s a l'init
-- (JoinChannel retry + ticker + StartPeriodicChannelSync = 5 vagues de 10 msgs)
local lastBNetSRBroadcast = 0
local BNET_SR_COOLDOWN = 25
local BNET_SR_COOLDOWN_LARGE = 120

-- Envoi centralise d'une Sync Request : diffusion relais (tous les clients Overlord),
-- puis copies directes groupe/canal/Battle.net sauf opts.targetedOnly.
function Overlord.Sync:SendSyncRequest(opts)
    opts = opts or {}
    -- Une demande automatique ne doit jamais faire trier/reconstruire le classement
    -- entier chez chaque receveur. Le mode complet est reserve aux actions explicites
    -- et ne sera de toute facon honore qu'en whisper/BNet par OnSyncRequest.
    local requestMode = opts.fullResponse == true and "F"
        or (opts.stateResponse == true and "S") or "T"
    local payload = SRPayload(requestMode)
    if Overlord.Relay then
        if opts.betaTarget then
            local sent = Overlord.Relay:Send("SR", payload, opts.betaTarget)
            if sent then self:NoteMapAsked(opts.betaTarget) end
            if sent and self.NoteOutpostClaimPeer then self:NoteOutpostClaimPeer(opts.betaTarget, payload) end
            if sent and requestMode == "F" then
                self:ExpectDirectFullLeaderboardResponse(opts.betaTarget)
            end
            return sent
        end
        Overlord.Relay:Broadcast("SR", payload)
    end
    -- Une SR locale partagee remplit deja le role de la prochaine vague periodique.
    -- La noter avant les transports evite qu'un ticker decale de quelques secondes
    -- emette la meme demande une seconde fois.
    if Overlord.InActiveFront and not opts.targetedOnly then
        self._lastActivePeriodicSrAt = GetTime()
    end
    if not opts.targetedOnly then
        self:Send("SR", payload)
        if (IsInRaid() or IsInGroup()) and self:GetChannelId() then
            self:SendToChannel("SR", payload, opts.criticalChannel == true)
        end
    end
    if not opts.targetedOnly and Overlord.InActiveFront then
        local now = GetTime()
        local bnetSRCooldown = self:IsLargeEvent() and BNET_SR_COOLDOWN_LARGE or BNET_SR_COOLDOWN
        if now - lastBNetSRBroadcast >= bnetSRCooldown then
            lastBNetSRBroadcast = now
            self:SendToBNetFriends("SR", payload)
        end
    end
end

-- Au /reload, le premier SR partait souvent avant que le canal de faction soit
-- pret. Ces essais courts couvrent le chargement progressif des transports ; le
-- relais deduplique les demandes identiques (2 s).
function Overlord.Sync:StartLoginCaptureSyncBurst()
    -- Le rattrapage periodique de carte n'etait arme qu'a la fin de la gate login :
    -- une premiere ZA qui la fermait en moins d'une seconde le laissait eteint toute
    -- la session. Idempotent (drapeau _mapCatchupArmed).
    if self.SchedulePeriodicMapCatchup then self:SchedulePeriodicMapCatchup() end
    self._loginCaptureSyncBurstGeneration =
        (tonumber(self._loginCaptureSyncBurstGeneration) or 0) + 1
    local generation = self._loginCaptureSyncBurstGeneration
    local delays = { 0.25, 2.5, 6.5, 12.0 }
    local askedAtLogin = {}
    for attempt, delay in ipairs(delays) do
        C_Timer.After(delay, function()
            if not Overlord.Sync
                or Overlord.Sync._loginCaptureSyncBurstGeneration ~= generation
                or Overlord.InstanceSuspended or IsInInstance() then return end
            if Overlord.IsLoginCaptureSyncGateActive
                and not Overlord:IsLoginCaptureSyncGateActive() then return end
            -- 2.0.2, from the day the truce is retired: the map answers of neighbours whose
            -- presence was not heard yet are not taken (SyncRelay IsOutdatedMapPeer), and
            -- right after a login none is. A broadcast here made about two of them build a
            -- whole map for nothing; ask one neighbour heard as updated instead, if any
            -- (presences come within two minutes, each one pulled when its map differs).
            if not Overlord.Sync:SendLoginMapPeerRequest(askedAtLogin) then
                Overlord.Sync:SendSyncRequest({
                    criticalChannel = true,
                    -- La gate login ne demande que la carte. Une reponse ladder complete
                    -- multiplie les copies/tri O(N) lors des reloads collectifs.
                })
            end
            if attempt == #delays and Overlord.Sync.SendLoginCatchupSync
                and Overlord:IsLoginCaptureSyncGateActive() then
                -- Dernier filet petit-comite : au dernier essai, recontacter chaque membre
                -- en ligne plutot que d'attendre le rattrapage historique a 45 s.
                Overlord.Sync:SendLoginCatchupSync()
            end
        end)
    end
    -- La gate cartographique et le filet communautaire ont des contrats distincts.
    -- Une premiere SR:T peut fermer ZA en moins d'une seconde ; elle ne doit pas annuler
    -- l'unique relance cross-realm du login hors front. Cette vague territoriale est ciblee
    -- vers un seul membre communaute, repartie par le curseur local, et reste donc bornee
    -- lors des /reload collectifs.
    C_Timer.After(16 + math.random() * 4, function()
        if not Overlord.Sync
            or Overlord.Sync._loginCaptureSyncBurstGeneration ~= generation
            or Overlord.InstanceSuspended or IsInInstance()
            or Overlord.InActiveFront then return end
        if not Overlord.Sync:SendLoginMapPeerRequest(askedAtLogin) then
            Overlord.Sync:SendSyncRequest({
                targetedOnly = true,
            })
        end
    end)
    -- Une campagne deja alimentee converge par K/LK/LC sans aucun travail global.
    -- Le seul cas dormant (client neuf, campagne vide) recoit plus tard UNE SR:F
    -- directe, bornee et persistante ; jamais de F sur groupe/canal/communaute.
    if self.ScheduleLoginLeaderboardHistoryCatchUp then
        self:ScheduleLoginLeaderboardHistoryCatchUp()
    end
end

-- A la sortie d'instance, le premier pair joignable est souvent un membre du
-- groupe qui possede exactement la meme vieille carte. Cette reponse peut fermer
-- la gate, mais ne doit pas annuler les essais suivants vers le canal/relais : la
-- capture et le TV reels ont eu lieu pendant que CHAT_MSG_ADDON etait suspendu.
function Overlord.Sync:StartInstanceCaptureSyncBurst()
    self._instanceCaptureSyncBurstGeneration =
        (tonumber(self._instanceCaptureSyncBurstGeneration) or 0) + 1
    local generation = self._instanceCaptureSyncBurstGeneration
    local delays = { 0.25, 2.5, 6.5, 12.0 }
    self._instanceCaptureSyncBurstUntil = GetTime() + 18
    for attempt, delay in ipairs(delays) do
        C_Timer.After(delay, function()
            if not Overlord.Sync
                or Overlord.Sync._instanceCaptureSyncBurstGeneration ~= generation
                or Overlord.InstanceSuspended or IsInInstance() then return end
            Overlord.Sync:SendSyncRequest({
                criticalChannel = true,
                targetedOnly = true,
            })
        end)
    end
end

-- SR legere quand on consulte un front inactif (carte monde ou onglet panneau).
-- Canal/groupe seulement : pas de burst communaute/BNet (cf. SendSyncRequest).
local CONSULT_FRONT_SR_COOLDOWN = 60
local lastConsultFrontSR = {}

function Overlord.Sync:RequestConsultFrontSync(frontId)
    if not frontId or type(frontId) ~= "string" or frontId == "" then return end
    if Overlord.InstanceSuspended then return end
    if Overlord.WaitingForSync
        or (Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending()) then
        return
    end
    if self.IsLargeEvent and self:IsLargeEvent() then return end
    local activeId = Overlord.Fronts and Overlord.Fronts.activeFrontId
    if activeId and frontId == activeId then return end
    local now = GetTime()
    local last = lastConsultFrontSR[frontId] or 0
    if now - last < CONSULT_FRONT_SR_COOLDOWN then return end
    lastConsultFrontSR[frontId] = now
    local payload = SRPayload("T")
    self:Send("SR", payload)
    if IsInRaid() or IsInGroup() then
        self:SendToChannel("SR", payload)
    end
end

-- Retourne le canal prioritaire : groupe (cross-realm) > channel (realm uniquement)
function Overlord.Sync:GetChannelId()
    -- 2.1.1: the server refuses what we send there (SyncGuild.lua): for every sender, there
    -- is no channel. A probe takes it back when the server does.
    if self._channelRefusedAt then return nil end
    local id = GetChannelName(ChannelName())
    if id and id > 0 then return id end
    return nil
end

-- We are in the channel, whether or not it carries anything.
function Overlord.Sync:GetJoinedChannelId()
    local id = GetChannelName(ChannelName())
    if id and id > 0 then return id end
    return nil
end

function Overlord.Sync:GetChannelBaseName() return ChannelName() end

-- Forever : base Prenom Nom. Un suffixe -Royaume d'API est ignore, jamais recolle.
function Overlord.Sync:ForeverCharacterBase(name)
    name = self:NormalizeContributorFullName(name) or name
    if type(name) ~= "string" then return nil end
    name = name:match("^[ \t\r\n]*(.-)[ \t\r\n]*$") or ""
    if name == "" or #name > 80 then return nil end
    local hyphen = name:find("-", 1, true)
    local base = hyphen and name:sub(1, hyphen - 1) or name
    base = (base:match("^[ \t\r\n]*(.-)[ \t\r\n]*$") or ""):gsub("[ \t\r\n]+", " ")
    if base == "" then return nil end
    return base
end

-- Identite canonique Forever : "Prenom Nom". Nil si le nom n'est pas complet.
-- Memo borne des fonctions pures de nom (resultat identique, recalcule ~25
-- operations de chaine a chaque appel ; des dizaines d'appels par message recu).
-- Stocke sur l'objet : le chunk Sync.lua est proche de la limite de 200 locals.
-- 32768 entries: a ladder pass over 10-20k names used to wipe a 2048-entry memo
-- many times per pass, recomputing every name (perf audit 2026-10-01).
-- 1.8.0: ONE memo for the three functions (they see the same names): values[name]
-- packs three independent states in base 3 / 9, so a name costs one table slot
-- instead of three (about 1-2.6 MB at 10-20k players). Digit 0 = not computed.
--   v % 3: IsForeverCharacterName (1 true, 2 false)
--   (v % 9 - v % 3) / 3: HasForeverNameCase (1 true, 2 false)
--   (v - v % 9) / 9: CanonicalForeverName (1 = the name itself, 2 = nil,
--     3 = another string kept in canon[name])
-- A new name past the limit starts a fresh memo; an update never does.
function Overlord.Sync:_NameMemoWrite(name, slot, digit, canon)
    local memo = self._nameMemo
    local v = memo and memo.values[name]
    if v == nil then
        if not memo or memo.n >= 32768 then
            memo = { n = 0, values = {}, canon = {} }
            self._nameMemo = memo
        end
        memo.n, v = memo.n + 1, 0
    end
    if slot == 1 then v = v - v % 3 + digit
    elseif slot == 2 then v = v - (v % 9 - v % 3) + 3 * digit
    else v = v % 9 + 9 * digit end
    memo.values[name] = v
    if slot == 3 then memo.canon[name] = digit == 3 and canon or nil end
end

function Overlord.Sync:CanonicalForeverName(name)
    local memo = type(name) == "string" and self._nameMemo or nil
    local v = memo and memo.values[name]
    if v then
        local digit = (v - v % 9) / 9
        if digit == 1 then return name end
        if digit == 2 then return nil end
        if digit == 3 and memo.canon[name] then return memo.canon[name] end
    end
    local base = self:ForeverCharacterBase(name)
    local result = base and self:IsForeverCharacterName(base) and base or nil
    if type(name) == "string" then
        self:_NameMemoWrite(name, 3, result == nil and 2 or result == name and 1 or 3, result)
    end
    return result
end

function Overlord.Sync:CanonicalForeverNameFromUnit(unit)
    if not unit then return nil end
    -- Valider chaque source : une chaine non vide peut n'etre que le prenom.
    local canon = self:CanonicalForeverName(Overlord:SafeGetUnitName(unit, true))
    if canon then return canon end
    return self:CanonicalForeverName(Overlord:SafeUnitName(unit))
end

function Overlord.Sync:GetPlayerFullName()
    if cachedPlayerFullName then return cachedPlayerFullName end
    -- Sur la beta, UnitName peut omettre le nom de famille alors que
    -- GetUnitName fournit encore l'identite complete. Ne pas bloquer les
    -- barrieres de login sur la seule premiere API.
    local canon = self:CanonicalForeverNameFromUnit("player")
    if not canon then return "" end
    cachedPlayerFullName = canon
    return canon
end

-- Forever : Prenom Nom uniquement. Un token unique ou un Nom-Royaume Retail est refuse.
function Overlord.Sync:IsValidPlayerName(name)
    return self:IsForeverCharacterName(name)
end

-- Forever : identite personnage = Prenom Nom (un seul espace).
-- Un -Royaume eventuel (API) est ignore, il ne fait pas partie de l'identite.
function Overlord.Sync:IsForeverCharacterName(name)
    if type(name) ~= "string" then return false end
    local memo = self._nameMemo
    local v = memo and memo.values[name]
    local digit = v and v % 3
    if digit == 1 then return true end
    if digit == 2 then return false end
    local result = self:_IsForeverCharacterNameUncached(name) == true
    self:_NameMemoWrite(name, 1, result and 1 or 2)
    return result
end

function Overlord.Sync:_IsForeverCharacterNameUncached(name)
    name = self:NormalizeContributorFullName(name) or name
    if type(name) ~= "string" or name == "" or #name > 80 then return false end
    if name ~= (name:match("^[ \t\r\n]*(.-)[ \t\r\n]*$") or "") then return false end
    if name:find("[%c|:]") then return false end
    local hyphen = name:find("-", 1, true)
    if hyphen and (hyphen == 1 or hyphen == #name
        or name:find("-", hyphen + 1, true)) then return false end
    local base = hyphen and name:sub(1, hyphen - 1) or name
    base = (base:match("^[ \t\r\n]*(.-)[ \t\r\n]*$") or ""):gsub("[ \t\r\n]+", " ")
    local given, family = base:match("^([^ ]+) ([^ ]+)$")
    if not given or not family then return false end
    if not self:IsValidPlayerNameSegment(given, 24, false)
        or not self:IsValidPlayerNameSegment(family, 24, false) then
        return false
    end
    local lower = given:lower()
    if lower == "unknown" or lower == "inconnu" or lower == "unbekannt"
       or lower == "desconocido" or lower == "desconhecido" then
        return false
    end
    return true
end

-- Valide un segment UTF-8 sans dependre des classes de caracteres de Lua 5.1,
-- qui ne reconnaissent que l'ASCII. Les caracteres ASCII sont volontairement
-- limites aux lettres/apostrophe (et aux chiffres dans le royaume) ; les suites UTF-8 surlongues,
-- tronquees et les surrogate code points sont refusees.
function Overlord.Sync:IsValidPlayerNameSegment(segment, maxBytes, allowDigits)
    if type(segment) ~= "string" or segment == ""
        or #segment > math.floor(tonumber(maxBytes) or 64) then return false end
    local i, length = 1, #segment
    while i <= length do
        local b1 = string.byte(segment, i)
        if b1 < 128 then
            local asciiAllowed = (b1 >= 65 and b1 <= 90)
                or (b1 >= 97 and b1 <= 122)
                or (allowDigits == true and b1 >= 48 and b1 <= 57) or b1 == 39
            if not asciiAllowed then return false end
            i = i + 1
        else
            local needed, b2Min, b2Max = 0, 128, 191
            if b1 >= 194 and b1 <= 223 then
                needed = 1
            elseif b1 >= 224 and b1 <= 239 then
                needed = 2
                if b1 == 224 then b2Min = 160 end
                if b1 == 237 then b2Max = 159 end
            elseif b1 >= 240 and b1 <= 244 then
                needed = 3
                if b1 == 240 then b2Min = 144 end
                if b1 == 244 then b2Max = 143 end
            else
                return false
            end
            if i + needed > length then return false end
            local b2 = string.byte(segment, i + 1)
            if b2 < b2Min or b2 > b2Max then return false end
            for offset = 2, needed do
                local continuation = string.byte(segment, i + offset)
                if continuation < 128 or continuation > 191 then return false end
            end
            i = i + needed + 1
        end
    end
    local first, last = string.byte(segment, 1), string.byte(segment, #segment)
    if (first >= 48 and first <= 57) or first == 39 or last == 39 then return false end
    return true
end

-- Casse d'un nom de personnage : le serveur ne laisse une majuscule qu'en tete de
-- chaque mot (2381 noms observes, aucune exception). "EMPIRE SUCKS" ou "eMPIRE"
-- ne peuvent donc pas etre de vrais personnages. Regle pure sur la chaine, la meme
-- chez tous les clients : un nom refuse l'est partout, sans divergence. La premiere
-- lettre n'est exigee majuscule qu'en ASCII (des noms commencent par ß ou par une
-- lettre sans casse). Majuscules reconnues apres la premiere lettre : ASCII,
-- Latin-1, Latin etendu A, grec et cyrillique.
local function IsUpperCodePoint(cp)
    if cp >= 0xC0 and cp <= 0xDE then return cp ~= 0xD7 end
    if cp >= 0x100 and cp <= 0x137 then return cp % 2 == 0 end
    if cp >= 0x139 and cp <= 0x148 then return cp % 2 == 1 end
    if cp >= 0x14A and cp <= 0x177 then return cp % 2 == 0 end
    if cp == 0x178 or cp == 0x179 or cp == 0x17B or cp == 0x17D then return true end
    if cp == 0x386 or (cp >= 0x388 and cp <= 0x38F and cp ~= 0x38B and cp ~= 0x38D)
        or (cp >= 0x391 and cp <= 0x3A9 and cp ~= 0x3A2) then return true end
    return cp >= 0x400 and cp <= 0x42F
end
function Overlord.Sync:HasForeverNameCase(name)
    if type(name) ~= "string" or name == "" then return false end
    local memo = self._nameMemo
    local v = memo and memo.values[name]
    local digit = v and (v % 9 - v % 3) / 3
    if digit == 1 then return true end
    if digit == 2 then return false end
    local base = name:match("^([^%-]+)") or name
    -- 1.7.5 : une seule espace entre deux mots, jamais en bord ; des lettres seulement,
    -- et un seul alphabet par mot (L latin, G grec, C cyrillique, K hangul, H han).
    -- "Asmоn" (o cyrillique), U+200B ou U+00A0 faisaient des sosies invisibles a toute
    -- liste de noms. 1514 noms observes le 2026-10-09 : aucun refuse.
    local ok = base:sub(1, 1) ~= " " and base:sub(-1) ~= " " and not base:find("  ", 1, true)
    local wordStart, wordScript, i, length = true, nil, 1, #base
    while ok and i <= length do
        local b1 = string.byte(base, i)
        if b1 == 32 or b1 == 39 then
            -- A space starts a word; after an apostrophe ("D'Arcy") either case is fine.
            if b1 == 32 then wordScript = nil end
            wordStart, i = b1 == 32 or "free", i + 1
        elseif b1 < 128 then
            if not ((b1 >= 65 and b1 <= 90) or (b1 >= 97 and b1 <= 122))
                or (wordScript and wordScript ~= "L") then
                ok = false
            elseif wordStart == true then
                if b1 >= 97 and b1 <= 122 then ok = false end
            elseif not wordStart and b1 >= 65 and b1 <= 90 then
                ok = false
            end
            wordScript, wordStart, i = "L", false, i + 1
        else
            local width = b1 >= 240 and 4 or (b1 >= 224 and 3 or 2)
            local b2, b3 = string.byte(base, i + 1), string.byte(base, i + 2)
            local script, cp
            if width == 2 and b2 and b2 >= 128 and b2 <= 191 then
                cp = (b1 % 32) * 64 + (b2 % 64)
                if cp >= 0xC0 and cp <= 0x24F and cp ~= 0xD7 and cp ~= 0xF7 then script = "L"
                elseif cp >= 0x370 and cp <= 0x3FF then script = "G"
                elseif cp >= 0x400 and cp <= 0x52F then script = "C" end
            elseif width == 3 and b2 and b3 and b2 >= 128 and b2 <= 191 and b3 >= 128 and b3 <= 191 then
                cp = (b1 % 16) * 4096 + (b2 % 64) * 64 + (b3 % 64)
                if cp >= 0x1E00 and cp <= 0x1EFF then script = "L"
                elseif cp >= 0xAC00 and cp <= 0xD7A3 then script = "K"
                elseif (cp >= 0x4E00 and cp <= 0x9FFF) or (cp >= 0x3400 and cp <= 0x4DBF) then script = "H" end
            end
            if not script or (wordScript and wordScript ~= script) then
                ok = false
            elseif width == 2 and not wordStart and IsUpperCodePoint(cp) then
                ok = false
            end
            wordScript, wordStart, i = script, false, i + width
        end
    end
    ok = ok == true
    self:_NameMemoWrite(name, 2, ok and 1 or 2)
    return ok
end

-- Cible whisper addon (SR, reponses ciblees) : refuse le bruit API ou les fragments de payload.
function Overlord.Sync:IsValidWhisperTarget(target)
    if type(target) ~= "string" then return false end
    target = target:match("^%s*(.-)%s*$") or ""
    if target == "" or #target < 2 or #target > 50 then return false end
    if not self:IsValidPlayerName(target) then return false end
    if target:find("[%(%)%[%]{}|:<>=\"`~!@#$%%^&*]", 1) then return false end
    return true
end

-- Identite complete Forever : Prenom Nom.
function Overlord.Sync:HasCompleteContributorIdentity(name)
    return self:CanonicalForeverName(name) ~= nil
end

-- Accepte un nom sync distant uniquement s'il est un Prenom Nom Forever.
function Overlord.Sync:AcceptSyncedContributorName(name)
    return self:HasCompleteContributorIdentity(name)
end

-- Lookup strictement O(1). Ne jamais appeler ici EnsureDedupMetaIndex ni les
-- getters qui construisent un index : la premiere ligne d'un flood ne doit pas
-- construire un index ou scanner tout le classement dans la frame reseau.
-- Seul un score rend un nom "connu" (2026-10-06). Une fiche playerInfo seule ne
-- suffit plus : un indice de guilde (GY) tiers en creait une pour n'importe quel
-- nom, puis un LK diffuse sur le canal installait ce faux joueur chez tous
-- ("EMPIRE SUCKS"). Le repli par l'index meta, chaud chez certains clients
-- seulement, rendait aussi la decision differente d'un client a l'autre.
function Overlord.Sync:IsKnownLeaderboardSubject(playerName)
    if not self:IsValidPlayerName(playerName) then return false end
    local lb = Overlord.Leaderboard
    if not lb then return false end
    if (type(lb.kills) == "table" and lb.kills[playerName] ~= nil)
        or (type(lb.captureCount) == "table" and lb.captureCount[playerName] ~= nil)
        or (type(lb.captures) == "table" and lb.captures[playerName] ~= nil) then
        return true
    end
    -- Variante d'orthographe d'une identite deja classee (index de max, O(1)).
    return lb.GetMaxKillsForDedupName ~= nil and lb:GetMaxKillsForDedupName(playerName) > 0
end

-- Ligne de classement en direct venant d'un tiers (ni le proprietaire, ni une page
-- ou une reponse SR:F que nous avons demandee). Le seul emetteur honnete est le pont
-- (1.3.2) : il recopie le total d'un joueur de l'AUTRE faction, entendu de son
-- proprietaire. Un joueur de notre faction annonce lui-meme son total (K) et le
-- rattrapage apporte le reste : une telle ligne de tiers est refusee. La faction
-- connue du joueur prime sur celle que la ligne declare. Une origine relayee (nom
-- ecrit par une passerelle) n'est jamais un pont. Tous les clients d'une faction
-- recoivent la meme ligne du canal et decident pareil.
function Overlord.Sync:AdmitLiveThirdPartyLeaderboardRow(playerName, rowFaction, sender)
    if self.IsUnauthenticatedRelayOrigin and self:IsUnauthenticatedRelayOrigin(sender) then return false end
    -- A bridge copies the owner's own K, always the canonical "Given Family": a
    -- "-Suffix" spelling would only add an alias row that relabels a known player.
    if self.CanonicalForeverName and self:CanonicalForeverName(playerName) ~= playerName then return false end
    local mine = Overlord.PlayerFaction
    if mine ~= "Alliance" and mine ~= "Horde" then return false end
    local lb = Overlord.Leaderboard
    local info = lb and type(lb.playerInfo) == "table" and lb.playerInfo[playerName] or nil
    -- The faction we already hold for this ranked player decides, never the row:
    -- without one, a forged copy could also file him on the wrong side.
    local faction = type(info) == "table" and info.faction or nil
    if (faction == "Alliance" or faction == "Horde") and faction ~= mine then return true end
    if (faction == mine or rowFaction == mine) and type(sender) == "string" and sender:sub(1, 5) ~= "BNet-" then
        self:NoteSuspiciousSender(sender, "forged ladder row")
    end
    return false
end

function Overlord.Sync:ExpectedFullLeaderboardResponseKey(target)
    if not self:IsValidPlayerName(target) then return nil end
    local key = self.GetCaptureContributorDedupKey
        and self:GetCaptureContributorDedupKey(target) or target:lower()
    return key and key:lower() or nil
end

-- Arme le contexte uniquement APRES qu'un SR:F direct a effectivement ete
-- mis en file. 50 LK + 20 LC + 30 LR correspondent aux maxima du repondeur.
function Overlord.Sync:ExpectDirectFullLeaderboardResponse(target)
    local key = self:ExpectedFullLeaderboardResponseKey(target)
    if not key or key == "" then return false end
    local now = GetTime()
    local expected = priv.expectedFullLeaderboardResponses
    local oldestKey, oldestOrder, oldestExpiry, count = nil, nil, nil, 0
    for candidate, state in pairs(expected) do
        local expiresAt = tonumber(state and state.expiresAt) or 0
        if expiresAt <= now then
            expected[candidate] = nil
        else
            count = count + 1
            local order = math.floor(tonumber(state and state.order) or 0)
            if not oldestOrder or order < oldestOrder
                or (order == oldestOrder and expiresAt < oldestExpiry) then
                oldestKey, oldestOrder, oldestExpiry = candidate, order, expiresAt
            end
        end
    end
    local replacing = expected[key] ~= nil
    if not replacing and count >= 16 and oldestKey then
        expected[oldestKey] = nil
        count = count - 1
    end
    -- Couvre le watchdog et le pire backlog secondaire qui precede LK/LR/LC
    -- en gros event, sans survivre au prochain cycle de rattrapage.
    priv.expectedFullLeaderboardResponseSerial =
        math.floor(tonumber(priv.expectedFullLeaderboardResponseSerial) or 0) + 1
    expected[key] = {
        expiresAt = now + 300,
        order = priv.expectedFullLeaderboardResponseSerial,
        LK = 50, LC = 20, LR = 30, total = 100,
    }
    return true
end

function Overlord.Sync:ConsumeExpectedFullLeaderboardResponse(msgType, sender, channel)
    if self.IsUnauthenticatedRelayOrigin and self:IsUnauthenticatedRelayOrigin(sender) then return false end
    if channel == "BETA" and Overlord.Relay and Overlord.Relay:IsDispatching(sender)
        and Overlord.Relay:IsTargetedDispatch() then channel = "WHISPER" end
    if channel ~= "WHISPER" or (msgType ~= "LK" and msgType ~= "LC" and msgType ~= "LR") then
        return false
    end
    local key = self:ExpectedFullLeaderboardResponseKey(sender)
    local expected = key and priv.expectedFullLeaderboardResponses[key] or nil
    local now = GetTime()
    if not expected or now > (tonumber(expected.expiresAt) or 0) then
        if key and expected then
            priv.expectedFullLeaderboardResponses[key] = nil
        end
        return false
    end
    local remaining = math.floor(tonumber(expected[msgType]) or 0)
    local total = math.floor(tonumber(expected.total) or 0)
    if remaining <= 0 or total <= 0 then return false end
    expected[msgType] = remaining - 1
    expected.total = total - 1
    if expected.total <= 0 then
        priv.expectedFullLeaderboardResponses[key] = nil
    end
    return true
end

-- Variante sans consommation : une reponse SR:F est-elle attendue de ce pair ?
-- Sert a distinguer un total sollicite (rattrapage) d'un total live non sollicite
-- pour un sujet deja connu.
function Overlord.Sync:HasExpectedFullLeaderboardResponse(sender, channel)
    if self.IsUnauthenticatedRelayOrigin and self:IsUnauthenticatedRelayOrigin(sender) then return false end
    if channel == "BETA" and Overlord.Relay and Overlord.Relay:IsDispatching(sender)
        and Overlord.Relay:IsTargetedDispatch() then channel = "WHISPER" end
    if channel ~= "WHISPER" then return false end
    local key = self:ExpectedFullLeaderboardResponseKey(sender)
    local expected = key and priv.expectedFullLeaderboardResponses[key] or nil
    return expected ~= nil and GetTime() <= (tonumber(expected.expiresAt) or 0)
end

-- Total LK non sollicite pour un sujet deja connu (ni son proprietaire, ni une page
-- de rattrapage ; depuis 1.7.5 une reponse /ov sync l'est aussi) : la hausse est bornee comme au pont LK
-- (30 kills + 1 par seconde depuis le dernier total retenu pour ce sujet). Un
-- total plus haut n'est pas rejete, il est ecrete : la convergence est plus lente,
-- jamais perdue, et une ligne connue ne peut plus etre gonflee d'un seul paquet.
-- Allocation : 1 kill par seconde depuis le dernier total retenu pour ce sujet, un
-- seau de 10 kills de jeu (une rafale de zone honnete, ou K et LK du meme sujet dans
-- la meme seconde) recharge a 0,5/s, plus 30 de marge une fois par 30 s (le K
-- canal d'un proprietaire part toutes les 30 s, un pont LK toutes les 60 s). Un
-- flood de paquets ne regagne donc pas 10 kills a chaque paquet. Premier total d'un
-- sujet jamais vu (y compris juste apres le reset) : borne par l'age de la campagne,
-- 300 + 0,03/s (6 h : 950 ; 24 h : 2900 ; 72 h : 8080), identique chez tous.
-- Tout est ecrete, jamais refuse : les pages de rattrapage (exemptees) et le K
-- suivant comblent le retard d'un honnete. Le cap de premier contact s'applique
-- aussi aux lignes sollicitees (pages, SR:F) : sinon un seul client qui a accepte
-- un total forge le servait a tous. `blameOwner` : seul le proprietaire qui
-- annonce son propre total est note comme suspect, jamais le relais.
local LK_UNSOLICITED_ALLOWANCE, LK_UNSOLICITED_RATE, LK_ALLOWANCE_PERIOD = 30, 1, 30
local LK_SLACK_MAX, LK_SLACK_REFILL = 10, 0.5
local FIRST_CONTACT_BASE, FIRST_CONTACT_RATE = 300, 0.03
-- Etat par identite (cle de dedup, jamais le nom brut : "Prenom Nom-Xyz" ou une
-- casse differente designent le meme joueur). Table bornee par eviction du plus
-- ancien, jamais videe d'un coup (un vidage remettait toutes les bornes a zero).
local SUBJECT_STATE_MAX = 8000 -- not 2^k: a full Lua 5.1 table at 2^k keys rehashes on each insert
local function NewSubjectStateTable()
    return { rows = {}, order = {}, first = 1, last = 0, count = 0 }
end
local function SubjectKey(sync, playerName)
    local dk = sync.GetCaptureContributorDedupKey and sync:GetCaptureContributorDedupKey(playerName)
    return (dk and dk ~= "" and dk or tostring(playerName or "")):lower()
end
local function SubjectRow(tbl, key, create)
    local row = tbl.rows[key]
    if row or not create then return row end
    if tbl.count >= SUBJECT_STATE_MAX then
        while tbl.first <= tbl.last do
            local old = tbl.order[tbl.first]
            tbl.order[tbl.first] = nil
            tbl.first = tbl.first + 1
            if old and tbl.rows[old] then
                tbl.rows[old] = nil
                tbl.count = tbl.count - 1
                break
            end
        end
    end
    row = {}
    tbl.rows[key] = row
    tbl.last = tbl.last + 1
    tbl.order[tbl.last] = key
    tbl.count = tbl.count + 1
    return row
end
-- Etat lie a la campagne : apres le reset hebdomadaire, les totaux de la semaine
-- passee ne servent plus de reference (un sujet vu avant le reset echappait sinon
-- au cap de premier contact, et sa detection de gonflage restait aveugle).
local subjectTotals, subjectTotalsEpoch = NewSubjectStateTable(), nil
local function CampaignSubjects()
    local epoch = Overlord.GetCurrentCampaignStartTs and Overlord:GetCurrentCampaignStartTs() or 0
    if epoch ~= subjectTotalsEpoch then
        subjectTotals, subjectTotalsEpoch = NewSubjectStateTable(), epoch
    end
    return subjectTotals
end
local function NoteClamp(sync, statName, sender, blameOwner, reason)
    local betaNet = Overlord.Relay
    if betaNet and betaNet.stats then betaNet.stats[statName] = (betaNet.stats[statName] or 0) + 1 end
    if blameOwner then sync:NoteSuspiciousSender(sender, reason) end
end
-- liveCopy (2026-10-06): a third party's live copy (bridge). The absence window grows
-- with our own uptime (lastSessionTimestamp is written at logout), so one forged copy
-- could take a known enemy to the kill ceiling. A copy gets the fixed 600 s window
-- and never the first-contact floor (one forged line reached that floor, thousands of
-- kills, and pages then carried it everywhere): a stale row climbs at most one window
-- per copy, and the catch-up pages bring the rest.
function Overlord.Sync:BoundUnsolicitedKillTotal(playerName, kills, killsBefore, sender, blameOwner, liveCopy)
    local key = SubjectKey(self, playerName)
    local now = GetTime()
    -- Le max de l'identite, pas la ligne brute : une variante du nom ne repart pas de zero.
    local lb = Overlord.Leaderboard
    if lb and lb.GetMaxKillsForDedupName then
        killsBefore = math.max(tonumber(killsBefore) or 0, lb:GetMaxKillsForDedupName(playerName))
    end
    local existing = SubjectRow(CampaignSubjects(), key, false)
    -- Le dernier total retenu pour cette identite dans la session : une variante
    -- du nom ne repart jamais de zero, meme sans index chaud.
    if existing and existing.total then killsBefore = math.max(killsBefore or 0, existing.total) end
    -- Cap de premier contact : ce qu'un honnete peut avoir fait depuis le reset.
    local firstContactCap
    local start = Overlord.GetCurrentCampaignStartTs and Overlord:GetCurrentCampaignStartTs() or 0
    if start > 0 then
        local serverNow = Overlord.ServerNow and Overlord.ServerNow() or time()
        firstContactCap = FIRST_CONTACT_BASE + math.floor(math.max(0, serverNow - start) * FIRST_CONTACT_RATE)
    end
    if (killsBefore or 0) <= 0 then
        local accepted = kills
        -- Une copie tierce d'un sujet connu par ses seules captures : la fenetre fixe.
        local cap = firstContactCap
        if liveCopy then
            local window = 600 * LK_UNSOLICITED_RATE + LK_UNSOLICITED_ALLOWANCE + LK_SLACK_MAX
            cap = math.min(cap or window, window)
        end
        -- Jamais blame : un honnete tres actif en debut de semaine peut depasser le cap.
        if cap and kills > cap then
            accepted = cap
            NoteClamp(self, "unsolicitedTotalsClamped", sender, false)
        end
        local st = SubjectRow(CampaignSubjects(), key, true)
        st.at, st.slack, st.slackAt = now, st.slack or LK_SLACK_MAX, st.slackAt or now
        st.total = math.max(st.total or 0, accepted)
        return accepted
    end
    local elapsed
    if existing and existing.at then
        elapsed = math.max(0, now - existing.at)
    else
        -- Premier total de ce sujet dans la session : le precedent date au plus
        -- tard de notre derniere deconnexion, la fenetre couvre toute l'absence.
        -- (lastSessionTimestamp est ecrit avec time(), on compare avec time().)
        local lastSession = tonumber(OverlordDB and OverlordDB.lastSessionTimestamp) or 0
        elapsed = math.max(600, (not liveCopy and lastSession > 0) and (time() - lastSession) or 600)
    end
    -- A third party's copy never earns more than one fixed window, however long ago this
    -- subject last rose here (a quiet enemy for hours let one forged line add hours of kills).
    if liveCopy then elapsed = math.min(elapsed, 600) end
    local st = SubjectRow(CampaignSubjects(), key, true)
    local slack = math.min(LK_SLACK_MAX, (st.slack or LK_SLACK_MAX) + math.max(0, now - (st.slackAt or now)) * LK_SLACK_REFILL)
    local timed = math.floor(elapsed * LK_UNSOLICITED_RATE)
    if elapsed >= LK_ALLOWANCE_PERIOD then timed = timed + LK_UNSOLICITED_ALLOWANCE end
    local ceiling = killsBefore + timed + math.floor(slack)
    -- Premier total de ce sujet depuis le chargement : une ligne sauvegardee peut
    -- dater de plusieurs heures alors qu'un /reload vient de reecrire
    -- lastSessionTimestamp (PLAYER_LOGOUT), d'ou une fenetre de 600 s qui ecretait
    -- chaque ligne ennemie en retard. Sans reference dans la session, la borne est
    -- au moins le cap de premier contact, comme pour un sujet inconnu.
    if not liveCopy and not (existing and existing.at) and firstContactCap and firstContactCap > ceiling then
        ceiling = firstContactCap
    end
    local accepted = kills
    if kills > ceiling then
        accepted = ceiling
        NoteClamp(self, "unsolicitedTotalsClamped", sender, blameOwner, "total clamped")
    end
    -- La reference n'avance que lorsqu'un total superieur est retenu : une
    -- repetition du meme total ne recharge ni le temps ni le seau, et ne demarre
    -- pas non plus l'horloge. Les pairs rediffusent sans cesse les lignes connues :
    -- si la premiere repetition d'une ligne sauvegardee perimee fixait st.at, la
    -- fenetre d'absence et le plancher de premier contact sautaient, et le vrai
    -- total n'etait plus rattrape qu'a ~70 kills par paquet.
    if accepted > killsBefore then
        -- Borne au seau : un rattrapage au cap de premier contact ne laisse pas un
        -- seau negatif qui brimerait les totaux suivants.
        local usedSlack = math.min(slack, math.max(0, accepted - killsBefore - timed))
        st.slack, st.slackAt, st.at = slack - usedSlack, now, now
    end
    st.total = math.max(st.total or 0, accepted)
    return accepted
end

-- Detection (1.4.2) : un total annonce par un tiers au-dessus de ce que le
-- proprietaire a lui-meme declare (plus 1 kill/s depuis, plus 60 de marge) ne
-- peut pas etre honnete : les pages des pairs ne font que repeter les annonces du
-- proprietaire. Rien n'est modifie (la borne de croissance s'applique deja) :
-- on compte, on retient qui a parle, /ov network le montre et le joueur decide.
local INFLATION_MARGIN, INFLATION_RATE, INFLATION_VICTIMS_MAX = 60, 1, 32
local inflationVictims, inflationVictimCount = {}, 0
function Overlord.Sync:NoteOwnerKillClaim(playerName, total)
    total = tonumber(total)
    if not total or total < 0 then return end
    local st = SubjectRow(CampaignSubjects(), SubjectKey(self, playerName), true)
    st.ownClaim, st.ownAt = total, GetTime()
end
function Overlord.Sync:NoteThirdPartyKillTotal(playerName, total, sender)
    total = tonumber(total)
    if not total then return end
    local st = SubjectRow(CampaignSubjects(), SubjectKey(self, playerName), false)
    if not st or not st.ownAt then return end
    local now = GetTime()
    local allowed = st.ownClaim + math.floor(math.max(0, now - st.ownAt) * INFLATION_RATE) + INFLATION_MARGIN
    if total <= allowed then return false end
    local via = self:BurstLimiterKey(sender)
    local betaNet = Overlord.Relay
    if betaNet and betaNet.stats then
        betaNet.stats.thirdPartyTotalsAboveOwner = (betaNet.stats.thirdPartyTotalsAboveOwner or 0) + 1
    end
    self:NoteSuspiciousSender(via, "inflates others")
    local row = inflationVictims[playerName]
    if not row then
        if inflationVictimCount >= INFLATION_VICTIMS_MAX then return true end
        inflationVictimCount = inflationVictimCount + 1
        row = { count = 0 }
        inflationVictims[playerName] = row
    end
    row.count = row.count + 1
    row.over, row.by, row.at = total - allowed, tostring(via or sender or "?"), now
    return true
end
function Overlord.Sync:GetThirdPartyInflationDiagnostics()
    if inflationVictimCount == 0 then return "Third-party totals above the owner's own count: none." end
    local rows = {}
    for name, row in pairs(inflationVictims) do rows[#rows + 1] = { name = name, row = row } end
    table.sort(rows, function(a, b)
        if a.row.count ~= b.row.count then return a.row.count > b.row.count end
        return a.name < b.name
    end)
    local parts = {}
    for i = 1, math.min(5, #rows) do
        local r = rows[i].row
        parts[#parts + 1] = string.format("%s (+%d over own count, x%d, last by %s)", rows[i].name, r.over, r.count, r.by)
    end
    return "Third-party totals above the owner's own count (top 5): " .. table.concat(parts, "; ") .. "."
end

-- Captures: no unsolicited bound any more. LC arrives only in pages and SR:F replies
-- (OnReceiveLeaderboardCaptures refuses every other LC since 2026-10-06).

-- Cle du limiteur de rafale : le dernier saut authentifie. Pour une origine
-- relayee, c'est la passerelle (context.gateway) ; sinon l'expediteur lui-meme.
function Overlord.Sync:BurstLimiterKey(sender)
    local net = Overlord.Relay
    if net and net.IsRelayedOrigin and net:IsRelayedOrigin(sender) then
        local gateway = net.context and net.context.gateway
        if type(gateway) == "string" and gateway ~= "" then return "via:" .. gateway end
    end
    return sender
end

-- Expediteurs dont un paquet a ete borne ou refuse pour implausibilite. Un compteur
-- par nom (64 au plus), lu par /ov network : rien n'est automatique, le joueur
-- decide quoi en faire (liste de refus, signalement).
local suspiciousSenders, suspiciousSenderCount = {}, 0
function Overlord.Sync:NoteSuspiciousSender(sender, reason)
    if type(sender) ~= "string" or sender == "" or sender:find("^BNet%-", 1) then return end
    local key = sender
    local row = suspiciousSenders[key]
    if not row then
        if suspiciousSenderCount >= 64 then
            -- Table pleine : la ligne au plus petit total cede sa place.
            local lowestKey, lowest = nil, math.huge
            for name, r in pairs(suspiciousSenders) do
                if r.total < lowest then lowestKey, lowest = name, r.total end
            end
            if lowest > 1 then return end
            suspiciousSenders[lowestKey] = nil
            suspiciousSenderCount = suspiciousSenderCount - 1
        end
        suspiciousSenderCount = suspiciousSenderCount + 1
        row = { total = 0 }
        suspiciousSenders[key] = row
    end
    row.total = row.total + 1
    row[reason] = (row[reason] or 0) + 1
end
function Overlord.Sync:GetSuspiciousSenderDiagnostics()
    local rows = {}
    for name, row in pairs(suspiciousSenders) do rows[#rows + 1] = { name = name, row = row } end
    if #rows == 0 then return "Suspicious senders: none." end
    table.sort(rows, function(a, b)
        if a.row.total ~= b.row.total then return a.row.total > b.row.total end
        return a.name < b.name
    end)
    local parts = {}
    for i = 1, math.min(5, #rows) do
        local reasons = {}
        for reason, count in pairs(rows[i].row) do
            if reason ~= "total" then reasons[#reasons + 1] = reason .. " " .. count end
        end
        table.sort(reasons)
        parts[#parts + 1] = rows[i].name .. " (" .. table.concat(reasons, ", ") .. ")"
    end
    return "Suspicious senders (implausible packets, top 5): " .. table.concat(parts, "; ") .. "."
end

-- Cadence des captures finales par capteur (1.4.2). Un joueur ne termine jamais
-- deux captures de zones differentes a moins de 25 s (maintien minimal 30 s avec
-- Renfort, plus le trajet) ; un client modifie qui repeint la carte d'un coup est
-- borne a une zone par 25 s. Decide sur le timestamp du paquet ; pour une rafale forgee, la zone
-- retenue depend de l'ordre d'arrivee (la carte ZA realigne ensuite).
local CAPTURE_FINAL_MIN_GAP = 25
local lastFinalByOrigin, lastFinalByOriginCount = {}, 0
function Overlord.Sync:AdmitCaptureFinalRate(originName, zoneId, ts, sender)
    -- Une origine relayee est un nom ecrit par la passerelle : elle ne consomme ni
    -- n'enregistre la cadence du vrai capteur (sinon un forgeur bloquerait ses finals).
    if self.IsUnauthenticatedRelayOrigin and self:IsUnauthenticatedRelayOrigin(sender) then return true end
    local key = self.GetCaptureContributorDedupKey and self:GetCaptureContributorDedupKey(originName)
        or tostring(originName or ""):lower()
    if not key or key == "" or not zoneId then return true end
    ts = math.floor(tonumber(ts) or 0)
    local last = lastFinalByOrigin[key]
    if last and last.zoneId ~= zoneId and math.abs(ts - last.ts) < CAPTURE_FINAL_MIN_GAP then
        self:NoteSuspiciousSender(sender, "capture rate")
        return false
    end
    if not last then
        if lastFinalByOriginCount >= 512 then
            -- 2.2.2: only the entries past the gap go (a whole wipe let every capturer repaint
            -- a second zone at once); wiped whole only when none is old enough.
            local clock, kept = GetTime(), 0
            for k, row in pairs(lastFinalByOrigin) do
                if clock - (row.seen or 0) > CAPTURE_FINAL_MIN_GAP * 2 then
                    lastFinalByOrigin[k] = nil
                else
                    kept = kept + 1
                end
            end
            if kept >= 512 then lastFinalByOrigin, kept = {}, 0 end
            lastFinalByOriginCount = kept
        end
        lastFinalByOriginCount = lastFinalByOriginCount + 1
        last = {}
        lastFinalByOrigin[key] = last
    end
    last.seen = GetTime()
    if ts >= (last.ts or 0) then last.ts, last.zoneId = ts, zoneId end
    return true
end

-- Trafic en direct recu pour une zone (C, ZS, ticks) : sert a juger si un
-- basculement propose par une carte ZA est surprenant.
priv.liveZoneSeenAt = {}
priv.liveZoneOwner = {}
function Overlord.Sync:NoteLiveZoneTraffic(zoneId, owner)
    if zoneId then
        priv.liveZoneSeenAt[zoneId] = GetTime()
        priv.liveZoneLastAt = priv.liveZoneSeenAt[zoneId]
        -- The faction that live traffic showed taking the zone (assault or capture).
        if owner == "Alliance" or owner == "Horde" then priv.liveZoneOwner[zoneId] = owner end
    end
end
function Overlord.Sync:HasRecentLiveZoneTraffic(zoneId, window)
    local at = zoneId and priv.liveZoneSeenAt[zoneId]
    return at ~= nil and GetTime() - at <= (window or 300)
end

-- Basculement de proprietaire propose par une carte ZA alors que nous recevons le
-- trafic valide en direct de cette zone depuis moins de 5 min sans avoir vu la
-- capture : une seule source ne suffit pas. Le basculement attend une seconde
-- source (autre pair, ou le C/ZS lui-meme), au plus 5 min depuis la premiere
-- demande, puis s'applique de toute facon. Les capitales aussi (une carte forgee
-- "tout a moi + capitale" declenchait la victoire chez tous) ; jamais pour une zone
-- locale non confirmee (login, final non atteste) ; un client qui a tout manque
-- accepte au premier coup. Le controle est
-- pur : les demandes ne sont enregistrees qu'une fois le lot valide (voir
-- CommitZaFlipClaims), sinon un lot refuse consommerait la confirmation.
local ZA_FLIP_LIVE_WINDOW, ZA_FLIP_MAX_HOLD, ZA_FLIP_MAX = 300, 300, 64
-- Une demande vit deux fois le plafond : purgee a 300 s, elle n'etait jamais vue
-- au-dela du plafond, et le ZA suivant de la meme source etait tenu de nouveau.
local ZA_FLIP_CLAIM_TTL = 2 * ZA_FLIP_MAX_HOLD
priv.zaFlipClaims = {}
function Overlord.Sync:IsCapitalOf(zoneId, faction)
    local fronts = Overlord.Fronts
    local _, front = nil, nil
    if fronts and fronts.GetZone then _, front = fronts:GetZone(zoneId) end
    if not front or not fronts.GetEnemyCapitalId or (faction ~= "Alliance" and faction ~= "Horde") then return false end
    return fronts:GetEnemyCapitalId(faction == "Alliance" and "Horde" or "Alliance", front.id) == zoneId
end
function Overlord.Sync:IsSuspiciousZaFlip(zoneId, zone, owner, ct, sender)
    if not zone or not owner or zone.owner == owner then return false, false end
    if zone._loginSyncUnconfirmed or zone._captureFinalUnattested then return false, false end
    -- 2.12.1: capitals only (a forged capital would end the front). All layers share one map: live
    -- traffic heard on a point says nothing against a later capture made on another layer. Held, that
    -- capture came up to five minutes later for the players who fought there than for their group
    -- mates: two maps side by side, on the very point being fought over.
    -- (Nor a capital its own side takes back: no victory can come of it.)
    if not zone.isCapital or self:IsCapitalOf(zoneId, owner) then return false, false end
    -- 2.0.1: under a followed assault zone.owner is the attacker. An entry that gives
    -- the point to the owner below the wave changes no owner (only the date of his
    -- capture): it was held as a flip, every time, since the wave is live traffic.
    -- Only a capture made before the wave was first seen here: the defender cannot
    -- have taken the point since (a date inside the wave would outdate the wave's
    -- own final and get it refused; see the plan loop of OnReceiveZoneAll).
    if zone.status == "in_progress" and not zone.holdAuthorityLocal
        and type(zone._remoteCaptureLease) == "table" and type(zone._remoteCaptureLease.base) == "table"
        and zone._remoteCaptureLease.base.owner == owner
        and not (Overlord.CaptureLease and Overlord.CaptureLease.MapEntryPostdates
            and Overlord.CaptureLease:MapEntryPostdates(zone, ct, true)) then return false, false end
    local now = GetTime()
    local liveAt = priv.liveZoneSeenAt[zoneId]
    if not liveAt or now - liveAt > ZA_FLIP_LIVE_WINDOW then return false, false end
    ct = tonumber(ct) or 0
    if ct <= (tonumber(zone.capturedTime) or 0) then return false, false end
    -- 2.0.1: not a surprise when the map gives the zone to the faction whose assault
    -- or capture we followed live: that is the capture whose end we lost. Holding it
    -- kept exactly the zones being fought over on the old owner for five more minutes.
    -- Nor when the map is the answer of a Battle.net friend of the other faction to a
    -- request of ours (Battle.net names the sender; it is the only door to that side).
    if priv.liveZoneOwner[zoneId] == owner or priv.mapNewsSource then return false, false end
    local pending = priv.zaFlipClaims[zoneId]
    if pending then
        if now - pending.firstAt > ZA_FLIP_MAX_HOLD then return false, true end
        -- La seconde source est le dernier saut authentifie (passerelle pour une
        -- origine relayee) : deux origines forgees par le meme relais n'en font qu'une.
        -- 2.2.0: a map news vouched along the chain (SyncDirectory VouchesMapNews) names an author
        -- nobody here heard: its copies, one per hand, are never a second source.
        local context = Overlord.Relay and Overlord.Relay.context
        if pending.owner == owner and math.abs(pending.ct - ct) <= 5
            and not (context and context.vouched and pending.vouched)
            -- (One client is one source, whether it speaks for itself or relays: "via:" set aside.)
            and pending.sender:gsub("^via:", "") ~= tostring(self:BurstLimiterKey(sender) or ""):lower():gsub("^via:", "")
            then return false, true end
    end
    return true, false
end
-- Demandes satisfaites (la zone a bascule par C/ZS) ou expirees : retirees, sinon
-- le raccourci "snapshot identique" restait desactive toute la session.
function Overlord.Sync:PurgeZaFlipClaims()
    local claims = priv.zaFlipClaims
    if next(claims) == nil then return end
    local now = GetTime()
    for zoneId, pending in pairs(claims) do
        local zone = Overlord.Zones and Overlord.Zones.GetZone and Overlord.Zones:GetZone(zoneId)
        if now - pending.firstAt > ZA_FLIP_CLAIM_TTL or (zone and zone.owner == pending.owner) then
            claims[zoneId] = nil
        end
    end
end
-- Apres validation d'un lot : les basculements tenus deviennent des demandes en
-- attente (la premiere date est conservee), les basculements confirmes liberent
-- la leur. Table bornee, purgee par age.
function Overlord.Sync:CommitZaFlipClaims(held, confirmed, sender)
    local claims = priv.zaFlipClaims
    local now = GetTime()
    for zoneId, pending in pairs(claims) do
        if now - pending.firstAt > ZA_FLIP_CLAIM_TTL or confirmed[zoneId] then claims[zoneId] = nil end
    end
    local senderKey = tostring(self:BurstLimiterKey(sender) or ""):lower()
    local vouchedClaim = Overlord.Relay and Overlord.Relay.context and Overlord.Relay.context.vouched == true or nil
    for _, flip in ipairs(held) do
        local pending = claims[flip.zoneId]
        if pending and pending.owner == flip.owner and math.abs(pending.ct - flip.ct) <= 5 then
            pending.at = now
        else
            -- Table pleine : la demande la plus ancienne cede sa place (refuser la
            -- nouvelle laissait 64 bascules forgees bloquer toute confirmation).
            local count, oldestId, oldestAt = 0, nil, nil
            for id, other in pairs(claims) do
                count = count + 1
                if not oldestAt or other.firstAt < oldestAt then oldestId, oldestAt = id, other.firstAt end
            end
            if count >= ZA_FLIP_MAX and oldestId and not claims[flip.zoneId] then claims[oldestId] = nil end
            claims[flip.zoneId] = { owner = flip.owner, ct = flip.ct, sender = senderKey, firstAt = now, at = now,
                vouched = vouchedClaim }
        end
        local betaNet = Overlord.Relay
        if betaNet and betaNet.stats then
            betaNet.stats.zaFlipsHeld = (betaNet.stats.zaFlipsHeld or 0) + 1
        end
    end
end

-- Une nouvelle cle distante n'est admise que si elle appartient a l'emetteur
-- authentifie par WoW, ou si elle arrive dans une reponse directe explicitement
-- attendue (pages v6 ou SR:F). Les mises a jour des cles deja connues
-- restent monotones et ne consomment aucun budget.
function Overlord.Sync:AuthorizeLeaderboardSubject(msgType, playerName, sender, channel)
    if not self:IsValidPlayerName(playerName) or not self:HasForeverNameCase(playerName) then
        return false, "invalid-subject"
    end
    if self:IsKnownLeaderboardSubject(playerName) then return true, "known" end
    if self.KillSyncSenderOwnsPlayer
        and self:KillSyncSenderOwnsPlayer(sender, playerName) then return true, "owner" end
    if self.IsExpectedPagedLeaderboardDelivery
        and self:IsExpectedPagedLeaderboardDelivery(msgType, playerName, sender, channel) then
        return true, "paged-history"
    end
    if self:ConsumeExpectedFullLeaderboardResponse(msgType, sender, channel) then
        return true, "full"
    end
    return false, "untrusted-new-subject"
end

-- Une file SR:F peut recevoir son bloc classement apres le demarrage du pump,
-- lorsque le snapshot tranche est pret. Ne jamais avancer l'index pendant cette
-- attente : sinon le ticker depasserait #queue et fermerait la reponse avant le callback.
function Overlord.Sync:NextPreparedSrResponseItem(state, now)
    if type(state) ~= "table" or type(state.queue) ~= "table" then return nil, true end
    if state.finished == true then return nil, true end
    local nextIndex = math.floor(tonumber(state.queueIndex) or 0) + 1
    local item = state.queue[nextIndex]
    if item then
        state.queueIndex = nextIndex
        return item, false
    end
    local deadline = tonumber(state.preparationDeadline) or 0
    if state.preparingLadder == true and (tonumber(now) or GetTime()) <= deadline then
        return nil, false
    end
    return nil, true
end

-- Retire un suffixe "|CLASSE" colle au nom (format message C mal absorbe en cle SavedVariables).
-- Sinon cle "Nom-Royaume|WARRIOR" != "Nom-Royaume" et l'export Check PvP remplace | par "_" (lignes grises).
function Overlord.Sync:StripPipeLeakFromContributorName(name)
    if type(name) ~= "string" then return name end
    -- Fast path (almost every call): no blank at either end and no "|", nothing to do.
    local b1, bn = name:byte(1), name:byte(-1)
    if b1 and b1 ~= 32 and b1 ~= 9 and b1 ~= 10 and b1 ~= 13
        and bn ~= 32 and bn ~= 9 and bn ~= 10 and bn ~= 13
        and not name:find("|", 1, true) then return name end
    name = name:match("^[ \t\r\n]*(.-)[ \t\r\n]*$") or name
    local p = name:find("|", 1, true)
    if p then
        name = name:sub(1, p - 1):match("^[ \t\r\n]*(.-)[ \t\r\n]*$") or name:sub(1, p - 1)
    end
    return name
end

-- Forme canonique pour comparaisons Nom-Royaume (import / SV vs GetUnitName en jeu).
-- Apostrophe typographique (Vol'jin) et tirets Unicode cassaient ResolveContributorClassToken.
function Overlord.Sync:NormalizeContributorFullName(name)
    if type(name) ~= "string" then return name end
    -- Fast path (runs several times per received kill or ranking row): nothing to trim,
    -- cut or replace (every replaced sequence starts with byte 194 or 226).
    local b1, bn = name:byte(1), name:byte(-1)
    if b1 and b1 ~= 32 and b1 ~= 9 and b1 ~= 10 and b1 ~= 13
        and bn ~= 32 and bn ~= 9 and bn ~= 10 and bn ~= 13
        and not name:find("[|\194\226]") then return name end
    name = self:StripPipeLeakFromContributorName(name)
    if not name or name == "" then return name end
    name = name:gsub("\226\128\152", "'"):gsub("\226\128\153", "'")
        :gsub("\226\128\147", "-"):gsub("\226\128\148", "-"):gsub("\194\173", "-")
    return name
end

-- Cle stable Forever : "prenom nom". Jamais de -Royaume.
function Overlord.Sync:GetCaptureContributorDedupKey(name)
    local canon = self:CanonicalForeverName(name)
    if not canon then return nil end
    return canon:lower()
end

-- True si l'expediteur addon designe le joueur local (formats Nom vs Nom-Royaume du canal).
-- Asked for every addon message received: the answer per sender string never changes
-- once our own name is known, so it is memoized (bounded, wiped when full).
local localSenderMemo, localSenderMemoCount, localSenderMemoName = {}, 0, nil
function Overlord.Sync:IsSenderLocalPlayer(sender)
    if not sender or sender == "" then return false end
    if sender:sub(1, 5) == "BNet-" then return false end
    -- WoW 12.0.5 : SafeStringEquals pour comparer avec les noms potentiellement secrets
    local myFullName = self:GetPlayerFullName()
    local memoUsable = type(myFullName) == "string" and myFullName ~= "" and type(sender) == "string"
        and (not canaccessvalue or canaccessvalue(sender))
    if memoUsable then
        if localSenderMemoName ~= myFullName then
            localSenderMemo, localSenderMemoCount, localSenderMemoName = {}, 0, myFullName
        end
        local known = localSenderMemo[sender]
        if known ~= nil then return known end
    end
    local result = false
    local myShortName = Overlord:SafeUnitName("player")
    if Overlord:SafeStringEquals(sender, myFullName) or Overlord:SafeStringEquals(sender, myShortName) then
        result = true
    else
        local sk = self:GetCaptureContributorDedupKey(sender)
        local mk = self:GetCaptureContributorDedupKey(myFullName)
        if sk ~= nil and mk ~= nil and Overlord:SafeStringEquals(sk, mk) then
            result = true
        else
            result = (self.ForeverIdentitiesMatch and self:ForeverIdentitiesMatch(sender, myFullName)) == true
        end
    end
    if memoUsable then
        if localSenderMemoCount >= 4096 then localSenderMemo, localSenderMemoCount = {}, 0 end
        localSenderMemo[sender] = result
        localSenderMemoCount = localSenderMemoCount + 1
    end
    return result
end

-- Forever : un seul monde, pas de royaume. Band = faction pour le routage BNet.
function Overlord.Sync:GetMyBand()
    local faction = Overlord.PlayerFaction or ""
    local fc = (faction == "Horde") and "H" or "A"
    return "Forever_" .. Overlord.RealmPools:GetOverlordPoolTag() .. "_" .. fc
end

local function IsCompatibleForeverBand(band)
    if type(band) ~= "string" then return false end
    local pool, faction = band:match("^Forever_([a-z]+)_([AH])$")
    if not pool or not faction then return false end
    return Overlord.RealmPools:NormalizeRegionPool(pool)
        == Overlord.RealmPools:GetOverlordPoolTag()
end

-- Fin de gate login : SR whisper a tous les membres commu en ligne (pas 12 au hasard).
-- Chemin fiable pour late joiner ; reponse whisper SR = 100 % ZA garanti cote receveur.
-- Fin de gate login : une SR territoriale sur le relais, puis le rattrapage point a
-- point vers quelques voisins directs (reponse garantie) et la carte periodique.
function Overlord.Sync:SendLoginCatchupSync()
    if Overlord.InstanceSuspended or IsInInstance() then return 0 end
    -- (2.0.2: no broadcast once the truce is retired, see StartLoginCaptureSyncBurst.)
    local cut = Overlord.Relay and Overlord.Relay.MapCutActive and Overlord.Relay.MapCutActive()
    local betaSent = Overlord.Relay and not cut
        and Overlord.Relay:Broadcast("SR", SRPayload("T")) or 0
    self:ScheduleBetaPeerLoginCatchup()
    self:SchedulePeriodicMapCatchup()
    return betaSent
end

-- A direct neighbour whose presence says it runs our map rules, not asked yet at this
-- login (nil when none is known yet), drawn at random: players logging in together hear
-- the same presences, and the first names of a sorted list served them all.
function Overlord.Sync:PickLoginMapPeer(asked)
    local net = Overlord.Relay
    if not net or not net.GetDirectPeers then return nil end
    local myName = self:GetPlayerFullName()
    local eligible = {}
    for _, name in ipairs(net:GetDirectPeers()) do
        if name ~= "" and not (asked and asked[name:lower()])
            and not self:ForeverIdentitiesMatch(name, myName) and not self:IsOutdatedMapPeer(name) then
            eligible[#eligible + 1] = name
        end
    end
    return #eligible > 0 and eligible[math.random(#eligible)] or nil
end
-- From the day the truce is retired, a login map request goes to one neighbour heard as
-- updated (a broadcast's answers would come from neighbours not heard yet, thrown away).
-- True when this took the request over (sent, or nobody to ask yet); false before the day.
function Overlord.Sync:SendLoginMapPeerRequest(asked)
    local net = Overlord.Relay
    if not (net and net.MapCutActive and net.MapCutActive()) then return false end
    local target = self:PickLoginMapPeer(asked)
    if target and self:SendSyncRequest({ betaTarget = target }) and asked then
        asked[target:lower()] = true
    end
    return true
end

-- Equivalent sans Communaute du rattrapage login : au plus 2 SR territoriaux cibles
-- (reponse garantie, snapshot ZA seul) vers des voisins DIRECTS, dont 1 de la
-- faction adverse s'il en existe (ami Battle.net). Le rattrapage est point a point
-- depuis 1.2.4 : un pair a plusieurs relais ne recoit plus de demande.
Overlord.Sync.BETA_LOGIN_CATCHUP_TARGETS = 2
Overlord.Sync.BETA_LOGIN_CATCHUP_ENEMY_TARGETS = 1
Overlord.Sync.BETA_LOGIN_CATCHUP_FIRST_DELAY = 12
Overlord.Sync.BETA_LOGIN_CATCHUP_RETRY_DELAY = 20
Overlord.Sync.BETA_LOGIN_CATCHUP_MAX_ATTEMPTS = 3

function Overlord.Sync:ScheduleBetaPeerLoginCatchup()
    if not Overlord.Relay then return false end
    if self._betaLoginCatchupScheduled then return false end
    self._betaLoginCatchupScheduled = true
    C_Timer.After(self.BETA_LOGIN_CATCHUP_FIRST_DELAY or 12, function()
        if Overlord.Sync then Overlord.Sync:RunBetaPeerLoginCatchup(1) end
    end)
    return true
end

function Overlord.Sync:GetBetaPeerFaction(name)
    local faction = self.GetResolvedBNetPlayerFaction and self:GetResolvedBNetPlayerFaction(name)
    if faction == "Alliance" or faction == "Horde" then return faction end
    -- The ladder faction is what the peer said about itself (its own K). It may say
    -- "same faction", never "other faction": only Battle.net proves that (an enemy can
    -- only reach us through a friend). A modified client claiming the other faction
    -- was picked as catch-up responder two rounds out of three by everyone.
    local lb = Overlord.Leaderboard
    local info = lb and lb.GetPlayerInfo and lb:GetPlayerInfo(name)
    faction = info and info.faction
    if (faction == "Alliance" or faction == "Horde") and faction == Overlord.PlayerFaction then return faction end
    return nil
end

-- 2.12.1: whose map is this? As above, or a mate of a group of both factions: the game's roster
-- says his side. Maps only (NoteFullMapReceived, MapNewsSource): the ladder never goes by the group.
function Overlord.Sync:GetMapPeerFaction(name)
    local faction = self:GetBetaPeerFaction(name)
    if faction and faction ~= Overlord.PlayerFaction then return faction end
    local roster = self.GetGroupMemberFaction and self:GetGroupMemberFaction(name) or nil
    if roster == "Alliance" or roster == "Horde" then return roster end
    return faction
end

function Overlord.Sync:RunBetaPeerLoginCatchup(attempt)
    local net = Overlord.Relay
    if not net or Overlord.InstanceSuspended or IsInInstance() then
        self._betaLoginCatchupScheduled = false
        return 0
    end
    local myName = self:GetPlayerFullName()
    local myFaction = Overlord.PlayerFaction
    local enemies, others = {}, {}
    for _, name in ipairs(net:GetDirectPeers()) do
        if name ~= "" and not self:ForeverIdentitiesMatch(name, myName)
            and not self:IsOutdatedMapPeer(name) then
            local faction = self:GetBetaPeerFaction(name)
            if faction and myFaction and faction ~= myFaction then
                enemies[#enemies + 1] = name
            else
                others[#others + 1] = name
            end
        end
    end
    if #enemies + #others == 0 then
        if attempt < (self.BETA_LOGIN_CATCHUP_MAX_ATTEMPTS or 3) then
            C_Timer.After(self.BETA_LOGIN_CATCHUP_RETRY_DELAY or 20, function()
                if Overlord.Sync then Overlord.Sync:RunBetaPeerLoginCatchup(attempt + 1) end
            end)
        else
            self._betaLoginCatchupScheduled = false
        end
        return 0
    end
    self._betaLoginCatchupScheduled = false
    -- Tirage aleatoire : la charge de reponse se repartit entre les pairs.
    local function pick(list, count, out)
        while count > 0 and #list > 0 do
            out[#out + 1] = table.remove(list, math.random(1, #list))
            count = count - 1
        end
    end
    local targets = {}
    pick(enemies, self.BETA_LOGIN_CATCHUP_ENEMY_TARGETS or 2, targets)
    pick(others, (self.BETA_LOGIN_CATCHUP_TARGETS or 3) - #targets, targets)
    pick(enemies, (self.BETA_LOGIN_CATCHUP_TARGETS or 3) - #targets, targets)
    local payload = SRPayload("T")
    for index, target in ipairs(targets) do
        C_Timer.After((index - 1) * 0.25, function()
            if Overlord.Sync and not Overlord.InstanceSuspended then
                pcall(Overlord.Sync.SendWhisper, Overlord.Sync, "SR", payload, target)
            end
        end)
    end
    return #targets
end

-- A complete map was accepted: when, and when from the other faction (the periodic
-- pull toward the other faction only waits for those).
function Overlord.Sync:NoteFullMapReceived(sender)
    local now = GetTime()
    self._lastFullZaAt = now
    self._mapRetryChain = 0
    local theirs, mine = self:GetMapPeerFaction(sender), Overlord.PlayerFaction
    if theirs and mine and theirs ~= mine then
        self._lastEnemyFullZaAt = now
    else
        self._lastOwnFullZaAt = now
        -- 2.2.2: and whether it came from outside our guild (RunPeriodicMapCatchup).
        local lane = Overlord.GuildLane
        if not (lane and lane.IsGuildMate and lane:IsGuildMate(sender)) then self._lastOwnFarZaAt = now end
    end
end

-- Rattrapage periodique de la carte : le canal ne porte plus les photos ZA. Un seul
-- voisin direct par tour (reponse garantie, sans relais), un tour sur deux vers
-- l'autre faction, et aucun tour si une carte complete vient d'arriver.
-- La carte est juste en quelques minutes meme si des alertes se perdent.
Overlord.Sync.BETA_MAP_CATCHUP_INTERVAL = 150
Overlord.Sync.BETA_MAP_CATCHUP_JITTER = 30

function Overlord.Sync:SchedulePeriodicMapCatchup()
    if self._mapCatchupArmed then return false end
    self._mapCatchupArmed = true
    C_Timer.After(self.BETA_MAP_CATCHUP_INTERVAL + math.random(0, self.BETA_MAP_CATCHUP_JITTER), function()
        local sync = Overlord.Sync
        if not sync then return end
        sync._mapCatchupArmed = nil
        pcall(sync.RunPeriodicMapCatchup, sync)
        sync:SchedulePeriodicMapCatchup()
    end)
    return true
end

function Overlord.Sync:RunPeriodicMapCatchup()
    local net = Overlord.Relay
    if not net or Overlord.InstanceSuspended or IsInInstance() then return false end
    local myName = self:GetPlayerFullName()
    local myFaction = Overlord.PlayerFaction
    local enemies, allies = {}, {}
    for _, name in ipairs(net:GetDirectPeers()) do
        if name ~= "" and not self:ForeverIdentitiesMatch(name, myName)
            and not self:IsOutdatedMapPeer(name) then
            local faction = self:GetBetaPeerFaction(name)
            if faction and myFaction and faction ~= myFaction then
                enemies[#enemies + 1] = name
            else
                allies[#allies + 1] = name
            end
        end
    end
    -- A map received within the interval skips this pull. Tried at 60 s in 1.2.4
    -- testing: every client pulled far more often and full replies flooded the relay.
    -- 1.7.2: a ZA carries no keep/outpost claim and the targeted pull is the only
    -- way to learn a capture we did not witness: a held site still waiting for
    -- its snapshot keeps the pull.
    -- 1.8.2: the other faction's turn only looks at maps that came from the other
    -- faction. On a busy channel our own side's maps arrive all the time, so this
    -- pull never ran: the enemy friend, the only way to the other faction's map,
    -- was never asked, and each faction kept its own captures on its own map.
    -- Likewise our own side's turn only looks at maps of our own side: the other
    -- faction's reply to the previous turn used to hold it back every time.
    local round = (tonumber(self._mapCatchupRound) or 0) + 1
    local lastMapAt = self._lastFullZaAt
    local ownTurn = #enemies == 0
    if #enemies > 0 then
        if (round % 2 == 1) or #allies == 0 then
            lastMapAt = self._lastEnemyFullZaAt
        else
            lastMapAt, ownTurn = self._lastOwnFullZaAt, true
        end
    end
    -- 2.2.2: while the channel's member list stands in for the channel, our own side's turn
    -- waits only for a map from outside our guild: guild mates whose maps kept differing kept
    -- the partner (another guild) from ever being asked, and the guild stayed an island.
    local directory0 = Overlord.ChannelDirectory
    if ownTurn and directory0 and directory0.IsActive and directory0:IsActive() then
        lastMapAt = self._lastOwnFarZaAt
    end
    local outpostWaiting = Overlord.Outpost and Overlord.Outpost.HasStateAwaitingNetwork
        and Overlord.Outpost:HasStateAwaitingNetwork()
    if not outpostWaiting and lastMapAt
        and GetTime() - lastMapAt < self.BETA_MAP_CATCHUP_INTERVAL then
        -- That side's map just came another way: its turn is served, the other
        -- side is next (a skipped turn used to be tried again forever, so one side
        -- whose maps kept arriving kept the other side from ever being asked).
        self._mapCatchupRound = round
        return false
    end
    self._mapCatchupRound = round
    local first, second = allies, enemies
    if self._mapCatchupRound % 2 == 1 then first, second = enemies, allies end
    local list = #first > 0 and first or second
    if #list == 0 then return false end
    -- 2.2.0: one turn of our own side in two goes to a partner of the channel's member list,
    -- from another guild most of the time (SyncDirectory.lua).
    local directory, target = Overlord.ChannelDirectory, nil
    if list == allies and directory and directory.HasPartner then
        local listed = {}
        for _, name in ipairs(allies) do listed[name:lower()] = true end
        local function accept(name) return listed[name:lower()] == true end
        self._mapAllyTurns = (tonumber(self._mapAllyTurns) or 0) + 1
        if self._mapAllyTurns % 2 == 1 and directory:HasPartner(accept) then
            target = directory:PickPartner(accept, "map")
        end
    end
    target = target or list[math.random(1, #list)]
    -- 2.3.0: a guild mate drawn for our own side's turn while a map of our side came within the
    -- interval (the far-map wait above lets this turn through for a partner): the mate would only
    -- send the guild's map again. A held site waiting for its snapshot still pulls.
    local lane = Overlord.GuildLane
    if list == allies and not outpostWaiting and self._lastOwnFullZaAt
        and GetTime() - self._lastOwnFullZaAt < self.BETA_MAP_CATCHUP_INTERVAL
        and lane and lane.IsGuildMate and lane:IsGuildMate(target) then
        return false
    end
    self._mapCatchupLastTarget = target
    local payload = SRPayload("T")
    if directory and directory.BeforeMapPull and directory:BeforeMapPull(target) then
        -- Our presence first, so that an identical map comes back without its pages.
        C_Timer.After(directory.MAP_PULL_DELAY, function()
            local sync = Overlord.Sync
            if sync and not Overlord.InstanceSuspended and not IsInInstance() then
                pcall(sync.SendWhisper, sync, "SR", payload, target)
            end
        end)
        return true
    end
    return self:SendWhisper("SR", payload, target) == true
end


-- Envoi : priorite GROUPE (RAID/PARTY) pour que la sync marche cross-realm, sinon canal Overlord (meme royaume uniquement).
function Overlord.Sync:Send(msgType, data, groupOnly)
    if Overlord.Relay and Overlord.Relay:IsEcho(msgType, data) then return false end
    if self:RelayAlreadyCarries(msgType, data) then return true end
    if msgType == "SR" then data = self:WithoutKeepMarks(data) end
    if Overlord.InstanceSuspended then return end
    -- Filet de securite : IsInInstance/GetInstanceInfo peuvent confirmer une instance
    -- meme quand InstanceSuspended est brievement false (race condition en loading)
    if IsInInstance() then return end
    local msg = msgType
    if data and data ~= "" then
        msg = msgType .. ":" .. data
    end
    if #msg > 255 then return false end

    -- WoW API : PARTY = membres de *votre* groupe (en raid souvent uniquement le sous-groupe ~5).
    -- RAID = tout le raid. Toujours envoyer RAID en raid reel pour la sync 40v40 ; sinon PARTY.
    -- IsInRaid() peut rester vrai alors que le canal RAID refuse (spam "pas de groupe de raid") :
    -- on exige aussi UnitInRaid("player") reel pour prendre la branche RAID.
    -- Apres sortie ARENE/BG, grace period PARTY dans Resume().
    -- WoW 12.0.5 : securecall (evite taint ChatFrame_MessageEventFilters)
    local raidOk = IsInRaid() and UnitInRaid("player")
        and (not self._instanceResumeTime or GetTime() - self._instanceResumeTime > 5)
    if not raidOk and IsInGroup()
        and Overlord.LayerJumper and Overlord.LayerJumper.IsHopGroup and Overlord.LayerJumper:IsHopGroup() then
        return true
    end
    -- 2.3.0: the group shares the channel's message token (Blizzard counts group, raid and channel
    -- together, about one a second; seen live: 9 of 22 group messages refused, code 3, in bursts).
    -- Held here, a relayed copy waits in the relay queue instead of being refused by the server.
    if (raidOk or IsInGroup()) and not self:TakeChannelToken(msgType == "K") then
        return false, "budget"
    end
    if raidOk then
        return self:SendAddonChecked(msg, "RAID")
    end
    if IsInGroup() then
        return self:SendAddonChecked(msg, "PARTY")
    end

    if groupOnly then return false end
    do
        local channelId = self:GetChannelId()
        if channelId then
            -- Meme filtre et meme budget que SendToChannel : sinon un solo envoyait
            -- ZA/DX/ZS en rafale et les refus Blizzard tombaient sur les alertes.
            if msgType ~= "BF" and not self:ChannelCarries(msgType, data, true) then return true end
            -- (K as in SendToChannel: ChannelCarries has already spent its 30 s window.)
            if not self:TakeChannelToken(msgType == "K") then return false end
            return self:SendAddonChecked(msg, "CHANNEL", channelId)
        end
    end
    return false
end

-- Forever : le relais beta porte deja sur le canal et (hors fond, voir GroupCarries)
-- sur le groupe chaque paquet qu'il diffuse. Les copies directes heritees de Retail doublaient K et, pour SR,
-- contournaient la borne de ~3 repondants (une SR directe fait repondre ~95 % du
-- canal). Limite aux types dont le traitement ne depend pas du transport.
-- (EK ne passe plus par le relais : ses copies directes groupe/canal sont les seules.)
Overlord.Sync.RELAY_DEDUP_KINDS = { K = true, SR = true }
function Overlord.Sync:RelayAlreadyCarries(msgType, data)
    if not self.RELAY_DEDUP_KINDS[msgType] then return false end
    local net = Overlord.Relay
    return net ~= nil and net.CarriesBroadcast ~= nil and net:CarriesBroadcast(msgType, data) == true
end

-- C_ChatInfo.SendAddonMessage renvoie Enum.SendAddonMessageResult (0 = succes) ;
-- les anciens clients renvoyaient un booleen. Un envoi refuse par le throttle
-- Blizzard (canal ou prefixe) n'est PAS parti : l'appelant doit le savoir pour
-- reessayer au lieu de perdre le paquet en silence.
-- prefix : celui d'un module a part (OverlordGF des groupes JcJ), OverlordF par defaut.
function Overlord.Sync:SendAddonChecked(msg, chatType, target, prefix)
    -- 2026-12-07: a campaign still being confirmed at login says nothing (Core RulesetHold).
    if Overlord.RulesetHold then return false end
    local result = securecall(C_ChatInfo.SendAddonMessage, prefix or PREFIX, msg, chatType, target)
    local ok = result == nil or result == true or result == 0
    local stats = self._addonSendStats or {}
    self._addonSendStats = stats
    -- (2.9.2: another prefix has its own server allowance: its sends are counted apart, so the
    -- network light and the guild lane read the Overlord network alone.)
    local statKey = (prefix and prefix ~= PREFIX) and (chatType .. ":" .. prefix) or chatType
    local row = stats[statKey] or { ok = 0, refused = 0 }
    stats[statKey] = row
    if ok then
        row.ok = row.ok + 1
    else
        row.refused = row.refused + 1
        row.lastCode, row.lastCodeAt = result, GetTime()
        -- 2.2.0: a whisper refused (the server's throttle): the chain waits for its tokens to refill.
        -- (The server counts each prefix apart: a horn answer or a group sign-up refused says
        -- nothing of the chain's, which would stop carrying kills for nothing.)
        local directory = chatType == "WHISPER" and (not prefix or prefix == PREFIX)
            and Overlord.ChannelDirectory
        -- 2.8.2: an arena whisper refused stops the arena alone (SyncDirectory NoteWhisperRefused).
        if directory and directory.NoteWhisperRefused then
            directory:NoteWhisperRefused(self._arenaSending == true)
        end
    end
    if chatType == "CHANNEL" then
        self:NoteChannelSendKind(self._channelSendKind or msg:match("^([^:]+)") or "?", ok, #msg)
        if self.NoteChannelSendResult then self:NoteChannelSendResult(result, ok) end
    end
    local health = Overlord.NetworkHealth
    if health and health.NoteSend then health:NoteSend(GetTime()) end
    return ok
end

-- /ov network : consommation du quota canal par type de message (session seulement).
-- Un type suivi de * est une copie du relais beta (fragment BF de ce type).
function Overlord.Sync:NoteChannelSendKind(kind, ok, bytes)
    local stats = self._channelKindStats
    if not stats then
        stats = { since = GetTime(), rows = {}, count = 0 }
        self._channelKindStats = stats
    end
    local row = stats.rows[kind]
    if not row then
        if stats.count >= 64 then return end
        row = { sent = 0, refused = 0, bytes = 0 }
        stats.rows[kind] = row
        stats.count = stats.count + 1
    end
    if ok then row.sent = row.sent + 1 else row.refused = row.refused + 1 end
    row.bytes = row.bytes + (tonumber(bytes) or 0)
end

function Overlord.Sync:GetChannelKindDiagnostics(maxRows)
    local stats = self._channelKindStats
    if not stats then return { "Channel by type: nothing sent yet this session." } end
    local list = {}
    for kind, row in pairs(stats.rows) do
        list[#list + 1] = { kind = kind, total = row.sent + row.refused, row = row }
    end
    table.sort(list, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.kind < b.kind
    end)
    local lines = { string.format(
        "Channel by type over %d min (refused/attempts, * = relay copy):",
        math.floor((GetTime() - stats.since) / 60)) }
    local parts = {}
    for i = 1, math.min(#list, tonumber(maxRows) or 12) do
        local e = list[i]
        parts[#parts + 1] = string.format("%s %d/%d", e.kind, e.row.refused, e.total)
        if #parts == 4 then
            lines[#lines + 1] = "  " .. table.concat(parts, ", ")
            parts = {}
        end
    end
    if #parts > 0 then lines[#lines + 1] = "  " .. table.concat(parts, ", ") end
    return lines
end

-- Variante pour les producteurs qui envoient ensuite explicitement au canal.
-- Sans cette garde, Send() retombe deja sur CHANNEL en solo et le meme paquet
-- est emis deux fois (puis parse/dedup deux fois chez chaque receveur).
function Overlord.Sync:SendToGroup(msgType, data)
    return self:Send(msgType, data, true)
end

-- Forever : Blizzard n'accepte qu'environ 1 message addon/s par joueur sur un
-- canal (mesure 2026-09-27 : les joueurs en file plafonnent a 30 messages / 30 s ;
-- au-dela, code 8). Le budget est donc un debit de messages, pas d'octets.
-- Mesure 2026-09-27 : a 0,6 msg/s en moyenne, les rafales de 2 etaient encore
-- refusees (20 %). Blizzard n'accepte qu'un message a la fois : pas de rafale.
Overlord.Sync.CHANNEL_MSG_PER_SEC = 0.8
Overlord.Sync.CHANNEL_MSG_BURST = 1
Overlord.Sync.CHANNEL_KILL_INTERVAL = 30
-- Donnees lentes ou deja portees par les rattrapages cibles (HR, SR whisper,
-- rattrapage de carte) : jamais sur le canal, ou elles etaient refusees a 100 %.
-- 2.8.2: the Gurubashi Arena (AC, AQ, AL) neither: the channel's and the group's one message a
-- second belongs to the kills (SyncRelay ARENA).
Overlord.Sync.CHANNEL_OFF_KINDS = { GK = true, GC = true, GA = true, GH = true, G7 = true, LO = true, LOC = true, LK = true, LC = true, LR = true, ZA = true,
    AC = true, AQ = true, AL = true, BC = true, SQ = true, SL = true }

function Overlord.Sync:TakeChannelToken(critical)
    local now = GetTime()
    local burst = self.CHANNEL_MSG_BURST
    local tokens = math.min(burst, (self._channelTokens or burst)
        + math.max(0, now - (self._channelTokensAt or now)) * self.CHANNEL_MSG_PER_SEC)
    self._channelTokensAt = now
    if tokens < 1 and not critical then
        self._channelTokens = tokens
        return false
    end
    -- Un message final critique passe quand meme ; la dette retarde les suivants.
    self._channelTokens = math.max(-1, tokens - 1)
    return true
end

-- Lecture seule du budget : le relais evite de faire tourner a vide ses copies canal.
function Overlord.Sync:ChannelTokenReady()
    local tokens = (self._channelTokens or self.CHANNEL_MSG_BURST)
        + math.max(0, GetTime() - (self._channelTokensAt or GetTime())) * self.CHANNEL_MSG_PER_SEC
    return tokens >= 1
end

-- Our own kill total leaves on the channel within two seconds: whatever could take its place waits.
-- (It never waits itself: critical.)
function Overlord.Sync:ChannelKillDue()
    return self._channelKillPending ~= nil
        and (tonumber(self._channelKillAt) or 0) + self.CHANNEL_KILL_INTERVAL - GetTime() < 2
end

-- Ce que le canal transporte encore. Forteresses/avant-postes : seulement un siege
-- en cours (alerte « attaque ») ; kills : seulement les notres, un total / 30 s.
function Overlord.Sync:ChannelCarries(kind, payload, isOrigin)
    -- 2.0.1: our own map news (see QueueMapNews), one to three small pages. Whole maps
    -- (14 to 17 pages) stay off the channel.
    if kind == "ZA" then
        return isOrigin == true and type(payload) == "string"
            and payload:match("^@P%-%d+%-%d+:%d+:[1-3]|") ~= nil
    end
    if self.CHANNEL_OFF_KINDS[kind] then return false end
    -- Who sees an enemy capturer (LayerGate): from its author only, one per place and 90 s.
    -- (2.12.1: not when our own kill total is about to leave. As long as one waited, a player who kept
    -- killing never said it: nobody knew an ally to join.)
    if kind == "LW" then return isOrigin == true and not self:ChannelKillDue() end
    if kind == "OP" then
        local status = type(payload) == "string" and payload:match("^v%d+:[^:]*:([^:]*)") or nil
        return status == "in_progress"
    end
    if kind == "EK" then return isOrigin == true end
    if kind ~= "K" then return true end
    if not isOrigin then return false end
    local now = GetTime()
    local interval = self.CHANNEL_KILL_INTERVAL
    local lastAt = tonumber(self._channelKillAt)
    if not lastAt or now - lastAt >= interval then
        self._channelKillAt = now
        self._channelKillPending = nil
        return true
    end
    -- Un total est absolu : seul le dernier compte. Il part a la fin de la fenetre.
    self._channelKillPending = payload
    self:ArmChannelKillFlush(lastAt + interval - now)
    return false
end

-- End of the window: our last own total goes on the channel (where the outbound score
-- bridges read it for the other faction). Inside an instance nothing leaves: it stays
-- pending and Resume flushes it once after the exit.
function Overlord.Sync:ArmChannelKillFlush(delay)
    if self._channelKillArmed then return end
    self._channelKillArmed = true
    C_Timer.After(math.max(0.1, delay), function()
        local sync = Overlord.Sync
        if not sync then return end
        sync._channelKillArmed = nil
        local pending = sync._channelKillPending
        if not pending or Overlord.InstanceSuspended or IsInInstance() then return end
        sync._channelKillPending = nil
        -- The relay never carries this payload on the channel (ChannelCarries refused
        -- its copy), so its 2 s broadcast memory must not turn the flush into a no-op:
        -- a fight's last total queued under 2 s before the window closed was lost.
        -- Critical: one own total per 30 s at most, never lost to other
        -- non-critical channel users (e.g. the live-score bridge, 1.3.2).
        sync._channelKillFlush = pending
        sync:SendToChannel("K", pending, true)
        sync._channelKillFlush = nil
    end)
end

-- Copies automatiques du relais vers le groupe ou le raid. Blizzard ne laisse qu'environ
-- un message addon par seconde et par prefixe au groupe, au raid et au canal reunis
-- (chuchotements exclus) : le groupe suit donc la regle du canal. Le fond (pages de
-- carte, historiques, classement, journal de domination, avant-postes hors siege)
-- passe deja par le relais ; les envois directs au groupe (General, captures, sieges,
-- reponses de synchro) ne passent pas par ici.
function Overlord.Sync:GroupCarries(kind, payload, isOrigin)
    -- CH (a call for help): to its caller's own group once, never a copy passed on.
    if kind == "CH" then return isOrigin == true end
    -- 2.12.1: our own map news (see ChannelCarries): a player with a friend of the other faction
    -- showed its captures while his mates, without the channel, did not.
    if kind == "ZA" then return self:ChannelCarries(kind, payload, isOrigin) end
    -- FK (paliers de combat) : information de fond, deja portee par le relais.
    if self.CHANNEL_OFF_KINDS[kind] or kind == "VB" or kind == "FK" or kind == "LW" then return false end
    if kind == "OP" then
        local status = type(payload) == "string" and payload:match("^v%d+:[^:]*:([^:]*)") or nil
        return status == "in_progress"
    end
    return true
end

-- Envoi supplementaire au canal (pour visibilite cross-faction : ennemis voient captures/zones en cours)
function Overlord.Sync:SendToChannel(msgType, data, critical)
    if Overlord.Relay and Overlord.Relay:IsEcho(msgType, data) then return false end
    if not (msgType == "K" and data == self._channelKillFlush)
        and self:RelayAlreadyCarries(msgType, data) then return true end
    if msgType == "SR" then data = self:WithoutKeepMarks(data) end
    if Overlord.InstanceSuspended or IsInInstance() then return false end
    local channelId = self:GetChannelId()
    if not channelId then return false end
    local msg = msgType
    if data and data ~= "" then msg = msgType .. ":" .. data end
    if #msg > 255 then return false end
    -- Type retire du canal : deja porte ailleurs, ce n'est pas un echec a reessayer.
    if msgType ~= "BF" and not self:ChannelCarries(msgType, data, true) then return true end
    -- Second retour : budget local depasse (pas un refus Blizzard, se recharge seul).
    -- Our own kill total (one per CHANNEL_KILL_INTERVAL at most) is always critical:
    -- a non-critical user such as the live-score bridge must never make it wait 30 s.
    if not self:TakeChannelToken(critical or msgType == "K") then return false, "budget" end
    local sent = self:SendAddonChecked(msg, "CHANNEL", channelId)
    -- Blizzard a accepte ce paquet : la copie de canal du relais serait un doublon.
    if sent == true and msgType ~= "BF" then
        self:NoteChannelCovered(msgType, data, self:GetPlayerFullName())
    end
    return sent
end

-- Pont des scores en direct (1.3.2) : le total adverse accepte de son proprietaire
-- part une fois sur notre canal de faction. LK reste hors canal sinon (les lignes
-- de rattrapage sont point a point), d'ou cet envoi dedie qui evite ChannelCarries.
-- Second return: "wait" when the channel is only busy (our own total waiting, send
-- budget spent, Blizzard refusal): the bridge retries later instead of whispering.
function Overlord.Sync:SendBridgeLKToChannel(payload)
    if Overlord.InstanceSuspended or IsInInstance() then return false end
    if type(payload) ~= "string" or payload == "" then return false end
    local channelId = self:GetChannelId()
    if not channelId then return false end
    local msg = "LK:" .. payload
    if #msg > 255 then return false end
    -- Our own kill total waiting for its channel slot goes first, but only when it is
    -- due within 2 s (Blizzard refuses two messages about 1 s apart): a fighting bridge
    -- has one pending most of the time, and the enemy total waited for tens of seconds.
    if self:ChannelKillDue() then
        return false, "wait"
    end
    if not self:TakeChannelToken(false) then return false, "wait" end
    if self:SendAddonChecked(msg, "CHANNEL", channelId) == true then return true end
    return false, "wait"
end

-- Forever : la presence SH part sur le canal une fois en direct, puis une
-- seconde fois comme copie de canal du relais, sur le meme quota Blizzard de ~1 message/s.
-- On note ici ce que le canal porte deja : envoye et accepte par Blizzard, entendu d'un
-- autre joueur (message identique) ; le relais
-- saute alors sa copie de canal. BNet, groupe et amis ne sont pas touches, et un envoi
-- refuse n'est pas note : la copie du relais reste alors son second essai. Un SH n'a de
-- sens que par son auteur (la charge utile est un numero de shard) : la cle l'inclut.
Overlord.Sync.CHANNEL_COVERED_SEC = 20
Overlord.Sync.CHANNEL_COVERED_MAX = 96
-- Seulement la presence SH : les alertes (OP, ZS en cours) et les evenements terminaux gardent
-- leur copie de relais, celle que les auditeurs du canal retransmettent a leurs amis BNet
-- (et donc a l'autre faction).
Overlord.Sync.CHANNEL_COVER_KINDS = { SH = true }
Overlord.Sync.CHANNEL_COVER_ORIGIN_KINDS = { SH = true }
function Overlord.Sync:ChannelCoverKey(kind, payload, origin)
    if type(kind) ~= "string" or type(payload) ~= "string" or not self.CHANNEL_COVER_KINDS[kind] then
        return nil
    end
    if self.CHANNEL_COVER_ORIGIN_KINDS[kind] then
        if type(origin) ~= "string" or origin == "" then return nil end
        return kind .. "|" .. (self:CanonicalForeverName(origin) or origin):lower() .. "|" .. payload
    end
    return kind .. "|" .. payload
end
function Overlord.Sync:NoteChannelCovered(kind, payload, origin)
    local key = self:ChannelCoverKey(kind, payload, origin)
    if not key then return end
    local rows = self._channelCovered
    if not rows then
        rows = { at = {}, count = 0 }
        self._channelCovered = rows
    end
    local now = GetTime()
    if rows.at[key] == nil then
        if rows.count >= self.CHANNEL_COVERED_MAX then
            for k, at in pairs(rows.at) do
                if now - at > self.CHANNEL_COVERED_SEC then
                    rows.at[k] = nil
                    rows.count = rows.count - 1
                end
            end
            if rows.count >= self.CHANNEL_COVERED_MAX then rows.at, rows.count = {}, 0 end
        end
        rows.count = rows.count + 1
    end
    rows.at[key] = now
end

function Overlord.Sync:ChannelAlreadyCovers(kind, payload, origin)
    local key = self:ChannelCoverKey(kind, payload, origin)
    if not key then return false end
    local rows = self._channelCovered
    local at = rows and rows.at[key]
    return at ~= nil and GetTime() - at <= self.CHANNEL_COVERED_SEC
end

-- Broadcast du shardID courant (permet de detecter si des joueurs sont sur des shards differents)
-- Format : SH:shardID
function Overlord.Sync:BroadcastShard(shardID)
    if shardID == nil then return end
    local payload = tostring(shardID)
    -- SH doit sortir du raid : plusieurs raids peuvent tenir le meme event / shard.
    self:SendToGroup("SH", payload)
    self:SendToChannel("SH", payload)
    -- En 40v40, eviter que chaque client heartbeat vers communaute/BNet.
    -- Raid + canal suffisent pour l'event principal ; les chemins larges restent utiles en petit groupe.
    if Overlord.IsShardHelperActive and Overlord:IsShardHelperActive()
        and (not self.IsLargeEvent or not self:IsLargeEvent()) then
        self:BroadcastToRelay("SH", payload)
    end
end

function Overlord.Sync:_RemoveRecentAddonWhisperNode(node)
    if not node then return end
    if node.previous then
        node.previous.next = node.next
    else
        priv.recentAddonWhisperHead = node.next
    end
    if node.next then
        node.next.previous = node.previous
    else
        priv.recentAddonWhisperTail = node.previous
    end
    priv.recentAddonWhisperNodes[node.key] = nil
    priv.recentAddonWhispers[node.key] = nil
    local baseKey = node.key:match("^([^%-]+)") or node.key
    if priv.recentAddonWhisperAliases[node.key] == node.timestamp then
        priv.recentAddonWhisperAliases[node.key] = nil
    end
    if priv.recentAddonWhisperAliases[baseKey] == node.timestamp then
        priv.recentAddonWhisperAliases[baseKey] = nil
    end
    priv.recentAddonWhisperCount = math.max(0, priv.recentAddonWhisperCount - 1)
end

function Overlord.Sync:_PruneRecentAddonWhispers(now, budget)
    local cutoff = (tonumber(now) or GetTime()) - 120 -- offline filter window (SyncAux)
    local removed = 0
    budget = math.max(1, math.floor(tonumber(budget) or 1))
    while priv.recentAddonWhisperHead
        and priv.recentAddonWhisperHead.timestamp < cutoff
        and removed < budget do
        self:_RemoveRecentAddonWhisperNode(priv.recentAddonWhisperHead)
        removed = removed + 1
    end
end

function Overlord.Sync:_RememberRecentAddonWhisper(target, now)
    local key = target and target:lower()
    if not key or key == "" then return end
    now = tonumber(now) or GetTime()
    self:_PruneRecentAddonWhispers(now, 8)
    local node = priv.recentAddonWhisperNodes[key]
    if node then
        node.timestamp = now
        priv.recentAddonWhispers[key] = now
        priv.recentAddonWhisperAliases[key] = now
        priv.recentAddonWhisperAliases[key:match("^([^%-]+)") or key] = now
        if node ~= priv.recentAddonWhisperTail then
            if node.previous then
                node.previous.next = node.next
            else
                priv.recentAddonWhisperHead = node.next
            end
            if node.next then node.next.previous = node.previous end
            node.previous = priv.recentAddonWhisperTail
            node.next = nil
            if priv.recentAddonWhisperTail then
                priv.recentAddonWhisperTail.next = node
            end
            priv.recentAddonWhisperTail = node
            if not priv.recentAddonWhisperHead then priv.recentAddonWhisperHead = node end
        end
        return
    end
    if priv.recentAddonWhisperCount >= priv.recentAddonWhisperMax then
        self:_RemoveRecentAddonWhisperNode(priv.recentAddonWhisperHead)
    end
    node = { key = key, timestamp = now, previous = priv.recentAddonWhisperTail, next = nil }
    if priv.recentAddonWhisperTail then
        priv.recentAddonWhisperTail.next = node
    else
        priv.recentAddonWhisperHead = node
    end
    priv.recentAddonWhisperTail = node
    priv.recentAddonWhisperNodes[key] = node
    priv.recentAddonWhispers[key] = now
    priv.recentAddonWhisperAliases[key] = now
    priv.recentAddonWhisperAliases[key:match("^([^%-]+)") or key] = now
    priv.recentAddonWhisperCount = priv.recentAddonWhisperCount + 1
end

function Overlord.Sync:SendWhisper(msgType, data, target, direct)
    -- direct: one raw addon whisper even to a relay peer (small unrelayed rows).
    -- A catch-up request to a peer heard only through relays is refused by the
    -- relay (point to point). A plain-whisper fallback was tried in 1.2.4 testing:
    -- far capturers then answered every observer in full and flooded the relay.
    -- A map or history request opens this peer's window for keep/outpost claims
    -- (1.7.2): only a reply we asked for may carry a capture we did not witness.
    if Overlord.Relay and not direct
        and msgType ~= "R1" and msgType ~= "BF" and Overlord.Relay:IsPeer(target) then
        local queued = Overlord.Relay:Send(msgType, data or "", target)
        if queued and msgType == "SR" then
            self:NoteMapAsked(target)
            if self.NoteOutpostClaimPeer then self:NoteOutpostClaimPeer(target, data) end
        end
        return queued
    end
    if Overlord.InstanceSuspended or IsInInstance() then return end
    -- Cible vide / trop courte / espaces : l'API envoie quand meme et Blizzard affiche
    -- "Aucun joueur nommé '' ne joue actuellement" (non filtre par l'ancien pattern (.+)).
    if not target or type(target) ~= "string" then return end
    target = target:match("^%s*(.-)%s*$") or ""
    if not self:IsValidWhisperTarget(target) then return end
    local msg = msgType
    if data and data ~= "" then
        msg = msgType .. ":" .. data
    end
    -- C_ChatInfo refuse silencieusement les messages addon trop longs. Garder
    -- une borne unique ici evite qu'un retry critique (C/NW/route) paraisse
    -- envoye alors qu'il n'a jamais quitte le client.
    if #msg > 255 then return false end
    local now = GetTime()
    self:_RememberRecentAddonWhisper(target, now)
    -- securecall : empeche le taint addon de contaminer SetLastTellTarget
    -- (meme fix que SendToBNet, sinon "secret string value" sur les whispers entrants)
    local sentOk = self:SendAddonChecked(msg, "WHISPER", target)
    if sentOk and msgType == "SR" then
        self:NoteMapAsked(target)
        if self.NoteOutpostClaimPeer then self:NoteOutpostClaimPeer(target, data) end
    end
    return sentOk
end

-- Envoi via Battle.net (cross-faction, cross-realm, amis BNet uniquement)
-- Inclut notre band pour que le recepteur puisse nous identifier (routage bridge)
-- Pas de sync addon cross-region (US vs EU) : Check PvP et SV restent dans le bon pool.
local function IsBNetGameAccountInCurrentRegion(gameAccountID)
    if not gameAccountID then return false end
    if not (C_BattleNet and C_BattleNet.GetGameAccountInfoByID) then return true end
    -- Appel direct sous pcall : plus de closure creee a chaque message BNet.
    local ok, info = pcall(C_BattleNet.GetGameAccountInfoByID, gameAccountID)
    if not ok then return false end
    -- Second value: the account record just read (false when absent), so the receive
    -- path resolves the sender without a second lookup (a new ~1 KB table each).
    return not (info and info.isInCurrentRegion == false), info or false
end

-- BNet transporte une identite de compte synthetique, mais l'API locale expose
-- le personnage Retail actuellement connecte. Le resoudre permet d'afficher un
-- in_progress BNet sans compter WoW+BNet comme deux temoins differents : les
-- deux chemins se dedupliquent sur la meme identite canonique.
-- Battle.net identifie WoW Forever par le projet 18, alors que WOW_PROJECT_ID vaut
-- encore 1 (Retail) sur le client beta : la comparaison directe excluait tous les
-- amis Forever (envoi et reception) et ciblait les amis Retail a la place.
-- Pas de local ici : le chunk Sync.lua est proche de la limite WoW de 200 locals.
function Overlord.Sync:IsForeverBNetProject(projectID)
    if projectID == nil then return true end
    if projectID == 18 then return true end
    return WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID ~= 1 and projectID == WOW_PROJECT_ID
end

local resolvedBNetFactionByPlayer = {}
local function ResolveBNetGameplaySender(sync, gameAccountID, info)
    if not sync or not gameAccountID then return nil end
    -- info: the record OnBNetMessage already read for this message (same handler,
    -- nothing in between); read it here only when called without one.
    if info == nil then
        if not C_BattleNet or not C_BattleNet.GetGameAccountInfoByID then return nil end
        local ok
        ok, info = pcall(C_BattleNet.GetGameAccountInfoByID, gameAccountID)
        if not ok then return nil end
    end
    if not info or not info.characterName or info.characterName == ""
        or (info.clientProgram and info.clientProgram ~= "WoW")
        or not sync:IsForeverBNetProject(info.wowProjectID)
        or info.isInCurrentRegion == false then return nil end
    local fullName = sync.CanonicalForeverName
        and sync:CanonicalForeverName(info.characterName) or nil
    if not fullName then return nil end
    local key = sync.GetCaptureContributorDedupKey
        and sync:GetCaptureContributorDedupKey(fullName) or nil
    local faction = info.factionName
    if key and (faction == "Alliance" or faction == "Horde") then
        resolvedBNetFactionByPlayer[key] = faction
    end
    return fullName
end

function Overlord.Sync:GetResolvedBNetPlayerFaction(playerName)
    local key = self.GetCaptureContributorDedupKey
        and self:GetCaptureContributorDedupKey(playerName) or nil
    return key and resolvedBNetFactionByPlayer[key] or nil
end

function Overlord.Sync:SendToBNet(gameAccountID, msgType, data)
    if not gameAccountID or Overlord.InstanceSuspended or Overlord.RulesetHold or IsInInstance() then return end
    if not IsBNetGameAccountInCurrentRegion(gameAccountID) then return end
    local band = self:GetMyBand()
    local msg = msgType .. ":" .. band
    if data and data ~= "" then msg = msg .. ":" .. data end
    if #msg > 4000 then return end
    if msgType == "BR" or msgType == "BF" then
        msg = "R2:" .. band .. ":" .. msgType .. ":" .. (data or "")
    end
    -- securecall au lieu de pcall : empeche le taint de se propager au systeme de chat
    -- (pcall attrape les erreurs mais laisse le taint contaminer SetLastTellTarget)
    if C_BattleNet and C_BattleNet.SendGameData then
        securecall(C_BattleNet.SendGameData, gameAccountID, PREFIX, msg)
        return true
    end
    return false
end

-- Liste des amis BNet connectes en WoW Forever (meme projet que le client local).
-- 40 (was 15): at launch a player with 30-40 Forever friends, a dozen of them on
-- Overlord, kept only the first 15 of the list and could miss every real bridge.
-- The relay only sends to the live ones plus a few rotating slots, so a longer
-- list costs no extra copy per packet.
local BNET_MAX_FRIENDS = 40
local BNET_DELAY_PER_FRIEND = 0.4
local WOW_CLIENT_PROGRAM = "WoW"
local cachedBNetFriendsList = nil
local cachedBNetFriendsAt = 0
-- Full rescan of every friend and game account in one frame: keep it rare.
local BNET_FRIENDS_CACHE_TTL = 90

local function IsForeverWowGameAccount(game)
    if not game or not game.isOnline or not game.characterName then return false end
    if game.clientProgram ~= WOW_CLIENT_PROGRAM then return false end
    if game.isInCurrentRegion == false then return false end
    return Overlord.Sync:IsForeverBNetProject(game.wowProjectID)
end

local function GetBNetFriendsInWoW()
    local now = GetTime()
    if cachedBNetFriendsList and (now - cachedBNetFriendsAt) < BNET_FRIENDS_CACHE_TTL then
        return cachedBNetFriendsList
    end
    -- Liste expiree : servir l'ancienne et la reconstruire en tranches (25 amis par
    -- image), jamais au milieu du traitement d'un paquet. Un seul bloc coutait
    -- 2-4 ms avec 150-300 amis (audit perf 2026-10-01).
    if cachedBNetFriendsList and C_Timer and C_Timer.After then
        local stale = cachedBNetFriendsList
        if not stale.refreshQueued then
            stale.refreshQueued = true
            local builder = coroutine.create(function()
                return Overlord.Sync:_BuildBNetFriendsList(true)
            end)
            local function step()
                if cachedBNetFriendsList ~= stale then return end
                local ok, result = coroutine.resume(builder)
                if not ok then
                    -- Garder l'ancienne liste ; nouvel essai apres le TTL.
                    stale.refreshQueued = nil
                    cachedBNetFriendsAt = GetTime()
                    return
                end
                if coroutine.status(builder) == "dead" then
                    cachedBNetFriendsList = result or { info = {} }
                    cachedBNetFriendsAt = GetTime()
                else
                    C_Timer.After(0, step)
                end
            end
            C_Timer.After(0, step)
        end
        return stale
    end
    local ok, list = pcall(Overlord.Sync._BuildBNetFriendsList, Overlord.Sync, false)
    cachedBNetFriendsList = ok and list or { info = {} }
    cachedBNetFriendsAt = now
    return cachedBNetFriendsList
end

-- list.info[id] = { faction, name } : le relais beta privilegie les amis de la
-- faction adverse (seuls ponts Horde/Alliance). Methode et non local : le chunk
-- Sync.lua est proche de la limite WoW de 200 locals. sliced : cede la main
-- toutes les 25 amis (appel depuis une coroutine).
function Overlord.Sync:_BuildBNetFriendsList(sliced)
    local list = { info = {} }
    local numFriends = BNGetNumFriends()
    if not numFriends or numFriends == 0 then return list end
    local bridges, sameFaction = {}, {}
    for i = 1, numFriends do
        if sliced and i % 25 == 0 then coroutine.yield() end
        local numAccounts = C_BattleNet and C_BattleNet.GetFriendNumGameAccounts and C_BattleNet.GetFriendNumGameAccounts(i)
        if numAccounts then
            for j = 1, numAccounts do
                local game = C_BattleNet.GetFriendGameAccountInfo(i, j)
                if game and game.gameAccountID and IsForeverWowGameAccount(game)
                    and not list.info[game.gameAccountID] then
                    -- (Indices can shift between slices: a friend seen twice counts once.)
                    local faction = game.factionName
                    list.info[game.gameAccountID] = {
                        faction = faction,
                        name = self:CanonicalForeverName(game.characterName),
                    }
                    local enemy = (faction == "Alliance" or faction == "Horde")
                        and (Overlord.PlayerFaction == "Alliance" or Overlord.PlayerFaction == "Horde")
                        and faction ~= Overlord.PlayerFaction
                    table.insert(enemy and bridges or sameFaction, game.gameAccountID)
                end
            end
        end
    end
    -- Plafond global inchange ; les ponts de faction adverse passent en premier.
    for _, id in ipairs(bridges) do
        if #list >= BNET_MAX_FRIENDS then break end
        list[#list + 1] = id
    end
    for _, id in ipairs(sameFaction) do
        if #list >= BNET_MAX_FRIENDS then break end
        list[#list + 1] = id
    end
    return list
end

-- Envoi aux amis BNet : par le relais (amis vivants d'abord, voir SyncRelay.lua) ;
-- le repli direct (0,4 s entre chaque) ne sert que sans relais.
-- Donnees addon uniquement : rien n'apparait dans le chat (BN_CHAT_MSG_ADDON)
function Overlord.Sync:GetBetaBNetTargets()
    return GetBNetFriendsInWoW()
end

-- Faction et identite Forever d'un ami BNet cible (nil si inconnues).
function Overlord.Sync:GetBetaBNetTargetInfo(gameAccountID)
    local info = GetBNetFriendsInWoW().info
    local row = info and info[gameAccountID]
    if not row then return nil, nil end
    return row.faction, row.name
end

-- Display-only lookup in the bounded, refreshed online-friend cache. Never use
-- a gateway's faction for an earlier author, nor the session-long receive cache.
function Overlord.Sync:GetOnlineBNetPlayerFaction(playerName)
    if not playerName or playerName == "" then return nil end
    local friends = GetBNetFriendsInWoW()
    for _, id in ipairs(friends) do
        local info = friends.info and friends.info[id]
        if info and self:ForeverIdentitiesMatch(playerName, info.name)
            and (info.faction == "Alliance" or info.faction == "Horde") then
            return info.faction
        end
    end
    return nil
end

function Overlord.Sync:SendToBNetFriends(msgType, data)
    if Overlord.Relay then
        return Overlord.Relay:Broadcast(msgType, data or "")
    end
    local friends = GetBNetFriendsInWoW()
    for idx, gameAccountID in ipairs(friends) do
        C_Timer.After((idx - 1) * BNET_DELAY_PER_FRIEND, function()
            if Overlord.Sync and not Overlord.InstanceSuspended then
                Overlord.Sync:SendToBNet(gameAccountID, msgType, data)
            end
        end)
    end
end

-- ==================== Reception des messages ====================

-- Reception des messages Battle.net. Format: msgType:band:payload (band pour routage bridge)
-- Stocke senderID -> band pour savoir quels amis BNet sont dans quelles bands
function Overlord.Sync:OnBNetMessage(message, senderID)
    if Overlord.RulesetHold then return end
    local inRegion, bnetInfo = IsBNetGameAccountInCurrentRegion(senderID)
    if not inRegion then return end
    -- 2.5.3: cut by position, one copy per field (two strsplit copied the rest of every
    -- message twice); same fields as strsplit(":", s, 2) at each step.
    local c1 = type(message) == "string" and message:find(":", 1, true)
    if not c1 then return end
    local msgType = message:sub(1, c1 - 1)
    local c2 = message:find(":", c1 + 1, true)

    -- R2 = enveloppe du relais : R2:<band>:BR|BF:<paquet>
    if msgType == "R2" then
        if c2 then
            self:OnReceiveR2Relay(senderID, message:sub(c1 + 1, c2 - 1), message:sub(c2 + 1), bnetInfo)
        end
        return
    end

    -- Format normal: msgType:band:payload (band = Forever_<pool>_A ou _H)
    local band = c2 and message:sub(c1 + 1, c2 - 1) or message:sub(c1 + 1)
    local payload = c2 and message:sub(c2 + 1) or nil
    -- 1.4.0: a Battle.net friend on another ruleset plays another campaign.
    -- Every Forever client since 1.0.0 sends its band (SendToBNet): a message without
    -- one, or with a realm band of the retail era, says nothing of its ruleset and
    -- went through unchecked. It is read only with a band of our own ruleset.
    -- 2026-11-26: and only if that band is the campaign its realm's friends agree on
    -- (RealmPools:IsBNetBandRefused, noted for every band, refused or not).
    if Overlord.RealmPools:IsBNetBandRefused(bnetInfo, band) then return end
    if not IsCompatibleForeverBand(band) then return end
    -- A direct message from a compatible friend proves a live bridge (relay
    -- envelopes are noted by the relay itself, after their own band check).
    if Overlord.Relay and Overlord.Relay.NoteBNetHeard then
        Overlord.Relay:NoteBNetHeard(senderID)
    end

    local sender = "BNet-" .. tostring(senderID)

    -- Dispatch via fonction nommee (evite de creer une closure pcall a chaque message BNet : GC).
    pcall(self.DispatchBNetMessage, self, msgType, payload, sender, senderID, bnetInfo)
end

-- Dispatch des messages BNet recus (appele sous pcall depuis OnBNetMessage).
function Overlord.Sync:DispatchBNetMessage(msgType, payload, sender, senderID, bnetInfo)
    if msgType == "BR" and Overlord.Relay then
        return Overlord.Relay:Receive(payload, ResolveBNetGameplaySender(self, senderID, bnetInfo), "BNET", senderID)
    elseif msgType == "BF" and Overlord.Relay then
        return Overlord.Relay:ReceiveFragment(payload, ResolveBNetGameplaySender(self, senderID, bnetInfo), "BNET", senderID)
    end
    if self.SenderBurstShouldDrop and self:SenderBurstShouldDrop(self:BurstLimiterKey(sender), msgType) then return end
    if msgType == "K" then
        local gameplaySender = ResolveBNetGameplaySender(self, senderID, bnetInfo) or sender
        self:OnReceiveKill(payload or "", gameplaySender)
    elseif msgType == "EK" then
        self:OnReceiveEnemyKill(payload or "", sender)
    elseif msgType == "C" then
        local gameplaySender = ResolveBNetGameplaySender(self, senderID, bnetInfo) or sender
        self:OnReceiveCapture(payload or "", gameplaySender)
    elseif msgType == "SR" then
        self:OnSyncRequest(senderID, payload or "", "BNET")
    elseif msgType == "ZS" then
        local gameplaySender = ResolveBNetGameplaySender(self, senderID, bnetInfo) or sender
        self:OnReceiveZoneState(payload or "", gameplaySender)
    elseif msgType == "ZA" then
        -- Comme C/ZS, ZA a besoin de l'identite Retail Name-Realm reelle pour
        -- dedupliquer les voix. Le placeholder BNet-ID est volontairement exclu
        -- des quorums et bloquait sinon toute convergence BNet-only.
        local gameplaySender = ResolveBNetGameplaySender(self, senderID, bnetInfo) or sender
        self:OnReceiveZoneAll(payload or "", gameplaySender)
    elseif msgType == "FA" then
        if Overlord.FrontActivity and Overlord.FrontActivity.OnReceiveSyncPayload then
            Overlord.FrontActivity:OnReceiveSyncPayload(payload or "", sender, "BNET")
        end
    elseif msgType == "LK" then
        self:OnReceiveLeaderboardKills(payload or "", sender, "BNET")
    elseif msgType == "LR" then
        self:OnReceiveLeaderboardRace(payload or "", sender, "BNET")
    elseif msgType == "LC" then
        -- Conserver l'identite Retail reelle quand elle est disponible, meme si
        -- LC est maintenant fusionne comme un snapshot monotone sans quorum.
        local gameplaySender = ResolveBNetGameplaySender(self, senderID, bnetInfo) or sender
        self:OnReceiveLeaderboardCaptures(payload or "", gameplaySender, "BNET")
    elseif msgType == "LO" or msgType == "LOC" then
        local gameplaySender = ResolveBNetGameplaySender(self, senderID, bnetInfo) or sender
        if msgType == "LO" then
            self:OnReceiveLeaderboardOutpostTenant(payload or "", gameplaySender, "BNET")
        else
            self:OnReceiveLeaderboardOutpostCount(payload or "", gameplaySender, "BNET")
        end

    elseif msgType == "TV" then
        self:OnReceiveTotalVictory(payload or "", sender, "BNET")
    elseif msgType == "VT" then
        self:OnReceiveVictoryTimestamp(payload or "")
    elseif msgType == "VF" then
        self:OnReceiveVictoryFaction(payload or "")
    elseif msgType == "FR" then
        local gameplaySender = ResolveBNetGameplaySender(self, senderID, bnetInfo) or sender
        self:OnReceiveFrontTruceEndReset(payload or "", gameplaySender, "BNET")
    elseif msgType == "VB" then
        self:OnReceiveVictoryBonus(payload or "", sender, "BNET")
    elseif msgType == "MN" then
        -- (2.2.2: the alert names the miner: the character, not the Battle.net leg.)
        self:OnReceiveMining(payload or "", ResolveBNetGameplaySender(self, senderID, bnetInfo) or sender)
    elseif msgType == "MS" then
        self:OnReceiveMineStock(payload or "", sender)
    elseif msgType == "OP" then
        self:OnReceiveOutpostState(payload or "", sender, "BNET")
    elseif msgType == "OC" then
        self:OnReceiveOutpostCapture(payload or "", sender, "BNET")
    elseif msgType == "SH" then
        self:OnReceiveShard(payload or "", sender, "BNET")
    elseif msgType == "GW" and Overlord.GuildKillAlert then
        Overlord.GuildKillAlert:OnReceiveNetworkAlert(payload or "", sender, "BNET")
    elseif msgType == "FK" and Overlord.FrontActivity then
        Overlord.FrontActivity:OnReceiveKillBracket(payload or "", sender, "BNET")
    end
end

-- Enveloppe Battle.net du relais : R2:<band>:BR|BF:<wire>. Le pair BNet authentifie
-- le dernier saut ; l'auteur d'origine est dans le paquet relais.
function Overlord.Sync:OnReceiveR2Relay(senderID, band, innerMsg, bnetInfo)
    if Overlord.RulesetHold or not innerMsg or not Overlord.Relay then return end
    local envelope = innerMsg:sub(1, 3)
    if envelope ~= "BR:" and envelope ~= "BF:" then return end
    if Overlord.RealmPools:IsBNetBandRefused(bnetInfo, band) then return end
    if not IsCompatibleForeverBand(band) then return end
    if envelope == "BF:" then
        return Overlord.Relay:ReceiveFragment(innerMsg:sub(4), ResolveBNetGameplaySender(self, senderID, bnetInfo), "BNET", senderID)
    end
    return Overlord.Relay:Receive(innerMsg:sub(4), ResolveBNetGameplaySender(self, senderID, bnetInfo), "BNET", senderID)
end

function Overlord.Sync:OnAddonMessage(prefix, message, channel, sender)
    if prefix ~= PREFIX or Overlord.RulesetHold then return end
    -- 1.7.5 : seuls les transports que l'addon emploie. Un fragment relais recu en
    -- SAY/YELL etait reexpedie par chaque auditeur sur le canal et le groupe.
    -- 2.1.1 : GUILD en est, a ses propres conditions (SyncGuild.lua).
    if channel ~= "CHANNEL" and channel ~= "WHISPER" and channel ~= "PARTY"
        and channel ~= "RAID" and channel ~= "BETA" and channel ~= "GUILD" then return end
    if channel == "BETA" and (not Overlord.Relay or not Overlord.Relay:IsDispatching(sender)) then return end
    -- 2.1.1: the guild only carries relay fragments, and our own copy stops there (SyncGuild.lua).
    if channel == "GUILD" then
        -- The guild's call to arms (CG), read only here (never relayed, never from elsewhere).
        if type(message) == "string" and message:sub(1, 3) == "CG:" then
            if self.OnReceiveGuildCall then self:OnReceiveGuildCall(message:sub(4), sender) end
            return
        end
        local guildLane = Overlord.GuildLane
        if not guildLane or not guildLane:OnHeard(message, sender) then return end
    elseif channel == "CHANNEL" then
        -- Our own copy back: the channel carries again. Anyone else: it is not silent.
        if self:IsSenderLocalPlayer(sender) then
            if self._channelRefusedAt and self.NoteChannelReopened then self:NoteChannelReopened() end
        else
            self._channelHeardAt = GetTime()
        end
    end
    if message and message:sub(1, 3) == "BF:" and Overlord.Relay then
        return Overlord.Relay:ReceiveFragment(message:sub(4), sender, channel)
    end

    if self:IsSenderLocalPlayer(sender) then return end

    -- Tracker les joueurs Overlord actifs pour la detection d'events massifs (80v80 sans raid)
    -- Une copie relayee recue directement de son auteur (canal/groupe) remplace
    -- la copie directe supprimee : elle compte pour la detection d'event massif.
    if channel ~= "BETA" or (Overlord.Relay and Overlord.Relay.IsDirectLocalDispatch
        and Overlord.Relay:IsDirectLocalDispatch()) then
        RecordNearbySender(sender)
    end

    local msgType, payload = strsplit(":", message, 2)
    if channel == "CHANNEL" and payload then
        self:NoteChannelCovered(msgType, payload, sender)
    end
    if (msgType == "HR" or msgType == "HB" or msgType == "HA")
        and payload and (payload:sub(1, 2) == "5:" or payload:sub(1, 2) == "6:" or payload:sub(1, 2) == "7:"
            or payload:sub(1, 2) == "8:") then
        if self.OnPagedLeaderboardMessage then
            return self:OnPagedLeaderboardMessage(msgType, payload, sender, channel)
        end
        return
    end
    if self.NoteRaidLateJoinCatchUpResponse then
        self:NoteRaidLateJoinCatchUpResponse(sender, msgType, channel, payload)
    end

    -- Anti-triche : ignore les rafales anormales de messages mutateurs de score.
    -- C et LC ont des seuils compatibles avec les retries et reponses SR normaux.
    -- Une origine relayee (nom ecrit par la passerelle) compte contre la passerelle
    -- qui l'a livree, jamais contre le nom qu'elle porte.
    if self.SenderBurstShouldDrop and self:SenderBurstShouldDrop(self:BurstLimiterKey(sender), msgType) then
        return
    end

    local ok, err = true, nil
    if msgType == "K" then
        self:OnReceiveKill(payload, sender)
    elseif msgType == "EK" then
        self:OnReceiveEnemyKill(payload, sender)
    elseif msgType == "C" then
        ok, err = pcall(self.OnReceiveCapture, self, payload, sender, channel)
    elseif msgType == "SR" then
        ok, err = pcall(self.OnSyncRequest, self, sender, payload, channel)
    elseif msgType == "ZS" then
        self:OnReceiveZoneState(payload, sender, channel)
    elseif msgType == "ZR" then
        if Overlord.CaptureLease and Overlord.CaptureLease.ReceiveRelease then
            ok, err = pcall(Overlord.CaptureLease.ReceiveRelease,
                Overlord.CaptureLease, payload or "", sender)
        end
    elseif msgType == "ZD" then
        -- 2.4.0: defenders the capturer cannot see (ZoneDefense.lua).
        if Overlord.ZoneDefense and Overlord.ZoneDefense.OnReport then
            ok, err = pcall(Overlord.ZoneDefense.OnReport, Overlord.ZoneDefense, payload or "", sender, channel)
        end
    elseif msgType == "NR" then
        ok, err = pcall(self.OnReceiveCaptureNetworkProbeReply,
            self, payload or "", sender, channel)
    elseif msgType == "NC" then
        ok, err = pcall(self.OnReceiveCaptureNetworkRouteCommit,
            self, payload or "", sender, channel)
    elseif msgType == "NA" then
        ok, err = pcall(self.OnReceiveCaptureNetworkRouteAck,
            self, payload or "", sender, channel)
    elseif msgType == "CB" then
        ok, err = pcall(self.OnReceiveCaptureBarrier, self, payload or "", sender)
    elseif msgType == "ZA" then
        ok, err = pcall(self.OnReceiveZoneAll, self, payload, sender)
    elseif msgType == "FA" then
        if Overlord.FrontActivity and Overlord.FrontActivity.OnReceiveSyncPayload then
            ok, err = pcall(Overlord.FrontActivity.OnReceiveSyncPayload,
                Overlord.FrontActivity, payload or "", sender, channel)
        end
    elseif msgType == "LK" then
        self:OnReceiveLeaderboardKills(payload, sender, channel)
    elseif msgType == "LR" then
        self:OnReceiveLeaderboardRace(payload, sender, channel)
    elseif msgType == "LC" then
        self:OnReceiveLeaderboardCaptures(payload, sender, channel)
    -- HR/HB/HC/HA without a "5:"/"6:"/"7:"/"8:" prefix were the v4 ladder exchange, retired
    -- in 1.2.4 (v5-v7 pages are routed above): they are ignored.
    elseif msgType == "LO" or msgType == "LOC" then
        -- The handler confirms the outpost history round itself when it accepts a row.
        ok, err = pcall(msgType == "LO" and self.OnReceiveLeaderboardOutpostTenant
            or self.OnReceiveLeaderboardOutpostCount, self, payload or "", sender, channel)

    elseif msgType == "TV" then
        ok, err = pcall(self.OnReceiveTotalVictory, self, payload, sender, channel)
    elseif msgType == "VT" then
        self:OnReceiveVictoryTimestamp(payload or "")
    elseif msgType == "VF" then
        self:OnReceiveVictoryFaction(payload or "")
    elseif msgType == "FR" then
        self:OnReceiveFrontTruceEndReset(payload or "", sender, channel)
    elseif msgType == "VB" then
        ok, err = pcall(self.OnReceiveVictoryBonus, self, payload or "", sender, channel)
    elseif msgType == "MN" then
        self:OnReceiveMining(payload or "", sender)
    elseif msgType == "MS" then
        self:OnReceiveMineStock(payload or "", sender)
    elseif msgType == "OP" then
        ok, err = pcall(self.OnReceiveOutpostState, self, payload or "", sender, channel)
    elseif msgType == "OC" then
        ok, err = pcall(self.OnReceiveOutpostCapture, self, payload or "", sender, channel)
    elseif msgType == "SH" then
        self:OnReceiveShard(payload or "", sender, channel)
    elseif msgType == "CR" then
        self:OnReceiveClassRequest(payload or "", sender, channel)
    elseif msgType == "CA" then
        self:OnReceiveClassAnswer(payload or "", sender, channel)
    elseif msgType == "GR" then
        if self.OnReceiveGuildRequest then
            ok, err = pcall(self.OnReceiveGuildRequest, self, payload or "", sender, channel)
        end
    elseif msgType == "GY" then
        if self.OnReceiveGuildAnswer then
            ok, err = pcall(self.OnReceiveGuildAnswer, self, payload or "", sender, channel)
        end
    elseif msgType == "GI" then
        if self.OnReceiveGuildIdentity then
            ok, err = pcall(self.OnReceiveGuildIdentity, self, payload or "", sender, channel)
        end
    elseif msgType == "FC" then
        self:OnReceiveFactionCall(payload or "", sender, channel)
    elseif msgType == "CH" then
        if Overlord.HelpCall then
            ok, err = pcall(Overlord.HelpCall.OnReceive, Overlord.HelpCall, payload or "", sender, channel)
        end
    elseif msgType == "BC" then
        if Overlord.CityBosses then
            ok, err = pcall(Overlord.CityBosses.OnReceive, Overlord.CityBosses, msgType, payload or "", sender, channel)
        end
    elseif msgType == "LW" then
        -- 2026-12-21: an ally sees an enemy capturer (LayerGate.lua).
        if Overlord.LayerGate then
            ok, err = pcall(Overlord.LayerGate.OnReceive, Overlord.LayerGate, msgType, payload or "", sender, channel)
        end
    elseif msgType == "SQ" or msgType == "SL" then
        if Overlord.SideBoards then
            ok, err = pcall(Overlord.SideBoards.OnReceive, Overlord.SideBoards, msgType, payload or "", sender, channel)
        end
    elseif msgType == "AC" or msgType == "AQ" or msgType == "AL" then
        if Overlord.Arena then
            ok, err = pcall(Overlord.Arena.OnReceive, Overlord.Arena, msgType, payload or "", sender, channel)
        end
    elseif msgType == "GW" then
        if Overlord.GuildKillAlert then
            ok, err = pcall(Overlord.GuildKillAlert.OnReceiveNetworkAlert,
                Overlord.GuildKillAlert, payload or "", sender, channel)
        end
    elseif msgType == "FK" then
        if Overlord.FrontActivity and Overlord.FrontActivity.OnReceiveKillBracket then
            ok, err = pcall(Overlord.FrontActivity.OnReceiveKillBracket,
                Overlord.FrontActivity, payload or "", sender, channel)
        end
    elseif msgType == "GE" then
        if Overlord.GeneralSync then
            ok, err = pcall(Overlord.GeneralSync.OnReceiveGE,
                Overlord.GeneralSync, payload or "", sender, channel)
        end
    elseif msgType == "GP" then
        if Overlord.GeneralSync then
            ok, err = pcall(Overlord.GeneralSync.OnReceiveGP,
                Overlord.GeneralSync, payload or "", sender, channel)
        end
    elseif msgType == "GX" then
        if Overlord.GeneralSync then
            ok, err = pcall(Overlord.GeneralSync.OnReceiveGX,
                Overlord.GeneralSync, payload or "", sender, channel)
        end
    elseif msgType == "GD" then
        if Overlord.GeneralSync then
            ok, err = pcall(Overlord.GeneralSync.OnReceiveGD,
                Overlord.GeneralSync, payload or "", sender, channel)
        end
    elseif msgType == "GM" then
        if Overlord.GeneralSync then
            ok, err = pcall(Overlord.GeneralSync.OnReceiveGM,
                Overlord.GeneralSync, payload or "", sender, channel)
        end
    end
    if not ok and OverlordDB and OverlordDB.config and OverlordDB.config.debug then
        print("|cFFFF4444[Overlord:dbg]|r Sync " .. tostring(msgType) .. ": " .. tostring(err))
    end
end

-- Recoit SH (shard) : un joueur nous indique son shardID
function Overlord.Sync:OnReceiveShard(payload, sender, channel)
    if not payload or payload == "" then return end
    local shardID = tonumber(payload)
    if shardID == nil then return end
    if Overlord.Shard and Overlord.Shard.SetPlayerShard then
        -- 2.5.4: its own word only when the game names it as the sender. The origin of a relayed
        -- copy is whatever its relay wrote (as for K, LR and ZS): the Layers window keeps such a
        -- layer three minutes, not ten, and never over the player's own word (LayerJumper).
        local own = type(sender) == "string" and sender:sub(1, 5) ~= "BNet-" and sender:sub(1, 7) ~= "Bridge-"
            and not (self.IsUnauthenticatedRelayOrigin and self:IsUnauthenticatedRelayOrigin(sender))
        -- (How it came: an SH of the relay is handed here as "BETA", its real transport is the
        -- relay's own.)
        local transport = channel
        local net = Overlord.Relay
        if channel == "BETA" and net and type(net.context) == "table" then transport = net.context.transport end
        -- (By whisper, only from a player the directory knows, in the member list or, without a
        -- list, in our book, as the layer of a presence is read: anybody can whisper.)
        if own and transport == "WHISPER" then
            local directory = Overlord.ChannelDirectory
            own = directory ~= nil and directory.Known ~= nil and directory:Known(sender) and true or false
        end
        -- (Over Battle.net: a friend of the other faction unless the game shows that character in
        -- ours. The Layers window lists our side only; Overlord.Shard still takes the layer.)
        -- (In a group: the roster says which side a group mate is on.)
        if own and (transport == "PARTY" or transport == "RAID") and self.GetGroupMemberFaction then
            local okSide, side = pcall(self.GetGroupMemberFaction, self, sender)
            if okSide and type(side) == "string" and side ~= Overlord.PlayerFaction then
                own = false
                local jumper = Overlord.LayerJumper
                if jumper and jumper.NoteEnemy then pcall(jumper.NoteEnemy, jumper, sender) end
            end
        end
        if own and transport == "BNET" then
            local okFaction, faction = false, nil
            if self.GetResolvedBNetPlayerFaction then okFaction, faction = pcall(self.GetResolvedBNetPlayerFaction, self, sender) end
            if not (okFaction and faction ~= nil and faction == Overlord.PlayerFaction) then
                own = false
                local jumper = Overlord.LayerJumper
                if jumper and jumper.NoteEnemy then pcall(jumper.NoteEnemy, jumper, sender) end
            end
        end
        Overlord.Shard:SetPlayerShard(sender, shardID, own, self:WordSaidAt(channel))
    end
end

-- ==================== Handlers entrants ====================

-- Un joueur a tue un ennemi (cross-faction : leaderboard melange = tetes a prix)
-- Cap pour les valeurs numeriques recues (anti-exploit : empeche l'injection de scores astronomiques)
local function SyncEpochToCampaignId(epoch)
    epoch = tonumber(epoch) or 0
    if epoch <= 0 then return 0 end
    if Overlord.TimestampToCampaignId then
        return Overlord:TimestampToCampaignId(epoch)
    end
    -- Repli UTC (date("!*t", ...)) aligne sur Core.lua : campaignId identique tous fuseaux NA.
    local t = date("!*t", epoch)
    if not t then return 0 end
    return (t.year * 10000) + (t.month * 100) + t.day
end

local function GetCurrentSyncCampaignStartAndId()
    local now = GetTime()
    if (priv.syncCampaignId or 0) > 0 and now - (priv.syncCampaignCacheAt or 0) < 1 then
        return priv.syncCampaignStart or 0, priv.syncCampaignId or 0, priv.syncCampaignWireEpoch or 0
    end
    local start = (Overlord.GetCurrentCampaignStartTs and Overlord:GetCurrentCampaignStartTs())
        or (OverlordDB and OverlordDB.lastResetTimestamp) or 0
    local wireEpoch = (Overlord.GetCurrentCampaignWireEpoch and Overlord:GetCurrentCampaignWireEpoch()) or start
    local id = SyncEpochToCampaignId(start)
    if id <= 0 then
        id = tonumber(OverlordDB and OverlordDB.campaignId) or 0
    end
    if id <= 0 then
        id = SyncEpochToCampaignId(OverlordDB and OverlordDB.lastResetTimestamp)
    end
    priv.syncCampaignCacheAt = now
    priv.syncCampaignStart = start
    priv.syncCampaignId = id
    priv.syncCampaignWireEpoch = wireEpoch
    return start, id, wireEpoch
end

-- Identite de campagne : on se cale sur la FENETRE hebdomadaire du reset officiel Blizzard
-- (region-wide coherent), pas sur le jour calendaire. Le jour (AAAAMMJJ) derivait selon le fuseau
-- cote NA (mardi continental vs mercredi Oceanique) et faisait rejeter les paquets entre clients
-- d'une meme region -> desync. Un epoch distant est valide s'il tombe dans la meme fenetre
-- [debut campagne ; debut + 1 semaine). 604800 = 7 jours. EU non affecte (reset deja coherent).
local function IsCurrentSyncCampaignEpoch(epoch)
    epoch = tonumber(epoch)
    if not epoch or epoch <= 0 then return false end
    local localStart = GetCurrentSyncCampaignStartAndId()
    if not localStart or localStart <= 0 then return false end
    if Overlord.CampaignEpochsMatch
        and Overlord:CampaignEpochsMatch(epoch, localStart) then
        return true
    end
    return epoch >= localStart and epoch < localStart + 604800
end

function Overlord.Sync:IsCurrentCampaignEpoch(epoch)
    return IsCurrentSyncCampaignEpoch(tonumber(epoch))
end

-- Les messages de score modernes transportent deux epochs :
--   * remoteEpoch = fenetre calendrier officielle utilisee par le protocole ;
--   * BbucketEpoch = campagne reellement estampillee sur le bucket SavedVariables emetteur.
-- Exiger les deux ferme le cas d'un client qui a manque son wipe mais recalcule quand meme le
-- nouvel epoch officiel avant de rediffuser ses anciens totaux.
local function ParseLeaderboardBucketEpochToken(token)
    if type(token) ~= "string" then return nil end
    local epoch = token:match("^B(%d+)$")
    epoch = math.floor(tonumber(epoch) or 0)
    if epoch <= 0 then return nil end
    return epoch
end

local function CampaignEpochsMatch(a, b)
    if Overlord.CampaignEpochsMatch then
        return Overlord:CampaignEpochsMatch(a, b)
    end
    a = math.floor(tonumber(a) or 0)
    b = math.floor(tonumber(b) or 0)
    return a > 0 and b > 0 and math.abs(a - b) <= 3600
end

local function IsCurrentLeaderboardScoreBucket(remoteEpoch, bucketEpochToken)
    remoteEpoch = math.floor(tonumber(remoteEpoch) or 0)
    local bucketEpoch = ParseLeaderboardBucketEpochToken(bucketEpochToken)
    if not bucketEpoch or not IsCurrentSyncCampaignEpoch(remoteEpoch) then return false end
    local currentStart = GetCurrentSyncCampaignStartAndId()
    if not currentStart or currentStart <= 0 then return false end
    if not CampaignEpochsMatch(bucketEpoch, currentStart)
        or not CampaignEpochsMatch(bucketEpoch, remoteEpoch) then
        return false
    end
    -- Ne pas ecrire dans notre propre ancien bucket pendant la courte fenetre entre le reset
    -- Blizzard et le rattrapage local. CheckWeeklyReset/EnsureLeaderboardCampaignFresh le videra.
    if Overlord.Leaderboard and Overlord.Leaderboard.IsCurrentCampaignBucket
        and not Overlord.Leaderboard:IsCurrentCampaignBucket() then
        return false
    end
    return true
end

local function GetLocalLeaderboardBucketEpoch()
    local bucket = OverlordDB and OverlordDB.leaderboard
    local bucketEpoch = bucket and math.floor(tonumber(bucket.campaignStart) or 0) or 0
    local attestedEpoch = OverlordDB
        and math.floor(tonumber(OverlordDB.leaderboardScoreBucketEpoch) or 0) or 0
    if bucketEpoch <= 0 or attestedEpoch <= 0
        or not CampaignEpochsMatch(bucketEpoch, attestedEpoch) then
        return nil
    end
    return attestedEpoch
end

local function PersistSyncedZoneState(zone)
    if not zone or not zone.id or not OverlordDB or not OverlordDB.zones then return end
    local persisted = Overlord.CaptureLease and Overlord.CaptureLease.GetPersistableView
        and Overlord.CaptureLease:GetPersistableView(zone) or zone
    OverlordDB.zones[zone.id] = {
        layout = Overlord.FrontLayoutOf and Overlord:FrontLayoutOf(zone.id) or nil,
        status = persisted.status,
        killsCurrent = persisted.killsCurrent,
        allyKillsCurrent = persisted.allyKillsCurrent,
        enemyKillsCurrent = persisted.enemyKillsCurrent,
        holdTimeElapsed = persisted.holdTimeElapsed,
        capturedTime = persisted.capturedTime,
        updatedAt = persisted.updatedAt,
        owner = persisted.owner,
        previousOwner = persisted.previousOwner,
        assaultFromAvailable = persisted._assaultFromAvailable and true or nil,
    }
    if Overlord.MarkDirty then Overlord:MarkDirty() end
end

-- Un C/ZS ponctuel peut mettre a jour l'etat sous-jacent au login, mais ne doit
-- pas faire disparaitre SYNC sur une seule zone pendant que la carte globale
-- atomique n'est pas encore arrivee ou que la gate bornee n'a pas expire.
function Overlord.Sync:ClearPointSyncLoginQuarantine(zone)
    if not zone then return false end
    -- Un ZS in_progress ne certifie que l'overlay orange. Meme apres le timeout
    -- de login, son socle stable reste en quarantaine jusqu'a C/ZS final ou ZA
    -- global exact ; sinon un simple timer blanchirait une SavedVariable stale.
    if zone.status == "in_progress" and zone._remoteCaptureLease then return false end
    if Overlord.IsLoginCaptureSyncGateActive
        and Overlord:IsLoginCaptureSyncGateActive() then return false end
    zone._loginSyncUnconfirmed = nil
    return true
end

-- Le gagnant de l'election login a deja passe l'assemblage exact, les deux
-- identites distantes et le dry-run global (dont capitales/prerequis). Le
-- rejouer ensuite dans le merge historique zone par zone recreait des vetos
-- locaux APRES les premieres mutations : carte rouge appliquee, quelques zones
-- bleues encore en SYNC. Ce commit ne leve pas lui-meme la quarantaine ; tous
-- les flags sont retires ensemble une fois le lot entier applique.
function Overlord.Sync:ApplyLoginElectedZoneSnapshot(zoneId, ownerCode, owner, ts, ct)
    local zone = Overlord.Zones and Overlord.Zones:GetZone(zoneId)
    local resolvedZone, resolvedFront
    if Overlord.Fronts then
        resolvedZone, resolvedFront = Overlord.Fronts:GetZone(zoneId)
    end
    zone = zone or resolvedZone
    if not zone or not zone._loginSyncUnconfirmed then return false end

    local keepLoginUnconfirmed = zone._loginSyncUnconfirmed
    if Overlord.CaptureLease and Overlord.CaptureLease.Complete then
        Overlord.CaptureLease:Complete(zone)
    end
    if Overlord.Zones and Overlord.Zones.ClearCaptureFinalUnattestedState then
        Overlord.Zones:ClearCaptureFinalUnattestedState(zone)
    end
    -- ClearCaptureFinalUnattestedState nettoie normalement aussi ce flag. Ici
    -- on le conserve jusqu'au commit global, pour ne jamais rendre le lot
    -- partiellement visible si une erreur interrompt la boucle.
    zone._loginSyncUnconfirmed = keepLoginUnconfirmed
    zone.previousOwner = nil
    zone.isHolding = false
    zone.holdAuthorityLocal = nil
    zone.isContested = false
    zone.isPaused = false
    zone.holdTimeElapsed = 0
    zone.holdStartTime = nil
    zone.holdTimeRequired = 120
    zone._syncGateRemoteProgress = nil
    zone._syncGateRemoteProgressUntil = nil

    if ownerCode == "N" then
        zone.owner = nil
        zone.status = "locked"
        zone.capturedTime = nil
    else
        zone.owner = owner
        zone.status = "captured"
        zone.capturedTime = (ct and ct > 0) and ct or ts
    end
    zone.updatedAt = ts
    return true, resolvedFront and resolvedFront.id
end

local function ApplyInactiveFrontCapture(zoneId, newOwner, ts)
    local zone, zoneFront
    if Overlord.Fronts then zone, zoneFront = Overlord.Fronts:GetZone(zoneId) end
    if not zone or Overlord.Zones:GetZone(zoneId) then return false end
    if IsStaleCampaignTimestamp(ts) then return false end
    local loginUnconfirmed = Overlord.IsLoginZoneStateUnconfirmed
        and Overlord:IsLoginZoneStateUnconfirmed(zone)
        and not Overlord.Sync:LoginSaveKeepsItsDate(zone)
    local stateUnconfirmed = loginUnconfirmed or zone._captureFinalUnattested
    -- 2.3.0: compared with the capture it would replace, as the ZS final of the same
    -- capture is (ApplyInactiveFrontZoneState) and as C is on our own front. updatedAt
    -- is the last tick of a followed assault: a final by another player of the group,
    -- dated a second before that tick, was refused when the tick came first and taken
    -- when it came second. A point with no capture date keeps its last update.
    local localFreshness = stateUnconfirmed and 0
        or ((tonumber(zone.capturedTime) or 0) > 0 and tonumber(zone.capturedTime))
        or (zone.updatedAt or 0)
    -- A zone nobody holds here takes any dated capture (see ApplyInactiveFrontZoneState).
    if not zone.owner and zone.status ~= "in_progress" then localFreshness = 0 end
    if localFreshness > ts then return false end
    if localFreshness == ts and zone.owner and zone.owner ~= newOwner
        and Overlord.Sync:DeterministicCaptureTieOwner(zoneId, ts) ~= newOwner then
        return false
    end
    zone.owner = newOwner
    zone.status = "captured"
    zone.capturedTime = ts
    zone.updatedAt = ts
    zone.isHolding = false
    zone.isContested = false
    zone.isPaused = false
    zone.holdTimeElapsed = 0
    zone.holdStartTime = nil
    zone.holdTimeRequired = 120
    Overlord.Sync:ClearPointSyncLoginQuarantine(zone)
    if Overlord.CaptureLease and Overlord.CaptureLease.Complete then
        Overlord.CaptureLease:Complete(zone)
    end
    PersistSyncedZoneState(zone)
    -- La capture peut (de)bloquer des prerequis : rafraichir les statuts local-only du front.
    if zoneFront and Overlord.Zones.RefreshInactiveFrontAvailability then
        Overlord.Zones:RefreshInactiveFrontAvailability(zoneFront.id)
    end
    return true
end

-- Reprend une capture recue tardivement sans transformer l'interpolation locale
-- en donnee reseau. Exemple : un relais conserve hold=0, ts=t0 cinq minutes plus
-- tard ; l'affichage commence a 5:00, tandis que BuildSrZsPayload continue de
-- relayer le couple brut 0/t0. Le plancher est remplace a chaque vrai ZS, ce qui
-- permet encore un retour progressif si le capteur est conteste.
function Overlord.Sync:RebaseRemoteObserverDisplay(
    zone, holdTime, remoteTs, required, resetDisplay, relayedDisplayHold, relayedDisplayAt)
    if not zone then return 0 end
    local req = math.max(1, tonumber(required) or 120)
    local raw = math.max(0, tonumber(holdTime) or 0)
    local now = (Overlord.ServerNow and Overlord.ServerNow() or time())
    local displayHold = tonumber(relayedDisplayHold)
    local displayAt = tonumber(relayedDisplayAt)
    local projected
    -- 2.8.3: a capture of ours on hold on its capturer's client (ZoneDefense): its time does not
    -- run, so a late copy is not aged (it showed 5 to 10 s ahead, then fell back at the next tick).
    local defense = Overlord.ZoneDefense
    if zone.owner == Overlord.PlayerFaction and defense and defense.FollowedOnHold and defense:FollowedOnHold(zone) then
        projected = math.min(req, raw)
        -- (As told, also lower: its capturer's time may fall on hold. Not kept above it after.)
        zone._observerDisplayHold = projected
    elseif displayHold and displayAt and displayHold >= 0 and displayHold <= req
        and displayAt >= (tonumber(remoteTs) or 0) and displayAt <= now + 5 then
        -- Snapshot SR moderne : reprendre l'affichage deja projete par le relais,
        -- puis ajouter seulement le vrai temps de transport. Aucun double-age.
        projected = math.min(req, displayHold + math.max(0, now - displayAt))
    else
        -- Compat anciens ZS : leur seul ancrage est le timestamp de progression.
        local age = math.max(0, now - (tonumber(remoteTs) or now))
        projected = math.min(req, raw + age)
    end
    zone._observerDisplayNetworkFloor = projected
    local display = tonumber(zone._observerDisplayHold)
    if resetDisplay or not display or display < projected then
        zone._observerDisplayHold = projected
    end
    return projected
end

local function ApplyInactiveFrontZoneState(zoneId, status, kills, holdTime, owner, ts,
    _siegePhaseLegacy, holdReq, capturedTimeOverride, capturerName, progressDecision,
    preparedBase, forceConvergence, directTerminalRevert,
    relayedDisplayHold, relayedDisplayAt, deferRefresh)
    local zone, zoneFront
    if Overlord.Fronts then zone, zoneFront = Overlord.Fronts:GetZone(zoneId) end
    if not zone or Overlord.Zones:GetZone(zoneId) then return false end
    local oldStatus, oldOwner = zone.status, zone.owner
    local loginUnconfirmed = Overlord.IsLoginZoneStateUnconfirmed
        and Overlord:IsLoginZoneStateUnconfirmed(zone)
        and not Overlord.Sync:LoginSaveKeepsItsDate(zone)
    local stateUnconfirmed = loginUnconfirmed
        or (status == "captured" and zone._captureFinalUnattested)
        or forceConvergence
    local localTs = stateUnconfirmed and 0 or (zone.updatedAt or 0)
    -- 1.8.2: a zone nobody holds here takes any dated capture; its last update (an
    -- assault given up, a neutral entry merged) is not a capture date.
    if status == "captured" and owner and not zone.owner and zone.status ~= "in_progress" then localTs = 0 end
    if (status == "captured" or status == "in_progress") and not owner then return false end
    if (status == "captured" or status == "in_progress") and IsStaleCampaignTimestamp(ts) then return false end
    -- Ne pas ecraser une capture ou une zone deja capturee par un abandon ZS distant (revert observateur SR).
    if status == "available" or status == "locked" then
        if zone.status == "captured" and zone.owner then return false end
        if zone.capturedTime and zone.capturedTime > 0 then return false end
        -- Fin de timer : attendre un vrai captured/C, pas un abandon observateur.
        if zone.status == "in_progress" then
            local req = zone.holdTimeRequired or 120
            if (zone.holdTimeElapsed or 0) >= req - 1
                and not directTerminalRevert then return false end
        end
    end
    local remoteCapturedTime = tonumber(capturedTimeOverride) or 0
    if status == "captured" and remoteCapturedTime > 0
        and not stateUnconfirmed and (tonumber(zone.capturedTime) or 0) > 0 then
        localTs = tonumber(zone.capturedTime) or localTs
    end
    if ts <= localTs then
        local canHealCapturedTime = status == "captured"
            and owner and zone.owner == owner
            and remoteCapturedTime > (zone.capturedTime or 0)
        local canCaptureNeutralAtSameTs = status == "captured" and owner
            and not zone.owner and ts == localTs
        local canResolveCaptureTie = status == "captured" and owner
            and zone.owner and zone.owner ~= owner
            and remoteCapturedTime > 0
            and remoteCapturedTime == (tonumber(zone.capturedTime) or 0)
            and ts == localTs
            and Overlord.Sync:DeterministicCaptureTieOwner(zoneId, remoteCapturedTime) == owner
        local canCloseDirectLeaseAtSameTs = directTerminalRevert
            and status == "available" and ts == localTs
        if not canHealCapturedTime and not canCaptureNeutralAtSameTs
            and not canResolveCaptureTie and not canCloseDirectLeaseAtSameTs then return false end
    end
    if status == "in_progress" and progressDecision then
        if not Overlord.CaptureLease or not Overlord.CaptureLease.AdoptRemote
            or not Overlord.CaptureLease:AdoptRemote(
                zone, owner, capturerName, progressDecision, preparedBase) then
            return false
        end
        Overlord.Sync:NoteLiveZoneTraffic(zoneId, owner)
    end
    zone.status = status
    zone.killsCurrent = kills
    -- Meme regle que OnReceiveZoneState : LOSING = ignorer, CAPTURING = math.max, observateur = direct.
    -- Front inactif = jamais holdAuthorityLocal, donc toujours observateur : valeur directe.
    if status == "in_progress" and owner == Overlord.PlayerFaction then
        if zone.holdAuthorityLocal and zone.isPaused then
            -- LOSING : ignorer le holdTime distant.
        elseif zone.holdAuthorityLocal then
            zone.holdTimeElapsed = math.max(holdTime or 0, zone.holdTimeElapsed or 0)
        else
            zone.holdTimeElapsed = holdTime or 0
        end
    else
        zone.holdTimeElapsed = holdTime
    end
    if ts > localTs then
        zone.updatedAt = ts
    end
    if status == "available" or status == "locked" then
        zone.isHolding = false
        zone.isContested = false
        zone.isPaused = false
        zone.holdStartTime = nil
        zone.holdTimeElapsed = 0
        local fixedOwner = Overlord.Zones:GetBaseZoneFixedOwner(zoneId)
        zone.owner = fixedOwner or nil
        if fixedOwner then zone.status = "captured" end
    elseif owner then
        zone.owner = owner
    end
    if status == "captured" then
        zone.capturedTime = (remoteCapturedTime > 0) and remoteCapturedTime or ts
        zone.isHolding = false
        zone.isContested = false
        zone.isPaused = false
        zone.holdTimeElapsed = 0
        zone.holdStartTime = nil
        zone.holdTimeRequired = 120
    elseif status == "in_progress" and holdReq and holdReq > 0 then
        zone.holdTimeRequired = holdReq
    end
    if status == "in_progress" and progressDecision then
        Overlord.Sync:RebaseRemoteObserverDisplay(
            zone, holdTime, ts, zone.holdTimeRequired,
            oldStatus ~= status or oldOwner ~= owner,
            relayedDisplayHold, relayedDisplayAt)
    else
        zone._observerDisplayNetworkFloor = nil
    end
    Overlord.Sync:ClearPointSyncLoginQuarantine(zone)
    if status ~= "in_progress" and Overlord.CaptureLease
        and Overlord.CaptureLease.Complete then
        Overlord.CaptureLease:Complete(zone)
    end
    PersistSyncedZoneState(zone)
    -- Le changement d'etat peut (de)bloquer des prerequis : rafraichir les statuts local-only du front.
    -- (2.5.3 : deferRefresh, une carte entiere ZA le fait une fois par front a la fin du lot.)
    if zoneFront and not deferRefresh and Overlord.Zones.RefreshInactiveFrontAvailability then
        Overlord.Zones:RefreshInactiveFrontAvailability(zoneFront.id)
    end
    return true
end

-- Format : name:zoneId (K moderne ci-dessous ; ce marqueur delimite aussi le handler ZS dans les tests)
-- Format moderne :
-- name:zoneId:totalKills:class:faction:epoch:guild:locale:guildAt:BbucketEpoch:level
-- Race : cache Communaute en priorite, LR dedie en fallback (K 13 champs encore accepte).
-- (7.5+) guild = guilde du joueur emetteur (autoritaire si owned). Retro : sans guild (6-7 champs).
-- Rejete si epoch absent ou hors campaignId courant.
-- Meme regle que LK : les anciens clients sans epoch ne peuvent plus
-- injecter des totaux de kills d'une ancienne campagne.
function Overlord.Sync:OnReceiveKill(payload, sender)
    if not payload then return end
    -- Anti-triche : expediteur deja en quarantaine (injection de kills detectee).
    if self.KillAntiSpoofIsBlacklisted and self:KillAntiSpoofIsBlacklisted(sender) then return end
    local rawName, zoneId, totalKills, class, faction, epochStr, guildTag, locTag,
        guildAtTag, raceTag, raceSexTag, bucketEpochToken, levelToken
    if self.ParseKillPayload then
        rawName, zoneId, totalKills, class, faction, epochStr, guildTag, locTag,
            guildAtTag, raceTag, raceSexTag, bucketEpochToken, levelToken =
            self:ParseKillPayload(payload)
    end
    if not rawName or rawName == "" or #rawName > 50 then return end
    -- 2.12.0: his count on the front of the day rides behind the place (KillBar.lua).
    local dayKills
    if Overlord.KillBar then zoneId, dayKills = Overlord.KillBar.Split(zoneId) end
    local remoteEpoch = tonumber(epochStr)
    if not IsCurrentSyncCampaignEpoch(remoteEpoch) then return end
    -- Ancien format ou bucket emetteur encore estampille sur la semaine precedente : aucune
    -- mutation de score. Le rejet intervient avant les votes/metadonnees afin qu'un vieux client
    -- ne puisse pas non plus alimenter indirectement les preuves d'un paquet moderne.
    if not IsCurrentLeaderboardScoreBucket(remoteEpoch, bucketEpochToken) then return end
    -- Normalise le nom pour eviter doublons (pipe, apostrophes unicode, etc.)
    local playerName = self:NormalizeContributorFullName(rawName)
    if not playerName or playerName == "" then return end
    if faction ~= "Alliance" and faction ~= "Horde" then return end
    -- Refuse les placeholders "Unknown" (API WoW sur unite non resolue) pour ne
    -- pas creer de lignes parasites dans le leaderboard via le reseau.
    if not self:AcceptSyncedContributorName(playerName) then return end
    if self.IsDeniedKillContributor and self:IsDeniedKillContributor(playerName) then return end
    if not self.IsEligibleKillContributorLevel
        or not self:IsEligibleKillContributorLevel(levelToken) then
        -- 1.7.5 : un proprietaire au-dela du niveau maximum (les lignes forgees annoncaient 90).
        if (tonumber(levelToken) or 0) > (self.MAX_LADDER_LEVEL or 60)
            and self:KillSyncSenderOwnsPlayer(sender, playerName) then
            self:NoteSuspiciousSender(sender, "over-level K")
        end
        return
    end
    -- Anti-injection : un K transporte toujours le total du joueur qui l'emet
    -- (BroadcastKill = GetPlayerFullName). Sur un canal direct (non BNet), seul le
    -- proprietaire peut crediter son propre nom. BNet/Bridge ne peuvent pas crediter K.
    local isBNetRelay = type(sender) == "string" and sender:sub(1, 5) == "BNet-"
    -- Sans resolution fiable BNet -> personnage courant, un K BNet n'est pas une preuve
    -- d'identite. Les rattrapages cross-realm passent par les snapshots SR/LK.
    if isBNetRelay then return end
    -- Origine Relay relayee : nom choisi par la passerelle. Ni credit, ni
    -- quarantaine (elle viserait le nom usurpe, pas le forgeur). Le score d'un
    -- joueur distant arrive par les snapshots LK.
    if self.IsUnauthenticatedRelayOrigin and self:IsUnauthenticatedRelayOrigin(sender) then return end
    local owned = not isBNetRelay and self:KillSyncSenderOwnsPlayer(sender, playerName)
    if not owned then
        if sender and sender ~= "" and self.KillAntiSpoofRecord then
            self:KillAntiSpoofRecord(sender)
        end
        return
    end
    -- 1.7.5 : un client honnete envoie toujours UnitClass("player"). Un K sans classe
    -- vient d'un client modifie : refuse, et son personnage apparait dans /ov network.
    if not self:IsLadderRowClass(class) then
        self:NoteSuspiciousSender(sender, "classless K")
        return
    end
    self:NoteOwnerKillClaim(playerName, totalKills)
    local observedLevelEligible = self.IsObservedPlayerKillLevelEligible
        and self:IsObservedPlayerKillLevelEligible(playerName)
    if observedLevelEligible == false then return end
    -- K est deja lie au personnage emetteur par KillSyncSenderOwnsPlayer. Ses
    -- metadonnees valides sont donc applicables directement et deviennent
    -- relayables avec le meme score sur tous les clients.
    local classVerified = class and class ~= "" and class ~= "UNKNOWN"
        and self:IsValidCaptureClassToken(class) or false
    local localeVerified = locTag and locTag ~= ""
    local sanitized, clampedByLevel
    if self.SanitizeSyncedKillTotal then
        sanitized, clampedByLevel = self:SanitizeSyncedKillTotal(totalKills, levelToken)
    end
    if not sanitized then
        self:NoteSuspiciousSender(sender, "kill ceiling")
        return
    end
    if clampedByLevel then self:NoteSuspiciousSender(sender, "kill ceiling") end
    totalKills = sanitized
    local totalBefore = Overlord.Leaderboard.GetMaxKillsForDedupName
        and Overlord.Leaderboard:GetMaxKillsForDedupName(playerName)
        or (Overlord.Leaderboard.kills and Overlord.Leaderboard.kills[playerName]) or 0
    -- Meme borne de croissance que les totaux non sollicites : un proprietaire
    -- ne peut pas se donner des milliers de kills d'un seul paquet. Un total reel
    -- grandit bien moins vite que 30 + 1/s ; le rattrapage apres absence passe
    -- par la fenetre "depuis la derniere session".
    totalKills = self:BoundUnsolicitedKillTotal(playerName, totalKills, totalBefore, sender, true)
    -- (Never a count of the day above the total the ranking believes.)
    if dayKills then Overlord.KillBar:TakeToken(dayKills, playerName, faction, totalKills) end
    local guildRegister = tonumber(guildAtTag) and tonumber(guildAtTag) > 0
    local validGuild = guildTag and guildTag ~= ""
        and self.IsValidGuildSyncToken and self:IsValidGuildSyncToken(guildTag) or false
    if validGuild then guildRegister = true end
    if Overlord.Leaderboard.MergeLeaderboardKillMetadata then
        -- Une seule fusion O(1) et une seule invalidation pour toutes les
        -- metadonnees d'un K proprietaire. Les anciens setters reconstruisaient
        -- potentiellement l'index dedup a chaque champ pendant une rafale.
        Overlord.Leaderboard:MergeLeaderboardKillMetadata(
            playerName, levelToken,
            classVerified and class or nil,
            faction,
            localeVerified and locTag or nil,
            validGuild and guildTag or "",
            guildAtTag,
            guildRegister,
            raceTag,
            raceSexTag,
            0,
            true)
    end
    self:MaybeRequestMissingGuild(playerName)
    Overlord.Leaderboard:SetPlayerKills(playerName, totalKills, true)
    -- An opposite-faction owner reaches only its own Battle.net friends: this
    -- client is the bridge and passes the accepted total on to its own faction.
    if Overlord.Relay and Overlord.Relay.NoteOwnerKill then
        pcall(Overlord.Relay.NoteOwnerKill, Overlord.Relay, playerName, faction,
            totalKills, totalBefore, classVerified and class or "", localeVerified and locTag or "",
            remoteEpoch, bucketEpochToken, levelToken)
    end
    -- 2.2.2: a total addressed to us is one its owner told again once it stopped moving
    -- (SyncDirectory SettleStep, 30 s to 10 min after the kill): the ranking takes it, the fights
    -- and rampages do not count it as a kill made now (their base still moves).
    local settled = Overlord.Relay and Overlord.Relay.IsTargetedDispatch
        and Overlord.Relay:IsTargetedDispatch() or nil
    -- Activite uniquement apres toutes les validations K (epoch, identite, anti-spoof, total).
    if not settled and Overlord.FrontActivity and Overlord.FrontActivity.RecordKillActivity then
        Overlord.FrontActivity:RecordKillActivity(zoneId, playerName)
    end
    -- Alerte de raid de guilde : K deja valide, guilde et semaine de score du K.
    if Overlord.GuildKillAlert and Overlord.GuildKillAlert.OnLiveKill then
        Overlord.GuildKillAlert:OnLiveKill(playerName, faction,
            validGuild and guildTag or nil, totalKills, zoneId,
            ParseLeaderboardBucketEpochToken(bucketEpochToken), settled)
    end
    -- Le cache du ladder est deja invalide par les setters, mais un panneau ouvert
    -- n'a pas de ticker : demander explicitement le rendu de l'etat accepte.
    if Overlord.LeaderboardUI and Overlord.LeaderboardUI.RequestRefresh then
        Overlord.LeaderboardUI:RequestRefresh()
    end
end

-- Recoit la race d'un contributeur kills (meta compacte, hors LK).
-- Format : name:raceFile:raceSex:epoch (raceSex 2=homme, 3=femme, 0=inconnu)
function Overlord.Sync:OnReceiveLeaderboardRace(payload, sender, channel)
    if not payload or not Overlord.Leaderboard or not Overlord.Leaderboard.SetPlayerRace then return end
    local rawName, raceFile, raceSex, epochStr, observedAt
    if self.ParseLeaderboardRacePayload then
        rawName, raceFile, raceSex, epochStr, observedAt =
            self:ParseLeaderboardRacePayload(payload)
    end
    if not rawName or not self:IsValidPlayerName(rawName)
        or not raceFile or raceFile == "" then return end
    local remoteEpoch = tonumber(epochStr)
    if not IsCurrentSyncCampaignEpoch(remoteEpoch) then return end
    local playerName = self:NormalizeContributorFullName(rawName)
    if not playerName or playerName == "" then return end
    if not self:AcceptSyncedContributorName(playerName) then return end
    -- 1.7.5 : un nom refuse ou une autre graphie ne recoit pas non plus de race (une
    -- fiche fantome, servie ensuite dans les pages LR). Comptee comme recue.
    if self.IsDeniedKillContributor and self:IsDeniedKillContributor(playerName) then return true end
    if not self:AuthorizeLeaderboardSubject("LR", playerName, sender, channel) then return end
    -- A live LR from anyone but the player (a groupmate's observation, a beacon relayed
    -- past the first hop) only fills a missing race, under the canonical name, dated
    -- no later than now: a sender-chosen future date used to overwrite any race.
    local owner = self.KillSyncSenderOwnsPlayer and self:KillSyncSenderOwnsPlayer(sender, playerName)
    local solicited = (self.IsExpectedPagedLeaderboardDelivery
            and self:IsExpectedPagedLeaderboardDelivery("LR", playerName, sender, channel)) == true
        or self:HasExpectedFullLeaderboardResponse(sender, channel)
    if not owner and not solicited then
        if self.CanonicalForeverName and self:CanonicalForeverName(playerName) ~= playerName then return end
        -- The exact spelling must already be ranked here: a case variant ("D'Arcy" for
        -- "D'arcy") would otherwise add an alias row that relabels the player.
        local lb = Overlord.Leaderboard
        if not ((lb.kills and lb.kills[playerName] ~= nil)
            or (lb.captureCount and lb.captureCount[playerName] ~= nil)) then return true end
        local info = lb.playerInfo and lb.playerInfo[playerName]
        if type(info) == "table" and (info.race or "") ~= "" then return true end
        -- One forged line set a race for every listener and pages re-served it: two
        -- distinct first-hand observers must agree (same rule as class and guild hints).
        -- An observer keeps its own dated race, which the pages carry to everyone.
        if self.IsUnauthenticatedRelayOrigin and self:IsUnauthenticatedRelayOrigin(sender) then return true end
        local token = self.NormalizeRaceFileToken and self:NormalizeRaceFileToken(raceFile) or raceFile
        local sexCode = math.floor(tonumber(raceSex) or 0)
        if sexCode ~= 2 and sexCode ~= 3 then sexCode = 0 end
        if not (token and self.ConcordantLiveHint and self:ConcordantLiveHint("R", playerName,
            tostring(token) .. ":" .. sexCode, sender, GetTime() + 300)) then
            return true
        end
        -- Undated: it fills the gap but loses to any dated observation, here or in pages.
        observedAt = 0
    end
    -- LR est une replique de metadata du classement : SetPlayerRace normalise
    -- le token et departage les conflits par timestamp/ordre canonique.
    Overlord.Leaderboard:SetPlayerRace(playerName, raceFile, raceSex, true, observedAt, true)
    return true
end

-- Recoit un EK (Enemy Kill event) : un allie est mort et a identifie son tueur.
-- Dedup par (killerName + sender) pour eviter de compter le meme kill deux fois
-- (meme victime via plusieurs canaux) tout en acceptant deux kills differents
-- du meme tueur sur deux victimes distinctes.
function Overlord.Sync:OnReceiveEnemyKill(payload, sender)
    if not payload then return end
    -- Anti-triche : expediteur en quarantaine (flood EK = chemin additif non plafonne).
    if self.KillAntiSpoofIsBlacklisted and self:KillAntiSpoofIsBlacklisted(sender) then return end
    local playerName, class, faction, tsStr, zoneId, epochStr = strsplit(":", payload, 6)
    if not playerName or playerName == "" or #playerName > 50 then return end
    -- EK est additif : sans epoch, un vieux client peut gonfler la campagne courante.
    local remoteEpoch = tonumber(epochStr)
    if not IsCurrentSyncCampaignEpoch(remoteEpoch) then return end
    -- Normalisation UTF-8 (apostrophes / tirets typographiques) pour que les clefs
    -- restent identiques entre pairs : sans ca, un nom comme "Vol'jin-Royaume" arrivait
    -- sous deux formes distinctes et creait des doublons dans le classement.
    playerName = self:NormalizeContributorFullName(playerName) or playerName
    -- Refuse les placeholders "Unknown" : un pair non patche aurait pu en emettre.
    if not self:AcceptSyncedContributorName(playerName) then return end

    -- Tueur local : kill deja credite par ProcessKill, ignorer EK entrant.
    if Overlord.Leaderboard and Overlord.Leaderboard.IsLocalDisplayName
        and Overlord.Leaderboard:IsLocalDisplayName(playerName) then
        return
    end

    -- EK ne mute plus aucun score : son seul effet est l'activite de front. Refuser
    -- les emetteurs non fiables avant toute reservation de dedup empeche un flood
    -- public de saturer le registre des evenements utiles.
    if not Overlord.FrontActivity
        or not Overlord.FrontActivity.IsTrustedEventSender
        or not Overlord.FrontActivity:IsTrustedEventSender(sender)
        or not Overlord.FrontActivity.RecordByZoneRef then return end

    local now = GetTime()
    -- Cle = tueur + victime (sender) pour accepter plusieurs kills du meme tueur
    local senderKey = sender and sender:lower() or "unknown"
    local key = playerName:lower() .. ":" .. senderKey
    if recentEKs:Get(key, now) ~= nil then return end
    if not recentEKs:Remember(key, now, now, false) then return end
    -- EK est une preuve de combat non autoritaire pour le score, mais valide pour le panneau.
    if Overlord.FrontActivity.RecordKillActivity then
        Overlord.FrontActivity:RecordKillActivity(zoneId, playerName, tsStr)
    else
        Overlord.FrontActivity:RecordByZoneRef(zoneId, playerName, tsStr)
    end
    -- EK entrant est volontairement non autoritaire : pas de leaderboard, pas de prime,
    -- pas de metadonnees et pas de compteurs zone depuis une simple affirmation de victime.
    return
end

-- Dedup des messages "C" : BroadcastCapture envoie via RAID/PARTY + canal + BNet,
-- le recepteur peut donc recevoir 2-3 copies du meme evenement. Sans dedup, chaque
-- copie incremente captureCount et gonfle le classement.
-- Chat capture : dedup par (zone, faction, capturedTime) + fenetre courte (C + ZS captured).
-- enemy (2.5.1): the caller knows this player is of the other faction (an enemy capture).
local function AppendShardTagToPlayerName(nameHint, shardHint, enemy)
    if not nameHint or nameHint == "" then return nameHint end
    -- (2.5.0: a name from the network goes into a chat line: its escape character is doubled,
    -- so that it can open no colour, texture nor link of its own.)
    if type(nameHint) == "string" and nameHint:find("|", 1, true) then nameHint = nameHint:gsub("|", "||") end
    -- 2.7.0 (Layers OL): only the mark the caller hands over, the one the line of this capture
    -- carried. No lookup by name: the last word heard about a player may be minutes old, differs
    -- from client to client, and would print a code its own panel no longer shows.
    local sid = tonumber(shardHint)
    local shardMod = Overlord.Shard
    if not sid then return nameHint end
    -- 2.7.0 (Layers OL): the mark is shown by its code ("Name, layer #OL37"); a mark without a
    -- number shows nothing. One proven on our layer says so. Plain text: what is clicked is the
    -- "Join" after it (priv.JoinTail: the game's ordinary group invitation, CallAnswer).
    local code = shardMod and shardMod.DisplayCode and shardMod:DisplayCode(sid) or nil
    if not code then return nameHint end
    local ours = shardMod.IsOurLayer and shardMod:IsOurLayer(sid)
    -- After a name the tag takes a comma: the name and the layer read as two things.
    local tag = L and ((ours and L.SHARD_ALERT_NAME_TAG_OURS) or L.SHARD_ALERT_NAME_TAG or L.SHARD_ALERT_TAG)
    return nameHint .. (tag and string.format(tag, code) or (" #" .. code))
end

-- Meme etiquette " #shard" que les alertes de capture, pour les autres modules.
-- mark (2026-12-07): the mark that player's own line carried (keeps and outposts: the OP line's
-- contested field, priv.AlertMarkFor); without it, no code, as for any alert since 2.7.0.
function Overlord.Sync:GetShardAlertTagForPlayer(nameHint, mark)
    if type(nameHint) ~= "string" or nameHint == "" then return "" end
    -- (A name with an escape character is nobody's: its doubled copy has another length.)
    if nameHint:find("|", 1, true) then return "" end
    local tagged = AppendShardTagToPlayerName(nameHint, mark)
    if not tagged or tagged == nameHint then return "" end
    return tagged:sub(#nameHint + 1)
end

-- Somebody else's word about a capturer's mark (a line relayed by a third player): kept for
-- the tooltip, never merged with (Shard:SetPlayerShard, saidAt = false).
local function RememberCapturerShard(capturerName, shardId)
    shardId = tonumber(shardId)
    if not capturerName or capturerName == "" or not shardId then return end
    if Overlord.Shard and Overlord.Shard.SetPlayerShard then
        Overlord.Shard:SetPlayerShard(capturerName, shardId, false, false)
    end
end

-- When the message being handled was said, as a GetTime(): now for a direct one, now minus its
-- age for one the relay delivers (a copy may be two minutes old).
function Overlord.Sync:WordSaidAt(channel)
    local now = GetTime()
    local net = Overlord.Relay
    local context = channel == "BETA" and net and net.context or nil
    local at = type(context) == "table" and tonumber(context.at) or nil
    if at and Overlord.ServerNow then
        return now - math.max(0, Overlord.ServerNow() - at)
    end
    return now
end

-- 2.7.0: only the name itself goes into a capture alert, "First Last". Whatever a sender wrote
-- after it (a hyphen and any text, up to the 50 characters a name may take) is never shown.
function priv.NameForChat(name)
    if type(name) ~= "string" or name == "" then return name end
    local canon = Overlord.Sync:CanonicalForeverName(name)
    if canon then return canon end
    -- (Not a complete name: what stands before any hyphen, nothing when nothing does; never a
    -- control character or an escape bar.)
    local head = (name:match("^([^%-]*)") or ""):gsub("[%c|]", "")
    return (head:match("^%s*(.-)%s*$")) or ""
end

function priv.CaptureIsFresh(ts, limit)
    local now = Overlord.ServerNow and Overlord.ServerNow() or time()
    ts = tonumber(ts) or 0
    return ts > 0 and now - ts <= limit
end

-- The captures of the moment (LayerGate.lua: the Layers OL list, and who sees an enemy capturer).
-- A final line only while the capture is recent. A fault there never reaches the capture.
function priv.NoteGate(place, faction, name, final, ts)
    local gate = Overlord.LayerGate
    if not gate or type(name) ~= "string" or name == "" then return end
    if final and not priv.CaptureIsFresh(ts, gate.DONE_SEC) then return end
    pcall(gate.NoteCapture, gate, place, faction, name, final)
end

function priv.SameContributor(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or a == "" or b == "" then return false end
    local sync = Overlord.Sync
    local ka = sync.GetCaptureContributorDedupKey and sync:GetCaptureContributorDedupKey(a) or a
    local kb = sync.GetCaptureContributorDedupKey and sync:GetCaptureContributorDedupKey(b) or b
    return type(ka) == "string" and type(kb) == "string" and ka:lower() == kb:lower()
end

-- 2.7.0 (Layers OL): the mark of a capture's alert is the one its own line carries, kept per
-- point, so that every client prints the same code and it is the capturer's own. (In priv:
-- the main chunk is close to Lua's 200 locals.)
-- A capture line passed the gates: what it says of its capturer's mark. The capturer's own
-- line, heard from him (no relay hop: WoW or Battle.net names him), is his word and holds the
-- slot three minutes against everybody else's. Any other copy (a relay hop, a third player) is
-- only its source's word: kept per source (the player who handed it to us), and printed only when
-- every source heard lately says the same code. 2026-12-07 (his "faut surtout pas donner de faux
-- codes aux gens"): one modified client relaying a forged line rewrote the code every client
-- printed; now it can at most silence it while the real lines also reach us.
-- lineTs: the line's own timestamp: an older line of the same source, delivered late, never
-- replaces what a newer one said.
-- final: the line that ends the capture. The code "is capturing" printed stays the code of
-- "has been taken" on every client: a final that names another mark (a sign of a layer change
-- in the capture's last seconds) does not replace the one the capture's lines carried.
-- (16 ways per slot, one slot per keep assailant or per front point: the bench's honest raids used 2;
-- a big relay mesh may use more, and past the cap no code is printed.)
local MARK_HOLD_SEC, MARK_AGREE_SEC, MARK_SOURCES_MAX = 180, 45, 16
function priv.NoteLineMark(zoneId, capturerName, mark, sender, channel, lineTs, final)
    if type(zoneId) ~= "string" or type(capturerName) ~= "string" then return end
    local name = capturerName:match("^%s*(.-)%s*$") or ""
    if #name < 2 or #name > 50 then return end
    local shardMod = Overlord.Shard
    local raw = tonumber(mark)
    mark = shardMod and shardMod.ValidMark and shardMod:ValidMark(mark) or nil
    local own = priv.SameContributor(sender, name)
    -- (Said by the capturer himself as the game names him: never a name a relay wrote in.)
    local sync = Overlord.Sync
    local authenticated = own and not (sync.IsUnauthenticatedRelayOrigin and sync:IsUnauthenticatedRelayOrigin(sender))
    priv.alertMarks = priv.alertMarks or {}
    local held = priv.alertMarks[zoneId]
    if not held then
        held = { sources = {} }
        priv.alertMarks[zoneId] = held
    end
    held.sources = held.sources or {}
    lineTs = tonumber(lineTs) or 0
    -- (A line dated ahead of the clock would hold the slot against every later line.)
    local serverNow = Overlord.ServerNow and Overlord.ServerNow() or time()
    -- (Every line is dated by the server clock its sender keeps: a few seconds of drift at most.)
    if lineTs > serverNow + 5 then lineTs = serverNow + 5 end
    local now = GetTime()
    if authenticated then
        local sameCapturer = held.name ~= nil and held.authenticated and priv.SameContributor(held.name, name)
        if sameCapturer and lineTs > 0 and lineTs < (held.ts or 0) then return end
        local keepForFinal = final and sameCapturer and held.mark ~= nil and now - (held.at or 0) <= MARK_HOLD_SEC
        if not keepForFinal then
            held.name, held.mark, held.at, held.ts, held.authenticated = name, mark, now, lineTs, true
        else
            held.at = now
        end
        -- (A mark, an empty field or 0: his own word. Any other number is the chance value of a
        -- 2.6.0 client: nothing is written for it, a row of 0 would only make us say our mark to
        -- a client that cannot read it. Only his word heard from him: a relayed copy merged
        -- players by sight onto whatever code a forged line carried.)
        if shardMod and shardMod.SetPlayerShard and (mark or not raw or raw == 0) then
            shardMod:SetPlayerShard(name, mark or 0, false, Overlord.Sync:WordSaidAt(channel))
        end
        return
    end
    -- The source: the way the copy came, every relay hop after its origin (each hop checked the
    -- one before it: a line a forger put in carries his name in it, and never shares the entry of a
    -- real line one honest neighbour also passed on; usual audit), else its sender.
    local net = Overlord.Relay
    local context = net and net.context
    local via = sender
    if context and (tonumber(context.hops) or 0) > 0 and type(context.path) == "table" and #context.path >= 2 then
        via = table.concat(context.path, ",", 2)
    elseif context and (tonumber(context.hops) or 0) > 0 and type(context.gateway) == "string" then
        via = context.gateway
    end
    if type(via) ~= "string" or via == "" then return end
    local key = via:lower()
    local entry = held.sources[key]
    local sameCapturer = entry ~= nil and priv.SameContributor(entry.name, name)
    if sameCapturer and lineTs > 0 and lineTs < (entry.ts or 0) then return end
    if final and sameCapturer and entry.mark ~= nil and now - entry.at <= MARK_HOLD_SEC then
        entry.at = now
        return
    end
    if not entry then
        -- (A bounded set. Full of live sources, no word is taken and none is printed for three
        -- minutes: making up ways to push the real one out would leave the forger alone.)
        local count = 0
        for k, e in pairs(held.sources) do
            if now - e.at > MARK_HOLD_SEC then held.sources[k] = nil else count = count + 1 end
        end
        if count >= MARK_SOURCES_MAX then
            held.overflowAt = now
            return
        end
        entry = {}
        held.sources[key] = entry
    end
    entry.name, entry.mark, entry.at, entry.ts = name, mark, now, lineTs
end

-- The sources caught saying another code than the others about an assailant of that keep or
-- outpost (its slots "op:<site>:<assailant>", SyncOutpost OpMarkSlot), within three minutes. Such a
-- source counts for none of the site's assailants: a forger alone in telling one raider (whose real
-- lines never reached us) is kept out by what he said of the others (bench MC_FORGER, channel
-- refused). Against the capturer's own word heard from him, only the source that differs.
local function DisputedSources(slotId, now)
    local site = type(slotId) == "string" and slotId:match("^(op:[^:]+:)")
    local disputed = {}
    for id, held in pairs(priv.alertMarks or {}) do
        if id == slotId or (site and id:find(site, 1, true) == 1) then
            -- (Words are compared per capturer: two raiders of one node on two layers is no
            -- dispute; usual audit.)
            local own = held.authenticated and held.name and now - (held.at or 0) <= MARK_AGREE_SEC and held or nil
            local first, split = {}, nil
            if now - (held.overflowAt or -math.huge) <= MARK_HOLD_SEC then
                for key in pairs(held.sources or {}) do disputed[key] = true end
            end
            local function nameKey(name)
                local k = Overlord.Sync.GetCaptureContributorDedupKey and Overlord.Sync:GetCaptureContributorDedupKey(name) or name
                return type(k) == "string" and k:lower() or ""
            end
            if own then first[nameKey(own.name)] = { mark = own.mark } end
            for key, e in pairs(held.sources or {}) do
                if now - e.at <= MARK_HOLD_SEC then
                    local nk = nameKey(e.name)
                    local seen = first[nk]
                    if not seen then
                        first[nk] = { mark = e.mark }
                    elseif e.mark ~= seen.mark then
                        if own and priv.SameContributor(e.name, own.name) then
                            disputed[key] = true
                        else
                            split = split or {}
                            split[nk] = true
                        end
                    end
                end
            end
            if split then
                for key, e in pairs(held.sources) do
                    if now - e.at <= MARK_HOLD_SEC and split[nameKey(e.name)] then disputed[key] = true end
                end
            end
        end
    end
    return disputed
end

-- The mark to print next to that capturer for that point: the one a line of this capture
-- carried, nil when none did (the alert then names no layer). The capturer's own word heard
-- from him in the last 45 s decides alone; otherwise every word of the last three minutes about
-- him (his own older one included) must name the same code, else none is printed: a forged copy
-- can silence the code, never change it while the real lines reach us. (Not "the words of the
-- last seconds": a raider's real lines reach a far defender about once a minute, a forger's every
-- few seconds, and he stayed alone; bench mc_keep_assault_mark.py MC_FORGER.)
function priv.AlertMarkFor(zone, capturerName)
    local held = zone and priv.alertMarks and priv.alertMarks[zone.id]
    if not held then return nil end
    local now = GetTime()
    local own = held.authenticated and held.name and now - (held.at or 0) <= MARK_HOLD_SEC and held or nil
    if own and not priv.SameContributor(own.name, capturerName) then
        -- (What a capturer said himself keeps another name's copies out for half a minute.)
        if now - own.at <= 30 then return nil end
        own = nil
    end
    if own and now - own.at <= MARK_AGREE_SEC then return own.mark end
    -- (A slot flooded with sources has them all disputed: DisputedSources.)
    -- (Three minutes: every line of a capture renews it, about every five seconds; only the
    -- wait between its last line and the alert has to be covered, never a later capture.)
    local disputed = DisputedSources(zone.id, now)
    local agreed, any = nil, false
    if own then agreed, any = own.mark, true end
    for key, e in pairs(held.sources or {}) do
        -- (A disputed source is left out: the others may still agree, or none is left.)
        if now - e.at <= MARK_HOLD_SEC and not disputed[key] and priv.SameContributor(e.name, capturerName) then
            if any and e.mark ~= agreed then return nil end
            agreed, any = e.mark, true
        end
    end
    return agreed
end

-- The mark a capture's own line carried, for a list of captures (LayerGate). kind: "z" a front
-- point, "o" a keep or an outpost.
function Overlord.Sync:CaptureMarkFor(kind, id, name)
    if kind == "o" then
        local slot = self._OpMarkSlot and self._OpMarkSlot(id, name)
        return slot and priv.AlertMarkFor({ id = slot }, name) or nil
    end
    return priv.AlertMarkFor({ id = id }, name)
end

-- The "Join" that ends a capture's line: an ally's asks him, an enemy's asks an ally who sees
-- him (LayerGate). None when his layer is proven ours.
function priv.JoinTail(kind, id, name, enemy, mark)
    local answer, shard = Overlord.CallAnswer, Overlord.Shard
    if not (answer and answer.PlaceLink) or not name or name == "" then return "" end
    if mark and shard and shard.IsOurLayer and shard:IsOurLayer(mark) then return "" end
    local ok, link = pcall(answer.PlaceLink, answer, kind .. "." .. id, name, enemy)
    return ok and link or ""
end

local function RememberCaptureChatTimestamp(tsKey, now)
    if priv.captureChatDedupTs[tsKey] ~= nil then return false end
    if priv.captureChatDedupTsCount >= priv.captureChatDedupTsMax then
        local count, oldestKey, oldestAt = 0, nil, math.huge
        for key, seenAt in pairs(priv.captureChatDedupTs) do
            seenAt = tonumber(seenAt) or 0
            if now - seenAt > 600 then
                priv.captureChatDedupTs[key] = nil
            else
                count = count + 1
                if seenAt < oldestAt then oldestKey, oldestAt = key, seenAt end
            end
        end
        priv.captureChatDedupTsCount = count
        if count >= priv.captureChatDedupTsMax then
            -- (Full of live keys: the oldest gives way. Refusing muted every capture alert
            -- until it expired, up to ten minutes on a busy evening.)
            if oldestKey then
                priv.captureChatDedupTs[oldestKey] = nil
                priv.captureChatDedupTsCount = priv.captureChatDedupTsCount - 1
            end
        end
    end
    priv.captureChatDedupTs[tsKey] = now
    priv.captureChatDedupTsCount = priv.captureChatDedupTsCount + 1
    return true
end

local function PrintCaptureChatOnce(zone, newOwner, capturerName, captureTs)
    if not zone or not zone.id or not newOwner then return end
    local zoneFront
    if Overlord.Fronts and Overlord.Fronts.GetZone then
        zoneFront = select(2, Overlord.Fronts:GetZone(zone.id))
    end
    -- Captures alliees : seulement sur la carte du front ou l'on se trouve (comme sur
    -- Retail). Ailleurs, des centaines de joueurs inonderaient le chat. Les captures
    -- ennemies restent annoncees partout : c'est un appel a defendre. Teste avant
    -- l'anti-doublon : une alerte masquee ne doit pas en bloquer une suivante.
    if newOwner == Overlord.PlayerFaction then
        local activeFrontId = Overlord.Fronts and Overlord.Fronts.activeFrontId
        if not Overlord.InActiveFront or not zoneFront or zoneFront.id ~= activeFrontId then
            return
        end
    end
    -- 2.3.2: only within the chosen alert scope (zone by default, continent or
    -- world). Before the dedup: a hidden alert marks nothing.
    if Overlord.ShouldShowZoneAlert and not Overlord:ShouldShowZoneAlert(zone) then return end
    local now = GetTime()
    local key = zone.id .. ":" .. newOwner
    local dedupSec = zone.isCapital and priv.captureChatDedupCapitalSec or priv.captureChatDedupSec
    captureTs = tonumber(captureTs) or tonumber(zone.capturedTime) or 0
    if captureTs > 0 then
        local tsKey = key .. ":" .. captureTs
        if not RememberCaptureChatTimestamp(tsKey, now) then return end
    end
    local last = priv.captureChatDedup[key]
    if last and now - last < dedupSec then return end
    priv.captureChatDedup[key] = now
    -- `key` = zone connue + faction valide : cardinalite structurellement bornee
    -- a deux fois le nombre fixe de zones, sans besoin de rescanner a chaque chat.

    -- Enemy captures are announced on every front: name the map,
    -- "Thunder Ridge (Durotar) has been taken by...".
    local zoneLabel = zone.name or zone.id
    local mapName = zoneFront and zoneFront.mapName
    if type(mapName) == "string" and mapName ~= "" and mapName ~= zoneLabel then
        zoneLabel = zoneLabel .. " (" .. mapName .. ")"
    end

    -- The capturer's name when there is one (2.7.0: the name itself, priv.NameForChat).
    capturerName = priv.NameForChat(capturerName)
    local mark = capturerName and capturerName ~= "" and priv.AlertMarkFor(zone, capturerName) or nil
    -- 2.12.0: his guild after his name, "Name <Guild>".
    local shownName = AppendShardTagToPlayerName(capturerName, mark, newOwner ~= Overlord.PlayerFaction)
    local holderGuild = Overlord.Zones.GetPointHolder and Overlord.Zones:GetPointHolder(zone) or nil
    if holderGuild and shownName and shownName ~= "" then shownName = shownName .. " <" .. holderGuild .. ">" end
    if newOwner == Overlord.PlayerFaction then
        -- 2026-12-21: an ally's capture names him and his layer, and ends with "Join".
        if capturerName and capturerName ~= "" and L.SYNC_CAPTURED_FRIENDLY_BY then
            Overlord:PrintNotification(string.format("|cFF00FF00[Overlord]|r " .. Overlord:FactionChatIcon(Overlord.PlayerFaction) .. L.SYNC_CAPTURED_FRIENDLY_BY,
                zoneLabel, Overlord.Zones:GetFactionName(), shownName)
                .. priv.JoinTail("z", zone.id, capturerName, false, mark))
        else
            Overlord:PrintNotification(string.format("|cFF00FF00[Overlord]|r " .. Overlord:FactionChatIcon(Overlord.PlayerFaction) .. L.SYNC_CAPTURED_FRIENDLY,
                zoneLabel, Overlord.Zones:GetFactionName()))
        end
    else
        if capturerName and capturerName ~= "" then
            Overlord:PrintNotification(string.format("|cFFFF4444[Overlord]|r " .. Overlord:EnemyFactionChatIcon() .. L.SYNC_CAPTURED_ENEMY_BY,
                zoneLabel, Overlord.Zones:GetEnemyFactionName(), shownName)
                .. priv.JoinTail("z", zone.id, capturerName, true, mark))
        else
            Overlord:PrintNotification(string.format("|cFFFF4444[Overlord]|r " .. Overlord:EnemyFactionChatIcon() .. L.SYNC_CAPTURED_ENEMY,
                zoneLabel, Overlord.Zones:GetEnemyFactionName()))
        end
    end
end
-- (Called by the tests.)
priv.PrintCaptureChatOnce = PrintCaptureChatOnce

local function WasOurZoneBeforeEnemyCapture(oldStatus, oldOwner, oldPreviousOwner, newOwner)
    if not newOwner or not Overlord.PlayerFaction or not Overlord.Zones then return false end
    if newOwner ~= Overlord.Zones:GetEnemyFaction() then return false end
    -- Pendant un in_progress ennemi, owner vaut deja l'ennemi ; previousOwner garde le vrai defenseur.
    return oldOwner == Overlord.PlayerFaction
        or (oldStatus == "in_progress" and oldPreviousOwner == Overlord.PlayerFaction)
end

-- Rejette un ZS/C ennemi anterieur (ou « tag deja fini » a la meme seconde) qui ecraserait
-- notre zone deja captured. Pas de fenetre aveugle : ts > capturedTime = recap legitime conservee.
-- holdTime bas a ts == capturedTime = tag qui demarre (rare, meme seconde) - on laisse passer.

local function ShouldRejectStaleEnemyAttackOnOurCapture(zone, status, owner, ts, holdTime, opts)
    if not zone or not ts or ts <= 0 then return false end
    if not Overlord.PlayerFaction or not Overlord.Zones then return false end
    local ef = Overlord.Zones:GetEnemyFaction()
    if not ef or owner ~= ef then return false end

    opts = opts or {}
    local defenderOwner = opts.defenderOwner or zone.owner
    local defenderStatus = opts.defenderStatus or zone.status
    local capturedAt = opts.capturedTime or zone.capturedTime or 0

    if defenderOwner ~= Overlord.PlayerFaction or capturedAt <= 0 then return false end
    local captureConfirmed = defenderStatus == "captured"
        or (defenderStatus ~= "in_progress" and capturedAt > 0)
    if not captureConfirmed then return false end
    if status ~= "in_progress" and status ~= "captured" then return false end

    -- Recap reelle : evenement reseau strictement apres notre capture confirmee.
    if ts > capturedAt then return false end

    if ts < capturedAt then return true end

    -- ts == capturedAt (time() a la seconde)
    if status == "captured" then
        return true
    end

    local req = zone.holdTimeRequired or 120
    local ht = holdTime or 0
    local staleHoldCutoff = math.min(priv.staleSameSecHoldSec, math.max(req - 15, 10))
    return ht >= staleHoldCutoff
end

local function IsLocalAuthoritativeCapture(zone)
    return zone
        and zone.isHolding
        and zone.holdAuthorityLocal
        and zone.status == "in_progress"
        and zone.owner == Overlord.PlayerFaction
end

local function NormalizeZsCapturerName(name)
    if not name or name == "" then return nil end
    local t = name:match("^%s*(.-)%s*$") or ""
    if #t >= 2 and #t <= 50 then return t end
    return nil
end

local function GetSelfCapturerFullName()
    return Overlord.Sync and Overlord.Sync.GetPlayerFullName and Overlord.Sync:GetPlayerFullName() or nil
end

-- Geometrie du disque uniquement (monture / furtif inclus) : co-presence physique sur le point.
local function IsPlayerPhysicallyOnCaptureDisk(zone)
    if not zone or not Overlord.Zones or not Overlord.Zones.GetCurrentPlayerZone then return false end
    local pz = Overlord.Zones:GetCurrentPlayerZone()
    return pz and pz.id == zone.id
end

-- True si nous capturons encore sur le disque (isHolding ou presence physique active).
local function AllyStillCapturingOnDisk(zone)
    if not zone or zone.status ~= "in_progress" or zone.owner ~= Overlord.PlayerFaction then
        return false
    end
    if zone.isHolding then return true end
    if not Overlord.Zones or not Overlord.Zones.GetCurrentPlayerZone then return false end
    local pz = Overlord.Zones:GetCurrentPlayerZone()
    if not pz or pz.id ~= zone.id then return false end
    if Overlord.ZoneControl and Overlord.ZoneControl.IsPlayerInNonCaptureStateForSync
        and Overlord.ZoneControl:IsPlayerInNonCaptureStateForSync() then
        return false
    end
    return true
end

-- Demande de confirmation ZS alliee in_progress : pas si nous sommes absents du disque apres /reload
-- ou si l'echo ZS pre-reload porte notre propre nom sans capteur actif.
local function CanAllyInProgressZsRequestConfirmation(zone, zsCapturerName)
    if not zone or zone.status ~= "in_progress" or zone.owner ~= Overlord.PlayerFaction then
        return false
    end
    if zone.isHolding and zone.holdAuthorityLocal then return false end
    if zone._restoredInProgress then return false end
    -- Sur le disque sans participer (monture / furtif) : attendre le message C.
    -- Co-captureur actif sans autorite : demander un SR reste lecture seule et evite 00:00 orange.
    if IsPlayerPhysicallyOnCaptureDisk(zone) and not (zone.isHolding and not zone.holdAuthorityLocal) then
        return false
    end
    local selfName = GetSelfCapturerFullName()
    local official = NormalizeZsCapturerName(zsCapturerName)
        or NormalizeZsCapturerName(zone.zsOfficialCapturerName)
    if official and selfName and official == selfName then
        return false
    end
    return true
end

-- Ferme immediatement le bail quand un etat ZS terminal est accepte. Attendre le
-- sweep periodique laisserait une courte fenetre ou SaveState persisterait la
-- base du bail au lieu de la capture finale.
local function CompleteAcceptedZsTerminal(zone, status)
    if not zone or (status ~= "captured" and status ~= "available" and status ~= "locked") then
        return false
    end
    zone.holdTimeRequired = 120
    zone._observerDisplayNetworkFloor = nil
    if Overlord.CaptureLease and Overlord.CaptureLease.Complete then
        Overlord.CaptureLease:Complete(zone)
    end
    return true
end

-- Efface le relais quand l'etat ZS est terminal ou que c'est notre vague de capture.
local function ClearZsRelayAfterZsApply(zone, status, owner)
    if not zone then return end
    if status == "captured" or status == "available" or status == "locked" then
        CompleteAcceptedZsTerminal(zone, status)
        zone.zsRelayCapturerName = nil
        zone.zsRelayCapturerShard = nil
        zone.zsOfficialCapturerName = nil
        zone._zsOfficialCapturerSeenAt = nil
    elseif status == "in_progress" and owner == Overlord.PlayerFaction then
        zone.zsRelayCapturerName = nil
        zone.zsRelayCapturerShard = nil
    end
end

local lastObserverCaptureConfirmationAt = 0

local function RequestObserverCaptureConfirmation(zone)
    if not zone or not Overlord.Sync or not Overlord.Sync.SendSyncRequest then return end
    if Overlord.InstanceSuspended then return end
    local now = GetTime()
    local zoneLast = zone._observerCaptureConfirmPollAt or 0
    if now - zoneLast < TUNING.OBSERVER_CAPTURE_CONFIRMATION_COOLDOWN then return end
    if now - lastObserverCaptureConfirmationAt < TUNING.OBSERVER_CAPTURE_CONFIRMATION_COOLDOWN then return end
    zone._observerCaptureConfirmPollAt = now
    lastObserverCaptureConfirmationAt = now
    -- The lease origin is the best source for a missed terminal C/ZS.
    if Overlord.Sync.SendTargetedObserverMapRequest
        and Overlord.Sync.GetSRPayload then
        Overlord.Sync:SendTargetedObserverMapRequest(
            zone, Overlord.Sync:GetSRPayload("T"))
    end
    -- (2.0.3: SendSyncRequest already goes through the relay; the second relay request
    -- sent here in large events carried a new nonce, escaped the relay dedup and made
    -- every hearer answer twice.)
    Overlord.Sync:SendSyncRequest()
end

-- Observateur distant seulement (pas isHolding) : ZS a 100 % sans message C recu.
-- Ne pas promouvoir localement : demander une confirmation reseau (C, ZS captured, ZA/SR).
local function MaybeRequestAllyCaptureConfirmationFromZs(zone, owner, holdTime, autoReq, syncGateRemoteProgress, zsCapturerName)
    if not zone or not owner or owner ~= Overlord.PlayerFaction then return false end
    if (holdTime or 0) < (autoReq or 120) then return false end
    if zone.isHolding and zone.holdAuthorityLocal then return false end
    -- Monte sur le disque : isHolding reste false mais ce n'est pas un observateur distant.
    if IsPlayerPhysicallyOnCaptureDisk(zone) and not (zone.isHolding and not zone.holdAuthorityLocal) then
        return false
    end
    if syncGateRemoteProgress then return false end
    if not CanAllyInProgressZsRequestConfirmation(zone, zsCapturerName) then return false end
    RequestObserverCaptureConfirmation(zone)
    return true
end

-- Bloque les confirmations/alertes ennemies fantomes quand nous sommes l'assaillant sur le point
-- (faux positifs chat « prise par l'ennemi » avant notre propre message de capture locale).
local function ShouldSkipEnemyCaptureConfirmation(zone, oldStatus, oldOwner)
    if not zone or not Overlord.PlayerFaction then return false end
    if IsLocalAuthoritativeCapture(zone) or AllyStillCapturingOnDisk(zone) then
        return true
    end
    if oldStatus == "in_progress" and oldOwner == Overlord.PlayerFaction
        and zone.isHolding then
        return true
    end
    if oldStatus == "available" or oldStatus == "locked" then
        if Overlord.Zones and Overlord.Zones.GetCurrentPlayerZone then
            local pz = Overlord.Zones:GetCurrentPlayerZone()
            if pz and pz.id == zone.id then return true end
        end
    end
    return false
end

-- Alerte chat quand l'ennemi capture une zone : perte, prise depuis « disponible », ou sync ZA/ZS sans C.
local function ShouldAlertEnemyZoneCapture(oldStatus, oldOwner, oldPreviousOwner, newOwner, zone)
    if not newOwner or not Overlord.PlayerFaction or not Overlord.Zones then return false end
    local enemy = Overlord.Zones:GetEnemyFaction()
    if newOwner ~= enemy then return false end
    if zone and ShouldSkipEnemyCaptureConfirmation(zone, oldStatus, oldOwner) then return false end
    if oldStatus == "captured" and oldOwner == newOwner then return false end
    if WasOurZoneBeforeEnemyCapture(oldStatus, oldOwner, oldPreviousOwner, newOwner) then return true end
    if oldStatus == "available" or oldStatus == "locked" then return true end
    if (not oldOwner or oldOwner == "") and oldStatus ~= "captured" then return true end
    if oldStatus == "in_progress" and oldOwner == newOwner and not oldPreviousOwner then return true end
    return false
end

-- Capteur officiel (9e champ ZS) : autre allie sur le meme point.
-- Compare par cle dedup (pas seulement ==) : un nom relaye par un tiers (ex. bonus defensif
-- Barricade de l'ennemi qui repasse notre propre nom) peut porter une variante Nom / Nom-Royaume
-- de NOUS-MEME si notre royaume n'etait pas encore resolu au tout premier ZS envoye. Sans cette
-- tolerance, on se croit "un autre allie" et on se retire a tort notre propre autorite locale
-- (holdAuthorityLocal), ce qui gele la decroissance hors-zone (reservee au capteur officiel).
local function CapturerNameMatchesSelf(name, selfName)
    if not name or name == "" or not selfName or selfName == "" then return false end
    if name == selfName then return true end
    local sync = Overlord.Sync
    if sync and sync.GetCaptureContributorDedupKey then
        local a = sync:GetCaptureContributorDedupKey(name)
        local b = sync:GetCaptureContributorDedupKey(selfName)
        return a ~= nil and b ~= nil and a == b
    end
    return false
end

-- La presence physique reste necessaire pour les effets irreversibles (Barricade,
-- credit gameplay). L'election reversible du timer accepte aussi un ZS direct :
-- son sender WoW est deja lie au capteur, a la faction et a la vague validee.
function Overlord.Sync:HasIndependentCaptureProgressEvidence(progressDecision)
    return progressDecision and progressDecision.physicalPresenceGuid
        and progressDecision.physicalPresenceGuid ~= "" or false
end

-- Une alerte chat est reversible et ne doit pas attendre un quorum. Le ZS direct
-- est deja lie a l'identite addon du capteur et sa faction a ete verifiee par
-- CaptureLease:ValidateProgress. Les preuves independantes restent obligatoires
-- pour l'autorite locale et les effets gameplay irreversibles.
function Overlord.Sync:CanEmitEnemyCaptureAlert(progressDecision)
    if not progressDecision then return false end
    if progressDecision.direct == true then return true end
    return self:HasIndependentCaptureProgressEvidence(progressDecision)
end

-- Un ZS relaye ne decide plus l'etat : demander directement la photo territoriale
-- au capteur annonce. Le cooldown et la borne evitent tout fan-out/stutter lors
-- d'une rafale de relais communautaires.
function Overlord.Sync:RequestDirectCaptureOriginSnapshot(originName, zoneId)
    local target = NormalizeZsCapturerName(originName)
    if not target or not self:IsValidWhisperTarget(target) then return false end
    local now = GetTime()
    local key = target:lower() .. "\31" .. tostring(zoneId or "")
    local last = priv.captureOriginSrLast[key]
    if last and now - last < 20 then return false end
    local count, oldestKey, oldestAt = 0, nil, nil
    for existingKey, seenAt in pairs(priv.captureOriginSrLast) do
        if now - seenAt > 120 then
            priv.captureOriginSrLast[existingKey] = nil
        else
            count = count + 1
            if not oldestAt or seenAt < oldestAt then
                oldestKey, oldestAt = existingKey, seenAt
            end
        end
    end
    if count >= 64 and oldestKey then priv.captureOriginSrLast[oldestKey] = nil end
    priv.captureOriginSrLast[key] = now
    return self:SendWhisper("SR", SRPayload("T"), target) == true
end

function Overlord.Sync:ShouldDeferToRemoteAllyCapturer(zone, zsCapturerName, progressDecision)
    if not zone then return false end
    if not progressDecision or (progressDecision.direct ~= true
        and not self:HasIndependentCaptureProgressEvidence(progressDecision)) then return false end
    local selfName = GetSelfCapturerFullName()
    if not selfName or selfName == "" then return false end

    local official = zone.zsOfficialCapturerName
    if official and official ~= "" and CapturerNameMatchesSelf(official, selfName) then
        return false
    end

    local remote = NormalizeZsCapturerName(zsCapturerName)
    if remote and not CapturerNameMatchesSelf(remote, selfName) then
        return true
    end

    if official and official ~= "" and not CapturerNameMatchesSelf(official, selfName) then
        return true
    end

    return false
end

function Overlord.Sync:StoreAllyOfficialCapturerFromZs(
    zone, status, owner, zsCapturerName, sender, zsCapturerShard, progressDecision)
    if not zone or status ~= "in_progress" or owner ~= Overlord.PlayerFaction then return end
    if not progressDecision or (progressDecision.direct ~= true
        and not self:HasIndependentCaptureProgressEvidence(progressDecision)) then return end
    local n = NormalizeZsCapturerName(zsCapturerName)
    if n then
        zone.zsOfficialCapturerName = n
        local sid = tonumber(zsCapturerShard)
        if sid then
            RememberCapturerShard(n, sid)
        end
        local s = NormalizeZsCapturerName(sender)
        local senderMatches = s == n
        if not senderMatches and s and Overlord.Sync and Overlord.Sync.GetCaptureContributorDedupKey then
            local sk = Overlord.Sync:GetCaptureContributorDedupKey(s)
            local nk = Overlord.Sync:GetCaptureContributorDedupKey(n)
            senderMatches = sk and nk and sk == nk
        end
        if senderMatches then
            zone._zsOfficialCapturerSeenAt = GetTime()
        end
    end
end

-- Late joiner / co-captureur (monture incluse) : aligner le timer meme si updatedAt local est en avance.
-- Doit aussi basculer status -> in_progress : sinon carte bleue/rouge + timer reseau sans orange.
local function TryAlignAllyCoCaptureTimer(zone, status, owner, holdTime, ts,
    zsCapturerName, sender, zsCapturerShard, progressDecision, adoptRemote)
    if status ~= "in_progress" or owner ~= Overlord.PlayerFaction then return false end
    if not Overlord.Sync:ShouldDeferToRemoteAllyCapturer(
        zone, zsCapturerName, progressDecision) then return false end
    local remoteHold = holdTime or 0
    if zone.status == "in_progress" then
        if remoteHold <= (zone.holdTimeElapsed or 0) then return false end
    elseif remoteHold <= 0 then
        return false
    end
    -- Ne pas regresser une capture confirmee avec un ZS in_progress plus ancien.
    if Overlord.Zones and Overlord.Zones.IsNetworkConfirmedCapture
        and Overlord.Zones:IsNetworkConfirmedCapture(zone) and zone.owner == owner then
        local confirmTs = math.max(zone.capturedTime or 0, zone.updatedAt or 0)
        if ts and confirmTs > 0 and ts <= confirmTs then
            return false
        end
    end
    -- (2.2.2) Ni une capture ennemie plus recente : un ZS allie retarde (ts <= capture ennemie)
    -- la renversait ici alors que les autres clients, par ts > localTs, la gardaient.
    -- (2.3.0) Une zone ennemie n'est jamais "captured" chez nous (Zones la remet en available ou
    -- locked) : la garde regarde tout statut hors siege, comme la regle des C/ZA.
    local capturedAt = tonumber(zone.capturedTime) or 0
    if zone.status ~= "in_progress" and zone.owner and zone.owner ~= owner
        and capturedAt > 0 and not zone._captureFinalUnattested then
        local enemyTs = math.max(capturedAt, zone.updatedAt or 0)
        if ts and ts <= enemyTs then return false end
    end
    -- Toutes les gardes sont passees ; materialiser le bail juste avant la
    -- premiere mutation. Un paquet rejete ne doit jamais toucher le snapshot.
    if adoptRemote and not adoptRemote() then return false end
    if zone.status ~= "in_progress" then
        if not zone.previousOwner then
            zone.previousOwner = zone.owner
        end
        zone.status = "in_progress"
        zone.owner = owner
    end
    zone.holdAuthorityLocal = nil
    zone.holdTimeElapsed = remoteHold
    if ts and ts > 0 then
        zone.updatedAt = math.max(zone.updatedAt or 0, ts)
    end
    if zone.isHolding then
        zone.holdStartTime = GetTime() - remoteHold
    end
    Overlord.Sync:StoreAllyOfficialCapturerFromZs(
        zone, status, owner, zsCapturerName, sender, zsCapturerShard, progressDecision)
    return true
end

-- CR/CA et GR/GY : voir SyncResolution.lua (limite 200 locals WoW par chunk).

-- Suivi des alertes "ennemi capture" par zone.
-- L'INFLATION_BUFFER peut bloquer la mise a jour d'etat (anti-gonflement de timestamp)
-- mais l'alerte chat doit quand meme partir une fois par tentative de capture ennemie.
-- Cooldown filet : en conteste, les ZS alternent souvent A/H (timestamps qui montent) et
-- rouvrent la condition "nouvelle capture" ; le flag enemyWasPushing supprime le gros du spam.

function Overlord.Sync:BumpPrereqChainGrace(zoneId)
    if not zoneId then return end
    priv.prereqGraceUntil[zoneId] = GetTime() + priv.prereqGraceSec
end

-- true = ne pas invalider la capture in_progress pour prerequis casses (vue locale en retard).
function Overlord.Sync:ShouldDeferPrereqChainInvalidate(zoneId)
    local u = priv.prereqGraceUntil[zoneId]
    if not u then return false end
    if GetTime() >= u then
        priv.prereqGraceUntil[zoneId] = nil
        return false
    end
    return true
end

-- Memorise le nom capteur ennemi recu dans un ZS (9e champ) pour relais allie sans isHolding.
local function StoreZsRelayCapturerFromZs(zone, status, owner, zsCapturerName, zsCapturerShard)
    if not zone or not Overlord.PlayerFaction then return end
    if status == "in_progress" and owner and owner ~= Overlord.PlayerFaction
        and zsCapturerName and zsCapturerName ~= "" then
        local tn = zsCapturerName:match("^%s*(.-)%s*$") or ""
        if #tn >= 2 and #tn <= 50 then
            zone.zsRelayCapturerName = tn
            -- 2.5.1: the capturer of an enemy capture is no helper for a layer change, even
            -- before any alert names him (LayerJumper lists the players whose layer we hold).
            local jumper = Overlord.LayerJumper
            if jumper and jumper.NoteEnemy then pcall(jumper.NoteEnemy, jumper, tn) end
            -- (The mark of THIS line or none: a capturer who takes the wave over, or whose
            -- line carries no mark, never inherits the code of the one before.)
            local shardMod = Overlord.Shard
            local sid = shardMod and shardMod.ValidMark and shardMod:ValidMark(zsCapturerShard) or nil
            zone.zsRelayCapturerShard = sid
            if sid then RememberCapturerShard(tn, sid) end
        end
    end
end

local function MaybeRequestEnemyCaptureConfirmationFromZs(zone, owner, holdTime, required, oldStatus, oldOwner)
    if not zone or not owner or owner == Overlord.PlayerFaction then return end
    if (holdTime or 0) < (required or 120) then return end
    if ShouldSkipEnemyCaptureConfirmation(zone, oldStatus, oldOwner) then return end
    RequestObserverCaptureConfirmation(zone)
end

-- Nom affiche alertes : paquet courant, sinon dernier nom ennemi relais valide.
local function EffectiveCapturerNameForAlert(zone, zsCapturerName)
    -- (2.7.0: the name itself, priv.NameForChat: the catch-up lines print it too.)
    local z = zsCapturerName and zsCapturerName:match("^%s*(.-)%s*$") or ""
    if z ~= "" and #z >= 2 and #z <= 50 then return priv.NameForChat(z) end
    local r = zone and zone.zsRelayCapturerName
    if r and type(r) == "string" then
        local t = r:match("^%s*(.-)%s*$") or ""
        if t ~= "" and #t >= 2 and #t <= 50 then return priv.NameForChat(t) end
    end
    return ""
end

-- 2.0: an enemy capture learnt from a map page instead of its live final is counted
-- (/ov network) and said in chat as what it is, a catch-up, with the time of the
-- capture: one line per map, the newest four named. On a front we do not stand on,
-- such a capture changed the map without a word; on our own front it printed the line
-- of a live capture, late and several at once. At login only the captures of the last
-- half hour are told. No message sent; work only when a map changes an owner.
priv.mapCatchupNotice = {}
priv.mapCatchupMaxAge = 6 * 3600
priv.mapCatchupLoginMaxAge = 1800
function Overlord.Sync:NoteMapCatchupCapture(zone, owner, capturedAt, capturerName, atLogin, alertAllowed)
    if not zone or not zone.id or not owner or owner == Overlord.PlayerFaction then return end
    capturedAt = math.floor(tonumber(capturedAt) or 0)
    atLogin = atLogin == true
        or (Overlord.IsCaptureSyncGateActive and Overlord:IsCaptureSyncGateActive()) or false
    self:NoteEnemyCaptureByMap(capturedAt, atLogin, zone.id)
    if not alertAllowed then return end
    -- The assault was followed here and the map ends it: the usual line, capturer named.
    -- (pcall: a chat output that raises, another addon's chat frame for instance, must
    -- not cut the map being applied; the grouped line below is flushed under pcall too.)
    if capturerName and capturerName ~= "" then
        pcall(PrintCaptureChatOnce, zone, owner, capturerName, capturedAt)
        return
    end
    local now = Overlord.ServerNow and Overlord.ServerNow() or time()
    if capturedAt <= 0
        or now - capturedAt > (atLogin and priv.mapCatchupLoginMaxAge or priv.mapCatchupMaxAge) then return end
    local queue = priv.mapCatchupNotice
    if #queue < 64 then queue[#queue + 1] = { zone = zone, owner = owner, at = capturedAt } end
end

function Overlord.Sync:FlushMapCatchupNotice()
    local queue = priv.mapCatchupNotice
    if #queue == 0 then return end
    priv.mapCatchupNotice = {}
    table.sort(queue, function(a, b)
        if a.at ~= b.at then return a.at > b.at end
        return a.zone.id < b.zone.id
    end)
    local now, clock, shown, more = GetTime(), date or (os and os.date), {}, 0
    for _, entry in ipairs(queue) do
        local zone = entry.zone
        if not Overlord.ShouldShowZoneAlert or Overlord:ShouldShowZoneAlert(zone) then
            -- The marks of a live line: a late copy of the final then stays silent.
            local key = zone.id .. ":" .. entry.owner
            local last = priv.captureChatDedup[key]
            local dedupSec = zone.isCapital and priv.captureChatDedupCapitalSec or priv.captureChatDedupSec
            if RememberCaptureChatTimestamp(key .. ":" .. entry.at, now)
                and not (last and now - last < dedupSec) then
                priv.captureChatDedup[key] = now
                if #shown < 4 then
                    local label = zone.name or zone.id
                    local front = Overlord.Fronts and Overlord.Fronts.GetZone
                        and select(2, Overlord.Fronts:GetZone(zone.id))
                    local mapName = front and front.mapName
                    if type(mapName) == "string" and mapName ~= "" and mapName ~= label then
                        label = label .. " (" .. mapName .. ")"
                    end
                    shown[#shown + 1] = label .. (clock and (" " .. clock("%H:%M", entry.at)) or "")
                else
                    more = more + 1
                end
            end
        end
    end
    if #shown == 0 then return end
    Overlord:PrintNotification(string.format("|cFFFF4444[Overlord]|r " .. Overlord:EnemyFactionChatIcon()
        .. (L.SYNC_CATCHUP_ENEMY or "Catch-up: taken by %s: %s."),
        Overlord.Zones:GetEnemyFactionName(),
        table.concat(shown, ", ") .. (more > 0 and (" +" .. more) or "")))
end

-- A dated capture of a map page on a front we are not standing on.
-- deferRefresh (2.5.3): the whole-map batch refreshes each touched inactive front once at its end
-- (a refresh per zone was 1-3 ms in one frame on a catch-up map); entries of the batch are
-- captures, never read the available/locked status that refresh sets.
function Overlord.Sync:ApplyInactiveMapCapture(zone, zoneId, owner, ts, ct, forceConvergence, quiet, deferRefresh)
    local oldStatus, oldOwner, oldPrevious, atLogin
    if zone then
        oldStatus, oldOwner, oldPrevious = zone.status, zone.owner, zone.previousOwner
        atLogin = zone._loginSyncUnconfirmed == true
    end
    if not ApplyInactiveFrontZoneState(zoneId, "captured", 0, 0, owner, ts, nil, nil, ct,
        nil, nil, nil, forceConvergence, nil, nil, nil, deferRefresh) then return false end
    if zone and owner and zone.owner == owner and (oldOwner ~= owner or oldStatus == "in_progress") then
        ct = tonumber(ct) or 0
        self:NoteMapCatchupCapture(zone, owner, ct > 0 and ct or ts,
            EffectiveCapturerNameForAlert(zone, nil), atLogin,
            not quiet and not forceConvergence
                and ShouldAlertEnemyZoneCapture(oldStatus, oldOwner, oldPrevious, owner, zone))
    end
    return true
end

-- /ov network: whole maps (page batches of a global map) by side of their sender, and
-- the enemy captures a map taught us in place of their live final. Counters only.
function Overlord.Sync:NoteMapBatch(sender, event, batch)
    local theirs, mine = self:GetMapPeerFaction(sender), Overlord.PlayerFaction
    local side = (theirs and mine and theirs ~= mine) and "enemy" or "own"
    local stats = self._mapBatchStats
    if not stats then
        stats = { enemy = {}, own = {} }
        self._mapBatchStats = stats
    end
    stats[side][event] = (stats[side][event] or 0) + 1
    if batch then batch.mapSide = side end
end

-- 2.2.2: a whole map is 14 to 17 pages (two whispers each) taken atomically: one lost whisper
-- voids the answer (bench, 4 % loss: a client kept an old map for 5 to 20 minutes, asking whole
-- maps again and again). An answer still incomplete MAP_BATCH_CHECK_SEC after its first page
-- is repaired: the sender is asked for the missing pages alone ("R<id>.<list>" in the mode field
-- of a request; a client that does not know it answers a whole map, as before), and it sends
-- them again from the pages it kept for MAP_SERVED_SEC (the same snapshot: same id, same
-- bodies). At most MAP_REPAIRS rounds per snapshot, MAP_RETRY_CHAIN per snapshot (a complete map
-- resets it) and MAP_RETRY_BUDGET per MAP_RETRY_WINDOW. Nothing without a loss.
Overlord.Sync.MAP_BATCH_CHECK_SEC, Overlord.Sync.MAP_RETRY_CHAIN = 30, 2
Overlord.Sync.MAP_RETRY_WINDOW, Overlord.Sync.MAP_RETRY_BUDGET = 600, 4
Overlord.Sync.MAP_SERVED_SEC, Overlord.Sync.MAP_REPAIRS, Overlord.Sync.MAP_REPAIR_PAGES = 120, 2, 16
-- (A new whole-map request starts the per-snapshot count over: one requester gets MAP_REPAIR_BUDGET
-- repair rounds per MAP_REPAIR_WINDOW seconds in all, MAP_REPAIR_BUDGET_ROWS requesters kept.)
Overlord.Sync.MAP_REPAIR_BUDGET, Overlord.Sync.MAP_REPAIR_WINDOW, Overlord.Sync.MAP_REPAIR_BUDGET_ROWS = 4, 600, 32
-- (2.3.0: offers of one repair page our own relay queue refuses: nothing left the client.)
Overlord.Sync.MAP_REPAIR_OFFERS = 4
function Overlord.Sync:ServedKey(name)
    local canon = type(name) == "string" and self.CanonicalForeverName and self:CanonicalForeverName(name) or nil
    return canon and canon:lower() or tostring(name or ""):lower()
end

-- Requester: the peers we asked a map ourselves (a targeted request). Only their answers are
-- repaired: a group, relay broadcast or Battle.net answer is kept by nobody, and a 2.2.1 sender
-- would answer each repair with a whole map.
function Overlord.Sync:NoteMapAsked(target)
    if type(target) ~= "string" or target == "" then return end
    local asked, now = priv.mapAskedAt, GetTime()
    if not asked then asked = {}; priv.mapAskedAt = asked end
    local count, oldestKey, oldestAt = 0, nil, nil
    for key, at in pairs(asked) do
        if now - at > 90 then asked[key] = nil
        else
            count = count + 1
            if not oldestAt or at < oldestAt then oldestKey, oldestAt = key, at end
        end
    end
    local key = self:ServedKey(target)
    if count >= 16 and oldestKey and not asked[key] then asked[oldestKey] = nil end
    asked[key] = now
end

function Overlord.Sync:WasMapAsked(sender)
    local at = priv.mapAskedAt and priv.mapAskedAt[self:ServedKey(sender)]
    return at ~= nil and GetTime() - at <= 90
end

-- Responder: the pages of the map just built for a requester, kept for its repairs.
function Overlord.Sync:NoteServedMap(target, pages)
    if type(target) ~= "string" or type(pages) ~= "table" or #pages < 2 then return end
    local id = tostring(pages[1]):match("^@([%w_-]+):")
    if not id then return end
    local served, now, count, oldestKey, oldestAt = priv.zaServed, GetTime(), 0, nil, nil
    if not served then served = {}; priv.zaServed = served end
    for key, row in pairs(served) do
        if now - row.at > self.MAP_SERVED_SEC then
            served[key] = nil
        else
            count = count + 1
            if not oldestAt or row.at < oldestAt then oldestKey, oldestAt = key, row.at end
        end
    end
    local key = self:ServedKey(target)
    if count >= 8 and oldestKey and not served[key] then served[oldestKey] = nil end
    served[key] = { id = id, pages = pages, at = now, repairs = 0 }
end

-- Responder: "R<id>.<i,j,k>" from a requester we served that very snapshot: those pages again,
-- paced, nothing else.
function Overlord.Sync:RespondMapRepair(target, mode)
    if Overlord.InstanceSuspended or IsInInstance() or Overlord.WaitingForSync or type(target) ~= "string" then
        return false
    end
    local id, list = tostring(mode):match("^R([%w_-]+)%.([%d,]+)$")
    if not id or #id > 40 or #list > 80 then return false end
    local row = priv.zaServed and priv.zaServed[self:ServedKey(target)]
    local now = GetTime()
    if not row or row.id ~= id or now - row.at > self.MAP_SERVED_SEC or row.repairs >= self.MAP_REPAIRS then
        return false
    end
    local rows, seen = {}, {}
    for number in list:gmatch("%d+") do
        local index = tonumber(number)
        if row.pages[index] and not seen[index] and #rows < self.MAP_REPAIR_PAGES then
            seen[index] = true
            rows[#rows + 1] = index
        end
    end
    if #rows == 0 then return false end
    -- (Our answer queue still busy: no repair beside it; the requester asks again later.)
    if (tonumber(priv.syncResponseDeadline) or 0) > 0 then return false end
    -- The requester's budget over the window (a fresh map request resets row.repairs, not this).
    local budgets = priv.zaRepairBudget
    if not budgets then budgets = {}; priv.zaRepairBudget = budgets end
    local who, count, oldestKey, oldestAt = self:ServedKey(target), 0, nil, nil
    for key, b in pairs(budgets) do
        if now - b.at >= self.MAP_REPAIR_WINDOW then
            budgets[key] = nil
        else
            count = count + 1
            if not oldestAt or b.at < oldestAt then oldestKey, oldestAt = key, b.at end
        end
    end
    local budget = budgets[who]
    if budget and budget.count >= self.MAP_REPAIR_BUDGET then return false end
    if not budget then
        if count >= self.MAP_REPAIR_BUDGET_ROWS and oldestKey then budgets[oldestKey] = nil end
        budget = { at = now, count = 0 }
        budgets[who] = budget
    end
    budget.count = budget.count + 1
    row.repairs = row.repairs + 1
    self._mapRepaired = (self._mapRepaired or 0) + 1
    for k, index in ipairs(rows) do
        local offers = 0
        local function offer()
            local sync = Overlord.Sync
            if not sync or Overlord.InstanceSuspended or IsInInstance() then return end
            offers = offers + 1
            local ok, sent = pcall(sync.SendWhisper, sync, "ZA", row.pages[index], target)
            -- 2.3.0: refused by our own relay queue (two own map pages at most beside a full
            -- catch-up lane): nothing left; offered again like the answer ticker's rows.
            if ok and sent == false and offers < (tonumber(sync.MAP_REPAIR_OFFERS) or 1) then
                C_Timer.After(1, offer)
            end
        end
        C_Timer.After(0.3 + (k - 1) * 0.4, offer)
    end
    return true
end

-- Requester: the first page of a whole map arrived (batchKey, id: the snapshot).
function Overlord.Sync:WatchMapBatch(sender, batchKey, batch, id, rearmed)
    C_Timer.After(rearmed and 12 or self.MAP_BATCH_CHECK_SEC, function()
        local sync = Overlord.Sync
        if not sync or priv.pendingZaSnapshotPages[batchKey] ~= batch
            or batch.receivedCount >= batch.pageCount then return end
        local now = GetTime()
        -- A batch gone quiet past the 45 s drop: dropped now, never repaired into a new batch.
        if now - (batch.lastAt or 0) > 35 then
            priv.pendingZaSnapshotPages[batchKey] = nil
            return
        end
        -- Pages still arriving (a slow lane, the answer still in the sender's queue): wait.
        if now - (batch.lastAt or 0) < 8 then
            return sync:WatchMapBatch(sender, batchKey, batch, id, true)
        end
        -- A complete map of that side came meanwhile (another answer): nothing to repair.
        local fullAt = batch.mapSide == "enemy" and sync._lastEnemyFullZaAt or sync._lastOwnFullZaAt
        if fullAt and fullAt > (batch.createdAt or 0) then return end
        if sync:RepairLostMapBatch(sender, batch, id) then
            -- 2.3.0: kept from the repair on. Its pages come 30 to 45 s after the last original
            -- one: dropped at 45 s, they started a batch that never completes. A repair that
            -- brought nothing back (the sender's answer queue busy, its pages lost) is asked once
            -- more at the next look, within MAP_RETRY_CHAIN and both sides' budgets.
            batch.lastAt = now
            sync:WatchMapBatch(sender, batchKey, batch, id)
        end
    end)
end

function Overlord.Sync:RepairLostMapBatch(sender, batch, id)
    if Overlord.InstanceSuspended or IsInInstance() or type(sender) ~= "string" or type(id) ~= "string" then
        return false
    end
    local missing = {}
    for index = 1, batch.pageCount do
        if batch.pages[index] == nil then missing[#missing + 1] = index end
    end
    -- (More than a third missing: a congested lane, not a random loss; left to the next round.)
    if #missing == 0 or #missing > math.min(self.MAP_REPAIR_PAGES, math.max(1, math.ceil(batch.pageCount / 3))) then
        return false
    end
    -- (Only a sender on 2.2.2 or later knows the repair mode: an earlier one would answer a whole map.)
    local dir = Overlord.ChannelDirectory
    if not (dir and dir.PeerSettles and dir:PeerSettles(sender)) then return false end
    local now = GetTime()
    -- (2.12.1: per snapshot. Counted over all of them, two unlucky answers ended the repairs of a client
    -- without a map until the whole one it could not get: an old map for twenty minutes and more.)
    if self._mapRetryId ~= id then self._mapRetryId, self._mapRetryChain = id, 0 end
    if (self._mapRetryChain or 0) >= self.MAP_RETRY_CHAIN then return false end
    local window = self._mapRetryWindow
    if not window or now - window.at >= self.MAP_RETRY_WINDOW then
        window = { at = now, count = 0 }
        self._mapRetryWindow = window
    end
    if window.count >= self.MAP_RETRY_BUDGET then return false end
    window.count = window.count + 1
    self._mapRetryChain = (self._mapRetryChain or 0) + 1
    self._mapRetried = (self._mapRetried or 0) + 1
    -- (A territorial request, keep marks included, whose mode is the repair: a client that does
    -- not know it answers it as one periodic round.)
    local payload = SRPayload("T", true):gsub(":T$", ":R" .. id .. "." .. table.concat(missing, ","))
    C_Timer.After(1 + math.random() * 3, function()
        local sync = Overlord.Sync
        if sync and not Overlord.InstanceSuspended and not IsInInstance() then
            pcall(sync.SendWhisper, sync, "SR", payload, sender)
        end
    end)
    return true
end

function Overlord.Sync:NoteEnemyCaptureByMap(capturedAt, atLogin, zoneId)
    local stats = self._enemyByMapStats
    if not stats then
        stats = { session = 0, login = 0, last = 0, worst = 0 }
        self._enemyByMapStats = stats
    end
    -- Login apart: captures made while we were away are expected there.
    if atLogin then
        stats.login = stats.login + 1
        return
    end
    local now = Overlord.ServerNow and Overlord.ServerNow() or time()
    capturedAt = tonumber(capturedAt) or 0
    local late = capturedAt > 0 and math.max(0, now - capturedAt) or 0
    stats.session = stats.session + 1
    stats.last = late
    if late > stats.worst then stats.worst = late end
    -- 2.0.2: why it came late. A friend of the other faction heard both before and after
    -- the capture: its final should have crossed live. None: no bridge at that moment.
    -- A capture older than what this session could hear: not known.
    local net = Overlord.Relay
    local why = "before this session"
    if net and net.EnemyBridgeHeardAround and net.bnetWatchFrom
        and late <= GetTime() - net.bnetWatchFrom then
        why = net:EnemyBridgeHeardAround(late) == true and "friend heard" or "no friend heard"
    end
    stats.why = stats.why or {}
    stats.why[why] = (stats.why[why] or 0) + 1
    local recent = stats.recent or {}
    stats.recent = recent
    table.insert(recent, 1, { id = tostring(zoneId or "?"), late = late, why = why })
    recent[5] = nil
end

-- 2.0.1 map news. A capture learnt from the map of a Battle.net friend of the other
-- faction (the answer to a request of ours: the only way that faction's captures come
-- back when their final did not cross live) was told to nobody. Every channel mate then
-- had to ask a whole map (14 to 17 pages) to the one client that held it, which serves
-- one requester at a time: a faction lagged 10 to 30 minutes behind its own bridge, and
-- its capturers took points on a map that lacked the enemy's captures (2026-10-12).
-- The learner now says it once: the changed entries only, as a partial map of one to
-- three small pages on the faction channel, through the relay. Receivers of any version
-- merge it entry by entry by date, like any map. Nothing is said for what a broadcast or
-- a channel mate's map taught us (they already have it), nor for an entry heard from
-- someone else meanwhile; at most MAP_NEWS_ZONES captures, the newest first, no older
-- than MAP_NEWS_AGE, one announcement per MAP_NEWS_GAP seconds. No reply is asked.
Overlord.Sync.MAP_NEWS_ZONES, Overlord.Sync.MAP_NEWS_GAP, Overlord.Sync.MAP_NEWS_AGE = 12, 15, 7200
function Overlord.Sync:MapNewsSource(sender)
    local net = Overlord.Relay
    if not net or not net.IsTargetedDispatch or not net:IsTargetedDispatch() then return nil end
    -- First-hand only: the reply of a friend we asked comes straight over Battle.net.
    -- The origin name of a relayed packet is written by the hop that passed it on.
    if self.IsUnauthenticatedRelayOrigin and self:IsUnauthenticatedRelayOrigin(sender) then return nil end
    local theirs, mine = self:GetMapPeerFaction(sender), Overlord.PlayerFaction
    if (theirs == "Alliance" or theirs == "Horde") and (mine == "Alliance" or mine == "Horde")
        and theirs ~= mine then return true end
    return nil
end
function Overlord.Sync:MapNewsZone(zoneId)
    return zoneId and ((Overlord.Zones and Overlord.Zones.GetZone and Overlord.Zones:GetZone(zoneId))
        or (Overlord.Fronts and Overlord.Fronts.GetZone and select(1, Overlord.Fronts:GetZone(zoneId)))) or nil
end
-- One map entry as the dry run reads it (same clock rules): zone, owner, capture date.
function Overlord.Sync:MapNewsEntry(entry)
    local zoneId, code, ts, ct = strsplit(":", tostring(entry))
    ct = NormalizeRemoteTimestamp(ct) or 0
    if ct <= 0 then ct = NormalizeRemoteTimestamp(ts) or 0 end
    return zoneId, (code == "A" and "Alliance" or (code == "H" and "Horde" or nil)), ct
end
-- Owner and capture date a map would give for this point: under an assault, those beneath it (2.12.1:
-- a capture learnt on a point under assault was never told; the assault given up, only we had it).
function Overlord.Sync:MapNewsHeld(zone)
    local view = zone.status == "in_progress" and Overlord.Zones and Overlord.Zones.GetStableZoneView
        and Overlord.Zones:GetStableZoneView(zone) or zone
    if type(view) ~= "table" or view.status == "in_progress" then return nil, 0 end
    return view.owner, math.floor(tonumber(view.capturedTime) or 0)
end
function Overlord.Sync:MapNewsMark(zone)
    local owner, ct = self:MapNewsHeld(zone)
    return tostring(owner or "N") .. "@" .. tostring(ct)
end
function Overlord.Sync:MapNewsView(entries)
    local view = {}
    for i = 1, #entries do
        local zoneId = tostring(entries[i]):match("^([^:]+):")
        local zone = self:MapNewsZone(zoneId)
        if zone then view[zoneId] = self:MapNewsMark(zone) end
    end
    return view
end
-- (An error here must not cut a map that has passed its checks.)
function Overlord.Sync:SafeMapNewsView(entries)
    local ok, view = pcall(self.MapNewsView, self, entries)
    return ok and view or nil
end
-- One capture to announce (also used for a capture end whose channel copy expired in
-- our relay queue: enemyOnly, since our own faction heard its captures first-hand).
function Overlord.Sync:NoteMapNews(zoneId, ct, enemyOnly)
    local zone = self:MapNewsZone(zoneId)
    local heldBy, heldAt = nil, 0
    if zone then heldBy, heldAt = self:MapNewsHeld(zone) end
    ct = math.floor(tonumber(ct) or heldAt)
    local now = Overlord.ServerNow and Overlord.ServerNow() or time()
    if not zone or ct <= 0 or now - ct > self.MAP_NEWS_AGE then return false end
    if enemyOnly and (heldBy == nil or heldBy == Overlord.PlayerFaction) then return false end
    -- Said once: not again for the same capture (a second copy of its final expiring in
    -- our queue, the same map answered twice, someone else's announcement of it).
    if priv.mapNewsTold and priv.mapNewsTold[zoneId] == ct then return false end
    priv.mapNews = priv.mapNews or {}
    priv.mapNews[zoneId] = ct
    if priv.mapNewsTimer then return true end
    priv.mapNewsTimer = true
    -- Said almost at once (two bridges that learn the same thing in the same second
    -- are spread over three seconds; the first to speak silences the other): it must
    -- reach the channel before our next presence shows a map that differs, or every
    -- channel mate asks us for a whole map in the same second. A final that expired in
    -- a queue expires in every bridge's queue in the same second and is two minutes old
    -- already: spread over twelve seconds.
    local wait = enemyOnly and (3 + math.random() * 9) or (0.5 + math.random() * 2.5)
    wait = math.max(wait, self.MAP_NEWS_GAP - (GetTime() - (priv.mapNewsSentAt or -1000)))
    C_Timer.After(wait, function()
        priv.mapNewsTimer = nil
        if Overlord.Sync and Overlord.Sync.FlushMapNews then pcall(Overlord.Sync.FlushMapNews, Overlord.Sync) end
    end)
    return true
end
function Overlord.Sync:QueueMapNews(entries, before, sender)
    -- One announcement per friend per two minutes: a friend whose maps keep changing
    -- (or who sends maps nobody asked for) cannot make us speak every fifteen seconds.
    -- What it teaches meanwhile is applied here, and told together once the two minutes are over
    -- (2.12.1: it was told to nobody; what changed again by then goes under its new date).
    local key, now = tostring(sender or ""):lower(), GetTime()
    priv.mapNewsFriendAt = priv.mapNewsFriendAt or {}
    local limited = priv.mapNewsFriendAt[key] ~= nil and now - priv.mapNewsFriendAt[key] < 120
    for i = 1, #entries do
        local zoneId, owner, ct = self:MapNewsEntry(entries[i])
        local zone = self:MapNewsZone(zoneId)
        if zone and before[zoneId] and before[zoneId] ~= self:MapNewsMark(zone) then
            -- A change of owner that our own live traffic contradicts (we followed the
            -- other faction on that point in the last minutes) is applied here, since
            -- the friend's reply is the only door to its side, but it is not ours to
            -- spread: the channel learns it from a second source, as before.
            local heldBy, heldAt = self:MapNewsHeld(zone)
            local ours = owner ~= nil and ct > 0 and heldBy == owner and heldAt == ct
                and not (zone.isCapital and not self:IsCapitalOf(zoneId, owner) and before[zoneId]:match("^([^@]*)@") ~= owner
                    and self:HasRecentLiveZoneTraffic(zoneId) and priv.liveZoneOwner[zoneId] ~= owner)
            if ours and limited then self:DeferMapNews(key, zoneId, ct) end
            local said = ours and not limited and self:NoteMapNews(zoneId, ct)
            if said then priv.mapNewsFriendAt[key] = now end
            -- Learnt but not announced (too old, contradicted, not a capture).
            if not said then priv.mapNewsPartial = true end
        end
    end
    -- (The mark only qualifies an announcement to come.)
    if not priv.mapNews then priv.mapNewsPartial = nil end
end
function Overlord.Sync:DeferMapNews(key, zoneId, ct)
    priv.mapNewsDeferred = priv.mapNewsDeferred or {}
    local list = priv.mapNewsDeferred[key]
    if list then list[zoneId] = ct return end
    priv.mapNewsDeferred[key] = { [zoneId] = ct }
    C_Timer.After(math.max(1, 121 - (GetTime() - (priv.mapNewsFriendAt[key] or 0))), function()
        local due = priv.mapNewsDeferred[key]
        priv.mapNewsDeferred[key] = nil
        if Overlord.InstanceSuspended or not due then return end
        for id, date in pairs(due) do
            if Overlord.Sync:NoteMapNews(id, date) then priv.mapNewsFriendAt[key] = GetTime() end
        end
    end)
end
-- Our presence after an announcement: the friend that gave us the map sees whether we
-- hold captures it lacks. Only when everything learnt was said (otherwise the presence
-- would only bring the channel's whole-map requests forward), once a minute at most.
function Overlord.Sync:MapNewsPresence(partial)
    local net = Overlord.Relay
    if partial or not net or not net.ScheduleReturnPresence
        or GetTime() - (priv.mapNewsPresenceAt or -1000) < 60 then return false end
    priv.mapNewsPresenceAt = GetTime()
    net:ScheduleReturnPresence()
    return true
end
-- A page of someone else's announcement, heard first-hand on our channel, names a
-- capture we are about to say: wait for its whole batch (a three-page announcement
-- takes eight seconds and more to arrive) before saying it ourselves. Once per pending
-- announcement, so a page whose batch never completes, or is refused, delays ours and
-- cannot silence it.
function Overlord.Sync:PostponeMapNews(pageBody)
    local pending = priv.mapNews
    if not pending or priv.mapNewsPostponed then return end
    local net = Overlord.Relay
    if not net or not net.IsDirectChannelDispatch
        or not (net:IsDirectChannelDispatch() or (net.IsDirectGroupDispatch and net:IsDirectGroupDispatch()))
        or (net.IsTargetedDispatch and net:IsTargetedDispatch()) then return end
    for entry in tostring(pageBody or ""):gmatch("[^,]+") do
        local zoneId, owner, ct = self:MapNewsEntry(entry)
        if owner and pending[zoneId] == ct then
            priv.mapNewsPostponed, priv.mapNewsNotBefore = true, GetTime() + 12
            return
        end
    end
end
-- What a partial map heard first-hand on our channel states, our channel has heard:
-- nothing left to say for it, now or when its final expires in our queue later. Called
-- once the batch has passed its checks, for the entries it really carried (skipped:
-- refused by a guard or older than ours), same owner and same date as our own map.
function Overlord.Sync:DropHeardMapNews(entries, skipped)
    local pending = priv.mapNews
    priv.mapNewsTold = priv.mapNewsTold or {}
    for i = 1, #entries do
        if not (skipped and skipped[i]) then
            local zoneId, owner, ct = self:MapNewsEntry(entries[i])
            local zone = owner and ct > 0 and self:MapNewsZone(zoneId) or nil
            local heldBy, heldAt = nil, 0
            if zone then heldBy, heldAt = self:MapNewsHeld(zone) end
            if zone and heldBy == owner and heldAt == ct then
                priv.mapNewsTold[zoneId] = ct
                if pending and pending[zoneId] == ct then
                    pending[zoneId] = nil
                    priv.mapNewsHeard = (priv.mapNewsHeard or 0) + 1
                end
            end
        end
    end
    if pending and next(pending) == nil then
        priv.mapNews, priv.mapNewsRetries = nil, nil
        priv.mapNewsPostponed, priv.mapNewsNotBefore = nil, nil
        self:MapNewsPresence(priv.mapNewsPartial)
        priv.mapNewsPartial = nil
    end
end
function Overlord.Sync:FlushMapNews()
    local pending = priv.mapNews
    local net = Overlord.Relay
    if not pending or not net or not net.Broadcast or Overlord.InstanceSuspended or IsInInstance() then
        -- (Nothing leaves in an instance: an announcement still pending is given up.)
        if pending then priv.mapNewsLost = (priv.mapNewsLost or 0) + 1 end
        priv.mapNews, priv.mapNewsRetries, priv.mapNewsPartial = nil, nil, nil
        priv.mapNewsPostponed, priv.mapNewsNotBefore = nil, nil
        return 0
    end
    -- Back from an instance or just logged in: the reply that taught us is also the one
    -- that ends the wait for a first map, a few seconds later. Say it then (one minute at
    -- most). Someone else is saying it: after its batch (see PostponeMapNews).
    local gated = Overlord.WaitingForSync or (Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending())
    local wait = gated and 5 or ((priv.mapNewsNotBefore or 0) - GetTime())
    if wait > 0 then
        if gated then priv.mapNewsRetries = (priv.mapNewsRetries or 0) + 1 end
        if (priv.mapNewsRetries or 0) > 12 then
            priv.mapNewsLost = (priv.mapNewsLost or 0) + 1
            priv.mapNews, priv.mapNewsRetries, priv.mapNewsPartial = nil, nil, nil
            priv.mapNewsPostponed, priv.mapNewsNotBefore = nil, nil
        elseif not priv.mapNewsTimer then
            priv.mapNewsTimer = true
            C_Timer.After(math.max(0.5, wait), function()
                priv.mapNewsTimer = nil
                if Overlord.Sync and Overlord.Sync.FlushMapNews then pcall(Overlord.Sync.FlushMapNews, Overlord.Sync) end
            end)
        end
        return 0
    end
    local partial = priv.mapNewsPartial
    priv.mapNews, priv.mapNewsRetries, priv.mapNewsPartial = nil, nil, nil
    priv.mapNewsPostponed, priv.mapNewsNotBefore = nil, nil
    local zones = {}
    for zoneId, ct in pairs(pending) do
        local zone = self:MapNewsZone(zoneId)
        local heldBy, heldAt = nil, 0
        if zone then heldBy, heldAt = self:MapNewsHeld(zone) end
        if zone and not zone._loginSyncUnconfirmed and (heldBy == "Alliance" or heldBy == "Horde") and heldAt == ct then
            zones[#zones + 1] = zone
        end
    end
    table.sort(zones, function(a, b)
        local x, y = pending[a.id], pending[b.id]
        if x ~= y then return x > y end
        return tostring(a.id) < tostring(b.id)
    end)
    -- 2.12.1: what does not fit goes with the next round (they were dropped for good: a bridge
    -- opening after an hour apart told its four newest captures, and the faction kept a third map).
    local later
    local function postpone()
        later = later or {}
        later[zones[#zones].id] = pending[zones[#zones].id]
        zones[#zones], partial = nil, true
    end
    while #zones > self.MAP_NEWS_ZONES do postpone() end
    local pages, count
    local directory = Overlord.ChannelDirectory
    if directory and directory.IsActive and directory:IsActive() then
        -- 2.2.0: along the channel's member list a news is taken as one capture (SyncDirectory
        -- VouchesMapNews): one page of one entry per capture, the newest few.
        while #zones > 4 do postpone() end
        pages, count = {}, 0
        for i = 1, #zones do
            local one, n = self:BuildZoneAllSnapshotPages({ zones[i] }, "P")
            if one and n == 1 then count = count + 1; pages[count] = one[1] end
        end
    else
        while #zones > 0 do
            pages, count = self:BuildZoneAllSnapshotPages(zones, "P")
            if (count or 0) <= 3 then break end
            postpone()
        end
    end
    if later and #zones > 0 then
        priv.mapNews = later
        priv.mapNewsTimer = true
        C_Timer.After(self.MAP_NEWS_GAP, function()
            priv.mapNewsTimer = nil
            if Overlord.Sync and Overlord.Sync.FlushMapNews then pcall(Overlord.Sync.FlushMapNews, Overlord.Sync) end
        end)
    end
    if #zones == 0 or not count or count == 0 then return 0 end
    -- (Before the pages are queued: a final that expires in the relay queue while they
    -- are admitted must find the capture already said and the spacing already running.)
    priv.mapNewsTold = priv.mapNewsTold or {}
    for i = 1, #zones do
        priv.mapNewsTold[zones[i].id] = pending[zones[i].id]
    end
    priv.mapNewsSentAt = GetTime()
    local refused
    for i = 1, count do
        if net:Broadcast("ZA", pages[i]) ~= 1 then
            refused = refused or {}
            refused[#refused + 1] = pages[i]
        end
    end
    if refused then
        -- The relay queue refused a page (a full lane on a busy bridge): no early
        -- presence, and the refused pages, same batch, go once more inside the 45 s
        -- that receivers keep an incomplete batch. Nothing else is said again.
        partial = true
        priv.mapNewsRefused = (priv.mapNewsRefused or 0) + #refused
        C_Timer.After(6 + math.random() * 4, function()
            local relay = Overlord.Relay
            if not relay or not relay.Broadcast or Overlord.InstanceSuspended or IsInInstance() then return end
            for i = 1, #refused do relay:Broadcast("ZA", refused[i]) end
        end)
    end
    priv.mapNewsSent = (priv.mapNewsSent or 0) + 1
    priv.mapNewsZones = (priv.mapNewsZones or 0) + #zones
    self:MapNewsPresence(partial)
    return #zones
end

function Overlord.Sync:GetCrossFactionDiagnostics()
    local now, waiting = GetTime(), { enemy = 0, own = 0 }
    for _, batch in pairs(priv.pendingZaSnapshotPages or {}) do
        if batch.mapSide and now - (batch.lastAt or batch.createdAt or 0) <= 45 then
            waiting[batch.mapSide] = waiting[batch.mapSide] + 1
        end
    end
    local stats = self._mapBatchStats or { enemy = {}, own = {} }
    local function side(label, key)
        local s = stats[key]
        local started, complete = s.started or 0, s.complete or 0
        -- A batch whose pages stopped coming is dropped after 45 s: never applied.
        return ("Whole maps from %s: started %d, complete %d, expired %d, accepted %d, refused %d, identical %d.")
            :format(label, started, complete, math.max(0, started - complete - waiting[key]),
                s.accepted or 0, s.refused or 0, s.same or 0)
    end
    local lines = { side("the other faction", "enemy"), side("our faction", "own") }
    local byMap = self._enemyByMapStats
    if not byMap or byMap.session + byMap.login == 0 then
        lines[3] = "Enemy captures learnt by map instead of live: none."
    else
        lines[3] = ("Enemy captures learnt by map instead of live: %d in session (last %d min late, worst %d min), %d at login.")
            :format(byMap.session, math.floor(byMap.last / 60 + 0.5), math.floor(byMap.worst / 60 + 0.5),
                byMap.login)
        if byMap.session > 0 then
            local named, why = {}, byMap.why or {}
            for _, row in ipairs(byMap.recent or {}) do
                named[#named + 1] = ("%s %d min (%s)"):format(row.id, math.floor(row.late / 60 + 0.5), row.why)
            end
            lines[3] = lines[3] .. (" A friend of the other faction was heard shortly before and after %d of them"
                .. " (their end should have come live), none was for %d, %d date from before this session."
                .. " Last: %s.")
                :format(why["friend heard"] or 0, why["no friend heard"] or 0, why["before this session"] or 0,
                    table.concat(named, ", "))
        end
    end
    if (priv.mapNewsSent or 0) + (priv.mapNewsHeard or 0) > 0 then
        lines[4] = ("Map news told to our faction: %d announcements (%d captures); %d captures left to someone who said them first; %d announcements given up (instance or long wait), %d pages sent twice (queue full).")
            :format(priv.mapNewsSent or 0, priv.mapNewsZones or 0, priv.mapNewsHeard or 0,
                priv.mapNewsLost or 0, priv.mapNewsRefused or 0)
    end
    return lines
end

-- Interpolation observateur a 100% sans ZS captured/C : NE TRANCHE PAS la verite gameplay.
-- Demande un SR poll agressif pour obtenir la confirmation reseau.
-- L'UI continue d'afficher le timer cappe a holdTimeRequired (GetObserverHoldTimeElapsed).
-- La capture reelle n'arrive que via un vrai C, ZS captured, ou reponse SR.
function Overlord.Sync:RequestObserverCaptureConfirmationIfComplete(zone)
    if not zone or zone.status ~= "in_progress" or zone.isHolding then return end
    if not Overlord.Zones or not Overlord.Zones.GetObserverHoldTimeElapsed then return end
    local elapsed = Overlord.Zones:GetObserverHoldTimeElapsed(zone)
    local req = zone.holdTimeRequired or 120
    local stored = tonumber(zone.holdTimeElapsed) or 0
    if math.max(elapsed, stored) < req then return end
    -- Timer a 100% : demander la verite au reseau (SR) au lieu de trancher localement.
    RequestObserverCaptureConfirmation(zone)
end

-- Affiche l'alerte chat ENEMY_CAPTURING si le cooldown par zone est ecoule.
-- capturerName : nom du capteur (avec royaume) si disponible
-- waveTs : timestamp de la vague (ZS) - dedup multi-relais (canal + whispers + holdTime variant)
local function TryPrintEnemyCapturingAlert(zone, capturerName, waveTs)
    if not zone or not zone.id then return end
    local efAlert = Overlord.Zones:GetEnemyFaction()
    -- Plus de vague ennemie sur cette zone : reinitialiser (sinon blocage apres inflation seule, etc.)
    if zone.status ~= "in_progress" or zone.owner ~= efAlert then
        priv.enemyAlertEmitted[zone.id] = nil
        priv.enemyAlertSkipUntil[zone.id] = nil
    end
    -- 2.3.2: a place outside the alert scope stays silent and marks nothing:
    -- the attack still alerts once the player reaches it.
    if Overlord.ShouldShowZoneAlert and not Overlord:ShouldShowZoneAlert(zone) then return end
    -- 2.4.0: an attacker held back by defenders he cannot see tries again every two minutes.
    if Overlord.ZoneDefense and Overlord.ZoneDefense:AlertMuted(zone, capturerName) then return end
    waveTs = tonumber(waveTs) or zone.updatedAt or 0
    local waveKey = zone.id .. ":" .. tostring(waveTs)
    if waveTs > 0 and priv.enemyAlertWaveKey[waveKey] then
        return
    end
    local nowAlert = GetTime()
    local skipUntil = priv.enemyAlertSkipUntil[zone.id]
    if skipUntil and nowAlert < skipUntil then
        return
    end
    if priv.enemyAlertEmitted[zone.id] then
        return
    end
    local lastAlert = priv.enemyAlertLast[zone.id]
    -- nil signifie qu'aucune alerte n'a encore ete emise dans cette session.
    -- Ne jamais transformer ce nil en t=0 : cela muselait tous les tags ennemis
    -- recus pendant les 90 premieres secondes apres login ou /reload.
    if lastAlert and nowAlert - lastAlert < priv.enemyAlertCooldown then return end
    priv.enemyAlertLast[zone.id] = nowAlert
    priv.enemyAlertEmitted[zone.id] = true
    if waveTs > 0 then
        priv.enemyAlertWaveKey[waveKey] = nowAlert
    end
    -- The capturer's name when there is one (2.7.0: the name itself, priv.NameForChat).
    local whereLabel = Overlord.Zones:GetZoneCaptureAlertLocationLabel(zone)
    capturerName = priv.NameForChat(capturerName)
    if capturerName and capturerName ~= "" then
        local mark = priv.AlertMarkFor(zone, capturerName)
        Overlord:PrintNotification(string.format("|cFFFF4444[Overlord]|r " .. Overlord:EnemyFactionChatIcon() .. L.ENEMY_CAPTURING_BY,
            whereLabel, Overlord.Zones:GetEnemyFactionName(),
            AppendShardTagToPlayerName(capturerName, mark, true))
            .. priv.JoinTail("z", zone.id, capturerName, true, mark))
    else
        Overlord:PrintNotification(string.format("|cFFFF4444[Overlord]|r " .. Overlord:EnemyFactionChatIcon() .. L.ENEMY_CAPTURING,
            whereLabel, Overlord.Zones:GetEnemyFactionName()))
    end
end

-- Remet a zero le cooldown d'alerte ennemie pour une zone.
-- Doit etre appele des que notre faction recapture la zone (localement ou via sync),
-- sinon un retag ennemi immediat dans la fenetre de cooldown serait silencieux (ni chat, ni orange).
function Overlord.Sync:ResetEnemyCaptureAlert(zoneId)
    if not zoneId then return end
    priv.enemyAlertLast[zoneId] = nil
    priv.enemyAlertSkipUntil[zoneId] = nil
    priv.enemyAlertEmitted[zoneId] = nil
    local prefix = zoneId .. ":"
    for k in pairs(priv.enemyAlertWaveKey) do
        if k:sub(1, #prefix) == prefix then
            priv.enemyAlertWaveKey[k] = nil
        end
    end
end

-- Fin locale d'un bail distant : autorise une nouvelle vague a emettre son alerte,
-- sans effacer le cooldown global anti-spam de la zone.
function Overlord.Sync:OnRemoteCaptureLeaseEnded(zoneId)
    if not zoneId then return end
    priv.enemyAlertEmitted[zoneId] = nil
    priv.enemyAlertSkipUntil[zoneId] = nil
end

-- Migration/nettoyage des anciens finals visuels deja presents en SavedVariables.
-- Aucun nouveau chemin reseau ne cree cet etat depuis le retour mono-source.
local function ClearVisualFinalPending(zone, originName, waveId, terminalTs, certifiedOverride)
    if not zone or not zone._captureFinalUnattested then return false end
    local originKey = Overlord.Sync:GetCaptureContributorDedupKey(originName)
    local sameWave = zone._captureFinalUnattestedOriginKey == originKey
        and zone._captureFinalUnattestedWaveId == waveId
    local pendingAt = tonumber(zone._captureFinalUnattestedAt) or 0
    local supersedes = tonumber(terminalTs) and tonumber(terminalTs) >= pendingAt
    if not sameWave and not supersedes and not certifiedOverride then return false end
    zone._captureFinalUnattested = nil
    zone._captureFinalUnattestedOriginKey = nil
    zone._captureFinalUnattestedWaveId = nil
    zone._captureFinalUnattestedAt = nil
    zone._captureFinalConfirmedBase = nil
    if Overlord.MarkDirty then Overlord:MarkDirty() end
    return true
end

-- Une preuve finale ne devient non rejouable qu'apres convergence effective de
-- l'etat canonique. Ce helper est donc appele uniquement apres mutation acceptee
-- ou constat idempotent d'un etat deja au moins aussi recent.
function Overlord.Sync:FinalizeAcceptedCaptureFinal(zone, zoneId, originName, waveId,
    terminalTs, deliveryDedup, deliveryKey)
    if not zone then return false end
    -- Un final ponctuel peut corriger le socle pendant le login, mais il ne doit
    -- pas faire sortir cette seule zone de la quarantaine visuelle. Le lot ZA
    -- global la levera atomiquement apres sa fenetre de stabilisation.
    local preserveLoginQuarantine = zone._loginSyncUnconfirmed == true
        and Overlord.IsLoginCaptureSyncGateActive
        and Overlord:IsLoginCaptureSyncGateActive()
    local hadVisualPending = zone._captureFinalUnattested == true
    local upgradedVisualFinal = ClearVisualFinalPending(
        zone, originName, waveId, terminalTs, true)
    -- Ce helper n'est appele qu'apres acceptation canonique : une horloge gonflee
    -- par l'ancien overlay visuel ne peut donc pas bloquer le vrai certificat.
    if hadVisualPending and not upgradedVisualFinal then return false end
    local terminalReachesCurrent = (tonumber(terminalTs) or 0)
        >= (tonumber(zone.capturedTime) or 0)
    if terminalReachesCurrent then
        zone.previousOwner = nil
        if Overlord.Zones and Overlord.Zones.ClearCaptureFinalUnattestedState then
            Overlord.Zones:ClearCaptureFinalUnattestedState(zone)
        end
        if preserveLoginQuarantine then
            zone._loginSyncUnconfirmed = true
        end
    end
    if Overlord.CaptureLease and Overlord.CaptureLease.TombstoneFinalWave then
        Overlord.CaptureLease:TombstoneFinalWave(zoneId, originName, waveId)
    end
    if deliveryDedup and deliveryKey then
        if deliveryDedup == priv.captureDedup then
            RememberCaptureDelivery(deliveryKey, GetTime())
        elseif deliveryDedup.Remember then
            local now = GetTime()
            deliveryDedup:Remember(deliveryKey, now, now, false)
        else
            deliveryDedup[deliveryKey] = GetTime()
        end
    end
    if Overlord.MarkDirty then Overlord:MarkDirty() end
    return upgradedVisualFinal
end

-- Une capture canonique recente doit rester dans la tranche LC fixe, meme si le
-- joueur n'est pas encore dans le haut du classement. Buffer borne, sans wire.
function Overlord.Sync:MarkFreshCaptureLeaderboardRow(playerName)
    local key = self.GetCaptureContributorDedupKey
        and self:GetCaptureContributorDedupKey(playerName) or nil
    if not key then return false end
    local now = GetTime()
    local rows = priv.recentCaptureLeaderboardRows
    local count, oldestKey, oldestExpiry = 0, nil, nil
    for rowKey, expiry in pairs(rows) do
        if (tonumber(expiry) or 0) <= now then
            rows[rowKey] = nil
        else
            count = count + 1
            if not oldestExpiry or expiry < oldestExpiry then
                oldestKey, oldestExpiry = rowKey, expiry
            end
        end
    end
    if count >= 32 and oldestKey then rows[oldestKey] = nil end
    rows[key] = now + 600
    return true
end

-- CB (Capture Barrier) ne transporte aucun etat final. Il propose uniquement le
-- contrat 180 s d'une Barricade pour une vague deja visible. ZoneCaptureLease ne
-- l'accepte que si Blizzard montre le defenseur emetteur et le capteur sur le
-- meme disque, dans la bonne phase, au tout debut de la vague.
function Overlord.Sync:OnReceiveCaptureBarrier(payload, sender)
    if not payload or payload == "" or not sender or sender == "" then return end
    local zoneId, mode, originName, waveId, originGuid, defenderGuid,
        requirement, issuedAt = strsplit(":", payload)
    if not Overlord.CaptureLease or not Overlord.CaptureLease.ApplyDefensiveRequirement then
        return
    end
    if self:IsPointClosedToday(zoneId) then return end
    Overlord.CaptureLease:ApplyDefensiveRequirement(
        zoneId, mode, originName, waveId, originGuid, defenderGuid,
        requirement, issuedAt, sender)
end

-- Une zone a ete capturee (cross-faction : tout le monde voit les captures)
function Overlord.Sync:OnReceiveCapture(payload, sender)
    if not payload then return end
    -- 2.0.8: the sender's front mark goes last (SyncAux FrontMarkRefuses).
    local frontMark
    payload, frontMark = self:TakeFrontMark(payload)
    local zoneId, participantsStr, faction, ts, captureWaveId, captureOriginGuid,
        captureFinalRequirement, capturerGuild = strsplit(":", payload)
    local hadExplicitTs = ts and ts ~= ""
    -- Cle de dedup sur le champ brut : la borne du futur donne un ts different
    -- par receveur et par copie (groupe, canal, pont a quelques secondes).
    local rawCaptureTsField = hadExplicitTs and ts or ""
    ts = NormalizeRemoteTimestamp(ts)
    if hadExplicitTs and not ts then return end
    if not ts or ts <= 0 then
        ts = (Overlord.ServerNow and Overlord.ServerNow() or time())
    end
    if hadExplicitTs then
        local lastReset = OverlordDB and OverlordDB.lastResetTimestamp or 0
        if lastReset > 0 and ts < lastReset then return end
    end

    if not zoneId or not participantsStr or participantsStr == "" then return end

    -- Participants : "Nom,Nom2" (legacy) ou "Nom|WARRIOR,Nom2|MAGE" (WoW n'autorise ni | ni , dans les noms)
    local parsedContributors = {}
    for part in string.gmatch(participantsStr, "[^,]+") do
        local seg = part:match("^%s*(.-)%s*$")
        if seg and seg ~= "" then
            local pname, pclass = seg, nil
            local pipePos = seg:find("|", 1, true)
            if pipePos then
                pname = seg:sub(1, pipePos - 1):match("^%s*(.-)%s*$")
                pclass = seg:sub(pipePos + 1):match("^%s*(.-)%s*$")
                if pclass and not self:IsValidCaptureClassToken(pclass) then
                    pclass = nil
                end
            end
            -- Ignore les contributeurs au nom "Unknown" (non resolu cote emetteur).
            if pname and pname ~= "" and self:IsValidPlayerName(pname) then
                parsedContributors[#parsedContributors + 1] = { name = pname, class = pclass }
            end
        end
    end
    if #parsedContributors == 0 then return end
    local triggerName = parsedContributors[1] and parsedContributors[1].name or nil

    -- Dedup : rejette les copies du meme evenement recues via d'autres canaux
    -- Normalise la cle : trie les noms en minuscules pour eviter variations de format
    local sortedNames = {}
    for _, entry in ipairs(parsedContributors) do
        local baseName = entry.name:match("^([^%-]+)") or entry.name
        sortedNames[#sortedNames + 1] = baseName:lower()
    end
    table.sort(sortedNames)
    local captureKey = zoneId .. ":" .. table.concat(sortedNames, ",") .. ":"
        .. (rawCaptureTsField ~= "" and rawCaptureTsField or tostring(ts))
        .. ":" .. tostring(captureWaveId or "") .. ":" .. tostring(captureOriginGuid or "")
        .. ":" .. tostring(captureFinalRequirement or "")
    local now = GetTime()
    local captureSenderKey = self.GetCaptureContributorDedupKey
        and self:GetCaptureContributorDedupKey(sender) or tostring(sender or "")
    local captureDeliveryKey = captureKey .. "\31" .. tostring(faction or "")
        .. "\31" .. tostring(captureSenderKey)
    local duplicateCaptureMessage = priv.captureDedup[captureDeliveryKey] ~= nil
    local ownedDuplicateCapture = false
    for _, entry in ipairs(parsedContributors) do
        if self:CaptureContributorMatchesSender(entry.name, sender) then
            ownedDuplicateCapture = true
            break
        end
    end
    -- Une copie refusee d'un transport/sender ne doit jamais bloquer ensuite la
    -- copie WoW directe authentifiee du capteur.
    if duplicateCaptureMessage then return end
    local zone = Overlord.Zones:GetZone(zoneId)
    local knownZone = zone or (Overlord.Fronts and Overlord.Fronts:IsKnownZoneId(zoneId))
    if not knownZone then return end
    if self:FrontMarkRefuses(zoneId, frontMark) then
        self:NoteEnemyCaptureFinal(faction, "C", frontMark and "otherFront" or "unmarked")
        return
    end
    -- (Before any credit: a capture dated on a day its front was closed is none.)
    if self:DayRefusesFact(zoneId, rawCaptureTsField, ts) then
        self:NoteEnemyCaptureFinal(faction, "C", "closedDay")
        return
    end
    local newOwner = faction
    if not newOwner or newOwner == "" then return end
    -- Validation stricte : seules Alliance et Horde sont acceptees (anti-exploit/corruption)
    if newOwner ~= "Alliance" and newOwner ~= "Horde" then return end
    if zone and not zone._captureFinalUnattested
        and zone.owner and zone.owner ~= newOwner
        and (tonumber(zone.capturedTime) or 0) == ts
        and self:DeterministicCaptureTieOwner(zoneId, ts) ~= newOwner then
        return
    end
    if ShouldRejectPostVictoryZoneOwner(zoneId, newOwner, "captured", ts, "C") then return end
    -- Rejette un vieux "C" arrive apres une capture plus recente, meme si le proprietaire
    -- change. Sinon un paquet retarde peut reflipper la carte chez certains clients.
    if zone and not zone._captureFinalUnattested
        and zone.capturedTime and zone.capturedTime > 0 then
        local ef = Overlord.Zones and Overlord.Zones:GetEnemyFaction()
        -- C ennemi : exiger ts strictement > notre capturedTime (evite meme seconde / rejoue).
        -- previousOwner couvre le cas ou un ZS in_progress ennemi vient de passer avant ce C.
        -- Recap legitime postereure reste acceptee ; pas de fenetre 60-120s.
        if ef and faction == ef
            and (zone.owner == Overlord.PlayerFaction or zone.previousOwner == Overlord.PlayerFaction) then
            if ts < zone.capturedTime
                or (ts == zone.capturedTime and not ownedDuplicateCapture) then
                self:NoteEnemyCaptureFinal(newOwner, "C", "stale")
                return
            end
        elseif zone.capturedTime and zone.capturedTime > ts then
            self:NoteEnemyCaptureFinal(newOwner, "C", "stale")
            return
        end
    end

    -- Un C final doit porter origin+wave+GUID et partager sa claim minimale avec
    -- ZS captured. Le format legacy est refuse : ces champs lient directement
    -- l'identite WoW du capteur a la vague et au contrat termines.
    local captureFinalClaimKey = self.BuildCaptureFinalClaimKey
        and self:BuildCaptureFinalClaimKey(
            zoneId, newOwner == "Alliance" and "A" or "H", ts,
            triggerName, captureWaveId, captureOriginGuid,
            captureFinalRequirement) or nil
    if not captureFinalClaimKey then
        self:NoteEnemyCaptureFinal(newOwner, "C", "legacy")
        return
    end
    local finalRequirementZone = zone or (Overlord.Fronts and select(1, Overlord.Fronts:GetZone(zoneId)))
    local directCaptureFinal = ownedDuplicateCapture and #parsedContributors == 1
    -- Seul le C emis directement par son unique capteur peut muter owner/status.
    if not directCaptureFinal then
        self:NoteEnemyCaptureFinal(newOwner, "C", "notDirect")
        return
    end
    if Overlord.CaptureLease
        and Overlord.CaptureLease.ShouldRejectFinal
        and Overlord.CaptureLease:ShouldRejectFinal(
            finalRequirementZone, triggerName, captureWaveId, newOwner, ts) then
        -- Copie d'une finale deja appliquee (reprises relais) : doublon, pas une vague refusee.
        local alreadyApplied = finalRequirementZone and finalRequirementZone.owner == newOwner
            and tonumber(finalRequirementZone.capturedTime) == ts
        self:NoteEnemyCaptureFinal(newOwner, "C", alreadyApplied and "duplicate" or "expiredWave")
        -- 2.12.1: heard after its own final state (ZS), which had already closed it: the point is
        -- right, who took it (with the guild a ZS does not carry) and his count are still to learn.
        if alreadyApplied and Overlord.Zones.SetPointHolder then
            Overlord.Zones:SetPointHolder(zoneId, newOwner, ts, capturerGuild, triggerName)
            if Overlord.Leaderboard and Overlord.Leaderboard.NoteKnownTake then
                Overlord.Leaderboard:NoteKnownTake(zoneId, ts)
            end
            return
        end
        -- Taken on another layer while we run our own capture of it (MoveLocalBase).
        if Overlord.CaptureLease.MoveLocalBase
            and Overlord.CaptureLease:MoveLocalBase(finalRequirementZone, newOwner, ts)
            and Overlord.Zones.SetPointHolder then
            Overlord.Zones:SetPointHolder(zoneId, newOwner, ts, capturerGuild, triggerName, true)
            if Overlord.Leaderboard and Overlord.Leaderboard.NoteKnownTake then
                Overlord.Leaderboard:NoteKnownTake(zoneId, ts)
            end
        end
        return
    end
    if Overlord.CaptureLease
        and Overlord.CaptureLease.FinalSatisfiesLocalRequirement
        and not Overlord.CaptureLease:FinalSatisfiesLocalRequirement(
            finalRequirementZone, newOwner, triggerName, captureWaveId,
            captureFinalRequirement) then
        self:NoteEnemyCaptureFinal(newOwner, "C", "otherCapturer")
        if Overlord.CaptureLease.MoveFollowedBase and self:AdmitCaptureFinalRate(triggerName, zoneId, ts, sender)
            and Overlord.CaptureLease:MoveFollowedBase(finalRequirementZone, triggerName, newOwner, ts) then
            if Overlord.Zones.SetPointHolder then
                Overlord.Zones:SetPointHolder(zoneId, newOwner, ts, capturerGuild, triggerName, true)
            end
            if Overlord.Leaderboard and Overlord.Leaderboard.NoteKnownTake then
                Overlord.Leaderboard:NoteKnownTake(zoneId, ts)
            end
            Overlord:MarkDirty()
        end
        return
    end
    if not self:AdmitCaptureFinalRate(triggerName, zoneId, ts, sender) then
        self:NoteEnemyCaptureFinal(newOwner, "C", "rateLimited")
        return
    end
    -- Admission fail-closed avant le moindre credit/effet. Les paquets invalides
    -- n'entretiennent plus un scan du ledger, et une saturation ne peut pas
    -- oublier une livraison encore rejouable puis doubler la capture.
    if not EnsureCaptureDedupCapacity(captureDeliveryKey, now) then
        self:NoteEnemyCaptureFinal(newOwner, "C", "ledgerFull")
        return
    end
    self:NoteEnemyCaptureFinal(newOwner, "C", "passed")
    if Overlord.Zones.SetPointHolder then
        Overlord.Zones:SetPointHolder(zoneId, newOwner, ts, capturerGuild, triggerName, true)
    end
    self:NoteLiveZoneTraffic(zoneId, newOwner)
    -- Le sender WoW est une identite de transport non choisie par le payload.
    -- Une claim moderne complete (faction, wave, GUID, requis, timestamp),
    -- apres les gardes du bail local ci-dessus, redevient canonique
    -- immediatement, selon la semantique territoriale 9.3.1.
    -- Leaderboard : crediter le(s) nom(s) du payload (declencheur ; anciens clients = liste).
    -- L'emetteur ne recoit pas son propre "C" via PARTY/RAID (filtre OnAddonMessage).
    -- Le declencheur a deja +1 en local via CaptureZone : ShouldSkipDuplicateLbCaptureBatch evite le double.
    local skipLeaderboard = false
    if sender and self:IsSenderLocalPlayer(sender) then
        skipLeaderboard = true
    end
    if not skipLeaderboard and faction and faction ~= "" then
        do
            -- Uniquement les noms du payload C (declencheur cote emetteur ; anciens clients peuvent
            -- encore envoyer plusieurs noms separes par des virgules - on les parse tels quels).
            -- Dedup par cle canonique : evite "Nom" + "Nom-Royaume" = deux points.
            local byDedupKey = {}
            local classByDedupKey = {}
            local function considerContributor(rawName)
                local key = self:GetCaptureContributorDedupKey(rawName)
                if not key then return end
                byDedupKey[key] = self:ChooseRicherCaptureContributorName(byDedupKey[key], rawName)
            end
            for _, entry in ipairs(parsedContributors) do
                considerContributor(entry.name)
                local dk = self:GetCaptureContributorDedupKey(entry.name)
                if dk and entry.class and entry.class ~= "" then
                    classByDedupKey[dk] = entry.class
                end
            end
            for _, n in pairs(byDedupKey) do
                local skipDup = self:ShouldSkipDuplicateLbCaptureBatch(zoneId, ts, n)
                -- Les anciens payloads pouvaient lister plusieurs participants. Ne jamais
                -- crediter un nom simplement affirme par un tiers.
                local creditAllowed = self.CanCreditDirectCapture
                    and self:CanCreditDirectCapture(sender, n, zoneId, faction)
                if skipDup or not creditAllowed then
                    n = nil
                end
                if n then
                    local dk = self:GetCaptureContributorDedupKey(n)
                    local cls = dk and classByDedupKey[dk]
                    -- CanCreditDirectCapture lie deja le contributeur au sender
                    -- WoW. Ses metadonnees valides ne doivent pas attendre une
                    -- seconde observation propre a chaque recepteur.
                    Overlord.Leaderboard:SetPlayerFaction(n, faction)
                    local classVerified = cls and cls ~= ""
                        and self:IsValidCaptureClassToken(cls)
                    if classVerified then
                        Overlord.Leaderboard:SetPlayerClassFromSync(n, cls)
                    end
                    Overlord.Leaderboard:AddPlayerCapture(n, zoneId, true)
                    self:MarkLbCaptureBatchCredited(zoneId, ts, n)
                    self:MarkFreshCaptureLeaderboardRow(n)
                end
            end
        end
    end
    -- (After the credit above: who did not follow the siege counts the capture from here.)
    if Overlord.Leaderboard and Overlord.Leaderboard.NoteKnownTake then Overlord.Leaderboard:NoteKnownTake(zoneId, ts) end

    -- La preuve d'etat est verifiee avant tout effet ; CanCreditDirectCapture ne
    -- sert plus qu'au point de classement du declencheur authentifie.
    -- Le C est maintenant completement valide : il peut alimenter l'activite recente.
    if Overlord.FrontActivity and Overlord.FrontActivity.RecordByZoneRef then
        Overlord.FrontActivity:RecordByZoneRef(zoneId, sender, ts)
    end
    priv.NoteGate("z." .. zoneId, newOwner, triggerName, true, ts)
    if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived() end
    if Overlord.WaitingForSync then Overlord.WaitingForSync = nil end

    -- Nom du premier contributeur (capteur principal) pour affichage dans les alertes
    local oldStatus = zone and zone.status
    local oldOwner = zone and zone.owner

    -- Si la capture concerne un front non actif, on persiste son etat sans toucher
    -- ZoneDatabase : elle appartient au front courant.
    if not zone then
        local inactiveZone = Overlord.Fronts and select(1, Overlord.Fronts:GetZone(zoneId))
        local oldInactiveStatus = inactiveZone and inactiveZone.status
        local oldInactiveOwner = inactiveZone and inactiveZone.owner
        local shouldPrintInactiveCapture = oldInactiveOwner ~= newOwner or oldInactiveStatus ~= "captured"
        local captureApplied = ApplyInactiveFrontCapture(zoneId, newOwner, ts)
        local captureAlreadyCanonical = inactiveZone and inactiveZone.owner == newOwner
            and inactiveZone.status ~= "in_progress"
            and (tonumber(inactiveZone.capturedTime) or 0) >= ts
        if inactiveZone and (captureApplied or captureAlreadyCanonical) then
            if not captureApplied and Overlord.CaptureLease and Overlord.CaptureLease.Complete then
                Overlord.CaptureLease:Complete(inactiveZone)
            end
            local upgradedVisualFinal = self:FinalizeAcceptedCaptureFinal(
                inactiveZone, zoneId, triggerName, captureWaveId,
                ts, priv.captureDedup, captureDeliveryKey)
            -- ApplyInactiveFrontCapture persiste avant la finalisation ; repersister
            -- pour ne jamais sauver previousOwner/quarantaine de l'ancienne vague.
            PersistSyncedZoneState(inactiveZone)
            if Overlord.MapMarkers and Overlord.MapMarkers.RequestOverlayRefresh then
                Overlord.MapMarkers:RequestOverlayRefresh(true)
            end
            if Overlord.UI then Overlord.UI:RequestRefresh() end
            if captureApplied and shouldPrintInactiveCapture then
                -- Hors front actif (ex : Silvermoon), conserver les alertes chat critiques.
                if newOwner == Overlord.PlayerFaction then
                    priv.enemyAlertLast[inactiveZone.id] = nil
                end
                PrintCaptureChatOnce(inactiveZone, newOwner, triggerName, ts)
            end
            if upgradedVisualFinal then self:CheckTotalVictoryFromSync() end
        end
        return
    end

    -- Etat zone : ignorer si deja capture avec un timestamp >= (ex. ZA/ZS avant C).
    -- Le chat peut manquer si ZA a promu sans PrintCaptureChatOnce : tenter le print ici
    -- (dedup PrintCaptureChatOnce evite le double si le message est deja passe).
    if Overlord.Zones and Overlord.Zones.IsNetworkConfirmedCapture
        and Overlord.Zones:IsNetworkConfirmedCapture(zone)
        and zone.capturedTime and zone.capturedTime >= ts
        and zone.owner == newOwner then
        if Overlord.CaptureLease and Overlord.CaptureLease.Complete then
            Overlord.CaptureLease:Complete(zone)
        end
        self:FinalizeAcceptedCaptureFinal(
            zone, zoneId, triggerName, captureWaveId,
            ts, priv.captureDedup, captureDeliveryKey)
        -- (An ally's too while it is fresh: his final state line may come before his C, and the
        -- capture went by without its line. PrintCaptureChatOnce says one capture once.)
        if newOwner ~= Overlord.PlayerFaction or priv.CaptureIsFresh(ts, 60) then
            PrintCaptureChatOnce(zone, newOwner, triggerName, zone.capturedTime)
        end
        self:CheckTotalVictoryFromSync()
        return
    end

    -- NOTE : la protection prerequis (allControlled) a ete retiree intentionnellement.
    -- Le message C est emis par le joueur qui vient de capturer : il est toujours frais (ts ~ time()).
    -- La protection ts ligne ~1052 (capturedTime >= ts) couvre les vrais C stales.
    -- Bloquer le C sur prerequis incomplets provoque "zone bloquee en in_progress" si le
    -- ZS in_progress a passe mais que le C arrive avant que les autres zones soient synced.

    -- Appliquer si le proprietaire/statut change ou si ce final avance le certificat temporel.
    -- Corrige le cas ou un ZS in_progress avait deja set owner=faction avant le C :
    -- sans ca, zone.owner == newOwner -> la capture etait silencieusement ignoree
    -- et la zone restait bloquee en "in_progress" pour toujours
    local ownerChanged = (zone.owner ~= newOwner)
    local captureTimeAdvanced = (tonumber(zone.capturedTime) or 0) < ts
    if ownerChanged or zone.status ~= "captured" or captureTimeAdvanced
        or zone._captureFinalUnattested then
        -- Perdre la zone (capture ennemie) : invalide le marqueur allie pour la prochaine recapture.
        if ownerChanged and newOwner ~= Overlord.PlayerFaction then
            self:ClearLbCaptureBatchDedup(zoneId)
        end
        -- Ne pas remettre killsCurrent a 0 ici : l'ecran de victoire lit ce compteur par zone.
        -- Un reset a la reception du C laissait 0 kills sur les zones capturees par un allie
        -- (status local in_progress) alors que ally/enemyKillsCurrent restaient non nuls.

        zone.owner = newOwner
        zone.capturedTime = ts
        zone.updatedAt = ts
        zone.status = "captured"
        zone.previousOwner = nil
        -- FinalizeAcceptedCaptureFinal pose ensuite le TombstoneFinalWave : jamais
        -- avant que owner/status/capturedTime soient devenus canoniques.
        zone.isHolding = false
        -- 2.1.1 : la finale d'un allie peut clore notre vague (GuildFinalEndsLocalWave).
        zone.holdAuthorityLocal = nil
        zone.isContested = false
        zone.isPaused = false
        zone.holdTimeElapsed = 0
        zone.holdStartTime = nil
        zone.holdTimeRequired = 120
        if Overlord.CaptureLease and Overlord.CaptureLease.Complete then
            Overlord.CaptureLease:Complete(zone)
        end
        self:FinalizeAcceptedCaptureFinal(
            zone, zoneId, triggerName, captureWaveId,
            ts, priv.captureDedup, captureDeliveryKey)
        Overlord.Zones:UpdateAvailableZones()
        Overlord:MarkDirty()
        if Overlord.UI then Overlord.UI:RequestRefresh() end

        -- Message C = capture definitive : fin de vague in_progress (alertes chat).
        priv.enemyAlertEmitted[zoneId] = nil
        priv.enemyAlertSkipUntil[zoneId] = nil
        -- Reset cooldown si notre capture : l'ennemi peut retagger tout de suite avec alerte.
        if newOwner == Overlord.PlayerFaction then
            priv.enemyAlertLast[zone.id] = nil
        end
        -- Victoire OU defaite totale : avant seul le cas "on capture la capitale ennemie" appelait ce check,
        -- donc la prise de NOTRE capitale par l'ennemi (message C) ne declenchait ni ecran ni treve sans TV.
        self:CheckTotalVictoryFromSync()

        local shouldPrintCapture = ownerChanged or oldStatus ~= "captured"
        if shouldPrintCapture then
            PrintCaptureChatOnce(zone, newOwner, triggerName, ts)
        end
    end
end

-- Toutes les zones connues pour une reponse SR (front actif + cache des autres fronts).
local function CollectSrResponseZones()
    local zones = {}
    local seen = {}
    if Overlord.Fronts and Overlord.Fronts.Registry then
        local function appendFront(front)
            if not front or not front.zones then return end
            for _, zone in ipairs(front.zones) do
                if zone and zone.id and not seen[zone.id] then
                    seen[zone.id] = true
                    zones[#zones + 1] = zone
                end
            end
        end
        for _, frontId in ipairs(Overlord.Fronts.Order or {}) do
            appendFront(Overlord.Fronts.Registry[frontId])
        end
        -- Ne jamais laisser un front enregistre mais absent de l'ordre UI hors
        -- du snapshot exact ni du post-check de quarantaine.
        for _, front in pairs(Overlord.Fronts.Registry) do
            appendFront(front)
        end
    end
    if #zones == 0 then
        for _, zone in ipairs(Overlord.ZoneDatabase or {}) do
            if zone and zone.id and not seen[zone.id] then
                seen[zone.id] = true
                zones[#zones + 1] = zone
            end
        end
    end
    return zones
end

-- 2.12.0: a held point goes in the maps with who took it, "id:A::<date>:guild:name" (Zones
-- GetPointHolder). Its other date, always the same as the first, is left out to make room; the
-- digests and marks compare the entry without the names (BuildZoneAllSnapshotPart).
function Overlord.Sync:WithPointHolder(zone, part)
    if not part or not Overlord.Zones or not Overlord.Zones.GetPointHolder then return part end
    local head, date = part:match("^([^:]+:[AH]:)%d+:(%d+)$")
    if not head then return part end
    local guild, name, guessed = Overlord.Zones:GetPointHolder(zone)
    if guessed then guild = nil end
    if not guild and not name then return part end
    return head .. ":" .. date .. ":" .. (guild or "") .. ":" .. (name or "")
end

-- ZA v2 transporte une vue complete en pages identifiees. Une page seule ne
-- constitue jamais un snapshot : le receveur assemble tout le lot avant de
-- valider ou de toucher une zone.
Overlord.Sync.ZA_SNAPSHOT_BODY_BYTES = 175
Overlord.Sync.ZA_SNAPSHOT_MAX_PAGES = 32
Overlord.Sync.ZA_NAMED_MAX_PAGES = 28 -- with the names of who took the points; above, the oldest go

function Overlord.Sync:NextZaSnapshotId(scope)
    local persisted = OverlordDB and tonumber(OverlordDB.zaSnapshotSequence)
    if persisted and persisted >= 0 and persisted < 1000000 then
        priv.zaSnapshotSequence = math.max(
            tonumber(priv.zaSnapshotSequence) or 0, math.floor(persisted))
    end
    priv.zaSnapshotSequence = ((tonumber(priv.zaSnapshotSequence) or 0) + 1) % 1000000
    if OverlordDB then OverlordDB.zaSnapshotSequence = priv.zaSnapshotSequence end
    return tostring(scope or "G") .. "-" .. tostring(time()) .. "-"
        .. tostring(priv.zaSnapshotSequence)
end

function Overlord.Sync:BuildZoneAllSnapshotPart(zone, allowLoginBase)
    if not zone or not zone.id
        or (zone._loginSyncUnconfirmed and not allowLoginBase) then
        return nil
    end

    -- Le timer orange voyage par ZS/lease. ZA transporte le dernier socle
    -- stable afin qu'une capture en cours, meme sur un autre front, ne rende
    -- pas toute la photo de connexion impossible a assembler.
    local state = zone
    if zone._captureFinalUnattested then
        state = zone._captureFinalConfirmedBase
        if not state then return nil end
    elseif zone.status == "in_progress" then
        if zone._localCaptureBase then
            state = zone._localCaptureBase
        elseif Overlord.CaptureLease and Overlord.CaptureLease.GetPersistableView then
            state = Overlord.CaptureLease:GetPersistableView(zone)
        end
        if not state or state == zone or state.status == "in_progress" then
            return nil
        end
    end

    local code
    if state.owner == "Alliance" then
        code = "A"
    elseif state.owner == "Horde" then
        code = "H"
    elseif state.owner == nil then
        -- Le N explicite est indispensable : sans lui, un client qui a manque
        -- FR/abandon conserve indefiniment les anciennes couleurs de la carte.
        code = "N"
    else
        return nil
    end

    local ct = (code ~= "N") and (tonumber(state.capturedTime) or 0) or 0
    -- One front per day: a capture dated on a closed day is never served (its receivers would
    -- leave it out and ask again), the point goes as it began the week.
    local fronts = Overlord.Fronts
    if code ~= "N" and fronts and fronts.IsEntryOpen
        and fronts:IsEntryOpen(zone.id, state.owner, ct > 0 and ct or state.updatedAt) == false then
        local fixedOwner = Overlord.Zones and Overlord.Zones:GetBaseZoneFixedOwner(zone.id)
        local campaignStart = GetCurrentSyncCampaignStartAndId()
        code = fixedOwner == "Alliance" and "A" or fixedOwner == "Horde" and "H" or "N"
        ct = fixedOwner and tonumber(campaignStart) or 0
    end
    -- Le receveur remplace deja updatedAt par capturedTime pour toute capture :
    -- emettre exactement la meme horloge canonique evite qu'un socle pourtant
    -- identique soit vu comme un conflit avec le bail ZS orange qui le recouvre.
    local ts = (ct > 0) and ct or (tonumber(state.updatedAt) or 0)
    if code == "N" then
        -- Etat neutre de base de la campagne : l'absence de timestamp ne doit
        -- pas transformer un snapshot "global" en liste implicite/incomplete.
        -- (A free point has one form, dated at the week start. The date of its last change was
        -- the one of an assault given up there, known to a few: two equal maps differed.)
        -- Affectation intermediaire obligatoire : la fonction renvoie aussi le
        -- campaignId et tonumber(f()) traiterait ce 2e retour comme une base.
        local campaignStart = GetCurrentSyncCampaignStartAndId()
        ts = tonumber(campaignStart) or 0
    end
    if ts <= 0 and allowLoginBase and zone._loginSyncUnconfirmed then
        -- Une ancienne SavedVariable peut avoir un owner sans horloge. Dans Q,
        -- l'epoch de campagne permet a deux vues identiques de la normaliser ;
        -- hors quarantaine cet owner sans preuve reste non serialisable.
        local campaignStart = GetCurrentSyncCampaignStartAndId()
        ts = tonumber(campaignStart) or 0
    end
    if ts <= 0 then return nil end
    -- 9.6 n'emet qu'une seule representation d'une capture. Les anciens etats
    -- pouvaient avoir owner+updatedAt sans capturedTime et produire ct=0 ; apres
    -- application ils etaient reemis avec ct=ts, ce qui cassait l'identite canonique.
    if code ~= "N" and ct <= 0 then ct = ts end
    return zone.id .. ":" .. code .. ":" .. math.floor(ts) .. ":" .. math.floor(ct)
end

function Overlord.Sync:BuildZoneAllSnapshotPages(zones, requestedScope)
    local parts = {}
    local expectedCount = 0
    -- Une vue disque en quarantaine login n'est pas une verite canonique, mais
    -- elle doit pouvoir voter dans un G exact. Sinon trois joueurs qui /reload
    -- ensemble n'emettent plus aucune carte et ne peuvent jamais converger.
    local allowLoginBase = requestedScope == "G"
    local hasLoginBase = false
    for _, zone in ipairs(zones or {}) do
        if zone and zone.id then expectedCount = expectedCount + 1 end
        if allowLoginBase and zone and zone._loginSyncUnconfirmed then
            hasLoginBase = true
        end
        local part = self:BuildZoneAllSnapshotPart(zone, allowLoginBase)
        if part then parts[#parts + 1] = self:WithPointHolder(zone, part) end
    end
    table.sort(parts)

    -- Un snapshot global qui omet une zone en cours/quarantaine reste utile pour
    -- le rattrapage, mais ne doit jamais pretendre avoir couvert toute la carte.
    local scope = requestedScope or "G"
    if scope == "G" then
        if #parts ~= expectedCount then
            -- Un Q incomplet ne doit pas retomber en P avec des lignes login :
            -- reconstruire la partie strictement canonique avant emission.
            parts = {}
            for _, zone in ipairs(zones or {}) do
                local canonicalPart = self:BuildZoneAllSnapshotPart(zone, false)
                if canonicalPart then parts[#parts + 1] = self:WithPointHolder(zone, canonicalPart) end
            end
            table.sort(parts)
            scope = "P"
        elseif hasLoginBase then
            -- Q = carte globale exacte mais source elle-meme en quarantaine.
            -- Elle reste distincte pour signaler que la source est elle-meme en
            -- quarantaine, mais le receveur valide et applique son lot atomiquement.
            scope = "Q"
        end
    elseif scope == "D" and #parts ~= expectedCount then
        -- 2.3.2: whole fronts or nothing more than a partial map (never with login rows).
        scope = "P"
    end
    if #parts == 0 then return {}, 0 end
    local zaSnapshotId = self:NextZaSnapshotId(scope)

    local function paginate()
        local bodies, page, pageLen = {}, {}, 0
        for _, part in ipairs(parts) do
            if pageLen + #part + 1 > self.ZA_SNAPSHOT_BODY_BYTES and #page > 0 then
                bodies[#bodies + 1] = table.concat(page, ",")
                page, pageLen = {}, 0
            end
            page[#page + 1] = part
            pageLen = pageLen + #part + 1
        end
        if #page > 0 then bodies[#bodies + 1] = table.concat(page, ",") end
        return bodies
    end
    local bodies = paginate()
    if #bodies > self.ZA_NAMED_MAX_PAGES then
        -- (The names are for show: late in a week the oldest captures travel without theirs, so
        -- that the map itself always fits, and stays about as long to send as before the names.)
        local named = {}
        for i, part in ipairs(parts) do
            local at = part:match("^[^:]+:[AH]::(%d+):")
            if at then named[#named + 1] = { i = i, at = tonumber(at) } end
        end
        table.sort(named, function(x, y)
            if x.at ~= y.at then return x.at < y.at end
            return x.i < y.i
        end)
        for k, row in ipairs(named) do
            parts[row.i] = parts[row.i]:gsub("^([^:]+:[AH]:):(%d+):.*$", "%1%2:%2")
            if k % 6 == 0 or k == #named then
                bodies = paginate()
                if #bodies <= self.ZA_NAMED_MAX_PAGES then break end
            end
        end
    end
    if #bodies > self.ZA_SNAPSHOT_MAX_PAGES then return {}, 0 end

    local zaPageCount = #bodies
    local pages = {}
    for zaPageIndex, body in ipairs(bodies) do
        pages[zaPageIndex] = "@" .. zaSnapshotId .. ":" .. zaPageIndex
            .. ":" .. zaPageCount .. "|" .. body
    end
    return pages, zaPageCount
end

function Overlord.Sync:OrderZoneAllEntries(entries)
    -- Ordre stable : les territoires doivent etre poses avant les capitales,
    -- dont la validation depend de la possession du reste du front.
    -- Capitale ou non : calcule une fois par entree, pas a chaque comparaison
    -- (le tri faisait des centaines de strsplit + recherches de zone : pic ~5 ms).
    local isBase = {}
    for i = 1, #entries do
        local text = tostring(entries[i])
        if isBase[text] == nil then
            isBase[text] = Overlord.Zones:GetBaseZoneFixedOwner((strsplit(":", text))) ~= nil
        end
    end
    table.sort(entries, function(a, b)
        local aText, bText = tostring(a), tostring(b)
        local aBase, bBase = isBase[aText], isBase[bText]
        if aBase ~= bBase then return not aBase end
        return aText < bText
    end)
    return entries
end

-- Payload ZS ponctuel pour reponse SR (nil si zone trop vieille).
-- Sert aussi a propager les fins d'abandon available/locked que ZA ne transporte pas.
local function BuildSrZsPayload(zone)
    if not zone then return nil end
    local status = zone.status
    if status ~= "in_progress" and status ~= "available" and status ~= "locked" then return nil end
    local zoneTs = zone.updatedAt or 0
    if zoneTs <= 0 then return nil end
    local age = (Overlord.ServerNow and Overlord.ServerNow() or time()) - zoneTs
    local maxAge = (status == "in_progress") and ((zone.holdTimeRequired or 120) + 30) or 120
    if age >= maxAge then return nil end
    local kills = zone.killsCurrent or 0
    local holdTime = (status == "in_progress") and math.floor(zone.holdTimeElapsed or 0) or 0
    local ownerCode = (zone.owner == "Alliance") and "A" or ((zone.owner == "Horde") and "H" or "")
    if status == "in_progress" and ownerCode == "" and Overlord.PlayerFaction then
        ownerCode = (Overlord.PlayerFaction == "Alliance") and "A" or "H"
    end
    -- Une zone owned + capturedTime est une capture confirmee. Si elle est localement
    -- available/locked, c'est seulement notre vue d'assaut ; ZA porte deja la verite owner/ct.
    if status ~= "in_progress" and ownerCode ~= "" and (tonumber(zone.capturedTime) or 0) > 0 then
        return nil
    end
    local siegePhase = 0
    local holdReq = math.floor(zone.holdTimeRequired or 120)
    local capturerName = ""
    local capturerShard = ""
    if status == "in_progress" and Overlord.PlayerFaction then
        if zone.isHolding and zone.holdAuthorityLocal and zone.owner == Overlord.PlayerFaction then
            capturerName = Overlord.Sync:GetPlayerFullName() or ""
            -- 2.7.0: this answer to a catch-up names the code our capture already carries (a
            -- client that learns the capture here prints it like the others). It never makes,
            -- numbers or pins a mark: only the capture's own lines do.
            local shardMod = Overlord.Shard
            if capturerName ~= "" and shardMod and shardMod.IsMarkPinned and shardMod:IsMarkPinned()
                and shardMod.currentShardID ~= nil then
                capturerShard = tostring(shardMod.currentShardID)
            end
        elseif zone.owner == Overlord.PlayerFaction then
            local official = zone.zsOfficialCapturerName
            if official and type(official) == "string" then
                local t = official:match("^%s*(.-)%s*$") or ""
                if t ~= "" and #t >= 2 and #t <= 50 then capturerName = t end
            end
        elseif zone.owner and zone.owner ~= Overlord.PlayerFaction then
            local r = zone.zsRelayCapturerName
            if r and type(r) == "string" then
                local t = r:match("^%s*(.-)%s*$") or ""
                if t ~= "" and #t >= 2 and #t <= 50 then capturerName = t end
            end
            if capturerName ~= "" and zone.zsRelayCapturerShard then
                capturerShard = tostring(zone.zsRelayCapturerShard)
            end
        end
    end
    local waveId = status == "in_progress" and Overlord.CaptureLease
        and Overlord.CaptureLease.GetWaveId and Overlord.CaptureLease:GetWaveId(zone) or ""
    local relayedDisplayHold = ""
    local relayedDisplayAt = ""
    if status == "in_progress" and Overlord.Zones
        and Overlord.Zones.GetObserverHoldTimeElapsed then
        relayedDisplayHold = tostring(math.floor(
            Overlord.Zones:GetObserverHoldTimeElapsed(zone)))
        relayedDisplayAt = tostring((Overlord.ServerNow and Overlord.ServerNow() or time()))
    end
    return Overlord.Sync:WithFrontMark(zone.id,
        zone.id .. ":" .. status .. ":" .. kills .. ":" .. holdTime .. ":" .. ownerCode .. ":"
        .. zoneTs .. ":" .. siegePhase .. ":" .. holdReq .. ":" .. capturerName
        .. ":" .. capturerShard .. ":" .. (waveId or "")
        .. ":::::" .. relayedDisplayHold .. ":" .. relayedDisplayAt)
end

local function SrInProgressFrontPriority(zone, activeFrontId)
    if not activeFrontId or not zone or not zone.id or not Overlord.Fronts or not Overlord.Fronts.GetZone then
        return 0
    end
    local _, fr = Overlord.Fronts:GetZone(zone.id)
    return (fr and fr.id == activeFrontId) and 1 or 0
end

-- Un joueur demande la sync. Tout joueur peut repondre (cross-faction).
-- Whisper : 100% (demande directe 1:1, on repond toujours)
-- Groupe (PARTY/RAID) : 95%
-- Canal : 95% (augmente pour fiabilite cross-faction Alliance/Horde)
local lastSyncResponse = 0
local syncResponseInFlight = false
local syncResponseGeneration = 0
local CHANNEL_RESPONSE_COOLDOWN = 8  -- secondes entre reponses canal (8s = safe en 80v80)
local lastSRPerSender = {
    values = {}, nodes = {}, head = nil, tail = nil, count = 0, max = 512,
}
local SR_PER_SENDER_COOLDOWN = 30
function lastSRPerSender:Remove(node)
    if not node then return end
    if node.previous then node.previous.next = node.next else self.head = node.next end
    if node.next then node.next.previous = node.previous else self.tail = node.previous end
    self.nodes[node.key], self.values[node.key] = nil, nil
    self.count = math.max(0, self.count - 1)
end
function lastSRPerSender:RemoveKey(key)
    self:Remove(self.nodes[key])
end
function lastSRPerSender:Get(key)
    return self.values[key]
end
function lastSRPerSender:Remember(key, now)
    local node = self.nodes[key]
    if node then
        node.timestamp = now
        self.values[key] = now
        if node ~= self.tail then
            if node.previous then node.previous.next = node.next else self.head = node.next end
            if node.next then node.next.previous = node.previous end
            node.previous, node.next = self.tail, nil
            if self.tail then self.tail.next = node end
            self.tail = node
        end
        return
    end
    if self.count >= self.max then self:Remove(self.head) end
    node = { key = key, timestamp = now, previous = self.tail, next = nil }
    if self.tail then self.tail.next = node else self.head = node end
    self.tail = node
    self.nodes[key], self.values[key] = node, now
    self.count = self.count + 1
end
function lastSRPerSender:Prune(now, budget)
    local removed = 0
    while self.head and now - self.head.timestamp > SR_PER_SENDER_COOLDOWN * 2
        and removed < math.max(1, math.floor(tonumber(budget) or 1)) do
        self:Remove(self.head)
        removed = removed + 1
    end
end
local lbRaceBeaconWireEpoch = 0

local function QueuePendingDirectSR(senderKey, sender, payload, channel, replyToOverride)
    if not senderKey or senderKey == "" then return end
    if not priv.pendingDirectSR[senderKey] then
        if (priv.pendingDirectSRCount or 0) >= 12 then
            -- 2.0.1: never the request of a Battle.net friend of the other faction (the
            -- first to arrive after our map changed, hence the oldest: the twelve channel
            -- mates that followed pushed it out, and that side kept waiting for our map).
            local oldestKey, oldestAt
            local enemies = Overlord.Sync._enemyBNetRequesters
            for k, req in pairs(priv.pendingDirectSR) do
                local queuedAt = tonumber(req and req.queuedAt) or 0
                local friend = enemies ~= nil and req ~= nil and req.replyToOverride ~= nil
                    and enemies[tostring(req.replyToOverride):lower()] ~= nil
                if not friend and (not oldestAt or queuedAt < oldestAt) then
                    oldestKey, oldestAt = k, queuedAt
                end
            end
            if oldestKey then
                priv.pendingDirectSR[oldestKey] = nil
                priv.pendingDirectSRCount = math.max((priv.pendingDirectSRCount or 1) - 1, 0)
            else
                return
            end
        end
        priv.pendingDirectSRCount = (priv.pendingDirectSRCount or 0) + 1
    end
    priv.pendingDirectSR[senderKey] = {
        sender = sender,
        payload = payload,
        channel = channel,
        replyToOverride = replyToOverride,
        queuedAt = GetTime(),
        expiresAt = math.max(
            GetTime() + 90,
            (tonumber(priv.syncResponseDeadline) or 0) + 30),
    }
end

local function SchedulePendingDirectSRRetry()
    if priv.pendingDirectSRRetryScheduled then return end
    priv.pendingDirectSRRetryScheduled = true
    C_Timer.After(1, function()
        priv.pendingDirectSRRetryScheduled = false
        if Overlord.InstanceSuspended then
            wipe(priv.pendingDirectSR)
            priv.pendingDirectSRCount = 0
            return
        end
        if syncResponseInFlight then
            SchedulePendingDirectSRRetry()
            return
        end
        -- Une demande directe doit pouvoir recevoir la photo Q pendant notre
        -- propre gate login. OnSyncRequest garde alors toutes les reponses
        -- secondaires hors file ; bloquer ici creait un cycle A -> B -> C -> A.
        -- 2.0.1: an opposite-faction Battle.net friend first (nobody else can give it
        -- our faction's map), then the oldest request (next() took any, so a request
        -- could be passed over until it expired).
        local senderKey, req
        local enemies = Overlord.Sync._enemyBNetRequesters
        for key, pending in pairs(priv.pendingDirectSR) do
            local friend = enemies ~= nil and pending.replyToOverride ~= nil
                and enemies[tostring(pending.replyToOverride):lower()] ~= nil
            local better = req == nil
            if req ~= nil then
                local reqFriend = enemies ~= nil and req.replyToOverride ~= nil
                    and enemies[tostring(req.replyToOverride):lower()] ~= nil
                if friend ~= reqFriend then
                    better = friend
                else
                    better = (tonumber(pending.queuedAt) or 0) < (tonumber(req.queuedAt) or 0)
                end
            end
            if better then senderKey, req = key, pending end
        end
        if not req then return end
        priv.pendingDirectSR[senderKey] = nil
        priv.pendingDirectSRCount = math.max((priv.pendingDirectSRCount or 1) - 1, 0)
        local expiresAt = tonumber(req.expiresAt)
            or ((tonumber(req.queuedAt) or 0) + 90)
        if GetTime() > expiresAt then
            if next(priv.pendingDirectSR) then
                SchedulePendingDirectSRRetry()
            end
            return
        end
        lastSRPerSender:RemoveKey(senderKey)
        Overlord.Sync:OnSyncRequest(req.sender, req.payload, req.channel, req.replyToOverride)
        if next(priv.pendingDirectSR) then
            SchedulePendingDirectSRRetry()
        end
    end)
end

function Overlord.Sync:OnSyncRequest(sender, payload, channel, replyToOverride)
    -- Routed request: delayed replies return through SendWhisper's beta route.
    local viaBetaBroadcast, enemyMateAsksAll = false, false
    local requestSession = nil
    local enemyFriendKey = nil
    if channel ~= "BETA" and replyToOverride and self._enemyBNetRequesters then
        local key = tostring(replyToOverride):lower()
        local seenAt = self._enemyBNetRequesters[key]
        if seenAt and GetTime() - seenAt <= 300 then
            enemyFriendKey = key
        elseif seenAt then
            self._enemyBNetRequesters[key] = nil
        end
    end
    if channel == "BETA" then
        if not Overlord.Relay or not Overlord.Relay:IsDispatching(sender) then return end
        -- Point-to-point catch-up (1.2.4): a request that crossed a relay is not
        -- answered; its reply would have to cross the same relays back.
        local context = Overlord.Relay.context
        if (tonumber(context and context.hops) or 0) > 0 then return end
        -- 1.3.6: an opposite-faction Battle.net friend asking first-hand (its faction
        -- comes from Battle.net, not from the packet) also gets our victories.
        if context and context.transport == "BNET" and self.GetResolvedBNetPlayerFaction then
            local friendFaction = self:GetResolvedBNetPlayerFaction(sender)
            local mine = Overlord.PlayerFaction
            if (friendFaction == "Alliance" or friendFaction == "Horde")
                and (mine == "Alliance" or mine == "Horde") and friendFaction ~= mine then
                enemyFriendKey = tostring(sender):lower()
                -- A request postponed by the response throttle comes back as a
                -- whisper without this context: remember the friend for 5 min.
                self._enemyBNetRequesters = self._enemyBNetRequesters or {}
                self._enemyBNetRequesters[enemyFriendKey] = GetTime()
            end
        end
        -- Always ~2 responders per broadcast, whatever the transport. Answering a
        -- Battle.net broadcast in full (tried in 1.2.4 testing) made every friend
        -- reply at once; the replies saturated the relay (24 % losses in 8 min).
        -- A lone requester is still covered by its targeted login/periodic pulls.
        viaBetaBroadcast = not Overlord.Relay:IsTargetedDispatch()
        enemyMateAsksAll = viaBetaBroadcast and Overlord.Relay.IsEnemyMate ~= nil and Overlord.Relay:IsEnemyMate(sender)
        requestSession = context and context.session or nil
        channel = viaBetaBroadcast and "CHANNEL" or "WHISPER"
        replyToOverride = sender
    end
    -- Extraction de la version, victoryTs et victoryFaction du payload SR
    -- Format: "faction:version:victoryTs:victoryFaction"
    local _, senderVersionField, senderVTs, senderVF, senderVFront, senderRequestMode, modeField7, modeField8 =
        strsplit(":", payload or "", 8)
    -- 2.0.2: "k<marks>:<mode>" (see SRPayload). The list is read only when an answer to
    -- the requester alone is built (most requests heard are dropped before that).
    -- 2.3.2: "[k<marks>:]f~<front marks>:<mode>" (SRPayload, BuildFrontMarks).
    local senderKeepMarks, senderFrontMarks
    if modeField8 then
        senderKeepMarks, senderFrontMarks, senderRequestMode = senderRequestMode, modeField7, modeField8
    elseif modeField7 then
        if tostring(senderRequestMode):sub(1, 2) == "f~" then
            senderFrontMarks = senderRequestMode
        else
            senderKeepMarks = senderRequestMode
        end
        senderRequestMode = modeField7
    end
    local directSR = (channel == "WHISPER" or channel == "BNET")
    local fullResponseRequested = senderRequestMode == "F" and directSR
    local stateResponseRequested = senderRequestMode == "S" and directSR
    local territorialResponseOnly = true
    local senderVersion, senderEvidencePage = tostring(senderVersionField or ""):match("^(.-)~(%d+)$")
    local hasEvidencePage = senderEvidencePage ~= nil
    if not senderVersion then senderVersion = senderVersionField end
    senderEvidencePage = tonumber(senderEvidencePage)
    if not senderEvidencePage or senderEvidencePage ~= senderEvidencePage
        or senderEvidencePage < 0 or senderEvidencePage > 2147483646 then
        senderEvidencePage = 0
    else
        senderEvidencePage = math.floor(senderEvidencePage)
    end
    CheckRemoteVersion(senderVersion)
    -- 2.9.0: the keeps' and outposts' history has nothing to do with the fronts' layout: a version
    -- whose maps we no longer exchange still gets it.
    local historyAsked = senderRequestMode == "H" and directSR and type(senderVersion) == "string"
        and senderVersion:match("^%d+%.%d+%.%d+$") and CompareVersions(senderVersion, self.HISTORY_MIN_VERSION) >= 0
    -- 1.8.2: a client from before 1.7.0 is not answered (map, keeps, history).
    if not historyAsked and self:IsOutdatedMapPeer(replyToOverride or sender, senderVersion) then
        NoteOutdated("outdatedRequests")
        return
    end
    -- 2.2.2: "R<id>.<pages>": the missing pages of a map we served (RespondMapRepair), by
    -- whisper or Battle.net only; never a map, whatever comes of it.
    if type(senderRequestMode) == "string" and senderRequestMode:sub(1, 1) == "R" then
        if directSR then self:RespondMapRepair(replyToOverride or sender, senderRequestMode) end
        return
    end
    if senderRequestMode == "H" then
        if directSR and self.RespondOutpostHistory then
            self:RespondOutpostHistory(replyToOverride or sender, senderEvidencePage, hasEvidencePage)
        end
        return
    end
    -- Propage la treve : prend le max(local, distant) pour que tout le monde converge
    -- IMPORTANT: on n'accepte que si la faction gagnante est fournie (evite les donnees corrompues)
    local remoteVTs = tonumber(senderVTs) or 0
    local remoteVictoryFaction = nil
    if senderVF == "A" then remoteVictoryFaction = "Alliance"
    elseif senderVF == "H" then remoteVictoryFaction = "Horde" end
    
    if remoteVTs > 0 and remoteVictoryFaction and OverlordDB
        and remoteVTs <= ((Overlord.ServerNow and Overlord.ServerNow()) or time()) + MAX_CLOCK_SKEW
        and not IsStaleCampaignTimestamp(remoteVTs) then
        local frontVictory = senderVFront and senderVFront ~= "" and OverlordDB.frontVictories and OverlordDB.frontVictories[senderVFront]
        local localVTs = (frontVictory and frontVictory.timestamp) or 0
        if remoteVTs > localVTs and senderVFront and senderVFront ~= "" then
            -- Memes preuves que VF (capitale a +/- 5 s, pas une capitale gardee, espacement
            -- de 6 h, treve pas deja terminee) : en 1.7 la carte d'un front gagne reste au
            -- vainqueur, la seule carte ne prouve plus une treve en cours.
            self:OnReceiveVictoryFaction(math.floor(remoteVTs) .. ":" .. senderVF .. ":" .. senderVFront)
        end
    end

    -- 2.12.1: a group mate of the other faction asking everybody: a whole map addressed to him would
    -- fill the group's one message a second. He asks one of us for the fronts that differ (Relay AskEnemyMate).
    if enemyMateAsksAll then return end

    -- Pendant la gate, ne repondre qu'avec un Q global exact. Sans cette voix
    -- non canonique, trois joueurs qui /reload ensemble attendraient tous une
    -- reponse que chacun refuse d'emettre.
    local quarantinedMapOnly = Overlord.WaitingForSync
        or (Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending())

    local now = GetTime()

    -- Anti-amplification : cooldown par sender pour les whispers.
    -- On ne marque le sender qu'apres les throttles globaux, sinon une SR directe peut
    -- etre "consommee" sans reponse quand lastSyncResponse bloque encore.
    -- Defense receveur : un SR legacy sans mode, ou un F diffuse sur canal/groupe,
    -- reste territorial. Cela empeche un ancien client (ou un paquet forge) de lancer
    -- une construction monolithique du classement chez tous les pairs idle.
    territorialResponseOnly = not (stateResponseRequested or fullResponseRequested)
    if Overlord.InActiveFront and not directSR then
        -- RAID/PARTY/CHANNEL est une vague visible de tous les pairs locaux : elle
        -- annule leurs callbacks periodiques encore en attente.
        self._lastActivePeriodicSrAt = GetTime()
    end
    local senderKey = directSR and tostring(sender) or nil
    if directSR then
        local lastSR = lastSRPerSender:Get(senderKey) or 0
        if now - lastSR < SR_PER_SENDER_COOLDOWN then return end
    elseif (priv.pendingDirectSRCount or 0) > 0 then
        -- 2.0.1: a targeted request (the only one with a guaranteed answer, and the
        -- only way a Battle.net friend of the other faction gets our map) is waiting
        -- for the answer slot. A broadcast request heard meanwhile took that slot
        -- every time its period matched the cooldown: the friend waited two minutes
        -- or was dropped after 90 s. Other neighbours answer the broadcast.
        return
    end

    -- Whisper/BNet = reponse garantie ; canal/groupe = probabilite adaptee a la taille de l'event.
    -- En event massif, on reste conservateur : trop de repondeurs canal paralleles saturent
    -- vite le throttle Blizzard en 40v40. Les whispers/BNet restent garantis pour les demandes ciblees.
    local isLarge = self:IsLargeEvent()
    local respondChance
    if quarantinedMapOnly then
        -- Reponse Q seule, bornee : ne pas ajouter 5 % de deadlock aleatoire au
        -- seul chemin qui permet a plusieurs reloads simultanes de voter.
        respondChance = 1.0
    elseif channel == "WHISPER" or channel == "BNET" then
        respondChance = 1.0
    elseif isLarge then
        respondChance = 0.18
    else
        respondChance = 0.95
    end
    -- En event massif sur canal : reponse courte garantie (ZA + DM + treve) meme si la file complete est refusee.
    -- Un SR diffuse par le relais beta atteint TOUT le reseau (pas un seul canal). A 95 %,
    -- chaque pair renvoyait un snapshot ZA complet au demandeur : pour un joueur de la
    -- faction adverse, ces reponses traversaient toutes le meme pont Battle.net, saturaient
    -- sa file (128 paquets) et aucun snapshot n'arrivait complet (zones restees neutres).
    -- Viser ~2 repondants parmi les voisins directs du demandeur (seuls ceux-ci
    -- recoivent encore la demande en direct) ; les SR cibles restent garantis.
    -- 1.8.1: a raw request heard on the channel (relay fallback, or forged) is bounded
    -- the same way: at 95 % (18 % plus short answers in a large event) every listener
    -- answered, about the whole channel's budget for one request.
    if channel == "CHANNEL" and not quarantinedMapOnly then
        local betaNet = Overlord.Relay
        local directCount = betaNet and (betaNet.CountDirectPeers and betaNet:CountDirectPeers()
            or betaNet.GetDirectPeers and #betaNet:GetDirectPeers()) or 0
        -- Never more answers than the old rule (about two on a small channel), and
        -- about eight on a big one: the old 5 % floor won above 40 neighbours (~75
        -- full maps per login on the beta, 500+ at launch, all to one player).
        -- Targeted pulls stay guaranteed.
        local peers = math.max(1, directCount)
        respondChance = math.min(respondChance, math.max(0.05, 2 / peers), math.max(0.002, 8 / peers))
        if math.random() > respondChance then return end
        -- Tirage deja fait : ne pas repasser par le tirage generique ci-dessous.
        respondChance = 1.0
    end
    local minimalResponseOnly = territorialResponseOnly or stateResponseRequested
    if math.random() > respondChance then
        if isLarge and channel ~= "WHISPER" and channel ~= "BNET" then
            minimalResponseOnly = true
        else
            return
        end
    end
    -- Whisper/BNet : reponse garantie, on attend que le vol en cours finisse au lieu de jeter.
    -- Les reponses Large Event peuvent durer longtemps avec un rattrapage leaderboard complet.
    if syncResponseInFlight then
        if channel == "WHISPER" or channel == "BNET" then
            QueuePendingDirectSR(senderKey, sender, payload, channel, replyToOverride)
            SchedulePendingDirectSRRetry()
        end
        return
    end
    local WHISPER_RESPONSE_COOLDOWN = 5
    local PASSIVE_RESPONSE_COOLDOWN = 30
    local cooldown
    if not Overlord.InActiveFront then
        cooldown = PASSIVE_RESPONSE_COOLDOWN
    elseif isLarge then
        -- En event massif : cooldown plus long pour eviter les rafales SR multi-clients.
        cooldown = (channel == "WHISPER" or channel == "BNET") and WHISPER_RESPONSE_COOLDOWN or 35
    else
        cooldown = (channel == "WHISPER" or channel == "BNET") and WHISPER_RESPONSE_COOLDOWN or CHANNEL_RESPONSE_COOLDOWN
    end
    if now - lastSyncResponse < cooldown then
        if directSR then
            QueuePendingDirectSR(senderKey, sender, payload, channel, replyToOverride)
            SchedulePendingDirectSRRetry()
        end
        return
    end
    if directSR then
        lastSRPerSender:Remember(senderKey, now)
    end
    local previousLastSyncResponse = lastSyncResponse
    lastSyncResponse = now

    local delay = 0.3 + math.random() * 1.2  -- 0.3-1.5s (avant 1-5s = latence visible pour l'adversaire)
    local bnetTarget = (channel == "BNET" and not replyToOverride) and sender or nil
    local whisperTarget = replyToOverride or (channel == "WHISPER" and sender or nil)

    -- Reserver le slot avant le jitter : sinon plusieurs SR recus pendant 0,3-1,5 s passent
    -- tous la garde et construisent/envoient des files concurrentes.
    syncResponseGeneration = syncResponseGeneration + 1
    local responseGeneration = syncResponseGeneration
    self._srEnemyFriend = enemyFriendKey
        and { generation = responseGeneration, key = enemyFriendKey } or nil
    local responseTickerStarted = false
    syncResponseInFlight = true
    -- Filet de deverrouillage : une erreur Lua imprÃ©vue dans le constructeur ne doit jamais
    -- condamner toutes les futures reponses SR de la session.
    C_Timer.After(120, function()
        if syncResponseInFlight and syncResponseGeneration == responseGeneration
            and not responseTickerStarted then
            syncResponseInFlight = false
            priv.syncResponseDeadline = 0
        end
    end)
    C_Timer.After(delay, function()
        if syncResponseGeneration ~= responseGeneration then return end
        -- Garde instance : si on est entre en BG/donjon pendant le delai, ne rien envoyer
        if Overlord.InstanceSuspended then
            if syncResponseGeneration == responseGeneration then
                syncResponseInFlight = false
                priv.syncResponseDeadline = 0
            end
            return
        end
        quarantinedMapOnly = quarantinedMapOnly or Overlord.WaitingForSync
            or (Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending())
        -- Une reponse SR territoriale reste disponible en combat, mais le snapshot
        -- tranche du classement attendra une demande ulterieure.
        if InCombatLockdown and InCombatLockdown() then
            minimalResponseOnly = true
        end
        local queue = {}
        local responseState = {
            queue = queue,
            queueIndex = 0,
            preparingLadder = false,
            preparationDeadline = 0,
            finished = false,
        }
        local srZones = CollectSrResponseZones()

        -- Zones compactes (ZA) : snapshot atomique, toutes les pages portent le meme identifiant.
        -- Les zones neutres sont explicites (N) et les reparations locales non
        -- confirmees ne sont jamais relayees comme verite reseau.
        -- 2.0.3: an answer to the requester alone leaves the map pages out when its own
        -- last presence says it holds this very map (Relay:PeerHoldsOurMap): the blind
        -- periodic catch-up asked a whole map of a neighbour every 2.5-3 min, most of the
        -- time an identical one. Everything else below (sieges, keeps and outposts, the
        -- victory journal) still goes; those are not in the digest. Only for a targeted
        -- request of the session that said that presence: a broadcast request is the
        -- login, reload or instance-exit "anyone, a map" whose gate only a whole map
        -- closes, and a request of another session comes after a /reload.
        local mapAlreadyHeld = not quarantinedMapOnly and not viaBetaBroadcast and requestSession
            and (whisperTarget or bnetTarget) and Overlord.Relay and Overlord.Relay.PeerHoldsOurMap
            and Overlord.Relay:PeerHoldsOurMap(whisperTarget or bnetTarget, requestSession)
        if mapAlreadyHeld then NoteOutdated("mapPagesHeldSkipped") end
        -- 2.3.2: the requester's front marks (BuildFrontMarks), in an answer to it alone: only
        -- the fronts whose mark differs go, as one "D" map (whole fronts, taken like a whole
        -- map for them). No front differs: no map pages (the keeps, the fight brackets and the
        -- rest still go: the other faction sees our fights only through these answers).
        local zaZones, zaScope = srZones, "G"
        local frontsAllHeld = false
        if not mapAlreadyHeld and senderFrontMarks and not quarantinedMapOnly and not viaBetaBroadcast
            and (whisperTarget or bnetTarget) then
            local subset = self:ZonesOfDifferingFronts(senderFrontMarks, senderEvidencePage, srZones)
            if subset and #subset == 0 then
                frontsAllHeld = true
                NoteOutdated("mapFrontsHeldSkipped")
            elseif subset and #subset < #srZones then
                zaZones, zaScope = subset, "D"
                NoteOutdated("mapFrontsOnly")
            end
        end
        local zaPages, zaPageCount = {}, 0
        if not mapAlreadyHeld and not frontsAllHeld then zaPages, zaPageCount = self:BuildZoneAllSnapshotPages(zaZones, zaScope) end
        if zaPageCount > 1 and whisperTarget and not quarantinedMapOnly then self:NoteServedMap(whisperTarget, zaPages) end
        for zaPageIndex = 1, zaPageCount do
            local zaPage = zaPages[zaPageIndex]
            if not quarantinedMapOnly or zaPage:match("^@Q%-") then
                table.insert(queue, { type = "ZA", data = zaPage })
            end
        end

        if not quarantinedMapOnly then
        -- La carte ZA est deja dans queue. Tout ce qui suit est du rattrapage
        -- secondaire (TV, ZS, classement, ressources, domination...). Une erreur
        -- dans un de ces modules ne doit JAMAIS annuler la reponse territoriale
        -- communautaire ni laisser syncResponseInFlight verrouille 120 secondes.
        pcall(function()
        -- Rejouer la preuve terminale apres ZA tant que la treve court. Le receveur
        -- valide donc d'abord la carte complete, puis TV peut restaurer la capitale,
        -- la treve et l'annonce ratees pendant une instance. La dedup timestamp du
        -- handler empeche tout re-pop lors des SR suivantes ou apres /reload.
        -- 2.0.2: only while its truce runs by the clock. The record stays until this
        -- client's next 30 s tick ends the truce: an answer built in between replayed a
        -- victory whose truce was over, and a late client showed it as a new one.
        -- A victory without truce (Zones.TRUCELESS_FROM) is replayed for the 15 min a
        -- truce used to last: a client that missed the live announcement (a faction whose
        -- Battle.net bridge was away, a battleground) believes it on its own map proof.
        -- Its record is filed at the first 30 s tick, so it then comes from the filed
        -- moment and the fallen capital's kept stamp (Zones GetFiledTrucelessVictory).
        local function truceSecondsOf(victoryTs)
            return Overlord.Zones and Overlord.Zones.GetVictoryCooldownSeconds
                and tonumber(Overlord.Zones:GetVictoryCooldownSeconds(victoryTs)) or 900
        end
        local TRUCELESS_REPLAY_SECONDS = 900
        local function replaySecondsOf(victoryTs)
            local truce = truceSecondsOf(victoryTs)
            return truce > 0 and truce or TRUCELESS_REPLAY_SECONDS
        end
        local replayNow = (Overlord.ServerNow and Overlord.ServerNow()) or time()
        local replayedFronts = {}
        if OverlordDB and OverlordDB.frontVictories then
            for frontId, victory in pairs(OverlordDB.frontVictories) do
                local replayTs = tonumber(victory.timestamp) or 0
                local tvPayload = replayNow - replayTs < replaySecondsOf(replayTs)
                    and self:BuildTotalVictoryReplayPayload(frontId, victory) or nil
                if tvPayload then
                    replayedFronts[frontId] = true
                    table.insert(queue, { type = "TV", data = tvPayload })
                end
            end
        end
        if OverlordDB and type(OverlordDB.frontTruceResetEpoch) == "table"
            and Overlord.Zones and Overlord.Zones.GetFiledTrucelessVictory then
            for frontId in pairs(OverlordDB.frontTruceResetEpoch) do
                local vts, winner = nil, nil
                if not replayedFronts[frontId] then vts, winner = Overlord.Zones:GetFiledTrucelessVictory(frontId) end
                if vts and replayNow >= vts and replayNow - vts < TRUCELESS_REPLAY_SECONDS then
                    local tvPayload = self:BuildTotalVictoryReplayPayload(frontId, { faction = winner, timestamp = vts })
                    if tvPayload then
                        table.insert(queue, { type = "TV", data = tvPayload })
                    end
                end
            end
        end
        -- 2.3.0: a map answer to the requester alone (login, /reload, instance exit, a neighbour
        -- with another map; not one that holds ours) carries the fresh fight brackets too, never FA.
        -- They went only in full answers, which no automatic request asks: a reloaded client saw an
        -- empty Recent activity for minutes and announced again the fights it was in.
        if self.AppendFrontActivityToSrQueue
            and (not territorialResponseOnly or (directSR and not mapAlreadyHeld)) then
            pcall(self.AppendFrontActivityToSrQueue, self, queue, directSR, territorialResponseOnly)
        end
        -- Etat live immediat : les timers/tenants ne doivent pas attendre les historiques.
        -- Une reponse territoriale reprend toutes les captures du front actif.
        -- Les six places supplementaires couvrent les vagues recentes des fronts
        -- inactifs sans refaire une reponse SR complete.
        local srZsMax = minimalResponseOnly and 6 or 99
        local activeFrontId = Overlord.Fronts and Overlord.Fronts.activeFrontId
        if minimalResponseOnly and srZsMax < 99 then
            local activePicks, otherPicks = {}, {}
            for _, zone in ipairs(srZones) do
                local payload = BuildSrZsPayload(zone)
                if payload then
                    local pick = {
                        payload = payload,
                        prio = SrInProgressFrontPriority(zone, activeFrontId),
                        ts = zone.updatedAt or 0,
                        inProgress = zone.status == "in_progress",
                    }
                    if pick.prio == 1 and pick.inProgress then
                        activePicks[#activePicks + 1] = pick
                    else
                        otherPicks[#otherPicks + 1] = pick
                    end
                end
            end
            table.sort(activePicks, function(a, b) return a.ts > b.ts end)
            table.sort(otherPicks, function(a, b)
                if a.prio ~= b.prio then return a.prio > b.prio end
                if a.inProgress ~= b.inProgress then return a.inProgress end
                return a.ts > b.ts
            end)
            for i = 1, #activePicks do
                table.insert(queue, { type = "ZS", data = activePicks[i].payload })
            end
            for i = 1, math.min(#otherPicks, srZsMax) do
                table.insert(queue, { type = "ZS", data = otherPicks[i].payload })
            end
        else
            local srZsCount = 0
            for _, zone in ipairs(srZones) do
                if srZsCount >= srZsMax then break end
                local payload = BuildSrZsPayload(zone)
                if payload then
                    table.insert(queue, { type = "ZS", data = payload })
                    srZsCount = srZsCount + 1
                end
            end
        end

        if self.AppendOutpostToSrQueue then
            -- 2.0.2: the keeps the requester holds are left out, in an answer to it alone
            -- (never one the whole group or channel hears).
            -- A malformed list is ignored (every row).
            local markSet = senderKeepMarks and (whisperTarget or bnetTarget) and self.ParseOutpostKnownMarks
                and self:ParseOutpostKnownMarks(senderKeepMarks) or nil
            local known = markSet and { set = markSet, nonce = senderEvidencePage } or nil
            pcall(self.AppendOutpostToSrQueue, self, queue, minimalResponseOnly, known)
        end
        if not minimalResponseOnly then
            if self.AppendLeaderboardOutpostToSrQueue then
                pcall(self.AppendLeaderboardOutpostToSrQueue, self, queue)
            end
            if self.AppendLeaderboardOutpostCountToSrQueue then
                pcall(self.AppendLeaderboardOutpostCountToSrQueue, self,
                    queue, senderEvidencePage, hasEvidencePage)
            end
        end
        if not territorialResponseOnly
            and Overlord.General and Overlord.General.AppendToSrQueue then
            pcall(Overlord.General.AppendToSrQueue, Overlord.General,
                queue, minimalResponseOnly)
        end

        local isLargeEvent = Overlord.Sync:IsLargeEvent()
        if fullResponseRequested and not minimalResponseOnly
            and Overlord.Leaderboard:IsCurrentCampaignBucket() then
            responseState.preparingLadder = true
            responseState.preparationDeadline = GetTime() + 120
            local accepted = self.PrepareBoundedFullSrLeaderboardQueue
                and self:PrepareBoundedFullSrLeaderboardQueue(
                    isLargeEvent, function(success, ladderPage)
                        if responseState.finished
                            or syncResponseGeneration ~= responseGeneration
                            or not syncResponseInFlight then return end
                        if success and type(ladderPage) == "table" then
                            for i = 1, #ladderPage do
                                queue[#queue + 1] = ladderPage[i]
                            end
                        end
                        responseState.preparingLadder = false
                        if responseState.responseDeadline then
                            local interval = tonumber(responseState.messageInterval) or 0.2
                            local remaining = math.max(
                                0, #queue - (tonumber(responseState.queueIndex) or 0))
                            responseState.responseDeadline = math.max(
                                responseState.responseDeadline,
                                GetTime() + math.max(20, remaining * interval * 3))
                            priv.syncResponseDeadline = responseState.responseDeadline
                        end
                    end)
            if accepted ~= true then responseState.preparingLadder = false end
        end
        -- Treve post-victoire par front : les late joiners doivent recevoir chaque front en jeu
        if OverlordDB and OverlordDB.frontVictories then
            for frontId, victory in pairs(OverlordDB.frontVictories) do
                local vts = tonumber(victory.timestamp) or 0
                local vf = victory.faction
                local vfCode = (vf == "Alliance") and "A" or (vf == "Horde") and "H" or ""
                if vts > 0 and vfCode ~= "" and not IsStaleCampaignTimestamp(vts)
                    and replayNow - vts < truceSecondsOf(vts) then
                    table.insert(queue, { type = "VT", data = tostring(vts) .. ":" .. frontId })
                    table.insert(queue, { type = "VF", data = vts .. ":" .. vfCode .. ":" .. frontId })
                end
            end
        end
        -- 2.0.2: no truce-end row (FR) any more. An answer carried one per front that had
        -- a truce since the weekly reset (all seven on a reset evening), sent with the
        -- priority of a capture end. The map above already carries the conquest as the
        -- truce end left it (every point at the epoch, the fallen capital one second
        -- later): a late client reads it there, with or without the row.

        -- Barre de domination v2 (plus de DX) : la barre = victoires de front.
        -- Le journal VB est rejoue ici pour que les late joiners / reloads convergent.
        if self.AppendVictoryBonusToSrQueue and not bnetTarget then
            self:AppendVictoryBonusToSrQueue(
                queue, minimalResponseOnly, directSR)
        end
        local enemyFriend = self._srEnemyFriend
        if enemyFriend and enemyFriend.generation == responseGeneration
            and self.AppendOwnFactionVictoriesForEnemyFriend then
            -- A full direct response already replays the whole journal.
            self:AppendOwnFactionVictoriesForEnemyFriend(queue, enemyFriend.key,
                directSR and not minimalResponseOnly)
        end

        -- Stocks de mines (MS) : utile aux late joiners qui voient 100/100 partout sinon.
        if not minimalResponseOnly then
        local res = Overlord.Ressources
        if res and res.GetMineStock and res.GetMineStockMax and Overlord.MineDatabase then
            local stockMax = res:GetMineStockMax()
            for _, mine in ipairs(Overlord.MineDatabase) do
                local s = res:GetMineStock(mine.id)
                if s < stockMax then
                    table.insert(queue, { type = "MS", data = mine.id .. ":" .. s })
                end
            end
        end
        end
        end) -- extras SR secondaires proteges ; ZA reste toujours envoyable
        end -- not quarantinedMapOnly

        if #queue == 0 and not responseState.preparingLadder then
            -- Ne pas consommer 5-30 s de cooldown quand aucune photo territoriale
            -- n'a pu etre construite. Le prochain burst pourra reessayer aussitot.
            if syncResponseGeneration == responseGeneration then
                syncResponseInFlight = false
                priv.syncResponseDeadline = 0
                if lastSyncResponse == now then
                    lastSyncResponse = previousLastSyncResponse
                end
                if directSR and lastSRPerSender:Get(senderKey) == now then
                    lastSRPerSender:RemoveKey(senderKey)
                end
            end
            if next(priv.pendingDirectSR) then SchedulePendingDirectSRRetry() end
            return
        end

        -- Envoi echelonne via ticker unique (evite N closures par reponse SR)
        local msgInterval = 0.2
        if Overlord.Sync:IsLargeEvent() then
            msgInterval = minimalResponseOnly and 0.5 or 0.45
        end
        local consecutiveSendFailures = 0
        local projectedRows = #queue + (responseState.preparingLadder and 100 or 0)
        local projectedZaPages = 0
        for _, queued in ipairs(queue) do
            if queued.type == "ZA" then projectedZaPages = projectedZaPages + 1 end
        end
        responseState.messageInterval = msgInterval
        -- A paged map response shares 300 B/s with ranking on a busy relay.
        -- A four-hop ZA page and alternating ranking page can each occupy three
        -- BF fragments, about six seconds together at that rate. Keep the source
        -- ticker alive while its two protected map slots apply backpressure.
        responseState.responseDeadline = GetTime() + math.max(
            responseState.preparingLadder and 150 or 20,
            projectedRows * msgInterval * 3,
            20 + projectedZaPages * 6)
        priv.syncResponseDeadline = responseState.responseDeadline
        -- Les SR directes deja en attente ont ete recues avant que la taille exacte
        -- de cette reponse soit connue. Leur TTL doit suivre le deadline reel de la
        -- file en vol, sinon une seconde demande expire pendant un dump LK/LR/LC long.
        for _, pending in pairs(priv.pendingDirectSR) do
            pending.expiresAt = math.max(
                tonumber(pending.expiresAt) or 0,
                responseState.responseDeadline + 30)
        end
        local ticker
        responseTickerStarted = true
        -- Une file SR pleine peut legitiment depasser 120 s. Le watchdog constructeur
        -- ci-dessus ne doit jamais liberer son slot au milieu puis laisser une nouvelle
        -- generation annuler le tail LK/LR/LC. Ce second filet expire seulement apres le
        -- deadline dynamique du ticker.
        C_Timer.After(math.max(180, projectedRows * msgInterval * 4 + 130,
            responseState.responseDeadline - GetTime() + 30), function()
            if syncResponseInFlight and syncResponseGeneration == responseGeneration then
                responseState.finished = true
                responseState.queue = nil -- nothing reads it once finished: freed now, not after 180 s
                syncResponseInFlight = false
                priv.syncResponseDeadline = 0
            end
        end)
        ticker = C_Timer.NewTicker(msgInterval, function()
            if syncResponseGeneration ~= responseGeneration then
                ticker:Cancel()
                responseState.finished = true
                responseState.queue = nil -- nothing reads it once finished: freed now, not after 180 s
                return
            end
            local tickNow = GetTime()
            if Overlord.InstanceSuspended
                or tickNow > (tonumber(responseState.responseDeadline) or 0) then
                ticker:Cancel()
                responseState.finished = true
                responseState.queue = nil -- nothing reads it once finished: freed now, not after 180 s
                if syncResponseGeneration == responseGeneration then
                    syncResponseInFlight = false
                    priv.syncResponseDeadline = 0
                end
                if next(priv.pendingDirectSR) then SchedulePendingDirectSRRetry() end
                return
            end
            local item, finished = Overlord.Sync:NextPreparedSrResponseItem(
                responseState, tickNow)
            if finished then
                ticker:Cancel()
                responseState.finished = true
                responseState.queue = nil -- nothing reads it once finished: freed now, not after 180 s
                if syncResponseGeneration == responseGeneration then
                    syncResponseInFlight = false
                    priv.syncResponseDeadline = 0
                end
                if next(priv.pendingDirectSR) then SchedulePendingDirectSRRetry() end
                return
            end
            -- File territoriale deja vide, snapshot encore en construction :
            -- ce tick n'avance pas l'index et le suivant reprendra le meme slot.
            if not item then return end
            if whisperTarget then
                local relayStats = Overlord.Relay and Overlord.Relay.stats
                local refusedBefore = relayStats and relayStats.localRowsRefused or 0
                if Overlord.Sync:SendWhisper(item.type, item.data, whisperTarget) ~= true then
                    -- A bounded beta relay can apply backpressure. Keep this row
                    -- until accepted (or the response watchdog expires). 2.2.2: a plain
                    -- whisper the game refuses (not a relay peer) is offered 10 times at most,
                    -- like the group and channel rows (each refusal stops our whisper chain).
                    local peer = Overlord.Relay and Overlord.Relay.IsPeer and Overlord.Relay:IsPeer(whisperTarget)
                    if not peer then consecutiveSendFailures = consecutiveSendFailures + 1 end
                    if peer or consecutiveSendFailures < 10 then
                        responseState.queueIndex = math.max(
                            0, (tonumber(responseState.queueIndex) or 1) - 1)
                    end
                    -- 2.0.2: refusals of this row by the relay queue. They only become
                    -- "offered again" (not a loss) once the row is accepted.
                    responseState.rowRefusals = (responseState.rowRefusals or 0)
                        + ((relayStats and relayStats.localRowsRefused or 0) - refusedBefore)
                else
                    consecutiveSendFailures = 0
                    if (responseState.rowRefusals or 0) > 0 then
                        if Overlord.Relay and Overlord.Relay.NoteOfferedAgain then
                            Overlord.Relay:NoteOfferedAgain(responseState.rowRefusals)
                        end
                        responseState.rowRefusals = 0
                    end
                end
            elseif bnetTarget then
                Overlord.Sync:SendToBNet(bnetTarget, item.type, item.data)
            elseif channel == "RAID" or channel == "PARTY" then
                -- (A row the game refuses is offered again, as on the channel: a map answer
                -- with a hole in it is thrown away whole.)
                if Overlord.Sync:Send(item.type, item.data) == false then
                    consecutiveSendFailures = consecutiveSendFailures + 1
                    if consecutiveSendFailures < 10 then
                        responseState.queueIndex = math.max(
                            0, (tonumber(responseState.queueIndex) or 1) - 1)
                    end
                else
                    consecutiveSendFailures = 0
                end
            else
                local cid = Overlord.Sync:GetChannelId()
                if cid and not Overlord.Sync:SendToChannel(
                    item.type, item.data, item.critical == true) then
                    consecutiveSendFailures = consecutiveSendFailures + 1
                    if consecutiveSendFailures < 10 then
                        responseState.queueIndex = math.max(
                            0, (tonumber(responseState.queueIndex) or 1) - 1)
                    end
                else
                    consecutiveSendFailures = 0
                end
            end
        end)
    end)
end

-- Empeche d'appliquer des ZS captured allie d'une ancienne campagne (timestamps tres vieux).

-- Cache unique du roster pour les validations Sync/GK et les scans de proximite. Avant,
-- trois helpers rescannaient jusqu'a 40 units pour CHAQUE membre de communaute cible.
local cachedGroupNames = {}
local cachedGroupGuilds = {}
local cachedGroupUnits = {}
local cachedGroupStamp = -10

local function GetGroupMemberNames()
    local now = GetTime()
    -- 2.6.0: 10 s (was 2). The roster changes on GROUP_ROSTER_UPDATE, which resets the stamp
    -- (OnGroupChanged); another group size rebuilds too (events missed in an instance), and a
    -- member whose name or faction is not readable yet (after a loading screen) keeps 2 s.
    local size = GetNumGroupMembers and GetNumGroupMembers() or 0
    if now - cachedGroupStamp < (priv.groupNamesTtl or 2) and size == priv.groupNamesSize then
        return cachedGroupNames
    end
    cachedGroupStamp, priv.groupNamesSize, priv.groupNamesTtl = now, size, 10
    wipe(cachedGroupNames)
    wipe(cachedGroupGuilds)
    wipe(cachedGroupUnits)
    if not IsInGroup() then return cachedGroupNames end
    local prefix, count = IsInRaid() and "raid" or "party", IsInRaid() and 40 or 4
    for i = 1, count do
        local unit = prefix .. i
        if UnitExists(unit) then
            local raw = Overlord:SafeGetUnitName(unit, true)
            if not raw or raw == "" or raw == UNKNOWNOBJECT then priv.groupNamesTtl = 2 end
            local full = Overlord.Sync.CanonicalForeverName
                and Overlord.Sync:CanonicalForeverName(raw) or nil
            if full and full ~= "" then
                local faction = UnitFactionGroup(unit)
                if not faction then priv.groupNamesTtl = 2 end
                cachedGroupNames[full] = faction or true
                cachedGroupUnits[full:lower()] = unit
                local key = Overlord.Sync.GetCaptureContributorDedupKey
                    and Overlord.Sync:GetCaptureContributorDedupKey(full) or full:lower()
                if key and key ~= "" then
                    key = key:lower()
                    cachedGroupNames[key] = faction or true
                    cachedGroupUnits[key] = unit
                end
            end
        end
    end
    local selfFull = Overlord:SafeGetUnitName("player", true)
    if selfFull and selfFull ~= "" then
        local faction = UnitFactionGroup("player")
        cachedGroupNames[selfFull] = faction or true
        cachedGroupUnits[selfFull:lower()] = "player"
        local selfKey = Overlord.Sync.GetCaptureContributorDedupKey
            and Overlord.Sync:GetCaptureContributorDedupKey(selfFull) or selfFull:lower()
        if selfKey and selfKey ~= "" then
            selfKey = selfKey:lower()
            cachedGroupNames[selfKey] = faction or true
            cachedGroupUnits[selfKey] = "player"
        end
    end
    return cachedGroupNames
end

-- In our group, whether he earns its trust or not (a player passing by for our layer does not).
function Overlord.Sync:IsGroupMember(sender)
    if not sender or sender == "" or not IsInGroup() then return false end
    local want = (self.GetCaptureContributorDedupKey and self:GetCaptureContributorDedupKey(sender)) or sender:lower()
    return want ~= nil and want ~= "" and GetGroupMemberNames()[want:lower()] ~= nil
end

-- True si sender (format Name-Realm addon) est dans notre groupe / raid, et merite sa confiance.
local function SyncSenderIsInOurGroup(sender)
    if not sender or sender == "" or not IsInGroup() then return false end
    -- Une origine relayee est un nom ecrit par la passerelle : elle n'est jamais le
    -- membre du groupe qu'elle nomme. Les copies de groupe honnetes arrivent en
    -- RAID/PARTY a 0 saut et ne sont pas concernees.
    if Overlord.Sync.IsUnauthenticatedRelayOrigin and Overlord.Sync:IsUnauthenticatedRelayOrigin(sender) then
        return false
    end
    local want = (Overlord.Sync.GetCaptureContributorDedupKey
        and Overlord.Sync:GetCaptureContributorDedupKey(sender)) or sender:lower()
    if not want or want == "" then return false end
    if GetGroupMemberNames()[want:lower()] == nil then return false end
    -- 2.5.0: a player grouped with us only for a layer change (LayerGate IsPasser) earns no
    -- group trust.
    local jumper = Overlord.LayerJumper
    if jumper and jumper.IsHopPartner and jumper:IsHopPartner(sender) then return false end
    return true
end

function Overlord.Sync:SenderIsInOurGroup(sender)
    return SyncSenderIsInOurGroup(sender)
end

-- Resout le pool d'un paquet territorial recu par un groupe explicite :
-- CHANNEL/WHISPER restent strictement locaux ; seul un vrai membre PARTY/RAID
-- peut faire adopter un etat europeen voisin par le pool local, comme C/ZS/ZA.
function Overlord.Sync:ResolveDirectGroupTerritorialPool(remotePool, sender, sourceChannel)
    local function normalize(pool)
        if type(pool) ~= "string" then return "" end
        pool = pool:lower():match("^%s*([a-z]+)%s*$") or ""
        if pool == "global" or pool == "na" or pool == "us" or pool == "eu"
            or pool == "fr" or pool == "de" then return "global" end
        -- 1.4.0: one campaign per Forever ruleset (RealmPools.lua).
        if Overlord.RealmPools and Overlord.RealmPools.RULESET_POOLS
            and Overlord.RealmPools.RULESET_POOLS[pool] then return pool end
        return ""
    end
    local localPool = Overlord.GetCurrentSavedVarsPool
        and normalize(Overlord:GetCurrentSavedVarsPool()) or ""
    remotePool = normalize(remotePool)
    if localPool == "" or remotePool == "" then return nil end
    if remotePool == localPool then return localPool end
    return nil
end

function Overlord.Sync:GetGroupMemberFaction(sender)
    if not sender or sender == "" or not IsInGroup() then return nil end
    local key = self.GetCaptureContributorDedupKey
        and self:GetCaptureContributorDedupKey(sender) or sender:lower()
    local value = key and GetGroupMemberNames()[key:lower()] or nil
    return type(value) == "string" and value or nil
end
-- 2.12.1: does our group hold a player of the other faction, and how many mates play it? (Asked for
-- every capture heard: kept 5 s.)
local enemyMateSeen = { at = -1000, count = 0 }
function Overlord.Sync:GroupHoldsEnemy()
    if not IsInGroup() then return false, 0 end
    local now = GetTime()
    if now - enemyMateSeen.at >= 5 then
        GetGroupMemberNames()
        enemyMateSeen.at, enemyMateSeen.count = now, 0
        -- (By unit: the names table holds each mate under two spellings.)
        local seen = {}
        for name, unit in pairs(cachedGroupUnits) do
            local side = cachedGroupNames[name]
            if not seen[unit] and (side == "Alliance" or side == "Horde") and side ~= Overlord.PlayerFaction then
                seen[unit] = true
                enemyMateSeen.count = enemyMateSeen.count + 1
            end
        end
    end
    return enemyMateSeen.count > 0, enemyMateSeen.count
end


function Overlord.Sync:IsNearbyAddonSender(sender)
    if not sender or sender == "" then return false end
    local key = tostring(sender):lower()
    if self.GetCaptureContributorDedupKey then
        local dedupKey = self:GetCaptureContributorDedupKey(sender)
        if dedupKey and dedupKey ~= "" then key = dedupKey:lower() end
    end
    return nearbyAddonTimestamps:Get(key, GetTime()) ~= nil
end

-- Temoins temporels des captures solo. La selection ne tourne qu'une fois par
-- vague et reutilise exclusivement le cache deja alimente par la sync. Le top 5
-- est calcule en O(N * 5), sans tri complet ni lecture pilotee par le wire.
Overlord.Sync.CAPTURE_NETWORK_WITNESS_TARGETS = 5
-- On sonde jusqu'a cinq clients pour absorber les absents, puis on ne gele que
-- trois repondants. Dans un anneau de 2-3, toute paire de temoins est voisine :
-- les deux preuves finales requises peuvent donc toujours se croiser.
Overlord.Sync.CAPTURE_NETWORK_WITNESS_ROUTE_MAX = 3
Overlord.Sync.CAPTURE_NETWORK_WITNESS_HEARTBEAT = 15
Overlord.Sync.CAPTURE_NETWORK_WITNESS_CACHE_MAX_AGE = 600
Overlord.Sync.CAPTURE_NETWORK_ROUTE_TTL = 720

function Overlord.Sync:GetCaptureNetworkWitnessIdentityKey(name)
    if type(name) ~= "string" or name == "" then return nil end
    local key = self.GetSecuritySenderKey and self:GetSecuritySenderKey(name)
        or (self.GetCaptureContributorDedupKey
            and self:GetCaptureContributorDedupKey(name))
    return key and tostring(key):lower() or nil
end

-- Graine invariante pendant toute la vague : ni le timestamp final ni le requis
-- (qui peut passer de 120 a 180) n'y figurent.
function Overlord.Sync:BuildCaptureNetworkWitnessSeed(
    zoneId, owner, originName, waveId, originGuid)
    local ownerCode = owner == "Alliance" and "A"
        or (owner == "Horde" and "H" or owner)
    local originKey = self:GetCaptureNetworkWitnessIdentityKey(originName)
    local _, _, epoch = GetCurrentSyncCampaignStartAndId()
    if type(zoneId) ~= "string" or zoneId == "" or #zoneId > 80
        or (ownerCode ~= "A" and ownerCode ~= "H") or not originKey
        or type(waveId) ~= "string" or waveId == "" or #waveId > 48
        or not waveId:match("^[%w_-]+$")
        or type(originGuid) ~= "string" or originGuid == "" or #originGuid > 80
        or not originGuid:match("^[%w-]+$") or (tonumber(epoch) or 0) <= 0 then
        return nil
    end
    return table.concat({
        tostring(math.floor(epoch)), zoneId, ownerCode, originKey, waveId, originGuid,
    }, "|")
end

-- Double empreinte 31-bit : compacte sur le wire, stable en Lua 5.1 et sans
-- allocation/bitop externe. Ce n'est pas une signature ; l'identite vient du
-- transport WHISPER et de l'accuse croise entre temoins.
function Overlord.Sync:BuildCaptureNetworkToken(input)
    if type(input) ~= "string" or input == "" then return nil end
    local h1, h2 = 5381, 52711
    for i = 1, #input do
        local b = string.byte(input, i) or 0
        h1 = (h1 * 33 + b) % 2147483647
        h2 = (h2 * 65599 + b + i) % 2147483629
    end
    return string.format("%08x%08x", h1, h2)
end

function Overlord.Sync:GetCaptureNetworkLeaderboardBaseline(originName)
    local leaderboard = Overlord.Leaderboard
    if not leaderboard or type(originName) ~= "string" or originName == "" then return nil end
    local total = leaderboard.GetMaxCapturesForDedupName
        and leaderboard:GetMaxCapturesForDedupName(originName)
        or tonumber(leaderboard.captureCount and leaderboard.captureCount[originName]) or 0
    total = tonumber(total)
    local ceiling = tonumber(Overlord.PLAUSIBLE_SYNC_CAPTURE_CEILING) or 500
    if not total or total < 0 or total ~= math.floor(total)
        or total + 1 >= ceiling then return nil end
    return math.floor(total)
end

function Overlord.Sync:BuildCaptureNetworkRouteToken(seed, targets, baseline)
    baseline = tonumber(baseline)
    local ceiling = tonumber(Overlord.PLAUSIBLE_SYNC_CAPTURE_CEILING) or 500
    if type(seed) ~= "string" or type(targets) ~= "table"
        or not baseline or baseline < 0 or baseline ~= math.floor(baseline)
        or baseline + 1 >= ceiling then return nil end
    local parts = { "R", seed, "B" .. tostring(math.floor(baseline)) }
    for i = 1, #targets do
        local value = type(targets[i]) == "table" and targets[i].key or targets[i]
        local key = self:GetCaptureNetworkWitnessIdentityKey(value)
        if not key then return nil end
        parts[#parts + 1] = key
    end
    if #parts < 5 then return nil end
    return self:BuildCaptureNetworkToken(table.concat(parts, "|"))
end

-- Le cache ne sert qu'a constituer un pool de cinq sondes cote origine. Les
-- receveurs ne recalculent jamais cette liste : ils valident ensuite un engagement
-- prive, ce qui tolere leurs snapshots communautaires differents.
function Overlord.Sync:GetCaptureNetworkWitnessTopCandidates(seed, originName)
    -- Sans roster de club il n'y a pas de pool de temoins stable : aucune sonde Q.
    -- (Les champs W/Q des ZS recus restent valides et verifies.)
    if not seed then return {} end
    local online = nil
    if not online then return {} end
    local originKey = self:GetCaptureNetworkWitnessIdentityKey(originName)
    if not originKey then return {} end
    -- Le pool reste stable pour ce capteur pendant la campagne. Le waveId garde
    -- les preuves uniques, mais ne doit pas faire tourner les deux replicas qui
    -- possedent deja son total cumulatif n.
    local campaignEpoch = tostring(seed):match("^([^|]+)|")
    if not campaignEpoch then return {} end
    local rankingSeed = campaignEpoch .. "|" .. originKey
    local limit = self.CAPTURE_NETWORK_WITNESS_TARGETS or 5
    local top, seen = {}, {}
    local function consider(name)
        if type(name) ~= "string" or name == ""
            or not self:HasCompleteContributorIdentity(name)
            or not self.IsValidWhisperTarget or not self:IsValidWhisperTarget(name) then return end
        local key = self:GetCaptureNetworkWitnessIdentityKey(name)
        if not key or key == originKey or seen[key] then return end
        seen[key] = true
        local input = rankingSeed .. "|" .. key
        local score = 0
        for i = 1, #input do
            score = (score * 33 + (string.byte(input, i) or 0)) % 2147483647
        end
        local row = { name = name, key = key, score = score }
        local insertAt = #top + 1
        for i = 1, #top do
            if score < top[i].score or (score == top[i].score and key < top[i].key) then
                insertAt = i
                break
            end
        end
        table.insert(top, insertAt, row)
        if #top > limit then table.remove(top) end
    end
    for i = 1, #online do consider(online[i]) end
    return top
end

function Overlord.Sync:PruneCaptureNetworkRows(rows, now, maxRows)
    if type(rows) ~= "table" then return end
    local count, oldestKey, oldestAt = 0, nil, nil
    for key, row in pairs(rows) do
        local expiry = tonumber(type(row) == "table" and row.expiresAt or row) or 0
        if expiry <= now then
            rows[key] = nil
        else
            count = count + 1
            local created = tonumber(type(row) == "table" and row.createdAt) or expiry
            if not oldestAt or created < oldestAt then oldestKey, oldestAt = key, created end
        end
    end
    if count >= (maxRows or 128) and oldestKey then rows[oldestKey] = nil end
end

-- La route privee peut remplacer un lookup de faction devenu froid pendant les
-- W suivants uniquement parce que chaque temoin a verifie la faction au Q.
-- Cache-only : une sonde hostile ne doit jamais declencher de scan synchrone.
function Overlord.Sync:CaptureNetworkProbeFactionVerified(originName, owner)
    if owner ~= "Alliance" and owner ~= "Horde" then return false end
    if self.IsObservedPlayerFaction
        and self:IsObservedPlayerFaction(originName, owner) then return true end
    local bnetFaction = self.GetResolvedBNetPlayerFaction
        and self:GetResolvedBNetPlayerFaction(originName) or nil
    if bnetFaction then return bnetFaction == owner end
    return false
end

-- Une sonde Q ne cree aucune preuve. Elle confirme seulement que la cible est
-- joignable sous une vraie identite WoW avant que l'origine ne gele sa route.
function Overlord.Sync:OnReceiveCaptureNetworkProbe(
    probeId, zoneId, owner, originName, waveId, originGuid,
    holdTime, holdRequirement, captureBaseline, sender, sourceChannel)
    local baseline = tonumber(captureBaseline)
    local ceiling = tonumber(Overlord.PLAUSIBLE_SYNC_CAPTURE_CEILING) or 500
    if (sourceChannel ~= "WHISPER" and not (sourceChannel == "BETA" and Overlord.Relay and Overlord.Relay:IsTargetedDispatch())) or type(probeId) ~= "string"
        or not probeId:match("^[0-9a-f]+$") or #probeId > 24
        or (tonumber(holdTime) or 0) > 10
        or not baseline or baseline < 0 or baseline ~= math.floor(baseline)
        or baseline + 1 >= ceiling
        or type(originGuid) ~= "string"
        or not originGuid:match("^Player%-%d+%-%w+$")
        or not self.CaptureContributorMatchesSender
        or not self:CaptureContributorMatchesSender(originName, sender)
        or not self:CaptureNetworkProbeFactionVerified(originName, owner) then return false end
    local seed = self:BuildCaptureNetworkWitnessSeed(
        zoneId, owner, originName, waveId, originGuid)
    if not seed or self:BuildCaptureNetworkToken(
        "P|" .. seed .. "|B" .. tostring(math.floor(baseline))) ~= probeId then return false end
    local zone = Overlord.Zones and Overlord.Zones:GetZone(zoneId)
        or (Overlord.Fronts and select(1, Overlord.Fronts:GetZone(zoneId)))
    local required = Overlord.CaptureLease and Overlord.CaptureLease.NormalizeCaptureRequirement
        and Overlord.CaptureLease:NormalizeCaptureRequirement(zone, owner, holdRequirement) or nil
    if not required or self:GetCaptureNetworkLeaderboardBaseline(originName) ~= baseline then
        return false
    end

    local originKey = self:GetCaptureNetworkWitnessIdentityKey(originName)
    if not originKey then return false end
    -- Le classement est filtre par faction. La meme verification cache-only
    -- qui autorise la sonde suffit a materialiser cette metadata ; sinon le
    -- point pouvait etre stocke puis rester invisible dans les deux colonnes.
    if Overlord.Leaderboard and Overlord.Leaderboard.SetPlayerFaction then
        Overlord.Leaderboard:SetPlayerFaction(originName, owner)
    end
    self._captureNetworkWitnessProbes = self._captureNetworkWitnessProbes or {}
    local now = GetTime()
    self:PruneCaptureNetworkRows(self._captureNetworkWitnessProbes, now, 128)
    local key = originKey .. "\31" .. waveId .. "\31" .. probeId
    local previous = self._captureNetworkWitnessProbes[key]
    self._captureNetworkProbeReplyLast = self._captureNetworkProbeReplyLast or {}
    local lastReply = self._captureNetworkProbeReplyLast[originKey] or 0
    if not previous and lastReply > 0 and now - lastReply < 2 then return false end
    if not previous then self._captureNetworkProbeReplyLast[originKey] = now end
    self._captureNetworkWitnessProbes[key] = previous or {
        createdAt = now, seed = seed, probeId = probeId, waveId = waveId,
        originKey = originKey, originName = originName, baseline = baseline,
    }
    local row = self._captureNetworkWitnessProbes[key]
    if row.baseline ~= baseline then return false end
    row.expiresAt = now + 18
    -- Les deux Q d'un meme round ne doivent produire qu'une paire de NR. En
    -- revanche, le second round (+2,2 s) doit pouvoir reparer deux NR perdus.
    local lastQueued = tonumber(row.lastReplyQueuedAt) or -math.huge
    if now - lastQueued < 1.8 or (tonumber(row.replyRounds) or 0) >= 2 then
        return true
    end
    row.lastReplyQueuedAt = now
    row.replyRounds = (tonumber(row.replyRounds) or 0) + 1
    local reply = probeId .. ":" .. waveId
    for attempt = 1, 2 do
        local delay = (attempt - 1) * 1.0
        if C_Timer and C_Timer.After then
            C_Timer.After(delay, function()
                if Overlord.Sync and not Overlord.InstanceSuspended and not IsInInstance() then
                    Overlord.Sync:SendWhisper("NR", reply, sender)
                end
            end)
        else
            self:SendWhisper("NR", reply, sender)
        end
    end
    return true
end

function Overlord.Sync:OnReceiveCaptureNetworkProbeReply(payload, sender, sourceChannel)
    if (sourceChannel ~= "WHISPER" and not (sourceChannel == "BETA" and Overlord.Relay and Overlord.Relay:IsTargetedDispatch())) or type(payload) ~= "string" or #payload > 80 then return end
    local probeId, waveId = strsplit(":", payload)
    if not probeId or not probeId:match("^[0-9a-f]+$")
        or not waveId or not waveId:match("^[%w_-]+$") then return end
    local senderKey = self:GetCaptureNetworkWitnessIdentityKey(sender)
    if not senderKey then return end
    local now = GetTime()
    for _, route in pairs(self._captureNetworkWitnessRoutes or {}) do
        if not route.frozen and route.probeId == probeId and route.waveId == waveId
            and now <= (tonumber(route.expiresAt) or 0)
            and route.candidateByKey and route.candidateByKey[senderKey] then
            route.acknowledgements[senderKey] = true
            return
        end
    end
end

function Overlord.Sync:BuildCaptureNetworkWitnessRoute(
    zoneId, owner, originName, waveId, originGuid)
    local seed = self:BuildCaptureNetworkWitnessSeed(
        zoneId, owner, originName, waveId, originGuid)
    local baseline = self:GetCaptureNetworkLeaderboardBaseline(originName)
    if not seed or baseline == nil then return nil end
    self._captureNetworkWitnessRoutes = self._captureNetworkWitnessRoutes or {}
    local now = GetTime()
    for id, route in pairs(self._captureNetworkWitnessRoutes) do
        if now > (tonumber(route and route.expiresAt) or 0) then
            self._captureNetworkWitnessRoutes[id] = nil
        end
    end
    local candidates = self:GetCaptureNetworkWitnessTopCandidates(seed, originName)
    -- Apres /reload, le cache communaute peut ne pas etre encore prime. Ne pas
    -- attacher une route vide ni bruler ses deux rounds : un tick d'ouverture
    -- suivant pourra la construire des que le cache periodique est disponible.
    if #candidates < 2 then return nil end
    local byKey = {}
    for i = 1, #candidates do byKey[candidates[i].key] = candidates[i] end
    local route = {
        zoneId = zoneId, waveId = waveId, seed = seed, originGuid = originGuid,
        originKey = self:GetCaptureNetworkWitnessIdentityKey(originName),
        baseline = baseline,
        candidates = candidates, candidateByKey = byKey,
        acknowledgements = {}, targets = {}, targetKeys = {},
        probeId = self:BuildCaptureNetworkToken(
            "P|" .. seed .. "|B" .. tostring(baseline)),
        probeRounds = 0, frozen = false, createdAt = now,
        expiresAt = now + (self.CAPTURE_NETWORK_ROUTE_TTL or 720),
    }
    self._captureNetworkWitnessRoutes[zoneId] = route
    return route
end

function Overlord.Sync:SendCaptureNetworkProbePackets(route, payload, openingContext)
    if not route or route.frozen or not route.probeId or type(payload) ~= "string" then return 0 end
    if #(route.candidates or {}) < 2 then return 0 end
    route.openingPayload = route.openingPayload or payload
    route.openingContext = route.openingContext or openingContext
    local marked = route.openingPayload .. ":Q" .. route.probeId
        .. ":" .. tostring(route.baseline)
    marked = self:WithFrontMark(route.zoneId, marked)
    if not marked then return 0 end
    local now = GetTime()
    route.probeRounds = (tonumber(route.probeRounds) or 0) + 1
    local probeRound = route.probeRounds
    route.commitAt = now + 2.2
    route.lastProbeAt = now
    local queued = 0
    for attempt = 1, 2 do
        for i = 1, #(route.candidates or {}) do
            local target = route.candidates[i].name
            local delay = (attempt - 1) * 1.0 + (i - 1) * 0.12
            if C_Timer and C_Timer.After then
                C_Timer.After(delay, function()
                    if Overlord.Sync and not Overlord.InstanceSuspended and not IsInInstance() then
                        Overlord.Sync:SendWhisper("ZS", marked, target)
                    end
                end)
            else
                self:SendWhisper("ZS", marked, target)
            end
            queued = queued + 1
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(2.25, function()
            local sync = Overlord.Sync
            local current = sync and sync._captureNetworkWitnessRoutes
                and sync._captureNetworkWitnessRoutes[route.zoneId] or nil
            if not sync or current ~= route or route.frozen
                or tonumber(route.probeRounds) ~= probeRound
                or Overlord.InstanceSuspended or IsInInstance() then return end
            if sync:FinalizeCaptureNetworkWitnessRoute(route) then
                route.justCommittedAt = GetTime()
                sync:SendCaptureNetworkRouteCommits(route)
                local context = route.openingContext
                local openingPayload = route.openingPayload
                route.openingContext, route.openingPayload = nil, nil
                if context and openingPayload then
                    sync:SendCaptureNetworkWitnessHeartbeat(
                        context.zone, openingPayload, context.status, context.holdTime,
                        context.waveId, context.holdRequirement, context.owner,
                        context.originName, context.originGuid)
                end
            elseif probeRound < 2 then
                sync:SendCaptureNetworkProbePackets(
                    route, route.openingPayload, route.openingContext)
            else
                route.openingContext, route.openingPayload = nil, nil
            end
        end)
    end
    return queued
end

function Overlord.Sync:FinalizeCaptureNetworkWitnessRoute(route)
    if not route or route.frozen then return route and route.frozen or false end
    local targets, keys = {}, {}
    local routeLimit = math.max(2, math.min(
        tonumber(self.CAPTURE_NETWORK_WITNESS_ROUTE_MAX) or 3, 3))
    for i = 1, #(route.candidates or {}) do
        local row = route.candidates[i]
        if #targets < routeLimit and route.acknowledgements
            and route.acknowledgements[row.key] then
            targets[#targets + 1] = row.name
            keys[#keys + 1] = row.key
        end
    end
    if #targets < 2 then return false end
    route.targets, route.targetKeys = targets, keys
    route.routeId = self:BuildCaptureNetworkRouteToken(
        route.seed, keys, route.baseline)
    if not route.routeId then return false end
    route.frozen = true
    route.lastSentAt = nil
    route.expiresAt = GetTime() + (self.CAPTURE_NETWORK_ROUTE_TTL or 720)
    if Overlord.MarkDirty then Overlord:MarkDirty() end
    return true
end

function Overlord.Sync:SendCaptureNetworkRouteCommits(route)
    if not route or not route.frozen or not route.routeId or route.commitsQueued then return 0 end
    route.commitsQueued = true
    local queued, size = 0, #(route.targets or {})
    for attempt = 1, 2 do
        for i = 1, size do
            local predecessor = route.targets[((i - 2) % size) + 1]
            local successor = route.targets[(i % size) + 1]
            local commit = table.concat({
                route.probeId, route.routeId, route.waveId, tostring(i), tostring(size),
                tostring(route.baseline), predecessor, successor,
            }, ":")
            if #commit <= 240 then
                local target = route.targets[i]
                local delay = (attempt - 1) * 1.0 + (i - 1) * 0.12
                if C_Timer and C_Timer.After then
                    C_Timer.After(delay, function()
                        if Overlord.Sync and not Overlord.InstanceSuspended and not IsInInstance() then
                            Overlord.Sync:SendWhisper("NC", commit, target)
                        end
                    end)
                else
                    self:SendWhisper("NC", commit, target)
                end
                queued = queued + 1
            end
        end
    end
    return queued
end

function Overlord.Sync:ActivateCaptureNetworkRouteCommit(row)
    if not row or row.active then return false end
    row.active = true
    row.expiresAt = GetTime() + (self.CAPTURE_NETWORK_ROUTE_TTL or 720)
    local bufferedPayload, bufferedSender = row.bufferedPayload, row.bufferedSender
    row.bufferedPayload, row.bufferedSender = nil, nil
    if bufferedPayload and bufferedSender then
        local function replay()
            if Overlord.Sync and not Overlord.InstanceSuspended then
                -- Buffered after its front mark was checked and taken off: it gets ours back.
                Overlord.Sync:OnReceiveZoneState(Overlord.Sync:WithFrontMark(
                    bufferedPayload:match("^([^:]+)"), bufferedPayload), bufferedSender, "WHISPER")
            end
        end
        if C_Timer and C_Timer.After then C_Timer.After(0, replay) else replay() end
    end
    return true
end

function Overlord.Sync:OnReceiveCaptureNetworkRouteCommit(payload, sender, sourceChannel)
    if (sourceChannel ~= "WHISPER" and not (sourceChannel == "BETA" and Overlord.Relay and Overlord.Relay:IsTargetedDispatch())) or type(payload) ~= "string" or #payload > 240 then return end
    local probeId, routeId, waveId, slotRaw, sizeRaw, baselineRaw,
        predecessorName, successorName =
        strsplit(":", payload)
    local slot, size = math.floor(tonumber(slotRaw) or 0), math.floor(tonumber(sizeRaw) or 0)
    local baseline = tonumber(baselineRaw)
    local ceiling = tonumber(Overlord.PLAUSIBLE_SYNC_CAPTURE_CEILING) or 500
    if not probeId or not probeId:match("^[0-9a-f]+$")
        or not routeId or not routeId:match("^[0-9a-f]+$")
        or not waveId or not waveId:match("^[%w_-]+$")
        or slot < 1 or slot > 3 or size < 2 or size > 3 or slot > size
        or not baseline or baseline < 0 or baseline ~= math.floor(baseline)
        or baseline + 1 >= ceiling
        or type(predecessorName) ~= "string"
        or not self:HasCompleteContributorIdentity(predecessorName)
        or type(successorName) ~= "string"
        or not self:HasCompleteContributorIdentity(successorName)
        or not self:IsValidWhisperTarget(predecessorName)
        or not self:IsValidWhisperTarget(successorName) then return end
    local originKey = self:GetCaptureNetworkWitnessIdentityKey(sender)
    local selfName = self.GetPlayerFullName and self:GetPlayerFullName() or nil
    local selfKey = self:GetCaptureNetworkWitnessIdentityKey(selfName)
    local predecessorKey = self:GetCaptureNetworkWitnessIdentityKey(predecessorName)
    local successorKey = self:GetCaptureNetworkWitnessIdentityKey(successorName)
    if not originKey or not selfKey or not predecessorKey or not successorKey
        or predecessorKey == originKey or successorKey == originKey
        or predecessorKey == selfKey or successorKey == selfKey
        or (size == 2 and predecessorKey ~= successorKey)
        or (size > 2 and predecessorKey == successorKey) then return end
    local probeKey = originKey .. "\31" .. waveId .. "\31" .. probeId
    local probe = self._captureNetworkWitnessProbes and self._captureNetworkWitnessProbes[probeKey]
    local now = GetTime()
    if not probe or probe.baseline ~= baseline
        or now > (tonumber(probe.expiresAt) or 0) then return end
    local predecessorSlot = ((slot - 2) % size) + 1
    local successorSlot = (slot % size) + 1
    local orderedNames = {}
    orderedNames[slot] = selfName
    orderedNames[predecessorSlot] = predecessorName
    orderedNames[successorSlot] = successorName
    if self:BuildCaptureNetworkRouteToken(
        probe.seed, orderedNames, baseline) ~= routeId then return end
    self._captureNetworkWitnessCommits = self._captureNetworkWitnessCommits or {}
    self:PruneCaptureNetworkRows(self._captureNetworkWitnessCommits, now, 128)
    local commitKey = probe.seed .. "\31" .. routeId
    local previous = self._captureNetworkWitnessCommits[commitKey]
    if previous and (previous.slot ~= slot or previous.size ~= size
        or previous.baseline ~= baseline
        or previous.predecessorKey ~= predecessorKey
        or previous.successorKey ~= successorKey) then
        self._captureNetworkWitnessCommits[commitKey] = nil
        return
    end
    local row = previous or {
        createdAt = now, seed = probe.seed, routeId = routeId, waveId = waveId,
        originKey = originKey, selfKey = selfKey, slot = slot, size = size,
        baseline = baseline, openedAt = tonumber(probe.createdAt) or now,
        predecessorName = predecessorName, predecessorKey = predecessorKey,
        successorName = successorName, successorKey = successorKey,
        keySet = { [selfKey] = true, [predecessorKey] = true, [successorKey] = true },
    }
    row.expiresAt = now + (self.CAPTURE_NETWORK_ROUTE_TTL or 720)
    self._captureNetworkWitnessCommits[commitKey] = row

    local earlyKey = routeId .. "\31" .. waveId .. "\31"
        .. predecessorKey .. "\31" .. tostring(predecessorSlot)
    local early = self._captureNetworkEarlyRouteAcks
        and self._captureNetworkEarlyRouteAcks[earlyKey]
    if early and early > now then self:ActivateCaptureNetworkRouteCommit(row) end

    if not row.ackQueued then
        row.ackQueued = true
        local ack = routeId .. ":" .. waveId .. ":" .. tostring(slot)
        for attempt = 1, 2 do
            local delay = (attempt - 1) * 1.0
            if C_Timer and C_Timer.After then
                C_Timer.After(delay, function()
                    if Overlord.Sync and not Overlord.InstanceSuspended and not IsInInstance() then
                        Overlord.Sync:SendWhisper("NA", ack, successorName)
                    end
                end)
            else
                self:SendWhisper("NA", ack, successorName)
            end
        end
    end
end

function Overlord.Sync:OnReceiveCaptureNetworkRouteAck(payload, sender, sourceChannel)
    if (sourceChannel ~= "WHISPER" and not (sourceChannel == "BETA" and Overlord.Relay and Overlord.Relay:IsTargetedDispatch())) or type(payload) ~= "string" or #payload > 90 then return end
    local routeId, waveId, senderSlotRaw = strsplit(":", payload)
    local senderSlot = math.floor(tonumber(senderSlotRaw) or 0)
    if not routeId or not routeId:match("^[0-9a-f]+$")
        or not waveId or not waveId:match("^[%w_-]+$")
        or senderSlot < 1 or senderSlot > 3 then return end
    local senderKey = self:GetCaptureNetworkWitnessIdentityKey(sender)
    if not senderKey then return end
    local now, matched = GetTime(), false
    for _, row in pairs(self._captureNetworkWitnessCommits or {}) do
        local expectedSlot = ((row.slot - 2) % row.size) + 1
        if row.routeId == routeId and row.waveId == waveId
            and row.predecessorKey == senderKey and senderSlot == expectedSlot
            and now <= (tonumber(row.expiresAt) or 0) then
            self:ActivateCaptureNetworkRouteCommit(row)
            matched = true
        end
    end
    if matched then return end
    self._captureNetworkEarlyRouteAcks = self._captureNetworkEarlyRouteAcks or {}
    self:PruneCaptureNetworkRows(self._captureNetworkEarlyRouteAcks, now, 128)
    local key = routeId .. "\31" .. waveId .. "\31" .. senderKey .. "\31" .. tostring(senderSlot)
    self._captureNetworkEarlyRouteAcks[key] = now + 12
end

function Overlord.Sync:FindCaptureNetworkWitnessCommit(seed, routeId, slot, requireActive)
    if not seed or type(routeId) ~= "string" or not routeId:match("^[0-9a-f]+$") then return nil end
    local row = self._captureNetworkWitnessCommits
        and self._captureNetworkWitnessCommits[seed .. "\31" .. routeId] or nil
    if not row or GetTime() > (tonumber(row.expiresAt) or 0)
        or tonumber(row.slot) ~= tonumber(slot) or (requireActive and not row.active) then return nil end
    return row
end

function Overlord.Sync:BufferCaptureNetworkWitnessProgress(
    zoneId, owner, originName, waveId, originGuid, routeId, slot, payload, sender)
    local seed = self:BuildCaptureNetworkWitnessSeed(
        zoneId, owner, originName, waveId, originGuid)
    local row = seed and self:FindCaptureNetworkWitnessCommit(seed, routeId, slot, false) or nil
    if not row or row.active then return false end
    row.bufferedPayload, row.bufferedSender = payload, sender
    return true
end

function Overlord.Sync:ResolveCaptureNetworkWitnessRoute(
    zoneId, owner, originName, waveId, originGuid, candidateName,
    routeId, claimedSlot)
    local seed = self:BuildCaptureNetworkWitnessSeed(
        zoneId, owner, originName, waveId, originGuid)
    local row = seed and self:FindCaptureNetworkWitnessCommit(
        seed, routeId, claimedSlot, true) or nil
    local candidateKey = self:GetCaptureNetworkWitnessIdentityKey(candidateName)
    if not row or not candidateKey or candidateKey ~= row.selfKey then return nil end
    return {
        seed = seed, routeId = routeId, slot = row.slot, size = row.size,
        baseline = row.baseline, openedAt = row.openedAt,
        keySet = row.keySet,
        predecessorName = row.predecessorName, predecessorKey = row.predecessorKey,
        successorName = row.successorName, successorKey = row.successorKey,
    }
end

function Overlord.Sync:GetPersistableCaptureNetworkWitnessRoute(zoneId, waveId)
    local route = self._captureNetworkWitnessRoutes
        and self._captureNetworkWitnessRoutes[zoneId] or nil
    if not route or not route.frozen or not route.routeId
        or route.waveId ~= waveId or #(route.targets or {}) < 2 then return nil end
    return {
        routeId = route.routeId,
        originGuid = route.originGuid,
        baseline = route.baseline,
        targets = table.concat(route.targets, ","),
    }
end

-- /reload conserve le meme wave+GUID+route. Les temoins deja engages peuvent
-- ainsi reprendre le heartbeat ; un trou superieur a la borne temporelle reste
-- refuse par ZoneCaptureLease.
function Overlord.Sync:RestoreCaptureNetworkWitnessRouteFromSaved(
    zone, owner, originName, waveId, originGuid)
    local saved = OverlordDB and OverlordDB.zones and zone
        and OverlordDB.zones[zone.id] or nil
    if not saved or saved.localCapture ~= true
        or saved.localCaptureWaveId ~= waveId
        or saved.captureNetworkWitnessOriginGuid ~= originGuid
        or type(saved.captureNetworkWitnessTargets) ~= "string"
        or type(saved.captureNetworkWitnessRouteId) ~= "string" then return nil end
    local baseline = tonumber(saved.captureNetworkWitnessBaseline)
    local ceiling = tonumber(Overlord.PLAUSIBLE_SYNC_CAPTURE_CEILING) or 500
    if not baseline or baseline < 0 or baseline ~= math.floor(baseline)
        or baseline + 1 >= ceiling
        or self:GetCaptureNetworkLeaderboardBaseline(originName) ~= baseline then return nil end
    local seed = self:BuildCaptureNetworkWitnessSeed(
        zone.id, owner, originName, waveId, originGuid)
    if not seed then return nil end
    local targets, keys, seen = {}, {}, {}
    for name in saved.captureNetworkWitnessTargets:gmatch("[^,]+") do
        if #targets >= 3 or not self:HasCompleteContributorIdentity(name)
            or not self:IsValidWhisperTarget(name) then return nil end
        local key = self:GetCaptureNetworkWitnessIdentityKey(name)
        if not key or key == self:GetCaptureNetworkWitnessIdentityKey(originName)
            or seen[key] then return nil end
        seen[key] = true
        targets[#targets + 1], keys[#keys + 1] = name, key
    end
    if #targets < 2 then return nil end
    local routeId = self:BuildCaptureNetworkRouteToken(seed, keys, baseline)
    if routeId ~= saved.captureNetworkWitnessRouteId then return nil end
    self._captureNetworkWitnessRoutes = self._captureNetworkWitnessRoutes or {}
    local route = {
        zoneId = zone.id, waveId = waveId, seed = seed, originGuid = originGuid,
        originKey = self:GetCaptureNetworkWitnessIdentityKey(originName),
        baseline = baseline,
        targets = targets, targetKeys = keys, routeId = routeId,
        frozen = true, restored = true, expiresAt = GetTime() + 600,
    }
    self._captureNetworkWitnessRoutes[zone.id] = route
    return route
end

function Overlord.Sync:SendCaptureNetworkWitnessHeartbeat(
    zone, payload, status, holdTime, waveId, holdRequirement,
    owner, originName, originGuid)
    if not zone or not zone.id or not payload or payload == ""
        or not waveId or waveId == "" then return 0 end
    self._captureNetworkWitnessRoutes = self._captureNetworkWitnessRoutes or {}
    local route = self._captureNetworkWitnessRoutes[zone.id]
    local now = GetTime()
    local expectedSeed = self:BuildCaptureNetworkWitnessSeed(
        zone.id, owner, originName, waveId, originGuid)
    if not expectedSeed then return 0 end
    local openingHeartbeat = status == "in_progress"
        and zone.holdAuthorityLocal and (tonumber(holdTime) or 0) <= 10
    local routeMissing = not route or route.seed ~= expectedSeed
    if routeMissing and status == "in_progress"
        and self.RestoreCaptureNetworkWitnessRouteFromSaved then
        route = self:RestoreCaptureNetworkWitnessRouteFromSaved(
            zone, owner, originName, waveId, originGuid)
        routeMissing = not route or route.seed ~= expectedSeed
    end
    if openingHeartbeat and routeMissing then
        route = self:BuildCaptureNetworkWitnessRoute(
            zone.id, owner, originName, waveId, originGuid)
    end
    if not route or route.seed ~= expectedSeed then return 0 end
    local openingCommitted = false
    if not route.frozen then
        if status ~= "in_progress" or not openingHeartbeat then return 0 end
        if (tonumber(route.probeRounds) or 0) == 0 then
            return self:SendCaptureNetworkProbePackets(route, payload, {
                zone = zone, status = status, holdTime = holdTime, waveId = waveId,
                holdRequirement = holdRequirement, owner = owner,
                originName = originName, originGuid = originGuid,
            })
        end
        if now < (tonumber(route.commitAt) or math.huge) then return 0 end
        if not self:FinalizeCaptureNetworkWitnessRoute(route) then
            if (tonumber(route.probeRounds) or 0) < 2 then
                return self:SendCaptureNetworkProbePackets(
                    route, route.openingPayload or payload, route.openingContext)
            end
            return 0
        end
        openingCommitted = true
        route.justCommittedAt = now
        self:SendCaptureNetworkRouteCommits(route)
        route.openingContext, route.openingPayload = nil, nil
    end
    -- Un /reload peut annuler les timers NC/NA juste apres le gel de la route.
    -- Rejouer une seule fois l'engagement avant le premier W restaure cette
    -- petite fenetre, sans trafic periodique supplementaire.
    if route.restored and not route.commitsQueued then
        route.justCommittedAt = now
        self:SendCaptureNetworkRouteCommits(route)
        route.restored = nil
    end
    if not route.routeId or #(route.targets or {}) < 2 then return 0 end
    local recentlyCommitted = route.justCommittedAt
        and now - route.justCommittedAt < 3 or false
    local currentRequirement = math.floor(tonumber(holdRequirement) or 0)
    local previousRequirement = tonumber(route.lastRequirement)
    local requirementChanged = status == "in_progress" and currentRequirement > 0
        and previousRequirement and currentRequirement ~= previousRequirement
    if status == "in_progress" then
        local lastSentAt = tonumber(route.lastSentAt)
        if not requirementChanged and lastSentAt and now - lastSentAt
            < self.CAPTURE_NETWORK_WITNESS_HEARTBEAT - 0.5 then return 0 end
    elseif status ~= "captured" then
        self._captureNetworkWitnessRoutes[zone.id] = nil
        return 0
    end

    route.lastSentAt = now
    if currentRequirement > 0 then route.lastRequirement = currentRequirement end
    route.expiresAt = now + ((status == "captured") and 45 or 600)
    -- Le premier W n'est envoye qu'apres probe, reselection et engagement croise.
    -- Caches divergents et cibles offline ne peuvent donc plus casser l'anneau.
    local attempts = (status == "captured" or openingCommitted or recentlyCommitted
        or requirementChanged) and 2 or 1
    local retryDelay = (status == "captured") and 2 or 1
    local queued = 0
    for attempt = 1, attempts do
        for i = 1, #route.targets do
            local target = route.targets[i]
            local markedPayload = self:WithFrontMark(zone.id,
                payload .. ":W" .. tostring(i) .. ":" .. route.routeId)
            local finalLead = status == "captured" and 0.8
                or ((openingCommitted or recentlyCommitted) and 1.4 or 0)
            local delay = finalLead + (attempt - 1) * retryDelay + (i - 1) * 0.12
            if markedPayload and C_Timer and C_Timer.After then
                C_Timer.After(delay, function()
                    if Overlord.Sync and not Overlord.InstanceSuspended and not IsInInstance() then
                        Overlord.Sync:SendWhisper("ZS", markedPayload, target)
                    end
                end)
                queued = queued + 1
            elseif markedPayload then
                self:SendWhisper("ZS", markedPayload, target)
                queued = queued + 1
            end
        end
    end
    return queued
end

-- Le payload C riche est indispensable au classement. Il est livre aux cibles
-- gelees de l'ouverture avant le ZS final W, avec un seul retry borne.
function Overlord.Sync:SendCaptureFinalToNetworkWitnesses(
    zoneId, waveId, originGuid, payload)
    local routes = self._captureNetworkWitnessRoutes
    local route = routes and routes[zoneId]
    if not route or not route.frozen or route.waveId ~= waveId
        or route.originGuid ~= originGuid or route.finalCSentAt
        or type(payload) ~= "string" or payload == "" or #payload > 250 then return 0 end
    route.finalCSentAt = GetTime()
    route.expiresAt = route.finalCSentAt + 45
    local queued = 0
    for attempt = 1, 2 do
        for i = 1, #route.targets do
            local target = route.targets[i]
            local delay = (attempt - 1) * 2 + (i - 1) * 0.12
            if C_Timer and C_Timer.After then
                C_Timer.After(delay, function()
                    if Overlord.Sync and not Overlord.InstanceSuspended and not IsInInstance() then
                        Overlord.Sync:SendWhisper("C", payload, target)
                    end
                end)
                queued = queued + 1
            else
                self:SendWhisper("C", payload, target)
                queued = queued + 1
            end
        end
    end
    return queued
end

-- Notre updatedAt est trop frais (ex. faux ZS) alors qu'un allie envoie encore captured local
-- avec un ts plus petit : le merge classique ignorait tout ts < localTs -> carte rouge figee.
local function TryHealStaleEnemyOwnerFromFriendlyCapture(zone, status, owner, ts, sender, opts)
    if status ~= "captured" or owner ~= Overlord.PlayerFaction or not zone then return false end
    local ef = Overlord.Zones:GetEnemyFaction()
    if zone.owner ~= ef then return false end
    if zone.isHolding and zone.holdAuthorityLocal then return false end
    -- 2.2.2: only an enemy owner OLDER than this ally capture is stale. A late relayed
    -- copy of an older ally capture overwrote a newer enemy capture on the clients
    -- where the trust test below held, while every other client kept the enemy
    -- capture. Same date: the same tie-break as every other capture merge. A login
    -- save without a usable date, or an unattested final, has no date to defend.
    local enemyUndated = zone._captureFinalUnattested
        or (zone._loginSyncUnconfirmed and not Overlord.Sync:LoginSaveKeepsItsDate(zone))
    local enemyAt = enemyUndated and 0 or (tonumber(zone.capturedTime) or 0)
    if ts < enemyAt or (ts == enemyAt and ts > 0
        and Overlord.Sync:DeterministicCaptureTieOwner(zone.id, ts) ~= owner) then
        return false
    end
    opts = opts or {}
    -- (ts is a server stamp: compared with the server clock, never the PC's.)
    local now = (Overlord.ServerNow and Overlord.ServerNow() or time())
    local age = now - ts
    local maxAge = opts.loginUnconfirmed and TUNING.LOGIN_FRIENDLY_CAPTURE_HEAL_MAX_AGE
        or TUNING.STALE_FRIENDLY_CAPTURE_HEAL_MAX_AGE
    if ts <= 0 or age > maxAge then return false end

    local trusted = (sender and sender ~= "" and SyncSenderIsInOurGroup(sender))
    if zone.isCapital then
        -- Capitale : correction plus stricte, uniquement depuis le groupe/raid et tres recente.
        -- Evite qu'un vieux relais communautaire reflippe une victoire ou une reprise de base.
        if not trusted or age > TUNING.STALE_CAPITAL_FRIENDLY_CAPTURE_HEAL_MAX_AGE then return false end
    elseif not trusted and Overlord.ZoneControl and Overlord.Zones then
        local pz = Overlord.Zones:GetCurrentPlayerZone()
        if pz and pz.id == zone.id then
            local f, e = Overlord.ZoneControl:ScanNearbyPlayers(zone)
            -- Au moins nous + un allie visible, aucun ennemi en nameplate (furtifs peuvent fausser).
            if e == 0 and f >= 2 then
                trusted = true
            end
        end
    end
    if not trusted then return false end

    zone.status = "captured"
    zone.owner = owner
    zone.capturedTime = ts
    zone.isHolding = false
    zone.isContested = false
    zone.isPaused = false
    zone.holdStartTime = nil
    zone.holdAuthorityLocal = nil
    zone.previousOwner = nil
    Overlord.Sync:ClearPointSyncLoginQuarantine(zone)
    -- Garder le timestamp de la capture soignee : utiliser "now" rendrait ce client trop
    -- autoritaire et pourrait rejeter des paquets legitimes arrives avec un ts intermediaire.
    zone.updatedAt = ts
    zone.holdTimeRequired = 120
    CompleteAcceptedZsTerminal(zone, zone.status)
    return true
end

-- Recoit l'etat complet d'une zone avec proprietaire et timestamp (cross-faction)
-- 2.12.1: a capture is never older than the wave that made it. An assault given up also ends with a
-- "captured" state: the point back to its owner, on his former date, signed by the assailant. Taken as
-- a capture, it named him as the one who took the point, and could count it for him.
local function StateTellsTake(waveId, ts)
    local lease = Overlord.CaptureLease
    local began = lease and lease.WaveBeganAt and lease:WaveBeganAt(waveId)
    return began == nil or (tonumber(ts) or 0) >= began
end
function Overlord.Sync:OnReceiveZoneState(payload, sender, sourceChannel)
    if not payload then return end
    -- 2.0.8: the sender's front mark goes last, after any optional field below.
    local frontMark
    payload, frontMark = self:TakeFrontMark(payload)
    local syncGateWasPending = Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending()

    -- (The four statuses are tested below without a table: none is built for every ZS received.)
    -- 8e champ optionnel : holdTimeRequired emetteur (retro-compat : absents des vieux clients)
    -- 9e champ optionnel : nom du capteur (avec royaume) pour affichage dans les alertes
    -- 10e champ optionnel : shard du capteur (couche WoW)
    -- 11e champ optionnel : identifiant stable de la tentative (bail ZS / release ZR)
    -- 12e champ : GUID Blizzard de l'origine, requis pour les attestations finales.
    -- 13e champ : duree effectivement terminee, liee au claim final.
    -- 14e champ : Q<probe> a l'ouverture, puis W1..W3 sur les heartbeats engages.
    -- 15e champ : baseline du classement pour Q, route gelee pour W.
    -- 16e/17e champs : affichage observateur + timestamp d'envoi SR. Ils restent
    -- ephemeres et empechent un relais tardif de reappliquer deux fois l'age.
    local zoneId, status, kills, holdTime, ownerCode, ts, siegePhaseStr, remoteHoldReqStr,
        zsCapturerName, zsCapturerShardStr, zsWaveId, zsOriginGuid,
        zsFinalRequirement, zsNetworkWitness, zsNetworkRouteId,
        zsRelayedDisplayHold, zsRelayedDisplayAt = strsplit(":", payload)
    -- Un W honnete est toujours un addon whisper cible. Ignorer le marqueur sur
    -- PARTY/RAID/CHANNEL/BNet empeche un diffuseur de designer tous les receveurs
    -- et garantit la borne stricte de trois temoins engages.
    if (sourceChannel ~= "WHISPER" and not (sourceChannel == "BETA" and Overlord.Relay and Overlord.Relay:IsTargetedDispatch())) then
        zsNetworkWitness, zsNetworkRouteId = nil, nil
    end
    local zsCapturerShard = tonumber(zsCapturerShardStr)
    if status ~= "in_progress" and status ~= "captured" and status ~= "available" and status ~= "locked" then return end
    local wireStatus = status
    kills = math.max(0, math.min(tonumber(kills) or 0, TUNING.MAX_SYNC_KILLS))
    holdTime = math.max(0, math.min(tonumber(holdTime) or 0, TUNING.MAX_SYNC_HOLD_TIME))
    local rawStateTs = ts
    ts = NormalizeRemoteTimestamp(ts)
    if not ts then return end
    if (status == "captured" or status == "in_progress") and IsStaleCampaignTimestamp(ts) then return end
    local knownStateZone = zoneId and (Overlord.Zones:GetZone(zoneId)
        or (Overlord.Fronts and Overlord.Fronts.GetZone
            and select(1, Overlord.Fronts:GetZone(zoneId))))
    if not knownStateZone then return end
    if self:FrontMarkRefuses(zoneId, frontMark) then
        if status == "captured" then
            self:NoteEnemyCaptureFinal(ownerCode == "A" and "Alliance" or ownerCode == "H" and "Horde" or nil,
                "ZS", frontMark and "otherFront" or "unmarked")
        end
        return
    end
    local remoteSiegePhase = tonumber(siegePhaseStr) or 0
    local remoteHoldParsed = tonumber(remoteHoldReqStr)
    if remoteHoldParsed then
        remoteHoldParsed = math.min(math.max(remoteHoldParsed, 30), TUNING.MAX_SYNC_HOLD_TIME)
    end

    local owner = nil
    if ownerCode == "A" then owner = "Alliance"
    elseif ownerCode == "H" then owner = "Horde" end
    if (status == "available" or status == "locked") and owner then
        -- Compat 7.0.8-7.0.12 : ces clients pouvaient envoyer la vue locale
        -- "locked/available" d'une zone deja capturee. Le reseau doit conserver la capture.
        status = "captured"
    end
    if (status == "captured" or status == "in_progress") and not owner then return end
    -- (The end of an assault, a point given back, always passes: it leaves no capture behind.)
    if status == "captured" or status == "in_progress" then
        if self:DayRefusesFact(zoneId, rawStateTs, ts, status == "captured" and owner or nil)
            or (status == "in_progress" and self:IsPointClosedToday(zoneId)) then
            if status == "captured" then self:NoteEnemyCaptureFinal(owner, "ZS", "closedDay") end
            return
        end
    end
    if ShouldRejectStaleTruceResetZone(zoneId, ts) then return end
    if ShouldRejectPostVictoryZoneOwner(zoneId, owner, status, ts, "ZS") then return end
    if status == "in_progress" and type(zsNetworkWitness) == "string" then
        local probeId = zsNetworkWitness:match("^Q([0-9a-f]+)$")
        if probeId and self.OnReceiveCaptureNetworkProbe then
            self:OnReceiveCaptureNetworkProbe(
                probeId, zoneId, owner, zsCapturerName, zsWaveId, zsOriginGuid,
                holdTime, remoteHoldParsed, zsNetworkRouteId, sender, sourceChannel)
            -- Une sonde ne doit jamais ouvrir elle-meme une preuve temporelle.
            zsNetworkWitness, zsNetworkRouteId = nil, nil
        end
    end
    local progressDecision
    local progressPreparedBase
    local stateClaimKey
    local captureFinalClaimKey
    local finalDeliveryDedupKey
    local directRevertVerified = false
    if status == "in_progress" then
        -- La blacklist est consultee avant d'enregistrer le moindre temoignage.
        -- AntiSpoofCheck ne comptabilise ensuite que sender == capturer.
        if sender and self:AntiSpoofCheck(sender, zoneId, zsCapturerName) then return end
        -- Seul le capteur direct ouvre/renouvelle la vue orange. Un relais ne vote
        -- plus localement : il declenche une demande SR canonique au capteur.
        if not self:CaptureContributorMatchesSender(zsCapturerName, sender) then
            self:RequestDirectCaptureOriginSnapshot(zsCapturerName, zoneId)
            return
        end
        progressDecision = Overlord.CaptureLease and Overlord.CaptureLease.ValidateProgress
            and Overlord.CaptureLease:ValidateProgress(
                zoneId, owner, zsCapturerName, zsWaveId, ts, holdTime, kills,
                remoteHoldParsed, zsCapturerShard, sender, zsOriginGuid,
                zsNetworkWitness, zsNetworkRouteId,
                zsRelayedDisplayHold, zsRelayedDisplayAt)
        if not progressDecision then return end
        -- Said by the capturer himself (the game names the sender), not through a relay, whose
        -- origin is written by whoever passed it on (CaptureLease AdoptRemote).
        progressDecision.firstHand = not self:IsUnauthenticatedRelayOrigin(sender)
        if type(zsNetworkWitness) == "string" and zsNetworkWitness:match("^W[1-5]$")
            and not progressDecision.networkDesignated
            and self.BufferCaptureNetworkWitnessProgress then
            self:BufferCaptureNetworkWitnessProgress(
                zoneId, owner, zsCapturerName, zsWaveId, zsOriginGuid,
                zsNetworkRouteId, tonumber(zsNetworkWitness:sub(2)), payload, sender)
        end
        -- Le whisper W peut suivre un ZS large de meme timestamp (ou legerement
        -- plus recent). Il nourrit la preuve sans dependre du merge d'etat.
        if progressDecision.networkDesignated and Overlord.CaptureLease
            and Overlord.CaptureLease.ObserveNetworkProgress then
            Overlord.CaptureLease:ObserveNetworkProgress(
                knownStateZone, owner, progressDecision)
        end
        holdTime = progressDecision.hold
        kills = progressDecision.kills
        ts = progressDecision.ts
        -- Toujours afficher la projection validee par CaptureLease du capteur direct.
        zsRelayedDisplayHold = progressDecision.observerDisplayHold
        zsRelayedDisplayAt = progressDecision.observerDisplayAt
        -- Le requis direct reste ephemere et borne par ZoneCaptureLease. Il sert
        -- a l'UI et a la preuve temporelle, jamais a la persistance/takeover.
        remoteHoldParsed = progressDecision.proofRequired
        local activeLease = knownStateZone._remoteCaptureLease
        if activeLease and tonumber(activeLease.effectiveRequired)
            and (not remoteHoldParsed
                or remoteHoldParsed < tonumber(activeLease.effectiveRequired)) then
            remoteHoldParsed = tonumber(activeLease.effectiveRequired)
        end
        zsCapturerShard = progressDecision.shard
    else
        -- Un captured moderne rejoint la meme claim minimale que C. Un revert
        -- available ne peut fermer que le bail direct de ce meme capteur.
        local _, campaignId, campaignEpoch = GetCurrentSyncCampaignStartAndId()
        captureFinalClaimKey = status == "captured" and self.BuildCaptureFinalClaimKey
            and self:BuildCaptureFinalClaimKey(
                zoneId, ownerCode, ts, zsCapturerName, zsWaveId, zsOriginGuid,
                zsFinalRequirement) or nil
        if status == "captured" and not captureFinalClaimKey then
            self:NoteEnemyCaptureFinal(owner, "ZS", "legacy")
            return
        end
        if captureFinalClaimKey and Overlord.CaptureLease and Overlord.CaptureLease.ShouldRejectFinal
            and Overlord.CaptureLease:ShouldRejectFinal(
                knownStateZone, zsCapturerName, zsWaveId, owner, ts) then
            local alreadyApplied = knownStateZone and knownStateZone.owner == owner
                and tonumber(knownStateZone.capturedTime) == ts
            self:NoteEnemyCaptureFinal(owner, "ZS", alreadyApplied and "duplicate" or "expiredWave")
            -- (As for a C: its own word only.)
            if self:CaptureContributorMatchesSender(zsCapturerName, sender) and Overlord.CaptureLease.MoveLocalBase
                and Overlord.CaptureLease:MoveLocalBase(knownStateZone, owner, ts) and Overlord.Zones.SetPointHolder
                and StateTellsTake(zsWaveId, ts) then
                Overlord.Zones:SetPointHolder(zoneId, owner, ts, nil, zsCapturerName, nil, true)
                if Overlord.Leaderboard.NoteKnownTake then Overlord.Leaderboard:NoteKnownTake(zoneId, ts) end
            end
            return
        end
        if captureFinalClaimKey and Overlord.CaptureLease
            and Overlord.CaptureLease.FinalSatisfiesLocalRequirement
            and not Overlord.CaptureLease:FinalSatisfiesLocalRequirement(
                knownStateZone, owner, zsCapturerName, zsWaveId,
                zsFinalRequirement) then
            self:NoteEnemyCaptureFinal(owner, "ZS", "otherCapturer")
            if self:CaptureContributorMatchesSender(zsCapturerName, sender) and Overlord.CaptureLease.MoveFollowedBase
                and Overlord.CaptureLease:MoveFollowedBase(knownStateZone, zsCapturerName, owner, ts) then
                if Overlord.Zones.SetPointHolder and StateTellsTake(zsWaveId, ts) then
                    Overlord.Zones:SetPointHolder(zoneId, owner, ts, nil, zsCapturerName, nil, true)
                    if Overlord.Leaderboard.NoteKnownTake then Overlord.Leaderboard:NoteKnownTake(zoneId, ts) end
                end
                Overlord:MarkDirty()
            end
            return
        end
        stateClaimKey = captureFinalClaimKey or table.concat({
            tostring(campaignEpoch or campaignId or 0), tostring(zoneId or ""),
            tostring(status or ""), tostring(ownerCode or ""), tostring(ts or 0),
            tostring(kills or 0), tostring(holdTime or 0), tostring(remoteSiegePhase or 0),
            tostring(remoteHoldParsed or 0), tostring(zsCapturerName or ""),
            tostring(zsCapturerShard or 0), tostring(zsWaveId or ""), tostring(zsOriginGuid or ""),
            tostring(zsFinalRequirement or ""),
        }, ":")
        local originDirect = captureFinalClaimKey and self.CaptureContributorMatchesSender
            and self:CaptureContributorMatchesSender(zsCapturerName, sender) or false
        local activeRemoteLease = knownStateZone._remoteCaptureLease
        local directRevertOrigin = activeRemoteLease
            and (activeRemoteLease.originName or activeRemoteLease.originKey) or nil
        directRevertVerified = not captureFinalClaimKey and status == "available"
            and holdTime == 0 and activeRemoteLease
            and activeRemoteLease.directValidated == true
            and ts >= (tonumber(activeRemoteLease.lastRemoteTs) or 0)
            and self.CaptureContributorMatchesSender
            and self:CaptureContributorMatchesSender(directRevertOrigin, sender) or false
        -- Le ZS terminal direct porte la meme claim moderne complete que C.
        -- L'identite WoW du sender suffit : aucun temoin territorial n'est requis.
        local terminalVerified = originDirect or directRevertVerified
        if not captureFinalClaimKey and not directRevertVerified then
            -- Un available sans owner est destructeur. Il ne converge directement
            -- que comme fin a zero, fraiche, du bail ouvert par ce meme sender ;
            -- les resets et snapshots neutres passent par FR/ZA avec tombstone.
            return
        end
        if terminalVerified and captureFinalClaimKey and originDirect
            and self.CreditDirectCaptureFromFinalState then
            self:CreditDirectCaptureFromFinalState(
                captureFinalClaimKey, zsCapturerName, sender)
        end
        if not terminalVerified then
            if captureFinalClaimKey then self:NoteEnemyCaptureFinal(owner, "ZS", "notDirect") end
            return
        end
        if captureFinalClaimKey and not self:AdmitCaptureFinalRate(zsCapturerName, zoneId, ts, sender) then
            self:NoteEnemyCaptureFinal(owner, "ZS", "rateLimited")
            return
        end
        if captureFinalClaimKey then self:NoteEnemyCaptureFinal(owner, "ZS", "passed") end
        if captureFinalClaimKey then
            -- Le final authentifie autorise owner/status/ts uniquement. Les
            -- valeurs de gameplay du dernier paquet restent non autoritaires.
            -- (2.7.0: the capturer's mark is no gameplay value: it stays, for the "has been
            -- taken" alert, which must print the code the "is capturing" alert printed. Wiped
            -- here, a client that handled this final before the C printed no code at all.)
            kills, holdTime, remoteSiegePhase, remoteHoldParsed = 0, 0, 0, nil
        end
    end

    -- 2.0.1: the owner live traffic showed is noted for a validated final here, and
    -- for an assault only once it is really followed (AdoptRemote below): a tick that
    -- is refused or older than our state says nothing about who is taking the point.
    if status == "in_progress" or status == "captured" then
        self:NoteLiveZoneTraffic(zoneId, status == "captured" and owner or nil)
    end
    -- Dedoublonner seulement APRES la validation. Une copie BNet/Bridge refusee ne
    -- peut plus bloquer la copie WoW directe. Un terminal deja applique reste
    -- globalement idempotent.
    do
        local nowD = GetTime()
        local senderKey = self.GetCaptureContributorDedupKey
            and self:GetCaptureContributorDedupKey(sender) or tostring(sender or "")
        local sourceRank = progressDecision and (progressDecision.direct and "D" or "R") or "F"
        local dedupKey = stateClaimKey and ("FINAL\31" .. stateClaimKey)
            or (sourceRank .. "\31" .. tostring(senderKey) .. "\31" .. payload)
        if priv.zsPayloadDedup:Get(dedupKey, nowD, priv.zsPayloadDedupSec) ~= nil then return end
        if captureFinalClaimKey then
            -- Un final moderne n'est dedup qu'apres mutation/idempotence canonique.
            -- Un paquet valide mais non applicable doit rester rejouable.
            if not priv.zsPayloadDedup:CanRemember(dedupKey, nowD, false) then return end
            finalDeliveryDedupKey = dedupKey
        else
            if not priv.zsPayloadDedup:Remember(dedupKey, nowD, nowD, false) then return end
        end
    end

    local function CommitAcceptedZsFinal(targetZone)
        if status ~= "captured" or not captureFinalClaimKey or not targetZone then
            return false
        end
        self:FinalizeAcceptedCaptureFinal(
            targetZone, zoneId, zsCapturerName, zsWaveId,
            ts, priv.zsPayloadDedup, finalDeliveryDedupKey)
        -- 2.12.1: who took it, for a client the C never reached (no map is sent for a name alone).
        if Overlord.Zones.SetPointHolder and StateTellsTake(zsWaveId, ts) then
            Overlord.Zones:SetPointHolder(zoneId, owner, ts, nil, zsCapturerName, nil, true)
            if Overlord.Leaderboard.NoteKnownTake then Overlord.Leaderboard:NoteKnownTake(zoneId, ts) end
        end
        -- Une fin ZS canonique peut etre la derniere zone de n'importe quel camp.
        -- Le check est idempotent et ne doit pas dependre d'un ancien overlay visuel.
        self:CheckTotalVictoryFromSync()
        return true
    end

    if progressDecision then
        -- Anti-spoof et preuve C ne concernent que le capteur WoW authentifie.
        if progressDecision.direct and owner and self.RecordCaptureCreditProgressEvidence then
            self:RecordCaptureCreditProgressEvidence(sender, zsCapturerName, zoneId, owner, holdTime)
        end
        progressPreparedBase = Overlord.CaptureLease.PrepareRemote
            and Overlord.CaptureLease:PrepareRemote(knownStateZone) or nil
    end
    -- Un assaut ou une capture ZS valide signale du combat, meme si notre etat local
    -- plus recent n'a ensuite rien a appliquer.
    if owner and (wireStatus == "in_progress" or wireStatus == "captured")
        and Overlord.FrontActivity and Overlord.FrontActivity.RecordByZoneRef then
        Overlord.FrontActivity:RecordByZoneRef(zoneId, zsCapturerName, ts)
    end
    if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived() end
    if Overlord.WaitingForSync then Overlord.WaitingForSync = nil end
    if wireStatus == "in_progress" or wireStatus == "captured" then
        priv.NoteLineMark(zoneId, zsCapturerName, zsCapturerShard, sender, sourceChannel, ts,
            wireStatus == "captured")
        -- 2.7.0 ("Capturer spotted", CaptorSpot.lua): an enemy capturing here is followed by
        -- name, to mark his nameplate once the game shows him. Nothing is sent; a fault of that
        -- display never reaches the capture.
        if Overlord.CaptorSpot and owner and owner == Overlord.Zones:GetEnemyFaction() then
            pcall(Overlord.CaptorSpot.Note, Overlord.CaptorSpot, zoneId, zsCapturerName,
                wireStatus == "captured")
        end
        if owner then priv.NoteGate("z." .. zoneId, owner, zsCapturerName, wireStatus == "captured", ts) end
    end

    local zone = Overlord.Zones:GetZone(zoneId)
    if not zone then
        local inactiveZone = Overlord.Fronts and select(1, Overlord.Fronts:GetZone(zoneId))
        local oldInactiveStatus = inactiveZone and inactiveZone.status
        local oldInactiveOwner = inactiveZone and inactiveZone.owner
        local oldInactivePreviousOwner = inactiveZone and inactiveZone.previousOwner
        local enemyFaction = Overlord.Zones:GetEnemyFaction()
        local inactiveApplied = ApplyInactiveFrontZoneState(
            zoneId, status, kills, holdTime, owner, ts, remoteSiegePhase, remoteHoldParsed,
            (status == "captured") and ts or nil,
            zsCapturerName, progressDecision, progressPreparedBase, nil,
            directRevertVerified, zsRelayedDisplayHold, zsRelayedDisplayAt)
        if inactiveApplied and inactiveZone and owner then
            StoreZsRelayCapturerFromZs(inactiveZone, status, owner, zsCapturerName, zsCapturerShard)
        end
        local inactiveCaptureCanonical = status == "captured" and inactiveZone and owner
            and inactiveZone.owner == owner and inactiveZone.status ~= "in_progress"
            and (tonumber(inactiveZone.capturedTime) or 0) >= ts
        if inactiveZone and (inactiveApplied or inactiveCaptureCanonical)
            and status == "captured" then
            if not inactiveApplied and Overlord.CaptureLease and Overlord.CaptureLease.Complete then
                Overlord.CaptureLease:Complete(inactiveZone)
            end
            CommitAcceptedZsFinal(inactiveZone)
            -- ApplyInactiveFrontZoneState a persiste avant la finalisation.
            PersistSyncedZoneState(inactiveZone)
        elseif inactiveApplied and inactiveZone and inactiveZone.status == "captured" then
            -- Un revert terminal available/locked peut restaurer une capitale.
            -- Ce nouvel etat canonique ne doit garder aucune vague precedente.
            inactiveZone.previousOwner = nil
            if Overlord.Zones and Overlord.Zones.ClearCaptureFinalUnattestedState then
                Overlord.Zones:ClearCaptureFinalUnattestedState(inactiveZone)
            end
            PersistSyncedZoneState(inactiveZone)
        end
        if inactiveApplied and inactiveZone and owner then
            if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived() end
            if Overlord.MapMarkers and Overlord.MapMarkers.RequestOverlayRefresh then
                Overlord.MapMarkers:RequestOverlayRefresh(true)
            end
            if Overlord.UI then Overlord.UI:RequestRefresh() end
            if status == "in_progress" and owner == enemyFaction
                and self:CanEmitEnemyCaptureAlert(progressDecision) then
                -- Ne jamais alerter sur un replay stale refuse par ApplyInactiveFrontZoneState.
                TryPrintEnemyCapturingAlert(
                    inactiveZone, EffectiveCapturerNameForAlert(inactiveZone, zsCapturerName), ts)
            elseif status == "captured" and owner == enemyFaction
                and ShouldAlertEnemyZoneCapture(oldInactiveStatus, oldInactiveOwner, oldInactivePreviousOwner, owner, inactiveZone) then
                PrintCaptureChatOnce(inactiveZone, owner, EffectiveCapturerNameForAlert(inactiveZone, zsCapturerName), ts)
            elseif status == "captured" and owner == Overlord.PlayerFaction then
                priv.enemyAlertLast[inactiveZone.id] = nil
                priv.enemyAlertSkipUntil[inactiveZone.id] = nil
                priv.enemyAlertEmitted[inactiveZone.id] = nil
            end
            ClearZsRelayAfterZsApply(inactiveZone, status, owner)
        end
        return
    end

    local localTs = zone.updatedAt or 0
    -- 2.2.2: a capture is compared with the capture it would replace, as on an
    -- inactive front (ApplyInactiveFrontZoneState), in C and in ZA. updatedAt also
    -- rises without the capture changing (same-owner ZA merge, a direct revert) and is
    -- 0 after a login, so two clients receiving the same two messages in different
    -- orders kept different owners. A zone nobody holds takes any dated capture; the
    -- same second goes to the deterministic tie-break of the ts == localTs branch.
    if status == "captured" and owner and zone.status ~= "in_progress" then
        local capturedAt = tonumber(zone.capturedTime) or 0
        if not zone.owner then
            localTs = 0
        elseif zone.owner ~= owner and capturedAt > 0 and not zone._captureFinalUnattested
            and (not (Overlord.IsLoginZoneStateUnconfirmed and Overlord:IsLoginZoneStateUnconfirmed(zone))
                or self:LoginSaveKeepsItsDate(zone)) then
            localTs = capturedAt
        end
    elseif status == "captured" and owner and zone.owner == owner
        and zone._remoteCaptureLease and not zone.holdAuthorityLocal
        and not zone._captureFinalUnattested
        and (tonumber(zone.capturedTime) or 0) > 0 then
        -- 2.3.0: a final over an assault we only follow is compared with the capture under
        -- it, as C is here and as both are on other fronts. updatedAt is the followed
        -- player's last tick: another player of his group completing a second before it
        -- was refused unless our view of the timer had ended, and a client told by ZS only
        -- gave the point back to its defender when the followed timer ran out.
        localTs = math.min(localTs, tonumber(zone.capturedTime))
    end
    local oldStatus, oldOwner = zone.status, zone.owner
    local oldPreviousOwner = zone.previousOwner
    local progressAdopted = false
    local progressLeaseOpened = false
    local progressEffectEligible = false
    local function AdoptAcceptedProgress()
        if not progressDecision then return true end
        if progressAdopted then return true end
        if not Overlord.CaptureLease or not Overlord.CaptureLease.AdoptRemote then
            return false
        end
        local adopted, opened, effectEligible = Overlord.CaptureLease:AdoptRemote(
            zone, owner, zsCapturerName, progressDecision, progressPreparedBase)
        if not adopted then return false end
        -- 2.4.0: said by the capturer himself, not through a relay (CaptureLease ShouldRelieve).
        if Overlord.CaptureLease.NoteFirstHand and not Overlord.Sync:IsUnauthenticatedRelayOrigin(sender) then
            Overlord.CaptureLease:NoteFirstHand(zone, remoteSiegePhase == 1)
        end
        Overlord.Sync:NoteLiveZoneTraffic(zone.id, owner)
        progressAdopted = true
        progressLeaseOpened = opened == true
        progressEffectEligible = effectEligible == true
        local activeLease = zone._remoteCaptureLease
        if activeLease and tonumber(activeLease.effectiveRequired) then
            remoteHoldParsed = tonumber(activeLease.effectiveRequired)
        end
        return true
    end

    -- Cas special : ennemi en train de capturer (in_progress, owner=Horde quand on est Alliance)
    -- On accepte meme si ts < localTs : une sync Alliance recente peut avoir localTs > ts, mais on DOIT
    -- afficher la phase orange. Sinon on passe directement de bleu a rouge (bug "Trépas rouge tout de suite")
    -- On refuse seulement si on a deja "ennemi a capture" (status=captured, owner=ennemi) plus recent
    local enemyFaction = Overlord.Zones:GetEnemyFaction()
    -- Pas de force-accept : les captures actives ont toujours ts = time() (frais),
    -- donc ts > localTs naturellement. Forcer l'acceptation des vieux ZS creait un cycle
    -- de propagation ou les timestamps gonfles (localTs+1) etaient relayes a d'autres joueurs,
    -- faisant flipper les zones capturees en boucle.

    -- Autorite locale : pendant notre capture physique, ignorer les ZS ennemis "in_progress"
    -- qui peuvent etre des echos/replays/reverts distants.
    -- Un observateur distant qui ne voit pas d'ennemis (phase/layer/shard) peut broadcaster un
    -- revert en boucle, cassant notre timer et creant une oscillation infinie
    -- (le capteur recommence holdTime=0 a chaque reset -> boucle de flip).
    if IsLocalAuthoritativeCapture(zone) and owner == enemyFaction
        and status == "in_progress" then
        zone.zsRelayCapturerName = nil
        zone.zsRelayCapturerShard = nil
        return
    end

    -- 2.4.0: one timer per point. We hold a capture of this point and another player of our
    -- faction, heard first-hand, holds one that began before ours: his is the capture and we
    -- follow it (CaptureLease YieldToElderWave). Members of one raid standing on a point each
    -- began their own in the same second and showed as many timers.
    if progressDecision and status == "in_progress" and owner == Overlord.PlayerFaction
        and IsLocalAuthoritativeCapture(zone) and Overlord.CaptureLease
        and Overlord.CaptureLease.YieldToElderWave
        and Overlord.CaptureLease:YieldToElderWave(zone, owner, zsCapturerName, progressDecision,
            not self:IsUnauthenticatedRelayOrigin(sender)) then
        zone.lastZSSender = sender
        if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived() end
        Overlord:MarkDirty()
        if Overlord.UI then Overlord.UI:RequestRefresh() end
        return
    end
    -- 2.4.0: relief. We left the point of our capture (or died there) and a player of our
    -- faction standing on it carries the capture on: ours is given up, his is followed
    -- (CaptureLease YieldAwayWave).
    if progressDecision and status == "in_progress" and owner == Overlord.PlayerFaction
        and IsLocalAuthoritativeCapture(zone) and Overlord.CaptureLease
        and Overlord.CaptureLease.YieldAwayWave
        and Overlord.CaptureLease:YieldAwayWave(zone, owner, zsCapturerName, progressDecision,
            not self:IsUnauthenticatedRelayOrigin(sender)) then
        zone.lastZSSender = sender
        if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived() end
        local L = Overlord.L or {}
        Overlord:PrintNotification(string.format("|cFFFFFF00[Overlord]|r "
            .. (L.CAPTURE_HANDED_ON or "%s: %s carries your capture on."),
            zone.name or zone.id, Overlord.CaptureLease:DisplayName(zsCapturerName)))
        Overlord:MarkDirty()
        if Overlord.UI then Overlord.UI:RequestRefresh() end
        return
    end

    -- Cap anti-exploit pour les in_progress allies : evite la capture instantanee
    -- quand 2 joueurs de meme faction recoivent mutuellement des timers via sync.
    -- Ne s'applique PAS aux captures ennemies (on ne peut pas capturer pour l'ennemi).
    -- Si le ZS porte holdTimeRequired (8e champ), on s'en sert pour le plafond (barricade / renfort / capitale).
    local requiredForCap = zone.holdTimeRequired or 120
    if status == "in_progress" then
        if Overlord.Zones and Overlord.Zones.GetCapitalSiegeHoldRequired then
            requiredForCap = Overlord.Zones:GetCapitalSiegeHoldRequired(zone, owner, remoteHoldParsed or requiredForCap)
        elseif remoteHoldParsed then
            requiredForCap = remoteHoldParsed
        end
    end
    local function CapHoldTimeIfNeeded(remoteHoldTime)
        if owner ~= Overlord.PlayerFaction then return remoteHoldTime end
        if self:ShouldDeferToRemoteAllyCapturer(
            zone, zsCapturerName, progressDecision) then
            return remoteHoldTime
        end
        if zone.holdAuthorityLocal
            and not self:HasIndependentCaptureProgressEvidence(progressDecision) then
            return zone.holdTimeElapsed or 0
        end
        -- Zone deja in_progress : le holdTime vient d'un capteur actif (pas interpole
        -- localement depuis 6.3.0). Faire confiance au reseau pour eviter le reset du
        -- timer quand un allie rejoint un siege de capitale deja avance.
        if oldStatus == "in_progress" then return remoteHoldTime end
        local inThisZonePhysically = false
        if Overlord.Zones and Overlord.Zones.GetCurrentPlayerZone then
            local pz = Overlord.Zones:GetCurrentPlayerZone()
            if pz and pz.id == zone.id then
                inThisZonePhysically = true
            end
        end
        if not zone.isHolding and not inThisZonePhysically then return remoteHoldTime end
        local timeInZone = zone.holdStartTime and (GetTime() - zone.holdStartTime) or 0
        if timeInZone < 1 then timeInZone = 5 end
        local maxAllowed = math.min(timeInZone + 15, requiredForCap - 1)
        if remoteHoldTime > maxAllowed then
            return maxAllowed
        end
        return remoteHoldTime
    end
    holdTime = CapHoldTimeIfNeeded(holdTime)

    if ts <= localTs and TryAlignAllyCoCaptureTimer(
        zone, status, owner, holdTime, ts, zsCapturerName, sender,
        zsCapturerShard, progressDecision, AdoptAcceptedProgress) then
        if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived() end
        Overlord.Zones:UpdateAvailableZones()
        Overlord:MarkDirty()
        if Overlord.UI then Overlord.UI:RequestRefresh() end
        ClearZsRelayAfterZsApply(zone, zone.status, zone.owner)
        return
    end

    -- ts < localTs : normalement ignore ; exception si on est bloque en "rouge" (owner ennemi)
    -- alors qu'un allie fiable envoie captured local (voir TryHealStaleEnemyOwnerFromFriendlyCapture).
    if ts < localTs and TryHealStaleEnemyOwnerFromFriendlyCapture(zone, status, owner, ts, sender) then
        CommitAcceptedZsFinal(zone)
        if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived() end
        Overlord.Zones:UpdateAvailableZones()
        Overlord:MarkDirty()
        if Overlord.UI then Overlord.UI:RequestRefresh() end
        priv.enemyAlertLast[zone.id] = nil
        priv.enemyAlertSkipUntil[zone.id] = nil
        priv.enemyAlertEmitted[zone.id] = nil
        self:CheckTotalVictoryFromSync()
        ClearZsRelayAfterZsApply(zone, zone.status, zone.owner)
        return
    end

    -- Fin de capture arrivee legerement apres un bump local updatedAt (contestation, relais ZS, barricade).
    -- On accepte uniquement si c'est la meme vague/proprietaire et que nous ne sommes pas capteur local.
    if ts < localTs and status == "captured" and owner
        and zone.status == "in_progress" and zone.owner == owner
        and not IsLocalAuthoritativeCapture(zone) then
        local lateWindow = zone.isCapital and 120 or 45
        local closeEnough = (localTs - ts) <= lateWindow
        local req = zone.holdTimeRequired or 120
        local observedComplete = (zone.holdTimeElapsed or 0) >= (req - 1)
        if closeEnough and observedComplete then
            if owner == enemyFaction and zone.previousOwner == Overlord.PlayerFaction
                and ShouldRejectStaleEnemyAttackOnOurCapture(zone, "captured", owner, ts, 0, {
                    defenderOwner = zone.previousOwner,
                    defenderStatus = "captured",
                    capturedTime = zone.capturedTime,
                }) then
                ClearZsRelayAfterZsApply(zone, zone.status, zone.owner)
                return
            end
            local oldStatusForLate = zone.status
            local oldOwnerForLate = zone.owner
            local oldPreviousOwnerForLate = zone.previousOwner
            zone.status = "captured"
            zone.owner = owner
            zone.capturedTime = ts
            zone.updatedAt = ts
            zone.killsCurrent = math.max(kills, zone.killsCurrent or 0)
            zone.holdTimeElapsed = 0
            zone.isHolding = false
            zone.isContested = false
            zone.isPaused = false
            zone.holdAuthorityLocal = nil
            zone.holdStartTime = nil
            zone.previousOwner = nil
            zone.lastZSSender = nil
            CompleteAcceptedZsTerminal(zone, zone.status)
            -- CommitAcceptedZsFinal pose le TombstoneFinalWave seulement apres
            -- cette promotion canonique owner/status/capturedTime.
            CommitAcceptedZsFinal(zone)
            zone._syncGateRemoteProgress = nil
            zone._syncGateRemoteProgressUntil = nil
            if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived() end
            Overlord.Zones:UpdateAvailableZones()
            Overlord:MarkDirty()
            if Overlord.UI then Overlord.UI:RequestRefresh() end
            if owner == Overlord.PlayerFaction then
                priv.enemyAlertLast[zone.id] = nil
                priv.enemyAlertSkipUntil[zone.id] = nil
                priv.enemyAlertEmitted[zone.id] = nil
                self:CheckTotalVictoryFromSync()
            elseif owner == enemyFaction
                and ShouldAlertEnemyZoneCapture(oldStatusForLate, oldOwnerForLate, oldPreviousOwnerForLate, owner, zone) then
                PrintCaptureChatOnce(zone, owner, EffectiveCapturerNameForAlert(zone, zsCapturerName), ts)
            end
            ClearZsRelayAfterZsApply(zone, zone.status, zone.owner)
            return
        end
    end

    -- Donnee distante plus recente : on prend tout (owner deja defini plus haut).
    -- La fin directe d'un bail peut partager la seconde de son dernier heartbeat.
    -- 2.1.1 : nos propres ticks datent notre vague : une finale alliee qui la clot peut etre
    -- plus ancienne d'une seconde ou deux, comme un C (GuildFinalEndsLocalWave).
    if ts > localTs or (directRevertVerified and ts == localTs)
        or (status == "captured" and IsLocalAuthoritativeCapture(zone) and Overlord.CaptureLease
            and (Overlord.CaptureLease:GuildFinalEndsLocalWave(zone, owner, ts)
                or Overlord.CaptureLease:GroupFinalEndsLocalWave(zone, zsCapturerName, owner, ts))) then
        -- Protection : allie encore sur le disque - ignorer abandon/revert d'un partant.
        if AllyStillCapturingOnDisk(zone) then
            if status == "available" or status == "locked" then
                return
            end
            if status == "captured" and owner ~= Overlord.PlayerFaction then
                return
            end
        end

        -- Protection : si nous capturons physiquement pour notre faction,
        -- un ZS "in_progress" ennemi ne doit pas ecraser notre owner.
        -- La contestation se fait naturellement via ScanNearbyPlayers (nameplates).
        -- Sans ca, le owner est ecrase a la faction ennemie et le timer recule en permanence
        -- meme avec 0 ennemis visibles (bug "CONTESTE sans ennemis").
        if zone.isHolding and zone.owner == Overlord.PlayerFaction
            and status == "in_progress" and owner == enemyFaction then
            -- On ignore ce ZS : ne pas garder un zsRelayCapturerName ennemi d'une vague anterieure
            -- (sinon relais/alertes peuvent ressortir un nom apres coup).
            zone.zsRelayCapturerName = nil
            zone.zsRelayCapturerShard = nil
            return
        end

        -- Protection contestation/reprise locale autoritaire.
        -- Un observateur present sur le disque ne bloque plus le ZS du capteur officiel :
        -- sinon deux clients peuvent garder des timers differents selon leurs nameplates.
        if status == "in_progress" and owner == enemyFaction
            and holdTime > (zone.holdTimeElapsed or 0) then
            local playerInThisZone = false
            if zone.isHolding and zone.owner == enemyFaction then
                playerInThisZone = true
            elseif Overlord.Zones and Overlord.Zones.GetCurrentPlayerZone then
                local pz = Overlord.Zones:GetCurrentPlayerZone()
                if pz and pz.id == zone.id then
                    playerInThisZone = true
                end
            end
            if playerInThisZone and zone.holdAuthorityLocal then
                return
            end
        end

        -- Protection : capture confirmee ne regresse pas vers in_progress du meme proprio
        -- (ZS en retard) ; inclut status local locked/available (vue assaut front actif).
        if status == "in_progress" and zone.owner == owner
            and Overlord.Zones and Overlord.Zones.IsNetworkConfirmedCapture
            and Overlord.Zones:IsNetworkConfirmedCapture(zone) then
            return
        end

        -- Fantome : vieux tag Horde (ou timer deja a 100 %) qui ecrase notre capture confirmee.
        -- ts > capturedTime = nouvelle vague ennemie - on n'applique pas ce garde-fou.
        local loginUnconfirmed = Overlord.IsLoginZoneStateUnconfirmed
            and Overlord:IsLoginZoneStateUnconfirmed(zone)
        local staleAttackOpts = loginUnconfirmed and { capturedTime = 0 } or nil
        if ShouldRejectStaleEnemyAttackOnOurCapture(zone, status, owner, ts, holdTime, staleAttackOpts) then
            zone.zsRelayCapturerName = nil
            zone.zsRelayCapturerShard = nil
            return
        end

        -- NOTE : la protection prerequis (allControlled) a ete retiree ici intentionnellement.
        -- Elle bloquait les ZS in_progress REELS quand le client Horde avait encore la 9e zone
        -- marquee "in_progress" (pas encore "captured") au moment ou l'Alliance attaquait la
        -- capitale. Resultat : 0 alerte + zone bleue instantanee apres le message C final.
        -- Ancien buffer capturedTime+60s sur in_progress retire : causait des desyncs observateur.
        -- ShouldRejectStaleEnemyAttackOnOurCapture : ts > capturedTime seulement pour les vagues ennemies.

        -- Protection : une zone qui a ete capturee (capturedTime > 0) ne peut pas regresser
        -- vers available/locked via ZS. Seule une capture (message C) ou un in_progress ennemi
        -- peut changer l'etat. Corrige le bug ou un ZS d'un Horde ecrase nos captures.
        if (status == "available" or status == "locked")
            and zone.capturedTime and zone.capturedTime > 0 then
            -- Capture abandonnee sur zone deja prise : restaurer le defenseur (ex. Faldir Horde
            -- apres kill + depart Alliance), pas « Disponible » neutre si previousOwner manque.
            if zone.status == "in_progress" then
                local revertTo = Overlord.Zones:ResolveRevertOwnerAfterFailedCapture(zone)
                if revertTo then
                    zone.status = "captured"
                    zone.owner = revertTo
                    zone.previousOwner = nil
                    zone.isHolding = false
                    zone.isContested = false
                    zone.isPaused = false
                    zone.holdStartTime = nil
                    zone.holdTimeElapsed = 0
                    zone.killsCurrent = 0
                    CompleteAcceptedZsTerminal(zone, zone.status)
                    if Overlord.Zones and Overlord.Zones.ClearCaptureFinalUnattestedState then
                        Overlord.Zones:ClearCaptureFinalUnattestedState(zone)
                    end
                    zone.updatedAt = ts
                    Overlord.Zones:UpdateAvailableZones()
                    Overlord:MarkDirty()
                    if Overlord.UI then Overlord.UI:RequestRefresh() end
                    priv.enemyAlertEmitted[zone.id] = nil
                    priv.enemyAlertSkipUntil[zone.id] = nil
                end
            end
            return
        end

        -- Dernier point avant mutation pour une progression acceptee : le bail
        -- possede ainsi la base stable exacte et couvre tous les chemins actifs.
        if status == "in_progress" and not AdoptAcceptedProgress() then return end

        if zone.status == "in_progress" and owner ~= zone.owner then
            zone.isHolding = false
            zone.isContested = false
            -- Evite holdAuthorityLocal vrai alors que zone.owner alle / ennemi diverge du contexte autorite locale.
            zone.holdAuthorityLocal = nil
        end

        -- Sauvegarde le vrai proprietaire AVANT que le ZS ecrase zone.owner.
        -- Sinon, quand on entre contester une capture ennemie, Update()
        -- poserait previousOwner = ennemi (au lieu du vrai proprio d'origine), et le revert
        -- donne la zone a l'ennemi au lieu de restaurer l'etat correct.
        if status == "in_progress" and not zone.previousOwner then
            zone.previousOwner = zone.owner
        end

        -- Ne pas appliquer status sans owner valide pour captured (evite incohérence)
        if status == "captured" and not owner then
            return
        end
        if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived() end
        if oldStatus ~= status or oldOwner ~= owner then
            zone._observerDisplayHold = nil
        end
        zone.status = status
        -- Seul le capteur direct est responsable de cette vague pour l'anti-spoof.
        if status == "in_progress" and sender and progressDecision and progressDecision.direct then
            zone.lastZSSender = sender
        elseif status ~= "in_progress" then
            zone.lastZSSender = nil
        end
        zone.killsCurrent = math.max(kills, zone.killsCurrent or 0)
        -- in_progress + notre faction : regle de mise a jour du holdTimeElapsed.
        --
        -- CAPTURING (holdAuthorityLocal + !isPaused) : monotone (math.max) pour eviter
        -- que les ZS legerement en retard (math.floor, relais) fassent reculer le timer.
        --
        -- LOSING (holdAuthorityLocal + isPaused) : le joueur a quitte la zone, le timer
        -- decroit localement. La valeur locale est autorite ABSOLUE : ignorer tout holdTime
        -- distant. Sans ca, un allie sur le meme disque (timer croissant) ou un observateur
        -- qui interpole vers le haut repoussent le timer a chaque ZS (oscillation).
        --
        -- Observateur (pas holdAuthorityLocal) : accepter la valeur du capteur telle quelle.
        -- Le tri par timestamp (ts > localTs) garantit l'ordre.
        -- Les captures ennemies utilisent le hold distant tel quel (recul conteste, etc.).
        if status == "in_progress" and owner == Overlord.PlayerFaction then
            local deferOfficial = self:ShouldDeferToRemoteAllyCapturer(
                zone, zsCapturerName, progressDecision)
            if deferOfficial then
                zone.holdAuthorityLocal = nil
            end
            if zone.isPaused and zone.holdAuthorityLocal then
                -- LOSING : ignorer le holdTime distant, la decroissance locale fait autorite.
            elseif deferOfficial then
                -- Co-capture : un seul capteur officiel (9e champ ZS).
                zone.holdTimeElapsed = holdTime or 0
                if zone.isHolding then
                    zone.holdStartTime = GetTime() - (holdTime or 0)
                end
            elseif zone.holdAuthorityLocal then
                zone.holdTimeElapsed = math.max(holdTime or 0, zone.holdTimeElapsed or 0)
            else
                zone.holdTimeElapsed = holdTime or 0
                local ht = holdTime or 0
                if zone._observerDisplayHold and zone._observerDisplayHold > ht + 1 then
                    zone._observerDisplayHold = ht
                end
            end
        else
            zone.holdTimeElapsed = holdTime
        end
        self:StoreAllyOfficialCapturerFromZs(
            zone, status, owner, zsCapturerName, sender, zsCapturerShard, progressDecision)
        zone.updatedAt = ts
        self:ClearPointSyncLoginQuarantine(zone)
        if owner then
            zone.owner = owner
            -- capturedTime uniquement pour les captures confirmees : evite qu'un in_progress
            -- bloque la zone si la capture echoue (la protection capturedTime>0 rejetterait
            -- le ZS "available" qui suivrait, laissant la zone bloquee en in_progress)
            if status == "captured" then
                zone.capturedTime = ts
            end
        end
        StoreZsRelayCapturerFromZs(zone, status, owner, zsCapturerName, zsCapturerShard)
        if status == "in_progress" then
            if Overlord.Zones and Overlord.Zones.GetCapitalSiegeHoldRequired then
                zone.holdTimeRequired = Overlord.Zones:GetCapitalSiegeHoldRequired(zone, owner, remoteHoldParsed)
            elseif remoteHoldParsed then
                zone.holdTimeRequired = remoteHoldParsed
            end
            self:RebaseRemoteObserverDisplay(
                zone, holdTime, ts, zone.holdTimeRequired,
                oldStatus ~= status or oldOwner ~= owner,
                zsRelayedDisplayHold, zsRelayedDisplayAt)
        else
            zone._observerDisplayNetworkFloor = nil
            CompleteAcceptedZsTerminal(zone, status)
            if status == "captured" then
                CommitAcceptedZsFinal(zone)
            end
        end
        if status == "captured" then
            zone.isHolding = false
            -- 2.1.1 : la finale d'un allie peut clore notre vague (GuildFinalEndsLocalWave).
            zone.holdAuthorityLocal = nil
            zone.isContested = false
            zone.isPaused = false
            zone.holdTimeElapsed = 0
            zone.holdStartTime = nil
            zone._syncGateRemoteProgress = nil
            zone._syncGateRemoteProgressUntil = nil
            -- Check victoire totale (la derniere zone capturee par notre faction via ZS)
            if owner == Overlord.PlayerFaction then
                self:CheckTotalVictoryFromSync()
            end
        elseif status == "in_progress" then
            local syncGateRemoteProgress = owner == Overlord.PlayerFaction
                and (syncGateWasPending
                    or (Overlord.ShouldResetSyncedLocalCaptureProgress
                        and Overlord:ShouldResetSyncedLocalCaptureProgress()))
            if syncGateRemoteProgress then
                -- Apres login / instance, observer le timer allie mais ne pas le reprendre
                -- comme progression locale. Sinon un vieux ZS a 2:59 se termine en 1 tick.
                -- Un timer avance ne doit pas devenir autorite locale juste parce que
                -- le joueur revient sur le disque apres une sync.
                zone._syncGateRemoteProgress = true
                zone._syncGateRemoteProgressUntil = GetTime() + TUNING.SYNC_GATE_REMOTE_PROGRESS_SECONDS
            end
            -- Timer distant au seuil : ne pas trancher localement. Un observateur
            -- demande une confirmation reseau et attend un vrai C / ZS captured / ZA.
            local autoReq = zone.holdTimeRequired or 120
            MaybeRequestEnemyCaptureConfirmationFromZs(zone, owner, holdTime, autoReq, oldStatus, oldOwner)
            local playerZone = Overlord.Zones:GetCurrentPlayerZone()
            local inThisZone = playerZone and playerZone.id == zone.id
            -- Meme regle que ZoneControl: monture/vol/furtif = pas "sur le point" pour isHolding
            local blockPhys = Overlord.ZoneControl and Overlord.ZoneControl.IsPlayerInNonCaptureStateForSync
                and Overlord.ZoneControl:IsPlayerInNonCaptureStateForSync()
            if zone._syncGateRemoteProgressUntil and GetTime() >= zone._syncGateRemoteProgressUntil then
                zone._syncGateRemoteProgress = nil
                zone._syncGateRemoteProgressUntil = nil
            end
            local weAreCapturing = inThisZone
                and (not owner or owner == Overlord.PlayerFaction)
                and not blockPhys
                and not zone._syncGateRemoteProgress
                and (not Overlord.CanStartLocalCapture or Overlord:CanStartLocalCapture(zone, false))
            -- Ne pas ecraser isHolding si on est en phase LOSING (isPaused = timer decroit hors zone).
            -- Exception : sur le disque mais monte = pas une vraie participation ; debloquer isPaused.
            local forceReleaseHold = not weAreCapturing and blockPhys and inThisZone
            local wasHolding = zone.isHolding
            if zone.holdAuthorityLocal and zone.isHolding and not weAreCapturing and not forceReleaseHold then
                -- Autorite locale hors disque : forcer LOSING (evite isHolding=false avant le 1er tick Update).
                zone.isPaused = true
            elseif not (zone.isHolding and zone.isPaused) or forceReleaseHold then
                zone.isHolding = weAreCapturing
            end
            -- holdStartTime : ne set que si pas encore defini (premiere activation).
            -- Re-set a chaque ZS = CapHoldTimeIfNeeded croit qu'on vient d'arriver et cap
            -- systématiquement, meme apres 2 minutes de presence dans la zone.
            if zone.isHolding and not zone.holdAuthorityLocal
                and zone._observerDisplayNetworkFloor then
                zone.holdStartTime = GetTime() - zone._observerDisplayNetworkFloor
            elseif zone.isHolding and not zone.holdStartTime then
                zone.holdStartTime = GetTime()
            end
            -- Anti-exploit : cap holdTimeElapsed quand on devient capteur actif sur
            -- une NOUVELLE capture (oldStatus != in_progress). Evite qu'un ZS stale
            -- permette un instant-cap en entrant dans la zone.
            -- Si la capture etait deja in_progress (oldStatus == "in_progress"),
            -- le holdTimeElapsed provient du reseau (pas interpole depuis 6.3.0) :
            -- le capper inherite le vrai progres du capteur actif.
            local joinAllyCoCapture = self:ShouldDeferToRemoteAllyCapturer(
                zone, zsCapturerName, progressDecision)
                or (zone.zsOfficialCapturerName and zone.zsOfficialCapturerName ~= ""
                    and GetSelfCapturerFullName() and zone.zsOfficialCapturerName ~= GetSelfCapturerFullName())
            if zone.isHolding and not wasHolding and oldStatus ~= "in_progress"
                and not joinAllyCoCapture then
                local timeInZone = zone.holdStartTime and (GetTime() - zone.holdStartTime) or 0
                local maxHold = zone.holdTimeRequired or 120
                local capValue = math.min(timeInZone + 15, maxHold - 1)
                if (zone.holdTimeElapsed or 0) > capValue then
                    zone.holdTimeElapsed = capValue
                end
            end
            if not zone.isHolding then
                zone.isPaused = false
            end
            -- Confirmation alliee APRES weAreCapturing : le co-captureur sur le disque
            -- garde la phase orange jusqu'au vrai message final partage.
            MaybeRequestAllyCaptureConfirmationFromZs(
                zone, owner, holdTime, autoReq, syncGateRemoteProgress, zsCapturerName)
        elseif status == "available" or status == "locked" then
            zone.isHolding = false
            zone.isContested = false
            zone._syncGateRemoteProgress = nil
            zone._syncGateRemoteProgressUntil = nil
            local fixedOwner = Overlord.Zones:GetBaseZoneFixedOwner(zoneId)
            if fixedOwner then
                zone.owner = fixedOwner
                zone.status = "captured"
            elseif zone.capturedTime and zone.capturedTime > 0 then
                local revertTo = Overlord.Zones:ResolveRevertOwnerAfterFailedCapture(zone)
                if revertTo then
                    zone.status = "captured"
                    zone.owner = revertTo
                else
                    zone.owner = nil
                end
            else
                zone.owner = nil
            end
            if zone.status == "captured" then
                zone.previousOwner = nil
                if Overlord.Zones and Overlord.Zones.ClearCaptureFinalUnattestedState then
                    Overlord.Zones:ClearCaptureFinalUnattestedState(zone)
                end
            end
        end

        if zone.status == "in_progress" then
            self:BumpPrereqChainGrace(zone.id)
        end
        Overlord.Zones:UpdateAvailableZones()
        Overlord:MarkDirty()
        if loginUnconfirmed and Overlord.RefreshCaptureSyncVisuals then
            -- La quarantaine brute reste active, mais le bail valide doit
            -- remplacer immediatement SYNC par le vrai timer orange sur la carte.
            Overlord:RefreshCaptureSyncVisuals()
        elseif Overlord.UI then
            Overlord.UI:RequestRefresh()
        end

        -- Alerte : ennemi en train de capturer (anti-spam conteste : ZS A/H alternes)
        if status == "in_progress" and owner and owner == enemyFaction
            and self:CanEmitEnemyCaptureAlert(progressDecision) then
            -- L'orange direct reste reactif, mais une ressource irreversible exige
            -- trois temoins frais ou une position Blizzard exacte du capteur dans le cercle.
            if Overlord.CaptureLease and Overlord.CaptureLease.MaybeConsumeBarricade then
                Overlord.CaptureLease:MaybeConsumeBarricade(
                    zone, owner, zsCapturerName, progressDecision,
                    progressEffectEligible)
            end
            -- TryPrintEnemyCapturingAlert dedup lui-meme la vague ; l'appeler aussi quand l'etat local
            -- etait deja in_progress couvre les retours de voyage / reload sans alerte initiale.
            TryPrintEnemyCapturingAlert(zone, EffectiveCapturerNameForAlert(zone, zsCapturerName), ts)
        end
        -- Alerte : zone perdue sans phase in_progress visible (attaquant sans addon, cross-realm, etc.)
        -- La zone est passee directement de notre faction a l'ennemi via un ZS "captured".
        -- Le message C (OnReceiveCapture) couvre le cas normal ; ici on couvre le ZS seul.
        -- Condition : oldOwner etait notre faction (pas deja l'ennemi) pour eviter le doublon avec C.
        if status == "captured" and owner == enemyFaction
            and ShouldAlertEnemyZoneCapture(oldStatus, oldOwner, zone.previousOwner, owner, zone) then
            PrintCaptureChatOnce(zone, owner, EffectiveCapturerNameForAlert(zone, zsCapturerName), ts)
        end
        -- Reset le cooldown d'alerte si notre faction vient de recapturer la zone
        if status == "captured" and owner == Overlord.PlayerFaction then
            priv.enemyAlertLast[zone.id] = nil
            priv.enemyAlertSkipUntil[zone.id] = nil
            priv.enemyAlertEmitted[zone.id] = nil
        end

        -- Fin de vague "ennemi en train de capturer" : permet une nouvelle alerte au prochain tag.
        local wasEnemyPush = (oldStatus == "in_progress" and oldOwner == enemyFaction)
        local nowEnemyPush = (zone.status == "in_progress" and zone.owner == enemyFaction)
        if wasEnemyPush and not nowEnemyPush then
            priv.enemyAlertEmitted[zone.id] = nil
            priv.enemyAlertSkipUntil[zone.id] = nil
            -- Pas de chat ici : souvent un revert sync/observateur ; le vrai message part de ZoneControl sur le disque.
        end

        ClearZsRelayAfterZsApply(zone, zone.status, zone.owner)

    -- Meme timestamp : merge additif (max kills/holdTime)
    -- holdTime deja passe par CapHoldTimeIfNeeded en debut de fonction
    elseif ts == localTs then
        if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived() end
        local changed = false
        if status ~= "in_progress" then
            StoreZsRelayCapturerFromZs(zone, status, owner, zsCapturerName, zsCapturerShard)
        end

        -- Fin de capture recue dans la meme seconde que le dernier ZS in_progress.
        -- Sans cette promotion, un observateur qui a manque C reste orange jusqu'au prochain SR/ZA.
        if status == "captured" and owner and zone.status == "in_progress" then
            if AllyStillCapturingOnDisk(zone) and owner ~= Overlord.PlayerFaction then
                ClearZsRelayAfterZsApply(zone, zone.status, zone.owner)
                return
            end
            zone.status = "captured"
            zone.owner = owner
            zone.capturedTime = ts
            zone.updatedAt = ts
            zone.killsCurrent = math.max(kills, zone.killsCurrent or 0)
            zone.holdTimeElapsed = 0
            zone.isHolding = false
            zone.isContested = false
            zone.isPaused = false
            zone.holdAuthorityLocal = nil
            zone.holdStartTime = nil
            zone.previousOwner = nil
            zone.lastZSSender = nil
            CompleteAcceptedZsTerminal(zone, zone.status)
            CommitAcceptedZsFinal(zone)
            zone._syncGateRemoteProgress = nil
            zone._syncGateRemoteProgressUntil = nil
            if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived() end
            Overlord.Zones:UpdateAvailableZones()
            Overlord:MarkDirty()
            if Overlord.UI then Overlord.UI:RequestRefresh() end
            if owner == Overlord.PlayerFaction then
                priv.enemyAlertLast[zone.id] = nil
                priv.enemyAlertSkipUntil[zone.id] = nil
                priv.enemyAlertEmitted[zone.id] = nil
                self:CheckTotalVictoryFromSync()
            elseif owner == enemyFaction
                and ShouldAlertEnemyZoneCapture(oldStatus, oldOwner, oldPreviousOwner, owner, zone) then
                PrintCaptureChatOnce(zone, owner, EffectiveCapturerNameForAlert(zone, zsCapturerName), ts)
            end
            ClearZsRelayAfterZsApply(zone, zone.status, zone.owner)
            return
        end

        -- DESYNC FIX : meme timestamp mais owner different pour une zone captured.
        -- Cela arrive quand deux joueurs ont des SavedVariables divergentes avec le meme updatedAt.
        -- Resolution : capturedTime le plus recent gagne ; si egal, tie-break deterministe.
        if status == "captured" and owner and zone.owner and owner ~= zone.owner then
            local remoteCapturedTime = ts  -- Le ZS "captured" implique que ct = ts a l'emission
            local localCapturedTime = zone.capturedTime or 0
            local remoteWinsTie = remoteCapturedTime == localCapturedTime
                and remoteCapturedTime > 0
                and self:DeterministicCaptureTieOwner(zoneId, remoteCapturedTime) == owner
            if remoteCapturedTime > localCapturedTime or remoteWinsTie then
                -- Le ZS distant gagne : plus recent, ou tie-break stable a la meme seconde.
                zone.owner = owner
                zone.status = "captured"
                zone.capturedTime = remoteCapturedTime
                zone.isHolding = false
                zone.isContested = false
                zone.isPaused = false
                zone.holdStartTime = nil
                zone.previousOwner = nil
                CompleteAcceptedZsTerminal(zone, zone.status)
                CommitAcceptedZsFinal(zone)
                Overlord.Zones:UpdateAvailableZones()
                Overlord:MarkDirty()
                if Overlord.UI then Overlord.UI:RequestRefresh() end
                -- La capture elle-meme reste l'horloge canonique : utiliser time()
                -- ici rendrait le resultat dependant du moment ou chaque pair repare le tie.
                zone.updatedAt = remoteCapturedTime
                -- 2.3.0: no copy of the result. Every client settles the tie alone from
                -- the same final, and our copy (no wave of ours) was refused as legacy.
            end
            -- Si localCapturedTime > remoteCapturedTime, on garde notre version (deja plus recente)
            return
        end

        -- Changement de faction avec meme timestamp : la faction adverse a pris la releve.
        -- On doit ecraser le timer (pas max) et mettre a jour owner, sinon le timer reste
        -- bloque a l'ancienne valeur et l'affichage est incoherent (bug "timer bloque 1:05").
        local factionSwitched = (status == "in_progress" and owner and owner ~= zone.owner)
        if factionSwitched and owner == enemyFaction and oldOwner == Overlord.PlayerFaction
            and oldStatus == "captured"
            and ShouldRejectStaleEnemyAttackOnOurCapture(zone, status, owner, ts, holdTime, {
                defenderOwner = oldOwner,
                defenderStatus = oldStatus,
                capturedTime = zone.capturedTime,
            }) then
            ClearZsRelayAfterZsApply(zone, zone.status, zone.owner)
            return
        end
        if status == "in_progress" and owner == enemyFaction
            and zone.previousOwner == Overlord.PlayerFaction
            and ShouldRejectStaleEnemyAttackOnOurCapture(zone, status, owner, ts, holdTime, {
                defenderOwner = zone.previousOwner,
                defenderStatus = "captured",
                capturedTime = zone.capturedTime,
            }) then
            ClearZsRelayAfterZsApply(zone, zone.status, zone.owner)
            return
        end
        local progressWillApply = status == "in_progress"
            and (zone.status == "in_progress" or factionSwitched)
        if status == "in_progress" and not progressWillApply then
            return
        end
        if progressWillApply then
            if not AdoptAcceptedProgress() then return end
            StoreZsRelayCapturerFromZs(zone, status, owner, zsCapturerName, zsCapturerShard)
            if progressLeaseOpened then
                factionSwitched = true
                -- 2.4.0: the wave followed was replaced by this one, told in the same second
                -- (two players taking a capture over at once): AdoptRemote put the point back
                -- as it stood before the capture, date included, and a timer shown from that
                -- old date read full until the next tick.
                zone.updatedAt = math.max(tonumber(zone.updatedAt) or 0, ts)
            end
        end
        if factionSwitched then
            -- Sauvegarde previousOwner avant ecrasement (pour revert si abandon)
            if not zone.previousOwner then
                zone.previousOwner = zone.owner
            end
            zone.status = status
            zone.owner = owner
            zone.holdTimeElapsed = holdTime
            zone.isHolding = false
            zone.isContested = false
            zone.holdAuthorityLocal = nil
            zone.isPaused = false
            zone.holdStartTime = nil
            if status == "in_progress" and Overlord.Zones and Overlord.Zones.GetCapitalSiegeHoldRequired then
                zone.holdTimeRequired = Overlord.Zones:GetCapitalSiegeHoldRequired(zone, owner, remoteHoldParsed)
            elseif remoteHoldParsed then
                zone.holdTimeRequired = remoteHoldParsed
            end
            changed = true
            Overlord.Zones:UpdateAvailableZones()
            if Overlord.UI then Overlord.UI:RequestRefresh() end
            -- Alerte capture ennemie si la nouvelle faction est l'ennemi
            if owner == enemyFaction and oldOwner == Overlord.PlayerFaction
                and self:CanEmitEnemyCaptureAlert(progressDecision) then
                TryPrintEnemyCapturingAlert(zone, EffectiveCapturerNameForAlert(zone, zsCapturerName), ts)
            end
        else
            if kills > zone.killsCurrent then
                zone.killsCurrent = kills
                changed = true
            end
            -- Meme timestamp : aligner la capture ennemie sur le capteur officiel.
            -- Seule une autorite locale explicite peut bloquer une remontee du timer.
            if status == "in_progress" and owner == enemyFaction then
                local allowUpdate = true
                if holdTime > (zone.holdTimeElapsed or 0) then
                    -- Verifier si on est physiquement dans cette zone
                    local playerInThisZone = false
                    if zone.isHolding and zone.owner == enemyFaction then
                        playerInThisZone = true
                    elseif Overlord.Zones and Overlord.Zones.GetCurrentPlayerZone then
                        local pz = Overlord.Zones:GetCurrentPlayerZone()
                        if pz and pz.id == zone.id then
                            playerInThisZone = true
                        end
                    end
                    if playerInThisZone and zone.holdAuthorityLocal then
                        allowUpdate = false
                    end
                end
                if allowUpdate and (zone.holdTimeElapsed or 0) ~= holdTime then
                    zone.holdTimeElapsed = holdTime
                    changed = true
                end
            elseif status == "in_progress" and owner == Overlord.PlayerFaction
                and zone.isPaused and zone.holdAuthorityLocal then
                -- LOSING : le timer local decroit, ne pas le remonter avec un ZS allie meme ts.
            elseif holdTime > (zone.holdTimeElapsed or 0) then
                zone.holdTimeElapsed = holdTime
                changed = true
            end
            -- Meme ts : converger holdTimeRequired (ex. barricade / capitale recue avec le meme updatedAt)
            if status == "in_progress" then
                local mergedReq = (Overlord.Zones and Overlord.Zones.GetCapitalSiegeHoldRequired)
                    and Overlord.Zones:GetCapitalSiegeHoldRequired(zone, owner, remoteHoldParsed)
                    or remoteHoldParsed
                if mergedReq and mergedReq > (zone.holdTimeRequired or 120) then
                    zone.holdTimeRequired = mergedReq
                    changed = true
                end
            end
        end
        if changed then Overlord:MarkDirty() end

        -- Meme ts que le ZS precedent : si le paquet recu porte holdTime >= requis,
        -- demander une confirmation reseau. Ne pas utiliser l'interpolation observateur
        -- pour promouvoir localement en captured.
        if status == "in_progress" and zone.status == "in_progress" then
            if owner == enemyFaction and Overlord.CaptureLease
                and Overlord.CaptureLease.MaybeConsumeBarricade then
                Overlord.CaptureLease:MaybeConsumeBarricade(
                    zone, owner, zsCapturerName, progressDecision,
                    progressEffectEligible)
            end
            local autoReq = zone.holdTimeRequired or 120
            local ht = holdTime or 0
            if owner and owner ~= Overlord.PlayerFaction then
                MaybeRequestEnemyCaptureConfirmationFromZs(zone, owner, ht, autoReq, oldStatus, oldOwner)
            else
                MaybeRequestAllyCaptureConfirmationFromZs(zone, owner, ht, autoReq, false, zsCapturerName)
            end
        end

        -- Etat deja canonique a timestamp egal : final idempotent accepte.
        if status == "captured" and owner == zone.owner
            and zone.status ~= "in_progress"
            and (tonumber(zone.capturedTime) or 0) >= ts then
            CompleteAcceptedZsTerminal(zone, "captured")
            CommitAcceptedZsFinal(zone)
        end

        ClearZsRelayAfterZsApply(zone, zone.status, zone.owner)
    end
    -- Un certificat plus ancien du meme proprietaire est idempotent si l'etat
    -- local canonique le supersede deja ; sinon ts < localTs reste ignore.
    if ts < localTs and status == "captured" and owner == zone.owner
        and zone.status ~= "in_progress"
        and (tonumber(zone.capturedTime) or 0) >= ts then
        CompleteAcceptedZsTerminal(zone, "captured")
        CommitAcceptedZsFinal(zone)
    end
end

-- Recoit une liste compacte de zones avec proprietaire et timestamp (peer-to-peer cross-faction)
function Overlord.Sync:OnReceiveZoneAll(
    payload, sender, loginElectionClaimKey, runtimeElectionClaimKey)
    if not payload or payload == "" then return end
    if loginElectionClaimKey or runtimeElectionClaimKey then return end
    -- 1.8.2: the map of a client from before 1.7.0 is not taken.
    -- 2.2.0: a map news passed along the channel's member list by a contact speaks for an
    -- author we may never have heard (SyncDirectory VouchesMapNews).
    if self:IsOutdatedMapPeer(sender) and not (Overlord.ChannelDirectory
        and Overlord.ChannelDirectory.VouchesMapNews
        and select(2, pcall(Overlord.ChannelDirectory.VouchesMapNews, Overlord.ChannelDirectory,
            sender, payload)) == true) then
        NoteOutdated("outdatedMaps")
        return
    end
    -- Entries left by a map whose handling was cut short are not told with the next one.
    if #priv.mapCatchupNotice > 0 then priv.mapCatchupNotice = {} end
    local snapshotComplete = false
    local snapshotAtomic = false
    local snapshotGlobal = false
    -- 2.3.2: a "D" map is exact for the fronts it names only: it never ends the login
    -- quarantine or the capture gate, and counts as a map received only when we asked it.
    local snapshotWholeMap = true
    local zaSnapshotScope
    local zaSnapshotId, zaPageIndexRaw, zaPageCountRaw, zaPageBody =
        payload:match("^@([%w_-]+):(%d+):(%d+)|(.*)$")
    if payload:sub(1, 1) == "@" then
        if not zaSnapshotId or #zaSnapshotId > 40 then return end
        zaSnapshotScope = zaSnapshotId:match("^([GFPQD])%-%d+%-%d+$")
        if not zaSnapshotScope then return end
        local zaPageIndex = tonumber(zaPageIndexRaw)
        local zaPageCount = tonumber(zaPageCountRaw)
        if not zaPageIndex or not zaPageCount or zaPageIndex < 1
            or zaPageCount < 1 or zaPageIndex > zaPageCount
            or zaPageCount > self.ZA_SNAPSHOT_MAX_PAGES
            or #zaPageBody > self.ZA_SNAPSHOT_BODY_BYTES then return end

        local now = GetTime()
        local senderKey = tostring(sender or ""):lower()
        if senderKey == "" then return end
        priv.zaPendingSenderWindows:Prune(now, 8)
        for key, batch in pairs(priv.pendingZaSnapshotPages) do
            if now - (batch.lastAt or batch.createdAt or 0) > 45 then
                priv.pendingZaSnapshotPages[key] = nil
            end
        end
        local completedCount, oldestCompletedKey, oldestCompletedAt = 0, nil, nil
        for key, completedAt in pairs(priv.completedZaSnapshots) do
            if now - completedAt > 90 then
                priv.completedZaSnapshots[key] = nil
            else
                completedCount = completedCount + 1
                if not oldestCompletedAt or completedAt < oldestCompletedAt then
                    oldestCompletedKey, oldestCompletedAt = key, completedAt
                end
            end
        end
        if completedCount >= 64 and oldestCompletedKey then
            priv.completedZaSnapshots[oldestCompletedKey] = nil
        end

        local batchKey = senderKey .. "\31" .. zaSnapshotId
        if priv.completedZaSnapshots[batchKey] then return end
        local pendingZaSnapshot = priv.pendingZaSnapshotPages[batchKey]
        if not pendingZaSnapshot then
            local senderWindow = priv.zaPendingSenderWindows:Get(senderKey, now)
            if not senderWindow or now - (senderWindow.startedAt or 0) > 10 then
                senderWindow = { startedAt = now, count = 0 }
                if not priv.zaPendingSenderWindows:Remember(
                    senderKey, senderWindow, now, false) then return end
            end
            if senderWindow.count >= 4 then return end
            senderWindow.count = senderWindow.count + 1

            local pendingCount = 0
            local senderPendingCount, senderOldestKey, senderOldestAt = 0, nil, nil
            for key, batch in pairs(priv.pendingZaSnapshotPages) do
                pendingCount = pendingCount + 1
                local createdAt = batch.createdAt or 0
                if batch.senderKey == senderKey then
                    senderPendingCount = senderPendingCount + 1
                    if not senderOldestAt or createdAt < senderOldestAt then
                        senderOldestKey, senderOldestAt = key, createdAt
                    end
                end
            end
            if senderPendingCount >= 3 and senderOldestKey then
                priv.pendingZaSnapshotPages[senderOldestKey] = nil
                pendingCount = pendingCount - 1
            end
            -- Ne jamais laisser un sender evincer le lot d'une autre identite.
            if pendingCount >= 24 then return end
            pendingZaSnapshot = {
                createdAt = now,
                lastAt = now,
                senderKey = senderKey,
                pageCount = zaPageCount,
                receivedCount = 0,
                pages = {},
            }
            priv.pendingZaSnapshotPages[batchKey] = pendingZaSnapshot
            -- (2.3.2: "D", the differing fronts of our map only, is taken like a whole map.)
            if zaSnapshotScope == "G" or zaSnapshotScope == "Q" or zaSnapshotScope == "D" then
                self:NoteMapBatch(sender, "started", pendingZaSnapshot)
            end
            if (zaSnapshotScope == "G" or zaSnapshotScope == "D") and self:WasMapAsked(sender) then
                self:WatchMapBatch(sender, batchKey, pendingZaSnapshot, zaSnapshotId)
            end
        elseif pendingZaSnapshot.pageCount ~= zaPageCount then
            -- Meme sender/id avec deux tailles = equivocation, jeter tout le lot.
            priv.pendingZaSnapshotPages[batchKey] = nil
            priv.completedZaSnapshots[batchKey] = now
            return
        end

        local previousBody = pendingZaSnapshot.pages[zaPageIndex]
        if previousBody and previousBody ~= zaPageBody then
            priv.pendingZaSnapshotPages[batchKey] = nil
            priv.completedZaSnapshots[batchKey] = now
            return
        end
        if not previousBody then
            pendingZaSnapshot.pages[zaPageIndex] = zaPageBody
            pendingZaSnapshot.receivedCount = pendingZaSnapshot.receivedCount + 1
        end
        pendingZaSnapshot.lastAt = now
        if priv.mapNews and zaSnapshotScope == "P" then self:PostponeMapNews(zaPageBody) end
        local receivedCount = pendingZaSnapshot.receivedCount
        if receivedCount < zaPageCount then return end

        local assembledZaSnapshot = {}
        for pageIndex = 1, zaPageCount do
            local body = pendingZaSnapshot.pages[pageIndex]
            if body == nil then return end
            if body ~= "" then assembledZaSnapshot[#assembledZaSnapshot + 1] = body end
        end
        priv.pendingZaSnapshotPages[batchKey] = nil
        priv.completedZaSnapshots[batchKey] = now
        if zaSnapshotScope == "G" or zaSnapshotScope == "Q" or zaSnapshotScope == "D" then
            self:NoteMapBatch(sender, "complete")
        end
        payload = table.concat(assembledZaSnapshot, ",")
        if payload == "" then return end
        -- Tous les lots v2 (G/F/P/Q) sont atomiques jusqu'a validation. Q est une
        -- vue globale exacte emise par un client encore en quarantaine login.
        snapshotAtomic = true
        snapshotGlobal = zaSnapshotScope == "G" or zaSnapshotScope == "Q" or zaSnapshotScope == "D"
        snapshotComplete = snapshotGlobal
        snapshotWholeMap = zaSnapshotScope ~= "D"
    end

    -- Protocole territorial 9.6 uniquement : un ZA non page n'a ni identite de
    -- lot, ni scope, ni preuve d'ensemble exact. Il ne doit jamais retomber sur
    -- un merge zone par zone. Les replays d'election portent explicitement leur
    -- claim key et ont deja force snapshotAtomic ci-dessus.
    if not snapshotAtomic then return end
    -- 2.0.1 map news: is this the reply of a Battle.net friend of the other faction?
    priv.mapNewsSource = self:MapNewsSource(sender)

    -- The same validated snapshot again within 30 s (another elected sender, a
    -- relayed copy): nothing to apply, skip the whole parse (3-8 ms per map).
    self:PurgeZaFlipClaims()
    if payload == self._lastAcceptedZaPayload
        and GetTime() - (self._lastAcceptedZaAt or -math.huge) < 30
        and next(priv.zaFlipClaims) == nil then
        if snapshotGlobal then
            if snapshotWholeMap or self:WasMapAsked(sender) then self:NoteFullMapReceived(sender) end
            self:NoteMapBatch(sender, "same")
        end
        local betaNet = Overlord.Relay
        if betaNet and betaNet.stats then
            betaNet.stats.zaIdenticalSkipped = (betaNet.stats.zaIdenticalSkipped or 0) + 1
        end
        return
    end

    local changed = false
    local syncUseful = false
    local touchedInactiveFronts = {}
    local entries = self:OrderZoneAllEntries({ strsplit(",", payload) })

    local function ParseZoneAllEntry(entry)
        local zoneId, ownerCode, ts, ct = strsplit(":", entry)
        local rawCt = tonumber(ct)
        local normalizedCt = NormalizeRemoteTimestamp(ct)
        local validClockFields = rawCt ~= nil and rawCt >= 0
            and (rawCt <= 0 or normalizedCt ~= nil)
        ts = NormalizeRemoteTimestamp(ts)
        ct = normalizedCt or 0
        if (not ts or ts <= 0) and ct > 0 then ts = ct end
        local owner
        if ownerCode == "A" then owner = "Alliance"
        elseif ownerCode == "H" then owner = "Horde" end
        -- Canonicaliser AVANT les fingerprints, votes et dry-runs. Une capture
        -- historique A/H avec ct=0 equivaut a ct=ts ; N ne porte jamais de ct.
        if owner then
            if ct <= 0 and ts and ts > 0 then ct = ts end
            if ct > 0 then ts = ct end
        elseif ownerCode == "N" then
            if rawCt ~= 0 then validClockFields = false end
            ct = 0
        end
        local validOwnerCode = (owner ~= nil or ownerCode == "N") and validClockFields
        -- (Last: the capture date as written, NormalizeRemoteTimestamp may bring it to our clock.)
        return zoneId, ownerCode, ts, ct, owner, validOwnerCode, (rawCt or 0) > 0 and rawCt or ct
    end

    -- Garde des basculements : seulement si un trafic en direct a ete vu
    -- recemment (sinon aucune zone ne peut etre "surprise", et le controle est
    -- evite pour toute la carte).
    local heldFlips, confirmedFlips = {}, {}
    local zaGuardActive = priv.liveZoneLastAt ~= nil
        and GetTime() - priv.liveZoneLastAt <= 300

    -- Preflight complet avant toute mutation : un snapshot assemble et valide
    -- applique ensuite territoires et capitales dans un seul commit atomique.
    local zaVerifiedEntries = {}
    local seenZaZoneIds = {}
    local snapshotConsensusComplete = snapshotAtomic
    local loginPairRepairMode = false
    local runtimeGlobalRepairMode = false
    local loginPairApplyMask = {}
    local preserveRemoteLeaseMask = {}
    -- Entree seulement plus ancienne que l'etat local : on l'ecarte au lieu de
    -- rejeter tout le lot. Deux clients qui ont chacun rate une capture differente
    -- se bloquaient sinon indefiniment. La vue finale garde l'owner local.
    local staleSkipMask = {}
    local expectedGlobalZoneIds = {}
    local expectedGlobalZoneCount = 0
    if snapshotGlobal then
        -- 2.3.2: a "D" map holds whole fronts: every point of each front it names, nothing else.
        local frontsOnly = zaSnapshotScope == "D" and self:FrontsOfZaEntries(entries) or nil
        for _, knownZone in ipairs(CollectSrResponseZones()) do
            if knownZone and knownZone.id and not expectedGlobalZoneIds[knownZone.id]
                and (zaSnapshotScope ~= "D" or (frontsOnly and frontsOnly[knownZone.id])) then
                expectedGlobalZoneIds[knownZone.id] = true
                expectedGlobalZoneCount = expectedGlobalZoneCount + 1
            end
        end
        if expectedGlobalZoneCount == 0 or #entries ~= expectedGlobalZoneCount then
            snapshotConsensusComplete = false
        end
    end
    for entryIndex, entry in ipairs(entries) do
        local zoneId, ownerCode, ts, ct, owner, validOwnerCode, writtenCt = ParseZoneAllEntry(entry)
        local stateZoneForVote = zoneId and ((Overlord.Zones and Overlord.Zones:GetZone(zoneId))
            or (Overlord.Fronts and select(1, Overlord.Fronts:GetZone(zoneId))))
        local knownZone = stateZoneForVote
            or (zoneId and Overlord.Fronts and Overlord.Fronts:IsKnownZoneId(zoneId))
        local validEntry = ts and ts > 0 and validOwnerCode and knownZone
            and not (ownerCode == "N"
                and Overlord.Zones:GetBaseZoneFixedOwner(zoneId) ~= nil)
        -- Un N non prouve face a une capture locale vient le plus souvent d'un
        -- emetteur qui n'a jamais appris cette capture : l'ecarter (jamais
        -- l'appliquer) au lieu de rejeter tout le lot et ses zones fraiches.
        if validEntry and ownerCode == "N"
            and not CanNeutralZaReplaceCanonicalCapture(zoneId, stateZoneForVote, ts) then
            staleSkipMask[entryIndex] = true
        end
        -- One front per day: a point held since a day its front was closed is left out, the rest
        -- of the map is taken.
        local fronts = Overlord.Fronts
        local closedEntry = validEntry and owner and fronts and fronts.IsEntryOpen
            and not (fronts:IsEntryOpen(zoneId, owner, writtenCt) and fronts:IsEntryOpen(zoneId, owner, ct))
        if closedEntry then staleSkipMask[entryIndex] = true end
        -- Basculement surprenant pendant un suivi en direct : garde locale jusqu'a
        -- une seconde source (voir IsSuspiciousZaFlip).
        if zaGuardActive and validEntry and owner and stateZoneForVote and not closedEntry then
            local held, confirmed = self:IsSuspiciousZaFlip(zoneId, stateZoneForVote, owner, ct, sender)
            if held then
                staleSkipMask[entryIndex] = true
                heldFlips[#heldFlips + 1] = { zoneId = zoneId, owner = owner, ct = tonumber(ct) or 0 }
            elseif confirmed then
                confirmedFlips[zoneId] = true
            end
        end
        if validEntry then
            validEntry = not IsStaleCampaignTimestamp(ts)
            -- 2.1.0: dated between a 2.0.8 client's week start and ours: the entry is
            -- refused, not the map (every neutral zone of its map is dated so).
            if not validEntry and Overlord:IsStampInBetaWeekGap(ts) then
                validEntry = true
                staleSkipMask[entryIndex] = true
            -- Truce and post-victory guards refuse the entry, not the map (the refused
            -- value stays local): a peer that had not learnt a victory yet, or a
            -- phantom-victory epoch, got every map refused for the truce or the week,
            -- other fronts included. Winner stamp advanced during the truce: same.
            elseif validEntry and (ShouldRejectStaleTruceResetZone(zoneId, ts)
                or ShouldRejectPostVictoryZoneOwner(zoneId, owner, "captured", ts, "ZA")
                or (owner and ShouldRejectFrontTruceZoneChange(zoneId, owner, "captured", ct))
                or Overlord:IsBetaWeekCapitalCertificate(zoneId, owner, ct)) then
                staleSkipMask[entryIndex] = true
            end
        end
        local previousIndex = zoneId and seenZaZoneIds[zoneId]
        if previousIndex then
            validEntry = false
            zaVerifiedEntries[previousIndex] = false
            snapshotConsensusComplete = false
        elseif zoneId then
            seenZaZoneIds[zoneId] = entryIndex
        end
        if snapshotGlobal and not expectedGlobalZoneIds[zoneId] then
            validEntry = false
            snapshotConsensusComplete = false
        end
        -- ZA revient a une convergence mono-source : le sender fournit un lot
        -- complet, pagine, anti-equivocation, borne a la campagne et valide par
        -- freshness. Le quorum territorial ne fait plus partie de l'acceptation.
        zaVerifiedEntries[entryIndex] = validEntry == true
        if snapshotAtomic and not zaVerifiedEntries[entryIndex] then
            snapshotConsensusComplete = false
        end
    end
    if snapshotGlobal then
        for expectedZoneId in pairs(expectedGlobalZoneIds) do
            if not seenZaZoneIds[expectedZoneId] then
                snapshotConsensusComplete = false
                break
            end
        end
    end

    -- Les anciennes elections ZA dependaient des paquets vus par ce recepteur.
    -- Un lot atomique direct qui ne passe pas toutes les gardes echoue ferme ;
    -- une prochaine reponse SR complete retentera sans vote ni carte synthetique.
    if snapshotAtomic and snapshotConsensusComplete == false then
        if snapshotGlobal then self:NoteMapBatch(sender, "refused") end
        return
    end
    -- Lot valide : les basculements tenus deviennent des demandes datees des
    -- maintenant, meme si le dry-run ci-dessous refuse le lot (sinon la limite de
    -- 5 min ne demarrerait jamais pour une zone en siege continu). A confirmation
    -- only releases its claim once the map is accepted (below): a map refused by the
    -- dry run (e.g. while we capture elsewhere) restarted the 5-minute hold.
    if #heldFlips > 0 then
        self:CommitZaFlipClaims(heldFlips, {}, sender)
        heldFlips = {}
    end

    -- Dry-run conservateur des lots v2. Le commit ne commence que si chaque
    -- entree peut converger depuis l'etat local actuel et si une capitale prise
    -- est valide dans la vue finale du lot entier.
    local heldEntries
    if snapshotAtomic and snapshotConsensusComplete then
        local stagedEntries = {}
        for entryIndex, entry in ipairs(entries) do
            local zoneId, ownerCode, ts, ct, owner = ParseZoneAllEntry(entry)
            local stateZone = Overlord.Zones:GetZone(zoneId)
                or (Overlord.Fronts and select(1, Overlord.Fronts:GetZone(zoneId)))
            stagedEntries[#stagedEntries + 1] = {
                zoneId = zoneId, ownerCode = ownerCode, owner = owner,
                ts = ts, ct = ct, zone = stateZone, entryIndex = entryIndex,
            }

            if not zaVerifiedEntries[entryIndex] or not stateZone then
                snapshotConsensusComplete = false
                break
            end

            local loginUnconfirmed = Overlord.IsLoginZoneStateUnconfirmed
                and Overlord:IsLoginZoneStateUnconfirmed(stateZone)
            stagedEntries[#stagedEntries].loginUnconfirmed = loginUnconfirmed
            -- A dated save of this campaign is compared like a confirmed capture.
            local stateUnconfirmed = (loginUnconfirmed and not self:LoginSaveKeepsItsDate(stateZone))
                or stateZone._captureFinalUnattested or runtimeGlobalRepairMode
            local localCapturedAt = stateUnconfirmed and 0
                or (tonumber(stateZone.capturedTime) or 0)
            local localCanonicalTs = stateUnconfirmed and 0 or math.max(
                tonumber(stateZone.updatedAt) or 0, localCapturedAt)

            -- ZA transporte le socle stable sous le timer ZS. La premiere passe
            -- note seulement exact/mismatch ; la vue staged globale decide ensuite
            -- si la wave reste valide, doit etre rebasee ou doit etre fermee.
            local preserveRemoteLease = false
            if stateZone.status == "in_progress"
                and stateZone._remoteCaptureLease
                and not stateZone.holdAuthorityLocal then
                -- Comparaison locale uniquement : pendant la gate login, le ZS
                -- conserve volontairement _loginSyncUnconfirmed. Autoriser ici
                -- la lecture de son socle stable ne lui donne aucune voix ZA ;
                -- cela evite de rejeter le lot exact et de masquer l'orange.
                local localPart = self:BuildZoneAllSnapshotPart(stateZone, true)
                local remotePart = table.concat({
                    zoneId, ownerCode, tostring(ts), tostring(ct),
                }, ":")
                if not localPart or localPart ~= remotePart then
                    preserveRemoteLeaseMask[entryIndex] = "mismatch"
                    do
                        local base = stateZone._remoteCaptureLease.base
                        local baseAt = tonumber(base and base.capturedTime) or 0
                        -- 1.8.2: an owner older than the capture under the wave is a
                        -- stale entry, refused like one below (the wave and its base
                        -- stay). When that older owner was the attacker's, the map
                        -- "proved" the assault impossible (target already his): the
                        -- wave was closed and the zone went back to him at the old
                        -- date, losing the capture made since.
                        if owner and ct < baseAt then staleSkipMask[entryIndex] = true end
                    end
                elseif stateZone._captureFinalUnattested
                    or (Overlord.CaptureLease.RemoteStableNeedsCanonicalRebase
                        and Overlord.CaptureLease:RemoteStableNeedsCanonicalRebase(
                            stateZone, ownerCode, owner, ts, ct)) then
                    -- Le wire est exact mais le socle brut est ancien (final
                    -- visuel, owner sans horloge, N:0). Ce n'est pas un conflit.
                    preserveRemoteLeaseMask[entryIndex] = "base_cleanup"
                else
                    preserveRemoteLeaseMask[entryIndex] = "exact"
                end
                preserveRemoteLease = true
            end

            -- Une capture locale encore active est l'unique autorite physique :
            -- aucun snapshot ne peut terminer une partie du lot autour d'elle.
            -- 2.0.1: only the point we are capturing keeps its local state (the commit
            -- below never touches it). The whole map used to be refused here: a player
            -- who chains captures refused every map for as long as he captured, and
            -- finished points and sieges on a map that lacked the enemy's captures.
            local heldLocally = not preserveRemoteLease
                and stateZone.status == "in_progress" and stateZone.isHolding
                and stateZone.owner == Overlord.PlayerFaction
            if heldLocally then
                -- (An entry no other guard refused may move the owner under our capture, below.)
                if not staleSkipMask[entryIndex] and owner and Overlord.CaptureLease.MoveLocalBase then
                    heldEntries = heldEntries or {}
                    heldEntries[#heldEntries + 1] = { zone = stateZone, owner = owner, ct = ct }
                end
                staleSkipMask[entryIndex] = true
            end

            local skipPairMutation = preserveRemoteLease or heldLocally
            if loginPairRepairMode then
                if loginUnconfirmed then
                    loginPairApplyMask[entryIndex] = true
                else
                    loginPairApplyMask[entryIndex] = false
                    skipPairMutation = true
                    local localPart = self:BuildZoneAllSnapshotPart(stateZone, false)
                    local remotePart = table.concat({
                        zoneId, ownerCode, tostring(ts), tostring(ct),
                    }, ":")
                    if localPart ~= remotePart then
                        snapshotConsensusComplete = false
                        break
                    end
                end
            else
                loginPairApplyMask[entryIndex] = true
            end

            local staleEntry = false
            if not skipPairMutation and ownerCode == "N" then
                local neutralIdempotent = not stateZone.owner
                    and ts >= localCanonicalTs and stateZone.status ~= "in_progress"
                local neutralCanApply = stateZone.status ~= "in_progress"
                    and ts > localCanonicalTs
                staleEntry = not neutralIdempotent and not neutralCanApply
            elseif not skipPairMutation and stateZone.status == "in_progress" then
                -- La branche de commit ne promeut un timer observe qu'avec une
                -- capturedTime strictement plus recente.
                staleEntry = ct <= localCapturedAt or ts <= localCanonicalTs
            elseif not skipPairMutation and stateZone.owner
                and stateZone.owner ~= owner and not stateUnconfirmed then
                local captureWins = ct > 0 and (localCapturedAt <= 0
                    or ct > localCapturedAt
                    or (ct == localCapturedAt
                        and self:DeterministicCaptureTieOwner(zoneId, ct) == owner))
                staleEntry = not captureWins or (localCapturedAt <= 0 and ts < localCanonicalTs)
            end
            -- 1.8.2: a zone nobody holds on our map takes any dated capture (the
            -- campaign and truce bounds are checked above). Its last update is not
            -- a capture date: an assault given up there after a capture we had
            -- missed, or a neutral entry merged from someone who did, made that
            -- capture older than "our" zone for good, and the newer stamp spread
            -- with every map to the whole side that had missed it.
            if staleEntry or staleSkipMask[entryIndex] then
                -- An entry refused by a guard (unproven N, held flip, truce or victory)
                -- on an orange zone builds no lease plan: the zone keeps its wave,
                -- staged at its base. Staged at the attacker's overlay, its plan was
                -- impossible and the whole map was rejected (or, for a truce, a close
                -- restored the refused value). staleEntry is never set on such a zone
                -- (skipPairMutation), so only these guards get here.
                local refusedLease = staleSkipMask[entryIndex]
                    and stateZone.status == "in_progress" and not stateZone.holdAuthorityLocal
                    and stateZone._remoteCaptureLease or nil
                staleSkipMask[entryIndex] = true
                if refusedLease then
                    preserveRemoteLeaseMask[entryIndex] = nil
                    stagedEntries[#stagedEntries].owner = refusedLease.base and refusedLease.base.owner
                elseif heldLocally then
                    -- Staged at the owner under our own assault, like a followed one.
                    stagedEntries[#stagedEntries].owner = stateZone.previousOwner
                else
                    stagedEntries[#stagedEntries].owner = stateZone.owner
                end
            end
        end

        if snapshotConsensusComplete then
            for _, staged in ipairs(stagedEntries) do
                if staged.zone and staged.zone.status == "in_progress"
                    and staged.zone._remoteCaptureLease
                    and not staged.zone.holdAuthorityLocal
                    and not staleSkipMask[staged.entryIndex] then
                    -- Une carte peut prouver que la wave est terminee : elle donne la
                    -- cible a l'attaquant, avec une capture datee. Fermer sur le socle
                    -- ZA certifie ; l'overlay n'a aucun droit de veto.
                    -- 2.0.1: it is the only proof (the map gives the target to the
                    -- attacker with a dated capture). Another one closed the wave
                    -- when the merged map lacked the attacker's chain: a receiver that
                    -- had not learnt the attacker's captures (the usual case across
                    -- factions) cut its own alert and timer, and ignored the wave's ticks
                    -- for ten minutes. A capturer is never judged on the receiver's map.
                    -- 2.0.1: a partial map closes it on the same proof when the capture
                    -- is dated after the wave was first seen here (the wave's own
                    -- outcome, whose final did not reach us). Our map news are partial
                    -- maps: on a client that still followed the siege, the capture they
                    -- announced was dropped and the point went back to the defender
                    -- when the wave timed out.
                    -- 2.12.1: even before this siege could have reached its hold: his side took
                    -- the point on another layer. Left out, the siege given up put the former
                    -- owner back here only.
                    if (snapshotComplete or Overlord.CaptureLease:MapEntryPostdates(
                            staged.zone, staged.ct, true)) and (staged.owner ~= nil
                            and staged.owner == staged.zone._remoteCaptureLease.owner) then
                        if preserveRemoteLeaseMask[staged.entryIndex] == "mismatch"
                            or preserveRemoteLeaseMask[staged.entryIndex]
                                == "base_cleanup" then
                            preserveRemoteLeaseMask[staged.entryIndex] = "rebase_close"
                        else
                            preserveRemoteLeaseMask[staged.entryIndex] = "close"
                        end
                    elseif preserveRemoteLeaseMask[staged.entryIndex] == "mismatch" then
                        if staged.loginUnconfirmed and snapshotComplete then
                            preserveRemoteLeaseMask[staged.entryIndex] = "rebase"
                        elseif staged.owner ~= nil
                            and staged.owner ~= staged.zone._remoteCaptureLease.owner
                            and Overlord.CaptureLease:MapEntryPostdates(staged.zone, staged.ct) then
                            -- 2.0.1: the defender's capture is newer than the one under
                            -- the wave: the wave stays, on that capture. It was dropped,
                            -- and a wave that ended without a capture put the older one
                            -- back until a later whole map. 2.12.1: also when it is dated
                            -- inside the wave: all layers share one map, he took the point
                            -- on another one meanwhile (left out, the wave given up put
                            -- the former owner back here only). The wave's own final is
                            -- dated later still and ends it as before.
                            preserveRemoteLeaseMask[staged.entryIndex] = "cleanup"
                        else
                            -- The two maps disagree on this orange zone only (one side
                            -- missed a capture there): keep its wave, apply the rest.
                            -- Rejecting the whole map left every other zone unrepaired
                            -- (and pulled again) for as long as the wave lasted.
                            preserveRemoteLeaseMask[staged.entryIndex] = "preserve"
                        end
                    elseif preserveRemoteLeaseMask[staged.entryIndex] == "base_cleanup"
                        and snapshotComplete then
                        -- Le G exact certifie le socle : nettoyer l'ancien final
                        -- sans toucher a l'identite, au TTL ni aux preuves de la wave.
                        preserveRemoteLeaseMask[staged.entryIndex] = "cleanup"
                    else
                        preserveRemoteLeaseMask[staged.entryIndex] = "preserve"
                    end
                    preserveRemoteLeaseMask[staged.entryIndex] =
                        Overlord.CaptureLease:PrepareRemoteStablePlan(
                            staged.zoneId, staged.ownerCode, staged.owner,
                            staged.ts, staged.ct,
                            preserveRemoteLeaseMask[staged.entryIndex])
                    if not preserveRemoteLeaseMask[staged.entryIndex]
                        or not Overlord.CaptureLease:ValidateRemoteStablePlan(
                            preserveRemoteLeaseMask[staged.entryIndex]) then
                        snapshotConsensusComplete = false
                        break
                    end
                    if preserveRemoteLeaseMask[staged.entryIndex].close
                        and preserveRemoteLeaseMask[staged.entryIndex].frontId
                        and Overlord.Fronts.activeFrontId
                            ~= preserveRemoteLeaseMask[staged.entryIndex].frontId then
                        touchedInactiveFronts[
                            preserveRemoteLeaseMask[staged.entryIndex].frontId] = true
                    end
                end

                -- 1.8.2: a taken capital is an entry like any other, ordered by its
                -- capture date. The whole map used to be refused whenever its final
                -- view held a taken capital next to a zone of that front not owned
                -- by the conqueror. That never happens on maps that agree, but two
                -- sides that each missed captures of the other are exactly there (a
                -- capital taken by a player whose map lacked the defenders' last
                -- captures, 2026-10-10 on Durotar): from then on every client that
                -- knew the capture refused every map and served maps everyone
                -- refused, on every front, and the two sides never met again. A
                -- capital can no longer start a victory from a map alone (1.7.0),
                -- and a surprising flip still waits for a second source.
            end
        end
    end
    -- Un lot moderne ne touche rien tant que chacune de ses zones n'a pas passe
    -- la validation atomique.
    if snapshotAtomic and not snapshotConsensusComplete then
        if snapshotGlobal then self:NoteMapBatch(sender, "refused") end
        return
    end
    if next(confirmedFlips) ~= nil then self:CommitZaFlipClaims({}, confirmedFlips, sender) end
    self._lastAcceptedZaPayload, self._lastAcceptedZaAt = payload, GetTime()
    -- 2.0.1 map news: what a partial map heard first-hand on our channel states, our
    -- channel has heard.
    if zaSnapshotScope == "P" and Overlord.Relay and Overlord.Relay.IsDirectChannelDispatch
        and (Overlord.Relay:IsDirectChannelDispatch()
            or (Overlord.Relay.IsDirectGroupDispatch and Overlord.Relay:IsDirectGroupDispatch()))
        and not (Overlord.Relay.IsTargetedDispatch and Overlord.Relay:IsTargetedDispatch()) then
        pcall(self.DropHeardMapNews, self, entries, staleSkipMask)
    end
    if snapshotGlobal then self:NoteMapBatch(sender, "accepted") end
    -- Carte globale validee : le relais n'a pas besoin de redemander la carte a
    -- chaque nouveau pair entendu dans la foulee. Une carte rejetee, ou dont chaque
    -- zone etait plus ancienne que la notre, ne compte pas.
    if snapshotGlobal and (snapshotWholeMap or self:WasMapAsked(sender)) then
        for entryIndex = 1, #entries do
            if not staleSkipMask[entryIndex] then
                self:NoteFullMapReceived(sender)
                break
            end
        end
    end

    -- Au moins une zone avec owner : rejeter les ts d'ancienne campagne (bloc dominated, localTs==0)
    local hasAnyLocalData = false
    for _, z in ipairs(Overlord.ZoneDatabase) do
        if z.owner then hasAnyLocalData = true; break end
    end

    priv.mapNewsBefore = priv.mapNewsSource and self:SafeMapNewsView(entries) or nil
    -- 2.12.1: the point we are capturing keeps our capture, on the newest owner the map names.
    if heldEntries then
        for _, held in ipairs(heldEntries) do
            Overlord.CaptureLease:MoveLocalBase(held.zone, held.owner, held.ct)
        end
    end

    for entryIndex, entry in ipairs(entries) do
        -- 4e champ (capturedTime) optionnel pour retro-compat avec anciens clients
        local zoneId, ownerCode, ts, ct, owner = ParseZoneAllEntry(entry)
        local zaClaimVerified = zaVerifiedEntries[entryIndex] == true
        local zaEntryAccepted = zaClaimVerified
            and (not loginPairRepairMode or loginPairApplyMask[entryIndex] == true)
            and not preserveRemoteLeaseMask[entryIndex]
            and not staleSkipMask[entryIndex]
        if zaClaimVerified and preserveRemoteLeaseMask[entryIndex] then
            -- Le plan reste detache jusqu'a la fin des autres commits, dont les
            -- chemins login historiques peuvent encore refuser une application.
            syncUseful = true
        end
        local loginWinnerApplied = false
        if zaEntryAccepted and loginPairRepairMode then
            local applied, appliedFrontId = self:ApplyLoginElectedZoneSnapshot(
                zoneId, ownerCode, owner, ts, ct)
            if not applied then return end
            if appliedFrontId and Overlord.Fronts.activeFrontId ~= appliedFrontId then
                touchedInactiveFronts[appliedFrontId] = true
            end
            changed = true
            syncUseful = true
            loginWinnerApplied = true
        end
        if zaEntryAccepted and not loginWinnerApplied then
            -- ZA est un snapshot : seul capturedTime prouve une capture recente.
            -- updatedAt peut etre frais pour un etat ancien et ne doit pas creer d'activite.
            if not loginPairRepairMode and not runtimeGlobalRepairMode and ct > 0
                and Overlord.FrontActivity and Overlord.FrontActivity.RecordByZoneRef then
                -- La fin de treve re-horodate la conquete (zones a l'epoch, capitale gardee
                -- une seconde apres) : pas une capture.
                local _, activityFront = Overlord.Fronts:GetZone(zoneId)
                local releaseEpoch = activityFront and OverlordDB and OverlordDB.frontTruceResetEpoch
                    and tonumber(OverlordDB.frontTruceResetEpoch[activityFront.id]) or 0
                -- 2.0.2: a client that was away for the truce holds no such record (truce
                -- ends are no longer announced): the front's last victory dates the same
                -- truce end, to the five seconds two clients may differ on a victory (and
                -- one more for the kept capital).
                local lastVictory = activityFront and Overlord.Zones.GetPreviousFrontVictoryTs
                    and Overlord.Zones:GetPreviousFrontVictoryTs(activityFront.id) or 0
                local derivedEpoch = lastVictory > 0 and lastVictory + (Overlord.Zones.GetVictoryCooldownSeconds
                    and tonumber(Overlord.Zones:GetVictoryCooldownSeconds(lastVictory)) or 900) or 0
                if ct ~= releaseEpoch and ct ~= releaseEpoch + 1
                    and not (derivedEpoch > 0 and ct >= derivedEpoch - 5 and ct <= derivedEpoch + 6) then
                    Overlord.FrontActivity:RecordByZoneRef(zoneId, nil, ct)
                end
            end
            local zone = Overlord.Zones:GetZone(zoneId)
            if ownerCode == "N" then
                -- Etat neutre explicite : CanNeutralZaReplaceCanonicalCapture a
                -- deja exige une frontiere de campagne ou un tombstone de reset.
                -- Une capitale ne peut jamais devenir neutre.
                local neutralZone, neutralFront = zone, nil
                if Overlord.Fronts then
                    local resolvedZone, resolvedFront = Overlord.Fronts:GetZone(zoneId)
                    neutralZone = neutralZone or resolvedZone
                    neutralFront = resolvedFront
                end
                local fixedOwner = Overlord.Zones:GetBaseZoneFixedOwner(zoneId)
                local neutralLoginUnconfirmed = neutralZone
                    and Overlord.IsLoginZoneStateUnconfirmed
                    and Overlord:IsLoginZoneStateUnconfirmed(neutralZone)
                local neutralStateUnconfirmed = neutralLoginUnconfirmed
                    or (neutralZone and neutralZone._captureFinalUnattested)
                    or runtimeGlobalRepairMode
                local localCanonicalTs = neutralStateUnconfirmed and 0
                    or (neutralZone and math.max(
                        tonumber(neutralZone.updatedAt) or 0,
                        tonumber(neutralZone.capturedTime) or 0) or 0)
                local localHolding = neutralZone and neutralZone.status == "in_progress"
                    and neutralZone.isHolding and neutralZone.owner == Overlord.PlayerFaction
                if neutralZone and not fixedOwner and not localHolding and ts > localCanonicalTs then
                    if Overlord.CaptureLease and Overlord.CaptureLease.Complete then
                        Overlord.CaptureLease:Complete(neutralZone)
                    end
                    if Overlord.Zones.ClearCaptureFinalUnattestedState then
                        Overlord.Zones:ClearCaptureFinalUnattestedState(neutralZone)
                    end
                    neutralZone.owner = nil
                    neutralZone.previousOwner = nil
                    neutralZone.capturedTime = nil
                    neutralZone.status = "locked"
                    neutralZone.updatedAt = ts
                    neutralZone.isHolding = false
                    neutralZone.holdAuthorityLocal = nil
                    neutralZone.isContested = false
                    neutralZone.isPaused = false
                    neutralZone.holdTimeElapsed = 0
                    neutralZone.holdStartTime = nil
                    neutralZone.holdTimeRequired = 120
                    if neutralFront and Overlord.Fronts.activeFrontId ~= neutralFront.id then
                        touchedInactiveFronts[neutralFront.id] = true
                    end
                    changed = true
                elseif neutralZone and not fixedOwner and not localHolding
                    and not neutralZone.owner and ts >= localCanonicalTs then
                    neutralZone._loginSyncUnconfirmed = nil
                    syncUseful = true
                end
            else
            -- Apres validation ZA, un timer orange purement observe peut etre termine
            -- avec une capturedTime plus recente. La capture locale encore tenue
            -- reste protegee par la branche isHolding ci-dessous et par le dry-run.
            if zone then
                local loginUnconfirmed = Overlord.IsLoginZoneStateUnconfirmed
                    and Overlord:IsLoginZoneStateUnconfirmed(zone)
                local stateUnconfirmed = (loginUnconfirmed and not self:LoginSaveKeepsItsDate(zone))
                    or zone._captureFinalUnattested or runtimeGlobalRepairMode
                local localCapturedTs = stateUnconfirmed and 0
                    or (tonumber(zone.capturedTime) or 0)
                local localTs = stateUnconfirmed and 0
                    or (((ct > 0 and localCapturedTs > 0)
                        and localCapturedTs) or (zone.updatedAt or 0))
                -- A zone nobody holds here: see the dry run above.
                if not zone.owner and zone.status ~= "in_progress" and ct > 0 then localTs = 0 end
                if zone.owner == owner and ts > 0
                    and (ts >= localTs or (ct > 0 and ct >= (zone.capturedTime or 0))) then
                    syncUseful = true
                end
                if ts < localTs then
                    -- Donnee distante plus ancienne : ignore
                    -- Meme proprietaire, donnee plus ancienne : sync capturedTime + force status
                    -- (corrige forteresse desyncee apres retour d'instance ET zones bloquees
                    -- en "locked" par UpdateAvailableZones quand les prereqs arrivent dans le desordre)
                    if zone.owner == owner then
                        if ct > 0 and ct > (zone.capturedTime or 0) then
                            zone.capturedTime = ct
                            changed = true
                        end
                        if zone.status ~= "captured" and zone.status ~= "in_progress" then
                            zone.status = "captured"
                            changed = true
                        end
                    elseif owner == Overlord.PlayerFaction
                        and TryHealStaleEnemyOwnerFromFriendlyCapture(zone, "captured", owner, ts, sender, {
                            loginUnconfirmed = loginUnconfirmed,
                        }) then
                        if ct > 0 then
                            zone.capturedTime = ct
                        end
                        changed = true
                    end
                elseif zone.status == "in_progress" and zone.isHolding
                    and zone.owner == Overlord.PlayerFaction then
                    -- Capture alliee locale (autorite ou co-capture) : ZA ne peut pas l'ecraser.
                    -- Une defense locale d'un in_progress ennemi garde owner=ennemi :
                    -- elle peut donc accepter un ZA captured frais si C/ZS final a ete perdu.
                elseif zone.status == "in_progress" then
                    -- Zone in_progress mais pas tenue localement (capture distante en cours).
                    -- ZA est un snapshot : il ne termine pas une capture sans capturedTime.
                    -- Les fins reelles arrivent par C, ZS captured, ou ZA avec ct plus recent.
                    local capturedAt = stateUnconfirmed and 0
                        or (zone.capturedTime or 0)
                    local hasFreshCapturedTime = ct > 0 and ct > capturedAt
                    local canPromoteFromZA = hasFreshCapturedTime
                    if canPromoteFromZA then
                        local zaCaptureTs = (ct > 0) and ct or ts
                        if owner == Overlord.Zones:GetEnemyFaction()
                            and zone.previousOwner == Overlord.PlayerFaction
                            and ShouldRejectStaleEnemyAttackOnOurCapture(zone, "captured", owner, zaCaptureTs, 0, {
                                defenderOwner = zone.previousOwner,
                                defenderStatus = "captured",
                                capturedTime = capturedAt,
                            }) then
                            canPromoteFromZA = false
                        end
                    end
                    if canPromoteFromZA then
                        local oldStatus = zone.status
                        local oldOwner = zone.owner
                        local previousBeforePromote = zone.previousOwner
                        local zaCaptureTs = (ct > 0) and ct or ts
                        zone.status = "captured"
                        zone.owner = owner
                        zone.capturedTime = zaCaptureTs
                        zone.isHolding = false
                        zone.isContested = false
                        zone.isPaused = false
                        zone.holdTimeElapsed = 0
                        zone.holdStartTime = nil
                        zone.previousOwner = nil
                        zone._syncGateRemoteProgress = nil
                        zone._syncGateRemoteProgressUntil = nil
                        zone.updatedAt = ts
                        zone._loginSyncUnconfirmed = nil
                        changed = true
                        self:NoteMapCatchupCapture(zone, owner, zaCaptureTs,
                            EffectiveCapturerNameForAlert(zone, nil), loginUnconfirmed,
                            not loginPairRepairMode and not runtimeGlobalRepairMode
                                and ShouldAlertEnemyZoneCapture(
                                    oldStatus, oldOwner, previousBeforePromote, owner, zone))
                        priv.enemyAlertEmitted[zoneId] = nil
                        priv.enemyAlertSkipUntil[zoneId] = nil
                    end
                elseif zone.owner == owner then
                    -- Meme proprio, mise a jour du timestamp + capturedTime + force status.
                    -- capturedTime protege les captures stales au sync ZA.
                    -- Force status = "captured" : corrige les zones bloquees en "locked" par
                    -- UpdateAvailableZones quand les prereqs ne sont pas encore synches.
                    -- (2.2.2 : jamais en arriere : un tick plus recent garde sa date.)
                    zone.updatedAt = math.max(zone.updatedAt or 0, ts)
                    if zone.status ~= "captured" and zone.status ~= "in_progress" then
                        zone.status = "captured"
                    end
                    if stateUnconfirmed then
                        zone.capturedTime = (ct > 0) and ct or ts
                    elseif ct > 0 and ct > (zone.capturedTime or 0) then
                        zone.capturedTime = ct
                    end
                    zone._loginSyncUnconfirmed = nil
                    changed = true
                else
                    -- Changement de proprietaire via ZA : ZA est un snapshot, pas une preuve de capture.
                    -- Exiger capturedTime plus recent empeche un vieux snapshot avec updatedAt gonfle
                    -- de reflipper silencieusement une zone deja reprise par l'autre faction.
                    local capturedAt = stateUnconfirmed and 0 or (zone.capturedTime or 0)
                    local zaWinsCaptureTie = capturedAt > 0 and ct == capturedAt
                        and zone.owner ~= owner
                        and self:DeterministicCaptureTieOwner(zoneId, ct) == owner
                    local dominated = false
                    -- ZA est un snapshot, pas une preuve : sans capturedTime distant,
                    -- il ne peut pas changer le proprietaire d'une zone deja attribuee.
                    if zone.owner and zone.owner ~= owner and ct <= 0 and not stateUnconfirmed then
                        dominated = true
                    end
                    -- Sous quarantaine login, l'ancien capturedTime disque n'est
                    -- pas une preuve contre un snapshot ZA certifie, meme legacy ct=0.
                    -- Si on possede deja un capturedTime, un ZA sans ct ne peut pas prouver
                    -- une capture plus recente : updatedAt ordonne les snapshots, pas les captures.
                    if capturedAt > 0 then
                        if ct == 0 or ct < capturedAt
                            or (ct == capturedAt and not zaWinsCaptureTie) then
                            dominated = true
                        end
                    end
                    -- Protection prerequis : une zone de base ne peut pas changer
                    -- de proprietaire via ZA sauf si le nouveau proprio controle tout.
                    -- Empeche la propagation de donnees stales (ex: hammerfell Alliance
                    -- alors que la Horde controle 9 zones).
                    if not dominated then
                        local fixedOwner = Overlord.Zones:GetBaseZoneFixedOwner(zoneId)
                        -- Les lots atomiques ne passent pas ce controle : une capitale
                        -- prise est une entree comme une autre, classee par date (1.8.2).
                        -- Relire ici zone.owner recreerait un veto apres dry-run.
                        if not snapshotAtomic and fixedOwner and owner ~= fixedOwner then
                            local allControlled = true
                            for _, z in ipairs(Overlord.ZoneDatabase) do
                                if z.id ~= zoneId and z.owner ~= owner then
                                    allControlled = false
                                    break
                                end
                            end
                            if not allControlled then
                                dominated = true
                            end
                        end
                    end
                    -- Protection supplementaire : si localTs = 0 (zone jamais mise a jour)
                    -- ET qu'on a deja des donnees locales (post-reset ou reconnexion),
                    -- rejeter uniquement les donnees anterieures au dernier reset hebdo.
                    -- L'ancien seuil de 10 min rejetait les captures legitimement faites
                    -- pendant la campagne en cours (ex : revenir le soir apres reset du matin).
                    -- La vraie frontiere est le timestamp du reset : ts < lastReset = ancienne campagne.
                    if not dominated and localTs == 0 and hasAnyLocalData then
                        local lastReset = OverlordDB and OverlordDB.lastResetTimestamp or 0
                        if ts > 0 and lastReset > 0 and ts < lastReset then
                            dominated = true
                        end
                    end
                    local enemyFac = Overlord.Zones:GetEnemyFaction()
                    if not dominated and not zaWinsCaptureTie
                        and zone.owner == Overlord.PlayerFaction
                        and owner == enemyFac
                        and (zone.status == "captured" or zone.status == "locked") then
                        local zaCaptureTs = (ct > 0) and ct or ts
                        local staleAttackOpts = stateUnconfirmed and { capturedTime = 0 } or nil
                        if ShouldRejectStaleEnemyAttackOnOurCapture(zone, "captured", owner, zaCaptureTs, 0, staleAttackOpts) then
                            dominated = true
                        elseif Overlord.IsCaptureSyncGateActive and Overlord:IsCaptureSyncGateActive() then
                            -- Gate login : bloquer seulement sans capturedTime distant plus recent.
                            -- ct > capturedAt + ShouldRejectStaleEnemyAttackOnOurCapture suffisent sinon ;
                            -- un blocage inconditionnel laissait la carte SV stale jusqu'a timeout (45 s).
                            if not stateUnconfirmed and (ct <= 0 or ct <= capturedAt) then
                                dominated = true
                            end
                        end
                    end
                    if not dominated then
                        local oldStatus = zone.status
                        local oldOwner = zone.owner
                        local oldPreviousOwner = zone.previousOwner
                        local zaCaptureTs = (ct > 0) and ct or ts
                        zone.owner = owner
                        zone.status = "captured"
                        zone.capturedTime = zaCaptureTs
                        zone.holdTimeElapsed = 0
                        zone.updatedAt = ts
                        zone._loginSyncUnconfirmed = nil
                        CompleteAcceptedZsTerminal(zone, zone.status)
                        changed = true
                        self:NoteMapCatchupCapture(zone, owner, zaCaptureTs,
                            EffectiveCapturerNameForAlert(zone, nil), loginUnconfirmed,
                            not loginPairRepairMode and not runtimeGlobalRepairMode
                                and ShouldAlertEnemyZoneCapture(
                                    oldStatus, oldOwner, oldPreviousOwner, owner, zone))
                        if owner == Overlord.Zones:GetEnemyFaction() then
                            priv.enemyAlertEmitted[zoneId] = nil
                            priv.enemyAlertSkipUntil[zoneId] = nil
                        end
                    end
                end
                if zone.status == "captured" and zone.owner == owner then
                    -- Une quarantaine visuelle n'est levee qu'apres que le meme
                    -- owner/timestamp a effectivement gagne le merge ZA certifie.
                    ClearVisualFinalPending(
                        zone, nil, nil, (ct > 0) and ct or ts, true)
                end
                if zone.status == "captured" and zone.owner == owner
                    and not zone._captureFinalUnattested
                    and ((ct > 0 and ct >= (tonumber(zone.capturedTime) or 0))
                        or (ct <= 0 and (tonumber(zone.capturedTime) or 0) <= 0)) then
                    local hadTerminalEphemera = zone.previousOwner ~= nil
                        or zone._remoteCaptureLease ~= nil
                        or zone._lastCaptureFinalWaveId ~= nil
                        or zone._observerDisplayHold ~= nil
                    zone.previousOwner = nil
                    if Overlord.CaptureLease and Overlord.CaptureLease.Complete then
                        Overlord.CaptureLease:Complete(zone)
                    end
                    if Overlord.Zones.ClearCaptureFinalUnattestedState then
                        Overlord.Zones:ClearCaptureFinalUnattestedState(zone)
                    end
                    if hadTerminalEphemera then changed = true end
                end
            elseif not zone then
                local inactiveZone, inactiveFront
                if Overlord.Fronts then
                    inactiveZone, inactiveFront = Overlord.Fronts:GetZone(zoneId)
                end
                local inactiveBaseAllowed = true
                local fixedOwner = Overlord.Zones:GetBaseZoneFixedOwner(zoneId)
                -- Meme regle pour un front inactif : la vue staged globale a
                -- deja certifie toutes les zones avant la premiere mutation.
                if not snapshotAtomic and fixedOwner and owner ~= fixedOwner then
                    for _, otherZone in ipairs((inactiveFront and inactiveFront.zones) or {}) do
                        if otherZone.id ~= zoneId and otherZone.owner ~= owner then
                            inactiveBaseAllowed = false
                            break
                        end
                    end
                end
                local inactiveApplied = inactiveBaseAllowed and self:ApplyInactiveMapCapture(
                    inactiveZone, zoneId, owner, ts, ct, runtimeGlobalRepairMode,
                    loginPairRepairMode, true) or false
                if inactiveApplied then
                    changed = true
                    if inactiveFront then touchedInactiveFronts[inactiveFront.id] = true end
                end
                if inactiveZone and inactiveZone.status == "captured"
                    and inactiveZone.owner == owner then
                    ClearVisualFinalPending(
                        inactiveZone, nil, nil, (ct > 0) and ct or ts, true)
                end
                if inactiveZone and inactiveZone.status == "captured"
                    and inactiveZone.owner == owner and not inactiveZone._captureFinalUnattested
                    and ((ct > 0 and ct >= (tonumber(inactiveZone.capturedTime) or 0))
                        or (ct <= 0 and (tonumber(inactiveZone.capturedTime) or 0) <= 0)) then
                    inactiveZone.previousOwner = nil
                    if Overlord.CaptureLease and Overlord.CaptureLease.Complete then
                        Overlord.CaptureLease:Complete(inactiveZone)
                    end
                    if Overlord.Zones.ClearCaptureFinalUnattestedState then
                        Overlord.Zones:ClearCaptureFinalUnattestedState(inactiveZone)
                    end
                    PersistSyncedZoneState(inactiveZone)
                end
            end
            end
        end
    end
    -- Les autres commits potentiellement fallibles sont termines. Ces plans sont
    -- totaux : aucun lookup/return ne peut couper le lot entre deux leases.
    for planIndex = 1, #entries do
        if preserveRemoteLeaseMask[planIndex] then
            Overlord.CaptureLease:CommitRemoteStablePlan(
                preserveRemoteLeaseMask[planIndex])
            if preserveRemoteLeaseMask[planIndex].action ~= "preserve" then
                changed = true
            end
            if preserveRemoteLeaseMask[planIndex].close then
                priv.enemyAlertEmitted[
                    preserveRemoteLeaseMask[planIndex].zone.id] = nil
                priv.enemyAlertSkipUntil[
                    preserveRemoteLeaseMask[planIndex].zone.id] = nil
            end
        end
    end
    -- Who took each point, for the captures our map now holds (same owner, same date).
    if Overlord.Zones.SetPointHolder then
        for i = 1, #entries do
            local zoneId, code, _, _, guild, name = strsplit(":", entries[i])
            if (guild and guild ~= "") or (name and name ~= "") then
                local held = Overlord.Fronts and select(1, Overlord.Fronts:GetZone(zoneId))
                held = held and Overlord.Zones:GetStableZoneView(held)
                local owner = code == "A" and "Alliance" or code == "H" and "Horde" or nil
                local _, _, ct = self:MapNewsEntry(entries[i])
                if held and owner and held.owner == owner and math.floor(tonumber(held.capturedTime) or 0) == ct then
                    Overlord.Zones:SetPointHolder(zoneId, owner, ct, guild, name)
                    if Overlord.Leaderboard.NoteKnownTake then Overlord.Leaderboard:NoteKnownTake(zoneId) end
                end
            end
        end
    end
    if snapshotComplete and snapshotWholeMap and snapshotConsensusComplete
        and Overlord.ClearLoginUnconfirmedZoneState then
        -- Visuellement atomique : aucun marqueur ne sort de SYNC avant que le
        -- snapshot global ait fini de remplacer/rebaser toutes les zones.
        if Overlord:ClearLoginUnconfirmedZoneState() then changed = true end
    end
    local allLoginZonesConfirmed = true
    if snapshotComplete then
        for _, knownZone in ipairs(CollectSrResponseZones()) do
            if knownZone._loginSyncUnconfirmed
                or (loginPairRepairMode and knownZone._captureFinalUnattested) then
                allLoginZonesConfirmed = false
                break
            end
        end
    end
    snapshotComplete = snapshotComplete and snapshotWholeMap and snapshotConsensusComplete
        and allLoginZonesConfirmed
    for frontId in pairs(touchedInactiveFronts) do
        if Overlord.Zones.RefreshInactiveFrontAvailability then
            Overlord.Zones:RefreshInactiveFrontAvailability(frontId)
        end
    end
    -- (pcall : une ligne de chat qui echoue ne doit pas couper la fin de l'application
    -- de la carte, juste en dessous.)
    pcall(self.FlushMapCatchupNotice, self)
    if priv.mapNewsBefore then
        -- (Our presence follows the announcement: see FlushMapNews. A map that taught
        -- us nothing we announce leaves the presence to its 120 s beat.)
        pcall(self.QueueMapNews, self, entries, priv.mapNewsBefore, sender)
        priv.mapNewsBefore = nil
    end
    if changed then
        if Overlord.Relay and Overlord.Relay.MapChanged then Overlord.Relay:MapChanged() end
        Overlord.Zones:UpdateAvailableZones(
            loginPairRepairMode or runtimeGlobalRepairMode)
        Overlord:MarkDirty()
        if Overlord.MapMarkers and Overlord.MapMarkers.RequestOverlayRefresh then
            Overlord.MapMarkers:RequestOverlayRefresh(true)
        end
        if Overlord.UI then Overlord.UI:RequestRefresh() end
    end
    if snapshotComplete and (changed or syncUseful) and Overlord.MarkCaptureSyncReceived then
        Overlord:MarkCaptureSyncReceived(true)
    elseif (changed or syncUseful) and Overlord.MarkCaptureSyncReceived then
        -- Compat anciens ZA : utile pour corriger une zone, jamais suffisant pour
        -- declarer que la carte entiere a ete recue.
        Overlord:MarkCaptureSyncReceived()
    end
    if snapshotComplete and (changed or syncUseful) and Overlord.WaitingForSync then
        Overlord.WaitingForSync = nil
    end
    if loginPairRepairMode and snapshotComplete and C_Timer and C_Timer.After then
        -- Le client repare devient la troisieme vue correcte pour les deux pairs
        -- qui auraient eux-memes demarre en quarantaine avec seulement une voix
        -- concordante. Attendre la courte gate de stabilisation avant de republier.
        C_Timer.After(9, function()
            if Overlord.Sync and Overlord.Sync.BroadcastCompactZoneSnapshot then
                Overlord.Sync:BroadcastCompactZoneSnapshot({ relayPages = true })
                -- En split 2/1 simultane, les deux membres deja sur la carte
                -- gagnante n'avaient chacun qu'une voix distante. Leur redemander
                -- un Q/G fournit la seconde vue necessaire sans baisser le seuil.
                Overlord.Sync:SendSyncRequest()
            end
        end)
    end
    -- Un ZA de rattrapage peut etre le premier paquet qui aligne toute la carte
    -- apres la perte d'un C / ZS captured / TV. Dans ce cas, il doit aussi poser la treve.
    if (changed or syncUseful)
        and not loginPairRepairMode and not runtimeGlobalRepairMode then
        self:CheckTotalVictoryFromSync()
    end
    return snapshotComplete and snapshotConsensusComplete
        and (changed or syncUseful)
end

-- Recoit un entry de leaderboard kills avec classe+faction (prend le max)
-- Format : name:kills:class:faction:epoch:locale:guild:guildAt:BbucketEpoch:level[:race]
-- (race : pages v7 seulement, "o2" = orc homme ; voir EncodeRaceWireField)
-- Rejete si l'epoch calendrier ou l'epoch reel du bucket est absent/perime.
-- Classe vide ou "UNKNOWN" : ne pas appeler SetPlayerInfo avec ca (pollution SV - voir Leaderboard entete GetExportPlayerMeta).
function Overlord.Sync:OnReceiveLeaderboardKills(payload, sender, channel)
    if not payload then return end
    -- Anti-triche : expediteur en quarantaine (faux classement diffuse via LK).
    if self.KillAntiSpoofIsBlacklisted and self:KillAntiSpoofIsBlacklisted(sender) then return end
    -- 11th field (v7 ranking pages only): the player's race, "o2" style.
    local rawName, kills, class, faction, epochStr, locTag, guildTag, guildAtStr,
        bucketEpochToken, levelToken, raceField = strsplit(":", payload, 11)
    if not rawName or not self:IsValidPlayerName(rawName) then return end
    local remoteEpoch = tonumber(epochStr)
    if not IsCurrentSyncCampaignEpoch(remoteEpoch) then return end
    if not IsCurrentLeaderboardScoreBucket(remoteEpoch, bucketEpochToken) then return end
    -- Normalise le nom pour eviter doublons (pipe, apostrophes unicode, etc.)
    local playerName = self:NormalizeContributorFullName(rawName)
    if not playerName or playerName == "" then return end
    local validFaction = faction == "Alliance" or faction == "Horde"
    if faction ~= "" and faction ~= "U" and not validFaction then return end
    -- Refuse les placeholders "Unknown" venus d'un pair non patche.
    if not self:AcceptSyncedContributorName(playerName) then return end
    if self.IsDeniedKillContributor and self:IsDeniedKillContributor(playerName) then
        -- Une ligne retiree compte comme recue pour le digest HR : sinon un pair
        -- non mis a jour ferait echouer et repeter tout le rattrapage du classement.
        return true
    end
    if not self.IsEligibleKillContributorLevel
        or not self:IsEligibleKillContributorLevel(levelToken) then return end
    local classMetadataValid = class and class ~= "" and class ~= "UNKNOWN"
        and self.IsValidCaptureClassToken and self:IsValidCaptureClassToken(class)
    -- LK est un snapshot monotone deja atteste par campagne + bucket. Les
    -- champs valides sont fusionnes immediatement ; attendre des votes locaux
    -- produisait un classement different sur chaque client.
    local classClaimVerified = classMetadataValid
    local factionClaimVerified = validFaction
    local localeClaimVerified = locTag and locTag ~= ""
    local sanitizedKills, killsClampedByLevel
    if self.SanitizeSyncedKillTotal then
        sanitizedKills, killsClampedByLevel = self:SanitizeSyncedKillTotal(kills, levelToken)
    end
    if not sanitizedKills then return end
    kills = sanitizedKills
    local guildAt = tonumber(guildAtStr) or 0
    local validGuildRegister = guildTag and guildTag ~= ""
        and self:IsValidGuildSyncToken(guildTag)
    local hasGuildRegister = validGuildRegister or guildAt > 0
    if not self:AuthorizeLeaderboardSubject("LK", playerName, sender, channel) then return end
    local guildOwner = self.KillSyncSenderOwnsPlayer
        and self:KillSyncSenderOwnsPlayer(sender, playerName) or false
    -- A solicited, admitted snapshot can carry the latest guild register even
    -- while its owner is offline. Keep this distinct from owner authentication:
    -- an arbitrary live LK must not gain snapshot privileges merely by naming
    -- an already-known player.
    local guildSnapshot = (self.IsExpectedPagedLeaderboardDelivery
            and self:IsExpectedPagedLeaderboardDelivery("LK", playerName, sender, channel)) == true
    local solicited = guildSnapshot or self:HasExpectedFullLeaderboardResponse(sender, channel)
    -- Live row from a third party: only a bridge copy of an enemy total (checked
    -- before any metadata is merged, so a refused row changes nothing).
    local liveCopy = not guildOwner and not solicited
    if liveCopy and not self:AdmitLiveThirdPartyLeaderboardRow(playerName, faction, sender) then return end
    local observedLevelEligible = self.IsObservedPlayerKillLevelEligible
        and self:IsObservedPlayerKillLevelEligible(playerName)
    if observedLevelEligible == false then return end
    -- Undated (0): any race really observed here, or dated by an LR, stays. Only
    -- from a v7 page we asked for: a live LK never carries a race.
    local rowRace, rowRaceSex
    if raceField and guildSnapshot and self.DecodeRaceWireField then
        rowRace, rowRaceSex = self:DecodeRaceWireField(raceField)
    end
    if liveCopy then
        -- A bridge copy brings the total only: no guild, no faction, and its class and
        -- locale are never taken (see below). It may raise the level we hold by two at
        -- most (a forged copy set a fake guild on enemy players, or a level that unlocked
        -- a higher kill ceiling; a levelling enemy still climbs).
        local info = Overlord.Leaderboard.playerInfo and Overlord.Leaderboard.playerInfo[playerName]
        local storedLevel = type(info) == "table" and math.floor(tonumber(info.level) or 0) or 0
        if storedLevel >= 1 and storedLevel <= 90 then
            levelToken = math.min(math.floor(tonumber(levelToken) or storedLevel), storedLevel + 2)
            levelToken = math.max(levelToken, storedLevel)
            kills = self:SanitizeSyncedKillTotal(kills, levelToken) or kills
        end
        -- Class and locale are never merged from a copy (one line on the channel used
        -- to fill a missing class for every listener); a missing class comes from two
        -- concordant CA answers or from pages. What we hold is still passed on.
        local heldClass = type(info) == "table" and info.class or ""
        class = (heldClass ~= "" and heldClass ~= "UNKNOWN") and heldClass or ""
        locTag = type(info) == "table" and info.locale or ""
        classClaimVerified, localeClaimVerified = false, false
        factionClaimVerified, validGuildRegister, guildAt, hasGuildRegister = false, false, 0, false
    end
    -- 1.7.5 : sans classe, pas de ligne (voir IsLadderRowClass). Comptee comme recue,
    -- comme une ligne retiree, pour ne pas faire echouer un rattrapage de pages.
    if not self:IsLadderRowClass(class) then
        if guildOwner then self:NoteSuspiciousSender(sender, "classless row") end
        return true
    end
    if Overlord.Leaderboard.MergeLeaderboardKillMetadata then
        Overlord.Leaderboard:MergeLeaderboardKillMetadata(
            playerName,
            levelToken,
            classClaimVerified and class or nil,
            factionClaimVerified and faction or nil,
            localeClaimVerified and locTag or nil,
            validGuildRegister and guildTag or "",
            guildAt,
            hasGuildRegister, rowRace, rowRaceSex, 0, guildOwner, guildSnapshot)
    elseif Overlord.Leaderboard.SetPlayerLevel then
        Overlord.Leaderboard:SetPlayerLevel(playerName, levelToken)
    end
    local killsBefore = Overlord.Leaderboard.kills and Overlord.Leaderboard.kills[playerName] or 0
    if Overlord.Leaderboard.GetMaxKillsForDedupName then
        killsBefore = math.max(killsBefore, Overlord.Leaderboard:GetMaxKillsForDedupName(playerName))
    end
    -- Un total non sollicite (y compris celui que le proprietaire annonce lui-meme
    -- par LK) suit la meme borne de croissance que K ; une ligne de page n'est
    -- bornee que lorsqu'elle est inconnue ici (cap de premier contact).
    if guildOwner then
        self:NoteOwnerKillClaim(playerName, kills)
    else
        self:NoteThirdPartyKillTotal(playerName, kills, sender)
    end
    -- 1.7.5 : notre propre ligne ne monte pas d'un coup par un tiers (page, /ov sync) :
    -- notre K la republiait ensuite comme total du proprietaire. Elle suit la fenetre
    -- fixe des copies tierces, sauf dans une session ouverte sans sauvegarde chargee
    -- (defaut du chargeur, reinstallation, premiere installation) : elle se retablit alors comme
    -- tout sujet inconnu, au cap de premier contact. Aucun pair ne peut provoquer cet
    -- etat. Seules les pages restent exemptes pour une ligne deja connue : une reponse
    -- /ov sync (SR:F) suit la borne des totaux non sollicites.
    if kills > killsBefore and Overlord.Leaderboard.IsLocalDisplayName
        and Overlord.Leaderboard:IsLocalDisplayName(playerName) then
        kills = self:BoundUnsolicitedKillTotal(playerName, kills, killsBefore, sender, false,
            Overlord.SavedVariablesLoadedAtLogin ~= false)
    elseif not guildSnapshot or killsBefore <= 0 then
        kills = self:BoundUnsolicitedKillTotal(playerName, kills, killsBefore, sender,
            guildOwner and not solicited, liveCopy)
    end
    -- (A bridge copy also brings the count of the day, in the place of the race: KillBar.lua.)
    if liveCopy and raceField and Overlord.KillBar then Overlord.KillBar:TakeToken(raceField, playerName, faction, kills) end
    if killsClampedByLevel and guildOwner then self:NoteSuspiciousSender(sender, "kill ceiling") end
    Overlord.Leaderboard:SetPlayerKills(playerName, kills, true)
    -- 1.3.2 live-score bridge: an enemy total from a Battle.net friend goes on to our
    -- channel; a total heard on the channel cancels our own pending copy of it.
    local betaNet = Overlord.Relay
    -- /ov network: enemy totals that raised our ranking, by path (channel or friend).
    if betaNet and betaNet.stats and (tonumber(kills) or 0) > killsBefore and killsBefore > 0
        and (faction == "Alliance" or faction == "Horde") and faction ~= Overlord.PlayerFaction then
        if channel == "CHANNEL" then
            betaNet.stats.enemyTotalsFromChannel = (betaNet.stats.enemyTotalsFromChannel or 0) + 1
        elseif channel == "BNET" then
            betaNet.stats.enemyTotalsFromFriends = (betaNet.stats.enemyTotalsFromFriends or 0) + 1
        end
    end
    -- Solicited ranking pages (catch-up) are not live news: never bridged.
    if betaNet and channel == "BNET" and not guildSnapshot and betaNet.NoteBridgedEnemyTotal then
        -- Re-posted with the class and locale this client holds (a live copy no longer
        -- merges them when known, but its channel copy must not lose them: each
        -- listener lacking a class would send a CR for it).
        local relayClass = (class and self:IsValidCaptureClassToken(class)) and class or ""
        local relayLocale = (localeClaimVerified or liveCopy) and (locTag or "") or ""
        pcall(betaNet.NoteBridgedEnemyTotal, betaNet, playerName, faction, kills, killsBefore,
            relayClass, relayLocale, remoteEpoch, bucketEpochToken, levelToken)
    elseif betaNet and channel == "CHANNEL" and betaNet.NoteChannelBridgeRow then
        pcall(betaNet.NoteChannelBridgeRow, betaNet, playerName, kills, faction, sender)
    end
    -- Classe / faction / locale ci-dessous ; la guilde (champ 7) est traitee plus bas.
    -- (1.7.5 : une ligne arrive toujours avec sa classe, plus de demande CR ici.)
    if classClaimVerified and not Overlord.Leaderboard.MergeLeaderboardKillMetadata then
        Overlord.Leaderboard:SetPlayerClassFromSync(playerName, class)
    end
    if factionClaimVerified and not Overlord.Leaderboard.MergeLeaderboardKillMetadata then
        Overlord.Leaderboard:SetPlayerFaction(playerName, faction)
    end
    if localeClaimVerified and Overlord.Leaderboard.SetPlayerLocale
        and not Overlord.Leaderboard.MergeLeaderboardKillMetadata then
        Overlord.Leaderboard:SetPlayerLocale(playerName, locTag)
    end
    -- Legacy fallback has no solicited-register merge. Keep its live-message
    -- owner checks; the normal path above reconciles admitted snapshots by date.
    if not Overlord.Leaderboard.MergeLeaderboardKillMetadata
        and guildTag and guildTag ~= "" and self:IsValidGuildSyncToken(guildTag)
        and Overlord.Leaderboard.SetPlayerGuild then
        Overlord.Leaderboard:SetPlayerGuild(
            playerName, guildTag, true, guildOwner, guildAtStr, guildOwner)
    elseif not Overlord.Leaderboard.MergeLeaderboardKillMetadata
        and guildOwner and tonumber(guildAtStr) and tonumber(guildAtStr) > 0
        and Overlord.Leaderboard.ClearPlayerGuild then
        -- Le depart doit provenir du personnage concerne.
        Overlord.Leaderboard:ClearPlayerGuild(playerName, true, true, guildAtStr)
    end
    -- MaybeRequestMissingGuild verifie deja la guilde connue en interne (pas de pre-check O(N)).
    -- Pas pour une copie de pont : chaque auditeur demanderait la meme guilde a la meme
    -- seconde ; les pages (guilde forte) et le K du joueur l'apportent.
    if not liveCopy then self:MaybeRequestMissingGuild(playerName) end
    if Overlord.LeaderboardUI and Overlord.LeaderboardUI.RequestRefresh then
        Overlord.LeaderboardUI:RequestRefresh()
    end
    return true
end

-- Recoit un entry de leaderboard captures
-- Format actuel : name:A|H:class:captureCount:epoch:zone1,zone2,...:locale:BbucketEpoch
-- Ancien (retro) : name:A|H:captureCount:epoch:zones... si le 3e champ est numerique
-- Rejete si epoch absent ou hors campaignId courant
function Overlord.Sync:OnReceiveLeaderboardCaptures(payload, sender, channel)
    if not payload then return end
    local p1, p2, p3, p4, p5, p6, p7, p8 = strsplit(":", payload, 8)
    if not p1 or not self:IsValidPlayerName(p1) or not p2 or p2 == "" then return end

    -- Normalise le nom pour eviter doublons (pipe, apostrophes unicode, etc.)
    local playerName = self:NormalizeContributorFullName(p1)
    if not playerName or playerName == "" then return end
    local factionCode = p2
    local classToken, capRemote, remoteEpoch, zoneList, locTag, bucketEpochToken
    if tonumber(p3) ~= nil then
        -- Legacy sans classe (3e champ numerique) : pas de locale dans ce format
        capRemote = tonumber(p3)
        remoteEpoch = tonumber(p4)
        zoneList = p5
        classToken = nil
        locTag = nil
        bucketEpochToken = nil
    else
        classToken = p3
        capRemote = tonumber(p4)
        remoteEpoch = tonumber(p5)
        zoneList = p6
        locTag = p7
        bucketEpochToken = p8
    end

    if not IsCurrentSyncCampaignEpoch(remoteEpoch) then return end
    if not IsCurrentLeaderboardScoreBucket(remoteEpoch, bucketEpochToken) then return end
    if not capRemote then return end
    if not self:AcceptSyncedContributorName(playerName) then return end
    -- A removed or impossible name: consumed (an old peer still serves it), never stored.
    if self.IsDeniedKillContributor and self:IsDeniedKillContributor(playerName) then return true end
    -- Valider l'integralite du score avant toute ecriture de metadonnees ou de zones.
    -- Un LC refuse ne doit pas pouvoir polluer faction/classe/captures malgre son total rejete.
    if factionCode ~= "H" and factionCode ~= "A" and factionCode ~= "U" then return end
    local normalizedFaction = factionCode == "H" and "Horde"
        or (factionCode == "A" and "Alliance" or nil)
    local classMetadataValid = classToken and classToken ~= ""
        and classToken ~= "UNKNOWN" and self.IsValidCaptureClassToken
        and self:IsValidCaptureClassToken(classToken)
    -- LC est un snapshot du meme CRDT que LK : metadata validee, max du
    -- compteur et union des zones doivent s'appliquer depuis une seule replique.
    local classClaimVerified = classMetadataValid
    local factionClaimVerified = normalizedFaction ~= nil
    local localeClaimVerified = locTag and locTag ~= ""
    local sanitizedCap = self.SanitizeSyncedCaptureCount
        and self:SanitizeSyncedCaptureCount(capRemote)
    if sanitizedCap == nil then return end
    -- Pages and SR:F are the only senders of LC (live captures travel as C/OC, from the
    -- capturer itself). An unsolicited LC has no honest sender: refused before any
    -- write (it used to take a known name to 499 captures in one line, 2026-10-06).
    -- Checked before AuthorizeLeaderboardSubject, which may spend the last unit of an
    -- SR:F budget (the reply's 20th LC row was refused right after).
    local lcSolicited = (self.IsExpectedPagedLeaderboardDelivery
            and self:IsExpectedPagedLeaderboardDelivery("LC", playerName, sender, channel)) == true
        or self:HasExpectedFullLeaderboardResponse(sender, channel)
    if not lcSolicited then return end
    -- One front per day: the total of a version that opens every front counts captures ours do
    -- not. Consumed, never stored (that version is not asked for it either, see the pages).
    local relayOfTotals = Overlord.Relay
    if relayOfTotals and relayOfTotals.PeerLayoutDiffers and relayOfTotals:PeerLayoutDiffers(sender) then return true end
    if not self:AuthorizeLeaderboardSubject("LC", playerName, sender, channel) then return end
    local previousCaptureTotal = Overlord.Leaderboard.GetMaxCapturesForDedupName
        and Overlord.Leaderboard:GetMaxCapturesForDedupName(playerName) or 0
    local verifiedZones = {}
    local rowGuild, rowGuildAt
    if zoneList and zoneList ~= "" then
        for zoneId in string.gmatch(zoneList, "[^,]+") do
            -- The guild of a player without a kill row (SyncHistoryCatchup, CaptureRowGuildItem).
            local at, guild = zoneId:match("^=(%d+)=(.*)$")
            if at then rowGuild, rowGuildAt = guild, tonumber(at) end
            local knownZone = not at and (Overlord.Zones:GetZone(zoneId)
                or (Overlord.Fronts and Overlord.Fronts:IsKnownZoneId(zoneId))
                or (Overlord.Leaderboard.IsValidCaptureObjectiveId
                    and Overlord.Leaderboard:IsValidCaptureObjectiveId(zoneId)))
            if zoneId ~= "" and knownZone then
                verifiedZones[#verifiedZones + 1] = zoneId
            end
        end
    end
    -- Ecriture paresseuse : on stocke le nom brut sans merge dedup.
    -- La fusion se fait a la lecture (UI, SR, Export) via MergeDuplicateLeaderboardKeysByDedup.

    -- SetPlayerCaptureCount ne fait que monter le total : appliquer LC pour soi-meme meme si
    -- capRemote > local (sinon compteur fige quand le credit local etait bloque a tort).

    if factionClaimVerified then
        Overlord.Leaderboard:SetPlayerFaction(playerName, normalizedFaction)
    end

    if classClaimVerified then
        Overlord.Leaderboard:SetPlayerClassFromSync(playerName, classToken)
    elseif not classToken or classToken == "" or classToken == "UNKNOWN" then
        -- Classe absente du LC : tenter de la recuperer localement
        local resolved = self:ResolveContributorClassToken(playerName)
        if resolved and resolved ~= "" then
            Overlord.Leaderboard:SetPlayerClassFromSync(playerName, resolved)
        else
            if Overlord.Leaderboard.AllowClassRefetchFromSync then
                Overlord.Leaderboard:AllowClassRefetchFromSync(playerName)
            end
            -- LC en chaine contamine : demande active aux pairs du canal (protocole CR/CA).
            -- Sans ca, les joueurs distants jamais vus localement restent en UNKNOWN a vie.
            self:MaybeRequestMissingClass(playerName)
        end
    end
    if localeClaimVerified and Overlord.Leaderboard.SetPlayerLocale then
        Overlord.Leaderboard:SetPlayerLocale(playerName, locTag)
    end
    -- Taken as a kill row's guild from a page (a page or a feed row we asked for only, never
    -- an SR:F reply), so the keep and outpost claims of a player who only captures pass.
    -- (An empty guild is a dated departure.)
    if rowGuild and (rowGuild == "" and (rowGuildAt or 0) > 0 or self:IsValidGuildSyncToken(rowGuild))
        and Overlord.Leaderboard.MergeCaptureRowGuild
        and (self.IsExpectedPagedLeaderboardDelivery
            and self:IsExpectedPagedLeaderboardDelivery("LC", playerName, sender, channel)) == true then
        local owner = self.KillSyncSenderOwnsPlayer and self:KillSyncSenderOwnsPlayer(sender, playerName) or false
        Overlord.Leaderboard:MergeCaptureRowGuild(playerName, normalizedFaction, rowGuild, rowGuildAt, owner)
    end

    for _, zoneId in ipairs(verifiedZones) do
        local lb = Overlord.Leaderboard
        if not lb.captures[playerName] then lb.captures[playerName] = {} end
        local found = false
        for _, z in ipairs(lb.captures[playerName]) do
            if z == zoneId then found = true; break end
        end
        if not found then
            table.insert(lb.captures[playerName], zoneId)
            lb:MarkDirty()
        end
    end
    Overlord.Leaderboard:SetPlayerCaptureCount(playerName, sanitizedCap, true)
    if sanitizedCap > (tonumber(previousCaptureTotal) or 0)
        and self.MarkFreshCaptureLeaderboardRow then
        self:MarkFreshCaptureLeaderboardRow(playerName)
    end
    if Overlord.LeaderboardUI and Overlord.LeaderboardUI.RequestRefresh then
        Overlord.LeaderboardUI:RequestRefresh()
    end
    return true
end


-- ==================== Changement de groupe ====================

function Overlord.Sync:OnGroupChanged()
    cachedGroupStamp = -10
    if Overlord.Shard then
        Overlord.Shard._gkPromptPeerRevision =
            (tonumber(Overlord.Shard._gkPromptPeerRevision) or 0) + 1
    end
    if not Overlord.IsInitialized then return end
    local inGroupNow = IsInGroup() and true or false
    local joinedGroupNow = priv.groupSyncStatePrimed
        and inGroupNow and not priv.wasGroupedForSync
    priv.groupSyncStatePrimed = true
    priv.wasGroupedForSync = inGroupNow
    if joinedGroupNow then priv.groupJoinCatchUpPending = true end
    -- En instance (BG, arene, donjon) : ne rien faire. GROUP_ROSTER_UPDATE peut arriver
    -- avant PLAYER_ENTERING_WORLD ou via des C_Timer en vol planifies avant la suspension.
    if Overlord.InstanceSuspended or IsInInstance() then return end
    local okInst, _, instType = pcall(GetInstanceInfo)
    if okInst and instType and instType ~= "none" and instType ~= "" then return end

    -- Scanne les infos classe/faction des membres du groupe.
    -- Coalesce : GROUP_ROSTER_UPDATE arrive en rafale (formation/dissolution de raid) ;
    -- un seul scan differe de 2 s par rafale au lieu d'un scan O(40) par event.
    if not self._rosterScanPending then
        self._rosterScanPending = true
        C_Timer.After(2, function()
            local sync = Overlord.Sync
            if sync then sync._rosterScanPending = false end
            if Overlord.InstanceSuspended or IsInInstance() then return end
            if Overlord.Leaderboard and Overlord.Leaderboard.ScanRaidInfo then
                Overlord.Leaderboard:ScanRaidInfo()
            end
        end)
    end

    -- Une mutation du roster est observee par les 40 clients. Toutes les demandes
    -- automatiques restent territoriales ; en raid massif, les membres deja presents
    -- passent par l'election partagee et seul le nouveau membre fait une relance directe.
    local canSend = self:GetChannelId() or self._channelRefusedAt or IsInRaid() or IsInGroup()
    if canSend and not pendingSync then
        pendingSync = true
        C_Timer.After(3, function()
            pendingSync = false
            if Overlord.InstanceSuspended then return end
            local sync = Overlord.Sync
            if not sync then return end
            local joinCatchUp = priv.groupJoinCatchUpPending
            priv.groupJoinCatchUpPending = false
            -- 2.5.0: the two-player group of a layer change: same realm, same map, no catch-up.
            if Overlord.LayerJumper and Overlord.LayerJumper.IsHopGroup and Overlord.LayerJumper:IsHopGroup() then return end
            -- 2.12.1: one map for the whole group from the start (SyncDirectory GreetGroup).
            if joinCatchUp and Overlord.ChannelDirectory and Overlord.ChannelDirectory.GreetGroup then
                Overlord.ChannelDirectory:GreetGroup()
                -- (One mate asked for the fronts that differ: no request to the whole group besides.)
                if Overlord.ChannelDirectory:AskGroupMap() then return end
            end
            if sync.IsLargeEvent and sync:IsLargeEvent() and not joinCatchUp then
                if sync.ScheduleActivePeriodicCatchUp then
                    sync:ScheduleActivePeriodicCatchUp()
                end
            else
                sync:SendSyncRequest()
            end
        end)
    end

    -- Le rattrapage direct appartient uniquement au nouveau membre. Les membres deja
    -- presents ne doivent pas chacun creer une reponse territoriale a chaque mutation.
    if joinedGroupNow and Overlord.InActiveFront
        and self.IsLargeEvent and self:IsLargeEvent() and IsInGroup() then
        C_Timer.After(5, function()
            if Overlord.InstanceSuspended or not Overlord.InActiveFront then return end
            if Overlord.LayerJumper and Overlord.LayerJumper.IsHopGroup and Overlord.LayerJumper:IsHopGroup() then return end
            if Overlord.Sync and Overlord.Sync.RequestRaidLeaderboardCatchUp then
                Overlord.Sync:RequestRaidLeaderboardCatchUp()
            end
        end)
    end
end

-- ==================== Broadcasts sortants ====================

-- Throttle : max 1 broadcast kill (agrege le dernier total). 4s en event massif, 2s sinon.
-- BNet kills : throttle a 10s (evite 10 msgs BNet toutes les 2s pendant le combat)
local killBroadcastPending = false
local killBroadcastData = nil
local lastBNetKillBroadcast = 0

-- Emission K : en event massif, garder le groupe et ajouter le canal budgete.
-- K transporte un total absolu, donc les doublons sont absorbes par SetPlayerKills(max).
function Overlord.Sync:SendKillBroadcast(payload)
    if not payload or payload == "" then return end
    if Overlord.Relay then
        Overlord.Relay:Broadcast("K", payload)
    end
    local msg = "K:" .. payload
    if self:IsLargeEvent() then
        local raidOk = IsInRaid() and UnitInRaid("player")
            and (not self._instanceResumeTime or GetTime() - self._instanceResumeTime > 5)
        if self:RelayAlreadyCarries("K", payload) then
            -- Le relais a deja mis ce K sur le groupe et le canal.
        elseif (raidOk or IsInGroup()) and not self:TakeChannelToken(false) then
            -- 2.3.0: the group shares the channel's token (see Send): no token, no group copy; the
            -- next kill carries the newer total (seen live: group copies refused in pairs, code 3).
        elseif raidOk then
            self:SendAddonChecked(msg, "RAID")
        elseif IsInGroup() and not (Overlord.LayerJumper and Overlord.LayerJumper.IsHopGroup and Overlord.LayerJumper:IsHopGroup()) then
            self:SendAddonChecked(msg, "PARTY")
        end
        self:SendToChannel("K", payload)
        return
    end
    self:Send("K", payload)
end

-- Diffuse une race une seule fois par campagne et par valeur observee localement.
-- LR reste un message autonome : aucun octet n'est ajoute aux payloads K ou PB.
function Overlord.Sync:MaybeBroadcastObservedLeaderboardRace(
    playerName, raceFile, raceSex, observedAt)
    local _, _, epoch = GetCurrentSyncCampaignStartAndId()
    if not epoch or epoch <= 0 then return false end
    playerName = self.NormalizeContributorFullName
        and self:NormalizeContributorFullName(playerName) or playerName
    if not playerName or playerName == "" then return false end
    if not self:HasCompleteContributorIdentity(playerName)
        and not (Overlord.Leaderboard and Overlord.Leaderboard.IsLocalDisplayName
            and Overlord.Leaderboard:IsLocalDisplayName(playerName)) then
        return false
    end
    raceFile = self.NormalizeRaceFileToken and self:NormalizeRaceFileToken(raceFile)
    if not raceFile then return false end
    local sex = math.floor(tonumber(raceSex) or 0)
    if sex ~= 2 and sex ~= 3 then sex = 0 end

    if priv.observedRaceBroadcastEpoch ~= epoch then
        priv.observedRaceBroadcastEpoch = epoch
        wipe(priv.observedRaceBroadcast)
    end
    local dk = self.GetCaptureContributorDedupKey
        and self:GetCaptureContributorDedupKey(playerName) or playerName:lower()
    if not dk then return false end
    local signature = raceFile .. ":" .. tostring(sex)
    if priv.observedRaceBroadcast[dk] == signature then return false end

    local payload = self.BuildLeaderboardRacePayload
        and self:BuildLeaderboardRacePayload(
            playerName, raceFile, sex, epoch, observedAt)
    if not payload then return false end
    if not self.EnqueueLeaderboardRaceBroadcast then return false end
    local leaderboard = Overlord.Leaderboard
    local isOwner = leaderboard and leaderboard.IsLocalDisplayName
        and leaderboard:IsLocalDisplayName(playerName) or false
    local sendChannel = IsInGroup()
        and not (self.IsLargeEvent and self:IsLargeEvent())
    if not self:EnqueueLeaderboardRaceBroadcast(payload, isOwner, sendChannel) then
        return false
    end
    priv.observedRaceBroadcast[dk] = signature
    return true
end

function Overlord.Sync:MaybeBroadcastLeaderboardRaceBeacon()
    local _, _, epoch = GetCurrentSyncCampaignStartAndId()
    if not epoch or epoch <= 0 or lbRaceBeaconWireEpoch == epoch then return end
    local playerName = self:GetPlayerFullName()
    if not playerName or playerName == "" then return end
    local _, raceFile = UnitRace("player")
    raceFile = self.NormalizeRaceFileToken and self:NormalizeRaceFileToken(raceFile)
    if not raceFile then return end
    local sex = UnitSex("player") or 0
    lbRaceBeaconWireEpoch = epoch
    self:MaybeBroadcastObservedLeaderboardRace(playerName, raceFile, sex)
end

function Overlord.Sync:BroadcastKill(zoneId, totalKills, killScoringAtEvent,
    campaignEpochAtEvent, bucketEpochAtEvent, isPendingReplay)
    -- Hors d'un disque de capture, conserver tout de meme le front du kill.
    -- Le marqueur @frontId reste retro-compatible : les anciens clients ignoraient deja
    -- le champ zoneId dans OnReceiveKill, tandis que FrontActivity peut maintenant le resoudre.
    if (not zoneId or zoneId == "") and Overlord.InActiveFront
        and Overlord.Fronts and Overlord.Fronts.activeFrontId then
        zoneId = "@" .. Overlord.Fronts.activeFrontId
    end
    -- Hors front : carte du kill "#uiMapID" (~5 octets) pour situer les alertes de
    -- guilde. Les anciens clients ne resolvent pas ce marqueur et l'ignorent.
    if (not zoneId or zoneId == "") and Overlord.GuildKillAlert
        and Overlord.GuildKillAlert.GetLocalMapRef then
        zoneId = Overlord.GuildKillAlert:GetLocalMapRef() or ""
    end
    -- Figer l'eligibilite au moment du kill : le joueur peut changer de carte
    -- pendant le delai de coalescence sans que le relais large soit perdu.
    local killScoring = killScoringAtEvent
    if killScoring == nil then
        killScoring = Overlord.IsKillScoringActive and Overlord:IsKillScoringActive() or false
    end
    local _, _, currentCampaignEpoch = GetCurrentSyncCampaignStartAndId()
    local campaignEpoch = math.floor(tonumber(campaignEpochAtEvent) or currentCampaignEpoch or 0)
    local bucketEpoch = math.floor(tonumber(bucketEpochAtEvent)
        or GetLocalLeaderboardBucketEpoch() or 0)
    killBroadcastData = {
        zoneId = zoneId,
        totalKills = totalKills,
        killScoring = killScoring,
        campaignEpoch = campaignEpoch,
        bucketEpoch = bucketEpoch,
    }
    if killBroadcastPending then return end
    killBroadcastPending = true
    local delay = (self.IsLargeEvent and self:IsLargeEvent()) and TUNING.KILL_BROADCAST_INTERVAL_LARGE
        or TUNING.KILL_BROADCAST_INTERVAL
    C_Timer.After(delay, function()
        killBroadcastPending = false
        -- Une entree en instance ne doit pas perdre un kill open-world deja valide.
        -- Conserver le snapshot en memoire ; ResumePendingKillBroadcast le reprogramme
        -- une fois les transports reactives, sans rien emettre depuis l'instance.
        -- Also while loading into one (IsInInstance already true, suspension not yet):
        -- the group send below would reach the instance group.
        -- (2026-12-07: and while the campaign is still being confirmed at login: kept, sent when
        -- the hold ends, Core ReleaseRulesetHoldIfDue.)
        if Overlord.InstanceSuspended or Overlord.RulesetHold or IsInInstance() then return end
        if killBroadcastData then
            local playerName = Overlord.Sync:GetPlayerFullName()
            local _, class = UnitClass("player")
            local _, raceFile = UnitRace("player")
            local raceSex = UnitSex("player") or 0
            if Overlord.Leaderboard and Overlord.Leaderboard.SetPlayerRace and raceFile then
                Overlord.Leaderboard:SetPlayerRace(playerName, raceFile, raceSex, false)
            end
            local faction = Overlord.PlayerFaction or ""
            local d = killBroadcastData
            -- Le pending peut survivre a une instance. Ne jamais re-etiqueter un
            -- total de la semaine precedente avec l'epoch du nouveau bucket.
            local _, _, currentEpoch = GetCurrentSyncCampaignStartAndId()
            local currentBucketEpoch = GetLocalLeaderboardBucketEpoch()
            if not CampaignEpochsMatch(d.campaignEpoch, currentEpoch)
                or not CampaignEpochsMatch(d.bucketEpoch, currentBucketEpoch) then
                killBroadcastData = nil
                return
            end
            -- Relire le total autoritaire actuel evite une valeur perimee si d'autres
            -- kills de la meme campagne ont ete fusionnes pendant le delai.
            local totalKills = (Overlord.Leaderboard and Overlord.Leaderboard.kills
                and Overlord.Leaderboard.kills[playerName]) or d.totalKills
            -- Never announce more than peers retain for our level (they clamp to it).
            local myLevel = tonumber(UnitLevel and UnitLevel("player")) or 0
            if myLevel > 0 and Overlord.Sync.MaxPlausibleKillsForLevel and tonumber(totalKills) then
                totalKills = math.min(tonumber(totalKills), Overlord.Sync:MaxPlausibleKillsForLevel(myLevel))
            end
            local locTag = (Overlord.GetClientLocaleTag and Overlord:GetClientLocaleTag()) or ""
            local guildTag = Overlord:GetLocalGuildIdentity()
            -- Server clock: peers refuse a register more than 5 min ahead of theirs.
            local guildAt = (GetServerTime and GetServerTime()) or time()
            if guildTag == nil then
                -- Une lecture indisponible ne publie jamais un depart de guilde.
                local known = Overlord.Leaderboard and Overlord.Leaderboard.playerInfo
                    and Overlord.Leaderboard.playerInfo[playerName]
                guildTag = known and known.guild or ""
                guildAt = known and tonumber(known.guildAt) or 0
            end
            local playerLevel = Overlord.SafeUnitLevel
                and (Overlord:SafeUnitLevel("player") or 0) or 0
            if Overlord.Leaderboard and Overlord.Leaderboard.SetPlayerLevel then
                Overlord.Leaderboard:SetPlayerLevel(playerName, playerLevel)
            end
            -- Our race rides along at most every 10 min (field on Sync: the chunk is
            -- near the 200-locals limit). Communities used to supply everyone's race;
            -- on Forever only the weekly beacon and the slow LR catch-up remained.
            local syncObj = Overlord.Sync
            -- 2.5.4: without the channel our total goes to a few contacts by whisper, one per
            -- half minute, the latest one only (SyncDirectory ChainTargets), and the race
            -- beacon does not travel at all. The total that carried the race every 10 min
            -- was then often never told (no contact yet right after a login, or held for
            -- that gap and replaced by the next one): ranked everywhere, race unknown. So
            -- every total carries it while the member-list directory carries our totals
            -- (about 10 bytes; a known race costs its receiver nothing).
            -- (Asked under pcall: nothing of the directory may cost us this total.)
            local book = Overlord.ChannelDirectory
            local asked, active = false, false
            if book ~= nil and book.IsActive ~= nil then asked, active = pcall(book.IsActive, book) end
            local withRace = (asked and active == true)
                or GetTime() - (syncObj._lastRaceInKillAt or -1000) >= 600
            local payload = syncObj.BuildKillBroadcastPayload
                and syncObj:BuildKillBroadcastPayload(
                    playerName, d.zoneId, totalKills, class or "", faction, d.campaignEpoch,
                    guildTag, locTag, guildAt, d.bucketEpoch, playerLevel,
                    withRace and raceFile or nil, withRace and raceSex or nil)
            if not payload then killBroadcastData = nil; return end
            -- Counted only when the race really went out (13-field K: 12 colons);
            -- an oversized K drops it and the next kill tries again.
            if withRace and select(2, payload:gsub(":", ":")) >= 12 then
                syncObj._lastRaceInKillAt = GetTime()
            end
            if Overlord.KillBar then
                local stamped, withDay = pcall(Overlord.KillBar.Stamp, Overlord.KillBar, payload)
                if stamped then payload = withDay end
            end
            local isLarge = Overlord.Sync.IsLargeEvent and Overlord.Sync:IsLargeEvent()
            Overlord.Sync:SendKillBroadcast(payload)
            -- Nos propres K ne nous reviennent pas : les compter ici pour notre guilde.
            if Overlord.GuildKillAlert and Overlord.GuildKillAlert.OnLiveKill then
                Overlord.GuildKillAlert:OnLiveKill(playerName, faction, guildTag,
                    totalKills, d.zoneId, d.bucketEpoch)
            end
            Overlord.Sync:MaybeBroadcastLeaderboardRaceBeacon()
            -- Canal : doublon cross-faction hors event massif (large gere dans SendKillBroadcast).
            if not isLarge and (IsInRaid() or IsInGroup()) then
                Overlord.Sync:SendToChannel("K", payload)
            end
            if d.killScoring and not isLarge then
                local now = GetTime()
                if now - lastBNetKillBroadcast >= TUNING.BNET_KILL_INTERVAL then
                    lastBNetKillBroadcast = now
                    Overlord.Sync:SendToBNetFriends("K", payload)
                end
                -- Petit comité cross-faction/cross-realm : le canal/raid ne suffit pas toujours.
                -- K est un total absolu (SetPlayerKills prend le max), donc les doublons sont sûrs.
                Overlord.Sync:BroadcastToRelay("K", payload)
            end
            killBroadcastData = nil
        end
    end)
end

function Overlord.Sync:ResumePendingKillBroadcast()
    if Overlord.InstanceSuspended or Overlord.RulesetHold or killBroadcastPending or not killBroadcastData then return end
    local d = killBroadcastData
    self:BroadcastKill(d.zoneId, d.totalKills, d.killScoring,
        d.campaignEpoch, d.bucketEpoch, true)
end

function Overlord.Sync:BroadcastCaptureBarrier(
    zone, mode, originName, waveId, originGuid, requirement,
    defenderGuidOverride, whisperTarget)
    if not zone or not zone.id or not originName or originName == ""
        or (mode ~= "P" and mode ~= "A" and mode ~= "C")
        or not waveId or waveId == "" or not originGuid or originGuid == ""
        or type(UnitGUID) ~= "function" then return false end
    local defenderGuid = defenderGuidOverride or UnitGUID("player")
    if not defenderGuid or defenderGuid == "" then return false end
    local payload = table.concat({
        zone.id, mode, originName, waveId, originGuid, defenderGuid,
        tostring(math.floor(tonumber(requirement) or 0)), tostring((Overlord.ServerNow and Overlord.ServerNow() or time())),
    }, ":")
    self:SendToGroup("CB", payload)
    self:SendToChannel("CB", payload, true)
    local directTarget = whisperTarget or originName
    if self.SendWhisper then self:SendWhisper("CB", payload, directTarget) end
    self:BroadcastToRelay("CB", payload)
    -- Le CB est une proposition en deux phases : la Barricade n'est consommee
    -- qu'apres le ZS 180 direct du capteur. Quelques retries whisper bornes
    -- evitent donc une divergence si le premier paquet cross-faction est perdu.
    if C_Timer and C_Timer.After then
        for _, delay in ipairs({ 2.5, 5.5, 9.0 }) do
            C_Timer.After(delay, function()
                local remote = zone and zone._remoteCaptureLease
                if mode == "A" then
                    if not zone or zone._localCaptureWaveId ~= waveId
                        or zone._captureBarrierCommitted
                        or not zone._captureBarrierProposalUntil
                        or GetTime() > zone._captureBarrierProposalUntil then return end
                else
                    if not remote or remote.waveId ~= waveId
                        or not remote.barrierLocalProposal then return end
                    if mode == "P" and (remote.barrierAcknowledged
                        or (tonumber(remote.lastHold) or 0) > 20
                        or GetTime() - (remote.openedAt or GetTime()) > 30) then return end
                    if mode == "C" and not remote.barrierCommitted then return end
                end
                if Overlord.Sync and Overlord.Sync.SendWhisper then
                    Overlord.Sync:SendWhisper("CB", payload, directTarget)
                end
            end)
        end
    end
    return true
end

Overlord.Sync.CAPTURE_GUILD_BYTES = 130
function Overlord.Sync:BroadcastCapture(zoneId, completedRequirement)
    -- Capture locale terminee : message final critique, ne jamais le dropper via WaitingForSync.
    -- CanStartLocalCapture bloque deja le demarrage pendant la gate initiale.
    local faction = Overlord.PlayerFaction or ""
    local fullName = self:GetPlayerFullName()
    if not fullName or fullName == "" then return end
    if Overlord.LayerGate then Overlord.LayerGate:NoteOwnCapture(zoneId) end
    local _, cls = UnitClass("player")
    local triggerField = fullName
    if cls and self:IsValidCaptureClassToken(cls) then
        triggerField = fullName .. "|" .. cls
    end

    local zone = Overlord.Zones and Overlord.Zones:GetZone(zoneId)
    local ts = math.floor(tonumber(zone and zone.capturedTime)
        or (Overlord.ServerNow and Overlord.ServerNow()) or time())
    local waveId = zone and Overlord.CaptureLease and Overlord.CaptureLease.GetWaveId
        and Overlord.CaptureLease:GetWaveId(zone) or ""
    local originGuid = type(UnitGUID) == "function" and UnitGUID("player") or ""
    local finalRequirement = Overlord.CaptureLease
        and Overlord.CaptureLease.NormalizeCaptureRequirement
        and Overlord.CaptureLease:NormalizeCaptureRequirement(
            zone, faction, completedRequirement) or nil
    if not finalRequirement then return end
    if zone and waveId ~= "" and originGuid ~= "" then
        zone._lastCaptureFinalWaveId = waveId
        zone._lastCaptureFinalOrigin = fullName
        zone._lastCaptureFinalGuid = originGuid
        zone._lastCaptureFinalRequired = finalRequirement
        zone._lastCaptureFinalAt = GetTime()
    end
    local tail = ":" .. faction .. ":" .. ts
        .. ":" .. tostring(waveId or "") .. ":" .. tostring(originGuid or "")
        .. ":" .. tostring(finalRequirement)
    -- 2.0.8: always with our front mark (an unmarked C is ignored everywhere).
    -- Secours ultra-rare : noms tres longs + royaume, sans la classe.
    -- 2.12.0: then the capturer's guild (Zones SetPointHolder), the first to go when it is too long:
    -- under CAPTURE_GUILD_BYTES the message still fits one whisper at the next hand (two whispers
    -- a contact would hold the kill totals back). The maps bring the guild of the others.
    local OP = Overlord.Outpost
    local ownGuild = OP and OP.GetLocalPlayerGuild and OP:GetLocalPlayerGuild() or ""
    local payload = (ownGuild ~= "" and self:WithFrontMark(zoneId, zoneId .. ":" .. triggerField .. tail
            .. ":" .. ownGuild, self.CAPTURE_GUILD_BYTES) or nil)
        or self:WithFrontMark(zoneId, zoneId .. ":" .. triggerField .. tail,
        self.MAX_CAPTURE_PAYLOAD_BYTES or 250)
        or self:WithFrontMark(zoneId, zoneId .. ":" .. fullName .. tail, self.MAX_CAPTURE_PAYLOAD_BYTES or 250)
    if not payload then return end
    if self.MarkFreshCaptureLeaderboardRow then
        self:MarkFreshCaptureLeaderboardRow(fullName)
    end

    -- En 40v40, C est critique : canal, communaute complete et amis BNet directs.
    -- Un bridge indirect n'est pas une preuve d'identite capteur et ne transporte pas C.
    local largeEvent = self:IsLargeEvent()
    local wideCaptureRelay = true

    local function sendCapturePayload()
        self:SendToGroup("C", payload)
        -- Toujours envoyer au canal en plus (le "C" est critique et rare : 1x par capture).
        -- SendToGroup reste strictement PARTY/RAID : un joueur solo ne duplique donc
        -- plus le meme C deux fois de suite sur CHANNEL.
        self:SendToChannel("C", payload, true)
        -- Les temoins temporels doivent recevoir le C riche avant leur ZS final :
        -- c'est lui qui credite ensuite le classement, pas le simple overlay.
        if self.SendCaptureFinalToNetworkWitnesses then
            self:SendCaptureFinalToNetworkWitnesses(
                zoneId, waveId, originGuid, payload)
        end
        if Overlord:MayRepeatFinalCapture() and wideCaptureRelay then
            self:SendToBNetFriends("C", payload)
            -- C est un terminal rare : diffusion relais a tous, y compris en gros event.
            self:BroadcastToRelay("C", payload)
        end
    end

    local function retryCaptureToRelay()
        -- Reprise legere : une seconde diffusion relais (dedupliquee 10 s chez les
        -- receveurs) couvre une copie perdue sans refaire le fan-out direct.
        if not Overlord:MayRepeatFinalCapture() then return end
        self:BroadcastToRelay("C", payload)
    end

    sendCapturePayload()
    if Overlord.PersonalFeats and Overlord.PersonalFeats.RecordFrontCapture then
        local fid = Overlord.Fronts and Overlord.Fronts.activeFrontId
        if fid then pcall(Overlord.PersonalFeats.RecordFrontCapture, Overlord.PersonalFeats, fid) end
    end

    local function retryFinalCaptureState()
        local z = Overlord.Zones and Overlord.Zones:GetZone(zoneId)
        if not z or z.owner ~= faction then return end
        if not Overlord.Zones:IsNetworkConfirmedCapture(z) then return end
        if Overlord.InstanceSuspended or not Overlord.Sync then return end
        -- Rejoue seulement les chemins critiques + ZS final. Pas de fan-out communaute/BNet supplementaire.
        self:SendToGroup("C", payload)
        self:SendToChannel("C", payload, true)
        self:BroadcastZoneState(z, true, true)
    end
    if Overlord.InActiveFront then
        -- Filet anti-orange 00:00 : deux retries rares apres une vraie capture locale.
        -- Garde ci-dessus empeche de republier un etat stale si la zone a deja ete retag.
        C_Timer.After(2.5, retryFinalCaptureState)
        C_Timer.After(6, retryFinalCaptureState)

        -- Relais communaute retarde (toutes zones) : cross-realm/RP sans C recu au premier envoi.
        -- Au-dela de la fenetre anti-doublon du relais (2 s) : a 1,5 s la reprise etait
        -- absorbee et un C perdu sur le relais n'atteignait jamais l'autre faction.
        -- Les recepteurs dedupliquent deja le C (10 s). Une seule reprise : le relais
        -- copie aussi le C sur le canal, deja limite par Blizzard.
        C_Timer.After(2.5, function()
            if not Overlord.InstanceSuspended and Overlord.Sync then
                retryCaptureToRelay()
            end
        end)
        if zone and zone.isCapital then
            C_Timer.After(4, function()
                if not Overlord.InstanceSuspended and Overlord.Sync then
                    retryCaptureToRelay()
                end
            end)
        end

        -- L'autre faction ne recoit la fin que par les ponts Battle.net, alors que le
        -- debut y est repete toutes les 15 s : toutes les copies ci-dessus partent en
        -- 3 s et se perdent ensemble si un pont sature. Une reprise relais tardive
        -- (chaque copie inonde tout le relais), envoi seul (aucune reponse demandee),
        -- seulement si la zone porte encore cette capture. Les receveurs qui l'ont
        -- deja l'ecartent sans bruit. Sautee si on a deja enchaine une autre capture :
        -- sur un relais sature, ce terminal pourrait evincer notre ZS de debut de siege.
        C_Timer.After(20, function()
            if Overlord.InstanceSuspended or not Overlord.Sync or not Overlord:MayRepeatFinalCapture() then return end
            local z = Overlord.Zones and Overlord.Zones:GetZone(zoneId)
            if not z or z.owner ~= faction or z.status == "in_progress" then return end
            if math.floor(tonumber(z.capturedTime) or 0) ~= ts then return end
            for _, other in ipairs(Overlord.ZoneDatabase or {}) do
                if other.holdAuthorityLocal and other.status == "in_progress" then return end
            end
            -- Chaque copie inonde tout le relais : toujours pour une capitale (rare), et
            -- pour un point ordinaire seulement si notre file relais est calme. Elle se
            -- coupe d'elle-meme quand le reseau est charge (la file locale reflete la charge
            -- globale, chaque client voit les memes inondations).
            if not z.isCapital then
                -- File relais "chaude" = urgent + bulk : les files de rattrapage et d'etat
                -- (pages SR, VB) gonflent le total sans que le relais sature.
                local net = Overlord.Relay
                local queue = net and net.GetQueueSummary and net:GetQueueSummary()
                if not queue then return end
                local hot = (tonumber(queue.total) or 0) - (tonumber(queue.catchup) or 0)
                    - (tonumber(queue.state) or 0)
                if hot > 16 then return end
            end
            self:BroadcastToRelay("C", payload)
        end)
    end

    if Overlord.InActiveFront then
        -- Propage immediatement la capture aux membres de la communaute (cross-realm, cross-faction).
        -- Sans ca, un joueur qui n'est ni dans le meme groupe ni ami BNet avec le capteur
        -- n'apprend la capture qu'au prochain scan communaute periodique (120s de retard).
        -- Le SR garde son role de rattrapage ZA/LK/LC/DM pour les joueurs encore incomplets.
    end
end

-- priv.totalVictoryAnnounced : table priv (debut de fichier)

-- Check de victoire totale apres reception d'une capture/ZS par sync.
-- Appele depuis OnReceiveCapture et OnReceiveZoneState quand une zone passe en "captured".
-- Condition requise : la capitale ennemie doit etre capturee par notre faction (ou la notre
-- par l'ennemi pour la victoire adverse). GetCapturedCount() >= total seul est insuffisant :
-- les SavedVariables d'une session precedente peuvent corrompre le comptage.
function Overlord.Sync:CheckTotalVictoryFromSync()
    -- TV-1 : ne jamais afficher l'ecran hors front (sync passive en ville, donjon, etc.)
    if not Overlord.InActiveFront then return end

    local pf = Overlord.PlayerFaction
    local ef = Overlord.Zones:GetEnemyFaction()
    local front = Overlord.Fronts and Overlord.Fronts:GetCurrentFront()
    local frontId = front and front.id
    if not frontId or priv.totalVictoryAnnounced[frontId] then return end
    -- Conquete persistante (1.7) : la carte d'un front gagne reste au vainqueur, capitale
    -- tombee comprise. Une victoire deja terminee (ou purgee) ne se re-annonce jamais, une
    -- capitale gardee (re-horodatee a la fin de treve) n'est jamais une prise fraiche, et
    -- une autre victoire sur ce front ne compte que 6 h apres la precedente (regle b).
    -- (Lu seulement quand la carte montre une victoire : appel par paquet C/ZS.)
    local releasedEpoch = OverlordDB and OverlordDB.frontTruceResetEpoch
        and tonumber(OverlordDB.frontTruceResetEpoch[frontId]) or 0

    -- Protection : ne pas ecraser une treve active (evite que la reprise de base par le perdant
    -- annule la treve de 15 min en cours). On ne met a jour que si pas de treve OU si c'est une
    -- nouvelle victoire de la meme faction (refresh du timer).
    local currentTruce, _, currentWinner = Overlord.Zones:IsOnVictoryCooldown(frontId)
    local function GetVictoryCaptureTimestamp(winningFaction)
        local capId = Overlord.Fronts and Overlord.Fronts:GetEnemyCapitalId(winningFaction, frontId)
        local cap = capId and Overlord.Zones:GetZone(capId)
        local ts = tonumber(cap and cap.capturedTime) or 0
        return (ts > 0) and ts or (Overlord.ServerNow and Overlord.ServerNow() or time()), cap
    end
    local function VictoryCounts(victoryTs, capital, faction)
        if Overlord.Zones.IsKeptCapitalAfterTruce and Overlord.Zones:IsKeptCapitalAfterTruce(frontId, capital) then
            return false
        end
        if Overlord.Zones.IsFrontVictoryAllowed
            and not select(1, Overlord.Zones:IsFrontVictoryAllowed(frontId, victoryTs)) then
            return false
        end
        -- La carte seule ne prouve pas une victoire : une reprise trop tot (moins de 6 h
        -- apres la precedente, que ce client peut ignorer) a la meme carte. Il faut l'annonce
        -- du capteur (TV en attente de cette preuve, meme heure et meme camp) ou le journal.
        -- Une TV perdue revient par les reponses SR pendant la treve (TV, VT/VF rejoues).
        local pending = priv.pendingTotalVictory and priv.pendingTotalVictory[frontId]
        if pending and math.abs((tonumber(pending.ts) or 0) - victoryTs) <= 5
            and tostring(pending.payload or ""):match("^([^:]+)") == faction then
            return true
        end
        return Overlord.GetDominationVictoryEventNear
            and Overlord:GetDominationVictoryEventNear(frontId, faction, victoryTs) ~= nil or false
    end

    -- 2.0.2: the moment of the victory its capturer announced for this faction, if that
    -- announcement still waits for its proof here and names the moment the capital
    -- fell on our map (see CountZonesNotOwnedByOnFront).
    local function AnnouncedAt(faction)
        local pending = priv.pendingTotalVictory and priv.pendingTotalVictory[frontId]
        local at = pending and tostring(pending.payload or ""):match("^([^:]+)") == faction
            and tonumber(pending.ts) or nil
        if not at then return nil end
        local capitalId = Overlord.Fronts:GetEnemyCapitalId(faction, frontId)
        local capital = capitalId and select(1, Overlord.Fronts:GetZone(capitalId, frontId))
        local stamp = math.floor(tonumber(capital and capital.capturedTime) or 0)
        if stamp <= 0 or math.abs(at - stamp) > 5 then return nil end
        return at
    end

    -- 2.0.2 victory news: the waiting announcement the map now proves came from a friend
    -- of the other faction (see SayVictoryNews).
    -- 2.0.2, no truce: the fallen capital carries the victory's kept stamp (V + 1, see
    -- ForceSyncFrontToWinner); a waiting announcement gives the victory's own moment, the
    -- one the TV path files. Otherwise each late learner would repaint one second later.
    local function TrucelessMoment(faction, victoryTs)
        local announced = AnnouncedAt(faction)
        if announced and Overlord.Zones.GetVictoryCooldownSeconds
            and Overlord.Zones:GetVictoryCooldownSeconds(announced) == 0 then return announced end
        -- 2.3.0: no announcement waits and the journal proves the victory (VictoryCounts):
        -- its moment, when the capital carries the kept stamp (at most 5 s later). The stamp
        -- itself made each such late learner repaint the front one second later, and every
        -- map answer then carried those dates on (a full map pull for each neighbour).
        local ev = Overlord.GetDominationVictoryEventNear
            and Overlord:GetDominationVictoryEventNear(frontId, faction, victoryTs)
        local at = type(ev) == "table" and ev.faction == faction and math.floor(tonumber(ev.victoryTs) or 0) or 0
        if at > 0 and at <= victoryTs and victoryTs - at <= 5 and Overlord.Zones.GetVictoryCooldownSeconds
            and Overlord.Zones:GetVictoryCooldownSeconds(at) == 0 then return at end
        return victoryTs
    end

    local function SayWaitingNews(faction, victoryTs)
        local waiting = priv.pendingTotalVictory and priv.pendingTotalVictory[frontId]
        if not (waiting and waiting.news) or math.abs((tonumber(waiting.ts) or 0) - victoryTs) > 5 then return end
        local who, _, allyK, enemyK = strsplit(":", tostring(waiting.payload or ""))
        if who == faction then self:SayVictoryNews(frontId, faction, victoryTs, allyK, enemyK) end
    end

    -- Victoire de notre faction : capitale ennemie capturee (owner + capturedTime via LocalStateSupportsVictoryTruce).
    if Overlord.Zones and Overlord.Zones.LocalStateSupportsVictoryTruce
        and Overlord.Zones:LocalStateSupportsVictoryTruce(frontId, pf, AnnouncedAt(pf)) then
        -- Capitale seule en sync sans TV : ne pas figer le front si le reste de la carte est encore mixte.
        if Overlord.Zones and Overlord.Zones.CountZonesNotOwnedByOnFront
            and Overlord.Zones:CountZonesNotOwnedByOnFront(frontId, pf, AnnouncedAt(pf)) > 0 then
            return
        end
        local victoryTs, capital = GetVictoryCaptureTimestamp(pf)
        victoryTs = TrucelessMoment(pf, victoryTs)
        if releasedEpoch > 0 and victoryTs <= releasedEpoch + 5 then return end
        if not VictoryCounts(victoryTs, capital, pf) then return end
        SayWaitingNews(pf, victoryTs)
        if OverlordDB and (not currentTruce or currentWinner == pf) then
            Overlord.Zones:SetVictoryCooldown(frontId, pf, victoryTs)
            if Overlord.TryGrantVictoryDominationBonus then
                Overlord:TryGrantVictoryDominationBonus(frontId, pf, victoryTs, false)
            end
            MarkPostVictorySyncGuard(frontId)
        end
        if Overlord.InstanceSuspended then return end
        local factionUpper = (pf == "Horde") and L.VICTORY_FACTION_HORDE or L.VICTORY_FACTION_ALLIANCE
        if Overlord.ZoneControl and Overlord.ZoneControl.WriteLastCampaignStatsFromCurrentZones then
            Overlord.ZoneControl:WriteLastCampaignStatsFromCurrentZones(factionUpper)
        end
        if Overlord.Zones and Overlord.Zones.ForceSyncFrontToWinner then
            Overlord.Zones:ForceSyncFrontToWinner(frontId, pf, victoryTs, true)
        end
        if Overlord.UI then
            Overlord.UI:ShowVictoryScreen(factionUpper)
        end
        priv.totalVictoryAnnounced[frontId] = true
        priv.totalVictoryDeliveredAt[frontId] = victoryTs
        return
    end

    -- Victoire ennemie : notre capitale est capturee par l'ennemi
    -- (cas ou le TV broadcast n'est pas arrive mais les ZS ont converge)
    if Overlord.Zones and Overlord.Zones.LocalStateSupportsVictoryTruce
        and Overlord.Zones:LocalStateSupportsVictoryTruce(frontId, ef, AnnouncedAt(ef)) then
        if Overlord.Zones and Overlord.Zones.CountZonesNotOwnedByOnFront
            and Overlord.Zones:CountZonesNotOwnedByOnFront(frontId, ef, AnnouncedAt(ef)) > 0 then
            return
        end
        local victoryTs, capital = GetVictoryCaptureTimestamp(ef)
        victoryTs = TrucelessMoment(ef, victoryTs)
        if releasedEpoch > 0 and victoryTs <= releasedEpoch + 5 then return end
        if not VictoryCounts(victoryTs, capital, ef) then return end
        SayWaitingNews(ef, victoryTs)
        if OverlordDB and (not currentTruce or currentWinner == ef) then
            Overlord.Zones:SetVictoryCooldown(frontId, ef, victoryTs)
            if Overlord.TryGrantVictoryDominationBonus then
                Overlord:TryGrantVictoryDominationBonus(frontId, ef, victoryTs, false)
            end
            MarkPostVictorySyncGuard(frontId)
        end
        if not Overlord.InstanceSuspended then
            local factionName = (ef == "Horde") and L.VICTORY_FACTION_HORDE or L.VICTORY_FACTION_ALLIANCE
            -- Meme ecran de fin que le broadcast TV.
            if Overlord.ZoneControl and Overlord.ZoneControl.WriteLastCampaignStatsFromCurrentZones then
                Overlord.ZoneControl:WriteLastCampaignStatsFromCurrentZones(factionName)
            end
            if Overlord.Zones and Overlord.Zones.ForceSyncFrontToWinner then
                Overlord.Zones:ForceSyncFrontToWinner(frontId, ef, victoryTs, true)
            end
            Overlord:PrintNotification("|cFFFF4444[Overlord]|r "
                .. Overlord.Sync:FormatTotalVictoryMessage(factionName, frontId))
            if Overlord.UI then
                Overlord.UI:ShowVictoryScreen(factionName)
            end
            priv.totalVictoryAnnounced[frontId] = true
            priv.totalVictoryDeliveredAt[frontId] = victoryTs
        end
    end
end

-- One front per day: a victory dated on a day its front was closed.
function Overlord.Sync:DayRefusesVictory(frontId, rawTs, ts)
    local fronts = Overlord.Fronts
    return fronts ~= nil and fronts.IsRemoteFactOpen ~= nil and not fronts:IsRemoteFactOpen(frontId, rawTs, ts)
end

-- Reception du timestamp de treve via sync regulier (pas le broadcast TV initial).
-- Propage la treve aux joueurs qui n'etaient pas en ligne au moment de la victoire.
function Overlord.Sync:OnReceiveVictoryTimestamp(payload)
    local tsStr, frontId = strsplit(":", payload or "", 2)
    local ts = NormalizeRemoteTimestamp(tsStr) or 0
    if ts <= 0 or not OverlordDB or IsStaleCampaignTimestamp(ts) then return end

    if frontId and frontId ~= "" then
        if self:DayRefusesVictory(frontId, tsStr, ts) then return end
        OverlordDB.frontVictories = OverlordDB.frontVictories or {}
        local fv = OverlordDB.frontVictories[frontId]
        local frontTs = (fv and tonumber(fv.timestamp)) or 0
        -- La meme victoire (a 5 s pres) garde son heure : un VT ne la pousse pas en avant
        -- (sinon la treve s'allonge et la fenetre des tampons de treve glisse).
        if ts > frontTs + 5 then
            local fac = fv and fv.faction
            if fac and Overlord.Zones and Overlord.Zones.SetVictoryCooldown
                and self:RemoteVictoryProven(frontId, fac, ts) then
                Overlord.Zones:SetVictoryCooldown(frontId, fac, ts)
            end
        end
        return
    end

    -- Legacy sans front : impossible a attribuer de facon sure avec plusieurs fronts.
    return
end

-- Preuve locale d'une victoire annoncee par un pair (VF, VT, en-tete SR) : la carte montre
-- tout le front au vainqueur et la capitale prise a +/- 5 s, ce n'est pas une capitale
-- gardee apres une fin de treve, la treve de cette victoire n'est pas deja terminee ici
-- et la regle des 6 h l'autorise.
function Overlord.Sync:RemoteVictoryProven(frontId, faction, ts)
    if not frontId or not faction or not ts or ts <= 0 or not OverlordDB then return false end
    local zones = Overlord.Zones
    if not zones or not zones.LocalStateSupportsVictoryTruce or not Overlord.Fronts then return false end
    local endedEpoch = OverlordDB.frontTruceResetEpoch
        and math.floor(tonumber(OverlordDB.frontTruceResetEpoch[frontId]) or 0) or 0
    local cooldownSec = zones.GetVictoryCooldownSeconds
        and math.floor(tonumber(zones:GetVictoryCooldownSeconds(ts)) or 0) or 900
    if endedEpoch > 0 and ts + cooldownSec <= endedEpoch then return false end
    if zones.IsFrontVictoryAllowed and not select(1, zones:IsFrontVictoryAllowed(frontId, ts)) then
        return false
    end
    -- Strict here (no point set aside, unlike the announcement's own proof): this path
    -- records the victory without repainting the front.
    if not zones:LocalStateSupportsVictoryTruce(frontId, faction) then return false end
    local capitalId = Overlord.Fronts:GetEnemyCapitalId(faction, frontId)
    local capital = capitalId and select(1, Overlord.Fronts:GetZone(capitalId, frontId))
    local proofTs = math.floor(tonumber(capital and capital.capturedTime) or 0)
    if proofTs <= 0 or math.abs(ts - proofTs) > 5 then return false end
    if zones.IsKeptCapitalAfterTruce and zones:IsKeptCapitalAfterTruce(frontId, capital) then return false end
    return true
end

-- Propage la faction gagnante avec le timestamp (message VF, apres VT dans la file SR).
-- Les clients sans handler VF ignorent le message ; VT reste numerique pur pour eux.
function Overlord.Sync:OnReceiveVictoryFaction(payload)
    if not payload or payload == "" or not OverlordDB then return end
    local tsStr, code, frontId = strsplit(":", payload, 3)
    local ts = NormalizeRemoteTimestamp(tsStr) or 0
    if ts <= 0 or IsStaleCampaignTimestamp(ts) then return end
    local fac = nil
    if code == "A" then fac = "Alliance"
    elseif code == "H" then fac = "Horde" end
    if not fac then return end

    if not frontId or frontId == "" then
        local order = Overlord.Fronts and Overlord.Fronts.Order
        if order and #order == 1 then
            frontId = order[1]
        else
            return
        end
    end
    if self:DayRefusesVictory(frontId, tsStr, ts) then return end

    OverlordDB.frontVictories = OverlordDB.frontVictories or {}
    local fv = OverlordDB.frontVictories[frontId]
    local frontTs = (fv and tonumber(fv.timestamp)) or 0
    if ts < frontTs - 30 then return end
    -- La meme victoire deja connue (a 5 s pres) garde son heure (voir VT).
    if frontTs > 0 and math.abs(ts - frontTs) <= 5 then return end
    if Overlord.Zones and Overlord.Zones.SetVictoryCooldown
        and self:RemoteVictoryProven(frontId, fac, ts) then
        local appliedTs = (frontTs > ts) and frontTs or ts
        Overlord.Zones:SetVictoryCooldown(frontId, fac, appliedTs)
    end
end

-- Broadcast de victoire totale a TOUS les joueurs addon (meme hors front)
-- Le payload inclut les totaux ally/enemy kills du snapshot pour que les clients
-- distants puissent afficher les vraies stats de campagne sans avoir de snapshot local.
function Overlord.Sync:BroadcastTotalVictory(victoryTs, victoryBonusPayload)
    local faction = Overlord.PlayerFaction or ""
    local front = Overlord.Fronts and Overlord.Fronts:GetCurrentFront()
    local frontId = front and front.id
    if frontId then priv.totalVictoryAnnounced[frontId] = true end
    MarkPostVictorySyncGuard(frontId)
    local snap = OverlordDB and OverlordDB.lastCampaignStats
    local allyK  = (snap and snap.allyKills)  or 0
    local enemyK = (snap and snap.enemyKills) or 0
    victoryTs = math.floor(tonumber(victoryTs) or (Overlord.ServerNow and Overlord.ServerNow() or time()))
    if frontId then
        -- WoW ne reboucle pas notre propre TV. Marquer aussi la livraison locale
        -- empeche qu'un replay SR du meme timestamp recree popup + annonce.
        priv.totalVictoryDeliveredAt[frontId] = math.max(
            tonumber(priv.totalVictoryDeliveredAt[frontId]) or 0, victoryTs)
    end
    local payload = faction .. ":" .. victoryTs .. ":" .. allyK .. ":" .. enemyK .. ":" .. self:VictoryFrontField(frontId)
    self:SendToGroup("TV", payload)
    self:SendToChannel("TV", payload, true)
    if victoryBonusPayload and victoryBonusPayload ~= "" then
        self:SendToGroup("VB", victoryBonusPayload)
        self:SendToChannel("VB", victoryBonusPayload, true)
    end
    self:SendToBNetFriends("TV", payload)
    do
        local victoryExtras
        if victoryBonusPayload and victoryBonusPayload ~= "" then
            victoryExtras = { { type = "VB", payload = victoryBonusPayload } }
        end
        -- Ordre garanti TV puis VB sur le relais : la preuve de victoire existe
        -- avant l'application du bonus, y compris chez l'autre faction.
        self:BroadcastToRelay("TV", payload, nil, nil, nil, victoryExtras)
        if OverlordDB and OverlordDB.frontVictories then
            for fid, victory in pairs(OverlordDB.frontVictories) do
                local vts = tonumber(victory.timestamp) or 0
                local vf = victory.faction
                local vfCode = (vf == "Alliance") and "A" or (vf == "Horde") and "H" or ""
                if vts > 0 and vfCode ~= "" and not IsStaleCampaignTimestamp(vts) then
                    self:BroadcastToRelay("VT", tostring(vts) .. ":" .. fid)
                    self:BroadcastToRelay("VF", vts .. ":" .. vfCode .. ":" .. fid)
                end
            end
        end
    end
end

function Overlord.Sync:BuildTotalVictoryReplayPayload(frontId, victory)
    if not frontId or frontId == "" or type(victory) ~= "table" then return nil end
    local faction = victory.faction
    local victoryTs = math.floor(tonumber(victory.timestamp) or 0)
    if (faction ~= "Alliance" and faction ~= "Horde") or victoryTs <= 0 then return nil end
    local now = (Overlord.ServerNow and Overlord.ServerNow() or time())
    if now - victoryTs > 7200 or victoryTs > now + MAX_CLOCK_SKEW
        or IsStaleCampaignTimestamp(victoryTs) then return nil end
    local allyK, enemyK = 0, 0
    local snap = OverlordDB and OverlordDB.lastCampaignStats
    if snap and snap.frontId == frontId and snap.faction == faction then
        allyK = math.max(0, math.floor(tonumber(snap.allyKills) or 0))
        enemyK = math.max(0, math.floor(tonumber(snap.enemyKills) or 0))
    end
    return table.concat({
        faction, tostring(victoryTs), tostring(allyK), tostring(enemyK), self:VictoryFrontField(frontId),
    }, ":")
end

-- TV recue sans preuve locale : gardee (une par front, la premiere) et rejouee
-- a 5, 15, 30, 60, 120, 240 puis 540 s cumules. Des que la capture de la capitale est
-- arrivee par C/ZS/ZA, la preuve existe et la TV s'applique ; sinon elle expire.
local TV_RETRY_DELAYS = { 5, 10, 15, 30, 60, 120, 300 }
function Overlord.Sync:DeferTotalVictoryUntilEvidence(frontKey, payload, sender, sourceChannel, ts)
    priv.pendingTotalVictory = priv.pendingTotalVictory or {}
    local current = priv.pendingTotalVictory[frontKey]
    -- The first announcement of a victory keeps its slot: a later packet for the
    -- same moment (other totals in the payload) cannot replace it.
    if current and (current.payload == payload
        or math.abs((tonumber(current.ts) or 0) - (tonumber(ts) or 0)) <= 5) then return end
    local entry = { payload = payload, sender = sender, sourceChannel = sourceChannel, step = 0, ts = ts,
        news = self.MapNewsSource and self:MapNewsSource(sender) or nil }
    priv.pendingTotalVictory[frontKey] = entry
    local function retry()
        if priv.pendingTotalVictory[frontKey] ~= entry then return end
        -- (Nothing is applied in an instance: the victory waits for the way out.)
        if Overlord.InstanceSuspended or (IsInInstance and IsInInstance()) then
            C_Timer.After(30, retry)
            return
        end
        entry.step = entry.step + 1
        Overlord.Sync:OnReceiveTotalVictory(entry.payload, entry.sender, entry.sourceChannel, true)
        if priv.pendingTotalVictory[frontKey] ~= entry then return end
        local delay = TV_RETRY_DELAYS[entry.step + 1]
        if delay then
            C_Timer.After(delay, retry)
        else
            priv.pendingTotalVictory[frontKey] = nil
        end
    end
    C_Timer.After(TV_RETRY_DELAYS[1], retry)
end

-- 2.0.2 victory news. The announcement of a victory (TV) crosses factions live through
-- the relay. A client that only learns it afterwards, first-hand from a friend of the
-- other faction (the TV row of the map answer it asked for: back from a battleground,
-- a reload, a new friend), was the only one of its faction to enter the truce: every
-- channel mate had to ask for a map in turn (thirteen minutes for 43 clients on the
-- bench, during which they went on capturing). It now says the victory once on its
-- channel, after its map news. Nobody is believed on his word: each hearer's own map
-- must prove it, as for the capturer's announcement.
-- Only when the same answer taught us captures we are telling (or just told) our
-- faction: a bridge whose faction was up to date has nothing to add.
function Overlord.Sync:MapNewsUnderWay()
    return priv.mapNews ~= nil
        or (priv.mapNewsSentAt ~= nil and GetTime() - priv.mapNewsSentAt <= 60)
end
function Overlord.Sync:SayVictoryNews(frontId, faction, ts, allyK, enemyK)
    if not frontId or not faction or not ts then return end
    if not self:MapNewsUnderWay() then return end
    priv.victoryNewsSaid = priv.victoryNewsSaid or {}
    if (priv.victoryNewsSaid[frontId] or 0) >= ts then return end
    priv.victoryNewsSaid[frontId] = ts
    local function total(value) return tostring(math.max(0, math.floor(tonumber(value) or 0))) end
    local payload = table.concat({ faction, tostring(ts), total(allyK), total(enemyK),
        self:VictoryFrontField(frontId) }, ":")
    local heardKey = frontId .. ":" .. faction
    -- 15 to 35 s: after the map news, and never several bridges in the same second (the
    -- first one heard on the channel keeps the others quiet).
    C_Timer.After(15 + math.random() * 20, function()
        if Overlord.InstanceSuspended or IsInInstance() then return end
        -- Someone said it on our channel meanwhile, or its truce is over: nothing to say.
        -- Only an announcement of this very moment counts (+-5 s, what hearers can prove):
        -- one for another moment, forged, would otherwise keep every bridge quiet.
        for _, heardTs in ipairs(priv.victoryHeardOnChannel and priv.victoryHeardOnChannel[heardKey] or {}) do
            if math.abs(heardTs - ts) <= 5 then return end
        end
        -- (Fifteen minutes: how long the news is worth saying, truce or not.)
        if (Overlord.ServerNow and Overlord.ServerNow() or time()) > ts + 900 then return end
        priv.victoryNewsSent = (priv.victoryNewsSent or 0) + 1
        -- 2.1.1: no channel: the relay says it, in the guild too.
        if Overlord.Sync:GetChannelId() then
            Overlord.Sync:SendToChannel("TV", payload, true)
        else
            Overlord.Sync:BroadcastToRelay("TV", payload)
        end
    end)
end

-- Reception d'une victoire totale distante.
-- Dans le warfront actif : ecran de victoire ; sinon message chat (non intrusif).
function Overlord.Sync:OnReceiveTotalVictory(payload, sender, sourceChannel, retrying)
    if not payload then return end

    local faction, ts, allyKStr, enemyKStr, frontField = strsplit(":", payload)
    local frontId = self:TakeVictoryFront(frontField)
    if not frontId then return end
    local rawVictoryTs = tonumber(ts)
    local normalizedVictoryTs = rawVictoryTs and NormalizeRemoteTimestamp(rawVictoryTs)
    if not normalizedVictoryTs then return end
    -- La treve utilise le temps local normalise ; la preuve VB conserve en parallele
    -- le timestamp emetteur exact pour lier les deux messages sans ambiguite.
    rawVictoryTs = math.floor(rawVictoryTs)
    ts = math.floor(normalizedVictoryTs)
    if not faction or faction == "" then return end
    if faction ~= "Alliance" and faction ~= "Horde" then return end
    -- ts obligatoire : ts=0 contournait la dedup dbVts et le rejet >2h (forge / paquet casse)
    if ts <= 0 then return end

    -- Rejette les replays de sessions precedentes (> 2h)
    if (Overlord.ServerNow and Overlord.ServerNow() or time()) - ts > 7200 then return end
    -- Une victoire de la semaine passee (relayee juste apres le reset hebdo) ne
    -- repeint jamais le front de la nouvelle semaine (meme garde que VT/VF).
    if IsStaleCampaignTimestamp(ts) then return end
    if self:DayRefusesVictory(frontId, rawVictoryTs, ts) then return end

    -- Ne PAS utiliser priv.totalVictoryAnnounced ici : Initialize() le met a true des qu'il y a eu
    -- une victoire apres le reset hebdo (evite le re-pop de l'ecran au /reload). Sans ce
    -- garde-fou par timestamp, toute TV d'une NOUVELLE victoire (autre faction ou 2e vague
    -- dans la meme semaine) etait ignoree -> desync (ex. Horde 10-0 vs Alliance encore en siege).
    local currentFront = Overlord.Fronts and Overlord.Fronts:GetCurrentFront()
    local currentFrontId = currentFront and currentFront.id
    local appliesToCurrentFront = frontId == currentFrontId
    local proofFrontId = frontId or currentFrontId
    -- Said on our channel (first-hand, or a copy the relay took from the channel): a
    -- victory news of ours for the same front, winner and moment is then not needed.
    local relayContext = Overlord.Relay and Overlord.Relay.context
    if proofFrontId and (sourceChannel == "CHANNEL"
        or (sourceChannel == "BETA" and relayContext
            and (relayContext.transport == "CHANNEL" or relayContext.transport == "GUILD"))) then
        priv.victoryHeardOnChannel = priv.victoryHeardOnChannel or {}
        local heardKey = proofFrontId .. ":" .. faction
        local heard = priv.victoryHeardOnChannel[heardKey] or {}
        priv.victoryHeardOnChannel[heardKey] = heard
        heard[#heard + 1] = ts
        if #heard > 16 then table.remove(heard, 1) end
    end
    local deliveredTs = proofFrontId
        and math.floor(tonumber(priv.totalVictoryDeliveredAt[proofFrontId]) or 0) or 0
    if deliveredTs > 0 and math.abs(ts - deliveredTs) <= 5 then return end
    local truceResetEpoch = proofFrontId and OverlordDB
        and OverlordDB.frontTruceResetEpoch
        and tonumber(OverlordDB.frontTruceResetEpoch[proofFrontId]) or 0
    -- Une TV de l'ancienne victoire ne peut jamais repeindre le front apres le FR.
    if truceResetEpoch > 0 and ts < truceResetEpoch then return end
    -- Deja livre (ou plus ancien) : ignore chat + rejoue d'etat (anti-spam timestamps).
    -- Une nouvelle victoire sur le meme front arrive au plus tot apres la treve.
    local truceSeconds = (Overlord.Zones and Overlord.Zones.GetVictoryCooldownSeconds
        and Overlord.Zones:GetVictoryCooldownSeconds(deliveredTs)) or 900
    if deliveredTs > 0 and ts < deliveredTs + truceSeconds then
        return
    end
    -- Regle (b) : une autre victoire sur ce front ne compte que 6 h apres la precedente
    -- (la meme victoire, a quelques secondes pres, reste livrable).
    if proofFrontId and Overlord.Zones and Overlord.Zones.IsFrontVictoryAllowed
        and not select(1, Overlord.Zones:IsFrontVictoryAllowed(proofFrontId, ts)) then
        return
    end
    local frontVictory = proofFrontId and OverlordDB and OverlordDB.frontVictories
        and OverlordDB.frontVictories[proofFrontId]
    local dbVts = (frontVictory and frontVictory.timestamp) or 0
    -- Comparaison avec tolerance de 30s : si le C est arrive avant le TV, CheckTotalVictoryFromSync
    -- a pu setter dbVts = time() local (quelques secondes apres l'emission du TV par l'emetteur).
    -- Sans tolerance, ts < dbVts rejette le TV -> l'ecran de victoire n'est jamais affiche pour
    -- les joueurs qui ont recu le C en premier (race condition reseau C+TV).
    -- Les vrais replays sont deja filtres par la check "> 2h" ci-dessus.
    if ts < dbVts - 30 then return end

    local localVictoryEvidence = proofFrontId and Overlord.Zones
        and Overlord.Zones.LocalStateSupportsVictoryTruce
        and Overlord.Zones:LocalStateSupportsVictoryTruce(proofFrontId, faction, ts)
    if localVictoryEvidence and Overlord.Fronts and Overlord.Zones then
        local capitalId = Overlord.Fronts:GetEnemyCapitalId(faction, proofFrontId)
        local capital = capitalId and select(1, Overlord.Fronts:GetZone(capitalId, proofFrontId))
        local localProofTs = math.floor(tonumber(capital and capital.capturedTime) or 0)
        if localProofTs <= 0 or math.abs(ts - localProofTs) > 5 then
            localVictoryEvidence = false
        elseif math.abs(ts - dbVts) > 5 and Overlord.Zones.IsKeptCapitalAfterTruce
            and Overlord.Zones:IsKeptCapitalAfterTruce(proofFrontId, capital) then
            -- Capitale gardee apres une fin de treve (epoch + 1) : pas une nouvelle victoire.
            -- (2.0.2 : celle d'une victoire sans treve, victoire + 1, est la victoire meme.)
            -- Une vraie victoire re-horodate tout le front a son heure (ZA du capteur) et
            -- la TV en attente est alors rejouee.
            localVictoryEvidence = false
        end
    end
    -- La carte locale est la seule preuve : la capitale ennemie capturee par cette
    -- faction a +/- 5 s du timestamp annonce. Personne n'est cru sur parole, pas
    -- meme un membre du groupe (un tricheur dans le raid repeignait le front de ses
    -- co-raiders). Toute TV sans preuve attend que le C de la capitale arrive
    -- (urgent, relaye a tout le monde) et est rejouee.
    local trustedVictorySource = false
    if not localVictoryEvidence and not trustedVictorySource then
        if not retrying then
            -- Replay with the timestamp as normalised now: a clamped future stamp
            -- must not drift at every retry while the capital's stamp stays fixed.
            local replay = table.concat({ faction, tostring(ts), allyKStr or "0", enemyKStr or "0",
                frontField }, ":")
            self:DeferTotalVictoryUntilEvidence(proofFrontId or "", replay, sender, sourceChannel, ts)
        end
        return
    end
    local viaFriend = proofFrontId and ((self.MapNewsSource and self:MapNewsSource(sender))
        or (retrying and priv.pendingTotalVictory and priv.pendingTotalVictory[proofFrontId]
            and priv.pendingTotalVictory[proofFrontId].news))
    if proofFrontId and priv.pendingTotalVictory then
        priv.pendingTotalVictory[proofFrontId] = nil
    end
    if viaFriend then self:SayVictoryNews(proofFrontId, faction, ts, allyKStr, enemyKStr) end
    if Overlord.WaitingForSync then Overlord.WaitingForSync = nil end

    -- NOTE : l'ancien check "toutes les zones doivent etre a faction" a ete retire.
    -- Il creait un deadlock : ZA anti-cascade bloquait les 9+ changements post-victoire
    -- -> TV rejete car zones locales pas synced -> Horde reste bloquee sur l'etat de combat.
    -- On fait confiance au TV (emis uniquement apres verif complete cote emetteur).

    if not appliesToCurrentFront then
        if OverlordDB and Overlord.Zones and Overlord.Zones.SetVictoryCooldown and frontId then
            -- Une TV attestee est aussi un etat territorial terminal pour un
            -- front inactif. Ne poser que la treve laissait sa carte ancienne.
            if Overlord.Zones.ForceSyncFrontToWinner then
                Overlord.Zones:ForceSyncFrontToWinner(frontId, faction, ts, true)
            end
            Overlord.Zones:SetVictoryCooldown(frontId, faction, ts)
            if self.RecordVictoryBonusTransportEvidence then
                self:RecordVictoryBonusTransportEvidence(
                    frontId, faction, rawVictoryTs, sender, sourceChannel)
            end
            if Overlord.TryGrantVictoryDominationBonus then
                Overlord:TryGrantVictoryDominationBonus(frontId, faction, rawVictoryTs, false)
            end
        end
        local factionName = (faction == "Horde")
            and L.VICTORY_FACTION_HORDE or L.VICTORY_FACTION_ALLIANCE
        -- (Learnt after its front closed: painted, not announced.)
        if not (Overlord.Fronts.IsFrontClosed and Overlord.Fronts:IsFrontClosed(frontId)) then
            Overlord:PrintNotification(
                "|cFFFFD100[Overlord]|r " .. self:FormatTotalVictoryMessage(factionName, frontId or currentFrontId))
        end
        -- Ne verrouiller l'anti-replay qu'apres tous les effets territoriaux.
        -- Une erreur Lua transitoire laisse ainsi le prochain TV retenter la livraison.
        if proofFrontId then priv.totalVictoryDeliveredAt[proofFrontId] = ts end
        return
    end

    if currentFrontId then priv.totalVictoryAnnounced[currentFrontId] = true end
    if frontId then
        MarkPostVictorySyncGuard(frontId)
    elseif currentFrontId then
        MarkPostVictorySyncGuard(currentFrontId)
    end

    -- Snapshot AVANT reset : capture les kills de cette campagne pour l'ecran de victoire.
    -- Doit etre fait avant le reset des zones ci-dessous.
    local factionUpper = (faction == "Horde") and L.VICTORY_FACTION_HORDE or L.VICTORY_FACTION_ALLIANCE
    local preResetSnap = Overlord.ZoneControl and Overlord.ZoneControl.BuildCampaignKillSnapshot
        and Overlord.ZoneControl:BuildCampaignKillSnapshot(factionUpper)
    local localZonesSnapshot = (preResetSnap and preResetSnap.zones) or {}
    local localAllyKills = (preResetSnap and preResetSnap.allyKills) or 0
    local localEnemyKills = (preResetSnap and preResetSnap.enemyKills) or 0
    local localTotalKills = (preResetSnap and preResetSnap.totalKills) or 0

    -- Enregistre le timestamp et la faction gagnante avant le refresh issu du force-sync.
    if OverlordDB then
        if Overlord.Zones and Overlord.Zones.SetVictoryCooldown then
            Overlord.Zones:SetVictoryCooldown(currentFrontId, faction, ts)
        end
        if self.RecordVictoryBonusTransportEvidence then
            self:RecordVictoryBonusTransportEvidence(
                currentFrontId or frontId, faction, rawVictoryTs, sender, sourceChannel)
        end
        if Overlord.TryGrantVictoryDominationBonus then
            local grantFrontId = currentFrontId or frontId
            -- Timestamp emetteur brut : meme identifiant de victoire que le VB.
            Overlord:TryGrantVictoryDominationBonus(grantFrontId, faction, rawVictoryTs, false)
        end
    end

    -- Force-sync : met toutes les zones au proprietaire gagnant.
    -- Necessaire pour le joueur qui a rate le ZA/ZS post-victoire (ex. deco/reco, lag).
    if Overlord.Zones and Overlord.Zones.ForceSyncFrontToWinner then
        Overlord.Zones:ForceSyncFrontToWinner(currentFrontId, faction, ts, true)
    end

    -- Snapshot pour l'ecran de victoire : jamais fusionner avec lastCampaignStats (meme campaignId
    -- = toute la semaine ; math.max introduisait des kills d'un autre front ou d'une victoire precedente).
    -- Totaux : paquet TV (snapshot emetteur au moment du reset) si non nuls, sinon somme locale.
    -- Lignes par zone : toujours la copie locale avant reset (pas de reutilisation d'un vieux snapshot).
    if OverlordDB then
        -- Meme plafond que ZS (MAX_SYNC_KILLS) : TV vehicule un total agrege auto-declare par
        -- l'emetteur, sans autre controle en aval (affichage direct sur l'ecran de victoire).
        local allyK  = math.min(tonumber(allyKStr)  or 0, TUNING.MAX_SYNC_KILLS)
        local enemyK = math.min(tonumber(enemyKStr) or 0, TUNING.MAX_SYNC_KILLS)
        local useAlly, useEnemy = allyK, enemyK
        if useAlly + useEnemy <= 0 then
            useAlly, useEnemy = localAllyKills, localEnemyKills
        end
        local snapFrontId = (frontId and frontId ~= "") and frontId or currentFrontId
        OverlordDB.lastCampaignStats = {
            faction    = faction,
            allyKills  = useAlly,
            enemyKills = useEnemy,
            totalKills = localTotalKills,
            zones      = localZonesSnapshot,
            campaignId = OverlordDB.campaignId,
            frontId    = snapFrontId,
        }
    end

    local factionName
    if faction == "Horde" then
        factionName = L.VICTORY_FACTION_HORDE
    elseif faction == "Alliance" then
        factionName = L.VICTORY_FACTION_ALLIANCE
    else
        return
    end

    if Overlord.InActiveFront then
        if Overlord.UI then
            Overlord.UI:ShowVictoryScreen(factionName)
        end
    elseif not (Overlord.Fronts.IsFrontClosed and Overlord.Fronts:IsFrontClosed(frontId)) then
        Overlord:PrintNotification("|cFFFFD100[Overlord]|r "
            .. self:FormatTotalVictoryMessage(factionName, frontId or currentFrontId))
    end
    -- Commit de livraison en dernier : les doublons sont bloques uniquement une
    -- fois la treve, les zones et l'affichage effectivement appliques.
    if proofFrontId then priv.totalVictoryDeliveredAt[proofFrontId] = ts end
end

-- Domination hebdo (DM) : voir SyncDomination.lua

-- Envoie l'etat "en cours" d'une zone pour que les autres joueurs voient le timer (sinon seul le capteur le voit).
-- Send() utilise le canal si pas en groupe ; SendToChannel toujours (comme BroadcastCapture) pour couvrir
-- le cas ou le capteur est seul (sans groupe) mais dans le canal.
-- BNet : throttle a 15s PAR ZONE pour les ZS (evite 15 msgs toutes les 5s pendant la capture = deconnexion serveur).
-- Throttle par zone : evite que les ZS d'autres zones (captures recentes) consomment le quota de la zone active.
local lastBNetZSBroadcast = {}   -- zone.id -> GetTime() du dernier envoi BNet ZS
-- Hors gros event : fan-out communaute des fins/debuts de capture (aligne sur BroadcastCapture C).

function Overlord.Sync:BroadcastZoneState(zone, forceBNetZS, primaryOnly)
    if not zone or not zone.id then return end
    local status = zone.status or "available"
    local capturedAt = tonumber(zone.capturedTime) or 0
    if status ~= "in_progress" and zone.owner and capturedAt > 0 then
        -- Sur le reseau, une zone owned + capturedTime reste une capture confirmee
        -- (le status local available/locked ne doit jamais etre broadcast tel quel).
        status = "captured"
    end
    -- Etat final force : capture locale reelle (captured, accompagne BroadcastCapture) ou
    -- revert capteur apres echec de capture (available/captured decide par un joueur present
    -- sur le disque). Ces messages one-shot ne doivent etre bloques par aucune gate (regle dure).
    local isForcedFinalState = forceBNetZS and (status == "captured" or status == "available")
    -- Ne pas broadcaster tant qu'on attend la sync initiale ou le snapshot reseau :
    -- nos donnees locales peuvent etre stale et empoisonneraient les autres clients.
    if Overlord.WaitingForSync and not isForcedFinalState then return end
    if Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending() and not isForcedFinalState then return end
    if status == "captured"
        and not isForcedFinalState
        and Overlord.LocalFrontAwaitingNetworkSnapshot
        and Overlord:LocalFrontAwaitingNetworkSnapshot() then
        return
    end
    local kills = zone.killsCurrent or 0
    local holdTime = math.floor(zone.holdTimeElapsed or 0)
    -- Une capture confirmee doit porter son timestamp de capture, pas "maintenant".
    -- Sinon une zone restauree avec updatedAt=0 devient faussement ultra-fraiche en ZS/ZA.
    local ua = zone.updatedAt
    local ts
    if status == "captured" and capturedAt > 0 then
        ts = capturedAt
    else
        -- En Lua, 0 est truthy : updatedAt == 0 ne doit pas produire ts=0 pour les etats non captures.
        ts = (ua and ua > 0) and ua or (Overlord.ServerNow and Overlord.ServerNow() or time())
    end
    local ownerCode = ""
    if zone.owner == "Alliance" then ownerCode = "A"
    elseif zone.owner == "Horde" then ownerCode = "H" end
    -- Ne pas envoyer un ZS qui exige un propriétaire sans owner valide.
    if (status == "captured" or status == "in_progress") and ownerCode == "" then
        return
    end
    -- holdTimeRequired (8e champ) : timer de siege capitale (480 s fixe, sync cross-client).
    -- 9e champ : notre capture (nom local) ou relais du nom ennemi (zsRelayCapturerName).
    -- 10e champ optionnel : shard du capteur (si 9e champ present).
    -- (Seventh field: once the siege phase, 0 since. 2.4.0: 1 while our own capture's timer
    -- goes down because we are off the point; a member of our group standing on it then
    -- carries the capture on, CaptureLease ShouldRelieve. Older clients read a number there
    -- and do nothing with it.)
    local siegePhase = 0
    if status == "in_progress" and zone.isHolding and zone.holdAuthorityLocal and zone.isPaused == true
        and zone.owner == Overlord.PlayerFaction then
        siegePhase = 1
    end
    local holdReq = math.floor(zone.holdTimeRequired or 120)
    if status == "in_progress" and zone.isCapital and zone.owner
        and Overlord.Zones and Overlord.Zones.GetCapitalSiegeHoldRequired then
        holdReq = math.floor(Overlord.Zones:GetCapitalSiegeHoldRequired(zone, zone.owner, holdReq))
        zone.holdTimeRequired = holdReq
    end
    local capturerName = ""
    local capturerShard = ""
    local recentFinalProof = status == "captured" and zone._lastCaptureFinalWaveId
        and zone._lastCaptureFinalGuid and zone._lastCaptureFinalAt
        and GetTime() - zone._lastCaptureFinalAt <= 15
    local terminalLocalWave = status == "captured"
        and (zone._localCaptureWaveId ~= nil or recentFinalProof)
    -- 2.12.1: our capture given up over one made on another layer since it began (MoveLocalBase): this
    -- state would sign that capture with our name. The release of our wave (ZR) says all there is to say.
    if terminalLocalWave and not recentFinalProof and Overlord.CaptureLease and Overlord.CaptureLease.WaveBeganAt
        and capturedAt >= (Overlord.CaptureLease:WaveBeganAt(zone._localCaptureWaveId) or math.huge) then return end
    if (status == "in_progress" or terminalLocalWave) and Overlord.PlayerFaction then
        if terminalLocalWave or (zone.isHolding and zone.holdAuthorityLocal
            and zone.owner == Overlord.PlayerFaction) then
            capturerName = (recentFinalProof and zone._lastCaptureFinalOrigin)
                or self:GetPlayerFullName() or ""
            -- 2.7.0: our capture names our mark (Layers OL), numbered now if it had no number:
            -- its alert reads "layer #OL37" for everybody.
            local shardMod = Overlord.Shard
            local mark = capturerName ~= "" and shardMod and ((shardMod.MarkForCapture
                and shardMod:MarkForCapture()) or shardMod.currentShardID) or nil
            if mark ~= nil then capturerShard = tostring(mark) end
        elseif zone.owner and zone.owner ~= Overlord.PlayerFaction then
            local r = zone.zsRelayCapturerName
            if r and type(r) == "string" then
                local t = r:match("^%s*(.-)%s*$") or ""
                if t ~= "" and #t >= 2 and #t <= 50 then capturerName = t end
            end
            if capturerName ~= "" and zone.zsRelayCapturerShard then
                capturerShard = tostring(zone.zsRelayCapturerShard)
            end
        end
    end
    local waveId = (status == "in_progress" or terminalLocalWave) and Overlord.CaptureLease
        and Overlord.CaptureLease.GetWaveId
        and Overlord.CaptureLease:GetWaveId(zone) or ""
    if terminalLocalWave and (not waveId or waveId == "") then
        waveId = zone._lastCaptureFinalWaveId or ""
    end
    -- Le GUID voyage aussi pendant la vague locale. Les anciens clients ignorent
    -- ce champ en in_progress ; les nouveaux peuvent ainsi lier tous les
    -- heartbeats d'un temoin reseau au meme personnage Blizzard.
    local localOriginWave = terminalLocalWave or (status == "in_progress"
        and zone.holdAuthorityLocal and zone.owner == Overlord.PlayerFaction)
    local originGuid = localOriginWave and ((recentFinalProof and zone._lastCaptureFinalGuid)
        or (type(UnitGUID) == "function" and UnitGUID("player"))) or ""
    local finalRequirement = terminalLocalWave and ((recentFinalProof
        and zone._lastCaptureFinalRequired) or holdReq) or ""
    local payload = zone.id .. ":" .. status .. ":" .. kills .. ":" .. holdTime .. ":" .. ownerCode .. ":" .. ts .. ":" .. siegePhase .. ":" .. holdReq .. ":" .. capturerName
        .. ":" .. capturerShard .. ":" .. (waveId or "") .. ":" .. tostring(originGuid or "")
        .. ":" .. tostring(finalRequirement or "")
    -- 2.0.8: copies carry our front mark; the witness whispers below add their Q/W
    -- fields to the unmarked payload, and the mark after them.
    local wire = self:WithFrontMark(zone.id, payload)
    if not wire then return end
    self:SendToGroup("ZS", wire)
    -- (2.4.0, primaryOnly "group": the timer of our capture going down, ZoneControl. Our group
    -- and nobody else: before, nothing at all was said of it.)
    if primaryOnly == "group" then return end
    -- SendToChannel toujours (pas seulement si groupe) : aligne le comportement sur BroadcastCapture.
    -- Sans ca, un capteur solo n'envoie pas au canal -> les joueurs ennemis du meme canal ne voient rien.
    -- critical : captured (fin d'etat) et revert force vers available (fin d'echec de capture).
    -- Tick de notre propre capture : prioritaire au plus une fois par 15 s (meme
    -- message, aucun envoi de plus), sinon un capteur solo voyait ses ticks refuses
    -- par le budget du canal et les observateurs geler son minuteur.
    local criticalTick = false
    if status == "in_progress" and localOriginWave then
        local nowTick = GetTime()
        if nowTick - (zone._lastCriticalZsTickAt or 0) >= 15 then
            zone._lastCriticalZsTickAt = nowTick
            criticalTick = true
        end
    end
    self:SendToChannel("ZS", wire, status == "captured" or isForcedFinalState or criticalTick)
    if primaryOnly then return end
    -- BNet : throttle adaptatif par zone.
    -- En event normal : 15s entre chaque ZS BNet par zone (pas de saturation).
    -- En event massif (15+ joueurs Overlord visibles) : 60s au lieu de skip complet.
    -- Le skip complet supposait que le canal suffit pour la faction adverse, mais le canal Overlord
    -- est separe par faction en Warmode -> les ZS Horde ne parviennent jamais a l'Alliance via canal.
    -- Avec 60s : garanti qu'au moins le ZS initial (in_progress) arrive a la faction adverse via BNet.
    -- forceBNetZS : barricade - l'attaquant doit recevoir tout de suite le timer a 4 min.
    -- On utilise la communaute (cross-realm, cross-faction) EN PREMIER car c'est le canal
    -- le plus fiable et le plus large. BNet couvre les amis que la communaute ne touche pas.
    if Overlord.InActiveFront or (status == "captured" and Overlord:MayRepeatFinalCapture()) then
        if forceBNetZS then
            -- Barricade : envoi immediat communaute. Captured en event massif : echantillonne.
            local largeEvent = self:IsLargeEvent()
            -- Notre propre finale part toujours (un paquet par capture) ; les recopies
            -- d'une finale d'un autre restent echantillonnees en gros event.
            local allowWideRelay = (not largeEvent) or status ~= "captured" or terminalLocalWave
                or (math.random() <= 0.20)
            if allowWideRelay then
                self:BroadcastToRelay("ZS", wire)
                lastBNetZSBroadcast[zone.id] = GetTime()
                self:SendToBNetFriends("ZS", wire)
            end
        else
            local now = GetTime()
            local lastForZone = lastBNetZSBroadcast[zone.id] or 0
            local largeEvent = self:IsLargeEvent()
            -- Large event: 60 s between wide copies, except during the first 45 s of a wave, so a
            -- start notice lost on the way (queue refusal, throttled channel) is retried at 15 s.
            local wideInterval = (largeEvent and not (status == "in_progress" and holdTime <= 45))
                and 60 or TUNING.BNET_ZS_INTERVAL
            local isCaptureStart = (status == "in_progress" and holdTime <= 5)
            local isCaptureEnd = (status == "captured")
            -- Hors gros event : ZS captured immediate (pas d'attente 15s) pour l'observateur cross-faction.
            if isCaptureStart or (isCaptureEnd and not largeEvent) or now - lastForZone >= wideInterval then
                lastBNetZSBroadcast[zone.id] = now
                self:BroadcastToRelay("ZS", wire)
                self:SendToBNetFriends("ZS", wire)
            end
        end
    end
    -- Trois whispers maximum toutes les 15 s, vers les memes cibles pour toute la
    -- vague. Le payload W n'est jamais diffuse largement et n'ajoute aucun scan.
    if localOriginWave and self.SendCaptureNetworkWitnessHeartbeat then
        self:SendCaptureNetworkWitnessHeartbeat(
            zone, payload, status, holdTime, waveId, holdReq,
            zone.owner, capturerName, originGuid)
    end
end

-- ==================== Sync de proximite (nameplates) ====================
-- Event-driven : NAME_PLATE_UNIT_ADDED = un joueur entre en vue. SR en whisper pour sync cross-realm hors raid.
-- Messages addon invisibles. Throttle : 90s par joueur, max 5 SR/seconde (anti-burst).

local proximityBurstCount = 0
local proximityBurstTime = 0
local PROXIMITY_COOLDOWN = 90
local PROXIMITY_MAX_PER_SECOND = 3
local lastProximitySR = Overlord.Sync:NewBoundedSessionLedger(576, 0, PROXIMITY_COOLDOWN)

-- Large event : etat du rattrapage raid stocke dans priv pour conserver une marge
-- sous la limite des 200 locals du chunk Lua principal.

function Overlord.Sync:IsLargeEvent()
    local now = GetTime()
    if now - cachedIsLargeTime < IS_LARGE_CACHE_TTL then
        return cachedIsLarge
    end
    cachedIsLargeTime = now
    if IsInRaid() and GetNumGroupMembers() >= 20 then
        cachedIsLarge = true
        return true
    end
    nearbyAddonTimestamps:Prune(now, 8)
    cachedIsLarge = nearbyAddonTimestamps:HasAtLeast(now, LARGE_EVENT_THRESHOLD)
    return cachedIsLarge
end

-- Cibles whisper SR en raid : anneau du roster a partir de notre propre slot.
-- Chaque membre recoit ainsi au plus quelques demandes par vague, au lieu de concentrer
-- les reponses completes (et leurs tris O(N)) sur le chef et raid1.
local function CollectRaidSyncWhisperTargets(maxCount)
    local out = {}
    maxCount = maxCount or priv.raidLateJoinSrMaxTargets
    if not IsInGroup() then return out end
    local inRaid = IsInRaid()
    local prefix = inRaid and "raid" or "party"
    local count = inRaid and GetNumGroupMembers() or 4
    local leaders, others = {}, {}
    local roster = {}
    local selfIndex = nil
    local sync = Overlord.Sync

    for i = 1, count do
        local unit = prefix .. i
        if UnitExists(unit) then
            local full = sync and sync.CanonicalForeverNameFromUnit
                and sync:CanonicalForeverNameFromUnit(unit) or nil
            if full and full ~= "" then
                roster[#roster + 1] = full
                if UnitIsUnit(unit, "player") then
                    selfIndex = #roster
                elseif UnitIsGroupLeader(unit) then
                    leaders[#leaders + 1] = full
                else
                    others[#others + 1] = full
                end
            end
        end
    end

    if inRaid and selfIndex and #roster > 1 then
        local knownAddon, fallback = {}, {}
        local peerCount = #roster - 1
        local startOffset = ((tonumber(priv.raidLateJoinTargetCursor) or 0) % peerCount) + 1
        for step = 0, peerCount - 1 do
            local offset = ((startOffset + step - 1) % peerCount) + 1
            local idx = ((selfIndex + offset - 1) % #roster) + 1
            if idx ~= selfIndex then
                local full = roster[idx]
                if Overlord.Sync:IsNearbyAddonSender(full) then
                    knownAddon[#knownAddon + 1] = full
                else
                    fallback[#fallback + 1] = full
                end
            end
        end
        -- Les emetteurs addon recents sont des cibles prouvees. Le reste du roster
        -- demeure un filet de decouverte, mais son point de depart tourne a chaque vague.
        for _, list in ipairs({ knownAddon, fallback }) do
            for _, full in ipairs(list) do
                if #out >= maxCount then break end
                out[#out + 1] = full
            end
            if #out >= maxCount then break end
        end
        return out
    end

    -- Secours party ou roster raid incomplet pendant un changement de groupe.
    for _, full in ipairs(leaders) do
        if #out >= maxCount then break end
        out[#out + 1] = full
    end
    for _, full in ipairs(others) do
        if #out >= maxCount then break end
        out[#out + 1] = full
    end
    return out
end

function Overlord.Sync:ClearRaidLateJoinCatchUpPending()
    priv.raidLateJoinCatchUpPending = false
    priv.raidLateJoinForceNext = false
    priv.raidLateJoinFollowUpTarget = nil
    wipe(priv.raidLateJoinExpectedResponders)
end

function Overlord.Sync:MarkRaidLateJoinCatchUpPending()
    priv.raidLateJoinCatchUpPending = true
    priv.raidLateJoinForceNext = true
end

-- Une page ZA en whisper provenant d'une cible attendue constitue l'ACK du dump SR.
-- Le simple succes syntaxique de SendAddonMessage ne ferme plus le rattrapage.
function Overlord.Sync:NoteRaidLateJoinCatchUpResponse(sender, msgType, channel, payload)
    if (channel ~= "WHISPER" and not (channel == "BETA" and Overlord.Relay and Overlord.Relay:IsTargetedDispatch())) or msgType ~= "ZA" or not sender or sender == "" then
        return false
    end
    local snapshotId, pageIndex, pageCount, body =
        tostring(payload or ""):match("^@([%w_-]+):(%d+):(%d+)|(.*)$")
    pageIndex, pageCount = tonumber(pageIndex), tonumber(pageCount)
    if not snapshotId or #snapshotId > 40
        or not pageIndex or not pageCount or pageIndex < 1
        or pageCount < 1 or pageIndex > pageCount
        or pageCount > self.ZA_SNAPSHOT_MAX_PAGES
        or #body > self.ZA_SNAPSHOT_BODY_BYTES then
        return false
    end
    local key = self.GetCaptureContributorDedupKey
        and self:GetCaptureContributorDedupKey(sender) or tostring(sender):lower()
    key = key and key:lower() or ""
    local expiresAt = priv.raidLateJoinExpectedResponders[key]
    if not expiresAt then return false end
    if GetTime() > expiresAt then
        priv.raidLateJoinExpectedResponders[key] = nil
        return false
    end
    priv.raidLateJoinCatchUpPending = false
    priv.raidLateJoinForceNext = false
    wipe(priv.raidLateJoinExpectedResponders)
    return true
end

-- Budget global 3 whispers / 90 s pour le rattrapage raid et sa relance.
function Overlord.Sync:TryConsumeRaidLateJoinWhisperBudget()
    local now = GetTime()
    if now - priv.raidLateJoinSrBurstStart >= priv.raidLateJoinSrBurstWindow then
        priv.raidLateJoinSrBurstStart = now
        priv.raidLateJoinSrBurstCount = 0
    end
    if priv.raidLateJoinSrBurstCount >= priv.raidLateJoinSrBurstMax then
        return false
    end
    priv.raidLateJoinSrBurstCount = priv.raidLateJoinSrBurstCount + 1
    return true
end

-- Un whisper SR vers un membre du roster (reponse garantie cote receveur).
function Overlord.Sync:SendRaidLateJoinSyncWhisper(fullName)
    if not fullName or fullName == "" then return false end
    if not Overlord.InActiveFront or Overlord.InstanceSuspended then return false end
    if not self:IsLargeEvent() then return false end
    if not IsInGroup() then return false end

    if not self:SenderIsInOurGroup(fullName) then return false end

    local now = GetTime()
    if lastProximitySR:Get(fullName, now) ~= nil then
        return false
    end
    if not lastProximitySR:CanRemember(fullName, now, false) then return false end
    if not self:TryConsumeRaidLateJoinWhisperBudget() then return false end

    if not self:SendWhisper("SR", SRPayload("T"), fullName) then return false end
    if not lastProximitySR:Remember(fullName, now, now, false) then return false end
    for key, expiresAt in pairs(priv.raidLateJoinExpectedResponders) do
        if now > (tonumber(expiresAt) or 0) then
            priv.raidLateJoinExpectedResponders[key] = nil
        end
    end
    local responderKey = self.GetCaptureContributorDedupKey
        and self:GetCaptureContributorDedupKey(fullName) or fullName:lower()
    responderKey = responderKey and responderKey:lower() or ""
    if responderKey ~= "" then
        priv.raidLateJoinExpectedResponders[responderKey] = now + 180
    end
    return true
end

-- Late joiner / entree front : demande une photo territoriale a deux voisins repartis
-- dans l'anneau du roster (whisper, pas le canal 18 %).
function Overlord.Sync:RequestRaidLeaderboardCatchUp()
    if not Overlord.IsInitialized or not Overlord.InActiveFront then return end
    if Overlord.InstanceSuspended then return end
    if not self:IsLargeEvent() then return end
    if not IsInGroup() then return end
    if Overlord.IsDayTurnQuiet and Overlord:IsDayTurnQuiet() then return end

    local now = GetTime()
    if not priv.raidLateJoinForceNext
        and now - priv.lastRaidLateJoinSr < priv.raidLateJoinSrGlobalCooldown then
        return
    end
    -- Appele depuis chaque nameplate alliee (20-40 par image quand un groupe arrive).
    -- Avec le drapeau force et le budget whisper epuise, rien ne partait mais le roster
    -- de 40 unites etait reconstruit a chaque plaque : un essai au plus toutes les 5 s,
    -- et aucun si le budget de la fenetre courante est deja consomme.
    if now - (tonumber(priv.lastRaidLateJoinAttemptAt) or -math.huge) < 5 then return end
    if now - priv.raidLateJoinSrBurstStart < priv.raidLateJoinSrBurstWindow
        and priv.raidLateJoinSrBurstCount >= priv.raidLateJoinSrBurstMax then
        return
    end
    priv.lastRaidLateJoinAttemptAt = now

    local targets = CollectRaidSyncWhisperTargets(priv.raidLateJoinSrMaxTargets + 1)
    if #targets == 0 then return end
    priv.raidLateJoinTargetCursor =
        (tonumber(priv.raidLateJoinTargetCursor) or 0) + math.max(1, #targets)
    priv.raidLateJoinFollowUpTarget = targets[priv.raidLateJoinSrMaxTargets + 1]
    priv.raidLateJoinFollowUpAt = now

    local sent = 0
    for i = 1, math.min(priv.raidLateJoinSrMaxTargets, #targets) do
        local name = targets[i]
        if self:SendRaidLateJoinSyncWhisper(name) then
            sent = sent + 1
        end
    end
    if sent > 0 then
        priv.lastRaidLateJoinSr = now
        priv.raidLateJoinCatchUpPending = true
        priv.raidLateJoinForceNext = false
    end
end

-- Relance legere (entree front) : 3e membre si le budget burst le permet, sans cooldown global 90s.
function Overlord.Sync:RequestRaidLeaderboardCatchUpFollowUp()
    if not Overlord.IsInitialized or not Overlord.InActiveFront then return end
    if Overlord.InstanceSuspended then return end
    if not self:IsLargeEvent() or not IsInGroup() then return end
    if Overlord.IsDayTurnQuiet and Overlord:IsDayTurnQuiet() then return end

    local target = priv.raidLateJoinFollowUpTarget
    if not target or GetTime() - (tonumber(priv.raidLateJoinFollowUpAt) or 0) > 30 then
        return
    end
    priv.raidLateJoinFollowUpTarget = nil
    self:SendRaidLateJoinSyncWhisper(target)
end

-- Rafraichit le classement (classe depuis nameplates) si la fenetre est ouverte - throttle 2s.
-- OnNameplateAdded persiste deja la classe de l'unite visible ; le scan global des lignes
-- leaderboard reste reserve aux lectures lourdes (UI/export) pour eviter les pics en 100v100.
local lastLbClassRefreshFromNp = 0

function Overlord.Sync:MaybeLeaderboardClassRefreshFromNameplate()
    local lbUI = Overlord.LeaderboardUI
    if not lbUI or not lbUI.IsShown or not lbUI:IsShown() then
        self._lbNpRefreshPending = nil -- the window repaints in full when it opens
        return
    end
    local now = GetTime()
    if now - lastLbClassRefreshFromNp < TUNING.LB_CLASS_REFRESH_FROM_NP_INTERVAL then
        -- A change held back by the throttle is painted by the next nameplate.
        self._lbNpRefreshPending = true
        return
    end
    lastLbClassRefreshFromNp = now
    self._lbNpRefreshPending = nil
    -- OnNameplateAdded appelle deja SetPlayerClassFromSync pour l'unite concernee :
    -- un simple rafraichissement suffit, aucun scan des unites visibles.
    if lbUI.RequestRefresh then
        lbUI:RequestRefresh()
    elseif lbUI.RefreshIfVisible then
        lbUI:RefreshIfVisible()
    end
end

-- Traite un joueur qui vient d'apparaitre a l'ecran (nameplate)
-- Utilise GetUnitName(unit, true) pour le format cross-realm recommande par l'API WoW
-- Whisper addon = allie meme faction. Une nameplate ennemie declenche la vague SR:T elue :
-- annulation par canal partage meme-royaume, plus echantillon communautaire cross-realm borne.
-- Large event : une apparition alliee declenche au plus le rattrapage distribue du roster.
-- Hors large event : whisper allie classique (90s/joueur, hors groupe).
-- WoW 12.0.5 : SafeGetUnitName gere les secret values
function Overlord.Sync:OnNameplateAdded(unit)
    if not Overlord.IsInitialized or not Overlord.InActiveFront then return end
    -- WoW 12.0.5 : ne rien faire en instance (evite taint sur tables C_Club/Unit)
    if Overlord.InstanceSuspended then return end
    -- NAME_PLATE_UNIT_ADDED concerne surtout des PNJ. Les rejeter avant IsLargeEvent
    -- evite qu'une rafale de creatures rescane la table des emetteurs addon.
    if not unit or not UnitExists(unit) or not UnitIsPlayer(unit) then return end
    local now = GetTime()
    lastProximitySR:Prune(now, 8)
    local isLarge = Overlord.Sync:IsLargeEvent()
    -- WoW 12.0.5 : SafeGetUnitName gere les secret values
    local rawName = Overlord:SafeGetUnitName(unit, true)
    local fullName = self:CanonicalForeverName(rawName)
    if not fullName or fullName == "" then return end
    -- Classe : tout joueur en nameplate est une unite valide - imperative pour le classement.
    local _, plateClass = UnitClass(unit)
    local metaChanged = false
    if plateClass and plateClass ~= "" and self:IsValidCaptureClassToken(plateClass)
        and Overlord.Leaderboard and Overlord.Leaderboard.SetPlayerClassFromSync then
        if Overlord.Leaderboard:SetPlayerClassFromSync(fullName, plateClass) then metaChanged = true end
    end
    local faction = UnitFactionGroup(unit)
    if faction and faction ~= "" then
        if Overlord.Leaderboard:SetPlayerFaction(fullName, faction) then metaChanged = true end
    end
    -- Nothing new on this unit: the open ranking has nothing to repaint (it used to
    -- rebuild every 2 s near other players for a class and faction already known).
    if metaChanged or self._lbNpRefreshPending then
        self:MaybeLeaderboardClassRefreshFromNameplate()
    end
    -- Faction inconnue (unite pas encore chargee) : ne pas whisper, risque d'erreur visible
    if not faction or faction == "" then return end
    local myFaction = UnitFactionGroup("player")
    if faction ~= myFaction then
        -- Une nameplate ennemie apparait chez beaucoup de clients au meme instant.
        -- Passer par l'election territoriale partagee evite autant de SR canal completes
        -- que de joueurs presents ; un seul callback local peut rester en attente.
        local key = "enemy_sr"
        local last = lastProximitySR:Get(key, now, 20)
        if not last then
            if not lastProximitySR:Remember(key, now, now, false) then return end
            if self.ScheduleActivePeriodicCatchUp then
                self:ScheduleActivePeriodicCatchUp()
            end
        end
        return
    end

    -- Gros event : ne jamais viser directement la nameplate visible. Un tank/chef vu
    -- par tout le raid recevrait sinon des dizaines de demandes completes simultanees.
    -- Le rattrapage en anneau partage le meme cooldown global et repartit la charge.
    if isLarge then
        self:RequestRaidLeaderboardCatchUp()
        return
    end

    local now = GetTime()
    if now - proximityBurstTime >= 1 then
        proximityBurstTime = now
        proximityBurstCount = 0
    end
    if proximityBurstCount >= PROXIMITY_MAX_PER_SECOND then return end

    local myName = self:GetPlayerFullName()
    -- WoW 12.0.5 : SafeUnitName gere les secret values
    local myShortName = Overlord:SafeUnitName("player")
    -- SafeStringEquals pour comparer avec les noms potentiellement secrets
    if Overlord:SafeStringEquals(fullName, myName)
        or Overlord:SafeStringEquals(fullName, myShortName)
        or self:SenderIsInOurGroup(fullName) then return end

    local last = lastProximitySR:Get(fullName, now)
    if not last then
        if not lastProximitySR:Remember(fullName, now, now, false) then return end
        proximityBurstCount = proximityBurstCount + 1
        self:SendWhisper("SR", SRPayload("T"), fullName)
    end
end

-- Scan unique des nameplates deja visibles (quand on entre en front ou /reload sur place)
-- Etale sur 20s (0.5s par nameplate) pour eviter le burst avec 40 joueurs a proximite.
-- Ticker unique avec compteur : 1 closure par scan au lieu de 40 C_Timer.After (pression GC).
function Overlord.Sync:ProximitySync()
    if not Overlord.IsInitialized or not Overlord.InActiveFront then return end
    if Overlord.InstanceSuspended then return end
    if self.IsLargeEvent and self:IsLargeEvent() then return end
    if self._proximityScanTicker then
        self._proximityScanTicker:Cancel()
        self._proximityScanTicker = nil
    end
    local tokens = self._proximityNameplateTokens
    if not tokens then
        tokens = {}
        for i = 1, 40 do tokens[i] = "nameplate" .. i end
        self._proximityNameplateTokens = tokens
    end
    self:OnNameplateAdded(tokens[1])
    local index = 1
    self._proximityScanTicker = C_Timer.NewTicker(0.5, function()
        index = index + 1
        if not Overlord.InActiveFront or Overlord.InstanceSuspended then
            local sync = Overlord.Sync
            if sync and sync._proximityScanTicker then
                sync._proximityScanTicker:Cancel()
                sync._proximityScanTicker = nil
            end
            return
        end
        Overlord.Sync:OnNameplateAdded(tokens[index])
    end, 39)
end

-- Re-scan periodique des nameplates visibles (cross-realm : pas de canal partage, on doit re-demander)
local proximityRescanTicker = nil
function Overlord.Sync:StartProximityRescan()
    if proximityRescanTicker then proximityRescanTicker:Cancel() end
    proximityRescanTicker = C_Timer.NewTicker(60, function()
        if not Overlord.IsInitialized or not Overlord.InActiveFront then return end
        Overlord.Sync:ProximitySync()
    end)
end

function Overlord.Sync:StopProximityRescan()
    if proximityRescanTicker then
        proximityRescanTicker:Cancel()
        proximityRescanTicker = nil
    end
end

function Overlord.Sync:StartProximitySync()
    -- Event NAME_PLATE_UNIT_ADDED deja enregistre dans Initialize. Scan initial si deja en front.
    C_Timer.After(1, function()
        if Overlord.InActiveFront and not Overlord.InstanceSuspended then
            Overlord.Sync:ProximitySync()
        end
    end)
    -- Re-scan toutes les 60s pour cross-realm (Melicole-Hyjal etc : pas de canal partage)
    self:StartProximityRescan()
end

-- Election periodique sans nouveau message wire : chaque client etale son callback sur
-- la meme fenetre deterministe a partir de Nom-Royaume. Cela couvre aussi les solos et
-- groupes differents d'un meme canal de royaume ; son premier SR annule les callbacks suivants.
-- Le petit rang roster ne sert que de departage local. Si le premier client disparait,
-- le suivant emet naturellement dans la meme fenetre, bien avant la periode suivante.
function Overlord.Sync:GetActivePeriodicCatchUpElectionDelay()
    local selfName = self.GetPlayerFullName and self:GetPlayerFullName() or ""
    local function sortKey(name)
        if type(name) ~= "string" or name == "" then return "" end
        local key = self.GetCaptureContributorDedupKey
            and self:GetCaptureContributorDedupKey(name) or name:lower()
        return type(key) == "string" and key:lower() or ""
    end
    local selfKey = sortKey(selfName)
    if selfKey == "" then return 0 end

    -- Modulo premier assez grand : resolution sub-ms sur 8 s, sans bitops ni allocation.
    -- Le delai reste stable pour un personnage : les groupes/solos qui partagent le
    -- canal de royaume peuvent s'annuler. Le cross-realm reste un echantillon commu
    -- borne, pas une election universelle que le client ne pourrait pas observer.
    local hash = 0
    for i = 1, #selfKey do
        hash = (hash * 131 + (string.byte(selfKey, i) or 0)) % 2147483647
    end
    local globalDelay = (hash / 2147483647) * 8
    if not IsInGroup() then return globalDelay end

    local rank, seen = 0, { [selfKey] = true }
    local prefix = IsInRaid() and "raid" or "party"
    local count = IsInRaid() and (GetNumGroupMembers() or 0) or 4
    for i = 1, count do
        local unit = prefix .. i
        if UnitExists(unit) and not UnitIsUnit(unit, "player") then
            local key = sortKey(Overlord:SafeGetUnitName(unit, true))
            if key ~= "" and not seen[key] then
                seen[key] = true
                if key < selfKey then rank = rank + 1 end
            end
        end
    end
    -- Deux millisecondes par rang departagent un improbable hash identique dans
    -- le meme roster sans transformer un raid de 40 en attente de 14 secondes.
    return globalDelay + math.min(rank, 39) * 0.002
end

function Overlord.Sync:ScheduleActivePeriodicCatchUp()
    if not Overlord.IsInitialized or not Overlord.InActiveFront
        or Overlord.InstanceSuspended then return false end
    -- (Just after the turn of the day the map is blank for everybody: the ticker asks again later.)
    if Overlord.IsDayTurnQuiet and Overlord:IsDayTurnQuiet() then return false end
    -- Entrée en front, ticker et nameplates peuvent demander la même vague pendant
    -- les quelques secondes de jitter. Garder un seul callback par client.
    if self._activePeriodicElectionPending then return false end
    local now = GetTime()
    local interval = tonumber(TUNING.PERIODIC_SYNC_INTERVAL) or 30
    local quietWindow = math.max(10, interval - 6)
    local lastSeen = tonumber(self._lastActivePeriodicSrAt) or 0
    if lastSeen > 0 and now - lastSeen < quietWindow then return false end

    self._activePeriodicElectionGeneration =
        (tonumber(self._activePeriodicElectionGeneration) or 0) + 1
    local generation = self._activePeriodicElectionGeneration
    local waveStartedAt = now
    local delay = self:GetActivePeriodicCatchUpElectionDelay()
    self._activePeriodicElectionPending = true
    C_Timer.After(delay, function()
        local sync = Overlord.Sync
        -- Les seules invalidations de generation sont Start/Stop ; elles effacent aussi
        -- pending avant que cet ancien callback puisse revenir.
        if not sync or generation ~= sync._activePeriodicElectionGeneration then return end
        sync._activePeriodicElectionPending = nil
        if not Overlord.IsInitialized or not Overlord.InActiveFront
            or Overlord.InstanceSuspended then return end
        -- Une SR partagee d'un rang precedent (ou d'un autre groupe du front) suffit.
        if (tonumber(sync._lastActivePeriodicSrAt) or 0) >= waveStartedAt then return end
        sync._lastActivePeriodicSrAt = GetTime()
        -- Une seule vague, toujours territoriale (jamais d'historique de classement ici).
        sync:SendSyncRequest({
        })
    end)
    return true
end

-- Sync periodique au canal (toutes les 30s) pour recuperer l'etat - cross-faction Alliance/Horde.
-- La SR/communaute est coalescee par les transports partages ; le snapshot ZA
-- conserve sa propre selection probabiliste existante.
local periodicSyncTicker = nil
function Overlord.Sync:StartPeriodicChannelSync()
    if periodicSyncTicker then periodicSyncTicker:Cancel() end
    self._activePeriodicElectionGeneration =
        (tonumber(self._activePeriodicElectionGeneration) or 0) + 1
    self._activePeriodicElectionPending = nil
    -- Les deux callbacks d'amorcage survivent a Cancel() du ticker. Une nouvelle
    -- entree en front doit invalider ceux de la visite precedente, meme si
    -- InActiveFront est deja redevenu true lorsqu'ils se reveillent.
    self._periodicChannelSyncGeneration = (self._periodicChannelSyncGeneration or 0) + 1
    local startupGeneration = self._periodicChannelSyncGeneration
    -- Premier SR BNet immediat a l'entree en front (le ticker attend 30s)
    -- Passe par le cooldown global pour eviter la rafale init (JoinChannel envoie aussi)
    local now = GetTime()
    do
        local bnetSRCooldown = self:IsLargeEvent() and BNET_SR_COOLDOWN_LARGE or BNET_SR_COOLDOWN
        -- (Not in the minute after a turn of the day: every player of the new front starts this
        -- at the same second, on a map still blank.)
        if now - lastBNetSRBroadcast >= bnetSRCooldown
            and not (Overlord.IsDayTurnQuiet and Overlord:IsDayTurnQuiet()) then
            lastBNetSRBroadcast = now
            self:SendToBNetFriends("SR", SRPayload("T"))
        end
    end
    -- Amorcer le cache local chez tous (validation entrante O(1)), mais n'envoyer la
    -- demande communautaire que depuis l'elu.
    C_Timer.After(10, function()
        if startupGeneration ~= self._periodicChannelSyncGeneration then return end
        if Overlord.IsInitialized and Overlord.InActiveFront
            and not Overlord.InstanceSuspended and Overlord.Sync then
            Overlord.Sync:ScheduleActivePeriodicCatchUp()
        end
    end)
    C_Timer.After(12 + math.random() * 6, function()
        if startupGeneration ~= self._periodicChannelSyncGeneration then return end
        if Overlord.IsInitialized and Overlord.InActiveFront
            and not Overlord.InstanceSuspended and Overlord.Sync
            and Overlord.Sync.ScheduleControlledZoneSnapshot then
            Overlord.Sync:ScheduleControlledZoneSnapshot("active_enter", {
                cooldown = 45,
                largeElectionPct = 18,
                smallElectionPct = 100,
                jitterMin = 1.0,
                jitterMax = 4.0,
            })
        end
    end)
    periodicSyncTicker = C_Timer.NewTicker(TUNING.PERIODIC_SYNC_INTERVAL, function()
        if not Overlord.IsInitialized or not Overlord.InActiveFront then return end
        self:ScheduleActivePeriodicCatchUp()
        if self.ScheduleControlledZoneSnapshot then
            self:ScheduleControlledZoneSnapshot("active_periodic")
        end
        -- Gros event : SR whisper borne (cooldown 90 s) pour LK/LC/GY complets.
        -- Le canal reste probabiliste/minimal pour proteger le throttle Blizzard.
        if self.RequestRaidLeaderboardCatchUp then
            self:RequestRaidLeaderboardCatchUp()
        end
        -- Purges amorties : aucune table sender complete dans le ticker.
        local now = GetTime()
        lastSRPerSender:Prune(now, 32)
    end)
end

function Overlord.Sync:StopPeriodicChannelSync()
    self._periodicChannelSyncGeneration = (self._periodicChannelSyncGeneration or 0) + 1
    self._activePeriodicElectionGeneration =
        (tonumber(self._activePeriodicElectionGeneration) or 0) + 1
    self._activePeriodicElectionPending = nil
    if periodicSyncTicker then
        periodicSyncTicker:Cancel()
        periodicSyncTicker = nil
    end
end

-- Sync passive (hors instance) : voir SyncAux.lua

-- Coupe toute l'activite sync (events + tickers) pour les instances
function Overlord.Sync:Suspend()
    self._instanceSuspendAt = GetTime()
    -- 2.5.4: our chat filters leave the game's chat handling for the whole instance (SyncAux
    -- RemoveChatFilters: a filter that reads nothing still taints the line being handled).
    if self.RemoveChatFilters then pcall(self.RemoveChatFilters, self) end
    if self.DropPagedServing then self:DropPagedServing() end
    syncFrame:UnregisterAllEvents()
    if self.OnNetworkSuspend then self:OnNetworkSuspend() end
    syncResponseGeneration = syncResponseGeneration + 1
    syncResponseInFlight = false
    priv.syncResponseDeadline = 0
    self:StopChannelRetryLoop()
    self:StopPeriodicChannelSync()
    self:StopPassiveSync()
    self:StopProximityRescan()
    wipe(priv.prereqGraceUntil)
end

-- Reinitialise le flag de victoire (appele depuis ResetAll pour la nouvelle campagne)
function Overlord.Sync:ResetVictoryFlag()
    wipe(priv.totalVictoryAnnounced)
    wipe(priv.totalVictoryDeliveredAt)
    -- Nouvelle campagne : la memoire de la garde des bascules ZA (trafic vu, demandes
    -- en attente, dernier ZA accepte) date de la semaine passee.
    wipe(priv.liveZoneSeenAt)
    wipe(priv.liveZoneOwner)
    priv.liveZoneLastAt = nil
    if priv.zaFlipClaims then wipe(priv.zaFlipClaims) end
    self._lastAcceptedZaPayload, self._lastAcceptedZaAt = nil, nil
end

function Overlord.Sync:ResetVictoryFlagForFront(frontId)
    if frontId then
        priv.totalVictoryAnnounced[frontId] = nil
        priv.totalVictoryDeliveredAt[frontId] = nil
    end
end

local function NewerPendingFirst(a, b) return a.epoch > b.epoch end

-- 2.0.2: a truce end is no longer announced. Every client that holds the victory ends
-- its truce by itself at the same second of the server clock (Zones:TryExpireFrontTruces)
-- and gives the conquest the same dates; a client that missed the victory reads both in
-- the next map it receives. The announcement (FR, with the front's map pages) and the
-- copy of it in every map answer were the first traffic of a busy bridge.

-- Rejoue les FR en attente de preuve (30 s ticker de treve, et apres un VB accepte).
-- Local uniquement : aucune emission, aucune reponse.
function Overlord.Sync:RetryPendingTruceReleases()
    local pendingByFront = priv.pendingTruceRelease
    if not pendingByFront or next(pendingByFront) == nil then return end
    local now = (Overlord.ServerNow and Overlord.ServerNow()) or time()
    local horizon = Overlord.Zones and Overlord.Zones.GetVictorySpacingSeconds
        and Overlord.Zones:GetVictorySpacingSeconds() or 21600
    local retries = {}
    for frontId, slots in pairs(pendingByFront) do
        local applied = OverlordDB and OverlordDB.frontTruceResetEpoch
            and tonumber(OverlordDB.frontTruceResetEpoch[frontId]) or 0
        local kept = {}
        for _, pending in ipairs(slots) do
            if applied < pending.epoch and now < pending.epoch + horizon then
                kept[#kept + 1] = pending
                retries[#retries + 1] = pending
            end
        end
        pendingByFront[frontId] = kept[1] and kept or nil
    end
    for _, pending in ipairs(retries) do
        self:OnReceiveFrontTruceEndReset(pending.payload, pending.sender, "RETRY")
    end
end

function Overlord.Sync:OnReceiveFrontTruceEndReset(payload, sender, sourceChannel)
    if not payload or payload == "" then return end
    local frontId, epochStr = strsplit(":", payload, 2)
    local resetEpoch = NormalizeRemoteTimestamp(epochStr)
    if not frontId or not resetEpoch or resetEpoch <= 0 then return end
    if not Overlord.Fronts or not Overlord.Fronts:GetFront(frontId) then return end
    if IsStaleCampaignTimestamp(resetEpoch) then return end
    -- 2.0.2: no truce from Zones.TRUCELESS_FROM on, hence no truce end to read (only a
    -- client left out of the map exchange still sends one).
    if Overlord.Zones and Overlord.Zones.IsTruceRetired and Overlord.Zones:IsTruceRetired(resetEpoch) then return end
    -- Deja applique (ou plus ancien) : rien a deriver, meme sous un flot de FR.
    local appliedEpoch = OverlordDB and OverlordDB.frontTruceResetEpoch
        and tonumber(OverlordDB.frontTruceResetEpoch[frontId]) or 0
    if appliedEpoch >= resetEpoch then return end
    local frNow = (Overlord.ServerNow and Overlord.ServerNow()) or time()
    local locallyDerivedReset = false
    local victory = OverlordDB and OverlordDB.frontVictories
        and OverlordDB.frontVictories[frontId]
    local victoryTs = victory and math.floor(tonumber(victory.timestamp) or 0) or 0
    local victoryFaction = victory and victory.faction
    local cooldown = Overlord.Zones and Overlord.Zones.GetVictoryCooldownSeconds
        and math.floor(tonumber(Overlord.Zones:GetVictoryCooldownSeconds()) or 0) or 0
    if victoryTs > 0 and victoryFaction and cooldown > 0
        and resetEpoch == victoryTs + cooldown and resetEpoch <= frNow + 5
        and Overlord.Zones and Overlord.Zones.LocalStateSupportsVictoryTruce
        and Overlord.Zones:LocalStateSupportsVictoryTruce(frontId, victoryFaction) then
        -- Ce FR est entierement derivable d'une victoire deja canonique locale :
        -- une voix suffit sans elargir ce qu'un sender peut inventer.
        locallyDerivedReset = true
    end
    if not locallyDerivedReset and cooldown > 0 and resetEpoch <= frNow + 5
        and Overlord.Zones and Overlord.Zones.LocalStateSupportsVictoryTruce then
        -- Un late joiner peut avoir recu la carte de victoire totale mais manque
        -- VT/VF. La carte elle-meme prouve alors le meme tombstone FR : toutes les
        -- zones sont au gagnant et sa capitale ennemie porte exactement l'horloge
        -- de victoire deduite. Cela evite qu'un unique client reset reste oppose a
        -- deux anciennes cartes sans accepter un FR arbitraire a une voix.
        local inferredVictoryTs = resetEpoch - cooldown
        if inferredVictoryTs > 0 and not IsStaleCampaignTimestamp(inferredVictoryTs) then
            for _, inferredFaction in ipairs({ "Alliance", "Horde" }) do
                if Overlord.Zones:LocalStateSupportsVictoryTruce(
                    frontId, inferredFaction) then
                    local capitalId = Overlord.Fronts:GetEnemyCapitalId(
                        inferredFaction, frontId)
                    local capital = capitalId
                        and select(1, Overlord.Fronts:GetZone(capitalId, frontId))
                    local capitalTs = math.floor(
                        tonumber(capital and capital.capturedTime) or 0)
                    -- Une capitale gardee (epoch + 1) ou une prise refusee par l'espacement
                    -- de 6 h n'est pas une victoire : sinon un FR invente a epoch + 900
                    -- ferait glisser la fenetre des 6 h sans fin.
                    if capitalTs > 0
                        and math.abs(capitalTs - inferredVictoryTs) <= 5
                        and not (Overlord.Zones.IsKeptCapitalStamp
                            and Overlord.Zones:IsKeptCapitalStamp(frontId, capital))
                        and (not Overlord.Zones.IsFrontVictoryAllowed
                            or select(1, Overlord.Zones:IsFrontVictoryAllowed(frontId, inferredVictoryTs))) then
                        locallyDerivedReset = true
                        break
                    end
                end
            end
        end
    end
    if not locallyDerivedReset and cooldown > 0 and resetEpoch <= frNow + 5
        and Overlord.Zones and Overlord.Zones.LocalStateShowsKeptConquest then
        -- Fin de treve deja recue par ZA avant ce FR (ou carte vue au login) : la capitale
        -- du perdant est restee au vainqueur, une seconde apres l'epoch. Une trace locale
        -- independante doit dater la meme victoire (victoire locale, purge login ou journal).
        local releasedVictoryTs = resetEpoch - cooldown
        local prunedTs = OverlordDB and OverlordDB.frontTruceResetEpoch
            and math.floor(tonumber(OverlordDB.frontTruceResetEpoch[frontId]) or 0) or 0
        local journalTs, journalFaction
        if Overlord.GetLatestDominationVictoryForFront then
            journalTs, journalFaction = Overlord:GetLatestDominationVictoryForFront(frontId)
        end
        journalTs = journalTs or 0
        -- Le vainqueur vient de la trace qui date cette victoire ; la carte seule tranche
        -- par la capitale gardee (sinon aucun vainqueur).
        local releasedWinner
        if releasedVictoryTs > 0 then
            if victoryTs > 0 and math.abs(victoryTs - releasedVictoryTs) <= 5 then
                releasedWinner = victoryFaction
            elseif journalTs > 0 and math.abs(journalTs - releasedVictoryTs) <= 5 then
                releasedWinner = journalFaction
                -- Un journal contredit par les zones conquises ne choisit pas la capitale.
                local mapWinner = Overlord.Zones.KeptConquestWinnerFromMap
                    and Overlord.Zones:KeptConquestWinnerFromMap(frontId, resetEpoch)
                if mapWinner and mapWinner ~= journalFaction then releasedWinner = nil end
            elseif prunedTs > 0 and math.abs(prunedTs - releasedVictoryTs) <= 5
                and Overlord.Zones.KeptConquestWinnerFromMap then
                releasedWinner = Overlord.Zones:KeptConquestWinnerFromMap(frontId, resetEpoch)
            end
        end
        if (releasedWinner == "Alliance" or releasedWinner == "Horde")
            and not IsStaleCampaignTimestamp(releasedVictoryTs)
            and Overlord.Zones:LocalStateShowsKeptConquest(frontId, releasedWinner, resetEpoch) then
            locallyDerivedReset = true
        end
    end
    -- FR clot une treve et re-horodate la carte : sans preuve locale derivable,
    -- on ignore le paquet et on attend ZA/TV. Accumuler des votes inutilises consommait CPU/memoire et
    -- donnait l'impression qu'un quorum pouvait rendre ce reset fiable.
    if not locallyDerivedReset then
        -- FR en attente de preuve : la preuve (journal VB, carte) arrive souvent juste
        -- apres dans la meme reponse SR. Rejoue localement, jamais rediffuse, oublie
        -- apres 6 h (l'espacement des victoires). Une place par expediteur (son FR le plus
        -- recent) et quatre par front (les plus recents) : un expediteur qui invente des
        -- FR ne peut pas evincer seul le vrai. Une epoque datee dans le futur (horloge en
        -- avance ou FR forge, avant le plafond de NormalizeRemoteTimestamp) n'est jamais
        -- gardee.
        local rawEpoch = math.floor(tonumber(epochStr) or 0)
        if sourceChannel ~= "RETRY" and rawEpoch <= frNow + 5 then
            local slots = priv.pendingTruceRelease[frontId] or {}
            local senderKey = tostring(sender or ""):lower()
            local known, own = false, nil
            for i, pending in ipairs(slots) do
                if pending.epoch == resetEpoch then known = true end
                if pending.senderKey == senderKey then own = i end
            end
            if not known and not (own and slots[own].epoch > resetEpoch) then
                if own then table.remove(slots, own) end
                slots[#slots + 1] = { epoch = resetEpoch, payload = frontId .. ":" .. resetEpoch,
                    sender = sender, senderKey = senderKey }
                table.sort(slots, NewerPendingFirst)
                while #slots > 4 do table.remove(slots) end
                priv.pendingTruceRelease[frontId] = slots
            end
        end
        return
    end
    priv.pendingTruceRelease[frontId] = nil
    if Overlord.Zones and Overlord.Zones.ApplyFrontTruceEndReset then
        Overlord.Zones:ApplyFrontTruceEndReset(frontId, resetEpoch, true)
    end
end

-- Reset hebdomadaire : les FR en attente et entendus appartiennent a l'ancienne semaine.
function Overlord.Sync:ClearTruceReleaseState()
    priv.pendingTruceRelease = {}
end

-- Snapshot ZA compact (owners, tous les fronts) : canal + groupe, comme DM en sync passive.
function Overlord.Sync:BroadcastCompactZoneSnapshot(opts)
    if Overlord.InstanceSuspended or IsInInstance() then return end
    if Overlord.WaitingForSync then return end
    if Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending() then return end
    if Overlord.LocalFrontAwaitingNetworkSnapshot and Overlord:LocalFrontAwaitingNetworkSnapshot() then
        return
    end
    opts = opts or {}
    local sent = false
    local sendChannel = IsInGroup() or IsInRaid()
    local srZones = CollectSrResponseZones()
    local zaPages, zaPageCount = self:BuildZoneAllSnapshotPages(srZones, "G")
    for zaPageIndex = 1, zaPageCount do
        local data = zaPages[zaPageIndex]
        self:Send("ZA", data)
        if sendChannel then
            self:SendToChannel("ZA", data)
        end
        sent = true
    end
    if opts.relayPages and zaPageCount > 0 and self.BroadcastZoneSnapshotPages then
        self:BroadcastZoneSnapshotPages(zaPages)
    end
    return sent
end

-- Apres sortie d'instance : demander l'etat reseau et pousser le notre (pas de ZS a la suspension).
function Overlord.Sync:FlushStateAfterInstance()
    if Overlord.InstanceSuspended or IsInInstance() then return end
    -- A login inside an instance skipped the login stage: the ranking rounds never
    -- started this session. Start them once, exactly like a normal login (idempotent;
    -- no traffic beyond that normal login round).
    if not self._historyCatchupWakeGeneration and not self._historyCatchupPending
        and not self._historyCatchupNotBeforeCampaignId and self.ScheduleLoginLeaderboardHistoryCatchUp then
        self:ScheduleLoginLeaderboardHistoryCatchUp()
    end
    -- Same login skip: the periodic map pull and the guild identity heartbeat were
    -- never armed this session (both idempotent).
    if self.SchedulePeriodicMapCatchup then self:SchedulePeriodicMapCatchup() end
    if self.StartGuildIdentityHeartbeat then self:StartGuildIdentityHeartbeat() end
    if Overlord.WaitingForSync then return end
    self:StartInstanceCaptureSyncBurst()
    local attempts = 0
    local function tryPushSnapshot()
        attempts = attempts + 1
        if Overlord.InstanceSuspended or not Overlord.Sync then return end
        if Overlord.WaitingForSync then return end
        -- Ne pas pousser ZA/DM tant que la gate OU le burst fiable sont actifs.
        -- Un ZA exact mais stale du groupe peut fermer la gate des le premier essai ;
        -- attendre quand meme les reponses communaute empeche de le republier.
        local burstPending = GetTime()
            < (tonumber(Overlord.Sync._instanceCaptureSyncBurstUntil) or 0)
        local gatePending = Overlord.IsCaptureSyncPending
            and Overlord:IsCaptureSyncPending()
        if burstPending or gatePending then
            if attempts < 12 then
                C_Timer.After(3, tryPushSnapshot)
            end
            return
        end
        if Overlord.Sync.ScheduleControlledZoneSnapshot then
            Overlord.Sync:ScheduleControlledZoneSnapshot("instance_exit", {
                cooldown = 30,
                largeElectionPct = 25,
                smallElectionPct = 100,
                jitterMin = 2.0,
                jitterMax = 8.0,
            })
        else
            Overlord.Sync:BroadcastCompactZoneSnapshot()
        end
    end
    C_Timer.After(2 + math.random() * 1.5, tryPushSnapshot)
end

-- Retablit la sync apres sortie d'instance
function Overlord.Sync:Resume()
    -- Grace RAID : si IsInRaid() reste vrai alors que la couche RAID n'est pas prête (instance -> monde),
    -- on utilise PARTY quelques secondes dans Send().
    self._instanceResumeTime = GetTime()
    -- 2.6.0: roster events were not heard in the instance; a group of the same size
    -- may hold other members now, so the 10 s roster cache is read again.
    cachedGroupStamp = -10
    syncFrame:RegisterEvent("CHAT_MSG_ADDON")
    syncFrame:RegisterEvent("BN_CHAT_MSG_ADDON")
    syncFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
    syncFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    pcall(syncFrame.RegisterEvent, syncFrame, "CHANNEL_PASSWORD_REQUEST")
    -- Voir Initialize() : jamais lus en instance, ni compares avant canaccessvalue.
    pcall(syncFrame.RegisterEvent, syncFrame, "CHAT_MSG_CHANNEL_NOTICE")
    pcall(syncFrame.RegisterEvent, syncFrame, "CHAT_MSG_CHANNEL_NOTICE_USER")
    -- 2.5.4: the chat filters taken out on the way in (Suspend) come back.
    if self.InstallWhisperOfflineChatFilter then pcall(self.InstallWhisperOfflineChatFilter, self) end
    -- Leaving an instance is one of the three moments the channel is tried again.
    if self.OnNetworkResume then self:OnNetworkResume() end
    -- 2.2.2: the join backoff starts again (failures during loading screens are not the
    -- server's refusal, and leaving an instance always tried at once).
    self._joinChainFailures, self._joinRetryAt = nil, nil
    priv.channelClosed = nil
    self:JoinChannel()
    self:StartChannelRetryLoop()
    self:StartProximitySync()
    self:StartPassiveSync()
    self:ResumePendingKillBroadcast()
    -- An own total whose channel slot fell inside the instance: once, after the channel
    -- is back (the replayed K above may already have armed a newer one).
    if self._channelKillPending then self:ArmChannelKillFlush(10) end
    -- Back from an instance: Battle.net friends stopped hearing us there (the relay
    -- is off) and drop us as a bridge after 5 min. One presence beat soon after the
    -- return lets both sides find each other again without waiting for the 120 s beat.
    if Overlord.Relay and Overlord.Relay.ScheduleReturnPresence then
        Overlord.Relay:ScheduleReturnPresence()
    end
    -- Ranking badge: kills seen by others during a long instance were missed; the
    -- header shows the ranking as still syncing until the next full round.
    if self._instanceSuspendAt and GetTime() - self._instanceSuspendAt > 180 then
        self._ladderTrustFloor = (GetServerTime and GetServerTime()) or 0
    end
    self._instanceSuspendAt = nil
end

-- Mines (MS/MN), whispers communaute, appel de faction (FC), sync passive : voir SyncAux.lua
-- Domination hebdo (DM) : voir SyncDomination.lua
-- Sites OP/OC : SyncOutpost.lua ; validation des emetteurs : SyncStrategicSites.lua

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["Sync.lua"] = function() return { TUNING = TUNING, PREFIX = PREFIX, syncFrame = syncFrame, pendingSync = pendingSync, MAX_CLOCK_SKEW = MAX_CLOCK_SKEW, POST_VICTORY_SYNC_GUARD = POST_VICTORY_SYNC_GUARD, priv = priv, FUTURE_CLAMP_SKEW = FUTURE_CLAMP_SKEW, srEvidencePageNonce = srEvidencePageNonce, versionNotified = versionNotified, lastStaleObserverPoll = lastStaleObserverPoll, STALE_OBSERVER_POLL_INTERVAL = STALE_OBSERVER_POLL_INTERVAL, STALE_OBSERVER_POLL_INTERVAL_LARGE = STALE_OBSERVER_POLL_INTERVAL_LARGE, STALE_CAPITAL_OBSERVER_POLL_INTERVAL = STALE_CAPITAL_OBSERVER_POLL_INTERVAL, EK_DEDUP_WINDOW = EK_DEDUP_WINDOW, recentEKs = recentEKs, NEARBY_WINDOW = NEARBY_WINDOW, LARGE_EVENT_THRESHOLD = LARGE_EVENT_THRESHOLD, nearbyAddonTimestamps = nearbyAddonTimestamps, cachedIsLarge = cachedIsLarge, cachedIsLargeTime = cachedIsLargeTime, IS_LARGE_CACHE_TTL = IS_LARGE_CACHE_TTL, cachedPlayerFullName = cachedPlayerFullName, channelRetryTicker = channelRetryTicker, lastBNetSRBroadcast = lastBNetSRBroadcast, BNET_SR_COOLDOWN = BNET_SR_COOLDOWN, BNET_SR_COOLDOWN_LARGE = BNET_SR_COOLDOWN_LARGE, CONSULT_FRONT_SR_COOLDOWN = CONSULT_FRONT_SR_COOLDOWN, lastConsultFrontSR = lastConsultFrontSR, LK_UNSOLICITED_ALLOWANCE = LK_UNSOLICITED_ALLOWANCE, LK_UNSOLICITED_RATE = LK_UNSOLICITED_RATE, LK_ALLOWANCE_PERIOD = LK_ALLOWANCE_PERIOD, LK_SLACK_MAX = LK_SLACK_MAX, LK_SLACK_REFILL = LK_SLACK_REFILL, FIRST_CONTACT_BASE = FIRST_CONTACT_BASE, FIRST_CONTACT_RATE = FIRST_CONTACT_RATE, SUBJECT_STATE_MAX = SUBJECT_STATE_MAX, subjectTotals = subjectTotals, subjectTotalsEpoch = subjectTotalsEpoch, INFLATION_MARGIN = INFLATION_MARGIN, INFLATION_RATE = INFLATION_RATE, INFLATION_VICTIMS_MAX = INFLATION_VICTIMS_MAX, inflationVictims = inflationVictims, inflationVictimCount = inflationVictimCount, suspiciousSenders = suspiciousSenders, suspiciousSenderCount = suspiciousSenderCount, CAPTURE_FINAL_MIN_GAP = CAPTURE_FINAL_MIN_GAP, lastFinalByOrigin = lastFinalByOrigin, lastFinalByOriginCount = lastFinalByOriginCount, ZA_FLIP_LIVE_WINDOW = ZA_FLIP_LIVE_WINDOW } end
Overlord.MemoryParts["Sync.lua#2"] = function() return { ZA_FLIP_MAX_HOLD = ZA_FLIP_MAX_HOLD, ZA_FLIP_MAX = ZA_FLIP_MAX, ZA_FLIP_CLAIM_TTL = ZA_FLIP_CLAIM_TTL, localSenderMemo = localSenderMemo, localSenderMemoCount = localSenderMemoCount, localSenderMemoName = localSenderMemoName, resolvedBNetFactionByPlayer = resolvedBNetFactionByPlayer, BNET_MAX_FRIENDS = BNET_MAX_FRIENDS, BNET_DELAY_PER_FRIEND = BNET_DELAY_PER_FRIEND, WOW_CLIENT_PROGRAM = WOW_CLIENT_PROGRAM, cachedBNetFriendsList = cachedBNetFriendsList, cachedBNetFriendsAt = cachedBNetFriendsAt, BNET_FRIENDS_CACHE_TTL = BNET_FRIENDS_CACHE_TTL, lastObserverCaptureConfirmationAt = lastObserverCaptureConfirmationAt, lastSyncResponse = lastSyncResponse, syncResponseInFlight = syncResponseInFlight, syncResponseGeneration = syncResponseGeneration, CHANNEL_RESPONSE_COOLDOWN = CHANNEL_RESPONSE_COOLDOWN, lastSRPerSender = lastSRPerSender, SR_PER_SENDER_COOLDOWN = SR_PER_SENDER_COOLDOWN, lbRaceBeaconWireEpoch = lbRaceBeaconWireEpoch, cachedGroupNames = cachedGroupNames, cachedGroupGuilds = cachedGroupGuilds, cachedGroupUnits = cachedGroupUnits, cachedGroupStamp = cachedGroupStamp, killBroadcastPending = killBroadcastPending, killBroadcastData = killBroadcastData, lastBNetKillBroadcast = lastBNetKillBroadcast, TV_RETRY_DELAYS = TV_RETRY_DELAYS, lastBNetZSBroadcast = lastBNetZSBroadcast, proximityBurstCount = proximityBurstCount, proximityBurstTime = proximityBurstTime, PROXIMITY_COOLDOWN = PROXIMITY_COOLDOWN, PROXIMITY_MAX_PER_SECOND = PROXIMITY_MAX_PER_SECOND, lastProximitySR = lastProximitySR, lastLbClassRefreshFromNp = lastLbClassRefreshFromNp, proximityRescanTicker = proximityRescanTicker, periodicSyncTicker = periodicSyncTicker } end
