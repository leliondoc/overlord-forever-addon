-- Fortress locations. All gameplay and synchronization use the Outpost engine.
Overlord = Overlord or {}
Overlord.FortressUsesOutposts = true
Overlord.GuildKeepSites = {
    stonetalon = {
        id = "stonetalon_guild_keep",
        siteKey = "stonetalon",
        displayNameKey = "GUILD_KEEP_STONETALON",
        mapID = 1442,
        mapIDs = { [406] = true, [1442] = true },
        regionalMapIDs = { [12] = true, [1414] = true },
        mapNameNeedles = { "stonetalon", "serres-rocheuses", "sierra espuela", "steinkrall" },
        -- Camp Aparaje, on the Barrens road (Sun Rock Retreat is the Horde's capital of the front).
        center = { 76.75, 91.25 },
        halfSize = 1.35,
        holdTimeRequired = 600,
    },
    wetlands = {
        id = "wetlands_guild_keep",
        siteKey = "wetlands",
        displayNameKey = "GUILD_KEEP_WETLANDS",
        mapID = 1437,
        mapIDs = { [56] = true, [1437] = true },
        mapNameNeedles = { "wetlands", "paluns", "les paluns", "sumpfland", "humedales", "болотина" },
        -- Donjon de Menethil. 21.4, 68.0 = baie (eau) sur la carte vanilla.
        center = { 10.6, 59.6 },
        halfSize = 1.35,
        holdTimeRequired = 600,
    },
    badlands = {
        id = "badlands_guild_keep",
        siteKey = "badlands",
        displayNameKey = "GUILD_KEEP_BADLANDS",
        mapID = 1418,
        mapIDs = { [15] = true, [1418] = true },
        mapNameNeedles = {
            "badlands", "badland", "terres ingrat", "terres ingrates",
            "tierras inhóspitas", "tierras inhospitas", "ödland", "odland",
        },
        -- Forteresse d'Angor.
        center = { 43.0, 30.8 },
        halfSize = 1.9,
        holdTimeRequired = 600,
    },
    crossroads = {
        id = "crossroads_guild_keep",
        siteKey = "crossroads",
        displayNameKey = "GUILD_KEEP_CROSSROADS",
        mapID = 1413,
        mapIDs = { [10] = true, [1413] = true },
        -- Pin Kalimdor continent (Retail 12 / Classic 1414).
        regionalMapIDs = { [12] = true, [1414] = true },
        mapNameNeedles = {
            "barrens", "tarides", "brachland", "baldíos", "baldios",
            "northern barrens", "barrens du nord", "les tarides du nord",
            "crossroads", "la croisée", "la croisee", "el cruce", "wegekreuz",
            "степ", "перекресток",
        },
        -- Bastion de la Savane. 1.7.1 : quitte le nord-ouest de la Croisee (47.5, 24.5, a
        -- ~550 m de la ville Horde, renforts trop faciles) pour la plaine au sud-ouest de
        -- l'oasis Stagnante, au centre des Tarides : ~1 100 m de la Croisee, ~850 m de
        -- Northwatch, ~1 000 m de Cabestan, loin des donneurs de quetes et des routes.
        -- Les identifiants restent "crossroads" : la guilde qui le tient le garde.
        center = { 54.0, 46.0 },
        halfSize = 1.35,
        holdTimeRequired = 600,
    },
    mulgore = {
        id = "mulgore_guild_keep",
        siteKey = "mulgore",
        displayNameKey = "GUILD_KEEP_MULGORE",
        mapID = 1412,
        mapIDs = { [7] = true, [1412] = true },
        regionalMapIDs = { [12] = true, [1414] = true },
        mapNameNeedles = { "mulgore" },
        -- Fort des Prairies : prairie au nord du lac, entre le village de Sabot-de-Sang et
        -- les Rochers rouges. Aucun donneur de quete ni route a proximite (le village, ou
        -- le fortin se prenait par megarde, est a ~700 m). Identifiants inchanges.
        center = { 51.0, 38.5 },
        halfSize = 1.35,
        holdTimeRequired = 600,
    },
}

for _, site in pairs(Overlord.GuildKeepSites) do
    site.isFortress = true
    site.standaloneOpenWorld = true
    site.includeChildMaps = false
end
