-- Riverglades, the ninth front (2.9.0): 10 points on the Forever map 2548, the Alliance at
-- Farholde Keep, the Horde at Rog'mar, Human against Orc portraits (female ones: the male
-- pair is Redridge's), its outpost at Turner's Logging Camp.

-- 1. The front: maps, capitals, routes, capture circles.
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
Overlord.PlayerFaction = "Alliance"
assert(loadfile("Fronts.lua"))()
assert(loadfile("Zones.lua"))()
local F, Z = Overlord.Fronts, Overlord.Zones
local front = assert(F:GetFront("riverglades"), "no Riverglades front")
assert(front.preferredMapID == 2548 and front.mapIDs[2548], "Riverglades map ids")
assert(#front.zones == 10, "Riverglades is a 10-point front")
assert(front.allianceCapitalId == "riverglades_farholde" and front.hordeCapitalId == "riverglades_rogmar")
local byId = {}
for _, zone in ipairs(front.zones) do byId[zone.id] = zone end
assert(byId.riverglades_farholde.isCapital and byId.riverglades_rogmar.isCapital, "capitals not flagged")
assert(F.Order[#F.Order] == "riverglades", "Riverglades is not the last front of the panel order")
assert(byId.riverglades_farholde.status == "captured", "the Alliance capital does not start held")
assert(byId.riverglades_farholde.center[1] == 64.6 and byId.riverglades_farholde.center[2] == 82.2)
assert(byId.riverglades_rogmar.center[1] == 59.0 and byId.riverglades_rogmar.center[2] == 46.4)
-- Radii 3.5 and 4.5 of a map 4,850 yards wide: no drawn circle of two points touches.
local scale = F.CaptureRadiusScale
for id, zone in pairs(byId) do
    local nominal = zone.isCapital and 4.5 or 3.5
    assert(math.abs(zone.radius - nominal * scale) < 1e-9, id .. " radius " .. tostring(zone.radius))
end
-- No two circles touch (aspect 2/3: 4,850 x 3,233 yards).
local ar = 3233.3 / 4850
for i = 1, #front.zones do
    for j = i + 1, #front.zones do
        local a, b = front.zones[i], front.zones[j]
        local dx, dy = a.center[1] - b.center[1], (a.center[2] - b.center[2]) * ar
        assert(math.sqrt(dx * dx + dy * dy) > a.radius + b.radius, a.id .. " touches " .. b.id)
    end
end
-- The map resolves from both ids and from the name, not from the neighbours.
for _, mapID in ipairs({ 2548 }) do
    assert(F:ResolveFrontByMapID(mapID) == front, "map " .. mapID .. " is not Riverglades")
end
local names = { [9001] = "Riverglades", [9002] = "Redridge Mountains", [9003] = "Badlands", [9004] = "Лесоречье", [9005] = "Rives Claires" }
local getMapInfo = C_Map.GetMapInfo
C_Map.GetMapInfo = function(id)
    if names[id] then return { name = names[id], mapType = 3, parentMapID = 0 } end
    return getMapInfo and getMapInfo(id)
end
assert(F:ResolveFrontByMapID(9001) == front and F:ResolveFrontByMapID(9004) == front, "Riverglades not found by name")
assert(F:ResolveFrontByMapID(9005) == front and F:ResolveFrontByMapID(9002) ~= front and F:ResolveFrontByMapID(9003) == nil, "a neighbour reads as Riverglades")
C_Map.GetMapInfo = getMapInfo

-- Routes: the Alliance opens both branches from its capital; the Horde capital needs the
-- end of both; the Horde walks them backwards.
for id in pairs(byId) do
    if id ~= front.allianceCapitalId then byId[id].owner, byId[id].status = "Horde", "captured" end
end
byId.riverglades_farholde.owner = "Alliance"
assert(Z:IsZoneAttackable(byId.riverglades_meadowsbrook) and Z:IsZoneAttackable(byId.riverglades_terral_watch),
    "the two points after the Alliance capital are not attackable")
assert(not Z:IsZoneAttackable(byId.riverglades_kroldok), "a point two steps ahead reads attackable")
for _, id in ipairs({ "riverglades_meadowsbrook", "riverglades_twilight_shroud", "riverglades_kroldok", "riverglades_sunnyglade" }) do
    byId[id].owner = "Alliance"
end
assert(not Z:IsZoneAttackable(byId.riverglades_rogmar), "the Horde capital opens with one route only")
for _, id in ipairs({ "riverglades_terral_watch", "riverglades_windstead", "riverglades_bolderok", "riverglades_tower" }) do
    byId[id].owner = "Alliance"
end
assert(Z:IsZoneAttackable(byId.riverglades_rogmar), "the Horde capital stays closed with both routes held")
local horde = front.prereqs.Horde
assert(#horde.riverglades_rogmar == 0 and #horde.riverglades_farholde == 2, "Horde start and goal")
assert(horde.riverglades_sunnyglade[1] == "riverglades_rogmar" and horde.riverglades_tower[1] == "riverglades_rogmar")
-- The Horde rules are the exact mirror of the Alliance ones.
local alliance = front.prereqs.Alliance
for id, needs in pairs(alliance) do
    for _, need in ipairs(needs) do
        local back = false
        for _, h in ipairs(horde[need]) do back = back or h == id end
        assert(back, need .. " does not lead back to " .. id .. " for the Horde")
    end
end

-- Capture circles: every centre captures its own point on the front's map.
local mx, my = 0, 0
C_Map.GetBestMapForUnit = function() return 2548 end
C_Map.GetPlayerMapPosition = function() return { GetXY = function() return mx / 100, my / 100 end } end
C_Map.GetWorldPosFromMapPos = function(_, p) return 0, { x = p.x * 4850, y = p.y * 3233.3 } end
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

-- Featured front art and names.
assert(F:GetFeaturedFrontArtPath("riverglades") == "Interface\\QuestionFrame\\Answer-WarBoard-Classic-Westfall.blp")
local heads = front.panelHeads

-- 2. Portraits, from the Classic sheet of the character creation.
assert(heads.Alliance == "HUMAN_FEMALE" and heads.Horde == "ORC_FEMALE" and heads.HordeIcon == nil)
CreateFrame = function() return {} end
C_Texture = { GetAtlasInfo = function() return nil end }
Overlord = { Sync = { NormalizeRaceFileToken = function(_, race) return race end } }
assert(loadfile("UIShared.lua"))()
local function newTexture()
    local t = {}
    function t:SetTexture(file) self.file = file end
    function t:SetAtlas(atlas) self.atlas = atlas end
    function t:SetTexCoord(l, r, top, b) self.coords = { l, r, top, b } end
    function t:SetVertexColor() end
    function t:Show() self.shown = true end
    return t
end
local function sameCoords(c, want)
    for i = 1, 4 do if math.abs(c[i] - want[i]) > 1e-9 then return false end end
    return true
end
local human, orc = newTexture(), newTexture()
assert(Overlord.UI.SetClassicRaceIcon(human, heads.Alliance, false), "no Human portrait")
assert(Overlord.UI.SetClassicRaceIcon(orc, heads.Horde, false), "no Orc portrait")
assert(human.file == orc.file and human.file:find("UI%-CharacterCreate%-Races"), "not the Classic sheet")
assert(sameCoords(human.coords, { 0, 0.125, 0.5, 0.75 }), "the Alliance portrait is not the Human")
assert(sameCoords(orc.coords, { 0.375, 0.5, 0.75, 1 }), "the Horde portrait is not the Orc")

-- 3. The outpost: Turner's Logging Camp, on the west bank, off every point.
Overlord = { L = { OUTPOST_RIVERGLADES_NAME = "Turner's Logging Camp" }, InActiveFront = false }
assert(loadfile("Outpost.lua"))()
local op = Overlord.Outpost
local site = assert(op:GetSite("riverglades"), "no Riverglades outpost")
assert(site.frontId == "riverglades" and not site.standaloneOpenWorld, "the outpost is not the front's")
assert(op:GetDisplayName(site) == "Turner's Logging Camp")
local onFront = false
for _, s in pairs(op:GetSitesForFront("riverglades")) do onFront = onFront or s == site end
assert(onFront, "the outpost is not listed for its front")
assert(site.mapID == 2548 and site.mapIDs[2548] and not site.regionalMapIDs, "outpost maps")
for id, zone in pairs(byId) do
    local dx, dy = zone.center[1] - site.center[1], (zone.center[2] - site.center[2]) * ar
    assert(math.sqrt(dx * dx + dy * dy) > zone.radius + site.halfSize * 1.5, "the outpost touches " .. id)
end
print("Forever Riverglades: 10 points, routes, capture circles, Human and Orc portraits, Turner's Logging Camp outpost OK")
