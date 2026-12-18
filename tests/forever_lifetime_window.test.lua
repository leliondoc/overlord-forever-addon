-- The all-time ranking window (LifetimeUI.lua) and its button: apart from the weekly ranking,
-- players on the left, guilds on the right, closed and refused in an instance.
assert(loadfile("tests/forever_beta_integration.test.lua"))()
local function read(path) local f = assert(io.open(path, "rb")) local t = f:read("*a") f:close() return (t:gsub("\r\n", "\n")) end
local function widget()
    local w = { _shown = true, _s = {}, _w = 100, _h = 600 }
    local m = {}
    function m:Show() self._shown = true if self._s.OnShow then self._s.OnShow(self) end end
    function m:Hide() local was = self._shown self._shown = false if was and self._s.OnHide then self._s.OnHide(self) end end
    function m:SetShown(v) if v then self:Show() else self:Hide() end end
    function m:IsShown() return self._shown end
    m.IsVisible = m.IsShown
    function m:SetScript(n, f) self._s[n] = f end
    function m:GetScript(n) return self._s[n] end
    function m:HookScript(n, f) local p = self._s[n] self._s[n] = function(...) if p then p(...) end return f(...) end end
    function m:SetPoint(...) self._point = { ... } end
    function m:SetText(t) self._text = t end
    function m:GetText() return self._text end
    function m:SetHeight(h) self._h = h end
    function m:GetHeight() return self._h end
    function m:SetScale(v) self._scale = v end
    function m:GetScale() return self._scale or 1 end
    function m:GetLeft() return self._left or 900 end
    function m:GetWidth() return 100 end
    function m:SetVerticalScroll(v) self._v = v end
    function m:GetVerticalScroll() return self._v or 0 end
    function m:GetVerticalScrollRange() return 5000 end
    function m:SetSize(w, h) self._w, self._h = w, h end
    function m:GetStringWidth() return 10 end
    function m:GetFrameLevel() return 1 end
    function m:GetFont() return "font", 12, "" end
    function m:IsMouseOver() return false end
    function m:CreateTexture() return widget() end
    function m:CreateMaskTexture() return widget() end
    function m:CreateFontString() return widget() end
    function m:CreateAnimationGroup() local g = widget() g.CreateAnimation = function() return widget() end return g end
    return setmetatable(w, { __index = function(_, k)
        if m[k] then return m[k] end
        if type(k) == "string" and k:match("^%u") then return function() end end
    end })
end
local named = {}
CreateFrame = function(_, name) local f = widget() if name then named[name] = f end return f end
UIParent, GameTooltip, GameTooltip_Hide = widget(), widget(), function() end
GetServerTime = function() return 1790300000 end
OverlordCharDB = {}
Overlord.PlayerFaction, Overlord.InstanceSuspended = "Horde", false
local inside = false
IsInInstance = function() return inside end
InCombatLockdown = function() return false end
for _, file in ipairs({ "SideLocales.lua", "UIShared.lua", "SideBoards.lua", "LifetimeBoard.lua", "LeaderboardUI.lua", "LifetimeUI.lua" }) do
    assert(loadfile(file))()
end
local UI, LT, s = Overlord.LifetimeUI, Overlord.Lifetime, Overlord.Sync
local main, refreshed = widget(), 0
main._h = 700
Overlord.UI.GetMainFrame = function() return main end
Overlord.UI.GetEffectiveUiScale = function() return 1 end
Overlord.UI.ScheduleActionGridActiveRefresh = function() refreshed = refreshed + 1 end
local me = s:GetPlayerFullName()
local clock, due = 1000, {}
GetTime = function() return clock end
C_Timer.After = function(delay, fn) if delay == 0 then fn() else due[#due + 1] = fn end end
local hour = math.floor(GetServerTime() / 3600)
LT:Store()
GetCategoryNumAchievements = function() return 1 end
GetStatistic = function(cat, index) if cat == 136 and index == 1 then return "4000", false, 381 end end
Overlord.Outpost.GetLocalPlayerGuild = function() return "Guild A" end
Overlord.Outpost.SanitizeGuildName = function(_, text) return text end
assert(not named.OverlordLifetimeFrame and not UI:IsShown(), "a window built at load")
for i = 0, 59 do
    assert(LT:AddRow("Ba" .. string.char(97 + math.floor(i / 26), 97 + i % 26) .. " Tester", "Horde", 5000 - i, hour, "Far Player",
        nil, "wo2:Guild " .. (i % 2 == 0 and "A" or "B")))
end
local asked
Overlord.SideBoards.Opened = function(_, id) asked = id end

UI:Toggle()
local f = named.OverlordLifetimeFrame
assert(f and UI:IsShown() and asked == "W" and refreshed > 0, "the button opened nothing, or asked nobody")
local function row(list, index)
    for _, r in ipairs(list.pool) do if r._shown and r._lbDataIndex == index then return r end end
end
assert(f.players.count == 61 and #f.players.pool < 30, "rows made for players nobody sees: " .. #f.players.pool)
local first = row(f.players, 1)
assert(first.name._text == "Baaa Tester" and first.rank._text == 1 and first.kills._text == "5000", "the first row is not drawn")
assert(f.guilds.count == 2 and row(f.guilds, 1).name._text == "Guild A" and row(f.guilds, 1).members._text == 31,
    "the guilds are not drawn")
assert(f.own._text:find("61", 1, true) and f.ownGuild._text:find("1", 1, true), "our own places are missing")
assert(f.totals._text:find("0", 1, true) and f.subtitle._text:find("61", 1, true))
-- 2.9.2: the faction totals from a million on, in millions with two decimals cut; exact on hover.
local Short = UI.Short
assert(Short(999999) == "999999" and Short(1000000) == "1.00M" and Short(1883343) == "1.88M"
    and Short(1999999) == "1.99M" and Short(12345678) == "12.34M", "a faction total badly shortened")
local realBoard = LT.GetBoard
LT.GetBoard = function(self)
    local view, own = realBoard(self)
    return setmetatable({ alliance = 1100000 }, { __index = view }), own
end
UI:Refresh()
assert(f.totals._text:find("1.10M", 1, true) and not f.totals._text:find("1100000", 1, true),
    "the Alliance total is not shortened: " .. tostring(f.totals._text))
assert(f.exactTotals and f.exactTotals:find("1100000", 1, true), "the exact totals are not kept for the tooltip")
LT.GetBoard = realBoard
UI:Refresh()
-- Scrolled to the end: our own row, at its place.
f.players.scroll._v = 44 * Overlord.LeaderboardUI.Kit.KILL_ROW_H
f.players.Paint(false)
assert(row(f.players, 61) and row(f.players, 61).name._text == me, "our own row is out of reach")
f.players.scroll._v = 0
f.players.Paint(false)
-- A click on a guild: its members alone, at their own places; a second one: everybody.
local guildRow = row(f.guilds, 2)
guildRow._s.OnMouseUp(guildRow, "LeftButton")
assert(f.players.count == 30 and row(f.players, 1).name._text == "Baab Tester" and row(f.players, 1).rank._text == 2,
    "a guild's members: " .. f.players.count)
assert(f.playersTitle.title._text == "Characters of <Guild B>", "the table does not say whose members it shows")
guildRow._s.OnMouseUp(guildRow, "LeftButton")
assert(f.players.count == 61 and f.playersTitle.title._text == "Characters")
-- The search: a player, a guild, nobody.
local function search(text)
    due = {}
    UI:Search(text)
    for _, fn in ipairs(due) do fn() end
end
search("baab")
assert(f.players.count == 1 and row(f.players, 1).rank._text == 2 and f.guilds.count == 0)
search("GUILD B")
assert(f.players.count == 30 and f.guilds.count == 1 and row(f.guilds, 1).rank._text == 2, "search by guild")
search("zzz")
assert(f.players.count == 0 and f.players.empty._shown)
search("")
-- A row that arrives while it is open is drawn.
due = {}
assert(LT:AddRow("Zed Newcomer", "Alliance", 9999, hour))
LT:Changed()
clock = clock + LT.VIEW_SEC
for _, fn in ipairs(due) do fn() end
assert(row(f.players, 1).name._text == "Zed Newcomer", "an arriving total is not shown")
-- Closed it keeps no list; a cinematic that hides and shows it finds it drawn.
f:Hide()
assert(f.view == nil and LT._view == nil)
f:Show()
assert(f.view and f.players.count == 62)
UI:Toggle()
assert(not UI:IsShown())
inside = true
UI:Toggle()
assert(not UI:IsShown(), "opened in an instance")

-- Apart from the weekly ranking, and closed by an instance.
local lb, ui, core = read("LeaderboardUI.lua"), read("UI.lua"), read("Core.lua")
assert(not lb:find("[Ll]ifetimeView") and not lb:find("LIFETIME_"), "the weekly ranking still holds the all-time one")
assert(ui:find('lifetimeBtn:SetPoint("TOPRIGHT", actionsCard, "TOPRIGHT", -4, gridTop)', 1, true))
assert(ui:find('if Overlord.LifetimeUI then Overlord.LifetimeUI:Toggle() end', 1, true))
assert(core:find("if self.LifetimeUI then self.LifetimeUI:Hide() end", 1, true))
local toc = read("Overlord.toc")
assert(toc:find("\nLeaderboardUI.lua\n", 1, true) < toc:find("\nLifetimeUI.lua\n", 1, true))
print("forever lifetime window: ok")
