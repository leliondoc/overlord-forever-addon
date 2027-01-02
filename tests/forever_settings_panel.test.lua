-- Options page (1.3.5): Blizzard's native vertical layout instead of the custom
-- canvas, chat destination picked by tab NAME, and a button that creates an
-- "Overlord" chat tab. The Settings API is simulated; registration, the chat
-- dropdown entries and the tab creation run through the real SettingsPanel.lua.
local values, settings, dropdowns, inits, printed = {}, {}, {}, {}, {}
local windows = {
    [1] = { name = "General", shown = true, docked = true },
    [2] = { name = "Combat Log", shown = false, docked = true },
    [4] = { name = "Old Tab", shown = false, docked = false }, -- closed window
}
NUM_CHAT_WINDOWS = 10
function GetChatWindowInfo(i)
    local w = windows[i]
    if not w then return "", 14, 0, 0, 0, 0, false, false, nil end
    return w.name, 14, 0, 0, 0, 0, w.shown, false, w.docked
end
function FCF_OpenNewWindow(name)
    for i = 1, NUM_CHAT_WINDOWS do
        if not windows[i] or (not windows[i].shown and not windows[i].docked) then
            windows[i] = { name = name, shown = false, docked = true }
            return
        end
    end
end
function securecall(fn, ...) return fn(...) end
-- No method of Blizzard's options window is wrapped (2.0).
function hooksecurefunc(_, method) error("a method of a Blizzard object was hooked: " .. tostring(method)) end
local title = { SetText = function(self, text) self.text = text end, GetText = function(self) return self.text end }
local panelScripts, panelShown, currentCategory = {}, false, nil
SettingsPanel = { Container = { SettingsList = { Header = { Title = title } } },
    HookScript = function(_, name, fn)
        panelScripts[name] = panelScripts[name] or {}
        table.insert(panelScripts[name], fn)
    end,
    IsShown = function() return panelShown end,
    GetCurrentCategory = function() return currentCategory end,
    DisplayCategory = function(_, category) currentCategory = category; title:SetText(category.name) end }
-- Frames of the addon: scripts kept, shown state followed.
local addonFrames = {}
function CreateFrame()
    local f = { scripts = {}, shown = true }
    function f:SetScript(name, fn) self.scripts[name] = fn end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:IsShown() return self.shown end
    addonFrames[#addonFrames + 1] = f
    return f
end
local function openPanel(open)
    panelShown = open
    for _, fn in ipairs(panelScripts[open and "OnShow" or "OnHide"] or {}) do fn() end
end
-- One tenth of a second of the addon's own frames, as the game runs them: shown only.
local function tick()
    for _, f in ipairs(addonFrames) do
        if f.shown and f.scripts.OnUpdate then f.scripts.OnUpdate(f, 0.11) end
    end
end
C_Timer = { After = function(_, fn) fn() end } -- deferred work runs at once here
local function container()
    local c = { data = {} }
    function c:Add(value, label) self.data[#self.data + 1] = { value = value, label = label } end
    function c:GetData() return self.data end
    return c
end
local layout = { AddInitializer = function(_, init) inits[#inits + 1] = init end }
Settings = {
    RegisterVerticalLayoutCategory = function(name) return { name = name }, layout end,
    RegisterProxySetting = function(_, var, kind, label, default, get, set)
        local s = { var = var, kind = kind, label = label, default = default, get = get, set = set }
        settings[var] = s
        return s
    end,
    CreateCheckbox = function(_, s) s.control = "checkbox" end,
    CreateSlider = function(_, s) s.control = "slider" end,
    CreateSliderOptions = function() return {} end,
    CreateDropdown = function(_, s, options) s.control = "dropdown"; dropdowns[s.var] = options end,
    CreateControlTextContainer = container,
    RegisterAddOnCategory = function() end,
    -- Like Blizzard's proxy settings: SetValue calls the registered setter back.
    SetValue = function(var, value)
        values[var] = value
        if settings[var] then settings[var].set(value) end
    end,
}
function CreateSettingsListSectionHeaderInitializer(name) return { header = name } end
function CreateSettingsButtonInitializer(name, button, click, tooltip, addSearchTags)
    return { button = button, name = name, click = click, addSearchTags = addSearchTags }
end

local scaleApplied = 0
Overlord = { UI = { ApplyUiScale = function() scaleApplied = scaleApplied + 1 end },
    L = {}, PrintNotification = function(_, text) printed[#printed + 1] = text end,
    GuildKillAlert = { enabled = true,
        IsEnabled = function(self) return self.enabled end,
        SetEnabled = function(self, v) self.enabled = v end },
    MostWanted = { on = true, plates = 0,
        AlertsEnabled = function(self) return self.on end,
        SetAlertsEnabled = function(self, v) self.on = v end,
        RefreshPlates = function(self) self.plates = self.plates + 1 end },
    MapMarkers = { mode = "full",
        GetWorldMapDisplayMode = function(self) return self.mode end,
        SetWorldMapDisplayMode = function(self, v) self.mode = v end } }
OverlordDB = { config = {} }
assert(loadfile("SettingsPanel.lua"))()
local SP = Overlord.SettingsPanel
SP:Register()
assert(SP._registered, "Native options page was not registered")

-- 1. Every option has a native control; sections and buttons are present.
local expected = { "Overlord_UiScale", "Overlord_NotificationChat", "Overlord_GuildKillAlert",
    "Overlord_MapOverlayOpacity", "Overlord_MapIconOpacity", "Overlord_MapIconScale", "Overlord_MapPathOpacity",
    "Overlord_MinimapOverlayOpacity", "Overlord_ShowMinimapButton", "Overlord_ShowMinimapCaptureZones",
    "Overlord_ShowMapModeButton",
    "Overlord_AutoWaypointNextObjective",
    "Overlord_ShowFloatingObjective",
    "Overlord_SoundEnabled", "Overlord_MostWantedAlerts", "Overlord_WorldMapMode" }
for _, var in ipairs(expected) do
    assert(settings[var] and settings[var].control, "Missing native control: " .. var)
end
local headers, buttons = 0, {}
for _, init in ipairs(inits) do
    if init.header then headers = headers + 1 end
    if init.button then buttons[#buttons + 1] = init end
end
-- (2.5.0: a third button, the author's contact link, moved here from the panel's grid.)
assert(headers == 4 and #buttons == 3, "Sections or buttons missing")
do
    local contact
    for _, b in ipairs(buttons) do if b.name == "Contact the author" then contact = b end end
    assert(contact and contact.button == "Contact", "the contact button of the options is missing")
    local opened, savedUI, savedTimer = 0, Overlord.UI, C_Timer
    local later = {}
    C_Timer = { After = function(_, fn) later[#later + 1] = fn end }
    Overlord.UI = { ShowContactPopup = function() opened = opened + 1 end }
    contact.click()
    assert(opened == 0 and #later == 1, "the contact link opened inside the options' own click")
    later[1]()
    assert(opened == 1, "the contact button of the options opens nothing")
    Overlord.UI, C_Timer = savedUI, savedTimer
end
-- Blizzard adds a button's search tags from our call: the Options search would read them, then
-- refuse the Discord button's protected call in our name.
for _, b in ipairs(buttons) do
    assert(b.addSearchTags == false, "a button with search tags written by us: " .. b.name)
end

-- 2. The chat destination lists tabs by name, never a closed window.
local options = dropdowns["Overlord_NotificationChat"]()
local labels = {}
for _, o in ipairs(options) do labels[#labels + 1] = o.value .. "=" .. o.label end
assert(table.concat(labels, ",") == "0=Main chat (default),1=General,2=Combat Log",
    "Unexpected chat entries: " .. table.concat(labels, ","))

-- 3. "Create tab" opens an Overlord tab and routes messages there; a second click reuses it.
local createTab
for _, b in ipairs(buttons) do if b.name == "Overlord chat tab" then createTab = b.click end end
assert(createTab, "Chat tab button missing")
createTab()
assert(windows[3] and windows[3].name == "Overlord", "Overlord tab was not created")
assert(OverlordDB.config.notificationChatFrame == 3, "Messages were not routed to the new tab")
assert(values["Overlord_NotificationChat"] == 3, "Dropdown not refreshed after creating the tab")
createTab()
local count = 0
for _, w in pairs(windows) do if w.name == "Overlord" then count = count + 1 end end
assert(count == 1, "A second click created another Overlord tab")

-- 4. Guild raid alerts are now a native checkbox wired to GuildKillAlert.
settings["Overlord_GuildKillAlert"].set(false)
assert(Overlord.GuildKillAlert.enabled == false)
SP:RefreshControls()
assert(values["Overlord_GuildKillAlert"] == false, "RefreshControls did not push the alert state")
-- 5. Our page title carries the Overlord logo; other categories are untouched. The
--    logo is put back by a frame of ours that only runs while the options window is
--    open: no method of Blizzard's window is hooked.
assert(SP._titleWatcher and SP._titleWatcher.shown == false, "the title watcher runs with the options window closed")
SettingsPanel:DisplayCategory(SP._category)
tick()
assert(title.text == "Overlord", "the title was touched with the options window closed: " .. tostring(title.text))
openPanel(true)
tick()
assert(title.text:find("overlord:22:22", 1, true) and title.text:find("Overlord$"), "Logo missing: " .. tostring(title.text))
local withLogo = title.text
local writes, setText = 0, title.SetText
title.SetText = function(self, text) writes = writes + 1; return setText(self, text) end
tick(); tick()
assert(writes == 0 and title.text == withLogo, "the title is rewritten although nothing changed")
SettingsPanel:DisplayCategory({ name = "BugSack" })
tick()
assert(title.text == "BugSack", "Logo leaked onto another addon page")
SettingsPanel:DisplayCategory(SP._category)
tick()
assert(title.text == withLogo, "back on our page: the logo did not come back")
-- A search leaves our page as the current category but Blizzard's header says
-- "Search Results": that text is not ours to replace.
title:SetText("Search Results")
tick(); tick()
assert(title.text == "Search Results", "the search header was replaced by our title: " .. tostring(title.text))
SettingsPanel:DisplayCategory(SP._category)
tick()
assert(title.text == withLogo, "after the search: the logo did not come back")
openPanel(false)
assert(SP._titleWatcher.shown == false, "the title watcher outlives the options window")
title.SetText = setText

-- 6. A click runs the setter (and its side effect) once: the setter's own
--    Settings.SetValue notification must not call it back in a loop.
settings["Overlord_UiScale"].set(1.1)
assert(scaleApplied == 1, "Setter re-entered through Settings.SetValue: " .. scaleApplied)
assert(OverlordDB.config.uiScale == 1.1 and values["Overlord_UiScale"] == 1.1)

print("Settings panel: native layout, chat tab by name, Overlord tab creation OK")

-- 7. Map icon size (player request 1.3.6): 50-150 %, saved and clamped.
settings["Overlord_MapIconScale"].set(0.7)
assert(OverlordDB.config.mapIconScale == 0.7 and values["Overlord_MapIconScale"] == 0.7)
settings["Overlord_MapIconScale"].set(3)
assert(OverlordDB.config.mapIconScale == 1.5, "Icon size not clamped to 150 %")
assert(settings["Overlord_MapIconScale"].get() == 1.5)
-- 1.7.1: Most Wanted alerts get a native checkbox wired to its module (default on).
-- The world map display is one dropdown (full, compact, circles only since 2.3.2, hidden), compact by default (1.8.2).
assert(settings["Overlord_MostWantedAlerts"].default == true and settings["Overlord_WorldMapMode"].default == "compact")
settings["Overlord_MostWantedAlerts"].set(false)
assert(Overlord.MostWanted.on == false and Overlord.MostWanted.plates == 1, "Most Wanted box not wired")
assert(settings["Overlord_MostWantedAlerts"].get() == false)
-- 2.12.0: the calls for help of the zone; off, the one on screen goes.
local gone = 0
Overlord.HelpCall = { HideCard = function() gone = gone + 1 end }
assert(settings["Overlord_HelpAlerts"].default == true and settings["Overlord_HelpAlerts"].get() == true)
settings["Overlord_HelpAlerts"].set(false)
assert(OverlordDB.config.helpAlerts == false and settings["Overlord_HelpAlerts"].get() == false and gone == 1)
settings["Overlord_HelpAlerts"].set(true)
assert(settings["Overlord_HelpAlerts"].get() == true and gone == 1)
Overlord.HelpCall = nil
settings["Overlord_WorldMapMode"].set("compact")
assert(Overlord.MapMarkers.mode == "compact" and settings["Overlord_WorldMapMode"].get() == "compact", "World map mode not wired")
local mapModes = {}
for _, o in ipairs(dropdowns["Overlord_WorldMapMode"]()) do mapModes[#mapModes + 1] = o.value end
assert(table.concat(mapModes, ",") == "full,compact,circles,hidden", "World map modes: " .. table.concat(mapModes, ","))
-- The raid opened to layer requests: off until the player ticks it; "Lend my layer" on.
assert(settings["Overlord_JoinRaid"].default == false and settings["Overlord_JoinRaid"].get() == false, "raid box: off by default")
assert(settings["Overlord_JoinLayers"].default == true and settings["Overlord_JoinLayers"].get() == true)
settings["Overlord_JoinRaid"].set(true)
assert(OverlordDB.config.joinRaid == true and settings["Overlord_JoinRaid"].get() == true, "raid box not wired")
settings["Overlord_JoinRaid"].set(false)
assert(OverlordDB.config.joinRaid == false and settings["Overlord_JoinRaid"].get() == false)
-- 2.3.2: the world map corner button, both ways (box -> map, map -> box), never in a loop.
do
    local calls = 0
    Overlord.MapMarkers.SetMapModeButtonShown = function(_, shown)
        calls = calls + 1
        if (OverlordDB.config.mapModeButtonHidden ~= true) == shown then return false end
        OverlordDB.config.mapModeButtonHidden = (not shown) or nil
        SP:NotifyMapModeButtonShown(shown)
        return true
    end
    local box = settings["Overlord_ShowMapModeButton"]
    assert(box.default == true and box.get() == true, "map button box: shown by default")
    box.set(false)
    assert(OverlordDB.config.mapModeButtonHidden == true and box.get() == false and calls == 1,
        "the box did not hide the map button once: " .. calls)
    -- Hidden from the map (right-click, Filters menu, /ov map button): the box follows.
    Overlord.MapMarkers:SetMapModeButtonShown(true)
    assert(values["Overlord_ShowMapModeButton"] == true and box.get() == true and calls == 2,
        "the box did not follow the map: " .. calls)
end
print("Settings panel: native controls, chat tab, guild alerts, Most Wanted, world map, scale OK")

-- 2.9.1 (taint audit): the chat tab is never created from addon code in combat or in an instance
-- (FCF_OpenNewWindow rewrites the chat window's channel and message lists), and the options window
-- is not closed by the addon in combat (HideUIPanel there is an "action blocked by an addon").
do
    for i = 1, NUM_CHAT_WINDOWS do
        if windows[i] and windows[i].name == "Overlord" then windows[i] = nil end
    end
    local opened = 0
    local savedOpen = FCF_OpenNewWindow
    FCF_OpenNewWindow = function(...) opened = opened + 1; return savedOpen(...) end
    local combat = true
    function InCombatLockdown() return combat end
    ERR_NOT_IN_COMBAT = "You can't do that while in combat"
    local before = #printed
    assert(SP:CreateOverlordChatTab() == false and opened == 0, "the chat tab was created in combat")
    assert(printed[#printed] and printed[#printed]:find(ERR_NOT_IN_COMBAT, 1, true) and #printed == before + 1,
        "no combat line for the chat tab")
    combat = false
    Overlord.InstanceSuspended = true
    assert(SP:CreateOverlordChatTab() == false and opened == 0, "the chat tab was created in an instance")
    Overlord.InstanceSuspended = nil
    assert(SP:CreateOverlordChatTab() == true and opened == 1, "the chat tab is no longer created out of combat")
    assert(printed[#printed]:find("/reload", 1, true), "a created tab does not ask for the reload")
    assert(SP:CreateOverlordChatTab() == true and opened == 1
        and not printed[#printed]:find("/reload", 1, true), "an existing tab asks for a reload")
    FCF_OpenNewWindow = savedOpen

    local hidden = 0
    function HideUIPanel() hidden = hidden + 1; panelShown = false end
    panelShown = true
    combat = true
    assert(SP:Close() == false and hidden == 0 and panelShown, "the options window was closed by the addon in combat")
    combat = false
    assert(SP:Close() == true and hidden == 1, "the options window no longer closes out of combat")
    InCombatLockdown, HideUIPanel = nil, nil
end
print("Settings panel: chat tab and options closing refused in combat and in instances OK")
