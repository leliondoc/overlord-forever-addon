-- MapMarkers.lua - Cercles de zones sur la carte du monde
-- Overlays sur un calque visible, positions recalculees depuis le canvas.
-- Taint 12.0 : trackedMapID evite de lire WorldMapFrame.mapID (lu par GetMapID),
-- CacheCanvas() lit ScrollContainer.Child une seule fois (OnShow),
-- et le popup residuel est supprime dans Core.lua (SetAlpha(0)).
Overlord = Overlord or {}
Overlord.MapMarkers = {}
Overlord.MapMarkers._mmKeepMapActive = false

-- Cadre enfant de la carte du monde. A la manette, Blizzard accroche CreateFrame : un
-- cadre cree avec un parent situe sous une de ses fenetres ouvertes lui fait re-parcourir
-- toute la fenetre, dans l'execution de l'addon (carte figee a la premiere ouverture,
-- navigation a la manette marquee). Cree sans parent puis rattache, le cadre est le meme
-- (strate du parent, un niveau au-dessus) et ce crochet ne voit rien. Hors interface
-- manette, rien ne change. (Un champ, pas une locale : limite de 200 locales du chunk.)
function Overlord.MapMarkers.NewFrame(frameType, parent)
    if not (InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()) then
        return CreateFrame(frameType, nil, parent)
    end
    local frame = CreateFrame(frameType)
    frame:SetParent(parent)
    frame:SetFrameStrata(parent:GetFrameStrata())
    frame:SetFrameLevel(parent:GetFrameLevel() + 1)
    return frame
end

local L = Overlord.L

local overlays = {}
local pathLines = {}
-- Pools de reuse apres recreation du canvas carte : les frames/textures WoW ne sont jamais
-- garbage-collectees ; les abandonner a chaque rebuild du ScrollContainer est une fuite memoire.
local overlayFramePool = {}
local pathDotPool = {}
local overlayVisibleZoneIds = {}
local pathZoneById = {}
local pathVisibleConnIds = {}
local pathConnIdCache = {}
local ekVisibleFrontIds = {}
-- Couleur accent HUD « prochain objectif »
Overlord.MapMarkers.NEXT_OBJECTIVE_COLOR = { 0.85, 0.75, 0.45 }
-- Le calque complet suit le pan a chaque frame via une translation unique. Le zoom
-- conserve un layout borne pour respecter les icones dont la taille est fixe en pixels UI.
-- Le contenu reste cadence/event-driven : aucun parcours de pins pendant un pan.
-- Etat regroupe : MapMarkers est proche de la limite Lua 5.1 de 200 variables
-- locales par chunk, donc les drivers partagent une seule locale.
local driverState = {
    worldInterval = 0.50,
    worldDirtyInterval = 0.05,
    worldIdleInterval = 0.50,
    worldAccum = 0.05,
    worldGateSlow = false,
    forcedMinInterval = 0.25,
    forcedNotBefore = 0,
    lastContentRefreshAt = 0,
    canvasInvalidHidden = false,
    catchUpHidden = false,
    minimapIdleInterval = 0.50,
    minimapMovementActive = true,
    minimapPositionRefreshForced = true,
    -- En mouvement, un tick par quart de pixel de defilement de la minicarte (voir
    -- driverState.MinimapMovingInterval) ; vitesse lue au tick precedent (yards/s).
    minimapStepPx = 0.25,
    minimapSpeed = nil,
    minimapTurning = false,
    mapLayoutValid = false,
    mapLayoutCw = 0,
    mapLayoutCh = 0,
    mapLayoutRatio = 0,
    mapLayoutCl = 0,
    mapLayoutCt = 0,
    mapLayoutRevision = 0,
    overlaySetGen = 0,
    worldTransformValid = false,
    worldTransformCanvas = nil,
    worldTransformX = 0,
    worldTransformY = 0,
    worldTransformScale = 1,
    worldTransformZoom = 1,
    worldLayoutScale = nil,
    worldTransformW = 0,
    worldTransformH = 0,
    worldOverlayViewport = nil,
    worldLayoutPending = false,
    hoverAccum = 0,
}
local OVERLAY_REFRESH_INTERVAL = 0.50
-- Les rafales sync/UI peuvent appeler RequestOverlayRefresh des dizaines de fois
-- dans la meme seconde. Le contenu lourd est sale immediatement, mais ne peut etre
-- repeint plus de 4 fois/s ; le pan est independant et le zoom reste borne a 20 Hz.
local overlayRefreshAccum = 0
local overlayRefreshForced = false
-- Empreinte layout carte mise en cache sous forme de NOMBRES (pas de string).
-- La carte monde appelle MapLayoutChanged ~60x/s tant qu'elle est ouverte : formater une
-- string (string.format) a chaque frame creait une allocation/sec = pression GC inutile.
-- On compare directement les composantes numeriques, avec la meme quantification qu'avant
-- (cw/ch entiers, ratio a 3 decimales, coords snappees au demi-pixel) pour un comportement
-- strictement identique (pas de faux "layout change" du au jitter float du ratio).
-- Arrondi demi-pixel pour stabiliser layout et pins carte
local function SnapMapPinCoord(v)
    return math.floor((tonumber(v) or 0) * 2 + 0.5) / 2
end

-- Empreinte layout carte (zoom/dezoom/pan) : invalide quand le canvas ou son echelle bouge.
local function ResetMapLayoutKey()
    driverState.mapLayoutValid = false
end

local function MapLayoutChanged(canvas, parent)
    if not canvas then return false end
    local cw, ch = canvas:GetWidth(), canvas:GetHeight()
    if not cw or cw == 0 then return false end
    local rawCs = canvas:GetEffectiveScale()
    local rawPs = parent and parent:GetEffectiveScale()
    local cl, ct = canvas:GetLeft(), canvas:GetTop()
    local pl, pt = parent and parent:GetLeft(), parent and parent:GetTop()
    -- Exact readings, before any rounding: every input of a front circle's placement
    -- (PlaceWorldMapCircleOverlay). A pass that sees the same ones in this frame (geomAt)
    -- keeps each circle where it is (UpdateOverlayLayout).
    local st = driverState
    if st.geomCw ~= cw or st.geomCh ~= ch or st.geomCs ~= rawCs or st.geomPs ~= rawPs
        or st.geomCl ~= cl or st.geomCt ~= ct or st.geomPl ~= pl or st.geomPt ~= pt
        or st.geomCanvas ~= canvas or st.geomParent ~= parent then
        st.geomCw, st.geomCh, st.geomCs, st.geomPs = cw, ch, rawCs, rawPs
        st.geomCl, st.geomCt, st.geomPl, st.geomPt = cl, ct, pl, pt
        st.geomCanvas, st.geomParent = canvas, parent
        st.geomSerial = (st.geomSerial or 0) + 1
    end
    st.geomAt = GetTime()
    local cs = rawCs or 1
    local ps = rawPs or 1
    -- Ratio quantifie a 3 decimales (equivalent de l'ancien %.3f) : sinon le jitter float
    -- de cs/ps declencherait un layout change a chaque frame.
    local ratio = (ps > 0) and (cs / ps) or 1
    ratio = math.floor(ratio * 1000 + 0.5) / 1000
    cw = math.floor(cw + 0.5)
    ch = math.floor(ch + 0.5)
    -- Comparer le decalage RELATIF, pas les positions absolues : le calque racine
    -- suit maintenant le canvas. Pendant un pan leurs deux GetLeft/GetTop bougent,
    -- mais leur geometrie interne reste identique et aucun enfant ne doit etre relaye.
    local offsetX, offsetY = 0, 0
    if cl and ct and pl and pt then
        offsetX = SnapMapPinCoord(((cl * cs) - (pl * ps)) / ps)
        offsetY = SnapMapPinCoord(((ct * cs) - (pt * ps)) / ps)
    end
    if driverState.mapLayoutValid
        and driverState.mapLayoutCw == cw and driverState.mapLayoutCh == ch
        and driverState.mapLayoutRatio == ratio
        and driverState.mapLayoutCl == offsetX and driverState.mapLayoutCt == offsetY then
        return false
    end
    driverState.mapLayoutValid = true
    driverState.mapLayoutCw, driverState.mapLayoutCh, driverState.mapLayoutRatio =
        cw, ch, ratio
    driverState.mapLayoutCl, driverState.mapLayoutCt = offsetX, offsetY
    driverState.mapLayoutRevision = driverState.mapLayoutRevision + 1
    return true
end

function Overlord.MapMarkers:WorldMapNeedsPeriodicContentRefresh(mapID)
    local front = Overlord.MapMarkers and Overlord.MapMarkers._renderFront
    for _, zone in ipairs((front and front.zones) or {}) do
        if zone.status == "in_progress" or zone.isHolding then
            return true
        end
    end
    if front and Overlord.Zones and Overlord.Zones.IsOnVictoryCooldown then
        local onCooldown = Overlord.Zones:IsOnVictoryCooldown(front.id, true)
        if onCooldown then return true end
    end
    if mapID and Overlord.Zones then
        if Overlord.Zones:IsMineMapID(mapID) then
            return true
        end
    end
    local gk = Overlord.GuildKeep
    if mapID and gk and gk.ResolveSiteByMapID and gk:ResolveSiteByMapID(mapID)
        and gk.HasTimeSensitiveMaintenance and gk:HasTimeSensitiveMaintenance() then
        return true
    end
    local outpost = Overlord.Outpost
    if mapID and outpost and outpost.ResolveSiteByMapID and outpost.GetState then
        local site = outpost:ResolveSiteByMapID(mapID)
        local st = site and outpost:GetState(site.siteKey)
        if st and (st.status == "in_progress" or st.isHolding or st.holdAuthorityLocal) then
            return true
        end
    end
    return Overlord.IsInCatchUpPhase and Overlord:IsInCatchUpPhase() or false
end

-- Le contenu statique est evenementiel (RequestOverlayRefresh). Le rythme 2 Hz
-- reste uniquement pour les captures, treves et phases dont le texte evolue avec le temps.
local function ShouldRefreshWorldMapOverlays(elapsed, mapID)
    local now = GetTime()
    local need = overlayRefreshForced and now >= driverState.forcedNotBefore
    overlayRefreshAccum = overlayRefreshAccum + (elapsed or 0)
    if overlayRefreshAccum >= OVERLAY_REFRESH_INTERVAL then
        overlayRefreshAccum = 0
        need = need or Overlord.MapMarkers:WorldMapNeedsPeriodicContentRefresh(mapID)
    end
    if need then
        overlayRefreshForced = false
        driverState.lastContentRefreshAt = now
        return true
    end
    return false
end
local ZONE_TEXT_GOLD_R, ZONE_TEXT_GOLD_G, ZONE_TEXT_GOLD_B = 0.85, 0.75, 0.45
local DOMINANCE_THRESHOLD = 0.8
local resolvedEKMapID = nil
local resolvedKalimdorMapID = nil
local cachedCanvas = nil
-- Mode overlays carte monde (SetWorldMapOverlayMode dans MapMarkersKeep.lua)
local cachedOverlayParent = nil
local worldOverlayParent = nil
local catchUpBanner = nil
-- Cache "playerOnFront" pour la banniere catch-up : invariant quasi tout le temps frame a frame ;
-- recalcule uniquement au rythme contentRefresh au lieu de C_Map.GetBestMapForUnit a 60 Hz.
local cachedPlayerOnFrontFrontId = nil
local cachedPlayerOnFront = false
local cachedCatchUpAt = 0
local cachedCatchUpValue = false
local CATCHUP_CACHE_TTL = 0.75
-- Cache IsEKMap / IsKalimdorMap pour le mapID affiche (walk parent coutueux).
local continentProbeMapID = nil
local continentProbeIsEK = false
local continentProbeIsKal = false
local continentProbeEKValid = false
local continentProbeKalValid = false
-- Evite HideAll* a chaque layoutChanged (~60 Hz) tant que les overlays restent masques carte ouverte.
local worldMapOverlaysHidden = false
-- Un canvas invalide peut persister plusieurs frames pendant un chargement. Les couches
-- sont masquees une seule fois, puis le driver ne fait que retenter la recuperation.
-- Chromie Time / Party Sync peut rester actif longtemps : ne pas retraverser tous les
-- overlays a chaque tick tant que le mode catch-up ne change pas.

local function HideAllOverlordWorldMapContent()
    Overlord.MapMarkers:SetWorldMapOverlayMode("none")
    Overlord.MapMarkers._renderFront = nil
    Overlord.MapMarkers:HideAllOverlays()
    Overlord.MapMarkers:HideEKDominance()
    if Overlord.MapMarkers.HideMineOverlays then
        Overlord.MapMarkers:HideMineOverlays()
    end
    if Overlord.MapMarkers.HideEKGoldMinePins then
        Overlord.MapMarkers:HideEKGoldMinePins()
    end
    if Overlord.MapMarkers.HideProjectedOutpostPins then
        Overlord.MapMarkers:HideProjectedOutpostPins()
    end
    if Overlord.GeneralMap and Overlord.GeneralMap.HideWorld then
        Overlord.GeneralMap:HideWorld()
    end
    if Overlord.MapMarkers.HideCatchUpBanner then
        Overlord.MapMarkers:HideCatchUpBanner()
    end
end

-- Mode compact (1.8.2) : le nom du point est ecrit dans son cercle, le long du bord
-- interieur, une lettre par FontString tournee, avec la police et la couleur du
-- statut (« Alliance », « Capitale »). Il part du haut ; un nom trop long pour l'arc
-- du haut continue sur l'arc du bas, coupe entre deux mots (comme sur un sceau).
-- Pendant la synchronisation du login, le statut (« SYNCING ») occupe l'arc du bas.
-- Si rien ne tient dans le cercle meme en reduisant la police, le nom passe contre
-- le bord, a l'exterieur. Le survol et une prise en cours affichent le bandeau a la
-- place (voir IsZoneLabelShown).
-- Pendant un zoom anime la taille des cercles change vingt fois par seconde. Les
-- lettres sont posees dans un cadre centre sur le cercle et le suivent sans
-- disparaitre (les masquer les faisait sautiller) : tant que la taille de police ne
-- change pas, elles sont seulement deplacees a leur place exacte (ni police ni
-- mesure) ; quand elle change, le cadre est mis a l'echelle (un appel par point). Le
-- trace exact est refait une fois, SETTLE secondes apres le dernier changement
-- (SettleZoneArcs).
local ZoneArc = { TOP_SWEEP = math.rad(200), HALF_SWEEP = math.rad(165), WIDE_SWEEP = math.rad(300),
    OUT_SWEEP = math.rad(210), FULL_SWEEP = math.rad(340), SHRINK = { 1, 0.85, 0.72 }, SETTLE = 0.15,
    MIN_ZOOM = 0.25, MAX_ZOOM = 4,
    -- Largeur de chaque caractere par taille de police, mesuree une fois (la police
    -- est la meme pour toute la session) : essayer une taille plus petite, ou
    -- retracer apres un zoom, ne refait ni texte ni mesure.
    widths = {} }

-- 2.3.2 : mode « cercles seuls » : le nom d'un point n'est plus ecrit dans son cercle (son
-- bandeau reste au survol et pendant une prise) ; la reserve d'une mine reste ecrite.
local function ZoneArcNamesHidden()
    local config = OverlordDB and OverlordDB.config
    return config ~= nil and config.mapCircleNamesHidden == true
end

function ZoneArc.Hide(overlay)
    if not overlay or overlay._olArcKey == nil then return end
    local glyphs = overlay.arcGlyphs
    if glyphs then
        for i = 1, #glyphs do
            local glyph = glyphs[i]
            if glyph._olShown then
                glyph:Hide()
                glyph._olShown = nil
            end
        end
    end
    overlay._olArcKey = nil
end

-- Cadre des lettres : un point au centre du cercle, dont l'echelle suit le zoom.
function ZoneArc.Holder(overlay)
    local holder = overlay.arcFrame
    if not holder then
        holder = Overlord.MapMarkers.NewFrame("Frame", overlay)
        holder:SetSize(1, 1)
        holder:SetPoint("CENTER", overlay, "CENTER", 0, 0)
        overlay.arcFrame = holder
    end
    return holder
end

-- Meme police et meme taille que le statut sous le bandeau (UpdateOverlayLayout), au
-- demi-point pres.
function ZoneArc.FontSize(labelDiameter)
    return math.floor(math.max(7, math.min(18, labelDiameter * 0.10)) * 2 + 0.5) / 2
end

-- 2.0.3: on a light circle (a point to attack, a mine) the letters take the dark brown of
-- the banner titles (ZONE_TITLE_PARCHMENT, declared further down): dark = overlay._olArcDark.
ZoneArc.DARK = { 0.192, 0.051, 0.008 }

function ZoneArc.SetFont(glyph, font, size, dark)
    dark = dark and true or false
    if glyph._olSize == size and glyph._olDark == dark then return end
    if glyph._olSize ~= size then glyph:SetFont(font, size, "") end
    if dark then
        glyph:SetTextColor(ZoneArc.DARK[1], ZoneArc.DARK[2], ZoneArc.DARK[3])
    else
        glyph:SetTextColor(ZONE_TEXT_GOLD_R, ZONE_TEXT_GOLD_G, ZONE_TEXT_GOLD_B)
    end
    glyph:SetShadowColor(0, 0, 0, 0)
    glyph._olSize, glyph._olDark = size, dark
end

-- Lettres de text dans glyphs[first...] et leurs largeurs a la taille size ; rend le
-- dernier indice. La police de chaque lettre est posee par put(), a la taille retenue.
function ZoneArc.Letters(overlay, text, first, font, size, widths, spaces)
    local glyphs = overlay.arcGlyphs
    local holder = ZoneArc.Holder(overlay)
    local known = ZoneArc.widths[size]
    if not known then
        known = {}
        ZoneArc.widths[size] = known
    end
    local index = first - 1
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        index = index + 1
        local glyph = glyphs[index]
        if not glyph then
            glyph = holder:CreateFontString(nil, "OVERLAY")
            glyph:SetShadowOffset(0, 0)
            ZoneArc.SetFont(glyph, font, size, overlay._olArcDark)
            glyphs[index] = glyph
        end
        if glyph._olChar ~= ch then
            glyph:SetText(ch)
            glyph._olChar = ch
        end
        local width = known[ch]
        if not width then
            -- Mesuree sur la lettre elle-meme, a cette taille ; put() lui rend la sienne.
            ZoneArc.SetFont(glyph, font, size, overlay._olArcDark)
            width = glyph:GetStringWidth() or 0
            if width > 0 then known[ch] = width end
        end
        if ch == " " then
            width = size * 0.3
            if spaces then spaces[#spaces + 1] = index end
        end
        widths[index] = width
    end
    return index
end

-- State of the trace in progress, read by the helpers below instead of closures: a zoom
-- step that re-places a name allocates no function and no table. Place is never
-- re-entered (Letters does not call it), so one scratch table is enough.
ZoneArc.S = { widths = {}, spaces = {} }

-- Letters of the name (and status) at base x scale, their widths in S.widths.
function ZoneArc.Measure(scale)
    local s = ZoneArc.S
    local size = math.max(6, math.floor(s.base * scale * 2 + 0.5) / 2)
    s.size = size
    s.gap = size * 0.06
    -- Plain arrays, emptied in place (fresh tables before).
    local widths, spaces = s.widths, s.spaces
    for i = #widths, 1, -1 do widths[i] = nil end
    for i = #spaces, 1, -1 do spaces[i] = nil end
    s.count = ZoneArc.Letters(s.overlay, s.name, 1, s.font, size, s.widths, s.spaces)
    s.last = s.status and ZoneArc.Letters(s.overlay, s.status, s.count + 1, s.font, size, s.widths) or s.count
end

function ZoneArc.Span(first, to)
    local s = ZoneArc.S
    local widths = s.widths
    local total = s.gap * (to - first)
    for i = first, to do total = total + widths[i] end
    return total
end

function ZoneArc.Put(glyph, x, y, rotation)
    local s = ZoneArc.S
    ZoneArc.SetFont(glyph, s.font, s.size, s.overlay._olArcDark)
    if glyph._olAnchor ~= "CENTER" then
        glyph:ClearAllPoints()
        glyph._olAnchor = "CENTER"
    end
    glyph:SetPoint("CENTER", s.holder, "CENTER", x, y)
    glyph:SetRotation(rotation)
    if not glyph._olShown then
        glyph:Show()
        glyph._olShown = true
    end
    glyph._olPass = s.pass
end

-- Arc du haut : lu de gauche a droite, le haut des lettres vers le bord.
function ZoneArc.Top(first, to, radius)
    local s = ZoneArc.S
    local widths, glyphs, gap = s.widths, s.glyphs, s.gap
    local angle = -ZoneArc.Span(first, to) / (2 * radius)
    for i = first, to do
        local middle = angle + widths[i] / (2 * radius)
        ZoneArc.Put(glyphs[i], radius * math.sin(middle), radius * math.cos(middle), -middle)
        angle = angle + (widths[i] + gap) / radius
    end
end

-- Arc du bas : lu de gauche a droite aussi, le haut des lettres vers le centre.
function ZoneArc.Bottom(first, to, radius)
    local s = ZoneArc.S
    local widths, glyphs, gap = s.widths, s.glyphs, s.gap
    local angle = -ZoneArc.Span(first, to) / (2 * radius)
    for i = first, to do
        local middle = angle + widths[i] / (2 * radius)
        ZoneArc.Put(glyphs[i], radius * math.sin(middle), -radius * math.cos(middle), middle)
        angle = angle + (widths[i] + gap) / radius
    end
end

-- Pose les lettres du nom (et du statut). Rend true quand le nom tient dans le cercle
-- a sa taille normale : un zoom peut alors le retracer sans toucher aux polices.
function ZoneArc.Place(overlay, holder, glyphs, snapD, name, status, base, pass)
    local s = ZoneArc.S
    s.overlay, s.holder, s.glyphs, s.name, s.status, s.base, s.pass =
        overlay, holder, glyphs, name, status, base, pass
    s.font = Overlord.UI.ResolveLocalizedFontPath(GameFontNormalSmall, "Fonts\\FRIZQT__.TTF")
    local font = s.font
    local span, top, bottom = ZoneArc.Span, ZoneArc.Top, ZoneArc.Bottom
    local spaces = s.spaces
    ZoneArc.Measure(1)
    local count, size, last = s.count, s.size, s.last
    if count == 0 then return false end
    if not glyphs[1].SetRotation then
        -- Client sans rotation de texte : le nom reste droit, en haut du cercle.
        local glyph = glyphs[1]
        ZoneArc.SetFont(glyph, font, size, overlay._olArcDark)
        glyph:SetText(name)
        glyph._olChar = nil
        glyph:ClearAllPoints()
        glyph._olAnchor = "TOP"
        glyph:SetPoint("TOP", holder, "CENTER", 0, snapD * 0.5 - 2)
        if not glyph._olShown then
            glyph:Show()
            glyph._olShown = true
        end
        glyph._olPass = pass
        return false
    end
    for index, scale in ipairs(ZoneArc.SHRINK) do
        if scale ~= 1 then
            ZoneArc.Measure(scale)
            count, size, last = s.count, s.size, s.last
        end
        local inside = snapD * 0.5 - 1 - size * 0.5
        if inside > size then
            local whole = span(1, count) / inside
            local cut = nil
            if whole > ZoneArc.TOP_SWEEP and not status then
                -- Haut puis bas : la coupe qui laisse les deux moities les plus proches.
                local best = nil
                for _, at in ipairs(spaces) do
                    if at > 1 and at < count then
                        local longest = math.max(span(1, at - 1), span(at + 1, count)) / inside
                        if longest <= ZoneArc.HALF_SWEEP and (not best or longest < best) then best, cut = longest, at end
                    end
                end
            end
            local fits = whole <= ZoneArc.TOP_SWEEP or cut ~= nil
                or (not status and #spaces == 0 and whole <= ZoneArc.WIDE_SWEEP)
            if fits and status and span(count + 1, last) / inside > ZoneArc.HALF_SWEEP then fits = false end
            if fits then
                if cut then
                    top(1, cut - 1, inside)
                    bottom(cut + 1, count, inside)
                else
                    top(1, count, inside)
                end
                if status then bottom(count + 1, last, inside) end
                return index == 1
            end
        end
    end
    -- Rien ne tient dans le cercle : contre le bord, a l'exterieur (trace a 1,08 fois
    -- le diametre), sur un arc ou deux arcs l'un au-dessus de l'autre.
    ZoneArc.Measure(1)
    count, size, last = s.count, s.size, s.last
    local inner = snapD * 0.54 + 1 + size * 0.5
    local outer = inner + size * 1.05
    local cut = nil
    if span(1, count) / inner > ZoneArc.OUT_SWEEP then
        local best = nil
        for _, at in ipairs(spaces) do
            if at > 1 and at < count then
                local longest = math.max(span(1, at - 1) / outer, span(at + 1, count) / inner)
                if not best or longest < best then best, cut = longest, at end
            end
        end
    end
    if status then
        -- Le statut reste dans le cercle, sur l'arc du bas, s'il y tient.
        local inside = snapD * 0.5 - 1 - size * 0.5
        if inside > size and span(count + 1, last) / inside <= ZoneArc.TOP_SWEEP then
            bottom(count + 1, last, inside)
        end
    end
    if cut then
        if span(1, cut - 1) / outer <= ZoneArc.FULL_SWEEP and span(cut + 1, count) / inner <= ZoneArc.FULL_SWEEP then
            top(1, cut - 1, outer)
            top(cut + 1, count, inner)
        end
    elseif span(1, count) / inner <= ZoneArc.FULL_SWEEP then
        top(1, count, inner)
    end
    return false
end

function ZoneArc.Layout(overlay, snapD, labelDiameter, shown)
    -- _olArcName: a text of its own instead of the point's name (a mine's reserve).
    local name = shown and (overlay._olArcName
        or (overlay.zone and not ZoneArcNamesHidden() and overlay.zone.name)) or nil
    if type(name) ~= "string" or name == "" or not snapD or not labelDiameter then
        ZoneArc.Hide(overlay)
        return
    end
    local status = overlay._olArcStatus
    if type(status) ~= "string" or status == "" then status = nil end
    local base = ZoneArc.FontSize(labelDiameter)
    local dark = overlay._olArcDark and true or false
    local holder = ZoneArc.Holder(overlay)
    if overlay._olArcScaled then
        holder:SetScale(1)
        overlay._olArcScaled = nil
    end
    -- Same trace: compared field by field, so a zoom step builds no key string.
    if overlay._olArcKey ~= nil and overlay._olArcKeyName == name and overlay._olArcD == snapD
        and overlay._olArcBase == base and overlay._olArcKeyStatus == status
        and overlay._olArcKeyDark == dark then
        return
    end
    local key = true
    local glyphs = overlay.arcGlyphs
    if not glyphs then glyphs = {}; overlay.arcGlyphs = glyphs end
    local pass = (overlay._olArcPass or 0) + 1
    overlay._olArcPass = pass
    overlay._olArcKey, overlay._olArcD, overlay._olArcBase = key, snapD, base
    overlay._olArcKeyName, overlay._olArcKeyStatus, overlay._olArcKeyDark = name, status, dark
    overlay._olArcPlain = ZoneArc.Place(overlay, holder, glyphs, snapD, name, status, base, pass) == true
    -- Les lettres d'un trace precedent qui n'ont pas ete reposees disparaissent.
    for i = 1, #glyphs do
        local glyph = glyphs[i]
        if glyph._olShown and glyph._olPass ~= pass then
            glyph:Hide()
            glyph._olShown = nil
        end
    end
end

-- Zoom en cours : les lettres deja tracees restent sur leur cercle.
function ZoneArc.Rescale(overlay, snapD, labelDiameter, shown)
    if not shown then
        ZoneArc.Hide(overlay)
        return
    end
    if not snapD or snapD <= 0 or not labelDiameter then return end
    local laidOut = overlay._olArcD
    local ratio = overlay._olArcKey ~= nil and laidOut and laidOut > 0 and snapD / laidOut or nil
    if not ratio or ratio < ZoneArc.MIN_ZOOM or ratio > ZoneArc.MAX_ZOOM
        or (overlay._olArcPlain and ZoneArc.FontSize(labelDiameter) == overlay._olArcBase) then
        -- Trace exact : pour un nom pas encore trace (fin d'un survol pendant le zoom)
        -- ou trop loin de la taille tracee, une fois ; avec la meme police, il ne
        -- fait que deplacer les lettres.
        ZoneArc.Layout(overlay, snapD, labelDiameter, true)
        return
    end
    overlay.arcFrame:SetScale(ratio)
    overlay._olArcScaled = true
end
Overlord.MapMarkers.LayoutZoneArcName, Overlord.MapMarkers.HideZoneArcName = ZoneArc.Layout, ZoneArc.Hide
Overlord.MapMarkers.RescaleZoneArc = ZoneArc.Rescale

local function HideZoneOverlayText(ov)
    if not ov then return end
    ZoneArc.Hide(ov)
    ov._olPaintValid = false
    ov._olRibbonKey = nil
    if ov.titleRibbonLeft then ov.titleRibbonLeft:Hide() end
    if ov.titleRibbonMid then ov.titleRibbonMid:Hide() end
    if ov.titleRibbonRight then ov.titleRibbonRight:Hide() end
    if ov.titleBg then ov.titleBg:Hide() end
    if ov.text then ov.text:Hide() end
    if ov.subtext then ov.subtext:Hide() end
    if ov.subtext2 then ov.subtext2:Hide() end
    ov._olHover = nil
    if Overlord.MapMarkers._compactHover == ov then
        Overlord.MapMarkers._compactHover = nil
        Overlord.MapMarkers:ShowPointHolder(nil)
    end
end

-- Ruban d'en-tete des options Warboard (PlayerChoice : UI-Frame-%s-Ribbon).
local ZONE_RIBBON_ATLAS = "UI-Frame-Neutral-Ribbon"
-- Police + marron natifs Warboard (PlayerChoiceNormalOptionTemplate / kit Horde).
local ZONE_TITLE_FONT = "Fonts\\FRIZQT__.TTF"
local ZONE_TITLE_PARCHMENT_R, ZONE_TITLE_PARCHMENT_G, ZONE_TITLE_PARCHMENT_B = 0.192, 0.051, 0.008
do
    if SystemFont_Med3 and SystemFont_Med3.GetFont then
        local path = SystemFont_Med3:GetFont()
        if path then ZONE_TITLE_FONT = path end
    end
    ZONE_TITLE_FONT = Overlord.UI.ResolveLocalizedFontPath(SystemFont_Med3, ZONE_TITLE_FONT)
end

local function InitZoneTitleRibbon(overlay)
    local bg = overlay.titleBg
    if not bg then return false end
    if overlay._olRibbonInit then return overlay._olRibbonOk end
    overlay._olRibbonInit = true
    local ok = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(ZONE_RIBBON_ATLAS) ~= nil
    if ok then
        bg:SetAtlas(ZONE_RIBBON_ATLAS, false)
        bg:SetVertexColor(1, 1, 1, 1)
    end
    overlay._olRibbonOk = ok and true or false
    return overlay._olRibbonOk
end

-- Coupe le nom en 1 ou 2 lignes equilibrees (jamais 3).
local function FormatZoneTitleTwoLines(text, rawName)
    if not text or not rawName or rawName == "" then return rawName, 0, 0 end
    local fontPath, titleSz, fontFlags = text:GetFont()
    -- Glyphs are drawn at size x effective scale: a maximise or UI scale change can move
    -- the measured width, so the scale is part of the key.
    local fmtScale = math.floor((text:GetEffectiveScale() or 1) * 1000 + 0.5)
    -- Same name in the same font: reuse the split already measured on this string
    -- (otherwise every zoom step measured it all again).
    if text._olFmtRaw == rawName and text._olFmtSz == titleSz and text._olFmtSz ~= nil
        and text._olFmtFont == fontPath and text._olFmtFlags == fontFlags
        and text._olFmtScale == fmtScale then
        if text:GetText() ~= text._olFmtText then text:SetText(text._olFmtText) end
        text:SetWidth(math.max(1, math.ceil(text._olFmtTw)))
        return text._olFmtText, text._olFmtTw, text._olFmtTh
    end
    local fmtSz = titleSz
    local name = rawName:gsub("[\r\n]+", " "):gsub("%s+", " ")
    name = name:match("^%s*(.-)%s*$") or name
    text:SetJustifyH("CENTER")
    text:SetJustifyV("MIDDLE")
    text:SetWordWrap(false)
    text:SetNonSpaceWrap(false)
    -- Largeur large pour mesurer sans troncature (SetWidth(0) coupe le texte).
    text:SetWidth(400)
    text:SetText(name)
    local fullW = text:GetStringWidth() or 0
    titleSz = titleSz or 12
    -- Au-dela de ca, on passe a 2 lignes.
    local oneLineMax = math.max(110, math.floor(titleSz * 12.5 + 0.5))
    local formatted = name
    if fullW > oneLineMax then
        local words = {}
        for w in name:gmatch("%S+") do
            words[#words + 1] = w
        end
        if #words >= 2 then
            local bestI, bestScore = 1, math.huge
            for i = 1, #words - 1 do
                local line1 = table.concat(words, " ", 1, i)
                local line2 = table.concat(words, " ", i + 1, #words)
                text:SetText(line1)
                local w1 = text:GetStringWidth() or 0
                text:SetText(line2)
                local w2 = text:GetStringWidth() or 0
                local score = math.abs(w1 - w2) + math.max(w1, w2) * 0.08
                if score < bestScore then
                    bestScore = score
                    bestI = i
                end
            end
            formatted = table.concat(words, " ", 1, bestI) .. "\n" .. table.concat(words, " ", bestI + 1, #words)
        end
    end
    local tw = 0
    if formatted:find("\n", 1, true) then
        local line1, line2 = formatted:match("^(.-)\n(.*)$")
        text:SetText(line1 or "")
        local w1 = text:GetStringWidth() or 0
        text:SetText(line2 or "")
        local w2 = text:GetStringWidth() or 0
        tw = math.max(w1, w2)
    else
        text:SetText(formatted)
        tw = text:GetStringWidth() or fullW
    end
    text:SetWidth(math.max(1, math.ceil(tw)))
    text:SetText(formatted)
    local th = text:GetStringHeight() or 0
    -- An empty measure (font not ready yet) is not kept: measured again next call.
    if tw > 0 and th > 0 and fmtSz then
        text._olFmtRaw, text._olFmtSz = rawName, fmtSz
        text._olFmtFont, text._olFmtFlags, text._olFmtScale = fontPath, fontFlags, fmtScale
        text._olFmtText, text._olFmtTw, text._olFmtTh = formatted, tw, th
    end
    return formatted, tw, th
end

-- 1.8.2 : compact par defaut (le nom suit le cercle) ; les bandeaux sont le choix du
-- joueur (bouton du coin de la carte, filtres, options, /ov map). Voir aussi
-- ApplyCompactDefaultOnce : tout le monde repart en compact une fois.
local function ShouldShowMapZoneTitles()
    return OverlordDB ~= nil and OverlordDB.config ~= nil and OverlordDB.config.showMapZoneTitles == true
end

-- Mode compact (noms decoches) : un point de front garde son cercle, son icone et
-- son nom ecrit dans le cercle ; ruban et statut reviennent au survol et pendant une
-- prise (« SYNCING » reste ecrit dans le cercle pendant la synchronisation, sauf en mode
-- « cercles seuls » : rien d'ecrit dans le cercle, le bandeau au survol le dit).
local function IsZoneLabelShown(overlay)
    if ShouldShowMapZoneTitles() or overlay._olHover then return true end
    local zone = overlay.zone
    return zone ~= nil and zone.status == "in_progress"
end

local function LayoutZoneTitleRibbon(overlay, showTitle)
    local bg = overlay and overlay.titleBg
    local text = overlay and overlay.text
    if overlay.titleRibbonLeft then overlay.titleRibbonLeft:Hide() end
    if overlay.titleRibbonMid then overlay.titleRibbonMid:Hide() end
    if overlay.titleRibbonRight then overlay.titleRibbonRight:Hide() end
    if showTitle == nil then showTitle = ShouldShowMapZoneTitles() end
    if not showTitle then
        if text then text:Hide() end
        if bg then bg:Hide() end
        if overlay.zone then
            if overlay.subtext then overlay.subtext:Hide() end
            if overlay.subtext2 then overlay.subtext2:Hide() end
            return
        end
        -- Sans titre : recentrer le timer / statut sur le cercle.
        if overlay.subtext then
            overlay.subtext:ClearAllPoints()
            overlay.subtext:SetPoint("CENTER", overlay, "CENTER", 0, 4)
        end
        return
    end
    if not bg or not text or not text:IsShown() then
        if bg then bg:Hide() end
        return
    end
    if not InitZoneTitleRibbon(overlay) then
        bg:Hide()
        return
    end
    local rawName = (overlay.zone and overlay.zone.name)
        or (overlay.resource and overlay.resource.name)
        or text:GetText() or ""
    local _, tw, th = FormatZoneTitleTwoLines(text, rawName)
    if tw <= 0 or th <= 0 then
        bg:Hide()
        return
    end
    local _, titleSz = text:GetFont()
    titleSz = titleSz or 12
    -- Marge laterale genereuse : les plis du ruban mangent beaucoup plus que leur bord visible.
    local h = math.max(26, math.floor(th + titleSz * 1.25 + 0.5))
    local sidePad = math.max(42, math.floor(h * 0.85 + 0.5))
    local w = math.floor(tw + sidePad * 2 + 0.5)
    local key = w .. ":" .. h .. ":" .. rawName
    if overlay._olRibbonKey ~= key then
        overlay._olRibbonKey = key
        bg:SetSize(w, h)
        bg:ClearAllPoints()
        bg:SetPoint("CENTER", text, "CENTER", 0, 0)
        -- Sous-titre colle sous le ruban (remonte description + icone).
        if overlay.subtext then
            overlay.subtext:ClearAllPoints()
            overlay.subtext:SetPoint("TOP", bg, "BOTTOM", 0, 4)
        end
    end
    if not bg:IsShown() then bg:Show() end
end
-- Apres instance / loading, ScrollContainer.Child peut etre recree : GetWidth()==0 jusqu'a re-cache.
local lastCanvasRecoverAt = 0
local CANVAS_RECOVER_INTERVAL = 0.45

-- SetPassThroughButtons est bloque en combat (Retail 12+) : ADDON_ACTION_BLOCKED si la carte
-- rafraichit des pins pendant le lockdown (OnUpdate + ouverture monde).
local pendingPassThroughFrames = {}

local function FlushPendingPassThroughFrames()
    if InCombatLockdown() then return end
    -- Copie shallow : list doit etre une NOUVELLE table (sinon wipe vide la meme ref que ipairs).
    local list = {}
    for i = 1, #pendingPassThroughFrames do
        list[i] = pendingPassThroughFrames[i]
    end
    wipe(pendingPassThroughFrames)
    for _, f in ipairs(list) do
        if f and not f:IsForbidden() and f._overlordPassThroughPending then
            f._overlordPassThroughPending = nil
            pcall(function()
                f:SetPassThroughButtons("LeftButton", "RightButton", "MiddleButton")
            end)
        end
    end
end

-- Applique tout de suite hors combat, sinon file d'attente jusqu'a PLAYER_REGEN_ENABLED.
local function SafeSetPassThroughButtons(frame)
    if not frame or frame:IsForbidden() then return end
    if InCombatLockdown() then
        if not frame._overlordPassThroughPending then
            frame._overlordPassThroughPending = true
            pendingPassThroughFrames[#pendingPassThroughFrames + 1] = frame
        end
        return
    end
    frame._overlordPassThroughPending = nil
    pcall(function()
        frame:SetPassThroughButtons("LeftButton", "RightButton", "MiddleButton")
    end)
end

local function GetCanvas()
    return cachedCanvas
end

local function GetOverlayParent()
    return cachedOverlayParent
end

-- Les pins sont enfants d'un seul calque contenu qui reproduit le repere du canvas
-- Blizzard. Un pan ne deplace donc qu'une frame ; le zoom reveille le layout borne
-- sans reboucler au framerate sur zones, chemins, primes, fortins et avant-postes.
function Overlord.MapMarkers:SyncWorldOverlayTransform(canvas)
    local parent = worldOverlayParent
    local viewport = driverState.worldOverlayViewport
    if not canvas or not parent or not viewport then return false end

    local cw, ch = canvas:GetWidth(), canvas:GetHeight()
    local canvasLeft, canvasTop = canvas:GetLeft(), canvas:GetTop()
    local viewportLeft, viewportTop = viewport:GetLeft(), viewport:GetTop()
    local canvasScale = canvas:GetEffectiveScale()
    local viewportScale = viewport:GetEffectiveScale()
    if not cw or cw <= 0 or not ch or ch <= 0
        or not canvasLeft or not canvasTop or not viewportLeft or not viewportTop
        or not canvasScale or canvasScale <= 0 or not viewportScale or viewportScale <= 0 then
        return false
    end

    local scale = canvasScale / viewportScale
    local offsetX = ((canvasLeft * canvasScale) - (viewportLeft * viewportScale)) / viewportScale
    local offsetY = ((canvasTop * canvasScale) - (viewportTop * viewportScale)) / viewportScale
    local rootW, rootH = cw * scale, ch * scale
    local canvasChanged = driverState.worldTransformCanvas ~= canvas
    -- Zoom depuis le dernier layout. Les marqueurs sont places a l'echelle de ce layout et
    -- replaces 20 fois par seconde ; Blizzard change l'echelle a chaque image d'un cran de
    -- molette. Entre deux layouts, la racine prend le rapport des deux echelles : chaque
    -- marqueur reste exactement sur son point (sinon il derivait en proportion de sa
    -- distance au coin de la carte, puis sautait). Le layout suivant la remet a 1
    -- (CommitWorldOverlayZoom) pour rendre aux icones leur taille fixe.
    local layoutScale = driverState.worldLayoutScale
    if canvasChanged or not driverState.worldTransformValid or not layoutScale then
        layoutScale = scale
        driverState.worldLayoutScale = scale
    end
    local zoom = scale / layoutScale
    if math.abs(zoom - 1) < 0.00001 then zoom = 1 end
    local zoomChanged = zoom ~= driverState.worldTransformZoom
    local positionChanged = not driverState.worldTransformValid or canvasChanged or zoomChanged
        or math.abs(driverState.worldTransformX - offsetX) >= 0.015625
        or math.abs(driverState.worldTransformY - offsetY) >= 0.015625
    local scaleChanged = not driverState.worldTransformValid or canvasChanged
        or math.abs(driverState.worldTransformScale - scale) >= 0.00001
    local sizeChanged = not driverState.worldTransformValid or canvasChanged
        or math.abs(driverState.worldTransformW - rootW) >= 0.015625
        or math.abs(driverState.worldTransformH - rootH) >= 0.015625
    if driverState.worldTransformValid and not canvasChanged
        and not positionChanged and not scaleChanged and not sizeChanged then
        return false
    end

    driverState.worldTransformValid = true
    driverState.worldTransformCanvas = canvas
    driverState.worldTransformX = offsetX
    driverState.worldTransformY = offsetY
    driverState.worldTransformScale = scale
    driverState.worldTransformW = rootW
    driverState.worldTransformH = rootH
    driverState.worldTransformZoom = zoom
    -- Echelle de la racine : 1 apres chaque layout (icones a taille fixe exacte), le
    -- rapport de zoom entre deux layouts seulement. Taille et ancre sont dans les unites
    -- de la racine, donc divisees par ce rapport.
    if zoomChanged then parent:SetScale(zoom) end
    if sizeChanged or zoomChanged then parent:SetSize(rootW / zoom, rootH / zoom) end
    if positionChanged then
        parent:ClearAllPoints()
        parent:SetPoint("TOPLEFT", viewport, "TOPLEFT", offsetX / zoom, offsetY / zoom)
    end
    if scaleChanged or sizeChanged or zoom ~= 1 then
        -- Zoom/maximisation : reveiller le layout borne. Le pan pur ne passe jamais
        -- ici et reste une unique translation de racine a chaque image.
        driverState.mapLayoutValid = false
        driverState.worldLayoutPending = true
    end
    return true
end

-- Juste avant un layout : la racine revient a l'echelle 1 et l'echelle du moment devient
-- celle du layout. Les marqueurs sont alors replaces (MapLayoutChanged voit l'echelle
-- changer), icones a leur taille fixe.
function Overlord.MapMarkers:CommitWorldOverlayZoom(canvas)
    if driverState.worldTransformZoom == 1 then return end
    driverState.worldLayoutScale = nil
    self:SyncWorldOverlayTransform(canvas)
end

local function GetCanvasToOverlayScaleRatio(canvas, parent)
    if not canvas or not parent then return 1 end
    local canvasScale = canvas:GetEffectiveScale()
    local parentScale = parent:GetEffectiveScale()
    if canvasScale and canvasScale > 0 and parentScale and parentScale > 0 then
        return canvasScale / parentScale
    end
    return 1
end

local function GetOverlayPoint(canvas, parent, x, yDown)
    if not canvas or not parent then return nil, nil end
    local canvasLeft, canvasTop = canvas:GetLeft(), canvas:GetTop()
    local parentLeft, parentTop = parent:GetLeft(), parent:GetTop()
    -- Canvas pas encore ancre : ne pas placer (evite saut ~0,5 s quand les coords deviennent valides)
    if not canvasLeft or not canvasTop or not parentLeft or not parentTop then
        return nil, nil
    end

    -- Conversion du repere du canvas vers le calque visible.
    local canvasScale = canvas:GetEffectiveScale()
    local parentScale = parent:GetEffectiveScale()
    local scaleRatio = GetCanvasToOverlayScaleRatio(canvas, parent)
    local offsetX = ((canvasLeft * canvasScale) - (parentLeft * parentScale)) / parentScale
    local offsetY = ((canvasTop * canvasScale) - (parentTop * parentScale)) / parentScale
    return offsetX + (x * scaleRatio), offsetY - (yDown * scaleRatio)
end

-- Repositionne un pin carte seulement si les coords ont change (anti-sautillement au zoom)
-- singleAnchor: the pin never has another anchor than this CENTER (path dots), so
-- SetPoint replaces the one already set without ClearAllPoints.
local function PlaceMapPinCenter(pin, parent, ox, oy, iconSize, singleAnchor)
    if not pin or not parent or ox == nil or oy == nil then return false end
    ox = SnapMapPinCoord(ox)
    oy = SnapMapPinCoord(oy)
    if iconSize then
        iconSize = math.floor(iconSize + 0.5)
    end
    if pin._olPinParent ~= parent then
        pin._olPinParent = parent
        pin._olLastOx = nil
        pin._olLastOy = nil
        pin._olLastSz = nil
    end
    if pin._olLastOx == ox and pin._olLastOy == oy
        and (not iconSize or pin._olLastSz == iconSize) then
        if not pin:IsShown() then pin:Show() end
        return true
    end
    local anchored = singleAnchor and pin._olLastOx ~= nil
    pin._olLastOx = ox
    pin._olLastOy = oy
    if iconSize then
        pin._olLastSz = iconSize
        pin:SetSize(iconSize, iconSize)
    end
    if not anchored then pin:ClearAllPoints() end
    pin:SetPoint("CENTER", parent, "TOPLEFT", ox, oy)
    pin:Show()
    return true
end

local function ClearMapPinLayoutCache(pin)
    if not pin then return end
    pin._olLastOx = nil
    pin._olLastOy = nil
    pin._olLastSz = nil
    pin._olPinParent = nil
end

-- Capture unique du canvas au premier OnShow (une seule lecture de la propriete protegee).
-- WoW 12.0.5 : securecall au lieu de pcall pour ne pas propager le taint.
-- pcall attrape les erreurs mais LAISSE le taint se propager, ce qui taint
-- toutes les tables internes de la carte et cause des milliers d'erreurs en arene.
local function CacheCanvas()
    if cachedCanvas then
        local viewport = driverState.worldOverlayViewport
        -- Our own frame: once clipping is on, nothing turns it off.
        if viewport and viewport.SetClipsChildren and not viewport._olClips then
            viewport._olClips = pcall(viewport.SetClipsChildren, viewport, true) or nil
        end
        Overlord.MapMarkers:SyncWorldOverlayTransform(cachedCanvas)
        return
    end
    securecall(function()
        if WorldMapFrame and WorldMapFrame.ScrollContainer then
            local container = WorldMapFrame.ScrollContainer
            cachedCanvas = container.Child
            local viewport = driverState.worldOverlayViewport
            if viewport and viewport:GetParent() ~= container then
                viewport:Hide()
                viewport:SetParent(container)
                viewport._olAnchoredTo = nil
            end
            if not viewport then
                viewport = Overlord.MapMarkers.NewFrame("Frame", container)
                driverState.worldOverlayViewport = viewport
            end
            -- Same container as at the last open: the anchors already fill it. Strata and
            -- level are still written at each open: the game hands them down to the whole
            -- layer tree (pins that set their own strata included), as before.
            if viewport._olAnchoredTo ~= container then
                viewport:ClearAllPoints()
                viewport:SetAllPoints(container)
                viewport._olAnchoredTo = container
            end
            viewport:SetFrameStrata(container:GetFrameStrata())
            viewport:SetFrameLevel(container:GetFrameLevel() + 100)
            if viewport.SetClipsChildren and not viewport._olClips then
                viewport._olClips = pcall(viewport.SetClipsChildren, viewport, true) or nil
            end
            -- Filtre joueur : le calque entier reste cache tant que l'affichage est coupe.
            viewport:SetShown(Overlord.MapMarkers:AreWorldMapOverlaysShown())

            if worldOverlayParent and worldOverlayParent:GetParent() ~= viewport then
                worldOverlayParent:Hide()
                worldOverlayParent:SetParent(viewport)
                driverState.worldTransformValid = false
            end
            if not worldOverlayParent then
                local overlayParent = Overlord.MapMarkers.NewFrame("Frame", viewport)
                overlayParent:SetFrameStrata(viewport:GetFrameStrata())
                overlayParent:SetFrameLevel(viewport:GetFrameLevel() + 1)
                -- Clip au viewport ScrollContainer (evite pins hors carte au zoom/pan)
                overlayParent:Show()
                worldOverlayParent = overlayParent
                driverState.worldTransformValid = false
            else
                worldOverlayParent:SetFrameStrata(viewport:GetFrameStrata())
                worldOverlayParent:SetFrameLevel(viewport:GetFrameLevel() + 1)
                worldOverlayParent:Show()
            end
            cachedOverlayParent = worldOverlayParent
            Overlord.MapMarkers:SyncWorldOverlayTransform(cachedCanvas)
        end
    end)
end

-- Purge les overlays et paths quand le canvas change (WoW recree ScrollContainer.Child)
local function PurgeStaleOverlays(oldCanvas, newCanvas, oldParent, newParent)
    if oldCanvas == newCanvas and oldParent == newParent then return end
    for _, ov in pairs(overlays) do
        if ov then
            HideZoneOverlayText(ov)
            if ov.Hide then pcall(ov.Hide, ov) end
            overlayFramePool[#overlayFramePool + 1] = ov
        end
    end
    wipe(overlays)
    -- Every circle went back to the pool: the compact hover tests again.
    driverState.overlaySetGen = driverState.overlaySetGen + 1
    for _, path in pairs(pathLines) do
        if path.dots then
            for _, dot in ipairs(path.dots) do
                if dot.Hide then pcall(dot.Hide, dot) end
                pathDotPool[#pathDotPool + 1] = dot
            end
        end
    end
    wipe(pathLines)
end


-- La carte affichee, suivie par WorldMapFrame:GetMapID() : a l'ouverture (script OnShow)
-- puis a chaque image par notre pilote tant que la carte est ouverte. Jamais par un
-- hooksecurefunc sur WorldMapFrame : sur ce client, une methode d'un objet de Blizzard
-- enveloppee par un addon peut se mettre a lever « attempt to call a nil value » dans
-- l'appelant de Blizzard (l'original tourne, notre crochet n'est plus appele) jusqu'a
-- la relance du jeu ; vu en jeu les 11 et 12 octobre 2026, connu d'autres addons.
-- Jamais non plus de lecture directe de .mapID : elle teinte l'execution en 12.0 et
-- declenche un faux positif ADDON_ACTION_FORBIDDEN.
local trackedMapID = nil
local suppressFrontOverlaysUntilMapReopen = false

local function ReadDisplayedMapID()
    -- trackedMapID est tenu a jour par le pilote de la carte (une lecture de GetMapID a chaque
    -- image, carte ouverte) et par le script OnShow : c'est la carte effectivement affichee.
    -- Aucun crochet sur SetMapID (voir plus haut) ; ici, le repli tant que rien n'a ete suivi.
    if trackedMapID then return trackedMapID end
    if WorldMapFrame and WorldMapFrame.GetMapID then
        local ok, mid = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
        if ok and mid and mid > 0 then
            if trackedMapID ~= mid then
                local oldFront = Overlord.Fronts and trackedMapID and Overlord.Fronts:ResolveFrontByOverlayMapID(trackedMapID)
                local newFront = Overlord.Fronts and Overlord.Fronts:ResolveFrontByOverlayMapID(mid)
                if oldFront and (not newFront or oldFront.id ~= newFront.id) then
                    Overlord.MapMarkers._renderFront = nil
                    Overlord.MapMarkers:HideAllOverlays()
                    Overlord.MapMarkers:HideAllPaths()
                end
            end
            trackedMapID = mid
            return mid
        end
    end
    return nil
end

local function GetFrontOverlayDiameter(zone, canvas, parent)
    local canvasWidth = canvas:GetWidth()
    if not canvasWidth or canvasWidth == 0 then return nil end
    local scaleRatio = GetCanvasToOverlayScaleRatio(canvas, parent)
    -- Meme conversion que les positions : taille en coordonnees du calque visible.
    return (zone.radius * 2 / 100) * canvasWidth * scaleRatio
end

local function GetFrontOverlayLabelDiameter(zone, canvas, parent)
    local canvasWidth = canvas:GetWidth()
    if not canvasWidth or canvasWidth == 0 then return nil end
    local scaleRatio = GetCanvasToOverlayScaleRatio(canvas, parent)
    local labelRadius = zone.labelRadius
    if not labelRadius then
        local scale = (Overlord.Fronts and Overlord.Fronts.CaptureRadiusScale) or 0.60
        labelRadius = zone.radius / scale
    end
    return (labelRadius * 2 / 100) * canvasWidth * scaleRatio
end

-- Cercles mine (carte region) : meme facteur scaleRatio que les zones de front.
local function GetMineOverlayDiameter(mine, canvas, parent)
    if not mine then return nil end
    local canvasWidth = canvas:GetWidth()
    if not canvasWidth or canvasWidth == 0 then return nil end
    local scaleRatio = GetCanvasToOverlayScaleRatio(canvas, parent)
    local circleScale = (Overlord.MineMapCircleScale) or 0.50
    return (mine.radius * 2 / 100) * canvasWidth * scaleRatio * circleScale
end

local function PlaceWorldMapCircleOverlay(overlay, item, canvas, parent, diameterFunc)
    if not overlay or not item or not item.center or not diameterFunc then return nil end
    local cw = canvas and canvas:GetWidth()
    local ch = canvas and canvas:GetHeight()
    if not cw or cw == 0 or not ch or ch == 0 then return nil end
    local x = (item.center[1] / 100) * cw
    local yDown = (item.center[2] / 100) * ch
    local ox, oy = GetOverlayPoint(canvas, parent, x, yDown)
    local diameter = diameterFunc(item, canvas, parent)
    if not ox or not oy or not diameter then
        if overlay:IsShown() then overlay:Hide() end
        return nil
    end
    local snapOx = SnapMapPinCoord(ox)
    local snapOy = SnapMapPinCoord(oy)
    local snapD = math.floor(diameter + 0.5)
    if PlaceMapPinCenter(overlay, parent, snapOx, snapOy, snapD) then
        return diameter
    end
    return nil
end

local function GetActiveFrontMapID()
    -- Carte Zone canonique du front (coords % locales), pas le continent affiche sur la carte monde.
    if Overlord.Fronts then
        local canon = Overlord.Fronts:GetMapID()
        if canon then return canon end
    end
    if trackedMapID and Overlord.Zones and Overlord.Zones:IsActiveFrontMapID(trackedMapID) then
        return trackedMapID
    end
    return nil
end

-- La minimap affiche parfois une sous-carte (donjon, etage) : pas de cercles de capture dessus.
local function IsMinimapFrontOverlayMap(mapID)
    if not mapID or not Overlord.Fronts then return false end
    return Overlord.Fronts:ResolveFrontByOverlayMapID(mapID) ~= nil
end

-- Interrupteur joueur (menu Filtres de la carte, /ov map) : masque TOUT le contenu
-- Overlord de la carte du monde. Le driver passe alors en idle (aucun calcul).
function Overlord.MapMarkers:AreWorldMapOverlaysShown()
    local config = OverlordDB and OverlordDB.config
    return not config or config.showWorldMapOverlays ~= false
end

function Overlord.MapMarkers:SetWorldMapOverlaysShown(shown)
    if not OverlordDB then return false end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.showWorldMapOverlays = shown and true or false
    -- /ov map et le menu Filtres de la carte gardent la case des options a jour.
    if Overlord.SettingsPanel and Overlord.SettingsPanel.RefreshControls then
        pcall(Overlord.SettingsPanel.RefreshControls, Overlord.SettingsPanel)
    end
    local viewport = driverState.worldOverlayViewport
    if viewport then viewport:SetShown(shown and true or false) end
    if shown then
        worldMapOverlaysHidden = false
        driverState.worldGateSlow = false
        driverState.worldAccum = math.huge
        if self.RequestOverlayRefresh then self:RequestOverlayRefresh() end
    else
        HideAllOverlordWorldMapContent()
        worldMapOverlaysHidden = true
    end
    self:RefreshMapModeButton()
    if Overlord.ToolsUI then Overlord.ToolsUI:Refresh() end
    return true
end

-- Modes joueur : complet (bandeau sur chaque point), compact (cercles, icones
-- et nom le long du cercle ; bandeau au survol ou pendant une prise), cercles seuls
-- (2.3.2 : compact sans le nom dans le cercle), masque.
-- Compact = « noms de zones » decoches ; c'est le mode par defaut depuis la 1.8.2.
-- Ordre du bouton : depuis le mode de depart (compact), un clic donne les bandeaux.
local WORLD_MAP_MODES = { "compact", "full", "circles", "hidden" }
local WORLD_MAP_MODE_TEXT = { full = "MAP_MODE_FULL", compact = "MAP_MODE_COMPACT",
    circles = "MAP_MODE_CIRCLES", hidden = "MAP_MODE_HIDDEN" }

function Overlord.MapMarkers:GetWorldMapDisplayMode()
    if not self:AreWorldMapOverlaysShown() then return "hidden" end
    if ShouldShowMapZoneTitles() then return "full" end
    if ZoneArcNamesHidden() then return "circles" end
    return "compact"
end

-- 3.0.0 : mode campagne, la table de la Salle de Guerre sur les cartes des deux continents
-- (MapStaff.lua). Eteint d'office ; les autres cartes gardent le mode choisi ci-dessus.
function Overlord.MapMarkers:IsCampaignMapOn()
    return OverlordDB ~= nil and OverlordDB.config ~= nil and OverlordDB.config.mapStaff == true
        and self:AreWorldMapOverlaysShown()
end

function Overlord.MapMarkers:SetCampaignMapOn(on)
    if not OverlordDB then return false end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.mapStaff = on and true or nil
    -- (Allume sur une carte masquee : elle revient.)
    if on and not self:AreWorldMapOverlaysShown() then
        self:SetWorldMapOverlaysShown(true)
    else
        self:RequestOverlayRefresh()
    end
    if Overlord.ToolsUI then Overlord.ToolsUI:Refresh() end
    return true
end

-- Les noms courbes des points affiches suivent le mode tout de suite (sans zoom ni
-- deplacement, UpdateOverlay ne les retrace pas).
local function RelayoutZoneArcNames()
    for _, ov in pairs(overlays) do
        if ov and ov.zone and ov:IsShown() and ov._olSnapD then
            ZoneArc.Layout(ov, ov._olSnapD, ov._olLabelDiameter, not ov._olShowTitles)
        end
    end
end

function Overlord.MapMarkers.GetWorldMapModeText(mode)
    return L[WORLD_MAP_MODE_TEXT[mode] or ""] or mode
end

function Overlord.MapMarkers:GetNextWorldMapDisplayMode()
    local current = self:GetWorldMapDisplayMode()
    for i, mode in ipairs(WORLD_MAP_MODES) do
        if mode == current then return WORLD_MAP_MODES[i % #WORLD_MAP_MODES + 1] end
    end
    return "full"
end

function Overlord.MapMarkers:SetWorldMapDisplayMode(mode)
    if not OverlordDB or not WORLD_MAP_MODE_TEXT[mode] then return false end
    if mode == "hidden" then return self:SetWorldMapOverlaysShown(false) end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.showMapZoneTitles = mode == "full"
    OverlordDB.config.mapCircleNamesHidden = mode == "circles" or nil
    if self:AreWorldMapOverlaysShown() then
        if Overlord.SettingsPanel and Overlord.SettingsPanel.RefreshControls then
            pcall(Overlord.SettingsPanel.RefreshControls, Overlord.SettingsPanel)
        end
        RelayoutZoneArcNames()
        self:RequestOverlayRefresh()
        self:RefreshMapModeButton()
        return true
    end
    return self:SetWorldMapOverlaysShown(true)
end

-- Mode compact : le point sous la souris affiche son nom. Test geometrique sur le
-- disque du cercle : les cercles ne prennent pas la souris et ne bloquent donc ni
-- les infobulles de quete ni le clic sous eux.
-- 2.12.0: who took the point under the cursor. No frame takes the mouse for it (the hover is
-- computed), and a tooltip of the game or of another point's icon is never replaced.
function Overlord.MapMarkers:ShowPointHolder(overlay, owner)
    if self._holderTipOwner and GameTooltip:GetOwner() == self._holderTipOwner then GameTooltip:Hide() end
    self._holderTipOwner = nil
    local zone = overlay and overlay.zone
    if not zone or not owner or GameTooltip:IsShown() or not Overlord.Zones.GetPointHolder then return end
    local guild, name = Overlord.Zones:GetPointHolder(zone)
    local push = Overlord.FrontPush and Overlord.FrontPush:Shown(zone)
    if not guild and not name and not push then return end
    GameTooltip:SetOwner(owner, "ANCHOR_CURSOR")
    GameTooltip:SetText(zone.name or zone.id, 1, 1, 1)
    Overlord.UI.AddPointHolderLines(zone)
    GameTooltip:Show()
    self._holderTipOwner = owner
end

function Overlord.MapMarkers:UpdateCompactHover()
    local hovered = nil
    local viewport = driverState.worldOverlayViewport
    -- (2.12.0: with the names always shown too, for the tooltip of who took the point.)
    if self._renderFront and viewport
        and viewport:IsVisible() and viewport:IsMouseOver() then
        local cx, cy = GetCursorPosition()
        -- The hit test only depends on these inputs (cursor, pan/zoom, layout, where the
        -- map sits on screen, the shown circles: driverState.overlaySetGen). While none moves, the
        -- last answer stands and the scan is skipped (20 Hz with the map open).
        local st = driverState
        local vl, vt = viewport:GetLeft(), viewport:GetTop()
        local vs = viewport:GetEffectiveScale()
        if cx == self._hvCx and cy == self._hvCy and st.mapLayoutRevision == self._hvRev
            and st.worldTransformX == self._hvTx and st.worldTransformY == self._hvTy
            and st.worldTransformScale == self._hvS and st.worldTransformZoom == self._hvZ
            and self._renderFront == self._hvFront and driverState.overlaySetGen == self._hvGen
            and vl == self._hvVl and vt == self._hvVt and vs == self._hvVs then
            hovered = self._hvHit
        else
            self._hvCx, self._hvCy, self._hvRev = cx, cy, st.mapLayoutRevision
            self._hvTx, self._hvTy = st.worldTransformX, st.worldTransformY
            self._hvS, self._hvZ = st.worldTransformScale, st.worldTransformZoom
            self._hvFront, self._hvGen = self._renderFront, driverState.overlaySetGen
            self._hvVl, self._hvVt, self._hvVs = vl, vt, vs
            -- Only the rendered front's circles can be shown: RefreshOverlays hides the rest.
            local best = nil
            local zones = self._renderFront.zones
            if zones then
                for _, zone in ipairs(zones) do
                    local ov = overlays[zone.id]
                    if ov and ov.zone and ov:IsShown() then
                        local x, y = ov:GetCenter()
                        local s = ov:GetEffectiveScale()
                        if x and y and s and s > 0 then
                            local dx, dy = cx / s - x, cy / s - y
                            local r = math.max(14, (ov:GetWidth() or 0) * 0.5)
                            local d = dx * dx + dy * dy
                            if d <= r * r and (not best or d < best) then
                                best, hovered = d, ov
                            end
                        end
                    end
                end
            end
            self._hvHit = hovered
        end
    end
    local previous = self._compactHover
    if previous == hovered then return end
    self._compactHover = hovered
    if previous then
        previous._olHover = nil
        if previous:IsShown() and previous.zone then self:UpdateOverlay(previous) end
    end
    if hovered then
        hovered._olHover = true
        self:UpdateOverlay(hovered)
    end
    self:ShowPointHolder(hovered, viewport)
    -- UpdateOverlay re-places both circles (it can even hide one): test again next tick.
    driverState.overlaySetGen = driverState.overlaySetGen + 1
end

-- Fin d'un zoom : les noms courbes sont retraces une fois (voir ZoneArc.SETTLE).
function Overlord.MapMarkers:SettleZoneArcs()
    local at = ZoneArc.settleAt
    if not at or GetTime() < at then return false end
    -- Un pas de zoom attend encore dans cette image (image lente au milieu d'un zoom) :
    -- le trace exact se ferait aux anciennes tailles, pour rien.
    if driverState.worldLayoutPending then return false end
    ZoneArc.settleAt = nil
    for _, ov in pairs(overlays) do
        if ov and ov.zone and ov:IsShown() then
            ZoneArc.Layout(ov, ov._olSnapD, ov._olLabelDiameter, not ov._olShowTitles)
        elseif ov and ov._olArcScaled then
            -- Masque pendant le zoom : son trace exact sera refait a son retour.
            ov._olSnapD = nil
        end
    end
    return true
end

-- 2.3.2: the corner button can be hidden (options, the map's Filters menu, /ov map button,
-- a right-click on it) and moved with Shift + drag. The modes stay in the Filters menu.
local function MapModeButtonWanted()
    local cfg = OverlordDB and OverlordDB.config
    return not (cfg and cfg.mapModeButtonHidden == true)
end

function Overlord.MapMarkers:IsMapModeButtonShown()
    return MapModeButtonWanted()
end

function Overlord.MapMarkers:SetMapModeButtonShown(shown)
    if not OverlordDB then return false end
    OverlordDB.config = OverlordDB.config or {}
    shown = shown and true or false
    if MapModeButtonWanted() == shown then return false end
    OverlordDB.config.mapModeButtonHidden = (not shown) or nil
    self:RefreshMapModeButton()
    local sp = Overlord.SettingsPanel
    if sp and sp.NotifyMapModeButtonShown then sp:NotifyMapModeButtonShown(shown) end
    return true
end

-- Where the button sits: its centre, as shares of the map's width and height counted from
-- the top right corner; none = the corner, as before.
local function SavedMapModeButtonShares()
    local cfg = OverlordDB and OverlordDB.config
    local pos = cfg and cfg.mapModeButtonPos
    if type(pos) ~= "table" then return nil end
    local fx, fy = tonumber(pos.x), tonumber(pos.y)
    if not fx or not fy or fx ~= fx or fy ~= fy then return nil end
    return math.max(0, math.min(1, fx)), math.max(0, math.min(1, fy))
end

-- Keeps the whole button inside the map.
local function ClampMapModeButtonShares(btn, container, fx, fy)
    local w, h = container:GetWidth() or 0, container:GetHeight() or 0
    if w <= 0 or h <= 0 then return fx, fy end
    local s = btn:GetScale() or 1
    local hx = math.min(0.5, (btn:GetWidth() or 32) * s * 0.5 / w)
    local hy = math.min(0.5, (btn:GetHeight() or 32) * s * 0.5 / h)
    return math.max(hx, math.min(1 - hx, fx)), math.max(hy, math.min(1 - hy, fy))
end

-- A map addon can move the map's own close button into the scroll area's top right corner
-- (one that hides the map border puts it there at frame level 5000), right over our
-- corner: that button, when its centre sits within 60 units of the corner, inside the map.
local function MapCornerTakenBy(container)
    local candidates = {
        _G.WorldMapFrameCloseButton,
        WorldMapFrame and WorldMapFrame.BorderFrame and WorldMapFrame.BorderFrame.CloseButton,
        WorldMapFrame and WorldMapFrame.MaximizeMinimizeFrame,
    }
    local right, top = container:GetRight(), container:GetTop()
    local cs = container:GetEffectiveScale()
    if not right or not top or not cs or cs <= 0 then return nil end
    -- Several there (close + minimize side by side): the leftmost, so ours covers neither.
    local taken, takenX
    -- (A fixed count: the list may hold nils, which '#' would stop at.)
    for i = 1, 3 do
        local other = candidates[i]
        if other and other ~= container and other.GetCenter and other:IsShown() then
            local ox, oy = other:GetCenter()
            local os = other:GetEffectiveScale()
            if ox and oy and os then
                ox, oy = ox * os / cs, oy * os / cs
                local dx, dy = right - ox, top - oy
                if dx >= 0 and dy >= 0 and dx < 60 and dy < 60 and (not takenX or ox < takenX) then
                    taken, takenX = other, ox
                end
            end
        end
    end
    return taken
end

local function PlaceMapModeButton(btn, container)
    btn:ClearAllPoints()
    local fx, fy = SavedMapModeButtonShares()
    local w, h = container:GetWidth() or 0, container:GetHeight() or 0
    if not fx or w <= 0 or h <= 0 then
        btn._olMoved = fx ~= nil
        -- The corner is taken: just left of that button, centred on it.
        local taken = not fx and MapCornerTakenBy(container)
        if taken then
            btn:SetPoint("RIGHT", taken, "LEFT", -2, 0)
            return
        end
        btn:SetPoint("TOPRIGHT", container, "TOPRIGHT", -5, -5)
        return
    end
    btn._olMoved = true
    fx, fy = ClampMapModeButtonShares(btn, container, fx, fy)
    -- Offsets are in the button's own scale (1.3 times the map's).
    local s = btn:GetScale() or 1
    btn:SetPoint("CENTER", container, "TOPRIGHT", -fx * w / s, -fy * h / s)
end

local function DragMapModeButton(btn)
    local container = btn:GetParent()
    if not container or not (IsMouseButtonDown and IsMouseButtonDown("RightButton")) then
        btn._olDragging = nil
        btn:SetScript("OnUpdate", nil)
        return
    end
    local cx, cy = GetCursorPosition()
    local scale = container:GetEffectiveScale() or 1
    local right, top = container:GetRight(), container:GetTop()
    local w, h = container:GetWidth() or 0, container:GetHeight() or 0
    if not right or not top or w <= 0 or h <= 0 or scale <= 0 then return end
    local fx, fy = ClampMapModeButtonShares(btn, container,
        (right - cx / scale) / w, (top - cy / scale) / h)
    OverlordDB.config = OverlordDB.config or {}
    local pos = OverlordDB.config.mapModeButtonPos
    if type(pos) ~= "table" then pos = {}; OverlordDB.config.mapModeButtonPos = pos end
    if pos.x == fx and pos.y == fy then return end
    pos.x, pos.y = fx, fy
    btn._olDragged = true
    PlaceMapModeButton(btn, container)
end

-- Bouton rond dans le coin de la carte du monde : un clic passe au mode suivant.
-- Cree hors combat a l'init ; masque en instance comme tout Overlord.
function Overlord.MapMarkers:CreateMapModeButton()
    local container = WorldMapFrame and WorldMapFrame.ScrollContainer
    if self._mapModeButton or not container then return self._mapModeButton end
    local btn = Overlord.MapMarkers.NewFrame("Button", container)
    btn:SetSize(32, 32)
    -- 30 % plus grand que le bouton de la minicarte (meme dessin, plus lisible sur la carte).
    btn:SetScale(1.3)
    btn:SetFrameStrata(container:GetFrameStrata())
    btn:SetFrameLevel(container:GetFrameLevel() + 200)
    PlaceMapModeButton(btn, container)
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 7, -5)
    icon:SetTexture("Interface\\AddOns\\Overlord\\Textures\\overlord_minimap")
    btn.icon = icon
    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    btn:RegisterForClicks("LeftButtonUp")
    -- 2.3.2: right button + drag moves it anywhere on the map (its place is kept as a share of
    -- the map's size, so the windowed and the full map put it at the same spot). A right click
    -- alone does nothing; hiding it stays in the map's Filters menu, the options and /ov map.
    btn:SetScript("OnMouseDown", function(b, mouseButton)
        b._olDragged = nil
        if mouseButton == "RightButton" then
            b._olDragging = true
            b:SetScript("OnUpdate", DragMapModeButton)
        end
    end)
    btn:SetScript("OnMouseUp", function(b)
        if b._olDragging then
            b._olDragging = nil
            b:SetScript("OnUpdate", nil)
        end
    end)
    btn:SetScript("OnClick", function(b, mouseButton)
        local mm = Overlord.MapMarkers
        if b._olDragged or mouseButton ~= "LeftButton" then
            b._olDragged = nil
            return
        end
        mm:SetWorldMapDisplayMode(mm:GetNextWorldMapDisplayMode())
        local cfg = OverlordDB and OverlordDB.config
        if not (cfg and cfg.soundEnabled == false)
            and PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        end
        if b:IsMouseOver() and b:GetScript("OnEnter") then b:GetScript("OnEnter")(b) end
    end)
    btn:SetScript("OnEnter", function(b)
        local mm = Overlord.MapMarkers
        GameTooltip:SetOwner(b, "ANCHOR_LEFT")
        GameTooltip:SetText("Overlord")
        GameTooltip:AddLine(string.format(L.MAP_MODE_STATUS or "World map display: %s",
            mm.GetWorldMapModeText(mm:GetWorldMapDisplayMode())), 1, 1, 1)
        GameTooltip:AddLine(string.format(L.MAP_MODE_BUTTON_NEXT or "Click: %s",
            mm.GetWorldMapModeText(mm:GetNextWorldMapDisplayMode())), 0.82, 0.82, 0.82, true)
        GameTooltip:AddLine(L.MAP_BUTTON_HINT or "Right-click + drag: move.",
            0.82, 0.82, 0.82, true)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    btn:SetScript("OnShow", function(b)
        if Overlord.InstanceSuspended or not MapModeButtonWanted() then
            b:Hide()
        else
            -- Placed again at each opening: a map addon may have taken the corner since.
            PlaceMapModeButton(b, container)
        end
    end)
    -- The windowed and the full map differ in size: a moved button follows its share.
    container:HookScript("OnSizeChanged", function()
        local b = Overlord.MapMarkers and Overlord.MapMarkers._mapModeButton
        if b and b._olMoved and not Overlord.InstanceSuspended then PlaceMapModeButton(b, container) end
    end)
    self._mapModeButton = btn
    self:RefreshMapModeButton()
    return btn
end

function Overlord.MapMarkers:RefreshMapModeButton()
    local btn = self._mapModeButton
    if not btn then return end
    btn:SetShown(not Overlord.InstanceSuspended and MapModeButtonWanted())
    local mode = self:GetWorldMapDisplayMode()
    btn.icon:SetDesaturated(mode == "hidden")
    btn.icon:SetAlpha(mode == "hidden" and 0.6 or 1)
end

-- Choix du mode dans un menu Blizzard (Filtres de la carte, suivi de la minicarte).
local function AddWorldMapModeRadios(description)
    for _, mode in ipairs(WORLD_MAP_MODES) do
        description:CreateRadio(Overlord.MapMarkers.GetWorldMapModeText(mode),
            function(m) return Overlord.MapMarkers:GetWorldMapDisplayMode() == m end,
            function(m) Overlord.MapMarkers:SetWorldMapDisplayMode(m) end, mode)
    end
end

-- Entrees Overlord des menus « Filtres de la carte » (carte du monde) et « Suivi »
-- (minicarte) de Blizzard (API Menu).
function Overlord.MapMarkers:RegisterWorldMapFilterToggle()
    if self._worldMapFilterRegistered or not Menu or not Menu.ModifyMenu then return false end
    self._worldMapFilterRegistered = true
    Menu.ModifyMenu("MENU_WORLD_MAP_TRACKING", function(_, rootDescription)
        -- 2.9.1 : rien d'Overlord dans les menus de Blizzard en instance (menus refaits a chaque ouverture).
        if Overlord.InstanceSuspended then return end
        if not rootDescription or not rootDescription.CreateRadio then return end
        if rootDescription.CreateDivider then rootDescription:CreateDivider() end
        if rootDescription.CreateTitle then
            rootDescription:CreateTitle(L.MAP_FILTER_OVERLORD or "Overlord")
        end
        AddWorldMapModeRadios(rootDescription)
        -- 2.3.2: the button in the map's corner, here where its modes also are.
        if rootDescription.CreateCheckbox then
            rootDescription:CreateCheckbox(L.MAP_BUTTON_LABEL or "Overlord button on the world map",
                function() return Overlord.MapMarkers:IsMapModeButtonShown() end,
                function()
                    local mm = Overlord.MapMarkers
                    mm:SetMapModeButtonShown(not mm:IsMapModeButtonShown())
                end)
        end
    end)
    Menu.ModifyMenu("MENU_MINIMAP_TRACKING", function(_, rootDescription)
        if Overlord.InstanceSuspended then return end
        if not rootDescription or not rootDescription.CreateButton then return end
        if rootDescription.CreateDivider then rootDescription:CreateDivider() end
        local sub = rootDescription:CreateButton("Overlord")
        if not sub or not sub.CreateRadio then return end
        if sub.CreateTitle then sub:CreateTitle(L.MAP_WORLD_OVERLAYS_LABEL or "World map") end
        AddWorldMapModeRadios(sub)
        if sub.CreateDivider then sub:CreateDivider() end
        sub:CreateCheckbox(L.MINIMAP_CAPTURE_ZONES_LABEL or "Minimap icons",
            function()
                local cfg = OverlordDB and OverlordDB.config
                return not (cfg and cfg.showMinimapCaptureZones == false)
            end,
            function()
                local sp = Overlord.SettingsPanel
                local cfg = OverlordDB and OverlordDB.config
                if sp and sp.SetShowMinimapCaptureZones then
                    sp:SetShowMinimapCaptureZones(cfg and cfg.showMinimapCaptureZones == false)
                end
            end)
    end)
    return true
end

-- 1.8.2 : le mode compact devient le mode de depart de tout le monde, une seule
-- fois, y compris pour qui avait deja choisi un mode avec le bouton (le choix
-- « complet » y etait enregistre). Le choix fait ensuite par le joueur est garde.
function Overlord.MapMarkers:ApplyCompactDefaultOnce()
    if not OverlordDB then return false end
    OverlordDB.config = OverlordDB.config or {}
    if OverlordDB.config.mapCompactDefaultApplied then return false end
    OverlordDB.config.mapCompactDefaultApplied = true
    OverlordDB.config.showMapZoneTitles = nil
    return true
end

function Overlord.MapMarkers:Initialize()
    self:ApplyCompactDefaultOnce()
    if not self._minimapInitialized then
        self._minimapInitialized = true
        self:InitializeMinimap()
    end
    pcall(self.RegisterWorldMapFilterToggle, self)

    if self._worldMapInitialized then return end

    if not WorldMapFrame then
        if not self._worldMapRetryCount then self._worldMapRetryCount = 0 end
        if self._worldMapRetryCount < 20 then
            self._worldMapRetryCount = self._worldMapRetryCount + 1
            C_Timer.After(1, function()
                if Overlord.MapMarkers and not Overlord.MapMarkers._worldMapInitialized then
                    Overlord.MapMarkers:Initialize()
                end
            end)
        end
        if not self._worldMapRetryFrame then
            self._worldMapRetryFrame = CreateFrame("Frame")
            self._worldMapRetryFrame:RegisterEvent("ADDON_LOADED")
            self._worldMapRetryFrame:SetScript("OnEvent", function(_, _, addonName)
                if addonName == "Blizzard_WorldMap" and Overlord.MapMarkers then
                    Overlord.MapMarkers:Initialize()
                end
            end)
        end
        return
    end

    self._worldMapInitialized = true
    self._worldMapRetryCount = nil
    if self._worldMapRetryFrame then
        self._worldMapRetryFrame:UnregisterEvent("ADDON_LOADED")
        self._worldMapRetryFrame = nil
    end

    if not self._passThroughCombatFrame then
        self._passThroughCombatFrame = CreateFrame("Frame")
        self._passThroughCombatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
        self._passThroughCombatFrame:SetScript("OnEvent", function()
            FlushPendingPassThroughFrames()
        end)
    end

    self:CreateMapModeButton()
    -- Circles and path dots of the first front display, built ahead (PrewarmMapPools).
    self:SchedulePrewarmMapPools(20)

    -- Capture le mapID en parametre du hook (jamais de lecture de .mapID)
    -- Le traitement d'un changement de carte, appele par le pilote (plus bas) et par le
    -- script OnShow de la carte.
    local function OnDisplayedMapChanged(newMapID)
        do
            if Overlord.InstanceSuspended then return end
            if trackedMapID ~= newMapID then
                -- Coupe immédiatement les couches Overlord quand on quitte une carte de front.
                -- Le tick OnUpdate reste le filet de securite, mais le changement de map doit
                -- masquer sans latence visible (dezoom continent / Azeroth).
                local oldFront = Overlord.Fronts and trackedMapID and Overlord.Fronts:ResolveFrontByOverlayMapID(trackedMapID)
                local newFront = Overlord.Fronts and newMapID and Overlord.Fronts:ResolveFrontByOverlayMapID(newMapID)
                -- One teardown per change (HideAllOverlays already hides the paths): the two
                -- former blocks both ran when leaving a front, sweeping every dot four times.
                if not newFront or (oldFront and oldFront.id ~= newFront.id) then
                    Overlord.MapMarkers._renderFront = nil
                    Overlord.MapMarkers:HideAllOverlays()
                end
                if not Overlord.MapMarkers:IsEKMap(newMapID) then
                    if Overlord.MapMarkers:IsKalimdorMap(newMapID) then
                        Overlord.MapMarkers:HideEKDominanceLogos()
                        Overlord.MapMarkers:HideEKGoldMinePins()
                        Overlord.MapMarkers:HideContinentGeneralPins()
                    else
                        Overlord.MapMarkers:HideEKDominance()
                    end
                end
                if not Overlord.Zones:IsMineMapID(newMapID) then
                    Overlord.MapMarkers:HideMineOverlays()
                end
                -- Blasons de continent : repeints par le driver si la nouvelle carte est le monde.
                if Overlord.MapMarkers.HideWorldEmblems then
                    Overlord.MapMarkers:HideWorldEmblems()
                end
                if Overlord.MapMarkers.HideCampaign then
                    Overlord.MapMarkers:HideCampaign()
                end
                -- (A front closed as far as we know too: the request carries our tokens, and a
                -- late client learns from the answer that it is open.)
                if newFront
                    and Overlord.Sync and Overlord.Sync.RequestConsultFrontSync then
                    Overlord.Sync:RequestConsultFrontSync(newFront.id)
                end
            end
            trackedMapID = newMapID
            overlayRefreshForced = true
            overlayRefreshAccum = 0
            driverState.worldAccum = driverState.worldInterval
            driverState.canvasInvalidHidden = false
            driverState.catchUpHidden = false
            Overlord.MapMarkers:HideCatchUpBanner()
            ResetMapLayoutKey()
        end
    end
    -- OnUpdate seulement quand la carte est ouverte
    local updateFrame = CreateFrame("Frame")
    updateFrame:Hide()
    self._updateFrame = updateFrame

    updateFrame:SetScript("OnUpdate", function(_, elapsed)
        if Overlord.InstanceSuspended then
            updateFrame:Hide()
            return
        end

        -- La carte affichee a change (clic droit vers le continent, clic sur une zone,
        -- fil d'Ariane) : traite a l'image meme, sans attendre le passage ralenti. Un
        -- appel et une comparaison par image, carte ouverte seulement. (Si le traitement
        -- echoue, la carte est quand meme tenue pour vue : pas de nouvel essai a chaque image.)
        local okShown, shownID = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
        if okShown and shownID and shownID > 0 and shownID ~= trackedMapID then
            if not pcall(OnDisplayedMapChanged, shownID) then trackedMapID = shownID end
        end

        -- Chemin visuel chaud : une seule transformation de frame a chaque image.
        -- Aucune resolution de front, reconstruction de pin ou lecture de contenu ici.
        if not driverState.worldGateSlow and cachedCanvas then
            Overlord.MapMarkers:SyncWorldOverlayTransform(cachedCanvas)
            driverState.hoverAccum = driverState.hoverAccum + (elapsed or 0)
            if driverState.hoverAccum >= 0.05 then
                driverState.hoverAccum = 0
                Overlord.MapMarkers:UpdateCompactHover()
                Overlord.MapMarkers:SettleZoneArcs()
                if Overlord.MapMarkers.UpdateCampaignHover then
                    Overlord.MapMarkers:UpdateCampaignHover()
                end
            end
        end

        driverState.worldAccum = driverState.worldAccum + (elapsed or 0)
        local worldDriverInterval = driverState.worldGateSlow and driverState.worldIdleInterval
            or ((overlayRefreshForced or driverState.worldLayoutPending)
                and driverState.worldDirtyInterval
                or driverState.worldInterval)
        if driverState.worldAccum < worldDriverInterval then return end
        local driverElapsed = driverState.worldAccum
        driverState.worldAccum = 0
        -- Gate WM avant canvas/layout : hors WM, un seul hide puis idle (~0 alloc/frame).
        if not Overlord.MapMarkers:AreWorldMapOverlaysShown() then
            driverState.worldGateSlow = true
            if not worldMapOverlaysHidden then
                HideAllOverlordWorldMapContent()
                worldMapOverlaysHidden = true
            end
            return
        end
        driverState.worldGateSlow = false
        worldMapOverlaysHidden = false

        local canvas = GetCanvas()
        -- Ne PAS tester canvas:IsVisible() : dans WoW 12.0+, ScrollContainer.Child
        -- peut retourner visible=false alors que la carte est ouverte.
        -- Le ticker est deja controle par OnShow/OnHide de WorldMapFrame.
        if not canvas then
            -- OnShow peut preceder la creation de ScrollContainer.Child. Ne pas mettre
            -- nil en cache pour toute l'ouverture : retenter au meme rythme borne que
            -- le canvas de largeur nulle.
            local nowRec = GetTime()
            if nowRec - lastCanvasRecoverAt >= CANVAS_RECOVER_INTERVAL then
                lastCanvasRecoverAt = nowRec
                local oldParent = cachedOverlayParent
                cachedCanvas = nil
                cachedOverlayParent = nil
                CacheCanvas()
                PurgeStaleOverlays(nil, cachedCanvas, oldParent, cachedOverlayParent)
                canvas = GetCanvas()
            end
            if not canvas then
                driverState.worldGateSlow = true
                if not driverState.canvasInvalidHidden then
                    Overlord.MapMarkers:HideAllOverlays()
                    Overlord.MapMarkers:HideEKDominance()
                    Overlord.MapMarkers:HideCatchUpBanner()
                    driverState.canvasInvalidHidden = true
                    driverState.catchUpHidden = false
                end
                return
            end
        end

        local cw = canvas:GetWidth()
        if not cw or cw == 0 then
            -- Canvas stale (souvent sortie arene / M+) : forcer une relecture du Child.
            local nowRec = GetTime()
            if nowRec - lastCanvasRecoverAt >= CANVAS_RECOVER_INTERVAL then
                lastCanvasRecoverAt = nowRec
                local oldParent = cachedOverlayParent
                cachedCanvas = nil
                cachedOverlayParent = nil
                CacheCanvas()
                PurgeStaleOverlays(canvas, cachedCanvas, oldParent, cachedOverlayParent)
                canvas = GetCanvas()
                cw = canvas and canvas:GetWidth() or 0
            end
            if not cw or cw == 0 then
                driverState.worldGateSlow = true
                if not driverState.canvasInvalidHidden then
                    Overlord.MapMarkers:HideAllOverlays()
                    Overlord.MapMarkers:HideEKDominance()
                    Overlord.MapMarkers:HideCatchUpBanner()
                    driverState.canvasInvalidHidden = true
                    driverState.catchUpHidden = false
                end
                return
            end
        end
        driverState.worldGateSlow = false
        Overlord.MapMarkers:SyncWorldOverlayTransform(canvas)

        -- Ne jamais consommer l'invalidation initiale avant que le repere du canvas
        -- soit reellement utilisable. A l'ouverture, Child peut deja avoir une taille
        -- non nulle alors que ses ancres (ou celles du viewport) sont encore nil :
        -- RefreshOverlays ne cree alors aucun cercle et, le contenu statique etant
        -- evenementiel, la carte peut rester vide jusqu'au prochain /reload.
        if not driverState.worldTransformValid
            or driverState.worldTransformCanvas ~= canvas then
            driverState.worldGateSlow = true
            if not driverState.canvasInvalidHidden then
                Overlord.MapMarkers:HideAllOverlays()
                Overlord.MapMarkers:HideEKDominance()
                Overlord.MapMarkers:HideCatchUpBanner()
                driverState.canvasInvalidHidden = true
                driverState.catchUpHidden = false
            end
            return
        end

        -- La carte peut afficher un front different de celui du joueur.
        -- JAMAIS appeler Activate() ici : Core.lua gere le front actif (position joueur).
        local mapID = ReadDisplayedMapID()
        -- GetMapID peut devenir disponible une frame apres OnShow. Garder le dirty
        -- flag arme et retenter au rythme idle, sans boucle lourde ni polling 20 Hz.
        if not mapID then
            driverState.worldGateSlow = true
            if not driverState.canvasInvalidHidden then
                Overlord.MapMarkers:HideAllOverlays()
                Overlord.MapMarkers:HideEKDominance()
                Overlord.MapMarkers:HideCatchUpBanner()
                driverState.canvasInvalidHidden = true
                driverState.catchUpHidden = false
            end
            return
        end
        driverState.canvasInvalidHidden = false
        local parent = GetOverlayParent()
        -- Zoom en cours : racine remise a l'echelle 1 avant de replacer les marqueurs.
        Overlord.MapMarkers:CommitWorldOverlayZoom(canvas)
        local layoutChanged = MapLayoutChanged(canvas, parent)
        -- From here to the end of this pass, the layers read the canvas without syncing it
        -- again (InDriverPass): it was synced and committed just above, in this frame.
        driverState.inPass, driverState.passAt = true, GetTime()
        -- Racine encore a l'echelle d'un zoom (commit impossible a cette image) : rester en attente.
        driverState.worldLayoutPending = driverState.worldTransformZoom ~= 1
        local contentRefresh = ShouldRefreshWorldMapOverlays(driverElapsed, mapID)
        local frontForMap = mapID and Overlord.Fronts and Overlord.Fronts:ResolveFrontByOverlayMapID(mapID)
        -- The campaign mode (MapStaff.lua) first: the layers below keep clear of it.
        if Overlord.MapMarkers.RefreshStaff and Overlord.MapMarkers:RefreshStaff(mapID, layoutChanged) then
            contentRefresh = true
        end
        -- 2.12.0: a front closed today is not drawn: its map is any other zone's (mines, keeps and
        -- outposts outside the fronts stay).
        if frontForMap and Overlord.Fronts:IsFrontClosed(frontForMap.id) then frontForMap = nil end
        -- Une seule resolution GK : le elseif doit matcher UNIQUEMENT sur carte locale fortin,
        -- sinon la branche GuildKeep avale toute la chaine (mines, EK, Kalimdor jamais atteints).
        local gkSite = Overlord.GuildKeep and mapID and Overlord.GuildKeep:ResolveSiteByMapID(mapID)
        local standaloneOutpostMap = not frontForMap and Overlord.Outpost and mapID
            and Overlord.Outpost.IsStandaloneOpenWorldDisplayMap
            and Overlord.Outpost:IsStandaloneOpenWorldDisplayMap(mapID)
        if frontForMap then
            if suppressFrontOverlaysUntilMapReopen and layoutChanged then
                -- Le canvas visible a rattrape le changement de front : reprendre sans forcer
                -- l'utilisateur a fermer / rouvrir la carte.
                suppressFrontOverlaysUntilMapReopen = false
            end
            if suppressFrontOverlaysUntilMapReopen then
                -- Quand le joueur change de front carte ouverte, WoW peut mettre GetMapID()
                -- a jour avant de remplacer le canvas visible. Ne pas peindre un front
                -- neuf sur l'ancienne carte : l'utilisateur rouvre la carte pour repartir propre.
                Overlord.MapMarkers:SetWorldMapOverlayMode("none")
                Overlord.MapMarkers._renderFront = nil
                Overlord.MapMarkers:HideAllOverlays()
                Overlord.MapMarkers:HideAllPaths()
            else
                Overlord.MapMarkers:SetWorldMapOverlayMode(Overlord.Zones:IsMineMapID(mapID) and "front_mine" or "front")
                Overlord.MapMarkers._renderFront = frontForMap
                -- Recalcul seulement a contentRefresh (2 Hz pour le temporel, sinon evenementiel) :
                -- la carte du joueur ne change pas
                -- assez vite pour justifier un pcall(C_Map.GetBestMapForUnit) a 60 Hz (chaque frame
                -- OnUpdate tant que la carte du front reste ouverte).
                if contentRefresh or cachedPlayerOnFrontFrontId ~= frontForMap.id then
                    local playerMapOk, playerMapID = pcall(C_Map.GetBestMapForUnit, "player")
                    cachedPlayerOnFront = playerMapOk and playerMapID
                        and Overlord.Fronts:IsFrontMapID(playerMapID, frontForMap.id) or false
                    cachedPlayerOnFrontFrontId = frontForMap.id
                end
                local playerOnFront = cachedPlayerOnFront
                -- Banniere catch-up : cache TTL (pas Chromie/PartySync a 60 Hz).
                local nowCatchUp = GetTime()
                local catchUpChanged = false
                if contentRefresh or (nowCatchUp - cachedCatchUpAt) >= CATCHUP_CACHE_TTL then
                    cachedCatchUpAt = nowCatchUp
                    local nextCatchUpValue = Overlord:IsInCatchUpPhase()
                    catchUpChanged = cachedCatchUpValue ~= nextCatchUpValue
                    cachedCatchUpValue = nextCatchUpValue
                end
                -- En sortie de catch-up, repeindre immediatement les couches cachees.
                if catchUpChanged then contentRefresh = true end
                if cachedCatchUpValue and playerOnFront then
                    if not driverState.catchUpHidden then
                        Overlord.MapMarkers:HideAllOverlays()
                        Overlord.MapMarkers:HideAllPaths()
                        Overlord.MapMarkers:ShowCatchUpBanner()
                        driverState.catchUpHidden = true
                    end
                else
                    driverState.catchUpHidden = false
                    Overlord.MapMarkers:HideCatchUpBanner()
                    if contentRefresh then
                        Overlord.MapMarkers:RefreshPaths()
                        local overlaysReady = Overlord.MapMarkers:RefreshOverlays()
                        if not overlaysReady then
                            -- Une ancre peut devenir indisponible entre la barriere ci-dessus
                            -- et la creation des frames. Conserver l'invalidation et dormir a
                            -- 2 Hz jusqu'au prochain essai ; aucune reconstruction par frame.
                            overlayRefreshForced = true
                            driverState.forcedNotBefore = math.max(
                                driverState.forcedNotBefore,
                                GetTime() + driverState.worldIdleInterval)
                            driverState.worldGateSlow = true
                        end
                        if Overlord.General and Overlord.General.RefreshWorldMapPins then
                            Overlord.General:RefreshWorldMapPins()
                        end
                    elseif layoutChanged then
                        Overlord.MapMarkers:RefreshPathLayouts()
                        Overlord.MapMarkers:RefreshOverlayLayouts()
                        -- Layout seul : pas de RefreshContinent (scan pins hors carte).
                        if Overlord.GeneralMap and Overlord.GeneralMap.Refresh then
                            Overlord.GeneralMap:Refresh()
                        end
                    end
                    if Overlord.Zones:IsMineMapID(mapID) and (contentRefresh or layoutChanged) then
                        Overlord.MapMarkers:RefreshMineOverlays(mapID)
                    end
                    if Overlord.Outpost and frontForMap
                        and (layoutChanged or contentRefresh
                            or (Overlord.MapMarkers.IsOutpostMapContentDirty
                                and Overlord.MapMarkers:IsOutpostMapContentDirty())) then
                        Overlord.MapMarkers:RefreshOutpostOverlays(mapID, frontForMap.id,
                            layoutChanged, contentRefresh)
                    end
                end
            end
        elseif standaloneOutpostMap then
            Overlord.MapMarkers:SetWorldMapOverlayMode("outpost")
            Overlord.MapMarkers._renderFront = nil
            local standaloneCacheKey = "outpost:" .. tostring(mapID)
            if contentRefresh or cachedPlayerOnFrontFrontId ~= standaloneCacheKey then
                local playerMapOk, playerMapID = pcall(C_Map.GetBestMapForUnit, "player")
                local playerSite = playerMapOk and playerMapID
                    and Overlord.Outpost:ResolveSiteByMapID(playerMapID) or nil
                cachedPlayerOnFront = playerSite ~= nil and Overlord.Outpost:ActsAlone(playerSite)
                cachedPlayerOnFrontFrontId = standaloneCacheKey
            end
            local nowCatchUp = GetTime()
            local catchUpChanged = false
            if contentRefresh or (nowCatchUp - cachedCatchUpAt) >= CATCHUP_CACHE_TTL then
                cachedCatchUpAt = nowCatchUp
                local nextCatchUpValue = Overlord:IsInCatchUpPhase(true)
                catchUpChanged = cachedCatchUpValue ~= nextCatchUpValue
                cachedCatchUpValue = nextCatchUpValue
            end
            if catchUpChanged then contentRefresh = true end
            if cachedCatchUpValue and cachedPlayerOnFront then
                if not driverState.catchUpHidden then
                    Overlord.MapMarkers:HideOutpostOverlays()
                    Overlord.MapMarkers:ShowCatchUpBanner()
                    driverState.catchUpHidden = true
                end
            else
                driverState.catchUpHidden = false
                Overlord.MapMarkers:HideCatchUpBanner()
                if layoutChanged or contentRefresh
                    or (Overlord.MapMarkers.IsOutpostMapContentDirty
                        and Overlord.MapMarkers:IsOutpostMapContentDirty()) then
                    Overlord.MapMarkers:RefreshOutpostOverlays(mapID, nil,
                        layoutChanged, contentRefresh)
                end
            end
            -- (The mines of this map stay, its front closed or not; those of another map go.)
            if layoutChanged or contentRefresh then Overlord.MapMarkers:RefreshMineOverlays(mapID) end
        elseif gkSite and Overlord.GuildKeep:IsKeepSiteDisplayMap(mapID, gkSite) then
            Overlord.MapMarkers:SetWorldMapOverlayMode("gk")
            Overlord.MapMarkers._renderFront = nil
            if layoutChanged or Overlord.MapMarkers:IsGuildKeepMapContentDirty()
                or Overlord.MapMarkers:IsGuildKeepOverlayLabelsMissing()
                or contentRefresh then
                Overlord.MapMarkers:RefreshGuildKeepOverlays(mapID, layoutChanged, contentRefresh)
            end
        elseif Overlord.Zones:IsMineMapID(mapID) then
            Overlord.MapMarkers:SetWorldMapOverlayMode("mine")
            Overlord.MapMarkers._renderFront = nil
            if contentRefresh or layoutChanged then
                Overlord.MapMarkers:RefreshMineOverlays(mapID)
            end
        elseif Overlord.MapMarkers:IsEKMap(mapID) then
            Overlord.MapMarkers:SetWorldMapOverlayMode("ek")
            Overlord.MapMarkers._renderFront = nil
            local ekContent = contentRefresh
            local keepDirty = Overlord.MapMarkers.IsGuildKeepMapContentDirty
                and Overlord.MapMarkers:IsGuildKeepMapContentDirty()
            local outpostDirty = Overlord.MapMarkers.IsOutpostMapContentDirty
                and Overlord.MapMarkers:IsOutpostMapContentDirty()
            -- Un pan/zoom modifie l'empreinte layout. Hors changement de geometrie ou de
            -- donnees, les pins sont deja correctement places : ne pas reconstruire leurs
            -- listes ni leurs tables seen a chaque frame de la carte continentale.
            if layoutChanged or contentRefresh or keepDirty then
                Overlord.MapMarkers:RefreshGuildKeepOverlays(mapID, layoutChanged, contentRefresh)
            end
            if Overlord.Fronts and Overlord.Fronts.activeFrontId
                and (layoutChanged or ekContent or outpostDirty) then
                Overlord.MapMarkers:RefreshOutpostOverlays(mapID, Overlord.Fronts.activeFrontId,
                    layoutChanged, ekContent)
            end
            if layoutChanged or contentRefresh then
                Overlord.MapMarkers:RefreshEKGoldMinePins()
                Overlord.MapMarkers:RefreshContinentGeneralPins()
            end
            -- Logos dominance : layout/contenu seulement (pas 60 Hz pan/zoom idle).
            if layoutChanged or contentRefresh then
                Overlord.MapMarkers:RefreshEKDominance(ekContent)
            end
        elseif Overlord.MapMarkers:IsKalimdorMap(mapID) then
            Overlord.MapMarkers:SetWorldMapOverlayMode("kalimdor")
            Overlord.MapMarkers._renderFront = nil
            local kalContent = contentRefresh
            local keepDirty = Overlord.MapMarkers.IsGuildKeepMapContentDirty
                and Overlord.MapMarkers:IsGuildKeepMapContentDirty()
            local outpostDirty = Overlord.MapMarkers.IsOutpostMapContentDirty
                and Overlord.MapMarkers:IsOutpostMapContentDirty()
            if layoutChanged or contentRefresh or keepDirty then
                Overlord.MapMarkers:RefreshGuildKeepOverlays(mapID, layoutChanged, contentRefresh)
            end
            if Overlord.Fronts and Overlord.Fronts.activeFrontId
                and (layoutChanged or kalContent or outpostDirty) then
                Overlord.MapMarkers:RefreshOutpostOverlays(mapID, Overlord.Fronts.activeFrontId,
                    layoutChanged, kalContent)
            end
            if layoutChanged or contentRefresh then
                Overlord.MapMarkers:RefreshContinentGeneralPins()
            end
            if layoutChanged or contentRefresh then
                Overlord.MapMarkers:RefreshEKDominance(kalContent)
            end
        elseif Overlord.MapMarkers:IsGuildKeepProjectionMap(mapID)
            and not Overlord.MapMarkers:IsEKMap(mapID) then
            Overlord.MapMarkers:SetWorldMapOverlayMode("gk_region")
            Overlord.MapMarkers._renderFront = nil
            if layoutChanged or contentRefresh or Overlord.MapMarkers:IsGuildKeepMapContentDirty()
                or Overlord.MapMarkers:IsOutpostMapContentDirty() then
                Overlord.MapMarkers:RefreshGuildKeepOverlays(mapID, layoutChanged, contentRefresh)
                if Overlord.Fronts and Overlord.Fronts.activeFrontId then
                    Overlord.MapMarkers:RefreshOutpostOverlays(mapID, Overlord.Fronts.activeFrontId,
                        layoutChanged, contentRefresh)
                end
            end
        else
            local hadFrontRender = Overlord.MapMarkers._renderFront
            Overlord.MapMarkers:SetWorldMapOverlayMode("none")
            Overlord.MapMarkers._renderFront = nil
            if hadFrontRender then
                Overlord.MapMarkers:HideWarfrontOverlays()
            end
        end

        -- Blasons de continent (carte du monde seulement) : apres la chaine, quelle que
        -- soit la branche prise par la carte Azeroth. Hors carte du monde : une comparaison.
        if Overlord.MapMarkers.RefreshWorldEmblems then
            Overlord.MapMarkers:RefreshWorldEmblems(mapID, layoutChanged, contentRefresh)
        end
        -- The moving front (MapCampaign.lua): the line of a continent, the banner of a closed
        -- front or of a besieged city.
        if Overlord.MapMarkers.RefreshCampaign then
            Overlord.MapMarkers:RefreshCampaign(mapID, layoutChanged)
        end
        -- Gurubashi Arena (Arena.lua): its holder on the Stranglethorn map, whatever the branch.
        if Overlord.Arena and Overlord.Arena.RefreshMapPin then
            Overlord.Arena:RefreshMapPin(mapID, layoutChanged, contentRefresh)
        end

        -- Hommage guilde (Durotar, Kalimdor…) : copie exacte pins fortin.
        -- layoutChanged (pas "true" fige) : RefreshGuildHonorOverlays fait un early-return sur
        -- (not layoutChanged and not contentRefresh) -- forcer true ici annulait ce garde-fou et
        -- relancait la boucle GuildHonorSites + le refresh complet a chaque frame (~60 Hz) tant que
        -- la carte EK/Kalimdor restait ouverte, meme sans pan/zoom ni changement de contenu.
        if Overlord.MapMarkers:IsEKMap(mapID) or Overlord.MapMarkers:IsKalimdorMap(mapID) then
            if Overlord.MapMarkers.RefreshGuildHonorOverlays then
                Overlord.MapMarkers:RefreshGuildHonorOverlays(mapID, layoutChanged, contentRefresh)
            end
        elseif layoutChanged or contentRefresh then
            if Overlord.MapMarkers.RefreshGuildHonorOverlays then
                Overlord.MapMarkers:RefreshGuildHonorOverlays(mapID, layoutChanged, contentRefresh)
            end
        end
        driverState.inPass = false
    end)

    WorldMapFrame:HookScript("OnShow", function()
        if Overlord.InstanceSuspended then return end
        suppressFrontOverlaysUntilMapReopen = false
        -- La carte s'ouvre sur une autre carte que la derniere vue (Blizzard l'a changee
        -- carte fermee, quand notre pilote ne tourne pas) : meme traitement qu'un
        -- changement carte ouverte. trackedMapID n'est jamais remis a nil : un reset
        -- provoquait un clignotement (OnUpdate ne trouvait pas de front pendant ~0.3s).
        if WorldMapFrame.GetMapID then
            local ok, newID = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
            if ok and newID and newID > 0 and newID ~= trackedMapID then
                if not pcall(OnDisplayedMapChanged, newID) then trackedMapID = newID end
            end
        end
        local oldCanvas = cachedCanvas
        local oldParent = cachedOverlayParent
        cachedCanvas = nil
        cachedOverlayParent = nil
        CacheCanvas()
        PurgeStaleOverlays(oldCanvas, cachedCanvas, oldParent, cachedOverlayParent)
        driverState.overlaySetGen = driverState.overlaySetGen + 1
        overlayRefreshForced = true
        overlayRefreshAccum = 0
        driverState.worldAccum = driverState.worldInterval
        driverState.worldGateSlow = false
        driverState.canvasInvalidHidden = false
        driverState.catchUpHidden = false
        -- The first tick measures the canvas anyway (MapLayoutChanged compares real sizes and
        -- offsets): force a relayout only when the canvas itself was swapped.
        if cachedCanvas ~= oldCanvas or cachedOverlayParent ~= oldParent
            or not driverState.worldTransformValid or driverState.worldTransformCanvas ~= cachedCanvas then
            ResetMapLayoutKey()
        end
        -- UI scale changed while closed: layout ratios do not move, but glyph widths do.
        -- Same teardown as before the circles were kept, so every name is measured again.
        local closedScale = driverState.closedParentScale
        driverState.closedParentScale = nil
        local openScale = cachedOverlayParent and cachedOverlayParent:GetEffectiveScale()
        if closedScale and openScale and math.abs(openScale - closedScale) > 0.0005 then
            Overlord.MapMarkers:HideWarfrontOverlays()
            ResetMapLayoutKey()
        end
        updateFrame:Show()
    end)
    WorldMapFrame:HookScript("OnHide", function()
        -- WoW 12.0.5 : ne rien faire en instance (evite taint)
        if Overlord.InstanceSuspended then return end
        suppressFrontOverlaysUntilMapReopen = false
        worldMapOverlaysHidden = false
        -- Pas de nom « survole » resurgi a la prochaine ouverture (mode compact).
        local hovered = Overlord.MapMarkers._compactHover
        if hovered then
            hovered._olHover = nil
            Overlord.MapMarkers._compactHover = nil
        end
        Overlord.MapMarkers:ShowPointHolder(nil)
        -- The kept circles are tested afresh at reopen, not answered from the hover memo.
        driverState.overlaySetGen = driverState.overlaySetGen + 1
        driverState.worldAccum = driverState.worldInterval
        driverState.worldGateSlow = false
        driverState.canvasInvalidHidden = false
        driverState.catchUpHidden = false
        updateFrame:Hide()
        -- Remembered so a UI scale change made while closed re-measures the names at reopen.
        driverState.closedParentScale = cachedOverlayParent and cachedOverlayParent:GetEffectiveScale() or nil
        Overlord.MapMarkers:HideAllOverlays(true)
        Overlord.MapMarkers:HideEKDominance()
        Overlord.MapMarkers:HideMineOverlays()
        Overlord.MapMarkers:HideGuildKeepOverlays()
        if Overlord.MapMarkers.HideGuildHonorOverlays then
            Overlord.MapMarkers:HideGuildHonorOverlays()
        end
    end)

    -- Si la carte etait deja ouverte quand le module s'initialise, OnShow ne repasse pas.
    -- On demarre donc le ticker manuellement pour peindre les overlays du front courant.
    if WorldMapFrame:IsShown() then
        if WorldMapFrame.GetMapID then
            local ok, newID = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
            if ok and newID and newID > 0 then
                trackedMapID = newID
            end
        end
        local oldCanvas = cachedCanvas
        local oldParent = cachedOverlayParent
        cachedCanvas = nil
        cachedOverlayParent = nil
        CacheCanvas()
        PurgeStaleOverlays(oldCanvas, cachedCanvas, oldParent, cachedOverlayParent)
        overlayRefreshForced = true
        overlayRefreshAccum = 0
        driverState.worldAccum = driverState.worldInterval
        driverState.worldGateSlow = false
        driverState.canvasInvalidHidden = false
        driverState.catchUpHidden = false
        ResetMapLayoutKey()
        updateFrame:Show()
    end
end

local CIRCLE_MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMaskSmall"

-- Edge of the capture circles, drawn like Blizzard's quest objective areas: a light rim
-- fading inward, plus a short halo outside (Textures/zone_rim, white, tinted here). The
-- circle edge sits at 116 px of the 128 px half-texture, hence the size factor. With no
-- solid ring under it, the fill is drawn a little stronger and the rim is lightened.
local ZONE_RIM = {
    texture = "Interface\\AddOns\\Overlord\\Textures\\zone_rim",
    scale = 128 / 116,
    fill = 1.5,
    alpha = 1.45,
    light = 0.45,
}

local function StyleZoneRim(tex, r, g, b, alpha)
    local k = ZONE_RIM.light
    tex:SetVertexColor(r + (1 - r) * k, g + (1 - g) * k, b + (1 - b) * k)
    tex:SetAlpha(math.min(1, alpha * ZONE_RIM.alpha))
end

local function AddCircleMask(frame, tex)
    pcall(function()
        local mask = frame:CreateMaskTexture()
        mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(tex)
        tex:AddMaskTexture(mask)
    end)
end

function Overlord.MapMarkers:CreateZoneOverlay(zone)
    local canvas = GetCanvas()
    local parent = GetOverlayParent()
    if not canvas or not parent then return nil end

    -- Reutilise un overlay rendu au pool lors d'un changement de canvas : tous les
    -- visuels (tailles, couleurs, textes, position) sont reappliques par UpdateOverlay.
    local pooled = table.remove(overlayFramePool)
    if pooled then
        pooled:SetParent(parent)
        pooled:SetFrameStrata(parent:GetFrameStrata())
        pooled:SetFrameLevel(parent:GetFrameLevel() + 1)
        pooled.zone = zone
        pooled._olSnapD = nil
        pooled._olGeomSerial = nil
        pooled._olRibbonKey = nil
        pooled._olRibbonInit = nil
        pooled._olRibbonOk = nil
        pooled._olHover = nil
        ZoneArc.Hide(pooled)
        pooled._olArcStatus = nil
        pooled._olShowTitles = nil
        if Overlord.MapMarkers._compactHover == pooled then
            Overlord.MapMarkers._compactHover = nil
            Overlord.MapMarkers:ShowPointHolder(nil)
        end
        if pooled.titleRibbonLeft then pooled.titleRibbonLeft:Hide() end
        if pooled.titleRibbonMid then pooled.titleRibbonMid:Hide() end
        if pooled.titleRibbonRight then pooled.titleRibbonRight:Hide() end
        if not pooled.titleBg then
            local titleBg = pooled:CreateTexture(nil, "ARTWORK", nil, 7)
            titleBg:Hide()
            pooled.titleBg = titleBg
        end
        pooled:Hide()
        return pooled
    end

    local frame = Overlord.MapMarkers.BuildZoneOverlay(parent)
    frame.zone = zone
    return frame
end

-- A circle's frame and regions, hidden, under parent (the map layer, or the hidden holder
-- of PrewarmMapPools). Everything shown is set by CreateZoneOverlay and UpdateOverlay.
function Overlord.MapMarkers.BuildZoneOverlay(parent)
    local frame = Overlord.MapMarkers.NewFrame("Frame", parent)
    frame:SetFrameStrata(parent:GetFrameStrata())
    frame:SetFrameLevel(parent:GetFrameLevel() + 1)

    local fill = frame:CreateTexture(nil, "ARTWORK")
    fill:SetAllPoints()
    fill:SetColorTexture(1, 0, 0)
    fill:SetAlpha(0.25)
    frame.fill = fill
    AddCircleMask(frame, fill)

    local border = frame:CreateTexture(nil, "ARTWORK", nil, 2)
    border:SetPoint("CENTER")
    border:SetTexture(ZONE_RIM.texture)
    StyleZoneRim(border, 1, 0, 0, 0.5)
    frame.border = border

    -- Ruban Warboard natif (UI-Frame-Neutral-Ribbon).
    local titleBg = frame:CreateTexture(nil, "ARTWORK", nil, 7)
    titleBg:Hide()
    frame.titleBg = titleBg

    local text = frame:CreateFontString(nil, "OVERLAY")
    text:SetFont(ZONE_TITLE_FONT, 14)
    text:SetJustifyH("CENTER")
    text:SetJustifyV("MIDDLE")
    text:SetWordWrap(false)
    text:SetNonSpaceWrap(false)
    text:SetPoint("CENTER", 0, 14)
    text:SetShadowOffset(0, 0)
    frame.text = text

    local subtext = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subtext:SetPoint("TOP", text, "BOTTOM", 0, -4)
    subtext:SetShadowOffset(0, 0)
    frame.subtext = subtext

    local subtext2 = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subtext2:SetPoint("TOP", subtext, "BOTTOM", 0, -4)
    subtext2:SetShadowOffset(0, 0)
    frame.subtext2 = subtext2

    -- Icone warfront positionnee sous le sous-titre (masquee initialement)
    local iconTex = frame:CreateTexture(nil, "OVERLAY")
    iconTex:SetPoint("CENTER", 0, 0)
    iconTex:Hide()
    frame.iconTex = iconTex
    -- Second layer of the attack icon (Zones.ApplyZoneMapIcon), on the same spot.
    local iconGlow = frame:CreateTexture(nil, "OVERLAY", nil, 1)
    iconGlow:SetAllPoints(iconTex)
    iconGlow:Hide()
    frame.iconGlow = iconGlow

    frame:Hide()
    return frame
end

-- Couleurs de zone basees sur le proprietaire (bleu=allie, rouge=ennemi)
-- Multiplicateur d'opacite carte monde (option utilisateur ; minimap et mines non concernes)
local function GetMapOverlayOpacityScale()
    local v = OverlordDB and OverlordDB.config and OverlordDB.config.mapOverlayOpacity
    if v == nil then return 1.0 end
    v = tonumber(v) or 1.0
    if v < 0.2 then v = 0.2 end
    if v > 1.0 then v = 1.0 end
    return v
end

-- Multiplicateur d'opacite cercles de capture sur la minimap (option utilisateur ; mines / forets non concernes)
local function GetMinimapOverlayOpacityScale()
    local v = OverlordDB and OverlordDB.config and OverlordDB.config.minimapOverlayOpacity
    if v == nil then return 1.0 end
    v = tonumber(v) or 1.0
    if v < 0.2 then v = 0.2 end
    if v > 1.0 then v = 1.0 end
    return v
end

-- Opacite des icones de point de capture sur la carte du monde (50 % par defaut :
-- a pleine opacite elles masquaient les points de quete dans les villes).
function Overlord.MapMarkers.GetMapIconOpacity()
    local v = tonumber(OverlordDB and OverlordDB.config and OverlordDB.config.mapIconOpacity) or 0.5
    if v < 0 then v = 0 end
    if v > 1.0 then v = 1.0 end
    return v
end

-- Taille des icones de carte (capitales, objectifs, forteresses, avant-postes) :
-- 50 a 150 %, 100 % par defaut (demande joueur 1.3.6 : capitales trop grandes).
function Overlord.MapMarkers.GetMapIconScale()
    local v = tonumber(OverlordDB and OverlordDB.config and OverlordDB.config.mapIconScale) or 1
    if v < 0.5 then v = 0.5 elseif v > 1.5 then v = 1.5 end
    return v
end

local function GetFactionZoneColors(zone, attackable)
    if Overlord.IsLoginZoneDisplayPending and Overlord:IsLoginZoneDisplayPending(zone) then
        return 0.55, 0.55, 0.48, 0.12, 0.34
    end
    local pf = Overlord.PlayerFaction
    if zone.status == "in_progress" then
        return 1, 0.45, 0.05, 0.38, 0.72
    elseif attackable then
        -- 2.0.3: a point the player's faction can take now (Zones:IsZoneAttackable).
        local c = Overlord.Zones.ATTACK_COLOR
        return c[1], c[2], c[3], 0.25, 0.55
    elseif not zone.owner then
        if zone.status == "available" then
            return 0.62, 0.65, 0.60, 0.34, 0.58
        end
        return 0.48, 0.51, 0.54, 0.10, 0.22
    elseif zone.owner == pf then
        if pf == "Alliance" then
            return 0.15, 0.45, 0.85, 0.25, 0.5
        else
            return 0.72, 0.12, 0.10, 0.25, 0.5
        end
    elseif zone.owner and zone.owner ~= pf then
        if pf == "Alliance" then
            return 0.85, 0.15, 0.15, 0.25, 0.5
        else
            return 0.20, 0.50, 0.90, 0.25, 0.5
        end
    elseif zone.status == "available" then
        return 1, 0.8, 0, 0.25, 0.55
    else
        return 0.4, 0.4, 0.4, 0.08, 0.2
    end
end

-- Icone sous le statut quand le nom est affiche, seule au centre du cercle sinon.
-- Plafond 48 px (x taille d'icone), comme la police du titre plafonnee a 24 px.
local function AnchorZoneIcon(overlay, labelDiameter, labelShown, hasSub2)
    local scale = Overlord.MapMarkers.GetMapIconScale()
    local iconSize = math.min(48 * scale, math.max(6, labelDiameter * 0.28 * scale))
    local key = (labelShown and (hasSub2 and "2" or "1") or "c") .. ":" .. iconSize
    if overlay._olIconLayoutKey == key then return end
    overlay._olIconLayoutKey = key
    overlay.iconTex:ClearAllPoints()
    if labelShown then
        overlay.iconTex:SetPoint("TOP", hasSub2 and overlay.subtext2 or overlay.subtext, "BOTTOM", 0, 1)
    else
        overlay.iconTex:SetPoint("CENTER", overlay, "CENTER", 0, 0)
    end
    overlay.iconTex:SetSize(iconSize, iconSize)
end

function Overlord.MapMarkers:UpdateOverlayLayout(overlay)
    local zone = overlay.zone
    local canvas = GetCanvas()
    local parent = GetOverlayParent()
    if not canvas or not parent then return end

    -- Placement inputs unchanged since this circle was placed (canvas and layer read this
    -- frame by MapLayoutChanged, same zone data, pin cache untouched): the placement would
    -- give the same point and size, so it is kept (2 Hz content passes, hover repaints).
    local st = driverState
    local center = zone and zone.center
    local captureScale = Overlord.Fronts and Overlord.Fronts.CaptureRadiusScale
    local diameter, labelDiameter
    if overlay._olGeomSerial ~= nil and overlay._olGeomSerial == st.geomSerial
        and st.geomAt == GetTime() and st.geomCanvas == canvas and st.geomParent == parent
        and overlay._olGeomZone == zone and center
        and overlay._olGeomCx == center[1] and overlay._olGeomCy == center[2]
        and overlay._olGeomR == zone.radius and overlay._olGeomLR == zone.labelRadius
        and overlay._olGeomCRS == captureScale and overlay._olPinParent == parent
        and overlay._olLastOx == overlay._olGeomOx and overlay._olLastOy == overlay._olGeomOy
        and overlay._olLastSz == overlay._olGeomSz then
        diameter, labelDiameter = overlay._olGeomD, overlay._olGeomLabelD
        if not overlay:IsShown() then overlay:Show() end
    else
        overlay._olGeomSerial = nil
        diameter = PlaceWorldMapCircleOverlay(overlay, zone, canvas, parent, GetFrontOverlayDiameter)
        if not diameter then return end
        labelDiameter = GetFrontOverlayLabelDiameter(zone, canvas, parent) or diameter
        -- Stamped only when the readings are this frame's (driver pass), never from an
        -- older pass.
        if st.geomAt == GetTime() and st.geomCanvas == canvas and st.geomParent == parent then
            overlay._olGeomSerial = st.geomSerial
            overlay._olGeomZone = zone
            overlay._olGeomCx, overlay._olGeomCy = center[1], center[2]
            overlay._olGeomR, overlay._olGeomLR, overlay._olGeomCRS = zone.radius, zone.labelRadius, captureScale
            overlay._olGeomOx, overlay._olGeomOy, overlay._olGeomSz =
                overlay._olLastOx, overlay._olLastOy, overlay._olLastSz
            overlay._olGeomD, overlay._olGeomLabelD = diameter, labelDiameter
        end
    end
    local snapD = math.floor(diameter + 0.5)
    local showTitles = IsZoneLabelShown(overlay)
    if overlay._olSnapD and overlay._olSnapD ~= snapD then
        ZoneArc.settleAt = GetTime() + ZoneArc.SETTLE
    end

    -- Pan sans zoom : le cercle bouge seul ; texte/icone suivent le frame sans ClearAllPoints.
    if overlay._olSnapD == snapD and overlay._olLabelDiameter == labelDiameter
        and overlay._olShowTitles == showTitles then
        return
    end
    if overlay._olShowTitles ~= showTitles then
        -- La branche d'affichage masque/reancre des FontString. Forcer un repaint
        -- de contenu lors de la reactivation pour restaurer texte et sous-titres.
        overlay._olPaintValid = false
        -- Un point qui montre son bandeau (survol, prise en cours, mode complet) passe
        -- au-dessus des noms courbes de ses voisins, poses un niveau plus haut que
        -- leur cercle.
        overlay:SetFrameLevel(parent:GetFrameLevel() + (showTitles and 3 or 1))
    end
    overlay._olSnapD = snapD
    overlay._olLabelDiameter = labelDiameter
    overlay._olShowTitles = showTitles

    overlay.border:SetSize(snapD * ZONE_RIM.scale, snapD * ZONE_RIM.scale)

    -- Half-point sizes (as ZoneArc.FontSize): a zoom step no longer asks for a new font
    -- size every frame. Hidden texts (compact map) need nothing: showing them changes
    -- showTitles, which skips the early return above and lays them out then.
    if showTitles then
        local titleSz = math.floor(math.max(9, math.min(24, labelDiameter * 0.14)) * 2 + 0.5) / 2
        local subSz = math.floor(math.max(7, math.min(18, labelDiameter * 0.10)) * 2 + 0.5) / 2
        local titleYOffset = math.max(12, labelDiameter * 0.16)
        if overlay._olTitleSz ~= titleSz then
            overlay.text:SetFont(ZONE_TITLE_FONT, titleSz)
            overlay._olTitleSz = titleSz
        end
        overlay.text:ClearAllPoints()
        overlay.text:SetPoint("CENTER", overlay, "CENTER", 0, titleYOffset)
        local subFontChanged = overlay._olSubSz ~= subSz
        local subFont = subFontChanged
            and Overlord.UI.ResolveLocalizedFontPath(GameFontNormalSmall, "Fonts\\FRIZQT__.TTF")
        if subFontChanged then overlay.subtext:SetFont(subFont, subSz, "") end
        overlay.subtext:ClearAllPoints()
        overlay.subtext:SetPoint("TOP", overlay.text, "BOTTOM", 0, -math.max(1, subSz * 0.08))
        if subFontChanged then
            overlay.subtext2:SetFont(subFont, subSz, "")
            overlay._olSubSz = subSz
        end
        overlay.subtext2:ClearAllPoints()
        overlay.subtext2:SetPoint("TOP", overlay.subtext, "BOTTOM", 0, -math.max(1, subSz * 0.06))
    end

    overlay._olIconLayoutKey = nil
    if overlay.iconTex and overlay.iconTex:IsShown() then
        AnchorZoneIcon(overlay, labelDiameter, showTitles, overlay.subtext2:GetText() ~= "")
    end
    overlay._olRibbonKey = nil
    LayoutZoneTitleRibbon(overlay, showTitles)
    if ZoneArc.settleAt then
        ZoneArc.Rescale(overlay, snapD, labelDiameter, not showTitles)
    else
        ZoneArc.Layout(overlay, snapD, labelDiameter, not showTitles)
    end
end

-- A zone being captured "breathes": a masked glow in the zone colour fades in and
-- out (0.9 s each way). Created on first use; animations of hidden overlays do
-- not run, so a closed world map costs nothing.
local function SetOverlayPulse(overlay, active, r, g, b, alpha)
    if not active or not overlay.CreateAnimationGroup then
        if overlay.pulse and overlay.pulse:IsShown() then
            overlay.pulseAnim:Stop()
            overlay.pulse:Hide()
        end
        return
    end
    if not overlay.pulse then
        local pulse = overlay:CreateTexture(nil, "ARTWORK", nil, 1)
        pulse:SetAllPoints()
        pulse:SetColorTexture(1, 1, 1)
        pulse:SetAlpha(0)
        AddCircleMask(overlay, pulse)
        local group = pulse:CreateAnimationGroup()
        group:SetLooping("BOUNCE")
        local fade = group:CreateAnimation("Alpha")
        fade:SetDuration(0.9)
        fade:SetSmoothing("IN_OUT")
        overlay.pulse, overlay.pulseAnim, overlay.pulseFade = pulse, group, fade
    end
    overlay.pulse:SetColorTexture(r, g, b)
    if overlay._olPulseAlpha ~= alpha then
        overlay._olPulseAlpha = alpha
        overlay.pulseAnim:Stop()
        overlay.pulseFade:SetFromAlpha(0)
        overlay.pulseFade:SetToAlpha(alpha)
    end
    overlay.pulse:Show()
    if not overlay.pulseAnim:IsPlaying() then overlay.pulseAnim:Play() end
end

-- A zone being captured keeps its defender's colour, crossed by stripes in the
-- attacker's (Textures/zone_stripes: white, tileable, tinted here). Two tiles across
-- the circle whatever its size, so a zoom changes nothing; static, so a frame costs
-- nothing. Created on first use. (One table for the helpers too: the main chunk is near
-- Lua's 200 locals.)
local ZONE_STRIPES = {
    texture = "Interface\\AddOns\\Overlord\\Textures\\zone_stripes",
    tiles = 2,
    alpha = 0.6,
    fill = 0.25,
}

-- The faction hues of GetFactionZoneColors, for the attacker and the defender of a capture.
function ZONE_STRIPES.Hue(faction)
    local pf = Overlord.PlayerFaction
    if faction == "Alliance" then
        if pf == "Alliance" then return 0.15, 0.45, 0.85 end
        return 0.20, 0.50, 0.90
    elseif faction == "Horde" then
        if pf == "Horde" then return 0.72, 0.12, 0.10 end
        return 0.85, 0.15, 0.15
    end
    return nil
end

function ZONE_STRIPES.Set(overlay, active, r, g, b, alpha)
    if not active then
        if overlay.stripes and overlay.stripes:IsShown() then overlay.stripes:Hide() end
        return
    end
    if not overlay.stripes then
        local stripes = overlay:CreateTexture(nil, "ARTWORK", nil, 1)
        stripes:SetAllPoints()
        stripes:SetTexture(ZONE_STRIPES.texture, "REPEAT", "REPEAT")
        stripes:SetTexCoord(0, ZONE_STRIPES.tiles, 0, ZONE_STRIPES.tiles)
        AddCircleMask(overlay, stripes)
        overlay.stripes = stripes
    end
    overlay.stripes:SetVertexColor(r, g, b)
    overlay.stripes:SetAlpha(alpha)
    overlay.stripes:Show()
end

function Overlord.MapMarkers:UpdateOverlay(overlay)
    local zone = overlay.zone
    local canvas = GetCanvas()
    local parent = GetOverlayParent()
    if not canvas or not parent then return end

    local cw = canvas:GetWidth()
    if not cw or cw == 0 then return end

    self:UpdateOverlayLayout(overlay)

    local diameter = overlay:GetWidth()
    local labelDiameter = overlay._olLabelDiameter or diameter
    local pf = Overlord.PlayerFaction
    local st = ""
    local st2 = ""
    local renderFid = self._renderFront and self._renderFront.id
    local onTruce, truceRemaining = Overlord.Zones:IsFrontOnTruce(zone.id, renderFid, true)
    local loginPending = Overlord.IsLoginZoneDisplayPending
        and Overlord:IsLoginZoneDisplayPending(zone)
    local attackable = not loginPending and Overlord.Zones:IsZoneAttackable(zone, onTruce and true or false)
    local r, g, b, fa, ba = GetFactionZoneColors(zone, attackable)
    -- On the yellow circle the curved name takes the banners' brown (ZoneArc.DARK).
    overlay._olArcDark = attackable or nil

    if loginPending then
        st = L.MAP_SYNC_PENDING or L.MAP_NEUTRAL or "SYNC"
    elseif onTruce then
        -- The truce is the front's: every circle shows the same text, which only changes
        -- with the whole second (FormatDuration floors). Built once per second, not per circle.
        local truceSec = math.max(0, math.floor(truceRemaining))
        local label = L.SIEGE_COOLDOWN_LABEL
        if driverState.truceTextSec ~= truceSec or driverState.truceTextLabel ~= label
            or driverState.truceText == nil then
            driverState.truceText = string.format(label, Overlord.Zones:FormatDuration(truceRemaining))
            driverState.truceTextSec, driverState.truceTextLabel = truceSec, label
        end
        st = driverState.truceText
    elseif zone.status == "in_progress" then
        local elapsed = (Overlord.Zones and Overlord.Zones.GetObserverHoldTimeElapsed)
            and Overlord.Zones:GetObserverHoldTimeElapsed(zone) or (zone.holdTimeElapsed or 0)
        local rest = math.max(0, (zone.holdTimeRequired or 120) - elapsed)
        local timer = string.format("%d:%02d", math.floor(rest / 60), math.floor(rest % 60))
        st = timer
    elseif zone.owner == pf then
        st = pf
    elseif zone.owner and zone.owner ~= pf then
        st = zone.owner
    elseif not zone.owner and zone.status == "available" then
        st = L.MAP_AVAILABLE
    elseif not zone.owner then
        st = L.MAP_NEUTRAL
    elseif zone.status == "available" then
        st = L.MAP_AVAILABLE
    else
        st = L.MAP_LOCKED
    end

    if zone.isCapital and not onTruce and not loginPending then
        if zone.status == "in_progress" then
            if st2 == "" then st2 = L.MAP_CAPITAL_LABEL end
        elseif zone.owner then
            st = L.MAP_CAPITAL_LABEL
        end
    end
    -- The lead in kills that will take this point (FrontPush.lua), once its owner is known. Written in the
    -- circle too, in the colour of the enemy when it is his.
    local push, pushOurs = nil, nil
    if not loginPending and not onTruce and zone.status ~= "in_progress" and Overlord.FrontPush then
        push, pushOurs = Overlord.FrontPush:Shown(zone)
        st = push or st
    end

    -- Mode compact : « SYNCING » reste ecrit dans le cercle (arc du bas, voir ZoneArc).
    overlay._olArcStatus = (loginPending or push) and st or nil
    local pushed = push ~= nil and not pushOurs
    local opacityScale = GetMapOverlayOpacityScale()
    -- A capture keeps its orange rim; the fill takes the defender's colour (grey for a
    -- neutral point) under stripes in the attacker's.
    local capturing = zone.status == "in_progress" and not onTruce and not loginPending
    local fr, fg, fb = r, g, b
    local sr, sg, sb
    if capturing then
        sr, sg, sb = ZONE_STRIPES.Hue(zone.owner)
        if sr then
            local dr, dg, db = ZONE_STRIPES.Hue(Overlord.Zones:GetInterruptedCaptureRevertOwner(zone))
            fr, fg, fb = dr or 0.62, dg or 0.65, db or 0.60
            fa = ZONE_STRIPES.fill
        end
    end
    -- Before the paint cache: pulse and stripes follow the status even when nothing else changed.
    SetOverlayPulse(overlay, capturing, sr or r, sg or g, sb or b, 0.32 * opacityScale)
    ZONE_STRIPES.Set(overlay, sr ~= nil, sr, sg, sb, ZONE_STRIPES.alpha * opacityScale)
    local borderAlpha = ba * opacityScale
    local fillAlpha = fa * opacityScale
    local iconAtlas = Overlord.Zones:GetZoneMapIconAtlas(zone, true, attackable)
    local iconAlpha = Overlord.MapMarkers.GetMapIconOpacity()
    local iconScale = Overlord.MapMarkers.GetMapIconScale()
    if overlay._olPaintValid
        and overlay._olPaintIconAlpha == iconAlpha
        and overlay._olPaintIconScale == iconScale
        and overlay._olPaintName == zone.name
        and overlay._olPaintSt == st
        and overlay._olPaintPushed == pushed
        and overlay._olPaintSt2 == st2
        and overlay._olPaintR == r and overlay._olPaintG == g and overlay._olPaintB == b
        and overlay._olPaintFR == fr and overlay._olPaintFG == fg and overlay._olPaintFB == fb
        and overlay._olPaintFillAlpha == fillAlpha
        and overlay._olPaintBorderAlpha == borderAlpha
        and overlay._olPaintIconAtlas == iconAtlas then
        return
    end
    overlay._olPaintValid = true
    overlay._olPaintName = zone.name
    overlay._olPaintSt = st
    overlay._olPaintPushed = pushed
    overlay._olPaintSt2 = st2
    overlay._olPaintR, overlay._olPaintG, overlay._olPaintB = r, g, b
    overlay._olPaintFR, overlay._olPaintFG, overlay._olPaintFB = fr, fg, fb
    overlay._olPaintFillAlpha = fillAlpha
    overlay._olPaintBorderAlpha = borderAlpha
    overlay._olPaintIconAtlas = iconAtlas
    overlay._olPaintIconAlpha = iconAlpha
    overlay._olPaintIconScale = iconScale
    overlay.fill:Show()
    overlay.fill:SetColorTexture(fr, fg, fb)
    overlay.fill:SetAlpha(math.min(1, fillAlpha * ZONE_RIM.fill))
    StyleZoneRim(overlay.border, r, g, b, borderAlpha)
    -- Titre sur ruban parchemin : brun fonce (style Warboard). Sous-titres restent dores.
    overlay.text:SetTextColor(ZONE_TITLE_PARCHMENT_R, ZONE_TITLE_PARCHMENT_G, ZONE_TITLE_PARCHMENT_B)
    overlay.text:SetShadowColor(0, 0, 0, 0)
    overlay.text:SetShadowOffset(0, 0)

    overlay.text:SetText(zone.name)
    overlay.subtext:SetText(st)
    overlay.subtext2:SetText(st2)
    overlay.text:Show()
    overlay.subtext:Show()
    overlay.subtext2:Show()
    LayoutZoneTitleRibbon(overlay, overlay._olShowTitles)
    if not ZoneArc.settleAt then
        ZoneArc.Layout(overlay, overlay._olSnapD, overlay._olLabelDiameter, not overlay._olShowTitles)
    end
    if pushed then
        overlay.subtext:SetTextColor(ZONE_STRIPES.Hue(Overlord.PlayerFaction == "Alliance" and "Horde" or "Alliance"))
    else
        overlay.subtext:SetTextColor(ZONE_TEXT_GOLD_R, ZONE_TEXT_GOLD_G, ZONE_TEXT_GOLD_B)
    end
    overlay.subtext:SetShadowColor(0, 0, 0, 0)
    overlay.subtext:SetShadowOffset(0, 0)
    overlay.subtext2:SetTextColor(ZONE_TEXT_GOLD_R, ZONE_TEXT_GOLD_G, ZONE_TEXT_GOLD_B)
    overlay.subtext2:SetShadowColor(0, 0, 0, 0)
    overlay.subtext2:SetShadowOffset(0, 0)

    -- Icone : bannieres Warfronts (objectifs) ; MainHall (capitales) ; masquee si conteste avec owner
    if overlay.iconTex then
        if iconAtlas then
            AnchorZoneIcon(overlay, labelDiameter, overlay._olShowTitles, st2 ~= "")
            Overlord.Zones:ApplyZoneMapIcon(overlay.iconTex, iconAtlas, overlay.iconGlow)
            overlay.iconTex:SetAlpha(iconAlpha)
            if overlay.iconGlow then overlay.iconGlow:SetAlpha(iconAlpha) end
            overlay.iconTex:Show()
        else
            overlay.iconTex:Hide()
            if overlay.iconGlow then overlay.iconGlow:Hide() end
            overlay._olIconLayoutKey = nil
        end
    end
end

-- Repositionnement geometrique seul (zoom/dezoom) : pas de recalcul statuts / objectifs.
function Overlord.MapMarkers:RefreshOverlayLayouts()
    for _, ov in pairs(overlays) do
        if ov and ov:IsShown() and ov.zone then
            self:UpdateOverlayLayout(ov)
        end
    end
    -- Circles moved or resized (or hidden when unplaceable): the compact hover tests again.
    driverState.overlaySetGen = driverState.overlaySetGen + 1
end

function Overlord.MapMarkers:RefreshPathLayouts()
    local zones = (self._renderFront and self._renderFront.zones) or Overlord.ZoneDatabase
    if not zones then return end
    local canvas = GetCanvas()
    local parent = GetOverlayParent()
    if not canvas or not parent then return end
    local cw = canvas:GetWidth()
    local ch = canvas:GetHeight()
    if not cw or cw == 0 then return end

    local zoneById = pathZoneById
    wipe(pathZoneById)
    for _, zone in ipairs(zones) do
        zoneById[zone.id] = zone
    end
    for _, zone in ipairs(zones) do
        if zone.prereqZones then
            for _, prereqId in ipairs(zone.prereqZones) do
                local prereq = zoneById[prereqId]
                if prereq then
                    -- Meme cle que GetPathConnId (local, defini plus bas - pas d'appel forward ref).
                    local connId = prereqId .. ">" .. zone.id
                    if pathLines[connId] then
                        self:UpdatePathLine(connId, prereq, zone, canvas, cw, ch)
                    end
                end
            end
        end
    end
end

-- Demande un repaint carte au prochain OnUpdate pour les changements declenches
-- par un evenement, sans attendre le rafraichissement periodique a 2 Hz.
function Overlord.MapMarkers:RequestOverlayRefresh(contentOnly)
    overlayRefreshForced = true
    local now = GetTime()
    driverState.forcedNotBefore = math.max(
        now, driverState.lastContentRefreshAt + driverState.forcedMinInterval)
    -- Si le repaint est deja autorise, reveiller le driver tout de suite. Sinon le
    -- Le polling 20 Hz ne se reveille que pendant cette courte attente ; au repos,
    -- la branche lourde de carte dort a 2 Hz.
    if driverState.forcedNotBefore <= now then
        driverState.worldAccum = driverState.worldInterval
    end
    if not contentOnly then
        ResetMapLayoutKey()
    end
end

function Overlord.MapMarkers:RefreshOverlays()
    local zones = self._renderFront and self._renderFront.zones
    if not zones then return false end

    local parent = GetOverlayParent()
    local expected, rendered = 0, 0
    wipe(overlayVisibleZoneIds)
    for _, zone in ipairs(zones) do
        overlayVisibleZoneIds[zone.id] = true
    end
    -- Circles of another front (left behind on a front change) go back to the pool
    -- before this front's are taken, so its first display reuses them instead of
    -- creating new frames. CreateZoneOverlay resets a pooled circle, and UpdateOverlay
    -- repaints it (pulse and stripes before its paint cache).
    for zoneId, ov in pairs(overlays) do
        if ov and not overlayVisibleZoneIds[zoneId] then
            HideZoneOverlayText(ov)
            ov:Hide()
            ov._olGeomSerial = nil
            overlayFramePool[#overlayFramePool + 1] = ov
            overlays[zoneId] = nil
        end
    end
    for _, zone in ipairs(zones) do
        expected = expected + 1
        local ov = overlays[zone.id]
        -- Si le canvas a change (re-creation du ScrollContainer.Child entre deux
        -- ouvertures de carte), rendre l'overlay au pool : CreateZoneOverlay le
        -- reattachera au nouveau parent au lieu de creer une frame de plus.
        if ov and parent and ov:GetParent() ~= parent then
            ov:Hide()
            overlayFramePool[#overlayFramePool + 1] = ov
            overlays[zone.id] = nil
            ov = nil
        end
        if not ov then
            ov = self:CreateZoneOverlay(zone)
            overlays[zone.id] = ov
        end
        if ov then
            self:UpdateOverlay(ov)
            ov:Show()
            rendered = rendered + 1
        end
    end
    -- (Circles of other fronts were pooled above: no hidden leftover to sweep at each pass.)
    -- Circles shown, hidden, moved or pooled: the compact hover tests again.
    driverState.overlaySetGen = driverState.overlaySetGen + 1
    return expected > 0 and rendered == expected
end

-- Cercles / chemins de front uniquement (ne pas toucher au fortin : evite scintillement)
function Overlord.MapMarkers:HideWarfrontOverlays()
    for _, ov in pairs(overlays) do
        if ov then
            HideZoneOverlayText(ov)
            if ov:IsShown() then ov:Hide() end
        end
    end
    driverState.overlaySetGen = driverState.overlaySetGen + 1
    self:HideAllPaths()
    self:HideCatchUpBanner()
end

-- keepFront: the map is only closing. The front's circles and path dots stay painted
-- under the hidden map, so reopening the same front costs no full repaint and relayout;
-- a map or front change at the next OnShow still tears them down (OnDisplayedMapChanged).
function Overlord.MapMarkers:HideAllOverlays(keepFront)
    if keepFront then
        self:HideCatchUpBanner()
    else
        self:HideWarfrontOverlays()
    end
    self:HideGuildKeepOverlays()
    if self.HideOutpostOverlays then self:HideOutpostOverlays() end
    self:HideProjectedKeepPins()
    if Overlord.GeneralMap and Overlord.GeneralMap.Hide then
        Overlord.GeneralMap:Hide()
    end
    if Overlord.MapMarkers.HideGuildHonorOverlays then
        Overlord.MapMarkers:HideGuildHonorOverlays()
    end
end

-- Bandeau phase de rattrapage sur le canvas de la carte du monde
function Overlord.MapMarkers:ShowCatchUpBanner()
    local canvas = GetCanvas()
    local parent = GetOverlayParent()
    if not canvas or not parent then return end
    if not catchUpBanner then
        catchUpBanner = Overlord.MapMarkers.NewFrame("Frame", parent)
        catchUpBanner:SetSize(340, 32)
        local bg = catchUpBanner:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.7)
        local text = catchUpBanner:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        text:SetPoint("CENTER")
        text:SetTextColor(1, 0.82, 0)
        catchUpBanner._text = text
    end
    catchUpBanner._text:SetText(L and L.CATCHUP_MAP_BANNER or "Catch-up phase")
    catchUpBanner:ClearAllPoints()
    catchUpBanner:SetPoint("TOP", parent, "TOP", 0, -40)
    catchUpBanner:SetParent(parent)
    catchUpBanner:Show()
end

function Overlord.MapMarkers:HideCatchUpBanner()
    if catchUpBanner and catchUpBanner:IsShown() then catchUpBanner:Hide() end
end

-- Relance le rendu des overlays si la carte est deja ouverte.
-- Appele depuis ResumeFromInstance : si le joueur a ouvert la carte pendant que
-- InstanceSuspended etait encore true, le hook OnShow a ete ignore et les overlays
-- restent caches. Cette methode rattrape ce cas.
function Overlord.MapMarkers:ResumeWorldMapOverlays()
    if not self._updateFrame then return end
    self:RefreshMapModeButton()
    -- The build ahead stopped in the instance: it resumes outside.
    self:SchedulePrewarmMapPools(20)
    local function kick()
        if Overlord.InstanceSuspended then return end
        if not WorldMapFrame then return end
        if WorldMapFrame.IsShown and not WorldMapFrame:IsShown() then return end
        if WorldMapFrame.GetMapID then
            local ok, newID = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
            if ok and newID and newID > 0 then
                trackedMapID = newID
            end
        end
        local oldCanvas = cachedCanvas
        local oldParent = cachedOverlayParent
        cachedCanvas = nil
        cachedOverlayParent = nil
        CacheCanvas()
        PurgeStaleOverlays(oldCanvas, cachedCanvas, oldParent, cachedOverlayParent)
        overlayRefreshForced = true
        overlayRefreshAccum = 0
        driverState.worldAccum = driverState.worldInterval
        driverState.canvasInvalidHidden = false
        driverState.catchUpHidden = false
        ResetMapLayoutKey()
        self._updateFrame:Show()
    end
    kick()
    -- Meme frame / frame suivante : le canvas n'est pas toujours pret au premier tick apres loading.
    C_Timer.After(0, kick)
    C_Timer.After(0.2, kick)
    C_Timer.After(0.6, kick)
end

-- ============ Pointilles entre zones (style ESO Cyrodiil) ============

local MAP_PATH_OPACITY_MIN = 1.0
local MAP_PATH_OPACITY_MAX = 3.0

local function GetMapPathOpacityScale()
    local v = OverlordDB and OverlordDB.config and OverlordDB.config.mapPathOpacity
    v = tonumber(v) or MAP_PATH_OPACITY_MIN
    if v < MAP_PATH_OPACITY_MIN then v = MAP_PATH_OPACITY_MIN end
    if v > MAP_PATH_OPACITY_MAX then v = MAP_PATH_OPACITY_MAX end
    return v
end

-- MapCampaign.lua draws its line with the same setting (a field: no local of this chunk).
Overlord.MapMarkers.GetMapPathOpacityScale = GetMapPathOpacityScale

-- Couleur selon proprietaire (chemins objectif suivant : meme regles que le reste du reseau)
local function GetPathColor(fromZone, toZone)
    if Overlord.IsLoginZoneDisplayPending
        and (Overlord:IsLoginZoneDisplayPending(fromZone) or Overlord:IsLoginZoneDisplayPending(toZone)) then
        return 0.42, 0.42, 0.38, 0.30
    end
    local pf = Overlord.PlayerFaction
    local ef = Overlord.Zones:GetEnemyFaction()
    if fromZone.owner == pf and toZone.owner == pf then
        return 0.2, 0.5, 0.9, 0.48
    elseif fromZone.owner == pf then
        return 0.45, 0.50, 0.60, 0.42
    elseif fromZone.owner == ef and toZone.owner == ef then
        return 0.75, 0.15, 0.15, 0.40
    elseif fromZone.owner == ef or toZone.owner == ef then
        return 0.35, 0.35, 0.38, 0.40
    else
        return 0.32, 0.32, 0.35, 0.45
    end
end

local function GetPathConnId(prereqId, zoneId)
    local byPrereq = pathConnIdCache[prereqId]
    if not byPrereq then
        byPrereq = {}
        pathConnIdCache[prereqId] = byPrereq
    end
    local connId = byPrereq[zoneId]
    if not connId then
        connId = prereqId .. ">" .. zoneId
        byPrereq[zoneId] = connId
    end
    return connId
end

local function UpdatePathLineColors(path, fromZone, toZone)
    if not path or not path.dots then return end
    local numDots = path.visibleDots or #path.dots
    if numDots <= 0 then return end
    local pathScale = GetMapPathOpacityScale()
    local r, g, b, baseA = GetPathColor(fromZone, toZone)
    if path.visualDots == numDots and path.visualScale == pathScale
        and path.visualR == r and path.visualG == g and path.visualB == b
        and path.visualBaseAlpha == baseA then
        return
    end
    path.visualDots = numDots
    path.visualScale = pathScale
    path.visualR, path.visualG, path.visualB = r, g, b
    path.visualBaseAlpha = baseA
    for i = 1, numDots do
        local dot = path.dots[i]
        if dot then
            local t = (i - 0.5) / numDots
            local dotAlpha = math.min(1, baseA * pathScale * (0.55 + 0.45 * t))
            if dot._olR ~= r or dot._olG ~= g or dot._olB ~= b then
                dot:SetColorTexture(r, g, b)
                dot._olR, dot._olG, dot._olB = r, g, b
            end
            if dot._olAlpha ~= dotAlpha then
                dot:SetAlpha(dotAlpha)
                dot._olAlpha = dotAlpha
            end
            if not dot:IsShown() then dot:Show() end
        end
    end
end

function Overlord.MapMarkers:RefreshPaths()
    local zones = self._renderFront and self._renderFront.zones
    if not zones then return end
    local canvas = GetCanvas()
    local parent = GetOverlayParent()
    if not canvas or not parent then return end
    local cw = canvas:GetWidth()
    local ch = canvas:GetHeight()
    if not cw or cw == 0 then return end

    wipe(pathZoneById)
    wipe(pathVisibleConnIds)
    for _, zone in ipairs(zones) do
        pathZoneById[zone.id] = zone
    end
    for _, zone in ipairs(zones) do
        if zone.prereqZones then
            for _, prereqId in ipairs(zone.prereqZones) do
                if pathZoneById[prereqId] then
                    pathVisibleConnIds[GetPathConnId(prereqId, zone.id)] = true
                end
            end
        end
    end
    -- Paths of another front give their dots back to the pool before this front's are
    -- drawn: its first display reuses them (UpdatePathLine reparents and repaints a
    -- pooled dot) instead of creating hundreds of textures in one frame.
    for connId, path in pairs(pathLines) do
        if not pathVisibleConnIds[connId] then
            if path.dots then
                for _, dot in ipairs(path.dots) do
                    if dot:IsShown() then dot:Hide() end
                    pathDotPool[#pathDotPool + 1] = dot
                end
            end
            pathLines[connId] = nil
        end
    end

    local pathScale = GetMapPathOpacityScale()
    for _, zone in ipairs(zones) do
        if zone.prereqZones then
            for _, prereqId in ipairs(zone.prereqZones) do
                local prereq = pathZoneById[prereqId]
                if prereq then
                    local connId = GetPathConnId(prereqId, zone.id)
                    local path = pathLines[connId]
                    if path and path.layoutCw == cw and path.layoutCh == ch
                        and path.layoutRevision == driverState.mapLayoutRevision
                        and path.pathScale == pathScale then
                        UpdatePathLineColors(path, prereq, zone)
                    else
                        self:UpdatePathLine(connId, prereq, zone, canvas, cw, ch)
                    end
                end
            end
        end
    end
    -- (Paths of other fronts were pooled above: nothing hidden is left to sweep.)
end

function Overlord.MapMarkers:UpdatePathLine(connId, fromZone, toZone, canvas, cw, ch)
    local parent = GetOverlayParent()
    if not canvas or not parent then return end

    local x1 = (fromZone.center[1] / 100) * cw
    local y1 = (fromZone.center[2] / 100) * ch
    local x2 = (toZone.center[1] / 100) * cw
    local y2 = (toZone.center[2] / 100) * ch

    local dx = x2 - x1
    local dy = y2 - y1
    local fullLen = math.sqrt(dx * dx + dy * dy)
    if fullLen < 1 then return end

    -- Raccourcit les extremites pour ne pas chevaucher les cercles de zone
    local nx, ny = dx / fullLen, dy / fullLen
    local d1 = GetFrontOverlayDiameter(fromZone, canvas, parent)
    local d2 = GetFrontOverlayDiameter(toZone, canvas, parent)
    if not d1 or not d2 then return end
    local scaleRatio = GetCanvasToOverlayScaleRatio(canvas, parent)
    local r1 = ((d1 / 2) * 1.15) / scaleRatio
    local r2 = ((d2 / 2) * 1.15) / scaleRatio
    x1 = x1 + nx * r1
    y1 = y1 + ny * r1
    x2 = x2 - nx * r2
    y2 = y2 - ny * r2

    dx = x2 - x1
    dy = y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 4 then return end

    local pathScale = GetMapPathOpacityScale()
    local r, g, b, baseA = GetPathColor(fromZone, toZone)

    local DOT_SIZE = 3 + pathScale
    local SPACING = math.max(5, 10 - math.floor(pathScale))
    local numDots = math.max(1, math.floor(len / SPACING))

    if not pathLines[connId] then
        pathLines[connId] = { dots = {} }
    end
    local path = pathLines[connId]
    path.layoutCw = cw
    path.layoutCh = ch
    path.layoutRevision = driverState.mapLayoutRevision
    path.pathScale = pathScale
    path.visibleDots = numDots
    path.visible = true
    path.visualDots = numDots
    path.visualScale = pathScale
    path.visualR, path.visualG, path.visualB = r, g, b
    path.visualBaseAlpha = baseA
    if path.line then
        path.line:Hide()
        path.line = nil
    end
    path.dots = path.dots or {}

    -- Cree les dots manquants (reuse du pool apres changement de canvas)
    while #path.dots < numDots do
        local dot = table.remove(pathDotPool)
        if dot then
            dot:SetParent(parent)
        else
            dot = parent:CreateTexture(nil, "ARTWORK")
            dot:SetColorTexture(1, 1, 1)
        end
        table.insert(path.dots, dot)
    end

    -- Layer origin read once per path: the mapping is affine (same formula and operation
    -- order as GetOverlayPoint, so the positions are bit-identical).
    local ox0, oy0 = GetOverlayPoint(canvas, parent, 0, 0)

    -- Positionne et colore chaque dot
    for i = 1, numDots do
        local t = (i - 0.5) / numDots
        local px = x1 + dx * t
        local py = y1 + dy * t
        -- Les dots grossissent legerement vers la destination (effet de direction)
        local sizeFactor = 0.7 + 0.6 * t
        local dotAlpha = math.min(1, baseA * pathScale * (0.55 + 0.45 * t))

        local dot = path.dots[i]
        local ox, oy
        if ox0 then
            ox = ox0 + (px * scaleRatio)
            oy = oy0 - (py * scaleRatio)
        end
        if not ox or not oy then
            dot:Hide()
        else
            local dotSize = DOT_SIZE * sizeFactor
            PlaceMapPinCenter(dot, parent, ox, oy, dotSize, true)
            -- Meme methode que les cercles de zone : RGB + SetAlpha (le 4e arg de SetColorTexture
            -- n'est pas fiable sur la carte monde en 12.0.5, le curseur semblait ne rien faire).
            if dot._olR ~= r or dot._olG ~= g or dot._olB ~= b then
                dot:SetColorTexture(r, g, b)
                dot._olR, dot._olG, dot._olB = r, g, b
            end
            if dot._olAlpha ~= dotAlpha then
                dot:SetAlpha(dotAlpha)
                dot._olAlpha = dotAlpha
            end
        end
    end

    -- Masque les dots en trop
    for i = numDots + 1, #path.dots do
        path.dots[i]:Hide()
    end
end

function Overlord.MapMarkers:HideAllPaths()
    for _, path in pairs(pathLines) do
        if path.dots then
            for _, dot in ipairs(path.dots) do
                if dot:IsShown() then dot:Hide() end
            end
        end
        path.visualDots = nil
    end
end

-- The first display of a front created its ~11 circles and ~300 path dots in the map's
-- first frame. They are built ahead instead, one circle or 25 dots per frame, out of
-- combat, out of instances and with the map closed, into the pools that first display
-- takes from (fronts then recycle each other's: RefreshOverlays, RefreshPaths). Until
-- then they wait under a hidden frame of our own, without parent: nothing is drawn.
driverState.PREWARM_DOTS = 300
-- Letters of a circle's name (ZoneArc.Letters) made ahead per pooled circle.
driverState.PREWARM_GLYPHS = 20
driverState.PrewarmTick = function() Overlord.MapMarkers:PrewarmMapPools() end

function Overlord.MapMarkers:PrewarmMapPools()
    local st = driverState
    st.prewarmTimerPending = nil
    -- A front was displayed: from now on the pools are fed by recycling.
    if st.prewarmDone or next(overlays) or next(pathLines) then
        st.prewarmDone = true
        return
    end
    -- Stopped in an instance; ResumeWorldMapOverlays starts it again on the way out.
    if Overlord.InstanceSuspended then return end
    if (InCombatLockdown and InCombatLockdown())
        or (WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()) then
        st.prewarmTimerPending = true
        C_Timer.After(10, st.PrewarmTick)
        return
    end
    if not st.prewarmCircles then
        -- As many circles as the largest front shows.
        local most = 0
        local registry = Overlord.Fronts and Overlord.Fronts.Registry
        for _, front in pairs(registry or {}) do
            if type(front) == "table" and type(front.zones) == "table" and #front.zones > most then
                most = #front.zones
            end
        end
        st.prewarmCircles = math.min(most > 0 and most or 12, 24)
    end
    local holder = st.prewarmHolder
    if not holder then
        holder = CreateFrame("Frame")
        holder:Hide()
        st.prewarmHolder = holder
    end
    if #overlayFramePool < st.prewarmCircles then
        overlayFramePool[#overlayFramePool + 1] = Overlord.MapMarkers.BuildZoneOverlay(holder)
    elseif not ZoneArcNamesHidden() and (st.prewarmGlyphCircle or 1) <= #overlayFramePool then
        -- The letters of each circle's name: ZoneArc.Letters made them all in the map's first
        -- frame (hundreds of font strings). One circle per frame, hidden (Put shows a letter
        -- it places). The font is set without ZoneArc.SetFont's memo, so the first SetFont
        -- of a real trace always applies its own font and size.
        local index = st.prewarmGlyphCircle or 1
        st.prewarmGlyphCircle = index + 1
        local ov = overlayFramePool[index]
        local glyphs = ov.arcGlyphs
        if not glyphs then glyphs = {}; ov.arcGlyphs = glyphs end
        local arcHolder = ZoneArc.Holder(ov)
        local font = Overlord.UI.ResolveLocalizedFontPath(GameFontNormalSmall, "Fonts\\FRIZQT__.TTF")
        for i = #glyphs + 1, st.PREWARM_GLYPHS do
            local glyph = arcHolder:CreateFontString(nil, "OVERLAY")
            glyph:SetShadowOffset(0, 0)
            glyph:SetFont(font, ZoneArc.FontSize(0), "")
            glyph:Hide()
            glyphs[i] = glyph
        end
    elseif #pathDotPool < st.PREWARM_DOTS then
        for _ = 1, 25 do
            if #pathDotPool >= st.PREWARM_DOTS then break end
            -- Same texture as a new dot (UpdatePathLine), hidden like a pooled one.
            local dot = holder:CreateTexture(nil, "ARTWORK")
            dot:SetColorTexture(1, 1, 1)
            dot:Hide()
            pathDotPool[#pathDotPool + 1] = dot
        end
    else
        st.prewarmDone = true
        return
    end
    st.prewarmTimerPending = true
    C_Timer.After(0, st.PrewarmTick)
end

-- Starts the build ahead (PrewarmMapPools) a while after login, once per session.
function Overlord.MapMarkers:SchedulePrewarmMapPools(delay)
    local st = driverState
    if st.prewarmDone or st.prewarmTimerPending or not (C_Timer and C_Timer.After) then return end
    st.prewarmTimerPending = true
    C_Timer.After(delay or 20, st.PrewarmTick)
end

function Overlord.MapMarkers:ShowAvailableZones()
    local pf = Overlord.PlayerFaction
    local ef = Overlord.Zones:GetEnemyFaction()
    local frontName = Overlord.Fronts and Overlord.Fronts:GetMapName()
    if not frontName or frontName == "" then return end
    local fronts = Overlord.Fronts
    if fronts.IsFrontClosed and fronts:IsFrontClosed(fronts.activeFrontId) then
        local text = Overlord:GetDayFrontClosedText()
        if text then Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. text) end
        return
    end
    Overlord:PrintNotification("|cFF00FF00[Overlord]|r " .. string.format(L.FRONT_ZONES_HEADER, frontName))
    for _, zone in ipairs(Overlord.ZoneDatabase) do
        local c = string.format("%.1f, %.1f", zone.center[1], zone.center[2])
        if zone.status == "in_progress" then
            local elapsed = (Overlord.Zones and Overlord.Zones.GetObserverHoldTimeElapsed)
                and Overlord.Zones:GetObserverHoldTimeElapsed(zone) or (tonumber(zone.holdTimeElapsed) or 0)
            local r = math.max(0, (zone.holdTimeRequired or 120) - elapsed)
            Overlord:PrintNotification(string.format("  |cFFFFD100[~] %s|r - %d:%02d", zone.name, math.floor(r/60), math.floor(r%60)))
        elseif zone.owner == pf then
            Overlord:PrintNotification(string.format("  |cFF4488FF[%s] %s|r", pf, zone.name))
        elseif zone.owner == ef then
            local tag = zone.status == "available" and "!" or "X"
            Overlord:PrintNotification(string.format("  |cFFFF4444[%s] %s|r - %s", tag, zone.name, ef))
        elseif not zone.owner and zone.status == "available" then
            Overlord:PrintNotification(string.format("  |cFF9D9D9D[!] %s|r - %s", zone.name, c))
        elseif not zone.owner then
            Overlord:PrintNotification(string.format("  |cFF9D9D9D[X] %s|r - %s", zone.name, L.MM_NEUTRAL))
        elseif zone.status == "available" then
            Overlord:PrintNotification(string.format("  |cFFFFFF00[!] %s|r - %s", zone.name, c))
        else
            Overlord:PrintNotification(string.format("  |cFF9D9D9D[X] %s|r", zone.name))
        end
    end
end

-- ============ Bouton minimap + indicateurs minimap ============

local ADDON_ICON = "Interface\\AddOns\\Overlord\\Textures\\overlord_minimap"
local minimapButton = nil
local minimapPins = {}

local function IsMinimapButtonEnabled()
    return not (OverlordDB and OverlordDB.config
        and OverlordDB.config.showMinimapButton == false)
end

-- Echelle yards-par-pourcent de carte (calculee dynamiquement).
local mmYardsPerPctX, mmYardsPerPctY = nil, nil
local mmScaleCalculatedFor = nil
local mmScaleCalculatedMapID = nil
local mmFrame = nil  -- Garde une ref pour SetMinimapPinsVisible (appele depuis Core)
-- En mouvement, la position suit le defilement de la minicarte, a 60 Hz au plus (voir
-- driverState.MinimapMovingInterval). Donnees, styles et reconciliations restent a 2 Hz. Le cache de
-- PlaceMinimapPinCenter evite tout SetPoint si un pin n'a pas bouge.
local MM_POS_INTERVAL = 1 / 60
local MM_DATA_INTERVAL = 0.5
local mmPosAcc = 0
local mmDataAcc = MM_DATA_INTERVAL
-- Zones, mines et keep partagent le meme driver mmFrame (meme cache position, au rythme du defilement en mouvement).
-- mmMineMapActive : on est sur une carte a mines -> mmFrame doit tourner meme hors front actif.
local mmMineMapActive = false
-- Toutes les icones minimap deja masquees par l'option (evite de les recacher a chaque tick).
local mmIconsHidden = false
-- Cache position joueur (partagee entre zones/mines/keep pour eviter appels C_Map redondants)
local mmCachedMapID = nil
local mmCachedPX, mmCachedPY = 0, 0
local mmCachedFacing = 0
local mmCachedRotate = false
local mmCachedHalfMM = 0
local mmCachedPxPerYard = 0
local mmSharedDriverContext = {}

-- Called through pcall only. The comparison stays inside it, like Core.lua's wrappers
-- (SafeUnitLevel): the game may hand the speed back as a secret value, which cannot be
-- compared; the error is caught and the driver ticks as if moving (60 Hz), as in 2.0.5.
local function GetPlayerSpeedForMinimap()
    if not GetUnitSpeed then return nil end
    local speed = GetUnitSpeed("player") or 0
    if speed > 0 then return speed end
    return 0
end

-- Orientation pour une minicarte en rotation. Through pcall only, like the speed: a secret
-- value would break the sin/cos of every pin; the arithmetic below raises inside the pcall
-- instead, and the caller keeps the last facing it could read.
function driverState.ReadMinimapFacing()
    local facing = GetPlayerFacing and GetPlayerFacing() or 0
    return (facing or 0) + 0
end

-- The player's map position in percent, through pcall only (same reason).
function driverState.ReadMapXY(pos)
    local x, y = pos:GetXY()
    if not x or not y then return nil end
    return x * 100, y * 100
end

-- The player's world position (yards, no table made), through pcall only: the arithmetic
-- raises on a value the game hides, so nothing hidden is ever kept.
function driverState.ReadWorldPos()
    local y, x, _, instance = UnitPosition("player")
    if not y or not x then return nil end
    return y + 0, x + 0, (instance or 0) + 0
end

-- True only when the world position is the one kept at the last map read
-- (driverState.mmWorldY/X/Inst). Through pcall only (a hidden value raises).
function driverState.SameWorldPos()
    local st = driverState
    if st.mmWorldY == nil then return false end
    local y, x, _, instance = UnitPosition("player")
    if not y or not x then return false end
    return (y + 0) == st.mmWorldY and (x + 0) == st.mmWorldX and (instance or 0) + 0 == st.mmWorldInst
end

-- Les icones sont placees au demi-pixel : en marchant (environ 2 px/s au zoom par
-- defaut), leur position ne change que quelques fois par seconde. Un tick a chaque image
-- recalculait 60 fois la meme position. Le tick suit maintenant le defilement : un par
-- quart de pixel, donc une icone bouge au plus un quart de pixel apres le terrain.
-- Monte, en vol ou minicarte zoomee, la cadence monte d'elle-meme (60 Hz au plus).
-- Vitesse inconnue (reveil, premier tick) : 60 Hz jusqu'au tick suivant.
function driverState.MinimapMovingInterval()
    local pxPerSec = (driverState.minimapSpeed or 0) * mmCachedPxPerYard
    if pxPerSec <= 0 then return MM_POS_INTERVAL end
    local interval = driverState.minimapStepPx / pxPerSec
    if interval < MM_POS_INTERVAL then return MM_POS_INTERVAL end
    if interval > driverState.minimapIdleInterval then return driverState.minimapIdleInterval end
    return interval
end

function driverState.WakeMinimapDriver()
    driverState.minimapMovementActive = true
    driverState.minimapPositionRefreshForced = true
    mmPosAcc = MM_POS_INTERVAL
end

-- Zoom ou taille de la minicarte changes : le rayon de vue et la taille des cercles ne se
-- relisent qu'au rafraichissement complet (2 Hz). Le provoquer au tick suivant, au lieu de
-- laisser les icones a l'ancienne echelle jusqu'a une demi-seconde puis sauter.
-- Au plus un rafraichissement force par 0,1 s (redimensionnement continu en mode Edition) :
-- les suivants arrivent au plus tard 0,1 s apres.
function driverState.InvalidateMinimapScale()
    if Overlord.InstanceSuspended then return end
    local now = GetTime()
    if now - (driverState.minimapScaleForcedAt or 0) >= 0.1 then
        driverState.minimapScaleForcedAt = now
        mmDataAcc = MM_DATA_INTERVAL
    else
        mmDataAcc = math.max(mmDataAcc, MM_DATA_INTERVAL - 0.1)
        -- Le pilote tourne a chaque image jusqu'a ce rafraichissement, meme a l'arret.
        driverState.minimapScalePending = true
    end
    driverState.WakeMinimapDriver()
end

local function GetPlayerPositionForResourceMap(mapID)
    if not mapID then return nil, nil end
    if mapID == mmCachedMapID then
        return mmCachedPX, mmCachedPY
    end
    -- Another map than the player's own (a front's canonical map seen from a sub-map): up
    -- to three layers ask for it in the same tick. The player cannot move within a frame,
    -- so the answer is read once per frame and map (an unreadable one included).
    local st = driverState
    local now = GetTime()
    if st.altPosMapID == mapID and st.altPosAt == now then
        return st.altPosX, st.altPosY
    end
    local px, py
    local ok, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
    if ok and pos then
        local ok2, x, y = pcall(driverState.ReadMapXY, pos)
        if ok2 and x and y then px, py = x, y end
    end
    st.altPosMapID, st.altPosAt, st.altPosX, st.altPosY = mapID, now, px, py
    return px, py
end

-- Position au demi-pixel, avec un cache : une icone n'est replacee que si sa position
-- arrondie change (quelques fois par seconde en marchant, jamais a l'arret).
local function PlaceMinimapPinCenter(pin, pinX, pinY)
    if not pin then return false end
    -- Au demi-pixel : en marchant, une icone ne bouge que quelques fois par seconde (au
    -- sous-pixel, chaque icone visible etait replacee a presque chaque tick : CPU).
    pinX = SnapMapPinCoord(pinX)
    pinY = SnapMapPinCoord(pinY)
    local lastX = pin._olMMX
    if lastX == pinX and pin._olMMY == pinY then
        return true
    end
    -- Deja ancre en CENTER : SetPoint sur le meme point remplace l'ancre, sans ClearAllPoints.
    if not lastX then pin:ClearAllPoints() end
    pin._olMMX = pinX
    pin._olMMY = pinY
    pin:SetPoint("CENTER", Minimap, "CENTER", pinX, pinY)
    return true
end

local function AddMinimapClipMask(pin, tex)
    pcall(function()
        local mask = pin:CreateMaskTexture()
        mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetPoint("TOPLEFT", Minimap, "TOPLEFT")
        mask:SetPoint("BOTTOMRIGHT", Minimap, "BOTTOMRIGHT")
        tex:AddMaskTexture(mask)
    end)
end

local function CreateMinimapCirclePin(fillColor, borderColor)
    local pin = CreateFrame("Frame", nil, Minimap)
    pin:SetFrameStrata("MEDIUM")
    pin:SetFrameLevel(6)

    local fill = pin:CreateTexture(nil, "ARTWORK")
    fill:SetAllPoints()
    fill:SetColorTexture(fillColor[1], fillColor[2], fillColor[3], fillColor[4])
    pin.fill = fill
    AddCircleMask(pin, fill)

    local border = pin:CreateTexture(nil, "ARTWORK", nil, 2)
    border:SetPoint("CENTER")
    border:SetTexture(ZONE_RIM.texture)
    StyleZoneRim(border, borderColor[1], borderColor[2], borderColor[3], borderColor[4])
    pin.border = border

    AddMinimapClipMask(pin, fill)
    AddMinimapClipMask(pin, border)
    return pin
end

local function StyleMinimapCirclePin(pin, diameter, r, g, b, fillAlpha, borderAlpha, borderR, borderG, borderB)
    if pin._olDiam ~= diameter then
        pin:SetSize(diameter, diameter)
        if pin.border then pin.border:SetSize(diameter * ZONE_RIM.scale, diameter * ZONE_RIM.scale) end
        pin._olDiam = diameter
    end
    borderR, borderG, borderB = borderR or r, borderG or g, borderB or b
    if pin._olR ~= r or pin._olG ~= g or pin._olB ~= b
        or pin._olBR ~= borderR or pin._olBG ~= borderG or pin._olBB ~= borderB
        or pin._olFillAlpha ~= fillAlpha or pin._olBorderAlpha ~= borderAlpha then
        pin.fill:SetColorTexture(r, g, b, math.min(1, fillAlpha * ZONE_RIM.fill))
        if pin.border then StyleZoneRim(pin.border, borderR, borderG, borderB, borderAlpha) end
        pin._olR, pin._olG, pin._olB = r, g, b
        pin._olBR, pin._olBG, pin._olBB = borderR, borderG, borderB
        pin._olFillAlpha, pin._olBorderAlpha = fillAlpha, borderAlpha
    end
end

local function UpdateMinimapCirclePin(pin, center, radius, radiusScale, minDiameter,
    px, py, yppX, yppY, pxPerYard, halfMM, rotateMM, sinF, cosF, r, g, b, fillAlpha, borderAlpha,
    borderR, borderG, borderB, restyle)
    if not pin or not center or not radius then return end
    local dx = (center[1] - px) * yppX
    local dy = (center[2] - py) * yppY
    local pinX = dx * pxPerYard
    local pinY = -dy * pxPerYard
    if rotateMM then
        pinX, pinY = pinX * cosF - pinY * sinF, pinX * sinF + pinY * cosF
    end

    local avgYPP = (yppX + yppY) / 2
    local diameter = math.max(minDiameter or 8, radius * (radiusScale or 1) * avgYPP * 2 * pxPerYard)
    local visibleRadius = halfMM + diameter / 2
    if pinX * pinX + pinY * pinY > visibleRadius * visibleRadius then
        if pin:IsShown() then pin:Hide() end
        return
    end

    if restyle or pin._olDiam == nil then
        StyleMinimapCirclePin(pin, diameter, r, g, b, fillAlpha, borderAlpha, borderR, borderG, borderB)
    end
    PlaceMinimapPinCenter(pin, pinX, pinY)
    if not pin:IsShown() then pin:Show() end
end

-- Appele par Core quand on entre/sort d'un front actif (les events seuls ne suffisent pas)
function Overlord.MapMarkers:SetMinimapPinsVisible(visible)
    if not mmFrame then return end
    if visible then
        driverState.WakeMinimapDriver()
        mmFrame:Show()
    else
        mmFrame:Hide()
        self:HideMinimapPins()
    end
    self:EnsureMinimapDriverVisible()
end

-- Appele par Fronts:Activate quand ZoneDatabase change (changement de front en jeu).
function Overlord.MapMarkers:OnActiveFrontChanged()
    mmScaleCalculatedFor = nil
    mmScaleCalculatedMapID = nil
    driverState.mmScaleRetryAt = nil
    mmDataAcc = MM_DATA_INTERVAL
    driverState.WakeMinimapDriver()
    self:CreateMinimapPins()
    if WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown() then
        suppressFrontOverlaysUntilMapReopen = true
        self._renderFront = nil
        self:HideAllOverlays()
        self:HideAllPaths()
        self:RequestOverlayRefresh()
    end
    self:EnsureMinimapDriverVisible()
end

function Overlord.MapMarkers:InitializeMinimap()
    self:CreateMinimapButton()
    self:CreateMinimapPins()
    -- Mine, keep and outpost pins are built on demand by the Check*Minimap calls at the
    -- end of this function and on zone events, only when the player stands on such a map.
    self:CalcMinimapScale()

    mmFrame = CreateFrame("Frame")
    mmFrame:Hide()
    mmFrame:SetScript("OnUpdate", function(_, elapsed)
        if Overlord.InstanceSuspended then
            mmFrame:Hide()
            return
        end
        mmPosAcc = mmPosAcc + elapsed
        mmDataAcc = mmDataAcc + elapsed
        -- Rotation de la minicarte en cours ou zoom a appliquer : a chaque image (60 Hz au
        -- plus). En mouvement : au rythme du defilement. A l'arret : 2 Hz.
        local tickInterval = driverState.minimapIdleInterval
        if driverState.minimapScalePending or driverState.minimapTurning then
            tickInterval = MM_POS_INTERVAL
        elseif driverState.minimapMovementActive then
            -- Minicarte en rotation : un virage en marchant n'est vu qu'au tick suivant, et
            -- les icones du bord tournent bien plus vite que le defilement. A chaque image
            -- alors, comme en 2.0.5.
            tickInterval = mmCachedRotate and MM_POS_INTERVAL or driverState.MinimapMovingInterval()
        end
        -- (Un reveil -- depart, zoom, option -- est traite a l'image meme.)
        if mmPosAcc < tickInterval and not driverState.minimapPositionRefreshForced then return end
        -- Conserver le reliquat (rythme regulier) ; il reste borne a un intervalle.
        mmPosAcc = math.min(math.max(0, mmPosAcc - tickInterval), tickInterval)

        local fullRefresh = mmDataAcc >= MM_DATA_INTERVAL
        if fullRefresh then
            driverState.minimapScalePending = nil
            mmDataAcc = math.min(math.max(0, mmDataAcc - MM_DATA_INTERVAL), MM_DATA_INTERVAL)
        end

        -- Le mouvement reel garde le driver fluide. A l'arret, le prochain tick passe
        -- a 2 Hz ; une rotation detectee le reveille tant que l'orientation continue a changer.
        local speedOk, speed = pcall(GetPlayerSpeedForMinimap)
        if not speedOk or type(speed) ~= "number" then speed = nil end
        -- (Unreadable facing: the last one is kept and the driver ticks as if turning.)
        local facing, facingChanged = 0, false
        if mmCachedRotate then
            local okFacing, readFacing = pcall(driverState.ReadMinimapFacing)
            if okFacing then
                facing, facingChanged = readFacing, readFacing ~= mmCachedFacing
            else
                facing, facingChanged = mmCachedFacing, true
            end
        end
        local moving = speed == nil or speed > 0
        driverState.minimapSpeed = speed
        driverState.minimapTurning = facingChanged
        driverState.minimapMovementActive = moving or facingChanged
        local forcedRefresh = driverState.minimapPositionRefreshForced
        driverState.minimapPositionRefreshForced = false
        if not fullRefresh and not driverState.minimapMovementActive and not forcedRefresh then
            return
        end

        -- Option "Minimap icons" coupee : rien a dessiner, pas de lecture de position.
        if not Overlord.MapMarkers:MinimapIconsEnabled() then
            if not mmIconsHidden then
                mmIconsHidden = true
                Overlord.MapMarkers:HideAllMinimapIcons()
            end
            return
        end
        -- Turning on the spot with a rotating minimap ticks at every frame: the map id and
        -- map position are read again only if the world position moved since the last
        -- read (a taxi, a boat or a knockback can report speed 0 while moving). Same map
        -- read as before whenever the speed is unknown or not 0, on a forced or 2 Hz
        -- tick, and whenever the world position cannot be read or compared.
        local sameSpot = speed == 0 and facingChanged and not forcedRefresh and not fullRefresh
            and mmCachedMapID ~= nil and driverState.mmWorldY ~= nil
        if sameSpot then
            local okSame, same = pcall(driverState.SameWorldPos)
            sameSpot = okSame and same == true
        end
        if not sameSpot then
            -- Position joueur : une seule fois par tick, partagee entre tous les pins
            local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
            if not ok or not mapID then
                Overlord.MapMarkers:HideMinimapPins()
                Overlord.MapMarkers:HideMinimapMinePins()
                Overlord.MapMarkers:HideMinimapKeepPin()
                Overlord.MapMarkers:HideMinimapOutpostPin()
                return
            end
            local ok2, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
            if not ok2 or not pos then
                Overlord.MapMarkers:HideMinimapPins()
                Overlord.MapMarkers:HideMinimapMinePins()
                Overlord.MapMarkers:HideMinimapKeepPin()
                Overlord.MapMarkers:HideMinimapOutpostPin()
                return
            end
            -- (Read and scaled inside pcall. A position the game would hide leaves every pin
            -- where it was, nothing disappears; the next tick reads it again.)
            local okXY, px, py = pcall(driverState.ReadMapXY, pos)
            if not okXY or not px or not py then return end
            mmCachedMapID = mapID
            mmCachedPX, mmCachedPY = px, py
            -- The world position of this read, kept only where the skip above can use it
            -- (standing still, rotating minimap): no extra call while moving.
            driverState.mmWorldY = nil
            if speed == 0 and mmCachedRotate then
                local okW, wy, wx, winst = pcall(driverState.ReadWorldPos)
                if okW and wy then
                    driverState.mmWorldY, driverState.mmWorldX, driverState.mmWorldInst = wy, wx, winst
                end
            end
        end
        -- Taille, rayon et mode de rotation changent rarement. Les relire avec les
        -- donnees (2 Hz) plutot qu'a chaque mouvement evite trois appels API par tick.
        -- Le premier tick est toujours un fullRefresh (mmDataAcc initialise ci-dessus).
        if fullRefresh or mmCachedHalfMM <= 0 or mmCachedPxPerYard <= 0 then
            local nextRotate = GetCVar("rotateMinimap") == "1"
            if nextRotate and not mmCachedRotate then
                local okFacing, readFacing = pcall(driverState.ReadMinimapFacing)
                facing = okFacing and readFacing or 0
            end
            mmCachedRotate = nextRotate
            mmCachedHalfMM = Minimap:GetWidth() / 2
            local viewRadius = Overlord.MapMarkers:GetMinimapRadius()
            mmCachedPxPerYard = mmCachedHalfMM / viewRadius
        end
        mmCachedFacing = mmCachedRotate and facing or 0

        mmIconsHidden = false
        if Overlord.InActiveFront then
            Overlord.MapMarkers:UpdateMinimapPins(fullRefresh)
            -- Contexte partage (position, sin/cos) pour la couche des generaux.
            local context = Overlord.MapMarkers:GetMinimapDriverContext()
            Overlord.MapMarkers:UpdateMinimapGeneralPins(context, fullRefresh)
        end
        if mmMineMapActive then
            Overlord.MapMarkers:UpdateMinimapMinePins(fullRefresh)
        end
        if Overlord.MapMarkers._mmKeepMapActive then
            Overlord.MapMarkers:UpdateMinimapKeepPin(fullRefresh)
        end
        if Overlord.MapMarkers._mmOutpostMapActive then
            Overlord.MapMarkers:UpdateMinimapOutpostPin(fullRefresh)
        end
    end)

    -- Events zone : frame leger toujours actif (mmFrame cache = pas d'OnUpdate, mais les events passent).
    -- ZONE_CHANGED couvre certains changements de sous-zone ou mapID que NEW_AREA ne signale pas.
    mmFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    mmFrame:RegisterEvent("ZONE_CHANGED")
    mmFrame:RegisterEvent("ZONE_CHANGED_INDOORS")
    mmFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    mmFrame:RegisterEvent("PLAYER_STARTED_MOVING")
    mmFrame:RegisterEvent("PLAYER_STOPPED_MOVING")
    -- Zoom de la minicarte (molette, boutons, passage interieur / exterieur).
    pcall(mmFrame.RegisterEvent, mmFrame, "MINIMAP_UPDATE_ZOOM")
    pcall(Minimap.HookScript, Minimap, "OnSizeChanged", driverState.InvalidateMinimapScale)
    mmFrame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_STARTED_MOVING" or event == "PLAYER_STOPPED_MOVING" then
            driverState.WakeMinimapDriver()
            return
        end
        if event == "MINIMAP_UPDATE_ZOOM" then
            driverState.InvalidateMinimapScale()
            return
        end
        driverState.WakeMinimapDriver()
        if not Overlord.InActiveFront then
            Overlord.MapMarkers:HideMinimapPins()
        end
        Overlord.MapMarkers:CheckMineMinimap()
        Overlord.MapMarkers:CheckGuildKeepMinimap()
        Overlord.MapMarkers:CheckOutpostMinimap()
        Overlord.MapMarkers:EnsureMinimapDriverVisible()
    end)

    -- Activation initiale si deja dans un front actif
    self:EnsureMinimapDriverVisible()

    self:CheckMineMinimap()
    self:CheckGuildKeepMinimap()
    self:CheckOutpostMinimap()
end

function Overlord.MapMarkers:EnsureMinimapDriverVisible()
    if not mmFrame then return end
    if Overlord.InstanceSuspended then
        mmFrame:Hide()
        return
    end
    -- With the "Minimap icons" option off the driver has nothing to draw: it sleeps
    -- (events still reach the hidden frame) until RefreshMinimapCaptureZonesVisibility.
    if Overlord.MapMarkers:MinimapIconsEnabled() and (Overlord.InActiveFront or mmMineMapActive
        or Overlord.MapMarkers._mmKeepMapActive or Overlord.MapMarkers._mmOutpostMapActive) then
        if not mmFrame:IsShown() then driverState.WakeMinimapDriver() end
        mmFrame:Show()
    else
        mmFrame:Hide()
    end
end

-- Conversion map pourcent -> yards pour le front affiche sur la minimap (une fois par front)
function Overlord.MapMarkers:CalcMinimapScale()
    local front = Overlord.Fronts and Overlord.Fronts:GetCurrentFront()
    if not front then return end
    local frontId = front.id
    local mapID = GetActiveFrontMapID()
    if not mapID then return end
    if mmScaleCalculatedFor == frontId and mmScaleCalculatedMapID == mapID then return end
    -- The same front map failed a moment ago: asked again at the data pace, not at every
    -- tick (twice per tick: zone pins and the generals' context). Nothing is hidden or
    -- frozen by this: the callers do exactly what they did after a failed reading.
    local st = driverState
    if st.mmScaleRetryFor == frontId and st.mmScaleRetryMapID == mapID
        and GetTime() < (st.mmScaleRetryAt or 0) then
        return
    end
    pcall(function()
        if not C_Map.GetWorldPosFromMapPos or not CreateVector2D then return end
        local _, w0 = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 0))
        local _, wX = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(1, 0))
        local _, wY = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 1))
        if w0 and wX and wY then
            local dX = math.sqrt((wX.x - w0.x) ^ 2 + (wX.y - w0.y) ^ 2)
            local dY = math.sqrt((wY.x - w0.x) ^ 2 + (wY.y - w0.y) ^ 2)
            if dX > 0 then mmYardsPerPctX = dX / 100 end
            if dY > 0 then mmYardsPerPctY = dY / 100 end
            mmScaleCalculatedFor = frontId
            mmScaleCalculatedMapID = mapID
        end
    end)
    if mmScaleCalculatedFor ~= frontId or mmScaleCalculatedMapID ~= mapID then
        st.mmScaleRetryFor, st.mmScaleRetryMapID = frontId, mapID
        st.mmScaleRetryAt = GetTime() + MM_DATA_INTERVAL
    end
end

-- ---- Bouton minimap (style LibDBIcon) ----

function Overlord.MapMarkers:CreateMinimapButton()
    if minimapButton then
        self:RefreshMinimapButtonPosition()
        return minimapButton
    end

    -- Les gestionnaires de boutons (notamment MinimapButtonButton) detectent les
    -- boutons natifs par leur nom global. "OverlordMinimapBtn" ne correspondait
    -- pas a leur convention *MinimapButton* et le bouton etait en plus cree apres
    -- leurs scans de login. Core l'appelle desormais des ADDON_LOADED, puis garde
    -- des rattrapages idempotents a PLAYER_LOGIN et pendant l'init des pins.
    minimapButton = CreateFrame("Button", "OverlordMinimapButton", Minimap)
    minimapButton:SetSize(33, 33)
    minimapButton:SetFrameStrata("MEDIUM")
    minimapButton:SetFrameLevel(8)
    minimapButton:SetClampedToScreen(true)
    minimapButton:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local overlay = minimapButton:CreateTexture(nil, "OVERLAY")
    overlay:SetSize(53, 53)
    overlay:SetPoint("TOPLEFT")
    overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    local bg = minimapButton:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")

    local icon = minimapButton:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 7, -5)
    icon:SetTexture(ADDON_ICON)
    icon:SetTexCoord(0, 1, 0, 1)

    local angle = (OverlordDB and OverlordDB.minimapAngle) or math.rad(200)
    self:SetMinimapButtonPos(angle)

    -- 2.9.0: held left click moves it, as the other addons' buttons do (the right one still does).
    -- The game sends no click for a press that became a drag: the panel stays as it was.
    minimapButton:RegisterForDrag("LeftButton", "RightButton")
    minimapButton:RegisterForClicks("LeftButtonUp")

    minimapButton:SetScript("OnClick", function(_, button)
        if button == "RightButton" then return end
        if IsShiftKeyDown() and Overlord.Popups then
            Overlord.Popups:ShowQuickGuide()
            return
        end
        if Overlord.UI then Overlord.UI:Toggle() end
    end)

    local function OnDragUpdate(btn)
        local mx, my = Minimap:GetCenter()
        local cx, cy = GetCursorPosition()
        local s = Minimap:GetEffectiveScale()
        local a = math.atan2(cy / s - my, cx / s - mx)
        Overlord.MapMarkers:SetMinimapButtonPos(a)
        if OverlordDB then OverlordDB.minimapAngle = a end
    end
    minimapButton:SetScript("OnDragStart", function(btn)
        GameTooltip:Hide()
        btn:SetScript("OnUpdate", OnDragUpdate)
    end)
    minimapButton:SetScript("OnDragStop", function(btn)
        btn:SetScript("OnUpdate", nil)
    end)

    minimapButton:SetScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_LEFT")
        GameTooltip:AddLine("Overlord", 1, 0.82, 0.2)
        if Overlord.InstanceSuspended then
            GameTooltip:AddLine(L.DISABLED_IN_INSTANCE, 0.6, 0.6, 0.6)
        else
            -- Le front ou se trouve le joueur, nomme, et qui tient ses points (un point
            -- attaque reste a son detenteur). Hors d'un front : le dire, pas de compte.
            local front = Overlord.InActiveFront and Overlord.Fronts and Overlord.Fronts:GetCurrentFront()
            if front then
                GameTooltip:AddLine(front.mapName or front.id, 1, 1, 1)
                local alliance, horde, total = 0, 0, 0
                for _, zone in ipairs(Overlord.ZoneDatabase or {}) do
                    total = total + 1
                    if not zone._loginSyncUnconfirmed then
                        -- (Under attack, owner is the attacker: the holder is the defender.)
                        local holder = zone.owner
                        if zone.status == "in_progress" then
                            holder = Overlord.Zones:GetInterruptedCaptureRevertOwner(zone)
                        end
                        if holder == "Alliance" then
                            alliance = alliance + 1
                        elseif holder == "Horde" then
                            horde = horde + 1
                        end
                    end
                end
                GameTooltip:AddLine(string.format("|cff4d9eff%s %d|r  ·  |cffff4d4d%s %d|r  ·  |cff999999%s %d|r",
                    FACTION_ALLIANCE or L.HOF_CAT_ALLIANCE, alliance, FACTION_HORDE or L.HOF_CAT_HORDE, horde,
                    L.ZONE_NEUTRAL, total - alliance - horde))
            else
                GameTooltip:AddLine(L.TOOLTIP_NO_FRONT, 0.6, 0.6, 0.6)
            end
            -- Rang Overlord et Gloire, comme l'onglet de la fiche personnage.
            local ranks = Overlord.Ranks
            if ranks and ranks.GetState and ranks.GetRankName then
                local rankState = ranks:GetState()
                local glory = BreakUpLargeNumbers and BreakUpLargeNumbers(rankState.glory) or tostring(rankState.glory)
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(string.format("%s  ·  %s %s", ranks:GetRankName(rankState.rank), glory,
                    L.RANK_GLORY or "Glory"), 0.95, 0.88, 0.70)
            end
        end
        GameTooltip:Show()
    end)
    minimapButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    -- Le bouton est cree avant PLAYER_LOGIN, donc avant la restauration des
    -- dimensions de la minimap par le mode Edition et les addons d'interface.
    local function refreshPosition()
        Overlord.MapMarkers:RefreshMinimapButtonPosition()
    end
    Minimap:HookScript("OnSizeChanged", refreshPosition)
    Minimap:HookScript("OnShow", refreshPosition)
    C_Timer.After(0, refreshPosition)
    minimapButton:SetShown(IsMinimapButtonEnabled())
    return minimapButton
end

function Overlord.MapMarkers:RefreshMinimapButtonVisibility()
    local button = minimapButton or self:CreateMinimapButton()
    if not button then return end
    button:SetShown(IsMinimapButtonEnabled())
end

function Overlord.MapMarkers:SetMinimapButtonPos(angle)
    if not minimapButton then return end
    angle = tonumber(angle)
    if not angle or angle ~= angle or math.abs(angle) == math.huge then angle = math.rad(200) end
    minimapButton._overlordMinimapAngle = angle
    -- Meme marge de bord que les boutons LibDBIcon ; utiliser les deux axes
    -- pour ne pas eloigner le bouton d'une minimap rectangulaire/redimensionnee.
    local w, h = Minimap:GetWidth() / 2 + 5, Minimap:GetHeight() / 2 + 5
    local x, y = math.cos(angle), math.sin(angle)
    if GetMinimapShape and GetMinimapShape() == "SQUARE" then
        local edge = math.max(math.abs(x), math.abs(y))
        x, y = x / edge, y / edge
    end
    x, y = x * w, y * h
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

function Overlord.MapMarkers:RefreshMinimapButtonPosition()
    if not minimapButton or minimapButton:GetParent() ~= Minimap then return end
    local _, relativeTo = minimapButton:GetPoint()
    -- Un button-bag peut garder le parent mais remplacer l'ancre : ne pas lui
    -- reprendre son icone lors d'un resize ou d'un nouvel appel d'initialisation.
    if relativeTo and relativeTo ~= Minimap then return end
    self:SetMinimapButtonPos(minimapButton._overlordMinimapAngle)
end

-- ---- Cercles de zone sur la minimap (comme la grande carte) ----

local function IsMinimapCaptureZonesEnabled()
    local v = OverlordDB and OverlordDB.config and OverlordDB.config.showMinimapCaptureZones
    if v == nil then return true end
    return v == true
end

-- Pas de souris : le survol des points Blizzard (chasseur, nourriture) passe a travers.
local function ConfigureMinimapCaptureZonePin(pin)
    if not pin then return end
    pin:EnableMouse(false)
    pin:SetScript("OnEnter", nil)
    pin:SetScript("OnLeave", nil)
end

function Overlord.MapMarkers:CreateMinimapPins()
    for _, zone in ipairs(Overlord.ZoneDatabase) do
        if minimapPins[zone.id] then
            minimapPins[zone.id].zone = zone
            ConfigureMinimapCaptureZonePin(minimapPins[zone.id])
        else
            local pin = CreateMinimapCirclePin({ 1, 1, 1, 0.3 }, { 1, 1, 1, 0.5 })
            ConfigureMinimapCaptureZonePin(pin)
            pin.zone = zone
            pin:Hide()
            minimapPins[zone.id] = pin
        end
    end
end

function Overlord.MapMarkers:GetMinimapRadius()
    if C_Minimap and C_Minimap.GetViewRadius then
        local ok, r = pcall(C_Minimap.GetViewRadius)
        if ok and r then return r end
    end
    return 233
end

function Overlord.MapMarkers:UpdateMinimapPins(fullRefresh)
    if not Overlord.IsInitialized or not Overlord.InActiveFront then
        self:HideMinimapPins()
        return
    end

    if not IsMinimapCaptureZonesEnabled() then
        for _, pin in pairs(minimapPins) do
            if pin:IsShown() then pin:Hide() end
        end
        return
    end

    -- Garantir un pin par zone sans scanner/recreer sur le chemin position (chaque tick en mouvement).
    if fullRefresh then self:CreateMinimapPins() end

    -- Echelle et position via la carte Zone du front, pas la sous-carte joueur (donjon / etage).
    local frontMapID = GetActiveFrontMapID()
    if not frontMapID then
        self:HideMinimapPins()
        return
    end
    if not IsMinimapFrontOverlayMap(mmCachedMapID) then
        for _, pin in pairs(minimapPins) do
            if pin:IsShown() then pin:Hide() end
        end
        return
    end
    self:CalcMinimapScale()
    if not mmYardsPerPctX or not mmYardsPerPctY then
        self:HideMinimapPins()
        return
    end
    local px, py = GetPlayerPositionForResourceMap(frontMapID)
    if not px or not py then
        self:HideMinimapPins()
        return
    end
    local halfMM = mmCachedHalfMM
    local pxPerYard = mmCachedPxPerYard
    local rotateMM = mmCachedRotate
    local facing = mmCachedFacing

    local sinF, cosF
    if rotateMM then
        sinF, cosF = math.sin(-facing), math.cos(-facing)
    end

    local opacityScale = GetMinimapOverlayOpacityScale()
    for _, zone in ipairs(Overlord.ZoneDatabase) do
        local pin = minimapPins[zone.id]
        if pin then
            if fullRefresh or pin._olZoneStyle == nil then
                local r, g, b, fa, ba = GetFactionZoneColors(zone, Overlord.Zones:IsZoneAttackable(zone))
                pin._olZoneStyle = true
                pin._olZR, pin._olZG, pin._olZB = r, g, b
                pin._olZFA, pin._olZBA = fa * opacityScale, ba * opacityScale
            end
            UpdateMinimapCirclePin(pin, zone.center, zone.radius, 1, 10,
                px, py, mmYardsPerPctX, mmYardsPerPctY, pxPerYard, halfMM,
                rotateMM, sinF, cosF, pin._olZR, pin._olZG, pin._olZB, pin._olZFA, pin._olZBA,
                nil, nil, nil, fullRefresh)
        end
    end
end

function Overlord.MapMarkers:HideMinimapPins()
    for _, pin in pairs(minimapPins) do
        if pin:IsShown() then pin:Hide() end
    end
    self:HideMinimapGeneralPins()
end

function Overlord.MapMarkers:RefreshMinimapOverlayOpacity()
    for _, pin in pairs(minimapPins) do
        if pin then
            pin._olFillAlpha = nil
            pin._olBorderAlpha = nil
            pin._olZoneStyle = nil
        end
    end
    if Overlord.InActiveFront then
        self:UpdateMinimapPins(true)
    end
end

function Overlord.MapMarkers:MinimapIconsEnabled()
    return IsMinimapCaptureZonesEnabled()
end

function Overlord.MapMarkers:HideAllMinimapIcons()
    for _, pin in pairs(minimapPins) do
        if pin:IsShown() then pin:Hide() end
    end
    self:HideMinimapGeneralPins()
    self:HideMinimapMinePins()
    self:HideMinimapKeepPin()
    self:HideMinimapOutpostPin()
end

function Overlord.MapMarkers:RefreshMinimapCaptureZonesVisibility()
    if not IsMinimapCaptureZonesEnabled() then
        self:HideAllMinimapIcons()
        self:EnsureMinimapDriverVisible()
        return
    end
    -- Option rallumee : le prochain tick redessine toutes les icones.
    driverState.WakeMinimapDriver()
    if Overlord.InActiveFront then
        self:UpdateMinimapPins(false)
    else
        for _, pin in pairs(minimapPins) do
            if pin:IsShown() then pin:Hide() end
        end
    end
    self:EnsureMinimapDriverVisible()
end

-- ============ Pins ressources sur la minimap (mines) ============

local minimapMinePins = {}
local mineYardsPerPct = {}

-- 2.0.3: mines in warm stone with a gold rim (yellow now means a point to attack).
local MINE_MINIMAP_FILL = { 0.52, 0.45, 0.36, 0.34 }
local MINE_MINIMAP_BORDER = { 1, 0.82, 0, 0.58 }

local function ResolveResourceMinimapMapID(mapID, isResourceMapID)
    if not mapID or not isResourceMapID then return nil end
    -- The last answer per resolver is kept, a miss too, but only when every map read of
    -- the walk succeeded (C_Map can be empty while loading). Keeps and outposts resolve
    -- through the active front, so the front is part of the key.
    local memos = driverState.resourceMapMemo
    if not memos then
        memos = {}
        driverState.resourceMapMemo = memos
    end
    local memo = memos[isResourceMapID]
    local frontId = Overlord.Fronts and Overlord.Fronts.activeFrontId or false
    if memo and memo.source == mapID and memo.front == frontId then return memo.result end
    local resolvedMapID = mapID
    local depth = 0
    local readFailed = false
    while resolvedMapID and not isResourceMapID(resolvedMapID) and depth < 3 do
        local ok, info = pcall(C_Map.GetMapInfo, resolvedMapID)
        if not ok or not info then readFailed = true end
        if not ok or not info or not info.parentMapID or info.parentMapID == 0 then break end
        resolvedMapID = info.parentMapID
        depth = depth + 1
    end
    local result = nil
    if resolvedMapID and isResourceMapID(resolvedMapID) then result = resolvedMapID end
    if result or not readFailed then
        if not memo then
            memo = {}
            memos[isResourceMapID] = memo
        end
        memo.source, memo.front, memo.result = mapID, frontId, result
    end
    return result
end

local function CalcResourceYardsPerPct(cache, mapID)
    if not cache or not mapID then return end
    local hit = cache[mapID]
    -- A map without world positions is asked again at the data pace (MM_DATA_INTERVAL),
    -- not at every tick: its pins keep the readers' 30 yards per percent meanwhile.
    if hit and (not hit.retryAt or GetTime() < hit.retryAt) then return end
    pcall(function()
        if not C_Map.GetWorldPosFromMapPos or not CreateVector2D then return end
        local _, w0 = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 0))
        local _, wX = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(1, 0))
        local _, wY = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 1))
        if w0 and wX and wY then
            local dX = math.sqrt((wX.x - w0.x) ^ 2 + (wX.y - w0.y) ^ 2)
            local dY = math.sqrt((wY.x - w0.x) ^ 2 + (wY.y - w0.y) ^ 2)
            if dX > 0 and dY > 0 then
                cache[mapID] = { x = dX / 100, y = dY / 100 }
            end
        end
    end)
    if cache[mapID] == hit then
        -- Not computed: the same value the readers use without one, asked again later.
        if hit then
            hit.retryAt = GetTime() + MM_DATA_INTERVAL
        else
            cache[mapID] = { x = 30, y = 30, retryAt = GetTime() + MM_DATA_INTERVAL }
        end
    end
end

local function ShowMineResourceTooltip(mine)
    if not mine then return end
    local tp = Overlord.UI.TooltipPalette()
    GameTooltip:AddLine(mine.name, tp.HL[1], tp.HL[2], tp.HL[3])
    GameTooltip:AddLine(L.MINE_TOOLTIP, tp.MUTED[1], tp.MUTED[2], tp.MUTED[3])
    if Overlord.Ressources then
        local stock = Overlord.Ressources:GetMineStock(mine.id)
        local stockMax = Overlord.Ressources:GetMineStockMax()
        GameTooltip:AddLine(string.format(L.MINE_STOCK, stock, stockMax), tp.HL[1], tp.HL[2], tp.HL[3])
    end
    GameTooltip:Show()
end

local function CreateResourceMinimapPins(cfg)
    local database = cfg.database()
    if not database then return end
    for _, resource in ipairs(database) do
        local existing = cfg.pins[resource.id]
        if existing then
            existing.resource = resource
            existing[cfg.field] = resource
        else
            -- Placeholder si getCircleColors fournit les vraies couleurs au premier tick (fortins).
            local fill = cfg.fillColor or { 0.62, 0.65, 0.60, 0.34 }
            local border = cfg.borderColor or { fill[1], fill[2], fill[3], 0.58 }
            local pin = CreateMinimapCirclePin(fill, border)
            pin:EnableMouse(true)
            SafeSetPassThroughButtons(pin)
            pin:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, cfg.tooltipAnchor or "ANCHOR_CURSOR")
                cfg.tooltip(self.resource or self[cfg.field])
            end)
            pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
            pin.resource = resource
            pin[cfg.field] = resource
            pin:Hide()
            cfg.pins[resource.id] = pin
        end
    end
end

local function UpdateResourceMinimapPins(cfg, dataRefresh)
    local database = cfg.database()
    if not database then return false end
    local sourceMapID = mmCachedMapID
    local mapID = cfg._resolvedSourceMapID == sourceMapID and cfg._resolvedMapID or nil
    if not mapID then
        mapID = ResolveResourceMinimapMapID(sourceMapID, cfg.isMapID)
        if mapID then
            cfg._resolvedSourceMapID = sourceMapID
            cfg._resolvedMapID = mapID
        end
    end
    if not mapID then return false end
    local px, py = GetPlayerPositionForResourceMap(mapID)
    if not px or not py then return false end
    CalcResourceYardsPerPct(cfg.yardsPerPct, mapID)

    local halfMM = mmCachedHalfMM
    local pxPerYard = mmCachedPxPerYard
    local rotateMM = mmCachedRotate
    local facing = mmCachedFacing
    local ypp = cfg.yardsPerPct[mapID]
    local yppX = ypp and ypp.x or 30
    local yppY = ypp and ypp.y or 30
    local avgYPP = (yppX + yppY) / 2
    local minDiameter = cfg.minDiameter or 8
    local opacityScale = cfg.applyMinimapOpacity and GetMinimapOverlayOpacityScale() or 1

    local sinF, cosF
    if rotateMM then
        sinF, cosF = math.sin(-facing), math.cos(-facing)
    end

    for _, resource in ipairs(database) do
        local pin = cfg.pins[resource.id]
        if pin and Overlord.Zones:ResourceMatchesMap(resource, mapID) then
            if dataRefresh or pin._olResourceStyle == nil then
                local r, g, b, fa, ba, br, bg, bb
                if cfg.getCircleColors then
                    r, g, b, fa, ba, br, bg, bb = cfg.getCircleColors(resource, mapID)
                    br = br or r
                    bg = bg or g
                    bb = bb or b
                else
                    r = cfg.fillColor[1]
                    g = cfg.fillColor[2]
                    b = cfg.fillColor[3]
                    fa = cfg.fillColor[4]
                    ba = cfg.borderColor[4]
                    br = cfg.borderColor[1]
                    bg = cfg.borderColor[2]
                    bb = cfg.borderColor[3]
                end
                local radius, radiusScale
                if cfg.getRadius then
                    radius, radiusScale = cfg.getRadius(resource, avgYPP)
                else
                    radius = resource.radius
                    radiusScale = type(cfg.radiusScale) == "function" and cfg.radiusScale() or 1
                end
                pin._olResourceStyle = true
                pin._olRR, pin._olRG, pin._olRB = r, g, b
                pin._olRFA, pin._olRBA = fa * opacityScale, ba * opacityScale
                pin._olRBR, pin._olRBG, pin._olRBB = br, bg, bb
                pin._olRRadius, pin._olRRadiusScale = radius, radiusScale
            end
            UpdateMinimapCirclePin(pin, resource.center, pin._olRRadius, pin._olRRadiusScale, minDiameter,
                px, py, yppX, yppY, pxPerYard, halfMM, rotateMM, sinF, cosF,
                pin._olRR, pin._olRG, pin._olRB, pin._olRFA, pin._olRBA,
                pin._olRBR, pin._olRBG, pin._olRBB, dataRefresh)
        elseif pin and pin:IsShown() then
            pin:Hide()
        end
    end
    return true
end

local function HideResourceMinimapPins(pins)
    for _, pin in pairs(pins) do
        if pin:IsShown() then pin:Hide() end
    end
end

local MINE_MINIMAP_CONFIG = {
    pins = minimapMinePins,
    yardsPerPct = mineYardsPerPct,
    field = "mine",
    fillColor = MINE_MINIMAP_FILL,
    borderColor = MINE_MINIMAP_BORDER,
    database = function() return Overlord.MineDatabase end,
    isMapID = function(mid) return Overlord.Zones and Overlord.Zones:IsMineMapID(mid) end,
    radiusScale = function() return Overlord.MineMapCircleScale or 0.50 end,
    tooltip = ShowMineResourceTooltip,
}

function Overlord.MapMarkers:CalcMineYardsPerPct(mapID)
    CalcResourceYardsPerPct(mineYardsPerPct, mapID)
end

function Overlord.MapMarkers:CreateMinimapMinePins()
    CreateResourceMinimapPins(MINE_MINIMAP_CONFIG)
end

function Overlord.MapMarkers:CheckMineMinimap()
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    local mineMapID = ok and ResolveResourceMinimapMapID(mapID, MINE_MINIMAP_CONFIG.isMapID) or nil
    if mineMapID and not Overlord.InstanceSuspended then
        MINE_MINIMAP_CONFIG._resolvedSourceMapID = mapID
        MINE_MINIMAP_CONFIG._resolvedMapID = mineMapID
        self:CreateMinimapMinePins()
        self:CalcMineYardsPerPct(mineMapID)
        mmMineMapActive = true
    else
        mmMineMapActive = false
        self:HideMinimapMinePins()
    end
    self:EnsureMinimapDriverVisible()
end

function Overlord.MapMarkers:UpdateMinimapMinePins(dataRefresh)
    if not UpdateResourceMinimapPins(MINE_MINIMAP_CONFIG, dataRefresh) then
        self:HideMinimapMinePins()
    end
end

function Overlord.MapMarkers:HideMinimapMinePins()
    HideResourceMinimapPins(minimapMinePins)
end


-- Icones sur la carte continent EK (mines d'or + logos domination) : meme principe que les pins
-- (largeur canvas * fraction, bornee) - herite du zoom comme le calque carte ; pas SetIgnoreParentScale.
local EK_CONTINENT_MAP_PIN_MIN = 20
local EK_CONTINENT_MAP_PIN_MAX = 30
local EK_CONTINENT_MAP_PIN_FRAC = 0.019

local function GetEKContinentMapPinSize(cw)
    if not cw or cw == 0 then return EK_CONTINENT_MAP_PIN_MIN end
    return math.max(EK_CONTINENT_MAP_PIN_MIN, math.min(EK_CONTINENT_MAP_PIN_MAX, cw * EK_CONTINENT_MAP_PIN_FRAC))
end

-- Logos domination continent (EK / Kalimdor)
-- Domination >= 80 % : logos timer faction ; front conteste : bannieres assaut BfA (64x64 natif)
local DOMINANCE_ALLIANCE_ATLAS = "AllianceAssaultsMapBanner"
local DOMINANCE_HORDE_ATLAS = "HordeAssaultsMapBanner"
local DOMINANCE_ALLIANCE_TEXTURE = "Interface\\Timer\\Alliance-Logo"
local DOMINANCE_HORDE_TEXTURE = "Interface\\Timer\\Horde-Logo"
local DOMINANCE_ATLAS_NATIVE_SIZE = 64
-- Meme systeme que GetFrontOverlayDiameter (cercles de zone)
-- canvasWidth * fraction * scaleRatio = taille stable au zoom.
local EK_DOMINANCE_LOGO_BASE = 0.032
local EK_DOMINANCE_GAP_BASE = 0.012

local dominanceAtlasNativeSizeResolved = nil

local function ResolveDominanceAtlasNativeSize()
    if dominanceAtlasNativeSizeResolved then return dominanceAtlasNativeSizeResolved end
    local size = DOMINANCE_ATLAS_NATIVE_SIZE
    if C_Texture and C_Texture.GetAtlasInfo then
        local ok, info = pcall(C_Texture.GetAtlasInfo, DOMINANCE_ALLIANCE_ATLAS)
        if ok and info then
            local raw = info.rawSize
            if raw and raw.x and raw.x > 0 then
                size = math.max(raw.x, raw.y or 0)
            elseif info.width and info.width > 0 then
                size = math.max(info.width, info.height or info.width)
            end
        end
    end
    dominanceAtlasNativeSizeResolved = size
    return size
end

local function PrepareDominanceTexture(tex)
    if not tex then return end
    if tex.SetSnapToPixelGrid then
        pcall(tex.SetSnapToPixelGrid, tex, true)
    end
    if tex.SetTexelSnappingBias then
        pcall(tex.SetTexelSnappingBias, tex, 0)
    end
end

local function ApplyDominanceAssaultIcon(tex, faction)
    if not tex or not tex.SetAtlas then return end
    local atlas = (faction == "Horde") and DOMINANCE_HORDE_ATLAS or DOMINANCE_ALLIANCE_ATLAS
    PrepareDominanceTexture(tex)
    pcall(tex.SetAtlas, tex, atlas)
end

local function ApplyDominanceTimerLogo(tex, faction)
    if not tex or not tex.SetTexture then return end
    local path = (faction == "Horde") and DOMINANCE_HORDE_TEXTURE or DOMINANCE_ALLIANCE_TEXTURE
    PrepareDominanceTexture(tex)
    tex:SetTexture(path)
    tex:SetTexCoord(0, 1, 0, 1)
end

-- Zoom natif de la carte : toutes ses cartes (monde, continents, zones) partagent la meme
-- couche d'art Blizzard, de 1 a 2,14 fois la carte ajustee a sa fenetre (donnees du client,
-- lues le 17/10/2026). Un addon de carte peut zoomer un continent bien plus loin : les
-- marqueurs proportionnels a la carte (logos de domination, fortins et avant-postes
-- projetes, blasons du monde) cessent alors de grossir, a leur taille du zoom natif maximal.
-- Positions inchangees ; calcule au layout seulement, jamais a chaque image.
-- parent : le calque des marqueurs, enfant direct du cadre de la fenetre de carte.
function Overlord.MapMarkers.CapMarkerScaleRatio(canvas, parent, scaleRatio)
    local viewport = parent and parent.GetParent and parent:GetParent()
    if not canvas or not viewport or not viewport.GetWidth or not scaleRatio then return scaleRatio end
    local cw, ch = canvas:GetWidth(), canvas:GetHeight()
    local vw, vh = viewport:GetWidth(), viewport:GetHeight()
    if not cw or cw <= 0 or not ch or ch <= 0 or not vw or vw <= 0 or not vh or vh <= 0 then
        return scaleRatio
    end
    -- 2.15 : le maximum natif (2,14) plus une marge d'arrondi.
    local maxRatio = math.min(vw / cw, vh / ch) * 2.15
    if scaleRatio > maxRatio then return maxRatio end
    return scaleRatio
end

local function GetEKDominanceLogoSize(canvas, parent, capAssaultAtlas)
    if not canvas then return 50 end
    local cw = canvas:GetWidth()
    if not cw or cw == 0 then return 50 end
    local scaleRatio = 1
    if parent then
        local canvasScale = canvas:GetEffectiveScale()
        local parentScale = parent:GetEffectiveScale()
        if canvasScale and parentScale and parentScale > 0 then
            scaleRatio = canvasScale / parentScale
        end
    end
    scaleRatio = Overlord.MapMarkers.CapMarkerScaleRatio(canvas, parent, scaleRatio)
    local computed = cw * EK_DOMINANCE_LOGO_BASE * scaleRatio * Overlord.MapMarkers.GetMapIconScale()
    if capAssaultAtlas then
        return math.min(computed, ResolveDominanceAtlasNativeSize())
    end
    return computed
end

local function GetEKDominanceGap(canvas, parent)
    if not canvas then return 15 end
    local cw = canvas:GetWidth()
    if not cw or cw == 0 then return 15 end
    local scaleRatio = 1
    if parent then
        local canvasScale = canvas:GetEffectiveScale()
        local parentScale = parent:GetEffectiveScale()
        if canvasScale and parentScale and parentScale > 0 then
            scaleRatio = canvasScale / parentScale
        end
    end
    return cw * EK_DOMINANCE_GAP_BASE * Overlord.MapMarkers.CapMarkerScaleRatio(canvas, parent, scaleRatio)
end

local function HideEKDominanceVisuals(overlay)
    if not overlay then return end
    if overlay.logo then overlay.logo:Hide() end
    if overlay.contestedA then overlay.contestedA:Hide() end
    if overlay.contestedH then overlay.contestedH:Hide() end
end

-- ============ Dominance sur cartes continent (EK / Kalimdor, dezoom) ============
-- Logo timer si une faction domine ; bannieres assaut BfA si le front est conteste.

local ekOverlays = {}

local EK_FRONT_LOGO_OFFSETS = {
    gilneas = { x = 0.008, y = 0 },
}

-- Continent of a zone map: first ancestor of type Continent (the zone's parent when
-- the client gives no map type). nil when the map does not exist on this client.
local function ContinentOfMap(mapID)
    local continentType = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    if not ok or not info then return nil end
    local firstParent = info.parentMapID
    local cur, depth = info, 0
    while cur and depth < 8 do
        if cur.mapType == continentType then return cur.mapID or mapID end
        local parentID = cur.parentMapID
        if not parentID or parentID <= 0 then break end
        local okParent, parentInfo = pcall(C_Map.GetMapInfo, parentID)
        if not okParent or not parentInfo then break end
        if parentInfo.mapType == continentType then return parentID end
        cur, depth = parentInfo, depth + 1
    end
    if info.mapType == nil and firstParent and firstParent > 0 then return firstParent end
    return nil
end

-- Fixed reference zones, Classic ids first (Retail ones as a fallback): the result
-- no longer depends on the front the player stands in. Resolving from the active
-- front made a player on a Kalimdor front take Kalimdor for the Eastern Kingdoms,
-- and the Retail-only Kalimdor id (via map 463) left the Classic Kalimdor map
-- without its domination logos.
local EK_REFERENCE_ZONES = { 1429, 1417, 1424, 1433, 37, 14, 25 }       -- Elwynn, Arathi, Hillsbrad, Redridge
local KALIMDOR_REFERENCE_ZONES = { 1411, 1440, 1413, 1, 63, 10 }       -- Durotar, Ashenvale, Barrens

local function ResolveContinentFrom(zones, other)
    for _, zoneID in ipairs(zones) do
        local continent = ContinentOfMap(zoneID)
        if continent and continent ~= other then return continent end
    end
    return nil
end

-- A failed lookup (maps unknown to this client) is retried at most every 30 s,
-- not on every call of the map driver.
local ekRetryAt, kalimdorRetryAt = 0, 0

function Overlord.MapMarkers:ResolveEKMapID()
    if resolvedEKMapID then return resolvedEKMapID end
    if GetTime() < ekRetryAt then return nil end
    local kalID = self:ResolveKalimdorMapID()
    resolvedEKMapID = ResolveContinentFrom(EK_REFERENCE_ZONES, kalID)
    if not resolvedEKMapID then ekRetryAt = GetTime() + 30 end
    return resolvedEKMapID
end

function Overlord.MapMarkers:ResolveKalimdorMapID()
    if resolvedKalimdorMapID then return resolvedKalimdorMapID end
    if GetTime() < kalimdorRetryAt then return nil end
    resolvedKalimdorMapID = ResolveContinentFrom(KALIMDOR_REFERENCE_ZONES, nil)
    if not resolvedKalimdorMapID then kalimdorRetryAt = GetTime() + 30 end
    return resolvedKalimdorMapID
end

-- Cartes ou les fortins sont des pins projetes (continent EK, Kalimdor, carte regionale type Durotar).
function Overlord.MapMarkers:IsGuildKeepProjectionMap(mapID)
    if not mapID then return false end
    if self:IsEKMap(mapID) then return true end
    local kalID = self:ResolveKalimdorMapID()
    if kalID and mapID == kalID then return true end
    if Overlord.GuildKeepSites then
        for _, site in pairs(Overlord.GuildKeepSites) do
            if site.regionalMapIDs and site.regionalMapIDs[mapID] then
                return true
            end
        end
    end
    if Overlord.OutpostSites then
        for _, site in pairs(Overlord.OutpostSites) do
            if site.regionalMapIDs and site.regionalMapIDs[mapID] then
                return true
            end
        end
    end
    if Overlord.GuildHonorSites then
        for _, site in pairs(Overlord.GuildHonorSites) do
            local visibleOnMap = not Overlord.GuildHonor
                or not Overlord.GuildHonor.IsVisibleOnMap
                or Overlord.GuildHonor:IsVisibleOnMap(site)
            if visibleOnMap then
                if site.mapID == mapID then return true end
                if site.mapIDs and site.mapIDs[mapID] then return true end
                if site.regionalMapIDs and site.regionalMapIDs[mapID] then return true end
                if Overlord.GuildHonor and Overlord.GuildHonor.ShouldProjectHonorPinOnMap
                    and Overlord.GuildHonor:ShouldProjectHonorPinOnMap(site, mapID) then
                    return true
                end
                if Overlord.GuildHonor and Overlord.GuildHonor.SiteMatchesMapID then
                    if Overlord.GuildHonor:SiteMatchesMapID(site, mapID) then return true end
                end
            end
        end
    end
    return false
end

function Overlord.MapMarkers:IsEKMap(mapID)
    if not mapID then return false end
    if continentProbeMapID == mapID and continentProbeEKValid then
        return continentProbeIsEK
    end
    local ekID = self:ResolveEKMapID()
    local isEK = false
    if ekID then
        if mapID == ekID then
            isEK = true
        else
            local cur, depth = mapID, 0
            while cur and cur > 0 and depth < 16 do
                local ok, info = pcall(C_Map.GetMapInfo, cur)
                if not ok or not info then break end
                cur = info.parentMapID
                depth = depth + 1
                if cur == ekID then
                    isEK = true
                    break
                end
            end
        end
    end
    -- Continent not resolved yet: answer without caching, the next call retries.
    if not ekID then return false end
    if continentProbeMapID ~= mapID then
        continentProbeMapID = mapID
        continentProbeKalValid = false
    end
    continentProbeIsEK = isEK
    continentProbeEKValid = true
    return isEK
end

function Overlord.MapMarkers:IsKalimdorMap(mapID)
    if not mapID then return false end
    if continentProbeMapID == mapID and continentProbeKalValid then
        return continentProbeIsKal
    end
    local kalID = self:ResolveKalimdorMapID()
    local isKal = false
    if kalID then
        if mapID == kalID then
            isKal = true
        else
            local cur, depth = mapID, 0
            while cur and cur > 0 and depth < 16 do
                local ok, info = pcall(C_Map.GetMapInfo, cur)
                if not ok or not info then break end
                cur = info.parentMapID
                depth = depth + 1
                if cur == kalID then
                    isKal = true
                    break
                end
            end
        end
    end
    if not kalID then return false end
    if continentProbeMapID ~= mapID then
        continentProbeMapID = mapID
        continentProbeEKValid = false
    end
    continentProbeIsKal = isKal
    continentProbeKalValid = true
    return isKal
end

-- Cache session (frontMapID -> continentMapID -> nx, ny) : geometrie continentale statique.
-- RefreshEKDominance n'est plus appele a 60 Hz (seulement layout/content), mais le cache
-- evite quand meme C_Map.GetMapRectOnMap a chaque pan/zoom.
local frontContinentPosCache = {}
-- Pool de frames dominance EK (SetParent(nil) sans pool = fuite frames WoW).
local ekDominanceFramePool = {}

local function GetFrontPositionOnContinentMap(front, continentMapID)
    local frontMapID = front and Overlord.Fronts and Overlord.Fronts:GetMapID(front.id)
    if not frontMapID or not continentMapID or not C_Map.GetMapRectOnMap then
        return nil, nil
    end
    local byContinent = frontContinentPosCache[frontMapID]
    local cached = byContinent and byContinent[continentMapID]
    if cached then
        return cached[1], cached[2]
    end
    local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, frontMapID, continentMapID)
    if ok and minX and maxX and minY and maxY and maxX > minX and maxY > minY then
        local nx, ny = (minX + maxX) / 2, (minY + maxY) / 2
        if not byContinent then
            byContinent = {}
            frontContinentPosCache[frontMapID] = byContinent
        end
        byContinent[continentMapID] = { nx, ny }
        return nx, ny
    end
    return nil, nil
end

function Overlord.MapMarkers:GetDominantFaction(front)
    if not Overlord.IsInitialized then return nil end
    local zones = front and front.zones
    if not zones then return nil end
    local total = #zones
    if total == 0 then return nil end
    local alliance = 0
    local horde = 0
    for _, zone in ipairs(zones) do
        local owner = Overlord.Zones:GetPointSide(zone)
        if owner == "Alliance" then
            alliance = alliance + 1
        elseif owner == "Horde" then
            horde = horde + 1
        end
    end
    local threshold = math.ceil(total * DOMINANCE_THRESHOLD)
    if alliance >= threshold then return "Alliance" end
    if horde >= threshold then return "Horde" end
    return nil
end

function Overlord.MapMarkers:CreateEKDominanceOverlay(canvas)
    local parent = GetOverlayParent()
    if not parent then return nil end
    -- Pivot sur le calque carte : position fiable, taille compensee au refresh.
    local root = table.remove(ekDominanceFramePool)
    if root then
        root:SetParent(parent)
        HideEKDominanceVisuals(root)
        root._ekDominanceFaction = nil
    else
        root = Overlord.MapMarkers.NewFrame("Frame", parent)
        root._ekDominanceAnchorV2 = true
        root._ekDominanceScaleCompensated = true
        root._ekDominanceAssaultIcon = true

        local logo = root:CreateTexture(nil, "OVERLAY", nil, 3)
        PrepareDominanceTexture(logo)
        logo:SetAlpha(0.85)
        logo:Hide()
        root.logo = logo

        local contestedA = root:CreateTexture(nil, "OVERLAY", nil, 3)
        PrepareDominanceTexture(contestedA)
        contestedA:SetAlpha(0.85)
        contestedA:Hide()
        root.contestedA = contestedA

        local contestedH = root:CreateTexture(nil, "OVERLAY", nil, 3)
        PrepareDominanceTexture(contestedH)
        contestedH:SetAlpha(0.85)
        contestedH:Hide()
        root.contestedH = contestedH
    end
    root:SetFrameStrata(parent:GetFrameStrata())
    root:SetFrameLevel((parent:GetFrameLevel() or 0) + 40)
    root:SetSize(2, 2)
    root:Hide()
    return root
end

function Overlord.MapMarkers:RefreshEKDominance(recomputeFaction)
    local canvas = GetCanvas()
    local parent = GetOverlayParent()
    if not canvas or not parent then
        self:HideEKDominance()
        return
    end

    if not Overlord.IsInitialized then
        self:HideEKDominance()
        return
    end
    -- (The War map has its own banners.)
    if self.IsStaffShown and self:IsStaffShown() then
        self:HideEKDominanceLogos()
        return
    end

    local cw = canvas:GetWidth()
    local ch = canvas:GetHeight()
    if not cw or cw == 0 then
        return
    end

    wipe(ekVisibleFrontIds)
    if not Overlord.Fronts or not Overlord.Fronts.Order or not Overlord.Fronts.Registry then
        self:HideEKDominance()
        return
    end
    -- Sizes shared by every front (canvas and layer only): computed once per pass.
    local logoSize, contestedLogoSize, halfSize, gap
    local strata = parent:GetFrameStrata()
    local level = (parent:GetFrameLevel() or 0) + 40
    -- (A closed front wears its holder's logo on a continent map only: this pass also runs on the
    -- front's own zone map, whose rect is the whole canvas.)
    local campaign = Overlord.Campaign
    local onContinent = trackedMapID == self:ResolveEKMapID() or trackedMapID == self:ResolveKalimdorMapID()
    for _, frontId in ipairs(Overlord.Fronts.Order) do
        local front = Overlord.Fronts.Registry[frontId]
        local closed = Overlord.Fronts:IsFrontClosed(frontId)
        local holder = closed and onContinent and campaign and campaign:Holder(frontId)
        if front and (not closed or holder) then
            local nx, ny = GetFrontPositionOnContinentMap(front, trackedMapID)
            if nx and ny then
                ekVisibleFrontIds[front.id] = true
                local overlay = ekOverlays[front.id]
                if overlay and (overlay:GetParent() ~= parent or not overlay._ekDominanceAnchorV2
                    or not overlay._ekDominanceScaleCompensated or not overlay._ekDominanceAssaultIcon) then
                    overlay:Hide()
                    HideEKDominanceVisuals(overlay)
                    overlay._ekDominanceFaction = nil
                    pcall(overlay.SetParent, overlay, nil)
                    ekDominanceFramePool[#ekDominanceFramePool + 1] = overlay
                    ekOverlays[front.id] = nil
                    overlay = nil
                end
                if not overlay then
                    overlay = self:CreateEKDominanceOverlay(canvas)
                    ekOverlays[front.id] = overlay
                end
                if overlay then
                    if overlay:GetFrameStrata() ~= strata then overlay:SetFrameStrata(strata) end
                    if overlay:GetFrameLevel() ~= level then overlay:SetFrameLevel(level) end
                    local offset = EK_FRONT_LOGO_OFFSETS[front.id]
                    if offset then
                        nx = nx + offset.x
                        ny = ny + offset.y
                    end
                    local x = nx * cw
                    local yDown = ny * ch
                    local ox, oy = GetOverlayPoint(canvas, parent, x, yDown)
                    if ox and oy then
                        ox = math.floor(ox + 0.5)
                        oy = math.floor(oy + 0.5)
                        overlay:ClearAllPoints()
                        overlay:SetSize(2, 2)
                        overlay:SetPoint("CENTER", parent, "TOPLEFT", ox, oy)
                        if not logoSize then
                            logoSize = math.floor(GetEKDominanceLogoSize(canvas, parent, false) + 0.5)
                            contestedLogoSize = math.floor(GetEKDominanceLogoSize(canvas, parent, true) + 0.5)
                            halfSize = math.floor(contestedLogoSize * 0.84 + 0.5)
                            gap = math.floor(GetEKDominanceGap(canvas, parent) + 0.5)
                        end
                        local faction = overlay._ekDominanceFaction
                        if closed then
                            -- From the line, never from the points; forgotten for its opening.
                            faction, overlay._ekDominanceFaction = holder, nil
                        elseif recomputeFaction or faction == nil then
                            faction = self:GetDominantFaction(front)
                            overlay._ekDominanceFaction = faction
                        end
                        if faction then
                            -- Domination claire : logo timer faction (comme avant).
                            ApplyDominanceTimerLogo(overlay.logo, faction)
                            overlay.logo:SetSize(logoSize, logoSize)
                            overlay.logo:ClearAllPoints()
                            overlay.logo:SetPoint("CENTER", overlay, "CENTER", 0, 0)
                            overlay.logo:Show()
                            overlay.contestedA:Hide()
                            overlay.contestedH:Hide()
                        else
                            -- Front conteste : deux bannieres assaut BfA autour du pivot.
                            overlay.logo:Hide()

                            ApplyDominanceAssaultIcon(overlay.contestedA, "Alliance")
                            ApplyDominanceAssaultIcon(overlay.contestedH, "Horde")
                            overlay.contestedA:SetSize(halfSize, halfSize)
                            overlay.contestedA:ClearAllPoints()
                            overlay.contestedA:SetPoint("CENTER", overlay, "CENTER", -gap, 0)
                            overlay.contestedA:Show()

                            overlay.contestedH:SetSize(halfSize, halfSize)
                            overlay.contestedH:ClearAllPoints()
                            overlay.contestedH:SetPoint("CENTER", overlay, "CENTER", gap, 0)
                            overlay.contestedH:Show()
                        end
                        overlay:Show()
                    else
                        overlay:Hide()
                        HideEKDominanceVisuals(overlay)
                    end
                end
            end
        end
    end
    for frontId, overlay in pairs(ekOverlays) do
        if overlay and not ekVisibleFrontIds[frontId] then
            overlay:Hide()
            HideEKDominanceVisuals(overlay)
        end
    end
end

function Overlord.MapMarkers:HideEKDominanceLogos()
    for _, overlay in pairs(ekOverlays) do
        if overlay then
            overlay:Hide()
            HideEKDominanceVisuals(overlay)
        end
    end
end

function Overlord.MapMarkers:HideEKDominance()
    self:HideEKDominanceLogos()
    if self.HideWorldEmblems then self:HideWorldEmblems() end
    if self.HideCampaign then self:HideCampaign() end
    Overlord.MapMarkers:HideEKGoldMinePins()
    Overlord.MapMarkers:HideContinentGeneralPins()
    Overlord.MapMarkers:HideProjectedKeepPins()
end

function Overlord.MapMarkers:RefreshContinentGeneralPins()
    if Overlord.GeneralMap and Overlord.GeneralMap.RefreshContinent then
        Overlord.GeneralMap:RefreshContinent()
    end
end

function Overlord.MapMarkers:HideContinentGeneralPins()
    if Overlord.GeneralMap and Overlord.GeneralMap.HideContinent then
        Overlord.GeneralMap:HideContinent()
    end
end

-- ============ Icones mine sur la carte Eastern Kingdoms (dezoom), meme atlas que les cercles mine ============

local ekGoldRoot = nil
local ekGoldPins = {}
-- Session cache by site table (weak key, nothing written on the site data), then
-- geometry map, then projection map: no temp table or string key per pass.
local mineContinentPosCache = setmetatable({}, { __mode = "k" })

-- geomMapID: the site's geometry map when it differs from mine.mapID (outposts).
local function GetMinePositionOnContinentMap(mine, continentMapID, geomMapID)
    if not mine or not continentMapID then return nil, nil end
    geomMapID = geomMapID or mine.mapID
    local cx = mine.center and mine.center[1] or 0
    local cy = mine.center and mine.center[2] or 0
    local byGeom = mineContinentPosCache[mine]
    local byMap = byGeom and byGeom[geomMapID or 0]
    local cached = byMap and byMap[continentMapID]
    -- The centre is part of the key, as before: a moved site is projected again.
    if cached and cached[3] == cx and cached[4] == cy then
        return cached[1], cached[2]
    end
    local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, geomMapID, continentMapID)
    if ok and minX and maxX and minY and maxY and maxX > minX and maxY > minY then
        local nx = minX + (maxX - minX) * (mine.center[1] / 100)
        local ny = minY + (maxY - minY) * (mine.center[2] / 100)
        if not byGeom then
            byGeom = {}
            mineContinentPosCache[mine] = byGeom
        end
        if not byMap then
            byMap = {}
            byGeom[geomMapID or 0] = byMap
        end
        byMap[continentMapID] = { nx, ny, cx, cy }
        return nx, ny
    end
    return nil, nil
end

function Overlord.MapMarkers:EnsureEKGoldMinePins(canvas)
    local parent = GetOverlayParent()
    if not Overlord.MineDatabase or not canvas or not parent then return end
    if ekGoldRoot and ekGoldRoot:GetParent() ~= parent then
        ekGoldRoot:SetParent(parent)
    end
    if not ekGoldRoot then
        ekGoldRoot = Overlord.MapMarkers.NewFrame("Frame", parent)
        ekGoldRoot:SetAllPoints()
    end
    -- Meme strata que le calque carte (pas TOOLTIP + niveau 500 : ecrasait les logos faction)
    ekGoldRoot:SetFrameStrata(parent:GetFrameStrata())
    ekGoldRoot:SetFrameLevel((parent:GetFrameLevel() or 0) + 25)
    for _, mine in ipairs(Overlord.MineDatabase) do
        local existing = ekGoldPins[mine.id]
        -- Ancienne version texte : recreer le pin avec icone seule
        if existing and not existing.icon then
            existing:SetParent(nil)
            ekGoldPins[mine.id] = nil
        end
        if not ekGoldPins[mine.id] then
            local pin = Overlord.MapMarkers.NewFrame("Frame", ekGoldRoot)
            pin:SetFrameStrata(ekGoldRoot:GetFrameStrata())
            pin:SetFrameLevel(ekGoldRoot:GetFrameLevel() + 1)
            pin.mine = mine

            local icon = pin:CreateTexture(nil, "OVERLAY", nil, 2)
            icon:SetAllPoints()
            pcall(function()
                icon:SetAtlas("Warfronts-FieldMapIcons-Empty-Mine")
            end)
            pin.icon = icon

            pin:EnableMouse(true)
            SafeSetPassThroughButtons(pin)
            pin:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
                local tp = Overlord.UI.TooltipPalette()
                GameTooltip:AddLine(self.mine.name, tp.HL[1], tp.HL[2], tp.HL[3])
                GameTooltip:AddLine(L.MINE_TOOLTIP, tp.MUTED[1], tp.MUTED[2], tp.MUTED[3], true)
                local res = Overlord.Ressources
                if res then
                    local stock = res:GetMineStock(self.mine.id)
                    local stockMax = res:GetMineStockMax()
                    if stock < stockMax then
                        GameTooltip:AddLine(string.format(L.MINE_STOCK, stock, stockMax), tp.HL[1], tp.HL[2], tp.HL[3])
                    end
                end
                GameTooltip:Show()
            end)
            pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
            ekGoldPins[mine.id] = pin
        end
    end
end

function Overlord.MapMarkers:RefreshEKGoldMinePins()
    local canvas = GetCanvas()
    local parent = GetOverlayParent()
    if not canvas or not parent then
        self:HideEKGoldMinePins()
        return
    end
    local mapID = trackedMapID
    -- (Not under the banners of the War map: each mine is on the map of its zone.)
    if not self:IsEKMap(mapID) or self.IsStaffShown and self:IsStaffShown() then
        self:HideEKGoldMinePins()
        return
    end
    -- Carte affichee = continent courant (IsEKMap garantit coherence avec ResolveEKMapID)
    local continentMapID = trackedMapID

    self:EnsureEKGoldMinePins(canvas)

    local cw = canvas:GetWidth()
    local ch = canvas:GetHeight()
    if not cw or cw == 0 then return end

    local iconSize = GetEKContinentMapPinSize(cw)

    local anyMineShown = false
    for _, mine in ipairs(Overlord.MineDatabase) do
        local pin = ekGoldPins[mine.id]
        if pin and pin.icon then
            local nx, ny = GetMinePositionOnContinentMap(mine, continentMapID)
            if nx and ny then
                local x = nx * cw
                local yDown = ny * ch
                local ox, oy = GetOverlayPoint(canvas, parent, x, yDown)
                -- Ne pas interrompre tout le refresh si une conversion echoue un frame
                if ox and oy then
                    if PlaceMapPinCenter(pin, parent, ox, oy, iconSize) then
                        anyMineShown = true
                    end
                else
                    pin:Hide()
                end
            else
                pin:Hide()
            end
        end
    end
    if ekGoldRoot then
        if anyMineShown then
            ekGoldRoot:Show()
        else
            ekGoldRoot:Hide()
        end
    end
end

function Overlord.MapMarkers:HideEKGoldMinePins()
    if ekGoldRoot and ekGoldRoot:IsShown() then
        ekGoldRoot:Hide()
    end
    for _, pin in pairs(ekGoldPins) do
        if pin and pin:IsShown() then pin:Hide() end
    end
end

-- Icones sur la carte continent EK (mines d'or + logos domination) : meme principe que les pins

local mineOverlays = {}

-- 2.0.3: warm stone with a gold rim (MINE_WORLD_CONFIG.rimColor): yellow is for points to attack.
local MINE_OVERLAY_FILL = { 0.52, 0.45, 0.36, 0.40 }
local MINE_OVERLAY_TEXT = { 1, 0.82, 0 }

local MINE_WORLD_CONFIG

local function CreateResourceOverlay(resource, cfg)
    local canvas = GetCanvas()
    local parent = GetOverlayParent()
    if not canvas or not parent then return nil end

    local frame = Overlord.MapMarkers.NewFrame("Frame", parent)
    frame:SetFrameStrata("HIGH")
    frame.resource = resource
    frame[cfg.field] = resource

    local fill = frame:CreateTexture(nil, "ARTWORK", nil, 2)
    fill:SetTexture(CIRCLE_MASK)
    fill:SetAllPoints()
    fill:SetVertexColor(cfg.fillColor[1], cfg.fillColor[2], cfg.fillColor[3], cfg.fillColor[4])
    frame.fill = fill

    -- Same edge as the capture circles (quest objective area rim), sized with the circle.
    local rim = frame:CreateTexture(nil, "ARTWORK", nil, 3)
    rim:SetPoint("CENTER")
    rim:SetTexture(ZONE_RIM.texture)
    local rimColor = cfg.rimColor or cfg.fillColor
    StyleZoneRim(rim, rimColor[1], rimColor[2], rimColor[3], 0.5)
    frame.rim = rim

    -- Ruban Warboard (meme style que les zones de capture).
    local titleBg = frame:CreateTexture(nil, "ARTWORK", nil, 7)
    titleBg:Hide()
    frame.titleBg = titleBg

    local text = frame:CreateFontString(nil, "OVERLAY")
    text:SetFont(ZONE_TITLE_FONT, 11)
    text:SetJustifyH("CENTER")
    text:SetJustifyV("MIDDLE")
    text:SetWordWrap(false)
    text:SetNonSpaceWrap(false)
    text:SetPoint("CENTER", 0, 6)
    text:SetShadowOffset(0, 0)
    text:SetTextColor(ZONE_TITLE_PARCHMENT_R, ZONE_TITLE_PARCHMENT_G, ZONE_TITLE_PARCHMENT_B)
    frame.text = text

    local subtext = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subtext:SetPoint("TOP", text, "BOTTOM", 0, -1)
    subtext:SetShadowOffset(0, 0)
    subtext:SetTextColor(ZONE_TEXT_GOLD_R, ZONE_TEXT_GOLD_G, ZONE_TEXT_GOLD_B)
    frame.subtext = subtext

    if cfg.iconAtlas or cfg.iconAtlases then
        local iconTex = frame:CreateTexture(nil, "OVERLAY")
        iconTex:SetPoint("CENTER", 0, 0)
        iconTex:Hide()
        frame.iconTex = iconTex
    end

    frame:EnableMouse(true)
    SafeSetPassThroughButtons(frame)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        cfg.tooltip(self.resource)
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)

    frame:Hide()
    return frame
end

local function ResolveResourceIconAtlas(cfg, tex)
    if not cfg or not tex then return nil end
    if cfg._resolvedIconAtlas ~= nil then
        return cfg._resolvedIconAtlas or nil
    end
    if cfg.iconAtlases then
        for _, atlas in ipairs(cfg.iconAtlases) do
            if atlas and atlas ~= "" and pcall(tex.SetAtlas, tex, atlas) then
                cfg._resolvedIconAtlas = atlas
                return atlas
            end
        end
    elseif cfg.iconAtlas and cfg.iconAtlas ~= "" and pcall(tex.SetAtlas, tex, cfg.iconAtlas) then
        cfg._resolvedIconAtlas = cfg.iconAtlas
        return cfg.iconAtlas
    end
    cfg._resolvedIconAtlas = false
    return nil
end

local function UpdateResourceOverlayVisuals(ov, resource, diameter, cfg)
    if not ov.titleBg then
        local titleBg = ov:CreateTexture(nil, "ARTWORK", nil, 7)
        titleBg:Hide()
        ov.titleBg = titleBg
        ov._olRibbonInit = nil
        ov._olRibbonOk = nil
        ov._olRibbonKey = nil
    end
    local snappedDiameter = math.floor(diameter * 10 + 0.5) / 10
    -- Text and icon sized like a capture point's circle of the same size
    -- (GetFrontOverlayLabelDiameter, AnchorZoneIcon).
    local labelDiameter = diameter / ((Overlord.Fronts and Overlord.Fronts.CaptureRadiusScale) or 0.60)
    local iconScale = Overlord.MapMarkers.GetMapIconScale()
    local titlesEnabled = ShouldShowMapZoneTitles()
    local titleModeChanged = ov._olResourceTitlesEnabled ~= titlesEnabled
    -- (The icon's size depends on the mode: a mode change lays the circle out again.)
    local layoutChanged = ov._olResourceLayoutDiameter ~= snappedDiameter or ov._olResourceIconScale ~= iconScale
        or titleModeChanged
    if titleModeChanged then
        ov._olResourceTitlesEnabled = titlesEnabled
        ov._olRibbonKey = nil
        if titlesEnabled then
            if not ov.text:IsShown() then ov.text:Show() end
            if not ov.subtext:IsShown() then ov.subtext:Show() end
        end
    end
    if layoutChanged then
        ov._olResourceLayoutDiameter = snappedDiameter
        ov._olResourceIconScale = iconScale
        if ov.rim then ov.rim:SetSize(diameter * ZONE_RIM.scale, diameter * ZONE_RIM.scale) end
        -- Infobulle sur le centre seulement : le reste du cercle laisse le survol
        -- aux points de quete et PNJ de la carte en dessous.
        local inset = math.max(0, diameter * 0.5 - math.max(14, diameter * 0.25))
        ov:SetHitRectInsets(inset, inset, inset, inset)
        -- Half-point sizes, as the circle names (ZoneArc.FontSize): a zoom gesture rendered the
        -- mine's two texts at a new fractional size on every step (glyphs rasterised again).
        local titleSz = math.floor(math.max(7, math.min(22, diameter * 0.22)) * 2 + 0.5) / 2
        local subSz = math.floor(math.max(6, math.min(16, diameter * 0.16)) * 2 + 0.5) / 2
        local titleYOffset = math.max(10, diameter * 0.16)
        ov.text:SetFont(ZONE_TITLE_FONT, titleSz)
        ov.text:SetShadowOffset(0, 0)
        ov.text:SetTextColor(ZONE_TITLE_PARCHMENT_R, ZONE_TITLE_PARCHMENT_G, ZONE_TITLE_PARCHMENT_B)
        ov.text:ClearAllPoints()
        ov.text:SetPoint("CENTER", ov, "CENTER", 0, titleYOffset)
        ov.subtext:SetFont(Overlord.UI.ResolveLocalizedFontPath(GameFontNormalSmall, "Fonts\\FRIZQT__.TTF"), subSz, "")
        ov.subtext:SetShadowOffset(0, 0)
        ov.subtext:SetTextColor(ZONE_TEXT_GOLD_R, ZONE_TEXT_GOLD_G, ZONE_TEXT_GOLD_B)
        ov.subtext:ClearAllPoints()
        ov.subtext:SetPoint("TOP", ov.text, "BOTTOM", 0, -math.max(1, subSz * 0.08))
        if ov.iconTex then
            -- Compact map: alone in the middle, sized like a capture point's; with the
            -- names, it hangs under the ribbon and its line, and keeps to the circle.
            local iconSize = titlesEnabled and math.max(10, diameter * 0.30)
                or math.min(48 * iconScale, math.max(6, labelDiameter * 0.28 * iconScale))
            ov._olResourceIconSize = iconSize
            ov.iconTex:ClearAllPoints()
            ov.iconTex:SetPoint("TOP", ov.subtext, "BOTTOM", 0, 1)
            ov._olIconCentered = nil
            ov.iconTex:SetSize(iconSize, iconSize)
            local atlas = ResolveResourceIconAtlas(cfg, ov.iconTex)
            if atlas then
                if ov._olLastResourceIconAtlas ~= atlas then
                    pcall(ov.iconTex.SetAtlas, ov.iconTex, atlas)
                    ov._olLastResourceIconAtlas = atlas
                end
                ov.iconTex:Show()
            else
                ov.iconTex:Hide()
            end
        end
        ov._olRibbonKey = nil
    end
    if ov._olResourceName ~= resource.name then
        ov._olResourceName = resource.name
        ov.text:SetText(resource.name)
        ov._olRibbonKey = nil
    end
    if not ov.text:IsShown() then ov.text:Show() end
    cfg.updateText(ov, resource, diameter)
    local compact = ov._olArcName ~= nil and not titlesEnabled
    if compact then
        -- Without the names (compact map), the bare value curves just above the icon, at
        -- a capture point's name size: laid out on a circle of the icon's size plus one
        -- line of text; with the names, the full line stays under the ribbon.
        if ov.subtext:IsShown() then ov.subtext:Hide() end
        -- (At least the icon's size at 100 %: with smaller icons the arc would get too tight
        -- for "100 / 100" and split it around the icon.)
        local iconHalf = ov.iconTex and ov.iconTex:IsShown() and (ov._olResourceIconSize or 0) * 0.5 or 0
        iconHalf = math.max(iconHalf, math.min(24, labelDiameter * 0.14))
        local arcD = math.floor(2 * (iconHalf + ZoneArc.FontSize(labelDiameter) + 3) + 0.5)
        -- During a zoom the letters follow by scale, like the points' names; the next
        -- refresh after it settles (2 Hz on a mine map) lays them out exactly.
        if ZoneArc.settleAt then
            ZoneArc.Rescale(ov, arcD, labelDiameter, true)
        else
            ZoneArc.Layout(ov, arcD, labelDiameter, true)
        end
    else
        ZoneArc.Hide(ov)
        if not ov.subtext:IsShown() then ov.subtext:Show() end
    end
    -- The icon sits in the middle of the circle on the compact map, as the points' do.
    if ov.iconTex and ov._olIconCentered ~= compact then
        ov._olIconCentered = compact
        ov.iconTex:ClearAllPoints()
        if compact then
            ov.iconTex:SetPoint("CENTER", ov, "CENTER", 0, 0)
        else
            ov.iconTex:SetPoint("TOP", ov.subtext, "BOTTOM", 0, 1)
        end
    end
    if layoutChanged or titleModeChanged or ov._olRibbonKey == nil then
        LayoutZoneTitleRibbon(ov)
    end
end

local HideResourceOverlays

HideResourceOverlays = function(overlayTable)
    for _, ov in pairs(overlayTable) do
        if ov and ov:IsShown() then ov:Hide() end
    end
end

local function RefreshResourceOverlays(mapID, database, overlayTable, cfg)
    if not database then return end
    if trackedMapID ~= mapID then
        HideResourceOverlays(overlayTable)
        return
    end
    local canvas = GetCanvas()
    local parent = GetOverlayParent()
    if not canvas or not parent then return end

    for _, resource in ipairs(database) do
        if Overlord.Zones:ResourceMatchesMap(resource, mapID) then
            local ov = overlayTable[resource.id]
            if ov and ov:GetParent() ~= parent then
                ov:Hide()
                ov:SetParent(parent)
                ClearMapPinLayoutCache(ov)
                ov._olResourceLayoutDiameter = nil
                ov._olRibbonKey = nil
            end
            if not ov then
                ov = CreateResourceOverlay(resource, cfg)
                overlayTable[resource.id] = ov
            end
            if ov then
                ov.resource = resource
                ov[cfg.field] = resource
                local diameter = PlaceWorldMapCircleOverlay(ov, resource, canvas, parent, cfg.diameter)
                if diameter then
                    UpdateResourceOverlayVisuals(ov, resource, diameter, cfg)
                else
                    ov:Hide()
                end
            end
        else
            local ov = overlayTable[resource.id]
            if ov and ov:IsShown() then ov:Hide() end
        end
    end
end

local function UpdateMineOverlayText(ov, mine, diameter, subSz)
    local res = Overlord.Ressources
    local stock = res and res:GetMineStock(mine.id) or 100
    local stockMax = res and res:GetMineStockMax() or 100
    local key = tostring(stock) .. ":" .. tostring(stockMax)
    if ov._olResourceTextKey ~= key then
        ov._olResourceTextKey = key
        -- On the compact map, the bare reserve ("100 / 100") curves above the icon in the
        -- banners' brown (UpdateResourceOverlayVisuals); with the names shown, the full
        -- line stays under the ribbon.
        ov.subtext:SetText(string.format(L.MINE_STOCK, stock, stockMax))
        ov._olArcName = string.format("%d / %d", stock, stockMax)
        ov._olArcDark = true
    end
end

MINE_WORLD_CONFIG = {
    field = "mine",
    fillColor = MINE_OVERLAY_FILL,
    rimColor = MINE_OVERLAY_TEXT,
    textColor = MINE_OVERLAY_TEXT,
    iconAtlas = "Warfronts-FieldMapIcons-Empty-Mine",
    diameter = GetMineOverlayDiameter,
    tooltip = ShowMineResourceTooltip,
    updateText = UpdateMineOverlayText,
}

function Overlord.MapMarkers:RefreshMineOverlays(mapID)
    RefreshResourceOverlays(mapID, Overlord.MineDatabase, mineOverlays, MINE_WORLD_CONFIG)
end

function Overlord.MapMarkers:HideMineOverlays()
    HideResourceOverlays(mineOverlays)
end



-- Derniere zone de front pour laquelle on a pose un repere (secours si l'API GetUserWaypoint echoue)
local lastFrontWaypointZoneId = nil

local function ClearUserWaypointTracking()
    if C_Map and C_Map.ClearUserWaypoint then
        pcall(C_Map.ClearUserWaypoint)
    end
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, false)
    end
end

-- True si le repere utilisateur actuel correspond au centre de cette zone (meme carte + coords proches)
local function UserWaypointMatchesFrontZone(zone, expectedMapID)
    if not zone or not zone.center or not C_Map or not C_Map.GetUserWaypoint then
        return false
    end
    local ok, wp = pcall(C_Map.GetUserWaypoint)
    if not ok or not wp then
        return false
    end
    local mapID = (wp.GetUIMapID and wp:GetUIMapID()) or wp.uiMapID
    if mapID ~= expectedMapID then
        return false
    end
    local pos = (wp.GetPosition and wp:GetPosition()) or wp.position
    if not pos then
        return false
    end
    local x = pos.x
    local y = pos.y
    if (type(x) ~= "number" or type(y) ~= "number") and pos.GetXY then
        x, y = pos:GetXY()
    end
    if type(x) ~= "number" or type(y) ~= "number" then
        return false
    end
    local zx, zy = zone.center[1] / 100, zone.center[2] / 100
    -- Epsilon : meme point que UiMapPoint.CreateFromVector2D (flottants)
    local eps = 0.004
    return math.abs(x - zx) < eps and math.abs(y - zy) < eps
end

-- Repere utilisateur Blizzard sur le centre d'une zone (memes coords % que les cercles sur la carte).
-- Second clic sur la meme zone : retire le repere (comportement demande par les joueurs).
-- Carte autorisee pour un repere utilisateur (Retail peut refuser la zone 56 en jeu)
local function MapAllowsUserWaypoint(mapID)
    if not mapID then return false end
    if C_Map.CanSetUserWaypointOnMap then
        local ok, allowed = pcall(C_Map.CanSetUserWaypointOnMap, mapID)
        if ok then return allowed and true or false end
    end
    return true
end


local function ResolveFrontWaypointMapID(frontIdForMap)
    local mapID
    if frontIdForMap and Overlord.Fronts and Overlord.Fronts.GetMapID then
        mapID = Overlord.Fronts:GetMapID(frontIdForMap)
    end
    if not mapID then
        mapID = GetActiveFrontMapID()
    end
    return mapID
end


-- Repere sur le centre d'un avant-poste autonome. Les avant-postes de front
-- continuent d'utiliser la carte de leur front via SetUserWaypointForFrontZone.
-- opts (comme SetUserWaypointForFrontZone) : noToggle = un repere deja pose reste pose,
-- silent = aucun message dans le chat.
function Overlord.MapMarkers:SetUserWaypointForOutpostSite(site, opts)
    opts = opts or {}
    if not site or not site.center then return false end
    if not site.standaloneOpenWorld then
        return self:SetUserWaypointForFrontZone(site, site.frontId, opts)
    end
    local mapID = site.mapID
    if not mapID or not MapAllowsUserWaypoint(mapID) then
        if not opts.silent then Overlord:PrintNotification(L.ZONE_WAYPOINT_BLOCKED) end
        return false
    end
    if UserWaypointMatchesFrontZone(site, mapID) and C_Map.ClearUserWaypoint then
        if opts.noToggle then
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
            end
            return true
        end
        ClearUserWaypointTracking()
        return true
    end
    local nx = site.center[1] / 100
    local ny = site.center[2] / 100
    local okCreate, mapPoint = pcall(function()
        return UiMapPoint.CreateFromVector2D(mapID, CreateVector2D(nx, ny))
    end)
    if not okCreate or not mapPoint then
        if not opts.silent then Overlord:PrintNotification(L.ZONE_WAYPOINT_FAIL) end
        return false
    end
    local okSet = pcall(C_Map.SetUserWaypoint, mapPoint)
    if not okSet then
        if not opts.silent then Overlord:PrintNotification(L.ZONE_WAYPOINT_FAIL) end
        return false
    end
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    return true
end

-- A waypoint at a position of any map (percents): where a guild horn was sounded. Silent.
function Overlord.MapMarkers:SetUserWaypointAt(mapID, x, y)
    if not mapID or not x or not y or not MapAllowsUserWaypoint(mapID) then return false end
    local made, point = pcall(function()
        return UiMapPoint.CreateFromVector2D(mapID, CreateVector2D(x / 100, y / 100))
    end)
    if not made or not point or not pcall(C_Map.SetUserWaypoint, point) then return false end
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    return true
end

function Overlord.MapMarkers:UserWaypointMatchesFrontZone(zone, frontIdForMap)
    local mapID = ResolveFrontWaypointMapID(frontIdForMap)
    if not mapID then return false end
    return UserWaypointMatchesFrontZone(zone, mapID)
end

function Overlord.MapMarkers:ClearUserWaypointForFrontZone(zone, frontIdForMap)
    if not zone then return false end
    local mapID = ResolveFrontWaypointMapID(frontIdForMap)
    if mapID and UserWaypointMatchesFrontZone(zone, mapID) and C_Map and C_Map.ClearUserWaypoint then
        ClearUserWaypointTracking()
        if lastFrontWaypointZoneId == zone.id then
            lastFrontWaypointZoneId = nil
        end
        return true
    end
    return false
end

function Overlord.MapMarkers:SetUserWaypointForFrontZone(zone, frontIdForMap, opts)
    opts = opts or {}
    if not zone or not zone.center then
        return false
    end
    local mapID = ResolveFrontWaypointMapID(frontIdForMap)
    if not mapID then
        if not opts.silent then
            Overlord:PrintNotification(L.ZONE_WAYPOINT_BLOCKED)
        end
        return false
    end

    -- Uniquement si le repere correspond deja au centre de cette zone :
    -- evite d'effacer un repere pose ailleurs sur la carte du front).
    if UserWaypointMatchesFrontZone(zone, mapID) and C_Map.ClearUserWaypoint then
        if opts.noToggle then
            lastFrontWaypointZoneId = zone.id
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
            end
            return true
        end
        ClearUserWaypointTracking()
        lastFrontWaypointZoneId = nil
        return true
    end

    if not MapAllowsUserWaypoint(mapID) then
        if not opts.silent then
            Overlord:PrintNotification(L.ZONE_WAYPOINT_BLOCKED)
        end
        return false
    end
    local nx = zone.center[1] / 100
    local ny = zone.center[2] / 100
    local okCreate, mapPoint = pcall(function()
        return UiMapPoint.CreateFromVector2D(mapID, CreateVector2D(nx, ny))
    end)
    if not okCreate or not mapPoint then
        if not opts.silent then
            Overlord:PrintNotification(L.ZONE_WAYPOINT_FAIL)
        end
        return false
    end
    local okSet = pcall(C_Map.SetUserWaypoint, mapPoint)
    if not okSet then
        if not opts.silent then
            Overlord:PrintNotification(L.ZONE_WAYPOINT_FAIL)
        end
        return false
    end
    lastFrontWaypointZoneId = zone.id
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    return true
end

-- Pont vers GeneralMap.lua (évite de dépasser la limite 200 locals de ce chunk)
function Overlord.MapMarkers:WithWorldMapPinLayer(fn)
    if not Overlord.MapMarkers.InDriverPass() then CacheCanvas() end
    local canvas = GetCanvas()
    local parent = GetOverlayParent()
    if not canvas or not parent or not fn then return end
    fn(canvas, parent, ReadDisplayedMapID())
end

-- Pont placement pins (GeneralMap) : meme repere que zones / fortins.
function Overlord.MapMarkers:GetWorldMapOverlayPoint(canvas, parent, x, yDown)
    return GetOverlayPoint(canvas, parent, x, yDown)
end

function Overlord.MapMarkers:PlaceWorldMapPin(pin, parent, ox, oy, iconSize)
    return PlaceMapPinCenter(pin, parent, ox, oy, iconSize)
end

function Overlord.MapMarkers:ClearWorldMapPinLayout(pin)
    ClearMapPinLayoutCache(pin)
end

-- Inside the world map driver's pass, after its zoom commit and layout check: the canvas
-- is cached and the root was synced in this very frame, so a further sync is a no-op
-- (same readings, nothing moves the canvas or the viewport within the pass). The keep,
-- outpost, general and emblem layers then skip CacheCanvas; outside the pass (events,
-- timers) they sync as before. passAt guards against a pass that ended in an error.
function Overlord.MapMarkers.InDriverPass()
    local st = driverState
    return st.inPass == true and cachedCanvas ~= nil and cachedOverlayParent ~= nil
        and st.passAt == GetTime()
end

function Overlord.MapMarkers:GetWorldMapCanvas()
    if not Overlord.MapMarkers.InDriverPass() then CacheCanvas() end
    return GetCanvas(), GetOverlayParent()
end

function Overlord.MapMarkers:GetTrackedMapID()
    return trackedMapID
end

function Overlord.MapMarkers:ResolveResourceMinimapMapIDFor(mapID, isResourceMapID)
    return ResolveResourceMinimapMapID(mapID, isResourceMapID)
end

function Overlord.MapMarkers:GetPlayerPositionOnResourceMap(mapID)
    return GetPlayerPositionForResourceMap(mapID)
end

function Overlord.MapMarkers:CalcResourceYardsPerPctFor(tbl, mapID)
    CalcResourceYardsPerPct(tbl, mapID)
end

function Overlord.MapMarkers:HideResourceMinimapPinsTable(pins)
    HideResourceMinimapPins(pins)
end

function Overlord.MapMarkers:GetMinePositionOnContinentMap(mine, continentMapID, geomMapID)
    return GetMinePositionOnContinentMap(mine, continentMapID, geomMapID)
end

function Overlord.MapMarkers:GetEKDominanceLogoSizeFor(canvas, parent)
    return GetEKDominanceLogoSize(canvas, parent)
end

function Overlord.MapMarkers:PlaceMinimapPinCenter(pin, pinX, pinY)
    return PlaceMinimapPinCenter(pin, pinX, pinY)
end

function Overlord.MapMarkers:GetMinimapCacheState()
    -- Keep/Outpost consultent cet etat a chaque tick (60 Hz au plus). Reutiliser la meme table :
    -- les consommateurs lisent les champs immediatement et ne la conservent pas.
    local state = self._minimapCacheState
    if not state then
        state = {}
        self._minimapCacheState = state
    end
    state.mapID = mmCachedMapID
    state.halfMM = mmCachedHalfMM
    state.pxPerYard = mmCachedPxPerYard
    state.rotate = mmCachedRotate
    state.facing = mmCachedFacing
    return state
end

function Overlord.MapMarkers:GetMinimapDriverContext()
    if not Overlord.InActiveFront or not Overlord.IsInitialized then return nil end
    local mapID = GetActiveFrontMapID()
    if not mapID then return nil end
    self:CalcMinimapScale()
    if not mmYardsPerPctX or not mmYardsPerPctY then return nil end
    local px, py = GetPlayerPositionForResourceMap(mapID)
    if not px or not py then return nil end
    local rotateMM = mmCachedRotate
    local sinF, cosF
    if rotateMM then
        sinF, cosF = math.sin(-mmCachedFacing), math.cos(-mmCachedFacing)
    end
    local context = mmSharedDriverContext
    context.mapID = mapID
    context.px = px
    context.py = py
    context.yppX = mmYardsPerPctX
    context.yppY = mmYardsPerPctY
    context.pxPerYard = mmCachedPxPerYard
    context.halfMM = mmCachedHalfMM
    context.rotateMM = rotateMM
    context.sinF = sinF
    context.cosF = cosF
    return context
end

function Overlord.MapMarkers:QueuePassThroughButtons(frame)
    SafeSetPassThroughButtons(frame)
end

function Overlord.MapMarkers:UpdateMinimapGeneralPins(context, dataRefresh)
    if Overlord.GeneralMap and Overlord.GeneralMap.UpdateMinimapPins then
        Overlord.GeneralMap:UpdateMinimapPins(context, dataRefresh)
    end
end

function Overlord.MapMarkers:HideMinimapGeneralPins()
    if Overlord.GeneralMap and Overlord.GeneralMap.HideMinimapPins then
        Overlord.GeneralMap:HideMinimapPins()
    end
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["MapMarkers.lua"] = function() return { overlays = overlays, pathLines = pathLines, overlayFramePool = overlayFramePool, pathDotPool = pathDotPool, overlayVisibleZoneIds = overlayVisibleZoneIds, pathZoneById = pathZoneById, pathVisibleConnIds = pathVisibleConnIds, pathConnIdCache = pathConnIdCache, ekVisibleFrontIds = ekVisibleFrontIds, driverState = driverState, OVERLAY_REFRESH_INTERVAL = OVERLAY_REFRESH_INTERVAL, overlayRefreshAccum = overlayRefreshAccum, overlayRefreshForced = overlayRefreshForced, ZONE_TEXT_GOLD_R = ZONE_TEXT_GOLD_R, ZONE_TEXT_GOLD_G = ZONE_TEXT_GOLD_G, ZONE_TEXT_GOLD_B = ZONE_TEXT_GOLD_B, DOMINANCE_THRESHOLD = DOMINANCE_THRESHOLD, resolvedEKMapID = resolvedEKMapID, resolvedKalimdorMapID = resolvedKalimdorMapID, cachedCanvas = cachedCanvas, cachedOverlayParent = cachedOverlayParent, worldOverlayParent = worldOverlayParent, catchUpBanner = catchUpBanner, cachedPlayerOnFrontFrontId = cachedPlayerOnFrontFrontId, cachedPlayerOnFront = cachedPlayerOnFront, cachedCatchUpAt = cachedCatchUpAt, cachedCatchUpValue = cachedCatchUpValue, CATCHUP_CACHE_TTL = CATCHUP_CACHE_TTL, continentProbeMapID = continentProbeMapID, continentProbeIsEK = continentProbeIsEK, continentProbeIsKal = continentProbeIsKal, continentProbeEKValid = continentProbeEKValid, continentProbeKalValid = continentProbeKalValid, worldMapOverlaysHidden = worldMapOverlaysHidden, ZoneArc = ZoneArc, ZONE_RIBBON_ATLAS = ZONE_RIBBON_ATLAS, ZONE_TITLE_FONT = ZONE_TITLE_FONT, ZONE_TITLE_PARCHMENT_R = ZONE_TITLE_PARCHMENT_R, ZONE_TITLE_PARCHMENT_G = ZONE_TITLE_PARCHMENT_G, ZONE_TITLE_PARCHMENT_B = ZONE_TITLE_PARCHMENT_B, lastCanvasRecoverAt = lastCanvasRecoverAt, CANVAS_RECOVER_INTERVAL = CANVAS_RECOVER_INTERVAL, pendingPassThroughFrames = pendingPassThroughFrames, trackedMapID = trackedMapID, suppressFrontOverlaysUntilMapReopen = suppressFrontOverlaysUntilMapReopen, WORLD_MAP_MODES = WORLD_MAP_MODES, WORLD_MAP_MODE_TEXT = WORLD_MAP_MODE_TEXT, CIRCLE_MASK = CIRCLE_MASK, ZONE_RIM = ZONE_RIM, ZONE_STRIPES = ZONE_STRIPES } end
Overlord.MemoryParts["MapMarkers.lua#2"] = function() return { MAP_PATH_OPACITY_MIN = MAP_PATH_OPACITY_MIN, MAP_PATH_OPACITY_MAX = MAP_PATH_OPACITY_MAX, ADDON_ICON = ADDON_ICON, minimapButton = minimapButton, minimapPins = minimapPins, mmYardsPerPctX = mmYardsPerPctX, mmYardsPerPctY = mmYardsPerPctY, mmScaleCalculatedFor = mmScaleCalculatedFor, mmScaleCalculatedMapID = mmScaleCalculatedMapID, mmFrame = mmFrame, MM_POS_INTERVAL = MM_POS_INTERVAL, MM_DATA_INTERVAL = MM_DATA_INTERVAL, mmPosAcc = mmPosAcc, mmDataAcc = mmDataAcc, mmMineMapActive = mmMineMapActive, mmIconsHidden = mmIconsHidden, mmCachedMapID = mmCachedMapID, mmCachedPX = mmCachedPX, mmCachedPY = mmCachedPY, mmCachedFacing = mmCachedFacing, mmCachedRotate = mmCachedRotate, mmCachedHalfMM = mmCachedHalfMM, mmCachedPxPerYard = mmCachedPxPerYard, mmSharedDriverContext = mmSharedDriverContext, minimapMinePins = minimapMinePins, mineYardsPerPct = mineYardsPerPct, MINE_MINIMAP_FILL = MINE_MINIMAP_FILL, MINE_MINIMAP_BORDER = MINE_MINIMAP_BORDER, MINE_MINIMAP_CONFIG = MINE_MINIMAP_CONFIG, EK_CONTINENT_MAP_PIN_MIN = EK_CONTINENT_MAP_PIN_MIN, EK_CONTINENT_MAP_PIN_MAX = EK_CONTINENT_MAP_PIN_MAX, EK_CONTINENT_MAP_PIN_FRAC = EK_CONTINENT_MAP_PIN_FRAC, DOMINANCE_ALLIANCE_ATLAS = DOMINANCE_ALLIANCE_ATLAS, DOMINANCE_HORDE_ATLAS = DOMINANCE_HORDE_ATLAS, DOMINANCE_ALLIANCE_TEXTURE = DOMINANCE_ALLIANCE_TEXTURE, DOMINANCE_HORDE_TEXTURE = DOMINANCE_HORDE_TEXTURE, DOMINANCE_ATLAS_NATIVE_SIZE = DOMINANCE_ATLAS_NATIVE_SIZE, EK_DOMINANCE_LOGO_BASE = EK_DOMINANCE_LOGO_BASE, EK_DOMINANCE_GAP_BASE = EK_DOMINANCE_GAP_BASE, dominanceAtlasNativeSizeResolved = dominanceAtlasNativeSizeResolved, ekOverlays = ekOverlays, EK_FRONT_LOGO_OFFSETS = EK_FRONT_LOGO_OFFSETS, EK_REFERENCE_ZONES = EK_REFERENCE_ZONES, KALIMDOR_REFERENCE_ZONES = KALIMDOR_REFERENCE_ZONES, ekRetryAt = ekRetryAt, kalimdorRetryAt = kalimdorRetryAt, frontContinentPosCache = frontContinentPosCache, ekDominanceFramePool = ekDominanceFramePool, ekGoldRoot = ekGoldRoot, ekGoldPins = ekGoldPins } end
Overlord.MemoryParts["MapMarkers.lua#3"] = function() return { mineContinentPosCache = mineContinentPosCache, mineOverlays = mineOverlays, MINE_OVERLAY_FILL = MINE_OVERLAY_FILL, MINE_OVERLAY_TEXT = MINE_OVERLAY_TEXT, MINE_WORLD_CONFIG = MINE_WORLD_CONFIG, HideResourceOverlays = HideResourceOverlays, lastFrontWaypointZoneId = lastFrontWaypointZoneId } end
