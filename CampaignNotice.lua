-- CampaignNotice.lua (3.0.0): the great notice of the war campaign, once per account after the update.
-- The two painted maps of the War Room (WarTable.lua) as the war stands, under the crown of both sides and
-- over the battlefield of the ranking; three lessons below. Popups.lua opens it in the chain of a login.
--   * Nothing is made before it opens; painted every 2 s while open; no OnUpdate, no network.
Overlord = Overlord or {}
local CN = {}
Overlord.CampaignNotice = CN

local FRAME_W, FRAME_H, PAD = 980, 686, 28
local PANE_TOP, LESSONS_TOP, LESSON_H, ICON = 112, 536, 84, 46
local BEAT_SEC = 2
local RING, ROUND = "GarrMission_PortraitRing", "Interface\\CharacterFrame\\TempPortraitAlphaMask"
-- The capital of the other side, at the end of a road.
local ENEMY_CITY = { Alliance = 1454, Horde = 1455 }

local function Text(key) return (Overlord.L or {})[key] or "" end

local function Fancy(fs, size)
    local path = Overlord.UI.ResolveLocalizedFontPath and Overlord.UI.ResolveLocalizedFontPath(Fancy24Font, "Fonts\\MORPHEUS.TTF")
    if path then fs:SetFont(path, size, "") end
    fs:SetShadowOffset(2, -2)
    fs:SetShadowColor(0, 0, 0, 1)
end

-- The battlefield of the ranking behind everything (its foot: no bright sky), in the ranking's own light.
local function BuildGround(f)
    local solid = CreateFrame("Frame", nil, f)
    solid:SetPoint("TOPLEFT", 6, -6)
    solid:SetPoint("BOTTOMRIGHT", -6, 6)
    solid:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
    local fill = solid:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.03, 0.025, 0.02, 1)
    local art = Overlord.LeaderboardUI.Kit.KEYART
    if not art then return end
    local veil = CreateFrame("Frame", nil, f)
    veil:SetPoint("TOPLEFT", 10, -10)
    veil:SetPoint("BOTTOMRIGHT", -10, 10)
    veil:SetFrameLevel(f:GetFrameLevel() + 1)
    local tex = veil:CreateTexture(nil, "BACKGROUND")
    tex:SetAllPoints()
    tex:SetTexture(art.texture)
    local high = (FRAME_H - 20) / (FRAME_W - 20) * art.ratio
    tex:SetTexCoord(0, 1, math.max(0, 1 - high), 1)
    tex:SetBlendMode("ADD")
    tex:SetAlpha(art.alpha * 1.3)
end

-- A lesson: a round painting, its gold title and a sentence.
local function BuildLesson(f, i, texture, atlas)
    local K = Overlord.WarRoom.Kit
    local w = (FRAME_W - 2 * PAD) / 3
    local part = CreateFrame("Frame", nil, f)
    part:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + (i - 1) * w, -LESSONS_TOP)
    part:SetSize(w, LESSON_H)
    part:SetFrameLevel(f:GetFrameLevel() + 3)
    local art = part:CreateTexture(nil, "ARTWORK")
    art:SetSize(ICON - 8, ICON - 8)
    art:SetPoint("CENTER", part, "TOPLEFT", ICON / 2 + 2, -ICON / 2 - 6)
    if atlas then
        art:SetAtlas(atlas)
    else
        art:SetTexture(texture)
        art:SetTexCoord(0.06, 0.94, 0.06, 0.94)
        local mask = part:CreateMaskTexture()
        mask:SetAllPoints(art)
        mask:SetTexture(ROUND)
        art:AddMaskTexture(mask)
        local ring = part:CreateTexture(nil, "ARTWORK", nil, 1)
        ring:SetAtlas(RING)
        ring:SetSize(ICON, ICON)
        ring:SetPoint("CENTER", art, "CENTER", 0, -1)
    end
    local title = part:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    Fancy(title, 17)
    title:SetPoint("TOPLEFT", part, "TOPLEFT", ICON + 12, -4)
    title:SetWidth(w - ICON - 22)
    title:SetJustifyH("LEFT")
    title:SetTextColor(K.GOLD[1], K.GOLD[2], K.GOLD[3])
    title:SetText(Text("CAMPAIGN_NOTICE_T" .. i))
    local body = part:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    body:SetWidth(w - ICON - 22)
    body:SetJustifyH("LEFT")
    body:SetJustifyV("TOP")
    body:SetWordWrap(true)
    body:SetShadowOffset(1, -1)
    body:SetText(Text("CAMPAIGN_NOTICE_B" .. i))
end

-- One map after the other comes out of the dark.
local function Unveil(sheet, delay)
    if not sheet.CreateAnimationGroup then return nil end
    local group = sheet:CreateAnimationGroup()
    local alpha = group:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0)
    alpha:SetToAlpha(1)
    alpha:SetDuration(0.9)
    alpha:SetStartDelay(delay)
    alpha:SetSmoothing("OUT")
    if group.SetToFinalAlpha then group:SetToFinalAlpha(true) end
    return group
end

function CN:Create()
    if self.frame then return self.frame end
    local UI, WR, WT = Overlord.UI, Overlord.WarRoom, Overlord.WarTable
    if not (UI and WR and WR.Kit and WT and Overlord.LeaderboardUI and Overlord.LeaderboardUI.Kit) then return nil end
    local K = WR.Kit
    local f = CreateFrame("Frame", "OverlordCampaignNotice", UIParent, "BackdropTemplate")
    f:SetSize(FRAME_W, FRAME_H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 10)
    if UI.ApplyWoodDialogBackdrop then UI.ApplyWoodDialogBackdrop(f) end
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(50)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(frame) frame:StartMoving() end)
    f:SetScript("OnDragStop", function(frame) frame:StopMovingOrSizing() end)
    f:Hide()
    if UISpecialFrames then tinsert(UISpecialFrames, "OverlordCampaignNotice") end
    BuildGround(f)
    K.BuildPerksCrown(f)
    if UI.AttachOpenFade then UI.AttachOpenFade(f) end
    if UI.BindEscapeClose then UI.BindEscapeClose(f, function() f:Hide() end) end
    local close = UI.CreateWC3CloseButton and UI.CreateWC3CloseButton(f, function() f:Hide() end)
        or CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    close:SetFrameLevel(f:GetFrameLevel() + 10)
    local words = CreateFrame("Frame", nil, f)
    words:SetAllPoints()
    words:SetFrameLevel(f:GetFrameLevel() + 3)
    local title = words:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    Fancy(title, 34)
    title:SetPoint("TOP", f, "TOP", 0, -32)
    title:SetTextColor(K.GOLD[1], K.GOLD[2], K.GOLD[3])
    title:SetText(Text("CAMPAIGN_NOTICE_TITLE"))
    local lead = words:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    lead:SetPoint("TOP", title, "BOTTOM", 0, -12)
    lead:SetTextColor(K.SOFT[1], K.SOFT[2], K.SOFT[3])
    lead:SetShadowOffset(1, -1)
    lead:SetText(Text("CAMPAIGN_NOTICE_LEAD"))

    local pane = CreateFrame("Frame", nil, f)
    pane:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -PANE_TOP)
    pane:SetSize(FRAME_W - 2 * PAD, LESSONS_TOP - PANE_TOP)
    pane:SetFrameLevel(f:GetFrameLevel() + 3)
    WT:Build(pane, FRAME_W - 2 * PAD, 34, 0)
    f.pane, f.unveil = pane, {}
    for i, sheet in ipairs(pane.sheets) do f.unveil[i] = Unveil(sheet, 0.25 + (i - 1) * 0.5) end

    local faction = Overlord.PlayerFaction == "Horde" and "Horde" or "Alliance"
    BuildLesson(f, 1, "Interface\\Icons\\Ability_DualWield")
    BuildLesson(f, 2, nil, WT.BANNER[faction])
    BuildLesson(f, 3, Overlord.CampaignUI.HEAD_ART[ENEMY_CITY[faction]])

    local go = UI.CreateWC3Button(f, 200, 32, Text("CAMPAIGN_NOTICE_GO"), function() f:Hide() end)
    go:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -8, 24)
    local room = UI.CreateWC3Button(f, 200, 32, Text("WR_TITLE"), function()
        f:Hide()
        WR:Show()
    end)
    room:SetPoint("BOTTOMLEFT", f, "BOTTOM", 8, 24)
    for _, button in ipairs({ go, room }) do button:SetFrameLevel(f:GetFrameLevel() + 6) end

    f:SetScript("OnHide", function()
        CN:StopTicker()
        local after = CN.after
        CN.after = nil
        if after then after() end
    end)
    self.frame = f
    return f
end

function CN:StopTicker()
    if self.ticker then self.ticker:Cancel() self.ticker = nil end
end

function CN:Paint()
    Overlord.WarTable:Paint(self.frame.pane, Overlord.WarRoom:BuildVictoryRows(), { threats = {}, chances = {} })
end

function CN:IsShown() return self.frame ~= nil and self.frame:IsShown() end

-- after: called once it is closed. Returns whether it opened.
function CN:Show(after)
    if Overlord.InstanceSuspended then return false end
    local f = self:Create()
    if not f then return false end
    self:Paint()
    local scale = Overlord.UI.GetEffectiveUiScale and Overlord.UI:GetEffectiveUiScale() or 1
    local high, wide = UIParent:GetHeight() or 0, UIParent:GetWidth() or 0
    if high > 100 then scale = math.min(scale, (high - 60) / FRAME_H) end
    if wide > 100 then scale = math.min(scale, (wide - 24) / FRAME_W) end
    f:SetScale(scale)
    self.after = after
    f:Show()
    for _, group in pairs(f.unveil) do group:Stop() group:Play() end
    if Overlord.PlayAddonSound then Overlord:PlayAddonSound("faction_call") end
    self:StopTicker()
    self.ticker = C_Timer.NewTicker(BEAT_SEC, function()
        if Overlord.InstanceSuspended then f:Hide() elseif f:IsShown() then pcall(CN.Paint, CN) else CN:StopTicker() end
    end)
    return true
end

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["CampaignNotice.lua"] = function() return { CN = CN } end
