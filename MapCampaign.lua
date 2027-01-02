-- MapCampaign.lua - the moving front on the maps (Campaign.lua says, this only draws).
-- Continent map: the zone of each front tinted (open: yellow, pulsing; held: its holder), the
-- dotted line from one capital to the other, an arrow per side at the open front, a lock on the
-- closed fronts that are not next, both cities (ringed while besieged) and their hover lines.
-- Map of a closed front or of a besieged city: one banner line. No OnUpdate and no hook of its
-- own: the world map driver (MapMarkers.lua) calls in, and the pieces are repainted only when
-- the line or the layout changes. Separate chunk: MapMarkers.lua is close to Lua's 200 locals.
Overlord = Overlord or {}
Overlord.MapMarkers = Overlord.MapMarkers or {}

local MM = Overlord.MapMarkers

-- The one switch of the zone-shape tint (not seen in game yet). false: no tint, all the rest.
local ZONE_TINT = true

local HUE = { Alliance = { 0.15, 0.45, 0.85 }, Horde = { 0.72, 0.12, 0.10 } }
local GREY = { 0.35, 0.35, 0.38 }
local CITY_ATLAS = {
    Alliance = "Warfronts-BaseMapIcons-Alliance-MainHall",
    Horde = "Warfronts-BaseMapIcons-Horde-MainHall",
}
local RING_TEXTURE = "Interface\\AddOns\\Overlord\\Textures\\zone_rim"
local LOCK_TEXTURE = "Interface\\PetBattles\\PetBattle-LockIcon"
local ARROW_TEXTURE = "Interface\\ChatFrame\\ChatFrameExpandArrow" -- points right
-- Retail ids of the capital cities, to the Classic ones the lines carry.
local CITY_ALIAS = { [84] = 1453, [87] = 1455, [85] = 1454, [89] = 1457, [90] = 1458 }
-- Places of a zone's rect tried for its highlight (irregular zones), x then y.
local PROBES = { 0.5, 0.5, 0.35, 0.35, 0.65, 0.65, 0.35, 0.65, 0.65, 0.35 }
local RETRY_SEC = 30

-- What is on screen. continent: "EK" / "K" while its line is drawn.
local state = { shown = false, painted = false, retryAt = 0, count = 0, revision = 0 }
-- The places of the drawn roads (1 to state.count): overlay positions.
local nodeX, nodeY, nodeFront, nodeCity, nodeHolder = {}, {}, {}, {}, {}
local nodeOpen, nodeNear, nodeOf = {}, {}, {} -- (near: beside an open front)
local wayFrom, wayTo = {}, {} -- the stretches of road between two of them, towards the Alliance
-- Static geometry, read once per session.
local frontGeometry, cityGeometry, cityNames = {}, {}, {}
local layers, banner = {}, nil
local pools = { tint = {}, dot = {}, ring = {}, city = {}, arrow = {}, lock = {} }
local used = { tint = 0, dot = 0, ring = 0, city = 0, arrow = 0, lock = 0 }

-- ---------------------------------------------------------------- words

local function Text(key, fallback)
    local L = Overlord.L
    return L and L[key] or fallback
end

local function SideName(faction)
    if faction == "Horde" then return FACTION_HORDE or faction end
    return FACTION_ALLIANCE or faction
end

local function FrontName(frontId)
    local fronts = Overlord.Fronts
    local name = fronts.GetFeaturedFrontDisplayName and fronts:GetFeaturedFrontDisplayName(frontId)
    local front = fronts.Registry[frontId]
    return name or front and front.mapName or frontId
end

local function CityName(mapID)
    local name = cityNames[mapID]
    if name then return name end
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    name = ok and type(info) == "table" and info.name or nil
    cityNames[mapID] = name
    return name or tostring(mapID)
end

-- The city's main leader: the first one of that map in the list of CityBosses.lua.
local function LeaderName(mapID)
    local bosses = Overlord.CityBosses
    for _, boss in ipairs(bosses and bosses.LIST or {}) do
        if boss.maps[1] == mapID then return bosses:Name(boss.id) end
    end
    return "?"
end

local function MinutesLeft(to)
    return math.max(1, math.ceil((to - Overlord.ServerNow()) / 60))
end

local function Clock(minutes)
    return string.format("%d:%02d", math.floor(minutes / 60), minutes % 60)
end

-- What a besieged city asks of the reader: to slay its leader, or to protect him.
local function CityLine(mapID, to)
    local campaign, side = Overlord.Campaign, nil
    for _, c in ipairs(campaign.CONTINENTS) do
        local city, whose = campaign:Siege(c)
        if city == mapID then
            side = whose
        end
    end
    return string.format(side == Overlord.PlayerFaction and Text("CAMPAIGN_CITY_GOAL_DEFEND", "Protect %s in %s: %d min left")
        or Text("CAMPAIGN_CITY_GOAL_ATTACK", "Kill %s in %s: %d min left"), LeaderName(mapID), CityName(mapID), MinutesLeft(to))
end

-- ---------------------------------------------------------------- pieces

local function Layer(name, parent, up)
    local layer = layers[name]
    if not layer then
        layer = MM.NewFrame("Frame", parent)
        layer:SetSize(1, 1)
        layers[name] = layer
    end
    if layer:GetParent() ~= parent then layer:SetParent(parent) end
    layer:ClearAllPoints()
    layer:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    layer:SetFrameStrata(parent:GetFrameStrata())
    layer:SetFrameLevel((parent:GetFrameLevel() or 0) + up)
    layer:Show()
    return layer
end

local function Take(kind, layer, sublevel)
    local n = used[kind] + 1
    used[kind] = n
    local tex = pools[kind][n]
    if not tex then
        tex = layer:CreateTexture(nil, "ARTWORK", nil, sublevel)
        pools[kind][n] = tex
    end
    return tex
end

local function Place(tex, parent, point, x, y, w, h)
    tex:SetSize(w, h)
    tex:ClearAllPoints()
    tex:SetPoint(point, parent, "TOPLEFT", x, y)
    tex:Show()
end

-- Engine animation (no Lua per frame), 0.9 s each way; one pair of alphas per kind of piece.
local function Pulse(tex, on, low, high)
    local group = tex._olPulse
    if not on then
        if group then group:Stop() end
        return
    end
    if not group then
        if not tex.CreateAnimationGroup then return end
        group = tex:CreateAnimationGroup()
        group:SetLooping("BOUNCE")
        local fade = group:CreateAnimation("Alpha")
        fade:SetDuration(0.9)
        fade:SetSmoothing("IN_OUT")
        fade:SetFromAlpha(low)
        fade:SetToAlpha(high)
        tex._olPulse = group
    end
    if not group:IsPlaying() then group:Play() end
end

-- ---------------------------------------------------------------- geometry

local function Rect(mapID, continentID)
    if not mapID or not C_Map or not C_Map.GetMapRectOnMap then return nil end
    local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, mapID, continentID)
    if ok and minX and maxX and minY and maxY and maxX > minX and maxY > minY then
        return minX, maxX, minY, maxY
    end
    return nil
end

-- The art of the zone's shape as Blizzard's own map hover gets it, or nil.
local function Highlight(continentID, front, minX, maxX, minY, maxY)
    if not C_Map.GetMapHighlightInfoAtPosition or not C_Map.GetMapInfoAtPosition then return nil end
    for i = 1, #PROBES, 2 do
        local x, y = minX + (maxX - minX) * PROBES[i], minY + (maxY - minY) * PROBES[i + 1]
        local ok, info = pcall(C_Map.GetMapInfoAtPosition, continentID, x, y)
        if ok and info and front.mapIDs and front.mapIDs[info.mapID] then
            local got, file, atlas, pctX, pctY, w, h, left, top =
                pcall(C_Map.GetMapHighlightInfoAtPosition, continentID, x, y)
            if atlas == "" or atlas == 0 then atlas = nil end
            if got and (atlas or (file and file > 0)) and w and h and w > 0 and h > 0 and left and top then
                return { file = file, atlas = atlas, pctX = pctX, pctY = pctY, w = w, h = h, left = left, top = top }
            end
        end
    end
    return nil
end

local function FrontGeometry(continentID, frontId)
    local geometry = frontGeometry[frontId]
    if geometry then return geometry end
    local front = Overlord.Fronts.Registry[frontId]
    if not front then return nil end
    local minX, maxX, minY, maxY = Rect(Overlord.Fronts:GetMapID(frontId), continentID)
    if not minX then return nil end
    geometry = { x = (minX + maxX) / 2, y = (minY + maxY) / 2,
        tint = ZONE_TINT and Highlight(continentID, front, minX, maxX, minY, maxY) or nil }
    frontGeometry[frontId] = geometry
    return geometry
end

-- For the table of the War Room (WarTable.lua): the shape of a front's zone, and a map on its continent.
function MM.CampaignShape(continentID, frontId)
    local geometry = FrontGeometry(continentID, frontId)
    return geometry and geometry.tint
end
MM.CampaignRect = Rect

local function CityGeometry(continentID, mapID)
    local geometry = cityGeometry[mapID]
    if geometry then return geometry end
    local minX, maxX, minY, maxY = Rect(mapID, continentID)
    local lift = 0
    if not minX then
        -- No rect for the city itself: just above the middle of the zone around it.
        minX, maxX, minY, maxY = Rect(Overlord.CITY_ZONE and Overlord.CITY_ZONE[mapID], continentID)
        lift = 0.03
    end
    if not minX then return nil end
    geometry = { x = (minX + maxX) / 2, y = (minY + maxY) / 2 - lift }
    cityGeometry[mapID] = geometry
    return geometry
end

-- ---------------------------------------------------------------- the continent map

local function PaintTint(tex, tint, parent, x, y, w, h, hue, alpha, open)
    tex:SetBlendMode("ADD")
    if tint.atlas then
        tex:SetAtlas(tint.atlas)
    else
        tex:SetTexture(tint.file)
        tex:SetTexCoord(0, tint.pctX, 0, tint.pctY)
    end
    tex:SetDesaturated(true)
    tex:SetVertexColor(hue[1], hue[2], hue[3])
    -- (Stopped before the alpha is written: a running animation owns it.)
    Pulse(tex, false)
    tex:SetAlpha(alpha)
    Place(tex, parent, tint.atlas and "CENTER" or "TOPLEFT", x, y, w, h)
    Pulse(tex, open, 0.35, 0.8)
end

local function DrawDots(layer, parent, i, j, trim, size, spacing, alpha)
    local dx, dy = nodeX[j] - nodeX[i], nodeY[j] - nodeY[i]
    local len = math.sqrt(dx * dx + dy * dy)
    local free = len - 2 * trim
    if free < spacing then return end
    local hue = nodeHolder[i] and nodeHolder[i] == nodeHolder[j] and HUE[nodeHolder[i]] or GREY
    local count = math.min(40, math.floor(free / spacing))
    for k = 1, count do
        local at = (trim + free * (k - 0.5) / count) / len
        local dot = Take("dot", layer)
        dot:SetColorTexture(hue[1], hue[2], hue[3])
        dot:SetAlpha(alpha)
        Place(dot, parent, "CENTER", nodeX[i] + dx * at, nodeY[i] + dy * at, size, size)
    end
end

local function DrawArrow(layer, parent, open, target, faction, unit)
    if not nodeX[open] or not nodeX[target] then return end
    local dx, dy = nodeX[target] - nodeX[open], nodeY[target] - nodeY[open]
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1 then return end
    -- Just outside the emblem of the open front, never past half of the way.
    local at = math.min(unit * 0.038, len * 0.45) / len
    local arrow = Take("arrow", layer)
    arrow:SetTexture(ARROW_TEXTURE)
    arrow:SetDesaturated(true)
    local hue = HUE[faction]
    arrow:SetVertexColor(hue[1], hue[2], hue[3])
    arrow:SetRotation(math.atan2(dy, dx))
    Place(arrow, parent, "CENTER", nodeX[open] + dx * at, nodeY[open] + dy * at, unit * 0.022, unit * 0.022)
end

local function DrawCity(layer, parent, i, side, besieged, unit)
    if not nodeX[i] then return end
    local size = unit * 0.03
    if besieged then
        local ring = Take("ring", layer, -1)
        local yellow = Overlord.Zones and Overlord.Zones.ATTACK_COLOR or { 1, 0.82, 0 }
        ring:SetTexture(RING_TEXTURE)
        ring:SetVertexColor(yellow[1], yellow[2], yellow[3])
        Place(ring, parent, "CENTER", nodeX[i], nodeY[i], size * 1.8, size * 1.8)
        Pulse(ring, true, 0.4, 1)
    end
    local city = Take("city", layer, 1)
    pcall(city.SetAtlas, city, CITY_ATLAS[side])
    Place(city, parent, "CENTER", nodeX[i], nodeY[i], size, size)
end

-- false: the map is not anchored yet, to be painted at the next pass.
local function PaintContinent(continent, continentID, canvas, parent, now, iconScale, pathScale)
    local campaign = Overlord.Campaign
    local cw, ch = canvas:GetWidth(), canvas:GetHeight()
    local ratio = 1
    local canvasScale, parentScale = canvas:GetEffectiveScale(), parent:GetEffectiveScale()
    if canvasScale and canvasScale > 0 and parentScale and parentScale > 0 then
        ratio = canvasScale / parentScale
    end
    -- Icons stop growing at the map's own maximum zoom (as the emblems); the shapes do not.
    local sizeRatio = MM.CapMarkerScaleRatio and MM.CapMarkerScaleRatio(canvas, parent, ratio) or ratio
    local unit = cw * sizeRatio * iconScale
    -- Every place once, from the Horde's city, and the stretch of road before it.
    local count, ways = 0, 0
    wipe(nodeOf)
    for _, road in ipairs(campaign:Roads(continent)) do
        local last = nil
        for step = 0, #road.fronts + 1 do
            local key = step == 0 and road.Horde or road.fronts[step] or road.Alliance
            local i = nodeOf[key]
            if not i then
                i = count + 1
                count, nodeOf[key] = i, i
                local front = type(key) == "string"
                nodeFront[i], nodeCity[i] = front and key, not front and key
                nodeHolder[i] = front and campaign:Holder(key) or not front and (step == 0 and "Horde" or "Alliance") or false
                nodeOpen[i], nodeNear[i] = front and campaign.IsOpen(now, key) or false, false
                nodeX[i], nodeY[i] = false, false
                local geometry
                if front then geometry = FrontGeometry(continentID, key) else geometry = CityGeometry(continentID, key) end
                if geometry then
                    local x, y = MM:GetWorldMapOverlayPoint(canvas, parent, geometry.x * cw, geometry.y * ch)
                    if not x then return false end
                    nodeX[i], nodeY[i] = x, y
                else
                    -- A map this client does not answer for: no piece there, asked again later.
                    state.retryAt = GetTime() + RETRY_SEC
                end
                if last then
                    ways = ways + 1
                    wayFrom[ways], wayTo[ways] = last, i
                end
            end
            last = i
        end
    end
    state.count = count
    for w = 1, ways do
        local a, b = wayFrom[w], wayTo[w]
        nodeNear[a], nodeNear[b] = nodeNear[a] or nodeOpen[b], nodeNear[b] or nodeOpen[a]
        -- A city stands beside the last front of its road, never on it (Ironforge, Undercity).
        local city, front = nodeCity[a] and a or nodeCity[b] and b, nodeCity[a] and b or a
        if city and nodeX[city] and nodeX[front] then
            local dx, dy = nodeX[city] - nodeX[front], nodeY[city] - nodeY[front]
            local d, least = math.sqrt(dx * dx + dy * dy), unit * 0.055
            if d > 0 and d < least then
                nodeX[city], nodeY[city] = nodeX[front] + dx * least / d, nodeY[front] + dy * least / d
            end
        end
    end

    local tintLayer = Layer("tint", parent, 1)
    local dotLayer = Layer("dot", parent, 2)
    local cityLayer = Layer("city", parent, 40)
    -- Above the front emblems of MapMarkers.lua (+40).
    local topLayer = Layer("top", parent, 42)

    local yellow = Overlord.Zones and Overlord.Zones.ATTACK_COLOR or { 1, 0.82, 0 }
    for i = 1, count do
        local geometry = nodeFront[i] and frontGeometry[nodeFront[i]]
        local tint = ZONE_TINT and geometry and geometry.tint
        local hue = nodeOpen[i] and yellow or HUE[nodeHolder[i]]
        if tint and hue then
            -- A highlight is anchored by its corner (file art) or its centre (atlas).
            local px, py = tint.left, tint.top
            if tint.atlas then px, py = px + tint.w / 2, py + tint.h / 2 end
            local x, y = MM:GetWorldMapOverlayPoint(canvas, parent, px * cw, py * ch)
            if x then
                local tex = Take("tint", tintLayer)
                local alpha = (nodeOpen[i] or nodeNear[i]) and 0.55 or 0.3
                if not pcall(PaintTint, tex, tint, parent, x, y, tint.w * cw * ratio, tint.h * ch * ratio,
                    hue, alpha, nodeOpen[i]) then
                    tex:Hide()
                end
            end
        end
    end

    local size, spacing = 3 + pathScale, math.max(5, 10 - math.floor(pathScale))
    local alpha = math.min(1, 0.55 * pathScale)
    for w = 1, ways do
        local a, b = wayFrom[w], wayTo[w]
        if nodeX[a] and nodeX[b] then
            DrawDots(dotLayer, parent, a, b, unit * 0.022, size, spacing, alpha)
        end
    end

    for w = 1, ways do
        if nodeOpen[wayFrom[w]] then DrawArrow(topLayer, parent, wayFrom[w], wayTo[w], "Horde", unit) end
        if nodeOpen[wayTo[w]] then DrawArrow(topLayer, parent, wayTo[w], wayFrom[w], "Alliance", unit) end
    end
    for i = 1, count do
        if nodeX[i] and nodeFront[i] and not nodeOpen[i] and not nodeNear[i] then
            local lock = Take("lock", topLayer)
            lock:SetTexture(LOCK_TEXTURE)
            Place(lock, parent, "CENTER", nodeX[i] + unit * 0.015, nodeY[i] - unit * 0.012,
                unit * 0.018, unit * 0.018)
        end
    end
    for i = 1, count do
        if nodeCity[i] then DrawCity(cityLayer, parent, i, nodeHolder[i], now.city == nodeCity[i], unit) end
    end
    state.continent, state.unit = continent, unit
    return true
end

-- ---------------------------------------------------------------- hover lines

local function HideTip()
    if state.tipOwner and GameTooltip:GetOwner() == state.tipOwner then GameTooltip:Hide() end
    state.tipOwner = nil
end

local function FrontTip(i)
    local campaign = Overlord.Campaign
    local frontId, now = nodeFront[i], campaign:State(state.continent)
    if not now then return end
    GameTooltip:SetText(FrontName(frontId), 1, 1, 1)
    if campaign.IsOpen(now, frontId) then
        local minutes = math.max(0, math.floor((Overlord.ServerNow() - now.openedAt) / 60))
        GameTooltip:AddLine(string.format(Text("CAMPAIGN_TIP_OPEN", "Open for %s"), Clock(minutes)), 1, 0.82, 0)
        local from = campaign:AssaultHour(frontId)
        if from and Overlord.ServerNow() < from then
            GameTooltip:AddLine(string.format(Text("CAMPAIGN_ASSAULT_AT", "Assault possible at %s"),
                date("%H:%M", from)), 0.8, 0.8, 0.8)
        end
        return
    end
    local holder = nodeHolder[i]
    if holder then
        local hue = HUE[holder]
        GameTooltip:AddLine(string.format(Text("FRONT_HELD_TAG", "(held: %s)"), SideName(holder)),
            hue[1], hue[2], hue[3])
    end
    -- It opens when the next front towards the open one falls.
    local side, first, second = campaign:OpensAfter(frontId)
    if side then
        GameTooltip:AddLine(string.format(Text("CAMPAIGN_TIP_NEXT", "Opens if the %s wins %s"), SideName(side),
            Overlord.Fronts:EitherName(first, second)), 0.8, 0.8, 0.8, true)
    end
end

local function CityTip(i)
    local mapID = nodeCity[i]
    GameTooltip:SetText(CityName(mapID), 1, 1, 1)
    local siegeMap, _, _, to = Overlord.Campaign:Siege(state.continent)
    if siegeMap == mapID then
        GameTooltip:AddLine(CityLine(mapID, to), 1, 0.82, 0, true)
    else
        GameTooltip:AddLine(string.format(Text("CAMPAIGN_TIP_CITY", "Vulnerable when %s falls"),
            FrontName(Overlord.Campaign:GateOf(mapID))), 0.8, 0.8, 0.8, true)
    end
end

-- 20 Hz with the map open (the driver's hover pass). No frame takes the mouse: the zone clicks
-- and Blizzard's highlight keep working, and a tooltip already shown is never replaced.
function MM:UpdateCampaignHover()
    if self.IsStaffShown and self:IsStaffShown() then return self:UpdateStaffHover() end
    if not state.continent then return end
    local top = layers.top
    local parent = top and top:GetParent()
    local viewport = parent and parent:GetParent()
    local hovered = nil
    if viewport and viewport:IsVisible() and viewport:IsMouseOver() then
        local left, high, scale = parent:GetLeft(), parent:GetTop(), parent:GetEffectiveScale()
        if left and high and scale and scale > 0 then
            local cx, cy = GetCursorPosition()
            local x, y = cx / scale - left, cy / scale - high
            if x == state.cursorX and y == state.cursorY and state.cursorRevision == state.revision then return end
            state.cursorX, state.cursorY, state.cursorRevision = x, y, state.revision
            local best = math.max(14, state.unit * 0.02) ^ 2
            for i = 1, state.count do
                if nodeX[i] then
                    local d = (x - nodeX[i]) ^ 2 + (y - nodeY[i]) ^ 2
                    if d <= best then best, hovered = d, i end
                end
            end
        end
    end
    if hovered == state.hover then return end
    state.hover = hovered
    HideTip()
    if not hovered or GameTooltip:IsShown() then return end
    GameTooltip:SetOwner(top, "ANCHOR_CURSOR")
    if nodeCity[hovered] then CityTip(hovered) else FrontTip(hovered) end
    GameTooltip:Show()
    state.tipOwner = top
end

-- ---------------------------------------------------------------- the banner of a zone or city map

local function ShowBanner(parent, text)
    if not banner then
        banner = MM.NewFrame("Frame", parent)
        local bg = banner:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.7)
        local line = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        line:SetPoint("CENTER")
        line:SetTextColor(1, 0.82, 0)
        banner._text = line
    end
    banner:SetParent(parent)
    banner._text:SetText(text)
    banner:SetSize(math.max(340, (banner._text:GetStringWidth() or 0) + 30), 32)
    banner:ClearAllPoints()
    -- Under the place of the catch-up banner.
    banner:SetPoint("TOP", parent, "TOP", 0, -76)
    banner:Show()
end

-- What this map has to say: kind, key, minutes left, continent or front; nil: nothing.
local function BannerFor(campaign, mapID)
    local city = CITY_ALIAS[mapID] or mapID
    for _, c in ipairs(campaign.CONTINENTS) do
        local siegeMap, _, _, to = campaign:Siege(c)
        if siegeMap == city then return "city", campaign:Key(c), MinutesLeft(to), c end
    end
    local front = Overlord.Fronts:ResolveFrontByOverlayMapID(mapID)
    if not front or not Overlord.Fronts:IsFrontClosed(front.id) or not campaign:Week() then return nil end
    -- (A front on no road still belongs to the continent of its map.)
    local c = campaign:ContinentOf(front.id) or Overlord:GetMapContinent(mapID)
    local now = c and campaign:State(c)
    if not now then return nil end
    if now.city then return "city", campaign:Key(c), MinutesLeft(now.to), c end
    return "closed", campaign:Key(c), 0, front.id
end

local function BannerText(campaign, kind, what)
    if kind == "city" then
        local siegeMap, _, _, to = campaign:Siege(what)
        return CityLine(siegeMap, to)
    end
    local c = campaign:ContinentOf(what) or Overlord:GetMapContinent(Overlord.Fronts:GetMapID(what))
    local now = campaign:State(c)
    local open = Overlord.Fronts:EitherName(now.front, now.other)
    local holder = campaign:Holder(what)
    if not holder then
        return string.format(Text("DAY_FRONT_CLOSED", "This front is not open. Open on this continent: %s"), open)
    end
    return string.format(Text("CAMPAIGN_BANNER_HELD", "Held by: %s. Open on this continent: %s"),
        SideName(holder), open)
end

-- ---------------------------------------------------------------- called by the map driver

local function HideLine()
    if not state.shown then return end
    state.shown, state.painted = false, false
    state.continent, state.hover, state.mapID = nil, nil, nil
    HideTip()
    for _, layer in pairs(layers) do layer:Hide() end
    if banner then banner:Hide() end
end

function MM:HideCampaign()
    HideLine()
    if self.HideStaff then self:HideStaff() end
end

function MM:RefreshCampaign(mapID, layoutChanged)
    -- (The campaign mode, MapStaff.lua, in place of the line.)
    if self.IsStaffShown and self:IsStaffShown() then return HideLine() end
    local campaign, fronts = Overlord.Campaign, Overlord.Fronts
    if not mapID or not campaign or not fronts or not fronts.CAMPAIGN
        or Overlord.InstanceSuspended or not Overlord.IsInitialized then
        self:HideCampaign()
        return
    end
    local continent, continentID = nil, self:ResolveEKMapID()
    if mapID == continentID then
        continent = "EK"
    else
        continentID = self:ResolveKalimdorMapID()
        if mapID == continentID then continent = "K" end
    end
    local kind, key, minute, what
    if continent then
        -- (nil while the week or the ruleset is not sure: nothing is guessed.)
        key = campaign:Key(continent)
        if not key then
            self:HideCampaign()
            return
        end
    else
        kind, key, minute, what = BannerFor(campaign, mapID)
        if not kind then
            self:HideCampaign()
            return
        end
    end
    local canvas, parent = self:GetWorldMapCanvas()
    local cw, ch = canvas and canvas:GetWidth(), canvas and canvas:GetHeight()
    if not parent or not cw or cw <= 0 or not ch or ch <= 0 then
        self:HideCampaign()
        return
    end
    local iconScale, pathScale = self.GetMapIconScale(), self.GetMapPathOpacityScale()
    if state.painted and not layoutChanged and state.mapID == mapID and state.key == key
        and state.minute == minute and state.parent == parent and state.iconScale == iconScale
        and state.pathScale == pathScale and (state.retryAt == 0 or GetTime() < state.retryAt) then
        return
    end
    -- A tooltip of the line as it was goes with it; the next hover pass writes it again.
    HideTip()
    state.hover, state.continent = nil, nil
    state.revision = state.revision + 1
    state.mapID, state.key, state.minute, state.parent = mapID, key, minute, parent
    state.iconScale, state.pathScale, state.retryAt = iconScale, pathScale, 0
    state.shown = true
    for kindName in pairs(used) do used[kindName] = 0 end
    local painted = true
    if continent then
        if banner then banner:Hide() end
        painted = PaintContinent(continent, continentID, canvas, parent, campaign:State(continent), iconScale, pathScale)
    else
        for _, layer in pairs(layers) do layer:Hide() end
        ShowBanner(parent, BannerText(campaign, kind, what))
    end
    for kindName, pool in pairs(pools) do
        for i = used[kindName] + 1, #pool do pool[i]:Hide() end
    end
    state.painted = painted
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["MapCampaign.lua"] = function()
    return { state = state, nodeX = nodeX, nodeY = nodeY, nodeFront = nodeFront, nodeCity = nodeCity,
        nodeHolder = nodeHolder, nodeOpen = nodeOpen, nodeNear = nodeNear, nodeOf = nodeOf, wayFrom = wayFrom, wayTo = wayTo, frontGeometry = frontGeometry, cityGeometry = cityGeometry,
        cityNames = cityNames, layers = layers, pools = pools, used = used }
end
