-- LayerJumper.lua: the Layers OL window (Overlord Forever).
--
-- 2.7.0: the game hides layer numbers (hotfix 1.60.1) and limits layer changes. The Layers window
-- of 2.5.0 (every player heard, his layer, and asking any of them for an invitation) is gone.
-- What stands here: the captures of the moment, each with the code of its capturer and "Join"
-- (2026-12-21: LayerGate.lua finds who to ask, CallAnswer.lua asks him; the game moves the
-- player, Overlord does not), then the explanation of Layers OL, the codes Overlord gives to
-- layers by itself (Core.lua, Overlord.Shard): players who see each other end up sharing one code,
-- a capture alert names the capturer's code, and the panel shows ours at its top left.
-- ("Capturer spotted", the banner on the nameplate of an enemy capturer the game shows us, is
-- explained here and lives in CaptorSpot.lua.)
--   * A window: nothing is sent nor listened to from here, but the request of a click.
--   * Nothing in an instance.

Overlord = Overlord or {}
local L = Overlord.L or {}
local LJ = Overlord.LayerJumper or {}
Overlord.LayerJumper = LJ

LJ.PARAGRAPHS = { "LJ_EXPLAIN_1", "LJ_EXPLAIN_2", "LJ_EXPLAIN_3", "LJ_EXPLAIN_SPOT", "LJ_EXPLAIN_4" }
LJ.FALLBACK = {
    LJ_EXPLAIN_1 = "The game no longer lets addons read layer numbers. Overlord names layers itself: players who see each other are on the same layer, so they end up sharing one code, such as OL37.",
    LJ_EXPLAIN_2 = "When an alert adds (yours), the capture is on your layer: that is proven. Different codes prove nothing: two groups of one layer that have not met yet carry two codes, and share one once they meet. The same number without (yours) proves nothing either: two layers can draw the same number.",
    LJ_EXPLAIN_3 = "A capture alert names the capturer's code; a keep or outpost assault alert names the assailant's. Your code is at the top left of the Overlord panel; it can change when groups merge or when you change layer.",
    LJ_EXPLAIN_SPOT = "Capturer spotted: when the game shows you an enemy who is capturing a point of your front, Overlord puts his faction's banner next to his nameplate and tells you in chat. Seeing him is the surest proof: he is on your layer.",
    LJ_EXPLAIN_4 = "To reach the layer of a capture, click Join on its line, in the chat or in the list above. An ally who captures is asked for a place in his group. For an enemy, Overlord asks an ally who sees him on his screen. The lines of a battle or a guild's rampage have the same button: an ally who fights there is asked. The game then moves you by itself, sometimes after a wait: its refresh button, out of combat, moves you at once. Once moved, you leave his group automatically and stay on the layer (for your faction's assault on a keep or an outpost, you stay in the group).",
}

local function Print(text)
    if not text or text == "" then return end
    if Overlord.PrintNotification then
        Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. text)
    elseif print then
        print("[Overlord] " .. text)
    end
end

local function T(key, fallback) return L[key] or fallback end

function LJ:InInstance()
    if Overlord.InstanceSuspended then return true end
    if IsInInstance then
        local ok, inside = pcall(IsInInstance)
        if ok and inside then return true end
    end
    return false
end

-- Our own code as the panel shows it: "#OL37", "#OL?" for a mark that has no number yet, or
-- "unknown" where no mark is carried (outside a front, an outpost or a keep).
function LJ:MyCode()
    local shard = Overlord.Shard
    if not shard or not shard.GetCurrentShardID then return T("LJ_LAYER_UNKNOWN", "unknown") end
    local ok, id = pcall(shard.GetCurrentShardID, shard)
    if not ok or id == nil then return T("LJ_LAYER_UNKNOWN", "unknown") end
    local okCode, code = pcall(function() return shard.DisplayCode and shard:DisplayCode(id) end)
    return "#" .. ((okCode and code) or "OL?")
end

-- An instance: like the rest of Overlord, this window closes.
function LJ:OnInstanceSuspend()
    if self.frame and self.frame:IsShown() then self.frame:Hide() end
end

function LJ:OnInstanceResume() end

function LJ:Initialize()
    self.initialized = true
end

-- ============================================================
-- Window
-- ============================================================

local GOLD = { 1, 0.82, 0 }
local WINDOW_ICON = "Interface\\Icons\\Spell_Arcane_PortalShattrath"
local FRAME_W = 460
local TEXT_TOP, TEXT_GAP, TEXT_BOTTOM = 76, 10, 22
local ROW_H, JOIN_W = 24, 92

function LJ:CreateWindow()
    if self.frame then return self.frame end
    local UI = Overlord.UI or {}
    local f = CreateFrame("Frame", "OverlordLayerJumperFrame", UIParent, "BackdropTemplate")
    f:SetSize(FRAME_W, 320)
    -- (Hung by its top: a capture that comes or goes changes its height, never where its rows are.)
    f:SetPoint("TOP", UIParent, "TOP", 0, -120)
    if UI.ApplyWoodDialogBackdrop then UI.ApplyWoodDialogBackdrop(f) end
    if UI.AttachOpenFade then UI.AttachOpenFade(f) end
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(frame) frame:StartMoving() end)
    f:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing()
        local left, top = frame:GetLeft(), frame:GetTop()
        if left and top then
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        end
    end)
    f:Hide()
    if UISpecialFrames then tinsert(UISpecialFrames, "OverlordLayerJumperFrame") end

    local close = UI.CreateWC3CloseButton and UI.CreateWC3CloseButton(f, function() LJ:Hide() end)
        or CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(24, 24)
    icon:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -16)
    icon:SetTexture(WINDOW_ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    title:SetText(T("LJ_TITLE", "Layers OL"))
    title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])

    local mine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    mine:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -50)
    mine:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -50)
    mine:SetJustifyH("LEFT")
    mine:SetWordWrap(false)
    f.mineText = mine

    -- The captures of the moment (PaintList); their rows are made when first needed.
    local head = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    head:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -TEXT_TOP)
    head:SetText(T("GATE_LIST", "Captures of the moment"))
    head:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    f.listHead = head
    local none = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    none:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -(TEXT_TOP + 20))
    none:SetText(T("GATE_LIST_EMPTY", "None right now."))
    f.listNone = none
    f.rows, f.listCount = {}, 0

    -- The explanation, one paragraph under the other (placed by LayoutText once shown).
    f.paragraphs = {}
    for i, key in ipairs(self.PARAGRAPHS) do
        local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetWidth(FRAME_W - 40)
        text:SetJustifyH("LEFT")
        text:SetJustifyV("TOP")
        text:SetWordWrap(true)
        if text.SetSpacing then text:SetSpacing(2) end
        text:SetText(T(key, self.FALLBACK[key]))
        -- (The last paragraph, how to reach a capture's layer, in the title's gold.)
        if i == #self.PARAGRAPHS then text:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) end
        f.paragraphs[i] = text
    end

    self.frame = f
    self:LayoutText(f)
    return f
end

-- The paragraphs one under the other, the window as tall as they are. Run again once the window
-- is shown: a text never drawn may answer a height of 0, and the paragraphs would overlap.
function LJ:LayoutText(f)
    local y = TEXT_TOP + 20 + math.max(1, f.listCount) * ROW_H + TEXT_GAP
    for _, text in ipairs(f.paragraphs) do
        local height = math.ceil(tonumber(text:GetStringHeight()) or 0)
        if height < 12 then height = 48 end
        text:ClearAllPoints()
        text:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -y)
        y = y + height + TEXT_GAP
    end
    f:SetHeight(y - TEXT_GAP + TEXT_BOTTOM)
end

local function JoinOnClick(button)
    local row = button.row and button.row.entry
    local answer = Overlord.CallAnswer
    if not row or not answer or not answer.PlaceCall then return end
    local call = answer:PlaceCall(row.place, row.name, row.enemy)
    if call then answer:Join(call) end
end

-- (Asked wherever a member of our group is trusted: Sync, SyncOutpost.)
function LJ:IsHopPartner(name)
    local gate = Overlord.LayerGate
    return gate ~= nil and gate:IsPasser(name)
end

function LJ:ListRow(f, i)
    local row = f.rows[i]
    if row then return row end
    local y = TEXT_TOP + 20 + (i - 1) * ROW_H
    local UI = Overlord.UI or {}
    row = { text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") }
    row.text:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -(y + 5))
    row.text:SetWidth(FRAME_W - 40 - JOIN_W - 8)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    local label = T("CALL_JOIN_LINK", "Join")
    row.join = UI.CreateWC3Button and UI.CreateWC3Button(f, JOIN_W, ROW_H - 4, label, JoinOnClick)
        or CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    row.join:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -y)
    row.join:SetScript("OnClick", JoinOnClick)
    row.join.row = row
    f.rows[i] = row
    return row
end

-- Each capture on a line: its capturer's code, the place, his name in his faction's colour, and
-- "Join" unless we are proven on his layer already.
function LJ:PaintList(f)
    -- (Not under the mouse: the click would land on another capture.)
    for i = 1, f.listCount do
        local button = f.rows[i] and f.rows[i].join
        if button and button:IsShown() and button.IsMouseOver and button:IsMouseOver() then return end
    end
    local gate, shard, list = Overlord.LayerGate, Overlord.Shard, {}
    if gate and not self:InInstance() then list = gate:List() end
    for i = 1, math.max(#list, #f.rows) do
        local entry = list[i]
        local row = (entry and self:ListRow(f, i)) or f.rows[i]
        row.entry = entry
        if entry then
            local code = entry.mark and shard and shard.DisplayCode and shard:DisplayCode(entry.mark)
            local color = entry.faction == "Horde" and "|cFFFF4444" or "|cFF4A9EFF"
            row.text:SetText("|cFFFFD100#" .. (code or "OL?") .. "|r  " .. entry.label .. "  " .. color .. entry.name .. "|r")
            row.text:Show()
        else
            row.text:Hide()
        end
        if entry and not entry.ours then row.join:Show() else row.join:Hide() end
    end
    if #list > 0 then f.listNone:Hide() else f.listNone:Show() end
    f.listCount = #list
end

-- A display must never break what calls it.
function LJ:RefreshUI()
    local f = self.frame
    if not f or not f:IsShown() then return end
    local ok, err = pcall(self.PaintWindow, self, f)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

function LJ:PaintWindow(f)
    f.mineText:SetText(string.format(T("LJ_YOUR_LAYER", "Your layer: %s"), self:MyCode()))
    self:PaintList(f)
    self:LayoutText(f)
end

function LJ:Show()
    -- (Not in an instance, like the rest of the addon: said, nothing opened.)
    if self:InInstance() then
        Print(T("LJ_ERR_INSTANCE", "Not available in instances and battlegrounds."))
        return
    end
    if not CreateFrame then return end
    local f = self:CreateWindow()
    if Overlord.UI and Overlord.UI.GetEffectiveUiScale then
        f:SetScale(Overlord.UI:GetEffectiveUiScale())
    end
    f:Show()
    if Overlord.PlayPanelOpenSound then Overlord:PlayPanelOpenSound() end
    -- (The list of the last time is gone, even with the mouse where one of its buttons was.)
    f.listCount = 0
    self:RefreshUI()
    -- (Our code and the captures move: repainted every 5 s while shown, no OnUpdate.)
    if not self.listTicker and C_Timer and C_Timer.NewTicker then
        self.listTicker = C_Timer.NewTicker(5, function()
            if LJ.frame and LJ.frame:IsShown() then
                LJ:RefreshUI()
            elseif LJ.listTicker then
                LJ.listTicker:Cancel()
                LJ.listTicker = nil
            end
        end)
    end
end

function LJ:Hide()
    if self.frame and self.frame:IsShown() then
        if Overlord.PlayPanelCloseSound then Overlord:PlayPanelCloseSound() end
        self.frame:Hide()
    end
end

function LJ:Toggle()
    if self:IsShown() then self:Hide() else self:Show() end
end

function LJ:IsShown()
    return self.frame ~= nil and self.frame:IsShown() == true
end

-- Command: /ov layer
function LJ:HandleCommand()
    self:Toggle()
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["LayerJumper.lua"] = function() return { LJ = LJ, GOLD = GOLD, WINDOW_ICON = WINDOW_ICON, FRAME_W = FRAME_W } end
