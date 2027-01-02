local WANT = {
  darkshore = { dks_auberdine = { 41.0, 54.7, 3.0 }, dks_amethara = { 43.4, 60.2, 2.4 }, dks_vale = { 41.7, 68.6, 2.4 }, dks_grove = { 41.6, 79.4, 2.4 }, dks_blackwood = { 42.8, 85.7, 2.4 }, dks_wash = { 36.8, 54.0, 2.4 }, dks_shore = { 37.7, 61.6, 2.4 }, dks_wildbend = { 38.3, 75.7, 2.4 }, dks_remtravel = { 36.3, 81.8, 2.4 }, dks_glaive = { 40.0, 91.2, 3.0 } },
  darkshore_caps = { "dks_auberdine", "dks_glaive" },
  darkshore_legs = { { "dks_auberdine", "dks_amethara" }, { "dks_amethara", "dks_vale" }, { "dks_vale", "dks_grove" }, { "dks_grove", "dks_blackwood" }, { "dks_blackwood", "dks_glaive" }, { "dks_auberdine", "dks_wash" }, { "dks_wash", "dks_shore" }, { "dks_shore", "dks_wildbend" }, { "dks_wildbend", "dks_remtravel" }, { "dks_remtravel", "dks_glaive" } },
  stonetalon = { stm_peak = { 37.0, 10.0, 3.0 }, stm_lake_north = { 47.0, 34.0, 2.5 }, stm_mirkfallon = { 48.8, 45.9, 3.0 }, stm_vale_pass = { 36.5, 50.0, 2.2 }, stm_charred = { 35.0, 64.9, 3.0 }, stm_talondeep = { 74.2, 45.8, 3.0 }, stm_blackwolf = { 61.3, 52.2, 3.0 }, stm_crag = { 61.8, 62.5, 3.0 }, stm_sun_rock_road = { 53.25, 61.5, 2.5 }, stm_sun_rock = { 47.0, 60.0, 2.5 } },
  stonetalon_caps = { "stm_peak", "stm_sun_rock" },
  stonetalon_legs = { { "stm_peak", "stm_lake_north" }, { "stm_lake_north", "stm_mirkfallon" }, { "stm_mirkfallon", "stm_vale_pass" }, { "stm_vale_pass", "stm_charred" }, { "stm_charred", "stm_sun_rock" }, { "stm_peak", "stm_talondeep" }, { "stm_talondeep", "stm_blackwolf" }, { "stm_blackwolf", "stm_crag" }, { "stm_crag", "stm_sun_rock_road" }, { "stm_sun_rock_road", "stm_sun_rock" } },
  barrens = { bar_dry_hills = { 44.7, 14.6, 1.5 }, bar_gold_road = { 49.6, 13.6, 1.5 }, bar_sludge_fen = { 55.2, 9.0, 1.5 }, bar_groldom = { 55.5, 21.3, 1.5 }, bar_far_watch = { 59.9, 21.2, 2.0 }, bar_forgotten_pools = { 46.0, 24.4, 1.5 }, bar_honors_stand = { 37.0, 27.2, 2.0 }, bar_lushwater = { 45.3, 41.6, 1.5 }, bar_stagnant = { 55.9, 39.6, 1.5 }, bar_thorn_hill = { 60.2, 29.0, 1.5 } },
  barrens_caps = { "bar_honors_stand", "bar_far_watch" },
  barrens_legs = { { "bar_honors_stand", "bar_dry_hills" }, { "bar_dry_hills", "bar_gold_road" }, { "bar_gold_road", "bar_sludge_fen" }, { "bar_sludge_fen", "bar_groldom" }, { "bar_groldom", "bar_far_watch" }, { "bar_honors_stand", "bar_forgotten_pools" }, { "bar_forgotten_pools", "bar_lushwater" }, { "bar_lushwater", "bar_stagnant" }, { "bar_stagnant", "bar_thorn_hill" }, { "bar_thorn_hill", "bar_far_watch" } },
}
-- The registry says what the points files say: centres, radii, capitals, legs; every map id resolves to one front; ids unique.
Overlord = { L = {} }
Enum = { UIMapType = { Zone = 3, Continent = 2 } }
GetLocale = function() return "frFR" end
C_Map = { GetMapInfo = function() return nil end }
for _, f in ipairs({ "Locales.lua", "GuideLocales.lua", "Locales_ptBR.lua", "Locales_zhCN.lua", "ForeverLocaleFixes.lua",
    "FrontLocales.lua", "Fronts.lua" }) do assert(loadfile(f))() end
local F = Overlord.Fronts
local seen, maps = {}, {}
for id, front in pairs(F.Registry) do
    for _, z in ipairs(front.zones) do assert(not seen[z.id], "twice: " .. z.id) seen[z.id] = true end
    for m in pairs(front.mapIDs) do assert(not maps[m], "map " .. m .. " twice") maps[m] = id end
end
for _, z in ipairs({ { "darkshore", 1439, 62 }, { "stonetalon", 1442, 65 }, { "barrens", 1413, 10 } }) do
    local id = z[1]
    local front, want = F.Registry[id], WANT[id]
    assert(F:ResolveFrontByMapID(z[2]) == front and F:ResolveFrontByMapID(z[3]) == front, id .. ": map ids")
    assert(F:GetFeaturedFrontArtPath(id) and F:GetFeaturedFrontDisplayName(id) == front.mapName, id .. ": picture or name")
    assert(front.allianceCapitalId == WANT[id .. "_caps"][1] and front.hordeCapitalId == WANT[id .. "_caps"][2], id .. ": capitals")
    local n, legs = 0, 0
    for _, p in ipairs(front.zones) do
        n = n + 1
        local w = assert(want[p.id], p.id)
        assert(p.center[1] == w[1] and p.center[2] == w[2], p.id .. " centre")
        assert(math.abs(p.radius - w[3] * 0.6) < 1e-6, p.id .. " radius " .. p.radius)
        assert((p.isCapital or false) == (p.id == front.allianceCapitalId or p.id == front.hordeCapitalId), p.id .. " capital flag")
        legs = legs + #front.prereqs.Alliance[p.id]
        print(id, p.id, p.name, p.center[1], p.center[2], p.radius)
    end
    assert(n == 10, id .. " points")
    assert(legs == #WANT[id .. "_legs"], id .. " legs " .. legs)
    for _, leg in ipairs(WANT[id .. "_legs"]) do
        local ok = false
        for _, need in ipairs(front.prereqs.Alliance[leg[2]]) do ok = ok or need == leg[1] end
        assert(ok, id .. ": leg " .. leg[1] .. " to " .. leg[2])
    end
end
print("new Kalimdor fronts OK")
