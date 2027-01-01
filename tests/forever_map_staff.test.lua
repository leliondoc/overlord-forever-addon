-- 3.0.0: the "War map" display of the world map (MapStaff.lua, WarTable.lua). Nothing made before its
-- first use; the table in place of the line; no piece takes the mouse; one icon per keep and outpost;
-- painted again only when something changed; the War Room's words without their clicks; gone on other
-- maps, in instances and while the week is not known. Real Fronts, Campaign, WarRoom, WarTable.
Overlord = { L = setmetatable({ ZONE_NAMES = {} }, { __index = function() return nil end }), PlayerFaction = "Alliance", IsInitialized = true }
OverlordDB = { config = {} }
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function GetLocale() return "enUS" end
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
local kal = { [1411] = true, [1446] = true, [1440] = true, [1413] = true, [1439] = true, [1457] = true, [1454] = true, [1442] = true }
function Overlord:GetMapContinent(id) return kal[id] and "K" or "EK" end
local zoneMaps = { 1420, 1424, 1417, 1432, 1426, 1455, 1458, 1453, 1429, 1433, 1411, 1446, 1440, 1413, 1439, 1457, 1454, 2548, 1437, 1442 }
local function rectOf(id)
    for i, m in ipairs(zoneMaps) do if m == id then return i / 20, i / 20 + 0.04, i / 25, i / 25 + 0.04 end end
end
C_Map = {
    GetMapInfo = function(id)
        if id == 1415 or id == 1414 then return { mapID = id, mapType = 2, parentMapID = 947, name = "c" } end
        return { mapID = id, mapType = 3, parentMapID = kal[id] and 1414 or 1415, name = "map" .. id }
    end,
    GetMapRectOnMap = function(id, on) if (kal[id] and 1414 or 1415) == on then return rectOf(id) end end,
    GetMapInfoAtPosition = function(_, x, y)
        for _, m in ipairs(zoneMaps) do local a, b, c, d = rectOf(m) if x >= a and x <= b and y >= c and y <= d then return { mapID = m } end end
    end,
    GetMapHighlightInfoAtPosition = function(_, x, y) return 5, nil, 0.9, 0.9, 0.05, 0.05, x - 0.02, y - 0.02 end,
    GetBestMapForUnit = function() return nil end,
}
C_Timer = { After = function() end }

local made, writes = {}, 0
local function obj(kind, parent)
    local o, m = { kind = kind, shown = true, parent = parent, scripts = {}, scale = 1 }, {}
    made[#made + 1] = o
    function m:Show() self.shown = true end
    function m:Hide() self.shown = false end
    function m:SetShown(v) self.shown = v and true or false end
    function m:IsShown() return self.shown end
    function m:IsVisible() local p = self while p do if not p.shown then return false end p = p.parent end return true end
    function m:IsMouseOver() return true end
    function m:SetParent(p) self.parent = p end
    function m:GetParent() return self.parent end
    function m:CreateTexture() return obj("tex", self) end
    function m:CreateMaskTexture() return obj("mask", self) end
    function m:CreateFontString() return obj("fs", self) end
    function m:CreateAnimationGroup() return setmetatable({}, { __index = function() return function() return setmetatable({}, { __index = function() return function() end end }) end end }) end
    function m:SetScript(name, fn) self.scripts[name] = fn end
    function m:EnableMouse(v) self.mouse = v end
    function m:RegisterForClicks() self.mouse = true end
    function m:SetPoint(p, _, _, x, y) writes = writes + 1 self.point, self.px, self.py = p, x, y end
    function m:SetSize(w, h) self.w, self.h = w, h end
    function m:SetWidth(w) self.w = w end
    function m:SetHeight(h) self.h = h end
    function m:GetWidth() return self.w or 0 end
    function m:GetHeight() return self.h or 0 end
    function m:SetScale(s) self.scale = s end
    function m:GetEffectiveScale() local s, p = 1, self while p do s, p = s * p.scale, p.parent end return s end
    function m:GetLeft() return 0 end
    function m:GetTop() return 700 / self:GetEffectiveScale() end
    function m:SetText(v) writes = writes + 1 self.text = v end
    function m:GetText() return self.text end
    function m:GetStringWidth() return #tostring(self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") * 6 end
    m.GetUnboundedStringWidth = m.GetStringWidth
    function m:GetStringHeight() return 12 end
    function m:GetFrameLevel() return self.level or 1 end
    function m:SetFrameLevel(l) self.level = l end
    function m:GetFrameStrata() return "HIGH" end
    return setmetatable(o, { __index = function(_, k) return m[k] or (type(k) == "string" and k:match("^%u") and function() end) or nil end })
end
CreateFrame = function(kind, _, parent) return obj(kind, parent) end
local cursorX, cursorY = 0, 0
GetCursorPosition = function() return cursorX, cursorY end
local tip = { lines = {} }
GameTooltip = { IsShown = function() return tip.shown end, GetOwner = function() return tip.owner end,
    Hide = function() tip.shown = false end, Show = function() tip.shown = true end,
    SetOwner = function(_, o) tip.owner = o tip.lines = {} end,
    SetText = function(_, t) tip.lines[1] = t end, AddLine = function(_, t) tip.lines[#tip.lines + 1] = t end }

assert(loadfile("Fronts.lua"))()
assert(loadfile("Campaign.lua"))()
local C = Overlord.Campaign
Overlord.Fronts.CAMPAIGN = true
Overlord.Zones = { ATTACK_COLOR = { 1, 0.82, 0 } }
assert(loadfile("SideBoards.lua"))()
assert(loadfile("CityBosses.lua"))()
assert(loadfile("WarRoom.lua"))()
Overlord.CampaignUI = { HEAD_ART = {}, Clock = function(sec) return sec .. " s" end, FallenText = function() return "fallen" end }
local MM = {}
Overlord.MapMarkers = MM
MM.NewFrame = function(kind, p) assert(kind == "Frame", "a " .. kind .. " under Blizzard's map") return obj(kind, p) end
local viewport = obj("viewport")
local canvas, parent = obj("canvas", viewport), obj("parent", viewport)
canvas.w, canvas.h = 700, 467
function MM:GetWorldMapCanvas() return canvas, parent end
function MM:GetWorldMapOverlayPoint(_, _, x, yDown) return x, -yDown end
MM.GetMapIconScale = function() return 1 end
MM.GetMapPathOpacityScale = function() return 1 end
function MM:ResolveEKMapID() return 1415 end
function MM:ResolveKalimdorMapID() return 1414 end
function MM:IsCampaignMapOn() return OverlordDB.config.mapStaff == true end
assert(loadfile("MapCampaign.lua"))()
assert(loadfile("WarTable.lua"))()
local files = #made
assert(loadfile("MapStaff.lua"))()

-- What the War Room reads, for the test to change.
local WR = Overlord.WarRoom
local reads, points, wins, threats, chances = 0, 3, 0, {}, {}
function WR:BuildVictoryRows()
    reads = reads + 1
    local rows = {}
    for _, id in ipairs({ "tirisfal", "hillsbrad", "arathi", "loch_modan", "dun_morogh", "riverglades", "redridge", "elwynn", "durotar", "barrens", "stonetalon", "ashenvale", "darkshore" }) do
        rows[#rows + 1] = { frontId = id, label = id, wins = { Alliance = wins, Horde = 0 }, alliance = points, horde = 1, missing = { Alliance = 2, Horde = 4 } }
    end
    return rows
end
function WR:BuildNow()
    local now = { threats = {}, chances = {} }
    for _, d in ipairs(threats) do now.threats[#now.threats + 1] = d end
    for _, d in ipairs(chances) do now.chances[#now.chances + 1] = d end
    return now
end
local function site(key, map, pct, ally)
    return { kind = "site", siteKey = key, name = key, site = { mapID = map, center = { 50, 50 } }, pct = pct, ally = ally,
        attacker = "A", attackerFaction = "Horde", holder = "B", holderFaction = "Alliance" }
end

local function shown(kind)
    local n = 0
    for i = files + 1, #made do if made[i].kind == kind and made[i]:IsVisible() then n = n + 1 end end
    return n
end
local function pass(map, laid)
    local again = MM:RefreshStaff(map, laid or false)
    MM:RefreshCampaign(map, laid or again or false)
    return again
end
local function later() clock = clock + 2.1 end

-- 1. Another mode: nothing made, nothing read.
for _ = 1, 3 do assert(pass(1415, true) == false) later() end
assert(not MM:IsStaffShown() and reads == 0, "the War map works while it is not chosen")
assert(MM:StaffHolds("x") == false and MM:StaffClear("x", 5, -5, 10) == 5 and MM:StaffPinSize(20) == 20)
local line = shown("tex")
assert(line > 0, "the line is not drawn")

-- 2. Chosen: the table in place of the line, and no piece that takes the mouse.
OverlordDB.config.mapStaff = true
local first = #made
assert(pass(1415) == true, "the other layers are not told")
assert(MM:IsStaffShown() and #made > first, "no table")
for i = files + 1, first do assert(made[i].kind == "parent" or not made[i]:IsVisible(), "the line stays under the table") end
for i = first + 1, #made do
    assert(not made[i].mouse and not made[i].scripts.OnClick and not made[i].scripts.OnEnter and not made[i].scripts.OnUpdate,
        "a piece takes the mouse")
end
local function said(text)
    for i = first + 1, #made do
        local o = made[i]
        if o.kind == "fs" and o:IsVisible() and tostring(o.text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\194\160", " "):find(text, 1, true) then return o end
    end
end
assert(said("arathi") and said("3 - 1") and not said("stonetalon"), "the words of the table")

-- 3. Nothing changed: nothing written, whatever the time.
local now = writes
for _ = 1, 5 do later() assert(pass(1415) == false) end
assert(writes == now and reads == 6, "painted again for nothing: " .. writes - now .. ", " .. reads)
MM:RefreshStaff(1415, false)
collectgarbage() collectgarbage("stop")
local kb = collectgarbage("count")
for _ = 1, 2000 do MM:RefreshStaff(1415, false) end
kb = collectgarbage("count") - kb
collectgarbage("restart")
assert(kb < 16 and reads == 6, kb .. " KB over 2000 idle passes")
-- A score, then the layout.
points = 4 later()
pass(1415)
assert(said("4 - 1"), "a new score is not shown")
wins = 1 later()
pass(1415)
assert(said("Wins: 1 - 0"), "a victory is not shown")
now = writes
assert(pass(1415, true) == false and writes > now, "a zoom step lays every word again")
clock = clock + 0.1
assert(pass(1415, true) == false and pass(1415) == false, "settled while the map still moves")
clock = clock + 0.25
now = writes
assert(pass(1415) == true and writes > now, "the map changed size")
now = writes
assert(pass(1415) == false and writes == now, "settled twice")

-- 4. The keeps and outposts under attack: one icon each, of this continent alone.
threats = { site("wetlands", 1437, 40, false), site("ashenvale", 1442, 10, false) } later()
assert(pass(1415) == true and MM:StaffHolds("wetlands") and not MM:StaffHolds("ashenvale") and said("40%") and not said("10%"), "the sites under attack")
threats[1].pct = 41
threats[1] = site("wetlands", 1437, 41, false) later()
assert(pass(1415) == false and said("41%") and not said("40%"), "its number alone: no other layer drawn again")
threats = {} later()
assert(pass(1415) == true and not MM:StaffHolds("wetlands") and not said("41%"), "a finished capture stays")
-- Another pin on a place of the table moves beside it, the same way each time; on free ground it stays.
do
    local pin
    for _, o in ipairs(made) do if o.key == 1455 and o.sheet then pin = o end end
    local sheet = pin.sheet
    local x, y = pin.x * sheet.scale, -math.abs(pin.y) * sheet.scale
    local ax, ay = MM:StaffClear("s", x, y, 16)
    local bx, by = MM:StaffClear("s", x, y, 16)
    assert(ax == bx and ay == by and ((ax or x + 99) - x) ^ 2 + ((ay or y) - y) ^ 2 > 100, "a pin stands on a city")
    local fx, fy = MM:StaffClear("free", 20, -440, 16)
    assert(math.abs(fx - 20) < 0.01 and math.abs(fy + 440) < 0.01, "a pin on free ground moved")
end

-- 5. The hover: the War Room's words, no click line; a tooltip already shown stays.
local function over(key)
    for _, o in ipairs(made) do
        if (o.key == key or o.data and o.data.siteKey == key) and o.x and o:IsVisible() then
            local s = (o.sheet or o.parent).scale
            return (o.atX or o.x) * s, 700 - math.abs(o.atY or o.y) * s
        end
    end
    error("no place for " .. tostring(key))
end
local function tipAt(x, y)
    cursorX, cursorY = x, y
    MM:UpdateCampaignHover()
    return tip.shown and table.concat(tip.lines, " | ") or nil
end
threats = { site("wetlands", 1437, 40, false) } later() pass(1415)
for _, key in ipairs({ "arathi", 1455, "wetlands" }) do
    local words = tipAt(over(key))
    assert(words and #words > 5, "no words on " .. key)
    assert(not words:find("Click", 1, true), "a click line on the world map: " .. words)
end
threats = { site("wetlands", 1437, 55, false) } later() pass(1415)
assert(table.concat(tip.lines, " "):find("55", 1, true), "the words on screen are old")
assert(tipAt(3, 3) == nil, "the tooltip stays behind the cursor")
local mine = {}
GameTooltip:SetOwner(mine) GameTooltip:SetText("theirs") GameTooltip:Show()
tipAt(over("arathi"))
assert(tip.owner == mine and tip.lines[1] == "theirs", "a shown tooltip was replaced")
GameTooltip:Hide()
tipAt(3, 3)

-- 6. Another map, the other continent, an unknown week, an instance: and the line again in another mode.
assert(pass(1424) == true and not MM:IsStaffShown() and not said("arathi"), "the table stays on a zone")
pass(1414)
assert(MM:IsStaffShown() and said("stonetalon") and not said("arathi"), "Kalimdor")
local all = #made
pass(1415) pass(1414) pass(1415)
assert(#made == all and said("arathi") and not said("stonetalon"), "pieces made twice")
guessed = true
assert(pass(1415) == true and not MM:IsStaffShown(), "a guessed week is shown")
guessed = false
pass(1415)
Overlord.InstanceSuspended = true
assert(pass(1415) == true and not MM:IsStaffShown() and pass(1415) == false, "shown in an instance")
Overlord.InstanceSuspended = false
pass(1415)
MM:HideCampaign()
assert(not MM:IsStaffShown() and not said("arathi"), "not hidden with the other layers")
pass(1415)
OverlordDB.config.mapStaff = nil
assert(pass(1415, true) == true and not MM:IsStaffShown() and shown("tex") == line, "the line does not come back: " .. shown("tex") .. " / " .. line)

-- 7. The line moves, then the siege and its clock.
OverlordDB.config.mapStaff = true
pass(1415)
for i, id in ipairs({ "arathi", "loch_modan", "dun_morogh" }) do
    wall = start + i * 3700
    assert(C:Win(id, "Horde", wall))
    assert(pass(1415) == true, "the line moved, the table did not: " .. id)
end
assert(said("3600 s"), "the clock of the siege")
wall = wall + 1
now = reads
assert(pass(1415) == false and said("3599 s") and reads == now, "the clock is stuck")
wall = wall + 3700
pass(1415)
assert(not said(" s"), "the siege stays")
print("Forever map staff: nothing before use, in place of the line, no mouse, no repaint for nothing, sites, hover, other maps, siege OK")
