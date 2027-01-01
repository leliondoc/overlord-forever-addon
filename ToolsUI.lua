-- ToolsUI.lua: the Tools flap of the main panel (Overlord Forever, 2.11.0).
--
-- What an ally can do for the faction, the guild and other players, in one place: the war horns,
-- the call for help, the answer to the horns, the General, the PvP groups, the War Room, the recap of our battles and
-- the layers, then the choices of the options that go with them (the same settings, kept in step).
-- A flap like the one of the next objective (Popups.lua), hung on its left, or on the panel itself when that one
-- is folded: as wide as the panel, the same title ribbon, a tab with its cross or its arrow, open
-- until the player folds it. A child of the main panel: it moves, scales, hides and stops with it.
-- The recap of the battles hangs on it in turn (BattleReportUI.lua).

Overlord = Overlord or {}
local L = Overlord.L or {}
local UI = Overlord.ToolsUI or {}
Overlord.ToolsUI = UI

local K = {
    W = 340, SIDE = 18, SPINE = 1, TAB_W = 20, TAB_H = 52, TAB_LOW = -62,
    -- (Same height as the ribbon of the next objective: the two titles make one band.)
    TITLE_Y = -18, TITLE_SIDE = 22,
    TOP = 106, HEAD = 20, FOOT = 13, GAP = 2, ROW_H = 26, ROW_H_MAX = 44, CHOICE_H = 18, CHOICE_H_MAX = 24,
    ICON = 22, ICON_X = 11, TEXT_X = 44, CHECK = 22,
    EMBLEM_W = 206, EMBLEM_H = 73, SOCKET = 34,
    SLACK = 24, -- (a flap may hide this much of its neighbour before it counts as having no room)
}
UI.LAYOUT = K
UI.EMBLEM = "Interface\\Icons\\INV_Misc_Wrench_01"   -- also on the button of the panel (UI.lua)
local GOLD, WHITE, MUTED = { 0.85, 0.68, 0.20 }, { 0.92, 0.92, 0.92 }, { 0.72, 0.69, 0.62 }
-- The painted buttons of the game's neighbourhoods: Elwynn for the Alliance, Durotar for the Horde.
local LAND = { Alliance = "elwynn", Horde = "durotar" }
local COVER, COVER_LIT = "housing-showcase-list-item-default-", "housing-showcase-list-item-highlight-"
local RIBBON = {
    Alliance = { "UI-Frame-Alliance-TitleLeft", "UI-Frame-Alliance-TitleRight", "_UI-Frame-Alliance-TitleMiddle" },
    Horde = { "UI-Frame-Horde-TitleLeft", "UI-Frame-Horde-TitleRight", "_UI-Frame-Horde-TitleMiddle" },
}
local frame, tab, ticker, warLive

local function T(key, fallback) return L[key] or fallback end

local function Main()
    return Overlord.UI and Overlord.UI.GetMainFrame and Overlord.UI:GetMainFrame()
end

local function Side() return Overlord.PlayerFaction == "Horde" and "Horde" or "Alliance" end

local function Text(parent, font, color)
    local fs = parent:CreateFontString(nil, "OVERLAY", font)
    fs:SetTextColor(color[1], color[2], color[3])
    fs:SetShadowOffset(1, -1)
    return fs
end

-- An atlas the client may not have never raises an error: the piece is left out.
local function Atlas(tex, name, useSize)
    if not tex.SetAtlas or not pcall(tex.SetAtlas, tex, name, useSize == true) then
        tex:Hide()
        return false
    end
    return true
end

-- ============================================================
-- Rows
-- ============================================================

-- Lit under the mouse, darker while pressed. (Set first: a tooltip hooks over it.)
local function Follow(row, cover)
    row:SetScript("OnMouseDown", function() cover:SetVertexColor(0.65, 0.65, 0.65) end)
    row:SetScript("OnMouseUp", function() cover:SetVertexColor(1, 1, 1) end)
    row:SetScript("OnEnter", function(self) self.hover = true self:SetActive(self.active) end)
    local function Leave(self)
        self.hover = false
        self:SetActive(self.active)
        cover:SetVertexColor(1, 1, 1)
    end
    row:SetScript("OnHide", Leave)
    row:SetScript("OnLeave", function(self)
        Leave(self)
        if GameTooltip then GameTooltip:Hide() end
    end)
end

-- One tool: a painted button, a framed icon, a name, a line under it.
-- What Button.lua paints on the horn's and the General's: icon, status (right end), SetActive.
local function CreateRow(parent, icon, name, line)
    local row = CreateFrame("Button", nil, parent)
    local land = LAND[Side()]
    local cover = row:CreateTexture(nil, "BACKGROUND")
    cover:SetAllPoints()
    Atlas(cover, COVER .. land)
    local lit = row:CreateTexture(nil, "BORDER")
    lit:SetAllPoints()
    Atlas(lit, COVER_LIT .. land)
    lit:Hide()
    row.lit = lit

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(K.ICON, K.ICON)
    row.icon:SetPoint("LEFT", row, "LEFT", K.ICON_X, 0)
    row.icon:SetTexture(icon)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local ring = row:CreateTexture(nil, "OVERLAY")
    ring:SetSize(K.ICON + 8, K.ICON + 8)
    ring:SetPoint("CENTER", row.icon, "CENTER", 0, 0)
    Atlas(ring, "ui-achievement-iconframe")

    local width = K.W - 2 * K.SIDE - K.TEXT_X
    row.label = Text(row, "GameFontNormal", GOLD)
    row.label:SetPoint("BOTTOMLEFT", row, "LEFT", K.TEXT_X, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row.label:SetWidth(width - 60)
    row.label:SetText(name)
    row.line = Text(row, "GameFontHighlightSmall", MUTED)
    row.line:SetPoint("TOPLEFT", row, "LEFT", K.TEXT_X, -1)
    row.line:SetJustifyH("LEFT")
    row.line:SetWordWrap(false)
    row.line:SetWidth(width - 12)
    row.line:SetText(line)
    row.status = Text(row, "GameFontNormalSmall", WHITE)
    row.status:SetPoint("BOTTOMRIGHT", row, "RIGHT", -14, 0)

    function row:SetActive(active)
        self.active = active and true or false
        self.lit:SetShown(self.active or self.hover == true)
    end
    Follow(row, cover)
    return row
end

-- The tooltip of a tool: on the outer side of the flap, clear of the panels.
-- extra(palette): more lines, read at each show.
local function SetTip(row, title, body, extra)
    row:HookScript("OnEnter", function(self)
        if not GameTooltip then return end
        local t = Overlord.UI.TooltipPalette()
        GameTooltip:SetOwner(self, UI.onRight and "ANCHOR_RIGHT" or "ANCHOR_LEFT")
        GameTooltip:AddLine(title, t.HL[1], t.HL[2], t.HL[3])
        if body then GameTooltip:AddLine(body, t.BODY[1], t.BODY[2], t.BODY[3], true) end
        if extra then extra(t) end
        GameTooltip:Show()
    end)
end

-- A choice of the options: a box and its name, on one line.
local function CreateChoice(parent, var, name, title, body, extra)
    local row = CreateFrame("Button", nil, parent)
    row.choice = true
    local box = row:CreateTexture(nil, "ARTWORK")
    box:SetSize(K.CHECK, K.CHECK)
    box:SetPoint("CENTER", row, "LEFT", K.ICON_X + K.ICON / 2, 0)
    box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    row.check = row:CreateTexture(nil, "OVERLAY")
    row.check:SetAllPoints(box)
    row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    row.label = Text(row, "GameFontHighlight", WHITE)
    row.label:SetPoint("LEFT", row, "LEFT", K.TEXT_X, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row.label:SetWidth(K.W - 2 * K.SIDE - K.TEXT_X - 8)
    row.label:SetText(name)
    function row:SetActive()
        local c = self.hover and not self.off and GOLD or WHITE
        self.label:SetTextColor(c[1], c[2], c[3])
    end
    Follow(row, box)
    SetTip(row, title, body, extra)
    row:SetScript("OnClick", function(self)
        if self.off or not Overlord.SettingsPanel then return end
        Overlord.SettingsPanel:SetOption(var, not self.checked)
        if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        end
    end)
    function row.Paint(off)
        row.checked = Overlord.SettingsPanel ~= nil and Overlord.SettingsPanel:GetOption(var) == true
        row.off = off == true
        row.check:SetShown(row.checked)
        row:SetAlpha(row.off and 0.5 or 1)
    end
    return row
end

-- The captures against us, under the War Room's description.
local CAPTURES = 5
local function TipWar(t)
    local WR = Overlord.WarRoom
    local list = WR and WR.AgainstUs and WR:AgainstUs() or {}
    if list[1] then GameTooltip:AddLine(" ") end
    for i = 1, math.min(#list, CAPTURES) do
        local row = list[i]
        GameTooltip:AddDoubleLine(row.frontLabel and row.name .. " (" .. row.frontLabel .. ")" or row.name,
            row.left and WR.Clock(row.left) or string.format("%d%%", row.pct or 0),
            t.BODY[1], t.BODY[2], t.BODY[3], t.HL[1], t.HL[2], t.HL[3])
    end
    if #list > CAPTURES then GameTooltip:AddLine("+" .. (#list - CAPTURES), t.MUTED[1], t.MUTED[2], t.MUTED[3]) end
end

-- The five Nemesis of the moment, the enemies the player marks, and why none may show.
local function TipNemesis(t)
    local MW = Overlord.MostWanted
    if not MW then return end
    if MW.list[1] then GameTooltip:AddLine(" ") end
    for i, entry in ipairs(MW.list) do
        GameTooltip:AddDoubleLine(i .. ". " .. (entry.name:match("^(.-)%-") or entry.name), entry.kills .. " " .. T("WR_HK_SHORT", "HK"),
            t.BODY[1], t.BODY[2], t.BODY[3], t.MUTED[1], t.MUTED[2], t.MUTED[3])
    end
    GameTooltip:AddLine(" ")
    local names = MW:MarkNames()
    if names[1] then
        GameTooltip:AddLine(string.format(T("MW_MARKS_LIST", "Your marks: %s"), table.concat(names, ", ")),
            t.BODY[1], t.BODY[2], t.BODY[3], true)
    end
    GameTooltip:AddLine(T("MW_MARK_TIP", ""), t.MUTED[1], t.MUTED[2], t.MUTED[3], true)
    if GetCVar and GetCVar("nameplateShowEnemies") == "0" then
        GameTooltip:AddLine(T("MW_PLATES_OFF", ""), 1, 0.5, 0.15, true)
    end
end

-- What the others would read of our call for help, and when the next one may leave.
local function TipHelp(t)
    local HC = Overlord.HelpCall
    if not HC then return end
    local left, facts = HC:Left(), HC:Facts()
    if facts then GameTooltip:AddLine(facts, t.HL[1], t.HL[2], t.HL[3]) end
    GameTooltip:AddLine(left > 0 and string.format(L.FACTION_CALL_TOOLTIP_CD, Overlord.WarRoom.Clock(math.ceil(left)))
        or T("TOOLS_HELP_LIMIT", ""), t.MUTED[1], t.MUTED[2], t.MUTED[3], true)
end

-- ============================================================
-- The flap and its tab
-- ============================================================

-- The name on the player's faction ribbon, and above it the flap's own emblem (a wrench for this
-- one), set in the game's gilded filigree over the top edge.
local function BuildTitle(f, name, icon)
    local kit = RIBBON[Side()]
    local left = f:CreateTexture(nil, "ARTWORK", nil, 1)
    left:SetPoint("TOPLEFT", f, "TOPLEFT", K.TITLE_SIDE, K.TITLE_Y)
    local right = f:CreateTexture(nil, "ARTWORK", nil, 1)
    right:SetPoint("TOPRIGHT", f, "TOPRIGHT", -K.TITLE_SIDE, K.TITLE_Y)
    local middle = f:CreateTexture(nil, "ARTWORK", nil, 0)
    middle:SetHorizTile(true)
    middle:SetPoint("TOPLEFT", left, "TOPRIGHT", -60, 0)
    middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT", 60, 0)
    Atlas(left, kit[1], true)
    Atlas(right, kit[2], true)
    Atlas(middle, kit[3], true)
    local title = Text(f, "GameFontNormalLarge", GOLD)
    title:SetPoint("TOP", middle, "TOP", 0, 0)
    title:SetPoint("BOTTOM", middle, "BOTTOM", 0, 0)
    title:SetPoint("LEFT", f, "LEFT", K.TITLE_SIDE, 0)
    title:SetPoint("RIGHT", f, "RIGHT", -K.TITLE_SIDE, 0)
    title:SetJustifyH("CENTER")
    title:SetJustifyV("MIDDLE")
    title:SetText(name)

    local emblem = CreateFrame("Frame", nil, f)
    emblem:SetSize(K.EMBLEM_W, K.EMBLEM_H)
    emblem:SetPoint("CENTER", f, "TOP", 0, 5)
    local filigree = emblem:CreateTexture(nil, "ARTWORK", nil, 1)
    filigree:SetAllPoints()
    Atlas(filigree, "evergreen-toast-celebration-topfiligree")
    local tool = emblem:CreateTexture(nil, "ARTWORK", nil, 2)
    tool:SetSize(K.SOCKET, K.SOCKET)
    tool:SetPoint("CENTER", emblem, "CENTER", 0, 0)
    tool:SetTexture(icon)
    tool:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local mask = emblem:CreateMaskTexture()
    mask:SetAllPoints(tool)
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    tool:AddMaskTexture(mask)
end
UI.BuildTitle = BuildTitle

-- Shown when a flap comes over another one for lack of room: the wood lets what is under through.
function UI.BuildUnder(f)
    local under = CreateFrame("Frame", nil, f)
    under:SetPoint("TOPLEFT", 6, -6)
    under:SetPoint("BOTTOMRIGHT", -6, 6)
    under:SetFrameLevel(f:GetFrameLevel() - 1)
    local solid = under:CreateTexture(nil, "BACKGROUND")
    solid:SetAllPoints()
    solid:SetColorTexture(0.03, 0.025, 0.02, 1)
    under:Hide()
    return under
end

local function Heading(f, text)
    local fs = Text(f, "GameFontNormal", GOLD)
    fs:SetJustifyH("CENTER")
    fs:SetText(text)
    return fs
end

function UI:CreateFrame()
    local main = Main()
    if frame or not CreateFrame or not main then return frame end
    local f = CreateFrame("Frame", "OverlordToolsFrame", main, "BackdropTemplate")
    f:Hide()
    f:SetWidth(K.W)
    f:SetFrameLevel(main:GetFrameLevel() + 30)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    Overlord.UI.ApplyWoodDialogBackdrop(f)
    f.under = UI.BuildUnder(f)
    BuildTitle(f, T("TOOLS_BUTTON", "Tools"), UI.EMBLEM)

    f.hornBtn = CreateRow(f, "Interface\\Icons\\INV_Misc_Horn_01",
        L.FACTION_CALL_BUTTON or "Call to arms", T("TOOLS_HORN_DESC", ""))
    -- A call for help to the allies of the zone (HelpCall.lua).
    f.helpBtn = CreateRow(f, "Interface\\Icons\\Ability_Hunter_BeastCall", T("TOOLS_HELP", "Call for help"), T("TOOLS_HELP_DESC", ""))
    SetTip(f.helpBtn, T("TOOLS_HELP", "Call for help"), T("TOOLS_HELP_TIP", nil), TipHelp)
    f.helpBtn:SetScript("OnClick", function() if Overlord.HelpCall then Overlord.HelpCall:Call() end end)
    -- The last horn heard, for ten minutes: its line of chat scrolls away.
    f.answerBtn = CreateRow(f, "Interface\\Icons\\Spell_Holy_Crusade", T("TOOLS_ANSWER", "Answer the call"), "")
    SetTip(f.answerBtn, T("TOOLS_ANSWER", "Answer the call"), T("TOOLS_ANSWER_TIP", nil))
    f.answerBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f.answerBtn:SetScript("OnClick", function(_, button)
        local CA = Overlord.CallAnswer
        if not CA then return end
        local call = CA:OpenHorn()
        if button == "RightButton" then CA:Join(call) else CA:Coming(call) end
    end)
    f.generalBtn = CreateRow(f, "Interface\\Icons\\Ability_Warrior_RallyingCry",
        L.GENERAL_BUTTON or "Command", T("TOOLS_GENERAL_DESC", ""))
    if Overlord.Button then Overlord.Button:AttachToolRows(f.hornBtn, f.generalBtn) end
    -- PvP groups; the name carries the sign-ups waiting for the leader (GroupFinderUI:UpdateGridBadge).
    f.groupsBtn = CreateRow(f, "Interface\\Icons\\INV_Misc_GroupNeedMore",
        T("GF_BUTTON", "PvP Groups"), T("TOOLS_GROUPS_DESC", ""))
    SetTip(f.groupsBtn, T("GF_BUTTON_TOOLTIP", "PvP group finder"))
    f.groupsBtn:SetScript("OnClick", function()
        if Overlord.GroupFinderUI then Overlord.GroupFinderUI:Toggle() end
    end)
    Overlord.UI.groupFinderBtn = f.groupsBtn
    f.warRoomBtn = CreateRow(f, "Interface\\Icons\\INV_Misc_Map02",
        T("WR_BUTTON_LABEL", "War Room"), T("TOOLS_WARROOM_DESC", ""))
    SetTip(f.warRoomBtn, T("WR_BUTTON_LABEL", "War Room"), T("WR_BUTTON_TIP", nil), TipWar)
    f.warRoomBtn:SetScript("OnClick", function()
        if Overlord.WarRoom then Overlord.WarRoom:Toggle("warroom") end
    end)
    -- The campaign mode of the world map (MapStaff.lua): off until it is pressed.
    f.mapBtn = CreateRow(f, "Interface\\Icons\\INV_Misc_Map_01",
        T("TOOLS_MAP", "Campaign mode on the map"), T("TOOLS_MAP_DESC", ""))
    SetTip(f.mapBtn, T("TOOLS_MAP", "Campaign mode on the map"), T("TOOLS_MAP_TIP", nil))
    f.mapBtn:SetScript("OnClick", function()
        local MM = Overlord.MapMarkers
        if not MM or not MM.SetCampaignMapOn then return end
        MM:SetCampaignMapOn(not MM:IsCampaignMapOn())
        if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        end
    end)
    -- The road of the fronts to the enemy capital (CampaignUI.lua).
    f.campaignBtn = CreateRow(f, "Interface\\Icons\\INV_BannerPVP_01",
        T("CAMPAIGN_UI_BUTTON", "Campaign"), T("CAMPAIGN_UI_DESC", ""))
    SetTip(f.campaignBtn, T("CAMPAIGN_UI_BUTTON", "Campaign"), T("CAMPAIGN_UI_TIP", nil))
    f.campaignBtn:SetScript("OnClick", function()
        if Overlord.CampaignUI then Overlord.CampaignUI:Toggle() end
    end)
    -- The recap of our battles (BattleReport.lua); its line names the last one.
    f.battlesBtn = CreateRow(f, "Interface\\Icons\\Ability_DualWield", T("BR_TITLE", "Your battles"), T("BR_DESC", ""))
    SetTip(f.battlesBtn, T("BR_TITLE", "Your battles"), T("BR_ABOUT", nil))
    f.battlesBtn:SetScript("OnClick", function()
        if Overlord.BattleReportUI then Overlord.BattleReportUI:Toggle() end
    end)

    f.layersBtn = CreateRow(f, "Interface\\Icons\\Spell_Arcane_PortalShattrath",
        T("LJ_TITLE", "Layers"), T("TOOLS_LAYERS_DESC", ""))
    SetTip(f.layersBtn, T("LJ_TITLE", "Layers"), T("LJ_CLICK_HINT", nil))
    f.layersBtn:SetScript("OnClick", function()
        if Overlord.LayerJumper then Overlord.LayerJumper:Toggle() end
    end)
    f.lendRow = CreateChoice(f, "Overlord_JoinLayers", T("JOIN_LAYERS_LABEL", "Lend my layer"),
        T("JOIN_LAYERS_LABEL", "Lend my layer"), L.JOIN_LAYERS_TOOLTIP)
    f.raidRow = CreateChoice(f, "Overlord_JoinRaid", T("TOOLS_RAID", "Open my raid"),
        T("JOIN_RAID_LABEL", "Open my raid to layer requests"), L.JOIN_RAID_TOOLTIP)
    f.nemesisRow = CreateChoice(f, "Overlord_MostWantedAlerts", T("MW_ALERTS_LABEL", "Nemesis alerts"),
        T("MW_ALERTS_LABEL", "Nemesis alerts"), L.MW_ALERTS_TOOLTIP, TipNemesis)
    -- (Right click: the enemy the player targets, marked or not any more.)
    f.nemesisRow:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local switch = f.nemesisRow:GetScript("OnClick")
    f.nemesisRow:SetScript("OnClick", function(self, button)
        if button ~= "RightButton" then return switch(self) end
        if Overlord.MostWanted then Overlord.MostWanted:HandleMark() end
        if self.hover then self:GetScript("OnEnter")(self) end
    end)
    f.helpRow = CreateChoice(f, "Overlord_HelpAlerts", T("CALLHELP_ALERTS_LABEL", "Help alerts"),
        T("CALLHELP_ALERTS_LABEL", "Help alerts"), L.CALLHELP_ALERTS_TOOLTIP)
    f.cornerRow = CreateChoice(f, "Overlord_CornerWidget", T("CORNER_WIDGET_LABEL", "Corner widget"),
        T("CORNER_WIDGET_LABEL", "Corner widget"), L.CORNER_WIDGET_TOOLTIP)
    f.tables = {
        { rows = { f.campaignBtn, f.hornBtn, f.helpBtn, f.answerBtn, f.generalBtn, f.groupsBtn, f.warRoomBtn, f.mapBtn, f.battlesBtn } },
        { rows = { f.layersBtn, f.lendRow, f.raidRow } },
        { head = Heading(f, T("TOOLS_SCREEN", "On screen")), rows = { f.nemesisRow, f.helpRow, f.cornerRow } },
    }

    f:SetScript("OnShow", function()
        UI:Refresh()
        UI:RefreshOpen()
        UI:Watch(true)
    end)
    f:SetScript("OnHide", function()
        UI:Watch(false)
        if Overlord.Button then Overlord.Button:Hide() end
    end)
    frame, UI.frame = f, f
    if Overlord.GroupFinderUI and Overlord.GroupFinder then
        Overlord.GroupFinderUI:UpdateGridBadge(#Overlord.GroupFinder.pending)
    end
    return f
end

-- The rows share the height of the panels beside them: the tools first, then their choices, then
-- the space above each block.
function UI:ApplyHeight(height)
    if not frame then return end
    local tools, choices, fixed = 0, 0, K.TOP + K.FOOT
    for _, block in ipairs(frame.tables) do
        if block.head then fixed = fixed + K.HEAD end
        for _, row in ipairs(block.rows) do
            if row.choice then choices = choices + 1 else tools = tools + 1 end
        end
    end
    fixed = fixed + (tools + choices) * K.GAP
    height = math.max(fixed + tools * K.ROW_H + choices * K.CHOICE_H, math.floor((tonumber(height) or 0) + 0.5))
    if frame._height == height then return end
    frame._height = height
    frame:SetHeight(height)
    local toolH = math.min(K.ROW_H_MAX, math.floor((height - fixed - choices * K.CHOICE_H) / tools))
    local choiceH = math.min(K.CHOICE_H_MAX, math.floor((height - fixed - tools * toolH) / choices))
    local spare = math.floor((height - fixed - tools * toolH - choices * choiceH) / (#frame.tables + 1))
    local top = K.TOP
    for _, block in ipairs(frame.tables) do
        top = top + spare
        if block.head then
            top = top + K.HEAD
            block.head:ClearAllPoints()
            block.head:SetPoint("BOTTOM", frame, "TOP", 0, -(top - 4))
        end
        for _, row in ipairs(block.rows) do
            local rowH = row.choice and choiceH or toolH
            row:SetSize(K.W - 2 * K.SIDE, rowH)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", frame, "TOPLEFT", K.SIDE, -top)
            top = top + rowH + K.GAP
        end
    end
end

-- What the player chose: true, false, or nil when never touched.
local function Chosen()
    return OverlordDB and OverlordDB.config and OverlordDB.config.toolsExpanded
end

local function CreateTab()
    local main = Main()
    if tab or not main then return tab end
    tab = Overlord.UI.CreateFlapTab(main, "OverlordToolsToggle", K.TAB_W, K.TAB_H, function() UI:Toggle() end,
        function() return UI:IsShown() and T("TOOLS_COLLAPSE", "Hide the tools") or T("TOOLS_BUTTON", "Tools") end, 80)
    tab:SetClampedToScreen(true)
    UI.tab = tab
    return tab
end

-- The world map with the panel hung on its side (UI.lua UpdatePanelAnchor).
local function BesideMap(main)
    local map = WorldMapFrame
    if not map or not map:IsVisible() then return false end
    local _, anchor = main:GetPoint(1)
    return anchor == map
end

-- Where the flap goes and whether it shows. Against the next objective's flap when that one is
-- open, else against the panel; its tab on the seam between the two, lower when that seam already
-- holds the other one's. On the right of the panel when the left of the screen has no room for it
-- and the right has. With room on neither side, a flap nobody asked for stays folded, and one the
-- player opened takes the place of the next objective's. It never comes over the world map by
-- itself: only its tab or its button opens it there, until the map closes.
function UI:Place()
    local main = Main()
    if not main or not tab then return end
    local side = OverlordFeaturedFrontDialog
    local beyond = side and side:IsShown()
    local anchor = beyond and side or main
    local left, right = anchor:GetLeft() or K.W, main:GetRight() or 0
    local screen = (UIParent:GetWidth() or 0) / math.max(0.1, main:GetScale() or 1)
    local map = BesideMap(main)
    if not map then self.asked = nil end
    local roomLeft = left + K.SLACK >= K.W and (not map or self.asked == true)
    local roomRight = right + K.W <= screen + K.SLACK
    local onRight = roomRight and not (roomLeft and not map)
    self.onRight = onRight
    local open = Chosen() ~= false
    if open and not roomLeft and not roomRight then
        open = self.asked == true or Chosen() == true and not map
    end
    -- (The place of the next objective's flap: same width, same height, over it.)
    local instead = open and not onRight and not roomLeft and beyond and true or false
    if open then self:CreateFrame() end
    tab:ClearAllPoints()
    if onRight then
        tab:SetPoint("CENTER", main, "RIGHT", -K.SPINE, 0)
    else
        tab:SetPoint("CENTER", anchor, "LEFT", K.SPINE, beyond and 0 or K.TAB_LOW)
    end
    tab.Paint(open, onRight and "RIGHT" or "LEFT")
    if frame then
        frame:ClearAllPoints()
        if onRight then
            frame:SetPoint("TOPLEFT", main, "TOPRIGHT", -K.SPINE, 0)
        elseif instead then
            frame:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", 0, 0)
        else
            frame:SetPoint("TOPRIGHT", anchor, "TOPLEFT", K.SPINE, 0)
        end
        frame.under:SetShown(instead)
        self:ApplyHeight(anchor:GetHeight())
        frame:SetShown(open)
        if Overlord.BattleReportUI then
            -- The next flap out: beyond this one, else on the other side of the panel.
            local outer = onRight and right + K.W or instead and left or left - K.W
            local out = onRight and outer + K.W <= screen + K.SLACK
                or not onRight and not map and outer + K.SLACK >= K.W
            Overlord.BattleReportUI:Dock(frame, main, onRight, out, not onRight and roomRight, instead)
        end
    end
    if Overlord.GroupFinderUI then Overlord.GroupFinderUI:OnPanelLayoutChanged() end
end

-- Open under a panel that may itself be hidden. (IsShown: on screen.)
function UI:IsOpen()
    return frame ~= nil and frame:IsShown() and true or false
end

-- The panels at both ends of the row, for a window docked beside them (GroupFinderUI.lua).
function UI:Ends(leftmost, rightmost)
    if not self:IsOpen() then return leftmost, rightmost end
    if self.onRight then rightmost = frame else leftmost = frame end
    if Overlord.BattleReportUI then return Overlord.BattleReportUI:Ends(leftmost, rightmost) end
    return leftmost, rightmost
end

function UI:SetExpanded(expanded, persist)
    if not CreateTab() then return end
    if persist and OverlordDB then
        OverlordDB.config = OverlordDB.config or {}
        OverlordDB.config.toolsExpanded = expanded and true or false
    end
    self:Place()
end

-- With the main panel (UI.lua): the flap as the player left it, open the first time.
function UI:SyncDock()
    if CreateTab() then self:Place() end
end

-- The main panel moved, changed height or size, or the other flap opened or closed (UI.lua,
-- Popups.lua).
function UI:OnPanelLayoutChanged()
    self:Place()
end

-- The rows whose window or flap is open beside this one, lit.
function UI:RefreshOpen()
    if not frame then return end
    local GFUI, BRUI = Overlord.GroupFinderUI, Overlord.BattleReportUI
    frame.groupsBtn:SetActive(GFUI and GFUI.IsShown and GFUI:IsShown())
    frame.battlesBtn:SetActive(BRUI and BRUI:IsShown())
    frame.campaignBtn:SetActive(Overlord.CampaignUI and Overlord.CampaignUI:IsShown())
end

-- The call to answer: whose, until it is over.
local function PaintAnswer()
    if not frame then return end
    local CA = Overlord.CallAnswer
    local call, name, left
    if CA then call, name, left = CA:OpenHorn() end
    local row = frame.answerBtn
    row.icon:SetDesaturated(not call)
    row.icon:SetAlpha(call and 1 or 0.5)
    row.line:SetText(call and string.format(call.comingSent and T("TOOLS_ANSWER_SENT", "%s: you are on your way")
        or T("TOOLS_ANSWER_LIVE", "%s is calling you"), name) or L.CALL_NONE or "")
    row.status:SetText(call and string.format(T("BR_MINUTES", "%d min"), math.ceil(left / 60)) or "")
end

-- Our own call for help: who comes, then the time before the next one.
local helpWaits = false
local function PaintHelp()
    local HC, CA, row = Overlord.HelpCall, Overlord.CallAnswer, frame.helpBtn
    local left, own = HC and HC:Left() or 0, CA and CA:OwnCall("h")
    local line = T("TOOLS_HELP_DESC", "")
    if own and own.names[2] then
        line = string.format(L.CALL_COMING_COUNT, #own.names)
    elseif own and own.names[1] then
        line = string.format(L.CALL_COMING_ONE, own.names[1]:match("^(.-)%-") or own.names[1])
    end
    row.line:SetText(line)
    row.status:SetText(left > 0 and Overlord.WarRoom.Clock(math.ceil(left)) or "")
    local grey = left > 0 and not own
    row.icon:SetDesaturated(grey)
    row.icon:SetAlpha(grey and 0.5 or 1)
    helpWaits = left > 0
end

-- Who answered our own call and is not here yet; the right click invites them (Button.lua).
local function PaintHorn()
    local CA = Overlord.CallAnswer
    local list, open = {}, 0
    if CA then list, open = CA:Arriving() end
    local line = T("TOOLS_HORN_DESC", "")
    if open > 0 then
        line = string.format(T("TOOLS_HORN_COMING", "%d on the way: right-click to invite"), #list)
    elseif list[2] then
        line = string.format(L.CALL_COMING_COUNT, #list)
    elseif list[1] then
        line = string.format(L.CALL_COMING_ONE, list[1].name:match("^(.-)%-") or list[1].name)
    end
    frame.hornBtn.line:SetText(line)
end

-- The captures against us and the time before the first one ends.
local function PaintWar()
    local WR = Overlord.WarRoom
    local list, left = {}, nil
    if WR and WR.AgainstUs then list, left = WR:AgainstUs() end
    local line = T("TOOLS_WARROOM_DESC", "")
    if list[1] then
        line = list[2] and string.format(T("TOOLS_WARROOM_MANY", "%d captures against us"), #list)
            or T("TOOLS_WARROOM_ONE", "1 capture against us")
        if left then line = line .. string.format(T("TOOLS_LEFT", ", %s left"), WR.Clock(left)) end
    end
    frame.warRoomBtn.line:SetText(line)
    warLive = list[1] ~= nil
end

-- The next planned group, ours or the one we signed up to.
local function PaintGroups()
    local GF = Overlord.GroupFinder
    local start = GF and GF.Ahead and GF.Ahead(GF.own)
    local booked = GF and GF.Ahead and GF.Ahead(GF:Booking())
    if booked and (not start or booked < start) then start = booked end
    frame.groupsBtn.line:SetText(start and string.format(T("TOOLS_GROUPS_PLAN", "Your group starts at %s"), GF.Clock(start))
        or T("TOOLS_GROUPS_DESC", ""))
end

local function PaintBattle()
    local BR = Overlord.BattleReport
    local last = BR and BR:Latest()
    frame.battlesBtn.line:SetText(last and string.format(T("BR_LAST", "%s: %d HK"), BR:PlaceName(last.key), last.hk)
        or T("BR_DESC", ""))
end

local function PaintMap()
    local MM = Overlord.MapMarkers
    local on = MM ~= nil and MM.IsCampaignMapOn ~= nil and MM:IsCampaignMapOn()
    frame.mapBtn:SetActive(on)
    frame.mapBtn.status:SetText(on and T("TOOLS_ON", "On") or T("TOOLS_OFF", "Off"))
end

-- Where the war is, and when the final assault begins; the clock of a siege at each second.
local siegeLive
local function PaintCampaign()
    local C, UIs = Overlord.Campaign, Overlord.CampaignUI
    if not C or not UIs then return end
    frame.campaignBtn.line:SetText(UIs:ToolLine())
    siegeLive = C:Siege(Overlord:GetPlayerContinent() or "EK") ~= nil
end

-- What moves by itself, while the flap is on screen: every fifth second, and the time of a capture
-- against us, or before our next call for help, at each one.
function UI:Watch(on)
    if ticker then ticker:Cancel() end
    ticker = nil
    if not on or not C_Timer then return end
    local beat = 0
    function self.beat()
        if not frame:IsVisible() then return UI:Watch(false) end
        beat = beat + 1
        if warLive or beat % 5 == 0 then PaintWar() end
        if siegeLive or beat % 5 == 0 then PaintCampaign() end
        if helpWaits then PaintHelp() end
        if beat % 5 ~= 0 then return end
        PaintHorn()
        PaintAnswer()
        if Overlord.Button then Overlord.Button:RefreshGeneralButton() end
    end
    ticker = C_Timer.NewTicker(1, self.beat)
end

-- The choices, the call to answer, the horns' and the General's state (Button.lua). Also called by
-- the options (SettingsPanel.lua), by a horn heard (CallAnswer.lua), by a planned group
-- (GroupFinder.lua) and by a battle that ends (BattleReport.lua).
function UI:Refresh()
    if not frame or not frame:IsVisible() then return end
    frame.lendRow.Paint()
    -- (The raid only answers when the layer is lent: greyed otherwise.)
    frame.raidRow.Paint(not frame.lendRow.checked)
    frame.nemesisRow.Paint()
    frame.helpRow.Paint()
    frame.cornerRow.Paint()
    PaintHelp()
    PaintGroups()
    PaintBattle()
    PaintAnswer()
    PaintHorn()
    PaintWar()
    PaintMap()
    PaintCampaign()
    if Overlord.Button then Overlord.Button:Show() end
end

function UI:IsShown()
    return frame ~= nil and frame:IsVisible() and true or false
end

-- Its button in the panel, its tab, /ov tools: the panel is shown with it.
function UI:Toggle()
    if self:IsShown() then
        self:SetExpanded(false, true)
        if Overlord.PlayPanelCloseSound then Overlord:PlayPanelCloseSound() end
    elseif self:Open() and Overlord.PlayPanelOpenSound then
        Overlord:PlayPanelOpenSound()
    end
end

-- True once it is on screen.
function UI:Open()
    if Overlord.InstanceSuspended or (IsInInstance and IsInInstance()) then
        Overlord:PrintNotification("|cFF00FF00[Overlord]|r "
            .. T("DISABLED_IN_INSTANCE", "Overlord is disabled in instances."))
        return false
    end
    -- (The panel first: it may not even be built yet.)
    local main = Main()
    if not main or not main:IsShown() then Overlord.UI:Show() end
    self.asked = true
    self:SetExpanded(true, true)
    return self:IsShown()
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["ToolsUI.lua"] = function() return { frame = frame, tab = tab, K = K, RIBBON = RIBBON } end
