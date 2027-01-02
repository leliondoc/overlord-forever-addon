-- FrontActivity.lua : activite recente connue par front.
--
-- Le panneau ne cherche pas a reconstruire un nombre global de joueurs. Il conserve
-- le dernier evenement valide observe sur chaque front et le propage dans les reponses
-- SR via un payload compact FA. La taille des combats (kills sur 5 min) est partagee par
-- paliers (message FK, voir plus bas) pour que tous les joueurs voient le meme panneau.
-- Relais actif (1.7.0) : une ligne n'est allumee que par ces paliers partages et par les
-- captures lues sur la carte commune (GetRecentCaptureCount), jamais par un evenement
-- que ce client serait seul a avoir recu.
-- Les compteurs d'acteurs restent internes afin de ne pas casser l'annonce de faction
-- historique, mais ils ne pilotent plus le panneau.
--
-- Donnees :
--   OverlordDB.frontActivity[frontId] = epoch serveur de la derniere activite connue
--   OverlordDB.frontActivityActors[frontId][Nom-Royaume] = epoch serveur derniere action

Overlord = Overlord or {}
Overlord.FrontActivity = Overlord.FrontActivity or {}
local FA = Overlord.FrontActivity
local L = Overlord.L

local ACTIVITY_WINDOW = 300
local ACTIVITY_SCHEMA = 5
local ACTIVITY_ACTOR_MAX = 64
-- Aligne sur Sync.MAX_CLOCK_SKEW pour ne pas refuser un evenement deja accepte par le coeur.
local MAX_FUTURE_SKEW = 300
local MAX_SYNC_PAYLOAD_BYTES = 240
local MAX_SYNC_ENTRIES = 16
local SYNC_BROADCAST_RESPONSE_TTL = 8
-- Les SR directes peuvent rester jusqu'a 90 s dans la file anti-amplification distante.
local SYNC_TARGET_RESPONSE_TTL = 100
local ACTIVITY_WRITE_PURGE_INTERVAL = 30

local activityRevision = 0
local activityChangeListeners = {}
local zoneToFront = nil
local expectedAnySyncResponseUntil = 0
local expectedSyncSenders = {}
local expectedSenderNodes = {}
local expectedSenderHead, expectedSenderTail, expectedSenderCount = nil, nil, 0
local EXPECTED_SENDER_MAX = 64
local lastWritePurgeAtByFront = {}
-- Captures of the fronts the line has just left (KeepClosing). Memory only.
local closingTakes = {}
-- Kills par front sur la fenetre de 5 min, en tranches de 10 s (30 au plus par front).
-- Memoire seulement : alimente par les K deja recus et valides, aucun paquet en plus.
local KILL_SLOT_SEC = 10
local KILL_DELTA_MAX = 30
local killSlotsByFront = {}
-- Hors front : la carte de zone "#uiMapID" deja portee par le K. Nom localise en cache,
-- au plus WORLD_KEY_MAX zones suivies, et seulement les combats d'au moins 5 kills
-- (3 lignes au plus) dans le panneau.
local WORLD_KEY_MAX = 24
local WORLD_MIN_KILLS = 5
local WORLD_ROWS_MAX = 3
local killLastAtByKey = {}
local worldNameByKey = {}
local worldNameCount = 0
local worldKeyCount = 0
local preparedActivityRoot, preparedActorRoot = nil, nil
-- Paliers de combat annonces (FK), voir plus bas : zone -> { [palier] = expiration }.
local reportedByKey = {}
local reportedCount = 0
local reportRevision = 0
local ownSentByKey = {}
-- Budget glissant par cle (expediteur, passerelle) : `limit` annonces par fenetre,
-- `maxKeys` cles suivies, la plus ancienne cede sa place (jamais de refus en bloc).
local function NewLimiter(limit, window, maxKeys)
    local entries, count = {}, 0
    local limiter = {}
    function limiter.take(key, now)
        local entry = entries[key]
        if not entry or now - entry.since >= window or now < entry.since then
            if not entry then
                if count >= maxKeys then
                    local oldest, oldestSince
                    for name, e in pairs(entries) do
                        if now - e.since >= window then
                            entries[name] = nil
                            count = count - 1
                        elseif not oldestSince or e.since < oldestSince then
                            oldest, oldestSince = name, e.since
                        end
                    end
                    if count >= maxKeys and oldest then
                        entries[oldest] = nil
                        count = count - 1
                    end
                end
                count = count + 1
            end
            entry = { since = now, used = 0 }
            entries[key] = entry
        end
        if entry.used >= limit then return false end
        entry.used = entry.used + 1
        return true
    end
    function limiter.reset() wipe(entries); count = 0 end
    return limiter
end
-- A la reception : 20 annonces par expediteur et par minute (une reponse de synchro en
-- porte jusqu'a 10), 80 par passerelle (le
-- dernier saut authentifie : un faussaire qui change de nom passe par la meme).
local originLimiter = NewLimiter(20, 60, 256)
local gatewayLimiter = NewLimiter(80, 60, 256)

-- Horloge commune Blizzard : contrairement a l'heure systeme du PC, elle ne derive pas
-- entre deux joueurs. Le fallback ne sert que pendant une indisponibilite API improbable.
local function ActivityNow()
    local now = GetServerTime and tonumber(GetServerTime()) or nil
    if now and now > 0 and now ~= math.huge then return math.floor(now) end
    return time()
end

function FA:GetRevision()
    return activityRevision
end

-- Reset hebdomadaire : l'activite de la semaine passee disparait du dock tout de suite
-- (au lieu de vieillir 5 min). Appele par Overlord:ResetAll.
function FA:ResetForCampaign()
    if OverlordDB then
        OverlordDB.frontActivity, OverlordDB.frontActivityActors = {}, {}
    end
    wipe(killSlotsByFront)
    wipe(killLastAtByKey)
    wipe(closingTakes)
    self._relayPassed = nil
    if self.ResetFightAlerts then self:ResetFightAlerts() end
    worldKeyCount = 0
    wipe(reportedByKey)
    reportedCount = 0
    wipe(ownSentByKey)
    reportRevision = reportRevision + 1
    originLimiter.reset()
    gatewayLimiter.reset()
    preparedActivityRoot, preparedActorRoot = nil, nil
    wipe(lastWritePurgeAtByFront)
    activityRevision = activityRevision + 1
    for _, callback in pairs(activityChangeListeners) do
        pcall(callback, nil, activityRevision)
    end
end

local function PublishActivityChange(frontId)
    activityRevision = activityRevision + 1
    for _, callback in pairs(activityChangeListeners) do
        pcall(callback, frontId, activityRevision)
    end
end

-- Paliers de combat partages (relais en service) : le panneau ne montre alors que
-- l'etat partage, le meme chez tous (voir FK plus bas).
local function SharingActive()
    local net = Overlord.Relay
    return net ~= nil and net.Broadcast ~= nil and (not net.IsEnabled or net:IsEnabled())
end

local function IsKnownFrontId(frontId)
    return type(frontId) == "string" and frontId ~= ""
        and Overlord.Fronts and Overlord.Fronts.GetFront
        and Overlord.Fronts:GetFront(frontId) ~= nil
end

local function GetActivitySourceOrder()
    local order = {}
    local fronts = Overlord.Fronts
    for _, frontId in ipairs((fronts and fronts.Order) or {}) do
        order[#order + 1] = frontId
    end
    return order
end

local function EnsureZoneIndex()
    if zoneToFront then return zoneToFront end
    local fronts = Overlord.Fronts
    if not fronts or not fronts.Order then return nil end
    local index = {}
    for _, frontId in ipairs(fronts.Order) do
        local front = fronts:GetFront(frontId)
        for _, zone in ipairs((front and front.zones) or {}) do
            index[zone.id] = frontId
        end
    end
    zoneToFront = index
    return index
end

local function GetStores()
    if not OverlordDB then return nil, nil end
    if OverlordDB.frontActivitySchema ~= ACTIVITY_SCHEMA then
        -- Le timestamp agrege reste valable depuis le schema 3. Les acteurs ne
        -- servent qu'a un libelle borne (31+) : repartir a vide elimine en O(1)
        -- les anciens buckets non bornes sans perdre l'activite du front.
        local previous = type(OverlordDB.frontActivity) == "table"
            and OverlordDB.frontActivity or {}
        local bounded = {}
        for _, frontId in ipairs(GetActivitySourceOrder()) do
            if previous[frontId] ~= nil then bounded[frontId] = previous[frontId] end
        end
        OverlordDB.frontActivity = bounded
        OverlordDB.frontActivityActors = {}
        OverlordDB.frontActivitySchema = ACTIVITY_SCHEMA
    end
    if type(OverlordDB.frontActivity) ~= "table" then
        OverlordDB.frontActivity = {}
    end
    if type(OverlordDB.frontActivityActors) ~= "table" then
        OverlordDB.frontActivityActors = {}
    end
    if preparedActivityRoot ~= OverlordDB.frontActivity
        or preparedActorRoot ~= OverlordDB.frontActivityActors then
        -- Une SavedVariable au schema courant peut tout de meme avoir ete tronquee ou
        -- editee. Ne jamais laisser un getter/ticker decouvrir une racine de 10k lignes :
        -- seuls les fronts fixes sont copies et chaque bucket est inspecte au plus 65 fois.
        local previousActivity, previousActors =
            OverlordDB.frontActivity, OverlordDB.frontActivityActors
        local boundedActivity, boundedActors = {}, {}
        for _, frontId in ipairs(GetActivitySourceOrder()) do
            if previousActivity[frontId] ~= nil then
                boundedActivity[frontId] = previousActivity[frontId]
            end
            local bucket = previousActors[frontId]
            if type(bucket) == "table" then
                local count = 0
                for _ in pairs(bucket) do
                    count = count + 1
                    if count > ACTIVITY_ACTOR_MAX then break end
                end
                if count <= ACTIVITY_ACTOR_MAX then boundedActors[frontId] = bucket end
            end
        end
        OverlordDB.frontActivity = boundedActivity
        OverlordDB.frontActivityActors = boundedActors
        preparedActivityRoot, preparedActorRoot = boundedActivity, boundedActors
    end
    return OverlordDB.frontActivity, OverlordDB.frontActivityActors
end

local function NormalizeTimestamp(ts, now)
    now = now or ActivityNow()
    if ts == nil then
        ts = now
    else
        ts = tonumber(ts)
        if not ts then return nil end
    end
    if ts ~= ts or ts == math.huge or ts == -math.huge then return nil end
    ts = math.floor(ts)
    if ts <= 0 or ts > now + MAX_FUTURE_SKEW then return nil end
    if ts > now then ts = now end
    if (now - ts) > ACTIVITY_WINDOW then return nil end
    return ts
end

local function NormalizeActorKey(playerName)
    if type(playerName) ~= "string" or playerName == "" then return nil end
    local sync = Overlord.Sync
    if sync and sync.NormalizeContributorFullName then
        playerName = sync:NormalizeContributorFullName(playerName) or playerName
    end
    playerName = playerName:match("^%s*(.-)%s*$") or ""
    if playerName == "" then return nil end
    if sync and sync.IsValidPlayerName and not sync:IsValidPlayerName(playerName) then
        return nil
    end
    return playerName:lower()
end

local function NormalizeSenderKey(sender)
    if type(sender) ~= "string" or sender == "" then return nil end
    if sender:match("^BNet%-%d+$") then return sender:lower() end
    local sync = Overlord.Sync
    if sync and sync.GetCaptureContributorDedupKey then
        local key = sync:GetCaptureContributorDedupKey(sender)
        if key and key ~= "" then return key:lower() end
    end
    return sender:lower()
end

local function IsRecognizedActivitySender(sender)
    if type(sender) ~= "string" or sender == "" then return false end
    -- Un identifiant BNet vient necessairement d'un compte ami dans la region courante.
    if sender:match("^BNet%-%d+$") then return true end
    local sync = Overlord.Sync
    if not sync then return false end
    if sync.SenderIsInOurGroup and sync:SenderIsInOurGroup(sender) then return true end
    -- Reutilise le cache de roster communaute deja durci pour GK/GC. Cela exclut un
    -- inconnu du canal royaume qui tenterait d'injecter directement un FA agrege.
    if sync.IsKnownRelayPeer and sync:IsKnownRelayPeer(sender) then
        return true
    end
    return false
end

local function RemoveExpectedSender(senderKey)
    local node = expectedSenderNodes[senderKey]
    if not node then return end
    if node.previous then node.previous.next = node.next else expectedSenderHead = node.next end
    if node.next then node.next.previous = node.previous else expectedSenderTail = node.previous end
    expectedSenderNodes[senderKey], expectedSyncSenders[senderKey] = nil, nil
    expectedSenderCount = math.max(0, expectedSenderCount - 1)
end

local function PurgeExpectedSyncSenders(now, maxRows)
    local visited = 0
    while expectedSenderHead and expectedSenderHead.expiresAt < now
        and visited < (maxRows or 8) do
        local key = expectedSenderHead.key
        RemoveExpectedSender(key)
        visited = visited + 1
    end
end

local function ExpectSyncResponse(target, bnetTarget)
    local expiresAt = GetTime()
        + (target ~= nil and SYNC_TARGET_RESPONSE_TTL or SYNC_BROADCAST_RESPONSE_TTL)
    if target ~= nil then
        local senderKey = bnetTarget and ("bnet-" .. tostring(target))
            or NormalizeSenderKey(target)
        if senderKey then
            local node = expectedSenderNodes[senderKey]
            if node then
                node.expiresAt = math.max(node.expiresAt, expiresAt)
                expectedSyncSenders[senderKey] = node.expiresAt
                if node ~= expectedSenderTail then
                    if node.previous then node.previous.next = node.next
                    else expectedSenderHead = node.next end
                    if node.next then node.next.previous = node.previous end
                    node.previous, node.next = expectedSenderTail, nil
                    if expectedSenderTail then expectedSenderTail.next = node end
                    expectedSenderTail = node
                end
            else
                PurgeExpectedSyncSenders(GetTime(), 8)
                if expectedSenderCount < EXPECTED_SENDER_MAX then
                    node = { key = senderKey, expiresAt = expiresAt, previous = expectedSenderTail }
                    if expectedSenderTail then expectedSenderTail.next = node else expectedSenderHead = node end
                    expectedSenderTail = node
                    expectedSenderNodes[senderKey] = node
                    expectedSyncSenders[senderKey] = expiresAt
                    expectedSenderCount = expectedSenderCount + 1
                end
            end
        end
    else
        expectedAnySyncResponseUntil = math.max(expectedAnySyncResponseUntil, expiresAt)
    end
    PurgeExpectedSyncSenders(GetTime(), 8)
end

local function IsExpectedSyncResponse(sender, sourceChannel)
    if sourceChannel ~= "CHANNEL" and sourceChannel ~= "PARTY"
        and sourceChannel ~= "RAID" and sourceChannel ~= "WHISPER"
        and sourceChannel ~= "BNET" then
        return false
    end
    local now = GetTime()
    if expectedAnySyncResponseUntil >= now then return true end
    local senderKey = NormalizeSenderKey(sender)
    local expiresAt = senderKey and expectedSyncSenders[senderKey]
    if expiresAt and expiresAt >= now then return true end
    if expiresAt then RemoveExpectedSender(senderKey) end
    return false
end

local function IsTrustedAggregateSender(sender, sourceChannel)
    return IsRecognizedActivitySender(sender)
        or IsExpectedSyncResponse(sender, sourceChannel)
end

function FA:IsTrustedEventSender(sender)
    return IsRecognizedActivitySender(sender)
end

local function PurgeFront(frontId, activity, actors, now)
    local changed = false
    local lastTs = tonumber(activity[frontId])
    local normalizedLastTs = lastTs and NormalizeTimestamp(lastTs, now) or nil
    if not normalizedLastTs then
        if activity[frontId] ~= nil then
            activity[frontId] = nil
            changed = true
        end
    elseif normalizedLastTs ~= lastTs then
        activity[frontId] = normalizedLastTs
        changed = true
    end

    local bucket = actors[frontId]
    if type(bucket) ~= "table" then
        if bucket ~= nil then
            actors[frontId] = nil
            changed = true
        end
        return changed
    end
    for name, ts in pairs(bucket) do
        ts = tonumber(ts)
        local normalizedTs = ts and NormalizeTimestamp(ts, now) or nil
        if not normalizedTs then
            bucket[name] = nil
            changed = true
        elseif normalizedTs ~= ts then
            bucket[name] = normalizedTs
            changed = true
        end
    end
    if not next(bucket) then
        actors[frontId] = nil
        changed = true
    end
    return changed
end

local function PurgeAll(activity, actors, now)
    local seen = {}
    for frontId in pairs(activity) do seen[frontId] = true end
    for frontId in pairs(actors) do seen[frontId] = true end
    local changed = false
    for frontId in pairs(seen) do
        if not IsKnownFrontId(frontId) then
            activity[frontId] = nil
            actors[frontId] = nil
            changed = true
        elseif PurgeFront(frontId, activity, actors, now) then
            changed = true
        end
    end
    if changed then PublishActivityChange(nil) end
end

function FA:GetFrontIdFromZoneRef(zoneRef)
    if type(zoneRef) ~= "string" or zoneRef == "" then return nil end
    if zoneRef:sub(1, 1) == "@" then
        local frontId = zoneRef:sub(2)
        return IsKnownFrontId(frontId) and frontId or nil
    end
    local index = EnsureZoneIndex()
    return index and index[zoneRef] or nil
end

function FA:GetLocalFrontId(zoneRef)
    local frontId = self:GetFrontIdFromZoneRef(zoneRef)
    if frontId then return frontId end
    if (zoneRef == nil or zoneRef == "") and Overlord.InActiveFront
        and Overlord.Fronts and IsKnownFrontId(Overlord.Fronts.activeFrontId) then
        return Overlord.Fronts.activeFrontId
    end
    return nil
end

-- Enregistre une activite deja validee. playerName est optionnel : FA/ZA transportent
-- un timestamp fiable sans necessairement connaitre l'acteur d'origine.
function FA:Record(frontId, playerName, ts, actorOnly)
    if not IsKnownFrontId(frontId) then return false end
    local activity, actors = GetStores()
    if not activity then return false end
    local now = ActivityNow()
    ts = NormalizeTimestamp(ts, now)
    if not ts then return false end

    local changed = false
    local lastPurgeAt = tonumber(lastWritePurgeAtByFront[frontId]) or 0
    if now - lastPurgeAt >= ACTIVITY_WRITE_PURGE_INTERVAL then
        lastWritePurgeAtByFront[frontId] = now
        if PurgeFront(frontId, activity, actors, now) then
            changed = true
        end
    end
    local previous = tonumber(activity[frontId]) or 0
    if not actorOnly and ts > previous then
        activity[frontId] = ts
        changed = true
    end

    local actorKey = NormalizeActorKey(playerName)
    if actorKey then
        local bucket = actors[frontId]
        if type(bucket) ~= "table" then
            bucket = {}
            actors[frontId] = bucket
        end
        local actorPrevious = tonumber(bucket[actorKey]) or 0
        if actorPrevious <= 0 then
            local actorCount = 0
            for _ in pairs(bucket) do
                actorCount = actorCount + 1
                if actorCount >= ACTIVITY_ACTOR_MAX then break end
            end
            -- Le panneau n'observe jamais au-dela du bucket "31+". Refuser un
            -- 65e nom garde purge/UI strictement bornes sous une rafale reseau.
            if actorCount >= ACTIVITY_ACTOR_MAX then actorKey = nil end
        end
        if not actorKey then
            if changed then PublishActivityChange(frontId) end
            return changed
        end
        if ts > actorPrevious then
            bucket[actorKey] = ts
            changed = true
        end
    end

    if changed then PublishActivityChange(frontId) end
    return changed
end

function FA:RecordByZoneRef(zoneRef, playerName, ts)
    local frontId = self:GetFrontIdFromZoneRef(zoneRef)
    if not frontId then return false end
    return self:Record(frontId, playerName, ts)
end

function FA:RecordLocalByZoneRef(zoneRef, playerName, ts)
    local frontId = self:GetLocalFrontId(zoneRef)
    if not frontId then return false end
    return self:Record(frontId, playerName, ts)
end

-- Preuve de combat entendue seulement par ce client (K recu, notre kill, avis de mort) :
-- quand les paliers sont partages (relais actif), elle ne date plus la ligne du
-- panneau. L'activite des combats arrive alors par les paliers FK, les memes chez tous.
function FA:RecordKillActivity(zoneRef, playerName, ts, isLocal)
    local frontId
    if isLocal then frontId = self:GetLocalFrontId(zoneRef) else frontId = self:GetFrontIdFromZoneRef(zoneRef) end
    if not frontId then return false end
    return self:Record(frontId, playerName, ts, SharingActive())
end

-- Taille du combat : nouveaux kills deja comptes par l'alerte de guilde (delta de
-- totaux K successifs d'un meme joueur, une copie en double ne compte pas).
-- "#uiMapID" : le front de cette carte s'il y en a un, sinon la zone du monde (une
-- vraie carte de zone seulement : un identifiant invente ou une instance est ignore).
local function ResolveWorldKillKey(zoneRef)
    local mapID = type(zoneRef) == "string" and tonumber(zoneRef:match("^#(%d+)$"))
    if not mapID or mapID <= 0 then return nil end
    local key = "#" .. mapID
    local cached = worldNameByKey[key]
    if cached == false then return nil end
    -- Carte encore illisible (donnees pas chargees au login) : nouvel essai apres 60 s.
    if type(cached) == "number" then
        if GetTime() < cached then return nil end
        cached = nil
    end
    if cached == nil then
        local ok, info = false, nil
        if C_Map and C_Map.GetMapInfo then ok, info = pcall(C_Map.GetMapInfo, mapID) end
        local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
        cached = ok and type(info) == "table" and info.mapType == zoneType
            and type(info.name) == "string" and info.name ~= "" and info.name or false
        if cached == false and not (ok and type(info) == "table") then cached = GetTime() + 60 end
        -- Des identifiants inventes ne font jamais grossir le cache au-dela de 256.
        -- Les noms des zones suivies sont gardes (leur ligne ne disparait pas).
        if worldNameCount >= 256 then
            local kept = {}
            for tracked in pairs(killLastAtByKey) do kept[tracked] = worldNameByKey[tracked] end
            -- Zones dont un palier partage est affiche : leur nom reste aussi.
            for tracked in pairs(reportedByKey) do
                if kept[tracked] == nil then kept[tracked] = worldNameByKey[tracked] end
            end
            wipe(worldNameByKey)
            worldNameCount = 0
            for tracked, name in pairs(kept) do
                worldNameByKey[tracked] = name
                worldNameCount = worldNameCount + 1
            end
        end
        worldNameByKey[key] = cached
        worldNameCount = worldNameCount + 1
        if type(cached) ~= "string" then return nil end
    end
    -- Une carte de zone d'un front compte pour ce front.
    local fronts = Overlord.Fronts
    local front = fronts and fronts.ResolveFrontByOverlayMapID and fronts:ResolveFrontByOverlayMapID(mapID)
    if front and IsKnownFrontId(front.id) then return front.id end
    return key
end

-- Zones inactives retirees ; liste pleine : la zone la plus ancienne cede sa place, pour
-- qu'un nouveau combat ne soit jamais refuse.
local function PurgeIdleWorldKeys(now)
    local oldestKey, oldestAt
    for key in pairs(killLastAtByKey) do
        local lastAt = killLastAtByKey[key]
        if now - lastAt > ACTIVITY_WINDOW then
            killLastAtByKey[key], killSlotsByFront[key] = nil, nil
            worldKeyCount = math.max(0, worldKeyCount - 1)
        elseif not oldestAt or lastAt < oldestAt then
            oldestKey, oldestAt = key, lastAt
        end
    end
    if worldKeyCount >= WORLD_KEY_MAX and oldestKey then
        killLastAtByKey[oldestKey], killSlotsByFront[oldestKey] = nil, nil
        worldKeyCount = worldKeyCount - 1
    end
end

-- Zone hors front suivie (kills locaux ou palier recu) ; liste pleine : la plus
-- ancienne cede sa place.
local function TrackWorldKey(key, at, now)
    if not killLastAtByKey[key] then
        if worldKeyCount >= WORLD_KEY_MAX then PurgeIdleWorldKeys(now) end
        if worldKeyCount >= WORLD_KEY_MAX then return false end
        worldKeyCount = worldKeyCount + 1
    end
    killLastAtByKey[key] = math.max(killLastAtByKey[key] or 0, at)
    return true
end

local MaybeScheduleReport

function FA:RecordKills(zoneRef, kills)
    if Overlord.InstanceSuspended then return false end
    kills = tonumber(kills)
    if not kills or kills <= 0 or kills ~= kills then return false end
    local frontId = self:GetFrontIdFromZoneRef(zoneRef)
    local now = ActivityNow()
    if not frontId then
        frontId = ResolveWorldKillKey(zoneRef)
        if not frontId then return false end
        if frontId:sub(1, 1) == "#" then
            if not TrackWorldKey(frontId, now, now) then return false end
        else
            -- Carte d'un front annoncee en "#uiMapID" : le front devient actif aussi
            -- (sauf quand les paliers sont partages : c'est alors le palier qui le date).
            self:Record(frontId, nil, now, SharingActive())
        end
    end
    local slot = math.floor(now / KILL_SLOT_SEC)
    local slots = killSlotsByFront[frontId]
    if not slots then
        slots = {}
        killSlotsByFront[frontId] = slots
    end
    local oldest = slot - math.floor(ACTIVITY_WINDOW / KILL_SLOT_SEC)
    for key in pairs(slots) do
        if key <= oldest or key > slot then slots[key] = nil end
    end
    slots[slot] = (slots[slot] or 0) + math.min(KILL_DELTA_MAX, math.floor(kills))
    MaybeScheduleReport(frontId, now)
    return true
end

function FA:GetKillCount(frontId, now)
    local slots = killSlotsByFront[frontId]
    if not slots then return 0 end
    now = now or ActivityNow()
    local slot = math.floor(now / KILL_SLOT_SEC)
    local oldest = slot - math.floor(ACTIVITY_WINDOW / KILL_SLOT_SEC)
    local total = 0
    for key, count in pairs(slots) do
        if key <= oldest or key > slot then slots[key] = nil else total = total + count end
    end
    if not next(slots) then killSlotsByFront[frontId] = nil end
    return total
end

-- Taille des combats partagee. Chaque client compte les K qu'il recoit, et un K n'est
-- jamais relaye : deux joueurs voyaient donc des chiffres differents. Quand le compte
-- local d'une zone franchit un palier (1 = front actif, puis 5+, 10+, 20+...), le client
-- l'annonce (FK) ; chacun affiche le plus haut palier encore frais, le sien ou un recu.
-- Tous convergent sur le meme chiffre : celui du joueur le mieux informe.
-- Cout : une annonce par palier franchi, puis un rappel toutes les ~3,5 min tant que le
-- combat dure (un palier recu au moins egal et encore valable plus de 90 s couvre le
-- notre). Tous ceux qui entendent les memes K franchissent le palier ensemble : seule
-- une petite part (environ 4 / voisins directs) annonce dans les 1-6 s, les autres
-- attendent 10-18 s puis 25-40 s et renoncent des qu'un palier couvrant a circule.
-- Le relais coupe toujours les copies identiques (meme palier, meme tranche de 30 s),
-- un client ne renvoie jamais son propre palier avant l'heure du rappel, et une
-- annonce recue ne declenche jamais d'envoi.
-- FK : 1:<front|#uiMapID>:<palier>:<tranche de 30 s du serveur>
-- 2.0.4: 750+, 1000+, 1500+ and 2000+ above 500+ (very large fights told apart).
local FIGHT_BRACKETS = { 2000, 1500, 1000, 750, 500, 300, 200, 150, 100, 75, 50, 40, 30, 20, 10, 5 }
local REPORT_BRACKET_OK = { [1] = true }
for _, floor in ipairs(FIGHT_BRACKETS) do REPORT_BRACKET_OK[floor] = true end
local REPORT_SLOT_SEC = 30
local REPORT_CROWD_FLOOR = 12
local REPORT_REFRESH_MARGIN = 90
local REPORT_MAX_KEYS = 32
local REPORT_MAX_PAYLOAD = 48
local pendingReport = {}
local retryByKey = {}
-- 2.2.2: every accepted send has its own 8 s check, apart from the 21 s retries (a shared flag
-- skipped the check of a newer bracket of the same fight, or the retry of a refused one); a
-- check whose send was replaced by a newer one does nothing.
-- 2.2.2: late refusals tried again twice at most per fight and bracket (the payload changes each slot).
local lateRetries = { n = 0 }

local function IsWorldKey(key)
    return type(key) == "string" and key:sub(1, 1) == "#"
end

-- Palier annonce pour un compte local : hors front, seuls les combats listes (5+).
local function ReportBracket(key, kills)
    kills = tonumber(kills) or 0
    for _, floor in ipairs(FIGHT_BRACKETS) do
        if kills >= floor then return floor end
    end
    if kills >= 1 and not IsWorldKey(key) then return 1 end
    return 0
end

-- Par zone, l'expiration de chaque palier annonce : le plus haut encore frais
-- s'affiche, et un rappel a un palier plus bas (le combat faiblit) couvre ce palier.
local function FreshBrackets(key, now)
    local entries = reportedByKey[key]
    if not entries then return nil end
    local any = false
    for bracket, expiresAt in pairs(entries) do
        if expiresAt <= now then entries[bracket] = nil else any = true end
    end
    if not any then
        reportedByKey[key] = nil
        reportedCount = math.max(0, reportedCount - 1)
        return nil
    end
    return entries
end

local function TopBracket(key, now)
    local entries = FreshBrackets(key, now)
    local top = 0
    if entries then
        for bracket in pairs(entries) do
            if bracket > top then top = bracket end
        end
    end
    return top
end

-- tell (2.5.0): this bracket may be told to the players we feed our ranking to (FeedMayTell).
local function StoreReport(key, bracket, expiresAt, now, tell)
    local entries = FreshBrackets(key, now)
    if not entries then
        if reportedCount >= REPORT_MAX_KEYS then
            for tracked in pairs(reportedByKey) do FreshBrackets(tracked, now) end
        end
        if reportedCount >= REPORT_MAX_KEYS then
            -- Table pleine : la zone dont les paliers expirent le plus tot cede sa place.
            local victim, victimAt
            for tracked, list in pairs(reportedByKey) do
                local latest = 0
                for _, expiresAt in pairs(list) do
                    if expiresAt > latest then latest = expiresAt end
                end
                if not victimAt or latest < victimAt then victim, victimAt = tracked, latest end
            end
            if victim then
                reportedByKey[victim] = nil
                reportedCount = reportedCount - 1
            end
        end
        entries = {}
        reportedByKey[key] = entries
        reportedCount = reportedCount + 1
    end
    if (entries[bracket] or 0) >= expiresAt then return false end
    entries[bracket] = expiresAt
    reportRevision = reportRevision + 1
    -- 2.5.0: a new bracket is also told to the players we feed our ranking to, in the feed's own
    -- messages (SyncLeaderboardPages, feed.noteBracket): whoever missed it on the whisper chain
    -- has it from each of the peers that feed it.
    local sync = Overlord.Sync
    local feed = sync and sync._leaderboardFeed
    if tell and feed and feed.noteBracket then pcall(feed.noteBracket) end
    -- 2.5.0: a big battle is also said in the chat (MaybeAnnounceFight, further down).
    -- (LayerGate: from fewer kills on, the allies there make themselves known.)
    local gate = Overlord.LayerGate
    if gate and bracket >= gate.FIGHT_MIN then pcall(gate.NoteFight, gate, key) end
    if bracket >= (FA.FIGHT_ALERT_MIN or 100) and FA.MaybeAnnounceFight then
        pcall(FA.MaybeAnnounceFight, FA, key, bracket, now)
    end
    return true
end

-- Couvert : un palier au moins egal reste valable plus de 90 s.
local function ReportCovers(key, bracket, now)
    local own = ownSentByKey[key]
    if own and own.expiresAt <= now then
        ownSentByKey[key] = nil
        own = nil
    end
    if own and own.bracket >= bracket and own.expiresAt - now > REPORT_REFRESH_MARGIN then
        return true
    end
    local entries = FreshBrackets(key, now)
    if not entries then return false end
    for reported, expiresAt in pairs(entries) do
        if reported >= bracket and expiresAt - now > REPORT_REFRESH_MARGIN then return true end
    end
    return false
end

-- 2.5.2: how late the brackets of others reach us. A bracket says its 30 s slot: its age on
-- arrival is the wait before it was sent (15 s on average within the slot) plus the relay's
-- delay. The median of the last REPORT_LAG_SAMPLES arrivals of the last ACTIVITY_WINDOW, at most
-- REPORT_LAG_MAX. On a full server with several big battles the relay took 30 s and more: the
-- later waves no longer heard the first ones in time and nearly every client announced, which
-- slowed the relay further (bench: 60 fed clients, six battles, 164 announcements in 10 min
-- with 3 s of delay, 1094 with 30 s). The waves now wait that much more.
-- Only a bracket taken here as news and come live counts: stored (not a copy already known, not
-- one refused by the budgets, not one of an unknown front or map), not handed on by the ranking
-- feed or a catch-up (old by design), and not older than REPORT_LAG_FRESH (old samples, a
-- catch-up's or a forger's, would stretch our waves for as long as they stay in the window).
local REPORT_LAG_SAMPLES, REPORT_LAG_MAX, REPORT_LAG_FRESH = 16, 45, 90
local lagValue, lagAt, lagNext = {}, {}, 1
local function NoteBracketLag(at, now)
    local age = now - at
    if age > REPORT_LAG_FRESH then return end
    lagValue[lagNext] = math.max(0, age - REPORT_SLOT_SEC / 2)
    lagAt[lagNext] = now
    lagNext = lagNext % REPORT_LAG_SAMPLES + 1
end
-- (The median, not the mean: a few odd samples, a forger's for instance, move it nowhere; it takes
-- half of them. Sorted in a table kept for it, a report at most.)
local lagSorted = {}
local function BracketLag(now)
    local count = 0
    for i = 1, REPORT_LAG_SAMPLES do
        local at = lagAt[i]
        if at and now - at <= ACTIVITY_WINDOW then
            count = count + 1
            lagSorted[count] = lagValue[i]
        end
    end
    for i = count + 1, REPORT_LAG_SAMPLES do lagSorted[i] = nil end
    if count == 0 then return 0 end
    table.sort(lagSorted)
    return math.min(REPORT_LAG_MAX, lagSorted[math.floor((count + 1) / 2)])
end

-- Vague d'annonce : environ 4 clients sur l'ensemble des voisins directs annoncent
-- tout de suite, une part 8 fois plus grande ensuite, les autres en dernier.
local function ReportDelay(retry)
    local crowd = 1
    local net = Overlord.Relay
    if net and net.CountDirectPeers then
        local ok, count = pcall(net.CountDirectPeers, net)
        if ok and tonumber(count) then crowd = tonumber(count) + 1 end
    elseif net and net.GetDirectPeers then
        local ok, peers = pcall(net.GetDirectPeers, net)
        if ok and type(peers) == "table" then crowd = #peers + 1 end
    end
    -- Plancher : sans maillage dense (peu de voisins directs), beaucoup de clients
    -- franchissent quand meme le palier ensemble ; mieux vaut converger un peu plus tard.
    local floor = 100
    -- 2.5.0: without the channel a kill is only heard by its author's guild (the guild lane), its
    -- group and a few contacts, so a bracket is crossed by them alone: with the channel's floor
    -- nearly every bracket waited for the last wave (measured on 36 whole clients: a fight first
    -- shown 30 s after its first kills, 16 s when the channel carried). The crowd is then those
    -- who hear the kills we hear.
    local dir = Overlord.ChannelDirectory
    if dir and dir.IsActive and dir:IsActive() then
        local lane, mates = Overlord.GuildLane, 0
        if lane and lane.IsActive and lane.PeerCount then
            local ok, count = pcall(function() return lane:IsActive() and lane:PeerCount() or 0 end)
            if ok and tonumber(count) then mates = tonumber(count) end
        end
        local group = GetNumGroupMembers and tonumber(GetNumGroupMembers()) or 0
        -- (A floor of REPORT_CROWD_FLOOR: players that are neither guild mates nor grouped still
        -- hear some of the same kills, a kill total goes to a few contacts of its author; a brawl
        -- of forty strangers must not announce all at once. Alone, one time in three within
        -- 6 s, else within 18 s.)
        crowd, floor = 1 + mates + group, REPORT_CROWD_FLOOR
        -- 2.5.0: fed by the ranking feed, a client counts the kills of everybody (their zone
        -- travels with the rows): all the fed clients cross a bracket together, as when the
        -- channel carried every total. The channel's floor again.
        local sync = Overlord.Sync
        if sync and sync.LadderFeedSources then
            local ok, sources = pcall(sync.LadderFeedSources, sync)
            if ok and (tonumber(sources) or 0) > 0 then floor = 100 end
        end
    end
    local early = math.min(1, 4 / math.max(crowd, floor))
    local roll = math.random()
    if roll < early then return 1 + math.random() * 5, 0, 0 end
    -- (2.5.2: the later waves wait lag * 1.5 and lag * 3 on top, so that the brackets of the
    -- earlier waves reach them first, see BracketLag. Results 2 and 3: that factor and the lag
    -- used. Not for a report of ours tried again after a refused send: it waits as before.)
    local lag = retry and 0 or BracketLag(ActivityNow())
    local stretch = retry and 0 or 1
    if roll < math.min(1, early * 8) then return 10 + math.random() * 8 + lag * 1.5, 1.5 * stretch, lag end
    return 25 + math.random() * 15 + lag * 3, 3 * stretch, lag
end

local function SendReport(key, bracket, now)
    local slot = math.floor(now / REPORT_SLOT_SEC)
    local expiresAt = slot * REPORT_SLOT_SEC + ACTIVITY_WINDOW
    local payload = "1:" .. key .. ":" .. bracket .. ":" .. slot
    local net = Overlord.Relay
    if not (net and net.Broadcast) or (net:Broadcast("FK", payload) or 0) <= 0 then
        -- Refuse (relais sature ou absent) : rien n'est couvert ni affiche, nouvel essai
        -- dans 20 s au plus tot (pas a chaque kill).
        ownSentByKey[key] = { bracket = bracket, expiresAt = now + REPORT_REFRESH_MARGIN + 20 }
        -- 2.2.2: tried again once that wait is over, even if no other kill comes (a fight that
        -- stops on its last kill stayed off every panel).
        if C_Timer and C_Timer.After and not retryByKey[key] then
            retryByKey[key] = true
            C_Timer.After(21, function()
                retryByKey[key] = nil
                if not Overlord.InstanceSuspended then MaybeScheduleReport(key, ActivityNow(), true) end
            end)
        end
        return false
    end
    -- Notre envoi couvre ce palier meme si la table des paliers recus est pleine.
    local mine = { bracket = bracket, expiresAt = expiresAt }
    ownSentByKey[key] = mine
    -- 2.2.2: without the channel the relay queue hands it to the whisper chain later, which may
    -- take nothing (no spare token, no contact): checked once a little later, and if so told as
    -- refused (tried again in 20 s), not covered for minutes.
    local dir = Overlord.ChannelDirectory
    if dir and dir.IsActive and dir:IsActive() and C_Timer and C_Timer.After then
        C_Timer.After(8, function()
            local took = dir.ownFKTaken
            if Overlord.InstanceSuspended or ownSentByKey[key] ~= mine or mine.heard
                or (took and took[payload]) or not (dir.IsActive and dir:IsActive()) then return end
            local tries = key .. ":" .. bracket
            if (lateRetries[tries] or 0) >= 2 then return end
            if lateRetries.n >= 32 then lateRetries = { n = 0 } end
            if not lateRetries[tries] then lateRetries.n = lateRetries.n + 1 end
            lateRetries[tries] = (lateRetries[tries] or 0) + 1
            mine.expiresAt = ActivityNow() + REPORT_REFRESH_MARGIN + 20
            -- (Our own copy of it goes too: kept, it would cover the bracket for minutes.)
            local entries = reportedByKey[key]
            if entries and entries[bracket] == expiresAt then entries[bracket] = nil end
            retryByKey[key] = true
            C_Timer.After(21, function()
                retryByKey[key] = nil
                if not Overlord.InstanceSuspended then MaybeScheduleReport(key, ActivityNow(), true) end
            end)
        end)
    end
    StoreReport(key, bracket, expiresAt, now, true)
    if IsWorldKey(key) then
        TrackWorldKey(key, slot * REPORT_SLOT_SEC, now)
        PublishActivityChange(key)
    else
        FA:Record(key, nil, slot * REPORT_SLOT_SEC)
    end
    return true
end

MaybeScheduleReport = function(key, now, retry)
    if pendingReport[key] or Overlord.InstanceSuspended or not SharingActive() then return end
    local bracket = ReportBracket(key, FA:GetKillCount(key, now))
    if bracket <= 0 or ReportCovers(key, bracket, now) then return end
    if not (C_Timer and C_Timer.After) then return end
    pendingReport[key] = true
    local delay, factor, lag = ReportDelay(retry)
    local function fire()
        if Overlord.InstanceSuspended then pendingReport[key] = nil return end
        local t = ActivityNow()
        -- 2.5.2: the delay grew while we waited (the first brackets of a busy evening arrive
        -- meanwhile): a later wave waits the difference once, so that it hears the earlier ones.
        if factor > 0 then
            local extra = (BracketLag(t) - lag) * factor
            factor = 0
            if extra >= 1 then C_Timer.After(extra, fire) return end
        end
        pendingReport[key] = nil
        local current = ReportBracket(key, FA:GetKillCount(key, t))
        if current <= 0 or ReportCovers(key, current, t) then return end
        SendReport(key, current, t)
    end
    C_Timer.After(delay, fire)
end

-- Kills affiches. Relais actif : seulement les paliers partages (les memes chez tous ;
-- notre compte local sert a annoncer). Sans relais : le compte local, comme avant.
function FA:GetDisplayKillCount(key, now)
    now = now or ActivityNow()
    local top = TopBracket(key, now)
    if SharingActive() then return top end
    local localCount = self:GetKillCount(key, now)
    if top > localCount then return top end
    return localCount
end

-- Heure (serveur) du palier frais le plus recent d'une zone, ou nil.
local function LatestReportAt(key, now)
    local entries = FreshBrackets(key, now)
    if not entries then return nil end
    local latest
    for _, expiresAt in pairs(entries) do
        local at = expiresAt - ACTIVITY_WINDOW
        if not latest or at > latest then latest = at end
    end
    return latest
end

-- Paliers frais a transmettre dans une reponse de synchronisation (connexion, reload,
-- retour d'instance). Par zone : le plus haut, et celui qui vit le plus longtemps s'il
-- est different (sinon la zone disparaitrait plus tot chez l'arrivant). 10 au plus.
local syncEntriesCache, syncEntriesAt, syncEntriesRevision = nil, 0, -1
function FA:BuildKillBracketSyncEntries()
    local now = ActivityNow()
    -- Une vague de connexions demande souvent la meme liste : gardee 10 s tant
    -- qu'aucun palier n'a change.
    if syncEntriesCache and syncEntriesRevision == reportRevision and now - syncEntriesAt < 10 then
        return syncEntriesCache
    end
    local out = {}
    for key in pairs(reportedByKey) do
        local entries = FreshBrackets(key, now)
        if entries then
            local top, topAt, last, lastAt = 0, 0, 0, 0
            for bracket, at in pairs(entries) do
                if bracket > top then top, topAt = bracket, at end
                if at > lastAt or (at == lastAt and bracket > last) then last, lastAt = bracket, at end
            end
            out[#out + 1] = { key = key, bracket = top, rank = top, at = topAt }
            if last ~= top then out[#out + 1] = { key = key, bracket = last, rank = top, at = lastAt } end
        end
    end
    table.sort(out, function(a, b)
        if a.rank ~= b.rank then return a.rank > b.rank end
        if a.key ~= b.key then return a.key < b.key end
        return a.bracket > b.bracket
    end)
    local payloads = {}
    for i = 1, math.min(10, #out) do
        local slot = math.floor((out[i].at - ACTIVITY_WINDOW) / REPORT_SLOT_SEC)
        payloads[i] = "1:" .. out[i].key .. ":" .. out[i].bracket .. ":" .. slot
    end
    syncEntriesCache, syncEntriesAt, syncEntriesRevision = payloads, now, reportRevision
    return payloads
end

-- 2.5.0: may a bracket we take be told on by the ranking feed? The whisper chain passes on
-- nothing a stranger whispers (SyncDirectory ChainTargets); the feed has no such hand to check,
-- so it only tells what somebody vouches for: a bracket of the feed itself (vouched: a peer we
-- asked or feed), one heard in our guild, our group or from a Battle.net friend, one whispered
-- by a contact, or by a player out of the list telling its own fight. A bracket whispered by
-- anybody else is shown here as before and goes no further.
local function FeedMayTell(vouched)
    if vouched then return true end
    local net = Overlord.Relay
    local context = net and net.context
    if type(context) ~= "table" or context.kind ~= "FK" then return true end
    if context.transport ~= "WHISPER" then return true end
    local dir = Overlord.ChannelDirectory
    if not dir or type(context.gateway) ~= "string" then return false end
    local ok, known = pcall(function()
        return (dir.IsContact and dir:IsContact(context.gateway))
            or (context.hops == 1 and dir.IsLeaf and dir:IsLeaf(context.gateway)) or false
    end)
    return ok and known == true
end

-- vouched (2.5.0): a row of the ranking feed (a peer we asked, or one we feed).
function FA:OnReceiveKillBracket(payload, sender, sourceChannel, vouched)
    if Overlord.InstanceSuspended then return false end
    if type(payload) ~= "string" or #payload > REPORT_MAX_PAYLOAD then return false end
    local key, bracketStr, slotStr = payload:match("^1:([^:]+):(%d+):(%d+)$")
    local bracket, slot = tonumber(bracketStr), tonumber(slotStr)
    if not key or not REPORT_BRACKET_OK[bracket] or not slot then return false end
    -- Hors front, seuls les combats listes (5+) : rejete avant toute recherche de carte.
    if bracket < 5 and IsWorldKey(key) then return false end
    -- Seulement par le relais (ou dans la reponse a notre demande de synchro) : un FK
    -- brut pose sur le canal ou le groupe par un inconnu est ignore.
    if sourceChannel ~= "BETA" and not IsTrustedAggregateSender(sender, sourceChannel) then
        return false
    end
    local now = ActivityNow()
    local at = slot * REPORT_SLOT_SEC
    if at > now + 60 or now - at > ACTIVITY_WINDOW then return false end
    local sentAt = at
    at = math.min(at, now)
    -- (2.2.2) Our very bracket told back by a trusted sender: covered, no late retry for it.
    local own = ownSentByKey[key]
    if own and own.bracket == bracket and own.expiresAt == at + ACTIVITY_WINDOW then own.heard = true end
    -- (2.2.2) Une copie deja connue d'un palier de front (relais, chaine, Battle.net) sort
    -- avant les budgets : elle ne consomme plus la place d'un vrai palier distinct.
    if not IsWorldKey(key) then
        local known = reportedByKey[key]
        if known and (known[bracket] or 0) >= at + ACTIVITY_WINDOW then return false end
    end
    -- Budgets avant toute recherche de carte : la passerelle d'abord (un faussaire qui
    -- change de nom passe par la meme), puis l'expediteur.
    local sync = Overlord.Sync
    local gateway = sync and sync.BurstLimiterKey and sync:BurstLimiterKey(sender) or sender
    gateway = type(gateway) == "string" and gateway:lower() or "?"
    if not gatewayLimiter.take(gateway, now) then return false end
    if not originLimiter.take(type(sender) == "string" and sender:lower() or "?", now) then
        return false
    end
    local resolved
    if key:match("^#%d+$") then
        resolved = ResolveWorldKillKey(key)
    elseif IsKnownFrontId(key) then
        resolved = key
    end
    if not resolved or (bracket < 5 and IsWorldKey(resolved)) then return false end
    if IsWorldKey(resolved) then
        if not TrackWorldKey(resolved, at, now) then return false end
    else
        self:Record(resolved, nil, at)
    end
    if not StoreReport(resolved, bracket, at + ACTIVITY_WINDOW, now, FeedMayTell(vouched == true)) then return false end
    if vouched ~= true then NoteBracketLag(sentAt, now) end
    PublishActivityChange(resolved)
    return true
end

-- 2.3.0: a bracket the whisper chain may pass on for somebody else: a known front or a world key, a
-- listed bracket, a slot within the activity window (what OnReceiveKillBracket takes). A forged one
-- dated far ahead went from hand to hand and covered the real brackets of its front for the whole
-- session. Returns key, bracket, slot, or nil.
function FA:IsLiveBracket(payload)
    if type(payload) ~= "string" or #payload > REPORT_MAX_PAYLOAD then return nil end
    local key, bracketStr, slotStr = payload:match("^1:([^:]+):(%d+):(%d+)$")
    local bracket, slot = tonumber(bracketStr), tonumber(slotStr)
    if not key or not REPORT_BRACKET_OK[bracket] or not slot then return nil end
    if bracket < 5 and IsWorldKey(key) then return nil end
    if not (key:match("^#%d+$") or IsKnownFrontId(key)) then return nil end
    local at, now = slot * REPORT_SLOT_SEC, ActivityNow()
    if at > now + 60 or now - at > ACTIVITY_WINDOW then return nil end
    return key, bracket, slot
end

-- 2.3.0: a bracket the whisper chain would pass on for somebody else (SyncDirectory ChainTargets)
-- that a fresher one known here covers: at least as high and valid more than REPORT_REFRESH_MARGIN
-- (what keeps an author's own report quiet, ReportCovers), and not that very copy (a higher
-- bracket, or the same one of a later slot). Read only: nothing stored, nothing sent.
-- (Only brackets this client passed on itself cover: one stored but never passed on, a stranger's
-- for instance, would stop the real ones. And only one living at least as long as the copy: a newer
-- lower bracket of a fading fight still goes, or the panels behind us drop the fight sooner.)
function FA:CoversRelayedBracket(payload)
    if type(payload) ~= "string" or #payload > REPORT_MAX_PAYLOAD then return false end
    local key, bracket, slot = self:IsLiveBracket(payload)
    if not key then return false end
    local now = ActivityNow()
    local entries = self._relayPassed and self._relayPassed[key]
    if not entries then return false end
    local copyExpiresAt = slot * REPORT_SLOT_SEC + ACTIVITY_WINDOW
    for passed, expiresAt in pairs(entries) do
        if expiresAt - now > REPORT_REFRESH_MARGIN and expiresAt >= copyExpiresAt
            and (passed > bracket or (passed == bracket and expiresAt > copyExpiresAt)) then
            return true
        end
    end
    return false
end

-- 2.3.0: a bracket the whisper chain passed on for somebody else (SyncDirectory ChainTargets).
-- Bounded: expired rows go, and past 64 fights the table starts again.
function FA:NoteRelayedBracketPassed(payload)
    if type(payload) ~= "string" or #payload > REPORT_MAX_PAYLOAD then return end
    local key, bracket, slot = self:IsLiveBracket(payload)
    if not key then return end
    local now, store = ActivityNow(), self._relayPassed
    if not store or (store.n or 0) >= 64 then store = { n = 0 }; self._relayPassed = store end
    local entries = store[key]
    if not entries then entries = {}; store[key] = entries; store.n = store.n + 1 end
    for passed, expiresAt in pairs(entries) do
        if expiresAt <= now then entries[passed] = nil end
    end
    local expiresAt = slot * REPORT_SLOT_SEC + ACTIVITY_WINDOW
    if (entries[bracket] or 0) < expiresAt then entries[bracket] = expiresAt end
end

local function WorldRowBefore(a, b)
    if a.bracket ~= b.bracket then return a.bracket > b.bracket end
    return a.frontId < b.frontId
end

-- Captures shown by bracket (1+, 5+, 10+, like Popups): rows are ordered by the shown
-- bracket, never the raw count, so one capture not yet synced cannot swap two rows.
local function CaptureBracket(captures)
    captures = tonumber(captures) or 0
    if captures >= 10 then return 10 elseif captures >= 5 then return 5 end
    return captures >= 1 and 1 or 0
end
FA.GetCaptureBracket = CaptureBracket

-- Inactive rows follow the fronts' fixed order, never the translated name.
local function FrontOrderIndex(frontId)
    local order = Overlord.Fronts and Overlord.Fronts.Order
    if order then
        for i = 1, #order do
            if order[i] == frontId then return i end
        end
    end
    return 1000
end

local function ActivityRowBefore(a, b)
    if a.active ~= b.active then return a.active end
    if a.active then
        if a.bracket ~= b.bracket then return a.bracket > b.bracket end
        local ca, cb = CaptureBracket(a.captures), CaptureBracket(b.captures)
        if ca ~= cb then return ca > cb end
        -- Identifiant, pas le nom traduit : meme ordre quelle que soit la langue.
        return a.frontId < b.frontId
    end
    local ia, ib = FrontOrderIndex(a.frontId), FrontOrderIndex(b.frontId)
    if ia ~= ib then return ia < ib end
    return tostring(a.frontId) < tostring(b.frontId)
end

local function GetFrontActivityDisplayName(front)
    if not front then return "?" end
    return front.dropdownLabel or front.mapName or front.id or "?"
end

-- 2.5.0: big battles in the chat. The shared bracket of a fight (the one the "Recent activity"
-- panel shows, the same for everyone) reaching FIGHT_ALERT_MIN kills in five minutes is said
-- once, wherever it is in the world (not bound to the reach of the capture alerts: it is no
-- capture); the same fight is said again only at the next step (200, 500, 1000...). A
-- fight is the same one while a bracket of FIGHT_ALERT_MIN or more keeps coming within
-- FIGHT_ALERT_QUIET. On by default (config.fightAlerts ~= false); nothing in an instance nor
-- while the login map is still awaited. Nothing is sent: the bracket travels anyway.
-- 2.5.2: 100 (50 in 2.5.0 and 2.5.1: a battle of 50+ became too common on a full server).
FA.FIGHT_ALERT_MIN, FA.FIGHT_ALERT_QUIET, FA.FIGHT_ALERT_ROWS = 100, 600, 48
-- The sizes said: a line names the highest of these steps the bracket has reached, and a fight is
-- said again when it reaches the next one. Brackets do not reach everyone in the same order (75
-- before 50 for half the clients of a 304-client bench): said as they came, with "again when it
-- doubles", half the players read 50+, 100+, 200+ and the other half 75+, 150+, 300+ for the same
-- battle. With fixed steps everybody reads the same lines.
FA.FIGHT_ALERT_STEPS = { 100, 200, 500, 1000, 2000 }
-- Whatever the brackets say, FIGHT_ALERT_PER_WINDOW new battles per FIGHT_ALERT_WINDOW at most,
-- and FIGHT_ALERT_PER_HOUR lines an hour: a chat is not a ticker. The next step of a battle
-- already said has room of its own (FIGHT_ALERT_PER_WINDOW_ALL lines in all per window): a battle
-- going from 50 to 500 in five minutes had its "500+" line said by 3 clients of 304, those whose
-- first line was a few seconds older (and it is the line that matters most). Six in all: every
-- step of one battle fits, and made-up brackets cannot print the hour's twelve lines at once.
FA.FIGHT_ALERT_WINDOW, FA.FIGHT_ALERT_PER_WINDOW, FA.FIGHT_ALERT_PER_HOUR = 300, 3, 12
FA.FIGHT_ALERT_PER_WINDOW_ALL = 6
local fightAnnounced, fightAnnouncedCount = {}, 0
local fightLines = {}
function FA:ResetFightAlerts()
    fightAnnounced, fightAnnouncedCount = {}, 0
    fightLines = {}
end
-- The name of a battle's place: a front, or "#<map>" (nil: unknown here).
function FA:FightLabel(key)
    if type(key) ~= "string" then return nil end
    local label
    if IsWorldKey(key) then
        label = worldNameByKey[key]
        if type(label) ~= "string" and C_Map and C_Map.GetMapInfo then
            local ok, info = pcall(C_Map.GetMapInfo, tonumber(key:sub(2)))
            label = ok and type(info) == "table" and info.name or nil
        end
    else
        local fronts = Overlord.Fronts
        local front = fronts and fronts.GetFront and fronts:GetFront(key)
        label = front and GetFrontActivityDisplayName(front) or nil
    end
    return type(label) == "string" and label ~= "" and label ~= "?" and label or nil
end
-- The battle a kill's place belongs to: the key its kills are counted under (RecordKills).
function FA:FightKey(zoneRef)
    return self:GetFrontIdFromZoneRef(zoneRef) or ResolveWorldKillKey(zoneRef)
end
function FA:MaybeAnnounceFight(key, bracket, now)
    bracket = tonumber(bracket) or 0
    if type(key) ~= "string" or bracket < self.FIGHT_ALERT_MIN then return false end
    local step = 0
    for _, size in ipairs(self.FIGHT_ALERT_STEPS) do
        if bracket >= size and size > step then step = size end
    end
    if step <= 0 then return false end
    now = tonumber(now) or ActivityNow()
    local last = fightAnnounced[key]
    local sameFight = last ~= nil and now - last.seen <= self.FIGHT_ALERT_QUIET
    if last then last.seen = now end
    if sameFight and step <= last.bracket then return false end
    local cfg = OverlordDB and OverlordDB.config
    if cfg and cfg.fightAlerts == false then return false end
    if Overlord.InstanceSuspended or Overlord.WaitingForSync or (IsInInstance and IsInInstance()) then return false end
    local label = self:FightLabel(key)
    if not label or not Overlord.PrintNotification then return false end
    -- The lines of the last hour, oldest first: over either limit, nothing is said (and nothing
    -- is remembered of this bracket: the fight is said once there is room, if it still runs).
    local recent, inWindow = {}, 0
    for _, at in ipairs(fightLines) do
        if now - at < 3600 then
            recent[#recent + 1] = at
            if now - at < self.FIGHT_ALERT_WINDOW then inWindow = inWindow + 1 end
        end
    end
    fightLines = recent
    if #recent >= self.FIGHT_ALERT_PER_HOUR then return false end
    if inWindow >= (sameFight and self.FIGHT_ALERT_PER_WINDOW_ALL or self.FIGHT_ALERT_PER_WINDOW) then return false end
    if not last then
        if fightAnnouncedCount >= self.FIGHT_ALERT_ROWS then
            for tracked, row in pairs(fightAnnounced) do
                if now - row.seen > self.FIGHT_ALERT_QUIET then
                    fightAnnounced[tracked] = nil
                    fightAnnouncedCount = fightAnnouncedCount - 1
                end
            end
            -- (Still full: the fight seen longest ago gives way. Wiped whole, every fight in
            -- progress was "new" again.)
            if fightAnnouncedCount >= self.FIGHT_ALERT_ROWS then
                local oldest, oldestSeen
                for tracked, row in pairs(fightAnnounced) do
                    if not oldestSeen or row.seen < oldestSeen then oldest, oldestSeen = tracked, row.seen end
                end
                if oldest then
                    fightAnnounced[oldest] = nil
                    fightAnnouncedCount = fightAnnouncedCount - 1
                end
            end
        end
        fightAnnouncedCount = fightAnnouncedCount + 1
    end
    fightAnnounced[key] = { bracket = step, seen = now }
    fightLines[#fightLines + 1] = now
    local L = Overlord.L
    local text = (L and L.FIGHT_ALERT) or "Battle at %s: %d+ honorable kills in 5 min"
    text = "|cFFFFD100[Overlord]|r " .. string.format(text, label, step)
    local function say(line) Overlord:PrintNotification(line) end
    -- (LayerGate: the layer an ally fights on there, and "Join".)
    local gate = Overlord.LayerGate
    if gate then gate:TellFight(key, text, say) else say(text) end
    return true
end

-- Zones of a front taken in the last 5 minutes, read from the shared map: the
-- capture time is the capture's own server time, the same on every client once
-- the map is synced. Shared stamps that are not captures (campaign start, a
-- truce end: zones at its epoch, the kept capital one second later) never count.
-- Each distinct capture time counts once:
-- a front victory stamps every zone with its time, which is one capture (the
-- capital), not "10+". Read from the map alone, so a client missing the victory
-- record counts the same as the others.
local seenCaptureTimes = {}
-- out (optional): the captures themselves, one per distinct time: { zone, faction, at, all } (all:
-- several points stamped with one time, a front victory).
local function CollectCaptures(frontId, from, to, out)
    local front = Overlord.Fronts and Overlord.Fronts.GetFront and Overlord.Fronts:GetFront(frontId)
    if not front or type(front.zones) ~= "table" then return 0 end
    local campaignStart = math.floor(tonumber(Overlord.GetCurrentCampaignStartTs
        and Overlord:GetCurrentCampaignStartTs()) or 0)
    local releaseEpoch = OverlordDB and OverlordDB.frontTruceResetEpoch
        and math.floor(tonumber(OverlordDB.frontTruceResetEpoch[frontId]) or 0) or 0
    local count = 0
    wipe(seenCaptureTimes)
    -- A truce end read from the map alone (kept capital one second after the other
    -- zones), so a client that has the map but not yet the truce end counts alike.
    -- A capital being retaken is judged on its stable base, like every zone below: the
    -- capture in progress is not a capture yet, and its overlay keeps the base's stamp.
    local zonesApi = Overlord.Zones
    local function stable(zone)
        if zone.status ~= "in_progress" then return zone end
        return zonesApi and zonesApi.GetStableZoneView and zonesApi:GetStableZoneView(zone) or nil
    end
    if zonesApi and zonesApi.IsKeptCapitalStamp then
        for _, capId in ipairs({ front.allianceCapitalId or false, front.hordeCapitalId or false }) do
            local cap = capId and Overlord.Fronts.GetZone and select(1, Overlord.Fronts:GetZone(capId, frontId))
            local sv = cap and stable(cap)
            if sv and zonesApi:IsKeptCapitalStamp(frontId,
                { id = cap.id, owner = sv.owner, capturedTime = sv.capturedTime }) then
                local kept = math.floor(tonumber(sv.capturedTime) or 0)
                -- (A front won: its points one second before the capital that fell. One capture,
                -- told by the recap of a battle only: the count has never had it. The epoch of the
                -- release is this very time since fronts have no truce any more.)
                local won = kept - 1
                if out and won >= from and won <= to and won ~= campaignStart
                    and not seenCaptureTimes[won] then
                    out[#out + 1] = { zone = cap.id, faction = sv.owner, at = won, all = true }
                end
                seenCaptureTimes[kept], seenCaptureTimes[kept - 1] = true, true
            end
        end
    end
    for _, live in ipairs(front.zones) do
        local zone = stable(live)
        local ct = zone and math.floor(tonumber(zone.capturedTime) or 0) or 0
        if zone and zone.owner and not live._captureFinalUnattested and ct > 0
            and ct >= from and ct <= to
            and ct ~= campaignStart and ct ~= releaseEpoch and ct ~= releaseEpoch + 1 then
            local seen = seenCaptureTimes[ct]
            if not seen then
                count = count + 1
                seen = out and { zone = live.id, faction = zone.owner, at = ct } or true
                seenCaptureTimes[ct] = seen
                if out then out[#out + 1] = seen end
            elseif seen ~= true then
                seen.all = true
            end
        end
    end
    -- What was kept of a front the line left (its points are back to base). The same take may
    -- still be on the map: never counted twice, and it makes no "several points at once".
    local kept = closingTakes[frontId]
    for i = 1, kept and #kept or 0 do
        local take = kept[i]
        local ct = take.at
        if ct >= from and ct <= to and ct > campaignStart and not seenCaptureTimes[ct] then
            count = count + 1
            seenCaptureTimes[ct] = true
            if out then out[#out + 1] = { zone = take.zone, faction = take.faction, at = ct, all = take.all } end
        end
    end
    wipe(seenCaptureTimes)
    return count
end

-- The line is leaving this front and its points are about to be emptied (Core, the turn): keep the
-- captures of the last 5 minutes until they age out, and the one that won it, which the register
-- says and no map ever shows. The battle report of that front takes them now.
function FA:KeepClosing(frontId)
    local front = Overlord.Fronts and Overlord.Fronts.GetFront and Overlord.Fronts:GetFront(frontId)
    if not front then return end
    local now, list = ActivityNow(), {}
    CollectCaptures(frontId, now - ACTIVITY_WINDOW, now + MAX_FUTURE_SKEW, list)
    local campaign = Overlord.Campaign
    local continent = campaign and campaign:ContinentOf(frontId)
    local r = continent and campaign:Get(continent)
    local won, winner = nil, nil
    if r then won, winner = campaign:Won(continent, r) end
    if won == frontId then
        local horde = winner == "Horde"
        local capital, known = front.hordeCapitalId, false
        if horde then capital = front.allianceCapitalId end
        for i = 1, #list do known = known or list[i].zone == capital end
        if not known then
            list[#list + 1] = { zone = capital, faction = horde and "Horde" or "Alliance", at = r.ts }
        end
    end
    closingTakes[frontId] = list
    local battle = Overlord.BattleReport
    if battle and battle.KeepClosingTakes then pcall(battle.KeepClosingTakes, battle, frontId) end
    activityRevision = activityRevision + 1
end

function FA:GetRecentCaptureCount(frontId, now)
    now = now or ActivityNow()
    return CollectCaptures(frontId, now - ACTIVITY_WINDOW, now + MAX_FUTURE_SKEW)
end

-- The captures of a front between two server times (BattleReport.lua). Empty off the fronts.
function FA:CapturesBetween(frontId, from, to)
    local out = {}
    CollectCaptures(frontId, from, to, out)
    return out
end


-- Retourne tous les fronts. Les actifs d'abord (palier de kills, palier de captures,
-- puis identifiant du front), puis les autres dans l'ordre fixe des fronts.
function FA:GetActivityRows()
    local rows = {}
    local fronts = Overlord.Fronts
    if not fronts or not fronts.Order then return rows end
    local activity, actors = GetStores()
    local now = ActivityNow()
    if activity then PurgeAll(activity, actors, now) end

    local sharing = SharingActive()
    for _, frontId in ipairs(GetActivitySourceOrder()) do
        local front = fronts:GetFront(frontId)
        if front then
            local lastActivityAt = activity and tonumber(activity[frontId]) or nil
            local reportAt = LatestReportAt(frontId, now)
            if reportAt and (not lastActivityAt or reportAt > lastActivityAt) then lastActivityAt = reportAt end
            local ageSeconds = lastActivityAt and math.max(0, now - lastActivityAt) or nil
            local active = ageSeconds ~= nil and ageSeconds <= ACTIVITY_WINDOW
            local kills = self:GetDisplayKillCount(frontId, now)
            local captures = self:GetRecentCaptureCount(frontId, now)
            -- Relay on: a row shows only shared state (kill brackets, captures on the
            -- map), so it is active exactly when one of them is, for everyone alike.
            if sharing then active = kills > 0 or captures > 0
            elseif captures > 0 then active = true end
            rows[#rows + 1] = {
                frontId = frontId,
                label = GetFrontActivityDisplayName(front),
                lastActivityAt = active and lastActivityAt or nil,
                ageSeconds = active and ageSeconds or nil,
                active = active,
                kills = active and kills or 0,
                captures = active and captures or 0,
            }
        end
    end
    -- Combats hors front : les plus gros d'abord, 3 lignes au plus.
    local world = {}
    if sharing then
        -- Relais actif : les zones hors front annoncees (5+), les memes chez tous.
        for key in pairs(reportedByKey) do
            local kills = IsWorldKey(key) and TopBracket(key, now) or 0
            local name = worldNameByKey[key]
            if kills >= WORLD_MIN_KILLS and type(name) == "string" then
                local at = LatestReportAt(key, now) or now
                world[#world + 1] = { frontId = key, label = name, lastActivityAt = at,
                    ageSeconds = math.max(0, now - at), active = true, kills = kills, world = true }
            end
        end
    else
        for key, lastAt in pairs(killLastAtByKey) do
            local age = now - lastAt
            local kills = age <= ACTIVITY_WINDOW and self:GetDisplayKillCount(key, now) or 0
            if kills >= WORLD_MIN_KILLS and worldNameByKey[key] then
                world[#world + 1] = { frontId = key, label = worldNameByKey[key], lastActivityAt = lastAt,
                    ageSeconds = math.max(0, age), active = true, kills = kills, world = true }
            end
        end
    end
    -- Meme ordre chez tous : palier affiche, puis carte (jamais l'heure locale).
    for _, row in ipairs(world) do row.bracket = ReportBracket(row.frontId, row.kills) end
    table.sort(world, WorldRowBefore)
    for i = 1, math.min(WORLD_ROWS_MAX, #world) do rows[#rows + 1] = world[i] end
    -- Fronts actifs d'abord, les plus gros combats en tete (palier affiche, le meme chez
    -- tous grace aux annonces FK), puis l'ordre fixe des fronts : ni l'heure locale ni la langue.
    for _, row in ipairs(rows) do row.bracket = row.bracket or ReportBracket(row.frontId, row.kills) end
    table.sort(rows, ActivityRowBefore)
    return rows
end

-- FA: frontId=epochServeur,frontId=epochServeur...
-- GetServerTime fournit la meme horloge a tous les clients : le timestamp garde son age
-- exact pendant les relais, sans rajeunissement lie a la latence ou a l'horloge du PC.
function FA:BuildSyncPayload()
    local fronts = Overlord.Fronts
    if not fronts or not fronts.Order then return nil end
    local activity, actors = GetStores()
    if not activity then return nil end
    local now = ActivityNow()
    PurgeAll(activity, actors, now)
    local parts = {}
    for _, frontId in ipairs(GetActivitySourceOrder()) do
        local ts = tonumber(activity[frontId])
        if ts and (now - ts) <= ACTIVITY_WINDOW then
            parts[#parts + 1] = frontId .. "=" .. tostring(math.floor(ts))
        end
    end
    if #parts == 0 then return nil end
    local payload = table.concat(parts, ",")
    if #payload > MAX_SYNC_PAYLOAD_BYTES then return nil end
    return payload
end

function FA:OnReceiveSyncPayload(payload, sender, sourceChannel)
    if type(payload) ~= "string" or payload == "" or #payload > MAX_SYNC_PAYLOAD_BYTES then
        return false
    end
    if not IsTrustedAggregateSender(sender, sourceChannel) then return false end
    local changed = false
    local count = 0
    for entry in payload:gmatch("[^,]+") do
        count = count + 1
        if count > MAX_SYNC_ENTRIES then break end
        local frontId, tsStr = entry:match("^([%w_%-]+)=(%d+)$")
        if frontId and tsStr and self:Record(frontId, nil, tsStr) then
            changed = true
        end
    end
    return changed
end

-- Emissions locales fiables : le joueur ne recoit pas ses propres messages addon.
local Sync = Overlord.Sync
if Sync then
    -- Correlation legere des reponses FA avec nos demandes SR. Elle couvre le canal
    -- royaume et les whispers de proximite sans accepter un FA spontane d'un inconnu.
    local origSend = Sync.Send
    function Sync:Send(msgType, data, groupOnly)
        if msgType == "SR" then ExpectSyncResponse() end
        return origSend(self, msgType, data, groupOnly)
    end

    local origSendToChannel = Sync.SendToChannel
    function Sync:SendToChannel(msgType, data, critical)
        if msgType == "SR" then ExpectSyncResponse() end
        return origSendToChannel(self, msgType, data, critical)
    end

    local origSendWhisper = Sync.SendWhisper
    -- (direct, the 4th argument: one raw whisper even to a relay peer, the relay's bridge LK rows.)
    function Sync:SendWhisper(msgType, data, target, direct)
        if msgType == "SR" then ExpectSyncResponse(target, false) end
        return origSendWhisper(self, msgType, data, target, direct)
    end

    local origSendToBNet = Sync.SendToBNet
    function Sync:SendToBNet(gameAccountID, msgType, data)
        if msgType == "SR" then ExpectSyncResponse(gameAccountID, true) end
        return origSendToBNet(self, gameAccountID, msgType, data)
    end

    local origBroadcastKill = Sync.BroadcastKill
    function Sync:BroadcastKill(zoneId, totalKills, killScoringAtEvent,
        campaignEpochAtEvent, bucketEpochAtEvent, isPendingReplay)
        if not isPendingReplay then
            local myName = self.GetPlayerFullName and self:GetPlayerFullName()
            if myName and myName ~= "" then
                FA:RecordKillActivity(zoneId, myName, nil, true)
            end
        end
        return origBroadcastKill(self, zoneId, totalKills, killScoringAtEvent,
            campaignEpochAtEvent, bucketEpochAtEvent, isPendingReplay)
    end

    local origBroadcastCapture = Sync.BroadcastCapture
    function Sync:BroadcastCapture(zoneId, completedRequirement)
        local myName = self.GetPlayerFullName and self:GetPlayerFullName()
        if myName and myName ~= "" then
            FA:RecordLocalByZoneRef(zoneId, myName)
        end
        return origBroadcastCapture(self, zoneId, completedRequirement)
    end

    local origBroadcastZoneState = Sync.BroadcastZoneState
    function Sync:BroadcastZoneState(zone, forceBNetZS, primaryOnly)
        if zone and zone.status == "in_progress"
            and zone.isHolding and zone.holdAuthorityLocal then
            local myName = self.GetPlayerFullName and self:GetPlayerFullName()
            if myName and myName ~= "" then
                FA:RecordLocalByZoneRef(zone.id, myName)
            end
        end
        return origBroadcastZoneState(self, zone, forceBNetZS, primaryOnly)
    end

    -- bracketsOnly (2.3.0): a map answer to a territorial request carries the brackets, not FA.
    function Sync:AppendFrontActivityToSrQueue(queue, directReply, bracketsOnly)
        if type(queue) ~= "table" then return end
        local payload = not bracketsOnly and FA:BuildSyncPayload() or nil
        if payload then
            queue[#queue + 1] = { type = "FA", data = payload }
        end
        -- Paliers de combat en cours : un client qui arrive voit tout de suite les
        -- memes combats que les autres (les anciens clients ignorent FK). Reponse
        -- directe seulement : rien de plus sur le quota partage du groupe et du canal.
        if directReply then
            for _, entry in ipairs(FA:BuildKillBracketSyncEntries()) do
                queue[#queue + 1] = { type = "FK", data = entry }
            end
        end
    end
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["FrontActivity.lua"] = function() return { FA = FA, ACTIVITY_WINDOW = ACTIVITY_WINDOW, ACTIVITY_SCHEMA = ACTIVITY_SCHEMA, ACTIVITY_ACTOR_MAX = ACTIVITY_ACTOR_MAX, MAX_FUTURE_SKEW = MAX_FUTURE_SKEW, MAX_SYNC_PAYLOAD_BYTES = MAX_SYNC_PAYLOAD_BYTES, MAX_SYNC_ENTRIES = MAX_SYNC_ENTRIES, SYNC_BROADCAST_RESPONSE_TTL = SYNC_BROADCAST_RESPONSE_TTL, SYNC_TARGET_RESPONSE_TTL = SYNC_TARGET_RESPONSE_TTL, ACTIVITY_WRITE_PURGE_INTERVAL = ACTIVITY_WRITE_PURGE_INTERVAL, activityRevision = activityRevision, activityChangeListeners = activityChangeListeners, zoneToFront = zoneToFront, expectedAnySyncResponseUntil = expectedAnySyncResponseUntil, expectedSyncSenders = expectedSyncSenders, expectedSenderNodes = expectedSenderNodes, expectedSenderHead = expectedSenderHead, expectedSenderTail = expectedSenderTail, expectedSenderCount = expectedSenderCount, EXPECTED_SENDER_MAX = EXPECTED_SENDER_MAX, lastWritePurgeAtByFront = lastWritePurgeAtByFront, KILL_SLOT_SEC = KILL_SLOT_SEC, KILL_DELTA_MAX = KILL_DELTA_MAX, killSlotsByFront = killSlotsByFront, WORLD_KEY_MAX = WORLD_KEY_MAX, WORLD_MIN_KILLS = WORLD_MIN_KILLS, WORLD_ROWS_MAX = WORLD_ROWS_MAX, killLastAtByKey = killLastAtByKey, worldNameByKey = worldNameByKey, worldNameCount = worldNameCount, worldKeyCount = worldKeyCount, preparedActivityRoot = preparedActivityRoot, preparedActorRoot = preparedActorRoot, reportedByKey = reportedByKey, reportedCount = reportedCount, reportRevision = reportRevision, ownSentByKey = ownSentByKey, originLimiter = originLimiter, gatewayLimiter = gatewayLimiter, MaybeScheduleReport = MaybeScheduleReport, FIGHT_BRACKETS = FIGHT_BRACKETS, REPORT_BRACKET_OK = REPORT_BRACKET_OK, REPORT_SLOT_SEC = REPORT_SLOT_SEC, REPORT_CROWD_FLOOR = REPORT_CROWD_FLOOR, REPORT_REFRESH_MARGIN = REPORT_REFRESH_MARGIN, REPORT_MAX_KEYS = REPORT_MAX_KEYS, REPORT_MAX_PAYLOAD = REPORT_MAX_PAYLOAD, pendingReport = pendingReport, retryByKey = retryByKey, lateRetries = lateRetries } end
Overlord.MemoryParts["FrontActivity.lua#2"] = function() return { syncEntriesCache = syncEntriesCache, syncEntriesAt = syncEntriesAt, syncEntriesRevision = syncEntriesRevision, fightAnnounced = fightAnnounced, fightAnnouncedCount = fightAnnouncedCount, fightLines = fightLines, seenCaptureTimes = seenCaptureTimes, closingTakes = closingTakes, Sync = Sync } end
