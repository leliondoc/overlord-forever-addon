-- GuildHallUI.lua: the guild window (2.9.2), opened by the panel's Guild button (/ov myguild).
-- Fortress tab: the guild on its faction's cloth with the officers' order, the next muster and who
-- comes, the month's calendar, the guild war, the week's challenge and who is online.
-- This week tab: the War Room's former My Guild (WarRoom.lua builds and paints it).
--   * Frames made once, no OnUpdate, a 2 s ticker only while shown, closed in instances.
--   * Officers (the guild's first two ranks) write through a small form; the notes travel in
--     GuildHall.lua.
Overlord = Overlord or {}
local UI = Overlord.GuildHallUI or {}
Overlord.GuildHallUI = UI

UI.REFRESH_SEC = 2
UI.ONLINE_FACES = 16
-- Past 16 Overlord users online, the card counts them by class instead (a fixed set of frames).
UI.CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
UI.CLASS_TIP_MAX = 30
UI.GOING_FACES = 6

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

local CIRCLE_MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMaskSmall"
local WHITE8 = "Interface\\Buttons\\WHITE8x8"
local PARCHMENT = { 0.93, 0.89, 0.80 }
local DARK = { 0.10, 0.08, 0.06 }
local RED = { 0.86, 0.20, 0.16 }

local GAP = 10
local HERO_H, MID_H, LOW_H = 150, 256, 144
local NEXT_W = 600
local CAL_COL, CAL_ROW = 53, 24
local LOW_W = math.floor((PANE_W - 2 * GAP) / 3)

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

-- A small heading on the quest tracker's header art (Objective-Header), greyed then tinted to its colour.
-- (The art is 297 x 86: its band sits in rows 12 to 38, a soft shadow fades below.)
local HEADER_ATLAS = "Objective-Header"
-- band = the band only, without the art's soft shadow under it (on the banner's cloth it showed
-- as a dark stain).
local function Pill(parent, text, c, w, band)
    local p = CreateFrame("Frame", nil, parent)
    local aw = math.max(w + 40, 200)
    local ah = math.floor(aw * 86 / 297 + 0.5)
    p:SetSize(aw, 22)
    local art = p:CreateTexture(nil, "BACKGROUND")
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(HEADER_ATLAS)
    if info and band and info.file and info.topTexCoord and info.bottomTexCoord then
        art:SetTexture(info.file)
        local top, bottom = info.topTexCoord, info.bottomTexCoord
        art:SetTexCoord(info.leftTexCoord, info.rightTexCoord, top, top + (bottom - top) * 40 / 86)
        if art.SetDesaturated then art:SetDesaturated(true) end
        art:SetVertexColor(math.min(1, c[1] * 1.25), math.min(1, c[2] * 1.25), math.min(1, c[3] * 1.25), 1)
        art:SetSize(aw, math.floor(ah * 40 / 86 + 0.5))
        art:SetPoint("TOPLEFT", p, "TOPLEFT", -6, math.floor(ah * 25 / 86 - 11 + 0.5))
    elseif info then
        art:SetAtlas(HEADER_ATLAS)
        if art.SetDesaturated then art:SetDesaturated(true) end
        art:SetVertexColor(math.min(1, c[1] * 1.25), math.min(1, c[2] * 1.25), math.min(1, c[3] * 1.25), 1)
        art:SetSize(aw, ah)
        art:SetPoint("TOPLEFT", p, "TOPLEFT", -6, math.floor(ah * 25 / 86 - 11 + 0.5))
    else
        art:SetColorTexture(c[1], c[2], c[3], 0.16)
        art:SetAllPoints()
    end
    p.art = art
    p.text = Text(p, 11, false, c, "LEFT")
    p.text:SetPoint("LEFT", p, "LEFT", 10, 0)
    p.text:SetText(text)
    return p
end

local function Circle(parent, tex)
    local mask = parent:CreateMaskTexture()
    mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(tex)
    tex:AddMaskTexture(mask)
end

local function ShowNameTip(owner)
    if not (GameTooltip and owner.member) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    local m = owner.member
    local c = m.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.class]
    GameTooltip:AddLine(m.name, c and c.r or 1, c and c.g or 1, c and c.b or 1)
    if m.rank then GameTooltip:AddLine(m.rank, 0.62, 0.62, 0.62) end
    GameTooltip:Show()
end

-- A member's face: the class icon in a ring of the class colour.
local function Portrait(parent, size)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    f.ring = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.ring:SetAllPoints()
    f.ring:SetTexture(WHITE8)
    Circle(f, f.ring)
    f.face = f:CreateTexture(nil, "ARTWORK", nil, 2)
    f.face:SetPoint("CENTER")
    f.face:SetSize(size - 4, size - 4)
    Circle(f, f.face)
    f:EnableMouse(true)
    f:SetScript("OnEnter", ShowNameTip)
    f:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    return f
end

local function PaintPortrait(f, m)
    f.member = m
    local c = m.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.class]
    f.ring:SetVertexColor(c and c.r or 0.6, c and c.g or 0.6, c and c.b or 0.6, 1)
    if m.class and Overlord.UI and Overlord.UI.SetClassIcon then
        f.face:SetVertexColor(1, 1, 1, 1)
        Overlord.UI.SetClassIcon(f.face, m.class)
        -- (GetTexCoord gives the four corners: ULx, ULy, LLx, LLy, URx, URy, LRx, LRy.)
        local ulx, uly, _, lly, urx = f.face:GetTexCoord()
        local l, r, t, b = ulx, urx, uly, lly
        if l and r and t and b then
            local dx, dy = (r - l) * 0.07, (b - t) * 0.07
            f.face:SetTexCoord(l + dx, r - dx, t + dy, b - dy)
        end
    else
        f.face:SetTexture(WHITE8)
        f.face:SetVertexColor(0.2, 0.2, 0.2, 1)
    end
end

local function Card(parent, w, h)
    local K = Overlord.LeaderboardUI.Kit
    return K.SubPanel(parent, w, h, K.Palette())
end

-- A line of text that is a button (officers' actions: "New order", "Clear"...).
local function Link(parent, size, onClick, justify)
    local K = Kit()
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(120, size + 6)
    b.text = Text(b, size, false, K.GOLD, justify or "LEFT")
    b.text:SetPoint(justify == "RIGHT" and "RIGHT" or "LEFT", b, justify == "RIGHT" and "RIGHT" or "LEFT", 0, 0)
    b:SetScript("OnClick", function(self) if self:IsShown() then onClick(self) end end)
    b:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 1, 1) end)
    b:SetScript("OnLeave", function(self) self.text:SetTextColor(K.GOLD[1], K.GOLD[2], K.GOLD[3]) end)
    function b:SetLabel(text)
        self.text:SetText(text or "")
        self:SetShown(text ~= nil and text ~= "")
        local w = self.text.GetStringWidth and self.text:GetStringWidth() or 0
        self:SetWidth(math.max(20, math.ceil(w) + 4))
    end
    return b
end

-- ---------------------------------------------------------------------------
-- The Fortress tab
-- ---------------------------------------------------------------------------

local function BuildHero(pane)
    local K = Kit()
    local hero = Card(pane, PANE_W, HERO_H)
    hero:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, 0)
    local cloth = K.ResolveClothFile()
    local left = 22
    if cloth then
        local embW = math.floor(K.CLOTH_EMB_PX * ((HERO_H - 6) / K.CLOTH_H_PX) + 0.5)
        local emb = hero:CreateTexture(nil, "BORDER", nil, 1)
        emb:SetPoint("TOPLEFT", 3, -3)
        emb:SetPoint("BOTTOMLEFT", 3, 3)
        emb:SetWidth(embW)
        emb:SetTexture(cloth)
        -- (The plain cloth at the emblem's own scale, in pieces turned back to back: one piece
        -- stretched across the banner smeared its weave into streaks.)
        local segW = math.floor(embW * 135 / 90 + 0.5)
        local plainW = PANE_W - 6 - embW
        hero.plains = {}
        local x = 0
        while x < plainW do
            local w = math.min(segW, plainW - x)
            local seg = hero:CreateTexture(nil, "BORDER", nil, 1)
            seg:SetPoint("TOPLEFT", emb, "TOPRIGHT", x, 0)
            seg:SetPoint("BOTTOMLEFT", emb, "BOTTOMRIGHT", x, 0)
            seg:SetWidth(w)
            seg:SetTexture(cloth)
            seg.frac = w / segW
            hero.plains[#hero.plains + 1] = seg
            x = x + w
        end
        hero.emb = emb
        left = embW + 18
    end
    hero.name = Text(hero, 32, true, K.WHITE)
    hero.name:SetPoint("TOPLEFT", hero, "TOPLEFT", left, -18)
    hero.name:SetWidth(PANE_W - left - 220)
    hero.stats = Text(hero, 13, false, K.SOFT)
    hero.stats:SetPoint("TOPLEFT", hero, "TOPLEFT", left, -56)
    hero.quote = Text(hero, 16, false, K.WHITE)
    hero.quote:SetPoint("TOPLEFT", hero, "TOPLEFT", left, -86)
    hero.quote:SetWidth(PANE_W - left - 220)
    hero.by = Text(hero, 12, false, K.MUTED)
    hero.by:SetPoint("TOPLEFT", hero, "TOPLEFT", left, -114)
    hero.newOrder = Link(hero, 12, function() UI:OpenEditor("order") end)
    hero.newOrder:SetPoint("LEFT", hero.by, "RIGHT", 14, 0)
    hero.clearOrder = Link(hero, 12, function() GH():SetOrder("", 1) end)
    -- (Next to the text itself: the button is only as wide as its text once painted.)
    hero.clearOrder:SetPoint("LEFT", hero.newOrder.text, "RIGHT", 14, 0)
    hero.rankPill = Pill(hero, "", K.GOLD, 120, true)
    hero.rankPill:SetPoint("TOPRIGHT", hero, "TOPRIGHT", -18, -16)
    hero.place = Text(hero, 54, true, K.GOLD, "RIGHT")
    hero.place:SetPoint("TOPRIGHT", hero, "TOPRIGHT", -22, -40)
    hero.placeLine = Text(hero, 11, false, K.SOFT, "RIGHT")
    hero.placeLine:SetPoint("TOPRIGHT", hero, "TOPRIGHT", -20, -106)
    hero.placeSub = Text(hero, 11, false, K.MUTED, "RIGHT")
    hero.placeSub:SetPoint("TOPRIGHT", hero, "TOPRIGHT", -20, -124)
    pane.hero = hero
end

local function BuildNext(pane)
    local K = Kit()
    local card = Card(pane, NEXT_W, MID_H)
    card:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, -(HERO_H + GAP))
    card.pill = Pill(card, T("GH_NEXT_PILL"), K.ORANGE, 210)
    card.pill:SetPoint("TOPLEFT", card, "TOPLEFT", 18, -18)
    card.inLabel = Text(card, 12, false, K.MUTED, "RIGHT")
    card.inLabel:SetPoint("TOPRIGHT", card, "TOPRIGHT", -138, -26)
    card.count = Text(card, 24, false, K.GOLD, "RIGHT")
    card.count:SetPoint("TOPRIGHT", card, "TOPRIGHT", -20, -18)
    card.title = Text(card, 30, true, K.WHITE)
    card.title:SetPoint("TOPLEFT", card, "TOPLEFT", 18, -58)
    card.title:SetWidth(NEXT_W - 36)
    card.line = Text(card, 14, false, K.SOFT)
    card.line:SetPoint("TOPLEFT", card, "TOPLEFT", 18, -102)
    card.line:SetWidth(NEXT_W - 36)
    card.note = Text(card, 13, false, K.MUTED)
    card.note:SetPoint("TOPLEFT", card, "TOPLEFT", 18, -128)
    card.note:SetWidth(NEXT_W - 36)
    card.going = K.MakeTabBtn(card, 150, 36, T("GH_GOING_BTN"), nil, function() UI:ToggleGoing() end)
    card.going:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 18, 22)
    card.faces = {}
    for i = 1, UI.GOING_FACES do
        local p = Portrait(card, 38)
        p:SetPoint("LEFT", card.going, "RIGHT", 20 + (i - 1) * 44, 0)
        if p.SetFrameLevel then p:SetFrameLevel(card:GetFrameLevel() + i) end
        card.faces[i] = p
    end
    card.goingText = Text(card, 14, false, K.WHITE)
    -- The whole list of who comes, on hover.
    card.goingHover = CreateFrame("Frame", nil, card)
    card.goingHover:SetSize(120, 24)
    card.goingHover:EnableMouse(true)
    card.goingHover:SetScript("OnEnter", function(self) UI:ShowGoingTip(self) end)
    card.goingHover:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    card.edit = Link(card, 12, function() UI:OpenEditor("event", UI._shownEvent) end, "RIGHT")
    card.edit:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -18, 8)
    card.delete = Link(card, 12, function()
        if UI._shownEvent then GH():DeleteEvent(UI._shownEvent) end
    end, "RIGHT")
    card.delete:SetPoint("RIGHT", card.edit.text, "LEFT", -14, 0)
    pane.nextCard = card
end

local function BuildCalendar(pane)
    local K = Kit()
    local w = PANE_W - NEXT_W - GAP
    local card = Card(pane, w, MID_H)
    card:SetPoint("TOPLEFT", pane, "TOPLEFT", NEXT_W + GAP, -(HERO_H + GAP))
    -- The day's tile: the month on a red band over the day.
    local tile = CreateFrame("Frame", nil, card)
    tile:SetSize(46, 50)
    tile:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -14)
    local body = Solid(tile, PARCHMENT, 1, "ARTWORK")
    body:SetAllPoints()
    local band = Solid(tile, RED, 1, "ARTWORK", 1)
    band:SetPoint("TOPLEFT")
    band:SetPoint("TOPRIGHT")
    band:SetHeight(15)
    card.tileMonth = Text(tile, 9, false, K.WHITE, "CENTER")
    card.tileMonth:SetPoint("CENTER", band, "CENTER", 0, 0)
    card.tileDay = Text(tile, 22, false, DARK, "CENTER")
    card.tileDay:SetShadowOffset(0, 0)
    card.tileDay:SetPoint("CENTER", tile, "CENTER", 0, -7)
    card.head = Text(card, 22, true, K.WHITE)
    card.head:SetPoint("TOPLEFT", card, "TOPLEFT", 74, -16)
    card.sub = Text(card, 12, false, K.MUTED)
    card.sub:SetPoint("TOPLEFT", card, "TOPLEFT", 74, -44)
    card.newBtn = K.MakeTabBtn(card, 92, 22, "+ " .. T("GH_NEW_EVENT"), nil, function()
        UI:OpenEditor("event", nil, UI._selectedDay)
    end)
    card.newBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -16)
    card.prev = Link(card, 16, function() UI:ShiftMonth(-1) end, "RIGHT")
    card.prev:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14 - 92 - 34, -16)
    card.prev:SetLabel("<")
    card.next = Link(card, 16, function() UI:ShiftMonth(1) end, "RIGHT")
    card.next:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14 - 92 - 12, -16)
    card.next:SetLabel(">")
    local x0 = math.floor((w - 7 * CAL_COL) / 2)
    local names = Split(T("GH_WEEKDAYS"))
    for i = 1, 7 do
        local fs = Text(card, 10, false, i >= 6 and RED or K.MUTED, "CENTER")
        fs:SetPoint("TOPLEFT", card, "TOPLEFT", x0 + (i - 1) * CAL_COL, -76)
        fs:SetSize(CAL_COL, 14)
        fs:SetText(names[i])
    end
    card.cells = {}
    for i = 1, 42 do
        local col, line = (i - 1) % 7, math.floor((i - 1) / 7)
        local cell = CreateFrame("Button", nil, card)
        cell:SetSize(CAL_COL, CAL_ROW)
        cell:SetPoint("TOPLEFT", card, "TOPLEFT", x0 + col * CAL_COL, -94 - line * CAL_ROW)
        cell.sel = Solid(cell, K.GOLD, 0.25)
        cell.sel:SetPoint("CENTER")
        cell.sel:SetSize(34, 24)
        cell.today = Solid(cell, K.GOLD, 1, "BACKGROUND", 1)
        cell.today:SetPoint("CENTER")
        cell.today:SetSize(30, 22)
        cell.day = Text(cell, 13, false, K.WHITE, "CENTER")
        cell.day:SetPoint("CENTER", cell, "CENTER", 0, 1)
        cell.dot = cell:CreateTexture(nil, "OVERLAY")
        cell.dot:SetSize(5, 5)
        cell.dot:SetPoint("BOTTOM", cell, "BOTTOM", 0, 0)
        cell.dot:SetTexture(WHITE8)
        cell.dot:SetVertexColor(K.ORANGE[1], K.ORANGE[2], K.ORANGE[3], 1)
        Circle(cell, cell.dot)
        cell:SetScript("OnClick", function(self) UI:ClickDay(self.date) end)
        cell:SetScript("OnEnter", function(self) UI:ShowDayTip(self) end)
        cell:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        card.cells[i] = cell
    end
    pane.calCard = card
end

local function LowCard(pane, i, pill, color, pillW)
    local card = Card(pane, LOW_W, LOW_H)
    card:SetPoint("TOPLEFT", pane, "TOPLEFT", (i - 1) * (LOW_W + GAP), -(HERO_H + MID_H + 2 * GAP))
    Pill(card, pill, color, pillW):SetPoint("TOPLEFT", card, "TOPLEFT", 16, -16)
    return card
end

local function BuildLow(pane)
    local K = Kit()
    local war = LowCard(pane, 1, T("GH_WAR_PILL"), RED, 150)
    war.action = Link(war, 12, function() UI:WarAction() end, "RIGHT")
    war.action:SetPoint("TOPRIGHT", war, "TOPRIGHT", -16, -16)
    war.logo = war:CreateTexture(nil, "ARTWORK")
    war.logo:SetSize(42, 42)
    war.logo:SetPoint("TOPLEFT", war, "TOPLEFT", 14, -48)
    war.enemy = Text(war, 20, true, K.HORDE)
    war.enemy:SetPoint("TOPLEFT", war, "TOPLEFT", 62, -52)
    war.enemy:SetWidth(LOW_W - 80)
    war.since = Text(war, 11, false, K.MUTED)
    war.since:SetPoint("TOPLEFT", war, "TOPLEFT", 62, -76)
    war.since:SetWidth(LOW_W - 80)
    war.score = Text(war, 30, true, K.WHITE)
    war.score:SetPoint("BOTTOMLEFT", war, "BOTTOMLEFT", 16, 14)
    war.scoreLabel = Text(war, 12, false, K.SOFT)
    war.scoreLabel:SetPoint("BOTTOMLEFT", war.score, "BOTTOMRIGHT", 8, 4)
    war.sites = Text(war, 11, false, K.MUTED, "RIGHT")
    -- (A row above the score: a long score label never runs into it.)
    war.sites:SetPoint("BOTTOMRIGHT", war, "BOTTOMRIGHT", -16, 52)
    war.tipZone = CreateFrame("Frame", nil, war)
    war.tipZone:SetPoint("TOPLEFT", war, "TOPLEFT", 0, -40)
    war.tipZone:SetPoint("BOTTOMRIGHT", war, "BOTTOMRIGHT", 0, 0)
    war.tipZone:EnableMouse(true)
    war.tipZone:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(T("GH_WAR_PILL"), 1, 0.82, 0)
        GameTooltip:AddLine(T("GH_WAR_TIP"), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    war.tipZone:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    pane.warCard = war

    local ch = LowCard(pane, 2, T("GH_CHALLENGE_PILL"), K.GOLD, 170)
    ch.action = Link(ch, 12, function() UI:OpenEditor("challenge") end, "RIGHT")
    ch.action:SetPoint("TOPRIGHT", ch, "TOPRIGHT", -16, -16)
    ch.goal = Text(ch, 20, true, K.WHITE)
    ch.goal:SetPoint("TOPLEFT", ch, "TOPLEFT", 16, -48)
    ch.goal:SetWidth(LOW_W - 32)
    ch.done = Text(ch, 13, false, K.SOFT)
    ch.done:SetPoint("TOPLEFT", ch, "TOPLEFT", 16, -74)
    ch.track = Solid(ch, { 0, 0, 0 }, 0.6, "ARTWORK")
    ch.track:SetPoint("BOTTOMLEFT", ch, "BOTTOMLEFT", 16, 22)
    ch.track:SetSize(LOW_W - 32, 12)
    ch.fill = Solid(ch, K.ALLY, 0.95, "ARTWORK", 1)
    ch.fill:SetPoint("LEFT", ch.track, "LEFT", 0, 0)
    ch.fill:SetHeight(12)
    ch.trackW = LOW_W - 32
    ch.pct = Text(ch, 13, false, K.WHITE, "RIGHT")
    ch.pct:SetPoint("BOTTOMRIGHT", ch, "BOTTOMRIGHT", -16, 38)
    ch.left = Text(ch, 11, false, K.MUTED)
    ch.left:SetPoint("BOTTOMLEFT", ch, "BOTTOMLEFT", 16, 38)
    pane.challengeCard = ch

    local on = LowCard(pane, 3, T("GH_ONLINE_PILL"), K.GREEN, 170)
    on.action = Text(on, 12, false, K.MUTED, "RIGHT")
    on.action:SetPoint("TOPRIGHT", on, "TOPRIGHT", -16, -20)
    on.faces = {}
    for i = 1, UI.ONLINE_FACES do
        local p = Portrait(on, 30)
        p:SetPoint("TOPLEFT", on, "TOPLEFT", 16 + ((i - 1) % 8) * 38, -52 - math.floor((i - 1) / 8) * 40)
        on.faces[i] = p
    end
    -- More than the faces hold: one class icon each, how many, the first names on hover.
    on.classes = {}
    for i, class in ipairs(UI.CLASS_ORDER) do
        local cell = Portrait(on, 30)
        cell:SetPoint("TOPLEFT", on, "TOPLEFT", 16 + ((i - 1) % 5) * 62, -52 - math.floor((i - 1) / 5) * 40)
        cell.class = class
        cell.count = Text(cell, 14, false, K.WHITE)
        cell.count:SetPoint("LEFT", cell, "RIGHT", 5, 0)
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
        cell:Hide()
        on.classes[i] = cell
    end
    pane.onlineCard = on
end

local function BuildFortressPane(f)
    local K = Kit()
    local pane = K.NewPane(f, HEADER_H)
    BuildHero(pane)
    BuildNext(pane)
    BuildCalendar(pane)
    BuildLow(pane)
    pane.noGuild = Text(pane, 16, false, K.MUTED, "CENTER")
    pane.noGuild:SetPoint("CENTER", pane, "CENTER", 0, 0)
    pane.noGuild:SetText(T("GH_NO_GUILD"))
    pane.parts = { pane.hero, pane.nextCard, pane.calCard, pane.warCard, pane.challengeCard, pane.onlineCard }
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
    local ed = K.CreateInsetCard(f, 560, 64 + FORM_ROWS * 30 + 44)
    ed:SetPoint("CENTER", f, "CENTER", 0, 0)
    if ed.SetFrameLevel and f.GetFrameLevel then ed:SetFrameLevel(f:GetFrameLevel() + 40) end
    ed:EnableMouse(true)
    -- (The card lets the window show through: under a form, a full ground.)
    local ground = ed:CreateTexture(nil, "BACKGROUND", nil, -8)
    ground:SetPoint("TOPLEFT", 3, -3)
    ground:SetPoint("BOTTOMRIGHT", -3, 3)
    ground:SetColorTexture(0.03, 0.025, 0.02, 1)
    ed:Hide()
    ed.title = Text(ed, 18, true, K.GOLD, "CENTER")
    ed.title:SetPoint("TOP", ed, "TOP", 0, -14)
    ed.rows = {}
    for i = 1, FORM_ROWS do
        local label = Text(ed, 12, false, K.SOFT, "RIGHT")
        label:SetPoint("TOPRIGHT", ed, "TOPLEFT", 120, -52 - (i - 1) * 30)
        label:SetWidth(108)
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

function UI:ToggleGoing()
    local gh, id = GH(), self._shownEvent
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

local function PaintHero(hero, s)
    local K = Kit()
    local gh = GH()
    if hero.emb then
        local ally = Overlord.PlayerFaction == "Alliance"
        hero.emb:SetTexCoord(ally and 240 / 512 or 485 / 512, ally and 150 / 512 or 395 / 512, K.CLOTH_V_TOP, K.CLOTH_V_BOT)
        -- (One alpha for all: the cloth runs on from the emblem's edge, so a step would show as a seam.)
        hero.emb:SetVertexColor(1, 1, 1, 0.5)
        local near, far = ally and 150 or 395, ally and 15 or 260
        for i, seg in ipairs(hero.plains) do
            local a, b = near, far
            if i % 2 == 0 then a, b = far, near end
            seg:SetTexCoord(a / 512, (a + (b - a) * seg.frac) / 512, K.CLOTH_V_TOP, K.CLOTH_V_BOT)
            seg:SetVertexColor(1, 1, 1, 0.5)
        end
    end
    hero.name:SetText("<" .. s.guild .. ">")
    hero.stats:SetText(string.format(T("GH_STATS"), K.Hex(K.WHITE) .. (s.onlineCount or 0) .. "|r",
        K.Hex(K.WHITE) .. s.overlord .. "|r", K.Hex(K.WHITE) .. K.Num(s.weekKills) .. "|r"))
    local o = s.order
    if o then
        hero.quote:SetText("« " .. o.text .. " »")
        hero.quote:SetTextColor(1, 1, 1)
        local m = gh:Member(o.author)
        hero.by:SetText(string.format(T("GH_ORDER_BY"), o.author, m and m.rank or "",
            Lasting(s.now - (tonumber(o.at) or s.now)), Lasting((tonumber(o.untilAt) or s.now) - s.now)))
    else
        hero.quote:SetText(T("GH_NO_ORDER"))
        hero.quote:SetTextColor(K.MUTED[1], K.MUTED[2], K.MUTED[3])
        hero.by:SetText("")
    end
    hero.newOrder:SetLabel(s.canEdit and T("GH_NEW_ORDER") or nil)
    hero.clearOrder:SetLabel(s.canEdit and o and T("GH_CLEAR") or nil)
    hero.rankPill.text:SetText(tostring(s.myRank or ""))
    hero.rankPill:SetShown((s.myRank or "") ~= "")
    hero.place:SetText(s.place and ("#" .. s.place) or "-")
    hero.placeLine:SetText(T("GH_IN_FACTION"))
    hero.placeSub:SetText(s.guilds and s.guilds > 0 and string.format(T("GH_OF_GUILDS"), s.guilds) or "")
end

local function PaintNext(card, s)
    local K = Kit()
    local item = s.shown
    local e = item and item.e
    card.pill.text:SetText(T(s.pinned and "GH_DAY_PILL" or "GH_NEXT_PILL"))
    card.edit:SetLabel(e and s.canEdit and T("GH_EDIT") or nil)
    card.delete:SetLabel(e and s.canEdit and T("GH_DELETE") or nil)
    if not e then
        card.count:SetText("")
        card.inLabel:SetText("")
        card.title:SetText(T("GH_NO_NEXT"))
        card.line:SetText(T(s.canEdit and "GH_NO_NEXT_OFFICER" or "GH_NO_NEXT_SUB"))
        card.note:SetText("")
        card.going:Hide()
        card.goingText:SetText("")
        card.goingHover:Hide()
        for _, face in ipairs(card.faces) do face:Hide() end
        return
    end
    local left = e.start - s.now
    if left > 0 then
        card.inLabel:SetText(T("GH_STARTS_IN"))
        card.count:SetText(Lasting(left))
    else
        card.inLabel:SetText("")
        card.count:SetText(T("GH_UNDER_WAY"))
    end
    card.title:SetText(e.title)
    local line = K.Hex(K.ORANGE) .. When(e.start) .. "|r"
    if (e.place or "") ~= "" then line = line .. "  ·  " .. e.place end
    card.line:SetText(line .. "  ·  " .. string.format(T("GH_CALLED_BY"), e.author))
    card.note:SetText((e.note or "") ~= "" and ("« " .. e.note .. " »") or "")
    card.going:Show()
    local mine = s.going
    K.StyleTabBtn(card.going, mine)
    local label = T(mine and "GH_NOT_GOING" or "GH_GOING_BTN")
    if card.going.label then card.going.label:SetText(label) elseif card.going.SetText then card.going:SetText(label) end
    local shown = 0
    for i, face in ipairs(card.faces) do
        local name = s.goingList[i]
        face:SetShown(name ~= nil)
        if name then
            local m = GH():Member(name) or { name = name }
            PaintPortrait(face, m)
            shown = i
        end
    end
    card.goingText:ClearAllPoints()
    if shown > 0 then
        card.goingText:SetPoint("LEFT", card.faces[shown], "RIGHT", 12, 0)
    else
        card.goingText:SetPoint("LEFT", card.going, "RIGHT", 20, 0)
    end
    card.goingText:SetText(string.format(T("GH_GOING_N"), #s.goingList))
    card.goingHover:ClearAllPoints()
    card.goingHover:SetPoint("LEFT", card.goingText, "LEFT", 0, 0)
    card.goingHover:SetShown(#s.goingList > 0)
end

local function PaintCalendar(card, s)
    local K = Kit()
    local today = date("*t", s.now)
    -- (The month kept from an earlier look, brought back between this month and the two after.)
    local base = today.year * 12 + today.month - 1
    local index = UI._month and (UI._month.year * 12 + UI._month.month - 1) or base
    index = math.max(base, math.min(base + 2, index))
    local month = { year = math.floor(index / 12), month = index % 12 + 1 }
    UI._month = index ~= base and month or nil
    local months = Split(T("GH_MONTHS"))
    local short = Split(T("GH_MONTHS_SHORT"))
    card.tileMonth:SetText(short[today.month] or "")
    card.tileDay:SetText(today.day)
    card.head:SetText((months[month.month] or "") .. " " .. month.year)
    local marks, planned = {}, 0
    for _, item in ipairs(s.upcoming) do
        local t = date("*t", item.e.start)
        if t.year == month.year and t.month == month.month then
            marks[t.day] = true
            planned = planned + 1
        end
    end
    card.sub:SetText(string.format(T("GH_PLANNED"), planned))
    card.newBtn:SetShown(s.canEdit == true)
    local base = today.year * 12 + today.month
    local index = month.year * 12 + month.month
    card.prev:SetShown(index > base)
    card.next:SetShown(index < base + 2)
    local first, days = Weekday(month.year, month.month, 1), DaysIn(month.year, month.month)
    local isThisMonth = month.year == today.year and month.month == today.month
    local sel = UI._selectedDay
    for i, cell in ipairs(card.cells) do
        local d = i - first + 1
        local inMonth = d >= 1 and d <= days
        cell:SetShown(inMonth)
        if inMonth then
            cell.date = { year = month.year, month = month.month, day = d }
            local isToday = isThisMonth and d == today.day
            local past = isThisMonth and d < today.day
            cell.today:SetShown(isToday)
            cell.sel:SetShown(sel ~= nil and sel.year == month.year and sel.month == month.month and sel.day == d
                and not isToday)
            cell.day:SetText(d)
            local c = isToday and DARK or (past and K.MUTED or (marks[d] and K.ORANGE or K.WHITE))
            cell.day:SetTextColor(c[1], c[2], c[3])
            cell.day:SetShadowOffset(isToday and 0 or 1, isToday and 0 or -1)
            cell.dot:SetShown(marks[d] and not isToday and true or false)
        else
            cell.date = nil
        end
    end
end

local function PaintLow(pane, s)
    local K = Kit()
    local war, w = pane.warCard, s.war
    if w then
        war.logo:SetTexture(K.FactionLogo(w.faction))
        war.logo:Show()
        war.enemy:SetText(w.enemy)
        local c = K.SideColor(w.faction)
        war.enemy:SetTextColor(c[1], c[2], c[3])
        war.since:SetText(string.format(T("GH_WAR_SINCE"), Lasting(s.now - (tonumber(w.since) or s.now))))
        war.score:SetText(K.Num(s.warScore))
        war.scoreLabel:SetText(T("GH_WAR_SCORE"))
        war.sites:SetText(string.format(T("GH_WAR_SITES"), s.warTook, s.warLost))
    else
        war.logo:Hide()
        war.enemy:SetText(T("GH_NO_WAR"))
        war.enemy:SetTextColor(K.MUTED[1], K.MUTED[2], K.MUTED[3])
        war.since:SetText("")
        war.score:SetText("")
        war.scoreLabel:SetText("")
        war.sites:SetText("")
    end
    war.action:SetLabel(s.canEdit and T(w and "GH_END_WAR" or "GH_DECLARE") or nil)

    local ch, c = pane.challengeCard, s.challenge
    if c then
        ch.goal:SetText(string.format(T("GH_CHALLENGE_GOAL"), K.Num(c.goal)))
        ch.goal:SetTextColor(1, 1, 1)
        ch.done:SetText(string.format(T("GH_CHALLENGE_DONE"), K.Num(s.weekKills), K.Num(c.goal)))
        local k = math.min(1, s.weekKills / math.max(1, c.goal))
        ch.fill:SetWidth(math.max(1, math.floor(ch.trackW * k)))
        local fc = K.SideColor(Overlord.PlayerFaction)
        ch.fill:SetColorTexture(fc[1], fc[2], fc[3], 0.95)
        ch.fill:Show()
        ch.track:Show()
        ch.pct:SetText(math.floor(k * 100) .. " %")
        ch.left:SetText(string.format(T("GH_LEFT"), Lasting(s.weekLeft)))
    else
        ch.goal:SetText(T("GH_NO_CHALLENGE"))
        ch.goal:SetTextColor(K.MUTED[1], K.MUTED[2], K.MUTED[3])
        ch.done:SetText("")
        ch.fill:Hide()
        ch.track:Hide()
        ch.pct:SetText("")
        ch.left:SetText("")
    end
    ch.action:SetLabel(s.canEdit and T(c and "GH_EDIT" or "GH_SET") or nil)

    local on = pane.onlineCard
    -- (Up to 16: their faces. More: how many of each class, one walk of the list kept 10 s.)
    local byClass = #s.online > #on.faces
    for i, face in ipairs(on.faces) do
        local m = not byClass and s.online[i] or nil
        face:SetShown(m ~= nil)
        if m then PaintPortrait(face, m) end
    end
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
            local cell = on.classes[slot]
            cell.class = class
            PaintPortrait(cell, { class = class })
            cell.member = nil
            cell.total, cell.names = n, names[class]
            cell.count:SetText(n)
            cell:Show()
        end
    end
    for i = slot + 1, #on.classes do on.classes[i]:Hide() end
    -- ("3 of 41": those with Overlord among everybody online.)
    on.action:SetText(string.format(T("GH_ONLINE_N"), #s.online, s.onlineCount or #s.online))
end

-- Everything the Fortress shows, read once per paint.
function UI:Snapshot()
    local gh, wr = GH(), Overlord.WarRoom
    local now = Now()
    local s = { now = now, guild = gh:GuildName() }
    if not s.guild then return s end
    local book = gh:Book(false)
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
    -- (Only those with Overlord, a handful even in a guild of hundreds; the banner counts everybody.)
    s.onlineCount = #roster.online
    s.online = gh:OverlordOnline()
    -- Those online who run Overlord: their faces carry its icon, and the banner counts them.
    s.overlord = 0
    s.overlord = #s.online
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
    local has = s.guild ~= nil
    pane.noGuild:SetShown(not has)
    for _, part in ipairs(pane.parts) do part:SetShown(has) end
    if not has then return end
    PaintHero(pane.hero, s)
    PaintNext(pane.nextCard, s)
    PaintCalendar(pane.calCard, s)
    PaintLow(pane, s)
end

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------

local TABS = { fortress = "fortressPane", week = "weekPane" }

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

    f.fortressPane = BuildFortressPane(f)
    f.weekPane = Overlord.WarRoom:BuildGuildWeekPane(f, HEADER_H, PANE_W)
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
    f.weekPane:SetShown(tab == "week")
    if tab == "week" then
        Overlord.WarRoom:PaintGuildWeek(f.weekPane)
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
    -- (The roster read fresh for the faces online; the game answers within seconds.)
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
