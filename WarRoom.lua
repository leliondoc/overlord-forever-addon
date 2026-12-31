-- WarRoom.lua: the War Room (2.8.1). What to do now: enemy captures under way (threats), quiet
-- fronts to attack and allied captures to finish (openings), this week's front victories.
-- City leaders (2.9.0): the eight of them, the guilds ranked by leaders slain, the last to fall.
-- Watched sites: their capture alerts reach the player anywhere. The guild's week (the captures
-- that pass the guild above, guild against guild, busy hours, holdings and top members) is built
-- here and shown in the guild window since 2.9.2 (GuildHallUI.lua, its "This week" tab).
--   * No network: read from the map, the front activity, the ranking and the signed site ledger.
--   * Frames made once, no OnUpdate, a 2 s ticker only while shown, hidden in instances.
Overlord = Overlord or {}
local WR = Overlord.WarRoom or {}
Overlord.WarRoom = WR

WR.REFRESH_SEC = 2
WR.ARENA_SITE_KEY = "gurubashi_arena"
WR.ARENA_MAP_ID = 1434
WR.MEMBERS_TTL = 30
-- Front activity covers the last 5 minutes: a front is called quiet only after that long online.
WR.QUIET_SEC = 300
WR.NOW_ROWS = 6
WR._loadAt = GetTime and GetTime() or 0

local IS_FR = (GetLocale and GetLocale() == "frFR") or false
local FALLBACK = {
    WR_TITLE              = { "War Room", "Salle de Guerre" },
    WR_TAB_WARROOM        = { "War Room", "Salle de Guerre" },
    WR_TAB_MYGUILD        = { "My Guild", "Ma Guilde" },
    WR_UNCLAIMED          = { "Unclaimed", "Neutre" },
    WR_FEATURED           = { "Featured Front (+1 Platinum/HK)", "Front du jour (+1 Platine/VH)" },
    WR_WATCH_ON           = { "Watching alerts for %s.", "Surveillance activée pour %s." },
    WR_WATCH_OFF          = { "Stopped watching alerts for %s.", "Surveillance désactivée pour %s." },
    WR_WATCHED_COUNT      = { "Watched: %d", "Surveillés : %d" },
    WR_ARENA_NAME         = { "Gurubashi Arena", "Arène de Gurubashi" },
    WR_NO_GUILD           = { "Join a guild to see its objectives, holdings, members and rivals.", "Rejoignez une guilde pour voir ses objectifs, ses sites, ses membres et ses rivaux." },
    WR_RANK_FIRST         = { "#1 this week!", "#1 cette semaine !" },
    WR_RANK_UNRANKED      = { "Unranked", "Non classée" },
    WR_GAP_KILLS          = { "+%s HK to pass %s (#%d)", "+%s VH pour dépasser %s (#%d)" },
    WR_HOLDINGS_HEADER    = { "Guild Holdings", "Sites détenus" },
    WR_NO_HOLDINGS        = { "No keep, outpost or arena held right now.", "Aucun fort, avant-poste ou arène détenu actuellement." },
    WR_TOP_MEMBERS_HEADER = { "Top Weekly Contributors", "Top Contributeurs (semaine)" },
    WR_NO_MEMBERS         = { "No weekly member activity synced yet.", "Aucune activité hebdomadaire synchronisée." },
    WR_HK_SHORT           = { "HK", "VH" },
    WR_WATCH_UNKNOWN      = { "Unknown site \"%s\". Sites: %s", "Site inconnu « %s ». Sites : %s" },
    WR_ERR_INSTANCE       = { "Not available in instances and battlegrounds.", "Indisponible en instance et champ de bataille." },
    WR_BUTTON_LABEL       = { "War Room", "Salle de Guerre" },
    WR_BUTTON_TIP         = { "Open the War Room: threats, openings, this week's victories and your guild (/ov war).", "Ouvrir la Salle de Guerre : menaces, occasions, victoires de la semaine et votre guilde (/ov war)." },
    WR_ARENA_WATCH_ALERT  = { "[Watched] %s (%s) took the Gurubashi Arena!", "[Surveillé] %s (%s) a pris l'Arène de Gurubashi !" },
    WR_THREATS            = { "Threats", "Menaces" },
    WR_CHANCES            = { "Openings", "Occasions" },
    WR_NO_THREATS         = { "No enemy capture under way.", "Aucune capture ennemie en cours." },
    WR_NO_CHANCES         = { "No quiet front to attack right now.", "Aucun front calme à attaquer pour l'instant." },
    WR_CHANCES_WAIT       = { "Quiet fronts show after your first 5 minutes online.", "Les fronts calmes s'affichent après vos 5 premières minutes en jeu." },
    WR_TO_FINISH          = { "to finish %d%%", "à finir %d %%" },
    WR_CHANCE_COUNT       = { "Points %d · Sites %d", "Points %d · Sites %d" },
    WR_TIP_FRONT          = { "Front: %s", "Front : %s" },
    WR_TIP_ATTACKER       = { "Attacker: %s", "Attaquant : %s" },
    WR_TIP_HOLDER         = { "Holder: %s", "Détenteur : %s" },
    WR_TIP_PROGRESS       = { "Capture: %d%%", "Capture : %d %%" },
    WR_TIP_POINTS         = { "Points you can attack: %d", "Points attaquables : %d" },
    WR_TIP_SITES          = { "Keeps and outposts not held by your faction: %d", "Forts et avant-postes non tenus par votre faction : %d" },
    WR_TIP_QUIET          = { "No fighting on this front in the last 5 minutes.", "Aucun combat sur ce front depuis 5 minutes." },
    WR_CLICK_FRONT        = { "Click: show this front in the panel and on the map. Right-click: PvP Groups.", "Clic : afficher ce front dans le panneau et sur la carte. Clic droit : Groupes JcJ." },
    WR_CLICK_SITE         = { "Click: set a waypoint on this site. Right-click: PvP Groups.", "Clic : poser un repère sur ce site. Clic droit : Groupes JcJ." },
    WR_VICTORY_HEADER     = { "This week's victories", "Victoires de la semaine" },
    WR_ASSAULT_LEFT       = { "Points before the assault: %s - %s", "Points avant l'assaut : %s - %s" },
    WR_ASSAULT_OPEN       = { "%s can assault %s", "%s peut assaillir %s" },
    WR_ASSAULT_LIVE       = { "%s assaults %s (%d%%)", "%s assaille %s (%d %%)" },
    WR_CAPITAL_HELD       = { "%s holds %s", "%s tient %s" },
    WR_WINS               = { "Wins: %s - %s", "Victoires : %s - %s" },
    WR_NEXT_WIN           = { "next in %s", "prochaine dans %s" },
    WR_FIGHTING           = { "%d HK (5 min)", "%d VH (5 min)" },
    WR_VICTORY_TIP        = { "A front is won by holding every other point, then taking the enemy capital. Wins on one front are 6 hours apart at least.", "Un front se gagne en tenant tous les autres points, puis en prenant la capitale ennemie. Deux victoires sur un même front sont espacées d'au moins 6 heures." },
    WR_RANKS_SUMMARY      = { "HK #%s · Rating #%s (%s pts)", "VH #%s · Cote #%s (%s pts)" },
    WR_KILLS_LINE         = { "Total: %s HK", "Total : %s VH" },
    WR_OBJ_PASS           = { "To pass %s (#%d): keep x%d, outpost x%d or point x%d", "Pour dépasser %s (#%d) : fort x%d, avant-poste x%d ou point x%d" },
    WR_OBJ_THREAT         = { "%s (#%d) passes you with: keep x%d, outpost x%d or point x%d", "%s (#%d) vous dépasse avec : fort x%d, avant-poste x%d ou point x%d" },
    WR_OBJ_TOP            = { "First in the guild rating this week!", "Première de la cote de guilde cette semaine !" },
    WR_VS_HEADER          = { "Guild against guild (this week)", "Guilde contre guilde (semaine)" },
    WR_VS_TOOK            = { "Taken", "Pris" },
    WR_VS_LOST            = { "Lost", "Perdus" },
    WR_NO_VS              = { "No site changed hands between your guild and another this week.", "Aucun site n'a changé de main entre votre guilde et une autre cette semaine." },
    WR_HOURS_HEADER       = { "Busy hours (sites taken this week, your time)", "Heures fortes (sites pris cette semaine, votre heure)" },
    WR_HOURS_TIP          = { "%d:00: %d taken, %d from your guild", "%d h : %d prises, %d à votre guilde" },
    WR_NO_HOURS           = { "No keep or outpost taken this week yet.", "Aucun fort ni avant-poste pris cette semaine pour l'instant." },
    WR_WATCH_MENU         = { "Watched sites: capture alerts anywhere", "Sites surveillés : alertes de capture partout" },
    WR_WATCH_TIP          = { "Click: choose the sites you watch. Their capture alerts reach you wherever you are.", "Clic : choisir les sites surveillés. Leurs alertes de capture vous parviennent où que vous soyez." },
}
local function T(key)
    local L = Overlord.L
    if L and L[key] then return L[key] end
    local pair = FALLBACK[key]
    if not pair then return key end
    return IS_FR and pair[2] or pair[1]
end
WR.T = T

-- (The ranking's colours: LeaderboardUI's palette and sides.)
local GOLD = { 0.973, 0.718, 0 }
local ALLY = { 0.427, 0.702, 0.949 }
local HORDE = { 1.00, 0.40, 0.27 }
local ORANGE = { 1.00, 0.58, 0.15 }
local MUTED = { 0.62, 0.62, 0.62 }
local WHITE = { 0.925, 0.937, 0.969 }

local function Num(v)
    v = math.floor(tonumber(v) or 0)
    return BreakUpLargeNumbers and BreakUpLargeNumbers(v) or tostring(v)
end

local function InInstance()
    if Overlord.InstanceSuspended then return true end
    if IsInInstance then
        local ok, inside = pcall(IsInInstance)
        if ok and inside then return true end
    end
    return false
end

local function OwnGuildName()
    if Overlord.Outpost and Overlord.Outpost.GetLocalPlayerGuild then
        local g = Overlord.Outpost:GetLocalPlayerGuild()
        if type(g) == "string" and g ~= "" then return g end
    end
    if IsInGuild and IsInGuild() and GetGuildInfo then
        local ok, g = pcall(GetGuildInfo, "player")
        if ok and type(g) == "string" and g ~= "" then return g end
    end
    return ""
end

-- (Keeps and outposts alike: both carry their displayNameKey.)
local function OutpostName(op, site, siteKey)
    if op and op.GetDisplayName and site then return op:GetDisplayName(site) end
    return siteKey
end

-- The tenant the rest of the addon shows: during an assault, the guild that still holds it.
local function SiteTenant(op, st, siteKey)
    if not (op and op.GetOutpostDisplayTenant and st) then return "", nil end
    local guild, faction = op:GetOutpostDisplayTenant(st, siteKey)
    return guild or "", faction
end

-- ============================================================
-- Site Watchlist (#9): O(1) lookup, persisted in OverlordDB.watchedSites
-- ============================================================

local function EnsureWatchTable(create)
    if not OverlordDB then return nil end
    if type(OverlordDB.watchedSites) ~= "table" then
        if not create then return nil end
        OverlordDB.watchedSites = {}
    end
    return OverlordDB.watchedSites
end

function WR:IsSiteWatched(siteKey)
    if type(siteKey) ~= "string" or siteKey == "" then return false end
    local tbl = EnsureWatchTable(false)
    return tbl ~= nil and tbl[siteKey] == true
end

function WR:SetSiteWatched(siteKey, watched)
    if type(siteKey) ~= "string" or siteKey == "" then return false end
    local tbl = EnsureWatchTable(true)
    if not tbl then return false end
    if watched then
        tbl[siteKey] = true
    else
        tbl[siteKey] = nil
    end
    return tbl[siteKey] == true
end

function WR:IsKnownSite(siteKey)
    if type(siteKey) ~= "string" or siteKey == "" then return false end
    if siteKey == self.ARENA_SITE_KEY then return true end
    return type(Overlord.OutpostSites) == "table" and Overlord.OutpostSites[siteKey] ~= nil
end

-- A site typed by the player: its key, or its shown name (case and accents as shown).
function WR:ResolveSiteKey(text)
    if type(text) ~= "string" or text == "" then return nil end
    local lower = text:lower()
    if lower == "arena" or lower == "gurubashi" or lower == self.ARENA_SITE_KEY then return self.ARENA_SITE_KEY end
    if self:IsKnownSite(lower) then return lower end
    for key in pairs(Overlord.OutpostSites or {}) do
        local name = self:GetSiteDisplayName(key)
        if type(name) == "string" and name:lower() == lower then return key end
    end
    if T("WR_ARENA_NAME"):lower() == lower then return self.ARENA_SITE_KEY end
    return nil
end

function WR:KnownSiteKeys()
    local keys = {}
    for key in pairs(Overlord.OutpostSites or {}) do keys[#keys + 1] = key end
    table.sort(keys)
    keys[#keys + 1] = self.ARENA_SITE_KEY
    return keys
end

function WR:GetSiteDisplayName(siteKey)
    if siteKey == self.ARENA_SITE_KEY then return T("WR_ARENA_NAME") end
    local op = Overlord.Outpost
    local site = op and op.GetSite and op:GetSite(siteKey)
    if site then return OutpostName(op, site, siteKey) end
    return siteKey
end

function WR:ToggleWatchSite(siteKey, silent)
    if not self:IsKnownSite(siteKey) then return false end
    local nextState = not self:IsSiteWatched(siteKey)
    self:SetSiteWatched(siteKey, nextState)
    if not silent and Overlord.PrintNotification then
        local label = self:GetSiteDisplayName(siteKey)
        local fmt = nextState and T("WR_WATCH_ON") or T("WR_WATCH_OFF")
        Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. string.format(fmt, tostring(label)))
    end
    if self.frame and self.frame:IsShown() then self:RefreshUI() end
    return nextState
end

function WR:GetWatchedCount()
    local tbl = EnsureWatchTable(false)
    if not tbl then return 0 end
    local n = 0
    for k, v in pairs(tbl) do
        if v == true and self:IsKnownSite(k) then n = n + 1 else tbl[k] = nil end
    end
    return n
end

-- ============================================================
-- Data builders (local reads only, testable without frames)
-- ============================================================

local function FrontLabel(fid)
    local frontsMod, zonesMod = Overlord.Fronts, Overlord.Zones
    return (frontsMod and frontsMod.GetFeaturedFrontDisplayName and frontsMod:GetFeaturedFrontDisplayName(fid))
        or (zonesMod and zonesMod.GetFrontMapDisplayName and zonesMod:GetFrontMapDisplayName(fid))
        or fid
end

-- During a capture the zone's owner is the attacker; the side it is taken from is the defender.
local function ZoneDefender(zone)
    local zones = Overlord.Zones
    if zones and zones.GetInterruptedCaptureRevertOwner then
        return zones:GetInterruptedCaptureRevertOwner(zone)
    end
    return zone.previousOwner
end

-- The side a point counts for: its defender while it is being taken.
local function ZoneHolder(zone)
    if zone.status == "in_progress" then return ZoneDefender(zone) end
    return zone.owner
end

-- Progress of a capture in percent (what the map shows), and the seconds left: nil while it is
-- contested (it goes backwards then), not confirmed since login or about to end. The progress of a
-- capture seen from afar stands still between two words: the time left runs on from the last one.
local function Progress(capture, elapsed, req, unsure)
    elapsed = tonumber(elapsed) or 0
    local reached, at = elapsed, tonumber(capture.updatedAt) or 0
    if at > 0 and not capture.holdAuthorityLocal then
        local age = (Overlord.ServerNow and Overlord.ServerNow() or time()) - at
        reached = math.max(elapsed, (tonumber(capture.holdTimeElapsed) or 0) + math.max(0, age))
    end
    local left = math.floor(req - reached)
    return math.max(0, math.min(100, math.floor(elapsed / req * 100))),
        not unsure and not capture.isContested and left > 0 and left or nil
end

local function ZonePct(zone)
    local req = tonumber(zone.holdTimeRequired) or 0
    if req <= 0 then return 0 end
    local zones = Overlord.Zones
    local elapsed = zones and zones.GetObserverHoldTimeElapsed and zones:GetObserverHoldTimeElapsed(zone)
        or tonumber(zone.holdTimeElapsed) or 0
    -- (Its last word went back, or stood still: contested, though the word itself does not say so.)
    local lease = zone._remoteCaptureLease
    return Progress(zone, elapsed, req, zone._restoredInProgress or lease ~= nil and lease.rising == false)
end

-- Seconds since the last word of an assault seen from afar. While it lasts, one comes every two
-- minutes; its end reaches few players when the channel is closed. SILENT_SEC: no time told any more
-- (it ran down to a capture nobody was making). GONE_SEC: no longer a threat.
local SITE_SILENT_SEC, SITE_GONE_SEC = 180, 300
local function SiteSilence(st)
    local at = tonumber(st.updatedAt) or 0
    if at <= 0 or st.holdAuthorityLocal then return 0 end
    return (Overlord.ServerNow and Overlord.ServerNow() or time()) - at
end

local function SitePct(op, st, site)
    local req = tonumber(st.holdTimeRequired) or 0
    if req <= 0 and op and op.GetDefaultHoldTimeRequired then
        req = tonumber(op:GetDefaultHoldTimeRequired(st, site)) or 0
    end
    if req <= 0 then return 0 end
    -- (The progress the map shows: an observer's view advances between two updates.)
    local elapsed = op and op.GetObserverHoldTimeElapsed and op:GetObserverHoldTimeElapsed(st, site)
        or tonumber(st.holdTimeElapsed) or 0
    return Progress(st, elapsed, req, SiteSilence(st) > SITE_SILENT_SEC)
end

-- Front activity (the last 5 minutes), by front. (Read once per refresh: both blocks use it.)
local activityMemo = { at = -1, rows = nil }
local function ActivityByFront()
    local now = GetTime and GetTime() or 0
    if activityMemo.rows and activityMemo.at == now then return activityMemo.rows end
    local out = {}
    activityMemo.at, activityMemo.rows = now, out
    local fa = Overlord.FrontActivity
    if fa and fa.GetActivityRows then
        local ok, rows = pcall(fa.GetActivityRows, fa)
        if ok and type(rows) == "table" then
            for _, row in ipairs(rows) do
                if row.frontId and not row.world then out[row.frontId] = row end
            end
        end
    end
    return out
end

-- Threats: enemy captures under way, the player's guild sites first, then the faction's own
-- capitals, sites and points, then neutral grabs; the furthest along first.
-- Openings: allied captures to finish, then the quiet fronts (no fighting for 5 minutes) with
-- points the faction can attack (the map's own rule) or keeps and outposts it does not hold.
-- threatsOnly: the first list alone (the War Room's row of the Tools flap, every few seconds).
function WR:BuildNow(threatsOnly)
    local pf = Overlord.PlayerFaction
    local ownKey = OwnGuildName():lower()
    local out = { threats = {}, chances = {}, waiting = false }
    local frontsMod, zonesMod, op = Overlord.Fronts, Overlord.Zones, Overlord.Outpost
    local order = frontsMod and frontsMod.Order or {}
    local act = threatsOnly and {} or ActivityByFront()
    local openSites = {}
    for key, site in pairs(Overlord.OutpostSites or {}) do
        local st = op and op.GetState and op:GetState(key)
        if type(st) == "table" then
            local live = op.IsOutpostCaptureLive and op:IsOutpostCaptureLive(st, site)
                and SiteSilence(st) <= SITE_GONE_SEC or false
            if live then
                local row = {
                    kind = "site", siteKey = key, site = site, frontId = site.frontId,
                    frontLabel = site.frontId and FrontLabel(site.frontId) or nil,
                    name = OutpostName(op, site, key),
                    attacker = st.ownerGuild, attackerFaction = st.ownerFaction,
                    holder = st.previousOwnerGuild, holderFaction = st.previousOwnerFaction,
                    isKeep = site.isFortress == true,
                }
                row.pct, row.left = SitePct(op, st, site)
                if pf and st.ownerFaction == pf then
                    row.ally = true
                    out.chances[#out.chances + 1] = row
                elseif st.ownerFaction then
                    if type(row.holder) == "string" and row.holder ~= "" and row.holder:lower() == ownKey then
                        row.prio, row.ours = 0, true
                    elseif row.holderFaction == pf then
                        row.prio = 2
                    else
                        row.prio = 4
                    end
                    out.threats[#out.threats + 1] = row
                end
            elseif site.frontId and not threatsOnly then
                local _, faction = SiteTenant(op, st, key)
                if faction ~= pf then openSites[site.frontId] = (openSites[site.frontId] or 0) + 1 end
            end
        end
    end
    out.waiting = ((GetTime and GetTime() or 0) - (self._loadAt or 0)) < self.QUIET_SEC
    for _, fid in ipairs(order) do
        local front = frontsMod:GetFront(fid)
        if front then
            local label = FrontLabel(fid)
            local unconfirmed, attackable = false, 0
            for _, z in ipairs(front.zones or {}) do
                if z._loginSyncUnconfirmed then unconfirmed = true end
                -- (A hold on a point its owner already holds is a defence, not a capture.)
                if z.status == "in_progress" and z.owner and ZoneDefender(z) ~= z.owner then
                    local row = {
                        kind = "zone", zone = z, frontId = fid, frontLabel = label,
                        name = z.name or z.id,
                        attackerFaction = z.owner, holderFaction = ZoneDefender(z),
                        isCapital = zonesMod and zonesMod.GetBaseZoneFixedOwner
                            and zonesMod:GetBaseZoneFixedOwner(z.id) ~= nil or false,
                    }
                    row.pct, row.left = ZonePct(z)
                    if z.owner == pf then
                        row.ally = true
                        out.chances[#out.chances + 1] = row
                    else
                        row.prio = (row.holderFaction == pf) and (row.isCapital and 1 or 3) or 5
                        out.threats[#out.threats + 1] = row
                    end
                elseif not threatsOnly and zonesMod and zonesMod.IsZoneAttackable and zonesMod:IsZoneAttackable(z) then
                    attackable = attackable + 1
                end
            end
            local a = act[fid]
            local sites = openSites[fid] or 0
            if not out.waiting and not unconfirmed and not (a and a.active) and attackable + sites > 0 then
                out.chances[#out.chances + 1] = {
                    kind = "front", frontId = fid, name = label, points = attackable, sites = sites,
                }
            end
        end
    end
    table.sort(out.threats, function(a, b)
        if a.prio ~= b.prio then return a.prio < b.prio end
        if a.pct ~= b.pct then return a.pct > b.pct end
        return tostring(a.name) < tostring(b.name)
    end)
    table.sort(out.chances, function(a, b)
        local fa, fb = a.kind == "front", b.kind == "front"
        if fa ~= fb then return fb end
        if fa then
            local na, nb = a.points + a.sites, b.points + b.sites
            if na ~= nb then return na > nb end
        elseif a.pct ~= b.pct then
            return a.pct > b.pct
        end
        return tostring(a.name) < tostring(b.name)
    end)
    return out
end

-- The enemy captures of what is ours (guild, capitals, keeps, outposts, points; not the neutral
-- grabs), and the seconds before the first of them ends (nil: no time to tell).
function WR:AgainstUs()
    local list, first = {}, nil
    for _, row in ipairs(self:BuildNow(true).threats) do
        if row.prio <= 3 then
            list[#list + 1] = row
            if row.left and (not first or row.left < first) then first = row.left end
        end
    end
    return list, first
end

function WR.Clock(seconds)
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function VictoryCounts()
    local byFront = {}
    if Overlord.GetDominationVictoryList then
        local ok, list = pcall(Overlord.GetDominationVictoryList, Overlord)
        if ok and type(list) == "table" then
            for _, ev in ipairs(list) do
                if type(ev) == "table" and ev.frontId and (ev.faction == "Alliance" or ev.faction == "Horde") then
                    local c = byFront[ev.frontId] or { Alliance = 0, Horde = 0 }
                    c[ev.faction] = c[ev.faction] + 1
                    byFront[ev.frontId] = c
                end
            end
        end
    end
    return byFront
end

-- One row per front: points held by each side (a point under capture counts for its defender),
-- points each side still needs before it may assault the enemy capital, capital assaults and
-- capitals held by the other side, this week's wins and when the next one is allowed (6 h).
function WR:BuildVictoryRows()
    local frontsMod, zonesMod = Overlord.Fronts, Overlord.Zones
    local order = frontsMod and frontsMod.Order or {}
    local featuredId = frontsMod and frontsMod.GetFeaturedFrontId and frontsMod:GetFeaturedFrontId() or nil
    local act = ActivityByFront()
    local wins = VictoryCounts()
    local now = (Overlord.ServerNow and Overlord.ServerNow()) or (time and time()) or 0
    local out = {}
    for _, fid in ipairs(order) do
        local front = frontsMod:GetFront(fid)
        if front then
            local held = { Alliance = 0, Horde = 0 }
            local total = 0
            for _, z in ipairs(front.zones or {}) do
                total = total + 1
                local h = ZoneHolder(z)
                if h == "Alliance" or h == "Horde" then held[h] = held[h] + 1 end
            end
            local row = {
                frontId = fid, front = front, label = FrontLabel(fid), featured = fid == featuredId,
                total = total, alliance = held.Alliance, horde = held.Horde,
                wins = wins[fid] or { Alliance = 0, Horde = 0 },
                activity = act[fid], missing = {},
            }
            local tag = frontsMod.GetClosedTag and frontsMod:GetClosedTag(fid) or ""
            if tag ~= "" then row.closedTag = tag end
            for _, side in ipairs({ "Alliance", "Horde" }) do
                local capId = frontsMod.GetEnemyCapitalId and frontsMod:GetEnemyCapitalId(side, fid)
                local missing = 0
                for _, z in ipairs(front.zones or {}) do
                    if z.id ~= capId and ZoneHolder(z) ~= side then missing = missing + 1 end
                end
                row.missing[side] = missing
                local cap = capId and frontsMod.GetZone and frontsMod:GetZone(capId, fid)
                if type(cap) == "table" then
                    local capName = cap.name or capId
                    if cap.status == "in_progress" and cap.owner == side then
                        row.assault = { faction = side, capital = capName, pct = ZonePct(cap) }
                    elseif ZoneHolder(cap) == side then
                        row.fallen = { faction = side, capital = capName }
                    elseif missing == 0 and not (frontsMod.IsFrontClosed and frontsMod:IsFrontClosed(fid)) then
                        row.open = { faction = side, capital = capName }
                    end
                end
            end
            if not row.closedTag and zonesMod and zonesMod.IsFrontVictoryAllowed then
                local ok, allowed, from = pcall(zonesMod.IsFrontVictoryAllowed, zonesMod, fid, now)
                from = tonumber(from)
                if ok and allowed == false and from and from > now then row.nextWinIn = from - now end
            end
            out[#out + 1] = row
        end
    end
    return out
end

-- The captures that make up a rating gap: keeps (200), outposts (150) or front points (100).
function WR:CapturesForGap(gap)
    local pts = Overlord.Leaderboard and Overlord.Leaderboard.GUILD_RATING_POINTS
        or { zone = 100, outpost = 150, keep = 200 }
    gap = math.min(1e9, math.max(1, tonumber(gap) or 1))
    return math.ceil(gap / pts.keep), math.ceil(gap / pts.outpost), math.ceil(gap / pts.zone)
end

-- Row of our guild in a sorted guild table. The last index found is checked first (one
-- comparison per refresh); the table is scanned again only when our guild moved.
local guildRowHint = {}
local function FindGuildRow(list, ownKey, slot)
    local hint = guildRowHint[slot]
    if hint and hint.key == ownKey then
        if hint.i == 0 then
            -- Not ranked at the last scan: same table, same length, still not there.
            if hint.list == list and hint.n == #list then return nil end
        else
            -- (The same row, or a few ranks away: one move up or down costs a few comparisons.)
            for step = 0, 6 do
                local i = hint.i + ((step % 2 == 0) and (step / 2) or -((step + 1) / 2))
                local r = list[i]
                if r and type(r.guild) == "string" and r.guild:lower() == ownKey then
                    hint.i = i
                    return i
                end
            end
        end
    end
    for i = 1, #list do
        local r = list[i]
        if r and type(r.guild) == "string" and r.guild:lower() == ownKey then
            guildRowHint[slot] = { key = ownKey, i = i }
            return i
        end
    end
    guildRowHint[slot] = { key = ownKey, i = 0, list = list, n = #list }
    return nil
end

-- Guild against guild this week: sites (keeps, outposts, the arena) taken from or by each
-- other guild. Keeps and outposts come from the signed ledger (other faction only, the rule
-- of those sites), the arena from its own fold (any guild).
local versusMemo = {}
local function BuildVersus(ownKey, stats)
    -- (The ledger stats and the arena fold are rebuilt, never changed in place: same tables,
    -- same answer. The walk of every rivalry of the week then runs once per rebuild.)
    local ar0 = Overlord.Arena
    local fold0 = ar0 and ar0.Fold and ar0:Fold() or nil
    if versusMemo.list and versusMemo.key == ownKey and versusMemo.stats == stats and versusMemo.fold == fold0 then
        return versusMemo.list
    end
    local byKey, list = {}, {}
    versusMemo.key, versusMemo.stats, versusMemo.fold, versusMemo.list = ownKey, stats, fold0, list
    local function entry(guild, faction)
        local key = guild:lower()
        local e = byKey[key]
        if not e then
            e = { guild = guild, faction = faction, took = 0, lost = 0 }
            byKey[key] = e
            list[#list + 1] = e
        end
        return e
    end
    for _, r in ipairs(stats and stats.rivalries or {}) do
        if type(r.taker) == "string" and type(r.victim) == "string" then
            local tk, vk = r.taker:lower(), r.victim:lower()
            if tk == ownKey and vk ~= ownKey then
                local e = entry(r.victim, r.victimFaction)
                e.took = e.took + (tonumber(r.count) or 0)
            elseif vk == ownKey and tk ~= ownKey then
                local e = entry(r.taker, r.takerFaction)
                e.lost = e.lost + (tonumber(r.count) or 0)
            end
        end
    end
    for _, t in ipairs(fold0 and fold0.recent or {}) do
        if type(t.guild) == "string" and type(t.previous) == "string" then
            local gk, pk = t.guild:lower(), t.previous:lower()
            if gk == ownKey and pk ~= ownKey then
                local e = entry(t.previous, t.previousFaction)
                e.took = e.took + 1
            elseif pk == ownKey and gk ~= ownKey then
                local e = entry(t.guild, t.faction)
                e.lost = e.lost + 1
            end
        end
    end
    table.sort(list, function(a, b)
        local na, nb = a.took + a.lost, b.took + b.lost
        if na ~= nb then return na > nb end
        return a.guild < b.guild
    end)
    return list
end

-- light: only the ranks (and guild against guild when wantVs), for the guild window's banner,
-- painted far more often than the This week tab.
function WR:BuildMyGuildSnapshot(light, wantVs)
    local guild = OwnGuildName()
    local snap = {
        guild = guild,
        guildKey = guild:lower(),
        faction = Overlord.PlayerFaction,
        killsRank = nil, killsTotal = 0, killsGap = nil, killsAboveGuild = nil,
        ratingRank = nil, ratingTotal = 0, ratingGap = nil, ratingAboveGuild = nil,
        ratingBelowGuild = nil, ratingBelowGap = nil,
        holdings = {},
        members = {},
        vs = {},
        hours = nil, lossHours = nil,
    }
    if guild == "" then return snap end
    local ownKey = snap.guildKey

    -- 1. Ranks, and the gaps to the guild above (kills, rating) and from the guild below (rating).
    local lb = Overlord.Leaderboard
    local cache = lb and (lb._displayCache or (Overlord._deferredModuleInitDone and lb.EnsureDisplayCache and lb:EnsureDisplayCache())) or nil
    if type(cache) == "table" then
        local gKills = cache.sortedGuilds or {}
        -- (The saved preview holds the first 500 guilds only: no count, a missing row is unknown.)
        snap.guildCount = not cache.fromSavedCache and #gKills or nil
        local i = FindGuildRow(gKills, ownKey, "kills")
        if i then
            snap.killsRank = i
            snap.killsTotal = tonumber(gKills[i].kills) or 0
            if i > 1 and gKills[i - 1] then
                snap.killsAboveGuild = gKills[i - 1].guild
                snap.killsGap = math.max(1, (tonumber(gKills[i - 1].kills) or 0) - snap.killsTotal + 1)
            end
        end
        local gRating = cache.sortedGuildRating or {}
        i = FindGuildRow(gRating, ownKey, "rating")
        if i then
            snap.ratingRank = i
            snap.ratingTotal = tonumber(gRating[i].points) or 0
            if i > 1 and gRating[i - 1] then
                snap.ratingAboveGuild = gRating[i - 1].guild
                snap.ratingGap = math.max(1, (tonumber(gRating[i - 1].points) or 0) - snap.ratingTotal + 1)
            end
            local below = gRating[i + 1]
            if below and type(below.guild) == "string" then
                snap.ratingBelowGuild = below.guild
                snap.ratingBelowGap = math.max(1, snap.ratingTotal - (tonumber(below.points) or 0) + 1)
            end
        end
    end

    if light and not wantVs then return snap end

    -- 2. Holdings (keeps, outposts, the Gurubashi Arena).
    local op = Overlord.Outpost
    local sites = Overlord.OutpostSites or {}
    local siteKeys = {}
    for k in pairs(sites) do siteKeys[#siteKeys + 1] = k end
    table.sort(siteKeys)
    for _, k in ipairs(siteKeys) do
        local site = sites[k]
        local st = op and op.GetState and op:GetState(k)
        local tenant = SiteTenant(op, st, k)
        if tenant ~= "" and tenant:lower() == ownKey then
            snap.holdings[#snap.holdings + 1] = {
                siteKey = k, site = site, name = OutpostName(op, site, k),
                kind = site.isFortress and "keep" or "outpost",
                live = op.IsOutpostCaptureLive and op:IsOutpostCaptureLive(st, site) or false,
            }
        end
    end
    local ar = Overlord.Arena
    local arHolder = ar and ar.Fold and ar:Fold().holder or nil
    if arHolder and type(arHolder.guild) == "string" and arHolder.guild:lower() == ownKey then
        snap.holdings[#snap.holdings + 1] = {
            siteKey = self.ARENA_SITE_KEY, kind = "arena", name = T("WR_ARENA_NAME"), live = false,
        }
    end

    -- 3. Members this week (the local ranking): the first 40, the wheel reaches them all.
    local members = not light and self:CachedGuildMembers(lb, guild) or nil
    if type(members) == "table" and #members > 0 then
        local totalHK = snap.killsTotal
        if totalHK <= 0 then
            for i = 1, #members do totalHK = totalHK + (tonumber(members[i].kills) or 0) end
        end
        for i = 1, math.min(40, #members) do
            local m = members[i]
            local info = lb.playerInfo and lb.playerInfo[m.name]
            local kills = tonumber(m.kills) or 0
            snap.members[#snap.members + 1] = {
                name = m.name, kills = kills, class = info and info.class or nil,
                share = totalHK > 0 and math.floor(kills / totalHK * 100 + 0.5) or 0,
            }
        end
    elseif not light and lb and lb.GetGuildMembersSummary then
        local sum = lb:GetGuildMembersSummary(guild)
        if sum and type(sum.names) == "table" then
            local totalHK = math.max(1, snap.killsTotal)
            for i = 1, math.min(40, #sum.names) do
                local n = sum.names[i]
                local k = tonumber(sum.kills and sum.kills[i]) or 0
                local info = lb.playerInfo and lb.playerInfo[n]
                snap.members[#snap.members + 1] = {
                    name = n, kills = k, class = info and info.class or nil,
                    share = math.floor(k / totalHK * 100 + 0.5),
                }
            end
        end
    end

    -- 4. Guild against guild and busy hours: the ledger's weekly stats (built in slices
    -- elsewhere, read here as they are), plus the arena.
    local stats = lb and lb.PeekOutpostWeeklyStats and lb:PeekOutpostWeeklyStats() or nil
    snap.vs = BuildVersus(ownKey, stats)
    if stats then
        snap.hours = stats.hours
        snap.lossHours = stats.lossHours and stats.lossHours[ownKey] or nil
    end
    return snap
end

function WR:CachedGuildMembers(lb, guild)
    if not (lb and lb.GetGuildMembers) then return nil end
    local c = self._membersCache
    local now = GetTime and GetTime() or 0
    -- (Every 30 s at most, even when the ranking rebuilds more often: one walk of up to
    -- 10,000 kill rows each time.)
    if c and c.guild == guild then
        if now - c.at < self.MEMBERS_TTL or (InCombatLockdown and InCombatLockdown()) then return c.list end
    end
    local list = lb:GetGuildMembers(guild)
    -- (Nil while the ranking indexes rebuild: the tooltip's top 10 then, and no cache.)
    if list then self._membersCache = { guild = guild, at = now, list = list } end
    return list
end

-- ============================================================
-- Actions: switch front / open map / set site waypoint / open Group Finder
-- ============================================================

-- The world map cannot open in combat (Blizzard blocks it and says so): nothing then.
-- Through the client (event WORLD_MAP_OPEN): Blizzard's own code sets the map. The global
-- OpenWorldMap would write WorldMapFrame.mapID from here, and every later opening in combat
-- would be blocked in our name (PerformEmote) until a /reload.
local function OpenMapOutsideCombat(mapID)
    if not mapID or not C_Map or not C_Map.OpenWorldMap then return false end
    if InCombatLockdown and InCombatLockdown() then return false end
    return pcall(C_Map.OpenWorldMap, mapID)
end

function WR:FocusFront(frontId)
    local frontsMod = Overlord.Fronts
    local front = frontsMod and frontsMod:GetFront(frontId)
    if not front then return end
    -- The same steps as the panel's own front picker.
    if Overlord.UI and Overlord.UI.PickPanelFront then Overlord.UI:PickPanelFront(frontId) end
    if Overlord.Sync and Overlord.Sync.RequestConsultFrontSync then
        pcall(Overlord.Sync.RequestConsultFrontSync, Overlord.Sync, frontId)
    end
    if Overlord.CheckActiveFrontZone then pcall(Overlord.CheckActiveFrontZone, Overlord) end
    local UI = Overlord.UI
    if UI then
        if UI.ApplyPanelLayout then pcall(UI.ApplyPanelLayout, UI) end
        if UI.ForceZoneListRefresh then pcall(UI.ForceZoneListRefresh, UI) end
        if UI.Refresh then pcall(UI.Refresh, UI) end
    end
    OpenMapOutsideCombat(front.preferredMapID)
end

-- A row of the recent activity (Popups.lua): a front as in the "Now" table, "#mapID" for a zone
-- outside the fronts.
function WR:OpenActivity(key, mouseBtn)
    if type(key) ~= "string" then return end
    local mapID = tonumber(key:match("^#(%d+)$"))
    if not mapID then
        self:ActivateNowRow({ kind = "front", frontId = key }, mouseBtn)
        -- (The panel moved to that front; the map could not follow.)
        if mouseBtn ~= "RightButton" and InCombatLockdown and InCombatLockdown() then
            Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. (Overlord.L.MAP_IN_COMBAT or ""))
        end
    elseif mouseBtn ~= "RightButton" then
        if InCombatLockdown and InCombatLockdown() then
            Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. (Overlord.L.MAP_IN_COMBAT or ""))
        else
            OpenMapOutsideCombat(mapID)
        end
    end
end

function WR:FocusSite(row)
    if not row then return end
    if row.kind == "arena" then
        local spot = Overlord.Arena and Overlord.Arena.MAP_SITE
        local mapID = spot and spot.mapID or self.ARENA_MAP_ID
        local center = spot and spot.center
        if center and C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
            pcall(function()
                C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(mapID, center[1] / 100, center[2] / 100))
                if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
                end
            end)
        end
        OpenMapOutsideCombat(mapID)
        return
    end
    local site = row.site or (Overlord.Outpost and Overlord.Outpost.GetSite and Overlord.Outpost:GetSite(row.siteKey))
    if not site then return end
    local mm = Overlord.MapMarkers
    if mm and mm.SetUserWaypointForOutpostSite then
        -- (noToggle: a second click keeps the waypoint, as the tooltip says.)
        pcall(mm.SetUserWaypointForOutpostSite, mm, site, { noToggle = true })
    end
    local front = site.frontId and Overlord.Fronts and Overlord.Fronts:GetFront(site.frontId)
    OpenMapOutsideCombat(site.mapID or (front and front.preferredMapID))
end

-- ============================================================
-- Window (Lazy Creation, Blizzard/Overlord Native Atlases, Zero OnUpdate)
-- ============================================================

-- (2.9.0: drawn like the ranking, tables of the same make; one row per front.)
local FRAME_W, FRAME_H, PAD = 752, 664, 26
local PANE_W = FRAME_W - 2 * PAD
local FRONT_ART_ASPECT = 244 / 104

local ICON_KEEP    = "Interface\\Icons\\Achievement_BG_winAB"
local ICON_ARENA   = "Interface\\Icons\\Achievement_Arena_2v2_7"
local ICON_OUTPOST = "Interface\\Icons\\INV_Banner_03"
local ICON_SIEGE   = "Interface\\GossipFrame\\BattleMasterGossipIcon"
local ICON_ALLY    = "Interface\\Timer\\Alliance-Logo"
local ICON_HORDE   = "Interface\\Timer\\Horde-Logo"

local cachedClothFile = false
local function ResolveClothFile()
    if cachedClothFile ~= false then return cachedClothFile end
    cachedClothFile = nil
    if C_Texture and C_Texture.GetAtlasInfo then
        local ok, info = pcall(C_Texture.GetAtlasInfo, "AllianceScenario-TitleBG")
        if ok and type(info) == "table" then
            cachedClothFile = info.file or info.filename or nil
        end
    end
    return cachedClothFile
end

local function FactionRGB(faction)
    if faction == "Alliance" then return ALLY[1], ALLY[2], ALLY[3] end
    if faction == "Horde" then return HORDE[1], HORDE[2], HORDE[3] end
    return MUTED[1], MUTED[2], MUTED[3]
end

local function FactionLogo(faction)
    if faction == "Alliance" then return ICON_ALLY end
    if faction == "Horde" then return ICON_HORDE end
    return nil
end

local function ApplyStarTexture(tex)
    if not tex then return end
    if tex.SetAtlas and C_Texture and C_Texture.GetAtlasInfo then
        local okInfo, info = pcall(C_Texture.GetAtlasInfo, "PetJournal-FavoritesIcon")
        if okInfo and info then
            local okSet = pcall(tex.SetAtlas, tex, "PetJournal-FavoritesIcon", false)
            if okSet then return end
        end
    end
    tex:SetTexture("Interface\\COMMON\\ReputationStar")
    tex:SetTexCoord(0, 0.5, 0, 0.5)
end

local function ApplyFrontThumb(tex, frontId)
    if not tex then return end
    local spec = Overlord.Fronts and Overlord.Fronts.GetFrontActivityIcon
        and Overlord.Fronts:GetFrontActivityIcon(frontId)
    if not spec or not spec.path then
        tex:SetTexture("Interface\\Icons\\INV_Misc_Map02")
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        return
    end
    local tc = spec.texCoord
    if tc and #tc >= 4 then
        local u1, u2, v1, v2 = tc[1], tc[2], tc[3], tc[4]
        local uSpan = u2 - u1
        local uSpanSq = uSpan / FRONT_ART_ASPECT
        if uSpanSq < uSpan then
            local uMid = (u1 + u2) / 2
            u1, u2 = uMid - uSpanSq / 2, uMid + uSpanSq / 2
        end
        tex:SetTexCoord(u1, u2, v1, v2)
    else
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    tex:SetTexture(spec.path)
end

-- Couronne Trading Post Horde vs Alliance (meme atlas que le panneau principal, etiree sans
-- deformer le lion, le medaillon W ni la banniere Horde sur toute la largeur de la fenetre).
local function BuildPerksCrown(f)
    if not (C_Texture and C_Texture.GetAtlasInfo) then return end
    local ok, info = pcall(C_Texture.GetAtlasInfo, "perks-theme-hordevsalliance-tp-topbig")
    if not ok or type(info) ~= "table" then return end
    local file = info.file or info.filename
    local w, h = tonumber(info.width), tonumber(info.height)
    local l, r = tonumber(info.leftTexCoord), tonumber(info.rightTexCoord)
    local t, b = tonumber(info.topTexCoord), tonumber(info.bottomTexCoord)
    if not (file and w and h and l and r and t and b) or w <= 0 or h <= 0 then return end
    local s = 0.668
    local unit = w / 527
    local above = 50 * (h / 108) * s
    local holder = CreateFrame("Frame", nil, f)
    holder:SetAllPoints(f)
    holder:EnableMouse(false)
    if holder.SetFrameLevel and f.GetFrameLevel then
        holder:SetFrameLevel(f:GetFrameLevel() + 5)
    end
    local function piece(fromCol, toCol, rows)
        local tex = holder:CreateTexture(nil, "OVERLAY", nil, 6)
        tex:SetTexture(file)
        local bottom, height = b, h * s
        if rows then
            bottom = t + (b - t) * rows / 108
            height = rows * (h / 108) * s
        end
        tex:SetTexCoord(l + (r - l) * fromCol / 527, l + (r - l) * toCol / 527, t, bottom)
        tex:SetHeight(height)
        return tex
    end
    -- Cote Alliance (gauche) : lion -> barre doree etiree -> demi-medaillon gauche
    local allyCap = piece(0, 92)
    allyCap:SetWidth(92 * unit * s)
    allyCap:SetPoint("TOPLEFT", f, "TOPLEFT", -6, above)
    local allyCenter = piece(102, 264)
    allyCenter:SetWidth(162 * unit * s)
    allyCenter:SetPoint("TOPRIGHT", f, "TOP", 0, above)
    local allyBar = piece(96, 98)
    allyBar:SetPoint("TOPLEFT", allyCap, "TOPRIGHT")
    allyBar:SetPoint("BOTTOMRIGHT", allyCenter, "BOTTOMLEFT")
    -- Cote Horde (droite) : demi-medaillon droit -> barre rouge etiree -> banniere Horde
    local hordeCenter = piece(264, 344)
    hordeCenter:SetWidth(80 * unit * s)
    hordeCenter:SetPoint("TOPLEFT", f, "TOP", 0, above)
    local hordeCap = piece(350, 527)
    hordeCap:SetWidth(177 * unit * s)
    hordeCap:SetPoint("TOPRIGHT", f, "TOPRIGHT", 6, above)
    local hordeBar = piece(346, 348)
    hordeBar:SetPoint("TOPLEFT", hordeCenter, "TOPRIGHT")
    hordeBar:SetPoint("BOTTOMRIGHT", hordeCap, "BOTTOMLEFT")
end

local function CreateInsetCard(parent, w, h)
    local UI = Overlord.UI
    if UI and UI.CreateWC3SubPanel then
        return UI.CreateWC3SubPanel(parent, w, h, {
            panelBg = { 0.06, 0.055, 0.05, 0.88 },
            borderColor = { 0.62, 0.48, 0.22 },
            borderAlpha = 0.72,
        })
    end
    local card = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    card:SetSize(w, h)
    card:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    card:SetBackdropColor(0.06, 0.055, 0.05, 0.88)
    card:SetBackdropBorderColor(0.62, 0.48, 0.22, 0.72)
    return card
end

local function StyleTabBtn(btn, active)
    local UI = Overlord.UI
    if UI and UI.SetWC3ButtonActive and btn._isWC3Tab then
        UI.SetWC3ButtonActive(btn, active and true or false)
        return
    end
    if active then
        btn:SetBackdropColor(0.48, 0.08, 0.08, 0.96)
        btn:SetBackdropBorderColor(0.95, 0.28, 0.22, 1.0)
        btn.label:SetTextColor(1, 1, 1)
    else
        btn:SetBackdropColor(0.10, 0.09, 0.09, 0.88)
        btn:SetBackdropBorderColor(0.65, 0.50, 0.20, 0.65)
        btn.label:SetTextColor(0.85, 0.68, 0.20)
    end
end

local function MakeTabBtn(parent, w, h, text, icon, onClick)
    local UI = Overlord.UI
    if UI and UI.CreateWC3Button then
        local b = UI.CreateWC3Button(parent, w, h, text, onClick, icon)
        b._isWC3Tab = true
        return b
    end
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(w, h)
    b:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    local lbl = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("CENTER")
    lbl:SetText(text)
    b.label = lbl
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

-- Barre de tir a la corde (tissu tisse BfA AllianceScenario-TitleBG) :
-- chaque cote est decoupe en 2 textures (embleme a ratio 1:1 strict + tissu uni
-- sans embleme) pour que le lion et le blason Horde ne soient JAMAIS ecrases ni etires,
-- quel que soit le score (1-9, 4-6 ou 10-0).
local CLOTH_V_TOP = 291 / 512
local CLOTH_V_BOT = 360 / 512
local CLOTH_H_PX  = 69
local CLOTH_EMB_PX = 90

local function CreateClothTugBar(parent, w, h)
    local bar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    bar:SetSize(w, h)
    bar:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 8,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    bar:SetBackdropColor(0.06, 0.06, 0.08, 0.90)
    bar:SetBackdropBorderColor(0.62, 0.48, 0.20, 0.78)

    local bg = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
    bg:SetPoint("TOPLEFT", 2, -2)
    bg:SetPoint("BOTTOMRIGHT", -2, 2)
    bg:SetColorTexture(0.08, 0.08, 0.10, 0.75)

    local allyEmb = bar:CreateTexture(nil, "ARTWORK", nil, 0)
    allyEmb:SetPoint("TOPLEFT", 2, -2)
    allyEmb:SetPoint("BOTTOMLEFT", 2, 2)

    local hordeEmb = bar:CreateTexture(nil, "ARTWORK", nil, 0)
    hordeEmb:SetPoint("TOPRIGHT", -2, -2)
    hordeEmb:SetPoint("BOTTOMRIGHT", -2, 2)

    local cloth = ResolveClothFile()
    if cloth then
        allyEmb:SetTexture(cloth)
        allyEmb:SetVertexColor(1, 1, 1, 1)
        local allyPlain = bar:CreateTexture(nil, "ARTWORK", nil, 0)
        allyPlain:SetPoint("TOPLEFT", allyEmb, "TOPRIGHT", 0, 0)
        allyPlain:SetPoint("BOTTOMLEFT", allyEmb, "BOTTOMRIGHT", 0, 0)
        allyPlain:SetTexture(cloth)
        allyPlain:SetTexCoord(150 / 512, 15 / 512, CLOTH_V_TOP, CLOTH_V_BOT)
        allyPlain:SetVertexColor(1, 1, 1, 1)

        local liftEmb = bar:CreateTexture(nil, "ARTWORK", nil, 1)
        liftEmb:SetPoint("TOPLEFT", allyEmb, "TOPLEFT")
        liftEmb:SetPoint("BOTTOMRIGHT", allyEmb, "BOTTOMRIGHT")
        liftEmb:SetTexture(cloth)
        liftEmb:SetBlendMode("ADD")
        liftEmb:SetVertexColor(1, 1, 1, 0.24)

        local liftPlain = bar:CreateTexture(nil, "ARTWORK", nil, 1)
        liftPlain:SetPoint("TOPLEFT", allyPlain, "TOPLEFT")
        liftPlain:SetPoint("BOTTOMRIGHT", allyPlain, "BOTTOMRIGHT")
        liftPlain:SetTexture(cloth)
        liftPlain:SetTexCoord(150 / 512, 15 / 512, CLOTH_V_TOP, CLOTH_V_BOT)
        liftPlain:SetBlendMode("ADD")
        liftPlain:SetVertexColor(1, 1, 1, 0.24)

        hordeEmb:SetTexture(cloth)
        hordeEmb:SetVertexColor(1, 1, 1, 1)
        local hordePlain = bar:CreateTexture(nil, "ARTWORK", nil, 0)
        hordePlain:SetPoint("TOPRIGHT", hordeEmb, "TOPLEFT", 0, 0)
        hordePlain:SetPoint("BOTTOMRIGHT", hordeEmb, "BOTTOMLEFT", 0, 0)
        hordePlain:SetTexture(cloth)
        hordePlain:SetTexCoord(260 / 512, 395 / 512, CLOTH_V_TOP, CLOTH_V_BOT)
        hordePlain:SetVertexColor(1, 1, 1, 1)

        bar.allyPlain = allyPlain
        bar.allyLiftEmb = liftEmb
        bar.allyLiftPlain = liftPlain
        bar.hordePlain = hordePlain
        bar._cloth = true
    else
        allyEmb:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
        allyEmb:SetVertexColor(0.20, 0.48, 0.88, 0.92)
        hordeEmb:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
        hordeEmb:SetVertexColor(0.78, 0.18, 0.18, 0.92)
    end

    -- Ligne d'affrontement doree a la jonction Alliance / Horde
    local split = bar:CreateTexture(nil, "OVERLAY", nil, 2)
    split:SetSize(2, math.max(1, h - 4))
    split:SetColorTexture(1.0, 0.88, 0.45, 0.88)
    split:Hide()
    bar.split = split

    local txt = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    txt:SetPoint("CENTER", bar, "CENTER", 0, 0)
    txt:SetTextColor(0.98, 0.94, 0.84)
    if txt.SetShadowOffset then txt:SetShadowOffset(1, -1) end
    if txt.SetShadowColor then txt:SetShadowColor(0, 0, 0, 0.95) end

    bar.allyEmb = allyEmb
    bar.hordeEmb = hordeEmb
    bar.txt = txt
    bar._innerW = math.max(1, w - 4)
    bar._innerH = math.max(1, h - 4)
    return bar
end

local function PaintClothTugBar(bar, allyPts, hordePts, totalPts)
    local tot = math.max(1, totalPts or 0)
    local innerW = bar._innerW
    local aW = math.floor(innerW * (allyPts or 0) / tot + 0.5)
    local hW = math.floor(innerW * (hordePts or 0) / tot + 0.5)
    if aW + hW > innerW then
        hW = math.max(0, innerW - aW)
    end
    if bar._cloth then
        local scale = bar._innerH / CLOTH_H_PX
        local maxEmbW = CLOTH_EMB_PX * scale

        -- Alliance (gauche) : embleme 1:1 puis tissu uni
        if aW >= 1 then
            local eW = math.min(aW, maxEmbW)
            local visCols = eW / scale
            local u2 = (240 - visCols) / 512
            bar.allyEmb:SetTexCoord(240 / 512, u2, CLOTH_V_TOP, CLOTH_V_BOT)
            bar.allyEmb:SetWidth(eW)
            bar.allyEmb:Show()
            bar.allyLiftEmb:SetTexCoord(240 / 512, u2, CLOTH_V_TOP, CLOTH_V_BOT)
            bar.allyLiftEmb:Show()
            local pW = aW - eW
            if pW >= 0.5 then
                bar.allyPlain:SetWidth(pW)
                bar.allyPlain:Show()
                bar.allyLiftPlain:Show()
            else
                bar.allyPlain:Hide()
                bar.allyLiftPlain:Hide()
            end
        else
            bar.allyEmb:Hide()
            bar.allyPlain:Hide()
            bar.allyLiftEmb:Hide()
            bar.allyLiftPlain:Hide()
        end

        -- Horde (droite) : embleme 1:1 puis tissu uni
        if hW >= 1 then
            local eW = math.min(hW, maxEmbW)
            local visCols = eW / scale
            local u1 = (485 - visCols) / 512
            bar.hordeEmb:SetTexCoord(u1, 485 / 512, CLOTH_V_TOP, CLOTH_V_BOT)
            bar.hordeEmb:SetWidth(eW)
            bar.hordeEmb:Show()
            local pW = hW - eW
            if pW >= 0.5 then
                bar.hordePlain:SetWidth(pW)
                bar.hordePlain:Show()
            else
                bar.hordePlain:Hide()
            end
        else
            bar.hordeEmb:Hide()
            bar.hordePlain:Hide()
        end
    else
        if aW >= 1 then bar.allyEmb:SetWidth(aW); bar.allyEmb:Show() else bar.allyEmb:Hide() end
        if hW >= 1 then bar.hordeEmb:SetWidth(hW); bar.hordeEmb:Show() else bar.hordeEmb:Hide() end
    end
    if aW >= 2 and hW >= 2 and (aW + hW >= innerW - 2) then
        bar.split:ClearAllPoints()
        bar.split:SetPoint("LEFT", bar, "LEFT", 2 + aW - 1, 0)
        bar.split:Show()
    else
        bar.split:Hide()
    end
    bar.txt:SetText(string.format("%d - %d", allyPts or 0, hordePts or 0))
end

-- ============================================================
-- Window blocks (each made once; painted by the 2 s ticker while shown)
-- ============================================================

local VIC_ROW_H = 26
local TITLE_H = 32 -- above a table's band: its title and the air around it
local GREEN = { 0.40, 1.00, 0.40 }
local SOFT = { 0.95, 0.88, 0.70 }

local function RowHighlight(row)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\BUTTONS\\UI-Panel-Button-Highlight")
    hl:SetTexCoord(0, 0.625, 0, 0.6875)
    hl:SetBlendMode("ADD")
    hl:SetAlpha(0.18)
end

local function HideTip()
    if GameTooltip then GameTooltip:Hide() end
end

local function Hex(c)
    return string.format("|cFF%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
        math.floor(c[3] * 255 + 0.5))
end

local function FactionName(faction)
    if faction == "Alliance" then return FACTION_ALLIANCE or "Alliance" end
    if faction == "Horde" then return FACTION_HORDE or "Horde" end
    return T("WR_UNCLAIMED")
end

local function SideColor(faction)
    return faction == "Alliance" and ALLY or (faction == "Horde" and HORDE or MUTED)
end

local function FactionText(faction, text)
    return Hex(SideColor(faction)) .. tostring(text) .. "|r"
end

local function SideNumbers(a, h)
    return FactionText("Alliance", tostring(a or 0)), FactionText("Horde", tostring(h or 0))
end

local function FormatWait(sec)
    sec = math.max(0, math.floor(tonumber(sec) or 0))
    return string.format("%dh%02d", math.floor(sec / 3600), math.floor((sec % 3600) / 60))
end

local function SetCell(fs, text, color)
    fs:SetText(text)
    fs:SetTextColor(color[1], color[2], color[3])
end

-- A table of the window, drawn with the ranking's own pieces (LeaderboardUI.Kit): the title, the
-- band of the column heads, the rows. The rows are made once and the wheel moves the list under
-- them, so every line can be read however many there are.
-- o: x, y (top left), w, rows, rowH, h (panel height when it must line up with another), title,
-- empty, columns { x, w, text, justify, font }, icon { x, size }, click(item, button),
-- tip(owner, item), fill(row, item, place).
local Table = {}
Table.__index = Table

function Table.New(parent, o)
    local K = Overlord.LeaderboardUI.Kit
    local P = K.Palette()
    local self = setmetatable({ rows = {}, items = {}, offset = 0, rowH = o.rowH or 24, fill = o.fill }, Table)
    local band = K.SubPanel(parent, o.w, K.HEADER_H, P, { header = true })
    band:SetPoint("TOPLEFT", parent, "TOPLEFT", o.x, o.y - TITLE_H)
    self.title = Overlord.LeaderboardUI.AddTableTitle(band, o.title, P)
    for _, col in ipairs(o.columns) do
        if col.text then
            local fs = band:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            fs:SetPoint("LEFT", band, "LEFT", col.x, 0)
            fs:SetWidth(col.w)
            fs:SetJustifyH(col.justify or "LEFT")
            fs:SetWordWrap(false)
            fs:SetText(col.text)
            K.HeaderColor(fs, P)
        end
    end
    local panel = K.SubPanel(parent, o.w, o.h or (o.rows * self.rowH + 8), P)
    panel:SetPoint("TOPLEFT", band, "BOTTOMLEFT", 0, -4)
    self.panel = panel
    for i = 1, o.rows do
        local row = CreateFrame("Button", nil, panel)
        row:SetSize(o.w - 8, self.rowH)
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -4 - (i - 1) * self.rowH)
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.glow = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.glow:SetAllPoints()
        row.glow:Hide()
        if o.icon then
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(o.icon.size, o.icon.size)
            row.icon:SetPoint("LEFT", row, "LEFT", o.icon.x - 4, 0)
        end
        row.cells = {}
        for c, col in ipairs(o.columns) do
            local fs = row:CreateFontString(nil, "OVERLAY", col.font or "GameFontNormal")
            fs:SetPoint("LEFT", row, "LEFT", col.x - 4, 0)
            fs:SetSize(col.w, self.rowH)
            fs:SetJustifyH(col.justify or "LEFT")
            fs:SetWordWrap(false)
            row.cells[c] = fs
        end
        if o.click then
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            row:SetScript("OnClick", function(btn, mouseBtn) if btn.item then o.click(btn.item, mouseBtn) end end)
        end
        if o.tip then
            row:SetScript("OnEnter", function(btn) if btn.item then o.tip(btn, btn.item) end end)
            row:SetScript("OnLeave", HideTip)
        end
        if o.click or o.tip then RowHighlight(row) else row:EnableMouse(false) end
        row:Hide()
        self.rows[i] = row
    end
    self.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    self.empty:SetPoint("CENTER", panel, "CENTER", 0, 0)
    self.empty:SetWidth(o.w - 32)
    self.empty:SetText(o.empty or "")
    self.up, self.down = K.Indicators(panel, panel)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta)
        local before = self.offset
        self.offset = before - delta * 2
        self:Paint(self.items)
        if self.offset ~= before then HideTip() end
    end)
    return self
end

function Table:Paint(items)
    local P = Overlord.LeaderboardUI.Kit.Palette()
    self.items = items
    local last = math.max(0, #items - #self.rows)
    self.offset = math.max(0, math.min(self.offset, last))
    for i, row in ipairs(self.rows) do
        local place = self.offset + i
        local item = items[place]
        row.item = item
        row:SetShown(item ~= nil)
        if item then
            -- (The stripe follows the line, not the frame: it moves with the wheel.)
            local c = place % 2 == 0 and P.rowEven or P.rowOdd
            row.bg:SetColorTexture(c[1], c[2], c[3], c[4])
            self.fill(row, item, place)
        end
    end
    self.empty:SetShown(#items == 0)
    self.up:SetShown(self.offset > 0)
    self.down:SetShown(self.offset < last)
end

-- A title that explains its table when pointed at.
local function TitleTip(list, title, body)
    local strip = list.title
    strip:EnableMouse(true)
    strip:SetScript("OnEnter", function(owner)
        if not GameTooltip then return end
        GameTooltip:SetOwner(owner, "ANCHOR_TOP")
        GameTooltip:AddLine(title, 1, 0.82, 0)
        GameTooltip:AddLine(body, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    strip:SetScript("OnLeave", HideTip)
end

local function IsOwnGuild(guild, faction)
    local own = OwnGuildName()
    return own ~= "" and faction == Overlord.PlayerFaction and guild:lower() == own:lower()
end

local function NewPane(f, top)
    local pane = CreateFrame("Frame", nil, f)
    pane:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -top)
    pane:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, PAD)
    pane:Hide()
    return pane
end

-- ---------- The War Room tab ----------
local HALF_W = math.floor((PANE_W - 12) / 2)

local function FillNow(row, d)
    local icon = row.icon
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if d.kind == "site" then
        icon:SetTexture(d.isKeep and ICON_KEEP or ICON_OUTPOST)
    elseif d.kind == "front" then
        ApplyFrontThumb(icon, d.frontId)
    else
        icon:SetTexture(FactionLogo(d.attackerFaction))
        icon:SetTexCoord(0, 1, 0, 1)
    end
    local label = tostring(d.name)
    if d.kind ~= "front" and d.frontLabel then
        label = label .. "  " .. Hex(MUTED) .. tostring(d.frontLabel) .. "|r"
    end
    SetCell(row.cells[1], label, (d.ours or d.prio == 1) and ORANGE or WHITE)
    if d.kind == "front" then
        SetCell(row.cells[2], string.format(T("WR_CHANCE_COUNT"), d.points, d.sites), GREEN)
    elseif d.ally then
        SetCell(row.cells[2], string.format(T("WR_TO_FINISH"), d.pct or 0), GREEN)
    else
        SetCell(row.cells[2], string.format("%d%%", d.pct or 0) .. (d.left and "  " .. WR.Clock(d.left) or ""), ORANGE)
    end
end

local function NowTable(pane, x, title)
    return Table.New(pane, {
        x = x, y = 0, w = HALF_W, rows = WR.NOW_ROWS, title = title, icon = { x = 10, size = 18 },
        columns = {
            { x = 34, w = HALF_W - 34 - 142, text = T("WR_COL_PLACE"), font = "GameFontHighlight" },
            { x = HALF_W - 138, w = 114, text = T("WR_COL_STATE"), justify = "RIGHT" },
        },
        fill = FillNow,
        click = function(d, button) WR:ActivateNowRow(d, button) end,
        tip = function(owner, d) WR:ShowNowTooltip(owner, d) end,
    })
end

local function FrontIsFighting(d)
    return d.activity and d.activity.active and (tonumber(d.activity.kills) or 0) > 0 or false
end

local function FillVictory(row, d)
    if not row.bar then
        -- Points held by each side: the woven Alliance and Horde cloth.
        row.bar = CreateClothTugBar(row, 150, 17)
        row.bar:SetPoint("LEFT", row, "LEFT", 200, 0)
        row.star = row:CreateTexture(nil, "OVERLAY")
        row.star:SetSize(13, 13)
        row.star:SetPoint("CENTER", row.icon, "TOPLEFT", 1, -1)
        ApplyStarTexture(row.star)
        row.swords = row:CreateTexture(nil, "ARTWORK")
        row.swords:SetSize(16, 16)
        row.swords:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        row.swords:SetTexture(ICON_SIEGE)
    end
    ApplyFrontThumb(row.icon, d.frontId)
    row.star:SetShown(d.featured == true)
    SetCell(row.cells[1], d.label, d.featured and SOFT or d.closedTag and MUTED or WHITE)
    PaintClothTugBar(row.bar, d.alliance, d.horde, d.total)
    SetCell(row.cells[2], string.format("%s - %s", SideNumbers(d.wins.Alliance, d.wins.Horde)), WHITE)
    local state = row.cells[3]
    local side = d.assault or d.fallen or d.open
    if d.assault then
        SetCell(state, string.format(T("WR_ASSAULT_LIVE"), FactionText(side.faction, FactionName(side.faction)),
            side.capital, side.pct or 0), ORANGE)
    elseif side then
        SetCell(state, string.format(T(d.fallen and "WR_CAPITAL_HELD" or "WR_ASSAULT_OPEN"),
            FactionText(side.faction, FactionName(side.faction)), side.capital), SOFT)
    elseif d.closedTag then
        SetCell(state, d.closedTag:match("^%s*(.-)%s*$"), MUTED)
    else
        SetCell(state, string.format(T("WR_ASSAULT_LEFT"), SideNumbers(d.missing.Alliance, d.missing.Horde)), WHITE)
    end
    row.swords:SetShown(d.assault ~= nil or FrontIsFighting(d))
    row.glow:SetColorTexture(0.95, 0.42, 0.08, 0.14)
    row.glow:SetShown(d.assault ~= nil)
end

local function BuildWarPane(f, top)
    local pane = NewPane(f, top)
    pane.threats = NowTable(pane, 0, T("WR_THREATS"))
    pane.chances = NowTable(pane, HALF_W + 12, T("WR_CHANCES"))
    pane.victories = Table.New(pane, {
        x = 0, y = -(TITLE_H + 28 + WR.NOW_ROWS * 24 + 8) - 8, w = PANE_W, rowH = VIC_ROW_H,
        title = T("WR_VICTORY_HEADER"), icon = { x = 10, size = 20 },
        rows = math.max(1, #(Overlord.Fronts and Overlord.Fronts.Order or {})),
        columns = {
            { x = 36, w = 162, text = T("WR_COL_FRONT"), font = "GameFontHighlight" },
            { x = 358, w = 72, text = T("WR_COL_WINS"), justify = "CENTER" },
            { x = 438, w = 232, text = T("WR_COL_CAPITAL") },
            { x = 204, w = 150, text = T("WR_COL_POINTS"), justify = "CENTER" }, -- (the cloth bar's head)
        },
        fill = FillVictory,
        click = function(d, button)
            if button == "RightButton" then
                if Overlord.GroupFinderUI and Overlord.GroupFinderUI.Show then Overlord.GroupFinderUI:Show() end
            else
                WR:FocusFront(d.frontId)
            end
        end,
        tip = function(owner, d) WR:ShowVictoryTooltip(owner, d) end,
    })
    return pane
end

-- ---------- The City leaders tab (CityBosses.lua) ----------
-- The eight leaders, who fell this week and to whom; under them the guilds ranked by leaders
-- slain and the last to fall.
local function FillLeader(row, boss)
    local bosses, L = Overlord.CityBosses, Overlord.L or {}
    local kills = bosses:Fold().byBoss[boss.id]
    row.icon:SetTexture(FactionLogo(boss.side))
    local name = bosses:Name(boss.id)
    SetCell(row.cells[1], kills and string.format(L.CITYBOSS_CELL or "%s (%d)", name, #kills) or name, WHITE)
    if kills then
        SetCell(row.cells[2], kills[1].guild, SideColor(kills[1].faction))
        SetCell(row.cells[3], FormatWait(math.max(60, Overlord.SideBoards.ServerNow() - kills[1].ts)), MUTED)
    else
        SetCell(row.cells[2], L.CITYBOSS_STANDING or "Undefeated", MUTED)
        row.cells[3]:SetText("")
    end
end

local function FillBossGuild(row, entry, place)
    local K = Overlord.LeaderboardUI.Kit
    SetCell(row.cells[1], place, K.MEDALS[place] or MUTED)
    SetCell(row.cells[2], entry.guild, SideColor(entry.faction))
    SetCell(row.cells[3], entry.kills, WHITE)
    K.Glow(row, place, IsOwnGuild(entry.guild, entry.faction))
end

local function FillBossFall(row, kill)
    SetCell(row.cells[1], FormatWait(math.max(60, Overlord.SideBoards.ServerNow() - kill.ts)), MUTED)
    SetCell(row.cells[2], Overlord.CityBosses:Name(kill.boss), WHITE)
    SetCell(row.cells[3], kill.guild, SideColor(kill.faction))
    Overlord.LeaderboardUI.Kit.Glow(row, 0, IsOwnGuild(kill.guild, kill.faction))
end

local function BuildBossPane(f, top)
    local pane = NewPane(f, top)
    local L = Overlord.L or {}
    pane.leaders, pane.sides = {}, { Alliance = {}, Horde = {} }
    for _, boss in ipairs(Overlord.CityBosses.LIST) do
        local side = pane.sides[boss.side]
        side[#side + 1] = boss
    end
    for i, side in ipairs({ "Alliance", "Horde" }) do
        pane.leaders[side] = Table.New(pane, {
            x = (i - 1) * (HALF_W + 12), y = 0, w = HALF_W, rows = 4, rowH = 28, icon = { x = 10, size = 20 },
            title = FactionText(side, FactionName(side)),
            columns = {
                { x = 36, w = 116, text = L.CITYBOSS_COL_LEADER or "Leader", font = "GameFontHighlight" },
                { x = 156, w = 130, text = L.CITYBOSS_COL_BY or "Slain by" },
                { x = 288, w = 46, text = L.ARENA_COL_WHEN or "When", justify = "RIGHT" },
            },
            fill = FillLeader,
            tip = function(owner, boss) WR:ShowBossTooltip(owner, boss) end,
        })
    end
    local y = -(TITLE_H + 28 + 4 * 28 + 8) - 8
    pane.ranking = Table.New(pane, {
        x = 0, y = y, w = HALF_W, rows = 11, title = L.ARENA_COL_GUILDS or "Guilds this week",
        empty = L.CITYBOSS_RANK_EMPTY or "No guild yet this week", fill = FillBossGuild,
        columns = {
            { x = 8, w = 32, text = "#", justify = "CENTER" },
            { x = 48, w = HALF_W - 48 - 100, text = L.LB_COL_GUILD or "Guild" },
            { x = HALF_W - 96, w = 76, text = L.CITYBOSS_COL_KILLS or "Leaders", justify = "CENTER" },
        },
    })
    TitleTip(pane.ranking, L.CITYBOSS_TITLE or "City leaders slain this week", L.CITYBOSS_TIP or "")
    pane.falls = Table.New(pane, {
        x = HALF_W + 12, y = y, w = HALF_W, rows = 11, title = L.CITYBOSS_RECENT or "Last to fall",
        empty = L.CITYBOSS_RANK_EMPTY or "No guild yet this week", fill = FillBossFall,
        columns = {
            { x = 12, w = 54, text = L.ARENA_COL_WHEN or "When" },
            { x = 72, w = 104, text = L.CITYBOSS_COL_LEADER or "Leader", font = "GameFontHighlight" },
            { x = 182, w = HALF_W - 182 - 26, text = L.CITYBOSS_COL_BY or "Slain by" },
        },
    })
    return pane
end

function WR:ShowBossTooltip(owner, boss)
    if not GameTooltip then return end
    local L = Overlord.L or {}
    local bosses = Overlord.CityBosses
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(bosses:Name(boss.id), 1, 0.82, 0)
    local now = Overlord.SideBoards.ServerNow()
    local kills = bosses:Fold().byBoss[boss.id] or {}
    for i = 1, math.min(8, #kills) do
        local r, g, b = FactionRGB(kills[i].faction)
        GameTooltip:AddLine(string.format(L.CITYBOSS_LINE or "<%s>, %s ago", kills[i].guild,
            FormatWait(math.max(60, now - kills[i].ts))), r, g, b)
    end
    if #kills == 0 then GameTooltip:AddLine(L.CITYBOSS_STANDING or "Undefeated", MUTED[1], MUTED[2], MUTED[3]) end
    GameTooltip:Show()
end

-- ---------- The My Guild tab ----------
local function FillMember(row, m, place)
    local K = Overlord.LeaderboardUI.Kit
    K.ClassIcon(row.icon, m.class)
    SetCell(row.cells[1], place, K.MEDALS[place] or MUTED)
    local c = m.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.class]
    SetCell(row.cells[2], m.name, c and { c.r, c.g, c.b } or WHITE)
    SetCell(row.cells[3], Num(m.kills), WHITE)
    SetCell(row.cells[4], m.share .. "%", MUTED)
    K.Glow(row, place, false)
end

local function FillHolding(row, h)
    row.icon:SetTexture(h.kind == "arena" and ICON_ARENA or (h.kind == "keep" and ICON_KEEP or ICON_OUTPOST))
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- (Orange: somebody is taking it.)
    SetCell(row.cells[1], h.name, h.live and ORANGE or WHITE)
end

-- A count, or a dash for none.
local function SetCount(fs, n, color)
    SetCell(fs, n > 0 and n or "-", n > 0 and color or MUTED)
end

local function FillVersus(row, e)
    row.icon:SetTexture(FactionLogo(e.faction))
    SetCell(row.cells[1], e.guild, SideColor(e.faction))
    SetCount(row.cells[2], e.took, GREEN)
    SetCount(row.cells[3], e.lost, ORANGE)
end

local function FillHour(row, h)
    SetCell(row.cells[1], string.format("%d:00 - %d:00", h.hour, (h.hour + 1) % 24), WHITE)
    SetCount(row.cells[2], h.count, WHITE)
    SetCount(row.cells[3], h.lost, ORANGE)
end

-- The guild: its faction's cloth, its name, its ranks, the captures that pass the guild above.
local function BuildGuildHead(pane, W)
    local K = Overlord.LeaderboardUI.Kit
    local card = K.SubPanel(pane, W, 84, K.Palette())
    card:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, -4)
    local cloth = ResolveClothFile()
    if cloth then
        local emb = card:CreateTexture(nil, "BORDER", nil, 1)
        emb:SetPoint("TOPLEFT")
        emb:SetPoint("BOTTOMLEFT")
        emb:SetWidth(math.floor(CLOTH_EMB_PX * (84 / CLOTH_H_PX) + 0.5))
        emb:SetTexture(cloth)
        emb:Hide()
        local plain = card:CreateTexture(nil, "BORDER", nil, 1)
        plain:SetPoint("TOPLEFT", emb, "TOPRIGHT", 0, 0)
        plain:SetPoint("BOTTOMRIGHT")
        plain:SetTexture(cloth)
        plain:Hide()
        pane.gClothEmb, pane.gClothPlain = emb, plain
    end
    local left = cloth and 116 or 14
    pane.titleFS = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    local path = Overlord.UI and Overlord.UI.ResolveLocalizedFontPath
        and Overlord.UI.ResolveLocalizedFontPath(Fancy24Font, "Fonts\\MORPHEUS.TTF")
    if path then pane.titleFS:SetFont(path, 20, "") end
    pane.titleFS:SetPoint("TOPLEFT", card, "TOPLEFT", left, -6)
    pane.titleFS:SetSize(W - left - 260, 22)
    pane.titleFS:SetJustifyH("LEFT")
    pane.titleFS:SetWordWrap(false)
    pane.titleFS:SetShadowOffset(1, -1)
    pane.titleFS:SetShadowColor(0, 0, 0, 0.8)
    pane.ranksFS = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pane.ranksFS:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -11)
    pane.ranksFS:SetJustifyH("RIGHT")
    pane.ranksFS:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    pane.lines = {}
    for i = 1, 3 do
        local fs = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        fs:SetPoint("TOPLEFT", card, "TOPLEFT", left, -13 - i * 17)
        fs:SetSize(W - left - 12, 16)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        pane.lines[i] = fs
    end
end

local function BuildGuildPane(f, top, W)
    local pane = NewPane(f, top)
    local HALF_W = math.floor((W - 12) / 2)
    BuildGuildHead(pane, W)
    local gap, y = 4, -92
    local function height(rows) return TITLE_H + 28 + rows * 24 + 8 end
    -- (Three tables of three rows on the right line up with fifteen members on the left.)
    local right = { holdings = 3, versus = 3, hours = 3 }
    pane.members = Table.New(pane, {
        x = 0, y = y, w = HALF_W, rows = 15, title = T("WR_TOP_MEMBERS_HEADER"),
        empty = T("WR_NO_MEMBERS"), icon = { x = 46, size = 18 }, fill = FillMember,
        columns = {
            { x = 8, w = 32, text = "#", justify = "CENTER" },
            { x = 72, w = HALF_W - 72 - 140, text = T("WR_COL_PLAYER"), font = "GameFontHighlight" },
            { x = HALF_W - 136, w = 54, text = T("WR_HK_SHORT"), justify = "RIGHT" },
            { x = HALF_W - 76, w = 50, text = T("WR_COL_SHARE"), justify = "RIGHT" },
        },
    })
    local x = HALF_W + 12
    pane.holdings = Table.New(pane, {
        x = x, y = y, w = HALF_W, rows = right.holdings, title = T("WR_HOLDINGS_HEADER"),
        empty = T("WR_NO_HOLDINGS"), icon = { x = 10, size = 18 }, fill = FillHolding,
        columns = { { x = 34, w = HALF_W - 60, text = T("WR_COL_PLACE"), font = "GameFontHighlight" } },
        click = function(h) WR:FocusSite(h) end,
    })
    y = y - height(right.holdings) - gap
    local took = { x = HALF_W - 154, w = 64, text = T("WR_VS_TOOK"), justify = "CENTER" }
    local lost = { x = HALF_W - 86, w = 64, text = T("WR_VS_LOST"), justify = "CENTER" }
    pane.versus = Table.New(pane, {
        x = x, y = y, w = HALF_W, rows = right.versus, title = T("WR_VS_HEADER"), empty = T("WR_NO_VS"),
        icon = { x = 10, size = 18 }, fill = FillVersus,
        columns = { { x = 34, w = took.x - 38, text = (Overlord.L or {}).LB_COL_GUILD or "Guild" }, took, lost },
    })
    y = y - height(right.versus) - gap
    pane.hours = Table.New(pane, {
        x = x, y = y, w = HALF_W, rows = right.hours, title = T("WR_HOURS_TITLE"), empty = T("WR_NO_HOURS"),
        fill = FillHour,
        columns = { { x = 12, w = took.x - 16, text = T("WR_COL_HOUR"), font = "GameFontHighlight" }, took, lost },
        tip = function(owner, h)
            if not GameTooltip then return end
            GameTooltip:SetOwner(owner, "ANCHOR_TOP")
            GameTooltip:AddLine(string.format(T("WR_HOURS_TIP"), h.hour, h.count, h.lost), 1, 1, 1)
            GameTooltip:Show()
        end,
    })
    TitleTip(pane.hours, T("WR_HOURS_TITLE"), T("WR_HOURS_HEADER"))
    return pane
end

-- The watched sites list, opened from the header counter: every keep, outpost and the arena,
-- with its star and holder. A click on a row watches or unwatches the site.
local function BuildWatchMenu(f, anchor)
    local keys = WR:KnownSiteKeys()
    local rowH = 17
    local menu = CreateInsetCard(f, 272, 32 + #keys * rowH)
    menu:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 4, -4)
    if menu.SetFrameLevel and f.GetFrameLevel then menu:SetFrameLevel(f:GetFrameLevel() + 30) end
    menu:EnableMouse(true)
    menu:Hide()
    local hdr = menu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hdr:SetPoint("TOPLEFT", menu, "TOPLEFT", 9, -9)
    hdr:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -9, -9)
    hdr:SetJustifyH("LEFT")
    hdr:SetWordWrap(false)
    hdr:SetText(T("WR_WATCH_MENU"))
    hdr:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    menu.rows = {}
    for i, key in ipairs(keys) do
        local row = CreateFrame("Button", nil, menu)
        row:SetSize(256, rowH)
        row:SetPoint("TOPLEFT", menu, "TOPLEFT", 8, -24 - (i - 1) * rowH)
        RowHighlight(row)
        local star = row:CreateTexture(nil, "ARTWORK")
        star:SetSize(14, 14)
        star:SetPoint("LEFT", row, "LEFT", 2, 0)
        ApplyStarTexture(star)
        local holder = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        holder:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        holder:SetWidth(96)
        holder:SetJustifyH("RIGHT")
        holder:SetWordWrap(false)
        local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        name:SetPoint("LEFT", star, "RIGHT", 5, 0)
        name:SetPoint("RIGHT", holder, "LEFT", -4, 0)
        name:SetJustifyH("LEFT")
        name:SetWordWrap(false)
        row.siteKey, row.star, row.nameFS, row.holderFS = key, star, name, holder
        row:SetScript("OnClick", function(btn) WR:ToggleWatchSite(btn.siteKey, true) end)
        menu.rows[i] = row
    end
    return menu
end

function WR:CreateWindow()
    if self.frame then return self.frame end
    if not CreateFrame then return nil end
    local UI = Overlord.UI or {}
    local f = CreateFrame("Frame", "OverlordWarRoomFrame", UIParent, "BackdropTemplate")
    f:SetSize(FRAME_W, FRAME_H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 24)
    if UI.ApplyWoodDialogBackdrop then UI.ApplyWoodDialogBackdrop(f) end
    f:SetFrameStrata("HIGH")
    if f.SetFrameLevel then f:SetFrameLevel(50) end
    if f.SetToplevel then f:SetToplevel(true) end
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(frame) frame:StartMoving() end)
    f:SetScript("OnDragStop", function(frame) frame:StopMovingOrSizing() end)
    f:Hide()
    if UISpecialFrames then tinsert(UISpecialFrames, "OverlordWarRoomFrame") end

    -- Sous-couche opaque : evite les 9 % de transparence de la texture de fond bois.
    local solid = CreateFrame("Frame", nil, f)
    solid:SetPoint("TOPLEFT", 6, -6)
    solid:SetPoint("BOTTOMRIGHT", -6, 6)
    if solid.SetFrameLevel and f.GetFrameLevel then
        solid:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
    end
    local solidFill = solid:CreateTexture(nil, "BACKGROUND")
    solidFill:SetAllPoints()
    solidFill:SetColorTexture(0.03, 0.025, 0.02, 1)

    -- Couronne Horde vs Alliance (meme atlas Trading Post que le panneau principal)
    BuildPerksCrown(f)

    if UI.AttachOpenFade then UI.AttachOpenFade(f) end
    if UI.BindEscapeClose then UI.BindEscapeClose(f, function() WR:Hide() end) end

    local close = UI.CreateWC3CloseButton and UI.CreateWC3CloseButton(f, function() WR:Hide() end)
        or CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    if close.SetFrameLevel and f.GetFrameLevel then
        close:SetFrameLevel(f:GetFrameLevel() + 10)
    end

    -- Titre sous la couronne : police des titres de fenetre, en or, seul.
    local titleStrip = CreateFrame("Frame", nil, f)
    titleStrip:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -44)
    titleStrip:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -44)
    titleStrip:SetHeight(28)
    local title = titleStrip:CreateFontString(nil, "OVERLAY", _G["Fancy24Font"] and "Fancy24Font" or "GameFontNormalLarge")
    title:SetPoint("CENTER", titleStrip, "CENTER", 0, 0)
    title:SetWordWrap(false)
    title:SetText(T("WR_TITLE"))
    title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    if title.SetShadowOffset then title:SetShadowOffset(1, -1) end
    if title.SetShadowColor then title:SetShadowColor(0, 0, 0, 0.8) end

    -- Onglets : boutons WC3 de la maison, meme taille, sans icone ; l'actif est rouge natif.
    local TAB_W, TAB_H = 164, 26
    local tabWar = MakeTabBtn(f, TAB_W, TAB_H, T("WR_TAB_WARROOM"), nil, function()
        WR:SelectTab("warroom")
    end)
    tabWar:SetPoint("TOPLEFT", titleStrip, "BOTTOMLEFT", 0, -8)
    f.tabWar = tabWar
    if Overlord.CityBosses then
        f.tabBosses = MakeTabBtn(f, TAB_W, TAB_H, (Overlord.L or {}).CITYBOSS_TAB or "City Leaders", nil, function()
            WR:SelectTab("leaders")
        end)
        f.tabBosses:SetPoint("LEFT", tabWar, "RIGHT", 6, 0)
    end

    -- Compteur des sites surveilles, a droite des onglets : un clic ouvre la liste des sites.
    local watchBtn = CreateFrame("Button", nil, f)
    watchBtn:SetSize(144, TAB_H)
    watchBtn:SetPoint("TOPRIGHT", titleStrip, "BOTTOMRIGHT", 0, -8)
    local watchBadge = watchBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    watchBadge:SetPoint("RIGHT", watchBtn, "RIGHT", 0, 0)
    watchBadge:SetJustifyH("RIGHT")
    watchBadge:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    local watchStar = watchBtn:CreateTexture(nil, "ARTWORK")
    watchStar:SetSize(16, 16)
    watchStar:SetPoint("RIGHT", watchBadge, "LEFT", -5, 0)
    ApplyStarTexture(watchStar)
    watchStar:SetVertexColor(1, 0.85, 0.18, 1)
    watchBtn:SetScript("OnClick", function() WR:ToggleWatchMenu() end)
    watchBtn:SetScript("OnEnter", function(btn)
        watchBadge:SetTextColor(1, 1, 1)
        if not GameTooltip then return end
        GameTooltip:SetOwner(btn, "ANCHOR_BOTTOMLEFT")
        GameTooltip:AddLine(T("WR_WATCH_TIP"), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    watchBtn:SetScript("OnLeave", function()
        watchBadge:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
        if GameTooltip then GameTooltip:Hide() end
    end)
    f.watchBadge = watchBadge

    local HEADER_H = 44 + 28 + 8 + TAB_H + 8
    f.warPane = BuildWarPane(f, HEADER_H)
    if f.tabBosses then f.bossPane = BuildBossPane(f, HEADER_H) end
    f.watchMenu = BuildWatchMenu(f, watchBtn)

    self.frame = f
    self.activeTab = self.activeTab or "warroom"
    return f
end

local TABS = { warroom = "warPane", leaders = "bossPane" }
function WR:SelectTab(tab)
    self.activeTab = TABS[tab] and tab or "warroom"
    if self.frame and self.frame.watchMenu then self.frame.watchMenu:Hide() end
    if self.frame and self.frame:IsShown() then self:RefreshUI() end
end

-- ============================================================
-- Clicks and tooltips
-- ============================================================

-- Right-click on a front, a point or a site: PvP Groups, with that target already chosen.
local function OpenGroupsFor(kind, target)
    local gfui = Overlord.GroupFinderUI
    if not (gfui and gfui.Show) then return end
    gfui:Show()
    if kind and target and gfui.form and gfui.SetFormTarget then
        local gf = Overlord.GroupFinder
        if not (gf and gf.IsValidTarget) or gf:IsValidTarget(kind, target) then
            gfui:SetFormTarget(kind, target)
        end
    end
end

function WR:ActivateNowRow(d, mouseBtn)
    if not d then return end
    if mouseBtn == "RightButton" then
        if d.kind == "site" then
            OpenGroupsFor("o", d.siteKey)
        elseif d.kind == "zone" then
            OpenGroupsFor("z", d.zone and d.zone.id)
        else
            OpenGroupsFor("f", d.frontId)
        end
        return
    end
    if d.kind == "site" then
        self:FocusSite(d)
    else
        self:FocusFront(d.frontId)
    end
end

local function SideText(guild, faction)
    if type(guild) == "string" and guild ~= "" then return FactionText(faction, guild) end
    return FactionText(faction, FactionName(faction))
end

function WR:ShowNowTooltip(owner, d)
    if not (d and GameTooltip) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(tostring(d.name), 1, 1, 1)
    if d.kind == "front" then
        GameTooltip:AddLine(T("WR_TIP_QUIET"), GREEN[1], GREEN[2], GREEN[3], true)
        GameTooltip:AddLine(string.format(T("WR_TIP_POINTS"), d.points), WHITE[1], WHITE[2], WHITE[3])
        GameTooltip:AddLine(string.format(T("WR_TIP_SITES"), d.sites), WHITE[1], WHITE[2], WHITE[3], true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(T("WR_CLICK_FRONT"), MUTED[1], MUTED[2], MUTED[3], true)
    else
        if d.frontLabel then
            GameTooltip:AddLine(string.format(T("WR_TIP_FRONT"), d.frontLabel), GOLD[1], GOLD[2], GOLD[3])
        end
        GameTooltip:AddLine(string.format(T("WR_TIP_ATTACKER"), SideText(d.attacker, d.attackerFaction)), 1, 1, 1)
        GameTooltip:AddLine(string.format(T("WR_TIP_HOLDER"), SideText(d.holder, d.holderFaction)), 1, 1, 1)
        GameTooltip:AddLine(string.format(T("WR_TIP_PROGRESS"), d.pct or 0), ORANGE[1], ORANGE[2], ORANGE[3])
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(d.kind == "site" and T("WR_CLICK_SITE") or T("WR_CLICK_FRONT"),
            MUTED[1], MUTED[2], MUTED[3], true)
    end
    GameTooltip:Show()
end

function WR:ShowVictoryTooltip(owner, d)
    if not (d and GameTooltip) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(tostring(d.label) .. (d.closedTag or ""), 1, 1, 1)
    if d.featured then GameTooltip:AddLine(T("WR_FEATURED"), GOLD[1], GOLD[2], GOLD[3]) end
    local wins = string.format(T("WR_WINS"), SideNumbers(d.wins.Alliance, d.wins.Horde))
    if d.nextWinIn then wins = wins .. ", " .. string.format(T("WR_NEXT_WIN"), FormatWait(d.nextWinIn)) end
    GameTooltip:AddLine(wins, WHITE[1], WHITE[2], WHITE[3], true)
    if FrontIsFighting(d) then
        GameTooltip:AddLine(string.format(T("WR_FIGHTING"), tonumber(d.activity.kills) or 0), ORANGE[1], ORANGE[2], ORANGE[3])
    end
    GameTooltip:AddLine(T("WR_VICTORY_TIP"), WHITE[1], WHITE[2], WHITE[3], true)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T("WR_CLICK_FRONT"), MUTED[1], MUTED[2], MUTED[3], true)
    GameTooltip:Show()
end

-- ============================================================
-- Painting (the 2 s ticker, only while the window is shown)
-- ============================================================

function WR:PaintWarRoom(f)
    local pane = f.warPane
    local now = self:BuildNow()
    pane.threats.empty:SetText(T("WR_NO_THREATS"))
    pane.chances.empty:SetText(now.waiting and T("WR_CHANCES_WAIT") or T("WR_NO_CHANCES"))
    pane.threats:Paint(now.threats)
    pane.chances:Paint(now.chances)
    pane.victories:Paint(self:BuildVictoryRows())
end

function WR:PaintBosses(f)
    local pane, fold = f.bossPane, Overlord.CityBosses:Fold()
    for side, list in pairs(pane.leaders) do list:Paint(pane.sides[side]) end
    pane.ranking:Paint(fold.ranking)
    pane.falls:Paint(fold.list)
end

local function PaintGuildCloth(pane, faction)
    local emb, plain = pane.gClothEmb, pane.gClothPlain
    if not (emb and plain) then return end
    emb:SetShown(faction ~= nil)
    plain:SetShown(faction ~= nil)
    if faction == "Alliance" then
        emb:SetTexCoord(240 / 512, 150 / 512, CLOTH_V_TOP, CLOTH_V_BOT)
        plain:SetTexCoord(150 / 512, 15 / 512, CLOTH_V_TOP, CLOTH_V_BOT)
    elseif faction then
        emb:SetTexCoord(485 / 512, 395 / 512, CLOTH_V_TOP, CLOTH_V_BOT)
        plain:SetTexCoord(395 / 512, 260 / 512, CLOTH_V_TOP, CLOTH_V_BOT)
    end
    emb:SetVertexColor(1, 1, 1, 0.6)
    plain:SetVertexColor(1, 1, 1, 0.6)
end

local function PaintSummary(pane, snap)
    local l1, l2, l3 = pane.lines[1], pane.lines[2], pane.lines[3]
    l2:SetText("")
    l3:SetText("")
    if snap.guild == "" then
        SetCell(pane.titleFS, T("WR_TAB_MYGUILD"), GOLD)
        pane.ranksFS:SetText("")
        SetCell(l1, T("WR_NO_GUILD"), MUTED)
        return
    end
    SetCell(pane.titleFS, snap.guild, WHITE)
    pane.ranksFS:SetText(string.format(T("WR_RANKS_SUMMARY"),
        snap.killsRank and tostring(snap.killsRank) or "-",
        snap.ratingRank and tostring(snap.ratingRank) or "-",
        Num(snap.ratingTotal)))

    local kills = string.format(T("WR_KILLS_LINE"), Num(snap.killsTotal))
    if snap.killsRank == 1 then
        kills = kills .. "  " .. Hex(GREEN) .. T("WR_RANK_FIRST") .. "|r"
    elseif snap.killsGap and snap.killsAboveGuild then
        kills = kills .. "  " .. Hex(SOFT) .. string.format(T("WR_GAP_KILLS"), Num(snap.killsGap),
            snap.killsAboveGuild, snap.killsRank - 1) .. "|r"
    end
    SetCell(l1, kills, WHITE)
    if snap.ratingRank == 1 then
        SetCell(l2, T("WR_OBJ_TOP"), GREEN)
    elseif snap.ratingGap and snap.ratingAboveGuild then
        local k, o, z = WR:CapturesForGap(snap.ratingGap)
        SetCell(l2, string.format(T("WR_OBJ_PASS"), snap.ratingAboveGuild, snap.ratingRank - 1, k, o, z), SOFT)
    else
        SetCell(l2, T("WR_RANK_UNRANKED"), MUTED)
    end
    if snap.ratingBelowGuild and snap.ratingBelowGap then
        local k, o, z = WR:CapturesForGap(snap.ratingBelowGap)
        SetCell(l3, string.format(T("WR_OBJ_THREAT"), snap.ratingBelowGuild, (snap.ratingRank or 0) + 1, k, o, z), ORANGE)
    end
end

-- The hours of the week with captures, the busiest first.
local function BusyHours(hours, lossHours)
    local out = {}
    for i = 1, 24 do
        local count = tonumber(hours and hours[i]) or 0
        if count > 0 then
            out[#out + 1] = { hour = i - 1, count = count, lost = tonumber(lossHours and lossHours[i]) or 0 }
        end
    end
    table.sort(out, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.hour < b.hour
    end)
    return out
end

-- The guild's week, in a pane of the guild window (GuildHallUI.lua): built and painted from here.
function WR:BuildGuildWeekPane(f, top, width)
    return BuildGuildPane(f, top, width)
end

function WR:PaintGuildWeek(pane, snap)
    snap = snap or self:BuildMyGuildSnapshot()
    PaintGuildCloth(pane, snap.guild ~= "" and snap.faction or nil)
    PaintSummary(pane, snap)
    pane.members:Paint(snap.members)
    pane.holdings:Paint(snap.holdings)
    pane.versus:Paint(snap.vs)
    pane.hours:Paint(BusyHours(snap.hours, snap.lossHours))
end

-- The watched sites list: star, name, holder (the tenant the map shows).
function WR:PaintWatchMenu(menu)
    local op = Overlord.Outpost
    for _, row in ipairs(menu.rows) do
        local key = row.siteKey
        local watched = self:IsSiteWatched(key)
        if watched then
            row.star:SetVertexColor(1, 0.88, 0.18, 1)
        else
            row.star:SetVertexColor(0.45, 0.45, 0.45, 0.45)
        end
        row.nameFS:SetText(self:GetSiteDisplayName(key))
        local guild, faction
        if key == self.ARENA_SITE_KEY then
            local ar = Overlord.Arena
            local holder = ar and ar.Fold and ar:Fold().holder or nil
            guild, faction = holder and holder.guild or "", holder and holder.faction or nil
        else
            guild, faction = SiteTenant(op, op and op.GetState and op:GetState(key), key)
        end
        if guild ~= "" then
            local r, g, b = FactionRGB(faction)
            row.holderFS:SetText(guild)
            row.holderFS:SetTextColor(r, g, b)
        else
            row.holderFS:SetText(T("WR_UNCLAIMED"))
            row.holderFS:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
        end
    end
end

function WR:ToggleWatchMenu()
    local f = self.frame
    if not (f and f.watchMenu) then return end
    if f.watchMenu:IsShown() then
        f.watchMenu:Hide()
    else
        f.watchMenu:Show()
        self:RefreshUI()
    end
end

function WR:PaintWindow(f)
    f.watchBadge:SetText(string.format(T("WR_WATCHED_COUNT"), self:GetWatchedCount()))
    local tab = f[TABS[self.activeTab]] and self.activeTab or "warroom"
    StyleTabBtn(f.tabWar, tab == "warroom")
    if f.tabBosses then StyleTabBtn(f.tabBosses, tab == "leaders") end
    for name, pane in pairs(TABS) do
        if f[pane] then f[pane]:SetShown(name == tab) end
    end
    if tab == "leaders" then
        self:PaintBosses(f)
    else
        self:PaintWarRoom(f)
    end
    if f.watchMenu and f.watchMenu:IsShown() then self:PaintWatchMenu(f.watchMenu) end
end

function WR:RefreshUI()
    local f = self.frame
    if not f or not f:IsShown() then return end
    local ok, err = pcall(self.PaintWindow, self, f)
    -- (Once per distinct error: the 2 s ticker would repeat the same one.)
    if not ok and geterrorhandler and err ~= self._lastPaintError then
        self._lastPaintError = err
        geterrorhandler()(err)
    end
end

local function StopTicker()
    if WR._ticker then
        WR._ticker:Cancel()
        WR._ticker = nil
    end
end

function WR:Show(tab)
    if tab == "myguild" then
        local gh = Overlord.GuildHallUI
        if gh and gh.Show then gh:Show("week") end
        return
    end
    if InInstance() then
        if Overlord.PrintNotification then
            Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. T("WR_ERR_INSTANCE"))
        end
        return
    end
    if tab then self.activeTab = TABS[tab] and tab or "warroom" end
    local f = self:CreateWindow()
    if not f then return end
    -- (Escape hides the window without WR:Hide: the list of watched sites opens closed.)
    if f.watchMenu then f.watchMenu:Hide() end
    if Overlord.UI and Overlord.UI.GetEffectiveUiScale then
        -- (Brought back inside a low screen: it is taller since 2.9.0.)
        local scale, high = Overlord.UI:GetEffectiveUiScale(), UIParent and UIParent.GetHeight and tonumber(UIParent:GetHeight())
        if high and high > 100 then scale = math.min(scale, (high - 24) / FRAME_H) end
        f:SetScale(scale)
    end
    f:Show()
    if f.Raise then f:Raise() end
    if Overlord.PlayPanelOpenSound then Overlord:PlayPanelOpenSound() end
    if Overlord.SideBoards then pcall(Overlord.SideBoards.Opened, Overlord.SideBoards, "B") end
    self:RefreshUI()
    StopTicker()
    if C_Timer and C_Timer.NewTicker then
        WR._ticker = C_Timer.NewTicker(self.REFRESH_SEC, function()
            if WR.frame and WR.frame:IsShown() and not InInstance() then
                WR:RefreshUI()
            else
                StopTicker()
            end
        end)
    end
end

function WR:Hide()
    StopTicker()
    if self.frame and self.frame.watchMenu then self.frame.watchMenu:Hide() end
    if self.frame and self.frame:IsShown() then
        if Overlord.PlayPanelCloseSound then Overlord:PlayPanelCloseSound() end
        self.frame:Hide()
    end
end

function WR:Toggle(tab)
    if tab == "myguild" then
        local gh = Overlord.GuildHallUI
        if gh and gh.Toggle then gh:Toggle("week") end
        return
    end
    if self.frame and self.frame:IsShown() then
        if tab and tab ~= self.activeTab then
            self:SelectTab(tab)
        else
            self:Hide()
        end
    else
        self:Show(tab)
    end
end

function WR:IsShown()
    return self.frame ~= nil and self.frame:IsShown() == true
end

function WR:OnInstanceSuspend()
    self:Hide()
end

function WR:OnInstanceResume() end

-- The War Room's drawing kit, shared with the guild window (GuildHallUI.lua).
WR.Kit = {
    FRAME_PAD = PAD, MakeTabBtn = MakeTabBtn, StyleTabBtn = StyleTabBtn, ResolveClothFile = ResolveClothFile,
    FactionLogo = FactionLogo, BuildPerksCrown = BuildPerksCrown, CreateInsetCard = CreateInsetCard,
    Hex = Hex, Num = Num, SideColor = SideColor, NewPane = NewPane,
    CLOTH_V_TOP = CLOTH_V_TOP, CLOTH_V_BOT = CLOTH_V_BOT, CLOTH_H_PX = CLOTH_H_PX, CLOTH_EMB_PX = CLOTH_EMB_PX,
    GOLD = GOLD, ALLY = ALLY, HORDE = HORDE, ORANGE = ORANGE, MUTED = MUTED, WHITE = WHITE,
    GREEN = GREEN, SOFT = SOFT,
}

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["WarRoom.lua"] = function() return { WR = WR, FALLBACK = FALLBACK } end
