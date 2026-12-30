-- Outpost.lua - Avant-postes guilde en monde ouvert (copie fortin, 24/7)
Overlord = Overlord or {}
Overlord.Outpost = Overlord.Outpost or {}

local L = Overlord.L
local OUTPOST_CAPTURE_SECONDS = 300
local OUTPOST_ZONE_CAPTURE_PENALTY_SECONDS = 30
Overlord.Outpost.DEFAULT_HOLD_TIME_REQUIRED = OUTPOST_CAPTURE_SECONDS
Overlord.Outpost.ZONE_CAPTURE_PENALTY_SECONDS = OUTPOST_ZONE_CAPTURE_PENALTY_SECONDS
Overlord.Outpost.NEUTRAL_ATLAS = "Warfronts-BaseMapIcons-Empty-Tower"
local OUTPOST_NEUTRAL_ATLAS = Overlord.Outpost.NEUTRAL_ATLAS
local OUTPOST_OBSERVER_STALE_BUFFER = 30
local OUTPOST_OBSERVER_STALE_POLL_MAX = 2
local OUTPOST_OBSERVER_PROBE_REARM_SEC = 900
-- Periodic pulls kept for one tenant the ledger knows and the map lacks.
local OUTPOST_LEDGER_AHEAD_PULLS_MAX = 4
local ledgerAheadPulls = {}
local observerStalePresentation = {}
local observerStalePolls = {}
local strategicSiteKeyByZoneId = {}

-- Drops a UTF-8 character cut in the middle by a byte limit.
local function trimUtf8Tail(name)
    for back = 0, 2 do
        local at = #name - back
        if at < 1 then break end
        local b = string.byte(name, at)
        if b >= 192 then
            local width = b >= 240 and 4 or (b >= 224 and 3 or 2)
            if at + width - 1 > #name then return name:sub(1, at - 1) end
            break
        elseif b < 128 then
            break
        end
    end
    return name
end

local function sanitizeGuildName(name)
    if type(name) ~= "string" or name == "" then return "" end
    name = (name:gsub("[|=:,%c]", ""):match("^%s*(.-)%s*$") or "")
    if name == "" then return "" end
    if utf8 and utf8.len and utf8.offset and utf8.len(name) > 24 then
        local cut = utf8.offset(name, 25)
        if cut then name = name:sub(1, cut - 1) end
    elseif #name > 24 then
        name = trimUtf8Tail(name:sub(1, 24))
    end
    return name
end

local function normalizeOutpostPoolTag(pool)
    if type(pool) ~= "string" or pool == "" then return "" end
    pool = pool:lower()
    if pool == "global" or pool == "na" or pool == "us" or pool == "eu"
        or pool == "fr" or pool == "de" then return "global" end
    -- 1.4.0: one campaign per Forever ruleset (RealmPools.lua).
    if Overlord.RealmPools and Overlord.RealmPools.RULESET_POOLS
        and Overlord.RealmPools.RULESET_POOLS[pool] then return pool end
    return ""
end

local function currentOutpostPoolTag()
    if Overlord.GetCurrentSavedVarsPool then
        return normalizeOutpostPoolTag(Overlord:GetCurrentSavedVarsPool())
    end
    return ""
end

-- Un avant-poste par front Forever, plus les sites autonomes en monde ouvert.
Overlord.OutpostSites = {
    aeythyr_lodge = {
        id = "aeythyr_lodge_outpost",
        siteKey = "aeythyr_lodge",
        displayNameKey = "OUTPOST_AEYTHYR_LODGE_NAME",
        standaloneOpenWorld = true,
        mapID = 1423,
        mapIDs = { [23] = true, [1423] = true },
        displayMapIDs = { [23] = true, [1423] = true },
        includeChildMaps = false,
        mapNameNeedles = { "eastern plaguelands", "maleterres de l'est", "östliche pestländer",
            "tierras de la peste del este", "terras pestilentas orientais", "东瘟疫之地" },
        -- Cour du pavillon de Quel'Lithien, sur la carte Classic des Maleterres de l'Est.
        center = { 52.1, 18.4 },
        halfSize = 1.35,
    },
    silverpine = {
        id = "silverpine_outpost",
        siteKey = "silverpine",
        displayNameKey = "OUTPOST_SILVERPINE_NAME",
        standaloneOpenWorld = true,
        mapID = 1421,
        mapIDs = { [21] = true, [1421] = true },
        displayMapIDs = { [21] = true, [1421] = true },
        includeChildMaps = false,
        mapNameNeedles = { "silverpine", "pins-argent", "silberwald", "argenteos" },
        center = { 61.8, 64.4 },
        halfSize = 1.35,
    },
    lesi_bear_cave = {
        id = "lesi_bear_cave_outpost",
        siteKey = "lesi_bear_cave",
        displayNameKey = "OUTPOST_LESI_BEAR_CAVE_NAME",
        standaloneOpenWorld = true,
        mapID = 1439,
        mapIDs = { [62] = true, [1439] = true },
        displayMapIDs = { [62] = true, [1439] = true },
        -- Kalimdor : sans cette ligne le pin est projete comme un site des Royaumes de l'Est.
        regionalMapIDs = { [12] = true, [1414] = true },
        includeChildMaps = false,
        mapNameNeedles = { "darkshore", "sombrivage", "dunkelküste", "costa oscura", "costa negra", "黑海岸" },
        -- Grotte de Lunaclaw (quete druide de la forme d'ours), carte Classic de Sombrivage.
        center = { 43.4, 45.8 },
        halfSize = 1.35,
    },
    anadora = {
        id = "anadora_outpost",
        siteKey = "anadora",
        displayNameKey = "OUTPOST_ANADORA_NAME",
        standaloneOpenWorld = true,
        mapID = 1444,
        mapIDs = { [69] = true, [1444] = true },
        displayMapIDs = { [69] = true, [1444] = true },
        regionalMapIDs = { [12] = true, [1414] = true },
        includeChildMaps = false,
        mapNameNeedles = { "feralas", "féralas", "фералас", "菲拉斯" },
        -- 2.0.5, devant l'entree de Hache-Tripes, carte Classic de Feralas.
        center = { 58.1, 44.9 },
        halfSize = 1.35,
        -- Hors des tampons de carte jusqu'au 22 octobre 2026 00:00 UTC, fin de beta prevue
        -- alors (clients 2.0.4 ; avant, le 18 novembre). Meme date pour tous les clients.
        stampFrom = 1792627200,
    },
    arathi = {
        id = "arathi_outpost",
        siteKey = "arathi",
        displayNameKey = "OUTPOST_ARATHI_NAME",
        frontId = "arathi",
        mapID = 1417,
        mapIDs = { [14] = true, [1417] = true },
        mapNameNeedles = { "arathi" },
        -- Tour de Sage (Sage = pseudo de joueur) : a la tour du sud-ouest de Stromgarde, comme
        -- sur Retail (position du batiment lue dans le client). Identifiants inchanges.
        center = { 18.5, 67.8 },
        halfSize = 1.35,
    },
    loch_modan = {
        id = "loch_modan_outpost",
        siteKey = "loch_modan",
        displayNameKey = "OUTPOST_LOCH_MODAN_NAME",
        frontId = "loch_modan",
        mapID = 1432,
        mapIDs = { [48] = true, [1432] = true },
        mapNameNeedles = { "loch modan", "loch" },
        -- Retraite de Katrell : emplacement Retail restaure sur demande.
        center = { 40.3, 39.4 },
        halfSize = 1.35,
    },
    durotar = {
        id = "durotar_outpost",
        siteKey = "durotar",
        displayNameKey = "OUTPOST_DUROTAR_NAME",
        frontId = "durotar",
        mapID = 1411,
        mapIDs = { [1] = true, [1411] = true },
        regionalMapIDs = { [12] = true, [1414] = true },
        mapNameNeedles = { "durotar" },
        -- Ferme des Tranchegroins : ouest de Tranchecolline, pas dans la Furie-du-Sud.
        center = { 47.8, 49.6 },
        halfSize = 1.35,
    },
    ashenvale = {
        id = "ashenvale_outpost",
        siteKey = "ashenvale",
        displayNameKey = "OUTPOST_ASHENVALE_NAME",
        frontId = "ashenvale",
        mapID = 1440,
        mapIDs = { [63] = true, [1440] = true },
        regionalMapIDs = { [12] = true, [1414] = true },
        mapNameNeedles = { "ashenvale", "orneval", "vallefresno", "eschental" },
        -- Ruines d'Ordil'Aran (terre), pas le liseré nord / Strand de Zoram.
        center = { 29.0, 32.0 },
        halfSize = 1.35,
    },
    elwynn = {
        id = "elwynn_outpost",
        siteKey = "elwynn",
        displayNameKey = "OUTPOST_ELWYNN_NAME",
        frontId = "elwynn",
        mapID = 1429,
        mapIDs = { [37] = true, [1429] = true },
        mapNameNeedles = { "elwynn", "elwyn", "艾尔文" },
        center = { 24.9, 58.7 },
        halfSize = 1.35,
    },
    redridge = {
        id = "redridge_outpost",
        siteKey = "redridge",
        displayNameKey = "OUTPOST_REDRIDGE_NAME",
        frontId = "redridge",
        mapID = 1433,
        mapIDs = { [49] = true, [1433] = true },
        mapNameNeedles = { "redridge", "carmines", "crestagrana", "rotkamm", "赤脊山" },
        -- Camp de Renosh : à l'écart des routes de capture.
        center = { 40.0, 17.0 },
        halfSize = 1.35,
    },
    hillsbrad = {
        id = "hillsbrad_outpost",
        siteKey = "hillsbrad",
        displayNameKey = "OUTPOST_HILLSBRAD_NAME",
        frontId = "hillsbrad",
        mapID = 1424,
        mapIDs = { [25] = true, [1424] = true },
        mapNameNeedles = { "hillsbrad", "hautebrande", "laderas de trabalomas",
            "hügelland", "предгорья хилсбрада", "eira dos montes", "希尔斯布莱德" },
        -- Vigie de Lordaeron (2.0.3), à la tour de la Pointe du Midi : à l'ouest, sur la route des Pins-Argentés,
        -- loin des deux routes de capture autour de la colline de Darrow.
        center = { 20.8, 48.6 },
        halfSize = 1.35,
    },
    tanaris = {
        id = "tanaris_outpost",
        siteKey = "tanaris",
        displayNameKey = "OUTPOST_TANARIS_NAME",
        frontId = "tanaris",
        mapID = 1446,
        mapIDs = { [71] = true, [1446] = true },
        regionalMapIDs = { [12] = true, [1414] = true },
        mapNameNeedles = { "tanaris", "Танарис", "塔纳利斯" },
        -- Dans les ruines du Pilier brisé (position du batiment lue dans le client), au
        -- milieu du désert Abysséen : entre les deux routes de capture.
        center = { 53.0, 45.8 },
        halfSize = 1.35,
    },
    riverglades = {
        id = "riverglades_outpost",
        siteKey = "riverglades",
        displayNameKey = "OUTPOST_RIVERGLADES_NAME",
        frontId = "riverglades",
        mapID = 2548,
        mapIDs = { [2548] = true },
        mapNameNeedles = { "riverglades", "rives claires", "clarofluvial", "claros del río",
            "flusslande", "Лесоречье", "sendas do rio", "河林" },
        -- Camp de bucherons de Turner, rive ouest du fleuve : entre Farholde et Rog'mar, a
        -- l'ecart des deux capitales et de tout point de capture.
        center = { 39.8, 63.8 },
        halfSize = 1.35,
    },
}

-- Fortresses use this engine, storage and wire protocol; only presentation and
-- the capture contract differ. Registered before building the spatial indexes.
if Overlord.FortressUsesOutposts then
    for key, site in pairs(Overlord.GuildKeepSites or {}) do
        assert(not Overlord.OutpostSites[key], "Duplicate strategic site: " .. key)
        Overlord.OutpostSites[key] = site
    end
end

local siteByKey = {}
local sitesByFront = {}
local standaloneSites = {}
local standaloneSiteByDisplayMapID = {}
local initializedOutpostDb = nil
local initializedOutpostRows = nil

local function outpostSiteMatchesMapID(site, mapID)
    if not site or not mapID then return false end
    if site.mapID == mapID then return true end
    if site.mapIDs and site.mapIDs[mapID] then return true end
    return false
end

local function mapDescendsFrom(mapID, ancestorMapID)
    mapID = tonumber(mapID)
    ancestorMapID = tonumber(ancestorMapID)
    if not mapID or not ancestorMapID then return false end
    local seen = {}
    while mapID > 0 and not seen[mapID] do
        if mapID == ancestorMapID then return true end
        seen[mapID] = true
        if not C_Map or not C_Map.GetMapInfo then break end
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if not ok or not info then break end
        mapID = tonumber(info.parentMapID) or 0
    end
    return false
end

-- Lowercased map name per uiMapID. The world map resolves sites every frame and
-- map names never change during a session: one C_Map call per map, ever.
local mapNameLowerCache = {}
local mapExistsCache = {}
local function lowerMapName(mapID)
    local cached = mapNameLowerCache[mapID]
    if cached ~= nil then return cached or nil end
    if not C_Map or not C_Map.GetMapInfo then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    if not ok or not info then return nil end -- transient while loading: retry later
    local name = type(info.name) == "string" and info.name:lower() or false
    mapNameLowerCache[mapID] = name
    return name or nil
end

-- Fortress zones (e.g. Les Paluns) can be shown on a named map whose uiMapID is
-- not listed on Forever. 1.1.3 matched these by name; keep that for fortresses
-- only, on the map itself (never through a parent: starter camps stay excluded).
-- Result memo per site and map (like the 1.1.3 resolver): the world map asks on
-- every frame, so after the first answer this is a single table read.
local fortressNameMatchMemo = {}
local function fortressMapNameMatches(site, mapID)
    if not site.isFortress or not site.mapNameNeedles then return false end
    local memo = fortressNameMatchMemo[site]
    if not memo then memo = {}; fortressNameMatchMemo[site] = memo end
    local cached = memo[mapID]
    if cached ~= nil then return cached end
    local name = lowerMapName(mapID)
    if not name then return false end -- map not loaded yet: do not memoize a miss
    local matched = false
    for _, needle in ipairs(site.mapNameNeedles) do
        if name:find(needle:lower(), 1, true) then matched = true; break end
    end
    memo[mapID] = matched
    return matched
end

local function standaloneSiteMatchesPlayerMap(site, mapID)
    if not site or not site.standaloneOpenWorld then return false end
    if outpostSiteMatchesMapID(site, mapID) then return true end
    if fortressMapNameMatches(site, mapID) then return true end
    if site.includeChildMaps == false then return false end
    return mapDescendsFrom(mapID, site.mapID)
end

local function standaloneSiteMatchesDisplayMap(site, mapID)
    if standaloneSiteMatchesPlayerMap(site, mapID) then return true end
    return site and site.displayMapIDs and site.displayMapIDs[mapID] == true
end

for key, site in pairs(Overlord.OutpostSites) do
    site.siteKey = site.siteKey or key
    siteByKey[key] = site
    if site.frontId then
        sitesByFront[site.frontId] = sitesByFront[site.frontId] or {}
        sitesByFront[site.frontId][key] = site
    end
    if site.standaloneOpenWorld then
        standaloneSites[key] = site
        for displayMapID in pairs(site.displayMapIDs or {}) do
            standaloneSiteByDisplayMapID[displayMapID] = site
        end
    end
end

local function defaultState()
    return {
        status = "neutral",
        ownerGuild = "",
        ownerFaction = nil,
        claimedAt = 0,
        expiresAt = 0,
        holdTimeElapsed = 0,
        updatedAt = 0,
        holdTimeRequired = OUTPOST_CAPTURE_SECONDS,
        isHolding = false,
        isPaused = false,
        isContested = false,
        holdAuthorityLocal = false,
        holdStartTime = nil,
        previousOwnerGuild = "",
        previousOwnerFaction = nil,
        previousClaimedAt = 0,
        previousExpiresAt = 0,
        previousOwnerPool = "",
        opRelayCapturerName = nil,
        opOfficialCapturerName = nil,
        heldCapturerName = nil,
        pool = "",
    }
end

-- Nom du joueur qui a pris le site tenu (1.5.1, exige et affiche depuis 1.7.2) : garde
-- et retransmis avec l'etat tenu, montre dans le classement. Pas de ":" ni "|" (format fil).
function Overlord.Outpost:NormalizeHeldCapturerName(name)
    if type(name) ~= "string" then return nil end
    local t = name:match("^%s*(.-)%s*$") or ""
    if #t < 2 or #t > 50 or t:find("[:|]") then return nil end
    return t
end

local function sanitizeOutpostState(st, site)
    if not st then return end
    st.ownerGuild = sanitizeGuildName(st.ownerGuild or "")
    st.previousOwnerGuild = sanitizeGuildName(st.previousOwnerGuild or "")
    if Overlord.Outpost.NormalizeHoldTimeRequired then
        st.holdTimeRequired = Overlord.Outpost:NormalizeHoldTimeRequired(
            st.holdTimeRequired, site)
    end
end

function Overlord.Outpost:ClearOpCapturerFields(st)
    if not st then return end
    st.opOfficialCapturerName = nil
    st.opRelayCapturerName = nil
end

-- Nom capteur affiche (alertes, popup shard) : capteur local ou dernier relais OP.
function Overlord.Outpost:GetEffectiveCapturerName(st)
    if not st then return "" end
    if st.holdAuthorityLocal and st.isHolding and st.ownerFaction == Overlord.PlayerFaction then
        if Overlord.Sync and Overlord.Sync.GetPlayerFullName then
            return Overlord.Sync:GetPlayerFullName() or ""
        end
    end
    local official = st.opOfficialCapturerName
    if official and type(official) == "string" then
        local t = official:match("^%s*(.-)%s*$") or ""
        if t ~= "" and #t >= 2 and #t <= 50 then return t end
    end
    local relay = st.opRelayCapturerName
    if relay and type(relay) == "string" then
        local t = relay:match("^%s*(.-)%s*$") or ""
        if t ~= "" and #t >= 2 and #t <= 50 then return t end
    end
    return ""
end

function Overlord.Outpost:GetSite(siteKey)
    return siteByKey[siteKey]
end

function Overlord.Outpost:GetSitesForFront(frontId)
    return sitesByFront[frontId] or {}
end

-- World-map dispatch only: "is this an outpost detail map?". Fortresses are
-- standalone sites too, but the outpost renderer skips them (GetSitesOnMap) and
-- the fortress branch comes after this one: counting them here swallowed their
-- zone map (e.g. Les Paluns) and left it with no pin at all.
function Overlord.Outpost:IsStandaloneOpenWorldDisplayMap(mapID)
    if not mapID then return false end
    local indexed = standaloneSiteByDisplayMapID[mapID]
    if indexed and not indexed.isFortress then return true end
    for _, site in pairs(standaloneSites) do
        if not site.isFortress and standaloneSiteMatchesDisplayMap(site, mapID) then return true end
    end
    return false
end

function Overlord.Outpost:GetSitesOnMap(mapID, frontId)
    local list = {}
    if not mapID then return list end
    for _, site in pairs(standaloneSites) do
        if not site.isFortress and standaloneSiteMatchesDisplayMap(site, mapID) then
            list[#list + 1] = site
        end
    end
    if not Overlord.Fronts then return list end
    -- Carte affichee = overlay Zone du front OU toute carte de la hierarchie (comme la minimap).
    local front = Overlord.Fronts:ResolveFrontByOverlayMapID(mapID)
        or Overlord.Fronts:ResolveFrontByMapID(mapID)
    if not front then return list end
    if frontId and front.id ~= frontId then return list end
    if Overlord.Fronts.IsFrontClosed and Overlord.Fronts:IsFrontClosed(front.id) then return list end
    for _, site in pairs(self:GetSitesForFront(front.id)) do
        list[#list + 1] = site
    end
    return list
end

function Overlord.Outpost:ResolveSiteByMapID(mapID)
    if not mapID then return nil end
    for _, site in pairs(standaloneSites) do
        if standaloneSiteMatchesPlayerMap(site, mapID) then return site end
    end
    if not Overlord.Fronts then return nil end
    local frontId = Overlord.Fronts.activeFrontId
    if not frontId then return nil end
    local bucket = sitesByFront[frontId]
    if not bucket then return nil end
    local resolvedFront = Overlord.Fronts:ResolveFrontByMapID(mapID)
    if not resolvedFront or resolvedFront.id ~= frontId then return nil end
    for _, site in pairs(bucket) do
        if outpostSiteMatchesMapID(site, mapID) then
            return site
        end
    end
    for _, site in pairs(bucket) do
        return site
    end
    return nil
end

function Overlord.Outpost:IsGameplayContextActive(site)
    if not site or Overlord.InstanceSuspended then return false end
    if IsInInstance and IsInInstance() then return false end
    if GetInstanceInfo then
        local ok, _, instanceType = pcall(GetInstanceInfo)
        if ok and instanceType and instanceType ~= "none" and instanceType ~= "" then
            return false
        end
    end
    if site.standaloneOpenWorld then
        if Overlord.IsInCatchUpPhase and Overlord:IsInCatchUpPhase(true) then return false end
        local mapID = self:GetPlayerMapID()
        return mapID and standaloneSiteMatchesPlayerMap(site, mapID) or false
    end
    -- One front per day: a front's outpost opens and closes with it (InActiveFront follows the
    -- turn within a second; the clock is read here).
    local fronts = Overlord.Fronts
    if site.frontId and fronts and fronts.IsFrontClosed and fronts:IsFrontClosed(site.frontId) then return false end
    return Overlord.InActiveFront == true
end

function Overlord.Outpost:GetPlayerMapID()
    if Overlord.InstanceSuspended then return nil end
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    if ok and mapID then return mapID end
    return nil
end

-- Meme micro-fenetre que les fortins : deux GetTime() successifs ne sont pas
-- garantis identiques, meme dans un seul tick de capture.
local OUTPOST_SPATIAL_SAMPLE_CACHE_SEC = 0.05

local function GetOutpostSpatialCacheContext()
    local shard = Overlord.Shard
    return tostring(shard and shard.localContextKey or ""),
        tonumber(shard and shard.localContextStartedAt) or 0,
        Overlord.InActiveFront == true,
        Overlord.InstanceSuspended == true
end

local onOutpostMapCache = {
    at = -1, contextKey = "", contextAt = -1, frontActive = false,
    suspended = false, onMap = false, site = nil,
}

function Overlord.Outpost:IsPlayerOnOutpostMap()
    local now = GetTime()
    local contextKey, contextAt, frontActive, suspended = GetOutpostSpatialCacheContext()
    local cacheAge = now - onOutpostMapCache.at
    if cacheAge >= 0 and cacheAge <= OUTPOST_SPATIAL_SAMPLE_CACHE_SEC
        and onOutpostMapCache.contextKey == contextKey
        and onOutpostMapCache.contextAt == contextAt
        and onOutpostMapCache.frontActive == frontActive
        and onOutpostMapCache.suspended == suspended then
        return onOutpostMapCache.onMap, onOutpostMapCache.site
    end
    if Overlord.InstanceSuspended then
        onOutpostMapCache.at = now
        onOutpostMapCache.contextKey = contextKey
        onOutpostMapCache.contextAt = contextAt
        onOutpostMapCache.frontActive = frontActive
        onOutpostMapCache.suspended = suspended
        onOutpostMapCache.onMap = false
        onOutpostMapCache.site = nil
        return false, nil
    end
    local mapID = self:GetPlayerMapID()
    if not mapID then
        onOutpostMapCache.at = now
        onOutpostMapCache.contextKey = contextKey
        onOutpostMapCache.contextAt = contextAt
        onOutpostMapCache.frontActive = frontActive
        onOutpostMapCache.suspended = suspended
        onOutpostMapCache.onMap = false
        onOutpostMapCache.site = nil
        return false, nil
    end
    local site = self:ResolveSiteByMapID(mapID)
    if site and not self:IsGameplayContextActive(site) then site = nil end
    onOutpostMapCache.at = now
    onOutpostMapCache.contextKey = contextKey
    onOutpostMapCache.contextAt = contextAt
    onOutpostMapCache.frontActive = frontActive
    onOutpostMapCache.suspended = suspended
    onOutpostMapCache.onMap = site ~= nil
    onOutpostMapCache.site = site
    return site ~= nil, site
end

function Overlord.Outpost:IsOutpostSiteDisplayMap(mapID, site)
    if not site or not mapID then return false end
    if site.standaloneOpenWorld then
        return standaloneSiteMatchesDisplayMap(site, mapID)
    end
    if outpostSiteMatchesMapID(site, mapID) then return true end
    if Overlord.Fronts and site.frontId then
        local front = Overlord.Fronts:ResolveFrontByOverlayMapID(mapID)
        return front and front.id == site.frontId
    end
    return false
end

local keepMapAspectRatio = {}
local function GetMapAspectRatio(mapID)
    if not mapID then return 1 end
    if keepMapAspectRatio[mapID] then return keepMapAspectRatio[mapID] end
    local ratio = 1
    pcall(function()
        if not C_Map or not C_Map.GetWorldPosFromMapPos or not CreateVector2D then return end
        local _, w0 = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 0))
        local _, wX = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(1, 0))
        local _, wY = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 1))
        if w0 and wX and wY then
            local dX = math.sqrt((wX.x - w0.x) ^ 2 + (wX.y - w0.y) ^ 2)
            local dY = math.sqrt((wY.x - w0.x) ^ 2 + (wY.y - w0.y) ^ 2)
            if dX > 0 and dY > 0 then ratio = dY / dX end
        end
    end)
    keepMapAspectRatio[mapID] = ratio
    return ratio
end

function Overlord.Outpost:GetMapAspectRatio(siteOrMapID)
    local mapID = type(siteOrMapID) == "table" and siteOrMapID.mapID or siteOrMapID
    return GetMapAspectRatio(mapID)
end

function Overlord.Outpost:GetOutpostSquares(site)
    if not site or not site.center then return {} end
    local cx, cy = site.center[1], site.center[2]
    local hs = site.halfSize or 1.35
    local cached = site._outpostSquaresCache
    local square = cached and cached[1]
    if square and square[1] == cx and square[2] == cy and square[3] == hs then
        return cached
    end
    cached = { { cx, cy, hs } }
    site._outpostSquaresCache = cached
    return cached
end

local function pointInSquare(px, py, cx, cy, halfSize, ar)
    local dx = math.abs(px - cx)
    local dy = math.abs((py - cy) * ar)
    return dx <= halfSize and dy <= halfSize
end

function Overlord.Outpost:GetGeometryMapID(site)
    if not site then return nil end
    if Overlord.Fronts and site.frontId then
        local frontMapID = Overlord.Fronts:GetMapID(site.frontId)
        if frontMapID then return frontMapID end
    end
    -- Fortresses (as in 1.1.3): measure on the player's map when it is the site's
    -- map (named sub-maps included), else on the first listed map this client
    -- actually has. A hard-coded ID missing on Forever meant no position at all.
    if site.isFortress then
        local playerMap = self.GetPlayerMapID and self:GetPlayerMapID()
        if playerMap and self:IsOutpostSiteDisplayMap(playerMap, site) then return playerMap end
        -- Map existence never changes in a session; pin layout calls this while
        -- the world map is panned, so ask C_Map once per ID.
        local function mapExists(id)
            if not id then return false end
            local known = mapExistsCache[id]
            if known ~= nil then return known end
            if not C_Map or not C_Map.GetMapInfo then return false end
            local ok, info = pcall(C_Map.GetMapInfo, id)
            if not ok then return false end -- API not ready: retry later
            mapExistsCache[id] = info ~= nil
            return info ~= nil
        end
        if mapExists(site.mapID) then return site.mapID end
        for id in pairs(site.mapIDs or {}) do
            if mapExists(id) then return id end
        end
    end
    return site.mapID
end

-- Micro-cache partage par Update, CheckPosition, HUD et scan.
local outpostGeomCache = {
    at = -1, contextKey = "", contextAt = -1, frontActive = false,
    suspended = false, siteKey = nil, result = false,
}

function Overlord.Outpost:IsPlayerInOutpostGeometry(site)
    if not site or not site.center then return false end
    local siteKey = site.siteKey or site.id
    local now = GetTime()
    local contextKey, contextAt, frontActive, suspended = GetOutpostSpatialCacheContext()
    local cacheAge = now - outpostGeomCache.at
    if cacheAge >= 0 and cacheAge <= OUTPOST_SPATIAL_SAMPLE_CACHE_SEC
        and outpostGeomCache.contextKey == contextKey
        and outpostGeomCache.contextAt == contextAt
        and outpostGeomCache.frontActive == frontActive
        and outpostGeomCache.suspended == suspended
        and outpostGeomCache.siteKey == siteKey then
        return outpostGeomCache.result
    end
    local onMap, resolvedSite = self:IsPlayerOnOutpostMap()
    if not onMap then
        outpostGeomCache.at = now
        outpostGeomCache.contextKey = contextKey
        outpostGeomCache.contextAt = contextAt
        outpostGeomCache.frontActive = frontActive
        outpostGeomCache.suspended = suspended
        outpostGeomCache.siteKey = siteKey
        outpostGeomCache.result = false
        return false
    end
    local resolvedKey = resolvedSite and (resolvedSite.siteKey or resolvedSite.id)
    if resolvedKey and siteKey and resolvedKey ~= siteKey then
        outpostGeomCache.at = now
        outpostGeomCache.contextKey = contextKey
        outpostGeomCache.contextAt = contextAt
        outpostGeomCache.frontActive = frontActive
        outpostGeomCache.suspended = suspended
        outpostGeomCache.siteKey = siteKey
        outpostGeomCache.result = false
        return false
    end
    site = resolvedSite or site
    local result = false
    local mapID = self:GetGeometryMapID(site)
    if mapID then
        local ok2, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
        if ok2 and pos then
            local ok3, px, py = pcall(pos.GetXY, pos)
            if ok3 and px then
                px, py = px * 100, py * 100
                local ar = GetMapAspectRatio(mapID)
                for _, sq in ipairs(self:GetOutpostSquares(site)) do
                    if pointInSquare(px, py, sq[1], sq[2], sq[3], ar) then
                        result = true
                        break
                    end
                end
            end
        end
    end
    outpostGeomCache.at = now
    outpostGeomCache.contextKey = contextKey
    outpostGeomCache.contextAt = contextAt
    outpostGeomCache.frontActive = frontActive
    outpostGeomCache.suspended = suspended
    outpostGeomCache.siteKey = siteKey
    outpostGeomCache.result = result
    return result
end

function Overlord.Outpost:EnsureDB()
    OverlordDB = OverlordDB or {}
    -- Journal d'annonces non verifiees (essai 1.5.1, retire) : nettoyer les sauvegardes.
    OverlordDB.outpostClaimLog = nil
    if Overlord.FortressUsesOutposts and not OverlordDB.fortressOutpostSchema then
        -- User-requested removal: do not turn daily siege awards into captures.
        -- The new fortress sites begin neutral; existing outposts are untouched.
        for key in pairs(OverlordDB) do
            if type(key) == "string" and key:match("^guildKeep") then OverlordDB[key] = nil end
        end
        OverlordDB.fortressOutpostSchema = 1
    end
    if type(OverlordDB.outposts) ~= "table" then OverlordDB.outposts = {} end
    if initializedOutpostDb == OverlordDB
        and initializedOutpostRows == OverlordDB.outposts then return end
    for key in pairs(Overlord.OutpostSites) do
        local st = OverlordDB.outposts[key]
        if type(st) ~= "table" then
            st = defaultState()
            OverlordDB.outposts[key] = st
        end
        -- Frontiere SavedVariables : sanitation unique par identite de DB. Les
        -- mutations live passent deja par les normaliseurs Outpost/SyncOutpost.
        sanitizeOutpostState(st, siteByKey[key])
    end
    initializedOutpostDb = OverlordDB
    initializedOutpostRows = OverlordDB.outposts
end

function Overlord.Outpost:GetState(siteKey)
    self:EnsureDB()
    local st = OverlordDB.outposts[siteKey]
    if not st then
        st = defaultState()
        OverlordDB.outposts[siteKey] = st
    end
    return st
end

function Overlord.Outpost:MarkDirty()
    -- Un heartbeat OP modifie l'etat territorial, pas le classement. Le brancher sur
    -- Leaderboard:MarkDirty invalidait le tri et le snapshot top-150
    -- toutes les cinq secondes pendant une capture. Les vraies mutations LO/LOC/OC
    -- se marquent deja dans leurs methodes Leaderboard respectives.
    if Overlord.MarkDirty then Overlord:MarkDirty() end
end

function Overlord.Outpost:SaveOutposts()
    self:EnsureDB()
    -- Autosave differee (MarkDirty + ticker 30 s) : evite SaveState() complet a chaque OP recu.
    if Overlord.MarkDirty then Overlord:MarkDirty() end
end

function Overlord.Outpost:GetBaseHoldTimeRequired(site)
    return math.max(1, math.floor(tonumber(site and site.holdTimeRequired)
        or OUTPOST_CAPTURE_SECONDS))
end

function Overlord.Outpost:GetMinimumHoldTimeRequired(site)
    local base = self:GetBaseHoldTimeRequired(site)
    local constants = Overlord.RessourcesConstants or {}
    local reduction = math.max(0, tonumber(constants.REINFORCE_REDUCTION) or 60)
    local minimum = math.max(1, tonumber(constants.REINFORCE_MIN_HOLD) or 30)
    return math.max(minimum, base - reduction)
end

-- Le reseau ne peut choisir qu'entre le contrat canonique et sa variante -60 s.
-- Toute autre duree retombe sur la valeur canonique (anti-spoof / SavedVariables).
function Overlord.Outpost:NormalizeHoldTimeRequired(value, site)
    local base = self:GetBaseHoldTimeRequired(site)
    local reduced = self:GetMinimumHoldTimeRequired(site)
    value = tonumber(value)
    if value and value == math.floor(value) and value == reduced then return reduced end
    return base
end

function Overlord.Outpost:GetDefaultHoldTimeRequired(st, site)
    return self:NormalizeHoldTimeRequired(st and st.holdTimeRequired, site)
end

-- L'assaut peut commencer des la prise precedente. Sa finale doit toujours
-- respecter au moins le plus court contrat legal (attaque d'or) depuis cette prise.
function Overlord.Outpost:IsRecaptureTerminalAllowed(st, captureTs, site)
    if not st then return false end
    local baseClaimedAt = 0
    if st.status == "held" then
        baseClaimedAt = math.floor(tonumber(st.claimedAt) or 0)
    elseif st.status == "in_progress" then
        baseClaimedAt = math.floor(tonumber(st.previousClaimedAt) or 0)
    end
    if baseClaimedAt <= 0 then return true end
    captureTs = math.floor(tonumber(captureTs) or (Overlord.ServerNow and Overlord.ServerNow() or time()))
    return captureTs >= baseClaimedAt + self:GetMinimumHoldTimeRequired(site)
end

local function ResolveStrategicOutpostSiteKey(zone)
    local zoneId = zone and zone.id
    if not zoneId or zoneId == "" then return nil end
    local cached = strategicSiteKeyByZoneId[zoneId]
    if cached == false then return nil end
    if cached then return cached end
    local front
    if Overlord.Fronts and Overlord.Fronts.GetZone then
        local _, resolvedFront = Overlord.Fronts:GetZone(zoneId)
        front = resolvedFront
    end
    local siteKey = front and front.id
    if not siteKey or not siteByKey[siteKey] then
        strategicSiteKeyByZoneId[zoneId] = false
        return nil
    end
    strategicSiteKeyByZoneId[zoneId] = siteKey
    return siteKey
end

-- Bonus strategique de l'avant-poste du front : une tentative ennemie sur un
-- point normal demande 30 s de plus. La valeur est lue une seule fois au debut
-- de la vague puis voyage dans holdTimeRequired, comme Renfort/Barricade.
function Overlord.Outpost:GetZoneCapturePenaltySeconds(zone, attackingFaction)
    if not zone or zone.isCapital
        or (attackingFaction ~= "Alliance" and attackingFaction ~= "Horde") then
        return 0
    end
    local siteKey = ResolveStrategicOutpostSiteKey(zone)
    if not siteKey then return 0 end
    local st = self:GetState(siteKey)
    if not st then return 0 end
    if st.status == "held" and self:IsOutpostStateAwaitingNetworkSnapshot(st) then
        return 0
    end
    local _, ownerFaction = self:GetOutpostDisplayTenant(st, siteKey)
    if ownerFaction and ownerFaction ~= attackingFaction then
        return OUTPOST_ZONE_CAPTURE_PENALTY_SECONDS
    end
    return 0
end

function Overlord.Outpost:GetLocalPlayerGuild()
    local guild = GetGuildInfo and GetGuildInfo("player")
    return sanitizeGuildName(guild or "")
end

function Overlord.Outpost:GetKnownGuildFaction(guild)
    guild = sanitizeGuildName(guild or "")
    if guild == "" then return nil end
    local lb = Overlord.Leaderboard
    if lb and lb.guildFactionCache then
        local fac = lb.guildFactionCache[guild:lower()]
        if fac == "Alliance" or fac == "Horde" then return fac end
    end
    return nil
end

function Overlord.Outpost:GetEffectiveGuildFaction(guild, fallbackFaction)
    local known = self:GetKnownGuildFaction(guild)
    if known then return known end
    if fallbackFaction == "Alliance" or fallbackFaction == "Horde" then return fallbackFaction end
    return nil
end

function Overlord.Outpost:IsOutpostStateAwaitingNetworkSnapshot(st)
    if not st or st.status ~= "held" then return false end
    if sanitizeGuildName(st.ownerGuild or "") == "" then return false end
    if st._loginSyncUnconfirmed then return true end
    if (tonumber(st.updatedAt) or 0) > 0 then return false end
    if (tonumber(st.claimedAt) or 0) > 0 then return false end
    return true
end

function Overlord.Outpost:PlayerGuildOwnsOutpost(st)
    if not st or st.status ~= "held" then return false end
    local g = self:GetLocalPlayerGuild()
    return g ~= "" and g == sanitizeGuildName(st.ownerGuild or "")
end

function Overlord.Outpost:IsPlayerOutpostAssailant(st)
    if not st or st.status ~= "in_progress" then return false end
    local guild = self:GetLocalPlayerGuild()
    if guild == "" then return false end
    if sanitizeGuildName(st.ownerGuild or "") ~= guild then return false end
    if st.ownerFaction and Overlord.PlayerFaction and st.ownerFaction ~= Overlord.PlayerFaction then
        return false
    end
    return true
end

function Overlord.Outpost:CanPlayerContestOutpost(st)
    local playerGuild = self:GetLocalPlayerGuild()
    if playerGuild == "" then return false end
    if not st or st.status ~= "held" then return false end
    -- La faction du joueur local est CERTAINE (client WoW) : jamais surchargee par le vote.
    local guildFaction = Overlord.PlayerFaction or self:GetKnownGuildFaction(playerGuild)
    if not guildFaction or not st.ownerFaction then return false end
    return guildFaction ~= st.ownerFaction
end

function Overlord.Outpost:IsPlayerDefendingHeldOutpost(st)
    if not st or st.status ~= "held" then return false end
    local pf = Overlord.PlayerFaction
    if not pf or not st.ownerFaction or pf ~= st.ownerFaction then return false end
    return true
end

-- site: a fortress's assault is judged stale on its own hold time (600 s), not an outpost's.
function Overlord.Outpost:CanPlayerAssaultOutpostState(st, site)
    if not st then return false end
    local guild = self:GetLocalPlayerGuild()
    if guild == "" or not Overlord.PlayerFaction then return false end
    if st.status == "neutral" then return true end
    if st.status == "held" then
        return self:CanPlayerContestOutpost(st)
    end
    if st.status == "in_progress" and self:IsObserverOutpostCaptureStale(st, site) then
        -- Le bail d'affichage distant a expire. Gameplay local : raisonner sur
        -- son socle stable sans diffuser de faux revert observateur.
        local previousFaction = st.previousOwnerFaction
        if not previousFaction then return true end
        return previousFaction ~= Overlord.PlayerFaction
    end
    return false
end

function Overlord.Outpost:CanPlayerStartCapture(st, site)
    return self:CanPlayerAssaultOutpostState(st, site)
end

function Overlord.Outpost:GetOutpostDisplayTenant(st, siteKey)
    if not st then return "", nil end
    if st.status == "held" then
        return sanitizeGuildName(st.ownerGuild or ""), st.ownerFaction
    end
    if st.status == "in_progress" then
        return sanitizeGuildName(st.previousOwnerGuild or ""), st.previousOwnerFaction
    end
    return "", nil
end

local function outpostTowerAtlasForFaction(fac)
    if fac == "Alliance" then return "Warfronts-BaseMapIcons-Alliance-Tower" end
    if fac == "Horde" then return "Warfronts-BaseMapIcons-Horde-Tower" end
    return nil
end

-- Leaderboard : icone tour (comme les nodes de zone, pas MainHall des fortins).
function Overlord.Outpost:GetMainHallAtlasForFaction(fac, site)
    if site and site.isFortress then
        if fac == "Alliance" then return "Warfronts-BaseMapIcons-Alliance-MainHall" end
        if fac == "Horde" then return "Warfronts-BaseMapIcons-Horde-MainHall" end
        return nil
    end
    return outpostTowerAtlasForFaction(fac)
end

function Overlord.Outpost:GetOutpostMapIconAtlas(st, site, displayMapID)
    local neutral = site and site.isFortress
        and "Warfronts-BaseMapIcons-Empty-MainHall" or OUTPOST_NEUTRAL_ATLAS
    if not st then return neutral end
    local faction
    if st.status == "held" then
        faction = st.ownerFaction
    elseif st.status == "in_progress" then
        faction = st.previousOwnerFaction
        if not self:IsObserverOutpostCaptureStale(st, site) then
            faction = faction or st.ownerFaction
        end
    end
    return self:GetMainHallAtlasForFaction(faction, site) or neutral
end

function Overlord.Outpost:GetOutpostIconVertexColor(st, site, displayMapID)
    if not st then return 0.65, 0.65, 0.7 end
    if st.status == "in_progress" then
        if self:IsObserverOutpostCaptureStale(st, site) then
            if sanitizeGuildName(st.previousOwnerGuild or "") ~= "" then
                return 1, 1, 1
            end
            return 0.65, 0.65, 0.7
        end
        -- Conteste (rouge) vs capture qui progresse (or), comme fortins et zones warfront.
        if st.isContested then
            return 1, 0.35, 0.15
        end
        return 1, 0.82, 0
    end
    if st.status == "held" then
        return 1, 1, 1
    end
    return 0.65, 0.65, 0.7
end

local function PollIfOutpostStateNeedsCatchup(st)
    if not st or not Overlord.Sync or not Overlord.Sync.PollIfStaleObserverOutpost then return end
    local ts = tonumber(st.updatedAt) or 0
    if st.status == "in_progress" then
        if ts <= 0 then
            Overlord.Sync:PollIfStaleObserverOutpost(999)
        end
        return
    end
    if st.status == "held" and Overlord.Outpost:IsOutpostStateAwaitingNetworkSnapshot(st) then
        Overlord.Sync:PollIfStaleObserverOutpost(999)
        return
    end
    if st.status ~= "neutral" then return end
    if ts > 0 or (st.ownerGuild or "") ~= "" or (tonumber(st.claimedAt) or 0) > 0 then return end
    Overlord.Sync:PollIfStaleObserverOutpost(999)
end

-- Un OP distant n'est qu'une observation. Le dernier heartbeat contient deja
-- la progression acquise ; son delai maximal restant vaut donc req - hold, et
-- non une nouvelle duree complete de cinq minutes a partir du dernier paquet.
-- Cette expiration est d'abord une vue UI : aucun observateur ne fabrique ni
-- ne diffuse un etat final, ce qui conserve le correctif de convergence 7.2.2.
function Overlord.Outpost:IsObserverOutpostCaptureStale(st, site, now)
    if not st or st.status ~= "in_progress" then return false end
    if st.holdAuthorityLocal and (st.isHolding or st.isPaused) then return false end
    local ts = tonumber(st.updatedAt) or 0
    if ts <= 0 then return true end
    now = tonumber(now) or (Overlord.ServerNow and Overlord.ServerNow() or time())
    local age = math.max(0, now - ts)
    local req = self:GetDefaultHoldTimeRequired(st, site)
    local hold = math.max(0, math.min(tonumber(st.holdTimeElapsed) or 0, req))
    local remaining = math.max(0, req - hold)
    return age > remaining + OUTPOST_OBSERVER_STALE_BUFFER
end

-- The holder's line: the guild holding the site, also during an assault (the assault is a line
-- of its own, IsOutpostCaptureLive), else "Unclaimed".
function Overlord.Outpost:GetOutpostMapSubtitle(st, site, displayMapID)
    if not st or not site then return (L and L.OUTPOST_NEUTRAL) or "Unclaimed" end
    if st.status == "in_progress" then
        local previousGuild = sanitizeGuildName(st.previousOwnerGuild or "")
        if previousGuild ~= "" then return previousGuild end
        return (L and L.OUTPOST_NEUTRAL) or "Unclaimed"
    end
    if st.status == "held" then
        local g = sanitizeGuildName(st.ownerGuild or "")
        if g ~= "" then return g end
    end
    return (L and L.OUTPOST_NEUTRAL) or "Unclaimed"
end

function Overlord.Outpost:IsOutpostCaptureLive(st, site)
    return st ~= nil and st.status == "in_progress" and not self:IsObserverOutpostCaptureStale(st, site)
end

function Overlord.Outpost:ShouldShowInProgressOnMap(st, site, mapID)
    if not st or st.status ~= "in_progress" then return false end
    if self:IsObserverOutpostCaptureStale(st, site) then return false end
    mapID = mapID or self:GetPlayerMapID()
    return self:IsOutpostSiteDisplayMap(mapID, site)
end

-- Pin projete sur carte parente ou continent (EK / Kalimdor), pas sur la carte detail du site.
function Overlord.Outpost:ShouldProjectOutpostPinOnMap(site, projectionMapID)
    if site and site.isFortress then return false end
    if not site or not projectionMapID or not site.mapID then return false end
    if projectionMapID == site.mapID then return false end
    if site.mapIDs and site.mapIDs[projectionMapID] then return false end
    local fronts = Overlord.Fronts
    if site.frontId and fronts and fronts.IsFrontClosed and fronts:IsFrontClosed(site.frontId) then return false end
    if site.regionalMapIDs and site.regionalMapIDs[projectionMapID] then return true end
    local MM = Overlord.MapMarkers
    if not MM then return false end
    local kalID = MM.ResolveKalimdorMapID and MM:ResolveKalimdorMapID()
    if kalID and projectionMapID == kalID and site.regionalMapIDs then return true end
    if MM.IsEKMap and MM:IsEKMap(projectionMapID) and not site.regionalMapIDs then return true end
    return false
end

function Overlord.Outpost:GetLocalOutpostContestState(site)
    if not site or not self:IsPlayerInOutpostGeometry(site) then return nil end
    if Overlord.ZoneControl and Overlord.ZoneControl.IsPlayerInNonCaptureStateForSync
        and Overlord.ZoneControl:IsPlayerInNonCaptureStateForSync() then
        return nil
    end
    if UnitIsDead("player") or UnitIsGhost("player") then return nil end
    if not Overlord.OutpostControl or not Overlord.OutpostControl.GetNearbyOutpostPlayerCounts then
        return nil
    end
    local friendlyCount, enemyCount = Overlord.OutpostControl:GetNearbyOutpostPlayerCounts(site)
    friendlyCount = tonumber(friendlyCount)
    enemyCount = tonumber(enemyCount)
    if not friendlyCount or not enemyCount then return nil end
    return enemyCount > 0 and enemyCount >= friendlyCount, friendlyCount, enemyCount
end

function Overlord.Outpost:ShouldApplyRemoteOutpostHold(st, siteKey, ht, fromSync, remoteTs)
    if not fromSync or not st then return true, ht end
    ht = tonumber(ht) or 0
    remoteTs = tonumber(remoteTs) or 0
    local localTs = tonumber(st.updatedAt) or 0
    if remoteTs > 0 and localTs > 0 and remoteTs < localTs then
        return false, ht
    end
    if st.holdAuthorityLocal and (st.isPaused or st.isContested) then
        return false, ht
    end
    local site = self:GetSite(siteKey)
    if st.holdAuthorityLocal and st.isHolding and site and self:IsPlayerInOutpostGeometry(site) then
        local req = self:GetDefaultHoldTimeRequired(st, site)
        local timeInZone = st.holdStartTime and (GetTime() - st.holdStartTime) or 0
        if timeInZone < 1 then timeInZone = 5 end
        local maxAllowed = math.min(timeInZone + 15, math.max(req - 1, 0))
        return true, math.max(tonumber(st.holdTimeElapsed) or 0, math.min(ht, maxAllowed))
    end
    if site and st.status == "in_progress" and st.ownerFaction and Overlord.PlayerFaction
        and st.ownerFaction ~= Overlord.PlayerFaction then
        local localContested, friendlyCount, enemyCount = self:GetLocalOutpostContestState(site)
        if localContested ~= nil and (friendlyCount or 0) >= (enemyCount or 0) then
            return false, ht
        end
    end
    if not self:IsPlayerOutpostAssailant(st) then
        return true, ht
    end
    local req = self:GetDefaultHoldTimeRequired(st, site)
    local timeInZone = st.holdStartTime and (GetTime() - st.holdStartTime) or 0
    if timeInZone < 1 then timeInZone = 5 end
    local maxAllowed = math.min(timeInZone + 15, math.max(req - 1, 0))
    return true, math.max(tonumber(st.holdTimeElapsed) or 0, math.min(ht, maxAllowed))
end

function Overlord.Outpost:CaptureStateToZoneView(st, site)
    if not st then return nil end
    local req = self:GetDefaultHoldTimeRequired(st, site)
    local zStatus = "available"
    if st.status == "held" then zStatus = "captured"
    elseif st.status == "in_progress" then zStatus = "in_progress" end
    return {
        id = (site and site.id) or (site and site.siteKey) or "outpost",
        status = zStatus,
        owner = st.ownerFaction,
        holdTimeElapsed = tonumber(st.holdTimeElapsed) or 0,
        holdTimeRequired = req,
        capturedTime = (tonumber(st.claimedAt) or 0) > 0 and tonumber(st.claimedAt) or 0,
        updatedAt = tonumber(st.updatedAt) or 0,
        previousOwner = st.previousOwnerFaction,
        isCapital = false,
        isHolding = st.isHolding or false,
        isPaused = st.isPaused or false,
    }
end

function Overlord.Outpost:ApplyOutpostRestoreZoneView(st, view, site)
    if not st or not view then return end
    -- This adapter also restores offline observations. Preserve their timestamp:
    -- an inferred state at login must not supersede events that happened offline.
    -- RevertCapture dates actual local abandon events at the producer instead.
    st.isHolding = false
    st.isPaused = false
    st.isContested = false
    st.holdAuthorityLocal = false
    st.holdStartTime = nil
    local req = self:GetDefaultHoldTimeRequired(st, site)
    st.holdTimeElapsed = math.min(tonumber(view.holdTimeElapsed) or 0, req)
    -- (2.2.2) "captured" here only ever means "back to the previous tenant": an assault seen
    -- at its required hold (or our own hold cut at 300/300) is no signed capture, so with no
    -- previous tenant the site goes neutral; the ledger and the map tell who holds it.
    -- Before, a /reload showed an unsigned holder nobody else saw, polled all week.
    local previousTenant = sanitizeGuildName(st.previousOwnerGuild or "") ~= "" and st.previousOwnerFaction
    if view.status == "captured" and previousTenant then
        st.status = "held"
        local pg = sanitizeGuildName(st.previousOwnerGuild or "")
        if pg ~= "" and st.previousOwnerFaction then
            st.ownerGuild = pg
            st.ownerFaction = st.previousOwnerFaction
        else
            st.ownerFaction = view.owner
        end
        st.holdTimeElapsed = 0
        local prevCa = math.floor(tonumber(st.previousClaimedAt) or 0)
        if prevCa > 0 then
            st.claimedAt = prevCa
            st.expiresAt = 0
        end
        local previousPool = normalizeOutpostPoolTag(st.previousOwnerPool)
        if previousPool ~= "" then st.pool = previousPool end
        st.previousOwnerGuild = ""
        st.previousOwnerFaction = nil
        st.previousClaimedAt = 0
        st.previousExpiresAt = 0
        st.previousOwnerPool = ""
    elseif view.status == "in_progress" then
        st.status = "in_progress"
        st.ownerFaction = view.owner
    else
        st.status = "neutral"
        st.ownerGuild = ""
        st.ownerFaction = nil
        st.holdTimeElapsed = 0
        st.previousOwnerGuild = ""
        st.previousOwnerFaction = nil
        st.previousClaimedAt = 0
        st.previousExpiresAt = 0
        st.previousOwnerPool = ""
    end
end

local function RestoreInterruptedOutpostCapture(st, site, wasInProgress)
    if not st or not site or not Overlord.Zones then return end
    local view = Overlord.Outpost:CaptureStateToZoneView(st, site)
    if not view then return end
    if wasInProgress or st.status == "in_progress" then
        Overlord.Zones:RestoreInProgressAfterOffline(view)
        Overlord.Outpost:ApplyOutpostRestoreZoneView(st, view, site)
    end
end

-- One front per day: the outpost of a front holds nothing taken on another day than its front's.
function Overlord.Outpost:DropClosedDays()
    local fronts = Overlord.Fronts
    if not fronts or not fronts.IsFactDateOpen then return end
    for key, site in pairs(Overlord.OutpostSites or {}) do
        local st = site.frontId and self:GetState(key)
        if st and st.status == "in_progress" and fronts:IsFrontClosed(site.frontId) and not st.holdAuthorityLocal then
            self:ApplyOutpostRestoreZoneView(st, { status = "captured" }, site)
        end
        -- (An assault still on: whoever held it since a closed day is not given it back.)
        if st and st.status == "in_progress" and (tonumber(st.previousClaimedAt) or 0) > 0
            and fronts:IsFactDateOpen(site.frontId, st.previousClaimedAt) == false then
            st.previousOwnerGuild, st.previousOwnerFaction = "", nil
            st.previousClaimedAt, st.previousExpiresAt, st.previousOwnerPool = 0, 0, ""
        end
        if st and st.status == "held" and fronts:IsFactDateOpen(site.frontId, st.claimedAt) == false then
            for field in pairs(st) do st[field] = nil end
            for field, value in pairs(defaultState()) do st[field] = value end
        end
    end
end

function Overlord.Outpost:RestoreOutposts()
    self:EnsureDB()
    local loginSyncUnconfirmed = Overlord.IsCaptureSyncGateActive and Overlord:IsCaptureSyncGateActive()
    for key in pairs(Overlord.OutpostSites) do
        local saved = OverlordDB.outposts[key]
        local site = siteByKey[key]
        local st = self:GetState(key)
        local wasInProgress = saved and saved.status == "in_progress"
        if saved then
            for k, v in pairs(saved) do
                if k ~= "isHolding" and k ~= "isPaused" and k ~= "holdAuthorityLocal" and k ~= "holdStartTime" then
                    st[k] = v
                end
            end
        end
        st.isHolding = false
        st.isPaused = false
        st.holdAuthorityLocal = false
        st.holdStartTime = nil
        if wasInProgress or st.status == "in_progress" then
            RestoreInterruptedOutpostCapture(st, site, wasInProgress)
        end
        sanitizeOutpostState(st, site)
        if loginSyncUnconfirmed and st.status == "held" and sanitizeGuildName(st.ownerGuild or "") ~= "" then
            local claimedAt = math.floor(tonumber(st.claimedAt) or 0)
            local campaignStart = Overlord.Leaderboard and Overlord.Leaderboard.GetCurrentCampaignStart
                and Overlord.Leaderboard:GetCurrentCampaignStart() or (OverlordDB.lastResetTimestamp or 0)
            if claimedAt <= 0 or claimedAt < (tonumber(campaignStart) or 0) then
                st._loginSyncUnconfirmed = true
                st.updatedAt = 0
            end
        else
            st._loginSyncUnconfirmed = nil
        end
    end
    self:DropClosedDays()
end

function Overlord.Outpost:ResetOutpostsForCampaign()
    self:EnsureDB()
    for key in pairs(Overlord.OutpostSites) do
        OverlordDB.outposts[key] = defaultState()
    end
    if OverlordDB.outpostTenants then wipe(OverlordDB.outpostTenants) end
    if OverlordDB.outpostCaptureCounts then wipe(OverlordDB.outpostCaptureCounts) end
    -- The LOC snapshot is rebuilt from the emptied tables (otherwise the rows of
    -- the past week were still served until the first capture).
    if Overlord.Leaderboard and Overlord.Leaderboard.RequestOutpostLedgerRebuild then
        if Overlord.Leaderboard.ResetOutpostLedgerCounters then Overlord.Leaderboard:ResetOutpostLedgerCounters() end
        Overlord.Leaderboard:RequestOutpostLedgerRebuild()
    end
    -- Pastilles, carte et HUD fortin : plus d'ancien tenant affiche apres le reset.
    -- Passe generique (carte, minimap, HUD) puis HUD forteresse, forcees : un
    -- rafraichissement recent ne doit pas faire sauter celui du reset.
    if self.RefreshOutpostPresentation then
        pcall(self.RefreshOutpostPresentation, self, nil, true)
        for key, site in pairs(Overlord.OutpostSites) do
            if site and site.isFortress then
                pcall(self.RefreshOutpostPresentation, self, key, true)
                break
            end
        end
    end
end

function Overlord.Outpost:IsCaptureTakeoverAllowed(st, guild, faction, captureTs, site)
    if not st or not faction then return false end
    guild = sanitizeGuildName(guild or "")
    if guild == "" then return false end
    -- Faction declaree du capturant d'abord, vote heuristique en secours (anti-homonymie),
    -- meme regle que GuildKeep:IsCaptureTakeoverAllowed.
    local effectiveFaction = (faction == "Alliance" or faction == "Horde")
        and faction or self:GetKnownGuildFaction(guild)
    if not effectiveFaction then return false end
    if not self:IsRecaptureTerminalAllowed(st, captureTs, site) then return false end
    if st.status == "held" then
        local tg = sanitizeGuildName(st.ownerGuild or "")
        if tg ~= "" and guild == tg then return false end
        if tg ~= "" and st.ownerFaction == effectiveFaction and guild ~= tg then return false end
    elseif st.status == "in_progress" then
        local pg = sanitizeGuildName(st.previousOwnerGuild or "")
        local pf = st.previousOwnerFaction
        if pg ~= "" and guild == pg then return false end
        if pg ~= "" and pf == effectiveFaction and guild ~= pg then return false end
        if st.ownerFaction == effectiveFaction and pg ~= "" and pf == effectiveFaction then return false end
    end
    return true
end

function Overlord.Outpost:CompleteCapture(siteKey, guild, faction, captureTs, capturePool, suppressLeaderboard, capturerName)
    local st = self:GetState(siteKey)
    local now = (captureTs and captureTs > 0) and captureTs
        or (Overlord.ServerNow and Overlord.ServerNow() or time())
    if not self:IsCaptureTakeoverAllowed(st, guild, faction, now, self:GetSite(siteKey)) then return false end
    local newGuild = sanitizeGuildName(guild or "")
    capturePool = normalizeOutpostPoolTag(capturePool)
    if capturePool == "" then capturePool = currentOutpostPoolTag() end
    if capturePool == "" then return false end
    -- 1.7.2: a capture without the character who made it is not a capture (the
    -- network only accepts a claim its capturer made himself, see SyncOutpost).
    local heldCapturer = self:NormalizeHeldCapturerName(capturerName)
    if not heldCapturer then return false end
    -- The tenant this capture takes the site from: its guild hears of the loss whatever the
    -- other-guilds option (a final heard by OC named only the new tenant, hidden since 2.3.0).
    local lostTenant = sanitizeGuildName((st.status == "held" and st.ownerGuild)
        or (st.status == "in_progress" and st.previousOwnerGuild) or "")
    st.status = "held"
    st.ownerGuild = newGuild
    st.ownerFaction = faction
    self:ClearOpCapturerFields(st)
    st.heldCapturerName = heldCapturer
    -- Le nom ne vaut que pour cette guilde : un changement de proprietaire par un
    -- autre chemin ne retransmet jamais le capteur de l'ancien tenant.
    st.heldCapturerGuild = newGuild
    st.claimedAt = now
    st.expiresAt = 0
    st.holdTimeElapsed = 0
    st.holdTimeRequired = self:GetBaseHoldTimeRequired(self:GetSite(siteKey))
    st.isHolding = false
    st.isPaused = false
    st.isContested = false
    st.holdAuthorityLocal = false
    st.holdStartTime = nil
    st.previousOwnerGuild = ""
    st.previousOwnerFaction = nil
    st.previousClaimedAt = 0
    st.previousExpiresAt = 0
    st.previousOwnerPool = ""
    st._loginSyncUnconfirmed = nil
    st.pool = capturePool
    st.updatedAt = now
    self:SaveOutposts()
    self:MarkDirty()
    if Overlord.SaveState then Overlord:SaveState() end
    self:RefreshOutpostPresentation(siteKey)
    if Overlord.Sync and Overlord.Sync.PrintOutpostCaptureAlert then
        Overlord.Sync:PrintOutpostCaptureAlert(siteKey, st.ownerGuild, faction, now, lostTenant)
    end
    if not suppressLeaderboard and Overlord.Leaderboard and Overlord.Leaderboard.RecordOutpostCapture then
        Overlord.Leaderboard:RecordOutpostCapture(siteKey, st.ownerGuild, faction, now, capturePool, heldCapturer)
    end
    return true
end

-- A held site still waiting for its network snapshot (login): the periodic
-- targeted pull is then never skipped. An assault only observed is not listed:
-- its quiet end is covered by the bounded probes of TickMaintenance.
-- (2.5.3) Not a pure question any more: the map takes its own ledger's tenant here
-- (local, no packet; its only caller, the periodic map catch-up, is cut in instances).
function Overlord.Outpost:HasStateAwaitingNetwork()
    local lb = Overlord.Leaderboard
    local waiting = false
    for key in pairs(Overlord.OutpostSites) do
        local st = self:GetState(key)
        if st.status == "held" and self:IsOutpostStateAwaitingNetworkSnapshot(st) then waiting = true end
        -- The ledger learned a capture (history round) whose held state the map
        -- still lacks (a capturer gone offline never re-announces it): a few pulls
        -- per such tenant, never an endless one (a live assault may outlast them).
        local aheadTs = lb and lb.OutpostLedgerAheadOfMap and lb:OutpostLedgerAheadOfMap(key, st) or nil
        -- (2.5.3) The ledger itself is the tenant the map takes first, locally; a pull
        -- is left only for a tenant the map cannot take yet (a live assault on it).
        if aheadTs and Overlord.Sync and Overlord.Sync.FollowOutpostLedgerTenant
            and Overlord.Sync:FollowOutpostLedgerTenant(key) then
            st = self:GetState(key)
            aheadTs = lb:OutpostLedgerAheadOfMap(key, st)
        end
        if aheadTs then
            local pulls = ledgerAheadPulls[key]
            if not pulls or pulls.claimedAt ~= aheadTs then
                pulls = { claimedAt = aheadTs, count = 0 }
                ledgerAheadPulls[key] = pulls
            end
            if pulls.count < OUTPOST_LEDGER_AHEAD_PULLS_MAX then
                pulls.count = pulls.count + 1
                waiting = true
            end
        end
    end
    return waiting
end

-- 1.7.2 one-shot: site states of the release week name no capturer and cannot be
-- re-announced; they restart as never-touched neutral. Live captures come back
-- from the network (every accepted claim is newer than the ledger cut-off).
function Overlord.Outpost:PurgeStatesForCapturerLedger(states, cutoffTs)
    if type(states) ~= "table" then return 0 end
    cutoffTs = math.floor(tonumber(cutoffTs) or 0)
    local purged = 0
    for key in pairs(Overlord.OutpostSites) do
        local st = states[key]
        local stamp = type(st) == "table"
            and math.max(tonumber(st.claimedAt) or 0, tonumber(st.updatedAt) or 0) or 0
        -- Only the states of the release week (stamped within the 7 days before the
        -- cut-off), or an active state that could never be re-announced (no stamp).
        local releaseWeek = stamp > 0 and stamp <= cutoffTs and cutoffTs - stamp < 604800
        if type(st) == "table" and (releaseWeek
            or (stamp <= 0 and (st.status ~= "neutral" or (st.ownerGuild or "") ~= ""))) then
            local fresh = defaultState()
            for k in pairs(st) do st[k] = nil end
            for k, v in pairs(fresh) do st[k] = v end
            purged = purged + 1
        end
    end
    return purged
end

-- Puts the tenant we knew back after an observed assault ended without a capture
-- (the packet must be newer than the assault we hold: a stale copy of the tenant
-- never cancels an assault). With a guild, a faction and a time, only that exact
-- previous tenant is restored.
function Overlord.Outpost:RestorePreviousTenant(siteKey, st, guild, faction, claimedAt, remoteTs)
    if not st or st.status ~= "in_progress" then return false end
    if st.holdAuthorityLocal and (st.isHolding or st.isPaused) then return false end
    remoteTs = math.floor(tonumber(remoteTs) or 0)
    if remoteTs <= math.floor(tonumber(st.updatedAt) or 0) then return false end
    local previousGuild = sanitizeGuildName(st.previousOwnerGuild or "")
    if previousGuild == "" or not st.previousOwnerFaction then return false end
    local previousClaimedAt = math.floor(tonumber(st.previousClaimedAt) or 0)
    if guild ~= nil then
        if sanitizeGuildName(guild) ~= previousGuild or faction ~= st.previousOwnerFaction
            or math.floor(tonumber(claimedAt) or 0) ~= previousClaimedAt then return false end
    end
    st.status = "held"
    st.ownerGuild = previousGuild
    st.ownerFaction = st.previousOwnerFaction
    st.claimedAt = previousClaimedAt
    st.expiresAt = math.floor(tonumber(st.previousExpiresAt) or 0)
    local previousPool = normalizeOutpostPoolTag(st.previousOwnerPool)
    if previousPool ~= "" then st.pool = previousPool end
    st.holdTimeElapsed = 0
    st.holdTimeRequired = self:GetBaseHoldTimeRequired(self:GetSite(siteKey))
    st.isHolding, st.isPaused, st.isContested = false, false, false
    st.holdAuthorityLocal, st.holdStartTime = false, nil
    st.previousOwnerGuild, st.previousOwnerFaction = "", nil
    st.previousClaimedAt, st.previousExpiresAt, st.previousOwnerPool = 0, 0, ""
    self:ClearOpCapturerFields(st)
    if sanitizeGuildName(st.heldCapturerGuild or "") ~= previousGuild then
        st.heldCapturerName, st.heldCapturerGuild = nil, nil
    end
    st.updatedAt = remoteTs
    self:SaveOutposts()
    self:MarkDirty()
    self:RefreshOutpostPresentation(siteKey)
    return true
end

-- The ledger holds this capture as the newest tenant of the site: the map takes it
-- as is (a capture missed in between may make the plain merge refuse it).
function Overlord.Outpost:AdoptLedgerTenant(siteKey, st, remote)
    if not st or not remote or remote.status ~= "held" then return false end
    if st.holdAuthorityLocal and (st.isHolding or st.isPaused) then return false end
    local guild = sanitizeGuildName(remote.ownerGuild or "")
    local claimedAt = math.floor(tonumber(remote.claimedAt) or 0)
    if guild == "" or (remote.ownerFaction ~= "Alliance" and remote.ownerFaction ~= "Horde")
        or claimedAt <= 0 then return false end
    st.status = "held"
    st.ownerGuild = guild
    st.ownerFaction = remote.ownerFaction
    st.claimedAt = claimedAt
    st.expiresAt = 0
    st.holdTimeElapsed = 0
    st.holdTimeRequired = self:GetBaseHoldTimeRequired(self:GetSite(siteKey))
    st.isHolding, st.isPaused, st.isContested = false, false, false
    st.holdAuthorityLocal, st.holdStartTime = false, nil
    st.previousOwnerGuild, st.previousOwnerFaction = "", nil
    st.previousClaimedAt, st.previousExpiresAt, st.previousOwnerPool = 0, 0, ""
    self:ClearOpCapturerFields(st)
    if sanitizeGuildName(st.heldCapturerGuild or "") ~= guild then
        st.heldCapturerName, st.heldCapturerGuild = nil, nil
    end
    local pool = normalizeOutpostPoolTag(remote.pool)
    if pool ~= "" then st.pool = pool end
    st.updatedAt = math.max(math.floor(tonumber(remote.updatedAt) or 0), claimedAt)
    st._loginSyncUnconfirmed = nil
    sanitizeOutpostState(st, siteByKey[siteKey])
    self:SaveOutposts()
    self:MarkDirty()
    self:RefreshOutpostPresentation(siteKey)
    return true
end

-- (2.8.3) A held site names its take as the ledger keeps it: co-holders who finished the
-- capture together each signed it, and the ledger keeps one signature per take (the
-- earliest, then the smallest name). The map takes that second and that capturer, so
-- every map shows the same; local only, never a packet. An assault under way keeps the
-- tenant it besieges the same way (previousClaimedAt): a release gives back the kept take.
local alignMisses = setmetatable({}, { __mode = "k" })
function Overlord.Outpost:AlignHeldToLedgerTake(siteKey)
    local lb = Overlord.Leaderboard
    if not Overlord.OutpostSites[siteKey] or not lb or not lb.GetOutpostTakeWinner then return false end
    local st = self:GetState(siteKey)
    if not st then return false end
    local besieged = st.status == "in_progress"
    if st.status ~= "held" and not besieged then return false end
    local guild = sanitizeGuildName((besieged and st.previousOwnerGuild or st.ownerGuild) or "")
    local faction = besieged and st.previousOwnerFaction or st.ownerFaction
    local pool = besieged and normalizeOutpostPoolTag(st.previousOwnerPool) or st.pool
    if pool == "" then pool = st.pool end
    local claimedAt = math.floor(tonumber(besieged and st.previousClaimedAt or st.claimedAt) or 0)
    if guild == "" or claimedAt <= 0 then return false end
    local named = st.heldCapturerGuild == guild and st.heldCapturerName or nil
    -- The usual case, in O(1) on every held heartbeat: the ledger keeps the map's own
    -- signature (a kept event has no rival left: the ledger drops them as they come).
    if named and lb.GetOutpostEventCapturer
        and lb:GetOutpostEventCapturer(siteKey, guild, faction, claimedAt, pool) == named then
        return false
    end
    -- A take the ledger does not hold (refused at its caps): looked for once per ledger change.
    local revision = tonumber(lb._outpostLedgerRevision) or 0
    local miss = alignMisses[st]
    if miss and miss.revision == revision and miss.claimedAt == claimedAt and miss.guild == guild then
        return false
    end
    local ts, capturer = lb:GetOutpostTakeWinner(siteKey, guild, faction, claimedAt, pool)
    if not ts then
        alignMisses[st] = { revision = revision, claimedAt = claimedAt, guild = guild }
        return false
    end
    local mapTs = math.min(ts, (Overlord.ServerNow and Overlord.ServerNow() or time()) + 5)
    if mapTs == claimedAt and named == capturer then return false end
    if besieged then st.previousClaimedAt = mapTs else st.claimedAt = mapTs end
    st.heldCapturerName, st.heldCapturerGuild = capturer, guild
    self:SaveOutposts()
    self:MarkDirty()
    self:RefreshOutpostPresentation(siteKey)
    return true
end

function Overlord.Outpost:ApplyRemoteState(siteKey, remote, fromSync)
    local st = self:GetState(siteKey)
    if not st or not remote then return end
    local remoteTs = tonumber(remote.updatedAt) or 0
    local localTs = tonumber(st.updatedAt) or 0
    -- Pendant un assaut, claimedAt vaut 0 par construction : la tenure stable
    -- a comparer aux heartbeats held reste celle de previousClaimedAt.
    local localStableClaimedAt = st.status == "in_progress"
        and math.floor(tonumber(st.previousClaimedAt) or 0)
        or math.floor(tonumber(st.claimedAt) or 0)
    local hadLocalAuthority = st.holdAuthorityLocal and (st.isHolding or st.isPaused)

    -- 1.7.2: a release (neutral) from the network never erases a tenant. A held
    -- site only changes hands by a capture claim; an assault we observed that
    -- ends without a capture gives the site back to the tenant we knew.
    if fromSync and remote.status == "neutral" then
        if st.status == "held" and sanitizeGuildName(st.ownerGuild or "") ~= "" then return false end
        -- (the restoration of the previous tenant is decided by SyncOutpost, which
        -- knows the sender; an unauthorized release changes nothing here)
        if st.status == "in_progress" and not hadLocalAuthority
            and sanitizeGuildName(st.previousOwnerGuild or "") ~= "" then
            return false
        end
    end

    if fromSync and remoteTs > 0 and remoteTs == localTs then
        local remoteStatus, localStatus = tostring(remote.status or ""), tostring(st.status or "")
        local remoteGuild = sanitizeGuildName(remote.ownerGuild or "")
        local localGuild = sanitizeGuildName(st.ownerGuild or "")
        local remoteFac, localFac = tostring(remote.ownerFaction or ""), tostring(st.ownerFaction or "")
        local contentDiffers = remoteStatus ~= localStatus or remoteGuild ~= localGuild
            or remoteFac ~= localFac
        if contentDiffers then
            local rc = math.floor(tonumber(remote.claimedAt) or 0)
            local lc = math.floor(tonumber(st.claimedAt) or 0)
            if rc < lc then return end
            if rc == lc then
                local remoteTie = remoteStatus .. ":" .. remoteGuild:lower() .. ":" .. remoteFac
                local localTie = localStatus .. ":" .. localGuild:lower() .. ":" .. localFac
                if remoteTie >= localTie then return end
            end
            localTs = 0
        end
    end

    if fromSync and hadLocalAuthority and remoteTs > 0 and localTs > remoteTs then
        if remote.status == "held" and sanitizeGuildName(remote.ownerGuild or "") ~= "" then
            local rc = math.floor(tonumber(remote.claimedAt) or 0)
            if rc <= localStableClaimedAt then return false end
        else
            return false
        end
    end

    if fromSync and remote.status == "held" and sanitizeGuildName(remote.ownerGuild or "") ~= "" then
        local rc = math.floor(tonumber(remote.claimedAt) or 0)
        if rc > localStableClaimedAt then localTs = 0 end
    end

    if fromSync and remoteTs > 0 and localTs > remoteTs then return end
    -- OP neutral sans timestamp : ne pas effacer un etat local plus avance (SR partiel / relais).
    if fromSync and remoteTs <= 0 and remote.status == "neutral" then
        if st.status == "in_progress" or st.status == "held"
            or (tonumber(st.holdTimeElapsed) or 0) > 0
            or sanitizeGuildName(st.ownerGuild or "") ~= "" then
            return
        end
    end

    local rStatus = remote.status
    local rGuild = remote.ownerGuild
    local rFac = remote.ownerFaction
    local rHold = remote.holdTimeElapsed
    if fromSync and rFac ~= "Alliance" and rFac ~= "Horde" then
        -- Meme regle que GuildKeep:ApplyRemoteState : la faction declaree du paquet prime,
        -- l'heuristique de vote (empoisonnable par guildes homonymes cross-royaume) ne sert
        -- que de secours quand le paquet n'a pas de faction valide.
        rFac = self:GetEffectiveGuildFaction(rGuild or "", rFac) or rFac
    end

    -- OP held est un snapshot repetable, mais il peut aussi etre le premier paquet
    -- annoncant une prise. Une transition de tenant doit respecter la meme borne
    -- terminale que OC ; sinon un heartbeat held pourrait imposer une capture
    -- plus courte que le contrat minimal apres le rejet de sa finale one-shot.
    if fromSync and rStatus == "held" and sanitizeGuildName(rGuild or "") ~= ""
        and (rFac == "Alliance" or rFac == "Horde") then
        local remoteGuild = sanitizeGuildName(rGuild or "")
        local stableSnapshot = st.status == "held"
            and remoteGuild == sanitizeGuildName(st.ownerGuild or "")
            and rFac == st.ownerFaction
        if not stableSnapshot and st.status == "in_progress" then
            stableSnapshot = remoteGuild == sanitizeGuildName(st.previousOwnerGuild or "")
                and rFac == st.previousOwnerFaction
        end
        local captureTs = math.floor(tonumber(remote.claimedAt) or 0)
        if captureTs <= 0 then captureTs = remoteTs end
        if not stableSnapshot
            and not self:IsCaptureTakeoverAllowed(st, remoteGuild, rFac, captureTs, self:GetSite(siteKey)) then
            return false
        end
    end

    local localAuthorityRejected = false
    local localAssaultActive = st.status == "in_progress"
        and st.holdAuthorityLocal and (st.isHolding or st.isPaused)

    -- Assaut local : un OP held du tenant assiege ne doit pas annuler la capture en cours
    -- (retour feedback Cairne's Gate : reset timer + « assaut possible »).
    if fromSync and st.status == "in_progress" and rStatus == "held" then
        local prevGuild = sanitizeGuildName(st.previousOwnerGuild or "")
        local remoteGuild = sanitizeGuildName(rGuild or "")
        local remoteClaimed = math.floor(tonumber(remote.claimedAt) or 0)
        if not (remoteClaimed > localStableClaimedAt and remoteClaimed > 0) then
            if (prevGuild ~= "" and remoteGuild == prevGuild)
                or localAssaultActive
                or (self:IsPlayerOutpostAssailant(st) and (tonumber(st.holdTimeElapsed) or 0) > 0) then
                rStatus = nil
                rGuild = nil
                rFac = nil
                rHold = nil
                localAuthorityRejected = true
            end
        end
    end

    if fromSync and rStatus == "in_progress" then
        local assaultGuild = sanitizeGuildName(rGuild or "")
        if assaultGuild ~= "" then
            local heldGuild = sanitizeGuildName(st.ownerGuild or "")
            local previousGuild = sanitizeGuildName(st.previousOwnerGuild or "")
            -- Faction d'assaut = rFac (resolution unique ci-dessus), pas l'heuristique.
            local assaultFaction = rFac
            if (st.status == "held" and heldGuild == assaultGuild)
                or (st.status == "held" and assaultFaction and assaultFaction == st.ownerFaction)
                or (st.status == "in_progress" and previousGuild == assaultGuild)
                or (st.status == "in_progress" and assaultFaction and assaultFaction == st.previousOwnerFaction) then
                rStatus = nil
                rGuild = nil
                rFac = nil
                rHold = nil
                localAuthorityRejected = true
            end
        end
    end

    if fromSync and hadLocalAuthority then
        local rf = rFac
        local pf = Overlord.PlayerFaction
        if rf and pf and rf ~= pf then
            if rStatus == "in_progress" then
                rStatus = nil
                rGuild = nil
                rFac = nil
                rHold = nil
                localAuthorityRejected = true
            elseif rStatus ~= "held" then
                rStatus = nil
                rGuild = nil
                rFac = nil
                rHold = nil
                localAuthorityRejected = true
            elseif st.status == "in_progress" then
                rStatus = nil
                rGuild = nil
                rFac = nil
                rHold = nil
                localAuthorityRejected = true
            else
                st.holdAuthorityLocal = false
                st.isHolding = false
                st.isPaused = false
                st.isContested = false
                st.holdStartTime = nil
                hadLocalAuthority = false
            end
        elseif rf and pf and rf == pf then
            local rg = sanitizeGuildName(rGuild or "")
            local lg = sanitizeGuildName(st.ownerGuild or "")
            if rg ~= "" and lg ~= "" and rg ~= lg then
                rStatus = nil
                rGuild = nil
                rFac = nil
                rHold = nil
                localAuthorityRejected = true
            end
        end
    end

    -- Un paquet dont le contenu territorial a ete refuse ne doit pas tout de meme
    -- effacer previousOwner*, changer le pool/claimedAt ou faire travailler l'UI.
    if localAuthorityRejected then return false end

    if rStatus == "in_progress" and st.status == "held" then
        st.previousOwnerPool = normalizeOutpostPoolTag(st.pool)
    elseif rStatus == "held" or rStatus == "neutral" then
        st.previousOwnerPool = ""
    end
    if rStatus then st.status = rStatus end
    -- Another assailing guild: the previous assailant is not this one.
    if rStatus == "in_progress" and rGuild
        and sanitizeGuildName(rGuild) ~= sanitizeGuildName(st.ownerGuild or "") then
        st.opRelayCapturerName = nil
    end
    if rGuild then st.ownerGuild = sanitizeGuildName(rGuild) end
    if rFac then st.ownerFaction = rFac end
    if rHold then
        local applyHold, mergedHold = self:ShouldApplyRemoteOutpostHold(
            st, siteKey, rHold, fromSync, remoteTs)
        if applyHold then
            st.holdTimeElapsed = tonumber(mergedHold) or 0
        end
    end
    if remote.claimedAt then st.claimedAt = math.floor(tonumber(remote.claimedAt) or 0) end
    if remote.expiresAt then st.expiresAt = math.floor(tonumber(remote.expiresAt) or 0) end
    -- Contrat borne : le reseau peut transporter uniquement 5 min ou la variante
    -- officielle reduite de 60 s. Un co-capteur ne doit jamais rallonger une vague
    -- dont l'attaque d'or a deja ete attestee par un heartbeat valide.
    local canonicalSite = self:GetSite(siteKey)
    local remoteRequirement = self:NormalizeHoldTimeRequired(
        remote.holdTimeRequired, canonicalSite)
    if st.status == "in_progress" then
        local localRequirement = self:GetDefaultHoldTimeRequired(st, canonicalSite)
        st.holdTimeRequired = localAssaultActive
            and math.min(localRequirement, remoteRequirement) or remoteRequirement
    else
        st.holdTimeRequired = self:GetBaseHoldTimeRequired(canonicalSite)
    end
    if remote.isContested ~= nil then st.isContested = remote.isContested end
    if remote.previousOwnerGuild then st.previousOwnerGuild = sanitizeGuildName(remote.previousOwnerGuild) end
    if remote.previousOwnerFaction then st.previousOwnerFaction = remote.previousOwnerFaction end
    if remote.previousClaimedAt then st.previousClaimedAt = math.floor(tonumber(remote.previousClaimedAt) or 0) end
    if remote.previousExpiresAt then st.previousExpiresAt = math.floor(tonumber(remote.previousExpiresAt) or 0) end
    if remote.pool then st.pool = normalizeOutpostPoolTag(remote.pool) end
    -- Capteur relaye : seulement d'un assaut en cours (un etat tenu porte le capteur
    -- de la prise precedente, qui ne doit pas devenir celui de la suivante).
    -- An observer's copy names nobody (empty field): the assailant we know stays.
    if remote.status == "in_progress" and type(remote.opRelayCapturerName) == "string"
        and remote.opRelayCapturerName ~= "" then
        st.opRelayCapturerName = remote.opRelayCapturerName
    end
    if fromSync then
        -- Ne pas retirer l'autorite locale pendant un assaut actif (aligne Guild Keep).
        if not localAuthorityRejected and not localAssaultActive then
            st.isHolding = false
            st.isPaused = false
            st.holdAuthorityLocal = false
            st.holdStartTime = nil
        end
        if remoteTs > 0 then st.updatedAt = remoteTs end
        st._loginSyncUnconfirmed = nil
    end
    sanitizeOutpostState(st, siteByKey[siteKey])
    self:SaveOutposts()
    self:MarkDirty()
    self:RefreshOutpostPresentation(siteKey)
end

function Overlord.Outpost:TickMaintenance()
    local now = Overlord.ServerNow and Overlord.ServerNow() or time()
    local anyChanged = false
    for key in pairs(Overlord.OutpostSites) do
        local st = self:GetState(key)
        if st.status == "held" and (tonumber(st.expiresAt) or 0) ~= 0 then
            st.expiresAt = 0
            anyChanged = true
        elseif st.status == "in_progress" and not st.holdAuthorityLocal and not st.isHolding then
            local age = now - (tonumber(st.updatedAt) or 0)
            local stale = self:IsObserverOutpostCaptureStale(st, self:GetSite(key), now)
            -- Observateur : poll SR uniquement, jamais d'ecriture d'etat gameplay (regression 6.3.0).
            -- Au plus deux sondes par assaut expire (1.7.2), chacune un rattrapage cible :
            -- la finale d'un capteur de l'autre faction n'arrive que par une reponse
            -- demandee, jamais par le canal (les reponses a une demande diffusee, tout le
            -- canal sondant en meme temps, ne pouvaient pas la porter). Les sondes
            -- ne sont rearmees que par un autre assaut (guilde ou faction) ou apres
            -- 15 min, jamais par un simple battement (un battement forge les rachetait).
            -- The ident is a pure function of the raw owner guild and faction: reused
            -- while both are the very same values, rebuilt (same rule) otherwise.
            local probes = observerStalePolls[key]
            local rawGuild, rawFaction = st.ownerGuild, st.ownerFaction
            local ident
            if probes and rawequal(probes.rawGuild, rawGuild) and rawequal(probes.rawFaction, rawFaction) then
                ident = probes.ident
            else
                ident = sanitizeGuildName(rawGuild or ""):lower() .. "|" .. tostring(rawFaction or "")
            end
            if not probes or probes.ident ~= ident or now - probes.armedAt > OUTPOST_OBSERVER_PROBE_REARM_SEC then
                probes = { ident = ident, armedAt = now, count = 0 }
                observerStalePolls[key] = probes
            end
            probes.rawGuild, probes.rawFaction = rawGuild, rawFaction
            if stale then
                if probes.count < OUTPOST_OBSERVER_STALE_POLL_MAX
                    and Overlord.Sync and Overlord.Sync.PollIfStaleObserverOutpost
                    and Overlord.Sync:PollIfStaleObserverOutpost(age, true) then
                    probes.count = probes.count + 1
                end
            else
                PollIfOutpostStateNeedsCatchup(st)
            end
            if observerStalePresentation[key] ~= stale then
                observerStalePresentation[key] = stale
                self:RefreshOutpostPresentation(key)
            end
        elseif st.status == "held" and self:IsOutpostStateAwaitingNetworkSnapshot(st) then
            PollIfOutpostStateNeedsCatchup(st)
            observerStalePresentation[key] = nil
            observerStalePolls[key] = nil
        else
            observerStalePresentation[key] = nil
            observerStalePolls[key] = nil
        end
    end
    if anyChanged then
        self:MarkDirty()
        self:SaveOutposts()
        for key in pairs(Overlord.OutpostSites) do
            self:RefreshOutpostPresentation(key)
        end
    end
end

function Overlord.Outpost:GetObserverHoldTimeElapsed(st, site)
    if not st or not site or st.status ~= "in_progress" then
        return tonumber(st and st.holdTimeElapsed) or 0
    end
    if st.holdAuthorityLocal and (st.isHolding or st.isPaused) then
        return tonumber(st.holdTimeElapsed) or 0
    end
    if self:IsPlayerOutpostAssailant(st) then
        return tonumber(st.holdTimeElapsed) or 0
    end
    if not self:IsPlayerInOutpostGeometry(site) then
        return tonumber(st.holdTimeElapsed) or 0
    end
    local ts = tonumber(st.updatedAt) or 0
    if ts <= 0 then
        return tonumber(st.holdTimeElapsed) or 0
    end
    local age = (Overlord.ServerNow and Overlord.ServerNow() or time()) - ts
    -- Extrapolation AFFICHAGE SEUL entre deux OP (meme garde rising que Guild Keep).
    local hold = tonumber(st.holdTimeElapsed) or 0
    local mem = self._obsHoldDisplayMem
    if not mem then
        mem = {}
        self._obsHoldDisplayMem = mem
    end
    local siteKey = site and (site.siteKey or site.id) or "outpost"
    local m = mem[siteKey]
    if not m then
        m = { ts = 0, hold = 0, rising = false }
        mem[siteKey] = m
    end
    if ts ~= m.ts then
        m.rising = (m.ts > 0) and (ts > m.ts) and (hold > m.hold)
        m.ts = ts
        m.hold = hold
    end
    if st.isContested or not m.rising then
        return hold
    end
    local extra = math.min(age, 45)
    if extra <= 0 then return hold end
    local req = self:GetDefaultHoldTimeRequired(st, site)
    return math.min(hold + extra, math.max(req - 1, hold))
end

local lastPresentationRefresh = {}
local PRESENTATION_THROTTLE = 2

function Overlord.Outpost:RefreshOutpostPresentation(siteKey, force)
    local now = GetTime()
    local key = siteKey or ""
    local throttled = not force and lastPresentationRefresh[key]
        and (now - lastPresentationRefresh[key]) < PRESENTATION_THROTTLE
    if not throttled then
        lastPresentationRefresh[key] = now
        local site = siteKey and self:GetSite(siteKey)
        if site and site.isFortress then
            if Overlord.MapMarkers and Overlord.MapMarkers.RefreshGuildKeepMapIfOpen then
                Overlord.MapMarkers:RefreshGuildKeepMapIfOpen()
            end
            if Overlord.MapMarkers and Overlord.MapMarkers.CheckGuildKeepMinimap then
                Overlord.MapMarkers:CheckGuildKeepMinimap()
            end
        end
        if Overlord.MapMarkers and Overlord.MapMarkers.RefreshOutpostMapIfOpen then
            Overlord.MapMarkers:RefreshOutpostMapIfOpen()
        end
        if Overlord.MapMarkers and Overlord.MapMarkers.CheckOutpostMinimap then
            Overlord.MapMarkers:CheckOutpostMinimap()
        end
        if Overlord.ZoneIndicator and Overlord.ZoneIndicator.RefreshHud then
            Overlord.ZoneIndicator:RefreshHud()
        end
        if Overlord.LeaderboardUI and Overlord.LeaderboardUI.RefreshIfVisible then
            Overlord.LeaderboardUI:RefreshIfVisible()
        end
    end
end

function Overlord.Outpost:GetDisplayName(site)
    if site and site.displayNameKey and L and L[site.displayNameKey] then
        return L[site.displayNameKey]
    end
    return (L and L.OUTPOST_SHORT) or (site and site.id) or "Outpost"
end

function Overlord.Outpost:GetShortDisplayName(site)
    return self:GetDisplayName(site)
end

function Overlord.Outpost:SanitizeGuildName(name)
    return sanitizeGuildName(name)
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["Outpost.lua"] = function() return { OUTPOST_CAPTURE_SECONDS = OUTPOST_CAPTURE_SECONDS, OUTPOST_ZONE_CAPTURE_PENALTY_SECONDS = OUTPOST_ZONE_CAPTURE_PENALTY_SECONDS, OUTPOST_NEUTRAL_ATLAS = OUTPOST_NEUTRAL_ATLAS, OUTPOST_OBSERVER_STALE_BUFFER = OUTPOST_OBSERVER_STALE_BUFFER, OUTPOST_OBSERVER_STALE_POLL_MAX = OUTPOST_OBSERVER_STALE_POLL_MAX, OUTPOST_OBSERVER_PROBE_REARM_SEC = OUTPOST_OBSERVER_PROBE_REARM_SEC, OUTPOST_LEDGER_AHEAD_PULLS_MAX = OUTPOST_LEDGER_AHEAD_PULLS_MAX, ledgerAheadPulls = ledgerAheadPulls, observerStalePresentation = observerStalePresentation, observerStalePolls = observerStalePolls, strategicSiteKeyByZoneId = strategicSiteKeyByZoneId, siteByKey = siteByKey, sitesByFront = sitesByFront, standaloneSites = standaloneSites, standaloneSiteByDisplayMapID = standaloneSiteByDisplayMapID, initializedOutpostDb = initializedOutpostDb, initializedOutpostRows = initializedOutpostRows, mapNameLowerCache = mapNameLowerCache, mapExistsCache = mapExistsCache, fortressNameMatchMemo = fortressNameMatchMemo, OUTPOST_SPATIAL_SAMPLE_CACHE_SEC = OUTPOST_SPATIAL_SAMPLE_CACHE_SEC, onOutpostMapCache = onOutpostMapCache, keepMapAspectRatio = keepMapAspectRatio, outpostGeomCache = outpostGeomCache, lastPresentationRefresh = lastPresentationRefresh, PRESENTATION_THROTTLE = PRESENTATION_THROTTLE } end
