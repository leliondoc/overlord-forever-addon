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
-- (Ten lines for the two lists together.)
local FIGHTS_MAX, LINES_MAX, NAMES_MAX = 6, 10, 10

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
    head:SetText(T("LP_HEAD", "Players heard, by place"))
    head:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    f.fightHead = head
    none = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    none:SetText(T("LP_EMPTY", "Nobody heard yet. Names come from captures, kills and the players on your screen."))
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
        row.hover:ClearAllPoints()
        row.hover:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -top)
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

-- An enemy's capture: who of us sees him, so whether "Join" has somebody to ask already.
function LJ:WhoSees(gate, entry)
    if not entry.enemy or entry.ours or not gate.SeenBy then return "" end
    local ally = gate:SeenBy(entry.place, entry.name)
    return "  |cFFB8B09E" .. (ally and string.format(T("LP_SEEN_BY", "seen by %s"), ally) or T("LP_NO_ALLY", "no ally known yet")) .. "|r"
end

-- The names behind a line, on hover only. "Heard": never "all", and never a layer for an enemy.
function LJ:PlaceTooltip(hover)
    local gate, UI, row = Overlord.LayerGate, Overlord.UI, hover.row
    if not gate or not gate.HeardAt or not row.key or not UI or not UI.TooltipPalette then return end
    local t = UI.TooltipPalette()
    local function when(who)
        if who.seen then return T("LP_SEEN_ME", "seen by you") end
        if who.fed then return T("LP_EARLIER", "earlier") end
        if who.age < 60 then return T("LP_NOW", "now") end
        return string.format(T("LP_MIN", "%d min"), math.floor(who.age / 60))
    end
    local function side(title, r, g, b, list, more)
        if #list == 0 then return end
        GameTooltip:AddLine(title, r, g, b)
        local names = {}
        for i, who in ipairs(list) do names[i] = who.name .. " (" .. when(who) .. ")" end
        if more > 0 then names[#names + 1] = string.format(T("LP_MORE", "and %d more"), more) end
        GameTooltip:AddLine(table.concat(names, ", "), t.BODY[1], t.BODY[2], t.BODY[3], true)
    end
    local foes, moreFoes, allies, moreAllies = gate:HeardAt(row.key, NAMES_MAX)
    local horde = Overlord.PlayerFaction == "Horde"
    GameTooltip:SetOwner(hover, "ANCHOR_RIGHT")
    GameTooltip:AddLine(row.label or "", t.HL[1], t.HL[2], t.HL[3])
    side(T("LP_ENEMIES", "Enemies"), horde and 0.29 or 1, horde and 0.62 or 0.27, horde and 1 or 0.27, foes, moreFoes)
    side(T("LP_ALLIES", "Allies"), horde and 1 or 0.29, horde and 0.27 or 0.62, horde and 0.27 or 1, allies, moreAllies)
    GameTooltip:AddLine(T("LP_NOTE", "Only players whose news reached you. An enemy heard here may be on any layer of this place."), t.MUTED[1], t.MUTED[2], t.MUTED[3], true)
    GameTooltip:Show()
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
            row.text:SetText("|cFFFFD100#" .. (code or "OL?") .. "|r " .. (entry.ours and T("LJ_YOURS", "(yours)") .. " " or "")
                .. " " .. entry.label .. "  " .. color .. entry.name .. "|r" .. self:WhoSees(gate, entry))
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
    local hover = CreateFrame("Frame", nil, f)
    hover:SetSize(FRAME_W - 40 - JOIN_W - 8, ROW_H)
    hover:SetScript("OnEnter", function(h) LJ:PlaceTooltip(h) end)
    hover:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    -- (The window is still dragged from there.)
    if hover.SetMouseClickEnabled then hover:SetMouseClickEnabled(false) end
    if hover.SetMouseMotionEnabled then hover:SetMouseMotionEnabled(true) end
    hover.row, row.hover = row, hover
    f.fights[i] = row
    return row
end

-- One place on a line: its HK if it is a battle, its name, how many enemies and allies were heard.
function LJ:PaintPlace(f, count, key, label, hk)
    local gate, row = Overlord.LayerGate, self:FightRow(f, count)
    local state, asked = Overlord.CallAnswer:FightState(key)
    local foes, allies = 0, asked or 0
    if gate.Sides then foes, allies = gate:Sides(key) end
    row.key, row.label = key, label
    row.text:SetText((hk and hk .. "  " or "") .. label
        .. (foes + allies > 0 and "  |cFFB8B09E" .. string.format(T("LP_SIDES", "%d enemies, %d allies"), foes, allies) .. "|r" or ""))
    row.text:Show()
    row.hover:Show()
    Overlord.UI.SetJoinButton(row.join, state, key, label, asked)
end

-- Each battle of 10+ HK on a line, the biggest first, its HK in the colour of Recent activity; then
-- the other places where somebody was heard (LayerGate Places).
function LJ:PaintFights(f)
    local gate, answer, activity, count = Overlord.LayerGate, Overlord.CallAnswer, Overlord.FrontActivity, 0
    if gate and answer and activity and not self:InInstance() then
        local P, done = Overlord.Popups, {}
        for _, data in ipairs(activity:GetActivityRows()) do
            if count < FIGHTS_MAX and data.active and (data.kills or 0) >= gate.JOIN_MIN then
                count = count + 1
                done[data.frontId] = true
                local r, g, b = P.FrontActivityValueColor(true, data.ageSeconds, data.kills, 0)
                self:PaintPlace(f, count, data.frontId, data.label, string.format("|cFF%02X%02X%02X%s|r", r * 255, g * 255, b * 255,
                    P.FormatFrontActivityText(true, data.ageSeconds, data.kills, 0)))
            end
        end
        for _, place in ipairs(gate.Places and gate:Places() or {}) do
            if count < FIGHTS_MAX and not done[place.key] then
                count = count + 1
                self:PaintPlace(f, count, place.key, place.label)
            end
        end
    end
    for i = count + 1, #f.fights do
        f.fights[i].text:Hide()
        f.fights[i].hover:Hide()
        f.fights[i].key = nil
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
    if f.listCount > 0 and Overlord.UI.IsMouseOnJoin(f.rows) then
        Overlord.UI.RefreshJoinButtons(f.fights)
        return
    end
    if f.fightCount > 0 and Overlord.UI.IsMouseOnJoin(f.fights) then
        Overlord.UI.RefreshJoinButtons(f.fights)
        return
    end
    self:PaintFights(f)
    self:PaintList(f)
    self:LayoutText(f)
    -- (The names shown follow the line under the mouse.)
    for _, row in ipairs(f.fights) do
        if GameTooltip and row.hover:IsShown() and GameTooltip:GetOwner() == row.hover then self:PlaceTooltip(row.hover) end
    end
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
