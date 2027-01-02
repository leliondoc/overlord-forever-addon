-- SettingsPanel.lua - Esc > Options > AddOns > Overlord (Blizzard native vertical layout)
Overlord = Overlord or {}
Overlord.SettingsPanel = {}

local L = Overlord.L


local UI_SCALE_MIN = 0.8
local UI_SCALE_MAX = 1.2
local UI_SCALE_STEP = 0.1
local DEFAULT_SCALE = 1.0

Overlord.SettingsPanel.UiScaleVariableName = "Overlord_UiScale"
Overlord.SettingsPanel.NotificationChatVariableName = "Overlord_NotificationChat"
Overlord.SettingsPanel.MapOverlayOpacityVariableName = "Overlord_MapOverlayOpacity"
Overlord.SettingsPanel.MinimapOverlayOpacityVariableName = "Overlord_MinimapOverlayOpacity"
Overlord.SettingsPanel.MapPathOpacityVariableName = "Overlord_MapPathOpacity"
Overlord.SettingsPanel.AutoWaypointVariableName = "Overlord_AutoWaypointNextObjective"
Overlord.SettingsPanel.ShowMinimapButtonVariableName = "Overlord_ShowMinimapButton"
Overlord.SettingsPanel.ShowMapModeButtonVariableName = "Overlord_ShowMapModeButton"
Overlord.SettingsPanel.ShowMinimapCaptureZonesVariableName = "Overlord_ShowMinimapCaptureZones"
Overlord.SettingsPanel.ShowFloatingObjectiveVariableName = "Overlord_ShowFloatingObjective"
Overlord.SettingsPanel.SoundEnabledVariableName = "Overlord_SoundEnabled"
Overlord.SettingsPanel.MapIconOpacityVariableName = "Overlord_MapIconOpacity"
Overlord.SettingsPanel.MapIconScaleVariableName = "Overlord_MapIconScale"

local NOTIF_CHAT_MIN = 0
local DEFAULT_NOTIF_CHAT = 0

local MAP_OVERLAY_OPACITY_MIN = 0.2
local MAP_OVERLAY_OPACITY_MAX = 1.0
local MAP_OVERLAY_OPACITY_STEP = 0.1
local DEFAULT_MAP_OVERLAY_OPACITY = 1.0
local DEFAULT_MINIMAP_OVERLAY_OPACITY = 0.2

local MAP_PATH_OPACITY_MIN = 1.0
local MAP_PATH_OPACITY_MAX = 3.0
local MAP_PATH_OPACITY_STEP = 0.25
local DEFAULT_MAP_PATH_OPACITY = 1.0
local DEFAULT_AUTO_WAYPOINT = true
local DEFAULT_SHOW_MINIMAP_BUTTON = true
local DEFAULT_SHOW_MINIMAP_CAPTURE_ZONES = true
local DEFAULT_SOUND_ENABLED = true
-- Icones des points de capture sur la carte du monde : a 100 % elles masquaient
-- les points d'exclamation de quete dans les villes.
local DEFAULT_MAP_ICON_OPACITY = 0.5

local function scheduleActionGridActiveRefresh()
    local ui = Overlord.UI
    if ui and ui.ScheduleActionGridActiveRefresh then
        ui:ScheduleActionGridActiveRefresh()
    end
end

local settingsSuppressSideEffects = false
local minimapOpacityRefreshPending = false
local mapOpacityRefreshPending = false

local function requestMinimapOpacityRefresh()
    if minimapOpacityRefreshPending then return end
    minimapOpacityRefreshPending = true
    C_Timer.After(0.15, function()
        minimapOpacityRefreshPending = false
        if Overlord.MapMarkers and Overlord.MapMarkers.RefreshMinimapOverlayOpacity then
            Overlord.MapMarkers:RefreshMinimapOverlayOpacity()
        end
    end)
end

-- Coalesce les +/- opacite carte/chemins (evite N rebuilds overlays).
local mapOpacityContentOnly = true
local function requestMapOpacityRefresh(contentOnly)
    if contentOnly == false then
        mapOpacityContentOnly = false
    end
    if mapOpacityRefreshPending then return end
    mapOpacityRefreshPending = true
    C_Timer.After(0.15, function()
        mapOpacityRefreshPending = false
        local onlyContent = mapOpacityContentOnly
        mapOpacityContentOnly = true
        if Overlord.MapMarkers and Overlord.MapMarkers.RequestOverlayRefresh then
            Overlord.MapMarkers:RequestOverlayRefresh(onlyContent)
        end
    end)
end


local function clampScale(v)
    v = tonumber(v) or DEFAULT_SCALE
    if v < UI_SCALE_MIN then v = UI_SCALE_MIN end
    if v > UI_SCALE_MAX then v = UI_SCALE_MAX end
    return math.floor(v * 10 + 0.5) / 10
end

local function formatScaleLabel(value)
    -- En pourcentage, comme la taille des icones de la carte.
    local v = clampScale(tonumber(value) or DEFAULT_SCALE)
    return string.format("%d%%", math.floor(v * 100 + 0.5))
end

local function maxChatWindows()
    local n = NUM_CHAT_WINDOWS
    if type(n) == "number" and n > 0 then return n end
    return 10
end

local function clampNotificationChat(v)
    v = math.floor(tonumber(v) or DEFAULT_NOTIF_CHAT)
    local hi = maxChatWindows()
    if v < NOTIF_CHAT_MIN then v = NOTIF_CHAT_MIN end
    if v > hi then v = hi end
    return v
end

local function clampMapOverlayOpacity(v)
    v = tonumber(v) or DEFAULT_MAP_OVERLAY_OPACITY
    if v < MAP_OVERLAY_OPACITY_MIN then v = MAP_OVERLAY_OPACITY_MIN end
    if v > MAP_OVERLAY_OPACITY_MAX then v = MAP_OVERLAY_OPACITY_MAX end
    return math.floor(v * 10 + 0.5) / 10
end

local function formatMapOverlayOpacityLabel(value)
    local v = clampMapOverlayOpacity(value)
    return string.format("%d%%", math.floor(v * 100 + 0.5))
end

local function clampMapPathOpacity(v)
    v = tonumber(v) or DEFAULT_MAP_PATH_OPACITY
    if v < MAP_PATH_OPACITY_MIN then v = MAP_PATH_OPACITY_MIN end
    if v > MAP_PATH_OPACITY_MAX then v = MAP_PATH_OPACITY_MAX end
    return math.floor(v * 100 + 0.5) / 100
end

local function formatMapPathOpacityLabel(value)
    local v = clampMapPathOpacity(value)
    if v == math.floor(v) then
        return string.format("%.0f×", v)
    end
    return string.format("%.2g×", v)
end

-- Pushes a value into the Settings control. Blizzard's proxy SetValue calls the
-- registered setter again; while notifying, that call is ignored (see addRow),
-- otherwise every click re-ran the setter and its side effects in a loop.
local settingsNotifying = false
local function notifySettingsAPI(varName, value)
    if not Settings or settingsNotifying then return end
    settingsNotifying = true
    if Settings.SetValue then
        pcall(Settings.SetValue, varName, value, true)
    elseif Settings.NotifyUpdate then
        pcall(Settings.NotifyUpdate, varName)
    end
    settingsNotifying = false
end

local function getScale()
    return clampScale(OverlordDB and OverlordDB.config and OverlordDB.config.uiScale)
end

local function setScale(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.uiScale = clampScale(value)
    if Overlord.UI and Overlord.UI.ApplyUiScale then
        Overlord.UI:ApplyUiScale()
    end
    notifySettingsAPI(Overlord.SettingsPanel.UiScaleVariableName, OverlordDB.config.uiScale)
end

local function getNotificationChat()
    return clampNotificationChat(OverlordDB and OverlordDB.config and OverlordDB.config.notificationChatFrame)
end

local function setNotificationChat(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.notificationChatFrame = clampNotificationChat(value)
    notifySettingsAPI(Overlord.SettingsPanel.NotificationChatVariableName, OverlordDB.config.notificationChatFrame)
end

local function getMapOverlayOpacity()
    return clampMapOverlayOpacity(OverlordDB and OverlordDB.config and OverlordDB.config.mapOverlayOpacity)
end

local function setMapOverlayOpacity(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.mapOverlayOpacity = clampMapOverlayOpacity(value)
    if not settingsSuppressSideEffects then
        requestMapOpacityRefresh(true)
    end
    notifySettingsAPI(Overlord.SettingsPanel.MapOverlayOpacityVariableName, OverlordDB.config.mapOverlayOpacity)
end

local function getMinimapOverlayOpacity()
    return clampMapOverlayOpacity(OverlordDB and OverlordDB.config and OverlordDB.config.minimapOverlayOpacity)
end

local function setMinimapOverlayOpacity(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.minimapOverlayOpacity = clampMapOverlayOpacity(value)
    if not settingsSuppressSideEffects then
        requestMinimapOpacityRefresh()
    end
    notifySettingsAPI(Overlord.SettingsPanel.MinimapOverlayOpacityVariableName, OverlordDB.config.minimapOverlayOpacity)
end

-- 0 = icones masquees ; sinon 10 a 100 % par pas de 10 %.
local function clampMapIconOpacity(v)
    v = tonumber(v) or DEFAULT_MAP_ICON_OPACITY
    if v < 0 then v = 0 end
    if v > MAP_OVERLAY_OPACITY_MAX then v = MAP_OVERLAY_OPACITY_MAX end
    return math.floor(v * 10 + 0.5) / 10
end

local function formatMapIconOpacityLabel(value)
    local v = clampMapIconOpacity(value)
    if v <= 0 then return (L and L.SETTINGS_TOGGLE_OFF) or "Disabled" end
    return formatMapOverlayOpacityLabel(v)
end

local function getMapIconOpacity()
    local cfg = OverlordDB and OverlordDB.config
    local v = cfg and cfg.mapIconOpacity
    if v == nil then v = DEFAULT_MAP_ICON_OPACITY end
    return clampMapIconOpacity(v)
end

local function setMapIconOpacity(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.mapIconOpacity = clampMapIconOpacity(value)
    if not settingsSuppressSideEffects then
        requestMapOpacityRefresh(true)
    end
    notifySettingsAPI(Overlord.SettingsPanel.MapIconOpacityVariableName, OverlordDB.config.mapIconOpacity)
end

-- Taille des icones de carte : 50 a 150 % par pas de 10 %.
local function getMapIconScale()
    local v = tonumber(OverlordDB and OverlordDB.config and OverlordDB.config.mapIconScale) or 1
    v = math.floor(v * 10 + 0.5) / 10
    if v < 0.5 then v = 0.5 elseif v > 1.5 then v = 1.5 end
    return v
end

local function setMapIconScale(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    local v = math.floor((tonumber(value) or 1) * 10 + 0.5) / 10
    if v < 0.5 then v = 0.5 elseif v > 1.5 then v = 1.5 end
    OverlordDB.config.mapIconScale = v
    if not settingsSuppressSideEffects then
        requestMapOpacityRefresh(false)
    end
    notifySettingsAPI(Overlord.SettingsPanel.MapIconScaleVariableName, v)
end

local function getMapPathOpacity()
    return clampMapPathOpacity(OverlordDB and OverlordDB.config and OverlordDB.config.mapPathOpacity)
end

local function setMapPathOpacity(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.mapPathOpacity = clampMapPathOpacity(value)
    if not settingsSuppressSideEffects then
        -- Chemins : contenu seul suffit (pas de ResetMapLayoutKey).
        requestMapOpacityRefresh(true)
    end
    notifySettingsAPI(Overlord.SettingsPanel.MapPathOpacityVariableName, OverlordDB.config.mapPathOpacity)
end

local function getAutoWaypoint()
    return OverlordDB and OverlordDB.config
        and OverlordDB.config.autoWaypointNextObjective == true
end

local function setAutoWaypoint(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.autoWaypointNextObjective = value == true
    if Overlord.ZoneIndicator and Overlord.ZoneIndicator.OnAutoWaypointSettingChanged then
        Overlord.ZoneIndicator:OnAutoWaypointSettingChanged(OverlordDB.config.autoWaypointNextObjective)
    end
    notifySettingsAPI(Overlord.SettingsPanel.AutoWaypointVariableName, OverlordDB.config.autoWaypointNextObjective)
end

local function getShowMinimapCaptureZones()
    if OverlordDB and OverlordDB.config and OverlordDB.config.showMinimapCaptureZones == false then
        return false
    end
    return true
end

local function getShowMinimapButton()
    if OverlordDB and OverlordDB.config and OverlordDB.config.showMinimapButton == false then
        return false
    end
    return true
end

local function setShowMinimapButton(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.showMinimapButton = value == true
    if not settingsSuppressSideEffects and Overlord.MapMarkers
        and Overlord.MapMarkers.RefreshMinimapButtonVisibility then
        Overlord.MapMarkers:RefreshMinimapButtonVisibility()
    end
    notifySettingsAPI(Overlord.SettingsPanel.ShowMinimapButtonVariableName,
        OverlordDB.config.showMinimapButton)
end

-- 2.3.2: the Overlord button in the world map's corner (MapMarkers SetMapModeButtonShown).
local function getShowMapModeButton()
    local cfg = OverlordDB and OverlordDB.config
    return not (cfg and cfg.mapModeButtonHidden == true)
end

local function setShowMapModeButton(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    local mm = Overlord.MapMarkers
    if not settingsSuppressSideEffects and mm and mm.SetMapModeButtonShown then
        mm:SetMapModeButtonShown(value == true)
    else
        OverlordDB.config.mapModeButtonHidden = value ~= true or nil
    end
end

-- Changed from the map (right-click, Filters menu, /ov map button): the options follow.
function Overlord.SettingsPanel:NotifyMapModeButtonShown(shown)
    notifySettingsAPI(Overlord.SettingsPanel.ShowMapModeButtonVariableName, shown == true)
end

local function setShowMinimapCaptureZones(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.showMinimapCaptureZones = value == true
    if not settingsSuppressSideEffects and Overlord.MapMarkers and Overlord.MapMarkers.RefreshMinimapCaptureZonesVisibility then
        Overlord.MapMarkers:RefreshMinimapCaptureZonesVisibility()
    end
    notifySettingsAPI(Overlord.SettingsPanel.ShowMinimapCaptureZonesVariableName, OverlordDB.config.showMinimapCaptureZones)
end

-- Menu « Suivi » de la minicarte (MapMarkers).
function Overlord.SettingsPanel:SetShowMinimapCaptureZones(value)
    setShowMinimapCaptureZones(value)
end

-- Fenetre flottante « Prochain objectif » (desactivee par defaut). Accesseurs
-- exposes par champs : les fonctions d'enregistrement sont a la limite d'upvalues.
function Overlord.SettingsPanel.GetShowFloatingObjective()
    return OverlordDB and OverlordDB.config and OverlordDB.config.showFloatingObjective == true or false
end

function Overlord.SettingsPanel.SetShowFloatingObjective(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.showFloatingObjective = value == true
    if Overlord.ZoneIndicator and Overlord.ZoneIndicator.RefreshHud then
        pcall(Overlord.ZoneIndicator.RefreshHud, Overlord.ZoneIndicator)
    end
    if Settings and Settings.GetSetting then
        local setting = Settings.GetSetting(Overlord.SettingsPanel.ShowFloatingObjectiveVariableName)
        if setting and setting.GetValue and setting:GetValue() ~= OverlordDB.config.showFloatingObjective
            and setting.SetValue then
            pcall(setting.SetValue, setting, OverlordDB.config.showFloatingObjective)
        end
    end
end

local function getSoundEnabled()
    if OverlordDB and OverlordDB.config and OverlordDB.config.soundEnabled == false then
        return false
    end
    return true
end

local function stopActiveOverlordSounds()
    if Overlord.StopGeneralDuelMusic then
        Overlord:StopGeneralDuelMusic()
    end
    if Overlord.GeneralNameplate and Overlord.GeneralNameplate.StopDuelMusic then
        Overlord.GeneralNameplate:StopDuelMusic()
    end
end

local function setSoundEnabled(value)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.soundEnabled = value == true
    if not value then
        stopActiveOverlordSounds()
    end
    notifySettingsAPI(Overlord.SettingsPanel.SoundEnabledVariableName, OverlordDB.config.soundEnabled)
end

-- ==================== Native options page ====================
-- Esc > Options > AddOns > Overlord uses Blizzard's own vertical layout, like most
-- addons: checkboxes, sliders and dropdowns drawn by the game, one short tooltip
-- on hover, Blizzard's "Defaults" button. Rows are declared as data so no single
-- function approaches Lua 5.1's 60-upvalue limit.

local SP = Overlord.SettingsPanel
SP.GuildKillAlertVariableName = "Overlord_GuildKillAlert"
SP.GuildKillAllyAlertVariableName = "Overlord_GuildKillAllyAlert"
SP.MostWantedAlertsVariableName = "Overlord_MostWantedAlerts"
SP.WorldMapModeVariableName = "Overlord_WorldMapMode"
local CHAT_TAB_NAME = "Overlord"
local SETTINGS_TITLE_LOGO = "|TInterface\\AddOns\\Overlord\\Textures\\overlord:22:22:0:2|t"

local function Lx(key, fallback)
    return (L and L[key]) or fallback
end

-- A chat window the player can see: a docked tab or a shown floating window.
local function chatWindowInUse(index)
    if type(GetChatWindowInfo) ~= "function" then return false end
    local name, _, _, _, _, _, shown, _, docked = GetChatWindowInfo(index)
    return name ~= nil and name ~= "" and (shown or docked) and true or false
end

local function findChatTab(name)
    for i = 1, maxChatWindows() do
        if chatWindowInUse(i) and GetChatWindowInfo(i) == name then return i end
    end
    return nil
end

-- Dropdown entries: the main chat, then every visible tab by its own name.
local function chatWindowOptions()
    local container = Settings.CreateControlTextContainer()
    container:Add(0, Lx("NOTIFICATION_CHAT_DEFAULT", "Main chat (default)"))
    local current = getNotificationChat()
    for i = 1, maxChatWindows() do
        if chatWindowInUse(i) or i == current then
            local name = type(GetChatWindowInfo) == "function" and GetChatWindowInfo(i) or nil
            container:Add(i, (name and name ~= "") and name or tostring(i))
        end
    end
    return container:GetData()
end

-- Opens (or reuses) a chat tab named "Overlord" and routes Overlord messages there.
-- The player then moves, hides or closes it like any other chat tab.
function SP:CreateOverlordChatTab()
    -- 2.9.1 : FCF_OpenNewWindow lance depuis Overlord reecrit les listes de la fenetre de chat
    -- (canaux, types de messages) ; jamais en instance ni en combat.
    if Overlord.InstanceSuspended or (IsInInstance and IsInInstance()) then
        Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. (L and L.DISABLED_IN_INSTANCE or ""))
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. (ERR_NOT_IN_COMBAT or ""))
        return false
    end
    local index, created = findChatTab(CHAT_TAB_NAME), false
    if not index and type(FCF_OpenNewWindow) == "function" then
        pcall(FCF_OpenNewWindow, CHAT_TAB_NAME, true)
        index = findChatTab(CHAT_TAB_NAME)
        created = index ~= nil
    end
    if not index then
        Overlord:PrintNotification("|cFFFF4444[Overlord]|r "
            .. Lx("CHAT_TAB_FAILED", "No free chat tab. Close one, then try again."))
        return false
    end
    setNotificationChat(index)
    -- (3.0.1: a tab opened from addon code leaves the chat's own lists marked with our name until
    -- the interface reloads; the game has saved the tab by then.)
    Overlord:PrintNotification("|cFFFFD100[Overlord]|r "
        .. Lx("CHAT_TAB_READY", "Overlord messages now appear in this tab.")
        .. (created and (" " .. Lx("CHAT_TAB_RELOAD", "Type /reload once to avoid chat errors.")) or ""))
    return true
end

local function getGuildKillAlert()
    local gka = Overlord.GuildKillAlert
    return gka and gka.IsEnabled and gka:IsEnabled() or false
end

local function setGuildKillAlert(value)
    local gka = Overlord.GuildKillAlert
    if gka and gka.SetEnabled then gka:SetEnabled(value == true) end
end

local function getMostWantedAlerts()
    local mw = Overlord.MostWanted
    return mw and mw.AlertsEnabled and mw:AlertsEnabled() or false
end

local function setMostWantedAlerts(value)
    local mw = Overlord.MostWanted
    if mw and mw.SetAlertsEnabled then
        mw:SetAlertsEnabled(value == true)
        if mw.RefreshPlates then pcall(mw.RefreshPlates, mw) end
    end
end

-- Carte du monde : complet, compact (nom le long du cercle, par defaut) ou masque (MapMarkers).
local function getWorldMapMode()
    local mm = Overlord.MapMarkers
    return mm and mm.GetWorldMapDisplayMode and mm:GetWorldMapDisplayMode() or "compact"
end

local function setWorldMapMode(value)
    local mm = Overlord.MapMarkers
    if mm and mm.SetWorldMapDisplayMode then mm:SetWorldMapDisplayMode(value) end
end

local function getGuildKillAllyAlert()
    local gka = Overlord.GuildKillAlert
    return gka and gka.IsAllyEnabled and gka:IsAllyEnabled() or false
end

local function setGuildKillAllyAlert(value)
    local gka = Overlord.GuildKillAlert
    if gka and gka.SetAllyEnabled then gka:SetAllyEnabled(value == true) end
end

local function sliderOptions(minValue, maxValue, step, formatter)
    local options = Settings.CreateSliderOptions(minValue, maxValue, step)
    local labels = MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label
    if options and options.SetLabelFormatter and labels and formatter then
        pcall(options.SetLabelFormatter, options, labels.Right, formatter)
    end
    return options
end

-- kind: "header" | "button" | "checkbox" | "slider" | "dropdown".
local ROWS = {
    { kind = "header", label = "SETTINGS_SECTION_GENERAL", fallback = "General" },
    { kind = "button", label = "ACTION_SHORTCUT_LABEL", fallback = "Action bar shortcut",
        button = "ACTION_SHORTCUT_BUTTON", buttonFallback = "Pick up",
        tooltip = "ACTION_SHORTCUT_TOOLTIP",
        click = function()
            if Overlord.ActionShortcut and Overlord.ActionShortcut.Pickup then
                Overlord.ActionShortcut:Pickup()
            end
        end },
    { kind = "slider", var = SP.UiScaleVariableName, label = "UI_SCALE_LABEL", fallback = "Panel scale",
        tooltip = "UI_SCALE_TOOLTIP", default = DEFAULT_SCALE, get = getScale, set = setScale,
        min = UI_SCALE_MIN, max = UI_SCALE_MAX, step = UI_SCALE_STEP, format = formatScaleLabel },
    { kind = "checkbox", var = SP.SoundEnabledVariableName, label = "SOUND_ENABLED_LABEL",
        fallback = "Overlord sounds", tooltip = "SOUND_ENABLED_TOOLTIP",
        default = DEFAULT_SOUND_ENABLED, get = getSoundEnabled, set = setSoundEnabled },
    -- 2.5.0: the author's contact link (it was a button of the panel's grid, now Layers). On the
    -- next frame, outside Blizzard's Settings click path, like the chat tab below.
    { kind = "button", label = "CONTACT_POPUP_TITLE", fallback = "Contact the author",
        button = "CONTACT_BUTTON", buttonFallback = "Contact", tooltip = "CONTACT_BUTTON_TOOLTIP",
        click = function()
            local function open()
                if Overlord.UI and Overlord.UI.ShowContactPopup then Overlord.UI:ShowContactPopup() end
            end
            if C_Timer and C_Timer.After then C_Timer.After(0, open) else open() end
        end },

    { kind = "header", label = "SETTINGS_SECTION_CHAT", fallback = "Chat" },
    { kind = "dropdown", var = SP.NotificationChatVariableName, label = "NOTIFICATION_CHAT_LABEL",
        fallback = "Overlord messages", tooltip = "NOTIFICATION_CHAT_TOOLTIP",
        default = DEFAULT_NOTIF_CHAT, get = getNotificationChat, set = setNotificationChat,
        options = chatWindowOptions },
    { kind = "button", label = "CHAT_TAB_LABEL", fallback = "Overlord chat tab",
        button = "CHAT_TAB_BUTTON", buttonFallback = "Create tab", tooltip = "CHAT_TAB_TOOLTIP",
        -- Next frame, outside Blizzard's Settings click path: FCF chat-frame code
        -- run from that path is the usual chat taint source.
        click = function()
            if C_Timer and C_Timer.After then
                C_Timer.After(0, function() SP:CreateOverlordChatTab() end)
            else
                SP:CreateOverlordChatTab()
            end
        end },
    { kind = "checkbox", var = SP.GuildKillAlertVariableName, label = "GUILD_KILL_ALERT_ENABLED_LABEL",
        fallback = "Enemy guild raid alerts", tooltip = "GUILD_KILL_ALERT_ENABLED_TOOLTIP",
        default = true, get = getGuildKillAlert, set = setGuildKillAlert },
    { kind = "checkbox", var = SP.GuildKillAllyAlertVariableName, label = "GUILD_KILL_ALLY_ENABLED_LABEL",
        fallback = "Allied guild rampages", tooltip = "GUILD_KILL_ALLY_ENABLED_TOOLTIP",
        default = true, get = getGuildKillAllyAlert, set = setGuildKillAllyAlert },
    { kind = "checkbox", var = SP.MostWantedAlertsVariableName, label = "MW_ALERTS_LABEL",
        fallback = "Nemesis alerts", tooltip = "MW_ALERTS_TOOLTIP",
        default = true, get = getMostWantedAlerts, set = setMostWantedAlerts },
    -- 2.12.0: the allies of the zone who call for help (HelpCall.lua).
    { kind = "checkbox", var = "Overlord_HelpAlerts", label = "CALLHELP_ALERTS_LABEL",
        fallback = "Help alerts", tooltip = "CALLHELP_ALERTS_TOOLTIP",
        default = true,
        get = function()
            local cfg = OverlordDB and OverlordDB.config
            return not (cfg and cfg.helpAlerts == false)
        end,
        set = function(value)
            if not OverlordDB then return end
            OverlordDB.config = OverlordDB.config or {}
            OverlordDB.config.helpAlerts = value ~= false
            if value == false and Overlord.HelpCall then Overlord.HelpCall:HideCard() end
        end },
    { kind = "checkbox", var = "Overlord_KillChatLine", label = "KILL_CHAT_LABEL",
        fallback = "Chat line on each honorable kill", tooltip = "KILL_CHAT_TOOLTIP",
        default = false,
        get = function()
            local cfg = OverlordDB and OverlordDB.config
            return cfg ~= nil and cfg.killChatLine == true
        end,
        set = function(value)
            if not OverlordDB then return end
            OverlordDB.config = OverlordDB.config or {}
            OverlordDB.config.killChatLine = value == true
        end },
    -- 2.3.2: capture, outpost and mine alerts from the player's zone (default), continent or the
    -- whole world (Overlord:GetAlertScope; the 1.8.0 "whole world" box ticked reads as world).
    { kind = "dropdown", var = "Overlord_AlertScope", label = "ALERT_SCOPE_LABEL",
        fallback = "Capture alerts", tooltip = "ALERT_SCOPE_TOOLTIP",
        default = "zone",
        get = function()
            return Overlord.GetAlertScope and Overlord:GetAlertScope() or "zone"
        end,
        set = function(value)
            if not OverlordDB or not (Overlord.ALERT_SCOPES and Overlord.ALERT_SCOPES[value]) then return end
            OverlordDB.config = OverlordDB.config or {}
            OverlordDB.config.alertScope = value
            OverlordDB.config.worldwideAlerts = nil
        end,
        choices = { { "zone", "ALERT_SCOPE_ZONE", "My zone" }, { "continent", "ALERT_SCOPE_CONTINENT", "My continent" },
            { "world", "ALERT_SCOPE_WORLD", "Whole world" } } },
    -- 2.3.0: off = keep and outpost alerts only when the player's guild is involved.
    { kind = "checkbox", var = "Overlord_OtherGuildSiteAlerts", label = "OTHER_GUILD_SITE_ALERTS_LABEL",
        fallback = "Keep and outpost alerts of other guilds", tooltip = "OTHER_GUILD_SITE_ALERTS_TOOLTIP",
        default = false,
        get = function()
            local cfg = OverlordDB and OverlordDB.config
            return cfg ~= nil and cfg.otherGuildSiteAlerts == true
        end,
        set = function(value)
            if not OverlordDB then return end
            OverlordDB.config = OverlordDB.config or {}
            OverlordDB.config.otherGuildSiteAlerts = value == true
        end },
    -- 2.5.0: a chat line for a fight of 50 kills or more in five minutes, anywhere (FrontActivity).
    { kind = "checkbox", var = "Overlord_FightAlerts", label = "FIGHT_ALERTS_LABEL",
        fallback = "Big battle alerts", tooltip = "FIGHT_ALERTS_TOOLTIP",
        default = true,
        get = function()
            local cfg = OverlordDB and OverlordDB.config
            return not (cfg ~= nil and cfg.fightAlerts == false)
        end,
        set = function(value)
            if not OverlordDB then return end
            OverlordDB.config = OverlordDB.config or {}
            OverlordDB.config.fightAlerts = value == true
        end },
    -- A chat line for a PvP group that starts, with a link to sign up (GroupFinder:AnnounceNew).
    { kind = "checkbox", var = "Overlord_GroupAlerts", label = "GROUP_ALERTS_LABEL",
        fallback = "PvP group alerts", tooltip = "GROUP_ALERTS_TOOLTIP",
        default = true,
        get = function()
            local cfg = OverlordDB and OverlordDB.config
            return not (cfg ~= nil and cfg.groupAlerts == false)
        end,
        set = function(value)
            if not OverlordDB then return end
            OverlordDB.config = OverlordDB.config or {}
            OverlordDB.config.groupAlerts = value == true
        end },

    -- An ally who wants our layer to reach a capture is invited without a click (CallAnswer:HelpsLayers).
    { kind = "checkbox", var = "Overlord_JoinLayers", label = "JOIN_LAYERS_LABEL",
        fallback = "Lend my layer", tooltip = "JOIN_LAYERS_TOOLTIP",
        default = true,
        get = function()
            local cfg = OverlordDB and OverlordDB.config
            return not (cfg ~= nil and cfg.joinLayers == false)
        end,
        set = function(value)
            if not OverlordDB then return end
            OverlordDB.config = OverlordDB.config or {}
            OverlordDB.config.joinLayers = value == true
        end },
    -- The same into the raid we lead or assist in (CallAnswer:HostsRaid).
    { kind = "checkbox", var = "Overlord_JoinRaid", label = "JOIN_RAID_LABEL",
        fallback = "Open my raid to layer requests", tooltip = "JOIN_RAID_TOOLTIP",
        default = false,
        get = function()
            local cfg = OverlordDB and OverlordDB.config
            return cfg ~= nil and cfg.joinRaid == true
        end,
        set = function(value)
            if not OverlordDB then return end
            OverlordDB.config = OverlordDB.config or {}
            OverlordDB.config.joinRaid = value == true
        end },

    -- 2.5.0: the author's logo and the top ranks in front of what such a player says (RankProof).
    { kind = "checkbox", var = "Overlord_ChatBadges", label = "CHAT_BADGES_LABEL",
        fallback = "Rank badges in chat", tooltip = "CHAT_BADGES_TOOLTIP",
        default = true,
        get = function()
            local cfg = OverlordDB and OverlordDB.config
            return not (cfg ~= nil and cfg.chatBadges == false)
        end,
        set = function(value)
            if not OverlordDB then return end
            OverlordDB.config = OverlordDB.config or {}
            OverlordDB.config.chatBadges = value == true
        end },

    { kind = "header", label = "SETTINGS_SECTION_MAP", fallback = "Map and minimap" },
    { kind = "dropdown", var = SP.WorldMapModeVariableName, label = "MAP_WORLD_OVERLAYS_LABEL",
        fallback = "Overlord on the world map", tooltip = "MAP_MODE_TOOLTIP",
        default = "compact", get = getWorldMapMode, set = setWorldMapMode,
        choices = { { "full", "MAP_MODE_FULL", "Full" }, { "compact", "MAP_MODE_COMPACT", "Compact" },
            { "circles", "MAP_MODE_CIRCLES", "Circles only" }, { "hidden", "MAP_MODE_HIDDEN", "Hidden" } } },
    { kind = "checkbox", var = SP.ShowMapModeButtonVariableName, label = "MAP_BUTTON_LABEL",
        fallback = "Overlord button on the world map", tooltip = "MAP_BUTTON_TOOLTIP",
        default = true, get = getShowMapModeButton, set = setShowMapModeButton },
    { kind = "slider", var = SP.MapOverlayOpacityVariableName, label = "MAP_OVERLAY_OPACITY_LABEL",
        fallback = "Map capture opacity", tooltip = "MAP_OVERLAY_OPACITY_TOOLTIP",
        default = DEFAULT_MAP_OVERLAY_OPACITY, get = getMapOverlayOpacity, set = setMapOverlayOpacity,
        min = MAP_OVERLAY_OPACITY_MIN, max = MAP_OVERLAY_OPACITY_MAX, step = MAP_OVERLAY_OPACITY_STEP,
        format = formatMapOverlayOpacityLabel },
    { kind = "slider", var = SP.MapIconOpacityVariableName, label = "MAP_ICON_OPACITY_LABEL",
        fallback = "Map icon opacity", tooltip = "MAP_ICON_OPACITY_TOOLTIP",
        default = DEFAULT_MAP_ICON_OPACITY, get = getMapIconOpacity, set = setMapIconOpacity,
        min = 0, max = MAP_OVERLAY_OPACITY_MAX, step = MAP_OVERLAY_OPACITY_STEP,
        format = formatMapIconOpacityLabel },
    { kind = "slider", var = SP.MapIconScaleVariableName, label = "MAP_ICON_SCALE_LABEL",
        fallback = "Map icon size", tooltip = "MAP_ICON_SCALE_TOOLTIP",
        default = 1, get = getMapIconScale, set = setMapIconScale,
        min = 0.5, max = 1.5, step = 0.1,
        format = function(v) return string.format("%d%%", math.floor((tonumber(v) or 1) * 100 + 0.5)) end },
    { kind = "slider", var = SP.MapPathOpacityVariableName, label = "MAP_PATH_OPACITY_LABEL",
        fallback = "Map path opacity", tooltip = "MAP_PATH_OPACITY_TOOLTIP",
        default = DEFAULT_MAP_PATH_OPACITY, get = getMapPathOpacity, set = setMapPathOpacity,
        min = MAP_PATH_OPACITY_MIN, max = MAP_PATH_OPACITY_MAX, step = MAP_PATH_OPACITY_STEP,
        format = formatMapPathOpacityLabel },
    { kind = "checkbox", var = SP.AutoWaypointVariableName, label = "AUTO_WAYPOINT_LABEL",
        fallback = "Auto-pin next objective", tooltip = "AUTO_WAYPOINT_TOOLTIP",
        default = DEFAULT_AUTO_WAYPOINT, get = getAutoWaypoint, set = setAutoWaypoint },
    { kind = "slider", var = SP.MinimapOverlayOpacityVariableName, label = "MINIMAP_OVERLAY_OPACITY_LABEL",
        fallback = "Minimap capture opacity", tooltip = "MINIMAP_OVERLAY_OPACITY_TOOLTIP",
        default = DEFAULT_MINIMAP_OVERLAY_OPACITY, get = getMinimapOverlayOpacity,
        set = setMinimapOverlayOpacity, min = MAP_OVERLAY_OPACITY_MIN, max = MAP_OVERLAY_OPACITY_MAX,
        step = MAP_OVERLAY_OPACITY_STEP, format = formatMapOverlayOpacityLabel },
    { kind = "checkbox", var = SP.ShowMinimapCaptureZonesVariableName, label = "MINIMAP_CAPTURE_ZONES_LABEL",
        fallback = "Minimap icons", tooltip = "MINIMAP_CAPTURE_ZONES_TOOLTIP",
        default = DEFAULT_SHOW_MINIMAP_CAPTURE_ZONES, get = getShowMinimapCaptureZones,
        set = setShowMinimapCaptureZones },
    { kind = "checkbox", var = SP.ShowMinimapButtonVariableName, label = "MINIMAP_BUTTON_LABEL",
        fallback = "Minimap button", tooltip = "MINIMAP_BUTTON_TOOLTIP",
        default = DEFAULT_SHOW_MINIMAP_BUTTON, get = getShowMinimapButton, set = setShowMinimapButton },

    { kind = "header", label = "SETTINGS_SECTION_HUD", fallback = "On-screen panels" },
    { kind = "checkbox", var = SP.ShowFloatingObjectiveVariableName, label = "FLOATING_OBJECTIVE_LABEL",
        fallback = "Floating next objective", tooltip = "FLOATING_OBJECTIVE_TOOLTIP", default = false,
        get = SP.GetShowFloatingObjective, set = SP.SetShowFloatingObjective },
    -- Corner widget (CornerWidget.lua): guild table and Recent activity on hover, off by default.
    { kind = "checkbox", var = "Overlord_CornerWidget", label = "CORNER_WIDGET_LABEL",
        fallback = "Corner widget", tooltip = "CORNER_WIDGET_TOOLTIP",
        default = false,
        get = function()
            local cfg = OverlordDB and OverlordDB.config
            return cfg ~= nil and cfg.showCornerWidget == true
        end,
        set = function(value)
            if not OverlordDB then return end
            OverlordDB.config = OverlordDB.config or {}
            OverlordDB.config.showCornerWidget = value == true
            if Overlord.CornerWidget and Overlord.CornerWidget.Refresh then
                pcall(Overlord.CornerWidget.Refresh, Overlord.CornerWidget)
            end
        end },
    -- 2.5.0: the "+N platinum" text rising over the character (Ressources ShowFloatingGold), off by default.
    { kind = "checkbox", var = "Overlord_PlatinumText", label = "PLATINUM_TEXT_LABEL",
        fallback = "Floating platinum gains", tooltip = "PLATINUM_TEXT_TOOLTIP",
        default = false,
        get = function()
            local cfg = OverlordDB and OverlordDB.config
            return cfg ~= nil and cfg.platinumText == true
        end,
        set = function(value)
            if not OverlordDB then return end
            OverlordDB.config = OverlordDB.config or {}
            OverlordDB.config.platinumText = value == true
        end },
}

local function choiceOptions(choices)
    return function()
        local container = Settings.CreateControlTextContainer()
        for _, choice in ipairs(choices) do container:Add(choice[1], Lx(choice[2], choice[3])) end
        return container:GetData()
    end
end

local function addRow(category, layout, row)
    local label = Lx(row.label, row.fallback)
    local tooltip = row.tooltip and Lx(row.tooltip, "") or ""
    if row.kind == "header" then
        if layout and layout.AddInitializer and CreateSettingsListSectionHeaderInitializer then
            layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(label))
        end
        return
    end
    if row.kind == "button" then
        if layout and layout.AddInitializer and CreateSettingsButtonInitializer then
            -- No search tags: Blizzard writes a button's tags from our call, the Options search
            -- reads every tag, and the rest of that search then runs in our name, up to the
            -- Discord button's protected IsUserOAuthed (ADDON_ACTION_FORBIDDEN on 1.60.1).
            -- Setting rows get theirs from Blizzard's secure path.
            layout:AddInitializer(CreateSettingsButtonInitializer(
                label, Lx(row.button, row.buttonFallback), row.click, tooltip, false))
        end
        return
    end
    local set = row.set
    local setting = Settings.RegisterProxySetting(category, row.var, type(row.default), label,
        row.default, row.get, function(value)
            if settingsNotifying then return end
            set(value)
            if Overlord.ToolsUI then Overlord.ToolsUI:Refresh() end
        end)
    if row.kind == "checkbox" and Settings.CreateCheckbox then
        Settings.CreateCheckbox(category, setting, tooltip)
    elseif row.kind == "slider" and Settings.CreateSlider then
        Settings.CreateSlider(category, setting,
            sliderOptions(row.min, row.max, row.step, row.format), tooltip)
    elseif row.kind == "dropdown" and Settings.CreateDropdown and Settings.CreateControlTextContainer then
        Settings.CreateDropdown(category, setting, row.options or choiceOptions(row.choices), tooltip)
    end
end

-- Pushes current values into the Settings controls (e.g. after /ov guildkills off).
function SP:RefreshControls()
    if not Settings or not self._registered then return end
    for _, row in ipairs(ROWS) do
        if row.var and row.get then notifySettingsAPI(row.var, row.get()) end
    end
end

-- A choice made outside the options (the Tools flap): same setting, the options follow.
function SP:SetOption(var, value)
    for _, row in ipairs(ROWS) do
        if row.var == var and row.set then
            row.set(value)
            notifySettingsAPI(var, row.get())
            if Overlord.ToolsUI then Overlord.ToolsUI:Refresh() end
            return
        end
    end
end

function SP:GetOption(var)
    for _, row in ipairs(ROWS) do
        if row.var == var and row.get then return row.get() end
    end
end

function SP:Register()
    if self._registered then return end
    if not Settings or not Settings.RegisterVerticalLayoutCategory or not Settings.RegisterProxySetting then
        return
    end
    securecall(function()
        local category, layout = Settings.RegisterVerticalLayoutCategory("Overlord")
        for _, row in ipairs(ROWS) do
            -- One unsupported control (older client API) must not hide the others.
            pcall(addRow, category, layout, row)
        end
        Settings.RegisterAddOnCategory(category)
        SP._category = category
        SP._registered = true
    end)
    -- The main panel's Options button lights up while this page is open.
    local panel = _G.SettingsPanel
    if SP._registered and panel and panel.HookScript and not SP._panelHooked then
        SP._panelHooked = true
        panel:HookScript("OnShow", scheduleActionGridActiveRefresh)
        panel:HookScript("OnHide", scheduleActionGridActiveRefresh)
        -- Overlord logo left of the page title. Blizzard rewrites the title on
        -- every category change, so only our page carries the inline icon.
        -- 2.0: no hooksecurefunc on the panel's methods any more. On this client a
        -- method of a Blizzard object wrapped by an addon can start raising "attempt
        -- to call a nil value" in Blizzard's own caller until the game is relaunched
        -- (seen on the world map, 2026-10-11 and 12). A frame of ours, alive only
        -- while the options window is open, puts the logo back when our page is the
        -- one displayed: one comparison every tenth of a second, nothing otherwise.
        local function addLogo()
            if not SP:IsOpen() then return end
            local list = (panel.GetSettingsList and panel:GetSettingsList())
                or (panel.Container and panel.Container.SettingsList)
            local title = list and list.Header and list.Header.Title
            if not (title and title.SetText and title.GetText) then return end
            -- Only the title Blizzard wrote for our page (the category's name) gets the
            -- logo. Any other text is left alone: a search keeps our page as the
            -- current category while the header reads "Search Results".
            if title:GetText() == "Overlord" then title:SetText(SETTINGS_TITLE_LOGO .. " Overlord") end
        end
        local watcher = CreateFrame and CreateFrame("Frame")
        if watcher then
            local wait = 0
            watcher:Hide()
            watcher:SetScript("OnUpdate", function(_, elapsed)
                wait = wait + (elapsed or 0)
                if wait < 0.1 then return end
                wait = 0
                pcall(addLogo)
            end)
            panel:HookScript("OnShow", function() watcher:Show() end)
            panel:HookScript("OnHide", function() watcher:Hide() end)
            if panel.IsShown and panel:IsShown() then watcher:Show() end
            SP._titleWatcher = watcher
        end
    end
end

function SP:SyncUiScaleWithSettingsAPI()
    if not Settings then return end
    local v = Overlord.UI and Overlord.UI.GetEffectiveUiScale and Overlord.UI:GetEffectiveUiScale()
    if not v then return end
    notifySettingsAPI(self.UiScaleVariableName, clampScale(v))
end

function SP:IsOpen()
    local panel = _G.SettingsPanel
    if not panel or not panel.IsShown or not panel:IsShown() then return false end
    local category = self._category
    if category and panel.GetCurrentCategory then
        local ok, current = pcall(panel.GetCurrentCategory, panel)
        if ok and current ~= nil then return current == category end
    end
    return true
end

function Overlord.SettingsPanel:Close()
    local panel = _G.SettingsPanel
    if not panel or not panel.IsShown or not panel:IsShown() then
        return false
    end
    -- 2.9.1 : HideUIPanel est bloque en combat (« action bloquee par un addon ») : on ne tente rien.
    if InCombatLockdown and InCombatLockdown() then return false end
    -- panel.Close() appelle ExitWithCommit -> ToggleGameMenu -> SpellStopCasting() (protégé hors code sécurisé).
    if HideUIPanel then
        HideUIPanel(panel)
    elseif panel.Hide then
        panel:Hide()
    else
        return false
    end
    local gameMenu = _G.GameMenuFrame
    if gameMenu and gameMenu.IsShown and gameMenu:IsShown() and HideUIPanel then
        HideUIPanel(gameMenu)
    end
    return not panel:IsShown()
end

function Overlord.SettingsPanel:Toggle()
    if self:IsOpen() then
        return self:Close()
    end
    return self:Open()
end

function Overlord.SettingsPanel:Open()
    if not Settings or not Settings.OpenToCategory then
        if Overlord.PrintNotification then
            Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. ((L and L.SETTINGS_OPEN_UNAVAILABLE) or "Options unavailable."))
        end
        return false
    end
    if not self._registered then
        pcall(function() self:Register() end)
    end
    local category = self._category
    if not category or not category.GetID then
        if Overlord.PrintNotification then
            Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. ((L and L.SETTINGS_OPEN_UNAVAILABLE) or "Options unavailable."))
        end
        return false
    end
    local ok = pcall(Settings.OpenToCategory, category:GetID())
    return ok == true
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["SettingsPanel.lua"] = function() return { UI_SCALE_MIN = UI_SCALE_MIN, UI_SCALE_MAX = UI_SCALE_MAX, UI_SCALE_STEP = UI_SCALE_STEP, DEFAULT_SCALE = DEFAULT_SCALE, NOTIF_CHAT_MIN = NOTIF_CHAT_MIN, DEFAULT_NOTIF_CHAT = DEFAULT_NOTIF_CHAT, MAP_OVERLAY_OPACITY_MIN = MAP_OVERLAY_OPACITY_MIN, MAP_OVERLAY_OPACITY_MAX = MAP_OVERLAY_OPACITY_MAX, MAP_OVERLAY_OPACITY_STEP = MAP_OVERLAY_OPACITY_STEP, DEFAULT_MAP_OVERLAY_OPACITY = DEFAULT_MAP_OVERLAY_OPACITY, DEFAULT_MINIMAP_OVERLAY_OPACITY = DEFAULT_MINIMAP_OVERLAY_OPACITY, MAP_PATH_OPACITY_MIN = MAP_PATH_OPACITY_MIN, MAP_PATH_OPACITY_MAX = MAP_PATH_OPACITY_MAX, MAP_PATH_OPACITY_STEP = MAP_PATH_OPACITY_STEP, DEFAULT_MAP_PATH_OPACITY = DEFAULT_MAP_PATH_OPACITY, DEFAULT_AUTO_WAYPOINT = DEFAULT_AUTO_WAYPOINT, DEFAULT_SHOW_MINIMAP_BUTTON = DEFAULT_SHOW_MINIMAP_BUTTON, DEFAULT_SHOW_MINIMAP_CAPTURE_ZONES = DEFAULT_SHOW_MINIMAP_CAPTURE_ZONES, DEFAULT_SOUND_ENABLED = DEFAULT_SOUND_ENABLED, DEFAULT_MAP_ICON_OPACITY = DEFAULT_MAP_ICON_OPACITY, settingsSuppressSideEffects = settingsSuppressSideEffects, minimapOpacityRefreshPending = minimapOpacityRefreshPending, mapOpacityRefreshPending = mapOpacityRefreshPending, mapOpacityContentOnly = mapOpacityContentOnly, settingsNotifying = settingsNotifying, SP = SP, CHAT_TAB_NAME = CHAT_TAB_NAME, SETTINGS_TITLE_LOGO = SETTINGS_TITLE_LOGO, ROWS = ROWS } end
