-- Fronts.lua - Configuration des fronts de guerre Overlord
-- Chaque front porte ses zones, capitales, prérequis et règles de carte.
Overlord = Overlord or {}
Overlord.Fronts = Overlord.Fronts or {}

local L = Overlord.L

-- The moving front (Campaign.lua): one front open on each continent (two at a fork), the same for everybody, the
-- others closed. No option: false (every front open, no date refused) is for the tests only.
Overlord.Fronts.CAMPAIGN = true

-- Cache mapID -> front pour overlays (evite C_Map.GetMapInfo a 60 Hz).
local overlayFrontByMapID = {}

-- Rayon de capture : -40 % par rapport aux valeurs historiques du registre.
local CAPTURE_RADIUS_SCALE = 0.60
Overlord.Fronts.CaptureRadiusScale = CAPTURE_RADIUS_SCALE

local function Zone(id, opts)
    local nominalRadius = opts.radius or 4
    return {
        id = id,
        name = L.ZONE_NAMES[id],
        center = opts.center,
        radius = nominalRadius * CAPTURE_RADIUS_SCALE,
        labelRadius = nominalRadius,
        holdTimeRequired = opts.holdTimeRequired or 120,
        prereqZones = opts.prereqZones or {},
        status = opts.status or "locked",
        killsCurrent = 0,
        holdTimeElapsed = 0,
        isHolding = false,
        capturedTime = nil,
        isCapital = opts.isCapital or nil,
    }
end

local ARATHI_ALLIANCE_PREREQS = {
    refuge = {},
    stromgarde = {"refuge"},
    newstead = {"stromgarde"},
    argorok = {"newstead"},
    dabyrie = {"argorok"},
    hammerfell = {"dabyrie", "goshek"},
    highperch = {"refuge"},
    faldir = {"highperch"},
    witherbark = {"faldir"},
    goshek = {"witherbark"},
}

local ARATHI_HORDE_PREREQS = {
    hammerfell = {},
    dabyrie = {"hammerfell"},
    argorok = {"dabyrie"},
    newstead = {"argorok"},
    stromgarde = {"newstead"},
    refuge = {"stromgarde", "highperch"},
    goshek = {"hammerfell"},
    witherbark = {"goshek"},
    faldir = {"witherbark"},
    highperch = {"faldir"},
}

local LOCH_ALLIANCE_PREREQS = {
    loch_alliance_capital = {},
    loch_valley_of_kings = {"loch_alliance_capital"},
    loch_south_gate_pass = {"loch_valley_of_kings"},
    loch_silver_stream_mine = {"loch_alliance_capital"},
    loch_algaz_post = {"loch_silver_stream_mine"},
    loch_farstrider_lodge = {"loch_south_gate_pass"},
    loch_ironband = {"loch_farstrider_lodge"},
    loch_stonewrought_dam = {"loch_algaz_post"},
    loch_the_loch = {"loch_stonewrought_dam"},
    loch_horde_capital = {"loch_ironband", "loch_the_loch"},
}

local LOCH_HORDE_PREREQS = {
    loch_horde_capital = {},
    loch_ironband = {"loch_horde_capital"},
    loch_the_loch = {"loch_horde_capital"},
    loch_farstrider_lodge = {"loch_ironband"},
    loch_stonewrought_dam = {"loch_the_loch"},
    loch_south_gate_pass = {"loch_farstrider_lodge"},
    loch_algaz_post = {"loch_stonewrought_dam"},
    loch_valley_of_kings = {"loch_south_gate_pass"},
    loch_silver_stream_mine = {"loch_algaz_post"},
    -- Meme regle que Durotar : les 2 sorties de la capitale adverse.
    loch_alliance_capital = {"loch_valley_of_kings", "loch_silver_stream_mine"},
}

local DUROTAR_ALLIANCE_PREREQS = {
    durotar_tiragarde_keep = {},
    durotar_alliance_fleet = {"durotar_tiragarde_keep"},
    durotar_senjin_village = {"durotar_alliance_fleet"},
    durotar_razor_hill = {"durotar_senjin_village"},
    durotar_deadeye_shore = {"durotar_razor_hill"},
    durotar_southfury = {"durotar_tiragarde_keep"},
    durotar_spirit_rock = {"durotar_southfury"},
    durotar_thunder_ridge = {"durotar_spirit_rock"},
    durotar_drygulch_ravine = {"durotar_thunder_ridge"},
    durotar_dranosh_blockade = {"durotar_deadeye_shore", "durotar_drygulch_ravine"},
}

local DUROTAR_HORDE_PREREQS = {
    durotar_dranosh_blockade = {},
    durotar_deadeye_shore = {"durotar_dranosh_blockade"},
    durotar_drygulch_ravine = {"durotar_dranosh_blockade"},
    durotar_razor_hill = {"durotar_deadeye_shore"},
    durotar_thunder_ridge = {"durotar_drygulch_ravine"},
    durotar_senjin_village = {"durotar_razor_hill"},
    durotar_spirit_rock = {"durotar_thunder_ridge"},
    durotar_alliance_fleet = {"durotar_senjin_village"},
    durotar_southfury = {"durotar_spirit_rock"},
    durotar_tiragarde_keep = {"durotar_alliance_fleet", "durotar_southfury"},
}

-- Layout miroir Durotar : 2 branches depuis chaque capitale, graphes inversibles.
-- Branche nord : Westbrook -> Goldshire -> Azora -> Ridgepoint -> Cairn -> Val-est
-- Branche sud  : Westbrook -> Lac de Cristal -> Fondugouffre -> Jerod
local ELWYNN_ALLIANCE_PREREQS = {
    elwynn_westbrook = {},
    elwynn_goldshire = {"elwynn_westbrook"},
    elwynn_tower_of_azora = {"elwynn_goldshire"},
    elwynn_ridgepoint = {"elwynn_tower_of_azora"},
    elwynn_stone_cairn = {"elwynn_ridgepoint"},
    elwynn_eastvale = {"elwynn_stone_cairn"},
    elwynn_mirror_lake = {"elwynn_westbrook"},
    elwynn_fargodeep = {"elwynn_mirror_lake"},
    elwynn_jerods_landing = {"elwynn_fargodeep"},
    elwynn_invasion_camp = {"elwynn_eastvale", "elwynn_jerods_landing"},
}

local ELWYNN_HORDE_PREREQS = {
    elwynn_invasion_camp = {},
    elwynn_eastvale = {"elwynn_invasion_camp"},
    elwynn_jerods_landing = {"elwynn_invasion_camp"},
    elwynn_stone_cairn = {"elwynn_eastvale"},
    elwynn_ridgepoint = {"elwynn_stone_cairn"},
    elwynn_tower_of_azora = {"elwynn_ridgepoint"},
    elwynn_goldshire = {"elwynn_tower_of_azora"},
    elwynn_fargodeep = {"elwynn_jerods_landing"},
    elwynn_mirror_lake = {"elwynn_fargodeep"},
    elwynn_westbrook = {"elwynn_goldshire", "elwynn_mirror_lake"},
}

-- 1.7.1 : Orneval couvre toute la zone (l'ouest et le sud-ouest etaient vides).
-- Branche nord : Astranaar -> Maestra -> rivage de Zoram -> route de Sombrivage -> lac
-- Iris -> Bois-Raide -> Bois-Brise. Branche sud : Astranaar -> sanctuaire d'Aessina ->
-- ile de Poussiere-d'etoile -> Dor'Danil -> Bois-Brise. La Horde suit les memes chemins
-- en sens inverse. Night Run, Bloodtooth, Silverwind, Mystral et le lac du Ciel-dechu
-- disparaissent (entasses a l'est) : le front garde 10 points.
local ASHENVALE_ALLIANCE_PREREQS = {
    ash_astranaar = {},
    ash_maestra = {"ash_astranaar"},
    ash_zoram_strand = {"ash_maestra"},
    ash_darkshore_road = {"ash_zoram_strand"},
    ash_iris_lake = {"ash_darkshore_road"},
    ash_raynewood = {"ash_iris_lake"},
    ash_aessina = {"ash_astranaar"},
    ash_stardust = {"ash_aessina"},
    ash_dor_danil = {"ash_stardust"},
    ash_splintertree = {"ash_raynewood", "ash_dor_danil"},
}

local ASHENVALE_HORDE_PREREQS = {
    ash_splintertree = {},
    ash_raynewood = {"ash_splintertree"},
    ash_iris_lake = {"ash_raynewood"},
    ash_darkshore_road = {"ash_iris_lake"},
    ash_zoram_strand = {"ash_darkshore_road"},
    ash_maestra = {"ash_zoram_strand"},
    ash_dor_danil = {"ash_splintertree"},
    ash_stardust = {"ash_dor_danil"},
    ash_aessina = {"ash_stardust"},
    ash_astranaar = {"ash_maestra", "ash_aessina"},
}

local function NameMatches(infoName, needles)
    if not infoName then return false end
    local nl = infoName:lower()
    for _, needle in ipairs(needles) do
        local n = needle:lower()
        if nl:find(n, 1, true) then return true end
    end
    return false
end

--- Overlays (cercles + libelles) : uniquement la carte Zone du front (coords en % locales).
--- Cosmic / World / Continent = repères XY differents → libelles partout si on dessine la.
local function MapTypeAllowsFrontOverlay(mapType)
    if mapType == nil then return false end
    local E = Enum and Enum.UIMapType
    if not E then return false end
    return mapType == E.Zone
end

-- Positions terrestres de reference : docs/forever-capture-locations.md.
-- Les IDs historiques restent stables, y compris les anciens noms Retail.
Overlord.Fronts.Registry = {
    arathi = {
        id = "arathi",
        -- 2.9.0: capitals and routes redrawn on the same point ids. layoutRev moves this front's
        -- live mark (Sync:GetFrontMark) and the map layout "~y" (Relay LocalMapLayout), and
        -- drops once what was saved of the former map (Core ForgetRedrawnFronts).
        layoutRev = 2,
        preferredMapID = 1417,
        mapName = L.FRONT_ARATHI_NAME or "Arathi Highlands",
        dropdownLabel = L.FRONT_ARATHI_DROPDOWN or "Arathi",
        -- Positions Vanilla / Forever ; conserver les IDs pour les captures et les bridges.
        mapIDs = { [14] = true, [1417] = true },
        excludedMapIDs = Overlord.FRONT_EXCLUDED_BATTLEGROUND_MAP_IDS or { [3358] = true, [10440] = true },
        mapNameNeedles = {"arathi"},
        excludedNameNeedles = {"basin", "bassin", "becken", "cuenca"},
        allianceCapitalId = "refuge",
        hordeCapitalId = "hammerfell",
        -- The Alliance holds Refuge Pointe, in the middle of the map; Stromgarde is a point
        -- like the others (a player's idea, the Retail layout). Two routes of four points.
        -- West: Stromgarde, Thoradin's Wall, the Circle of West Binding, Dabyrie's farm.
        -- South: Thandol Span, Faldir's Cove, Witherbark, Go'Shek's farm.
        zones = {
            Zone("refuge", { center = {45.83, 47.56}, radius = 5, status = "captured", isCapital = true }),
            Zone("stromgarde", { center = {25.38, 58.36}, prereqZones = {"refuge"} }),
            Zone("newstead", { center = {21.2, 34.0}, radius = 3, prereqZones = {"stromgarde"} }),
            Zone("argorok", { center = {27.43, 31.39}, prereqZones = {"newstead"} }),
            Zone("dabyrie", { center = {54.18, 38.09}, radius = 3, prereqZones = {"argorok"} }),
            Zone("highperch", { center = {44.0, 79.4}, radius = 3, prereqZones = {"refuge"} }),
            Zone("faldir", { center = {32.28, 81.38}, prereqZones = {"highperch"} }),
            Zone("witherbark", { center = {62.0, 74.0}, prereqZones = {"faldir"} }),
            Zone("goshek", { center = {61.88, 57.33}, radius = 3, prereqZones = {"witherbark"} }),
            Zone("hammerfell", { center = {74.18, 33.96}, radius = 5, prereqZones = {"dabyrie", "goshek"}, isCapital = true }),
        },
        prereqs = {
            Alliance = ARATHI_ALLIANCE_PREREQS,
            Horde = ARATHI_HORDE_PREREQS,
        },
        displayOrder = {
            Alliance = {"refuge", "stromgarde", "highperch", "newstead", "faldir", "argorok", "witherbark", "dabyrie", "goshek", "hammerfell"},
            Horde = {"hammerfell", "dabyrie", "goshek", "argorok", "witherbark", "newstead", "faldir", "stromgarde", "highperch", "refuge"},
        },
    },
    loch_modan = {
        id = "loch_modan",
        preferredMapID = 1432,
        mapName = L.FRONT_LOCH_MODAN_NAME or "Loch Modan",
        dropdownLabel = L.FRONT_LOCH_MODAN_DROPDOWN or "Loch Modan",
        mapIDs = { [48] = true, [1432] = true },
        mapNameNeedles = { "loch modan" },
        allianceCapitalId = "loch_alliance_capital",
        hordeCapitalId = "loch_horde_capital",
        panelHeads = {
            Alliance = "DWARF_MALE",
            HordeIcon = 236695, -- achievement_reputation_ogre (pas sur la feuille Classic)
            faceInward = true,
            hordeMirror = false,
        },
        zones = {
            Zone("loch_alliance_capital", { center = {35.4, 46.6}, radius = 5, status = "captured", isCapital = true }),
            Zone("loch_valley_of_kings", { center = {22.07, 73.13}, prereqZones = {"loch_alliance_capital"} }),
            Zone("loch_south_gate_pass", { center = {18.18, 84.01}, prereqZones = {"loch_valley_of_kings"} }),
            Zone("loch_farstrider_lodge", { center = {82.6, 64.2}, prereqZones = {"loch_south_gate_pass"} }),
            Zone("loch_ironband", { center = {69.2, 63.8}, prereqZones = {"loch_farstrider_lodge"} }),
            Zone("loch_silver_stream_mine", { center = {34.6, 21.2}, prereqZones = {"loch_alliance_capital"} }),
            Zone("loch_algaz_post", { center = {24.5, 17.3}, prereqZones = {"loch_silver_stream_mine"} }),
            Zone("loch_stonewrought_dam", { center = {46.05, 13.61}, prereqZones = {"loch_algaz_post"} }),
            Zone("loch_the_loch", { center = {63.56, 47.92}, prereqZones = {"loch_stonewrought_dam"} }),
            Zone("loch_horde_capital", { center = {69.8, 24.1}, radius = 5, prereqZones = {"loch_ironband", "loch_the_loch"}, isCapital = true }),
        },
        prereqs = {
            Alliance = LOCH_ALLIANCE_PREREQS,
            Horde = LOCH_HORDE_PREREQS,
        },
        displayOrder = {
            Alliance = {
                "loch_alliance_capital",
                "loch_valley_of_kings", "loch_silver_stream_mine",
                "loch_south_gate_pass", "loch_algaz_post",
                "loch_farstrider_lodge", "loch_stonewrought_dam",
                "loch_ironband", "loch_the_loch",
                "loch_horde_capital",
            },
            Horde = {
                "loch_horde_capital",
                "loch_ironband", "loch_the_loch",
                "loch_farstrider_lodge", "loch_stonewrought_dam",
                "loch_south_gate_pass", "loch_algaz_post",
                "loch_valley_of_kings", "loch_silver_stream_mine",
                "loch_alliance_capital",
            },
        },
    },
    durotar = {
        id = "durotar",
        preferredMapID = 1411,
        mapName = L.FRONT_DUROTAR_NAME or "Durotar",
        dropdownLabel = L.FRONT_DUROTAR_DROPDOWN or "Durotar",
        mapIDs = { [1] = true, [1411] = true },
        mapNameNeedles = { "durotar" },
        allianceCapitalId = "durotar_tiragarde_keep",
        hordeCapitalId = "durotar_dranosh_blockade",
        panelHeads = {
            Alliance = "NIGHTELF_FEMALE",
            Horde = "ORC_FEMALE",
            faceInward = true,
            hordeMirror = false,
        },
        zones = {
            Zone("durotar_tiragarde_keep", { center = {58.4, 57.2}, radius = 5, status = "captured", isCapital = true }),
            Zone("durotar_alliance_fleet", { center = {52.08, 82.03}, prereqZones = {"durotar_tiragarde_keep"} }),
            Zone("durotar_senjin_village", { center = {54.8, 74.1}, prereqZones = {"durotar_alliance_fleet"} }),
            Zone("durotar_razor_hill", { center = {52.6, 42.5}, prereqZones = {"durotar_senjin_village"} }),
            Zone("durotar_deadeye_shore", { center = {59.4, 24.3}, prereqZones = {"durotar_razor_hill"} }),
            Zone("durotar_southfury", { center = {39.9, 36.6}, prereqZones = {"durotar_tiragarde_keep"} }),
            Zone("durotar_spirit_rock", { center = {44.63, 68.65}, prereqZones = {"durotar_southfury"} }),
            Zone("durotar_thunder_ridge", { center = {39.2, 25.4}, prereqZones = {"durotar_spirit_rock"} }),
            Zone("durotar_drygulch_ravine", { center = {49.1, 29.1}, prereqZones = {"durotar_thunder_ridge"} }),
            Zone("durotar_dranosh_blockade", { center = {46.1, 16.0}, radius = 5, prereqZones = {"durotar_deadeye_shore", "durotar_drygulch_ravine"}, isCapital = true }),
        },
        prereqs = {
            Alliance = DUROTAR_ALLIANCE_PREREQS,
            Horde = DUROTAR_HORDE_PREREQS,
        },
        displayOrder = {
            Alliance = {
                "durotar_tiragarde_keep",
                "durotar_alliance_fleet", "durotar_southfury",
                "durotar_senjin_village", "durotar_spirit_rock",
                "durotar_razor_hill", "durotar_thunder_ridge",
                "durotar_deadeye_shore", "durotar_drygulch_ravine",
                "durotar_dranosh_blockade",
            },
            Horde = {
                "durotar_dranosh_blockade",
                "durotar_deadeye_shore", "durotar_drygulch_ravine",
                "durotar_razor_hill", "durotar_thunder_ridge",
                "durotar_senjin_village", "durotar_spirit_rock",
                "durotar_alliance_fleet", "durotar_southfury",
                "durotar_tiragarde_keep",
            },
        },
    },
    ashenvale = {
        id = "ashenvale",
        preferredMapID = 1440,
        mapName = L.FRONT_ASHENVALE_NAME or "Ashenvale",
        dropdownLabel = L.FRONT_ASHENVALE_DROPDOWN or "Ashenvale",
        mapIDs = { [63] = true, [1440] = true },
        mapNameNeedles = {
            "ashenvale", "orneval", "ashenvale forest",
            "eschental", "vallefresno",
        },
        allianceCapitalId = "ash_astranaar",
        hordeCapitalId = "ash_splintertree",
        panelHeads = {
            Alliance = "NIGHTELF_FEMALE",
            Horde = "ORC_MALE",
            faceInward = true,
            hordeMirror = false,
        },
        zones = {
            Zone("ash_astranaar", { center = {35.0, 49.0}, radius = 5, status = "captured", isCapital = true }),
            -- Ouest (1.7.1, places sur la carte Classic) : poste de Maestra, milieu du rivage
            -- de Zoram, route du nord vers Sombrivage, sanctuaire d'Aessina, ile au sud d'Astranaar.
            Zone("ash_maestra", { center = {26.0, 38.5}, prereqZones = {"ash_astranaar"} }),
            Zone("ash_zoram_strand", { center = {16.0, 23.5}, prereqZones = {"ash_maestra"} }),
            Zone("ash_darkshore_road", { center = {27.0, 22.0}, prereqZones = {"ash_zoram_strand"} }),
            Zone("ash_iris_lake", { center = {45.82, 43.25}, prereqZones = {"ash_darkshore_road"} }),
            Zone("ash_raynewood", { center = {60.96, 51.84}, prereqZones = {"ash_iris_lake"} }),
            Zone("ash_aessina", { center = {22.0, 52.7}, prereqZones = {"ash_astranaar"} }),
            Zone("ash_stardust", { center = {32.9, 67.2}, prereqZones = {"ash_aessina"} }),
            Zone("ash_dor_danil", { center = {72.0, 74.0}, prereqZones = {"ash_stardust"} }),
            Zone("ash_splintertree", { center = {73.5, 61.0}, radius = 5, prereqZones = {"ash_raynewood", "ash_dor_danil"}, isCapital = true }),
        },
        prereqs = {
            Alliance = ASHENVALE_ALLIANCE_PREREQS,
            Horde = ASHENVALE_HORDE_PREREQS,
        },
        displayOrder = {
            Alliance = {
                "ash_astranaar",
                "ash_maestra", "ash_aessina",
                "ash_zoram_strand", "ash_stardust",
                "ash_darkshore_road", "ash_dor_danil",
                "ash_iris_lake", "ash_raynewood",
                "ash_splintertree",
            },
            Horde = {
                "ash_splintertree",
                "ash_raynewood", "ash_dor_danil",
                "ash_iris_lake", "ash_stardust",
                "ash_darkshore_road", "ash_aessina",
                "ash_zoram_strand", "ash_maestra",
                "ash_astranaar",
            },
        },
    },
    elwynn = {
        id = "elwynn",
        preferredMapID = 1429,
        mapName = L.FRONT_ELWYNN_NAME or "Elwynn Forest",
        dropdownLabel = L.FRONT_ELWYNN_DROPDOWN or "Elwynn",
        mapIDs = { [37] = true, [1429] = true },
        mapNameNeedles = { "elwynn", "elwyn", "艾尔文", "엘윈" },
        allianceCapitalId = "elwynn_westbrook",
        hordeCapitalId = "elwynn_invasion_camp",
        panelHeads = {
            Alliance = "HUMAN_MALE", Horde = "ORC_MALE",
            faceInward = true, hordeMirror = false,
        },
        zones = {
            Zone("elwynn_westbrook", { center = {24.2, 74.5}, radius = 5, status = "captured", isCapital = true }),
            Zone("elwynn_goldshire", { center = {42.1, 65.9}, prereqZones = {"elwynn_westbrook"} }),
            Zone("elwynn_tower_of_azora", { center = {64.7, 69.5}, prereqZones = {"elwynn_goldshire"} }),
            Zone("elwynn_ridgepoint", { center = {83.8, 78.7}, prereqZones = {"elwynn_tower_of_azora"} }),
            Zone("elwynn_stone_cairn", { center = {74.3, 51.4}, prereqZones = {"elwynn_ridgepoint"} }),
            Zone("elwynn_eastvale", { center = {82.0, 66.2}, prereqZones = {"elwynn_stone_cairn"} }),
            Zone("elwynn_mirror_lake", { center = {49.8, 68.1}, prereqZones = {"elwynn_westbrook"} }),
            Zone("elwynn_fargodeep", { center = {39.0, 82.6}, prereqZones = {"elwynn_mirror_lake"} }),
            Zone("elwynn_jerods_landing", { center = {48.4, 87.7}, prereqZones = {"elwynn_fargodeep"} }),
            Zone("elwynn_invasion_camp", { center = {90.9, 73.7}, radius = 5,
                prereqZones = {"elwynn_eastvale", "elwynn_jerods_landing"}, isCapital = true }),
        },
        prereqs = { Alliance = ELWYNN_ALLIANCE_PREREQS, Horde = ELWYNN_HORDE_PREREQS },
        displayOrder = {
            Alliance = { "elwynn_westbrook", "elwynn_goldshire", "elwynn_mirror_lake",
                "elwynn_tower_of_azora", "elwynn_fargodeep", "elwynn_ridgepoint",
                "elwynn_jerods_landing", "elwynn_stone_cairn", "elwynn_eastvale",
                "elwynn_invasion_camp" },
            Horde = { "elwynn_invasion_camp", "elwynn_eastvale", "elwynn_jerods_landing",
                "elwynn_stone_cairn", "elwynn_fargodeep", "elwynn_ridgepoint",
                "elwynn_mirror_lake", "elwynn_tower_of_azora", "elwynn_goldshire",
                "elwynn_westbrook" },
        },
    },
    redridge = {
        id = "redridge",
        preferredMapID = 1433,
        mapName = L.FRONT_REDRIDGE_NAME or "Redridge Mountains",
        dropdownLabel = L.FRONT_REDRIDGE_DROPDOWN or "Lakeshire",
        mapIDs = { [49] = true, [1433] = true },
        mapNameNeedles = { "redridge", "carmines", "crestagrana", "rotkamm", "赤脊山" },
        allianceCapitalId = "redridge_lakeshire",
        hordeCapitalId = "redridge_renders_valley",
        panelHeads = {
            Alliance = "HUMAN_MALE", Horde = "ORC_MALE",
            faceInward = true, hordeMirror = false,
        },
        -- Two land routes around Lake Everstill meet at Stonewatch Falls.
        zones = {
            Zone("redridge_lakeshire", { center = {25.0, 43.0}, radius = 5, status = "captured", isCapital = true }),
            Zone("redridge_althers_mill", { center = {53.0, 42.0}, prereqZones = {"redridge_lakeshire"} }),
            Zone("redridge_ilgalar", { center = {80.0, 49.0}, prereqZones = {"redridge_althers_mill"} }),
            Zone("redridge_three_corners", { center = {18.0, 69.0}, prereqZones = {"redridge_lakeshire"} }),
            Zone("redridge_lakeridge_highway", { center = {38.0, 73.0}, prereqZones = {"redridge_three_corners"} }),
            Zone("redridge_stonewatch_falls", { center = {75.0, 67.0},
                prereqZones = {"redridge_ilgalar", "redridge_lakeridge_highway"} }),
            Zone("redridge_renders_valley", { center = {73.0, 78.0}, radius = 5,
                prereqZones = {"redridge_stonewatch_falls"}, isCapital = true }),
        },
        prereqs = {
            Alliance = {
                redridge_lakeshire = {},
                redridge_althers_mill = {"redridge_lakeshire"},
                redridge_ilgalar = {"redridge_althers_mill"},
                redridge_three_corners = {"redridge_lakeshire"},
                redridge_lakeridge_highway = {"redridge_three_corners"},
                redridge_stonewatch_falls = {"redridge_ilgalar", "redridge_lakeridge_highway"},
                redridge_renders_valley = {"redridge_stonewatch_falls"},
            },
            Horde = {
                redridge_renders_valley = {},
                redridge_stonewatch_falls = {"redridge_renders_valley"},
                redridge_ilgalar = {"redridge_stonewatch_falls"},
                redridge_lakeridge_highway = {"redridge_stonewatch_falls"},
                redridge_althers_mill = {"redridge_ilgalar"},
                redridge_three_corners = {"redridge_lakeridge_highway"},
                redridge_lakeshire = {"redridge_althers_mill", "redridge_three_corners"},
            },
        },
        displayOrder = {
            Alliance = { "redridge_lakeshire", "redridge_althers_mill", "redridge_three_corners",
                "redridge_ilgalar", "redridge_lakeridge_highway", "redridge_stonewatch_falls",
                "redridge_renders_valley" },
            Horde = { "redridge_renders_valley", "redridge_stonewatch_falls",
                "redridge_ilgalar", "redridge_lakeridge_highway", "redridge_althers_mill",
                "redridge_three_corners", "redridge_lakeshire" },
        },
    },
    hillsbrad = {
        id = "hillsbrad",
        preferredMapID = 1424,
        mapName = L.FRONT_HILLSBRAD_NAME or "Hillsbrad Foothills",
        dropdownLabel = L.FRONT_HILLSBRAD_DROPDOWN or "Hillsbrad Foothills",
        mapIDs = { [25] = true, [1424] = true },
        excludedMapIDs = { [623] = true }, -- Southshore vs. Tarren Mill battleground
        mapNameNeedles = { "hillsbrad", "hautebrande", "laderas de trabalomas",
            "hügelland", "предгорья хилсбрада", "eira dos montes", "希尔斯布莱德" },
        allianceCapitalId = "hillsbrad_southshore",
        hordeCapitalId = "hillsbrad_tarren_mill",
        panelHeads = {
            Alliance = "HUMAN_MALE", Horde = "UNDEAD_MALE",
            faceInward = true, hordeMirror = false,
        },
        -- 2.0: both capitals moved out of the towns, onto open ground (fights at the inn and
        -- the flight master were in everybody's way). 2.0.3: a full front of 10 points instead
        -- of the two-circle brawl, placed on the Classic map (1424). Two routes of four points
        -- around Darrow Hill (its coin mine stays in the middle). West: Western Strand,
        -- Hillsbrad Fields, the edge of Lordamere Internment Camp (Hillsbrad side: the camp
        -- itself is Alterac Mountains, where no capture counts), then the main road to the
        -- bridge below Tarren Mill. East, across the river: Nethander Stead, Dun Garok, the
        -- gate of Thoradin's Wall on the Arathi road, then the road up to Durnholde Keep's
        -- gate. Southshore's capital sits on the road north of the town (still out of it).
        -- Capitals get the usual capital radius. Every circle lies wholly in Hillsbrad on
        -- the client's terrain, up to the corners of its ground cells (a player on Alterac
        -- ground leaves the front and loses his capture): Lordamere Camp at the camp's
        -- Hillsbrad edge, Tarren Mill's capital moved south-east off the Alterac slope of
        -- its 2.0 place (54.8, 26.6).
        zones = {
            Zone("hillsbrad_southshore", { center = {50.9, 46.0}, radius = 5,
                status = "captured", isCapital = true }),
            Zone("hillsbrad_western_strand", { center = {39.5, 60.5}, prereqZones = {"hillsbrad_southshore"} }),
            Zone("hillsbrad_fields", { center = {33.0, 40.5}, prereqZones = {"hillsbrad_western_strand"} }),
            Zone("hillsbrad_internment_camp", { center = {29.5, 32.0}, prereqZones = {"hillsbrad_fields"} }),
            Zone("hillsbrad_bridge", { center = {60.5, 39.5}, prereqZones = {"hillsbrad_internment_camp"} }),
            Zone("hillsbrad_nethander", { center = {65.0, 60.3}, prereqZones = {"hillsbrad_southshore"} }),
            Zone("hillsbrad_dun_garok", { center = {69.5, 70.5}, prereqZones = {"hillsbrad_nethander"} }),
            Zone("hillsbrad_thoradin_gate", { center = {79.3, 54.8}, prereqZones = {"hillsbrad_dun_garok"} }),
            Zone("hillsbrad_durnholde", { center = {75.8, 44.5}, prereqZones = {"hillsbrad_thoradin_gate"} }),
            Zone("hillsbrad_tarren_mill", { center = {57.0, 29.0}, radius = 5,
                prereqZones = {"hillsbrad_bridge", "hillsbrad_durnholde"}, isCapital = true }),
        },
        prereqs = {
            Alliance = {
                hillsbrad_southshore = {},
                hillsbrad_western_strand = {"hillsbrad_southshore"},
                hillsbrad_fields = {"hillsbrad_western_strand"},
                hillsbrad_internment_camp = {"hillsbrad_fields"},
                hillsbrad_bridge = {"hillsbrad_internment_camp"},
                hillsbrad_nethander = {"hillsbrad_southshore"},
                hillsbrad_dun_garok = {"hillsbrad_nethander"},
                hillsbrad_thoradin_gate = {"hillsbrad_dun_garok"},
                hillsbrad_durnholde = {"hillsbrad_thoradin_gate"},
                hillsbrad_tarren_mill = {"hillsbrad_bridge", "hillsbrad_durnholde"},
            },
            Horde = {
                hillsbrad_tarren_mill = {},
                hillsbrad_bridge = {"hillsbrad_tarren_mill"},
                hillsbrad_internment_camp = {"hillsbrad_bridge"},
                hillsbrad_fields = {"hillsbrad_internment_camp"},
                hillsbrad_western_strand = {"hillsbrad_fields"},
                hillsbrad_durnholde = {"hillsbrad_tarren_mill"},
                hillsbrad_thoradin_gate = {"hillsbrad_durnholde"},
                hillsbrad_dun_garok = {"hillsbrad_thoradin_gate"},
                hillsbrad_nethander = {"hillsbrad_dun_garok"},
                hillsbrad_southshore = {"hillsbrad_western_strand", "hillsbrad_nethander"},
            },
        },
        displayOrder = {
            Alliance = {
                "hillsbrad_southshore",
                "hillsbrad_western_strand", "hillsbrad_nethander",
                "hillsbrad_fields", "hillsbrad_dun_garok",
                "hillsbrad_internment_camp", "hillsbrad_thoradin_gate",
                "hillsbrad_bridge", "hillsbrad_durnholde",
                "hillsbrad_tarren_mill",
            },
            Horde = {
                "hillsbrad_tarren_mill",
                "hillsbrad_bridge", "hillsbrad_durnholde",
                "hillsbrad_internment_camp", "hillsbrad_thoradin_gate",
                "hillsbrad_fields", "hillsbrad_dun_garok",
                "hillsbrad_western_strand", "hillsbrad_nethander",
                "hillsbrad_southshore",
            },
        },
    },
    tanaris = {
        id = "tanaris",
        -- 2.9.0: two points replaced, routes redrawn: its week starts again once, like Arathi's.
        layoutRev = 2,
        preferredMapID = 1446,
        mapName = L.FRONT_TANARIS_NAME or "Tanaris",
        dropdownLabel = L.FRONT_TANARIS_DROPDOWN or "Tanaris",
        mapIDs = { [71] = true, [1446] = true },
        mapNameNeedles = { "tanaris", "Танарис", "塔纳利斯" },
        allianceCapitalId = "tanaris_lost_rigger",
        hordeCapitalId = "tanaris_thistleshrub",
        panelHeads = {
            Alliance = "GNOME_MALE", Horde = "GOBLIN_MALE",
            faceInward = true, hordeMirror = false,
        },
        -- Placed on the Classic map (1446) from the client's own data: terrain (no circle
        -- leaves Tanaris, none on the mountains or the southern beach, both out of reach)
        -- and buildings (each circle holds the ruin, camp or hive it is named after).
        -- Capitals chosen by the author: the Alliance holds Lost Rigger Cove on the east
        -- coast, the Horde Thistleshrub Valley in the west. Two routes of four points around
        -- the Abyssal Sands, whose middle (the ruins of Broken Pillar) is the outpost. North:
        -- Waterspring Field, Noonshade Ruins, Sandsorrow Watch, the Noxious Lair. South:
        -- Southbreak Shore, the Gaping Chasm (rim), Eastmoon Ruins, Southmoon Ruins.
        -- Tanaris is the widest front map (6,900 yards across): radii 3.5 and 4.5 keep the
        -- circles at Ashenvale's size on the ground.
        zones = {
            Zone("tanaris_lost_rigger", { center = {72.7, 46.5}, radius = 4.5,
                status = "captured", isCapital = true }),
            Zone("tanaris_waterspring", { center = {61.0, 36.2}, radius = 3.5, prereqZones = {"tanaris_lost_rigger"} }),
            Zone("tanaris_noonshade", { center = {60.0, 25.0}, radius = 3.5, prereqZones = {"tanaris_waterspring"} }),
            Zone("tanaris_sandsorrow", { center = {40.6, 28.8}, radius = 3.5, prereqZones = {"tanaris_noonshade"} }),
            Zone("tanaris_noxious_lair", { center = {36.2, 45.0}, radius = 3.5, prereqZones = {"tanaris_sandsorrow"} }),
            Zone("tanaris_southbreak", { center = {62.0, 58.0}, radius = 3.5, prereqZones = {"tanaris_lost_rigger"} }),
            Zone("tanaris_gaping_chasm", { center = {55.3, 65.8}, radius = 3.5, prereqZones = {"tanaris_southbreak"} }),
            Zone("tanaris_eastmoon", { center = {46.5, 65.2}, radius = 3.5, prereqZones = {"tanaris_gaping_chasm"} }),
            Zone("tanaris_southmoon", { center = {40.6, 72.5}, radius = 3.5, prereqZones = {"tanaris_eastmoon"} }),
            Zone("tanaris_thistleshrub", { center = {29.8, 66.8}, radius = 4.5,
                prereqZones = {"tanaris_noxious_lair", "tanaris_southmoon"}, isCapital = true }),
        },
        prereqs = {
            Alliance = {
                tanaris_lost_rigger = {},
                tanaris_waterspring = {"tanaris_lost_rigger"},
                tanaris_noonshade = {"tanaris_waterspring"},
                tanaris_sandsorrow = {"tanaris_noonshade"},
                tanaris_noxious_lair = {"tanaris_sandsorrow"},
                tanaris_thistleshrub = {"tanaris_noxious_lair", "tanaris_southmoon"},
                tanaris_southbreak = {"tanaris_lost_rigger"},
                tanaris_gaping_chasm = {"tanaris_southbreak"},
                tanaris_eastmoon = {"tanaris_gaping_chasm"},
                tanaris_southmoon = {"tanaris_eastmoon"},
            },
            Horde = {
                tanaris_thistleshrub = {},
                tanaris_noxious_lair = {"tanaris_thistleshrub"},
                tanaris_sandsorrow = {"tanaris_noxious_lair"},
                tanaris_noonshade = {"tanaris_sandsorrow"},
                tanaris_waterspring = {"tanaris_noonshade"},
                tanaris_lost_rigger = {"tanaris_waterspring", "tanaris_southbreak"},
                tanaris_southmoon = {"tanaris_thistleshrub"},
                tanaris_eastmoon = {"tanaris_southmoon"},
                tanaris_gaping_chasm = {"tanaris_eastmoon"},
                tanaris_southbreak = {"tanaris_gaping_chasm"},
            },
        },
        displayOrder = {
            Alliance = {
                "tanaris_lost_rigger",
                "tanaris_waterspring", "tanaris_southbreak",
                "tanaris_noonshade", "tanaris_gaping_chasm",
                "tanaris_sandsorrow", "tanaris_eastmoon",
                "tanaris_noxious_lair", "tanaris_southmoon",
                "tanaris_thistleshrub",
            },
            Horde = {
                "tanaris_thistleshrub",
                "tanaris_noxious_lair", "tanaris_southmoon",
                "tanaris_sandsorrow", "tanaris_eastmoon",
                "tanaris_noonshade", "tanaris_gaping_chasm",
                "tanaris_waterspring", "tanaris_southbreak",
                "tanaris_lost_rigger",
            },
        },
    },
    riverglades = {
        id = "riverglades",
        preferredMapID = 2548,
        mapName = L.FRONT_RIVERGLADES_NAME or "Riverglades",
        dropdownLabel = L.FRONT_RIVERGLADES_DROPDOWN or "Riverglades",
        -- (A Forever zone: no older map id to alias.)
        mapIDs = { [2548] = true },
        mapNameNeedles = { "riverglades", "rives claires", "clarofluvial", "claros del río",
            "flusslande", "Лесоречье", "sendas do rio", "河林" },
        allianceCapitalId = "riverglades_farholde",
        hordeCapitalId = "riverglades_rogmar",
        panelHeads = {
            Alliance = "HUMAN_FEMALE", Horde = "ORC_FEMALE",
            faceInward = true, hordeMirror = false,
        },
        -- Placed from a player's proposal and the client's own data (terrain and buildings
        -- of map 2548, 4,850 x 3,233 yards). Each faction holds its own town: Farholde Keep
        -- in the south-east, Rog'mar in the middle. Powderfuse Port stays neutral. Two routes
        -- of four points. West: Meadowsbrook, Twilight's Shroud, Krol'dok Stronghold, Sunnyglade.
        -- East: Terral's Watch, Windstead, Bolder'ok, the tower on the road north-east of Rog'mar.
        -- (Krol'dok, 2.9.2: before its southern wall, on the flat ground of ~135 yd height. At
        -- 47.9, 32.6 it stood in the walled basin behind the gates, closed outside the instance
        -- (a player's report): the terrain alone does not see gates. Point ids and the front's
        -- mark are unchanged: no version cut, older clients simply cannot capture it there.)
        zones = {
            Zone("riverglades_farholde", { center = {64.6, 82.2}, radius = 4.5,
                status = "captured", isCapital = true }),
            Zone("riverglades_meadowsbrook", { center = {44.9, 80.6}, radius = 3.5, prereqZones = {"riverglades_farholde"} }),
            Zone("riverglades_twilight_shroud", { center = {29.0, 45.0}, radius = 3.5, prereqZones = {"riverglades_meadowsbrook"} }),
            Zone("riverglades_kroldok", { center = {43.5, 39.5}, radius = 3.5, prereqZones = {"riverglades_twilight_shroud"} }),
            Zone("riverglades_sunnyglade", { center = {48.4, 48.9}, radius = 3.5, prereqZones = {"riverglades_kroldok"} }),
            Zone("riverglades_terral_watch", { center = {60.2, 63.0}, radius = 3.5, prereqZones = {"riverglades_farholde"} }),
            Zone("riverglades_windstead", { center = {79.2, 33.8}, radius = 3.5, prereqZones = {"riverglades_terral_watch"} }),
            Zone("riverglades_bolderok", { center = {64.5, 16.6}, radius = 3.5, prereqZones = {"riverglades_windstead"} }),
            Zone("riverglades_tower", { center = {65.0, 42.6}, radius = 3.5, prereqZones = {"riverglades_bolderok"} }),
            Zone("riverglades_rogmar", { center = {59.0, 46.4}, radius = 4.5,
                prereqZones = {"riverglades_sunnyglade", "riverglades_tower"}, isCapital = true }),
        },
        prereqs = {
            Alliance = {
                riverglades_farholde = {},
                riverglades_meadowsbrook = {"riverglades_farholde"},
                riverglades_twilight_shroud = {"riverglades_meadowsbrook"},
                riverglades_kroldok = {"riverglades_twilight_shroud"},
                riverglades_sunnyglade = {"riverglades_kroldok"},
                riverglades_rogmar = {"riverglades_sunnyglade", "riverglades_tower"},
                riverglades_terral_watch = {"riverglades_farholde"},
                riverglades_windstead = {"riverglades_terral_watch"},
                riverglades_bolderok = {"riverglades_windstead"},
                riverglades_tower = {"riverglades_bolderok"},
            },
            Horde = {
                riverglades_rogmar = {},
                riverglades_sunnyglade = {"riverglades_rogmar"},
                riverglades_kroldok = {"riverglades_sunnyglade"},
                riverglades_twilight_shroud = {"riverglades_kroldok"},
                riverglades_meadowsbrook = {"riverglades_twilight_shroud"},
                riverglades_farholde = {"riverglades_meadowsbrook", "riverglades_terral_watch"},
                riverglades_tower = {"riverglades_rogmar"},
                riverglades_bolderok = {"riverglades_tower"},
                riverglades_windstead = {"riverglades_bolderok"},
                riverglades_terral_watch = {"riverglades_windstead"},
            },
        },
        displayOrder = {
            Alliance = {
                "riverglades_farholde",
                "riverglades_meadowsbrook", "riverglades_terral_watch",
                "riverglades_twilight_shroud", "riverglades_windstead",
                "riverglades_kroldok", "riverglades_bolderok",
                "riverglades_sunnyglade", "riverglades_tower",
                "riverglades_rogmar",
            },
            Horde = {
                "riverglades_rogmar",
                "riverglades_sunnyglade", "riverglades_tower",
                "riverglades_kroldok", "riverglades_bolderok",
                "riverglades_twilight_shroud", "riverglades_windstead",
                "riverglades_meadowsbrook", "riverglades_terral_watch",
                "riverglades_farholde",
            },
        },
    },
    dun_morogh = {
        id = "dun_morogh",
        preferredMapID = 1426,
        mapName = L.FRONT_DUN_MOROGH_NAME or "Dun Morogh",
        dropdownLabel = L.FRONT_DUN_MOROGH_DROPDOWN or "Dun Morogh",
        mapIDs = { [27] = true, [1426] = true },
        mapNameNeedles = { "dun morogh", "Дун Морог", "丹莫罗" },
        allianceCapitalId = "dm_gates",
        hordeCapitalId = "dm_helmsbed",
        panelHeads = {
            Alliance = "DWARF_FEMALE", Horde = "TROLL_MALE",
            faceInward = true, hordeMirror = false,
        },
        -- The last front before Ironforge, placed on the client's own terrain (map 1426,
        -- 4,925 x 3,283 yards). The Horde comes from Loch Modan: it holds Helm's Bed Lake, where
        -- both passes come out. The Alliance holds the crossroads at the foot of Ironforge's ramp,
        -- out of Kharanos. South: Iceflow Lake, the Grizzled Den, the Tundrid Hills, Gol'Bolar
        -- Quarry, Ironband's Compound. North: Misty Pine Refuge, Amberstill Ranch, North Gate Pass.
        -- No point in the gate outposts (walled basins) nor in Coldridge Valley (new characters).
        zones = {
            Zone("dm_gates", { center = {48.2, 44.6}, radius = 4, status = "captured", isCapital = true }),
            Zone("dm_iceflow", { center = {33.4, 40.0}, radius = 3, prereqZones = {"dm_gates"} }),
            Zone("dm_grizzled", { center = {42.5, 56.6}, radius = 3, prereqZones = {"dm_iceflow"} }),
            Zone("dm_tundrid", { center = {58.0, 58.6}, radius = 3, prereqZones = {"dm_grizzled"} }),
            Zone("dm_golbolar", { center = {69.4, 57.6}, radius = 3, prereqZones = {"dm_tundrid"} }),
            Zone("dm_ironband", { center = {77.0, 60.8}, radius = 3, prereqZones = {"dm_golbolar"} }),
            Zone("dm_misty", { center = {56.8, 45.2}, radius = 3, prereqZones = {"dm_gates"} }),
            Zone("dm_amberstill", { center = {64.3, 50.8}, radius = 3, prereqZones = {"dm_misty"} }),
            Zone("dm_north_pass", { center = {79.8, 45.2}, radius = 3, prereqZones = {"dm_amberstill"} }),
            Zone("dm_helmsbed", { center = {77.1, 52.8}, radius = 4,
                prereqZones = {"dm_ironband", "dm_north_pass"}, isCapital = true }),
        },
        prereqs = {
            Alliance = {
                dm_gates = {},
                dm_iceflow = {"dm_gates"},
                dm_grizzled = {"dm_iceflow"},
                dm_tundrid = {"dm_grizzled"},
                dm_golbolar = {"dm_tundrid"},
                dm_ironband = {"dm_golbolar"},
                dm_misty = {"dm_gates"},
                dm_amberstill = {"dm_misty"},
                dm_north_pass = {"dm_amberstill"},
                dm_helmsbed = {"dm_ironband", "dm_north_pass"},
            },
            Horde = {
                dm_helmsbed = {},
                dm_ironband = {"dm_helmsbed"},
                dm_golbolar = {"dm_ironband"},
                dm_tundrid = {"dm_golbolar"},
                dm_grizzled = {"dm_tundrid"},
                dm_iceflow = {"dm_grizzled"},
                dm_north_pass = {"dm_helmsbed"},
                dm_amberstill = {"dm_north_pass"},
                dm_misty = {"dm_amberstill"},
                dm_gates = {"dm_iceflow", "dm_misty"},
            },
        },
        displayOrder = {
            Alliance = {
                "dm_gates",
                "dm_iceflow", "dm_misty",
                "dm_grizzled", "dm_amberstill",
                "dm_tundrid", "dm_north_pass",
                "dm_golbolar", "dm_ironband",
                "dm_helmsbed",
            },
            Horde = {
                "dm_helmsbed",
                "dm_ironband", "dm_north_pass",
                "dm_golbolar", "dm_amberstill",
                "dm_tundrid", "dm_misty",
                "dm_grizzled", "dm_iceflow",
                "dm_gates",
            },
        },
    },
    darkshore = {
        id = "darkshore",
        preferredMapID = 1439,
        mapName = L.FRONT_DARKSHORE_NAME or "Darkshore",
        dropdownLabel = L.FRONT_DARKSHORE_DROPDOWN or "Darkshore",
        mapIDs = { [62] = true, [1439] = true },
        mapNameNeedles = {
            "darkshore", "sombrivage", "dunkelküste", "costa oscura", "costa negra",
            "темные берега", "Темные берега", "黑海岸",
        },
        allianceCapitalId = "dks_auberdine",
        hordeCapitalId = "dks_glaive",
        panelHeads = {
            Alliance = "NIGHTELF_MALE", Horde = "TROLL_FEMALE",
            faceInward = true, hordeMirror = false,
        },
        -- The last front before Darnassus, placed on the client's own terrain (map 1439,
        -- 6,550 x 4,367 yards). The Alliance holds the road south of Auberdine, out of reach of
        -- the town's guards and of Lesi's Bear Cave (always open); the Horde comes from Ashenvale
        -- and holds the road below the Master's Glaive. Road side: Ameth'Aran, Twilight Vale, the
        -- Grove of the Ancients (its west edge, away from the Ancients), Blackwood Den (the camp
        -- before the cave). Shore side: the Long Wash (below the capital, clear of the sentinels),
        -- Twilight Shore, Wildbend River (west bank), Remtravel's Excavation. Nothing north of Auberdine: the only
        -- graveyard of the Horde is at the south end.
        zones = {
            Zone("dks_auberdine", { center = {41.0, 54.7}, radius = 3, status = "captured", isCapital = true }),
            Zone("dks_amethara", { center = {43.4, 60.2}, radius = 2.4, prereqZones = {"dks_auberdine"} }),
            Zone("dks_vale", { center = {41.7, 68.6}, radius = 2.4, prereqZones = {"dks_amethara"} }),
            Zone("dks_grove", { center = {41.6, 79.4}, radius = 2.4, prereqZones = {"dks_vale"} }),
            Zone("dks_blackwood", { center = {42.8, 85.7}, radius = 2.4, prereqZones = {"dks_grove"} }),
            Zone("dks_wash", { center = {36.8, 54.0}, radius = 2.4, prereqZones = {"dks_auberdine"} }),
            Zone("dks_shore", { center = {37.7, 61.6}, radius = 2.4, prereqZones = {"dks_wash"} }),
            Zone("dks_wildbend", { center = {38.3, 75.7}, radius = 2.4, prereqZones = {"dks_shore"} }),
            Zone("dks_remtravel", { center = {36.3, 81.8}, radius = 2.4, prereqZones = {"dks_wildbend"} }),
            Zone("dks_glaive", { center = {40.0, 91.2}, radius = 3,
                prereqZones = {"dks_blackwood", "dks_remtravel"}, isCapital = true }),
        },
        prereqs = {
            Alliance = {
                dks_auberdine = {},
                dks_amethara = {"dks_auberdine"},
                dks_vale = {"dks_amethara"},
                dks_grove = {"dks_vale"},
                dks_blackwood = {"dks_grove"},
                dks_wash = {"dks_auberdine"},
                dks_shore = {"dks_wash"},
                dks_wildbend = {"dks_shore"},
                dks_remtravel = {"dks_wildbend"},
                dks_glaive = {"dks_blackwood", "dks_remtravel"},
            },
            Horde = {
                dks_glaive = {},
                dks_blackwood = {"dks_glaive"},
                dks_grove = {"dks_blackwood"},
                dks_vale = {"dks_grove"},
                dks_amethara = {"dks_vale"},
                dks_remtravel = {"dks_glaive"},
                dks_wildbend = {"dks_remtravel"},
                dks_shore = {"dks_wildbend"},
                dks_wash = {"dks_shore"},
                dks_auberdine = {"dks_amethara", "dks_wash"},
            },
        },
        displayOrder = {
            Alliance = {
                "dks_auberdine",
                "dks_amethara", "dks_wash",
                "dks_vale", "dks_shore",
                "dks_grove", "dks_wildbend",
                "dks_blackwood", "dks_remtravel",
                "dks_glaive",
            },
            Horde = {
                "dks_glaive",
                "dks_blackwood", "dks_remtravel",
                "dks_grove", "dks_wildbend",
                "dks_vale", "dks_shore",
                "dks_amethara", "dks_wash",
                "dks_auberdine",
            },
        },
    },
    stonetalon = {
        id = "stonetalon",
        preferredMapID = 1442,
        mapName = L.FRONT_STONETALON_NAME or "Stonetalon Mountains",
        dropdownLabel = L.FRONT_STONETALON_DROPDOWN or "Stonetalon Mountains",
        mapIDs = { [65] = true, [1442] = true },
        mapNameNeedles = { "stonetalon", "serres-rocheuses", "sierra espol", "steinkrall",
            "Когтистые горы", "torres de pedra", "石爪山" },
        allianceCapitalId = "stm_peak",
        hordeCapitalId = "stm_sun_rock",
        -- Redrawn after Kaelith's report (2027-01-02): this front's saved points are dropped once.
        layoutRev = 2,
        panelHeads = {
            Alliance = "NIGHTELF_MALE", Horde = "TAUREN_MALE",
            faceInward = true, hordeMirror = false,
        },
        -- The middle front of Kalimdor, placed on the client's own terrain (map 1442, 4,883 x
        -- 3,256 yards). Each side's capital is its own settlement: Stonetalon Peak, Sun Rock
        -- Retreat (its guild keep went to Camp Aparaje, GuildKeepSites). Two ways of four points.
        -- West, the road of the peak: north of Mirkfallon Lake, the lake, the pass and the floor
        -- of the Charred Vale. East, the road from Ashenvale: the mouth of the Talondeep Path,
        -- Blackwolf River, Windshear Crag, the crossroads below Sun Rock Retreat. No leg goes
        -- through a capital to reach the point after it, as Windshear Crag to Greatwood Vale did.
        zones = {
            Zone("stm_peak", { center = {37.0, 10.0}, radius = 3, status = "captured", isCapital = true }),
            Zone("stm_lake_north", { center = {47.0, 34.0}, radius = 2.5, prereqZones = {"stm_peak"} }),
            Zone("stm_mirkfallon", { center = {48.8, 45.9}, radius = 3, prereqZones = {"stm_lake_north"} }),
            Zone("stm_vale_pass", { center = {36.5, 50.0}, radius = 2.2, prereqZones = {"stm_mirkfallon"} }),
            Zone("stm_charred", { center = {35.0, 64.9}, radius = 3, prereqZones = {"stm_vale_pass"} }),
            Zone("stm_talondeep", { center = {74.2, 45.8}, radius = 3, prereqZones = {"stm_peak"} }),
            Zone("stm_blackwolf", { center = {61.3, 52.2}, radius = 3, prereqZones = {"stm_talondeep"} }),
            Zone("stm_crag", { center = {61.8, 62.5}, radius = 3, prereqZones = {"stm_blackwolf"} }),
            Zone("stm_sun_rock_road", { center = {53.25, 61.5}, radius = 2.5, prereqZones = {"stm_crag"} }),
            Zone("stm_sun_rock", { center = {47.0, 60.0}, radius = 2.5,
                prereqZones = {"stm_charred", "stm_sun_rock_road"}, isCapital = true }),
        },
        prereqs = {
            Alliance = {
                stm_peak = {},
                stm_lake_north = {"stm_peak"},
                stm_mirkfallon = {"stm_lake_north"},
                stm_vale_pass = {"stm_mirkfallon"},
                stm_charred = {"stm_vale_pass"},
                stm_talondeep = {"stm_peak"},
                stm_blackwolf = {"stm_talondeep"},
                stm_crag = {"stm_blackwolf"},
                stm_sun_rock_road = {"stm_crag"},
                stm_sun_rock = {"stm_charred", "stm_sun_rock_road"},
            },
            Horde = {
                stm_sun_rock = {},
                stm_charred = {"stm_sun_rock"},
                stm_vale_pass = {"stm_charred"},
                stm_mirkfallon = {"stm_vale_pass"},
                stm_lake_north = {"stm_mirkfallon"},
                stm_sun_rock_road = {"stm_sun_rock"},
                stm_crag = {"stm_sun_rock_road"},
                stm_blackwolf = {"stm_crag"},
                stm_talondeep = {"stm_blackwolf"},
                stm_peak = {"stm_lake_north", "stm_talondeep"},
            },
        },
        displayOrder = {
            Alliance = {
                "stm_peak",
                "stm_lake_north", "stm_talondeep",
                "stm_mirkfallon", "stm_blackwolf",
                "stm_vale_pass", "stm_crag",
                "stm_charred", "stm_sun_rock_road",
                "stm_sun_rock",
            },
            Horde = {
                "stm_sun_rock",
                "stm_charred", "stm_sun_rock_road",
                "stm_vale_pass", "stm_crag",
                "stm_mirkfallon", "stm_blackwolf",
                "stm_lake_north", "stm_talondeep",
                "stm_peak",
            },
        },
    },
    barrens = {
        id = "barrens",
        preferredMapID = 1413,
        mapName = L.FRONT_BARRENS_NAME or "The Barrens",
        dropdownLabel = L.FRONT_BARRENS_DROPDOWN or "The Barrens",
        mapIDs = { [10] = true, [1413] = true },
        mapNameNeedles = { "barrens", "tarides", "brachland", "baldíos", "baldios", "sertões", "贫瘠之地" },
        allianceCapitalId = "bar_honors_stand",
        hordeCapitalId = "bar_far_watch",
        panelHeads = {
            Alliance = "HUMAN_MALE", Horde = "TAUREN_FEMALE",
            faceInward = true, hordeMirror = false,
        },
        -- Between Stonetalon and Durotar, placed on the client's own terrain (map 1413, 10,133 x
        -- 6,756 yards: the widest front map, so radii 1.5 and 2 give the size of the other fronts,
        -- 91 and 122 yards). Only the north of the zone is used, in a ring around the Crossroads.
        -- Each side holds the ground where its road comes in: the Alliance Honor's Stand, where the
        -- Stonetalon road comes out, the Horde the Durotar road short of Far Watch Post. North: the
        -- Dry Hills (the plain at their east foot), the Gold Road, the Sludge Fen, Grol'dom Farm.
        -- South: the Forgotten Pools, Lushwater Oasis, the Stagnant Oasis, Thorn Hill (its east
        -- plain). Nothing at the Crossroads, Ratchet, Mor'shan or the Wailing Caverns; the guild
        -- keep (54, 46) is 245 yards clear of the nearest circle.
        zones = {
            Zone("bar_honors_stand", { center = {37.0, 27.2}, radius = 2, status = "captured", isCapital = true }),
            Zone("bar_forgotten_pools", { center = {46.0, 24.4}, radius = 1.5, prereqZones = {"bar_honors_stand"} }),
            Zone("bar_lushwater", { center = {45.3, 41.6}, radius = 1.5, prereqZones = {"bar_forgotten_pools"} }),
            Zone("bar_stagnant", { center = {55.9, 39.6}, radius = 1.5, prereqZones = {"bar_lushwater"} }),
            Zone("bar_thorn_hill", { center = {60.2, 29.0}, radius = 1.5, prereqZones = {"bar_stagnant"} }),
            Zone("bar_dry_hills", { center = {44.7, 14.6}, radius = 1.5, prereqZones = {"bar_honors_stand"} }),
            Zone("bar_gold_road", { center = {49.6, 13.6}, radius = 1.5, prereqZones = {"bar_dry_hills"} }),
            Zone("bar_sludge_fen", { center = {55.2, 9.0}, radius = 1.5, prereqZones = {"bar_gold_road"} }),
            Zone("bar_groldom", { center = {55.5, 21.3}, radius = 1.5, prereqZones = {"bar_sludge_fen"} }),
            Zone("bar_far_watch", { center = {59.9, 21.2}, radius = 2,
                prereqZones = {"bar_thorn_hill", "bar_groldom"}, isCapital = true }),
        },
        prereqs = {
            Alliance = {
                bar_honors_stand = {},
                bar_forgotten_pools = {"bar_honors_stand"},
                bar_lushwater = {"bar_forgotten_pools"},
                bar_stagnant = {"bar_lushwater"},
                bar_thorn_hill = {"bar_stagnant"},
                bar_dry_hills = {"bar_honors_stand"},
                bar_gold_road = {"bar_dry_hills"},
                bar_sludge_fen = {"bar_gold_road"},
                bar_groldom = {"bar_sludge_fen"},
                bar_far_watch = {"bar_thorn_hill", "bar_groldom"},
            },
            Horde = {
                bar_far_watch = {},
                bar_thorn_hill = {"bar_far_watch"},
                bar_stagnant = {"bar_thorn_hill"},
                bar_lushwater = {"bar_stagnant"},
                bar_forgotten_pools = {"bar_lushwater"},
                bar_groldom = {"bar_far_watch"},
                bar_sludge_fen = {"bar_groldom"},
                bar_gold_road = {"bar_sludge_fen"},
                bar_dry_hills = {"bar_gold_road"},
                bar_honors_stand = {"bar_forgotten_pools", "bar_dry_hills"},
            },
        },
        displayOrder = {
            Alliance = {
                "bar_honors_stand",
                "bar_forgotten_pools", "bar_dry_hills",
                "bar_lushwater", "bar_gold_road",
                "bar_stagnant", "bar_sludge_fen",
                "bar_thorn_hill", "bar_groldom",
                "bar_far_watch",
            },
            Horde = {
                "bar_far_watch",
                "bar_thorn_hill", "bar_groldom",
                "bar_stagnant", "bar_sludge_fen",
                "bar_lushwater", "bar_gold_road",
                "bar_forgotten_pools", "bar_dry_hills",
                "bar_honors_stand",
            },
        },
    },
    tirisfal = {
        id = "tirisfal",
        preferredMapID = 1420,
        mapName = L.FRONT_TIRISFAL_NAME or "Tirisfal Glades",
        dropdownLabel = L.FRONT_TIRISFAL_DROPDOWN or "Tirisfal Glades",
        mapIDs = { [18] = true, [1420] = true },
        mapNameNeedles = { "tirisfal", "Тирисфаль", "提瑞斯法" },
        allianceCapitalId = "tir_crusader",
        hordeCapitalId = "tir_lordaeron",
        panelHeads = {
            Alliance = "HUMAN_FEMALE", Horde = "UNDEAD_FEMALE",
            faceInward = true, hordeMirror = false,
        },
        -- The last front before Undercity, placed on the client's own terrain (map 1420,
        -- 4,519 x 3,013 yards). The Alliance holds Crusader Outpost in the east, near its
        -- graveyard (Faol's Rest) and the Bulwark road; the Horde holds the road before the
        -- gate of the Ruins of Lordaeron, short of the courtyard and its dungeon door. Outer
        -- route: the North Coast, Garren's Haunt, Agamand Mills, Solliden Farmstead, Nightmare
        -- Vale (beside the Silverpine road). Inner route: Brightwater Lake, Brill (its west
        -- entrance, away from the inn), Cold Hearth Manor. Nothing at Deathknell (new characters).
        zones = {
            Zone("tir_crusader", { center = {79.0, 57.8}, radius = 4.5,
                status = "captured", isCapital = true }),
            Zone("tir_north_coast", { center = {68.5, 29.0}, radius = 3.5, prereqZones = {"tir_crusader"} }),
            Zone("tir_garren", { center = {59.1, 33.8}, radius = 3.5, prereqZones = {"tir_north_coast"} }),
            Zone("tir_agamand", { center = {48.0, 34.0}, radius = 3.5, prereqZones = {"tir_garren"} }),
            Zone("tir_solliden", { center = {37.7, 49.6}, radius = 3.5, prereqZones = {"tir_agamand"} }),
            Zone("tir_nightmare", { center = {46.0, 65.0}, radius = 3.5, prereqZones = {"tir_solliden"} }),
            Zone("tir_brightwater", { center = {69.5, 55.3}, radius = 3.5, prereqZones = {"tir_crusader"} }),
            Zone("tir_brill", { center = {57.9, 51.6}, radius = 3.5, prereqZones = {"tir_brightwater"} }),
            Zone("tir_cold_hearth", { center = {51.0, 57.1}, radius = 3.5, prereqZones = {"tir_brill"} }),
            Zone("tir_lordaeron", { center = {61.9, 63.7}, radius = 4.5,
                prereqZones = {"tir_nightmare", "tir_cold_hearth"}, isCapital = true }),
        },
        prereqs = {
            Alliance = {
                tir_crusader = {},
                tir_north_coast = {"tir_crusader"},
                tir_garren = {"tir_north_coast"},
                tir_agamand = {"tir_garren"},
                tir_solliden = {"tir_agamand"},
                tir_nightmare = {"tir_solliden"},
                tir_brightwater = {"tir_crusader"},
                tir_brill = {"tir_brightwater"},
                tir_cold_hearth = {"tir_brill"},
                tir_lordaeron = {"tir_nightmare", "tir_cold_hearth"},
            },
            Horde = {
                tir_lordaeron = {},
                tir_nightmare = {"tir_lordaeron"},
                tir_solliden = {"tir_nightmare"},
                tir_agamand = {"tir_solliden"},
                tir_garren = {"tir_agamand"},
                tir_north_coast = {"tir_garren"},
                tir_cold_hearth = {"tir_lordaeron"},
                tir_brill = {"tir_cold_hearth"},
                tir_brightwater = {"tir_brill"},
                tir_crusader = {"tir_north_coast", "tir_brightwater"},
            },
        },
        displayOrder = {
            Alliance = {
                "tir_crusader",
                "tir_north_coast", "tir_brightwater",
                "tir_garren", "tir_brill",
                "tir_agamand", "tir_cold_hearth",
                "tir_solliden", "tir_nightmare",
                "tir_lordaeron",
            },
            Horde = {
                "tir_lordaeron",
                "tir_nightmare", "tir_cold_hearth",
                "tir_solliden", "tir_brill",
                "tir_agamand", "tir_brightwater",
                "tir_garren", "tir_north_coast",
                "tir_crusader",
            },
        },
    },
}

Overlord.Fronts.Order = {"arathi", "loch_modan", "durotar", "ashenvale", "elwynn", "redridge", "hillsbrad", "tanaris", "riverglades", "dun_morogh", "tirisfal", "darkshore", "stonetalon", "barrens"}
if not Overlord.Fronts.activeFrontId then
    Overlord.Fronts.activeFrontId = "arathi"
end

local function OrderedFronts(self)
    local fronts = {}
    for _, frontId in ipairs(self.Order or {}) do
        local front = self.Registry and self.Registry[frontId]
        if front then
            table.insert(fronts, front)
        end
    end
    return fronts
end

function Overlord.Fronts:GetFront(frontId)
    return self.Registry and self.Registry[frontId or self.activeFrontId]
end

function Overlord.Fronts:GetCurrentFront()
    return self:GetFront(self.activeFrontId)
end

function Overlord.Fronts:GetZone(zoneId, frontId)
    if not zoneId then return nil end
    if frontId then
        local front = self:GetFront(frontId)
        for _, zone in ipairs((front and front.zones) or {}) do
            if zone.id == zoneId then return zone, front end
        end
        return nil
    end
    local index = self:_ZoneIndex()
    local zone = index.zone[zoneId]
    if zone then return zone, index.front[zoneId] end
    return nil
end

-- zoneId -> (zone, front) over every front in Order, first front wins (same answer
-- as the former scan). A full-map ZA apply called GetZone hundreds of times, each
-- allocating a fronts list and scanning ~70 zones (perf audit 2026-10-01). The
-- signature (each front's zones table and length) rebuilds it if a list changes.
function Overlord.Fronts:_ZoneIndex()
    local index = self._zoneIndexCache
    local order, registry = self.Order or {}, self.Registry or {}
    if index then
        local valid = index.orderLen == #order
        for i = 1, #order do
            if not valid then break end
            local front = registry[order[i]]
            local zones = front and front.zones
            valid = index.lists[i] == zones and index.lengths[i] == (zones and #zones or 0)
        end
        if valid then return index end
    end
    index = { zone = {}, front = {}, lists = {}, lengths = {}, orderLen = #order }
    for i = 1, #order do
        local front = registry[order[i]]
        local zones = front and front.zones
        index.lists[i], index.lengths[i] = zones, zones and #zones or 0
        for _, zone in ipairs(zones or {}) do
            if zone.id ~= nil and index.zone[zone.id] == nil then
                index.zone[zone.id], index.front[zone.id] = zone, front
            end
        end
    end
    self._zoneIndexCache = index
    return index
end

function Overlord.Fronts:IsKnownZoneId(zoneId)
    return self:GetZone(zoneId) ~= nil
end

-- Second retour : true quand la carte a ete validee par C_Map (resultat stable).
local function ComputeFrontMapID(front)
    -- Les coordonnees de ce registre sont celles de la carte Vanilla.
    -- Ne pas choisir au hasard un alias Retail si les deux cartes existent.
    if front.preferredMapID then
        local ok, info = pcall(C_Map.GetMapInfo, front.preferredMapID)
        if ok and info and MapTypeAllowsFrontOverlay(info.mapType) then
            return front.preferredMapID, true
        end
    end
    local function PickZoneMapID()
        local fallback = nil
        for mapID in pairs(front.mapIDs or {}) do
            fallback = fallback or mapID
            local ok, info = pcall(C_Map.GetMapInfo, mapID)
            if ok and info and MapTypeAllowsFrontOverlay(info.mapType) then
                return mapID, true
            end
        end
        return fallback, false
    end
    if front.resolvedMapID then
        local ok, info = pcall(C_Map.GetMapInfo, front.resolvedMapID)
        if ok and info and MapTypeAllowsFrontOverlay(info.mapType) then
            return front.resolvedMapID, true
        end
        -- resolvedMapID peut etre Kalimdor (1) via la hierarchie : preferer la Zone locale.
        return PickZoneMapID()
    end
    return PickZoneMapID()
end

-- Appele des milliers de fois par minute (minicarte, HUD, sync) : les cartes ne
-- changent pas en session, on memorise le resultat valide par front. Un
-- resultat non valide (donnees de carte pas encore pretes) est recalcule.
function Overlord.Fronts:GetMapID(frontId)
    local front = self:GetFront(frontId)
    if not front then return nil end
    -- Raw ids compared (up to ~400 calls/s while moving): no key string per call.
    local preferred, resolved = front.preferredMapID, front.resolvedMapID
    if front._olMapIDSet and front._olMapIDPref == preferred and front._olMapIDRes == resolved then
        return front._olMapID
    end
    local mapID, validated = ComputeFrontMapID(front)
    -- Ne figer que la carte preferee (ou une carte validee s'il n'y en a pas) :
    -- une carte de secours prise pendant que la preferee n'etait pas prete doit
    -- ceder sa place des que la preferee est disponible.
    if validated and (not front.preferredMapID or mapID == front.preferredMapID) then
        front._olMapIDSet, front._olMapIDPref, front._olMapIDRes, front._olMapID = true, preferred, resolved, mapID
    end
    return mapID
end

function Overlord.Fronts:GetMapName(frontId)
    local front = self:GetFront(frontId)
    return front and front.mapName or ""
end

function Overlord.Fronts:GetCapitalId(faction, frontId)
    local front = self:GetFront(frontId)
    if not front then return nil end
    return (faction == "Horde") and front.hordeCapitalId or front.allianceCapitalId
end

function Overlord.Fronts:GetEnemyCapitalId(attackingFaction, frontId)
    local enemy = (attackingFaction == "Horde") and "Alliance" or "Horde"
    return self:GetCapitalId(enemy, frontId)
end

-- mapID -> { front = front|false, at = resolved map id }. The registry is static and
-- the walk does not depend on the active front, so a finished walk is final. Outside
-- every front the walk (5 levels, map info and name needles of every front) ran on
-- each strategic tick and each layer event. A walk cut short by missing map data
-- (loading screen) is not remembered.
local frontByMapID = {}
function Overlord.Fronts:ResolveFrontByMapID(mapID)
    if not mapID then return nil end
    local cached = frontByMapID[mapID]
    if cached then
        if not cached.front then return nil end
        cached.front.resolvedMapID = cached.at
        return cached.front
    end
    local function remember(front, at)
        frontByMapID[mapID] = { front = front or false, at = at }
        if front then front.resolvedMapID = at end
        return front or nil
    end
    local seen = {}
    local currentMapID = mapID
    local depth = 0
    local fronts = OrderedFronts(self)
    while currentMapID and currentMapID > 0 and not seen[currentMapID] and depth < 5 do
        seen[currentMapID] = true
        for _, front in ipairs(fronts) do
            if front.excludedMapIDs and front.excludedMapIDs[currentMapID] then
                return remember(nil)
            end
            if front.mapIDs and front.mapIDs[currentMapID] then
                return remember(front, currentMapID)
            end
        end

        local ok, info = pcall(C_Map.GetMapInfo, currentMapID)
        if not ok or not info then return nil end
        if info.name then
            for _, front in ipairs(fronts) do
                if not NameMatches(info.name, front.excludedNameNeedles or {}) and NameMatches(info.name, front.mapNameNeedles or {}) then
                    if front.mapIDs then front.mapIDs[currentMapID] = true end
                    return remember(front, currentMapID)
                end
            end
        end
        currentMapID = info.parentMapID or 0
        depth = depth + 1
    end
    return remember(nil)
end

function Overlord.Fronts:ResolveFrontByOverlayMapID(mapID)
    if not mapID then return nil end
    if overlayFrontByMapID[mapID] ~= nil then
        local cached = overlayFrontByMapID[mapID]
        return cached == false and nil or cached
    end
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    if not ok or not info then
        overlayFrontByMapID[mapID] = false
        return nil
    end
    if not MapTypeAllowsFrontOverlay(info.mapType) then
        overlayFrontByMapID[mapID] = false
        return nil
    end
    for _, front in ipairs(OrderedFronts(self)) do
        if front.excludedMapIDs and front.excludedMapIDs[mapID] then
            overlayFrontByMapID[mapID] = false
            return nil
        end
        if front.mapIDs and front.mapIDs[mapID] then
            overlayFrontByMapID[mapID] = front
            return front
        end
        if info.name
            and not NameMatches(info.name, front.excludedNameNeedles or {})
            and NameMatches(info.name, front.mapNameNeedles or {}) then
            overlayFrontByMapID[mapID] = front
            return front
        end
    end
    overlayFrontByMapID[mapID] = false
    return nil
end

function Overlord.Fronts:IsFrontMapID(mapID, frontId)
    local front = self:ResolveFrontByMapID(mapID)
    return front and (not frontId or front.id == frontId) or false
end

function Overlord.Fronts:IsActiveFrontMapID(mapID)
    return self:IsFrontMapID(mapID, self.activeFrontId)
end

function Overlord.Fronts:Activate(frontId)
    local front = self:GetFront(frontId)
    if not front then return nil end
    local prevId = self.activeFrontId
    local changed = prevId ~= front.id or Overlord.ZoneDatabase ~= front.zones
    if prevId ~= front.id then
        -- (Not at login, when the front of the save comes back: the front picked in the panel stays.)
        if Overlord.IsInitialized and OverlordDB and OverlordDB.config then
            OverlordDB.config.uiPanelFrontId = nil
        end
        if Overlord.IsInitialized and Overlord.UI and Overlord.UI:IsVisible() then
            C_Timer.After(0, function()
                if Overlord.UI and Overlord.UI.Refresh then
                    Overlord.UI:RequestRefresh()
                end
            end)
        end
    end
    self.activeFrontId = front.id
    Overlord.ZoneDatabase = front.zones
    if Overlord.Zones and Overlord.Zones.RebuildZoneLookup then
        Overlord.Zones:RebuildZoneLookup()
    end
    if changed and Overlord.MapMarkers then
        wipe(overlayFrontByMapID)
        if Overlord.MapMarkers.HideAllOverlays then Overlord.MapMarkers:HideAllOverlays() end
        if Overlord.MapMarkers.HideAllPaths then Overlord.MapMarkers:HideAllPaths() end
        if Overlord.MapMarkers.HideMinimapPins then Overlord.MapMarkers:HideMinimapPins() end
        if Overlord.MapMarkers.OnActiveFrontChanged then Overlord.MapMarkers:OnActiveFrontChanged() end
    end
    -- Init login : ApplyFactionConfig + RestoreZoneState dans Core:Initialize().
    -- Ici (front actif en jeu) : ne pas reset owner/status - sync inactive + passive
    -- tiennent les objets zone à jour ; un reset effaçait l'état frais et rechargeait une DB stale.
    if changed and Overlord.IsInitialized and Overlord.Zones and Overlord.PlayerFaction then
        Overlord.Zones:ApplyFrontPrereqs(Overlord.PlayerFaction, front.zones)
        Overlord.Zones:UpdateAvailableZones()
        if Overlord.UI and Overlord.UI.Refresh then
            Overlord.UI:RequestRefresh()
        end
        C_Timer.After(0.5, function()
            if not Overlord.IsInitialized or Overlord.InstanceSuspended then return end
            if Overlord.Fronts.activeFrontId ~= front.id then return end
            -- (The front just opened for everybody: its map is still blank, nobody asks.)
            if Overlord.IsDayTurnQuiet and Overlord:IsDayTurnQuiet() then return end
            if Overlord.Sync and Overlord.Sync.SendSyncRequest then
                Overlord.Sync:SendSyncRequest()
            end
        end)
    end
    return front
end

-- The rules of the campaign are part of each front's layout: captures, defence reports and maps
-- never cross with a version that has others, and the points saved by it are cleaned once
-- (ForgetRedrawnFronts). Campaign.lua adds a hash of its lines and delays to the same number.
-- Raise the token with any other change of these rules; never use a value again (1: one front
-- per day, 2.12; 2: kept for its end, never released).
Overlord.Fronts.DAY_TOKEN = 3
for _, front in pairs(Overlord.Fronts.Registry) do
    front.layoutRev = (tonumber(front.layoutRev) or 0) + 10 * Overlord.Fronts.DAY_TOKEN
end

Overlord.Fronts:Activate(Overlord.Fronts.activeFrontId)

-- ==================== The open fronts (Campaign.lua) ====================
do
    local DAY, WEEK = 86400, 604800
    -- Tuesday 2020-01-07 08:00 UTC. The regions' weeks start 7, 20 and 39 h after it: same number.
    local WEEK_ZERO = 1578384000

    -- nil while the region's week is only a guess (Core GetLastResetTimestamp).
    local function WeekStart()
        local start = Overlord.GetCurrentCampaignStartTs and Overlord:GetCurrentCampaignStartTs() or 0
        if start <= 0 or (Overlord.IsCampaignWeekGuessed and Overlord:IsCampaignWeekGuessed()) then return nil end
        return start
    end

    local today = { from = 0, to = 0 }
    -- The calendar day (kill bar, panels shown once a day): its number, nil while the week is unknown,
    -- and the second it ends. It turns at the hour of the region's weekly reset.
    function Overlord.Fronts:GetDayTurn()
        if not self.CAMPAIGN then return nil end
        local now = Overlord.ServerNow and Overlord.ServerNow() or time()
        if now < today.from or now >= today.to then
            local start = WeekStart()
            if start then
                local n = math.floor((now - start) / DAY)
                today.from, today.to = start + n * DAY, start + (n + 1) * DAY
                today.serial = math.floor((start - WEEK_ZERO) / WEEK + 0.5) * 7 + n
            else
                today.from, today.to, today.serial = now, now + 5, nil
            end
        end
        return today.serial, today.to
    end

    -- When the front opened; false: closed; nil: not known (week or ruleset not sure yet).
    local function OpenedAt(frontId)
        local C = Overlord.Campaign
        if not C then return nil end
        for _, c in ipairs(C.CONTINENTS) do
            local state = C:State(c)
            if not state then return nil end
            if C.IsOpen(state, frontId) then return state.openedAt end
        end
        return false
    end

    -- The front open on a continent ("EK", "K"; by default the player's, else the Eastern Kingdoms);
    -- nil during the siege of a city, or while not known. Two are open at a fork: the one we stood on last.
    function Overlord.Fronts:GetOpenFrontId(continent)
        local C = Overlord.Campaign
        if not self.CAMPAIGN or not C then return nil end
        local state = C:State(continent or Overlord.GetPlayerContinent and Overlord:GetPlayerContinent() or "EK")
        if not state then return nil end
        return state.other and state.other == self.activeFrontId and state.other or state.front
    end

    -- "Loch Modan", or "Loch Modan or Riverglades".
    function Overlord.Fronts:EitherName(frontId, other)
        local function Name(id)
            local front = self.Registry[id]
            return self:GetFeaturedFrontDisplayName(id) or front and front.mapName or id
        end
        if not other then return Name(frontId) end
        return string.format(L and L.CAMPAIGN_EITHER or "%s / %s", Name(frontId), Name(other))
    end

    -- Closed, or not known to be open. For what starts here only: never to refuse what is heard.
    function Overlord.Fronts:IsFrontClosed(frontId)
        return self.CAMPAIGN == true and frontId ~= nil and not OpenedAt(frontId)
    end

    -- Behind a front's name in a menu: "(held: Horde)", "(closed)" on no road, or nothing.
    function Overlord.Fronts:GetClosedTag(frontId)
        if not self.CAMPAIGN or not L or not frontId or OpenedAt(frontId) ~= false then return "" end
        local holder = Overlord.Campaign:Holder(frontId)
        local side = holder and (holder == "Horde" and FACTION_HORDE or holder == "Alliance" and FACTION_ALLIANCE or holder)
        local tag = side and L.FRONT_HELD_TAG and string.format(L.FRONT_HELD_TAG, side) or L.FRONT_CLOSED_TAG
        return tag and (" |cFF999999" .. tag .. "|r") or ""
    end

    -- A capture counts on the map when its front is open and it is later than the opening: judged by
    -- its own server time, never by its arrival. true, false, or nil while not known.
    function Overlord.Fronts:IsFactDateOpen(frontId, ts)
        if not self.CAMPAIGN then return true end
        local openedAt = OpenedAt(frontId)
        if openedAt == nil then return nil end
        return openedAt and (tonumber(ts) or 0) > openedAt or false
    end

    -- A time off the network: NormalizeRemoteTimestamp may replace it by the reader's own clock,
    -- so the time as written and the one kept must both count.
    function Overlord.Fronts:IsRemoteFactOpen(frontId, raw, normalized)
        return self:IsFactDateOpen(frontId, raw) == true and self:IsFactDateOpen(frontId, normalized) == true
    end

    -- A map or saved entry. Neutral always passes. A capital only in its own hands, dated the week's
    -- start: taken, it moved the line, so no map ever shows it fallen.
    function Overlord.Fronts:IsEntryOpen(zoneId, owner, capturedAt)
        if not self.CAMPAIGN or not owner then return true end
        local front = select(2, self:GetZone(zoneId))
        if not front then return true end
        local home = zoneId == front.allianceCapitalId and "Alliance" or zoneId == front.hordeCapitalId and "Horde"
        if not home then return self:IsFactDateOpen(front.id, capturedAt) end
        if owner == home and Overlord.GetCurrentCampaignStartTs
            and math.floor(tonumber(capturedAt) or 0) == Overlord:GetCurrentCampaignStartTs() then return true end
        if OpenedAt(front.id) == nil then return nil end
        return false
    end
end

-- ==================== Front mis en avant (images, noms) ====================

local FEATURED_FRONT_ART = {
    arathi = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-ArathiHighlands.blp",
    loch_modan = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-LochModan.blp",
    durotar = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-Durotar.blp",
    ashenvale = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-Ashenvale.blp",
    elwynn = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-ElwynnForest.blp",
    redridge = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-RedridgeMountains.blp",
    hillsbrad = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-HillsbradFoothills.blp",
    tanaris = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-Tanaris.blp",
    darkshore = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-Darkshore.blp",
    stonetalon = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-StonetalonMountains.blp",
    barrens = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-NorthernBarrens.blp",
    -- (The client has no WarBoard picture of this Forever zone: Westfall's farmland.)
    riverglades = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-Westfall.blp",
    dun_morogh = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-DunMorogh.blp",
    tirisfal = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-TirisfalGlades.blp",
}

-- Outside a war front: the player's homeland, same WarBoard art as the fronts.
-- There is no capital-city WarBoard; each race's starting zone holds its capital
-- (Elwynn/Stormwind, Durotar/Orgrimmar, Dun Morogh/Ironforge and Gnomeregan,
-- Teldrassil/Darnassus, Tirisfal/Undercity, Mulgore/Thunder Bluff). Forever
-- races only. Skyborne (Zephras Isle, no WarBoard art) take their faction's
-- capital: Stormwind (Elwynn) for Alliance, Orgrimmar (Durotar) for Horde.
local HOME_ART_DIR = "Interface\\QuestionFrame\\Answer-WarBoard-Classic-"
local HOME_ART_BY_RACE = {
    Human = "ElwynnForest", Dwarf = "DunMorogh", Gnome = "DunMorogh", NightElf = "Teldrassil",
    Orc = "Durotar", Troll = "Durotar", Scourge = "TirisfalGlades", Tauren = "Mulgore",
}
local HOME_ART_BY_FACTION = { Alliance = "ElwynnForest", Horde = "Durotar" }

local function HomeRaceAndFaction()
    local raceFile = UnitRace and select(2, UnitRace("player"))
    -- One token per race (any spelling of Skyborne becomes "Skyborne").
    local sync = Overlord.Sync
    if raceFile and sync and sync.NormalizeRaceFileToken then
        raceFile = sync:NormalizeRaceFileToken(raceFile) or raceFile
    end
    return raceFile, Overlord.PlayerFaction or UnitFactionGroup("player") or ""
end

function Overlord.Fronts:GetHomeArtPath()
    local raceFile, faction = HomeRaceAndFaction()
    local art = raceFile and HOME_ART_BY_RACE[raceFile] or HOME_ART_BY_FACTION[faction]
    return art and (HOME_ART_DIR .. art .. ".blp") or nil
end

-- Short race motto shown as the panel title outside a front (Locales HOME_MOTTOS).
function Overlord.Fronts:GetHomeMotto()
    local mottos = Overlord.L and Overlord.L.HOME_MOTTOS
    if type(mottos) ~= "table" then return nil end
    local raceFile, faction = HomeRaceAndFaction()
    return raceFile and mottos[raceFile] or mottos[faction]
end

local FEATURED_FRONT_NAME_KEYS = {
    arathi = "FRONT_ARATHI_NAME",
    loch_modan = "FRONT_LOCH_MODAN_NAME",
    durotar = "FRONT_DUROTAR_NAME",
    ashenvale = "FRONT_ASHENVALE_NAME",
    elwynn = "FRONT_ELWYNN_NAME",
    redridge = "FRONT_REDRIDGE_NAME",
    hillsbrad = "FRONT_HILLSBRAD_NAME",
    tanaris = "FRONT_TANARIS_NAME",
    darkshore = "FRONT_DARKSHORE_NAME",
    stonetalon = "FRONT_STONETALON_NAME",
    barrens = "FRONT_BARRENS_NAME",
    riverglades = "FRONT_RIVERGLADES_NAME",
    dun_morogh = "FRONT_DUN_MOROGH_NAME",
    tirisfal = "FRONT_TIRISFAL_NAME",
}

function Overlord.Fronts:GetFeaturedFrontArtPath(frontId)
    if not frontId then return nil end
    return FEATURED_FRONT_ART[frontId]
end

function Overlord.Fronts:GetFeaturedFrontDisplayName(frontId)
    if not frontId then return nil end
    local key = FEATURED_FRONT_NAME_KEYS[frontId]
    if not key or not L then return nil end
    local name = L[key]
    if not name or name == "" then return nil end
    return name
end

-- Mini-icone identite front (panneau activite recente) : vignettes WarBoard Blizzard.
function Overlord.Fronts:GetFrontActivityIcon(frontId)
    if not frontId then return nil end
    local art = FEATURED_FRONT_ART[frontId]
    if not art then return nil end
    return {
        kind = "texture",
        path = art,
        texCoord = { 0.18, 0.82, 0.12, 0.88 },
    }
end

-- The player fights on an open front (either one) or in the besieged city: kill bar, +1 platinum.
function Overlord.Fronts:IsFeaturedFrontActive()
    if Overlord.InActiveFront == true then return not self:IsFrontClosed(self.activeFrontId) end
    return Overlord.CampaignLog ~= nil and Overlord.CampaignLog:Here() ~= nil
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["Fronts.lua"] = function() return { overlayFrontByMapID = overlayFrontByMapID, CAPTURE_RADIUS_SCALE = CAPTURE_RADIUS_SCALE, ARATHI_ALLIANCE_PREREQS = ARATHI_ALLIANCE_PREREQS, ARATHI_HORDE_PREREQS = ARATHI_HORDE_PREREQS, LOCH_ALLIANCE_PREREQS = LOCH_ALLIANCE_PREREQS, LOCH_HORDE_PREREQS = LOCH_HORDE_PREREQS, DUROTAR_ALLIANCE_PREREQS = DUROTAR_ALLIANCE_PREREQS, DUROTAR_HORDE_PREREQS = DUROTAR_HORDE_PREREQS, ELWYNN_ALLIANCE_PREREQS = ELWYNN_ALLIANCE_PREREQS, ELWYNN_HORDE_PREREQS = ELWYNN_HORDE_PREREQS, ASHENVALE_ALLIANCE_PREREQS = ASHENVALE_ALLIANCE_PREREQS, ASHENVALE_HORDE_PREREQS = ASHENVALE_HORDE_PREREQS, frontByMapID = frontByMapID, FEATURED_FRONT_ART = FEATURED_FRONT_ART, HOME_ART_DIR = HOME_ART_DIR, HOME_ART_BY_RACE = HOME_ART_BY_RACE, HOME_ART_BY_FACTION = HOME_ART_BY_FACTION, FEATURED_FRONT_NAME_KEYS = FEATURED_FRONT_NAME_KEYS } end
