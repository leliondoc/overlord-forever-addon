-- CombatTracker.lua - Detection des kills ennemis et des morts du joueur
-- WoW 12.0 (Midnight) : COMBAT_LOG_EVENT_UNFILTERED supprime pour les addons.
-- Detection multi-source :
--   1) PARTY_KILL : preuve nommee pour contrats et activite, jamais un score VH (en melee generale,
--      une victime de notre faction en retire une)
--   2) PLAYER_PVP_KILLS_CHANGED : seul compteur de victoires honorables Blizzard
--   3) CHAT_MSG_COMBAT_HONOR_GAIN : diagnostic localise, jamais une attribution
--   4) PLAYER_DEAD : activite de front, sans attribuer de score a une cible supposee
Overlord = Overlord or {}
Overlord.Combat = {}

local function IsKillScoringActive()
    return Overlord.IsKillScoringActive and Overlord:IsKillScoringActive()
end

local combatFrame = CreateFrame("Frame")

-- Cache GUID -> faction, mis a jour sur GROUP_ROSTER_UPDATE
local guidFactionCache = {}
-- Cache GUID -> classe (allies du groupe/raid), mis a jour sur GROUP_ROSTER_UPDATE
local guidAllyClassCache = {}
-- Cache GUID -> guilde (allies), meme refresh que la classe (evite scan raid par kill)
local guidAllyGuildCache = {}
-- "nameplate1".."nameplate40", built once for the plate scans.
local NAMEPLATE_UNIT_TOKENS = {}
for i = 1, 40 do NAMEPLATE_UNIT_TOKENS[i] = "nameplate" .. i end
local rosterRefreshTimer = nil
local rosterRefreshLastEventAt = 0
local rosterRefreshArmedEventAt = 0

-- Cache GUID -> infos visibles pour enrichir le leaderboard (joueurs ennemis).
-- Permet de retrouver la classe et la race meme si la nameplate a disparu.
local guidPlayerInfoCache = {}

-- Dedup : evite de compter le meme kill 2x si plusieurs events firent
-- pour la meme mort (honor + PARTY_KILL + PVP_KILLS_CHANGED)
local recentlyProcessedKills = {}
local KILL_DEDUP_WINDOW = 5
local UNKNOWN_LOCAL_BACKUP_DELAY = 0.75
local UNKNOWN_LOCAL_BACKUP_DEDUP_WINDOW = 3
local UNKNOWN_NAME_RETRY_DELAY = 0.25
local UNKNOWN_NAME_RETRY_COUNT = 8
local lastDedupCleanup = 0
local DEDUP_CLEANUP_INTERVAL = 60
local DEDUP_CLEANUP_QUOTA = 32
local dedupCleanupActive = false
local dedupCleanupNextKey = nil
local lastUnknownLocalBackupQueuedAt = 0
local pendingUnknownLocalKill = nil
local IsValidPlayerName

local function CleanupRecentlyProcessedKills(now)
    if not dedupCleanupActive then
        if now - lastDedupCleanup < DEDUP_CLEANUP_INTERVAL then return end
        dedupCleanupActive = true
        dedupCleanupNextKey = next(recentlyProcessedKills)
    end

    local processed = 0
    while dedupCleanupNextKey ~= nil and processed < DEDUP_CLEANUP_QUOTA do
        local key = dedupCleanupNextKey
        dedupCleanupNextKey = next(recentlyProcessedKills, key)
        local ts = recentlyProcessedKills[key]
        if not ts or now - ts > KILL_DEDUP_WINDOW then
            recentlyProcessedKills[key] = nil
        end
        processed = processed + 1
    end

    if dedupCleanupNextKey == nil then
        dedupCleanupActive = false
        lastDedupCleanup = now
    end
end

-- Dedup morts : evite de compter la meme mort 2x (PLAYER_DEAD + PLAYER_FLAGS_CHANGED)
local lastDeathTime = 0
local DEATH_DEDUP_WINDOW = 5

-- Achievement "Total Killing Blows" (ID 1487, critere 0)
-- Sert a confirmer qu'un vrai killing blow a eu lieu
local TOTAL_KB_ACHIEVEMENT_ID = 1487
local previousKillingBlows = 0
-- Un seul credit par VH du compteur Blizzard, sans cumul avec les coups fatals.
local previousSessionHonorableKills = nil
local honorableKillCounterSource = nil
-- Reference relue (login, sortie d'instance) pas encore confirmee par un VH credite.
local honorableKillBaselineUnconfirmed = false
-- 2.2.2: reference relue a la sortie d'une instance. Le compteur peut encore y valoir sa
-- valeur d'avant le BG (donnees PvP en retard) : le premier saut ne depasse pas
-- RESUME_FIRST_DELTA, et la reference est relue apres RESUME_REREAD tant qu'aucun evenement ne
-- l'a recalee (meme hors front, sans credit).
local honorableKillResumePending = false
local RESUME_FIRST_DELTA = 3
local RESUME_REREAD = { 3, 10 }

-- Tracking du dernier ennemi vu (nameplate) pour attribuer les morts
local lastEnemyTarget = { name = nil, guid = nil, time = 0 }

-- ============================================================
-- Anti-farming : paires (attaquant, victime) trop frequentes
-- Supprime les stats uniquement - aucun impact sur la mecanique de jeu.
-- ============================================================
local farmKillPairs    = {}   -- [key] = anneau borne des derniers kills (GetTime)
local farmKillWarned   = {}   -- [key] = true : avertissement deja affiche cette session
local FARM_KILL_WINDOW     = 300   -- fenetre 5 minutes
local FARM_KILL_THRESHOLD  = 4     -- les 4 premiers kills sont credites ; le 5e et au-dela = farming
local farmKillLastClean    = 0
local FARM_KILL_CLEAN_INT  = 120
local FARM_KILL_CLEAN_QUOTA = 16
local farmKillCleanupActive = false
local farmKillCleanupNextKey = nil

-- Distribue la purge sur les kills suivants au lieu de balayer/copier toutes les paires
-- sur le premier kill qui franchit l'intervalle.
local function CleanupFarmKillPairs(now)
    if not farmKillCleanupActive then
        if now - farmKillLastClean < FARM_KILL_CLEAN_INT then return end
        farmKillCleanupActive = true
        farmKillCleanupNextKey = next(farmKillPairs)
    end

    local processed = 0
    while farmKillCleanupNextKey ~= nil and processed < FARM_KILL_CLEAN_QUOTA do
        local key = farmKillCleanupNextKey
        farmKillCleanupNextKey = next(farmKillPairs, key)
        local history = farmKillPairs[key]
        if not history or now - (history.lastSeen or 0) >= FARM_KILL_WINDOW then
            farmKillPairs[key] = nil
            farmKillWarned[key] = nil
        end
        processed = processed + 1
    end

    if farmKillCleanupNextKey == nil then
        farmKillCleanupActive = false
        farmKillLastClean = now
    end
end

-- Enregistre le kill dans la table de suivi, retourne true si la paire depasse le seuil.
-- attackerName / victimName : noms complets (Nom-Royaume) ou courts.
local function RecordAndCheckKillFarm(attackerName, victimName)
    if not attackerName or not victimName
       or attackerName == "?" or victimName == "?" then
        return false
    end
    -- Cle normalisee : sans suffixe -Royaume pour matcher "Troma" == "Troma-Defias"
    local aKey = (attackerName:match("^(.-)%-") or attackerName):lower()
    local vKey = (victimName:match("^(.-)%-")  or victimName):lower()
    if aKey == vKey then return false end  -- ne jamais se compter soi-meme
    local key = aKey .. "|" .. vKey

    local now = GetTime()
    CleanupFarmKillPairs(now)

    -- Les quatre derniers timestamps suffisent pour savoir si le kill courant est
    -- le cinquieme dans la fenetre. L'anneau est mute en place, sans copie recente.
    local history = farmKillPairs[key]
    if not history then
        history = { first = 1, count = 0, lastSeen = now }
        farmKillPairs[key] = history
    end

    local first = history.first or 1
    local count = history.count or 0
    while count > 0 do
        local oldest = history[first]
        if oldest and now - oldest < FARM_KILL_WINDOW then break end
        history[first] = nil
        first = (first % FARM_KILL_THRESHOLD) + 1
        count = count - 1
    end

    local isFarming = count >= FARM_KILL_THRESHOLD
    if isFarming then
        history[first] = now
        first = (first % FARM_KILL_THRESHOLD) + 1
    else
        local slot = ((first + count - 1) % FARM_KILL_THRESHOLD) + 1
        history[slot] = now
        count = count + 1
    end
    history.first = first
    history.count = count
    history.lastSeen = now

    if isFarming then
        if not farmKillWarned[key] then
            farmKillWarned[key] = true
            local fmt = (Overlord.L and Overlord.L.FARM_KILL_DETECTED)
                or "Kill farming suppressed: %s → %s (%d+ kills in 5 min, stats not counted)."
            Overlord:PrintNotification(string.format("|cFFFFD100[Overlord]|r " .. fmt, attackerName, victimName, FARM_KILL_THRESHOLD + 1))
        end
        return true
    end
    return false
end

-- Mode debug : affiche chaque etape de detection dans le chat
local debugKillMode = false
local debugKillExpiry = 0

local function dbg(...)
    if debugKillMode and GetTime() < debugKillExpiry then
        print("|cFF9D9D9D[Debug]|r", ...)
    end
end

-- Purge periodique du cache GUID -> playerInfo (evite croissance infinie)
local GUID_CACHE_EXPIRY = 3600  -- 1 heure
local lastGuidCacheCleanup = 0
local GUID_CACHE_CLEANUP_INT = 300  -- 5 minutes
local GUID_CACHE_CLEANUP_QUOTA = 16
local guidCacheCleanupActive = false
local guidCacheCleanupNextKey = nil
-- Bounds: past GUID_CACHE_SOFT_MAX players (a crowded hour) the sweep runs without
-- waiting and keeps 15 minutes only; past GUID_CACHE_HARD_MAX the cache starts again.
local GUID_CACHE_SOFT_MAX, GUID_CACHE_HARD_MAX, GUID_CACHE_PRESSURE_EXPIRY = 1024, 4096, 900
local guidCacheSize = 0

local function CleanupGuidPlayerInfoCache()
    local now = GetTime()
    local pressed = guidCacheSize > GUID_CACHE_SOFT_MAX
    if not guidCacheCleanupActive then
        if not pressed and now - lastGuidCacheCleanup < GUID_CACHE_CLEANUP_INT then return end
        guidCacheCleanupActive = true
        guidCacheCleanupNextKey = next(guidPlayerInfoCache)
    end

    local expiry = pressed and GUID_CACHE_PRESSURE_EXPIRY or GUID_CACHE_EXPIRY
    local processed = 0
    while guidCacheCleanupNextKey ~= nil and processed < GUID_CACHE_CLEANUP_QUOTA do
        local guid = guidCacheCleanupNextKey
        guidCacheCleanupNextKey = next(guidPlayerInfoCache, guid)
        local info = guidPlayerInfoCache[guid]
        if now - (info.time or 0) > expiry then
            guidPlayerInfoCache[guid] = nil
            guidCacheSize = guidCacheSize - 1
        end
        processed = processed + 1
    end

    if guidCacheCleanupNextKey == nil then
        guidCacheCleanupActive = false
        lastGuidCacheCleanup = now
    end
end

-- Cache le GUID d'un joueur ennemi avec ses metadonnees visibles.
-- Met a jour en place pour eviter une table neuve a chaque changement de cible.
local function CacheEnemyPlayerInfo(guid, name, class, race, raceSex)
    if not guid or not name or name == "?" then return end
    CleanupGuidPlayerInfoCache()
    local info = guidPlayerInfoCache[guid]
    if not info then
        if guidCacheSize >= GUID_CACHE_HARD_MAX then
            guidPlayerInfoCache, guidCacheSize = {}, 0
            guidCacheCleanupActive, guidCacheCleanupNextKey = false, nil
        end
        info = {}
        guidPlayerInfoCache[guid] = info
        guidCacheSize = guidCacheSize + 1
    end
    info.name = name
    if class and class ~= "" then info.class = class end
    if race and race ~= "" then info.race = race end
    if raceSex == 2 or raceSex == 3 then info.raceSex = raceSex end
    info.class = info.class or ""
    info.race = info.race or ""
    info.raceSex = info.raceSex or 0
    info.time = GetTime()
end

-- Total killing blows (achievement 1487, its criterion's quantity). 2.5.3: read with
-- GetAchievementCriteriaInfo; C_AchievementInfo.GetCriteriaInfo does not exist on Forever (checked
-- in game 2026-11-15: it answered "non", the global gave 2133), so this read always gave 0 and a
-- PARTY_KILL with a hidden attacker was never ours.
local function GetKillingBlows()
    if type(GetAchievementCriteriaInfo) ~= "function" then return 0 end
    local ok, _, _, _, quantity = pcall(GetAchievementCriteriaInfo, TOTAL_KB_ACHIEVEMENT_ID, 1)
    if not ok or type(quantity) ~= "number" then return 0 end
    if canaccessvalue and not canaccessvalue(quantity) then return 0 end
    return quantity
end

local function GetSessionHonorableKills()
    -- Le total a vie ne repasse pas a zero chaque jour. Repli journalier pour
    -- les clients beta qui n'exposent pas encore cette API.
    local source = type(GetPVPLifetimeStats) == "function" and "lifetime" or "session"
    local reader = source == "lifetime" and GetPVPLifetimeStats or GetPVPSessionStats
    if type(reader) ~= "function" then return nil end
    local ok, honorableKills = pcall(reader)
    if not ok or type(honorableKills) ~= "number" then return nil end
    if canaccessvalue and not canaccessvalue(honorableKills) then return nil end
    honorableKills = math.floor(honorableKills)
    if honorableKills < 0 or honorableKills >= math.huge or honorableKills ~= honorableKills then return nil end
    return honorableKills, source
end

-- VH du jour (compteur de session Blizzard), nil si indisponible.
local function GetTodayHonorableKills()
    if type(GetPVPSessionStats) ~= "function" then return nil end
    local ok, todayKills = pcall(GetPVPSessionStats)
    if not ok or type(todayKills) ~= "number" then return nil end
    if canaccessvalue and not canaccessvalue(todayKills) then return nil end
    todayKills = math.floor(todayKills)
    if todayKills < 0 or todayKills >= math.huge or todayKills ~= todayKills then return nil end
    return todayKills
end

local function ResetPvpKillReconciliation()
    pendingUnknownLocalKill = nil
    lastUnknownLocalBackupQueuedAt = 0
end

local function RefreshPvpKillBaselines()
    previousSessionHonorableKills, honorableKillCounterSource = GetSessionHonorableKills()
    honorableKillBaselineUnconfirmed = true
    previousKillingBlows = GetKillingBlows()
    ResetPvpKillReconciliation()
end

-- Retente la résolution GUID avant d'abandonner le nom de la victime.
local function ResolvePendingUnknownLocalKill(expectedPending)
    local pending = pendingUnknownLocalKill
    if not pending or pending ~= expectedPending then return end
    if Overlord.InstanceSuspended or (IsInInstance and IsInInstance()) then
        pendingUnknownLocalKill = nil
        return
    end
    local resolvedName
    if pending.victimGUID and UnitNameFromGUID then
        local name = UnitNameFromGUID(pending.victimGUID)
        if name and IsValidPlayerName(name) then resolvedName = name end
    end
    if not resolvedName and pending.victimGUID then
        local cached = guidPlayerInfoCache[pending.victimGUID]
        if cached and cached.name and IsValidPlayerName(cached.name) then
            resolvedName = cached.name
        elseif lastEnemyTarget.guid == pending.victimGUID
            and lastEnemyTarget.name
            and GetTime() - (lastEnemyTarget.time or 0) <= KILL_DEDUP_WINDOW
            and IsValidPlayerName(lastEnemyTarget.name) then
            resolvedName = lastEnemyTarget.name
        end
    end
    if resolvedName or pending.attempts >= UNKNOWN_NAME_RETRY_COUNT then
        pendingUnknownLocalKill = nil
        pending.callback(resolvedName or "?")
        return
    end

    pending.attempts = pending.attempts + 1
    C_Timer.After(UNKNOWN_NAME_RETRY_DELAY, function()
        ResolvePendingUnknownLocalKill(pending)
    end)
end

-- Les backups recents peuvent arriver sans nom de victime. On les differe pour
-- laisser PARTY_KILL ou la resolution du GUID fournir une preuve detaillee.
local function DeferUnknownLocalBackupKill(sourceName, victimGUID, callback)
    local now = GetTime()
    if pendingUnknownLocalKill
        and now - lastUnknownLocalBackupQueuedAt <= UNKNOWN_LOCAL_BACKUP_DEDUP_WINDOW then
        dbg(sourceName .. " backup sans victime ignore: backup deja en attente")
        return true
    end

    lastUnknownLocalBackupQueuedAt = now
    pendingUnknownLocalKill = {
        sourceName = sourceName,
        victimGUID = victimGUID,
        callback = callback,
        queuedAt = now,
        attempts = 0,
    }
    local pending = pendingUnknownLocalKill
    C_Timer.After(UNKNOWN_LOCAL_BACKUP_DELAY, function()
        ResolvePendingUnknownLocalKill(pending)
    end)
    dbg(sourceName .. " backup sans victime differe")
    return true
end

function Overlord.Combat:SetDebugKill(enabled)
    debugKillMode = enabled
    if enabled then
        debugKillExpiry = GetTime() + 60
        -- 2.6.0: the honor gain line is heard only during this window (it only feeds the trace).
        if not Overlord.InstanceSuspended and not (IsInInstance and IsInInstance()) then
            combatFrame:RegisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN")
        end
        local expiry = debugKillExpiry
        if C_Timer and C_Timer.After then
            C_Timer.After(60.5, function()
                if debugKillExpiry == expiry then combatFrame:UnregisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN") end
            end)
        end
        print("|cFFFFD100[Overlord Debug]|r Kill debug ON (60s).")
        print("|cFFFFD100  InActiveFront:|r " .. tostring(Overlord.InActiveFront))
        print("|cFFFFD100  PlayerFaction:|r " .. tostring(Overlord.PlayerFaction))
        print("|cFFFFD100  InstanceSuspended:|r " .. tostring(Overlord.InstanceSuspended))
        local n = 0; for _ in pairs(guidFactionCache) do n = n + 1 end
        print("|cFFFFD100  guidFactionCache size:|r " .. n)
        print("|cFFFFD100  PreviousKB:|r " .. tostring(previousKillingBlows))
        print("|cFFFFD100  LastEnemy:|r " .. tostring(lastEnemyTarget.name))
        print("|cFFFFD100  Events:|r HONOR_GAIN + PARTY_KILL + PVP_KILLS + PLAYER_DEAD")
    else
        combatFrame:UnregisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN")
        print("|cFFFFD100[Overlord Debug]|r Kill debug OFF.")
    end
end

-- 2.9.0: a /reload in the middle of a fight. The addon starts in stages, a few seconds long; the
-- honorable kills made meanwhile were taken for older ones and never counted. The reference is the
-- last value the session before counted from, saved as it ended (Core, PLAYER_LOGOUT), or the
-- counter as the world comes back if that is higher: nothing already counted is counted again.
-- Never on a login: there the counter may still be late, and what it gains would be old kills.
-- Our killing blows likewise: what the game's total gained, plus the blows whose honorable kill had
-- not come yet, never more than the honorable kills found again.
Overlord.Combat.RELOAD_SEC = 180
function Overlord.Combat:SaveReloadBaseline()
    if not OverlordDB then return end
    local name = Overlord.Sync and Overlord.Sync:GetPlayerFullName()
    local total = honorableKillCounterSource == "lifetime" and previousSessionHonorableKills
    OverlordDB.reloadKills = name and name ~= "" and total and total > 0
        and { name = name, total = total, at = GetServerTime and GetServerTime() or time(),
            -- (Held in a free-for-all, not counted yet: counted after the /reload.)
            held = self:HeldHonor(),
            blows = math.max(previousKillingBlows, GetKillingBlows()),
            waiting = Overlord.KillingBlows and Overlord.KillingBlows.Waiting and Overlord.KillingBlows:Waiting() or 0 } or nil
end

function Overlord.Combat:NoteReloadBaseline()
    self._reloadBaseline = nil
    local saved = OverlordDB and OverlordDB.reloadKills
    local total = type(saved) == "table" and tonumber(saved.total)
    local age = total and (GetServerTime and GetServerTime() or time()) - (tonumber(saved.at) or 0)
    if not total or total <= 0 or age < 0 or age > self.RELOAD_SEC then return end
    local current, source = GetSessionHonorableKills()
    if source ~= "lifetime" then return end
    self._reloadBaseline = { name = saved.name, total = math.max(total, current or 0) - (tonumber(saved.held) or 0),
        blows = tonumber(saved.blows) or 0, waiting = tonumber(saved.waiting) or 0 }
end

function Overlord.Combat:Initialize()
    local noted = self._reloadBaseline
    self._reloadBaseline = nil
    local atReload = noted and Overlord.Sync and noted.name == Overlord.Sync:GetPlayerFullName() and noted.total or nil
    RefreshPvpKillBaselines()
    local missed = atReload and honorableKillCounterSource == "lifetime" and previousSessionHonorableKills
        and previousSessionHonorableKills - atReload or 0
    -- (The counter comes back late: what it had reached before the /reload stays the reference.)
    if missed < 0 then previousSessionHonorableKills = atReload end
    -- (More than a few seconds can hold: not a reading of this fight, left out.)
    if missed > 0 and missed <= 40 and not Overlord.InstanceSuspended and not (IsInInstance and IsInInstance()) then
        previousSessionHonorableKills = atReload
        -- (Counted once every stage has started, by the same rules as any group of kills.)
        -- (A blow seen since this start is paired by itself: only the total of now is compared.)
        local gained = noted.blows > 0 and math.max(0, previousKillingBlows - noted.blows) or 0
        local blows = math.min(missed, gained + noted.waiting)
        C_Timer.After(5, function()
            if Overlord.InstanceSuspended or (IsInInstance and IsInInstance()) then return end
            Overlord.Combat:OnPVPKillsChanged("player")
            -- (Made in the Gurubashi Arena: its blows count no more than its honorable kills.)
            if Overlord.Combat:InGurubashiArena() then return end
            if blows > 0 and Overlord.KillingBlows and Overlord.KillingBlows.CreditOwn then
                -- (Never above our honorable kills: after those a free-for-all holds.)
                if Overlord.Combat:HeldHonor() == 0 then return Overlord.KillingBlows:CreditOwn(blows) end
                C_Timer.After(Overlord.Combat.OWN_SIDE_HOLD + 0.1, function()
                    if not Overlord.InstanceSuspended then Overlord.KillingBlows:CreditOwn(blows) end
                end)
            end
        end)
    end
    combatFrame:SetScript("OnEvent", function(_, event, ...)
        -- SuspendForInstance pose ce flag avant les callbacks modules pendant le
        -- login. Bloquer aussi un event deja en file dans cette courte fenetre.
        if Overlord.InstanceSuspended or (IsInInstance and IsInInstance()) then return end
        if event == "GROUP_ROSTER_UPDATE" then
            Overlord.Combat:RequestGUIDCacheRefresh()
        elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
            Overlord.Combat:OnHonorGain(...)
        elseif event == "PARTY_KILL" then
            Overlord.Combat:OnPartyKillEvent(...)
        elseif event == "PLAYER_PVP_KILLS_CHANGED" then
            Overlord.Combat:OnPVPKillsChanged(...)
        elseif event == "PLAYER_DEAD" then
            Overlord.Combat:OnPlayerDead()
        elseif event == "UNIT_TARGET" then
            Overlord.Combat:OnUnitTarget(...)
        end
    end)

    if not Overlord.InstanceSuspended and not (IsInInstance and IsInInstance()) then
        combatFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
        -- Le chat reste diagnostique : en raid son nom de victime n'identifie pas le tueur.
        -- (2.6.0: CHAT_MSG_COMBAT_HONOR_GAIN is registered only during /debugkill: SetDebugKill.)
        -- Les VH sont comptees uniquement par PVP_KILLS_CHANGED, tous roles compris.
        combatFrame:RegisterEvent("PARTY_KILL")
        combatFrame:RegisterEvent("PLAYER_PVP_KILLS_CHANGED")
        -- Detection de nos morts : attribue le kill a l'ennemi cible/proche
        combatFrame:RegisterEvent("PLAYER_DEAD")
        -- Tracking du dernier ennemi cible (RegisterUnitEvent filtre cote C++ :
        -- ne fire que quand NOTRE cible change, pas les 200 unites en 100v100)
        combatFrame:RegisterUnitEvent("UNIT_TARGET", "player")
    end

    C_Timer.After(1, function()
        if previousSessionHonorableKills == nil then
            RefreshPvpKillBaselines()
        end
        dbg("KB initial:", previousKillingBlows)
    end)

    self:RefreshGUIDCache()
end

-- Une conversion/invitation de raid emet plusieurs GROUP_ROSTER_UPDATE dans la
-- meme rafale. Ne reconstruire les trois index GUID qu'apres stabilisation.
-- Trailing debounce, 0.2 s after the LAST event as before, but one pending timer per
-- burst instead of a timer and a closure per event: a timer armed for an older event
-- re-arms itself for the time left since the latest one.
local ROSTER_REFRESH_DEBOUNCE = 0.2

local function RunGUIDCacheRefresh()
    rosterRefreshTimer = nil
    if Overlord.InstanceSuspended or (IsInInstance and IsInInstance()) then return end
    if rosterRefreshLastEventAt > rosterRefreshArmedEventAt then
        rosterRefreshArmedEventAt = rosterRefreshLastEventAt
        local remaining = rosterRefreshLastEventAt + ROSTER_REFRESH_DEBOUNCE - GetTime()
        if remaining > 0.01 then
            rosterRefreshTimer = C_Timer.NewTimer(remaining, RunGUIDCacheRefresh)
            return
        end
    end
    if Overlord.Combat then Overlord.Combat:RefreshGUIDCache() end
end

function Overlord.Combat:RequestGUIDCacheRefresh()
    rosterRefreshLastEventAt = GetTime()
    if rosterRefreshTimer then return end
    rosterRefreshArmedEventAt = rosterRefreshLastEventAt
    rosterRefreshTimer = C_Timer.NewTimer(ROSTER_REFRESH_DEBOUNCE, RunGUIDCacheRefresh)
end

-- 2.5.3: the group's unit tokens, made once ("raid" .. i built up to 40 strings per roster
-- refresh and per lookup).
Overlord.Combat.GROUP_UNITS = { raid = {}, party = {} }
for i = 1, 40 do Overlord.Combat.GROUP_UNITS.raid[i] = "raid" .. i end
for i = 1, 4 do Overlord.Combat.GROUP_UNITS.party[i] = "party" .. i end

-- Reconstruit le cache GUID -> faction/classe/guilde/nom du raid/groupe
function Overlord.Combat:RefreshGUIDCache()
    wipe(guidFactionCache)
    wipe(guidAllyClassCache)
    wipe(guidAllyGuildCache)
    local allyNames = self._guidAllyNameCache
    if allyNames then wipe(allyNames) else allyNames = {}; self._guidAllyNameCache = allyNames end
    local guid = UnitGUID("player")
    if guid then
        guidFactionCache[guid] = UnitFactionGroup("player")
        local _, cls = UnitClass("player")
        if cls then guidAllyClassCache[guid] = cls end
        if Overlord.SafeGetGuildInfo then
            local guild = Overlord:SafeGetGuildInfo("player")
            if guild and guild ~= "" then guidAllyGuildCache[guid] = guild end
        end
        if Overlord.SafeGetUnitName then
            local pname = Overlord:SafeGetUnitName("player", true)
            if pname and IsValidPlayerName(pname) then allyNames[guid] = pname end
        end
    end

    local prefix, count
    if IsInRaid() then prefix, count = "raid", 40
    elseif IsInGroup() then prefix, count = "party", 4
    else return end

    local units = self.GROUP_UNITS[prefix]
    for i = 1, count do
        local unit = units[i]
        if UnitExists(unit) then
            local g = UnitGUID(unit)
            -- 2.9.1 : un GUID secret (connexion dans une instance de groupe) ne sert jamais de cle.
            if (not canaccessvalue or canaccessvalue(g)) and g then
                guidFactionCache[g] = UnitFactionGroup(unit)
                local _, cls = UnitClass(unit)
                if cls then guidAllyClassCache[g] = cls end
                if Overlord.SafeGetGuildInfo then
                    local guild = Overlord:SafeGetGuildInfo(unit)
                    if guild and guild ~= "" then guidAllyGuildCache[g] = guild end
                end
                if Overlord.SafeGetUnitName then
                    local uname = Overlord:SafeGetUnitName(unit, true)
                    -- (Only a resolved name: an "Unknown" kept here would hide the name read at the kill.)
                    if uname and IsValidPlayerName(uname) then allyNames[g] = uname end
                end
            end
        end
    end
end

-- Verifie si le GUID est accessible (pas un Secret Value opaque)
local function SafeGUID(guid)
    if not guid then return nil end
    if canaccessvalue and not canaccessvalue(guid) then return nil end
    return guid
end

local function SafeHonorMessage(message)
    if not message then return nil end
    if canaccessvalue and not canaccessvalue(message) then return nil end
    if type(message) ~= "string" then return nil end
    if message == "" then return nil end
    return message
end

-- Chaîne exploitable par match/concat : rejette les secret values WoW 12.0
local function SafeAccessibleString(s)
    if not s then return nil end
    if canaccessvalue and not canaccessvalue(s) then return nil end
    if type(s) ~= "string" then return nil end
    return s
end

local function SafeFullUnitName(unit)
    if not unit then return nil end
    local sync = Overlord.Sync
    if sync and sync.CanonicalForeverNameFromUnit then
        return sync:CanonicalForeverNameFromUnit(unit)
    end
    if Overlord.SafeGetUnitName then
        return SafeAccessibleString(Overlord:SafeGetUnitName(unit, true))
    end
    local ok, name = pcall(UnitFullName, unit)
    if not ok then return nil end
    return SafeAccessibleString(name)
end

-- Verifie qu'un nom de joueur est exploitable : non vide, pas le placeholder "Unknown"
-- que WoW retourne quand l'unite n'est pas encore resolue (nameplate non charge,
-- cross-realm non broadcast, etc.). Accepte les formes "Unknown-Royaume".
-- Sans ce filtre, des lignes "Unknown" finissaient dans le classement et etaient
-- propagees par sync aux autres joueurs.
IsValidPlayerName = function(name)
    name = SafeAccessibleString(name)
    if not name then return false end
    if Overlord.Sync and Overlord.Sync.IsValidPlayerName then
        return Overlord.Sync:IsValidPlayerName(name)
    end
    return false
end

-- Expose la validation aux autres modules (Sync.lua l'utilise pour filtrer
-- les payloads reseau qui auraient ete envoyes par un pair pre-correctif).
Overlord.Combat.IsValidPlayerName = function(_, n) return IsValidPlayerName(n) end

-- Compile une GlobalString printf de Blizzard en motif Lua une seule fois. Le
-- premier argument de COMBATLOG_HONORGAIN est toujours la victime, mais certaines
-- locales peuvent reordonner les placeholders avec la notation "%2$s".
local function EscapeLuaPatternLiteral(text)
    return (text:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"))
end

local function CompileHonorGainPattern(formatString)
    formatString = SafeAccessibleString(formatString)
    if not formatString or formatString == "" then return nil end

    local parts, captureArgs = { "^" }, {}
    local cursor, nextSequentialArg = 1, 1
    while cursor <= #formatString do
        local percentAt = formatString:find("%", cursor, true)
        if not percentAt then
            parts[#parts + 1] = EscapeLuaPatternLiteral(formatString:sub(cursor))
            break
        end
        if percentAt > cursor then
            parts[#parts + 1] = EscapeLuaPatternLiteral(formatString:sub(cursor, percentAt - 1))
        end
        if formatString:sub(percentAt + 1, percentAt + 1) == "%" then
            parts[#parts + 1] = "%%"
            cursor = percentAt + 2
        else
            local rest = formatString:sub(percentAt)
            local token = rest:match("^%%%d+%$[-+ #0%d%.%*]*[hlL]?[cdeEfgGiouqsxX]")
                or rest:match("^%%[-+ #0%d%.%*]*[hlL]?[cdeEfgGiouqsxX]")
            if not token then return nil end
            local argumentIndex = tonumber(token:match("^%%(%d+)%$"))
            if not argumentIndex then
                argumentIndex = nextSequentialArg
                nextSequentialArg = nextSequentialArg + 1
            end
            captureArgs[#captureArgs + 1] = argumentIndex
            parts[#parts + 1] = "(.-)"
            cursor = percentAt + #token
        end
    end
    parts[#parts + 1] = "$"

    local victimCapture
    for captureIndex, argumentIndex in ipairs(captureArgs) do
        if argumentIndex == 1 then
            victimCapture = captureIndex
            break
        end
    end
    if not victimCapture or victimCapture > 6 then return nil end
    return table.concat(parts), victimCapture
end

local honorGainPatterns
local function GetHonorGainPatterns()
    if honorGainPatterns then return honorGainPatterns end
    honorGainPatterns = {}
    local function AddFormat(formatString)
        local pattern, victimCapture = CompileHonorGainPattern(formatString)
        if not pattern then return end
        for _, row in ipairs(honorGainPatterns) do
            if row.pattern == pattern then return end
        end
        honorGainPatterns[#honorGainPatterns + 1] = {
            pattern = pattern,
            victimCapture = victimCapture,
        }
    end
    -- Les gains forfaitaires COMBATLOG_HONORAWARD ne sont volontairement pas
    -- compiles : seuls les deux formats Blizzard de victoire honorable comptent.
    AddFormat(_G.COMBATLOG_HONORGAIN)
    AddFormat(_G.COMBATLOG_HONORGAIN_NO_RANK)
    return honorGainPatterns
end

local function NormalizeHonorVictimName(name)
    name = SafeAccessibleString(name)
    if not name or name == "" then return nil end
    -- Les messages peuvent contenir un lien de joueur selon les reglages de chat.
    name = name:match("|Hplayer:([^:|]+)") or name
    name = name:match("^%s*(.-)%s*$") or name
    if name == "" or name:find("[,:%(%)%[%]|]") then return nil end
    if Overlord.Sync and Overlord.Sync.IsValidPlayerName then
        return Overlord.Sync:IsValidPlayerName(name) and name or nil
    end
    return IsValidPlayerName(name) and name or nil
end

local function ExtractHonorVictim(message, playerName2)
    for _, row in ipairs(GetHonorGainPatterns()) do
        local c1, c2, c3, c4, c5, c6 = message:match(row.pattern)
        local candidate = row.victimCapture == 1 and c1
            or row.victimCapture == 2 and c2
            or row.victimCapture == 3 and c3
            or row.victimCapture == 4 and c4
            or row.victimCapture == 5 and c5
            or row.victimCapture == 6 and c6
        candidate = NormalizeHonorVictimName(candidate)
        if candidate then return candidate end
    end

    -- Sur certains clients, Blizzard fournit directement la cible en arg5 du
    -- CHAT_MSG_*. On ne l'accepte que si elle apparait aussi dans le message.
    local target = NormalizeHonorVictimName(playerName2)
    if target then
        local shortTarget = target:match("^([^%-]+)") or target
        if message:find(target, 1, true) or message:find(shortTarget, 1, true) then
            return target
        end
    end
    return nil
end

-- Cle commune aux sources honor, PARTY_KILL et PVP_KILLS_CHANGED.
-- Le nom court permet de relier un message d'honneur sans royaume au GUID
-- enrichi recu quelques instants plus tard.
local function KillNameDedupKey(name)
    if not IsValidPlayerName(name) then return nil end
    local base = name:match("^([^%-]+)") or name
    return "kill:" .. base:lower()
end

-- Also returns the name key it built, so ProcessKill records it without building the
-- same key strings again.
local function WasKillRecentlyProcessed(victimGUID, victimName, now)
    if victimGUID then
        local guidAt = recentlyProcessedKills[victimGUID]
        if guidAt and now - guidAt <= KILL_DEDUP_WINDOW then return true end
    end
    local nameKey = KillNameDedupKey(victimName)
    local nameAt = nameKey and recentlyProcessedKills[nameKey]
    return nameAt ~= nil and now - nameAt <= KILL_DEDUP_WINDOW, nameKey
end

-- originalKey is KillNameDedupKey(victimName), already built by WasKillRecentlyProcessed.
local function RecordProcessKillDedup(victimGUID, enrichedVictimName, originalKey, now)
    if victimGUID then
        recentlyProcessedKills[victimGUID] = now
    end
    -- No enriched name (every kill but our own): its key would be nil anyway.
    local enrichedKey = enrichedVictimName and KillNameDedupKey(enrichedVictimName)
    if enrichedKey then recentlyProcessedKills[enrichedKey] = now end
    if originalKey then recentlyProcessedKills[originalKey] = now end
end

-- CHAT_MSG_COMBAT_HONOR_GAIN est diffuse a tous les membres eligibles proches.
-- Meme son nom de victime ne peut pas etre correle de facon sure a notre KB pendant
-- une rafale de raid : ce handler reste donc strictement diagnostique.
function Overlord.Combat:OnHonorGain(message, _, _, _, playerName2)
    -- Ce canal n'est qu'un outil /debugkill : hors de sa fenetre, ne toucher ni
    -- aux strings securisees ni aux motifs localises de chaque HK de raid.
    if not debugKillMode or GetTime() >= debugKillExpiry then return end
    local safeMessage = SafeHonorMessage(message)
    if not safeMessage then return end
    local victimName = ExtractHonorVictim(safeMessage, playerName2)
    if not victimName then
        -- CHAT_MSG_COMBAT_HONOR_GAIN couvre aussi des gains d'honneur forfaitaires.
        -- Ils n'ont pas de victime et ne doivent jamais alimenter le classement.
        dbg("HONOR_GAIN sans victoire honorable exploitable, ignore")
        return
    end

    dbg("HONOR_GAIN:", safeMessage)
    dbg("  victime observee sans attribution locale:", victimName)
end

-- A victim of our own side, in a free-for-all (the Gurubashi pit): no honorable kill for Overlord,
-- whatever the game's counter says of it. The counter names nobody, so the group's blows tell: one on
-- our side takes away the counter's next rise, within OWN_SIDE_SEC, unless a blow on an enemy explains
-- that rise. There a rise waits OWN_SIDE_HOLD before it counts, the time for a blow told after it to
-- arrive. Outside a free-for-all nothing of this runs: every rise counts at once.
Overlord.Combat.OWN_SIDE_SEC = 3
Overlord.Combat.ENEMY_BLOW_SEC = 6
Overlord.Combat.OWN_SIDE_HOLD = 1.5
local SIDE_BLOWS_MAX = 80
local RACE_SIDE = {
    Human = "Alliance", Dwarf = "Alliance", NightElf = "Alliance", Gnome = "Alliance",
    Orc = "Horde", Scourge = "Horde", Undead = "Horde", Tauren = "Horde", Troll = "Horde",
}
local sideBlows = { own = {}, enemy = {} }
local heldHonor = nil

local function InFreeForAll()
    if not UnitIsPVPFreeForAll then return false end
    local ok, flagged = pcall(UnitIsPVPFreeForAll, "player")
    if canaccessvalue and not canaccessvalue(flagged) then return false end
    return ok and flagged == true
end

-- "own" only when the game says so; else "enemy" (a hidden name, a Skyborne out of sight: they play
-- on both sides), so that the kill counts as before. Nil: not a player.
local function VictimSide(guid)
    if not guid then return "enemy" end
    if type(guid) ~= "string" or not guid:match("^Player%-") then return nil end
    local side
    if GetPlayerInfoByGUID then
        local ok, _, _, _, race = pcall(GetPlayerInfoByGUID, guid)
        side = ok and RACE_SIDE[SafeAccessibleString(race) or ""] or nil
    end
    if not side and UnitTokenFromGUID then
        local ok, unit = pcall(UnitTokenFromGUID, guid)
        if ok and unit then side = SafeAccessibleString(UnitFactionGroup(unit)) end
    end
    return side ~= nil and side == Overlord.PlayerFaction and "own" or "enemy"
end

local function PruneBlows(queue, before)
    while queue[1] and queue[1] < before do table.remove(queue, 1) end
end

local function NoteSideBlow(side, at)
    local queue = sideBlows[side]
    PruneBlows(queue, at - Overlord.Combat.ENEMY_BLOW_SEC)
    if #queue >= SIDE_BLOWS_MAX then table.remove(queue, 1) end
    queue[#queue + 1] = at
end

-- How many of these honorable kills, risen at `at`, are kills of our own side. used: the blows that
-- explain them explain nothing else.
local function OwnSideKills(count, at, used)
    local own, enemy = sideBlows.own, sideBlows.enemy
    PruneBlows(own, at - Overlord.Combat.OWN_SIDE_SEC)
    PruneBlows(enemy, at - Overlord.Combat.ENEMY_BLOW_SEC)
    local foes = math.min(count, #enemy)
    local mates = math.min(count - foes, #own)
    if used then
        for _ = 1, foes do table.remove(enemy, 1) end
        for _ = 1, mates do table.remove(own, 1) end
    end
    return mates
end

-- 3.0.2: a kill made in the Gurubashi Arena counts nowhere, whoever it is: no honorable kill, no
-- killing blow, no bounty. The whole arena, its stands too: by the game's own names of its two places
-- (AreaTable 1741 Gurubashi Arena, 2177 Battle Ring), or the free-for-all of its pit.
function Overlord.Combat:InGurubashiArena()
    local onMap = Overlord.Arena and Overlord.Arena:OnArenaMap() or false
    if onMap and InFreeForAll() then return true end
    if not (GetSubZoneText and C_Map and C_Map.GetAreaInfo) then return false end
    local here = SafeAccessibleString(GetSubZoneText())
    if not here or here == "" then return false end
    return here == C_Map.GetAreaInfo(1741) or onMap and here == C_Map.GetAreaInfo(2177)
end

local function ReleaseHonor(held)
    if heldHonor ~= held then return end
    heldHonor = nil
    local count = held.count - OwnSideKills(held.count, held.at, true)
    dbg("free-for-all: VH", held.count, "comptees", count)
    if count > 0 then Overlord.Combat:CreditHonorableKills(count, held.catchUp, held.at) end
end

-- Honorable kills held now that will count.
function Overlord.Combat:HeldHonor()
    return heldHonor and heldHonor.count - OwnSideKills(heldHonor.count, heldHonor.at) or 0
end

function Overlord.Combat:TakeHonorableKills(count, catchUp)
    if self:InGurubashiArena() then
        -- (The game's own statistic has them: the all-time ranking takes them off, LifetimeBoard. Not
        -- those of a counter catching up: nobody knows where they were made.)
        if OverlordCharDB and not catchUp then OverlordCharDB.arenaHK = (tonumber(OverlordCharDB.arenaHK) or 0) + count end
        dbg("arene de Gurubashi : VH non comptees", count)
    elseif heldHonor then
        heldHonor.count, heldHonor.catchUp = heldHonor.count + count, heldHonor.catchUp or catchUp
    elseif InFreeForAll() then
        local held = { count = count, catchUp = catchUp, at = GetTime() }
        heldHonor = held
        C_Timer.After(self.OWN_SIDE_HOLD, function() ReleaseHonor(held) end)
    else
        self:CreditHonorableKills(count, catchUp)
    end
end

-- PARTY_KILL : backup, fire quand un membre du groupe/raid fait le killing blow.
-- En 12.0 les args peuvent etre (attackerGUID, targetGUID) OU le format legacy (unitTarget).
-- On gere les deux cas pour robustesse.
function Overlord.Combat:OnPartyKillEvent(arg1, arg2)
    local killScoring = IsKillScoringActive()
    -- 2.5.3: the moment of the blow, for its pairing with the honorable kill (KillingBlows),
    -- even when the kill is processed up to 2.75 s later (victim name still unknown).
    local eventAt = GetTime()

    dbg("PARTY_KILL event fired")
    -- (Whoever dealt it, a pet too: PARTY_KILL only tells our group's blows.)
    local inArena = self:InGurubashiArena()
    local side = arg2 ~= nil and not inArena and InFreeForAll() and VictimSide(SafeGUID(arg2)) or nil
    if side then NoteSideBlow(side, eventAt) end

    -- Detection du format : si arg1 ressemble a un GUID ("Player-xxx"), nouveau format
    -- Sinon c'est un unit token ("target", "nameplate3") ou nil = ancien format
    -- WoW 12.0.5 : arg1/arg2 peuvent etre des secret values - pas de :match() avant canaccessvalue
    local safeArg1 = SafeAccessibleString(arg1)
    local isGUIDFormat = false
    if safeArg1 then
        isGUIDFormat = safeArg1:match("^Player%-") ~= nil
    elseif arg1 and type(arg1) == "string" and canaccessvalue and not canaccessvalue(arg1) then
        -- GUID opaque (secret value) : format 12.0, pas de match possible
        isGUIDFormat = true
    end
    local safeAttacker, safeTarget

    if isGUIDFormat then
        safeAttacker = SafeGUID(arg1)
        safeTarget = SafeGUID(arg2)
        if debugKillMode then
            dbg("  Format GUID: attacker=", tostring(safeAttacker or "[secret]"),
                "target=", tostring(safeTarget or "[secret]"))
        end
    else
        -- Format legacy : arg1 = unitTarget (token de l'ennemi tue), pas de GUID
        -- Le tueur est forcement quelqu'un de notre groupe (c'est la semantique de PARTY_KILL)
        if debugKillMode then
            dbg("  Format legacy/unit: arg1=", tostring(safeArg1 or arg1))
        end
    end

    local playerGUID = UnitGUID("player")
    local isOurKill = false
    local killerName = nil
    local victimName = "?"

    local visibleOwnBlow = false
    if isGUIDFormat then
        if safeAttacker then
            if safeAttacker == playerGUID then
                isOurKill = true
                visibleOwnBlow = true
                killerName = Overlord:SafeUnitName("player") or "?"
            elseif guidFactionCache[safeAttacker] then
                isOurKill = true
                killerName = (self._guidAllyNameCache and self._guidAllyNameCache[safeAttacker])
                    or self:FindGroupMemberName(safeAttacker)
            end
        else
            -- Pas de GUID attaquant : verifier via KB (API achievement)
            -- (2.5.3, usual audit: a counter read 0 before, now and then, is no baseline yet:
            -- taken as one, never as a kill of ours.)
            local killingBlows = GetKillingBlows()
            local kbIncreased = previousKillingBlows > 0 and killingBlows > previousKillingBlows
            if previousKillingBlows <= 0 then previousKillingBlows = killingBlows end
            if kbIncreased then
                previousKillingBlows = killingBlows
                isOurKill = true
                killerName = Overlord:SafeUnitName("player") or "?"
                safeAttacker = playerGUID
            end
        end
        if safeTarget then
            if not safeTarget:match("^Player%-") then
                dbg("  target pas Player-*, ignore")
                return
            end
            -- 2.5.3 (usual audit): our own blow seen with our GUID moves the counter's
            -- reference too, by at least this blow (the counter may trail the event). Left
            -- behind, a later blow of a mate with a hidden attacker read our rise as his.
            if visibleOwnBlow and previousKillingBlows > 0 then
                previousKillingBlows = math.max(previousKillingBlows + 1, GetKillingBlows())
            end
            if UnitNameFromGUID then
                local n = UnitNameFromGUID(safeTarget)
                -- Rejette le placeholder "Unknown" que l'API renvoie quand le
                -- joueur cross-realm n'est pas encore resolu cote client.
                if n and IsValidPlayerName(n) then
                    victimName = n
                else
                    victimName = "?"
                end
            end
        end
    else
        -- Format legacy : PARTY_KILL sans GUID explicite.
        local killingBlows = GetKillingBlows()
        local kbIncreased = previousKillingBlows > 0 and killingBlows > previousKillingBlows
        if previousKillingBlows <= 0 or kbIncreased then previousKillingBlows = killingBlows end
        if kbIncreased then
            isOurKill = true
            killerName = Overlord:SafeUnitName("player") or "?"
            safeAttacker = playerGUID
        else
            dbg("  format legacy sans KB pour nous, skip (evite faux crediter le joueur local)")
            return
        end
        -- Essaie d'extraire le nom de la victime depuis le unit token
        -- WoW 12.0.5 : SafeGetUnitName gere les secret values ; pas de UnitExists sur arg1 opaque
        if safeArg1 and UnitExists(safeArg1) and UnitIsPlayer(safeArg1) then
            local n = Overlord:SafeGetUnitName(safeArg1, false)
            victimName = (n and IsValidPlayerName(n)) and n or "?"
            safeTarget = UnitGUID(safeArg1)
            -- Cache les infos visibles de la victime pour enrichir le leaderboard.
            local _, victimClass = UnitClass(safeArg1)
            local _, victimRace = UnitRace(safeArg1)
            local victimSex = UnitSex(safeArg1) or 0
            if safeTarget and victimName ~= "?" and victimClass then
                CacheEnemyPlayerInfo(safeTarget, victimName, victimClass, victimRace, victimSex)
            end
        end
        -- 3.0.0: a blow of our own pet (its GUID comes first) names its victim too.
        local foe = SafeAccessibleString(arg2)
        if safeArg1 and foe and foe:match("^Player%-") and SafeGUID(UnitGUID("pet")) == safeArg1 then
            safeTarget = foe
            local n = UnitNameFromGUID and UnitNameFromGUID(foe)
            if n and IsValidPlayerName(n) then victimName = n end
        end
    end

    -- (A victim of our own side, in a free-for-all, or anybody in the Gurubashi Arena: no killing blow,
    -- no bounty, nothing of a war.)
    if side == "own" or inArena then
        dbg("  victime de notre faction, ou arene de Gurubashi : ignoree")
        return
    end

    -- The kills of the open front push it (FrontPush.lua): counted at the blow itself, a mate's too
    -- (one victim counts three times at most in ten minutes for a whole group).
    if safeTarget and safeAttacker and Overlord.FrontPush and not InFreeForAll() then
        pcall(Overlord.FrontPush.NoteBlow, Overlord.FrontPush, safeTarget, safeAttacker == playerGUID, eventAt)
    end

    dbg("  isOurKill:", tostring(isOurKill), "killerName:", tostring(killerName))

    if not isOurKill then return end

    -- WoW 12.0.5 : SafeUnitName gere les secret values
    local localName = Overlord:SafeUnitName("player")
    if not killerName and not localName then return end
    local finalKillerGUID = safeAttacker or playerGUID
    local finalKillerName = killerName or localName
    if victimName == "?" and finalKillerGUID and playerGUID and finalKillerGUID == playerGUID then
        if DeferUnknownLocalBackupKill("PARTY_KILL", safeTarget, function(resolvedVictimName)
            self:ProcessKill(finalKillerGUID, finalKillerName, safeTarget, resolvedVictimName, not killScoring, eventAt)
        end) then
            return
        end
    end
    self:ProcessKill(safeAttacker or playerGUID, killerName or localName,
                     safeTarget, victimName, not killScoring, eventAt)
end

-- Une augmentation du compteur VH officiel vaut exactement autant de credits.
-- Aucun bonus x2 ni credit de coup fatal ne modifie ce total. riseAt : heure de la hausse, si elle a attendu.
function Overlord.Combat:CreditHonorableKills(count, catchUp, riseAt)
    count = math.floor(tonumber(count) or 0)
    if count <= 0
        or not IsKillScoringActive() or not Overlord.Leaderboard then return 0 end

    local playerFullName = Overlord.Sync and Overlord.Sync:GetPlayerFullName() or ""
    if not playerFullName or playerFullName == "" then return 0 end

    local totalKills = Overlord.Leaderboard:RegisterKill(playerFullName)
    if totalKills <= 0 then return 0 end
    if count > 1 then
        totalKills = Overlord.Leaderboard:AddKills(playerFullName, count - 1, false)
    end
    -- Les deux fronts ouverts conservent le bonus de ressources, sans multiplier les VH.
    if Overlord.Fronts and Overlord.Fronts.IsFeaturedFrontActive
        and Overlord.Fronts:IsFeaturedFrontActive()
        and Overlord.Ressources and Overlord.Ressources.AddGold then
        Overlord.Ressources:AddGold(count)
    end
    if Overlord.Leaderboard.UpdateLocalPlayerGuild then
        Overlord.Leaderboard:UpdateLocalPlayerGuild()
    end

    -- 2.12.0: our count on the open fronts, before the total that carries it leaves. (Never a
    -- counter catching up: nobody knows where those kills were made.)
    if Overlord.KillBar and not catchUp then pcall(Overlord.KillBar.NoteOwn, Overlord.KillBar, count) end
    local currentZone = Overlord.Zones and Overlord.Zones:GetCurrentPlayerZone()
    if Overlord.Sync and Overlord.Sync.BroadcastKill then
        Overlord.Sync:BroadcastKill(currentZone and currentZone.id or "", totalKills, true)
    end
    -- 2.5.2: a killing blow of ours waiting for its honorable kill (KillingBlows). Never with
    -- a counter catching up (the first jump after login, after an instance): those honorable
    -- kills are minutes old, any blow of ours now has nothing to do with them.
    if Overlord.KillingBlows and not catchUp then Overlord.KillingBlows:NoteOwnHonorable(count, riseAt) end
    -- 2.11.0: the recap of the battle under way (local, nothing sent), under the same rule.
    if Overlord.BattleReport and not catchUp then pcall(Overlord.BattleReport.NoteHonor, Overlord.BattleReport, count) end
    -- 3.0.0: our part in the front or the siege of the moment (local too).
    if Overlord.CampaignLog and not catchUp then pcall(Overlord.CampaignLog.NoteHonor, Overlord.CampaignLog, count) end
    -- Ligne de chat par VH : desactivee par defaut depuis 1.7.3 (Blizzard l'annonce
    -- deja, le total est dans le classement) ; option "Ligne de chat a chaque VH".
    local cfg = OverlordDB and OverlordDB.config
    if cfg and cfg.killChatLine == true then
        local L = Overlord.L
        local fmt = L and L.HONORABLE_KILLS_CONFIRM or "+%d honorable kills: Total: %d"
        Overlord:PrintNotification(string.format("|cFF00FF00[Overlord]|r " .. fmt, count, totalKills))
    end
    return totalKills
end

-- PLAYER_PVP_KILLS_CHANGED peut etre repete ou regrouper plusieurs VH.
-- Lire le delta officiel une seule fois ; le payload ne designe pas une victime.
function Overlord.Combat:OnPVPKillsChanged(unitTarget)
    local current, source = GetSessionHonorableKills()
    if current == nil then return end -- panne transitoire : conserver la reference
    local previous = previousSessionHonorableKills
    if source == "lifetime" and source == honorableKillCounterSource
        and previous and current < previous then return end
    previousSessionHonorableKills = current
    local previousSource = honorableKillCounterSource
    honorableKillCounterSource = source
    -- (Tout evenement recale la reference : la garde de reprise est consommee ici, meme hors
    -- front, sinon un premier groupe de VH plus tard dans un front etait jete sans credit.)
    -- (2.2.2: the guard covers the stale minutes after an instance only, 120 s at most.)
    local resumePending = honorableKillResumePending
        and GetTime() - (tonumber(Overlord.Combat._resumeAt) or 0) < 120
    honorableKillResumePending = false
    if not IsKillScoringActive() or previous == nil or previousSource ~= source then return end
    local delta = current - previous
    -- (A first jump after a reload of the baseline: honorable kills older than this event.)
    -- 2.5.3: a +1 on a read baseline is the kill just made (the first one after every login or
    -- /reload never paired with its killing blow); a larger first jump stays a catch-up.
    local catchUp = resumePending
        or (source == "lifetime" and (previous == 0
            or (honorableKillBaselineUnconfirmed and delta > 1))) or nil
    -- Le compteur "session" est journalier : un reset/recul rebase sans retirer
    -- les VH hebdomadaires ni importer des kills d'une ancienne session.
    if delta <= 0 then return end
    if resumePending then
        if delta > RESUME_FIRST_DELTA then
            dbg("PLAYER_PVP_KILLS_CHANGED: reference perimee apres l'instance, recalage sans credit", delta)
            return
        end
    end
    -- Au login, le compteur a vie peut valoir 0 (ou une valeur perimee) avant l'arrivee des
    -- donnees PvP : cette reference ferait crediter tout l'historique d'un coup (2026-09-29 :
    -- 3434 VH de la semaine passee + 50 du jour). Le premier saut apres une relecture ne peut
    -- pas depasser les VH du jour (+ marge de decalage entre les deux compteurs) : au-dela,
    -- recalage sans credit. Sans compteur du jour : 1 depuis une reference 0, sinon un
    -- plafond large qu'aucun evenement Blizzard groupe n'atteint.
    if source == "lifetime" and (honorableKillBaselineUnconfirmed or previous == 0) then
        local today = GetTodayHonorableKills()
        local limit = today and (today + 10) or (previous == 0 and 1 or 50)
        -- La valeur lue ici vient des donnees PvP chargees : elle confirme la reference.
        honorableKillBaselineUnconfirmed = false
        if limit and delta > limit then
            dbg("PLAYER_PVP_KILLS_CHANGED: reference a vie tardive, recalage sans credit", delta)
            return
        end
    end
    dbg("PLAYER_PVP_KILLS_CHANGED: VH Blizzard +", delta)
    self:TakeHonorableKills(delta, catchUp)
end

-- Cherche le nom d'un membre du groupe par son GUID
-- WoW 12.0.5 : SafeGetUnitName gere les secret values
function Overlord.Combat:FindGroupMemberName(guid)
    local prefix, count
    if IsInRaid() then prefix, count = "raid", 40
    elseif IsInGroup() then prefix, count = "party", 4
    else return nil end
    local units = self.GROUP_UNITS[prefix]
    for i = 1, count do
        local unit = units[i]
        if UnitExists(unit) and UnitGUID(unit) == guid then
            return Overlord:SafeGetUnitName(unit, true)
        end
    end
    return nil
end

-- Nom complet Forever (Prenom Nom) de la victime, pour l'activite locale.
local function ResolveVictimName(victimGUID, victimName)
    local canonicalVictimName = Overlord.Sync and Overlord.Sync.CanonicalForeverName
        and Overlord.Sync:CanonicalForeverName(victimName) or nil
    if victimGUID then
        local cachedVictim = guidPlayerInfoCache[victimGUID]
        local cachedName = cachedVictim and SafeAccessibleString(cachedVictim.name)
        local cachedCanon = cachedName and Overlord.Sync and Overlord.Sync.CanonicalForeverName
            and Overlord.Sync:CanonicalForeverName(cachedName) or nil
        if cachedCanon then
            canonicalVictimName = cachedCanon
        elseif UnitNameFromGUID then
            local okName, resolvedName = pcall(UnitNameFromGUID, victimGUID)
            resolvedName = okName and SafeAccessibleString(resolvedName) or nil
            local resolvedCanon = resolvedName and Overlord.Sync and Overlord.Sync.CanonicalForeverName
                and Overlord.Sync:CanonicalForeverName(resolvedName) or nil
            if resolvedCanon then
                canonicalVictimName = resolvedCanon
            end
        end
    end
    return canonicalVictimName
end

-- Applique les effets qui profitent d'un second événement plus précis sans
-- recréditer le classement. Un PARTY_KILL peut notamment apporter le royaume
-- absent du message d'honneur initial.
local function ApplyLocalKillEvidence(killerGUID, playerGUID, victimGUID, victimName)
    if not killerGUID or not playerGUID or killerGUID ~= playerGUID then return nil, nil end
    local playerFullName = Overlord.Sync and Overlord.Sync:GetPlayerFullName() or ""
    if not playerFullName or playerFullName == "" then
        dbg("ProcessKill: nom du joueur local indisponible, skip")
        return nil, nil
    end
    local enrichedVictimName = ResolveVictimName(victimGUID, victimName)
    return playerFullName, enrichedVictimName
end

-- Une preuve de coup fatal sert a l'activite locale.
-- Elle ne cree aucun point de classement : seule la VH Blizzard le fait.
-- eventAt (2.5.3): GetTime() of the PARTY_KILL behind this call (the blow's own moment).
function Overlord.Combat:ProcessKill(killerGUID, killerName, victimGUID, victimName, proofOnly, eventAt)
    local now = GetTime()
    local recentlyProcessed, originalKey = WasKillRecentlyProcessed(victimGUID, victimName, now)
    if recentlyProcessed then return false end
    CleanupRecentlyProcessedKills(now)
    CleanupGuidPlayerInfoCache()
    -- Cache les metadonnees victime via nameplate/target (apres dedup pour ne scanner qu'une fois).
    if victimGUID and victimName and victimName ~= "?" then
        if not guidPlayerInfoCache[victimGUID] then
            local victimClass, victimRace, victimSex = nil, nil, 0
            -- (local : sans lui, les lignes ci-dessous ecrivaient la variable globale _.)
            local _
            if UnitGUID("target") == victimGUID then
                _, victimClass = UnitClass("target")
                _, victimRace = UnitRace("target")
                victimSex = UnitSex("target") or 0
            end
            if not victimClass then
                for i = 1, 40 do
                    local unit = NAMEPLATE_UNIT_TOKENS[i]
                    -- Boolean checks first: empty slots and NPC plates never build a GUID string.
                    if UnitExists(unit) and UnitIsPlayer(unit) and UnitGUID(unit) == victimGUID then
                        _, victimClass = UnitClass(unit)
                        _, victimRace = UnitRace(unit)
                        victimSex = UnitSex(unit) or 0
                        break
                    end
                end
            end
            CacheEnemyPlayerInfo(victimGUID, victimName, victimClass, victimRace, victimSex)
        end
    end

    local playerGUID = UnitGUID("player")
    local playerFullName, enrichedVictimName =
        ApplyLocalKillEvidence(killerGUID, playerGUID, victimGUID, victimName)
    if killerGUID and killerGUID ~= playerGUID and killerName then
        local fullName = Overlord.Sync and Overlord.Sync.CanonicalForeverName
            and Overlord.Sync:CanonicalForeverName(killerName)
        if fullName and Overlord.Leaderboard then
            local class = guidAllyClassCache[killerGUID]
            local faction = guidFactionCache[killerGUID] or Overlord.PlayerFaction
            if class then Overlord.Leaderboard:SetPlayerInfo(fullName, class, faction) end
            local guild = guidAllyGuildCache[killerGUID]
            if guild and guild ~= "" then
                Overlord.Leaderboard:SetPlayerGuild(fullName, guild, false, true,
                    GetServerTime and GetServerTime() or time())
            end
        end
    end
    if playerFullName then
        local pending = pendingUnknownLocalKill
        if pending and (not pending.victimGUID or pending.victimGUID == victimGUID) then
            pendingUnknownLocalKill = nil
            lastUnknownLocalBackupQueuedAt = 0
        end
    end
    RecordProcessKillDedup(victimGUID, enrichedVictimName, originalKey, now)
    -- 2.0.4: our killing blow on a Most Wanted (the skull) pays its bounty in coins.
    if playerFullName and not proofOnly and Overlord.MostWanted and Overlord.MostWanted.PayBounty then
        Overlord.MostWanted:PayBounty(enrichedVictimName or victimName)
    end
    -- 2.5.2: the same killing blow, for the KB column (counted with its honorable kill only).
    if playerFullName and not proofOnly and Overlord.KillingBlows then
        Overlord.KillingBlows:NoteOwnBlow(eventAt)
    end
    -- 2.9.2: the same blow on a member of the guild we are at war with (the guild window's score).
    if playerFullName and not proofOnly and Overlord.GuildHall and Overlord.GuildHall.NoteOwnBlow then
        pcall(Overlord.GuildHall.NoteOwnBlow, Overlord.GuildHall, enrichedVictimName or victimName, victimGUID)
    end
    if playerFullName and not proofOnly and Overlord.BattleReport then
        pcall(Overlord.BattleReport.NoteBlow, Overlord.BattleReport, enrichedVictimName or victimName)
    end
    -- 3.0.0: and our count by enemy guild (the guild window's third tab).
    if playerFullName and not proofOnly and Overlord.GuildKills then
        pcall(Overlord.GuildKills.NoteBlow, Overlord.GuildKills, enrichedVictimName or victimName, victimGUID)
    end
    -- (Personal feats: the proof a General's fall was our blow.)
    if playerFullName and not proofOnly and Overlord.PersonalFeats and Overlord.PersonalFeats.NoteOwnBlowOn then
        pcall(Overlord.PersonalFeats.NoteOwnBlowOn, Overlord.PersonalFeats, enrichedVictimName or victimName)
    end
    if not proofOnly and Overlord.InActiveFront and victimName and victimName ~= "?" then
        local zone = Overlord.Zones:GetCurrentPlayerZone()
        if zone and zone.status ~= "locked" then
            self:RegisterZoneKill(zone, killerGUID, killerName, victimName, Overlord.PlayerFaction)
        end
    end
    return true
end

-- Enregistre un kill pour une zone specifique (compteur zone + progression capture)
-- killerFaction : faction du tueur ("Alliance" ou "Horde"), nil = inconnu
function Overlord.Combat:RegisterZoneKill(zone, killerGUID, killerName, victimName, killerFaction)
    zone.killsCurrent = (zone.killsCurrent or 0) + 1

    -- Compteurs par faction pour l'ecran de victoire
    if killerFaction == "Alliance" then
        zone.allyKillsCurrent  = (zone.allyKillsCurrent  or 0) + 1
    elseif killerFaction == "Horde" then
        zone.enemyKillsCurrent = (zone.enemyKillsCurrent or 0) + 1
    end

    -- Ne pas demarrer in_progress ici : pas de holdAuthorityLocal ni ZS coherent.
    -- ZoneControl demarre la capture (IsZoneAvailable, StartHoldTimer, BroadcastZoneState).

    Overlord:MarkDirty()
    if Overlord.UI then
        -- No map layer draws these counters: refresh the panel without a map pass.
        Overlord.UI:RequestRefresh(true)
    end
end

-- UNIT_TARGET filtre via RegisterUnitEvent("player") : ne fire que pour nos changements
-- de cible, pas les 200 unites du champ de bataille. Stocke le dernier ennemi cible.
-- WoW 12.0.5 : SafeGetUnitName gere les secret values
function Overlord.Combat:OnUnitTarget(unit)
    if unit ~= "player" then return end
    if not UnitExists("target") or not UnitIsPlayer("target") then return end
    local enemyFaction = Overlord.Zones and Overlord.Zones:GetEnemyFaction()
    if not enemyFaction then return end
    local targetFaction = UnitFactionGroup("target")
    if targetFaction ~= enemyFaction then return end
    if UnitIsDead("target") then return end
    -- UnitFullName donne le royaume quand l'API le connait ; sinon meme royaume local.
    local name = SafeFullUnitName("target")
    local guid = UnitGUID("target")
    -- N'enregistre pas le placeholder "Unknown" : il empoisonnerait lastEnemyTarget
    -- et serait ensuite credite comme tueur sur PLAYER_DEAD.
    if name and IsValidPlayerName(name) then
        lastEnemyTarget.name = name
        lastEnemyTarget.guid = guid
        lastEnemyTarget.time = GetTime()
        local _, class = UnitClass("target")
        local _, race = UnitRace("target")
        CacheEnemyPlayerInfo(guid, name, class, race, UnitSex("target") or 0)
    end
end

-- PLAYER_DEAD : le joueur est mort. On identifie l'ennemi le plus probable
-- et on enregistre un kill pour la faction ennemie.
-- Sources d'identification du tueur (par priorite) :
--   1) Notre cible actuelle si c'est un joueur ennemi vivant
--   2) Le dernier ennemi cible (lastEnemyTarget, < 10s)
--   3) Le nameplate ennemi le plus proche
function Overlord.Combat:OnPlayerDead()
    dbg("PLAYER_DEAD event fired")

    local now = GetTime()
    local killerName, killerGUID, killerSure = self:IdentifyKiller()
    local killerValid = killerName and IsValidPlayerName(killerName)
    local victimIsGeneral = Overlord.General and Overlord.General.IsLocalHolder
        and Overlord.General:IsLocalHolder()

    -- Dedup morts rapprochees ; le general local ignore la dedup pour ne pas bloquer GD
    if now - lastDeathTime < DEATH_DEDUP_WINDOW and not victimIsGeneral then
        dbg("  dedup mort: ignore")
        return
    end
    lastDeathTime = now
    if Overlord.BattleReport then
        pcall(Overlord.BattleReport.NoteDeath, Overlord.BattleReport, killerValid and killerName or nil)
    end
    -- (An enemy we were fighting: one merely in sight may have nothing to do with a fall or a beast.)
    if killerValid and killerSure and Overlord.FrontPush and not InFreeForAll() then
        pcall(Overlord.FrontPush.NoteOwnDeath, Overlord.FrontPush, now)
    end

    if not killerValid then
        dbg("  aucun tueur identifie (ou nom Unknown non resolu)")
        if victimIsGeneral then
            if Overlord.General.ClearLocalOnDeath then
                Overlord.General:ClearLocalOnDeath()
            end
            -- GD part tout de suite : le slot distant ne doit pas survivre à un reload/crash local.
            if Overlord.General and Overlord.General.EmitPendingDown then
                Overlord.General:EmitPendingDown(nil, nil, "")
            end
        end
        return
    end

    dbg("  tueur identifie:", killerName)

    -- IdentifyKiller renvoie deja Nom-Royaume pour que les EK soient acceptes en sync.
    local fullKillerName = killerName
    if Overlord.Sync and Overlord.Sync.NormalizeContributorFullName then
        fullKillerName = Overlord.Sync:NormalizeContributorFullName(killerName) or killerName
    end

    local enemyFaction = Overlord.Zones:GetEnemyFaction()
    local cachedKiller = killerGUID and guidPlayerInfoCache[killerGUID]
    -- (The cache stores "" for an unread class or race: the nameplate then gives it.)
    local killerClass = cachedKiller and cachedKiller.class ~= "" and cachedKiller.class or nil
    local killerRace = cachedKiller and cachedKiller.race ~= "" and cachedKiller.race or nil
    local killerRaceSex = cachedKiller and cachedKiller.raceSex or 0
    if not killerClass or not killerRace or (killerRaceSex ~= 2 and killerRaceSex ~= 3) then
        local npClass, npRace, npSex = self:GetEnemyClassFromNameplate(killerName)
        killerClass = killerClass or npClass
        killerRace = killerRace or npRace
        if killerRaceSex ~= 2 and killerRaceSex ~= 3 then
            killerRaceSex = npSex or 0
        end
    end
    local currentZoneOnDeath = Overlord.Zones:GetCurrentPlayerZone()
    local zoneNotLocked = currentZoneOnDeath and currentZoneOnDeath.status ~= "locked"
    local zoneIdOnDeath = (zoneNotLocked and currentZoneOnDeath and currentZoneOnDeath.id) or ""

    if victimIsGeneral and Overlord.General.OnLocalDeath then
        Overlord.General:OnLocalDeath(fullKillerName, killerClass, zoneIdOnDeath)
    end

    if not Overlord.InActiveFront and not IsKillScoringActive() then return end

    do
        if IsKillScoringActive() then
            -- Anti-farming : la victime c'est nous ; l'attaquant est l'ennemi qui nous a tues.
            -- WoW 12.0.5 : SafeUnitName gere les secret values
            local myName = Overlord.Sync and Overlord.Sync:GetPlayerFullName() or "?"
            if not RecordAndCheckKillFarm(fullKillerName, myName) then
                -- Une cible supposee ne peut jamais gagner de VH au classement.
                Overlord.Leaderboard:SetPlayerFaction(fullKillerName, enemyFaction)

                if killerClass then
                    Overlord.Leaderboard:SetPlayerInfo(fullKillerName, killerClass, enemyFaction)
                end
                if killerRace and Overlord.Leaderboard.SetPlayerRace then
                    Overlord.Leaderboard:SetPlayerRace(fullKillerName, killerRace, killerRaceSex, false)
                end

                -- Broadcast EK (Enemy Kill event) au lieu de K (total).
                if Overlord.Sync then
                    local classStr = killerClass or ""
                    local ts = Overlord.ServerNow and Overlord.ServerNow() or time()
                    local zoneIdForEK = zoneIdOnDeath
                    if zoneIdForEK == "" and Overlord.InActiveFront
                        and Overlord.Fronts and Overlord.Fronts.activeFrontId then
                        zoneIdForEK = "@" .. Overlord.Fronts.activeFrontId
                    end
                    local epoch = (Overlord.GetCurrentCampaignWireEpoch and Overlord:GetCurrentCampaignWireEpoch())
                        or (Overlord.GetCurrentCampaignStartTs and Overlord:GetCurrentCampaignStartTs())
                        or (OverlordDB and OverlordDB.lastResetTimestamp) or 0
                    local payload = fullKillerName .. ":" .. classStr .. ":" .. (enemyFaction or "") .. ":" .. ts .. ":" .. zoneIdForEK .. ":" .. epoch
                    if Overlord.FrontActivity and Overlord.FrontActivity.RecordKillActivity then
                        Overlord.FrontActivity:RecordKillActivity(zoneIdForEK, fullKillerName, nil, true)
                    end
                    local largeSyncEvent = Overlord.Sync.IsLargeEvent
                        and Overlord.Sync:IsLargeEvent()
                    -- Avis de mort : groupe et canal seulement. EK ne compte plus pour aucun
                    -- score, il ne nourrit que l'activite de front (deja alimentee par K, C,
                    -- ZS, ZA et les reponses SR) ; sa copie relais inondait tout le relais a
                    -- chaque mort en JcJ (la plus grosse source de trafic a grande echelle).
                    if largeSyncEvent then
                        Overlord.Sync:Send("EK", payload)
                    elseif Overlord.Sync.SendToGroup then
                        Overlord.Sync:SendToGroup("EK", payload)
                    end
                    if Overlord.Sync.SendToChannel and not largeSyncEvent then
                        Overlord.Sync:SendToChannel("EK", payload)
                    end
                end
            end
        end
    end

    -- Kill de zone : le tueur est forcement la faction ennemie (on vient de mourir)
    if Overlord.InActiveFront and zoneNotLocked then
        local playerName = Overlord:SafeUnitName("player") or "?"
        self:RegisterZoneKill(currentZoneOnDeath, killerGUID, fullKillerName,
            playerName, enemyFaction)
    end
end

-- Identifie le tueur le plus probable apres notre mort.
-- WoW 12.0.5 : SafeGetUnitName gere les secret values
function Overlord.Combat:IdentifyKiller()
    local enemyFaction = Overlord.Zones and Overlord.Zones:GetEnemyFaction()
    if not enemyFaction then return nil, nil end

    -- 1) Cible actuelle = joueur ennemi vivant
    if UnitExists("target") and UnitIsPlayer("target")
        and UnitFactionGroup("target") == enemyFaction and not UnitIsDead("target") then
        -- UnitFullName donne le royaume quand l'API le connait ; sinon meme royaume local.
        local n = SafeFullUnitName("target")
        if n and IsValidPlayerName(n) then
            return n, UnitGUID("target"), true
        end
    end

    -- 2) Dernier ennemi cible (< 10s, donc pendant le combat recent)
    local now = GetTime()
    if lastEnemyTarget.name and IsValidPlayerName(lastEnemyTarget.name)
        and (now - lastEnemyTarget.time) < 10 then
        return lastEnemyTarget.name, lastEnemyTarget.guid, true
    end

    -- 3) Nameplate ennemi la plus proche (premier joueur ennemi vivant)
    for i = 1, 40 do
        local unit = NAMEPLATE_UNIT_TOKENS[i]
        if UnitExists(unit) and UnitIsPlayer(unit) and not UnitIsDead(unit) then
            local faction = UnitFactionGroup(unit)
            if faction == enemyFaction then
                -- UnitFullName donne le royaume quand l'API le connait ; sinon meme royaume local.
                local n = SafeFullUnitName(unit)
                if n and IsValidPlayerName(n) then
                    return n, UnitGUID(unit)
                end
            end
        end
    end

    return nil, nil
end

-- Recupere classe, race et sexe d'un joueur ennemi via les nameplates visibles.
-- WoW 12.0.5 : SafeGetUnitName gere les secret values
function Overlord.Combat:GetEnemyClassFromNameplate(name)
    if not name or not IsValidPlayerName(name) then return nil end
    local shortName = name:match("^(.-)%-") or name
    local requiresFullName = name:find("-", 1, true) ~= nil
    for i = 1, 40 do
        local unit = NAMEPLATE_UNIT_TOKENS[i]
        if UnitExists(unit) and UnitIsPlayer(unit) then
            -- UnitFullName donne le royaume quand l'API le connait ; sinon meme royaume local.
            local npName = SafeFullUnitName(unit)
            if npName and IsValidPlayerName(npName) then
                local npShort = npName:match("^(.-)%-") or npName
                -- SafeStringEquals pour comparer avec les noms potentiellement secrets
                local matches
                if requiresFullName then
                    matches = Overlord:SafeStringEquals(npName, name)
                else
                    matches = Overlord:SafeStringEquals(npShort, shortName)
                end
                if matches then
                    local _, className = UnitClass(unit)
                    local _, raceFile = UnitRace(unit)
                    return className, raceFile, UnitSex(unit) or 0
                end
            end
        end
    end
    return nil
end


function Overlord.Combat:Suspend()
    ResetPvpKillReconciliation()
    heldHonor, sideBlows.own, sideBlows.enemy = nil, {}, {}
    if Overlord.KillingBlows then Overlord.KillingBlows:ResetPairing() end
    if rosterRefreshTimer then
        rosterRefreshTimer:Cancel()
        rosterRefreshTimer = nil
    end
    combatFrame:UnregisterEvent("GROUP_ROSTER_UPDATE")
    combatFrame:UnregisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN")
    combatFrame:UnregisterEvent("PARTY_KILL")
    combatFrame:UnregisterEvent("PLAYER_PVP_KILLS_CHANGED")
    combatFrame:UnregisterEvent("PLAYER_DEAD")
    combatFrame:UnregisterEvent("UNIT_TARGET")
end

function Overlord.Combat:Resume()
    -- Les HK/KB gagnees en instance pendant la suspension ne doivent pas etre
    -- rejouees comme des kills open-world au prochain event apres la sortie.
    RefreshPvpKillBaselines()
    honorableKillResumePending = true
    self._resumeAt = GetTime()
    for _, delay in ipairs(RESUME_REREAD) do
        C_Timer.After(delay, function()
            if not honorableKillResumePending or Overlord.InstanceSuspended then return end
            local current, source = GetSessionHonorableKills()
            -- (A la sortie, le compteur pouvait encore etre illisible : la relecture le prend alors.)
            if current ~= nil and (honorableKillCounterSource == nil or source == honorableKillCounterSource) then
                previousSessionHonorableKills, honorableKillCounterSource = current, source
            end
        end)
    end
    combatFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
    if debugKillMode and GetTime() < debugKillExpiry then combatFrame:RegisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN") end
    combatFrame:RegisterEvent("PARTY_KILL")
    combatFrame:RegisterEvent("PLAYER_PVP_KILLS_CHANGED")
    combatFrame:RegisterEvent("PLAYER_DEAD")
    combatFrame:RegisterUnitEvent("UNIT_TARGET", "player")
    self:RefreshGUIDCache()
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["CombatTracker.lua"] = function() return { combatFrame = combatFrame, guidFactionCache = guidFactionCache, guidAllyClassCache = guidAllyClassCache, guidAllyGuildCache = guidAllyGuildCache, NAMEPLATE_UNIT_TOKENS = NAMEPLATE_UNIT_TOKENS, rosterRefreshTimer = rosterRefreshTimer, rosterRefreshLastEventAt = rosterRefreshLastEventAt, rosterRefreshArmedEventAt = rosterRefreshArmedEventAt, guidPlayerInfoCache = guidPlayerInfoCache, recentlyProcessedKills = recentlyProcessedKills, KILL_DEDUP_WINDOW = KILL_DEDUP_WINDOW, UNKNOWN_LOCAL_BACKUP_DELAY = UNKNOWN_LOCAL_BACKUP_DELAY, UNKNOWN_LOCAL_BACKUP_DEDUP_WINDOW = UNKNOWN_LOCAL_BACKUP_DEDUP_WINDOW, UNKNOWN_NAME_RETRY_DELAY = UNKNOWN_NAME_RETRY_DELAY, UNKNOWN_NAME_RETRY_COUNT = UNKNOWN_NAME_RETRY_COUNT, lastDedupCleanup = lastDedupCleanup, DEDUP_CLEANUP_INTERVAL = DEDUP_CLEANUP_INTERVAL, DEDUP_CLEANUP_QUOTA = DEDUP_CLEANUP_QUOTA, dedupCleanupActive = dedupCleanupActive, dedupCleanupNextKey = dedupCleanupNextKey, lastUnknownLocalBackupQueuedAt = lastUnknownLocalBackupQueuedAt, pendingUnknownLocalKill = pendingUnknownLocalKill, IsValidPlayerName = IsValidPlayerName, lastDeathTime = lastDeathTime, DEATH_DEDUP_WINDOW = DEATH_DEDUP_WINDOW, TOTAL_KB_ACHIEVEMENT_ID = TOTAL_KB_ACHIEVEMENT_ID, previousKillingBlows = previousKillingBlows, previousSessionHonorableKills = previousSessionHonorableKills, honorableKillCounterSource = honorableKillCounterSource, honorableKillBaselineUnconfirmed = honorableKillBaselineUnconfirmed, honorableKillResumePending = honorableKillResumePending, RESUME_FIRST_DELTA = RESUME_FIRST_DELTA, RESUME_REREAD = RESUME_REREAD, lastEnemyTarget = lastEnemyTarget, farmKillPairs = farmKillPairs, farmKillWarned = farmKillWarned, FARM_KILL_WINDOW = FARM_KILL_WINDOW, FARM_KILL_THRESHOLD = FARM_KILL_THRESHOLD, farmKillLastClean = farmKillLastClean, FARM_KILL_CLEAN_INT = FARM_KILL_CLEAN_INT, FARM_KILL_CLEAN_QUOTA = FARM_KILL_CLEAN_QUOTA, farmKillCleanupActive = farmKillCleanupActive, farmKillCleanupNextKey = farmKillCleanupNextKey, debugKillMode = debugKillMode, debugKillExpiry = debugKillExpiry, GUID_CACHE_EXPIRY = GUID_CACHE_EXPIRY, lastGuidCacheCleanup = lastGuidCacheCleanup, GUID_CACHE_CLEANUP_INT = GUID_CACHE_CLEANUP_INT, GUID_CACHE_CLEANUP_QUOTA = GUID_CACHE_CLEANUP_QUOTA, guidCacheCleanupActive = guidCacheCleanupActive } end
Overlord.MemoryParts["CombatTracker.lua#2"] = function() return { guidCacheCleanupNextKey = guidCacheCleanupNextKey, GUID_CACHE_SOFT_MAX = GUID_CACHE_SOFT_MAX, GUID_CACHE_HARD_MAX = GUID_CACHE_HARD_MAX, GUID_CACHE_PRESSURE_EXPIRY = GUID_CACHE_PRESSURE_EXPIRY, guidCacheSize = guidCacheSize, ROSTER_REFRESH_DEBOUNCE = ROSTER_REFRESH_DEBOUNCE, honorGainPatterns = honorGainPatterns } end
