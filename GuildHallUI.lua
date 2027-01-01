-- GuildHallUI.lua: the guild window (2.9.2), opened by the panel's Guild button (/ov myguild).
-- Fortress tab, the home page: the guild on its faction's cloth with the officers' order; our kills by
-- enemy guild (GuildKillsUI.lua), the guild war, the week's challenge and who is online; the next
-- muster and who comes, the month's calendar and its musters.
-- This week tab: the War Room's former My Guild (WarRoom.lua builds and paints it).
-- Enemy guilds tab: the whole list of our kills by enemy guild, open without a guild too.
--   * Frames made once, no OnUpdate, a 2 s ticker only while shown, closed in instances.
--   * Officers (the guild's first two ranks) write through a small form; the notes travel in
--     GuildHall.lua.
Overlord = Overlord or {}
local UI = Overlord.GuildHallUI or {}
Overlord.GuildHallUI = UI

UI.REFRESH_SEC = 2
UI.ONLINE_NAMES = 16
-- Past 16 Overlord users online, the row counts them by class instead (a fixed set of frames).
UI.CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
UI.CLASS_TIP_MAX = 30

local function T(key)
    local L = Overlord.L
    return L and L[key] or key
end
UI.T = T

local FRAME_W, FRAME_H = 1060, 716
local PAD = 26
local PANE_W = FRAME_W - 2 * PAD
local TAB_W, TAB_H = 164, 26
local HEADER_H = 44 + 28 + 8 + TAB_H + 8

local NIGHT = { 0.045, 0.040, 0.036 }
local FAINT = { 0.45, 0.43, 0.40 }
local RED = { 0.86, 0.20, 0.16 }

-- The home page: a banner, then two columns that end together at the foot of the window.
-- TITLE_H, BAND_H: the title and the column heads of every table (WarRoom.lua, LeaderboardUI.lua).
local TITLE_H, BAND_H = 32, 24
local HEAD_H, GUT = 96, 12
local TOP_Y = -(HEAD_H + 8)
local NAME_W, ORDER_X = 330, 480
local LEFT_W = 440
local RIGHT_X, RIGHT_W = LEFT_W + GUT, PANE_W - LEFT_W - GUT
local ENEMY_H, DEED_H = 250, 59
local CARD_H = 176
local CAL_COL, CAL_ROW, CAL_W = 36, 32, 7 * 36 + 8

local function Kit() return Overlord.WarRoom and Overlord.WarRoom.Kit end
local function GH() return Overlord.GuildHall end
local function Now() return (GetServerTime and GetServerTime()) or (time and time()) or 0 end
local function Clock() return GetTime and GetTime() or 0 end

local function Split(text)
    local out = {}
    for part in tostring(text):gmatch("[^,]+") do out[#out + 1] = part end
    return out
end

-- Day of the week of a date, 1 = Monday ... 7 = Sunday (Sakamoto).
local function Weekday(y, m, d)
    local t = { 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 }
    if m < 3 then y = y - 1 end
    local w = (y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400) + t[m] + d) % 7
    return w == 0 and 7 or w
end
UI.Weekday = Weekday

local function DaysIn(y, m)
    local days = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    if m == 2 and ((y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0) then return 29 end
    return days[m]
end

local function Lasting(sec)
    sec = math.max(0, math.floor(tonumber(sec) or 0))
    local d, h, m = math.floor(sec / 86400), math.floor((sec % 86400) / 3600), math.floor((sec % 3600) / 60)
    if d > 0 then return h > 0 and string.format(T("GH_DH"), d, h) or string.format(T("GH_D"), d) end
    if h > 0 then return m > 0 and string.format(T("GH_HM"), h, m) or string.format(T("GH_H"), h) end
    return string.format(T("GH_M"), math.max(1, m))
end
UI.Lasting = Lasting

-- A moment in the player's own time: "Sat 20/12 · 20:30".
local function When(at)
    local t = date("*t", at)
    local names = Split(T("GH_WEEKDAYS"))
    return string.format(T("GH_WHEN"), names[Weekday(t.year, t.month, t.day)] or "", t.day, t.month,
        string.format("%02d:%02d", t.hour, t.min))
end
UI.When = When

local function SetFont(fs, size, fancy)
    local path = fancy and Overlord.UI and Overlord.UI.ResolveLocalizedFontPath
        and Overlord.UI.ResolveLocalizedFontPath(Fancy24Font, "Fonts\\MORPHEUS.TTF")
    fs:SetFont(path or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, "")
end

local function Text(parent, size, fancy, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    SetFont(fs, size, fancy)
    fs:SetTextColor(color[1], color[2], color[3])
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.8)
    return fs
end

local function Solid(parent, c, a, layer, sub)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    t:SetColorTexture(c[1], c[2], c[3], a or 1)
    return t
end

-- A button of the window. SetLabel: its text, hidden without one.
local function Btn(parent, w, h, text, onClick)
    local b = Kit().MakeTabBtn(parent, w, h, text or "", nil, onClick)
    function b:SetLabel(label)
        self.label:SetText(label or "")
        self:SetShown(label ~= nil)
    end
    return b
end

-- The whole width of a text, even where its line cuts it.
local function Wide(fs)
    return fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() or 0
end

-- The largest size a line fits in: a long guild name grows smaller, it is never cut short.
local function SetFitted(fs, text, size, least, fancy)
    fs:SetText(text)
    while size > least do
        SetFont(fs, size, fancy)
        if Wide(fs) <= fs:GetWidth() then return end
        size = size - 1
    end
    SetFont(fs, least, fancy)
end

UI.SetFitted = SetFitted

local function ClassHex(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    return Kit().Hex(c and { c.r, c.g, c.b } or Kit().WHITE)
end

-- Names in their class colours after a first text, as many as the line holds, then how many are left.
local function SetNames(fs, first, members, room)
    local text = first
    for i, m in ipairs(members) do
        local longer = text .. (i > 1 and ", " or "") .. ClassHex(m.class) .. m.name .. "|r"
        local more = #members - i
        fs:SetText(longer .. (more > 0 and "  +" .. more or ""))
        if i > 1 and Wide(fs) > room then
            fs:SetText(text .. "  +" .. (more + 1))
            return
        end
        text = longer
    end
    fs:SetText(text)
end

local function HideTip() if GameTooltip then GameTooltip:Hide() end end

local function Title(anchor, text)
    return Overlord.LeaderboardUI.AddTableTitle(anchor, text, Overlord.LeaderboardUI.Kit.Palette())
end

-- The ground of a table without its rows, as light as the tables around it.
local function Ground(pane, x, y, w, h, header)
    local LK = Overlord.LeaderboardUI.Kit
    local P = LK.Palette()
    local c = header and P.header or P.panel
    local f = LK.SubPanel(pane, w, h, P, { header = header })
    f:SetPoint("TOPLEFT", pane, "TOPLEFT", x, y)
    f:SetBackdropColor(c[1], c[2], c[3], Kit().AIR)
    return f
end

-- The thin border of the muster shown and of the officers' form.
local function GoldEdge(card)
    local edge = CreateFrame("Frame", nil, card, "BackdropTemplate")
    -- (The line of this border runs three pixels inside its frame.)
    edge:SetPoint("TOPLEFT", -3, 3)
    edge:SetPoint("BOTTOMRIGHT", 3, -3)
    edge:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
    edge:SetBackdropBorderColor(0.62, 0.48, 0.22, 1)
end

-- One colour that runs out: from a full side to a clear one.
local function Fade(tex, way, c, a, b)
    if CreateColor and tex.SetGradient then
        tex:SetColorTexture(1, 1, 1, 1)
        if pcall(tex.SetGradient, tex, way, CreateColor(c[1], c[2], c[3], a), CreateColor(c[1], c[2], c[3], b)) then return end
    end
    tex:SetColorTexture(c[1], c[2], c[3], 0.55)
end

-- ---------------------------------------------------------------------------
-- The Fortress tab
-- ---------------------------------------------------------------------------

-- The banner: on the left who we are, on the right the officers' order.
local function BuildBanner(pane)
    local K = Kit()
    K.BuildHead(pane, PANE_W, HEAD_H)
    local head = pane.head
    pane.titleFS:SetWidth(NAME_W)
    for _, fs in ipairs(pane.lines) do fs:SetWidth(NAME_W) end
    local o = CreateFrame("Frame", nil, head)
    o:SetPoint("TOPLEFT", head, "TOPLEFT", ORDER_X, 0)
    o:SetPoint("BOTTOMRIGHT", head, "BOTTOMRIGHT", -14, 0)
    o.label = Text(o, 11, false, K.GOLD)
    o.label:SetPoint("TOPLEFT", o, "TOPLEFT", 0, -13)
    o.label:SetText(T("GH_ED_ORDER"))
    o.quote = Text(o, 14, false, K.WHITE)
    o.quote:SetPoint("TOPLEFT", o, "TOPLEFT", 0, -32)
    o.quote:SetSize(PANE_W - ORDER_X - 14, 36)
    o.quote:SetWordWrap(true)
    o.quote:SetJustifyV("MIDDLE")
    if o.quote.SetMaxLines then o.quote:SetMaxLines(2) end
    o.by = Text(o, 11, false, K.SOFT)
    o.by:SetPoint("TOPLEFT", o, "TOPLEFT", 0, -73)
    o.by:SetWidth(PANE_W - ORDER_X - 14)
    o.write = Btn(o, 116, 22, "", function() UI:OpenEditor("order") end)
    o.write:SetPoint("TOPRIGHT", o, "TOPRIGHT", 2, -7)
    o.clear = Btn(o, 96, 22, "", function() GH():SetOrder("", 1) end)
    o.clear:SetPoint("RIGHT", o.write, "LEFT", -6, 0)
    -- The whole order, on hover.
    o:EnableMouse(true)
    o:SetScript("OnEnter", function(self)
        if not (GameTooltip and self.text) then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(T("GH_ED_ORDER"), 1, 0.82, 0)
        GameTooltip:AddLine(self.text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    o:SetScript("OnLeave", HideTip)
    pane.orders = o
end

-- The muster shown: the next one, or the one picked in the calendar or its list, before the painted
-- country it is about.
local function BuildMuster(pane)
    local K = Kit()
    local w, h = RIGHT_W, CARD_H
    local card = CreateFrame("Frame", nil, pane)
    card:SetSize(w, h)
    card:SetPoint("TOPLEFT", pane, "TOPLEFT", RIGHT_X, TOP_Y - TITLE_H)
    card.title = Title(card, T("GH_NEXT_PILL"))
    local ground = Solid(card, NIGHT, 1)
    ground:SetAllPoints()
    card.art = card:CreateTexture(nil, "BORDER")
    card.art:SetPoint("TOPRIGHT", -1, -1)
    card.art:SetSize(2 * (h - 2), h - 2)
    local side = card:CreateTexture(nil, "BORDER", nil, 1)
    side:SetPoint("TOPLEFT", card.art, "TOPLEFT")
    side:SetSize(math.floor(1.5 * h), h - 2)
    Fade(side, "HORIZONTAL", NIGHT, 1, 0)
    local foot = card:CreateTexture(nil, "BORDER", nil, 2)
    foot:SetPoint("BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", -1, 1)
    foot:SetHeight(92)
    Fade(foot, "VERTICAL", NIGHT, 0.96, 0)
    GoldEdge(card)

    local function line(size, y, color, width, fancy)
        local fs = Text(card, size, fancy, color)
        fs:SetPoint("TOPLEFT", card, "TOPLEFT", 16, y)
        fs:SetWidth(width)
        return fs
    end
    card.when = line(13, -13, K.ORANGE, w - 32)
    card.name = line(24, -33, K.WHITE, w - 120, true)
    card.line = line(12, -65, K.SOFT, w - 120)
    card.note = line(12, -84, K.MUTED, w - 150)
    card.note:SetHeight(30)
    card.note:SetJustifyV("TOP")
    card.note:SetWordWrap(true)
    if card.note.SetMaxLines then card.note:SetMaxLines(2) end
    card.who = line(12, -119, K.WHITE, w - 32)
    -- The whole list of who comes, on hover.
    card.whoZone = CreateFrame("Frame", nil, card)
    card.whoZone:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -115)
    card.whoZone:SetSize(w - 24, 20)
    card.whoZone:EnableMouse(true)
    card.whoZone:SetScript("OnEnter", function(self) UI:ShowGoingTip(self) end)
    card.whoZone:SetScript("OnLeave", HideTip)

    card.going = Btn(card, 150, 26, T("GH_GOING_BTN"), function() UI:ToggleGoing() end)
    card.going:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 13, 12)
    card.add = Btn(card, 92, 26, "", function() UI:OpenEditor("event", nil, UI._selectedDay) end)
    card.add:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -13, 12)
    card.edit = Btn(card, 92, 26, "", function() UI:OpenEditor("event", UI._shownEvent) end)
    card.edit:SetPoint("RIGHT", card.add, "LEFT", -6, 0)
    card.delete = Btn(card, 92, 26, "", function()
        if UI._shownEvent then GH():DeleteEvent(UI._shownEvent) end
    end)
    card.delete:SetPoint("RIGHT", card.edit, "LEFT", -6, 0)
    pane.muster = card
end

-- A month's arrow, at an end of its title.
local function Arrow(strip, side, step)
    local b = Btn(strip, 24, 22, "", function() UI:ShiftMonth(step) end)
    b:SetPoint(side, strip, side, 0, 0)
    local art = b:CreateTexture(nil, "ARTWORK")
    art:SetSize(14, 14)
    art:SetPoint("CENTER", b, "CENTER", 0, 0)
    art:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    if step < 0 then art:SetTexCoord(1, 0, 0, 1) else art:SetTexCoord(0, 1, 0, 1) end
    return b
end

-- The month: a day with a muster carries the side's small banner.
local function BuildCalendar(pane)
    local K = Kit()
    local y = TOP_Y - TITLE_H - CARD_H - 4 - TITLE_H
    local band = Ground(pane, RIGHT_X, y, CAL_W, BAND_H, true)
    local cal = Ground(pane, RIGHT_X, y - BAND_H - 4, CAL_W, 6 * CAL_ROW + 8)
    cal.title = Title(band, "")
    cal.prev, cal.next = Arrow(cal.title, "LEFT", -1), Arrow(cal.title, "RIGHT", 1)
    local names = Split(T("GH_WEEKDAYS"))
    for i = 1, 7 do
        local fs = Text(band, 10, false, K.GOLD, "CENTER")
        fs:SetPoint("LEFT", band, "LEFT", 4 + (i - 1) * CAL_COL, 0)
        fs:SetWidth(CAL_COL)
        fs:SetText(names[i])
    end
    local flag = "Warfronts-FieldMapIcons-" .. (Overlord.PlayerFaction == "Horde" and "Horde" or "Alliance") .. "-Banner"
    local painted = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(flag)
    cal.cells = {}
    for i = 1, 42 do
        local col, line = (i - 1) % 7, math.floor((i - 1) / 7)
        local cell = CreateFrame("Button", nil, cal)
        cell:SetSize(CAL_COL - 2, CAL_ROW - 2)
        cell:SetPoint("TOPLEFT", cal, "TOPLEFT", 5 + col * CAL_COL, -5 - line * CAL_ROW)
        -- Today: lit, in a thin frame.
        cell.edge = Solid(cell, K.GOLD, 0.9)
        cell.edge:SetAllPoints()
        cell.ground = Solid(cell, NIGHT, 1, "BACKGROUND", 1)
        cell.ground:SetPoint("TOPLEFT", 1, -1)
        cell.ground:SetPoint("BOTTOMRIGHT", -1, 1)
        cell.fill = Solid(cell, K.GOLD, 0.2, "BACKGROUND", 2)
        cell.fill:SetAllPoints(cell.ground)
        cell.flag = cell:CreateTexture(nil, "ARTWORK")
        cell.flag:SetSize(18, 17)
        cell.flag:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -1, 1)
        if painted then cell.flag:SetAtlas(flag) else cell.flag:SetTexture("Interface\\Icons\\INV_BannerPVP_02") end
        cell.day = Text(cell, 12, false, K.WHITE)
        cell.day:SetPoint("TOPLEFT", cell, "TOPLEFT", 4, -3)
        K.Hover(cell)
        cell:SetScript("OnClick", function(self) UI:ClickDay(self.date) end)
        cell:SetScript("OnEnter", function(self) UI:ShowDayTip(self) end)
        cell:SetScript("OnLeave", HideTip)
        cal.cells[i] = cell
    end
    pane.cal = cal
end

local function FillEvent(row, item)
    local K, e = Kit(), item.e
    SetFitted(row.cells[1], e.title, 12, 10)
    K.SetCell(row.cells[2], item.going, item.going > 0 and K.WHITE or K.MUTED)
    SetFitted(row.where, K.Hex(K.ORANGE) .. When(e.start) .. "|r" .. ((e.place or "") ~= "" and "  " .. e.place or ""), 11, 9)
    row.check.mark:SetShown(item.mine)
    Overlord.LeaderboardUI.Kit.Glow(row, 0, item.id == UI._shownEvent)
end

-- The month's musters, beside it: a click shows one above, its box signs up.
local function BuildEvents(pane)
    local K = Kit()
    local x = RIGHT_X + CAL_W + GUT
    local w = PANE_W - x
    local list = K.Table.New(pane, {
        x = x, y = TOP_Y - TITLE_H - CARD_H - 4, w = w, rows = 5, rowH = 38, h = 6 * CAL_ROW + 8, air = K.AIR,
        title = T("GH_ED_EVENT"), empty = T("GH_NONE_MONTH"), fill = FillEvent,
        columns = { { x = 10, w = w - 82, text = T("GH_ED_EVENT"), font = "GameFontHighlight" },
            { x = w - 100, w = 88, text = T("GH_COL_GOING"), justify = "RIGHT" } },
        click = function(item) UI:PickEvent(item) end,
        tip = function(owner, item) UI:ShowEventTip(owner, item) end,
    })
    for _, row in ipairs(list.rows) do
        row.cells[1]:ClearAllPoints()
        row.cells[1]:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -3)
        row.cells[1]:SetSize(w - 82, 16)
        row.cells[2]:ClearAllPoints()
        row.cells[2]:SetPoint("TOPRIGHT", row, "TOPRIGHT", -28, -3)
        row.cells[2]:SetSize(36, 16)
        row.where = Text(row, 11, false, K.MUTED)
        row.where:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -20)
        row.where:SetWidth(w - 20)
        local check = CreateFrame("Button", nil, row)
        check:SetSize(22, 22)
        check:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, 0)
        local box = check:CreateTexture(nil, "ARTWORK")
        box:SetAllPoints()
        box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
        check.mark = check:CreateTexture(nil, "OVERLAY")
        check.mark:SetAllPoints()
        check.mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        check:SetScript("OnClick", function() if row.item then UI:ToggleGoing(row.item.id) end end)
        check:SetScript("OnEnter", function(self)
            if not (GameTooltip and row.item) then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(T(row.item.mine and "GH_NOT_GOING" or "GH_GOING_BTN"), 1, 1, 1)
            GameTooltip:Show()
        end)
        check:SetScript("OnLeave", HideTip)
        row.check = check
    end
    pane.events = list
end

-- The guild war, the week's challenge and who is online: three rows under the enemy guilds.
local DEEDS = {
    { key = "war", icon = "Interface\\Icons\\Ability_DualWield", label = "GH_WAR_PILL",
        click = function() UI:WarAction() end },
    { key = "challenge", icon = "Interface\\Icons\\Achievement_BG_winAB", label = "GH_CHALLENGE_PILL",
        click = function() UI:OpenEditor("challenge") end },
    { key = "online", icon = "Interface\\Icons\\INV_Misc_GroupNeedMore", label = "GH_ONLINE_PILL" },
}

local function BuildDeeds(pane)
    local K, P = Kit(), Overlord.LeaderboardUI.Kit.Palette()
    local top = TOP_Y - ENEMY_H - 4 - TITLE_H
    local panel = Ground(pane, 0, top, LEFT_W, 3 * DEED_H + 8)
    Title(panel, T("GH_YOUR_GUILD"))
    for i, d in ipairs(DEEDS) do
        local row = CreateFrame("Frame", nil, panel)
        row:SetSize(LEFT_W - 8, DEED_H)
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -4 - (i - 1) * DEED_H)
        row:EnableMouse(true)
        row.key = d.key
        local c = i % 2 == 0 and P.rowEven or P.rowOdd
        local bg = Solid(row, c, c[4])
        bg:SetAllPoints()
        K.Hover(row)
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(36, 36)
        icon:SetPoint("LEFT", row, "LEFT", 8, 0)
        icon:SetTexture(d.icon)
        icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
        local room = LEFT_W - 8 - 56 - 8
        row.label = Text(row, 11, false, K.GOLD)
        row.label:SetPoint("TOPLEFT", row, "TOPLEFT", 56, -6)
        row.label:SetWidth(room - (d.click and 104 or 0))
        row.label:SetText(T(d.label))
        row.main = Text(row, 14, false, K.WHITE)
        row.main:SetPoint("TOPLEFT", row, "TOPLEFT", 56, -21)
        row.main:SetWidth(room - (d.click and 104 or 0))
        row.detail = Text(row, 11, false, K.SOFT)
        row.detail:SetPoint("TOPLEFT", row, "TOPLEFT", 56, -40)
        row.detail:SetWidth(room)
        row.room = room
        if d.click then
            row.action = Btn(row, 96, 24, "", d.click)
            row.action:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -10)
        end
        row:SetScript("OnEnter", function(self) UI:ShowDeedTip(self) end)
        row:SetScript("OnLeave", HideTip)
        pane[d.key] = row
    end
    -- More online than names fit: how many of each class, the first names of each on hover.
    local on = pane.online
    on.classes = {}
    for i in ipairs(UI.CLASS_ORDER) do
        local cell = CreateFrame("Frame", nil, on)
        cell:SetSize(40, 18)
        cell:SetPoint("TOPLEFT", on, "TOPLEFT", 56 + (i - 1) * 41, -38)
        cell:EnableMouse(true)
        cell.icon = cell:CreateTexture(nil, "ARTWORK")
        cell.icon:SetSize(16, 16)
        cell.icon:SetPoint("LEFT", cell, "LEFT", 0, 0)
        cell.count = Text(cell, 11, false, K.WHITE)
        cell.count:SetPoint("LEFT", cell.icon, "RIGHT", 3, 0)
        cell:SetScript("OnEnter", function(self)
            if not (GameTooltip and self.names) then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[self.class]
            local label = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[self.class] or self.class
            GameTooltip:AddLine(label .. "  " .. self.total, c and c.r or 1, c and c.g or 1, c and c.b or 1)
            for _, name in ipairs(self.names) do GameTooltip:AddLine(name, 1, 1, 1) end
            if self.total > #self.names then GameTooltip:AddLine("...", 0.62, 0.62, 0.62) end
            GameTooltip:Show()
        end)
        cell:SetScript("OnLeave", HideTip)
        cell:Hide()
        on.classes[i] = cell
    end
end

local function BuildFortressPane(f)
    local pane = Kit().NewPane(f, HEADER_H)
    BuildBanner(pane)
    pane.enemies = Overlord.GuildKillsUI:BuildHome(pane, TOP_Y, LEFT_W, function() UI:SelectTab("enemies") end)
    BuildDeeds(pane)
    BuildMuster(pane)
    BuildCalendar(pane)
    BuildEvents(pane)
    return pane
end

-- ---------------------------------------------------------------------------
-- The officers' form
-- ---------------------------------------------------------------------------

local FORMS = {
    order = { title = "GH_ED_ORDER", fields = { { key = "text", label = "GH_ED_TEXT", w = 420, max = 150 },
        { key = "hours", label = "GH_ED_HOURS", w = 60, max = 3, numeric = true } } },
    event = { title = "GH_ED_EVENT", fields = { { key = "title", label = "GH_ED_TITLE", w = 300, max = 40 },
        { key = "day", label = "GH_ED_DATE", w = 70, max = 5 }, { key = "time", label = "GH_ED_TIME", w = 70, max = 5 },
        { key = "place", label = "GH_ED_PLACE", w = 260, max = 32 }, { key = "note", label = "GH_ED_NOTE", w = 420, max = 90 } } },
    war = { title = "GH_ED_WAR", fields = { { key = "enemy", label = "GH_ED_ENEMY", w = 260, max = 72 } } },
    challenge = { title = "GH_ED_CHALLENGE", fields = { { key = "goal", label = "GH_ED_GOAL", w = 90, max = 7, numeric = true } } },
}
local FORM_ROWS = 5

local function BuildEditor(f)
    local K = Kit()
    local ed = K.CreateInsetCard(f, 600, 256)
    ed:SetPoint("CENTER", f, "CENTER", 0, 0)
    if ed.SetFrameLevel and f.GetFrameLevel then ed:SetFrameLevel(f:GetFrameLevel() + 40) end
    ed:EnableMouse(true)
    -- (The card lets the window show through: under a form, a full ground; the page behind it darkens.)
    local ground = Solid(ed, NIGHT, 1, "BACKGROUND", -7)
    ground:SetAllPoints()
    local shade = Solid(ed, { 0, 0, 0 }, 0.55, "BACKGROUND", -8)
    shade:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -8)
    shade:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 8)
    GoldEdge(ed)
    ed:Hide()
    local head = CreateFrame("Frame", nil, ed)
    head:SetPoint("TOPLEFT", ed, "TOPLEFT", 20, -40)
    head:SetPoint("TOPRIGHT", ed, "TOPRIGHT", -20, -40)
    head:SetHeight(1)
    ed.title = Title(head, "").title
    ed.rows = {}
    for i = 1, FORM_ROWS do
        local label = Text(ed, 12, false, K.SOFT, "RIGHT")
        label:SetPoint("TOPRIGHT", ed, "TOPLEFT", 142, -52 - (i - 1) * 30)
        label:SetWidth(130)
        local box = CreateFrame("EditBox", nil, ed, "InputBoxTemplate")
        box:SetSize(200, 22)
        box:SetPoint("LEFT", label, "RIGHT", 14, 0)
        box:SetAutoFocus(false)
        box:SetFontObject("GameFontHighlight")
        box:SetScript("OnEscapePressed", function() UI:CloseEditor() end)
        box:SetScript("OnEnterPressed", function() UI:SubmitEditor() end)
        box:SetScript("OnTabPressed", function()
            local nextRow = ed.rows[i + 1]
            if nextRow and nextRow.box:IsShown() then nextRow.box:SetFocus() else ed.rows[1].box:SetFocus() end
        end)
        ed.rows[i] = { label = label, box = box }
    end
    ed.error = Text(ed, 12, false, RED, "CENTER")
    ed.error:SetPoint("BOTTOM", ed, "BOTTOM", 0, 48)
    ed.ok = K.MakeTabBtn(ed, 120, 26, T("GH_OK"), nil, function() UI:SubmitEditor() end)
    ed.ok:SetPoint("BOTTOMRIGHT", ed, "BOTTOM", -6, 14)
    ed.cancel = K.MakeTabBtn(ed, 120, 26, T("GH_CANCEL"), nil, function() UI:CloseEditor() end)
    ed.cancel:SetPoint("BOTTOMLEFT", ed, "BOTTOM", 6, 14)
    return ed
end

function UI:OpenEditor(kind, eventId, day)
    local f = self.frame
    local gh = GH()
    if not (f and gh and gh:CanEdit() and FORMS[kind]) then return end
    local ed = f.editor
    local form = FORMS[kind]
    ed.kind, ed.eventId = kind, eventId
    ed.title:SetText(T(form.title))
    -- (As tall as its own lines.)
    ed:SetHeight(106 + #form.fields * 30)
    ed.error:SetText("")
    local values = {}
    local book = gh:Book(false)
    if kind == "order" then
        local o = gh:ActiveOrder(book)
        values.text = o and o.text or ""
        values.hours = "24"
    elseif kind == "event" then
        local e = eventId and book and book.events[eventId]
        local at = e and e.start or nil
        local t = at and date("*t", at) or nil
        local d = t or day or date("*t", Now())
        values.title = e and e.title or ""
        values.day = string.format("%02d/%02d", d.day, d.month)
        values.time = t and string.format("%02d:%02d", t.hour, t.min) or "20:30"
        values.place = e and e.place or ""
        values.note = e and e.note or ""
    elseif kind == "war" then
        values.enemy = ""
    elseif kind == "challenge" then
        local c = gh:ActiveChallenge(book)
        values.goal = c and tostring(c.goal) or ""
    end
    for i, row in ipairs(ed.rows) do
        local spec = form.fields[i]
        row.spec = spec
        row.label:SetShown(spec ~= nil)
        row.box:SetShown(spec ~= nil)
        if spec then
            row.label:SetText(T(spec.label))
            row.box:SetWidth(spec.w)
            -- (Bytes, as the notes are cut: the box never takes what would be cut later.)
            row.box:SetMaxBytes(spec.max + 1)
            row.box:SetNumeric(spec.numeric and true or false)
            row.box:SetText(values[spec.key] or "")
        end
    end
    ed:Show()
    ed.rows[1].box:SetFocus()
end

function UI:CloseEditor()
    local ed = self.frame and self.frame.editor
    if not ed then return end
    for _, row in ipairs(ed.rows) do row.box:ClearFocus() end
    ed:Hide()
end

-- "21/12" and "20:30" in the player's own time: the moment, or nil. A day already past this
-- year is next year's.
function UI.ParseMoment(dayText, timeText, now)
    local d, m = tostring(dayText or ""):match("^%s*(%d%d?)%s*[/%.%-]%s*(%d%d?)%s*$")
    local h, mi = tostring(timeText or ""):match("^%s*(%d%d?)%s*[:hH%.]%s*(%d%d)%s*$")
    if not h then
        h = tostring(timeText or ""):match("^%s*(%d%d?)%s*[hH]?%s*$")
        mi = h and "0" or nil
    end
    d, m, h, mi = tonumber(d), tonumber(m), tonumber(h), tonumber(mi)
    if not (d and m and h and mi) or m < 1 or m > 12 or h > 23 or mi > 59 then return nil end
    local today = date("*t", now)
    local year = today.year
    if d < 1 or d > DaysIn(year, m) then return nil end
    local at = time({ year = year, month = m, day = d, hour = h, min = mi, sec = 0 })
    if at and at < now - 86400 then
        year = year + 1
        if d > DaysIn(year, m) then return nil end
        at = time({ year = year, month = m, day = d, hour = h, min = mi, sec = 0 })
    end
    return at
end

function UI:SubmitEditor()
    local ed = self.frame and self.frame.editor
    local gh = GH()
    if not (ed and ed:IsShown() and gh) then return end
    local v = {}
    for _, row in ipairs(ed.rows) do
        if row.spec then v[row.spec.key] = row.box:GetText() or "" end
    end
    local ok
    if ed.kind == "order" then
        ok = gh.Clean(v.text, gh.ORDER_MAX) ~= "" and gh:SetOrder(v.text, tonumber(v.hours) or 24)
    elseif ed.kind == "event" then
        local at = self.ParseMoment(v.day, v.time, Now())
        ok = at and gh:SaveEvent(ed.eventId, at, v.title, v.place, v.note)
        if ok then
            self._shownEvent, self._pinned = ok, true
            local t = date("*t", at)
            self._selectedDay = { year = t.year, month = t.month, day = t.day }
        end
    elseif ed.kind == "war" then
        ok = gh.Clean(v.enemy, gh.ENEMY_MAX) ~= "" and gh:DeclareWar(v.enemy)
    elseif ed.kind == "challenge" then
        ok = (tonumber(v.goal) or 0) > 0 and gh:SetChallenge(tonumber(v.goal))
    end
    if ok then
        self:CloseEditor()
        self:Refresh()
    else
        ed.error:SetText(T("GH_BAD_INPUT"))
    end
end

-- ---------------------------------------------------------------------------
-- Actions
-- ---------------------------------------------------------------------------

-- The muster of a row, or the one shown.
function UI:ToggleGoing(eventId)
    local gh, id = GH(), eventId or self._shownEvent
    if not (gh and id) then return end
    local me = gh.Me()
    if not me then return end
    gh:SetGoing(id, not gh:IsGoing(gh:Book(false), id, me))
end

function UI:WarAction()
    local gh = GH()
    if not (gh and gh:CanEdit()) then return end
    local w = gh:Book(false) and gh:Book(false).war
    if w and (w.enemy or "") ~= "" then
        gh:DeclareWar("")
    else
        self:OpenEditor("war")
    end
end

-- The month shown: this one and the two after.
function UI:ShiftMonth(step)
    local now = date("*t", Now())
    local shown = self._month or { year = now.year, month = now.month }
    local index = shown.year * 12 + shown.month - 1 + step
    local base = now.year * 12 + now.month - 1
    index = math.max(base, math.min(base + 2, index))
    self._month = { year = math.floor(index / 12), month = index % 12 + 1 }
    self:Refresh()
end

function UI:DayEvents(book, d)
    local out = {}
    if not d then return out end
    for _, item in ipairs(GH():Upcoming(book)) do
        local t = date("*t", item.e.start)
        if t.year == d.year and t.month == d.month and t.day == d.day then out[#out + 1] = item end
    end
    return out
end

function UI:ClickDay(d)
    if not d then return end
    local gh = GH()
    local book = gh and gh:Book(false)
    local list = self:DayEvents(book, d)
    self._selectedDay = d
    if #list > 0 then
        -- (Clicked again: the day's next muster in turn.)
        local at = 1
        for i, item in ipairs(list) do
            if item.id == self._shownEvent then at = i % #list + 1 break end
        end
        self._shownEvent = list[at].id
        self._pinned = true
    elseif gh and gh:CanEdit() then
        self:OpenEditor("event", nil, d)
    end
    self:Refresh()
end

-- A row of the month's list: that muster shown above.
function UI:PickEvent(item)
    local t = date("*t", item.e.start)
    self._shownEvent, self._pinned = item.id, true
    self._selectedDay = { year = t.year, month = t.month, day = t.day }
    self:Refresh()
end

function UI:ShowEventTip(owner, item)
    if not GameTooltip then return end
    local e = item.e
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:AddLine(e.title, 1, 0.82, 0)
    GameTooltip:AddLine(When(e.start) .. ((e.place or "") ~= "" and "  " .. e.place or ""), 1, 1, 1)
    GameTooltip:AddLine(string.format(T("GH_CALLED_BY"), e.author), 0.62, 0.62, 0.62)
    if (e.note or "") ~= "" then GameTooltip:AddLine(e.note, 1, 1, 1, true) end
    GameTooltip:Show()
end

function UI:ShowDayTip(cell)
    local d = cell.date
    local gh = GH()
    if not (d and gh and GameTooltip) then return end
    local book = gh:Book(false)
    local list = self:DayEvents(book, d)
    if #list == 0 and not gh:CanEdit() then return end
    GameTooltip:SetOwner(cell, "ANCHOR_TOP")
    GameTooltip:AddLine(string.format("%02d/%02d", d.day, d.month), 1, 0.82, 0)
    for _, item in ipairs(list) do
        local t = date("*t", item.e.start)
        GameTooltip:AddDoubleLine(string.format("%02d:%02d  %s", t.hour, t.min, item.e.title),
            string.format(T("GH_GOING_N"), #gh:Going(book, item.id)), 1, 1, 1, 0.62, 0.62, 0.62)
    end
    if gh:CanEdit() and #list == 0 then GameTooltip:AddLine(T("GH_CAL_PLAN"), 0.62, 0.62, 0.62, true) end
    GameTooltip:Show()
end

function UI:ShowGoingTip(owner)
    local gh, id = GH(), self._shownEvent
    if not (gh and id and GameTooltip) then return end
    local names = gh:Going(gh:Book(false), id)
    if #names == 0 then return end
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:AddLine(string.format(T("GH_GOING_N"), #names), 1, 0.82, 0)
    for i = 1, math.min(30, #names) do
        local m = gh:Member(names[i])
        local c = m and m.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.class]
        GameTooltip:AddLine(names[i], c and c.r or 1, c and c.g or 1, c and c.b or 1)
    end
    if #names > 30 then GameTooltip:AddLine("…", 0.62, 0.62, 0.62) end
    GameTooltip:Show()
end

-- ---------------------------------------------------------------------------
-- Painting the Fortress
-- ---------------------------------------------------------------------------

local function PaintBanner(pane, s)
    local K, o = Kit(), pane.orders
    K.PaintCloth(pane, Overlord.PlayerFaction)
    local has = s.guild ~= nil
    SetFitted(pane.titleFS, s.guild or T("GH_NOT_IN_GUILD"), 20, 11, true)
    pane.titleFS:SetTextColor(K.WHITE[1], K.WHITE[2], K.WHITE[3])
    -- (Without a guild no order stands on the right: the two lines take its room.)
    for i = 1, 2 do pane.lines[i]:SetWidth(has and NAME_W or PANE_W - 150) end
    o:SetShown(has)
    if not has then
        K.SetCell(pane.lines[1], T("GH_NO_GUILD"), K.SOFT)
        K.SetCell(pane.lines[2], T("GK_NO_GUILD"), K.SOFT)
        pane.lines[3]:SetText("")
        return
    end
    local rank = (s.myRank or "") ~= "" and string.format(T("GH_YOUR_RANK"), s.myRank) or ""
    K.SetCell(pane.lines[1], rank, K.SOFT)
    K.SetCell(pane.lines[2], string.format(T("GH_WEEK_HK"), K.Num(s.weekKills)), K.WHITE)
    K.SetCell(pane.lines[3], s.place and string.format(T("GH_PLACE"), s.place, s.guilds or s.place) or "", K.GOLD)
    local order = s.order
    o.text = order and order.text or nil
    if order then
        -- (Two lines hold it: a long one is written smaller.)
        SetFont(o.quote, 14)
        K.SetCell(o.quote, "« " .. order.text .. " »", K.WHITE)
        if Wide(o.quote) > o.quote:GetWidth() * 1.85 then SetFont(o.quote, 12) end
        local m = GH():Member(order.author)
        o.by:SetText(string.format(T("GH_ORDER_BY"), order.author, m and m.rank or "",
            Lasting(s.now - (tonumber(order.at) or s.now)), Lasting((tonumber(order.untilAt) or s.now) - s.now)))
    else
        SetFont(o.quote, 14)
        K.SetCell(o.quote, T("GH_NO_ORDER"), K.MUTED)
        o.by:SetText("")
    end
    o.write:SetLabel(s.canEdit and T("GH_NEW_ORDER") or nil)
    o.clear:SetLabel(s.canEdit and order and T("GH_CLEAR") or nil)
end

-- The front a muster is about, found by its place, else by its title: a front's own name, or one of its
-- points, keeps or outposts.
function UI:FrontOf(e)
    local F, op = Overlord.Fronts, Overlord.Outpost
    if not (e and F and F.GetFeaturedFrontArtPath) then return nil end
    local places = self._places
    if not places then
        places = {}
        local function add(name, id) if type(name) == "string" and #name > 3 and not places[name:lower()] then places[name:lower()] = id end end
        for _, id in ipairs(F.Order or {}) do add(F:GetFeaturedFrontDisplayName(id), id) end
        for _, id in ipairs(F.Order or {}) do
            local front = F:GetFront(id)
            for _, zone in ipairs(front and front.zones or {}) do add(zone.name, id) end
        end
        for _, site in pairs(Overlord.OutpostSites or {}) do
            if site.frontId and op and op.GetDisplayName then add(op:GetDisplayName(site), site.frontId) end
        end
        self._places = places
    end
    for _, text in ipairs({ e.place or "", e.title or "" }) do
        text = text:lower()
        if places[text] then return places[text] end
        local best, id = 0, nil
        for name, front in pairs(places) do
            if (#name > best or #name == best and front < id) and text:find(name, 1, true) then best, id = #name, front end
        end
        if id then return id end
    end
    return nil
end

local function PaintMuster(card, s)
    local K = Kit()
    local item = s.shown
    local e = item and item.e
    card.title.title:SetText(T(s.pinned and "GH_DAY_PILL" or "GH_NEXT_PILL"))
    card.add:SetLabel(s.canEdit and T("GH_NEW_EVENT") or nil)
    card.edit:SetLabel(e and s.canEdit and T("GH_EDIT") or nil)
    card.delete:SetLabel(e and s.canEdit and T("GH_DELETE") or nil)
    card.going:SetShown(e ~= nil)
    card.whoZone:SetShown(#s.goingList > 0)
    local front = UI:FrontOf(e)
    local art = front and Overlord.Fronts:GetFeaturedFrontArtPath(front)
    card.art:SetTexture(art or Overlord.LeaderboardUI.Kit.KEYART.texture)
    card.art:SetAlpha(e and 0.95 or 0.7)
    -- (Nothing planned: the two lines alone, at mid-height.)
    card.name:SetPoint("TOPLEFT", card, "TOPLEFT", 16, e and -33 or -60)
    card.line:SetPoint("TOPLEFT", card, "TOPLEFT", 16, e and -65 or -94)
    if not e then
        card.when:SetText("")
        SetFitted(card.name, T("GH_NO_NEXT"), 24, 14, true)
        card.line:SetText(T(s.canEdit and "GH_NO_NEXT_OFFICER" or "GH_NO_NEXT_SUB"))
        card.note:SetText("")
        card.who:SetText("")
        return
    end
    local left = e.start - s.now
    card.when:SetText(When(e.start) .. "    " .. (left > 0 and K.Hex(K.SOFT) .. T("GH_STARTS_IN") .. "|r  " .. K.Hex(K.GOLD) .. Lasting(left) .. "|r"
        or K.Hex(K.GREEN) .. T("GH_UNDER_WAY") .. "|r"))
    SetFitted(card.name, e.title, 24, 14, true)
    card.line:SetText(((e.place or "") ~= "" and e.place .. "  ·  " or "") .. string.format(T("GH_CALLED_BY"), e.author))
    card.note:SetText((e.note or "") ~= "" and ("« " .. e.note .. " »") or "")
    K.StyleTabBtn(card.going, s.going)
    card.going.label:SetText(T(s.going and "GH_NOT_GOING" or "GH_GOING_BTN"))
    local who = {}
    for i, name in ipairs(s.goingList) do who[i] = GH():Member(name) or { name = name } end
    SetNames(card.who, K.Hex(K.SOFT) .. string.format(T("GH_GOING_N"), #who) .. "|r" .. (#who > 0 and "    " or ""), who, card.who:GetWidth())
end

local function PaintCalendar(pane, s)
    local K, cal = Kit(), pane.cal
    local today = date("*t", s.now)
    -- (The month kept from an earlier look, brought back between this month and the two after.)
    local base = today.year * 12 + today.month - 1
    local index = UI._month and (UI._month.year * 12 + UI._month.month - 1) or base
    index = math.max(base, math.min(base + 2, index))
    local month = { year = math.floor(index / 12), month = index % 12 + 1 }
    UI._month = index ~= base and month or nil
    cal.title.title:SetText((Split(T("GH_MONTHS"))[month.month] or "") .. " " .. month.year)
    cal.prev:SetShown(index > base)
    cal.next:SetShown(index < base + 2)
    local marks, list, me = {}, {}, GH().Me()
    for _, item in ipairs(s.upcoming) do
        local t = date("*t", item.e.start)
        if t.year == month.year and t.month == month.month then
            marks[t.day] = true
            list[#list + 1] = { id = item.id, e = item.e, going = #GH():Going(s.book, item.id),
                mine = me ~= nil and GH():IsGoing(s.book, item.id, me) }
        end
    end
    pane.events.title.title:SetText(string.format(T("GH_PLANNED"), #list))
    pane.events:Paint(list)
    local first, days = Weekday(month.year, month.month, 1), DaysIn(month.year, month.month)
    local sel = UI._selectedDay
    for i, cell in ipairs(cal.cells) do
        local d = i - first + 1
        local inMonth = d >= 1 and d <= days
        cell:SetShown(inMonth)
        cell.date = inMonth and { year = month.year, month = month.month, day = d } or nil
        if inMonth then
            local isToday, past = index == base and d == today.day, index == base and d < today.day
            local picked = sel ~= nil and sel.year == month.year and sel.month == month.month and sel.day == d
            cell.edge:SetShown(isToday)
            cell.fill:SetShown(isToday or picked or marks[d] == true)
            cell.fill:SetAlpha(picked and 1 or isToday and 0.7 or 0.45)
            cell.flag:SetShown(marks[d] == true)
            K.SetCell(cell.day, d, isToday and K.GOLD or past and FAINT or K.WHITE)
        end
    end
end

local function PaintWar(row, s)
    local K, w = Kit(), s.war
    row.action:SetLabel(s.canEdit and T(w and "GH_END_WAR" or "GH_DECLARE") or nil)
    if not w then
        row.label:SetText(T("GH_WAR_PILL"))
        K.SetCell(row.main, T("GH_NO_WAR"), K.MUTED)
        row.detail:SetText("")
        return
    end
    row.label:SetText(T("GH_WAR_PILL") .. "  " .. K.Hex(K.MUTED) .. string.format(T("GH_WAR_SINCE"), Lasting(s.now - (tonumber(w.since) or s.now))) .. "|r")
    SetFitted(row.main, w.enemy, 14, 10)
    local c = K.SideColor(w.faction)
    row.main:SetTextColor(c[1], c[2], c[3])
    row.detail:SetText(K.Hex(K.WHITE) .. K.Num(s.warScore) .. "|r " .. T("GH_WAR_SCORE") .. "  ·  "
        .. string.format(T("GH_WAR_SITES"), s.warTook, s.warLost))
end

local function PaintChallenge(row, s)
    local K, c = Kit(), s.challenge
    row.action:SetLabel(s.canEdit and T(c and "GH_EDIT" or "GH_SET") or nil)
    if not c then
        K.SetCell(row.main, T("GH_NO_CHALLENGE"), K.MUTED)
        row.detail:SetText("")
        return
    end
    local k = math.min(1, s.weekKills / math.max(1, c.goal))
    K.SetCell(row.main, string.format(T("GH_CHALLENGE_GOAL"), K.Num(c.goal)), K.WHITE)
    row.detail:SetText(K.Hex(k >= 1 and K.GREEN or K.WHITE) .. string.format(T("GH_CHALLENGE_DONE"), K.Num(s.weekKills), K.Num(c.goal))
        .. "|r  ·  " .. math.floor(k * 100) .. " %  ·  " .. string.format(T("GH_LEFT"), Lasting(s.weekLeft)))
end

local function PaintOnline(row, s)
    local K = Kit()
    -- ("3 of 41": those with Overlord among everybody online.)
    K.SetCell(row.main, s.guild and string.format(T("GH_ONLINE_N"), #s.online, s.onlineCount or #s.online) or "-", s.guild and K.WHITE or K.MUTED)
    -- (Up to 16: their names. More: how many of each class, one walk of the list kept 10 s.)
    local byClass = #s.online > UI.ONLINE_NAMES
    if byClass then row.detail:SetText("") else SetNames(row.detail, "", s.online, row.room) end
    -- (Counted once per list of Overlord users, itself made again at most every 10 s.)
    local cc = UI._classCounts
    if not cc or cc.list ~= s.online then
        cc = { list = s.online, counts = {}, names = {} }
        UI._classCounts = cc
    end
    local counts, names = cc.counts, cc.names
    if byClass and not cc.done then
        cc.done = true
        for _, m in ipairs(s.online) do
            local class = m.class or "?"
            counts[class] = (counts[class] or 0) + 1
            local list = names[class]
            if not list then list = {} names[class] = list end
            -- (The list comes sorted by rank: the first names are the officers.)
            if #list < UI.CLASS_TIP_MAX then list[#list + 1] = m.name end
        end
    end
    -- (Only the classes present, packed in the usual order: no empty shaman box for the Alliance.)
    local slot = 0
    for _, class in ipairs(byClass and UI.CLASS_ORDER or {}) do
        local n = counts[class] or 0
        if n > 0 then
            slot = slot + 1
            local cell = row.classes[slot]
            cell.class, cell.total, cell.names = class, n, names[class]
            if Overlord.UI and Overlord.UI.SetClassIcon then Overlord.UI.SetClassIcon(cell.icon, class) end
            cell.count:SetText(n)
            cell:Show()
        end
    end
    for i = slot + 1, #row.classes do row.classes[i]:Hide() end
    row.online = not byClass and s.online or nil
end

-- The war: what its counts are. The members online: every name, with its rank.
function UI:ShowDeedTip(row)
    if not GameTooltip then return end
    if row.key == "war" then
        GameTooltip:SetOwner(row, "ANCHOR_TOP")
        GameTooltip:AddLine(T("GH_WAR_PILL"), 1, 0.82, 0)
        GameTooltip:AddLine(T("GH_WAR_TIP"), 1, 1, 1, true)
    elseif row.key == "online" and row.online and #row.online > 0 then
        GameTooltip:SetOwner(row, "ANCHOR_TOP")
        GameTooltip:AddLine(T("GH_ONLINE_PILL"), 1, 0.82, 0)
        for _, m in ipairs(row.online) do
            local c = m.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.class]
            GameTooltip:AddDoubleLine(m.name, m.rank or "", c and c.r or 1, c and c.g or 1, c and c.b or 1, 0.62, 0.62, 0.62)
        end
    else
        return
    end
    GameTooltip:Show()
end

-- Everything the Fortress shows, read once per paint.
function UI:Snapshot()
    local gh, wr = GH(), Overlord.WarRoom
    local now = Now()
    -- (Without a guild: the same page, with nothing in it.)
    local s = { now = now, guild = gh:GuildName(), online = {}, upcoming = {}, goingList = {}, weekKills = 0 }
    if not s.guild then return s end
    local book = gh:Book(false)
    s.book = book
    local roster = gh:Roster()
    -- (Only the ranks, and guild against guild during a war: not the holdings nor the members.)
    local atWar = gh:ActiveWar(book) ~= nil
    local lb = Overlord.Leaderboard
    if lb and lb.EnsureDisplayCache and Overlord._deferredModuleInitDone
        and Clock() - (self._rankingAt or -1e9) >= 30 then
        -- (The ranking asked to stay current every 30 s, as its own window does.)
        self._rankingAt = Clock()
        pcall(lb.EnsureDisplayCache, lb)
    end
    local week = wr and wr.BuildMyGuildSnapshot and wr:BuildMyGuildSnapshot(true, atWar) or {}
    s.canEdit = gh:CanEdit()
    s.myRank = gh:OwnRank()
    -- (Only those with Overlord, a handful even in a guild of hundreds, beside how many are online in all.)
    s.onlineCount = #roster.online
    s.online = gh:OverlordOnline()
    s.weekKills = tonumber(week.killsTotal) or 0
    s.place, s.guilds = week.killsRank, week.guildCount
    s.order = gh:ActiveOrder(book, now)
    s.upcoming = gh:Upcoming(book, now)
    -- The muster shown: the one clicked in the calendar while it lasts, else the next.
    local shown
    if self._shownEvent and self._pinned then
        for _, item in ipairs(s.upcoming) do
            if item.id == self._shownEvent then shown = item break end
        end
    end
    if not shown then
        self._pinned = nil
        shown = s.upcoming[1]
    end
    s.shown, s.pinned = shown, self._pinned and shown ~= nil
    self._shownEvent = shown and shown.id or nil
    s.goingList = shown and gh:Going(book, shown.id) or {}
    local me = gh.Me()
    s.going = shown and me and gh:IsGoing(book, shown.id, me) or false
    local w = gh:ActiveWar(book)
    if w then
        s.war = w
        s.warScore = gh:WarScore(book)
        s.warTook, s.warLost = 0, 0
        for _, v in ipairs(week.vs or {}) do
            if type(v.guild) == "string" and v.guild:lower() == w.enemy:lower() then
                s.warTook, s.warLost = tonumber(v.took) or 0, tonumber(v.lost) or 0
            end
        end
    end
    s.challenge = gh:ActiveChallenge(book)
    local reset = Overlord.GetLastResetTimestamp and Overlord:GetLastResetTimestamp() or now
    s.weekLeft = reset + 7 * 86400 - now
    return s
end

function UI:PaintFortress(pane)
    local s = self:Snapshot()
    PaintBanner(pane, s)
    Overlord.GuildKillsUI:PaintHome(pane.enemies)
    PaintWar(pane.war, s)
    PaintChallenge(pane.challenge, s)
    PaintOnline(pane.online, s)
    PaintMuster(pane.muster, s)
    PaintCalendar(pane, s)
end

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------

local TABS = { fortress = "fortressPane", week = "weekPane", enemies = "enemiesPane" }

function UI:CreateWindow()
    if self.frame then return self.frame end
    local K = Kit()
    if not (CreateFrame and K and Overlord.LeaderboardUI and Overlord.LeaderboardUI.Kit) then return nil end
    local OUI = Overlord.UI or {}
    local f = CreateFrame("Frame", "OverlordGuildHallFrame", UIParent, "BackdropTemplate")
    f:SetSize(FRAME_W, FRAME_H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 24)
    if OUI.ApplyWoodDialogBackdrop then OUI.ApplyWoodDialogBackdrop(f) end
    f:SetFrameStrata("HIGH")
    if f.SetFrameLevel then f:SetFrameLevel(50) end
    if f.SetToplevel then f:SetToplevel(true) end
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(frame) frame:StartMoving() end)
    f:SetScript("OnDragStop", function(frame) frame:StopMovingOrSizing() end)
    f:Hide()
    if UISpecialFrames then tinsert(UISpecialFrames, "OverlordGuildHallFrame") end
    -- (Escape included: the ticker stops, the form closes, the panel's Guild button goes dark.)
    f:SetScript("OnHide", function()
        UI:StopTicker()
        if f.editor then f.editor:Hide() end
        if OUI.ScheduleActionGridActiveRefresh then OUI:ScheduleActionGridActiveRefresh() end
    end)
    f:SetScript("OnShow", function()
        if OUI.ScheduleActionGridActiveRefresh then OUI:ScheduleActionGridActiveRefresh() end
    end)

    local solid = CreateFrame("Frame", nil, f)
    solid:SetPoint("TOPLEFT", 6, -6)
    solid:SetPoint("BOTTOMRIGHT", -6, 6)
    if solid.SetFrameLevel and f.GetFrameLevel then solid:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1)) end
    local solidFill = solid:CreateTexture(nil, "BACKGROUND")
    solidFill:SetAllPoints()
    solidFill:SetColorTexture(0.03, 0.025, 0.02, 1)

    K.Veil(f, FRAME_W, FRAME_H)
    K.BuildPerksCrown(f)
    if OUI.AttachOpenFade then OUI.AttachOpenFade(f) end
    if OUI.BindEscapeClose then OUI.BindEscapeClose(f, function() UI:Hide() end) end
    local close = OUI.CreateWC3CloseButton and OUI.CreateWC3CloseButton(f, function() UI:Hide() end)
        or CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    if close.SetFrameLevel and f.GetFrameLevel then close:SetFrameLevel(f:GetFrameLevel() + 10) end

    local titleStrip = CreateFrame("Frame", nil, f)
    titleStrip:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -44)
    titleStrip:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -44)
    titleStrip:SetHeight(28)
    local title = titleStrip:CreateFontString(nil, "OVERLAY", _G["Fancy24Font"] and "Fancy24Font" or "GameFontNormalLarge")
    title:SetPoint("CENTER", titleStrip, "CENTER", 0, 0)
    title:SetWordWrap(false)
    title:SetText(T("GH_TITLE"))
    title:SetTextColor(K.GOLD[1], K.GOLD[2], K.GOLD[3])
    if title.SetShadowOffset then title:SetShadowOffset(1, -1) end
    if title.SetShadowColor then title:SetShadowColor(0, 0, 0, 0.8) end

    f.tabFortress = K.MakeTabBtn(f, TAB_W, TAB_H, T("GH_TAB_FORTRESS"), nil, function() UI:SelectTab("fortress") end)
    f.tabFortress:SetPoint("TOPLEFT", titleStrip, "BOTTOMLEFT", 0, -8)
    f.tabWeek = K.MakeTabBtn(f, TAB_W, TAB_H, T("GH_TAB_WEEK"), nil, function() UI:SelectTab("week") end)
    f.tabWeek:SetPoint("LEFT", f.tabFortress, "RIGHT", 6, 0)
    f.tabEnemies = K.MakeTabBtn(f, TAB_W, TAB_H, T("GH_TAB_ENEMIES"), nil, function() UI:SelectTab("enemies") end)
    f.tabEnemies:SetPoint("LEFT", f.tabWeek, "RIGHT", 6, 0)

    f.fortressPane = BuildFortressPane(f)
    f.weekPane = Overlord.WarRoom:BuildGuildWeekPane(f, HEADER_H, PANE_W)
    f.enemiesPane = Overlord.GuildKillsUI:Build(f, HEADER_H, PANE_W)
    for _, pane in pairs(TABS) do f[pane]:SetFrameLevel(f:GetFrameLevel() + 2) end
    f.editor = BuildEditor(f)
    self.frame = f
    self.activeTab = self.activeTab or "fortress"
    return f
end

function UI:SelectTab(tab)
    self.activeTab = TABS[tab] and tab or "fortress"
    if self.frame and self.frame.editor then self:CloseEditor() end
    if self.frame and self.frame:IsShown() then self:Refresh() end
end

function UI:PaintWindow(f)
    local K = Kit()
    local tab = TABS[self.activeTab] and self.activeTab or "fortress"
    K.StyleTabBtn(f.tabFortress, tab == "fortress")
    K.StyleTabBtn(f.tabWeek, tab == "week")
    f.fortressPane:SetShown(tab == "fortress")
    K.StyleTabBtn(f.tabEnemies, tab == "enemies")
    f.weekPane:SetShown(tab == "week")
    f.enemiesPane:SetShown(tab == "enemies")
    if tab == "week" then
        Overlord.WarRoom:PaintGuildWeek(f.weekPane)
    elseif tab == "enemies" then
        Overlord.GuildKillsUI:Paint(f.enemiesPane)
    else
        self:PaintFortress(f.fortressPane)
    end
end

-- Something changed: soon = a note (painted within a quarter second, once for a burst), else the
-- next tick of the window's own ticker.
function UI:MarkDirty(soon)
    self._dirty = true
    if soon == false or self._paintQueued or not (self.frame and self.frame:IsShown()) then return end
    if not (C_Timer and C_Timer.After) then return self:Refresh() end
    self._paintQueued = true
    C_Timer.After(0.25, function()
        UI._paintQueued = nil
        if UI._dirty then UI:Refresh() end
    end)
end

-- The ticker paints when something changed, when the minute turns (the countdowns) and at least
-- every 10 s (who is online), not every 2 s.
function UI:TickPaint()
    local minute = math.floor(Now() / 60)
    if self._dirty or minute ~= self._paintedMinute or Clock() - (self._paintedAt or -1e9) >= 10 then
        self:Refresh()
    end
end

function UI:Refresh()
    local f = self.frame
    if not f or not f:IsShown() then return end
    self._dirty, self._paintedMinute, self._paintedAt = nil, math.floor(Now() / 60), Clock()
    local ok, err = pcall(self.PaintWindow, self, f)
    if not ok and geterrorhandler and err ~= self._lastPaintError then
        self._lastPaintError = err
        geterrorhandler()(err)
    end
end

function UI:StopTicker()
    if self._ticker then
        self._ticker:Cancel()
        self._ticker = nil
    end
end

function UI:Show(tab)
    local gh = GH()
    if not gh or gh.InInstance() then
        if Overlord.PrintNotification then
            Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. T("WR_ERR_INSTANCE"))
        end
        return
    end
    if tab then self.activeTab = TABS[tab] and tab or "fortress" end
    local f = self:CreateWindow()
    if not f then return end
    if Overlord.UI and Overlord.UI.GetEffectiveUiScale then
        local scale = Overlord.UI:GetEffectiveUiScale()
        local high = UIParent and UIParent.GetHeight and tonumber(UIParent:GetHeight())
        if high and high > 100 then scale = math.min(scale, (high - 24) / FRAME_H) end
        local wide = UIParent and UIParent.GetWidth and tonumber(UIParent:GetWidth())
        if wide and wide > 100 then scale = math.min(scale, (wide - 24) / FRAME_W) end
        f:SetScale(scale)
    end
    -- (The roster read fresh for who is online; the game answers within seconds.)
    if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
    gh:AskOnce()
    f:Show()
    if f.Raise then f:Raise() end
    if Overlord.PlayPanelOpenSound then Overlord:PlayPanelOpenSound() end
    self:Refresh()
    self:StopTicker()
    if C_Timer and C_Timer.NewTicker then
        self._ticker = C_Timer.NewTicker(self.REFRESH_SEC, function()
            if UI.frame and UI.frame:IsShown() and not gh.InInstance() then
                UI:TickPaint()
            else
                UI:StopTicker()
            end
        end)
    end
end

function UI:Hide()
    self:StopTicker()
    if self.frame and self.frame:IsShown() then
        if Overlord.PlayPanelCloseSound then Overlord:PlayPanelCloseSound() end
        self.frame:Hide()
    end
end

function UI:Toggle(tab)
    if self:IsShown() then
        if tab and tab ~= self.activeTab then self:SelectTab(tab) else self:Hide() end
    else
        self:Show(tab)
    end
end

function UI:IsShown()
    return self.frame ~= nil and self.frame:IsShown() == true
end

function UI:OnInstanceSuspend()
    self:Hide()
end

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["GuildHallUI.lua"] = function() return { UI = UI, FORMS = FORMS } end
