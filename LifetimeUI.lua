-- LifetimeUI.lua: the all-time ranking window (Overlord Forever, 2.9.0).
--
-- The honorable kills of world PvP of every character's whole life, as the game counts them
-- (the open world line of the statistics, LifetimeBoard.lua),
-- in a window of their own: players on the left, guilds on the right, a guild's total being the sum
-- of its members who use Overlord. The same frame, tables, rows and scroll bars as the weekly
-- ranking (LeaderboardUI.Kit), which knows nothing of this one. Nothing is sent from here but the
-- board's own catch-up (SideBoards:Opened, bounded there). Nothing in an instance.

Overlord = Overlord or {}
local L = Overlord.L or {}
local UI = Overlord.LifetimeUI or {}
Overlord.LifetimeUI = UI

local ROWS, TOP, FOOT = 18, 132, 58
local SEARCH_DELAY = 0.2
local frame

local function Kit() return Overlord.LeaderboardUI and Overlord.LeaderboardUI.Kit end

local function Number(value)
    return BreakUpLargeNumbers and BreakUpLargeNumbers(value) or tostring(value)
end

-- 2.9.2: the faction totals from a million on, in millions with two decimals cut (never rounded
-- up: 1,999,999 reads 1.99 M). The exact figures are in the tooltip of the line.
local function Short(value)
    value = math.floor(tonumber(value) or 0)
    if value < 1000000 then return Number(value) end
    local hundredths = math.floor(value / 10000)
    return string.format(L.LIFETIME_MILLIONS or "%sM", string.format("%d%s%02d",
        math.floor(hundredths / 100), L.LIFETIME_DECIMAL or ".", hundredths % 100))
end
UI.Short = Short

local function GridButton()
    local ui = Overlord.UI
    if ui and ui.ScheduleActionGridActiveRefresh then ui:ScheduleActionGridActiveRefresh() end
end

local function Header(band, point, x, width, text, P)
    local fs = band:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("CENTER", band, point, x, 0)
    fs:SetWidth(width)
    fs:SetJustifyH("CENTER")
    fs:SetWordWrap(false)
    fs:SetText(text)
    Kit().HeaderColor(fs, P)
    return fs
end

-- ============================================================
-- Tables
-- ============================================================

-- One table: its scroll area and a pool of rows, as many as can be seen.
local function CreateList(panel, width, rowHeight, create, paint)
    local K = Kit()
    local list = { rowHeight = rowHeight, pool = {}, count = 0 }
    local scroll = CreateFrame("ScrollFrame", nil, panel)
    scroll:SetSize(width, ROWS * K.KILL_ROW_H)
    scroll:SetPoint("TOP", panel, "TOP", 0, -4)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(width, ROWS * K.KILL_ROW_H)
    scroll:SetScrollChild(child)
    local up, down = K.Indicators(panel, scroll)
    K.Rail(scroll, panel, up, down, K.Palette())
    list.scroll, list.child = scroll, child
    list.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    list.empty:SetPoint("CENTER", panel, "CENTER", 0, 0)
    list.empty:SetWidth(width - 60)
    list.empty:Hide()

    function list.Wheel(_, delta)
        local target = (scroll:GetVerticalScroll() or 0) - delta * rowHeight * 3
        scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange() or 0, target)))
    end
    function list.Paint(force)
        local first, size, total = K.Window(scroll, rowHeight, list.count)
        local P = K.Palette()
        for i = #list.pool + 1, size do
            local row = create(child, i, P)
            row:EnableMouseWheel(true)
            row:SetScript("OnMouseWheel", list.Wheel)
            list.pool[i] = row
        end
        for slot = 1, size do
            local index = first + slot - 1
            local row = K.RingRow(list.pool, index, size)
            if index <= total then
                local moved = K.PrepareRow(row, index, rowHeight, P)
                if force or moved or not row:IsShown() then paint(row, list.items and list.items[index] or index, P) end
                row:Show()
            else
                row:Hide()
            end
        end
        K.HideUnused(list.pool, size)
    end
    -- items nil: the lines are 1 to count themselves.
    function list.Show(items, count, empty)
        list.items, list.count = items, count
        K.Extent(scroll, child, count, rowHeight)
        list.empty:SetText(empty or "")
        list.empty:SetShown(count == 0)
        list.Paint(true)
        K.ShowIndicators(scroll, up, down)
    end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", list.Wheel)
    scroll:HookScript("OnVerticalScroll", function()
        list.Paint(false)
        K.ShowIndicators(scroll, up, down)
    end)
    return list
end

local function PlayerTip(row)
    local name = row._player
    local total, _, class, _, _, guild = Overlord.Lifetime:Row(name)
    if not total then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local r, g, b = Kit().ClassColor(class)
    GameTooltip:AddLine(name, r or 1, g or 1, b or 1)
    if guild ~= "" then
        GameTooltip:AddLine(string.format(L.LB_ROW_GUILD or "Guild: %s", guild), 0.4, 1, 0.4)
    end
    GameTooltip:AddLine(Number(total), 1, 0.82, 0)
    GameTooltip:Show()
end

-- The weekly table's row; the place of its two counts holds one total.
local function CreatePlayerRow(parent, index, P)
    local K = Kit()
    local row = Overlord.LeaderboardUI:CreateRow(parent, index, -(index - 1) * K.KILL_ROW_H, P)
    local cols = K.KillColumns()
    row.kills:ClearAllPoints()
    row.kills:SetPoint("CENTER", row, "LEFT", (cols.kills.left + cols.kb.right) / 2, 0)
    row.kills:SetWidth(cols.kb.right - cols.kills.left)
    row.kb:Hide()
    row:SetScript("OnEnter", PlayerTip)
    return row
end

local function PaintPlayer(row, rank, P)
    local K = Kit()
    local name = frame.view.players[rank]
    local total, faction, class, race, sex = Overlord.Lifetime:Row(name)
    row._player = name
    local medal = K.MEDALS[rank]
    K.Glow(row, rank, rank == frame.view.place)
    row.crest:SetTexture(K.CRESTS[faction])
    row.crest:SetShown(K.CRESTS[faction] ~= nil)
    row.rank:SetText(rank)
    K.Secondary(row.rank, P, medal)
    if row.raceIconHolder then row.raceIconHolder:SetShown(race ~= nil and K.RaceIcon(row.raceIcon, race, sex) and true or false) end
    K.ClassIcon(row.classIcon, class or "UNKNOWN")
    local r, g, b = K.ClassColor(class)
    row.name:SetText(name)
    row.name:SetTextColor(r or P.white[1], g or P.white[2], b or P.white[3])
    row.kills:SetText(Number(total or 0))
    K.Secondary(row.kills, P, medal)
end

local GUILD_COLS = { rank = -162, name = -52, nameW = 180, members = 67, membersW = 56, total = 131, totalW = 72 }

local function GuildTip(row)
    if row.hover then row.hover:Show() end
    local entry = row._guild
    if not entry then return end
    local side = Kit().SIDES[entry.faction] or { 1, 1, 1 }
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine("<" .. entry.guild .. ">", side[1], side[2], side[3])
    GameTooltip:AddLine(string.format((L.LB_GUILD_TIP_SUMMARY or "%d ranked members, %d HK"):gsub("%%d", "%%s"), entry.members, Number(entry.total)), 0.8, 0.8, 0.8)
    local only = UI.guild and UI.guild.guild == entry.guild and UI.guild.faction == entry.faction
    GameTooltip:AddLine(only and (L.LIFETIME_ALL or "Click: everyone again") or L.LB_GUILD_TIP_CLICK or "Click: all its members", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function CreateGuildRow(parent, index, P)
    local row = Overlord.LeaderboardUI:CreateGuildRow(parent, index, -(index - 1) * Kit().GUILD_ROW_H, P)
    for part, at in pairs({ name = { GUILD_COLS.name, GUILD_COLS.nameW }, members = { GUILD_COLS.members, GUILD_COLS.membersW },
        kills = { GUILD_COLS.total, GUILD_COLS.totalW } }) do
        row[part]:ClearAllPoints()
        row[part]:SetPoint("CENTER", row, "CENTER", at[1], 0)
        row[part]:SetWidth(at[2])
    end
    row.points:Hide()
    row:SetScript("OnEnter", GuildTip)
    row:SetScript("OnLeave", function(self)
        if self.hover then self.hover:Hide() end
        GameTooltip:Hide()
    end)
    row:SetScript("OnMouseUp", function(self, button)
        if button == "LeftButton" and self._guild then UI:ToggleGuild(self._guild) end
    end)
    return row
end

local function PaintGuild(row, place, P)
    local K = Kit()
    local entry = frame.view.guilds[place]
    row._guild = entry
    local medal, side = K.MEDALS[entry.place], K.SIDES[entry.faction] or P.white
    K.Glow(row, entry.place, frame.view.guildPlace == entry.place)
    row.selected:SetShown(UI.guild ~= nil and UI.guild.guild == entry.guild and UI.guild.faction == entry.faction)
    row.rank:SetText(entry.place)
    K.Secondary(row.rank, P, medal)
    row.name:SetText(entry.guild)
    row.name:SetTextColor(side[1], side[2], side[3])
    row.members:SetText(entry.members)
    row.members:SetTextColor(0.8, 0.8, 0.8)
    row.kills:SetText(Number(entry.total))
    K.Secondary(row.kills, P, medal)
end

-- ============================================================
-- Window
-- ============================================================

function UI:CreateFrame()
    local K = Kit()
    if frame or not CreateFrame or not Overlord.UI or not K then return frame end
    local P = K.Palette()
    local tablesH = ROWS * K.KILL_ROW_H + 8
    local width = 2 * K.PAD + K.MAIN_W + K.COL_GAP + K.GUILD_W
    local height = TOP + K.HEADER_H + 4 + tablesH + FOOT
    local f = CreateFrame("Frame", "OverlordLifetimeFrame", UIParent, "BackdropTemplate")
    f:Hide()
    f:SetSize(width, height)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    K.Backdrop(f, P)
    f:SetFrameStrata("HIGH")
    f:SetFrameLevel(50)
    if f.SetToplevel then f:SetToplevel(true) end
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    local solid = CreateFrame("Frame", nil, f)
    solid:SetPoint("TOPLEFT", 4, -4)
    solid:SetPoint("BOTTOMRIGHT", -4, 4)
    solid:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
    local fill = solid:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.026, 0.026, 0.026, 1)
    f.bgBorder = Overlord.UI.ApplyWoodenNeutralFrame and Overlord.UI.ApplyWoodenNeutralFrame(f)
    -- The weekly ranking's picture, over the dark panels and under the wood.
    local keyart = CreateFrame("Frame", nil, f)
    keyart:SetPoint("TOPLEFT", 8, -8)
    keyart:SetPoint("BOTTOMRIGHT", -8, 8)
    keyart:SetFrameLevel(f:GetFrameLevel() + 15)
    keyart:SetClipsChildren(true)
    local picture = keyart:CreateTexture(nil, "ARTWORK")
    picture:SetTexture(K.KEYART.texture)
    picture:SetBlendMode("ADD")
    picture:SetAlpha(K.KEYART.alpha)
    picture:SetPoint("CENTER")
    picture:SetSize(math.max(width, height * K.KEYART.ratio), math.max(height, width / K.KEYART.ratio))

    local title = f:CreateFontString(nil, "OVERLAY", "Fancy24Font")
    title:SetPoint("TOP", 0, -27)
    title:SetText(L.LIFETIME_TITLE or "All-time honorable kills")
    title:SetTextColor(P.accent[1], P.accent[2], P.accent[3])
    title:SetShadowOffset(1, -1)
    title:SetShadowColor(0, 0, 0, 0.6)
    -- A long title ("open world", seven languages) shrinks to stay clear of the search box.
    local titleRoom = width - 2 * (K.PAD + 200 + 12)
    f.FitTitle = function()
        local font, size, flags = title:GetFont()
        local w = title:GetStringWidth() or 0
        if font and size and w > titleRoom then
            title:SetFont(font, math.max(14, math.floor(size * titleRoom / w)), flags)
        end
    end
    f.FitTitle()
    f.subtitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.subtitle:SetPoint("TOP", title, "BOTTOM", 0, -3)
    f.subtitle:SetTextColor(0.95, 0.88, 0.70, 1)
    f.totals = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.totals:SetPoint("TOP", f.subtitle, "BOTTOM", 0, -6)
    local hover = CreateFrame("Frame", nil, f)
    hover:SetPoint("TOPLEFT", title, "TOPLEFT")
    hover:SetPoint("BOTTOMRIGHT", title, "BOTTOMRIGHT")
    hover:EnableMouse(true)
    -- (The title still drags the window.)
    hover:RegisterForDrag("LeftButton")
    hover:SetScript("OnDragStart", function() f:StartMoving() end)
    hover:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    hover:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L.LIFETIME_TITLE or "All-time honorable kills", 1, 0.82, 0)
        if L.LIFETIME_TIP then GameTooltip:AddLine(L.LIFETIME_TIP, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    hover:SetScript("OnLeave", GameTooltip_Hide)
    -- The faction totals shortened in millions: the exact figures on hover.
    local totalsHover = CreateFrame("Frame", nil, f)
    totalsHover:SetPoint("TOPLEFT", f.totals, "TOPLEFT")
    totalsHover:SetPoint("BOTTOMRIGHT", f.totals, "BOTTOMRIGHT")
    totalsHover:EnableMouse(true)
    totalsHover:RegisterForDrag("LeftButton")
    totalsHover:SetScript("OnDragStart", function() f:StartMoving() end)
    totalsHover:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    totalsHover:SetScript("OnEnter", function(self)
        local exact = f.exactTotals
        if not exact then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(exact, 1, 1, 1)
        GameTooltip:Show()
    end)
    totalsHover:SetScript("OnLeave", GameTooltip_Hide)

    -- Players and guilds searched at once, as in the weekly ranking.
    local panel = K.SubPanel(f, 200, 28, P, { header = true })
    panel:SetPoint("TOPLEFT", f, "TOPLEFT", K.PAD, -20)
    local box = CreateFrame("EditBox", nil, panel)
    box:SetPoint("TOPLEFT", 10, -2)
    box:SetPoint("BOTTOMRIGHT", -10, 2)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetAutoFocus(false)
    box:SetMaxLetters(64)
    local hint = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("LEFT")
    hint:SetText(L.LB_SEARCH_PLACEHOLDER or "Player or guild...")
    hint:SetTextColor(P.muted[1], P.muted[2], P.muted[3])
    box:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        hint:SetShown(text == "")
        UI:Search(text)
    end)
    box:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnHide", function(self) self:ClearFocus() end)
    f.searchBox = box

    local cols = K.KillColumns()
    local band = K.SubPanel(f, K.MAIN_W, K.HEADER_H, P, { header = true })
    band:SetPoint("TOPLEFT", f, "TOPLEFT", K.PAD, -TOP)
    f.playersTitle = Overlord.LeaderboardUI.AddTableTitle(band, L.LIFETIME_CHARACTERS or "Characters", P)
    Header(band, "LEFT", cols.rank.center, cols.rank.width, "#", P)
    Header(band, "LEFT", cols.race.center, cols.race.width, L.LB_COL_RACE or "Race", P)
    Header(band, "LEFT", cols.class.center, cols.class.width, L.LB_COL_CLASS or "Class", P)
    Header(band, "LEFT", cols.player.center, cols.player.width, L.LIFETIME_COL_CHARACTER or "Character", P)
    Header(band, "LEFT", (cols.kills.left + cols.kb.right) / 2, cols.kb.right - cols.kills.left,
        L.LIFETIME_COL_TOTAL or "Total HK", P)
    local players = K.SubPanel(f, K.MAIN_W, tablesH, P)
    players:SetPoint("TOP", band, "BOTTOM", 0, -4)
    f.players = CreateList(players, K.MAIN_W, K.KILL_ROW_H, CreatePlayerRow, PaintPlayer)

    local guildBand = K.SubPanel(f, K.GUILD_W, K.HEADER_H, P, { header = true })
    guildBand:SetPoint("TOPLEFT", band, "TOPRIGHT", K.COL_GAP, 0)
    Overlord.LeaderboardUI.AddTableTitle(guildBand, L.LB_TABLE_GUILDS or "Guilds", P)
    Header(guildBand, "CENTER", GUILD_COLS.rank, 32, "#", P)
    Header(guildBand, "CENTER", GUILD_COLS.name, GUILD_COLS.nameW, L.LB_COL_GUILD or "Guild", P)
    Header(guildBand, "CENTER", GUILD_COLS.members, GUILD_COLS.membersW, L.LB_COL_MEMBERS or "Members", P)
    Header(guildBand, "CENTER", GUILD_COLS.total, GUILD_COLS.totalW, L.LIFETIME_COL_TOTAL or "Total HK", P)
    local guilds = K.SubPanel(f, K.GUILD_W, tablesH, P)
    guilds:SetPoint("TOP", guildBand, "BOTTOM", 0, -4)
    f.guilds = CreateList(guilds, K.GUILD_W, K.GUILD_ROW_H, CreateGuildRow, PaintGuild)

    f.own = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.own:SetPoint("TOP", players, "BOTTOM", 0, -8)
    f.own:SetWidth(K.MAIN_W)
    f.own:SetWordWrap(false)
    f.ownGuild = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.ownGuild:SetPoint("TOP", guilds, "BOTTOM", 0, -8)
    f.ownGuild:SetWidth(K.GUILD_W)
    f.ownGuild:SetWordWrap(false)

    f:SetScript("OnShow", function(self)
        self:Raise()
        -- (Again here: a font not yet loaded at creation measures zero.)
        self.FitTitle()
        if Overlord.PlayPanelOpenSound then Overlord:PlayPanelOpenSound() end
        GridButton()
        -- (Here and not in Show: the game hides and shows every window around a cinematic.)
        UI:Refresh()
    end)
    f:SetScript("OnHide", function(self)
        if GameTooltip then GameTooltip:Hide() end
        if Overlord.PlayPanelCloseSound then Overlord:PlayPanelCloseSound() end
        -- (Closed, it keeps no list of the players: the board sorts them again when it opens.)
        self.view, self.players.items, self.guilds.items = nil, nil, nil
        self.players.count, self.guilds.count = 0, 0
        if Overlord.Lifetime then Overlord.Lifetime:ForgetView() end
        GridButton()
    end)
    if Overlord.UI.AttachOpenFade then Overlord.UI.AttachOpenFade(f) end
    local function HideWindow() UI:Hide() end
    local cross = Overlord.UI.CreateWC3CloseButton(f, HideWindow, { gold = P.accent })
    cross:SetPoint("TOPRIGHT", -8, -8)
    if f.bgBorder then cross:SetFrameLevel(f.bgBorder:GetFrameLevel() + 5) end
    if Overlord.UI.BindEscapeClose then Overlord.UI.BindEscapeClose(f, HideWindow) end
    frame = f
    return f
end

-- As tall as the weekly ranking's rule allows: its own scale, brought back inside the screen.
function UI:ApplyFrameScale(scale)
    if not frame then return end
    local K = Kit()
    local w, h = frame:GetWidth(), frame:GetHeight()
    local fitted = math.max(0.1, math.min((tonumber(scale) or 1) * K.BOOST,
        ((UIParent:GetWidth() or w) - 24) / w, ((UIParent:GetHeight() or h) - 24) / h))
    if math.abs((frame:GetScale() or 1) - fitted) > 0.001 then frame:SetScale(fitted) end
end

-- A click on a guild shows its members alone on the left; a second one, everybody.
function UI:ToggleGuild(entry)
    if self.guild and self.guild.guild == entry.guild and self.guild.faction == entry.faction then
        self.guild = nil
    else
        self.guild = { guild = entry.guild, faction = entry.faction }
    end
    frame.players.scroll:SetVerticalScroll(0)
    self:Draw()
    -- (The open tooltip says what the next click does.)
    for _, row in ipairs(frame.guilds.pool) do
        if row:IsShown() and GameTooltip.IsOwned and GameTooltip:IsOwned(row) then GuildTip(row) end
    end
end

-- Typed letters: the lists are read once the typing pauses.
function UI:Search(text)
    text = text:lower():match("^%s*(.-)%s*$") or ""
    if text == (self.query or "") then return end
    self.query = text
    self._searchToken = (self._searchToken or 0) + 1
    local token = self._searchToken
    C_Timer.After(SEARCH_DELAY, function()
        if token ~= UI._searchToken or not UI:IsShown() then return end
        frame.players.scroll:SetVerticalScroll(0)
        frame.guilds.scroll:SetVerticalScroll(0)
        UI:Draw()
    end)
end

-- The lists of the last view, through the search and the chosen guild (a line is its place).
function UI:Draw()
    local view = frame and frame.view
    if not view then return end
    local board, query, only = Overlord.Lifetime, self.query or "", self.guild
    local players, guilds
    if only or query ~= "" then
        players = {}
        for rank, name in ipairs(view.players) do
            local guild, faction = board:Guild(name)
            if (not only or (guild == only.guild and faction == only.faction))
                and (query == "" or name:lower():find(query, 1, true) or guild:lower():find(query, 1, true)) then
                players[#players + 1] = rank
            end
        end
    end
    if query ~= "" then
        guilds = {}
        for place, entry in ipairs(view.guilds) do
            if entry.guild:lower():find(query, 1, true) then guilds[#guilds + 1] = place end
        end
    end
    local none = query ~= "" and (L.LB_SEARCH_EMPTY or "No matches") or L.LIFETIME_EMPTY
    frame.playersTitle.title:SetText(only and string.format(L.LIFETIME_MEMBERS or "Characters of <%s>", only.guild)
        or L.LIFETIME_CHARACTERS or "Characters")
    frame.players.Show(players, players and #players or #view.players, none)
    frame.guilds.Show(guilds, guilds and #guilds or #view.guilds, none)
end

function UI:Refresh()
    if not self:IsShown() or not Overlord.Lifetime then return end
    local K = Kit()
    local view, own = Overlord.Lifetime:GetBoard()
    frame.subtitle:SetText(string.format(L.LIFETIME_SUBTITLE or "%d players, %d guilds", #view.players, #view.guilds))
    local totalFormat = (L.LB_TOTAL_FORMAT or "Alliance: %d  Horde: %d"):gsub("%%d", "%%s")
    frame.totals:SetText(K.Crest("Alliance", 24) .. "  "
        .. string.format(totalFormat, Short(view.alliance), Short(view.horde))
        .. "  " .. K.Crest("Horde", 24))
    frame.exactTotals = string.format(totalFormat, Number(view.alliance), Number(view.horde))
    frame.own:SetText(own and view.place
        and string.format(L.LIFETIME_YOU or "You: #%d, %s HK", view.place, Number(own.total)) or "")
    local guild = view.guildPlace and view.guilds[view.guildPlace]
    frame.ownGuild:SetText(guild
        and string.format(L.LIFETIME_YOUR_GUILD or "Your guild: #%d, %s HK", guild.place, Number(guild.total)) or "")
    if frame.view == view then return end
    frame.view = view
    self:Draw()
end

-- A total arrived while the window is open: drawn when the board may be sorted again.
function UI:BoardChanged()
    if self._refreshDue or not self:IsShown() or not (C_Timer and C_Timer.After) then return end
    self._refreshDue = true
    C_Timer.After(Overlord.Lifetime:ViewGap(), function()
        UI._refreshDue = nil
        UI:Refresh()
    end)
end

function UI:IsShown()
    return frame ~= nil and frame:IsShown() and true or false
end

function UI:Show()
    if not Overlord.Lifetime then return end
    local ok, inside = pcall(IsInInstance or function() return false end)
    if Overlord.InstanceSuspended or (ok and inside) then
        if Overlord.PrintNotification then
            Overlord:PrintNotification("|cFF00FF00[Overlord]|r "
                .. (L.DISABLED_IN_INSTANCE or "Overlord is disabled in instances."))
        end
        return
    end
    if not frame then self:CreateFrame() end
    if not frame then return end
    self:ApplyFrameScale(Overlord.UI.GetEffectiveUiScale and Overlord.UI:GetEffectiveUiScale() or 1)
    self.guild = nil
    frame:Show()
    frame.players.scroll:SetVerticalScroll(0)
    frame.guilds.scroll:SetVerticalScroll(0)
    local board = Overlord.Lifetime and Overlord.Lifetime.BOARD_ID
    if Overlord.SideBoards and board then pcall(Overlord.SideBoards.Opened, Overlord.SideBoards, board) end
end

function UI:Hide()
    if frame and frame:IsShown() then frame:Hide() end
end

function UI:Toggle()
    if self:IsShown() then self:Hide() else self:Show() end
end

Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["LifetimeUI.lua"] = function() return { frame = frame } end
