-- Vanilla ground references (Questie v10.0.0 classicNpcDB), published subzone
-- coordinates and restored Elwynn layout samples; see docs/forever-capture-locations.md.
-- These checks test capture reach and map selection, not server terrain navigation.
Overlord = { L = { ZONE_NAMES = {} } }
Enum = { UIMapType = { Zone = 3, Continent = 2 } }
local now, currentMap, x, y = 10, 1417, 0, 0
local classicAvailable = true
local classic = { [1417]=true, [1432]=true, [1411]=true, [1440]=true,
    [1429]=true, [1433]=true, [1424]=true, [1446]=true }
function GetTime() return now end
function wipe(t) for k in pairs(t) do t[k] = nil end end
function CreateVector2D(x, y) return {x=x, y=y} end
C_Map = {
    GetMapInfo = function(id)
        if classic[id] and not classicAvailable then return nil end
        return {mapType=3, parentMapID=0}
    end,
    GetBestMapForUnit = function() return currentMap end,
    GetPlayerMapPosition = function(id)
        assert(id == Overlord.Fronts:GetMapID(), "Wrong coordinate frame")
        return {GetXY=function() return x/100, y/100 end}
    end,
    GetWorldPosFromMapPos = function(id, p) return 0, {x=p.x*1500,y=p.y*1000} end,
}
assert(loadfile("Fronts.lua"))()
assert(loadfile("Zones.lua"))()
local anchors = {
    {"stromgarde", 25.38, 58.36}, -- NPC 2584: Stromgarde Defender
    {"faldir", 32.28, 81.38}, -- NPC 2610: Shakes O'Breen
    {"witherbark", 62.55, 73.17}, -- NPC 2556: Witherbark Headhunter
    {"goshek", 61.88, 57.33}, -- NPC 2618: Hammerfall Peon
    {"dabyrie", 54.18, 38.09}, -- NPC 4481: Marcel Dabyrie
    {"refuge", 45.83, 47.56}, -- NPC 2700: Captain Nials
    {"highperch", 44.0, 79.4}, -- Thandol Span, north end (1.7.1, picked in game)
    {"newstead", 21.2, 34.0}, -- Thoradin's Wall (1.7.1, picked in game)
    {"hammerfell", 74.18, 33.96}, -- NPC 4954: Uttnar
    {"argorok", 27.43, 31.39}, -- NPC 2760: Burning Exile
    {"loch_alliance_capital", 35.10, 46.79}, -- NPC 2510: Mountaineer Ozmok
    {"loch_valley_of_kings", 22.07, 73.13}, -- NPC 1089: Mountaineer Cobbleflint
    {"loch_south_gate_pass", 18.18, 84.01}, -- NPC 3836: Mountaineer Pebblebitty
    {"loch_farstrider_lodge", 82.65, 64.11}, -- NPC 954: Kat Sampson
    {"loch_ironband", 69.11, 63.29}, -- NPC 1165: Stonesplinter Geomancer
    {"loch_silver_stream_mine", 35.41, 21.57}, -- NPC 1174: Tunnel Rat Geomancer
    {"loch_algaz_post", 24.74, 17.71}, -- NPC 1335: Mountaineer Yuttha
    {"loch_stonewrought_dam", 46.05, 13.61}, -- NPC 1093: Chief Engineer Hinderweir VII
    {"loch_the_loch", 63.56, 47.92}, -- NPC 6577: Bingles Blastenheimer
    {"loch_horde_capital", 68.93, 24.54}, -- NPC 1179: Mo'grosh Enforcer
    {"durotar_tiragarde_keep", 58.51, 57.50}, -- NPC 3128: Kul Tiras Sailor
    {"durotar_alliance_fleet", 52.08, 82.03}, -- NPC 3119: Kolkar Drudge
    {"durotar_senjin_village", 55.21, 74.78}, -- NPC 3297: Sen'jin Watcher
    {"durotar_razor_hill", 53.06, 42.48}, -- NPC 5953: Razor Hill Grunt
    {"durotar_deadeye_shore", 59.05, 24.24}, -- NPC 3100: Elder Mottled Boar
    {"durotar_southfury", 39.40, 36.54}, -- NPC 3099: Dire Mottled Boar
    {"durotar_spirit_rock", 44.63, 68.65}, -- NPC 11378: Foreman Thazz'ril
    {"durotar_thunder_ridge", 38.88, 25.27}, -- NPC 3131: Lightning Hide
    {"durotar_drygulch_ravine", 49.96, 27.56}, -- NPC 3115: Dustwind Harpy
    {"durotar_dranosh_blockade", 46.1, 16.0}, -- south of NPC 15012, out of the Orgrimmar area
    {"ash_astranaar", 34.67, 48.84}, -- NPC 3845: Shindrell Swiftfire
    {"ash_iris_lake", 45.82, 43.25}, -- NPC 3780: Shadethicket Moss Eater
    {"ash_raynewood", 60.96, 51.84}, -- NPC 4054: Laughing Sister
    -- 1.7.1 west and south-west (Classic map): Maestra's Post, middle of the Zoram Strand,
    -- north road to Darkshore, Shrine of Aessina, island south of Astranaar.
    {"ash_maestra", 26.0, 38.5},
    {"ash_zoram_strand", 16.0, 23.5},
    {"ash_darkshore_road", 27.0, 22.0},
    {"ash_aessina", 22.0, 52.7},
    {"ash_stardust", 32.9, 67.2},
    {"ash_dor_danil", 71.91, 73.67}, -- NPC 12856: Ashenvale Outrunner
    {"ash_splintertree", 73.38, 61.02}, -- NPC 15131: Qeeju
    -- Elwynn: samples from the user-requested restored Retail layout.
    -- Verify capture/map routing; these are not independently surveyed terrain anchors.
    {"elwynn_westbrook", 24.2, 74.5},
    {"elwynn_goldshire", 42.1, 65.9},
    {"elwynn_tower_of_azora", 64.7, 69.5},
    {"elwynn_ridgepoint", 83.8, 78.7},
    {"elwynn_stone_cairn", 74.3, 51.4},
    {"elwynn_eastvale", 82.0, 66.2},
    {"elwynn_mirror_lake", 49.8, 68.1},
    {"elwynn_fargodeep", 39.0, 82.6},
    {"elwynn_jerods_landing", 48.4, 87.7},
    {"elwynn_invasion_camp", 90.9, 73.7},
    -- Redridge: published pre-Cataclysm subzone map coordinates (MMO4ever, map 44).
    {"redridge_lakeshire", 25.0, 43.0},
    {"redridge_althers_mill", 53.0, 42.0},
    {"redridge_ilgalar", 80.0, 49.0},
    {"redridge_three_corners", 18.0, 69.0},
    {"redridge_lakeridge_highway", 38.0, 73.0},
    {"redridge_stonewatch_falls", 75.0, 67.0},
    {"redridge_renders_valley", 73.0, 78.0},
    -- Hillsbrad (2.0): both capitals sit on open ground, away from the towns. 2.0.3: a
    -- real front, points placed on the Classic map 1424 (client art, subzone areas).
    {"hillsbrad_southshore", 50.9, 46.8}, -- on the road north of Southshore
    {"hillsbrad_tarren_mill", 57.0, 29.0},
    {"hillsbrad_western_strand", 39.5, 60.5}, -- green slope above the Western Strand
    {"hillsbrad_fields", 33.0, 40.5}, -- between the farms of Hillsbrad Fields
    {"hillsbrad_internment_camp", 29.5, 32.0}, -- Hillsbrad ground at the edge of Lordamere Internment Camp
    {"hillsbrad_bridge", 60.5, 39.5}, -- main road, west end of the bridge below Tarren Mill
    {"hillsbrad_nethander", 65.0, 60.3}, -- Nethander Stead's fields, across the river
    {"hillsbrad_dun_garok", 69.5, 70.5}, -- end of the path to Dun Garok, before its gate
    {"hillsbrad_thoradin_gate", 79.3, 54.8}, -- Arathi road, inside the gate of Thoradin's Wall
    {"hillsbrad_durnholde", 75.8, 44.5}, -- the road up to Durnholde Keep's gate
    -- Tanaris: placed on the Classic map 1446 from the client's terrain (subzone areas,
    -- dry desert floor reached on foot from Gadgetzan); see docs/forever-capture-locations.md.
    {"tanaris_thistleshrub", 29.8, 66.8}, -- Thistleshrub Valley
    {"tanaris_noxious_lair", 36.0, 45.0}, -- between the two mouths of the hive
    {"tanaris_sandsorrow", 40.4, 28.6}, -- huts of Sandsorrow Watch
    {"tanaris_noonshade", 59.9, 23.5}, -- building of Noonshade Ruins
    {"tanaris_waterspring", 61.0, 36.2}, -- Waterspring Field
    {"tanaris_lost_rigger", 72.9, 45.9}, -- a hut of Lost Rigger Cove
    {"tanaris_southbreak", 62.0, 58.0}, -- sand above Southbreak Shore
    {"tanaris_gaping_chasm", 55.3, 65.8}, -- north rim of the Gaping Chasm
    {"tanaris_eastmoon", 46.4, 65.4}, -- building of Eastmoon Ruins
    {"tanaris_southmoon", 40.5, 72.5}, -- building of Southmoon Ruins
    -- Riverglades (map 2548): buildings of the client's map and quest givers.
    {"riverglades_farholde", 64.4, 82.0}, -- Alphonse Dumas
    {"riverglades_farholde", 66.2, 83.2}, -- Melanie Sable
    {"riverglades_meadowsbrook", 45.5, 82.1}, -- a barn of the ranch
    {"riverglades_twilight_shroud", 29.2, 44.7}, -- tent of the camp
    {"riverglades_kroldok", 43.5, 39.5}, -- before the southern wall (2.9.2: the basin behind the gates is closed)
    {"riverglades_sunnyglade", 48.4, 48.9}, -- house of the village
    {"riverglades_terral_watch", 59.7, 64.5}, -- the tower
    {"riverglades_windstead", 79.6, 33.1}, -- the stable
    {"riverglades_bolderok", 64.5, 14.9}, -- the ogre hall
    {"riverglades_tower", 64.6, 42.5}, -- the tower
    {"riverglades_rogmar", 59.4, 45.5}, -- Krom'rosh
    -- 3.0.0: Dun Morogh and Tirisfal, the ground read in the Forever client (capture-locations doc).
    {"dm_gates", 48.2, 44.6},
    {"dm_iceflow", 33.4, 40.0},
    {"dm_grizzled", 42.5, 56.6},
    {"dm_tundrid", 58.0, 58.6},
    {"dm_golbolar", 69.4, 57.6},
    {"dm_ironband", 77.0, 60.8},
    {"dm_misty", 56.8, 45.2},
    {"dm_amberstill", 64.3, 50.8},
    {"dm_north_pass", 79.8, 45.2},
    {"dm_helmsbed", 77.1, 52.8},
    {"tir_crusader", 79.0, 57.8},
    {"tir_north_coast", 68.5, 29.0},
    {"tir_garren", 59.1, 33.8},
    {"tir_agamand", 48.0, 34.0},
    {"tir_solliden", 37.7, 49.6},
    {"tir_nightmare", 46.0, 65.0},
    {"tir_brightwater", 69.5, 55.3},
    {"tir_brill", 57.9, 51.6},
    {"tir_cold_hearth", 51.0, 57.1},
    {"tir_lordaeron", 61.9, 63.7},
    -- Darkshore, Stonetalon Mountains, the Barrens (3.0.0): measured on the client's ground.
    {"dks_auberdine", 41.0, 54.7},
    {"dks_amethara", 43.4, 60.2},
    {"dks_vale", 41.7, 68.6},
    {"dks_grove", 41.6, 79.4},
    {"dks_blackwood", 42.8, 85.7},
    {"dks_wash", 36.8, 54.0},
    {"dks_shore", 37.7, 61.6},
    {"dks_wildbend", 38.3, 75.7},
    {"dks_remtravel", 36.3, 81.8},
    {"dks_glaive", 40.0, 91.2},
    {"stm_peak", 37.0, 10.0},
    {"stm_lake_north", 47.0, 34.0},
    {"stm_mirkfallon", 48.8, 45.9},
    {"stm_vale_pass", 36.5, 50.0},
    {"stm_charred", 35.0, 64.9},
    {"stm_talondeep", 74.2, 45.8},
    {"stm_blackwolf", 61.3, 52.2},
    {"stm_crag", 61.8, 62.5},
    {"stm_sun_rock_road", 53.25, 61.5},
    {"stm_sun_rock", 47.0, 60.0},
    {"bar_honors_stand", 37.0, 27.2},
    {"bar_forgotten_pools", 46.0, 24.4},
    {"bar_lushwater", 45.3, 41.6},
    {"bar_stagnant", 55.9, 39.6},
    {"bar_thorn_hill", 60.2, 29.0},
    {"bar_dry_hills", 44.7, 14.6},
    {"bar_gold_road", 49.6, 13.6},
    {"bar_sludge_fen", 55.2, 9.0},
    {"bar_groldom", 55.5, 21.3},
    {"bar_far_watch", 59.9, 21.2},
}
local seen = {}
for _, a in ipairs(anchors) do
    local zone, front = Overlord.Fronts:GetZone(a[1])
    assert(zone, a[1])
    Overlord.Fronts.activeFrontId = front.id
    Overlord.ZoneDatabase = front.zones
    for alias in pairs(front.mapIDs) do
        currentMap = alias
        front.resolvedMapID = alias
        assert(Overlord.Fronts:GetMapID() == front.preferredMapID, "Retail alias selected")
        now, x, y = now + 1, a[2], a[3]
        local found = Overlord.Zones:GetCurrentPlayerZone()
        assert(found == zone, "Location reference cannot capture " .. a[1] .. ": " .. tostring(found and found.id))
    end
    seen[a[1]] = true
end
-- The capitals (moved out of the towns in 2.0, usual capital radius since 2.0.3): the
-- former brawl ring, the open ground between them and both town cores stay outside.
local hillsbrad = Overlord.Fronts:GetFront("hillsbrad")
Overlord.Fronts.activeFrontId = hillsbrad.id
Overlord.ZoneDatabase = hillsbrad.zones
currentMap = hillsbrad.preferredMapID
for _, sample in ipairs({
    {53.4, 46.0, "hillsbrad_southshore"},
    {57.3, 26.6, "hillsbrad_tarren_mill"},
    {44.9, 44.5, nil}, -- the 2.0 Southshore circle: open ground now
    {46.0, 32.0, nil}, -- Darrow Hill's coin mine stays out of the front
    -- Alterac Mountains ground next to Hillsbrad circles (client terrain cells): a player
    -- there is off the front, so no circle may reach it.
    {27.9, 27.9, nil}, {27.0, 29.6, nil}, -- Lordamere Internment Camp
    {54.0, 26.4, nil}, -- the slope west of Tarren Mill's 2.0 capital place
    -- Right at the edge (about 0.3 to 0.6 of a point outside): a circle drifting back
    -- towards Alterac fails here first.
    {54.1, 26.5, nil}, {27.05, 29.65, nil},
    {62.0, 26.6, nil},
    {50.0, 35.5, nil},
    {51.2, 58.0, nil}, -- Southshore's inn: no longer a capture point
    {61.8, 19.0, nil}, -- Tarren Mill's hub: no longer a capture point
}) do
    now, x, y = now + 1, sample[1], sample[2]
    local found = Overlord.Zones:GetCurrentPlayerZone()
    assert((found and found.id) == sample[3], "Unexpected Hillsbrad capture at " .. x .. ", " .. y)
end
assert(Overlord.Fronts:ResolveFrontByMapID(623) == nil,
    "The Southshore / Tarren Mill battleground is not the open-world front")
-- Tanaris: the goblin towns, the unreachable south (mountains and Land's End Beach) and the
-- outpost's spot in the middle of the Abyssal Sands hold no capture point.
local tanaris = Overlord.Fronts:GetFront("tanaris")
Overlord.Fronts.activeFrontId = tanaris.id
Overlord.ZoneDatabase = tanaris.zones
currentMap = tanaris.preferredMapID
for _, sample in ipairs({
    {52.4, 27.5, nil}, -- Gadgetzan
    {66.8, 21.3, nil}, -- Steamwheedle Port
    {53.5, 86.0, nil}, {55.0, 91.0, nil}, -- mountains and Land's End Beach (no way in)
    {53.0, 45.8, nil}, -- Broken Pillar: the outpost, not a point
    {36.0, 74.0, nil}, {38.5, 57.0, nil}, -- points of the first layout (before 2.9.0)
    {38.1, 19.2, nil}, -- Zul'Farrak's entrance
    {74.5, 46.0, "tanaris_lost_rigger"}, -- inside the capital's wider circle
    {40.6, 75.0, "tanaris_southmoon"},
}) do
    now, x, y = now + 1, sample[1], sample[2]
    local found = Overlord.Zones:GetCurrentPlayerZone()
    assert((found and found.id) == sample[3], "Unexpected Tanaris capture at " .. x .. ", " .. y
        .. ": " .. tostring(found and found.id))
end
-- Riverglades: the neutral port and the outpost hold no capture point.
local river = Overlord.Fronts:GetFront("riverglades")
Overlord.Fronts.activeFrontId = river.id
Overlord.ZoneDatabase = river.zones
currentMap = river.preferredMapID
for _, sample in ipairs({ {78.0, 52.0, nil}, {39.8, 63.8, nil}, {66.6, 81.0, "riverglades_farholde"} }) do
    now, x, y = now + 1, sample[1], sample[2]
    local found = Overlord.Zones:GetCurrentPlayerZone()
    assert((found and found.id) == sample[3], "Unexpected Riverglades capture at " .. x .. ", " .. y
        .. ": " .. tostring(found and found.id))
end
local count = 0
for _, front in pairs(Overlord.Fronts.Registry) do
    for _, zone in ipairs(front.zones) do
        assert(seen[zone.id], "Missing location reference " .. zone.id)
        count = count + 1
    end
end
assert(count == 137) -- 2.0.3: Hillsbrad, 2 points -> 10; Tanaris: +10; 2.9.0: Riverglades, +10; 3.0.0: five fronts, +50
classicAvailable = false
for _, front in pairs(Overlord.Fronts.Registry) do
    front.resolvedMapID = nil
    assert(front.mapIDs[Overlord.Fronts:GetMapID(front.id)], "Alias-only client lost its map")
end
print("Forever capture locations: 107 references, capture detection and preferred Vanilla maps OK")
