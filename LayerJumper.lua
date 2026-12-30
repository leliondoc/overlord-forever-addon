-- LayerJumper.lua: the Layers window (Overlord Forever).
--
-- 2.7.0: the game hides layer numbers (hotfix 1.60.1) and limits layer changes. The Layers window
-- of 2.5.0 (every player heard, his layer, and asking any of them for an invitation) is gone.
-- What stands here: the captures of the moment, each with the code of its capturer and "Join"
-- (2026-12-21: LayerGate.lua finds who to ask, CallAnswer.lua asks him; the game moves the
-- player, Overlord does not), then the explanation: reaching a layer, lending ours, opening our
-- raid (CallAnswer.lua), and the codes Overlord gives to layers by itself (Core.lua,
-- Overlord.Shard): players who see each other end up sharing one, a capture alert names the
-- capturer's, and the panel shows ours at its top left.
-- ("Capturer spotted", the banner on the nameplate of an enemy capturer the game shows us, is
-- explained here and lives in CaptorSpot.lua.)
--   * A window: nothing is sent nor listened to from here, but the request of a click.
--   * Nothing in an instance.

Overlord = Overlord or {}
local L = Overlord.L or {}
local LJ = Overlord.LayerJumper or {}
Overlord.LayerJumper = LJ

-- The explanation: a gold title (the option's own name for the two options), then its texts.
LJ.PARAGRAPHS = {
    { "LJ_GO", "LJ_EXPLAIN_GO" },
    { "JOIN_LAYERS_LABEL", "LJ_EXPLAIN_LEND" },
    { "JOIN_RAID_LABEL", "LJ_EXPLAIN_RAID" },
    { "LJ_CODES", "LJ_EXPLAIN_CODES", "LJ_EXPLAIN_SPOT" },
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
local FRAME_W = 520
local TEXT_TOP, TEXT_GAP, HEAD_GAP, TEXT_BOTTOM = 76, 10, 4, 22
local ROW_H, JOIN_W = 24, 92
-- (Seven lines for the two lists together: the window keeps about the height it had.)
local FIGHTS_MAX, LINES_MAX = 4, 7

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
    f:SetToplevel(true)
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
            frame.moved = true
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
    title:SetText(T("LJ_TITLE", "Layers"))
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
    -- The battles, under them (PaintFights; placed by LayoutText, the captures above come and go).
    head = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    head:SetText(T("GATE_BATTLES", "Battles right now"))
    head:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    f.fightHead = head
    none = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    none:SetText(T("GATE_LIST_EMPTY", "None right now."))
    f.fightNone = none
    f.fights, f.fightCount = {}, 0

    -- The explanation, one paragraph under the other (placed by LayoutText once shown).
    f.paragraphs = {}
    for _, part in ipairs(self.PARAGRAPHS) do
        for i, key in ipairs(part) do
            local text = f:CreateFontString(nil, "OVERLAY", i == 1 and "GameFontNormal" or "GameFontHighlightSmall")
            text:SetWidth(FRAME_W - 40)
            text:SetJustifyH("LEFT")
            text:SetJustifyV("TOP")
            text:SetWordWrap(true)
            if i > 1 and text.SetSpacing then text:SetSpacing(2) end
            if i == 1 then text:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) end
            text:SetText(T(key, ""))
            text.head = i == 1
            f.paragraphs[#f.paragraphs + 1] = text
        end
    end

    self.frame = f
    self:LayoutText(f)
    return f
end

-- The paragraphs one under the other, the window as tall as they are. Run again once the window
-- is shown: a text never drawn may answer a height of 0, and the paragraphs would overlap.
function LJ:LayoutText(f)
    local y = TEXT_TOP + 20 + math.max(1, f.listCount) * ROW_H + TEXT_GAP
    f.fightHead:ClearAllPoints()
    f.fightHead:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -y)
    f.fightNone:ClearAllPoints()
    f.fightNone:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -(y + 20))
    for i, row in ipairs(f.fights) do
        local top = y + 20 + (i - 1) * ROW_H
        row.text:ClearAllPoints()
        row.text:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -(top + 5))
        row.join:ClearAllPoints()
        row.join:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -top)
    end
    y = y + 20 + math.max(1, f.fightCount) * ROW_H + TEXT_GAP
    for _, text in ipairs(f.paragraphs) do
        local height = math.ceil(tonumber(text:GetStringHeight()) or 0)
        if height < 10 then height = text.head and 14 or 48 end
        text:ClearAllPoints()
        text:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -y)
        y = y + height + (text.head and HEAD_GAP or TEXT_GAP)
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
    local gate, shard, list = Overlord.LayerGate, Overlord.Shard, {}
    if gate and not self:InInstance() then list = gate:List() end
    while #list > LINES_MAX - math.max(1, f.fightCount) do list[#list] = nil end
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

function LJ:FightRow(f, i)
    local row = f.fights[i]
    if row then return row end
    row = { text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") }
    row.text:SetWidth(FRAME_W - 40 - JOIN_W - 8)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.join = Overlord.UI.CreateJoinButton(f, JOIN_W, ROW_H - 4, false, f.fights)
    f.fights[i] = row
    return row
end

-- Each battle of 10+ HK on a line, the biggest first: its HK in the colour of Recent activity, the
-- place, the allies heard there.
function LJ:PaintFights(f)
    local gate, answer, activity, count = Overlord.LayerGate, Overlord.CallAnswer, Overlord.FrontActivity, 0
    if gate and answer and activity and not self:InInstance() then
        local P = Overlord.Popups
        for _, data in ipairs(activity:GetActivityRows()) do
            if count < FIGHTS_MAX and data.active and (data.kills or 0) >= gate.JOIN_MIN then
                count = count + 1
                local row, state, allies = self:FightRow(f, count), answer:FightState(data.frontId)
                local r, g, b = P.FrontActivityValueColor(true, data.ageSeconds, data.kills, 0)
                row.text:SetText(string.format("|cFF%02X%02X%02X%s|r  %s", r * 255, g * 255, b * 255,
                    P.FormatFrontActivityText(true, data.ageSeconds, data.kills, 0), data.label)
                    .. ((allies or 0) > 0 and "  |cFFB8B09E" .. string.format(T("FIGHT_JOIN_ALLIES", "Allies heard there: %d+"), allies) .. "|r" or ""))
                row.text:Show()
                Overlord.UI.SetJoinButton(row.join, state, data.frontId, data.label, allies)
            end
        end
    end
    for i = count + 1, #f.fights do
        f.fights[i].text:Hide()
        Overlord.UI.SetJoinButton(f.fights[i].join, nil)
    end
    f.fightNone:SetShown(count == 0)
    f.fightCount = count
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
    -- (Not under the mouse: the click would land on another line. The buttons still say where they are.)
    for i = 1, f.listCount do
        local button = f.rows[i] and f.rows[i].join
        if button and button:IsShown() and button.IsMouseOver and button:IsMouseOver() then return end
    end
    if f.fightCount > 0 and Overlord.UI.IsMouseOnJoin(f.fights) then
        Overlord.UI.RefreshJoinButtons(f.fights)
        return
    end
    self:PaintFights(f)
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
    f:Raise()
    if Overlord.PlayPanelOpenSound then Overlord:PlayPanelOpenSound() end
    -- (The list of the last time is gone, even with the mouse where one of its buttons was.)
    f.listCount, f.fightCount = 0, 0
    self:RefreshUI()
    -- (Room for its longest lists at once: a line that comes must not push the window up.)
    local high = UIParent.GetHeight and tonumber(UIParent:GetHeight())
    if high and high > 100 then
        local most = f:GetHeight() + (LINES_MAX - math.max(1, f.listCount) - math.max(1, f.fightCount)) * ROW_H
        local scale = math.min(f:GetScale(), (high - 24) / most)
        f:SetScale(scale)
        if not f.moved then
            f:ClearAllPoints()
            f:SetPoint("TOP", UIParent, "TOP", 0, -math.max(12, math.min(120, high / scale - most - 12)))
        end
    end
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
