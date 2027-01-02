-- CampaignUI.lua (3.0.0): the Campaign window, opened from the Tools (/ov campaign).
--
-- The road of each continent, from the Horde's city to the Alliance's, painted with the pictures of
-- its fronts: what each side holds, the front open now, the next one, the city at the end. Under
-- them the diary of the week (CampaignLog.lua).
--   * No network, no OnUpdate: read from Campaign.lua, the map and the city leaders; one 1 s ticker
--     while shown; hidden in instances.
Overlord = Overlord or {}
local L = Overlord.L or {}
local UI = Overlord.CampaignUI or {}
Overlord.CampaignUI = UI

-- (FORK: the room where two roads part. SPLIT: from one of them to the other.)
local TILE_W, TILE_H, GAP, CITY, FORK, SPLIT = 104, 68, 8, 68, 20, 100
local PAD, PANE_W, HEAD = 18, 6 * 104 + 2 * 68 + 7 * 8 + 20, 82
local ROAD_H, DIARY_ROWS, ROW_H = 132, 8, 24
local FRAME_W, FRAME_H = PANE_W + 2 * PAD, HEAD + 2 * ROAD_H + SPLIT + 32 + 28 + 4 + DIARY_ROWS * ROW_H + 8 + 26 + PAD
-- The leader of each city: his painted head (CityBosses.lua).
local HEAD_ART = {}
for map, boss in pairs(Overlord.CityBosses and Overlord.CityBosses.mainByMap or {}) do HEAD_ART[map] = Overlord.CityBosses.HEADS[boss.key] end
local EDGE = { bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
    insets = { left = 2, right = 2, top = 2, bottom = 2 } }
local SWORDS = "Interface\\Icons\\Ability_DualWield"
local CREST = { Alliance = "Interface\\Timer\\Alliance-Logo", Horde = "Interface\\Timer\\Horde-Logo" }

local function T(key) return L[key] or key end
local function Kit() return Overlord.WarRoom and Overlord.WarRoom.Kit end
local function Now() return Overlord.ServerNow() end
local function InInstance() return Overlord.InstanceSuspended or (IsInInstance and IsInInstance()) and true or false end
local function FrontName(id) return Overlord.Fronts:GetFeaturedFrontDisplayName(id) or id end
local function CityName(map) return Overlord.CityBosses:CityName(map) end
local function Side(faction) return faction == "Horde" and (FACTION_HORDE or "Horde") or (FACTION_ALLIANCE or "Alliance") end
local function Clock(sec)
    sec = math.max(0, math.floor(sec))
    if sec >= 3600 then return string.format("%d:%02d:%02d", math.floor(sec / 3600), math.floor(sec % 3600 / 60), sec % 60) end
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end
UI.HEAD_ART, UI.Clock = HEAD_ART, Clock
local function Hour(at) return date("%H:%M", at) end

-- ---------------------------------------------------------------- what a road shows (pure reading)

-- The points of a front held by each side: Alliance, Horde.
function UI:Points(frontId)
    local front, a, h = Overlord.Fronts:GetFront(frontId), 0, 0
    for _, zone in ipairs(front and front.zones or {}) do
        -- (A point under attack is still the one's who held it.)
        local owner = Overlord.Zones:GetPointSide(zone)
        if owner == "Alliance" then a = a + 1 elseif owner == "Horde" then h = h + 1 end
    end
    return a, h
end

-- The tiles of a continent, the Horde's city first: { { city, side, siege } , { frontId, open, next, holder }... },
-- each with its place: x, and row where the roads part (1: the first road; nil: all of them). Then the state,
-- the width and the number of rows.
function UI:Road(c)
    local C = Overlord.Campaign
    local state = C and C:State(c)
    if not state then return nil end
    local roads, near = C:Roads(c), {}
    for pass = 1, 2 do
        local id = pass == 1 and state.front or pass == 2 and state.other
        for side = 1, id and 2 or 0 do
            local first, second = C:Leads(id, side == 1 and "Horde" or "Alliance")
            if first then near[first] = true end
            if second then near[second] = true end
        end
    end
    local tiles, x, wide = {}, 0, 0
    local function Add(d, row)
        d.x, d.row = x, row
        x = x + (d.city and CITY or TILE_W) + GAP
        if x - GAP > wide then wide = x - GAP end
        tiles[#tiles + 1] = d
    end
    local function Front(id, row)
        Add({ frontId = id, open = C.IsOpen(state, id), next = near[id] == true, holder = C:Holder(id) }, row)
    end
    Add({ city = roads[1].Horde, side = "Horde", siege = state.side == "Horde" })
    local shared = 0
    while roads[1].fronts[shared + 1] do
        for _, road in ipairs(roads) do
            if road.fronts[shared + 1] ~= roads[1].fronts[shared + 1] then shared = -shared - 1 break end
        end
        if shared < 0 then shared = -shared - 1 break end
        shared = shared + 1
        Front(roads[1].fronts[shared])
    end
    local fork = x + (#roads > 1 and FORK or 0)
    for r, road in ipairs(roads) do
        x = fork
        for i = shared + 1, #road.fronts do Front(road.fronts[i], #roads > 1 and r or nil) end
        Add({ city = road.Alliance, side = "Alliance", siege = state.city == road.Alliance }, #roads > 1 and r or nil)
    end
    return tiles, state, wide, #roads, #roads > 1 and fork or nil
end

-- "Leader slain: back to Arathi. City held: back to Loch Modan": where the war goes after a siege; nil: none.
function UI:ThenText(c)
    local fell, held, orThere = Overlord.Campaign:AfterSiege(c)
    if not fell then return nil end
    return string.format(T("CAMPAIGN_UI_THEN_FELL"), FrontName(fell))
        .. (held and "\n" .. string.format(T("CAMPAIGN_UI_THEN_HELD"), Overlord.Fronts:EitherName(held, orThere)) or "")
end

-- The sentence over a road.
function UI:StateText(c, state)
    if not state then return T("CAMPAIGN_UI_UNKNOWN") end
    local K = Kit()
    if state.city then
        return K.Hex(K.ORANGE) .. string.format(T("CAMPAIGN_UI_SIEGE"), CityName(state.city), Clock(state.to - Now())) .. "|r"
    end
    -- The hour first; then who can assault what, or what it still takes. No hour the reset comes before.
    local gate, text = Overlord.Campaign:AssaultHour(state.front), ""
    if gate and Now() < gate then
        text = string.format(T("CAMPAIGN_UI_GATE"), Hour(gate))
    elseif gate then
        local side, capital = Overlord.CampaignLog:Storming(state.front)
        if not side and state.other then side, capital = Overlord.CampaignLog:Storming(state.other) end
        local zone = side and Overlord.Fronts:GetZone(capital)
        text = zone and string.format(T("WR_ASSAULT_OPEN"), K.Hex(K.SideColor(side)) .. Side(side) .. "|r" .. K.Hex(K.ORANGE), zone.name or "")
            or T("CAMPAIGN_UI_GATE_OPEN")
        if zone then text = K.Hex(K.ORANGE) .. text .. "|r" end
    end
    local function Score(id)
        local a, h = self:Points(id)
        return string.format("%s%s%d|r - %s%d|r   ", state.other and FrontName(id) .. "  " or "", K.Hex(K.ALLY), a, K.Hex(K.HORDE), h)
    end
    return Score(state.front) .. (state.other and Score(state.other) or "") .. text
end

-- ---------------------------------------------------------------- pieces

local function TileTip(tile)
    local d = tile.data
    if not d or not GameTooltip then return end
    local C, K = Overlord.Campaign, Kit()
    GameTooltip:SetOwner(tile, "ANCHOR_TOP")
    GameTooltip:AddLine(d.city and CityName(d.city) or FrontName(d.frontId), 1, 0.82, 0)
    if d.siege then
        GameTooltip:AddLine(string.format(T(d.side == Overlord.PlayerFaction and "CAMPAIGN_UI_TIP_DEFEND" or "CAMPAIGN_UI_TIP_KILL"),
            Overlord.CityBosses:LeaderName(d.city)), 1, 1, 1, true)
        local after = UI:ThenText(tile.continent)
        if after then GameTooltip:AddLine(after, K.MUTED[1], K.MUTED[2], K.MUTED[3]) end
    elseif d.city then
        local gate = C:GateOf(d.city)
        if gate then GameTooltip:AddLine(string.format(T("CAMPAIGN_TIP_CITY"), FrontName(gate)), 1, 1, 1, true) end
    else
        local a, h = UI:Points(d.frontId)
        if d.open then
            GameTooltip:AddDoubleLine(Side("Alliance"), a, K.ALLY[1], K.ALLY[2], K.ALLY[3], 1, 1, 1)
            GameTooltip:AddDoubleLine(Side("Horde"), h, K.HORDE[1], K.HORDE[2], K.HORDE[3], 1, 1, 1)
        elseif d.holder then
            local col = K.SideColor(d.holder)
            GameTooltip:AddLine(string.format(T("CAMPAIGN_UI_HELD"), Side(d.holder)), col[1], col[2], col[3])
        end
        local side, first, second = C:OpensAfter(d.frontId)
        if d.next and side then
            GameTooltip:AddLine(string.format(T("CAMPAIGN_TIP_NEXT"), Side(side), Overlord.Fronts:EitherName(first, second)), 1, 1, 1, true)
        end
        local wins = { Alliance = 0, Horde = 0 }
        for _, win in ipairs(C:Victories()) do
            if win.frontId == d.frontId then wins[win.faction] = wins[win.faction] + 1 end
        end
        GameTooltip:AddLine(string.format(T("CAMPAIGN_UI_WINS"), wins.Alliance, wins.Horde), K.MUTED[1], K.MUTED[2], K.MUTED[3])
        GameTooltip:AddLine(T("CAMPAIGN_UI_CLICK"), K.MUTED[1], K.MUTED[2], K.MUTED[3])
    end
    GameTooltip:Show()
end

local function CreateTile(road)
    local tile = CreateFrame("Button", nil, road, "BackdropTemplate")
    tile.continent = road.continent
    tile:SetBackdrop(EDGE)
    tile:SetBackdropColor(0, 0, 0, 1)
    tile.art = tile:CreateTexture(nil, "ARTWORK")
    tile.art:SetPoint("TOPLEFT", 3, -3)
    tile.art:SetPoint("BOTTOMRIGHT", -3, 3)
    tile.shade = tile:CreateTexture(nil, "ARTWORK", nil, 1)
    tile.shade:SetAllPoints(tile.art)
    tile.crest = tile:CreateTexture(nil, "OVERLAY")
    tile.crest:SetSize(30, 30)
    tile.crest:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -1, 1)
    tile.swords = tile:CreateTexture(nil, "OVERLAY")
    tile.swords:SetSize(22, 22)
    tile.swords:SetPoint("TOP", tile, "TOP", 0, 9)
    tile.swords:SetTexture(SWORDS)
    tile.swords:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local round = tile:CreateMaskTexture()
    round:SetAllPoints(tile.swords)
    round:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    tile.swords:AddMaskTexture(round)
    tile.name = tile:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    tile.name:SetPoint("TOP", tile, "BOTTOM", 0, -3)
    -- (A long name takes two lines.)
    tile.name:SetWordWrap(true)
    tile.name:SetMaxLines(2)
    local hl = tile:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(tile.art)
    hl:SetColorTexture(1, 0.9, 0.6, 0.12)
    tile:SetScript("OnEnter", TileTip)
    tile:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    tile:SetScript("OnClick", function(self)
        if self.data and self.data.frontId and Overlord.WarRoom then Overlord.WarRoom:FocusFront(self.data.frontId) end
    end)
    return tile
end

local function PaintTile(tile, d)
    local K = Kit()
    tile.data = d
    local lit = d.open or d.siege
    if d.city then
        tile.art:SetTexture(HEAD_ART[d.city])
        tile.art:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    else
        tile.art:SetTexture(Overlord.Fronts:GetFeaturedFrontArtPath(d.frontId))
        tile.art:SetTexCoord(0.12, 0.88, 0, 1)
    end
    -- Ours, theirs: under each side's colour. The front of the moment alone keeps the day's light.
    local col = d.holder and K.SideColor(d.holder) or nil
    tile.shade:SetShown(not lit)
    if col then
        tile.shade:SetColorTexture(col[1] * 0.45, col[2] * 0.45, col[3] * 0.45, d.next and 0.38 or 0.58)
    else
        tile.shade:SetColorTexture(0, 0, 0, 0.35)
    end
    local edge = lit and { 1, 0.82, 0.25 } or K.SideColor(d.holder or d.side)
    tile:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
    tile.crest:SetShown(d.holder ~= nil)
    if d.holder then tile.crest:SetTexture(CREST[d.holder]) end
    tile.swords:SetShown(lit == true)
    tile.name:SetText(d.city and CityName(d.city) .. "\n" .. K.Hex(K.MUTED) .. Overlord.CityBosses:LeaderName(d.city) .. "|r"
        or FrontName(d.frontId))
    local c = lit and K.GOLD or K.SOFT
    tile.name:SetTextColor(c[1], c[2], c[3])
end

local function BuildRoad(f, c, top)
    local K = Kit()
    local road = CreateFrame("Frame", nil, f)
    road.continent = c
    road:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -top)
    road:SetSize(PANE_W, ROAD_H + (c == "EK" and SPLIT or 0))
    road.title = road:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    road.title:SetPoint("TOPLEFT", road, "TOPLEFT", 2, -4)
    road.title:SetTextColor(K.GOLD[1], K.GOLD[2], K.GOLD[3])
    road.title:SetText(T(c == "EK" and "CAMPAIGN_UI_EK" or "CAMPAIGN_UI_K"))
    road.state = road:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    road.state:SetPoint("TOPRIGHT", road, "TOPRIGHT", -2, -6)
    road.state:SetJustifyH("RIGHT")
    road.tiles = {}
    -- From the last front all share to the first of each road.
    road.ways = {}
    for i = 1, 4 do
        road.ways[i] = road:CreateTexture(nil, "ARTWORK")
        road.ways[i]:SetColorTexture(0.62, 0.48, 0.22, 1)
        road.ways[i]:Hide()
    end
    return road
end

local function PaintRoad(road)
    local tiles, state, wide, rows, fork = UI:Road(road.continent)
    road.state:SetText(UI:StateText(road.continent, state))
    local count = tiles and #tiles or 0
    local left = math.floor((PANE_W - (wide or 0)) / 2)
    for i = 1, math.max(count, #road.tiles) do
        local tile = road.tiles[i]
        if i > count then
            tile:Hide()
        else
            if not tile then tile = CreateTile(road) road.tiles[i] = tile end
            local d = tiles[i]
            local w = d.city and CITY or TILE_W
            tile:SetSize(w, TILE_H)
            tile:ClearAllPoints()
            tile:SetPoint("TOPLEFT", road, "TOPLEFT", left + d.x, -36 - ((d.row or (rows + 1) / 2) - 1) * SPLIT)
            tile.name:SetWidth(w + GAP - 2)
            PaintTile(tile, d)
            tile:Show()
        end
    end
    for i, way in ipairs(road.ways) do
        way:SetShown(fork ~= nil)
        if fork then
            -- (One from the shared road, one down the middle, one to each road.)
            local x, mid, y = left + fork - (GAP + FORK), (GAP + FORK) / 2, -36 - TILE_H / 2
            way:ClearAllPoints()
            way:SetSize(i == 2 and 2 or mid, i == 2 and SPLIT + 2 or 2)
            way:SetPoint("TOPLEFT", road, "TOPLEFT", x + (i == 1 and 0 or mid), y + 1 - (i == 1 and SPLIT / 2 or i == 4 and SPLIT or 0))
        end
    end
end

-- ---------------------------------------------------------------- the diary

local function When(at)
    return at and date("%d/%m %H:%M", at) or T("CAMPAIGN_UI_NO_DATE")
end

local function FillDiary(row, d)
    local K = Kit()
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local text, by, color = "", "", K.WHITE
    if d.kind == "won" then
        row.icon:SetTexture(Overlord.Fronts:GetFeaturedFrontArtPath(d.frontId))
        row.icon:SetTexCoord(0.25, 0.75, 0, 1)
        text = string.format(T("CAMPAIGN_UI_ROW_WON"), K.Hex(K.SideColor(d.faction)) .. Side(d.faction) .. "|r", FrontName(d.frontId))
        by = d.name and (d.guild and d.name .. "  " .. K.Hex(K.MUTED) .. "<" .. d.guild .. ">|r" or d.name) or ""
    elseif d.kind == "siege" then
        row.icon:SetTexture(HEAD_ART[d.city])
        text = string.format(T("CAMPAIGN_UI_ROW_SIEGE"), CityName(d.city), K.Hex(K.SideColor(d.faction)) .. Side(d.faction) .. "|r")
        -- (Its clock runs over the road.)
        by = d.live and string.format(T("CAMPAIGN_UI_LIVE"), Hour(d.to)) or d.fell ~= nil and T(d.fell and "CAMPAIGN_UI_FELL" or "CAMPAIGN_UI_HELD_OUT") or ""
        color = d.live and K.ORANGE or K.WHITE
    else
        local slain = Overlord.CityBosses.byId[d.boss]
        row.icon:SetTexture(slain and Overlord.CityBosses.HEADS[slain.key] or "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01")
        text = string.format(T("CAMPAIGN_UI_ROW_LEADER"), Overlord.CityBosses:Name(d.boss))
        local CB = Overlord.CityBosses
        by = CB.ByText and CB:ByText(d.kill) or d.kill.guild and "<" .. d.kill.guild .. ">" or ""
        color = K.GOLD
    end
    local function Cell(i, value, c)
        row.cells[i]:SetText(value)
        row.cells[i]:SetTextColor(c[1], c[2], c[3])
    end
    Cell(1, When(d.at), K.MUTED)
    Cell(2, text, color)
    Cell(3, by, K.SOFT)
    Cell(4, d.hk and d.hk > 0 and d.hk or "", K.GREEN)
end

local function DiaryTip(owner, d)
    -- (Every guild of that assault, as in the War Room.)
    if d.kind == "leader" then return Overlord.WarRoom:ShowKillsTooltip(owner, d.boss, { d.kill }) end
    if not GameTooltip or not (d.hk and d.hk > 0) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:AddLine(string.format(T("CAMPAIGN_UI_TIP_HK"), d.hk), 1, 1, 1, true)
    GameTooltip:Show()
end

-- ---------------------------------------------------------------- the window

function UI:CreateWindow()
    if self.frame then return self.frame end
    local K = Kit()
    if not (CreateFrame and K and K.Table and Overlord.LeaderboardUI and Overlord.LeaderboardUI.Kit) then return nil end
    local OUI = Overlord.UI or {}
    local f = CreateFrame("Frame", "OverlordCampaignFrame", UIParent, "BackdropTemplate")
    f:SetSize(FRAME_W, FRAME_H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 24)
    if OUI.ApplyWoodDialogBackdrop then OUI.ApplyWoodDialogBackdrop(f) end
    f:SetFrameStrata("HIGH")
    f:SetFrameLevel(50)
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(frame) frame:StartMoving() end)
    f:SetScript("OnDragStop", function(frame) frame:StopMovingOrSizing() end)
    f:Hide()
    if UISpecialFrames then tinsert(UISpecialFrames, "OverlordCampaignFrame") end
    f:SetScript("OnHide", function()
        UI:StopTicker()
        if Overlord.ToolsUI and Overlord.ToolsUI.RefreshOpen then Overlord.ToolsUI:RefreshOpen() end
    end)
    local solid = CreateFrame("Frame", nil, f)
    solid:SetPoint("TOPLEFT", 6, -6)
    solid:SetPoint("BOTTOMRIGHT", -6, 6)
    solid:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
    local fill = solid:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.03, 0.025, 0.02, 1)
    K.BuildPerksCrown(f)
    if OUI.AttachOpenFade then OUI.AttachOpenFade(f) end
    if OUI.BindEscapeClose then OUI.BindEscapeClose(f, function() UI:Hide() end) end
    local close = OUI.CreateWC3CloseButton and OUI.CreateWC3CloseButton(f, function() UI:Hide() end)
        or CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    close:SetFrameLevel(f:GetFrameLevel() + 10)
    local title = f:CreateFontString(nil, "OVERLAY", _G["Fancy24Font"] and "Fancy24Font" or "GameFontNormalLarge")
    title:SetPoint("TOP", f, "TOP", 0, -46)
    title:SetText(T("CAMPAIGN_UI_TITLE"))
    title:SetTextColor(K.GOLD[1], K.GOLD[2], K.GOLD[3])
    f.roads = { BuildRoad(f, "K", HEAD), BuildRoad(f, "EK", HEAD + ROAD_H) }
    f.diary = K.Table.New(f, {
        x = PAD, y = -(HEAD + 2 * ROAD_H + SPLIT), w = PANE_W, rows = DIARY_ROWS, rowH = ROW_H,
        title = T("CAMPAIGN_UI_DIARY"), empty = T("CAMPAIGN_UI_EMPTY"), icon = { x = 104, size = 18 },
        columns = {
            { x = 12, w = 88, text = T("CAMPAIGN_UI_COL_WHEN"), font = "GameFontHighlightSmall" },
            { x = 130, w = 330, text = T("CAMPAIGN_UI_COL_EVENT") },
            { x = 466, w = 290, text = T("CAMPAIGN_UI_COL_BY"), font = "GameFontHighlight" },
            { x = 762, w = 60, text = T("CAMPAIGN_UI_COL_HK"), justify = "CENTER" },
        },
        fill = FillDiary, tip = DiaryTip,
    })
    f.mine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.mine:SetPoint("BOTTOM", f, "BOTTOM", 0, PAD - 2)
    self.frame = f
    return f
end

function UI:Paint()
    local f = self.frame
    if not f or not f:IsShown() then return end
    for _, road in ipairs(f.roads) do PaintRoad(road) end
    local CL = Overlord.CampaignLog
    local rows = CL:Rows()
    f.diary:Paint(rows)
    local fronts, sieges, hk = CL:Ours(rows)
    f.mine:SetText(fronts + sieges + hk > 0 and string.format(T("CAMPAIGN_UI_MINE"), fronts, sieges, hk)
        or CL:LastWeekText() or T("CAMPAIGN_UI_MINE_NONE"))
end

-- Every second the clocks only; the rest every fifth second and as soon as the line moves.
function UI:Beat()
    local f, C = self.frame, Overlord.Campaign
    self.beat = (self.beat or 0) + 1
    local key = (C:Key("EK") or "") .. (C:Key("K") or "")
    if key ~= self.key or self.beat % 5 == 0 then
        self.key = key
        return self:Paint()
    end
    for _, road in ipairs(f.roads) do road.state:SetText(self:StateText(road.continent, C:State(road.continent))) end
end

function UI:StopTicker()
    if self.ticker then self.ticker:Cancel() end
    self.ticker = nil
end

function UI:Show()
    if InInstance() then
        Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. (L.WR_ERR_INSTANCE or L.DISABLED_IN_INSTANCE or ""))
        return
    end
    local f = self:CreateWindow()
    if not f then return end
    local scale = Overlord.UI and Overlord.UI.GetEffectiveUiScale and Overlord.UI:GetEffectiveUiScale() or 1
    local high, wide = UIParent:GetHeight() or 0, UIParent:GetWidth() or 0
    if high > 100 then scale = math.min(scale, (high - 24) / FRAME_H) end
    if wide > 100 then scale = math.min(scale, (wide - 24) / FRAME_W) end
    f:SetScale(scale)
    f:Show()
    f:Raise()
    if Overlord.PlayPanelOpenSound then Overlord:PlayPanelOpenSound() end
    if Overlord.SideBoards then pcall(Overlord.SideBoards.Opened, Overlord.SideBoards, "B") end
    self:Paint()
    self:StopTicker()
    self.ticker = C_Timer.NewTicker(1, function()
        if f:IsShown() and not InInstance() then pcall(UI.Beat, UI) else UI:StopTicker() end
    end)
    if Overlord.ToolsUI and Overlord.ToolsUI.RefreshOpen then Overlord.ToolsUI:RefreshOpen() end
end

function UI:Hide()
    self:StopTicker()
    if self:IsShown() then
        if Overlord.PlayPanelCloseSound then Overlord:PlayPanelCloseSound() end
        self.frame:Hide()
    end
end

function UI:Toggle() if self:IsShown() then self:Hide() else self:Show() end end
function UI:IsShown() return self.frame ~= nil and self.frame:IsShown() == true end
function UI:OnInstanceSuspend() self:Hide() end

-- The line of its row in the Tools: the war of the continent we stand on.
function UI:ToolLine()
    local C = Overlord.Campaign
    local c = C and (Overlord:GetPlayerContinent() or "EK")
    local state = c and C:State(c)
    if not state then return T("CAMPAIGN_UI_DESC") end
    if state.city then return string.format(T("CAMPAIGN_UI_SIEGE"), CityName(state.city), Clock(state.to - Now())) end
    local gate, K = C:AssaultHour(state.front), Kit()
    local name = Overlord.Fronts:EitherName(state.front, state.other)
    if gate and Now() < gate then return string.format(T("CAMPAIGN_UI_TOOL"), name, Hour(gate)) end
    if state.other then return name end
    local a, h = self:Points(state.front)
    return name .. ": " .. (K and K.Hex(K.ALLY) .. a .. "|r - " .. K.Hex(K.HORDE) .. h .. "|r" or a .. " - " .. h)
end

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["CampaignUI.lua"] = function() return { UI = UI, HEAD_ART = HEAD_ART } end
