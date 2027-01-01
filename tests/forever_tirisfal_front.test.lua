-- Tirisfal Glades, the eleventh front (3.0.0): 10 points on the Forever map 1420, the Alliance at
-- Crusader Outpost in the east, the Horde before the Ruins of Lordaeron, Human against Undead
-- portraits, no outpost. Last front before Undercity on the Ironforge road. Values: the front's
-- own ground report.
local TITLE = "Tirisfal"
local ID = "tirisfal"
local MAP = 1420
local OLDMAP = 18
local ACAP = "tir_crusader"
local HCAP = "tir_lordaeron"
local WIDTH = 4519
local HEIGHT = 3013
local ART = "TirisfalGlades"
local NAMEKEY = "FRONT_TIRISFAL_NAME"
local PLACE = 1
local NOTMINE = { 1421, 1458, 1422 }
local NEEDLES = { "Tirisfal Glades", "Тирисфальские леса", "提瑞斯法林地" }
local LONG = { "tir_north_coast", "tir_garren", "tir_agamand", "tir_solliden", "tir_nightmare" }
local SHORT = { "tir_brightwater", "tir_brill", "tir_cold_hearth" }
local GROUND = { ["tir_crusader"] = { 79.0, 57.8, 4.5 }, ["tir_north_coast"] = { 68.5, 29.0, 3.5 }, ["tir_garren"] = { 59.1, 33.8, 3.5 }, ["tir_agamand"] = { 48.0, 34.0, 3.5 }, ["tir_solliden"] = { 37.7, 49.6, 3.5 }, ["tir_nightmare"] = { 46.0, 65.0, 3.5 }, ["tir_brightwater"] = { 69.5, 55.3, 3.5 }, ["tir_brill"] = { 57.9, 51.6, 3.5 }, ["tir_cold_hearth"] = { 51.0, 57.1, 3.5 }, ["tir_lordaeron"] = { 61.9, 63.7, 4.5 } }
local EXACT = { ["enUS"] = { "Tirisfal Glades", { ["tir_crusader"] = "Crusader Outpost", ["tir_lordaeron"] = "Ruins of Lordaeron", ["tir_north_coast"] = "The North Coast", ["tir_garren"] = "Garren's Haunt", ["tir_agamand"] = "Agamand Mills", ["tir_solliden"] = "Solliden Farmstead", ["tir_nightmare"] = "Nightmare Vale", ["tir_brightwater"] = "Brightwater Lake", ["tir_brill"] = "Brill", ["tir_cold_hearth"] = "Cold Hearth Manor" } }, ["frFR"] = { "Clairières de Tirisfal", { ["tir_crusader"] = "Avant-poste des Croisés", ["tir_lordaeron"] = "Ruines de Lordaeron", ["tir_north_coast"] = "La Côte nord", ["tir_garren"] = "Antre de Garren", ["tir_agamand"] = "Moulins d'Agamand", ["tir_solliden"] = "Ferme des Solliden", ["tir_nightmare"] = "Vallée des cauchemars", ["tir_brightwater"] = "Lac Etincelant", ["tir_brill"] = "Brill", ["tir_cold_hearth"] = "Manoir du Foyer froid" } } }
local AHEAD = "HUMAN_FEMALE"
local HHEAD = "UNDEAD_FEMALE"
local ACOORDS = { 0, 0.125, 0.5, 0.75 }
local HCOORDS = { 0.125, 0.25, 0.75, 1 }
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
Overlord.PlayerFaction = "Alliance"
assert(loadfile("Fronts.lua"))()
assert(loadfile("Zones.lua"))()
local F, Z = Overlord.Fronts, Overlord.Zones
F.CAMPAIGN = false -- the ground and the routes: every front open
local front = assert(F:GetFront(ID), "no front " .. ID)

-- 1. The front: maps, ten points, capitals, panel order.
assert(front.preferredMapID == MAP and front.mapIDs[MAP] and front.mapIDs[OLDMAP], "map ids")
assert(#front.zones == 10, "not a 10-point front: " .. #front.zones)
assert(front.allianceCapitalId == ACAP and front.hordeCapitalId == HCAP, "capitals")
local byId = {}
for _, zone in ipairs(front.zones) do byId[zone.id] = zone end
assert(byId[ACAP].isCapital and byId[HCAP].isCapital, "capitals not flagged")
assert(byId[ACAP].status == "captured", "the Alliance capital does not start held")
local at = {}
for i, id in ipairs(F.Order) do at[id] = i end
assert(#F.Order == 14 and at[ID] and at[ID] > at.riverglades, "not after the released fronts in the panel order")
-- The other fronts own none of these ids.
for frontId, other in pairs(F.Registry) do
    if frontId ~= ID then
        for _, zone in ipairs(other.zones) do assert(not byId[zone.id], zone.id .. " is also in " .. frontId) end
    end
end

-- 2. Centres and radii of the front report; no two circles touch.
local scale = F.CaptureRadiusScale
local count = 0
for id, want in pairs(GROUND) do
    local zone = assert(byId[id], "point missing: " .. id)
    count = count + 1
    assert(zone.center[1] == want[1] and zone.center[2] == want[2], id .. " centre")
    assert(math.abs(zone.radius - want[3] * scale) < 1e-9, id .. " radius " .. tostring(zone.radius))
end
assert(count == 10)
local aspect = HEIGHT / WIDTH
for i = 1, #front.zones do
    for j = i + 1, #front.zones do
        local a, b = front.zones[i], front.zones[j]
        local dx, dy = a.center[1] - b.center[1], (a.center[2] - b.center[2]) * aspect
        assert(math.sqrt(dx * dx + dy * dy) > a.radius + b.radius, a.id .. " touches " .. b.id)
    end
end

-- 3. The map resolves from its ids, not from the neighbours nor from the city beside it.
assert(F:ResolveFrontByMapID(MAP) == front and F:ResolveFrontByMapID(OLDMAP) == front, "own map not found")
for _, id in ipairs(NOTMINE) do assert(F:ResolveFrontByMapID(id) ~= front, "map " .. id .. " reads as " .. ID) end
local getMapInfo = C_Map.GetMapInfo
for i, name in ipairs(NEEDLES) do
    C_Map.GetMapInfo = function(id)
        if id == 9000 + i then return { name = name, mapType = 3, parentMapID = 0 } end
        return getMapInfo and getMapInfo(id)
    end
    assert(F:ResolveFrontByMapID(9000 + i) == front, "not found by the name " .. name)
end
C_Map.GetMapInfo = getMapInfo

-- 4. Routes: five points outside, three inside, the Horde capital needs the end of both.
local function chain(ids)
    for _, id in ipairs(ids) do byId[id].owner = "Alliance" end
end
for id, zone in pairs(byId) do
    if id ~= ACAP then zone.owner, zone.status = "Horde", "captured" end
end
byId[ACAP].owner = "Alliance"
assert(Z:IsZoneAttackable(byId[LONG[1]]) and Z:IsZoneAttackable(byId[SHORT[1]]), "the first points are closed")
assert(not Z:IsZoneAttackable(byId[LONG[2]]) and not Z:IsZoneAttackable(byId[SHORT[2]]), "a point two steps ahead is open")
chain(LONG)
assert(not Z:IsZoneAttackable(byId[HCAP]), "the Horde capital opens with one route only")
chain(SHORT)
assert(Z:IsZoneAttackable(byId[HCAP]), "the Horde capital stays closed with both routes held")
local function same(list, want, what)
    local a, b = {}, {}
    for _, v in ipairs(list or {}) do a[#a + 1] = v end
    for _, v in ipairs(want) do b[#b + 1] = v end
    table.sort(a); table.sort(b)
    assert(table.concat(a, ",") == table.concat(b, ","), what .. ": " .. table.concat(a, ","))
end
local alliance, horde = { [ACAP] = {}, [HCAP] = { LONG[#LONG], SHORT[#SHORT] } },
    { [HCAP] = {}, [ACAP] = { LONG[1], SHORT[1] } }
for _, route in ipairs({ LONG, SHORT }) do
    for i, id in ipairs(route) do
        alliance[id] = { route[i - 1] or ACAP }
        horde[id] = { route[i + 1] or HCAP }
    end
end
for id in pairs(byId) do
    same(front.prereqs.Alliance[id], alliance[id], "Alliance needs of " .. id)
    same(front.prereqs.Horde[id], horde[id], "Horde needs of " .. id)
end
for _, faction in ipairs({ "Alliance", "Horde" }) do
    local order, seen = front.displayOrder[faction], {}
    assert(#order == 10 and order[1] == (faction == "Alliance" and ACAP or HCAP), faction .. " display order")
    for _, id in ipairs(order) do assert(byId[id] and not seen[id], id .. " shown twice or unknown"); seen[id] = true end
end

-- 5. Capture circles: every centre captures its own point on the front's map.
local mx, my = 0, 0
C_Map.GetBestMapForUnit = function() return MAP end
C_Map.GetPlayerMapPosition = function() return { GetXY = function() return mx / 100, my / 100 end } end
C_Map.GetWorldPosFromMapPos = function(_, p) return 0, { x = p.x * WIDTH, y = p.y * HEIGHT } end
F.activeFrontId = front.id
Overlord.ZoneDatabase = front.zones
local clock = 100
GetTime = function() return clock end
for id, zone in pairs(byId) do
    clock = clock + 1
    mx, my = zone.center[1], zone.center[2]
    local found = Z:GetCurrentPlayerZone()
    assert(found == zone, "the centre of " .. id .. " captures " .. tostring(found and found.id))
end
assert(F:GetFeaturedFrontArtPath(ID) == "Interface\\QuestionFrame\\Answer-WarBoard-Classic-" .. ART .. ".blp", "art")

-- 6. No outpost on this front in this release.
local heads = front.panelHeads
Overlord.L.OUTPOST_TIRISFAL_NAME = nil
assert(loadfile("Outpost.lua"))()
assert(next(Overlord.Outpost:GetSitesForFront(ID)) == nil and Overlord.Outpost:GetSite(ID) == nil, "an outpost")

-- 7. Names of the front and of its ten points, in the nine client locales.
for _, locale in ipairs({ "enUS", "frFR", "esES", "esMX", "deDE", "ruRU", "ptBR", "zhCN", "koKR" }) do
    local env = setmetatable({ Overlord = { L = { ZONE_NAMES = {} } }, GetLocale = function() return locale end },
        { __index = _G })
    env._G = env
    setfenv(assert(loadfile("FrontLocales.lua")), env)()
    local L = env.Overlord.L
    local name = L[NAMEKEY]
    assert(type(name) == "string" and name ~= "", locale .. ": no front name")
    for id in pairs(byId) do
        assert(type(L.ZONE_NAMES[id]) == "string" and L.ZONE_NAMES[id] ~= "", locale .. ": no name for " .. id)
    end
    local want = EXACT[locale]
    if want then
        assert(name == want[1], locale .. ": front named " .. name)
        for id, text in pairs(want[2]) do assert(L.ZONE_NAMES[id] == text, locale .. ": " .. id .. " is " .. L.ZONE_NAMES[id]) end
    end
end

-- 8. This week's lines: the front is on the Ironforge road only.
assert(loadfile("Campaign.lua"))()
local C = Overlord.Campaign
local ironforge, stormwind = C:Line("EK", 365), C:Line("EK", 364)
local function place(line) for i, id in ipairs(line.fronts) do if id == ID then return i end end end
assert(place(ironforge) == PLACE and place(stormwind) == nil, "place on the lines")
assert(ironforge.Horde == 1458 and ironforge.Alliance == 1455, "the cities of the Ironforge road")

-- 9. Portraits, from the Classic sheet of the character creation.
CreateFrame = function() return {} end
C_Texture = { GetAtlasInfo = function() return nil end }
Overlord = { Sync = { NormalizeRaceFileToken = function(_, race) return race end } }
assert(loadfile("UIShared.lua"))()
assert(heads.Alliance == AHEAD and heads.Horde == HHEAD, "portraits")
for _, side in ipairs({ { heads.Alliance, ACOORDS }, { heads.Horde, HCOORDS } }) do
    local t = {}
    function t:SetTexture(file) self.file = file end
    function t:SetAtlas() end
    function t:SetTexCoord(l, r, top, b) self.coords = { l, r, top, b } end
    function t:SetVertexColor() end
    function t:Show() end
    assert(Overlord.UI.SetClassicRaceIcon(t, side[1], false), "no portrait for " .. side[1])
    assert(t.file:find("UI%-CharacterCreate%-Races"), "not the Classic sheet")
    for i = 1, 4 do assert(math.abs(t.coords[i] - side[2][i]) < 1e-9, side[1] .. " is another portrait") end
end
print("Forever " .. TITLE .. ": 10 points, routes, capture circles, names, portraits OK")
