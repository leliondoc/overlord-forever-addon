-- GuildKillsUI.lua (3.0.0): the Enemy guilds tab of the guild window (GuildHallUI.lua).
-- The tracked guild on its faction's cloth, then our killing blows by enemy guild, in the same
-- table as the War Room's, and the kills of unknown guild apart, at its foot. A click on a row
-- tracks that guild, a second one stops. Counted by GuildKills.lua.
-- The home page of that window carries its short form: the tracked guild, then the most killed this week.
Overlord = Overlord or {}
local UI = {}
Overlord.GuildKillsUI = UI

local ROWS, ROW_H = 13, 26
local HEAD_H = 96
local TABLE_Y = -HEAD_H - 8

local function Kit() return Overlord.WarRoom.Kit end
local function T(key) return Overlord.GuildHallUI.T(key) end

-- "Sat 20/12 · 20:30"; the full date once the year could be another.
local function LastOne(at)
    if not at or at <= 0 then return "-" end
    local now = GetServerTime and GetServerTime() or time()
    if now - at < 180 * 86400 then return Overlord.GuildHallUI.When(at) end
    return date(T("GK_DATE"), at)
end

local function Amount(fs, n)
    local K = Kit()
    K.SetCell(fs, n > 0 and K.Num(n) or "-", n > 0 and K.WHITE or K.MUTED)
end

local function EnemyFaction()
    return Overlord.PlayerFaction == "Horde" and "Alliance" or "Horde"
end

local function Tip(owner, title, ...)
    if not GameTooltip then return end
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:AddLine(title, 1, 0.82, 0)
    for _, line in ipairs({ ... }) do GameTooltip:AddLine(line, 1, 1, 1, true) end
    GameTooltip:Show()
end

local function GuildTip(owner, g) Tip(owner, g.name, T(g.tracked and "GK_TIP_STOP" or "GK_TIP_TRACK")) end

local function FillGuild(row, g)
    local K, LK = Kit(), Overlord.LeaderboardUI.Kit
    row.icon:SetShown(g.tracked)
    K.SetCell(row.cells[1], g.place, LK.MEDALS[g.place] or K.MUTED)
    Overlord.GuildHallUI.SetFitted(row.cells[2], g.name, 12, 9)
    K.SetCell(row.cells[2], g.name, g.tracked and K.SideColor(EnemyFaction()) or K.WHITE)
    Amount(row.cells[3], g.week)
    Amount(row.cells[4], g.all)
    if row.cells[5] then K.SetCell(row.cells[5], LastOne(g.last), K.MUTED) end
    -- (Only the tracked guild is lit.)
    LK.Glow(row, 0, g.tracked)
end

function UI:Build(f, top, W)
    local K, LK = Kit(), Overlord.LeaderboardUI.Kit
    local pane = K.NewPane(f, top)
    K.BuildHead(pane, W, HEAD_H)
    pane.stop = K.MakeTabBtn(pane.head, 164, 26, T("GK_STOP"), nil, function()
        local g = Overlord.GuildKills:Tracked()
        if g then UI:Track(pane, g.key) end
    end)
    pane.stop:SetPoint("BOTTOMRIGHT", pane.head, "BOTTOMRIGHT", -12, 12)

    local columns = {
        { x = 8, w = 32, text = "#", justify = "CENTER" },
        { x = 72, w = 400, text = Overlord.L.LB_COL_GUILD },
        { x = 490, w = 120, text = T("GK_COL_WEEK"), justify = "RIGHT" },
        { x = 630, w = 120, text = T("GK_COL_ALL"), justify = "RIGHT" },
        { x = 780, w = 194, text = T("GK_COL_LAST"), justify = "RIGHT" },
    }
    pane.list = K.Table.New(pane, {
        x = 0, y = TABLE_Y, w = W, rows = ROWS, rowH = ROW_H, air = K.AIR, title = T("GK_TITLE"), empty = T("GK_EMPTY"),
        icon = { x = 44, size = 20 }, columns = columns, fill = FillGuild,
        click = function(g, button) if button ~= "RightButton" then UI:Track(pane, g.key) end end,
        tip = GuildTip,
    })
    for _, row in ipairs(pane.list.rows) do K.Star(row.icon) end
    K.TitleTip(pane.list, T("GK_TITLE"), T("GK_TIP"))

    -- The kills of unknown guild: under the list and out of it, on the same columns.
    local P = LK.Palette()
    local foot = LK.SubPanel(pane, W, ROW_H + 8, P)
    foot:SetBackdropColor(P.panel[1], P.panel[2], P.panel[3], K.AIR)
    foot:SetPoint("TOPLEFT", pane.list.panel, "BOTTOMLEFT", 0, -4)
    foot:EnableMouse(true)
    foot:SetScript("OnEnter", function(owner) Tip(owner, T("GK_UNKNOWN"), T("GK_UNKNOWN_TIP")) end)
    foot:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    foot.cells = {}
    for i = 2, 4 do
        local fs = foot:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("LEFT", foot, "LEFT", columns[i].x, 0)
        fs:SetSize(columns[i].w, ROW_H)
        fs:SetJustifyH(columns[i].justify or "LEFT")
        fs:SetWordWrap(false)
        foot.cells[i] = fs
    end
    K.SetCell(foot.cells[2], T("GK_UNKNOWN"), K.MUTED)
    pane.foot = foot

    pane.note = pane:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    pane.note:SetPoint("TOP", foot, "BOTTOM", 0, -8)
    pane.note:SetSize(W, 16)
    pane.note:SetWordWrap(false)
    return pane
end

-- The home page's table, at the left of the window: open = a click on its button, the whole list.
function UI:BuildHome(pane, y, W, open)
    local K = Kit()
    local home = { rows = 5, list = {} }
    home.list = K.Table.New(pane, {
        x = 0, y = y, w = W, rows = home.rows, rowH = 30, air = K.AIR, title = T("GK_TITLE"), empty = T("GK_EMPTY_HOME"),
        icon = { x = 35, size = 20 }, fill = FillGuild, tip = GuildTip,
        columns = {
            { x = 6, w = 28, text = "#", justify = "CENTER" },
            { x = 60, w = 240, text = Overlord.L.LB_COL_GUILD },
            { x = W - 176, w = 90, text = T("GK_COL_WEEK"), justify = "RIGHT" },
            { x = W - 80, w = 62, text = T("GK_COL_ALL"), justify = "RIGHT" },
        },
        click = function(g, button) if button ~= "RightButton" then UI:Track(home, g.key) end end,
    })
    for _, row in ipairs(home.list.rows) do K.Star(row.icon) end
    K.TitleTip(home.list, T("GK_TITLE"), T("GK_TIP"))
    home.list.empty:SetTextColor(K.SOFT[1], K.SOFT[2], K.SOFT[3])
    home.all = K.MakeTabBtn(pane, 176, 26, "", nil, open)
    home.all:SetPoint("TOPRIGHT", home.list.panel, "BOTTOMRIGHT", 3, -6)
    home.hint = pane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    home.hint:SetPoint("TOPLEFT", home.list.panel, "BOTTOMLEFT", 10, -6)
    home.hint:SetSize(W - 176 - 20, 26)
    home.hint:SetJustifyH("LEFT")
    home.hint:SetTextColor(K.SOFT[1], K.SOFT[2], K.SOFT[3])
    return home
end

-- The tracked guild, then the most killed this week, with their place of the week.
local function OfTheWeek(all, most)
    local list = {}
    for i, g in ipairs(all) do list[i] = { key = g.key, name = g.name, all = g.all, week = g.week, last = g.last, tracked = g.tracked } end
    table.sort(list, function(a, b)
        if a.week ~= b.week then return a.week > b.week end
        if a.all ~= b.all then return a.all > b.all end
        return a.key < b.key
    end)
    local out = {}
    for i, g in ipairs(list) do
        g.place = i
        if g.tracked then
            table.insert(out, 1, g)
        elseif #out < most then
            out[#out + 1] = g
        end
    end
    out[most + 1] = nil
    return out
end

function UI:PaintHome(home)
    local all, unknown = Overlord.GuildKills:List()
    -- (The engine keeps its list until a count moves.)
    if home.from ~= all then home.from, home.week = all, OfTheWeek(all, home.rows) end
    home.list:Paint(home.week)
    home.all.label:SetText(T("GK_SEE_ALL") .. (#all > home.rows and " (" .. #all .. ")" or ""))
    local first = all[1]
    -- (Victims without a guild only: their count is told all the same.)
    home.hint:SetText(first and T(first.tracked and "GK_HOME_STOP" or "GK_HOME_TRACK")
        or unknown.all > 0 and T("GK_UNKNOWN") .. "  " .. Kit().Num(unknown.all) or "")
end

-- (Back to the top of the list: the guild just tracked is its first line.)
function UI:Track(pane, key)
    pane.list.offset = 0
    Overlord.GuildKills:Track(key)
    if GameTooltip then GameTooltip:Hide() end
end

function UI:Paint(pane)
    local K, GK = Kit(), Overlord.GuildKills
    local list, unknown = GK:List()
    local g = GK:Tracked()
    K.PaintCloth(pane, EnemyFaction())
    pane.stop:SetShown(g ~= nil)
    if g then
        K.SetCell(pane.titleFS, g.name, K.WHITE)
        K.SetCell(pane.lines[1], string.format(T("GK_WEEK_LINE"), K.Num(g.week)), K.WHITE)
        K.SetCell(pane.lines[2], string.format(T("GK_ALL_LINE"), K.Num(g.all)), K.WHITE)
        K.SetCell(pane.lines[3], string.format(T("GK_LAST_LINE"), LastOne(g.last)), K.SOFT)
    else
        K.SetCell(pane.titleFS, T("GK_NO_TRACK"), K.GOLD)
        K.SetCell(pane.lines[1], T("GK_NO_TRACK_1"), K.WHITE)
        K.SetCell(pane.lines[2], T("GK_NO_TRACK_2"), K.SOFT)
        pane.lines[3]:SetText("")
    end
    pane.list:Paint(list)
    Amount(pane.foot.cells[3], unknown.week)
    Amount(pane.foot.cells[4], unknown.all)
    local since = GK:Since()
    pane.note:SetText(since and string.format(T("GK_NOTE_SINCE"), date(T("GK_DATE"), since)) or T("GK_NOTE"))
end

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["GuildKillsUI.lua"] = function() return { UI = UI } end
