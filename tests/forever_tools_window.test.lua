-- The Tools flap (ToolsUI.lua), its tab and its button: the war horns, the General, the PvP groups
-- and the layers in one place, hung on the left of the panels, open until the player folds it; the
-- two layer choices kept in step with the options, the horn's countdown ticking only while it is
-- on screen, the call to answer, refused in an instance.
assert(loadfile("tests/forever_beta_integration.test.lua"))()
local function read(path) local f = assert(io.open(path, "rb")) local t = f:read("*a") f:close() return (t:gsub("\r\n", "\n")) end
local function widget(parent)
    local w = { _shown = true, _s = {}, _w = 100, _h = 20, _parent = parent }
    local m = {}
    function m:Show() local was = self._shown self._shown = true if not was and self._s.OnShow then self._s.OnShow(self) end end
    function m:Hide() local was = self._shown self._shown = false if was and self._s.OnHide then self._s.OnHide(self) end end
    function m:SetShown(v) if v then self:Show() else self:Hide() end end
    function m:IsShown() return self._shown end
    function m:IsVisible() return self._shown and (not self._parent or self._parent:IsVisible()) and true or false end
    function m:SetScript(n, f) self._s[n] = f end
    function m:RegisterForClicks(...) self._clicks = table.concat({ ... }, " ") end
    function m:GetScript(n) return self._s[n] end
    function m:HookScript(n, f) local p = self._s[n] self._s[n] = function(...) if p then p(...) end return f(...) end end
    function m:SetPoint(...) self._point = { ... } self._points = (self._points or 0) + 1 end
    function m:SetText(t) self._text = t end
    function m:SetTexture(t) self._tex = t end
    function m:GetText() return self._text end
    function m:SetWidth(v) self._w = v end
    function m:SetHeight(h) self._h = h end
    function m:GetHeight() return self._h end
    function m:SetScale(v) self._scale = v end
    function m:GetScale() return self._scale or 1 end
    function m:SetAlpha(v) self._alpha = v end
    function m:GetLeft() return self._left or 900 end
    function m:GetRight() return self:GetLeft() + 340 end
    function m:SetSize(width, height) self._w, self._h = width, height end
    function m:GetWidth() return self._w end
    function m:SetEnabled(v) self._enabled = v end
    function m:GetStringWidth() return 10 end
    function m:GetFrameLevel() return 1 end
    function m:GetFont() return "font", 12, "" end
    function m:IsMouseOver() return false end
    function m:CreateTexture() return widget(self) end
    function m:CreateMaskTexture() return widget(self) end
    function m:CreateFontString() return widget(self) end
    function m:CreateAnimationGroup() local g = widget() g.CreateAnimation = function() return widget() end return g end
    return setmetatable(w, { __index = function(_, k)
        if m[k] then return m[k] end
        if type(k) == "string" and k:match("^%u") then return function() end end
    end })
end
local function click(w) w._s.OnClick(w) end
local named, frames = {}, 0
CreateFrame = function(_, name, parent) frames = frames + 1 local f = widget(parent) if name then named[name] = f end return f end
UIParent, GameTooltip, GameTooltip_Hide = widget(), widget(), function() end
OverlordFeaturedFrontDialog = nil
local tickers = 0
local later = {}
C_Timer = { After = function(delay, fn) if delay == 0 then fn() else later[#later + 1] = { delay, fn } end end, NewTicker = function(_, fn)
    tickers = tickers + 1
    return { fn = fn, Cancel = function(self) if not self.gone then self.gone = true tickers = tickers - 1 end end }
end }
local inside, inGuild = false, false
IsInInstance = function() return inside end
IsInGuild = function() return inGuild end
InCombatLockdown = function() return false end
Overlord.PlayerFaction, Overlord.InstanceSuspended, Overlord.InActiveFront = "Alliance", false, true
OverlordDB = OverlordDB or {}
OverlordDB.config = {}
-- The options of the game, with a control that answers back as Blizzard's does.
Overlord.L.FACTION_CALL_BUTTON = "Call to arms"
local controls = {}
Settings = { SetValue = function(var, value) controls[var] = value end }

for _, file in ipairs({ "GroupFinderLocales.lua", "SideLocales.lua", "UIShared.lua", "UI.lua", "LeaderboardUI.lua", "Button.lua",
    "WarRoom.lua", "BattleReport.lua", "ToolsUI.lua", "BattleReportUI.lua", "GroupFinderUI.lua", "SettingsPanel.lua", "CallAnswer.lua" }) do
    assert(loadfile(file))()
end
local L, UI = Overlord.L, Overlord.ToolsUI
-- (The battles' panel opens by itself beside the tools: section 7, with both.)
local BRUI = Overlord.BattleReportUI
Overlord.BattleReportUI = nil
local main = widget()
main._h, UIParent._w = 560, 1365
Overlord.UI.GetMainFrame = function() return main end
Overlord.UI.GetEffectiveUiScale = function() return 1 end
Overlord.UI.Show = function() main:Show() UI:SyncDock() end
Overlord.UI.toolsBtn = { label = widget() }
local cooldown, role, groupsShown, jumps = 0, 0, false, 0
Overlord.Sync.GetFactionCallCooldownRemaining = function() return cooldown end
Overlord.Sync.GetGuildCallCooldownRemaining = function() return 0 end
Overlord.General = { ToggleRole = function() role = role + 1 end, IsRaidLeader = function() return true end }
Overlord.LayerJumper = { Toggle = function() jumps = jumps + 1 end }
Overlord.GroupFinder = { pending = { 1, 2 }, outstanding = {}, PruneOutstanding = function() end }
Overlord.GroupFinderUI.Toggle = function() groupsShown = not groupsShown end
assert(not named.OverlordToolsFrame and not UI:IsShown(), "a flap built at load")

-- 1. Open the first time, at the panel's width and height, against the panel or against the next
-- objective's flap; the sign-ups waiting on both labels.
UI:SyncDock()
local f, tab, K = named.OverlordToolsFrame, named.OverlordToolsToggle, UI.LAYOUT
assert(f and tab and UI:IsShown(), "not open the first time")
assert(f._parent == main and f._w == 340 and f._h == 560, "not the width and height of the panel")
assert(f._point[1] == "TOPRIGHT" and f._point[2] == main and f._point[3] == "TOPLEFT", "not hung on the panel")
assert(tab._point[2] == main and tab._point[3] == "LEFT" and tab._point[5] ~= 0, "its tab lies over the other flap's")
assert(f.groupsBtn.label._text == "PvP Groups (2)" and Overlord.UI.toolsBtn.label._text == "Tools (2)",
    "the sign-ups waiting are not told: " .. f.groupsBtn.label._text .. ", " .. tostring(Overlord.UI.toolsBtn.label._text))
Overlord.GroupFinderUI:UpdateGridBadge(0)
assert(f.groupsBtn.label._text == "PvP Groups" and Overlord.UI.toolsBtn.label._text == "Tools")
local side = widget(main)
side._left, side._h = 600, 580
OverlordFeaturedFrontDialog = side
UI:OnPanelLayoutChanged()
assert(f._point[2] == side and tab._point[2] == side and tab._point[5] == 0 and f._h == 580, "not hung on the next objective's flap")
local a, b = UI:Ends(side, main)
assert(a == f and b == main, "another window would dock over the flap")
side:Hide()
UI:OnPanelLayoutChanged()
assert(f._point[2] == main, "still hung on a folded flap")
-- The rows share the height and never spill out.
local function bottom()
    local h = 0
    for _, block in ipairs(f.tables) do
        for _, row in ipairs(block.rows) do
            assert(-row._point[5] >= h, "two rows overlap")
            h = -row._point[5] + row._h
        end
    end
    return h + K.FOOT
end
assert(bottom() <= f._h, "the rows spill out: " .. bottom())
main._h = 380
UI:OnPanelLayoutChanged()
assert(f._h > 380 and bottom() <= f._h and f.hornBtn._h == K.ROW_H and f.lendRow._h == K.CHOICE_H, "a short panel crushes the rows")
main._h = 900
UI:OnPanelLayoutChanged()
assert(f._h == 900 and f.hornBtn._h == K.ROW_H_MAX and f.lendRow._h == K.CHOICE_H_MAX and bottom() <= 900)
-- No room on the left of the screen: on the right. None on either side: folded while the player
-- never chose, and kept on screen once they open it.
main._left = 100
UI:OnPanelLayoutChanged()
assert(f._point[1] == "TOPLEFT" and f._point[3] == "TOPRIGHT" and tab._point[3] == "RIGHT", "out of the screen on the left")
a, b = UI:Ends(main, main)
assert(a == main and b == f)
UIParent._w = 700
UI:OnPanelLayoutChanged()
assert(not UI:IsOpen() and OverlordDB.config.toolsExpanded == nil, "over the game by itself, or a choice nobody made")
click(tab)
assert(UI:IsOpen() and f._point[1] == "TOPRIGHT" and OverlordDB.config.toolsExpanded == true, "its tab does not open it")
-- (With the next objective beside it: in its place, over it.)
side:Show()
side._left = -240
UI:OnPanelLayoutChanged()
assert(UI:IsOpen() and f._point[2] == side and f._point[3] == "TOPRIGHT" and f.under._shown, "not over the next objective")
side:Hide()
-- (A few pixels short is room enough.)
main._left, UIParent._w = K.W - K.SLACK, 700
UI:OnPanelLayoutChanged()
assert(UI:IsOpen() and f._point[3] == "TOPLEFT" and not f.under._shown)
-- Beside the open world map: never over it by itself; its tab opens it there until the map closes.
main._left, UIParent._w = 900, 1365
WorldMapFrame = widget()
main.GetPoint = function() return "LEFT", WorldMapFrame end
UI:OnPanelLayoutChanged()
assert(not UI:IsOpen() and OverlordDB.config.toolsExpanded == true, "the flap covers the map")
click(tab)
assert(UI:IsOpen() and f._point[3] == "TOPLEFT", "its tab does not open it beside the map")
UI:OnPanelLayoutChanged()
assert(UI:IsOpen(), "gone at the next change of the panel")
UIParent._w = 1700
UI:OnPanelLayoutChanged()
assert(UI:IsOpen() and UI.onRight, "room on the right of the map, unused")
UIParent._w, WorldMapFrame._shown = 1365, false
UI:OnPanelLayoutChanged()
WorldMapFrame._shown = true
UI:OnPanelLayoutChanged()
assert(not UI:IsOpen(), "over the map again the next time it opens")
WorldMapFrame = nil
main.GetPoint = nil
-- The scale of the panel changes the room.
main._scale = 1.2
main._left = 700
Overlord.UI.GetMainFrame = function() return main end
UI:OnPanelLayoutChanged()
assert(UI:IsOpen() and not UI.onRight)
main._scale, main._left = 1, 900
OverlordDB.config = {}
UI:OnPanelLayoutChanged()

-- 2. The two choices: the settings of the options, both ways; the raid needs the layer lent.
local lend, raid = f.lendRow, f.raidRow
assert(lend.check._shown and not raid.check._shown and raid._alpha == 1, "the defaults are not shown")
click(raid)
assert(OverlordDB.config.joinRaid == true and raid.check._shown and controls.Overlord_JoinRaid == true, "the raid choice is not kept in step")
click(lend)
assert(OverlordDB.config.joinLayers == false and not lend.check._shown and controls.Overlord_JoinLayers == false)
assert(raid._alpha < 1 and raid.off, "the raid choice looks alive while the layer is not lent")
click(raid)
assert(OverlordDB.config.joinRaid == true, "a greyed choice still answers")
Overlord.SettingsPanel:SetOption("Overlord_JoinLayers", true)
assert(lend.check._shown and raid._alpha == 1, "a change in the options is not shown")
click(raid)
assert(OverlordDB.config.joinRaid == false and not raid.check._shown)

-- 2b. The last horn heard, on its row; answered from there; and the next planned group.
date = date or os.date
local CA, come, hop = Overlord.CallAnswer, 0, 0
local horn
CA.OpenHorn = function() if horn then return horn, "Aldren", 300 end end
CA.Coming = function(_, call) come = come + (call == horn and 1 or 100) end
CA.Join = function(_, call) hop = hop + (call == horn and 1 or 100) end
later = {}
UI:Refresh()
assert(f.answerBtn.line._text == L.CALL_NONE and #later == 0, "a call nobody made")
horn = {}
UI:Refresh()
UI:Refresh()
assert(f.answerBtn.line._text == "Aldren is calling you" and f.answerBtn.status._text == "5 min" and #later == 0)
f.answerBtn._s.OnClick(f.answerBtn, "LeftButton")
f.answerBtn._s.OnClick(f.answerBtn, "RightButton")
assert(come == 1 and hop == 1, "the call is not answered")
horn.comingSent = true
UI:Refresh()
assert(f.answerBtn.line._text == "Aldren: you are on your way", "nothing says we answered")
horn = nil
for _ = 1, 5 do UI.beat() end
assert(f.answerBtn.line._text == L.CALL_NONE and f.answerBtn.status._text == "" and #later == 0, "a call that is over stays on the row")
local GFold = Overlord.GroupFinder
Overlord.GroupFinder = { pending = {}, outstanding = {}, PruneOutstanding = function() end, own = { start = 5 }, Ahead = function(l) return l and l.start end,
    Booking = function() end, Clock = function() return "21:00" end }
UI:Refresh()
assert(f.groupsBtn.line._text == "Your group starts at 21:00", f.groupsBtn.line._text)
-- (Our own at nine, and a place in one that starts before it.)
Overlord.GroupFinder.Booking = function() return { start = 3 } end
Overlord.GroupFinder.Clock = function(at) return at == 3 and "20:30" or "21:00" end
UI:Refresh()
assert(f.groupsBtn.line._text == "Your group starts at 20:30", "the later of the two groups is told: " .. f.groupsBtn.line._text)
Overlord.GroupFinder = GFold
UI:Refresh()
assert(f.groupsBtn.line._text == L.TOOLS_GROUPS_DESC)
local rooms = 0
Overlord.WarRoom = Overlord.WarRoom or {}
Overlord.WarRoom.Toggle = function(_, tabName) rooms = rooms + (tabName == "warroom" and 1 or 100) end
click(f.warRoomBtn)
assert(rooms == 1, "the War Room does not open")
-- The campaign mode of the world map: off at first, one press each way, its state at the end of the row.
local mapOn, MMold = false, Overlord.MapMarkers
Overlord.MapMarkers = { IsCampaignMapOn = function() return mapOn end, SetCampaignMapOn = function(_, on) mapOn = on UI:Refresh() end }
UI:Refresh()
assert(f.mapBtn.status._text == L.TOOLS_OFF and not f.mapBtn.active)
click(f.mapBtn)
assert(mapOn and f.mapBtn.status._text == L.TOOLS_ON and f.mapBtn.active, "the campaign mode is not switched on")
click(f.mapBtn)
assert(not mapOn and f.mapBtn.status._text == L.TOOLS_OFF and not f.mapBtn.active)
Overlord.MapMarkers = MMold

-- 2c. The horn's row: who answered our call, invited by the right click; else the horns.
local tip = {}
GameTooltip = setmetatable({}, { __index = function(_, k)
    if k == "AddLine" then return function(_, text) tip[#tip + 1] = text end end
    if k == "AddDoubleLine" then return function(_, a, b) tip[#tip + 1] = a .. " = " .. b end end
    if k == "SetOwner" then return function() tip = {} end end
    return function() end
end })
local function hover(row) row._s.OnEnter(row) row._s.OnLeave(row) return table.concat(tip, "\n") end
local realArriving, realMay, realInvite, realPrompt = CA.Arriving, CA.MayInvite, CA.InviteComing, Overlord.Button.OnClick
local arriving, may, invitedAll, prompts = {}, true, 0, 0
local open
CA.Arriving = function() return arriving, open or may and #arriving or 0 end
CA.MayInvite = function() return may end
CA.InviteComing = function() if may and arriving[1] then invitedAll = invitedAll + 1 return true end return false end
Overlord.Button.OnClick = function() prompts = prompts + 1 end
UI:Refresh()
assert(f.hornBtn.line._text == L.TOOLS_HORN_DESC and not hover(f.hornBtn):find(L.TOOLS_HORN_INVITE_TIP, 1, true))
f.hornBtn._s.OnClick(f.hornBtn, "RightButton")
assert(prompts == 1 and invitedAll == 0, "a right click with nobody coming does nothing")
for i = 1, 12 do arriving[i] = { name = "Rider" .. i .. "-Realm", asked = i == 2 } end
for _ = 1, 5 do UI.beat() end
assert(f.hornBtn.line._text == L.TOOLS_HORN_COMING:format(12), "the row does not follow: " .. tostring(f.hornBtn.line._text))
local said = hover(f.hornBtn)
assert(said:find("Rider1\n", 1, true) and said:find(L.TOOLS_HORN_INVITED:format("Rider2"), 1, true) and said:find("+2", 1, true)
    and not said:find("Rider11", 1, true) and said:find(L.TOOLS_HORN_INVITE_TIP, 1, true), said)
f.hornBtn._s.OnClick(f.hornBtn, "RightButton")
f.hornBtn._s.OnClick(f.hornBtn, "LeftButton")
assert(invitedAll == 1 and prompts == 2, "the wrong button")
assert(f.hornBtn._clicks:find("RightButtonUp", 1, true) and f.nemesisRow._clicks:find("RightButtonUp", 1, true), "the right click is not listened to")
-- (Still under the mouse: its tooltip says at once who is invited.)
do
    local first, get, own = arriving[1], f.hornBtn.GetScript, rawget(GameTooltip, "GetOwner")
    f.hornBtn.GetScript = function(self, name) return self._s[name] end
    rawset(GameTooltip, "GetOwner", function() return f.hornBtn end)
    f.hornBtn._s.OnEnter(f.hornBtn)
    first.asked = true
    f.hornBtn._s.OnClick(f.hornBtn, "RightButton")
    assert(table.concat(tip, "\n"):find(L.TOOLS_HORN_INVITED:format("Rider1"), 1, true), "the tooltip still offers the click")
    first.asked, f.hornBtn.GetScript = nil, get
    rawset(GameTooltip, "GetOwner", own)
end
-- (All of them invited already: no click offered.)
open = 0
UI:Refresh()
assert(f.hornBtn.line._text == L.CALL_COMING_COUNT:format(12))
open = nil
-- (Not ours to invite: told, nothing offered.)
may = false
UI:Refresh()
assert(f.hornBtn.line._text == L.CALL_COMING_COUNT:format(12) and not hover(f.hornBtn):find(L.TOOLS_HORN_INVITE_TIP, 1, true))
arriving = { arriving[1] }
UI:Refresh()
assert(f.hornBtn.line._text == L.CALL_COMING_ONE:format("Rider1"))
CA.Arriving, CA.MayInvite, CA.InviteComing, Overlord.Button.OnClick = realArriving, realMay, realInvite, realPrompt

-- 2d. The War Room's row: the captures against us and the time before the first ends, every second
-- while there is one, else every fifth.
local WR, against, first, reads = Overlord.WarRoom, {}, nil, 0
local realAgainst = WR.AgainstUs
WR.AgainstUs = function() reads = reads + 1 return against, first end
UI:Refresh()
reads = 0
for _ = 1, 10 do UI.beat() end
assert(reads == 2 and f.warRoomBtn.line._text == L.TOOLS_WARROOM_DESC, "read " .. reads .. " times in ten seconds")
against, first = { { name = "Menethil", frontLabel = "Wetlands", left = 100, pct = 40 } }, 100
for _ = 1, 5 do UI.beat() end
assert(f.warRoomBtn.line._text == "1 capture against us, 1:40 left", f.warRoomBtn.line._text)
first = 99
UI.beat()
assert(f.warRoomBtn.line._text:find("1:39", 1, true), "its time stands still")
for i = 2, 7 do against[i] = { name = "Point" .. i, pct = 10 * i } end
first = nil
UI.beat()
assert(f.warRoomBtn.line._text == L.TOOLS_WARROOM_MANY:format(7), "a time that is not known")
said = hover(f.warRoomBtn)
assert(said:find("Menethil (Wetlands) = 1:40", 1, true) and said:find("Point2 = 20%", 1, true) and said:find("+2", 1, true) and not said:find("Point6", 1, true), said)
-- (First painted by a refresh: its time runs from the next second.)
against, first = {}, nil
UI:Refresh()
against, first = { { name = "Menethil", left = 60 } }, 60
UI:Refresh()
UI:Watch(true)
first = 59
UI.beat()
assert(f.warRoomBtn.line._text:find("0:59", 1, true), "the time stands still when the flap opens")
against, first = {}, nil
UI.beat()
assert(f.warRoomBtn.line._text == L.TOOLS_WARROOM_DESC)
WR.AgainstUs = realAgainst

-- 2e. The Command row: who commands, or why it is greyed.
local G, leads, onFront, slot = Overlord.General, true, true, nil
G.IsRaidLeader = function() return leads end
G.IsGeneralFrontContext = function() return onFront end
G.GetSlot = function() return slot end
local function command() Overlord.Button:RefreshGeneralButton() return f.generalBtn.line._text end
assert(command() == L.TOOLS_GENERAL_DESC and f.generalBtn.icon._alpha == 0.85)
leads = false
assert(command() == L.TOOLS_GENERAL_LEADER and f.generalBtn.icon._alpha == 0.5)
onFront = false
assert(command() == L.TOOLS_GENERAL_LEADER, "not the reason the click gives first")
leads = true
for _ = 1, 5 do UI.beat() end
assert(f.generalBtn.line._text == L.TOOLS_GENERAL_FRONT, "the row does not follow")
slot = { holder = "Aldren Vale-Realm" }
assert(command() == L.TOOLS_GENERAL_HOLDER:format("Aldren Vale"))
slot = { holder = "Berta Vale-Realm" }
assert(command() == L.TOOLS_GENERAL_HOLDER:format("Berta Vale"), "the name of the General before")
slot = nil
assert(command() == L.TOOLS_GENERAL_FRONT, "a role that frees up says nothing")
G.IsLocalHolder = function() return true end
assert(command() == L.TOOLS_GENERAL_YOU)
G.IsLocalHolder, onFront, G.IsGeneralFrontContext = nil, true, nil
assert(command() == L.TOOLS_GENERAL_DESC)

-- 2f. The Nemesis choice: left click its option, right click the marks; both lists under the mouse.
local marked, names, plates = 0, {}, "1"
Overlord.MostWanted = { list = { { name = "Gor Kul-Realm", kills = 812 } }, HandleMark = function() marked = marked + 1 end, MarkNames = function() return names end,
    AlertsEnabled = function() return OverlordDB.config.mostWantedAlerts ~= false end,
    SetAlertsEnabled = function(_, v) OverlordDB.config.mostWantedAlerts = v end }
GetCVar = function(name) return name == "nameplateShowEnemies" and plates or nil end
UI:Refresh()
f.nemesisRow._s.OnClick(f.nemesisRow, "RightButton")
assert(marked == 1 and OverlordDB.config.mostWantedAlerts == nil, "a right click changes the option")
f.nemesisRow._s.OnClick(f.nemesisRow, "LeftButton")
assert(marked == 1 and OverlordDB.config.mostWantedAlerts == false)
f.nemesisRow._s.OnClick(f.nemesisRow, "LeftButton")
said = hover(f.nemesisRow)
assert(said:find("1. Gor Kul = 812", 1, true) and said:find(L.MW_MARK_TIP, 1, true) and not said:find(L.MW_PLATES_OFF, 1, true) and not said:find("marks: ", 1, true), said)
names, plates = { "Ann", "Bob" }, "0"
said = hover(f.nemesisRow)
assert(said:find(L.MW_MARKS_LIST:format("Ann, Bob"), 1, true) and said:find(L.MW_PLATES_OFF, 1, true), said)
Overlord.MostWanted, GetCVar, GameTooltip = nil, nil, widget()

-- 3. The rows; the frame of the General's stays lit while the player holds the role.
click(f.generalBtn)
click(f.layersBtn)
click(f.groupsBtn)
assert(role == 1 and jumps == 1 and groupsShown and UI:IsShown(), "a row does not answer")
assert(not f.generalBtn.lit._shown)
f.generalBtn._s.OnEnter(f.generalBtn)
assert(f.generalBtn.lit._shown, "the row under the mouse is not lit")
f.generalBtn._s.OnLeave(f.generalBtn)
assert(not f.generalBtn.lit._shown)
Overlord.General.IsLocalHolder = function() return true end
Overlord.Button:RefreshGeneralButton()
f.generalBtn._s.OnEnter(f.generalBtn)
f.generalBtn._s.OnLeave(f.generalBtn)
assert(f.generalBtn.lit._shown, "the General's row went dark under the mouse")

-- 4. Folded and opened by the tab, remembered. The horn's countdown only ticks on screen.
cooldown = 3725
Overlord.Button:Refresh()
assert(f.hornBtn.status._text == "1:02:05" and tickers == 2, "the countdown is not shown: " .. tostring(f.hornBtn.status._text))
assert(f.hornBtn.label._text == L.FACTION_CALL_BUTTON, "the countdown hides the name")
click(tab)
assert(not UI:IsShown() and OverlordDB.config.toolsExpanded == false and tickers == 0, "folded: not remembered, or still ticking")
Overlord.Button:Refresh()
assert(tickers == 0, "a countdown nobody sees")
UI:SyncDock()
assert(not UI:IsShown(), "a flap the player folded came back")
local made = frames
click(tab)
assert(UI:IsShown() and OverlordDB.config.toolsExpanded == true and tickers == 2 and frames == made, "not reopened as it was")
main:Hide()
Overlord.Button:Refresh()
UI.beat()
assert(not UI:IsShown() and tickers == 0, "still ticking behind a hidden panel")
-- (/ov tools with the panel hidden brings both.)
UI:Toggle()
assert(main._shown and UI:IsShown(), "the tools do not bring the panel")
cooldown = 0
Overlord.Button:Refresh()
assert(f.hornBtn.status._text == "" and tickers == 0)
click(f.hornBtn)

-- 5. An instance.
UI:Toggle()
inside = true
UI:Toggle()
assert(not UI:IsShown(), "opened in an instance")
inside = false
Overlord.InstanceSuspended = true
UI:Toggle()
assert(not UI:IsShown(), "opened while suspended")

-- 6. Wired: the panel, the command, the files, the texts of the seven languages.
local ui, commands, popups = read("UI.lua"), read("Commands.lua"), read("Popups.lua")
assert(ui:find('toolsBtn:SetPoint("TOPLEFT", actionsCard, "TOPLEFT", 4, ActionGridRowY(2))', 1, true))
assert(ui:find("if Overlord.ToolsUI then Overlord.ToolsUI:Toggle() end", 1, true))
assert(ui:find("if Overlord.ToolsUI then Overlord.ToolsUI:SyncDock() end", 1, true))
local _, moves = ui:gsub("Overlord%.ToolsUI:OnPanelLayoutChanged%(%)", "")
assert(moves == 4, "the panel's height, its anchor, its scale and a drag: " .. moves)
assert(popups:find("Overlord.ToolsUI:OnPanelLayoutChanged()", 1, true))
assert(commands:find('cmd == "tools" or cmd == "outils"', 1, true) and commands:find("PrintNotification(L.HELP_TOOLS)", 1, true))
assert(read("Overlord.toc"):find("\nLeaderboardUI.lua\nLifetimeUI.lua\nToolsUI.lua\n", 1, true))
-- 7. The fourth panel, our battles: open by itself where there is room, hung on the tools.
local BR = Overlord.BattleReport
Overlord.BattleReportUI = BRUI
geterrorhandler = function() return error end
Overlord.Fronts = Overlord.Fronts or {}
Overlord.Fronts.GetFeaturedFrontArtPath = function(_, id) return "art " .. id end
Overlord.Fronts.GetHomeArtPath = function() return "home" end
Overlord.InstanceSuspended = false
OverlordCharDB = {}
main._left, UIParent._w = 340, 700
UI:SetExpanded(true, true)
UI:Refresh()
assert(f.battlesBtn.line._text == L.BR_DESC, "no battle yet, and one is told")
local btab = named.OverlordBattlesToggle
assert(btab and btab._point[2] == f and btab._point[3] == "LEFT" and not named.OverlordBattleReportFrame, "over the tools by itself, or no tab")
main._left, UIParent._w = 1400, 2400
UI:OnPanelLayoutChanged()
assert(BRUI:IsShown() and named.OverlordBattleReportFrame._point[2] == f and OverlordDB.config.battlesExpanded == nil, "nobody will see it")
local empty = named.OverlordBattleReportFrame
assert(empty.empty._shown and empty.picture._shown and empty.picture._tex == "home", "an empty frame before the first battle")
click(btab)
UI:OnPanelLayoutChanged()
assert(not BRUI:IsShown() and OverlordDB.config.battlesExpanded == false, "a panel the player folded came back")
BR.PlaceName = function(_, k) return "<" .. k .. ">" end
BR.PointName = function(_, id) return "point " .. id end
local now = GetServerTime()
local function battle(i, live, allies)
    local list = {}
    for n = 1, allies do list[n] = { name = "Ally" .. n, kills = 100 - n, guild = "Iron", class = "MAGE" } end
    return { key = "f" .. i, start = now - i * 5000, last = now - i * 5000 + 600, live = live, hk = 10 + i, blows = 2, deaths = 1, heard = 40, players = allies,
        victims = { Grom = 3, Thrall = 1 }, killers = {}, spots = { a = 4 }, guilds = { { guild = "Iron", kills = 9 } }, allies = list,
        taken = { { zone = "a", faction = "Alliance", at = now - 9 }, { zone = "b", all = true, faction = "Horde", at = now - 99 } } }
end
local battles = {}
for i = 1, 9 do battles[i] = battle(i, i == 1, 40 - i) end
BR.List = function() return battles end
BR.Latest = function() return battles[2] end
main._left = 1400
UIParent._w = 2400
local before = tickers
click(f.battlesBtn)
local b4 = named.OverlordBattleReportFrame
assert(b4 and BRUI:IsShown() and OverlordDB.config.battlesExpanded == true and tickers == before + 1, "its row does not open it")
assert(b4._parent == f and b4._w == 340 and b4._h == f._h and b4._point[1] == "TOPRIGHT" and b4._point[2] == f and b4._point[3] == "TOPLEFT", "not hung on the tools")
assert(f.battlesBtn.lit._shown, "its row does not say it is open")
UI:Refresh()
assert(f.battlesBtn.line._text == "<f2>: 12 HK", "last battle: " .. tostring(f.battlesBtn.line._text))
a, b = UI:Ends(main, main)
assert(a == b4 and b == main, "the PvP groups would dock over it")
-- What it reads: the latest battle, the others by the arrows, one card for what its button names.
local rows = b4.rows
local function wheel(n, delta) for _ = 1, n do b4.card._s.OnMouseWheel(b4.card, delta) end end
assert(b4.name._text == "<f1>" and b4.when._text:find(L.BR_LIVE, 1, true) and b4.you._text:find("11", 1, true) and not b4.empty._shown)
assert(rows[1].head._text:find(L.BR_ALLIES, 1, true) and rows[2].name._text == "Ally1" and rows[2].mid._text == "Iron" and rows[2].icon._shown)
assert(b4.pages[1]._olActiveChrome == true and not b4.pages[2]._olActiveChrome and not b4.up._shown and b4.down._shown)
wheel(3, -1)
assert(rows[1].name._text == "Ally3" and rows[1].head._text == "" and b4.up._shown, "the wheel does not reach the others")
wheel(90, -1)
assert(rows[BRUI.fit].name._text == "Ally39" and rows[BRUI.fit]._shown and not b4.down._shown, "the last ally cannot be read")
click(b4.pages[1])
assert(rows[2].name._text == "Ally1", "a page opened again starts halfway down")
click(b4.pages[4])
assert(b4.pages[4]._olActiveChrome and not b4.pages[1]._olActiveChrome and rows[1].head._text == L.BR_TAKEN and rows[2].name._text == "point a"
    and rows[3].name._text == L.BR_WHOLE_FRONT and rows[4].head._text == L.BR_AROUND, "its button does not turn the page")
click(b4.pages[3])
assert(rows[2].name._text == "Grom" and rows[2].value._text == "x3" and not rows[4]._shown and not rows[2].icon._shown)
click(b4.pages[1]) wheel(5, -1)
click(b4.older)
assert(b4.name._text == "<f2>" and rows[2].name._text == "Ally1", "another battle, scrolled as the last one")
for _ = 1, 12 do click(b4.older) end
assert(b4.name._text == "<f9>" and b4.older._enabled == false and b4.newer._enabled, "the last battle cannot be read")
-- A new battle does not take the one being read away; back on the latest, the panel follows.
table.insert(battles, 1, battle(0, true, 2))
BRUI:Refresh()
assert(b4.name._text == "<f9>", "taken away while it is read")
for _ = 1, 12 do click(b4.newer) end
assert(b4.name._text == "<f0>" and b4.newer._enabled == false)
table.insert(battles, 1, battle(-1, true, 2))
BRUI:Refresh()
assert(b4.name._text == "<f-1>", "the latest is not followed")
table.remove(battles, 1) table.remove(battles, 1)
BRUI:Refresh()
-- The one running ends while it is read: the panel says so.
battles[1] = battle(1, nil, 3)
BRUI.ticker.fn()
assert(not b4.when._text:find(L.BR_LIVE, 1, true), "a battle that ended still says now")
-- No battle yet: said, with neither card nor buttons.
local kept = battles
battles = {}
BRUI:Refresh()
assert(b4.empty._shown and not b4.card._shown and not b4.pages[1]._shown and not b4.older._shown)
battles = kept
BRUI:Refresh()
assert(b4.card._shown and b4.pages[1]._shown and not b4.empty._shown)
-- Outside the fronts, the picture is the game's own map of the zone, or home's without it.
local function shownTiles() local n = 0 for _, tile in ipairs(b4.tiles) do if tile._shown ~= false then n = n + 1 end end return n end
local realMap, world = C_Map, battle(1, nil, 3)
world.key = "#1434"
battles = { world, battle(2, nil, 3) }
C_Map = { GetMapArtLayers = function(id) assert(id == 1434) return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } } end,
    GetMapArtLayerTextures = function() local out = {} for i = 1, 12 do out[i] = 9000 + i end return out end }
BRUI:Refresh()
assert(shownTiles() == 12 and b4.picture._shown == false, "no map of the zone")
assert(b4.tiles[5]._point[4] == 0 and b4.tiles[4]._point[4] > 200 and b4.tiles[5]._point[5] < b4.tiles[1]._point[5], "its tiles are out of place")
click(b4.older)
assert(shownTiles() == 0 and b4.picture._shown and b4.picture._tex == "art f2", "the last map stays over the front's picture")
C_Map = { GetMapArtLayers = function() error("no such map") end, GetMapArtLayerTextures = function() return nil end }
click(b4.newer)
assert(shownTiles() == 0 and b4.picture._shown and b4.picture._tex == "home")
C_Map, battles = realMap, kept
BRUI:Refresh()
-- Any height: picture, lines, card and buttons share it, and nothing runs into the next.
-- (3.0.0: ten tools and five choices need 519, a front of seven points.)
for _, high in ipairs({ 519, 534, 545, 572, 620, 900 }) do
    main._h = high
    UI:OnPanelLayoutChanged()
    local L4 = BRUI.LAYOUT
    local cardTop = b4._h - b4.card._point[5] - b4.card._h
    assert(-b4.side._point[5] + 14 <= cardTop, high .. ": the lines run into the card")
    assert(b4.card._point[5] >= L4.FOOT + 2 * L4.BTN_H and b4.card._h == BRUI.fit * L4.ROW_H + 2 * L4.CARD_PAD)
    assert(BRUI.fit >= L4.ROWS_MIN and BRUI.fit <= L4.ROWS_MAX and b4.artFrame._h >= L4.ART_MIN)
    assert(b4._h == f._h and f._h == high, "not the height of the panels: " .. f._h)
    battles[1] = battle(1, nil, 30)
    BRUI:Refresh()
    wheel(60, -1)
    assert(rows[BRUI.fit]._shown and rows[BRUI.fit].name._text == "Ally30" and not (rows[BRUI.fit + 1] and rows[BRUI.fit + 1]._shown), high .. ": the last ally is out of reach")
    wheel(60, 1)
end
-- A flap may hide a little of its neighbour, or stand a little out: that is still room.
main._left = 340 - UI.LAYOUT.SLACK
UI:OnPanelLayoutChanged()
assert(f._point[1] == "TOPRIGHT" and f._point[3] == "TOPLEFT" and f._point[2] == main, "a few points short count as no room")
main._left = 1400
-- No room beyond the tools: on the other side of the panel, else over the tools, seen through no more.
main._left = 600
UI:OnPanelLayoutChanged()
assert(b4._point[2] == main and b4._point[3] == "TOPRIGHT" and btab._point[2] == main, "not on the other side")
a, b = UI:Ends(main, main)
assert(a == f and b == b4)
UIParent._w = 1100
UI:OnPanelLayoutChanged()
assert(b4._point[2] == f and b4._point[3] == "TOPRIGHT" and b4.under._shown and btab._point[3] == "LEFT", "not over the tools")
a, b = UI:Ends(main, main)
assert(a == f and b == main)
-- Folded with the tools, back with them; nothing ticks meanwhile; folded by its tab, remembered.
click(tab)
f._s.OnHide(f) b4._s.OnHide(b4)
assert(not BRUI:IsShown() and OverlordDB.config.battlesExpanded == true and BRUI.ticker == nil, "still ticking under folded tools")
BRUI:Toggle()
assert(UI:IsShown() and BRUI:IsShown(), "/ov battles does not bring the tools")
click(btab)
assert(not BRUI:IsShown() and UI:IsShown() and OverlordDB.config.battlesExpanded == false and not f.battlesBtn.lit._shown)
inside = true
UI:SetExpanded(false, true)
BRUI:Toggle()
assert(not BRUI:IsShown() and OverlordDB.config.battlesExpanded == false, "opened in an instance")
inside = false
-- 8. The name of the front, too long for its button (UI.lua): cut between two letters in any language.
local source = read("UI.lua"):gsub("\r", "")
local from = assert(source:find("local function TruncateFontStringToWidth", 1, true))
local truncate = assert(loadstring(source:sub(from, select(2, source:find("\nend\n", from, true))) .. " return TruncateFontStringToWidth"))()
for _, name in ipairs({ "\208\175\209\129\208\181\208\189", "\229\184\140\229\176\148\230\150\175", "Ashenvale" }) do
    for width = 1, 12 do
        local said
        truncate({ _fullText = name, SetText = function(_, v)
            said = v
            local letters = v:gsub("[%z\1-\127]", ""):gsub("[\194-\223][\128-\191]", ""):gsub("[\224-\239][\128-\191][\128-\191]", "")
            assert(letters == "", "a letter cut in two at " .. width)
        end, GetStringWidth = function() return #said end }, width)
        assert(#said <= math.max(3, width) and (width < #name or said == name), said)
    end
end

-- 9. 2.12.0: the call for help (HelpCall.lua): its row calls, tells who comes, then counts down while the
-- flap is on screen; its choice under the marks.
do
    local called, left, own = 0, 0, nil
    main._h = 560
    UI:SetExpanded(true, true)
    UI:SyncDock()
    local shown = named.OverlordToolsFrame
    Overlord.HelpCall = { Call = function() called = called + 1 end, Left = function() return left end, Facts = function() return "2 enemies, Westfall" end, HideCard = function() end }
    Overlord.CallAnswer.OwnCall = function(_, kind) return kind == "h" and own or nil end
    UI:Refresh()
    click(shown.helpBtn)
    assert(called == 1 and shown.helpBtn.line._text == L.TOOLS_HELP_DESC and shown.helpBtn.status._text == "", "the row does not call")
    left, own = 252, { count = 1, names = { "Ann Rider" } }
    UI:Refresh()
    assert(shown.helpBtn.status._text == "4:12" and shown.helpBtn.line._text == L.CALL_COMING_ONE:format("Ann Rider"), "who comes: " .. tostring(shown.helpBtn.line._text))
    own.count, own.names = 3, { "Ann Rider", "Bob Rider", "Cat Rider" }
    UI:Refresh()
    assert(shown.helpBtn.line._text == L.CALL_COMING_COUNT:format(3))
    left, own = 0, nil
    UI:Refresh()
    assert(shown.helpBtn.status._text == "" and shown.helpRow ~= nil)
end
-- 10. 2.12.0: the Join button of a battle (UIShared.lua): one press, one battle; no look nor click left over
-- from the state before.
do
    local asked, state = {}, "ready"
    Overlord.CallAnswer.FightState = function() return state, 2 end
    Overlord.CallAnswer.JoinFight = function(_, key) asked[#asked + 1] = key state = "asking" end
    local list = { {}, {} }
    for _, narrow in ipairs({ true, false }) do
        local b = Overlord.UI.CreateJoinButton(widget(), 24, 18, narrow, list)
        list[1].join = b
        asked, state = {}, "ready"
        Overlord.UI.SetJoinButton(b, "ready", "arathi", "Arathi", 2)
        assert(b:IsShown())
        b._s.OnMouseDown(b, "LeftButton") click(b)
        assert(#asked == 1 and asked[1] == "arathi" and b.state == "asking" and b.label._text == "...", "the click: " .. #asked)
        Overlord.UI.SetJoinButton(b, "ready", "arathi", "Arathi", 2)
        b._s.OnMouseDown(b, "LeftButton")
        Overlord.UI.SetJoinButton(b, "ready", "elwynn", "Elwynn", 2)
        click(b)
        assert(#asked == 1, "the row changed under the press, and another battle was asked for")
        Overlord.UI.SetJoinButton(b, "here", "elwynn", "Elwynn", 2) assert(not b:IsShown())
        Overlord.UI.SetJoinButton(b, "ours", "elwynn", "Elwynn", 2) assert(b:IsShown() == not narrow)
        Overlord.UI.SetJoinButton(b, "none", "elwynn", "Elwynn", 0) assert(b:IsShown())
        Overlord.UI.SetJoinButton(b, nil) assert(not b:IsShown())
    end
end

local texts, guide = read("SideLocales.lua"), read("GuideLocales.lua")
for _, key in ipairs({ "HELP_TOOLS", "TOOLS_BUTTON", "TOOLS_BUTTON_TOOLTIP", "TOOLS_COLLAPSE",
    "TOOLS_RAID", "TOOLS_HORN_DESC", "TOOLS_GENERAL_DESC", "TOOLS_GROUPS_DESC", "TOOLS_LAYERS_DESC", "TOOLS_WARROOM_DESC",
    "TOOLS_HELP", "TOOLS_HELP_DESC", "TOOLS_HELP_TIP", "TOOLS_HELP_LIMIT",
    "TOOLS_SCREEN", "TOOLS_ANSWER", "TOOLS_ANSWER_LIVE", "TOOLS_ANSWER_TIP",
    "TOOLS_GROUPS_PLAN", "TOOLS_HORN_COMING", "TOOLS_HORN_INVITED", "TOOLS_HORN_INVITE_TIP", "TOOLS_WARROOM_ONE", "TOOLS_WARROOM_MANY",
    "TOOLS_LEFT", "TOOLS_GENERAL_HOLDER", "TOOLS_GENERAL_YOU", "TOOLS_GENERAL_LEADER", "TOOLS_GENERAL_FRONT", "FA_CLICK_ZONE",
    "MAP_IN_COMBAT", "HELP_MARK", "MW_MARK_ON", "MW_MARK_OLDEST", "MW_MARK_OFF", "MW_MARK_TARGET", "MW_MARK_UNKNOWN", "MW_MARK_ALERT",
    "MW_MARKS_LIST", "MW_MARK_TIP", "MW_PLATES_OFF" }) do
    local _, n = texts:gsub("\n    " .. key .. " = ", "")
    assert(n == 7, key .. " in " .. n .. " languages")
end
local _, told = guide:gsub("/ov tools", "")
assert(told == 7, "the tutorial speaks of the tools in " .. told .. " languages")
_, told = guide:gsub("/ov mark", "")
assert(told == 7, "the tutorial speaks of the marks in " .. told .. " languages")
print("forever tools window: ok")
