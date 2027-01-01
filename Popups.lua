-- Popups.lua - Dialogues WC3 (annonces one-shot au login, etc.)
Overlord = Overlord or {}
Overlord.Popups = {}

local L = Overlord.L

-- Palette Human (or UI) - titre popup uniquement
local GOLD = { 0.85, 0.68, 0.20 }
local TUTORIAL_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local WELCOME_BOOK_ICON_SIZE = 44
local WELCOME_BOOK_ICON_GAP = 10
local WELCOME_FACTION_SEAL_SIZE = 52
local WELCOME_FACTION_SEAL_ATLAS = {
    Alliance = "Quest-Alliance-WaxSeal",
    Horde    = "Quest-Horde-WaxSeal",
}
local WELCOME_POPUP_ID = "welcome_first_install"
local FOREVER_LAUNCH_POPUP_ID = "forever_launch_1_0_0"
local FEATURED_FRONT_POPUP_ID = "daily_featured_front"
-- Vrais atlas Blizzard du systeme PlayerChoiceFrame (Interface\AddOns\Blizzard_PlayerChoice) :
-- "Header" = blason a ailes au-dessus du cadre, "TitleLeft/Right/Middle" = ruban 3 pieces.
-- Memes noms que le jeu utilise pour ses propres choix Alliance/Horde ("War Mode", etc.).
local FEATURED_FACTION_HEADER_ATLAS = {
    Alliance = "UI-Frame-Alliance-Header",
    Horde    = "UI-Frame-Horde-Header",
}
local FEATURED_FACTION_HEADER_YOFFSET = {
    Alliance = -48,
    Horde    = -55,
}
-- Atlas Horde plus large que l'Alliance : reduire pour aligner visuellement le panneau.
local FEATURED_FACTION_HEADER_SCALE = {
    Horde = 0.80,
}
local FEATURED_FACTION_TITLE_ATLAS = {
    Alliance = { left = "UI-Frame-Alliance-TitleLeft", right = "UI-Frame-Alliance-TitleRight", middle = "_UI-Frame-Alliance-TitleMiddle" },
    Horde    = { left = "UI-Frame-Horde-TitleLeft", right = "UI-Frame-Horde-TitleRight", middle = "_UI-Frame-Horde-TitleMiddle" },
}
local FEATURED_FRONT_PANEL_WIDTH = 300
local FEATURED_FRONT_TOGGLE_W = 20
local FEATURED_FRONT_TOGGLE_H = 52
-- Chevauchement de l'onglet sur le bord gauche du main (reliure livre).
local FEATURED_FRONT_SPINE_OVERLAP = 1
local FEATURED_FRONT_LAYOUT_VERSION = 60
local FEATURED_FRONT_ACTIVITY_ROW_H = 18
local FEATURED_FRONT_ACTIVITY_ROW_GAP = 3
local FEATURED_FRONT_ACTIVITY_MAX_ROWS = 12
local FEATURED_FRONT_ACTIVITY_VISIBLE_ROWS = 5
local FEATURED_FRONT_ACTIVITY_TITLE_H = 28
local FEATURED_FRONT_ACTIVITY_BOTTOM_PAD = 8
local FEATURED_FRONT_BODY_ACTIVITY_GAP = 10
local NEXT_OBJECTIVE_DETAILS_GAP = 8
local FEATURED_FRONT_BOTTOM_PAD = 16
local FEATURED_FRONT_ACTIVITY_RAIL_W = 24
local FEATURED_FRONT_FOOTER_GAP = 10
local FEATURED_FRONT_ACTIONS_GAP = 8
local FEATURED_FRONT_ACTIVITY_ICON = 14
local FEATURED_FRONT_ACTIVITY_STAR = 10
local FEATURED_FRONT_ACTIVITY_JOIN_W = 24
local FEATURED_FRONT_ACTIVITY_TITLE_ICON = "Bonus-Icon-PVP"
local FEATURED_FRONT_ACTIVITY_STAR_ATLAS = "QuestDailyIcon"
local FEATURED_FRONT_ART_HEIGHT = 112
local FEATURED_FRONT_TOP_Y = -18
local PANEL_LINK = "addon:Overlord:panel"

local function IsPanelAddonLink(link)
    if Overlord.UI and Overlord.UI.IsPanelAddonLink then
        return Overlord.UI:IsPanelAddonLink(link)
    end
    return type(link) == "string" and link == PANEL_LINK
end

local function OnPopupHyperlinkClick(_, link, _, button)
    if not IsPanelAddonLink(link) then return end
    if Overlord.UI and Overlord.UI.OpenPanelFromLink then
        Overlord.UI:OpenPanelFromLink(button)
    end
end

-- Hyperliens : SetHyperlinksEnabled sur le panneau parent du FontString (pas seulement le FS).
local function SetupDialogHyperlinks(f)
    if not f or not f.bodyPanel or not f.bodyFs then return end
    if Overlord.UI and Overlord.UI.EnsureAddonLinkHandlers then
        Overlord.UI:EnsureAddonLinkHandlers()
    end
    local panel = f.bodyPanel
    if panel.SetHyperlinksEnabled then
        panel:SetHyperlinksEnabled(true)
    end
    if f.SetHyperlinksEnabled then
        f:SetHyperlinksEnabled(true)
    end
    panel:EnableMouse(true)
    panel:SetScript("OnHyperlinkClick", OnPopupHyperlinkClick)
    panel:SetScript("OnHyperlinkEnter", function(_, link)
        if IsPanelAddonLink(link) then
            SetCursor("Interface\\Cursor\\Point")
        end
    end)
    panel:SetScript("OnHyperlinkLeave", function()
        ResetCursor()
    end)
end

local dialogFrame = nil
local featuredFrontFrame = nil
local featuredFrontToggleBtn = nil
local pendingSeenId = nil
local pendingLoginChain = false
local loginAnnouncements = {}

-- La beta peut ecrire OverlordDB sans le recharger. Sans etat precedent fiable,
-- les annonces automatiques reviendraient a chaque connexion ou /reload.
local function CanAutoShowPersistentPopup()
    return Overlord.SavedVariablesLoadedAtLogin ~= false
end

-- ---------------------------------------------------------------------------
-- Persistance (une fois par id de popup)
-- ---------------------------------------------------------------------------

-- Compatibilite avec les anciens flags numeriques ; les nouveaux sont booleens.
local function PopupValueSeen(v)
    return v == true or v == 1
end

function Overlord.Popups:HasSeen(id)
    if not id or not OverlordDB or not OverlordDB.config then return true end
    local seen = OverlordDB.config.popupsSeen
    if seen and PopupValueSeen(seen[id]) then return true end
    return false
end

function Overlord.Popups:MarkSeen(id)
    if not id or not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.popupsSeen = OverlordDB.config.popupsSeen or {}
    -- Boolean, pas 1 : c'est le test Retail (seen[id] == true).
    OverlordDB.config.popupsSeen[id] = true
end

function Overlord.Popups:PersistSeenFlags()
    if not OverlordDB or not OverlordDB.config or not OverlordDB.config.popupsSeen then return end
    for id, v in pairs(OverlordDB.config.popupsSeen) do
        if v == 1 then
            OverlordDB.config.popupsSeen[id] = true
        end
    end
end

-- The calendar day when the week is known (it turns at the region's reset hour), else the PC's.
local function FeaturedDayKey()
    local fronts = Overlord.Fronts
    local day = fronts and fronts.GetDayTurn and fronts:GetDayTurn()
    return day and "front" .. day or date("%Y%m%d", time())
end

function Overlord.Popups:HasShownFeaturedFrontToday()
    if not FEATURED_FRONT_POPUP_ID or not OverlordDB or not OverlordDB.config then return true end
    local dayKey = FeaturedDayKey()
    local daily = OverlordDB.config.popupsDailyShown
    return daily and daily[FEATURED_FRONT_POPUP_ID] == dayKey
end

function Overlord.Popups:MarkFeaturedFrontShownToday()
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.popupsDailyShown = OverlordDB.config.popupsDailyShown or {}
    OverlordDB.config.popupsDailyShown[FEATURED_FRONT_POPUP_ID] = FeaturedDayKey()
end

-- Ecrit le flag one-shot des que la popup est affichee, pas a la
-- fermeture : un /reload pendant l'affichage perdait sinon popupsSeen.
function Overlord.Popups:CommitPendingPopupMark()
    if not pendingSeenId then return end
    self:MarkSeen(pendingSeenId)
end

-- Conserver les identifiants deja vus lors des mises a jour de l'addon.
local function MigrateLegacyPopupFlags()
    if not OverlordDB or not OverlordDB.config then return end
    local cfg = OverlordDB.config
    if cfg.announceSeen then
        cfg.popupsSeen = cfg.popupsSeen or {}
        for k, v in pairs(cfg.announceSeen) do
            if v then
                cfg.popupsSeen[k] = true
            end
        end
        cfg.announceSeen = nil
    end
    if Overlord.Popups and Overlord.Popups.PersistSeenFlags then
        Overlord.Popups:PersistSeenFlags()
    end
    -- 2.0 : le rapport de bataille est retire ; ses marques sauvegardees partent.
    if cfg.popupsDailyShown then
        cfg.popupsDailyShown.daily_guild_kills = nil
        cfg.popupsDailyShown.daily_battle_report = nil
        cfg.popupsDailyShown.weekly_battle_report = nil
    end
end

-- ---------------------------------------------------------------------------
-- Dialogues WC3
-- ---------------------------------------------------------------------------

local function HideDialog()
    if dialogFrame then dialogFrame:Hide() end
end

local function GetWelcomePopupTitle()
    if Overlord.PlayerFaction == "Horde" then
        return L.POPUP_WELCOME_TITLE_HORDE
    end
    return L.POPUP_WELCOME_TITLE_ALLIANCE
end

local function GetWelcomePopupBody()
    local name = Overlord and Overlord.SafeUnitName and select(1, Overlord:SafeUnitName("player"))
    if not name or name == "" then
        name = L.POPUP_WELCOME_NAME_FALLBACK or "Champion"
    end
    return string.format(L.POPUP_WELCOME_BODY or "", name)
end

-- Sceau de cire Blizzard (faction du joueur qui consulte la popup).
local function ApplyViewerFactionSeal(tex)
    if not tex then return false end
    local fac = Overlord.PlayerFaction or UnitFactionGroup("player")
    local atlas = WELCOME_FACTION_SEAL_ATLAS[fac]
    if not atlas or not tex.SetAtlas then
        tex:Hide()
        return false
    end
    tex:SetAtlas(atlas, true)
    tex:SetAlpha(0.92)
    tex:Show()
    return true
end

local function PlaceFactionSealOnPanel(f)
    if not f or not f.factionSeal or not f.bodyPanel then return end
    f.factionSeal:ClearAllPoints()
    f.factionSeal:SetPoint("CENTER", f.bodyPanel, "RIGHT", -30, 2)
end

local function ApplyDialogLayout(mode)
    local f = dialogFrame
    if not f or not f.bodyPanel or not f.bodyFs or not f.okBtn then return end
    if f._dialogLayoutMode == mode then return end
    f._dialogLayoutMode = mode
    if mode == "welcome" then
        if f.warningIcon then f.warningIcon:Hide() end
        f:SetSize(420, 210)
        if f.bodyPanel then f.bodyPanel:SetSize(388, 96) end
        if f.bookIcon then f.bookIcon:Show() end
        if f.guideBtn then f.guideBtn:Show() end
        if f.factionSeal then
            f.factionSeal:SetSize(WELCOME_FACTION_SEAL_SIZE, WELCOME_FACTION_SEAL_SIZE)
            ApplyViewerFactionSeal(f.factionSeal)
        end
        f.bodyFs:ClearAllPoints()
        f.bodyFs:SetPoint("TOPLEFT", f.bodyPanel, "TOPLEFT", 68, -10)
        f.bodyFs:SetPoint("BOTTOMRIGHT", f.bodyPanel, "BOTTOMRIGHT", -58, 10)
        if f.bookIcon then
            -- Un seul ancrage CENTER : TOP+BOTTOM etirait la texture malgre SetSize.
            f.bookIcon:SetSize(WELCOME_BOOK_ICON_SIZE, WELCOME_BOOK_ICON_SIZE)
            f.bookIcon:ClearAllPoints()
            f.bookIcon:SetPoint(
                "CENTER", f.bodyFs, "LEFT",
                -(WELCOME_BOOK_ICON_GAP + WELCOME_BOOK_ICON_SIZE / 2), 0
            )
        end
        PlaceFactionSealOnPanel(f)
        f.okBtn:ClearAllPoints()
        f.guideBtn:ClearAllPoints()
        f.guideBtn:SetPoint("TOPRIGHT", f.bodyPanel, "BOTTOM", -4, -10)
        f.okBtn:SetPoint("TOPLEFT", f.bodyPanel, "BOTTOM", 4, -10)
    elseif mode == "warning" then
        f:SetSize(420, 200)
        f.bodyPanel:SetSize(388, 96)
        if f.bookIcon then f.bookIcon:Hide() end
        if f.factionSeal then f.factionSeal:Hide() end
        if f.guideBtn then f.guideBtn:Hide() end
        f.warningIcon:Show()
        f.bodyFs:ClearAllPoints()
        f.bodyFs:SetPoint("TOPLEFT", f.bodyPanel, "TOPLEFT", 68, -8)
        f.bodyFs:SetPoint("BOTTOMRIGHT", f.bodyPanel, "BOTTOMRIGHT", -14, 8)
        f.bodyFs:SetJustifyV("MIDDLE")
        f.okBtn:ClearAllPoints()
        f.okBtn:SetPoint("TOP", f.bodyPanel, "BOTTOM", 0, -10)
    elseif mode == "factionSeal" then
        if f.warningIcon then f.warningIcon:Hide() end
        f:SetSize(420, 200)
        if f.bodyPanel then f.bodyPanel:SetSize(388, 96) end
        if f.bookIcon then f.bookIcon:Hide() end
        if f.guideBtn then f.guideBtn:Hide() end
        if f.factionSeal then
            f.factionSeal:SetSize(WELCOME_FACTION_SEAL_SIZE, WELCOME_FACTION_SEAL_SIZE)
            ApplyViewerFactionSeal(f.factionSeal)
            f.factionSeal:Show()
        end
        f.bodyFs:ClearAllPoints()
        f.bodyFs:SetPoint("TOPLEFT", f.bodyPanel, "TOPLEFT", 14, -8)
        f.bodyFs:SetPoint("BOTTOMRIGHT", f.bodyPanel, "BOTTOMRIGHT", -58, 8)
        f.bodyFs:SetJustifyV("MIDDLE")
        PlaceFactionSealOnPanel(f)
        f.okBtn:ClearAllPoints()
        f.okBtn:SetPoint("TOP", f.bodyPanel, "BOTTOM", 0, -10)
    elseif mode == "patchNotes" then
        if f.warningIcon then f.warningIcon:Hide() end
        -- Notes de patch (one-shot login) : panneau haut, texte centre verticalement.
        f:SetSize(420, 380)
        if f.bodyPanel then f.bodyPanel:SetSize(388, 276) end
        if f.bookIcon then f.bookIcon:Hide() end
        if f.guideBtn then f.guideBtn:Hide() end
        if f.factionSeal then
            f.factionSeal:SetSize(WELCOME_FACTION_SEAL_SIZE, WELCOME_FACTION_SEAL_SIZE)
            ApplyViewerFactionSeal(f.factionSeal)
            f.factionSeal:Show()
        end
        f.bodyFs:ClearAllPoints()
        -- (The text stops before the wax seal.)
        f.bodyFs:SetPoint("TOPLEFT", f.bodyPanel, "TOPLEFT", 12, -6)
        f.bodyFs:SetPoint("BOTTOMRIGHT", f.bodyPanel, "BOTTOMRIGHT", -84, 6)
        f.bodyFs:SetJustifyV("MIDDLE")
        PlaceFactionSealOnPanel(f)
        f.okBtn:ClearAllPoints()
        f.okBtn:SetPoint("TOP", f.bodyPanel, "BOTTOM", 0, -10)
    else
        if f.warningIcon then f.warningIcon:Hide() end
        f:SetSize(420, 200)
        if f.bodyPanel then f.bodyPanel:SetSize(388, 96) end
        if f.bookIcon then f.bookIcon:Hide() end
        if f.factionSeal then f.factionSeal:Hide() end
        if f.guideBtn then f.guideBtn:Hide() end
        f.bodyFs:ClearAllPoints()
        f.bodyFs:SetPoint("TOPLEFT", f.bodyPanel, "TOPLEFT", 14, -8)
        f.bodyFs:SetPoint("BOTTOMRIGHT", f.bodyPanel, "BOTTOMRIGHT", -14, 8)
        f.okBtn:ClearAllPoints()
        f.okBtn:SetPoint("TOP", f.bodyPanel, "BOTTOM", 0, -10)
    end
end

local function EnsureDialogFrame()
    if dialogFrame then
        SetupDialogHyperlinks(dialogFrame)
        return dialogFrame
    end

    local f = CreateFrame("Frame", "OverlordPopupDialog", UIParent, "BackdropTemplate")
    if Overlord.UI.AttachOpenFade then Overlord.UI.AttachOpenFade(f) end
    f:SetSize(420, 200)
    f:SetPoint("CENTER")
    Overlord.UI.ApplyWoodDialogBackdrop(f)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(6000)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    f:SetClampedToScreen(true)
    f:Hide()

    -- No full-screen click blocker any more: like Blizzard windows, the dialog
    -- leaves the world usable (a mouse-enabled overlay over UIParent stopped
    -- right-drag camera look while a dialog was open). It still closes with its
    -- button, the cross or Escape.

    f:SetScript("OnShow", function(self)
        if not self._skipPanelOpenSound and Overlord.PlayPanelOpenSound then
            Overlord:PlayPanelOpenSound()
        end
        self._skipPanelOpenSound = nil
        -- Re-scaling re-lays out the window: only when the scale really changed.
        local scale = (Overlord.UI and Overlord.UI.GetEffectiveUiScale and Overlord.UI:GetEffectiveUiScale()) or 1
        if math.abs((self:GetScale() or 1) - scale) > 0.001 then self:SetScale(scale) end
    end)
    f:SetScript("OnHide", function(self)
        if pendingSeenId then
            Overlord.Popups:CommitPendingPopupMark()
            pendingSeenId = nil
        end
        -- File d'attente login : popup suivante apres Compris / croix / Echap.
        if pendingLoginChain then
            pendingLoginChain = false
            C_Timer.After(0.05, function()
                if dialogFrame and dialogFrame:IsShown() then return end
                -- (The daily panel gave way to these windows at login: its turn after the last one.)
                if Overlord.Popups and Overlord.Popups.TryShowNextLoginAnnouncement
                    and not Overlord.Popups:TryShowNextLoginAnnouncement() then
                    Overlord.Popups:TryShowFeaturedFrontOnLogin()
                end
            end)
        end
        if Overlord.PlayPanelCloseSound then Overlord:PlayPanelCloseSound() end
    end)

    f.titleFs = f:CreateFontString(nil, "OVERLAY", "Fancy24Font")
    f.titleFs:SetPoint("TOP", 0, -16)
    f.titleFs:SetWidth(388)
    f.titleFs:SetJustifyH("CENTER")
    f.titleFs:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    f.titleFs:SetShadowOffset(2, -2)

    f.bodyPanel = Overlord.UI.CreateWC3SubPanel(f, 388, 96)
    f.bodyPanel:SetPoint("TOP", 0, -48)

    f.bodyFs = f.bodyPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.bodyFs:SetPoint("TOPLEFT", f.bodyPanel, "TOPLEFT", 14, -8)
    f.bodyFs:SetPoint("BOTTOMRIGHT", f.bodyPanel, "BOTTOMRIGHT", -14, 8)
    f.bodyFs:SetJustifyH("CENTER")
    f.bodyFs:SetJustifyV("MIDDLE")
    f.bodyFs:SetWordWrap(true)

    f.bookIcon = f.bodyPanel:CreateTexture(nil, "ARTWORK")
    f.bookIcon:SetSize(WELCOME_BOOK_ICON_SIZE, WELCOME_BOOK_ICON_SIZE)
    f.bookIcon:SetTexture(TUTORIAL_ICON)
    f.bookIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.bookIcon:Hide()

    f.warningIcon = f.bodyPanel:CreateTexture(nil, "ARTWORK")
    f.warningIcon:SetSize(42, 42)
    f.warningIcon:SetPoint("LEFT", f.bodyPanel, "LEFT", 14, 0)
    f.warningIcon:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
    f.warningIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.warningIcon:Hide()

    f.factionSeal = f.bodyPanel:CreateTexture(nil, "ARTWORK")
    f.factionSeal:SetDrawLayer("ARTWORK", 1)
    f.factionSeal:Hide()

    f.guideBtn = Overlord.UI.CreateWC3Button(f, 168, 28, L.POPUP_WELCOME_GUIDE_BTN or L.GUIDE_BAR_LABEL, function()
        if Overlord.Popups and Overlord.Popups.ShowQuickGuide then
            Overlord.Popups:ShowQuickGuide()
        end
        HideDialog()
    end)
    f.guideBtn:Hide()

    f.okBtn = Overlord.UI.CreateWC3Button(f, 140, 28, L.POPUP_OK or L.EXPORT_CLOSE or "OK", HideDialog)
    f.okBtn:SetPoint("TOP", f.bodyPanel, "BOTTOM", 0, -10)

    Overlord.UI.CreateWC3CloseButton(f, HideDialog)
        :SetPoint("TOPRIGHT", -8, -8)

    Overlord.UI.BindEscapeClose(f, HideDialog)

    dialogFrame = f
    SetupDialogHyperlinks(f)
    return f
end

-- ---------------------------------------------------------------------------
-- Guide rapide (pages multiples, reouvrable - pas de MarkSeen)
-- ---------------------------------------------------------------------------

local quickGuideFrame = nil
local quickGuidePage = 1
local GUIDE_PAGE_COUNT = 3
-- Cadre en bois du classement : bordure epaisse, d'ou les marges interieures.
local GUIDE_FRAME_W, GUIDE_FRAME_H, GUIDE_FRAME_PAD = 560, 580, 26

local function HideQuickGuide()
    if quickGuideFrame then quickGuideFrame:Hide() end
end

local GUIDE_MINE_ATLAS = "Warfronts-FieldMapIcons-Empty-Mine"

-- 1.7.1 : le guide se lit en listes courtes. Chaque section a une icone (icones
-- Blizzard deja utilisees par Overlord, ou atlas de la carte) ; une ligne qui commence
-- par "- " devient une puce doree, et les commandes /ov ... ressortent en bleu clair.
local GUIDE_ICON_SIZE = 22
local GUIDE_BULLET = "  |cFFFFD100\226\128\162|r "
local GUIDE_COMMANDS = { show = true, guide = true, network = true, relay = true, lb = true,
    map = true, sync = true, guildkills = true, groups = true }

local function GuideIconMarkup(icon)
    if type(icon) ~= "string" or icon == "" then return "" end
    -- Deja une balise de texture (crane Most Wanted, construit par son module).
    if icon:sub(1, 2) == "|T" then return icon .. " " end
    if icon:find("\\Icons\\", 1, true) then
        -- Icones carrees : rogner le bord gris (5..59 sur 64) comme les boutons d'action.
        return string.format("|T%s:%d:%d:0:0:64:64:5:59:5:59|t ", icon, GUIDE_ICON_SIZE, GUIDE_ICON_SIZE)
    elseif icon:find("\\", 1, true) then
        -- Autres textures (logo Overlord) : entieres.
        return string.format("|T%s:%d:%d|t ", icon, GUIDE_ICON_SIZE, GUIDE_ICON_SIZE)
    end
    return string.format("|A:%s:%d:%d|a ", icon, GUIDE_ICON_SIZE, GUIDE_ICON_SIZE)
end

local function FormatGuideBody(body)
    local out = {}
    for line in (body .. "\n"):gmatch("(.-)\n") do
        if line:sub(1, 2) == "- " then
            line = GUIDE_BULLET .. line:sub(3)
        end
        out[#out + 1] = line
    end
    local text = table.concat(out, "\n")
    -- Commandes en or (/ov xxx et /pvp) ; les codes |c, |T et |A n'ont pas de "/".
    -- Seules les vraies sous-commandes : "/ov seul", "/ov alone" restent en blanc.
    text = text:gsub("/ov (%a+)", function(word)
        if GUIDE_COMMANDS[word] then return "|cFFFFD100/ov " .. word .. "|r" end
    end)
    text = text:gsub("(/pvp)", "|cFFFFD100%1|r")
    return text
end

local function FormatGuideSection(sectionTitle, body, icon)
    if not body or body == "" then return "" end
    body = FormatGuideBody(body)
    if sectionTitle and sectionTitle ~= "" then
        return string.format("%s|cFFFFD100%s|r\n%s", GuideIconMarkup(icon), sectionTitle, body)
    end
    return body
end

local function FactionGuideIcon(alliance, horde)
    return (Overlord.PlayerFaction == "Horde") and horde or alliance
end

local function JoinGuideSections(...)
    local parts = {}
    for i = 1, select("#", ...) do
        local block = select(i, ...)
        if block and block ~= "" then
            parts[#parts + 1] = block
        end
    end
    return table.concat(parts, "\n\n")
end

local function BuildResourceGuideIconLines(database, atlas)
    local lines = {}
    if not database or not atlas or atlas == "" then return "" end
    for _, entry in ipairs(database) do
        local name = entry.name or entry.id or "?"
        lines[#lines + 1] = string.format("|A:%s:18:18|a |cFFFFD100%s|r", atlas, name)
    end
    return table.concat(lines, "\n")
end

local function FormatGuideResourceBody(bodyFmt, database, atlas)
    if not bodyFmt or bodyFmt == "" then return "" end
    local icons = BuildResourceGuideIconLines(database, atlas)
    local pos = bodyFmt:find("%s", 1, true)
    if not pos then return bodyFmt end
    return bodyFmt:sub(1, pos - 1) .. icons .. bodyFmt:sub(pos + 2)
end

local function BuildGuildKeepGuideSection()
    if not L.GUIDE_SECTION_GUILD_KEEP or not L.GUIDE_GUILD_KEEP_BODY then return "" end
    local gk = Overlord.GuildKeep
    local site = gk and gk.GetDefaultSite and gk:GetDefaultSite()
    local capMin = math.floor(((gk and gk.GetDefaultHoldTimeRequired
        and gk:GetDefaultHoldTimeRequired(nil, site)) or (site and site.holdTimeRequired) or 900) / 60)
    local iconLine = string.format("%s %s   %s %s   %s %s",
        "|A:Warfronts-BaseMapIcons-Empty-MainHall:18:18|a", L.GUILD_KEEP_NEUTRAL or "Unclaimed",
        "|A:Warfronts-BaseMapIcons-Alliance-MainHall:18:18|a", L.THE_ALLIANCE or "Alliance",
        "|A:Warfronts-BaseMapIcons-Horde-MainHall:18:18|a", L.THE_HORDE or "Horde")
    local body = string.format(L.GUIDE_GUILD_KEEP_BODY, iconLine, capMin)
    return FormatGuideSection(L.GUIDE_SECTION_GUILD_KEEP, body, "Warfronts-BaseMapIcons-Empty-MainHall")
end

local GUIDE_PAGE_TITLES = {
    function() return L.GUIDE_PAGE1_TITLE end,
    function() return L.GUIDE_PAGE2_TITLE end,
    function() return L.GUIDE_PAGE3_TITLE end,
}

local function BuildQuickGuidePageBody(page)
    if page == 1 then
        local travel = (Overlord.PlayerFaction == "Horde") and L.GUIDE_TRAVEL_HORDE or L.GUIDE_TRAVEL_ALLIANCE
        -- Icones reprises de l'endroit ou l'addon montre deja la meme chose : objectif de
        -- la carte, icone JcJ de l'activite recente, badge de layer, logo Overlord, Options.
        return JoinGuideSections(
            FormatGuideSection(L.GUIDE_SECTION_TRAVEL, travel, "Interface\\Icons\\INV_Misc_Map_01"),
            FormatGuideSection(L.GUIDE_SECTION_RULES, L.GUIDE_RULES_BODY, "Bonus-Icon-PVP"),
            FormatGuideSection(L.GUIDE_SECTION_PROGRESS, L.GUIDE_PROGRESS_BODY,
                (Overlord.Zones and Overlord.Zones.OBJECTIVE_NEUTRAL_ATLAS) or "Warfronts-FieldMapIcons-Empty-Banner"),
            FormatGuideSection(L.GUIDE_SECTION_SHARD, L.GUIDE_SHARD_BODY, "Interface\\Icons\\Spell_Arcane_PortalShattrath"),
            FormatGuideSection(L.GUIDE_SECTION_PANEL, L.GUIDE_PANEL_BODY, "Interface\\AddOns\\Overlord\\Textures\\overlord_minimap"),
            FormatGuideSection(L.GUIDE_SECTION_OPTIONS, L.GUIDE_OPTIONS_BODY, "Interface\\Icons\\INV_Misc_Gear_01")
        )
    end
    if page == 2 then
        local goldBody = FormatGuideResourceBody(L.GUIDE_GOLD_BODY, Overlord.MineDatabase, GUIDE_MINE_ATLAS)
        return JoinGuideSections(
            -- Attaquer (bouton de la carte Prochain objectif), capitale de la carte, coin,
            -- etoile des fronts ouverts.
            FormatGuideSection(L.GUIDE_SECTION_CONTEST, L.GUIDE_CONTEST_BODY,
                "Interface\\Icons\\Ability_Warrior_OffensiveStance"),
            FormatGuideSection(L.GUIDE_SECTION_SIEGE, L.GUIDE_SIEGE_BODY,
                FactionGuideIcon("Warfronts-BaseMapIcons-Alliance-MainHall", "Warfronts-BaseMapIcons-Horde-MainHall")),
            FormatGuideSection(L.GUIDE_SECTION_GOLD, goldBody, "Interface\\Icons\\INV_Ingot_Platinum"),
            FormatGuideSection(L.GUIDE_SECTION_FEATURED, L.GUIDE_FEATURED_BODY, "QuestDailyIcon")
        )
    end
    if page == 3 then
        return JoinGuideSections(
            BuildGuildKeepGuideSection(),
            FormatGuideSection(L.GUIDE_SECTION_OUTPOST, L.GUIDE_OUTPOST_BODY, "Warfronts-BaseMapIcons-Empty-Tower"),
            -- Banniere du bouton Appel aux armes, crane Most Wanted, casque du bouton classement.
            FormatGuideSection(L.GUIDE_SECTION_FACTION_CALL, L.GUIDE_FACTION_CALL_BODY,
                FactionGuideIcon("Interface\\Icons\\INV_BannerPVP_02", "Interface\\Icons\\INV_BannerPVP_01")),
            -- Icon of the PvP Groups grid button.
            FormatGuideSection(L.GUIDE_SECTION_GROUPS, L.GUIDE_GROUPS_BODY,
                "Interface\\Icons\\INV_Misc_GroupNeedMore"),
            FormatGuideSection(L.GUIDE_SECTION_ALERTS, L.GUIDE_ALERTS_BODY,
                Overlord.MostWanted.SkullMarkup(GUIDE_ICON_SIZE)),
            FormatGuideSection(L.GUIDE_SECTION_TOOLS, L.GUIDE_TOOLS_BODY, "Interface\\Icons\\INV_Helmet_08"),
            -- Insigne du quatrieme rang (les epees croisees) : le logo Overlord sert deja au panneau.
            FormatGuideSection(L.GUIDE_SECTION_RANKS, L.GUIDE_RANKS_BODY,
                "|T" .. Overlord.Ranks:GetRankIcon(4) .. ":" .. GUIDE_ICON_SIZE .. ":" .. GUIDE_ICON_SIZE .. "|t")
        )
    end
    return ""
end

-- Corps du guide mis en cache par page (evite parcours MineDatabase a chaque flip).
local cachedGuideBody = {}
local cachedGuideBodyLocale = nil
local cachedGuideScrollHeights = {}

local function GetQuickGuidePageBody(page)
    -- (2.0.2: the pages read whether the truce is retired; a session that crosses that
    -- moment builds them again.)
    local retired = Overlord.Zones and Overlord.Zones.IsTruceRetired and Overlord.Zones:IsTruceRetired() or false
    local localeKey = (GetLocale and GetLocale() or "enUS") .. ":" .. tostring(retired)
    if cachedGuideBodyLocale ~= localeKey then
        cachedGuideBody = {}
        cachedGuideScrollHeights = {}
        cachedGuideBodyLocale = localeKey
    end
    if not cachedGuideBody[page] then
        cachedGuideBody[page] = BuildQuickGuidePageBody(page)
        cachedGuideScrollHeights[page] = nil
    end
    return cachedGuideBody[page]
end

-- Titre = nom de la page seul (une ligne dans le cadre en bois, meme en allemand) ;
-- "Tutoriel · Page x / 3" passe sur la ligne en dessous.
local function GetQuickGuideWindowTitle(page)
    local pageTitle = GUIDE_PAGE_TITLES[page] and GUIDE_PAGE_TITLES[page]() or ""
    if pageTitle and pageTitle ~= "" then return pageTitle end
    return L.GUIDE_TITLE or "Tutorial"
end

local function SetupQuickGuideHyperlinks(f)
    if not f or not f.scrollChild then return end
    if Overlord.UI and Overlord.UI.EnsureAddonLinkHandlers then
        Overlord.UI:EnsureAddonLinkHandlers()
    end
    local panel = f.scrollChild
    if panel.SetHyperlinksEnabled then
        panel:SetHyperlinksEnabled(true)
    end
    panel:EnableMouse(true)
    panel:SetScript("OnHyperlinkClick", OnPopupHyperlinkClick)
    panel:SetScript("OnHyperlinkEnter", function(_, link)
        if IsPanelAddonLink(link) then
            SetCursor("Interface\\Cursor\\Point")
        end
    end)
    panel:SetScript("OnHyperlinkLeave", function()
        ResetCursor()
    end)
end

local function PaintQuickGuide()
    if not quickGuideFrame then return end
    local page = quickGuidePage
    local titleFs = quickGuideFrame.titleFs
    titleFs:SetFontObject("Fancy24Font")
    titleFs:SetText(GetQuickGuideWindowTitle(page))
    -- Titre long (es / de) : police plus petite plutot que coupe.
    if (titleFs:GetStringWidth() or 0) > (titleFs:GetWidth() or 0) then
        titleFs:SetFontObject("GameFontNormalLarge")
    end
    -- SetFontObject reprend couleur et ombre de la police : les reposer.
    titleFs:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    titleFs:SetShadowOffset(1, -1)
    titleFs:SetShadowColor(0, 0, 0, 0.6)
    if quickGuideFrame.pageFs then
        quickGuideFrame.pageFs:SetText((L.GUIDE_TITLE or "Tutorial") .. " · "
            .. string.format(L.GUIDE_PAGE_INDICATOR or "Page %d / %d", page, GUIDE_PAGE_COUNT))
    end
    quickGuideFrame.bodyFs:SetText(GetQuickGuidePageBody(page))
    local scrollH = quickGuideFrame.scroll:GetHeight() or 320
    local childH = cachedGuideScrollHeights[page]
    if not childH then
        local textH = quickGuideFrame.bodyFs:GetStringHeight() or scrollH
        childH = math.max(textH + 12, scrollH)
        cachedGuideScrollHeights[page] = childH
    end
    quickGuideFrame.scrollChild:SetHeight(childH)
    quickGuideFrame.scroll:SetVerticalScroll(0)
    if quickGuideFrame.prevBtn then
        quickGuideFrame.prevBtn:SetShown(page > 1)
    end
    if quickGuideFrame.nextBtn then
        quickGuideFrame.nextBtn:SetShown(page < GUIDE_PAGE_COUNT)
    end
end

local function SetQuickGuidePage(page)
    quickGuidePage = math.max(1, math.min(GUIDE_PAGE_COUNT, tonumber(page) or 1))
    PaintQuickGuide()
end

local function EnsureQuickGuideFrame()
    if quickGuideFrame then return quickGuideFrame end

    local f = CreateFrame("Frame", "OverlordQuickGuideFrame", UIParent, "BackdropTemplate")
    if Overlord.UI.AttachOpenFade then Overlord.UI.AttachOpenFade(f) end
    f:SetSize(GUIDE_FRAME_W, GUIDE_FRAME_H)
    f:SetPoint("CENTER")
    Overlord.UI.ApplyWoodDialogBackdrop(f)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(6100)
    -- Meme cadre en bois que le classement (bordure epaisse : marges GUIDE_FRAME_PAD),
    -- cree apres la couche et le niveau pour rester au-dessus du contenu.
    f.woodBorder = Overlord.UI.ApplyWoodenNeutralFrame and Overlord.UI.ApplyWoodenNeutralFrame(f)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    f:SetClampedToScreen(true)
    f:Hide()

    -- No full-screen click-to-close overlay (it blocked camera look); the guide
    -- closes with its cross or Escape, like Blizzard windows.

    f:SetScript("OnShow", function(self)
        if Overlord.PlayPanelOpenSound then Overlord:PlayPanelOpenSound() end
        -- Re-scaling re-lays out the window: only when the scale really changed.
        local scale = (Overlord.UI and Overlord.UI.GetEffectiveUiScale and Overlord.UI:GetEffectiveUiScale()) or 1
        if math.abs((self:GetScale() or 1) - scale) > 0.001 then self:SetScale(scale) end
        if Overlord.UI and Overlord.UI.ScheduleActionGridActiveRefresh then
            Overlord.UI:ScheduleActionGridActiveRefresh()
        end
    end)
    f:SetScript("OnHide", function()
        if Overlord.PlayPanelCloseSound then Overlord:PlayPanelCloseSound() end
        if Overlord.UI and Overlord.UI.ScheduleActionGridActiveRefresh then
            Overlord.UI:ScheduleActionGridActiveRefresh()
        end
    end)

    f.titleFs = f:CreateFontString(nil, "OVERLAY", "Fancy24Font")
    f.titleFs:SetPoint("TOP", 0, -27)
    f.titleFs:SetWidth(GUIDE_FRAME_W - 2 * GUIDE_FRAME_PAD - 40)
    f.titleFs:SetWordWrap(false)
    f.titleFs:SetShadowOffset(1, -1)
    f.titleFs:SetShadowColor(0, 0, 0, 0.6)
    f.titleFs:SetJustifyH("CENTER")
    f.titleFs:SetTextColor(GOLD[1], GOLD[2], GOLD[3])

    f.pageFs = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.pageFs:SetPoint("TOP", f.titleFs, "BOTTOM", 0, -3)
    f.pageFs:SetTextColor(0.95, 0.88, 0.70, 1)
    f.pageFs:SetShadowOffset(1, -1)

    f.scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    f.scroll:SetPoint("TOPLEFT", GUIDE_FRAME_PAD, -78)
    f.scroll:SetPoint("BOTTOMRIGHT", -(GUIDE_FRAME_PAD + 22), GUIDE_FRAME_PAD + 40)

    f.scrollChild = CreateFrame("Frame", nil, f.scroll)
    f.scrollChild:SetWidth(GUIDE_FRAME_W - 2 * GUIDE_FRAME_PAD - 28)
    f.scroll:SetScrollChild(f.scrollChild)

    f.bodyFs = f.scrollChild:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.bodyFs:SetPoint("TOPLEFT", 4, -4)
    f.bodyFs:SetPoint("TOPRIGHT", -4, -4)
    f.bodyFs:SetJustifyH("LEFT")
    f.bodyFs:SetJustifyV("TOP")
    f.bodyFs:SetWordWrap(true)
    -- Un peu d'air entre les lignes : les puces et les icones respirent.
    if f.bodyFs.SetSpacing then f.bodyFs:SetSpacing(3) end

    f.prevBtn = Overlord.UI.CreateWC3Button(f, 108, 28, L.GUIDE_PREV or "Previous", function()
        SetQuickGuidePage(quickGuidePage - 1)
    end)
    f.prevBtn:SetPoint("BOTTOMLEFT", GUIDE_FRAME_PAD, GUIDE_FRAME_PAD)

    f.nextBtn = Overlord.UI.CreateWC3Button(f, 108, 28, L.GUIDE_NEXT or "Next", function()
        SetQuickGuidePage(quickGuidePage + 1)
    end)
    f.nextBtn:SetPoint("BOTTOMRIGHT", -GUIDE_FRAME_PAD, GUIDE_FRAME_PAD)

    f.closeBtn = Overlord.UI.CreateWC3Button(f, 120, 28, L.GUIDE_CLOSE or L.POPUP_OK, HideQuickGuide)
    f.closeBtn:SetPoint("BOTTOM", 0, GUIDE_FRAME_PAD)

    local cross = Overlord.UI.CreateWC3CloseButton(f, HideQuickGuide)
    cross:SetPoint("TOPRIGHT", -8, -8)
    -- Au-dessus des coins du cadre en bois (comme le classement).
    if f.woodBorder then cross:SetFrameLevel(f.woodBorder:GetFrameLevel() + 5) end

    Overlord.UI.BindEscapeClose(f, HideQuickGuide)

    quickGuideFrame = f
    SetupQuickGuideHyperlinks(f)
    return f
end

function Overlord.Popups:ShowQuickGuide()
    quickGuidePage = 1
    EnsureQuickGuideFrame()
    PaintQuickGuide()
    quickGuideFrame:Show()
end

function Overlord.Popups:ToggleQuickGuide()
    EnsureQuickGuideFrame()
    if quickGuideFrame:IsShown() then
        HideQuickGuide()
    else
        self:ShowQuickGuide()
    end
end

function Overlord.Popups:IsQuickGuideShown()
    return quickGuideFrame ~= nil and quickGuideFrame:IsShown()
end

-- ---------------------------------------------------------------------------
-- API publique
-- ---------------------------------------------------------------------------

-- Affiche un dialogue WC3 generique (marque seenId des l'affichage).
-- (Le quatrieme argument, un ancien mode de marque, n'est plus lu.)
-- opts : showBookIcon, showGuideButton (bienvenue) ; showWarningIcon (avertissement) ;
-- showFactionSeal ; playFactionHorn (Bloodlust / Heroism)
-- addonSoundKey : ex. "faction_call" (cor) ; okText : libelle bouton OK
function Overlord.Popups:ShowDialog(seenId, title, body, _, opts)
    if type(title) ~= "string" or title == "" or type(body) ~= "string" or body == "" then return end
    if seenId and self:HasSeen(seenId) then
        return
    end
    EnsureDialogFrame()
    opts = opts or {}
    pendingSeenId = seenId
    -- One-shot : marquer a l'affichage pour survivre a un /reload avant Compris.
    if seenId then
        self:CommitPendingPopupMark()
    end
    dialogFrame.titleFs:SetText(title)
    dialogFrame.bodyFs:SetText(body)
    if dialogFrame.okBtn then
        local okLabel = dialogFrame.okBtn.label or dialogFrame.okBtn
        if okLabel.SetText then
            okLabel:SetText(opts.okText or L.POPUP_OK or L.EXPORT_CLOSE or "OK")
        end
    end
    if opts.showWarningIcon then
        ApplyDialogLayout("warning")
        dialogFrame.bodyFs:SetJustifyH("LEFT")
    elseif opts.showBookIcon or opts.showGuideButton then
        ApplyDialogLayout("welcome")
        dialogFrame.bodyFs:SetJustifyH("LEFT")
    elseif opts.showFactionSeal then
        ApplyDialogLayout(opts.dialogLayout or "factionSeal")
        if opts.dialogLayout == "patchNotes" then
            dialogFrame.bodyFs:SetJustifyH("LEFT")
        else
            dialogFrame.bodyFs:SetJustifyH("CENTER")
        end
    else
        ApplyDialogLayout("default")
        dialogFrame.bodyFs:SetJustifyH("CENTER")
    end
    if opts.addonSoundKey and Overlord.PlayAddonSound then
        Overlord:PlayAddonSound(opts.addonSoundKey)
    elseif opts.playFactionHorn and Overlord.PlayAddonSound then
        Overlord:PlayAddonSound("welcome_popup")
    end
    -- Bienvenue / cor de guerre : son dedie uniquement (pas lb_open en plus).
    dialogFrame._skipPanelOpenSound = opts.addonSoundKey or opts.playFactionHorn or nil
    dialogFrame:Show()
end

-- Enregistre une annonce login : { id, title, body, when? }
function Overlord.Popups:RegisterLoginAnnouncement(entry)
    if not entry or not entry.id then return end
    loginAnnouncements[#loginAnnouncements + 1] = entry
end

-- After a window of the login: the next one, and the daily panel after the last.
local function NextAnnouncement()
    C_Timer.After(0.05, function()
        if not Overlord.Popups:TryShowNextLoginAnnouncement() then Overlord.Popups:TryShowFeaturedFrontOnLogin() end
    end)
end

function Overlord.Popups:TryShowNextLoginAnnouncement()
    if not CanAutoShowPersistentPopup() then return false end
    if Overlord.InstanceSuspended or not Overlord.IsInitialized then return false end
    if dialogFrame and dialogFrame:IsShown() then return false end
    if Overlord.CampaignNotice and Overlord.CampaignNotice:IsShown() then return false end
    MigrateLegacyPopupFlags()

    for _, ann in ipairs(loginAnnouncements) do
        if not self:HasSeen(ann.id) then
            if ann.show and ann.when() then
                -- (Seen as soon as it opens: a /reload does not bring it back.)
                self:MarkSeen(ann.id)
                local ok, opened = pcall(ann.show, NextAnnouncement)
                if ok and opened then return true end
            elseif not ann.show and (not ann.when or ann.when()) then
                local title = type(ann.title) == "function" and ann.title() or ann.title
                local body  = type(ann.body)  == "function" and ann.body()  or ann.body
                if type(title) == "string" and title ~= "" and type(body) == "string" and body ~= "" then
                    pendingLoginChain = true
                    self:ShowDialog(ann.id, title, body, nil, ann.opts)
                    return true
                end
            end
        end
    end
    return false
end

function Overlord.Popups:TryShowOnLogin(attempt)
    attempt = attempt or 0
    if Overlord.InstanceSuspended or not Overlord.IsInitialized then return end
    if InCombatLockdown() and attempt < 6 then
        C_Timer.After(2, function() self:TryShowOnLogin(attempt + 1) end)
        return
    end
    self:TryShowNextLoginAnnouncement()
end

-- Carte monde d'un front (Arathi, Gilneas, Loch, etc.).
local function IsPlayerOnFrontMap()
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    if not ok or not mapID or not Overlord.Zones or not Overlord.Zones.IsWarFrontMapID then
        return false
    end
    return Overlord.Zones:IsWarFrontMapID(mapID)
end


-- Joueur sur une carte de front actif (pas en capitale / hors zone de guerre).
local function IsPlayerOnActiveFront()
    if Overlord.InActiveFront then return true end
    if Overlord.IsPlayerInActiveFront then
        return Overlord:IsPlayerInActiveFront()
    end
    return false
end

-- Volet annexe (prochain objectif, activite recente, pieces) a la connexion : retente si hors front (TP en cours) ou sync pas encore prete.
function Overlord.Popups:TryShowDailyOnLogin(attempt)
    attempt = attempt or 0
    if Overlord.InstanceSuspended or not Overlord.IsInitialized then return end
    if InCombatLockdown() and attempt < 6 then
        C_Timer.After(2, function() self:TryShowDailyOnLogin(attempt + 1) end)
        return
    end
    if Overlord.CheckActiveFrontZone then
        Overlord:CheckActiveFrontZone()
    end
    self:TryShowFeaturedFrontOnLogin()
    -- Retente seulement sur une carte de front (chargement / sync), pas en ville.
    if attempt < 4 and (IsPlayerOnActiveFront() or IsPlayerOnFrontMap()) then
        C_Timer.After(6, function() self:TryShowDailyOnLogin(attempt + 1) end)
    end
end

-- ---------------------------------------------------------------------------
-- Prochain objectif : extension laterale du panneau principal (onglet fleche).
-- ---------------------------------------------------------------------------

-- Forward declarations (dependances circulaires entre toggle / frame / contenu).
local EnsureFeaturedFrontToggle
local EnsureFeaturedFrontFrame
local ApplyFeaturedFrontContent
local ApplyFeaturedFrontActivity
local LoadFeaturedFrontContent
local ToggleFeaturedFrontExpanded
local StartFeaturedFrontActivityTicker
local StopFeaturedFrontActivityTicker

local lastFeaturedFrontLoadedId = nil

local function GetObjectiveFrontId()
    if not Overlord.InActiveFront or Overlord.InstanceSuspended then return nil end
    local front = Overlord.Fronts and Overlord.Fronts:GetCurrentFront()
    return front and front.id
end

-- Outside the fronts: the one open on this continent (nil: a city is besieged, or week unknown).
local function ResolveObjectiveFrontId()
    local fronts = Overlord.Fronts
    return GetObjectiveFrontId() or not Overlord.InstanceSuspended and fronts and fronts.GetOpenFrontId
        and fronts:GetOpenFrontId() or nil
end

-- "Kill Magni in Ironforge" or "Protect": the city, this text and the front at its gates; nil: no
-- siege on this continent. By the clock alone: the kill may never be heard.
local function GetSiegeObjective()
    local siegeHere = Overlord.UI and Overlord.UI.SiegeHere
    if not siegeHere or Overlord.InstanceSuspended then return nil end
    local city, side, ends, gateFrontId = siegeHere()
    if not city then return nil end
    local leader, name = Overlord.CityBosses:LeaderName(city), Overlord.CityBosses:CityName(city)
    local text = side == Overlord.PlayerFaction and (L.CAMPAIGN_CITY_GOAL_DEFEND or "Protect %s in %s: %d min left")
        or L.CAMPAIGN_CITY_GOAL_ATTACK or "Kill %s in %s: %d min left"
    return name, string.format(text, leader, name, math.max(1, math.ceil((ends - Overlord.ServerNow()) / 60))), gateFrontId
end

-- One side holds every point it needs, but the front opened less than an hour ago: the second
-- from which the other side's capital can be assaulted, and who waits for it. nil otherwise.
local function GetPendingAssault(frontId)
    local C = Overlord.Campaign
    local from = C and C:AssaultFrom(frontId)
    if not from or from <= Overlord.ServerNow() then return nil end
    local front = Overlord.Fronts:GetFront(frontId)
    local side
    for _, zone in ipairs(front.zones) do
        if zone.id ~= front.allianceCapitalId and zone.id ~= front.hordeCapitalId then
            if not zone.owner or zone.status == "in_progress" or (side and side ~= zone.owner) then return nil end
            side = zone.owner
        end
    end
    return from, side
end

local function GetMainPanelFrame()
    if Overlord.UI and Overlord.UI.GetMainFrame then
        return Overlord.UI:GetMainFrame()
    end
    return _G.OverlordMainFrame
end

local function IsFeaturedFrontExpanded()
    if not OverlordDB or not OverlordDB.config then return true end
    local v = OverlordDB.config.featuredFrontExpanded
    if v == nil then return true end
    return v == true
end

local function SaveFeaturedFrontExpanded(expanded)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.featuredFrontExpanded = expanded and true or false
end

-- Ferme : fleche vers la gauche (deployer). Ouvert : croix (refermer).
local function ApplyFeaturedFrontToggleArrow(expanded)
    if featuredFrontToggleBtn then featuredFrontToggleBtn.Paint(expanded == true) end
end

-- Panneau front colle a la reliure du main ; onglet centre verticalement sur le bord gauche.
local function SyncFeaturedFrontPanelAnchors()
    local mainFrame = GetMainPanelFrame()
    if not mainFrame or not featuredFrontToggleBtn then return end

    featuredFrontToggleBtn:ClearAllPoints()
    -- Centre de l'onglet sur la couture front/main (bord droit du panneau front).
    featuredFrontToggleBtn:SetPoint("CENTER", mainFrame, "LEFT", FEATURED_FRONT_SPINE_OVERLAP, 0)

    if featuredFrontFrame then
        featuredFrontFrame:ClearAllPoints()
        featuredFrontFrame:SetPoint("TOPRIGHT", mainFrame, "TOPLEFT", FEATURED_FRONT_SPINE_OVERLAP, 0)
        featuredFrontFrame:SetHeight(math.max(mainFrame:GetHeight() or 0, featuredFrontFrame._objectiveMinimumHeight or 0))
    end
end

-- Ticker dedie : ne pas accrocher au UI:Refresh global (deja sollicite en event massif).
local FEATURED_FRONT_ACTIVITY_REFRESH_INTERVAL = 10
local featuredFrontActivityTicker = nil

StopFeaturedFrontActivityTicker = function()
    if featuredFrontActivityTicker then
        featuredFrontActivityTicker:Cancel()
        featuredFrontActivityTicker = nil
    end
end

StartFeaturedFrontActivityTicker = function()
    if featuredFrontActivityTicker then return end
    featuredFrontActivityTicker = C_Timer.NewTicker(FEATURED_FRONT_ACTIVITY_REFRESH_INTERVAL, function()
        -- L'activite appartient au volet lateral : aucun travail periodique quand
        -- ce volet est replie ou que le panneau principal est masque.
        local activityPanel = featuredFrontFrame and featuredFrontFrame.activityPanel
        if not activityPanel or not activityPanel:IsVisible() then
            StopFeaturedFrontActivityTicker()
            return
        end
        ApplyFeaturedFrontActivity(featuredFrontFrame)
        Overlord.Popups:RefreshNextObjective()
    end)
end

local function SetFeaturedFrontExpanded(expanded, persist)
    if not featuredFrontFrame or not featuredFrontToggleBtn then return end
    local wasExpanded = featuredFrontFrame:IsShown()
    if expanded and wasExpanded then
        return
    end
    if not expanded and not wasExpanded then
        return
    end
    if not expanded and featuredFrontFrame._previewOnly then
        featuredFrontFrame._previewOnly = nil
    end
    if persist and not expanded and featuredFrontFrame and not featuredFrontFrame._previewOnly then
        Overlord.Popups:MarkFeaturedFrontShownToday()
    end
    if persist then
        SaveFeaturedFrontExpanded(expanded)
    end
    featuredFrontFrame:SetShown(expanded)
    SyncFeaturedFrontPanelAnchors()
    ApplyFeaturedFrontToggleArrow(expanded)
    if Overlord.ToolsUI then Overlord.ToolsUI:OnPanelLayoutChanged() end
    -- The PvP groups window docks against whichever panel is leftmost.
    if Overlord.GroupFinderUI and Overlord.GroupFinderUI.OnPanelLayoutChanged then
        Overlord.GroupFinderUI:OnPanelLayoutChanged()
    end
end

local function TrySetAtlas(tex, atlas)
    if not tex or not atlas or not tex.SetAtlas then
        if tex then tex:Hide() end
        return false
    end
    local ok = pcall(tex.SetAtlas, tex, atlas, true)
    if not ok then
        tex:Hide()
        return false
    end
    tex:Show()
    return true
end

local function ApplyFeaturedFrontHeader(f, faction)
    local atlas = FEATURED_FACTION_HEADER_ATLAS[faction]
    local yOffset = FEATURED_FACTION_HEADER_YOFFSET[faction] or -48
    f.factionHeader:ClearAllPoints()
    f.factionHeader:SetPoint("BOTTOM", f, "TOP", 0, yOffset)
    if not TrySetAtlas(f.factionHeader, atlas) then return false end
    local scale = FEATURED_FACTION_HEADER_SCALE[faction]
    if scale then
        local w, h = f.factionHeader:GetSize()
        if w > 0 and h > 0 then
            f.factionHeader:SetSize(w * scale, h * scale)
        end
    end
    return true
end

local function ApplyFeaturedFrontTitleRibbon(f, faction)
    local kit = FEATURED_FACTION_TITLE_ATLAS[faction]
    if not kit then
        f.titleLeft:Hide()
        f.titleRight:Hide()
        f.titleMiddle:Hide()
        return false
    end
    local okLeft = TrySetAtlas(f.titleLeft, kit.left)
    local okRight = TrySetAtlas(f.titleRight, kit.right)
    local okMiddle = TrySetAtlas(f.titleMiddle, kit.middle)
    return okLeft and okRight and okMiddle
end

-- Applique une vignette WarBoard (meme crop que le panneau front du jour).
local function ApplyFrontActivityIcon(tex, spec)
    if not tex then return end
    if not spec or not spec.path then
        tex:Hide()
        tex._frontIconKey = nil
        return
    end
    local key = spec.path .. "\31" .. tostring(spec.texCoord and spec.texCoord[1] or "")
    if tex._frontIconKey == key then return end
    tex._frontIconKey = key
    tex:Show()
    tex:SetVertexColor(1, 1, 1, 1)
    local tc = spec.texCoord
    if tc then
        tex:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
    else
        tex:SetTexCoord(0, 1, 0, 1)
    end
    if tex.SetAtlas then tex:SetAtlas(nil) end
    tex:SetTexture(spec.path)
end

local function GetFrontActivityAgeColor(active, ageSeconds)
    if not active then return 0.45, 0.45, 0.45 end
    if (ageSeconds or 0) < 60 then return 1, 0.82, 0.35 end
    return 0.82, 0.82, 0.82
end

-- Taille du combat par tranches : 5+, 10+, 20+, 30+... (sous 5, "1+ HK" : des victoires
-- honorables, partagees par tout le groupe, pas des morts).
-- 2.0.4: 750+, 1000+, 1500+ and 2000+ above 500+ (very large fights told apart).
local FRONT_FIGHT_BRACKETS = { 2000, 1500, 1000, 750, 500, 300, 200, 150, 100, 75, 50, 40, 30, 20, 10, 5 }
local function GetFrontFightBracket(kills)
    kills = tonumber(kills) or 0
    for _, floor in ipairs(FRONT_FIGHT_BRACKETS) do
        if kills >= floor then return floor end
    end
    return nil
end

-- Zones prises en 5 min : 1+, 5+, 10+ (meme principe que les kills). Memes seuils que le
-- tri des lignes (FrontActivity.GetCaptureBracket).
local function GetFrontCaptureBracket(captures)
    local fa = Overlord.FrontActivity
    local bracket = fa and fa.GetCaptureBracket and fa.GetCaptureBracket(captures)
    if bracket == nil then
        captures = tonumber(captures) or 0
        bracket = captures >= 10 and 10 or captures >= 5 and 5 or captures >= 1 and 1 or 0
    end
    return bracket > 0 and bracket or nil
end

-- HK d'abord (palier partage, "1+ HK" sous 5), sinon les captures de la carte.
-- L'age ne sert plus que sans relais, pour une ligne sans kill ni capture.
local function FormatFrontActivityAge(active, ageSeconds, kills, captures)
    if not active then return L.FEATURED_FRONT_ACTIVITY_DASH or "..." end
    local bracket = GetFrontFightBracket(kills)
    if bracket then
        return string.format(L.FEATURED_FRONT_ACTIVITY_KILLS or "%d+ HK", bracket)
    end
    if (tonumber(kills) or 0) >= 1 then
        return L.FEATURED_FRONT_ACTIVITY_KILL_ONE or "1+ HK"
    end
    local captureBracket = GetFrontCaptureBracket(captures)
    if captureBracket == 1 then
        return L.FEATURED_FRONT_ACTIVITY_CAPTURE_ONE or "1+ capture"
    elseif captureBracket then
        return string.format(L.FEATURED_FRONT_ACTIVITY_CAPTURES or "%d+ captures", captureBracket)
    end
    ageSeconds = math.max(0, tonumber(ageSeconds) or 0)
    if ageSeconds < 60 then
        return L.FEATURED_FRONT_ACTIVITY_JUST_NOW or "just now"
    end
    local minutes = math.min(5, math.floor(ageSeconds / 60))
    return string.format(L.FEATURED_FRONT_ACTIVITY_MIN_AGO or "%d min ago", minutes)
end
-- Tests: the exact text of an activity row.
Overlord.Popups.FormatFrontActivityText = FormatFrontActivityAge

-- Ligne activite : colonne etoile fixe + icone front + nom + recence, alignes a gauche.
local function LayoutFeaturedFrontActivityRowIcons(row, isFeatured)
    if not row or not row.frontIcon or not row.content then return end
    row.frontIcon:ClearAllPoints()
    -- Colonne etoile toujours reservee : aligne icones et noms entre lignes actives/inactives.
    local iconLeft = FEATURED_FRONT_ACTIVITY_STAR + 2
    row.frontIcon:SetPoint("LEFT", row.content, "LEFT", iconLeft, 0)
end

local function CreateFeaturedFrontActivityRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(FEATURED_FRONT_ACTIVITY_ROW_H)
    -- 2.11.0: a click leads to the fight (row.activityKey: a front, or "#mapID" outside them).
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if Overlord.WarRoom then Overlord.WarRoom:OpenActivity(self.activityKey, button) end
    end)
    row:SetScript("OnEnter", function(self)
        if not self.activityKey then return end
        local t = Overlord.UI.TooltipPalette()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.activityLabel or "", t.HL[1], t.HL[2], t.HL[3])
        GameTooltip:AddLine(self.activityKey:sub(1, 1) == "#" and L.FA_CLICK_ZONE or L.WR_CLICK_FRONT or "",
            t.BODY[1], t.BODY[2], t.BODY[3], true)
        -- (No button there: we are on the layer of who fights.)
        if self.join and self.join.state == "ours" then GameTooltip:AddLine(L.GATE_FIGHT_OURS, t.MUTED[1], t.MUTED[2], t.MUTED[3], true) end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnHide", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
    local lit = row:CreateTexture(nil, "HIGHLIGHT")
    lit:SetAllPoints()
    lit:SetTexture("Interface\\BUTTONS\\UI-Panel-Button-Highlight")
    lit:SetTexCoord(0, 0.625, 0, 0.6875)
    lit:SetBlendMode("ADD")
    lit:SetAlpha(0.18)

    row.content = CreateFrame("Frame", nil, row)
    row.content:SetHeight(FEATURED_FRONT_ACTIVITY_ROW_H)
    row.content:SetPoint("LEFT", row, "LEFT", 10, 0)
    row.content:SetPoint("RIGHT", row, "RIGHT", -4, 0)

    row.star = row.content:CreateTexture(nil, "ARTWORK")
    row.star:SetSize(FEATURED_FRONT_ACTIVITY_STAR, FEATURED_FRONT_ACTIVITY_STAR)
    row.star:SetPoint("LEFT", row.content, "LEFT", 0, 0)
    row.star:Hide()

    row.frontIcon = row.content:CreateTexture(nil, "ARTWORK")
    row.frontIcon:SetSize(FEATURED_FRONT_ACTIVITY_ICON, FEATURED_FRONT_ACTIVITY_ICON)
    row.frontIcon:SetPoint("LEFT", row.content, "LEFT", 0, 0)

    row.valueFs = row.content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.valueFs:SetPoint("RIGHT", row.content, "RIGHT", 0, 0)
    row.valueFs:SetPoint("TOP", row.content, "TOP", 0, 0)
    row.valueFs:SetPoint("BOTTOM", row.content, "BOTTOM", 0, 0)
    row.valueFs:SetWidth(92)
    row.valueFs:SetJustifyH("RIGHT")
    row.valueFs:SetJustifyV("MIDDLE")
    row.valueFs:SetWordWrap(false)
    row.valueFs:SetMaxLines(1)

    row.nameFs = row.content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.nameFs:SetPoint("LEFT", row.frontIcon, "RIGHT", 6, 0)
    row.nameFs:SetPoint("RIGHT", row.valueFs, "LEFT", -4, 0)
    row.nameFs:SetPoint("TOP", row.content, "TOP", 0, 0)
    row.nameFs:SetPoint("BOTTOM", row.content, "BOTTOM", 0, 0)
    row.nameFs:SetJustifyH("LEFT")
    row.nameFs:SetJustifyV("MIDDLE")
    row.nameFs:SetWordWrap(false)
    row.nameFs:SetMaxLines(1)

    row:Hide()
    return row
end

-- Colour of an activity row's value (the panel's rows and the corner widget's tooltip).
function Overlord.Popups.FrontActivityValueColor(active, ageSeconds, kills, captures)
    local br, bg, bb = GetFrontActivityAgeColor(active, ageSeconds)
    local bracket = active and GetFrontFightBracket(kills)
    if active and not bracket and ((tonumber(kills) or 0) > 0 or (tonumber(captures) or 0) > 0) then
        -- 1+ kill ou captures : meme or que les petits combats.
        br, bg, bb = 1, 0.82, 0.35
    end
    if bracket then
        -- Plus le combat est gros, plus c'est rouge.
        if bracket >= 50 then br, bg, bb = 1, 0.25, 0.25
        elseif bracket >= 20 then br, bg, bb = 1, 0.5, 0.15
        else br, bg, bb = 1, 0.82, 0.35 end
    end
    return br, bg, bb
end

-- join, allies: CallAnswer:FightState (10+ HK); slot: a row of the list has a button; rows: that list.
local function SetFeaturedFrontActivityRow(row, frontId, label, active, ageSeconds, isFeatured, kills, captures, slot, join, allies, rows)
    if not row then return end
    if join and not row.join then
        row.join = Overlord.UI.CreateJoinButton(row, FEATURED_FRONT_ACTIVITY_JOIN_W, FEATURED_FRONT_ACTIVITY_ROW_H, true, rows)
        row.join:SetPoint("RIGHT", row.content, "RIGHT", 0, 0)
    end
    if row.join then Overlord.UI.SetJoinButton(row.join, join, frontId, label, allies) end
    -- (Every HK stays in one column, button or not. Captures have none and are long words: the whole width.)
    local inset = slot and ((tonumber(kills) or 0) >= 1 and FEATURED_FRONT_ACTIVITY_JOIN_W + 2 or 3) or 0
    local moved = row.activityKey ~= frontId
    row.activityKey, row.activityLabel = frontId, label
    -- (Under the mouse while the rows change order: its tooltip follows.)
    if moved and GameTooltip and GameTooltip:GetOwner() == row then row:GetScript("OnEnter")(row) end
    row:Show()
    local ageText = FormatFrontActivityAge(active, ageSeconds, kills, captures)
    local cacheKey = (frontId or "") .. "\31" .. (label or "") .. "\31" .. ageText
        .. "\31" .. (isFeatured and "1" or "0") .. "\31" .. inset
    if row._activityKey == cacheKey then return end
    row._activityKey = cacheKey

    if isFeatured then
        row.star:Show()
        row.star:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)
        if row.star.SetAtlas then
            pcall(row.star.SetAtlas, row.star, FEATURED_FRONT_ACTIVITY_STAR_ATLAS, false)
        end
    else
        row.star:Hide()
    end
    LayoutFeaturedFrontActivityRowIcons(row, isFeatured)

    local fronts = Overlord.Fronts
    local iconSpec = fronts and fronts.GetFrontActivityIcon and fronts:GetFrontActivityIcon(frontId)
    -- Combat hors front ("#uiMapID") : deux epees au lieu de la vignette du front.
    if not iconSpec and type(frontId) == "string" and frontId:sub(1, 1) == "#" then
        iconSpec = { path = "Interface\\Icons\\Ability_DualWield", texCoord = { 0.08, 0.92, 0.08, 0.92 } }
    end
    ApplyFrontActivityIcon(row.frontIcon, iconSpec)

    local br, bg, bb = Overlord.Popups.FrontActivityValueColor(active, ageSeconds, kills, captures)
    if active then
        row.valueFs:SetText(ageText)
        row.valueFs:SetTextColor(br, bg, bb)
        row.frontIcon:SetAlpha(1)
    else
        row.valueFs:SetText(ageText)
        row.valueFs:SetTextColor(br, bg, bb)
        row.frontIcon:SetAlpha(0.72)
    end
    -- Longer translations ("10+ Eroberungen") widen the column a little instead of
    -- being cut; the front name gives the room.
    -- Measured unconstrained: a width-capped FontString may report the cut width.
    local measure = row.valueFs.GetUnboundedStringWidth or row.valueFs.GetStringWidth
    if not row.valueFs.GetUnboundedStringWidth then row.valueFs:SetWidth(0) end
    local textWidth = measure and tonumber(measure(row.valueFs)) or 0
    row.valueFs:SetWidth(math.min(120, math.ceil(textWidth) + 2))
    row.valueFs:SetPoint("RIGHT", row.content, "RIGHT", -inset, 0)
    if isFeatured then
        row.nameFs:SetText("|cFFFFD100" .. label .. "|r")
    elseif active then
        row.nameFs:SetText(label)
        row.nameFs:SetTextColor(0.92, 0.92, 0.92)
    else
        row.nameFs:SetText(label)
        row.nameFs:SetTextColor(0.58, 0.58, 0.58)
    end
end
-- Tests: paint one activity row (text, colour, value column width).
Overlord.Popups.SetFeaturedFrontActivityRowForTest = SetFeaturedFrontActivityRow
Overlord.Popups.CreateFeaturedFrontActivityRowForTest = CreateFeaturedFrontActivityRow

local function HideFeaturedFrontActivityRows(f)
    if not f or not f.activityRows then return end
    for _, row in ipairs(f.activityRows) do
        row:Hide()
    end
end

local function ComputeFeaturedFrontActivityHeight(rowCount)
    local contentH = FEATURED_FRONT_ACTIVITY_TITLE_H
    if rowCount > 0 then
        local visibleRows = math.min(rowCount, FEATURED_FRONT_ACTIVITY_VISIBLE_ROWS)
        contentH = contentH + visibleRows * (FEATURED_FRONT_ACTIVITY_ROW_H + FEATURED_FRONT_ACTIVITY_ROW_GAP)
            + FEATURED_FRONT_ACTIVITY_BOTTOM_PAD
    else
        contentH = contentH + FEATURED_FRONT_ACTIVITY_BOTTOM_PAD
    end
    return contentH
end

-- Hauteur du bloc activite pour aligner activite + prime sur la zone active ou la grille d'actions.
local function GetFeaturedFrontActionsCard()
    return Overlord.UI and Overlord.UI.actionsCard
end

local function GetFeaturedFrontActiveZoneFrame()
    local azFrame = Overlord.UI and Overlord.UI.activeZoneFrame
    if azFrame and azFrame:IsShown() then return azFrame end
    return nil
end

local function GetFeaturedFrontActivityMatchHeight(f, footerVisible)
    local actionsCard = GetFeaturedFrontActionsCard()
    if not actionsCard then return nil end
    local actionsH = actionsCard:GetHeight()
    if not actionsH or actionsH <= 0 then return nil end

    local matchH = actionsH
    local azFrame = GetFeaturedFrontActiveZoneFrame()
    if azFrame then
        matchH = (azFrame:GetHeight() or 64) + FEATURED_FRONT_ACTIONS_GAP + actionsH
    end
    -- (2.9.2: the website's address under the action grid belongs to the same column.)
    local link = Overlord.UI and Overlord.UI.websiteLink
    if link and link:IsShown() then matchH = matchH + (link:GetHeight() or 14) + 3 end

    if footerVisible and f and f.activityFooter then
        local footerH = f.activityFooter:GetHeight() or 30
        return math.max(0, matchH - footerH - FEATURED_FRONT_FOOTER_GAP)
    end
    return matchH
end

-- La carte garde la hauteur historique de cinq lignes. Les fronts supplementaires
-- restent accessibles dans un vrai viewport, sans pousser le bouton Contrats sous le cadre.
local function LayoutFeaturedFrontActivityScroll(f, rowCount)
    if not f or not f.activityScroll or not f.activityRowsContent then return end
    rowCount = math.max(0, math.floor(tonumber(rowCount) or 0))
    local showRows = rowCount > 0
    f.activityScroll:SetShown(showRows)
    if not showRows then
        f.activityScroll._overlordHasOverflow = false
        f.activityScroll._overlordContentHeight = 1
        f.activityRowsContent:SetHeight(1)
        f.activityScroll:SetVerticalScroll(0)
        if f.activityScroll.RefreshCleanRail then f.activityScroll:RefreshCleanRail() end
        return
    end

    local viewportH = math.max(1, (f.activityPanel:GetHeight() or 1)
        - FEATURED_FRONT_ACTIVITY_TITLE_H - FEATURED_FRONT_ACTIVITY_BOTTOM_PAD)
    local rowStep = FEATURED_FRONT_ACTIVITY_ROW_H + FEATURED_FRONT_ACTIVITY_ROW_GAP
    local rowsH = math.max(1, rowCount * rowStep - FEATURED_FRONT_ACTIVITY_ROW_GAP)
    local contentH = math.max(viewportH, rowsH)
    f.activityRowsContent:SetWidth(math.max(1, f.activityScroll:GetWidth() or 1))
    f.activityRowsContent:SetHeight(contentH)
    f.activityScroll._overlordContentHeight = contentH
    f.activityScroll._overlordHasOverflow = rowsH > viewportH + 1
    if not f.activityScroll._overlordHasOverflow then
        f.activityScroll:SetVerticalScroll(0)
    else
        local maximum = math.max(0, contentH - viewportH)
        if (f.activityScroll:GetVerticalScroll() or 0) > maximum then
            f.activityScroll:SetVerticalScroll(maximum)
        end
    end
    if f.activityScroll.RefreshCleanRail then f.activityScroll:RefreshCleanRail() end
end

-- The objective dock keeps its normal picture and five-row activity viewport,
-- even when the front's main panel is shorter. Grow the dock instead
-- of squeezing the title, scrollbar and coins into a single-row card.
local function AnchorFeaturedFrontActivityBlock(f, contentH, footerVisible)
    local top = f:GetTop()
    local artTop = f.artFrame and f.artFrame:GetTop()
    if not top or not artTop or not f:IsShown() then
        f._activityBodyCollisionPending = true
        return
    end
    f._activityBodyCollisionPending = nil
    local bodyH = math.ceil(f.bodyFs:GetStringHeight() or 0)
    local detailsH = f.objectiveDetailsFs and f.objectiveDetailsFs:IsShown()
        and (NEXT_OBJECTIVE_DETAILS_GAP + math.ceil(f.objectiveDetailsFs:GetStringHeight() or 0)) or 0
    local footerH = footerVisible and f.activityFooter and f.activityFooter:GetHeight() or 0
    local footerSpace = footerH > 0 and (footerH + FEATURED_FRONT_FOOTER_GAP) or 0
    local fixedH = top - artTop + 16 + bodyH + detailsH
        + FEATURED_FRONT_BODY_ACTIVITY_GAP + footerSpace + FEATURED_FRONT_BOTTOM_PAD
    local main = GetMainPanelFrame()
    local requestedH = main and main:GetHeight() or f:GetHeight()
    -- Le dock garde la hauteur du principal (bords bas alignes) : la liste
    -- d'activite montre autant de lignes que la place le permet, deux au moins
    -- (elle defile). 1.4.2 : le principal a perdu le bandeau Communaute (42 px)
    -- et un minimum fixe de cinq lignes faisait depasser le dock en bas.
    local rows = FEATURED_FRONT_ACTIVITY_VISIBLE_ROWS
    local room = (requestedH or 0) - fixedH - FEATURED_FRONT_ART_HEIGHT
    while rows > 2 and ComputeFeaturedFrontActivityHeight(rows) > room do rows = rows - 1 end
    local minActivity = ComputeFeaturedFrontActivityHeight(rows)
    f._objectiveMinimumHeight = math.ceil(fixedH + FEATURED_FRONT_ART_HEIGHT + minActivity)
    local height = math.max(requestedH or 0, f._objectiveMinimumHeight)
    if f:GetHeight() ~= height then
        f:SetHeight(height)
        -- The Tools flap hangs on this one and shares its height.
        if Overlord.ToolsUI then Overlord.ToolsUI:OnPanelLayoutChanged() end
    end
    local artH = FEATURED_FRONT_ART_HEIGHT
    if f.artFrame:GetHeight() ~= artH then
        f.artFrame:SetHeight(artH)
        f.vignette:SetHeight(artH - 8)
    end
    f.vignette:SetTexCoord(0.04, 0.96, 0.10, 0.82)
    -- (Short of room: whole rows, never the edge of one more, nor a slice of its button.)
    local activityH = rows < FEATURED_FRONT_ACTIVITY_VISIBLE_ROWS and minActivity
        or math.max(minActivity, math.min(contentH, height - fixedH - artH))
    f.activityPanel:ClearAllPoints()
    f.activityPanel:SetWidth(FEATURED_FRONT_PANEL_WIDTH - 48)
    f.activityPanel:SetPoint("BOTTOM", f, "BOTTOM", 0, FEATURED_FRONT_BOTTOM_PAD + footerSpace)
    f.activityPanel:SetHeight(activityH)
    f._activityResolvedHeight = activityH
    if f.activityFooter then
        f.activityFooter:SetShown(footerVisible)
        f.activityFooter:ClearAllPoints()
        f.activityFooter:SetWidth(FEATURED_FRONT_PANEL_WIDTH - 48)
        f.activityFooter:SetPoint("BOTTOM", f, "BOTTOM", 0, FEATURED_FRONT_BOTTOM_PAD)
    end
end

local function ApplyFeaturedFrontActivityLayout(f, rowCount)
    if not f or not f.activityPanel then return end
    rowCount = rowCount or f._activityRowCount or 0
    f._activityRowCount = rowCount

    local actionsCard = Overlord.UI and Overlord.UI.actionsCard
    if not actionsCard then return end

    local footerVisible = f.coinsRow ~= nil
    local minimumContentH = ComputeFeaturedFrontActivityHeight(rowCount)
    local contentH = minimumContentH
    local matchH = GetFeaturedFrontActivityMatchHeight(f, footerVisible)
    if matchH then
        contentH = math.max(contentH, matchH)
    end

    local bodyTextH = f.bodyFs and math.ceil(f.bodyFs:GetStringHeight() or 0) or 0
    if f.objectiveDetailsFs and f.objectiveDetailsFs:IsShown() then
        bodyTextH = bodyTextH + NEXT_OBJECTIVE_DETAILS_GAP
            + math.ceil(f.objectiveDetailsFs:GetStringHeight() or 0)
    end
    local layoutKey = rowCount .. "|" .. (footerVisible and 1 or 0) .. "|" .. contentH .. "|" .. bodyTextH
        .. "|" .. (f:GetHeight() or 0) .. "|" .. (GetFeaturedFrontActiveZoneFrame() and 1 or 0)
        .. "|" .. (GetMainPanelFrame() and GetMainPanelFrame():GetHeight() or 0)
    if f._activityLayoutKey == layoutKey and not f._activityBodyCollisionPending then return end
    f._activityLayoutKey = layoutKey

    AnchorFeaturedFrontActivityBlock(f, contentH, footerVisible)
    LayoutFeaturedFrontActivityScroll(f, rowCount)
end

function Overlord.Popups:RefreshFeaturedFrontCoins(panel)
    local row = panel or (featuredFrontFrame and featuredFrontFrame.coinsRow)
    local res = Overlord.Ressources
    if not row or not row:IsVisible() or not res or not res.GetGoldActionState then return end
    local g, maximum, cost, attackActive, reinforceActive = res:GetGoldActionState()
    if row._olGold == g and row._olMax == maximum and row._olCost == cost
        and row._olAttack == attackActive and row._olReinforce == reinforceActive then return end
    row._olGold, row._olMax, row._olCost = g, maximum, cost
    row._olAttack, row._olReinforce = attackActive, reinforceActive
    -- 2.0.4: platinum (was "coins"), shown with the game's platinum bar icon.
    row.coinText:SetText("|TInterface\\Icons\\INV_Ingot_Platinum:16:16:0:0:64:64:5:59:5:59|t  "
        .. string.format(L.GOLD_COUNTER or "Platinum: %d / %d", g, maximum))
    for _, btn in ipairs(row.buttons) do
        local active = btn.isAttack and attackActive or (not btn.isAttack and reinforceActive)
        local available = not active and g >= cost
        btn._olBonusActive, btn._olCanSpend, btn._olCost = active, available, cost
        local r, green, b = GOLD[1], GOLD[2], GOLD[3]
        if active then r, green, b = 0.4, 0.9, 0.5
        elseif not available then r, green, b = 0.55, 0.55, 0.58 end
        btn:SetBackdropBorderColor(r, green, b, active and 0.85 or 0.6)
        btn.label:SetTextColor(r, green, b)
        local status = active and "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"
            or (cost .. " |TInterface\\Icons\\INV_Ingot_Platinum:12:12:0:0:64:64:5:59:5:59|t")
        btn.label:SetText(btn.actionLabel .. "  " .. status)
    end
end

-- A dedicated footer keeps the balance clear of the two equally sized actions.
-- All refreshes are event-driven; hidden panels catch up through OnShow.
function Overlord.Popups:CreateFeaturedFrontCoinsPanel(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(FEATURED_FRONT_PANEL_WIDTH - 48, 64)
    row.coinText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.coinText:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    row.coinText:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
    row.coinText:SetHeight(18)
    row.coinText:SetJustifyH("CENTER")
    row.coinText:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    row.buttons = {}
    for i = 1, 2 do
        local isAttack = i == 2
        local actionLabel = isAttack and (L.GOLD_REINFORCE or "Attack")
            or (L.GOLD_BARRICADE or "Reinforce")
        local btn = Overlord.UI.CreateWC3Button(row, 122, 34,
            actionLabel, nil, nil, { gold = GOLD })
        btn.isAttack = isAttack
        btn.actionLabel = actionLabel
        btn:SetPoint(isAttack and "BOTTOMRIGHT" or "BOTTOMLEFT", row,
            isAttack and "BOTTOMRIGHT" or "BOTTOMLEFT", 0, 0)
        btn.label:ClearAllPoints()
        btn.label:SetPoint("LEFT", btn, "LEFT", 6, 0)
        btn.label:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
        btn.label:SetHeight(20)
        btn.label:SetFontObject("GameFontNormalSmall")
        btn.label:SetWordWrap(false)
        btn.label:SetJustifyH("CENTER")
        btn.label:SetJustifyV("MIDDLE")
        btn:SetScript("OnClick", function(self)
            if not self._olCanSpend then return end
            local res = Overlord.Ressources
            if self.isAttack then res:SpendReinforce() else res:SpendBarricade() end
            Overlord.Popups:RefreshFeaturedFrontCoins(row)
            if GameTooltip:IsOwned(self) then self:GetScript("OnEnter")(self) end
        end)
        btn:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(self.isAttack and (L.GOLD_REINFORCE or "Attack")
                or (L.GOLD_BARRICADE or "Reinforce"), GOLD[1], GOLD[2], GOLD[3])
            local tip = self.isAttack and L.GOLD_REINFORCE_TIP or L.GOLD_BARRICADE_TIP
            if tip then GameTooltip:AddLine(tip, 1, 1, 1, true) end
            if self._olBonusActive then
                local ready = self.isAttack and L.GOLD_REINFORCE_ACTIVE or L.GOLD_BARRICADE_ACTIVE
                GameTooltip:AddLine(ready or L.GOLD_BONUS_READY or "Ready", 0.4, 0.9, 0.5, true)
            elseif not self._olCanSpend then
                GameTooltip:AddLine(string.format(L.GOLD_NOT_ENOUGH or "Not enough platinum (%d).",
                    self._olCost or 25), 1, 0.45, 0.35, true)
            end
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- Preserve the status colors instead of the generic button's mouse chrome.
        btn:SetScript("OnMouseDown", nil)
        btn:SetScript("OnMouseUp", nil)
        row.buttons[i] = btn
    end
    row:SetScript("OnShow", function(self) Overlord.Popups:RefreshFeaturedFrontCoins(self) end)
    row:Hide()
    return row
end

function Overlord.Popups:RefreshFeaturedFrontActivity()
    -- A collapsed dock skips the rows and layout: its OnShow repaints them on expand.
    if featuredFrontFrame and featuredFrontFrame:IsShown() and ApplyFeaturedFrontActivity then
        ApplyFeaturedFrontActivity(featuredFrontFrame)
    end
    self:RefreshNextObjective()
end

-- Bloc activite : sous-panneau WC3, une ligne par front (5 dernieres minutes).
ApplyFeaturedFrontActivity = function(f)
    if not f or not f.activityPanel then return end
    local fa = Overlord.FrontActivity
    if not fa or not fa.GetActivityRows then
        f.activityPanel:Hide()
        if f.activityFooter then f.activityFooter:Hide() end
        return
    end
    f.activityPanel:Show()
    if f.activityTitleFs then
        f.activityTitleFs:Show()
        local title = L.FEATURED_FRONT_ACTIVITY_TITLE or "Recent activity (Last 5 min)"
        if f.activityTitleFs._activityTitleKey ~= title then
            f.activityTitleFs._activityTitleKey = title
            f.activityTitleFs:SetText(title)
        end
    end

    local rows = fa:GetActivityRows()
    local fronts = Overlord.Fronts
    local anyActive = false
    for _, row in ipairs(rows) do
        if row.active then anyActive = true break end
    end

    for i = #rows + 1, #(f.activityRows or {}) do
        local row = f.activityRows[i]
        if row then
            row:Hide()
        end
    end
    if #rows == 0 or not anyActive then
        HideFeaturedFrontActivityRows(f)
        ApplyFeaturedFrontActivityLayout(f, 0)
        return
    end

    -- (Not under the mouse: the click would land on another battle. The scrolled out rows lie under other frames.)
    if f.activityScroll:IsMouseOver() and Overlord.UI.IsMouseOnJoin(f.activityRows) then
        Overlord.UI.RefreshJoinButtons(f.activityRows)
        return
    end
    local gate, answer, slot = Overlord.LayerGate, Overlord.CallAnswer, false
    if gate and answer then
        for _, data in ipairs(rows) do
            if data.active and (data.kills or 0) >= gate.JOIN_MIN then
                data.join, data.allies = answer:FightState(data.frontId)
                slot = slot or data.join ~= nil
            end
        end
    end

    local visibleRows = 0
    for i, data in ipairs(rows) do
        local rowFrame = f.activityRows[i]
        if rowFrame then
            SetFeaturedFrontActivityRow(
                rowFrame,
                data.frontId,
                data.label,
                data.active,
                data.ageSeconds,
                fronts and fronts.IsFrontClosed and not fronts:IsFrontClosed(data.frontId), -- a star: open
                data.kills,
                data.captures,
                slot, data.join, data.allies, f.activityRows
            )
            visibleRows = visibleRows + 1
        end
    end
    ApplyFeaturedFrontActivityLayout(f, visibleRows)
end

EnsureFeaturedFrontToggle = function(mainFrame)
    if featuredFrontToggleBtn and featuredFrontToggleBtn._layoutVersion == FEATURED_FRONT_LAYOUT_VERSION then
        return featuredFrontToggleBtn
    end
    if featuredFrontToggleBtn then
        featuredFrontToggleBtn:Hide()
        featuredFrontToggleBtn = nil
    end

    local tab = Overlord.UI.CreateFlapTab(mainFrame, "OverlordFeaturedFrontToggle",
        FEATURED_FRONT_TOGGLE_W, FEATURED_FRONT_TOGGLE_H, ToggleFeaturedFrontExpanded, function()
            return featuredFrontFrame and featuredFrontFrame:IsShown()
                and (L.NEXT_OBJECTIVE_COLLAPSE or "Hide next objective")
                or (L.NEXT_OBJECTIVE_HEADER or "Next Objective")
        end)
    tab._layoutVersion = FEATURED_FRONT_LAYOUT_VERSION

    featuredFrontToggleBtn = tab
    return tab
end

EnsureFeaturedFrontFrame = function()
    if Overlord.UI and Overlord.UI.Initialize then
        Overlord.UI:Initialize()
    end
    local mainFrame = GetMainPanelFrame()
    if not mainFrame then return nil end

    if featuredFrontFrame and featuredFrontFrame._layoutVersion == FEATURED_FRONT_LAYOUT_VERSION then
        EnsureFeaturedFrontToggle(mainFrame)
        return featuredFrontFrame
    end
    if featuredFrontFrame then
        featuredFrontFrame:Hide()
        featuredFrontFrame = nil
    end

    EnsureFeaturedFrontToggle(mainFrame)

    local f = CreateFrame("Frame", "OverlordFeaturedFrontDialog", mainFrame, "BackdropTemplate")
    f._layoutVersion = FEATURED_FRONT_LAYOUT_VERSION
    f:SetWidth(FEATURED_FRONT_PANEL_WIDTH)
    -- Pas de clamp propre au dock : il le decalait vers le haut et cassait
    -- l'alignement. Le dock prend la hauteur du principal (liste d'activite
    -- reduite) ; le panneau principal n'est jamais deplace par l'addon.
    f:SetFrameLevel(mainFrame:GetFrameLevel() + 8)
    f:EnableMouse(true)
    f:Hide()
    Overlord.UI.ApplyWoodDialogBackdrop(f)

    -- Blason a ailes Alliance/Horde, deborde au-dessus du cadre.
    f.factionHeader = f:CreateTexture(nil, "ARTWORK")
    f.factionHeader:SetDrawLayer("ARTWORK", 3)

    -- Ruban titre (parchemin + cornes), fixe sous le blason.
    f.titleLeft = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.titleLeft:SetPoint("TOPLEFT", f, "TOPLEFT", 22, FEATURED_FRONT_TOP_Y)
    f.titleRight = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.titleRight:SetPoint("TOPRIGHT", f, "TOPRIGHT", -22, FEATURED_FRONT_TOP_Y)
    f.titleMiddle = f:CreateTexture(nil, "ARTWORK", nil, 0)
    f.titleMiddle:SetHorizTile(true)
    f.titleMiddle:SetPoint("TOPLEFT", f.titleLeft, "TOPRIGHT", -60, 0)
    f.titleMiddle:SetPoint("BOTTOMRIGHT", f.titleRight, "BOTTOMLEFT", 60, 0)

    f.titleFs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.titleFs:SetPoint("TOP", f.titleMiddle, "TOP", 0, 0)
    f.titleFs:SetPoint("BOTTOM", f.titleMiddle, "BOTTOM", 0, 0)
    f.titleFs:SetPoint("LEFT", f, "LEFT", 22, 0)
    f.titleFs:SetPoint("RIGHT", f, "RIGHT", -22, 0)
    f.titleFs:SetJustifyH("CENTER")
    f.titleFs:SetJustifyV("MIDDLE")
    f.titleFs:SetShadowOffset(0, 0)
    f.titleFs:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    f.titleFs:SetText(L.NEXT_OBJECTIVE_HEADER or "Next Objective")

    -- Nom de la zone : centre horizontal du panneau, sous le ruban.
    f.frontNameFs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.frontNameFs:SetPoint("TOP", f.titleMiddle, "BOTTOM", 0, -16)
    f.frontNameFs:SetPoint("LEFT", f, "LEFT", 22, 0)
    f.frontNameFs:SetPoint("RIGHT", f, "RIGHT", -22, 0)
    f.frontNameFs:SetJustifyH("CENTER")
    f.frontNameFs:SetWordWrap(false)
    f.frontNameFs:SetMaxLines(1)
    f.frontNameFs:SetTextColor(GOLD[1], GOLD[2], GOLD[3])

    -- Vignette de hauteur constante, quelle que soit la hauteur du panneau principal.
    f.artFrame = Overlord.UI.CreateWC3SubPanel(f, FEATURED_FRONT_PANEL_WIDTH - 48, FEATURED_FRONT_ART_HEIGHT)
    f.artFrame:SetPoint("TOP", f.frontNameFs, "BOTTOM", 0, -12)

    f.vignette = f.artFrame:CreateTexture(nil, "ARTWORK")
    f.vignette:SetPoint("CENTER", f.artFrame, "CENTER", 0, 0)
    f.vignette:SetSize(FEATURED_FRONT_PANEL_WIDTH - 56, FEATURED_FRONT_ART_HEIGHT - 8)

    f.bodyFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    f.bodyFs:SetPoint("TOPLEFT", f.artFrame, "BOTTOMLEFT", 4, -16)
    f.bodyFs:SetPoint("TOPRIGHT", f.artFrame, "BOTTOMRIGHT", -4, -16)
    f.bodyFs:SetJustifyH("CENTER")
    f.bodyFs:SetJustifyV("TOP")
    f.bodyFs:SetWordWrap(true)
    f.bodyFs:SetTextColor(1, 1, 1)

    f.objectiveDetailsFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.objectiveDetailsFs:SetPoint("TOPLEFT", f.bodyFs, "BOTTOMLEFT", 0, -NEXT_OBJECTIVE_DETAILS_GAP)
    f.objectiveDetailsFs:SetPoint("TOPRIGHT", f.bodyFs, "BOTTOMRIGHT", 0, -NEXT_OBJECTIVE_DETAILS_GAP)
    f.objectiveDetailsFs:SetJustifyH("CENTER")
    f.objectiveDetailsFs:SetJustifyV("TOP")
    f.objectiveDetailsFs:SetWordWrap(true)
    f.objectiveDetailsFs:SetSpacing(3)
    f.objectiveDetailsFs:SetTextColor(0.82, 0.82, 0.78)
    f.objectiveDetailsFs:Hide()

    -- Bloc activite recente : hauteur recalee sur la grille d'actions (ApplyFeaturedFrontActivityLayout).
    local actionsCard = Overlord.UI.actionsCard
    local activityPanelHeight = actionsCard and actionsCard:GetHeight() or 138
    f.activityPanel = Overlord.UI.CreateWC3SubPanel(
        f, FEATURED_FRONT_PANEL_WIDTH - 48, activityPanelHeight)
    f.activityPanel:SetPoint("TOP", actionsCard, "TOP", 0, 0)
    f.activityPanel:SetPoint("LEFT", f, "LEFT", 24, 0)
    f.activityPanel:SetPoint("RIGHT", f, "RIGHT", -24, 0)
    f.activityPanel:Hide()

    f.activityScroll, f.activityRowsContent = Overlord.UI:CreateCleanScroll(
        f.activityPanel,
        FEATURED_FRONT_PANEL_WIDTH - 48 - FEATURED_FRONT_ACTIVITY_RAIL_W,
        math.max(1, activityPanelHeight
            - FEATURED_FRONT_ACTIVITY_TITLE_H - FEATURED_FRONT_ACTIVITY_BOTTOM_PAD),
        FEATURED_FRONT_ACTIVITY_ROW_H + FEATURED_FRONT_ACTIVITY_ROW_GAP,
        false)
    f.activityScroll:ClearAllPoints()
    f.activityScroll:SetPoint(
        "TOPLEFT", f.activityPanel, "TOPLEFT", 0, -FEATURED_FRONT_ACTIVITY_TITLE_H)
    f.activityScroll:SetPoint(
        "BOTTOMRIGHT", f.activityPanel, "BOTTOMRIGHT", -FEATURED_FRONT_ACTIVITY_RAIL_W,
        FEATURED_FRONT_ACTIVITY_BOTTOM_PAD)
    f.activityScroll:Hide()

    if Overlord.Ressources then
        f.coinsRow = Overlord.Popups:CreateFeaturedFrontCoinsPanel(f)
        f.activityFooter = f.coinsRow
    end

    f.activityTitleFs = f.activityPanel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.activityTitleFs:SetPoint("TOP", f.activityPanel, "TOP", 0, -8)
    f.activityTitleFs:SetPoint("BOTTOM", f.activityPanel, "TOP", 0, -FEATURED_FRONT_ACTIVITY_TITLE_H)
    f.activityTitleFs:SetPoint("LEFT", f.activityPanel, "LEFT", 10, 0)
    f.activityTitleFs:SetPoint("RIGHT", f.activityPanel, "RIGHT", -10, 0)
    f.activityTitleFs:SetJustifyH("CENTER")
    f.activityTitleFs:SetJustifyV("MIDDLE")
    f.activityTitleFs:SetTextColor(GOLD[1], GOLD[2], GOLD[3])

    -- L'icone est separee du texte afin de ne pas decaler le titre visuellement.
    f.activityTitleIcon = f.activityPanel:CreateTexture(nil, "OVERLAY")
    f.activityTitleIcon:SetSize(14, 14)
    f.activityTitleIcon:SetPoint("TOPLEFT", f.activityPanel, "TOPLEFT", 10, -11)
    if f.activityTitleIcon.SetAtlas then
        pcall(f.activityTitleIcon.SetAtlas, f.activityTitleIcon, FEATURED_FRONT_ACTIVITY_TITLE_ICON, false)
    end

    f.activityRows = {}
    local rowTop = 0
    for i = 1, FEATURED_FRONT_ACTIVITY_MAX_ROWS do
        local row = CreateFeaturedFrontActivityRow(f.activityRowsContent)
        row:SetPoint("TOPLEFT", f.activityRowsContent, "TOPLEFT", 0,
            rowTop - (i - 1) * (FEATURED_FRONT_ACTIVITY_ROW_H + FEATURED_FRONT_ACTIVITY_ROW_GAP))
        row:SetPoint("TOPRIGHT", f.activityRowsContent, "TOPRIGHT", 0,
            rowTop - (i - 1) * (FEATURED_FRONT_ACTIVITY_ROW_H + FEATURED_FRONT_ACTIVITY_ROW_GAP))
        f.activityRows[i] = row
    end

    -- Le volet lateral possede l'activite et son ticker : le replier arrete tout
    -- travail periodique, puis la reouverture repeint immediatement la carte.
    f:SetScript("OnShow", function(self)
        StartFeaturedFrontActivityTicker()
        ApplyFeaturedFrontActivity(self)
        Overlord.Popups:RefreshNextObjective()
        Overlord.Popups:RefreshFeaturedFrontCoins()
    end)
    f:SetScript("OnHide", function()
        StopFeaturedFrontActivityTicker()
    end)

    featuredFrontFrame = f
    Overlord.Popups:RefreshFeaturedFrontCoins()
    SyncFeaturedFrontPanelAnchors()
    SetFeaturedFrontExpanded(IsFeaturedFrontExpanded(), false)
    return f
end

ApplyFeaturedFrontContent = function(f, frontId)
    if not f or not Overlord.Fronts then return false end
    local city, siegeText, gateFrontId
    if not frontId then city, siegeText, gateFrontId = GetSiegeObjective() end
    local artFrontId = frontId or gateFrontId
    local art = artFrontId and Overlord.Fronts:GetFeaturedFrontArtPath(artFrontId)
    if not artFrontId and Overlord.Fronts.GetHomeArtPath then
        art = Overlord.Fronts:GetHomeArtPath()
    end
    local name = city or frontId and Overlord.Fronts:GetFeaturedFrontDisplayName(frontId)
    -- (Not there yet: which front is open, and no point of it.)
    local away = frontId and GetObjectiveFrontId() ~= frontId
    local zone = frontId and not away and Overlord.Zones and Overlord.Zones.GetNextObjectiveZone
        and Overlord.Zones:GetNextObjectiveZone(frontId)
    local assaultFrom, assaultSide
    if frontId and not away then assaultFrom, assaultSide = GetPendingAssault(frontId) end
    -- (Every point is ours: the capital is next, as soon as its hour comes.)
    if assaultFrom and assaultSide == Overlord.PlayerFaction then
        zone = Overlord.Fronts:GetZone(Overlord.Fronts:GetEnemyCapitalId(assaultSide, frontId), frontId)
    end
    -- (Our own capital under assault locks all the rest: it is the place to be.)
    if not zone and frontId and not away then
        local own = Overlord.Fronts:GetZone(Overlord.Fronts:GetCapitalId(Overlord.PlayerFaction, frontId), frontId)
        if own and own.status == "in_progress" and own.owner ~= Overlord.PlayerFaction then zone = own end
    end
    local text = zone and zone.name or siegeText or away and L.NEXT_OBJECTIVE_DAY_FRONT
        or (frontId and (L.NEXT_OBJECTIVE_NONE or "No objective available")
        or (L.NEXT_OBJECTIVE_OUTSIDE_FRONT or "Enter a war front to see your next objective."))
    local pendingSync = zone and Overlord.IsLoginZoneDisplayPending and Overlord:IsLoginZoneDisplayPending(zone)
    if pendingSync then
        text = L.MAP_SYNC_PENDING or "SYNC"
    end
    local details = ""
    if zone and not pendingSync and Overlord.ZoneIndicator and Overlord.ZoneIndicator.GetObjectiveDetails then
        details = Overlord.ZoneIndicator:GetObjectiveDetails(zone)
    end
    if assaultFrom then
        details = (details ~= "" and details .. "\n" or "")
            .. string.format(L.CAMPAIGN_ASSAULT_AT or "Capital assault possible at %s", date("%H:%M", assaultFrom))
    end
    if not name and not frontId and Overlord.Fronts.GetHomeMotto then
        name = Overlord.Fronts:GetHomeMotto()
    end
    name = name or (L.NEXT_OBJECTIVE_NO_FRONT or "Outside a war front")
    if f._objectiveArt ~= art then
        f._objectiveArt = art
        f.vignette:SetTexture(art)
        f._activityLayoutKey = nil
    end
    if f._objectiveFrontName ~= name then
        f._objectiveFrontName = name
        f.frontNameFs:SetText(name)
    end
    if f._objectiveText ~= text then
        f._objectiveText = text
        f.bodyFs:SetText(text)
    end
    if f.objectiveDetailsFs and f._objectiveDetails ~= details then
        f._objectiveDetails = details
        f.objectiveDetailsFs:SetText(details)
        f.objectiveDetailsFs:SetShown(details ~= "")
    end
    ApplyFeaturedFrontActivityLayout(f) -- cached by dimensions, including main-panel resizing
    lastFeaturedFrontLoadedId = frontId
    return true
end

-- Reuse the panel's one-second UI tick. Hidden/collapsed panels
-- do no objective scans, and unchanged text/texture is not painted again.
function Overlord.Popups:RefreshNextObjective()
    if not featuredFrontFrame or not featuredFrontFrame:IsVisible() then return end
    ApplyFeaturedFrontContent(featuredFrontFrame, ResolveObjectiveFrontId())
end

LoadFeaturedFrontContent = function()
    if not Overlord.Fronts then return false end
    local frontId = ResolveObjectiveFrontId()
    local f = EnsureFeaturedFrontFrame()
    if not f then return false end
    local faction = Overlord.PlayerFaction or UnitFactionGroup("player")
    ApplyFeaturedFrontHeader(f, faction)
    ApplyFeaturedFrontTitleRibbon(f, faction)
    return ApplyFeaturedFrontContent(f, frontId)
end

ToggleFeaturedFrontExpanded = function()
    local expanded = not (featuredFrontFrame and featuredFrontFrame:IsShown())
    if expanded and not LoadFeaturedFrontContent() then
        return
    end
    SetFeaturedFrontExpanded(expanded, true)
end

function Overlord.Popups:ShowFeaturedFrontDialog(forcePreview)
    if not forcePreview and self:HasShownFeaturedFrontToday() then return false end
    if not LoadFeaturedFrontContent() then return false end
    if Overlord.UI then
        Overlord.UI:Show()
    end
    local f = featuredFrontFrame
    if not f then return false end
    f._previewOnly = forcePreview and true or nil
    SetFeaturedFrontExpanded(true, true)
    if featuredFrontToggleBtn then featuredFrontToggleBtn:Show() end
    if not forcePreview then
        self:MarkFeaturedFrontShownToday()
    end
    return true
end

-- Onglet fleche sur le bord gauche du panneau principal ; restaure l'etat replie/deplie.
function Overlord.Popups:SyncFeaturedFrontDock()
    if not Overlord.Fronts then return end
    if Overlord.UI and Overlord.UI.Initialize then
        Overlord.UI:Initialize()
    end
    local mainFrame = GetMainPanelFrame()
    if not mainFrame then return end
    EnsureFeaturedFrontToggle(mainFrame)
    if featuredFrontToggleBtn then
        featuredFrontToggleBtn:Show()
    end
    if IsFeaturedFrontExpanded() then
        local frontId = ResolveObjectiveFrontId()
        local needsLoad = not featuredFrontFrame
            or not featuredFrontFrame:IsShown()
            or lastFeaturedFrontLoadedId ~= frontId
        if needsLoad then
            if LoadFeaturedFrontContent() then
                SetFeaturedFrontExpanded(true, false)
            end
        else
            SetFeaturedFrontExpanded(true, false)
            self:RefreshNextObjective()
        end
    elseif featuredFrontFrame then
        SetFeaturedFrontExpanded(false, false)
    else
        SyncFeaturedFrontPanelAnchors()
        ApplyFeaturedFrontToggleArrow(false)
    end
end

function Overlord.Popups:TryShowFeaturedFrontOnLogin()
    if not CanAutoShowPersistentPopup() then return false end
    if Overlord.InstanceSuspended or not Overlord.IsInitialized then return false end
    if dialogFrame and dialogFrame:IsShown() then return false end
    if Overlord.CampaignNotice and Overlord.CampaignNotice:IsShown() then return false end
    -- The player closed the panel: the daily front stays on its arrow and never reopens
    -- the panel (Show used to flip the saved choice back to open every new day).
    if OverlordDB and type(OverlordDB.config) == "table"
        and OverlordDB.config.uiVisible == false then return false end
    MigrateLegacyPopupFlags()
    if self:HasShownFeaturedFrontToday() then return false end
    return self:ShowFeaturedFrontDialog(false)
end

-- ---------------------------------------------------------------------------
-- Annonces enregistrees (ajouter ici les futurs popups one-shot)
-- ---------------------------------------------------------------------------

-- Une fois par compte : jamais vu (nouvelle install ou veterane sans popupsSeen).
Overlord.Popups:RegisterLoginAnnouncement({
    id = WELCOME_POPUP_ID,
    title = function()
        return GetWelcomePopupTitle()
    end,
    body = function()
        return GetWelcomePopupBody()
    end,
    opts = { showBookIcon = true, showGuideButton = true, playFactionHorn = true },
})

-- Annonce one-shot Forever : fronts v1, hors contenu Retail.
Overlord.Popups:RegisterLoginAnnouncement({
    id = FOREVER_LAUNCH_POPUP_ID,
    title = function()
        return L.POPUP_UPDATE_FOREVER_1000_TITLE
    end,
    body = function()
        return L.POPUP_UPDATE_FOREVER_1000_BODY
    end,
    -- (3.0.0: the notice of the moving front takes its place.)
    when = function() return not (Overlord.Fronts and Overlord.Fronts.CAMPAIGN) end,
    opts = { showFactionSeal = true, addonSoundKey = "faction_call", dialogLayout = "patchNotes" },
})

-- 3.0.0: the war campaign, in a window of its own (CampaignNotice.lua).
Overlord.Popups:RegisterLoginAnnouncement({
    id = "war_campaign_3",
    when = function() return Overlord.Fronts ~= nil and Overlord.Fronts.CAMPAIGN == true and Overlord.CampaignNotice ~= nil end,
    show = function(after) return Overlord.CampaignNotice:Show(after) end,
})

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["Popups.lua"] = function() return { GOLD = GOLD, TUTORIAL_ICON = TUTORIAL_ICON, WELCOME_BOOK_ICON_SIZE = WELCOME_BOOK_ICON_SIZE, WELCOME_BOOK_ICON_GAP = WELCOME_BOOK_ICON_GAP, WELCOME_FACTION_SEAL_SIZE = WELCOME_FACTION_SEAL_SIZE, WELCOME_FACTION_SEAL_ATLAS = WELCOME_FACTION_SEAL_ATLAS, WELCOME_POPUP_ID = WELCOME_POPUP_ID, FOREVER_LAUNCH_POPUP_ID = FOREVER_LAUNCH_POPUP_ID, FEATURED_FRONT_POPUP_ID = FEATURED_FRONT_POPUP_ID, FEATURED_FACTION_HEADER_ATLAS = FEATURED_FACTION_HEADER_ATLAS, FEATURED_FACTION_HEADER_YOFFSET = FEATURED_FACTION_HEADER_YOFFSET, FEATURED_FACTION_HEADER_SCALE = FEATURED_FACTION_HEADER_SCALE, FEATURED_FACTION_TITLE_ATLAS = FEATURED_FACTION_TITLE_ATLAS, FEATURED_FRONT_PANEL_WIDTH = FEATURED_FRONT_PANEL_WIDTH, FEATURED_FRONT_TOGGLE_W = FEATURED_FRONT_TOGGLE_W, FEATURED_FRONT_TOGGLE_H = FEATURED_FRONT_TOGGLE_H, FEATURED_FRONT_SPINE_OVERLAP = FEATURED_FRONT_SPINE_OVERLAP, FEATURED_FRONT_LAYOUT_VERSION = FEATURED_FRONT_LAYOUT_VERSION, FEATURED_FRONT_ACTIVITY_ROW_H = FEATURED_FRONT_ACTIVITY_ROW_H, FEATURED_FRONT_ACTIVITY_ROW_GAP = FEATURED_FRONT_ACTIVITY_ROW_GAP, FEATURED_FRONT_ACTIVITY_MAX_ROWS = FEATURED_FRONT_ACTIVITY_MAX_ROWS, FEATURED_FRONT_ACTIVITY_VISIBLE_ROWS = FEATURED_FRONT_ACTIVITY_VISIBLE_ROWS, FEATURED_FRONT_ACTIVITY_TITLE_H = FEATURED_FRONT_ACTIVITY_TITLE_H, FEATURED_FRONT_ACTIVITY_BOTTOM_PAD = FEATURED_FRONT_ACTIVITY_BOTTOM_PAD, FEATURED_FRONT_BODY_ACTIVITY_GAP = FEATURED_FRONT_BODY_ACTIVITY_GAP, NEXT_OBJECTIVE_DETAILS_GAP = NEXT_OBJECTIVE_DETAILS_GAP, FEATURED_FRONT_BOTTOM_PAD = FEATURED_FRONT_BOTTOM_PAD, FEATURED_FRONT_ACTIVITY_RAIL_W = FEATURED_FRONT_ACTIVITY_RAIL_W, FEATURED_FRONT_FOOTER_GAP = FEATURED_FRONT_FOOTER_GAP, FEATURED_FRONT_ACTIONS_GAP = FEATURED_FRONT_ACTIONS_GAP, FEATURED_FRONT_ACTIVITY_ICON = FEATURED_FRONT_ACTIVITY_ICON, FEATURED_FRONT_ACTIVITY_STAR = FEATURED_FRONT_ACTIVITY_STAR, FEATURED_FRONT_ACTIVITY_TITLE_ICON = FEATURED_FRONT_ACTIVITY_TITLE_ICON, FEATURED_FRONT_ACTIVITY_STAR_ATLAS = FEATURED_FRONT_ACTIVITY_STAR_ATLAS, FEATURED_FRONT_ART_HEIGHT = FEATURED_FRONT_ART_HEIGHT, FEATURED_FRONT_TOP_Y = FEATURED_FRONT_TOP_Y, PANEL_LINK = PANEL_LINK, dialogFrame = dialogFrame, featuredFrontFrame = featuredFrontFrame, featuredFrontToggleBtn = featuredFrontToggleBtn, pendingSeenId = pendingSeenId, pendingLoginChain = pendingLoginChain, loginAnnouncements = loginAnnouncements, quickGuideFrame = quickGuideFrame, quickGuidePage = quickGuidePage, GUIDE_PAGE_COUNT = GUIDE_PAGE_COUNT, GUIDE_FRAME_W = GUIDE_FRAME_W, GUIDE_FRAME_H = GUIDE_FRAME_H, GUIDE_FRAME_PAD = GUIDE_FRAME_PAD } end
Overlord.MemoryParts["Popups.lua#2"] = function() return { GUIDE_MINE_ATLAS = GUIDE_MINE_ATLAS, GUIDE_ICON_SIZE = GUIDE_ICON_SIZE, GUIDE_BULLET = GUIDE_BULLET, GUIDE_COMMANDS = GUIDE_COMMANDS, GUIDE_PAGE_TITLES = GUIDE_PAGE_TITLES, cachedGuideBody = cachedGuideBody, cachedGuideBodyLocale = cachedGuideBodyLocale, cachedGuideScrollHeights = cachedGuideScrollHeights, EnsureFeaturedFrontToggle = EnsureFeaturedFrontToggle, EnsureFeaturedFrontFrame = EnsureFeaturedFrontFrame, ApplyFeaturedFrontContent = ApplyFeaturedFrontContent, ApplyFeaturedFrontActivity = ApplyFeaturedFrontActivity, LoadFeaturedFrontContent = LoadFeaturedFrontContent, ToggleFeaturedFrontExpanded = ToggleFeaturedFrontExpanded, StartFeaturedFrontActivityTicker = StartFeaturedFrontActivityTicker, StopFeaturedFrontActivityTicker = StopFeaturedFrontActivityTicker, lastFeaturedFrontLoadedId = lastFeaturedFrontLoadedId, FEATURED_FRONT_ACTIVITY_REFRESH_INTERVAL = FEATURED_FRONT_ACTIVITY_REFRESH_INTERVAL, featuredFrontActivityTicker = featuredFrontActivityTicker, FRONT_FIGHT_BRACKETS = FRONT_FIGHT_BRACKETS } end
