-- WarTable.lua (3.0.0): the table of the War Room. The painted map of each continent, cut to the
-- lands at war: the provinces in the colour of who holds them, a banner planted in each, the road from
-- city to city, the front open now in full light, the leaders in their cities, the keeps and outposts
-- under attack. Every place says its words where there is room for them; the hover says the rest.
--   * Frames made once, no OnUpdate, painted by the War Room's own ticker; no network. A beat that
--     brings nothing new writes nothing: each place remembers what it last showed.
--   * The same pieces make the campaign mode of the world map (MapStaff.lua): a still sheet, whose pieces
--     take no mouse and are placed again when the map changes size.
Overlord = Overlord or {}
local WT = {}
Overlord.WarTable = WT

WT.SHEET_H, WT.GAP = 374, 12
local MAP_W, MAP_H = 1002, 668
-- middle, top: of what the sheet shows of its continent's map; scale: of that map; letters: where the map
-- itself writes its name (middle, size).
local SHEETS = {
    { c = "K", map = 1414, resolve = "ResolveKalimdorMapID", middle = 520, top = 20, scale = 0.6, letters = { 503, 341, 620, 150 }, title = "CAMPAIGN_UI_K" },
    { c = "EK", map = 1415, resolve = "ResolveEKMapID", middle = 505, top = 92, scale = 0.8, letters = { 470, 398, 760, 240 }, title = "CAMPAIGN_UI_EK" },
}
-- Where each front and city stands on that map (moved apart where they touch), and the side of its words.
local PLACES = {
    durotar = { 598, 372, 1 }, tanaris = { 562, 566, 1 }, ashenvale = { 498, 256, -1 },
    darkshore = { 462, 190, -1 }, stonetalon = { 434, 322, -1 }, barrens = { 530, 408, 1 },
    tirisfal = { 414, 136, -1 }, hillsbrad = { 466, 244, -1 }, arathi = { 538, 252, 1 }, loch_modan = { 552, 348, 1 },
    dun_morogh = { 432, 402, -1 }, riverglades = { 604, 428, 1 }, redridge = { 542, 481, 1 }, elwynn = { 482, 482, -1 },
    [1454] = { 584, 280, 1 }, [1457] = { 430, 90, 1 }, [1458] = { 480, 170, 1 }, [1455] = { 492, 326, -1 }, [1453] = { 408, 440, -1 },
}
-- The best square of each front's painting (left, top, height), and the light a dark one is given.
local VIEWS = {
    arathi = { 0.555, 0.03, 0.89, 0.55 }, loch_modan = { 0.3, 0.02, 0.84, 0.35 }, durotar = { 0.565, 0.02, 0.84 },
    ashenvale = { 0.46, 0.14, 0.86, 0.5 }, elwynn = { 0.5, 0.03, 0.88, 0.15 }, redridge = { 0.03, 0.06, 0.88, 0.2 },
    hillsbrad = { 0.26, 0.06, 0.88, 0.2 }, tanaris = { 0.1, 0.1, 0.84 }, riverglades = { 0.42, 0.14, 0.84 },
    dun_morogh = { 0.04, 0.12, 0.84 }, tirisfal = { 0.56, 0.02, 0.86, 0.9 },
    stonetalon = { 0.3, 0.05, 0.86, 0.35 }, darkshore = { 0.3, 0.05, 0.86 }, barrens = { 0.3, 0.05, 0.86 },
}
WT.BANNER = { Alliance = "ShipMissionIcon-SiegeA-Map", Horde = "ShipMissionIcon-SiegeH-Map" }
local RING, HALO, SHADE = "GarrMission_PortraitRing", "worldquest-questmarker-glow", "ui-frame-legionartifact-overlay-vignette"
local CLOUD, EMBER = "housefinder_subtext-bg-gradient", "ui-flame-highlight-top"
local ROUND = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local DOT = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMaskSmall"
local SWORDS = "Interface\\Icons\\Ability_DualWield"
local EDGE = { edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 }
local LIT, HEAD, FLAG, MARK = 80, 40, 30, 22
-- (Half of what is seen of each: a medallion in full light, a head, a banner, a mark.)
local R_LIT, R_HEAD, R_FLAG, R_MARK = 34, 17, 12, 12
-- (The client's zone shapes are dim: this many of them on top of each other.)
local LAYERS = 4

-- (The deep blue and red of the map of the world, MapCampaign.lua; a little purer on a brown land.)
local LAND = { Alliance = { 0.04, 0.3, 0.95 }, Horde = { 0.78, 0.02, 0.06 } }
local DIM = { 0.80, 0.75, 0.62 }

local min, max, floor = math.min, math.max, math.floor
local function T(key) return Overlord.WarRoom.T(key) end
local function Kit() return Overlord.WarRoom.Kit end
local function HideTip() if GameTooltip then GameTooltip:Hide() end end

-- Whether one of these values is not the one of the last time. (No table, no text made to know it.)
local function New(o, ...)
    local seen, new = o.seen, false
    for i = 1, select("#", ...) do
        local value = select(i, ...)
        if seen[i] ~= value then seen[i], new = value, true end
    end
    return new
end
WT.New = New

-- ---------------------------------------------------------------- pieces

local function Round(frame, tex)
    local mask = frame:CreateMaskTexture()
    mask:SetAllPoints(tex)
    mask:SetTexture(ROUND)
    tex:AddMaskTexture(mask)
end

local function Atlas(frame, layer, sub, name, size)
    local tex = frame:CreateTexture(nil, layer, nil, sub)
    tex:SetAtlas(name)
    tex:SetSize(size, size)
    return tex
end

-- A round painting under its ring. (The hole of the client's ring is not in the middle of its picture,
-- which has its own shadow: the painting follows the hole, a hair under the gold.)
local function Frame(ring, arts, size, parent)
    ring:SetSize(size, size * 62 / 59)
    ring:SetPoint("CENTER", parent, "CENTER", size * 0.015, -size * 0.059)
    for _, art in ipairs(arts) do
        art:SetSize(size * 0.71, size * 0.71)
        art:SetPoint("CENTER", parent, "CENTER", 0, 0)
    end
end

-- The heart of an icon of the addon's own map: its picture has wide clear edges.
local icons = {}
function WT.SiteIcon(tex, d)
    local OP, site = Overlord.Outpost, d.site
    local atlas = OP and OP.GetMainHallAtlasForFaction and OP:GetMainHallAtlasForFaction(d.holderFaction or d.attackerFaction, site)
        or d.isKeep and "Warfronts-BaseMapIcons-Empty-MainHall" or "Warfronts-BaseMapIcons-Empty-Tower"
    local at = icons[atlas]
    if at == nil then
        local ok, info = pcall(C_Texture and C_Texture.GetAtlasInfo or error, atlas)
        local file = ok and type(info) == "table" and (info.file or info.filename)
        at = false
        if file then
            local l, r, t, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
            at = { file, l + (r - l) * 0.19, l + (r - l) * 0.81, t + (b - t) * 0.17, t + (b - t) * 0.83 }
        end
        icons[atlas] = at
    end
    if at then
        tex:SetTexture(at[1])
        tex:SetTexCoord(at[2], at[3], at[4], at[5])
    else
        tex:SetAtlas(atlas)
    end
end

-- The map of the continent, cut tile by tile to what the sheet shows.
local function PaintMap(sheet)
    local A, o = C_Map, sheet.o
    local id = Overlord.MapMarkers and Overlord.MapMarkers[o.resolve] and Overlord.MapMarkers[o.resolve](Overlord.MapMarkers) or o.map
    local ok, layers = pcall(A.GetMapArtLayers, id)
    local ok2, files = pcall(A.GetMapArtLayerTextures, id, 1)
    local layer = ok and type(layers) == "table" and layers[1]
    if not layer or not ok2 or type(files) ~= "table" or #files == 0 then return false end
    local unit = MAP_W / layer.layerWidth -- (the same picture, in our measure)
    local tw, th = layer.tileWidth * unit, layer.tileHeight * unit
    local cols = math.ceil(layer.layerWidth / layer.tileWidth)
    local right, bottom = sheet.left + sheet.w / o.scale, sheet.top + sheet.h / o.scale
    for i, file in ipairs(files) do
        local x, y = (i - 1) % cols * tw, floor((i - 1) / cols) * th
        local x1, y1, x2, y2 = max(x, sheet.left), max(y, sheet.top), min(x + tw, right), min(y + th, bottom)
        if x2 > x1 and y2 > y1 then
            local tile = sheet:CreateTexture(nil, "BACKGROUND")
            tile:SetTexture(file)
            tile:SetTexCoord((x1 - x) / tw, (x2 - x) / tw, (y1 - y) / th, (y2 - y) / th)
            -- (Edges on whole points: no seam between two tiles.)
            local l, r = floor((x1 - sheet.left) * o.scale + 0.5), floor((x2 - sheet.left) * o.scale + 0.5)
            local t, b = floor((y1 - sheet.top) * o.scale + 0.5), floor((y2 - sheet.top) * o.scale + 0.5)
            tile:SetPoint("TOPLEFT", sheet, "TOPLEFT", l, -t)
            tile:SetSize(r - l, b - t)
            tile:SetVertexColor(0.84, 0.75, 0.64)
            -- (Most of its colour gone: what is held shows by its own.)
            if tile.SetDesaturation then tile:SetDesaturation(0.6) end
        end
    end
    sheet.mapID = id
    -- (The continent's name, painted across the land in the client's language: faded, ours are over it.)
    local fog, mask = sheet:CreateTexture(nil, "BACKGROUND", nil, 1), sheet:CreateMaskTexture()
    fog:SetPoint("CENTER", sheet, "TOPLEFT", (o.letters[1] - sheet.left) * o.scale, -(o.letters[2] - sheet.top) * o.scale)
    fog:SetSize(o.letters[3] * o.scale, o.letters[4] * o.scale)
    fog:SetTexture("Interface\\Buttons\\WHITE8X8")
    fog:SetVertexColor(0.24, 0.20, 0.155)
    mask:SetAllPoints(fog)
    mask:SetAtlas(CLOUD)
    fog:AddMaskTexture(mask)
    return true
end

-- A place of the continent's map (0 to 1002, 0 to 668) on its sheet: from its left, from its top.
local function At(sheet, x, y)
    return (x - sheet.left) * sheet.o.scale, (y - sheet.top) * sheet.o.scale
end

local WORDS = { title = "GameFontNormalLarge", count = "GameFontNormalLarge", wins = "GameFontHighlightSmall",
    state = "GameFontHighlight", name = "GameFontHighlightSmall", under = "GameFontHighlightSmall" }
local HIGH = { title = 23, count = 18, state = 14, name = 12, under = 12 }
-- A piece of a sheet; still: under Blizzard's map, where nothing may take the mouse.
local function NewPiece(parent, still)
    return still and Overlord.MapMarkers.NewFrame("Frame", parent) or CreateFrame("Button", nil, parent)
end

local function NewPin(sheet, key, still)
    local pin = NewPiece(sheet, still)
    pin:SetFrameLevel(sheet:GetFrameLevel() + 3)
    pin.key, pin.side, pin.sheet, pin.still, pin.seen, pin.lines = key, PLACES[key][3], sheet, still, {}, {}
    pin.clock = { seen = {} }
    pin.cloud = Atlas(pin, "BACKGROUND", 1, CLOUD, 10)
    pin.halo = Atlas(pin, "BACKGROUND", 0, HALO, LIT * 1.5)
    pin.halo:SetPoint("CENTER")
    pin.halo:SetBlendMode("ADD")
    pin.halo:SetVertexColor(1, 0.7, 0.25)
    pin.halo:SetAlpha(0.7)
    pin.art = pin:CreateTexture(nil, "ARTWORK")
    Round(pin, pin.art)
    pin.ring = Atlas(pin, "ARTWORK", 2, RING, LIT)
    if type(key) == "string" then
        -- (The same painting once more over itself: the client has no other way to lighten a dark one.)
        pin.light = pin:CreateTexture(nil, "ARTWORK", nil, 1)
        pin.light:SetBlendMode("ADD")
        pin.light:SetAlpha(VIEWS[key][4] or 0)
        Round(pin, pin.light)
        pin.banner = pin:CreateTexture(nil, "ARTWORK", nil, 2)
        pin.banner:SetSize(FLAG, FLAG)
        pin.banner:SetPoint("CENTER", pin, "CENTER", 0, 1)
    end
    pin.swordsRing = Atlas(pin, "OVERLAY", 1, RING, 30)
    pin.swords = pin:CreateTexture(nil, "OVERLAY")
    pin.swords:SetTexture(SWORDS)
    pin.swords:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    Round(pin, pin.swords)
    pin.foot = CreateFrame("Frame", nil, pin)
    pin.foot:SetSize(1, 1)
    pin.foot:SetPoint("CENTER", pin, "CENTER", 0, -R_LIT + 1)
    Frame(pin.swordsRing, { pin.swords }, 30, pin.foot)
    for name, font in pairs(WORDS) do
        local fs = pin:CreateFontString(nil, "OVERLAY", font)
        fs:SetJustifyV("TOP")
        fs:SetShadowOffset(1, -1)
        fs:SetShadowColor(0, 0, 0, 1)
        pin[name] = fs
    end
    if not still then pin:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    return pin
end

-- ---------------------------------------------------------------- where the words go

local TITLE_SIZES = { 23, 20, 17, 14, 11 }
local fancy
local function TitleFont(fs, size)
    if fancy == nil then
        local ui = Overlord.UI
        fancy = ui and ui.ResolveLocalizedFontPath and ui.ResolveLocalizedFontPath(Fancy24Font, "Fonts\\MORPHEUS.TTF") or false
    end
    if fancy then fs:SetFont(fancy, size, "") end
end

local function Wide(fs)
    return (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() or 0) + 1
end

-- The lines a text takes in this room, its widest one, and whether a single word is wider.
local function Wrap(fs, text, room)
    fs:SetText(text)
    local whole = Wide(fs)
    if whole <= room then return 1, whole, false end
    local lines, line, widest, tooLong = 1, nil, 0, false
    for word in text:gmatch("[^ ]+") do
        fs:SetText(line and line .. " " .. word or word)
        local w = Wide(fs)
        if line and w > room then
            lines, line = lines + 1, nil
            fs:SetText(word)
            w = Wide(fs)
        end
        line = line and line .. " " .. word or word
        if w > room then
            -- (Chinese goes to the next line anywhere.)
            if word:byte() >= 227 then lines = lines + math.ceil(w / (room - 12)) - 1 else tooLong = true end
        end
        widest = max(widest, min(w, room))
    end
    fs:SetText(text)
    return lines, widest, tooLong
end

-- What is already there, four numbers each (left, top, right, bottom): medallions, banners, words.
local function Take(sheet, x1, y1, x2, y2)
    local b, n = sheet.taken, sheet.nTaken
    b[n + 1], b[n + 2], b[n + 3], b[n + 4] = x1, y1, x2, y2
    sheet.nTaken = n + 4
end

-- How much a rectangle would cover of it, or stand out of the sheet; a little for the dots of the road.
local function Cost(sheet, x1, y1, x2, y2)
    local b = sheet.taken
    local cost = 60 * (max(0, 6 - x1) + max(0, x2 - sheet.w + 6) + max(0, 5 - y1) + max(0, y2 - sheet.h + 2))
    for i = 1, sheet.nTaken, 4 do
        local w, h = min(x2, b[i + 2]) - max(x1, b[i]), min(y2, b[i + 3]) - max(y1, b[i + 1])
        if w > 0 and h > 0 then cost = cost + w * h end
    end
    for i = 1, sheet.nDots do
        local x, y = sheet.dotX[i], sheet.dotY[i]
        if x > x1 - 2 and x < x2 + 2 and y > y1 - 2 and y < y2 + 2 then cost = cost + 30 end
    end
    return cost
end

local ORDER = { "title", "count", "state", "name", "under" }
-- The lines of a place, one under the other in this rectangle. side: 1 they start at its left, -1 they
-- end at its right, 0 centred.
local function Stack(pin, x1, y1, x2, y2, side)
    local sheet, lines = pin.sheet, pin.lines
    local point = side > 0 and "TOPLEFT" or side < 0 and "TOPRIGHT" or "TOP"
    local x = side > 0 and x1 or side < 0 and x2 or (x1 + x2) / 2
    for _, name in ipairs(ORDER) do
        local fs = pin[name]
        fs:SetShown(lines[name] ~= nil)
        if lines[name] then
            fs:ClearAllPoints()
            fs:SetPoint(point, sheet, "TOPLEFT", x, -y1)
            fs:SetJustifyH(side > 0 and "LEFT" or side < 0 and "RIGHT" or "CENTER")
            y1 = y1 + (pin.high and pin.high[name] or HIGH[name])
        end
    end
    pin.wins:SetShown(lines.wins ~= nil)
    if lines.wins then
        pin.wins:ClearAllPoints()
        pin.wins:SetPoint(side < 0 and "RIGHT" or "LEFT", pin.count, side < 0 and "LEFT" or "RIGHT", side < 0 and -10 or 10, 0)
    end
    -- (A breath of shade, no wider than the words.)
    pin.cloud:ClearAllPoints()
    pin.cloud:SetPoint("CENTER", sheet, "TOPLEFT", (x1 + x2) / 2, -(pin.top + y2) / 2)
    pin.cloud:SetSize((x2 - x1) * 1.5 + 14, (y2 - pin.top) * 1.9 + 8)
    pin.cloud:Show()
    Take(sheet, x1, pin.top, x2, y2)
end

-- The words of a place in full light: on the side, at the height and in the size of name where they
-- cover the least. The name holds on two lines.
local LIFTS = { 0, -6, 6, -12, 12, -18, 18, -24, 24, -32, 32, -40, 40, -50, 50, -60, 60 }
local function PlaceLit(pin)
    local sheet, lines, gap = pin.sheet, pin.lines, R_LIT + 13
    local best, side, top, wide, high, size, room
    for s = pin.side, -pin.side, -2 * pin.side do
        local have = min(190, (s > 0 and sheet.w - pin.x or pin.x) - gap - 8)
        local row = Wide(pin.count) + (lines.wins and 10 + Wide(pin.wins) or 0)
        local m, v = Wrap(pin.state, lines.state, have)
        for i, font in ipairs(TITLE_SIZES) do
            TitleFont(pin.title, font)
            local n, t, long = Wrap(pin.title, lines.title, have)
            if n <= 2 and not long or i == #TITLE_SIZES then
                local w, titleH = max(t, row, v), n * (font + 2)
                local h = titleH + HIGH.count + m * HIGH.state
                for _, lift in ipairs(LIFTS) do
                    -- (The count stands at the height of the medallion's middle.)
                    local y = pin.y - titleH - HIGH.count * 0.6 + lift
                    local x1 = s > 0 and pin.x + gap or pin.x - gap - w
                    local cost = Cost(sheet, x1, y, x1 + w, y + h) + math.abs(lift) + (s == pin.side and 0 or 40) + (i - 1) * 15
                    if not best or cost < best then
                        best, side, top, wide, high, size, room = cost, s, y, w, h, font, have
                        pin.titleH, pin.stateH = titleH, m * HIGH.state
                    end
                end
                if n == 1 then break end
            end
        end
    end
    TitleFont(pin.title, size)
    for _, name in ipairs({ "title", "state" }) do
        pin[name]:SetWidth(room)
        pin[name]:SetText(lines[name])
    end
    pin.high = pin.high or { count = HIGH.count }
    pin.high.title, pin.high.state, pin.top = pin.titleH, pin.stateH, top
    local x1 = side > 0 and pin.x + gap or pin.x - gap - wide
    Stack(pin, x1, top, x1 + wide, top + high, side)
end

-- The words of any other place: on its side, on the other one, under it or over it. A name alone
-- stands in the middle of its land, or is left out when something is there.
local function PlaceWords(pin, reach)
    local sheet, lines = pin.sheet, pin.lines
    local w = max(Wide(pin.name), lines.under and Wide(pin.under) or 0)
    local h = HIGH.name + (lines.under and HIGH.under or 0)
    local best, bx, by, bs
    local function Try(x1, y1, s, plus)
        local cost = Cost(sheet, x1, y1, x1 + w, y1 + h) + plus
        if not best or cost < best then best, bx, by, bs = cost, x1, y1, s end
    end
    pin.high = nil
    if reach then
        local s, gap = pin.side, reach + 5
        for i = 0, 2 do
            local y = pin.y - h / 2 + (i == 1 and -7 or i == 2 and 7 or 0)
            Try(s > 0 and pin.x + gap or pin.x - gap - w, y, s, i * 3)
            Try(s < 0 and pin.x + gap or pin.x - gap - w, y, -s, 12 + i * 3)
        end
        for dx = -14, 14, 14 do
            Try(pin.x - w / 2 + dx, pin.y + reach + 2, 0, 20 + math.abs(dx) / 3)
            Try(pin.x - w / 2 + dx, pin.y - reach - h - 2, 0, 24 + math.abs(dx) / 3)
        end
    else
        for dy = 0, 20, 10 do
            for dx = 0, 48, 12 do
                Try(pin.x - w / 2 + dx, pin.y - h / 2 + dy, 0, dx + dy)
                Try(pin.x - w / 2 - dx, pin.y - h / 2 - dy, 0, dx + dy + 1)
            end
        end
        if best > 75 then
            for _, name in ipairs(ORDER) do pin[name]:Hide() end
            pin.wins:Hide()
            pin.cloud:Hide()
            return
        end
    end
    pin.top = by
    Stack(pin, bx, by, bx + w, by + h, bs)
end

-- A mark stands on its place, or as near as it covers no medallion, no banner and no other mark. Its
-- number is on the side with more room, away from the front in full light. The words go round it.
local STEPS = { 0, 7, 14, 21, 28, 36, 44 }
local function PlaceMark(mark, sheet, x, y)
    local away, best, bx, by, bs = x < sheet.w * 0.44 and -1 or 1, nil, nil, nil, nil
    local lit
    for _, pin in ipairs(sheet.places) do
        if pin.rank == 1 and pin:IsShown() then lit, away = pin, x < pin.x and -1 or 1 end
    end
    for _, step in ipairs(STEPS) do
        for k = 0, step == 0 and 0 or 7 do
            local cx, cy = x + step * math.cos(k * math.pi / 4), y + step * math.sin(k * math.pi / 4)
            for s = away, -away, -2 * away do
                local x1, x2 = s > 0 and cx - R_MARK or cx - R_MARK - 30, s > 0 and cx + R_MARK + 30 or cx + R_MARK
                local cost = Cost(sheet, x1, cy - R_MARK, x2, cy + R_MARK) + step * 3 + (s == away and 0 or 15)
                -- (The words in full light come after: their place is left to them.)
                if lit and (lit.side > 0 and x2 > lit.x or lit.side < 0 and x1 < lit.x) then
                    cost = cost + 12 * max(0, min(cy + R_MARK, lit.y + 26) - max(cy - R_MARK, lit.y - 28))
                end
                if not best or cost < best then best, bx, by, bs = cost, cx, cy, s end
            end
        end
        if best <= step * 3 + 15 then break end
    end
    Take(sheet, bs > 0 and bx - R_MARK or bx - R_MARK - 30, by - R_MARK, bs > 0 and bx + R_MARK + 30 or bx + R_MARK, by + R_MARK)
    mark.atX, mark.atY = bx, by
    mark:ClearAllPoints()
    mark:SetPoint("CENTER", sheet, "TOPLEFT", bx, -by)
    mark.pct:ClearAllPoints()
    mark.pct:SetPoint(bs > 0 and "LEFT" or "RIGHT", mark, bs > 0 and "RIGHT" or "LEFT", bs * 2, 0)
end

-- The marks and the words of a sheet, the brightest place first. Only when something on it changed.
local function Arrange(sheet, marks, n)
    sheet.nTaken, sheet.dirty, sheet.revision = 0, false, sheet.revision + 1
    for _, pin in ipairs(sheet.places) do
        if pin:IsShown() and pin.reach then Take(sheet, pin.x - pin.reach, pin.y - pin.reach, pin.x + pin.reach, pin.y + pin.reach) end
    end
    for i = 1, n do
        local mark = marks[i]
        if mark.sheet == sheet then PlaceMark(mark, sheet, mark.x, mark.y) end
    end
    for rank = 1, 4 do
        for _, pin in ipairs(sheet.places) do
            if pin:IsShown() and pin.rank == rank then
                if rank == 1 then PlaceLit(pin) else PlaceWords(pin, pin.reach) end
            end
        end
    end
end

-- ---------------------------------------------------------------- painting

-- (A score never breaks at its dash. The Chinese font may have no such space: none there.)
local function Together(text) return (text:gsub(" %- ", text:find("[\227-\233]") and "-" or "\194\160-\194\160")) end

-- The pieces of a place: in full light, a head, a banner, or a name alone. size: of its ring.
local function Dress(pin, lit, size, banner, rank, reach)
    pin.rank, pin.reach = rank, reach
    pin.halo:SetShown(lit)
    pin.art:SetShown(size ~= nil)
    pin.ring:SetShown(size ~= nil)
    if size then Frame(pin.ring, { pin.art, pin.light }, size, pin) end
    if pin.light then pin.light:SetShown(size ~= nil and (VIEWS[pin.key][4] or 0) > 0) end
    if pin.banner then
        pin.banner:SetShown(banner ~= nil)
        if banner then pin.banner:SetAtlas(WT.BANNER[banner]) end
    end
    pin:SetSize(reach and 2 * reach or 70, reach and 2 * reach or 16)
end

local function PaintFront(pin, row, open, holder, fighting)
    local K, WR = Kit(), Overlord.WarRoom
    pin.row = row
    local a, h = row.wins.Alliance, row.wins.Horde
    local s = row.assault or row.fallen or row.open
    if not New(pin, open, holder, fighting, row.label, a, h, open and row.alliance, open and row.horde, row.assaultFrom,
        s and s.faction, s and s.capital, s and s.pct, row.assault ~= nil, row.fallen ~= nil, row.missing.Alliance, row.missing.Horde) then
        return
    end
    pin.sheet.dirty = true
    local lines = pin.lines
    for name in pairs(lines) do lines[name] = nil end
    pin.swords:SetShown(open and fighting)
    pin.swordsRing:SetShown(open and fighting)
    local wins = a + h > 0 and Together(string.format(T("WR_WINS"), K.Hex(K.ALLY) .. a .. "|r", K.Hex(K.HORDE) .. h .. "|r")) or nil
    if open then
        local view = VIEWS[row.frontId]
        for _, tex in ipairs({ pin.art, pin.light }) do
            tex:SetTexture(Overlord.Fronts:GetFeaturedFrontArtPath(row.frontId))
            tex:SetTexCoord(view[1], view[1] + view[3] / 2, view[2], view[2] + view[3])
        end
        Dress(pin, true, LIT, nil, 1, R_LIT)
        lines.title, lines.wins, lines.state = row.label, wins, Together(WR:CapitalText(row))
        lines.count = K.Hex(K.ALLY) .. row.alliance .. "|r - " .. K.Hex(K.HORDE) .. row.horde .. "|r"
        pin.title:SetTextColor(K.GOLD[1], K.GOLD[2], K.GOLD[3])
        local c = row.assault and K.ORANGE or row.open and not row.assaultFrom
            and (row.open.faction == Overlord.PlayerFaction and K.GREEN or K.ORANGE) or K.WHITE
        pin.state:SetTextColor(c[1], c[2], c[3])
        pin.count:SetText(lines.count)
        pin.wins:SetText(wins or "")
    else
        -- (On no road of the war: closed for everybody, its name alone.)
        Dress(pin, false, nil, holder, holder and 3 or 4, holder and R_FLAG or nil)
        lines.name, lines.under = row.label, holder and wins or nil
        pin.name:SetText(row.label)
        pin.under:SetText(lines.under or "")
        local c = holder and DIM or K.MUTED
        pin.name:SetTextColor(c[1], c[2], c[3])
        pin.name:SetAlpha(holder and 1 or 0.85)
        pin.under:SetAlpha(0.85)
    end
end

local function PaintCity(pin, c, state)
    local K, CB, city = Kit(), Overlord.CityBosses, pin.key
    local siege = state ~= nil and state.city == city
    local left = siege and floor(state.to - Overlord.ServerNow()) or 0
    -- (Until the next front is won there, the city that fell says since when.)
    local lost, at = Overlord.Campaign:FallenCity(c)
    local fallen = lost == city and at or nil
    local ours = siege and state.side == Overlord.PlayerFaction
    -- (The client may not know a city's name at first: its leader stands for it until then.)
    if not pin.city or pin.city == CB:LeaderName(city) then pin.city = CB:CityName(city) end
    if siege and New(pin.clock, left) then pin.count:SetText(Overlord.CampaignUI.Clock(left)) end
    if not New(pin, siege, fallen, ours, pin.city) then return end
    pin.sheet.dirty = true
    local lines = pin.lines
    for name in pairs(lines) do lines[name] = nil end
    pin.swords:SetShown(siege)
    pin.swordsRing:SetShown(siege)
    pin.art:SetTexture(Overlord.CampaignUI.HEAD_ART[city])
    pin.art:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    Dress(pin, siege, siege and LIT or HEAD, nil, siege and 1 or 2, siege and R_LIT or R_HEAD)
    if siege then
        lines.title, lines.count = pin.city, "0:00"
        lines.state = string.format(T(ours and "CAMPAIGN_UI_PROTECT" or "CAMPAIGN_UI_SLAY"), CB:LeaderName(city))
        pin.title:SetTextColor(K.GOLD[1], K.GOLD[2], K.GOLD[3])
        pin.count:SetTextColor(K.ORANGE[1], K.ORANGE[2], K.ORANGE[3])
        pin.state:SetTextColor(K.WHITE[1], K.WHITE[2], K.WHITE[3])
    else
        lines.name, lines.under = pin.city, fallen and string.format(T("CAMPAIGN_UI_FELL_AT"), date("%H:%M", fallen)) or CB:LeaderName(city)
        pin.name:SetText(lines.name)
        pin.under:SetText(lines.under)
        pin.name:SetTextColor(K.WHITE[1], K.WHITE[2], K.WHITE[3])
        pin.name:SetAlpha(0.85)
        local under = fallen and K.ORANGE or K.MUTED
        pin.under:SetTextColor(under[1], under[2], under[3])
    end
end

-- The road between two places, dot by dot, clear of every medallion and banner. gold: the end of it
-- that reaches the front open now (1 its first, 2 its last, nil none). via: a place of the map it bends by.
local function Dots(sheet, a, b, color, gold, via)
    local pa, pb = sheet.pins[a], sheet.pins[b]
    local mx, my = (pa.x + pb.x) / 2, (pa.y + pb.y) / 2
    if via then
        mx, my = At(sheet, via[1], via[2])
        -- (Of a curve that passes by it.)
        mx, my = 2 * mx - (pa.x + pb.x) / 2, 2 * my - (pa.y + pb.y) / 2
    end
    local function on(t)
        local u = 1 - t
        return u * u * pa.x + 2 * u * t * mx + t * t * pb.x, u * u * pa.y + 2 * u * t * my + t * t * pb.y
    end
    local len, lx, ly = 0, pa.x, pa.y
    for i = 1, via and 12 or 1 do
        local x, y = on(i / (via and 12 or 1))
        len, lx, ly = len + math.sqrt((x - lx) ^ 2 + (y - ly) ^ 2), x, y
    end
    local from, free = (pa.reach or 0) + 5, len - (pa.reach or 0) - (pb.reach or 0) - 10
    local count = max(1, floor(free / 11) + 1)
    if free < -6 then return end
    for k = 1, count do
        local x, y = on((count == 1 and from + free / 2 or from + free * (k - 1) / (count - 1)) / len)
        local hidden = false
        for _, pin in ipairs(sheet.places) do
            if pin ~= pa and pin ~= pb and pin.reach and pin:IsShown() then
                hidden = hidden or math.abs(x - pin.x) < pin.reach + 4 and math.abs(y - pin.y) < pin.reach + 4
            end
        end
        if not hidden then
            local n = sheet.nDots + 1
            sheet.nDots, sheet.dotX[n], sheet.dotY[n] = n, x, y
            local dot = sheet.dots[n]
            if not dot then
                dot = { sheet:CreateTexture(nil, "ARTWORK", nil, 2), sheet:CreateTexture(nil, "ARTWORK", nil, 3) }
                sheet.dots[n] = dot
                for i, tex in ipairs(dot) do tex:SetTexture(DOT) tex:SetSize(i == 1 and 6 or 4, i == 1 and 6 or 4) end
                dot[1]:SetVertexColor(0, 0, 0, 0.85)
            end
            for _, tex in ipairs(dot) do
                tex:ClearAllPoints()
                tex:SetPoint("CENTER", sheet, "TOPLEFT", x, -y)
                tex:Show()
            end
            -- (The last stretch: four steps at most, never past the middle.)
            local near = gold == 1 and k or gold == 2 and count + 1 - k or count
            local c = gold and near <= 4 and near <= math.ceil(count / 2) and Kit().GOLD or color
            dot[2]:SetVertexColor(c[1], c[2], c[3], 1)
        end
    end
end

-- Where a road goes round what stands between two of its places.
local VIA = { ["arathi>riverglades"] = { 606, 330 } }
-- The provinces and the roads: only when the line moves.
local function PaintLand(sheet, state)
    local K, C = Kit(), Overlord.Campaign
    for id, tints in pairs(sheet.tints) do
        local open = C.IsOpen(state, id)
        local color = open and K.GOLD or LAND[C:Holder(id)]
        for _, tint in ipairs(tints) do
            tint:SetShown(color and true or false)
            if color then
                tint:SetVertexColor(color[1], color[2], color[3])
                tint:SetAlpha(open and 0.75 or 1)
            end
        end
    end
    if sheet.ember then sheet.ember:SetShown(state ~= nil and state.city ~= nil) end
    sheet.nDots = 0
    local done = {}
    for _, road in ipairs(state and C:Roads(sheet.o.c) or {}) do
        local from = road.Horde
        for i = 1, #road.fronts + 1 do
            local to = road.fronts[i] or road.Alliance
            -- (The stretch before a place is the Horde's once the war is there, or further.)
            local horde = C.IsOpen(state, to) or state.city == to and i > 1 or type(to) == "string" and C:Holder(to) == "Horde"
            local gold = C.IsOpen(state, from) and 1 or C.IsOpen(state, to) and 2 or nil
            local key = from .. ">" .. to
            if not done[key] then
                done[key] = true
                Dots(sheet, from, to, horde and LAND.Horde or LAND.Alliance, gold, VIA[key])
            end
            from = to
        end
    end
    for i = sheet.nDots + 1, #sheet.dots do sheet.dots[i][1]:Hide() sheet.dots[i][2]:Hide() end
end

local byFront, fight = {}, {}
function WT:Paint(pane, rows, now)
    local C = Overlord.Campaign
    for id in pairs(byFront) do byFront[id] = nil end
    for id in pairs(fight) do fight[id] = nil end
    for _, row in ipairs(rows) do byFront[row.frontId] = row end
    for pass = 1, 2 do
        for _, d in ipairs(pass == 1 and now.threats or now.chances) do if d.kind == "zone" then fight[d.frontId] = true end end
    end
    for _, sheet in ipairs(pane.sheets) do
        local state, key = C:State(sheet.o.c), C:Key(sheet.o.c) or ""
        for _, pin in ipairs(sheet.places) do
            local id = pin.key
            local row, shown = byFront[id], nil
            if type(id) == "number" then
                shown = state ~= nil
                if shown then PaintCity(pin, sheet.o.c, state) end
            else
                shown = row ~= nil
                if row then
                    PaintFront(pin, row, C.IsOpen(state, id), C:Holder(id),
                        fight[id] or row.assault ~= nil or row.activity ~= nil and row.activity.active and (row.activity.kills or 0) > 0 or false)
                end
            end
            if pin:IsShown() ~= shown then pin:SetShown(shown) sheet.dirty = true end
        end
        if sheet.key ~= key then
            sheet.key, sheet.dirty = key, true
            PaintLand(sheet, state)
        end
    end
    self:PaintMarks(pane, now)
end

-- The keeps and outposts being taken: orange against us, green for us. Then marks and words find their
-- places, where something moved.
local NONE = {}
function WT:PaintMarks(pane, now)
    local K, MM, n = Kit(), Overlord.MapMarkers, 0
    for pass = 1, 2 do
        for _, d in ipairs(pass == 1 and now.threats or now.chances) do
            local site = d.kind == "site" and d.site
            local mark = site and site.center and pane.marks[n + 1]
            for _, sheet in ipairs(mark and MM and MM.CampaignRect and pane.sheets or NONE) do
                local minX, maxX, minY, maxY = MM.CampaignRect(site.mapID, sheet.mapID)
                if minX then
                    n = n + 1
                    mark.data = d
                    mark.x, mark.y = At(sheet, (minX + (maxX - minX) * site.center[1] / 100) * MAP_W,
                        (minY + (maxY - minY) * site.center[2] / 100) * MAP_H)
                    if New(mark, d.siteKey, d.ally, d.holderFaction, d.attackerFaction) then
                        if mark.sheet then mark.sheet.dirty = true end
                        mark.sheet, sheet.dirty = sheet, true
                        local c = d.ally and K.GREEN or K.ORANGE
                        WT.SiteIcon(mark.art, d)
                        mark.halo:SetVertexColor(c[1], c[2], c[3])
                        mark.pct:SetTextColor(c[1], c[2], c[3])
                    end
                    if New(mark.last, d.pct or 0) then mark.pct:SetText((d.pct or 0) .. "%") end
                    mark:Show()
                    break
                end
            end
        end
    end
    for i = n + 1, pane.nMarks do
        -- (Gone: its room is given back.)
        local mark = pane.marks[i]
        mark:Hide()
        mark.sheet.dirty, mark.sheet, mark.seen[1] = true, nil, nil
    end
    pane.nMarks = n
    for _, sheet in ipairs(pane.sheets) do if sheet.dirty then Arrange(sheet, pane.marks, n) end end
end

-- ---------------------------------------------------------------- building

local function CityTip(pin)
    if not GameTooltip then return end
    local CB, C, c, city = Overlord.CityBosses, Overlord.Campaign, pin.sheet.o.c, pin.key
    local state = C:State(c)
    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
    GameTooltip:AddLine(CB:CityName(city), 1, 0.82, 0)
    if state and state.city == city then
        GameTooltip:AddLine(string.format(T(state.side == Overlord.PlayerFaction and "CAMPAIGN_UI_TIP_DEFEND" or "CAMPAIGN_UI_TIP_KILL"), CB:LeaderName(city)), 1, 1, 1, true)
    elseif state then
        local gate = C:GateOf(city)
        GameTooltip:AddLine(string.format(T("CAMPAIGN_TIP_CITY"), Overlord.Fronts:GetFeaturedFrontDisplayName(gate) or gate), 1, 1, 1, true)
    end
    GameTooltip:Show()
end

WT.CityTip = CityTip

function WT.NewMark(pane, still)
    local WR = Overlord.WarRoom
    local mark = NewPiece(pane, still)
    mark.still = still
    mark:SetFrameLevel(pane:GetFrameLevel() + 6)
    mark:SetSize(MARK, MARK)
    mark.seen, mark.last = {}, { seen = {} }
    mark.halo = Atlas(mark, "BACKGROUND", 0, HALO, MARK * 1.8)
    mark.halo:SetPoint("CENTER")
    mark.halo:SetBlendMode("ADD")
    mark.halo:SetAlpha(0.8)
    mark.art = mark:CreateTexture(nil, "ARTWORK")
    mark.art:SetSize(20, 20)
    mark.art:SetPoint("CENTER")
    mark.pct = mark:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    mark.pct:SetShadowOffset(1, -1)
    mark.pct:SetShadowColor(0, 0, 0, 1)
    mark:Hide()
    if still then return mark end
    mark:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    mark:SetScript("OnClick", function(self, button) WR:ActivateNowRow(self.data, button) end)
    mark:SetScript("OnEnter", function(self) WR:ShowNowTooltip(self, self.data) end)
    mark:SetScript("OnLeave", HideTip)
    return mark
end

-- The colour of a front's land: the zone shape of the client, LAYERS times.
local function NewTints(sheet, key)
    local MM = Overlord.MapMarkers
    local shape = sheet.mapID and MM.CampaignShape and MM.CampaignShape(sheet.mapID, key)
    if not shape or not (shape.atlas or shape.file) then return nil end
    local tints = { shape = shape }
    for layer = 1, LAYERS do
        local tint = sheet:CreateTexture(nil, "BORDER", nil, layer)
        if shape.atlas then
            tint:SetAtlas(shape.atlas)
        else
            tint:SetTexture(shape.file)
            tint:SetTexCoord(0, shape.pctX, 0, shape.pctY)
        end
        tint:SetBlendMode("ADD")
        tint:SetDesaturated(true)
        tints[layer] = tint
    end
    return tints
end

-- Every piece of a sheet at its place (sheet.o.scale, sheet.w and sheet.h as they are now); the road
-- and the words follow at the next painting.
function WT.Lay(sheet)
    for _, pin in ipairs(sheet.places) do
        pin.x, pin.y = At(sheet, PLACES[pin.key][1], PLACES[pin.key][2])
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", sheet, "TOPLEFT", pin.x, -pin.y)
    end
    for _, tints in pairs(sheet.tints) do
        local shape = tints.shape
        local x, y = At(sheet, shape.left * MAP_W, shape.top * MAP_H)
        for _, tint in ipairs(tints) do
            tint:ClearAllPoints()
            tint:SetPoint("TOPLEFT", sheet, "TOPLEFT", x, -y)
            tint:SetSize(shape.w * MAP_W * sheet.o.scale, shape.h * MAP_H * sheet.o.scale)
        end
    end
    sheet.key = nil
end

-- The pieces of a sheet: the fronts and the cities of its continent, their land, the dark edges.
function WT.Fill(sheet, still)
    -- (places: always the same way; taken, dotX, dotY: what the words go round.)
    sheet.dots, sheet.pins, sheet.tints, sheet.places = {}, {}, {}, {}
    sheet.taken, sheet.nTaken, sheet.dotX, sheet.dotY, sheet.nDots = {}, 0, {}, {}, 0
    -- (revision: how many times its places were found again, for the pins MapStaff.lua moves beside them.)
    sheet.revision = 0
    for key in pairs(PLACES) do
        local horde = key == 1454 or key == 1457 or key == "durotar" or key == "tanaris" or key == "ashenvale"
            or key == "darkshore" or key == "stonetalon" or key == "barrens"
        if horde == (sheet.o.c == "K") then
            local pin = NewPin(sheet, key, still)
            sheet.pins[key] = pin
            sheet.places[#sheet.places + 1] = pin
            sheet.tints[key] = type(key) == "string" and NewTints(sheet, key) or nil
        end
    end
    table.sort(sheet.places, function(a, b) return tostring(a.key) < tostring(b.key) end)
    sheet.shade = sheet:CreateTexture(nil, "ARTWORK", nil, 0)
    sheet.shade:SetAllPoints()
    sheet.shade:SetAtlas(SHADE)
    sheet.shade:SetAlpha(0.7)
    WT.Lay(sheet)
end

-- The fires of a siege, out of sight under the map: a still glow from its foot.
local function BuildEmber(sheet)
    local ok, info = pcall(C_Texture and C_Texture.GetAtlasInfo or error, EMBER)
    local file = ok and type(info) == "table" and (info.file or info.filename)
    if not file then return nil end
    local ember = sheet:CreateTexture(nil, "ARTWORK", nil, 1)
    ember:SetPoint("BOTTOMLEFT")
    ember:SetPoint("BOTTOMRIGHT")
    ember:SetHeight(sheet.h * 0.36)
    ember:SetTexture(file)
    -- (The client's glow hangs from its top: upside down.)
    ember:SetTexCoord(info.leftTexCoord, info.rightTexCoord, info.bottomTexCoord, info.topTexCoord)
    ember:SetBlendMode("ADD")
    ember:SetVertexColor(1, 0.42, 0.1)
    ember:SetAlpha(0.7)
    ember:Hide()
    return ember
end

function WT:Build(pane, width, top, marks)
    local WR, K = Overlord.WarRoom, Overlord.LeaderboardUI.Kit
    pane.nMarks = 0
    local w = math.floor((width - self.GAP) / 2)
    pane.sheets, pane.marks = {}, {}
    for i, o in ipairs(SHEETS) do
        local sheet = CreateFrame("Frame", nil, pane)
        sheet.o, sheet.w, sheet.h, sheet.left = o, w, self.SHEET_H, o.middle - w / 2 / o.scale
        sheet.top = o.top
        sheet:SetSize(w, self.SHEET_H)
        sheet:SetPoint("TOPLEFT", pane, "TOPLEFT", (i - 1) * (w + self.GAP), -top)
        local ground = sheet:CreateTexture(nil, "BACKGROUND", nil, -8)
        ground:SetAllPoints()
        ground:SetColorTexture(0.06, 0.05, 0.04, 1)
        PaintMap(sheet)
        Overlord.LeaderboardUI.AddTableTitle(sheet, T(o.title), K.Palette())
        self.Fill(sheet)
        for key, pin in pairs(sheet.pins) do
            local city = type(key) == "number"
            pin:SetScript("OnEnter", function(self) if city then CityTip(self) elseif self.row then WR:ShowVictoryTooltip(self, self.row) end end)
            pin:SetScript("OnLeave", HideTip)
            if not city then pin:SetScript("OnClick", function(self, button) WR:ActivateNowRow({ kind = "front", frontId = self.key }, button) end) end
        end
        sheet.ember = BuildEmber(sheet)
        local edge = CreateFrame("Frame", nil, sheet, "BackdropTemplate")
        edge:SetPoint("TOPLEFT", -3, 3)
        edge:SetPoint("BOTTOMRIGHT", 3, -3)
        edge:SetFrameLevel(sheet:GetFrameLevel() + 2)
        edge:SetBackdrop(EDGE)
        edge:SetBackdropBorderColor(0.62, 0.48, 0.22, 1)
        pane.sheets[i] = sheet
    end
    for i = 1, marks do pane.marks[i] = self.NewMark(pane) end
    pane.pointer = CreateFrame("Frame", nil, pane)
    pane.pointer:SetSize(1, 1)
    pane.pointer:SetFrameLevel(pane:GetFrameLevel() + 4)
    pane.pointer.halo = Atlas(pane.pointer, "ARTWORK", 0, HALO, 70)
    pane.pointer.halo:SetPoint("CENTER")
    pane.pointer.halo:SetBlendMode("ADD")
    pane.pointer.halo:SetVertexColor(1, 0.82, 0.4)
    pane.pointer:Hide()
end

-- The line of a list pointed at: its place lit on the table. nil: none any more.
function WT:Point(pane, d)
    local at
    for _, mark in ipairs(pane.marks) do
        if d and mark:IsShown() and mark.data.siteKey ~= nil and mark.data.siteKey == d.siteKey then at = mark end
    end
    for _, sheet in ipairs(pane.sheets) do at = at or d and sheet.pins[d.frontId] end
    pane.pointer:SetShown(at ~= nil)
    if at then
        pane.pointer:ClearAllPoints()
        pane.pointer:SetPoint("CENTER", at, "CENTER")
    end
end

-- Between two paintings: the clock of a siege alone.
function WT:Tick(pane)
    for _, sheet in ipairs(pane.sheets) do
        local state = Overlord.Campaign:State(sheet.o.c)
        local pin = state and state.city and sheet.pins[state.city]
        local left = pin and floor(state.to - Overlord.ServerNow())
        if pin and New(pin.clock, left) then pin.count:SetText(Overlord.CampaignUI.Clock(left)) end
    end
end

Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["WarTable.lua"] = function() return { WT = WT, SHEETS = SHEETS, PLACES = PLACES, VIEWS = VIEWS, icons = icons, byFront = byFront, fight = fight } end
