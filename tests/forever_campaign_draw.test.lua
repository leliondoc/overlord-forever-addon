-- 3.0.0: the line on the maps (MapCampaign.lua). The same registers give the same drawing whatever
-- the order they came in, and again after a reload; nothing is drawn while the week is not known;
-- the siege, the locks, the banners, the hover lines, the tint switched off by a client that gives
-- no shape, and no repaint while nothing changes. Real Fronts, Campaign, CityBosses, MapCampaign.
Overlord = { L = setmetatable({ ZONE_NAMES = {} }, { __index = function() return nil end }), PlayerFaction = "Alliance", IsInitialized = true }
OverlordDB = { config = {} }
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
securecall = function(fn, ...) return fn(...) end
Enum = { UIMapType = { Continent = 2, Zone = 3 } }
FACTION_HORDE, FACTION_ALLIANCE = "Horde", "Alliance"
date = os.date
local WEEK, ZERO = 604800, 1578384000
local start = ZERO + 365 * WEEK + 72000
local wall, clock, guessed = start + 100, 1000, false
function GetTime() return clock end
function GetServerTime() return wall end
function time() return wall end
function Overlord.ServerNow() return wall end
function Overlord:GetCurrentCampaignStartTs() return start end
function Overlord:IsCampaignWeekGuessed() return guessed end
function Overlord:GetCurrentLeaderboardSavedVarsPool() return "global" end
function Overlord:GetPlayerContinent() return "EK" end
Overlord.CITY_ZONE = { [1455] = 1426 }
function Overlord:GetMapContinent(id) return (id == 1411 or id == 1413 or id == 1442 or id == 1440 or id == 1439) and "K" or "EK" end
local zoneMaps = { 1420, 1424, 1417, 1432, 1426, 1455, 1458, 1453, 1429, 1433, 1411, 1413, 1442, 1440, 1439, 1457, 1454, 2548 }
local kal = { [1411] = true, [1413] = true, [1442] = true, [1440] = true, [1439] = true, [1457] = true, [1454] = true }
local pos = {}
local function rectOf(id)
    for i, m in ipairs(zoneMaps) do if m == id then return i / 20, i / 20 + 0.04, i / 25, i / 25 + 0.04 end end
end
local asked
C_Map = {
    GetMapInfo = function(id)
        if id == 1415 or id == 1414 then return { mapID = id, mapType = 2, parentMapID = 947, name = "c" } end
        return { mapID = id, mapType = 3, parentMapID = kal[id] and 1414 or 1415, name = "map" .. id }
    end,
    GetMapRectOnMap = function(id) return rectOf(id) end,
    GetMapInfoAtPosition = function(_, x, y)
        for _, m in ipairs(zoneMaps) do local a, b, c, d = rectOf(m) if x >= a and x <= b and y >= c and y <= d then return { mapID = m } end end
    end,
    GetMapHighlightInfoAtPosition = function(_, x, y) return 5, nil, 0.9, 0.9, 0.05, 0.05, x - 0.02, y - 0.02 end,
    GetBestMapForUnit = function() return nil end,
}
C_Timer = { After = function() end }
local function obj(kind)
    local o = { kind = kind, shown = true, children = {} }
    local m = {}
    function m:Show() self.shown = true end
    function m:Hide() self.shown = false end
    function m:IsShown() return self.shown end
    function m:SetParent(p) self.parent = p end
    function m:GetParent() return self.parent end
    function m:CreateTexture() local t = obj("tex") t.parent = self self.children[#self.children + 1] = t return t end
    function m:CreateFontString() local t = obj("fs") t.parent = self self.children[#self.children + 1] = t return t end
    function m:CreateAnimationGroup()
        local g = { playing = false }
        function g:SetLooping() end
        function g:CreateAnimation() return setmetatable({}, { __index = function() return function() end end }) end
        function g:Play() self.playing = true end
        function g:Stop() self.playing = false end
        function g:IsPlaying() return self.playing end
        self.group = g
        return g
    end
    function m:SetPoint(p, _, _, x, y) self.point, self.x, self.y = p, x, y end
    function m:SetSize(w, h) self.w, self.h = w, h end
    function m:SetTexture(v) self.tex = v end
    function m:SetAtlas(v) self.tex = v end
    function m:SetColorTexture(r, g, b) self.r, self.g, self.b = r, g, b end
    function m:SetVertexColor(r, g, b) self.r, self.g, self.b = r, g, b end
    function m:SetAlpha(a) self.a = a end
    function m:SetRotation(a) self.rot = a end
    function m:SetText(v) self.text = v end
    function m:GetStringWidth() return 200 end
    function m:GetFrameLevel() return self.level or 1 end
    function m:SetFrameLevel(l) self.level = l end
    function m:GetFrameStrata() return "HIGH" end
    function m:GetWidth() return 1000 end
    function m:GetHeight() return 700 end
    function m:GetEffectiveScale() return 1 end
    function m:GetLeft() return 0 end
    function m:GetTop() return 700 end
    function m:IsVisible() return true end
    function m:IsMouseOver() return true end
    return setmetatable(o, { __index = function(_, k) return m[k] or (type(k) == "string" and k:match("^%u") and function() end) or nil end })
end
CreateFrame = function(_, _, parent) local f = obj("frame") f.parent = parent return f end
local cursorX, cursorY = 0, 0
GetCursorPosition = function() return cursorX, cursorY end
local tip = { lines = {} }
GameTooltip = { IsShown = function() return tip.shown end, GetOwner = function() return tip.owner end,
    Hide = function() tip.shown = false end, Show = function() tip.shown = true end,
    SetOwner = function(_, o) tip.owner = o tip.lines = {} end,
    SetText = function(_, t) tip.lines[1] = t end, AddLine = function(_, t) tip.lines[#tip.lines + 1] = t end }

assert(loadfile("Fronts.lua"))()
assert(loadfile("Campaign.lua"))()
local C, F = Overlord.Campaign, Overlord.Fronts
F.CAMPAIGN = true
Overlord.Zones = { ATTACK_COLOR = { 1, 0.82, 0 } }
assert(loadfile("SideBoards.lua"))()
assert(loadfile("CityBosses.lua"))()
Overlord.MapMarkers = {}
local MM = Overlord.MapMarkers
MM.NewFrame = function(kind, p) return CreateFrame(kind, nil, p) end
local canvas, viewport = obj("canvas"), obj("viewport")
local parent = obj("parent") parent.parent = viewport
function MM:GetWorldMapCanvas() return canvas, parent end
function MM:GetWorldMapOverlayPoint(_, _, x, yDown) return x, -yDown end
MM.GetMapIconScale = function() return 1 end
MM.GetMapPathOpacityScale = function() return 1 end
function MM:ResolveEKMapID() return 1415 end
function MM:ResolveKalimdorMapID() return 1414 end
assert(loadfile("MapCampaign.lua"))()

local textures = {}
local function walk(o, shown, out)
    for _, c in ipairs(o.children) do
        if shown and c.shown then out[#out + 1] = string.format("%s %s %.1f %.1f %.1f %s %s %s %s", c.kind, tostring(c.tex or c.text), c.x or 0, c.y or 0, c.w or 0,
            tostring(c.r), tostring(c.a), tostring(c.rot), tostring(c.group and c.group.playing or false)) end
    end
end
local frames = {}
local old = CreateFrame
CreateFrame = function(k, n, p) local f = old(k, n, p) frames[#frames + 1] = f return f end
local function list()
    local out = {}
    for _, f in ipairs(frames) do walk(f, f.shown, out) end
    table.sort(out)
    return out
end
local function count(l, pat) local n = 0 for _, s in ipairs(l) do if s:find(pat, 1, true) then n = n + 1 end end return n end
local function draw(map) MM:RefreshCampaign(map, true) return list() end


local function text(l) return table.concat(l, "\n") end
local function centre(id)
    local minX, maxX, minY, maxY = rectOf(id)
    return (minX + maxX) / 2 * 1000, -(minY + maxY) / 2 * 700
end
local function tipAt(x, y)
    cursorX, cursorY = x, y + 700
    MM:UpdateCampaignHover()
    return tip.shown and table.concat(tip.lines, " | ") or nil
end
local function tints(l) return count(l, " 5 ") end
-- A client that has just logged in: nothing saved, nothing drawn, nothing kept from before.
local function client()
    for _, f in ipairs(frames) do f.shown = false end
    frames, OverlordDB = {}, { config = {} }
    Overlord.Campaign = nil
    assert(loadfile("Campaign.lua"))()
    C = Overlord.Campaign
    Overlord.MapMarkers = { NewFrame = MM.NewFrame, GetWorldMapCanvas = MM.GetWorldMapCanvas,
        GetWorldMapOverlayPoint = MM.GetWorldMapOverlayPoint, GetMapIconScale = MM.GetMapIconScale,
        GetMapPathOpacityScale = MM.GetMapPathOpacityScale, ResolveEKMapID = MM.ResolveEKMapID,
        ResolveKalimdorMapID = MM.ResolveKalimdorMapID }
    MM = Overlord.MapMarkers
    assert(loadfile("MapCampaign.lua"))()
end

-- 1. Not known, nothing.
client()
guessed = true
for _, map in ipairs({ 1415, 1414, 1417, 1424, 1455, 947 }) do assert(#draw(map) == 0, "a guessed week draws on " .. map) end
guessed = false
Overlord.RulesetHold = true
assert(#draw(1415) == 0, "a held ruleset draws")
Overlord.RulesetHold = nil

-- 2. The start of the week, on both continents.
local start1 = draw(1415)
assert(tints(start1) == 8, "eight fronts tinted: " .. tints(start1))
assert(count(start1, "LockIcon") == 4, "locks on the fronts that are not next: " .. count(start1, "LockIcon"))
-- (From Arathi: one arrow to each road, one back.)
assert(count(start1, "ExpandArrow") == 3 and count(start1, "MainHall") == 3 and count(start1, "zone_rim") == 0)
assert(text(draw(1415)) == text(start1), "the same register drawn twice differs")
local kal = draw(1414)
assert(count(kal, "ExpandArrow") == 2 and count(kal, "LockIcon") == 2 and count(kal, "MainHall") == 2, "Kalimdor")
assert(#draw(1417) == 0, "a banner on the open front")
assert(count(draw(1424), "Hillsbrad") + count(draw(1424), "Arathi") > 0, "no banner on a closed front")
assert(count(draw(1446), "This front is not open") == 1, "no banner on a front of no road")
assert(#draw(947) == 0, "drawn on the world map")

-- 3. The same registers, whatever their order and however they came: one drawing.
local steps = {}
do
    client()
    wall = start + 20000
    local r = nil
    for i, win in ipairs({ { "arathi", "Horde" }, { "loch_modan", "Horde" }, { "dun_morogh", "Alliance" } }) do
        r = assert(C:StepFrom("EK", r, win[1], win[2], start + i * 3700, false))
        steps[i] = r
    end
    local k = assert(C:StepFrom("K", nil, "stonetalon", "Alliance", start + 3700, false))
    steps.k = k
end
local lists = {}
for n, order in ipairs({ { 1, 2, 3, "k" }, { 3, 1, "k", 2 }, { "k", 3 }, { 2, 3, 3, 1, "k" } }) do
    client()
    for _, i in ipairs(order) do C:Hear(i == "k" and "K" or "EK", C:Encode(steps[i], n ~= 3)) end
    assert(C:State("EK").front == "loch_modan")
    lists[n] = { text(draw(1415)), text(draw(1414)), text(draw(1417)), text(draw(1432)), text(draw(1426)) }
    for i = 1, 5 do assert(lists[n][i] == lists[1][i], "order " .. n .. " draws map " .. i .. " otherwise:\n" .. lists[n][i] .. "\n--\n" .. lists[1][i]) end
end
assert(lists[1][1] ~= text(start1), "the line did not move on the map")
-- After a reload (the saved row), the same drawing again.
do
    local saved = OverlordDB
    client()
    OverlordDB = saved
    assert(text(draw(1415)) == lists[1][1], "a reload draws otherwise")
end

-- 4. Hover lines, and a tooltip already shown stays.
draw(1415)
local x, y = centre(1432) -- Loch Modan, open
assert((tipAt(x, y) or ""):find("Open for", 1, true), "no line on the open front: " .. tostring(tipAt(x, y)))
x, y = centre(1424)
assert(tipAt(x, y), "no line on a closed front")
x, y = centre(1458)
assert(tipAt(x, y), "no line on a city")
assert(tipAt(999, 0) == nil, "the tooltip stays behind the cursor")
local mine = {}
GameTooltip:SetOwner(mine) GameTooltip:SetText("theirs") GameTooltip:Show()
x, y = centre(1432)
MM:UpdateCampaignHover()
cursorX, cursorY = x, y + 700
MM:UpdateCampaignHover()
assert(tip.owner == mine and tip.lines[1] == "theirs", "a shown tooltip was replaced")
GameTooltip:Hide()

-- 4b. The fork: both fronts open at once, each with its way on and its way back.
client()
wall = start + 3700
assert(C:Win("arathi", "Horde", wall) and C:State("EK").other == "riverglades")
do
    local fork = draw(1415)
    assert(count(fork, "ExpandArrow") == 4 and count(fork, "LockIcon") == 3 and count(fork, "true") == 2, "the fork: " .. text(fork))
    for _, map in ipairs({ 1432, 2548 }) do
        x, y = centre(map)
        assert((tipAt(x, y) or ""):find("Open for", 1, true) and #draw(map) == 0, "one front of the fork is not open")
        draw(1415)
    end
    x, y = centre(1417)
    assert(tipAt(x, y):find("Opens if the Alliance wins Loch Modan / Riverglades", 1, true), tostring(tipAt(x, y)))
    x, y = centre(1433)
    assert(tipAt(x, y):find("Opens if the Horde wins Riverglades", 1, true), tostring(tipAt(x, y)))
    assert(draw(1424)[1]:find("Open on this continent: Loch Modan / Riverglades", 1, true), draw(1424)[1])
end

-- 5. The siege: city ringed, no arrow, the banner on the city under both map ids; then it ends.
client()
wall = start + 3700
assert(C:Win("arathi", "Horde", wall))
wall = start + 7400
assert(C:Win("loch_modan", "Horde", wall))
wall = start + 11100
assert(C:Win("dun_morogh", "Horde", wall))
local siege = draw(1415)
assert(count(siege, "zone_rim") == 1 and count(siege, "ExpandArrow") == 0 and count(siege, "MainHall") == 3, "siege")
assert(count(siege, "LockIcon") == 8, "during a siege every front is locked: " .. count(siege, "LockIcon"))
assert(count(draw(1455), "min left") == 1 and count(draw(87), "min left") == 1 and text(draw(1455)) == text(draw(87)), "the banner of the besieged city")
assert(draw(1455)[1]:find("min left", 1, true) and #draw(1458) == 0 and #draw(1453) == 0, "another city's banner")
assert(draw(1417)[1]:find("min left", 1, true), "a front of the line says nothing of the siege")
-- The minutes count down on the banner.
local before = text(draw(1455))
wall = wall + 120
MM:RefreshCampaign(1455, false)
assert(text(list()) ~= before, "the banner's time is stuck")
wall = start + 11100 + 3700
assert(#draw(1455) == 0, "the banner stays after the siege")
assert(count(draw(1415), "zone_rim") == 0, "the ring stays after the siege")

-- 6. Hidden on demand and in an instance.
draw(1415)
MM:HideCampaign()
assert(#list() == 0, "not hidden")
Overlord.InstanceSuspended = true
assert(#draw(1415) == 0 and #draw(1424) == 0, "drawn in an instance")
Overlord.InstanceSuspended = false

-- 7. A client that gives no zone shape: no tint, all the rest, no error.
do
    local shape = C_Map.GetMapHighlightInfoAtPosition
    C_Map.GetMapHighlightInfoAtPosition = function() return nil end
    client()
    wall = start + 100
    local plain = draw(1415)
    assert(tints(plain) == 0 and count(plain, "LockIcon") == 4 and count(plain, "ExpandArrow") == 3, "without shapes")
    C_Map.GetMapHighlightInfoAtPosition = function() error("refused") end
    client()
    assert(pcall(draw, 1415) and tints(list()) == 0, "a refused shape breaks the map")
    C_Map.GetMapHighlightInfoAtPosition = shape
end

-- 8. Nothing repainted and nothing allocated while nothing changes.
client()
for _, map in ipairs({ 1415, 1424 }) do
    MM:RefreshCampaign(map, true)
    MM:RefreshCampaign(map, false)
    collectgarbage() collectgarbage("stop")
    local kb = collectgarbage("count")
    for _ = 1, 2000 do MM:RefreshCampaign(map, false) end
    kb = collectgarbage("count") - kb
    collectgarbage("restart")
    assert(kb < 16, "map " .. map .. ": " .. kb .. " KB over 2000 idle passes")
end
print("Forever campaign draw: unknown, week start, any order, reload, hover, siege, instance, no shapes, idle OK")
