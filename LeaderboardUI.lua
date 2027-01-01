-- LeaderboardUI.lua - Tableau de classement (style roster guilde officiel Blizzard)
Overlord = Overlord or {}
Overlord.LeaderboardUI = {}

local L = Overlord.L

local lbFrame = nil
local rows = {}
local guildRows = {}
local guildKeepRows = {}
local outpostRows = {}
-- Kills : 10 lignes visibles, scroll au-dela (meme principe que les listes Captures)
local MAX_VISIBLE_KILL_ROWS = 10
local KILL_ROW_HEIGHT = 26
-- Le cache fournit les 5000 premiers ; seules les lignes visibles ont une frame.
-- Nombre max de lignes affichables dans les listes Captures (avec scroll au-dela)
local MAX_CAPTURE_LINES = Overlord.Leaderboard.CAPTURE_RANK_LIMIT or 500
-- Meme hauteur de ligne que le classement kills (aspect unifie)
local CAPTURE_ROW_HEIGHT = 30
local GUILD_ROW_HEIGHT = 24
local VIRTUAL_ROW_OVERSCAN = 2
local GUILD_KEEP_ICON = 18
-- Colonne droite : guildes, puis fortins et avant-postes
local LB_MAIN_W = 418
-- Guildes : un seul tableau, tues et cote cote a cote (372 px). Fortins et avant-postes
-- se partagent le reste a egalite ; la fenetre garde sa largeur (1550).
local LB_GUILD_KILLS_W = 372
local LB_GUILD_KEEP_W = 336
local LB_OUTPOST_W = 336
local LB_COL_GAP = 12
-- Cote des guildes (tues + captures) : derniere colonne du tableau des guildes, 296..354,
-- le rail de defilement a sa droite. Le tri et l'infobulle vivent dans cette table (pas
-- de local de plus au niveau du fichier).
local GuildRating = { COL_POINTS = 139, POINTS_W = 58 }
-- Marge interieure : le cadre en bois des panneaux Blizzard est epais.
local LB_FRAME_PAD = 26
-- Le classement s'affiche 20 % plus grand que l'echelle de l'interface Overlord
-- (toujours ramene a la taille de l'ecran).
local LB_SIZE_BOOST = 1.2
-- Illustration du siege (fond de l'ecran d'accueil de Battle for Azeroth, 2048 x 1024) en
-- voile sur la fenetre. alpha regle sa presence.
local LB_KEYART = {
    texture = "Interface\\GLUES\\MODELS\\UI_MAINMENU_BFA_LOWBANDWIDTH\\UI_MainMenu_BattleForAzeroth_LowBandwidth",
    alpha = 0.18,
    ratio = 2,
}
local LB_FRAME_W = LB_FRAME_PAD + LB_MAIN_W + LB_COL_GAP + LB_GUILD_KILLS_W + LB_COL_GAP
    + LB_GUILD_KEEP_W + LB_COL_GAP + LB_OUTPOST_W + LB_FRAME_PAD
-- Colonnes guildes sur panneau 372 (centre a 186) : rang 8..40, nom 44..172,
-- membres 174..234, VH 236..294, cote 296..354. VH sur 58 px : les totaux de guilde
-- depassent 10 000 (5-6 chiffres) ; le rang reserve quatre chiffres.
local LB_GUILD_COL_RANK = -162
local LB_GUILD_COL_NAME = -78
local LB_GUILD_COL_MEMBERS = 18
local LB_GUILD_COL_KILLS = 79
local LB_GUILD_NAME_W = 128
local LB_GUILD_RANK_W = 32
local LB_GUILD_MEMBERS_W = 60
local LB_GUILD_KILLS_TEXT_W = 58
-- Fortins : 3 colonnes (fort, guilde, captures). Panneau de 336 (centre a 168) :
-- icone + nom 8..130, guilde 134..244, captures 246..306 (60 px : « Eroberungen ») ; les
-- 30 px de droite restent au bouton de l'en-tete des avant-postes et au rail.
local LB_GK_KEEP_LEFT = 8
-- Two columns, site then holder (no count column, it read as the holder's captures).
-- Row 336 px: icon 8..26, site name 30..160, holder 166..306 (the scroll rail after it).
local LB_GK_KEEP_NAME_W = 130
local LB_GK_COL_KEEP = -84
local LB_GK_COL_GUILD = 68
local LB_GK_GUILD_NAME_W = 140
-- Avant-postes : 2 colonnes (site, guilde)
local LB_OP_OUTPOST_LEFT = LB_GK_KEEP_LEFT
local LB_OP_OUTPOST_NAME_W = LB_GK_KEEP_NAME_W
local LB_OP_COL_OUTPOST = LB_GK_COL_KEEP
local LB_OP_COL_GUILD = LB_GK_COL_GUILD
local LB_OP_GUILD_NAME_W = LB_GK_GUILD_NAME_W
-- Limite gauche de la colonne guilde (evite le chevauchement avec l'avant-poste)
local LB_OP_GUILD_COL_LEFT = (LB_OUTPOST_W / 2) + LB_OP_COL_GUILD - (LB_OP_GUILD_NAME_W / 2)
local LB_OP_GUILD_COL_RIGHT = LB_OP_GUILD_COL_LEFT + LB_OP_GUILD_NAME_W
local LB_OP_OUTPOST_NAME_MAX_W = LB_OP_GUILD_COL_LEFT - 4 - (LB_OP_OUTPOST_LEFT + GUILD_KEEP_ICON + 4)
-- Espacement vertical entre sections
local LB_GAP_SECTION = 12
local LB_GAP_HEADER = 4
-- Disposition type roster guilde (worldofwarcraft.blizzard.com)
local LB_ROW_PAD = 10
local LB_KILLS_SCROLL_GUTTER = 20
local LB_KILLS_RIGHT = LB_ROW_PAD + LB_KILLS_SCROLL_GUTTER
local LB_CAPTURE_PANEL_W = math.floor(LB_MAIN_W * 0.5)
local LB_ICON_SIZE = 22
local LB_HEADER_H = 24
-- Colonnes kills : # / icones race+classe compacts, nom elargi, tues fixe (roster Blizzard).
local LB_KILL_COL_RANK_W = 34
local LB_KILL_COL_ICON_W = 34
local LB_KILL_COL_KILLS_W = 50
-- 2.5.2: the killing blow column right of the honorable kills, and the table's sort (functions
-- next to GuildRating's). Its width comes out of the player name.
local PlayerSort = { KB_W = 42 }
-- Captures : deux icones compactes, nom lisible et compteur fixe.
local LB_CAPTURE_ROW_PAD = 4
local LB_CAPTURE_SCROLL_GUTTER = 18
local LB_CAPTURE_COL_ICON_W = 24
local LB_CAPTURE_COL_COUNT_W = 32

local function GetKillTableInnerLeft()
    return LB_ROW_PAD
end

local function GetKillTableInnerRight(panelW)
    return (panelW or LB_MAIN_W) - LB_KILLS_RIGHT
end

local function GetKillLayoutSegments(panelW)
    local left = GetKillTableInnerLeft()
    local right = GetKillTableInnerRight(panelW)
    local rankLeft = left
    local raceLeft = rankLeft + LB_KILL_COL_RANK_W
    local classLeft = raceLeft + LB_KILL_COL_ICON_W
    local playerLeft = classLeft + LB_KILL_COL_ICON_W
    local kbLeft = right - PlayerSort.KB_W
    local killsLeft = kbLeft - LB_KILL_COL_KILLS_W
    return {
        rank = {
            left = rankLeft,
            right = raceLeft,
            center = rankLeft + LB_KILL_COL_RANK_W * 0.5,
            width = LB_KILL_COL_RANK_W,
        },
        race = {
            left = raceLeft,
            right = classLeft,
            center = raceLeft + LB_KILL_COL_ICON_W * 0.5,
            width = LB_KILL_COL_ICON_W,
        },
        class = {
            left = classLeft,
            right = playerLeft,
            center = classLeft + LB_KILL_COL_ICON_W * 0.5,
            width = LB_KILL_COL_ICON_W,
        },
        player = {
            left = playerLeft,
            right = killsLeft,
            center = (playerLeft + killsLeft) * 0.5,
            width = killsLeft - playerLeft,
        },
        kills = {
            left = killsLeft,
            right = kbLeft,
            center = killsLeft + LB_KILL_COL_KILLS_W * 0.5,
            width = LB_KILL_COL_KILLS_W,
        },
        kb = {
            left = kbLeft,
            right = right,
            center = kbLeft + PlayerSort.KB_W * 0.5,
            width = PlayerSort.KB_W,
        },
    }
end

local function GetCaptureLayoutSegments(panelW)
    local left = LB_CAPTURE_ROW_PAD
    local right = (panelW or LB_CAPTURE_PANEL_W)
        - LB_CAPTURE_ROW_PAD - LB_CAPTURE_SCROLL_GUTTER
    local raceLeft = left
    local classLeft = raceLeft + LB_CAPTURE_COL_ICON_W
    local nameLeft = classLeft + LB_CAPTURE_COL_ICON_W
    local countLeft = right - LB_CAPTURE_COL_COUNT_W
    return {
        race = {
            left = raceLeft,
            right = classLeft,
            center = raceLeft + LB_CAPTURE_COL_ICON_W * 0.5,
            width = LB_CAPTURE_COL_ICON_W,
        },
        class = {
            left = classLeft,
            right = nameLeft,
            center = classLeft + LB_CAPTURE_COL_ICON_W * 0.5,
            width = LB_CAPTURE_COL_ICON_W,
        },
        name = {
            left = nameLeft,
            right = countLeft,
            center = (nameLeft + countLeft) * 0.5,
            width = countLeft - nameLeft,
        },
        count = {
            left = countLeft,
            right = right,
            center = countLeft + LB_CAPTURE_COL_COUNT_W * 0.5,
            width = LB_CAPTURE_COL_COUNT_W,
        },
    }
end
-- Aligne sur Leaderboard:NormalizeClassTokenForDisplay (trim, majuscules, token valide).
local function ResolveClassTokenForUI(class)
    if Overlord.Leaderboard and Overlord.Leaderboard.NormalizeClassTokenForDisplay then
        local t = Overlord.Leaderboard:NormalizeClassTokenForDisplay(class)
        if t then return t end
    end
    if not class or class == "" then return "UNKNOWN" end
    return string.upper((class:match("^%s*(.-)%s*$") or class))
end

local function GetClassColor(class)
    local token = ResolveClassTokenForUI(class)
    if RAID_CLASS_COLORS and token and RAID_CLASS_COLORS[token] then
        local c = RAID_CLASS_COLORS[token]
        return c.r, c.g, c.b
    end
    return nil, nil, nil
end

-- Nom captures : meme resolution de token que SetClassIcon (evite icone classe + nom couleur faction).
local function GetCaptureRowNameColor(entry, capClass, P)
    local token = ResolveClassTokenForUI((type(capClass) == "string" and capClass ~= "") and capClass or nil)
    if token ~= "UNKNOWN" then
        local r, g, b = GetClassColor(token)
        if r and g and b then
            return r, g, b
        end
    end
    if entry and entry.faction == "Horde" then
        return 1.0, 0.40, 0.27
    end
    if entry and entry.faction == "Alliance" then
        return 0.427, 0.702, 0.949
    end
    return P.gray[1], P.gray[2], P.gray[3]
end

local function SetClassIcon(texture, class)
    if not texture then return end
    if not class then texture:Hide(); return end
    if Overlord.UI and Overlord.UI.SetClassIcon then
        Overlord.UI.SetClassIcon(texture, class)
        texture:Show()
        return
    end
    texture:Hide()
end

local function SetRaceIcon(texture, raceFile, sex)
    if not texture then return false end
    if Overlord.UI then
        local race = raceFile
        if Overlord.Sync and Overlord.Sync.NormalizeRaceFileToken then
            race = Overlord.Sync:NormalizeRaceFileToken(raceFile)
        end
        if race and race ~= "" and Overlord.UI.SetClassicRaceIcon then
            local gender = tonumber(sex) == 3 and "female" or "male"
            if Overlord.UI.SetClassicRaceIcon(texture, race .. "-" .. gender) then
                return true
            end
        end
        -- Les races absentes de la feuille Classic conservent leur portrait Blizzard.
        if Overlord.UI.SetRaceIcon then
            return Overlord.UI.SetRaceIcon(texture, raceFile, sex)
        end
    end
    texture:Hide()
    return false
end

-- Couleurs du medal (rang 1, 2, 3)
local MEDAL_COLORS = {
    {1.0, 0.84, 0.0},
    {0.75, 0.75, 0.75},
    {0.80, 0.50, 0.20},
}

-- Faction crests (domination bar / chat alert logos) and row glows: podium rows
-- carry a faint medal tint, the player's own row (or guild) a gold one. Painted
-- only when a row's paint key changes, like the rest of the virtual rows.
local LB_CREST = {
    Alliance = "Interface\\Timer\\Alliance-Logo",
    Horde = "Interface\\Timer\\Horde-Logo",
}
local function LbCrestMarkup(faction, size)
    local path = LB_CREST[faction]
    return path and ("|T" .. path .. ":" .. (size or 16) .. ":" .. (size or 16) .. "|t") or ""
end
local function ApplyLbRowGlow(row, rank, isOwn)
    local glow = row.glow
    if not glow then return end
    local medal = MEDAL_COLORS[rank]
    if isOwn then
        glow:SetColorTexture(1.0, 0.82, 0.0, 0.16)
        glow:Show()
    elseif medal then
        glow:SetColorTexture(medal[1], medal[2], medal[3], 0.08)
        glow:Show()
    else
        glow:Hide()
    end
end

-- Rafraichissement differe (sync / nameplates / changement de zone).
local lbRefreshPending = false
local lbRefreshLastAt = 0
local lbRefreshToken = 0
local LB_REFRESH_MIN_INTERVAL = 1
local LB_REFRESH_DEBOUNCE = 0.12
local lbSectionsLayoutDone = false
local RenderKillRows
local RenderGuildRows
local RenderGuildKeepRows
local RenderOutpostRows
local RenderCaptureRows
-- Paint bookkeeping (virtual ring rows, PaintView's per-list "nothing changed" test).
-- paintGen moves on every Show/Hide: a reopened window always gets a full pass.
local LbPerf = { paintGen = 0, metaMiss = false }
-- Hidden prebuild of the window and its row pools (see LbBuild.Body, near Show).
local LbBuild = {}

local function CachedMeta(metaCache, name)
    local e = metaCache and metaCache[name]
    if e then return e[1], e[2], e[3], e[4] end
    -- Live lookup: a list painted through it cannot be skipped by PaintView.
    LbPerf.metaMiss = true
    if Overlord.Leaderboard then
        local c, f = Overlord.Leaderboard:GetExportPlayerMeta(name)
        local race, raceSex = "", 0
        if Overlord.Leaderboard.GetExportPlayerRace then
            race, raceSex = Overlord.Leaderboard:GetExportPlayerRace(name)
        end
        return c, f, race, raceSex
    end
    return "", "", "", 0
end

local function GetGuildKeepSiteDisplayName(siteKey)
    if not siteKey or siteKey == "" or not Overlord.GuildKeep then return "" end
    local site = Overlord.GuildKeep:GetSite(siteKey)
    if not site then return "" end
    if Overlord.GuildKeep.GetShortDisplayName then
        return Overlord.GuildKeep:GetShortDisplayName(site)
    end
    return (site.displayNameKey and L and L[site.displayNameKey]) or ""
end

local function GetOutpostSiteDisplayName(siteKey)
    if not siteKey or siteKey == "" or not Overlord.Outpost then return "" end
    local site = Overlord.Outpost:GetSite(siteKey)
    if not site then return "" end
    if Overlord.Outpost.GetShortDisplayName then
        return Overlord.Outpost:GetShortDisplayName(site)
    end
    return (site.displayNameKey and L and L[site.displayNameKey]) or ""
end

-- Mesure fiable par police (GetStringWidth renvoie 0 sur les lignes cachees).
local lbMeasureByFont = {}
local lbTruncateCache = {}
local lbTruncateCacheCount = 0
-- Large enough that scrolling a long outpost list does not flush the visible rows;
-- still reset when full, so memory stays bounded (short strings).
local LB_TRUNCATE_CACHE_MAX = 2048

local function CacheTruncatedText(cacheKey, value)
    if lbTruncateCacheCount >= LB_TRUNCATE_CACHE_MAX then
        lbTruncateCache = {}
        lbTruncateCacheCount = 0
    end
    lbTruncateCache[cacheKey] = value
    lbTruncateCacheCount = lbTruncateCacheCount + 1
    return value
end

local function GetMeasureFontString(fontKey)
    if not lbFrame or not fontKey then return nil end
    local measure = lbMeasureByFont[fontKey]
    if not measure then
        measure = lbFrame:CreateFontString(nil, "OVERLAY", fontKey)
        lbMeasureByFont[fontKey] = measure
    end
    if measure.SetWidth then measure:SetWidth(0) end
    return measure
end

local function MeasureTextWidth(measure, str, fontKey, pxPerChar)
    measure:SetText(str or "")
    local w = measure:GetStringWidth() or 0
    if w > 0 then return w end
    local len = (utf8 and utf8.len and utf8.len(str)) or #(str or "")
    return len * pxPerChar
end

local function WithEllipsis(prefix, suffix)
    return (prefix:gsub("%s+$", "") or prefix) .. suffix
end

-- Tronque un libelle pour tenir dans maxWidth px (suffixe "..." si trop long).
local function TruncateTextToWidth(text, maxWidth, fontKey)
    if not text or text == "" then return text or "" end
    maxWidth = tonumber(maxWidth) or 0
    if maxWidth <= 0 then return text end
    fontKey = fontKey or "GameFontNormal"
    local cacheKey = text .. "\31" .. maxWidth .. "\31" .. fontKey
    local cached = lbTruncateCache[cacheKey]
    if cached then return cached end

    maxWidth = maxWidth - 2
    local measure = GetMeasureFontString(fontKey)
    if not measure then return text end
    local pxPerChar = (fontKey == "GameFontNormalSmall") and 5.5 or 7
    if MeasureTextWidth(measure, text, fontKey, pxPerChar) <= maxWidth then
        return CacheTruncatedText(cacheKey, text)
    end
    local suffix = "..."
    if MeasureTextWidth(measure, suffix, fontKey, pxPerChar) >= maxWidth then
        return CacheTruncatedText(cacheKey, suffix)
    end
    local result = suffix
    if utf8 and utf8.len and utf8.offset then
        local len = utf8.len(text)
        local lo, hi = 1, len
        while lo <= hi do
            local mid = math.floor((lo + hi) * 0.5)
            local cut = utf8.offset(text, mid + 1)
            if cut then
                local part = WithEllipsis(text:sub(1, cut - 1), suffix)
                if MeasureTextWidth(measure, part, fontKey, pxPerChar) <= maxWidth then
                    result = part
                    lo = mid + 1
                else
                    hi = mid - 1
                end
            else
                hi = mid - 1
            end
        end
    else
        local lo, hi = 1, #text
        while lo <= hi do
            local mid = math.floor((lo + hi) * 0.5)
            local part = WithEllipsis(text:sub(1, mid), suffix)
            if MeasureTextWidth(measure, part, fontKey, pxPerChar) <= maxWidth then
                result = part
                lo = mid + 1
            else
                hi = mid - 1
            end
        end
    end
    return CacheTruncatedText(cacheKey, result)
end

-- Fortins / avant-postes : rebuild couteux (etat live), throttle au refresh UI.
local lbVolatileLists = {
    keeps = nil,
    outposts = nil,
    at = 0,
    pending = false,
    dirty = true,
    token = 0,
    revision = 0,
    -- (2.2.2) One shared empty list while the first build runs: a fresh {} per refresh
    -- made an active search see a new source each time and start over.
    none = {},
    retryAt = 0,
}
local LB_VOLATILE_LISTS_TTL = 30
local LB_VOLATILE_WORK_PER_SLICE = 64
local LB_VOLATILE_MS_PER_SLICE = 1

local function GetVolatileLeaderboardLists(lb, sortedGuilds)
    local now = GetTime()
    -- Ces listes ne dependent pas des compteurs joueurs. Les lier a l'epoch globale faisait
    -- rejouer les scans fortins/avant-postes apres chaque kill recu, annulant completement le TTL.
    if not lbVolatileLists.dirty and lbVolatileLists.keeps
        and (now - lbVolatileLists.at) < LB_VOLATILE_LISTS_TTL then
        return lbVolatileLists.keeps, lbVolatileLists.outposts
    end
    if not lbVolatileLists.pending and now >= lbVolatileLists.retryAt and C_Timer and C_Timer.After then
        lbVolatileLists.pending = true
        lbVolatileLists.token = lbVolatileLists.token + 1
        local token = lbVolatileLists.token
        -- Mutations during the build only mark it stale (see RefreshIfVisible); a new
        -- week throws it away.
        local startRevision = lbVolatileLists.revision
        local startEpoch = OverlordDB and OverlordDB.lastResetTimestamp
        local work, started = 0, 0
        local worker = coroutine.create(function()
            local function yieldWork()
                work = work + 1
                local timedOut = debugprofilestop
                    and debugprofilestop() - started >= LB_VOLATILE_MS_PER_SLICE
                if work >= LB_VOLATILE_WORK_PER_SLICE or timedOut then coroutine.yield() end
            end
            local keeps = lb.GetSortedGuildKeeps
                and lb:GetSortedGuildKeeps(sortedGuilds, yieldWork) or {}
            local outposts = lb.GetSortedOutposts
                and lb:GetSortedOutposts(sortedGuilds, yieldWork) or {}
            return keeps, outposts
        end)
        local function runSlice()
            if token ~= lbVolatileLists.token or not lbVolatileLists.pending then return end
            work = 0
            started = debugprofilestop and debugprofilestop() or 0
            local ok, keepsOrErr, outposts = coroutine.resume(worker)
            if not ok then
                lbVolatileLists.pending = false
                -- (2.2.2) A failing build used to retry every second with a full rebuild,
                -- silently: it is reported once and retried after 30 s.
                lbVolatileLists.retryAt = GetTime() + 30
                if not lbVolatileLists.reported and geterrorhandler then
                    lbVolatileLists.reported = true
                    pcall(geterrorhandler(), keepsOrErr)
                end
                C_Timer.After(31, function()
                    if token ~= lbVolatileLists.token then return end
                    if Overlord.LeaderboardUI and Overlord.LeaderboardUI.RequestRefresh then
                        Overlord.LeaderboardUI:RequestRefresh()
                    end
                end)
                return
            end
            if coroutine.status(worker) ~= "dead" then
                C_Timer.After(0, runSlice)
                return
            end
            lbVolatileLists.pending = false
            if (OverlordDB and OverlordDB.lastResetTimestamp) ~= startEpoch then
                -- A weekly reset happened during the build: keep the previous lists,
                -- the next refresh builds the new week's.
                lbVolatileLists.dirty = true
                if Overlord.LeaderboardUI and Overlord.LeaderboardUI.RequestRefresh then
                    Overlord.LeaderboardUI:RequestRefresh()
                end
                return
            end
            lbVolatileLists.keeps = type(keepsOrErr) == "table" and keepsOrErr or {}
            lbVolatileLists.outposts = type(outposts) == "table" and outposts or {}
            lbVolatileLists.at = GetTime()
            -- Published even when a mutation arrived meanwhile (still current enough);
            -- that mutation leaves the lists dirty and the next refresh rebuilds them.
            lbVolatileLists.dirty = lbVolatileLists.revision ~= startRevision
            if Overlord.LeaderboardUI and Overlord.LeaderboardUI.RequestRefresh then
                Overlord.LeaderboardUI:RequestRefresh()
            end
        end
        C_Timer.After(0, runSlice)
    end
    -- L'ancienne vue reste visible jusqu'au commit complet; le premier affichage
    -- utilise simplement deux listes vides pendant quelques tranches.
    return lbVolatileLists.keeps or lbVolatileLists.none, lbVolatileLists.outposts or lbVolatileLists.none
end

-- Textures Blizzard (barres de defilement) pour indiquer qu'on peut scroller
local SCROLL_IND_UP   = "Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Up"
local SCROLL_IND_DOWN = "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up"

-- Rail compact WC3, identique au selecteur de cibles des contrats.
-- La poignee reste un vrai Button draggable, sans template Blizzard ni allocation au scroll.
local function AttachCleanScrollRail(scroll, parent, upT, downT, P)
    if not scroll or not parent or scroll._overlordRefreshRail then return end

    -- Le cache opaque isole le rail des separateurs horizontaux des lignes qui
    -- defilent dessous. Il ne capture pas la souris et ne modifie pas le contenu.
    local railMask = CreateFrame("Frame", nil, parent)
    railMask:SetWidth(9)
    railMask:SetPoint("TOP", scroll, "TOPRIGHT", -11, -22)
    railMask:SetPoint("BOTTOM", scroll, "BOTTOMRIGHT", -11, 22)
    railMask:SetFrameLevel((scroll:GetFrameLevel() or 1) + 3)
    railMask:EnableMouse(false)
    local railMaskBg = railMask:CreateTexture(nil, "BACKGROUND")
    railMaskBg:SetAllPoints()
    railMaskBg:SetColorTexture(P.panel[1], P.panel[2], P.panel[3], 1)
    railMask:Hide()

    local track = railMask:CreateTexture(nil, "OVERLAY", nil, 5)
    track:SetWidth(3)
    track:SetPoint("TOP")
    track:SetPoint("BOTTOM")
    track:SetColorTexture(P.accentDm[1], P.accentDm[2], P.accentDm[3], 0.34)
    track:Hide()

    local thumb = CreateFrame("Button", nil, parent)
    thumb:SetSize(14, 18)
    thumb:SetFrameLevel((scroll:GetFrameLevel() or 1) + 4)
    thumb:EnableMouse(true)
    thumb:RegisterForDrag("LeftButton")

    local thumbBar = thumb:CreateTexture(nil, "OVERLAY", nil, 6)
    thumbBar:SetWidth(5)
    thumbBar:SetPoint("TOP", 0, -1)
    thumbBar:SetPoint("BOTTOM", 0, 1)
    thumbBar:SetColorTexture(P.accent[1], P.accent[2], P.accent[3], 0.88)
    thumb:Hide()

    local function RefreshRail()
        local maximum = scroll:GetVerticalScrollRange() or 0
        local current = scroll:GetVerticalScroll() or 0
        -- GetVerticalScrollRange peut conserver une ancienne valeur pendant un
        -- frame de layout. Le verdict semantique pose pendant Refresh evite donc
        -- d'afficher un rail fantome lorsque toutes les lignes tiennent deja.
        local hasScroll = scroll._overlordHasOverflow == true

        upT:SetShown(hasScroll)
        downT:SetShown(hasScroll)
        upT:SetAlpha(current > 1 and 0.85 or 0.28)
        downT:SetAlpha(current < maximum - 1 and 0.85 or 0.28)
        railMask:SetShown(hasScroll)
        track:SetShown(hasScroll)
        thumb:SetShown(hasScroll)

        if hasScroll then
            local viewportHeight = math.max(1, scroll:GetHeight() or 1)
            local contentHeight = math.max(viewportHeight,
                tonumber(scroll._overlordContentHeight) or (viewportHeight + maximum))
            local trackHeight = math.max(1, viewportHeight - 44)
            local thumbHeight = math.max(18,
                math.min(trackHeight, trackHeight * viewportHeight / contentHeight))
            local travel = math.max(0, trackHeight - thumbHeight)
            local offset = maximum > 0 and travel * current / maximum or 0
            thumb:ClearAllPoints()
            thumb:SetSize(14, thumbHeight)
            thumb:SetPoint("TOP", scroll, "TOPRIGHT", -11, -22 - offset)
        end
    end

    local function GetScaledCursorY()
        local _, cursorY = GetCursorPosition()
        local scale = UIParent and UIParent:GetEffectiveScale() or 1
        if not scale or scale <= 0 then scale = 1 end
        return cursorY / scale
    end

    local function UpdateThumbDrag(self)
        local maximum = scroll:GetVerticalScrollRange() or 0
        if maximum <= 2 then return end
        local trackTop = (scroll:GetTop() or 0) - 22
        local trackHeight = math.max(1, (scroll:GetHeight() or 1) - 44)
        local travel = math.max(0, trackHeight - (self:GetHeight() or 18))
        if travel <= 0 then return end
        local wantedTop = GetScaledCursorY() + (self.dragOffset or 0)
        local offset = math.max(0, math.min(travel, trackTop - wantedTop))
        local target = maximum * offset / travel
        -- Cursor still (or moved under half a pixel of scroll): nothing to redraw this frame.
        if math.abs(target - (scroll:GetVerticalScroll() or 0)) < 0.5 then return end
        scroll:SetVerticalScroll(target)
        RefreshRail()
    end

    local function StopThumbDrag(self)
        self.dragging = false
        self.dragOffset = nil
        self:SetScript("OnUpdate", nil)
        thumbBar:SetColorTexture(P.accent[1], P.accent[2], P.accent[3], 0.88)
    end

    thumb:SetScript("OnDragStart", function(self)
        if (scroll:GetVerticalScrollRange() or 0) <= 2 then return end
        local cursorY = GetScaledCursorY()
        self.dragOffset = (self:GetTop() or cursorY) - cursorY
        self.dragging = true
        thumbBar:SetColorTexture(P.accent[1], P.accent[2], P.accent[3], 1)
        self:SetScript("OnUpdate", UpdateThumbDrag)
    end)
    thumb:SetScript("OnDragStop", StopThumbDrag)
    thumb:SetScript("OnHide", StopThumbDrag)
    thumb:SetScript("OnEnter", function()
        thumbBar:SetColorTexture(P.accent[1], P.accent[2], P.accent[3], 1)
    end)
    thumb:SetScript("OnLeave", function(self)
        if not self.dragging then
            thumbBar:SetColorTexture(P.accent[1], P.accent[2], P.accent[3], 0.88)
        end
    end)

    scroll._overlordScrollRailMask = railMask
    scroll._overlordScrollTrack = track
    scroll._overlordScrollThumb = thumb
    scroll._overlordRefreshRail = RefreshRail
    scroll:HookScript("OnSizeChanged", RefreshRail)
end

local function SetLeaderboardScrollExtent(scroll, child, rowCount, rowHeight)
    if not scroll or not child then return end
    local viewportHeight = math.max(1, scroll:GetHeight() or 1)
    local count = math.max(0, math.floor(tonumber(rowCount) or 0))
    local contentHeight = math.max(viewportHeight, math.max(1, count) * rowHeight)
    if math.abs((child:GetHeight() or 0) - contentHeight) > 0.5 then
        child:SetHeight(contentHeight)
    end
    scroll._overlordContentHeight = contentHeight
    scroll._overlordHasOverflow = count * rowHeight > viewportHeight + 2
    if not scroll._overlordHasOverflow and (scroll:GetVerticalScroll() or 0) ~= 0 then
        scroll:SetVerticalScroll(0)
    end
end

local function CreateScrollIndicators(parent, scroll)
    local upT = parent:CreateTexture(nil, "OVERLAY", nil, 6)
    upT:SetTexture(SCROLL_IND_UP)
    upT:SetSize(18, 18)
    upT:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -2, -2)
    upT:SetAlpha(0.8)
    upT:Hide()

    local downT = parent:CreateTexture(nil, "OVERLAY", nil, 6)
    downT:SetTexture(SCROLL_IND_DOWN)
    downT:SetSize(18, 18)
    downT:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", -2, 2)
    downT:SetAlpha(0.8)
    downT:Hide()
    return upT, downT
end

local function UpdateLeaderboardScrollIndicator(scroll, upT, downT)
    if not scroll or not upT or not downT then return end
    if scroll._overlordRefreshRail then
        scroll._overlordRefreshRail()
        return
    end
    local maxS = scroll:GetVerticalScrollRange() or 0
    local cur = scroll:GetVerticalScroll() or 0
    local can = maxS > 2
    downT:SetShown(can and cur < maxS - 1)
    upT:SetShown(can and cur > 1)
end

-- Passe globale reservee aux changements de donnees/layout. Pendant un scroll, seul le rail
-- concerne est recalcule afin de ne pas repositionner six poignees a chaque pixel de drag.
function Overlord.LeaderboardUI:UpdateCaptureScrollIndicators()
    if not lbFrame then return end
    if lbFrame.scrollKills then
        UpdateLeaderboardScrollIndicator(
            lbFrame.scrollKills, lbFrame.killsScrollIndUp, lbFrame.killsScrollIndDown)
    end
    if lbFrame.scrollAlli then
        UpdateLeaderboardScrollIndicator(
            lbFrame.scrollAlli, lbFrame.alliScrollIndUp, lbFrame.alliScrollIndDown)
        UpdateLeaderboardScrollIndicator(
            lbFrame.scrollHorde, lbFrame.hordeScrollIndUp, lbFrame.hordeScrollIndDown)
    end
    if lbFrame.scrollGuild then
        UpdateLeaderboardScrollIndicator(
            lbFrame.scrollGuild, lbFrame.guildScrollIndUp, lbFrame.guildScrollIndDown)
    end
    if lbFrame.scrollGuildKeep then
        UpdateLeaderboardScrollIndicator(
            lbFrame.scrollGuildKeep, lbFrame.guildKeepScrollIndUp, lbFrame.guildKeepScrollIndDown)
    end
    if lbFrame.scrollOutpost then
        UpdateLeaderboardScrollIndicator(
            lbFrame.scrollOutpost, lbFrame.outpostScrollIndUp, lbFrame.outpostScrollIndDown)
    end
end

-- Palette style roster officiel (cachee, calculee une seule fois par session)
local cachedPalette = nil
local function GetPalette()
    if cachedPalette then return cachedPalette end
    cachedPalette = {
        bg       = {0.047, 0.047, 0.047, 1},
        panel    = {0.062, 0.062, 0.062, 0.98},
        header   = {0.047, 0.047, 0.047, 0.85},
        accent   = {0.973, 0.718, 0.0},
        accentDm = {0.55, 0.40, 0.0},
        muted    = {0.478, 0.420, 0.365},
        faction  = (Overlord.PlayerFaction == "Horde")
            and {0.749, 0.290, 0.290} or {0.290, 0.478, 0.749},
        bright   = (Overlord.PlayerFaction == "Horde")
            and {1.0, 0.40, 0.27} or {0.427, 0.702, 0.949},
        white    = {0.925, 0.937, 0.969},
        gray     = {0.478, 0.420, 0.365},
        rowEven  = {0.08, 0.07, 0.06, 0.55},
        rowOdd   = {0, 0, 0, 0},
        divider  = {0.15, 0.13, 0.11, 0.45},
    }
    return cachedPalette
end

local function ApplyOfficialHeaderColor(fs, P)
    if fs and P then
        fs:SetTextColor(P.accent[1], P.accent[2], P.accent[3])
    end
end

local function SetSecondaryTextColor(fs, P, medalColor)
    if not fs or not P then return end
    if medalColor then
        fs:SetTextColor(medalColor[1], medalColor[2], medalColor[3])
    else
        fs:SetTextColor(P.muted[1], P.muted[2], P.muted[3])
    end
end

local function CreateOfficialIconHolder(parent, size, P)
    local ui = Overlord.UI
    if ui and ui.CreateOfficialIconHolder then
        return ui.CreateOfficialIconHolder(parent, size, P and P.accent, { ring = false })
    end
end

local function ApplyRowDivider(row, P)
    if row.divider or not P then return end
    row.divider = row:CreateTexture(nil, "BORDER")
    row.divider:SetHeight(1)
    row.divider:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", LB_ROW_PAD, 0)
    row.divider:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -LB_ROW_PAD, 0)
    row.divider:SetColorTexture(P.divider[1], P.divider[2], P.divider[3], P.divider[4] or 0.45)
end

-- Fond sombre plat + bordure doree discrete (style site Blizzard)
local function ApplyOfficialFrameBackdrop(frame, P)
    frame:SetBackdrop({
        bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile     = true,
        tileSize = 16,
        edgeSize = 16,
        insets   = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    frame:SetBackdropColor(P.bg[1], P.bg[2], P.bg[3], P.bg[4] or 0.96)
    frame:SetBackdropBorderColor(P.accent[1], P.accent[2], P.accent[3], 0.28)
end

-- Sous-panneau plat (en-tete de colonnes ou zone de liste)
local function CreateOfficialSubPanel(parent, w, h, P, opts)
    opts = opts or {}
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetSize(w, h)
    f:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        tile   = true,
        tileSize = 16,
        insets = { left = 0, right = 0, top = 0, bottom = 0 },
    })
    if opts.header then
        f:SetBackdropColor(P.header[1], P.header[2], P.header[3], P.header[4] or 0.85)
        f.bottomLine = f:CreateTexture(nil, "ARTWORK")
        f.bottomLine:SetHeight(1)
        f.bottomLine:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", LB_ROW_PAD, 0)
        f.bottomLine:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -LB_ROW_PAD, 0)
        f.bottomLine:SetColorTexture(P.divider[1], P.divider[2], P.divider[3], 0.5)
    else
        f:SetBackdropColor(P.panel[1], P.panel[2], P.panel[3], P.panel[4] or 0.98)
    end
    return f
end

-- Titre d'un tableau, au-dessus de son bandeau de colonnes : le nom du tableau dans la
-- police du titre de la fenetre, entre deux filets dores qui s'effacent vers les bords.
-- Enfant du bandeau : il suit son tableau quand un volet le remplace. Cree une fois,
-- rien a l'affichage.
Overlord.LeaderboardUI.TABLE_TITLE_H = 22
-- Keeps and outposts: one row per site, 8 rows tall (the 8 keeps fit, the outposts scroll);
-- the Gurubashi Arena and the city leaders fill the rest of the columns under them.
Overlord.LeaderboardUI.SITES_ROWS = 8
function Overlord.LeaderboardUI.SitesBlockHeight()
    return LB_HEADER_H + LB_GAP_HEADER + Overlord.LeaderboardUI.SITES_ROWS * GUILD_ROW_HEIGHT + 8
end
function Overlord.LeaderboardUI.AddTableTitle(anchor, text, P)
    local strip = CreateFrame("Frame", nil, anchor)
    strip:SetHeight(Overlord.LeaderboardUI.TABLE_TITLE_H - 2)
    strip:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 10)
    strip:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, 10)
    local fs = strip:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    local ui = Overlord.UI
    local path = ui and ui.ResolveLocalizedFontPath
        and ui.ResolveLocalizedFontPath(Fancy24Font, "Fonts\\MORPHEUS.TTF")
    if path then fs:SetFont(path, 16, "") end
    fs:SetPoint("CENTER", strip, "CENTER", 0, 0)
    fs:SetWordWrap(false)
    fs:SetTextColor(P.accent[1], P.accent[2], P.accent[3])
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.7)
    fs:SetText(text or "")
    for _, side in ipairs({ "LEFT", "RIGHT" }) do
        local line = strip:CreateTexture(nil, "ARTWORK")
        line:SetHeight(1)
        if side == "LEFT" then
            line:SetPoint("LEFT", strip, "LEFT", LB_ROW_PAD, 0)
            line:SetPoint("RIGHT", fs, "LEFT", -10, 0)
        else
            line:SetPoint("LEFT", fs, "RIGHT", 10, 0)
            line:SetPoint("RIGHT", strip, "RIGHT", -LB_ROW_PAD, 0)
        end
        -- Fondu vers le bord du tableau : le degrade porte la couleur sur un filet blanc.
        -- Filet dore plein si le client n'a pas ce degrade.
        local faded = false
        if CreateColor and line.SetGradient then
            local clear = CreateColor(P.accent[1], P.accent[2], P.accent[3], 0)
            local solid = CreateColor(P.accent[1], P.accent[2], P.accent[3], 0.6)
            line:SetColorTexture(1, 1, 1, 1)
            faded = pcall(line.SetGradient, line, "HORIZONTAL",
                side == "LEFT" and clear or solid, side == "LEFT" and solid or clear)
        end
        if not faded then
            line:SetColorTexture(P.accent[1], P.accent[2], P.accent[3], 0.35)
        end
    end
    strip.title = fs
    return strip
end

-- Colonne gauche (kills + captures) ; guildes a droite, alignees sur toute la hauteur.
local function LayoutGuildScrollFill(panel, scroll)
    if not panel or not scroll then return end
    scroll:ClearAllPoints()
    scroll:SetPoint("TOP", panel, "TOP", 0, -4)
    scroll:SetPoint("BOTTOM", panel, "BOTTOM", 0, 4)
    scroll:SetPoint("LEFT", panel, "LEFT", 0, 0)
    scroll:SetPoint("RIGHT", panel, "RIGHT", 0, 0)
end

local function LayoutGuildPanelFill()
    if not lbFrame then return end
    LayoutGuildScrollFill(lbFrame.guildPanel, lbFrame.scrollGuild)
    LayoutGuildScrollFill(lbFrame.guildKeepPanel, lbFrame.scrollGuildKeep)
    LayoutGuildScrollFill(lbFrame.outpostPanel, lbFrame.scrollOutpost)
end

local function LayoutLeaderboardSections()
    if not lbFrame then return end
    if lbSectionsLayoutDone then return end
    lbSectionsLayoutDone = true
    local header = lbFrame.headerBand
    local killsP = lbFrame.killsPanel
    local guildBlock = lbFrame.guildBlock
    local guildKeepBlock = lbFrame.guildKeepBlock
    local outpostBlock = lbFrame.outpostBlock
    local capPanel = lbFrame.capturesPanel
    local footer = lbFrame.footerBand
    local leftStack = lbFrame.leftStackAnchor
    if not (header and killsP and guildBlock and guildKeepBlock and outpostBlock
        and capPanel and footer and leftStack) then
        return
    end

    header:ClearAllPoints()
    -- Les titres des tableaux tiennent entre les totaux et les bandeaux de colonnes, avec
    -- 30 px d'air au-dessus d'eux (10 a l'origine : l'en-tete collait aux titres). La
    -- fenetre grandit d'autant, sa hauteur suit son contenu.
    header:SetPoint("TOP", lbFrame.totalText, "BOTTOM", 0, -30 - Overlord.LeaderboardUI.TABLE_TITLE_H)
    header:SetPoint("LEFT", lbFrame, "LEFT", LB_FRAME_PAD, 0)

    killsP:ClearAllPoints()
    killsP:SetPoint("TOP", header, "BOTTOM", 0, -LB_GAP_HEADER)
    killsP:SetPoint("LEFT", lbFrame, "LEFT", LB_FRAME_PAD, 0)

    capPanel:ClearAllPoints()
    capPanel:SetPoint("TOP", killsP, "BOTTOM", 0, -LB_GAP_SECTION)
    capPanel:SetPoint("LEFT", lbFrame, "LEFT", LB_FRAME_PAD, 0)

    leftStack:ClearAllPoints()
    leftStack:SetPoint("TOPLEFT", header, "TOPLEFT")
    leftStack:SetPoint("BOTTOMRIGHT", capPanel, "BOTTOMRIGHT")

    -- Guildes (tues et cote) a leur place de toujours (meme hauteur que la pile gauche), puis
    -- forts et avant-postes (hauteur fixe, une ligne par lieu) et l'arene de Gurubashi dessous.
    guildBlock:ClearAllPoints()
    guildBlock:SetPoint("LEFT", leftStack, "RIGHT", LB_COL_GAP, 0)
    guildBlock:SetPoint("TOP", header, "TOP", 0, 0)
    guildBlock:SetPoint("BOTTOM", capPanel, "BOTTOM", 0, 0)
    guildBlock:SetWidth(LB_GUILD_KILLS_W)

    guildKeepBlock:ClearAllPoints()
    guildKeepBlock:SetPoint("LEFT", guildBlock, "RIGHT", LB_COL_GAP, 0)
    guildKeepBlock:SetPoint("TOP", header, "TOP", 0, 0)
    guildKeepBlock:SetHeight(Overlord.LeaderboardUI.SitesBlockHeight())
    guildKeepBlock:SetWidth(LB_GUILD_KEEP_W)

    outpostBlock:ClearAllPoints()
    outpostBlock:SetPoint("LEFT", guildKeepBlock, "RIGHT", LB_COL_GAP, 0)
    outpostBlock:SetPoint("TOP", header, "TOP", 0, 0)
    outpostBlock:SetHeight(Overlord.LeaderboardUI.SitesBlockHeight())
    outpostBlock:SetWidth(LB_OUTPOST_W)
    Overlord.LeaderboardUI:PlaceArenaView()

    LayoutGuildPanelFill()

    footer:ClearAllPoints()
    footer:SetPoint("TOP", capPanel, "BOTTOM", 0, -LB_GAP_SECTION)
    footer:SetPoint("LEFT", lbFrame, "LEFT", LB_FRAME_PAD, 0)
    footer:SetWidth(LB_FRAME_W - 2 * LB_FRAME_PAD)
end

-- Respecte l'echelle UI demandee sans jamais laisser le classement sortir de l'ecran.
local function FitLeaderboardFrameScale(preferredScale)
    if not lbFrame or not UIParent then return end
    preferredScale = tonumber(preferredScale) or lbFrame._preferredScale or 1
    if preferredScale <= 0 then preferredScale = 1 end
    lbFrame._preferredScale = preferredScale
    local availableW = math.max(1, (UIParent:GetWidth() or LB_FRAME_W) - 24)
    local availableH = math.max(1, (UIParent:GetHeight() or 500) - 24)
    local frameH = math.max(1, lbFrame:GetHeight() or 500)
    local fittedScale = math.max(
        0.1, math.min(preferredScale * LB_SIZE_BOOST, availableW / LB_FRAME_W, availableH / frameH))
    if math.abs((lbFrame:GetScale() or 1) - fittedScale) > 0.001 then
        lbFrame:SetScale(fittedScale)
    end
end

-- Ajuste la hauteur du cadre au contenu empile (evite le vide sous le pied de page).
local function FitLeaderboardFrameHeight()
    if not lbFrame or not lbFrame.footerBand then return end
    local frameTop = lbFrame:GetTop()
    local contentBottom = lbFrame.footerBand:GetBottom()
    if not frameTop or not contentBottom then return end
    local bottomPad = 28
    local currentScale = lbFrame:GetScale() or 1
    if currentScale <= 0 then currentScale = 1 end
    -- GetTop/GetBottom du cadre et de son enfant sont deja dans l'echelle du cadre :
    -- ne pas rediviser par l'echelle (le cadre etait trop court des qu'agrandi).
    local h = (frameTop - contentBottom) + bottomPad
    if h > 200 and math.abs(h - (lbFrame._lbFitHeight or 0)) > 0.5 then
        lbFrame._lbFitHeight = h
        lbFrame:SetHeight(h)
    end
    FitLeaderboardFrameScale(lbFrame._preferredScale or currentScale)
end

-- ---------- Preneurs et rivalites de la semaine (fiefs et avant-postes) ----------
-- Volet qui prend la place des tableaux Fiefs et Avant-postes le temps de le lire
-- (bouton dans l'en-tete des avant-postes). Donnees : le registre des prises signees,
-- deja local (Leaderboard:GetOutpostWeeklyStats), aucun paquet de plus.
local SitesWeek = {
    ROWS = 16,
    ICON = "Interface\\Icons\\INV_Scroll_03",
    RGB = { Alliance = { 0.427, 0.702, 0.949 }, Horde = { 1.0, 0.40, 0.27 } },
}

function SitesWeek.Colored(text, faction)
    local c = SitesWeek.RGB[faction]
    if not c then return text end
    return string.format("|cFF%02X%02X%02X%s|r", c[1] * 255, c[2] * 255, c[3] * 255, text)
end

-- onClick: the boards under the keeps and outposts (default: this view's).
function SitesWeek.ToggleButton(parent, tipTitle, tipBody, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(20, 20)
    btn:SetPoint("RIGHT", parent, "RIGHT", -8, 0)
    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(SitesWeek.ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    btn:SetScript("OnClick", onClick or function() Overlord.LeaderboardUI:ToggleSitesWeek() end)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(tipTitle or "", 1, 0.82, 0)
        if tipBody then GameTooltip:AddLine(tipBody, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", GameTooltip_Hide)
    return btn
end

-- Une moitie du volet : bandeau de colonnes, panneau, lignes fixes defilees a la molette.
function SitesWeek.Half(view, P, anchorPoint, columns, emptyText, tip)
    local header = CreateOfficialSubPanel(view, LB_GUILD_KEEP_W, LB_HEADER_H, P, { header = true })
    header:SetPoint(anchorPoint, view, anchorPoint, 0, 0)
    for _, col in ipairs(columns) do
        local fs = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("CENTER", header, "CENTER", col.x, 0)
        fs:SetWidth(col.w)
        fs:SetJustifyH("CENTER")
        fs:SetText(col.text or "")
        ApplyOfficialHeaderColor(fs, P)
    end
    local panel = CreateOfficialSubPanel(view, LB_GUILD_KEEP_W, 400, P)
    panel:SetPoint("TOP", header, "BOTTOM", 0, -LB_GAP_HEADER)
    panel:SetPoint("BOTTOM", view, "BOTTOM", 0, 0)
    panel:SetPoint("LEFT", header, "LEFT", 0, 0)
    panel:SetPoint("RIGHT", header, "RIGHT", 0, 0)
    local half = { header = header, panel = panel, rows = {}, offset = 0, list = {} }
    for i = 1, SitesWeek.ROWS do
        local row = CreateFrame("Frame", nil, panel)
        row:SetSize(LB_GUILD_KEEP_W - 8, GUILD_ROW_HEIGHT)
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -4 - (i - 1) * GUILD_ROW_HEIGHT)
        if i % 2 == 0 then
            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(P.rowEven[1], P.rowEven[2], P.rowEven[3], P.rowEven[4])
        end
        row.cells = {}
        for c, col in ipairs(columns) do
            local fs = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            fs:SetPoint("CENTER", row, "CENTER", col.x, 0)
            fs:SetWidth(col.w)
            fs:SetJustifyH(col.justify or "CENTER")
            fs:SetWordWrap(false)
            row.cells[c] = fs
        end
        -- tip(GameTooltip, entry): what a row says on hover.
        if tip then
            row:EnableMouse(true)
            row:SetScript("OnEnter", function(self)
                if not self.entry then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                tip(GameTooltip, self.entry)
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", GameTooltip_Hide)
        end
        row:Hide()
        half.rows[i] = row
    end
    half.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    half.empty:SetPoint("CENTER", panel, "CENTER", 0, 0)
    half.empty:SetWidth(LB_GUILD_KEEP_W - 24)
    half.empty:SetText(emptyText or "")
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta)
        local old = half.offset
        half.offset = math.max(0, math.min(half.offset - delta * 3, #half.list - 1))
        if half.offset == old then return end
        -- Paint only: the stats are read by Refresh, never on the input frame.
        SitesWeek.Paint(half, half.fill)
    end)
    return half
end

function SitesWeek.Paint(half, fill)
    local visible = math.max(1, math.floor(((half.panel:GetHeight() or 0) - 8) / GUILD_ROW_HEIGHT))
    visible = math.min(visible, SitesWeek.ROWS)
    half.offset = math.max(0, math.min(half.offset, #half.list - visible))
    -- Same list, offset and height as the last paint: the rows already show it.
    if half._paintedList == half.list and half._paintedOffset == half.offset
        and half._paintedVisible == visible then return end
    for i = 1, SitesWeek.ROWS do
        local index = half.offset + i
        local entry = i <= visible and half.list[index] or nil
        local row = half.rows[i]
        row.entry = entry
        if entry then
            fill(row.cells, entry, index)
            row:Show()
        else
            row:Hide()
        end
    end
    half.empty:SetShown(#half.list == 0)
    half._paintedList, half._paintedOffset, half._paintedVisible = half.list, half.offset, visible
end

-- ---------- Keeps and outposts: one row per site ----------
-- Who holds the site now, how many captures it saw this week, and the week's guilds for the
-- tooltip. Read from the (site, guild) rows of Leaderboard:GetSortedOutposts, once per
-- built list (kept by the list's table); every site is listed, a free one too. Held sites
-- first, then the busiest, then by name.
SitesWeek.NONE = {}
SitesWeek.memo = { [true] = setmetatable({}, { __mode = "k" }), [false] = setmetatable({}, { __mode = "k" }) }

function SitesWeek.BySite(rows, fortress)
    local bySite, list = {}, {}
    for siteKey, site in pairs(Overlord.OutpostSites or SitesWeek.NONE) do
        if type(site) == "table" and (site.isFortress == true) == fortress then
            local entry = {
                guild = "", faction = "", captures = 0, guilds = {}, outpostSiteKey = siteKey,
                keepSiteKey = fortress and siteKey or nil,
                siteName = fortress and GetGuildKeepSiteDisplayName(siteKey) or GetOutpostSiteDisplayName(siteKey),
            }
            bySite[siteKey] = entry
            list[#list + 1] = entry
        end
    end
    for _, row in ipairs(rows) do
        local entry = type(row) == "table" and bySite[row.outpostSiteKey]
        if entry then
            local n = math.floor(tonumber(row.captures) or 0)
            -- (The rows come sorted by captures, then guild: the tooltip keeps that order.)
            if n > 0 then
                entry.captures = entry.captures + n
                entry.guilds[#entry.guilds + 1] = { guild = row.guild or "", faction = row.faction or "", captures = n }
            end
            if row.currentlyHeld and not entry.currentlyHeld and (row.guild or "") ~= "" then
                entry.currentlyHeld, entry.guild, entry.faction = true, row.guild, row.faction or ""
                entry.capturer, entry.atlas = row.capturer, row.outpostAtlas
            end
        end
    end
    for _, e in ipairs(list) do
        e.sig = e.guild .. "|" .. e.faction .. "|" .. e.captures .. "|" .. tostring(e.atlas or "")
            .. "|" .. e.siteName
    end
    table.sort(list, function(a, b)
        if (a.currentlyHeld and true or false) ~= (b.currentlyHeld and true or false) then
            return a.currentlyHeld == true
        end
        if a.captures ~= b.captures then return a.captures > b.captures end
        if a.siteName ~= b.siteName then return a.siteName < b.siteName end
        return a.outpostSiteKey < b.outpostSiteKey
    end)
    return list
end

-- The rows a view shows. A search view keeps the sites its matching rows name (a guild
-- searched shows the sites it holds or took this week), each with its whole line.
function SitesWeek.ListFor(view, field, fortress)
    local rows = view and view[field] or SitesWeek.NONE
    -- (Lists not built yet, or their build failed: no site row rather than every site
    -- "Unclaimed", which would read as a real week without holders.)
    if rows == lbVolatileLists.none then return SitesWeek.NONE end
    local memo = SitesWeek.memo[fortress]
    local list = memo[rows]
    if list then return list end
    local source = lbFrame and lbFrame._lbSource
    if not source or view == source then
        list = SitesWeek.BySite(rows, fortress)
    else
        local named = {}
        for _, row in ipairs(rows) do
            if type(row) == "table" and row.outpostSiteKey then named[row.outpostSiteKey] = true end
        end
        list = {}
        for _, e in ipairs(SitesWeek.ListFor(source, field, fortress)) do
            if named[e.outpostSiteKey] then list[#list + 1] = e end
        end
    end
    memo[rows] = list
    return list
end

function SitesWeek.PaintSiteRow(row, entry, icon, siteFs, siteMaxW, P)
    if entry.currentlyHeld then
        row.name:SetText(TruncateTextToWidth(entry.guild, LB_OP_GUILD_NAME_W, "GameFontNormal"))
        local c = SitesWeek.RGB[entry.faction] or P.white
        row.name:SetTextColor(c[1], c[2], c[3])
    else
        row.name:SetText(L.LB_SITE_FREE or "Unclaimed")
        row.name:SetTextColor(P.gray[1], P.gray[2], P.gray[3])
    end
    if entry.currentlyHeld and entry.atlas and icon and icon.SetAtlas then
        -- Taille fixe : avec la taille native de l'atlas (parfois 0 sur Forever),
        -- le nom du site sautait vers la gauche sur certaines lignes seulement.
        icon:SetAtlas(entry.atlas, false)
        icon:SetSize(GUILD_KEEP_ICON, GUILD_KEEP_ICON)
        icon:Show()
    elseif icon then
        icon:Hide()
    end
    if siteFs then
        siteFs:SetText(TruncateTextToWidth(entry.siteName, siteMaxW, "GameFontNormalSmall"))
        siteFs:SetShown(entry.siteName ~= "")
        SetSecondaryTextColor(siteFs, P, nil)
    end
end

function SitesWeek.FillCapturer(cells, c, index)
    local nameW = 140
    cells[1]:SetText(index)
    local short = Ambiguate and Ambiguate(c.name, "short") or c.name
    cells[2]:SetText(LbCrestMarkup(c.faction, 14) .. " "
        .. SitesWeek.Colored(TruncateTextToWidth(short, nameW, "GameFontNormal"), c.faction))
    cells[3]:SetText(c.keeps > 0 and c.keeps or "-")
    cells[4]:SetText(c.outposts > 0 and c.outposts or "-")
end

function SitesWeek.FillRivalry(cells, r, index)
    cells[1]:SetText(index)
    local half = 93
    cells[2]:SetText(SitesWeek.Colored(TruncateTextToWidth(r.taker, half, "GameFontNormal"), r.takerFaction)
        .. " |cFFB0A080>|r "
        .. SitesWeek.Colored(TruncateTextToWidth(r.victim, half, "GameFontNormal"), r.victimFaction))
    cells[3]:SetText(r.count)
end

-- Built with the window: only the header button and the close hook. The view itself
-- (32 rows) waits for the first press, most players never open it.
function Overlord.LeaderboardUI:CreateSitesWeekToggle(P)
    if not lbFrame then return end
    lbFrame._sitesPalette = P
    SitesWeek.ToggleButton(lbFrame.outpostHeaderBand, L.SITES_WEEK_TIP_TITLE, L.SITES_WEEK_TIP_BODY)
    -- Gurubashi Arena and city leaders boards: always shown under the keeps and outposts (placed by
    -- LayoutLeaderboardSections); a bounded catch-up when the window opens.
    self:CreateArenaView(P)
    lbFrame:HookScript("OnShow", function()
        if Overlord.Arena and Overlord.Arena.CatchUp then pcall(Overlord.Arena.CatchUp, Overlord.Arena, false) end
        if Overlord.SideBoards then pcall(Overlord.SideBoards.Opened, Overlord.SideBoards, "B") end
    end)
    lbFrame:HookScript("OnHide", function()
        if lbFrame.sitesWeek and lbFrame.sitesWeek:IsShown() then Overlord.LeaderboardUI:ToggleSitesWeek() end
    end)
end

function Overlord.LeaderboardUI:CreateSitesWeekView(P)
    if not lbFrame or lbFrame.sitesWeek then return lbFrame and lbFrame.sitesWeek end
    local view = CreateFrame("Frame", nil, lbFrame)
    view:SetPoint("TOPLEFT", lbFrame.guildKeepBlock, "TOPLEFT", 0, 0)
    view:SetPoint("RIGHT", lbFrame.outpostBlock, "RIGHT", 0, 0)
    view:SetPoint("BOTTOM", lbFrame.capturesPanel or lbFrame.outpostBlock, "BOTTOM", 0, 0)
    view:Hide()
    lbFrame.sitesWeek = view
    -- Un seul titre pour le volet : ses deux moities se nomment deja dans leurs colonnes.
    view.title = Overlord.LeaderboardUI.AddTableTitle(
        view, L.SITES_WEEK_TIP_TITLE or "Capturers and rivalries", P)
    -- Gauche : preneurs (rang, joueur, fiefs, avant-postes). Lignes de 328 px
    -- (centre a 164) : rang 2..28, joueur 32..196, fort 198..256, avant-poste 258..326.
    view.capturers = SitesWeek.Half(view, P, "TOPLEFT", {
        { x = -149, w = 26, text = "#" },
        { x = -50, w = 164, text = L.SITES_WEEK_COL_CAPTURERS or "Capturers this week", justify = "LEFT" },
        { x = 63, w = 58, text = L.LB_COL_KEEP or "Keep" },
        { x = 128, w = 68, text = L.LB_COL_OUTPOST or "Outpost" },
    }, L.SITES_WEEK_EMPTY_CAPTURERS)
    -- Droite : rivalites (guilde qui prend, guilde qui perd, nombre de prises) : rang
    -- 2..28, rivalite 32..244, prises 244..302 (le bouton Retour reste a droite).
    view.rivalries = SitesWeek.Half(view, P, "TOPRIGHT", {
        { x = -149, w = 26, text = "#" },
        { x = -26, w = 212, text = L.SITES_WEEK_COL_RIVALRIES or "Rivalries this week", justify = "LEFT" },
        { x = 109, w = 58, text = L.LB_COL_CAPTURES or "Captures" },
    }, L.SITES_WEEK_EMPTY_RIVALRIES)
    view.capturers.fill = SitesWeek.FillCapturer
    view.rivalries.fill = SitesWeek.FillRivalry
    SitesWeek.ToggleButton(view.rivalries.header, L.SITES_WEEK_BACK or "Back")
    return view
end

function Overlord.LeaderboardUI:ToggleSitesWeek()
    local view = lbFrame and lbFrame.sitesWeek
    if not view and lbFrame then view = self:CreateSitesWeekView(lbFrame._sitesPalette) end
    if not view then return end
    local show = not view:IsShown()
    view:SetShown(show)
    lbFrame.guildKeepBlock:SetShown(not show)
    lbFrame.outpostBlock:SetShown(not show)
    if lbFrame.arenaView then lbFrame.arenaView:SetShown(not show) end
    if show then
        view.capturers.offset, view.rivalries.offset = 0, 0
        self:RefreshSitesWeek()
    else
        self:RefreshArena()
    end
end

function Overlord.LeaderboardUI:RefreshSitesWeek()
    local view = lbFrame and lbFrame.sitesWeek
    local lb = Overlord.Leaderboard
    if not view or not view:IsShown() or not lb or not lb.GetOutpostWeeklyStats then return end
    local stats, late = lb:GetOutpostWeeklyStats()
    if late and not view.rereadPending and C_Timer and C_Timer.After then
        view.rereadPending = true
        C_Timer.After(3, function()
            view.rereadPending = nil
            Overlord.LeaderboardUI:RefreshSitesWeek()
        end)
    end
    view.capturers.list = stats.capturers or {}
    view.rivalries.list = stats.rivalries or {}
    -- The stats getter keeps its tables while nothing changed, so Paint skips an unchanged Refresh.
    SitesWeek.Paint(view.capturers, view.capturers.fill)
    SitesWeek.Paint(view.rivalries, view.rivalries.fill)
end

-- ---------- Arene de Gurubashi (Arena.lua) et chefs de capitale (CityBosses.lua) ----------
-- Toujours affiches sous les forts et les avant-postes. A gauche l'arene, son detenteur dans le
-- titre : les guildes par prises de la semaine, puis (parchemin) les dernieres prises, qui l'a
-- prise a qui. A droite les chefs tues : les guildes par chefs tues, puis (parchemin) les derniers
-- tombes et leur vainqueur. Donnees : les registres locaux, rien d'envoye a l'ouverture sinon deux
-- rattrapages bornes (Arena:CatchUp, SideBoards:Opened).
-- Room above its column band: its title strip (10 px above the band, TABLE_TITLE_H tall), air.
SitesWeek.ARENA_GAP = 40

function SitesWeek.FillArenaGuild(cells, g, index)
    cells[1]:SetText(index)
    cells[2]:SetText(LbCrestMarkup(g.faction, 14) .. " "
        .. SitesWeek.Colored(TruncateTextToWidth(g.guild, 180, "GameFontNormal"), g.faction))
    cells[3]:SetText(g.captures)
end

function SitesWeek.ArenaAgo(ts)
    local sec = math.max(0, (GetServerTime and GetServerTime() or ts) - ts)
    -- (2026-11-30: two players' boards read "held by X for" / " ago" for a capture minutes old,
    -- hours old read right; the game's SecondsToTime is the likely cause, not confirmed. Under
    -- an hour, and whenever it gives nothing, our own minutes.)
    if sec >= 3600 and SecondsToTime then
        local ok, text = pcall(SecondsToTime, sec, true, false, 1)
        text = ok and type(text) == "string" and text:gsub("%s+$", "") or ""
        if text ~= "" then return text end
    end
    return string.format(L.ARENA_MINUTES or "%d min", math.max(1, math.floor(sec / 60)))
end

function SitesWeek.FillArenaRecent(cells, r)
    cells[1]:SetText(string.format(L.DOM_TIP_AGO or "%s ago", SitesWeek.ArenaAgo(r.ts)))
    local taker = SitesWeek.Colored(TruncateTextToWidth(r.guild, 95, "GameFontNormal"), r.faction)
    if r.previous then
        cells[2]:SetText(taker .. " |cFFB0A080>|r "
            .. SitesWeek.Colored(TruncateTextToWidth(r.previous, 95, "GameFontNormal"), r.previousFaction))
    else
        cells[2]:SetText(taker)
    end
end

-- The city leaders slain (CityBosses.lua), read from the same fold as the War Room's tab. Equal guilds
-- share their place.
function SitesWeek.FillBossGuild(cells, g)
    SitesWeek.FillArenaGuild(cells, g, g.place)
    cells[3]:SetText(g.kills)
end

function SitesWeek.FillBossFall(cells, kill)
    cells[1]:SetText(SitesWeek.ArenaAgo(kill.ts))
    cells[2]:SetText(Overlord.CityBosses:Name(kill.boss))
    cells[3]:SetText(SitesWeek.Colored(TruncateTextToWidth(Overlord.CityBosses:ByText(kill), 146, "GameFontNormal"), kill.faction))
end

-- On hover: every guild of that assault.
function SitesWeek.BossFallTip(tip, kill)
    local bosses, c = Overlord.CityBosses, SitesWeek.RGB[kill.faction]
    tip:AddLine(bosses:Name(kill.boss), 1, 0.82, 0)
    bosses:AddKills(tip, { kill }, c[1], c[2], c[3], SitesWeek.ArenaAgo)
end

-- One column of the block: a title, and two pages that the parchment of their band swaps.
-- tip(GameTooltip): the lines of the title. pages: { columns, empty, fill, tip (of a row, or nil),
-- other (what the parchment shows next) }.
function SitesWeek.Column(view, P, point, title, tip, pages)
    local column = CreateFrame("Frame", nil, view)
    column:SetPoint(point, view, point, 0, 0)
    column:SetPoint("BOTTOM", view, "BOTTOM", 0, 0)
    column:SetWidth(LB_GUILD_KEEP_W)
    column.title = Overlord.LeaderboardUI.AddTableTitle(column, title, P)
    column.title:EnableMouse(true)
    column.title:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        tip(GameTooltip)
        GameTooltip:Show()
    end)
    column.title:SetScript("OnLeave", GameTooltip_Hide)
    column.pages, column.page = {}, 1
    for i, page in ipairs(pages) do
        local frame = CreateFrame("Frame", nil, column)
        frame:SetAllPoints(column)
        frame:SetShown(i == 1)
        local half = SitesWeek.Half(frame, P, "TOPLEFT", page.columns, page.empty, page.tip)
        half.frame, half.fill = frame, page.fill
        half.toggle = SitesWeek.ToggleButton(half.header, page.other, nil, function()
            GameTooltip_Hide()
            column.page = 3 - i
            for n, other in ipairs(column.pages) do other.frame:SetShown(n == column.page) end
            SitesWeek.PaintColumn(column)
        end)
        column.pages[i] = half
    end
    return column
end

-- (The hidden page keeps its list: it is painted when the parchment shows it.)
function SitesWeek.PaintColumn(column)
    local half = column.pages[column.page]
    SitesWeek.Paint(half, half.fill)
end

function Overlord.LeaderboardUI:CreateArenaView(P)
    if not lbFrame or lbFrame.arenaView then return lbFrame and lbFrame.arenaView end
    local view = CreateFrame("Frame", nil, lbFrame)
    view:SetSize(LB_GUILD_KEEP_W + LB_COL_GAP + LB_OUTPOST_W, 200)
    lbFrame.arenaView = view
    local latest = L.LB_PAGE_LATEST or "Latest captures"
    local guilds = L.ARENA_COL_GUILDS or "Guilds this week"
    -- Columns are centred on a row of 328 px (centre at 164); the parchment sits at 308..328.
    view.arena = SitesWeek.Column(view, P, "TOPLEFT", L.ARENA_TIP_TITLE or "Gurubashi Arena", function(tip)
        tip:AddLine(L.ARENA_TIP_TITLE or "Gurubashi Arena", 1, 0.82, 0)
        local holder = Overlord.Arena and Overlord.Arena.GetBoard and Overlord.Arena:GetBoard().holder
        if holder then
            tip:AddLine(string.format(L.ARENA_HELD_BY or "%s: held by %s for %s", L.ARENA_TIP_TITLE or "Gurubashi Arena",
                SitesWeek.Colored(holder.guild, holder.faction), SitesWeek.ArenaAgo(holder.ts)), 1, 1, 1, true)
        end
        if L.ARENA_TIP_BODY then tip:AddLine(L.ARENA_TIP_BODY, 1, 1, 1, true) end
    end, {
        { other = latest, fill = SitesWeek.FillArenaGuild, empty = L.ARENA_EMPTY or "Nobody has taken the arena this week.", columns = {
            { x = -149, w = 26, text = "#" },
            { x = -26, w = 204, text = guilds, justify = "LEFT" },
            { x = 98, w = 70, text = L.LB_COL_CAPTURES or "Captures" },
        } },
        { other = guilds, fill = SitesWeek.FillArenaRecent, empty = L.ARENA_EMPTY or "Nobody has taken the arena this week.", columns = {
            { x = -118, w = 86, text = L.ARENA_COL_WHEN or "When" },
            { x = 36, w = 208, text = L.ARENA_COL_TAKEN or "Taken by (from)", justify = "LEFT" },
        } },
    })
    if Overlord.CityBosses then
        local none = L.CITYBOSS_RANK_EMPTY or "No guild yet this week"
        view.leaders = SitesWeek.Column(view, P, "TOPRIGHT", L.CITYBOSS_TAB or "City Leaders", function(tip)
            tip:AddLine(L.CITYBOSS_TITLE or "City leaders slain this week", 1, 0.82, 0)
            if L.CITYBOSS_TIP then tip:AddLine(L.CITYBOSS_TIP, 1, 1, 1, true) end
        end, {
            { other = L.CITYBOSS_RECENT or "Last to fall", fill = SitesWeek.FillBossGuild, empty = none, columns = {
                { x = -149, w = 26, text = "#" },
                { x = -26, w = 204, text = guilds, justify = "LEFT" },
                { x = 98, w = 70, text = L.CITYBOSS_COL_KILLS or "Leaders" },
            } },
            { other = guilds, fill = SitesWeek.FillBossFall, tip = SitesWeek.BossFallTip, empty = none, columns = {
                { x = -122, w = 76, text = L.ARENA_COL_WHEN or "When" },
                { x = -32, w = 96, text = L.CITYBOSS_COL_LEADER or "Leader", justify = "LEFT" },
                { x = 92, w = 148, text = L.CITYBOSS_COL_BY or "Assault by", justify = "LEFT" },
            } },
        })
    end
    return view
end

-- Under the keeps and outposts, across both columns, down to the bottom of the captures.
function Overlord.LeaderboardUI:PlaceArenaView()
    local view = lbFrame and lbFrame.arenaView
    if not view or not lbFrame.capturesPanel then return end
    view:ClearAllPoints()
    view:SetPoint("TOPLEFT", lbFrame.guildKeepBlock, "BOTTOMLEFT", 0, -SitesWeek.ARENA_GAP)
    view:SetPoint("RIGHT", lbFrame.outpostBlock, "RIGHT", 0, 0)
    view:SetPoint("BOTTOM", lbFrame.capturesPanel, "BOTTOM", 0, 0)
end

function Overlord.LeaderboardUI:RefreshArena()
    local view = lbFrame and lbFrame.arenaView
    if not view or not view:IsVisible() then return end
    -- (The folds keep their tables while nothing changed: Paint skips an unchanged list.)
    local arena = Overlord.Arena
    if arena and arena.GetBoard then
        local board = arena:GetBoard()
        local holder = board.holder
        local title = (L.ARENA_TIP_TITLE or "Gurubashi Arena") .. " - "
        -- (The holder in the title, cut to what the column leaves; whole, and since when, on hover.)
        view.arena.title.title:SetText(title .. (holder
            and SitesWeek.Colored(TruncateTextToWidth(holder.guild, 110, "GameFontNormal"), holder.faction)
            or "|cFFB3B3B3" .. (L.ARENA_UNCLAIMED or "Unclaimed") .. "|r"))
        view.arena.pages[1].list, view.arena.pages[2].list = board.guilds, board.recent
        SitesWeek.PaintColumn(view.arena)
    end
    if view.leaders then
        local fold = Overlord.CityBosses:Fold()
        view.leaders.pages[1].list, view.leaders.pages[2].list = fold.ranking, fold.list
        -- (Painted again all the same: its ages move while the list does not.)
        view.leaders.pages[2]._paintedList = nil
        SitesWeek.PaintColumn(view.leaders)
    end
end

function Overlord.LeaderboardUI:CreateFrame()
    local P = GetPalette()

    lbFrame = CreateFrame("Frame", "OverlordLeaderboardFrame", UIParent, "BackdropTemplate")
    -- Built ahead in slices (LbBuild): hidden from its first line, so a half-built window
    -- is never drawn; Show fits its height once it is really shown.
    if LbBuild.co and coroutine.running() == LbBuild.co then
        lbFrame:Hide()
        lbFrame._lbBuiltHidden = true
    end
    if Overlord.UI.AttachOpenFade then Overlord.UI.AttachOpenFade(lbFrame) end
    lbFrame:SetSize(LB_FRAME_W, 500)
    lbFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    ApplyOfficialFrameBackdrop(lbFrame, P)
    lbFrame:EnableMouse(true)
    lbFrame:SetMovable(true)
    lbFrame:RegisterForDrag("LeftButton")
    lbFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    lbFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    lbFrame:SetFrameStrata("HIGH")
    lbFrame:SetFrameLevel(50)
    -- Several Overlord windows share this layer: the one shown or clicked last goes in
    -- front, whole (without this their contents interleave where they overlap).
    if lbFrame.SetToplevel then lbFrame:SetToplevel(true) end
    lbFrame:SetClampedToScreen(true)
    -- Fond plein : la texture de fond des bulles laisse passer 9 % de ce qui est derriere
    -- elle, meme a opacite 1. Un aplat opaque, un niveau sous la fenetre, la ferme.
    local solid = CreateFrame("Frame", nil, lbFrame)
    solid:SetPoint("TOPLEFT", 4, -4)
    solid:SetPoint("BOTTOMRIGHT", -4, 4)
    solid:SetFrameLevel(math.max(0, lbFrame:GetFrameLevel() - 1))
    local solidFill = solid:CreateTexture(nil, "BACKGROUND")
    solidFill:SetAllPoints()
    solidFill:SetColorTexture(0.026, 0.026, 0.026, 1)
    lbFrame._preferredScale = 1
    lbFrame:RegisterEvent("DISPLAY_SIZE_CHANGED")
    lbFrame:RegisterEvent("UI_SCALE_CHANGED")
    lbFrame:SetScript("OnEvent", function()
        FitLeaderboardFrameScale(lbFrame._preferredScale)
    end)

    -- Titre (or officiel Blizzard)
    local title = lbFrame:CreateFontString(nil, "OVERLAY", "Fancy24Font")
    title:SetPoint("TOP", 0, -27)
    title:SetText(L.LB_TITLE)
    title:SetTextColor(P.accent[1], P.accent[2], P.accent[3])
    title:SetShadowOffset(1, -1)
    title:SetShadowColor(0, 0, 0, 0.6)

    -- Sous-titre : date de la campagne, lisible (creme, taille normale).
    lbFrame.subtitle = lbFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    lbFrame.subtitle:SetPoint("TOP", title, "BOTTOM", 0, -3)
    local startDate, endDate = Overlord:GetCampaignDateRange()
    lbFrame.subtitle:SetText(string.format(L.LB_CAMPAIGN_DATE, startDate, endDate))
    lbFrame.subtitle:SetTextColor(0.95, 0.88, 0.70, 1)
    lbFrame.subtitle:SetShadowOffset(1, -1)

    -- Kills Alliance / Horde sous la campagne (blasons de part et d'autre).
    lbFrame.totalText = lbFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    lbFrame.totalText:SetPoint("TOP", lbFrame.subtitle, "BOTTOM", 0, -6)
    lbFrame.totalText:SetTextColor(P.white[1], P.white[2], P.white[3])
    -- Cadre en bois neutre des panneaux Blizzard, sur une couche a part : le fond
    -- actuel reste dessous.
    lbFrame.bgBorder = Overlord.UI.ApplyWoodenNeutralFrame
        and Overlord.UI.ApplyWoodenNeutralFrame(lbFrame)

    -- Voile d'illustration : centre, par-dessus les listes et
    -- sous le cadre en bois. Additif : il eclaire les panneaux sombres sans assombrir le
    -- texte, alors qu'une image posee derriere les panneaux (opaques) ne se verrait que
    -- dans les interstices. Ne prend pas la souris.
    local keyart = CreateFrame("Frame", nil, lbFrame)
    keyart:SetPoint("TOPLEFT", 8, -8)
    keyart:SetPoint("BOTTOMRIGHT", -8, 8)
    keyart:SetFrameLevel(lbFrame:GetFrameLevel() + 15)
    keyart:SetClipsChildren(true)
    local keyartTex = keyart:CreateTexture(nil, "ARTWORK")
    keyartTex:SetTexture(LB_KEYART.texture)
    keyartTex:SetBlendMode("ADD")
    keyartTex:SetAlpha(LB_KEYART.alpha)
    keyartTex:SetPoint("CENTER")
    -- Elle couvre la fenetre sans se deformer : ce qui depasse est coupe par le cadre.
    local function fitKeyart(_, width, height)
        if not width or not height or width <= 0 or height <= 0 then return end
        local w, h = width, width / LB_KEYART.ratio
        if h < height then w, h = height * LB_KEYART.ratio, height end
        keyartTex:SetSize(w, h)
    end
    fitKeyart(nil, LB_FRAME_W - 16, 484)
    keyart:SetScript("OnSizeChanged", fitKeyart)
    lbFrame.keyart = keyart

    -- Reuse the existing panel texture and fonts. No search icon/atlas or ticker.
    local searchPanel = CreateOfficialSubPanel(lbFrame, 266, 28, P, { header = true })
    searchPanel:SetPoint("TOPLEFT", lbFrame, "TOPLEFT", LB_FRAME_PAD, -20)
    local searchBox = CreateFrame("EditBox", nil, searchPanel)
    lbFrame.searchBox = searchBox
    searchBox:SetPoint("TOPLEFT", 10, -2)
    searchBox:SetPoint("BOTTOMRIGHT", -30, 2)
    searchBox:SetFontObject("GameFontHighlightSmall")
    searchBox:SetAutoFocus(false)
    searchBox:SetMaxLetters(64)
    local placeholder = searchBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    placeholder:SetPoint("LEFT")
    placeholder:SetText(L.LB_SEARCH_PLACEHOLDER or "Player or guild...")
    placeholder:SetTextColor(P.muted[1], P.muted[2], P.muted[3])
    local clear = CreateFrame("Button", nil, searchPanel)
    lbFrame.searchClear = clear
    clear:SetSize(26, 24)
    clear:SetPoint("RIGHT", -2, 0)
    clear:SetNormalFontObject("GameFontNormal")
    clear:SetHighlightFontObject("GameFontHighlight")
    clear:SetText("×")
    clear:Hide()
    clear:SetScript("OnClick", function() searchBox:SetText(""); searchBox:ClearFocus() end)
    searchBox:SetScript("OnTextChanged", function(box)
        local text = box:GetText() or ""
        placeholder:SetShown(text == "")
        clear:SetShown(text ~= "")
        Overlord.LeaderboardUI:SetSearchText(text)
    end)
    searchBox:SetScript("OnEscapePressed", function(box) box:SetText(""); box:ClearFocus() end)
    searchBox:SetScript("OnEnterPressed", function(box) box:ClearFocus() end)
    searchBox:SetScript("OnHide", function(box) box:ClearFocus() end)
    -- Campagne en cours (ruleset) : les joueurs savent dans quelle campagne ils sont.
    local rulesetLabel = lbFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rulesetLabel:SetPoint("LEFT", searchPanel, "RIGHT", 10, 0)
    rulesetLabel:SetJustifyH("LEFT")
    lbFrame.rulesetLabel = rulesetLabel
    Overlord.LeaderboardUI:RefreshRulesetLabel()
    lbFrame.searchStatus = searchPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    -- A cote du ruleset (sous la recherche se trouvent les infos de campagne).
    lbFrame.searchStatus:SetPoint("LEFT", rulesetLabel, "RIGHT", 14, 0)
    lbFrame.searchStatus:SetTextColor(P.muted[1], P.muted[2], P.muted[3])
    lbFrame:SetScript("OnHide", function()
        if lbFrame.search then lbFrame.search:Cancel() end
        if lbFrame.infoTicker then lbFrame.infoTicker:Cancel(); lbFrame.infoTicker = nil end
        -- 2.5.2: closed, the window lets go of its copy of the ranking view, of the medals read
        -- from it and of a search result (the query typed stays). Each opening builds them again
        -- from the display cache (Refresh); kept, they held a whole older view next to the one
        -- built since (by Nemesis, by sync), several MB for the rest of the session.
        lbFrame._lbView, lbFrame._lbSource, lbFrame._infoDc = nil, nil, nil
        GuildRating.medals = nil
        -- (Each list's record of its last inputs holds those lists too; a reopened window
        -- repaints every list in full anyway, LbPerf.paintGen.)
        for _, key in ipairs({ "scrollKills", "scrollGuild", "scrollGuildKeep", "scrollOutpost", "scrollAlli", "scrollHorde" }) do
            local scroll = lbFrame[key]
            if scroll then scroll._lbInputs, scroll._lbInputsValid = nil, nil end
        end
        if lbFrame.search then lbFrame.search.result, lbFrame.search.source = nil, nil end
    end)

    -- Infos de part et d'autre du titre (donnees deja locales, aucun paquet), sur les
    -- deux lignes du centre (date de campagne, totaux) : a gauche la campagne, a droite
    -- le joueur et sa guilde, meme police que le centre.
    local function InfoLine(row, side)
        local fs = lbFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        -- Un seul point : les lignes du centre sont centrees sur le cadre, donc leur
        -- haut-centre est au milieu ; on se decale jusqu'a la marge.
        local reach = LB_FRAME_W / 2 - LB_FRAME_PAD - 4
        if side == "LEFT" then
            fs:SetPoint("TOPLEFT", row, "TOP", -reach, 0)
        else
            fs:SetPoint("TOPRIGHT", row, "TOP", reach, 0)
        end
        fs:SetJustifyH(side)
        fs:SetWidth(440)
        fs:SetWordWrap(false)
        fs:SetMaxLines(1)
        fs:SetShadowOffset(1, -1)
        return fs
    end
    lbFrame.infoLeft = { InfoLine(lbFrame.subtitle, "LEFT"), InfoLine(lbFrame.totalText, "LEFT") }
    lbFrame.infoRight = { InfoLine(lbFrame.subtitle, "RIGHT"), InfoLine(lbFrame.totalText, "RIGHT") }
    lbFrame:HookScript("OnShow", function()
        if lbFrame.Raise then lbFrame:Raise() end
        -- (Shown again by its parent: the view let go at OnHide is built again here; an opening
        -- by Show refreshes right after.)
        if not lbFrame._lbView and not lbFrame._lbOpening then Overlord.LeaderboardUI:Refresh() end
        -- Shown again by its parent (Alt+Z, cinematic): OnHide stopped the badge, and a
        -- repaint while the parent was hidden must not hide that from this one.
        if lbFrame.syncBadge then lbFrame.syncBadge._paint = nil end
        Overlord.LeaderboardUI:RefreshSyncBadge()
        Overlord.LeaderboardUI:RefreshRulesetLabel()
        if lbFrame.infoTicker or not (C_Timer and C_Timer.NewTicker) then return end
        lbFrame.infoTicker = C_Timer.NewTicker(30, function()
            if lbFrame:IsShown() then
                Overlord.LeaderboardUI:RefreshInfoLines()
                Overlord.LeaderboardUI:RefreshSyncBadge()
                Overlord.LeaderboardUI:RefreshRulesetLabel()
            end
        end)
    end)
    self:CreateSyncBadge(title)
    LbBuild.Step()

    -- En-tetes de colonnes (bandeau sombre, meme largeur que les lignes)
    lbFrame.leftStackAnchor = CreateFrame("Frame", nil, lbFrame)
    lbFrame.leftStackAnchor:Hide()

    local headerBand = CreateOfficialSubPanel(lbFrame, LB_MAIN_W, LB_HEADER_H, P, { header = true })
    headerBand:SetPoint("TOP", lbFrame.subtitle, "BOTTOM", 0, -6)
    lbFrame.headerBand = headerBand
    lbFrame.killsTitle = Overlord.LeaderboardUI.AddTableTitle(
        headerBand, L.LB_TABLE_PLAYER_KILLS or "Player kills", P)
    local killCols = GetKillLayoutSegments()
    local hRank = headerBand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hRank:SetPoint("CENTER", headerBand, "LEFT", killCols.rank.center, 0)
    hRank:SetWidth(killCols.rank.width)
    hRank:SetJustifyH("CENTER")
    hRank:SetText("#")
    ApplyOfficialHeaderColor(hRank, P)

    local hRace = headerBand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hRace:SetPoint("CENTER", headerBand, "LEFT", killCols.race.center, 0)
    hRace:SetWidth(killCols.race.width)
    hRace:SetJustifyH("CENTER")
    hRace:SetText(L.LB_COL_RACE)
    ApplyOfficialHeaderColor(hRace, P)

    local hClass = headerBand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hClass:SetPoint("CENTER", headerBand, "LEFT", killCols.class.center, 0)
    hClass:SetWidth(killCols.class.width)
    hClass:SetJustifyH("CENTER")
    hClass:SetText(L.LB_COL_CLASS)
    ApplyOfficialHeaderColor(hClass, P)

    local hName = headerBand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hName:SetPoint("CENTER", headerBand, "LEFT", killCols.player.center, 0)
    hName:SetWidth(killCols.player.width)
    hName:SetJustifyH("CENTER")
    hName:SetText(L.LB_COL_PLAYER)
    ApplyOfficialHeaderColor(hName, P)

    -- HK and KB: a click on the header sorts the table by that column (HK by default), an
    -- arrow marks the one that sorts, as in the guild table.
    lbFrame.playerSortHeaders = {
        kills = PlayerSort.CreateHeader(headerBand, "kills", killCols.kills.center,
            killCols.kills.width, L.LB_COL_KILLS, P),
        kb = PlayerSort.CreateHeader(headerBand, "kb", killCols.kb.center,
            killCols.kb.width, L.LB_COL_KB or "KB", P),
    }

    -- Classement kills : 10 lignes visibles, defilement molette comme les captures
    local killsViewportH = MAX_VISIBLE_KILL_ROWS * KILL_ROW_HEIGHT
    lbFrame.killsViewportH = killsViewportH

    local killsPanel = CreateOfficialSubPanel(lbFrame, LB_MAIN_W, killsViewportH + 8, P)
    killsPanel:SetPoint("TOP", headerBand, "BOTTOM", 0, -4)
    lbFrame.killsPanel = killsPanel

    local scrollKills = CreateFrame("ScrollFrame", "OverlordLBScrollKills", killsPanel)
    scrollKills:SetSize(LB_MAIN_W, killsViewportH)
    scrollKills:SetPoint("TOP", killsPanel, "TOP", 0, -4)
    scrollKills:EnableMouse(true)
    scrollKills:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.LB_KILLS_SCROLL_TOOLTIP, 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    scrollKills:SetScript("OnLeave", GameTooltip_Hide)
    scrollKills:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll()
        local maxScroll = self:GetVerticalScrollRange()
        local step = KILL_ROW_HEIGHT * 3
        local newVal = cur - delta * step
        newVal = math.max(0, math.min(maxScroll, newVal))
        self:SetVerticalScroll(newVal)
    end)
    scrollKills:HookScript("OnVerticalScroll", function()
        if RenderKillRows then RenderKillRows(false, true) end
        UpdateLeaderboardScrollIndicator(
            scrollKills, lbFrame.killsScrollIndUp, lbFrame.killsScrollIndDown)
    end)

    local scrollChildKills = CreateFrame("Frame", nil, scrollKills)
    scrollChildKills:SetWidth(LB_MAIN_W)
    scrollChildKills:SetHeight(killsViewportH)
    scrollKills:SetScrollChild(scrollChildKills)
    lbFrame.killsScrollIndUp, lbFrame.killsScrollIndDown =
        CreateScrollIndicators(killsPanel, scrollKills)
    AttachCleanScrollRail(scrollKills, killsPanel,
        lbFrame.killsScrollIndUp, lbFrame.killsScrollIndDown, P)

    lbFrame.scrollKills = scrollKills
    lbFrame.scrollChildKills = scrollChildKills
    -- (Sorted by killing blows before anybody has one: said, as the guild table does.)
    lbFrame.kbEmptyHint = killsPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    lbFrame.kbEmptyHint:SetPoint("CENTER", scrollKills, "CENTER", 0, 0)
    lbFrame.kbEmptyHint:SetWidth(260)
    lbFrame.kbEmptyHint:SetJustifyH("CENTER")
    lbFrame.kbEmptyHint:SetTextColor(P.gray[1], P.gray[2], P.gray[3], 0.85)
    lbFrame.kbEmptyHint:SetText(L.LB_KB_EMPTY or "")
    lbFrame.kbEmptyHint:Hide()
    LbBuild.Step()

    -- Conteneur captures dans un sous-panneau WC3
    local capturesBlockH = 200
    local captureScrollBottomInset = 14

    -- Classement guildes (tués) : colonne droite, hauteur = kills + captures
    local guildBlock = CreateFrame("Frame", nil, lbFrame)
    guildBlock:SetSize(LB_GUILD_KILLS_W, 400)
    lbFrame.guildBlock = guildBlock

    local guildHeaderBand = CreateOfficialSubPanel(guildBlock, LB_GUILD_KILLS_W, LB_HEADER_H, P, { header = true })
    guildHeaderBand:SetPoint("TOP", guildBlock, "TOP", 0, 0)
    lbFrame.guildHeaderBand = guildHeaderBand
    lbFrame.guildTitle = Overlord.LeaderboardUI.AddTableTitle(
        guildHeaderBand, L.LB_TABLE_GUILDS or "Guilds", P)
    local ghRank = guildHeaderBand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ghRank:SetPoint("CENTER", guildHeaderBand, "CENTER", LB_GUILD_COL_RANK, 0)
    ghRank:SetWidth(LB_GUILD_RANK_W)
    ghRank:SetJustifyH("CENTER")
    ghRank:SetText("#")
    ApplyOfficialHeaderColor(ghRank, P)
    local ghName = guildHeaderBand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ghName:SetPoint("CENTER", guildHeaderBand, "CENTER", LB_GUILD_COL_NAME, 0)
    ghName:SetWidth(LB_GUILD_NAME_W)
    ghName:SetJustifyH("CENTER")
    ghName:SetText(L.LB_COL_GUILD or "Guild")
    ApplyOfficialHeaderColor(ghName, P)
    -- Membres classes de la guilde : un gros total vient souvent d'une grosse guilde.
    local ghMembers = guildHeaderBand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ghMembers:SetPoint("CENTER", guildHeaderBand, "CENTER", LB_GUILD_COL_MEMBERS, 0)
    ghMembers:SetWidth(LB_GUILD_MEMBERS_W)
    ghMembers:SetJustifyH("CENTER")
    ghMembers:SetText(L.LB_COL_MEMBERS or "Members")
    ApplyOfficialHeaderColor(ghMembers, P)
    -- VH et cote : un clic sur l'en-tete trie le tableau par cette colonne (les VH par
    -- defaut) ; une fleche marque la colonne qui trie.
    lbFrame.guildSortHeaders = {
        kills = GuildRating.CreateSortHeader(guildHeaderBand, "kills",
            LB_GUILD_COL_KILLS, LB_GUILD_KILLS_TEXT_W, L.LB_COL_KILLS, P),
        rating = GuildRating.CreateSortHeader(guildHeaderBand, "rating",
            GuildRating.COL_POINTS, GuildRating.POINTS_W, L.LB_COL_RATING or "Rating", P),
    }

    local guildPanel = CreateOfficialSubPanel(guildBlock, LB_GUILD_KILLS_W, 400, P)
    guildPanel:SetPoint("TOP", guildHeaderBand, "BOTTOM", 0, -LB_GAP_HEADER)
    guildPanel:SetPoint("BOTTOM", guildBlock, "BOTTOM", 0, 0)
    guildPanel:SetPoint("LEFT", guildBlock, "LEFT", 0, 0)
    guildPanel:SetPoint("RIGHT", guildBlock, "RIGHT", 0, 0)
    lbFrame.guildPanel = guildPanel

    local scrollGuild = CreateFrame("ScrollFrame", "OverlordLBScrollGuild", guildPanel)
    scrollGuild:EnableMouse(true)
    scrollGuild:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.LB_KILLS_SCROLL_TOOLTIP, 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    scrollGuild:SetScript("OnLeave", GameTooltip_Hide)
    scrollGuild:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll()
        local maxScroll = self:GetVerticalScrollRange()
        local step = GUILD_ROW_HEIGHT * 3
        local newVal = cur - delta * step
        newVal = math.max(0, math.min(maxScroll, newVal))
        self:SetVerticalScroll(newVal)
    end)
    scrollGuild:HookScript("OnVerticalScroll", function()
        LbPerf.PaintList("guild")
        UpdateLeaderboardScrollIndicator(
            scrollGuild, lbFrame.guildScrollIndUp, lbFrame.guildScrollIndDown)
    end)

    local scrollChildGuild = CreateFrame("Frame", nil, scrollGuild)
    scrollChildGuild:SetWidth(LB_GUILD_KILLS_W)
    scrollChildGuild:SetHeight(GUILD_ROW_HEIGHT * 10)
    scrollGuild:SetScrollChild(scrollChildGuild)
    lbFrame.guildScrollIndUp, lbFrame.guildScrollIndDown =
        CreateScrollIndicators(guildPanel, scrollGuild)
    AttachCleanScrollRail(scrollGuild, guildPanel,
        lbFrame.guildScrollIndUp, lbFrame.guildScrollIndDown, P)

    lbFrame.scrollGuild = scrollGuild
    lbFrame.scrollChildGuild = scrollChildGuild

    lbFrame.guildEmptyHint = guildPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    lbFrame.guildEmptyHint:SetPoint("CENTER", scrollGuild, "CENTER", 0, 0)
    lbFrame.guildEmptyHint:SetWidth(LB_GUILD_KILLS_W - 24)
    lbFrame.guildEmptyHint:SetJustifyH("CENTER")
    lbFrame.guildEmptyHint:SetTextColor(P.gray[1], P.gray[2], P.gray[3], 0.85)
    lbFrame.guildEmptyHint:SetText(L.LB_GUILD_EMPTY or "")
    lbFrame.guildEmptyHint:Hide()
    LbBuild.Step()

    -- Fortins guildes : a droite du tableau des guildes
    local guildKeepBlock = CreateFrame("Frame", nil, lbFrame)
    guildKeepBlock:SetSize(LB_GUILD_KEEP_W, 400)
    lbFrame.guildKeepBlock = guildKeepBlock

    local guildKeepHeaderBand = CreateOfficialSubPanel(guildKeepBlock, LB_GUILD_KEEP_W, LB_HEADER_H, P, { header = true })
    guildKeepHeaderBand:SetPoint("TOP", guildKeepBlock, "TOP", 0, 0)
    lbFrame.guildKeepHeaderBand = guildKeepHeaderBand
    lbFrame.guildKeepTitle = Overlord.LeaderboardUI.AddTableTitle(
        guildKeepHeaderBand, L.GUIDE_SECTION_GUILD_KEEP or "Guild Keeps", P)
    local gkhKeep = guildKeepHeaderBand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    gkhKeep:SetPoint("CENTER", guildKeepHeaderBand, "CENTER", LB_GK_COL_KEEP, 0)
    gkhKeep:SetWidth(GUILD_KEEP_ICON + 4 + LB_GK_KEEP_NAME_W)
    gkhKeep:SetJustifyH("CENTER")
    gkhKeep:SetText(L.LB_COL_KEEP or "Keep")
    ApplyOfficialHeaderColor(gkhKeep, P)
    local gkhGuild = guildKeepHeaderBand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    gkhGuild:SetPoint("CENTER", guildKeepHeaderBand, "CENTER", LB_GK_COL_GUILD, 0)
    gkhGuild:SetWidth(LB_GK_GUILD_NAME_W)
    gkhGuild:SetJustifyH("CENTER")
    gkhGuild:SetText(L.LB_COL_HELD_BY or "Held by")
    ApplyOfficialHeaderColor(gkhGuild, P)

    local guildKeepPanel = CreateOfficialSubPanel(guildKeepBlock, LB_GUILD_KEEP_W, 400, P)
    guildKeepPanel:SetPoint("TOP", guildKeepHeaderBand, "BOTTOM", 0, -LB_GAP_HEADER)
    guildKeepPanel:SetPoint("BOTTOM", guildKeepBlock, "BOTTOM", 0, 0)
    guildKeepPanel:SetPoint("LEFT", guildKeepBlock, "LEFT", 0, 0)
    guildKeepPanel:SetPoint("RIGHT", guildKeepBlock, "RIGHT", 0, 0)
    lbFrame.guildKeepPanel = guildKeepPanel

    local scrollGuildKeep = CreateFrame("ScrollFrame", "OverlordLBScrollGuildKeep", guildKeepPanel)
    scrollGuildKeep:EnableMouse(true)
    scrollGuildKeep:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.LB_KILLS_SCROLL_TOOLTIP, 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    scrollGuildKeep:SetScript("OnLeave", GameTooltip_Hide)
    scrollGuildKeep:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll()
        local maxScroll = self:GetVerticalScrollRange()
        local step = GUILD_ROW_HEIGHT * 3
        local newVal = cur - delta * step
        newVal = math.max(0, math.min(maxScroll, newVal))
        self:SetVerticalScroll(newVal)
    end)
    scrollGuildKeep:HookScript("OnVerticalScroll", function()
        LbPerf.PaintList("keep")
        UpdateLeaderboardScrollIndicator(
            scrollGuildKeep, lbFrame.guildKeepScrollIndUp, lbFrame.guildKeepScrollIndDown)
    end)

    local scrollChildGuildKeep = CreateFrame("Frame", nil, scrollGuildKeep)
    scrollChildGuildKeep:SetWidth(LB_GUILD_KEEP_W)
    scrollChildGuildKeep:SetHeight(GUILD_ROW_HEIGHT * 10)
    scrollGuildKeep:SetScrollChild(scrollChildGuildKeep)
    lbFrame.guildKeepScrollIndUp, lbFrame.guildKeepScrollIndDown =
        CreateScrollIndicators(guildKeepPanel, scrollGuildKeep)
    AttachCleanScrollRail(scrollGuildKeep, guildKeepPanel,
        lbFrame.guildKeepScrollIndUp, lbFrame.guildKeepScrollIndDown, P)

    lbFrame.scrollGuildKeep = scrollGuildKeep
    lbFrame.scrollChildGuildKeep = scrollChildGuildKeep

    lbFrame.guildKeepEmptyHint = guildKeepPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    lbFrame.guildKeepEmptyHint:SetPoint("CENTER", scrollGuildKeep, "CENTER", 0, 0)
    lbFrame.guildKeepEmptyHint:SetWidth(LB_GUILD_KEEP_W - 16)
    lbFrame.guildKeepEmptyHint:SetJustifyH("CENTER")
    lbFrame.guildKeepEmptyHint:SetTextColor(P.gray[1], P.gray[2], P.gray[3], 0.85)
    lbFrame.guildKeepEmptyHint:SetText(L.LB_GUILD_KEEP_EMPTY or "")
    lbFrame.guildKeepEmptyHint:Hide()
    LbBuild.Step()

    -- Avant-postes : derniere colonne, a droite des fortins
    local outpostBlock = CreateFrame("Frame", nil, lbFrame)
    outpostBlock:SetSize(LB_OUTPOST_W, 400)
    lbFrame.outpostBlock = outpostBlock

    local outpostHeaderBand = CreateOfficialSubPanel(outpostBlock, LB_OUTPOST_W, LB_HEADER_H, P, { header = true })
    outpostHeaderBand:SetPoint("TOP", outpostBlock, "TOP", 0, 0)
    lbFrame.outpostHeaderBand = outpostHeaderBand
    lbFrame.outpostTitle = Overlord.LeaderboardUI.AddTableTitle(
        outpostHeaderBand, L.GUIDE_SECTION_OUTPOST or "Guild outposts", P)
    local ophOutpost = outpostHeaderBand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ophOutpost:SetPoint("CENTER", outpostHeaderBand, "CENTER", LB_OP_COL_OUTPOST, 0)
    ophOutpost:SetWidth(GUILD_KEEP_ICON + 4 + LB_OP_OUTPOST_NAME_W)
    ophOutpost:SetJustifyH("CENTER")
    ophOutpost:SetText(L.LB_COL_OUTPOST or "Outpost")
    ApplyOfficialHeaderColor(ophOutpost, P)
    local ophGuild = outpostHeaderBand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ophGuild:SetPoint("CENTER", outpostHeaderBand, "CENTER", LB_OP_COL_GUILD, 0)
    ophGuild:SetWidth(LB_OP_GUILD_NAME_W)
    ophGuild:SetJustifyH("CENTER")
    ophGuild:SetText(L.LB_COL_HELD_BY or "Held by")
    ApplyOfficialHeaderColor(ophGuild, P)

    local outpostPanel = CreateOfficialSubPanel(outpostBlock, LB_OUTPOST_W, 400, P)
    outpostPanel:SetPoint("TOP", outpostHeaderBand, "BOTTOM", 0, -LB_GAP_HEADER)
    outpostPanel:SetPoint("BOTTOM", outpostBlock, "BOTTOM", 0, 0)
    outpostPanel:SetPoint("LEFT", outpostBlock, "LEFT", 0, 0)
    outpostPanel:SetPoint("RIGHT", outpostBlock, "RIGHT", 0, 0)
    lbFrame.outpostPanel = outpostPanel

    local scrollOutpost = CreateFrame("ScrollFrame", "OverlordLBScrollOutpost", outpostPanel)
    scrollOutpost:EnableMouse(true)
    scrollOutpost:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.LB_KILLS_SCROLL_TOOLTIP, 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    scrollOutpost:SetScript("OnLeave", GameTooltip_Hide)
    scrollOutpost:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll()
        local maxScroll = self:GetVerticalScrollRange()
        local step = GUILD_ROW_HEIGHT * 3
        local newVal = cur - delta * step
        newVal = math.max(0, math.min(maxScroll, newVal))
        self:SetVerticalScroll(newVal)
    end)
    scrollOutpost:HookScript("OnVerticalScroll", function()
        LbPerf.PaintList("outpost")
        UpdateLeaderboardScrollIndicator(
            scrollOutpost, lbFrame.outpostScrollIndUp, lbFrame.outpostScrollIndDown)
    end)

    local scrollChildOutpost = CreateFrame("Frame", nil, scrollOutpost)
    scrollChildOutpost:SetWidth(LB_OUTPOST_W)
    scrollChildOutpost:SetHeight(GUILD_ROW_HEIGHT * 10)
    scrollOutpost:SetScrollChild(scrollChildOutpost)
    lbFrame.outpostScrollIndUp, lbFrame.outpostScrollIndDown =
        CreateScrollIndicators(outpostPanel, scrollOutpost)
    AttachCleanScrollRail(scrollOutpost, outpostPanel,
        lbFrame.outpostScrollIndUp, lbFrame.outpostScrollIndDown, P)

    lbFrame.scrollOutpost = scrollOutpost
    lbFrame.scrollChildOutpost = scrollChildOutpost

    lbFrame.outpostEmptyHint = outpostPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    lbFrame.outpostEmptyHint:SetPoint("CENTER", scrollOutpost, "CENTER", 0, 0)
    lbFrame.outpostEmptyHint:SetWidth(LB_OUTPOST_W - 16)
    lbFrame.outpostEmptyHint:SetJustifyH("CENTER")
    lbFrame.outpostEmptyHint:SetTextColor(P.gray[1], P.gray[2], P.gray[3], 0.85)
    lbFrame.outpostEmptyHint:SetText(L.LB_OUTPOST_EMPTY or "")
    lbFrame.outpostEmptyHint:Hide()
    self:CreateSitesWeekToggle(P)
    LbBuild.Step()

    -- Pied de page (positionne par LayoutLeaderboardSections)
    local footerBand = CreateOfficialSubPanel(lbFrame, LB_FRAME_W - 2 * LB_FRAME_PAD, 28, P)
    lbFrame.footerBand = footerBand

    local capturesPanel = CreateOfficialSubPanel(lbFrame, LB_MAIN_W, capturesBlockH + 10, P)
    lbFrame.capturesPanel = capturesPanel

    local capturesContainer = CreateFrame("Frame", nil, capturesPanel)
    capturesContainer:SetSize(LB_MAIN_W, capturesBlockH)
    capturesContainer:SetPoint("TOP", capturesPanel, "TOP", 0, -6)
    capturesContainer:SetPoint("LEFT", capturesPanel, "LEFT", 4, 0)
    lbFrame.capturesContainer = capturesContainer

    -- Separateur vertical entre les deux colonnes captures
    local colDivider = capturesContainer:CreateTexture(nil, "ARTWORK")
    colDivider:SetColorTexture(P.divider[1], P.divider[2], P.divider[3], 0.35)
    colDivider:SetSize(1, capturesBlockH - 12)
    colDivider:SetPoint("CENTER", capturesContainer, "CENTER", 0, -6)

    local colWidth = LB_CAPTURE_PANEL_W

    -- Colonne gauche : Alliance - Captures (scroll a la molette uniquement)
    local leftCol = CreateFrame("Frame", nil, capturesContainer)
    leftCol:SetSize(colWidth, capturesBlockH)
    leftCol:SetPoint("LEFT", capturesContainer, "LEFT", 0, 0)

    lbFrame.captionAlli = leftCol:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbFrame.captionAlli:SetPoint("TOP", leftCol, "TOP", 0, -2)
    lbFrame.captionAlli:SetTextColor(P.accent[1], P.accent[2], P.accent[3])
    lbFrame.captionAlli:SetText(LbCrestMarkup("Alliance", 18) .. " " .. (L.LB_CAPTURES_ALLIANCE or "Alliance: Captures"))

    local captureScrollViewportH = capturesBlockH - 16 - captureScrollBottomInset

    local scrollAlli = CreateFrame("ScrollFrame", "OverlordLBScrollAlli", leftCol)
    scrollAlli:SetSize(colWidth, captureScrollViewportH)
    scrollAlli:SetPoint("TOP", leftCol, "TOP", 0, -16)
    scrollAlli:EnableMouse(true)
    scrollAlli:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(L.LB_CAPTURES_SCROLL_TOOLTIP, 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    scrollAlli:SetScript("OnLeave", GameTooltip_Hide)
    scrollAlli:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll()
        local maxScroll = self:GetVerticalScrollRange()
        local step = CAPTURE_ROW_HEIGHT * 3
        local newVal = cur - delta * step
        newVal = math.max(0, math.min(maxScroll, newVal))
        self:SetVerticalScroll(newVal)
    end)
    scrollAlli:HookScript("OnVerticalScroll", function()
        LbPerf.PaintList("Alliance")
        UpdateLeaderboardScrollIndicator(
            scrollAlli, lbFrame.alliScrollIndUp, lbFrame.alliScrollIndDown)
    end)

    local scrollChildAlli = CreateFrame("Frame", nil, scrollAlli)
    scrollChildAlli:SetWidth(colWidth)
    scrollChildAlli:SetHeight(captureScrollViewportH)
    scrollAlli:SetScrollChild(scrollChildAlli)
    lbFrame.alliScrollIndUp, lbFrame.alliScrollIndDown =
        CreateScrollIndicators(leftCol, scrollAlli)
    AttachCleanScrollRail(scrollAlli, leftCol,
        lbFrame.alliScrollIndUp, lbFrame.alliScrollIndDown, P)

    lbFrame.alliLines = {}

    -- Colonne droite : Horde - Captures (scroll a la molette uniquement)
    local rightCol = CreateFrame("Frame", nil, capturesContainer)
    rightCol:SetSize(colWidth, capturesBlockH)
    rightCol:SetPoint("RIGHT", capturesContainer, "RIGHT", 0, 0)

    lbFrame.captionHorde = rightCol:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbFrame.captionHorde:SetPoint("TOP", rightCol, "TOP", 0, -2)
    lbFrame.captionHorde:SetTextColor(P.accent[1], P.accent[2], P.accent[3])
    lbFrame.captionHorde:SetText(LbCrestMarkup("Horde", 18) .. " " .. (L.LB_CAPTURES_HORDE or "Horde: Captures"))

    local scrollHorde = CreateFrame("ScrollFrame", "OverlordLBScrollHorde", rightCol)
    scrollHorde:SetSize(colWidth, captureScrollViewportH)
    scrollHorde:SetPoint("TOP", rightCol, "TOP", 0, -16)
    scrollHorde:EnableMouse(true)
    scrollHorde:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(L.LB_CAPTURES_SCROLL_TOOLTIP, 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    scrollHorde:SetScript("OnLeave", GameTooltip_Hide)
    scrollHorde:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll()
        local maxScroll = self:GetVerticalScrollRange()
        local step = CAPTURE_ROW_HEIGHT * 3
        local newVal = cur - delta * step
        newVal = math.max(0, math.min(maxScroll, newVal))
        self:SetVerticalScroll(newVal)
    end)
    scrollHorde:HookScript("OnVerticalScroll", function()
        LbPerf.PaintList("Horde")
        UpdateLeaderboardScrollIndicator(
            scrollHorde, lbFrame.hordeScrollIndUp, lbFrame.hordeScrollIndDown)
    end)

    local scrollChildHorde = CreateFrame("Frame", nil, scrollHorde)
    scrollChildHorde:SetWidth(colWidth)
    scrollChildHorde:SetHeight(captureScrollViewportH)
    scrollHorde:SetScrollChild(scrollChildHorde)
    lbFrame.hordeScrollIndUp, lbFrame.hordeScrollIndDown =
        CreateScrollIndicators(rightCol, scrollHorde)
    AttachCleanScrollRail(scrollHorde, rightCol,
        lbFrame.hordeScrollIndUp, lbFrame.hordeScrollIndDown, P)

    lbFrame.hordeLines = {}

    -- Reference des scrolls pour Refresh
    lbFrame.scrollAlli = scrollAlli
    lbFrame.scrollHorde = scrollHorde
    lbFrame.scrollChildAlli = scrollChildAlli
    lbFrame.scrollChildHorde = scrollChildHorde
    lbFrame.captureLineHeight = CAPTURE_ROW_HEIGHT
    lbFrame.captureColWidth = colWidth
    lbFrame.captureScrollHeight = captureScrollViewportH
    lbFrame.capturesBlockH = capturesBlockH
    LbBuild.Step()

    self:UpdateCaptureScrollIndicators() -- kills + captures

    -- Les totaux sont en haut : le pied de page ne garde que sa place (repere du bas).
    footerBand:SetHeight(1)
    footerBand:SetAlpha(0)

    local closeBtn = Overlord.UI.CreateWC3CloseButton(lbFrame, function() Overlord.LeaderboardUI:Hide() end, { gold = P.accent })
    closeBtn:SetPoint("TOPRIGHT", -8, -8)
    -- Au-dessus des coins du cadre en bois.
    if lbFrame.bgBorder then closeBtn:SetFrameLevel(lbFrame.bgBorder:GetFrameLevel() + 5) end

    -- ESC ferme le panneau (SetScript au lieu de UISpecialFrames pour eviter taint)
    -- SetPropagateKeyboardInput est protegee en combat : ne pas l'appeler sous InCombatLockdown.
    lbFrame:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" then
            if not InCombatLockdown() then
                self:SetPropagateKeyboardInput(false)
            end
            -- Echap ferme d'abord la fenetre de guilde ouverte, puis le classement.
            if not GuildRating.HideMembers() then Overlord.LeaderboardUI:Hide() end
        elseif not InCombatLockdown() then
            self:SetPropagateKeyboardInput(true)
        end
    end)
    lbFrame:EnableKeyboard(true)
    LayoutLeaderboardSections()
    FitLeaderboardFrameHeight()
    lbFrame:Hide()
end

-- Pools bornes aux lignes visibles (+ overscan). Les frames WoW ne sont jamais liberees : leur
-- nombre ne doit donc jamais suivre la taille historique du classement.
function Overlord.LeaderboardUI:EnsureKillRows(count)
    if not lbFrame or not lbFrame.scrollChildKills or count < 1 then return end
    local parent = lbFrame.scrollChildKills
    local P = GetPalette()
    while #rows < count do
        local i = #rows + 1
        rows[i] = self:CreateRow(parent, i, -(i - 1) * KILL_ROW_HEIGHT, P)
    end
end

function Overlord.LeaderboardUI:EnsureGuildRows(count)
    if not lbFrame or not lbFrame.scrollChildGuild or count < 1 then return end
    local parent = lbFrame.scrollChildGuild
    local P = GetPalette()
    while #guildRows < count do
        local i = #guildRows + 1
        guildRows[i] = self:CreateGuildRow(parent, i, -(i - 1) * GUILD_ROW_HEIGHT, P)
    end
end

function Overlord.LeaderboardUI:EnsureGuildKeepRows(count)
    if not lbFrame or not lbFrame.scrollChildGuildKeep or count < 1 then return end
    local parent = lbFrame.scrollChildGuildKeep
    local P = GetPalette()
    while #guildKeepRows < count do
        local i = #guildKeepRows + 1
        guildKeepRows[i] = self:CreateGuildKeepRow(parent, i, -(i - 1) * GUILD_ROW_HEIGHT, P)
    end
end

function Overlord.LeaderboardUI:EnsureOutpostRows(count)
    if not lbFrame or not lbFrame.scrollChildOutpost or count < 1 then return end
    local parent = lbFrame.scrollChildOutpost
    local P = GetPalette()
    while #outpostRows < count do
        local i = #outpostRows + 1
        outpostRows[i] = self:CreateOutpostRow(parent, i, -(i - 1) * GUILD_ROW_HEIGHT, P)
    end
end

function Overlord.LeaderboardUI:EnsureCaptureRows(faction, count)
    if not lbFrame or count < 1 then return end
    local isAlliance = faction == "Alliance"
    local parent = isAlliance and lbFrame.scrollChildAlli or lbFrame.scrollChildHorde
    local pool = isAlliance and lbFrame.alliLines or lbFrame.hordeLines
    if not parent or not pool then return end
    local P = GetPalette()
    local width = lbFrame.captureColWidth or LB_CAPTURE_PANEL_W
    while #pool < count do
        local i = #pool + 1
        pool[i] = self:CreateCaptureRow(parent, i, 0, P, width)
    end
end

-- Survol d'une ligne de joueur : guilde connue, lue en memoire (meme source que
-- les totaux de guilde). Aucun message reseau, travail uniquement a l'entree.
function Overlord.LeaderboardUI.OnKillRowEnter(row)
    local name = row and row._olPlayerName
    if not name or not GameTooltip then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local r, g, b = 1, 1, 1
    if row.name and row.name.GetTextColor then r, g, b = row.name:GetTextColor() end
    GameTooltip:AddLine(row._olDisplayName or name, r or 1, g or 1, b or 1)
    local lb = Overlord.Leaderboard
    local guild = ""
    if lb and lb.GetHotPlayerGuildState then
        guild = lb:GetHotPlayerGuildState(name) or ""
    elseif lb and lb.GetPlayerInfo then
        local info = lb:GetPlayerInfo(name)
        guild = info and info.guild or ""
    end
    if guild ~= "" then
        GameTooltip:AddLine(string.format(L.LB_ROW_GUILD or "Guild: %s", guild), 0.4, 1, 0.4)
    else
        GameTooltip:AddLine(L.LB_ROW_NO_GUILD or "Guild unknown", 0.6, 0.6, 0.6)
    end
    -- Its Overlord rank (11 to 15), shown once this client has proven it (RankProof).
    local proof, ranks = Overlord.RankProof, Overlord.Ranks
    local okBadge, badgeRank = false, 0
    if proof and proof.GetBadgeRank then okBadge, badgeRank = pcall(proof.GetBadgeRank, proof, name) end
    badgeRank = okBadge and tonumber(badgeRank) or 0
    if badgeRank > 0 and ranks and ranks.GetRankName then
        local icon = ranks.GetRankIcon and ranks:GetRankIcon(badgeRank)
        GameTooltip:AddLine((icon and ("|T" .. icon .. ":16:16|t ") or "") .. ranks:GetRankName(badgeRank), 1, 0.82, 0)
    end
    if L.LB_KILLS_SCROLL_TOOLTIP then
        GameTooltip:AddLine(L.LB_KILLS_SCROLL_TOOLTIP, 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

-- 1.4.0: hovering a guild lists its ranked members (top 10 + how many more),
-- read from the display cache built in the background. No network, no scan.
function Overlord.LeaderboardUI.OnGuildRowEnter(row)
    local entry = row and row._olGuildEntry
    if not entry or not GameTooltip then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local r, g, b = 1, 1, 1
    if row.name and row.name.GetTextColor then r, g, b = row.name:GetTextColor() end
    GameTooltip:AddLine("<" .. tostring(entry.guild or "") .. ">", r or 1, g or 1, b or 1)
    local lb = Overlord.Leaderboard
    local summary = lb and lb.GetGuildMembersSummary and lb:GetGuildMembersSummary(entry.guild)
    local total = tonumber(entry.kills) or 0
    if summary then
        GameTooltip:AddLine(string.format(L.LB_GUILD_TIP_SUMMARY or "%d ranked members, %d HK",
            summary.count, total), 0.8, 0.8, 0.8)
        local sync = Overlord.Sync
        for i = 1, #summary.names do
            local name = summary.names[i]
            local shown = (sync and sync.CanonicalForeverName and sync:CanonicalForeverName(name)) or name
            local class = lb.GetExportPlayerMeta and select(1, lb:GetExportPlayerMeta(name)) or nil
            local cr, cg, cb = GetClassColor(class)
            GameTooltip:AddDoubleLine(i .. ". " .. tostring(shown), tostring(summary.kills[i]),
                cr or 0.85, cg or 0.85, cb or 0.85, 1, 0.82, 0)
        end
        local more = summary.count - #summary.names
        if more > 0 then
            GameTooltip:AddLine(string.format(L.LB_GUILD_TIP_MORE or "+ %d more", more), 0.6, 0.6, 0.6)
        end
    else
        GameTooltip:AddLine(string.format(L.LB_GUILD_TIP_TOTAL or "%d HK", total), 0.8, 0.8, 0.8)
    end
    GuildRating.AddBreakdown(row._olGuildRating)
    local slain = Overlord.CityBosses and Overlord.CityBosses:GuildCount(entry.guild, entry.faction) or 0
    if slain > 0 then
        GameTooltip:AddLine(string.format(L.CITYBOSS_GUILD_TIP or "City leaders slain with this guild this week: %d", slain), 1, 0.82, 0)
    end
    GameTooltip:AddLine(L.LB_GUILD_TIP_CLICK or "Click: all its members", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

-- Hovering a keep or outpost row: the site, who holds it and who took it for them (the
-- capture is signed on the network), then the guilds that took it this week. Read from
-- the row entry, no scan.
function Overlord.LeaderboardUI.OnSiteRowEnter(row)
    local entry = row and row._olSiteEntry
    if not entry or not GameTooltip then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(entry.siteName or "", 1, 0.82, 0)
    if entry.currentlyHeld then
        local c = SitesWeek.RGB[entry.faction] or { 1, 1, 1 }
        GameTooltip:AddLine(string.format(L.LB_SITE_HELD_BY or "Held by %s", "<" .. tostring(entry.guild) .. ">"),
            c[1], c[2], c[3])
        local capturer = entry.capturer
        if type(capturer) == "string" and capturer ~= "" then
            local sync = Overlord.Sync
            local shown = (sync and sync.CanonicalForeverName and sync:CanonicalForeverName(capturer)) or capturer
            GameTooltip:AddLine(string.format(L.LB_OUTPOST_CAPTURED_BY or "Taken by %s", shown), 0.4, 1, 0.4)
        end
    else
        GameTooltip:AddLine(L.LB_SITE_FREE or "Unclaimed", 0.6, 0.6, 0.6)
    end
    local guilds = entry.guilds or SitesWeek.NONE
    if #guilds > 0 then
        GameTooltip:AddLine(L.LB_SITE_WEEK or "Captures this week", 1, 0.82, 0)
        for i = 1, math.min(#guilds, 8) do
            local g = guilds[i]
            local c = SitesWeek.RGB[g.faction] or { 1, 1, 1 }
            GameTooltip:AddDoubleLine(g.guild, tostring(g.captures), c[1], c[2], c[3], 1, 1, 1)
        end
    end
    GameTooltip:Show()
end

function Overlord.LeaderboardUI.OnSiteRowWheel(row, delta)
    local scroll = lbFrame and (row and row._olSiteEntry and row._olSiteEntry.keepSiteKey
        and lbFrame.scrollGuildKeep or lbFrame.scrollOutpost)
    local handler = scroll and scroll:GetScript("OnMouseWheel")
    if handler then handler(scroll, delta) end
end

function Overlord.LeaderboardUI.OnGuildRowWheel(_, delta)
    local scroll = lbFrame and lbFrame.scrollGuild
    local handler = scroll and scroll:GetScript("OnMouseWheel")
    if handler then handler(scroll, delta) end
end

-- La ligne capte la souris pour le survol : la molette reste au classement.
function Overlord.LeaderboardUI.OnKillRowWheel(_, delta)
    local scroll = lbFrame and lbFrame.scrollKills
    local handler = scroll and scroll:GetScript("OnMouseWheel")
    if handler then handler(scroll, delta) end
end

function Overlord.LeaderboardUI:CreateRow(parent, index, yOffset, P)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(LB_MAIN_W, KILL_ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, yOffset)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    local bgColor = (index % 2 == 0) and P.rowEven or P.rowOdd
    row.bg:SetColorTexture(bgColor[1], bgColor[2], bgColor[3], bgColor[4])
    ApplyRowDivider(row, P)

    local killCols = GetKillLayoutSegments()

    row.rank = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.rank:SetPoint("CENTER", row, "LEFT", killCols.rank.center, 0)
    row.rank:SetWidth(killCols.rank.width)
    row.rank:SetJustifyH("CENTER")

    row.raceIconHolder = CreateOfficialIconHolder(row, LB_ICON_SIZE, P)
    row.raceIconHolder:SetPoint("CENTER", row, "LEFT", killCols.race.center, 0)
    row.raceIcon = row.raceIconHolder.icon

    row.classIconHolder = CreateOfficialIconHolder(row, LB_ICON_SIZE, P)
    row.classIconHolder:SetPoint("CENTER", row, "LEFT", killCols.class.center, 0)
    row.classIcon = row.classIconHolder.icon

    row.glow = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.glow:SetAllPoints()
    row.glow:Hide()

    row.crest = row:CreateTexture(nil, "OVERLAY")
    row.crest:SetSize(19, 19)
    row.crest:SetPoint("LEFT", row, "LEFT", killCols.player.left + 4, 0)
    row.crest:Hide()

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("LEFT", row, "LEFT", killCols.player.left + 26, 0)
    row.name:SetPoint("RIGHT", row, "LEFT", killCols.player.right - 6, 0)
    row.name:SetJustifyH("CENTER")
    row.name:SetWordWrap(false)
    row.name:SetNonSpaceWrap(false)

    row.kills = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.kills:SetPoint("CENTER", row, "LEFT", killCols.kills.center, 0)
    row.kills:SetWidth(killCols.kills.width)
    row.kills:SetJustifyH("CENTER")

    row.kb = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.kb:SetPoint("CENTER", row, "LEFT", killCols.kb.center, 0)
    row.kb:SetWidth(killCols.kb.width)
    row.kb:SetJustifyH("CENTER")

    row:EnableMouse(true)
    row:SetScript("OnEnter", Overlord.LeaderboardUI.OnKillRowEnter)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", Overlord.LeaderboardUI.OnKillRowWheel)

    row:Hide()
    return row
end

-- Ligne du tableau des guildes (#, nom, membres, tués, cote).
function Overlord.LeaderboardUI:CreateGuildRow(parent, index, yOffset, P)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(LB_GUILD_KILLS_W, GUILD_ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, yOffset)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    local bgColor = (index % 2 == 0) and P.rowEven or P.rowOdd
    row.bg:SetColorTexture(bgColor[1], bgColor[2], bgColor[3], bgColor[4])
    ApplyRowDivider(row, P)

    row.glow = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.glow:SetAllPoints()
    row.glow:Hide()

    row.rank = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.rank:SetPoint("CENTER", row, "CENTER", LB_GUILD_COL_RANK, 0)
    row.rank:SetWidth(LB_GUILD_RANK_W)
    row.rank:SetJustifyH("CENTER")

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("CENTER", row, "CENTER", LB_GUILD_COL_NAME, 0)
    row.name:SetWidth(LB_GUILD_NAME_W)
    row.name:SetJustifyH("CENTER")
    row.name:SetWordWrap(false)

    row.members = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.members:SetPoint("CENTER", row, "CENTER", LB_GUILD_COL_MEMBERS, 0)
    row.members:SetWidth(LB_GUILD_MEMBERS_W)
    row.members:SetJustifyH("CENTER")

    row.kills = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.kills:SetPoint("CENTER", row, "CENTER", LB_GUILD_COL_KILLS, 0)
    row.kills:SetWidth(LB_GUILD_KILLS_TEXT_W)
    row.kills:SetJustifyH("CENTER")

    row.points = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.points:SetPoint("CENTER", row, "CENTER", GuildRating.COL_POINTS, 0)
    row.points:SetWidth(GuildRating.POINTS_W)
    row.points:SetJustifyH("CENTER")

    -- Surbrillance des listes Blizzard : au survol (la ligne se clique) et, plus douce,
    -- sur la guilde dont la fiche est ouverte.
    row.selected = row:CreateTexture(nil, "BACKGROUND", nil, 2)
    row.selected:SetAllPoints()
    row.selected:SetTexture(GuildRating.Sheet.HIGHLIGHT)
    row.selected:SetBlendMode("ADD")
    row.selected:SetAlpha(0.35)
    row.selected:Hide()
    row.hover = row:CreateTexture(nil, "BACKGROUND", nil, 3)
    row.hover:SetAllPoints()
    row.hover:SetTexture(GuildRating.Sheet.HIGHLIGHT)
    row.hover:SetBlendMode("ADD")
    row.hover:SetAlpha(0.6)
    row.hover:Hide()

    row:EnableMouse(true)
    row:SetScript("OnEnter", GuildRating.OnRowEnter)
    row:SetScript("OnLeave", GuildRating.OnRowLeave)
    row:SetScript("OnMouseUp", GuildRating.OnRowClick)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", Overlord.LeaderboardUI.OnGuildRowWheel)

    row:Hide()
    return row
end

function Overlord.LeaderboardUI:CreateGuildKeepRow(parent, index, yOffset, P)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(LB_GUILD_KEEP_W, GUILD_ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, yOffset)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    local bgColor = (index % 2 == 0) and P.rowEven or P.rowOdd
    row.bg:SetColorTexture(bgColor[1], bgColor[2], bgColor[3], bgColor[4])
    ApplyRowDivider(row, P)

    row.keepIcon = row:CreateTexture(nil, "ARTWORK")
    row.keepIcon:SetSize(GUILD_KEEP_ICON, GUILD_KEEP_ICON)
    row.keepIcon:SetPoint("LEFT", row, "LEFT", LB_GK_KEEP_LEFT, 0)
    row.keepIcon:Hide()

    row.keepName = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.keepName:SetPoint("LEFT", row.keepIcon, "RIGHT", 4, 0)
    row.keepName:SetWidth(LB_GK_KEEP_NAME_W)
    row.keepName:SetJustifyH("LEFT")
    row.keepName:SetWordWrap(false)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("CENTER", row, "CENTER", LB_GK_COL_GUILD, 0)
    row.name:SetWidth(LB_GK_GUILD_NAME_W)
    row.name:SetJustifyH("CENTER")
    row.name:SetWordWrap(false)

    row:EnableMouse(true)
    row:SetScript("OnEnter", Overlord.LeaderboardUI.OnSiteRowEnter)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", Overlord.LeaderboardUI.OnSiteRowWheel)

    row:Hide()
    return row
end

function Overlord.LeaderboardUI:CreateOutpostRow(parent, index, yOffset, P)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(LB_OUTPOST_W, GUILD_ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, yOffset)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    local bgColor = (index % 2 == 0) and P.rowEven or P.rowOdd
    row.bg:SetColorTexture(bgColor[1], bgColor[2], bgColor[3], bgColor[4])
    ApplyRowDivider(row, P)

    row.outpostIcon = row:CreateTexture(nil, "ARTWORK")
    row.outpostIcon:SetSize(GUILD_KEEP_ICON, GUILD_KEEP_ICON)
    row.outpostIcon:SetPoint("LEFT", row, "LEFT", LB_OP_OUTPOST_LEFT, 0)
    row.outpostIcon:Hide()

    row.outpostTextClip = CreateFrame("Frame", nil, row)
    row.outpostTextClip:SetPoint("TOP", row, "TOP", 0, 0)
    row.outpostTextClip:SetPoint("BOTTOM", row, "BOTTOM", 0, 0)
    row.outpostTextClip:SetPoint("LEFT", row.outpostIcon, "RIGHT", 4, 0)
    row.outpostTextClip:SetPoint("RIGHT", row, "LEFT", LB_OP_GUILD_COL_LEFT - 4, 0)
    row.outpostTextClip:SetClipsChildren(true)

    row.outpostName = row.outpostTextClip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.outpostName:SetPoint("LEFT", row.outpostTextClip, "LEFT", 0, 0)
    row.outpostName:SetPoint("RIGHT", row.outpostTextClip, "RIGHT", 0, 0)
    row.outpostName:SetJustifyH("LEFT")
    row.outpostName:SetWordWrap(false)
    row.outpostName:SetNonSpaceWrap(false)

    row.guildTextClip = CreateFrame("Frame", nil, row)
    row.guildTextClip:SetPoint("TOP", row, "TOP", 0, 0)
    row.guildTextClip:SetPoint("BOTTOM", row, "BOTTOM", 0, 0)
    row.guildTextClip:SetPoint("LEFT", row, "LEFT", LB_OP_GUILD_COL_LEFT, 0)
    row.guildTextClip:SetPoint("RIGHT", row, "LEFT", LB_OP_GUILD_COL_RIGHT, 0)
    row.guildTextClip:SetClipsChildren(true)

    row.name = row.guildTextClip:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("LEFT", row.guildTextClip, "LEFT", 0, 0)
    row.name:SetPoint("RIGHT", row.guildTextClip, "RIGHT", 0, 0)
    row.name:SetJustifyH("CENTER")
    row.name:SetWordWrap(false)
    row.name:SetNonSpaceWrap(false)

    row:EnableMouse(true)
    row:SetScript("OnEnter", Overlord.LeaderboardUI.OnSiteRowEnter)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", Overlord.LeaderboardUI.OnSiteRowWheel)

    row:Hide()
    return row
end

-- Ligne du tableau captures : style roster officiel (icone circulaire, nom a gauche)
function Overlord.LeaderboardUI:CreateCaptureRow(parent, index, yOffset, P, width)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, CAPTURE_ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, yOffset)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    local bgColor = (index % 2 == 0) and P.rowEven or P.rowOdd
    row.bg:SetColorTexture(bgColor[1], bgColor[2], bgColor[3], bgColor[4])
    ApplyRowDivider(row, P)

    local capCols = GetCaptureLayoutSegments(width)
    row.raceIconHolder = CreateOfficialIconHolder(row, LB_ICON_SIZE, P)
    row.raceIconHolder:SetPoint("CENTER", row, "LEFT", capCols.race.center, 0)
    row.raceIcon = row.raceIconHolder.icon

    row.classIconHolder = CreateOfficialIconHolder(row, LB_ICON_SIZE, P)
    row.classIconHolder:SetPoint("CENTER", row, "LEFT", capCols.class.center, 0)
    row.classIcon = row.classIconHolder.icon

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", capCols.name.left + 2, -2)
    row.name:SetPoint("TOPRIGHT", row, "TOPLEFT", capCols.name.right - 2, -2)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.name:SetNonSpaceWrap(false)

    row.locale = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.locale:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, 0)
    row.locale:SetPoint("TOPRIGHT", row.name, "BOTTOMRIGHT", 0, 0)
    row.locale:SetJustifyH("LEFT")
    row.locale:SetWordWrap(false)
    row.locale:SetNonSpaceWrap(false)
    row.locale:SetTextColor(P.muted[1], P.muted[2], P.muted[3])

    row.count = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.count:SetPoint("CENTER", row, "LEFT", capCols.count.center, 0)
    row.count:SetWidth(capCols.count.width)
    row.count:SetJustifyH("CENTER")

    row:Hide()
    return row
end

local function GetVirtualRowWindow(scroll, rowHeight, totalCount, maxCount)
    local total = math.max(0, math.floor(tonumber(totalCount) or 0))
    if maxCount then total = math.min(total, maxCount) end
    if total == 0 then return 1, 0, 0 end
    local viewportHeight = math.max(rowHeight, (scroll and scroll:GetHeight()) or rowHeight)
    local poolSize = math.min(total,
        math.max(1, math.ceil(viewportHeight / rowHeight) + VIRTUAL_ROW_OVERSCAN))
    local offset = math.max(0, (scroll and scroll:GetVerticalScroll()) or 0)
    local first = math.min(total, math.floor(offset / rowHeight) + 1)
    return first, poolSize, total
end

local function BeginVirtualRender(scroll, first, poolSize, total, force)
    if not scroll then return false end
    if not force and scroll._lbVirtualFirst == first
        and scroll._lbVirtualPoolSize == poolSize
        and scroll._lbVirtualTotal == total then
        return false
    end
    scroll._lbVirtualFirst = first
    scroll._lbVirtualPoolSize = poolSize
    scroll._lbVirtualTotal = total
    return true
end

-- Met a jour la fenetre virtuelle sans court-circuiter le paint (les paintKeys
-- gerent deja les Set* inchanges quand les donnees n'ont pas bouge).
local function SyncVirtualRenderWindow(scroll, first, poolSize, total, force)
    BeginVirtualRender(scroll, first, poolSize, total, force)
    -- Any pass voids this list's record of inputs: only LbPerf.PaintList, which records
    -- them, marks it valid again after its own pass (any other pass forces the next one).
    if scroll then scroll._lbInputsValid = nil end
end

-- Returns true when the row moved to another data index (re-anchored, paint key reset).
local function PrepareVirtualRow(row, dataIndex, rowHeight, P)
    if not row or row._lbDataIndex == dataIndex then return false end
    row._lbDataIndex = dataIndex
    row._lbPaintKey = nil
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", row:GetParent(), "TOPLEFT", 0, -(dataIndex - 1) * rowHeight)
    if row.bg then
        local bgColor = (dataIndex % 2 == 0) and P.rowEven or P.rowOdd
        row.bg:SetColorTexture(bgColor[1], bgColor[2], bgColor[3], bgColor[4])
    end
    return true
end

-- Ring mapping (panels-4): a data index always lands on the same pooled row while the
-- pool size holds, so a scroll step re-anchors and repaints only the rows that entered
-- the window; the others keep their place and their paint key. Positions, stripes and
-- texts are those of the data index, whichever frame carries it.
function LbPerf.RingRow(pool, dataIndex, poolSize)
    return pool[(dataIndex - 1) % poolSize + 1]
end

function LbPerf.Owns(row)
    return GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(row) or false
end

-- A row holding the tooltip was recycled to another place, so it left the cursor: the
-- tooltip goes to the row now under the cursor (what a fixed slot showed after the same
-- scroll), or closes if none is.
function LbPerf.FollowTooltip(pool, poolSize, onEnter)
    for i = 1, poolSize do
        local row = pool[i]
        if row and row:IsShown() and row.IsMouseOver and row:IsMouseOver() then
            onEnter(row)
            return
        end
    end
    if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
end

-- "Nothing changed" test for one list (panels-7, see LbPerf.PaintList): same window
-- (scroll offset, viewport height, row count), same tables and values behind its paint
-- keys and tooltips as its last recorded pass, and no other pass since. Values are
-- compared one by one, no key string is built.
function LbPerf.SameInputs(scroll, rowHeight, count, ...)
    if not scroll then return false end
    local first, poolSize, total = GetVirtualRowWindow(scroll, rowHeight, count)
    local saved = scroll._lbInputs
    if not saved then
        saved = {}
        scroll._lbInputs = saved
    end
    local n = select("#", ...)
    local same = scroll._lbInputsValid == true and saved.n == n
        and saved[1] == first and saved[2] == poolSize and saved[3] == total
    saved[1], saved[2], saved[3], saved.n = first, poolSize, total, n
    for i = 1, n do
        local value = (select(i, ...))
        if saved[i + 3] ~= value then
            same = false
            saved[i + 3] = value
        end
    end
    return same
end

local function HideUnusedVirtualRows(pool, used)
    for i = used + 1, #pool do
        local row = pool[i]
        if row then
            row._lbPaintKey = nil
            row:Hide()
        end
    end
end

RenderKillRows = function(force, scrollOnly)
    if not lbFrame or not lbFrame._lbView then return end
    local view = lbFrame._lbView
    -- (Sorted by honorable kills, or by killing blows: PlayerSort.)
    local sortedKills, sortedRanks = PlayerSort.List(view)
    local kbByName = view.kbByName or {}
    local first, poolSize, total = GetVirtualRowWindow(
        lbFrame.scrollKills, KILL_ROW_HEIGHT, #sortedKills)
    Overlord.LeaderboardUI:EnsureKillRows(poolSize)
    SyncVirtualRenderWindow(lbFrame.scrollKills, first, poolSize, total, force)

    local P = GetPalette()
    local metaCache = view.meta or {}
    local localeCache = view.locale or {}
    local sync = Overlord.Sync
    local myName = sync and sync.GetPlayerFullName and sync:GetPlayerFullName()
    myName = myName and sync.CanonicalForeverName and sync:CanonicalForeverName(myName) or myName
    local ownerMoved = false
    for slot = 1, poolSize do
        local dataIndex = first + slot - 1
        local row = LbPerf.RingRow(rows, dataIndex, poolSize)
        local entry = dataIndex <= total and sortedKills[dataIndex] or nil
        if row and entry then
            local moved = PrepareVirtualRow(row, dataIndex, KILL_ROW_HEIGHT, P)
            if moved and LbPerf.Owns(row) then ownerMoved = true end
            local rank = sortedRanks and sortedRanks[dataIndex] or dataIndex
            local kb = kbByName[entry.name] or 0
            -- 2.6.0: a scroll step changes no data: a row that kept its data index (ring mapping)
            -- and shows the same entry keeps what the last pass painted. Data passes (PaintView)
            -- still paint every row (rank badges, skulls).
            local kept = scrollOnly == true and not moved and row._lbPaintKey ~= nil
                and row._lbShownEntry == entry and row._lbShownKills == entry.kills
                and row._lbShownRank == rank and row._lbShownKb == kb
            if not kept then
                local class, faction, raceFile, raceSex = CachedMeta(metaCache, entry.name)
                local nameStr = (type(entry.name) == "string") and entry.name or tostring(entry.name or "")
                local shortName = (Overlord.Sync and Overlord.Sync.CanonicalForeverName
                    and Overlord.Sync:CanonicalForeverName(nameStr)) or nameStr
                local locTag = localeCache[entry.name]
                if locTag and locTag ~= "" then shortName = shortName .. " (" .. locTag .. ")" end
                -- Lignes virtuelles reutilisees au defilement : le survol suit le joueur affiche.
                if row._olPlayerName ~= entry.name then
                    row._olPlayerName, row._olDisplayName = entry.name, shortName
                    -- Same place, new player (a refresh): the open tooltip follows him.
                    if not moved and LbPerf.Owns(row) then
                        Overlord.LeaderboardUI.OnKillRowEnter(row)
                    end
                else
                    row._olDisplayName = shortName
                end
                local isOwn = myName ~= nil and shortName:sub(1, #myName) == myName
                    and (#shortName == #myName or shortName:sub(#myName + 1, #myName + 2) == " (")
                -- Némésis : tete de mort devant les cinq meilleurs ennemis (Nemesis.lua).
                local wanted = Overlord.MostWanted and Overlord.MostWanted.IsWanted
                    and Overlord.MostWanted:IsWanted(entry.name) ~= nil
                -- Overlord rank badge (11 to 15) left of the name, once proven (RankProof).
                local proof = Overlord.RankProof
                local okBadge, badgeRank = false, 0
                if proof and proof.GetBadgeRank then okBadge, badgeRank = pcall(proof.GetBadgeRank, proof, entry.name) end
                badgeRank = okBadge and tonumber(badgeRank) or 0
                local paintKey = rank .. "|" .. tostring(entry.kills) .. "|" .. tostring(class) .. "|"
                    .. tostring(faction) .. "|" .. tostring(raceFile) .. "|" .. tostring(raceSex) .. "|"
                    .. shortName .. (isOwn and "|me" or "") .. (wanted and "|w" or "") .. "|" .. badgeRank
                    .. "|" .. kb
                if row._lbPaintKey ~= paintKey then
                    row._lbPaintKey = paintKey
                    local medalColor = MEDAL_COLORS[rank]
                    if row.crest then
                        local crest = LB_CREST[faction]
                        if crest then row.crest:SetTexture(crest) end
                        row.crest:SetShown(crest ~= nil)
                    end
                    ApplyLbRowGlow(row, rank, isOwn)
                    row.rank:SetText(rank)
                    SetSecondaryTextColor(row.rank, P, medalColor)
                    if raceFile and raceFile ~= "" then
                        local raceIconShown = SetRaceIcon(row.raceIcon, raceFile, raceSex)
                        if row.raceIconHolder then row.raceIconHolder:SetShown(raceIconShown) end
                    elseif row.raceIconHolder then
                        row.raceIcon:Hide()
                        row.raceIconHolder:Hide()
                    end
                    SetClassIcon(row.classIcon, class)
                    if row.classIconHolder then row.classIconHolder:Show() end
                    local cr, cg, cb = GetClassColor(class)
                    local shown = shortName
                    local badgeIcon = badgeRank > 0 and Overlord.Ranks and Overlord.Ranks.GetRankIcon
                        and Overlord.Ranks:GetRankIcon(badgeRank)
                    if badgeIcon then shown = "|T" .. badgeIcon .. ":14:14|t " .. shown end
                    row.name:SetText(wanted
                        and (Overlord.MostWanted.SkullMarkup(12) .. " " .. shown)
                        or shown)
                    if cr and cg and cb then
                        row.name:SetTextColor(cr, cg, cb)
                    else
                        row.name:SetTextColor(P.gray[1], P.gray[2], P.gray[3])
                    end
                    row.kills:SetText(entry.kills)
                    SetSecondaryTextColor(row.kills, P, medalColor)
                    row.kb:SetText(kb)
                    SetSecondaryTextColor(row.kb, P, medalColor)
                end
                row._lbShownEntry, row._lbShownKills, row._lbShownRank, row._lbShownKb =
                    entry, entry.kills, rank, kb
            end
            row:Show()
        elseif row then
            row._lbPaintKey = nil
            row:Hide()
        end
    end
    HideUnusedVirtualRows(rows, poolSize)
    if ownerMoved then LbPerf.FollowTooltip(rows, poolSize, Overlord.LeaderboardUI.OnKillRowEnter) end
end

RenderGuildRows = function(force)
    if not lbFrame or not lbFrame._lbView then return end
    local list, ranks, byRating = GuildRating.List(lbFrame._lbView)
    local first, poolSize, total = GetVirtualRowWindow(
        lbFrame.scrollGuild, GUILD_ROW_HEIGHT, #list)
    Overlord.LeaderboardUI:EnsureGuildRows(poolSize)
    SyncVirtualRenderWindow(lbFrame.scrollGuild, first, poolSize, total, force)
    local P = GetPalette()
    local myGuild = Overlord.Outpost and Overlord.Outpost.GetLocalPlayerGuild
        and Overlord.Outpost:GetLocalPlayerGuild() or ""
    local lbMembers = Overlord.Leaderboard
    local killMedals, ratingMedals = GuildRating.Medals()
    local openGuild = GuildRating.OpenGuild()
    local ownerMoved = false
    for slot = 1, poolSize do
        local dataIndex = first + slot - 1
        local row = LbPerf.RingRow(guildRows, dataIndex, poolSize)
        local entry = dataIndex <= total and list[dataIndex] or nil
        if row and entry then
            local moved = PrepareVirtualRow(row, dataIndex, GUILD_ROW_HEIGHT, P)
            if moved and LbPerf.Owns(row) then ownerMoved = true end
            -- Triee par cote, la ligne porte deja sa cote ; triee par VH, elle se lit
            -- dans le cache d'affichage (rien tant qu'il n'est pas construit).
            local rating = byRating and entry
                or (lbMembers and lbMembers.GetGuildRating and lbMembers:GetGuildRating(entry.guild)) or nil
            -- Reused virtual rows: the tooltip follows the guild shown.
            if row._olGuildEntry ~= entry or row._olGuildRating ~= rating then
                row._olGuildEntry, row._olGuildRating = entry, rating
                if not moved and LbPerf.Owns(row) then
                    Overlord.LeaderboardUI.OnGuildRowEnter(row)
                end
            end
            GuildRating.MarkRow(row, openGuild)
            local rank = ranks and ranks[dataIndex] or dataIndex
            local isOwn = myGuild ~= "" and entry.guild == myGuild
            local membersSummary = lbMembers and lbMembers.GetGuildMembersSummary
                and lbMembers:GetGuildMembersSummary(entry.guild)
            local memberCount = membersSummary and tonumber(membersSummary.count) or nil
            local points = rating and math.floor(tonumber(rating.points) or 0) or nil
            local killPlace, ratingPlace = killMedals[entry.guild], ratingMedals[entry.guild]
            local paintKey = rank .. "|" .. tostring(entry.guild or "") .. "|"
                .. tostring(entry.kills or 0) .. "|" .. tostring(entry.faction or "")
                .. "|" .. tostring(memberCount or "") .. "|" .. tostring(points or "")
                .. "|" .. (killPlace or 0) .. (ratingPlace or 0) .. (isOwn and "|me" or "")
            if row._lbPaintKey ~= paintKey then
                row._lbPaintKey = paintKey
                local medalColor = MEDAL_COLORS[rank]
                ApplyLbRowGlow(row, rank, isOwn)
                row.rank:SetText(rank)
                SetSecondaryTextColor(row.rank, P, medalColor)
                row.name:SetText(entry.guild or "")
                if entry.faction == "Horde" then
                    row.name:SetTextColor(1.0, 0.40, 0.27)
                elseif entry.faction == "Alliance" then
                    row.name:SetTextColor(0.427, 0.702, 0.949)
                else
                    row.name:SetTextColor(P.white[1], P.white[2], P.white[3])
                end
                -- Or, argent, bronze : sur les VH des trois premieres guildes aux VH et
                -- sur la cote des trois premieres a la cote, quel que soit le tri affiche.
                local guildKills = tonumber(entry.kills) or 0
                row.kills:SetText(guildKills >= 1000000
                    and string.format("%.1fM", guildKills / 1000000) or guildKills)
                SetSecondaryTextColor(row.kills, P, MEDAL_COLORS[killPlace or 0])
                if row.points then
                    row.points:SetText(not points and "-" or (points >= 1000000
                        and string.format("%.1fM", points / 1000000) or points))
                    SetSecondaryTextColor(row.points, P, MEDAL_COLORS[ratingPlace or 0])
                end
                if row.members then
                    row.members:SetText(memberCount and tostring(memberCount) or "-")
                    row.members:SetTextColor(0.8, 0.8, 0.8)
                end
            end
            row:Show()
        elseif row then
            row._lbPaintKey = nil
            row:Hide()
        end
    end
    HideUnusedVirtualRows(guildRows, poolSize)
    if ownerMoved then LbPerf.FollowTooltip(guildRows, poolSize, Overlord.LeaderboardUI.OnGuildRowEnter) end
end

RenderGuildKeepRows = function(force)
    if not lbFrame or not lbFrame._lbView then return end
    local list = SitesWeek.ListFor(lbFrame._lbView, "sortedGuildKeeps", true)
    local first, poolSize, total = GetVirtualRowWindow(
        lbFrame.scrollGuildKeep, GUILD_ROW_HEIGHT, #list)
    Overlord.LeaderboardUI:EnsureGuildKeepRows(poolSize)
    SyncVirtualRenderWindow(lbFrame.scrollGuildKeep, first, poolSize, total, force)
    local P = GetPalette()
    local ownerMoved = false
    for slot = 1, poolSize do
        local dataIndex = first + slot - 1
        local row = LbPerf.RingRow(guildKeepRows, dataIndex, poolSize)
        local entry = dataIndex <= total and list[dataIndex] or nil
        if row and entry then
            local moved = PrepareVirtualRow(row, dataIndex, GUILD_ROW_HEIGHT, P)
            if moved and LbPerf.Owns(row) then ownerMoved = true end
            -- Reused virtual rows: the tooltip follows the site shown.
            if row._olSiteEntry ~= entry then
                row._olSiteEntry = entry
                if not moved and LbPerf.Owns(row) then
                    Overlord.LeaderboardUI.OnSiteRowEnter(row)
                end
            end
            if row._lbPaintKey ~= entry.sig then
                row._lbPaintKey = entry.sig
                SitesWeek.PaintSiteRow(row, entry, row.keepIcon, row.keepName, LB_GK_KEEP_NAME_W, P)
            end
            row:Show()
        elseif row then
            row._lbPaintKey = nil
            row:Hide()
        end
    end
    HideUnusedVirtualRows(guildKeepRows, poolSize)
    if ownerMoved then LbPerf.FollowTooltip(guildKeepRows, poolSize, Overlord.LeaderboardUI.OnSiteRowEnter) end
end

RenderOutpostRows = function(force)
    if not lbFrame or not lbFrame._lbView then return end
    local list = SitesWeek.ListFor(lbFrame._lbView, "sortedOutposts", false)
    local first, poolSize, total = GetVirtualRowWindow(
        lbFrame.scrollOutpost, GUILD_ROW_HEIGHT, #list)
    Overlord.LeaderboardUI:EnsureOutpostRows(poolSize)
    SyncVirtualRenderWindow(lbFrame.scrollOutpost, first, poolSize, total, force)
    local P = GetPalette()
    local ownerMoved = false
    for slot = 1, poolSize do
        local dataIndex = first + slot - 1
        local row = LbPerf.RingRow(outpostRows, dataIndex, poolSize)
        local entry = dataIndex <= total and list[dataIndex] or nil
        if row and entry then
            local moved = PrepareVirtualRow(row, dataIndex, GUILD_ROW_HEIGHT, P)
            if moved and LbPerf.Owns(row) then ownerMoved = true end
            -- Reused virtual rows: the tooltip follows the site shown.
            if row._olSiteEntry ~= entry then
                row._olSiteEntry = entry
                if not moved and LbPerf.Owns(row) then
                    Overlord.LeaderboardUI.OnSiteRowEnter(row)
                end
            end
            if row._lbPaintKey ~= entry.sig then
                row._lbPaintKey = entry.sig
                SitesWeek.PaintSiteRow(row, entry, row.outpostIcon, row.outpostName,
                    LB_OP_OUTPOST_NAME_MAX_W, P)
            end
            row:Show()
        elseif row then
            row._lbPaintKey = nil
            row:Hide()
        end
    end
    HideUnusedVirtualRows(outpostRows, poolSize)
    if ownerMoved then LbPerf.FollowTooltip(outpostRows, poolSize, Overlord.LeaderboardUI.OnSiteRowEnter) end
end

-- Cote des guildes : nombre avec separateurs, detail au survol, tri du tableau.
function GuildRating.Number(value)
    value = math.floor(tonumber(value) or 0)
    if BreakUpLargeNumbers then
        local ok, text = pcall(BreakUpLargeNumbers, value)
        if ok and text then return text end
    end
    return tostring(value)
end

-- Survol d'une guilde : d'ou viennent ses points (lu sur la ligne, aucun calcul).
function GuildRating.AddBreakdown(rating)
    if type(rating) ~= "table" or not GameTooltip then return end
    local worth = Overlord.Leaderboard.GUILD_RATING_POINTS or {}
    GameTooltip:AddLine(string.format(L.LB_RATING_ROW_POINTS or "%s points",
        GuildRating.Number(rating.points)), 1, 0.82, 0)
    GameTooltip:AddDoubleLine(L.LB_RATING_ROW_KILLS or "Honorable kills",
        GuildRating.Number(rating.kills), 0.8, 0.8, 0.8, 1, 1, 1)
    -- One line per kind of capture the guild made this week.
    for _, kind in ipairs({
        { rating.zones, worth.zone, L.LB_RATING_ROW_ZONES or "Front points (%d x %d)" },
        { rating.outposts, worth.outpost, L.LB_RATING_ROW_OUTPOSTS or "Outposts (%d x %d)" },
        { rating.keeps, worth.keep, L.LB_RATING_ROW_KEEPS or "Keeps (%d x %d)" },
    }) do
        local count, per = math.floor(tonumber(kind[1]) or 0), tonumber(kind[2]) or 0
        if count > 0 then
            GameTooltip:AddDoubleLine(string.format(kind[3], count, per),
                GuildRating.Number(count * per), 0.8, 0.8, 0.8, 1, 1, 1)
        end
    end
end

-- Places de medaille des guildes : les trois premieres aux VH et les trois premieres a
-- la cote, lues sur les listes completes (pas sur le resultat d'une recherche). Refait
-- seulement quand une des deux listes change.
function GuildRating.Medals()
    local source = lbFrame._lbSource or lbFrame._lbView or {}
    local cache = GuildRating.medals
    if not cache or cache.kills ~= source.sortedGuilds or cache.rating ~= source.sortedGuildRating then
        cache = { kills = source.sortedGuilds, rating = source.sortedGuildRating, byKills = {}, byRating = {} }
        for place = 1, 3 do
            local byKills = cache.kills and cache.kills[place]
            if byKills and byKills.guild then cache.byKills[byKills.guild] = place end
            local byRating = cache.rating and cache.rating[place]
            if byRating and byRating.guild then cache.byRating[byRating.guild] = place end
        end
        GuildRating.medals = cache
    end
    return cache.byKills, cache.byRating
end

-- Tri du tableau des guildes : "kills" (defaut) ou "rating", garde d'une session a
-- l'autre dans la configuration.
function GuildRating.Sort()
    local mode = lbFrame and lbFrame.guildSort
    if not mode then
        mode = OverlordDB and type(OverlordDB.config) == "table" and OverlordDB.config.leaderboardGuildSort
        if mode ~= "rating" then mode = "kills" end
        if lbFrame then lbFrame.guildSort = mode end
    end
    return mode
end

-- Liste affichee, rangs d'origine sous une recherche, et vrai si les lignes sont celles
-- de la cote. Sans cote encore (apercu enregistre par une version qui n'en avait pas),
-- le tableau montre les guildes par VH plutot qu'une liste vide.
function GuildRating.List(view)
    local rating, guilds = view.sortedGuildRating or {}, view.sortedGuilds or {}
    if GuildRating.Sort() == "kills" or (#rating == 0 and #guilds > 0) then
        return guilds, view.ranks and view.ranks.sortedGuilds, false
    end
    return rating, view.ranks and view.ranks.sortedGuildRating, true
end

function GuildRating.SetSort(mode)
    if not lbFrame or (mode ~= "kills" and mode ~= "rating") or GuildRating.Sort() == mode then return end
    lbFrame.guildSort = mode
    if OverlordDB and type(OverlordDB.config) == "table" then
        OverlordDB.config.leaderboardGuildSort = mode
    end
    if lbFrame.scrollGuild then lbFrame.scrollGuild:SetVerticalScroll(0) end
    Overlord.LeaderboardUI:PaintView()
end

-- La fleche suit la colonne qui trie (rien si elle y est deja).
function GuildRating.RefreshSortHeaders()
    local headers, mode = lbFrame and lbFrame.guildSortHeaders, GuildRating.Sort()
    if not headers or lbFrame._guildSortShown == mode then return end
    lbFrame._guildSortShown = mode
    for key, header in pairs(headers) do header.arrow:SetShown(key == mode) end
end

-- En-tete cliquable d'une colonne qui trie (VH ou cote).
function GuildRating.CreateSortHeader(band, mode, x, width, text, P)
    local header = CreateFrame("Button", nil, band)
    header:SetSize(width, LB_HEADER_H)
    header:SetPoint("CENTER", band, "CENTER", x, 0)
    header.label = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    header.label:SetPoint("CENTER", header, "CENTER", 0, 0)
    header.label:SetText(text or "")
    header.label:SetTextColor(P.accent[1], P.accent[2], P.accent[3])
    -- Fleche de tri des listes Blizzard (liste /who, hotel des ventes).
    header.arrow = header:CreateTexture(nil, "OVERLAY")
    header.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    header.arrow:SetTexCoord(0, 0.5625, 0, 1)
    header.arrow:SetSize(9, 8)
    header.arrow:SetPoint("LEFT", header.label, "RIGHT", 1, -1)
    header.arrow:SetVertexColor(P.accent[1], P.accent[2], P.accent[3])
    header.arrow:Hide()
    header:SetScript("OnClick", function() GuildRating.SetSort(mode) end)
    header:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if mode == "rating" then
            local worth = Overlord.Leaderboard.GUILD_RATING_POINTS or {}
            GameTooltip:AddLine(L.LB_RATING_TIP_TITLE or "Guild rating", 1, 0.82, 0)
            GameTooltip:AddLine(string.format(L.LB_RATING_TIP_BODY
                or "1 point per honorable kill, %d per front point, %d per outpost, %d per keep.",
                worth.zone or 0, worth.outpost or 0, worth.keep or 0), 1, 1, 1, true)
        else
            GameTooltip:AddLine(L.LB_RATING_ROW_KILLS or "Honorable kills", 1, 0.82, 0)
        end
        GameTooltip:AddLine(L.LB_SORT_HINT or "Click to sort by this column.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    header:SetScript("OnLeave", GameTooltip_Hide)
    return header
end

-- 2.5.2: the player table sorts by honorable kills ("kills", the default) or by killing blows
-- ("kb", KillingBlows: those with at least one), kept from one session to the next like the
-- guild table's sort. The guild table and the guild rating never read killing blows.
function PlayerSort.Mode()
    local mode = lbFrame and lbFrame.playerSort
    if not mode then
        mode = OverlordDB and type(OverlordDB.config) == "table" and OverlordDB.config.leaderboardPlayerSort
        if mode ~= "kb" then mode = "kills" end
        if lbFrame then lbFrame.playerSort = mode end
    end
    return mode
end

-- Rows shown, their own ranks under a search, and true when they are sorted by killing blows.
-- (Until the first build of this session has made the killing blows order, the saved login
-- preview holding none, the honorable kills order is shown rather than an empty list.)
function PlayerSort.List(view)
    if PlayerSort.Mode() == "kb" and view.kbBuilt == true then
        return view.sortedKB or {}, view.ranks and view.ranks.sortedKB, true
    end
    return view.sortedKills or {}, view.ranks and view.ranks.sortedKills, false
end

function PlayerSort.SetMode(mode)
    if not lbFrame or (mode ~= "kills" and mode ~= "kb") or PlayerSort.Mode() == mode then return end
    lbFrame.playerSort = mode
    if OverlordDB and type(OverlordDB.config) == "table" then
        OverlordDB.config.leaderboardPlayerSort = mode
    end
    if lbFrame.scrollKills then lbFrame.scrollKills:SetVerticalScroll(0) end
    Overlord.LeaderboardUI:PaintView()
end

-- (The arrow follows the order shown: on honorable kills while the killing blows order of
-- this session is not built yet, PlayerSort.List.)
function PlayerSort.RefreshHeaders(view)
    local headers = lbFrame and lbFrame.playerSortHeaders
    if not headers then return end
    local mode = PlayerSort.Mode()
    if mode == "kb" and not (view and view.kbBuilt == true) then mode = "kills" end
    if lbFrame._playerSortShown == mode then return end
    lbFrame._playerSortShown = mode
    for key, header in pairs(headers) do header.arrow:SetShown(key == mode) end
end

-- Clickable header of the player table (HK or KB), drawn like the guild table's.
function PlayerSort.CreateHeader(band, mode, center, width, text, P)
    local header = CreateFrame("Button", nil, band)
    header:SetSize(width, LB_HEADER_H)
    header:SetPoint("CENTER", band, "LEFT", center, 0)
    header.label = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    header.label:SetPoint("CENTER", header, "CENTER", 0, 0)
    header.label:SetText(text or "")
    header.label:SetTextColor(P.accent[1], P.accent[2], P.accent[3])
    header.arrow = header:CreateTexture(nil, "OVERLAY")
    header.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    header.arrow:SetTexCoord(0, 0.5625, 0, 1)
    header.arrow:SetSize(9, 8)
    header.arrow:SetPoint("LEFT", header.label, "RIGHT", 1, -1)
    header.arrow:SetVertexColor(P.accent[1], P.accent[2], P.accent[3])
    header.arrow:Hide()
    header:SetScript("OnClick", function() PlayerSort.SetMode(mode) end)
    header:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if mode == "kb" then
            GameTooltip:AddLine(L.LB_KB_TIP_TITLE or "Killing blows", 1, 0.82, 0)
            GameTooltip:AddLine(L.LB_KB_TIP_BODY
                or "The last hit on an enemy player that earned an honorable kill, this week.",
                1, 1, 1, true)
        else
            GameTooltip:AddLine(L.LB_RATING_ROW_KILLS or "Honorable kills", 1, 0.82, 0)
        end
        GameTooltip:AddLine(L.LB_SORT_HINT or "Click to sort by this column.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    header:SetScript("OnLeave", GameTooltip_Hide)
    return header
end

-- Fenetre d'une guilde : un clic sur une ligne du tableau des guildes liste tous ses
-- membres classes (le classement n'en montre aucun ensemble, l'infobulle s'arrete a dix),
-- dans un panneau pose a cote du tableau, sur la colonne des fortins, memes haut et bas.
-- Rien n'est demande au reseau : la liste est lue une fois a l'ouverture
-- (Leaderboard:GetGuildMembers, un parcours de l'index des VH) ; un dessin ne touche que
-- les lignes visibles (une vingtaine de cadres crees une fois), la molette deplace un indice.
GuildRating.Sheet = {
    ROW_H = 20,
    HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight",
}

-- Colonnes des membres, depuis la droite de la ligne : VH puis captures.
function GuildRating.SheetColumn(parent, rightOffset, width)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("RIGHT", parent, "RIGHT", rightOffset, 0)
    fs:SetWidth(width)
    fs:SetJustifyH("RIGHT")
    return fs
end

function GuildRating.SheetSortHeader(f, head, key, rightOffset, text, P)
    local header = CreateFrame("Button", nil, head)
    header:SetSize(56, GuildRating.Sheet.ROW_H)
    header:SetPoint("RIGHT", head, "RIGHT", rightOffset, 0)
    header.label = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    header.label:SetPoint("RIGHT", header, "RIGHT", 0, 0)
    header.label:SetText(text or "")
    header.label:SetTextColor(P.accent[1], P.accent[2], P.accent[3])
    header.arrow = header:CreateTexture(nil, "OVERLAY")
    header.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    header.arrow:SetTexCoord(0, 0.5625, 0, 1)
    header.arrow:SetSize(9, 8)
    header.arrow:SetPoint("RIGHT", header.label, "LEFT", -1, -1)
    header.arrow:SetVertexColor(P.accent[1], P.accent[2], P.accent[3])
    header.arrow:Hide()
    header:SetScript("OnClick", function()
        if f.sort == key then return end
        f.sort = key
        GuildRating.SortMembers(f)
        f.scroll = 0
        GuildRating.PaintMembers()
    end)
    header:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.LB_SORT_HINT or "Click to sort by this column.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    header:SetScript("OnLeave", GameTooltip_Hide)
    f.sortHeaders[key] = header
    return header
end

function GuildRating.MembersFrame()
    if not lbFrame or not lbFrame.guildBlock then return nil end
    local f = lbFrame.guildMembersFrame
    if f then return f end
    local K, UI, P = GuildRating.Sheet, Overlord.UI or {}, GetPalette()
    f = CreateFrame("Frame", nil, lbFrame, "BackdropTemplate")
    f:SetPoint("TOPLEFT", lbFrame.guildBlock, "TOPRIGHT", LB_COL_GAP, 0)
    f:SetPoint("BOTTOMLEFT", lbFrame.guildBlock, "BOTTOMRIGHT", LB_COL_GAP, 0)
    f:SetWidth(LB_GUILD_KEEP_W)
    -- Au-dessus du voile d'illustration (+15) et du cadre en bois (+20) du classement.
    f:SetFrameLevel(lbFrame:GetFrameLevel() + 30)
    if UI.ApplyWoodDialogBackdrop then UI.ApplyWoodDialogBackdrop(f) end
    if UI.AttachOpenFade then UI.AttachOpenFade(f) end
    f:EnableMouse(true)
    f:Hide()
    f.sort, f.sortHeaders, f.rows = "kills", {}, {}
    lbFrame.guildMembersFrame = f
    -- Fermer le classement ferme la fenetre : rouvert, il ne la remontre pas, perimee.
    lbFrame:HookScript("OnHide", function() f:Hide() end)
    f:SetScript("OnHide", function() GuildRating.MarkOpenGuild() end)

    local close = UI.CreateWC3CloseButton and UI.CreateWC3CloseButton(f, function() GuildRating.HideMembers() end)
        or CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(24, 24)
    f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -16)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("LEFT", f.icon, "RIGHT", 8, 0)
    f.title:SetPoint("RIGHT", f, "RIGHT", -36, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.summary:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -50)
    f.summary:SetPoint("TOPRIGHT", f, "TOPRIGHT", -80, -50)
    f.summary:SetJustifyH("LEFT")
    f.summary:SetWordWrap(false)

    -- Les membres, avec leur en-tete (#, joueur, captures, VH ; les deux derniers trient).
    local list = UI.CreateWC3SubPanel and UI.CreateWC3SubPanel(f, LB_GUILD_KEEP_W - 36, 100)
        or CreateFrame("Frame", nil, f)
    list:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -66)
    list:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 18)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        f.scroll = (f.scroll or 0) - delta * 3
        GuildRating.PaintMembers()
    end)
    f.list = list
    local head = CreateFrame("Frame", nil, list)
    head:SetHeight(K.ROW_H)
    head:SetPoint("TOPLEFT", list, "TOPLEFT", 6, -5)
    head:SetPoint("TOPRIGHT", list, "TOPRIGHT", -6, -5)
    local hRank = head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hRank:SetPoint("LEFT", head, "LEFT", 0, 0)
    hRank:SetWidth(30)
    hRank:SetJustifyH("CENTER")
    hRank:SetText("#")
    ApplyOfficialHeaderColor(hRank, P)
    local hName = head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hName:SetPoint("LEFT", head, "LEFT", 48, 0)
    hName:SetText(L.LB_COL_PLAYER or "Player")
    ApplyOfficialHeaderColor(hName, P)
    GuildRating.SheetSortHeader(f, head, "captures", -56, L.LB_COL_CAPTURES or "Captures", P)
    GuildRating.SheetSortHeader(f, head, "kills", -4, L.LB_COL_KILLS or "HK", P)

    f.countText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.countText:SetPoint("BOTTOMRIGHT", list, "TOPRIGHT", -4, 3)
    return f
end

function GuildRating.MemberRow(f, i)
    local row = f.rows[i]
    if row then return row end
    local P, h = GetPalette(), GuildRating.Sheet.ROW_H
    row = CreateFrame("Frame", nil, f.list)
    row:SetHeight(h)
    row:SetPoint("TOPLEFT", f.list, "TOPLEFT", 6, -5 - i * h)
    row:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", -6, -5 - i * h)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    local bgColor = (i % 2 == 0) and P.rowEven or P.rowOdd
    row.bg:SetColorTexture(bgColor[1], bgColor[2], bgColor[3], bgColor[4])
    row.glow = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.glow:SetAllPoints()
    row.glow:Hide()
    row.rank = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.rank:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.rank:SetWidth(30)
    row.rank:SetJustifyH("CENTER")
    row.badge = row:CreateTexture(nil, "ARTWORK")
    row.badge:SetSize(14, 14)
    row.badge:SetPoint("LEFT", row, "LEFT", 31, 0)
    row.badge:Hide()
    row.kills = GuildRating.SheetColumn(row, -4, 48)
    row.captures = GuildRating.SheetColumn(row, -56, 48)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row, "LEFT", 48, 0)
    row.name:SetPoint("RIGHT", row.captures, "LEFT", -4, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row:Hide()
    f.rows[i] = row
    return row
end

function GuildRating.SortMembers(f)
    local byCaptures = f.sort == "captures"
    table.sort(f.members, function(a, b)
        if byCaptures and a.captures ~= b.captures then return a.captures > b.captures end
        if a.kills ~= b.kills then return a.kills > b.kills end
        return a.name < b.name
    end)
end

-- Dessin des lignes visibles. Nom, couleur de classe, badge et « c'est moi » sont
-- resolus une fois par membre (a son premier passage a l'ecran), pas a chaque cran.
function GuildRating.PaintMembers()
    local f = lbFrame and lbFrame.guildMembersFrame
    if not f or not f:IsShown() then return end
    local K, P = GuildRating.Sheet, GetPalette()
    local members = f.members or {}
    for key, header in pairs(f.sortHeaders) do header.arrow:SetShown(key == f.sort) end
    local visible = math.floor(((f.list:GetHeight() or 0) - 10 - K.ROW_H) / K.ROW_H)
    if visible < 1 then visible = 15 end
    local maxScroll = math.max(0, #members - visible)
    f.scroll = math.min(math.max(0, f.scroll or 0), maxScroll)
    local lb, sync = Overlord.Leaderboard, Overlord.Sync
    local proof, ranks = Overlord.RankProof, Overlord.Ranks
    for i = 1, math.max(visible, #f.rows) do
        local index = i + f.scroll
        local data = i <= visible and members[index] or nil
        if data then
            local row = GuildRating.MemberRow(f, i)
            if not data.shown then
                data.shown = (sync and sync.CanonicalForeverName and sync:CanonicalForeverName(data.name)) or data.name
                local class = lb and lb.GetExportPlayerMeta and select(1, lb:GetExportPlayerMeta(data.name)) or nil
                data.r, data.g, data.b = GetClassColor(class)
                data.own = lb and lb.IsLocalDisplayName and lb:IsLocalDisplayName(data.name) or false
                local okBadge, badgeRank = false, 0
                if proof and proof.GetBadgeRank then okBadge, badgeRank = pcall(proof.GetBadgeRank, proof, data.name) end
                badgeRank = okBadge and tonumber(badgeRank) or 0
                data.badge = badgeRank > 0 and ranks and ranks.GetRankIcon and ranks:GetRankIcon(badgeRank) or false
            end
            ApplyLbRowGlow(row, index, data.own)
            row.rank:SetText(index)
            SetSecondaryTextColor(row.rank, P, MEDAL_COLORS[index])
            if data.badge then row.badge:SetTexture(data.badge) end
            row.badge:SetShown(data.badge and true or false)
            row.name:SetText(tostring(data.shown))
            row.name:SetTextColor(data.r or 0.85, data.g or 0.85, data.b or 0.85)
            row.captures:SetText(data.captures > 0 and GuildRating.Number(data.captures) or "-")
            row.captures:SetTextColor(P.white[1], P.white[2], P.white[3])
            row.kills:SetText(GuildRating.Number(data.kills))
            row.kills:SetTextColor(1, 0.82, 0)
            row:Show()
        elseif f.rows[i] then
            f.rows[i]:Hide()
        end
    end
    if #members > visible then
        f.countText:SetText(string.format("%d-%d / %d", f.scroll + 1, math.min(#members, f.scroll + visible), #members))
    else
        f.countText:SetText("")
    end
end

-- Guilde dont la fenetre est ouverte (nil sinon), et sa ligne marquee dans le tableau.
function GuildRating.OpenGuild()
    local f = lbFrame and lbFrame.guildMembersFrame
    return f and f:IsShown() and f.guild or nil
end

function GuildRating.MarkRow(row, openGuild)
    local entry = row and row._olGuildEntry
    local selected = openGuild ~= nil and entry ~= nil and entry.guild == openGuild
    if row and row.selected and row._olSelected ~= selected then
        row._olSelected = selected
        row.selected:SetShown(selected)
    end
end

function GuildRating.MarkOpenGuild()
    local openGuild = GuildRating.OpenGuild()
    for i = 1, #guildRows do GuildRating.MarkRow(guildRows[i], openGuild) end
end

function GuildRating.ShowMembers(row)
    local entry = row and row._olGuildEntry
    local f = entry and type(entry.guild) == "string" and entry.guild ~= "" and GuildRating.MembersFrame()
    if not f then return end
    local lb = Overlord.Leaderboard
    local members = lb and lb.GetGuildMembers and lb:GetGuildMembers(entry.guild)
    local count, total
    -- (GetGuildMembers hands its list already sorted by kills then name: sorted again only for
    -- another order. Two sorts of a guild of a thousand members were a long click.)
    local sorted = members ~= nil
    if members then
        total = 0
        for i = 1, #members do total = total + members[i].kills end
        count = #members
    else
        -- Index en reconstruction : les dix premiers du survol, et le compte du tableau.
        members = {}
        local summary = lb and lb.GetGuildMembersSummary and lb:GetGuildMembersSummary(entry.guild)
        for i = 1, summary and #summary.names or 0 do
            members[i] = { name = summary.names[i], kills = summary.kills[i], captures = 0 }
        end
        count, total = summary and summary.count or #members, tonumber(entry.kills) or 0
    end
    f.guild, f.members, f.scroll = entry.guild, members, 0
    if not sorted or f.sort == "captures" then GuildRating.SortMembers(f) end
    f.title:SetText("<" .. entry.guild .. ">")
    local r, g, b = 1, 1, 1
    if row.name and row.name.GetTextColor then r, g, b = row.name:GetTextColor() end
    f.title:SetTextColor(r or 1, g or 1, b or 1)
    local icon = (entry.faction == "Horde" and "Interface\\Icons\\INV_BannerPVP_01")
        or (entry.faction == "Alliance" and "Interface\\Icons\\INV_BannerPVP_02") or nil
    f.icon:SetTexture(icon)
    f.icon:SetShown(icon ~= nil)
    f.title:SetPoint("LEFT", f.icon, icon and "RIGHT" or "LEFT", icon and 8 or 0, 0)
    f.summary:SetText(string.format(L.LB_GUILD_TIP_SUMMARY or "%d ranked members, %d HK", count, total))
    if not f:IsShown() then
        f:Show()
        if Overlord.PlayPanelOpenSound then Overlord:PlayPanelOpenSound() end
        -- (The list's height is only known once the game has laid the window out: painted again
        -- on the next frame, or a first opening could show three rows.)
        if C_Timer and C_Timer.After then C_Timer.After(0, GuildRating.PaintMembers) end
    end
    GuildRating.MarkOpenGuild()
    GuildRating.PaintMembers()
end

function GuildRating.HideMembers()
    local f = lbFrame and lbFrame.guildMembersFrame
    if not f or not f:IsShown() then return false end
    if Overlord.PlayPanelCloseSound then Overlord:PlayPanelCloseSound() end
    f:Hide()
    return true
end

-- Clic sur une guilde : sa fenetre ; un second clic sur la meme la referme.
function GuildRating.OnRowClick(row, button)
    if button ~= "LeftButton" or not row or not row._olGuildEntry then return end
    if row.IsMouseOver and not row:IsMouseOver() then return end
    if GuildRating.OpenGuild() == row._olGuildEntry.guild then
        GuildRating.HideMembers()
    else
        GuildRating.ShowMembers(row)
    end
end

-- Survol d'une guilde : la surbrillance des listes Blizzard dit qu'on peut cliquer.
function GuildRating.OnRowEnter(row)
    if row and row.hover then row.hover:Show() end
    Overlord.LeaderboardUI.OnGuildRowEnter(row)
end

function GuildRating.OnRowLeave(row)
    if row and row.hover then row.hover:Hide() end
    if GameTooltip_Hide then GameTooltip_Hide() elseif GameTooltip then GameTooltip:Hide() end
end

RenderCaptureRows = function(faction, force)
    if not lbFrame or not lbFrame._lbView then return end
    local isAlliance = faction == "Alliance"
    local list = (lbFrame._lbView.byFaction and lbFrame._lbView.byFaction[faction]) or {}
    local scroll = isAlliance and lbFrame.scrollAlli or lbFrame.scrollHorde
    local pool = isAlliance and lbFrame.alliLines or lbFrame.hordeLines
    local first, poolSize, total = GetVirtualRowWindow(
        scroll, CAPTURE_ROW_HEIGHT, #list, MAX_CAPTURE_LINES)
    Overlord.LeaderboardUI:EnsureCaptureRows(faction, poolSize)
    SyncVirtualRenderWindow(scroll, first, poolSize, total, force)
    local P = GetPalette()
    local metaCache = lbFrame._lbView.meta or {}
    local localeCache = lbFrame._lbView.locale or {}
    LbPerf.metaMiss = false
    for slot = 1, poolSize do
        local dataIndex = first + slot - 1
        local row = LbPerf.RingRow(pool, dataIndex, poolSize)
        local entry = dataIndex <= total and list[dataIndex] or nil
        if row and entry then
            PrepareVirtualRow(row, dataIndex, CAPTURE_ROW_HEIGHT, P)
            local nameStr = tostring(entry.name or "")
            local shortName = (Overlord.Sync and Overlord.Sync.CanonicalForeverName
                and Overlord.Sync:CanonicalForeverName(nameStr)) or nameStr
            local locTag = localeCache[entry.name]
            local localeLabel = (locTag and locTag ~= "") and ("(" .. locTag .. ")") or ""
            local metaClass, _, raceFile, raceSex = CachedMeta(metaCache, entry.name)
            local capClass = (metaClass and metaClass ~= "") and metaClass or entry.class or "UNKNOWN"
            local rank = lbFrame._lbView.ranks and lbFrame._lbView.ranks[faction][dataIndex] or dataIndex
            local capKey = faction .. "|" .. rank .. "|" .. shortName .. "|" .. localeLabel .. "|"
                .. capClass .. "|" .. tostring(raceFile) .. "|" .. tostring(raceSex) .. "|"
                .. tostring(entry.count)
            if row._lbPaintKey ~= capKey then
                row._lbPaintKey = capKey
                local raceIconShown = SetRaceIcon(row.raceIcon, raceFile, raceSex)
                if row.raceIconHolder then row.raceIconHolder:SetShown(raceIconShown) end
                SetClassIcon(row.classIcon, capClass)
                local cr, cg, cb = GetCaptureRowNameColor(entry, capClass, P)
                row.name:SetTextColor(cr, cg, cb)
                row.name:SetText(shortName)
                row.locale:SetText(localeLabel)
                row.count:SetText(entry.count)
                SetSecondaryTextColor(row.count, P, MEDAL_COLORS[rank])
                if row.classIconHolder then row.classIconHolder:Show() end
            end
            row:Show()
        elseif row then
            row._lbPaintKey = nil
            row:Hide()
        end
    end
    HideUnusedVirtualRows(pool, poolSize)
    -- A row read its class or race live (not in the view's meta): PaintView repaints this
    -- list every time until a pass reads everything from the view again.
    if scroll then scroll._lbMetaMiss = LbPerf.metaMiss end
end

-- Paints one of the guild, keep, outpost or capture lists unless everything behind its
-- paint keys and tooltips is what its last pass read (panels-7): the same window, the
-- same list tables (rebuilt as new tables, never edited in place), ranks, sort, own
-- guild, display cache and medal sources. Used by PaintView and by the scroll hooks: a
-- scroll that keeps the same rows in the window paints nothing (rows sit in scroll-child
-- coordinates). The kill list never comes here (see PaintView).
function LbPerf.PaintList(key)
    local view = lbFrame and lbFrame._lbView
    if not view then return end
    local gen, scroll, same = LbPerf.paintGen, nil, false
    if key == "guild" then
        scroll = lbFrame.scrollGuild
        local lb, medalSource, outpost = Overlord.Leaderboard, lbFrame._lbSource or view, Overlord.Outpost
        local myGuild = outpost and outpost.GetLocalPlayerGuild and outpost:GetLocalPlayerGuild() or ""
        same = LbPerf.SameInputs(scroll, GUILD_ROW_HEIGHT, #GuildRating.List(view), gen, view,
            view.sortedGuilds, view.sortedGuildRating, view.ranks, GuildRating.Sort(), myGuild,
            lb and lb._displayCache, medalSource.sortedGuilds, medalSource.sortedGuildRating)
        if not same then RenderGuildRows(false) end
    elseif key == "keep" then
        scroll = lbFrame.scrollGuildKeep
        local list = SitesWeek.ListFor(view, "sortedGuildKeeps", true)
        same = LbPerf.SameInputs(scroll, GUILD_ROW_HEIGHT, #list, gen, view, list)
        if not same then RenderGuildKeepRows(false) end
    elseif key == "outpost" then
        scroll = lbFrame.scrollOutpost
        local list = SitesWeek.ListFor(view, "sortedOutposts", false)
        same = LbPerf.SameInputs(scroll, GUILD_ROW_HEIGHT, #list, gen, view, list)
        if not same then RenderOutpostRows(false) end
    else
        scroll = key == "Alliance" and lbFrame.scrollAlli or lbFrame.scrollHorde
        local byFaction = view.byFaction
        local list = byFaction and byFaction[key]
        same = LbPerf.SameInputs(scroll, CAPTURE_ROW_HEIGHT, math.min(list and #list or 0, MAX_CAPTURE_LINES),
            gen, view, byFaction, list, view.ranks, view.meta, view.locale)
        -- Rows that read their meta live are never trusted to be unchanged.
        if same and scroll and scroll._lbMetaMiss then same = false end
        if not same then RenderCaptureRows(key, false) end
    end
    if scroll and not same then scroll._lbInputsValid = true end
end

local function GetLeaderboardScrollValue(scroll)
    if not scroll or not scroll.GetVerticalScroll then return 0 end
    return scroll:GetVerticalScroll() or 0
end

local function CaptureLeaderboardScrollPositions()
    if not lbFrame then return nil end
    local saved = lbFrame._savedScrollPositions or {}
    lbFrame._savedScrollPositions = saved
    saved.alli = GetLeaderboardScrollValue(lbFrame.scrollAlli)
    saved.horde = GetLeaderboardScrollValue(lbFrame.scrollHorde)
    saved.kills = GetLeaderboardScrollValue(lbFrame.scrollKills)
    saved.guild = GetLeaderboardScrollValue(lbFrame.scrollGuild)
    saved.guildKeep = GetLeaderboardScrollValue(lbFrame.scrollGuildKeep)
    saved.outpost = GetLeaderboardScrollValue(lbFrame.scrollOutpost)
    return saved
end

local function RestoreLeaderboardScrollValue(scroll, value)
    if not scroll or not scroll.SetVerticalScroll then return end
    local target = 0
    if scroll._overlordHasOverflow ~= false then
        value = tonumber(value) or 0
        local maxScroll = (scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange()) or 0
        if maxScroll < 0 then maxScroll = 0 end
        target = math.max(0, math.min(maxScroll, value))
    end
    -- Already there: a same-value set could re-run the scroll hooks for nothing.
    local current = scroll.GetVerticalScroll and scroll:GetVerticalScroll() or nil
    if current and math.abs(current - target) < 0.01 then return end
    scroll:SetVerticalScroll(target)
end

local function RestoreLeaderboardScrollPositions(saved)
    if not lbFrame or not saved then return end
    -- Les refresh sync ne doivent pas faire remonter le joueur en haut du classement.
    RestoreLeaderboardScrollValue(lbFrame.scrollAlli, saved.alli)
    RestoreLeaderboardScrollValue(lbFrame.scrollHorde, saved.horde)
    RestoreLeaderboardScrollValue(lbFrame.scrollKills, saved.kills)
    RestoreLeaderboardScrollValue(lbFrame.scrollGuild, saved.guild)
    RestoreLeaderboardScrollValue(lbFrame.scrollGuildKeep, saved.guildKeep)
    RestoreLeaderboardScrollValue(lbFrame.scrollOutpost, saved.outpost)
end

local function ResetLeaderboardScrollPositions()
    if not lbFrame then return end
    RestoreLeaderboardScrollValue(lbFrame.scrollAlli, 0)
    RestoreLeaderboardScrollValue(lbFrame.scrollHorde, 0)
    RestoreLeaderboardScrollValue(lbFrame.scrollKills, 0)
    RestoreLeaderboardScrollValue(lbFrame.scrollGuild, 0)
    RestoreLeaderboardScrollValue(lbFrame.scrollGuildKeep, 0)
    RestoreLeaderboardScrollValue(lbFrame.scrollOutpost, 0)
end

function Overlord.LeaderboardUI:PaintView()
    if not lbFrame or not lbFrame:IsShown() or not lbFrame._lbView then return end
    local view = lbFrame._lbView
    local searching = lbFrame.searchQuery and lbFrame.searchQuery ~= ""
    local savedScroll = not lbFrame.searchResetScroll and CaptureLeaderboardScrollPositions()
    if lbFrame.searchResetScroll then ResetLeaderboardScrollPositions() end
    lbFrame.searchResetScroll = nil
    local guildList = GuildRating.List(view)
    if lbFrame.guildEmptyHint then
        lbFrame.guildEmptyHint:SetShown(not searching and #guildList == 0)
    end
    GuildRating.RefreshSortHeaders()
    PlayerSort.RefreshHeaders(view)
    if lbFrame.kbEmptyHint then
        lbFrame.kbEmptyHint:SetShown(not searching and PlayerSort.Mode() == "kb" and view.kbBuilt == true
            and #(view.sortedKB or {}) == 0)
    end
    -- Keeps and outposts list every site (an unclaimed one says so): no empty hint over them.
    if lbFrame.guildKeepEmptyHint then lbFrame.guildKeepEmptyHint:Hide() end
    if lbFrame.outpostEmptyHint then lbFrame.outpostEmptyHint:Hide() end

    LayoutLeaderboardSections()
    FitLeaderboardFrameHeight()

    local killCount = #(PlayerSort.List(view))
    local alliCount = math.min(#(view.byFaction.Alliance or {}), MAX_CAPTURE_LINES)
    local hordeCount = math.min(#(view.byFaction.Horde or {}), MAX_CAPTURE_LINES)
    SetLeaderboardScrollExtent(
        lbFrame.scrollKills, lbFrame.scrollChildKills, killCount, KILL_ROW_HEIGHT)
    SetLeaderboardScrollExtent(
        lbFrame.scrollGuild, lbFrame.scrollChildGuild, #guildList, GUILD_ROW_HEIGHT)
    -- (The lists painted: one row per site, unclaimed sites included.)
    SetLeaderboardScrollExtent(
        lbFrame.scrollGuildKeep, lbFrame.scrollChildGuildKeep,
        #SitesWeek.ListFor(view, "sortedGuildKeeps", true), GUILD_ROW_HEIGHT)
    SetLeaderboardScrollExtent(
        lbFrame.scrollOutpost, lbFrame.scrollChildOutpost,
        #SitesWeek.ListFor(view, "sortedOutposts", false), GUILD_ROW_HEIGHT)
    SetLeaderboardScrollExtent(
        lbFrame.scrollAlli, lbFrame.scrollChildAlli, alliCount, CAPTURE_ROW_HEIGHT)
    SetLeaderboardScrollExtent(
        lbFrame.scrollHorde, lbFrame.scrollChildHorde, hordeCount, CAPTURE_ROW_HEIGHT)
    RestoreLeaderboardScrollPositions(savedScroll)

    -- Peinture virtuelle : paintKeys sautent les Set* inchanges.
    -- force=false : BeginVirtualRender ne coupe plus le paint (fenetre inchangee).
    -- The kill list always repaints: its rank badges read RankProof state that no counter
    -- fully covers (claims going quiet with time, pool switch, deny list, faction labels).
    RenderKillRows(false)
    -- The other lists are skipped when nothing behind their rows changed (LbPerf.PaintList).
    LbPerf.PaintList("guild")
    LbPerf.PaintList("keep")
    LbPerf.PaintList("outpost")
    LbPerf.PaintList("Alliance")
    LbPerf.PaintList("Horde")
    self:UpdateCaptureScrollIndicators()
    -- Blizzard peut publier GetVerticalScrollRange un frame apres SetHeight. Une passe
    -- differee unique corrige rails/thumbs sans OnUpdate permanent.
    if not lbFrame._scrollIndicatorsPending then
        lbFrame._scrollIndicatorsPending = true
        C_Timer.After(0, Overlord.LeaderboardUI.RunDeferredScrollIndicators)
    end
end

-- One shared callback for the deferred pass above: no closure per paint.
function Overlord.LeaderboardUI.RunDeferredScrollIndicators()
    if lbFrame then lbFrame._scrollIndicatorsPending = nil end
    local ui = Overlord.LeaderboardUI
    if ui and ui:IsShown() then ui:UpdateCaptureScrollIndicators() end
end

local function SetSearchStatus(text)
    if lbFrame._searchStatus ~= text then
        lbFrame._searchStatus = text
        lbFrame.searchStatus:SetText(text)
    end
end

local function PublishSearchView(view)
    lbFrame._lbView = view
    if lbFrame.searchQuery and lbFrame.searchQuery ~= "" then
        local count = #(PlayerSort.List(view)) + #view.sortedGuilds + #(view.sortedGuildRating or {})
            + #view.sortedGuildKeeps + #view.sortedOutposts
            + #view.byFaction.Alliance + #view.byFaction.Horde
        SetSearchStatus(count == 0 and (L.LB_SEARCH_EMPTY or "No matches") or "")
    else
        SetSearchStatus("")
    end
    Overlord.LeaderboardUI:PaintView()
end

function Overlord.LeaderboardUI:ApplySearch()
    if not self:IsShown() or not lbFrame._lbSource then return end
    if not lbFrame.searchQuery or lbFrame.searchQuery == "" then
        if lbFrame.search and (lbFrame.search.job or lbFrame.search.result) then
            lbFrame.search:Request(lbFrame._lbSource, "")
        end
        PublishSearchView(lbFrame._lbSource)
        return
    end
    if not lbFrame.search then
        lbFrame.search = Overlord.LeaderboardSearch:New(function() return self:IsShown() end, PublishSearchView)
    end
    local view = lbFrame.search:Request(lbFrame._lbSource, lbFrame.searchQuery)
    if view then PublishSearchView(view)
    else SetSearchStatus(L.LB_SEARCH_WORKING or "Searching...") end
end

function Overlord.LeaderboardUI:SetSearchText(text)
    if not lbFrame then return end
    -- La recherche filtre les tableaux : le volet preneurs/rivalites leur rend la place.
    if text and text ~= "" and lbFrame.sitesWeek and lbFrame.sitesWeek:IsShown() then
        self:ToggleSitesWeek()
    end
    local query = Overlord.LeaderboardSearch:Normalize(text)
    if query == (lbFrame.searchQuery or "") then return end
    lbFrame.searchQuery = query
    lbFrame.searchResetScroll = true
    self:ApplySearch()
end

local function InfoNumber(value)
    value = math.floor(tonumber(value) or 0)
    if BreakUpLargeNumbers then
        local ok, text = pcall(BreakUpLargeNumbers, value)
        if ok and text then return text end
    end
    return tostring(value)
end

local function InfoText(label, value)
    return "|cFFFFD100" .. label .. "|r " .. value
end

local function InfoSetLine(fs, text)
    if not fs then return end
    if fs._infoText ~= text then
        fs._infoText = text
        fs:SetText(text or "")
    end
end

-- Un seul passage sur la liste par reconstruction du classement : rang du joueur,
-- ecart avec le suivant, joueurs classes par faction ; guilde du joueur.
local function ComputeLeaderboardInfo(dc)
    local info = { allianceRanked = 0, hordeRanked = 0 }
    local sync = Overlord.Sync
    local canon = sync and sync.CanonicalForeverName
    local myName = sync and sync.GetPlayerFullName and sync:GetPlayerFullName()
    myName = myName and canon and sync:CanonicalForeverName(myName) or myName
    -- Seuls les noms qui commencent comme le notre sont normalises (pas 5 000 appels).
    local myShort = type(myName) == "string" and (myName:match("^(.-)%-") or myName) or nil
    if myShort == "" then myShort = nil end
    info.nameReady = myShort ~= nil
    local meta = dc.meta or {}
    local sorted = dc.sortedKills or {}
    -- The display build already counted the factions; older caches fall back to counting here.
    local counted = type(dc.rankedAlliance) == "number" and type(dc.rankedHorde) == "number"
    if counted then
        info.allianceRanked, info.hordeRanked = dc.rankedAlliance, dc.rankedHorde
    end
    -- 2.6.0: the display build found our row in its sliced walk (same test as below): no walk of
    -- the whole ladder in this frame. Its row is checked again here (one name).
    local selfRow = counted and myShort and dc.selfName ~= nil and dc.selfName == myName
        and dc.selfIndex and sorted[dc.selfIndex] or nil
    if selfRow and type(selfRow.name) == "string"
        and (canon and sync:CanonicalForeverName(selfRow.name) or selfRow.name) ~= myName then
        selfRow = nil
    end
    if selfRow then
        local i = dc.selfIndex
        info.myRank, info.myKills = i, tonumber(selfRow.kills) or 0
        local above = sorted[i - 1]
        if above then info.aboveKills = tonumber(above.kills) or 0 end
    elseif counted and myShort and dc.selfName ~= nil and dc.selfName == myName and dc.selfIndex == nil then
        -- (Not in the ladder: nothing to walk.)
    elseif not (counted and not myShort) then
        -- First byte test before find: skips the method call on nearly every row.
        local b1 = myShort and myShort:byte(1)
        for i = 1, #sorted do
            local row = sorted[i]
            if not counted then
                local m = row and meta[row.name]
                local faction = m and m[2]
                if faction == "Alliance" then info.allianceRanked = info.allianceRanked + 1
                elseif faction == "Horde" then info.hordeRanked = info.hordeRanked + 1 end
            end
            if myShort and not info.myRank and type(row.name) == "string"
                and row.name:byte(1) == b1 and row.name:find(myShort, 1, true) == 1 then
                local name = canon and sync:CanonicalForeverName(row.name) or row.name
                if name == myName then
                    info.myRank, info.myKills = i, tonumber(row.kills) or 0
                    local above = sorted[i - 1]
                    if above then info.aboveKills = tonumber(above.kills) or 0 end
                end
            end
            if counted and info.myRank then break end
        end
    end
    -- (2.2.2) Beyond the displayed top (5 000 rows): "#5000+" with our kills, never
    -- "not ranked yet" for a player who has kills this week.
    local lbData = Overlord.Leaderboard
    if not info.myRank and myName and lbData and lbData.GetMaxKillsForDedupName
        and #sorted > 0 and #sorted >= (lbData.KILL_RANK_LIMIT or 5000) then
        local kills = tonumber(lbData:GetMaxKillsForDedupName(myName)) or 0
        if kills > 0 then info.beyondTop, info.myKills = #sorted, kills end
    end
    local myGuild = Overlord.Outpost and Overlord.Outpost.GetLocalPlayerGuild
        and Overlord.Outpost:GetLocalPlayerGuild() or ""
    if myGuild ~= "" then
        info.guild = myGuild
        for i, entry in ipairs(dc.sortedGuilds or {}) do
            if entry.guild == myGuild then
                info.guildRank, info.guildKills = i, tonumber(entry.kills) or 0
                break
            end
        end
    end
    return info
end

function Overlord.LeaderboardUI:RefreshRulesetLabel()
    if not lbFrame or not lbFrame.rulesetLabel then return end
    local P = GetPalette()
    local ruleset = Overlord.RealmPools and Overlord.RealmPools.GetRuleset and Overlord.RealmPools:GetRuleset() or "pvp"
    local rulesetNames = {
        pvp = L.RULESET_NAME_PVP or "PvP", normal = L.RULESET_NAME_NORMAL or "Normal",
        rp = L.RULESET_NAME_RP or "RP", rppvp = L.RULESET_NAME_RPPVP or "RP-PvP",
        hardcore = L.RULESET_NAME_HARDCORE or "Hardcore",
    }
    local name = rulesetNames[ruleset] or tostring(ruleset)
    if Overlord.RulesetMismatch then
        -- (An existing ladder colour, the Horde red of its rows: no new hue.)
        lbFrame.rulesetLabel:SetTextColor(1.0, 0.40, 0.27)
        lbFrame.rulesetLabel:SetText(string.format(L.LB_RULESET_PAUSED or "%s (paused - /reload)", name))
    elseif Overlord.RulesetHold then
        lbFrame.rulesetLabel:SetTextColor(P.muted[1], P.muted[2], P.muted[3])
        lbFrame.rulesetLabel:SetText(string.format(L.LB_RULESET_HOLD or "%s (confirming...)", name))
    else
        lbFrame.rulesetLabel:SetTextColor(P.accent[1], P.accent[2], P.accent[3])
        lbFrame.rulesetLabel:SetText(string.format(L.LB_RULESET_LABEL or "%s ruleset", name))
    end
end

function Overlord.LeaderboardUI:RefreshInfoLines(dc)
    if not lbFrame or not lbFrame.infoLeft then return end
    if dc and lbFrame._infoDc ~= dc then
        -- Copie sauvegardee (500 premiers) ou cache pas pret : rang et joueurs classes
        -- seraient faux. Nom du joueur pas encore connu : on recalculera au prochain rafraichissement.
        if dc.fromSavedCache or dc.ready == false then
            lbFrame._infoDc, lbFrame._info = dc, nil
        else
            local info = ComputeLeaderboardInfo(dc)
            lbFrame._info = info
            if info.nameReady then lbFrame._infoDc = dc end
        end
    end
    local info = lbFrame._info
    local left, right = lbFrame.infoLeft, lbFrame.infoRight

    -- Gauche : fin de campagne, joueurs classes.
    local startTs = Overlord.GetCurrentCampaignStartTs and Overlord:GetCurrentCampaignStartTs() or 0
    local now = (Overlord.ServerNow and Overlord.ServerNow()) or (GetServerTime and GetServerTime()) or 0
    local remaining = (startTs > 0 and now > 0) and (startTs + 604800 - now) or 0
    local duration
    if remaining > 0 and SecondsToTime then
        local ok, text = pcall(SecondsToTime, remaining - remaining % 60, true, false, 2)
        duration = ok and text or nil
    end
    InfoSetLine(left[1], duration and InfoText(L.LB_INFO_ENDS or "Campaign ends in", duration) or "")
    if not info then
        InfoSetLine(left[2], "")
        InfoSetLine(right[1], "")
        InfoSetLine(right[2], "")
        return
    end
    InfoSetLine(left[2], InfoText(L.LB_INFO_RANKED or "Ranked players:", string.format(
        L.LB_INFO_RANKED_VALUE or "|cFF4488FF%s Alliance|r · |cFFFF4444%s Horde|r",
        InfoNumber(info.allianceRanked), InfoNumber(info.hordeRanked))))

    -- Droite : rang du joueur et ecart avec le suivant, puis sa guilde.
    local unit = L.LB_COL_KILLS or "HK"
    if info.myRank then
        local nextText = info.aboveKills
            and string.format(L.LB_INFO_NEXT or "%s HK to pass #%d",
                InfoNumber(math.max(1, info.aboveKills - info.myKills + 1)), info.myRank - 1)
            or (L.LB_INFO_FIRST or "You lead the ladder!")
        InfoSetLine(right[1], InfoText(L.LB_INFO_YOU or "You:", string.format("#%d · %s %s",
            info.myRank, InfoNumber(info.myKills), unit)) .. "  |cFFB8B8B8(" .. nextText .. ")|r")
    elseif info.beyondTop then
        InfoSetLine(right[1], InfoText(L.LB_INFO_YOU or "You:", string.format("#%d+ · %s %s",
            info.beyondTop, InfoNumber(info.myKills), unit)))
    else
        InfoSetLine(right[1], InfoText(L.LB_INFO_YOU or "You:", L.LB_INFO_UNRANKED or "not ranked yet"))
    end
    if info.guild and info.guildRank then
        InfoSetLine(right[2], InfoText("<" .. info.guild .. ">", string.format("#%d · %s %s",
            info.guildRank, InfoNumber(info.guildKills), unit)))
    else
        InfoSetLine(right[2], "")
    end
end

-- Ranking sync badge, in the header between the centre lines and your rank (1.8.1):
-- a green arrow drifting gently while ranking data is still arriving from allies and
-- enemies, a green check once a full comparison with a neighbour succeeded. Reads local state only (Sync
-- GetLadderCatchupState): nothing is sent; nothing runs while the panel is hidden;
-- the arrow is an engine-driven animation.
function Overlord.LeaderboardUI:CreateSyncBadge(title)
    if not lbFrame or lbFrame.syncBadge or not title then return end
    local badge = CreateFrame("Frame", nil, lbFrame)
    badge:SetSize(22, 20)
    -- Placed by LayoutSyncBadge: on the first header line (campaign dates, your
    -- rank; same font, so the three texts share one baseline), centred in the gap
    -- between the centre lines and the right lines.
    badge:SetPoint("CENTER", lbFrame.subtitle or title, "CENTER", 330, 0)
    local arrow = badge:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(18, 18)
    arrow:SetPoint("LEFT", badge, "LEFT", 0, 0)
    -- Blizzard's green download arrow (atlas, then file), else a tinted scroll arrow.
    local atlas, file, shown = "UI-HUD-MicroMenu-StreamDLGreen-Up", "Interface\\Buttons\\UI-MicroStream-Green", false
    if arrow.SetAtlas and C_Texture and C_Texture.GetAtlasInfo then
        local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
        shown = ok and info ~= nil and pcall(arrow.SetAtlas, arrow, atlas, false) or false
    end
    if not shown then
        local ok, id = false, nil
        if type(GetFileIDFromPath) == "function" then ok, id = pcall(GetFileIDFromPath, file) end
        if ok and type(id) == "number" and id > 0 then
            arrow:SetTexture(file)
        else
            arrow:SetTexture(SCROLL_IND_DOWN)
            if arrow.SetDesaturated then arrow:SetDesaturated(true) end
            arrow:SetVertexColor(0.3, 1, 0.35)
        end
    end
    -- A separate texture: SetTexture after SetAtlas would keep the atlas coordinates.
    local check = badge:CreateTexture(nil, "OVERLAY")
    check:SetSize(18, 18)
    check:SetPoint("LEFT", badge, "LEFT", 0, 0)
    check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    local text = badge:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetPoint("LEFT", badge, "LEFT", 22, 0)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    text:SetShadowOffset(1, -1)
    badge.arrow, badge.check, badge.text = arrow, check, text
    -- Sub-pixel movement: textures snap to the pixel grid by default, so a 2 px drift
    -- moved in whole-pixel jumps (jerky). Smooth, filtered positions instead.
    if arrow.SetSnapToPixelGrid then arrow:SetSnapToPixelGrid(false) end
    if arrow.SetTexelSnappingBias then arrow:SetTexelSnappingBias(0) end
    if arrow.CreateAnimationGroup then
        -- A slow, very small up-and-down drift (no fading, no blinking).
        local ag = arrow:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local drift = ag:CreateAnimation("Translation")
        drift:SetOffset(0, -2)
        drift:SetDuration(1.4)
        if drift.SetSmoothing then drift:SetSmoothing("IN_OUT") end
        badge.anim = ag
    end
    -- Live kills once up to date: the check softly brightens back when the totals
    -- grow (at most every 2 s); it never goes back to the arrow for them.
    if check.CreateAnimationGroup then
        local pulse = check:CreateAnimationGroup()
        local glow = pulse:CreateAnimation("Alpha")
        glow:SetFromAlpha(0.7)
        glow:SetToAlpha(1)
        glow:SetDuration(0.8)
        if glow.SetSmoothing then glow:SetSmoothing("OUT") end
        badge.pulse = pulse
    end
    -- Hover shows the tooltip; clicks still go to the panel (it stays draggable).
    if badge.SetMouseClickEnabled and badge.SetMouseMotionEnabled then
        badge:SetMouseClickEnabled(false)
        badge:SetMouseMotionEnabled(true)
    else
        badge:EnableMouse(true)
    end
    badge:SetScript("OnEnter", function(owner) Overlord.LeaderboardUI:ShowSyncBadgeTooltip(owner) end)
    badge:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    badge:Hide()
    lbFrame.syncBadge = badge
    lbFrame:HookScript("OnHide", function()
        if badge.anim then badge.anim:Stop() end
        if badge.pulse then badge.pulse:Stop() end
        badge._paint, badge._liveTotal = nil, nil
    end)
end

-- Centres the badge in the gap between the centre lines and the right lines, on the
-- line of the campaign dates and of your rank (between the two lines, no text of the
-- header shared its height). Widths are read from the drawn texts; it is re-anchored
-- only when the position moves.
local function LayoutSyncBadge(badge)
    local function width(fs) return fs and fs.GetStringWidth and (fs:GetStringWidth() or 0) or 0 end
    local centreHalf = math.max(width(lbFrame.subtitle), width(lbFrame.totalText)) / 2
    local right = lbFrame.infoRight or {}
    local rightText = math.max(width(right[1]), width(right[2]))
    -- Right lines end LB_FRAME_PAD + 4 from the frame edge (InfoLine).
    local gapRight = LB_FRAME_W / 2 - LB_FRAME_PAD - 4 - rightText
    local x = math.floor((centreHalf + gapRight) / 2 + 0.5)
    if badge._layoutX ~= x then
        badge._layoutX = x
        badge:ClearAllPoints()
        badge:SetPoint("CENTER", lbFrame.subtitle, "CENTER", x, 0)
    end
end

-- Repaints the badge only when its state changes (no text/texture churn).
function Overlord.LeaderboardUI:RefreshSyncBadge(dc)
    local badge = lbFrame and lbFrame.syncBadge
    if not badge or not lbFrame:IsShown() then return end
    if lbFrame.subtitle then LayoutSyncBadge(badge) end
    local liveTotal = nil
    if dc then
        lbFrame._lbBadgeLocal = dc.fromSavedCache == true
        liveTotal = (tonumber(dc.alliKills) or 0) + (tonumber(dc.hordeKills) or 0)
    end
    local sync, state = Overlord.Sync, "UNKNOWN"
    if Overlord.InstanceSuspended then
        state = "SUSPENDED"
    elseif lbFrame._lbBadgeLocal then
        state = "SYNCING"
    elseif sync and sync.GetLadderCatchupState then
        state = sync:GetLadderCatchupState()
    end
    if state == "UP_TO_DATE" and liveTotal then
        local previous = badge._liveTotal
        badge._liveTotal = liveTotal
        if badge._paint == state and previous and liveTotal > previous and badge.pulse
            and GetTime() - (badge._pulseAt or -10) >= 2 then
            badge._pulseAt = GetTime()
            badge.pulse:Stop()
            badge.pulse:Play()
        end
    elseif liveTotal then
        badge._liveTotal = liveTotal
    end
    if badge._paint == state then return end
    badge._paint = state
    if state == "SYNCING" or state == "UP_TO_DATE" then
        local done = state == "UP_TO_DATE"
        badge.arrow:SetShown(not done)
        badge.check:SetShown(done)
        badge.text:SetText(done and (L.LB_SYNC_DONE or "Ranking up to date")
            or (L.LB_SYNC_RECEIVING or "Still receiving ranking data..."))
        if done then
            badge.text:SetTextColor(0.45, 1, 0.45)
        else
            badge.text:SetTextColor(0.95, 0.88, 0.70)
        end
        badge:SetWidth(22 + (badge.text:GetStringWidth() or 0))
        badge:Show()
        if badge.anim then
            if done then badge.anim:Stop() else badge.anim:Play() end
        end
    else
        -- No neighbour yet, campaign under 30 min old, no campaign, instance: hidden.
        if badge.anim then badge.anim:Stop() end
        badge:Hide()
    end
end

function Overlord.LeaderboardUI:ShowSyncBadgeTooltip(owner)
    if not GameTooltip or not owner then return end
    local sync = Overlord.Sync
    local state, _, step = "UNKNOWN", nil, nil
    if lbFrame and lbFrame._lbBadgeLocal then
        state = "SYNCING"
    elseif sync and sync.GetLadderCatchupState then
        state, _, step = sync:GetLadderCatchupState()
    end
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    if state == "UP_TO_DATE" then
        GameTooltip:AddLine(L.LB_SYNC_DONE or "Ranking up to date", 0.45, 1, 0.45)
        GameTooltip:AddLine(L.LB_SYNC_TIP_DONE or "", 1, 1, 1, true)
    else
        GameTooltip:AddLine(L.LB_SYNC_RECEIVING or "Still receiving ranking data...", 1, 0.82, 0)
        local body = (lbFrame and lbFrame._lbBadgeLocal) and L.LB_CACHED_REFRESHING or L.LB_SYNC_TIP_RECEIVING
        if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
        if type(step) == "number" and L.LB_SYNC_TIP_PROGRESS and sync and sync.GetPagedLeaderboardSummary then
            local summary = sync:GetPagedLeaderboardSummary()
            GameTooltip:AddLine(string.format(L.LB_SYNC_TIP_PROGRESS, step,
                InfoNumber(summary and summary.rows or 0)), 0.7, 0.7, 0.7, true)
        end
    end
    GameTooltip:Show()
end

function Overlord.LeaderboardUI:Refresh()
    if not lbFrame or not lbFrame:IsShown() or not Overlord.Leaderboard then return end
    local lb = Overlord.Leaderboard
    local dc = lb.EnsureDisplayCache and lb:EnsureDisplayCache()
    if not dc then return end
    local sortedGuildKeeps, sortedOutposts = GetVolatileLeaderboardLists(lb, dc.sortedGuilds)
    local view = lbFrame._lbSource or {}
    lbFrame._lbSource = view
    view.sortedKills = dc.sortedKills or {}
    -- (One shared empty list until it is built: a new table at each refresh would make a
    -- search in progress start again every time, its sources never the same.)
    view.sortedKB = dc.sortedKB or lbVolatileLists.none
    -- (A view restored from the save has no killing blows yet: not "none", just not built.)
    view.kbBuilt = dc.sortedKB ~= nil
    view.kbByName = dc.kbByName or lbVolatileLists.none
    view.byFaction = dc.byFaction or { Alliance = {}, Horde = {} }
    view.sortedGuilds = dc.sortedGuilds or {}
    view.sortedGuildRating = dc.sortedGuildRating or {}
    view.sortedGuildKeeps = sortedGuildKeeps or lbVolatileLists.none
    view.sortedOutposts = sortedOutposts or lbVolatileLists.none
    self:RefreshSitesWeek()
    self:RefreshArena()
    view.meta = dc.meta or {}
    view.locale = dc.locale or {}
    -- Totaux avant le dessin : la hauteur du cadre est calculee avec leur ligne.
    local totalFmt = string.format(L.LB_TOTAL_FORMAT, dc.alliKills or 0, dc.hordeKills or 0)
    if lbFrame._lbTotalFmt ~= totalFmt then
        lbFrame._lbTotalFmt = totalFmt
        lbFrame.totalText:SetText(LbCrestMarkup("Alliance", 24) .. "  " .. totalFmt
            .. "  " .. LbCrestMarkup("Horde", 24))
    end
    self:ApplySearch()

    self:RefreshInfoLines(dc)

    local startDate, endDate = Overlord:GetCampaignDateRange()
    local subFmt = string.format(L.LB_CAMPAIGN_DATE, startDate, endDate)
    if lbFrame._lbSubFmt ~= subFmt then
        lbFrame._lbSubFmt = subFmt
        lbFrame.subtitle:SetText(subFmt)
    end
    -- The saved preview (dc.fromSavedCache) now shows as the badge's arrow.
    self:RefreshSyncBadge(dc)
end

function Overlord.LeaderboardUI:ApplyFrameScale(scale)
    if lbFrame and type(scale) == "number" and scale > 0 then
        FitLeaderboardFrameScale(scale)
    end
end

-- ---------- Hidden prebuild (open-ranking-1, open-ranking-5) ----------
-- The window and its row pools were built inside the click that first opened the
-- ranking (several ms in one frame), and the keep/outpost pools in a second heavy frame
-- once their lists first filled. They are now built ahead, hidden, one block per frame,
-- 30 s after a loading screen, never in combat or in an instance. Nothing is painted or
-- measured while hidden (text widths are cached for the session). A click during the
-- build finishes the window at once, as a first open always did, and leaves the pools
-- still missing to the first paint. Same frames, same creation order, same hidden rows.
LbBuild.DELAY = 30
LbBuild.ROWS_PER_STEP = 4

-- Yield point of the build. True once a click finishes it at once (no more pools then).
function LbBuild.Step()
    if LbBuild.sync then return true end
    if not LbBuild.co or coroutine.running() ~= LbBuild.co then return false end
    coroutine.yield()
    return LbBuild.sync == true
end

-- Grows one pool to its first-paint size, a few hidden rows per frame. True = stop.
function LbBuild.Grow(pool, target, ensure, faction)
    local ui = Overlord.LeaderboardUI
    while pool and #pool < target do
        local before = #pool
        local count = math.min(target, before + LbBuild.ROWS_PER_STEP)
        if faction then ensure(ui, faction, count) else ensure(ui, count) end
        if #pool == before or LbBuild.Step() then return true end
    end
    return false
end

function LbBuild.Body()
    local ui = Overlord.LeaderboardUI
    ui:CreateFrame()
    LbBuild.frameDone = true
    if LbBuild.Step() then return end
    -- The sizes of the first paint: fixed viewports for kills and captures; the right-hand
    -- columns span header + gap + kills panel + gap + captures panel, less their own header,
    -- gap and the 4 px scroll insets (anchored scrolls read 0 while never shown).
    local killCount = math.ceil(lbFrame.killsViewportH / KILL_ROW_HEIGHT) + VIRTUAL_ROW_OVERSCAN
    local captureCount = math.ceil(lbFrame.captureScrollHeight / CAPTURE_ROW_HEIGHT) + VIRTUAL_ROW_OVERSCAN
    local columnH = LB_HEADER_H + LB_GAP_HEADER + (lbFrame.killsViewportH + 8)
        + LB_GAP_SECTION + (lbFrame.capturesBlockH + 10)
    local listCount = math.ceil((columnH - LB_HEADER_H - LB_GAP_HEADER - 8) / GUILD_ROW_HEIGHT)
        + VIRTUAL_ROW_OVERSCAN
    -- PaintView's order (each pool has its own parent; they never overlap).
    if LbBuild.Grow(rows, killCount, ui.EnsureKillRows) then return end
    if LbBuild.Grow(guildRows, listCount, ui.EnsureGuildRows) then return end
    if LbBuild.Grow(guildKeepRows, listCount, ui.EnsureGuildKeepRows) then return end
    if LbBuild.Grow(outpostRows, listCount, ui.EnsureOutpostRows) then return end
    if LbBuild.Grow(lbFrame.alliLines, captureCount, ui.EnsureCaptureRows, "Alliance") then return end
    LbBuild.Grow(lbFrame.hordeLines, captureCount, ui.EnsureCaptureRows, "Horde")
end

function LbBuild.Stop()
    LbBuild.done = true
    local frame = LbBuild.frame
    if frame and frame.UnregisterAllEvents then frame:UnregisterAllEvents() end
end

function LbBuild.Resume()
    local co = LbBuild.co
    if not co then return end
    local ok, err = coroutine.resume(co)
    if ok and coroutine.status(co) ~= "dead" then return end
    LbBuild.co = nil
    LbBuild.Stop()
    if ok then return end
    -- A window cut short is dropped: the next Show builds it the usual way.
    if not LbBuild.frameDone and lbFrame then
        if lbFrame.UnregisterAllEvents then lbFrame:UnregisterAllEvents() end
        lbFrame:Hide()
        lbFrame = nil
        lbSectionsLayoutDone = false
    end
    local handler = geterrorhandler and geterrorhandler()
    if handler then handler(err) end
end

-- Show: a build still running ends now, in the click, as before.
function LbBuild.Finish()
    if not LbBuild.co then return end
    LbBuild.sync = true
    while LbBuild.co do LbBuild.Resume() end
    LbBuild.sync = nil
end

function LbBuild.InInstance()
    if Overlord.InstanceSuspended then return true end
    if IsInInstance then
        local ok, inside = pcall(IsInInstance)
        if ok and inside then return true end
    end
    return false
end

-- Paused in an instance (the loading screen out of it starts the delay again) or in
-- combat (resumed when the fight ends).
function LbBuild.Blocked()
    if LbBuild.InInstance() then return true end
    if InCombatLockdown and InCombatLockdown() then
        local frame = LbBuild.frame
        if frame and frame.RegisterEvent then frame:RegisterEvent("PLAYER_REGEN_ENABLED") end
        return true
    end
    return false
end

function LbBuild.Slice()
    LbBuild.sliceArmed = nil
    if not LbBuild.co or LbBuild.done or LbBuild.Blocked() then return end
    LbBuild.Resume()
    if LbBuild.co then
        LbBuild.sliceArmed = true
        C_Timer.After(0, LbBuild.Slice)
    end
end

function LbBuild.Start()
    LbBuild.armed = nil
    if LbBuild.done or LbBuild.sliceArmed then return end
    -- Opened by a click first: nothing left to build.
    if lbFrame and not LbBuild.co then
        LbBuild.Stop()
        return
    end
    if LbBuild.Blocked() then return end
    if not LbBuild.co then LbBuild.co = coroutine.create(LbBuild.Body) end
    LbBuild.Slice()
end

function LbBuild.Arm(delay)
    if LbBuild.done or LbBuild.armed or LbBuild.sliceArmed or LbBuild.InInstance() then return end
    if lbFrame and not LbBuild.co then
        LbBuild.Stop()
        return
    end
    LbBuild.armed = true
    C_Timer.After(delay, LbBuild.Start)
end

if CreateFrame and C_Timer and C_Timer.After then
    local frame = CreateFrame("Frame")
    LbBuild.frame = frame
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_REGEN_ENABLED" and self.UnregisterEvent then self:UnregisterEvent(event) end
        LbBuild.Arm(event == "PLAYER_ENTERING_WORLD" and LbBuild.DELAY or 2)
    end)
end

function Overlord.LeaderboardUI:Show()
    LbBuild.Finish()
    if not lbFrame then
        self:CreateFrame()
    end
    if not LbBuild.done then LbBuild.Stop() end
    if Overlord.UI and Overlord.UI.GetEffectiveUiScale then
        self:ApplyFrameScale(Overlord.UI:GetEffectiveUiScale())
    else
        self:ApplyFrameScale(1)
    end
    lbFrame._lbOpening = true
    lbFrame:Show()
    lbFrame._lbOpening = nil
    -- Built while hidden: its height is fitted now that it is shown, as a build in the
    -- click did (same height, then the scale just applied refitted to it).
    if lbFrame._lbBuiltHidden then
        lbFrame._lbBuiltHidden = nil
        FitLeaderboardFrameHeight()
    end
    -- A reopened window repaints every list in full (PaintView's skip starts afresh).
    LbPerf.paintGen = LbPerf.paintGen + 1
    -- Ouverture manuelle : repartir du haut ; refresh sync visibles : conserver le scroll.
    ResetLeaderboardScrollPositions()
    lbRefreshPending = false
    lbRefreshToken = lbRefreshToken + 1
    if Overlord.PlayPanelOpenSound then Overlord:PlayPanelOpenSound() end
    if Overlord.UI and Overlord.UI.ScheduleActionGridActiveRefresh then
        Overlord.UI:ScheduleActionGridActiveRefresh()
    end
    self:Refresh()
    lbRefreshLastAt = GetTime()
end

function Overlord.LeaderboardUI:Hide()
    if lbFrame and lbFrame:IsShown() and Overlord.PlayPanelCloseSound then
        Overlord:PlayPanelCloseSound()
    end
    if lbFrame then lbFrame:Hide() end
    LbPerf.paintGen = LbPerf.paintGen + 1
    lbRefreshPending = false
    lbRefreshToken = lbRefreshToken + 1
    if Overlord.UI and Overlord.UI.ScheduleActionGridActiveRefresh then
        Overlord.UI:ScheduleActionGridActiveRefresh()
    end
end

function Overlord.LeaderboardUI:Toggle()
    if lbFrame and lbFrame:IsShown() then
        self:Hide()
    else
        self:Show()
    end
end

function Overlord.LeaderboardUI:IsShown()
    return lbFrame ~= nil and lbFrame:IsShown()
end

function Overlord.LeaderboardUI:RequestRefresh()
    if not self:IsShown() then return end
    if lbRefreshPending then return end
    local now = GetTime()
    lbRefreshPending = true
    lbRefreshToken = lbRefreshToken + 1
    local token = lbRefreshToken
    -- Debounce aussi le premier paquet d'une rafale. L'ancien chemin le rendait tout de suite,
    -- puis reconstruisait le classement toutes les 350 ms pendant un SR/LK/LC massif.
    local earliest = math.max(now + LB_REFRESH_DEBOUNCE,
        lbRefreshLastAt + LB_REFRESH_MIN_INTERVAL)
    local delay = math.max(0.01, earliest - now)
    C_Timer.After(delay, function()
        if token ~= lbRefreshToken then return end
        lbRefreshPending = false
        if not Overlord.LeaderboardUI or not Overlord.LeaderboardUI:IsShown() then return end
        lbRefreshLastAt = GetTime()
        Overlord.LeaderboardUI:Refresh()
    end)
end

-- Rafraichissement sans ouvrir le panneau (nameplates / sync)
local lastRefreshIfVisibleAt = 0
local REFRESH_IF_VISIBLE_INTERVAL = 4
local refreshIfVisiblePending = false

function Overlord.LeaderboardUI:RefreshIfVisible()
    -- Les appels de cette voie viennent des registres secondaires (GK/OP/ressources/bounty).
    -- Invalider meme panneau ferme : sinon une mutation recue entre Hide et Show pouvait
    -- reutiliser pendant 30 s la liste de sites construite avant la mutation.
    -- A mutation no longer cancels the running build (during an assault, one came every
    -- 2 s, before any build could finish, and the lists stayed frozen): it marks the
    -- lists dirty, and the build that finishes is followed by a fresh one. The old lists
    -- stay shown meanwhile; the dirty flag still bypasses the 30 s TTL.
    lbVolatileLists.revision = lbVolatileLists.revision + 1
    lbVolatileLists.dirty = true
    if not self:IsShown() then return end
    local now = GetTime()
    local elapsed = now - lastRefreshIfVisibleAt
    if lastRefreshIfVisibleAt == 0 or elapsed >= REFRESH_IF_VISIBLE_INTERVAL then
        lastRefreshIfVisibleAt = now
        self:RequestRefresh()
        return
    end
    -- Conserver le throttle 4 s, mais ne jamais perdre le dernier etat d'une rafale
    -- GK/GH/LO/LOC : un seul rendu trailing suffit pour afficher le registre converge.
    if refreshIfVisiblePending then return end
    refreshIfVisiblePending = true
    C_Timer.After(math.max(0.01, REFRESH_IF_VISIBLE_INTERVAL - elapsed), function()
        refreshIfVisiblePending = false
        local ui = Overlord.LeaderboardUI
        if not ui or not ui:IsShown() then return end
        lastRefreshIfVisibleAt = GetTime()
        ui:RequestRefresh()
    end)
end

-- What the all-time window (LifetimeUI.lua) takes from this one, to look and scroll the same.
Overlord.LeaderboardUI.Kit = {
    Palette = GetPalette, Crest = LbCrestMarkup, SubPanel = CreateOfficialSubPanel,
    Backdrop = ApplyOfficialFrameBackdrop, HeaderColor = ApplyOfficialHeaderColor, KillColumns = GetKillLayoutSegments,
    Indicators = CreateScrollIndicators, Rail = AttachCleanScrollRail, ShowIndicators = UpdateLeaderboardScrollIndicator,
    Extent = SetLeaderboardScrollExtent, Window = GetVirtualRowWindow, PrepareRow = PrepareVirtualRow,
    HideUnused = HideUnusedVirtualRows, RingRow = LbPerf.RingRow, Glow = ApplyLbRowGlow, Secondary = SetSecondaryTextColor,
    RaceIcon = SetRaceIcon, ClassIcon = SetClassIcon, ClassColor = GetClassColor, Truncate = TruncateTextToWidth,
    MEDALS = MEDAL_COLORS, CRESTS = LB_CREST, SIDES = SitesWeek.RGB, KEYART = LB_KEYART,
    MAIN_W = LB_MAIN_W, GUILD_W = LB_GUILD_KILLS_W, COL_GAP = LB_COL_GAP, PAD = LB_FRAME_PAD, HEADER_H = LB_HEADER_H,
    KILL_ROW_H = KILL_ROW_HEIGHT, GUILD_ROW_H = GUILD_ROW_HEIGHT, BOOST = LB_SIZE_BOOST,
}

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["LeaderboardUI.lua"] = function() return { lbFrame = lbFrame, rows = rows, guildRows = guildRows, guildKeepRows = guildKeepRows, outpostRows = outpostRows, MAX_VISIBLE_KILL_ROWS = MAX_VISIBLE_KILL_ROWS, KILL_ROW_HEIGHT = KILL_ROW_HEIGHT, MAX_CAPTURE_LINES = MAX_CAPTURE_LINES, CAPTURE_ROW_HEIGHT = CAPTURE_ROW_HEIGHT, GUILD_ROW_HEIGHT = GUILD_ROW_HEIGHT, VIRTUAL_ROW_OVERSCAN = VIRTUAL_ROW_OVERSCAN, GUILD_KEEP_ICON = GUILD_KEEP_ICON, LB_MAIN_W = LB_MAIN_W, LB_GUILD_KILLS_W = LB_GUILD_KILLS_W, LB_GUILD_KEEP_W = LB_GUILD_KEEP_W, LB_OUTPOST_W = LB_OUTPOST_W, LB_COL_GAP = LB_COL_GAP, GuildRating = GuildRating, LB_FRAME_PAD = LB_FRAME_PAD, LB_SIZE_BOOST = LB_SIZE_BOOST, LB_KEYART = LB_KEYART, LB_FRAME_W = LB_FRAME_W, LB_GUILD_COL_RANK = LB_GUILD_COL_RANK, LB_GUILD_COL_NAME = LB_GUILD_COL_NAME, LB_GUILD_COL_MEMBERS = LB_GUILD_COL_MEMBERS, LB_GUILD_COL_KILLS = LB_GUILD_COL_KILLS, LB_GUILD_NAME_W = LB_GUILD_NAME_W, LB_GUILD_RANK_W = LB_GUILD_RANK_W, LB_GUILD_MEMBERS_W = LB_GUILD_MEMBERS_W, LB_GUILD_KILLS_TEXT_W = LB_GUILD_KILLS_TEXT_W, LB_GK_KEEP_LEFT = LB_GK_KEEP_LEFT, LB_GK_KEEP_NAME_W = LB_GK_KEEP_NAME_W, LB_GK_COL_KEEP = LB_GK_COL_KEEP, LB_GK_COL_GUILD = LB_GK_COL_GUILD, LB_GK_GUILD_NAME_W = LB_GK_GUILD_NAME_W, LB_OP_OUTPOST_LEFT = LB_OP_OUTPOST_LEFT, LB_OP_OUTPOST_NAME_W = LB_OP_OUTPOST_NAME_W, LB_OP_COL_OUTPOST = LB_OP_COL_OUTPOST, LB_OP_COL_GUILD = LB_OP_COL_GUILD, LB_OP_GUILD_NAME_W = LB_OP_GUILD_NAME_W, LB_OP_GUILD_COL_LEFT = LB_OP_GUILD_COL_LEFT, LB_OP_GUILD_COL_RIGHT = LB_OP_GUILD_COL_RIGHT, LB_OP_OUTPOST_NAME_MAX_W = LB_OP_OUTPOST_NAME_MAX_W, LB_GAP_SECTION = LB_GAP_SECTION, LB_GAP_HEADER = LB_GAP_HEADER, LB_ROW_PAD = LB_ROW_PAD } end
Overlord.MemoryParts["LeaderboardUI.lua#2"] = function() return { LB_KILLS_SCROLL_GUTTER = LB_KILLS_SCROLL_GUTTER, LB_KILLS_RIGHT = LB_KILLS_RIGHT, LB_CAPTURE_PANEL_W = LB_CAPTURE_PANEL_W, LB_ICON_SIZE = LB_ICON_SIZE, LB_HEADER_H = LB_HEADER_H, LB_KILL_COL_RANK_W = LB_KILL_COL_RANK_W, LB_KILL_COL_ICON_W = LB_KILL_COL_ICON_W, LB_KILL_COL_KILLS_W = LB_KILL_COL_KILLS_W, PlayerSort = PlayerSort, LB_CAPTURE_ROW_PAD = LB_CAPTURE_ROW_PAD, LB_CAPTURE_SCROLL_GUTTER = LB_CAPTURE_SCROLL_GUTTER, LB_CAPTURE_COL_ICON_W = LB_CAPTURE_COL_ICON_W, LB_CAPTURE_COL_COUNT_W = LB_CAPTURE_COL_COUNT_W, MEDAL_COLORS = MEDAL_COLORS, LB_CREST = LB_CREST, lbRefreshPending = lbRefreshPending, lbRefreshLastAt = lbRefreshLastAt, lbRefreshToken = lbRefreshToken, LB_REFRESH_MIN_INTERVAL = LB_REFRESH_MIN_INTERVAL, LB_REFRESH_DEBOUNCE = LB_REFRESH_DEBOUNCE, lbSectionsLayoutDone = lbSectionsLayoutDone, RenderKillRows = RenderKillRows, RenderGuildRows = RenderGuildRows, RenderGuildKeepRows = RenderGuildKeepRows, RenderOutpostRows = RenderOutpostRows, RenderCaptureRows = RenderCaptureRows, LbPerf = LbPerf, LbBuild = LbBuild, lbMeasureByFont = lbMeasureByFont, lbTruncateCache = lbTruncateCache, lbTruncateCacheCount = lbTruncateCacheCount, LB_TRUNCATE_CACHE_MAX = LB_TRUNCATE_CACHE_MAX, lbVolatileLists = lbVolatileLists, LB_VOLATILE_LISTS_TTL = LB_VOLATILE_LISTS_TTL, LB_VOLATILE_WORK_PER_SLICE = LB_VOLATILE_WORK_PER_SLICE, LB_VOLATILE_MS_PER_SLICE = LB_VOLATILE_MS_PER_SLICE, SCROLL_IND_UP = SCROLL_IND_UP, SCROLL_IND_DOWN = SCROLL_IND_DOWN, cachedPalette = cachedPalette, SitesWeek = SitesWeek, lastRefreshIfVisibleAt = lastRefreshIfVisibleAt, REFRESH_IF_VISIBLE_INTERVAL = REFRESH_IF_VISIBLE_INTERVAL, refreshIfVisiblePending = refreshIfVisiblePending } end
