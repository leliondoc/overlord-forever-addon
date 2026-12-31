-- One front per day: a closed front is drawn neither on its own map (points, links, outpost) nor on
-- the map of its continent (emblems, outpost); keeps, mines and outposts outside the fronts stay.
-- Real MapMarkers.lua and Outpost.lua, stub frames of a fixed size.
local e = setmetatable({}, { __index = _G })
e._G = e
local clock, closed, shown = 100, {}, 1429
e.GetTime = function() return clock end
e.GetServerTime = function() return 1798700000 end
e.securecall = function(fn, ...) return fn(...) end
e.Enum = { UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3 } }
e.C_Map = { GetMapInfo = function(id) return { mapID = id, mapType = (id == 1415 or id == 1414) and 2 or 3,
        parentMapID = (id == 1411 or id == 1440 or id == 1413) and 1414 or ((id == 1415 or id == 1414) and 947 or 1415) } end,
    GetBestMapForUnit = function() return nil end }
e.C_Timer = { After = function() end }
e.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
e.InCombatLockdown = function() return false end
local created = 0
local function frame()
    local f, scripts, visible = {}, {}, true
    created = created + 1
    f.scripts = scripts
    f.SetScript = function(_, name, fn) scripts[name] = fn end
    f.Show = function() visible = true end
    f.Hide = function() visible = false end
    f.IsShown = function() return visible end
    f.GetWidth, f.GetHeight = function() return 1000 end, function() return 700 end
    f.GetLeft, f.GetTop, f.GetScale, f.GetAlpha = function() return 0 end, function() return 700 end, function() return 1 end, function() return 1 end
    f.GetEffectiveScale = function() return 1 end
    f.GetFrameLevel, f.GetFrameStrata = function() return 1 end, function() return "HIGH" end
    f.SetParent = function(self, p) self.parent = p end
    f.GetParent = function(self) return self.parent end
    f.CreateTexture = function(self) return frame() end
    f.CreateFontString, f.CreateMaskTexture = f.CreateTexture, f.CreateTexture
    return setmetatable(f, { __index = function(_, k) if type(k) == "string" and k:match("^%u") then return function() end end end })
end
e.CreateFrame = function(_, _, parent) local f = frame() f.parent = parent return f end
local map = frame()
map.ScrollContainer = frame()
map.ScrollContainer.Child = frame()
map.GetMapID = function() return shown end
map.HookScript = function(self, name, fn) self.scripts[name] = fn end
e.WorldMapFrame = map

local function front(id, mapID) return { id = id, mapID = mapID, mapIDs = { [mapID] = true }, zones = { { id = id .. "_a" } } } end
local fronts = setmetatable({ Order = { "elwynn", "arathi" },
    Registry = { elwynn = front("elwynn", 1429), arathi = front("arathi", 1417) }, activeFrontId = "elwynn",
    IsFrontClosed = function(_, id) return closed[id] == true end,
    GetMapID = function(_, id) return id == "arathi" and 1417 or 1429 end }, { __index = function() return function() end end })
fronts.ResolveFrontByOverlayMapID = function(_, id)
    for _, f in pairs(fronts.Registry) do if f.mapID == id then return f end end
end
fronts.ResolveFrontByMapID = fronts.ResolveFrontByOverlayMapID
local quiet = { __index = function() return function() end end }
e.Overlord = { MineDatabase = {}, L = setmetatable({}, { __index = function(_, k) return k end }), Fronts = fronts, IsInitialized = true,
    PlayerFaction = "Alliance", IsInCatchUpPhase = function() return false end,
    Zones = setmetatable({}, quiet), Sync = setmetatable({}, quiet),
    UI = { ResolveLocalizedFontPath = function(_, path) return path end } }
setfenv(assert(loadfile("MapMarkers.lua")), e)()
setfenv(assert(loadfile("Outpost.lua")), e)()
local mm, outpost = e.Overlord.MapMarkers, e.Overlord.Outpost
local calls, mode = {}, "none"
local function spy(name) mm[name] = function(_, id, frontId) calls[name] = tostring(frontId or id or true) return true end end
for _, name in ipairs({ "RefreshPaths", "RefreshOverlays", "RefreshOutpostOverlays", "HideWarfrontOverlays" }) do spy(name) end
mm.SetWorldMapOverlayMode = function(_, m) mode = m end
setmetatable(mm, { __index = function(_, k)
    if type(k) == "string" and (k:find("^Hide") or k:find("^Refresh") or k:find("^Is")) then return function() end end
end })
mm._minimapInitialized = true
mm.CreateMapModeButton = function() end
mm.AreWorldMapOverlaysShown = function() return true end
mm:Initialize()
local driver = mm._updateFrame.scripts.OnUpdate
map.scripts.OnShow(map)
local function pass()
    calls = {}
    mm:RequestOverlayRefresh()
    clock = clock + 5
    driver(mm._updateFrame, 5)
end

-- The map of the open front, then of the same front once its day is over, map still open.
pass()
assert(mode == "front" and calls.RefreshOverlays and calls.RefreshPaths and calls.RefreshOutpostOverlays == "elwynn",
    "the open front is not drawn: " .. tostring(mode))
closed.elwynn = true
pass()
assert(mode ~= "front" and mode ~= "front_mine" and mm._renderFront == nil
    and not calls.RefreshOverlays and not calls.RefreshPaths,
    "a closed front is still drawn on its map: " .. tostring(mode))
closed.elwynn = nil
pass()
assert(mode == "front" and calls.RefreshOverlays, "its day comes back and its map stays empty")

-- The continent: the emblems of the open front only.
local site
for _, s in pairs(e.Overlord.OutpostSites) do if s.frontId == "arathi" then site = s end end
assert(site, "fixture: no outpost on arathi")
local function drawn(id)
    closed = { elwynn = id ~= "elwynn", arathi = id ~= "arathi" }
    local asked = {}
    mm.GetDominantFaction = function(_, f) asked[#asked + 1] = f.id return "Horde" end
    e.C_Map.GetMapRectOnMap = function() return 0.4, 0.5, 0.4, 0.5 end
    shown = 1415
    clock = clock + 1
    driver(mm._updateFrame, 1)
    asked = {}
    mm:RefreshEKDominance(true)
    return table.concat(asked, ",")
end
assert(drawn("arathi") == "arathi", "emblems of the wrong fronts: " .. drawn("arathi"))
assert(drawn("elwynn") == "elwynn", "emblems of the wrong fronts: " .. drawn("elwynn"))
closed = {}
assert(outpost:ShouldProjectOutpostPinOnMap(site, 1415) and #outpost:GetSitesOnMap(1417) == 1, "fixture: the open front's outpost")
closed.arathi = true
-- 2.12.1: keeps and front outposts do not follow the calendar: they stay on both maps.
assert(outpost:ShouldProjectOutpostPinOnMap(site, 1415), "the outpost of a closed front left the continent map")
assert(#outpost:GetSitesOnMap(1417) == 1, "the outpost of a closed front left its zone map")
local alone
for _, s in pairs(e.Overlord.OutpostSites) do if not s.frontId and not s.isFortress and not s.regionalMapIDs then alone = s end end
assert(not alone or outpost:ShouldProjectOutpostPinOnMap(alone, 1415), "an outpost outside the fronts went too")
print("Closed fronts are drawn neither on their map nor on the continent; every outpost stays OK")
