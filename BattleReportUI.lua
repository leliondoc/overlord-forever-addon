-- BattleReportUI.lua (2.11.0): the flap of the battles (BattleReport.lua), the fourth panel: hung on
-- the Tools flap (ToolsUI.lua) as that one is on the next objective's, same width, height, ribbon
-- and tab. Open the first time wherever it has room beside the others, then as the player leaves it
-- (its row in the tools, its tab, /ov battles). Drawn as the next objective is: the place and its picture, what we did
-- there, then one card with what its button names. One battle at a time, the arrows go through the
-- others. A child of the Tools flap: hidden, moved and stopped with it. Painted when it shows and at
-- a click, and every five seconds while a battle runs under it.
Overlord = Overlord or {}
local L = Overlord.L or {}
local UI = { REFRESH_SEC = 5, page = "allies", offset = 0 }
Overlord.BattleReportUI = UI

local function T(key, fallback) return L[key] or fallback or key end
local function Clock(at) return date("%H:%M", at) end

local K = {
    SIDE = 18, W = 304, NAME_Y = -110, ART_Y = -150, FOOT = 14,
    ART_MIN = 56, ART_MAX = 124, ART_RATIO = 2.35, -- (the front's picture, as the next objective shows it)
    TEXT_H = 46, ROW_H = 20, ROWS_MIN = 5, ROWS_MAX = 12, CARD_PAD = 8, BTN_H = 26, GAP = 6,
    ICON = "Interface\\Icons\\Ability_DualWield",
}
UI.LAYOUT = K
local GOLD, KILLS = { 0.85, 0.68, 0.20 }, { 1, 0.82, 0.35 }
local frame, tab

local function Color(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

local function SideColor(faction)
    local WK = Overlord.WarRoom.Kit
    return faction == "Horde" and WK.HORDE or WK.ALLY
end

-- ============================================================
-- What the card lists
-- ============================================================

-- { head = } a title, else { name, mid, value, icon(texture) } and their colours.
local PAGES = {}
local function InHK(text) return text .. " (" .. T("WR_HK_SHORT", "HK") .. ")" end

function PAGES.allies(r, out)
    out[1] = { head = InHK(T("BR_ALLIES", "Allies in the battle")) }
    for _, a in ipairs(r.allies) do
        local c = a.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[a.class]
        out[#out + 1] = { name = a.name, color = c and { c.r, c.g, c.b }, mid = a.guild, value = a.kills,
            icon = function(tex) Overlord.UI.SetClassIcon(tex, a.class) end }
    end
    if #out == 1 then out[2] = { none = T("BR_ALLIES_EMPTY", "") } end
end

function PAGES.guilds(r, out)
    out[1] = { head = InHK(T("BR_GUILDS", "Guilds")) }
    for _, g in ipairs(r.guilds or {}) do
        out[#out + 1] = { name = g.guild, value = g.kills, icon = function(tex)
            tex:SetTexture("Interface\\Icons\\INV_Shirt_GuildTabard_01")
            tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end }
    end
    -- (Allies heard, none of them in a guild we know: nothing to say.)
    if #out == 1 and (r.players or 0) == 0 then out[2] = { none = T("BR_ALLIES_EMPTY", "") } end
end

function PAGES.enemies(r, out)
    local foe = SideColor(Overlord.PlayerFaction == "Horde" and "Alliance" or "Horde")
    for _, part in ipairs({ { T("BR_VICTIMS", "You killed"), r.victims }, { T("BR_KILLERS", "Likely killers"), r.killers } }) do
        local list = Overlord.BattleReport.Ranked(part[2])
        if #list > 0 then
            out[#out + 1] = { head = part[1] }
            for _, foeRow in ipairs(list) do
                out[#out + 1] = { name = foeRow.name, color = foe, value = "x" .. foeRow.n }
            end
        end
    end
    if #out == 0 then
        out[1] = { head = T("BR_ENEMIES", "Enemies") }
        out[2] = { none = T("BR_ENEMIES_EMPTY", "") }
    end
end

function PAGES.points(r, out)
    local BR, OP, Z = Overlord.BattleReport, Overlord.Outpost, Overlord.Zones
    out[1] = { head = T("BR_TAKEN", "Points taken") }
    for _, c in ipairs(r.taken) do
        local site = c.site and OP and OP.GetSite and OP:GetSite(c.site)
        out[#out + 1] = { value = Clock(c.at), muted = true, mid = c.guild, midColor = SideColor(c.faction),
            name = c.all and T("BR_WHOLE_FRONT", "The whole front") or site and OP:GetDisplayName(site) or c.zone and BR:PointName(c.zone) or "?",
            icon = Z and Z.ApplyZoneMapIcon and function(tex)
                Z:ApplyZoneMapIcon(tex, Z:GetZoneMapIconAtlas({ owner = c.faction, status = "held" }))
            end }
    end
    if #out == 1 then out[2] = { none = T("BR_TAKEN_EMPTY", "") } end
    local spots = BR.Ranked(r.spots)
    if #spots > 0 then out[#out + 1] = { head = T("BR_AROUND", "Kills by place") } end
    for i = 1, math.min(5, #spots) do out[#out + 1] = { name = BR:PointName(spots[i].name), value = spots[i].n } end
end

function UI.Page(r, page)
    local out = {}
    PAGES[page](r, out)
    return out
end

-- The hours, then what we did, then what our side did.
function UI.Describe(r)
    local WK = Overlord.WarRoom.Kit
    local label = WK.Hex(WK.MUTED)
    return (r.live and "" or date("%d/%m ", r.start)) .. Clock(r.start) .. " - " .. (r.live and T("BR_LIVE", "now") or Clock(r.last))
            .. " (" .. string.format(T("BR_MINUTES", "%d min"), math.max(1, math.floor((r.last - r.start) / 60 + 0.5))) .. ")",
        string.format(T("BR_YOU_LINE", "HK %s, killing blows %s, deaths %s"), WK.Num(r.hk), WK.Num(r.blows), WK.Num(r.deaths)),
        label .. T("BR_SIDE", "Allies") .. "|r  " .. string.format(T("BR_SIDE_LINE", "HK %s, players %s"), WK.Num(r.heard), WK.Num(r.players))
end

-- ============================================================
-- The picture
-- ============================================================

-- Outside the fronts, the game's own map of that zone, as wide as the frame.
local function PaintMap(f, map)
    local A = C_Map
    if not (map and A and A.GetMapArtLayers and A.GetMapArtLayerTextures) then return false end
    local ok, layers = pcall(A.GetMapArtLayers, map)
    local ok2, files = pcall(A.GetMapArtLayerTextures, map, 1)
    local layer = ok and type(layers) == "table" and layers[1]
    if not layer or not ok2 or type(files) ~= "table" or #files == 0 or not ((layer.layerWidth or 0) > 0)
        or not ((layer.tileWidth or 0) > 0) or not ((layer.tileHeight or 0) > 0) then return false end
    local scale, cols = f.art:GetWidth() / layer.layerWidth, math.ceil(layer.layerWidth / layer.tileWidth)
    local w, h = layer.tileWidth * scale, layer.tileHeight * scale
    -- (Its middle.)
    local up = math.max(0, (layer.layerHeight * scale - f.art:GetHeight()) / 2)
    for i = 1, math.max(#files, #f.tiles) do
        local tile = f.tiles[i]
        if not tile and files[i] then
            tile = f.art:CreateTexture(nil, "ARTWORK")
            f.tiles[i] = tile
        end
        if files[i] then
            tile:SetTexture(files[i])
            tile:SetSize(w, h)
            tile:ClearAllPoints()
            tile:SetPoint("TOPLEFT", f.art, "TOPLEFT", (i - 1) % cols * w, up - math.floor((i - 1) / cols) * h)
            tile:Show()
        elseif tile then
            tile:Hide()
        end
    end
    return true
end

local function PaintArt(f, key)
    -- (No battle yet: home's picture, painted too.)
    if f._artKey == (key or "") then return end
    f._artKey = key or ""
    local fronts, map = Overlord.Fronts, key and tonumber(key:match("^#(%d+)$"))
    local mapped = PaintMap(f, map)
    f.picture:SetShown(not mapped)
    if mapped then return end
    for _, tile in ipairs(f.tiles) do tile:Hide() end
    f.picture:SetTexture(key and not map and fronts and fronts:GetFeaturedFrontArtPath(key)
        or fronts and fronts.GetHomeArtPath and fronts:GetHomeArtPath() or nil)
end

-- ============================================================
-- Building it
-- ============================================================

-- What a line of the flap means, on its outer side.
local function SetTip(owner, title, body)
    owner:EnableMouse(true)
    owner:SetScript("OnEnter", function(self)
        if not GameTooltip or not body then return end
        GameTooltip:SetOwner(self, UI.onRight and "ANCHOR_RIGHT" or "ANCHOR_LEFT")
        GameTooltip:AddLine(title, 1, 0.82, 0)
        GameTooltip:AddLine(body, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    owner:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

local function Line(f, font, y, h, side)
    local fs = f:CreateFontString(nil, "OVERLAY", font)
    fs:SetPoint("TOPLEFT", f, "TOPLEFT", K.SIDE + (side or 0), y)
    fs:SetPoint("TOPRIGHT", f, "TOPRIGHT", -K.SIDE - (side or 0), y)
    fs:SetHeight(h)
    fs:SetJustifyH("CENTER")
    fs:SetWordWrap(false)
    return fs
end

-- The game's page arrows: the left one towards the latest battle.
local function Arrow(f, name, step)
    local btn = CreateFrame("Button", nil, f)
    btn:SetSize(28, 28)
    btn:SetPoint(step < 0 and "TOPLEFT" or "TOPRIGHT", f, step < 0 and "TOPLEFT" or "TOPRIGHT", (step < 0 and 1 or -1) * (K.SIDE - 2), K.NAME_Y + 4)
    local path = "Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "Page-"
    btn:SetNormalTexture(path .. "Up")
    btn:SetPushedTexture(path .. "Down")
    btn:SetDisabledTexture(path .. "Disabled")
    btn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    btn:SetScript("OnClick", function() UI:Step(step) end)
    return btn
end

local function CreateRow(card)
    local row = CreateFrame("Frame", nil, card)
    row:SetSize(K.W - 40, K.ROW_H)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(15, 15)
    row.icon:SetPoint("LEFT", row, "LEFT", 0, 0)
    local function Text(font, justify)
        local fs = row:CreateFontString(nil, "OVERLAY", font)
        fs:SetJustifyH(justify)
        fs:SetWordWrap(false)
        return fs
    end
    row.head = Text("GameFontNormal", "CENTER")
    row.head:SetAllPoints()
    Color(row.head, GOLD)
    row.none = Text("GameFontHighlightSmall", "CENTER")
    row.none:SetAllPoints()
    row.value = Text("GameFontHighlight", "RIGHT")
    row.value:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.value:SetWidth(46)
    row.name = Text("GameFontHighlight", "LEFT")
    row.mid = Text("GameFontHighlightSmall", "RIGHT")
    row.mid:SetPoint("RIGHT", row.value, "LEFT", -4, 0)
    row.mid:SetWidth(92)
    return row
end

local function PaintRow(row, item)
    local WK = Overlord.WarRoom.Kit
    row.item = item
    row:SetShown(item ~= nil)
    if not item then return end
    local plain = item.name ~= nil
    row.head:SetText(item.head or "")
    row.none:SetText(item.none or "")
    Color(row.none, WK.MUTED)
    row.icon:SetShown(item.icon ~= nil)
    if item.icon then
        row.icon:SetTexCoord(0, 1, 0, 1)
        row.icon:SetVertexColor(1, 1, 1)
        item.icon(row.icon)
    end
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row, "LEFT", item.icon and 22 or 0, 0)
    if item.mid then
        row.name:SetPoint("RIGHT", row.mid, "LEFT", -4, 0)
    else
        row.name:SetPoint("RIGHT", row.value, "LEFT", -4, 0)
    end
    row.name:SetText(plain and item.name or "")
    Color(row.name, item.color or WK.WHITE)
    row.mid:SetText(plain and item.mid or "")
    -- (No wider than its guild: the name takes the rest.)
    local wide = row.mid.GetUnboundedStringWidth and row.mid:GetUnboundedStringWidth()
    row.mid:SetWidth(wide and math.min(92, math.ceil(wide) + 2) or 92)
    Color(row.mid, item.midColor or WK.MUTED)
    row.value:SetText(plain and (type(item.value) == "number" and WK.Num(item.value) or item.value) or "")
    Color(row.value, item.muted and WK.MUTED or KILLS)
end

local function BuildBody(f)
    f.newer, f.older = Arrow(f, "Prev", -1), Arrow(f, "Next", 1)
    f.name = Line(f, "GameFontNormalLarge", K.NAME_Y, 20, 30)
    Color(f.name, GOLD)
    f.when = Line(f, "GameFontHighlightSmall", K.NAME_Y - 21, 14, 10)

    f.artFrame = Overlord.UI.CreateWC3SubPanel(f, K.W, K.ART_MIN)
    f.artFrame:SetPoint("TOPLEFT", f, "TOPLEFT", K.SIDE, K.ART_Y)
    SetTip(f.artFrame, T("BR_TITLE", "Your battles"), T("BR_ABOUT", nil))
    f.art = CreateFrame("Frame", nil, f.artFrame)
    f.art:SetPoint("CENTER", f.artFrame, "CENTER", 0, 0)
    f.art:SetWidth(K.W - 8)
    if f.art.SetClipsChildren then f.art:SetClipsChildren(true) end
    f.picture = f.art:CreateTexture(nil, "ARTWORK")
    f.picture:SetAllPoints()
    f.tiles = {}

    f.you = Line(f, "GameFontHighlight", 0, 18)
    f.side = Line(f, "GameFontHighlightSmall", 0, 14)
    f.empty = Line(f, "GameFontHighlight", 0, 90, 10)
    f.empty:SetWordWrap(true)
    f.empty:SetJustifyV("TOP")
    f.empty:SetText(T("BR_EMPTY", ""))

    f.card = Overlord.UI.CreateWC3SubPanel(f, K.W, K.ROWS_MIN * K.ROW_H + 2 * K.CARD_PAD)
    f.card:EnableMouseWheel(true)
    f.card:SetScript("OnMouseWheel", function(_, delta)
        UI.offset = UI.offset - (delta > 0 and 1 or -1)
        UI:PaintCard()
    end)
    f.rows = {}
    for i = 1, K.ROWS_MAX do
        f.rows[i] = CreateRow(f.card)
        f.rows[i]:SetPoint("TOPLEFT", f.card, "TOPLEFT", 18, -K.CARD_PAD - (i - 1) * K.ROW_H)
    end
    -- (More of them above, or below.)
    f.up, f.down = Overlord.LeaderboardUI.Kit.Indicators(f.card, f.card)

    f.pages = {}
    for i, page in ipairs({ { "allies", T("BR_SIDE", "Allies") }, { "guilds", T("BR_GUILDS", "Guilds") },
        { "enemies", T("BR_ENEMIES", "Enemies") }, { "points", T("BR_TAKEN", "Points taken") } }) do
        local btn = Overlord.UI.CreateWC3Button(f, (K.W - K.GAP) / 2, K.BTN_H, page[2], function(self)
            UI.page, UI.offset = self.page, 0
            UI:Refresh()
        end)
        btn.page = page[1]
        local right, low = i % 2 == 0, i > 2
        btn:SetPoint(right and "BOTTOMRIGHT" or "BOTTOMLEFT", f, right and "BOTTOMRIGHT" or "BOTTOMLEFT",
            right and -K.SIDE or K.SIDE, K.FOOT + (low and 0 or K.BTN_H + 4))
        f.pages[i] = btn
    end
end

function UI:CreateFrame()
    local tools = Overlord.ToolsUI and Overlord.ToolsUI.frame
    if frame or not tools then return frame end
    if not (Overlord.WarRoom and Overlord.WarRoom.Kit and Overlord.LeaderboardUI and Overlord.LeaderboardUI.Kit) then return nil end
    local f = CreateFrame("Frame", "OverlordBattleReportFrame", tools, "BackdropTemplate")
    f:Hide()
    f:SetWidth(Overlord.ToolsUI.LAYOUT.W)
    f:SetFrameLevel(tools:GetFrameLevel() + 20)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    Overlord.UI.ApplyWoodDialogBackdrop(f)
    f.under = Overlord.ToolsUI.BuildUnder(f)
    Overlord.ToolsUI.BuildTitle(f, T("BR_TITLE", "Your battles"), K.ICON)
    BuildBody(f)
    f:SetScript("OnShow", function()
        UI.pick = nil
        UI:Refresh()
        UI:StartTicker()
        Overlord.ToolsUI:RefreshOpen()
    end)
    f:SetScript("OnHide", function()
        UI:StopTicker()
        Overlord.ToolsUI:RefreshOpen()
    end)
    frame, UI.frame = f, f
    return f
end

-- As tall as the flap it hangs on: whole rows for the card, the rest for the picture.
function UI:ApplyHeight(height)
    if not frame or frame._height == height then return end
    frame._height = height
    frame:SetHeight(height)
    local buttons = K.FOOT + 2 * K.BTN_H + 4 + K.GAP
    local free = height + K.ART_Y - K.TEXT_H - buttons - 2 * K.CARD_PAD
    local rows = math.max(K.ROWS_MIN, math.min(K.ROWS_MAX, math.floor((free - 100) / K.ROW_H)))
    local art = math.max(K.ART_MIN, math.min(K.ART_MAX, free - rows * K.ROW_H))
    self.fit = rows
    frame.artFrame:SetHeight(art)
    frame.art:SetHeight(art - 8)
    -- (Cut, never squeezed.)
    local part = math.min(1, (art - 8) * K.ART_RATIO / (K.W - 8))
    frame.picture:SetTexCoord(0, 1, 0.5 - part / 2, 0.5 + part / 2)
    frame._artKey = nil
    local top = K.ART_Y - art - 7
    for fs, y in pairs({ [frame.you] = top, [frame.side] = top - 18, [frame.empty] = top - 8 }) do
        local side = fs == frame.empty and 10 or 0
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", frame, "TOPLEFT", K.SIDE + side, y)
        fs:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -K.SIDE - side, y)
    end
    frame.card:SetHeight(rows * K.ROW_H + 2 * K.CARD_PAD)
    frame.card:ClearAllPoints()
    frame.card:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", K.SIDE, buttons)
    self:Refresh()
end

function UI:PaintCard()
    local f, items = frame, self.shown and UI.Page(self.shown, self.page) or {}
    local last = math.max(0, #items - self.fit)
    self.offset = math.max(0, math.min(self.offset, last))
    for i, row in ipairs(f.rows) do PaintRow(row, i <= self.fit and items[self.offset + i] or nil) end
    f.up:SetShown(self.offset > 0)
    f.down:SetShown(self.offset < last)
end

function UI:Paint()
    local f, BR = frame, Overlord.BattleReport
    local list, at = BR:List(), 1
    -- (The one running may not be the one read: it ends under our eyes all the same.)
    self.liveListed = list[1] ~= nil and list[1].live == true
    for i, r in ipairs(list) do if r.start == self.pick then at = i end end
    local r = list[at]
    self.shown, self.at, self.count = r, at, #list
    -- Another battle: its list from the top.
    if (r and r.start) ~= self.painted then self.painted, self.offset = r and r.start, 0 end
    f.name:SetText(r and BR:PlaceName(r.key) or T("BR_TITLE", "Your battles"))
    local when, you, side = "", "", ""
    if r then when, you, side = UI.Describe(r) end
    f.when:SetText(when)
    Color(f.when, r and r.live and Overlord.WarRoom.Kit.ORANGE or Overlord.WarRoom.Kit.MUTED)
    f.you:SetText(you)
    f.side:SetText(side)
    f.empty:SetShown(r == nil)
    f.card:SetShown(r ~= nil)
    f.newer:SetShown(#list > 1)
    f.older:SetShown(#list > 1)
    f.newer:SetEnabled(at > 1)
    f.older:SetEnabled(at < #list)
    for _, btn in ipairs(f.pages) do
        btn:SetShown(r ~= nil)
        Overlord.UI.SetWC3ButtonActive(btn, btn.page == self.page)
    end
    PaintArt(f, r and r.key)
    self:PaintCard()
end

-- The battle before or after this one. (On the latest, the flap follows the next ones.)
function UI:Step(step)
    local list = Overlord.BattleReport:List()
    local at = math.max(1, math.min(#list, (self.at or 1) + step))
    self.pick = at > 1 and list[at].start or nil
    self:Refresh()
end

function UI:Refresh()
    if not self:IsShown() then return end
    local ok, err = pcall(self.Paint, self)
    if not ok and geterrorhandler and err ~= self._lastError then
        self._lastError = err
        geterrorhandler()(err)
    end
end

function UI:StopTicker()
    if self.ticker then self.ticker:Cancel() end
    self.ticker = nil
end

function UI:StartTicker()
    self:StopTicker()
    if not (C_Timer and C_Timer.NewTicker) then return end
    self.ticker = C_Timer.NewTicker(self.REFRESH_SEC, function()
        -- (Only a battle in progress changes under our eyes, or one that just ended.)
        local data = OverlordCharDB and OverlordCharDB.battles
        if data and data.open or UI.liveListed then UI:Refresh() end
    end)
end

-- ============================================================
-- Beside the tools
-- ============================================================

-- What the player chose: true, false, or nil when never touched.
local function Chosen()
    return OverlordDB and OverlordDB.config and OverlordDB.config.battlesExpanded
end

-- Called by the Tools flap each time it takes its place (ToolsUI:Place). beyond: room on its outer
-- side; across: none there, but some on the right of the panel. With neither, this flap comes over
-- the tools, same width and height, and gives them back when it is folded: only once the player
-- asked for it, never by itself. low: the tools stand on the next objective's flap, their own tab is
-- in the middle of the edge.
function UI:Dock(tools, main, onRight, beyond, across, low)
    if not tab then
        tab = Overlord.UI.CreateFlapTab(tools, "OverlordBattlesToggle", Overlord.ToolsUI.LAYOUT.TAB_W, Overlord.ToolsUI.LAYOUT.TAB_H,
            function() UI:Toggle() end, function() return T("BR_TITLE", "Your battles") end, 60)
        tab:SetClampedToScreen(true)
        self.tab = tab
    end
    across = across and not beyond
    local chosen, seam = Chosen(), Overlord.ToolsUI.LAYOUT.SPINE
    self.onRight, self.instead = onRight or across, not beyond and not across
    local open = chosen == true or chosen == nil and not self.instead
    if open then self:CreateFrame() end
    tab:ClearAllPoints()
    if across then
        tab:SetPoint("CENTER", main, "RIGHT", -seam, 0)
    elseif onRight then
        tab:SetPoint("CENTER", tools, "RIGHT", -seam, 0)
    else
        tab:SetPoint("CENTER", tools, "LEFT", seam, low and Overlord.ToolsUI.LAYOUT.TAB_LOW or 0)
    end
    tab.Paint(open and frame ~= nil, self.onRight and "RIGHT" or "LEFT")
    if not frame then return end
    frame:ClearAllPoints()
    if self.instead then
        frame:SetPoint("TOPRIGHT", tools, "TOPRIGHT", 0, 0)
    elseif self.onRight then
        frame:SetPoint("TOPLEFT", across and main or tools, "TOPRIGHT", -seam, 0)
    else
        frame:SetPoint("TOPRIGHT", tools, "TOPLEFT", seam, 0)
    end
    frame.under:SetShown(self.instead)
    self:ApplyHeight(tools:GetHeight())
    frame:SetShown(open)
end

-- The panels at both ends of the row, once this one is counted (ToolsUI:Ends).
function UI:Ends(leftmost, rightmost)
    if not frame or not frame:IsShown() or self.instead then return leftmost, rightmost end
    if self.onRight then return leftmost, frame end
    return frame, rightmost
end

-- Its row in the tools, its tab, /ov battles: the tools and the panel are shown with it.
function UI:Toggle()
    local open = not self:IsShown()
    if open and not Overlord.ToolsUI:IsShown() and not Overlord.ToolsUI:Open() then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.battlesExpanded = open
    Overlord.ToolsUI:Place()
    if open and Overlord.PlayPanelOpenSound then
        Overlord:PlayPanelOpenSound()
    elseif not open and Overlord.PlayPanelCloseSound then
        Overlord:PlayPanelCloseSound()
    end
end

function UI:IsShown() return frame ~= nil and frame:IsVisible() and true or false end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["BattleReportUI.lua"] = function() return { frame = frame, tab = tab, K = K } end
