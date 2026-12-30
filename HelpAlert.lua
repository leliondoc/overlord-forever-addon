-- HelpAlert.lua: the small window of a call for help. Drawing only: HelpCall.lua says what to show and
-- when it goes, a click goes to CallAnswer. No event, no timer, nothing sent from here.
Overlord = Overlord or {}
local L = Overlord.L or {}
local Alert = Overlord.HelpAlert or {}
Overlord.HelpAlert = Alert

local K = {
    W = 340, H = 101, PAD = 14, DOCK = 9,                         -- as wide as the panels; DOCK: taller, to cover the title of Tools
    X = -170, Y = -106,                                           -- its top right corner, from the top centre of the screen
    ROW_H = 44, ICON = 22, ICON_X = 11, TEXT_X = 44, TIME_W = 30, -- the row of the Tools panel, at its tallest
    BUTTON_H = 24, GAP = 5,
}
Alert.LAYOUT = K
Alert.ICON = "Interface\\Icons\\Ability_Hunter_BeastCall"          -- also on the row of the Tools panel
local GOLD, WHITE, MUTED = { 0.85, 0.68, 0.20 }, { 0.92, 0.92, 0.92 }, { 0.72, 0.69, 0.62 }
local COVER = { Alliance = "housing-showcase-list-item-default-elwynn", Horde = "housing-showcase-list-item-default-durotar" }

local function Text(parent, font, color)
    local fs = parent:CreateFontString(nil, "OVERLAY", font)
    fs:SetTextColor(color[1], color[2], color[3])
    fs:SetShadowOffset(1, -1)
    fs:SetWordWrap(false)
    return fs
end

-- An atlas the client does not have: the piece is left out.
local function Atlas(tex, name)
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) then tex:SetAtlas(name) else tex:Hide() end
end

local function Build()
    local UI = Overlord.UI
    local f = CreateFrame("Frame", "OverlordHelpAlertFrame", UIParent, "BackdropTemplate")
    f:Hide()
    f:SetSize(K.W, K.H)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(false)   -- (The wood lets the mouse through: only the row and the buttons take it.)
    UI.ApplyWoodDialogBackdrop(f)
    UI.AttachOpenFade(f)

    -- A row of the Tools panel; the window is dragged by it.
    local row = CreateFrame("Button", nil, f)
    row:SetSize(K.W - 2 * K.PAD, K.ROW_H)
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function() f:StartMoving() end)
    row:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        Alert:SavePosition()
    end)
    local cover = row:CreateTexture(nil, "BACKGROUND")
    cover:SetAllPoints()
    Atlas(cover, COVER[Overlord.PlayerFaction == "Horde" and "Horde" or "Alliance"])
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(K.ICON, K.ICON)
    icon:SetPoint("LEFT", row, "LEFT", K.ICON_X, 0)
    icon:SetTexture(Alert.ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local ring = row:CreateTexture(nil, "OVERLAY")
    ring:SetSize(K.ICON + 8, K.ICON + 8)
    ring:SetPoint("CENTER", icon, "CENTER", 0, 0)
    Atlas(ring, "ui-achievement-iconframe")
    f.row = row

    local wide = K.W - 2 * K.PAD - K.TEXT_X
    f.title = Text(row, "GameFontNormal", GOLD)
    f.title:SetPoint("BOTTOMLEFT", row, "LEFT", K.TEXT_X, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetWidth(wide - K.TIME_W - 16)
    f.place = Text(row, "GameFontHighlightSmall", MUTED)
    f.place:SetPoint("TOPLEFT", row, "LEFT", K.TEXT_X, -1)
    f.place:SetJustifyH("LEFT")
    f.at = Text(row, "GameFontHighlightSmall", MUTED)
    f.at:SetPoint("TOPRIGHT", row, "RIGHT", -14, -1)
    f.at:SetJustifyH("RIGHT")
    f.place:SetPoint("RIGHT", f.at, "LEFT", -6, 0)   -- (A long zone name is cut, never where he stands.)
    f.time = Text(row, "GameFontNormalSmall", WHITE)
    f.time:SetPoint("BOTTOMRIGHT", row, "RIGHT", -14, 0)

    f.join = UI.CreateWC3Button(f, 10, K.BUTTON_H, L.CALL_JOIN_LINK, function() Alert:Answer("Join") end)
    f.coming = UI.CreateWC3Button(f, 10, K.BUTTON_H, L.CALL_COMING_LINK, function() Alert:Answer("Coming") end)
    -- The gold cross of the panels' tabs (UI.CreateFlapTab), on the same button as the two others.
    f.close = UI.CreateWC3Button(f, K.BUTTON_H, K.BUTTON_H, "", function() Alert:Hide() end)
    f.close:SetPoint("TOPRIGHT", row, "BOTTOMRIGHT", 0, -K.GAP)
    for _, angle in ipairs({ 45, -45 }) do
        local line = f.close:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
        line:SetSize(11, 1.5)
        line:SetPoint("CENTER", f.close, "CENTER", 0, 0)
        line:SetRotation(math.rad(angle))
    end
    f.join:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 0, -K.GAP)
    f.coming:SetPoint("TOPRIGHT", f.close, "TOPLEFT", -K.GAP, 0)
    -- (Still "shown" when the whole interface is hidden, Alt+Z: the call and its clock go on.)
    f:SetScript("OnHide", function(self) if not self:IsShown() and Alert.onHide then Alert.onHide() end end)   -- (HelpCall stops its clock.)
    Alert.frame = f
    return f
end

-- Left of the game's dialogs and of the red line, above the notice of a layer change (LayerGate Banner);
-- over the title of the Tools panel, edge to edge, while that one is open; or where the player dropped it.
function Alert:ApplyPosition()
    local f, UI, pos = self.frame, Overlord.UI, OverlordDB and OverlordDB.helpAlertPos
    if type(pos) ~= "table" or type(pos.point) ~= "string" then pos = nil end
    local tools = OverlordToolsFrame
    local docked = not pos and tools ~= nil and tools:IsVisible()
    local scale = UI.GetEffectiveUiScale and UI:GetEffectiveUiScale() or 1
    f:SetScale(scale)
    f:ClearAllPoints()
    f:SetHeight(K.H + (docked and K.DOCK or 0))
    f.row:SetPoint("TOPLEFT", f, "TOPLEFT", K.PAD, -K.PAD - (docked and math.floor(K.DOCK / 2) or 0))
    -- (The wood lets what is under it through: the title of Tools would read behind the buttons.)
    if docked and not self.under and Overlord.ToolsUI then self.under = Overlord.ToolsUI.BuildUnder(f) end
    if self.under then self.under:SetShown(docked) end
    if pos then
        f:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, tonumber(pos.x) or 0, tonumber(pos.y) or 0)
    elseif docked then
        f:SetFrameLevel((tools:GetFrameLevel() or 0) + 60)
        f:SetPoint("TOP", tools, "TOP", 0, 0)
    elseif OverlordLayerJumperFrame and OverlordLayerJumperFrame:IsVisible() then
        -- (Beside the Layers window, not over it.)
        f:SetPoint("TOPRIGHT", OverlordLayerJumperFrame, "TOPLEFT", 0, 0)
    else
        f:SetPoint("TOPRIGHT", UIParent, "TOP", K.X / scale, K.Y / scale)
    end
end

function Alert:SavePosition()
    local point, _, relPoint, x, y = self.frame:GetPoint(1)
    if not point or not OverlordDB then return end
    OverlordDB.helpAlertPos = { point = point, relPoint = relPoint or point, x = x or 0, y = y or 0 }
end

-- call: { shown = name, place = "3 enemies, Zone", at = "(54, 32)" or nil, clock = "0:41", near = only "On my way" is offered }.
-- Called once to show it, then each second while it is on screen.
function Alert:Paint(call)
    local f = self.frame or Build()
    f.title:SetText(string.format(L.CALLHELP_TITLE, call.shown))
    f.place:SetText(call.place)
    f.at:SetText(call.at or "")
    f.time:SetText(call.clock)
    local shown, both = f:IsShown(), not call.near
    -- (Never a button moved under the mouse: the change waits until it has left.)
    if self.both ~= both and not (shown and f:IsMouseOver()) then
        self.both = both
        local wide = K.W - 2 * K.PAD - K.BUTTON_H - K.GAP
        f.join:SetShown(both)
        f.join:SetWidth((wide - K.GAP) / 2)
        f.coming:SetWidth(both and (wide - K.GAP) / 2 or wide)
    end
    if not shown then
        self:ApplyPosition()
        f:Show()
        f:Raise()   -- (Over our own panels, which share its strata.)
    end
end

-- what: "Join" or "Coming", the functions of CallAnswer. It stays when the answer could not leave.
function Alert:Answer(what)
    local CA, HC = Overlord.CallAnswer, Overlord.HelpCall
    if CA and HC and HC.card and CA[what](CA, HC.card.row) then self:Hide() end
end

function Alert:Hide()
    if self.frame then self.frame:Hide() end
end

function Alert:IsShown()
    return self.frame ~= nil and self.frame:IsShown() and true or false
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["HelpAlert.lua"] = function() return { Alert = Alert, K = K } end
