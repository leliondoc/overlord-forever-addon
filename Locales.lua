-- Locales.lua: Localisation automatique (EN/FR/ES/DE/RU selon le client)
-- Détection via GetLocale() au chargement de l'addon.
Overlord = Overlord or {}
-- (/ov perf mem, 2.5.2: each file hands its tables to the memory walk through this table, which
-- takes them and gives nothing back; Commands.lua takes the list once while the addon loads.)
do
    local parts = {}
    Overlord.MemoryParts = setmetatable({}, {
        __newindex = function(_, key, value) if type(value) == "function" then parts[key] = value end end,
        __metatable = false,
    })
    function Overlord._TakeMemoryParts()
        Overlord._TakeMemoryParts = nil
        return parts
    end
end
local L = {}
Overlord.L = L
L.OUTPOST_SILVERPINE_NAME = "Savix Chapel"

function Overlord.IsFrenchLocale()
    local loc = GetLocale() or "enUS"
    return loc == "frFR" or loc:sub(1, 2) == "fr"
end

function Overlord.IsSpanishLocale()
    local loc = GetLocale() or "enUS"
    return loc == "esES" or loc == "esMX" or loc:sub(1, 2) == "es"
end

function Overlord.IsGermanLocale()
    local loc = GetLocale() or "enUS"
    return loc == "deDE" or loc:sub(1, 2) == "de"
end

function Overlord.IsRussianLocale()
    local loc = GetLocale() or "enUS"
    return loc == "ruRU" or loc:sub(1, 2) == "ru"
end

function Overlord.IsPortugueseLocale()
    return (GetLocale() or "enUS") == "ptBR"
end

function Overlord.IsChineseLocale()
    return (GetLocale() or "enUS") == "zhCN"
end

function Overlord.UsesCommaDecimalLocale()
    return Overlord.IsFrenchLocale() or Overlord.IsSpanishLocale() or Overlord.IsGermanLocale()
        or Overlord.IsRussianLocale() or Overlord.IsPortugueseLocale()
end

-- ================================================================
-- ANGLAIS
-- ================================================================

-- Noms des zones
L.ZONE_NAMES = {
    stromgarde = "Stromgarde Keep",
    faldir     = "Faldir's Cove",
    witherbark = "Witherbark Village",
    goshek     = "Go'Shek Farm",
    dabyrie    = "Dabyrie's Farmstead",
    refuge     = "Refuge Pointe",
    highperch  = "Thandol Span",
    newstead   = "Thoradin’s Wall",
    hammerfell = "Hammerfall",
    argorok    = "Circle of West Binding",
    loch_alliance_capital = "Thelsamar",
    loch_horde_capital = "Mo'grosh Stronghold",
    loch_valley_of_kings = "Valley of Kings",
    loch_south_gate_pass = "South Gate Pass",
    loch_silver_stream_mine = "Silver Stream Mine",
    loch_algaz_post = "Algaz Post",
    loch_farstrider_lodge = "Farstrider Lodge",
    loch_ironband = "Ironband's Excavation Site",
    loch_the_loch = "The Loch",
    loch_stonewrought_dam = "Stonewrought Dam",
    durotar_tiragarde_keep = "Tiragarde Keep",
    durotar_alliance_fleet = "Kolkar Crag",
    durotar_senjin_village = "Sen'jin Village",
    durotar_razor_hill = "Razor Hill",
    durotar_deadeye_shore = "Deadeye Shore",
    durotar_southfury = "Southfury River",
    durotar_spirit_rock = "Valley of Trials",
    durotar_thunder_ridge = "Thunder Ridge",
    durotar_drygulch_ravine = "Drygulch Ravine",
    durotar_dranosh_blockade = "Orgrimmar Approach",
    elwynn_westbrook = "Westbrook Garrison",
    elwynn_goldshire = "Goldshire",
    elwynn_tower_of_azora = "Tower of Azora",
    elwynn_ridgepoint = "Ridgepoint Tower",
    elwynn_mirror_lake = "Crystal Lake",
    elwynn_fargodeep = "Fargodeep Mine",
    elwynn_jerods_landing = "Jerod's Landing",
    elwynn_stone_cairn = "Stone Cairn Lake",
    elwynn_eastvale = "Eastvale Logging Camp",
    elwynn_invasion_camp = "Blackrock Advance",
    ash_astranaar = "Astranaar",
    ash_iris_lake = "Iris Lake",
    ash_raynewood = "Raynewood Retreat",
    ash_night_run = "Night Run",
    ash_bloodtooth_camp = "Bloodtooth Camp",
    ash_silverwind = "Silverwind Refuge",
    ash_mystral_lake = "Mystral Lake",
    ash_fallen_sky_lake = "Fallen Sky Lake",
    ash_dor_danil = "Dor'Danil Barrow Den",
    ash_splintertree = "Splintertree Post",
    ash_maestra = "Maestra's Post",
    ash_zoram_strand = "Zoram Strand",
    ash_darkshore_road = "Darkshore Road",
    ash_aessina = "Shrine of Aessina",
    ash_stardust = "Ruins of Stardust",
}

L.FRONT_ARATHI_NAME = "Arathi Highlands"
L.FRONT_LOCH_MODAN_NAME = "Loch Modan"
L.FRONT_DUROTAR_NAME = "Durotar"
L.FRONT_ELWYNN_NAME = "Elwynn Forest"
-- Libelle court pour le menu front (bouton): mapName reste le nom complet pour alertes / carte.
L.FRONT_ARATHI_DROPDOWN = "Arathi"
L.FRONT_LOCH_MODAN_DROPDOWN = "Loch Modan"
L.FRONT_DUROTAR_DROPDOWN = "Durotar"
L.FRONT_ELWYNN_DROPDOWN = "Elwynn"
L.FRONT_ASHENVALE_NAME = "Ashenvale"
L.FRONT_ASHENVALE_DROPDOWN = "Ashenvale"
-- Sous-zone puis région du front pour les alertes (ex. « Poste d'Algaz (Loch Modan) »)
L.CAPTURE_ALERT_SUBZONE_IN_REGION = "%s (%s)"

-- Factions (forme narrative pour les messages)
L.THE_HORDE    = "the Horde"
L.THE_ALLIANCE = "the Alliance"

-- Factions majuscules (victoire totale)
L.VICTORY_FACTION_HORDE    = "THE HORDE"
L.VICTORY_FACTION_ALLIANCE = "THE ALLIANCE"

-- Format de date
L.DATE_FORMAT = "%m/%d/%Y"

-- === Core ===
L.WEEKLY_RESET   = "New week! The campaign has been reset."
L.MODULE_ERROR   = "Error module %s: %s"
L.ADDON_LOADED   = "v%s loaded. |cFFFFFF00/ov help|r for commands."
L.SYNC_LOGIN_WAIT = "Synchronizing zone data... Map will update shortly."
L.RULESET_MISMATCH_RELOAD = "Overlord is paused for this session: your realm's rules were not known yet when it loaded. Type /reload to play in the right campaign."
L.ALL_ZONES_RESET = "All zones have been reset!"
L.FRONT_TRUCE_ENDED_KEPT = "%s: the truce is over. The conquered capital stays conquered until its faction takes it back."
L.FRONT_CAPITAL_LIBERATED = "Capital liberated: %s (%s)!"

-- === Commands ===
L.HELP_HEADER   = "|cFF00FF00========== Overlord: Commands ==========|r"
L.HELP_SHOW     = "|cFFFFFF00/ov show|r: Show the interface"
L.HELP_HIDE     = "|cFFFFFF00/ov hide|r: Hide the interface"
L.HELP_TOGGLE   = "|cFFFFFF00/ov toggle|r: Toggle the interface"
L.HELP_STATUS   = "|cFFFFFF00/ov status|r: Show zone status"
L.HELP_ZONES    = "|cFFFFFF00/ov zones|r: Show available zones with coordinates"
L.HELP_WHERE    = "|cFFFFFF00/ov where|r: Toggle zone indicator"
L.HELP_START    = "|cFFFFFF00/ov start <zone>|r: Start capturing a zone"
L.HELP_LB       = "|cFFFFFF00/ov lb|r: Show the leaderboard"
L.HELP_SYNC     = "|cFFFFFF00/ov sync [PlayerName-Realm]|r: Request sync (target whisper or group/raid/community)"
L.HELP_SCALE    = "|cFFFFFF00/ov scale [0.8-1.2]|r: Panel UI scale (also: Esc > Options > AddOns > Overlord)"
L.DOM_DEBUG_HEADER = "Weekly domination:"
L.DOM_DEBUG_COUNTS = "A: %d victories / H: %d victories | bar: %s / %s"
L.HELP_GUIDE    = "|cFFFFFF00/ov guide|r: Quick visual guide"
L.HELP_FOOTER   = "|cFF00FF00=============================================|r"

L.STATUS_HEADER      = "|cFF00FF00========== Overlord: Status ==========|r"
L.STATUS_IN_PROGRESS = "IN PROGRESS (%d:%02d hold)"
L.STATUS_AVAILABLE   = "AVAILABLE"
L.STATUS_LOCKED      = "LOCKED"
L.STATUS_TOTAL       = "Total: %d/%d zones (%d%%)"
L.STATUS_FOOTER      = "|cFF00FF00=============================================|r"

L.NOT_INITIALIZED  = "Addon is not yet initialized."
L.USAGE_START      = "Usage: /ov start <zone>"
L.ZONE_UNKNOWN     = "Unknown zone: %s"
L.ZONE_NOT_AVAILABLE = "%s is not available!"
L.MUST_BE_IN_ZONE  = "You must be in %s to start the capture! (%.1f, %.1f)"
L.UNKNOWN_COMMAND  = "Unknown command: %s"
L.HELP_HINT        = "Type /ov help to see available commands."
L.POS_RESET        = "Panel position has been reset."

-- === UI ===
L.CONTROL_ZONES     = "CONTROL ZONES"
L.HOLD_LABEL        = "Hold"
L.UI_CONTESTED      = "CONTESTED"
L.UI_PAUSED         = "PAUSED: outside zone, timer decaying"
L.UI_UNSEEN_DELAY = "WAITING: unseen defender, 1 min at most"
L.UI_ENEMY_CAPTURING = "ENEMY CAPTURING %s: contest the zone!"
L.UI_ENEMY_CAPTURING_UNSEEN = "ENEMY CAPTURING %s: out of sight, maybe another layer"
L.UI_ALLY_CAPTURING_UNSEEN = "Ally capturing, out of sight: maybe another layer"
L.ACTION_SHORTCUT_LABEL = "Action bar shortcut"
L.ACTION_SHORTCUT_TOOLTIP = "Puts the Overlord icon on your cursor: click an action bar slot to drop it there."
L.ACTION_SHORTCUT_COMBAT = "The action bar shortcut cannot be created during combat."
L.ACTION_SHORTCUT_FAILED = "Unable to create or pick up the shortcut. Make sure you are out of combat, then try again."
L.UI_SCALE_LABEL    = "Panel scale"
L.UI_SCALE_TOOLTIP  = "Size of the main panel and leaderboard. You can also use |cffffffff/ov scale|r."
L.NOTIFICATION_CHAT_LABEL = "Overlord messages"
L.NOTIFICATION_CHAT_TOOLTIP = "Chat tab where Overlord alerts and messages appear."
L.NOTIFICATION_CHAT_DEFAULT = "Main chat (default)"
L.CHAT_TAB_LABEL = "Overlord chat tab"
L.CHAT_TAB_BUTTON = "Create tab"
L.CHAT_TAB_TOOLTIP = "Creates a chat tab named Overlord and sends Overlord messages there. Move, hide or close it like any other tab."
L.CHAT_TAB_READY = "Overlord messages now appear in this tab."
L.CHAT_TAB_RELOAD = "Type /reload once to avoid chat errors."
L.CHAT_TAB_FAILED = "No free chat tab. Close one, then try again."
L.ACTION_SHORTCUT_BUTTON = "Pick up"
L.SETTINGS_SECTION_GENERAL = "General"
L.SETTINGS_SECTION_CHAT = "Chat"
L.SETTINGS_SECTION_MAP = "Map and minimap"
L.SETTINGS_SECTION_HUD = "On-screen panels"
L.UI_FRONT_SELECT = "Battlefront (list)"
L.UI_FRONT_PICKER_TOOLTIP = "Choose which zone list to show. Your capture timer and combat still follow the map where you are fighting."
L.UI_FRONT_READONLY_TOOLTIP = "You are viewing another front or you are not on a war zone. Clicks do not start captures; waypoints use the selected front map."
L.UI_CAPTURE_READONLY = "Read-only: go to this front in the open world to capture from this list."
L.MAP_OVERLAY_OPACITY_LABEL   = "Map capture opacity"
L.MAP_OVERLAY_OPACITY_TOOLTIP = "Transparency of capture zone circles on the |cffffffffworld map|r only. Lower values reveal more map detail underneath.\nDoes not affect the minimap (see Minimap capture opacity) or platinum mine circles."
L.MINIMAP_OVERLAY_OPACITY_LABEL   = "Minimap capture opacity"
L.MINIMAP_OVERLAY_OPACITY_TOOLTIP = "Transparency of capture zone circles on the |cffffffffminimap|r. Lower values reveal more map detail underneath.\nDoes not affect the world map, guild keep icons, or platinum mine circles."
L.MAP_ICON_OPACITY_LABEL = "Map icon opacity"
L.MAP_ICON_OPACITY_TOOLTIP = "Transparency of capture point, fortress and outpost icons on the |cffffffffworld map|r. Lower values keep quest markers in towns readable. Set to 0 to hide them."
L.MAP_ICON_SCALE_LABEL = "Map icon size"
L.MAP_ICON_SCALE_TOOLTIP = "Size of capital, capture point, fortress and outpost icons on the |cffffffffworld map|r."
L.MINIMAP_BUTTON_LABEL          = "Minimap button"
L.MINIMAP_BUTTON_TOOLTIP        = "Shows the Overlord button around the minimap. Enable this to bring the button back; minimap button managers may collect it into their own menu."
L.MINIMAP_CAPTURE_ZONES_LABEL   = "Minimap icons"
L.MINIMAP_CAPTURE_ZONES_TOOLTIP = "Show Overlord's icons on the |cffffffffminimap|r: capture circles, generals, mines, guild keeps and outposts. Mouse hover passes through to hunter and food tracking dots. Turn off to hide them all (the world map keeps its own settings)."
L.MAP_PATH_OPACITY_LABEL      = "Map path opacity"
L.MAP_PATH_OPACITY_TOOLTIP    = "Opacity of the |cffffffffdotted lines|r between capture zones on the world map (1 = faint, 3 = very visible)."
L.SETTINGS_TOGGLE_ON          = "Enabled"
L.SETTINGS_TOGGLE_OFF         = "Disabled"
L.AUTO_WAYPOINT_LABEL         = "Automatic objective pin"
L.AUTO_WAYPOINT_TOOLTIP       = "Places the Blizzard map pin on the next available objective. If you remove or replace that pin, Overlord waits for a new objective before placing it again. The pin is removed when the objective is no longer valid."
L.SOUND_ENABLED_LABEL         = "Overlord sounds"
L.SOUND_ENABLED_TOOLTIP       = "Mute all sounds from Overlord (alerts, war horn, captures, panels, platinum buff, etc.)."
L.SETTINGS_BUTTON             = "Settings"
L.NET_HEALTH_TITLE = "Overlord network"
L.NET_HEALTH_OK = "All good"
L.NET_HEALTH_WARN = "Worth watching"
L.NET_HEALTH_BAD = "Problem"
L.NET_HEALTH_HINT = "Type /ov network for details."
L.MW_ALERT = "Nemesis nearby: %s (#%d %s, %d HK this week)!"
L.MW_ALERTS_LABEL = "Nemesis alerts"
L.MW_ALERTS_TOOLTIP = "Skull on the nameplates of the week's five best enemy killers, and a chat warning when one is nearby."
L.HONORABLE_KILLS_CONFIRM = "+%d honorable kills: Total: %d"
L.KILL_CHAT_LABEL = "Chat line on each honorable kill"
L.KILL_CHAT_TOOLTIP = "Prints \"+N honorable kills: Total\" in the chat each time you get an honorable kill. Off by default."
L.ALERT_SCOPE_LABEL = "Capture alerts"
L.ALERT_SCOPE_TOOLTIP = "Where the capture, outpost and mine alerts you get come from: the zone you are in (default), your continent, or the whole world. Your guild's keeps and outposts, rampages, calls to arms and total victories always reach you."
L.ALERT_SCOPE_ZONE = "My zone"
L.ALERT_SCOPE_CONTINENT = "My continent"
L.ALERT_SCOPE_WORLD = "Whole world"
L.OTHER_GUILD_SITE_ALERTS_LABEL = "Keep and outpost alerts of other guilds"
L.OTHER_GUILD_SITE_ALERTS_TOOLTIP = "Off: assaults, defences and captures of keeps and outposts are announced only when your guild is involved. On: those of every guild too, within the reach chosen in \"Capture alerts\"."
L.PLATINUM_TEXT_LABEL = "Floating platinum gains"
L.PLATINUM_TEXT_TOOLTIP = "The +1 platinum text that rises over your character each time you gain platinum (mines, kills). Off by default; your platinum is counted either way."
-- 2.7.0: the Layers window (LayerJumper.lua).
L.LJ_TITLE = "Layers"
L.LJ_GO = "Reaching a layer"
L.LJ_EXPLAIN_GO = "Click Join on the line of a capture, a battle or a guild's rampage, in the chat or in the lists above. In Recent activity, a place with 10 honorable kills or more has the same button. Overlord asks an ally who is there for a place in their group; when an enemy captures, it asks an ally who sees that enemy on their screen. Overlord accepts the invitation for you when it answers your click. The game then moves you, at once or after a wait: out of combat, its refresh button does it right away, and a message on your screen reminds you of it. Once moved, you leave the group automatically and stay on the layer (for your faction's assault on a keep or an outpost, you stay in the group). Hover over a place to read who was heard there."
L.LJ_EXPLAIN_LEND = "On by default; the box is in the Tools and in the options. While you are alone, an ally who wants to reach a capture or a battle on your layer is invited to your group without a click, and leaves it automatically once moved. If you lead a group of your own or wait in a queue, nobody comes in without you: the chat gives you their name, and you click to invite them. The game may sometimes move you to their layer instead. Never in an instance."
L.LJ_EXPLAIN_RAID = "Off by default. When you lead a raid, or are an assistant in one, allies who want to reach your layer are invited without a click, up to 10 at a time while places are left, and leave automatically once moved. Needs \"Lend my layer\"."
L.LJ_CODES = "Layer codes"
L.LJ_EXPLAIN_CODES = "The game hides layer numbers, so Overlord gives layers codes of its own, such as OL37: players who see each other, or are in one group, end up sharing one. An alert names the code of the player who captures or attacks; yours is at the top left of the Overlord panel, and it can change. When an alert adds (yours), the capture is on your layer: that is proven. Another code proves nothing, nor does the same number without (yours)."
L.LJ_EXPLAIN_SPOT = "Capturer spotted: when the game shows you an enemy who is capturing a point of your front, Overlord puts his faction's banner next to his nameplate and tells you in chat. Seeing him is the surest proof: he is on your layer."
L.CAPTOR_SPOTTED = "Capturer spotted: %s (%s) is in sight, on your layer."
L.LJ_YOUR_LAYER = "Your layer: %s"
L.LJ_CLICK_HINT = "Click: captures and battles of the moment, how to reach a layer and how to lend yours"
L.LJ_YOURS = "(yours)"
L.LJ_LAYER_UNKNOWN = "unknown"
L.LJ_ERR_INSTANCE = "Not available in instances and battlegrounds."
L.CHAT_BADGES_LABEL = "Rank badges in chat"
L.CHAT_BADGES_TOOLTIP = "The badge of the five highest Overlord ranks left of such a player's name in chat. Never on whispers."
L.FIGHT_ALERTS_LABEL = "Big battle alerts"
L.FIGHT_ALERTS_TOOLTIP = "A chat line when a fight reaches 100 honorable kills or more in 5 minutes on a front or in a zone, anywhere in the world; said again only if it doubles (200, 500, 1000...)."
L.GROUP_ALERTS_LABEL = "PvP group alerts"
L.GROUP_ALERTS_TOOLTIP = "A chat line when a player of your faction starts a PvP group you can join, with a link to sign up. One line every 5 minutes at most."
L.JOIN_LAYERS_LABEL = "Lend my layer"
L.JOIN_LAYERS_TOOLTIP = "An ally who wants to reach a capture or a battle on your layer is invited to your group without a click, and leaves it once moved. Only while you are alone, never in an instance or a queue. The game may sometimes move you to his layer instead."
L.JOIN_RAID_LABEL = "Open my raid to layer requests"
L.JOIN_RAID_TOOLTIP = "When you lead a raid, or are an assistant in one, allies who want to reach your layer are invited without a click, up to 10 at a time while places are left. They leave automatically once moved. Needs \"Lend my layer\". Never in an instance or a battleground queue."
L.FIGHT_ALERT = "Battle at %s: %d+ honorable kills in 5 min"
L.MAP_WORLD_OVERLAYS_LABEL = "Overlord on the world map"
L.SETTINGS_BUTTON_TOOLTIP     = "Open Overlord settings."
L.SETTINGS_OPEN_UNAVAILABLE   = "Settings are not available right now. Use Esc, then Options, then AddOns."
L.SCALE_CURRENT     = "Panel scale: %.1f (range %.1f to %.1f)."
L.SCALE_SET         = "Panel scale set to %.1f."
L.ATTACK            = "Attack!"
L.LOCKED            = "Locked"
L.NEXT_OBJECTIVE_HEADER   = "Next Objective"
L.NEXT_OBJECTIVE_COLLAPSE = "Hide next objective"
L.NEXT_OBJECTIVE_NONE = "No objective available"
L.NEXT_OBJECTIVE_NO_FRONT = "Outside a war front"
-- Outside a war front: one short line for the player's race (faction fallback).
L.HOME_MOTTOS = {
    Human = "Stormwind still stands.",
    Dwarf = "Ironforge endures.",
    Gnome = "Gnomeregan shall rise!",
    NightElf = "Under Elune's gaze.",
    Orc = "Lok'tar ogar!",
    Troll = "Da spirits be watchin'.",
    Scourge = "The Dark Lady watches.",
    Tauren = "The Earth Mother guides.",
    Skyborne = "The song of the winds.",
    Alliance = "For the Alliance!",
    Horde = "For the Horde!",
}
L.NEXT_OBJECTIVE_OUTSIDE_FRONT = "Enter a war front to see your next objective."
L.GUIDE_BAR_LABEL           = "Tutorial"
L.GUIDE_CLOSE               = "Close"
L.GUIDE_TITLE               = "Tutorial"
L.GUIDE_PAGE_INDICATOR      = "Page %d / %d"
L.GUIDE_PREV                = "Previous"
L.GUIDE_NEXT                = "Next"
L.GUIDE_PAGE2_TITLE         = "Captures & resources"

-- Shard (phasing / instance layer ID from NPC GUID)
L.SHARD_TOOLTIP_TITLE          = "Layers"
L.SHARD_TOOLTIP_CURRENT        = "Your layer: %s"
L.SHARD_TOOLTIP_PLAYERS_HEADER = "Players on your layer:"
L.SHARD_TOOLTIP_UNDETECTED     = "No code yet. It comes once you have met another Overlord player here, or when you start a capture."
L.SHARD_TOOLTIP_HINT     = "(yours) in an alert: same layer, proven. A number alone proves nothing. Two different codes can be the same layer: players who have not seen each other there, and are not in one group, keep their own."
L.SHARD_TOOLTIP_GROUP_HEADER = "Your group, layer not proven (may be yours):"
L.SHARD_ALERT_TAG              = " layer #%s"
L.SHARD_ALERT_NAME_TAG         = ", layer #%s"
L.SHARD_ALERT_NAME_TAG_OURS         = ", layer #%s (yours)"

L.ASSAULT_LAUNCHED    = "Assault on %s launched!"
L.CAPTURE_LAUNCHED    = "Capture of %s started!"
L.GO_TO_ZONE          = "Go to %s (%.1f, %.1f) to capture!"
L.ENEMY_CONTROL_MSG   = "%s is under enemy control. Capture prerequisites first."
L.CAPTURE_BLOCKED_RULES = "%s cannot be captured yet (front truce or prerequisites)."
-- 2.0.3: from the truce retirement (Zones.TRUCELESS_FROM) there is no truce to name.
L.CAPTURE_BLOCKED_RULES_NOTRUCE = "%s cannot be captured yet (prerequisites)."
L.ZONE_IS_LOCKED      = "%s is locked."
L.ALREADY_IN_PROGRESS = "%s already in progress..."
L.ZONE_UNDER_CONTROL  = "%s is controlled by %s."

-- === Zones ===
L.CAPTURE_CANCELLED  = "Capture of %s cancelled! Prerequisites lost."
L.CAPTURE_CANCELLED_BY = "Capture of %s cancelled: %s is not yours."
L.ZONE_NOW_AVAILABLE = "%s is now available for capture!"

-- === ZoneControl ===
L.ENTERED_ZONE       = "You entered %s! Capture started!"
L.CAPTURE_NEEDS_PVP = "%s: enable PvP (/pvp) to capture this objective."
L.AUTO_DISMOUNT_CAPTURE_CIRCLE = "You are flying in %s: automatic dismount in %d seconds."
L.AUTO_DISMOUNT_MINE_CIRCLE    = "You are flying in the %s mining circle: automatic dismount in %d seconds."
L.HOLD_TIMER_STARTED = "Hold timer started for %s (%d:%02d). Stay in the zone!"
L.CAPTURE_SYNC_WAITING = "Initial sync pending: capture of %s is temporarily blocked."
L.ZONE_CONTESTED_OUTNUMBER = "%s is contested! Enemies outnumber (%d vs %d)."
L.ZONE_CONTESTED_EVEN      = "%s is contested! Forces are even (%d vs %d)."
L.ZONE_SECURED       = "%s secured! Capture resumes."
L.BACK_IN_ZONE       = "You're back in %s! Capture resumes."
L.LEFT_ZONE          = "You left %s! Progress is decaying..."
L.CAPTURE_LOST       = "Capture of %s lost! Return there to restart."
L.CAPTURE_LOST_HELD = "%s: capture pushed back by defenders you cannot see. It starts again by itself in %d min, or at once when more of you than of them stand on the point."
L.ENEMY_CAPTURE_REVERSED = "Enemy capture of %s reversed! Zone secured."
-- 2.4.0 (ZoneDefense): defenders the capturer cannot see, and a capture on hold.
L.DEFENSE_UNSEEN_ATTACKER = "%s: %s is capturing from where you cannot see them (another layer). Alone, you delay a lone attacker by 1 minute; two or more of you, at least as many as they are, push them back. Defenders reported: %d."
L.DEFENSE_UNSEEN_ATTACKER_INFO = "%s: %s is capturing here and you see no enemy: probably another layer, where you cannot see or stop each other."
L.CAPTURE_UNSEEN_ALLY = "%s: %s is already capturing this point, out of your sight: elsewhere on the point, or on another layer. You follow their timer; your own capture cannot start while theirs runs."
L.CAPTURE_UNSEEN_ENEMY = "%s: %s is capturing this point and you do not see them: out of sight on the point, or on another layer, where you cannot see or stop each other. No capture can start here while theirs runs."
L.CAPTURE_UNSEEN_DEFEND = "%s: %s is capturing this point and you do not see them: out of sight on the point, or on another layer. Your presence counts: alone, you delay a lone attacker by 1 minute; two or more of you, at least as many as they are, push them back."
L.DEFENSE_UNSEEN_DEFENDERS = "%s: %d defenders you cannot see hold this point (another layer). Your capture goes back: be more than they are on the point, in one group."
L.DEFENSE_UNSEEN_DELAY = "%s: a defender you cannot see stands on this point (another layer). Alone, they delay your capture by 1 minute at most; a second member of your group on the point ends the wait."
L.CAPTURE_ON_HOLD_RETAKE = "%s: siege on hold, several points were taken behind it. Retake them, %s first, within %d min: with one missing at most, it resumes where it stood."
L.CAPTURE_TAKEN_BEHIND = "%s: %s was taken behind you. Your capture goes on: send a few players to retake it."
L.FORTRESS_NEEDS_PLAYERS = "%s: a keep needs at least %d players of your faction on it to be captured (%d counted). Form a group or raid so everyone is counted; with fewer, the capture does not start, and one under way falls back."
L.CAPTURE_RELIEVED = "%s: %s left the point, you carry the capture on."
L.CAPTURE_HANDED_ON = "%s: %s carries your capture on."
L.ZONE_CAPTURED_BY   = "%s has been captured by %s!"
L.TOTAL_VICTORY_MSG  = "   TOTAL VICTORY FOR %s!   "
L.TOTAL_VICTORY_FRONT_MSG = "   TOTAL VICTORY FOR %s! Front: %s   "
-- === CombatTracker ===

-- === LeaderboardUI ===
L.LB_TITLE         = "LEADERBOARD"
L.LB_SEARCH_PLACEHOLDER = "Player or guild..."
L.LB_SEARCH_EMPTY = "No matches"
L.LB_SEARCH_WORKING = "Searching..."
L.LB_BUTTON        = "Leaderboard"
L.LB_BUTTON_TOOLTIP = "Open the weekly HK and captures ranking"
L.HOF_BUTTON        = "Hall of Fame"
L.HOF_BUTTON_TOOLTIP = "Open the Hall of Fame: honors, feats and donors"
L.DISCORD_BUTTON = "Discord"
L.DISCORD_BUTTON_TOOLTIP = "Join the Discord server"
L.GUILD_BUTTON = "Guild"
L.GUILD_BUTTON_TOOLTIP = "Open your guild's window: orders, musters, war, challenge, and your kills by enemy guild"
L.DISCORD_POPUP_TITLE = "Join the Discord server"
L.DISCORD_POPUP_HINT = "Open Discord in your browser and paste the invite link below."
L.DISCORD_URL_LABEL = "Discord invite link"
L.DISCORD_POPUP_COPY_HINT = "URL selected: copy (Ctrl+C)"
L.CONTACT_BUTTON = "Contact"
L.CONTACT_BUTTON_TOOLTIP = "Contact the author on X"
L.CONTACT_POPUP_TITLE = "Contact the author"
L.CONTACT_POPUP_HINT = "Open X in your browser and paste the link below."
L.CONTACT_URL_LABEL = "Author's X profile"
L.WEBSITE_BUTTON = "Website"
L.WEBSITE_BUTTON_TOOLTIP = "Open the Overlord website"
L.WEBSITE_POPUP_TITLE = "Overlord website"
L.WEBSITE_POPUP_HINT = "Open your browser and paste the link below."
L.WEBSITE_URL_LABEL = "Website address"
L.HOF_TITLE = "Hall of Fame"
L.HOF_SECTION_EMPTY = "No entries yet."
L.HOF_CAT_GUILD = "Guild honors"
L.HOF_CAT_PLAYER = "Player honors"
L.HOF_CAT_LIFETIME = "Your feats"
L.HOF_PROGRESS_COUNT = "%d / %d"
L.HOF_CAT_ALLIANCE = "Alliance"
L.HOF_CAT_HORDE = "Horde"
L.HOF_CAT_WEEKLY = "Weekly feats"
L.HOF_CAT_DONORS = "Donors"
L.HOF_CAT_BETA = "Beta"
L.HOF_CAT_BETA_WEEK = "Week %d"
L.HOF_DONOR_LINE = "Over 100 gold gifted to the war chest"
L.HOF_POINTS_LABEL = "War front achievement points"
L.HOF_RECENT_TITLE = "Recent feats"
L.HOF_PROGRESS_TITLE = "Progress overview"
L.HOF_PROGRESS_TOTAL = "Honors earned"
L.HOF_SEARCH_NO_RESULTS = "No matching honors."
L.HOF_WEEKLY_PLAYER_RANK_LINE = "Beta week %d, killers: rank %d"
L.HOF_WEEKLY_GUILD_RANK_LINE = "Beta week %d, guilds: rank %d"
L.HOF_WEEKLY_CAPTURE_RANK_LINE = "Beta week %d, captures: rank %d"
L.LB_CAMPAIGN_DATE = "Campaign %s to %s"
L.LB_INFO_ENDS = "Campaign ends in"
L.LB_INFO_RANKED = "Ranked players:"
L.LB_INFO_RANKED_VALUE = "|cFF4488FF%s Alliance|r · |cFFFF4444%s Horde|r"
L.LB_INFO_YOU = "You:"
L.LB_INFO_UNRANKED = "not ranked yet"
L.LB_INFO_NEXT = "%s HK to pass #%d"
L.LB_INFO_FIRST = "You lead the ladder!"
L.LB_RULESET_LABEL = "%s ruleset"
L.LB_RULESET_HOLD = "%s (confirming...)"
L.LB_RULESET_PAUSED = "%s (paused - /reload)"
L.RULESET_NAME_PVP = "PvP"
L.RULESET_NAME_NORMAL = "Normal"
L.RULESET_NAME_RP = "RP"
L.RULESET_NAME_RPPVP = "RP-PvP"
L.RULESET_NAME_HARDCORE = "Hardcore"
L.LB_CACHED_REFRESHING = "Saved ranking · updating…"
L.LB_SYNC_RECEIVING = "Still receiving ranking data…"
L.LB_SYNC_DONE = "Ranking up to date"
L.LB_SYNC_TIP_RECEIVING = "Your ranking is being compared with reachable allied and enemy Overlord players; missing entries arrive little by little."
L.LB_SYNC_TIP_DONE = "Your ranking matches your neighbours'. New kills keep arriving live."
L.LB_SYNC_TIP_PROGRESS = "Step %d of 3 · %s entries received this session"
L.LB_COL_CLASS     = "Class"
L.LB_COL_RACE      = "Race"
L.LB_COL_PLAYER    = "Player"
L.LB_COL_KILLS     = "HK"
L.LB_COL_MEMBERS = "Members"
L.LB_COL_RATING = "Rating"
L.LB_TABLE_PLAYER_KILLS = "Player kills"
L.LB_TABLE_GUILDS = "Guilds"
L.LB_SORT_HINT = "Click to sort by this column."
L.LB_COL_KB = "KB"
L.LB_KB_TIP_TITLE = "Killing blows"
L.LB_KB_TIP_BODY = "The last hit on an enemy player that earned an honorable kill, this week."
L.LB_KB_EMPTY = "No killing blows counted yet this week."
L.LB_RATING_TIP_TITLE = "Guild rating"
L.LB_RATING_TIP_BODY = "This week: 1 point per honorable kill, %d per front point taken by a member, %d per outpost and %d per keep taken by the guild."
L.LB_RATING_ROW_POINTS = "%s points"
L.LB_RATING_ROW_KILLS = "Honorable kills"
L.LB_RATING_ROW_ZONES = "Front points (%d x %d)"
L.LB_RATING_ROW_OUTPOSTS = "Outpost captures (%d x %d)"
L.LB_RATING_ROW_KEEPS = "Keep captures (%d x %d)"
L.LB_TOTAL_FORMAT  = "|cFF4488FFAlliance: %d HK|r  |cFFFF4444Horde: %d HK|r"
L.LB_CAPTURES_ALLIANCE = "Alliance: Captures"
L.LB_CAPTURES_HORDE    = "Horde: Captures"
L.LB_CAPTURES_SCROLL_TOOLTIP = "Mouse wheel to scroll the list"
L.LB_KILLS_SCROLL_TOOLTIP     = "Mouse wheel to scroll the ranking"
L.LB_ROW_GUILD = "Guild: %s"
L.LB_ROW_NO_GUILD = "Guild unknown"
L.LB_GUILD_TIP_SUMMARY = "%d ranked members, %d HK"
L.LB_GUILD_TIP_MORE = "+ %d more"
L.LB_GUILD_TIP_TOTAL = "%d HK"
L.LB_GUILD_TIP_CLICK = "Click: all its members"
L.LB_COL_GUILD                = "Guild"
L.LB_COL_KEEP                 = "Keep"
L.LB_GUILD_EMPTY              = "No ranked guilds yet."
L.LB_GUILD_KEEP_EMPTY         = "No guild holds a keep yet."
L.LB_COL_OUTPOST              = "Outpost"
L.LB_COL_CAPTURES             = "Captures"
L.LB_OUTPOST_EMPTY            = "No outpost captures yet."
L.LB_OUTPOST_CAPTURED_BY      = "Taken by %s"
L.OUTPOST_SHORT               = "Outpost"
L.OUTPOST_LOCH_MODAN_NAME     = "Katrell's Retreat"
L.OUTPOST_ARATHI_NAME         = "Sage's Tower"
L.OUTPOST_DUROTAR_NAME        = "Jaggedswine Farm"
L.OUTPOST_ELWYNN_NAME         = "Thunder Falls"
L.OUTPOST_ASHENVALE_NAME      = "Shobek'Aran"
L.OUTPOST_NEUTRAL             = "Unclaimed"
L.OUTPOST_CAPTURING           = "Capturing…"
L.OUTPOST_NO_GUILD            = "Join a guild to capture."
L.OUTPOST_HOLD_STARTED        = "Capturing %s (%d min)…"
L.OUTPOST_CAPTURE_LOST        = "%s: capture lost."
L.OUTPOST_UNDER_ATTACK        = "%s is under attack!"
L.OUTPOST_CONTESTED_OUTNUMBER = "%s: contested! %d enemies against %d of you, your capture is falling back."
L.OUTPOST_CONTESTED_EVEN      = "%s: contested! %d enemies against %d of you, your capture is frozen."
L.OUTPOST_INDICATOR_TITLE     = "|cFFFFFF00Guild Capture|r"
L.OUTPOST_DEFENSE_TITLE       = "|cFFFFFF00Guild Defense|r"
L.OUTPOST_ON_POINT            = "You are on the outpost point."
L.OUTPOST_ASSAULT_READY       = "Assault available: hold the square for %d min."
L.OUTPOST_PANEL_HELD          = "Held by %s"
L.OUTPOST_CAPTURE_ALERT_FRIENDLY = "%s is now held by guild %s!"
L.OUTPOST_CAPTURE_ALERT_ENEMY    = "%s captured by guild %s (%s)!"
L.OUTPOST_DEFENDER_UNDER_ATTACK = "%s: your guild is under attack (%s)!"
L.OUTPOST_DEFENDER_UNDER_ATTACK_BY = "%s: your guild is under attack by guild %s (%s)!"
L.OUTPOST_ALLIED_UNDER_ATTACK = "%s: allied guild %s is under attack (%s)!"
L.OUTPOST_ENEMY_ASSAULT      = "%s: %s launched an assault!"
L.OUTPOST_ENEMY_ASSAULT_VS   = "%s: %s is assaulting %s!"
L.OUTPOST_ALLY_ASSAULT       = "%s: %s started an assault."
L.OUTPOST_ALLY_ASSAULT_VS    = "%s: %s started an assault on %s."
L.OUTPOST_YIELDED           = "%s: %s started the capture at the same time and goes on alone. You count for it."

-- Repere carte depuis le panel des zones (UI.lua)
L.ZONE_WAYPOINT_BLOCKED = "|cFFFFD100[Overlord]|r Cannot place a pin on this map."
L.ZONE_WAYPOINT_FAIL    = "|cFFFFD100[Overlord]|r Could not create map pin."

-- === MapMarkers ===
L.MAP_AVAILABLE       = "AVAILABLE"
L.MAP_LOCKED          = "LOCKED"
L.MAP_NEUTRAL         = "NEUTRAL"
L.MAP_SYNC_PENDING    = "SYNCING"
L.FRONT_ZONES_HEADER = "%s zones:"
L.TOOLTIP_NO_FRONT    = "Not on a front"
L.DISABLED_IN_INSTANCE    = "Overlord is disabled in instances."
L.MM_NEUTRAL          = "Neutral"
L.ZONE_NEUTRAL        = "Neutral"

-- === ZoneIndicator ===
L.INDICATOR_TITLE = "|cFFFFFF00Capture Zone|r"
L.INDICATOR_CLICK_WAYPOINT = "Left click: set waypoint"
L.IN_THE_ZONE     = "You are in the zone!"
L.INDICATOR_DISMOUNT_TO_CAPTURE = "Dismount."
L.INDICATOR_ENABLE_PVP = "Enable PvP (/pvp)."
L.INDICATOR_STEALTH_TO_CAPTURE   = "Leave stealth to capture."
L.INDICATOR_HUD_DISABLED         = "Return to the capture zone."
L.DISTANCE_FORMAT = "Distance: ~%.0f yards"
L.COORDS_FORMAT   = "Coords: %.1f, %.1f"

-- === Siege (capital timer) ===
L.SIEGE_COOLDOWN_LABEL = "Truce (%s)"
L.MAP_CAPITAL_LABEL = "Capital"
L.FORCES_PRESENT = "%d %s nearby"
L.NOT_IN_WARZONE = "Not in a war zone"

-- === Combat ===

-- === Manual gold bounty ===

-- === Domination ===
L.DOMINATION_LABEL = "Weekly Territory Domination"

-- === Sync ===
L.SYNC_CAPTURED_FRIENDLY = "%s has been captured by %s!"
L.SYNC_CAPTURED_ENEMY    = "%s has been taken by %s!"
L.SYNC_CAPTURED_ENEMY_BY = "%s has been taken by %s (%s)!"
L.SYNC_CATCHUP_ENEMY     = "Catch-up: %s took %s."
L.ENEMY_CAPTURING        = "%s: under attack by %s!"
L.ENEMY_CAPTURING_BY     = "%s: under attack by %s (%s)!"
L.SYNC_REQUESTED        = "Sync requested. You should receive the current state shortly."
L.SYNC_WHISPER_SENT     = "Sync request sent to %s by addon whisper."
L.FACTION_CALL_TOOLTIP_TITLE = "Call faction"
L.FACTION_CALL_BUTTON       = "Call to arms"
L.GENERAL_BUTTON            = "Command"
L.FACTION_CALL_TOOLTIP  = "Opens the war horns. The faction horn sends every ally of your faction running Overlord a raid warning with your front and zone."
L.FACTION_CALL_TOOLTIP_SHARED = "Once every 4 hours for the whole faction: only one herald at a time."
L.FACTION_CALL_TOOLTIP_CD = "Available in %s"
L.FACTION_CALL_COOLDOWN_SHARED = "Faction call on cooldown: an ally called recently (%s remaining)."
L.FACTION_CALL_SENT     = "Faction call sent to every Overlord ally of your faction."
L.FACTION_CALL_RECEIVED = "%s calls the faction: %s (%s)!"
L.FACTION_CALL_RECEIVED_NO_ZONE = "%s calls the faction: %s!"
L.FACTION_CALL_RECEIVED_GENERIC = "%s calls the faction!"
L.GUILD_CALL_TOOLTIP_TITLE = "Call guild"
L.GUILD_CALL_TOOLTIP = "The guild horn sends your guild mates running Overlord a raid warning with your zone and position, anywhere outside instances."
L.GUILD_CALL_TOOLTIP_SHARED = "Once every 10 minutes for the whole guild."
L.GUILD_CALL_COOLDOWN = "Guild call on cooldown: a guild mate called recently (%s remaining)."
L.GUILD_CALL_SENT = "Guild call sent to your guild mates running Overlord."
L.GUILD_CALL_FAILED = "The guild call could not be sent."
L.GUILD_CALL_NO_GUILD = "You are not in a guild."
L.GUILD_CALL_RECEIVED = "%s calls the guild to arms: %s!"
L.GUILD_CALL_RECEIVED_GENERIC = "%s calls the guild to arms!"
L.CORNER_WIDGET_LABEL = "Corner widget"
L.CORNER_WIDGET_TOOLTIP = "A small Overlord button you can drag anywhere. Hover it to see the guild table and the Recent activity; click it to open Overlord."
L.CORNER_WIDGET_NO_GUILDS = "No guild ranked yet this week."
L.CORNER_WIDGET_QUIET = "No fighting in the last 5 minutes."
L.CORNER_WIDGET_HINT = "Click: open Overlord. Drag: move."
L.ARENA_TIP_TITLE = "Gurubashi Arena"
L.ARENA_TIP_BODY = "Free-for-all: any guild takes it from any other, your own faction included. Hold the pit 5 minutes with nobody from outside your guild alive in it. Not counted in the guild rating. Kills made in the arena count in no ranking."
L.ARENA_COL_GUILDS = "Guilds this week"
L.ARENA_COL_WHEN = "When"
L.ARENA_COL_TAKEN = "Taken by (from)"
-- 2.8.1: War Room, My Guild, watched sites, personal feats.
L.WR_TITLE = "War Room"
L.WR_TAB_WARROOM = "War Room"
L.WR_TAB_MYGUILD = "My Guild"
L.WR_UNCLAIMED = "Unclaimed"
L.WR_FEATURED = "Open Front (+1 Platinum/HK)"
L.WR_WATCH_ON = "Watching alerts for %s."
L.WR_WATCH_OFF = "Stopped watching alerts for %s."
L.WR_WATCHED_COUNT = "Watched: %d"
L.WR_ARENA_NAME = "Gurubashi Arena"
L.WR_NO_GUILD = "Join a guild to see its objectives, holdings, members and rivals."
L.WR_RANK_FIRST = "#1 this week!"
L.WR_RANK_UNRANKED = "Unranked"
L.WR_GAP_KILLS = "+%s HK to pass %s (#%d)"
L.WR_HOLDINGS_HEADER = "Guild Holdings"
L.WR_NO_HOLDINGS = "No keep, outpost or arena held right now."
L.WR_TOP_MEMBERS_HEADER = "Top Weekly Contributors"
L.WR_NO_MEMBERS = "No weekly member activity synced yet."
L.WR_HK_SHORT = "HK"
L.WR_WATCH_UNKNOWN = "Unknown site \"%s\". Sites: %s"
L.WR_ERR_INSTANCE = "Not available in instances and battlegrounds."
L.WR_BUTTON_LABEL = "War Room"
L.WR_BUTTON_TIP = "Open the War Room: threats, openings, this week's victories and the city leaders (/ov war)."
L.WR_ARENA_WATCH_ALERT = "[Watched] %s (%s) took the Gurubashi Arena!"
L.WR_THREATS = "Threats"
L.WR_CHANCES = "Openings"
L.WR_NO_THREATS = "No enemy capture under way."
L.WR_NO_CHANCES = "No quiet front to attack right now."
L.WR_CHANCES_WAIT = "Quiet fronts show after your first 5 minutes online."
L.WR_TO_FINISH = "to finish %d%%"
L.WR_CHANCE_COUNT = "Points %d · Sites %d"
L.WR_SITES_COUNT = "Sites %d"
L.WR_TIP_FRONT = "Front: %s"
L.WR_TIP_ATTACKER = "Attacker: %s"
L.WR_TIP_HOLDER = "Holder: %s"
L.WR_TIP_PROGRESS = "Capture: %d%%"
L.WR_TIP_POINTS = "Points you can attack: %d"
L.WR_TIP_SITES = "Keeps and outposts not held by your faction: %d"
L.WR_TIP_QUIET = "No fighting on this front in the last 5 minutes."
L.WR_CLICK_FRONT = "Click: show this front in the panel and on the map. Right-click: PvP Groups."
L.WR_CLICK_SITE = "Click: set a waypoint on this site. Right-click: PvP Groups."
L.WR_ASSAULT_LEFT = "Points before the assault: %s - %s"
L.WR_ASSAULT_OPEN = "%s can assault %s"
L.WR_ASSAULT_LIVE = "%s assaults %s (%d%%)"
L.WR_CAPITAL_HELD = "%s holds %s"
L.WR_WINS = "Wins: %s - %s"
L.WR_FIGHTING = "%d HK (5 min)"
L.WR_VICTORY_TIP = "A front is won by holding every other point, then taking the enemy capital, from 60 minutes after the front opens. The front line then moves towards the enemy city."
L.WR_RANKS_SUMMARY = "HK #%s · Rating #%s (%s pts)"
L.WR_KILLS_LINE = "Total: %s HK"
L.WR_OBJ_PASS = "To pass %s (#%d): keep x%d, outpost x%d or point x%d"
L.WR_OBJ_THREAT = "%s (#%d) passes you with: keep x%d, outpost x%d or point x%d"
L.WR_OBJ_TOP = "First in the guild rating this week!"
L.WR_VS_HEADER = "Guild against guild (this week)"
L.WR_VS_TOOK = "Taken"
L.WR_VS_LOST = "Lost"
L.WR_NO_VS = "No site changed hands between your guild and another this week."
L.WR_HOURS_HEADER = "Busy hours (sites taken this week, your time)"
L.WR_HOURS_TIP = "%d:00: %d taken, %d from your guild"
L.WR_NO_HOURS = "No keep or outpost taken this week yet."
L.WR_WATCH_MENU = "Watched sites: capture alerts anywhere"
L.WR_WATCH_TIP = "Click: choose the sites you watch. Their capture alerts reach you wherever you are."
L.HELP_WARROOM = "|cFFFFFF00/ov war|r, |cFFFFFF00/ov myguild|r: War Room and the guild window; |cFFFFFF00/ov watch <site>|r: watch a keep, outpost or the arena"
L.FEAT_UNLOCKED_CHAT = "Feat unlocked: %s (+%d pts)"
L.FEAT_TITLE_FRONTS_3 = "Front Scout"
L.FEAT_SUB_FRONTS_3 = "Capture a point on 3 different war fronts."
L.FEAT_TITLE_FRONTS_6 = "Front Veteran"
L.FEAT_SUB_FRONTS_6 = "Capture a point on 6 different war fronts."
L.FEAT_TITLE_FRONTS_8 = "Front Conqueror"
L.FEAT_SUB_FRONTS_8 = "Capture a point on 8 different war fronts."
L.FEAT_TITLE_NEMESIS_1 = "Bounty Claimed"
L.FEAT_SUB_NEMESIS_1 = "Land 1 killing blow on an enemy Nemesis."
L.FEAT_TITLE_NEMESIS_10 = "Nemesis Hunter"
L.FEAT_SUB_NEMESIS_10 = "Land 10 killing blows on enemy Nemeses."
L.FEAT_TITLE_NEMESIS_50 = "Scourge of Legends"
L.FEAT_SUB_NEMESIS_50 = "Land 50 killing blows on enemy Nemeses."
L.FEAT_TITLE_CAPTOR_1 = "Watchful Eye"
L.FEAT_SUB_CAPTOR_1 = "Spot 1 enemy capturer on your layer."
L.FEAT_TITLE_CAPTOR_15 = "Bane of Capturers"
L.FEAT_SUB_CAPTOR_15 = "Spot 15 enemy capturers on your layer."
L.FEAT_TITLE_ARENA_1 = "Pit Contender"
L.FEAT_SUB_ARENA_1 = "Capture the Gurubashi Arena for your guild."
L.FEAT_TITLE_ARENA_5 = "Pit Champion"
L.FEAT_SUB_ARENA_5 = "Capture the Gurubashi Arena 5 times."
L.FEAT_TITLE_ARENA_25 = "King of the Pit"
L.FEAT_SUB_ARENA_25 = "Capture the Gurubashi Arena 25 times."
L.FEAT_TITLE_SITES_5 = "Outpost Raider"
L.FEAT_SUB_SITES_5 = "Capture 5 guild keeps or outposts."
L.FEAT_TITLE_KEEPS_5 = "Siege Master"
L.FEAT_SUB_KEEPS_5 = "Capture all 5 Guild Keeps at least once."
L.FEAT_TITLE_GENERAL_CLAIM = "Warlord's Banner"
L.FEAT_SUB_GENERAL_CLAIM = "Take command as your faction's General."
L.FEAT_TITLE_GENERAL_SLAY = "Generalslayer"
L.FEAT_SUB_GENERAL_SLAY = "Land the killing blow on an enemy General."
L.FEAT_TITLE_MINER_100 = "Prospector"
L.FEAT_SUB_MINER_100 = "Harvest 100 Platinum in contested mines."
L.FEAT_TITLE_MINER_1000 = "Master Miner"
L.FEAT_SUB_MINER_1000 = "Harvest 1,000 Platinum in contested mines."
L.ARENA_EMPTY = "Nobody has taken the arena this week."
L.ARENA_HELD_BY = "%s: held by %s for %s"
L.ARENA_MINUTES = "%d min"
L.ARENA_NEED_GUILD = "Gurubashi Arena: join a guild to take it."
L.ARENA_ALREADY_OURS = "Your guild holds the Gurubashi Arena."
L.ARENA_CONTESTED = "Gurubashi Arena: a player outside your guild is in the pit, the capture is paused."
L.ARENA_HOLD_START = "Gurubashi Arena: hold the pit for %s to take it."
L.ARENA_HOLD_LEFT = "Gurubashi Arena: %s left."
L.ARENA_TAKEN = "Gurubashi Arena taken for your guild!"
L.ARENA_TAKEN_BY_US = "%s took the Gurubashi Arena for your guild."
L.ARENA_TAKEN_FROM_US = "%s (%s) took the Gurubashi Arena from your guild."
L.LB_COL_HELD_BY = "Held by"
L.LB_SITE_FREE = "Unclaimed"
L.ARENA_UNCLAIMED = "Unclaimed"
L.LB_SITE_HELD_BY = "Held by %s"
L.LB_SITE_WEEK = "Captures this week"
L.GUILD_KILL_ALERT_ENABLED_LABEL = "Enemy guild raid alerts"
L.GUILD_KILL_ALERT_ENABLED_TOOLTIP = "Warns in chat when an enemy guild gets 50+ HK with 5+ members within 5 minutes."
L.GUILD_KILL_ALERT = "Guild %s: %d+ HK by %d+ members%s!"
L.GUILD_KILL_ALERT_FRONT = "Guild %s: %d+ HK by %d+ members in %s%s!"
L.GUILD_KILL_DIAG_HEADER = "Enemy guild raid alert: %s, threshold %d HK and %d members in 5 min."
L.GUILD_KILL_ALLY_ALERT = "Allied guild %s on a rampage: %d+ HK by %d+ members%s!"
L.GUILD_KILL_ALLY_ALERT_FRONT = "Allied guild %s on a rampage: %d+ HK by %d+ members in %s%s!"
L.GUILD_KILL_ALLY_ENABLED_LABEL = "Allied guild rampages"
L.GUILD_KILL_ALLY_ENABLED_TOOLTIP = "Shows in chat, in green, when a guild of your faction gets 50+ HK with 5+ members within 5 minutes (at most once every 10 minutes per guild)."
L.GUILD_KILL_DIAG_ALLY = "Allied guild rampages: %s."
L.GUILD_KILL_DIAG_EMPTY = "No guild HK received in the last 5 minutes."
L.GUILD_KILL_DIAG_ROW = "%s (%s): %d HK, %d members"
L.GUILD_KILL_HELP = "/ov guildkills [on || off || allies on || allies off || test]"
L.HELP_GUILD_KILLS = "|cFFFFFF00/ov guildkills [on || off || allies on || allies off || test]|r: Enemy guild raid alert, allied guild rampages"
L.FACTION_CALL_NO_ONLINE  = "No online allies of your faction found in the community."
L.FACTION_CALL_COMBAT     = "Cannot call faction during combat lockdown."
L.FACTION_CALL_NOT_IN_FRONT = "You must be on an active war front."
L.FACTION_CALL_TOOLTIP_NOT_IN_FRONT = "Available only on an active war front."
L.GENERAL_TOOLTIP_TITLE_ALLIANCE = "Alliance General"
L.GENERAL_TOOLTIP_TITLE_HORDE = "Horde General"
L.GENERAL_TOOLTIP = "Assume command. Your icon guides all allies on the war map. One general per banner."
L.GENERAL_TOOLTIP_RELEASE = "Click again to relinquish command."
L.GENERAL_ASSUMED_SELF = "You are the Alliance General on |cFFFFD100%s|r. The banner follows your steps."
L.GENERAL_ASSUMED_SELF_HORDE = "You are the Horde General on |cFFFFD100%s|r. The banner follows your steps."
L.GENERAL_RELEASED_SELF = "You have relinquished command of the banner."
L.GENERAL_SLOT_TAKEN = "General |cFFFFD100%s|r already leads the banner."
L.GENERAL_NOT_LEADER = "Only the group or raid leader may assume this role."
L.GENERAL_NOT_ON_FRONT = "You must be on an active war front."
L.GENERAL_COMBAT = "Command cannot be assumed during combat."
L.GENERAL_INSTANCE = "Command is unavailable inside instances."
L.GENERAL_RECEIVED = "%s assumes command on |cFFFFD100%s|r!"
L.GENERAL_MAP_TOOLTIP = "General: %s"
L.GENERAL_ENEMY_MAP_TOOLTIP = "Enemy general: %s"
L.GENERAL_FALLEN = "General %s has fallen! Slain by %s."
L.GENERAL_COUNTERPART_SLAIN = "Enemy general %s has been slain by %s!"
L.GENERAL_ENEMY_ASSUMED = "Enemy general %s leads the banner on |cFFFFD100%s|r!"
L.GENERAL_SHARD_UNKNOWN = "Shard different or unknown."
L.VERSION_OUTDATED      = "A newer version (%s) is available. Please update!"
L.POPUP_OK = "Understood"
L.POPUP_WELCOME_TITLE_ALLIANCE = "For the Alliance"
L.POPUP_WELCOME_TITLE_HORDE    = "For the Horde"
L.POPUP_WELCOME_BODY           = "Welcome to the battlefield, |cFFFFD100%s|r.\n\nHead to a |cFFFFD100|Haddon:Overlord:panel|hwar front|h|r and read the |cFFFFD100tutorial|r (|cFFFFD100Tutorial|r button of the Overlord panel, opened with the minimap button or |cFFFFD100/ov show|r)."
L.POPUP_WELCOME_NAME_FALLBACK  = "Champion"
L.POPUP_WELCOME_GUIDE_BTN      = "Open tutorial"
L.POPUP_UPDATE_FOREVER_1000_TITLE = "Overlord Forever"
L.POPUP_UPDATE_FOREVER_1000_BODY  = "|cFFFFD100The war is open:|r every honorable kill in the open world counts on the Overlord leaderboard, at any level.\n\n|cFFFFFFFFThe war fronts|r\n• |cFFFFD100Arathi Highlands|r, |cFFFFD100Loch Modan|r, |cFFFFD100Durotar|r, |cFFFFD100Ashenvale|r, |cFFFFD100Elwynn Forest|r, |cFFFFD100Redridge Mountains|r and |cFFFFD100Hillsbrad Foothills|r.\n• Open world only: raids, dungeons and battlegrounds stay excluded.\n\nA |cFFFFD100guild outpost|r awaits on each war front."
L.FEATURED_FRONT_ACTIVITY_TITLE      = "Recent activity (Last 5 min)"
L.FEATURED_FRONT_ACTIVITY_DASH       = "..."
L.FEATURED_FRONT_ACTIVITY_JUST_NOW   = "just now"
L.FEATURED_FRONT_ACTIVITY_MIN_AGO    = "%d min ago"
L.FEATURED_FRONT_ACTIVITY_KILLS      = "%d+ HK"
L.FEATURED_FRONT_ACTIVITY_KILL_ONE    = "1+ HK"
L.FEATURED_FRONT_ACTIVITY_CAPTURE_ONE = "1+ capture"
L.FEATURED_FRONT_ACTIVITY_CAPTURES    = "%d+ captures"
L.SPOOF_DETECTED        = "Modified addon detected from %s: phantom captures blocked and reverted."

-- === Anti-farming ===
L.FARM_KILL_DETECTED  = "Kill farming suppressed: %s -> %s (%d+ kills in 5 min, stats not counted)."

-- === Export ===
L.EXPORT_CLOSE          = "Close"
L.FOREVER_FEATURE_UNAVAILABLE = "Unavailable on Overlord Forever."
-- poolTag = FR | EU | US | UNKNOWN (pool communaute Overlord / export Check PvP, pas la langue du royaume)
-- Format : poolTag, campaignId, startDate, endDate

-- === Mines / Gold ===
L.MINE_AZURELODE        = "Azurelode Mine"
L.MINE_DARROW           = "Darrow Hill"
L.MINE_ELEMGORGE        = "Elemgorge Mine"
L.MINE_STONESSPLINTER   = "Stonesplinter Mine"
L.MINE_JASPERLODE       = "Jasperlode Mine"
L.GOLD_COUNTER          = "Platinum: %d / %d"
L.GOLD_HEADER_TIP       = "Earn platinum inside the marked circles. Hillsbrad Foothills: Azurelode Mine and Darrow Hill. Silverpine Forest: Elemgorge Mine. Loch Modan: Stonesplinter Mine. Elwynn Forest: Jasperlode Mine."
-- GOLD_FULL, GOLD_REINFORCE_*, GOLD_BARRICADE_* : numeriques via ApplyGoldLocaleStrings() (Ressources init)
L.GOLD_NODE_BONUS       = "+%d platinum (mining node)"
-- Texte flottant au-dessus du personnage (gain passif dans le cercle mine)
L.GOLD_FCT_GAIN         = "+%d platinum"
L.GOLD_NOT_ENOUGH       = "Not enough platinum (requires %d)."
L.GOLD_REINFORCE        = "Attack"

-- Guild Keep
L.GUILD_KEEP_STONETALON     = "Camp Aparaje"
L.GUILD_KEEP_WETLANDS       = "Menethil Keep"
L.GUILD_KEEP_BADLANDS       = "Angor Fortress"
L.GUILD_KEEP_CROSSROADS     = "Savanna Bastion"
L.GUILD_KEEP_MULGORE        = "Prairie Keep"
L.GUILD_KEEP_NEUTRAL        = "Unclaimed"
L.GUILD_KEEP_CAPTURING      = "Capturing…"
L.GOLD_BARRICADE        = "Reinforce"
L.ENEMY_MINING_HORDE     = "Alert! The Horde is mining: %s!"
L.ENEMY_MINING_ALLIANCE  = "Alert! The Alliance is mining: %s!"
L.MINE_NEEDS_PVP        = "%s: enable PvP (/pvp) to mine here."
L.MINE_TOOLTIP          = "Platinum mine: stand inside the circle to earn platinum."
L.MINE_ENTERED          = "You entered %s. Platinum mining started."
L.MINE_LEFT             = "You left %s. Platinum mining stopped."
L.MINE_STOCK            = "Mine reserves: %d / %d"
L.MINE_DEPLETED         = "%s is depleted. Reserves will refill over time."
L.CATCHUP_PHASE         = "Catch-up experience detected: Overlord is inactive in this phase."
L.CATCHUP_MAP_BANNER    = "Catch-up phase: Overlord inactive"


-- ================================================================
-- FRANCAIS (frFR): Surcharge automatique pour les clients FR
-- ================================================================
if Overlord.IsFrenchLocale() then

L.CAPTURE_ALERT_SUBZONE_IN_REGION = "%s (%s)"

L.ZONE_NAMES = {
    stromgarde = "Donjon de Stromgarde",
    faldir     = "Crique de Faldir",
    witherbark = "Fanécorce",
    goshek     = "Ferme de Go'Shek",
    dabyrie    = "Ferme des Dabyrie",
    refuge     = "Refuge de l'Ornière",
    highperch  = "Viaduc de Thandol",
    newstead   = "Mur de Thoradin",
    hammerfell = "Trépas-d'Orgrim",
    argorok    = "Cercle de lien occidental",
    loch_alliance_capital = "Thelsamar",
    loch_horde_capital = "Bastion des Mo'grosh",
    loch_valley_of_kings = "Vallée des rois",
    loch_south_gate_pass = "Passage de la porte Sud",
    loch_silver_stream_mine = "Mine du Ru d'argent",
    loch_algaz_post = "Poste d'Algaz",
    loch_farstrider_lodge = "Retraite des Pérégrins",
    loch_ironband = "Excavations de Baguefer",
    loch_the_loch = "Le Loch",
    loch_stonewrought_dam = "Barrage de Formepierre",
    durotar_tiragarde_keep = "Donjon de Tiragarde",
    durotar_alliance_fleet = "Combe des Kolkar",
    durotar_senjin_village = "Village de Sen'jin",
    durotar_razor_hill = "Tranchecolline",
    durotar_deadeye_shore = "Rivage de Deadeye",
    durotar_southfury = "Fleuve Furie-du-Sud",
    durotar_spirit_rock = "Vallée des épreuves",
    durotar_thunder_ridge = "Falaises du Tonnerre",
    durotar_drygulch_ravine = "Ravin asséché",
    durotar_dranosh_blockade = "Abords d’Orgrimmar",
    elwynn_westbrook = "Garnison du ruisseau de l'ouest",
    elwynn_goldshire = "Comté-de-l'Or",
    elwynn_tower_of_azora = "Tour d'Azora",
    elwynn_ridgepoint = "Tour de la Crête",
    elwynn_mirror_lake = "Lac de Cristal",
    elwynn_fargodeep = "Mine de Fargodeep",
    elwynn_jerods_landing = "Le Débarcadère de Jerod",
    elwynn_stone_cairn = "Lac du Cairn",
    elwynn_eastvale = "Camp de bûcherons du Val d'est",
    elwynn_invasion_camp = "Avancée Blackrock",
    ash_astranaar = "Astranaar",
    ash_iris_lake = "Lac Iris",
    ash_raynewood = "Retraite de Raynebois",
    ash_night_run = "Défilé de la nuit",
    ash_bloodtooth_camp = "Camp de Dent-rouge",
    ash_silverwind = "Refuge de Vent-argent",
    ash_mystral_lake = "Lac Mystral",
    ash_fallen_sky_lake = "Lac Tombeciel",
    ash_dor_danil = "Refuge de Dor'Danil",
    ash_splintertree = "Poste de Bois-brisé",
    ash_maestra = "Poste de Maestra",
    ash_zoram_strand = "Rivage de Zoram",
    ash_darkshore_road = "Route de Sombrivage",
    ash_aessina = "Sanctuaire d'Aessina",
    ash_stardust = "Ruines de Poussière-d'étoile",
}

L.FRONT_ARATHI_NAME = "Hautes-terres d'Arathi"
L.FRONT_LOCH_MODAN_NAME = "Loch Modan"
L.FRONT_DUROTAR_NAME = "Durotar"
L.FRONT_ELWYNN_NAME = "Forêt d'Elwynn"
L.FRONT_ARATHI_DROPDOWN = "Arathi"
L.FRONT_LOCH_MODAN_DROPDOWN = "Loch Modan"
L.FRONT_DUROTAR_DROPDOWN = "Durotar"
L.FRONT_ELWYNN_DROPDOWN = "Elwynn"
L.FRONT_ASHENVALE_NAME = "Orneval"
L.FRONT_ASHENVALE_DROPDOWN = "Orneval"

L.THE_HORDE    = "la Horde"
L.THE_ALLIANCE = "l'Alliance"

L.VICTORY_FACTION_HORDE    = "LA HORDE"
L.VICTORY_FACTION_ALLIANCE = "L'ALLIANCE"

L.DATE_FORMAT = "%d/%m/%Y"

-- Core
L.WEEKLY_RESET    = "Nouvelle semaine ! La campagne repart à zéro."
L.MODULE_ERROR    = "Erreur module %s : %s"
L.ADDON_LOADED    = "v%s chargé. |cFFFFFF00/ov help|r pour les commandes."
L.SYNC_LOGIN_WAIT = "Synchronisation des zones en cours... La carte se mettra à jour sous peu."
L.RULESET_MISMATCH_RELOAD = "Overlord est en pause pour cette session : les règles de ton royaume n'étaient pas encore connues à son chargement. Tape /reload pour jouer dans la bonne campagne."
L.ALL_ZONES_RESET = "Toutes les zones ont été réinitialisées !"
L.FRONT_TRUCE_ENDED_KEPT = "%s : la trêve est terminée. La capitale conquise le reste tant que sa faction ne l'a pas reprise."
L.FRONT_CAPITAL_LIBERATED = "Capitale libérée : %s (%s) !"

-- Commands
L.HELP_HEADER   = "|cFF00FF00========== Overlord : Commandes ==========|r"
L.HELP_SHOW     = "|cFFFFFF00/ov show|r : Affiche l'interface"
L.HELP_HIDE     = "|cFFFFFF00/ov hide|r : Cache l'interface"
L.HELP_TOGGLE   = "|cFFFFFF00/ov toggle|r : Bascule l'interface"
L.HELP_STATUS   = "|cFFFFFF00/ov status|r : Affiche l'état de toutes les zones"
L.HELP_ZONES    = "|cFFFFFF00/ov zones|r : Affiche les zones disponibles avec coordonnées"
L.HELP_WHERE    = "|cFFFFFF00/ov where|r : Bascule l'indicateur de zone"
L.HELP_START    = "|cFFFFFF00/ov start <zone>|r : Démarre la capture d'une zone"
L.HELP_LB       = "|cFFFFFF00/ov lb|r : Affiche le classement"
L.HELP_SYNC     = "|cFFFFFF00/ov sync [Joueur-Royaume]|r : Demande la sync (chuchotement à la cible ou groupe/raid/communauté)"
L.HELP_SCALE    = "|cFFFFFF00/ov scale [0.8-1.2]|r : Échelle du panneau (aussi : Échap > Options > AddOns > Overlord)"
L.DOM_DEBUG_HEADER = "Domination hebdomadaire :"
L.DOM_DEBUG_COUNTS = "A : %d victoires / H : %d victoires | barre : %s / %s"
L.HELP_GUIDE    = "|cFFFFFF00/ov guide|r : Guide visuel rapide"
L.HELP_FOOTER   = "|cFF00FF00=============================================|r"

L.STATUS_HEADER      = "|cFF00FF00========== Overlord : Statut ==========|r"
L.STATUS_IN_PROGRESS = "EN COURS (%d:%02d maintien)"
L.STATUS_AVAILABLE   = "DISPONIBLE"
L.STATUS_LOCKED      = "VERROUILLÉE"
L.STATUS_TOTAL       = "Total : %d/%d zones (%d%%)"
L.STATUS_FOOTER      = "|cFF00FF00=============================================|r"

L.NOT_INITIALIZED  = "L'addon n'est pas encore initialisé."
L.USAGE_START      = "Usage : /ov start <zone>"
L.ZONE_UNKNOWN     = "Zone inconnue : %s"
L.ZONE_NOT_AVAILABLE = "%s n'est pas disponible !"
L.MUST_BE_IN_ZONE  = "Vous devez être dans %s pour lancer la capture ! (%.1f, %.1f)"
L.UNKNOWN_COMMAND  = "Commande inconnue : %s"
L.HELP_HINT        = "Tapez /ov help pour voir les commandes disponibles."
L.POS_RESET        = "Position du panneau réinitialisée."

-- UI
L.CONTROL_ZONES     = "ZONES DE CONTRÔLE"
L.HOLD_LABEL        = "Maintien"
L.UI_CONTESTED      = "CONTESTÉ"
L.UI_PAUSED         = "EN PAUSE : hors zone, minuteur décroît"
L.UI_UNSEEN_DELAY = "ATTENTE : défenseur hors de vue, 1 min au plus"
L.UI_ENEMY_CAPTURING = "ENNEMI CAPTURE %s : contestez la zone !"
L.UI_ENEMY_CAPTURING_UNSEEN = "ENNEMI CAPTURE %s : hors de vue, peut-être un autre layer"
L.UI_ALLY_CAPTURING_UNSEEN = "Allié en capture, hors de vue : peut-être un autre layer"
L.ACTION_SHORTCUT_LABEL = "Raccourci de barre d’action"
L.ACTION_SHORTCUT_TOOLTIP = "Place l’icône Overlord sur le curseur : cliquez sur un emplacement de barre d’action pour l’y déposer."
L.ACTION_SHORTCUT_COMBAT = "Impossible de créer le raccourci de barre d’action pendant un combat."
L.ACTION_SHORTCUT_FAILED = "Impossible de créer ou prendre le raccourci. Vérifiez que vous êtes hors combat, puis réessayez."
L.UI_SCALE_LABEL    = "Échelle du panneau"
L.UI_SCALE_TOOLTIP  = "Taille du panneau principal et du classement. Vous pouvez aussi utiliser |cffffffff/ov scale|r."
L.NOTIFICATION_CHAT_LABEL = "Messages Overlord"
L.NOTIFICATION_CHAT_TOOLTIP = "Onglet de discussion où s’affichent les alertes et messages Overlord."
L.NOTIFICATION_CHAT_DEFAULT = "Discussion principale (défaut)"
L.CHAT_TAB_LABEL = "Onglet Overlord"
L.CHAT_TAB_BUTTON = "Créer l’onglet"
L.CHAT_TAB_TOOLTIP = "Crée un onglet de discussion « Overlord » et y envoie les messages Overlord. Déplacez-le, masquez-le ou fermez-le comme n’importe quel onglet."
L.CHAT_TAB_READY = "Les messages Overlord s’affichent maintenant dans cet onglet."
L.CHAT_TAB_RELOAD = "Tapez /reload une fois pour éviter des erreurs de discussion."
L.CHAT_TAB_FAILED = "Aucun onglet de discussion libre. Fermez-en un, puis réessayez."
L.ACTION_SHORTCUT_BUTTON = "Prendre"
L.SETTINGS_SECTION_GENERAL = "Général"
L.SETTINGS_SECTION_CHAT = "Discussion"
L.SETTINGS_SECTION_MAP = "Carte et minicarte"
L.SETTINGS_SECTION_HUD = "Panneaux à l’écran"
L.UI_FRONT_SELECT = "Front (liste)"
L.UI_FRONT_PICKER_TOOLTIP = "Choisir quelles zones afficher. Le minuteur de capture et le combat restent liés à la carte où vous combattez."
L.UI_FRONT_READONLY_TOOLTIP = "Vous consultez un autre front ou vous n’êtes pas en zone de guerre. Les clics ne lancent pas de capture ; les repères utilisent la carte du front choisi."
L.UI_CAPTURE_READONLY = "Lecture seule : rendez-vous sur ce front en monde ouvert pour capturer depuis cette liste."
L.MAP_OVERLAY_OPACITY_LABEL   = "Opacité des captures (carte)"
L.MAP_OVERLAY_OPACITY_TOOLTIP = "Transparence des cercles de capture sur la |cffffffffcarte du monde|r uniquement. Une valeur plus basse laisse mieux voir le détail de la carte en dessous.\nN’affecte pas la minicarte (voir Opacité des captures (minicarte)) ni les cercles des mines de platine."
L.MINIMAP_OVERLAY_OPACITY_LABEL   = "Opacité des captures (minicarte)"
L.MINIMAP_OVERLAY_OPACITY_TOOLTIP = "Transparence des cercles de capture sur la |cffffffffminicarte|r. Une valeur plus basse laisse mieux voir le détail de la carte en dessous.\nN’affecte pas la carte du monde, les icônes de fort ni les cercles des mines de platine."
L.MAP_ICON_OPACITY_LABEL = "Opacité des icônes (carte)"
L.MAP_ICON_OPACITY_TOOLTIP = "Transparence des icônes de points de capture, forteresses et avant-postes sur la |cffffffffcarte du monde|r. Une valeur basse laisse voir les marqueurs de quête dans les villes. À 0, elles sont masquées."
L.MAP_ICON_SCALE_LABEL = "Taille des icônes (carte)"
L.MAP_ICON_SCALE_TOOLTIP = "Taille des icônes de capitales, points de capture, forteresses et avant-postes sur la |cffffffffcarte du monde|r."
L.MINIMAP_BUTTON_LABEL          = "Bouton de la minicarte"
L.MINIMAP_BUTTON_TOOLTIP        = "Affiche le bouton Overlord autour de la minicarte. Activez cette option pour le faire réapparaître ; les gestionnaires de boutons de la minicarte peuvent le ranger dans leur propre menu."
L.MINIMAP_CAPTURE_ZONES_LABEL   = "Icônes de la minicarte"
L.MINIMAP_CAPTURE_ZONES_TOOLTIP = "Affiche les icônes Overlord sur la |cffffffffminicarte|r : cercles de capture, généraux, mines, forts de guilde et avant-postes. Le survol de la souris traverse les icônes jusqu'au suivi chasseur et nourriture. Désactivez pour toutes les masquer (la grande carte garde ses propres réglages)."
L.MAP_PATH_OPACITY_LABEL      = "Opacité des pointillés (carte)"
L.MAP_PATH_OPACITY_TOOLTIP    = "Opacité des |cfffffffflignes pointillées|r entre les zones sur la carte du monde (1 = discret, 3 = très visible)."
L.SETTINGS_TOGGLE_ON          = "Activé"
L.SETTINGS_TOGGLE_OFF         = "Désactivé"
L.AUTO_WAYPOINT_LABEL         = "Repère automatique d'objectif"
L.AUTO_WAYPOINT_TOOLTIP       = "Place le repère Blizzard sur le prochain objectif disponible. Si vous retirez ou remplacez ce repère, Overlord attend le prochain objectif avant de le reposer. Le repère est retiré quand l'objectif n'est plus valide."
L.SOUND_ENABLED_LABEL         = "Sons Overlord"
L.SOUND_ENABLED_TOOLTIP       = "Coupe tous les sons d'Overlord (alertes, cor de guerre, captures, panneaux, buff platine, etc.)."
L.SETTINGS_BUTTON             = "Options"
L.NET_HEALTH_TITLE = "Réseau Overlord"
L.NET_HEALTH_OK = "Tout va bien"
L.NET_HEALTH_WARN = "À surveiller"
L.NET_HEALTH_BAD = "Problème"
L.NET_HEALTH_HINT = "Tapez /ov network pour le détail."
L.MW_ALERT = "Némésis à proximité : %s (#%d %s, %d VH cette semaine) !"
L.MW_ALERTS_LABEL = "Alertes Némésis"
L.MW_ALERTS_TOOLTIP = "Crâne sur la barre de nom des cinq meilleurs tueurs ennemis de la semaine, et alerte dans le chat quand l'un d'eux est proche."
L.HONORABLE_KILLS_CONFIRM = "+%d victoires honorables : Total : %d"
L.KILL_CHAT_LABEL = "Ligne de chat à chaque victoire honorable"
L.KILL_CHAT_TOOLTIP = "Affiche « +N victoires honorables : Total » dans le chat à chaque victoire honorable. Désactivé par défaut."
L.ALERT_SCOPE_LABEL = "Alertes de capture"
L.ALERT_SCOPE_TOOLTIP = "D'où viennent les alertes de capture, d'avant-poste et de mine que vous recevez : de la zone où vous êtes (par défaut), de votre continent ou du monde entier. Les forts et avant-postes de votre guilde, les carnages, les appels aux armes et les victoires totales vous parviennent toujours."
L.ALERT_SCOPE_ZONE = "Ma zone"
L.ALERT_SCOPE_CONTINENT = "Mon continent"
L.ALERT_SCOPE_WORLD = "Le monde entier"
L.OTHER_GUILD_SITE_ALERTS_LABEL = "Alertes des forts et avant-postes des autres guildes"
L.OTHER_GUILD_SITE_ALERTS_TOOLTIP = "Désactivé : les assauts, défenses et prises de forts et d'avant-postes ne sont annoncés que si votre guilde est concernée. Activé : ceux de toutes les guildes aussi, dans la portée choisie dans « Alertes de capture »."
L.PLATINUM_TEXT_LABEL = "Gains de platine flottants"
L.PLATINUM_TEXT_TOOLTIP = "Le texte « +1 platine » qui monte au-dessus de votre personnage à chaque gain de platine (mines, victimes). Désactivé par défaut ; votre platine est compté dans tous les cas."
-- 2.7.0: the Layers window (LayerJumper.lua).
L.LJ_TITLE = "Layers"
L.LJ_GO = "Rejoindre un layer"
L.LJ_EXPLAIN_GO = "Cliquez sur Rejoindre au bout de la ligne d'une capture, d'une bataille ou d'un carnage de guilde, dans le chat ou dans les listes ci-dessus. Dans l'activité récente, un lieu à 10 victoires honorables ou plus a le même bouton. Overlord demande une place dans son groupe à un allié qui est là-bas ; quand c'est un ennemi qui capture, il demande à un allié qui voit cet ennemi à l'écran. Overlord accepte l'invitation pour vous quand elle répond à votre clic. Le jeu vous déplace ensuite, tout de suite ou après une attente : hors combat, son bouton d'actualisation le fait immédiatement, et un message à l'écran vous le rappelle. Une fois déplacé, vous quittez le groupe automatiquement et vous restez sur le layer (pour l'assaut de votre faction sur un fort ou un avant-poste, vous restez dans le groupe). Passez la souris sur un lieu pour lire qui y a été entendu."
L.LJ_EXPLAIN_LEND = "Activé par défaut ; la case est dans les Outils et dans les options. Quand vous êtes seul, un allié qui veut rejoindre une capture ou une bataille sur votre layer est invité dans votre groupe sans clic, et le quitte automatiquement une fois déplacé. Si vous menez votre propre groupe ou attendez dans une file, personne n'entre sans vous : le chat vous donne son nom, et vous cliquez pour l'inviter. Il arrive que le jeu vous déplace, vous, sur son layer. Jamais en instance."
L.LJ_EXPLAIN_RAID = "Désactivé par défaut. Quand vous êtes chef ou assistant d'un raid, les alliés qui veulent rejoindre votre layer sont invités sans clic, 10 à la fois au plus tant qu'il reste des places, et partent automatiquement une fois déplacés. Demande « Prêter mon layer »."
L.LJ_CODES = "Les codes de layer"
L.LJ_EXPLAIN_CODES = "Le jeu cache les numéros de layer. Overlord donne donc aux layers ses propres codes, par exemple OL37 : les joueurs qui se voient, ou qui sont dans le même groupe, finissent par partager le même. Une alerte donne le code de celui qui capture ou attaque ; le vôtre est en haut à gauche du panneau Overlord, et il peut changer. Quand une alerte ajoute (le tien), la capture est sur votre layer : c'est prouvé. Un autre code ne prouve rien, et le même numéro sans (le tien) non plus."
L.LJ_EXPLAIN_SPOT = "Capteur repéré : quand le jeu vous montre un ennemi qui capture un point de votre front, Overlord met la bannière de sa faction à côté de sa barre de nom et vous le dit dans le chat. Le voir est la preuve la plus sûre : il est sur votre layer."
L.CAPTOR_SPOTTED = "Capteur repéré : %s (%s) est en vue, sur ton layer."
L.LJ_YOUR_LAYER = "Votre layer : %s"
L.LJ_CLICK_HINT = "Clic : captures et batailles du moment, comment rejoindre un layer et prêter le vôtre"
L.LJ_YOURS = "(le tien)"
L.LJ_LAYER_UNKNOWN = "inconnu"
L.LJ_ERR_INSTANCE = "Indisponible en instance et en champ de bataille."
L.CHAT_BADGES_LABEL = "Insignes de rang dans le chat"
L.CHAT_BADGES_TOOLTIP = "L'insigne des cinq plus hauts rangs Overlord à gauche du nom d'un tel joueur dans le chat. Jamais sur les chuchotements."
L.FIGHT_ALERTS_LABEL = "Alertes de grande bataille"
L.FIGHT_ALERTS_TOOLTIP = "Une ligne de chat quand un combat atteint 100 victoires honorables ou plus en 5 minutes sur un front ou dans une zone, partout dans le monde ; redite seulement s'il double (200, 500, 1000…)."
L.GROUP_ALERTS_LABEL = "Alertes de groupe JcJ"
L.GROUP_ALERTS_TOOLTIP = "Une ligne de chat quand un joueur de votre faction lance un groupe JcJ que vous pouvez rejoindre, avec un lien pour s'inscrire. Une ligne toutes les 5 minutes au plus."
L.JOIN_LAYERS_LABEL = "Prêter mon layer"
L.JOIN_LAYERS_TOOLTIP = "Un allié qui veut rejoindre une capture ou une bataille sur votre layer est invité dans votre groupe sans clic, et le quitte une fois déplacé. Seulement quand vous êtes seul, jamais en instance ni en file d'attente. Il arrive que le jeu vous déplace, vous, sur son layer."
L.JOIN_RAID_LABEL = "Ouvrir mon raid aux demandes de layer"
L.JOIN_RAID_TOOLTIP = "Quand vous êtes chef ou assistant d'un raid, les alliés qui veulent rejoindre votre layer sont invités sans clic, 10 à la fois au plus tant qu'il reste des places. Ils partent automatiquement une fois déplacés. Demande « Prêter mon layer ». Jamais en instance ni en file de champ de bataille."
L.FIGHT_ALERT = "Bataille à %s : %d+ victoires honorables en 5 min"
L.MAP_WORLD_OVERLAYS_LABEL = "Overlord sur la carte du monde"
L.SETTINGS_BUTTON_TOOLTIP     = "Ouvre les options Overlord."
L.SETTINGS_OPEN_UNAVAILABLE   = "Les options ne sont pas disponibles pour le moment. Utilisez Échap, puis Options, puis AddOns."
L.SCALE_CURRENT     = "Échelle du panneau : %.1f (plage de %.1f à %.1f)."
L.SCALE_SET         = "Échelle du panneau : %.1f."
L.ATTACK            = "Attaquer !"
L.NEXT_OBJECTIVE_HEADER   = "Prochain objectif"
L.NEXT_OBJECTIVE_COLLAPSE = "Masquer le prochain objectif"
L.NEXT_OBJECTIVE_NONE = "Aucun objectif disponible"
L.NEXT_OBJECTIVE_NO_FRONT = "Hors d’un front de guerre"
-- Outside a war front: one short line for the player's race (faction fallback).
L.HOME_MOTTOS = {
    Human = "Hurlevent tient bon.",
    Dwarf = "Forgefer ne plie jamais.",
    Gnome = "Gnomeregan renaîtra !",
    NightElf = "Sous le regard d'Elune.",
    Orc = "Lok'tar ogar !",
    Troll = "Les esprits veillent, mon.",
    Scourge = "La Dame noire veille.",
    Tauren = "La Terre-mère guide.",
    Skyborne = "Le chant des vents.",
    Alliance = "Pour l'Alliance !",
    Horde = "Pour la Horde !",
}
L.NEXT_OBJECTIVE_OUTSIDE_FRONT = "Rejoignez un front pour voir votre prochain objectif."
L.GUIDE_BAR_LABEL           = "Tutoriel"
L.GUIDE_CLOSE               = "Fermer"
L.GUIDE_TITLE               = "Tutoriel"
L.GUIDE_PAGE_INDICATOR      = "Page %d / %d"
L.GUIDE_PREV                = "Précédent"
L.GUIDE_NEXT                = "Suivant"
L.GUIDE_PAGE2_TITLE         = "Captures et ressources"
L.LOCKED            = "Verrouillée"

-- Shard (phasing / identifiant de couche via GUID PNJ)
L.SHARD_TOOLTIP_TITLE          = "Layers"
L.SHARD_TOOLTIP_CURRENT        = "Votre layer : %s"
L.SHARD_TOOLTIP_PLAYERS_HEADER = "Joueurs sur votre layer :"
L.SHARD_TOOLTIP_UNDETECTED     = "Pas encore de code. Il arrive quand vous avez croisé un autre joueur Overlord ici, ou quand vous commencez une capture."
L.SHARD_TOOLTIP_HINT     = "(le tien) dans une alerte : même layer, prouvé. Un numéro seul ne prouve rien. Deux codes différents peuvent être le même layer : les joueurs qui ne s'y sont pas vus, et ne sont pas dans le même groupe, gardent chacun le leur."
L.SHARD_TOOLTIP_GROUP_HEADER = "Votre groupe, layer non prouvé (peut-être le vôtre) :"
L.SHARD_ALERT_TAG              = " layer #%s"
L.SHARD_ALERT_NAME_TAG         = ", layer #%s"
L.SHARD_ALERT_NAME_TAG_OURS         = ", layer #%s (le tien)"

L.ASSAULT_LAUNCHED    = "Assaut sur %s lancé !"
L.CAPTURE_LAUNCHED    = "Capture de %s lancée !"
L.GO_TO_ZONE          = "Rendez-vous à %s (%.1f, %.1f) pour capturer !"
L.ENEMY_CONTROL_MSG   = "%s est sous contrôle ennemi. Capturez les prérequis d'abord."
L.CAPTURE_BLOCKED_RULES = "%s ne peut pas être capturée maintenant (trêve du front ou prérequis)."
-- 2.0.3: from the truce retirement (Zones.TRUCELESS_FROM) there is no truce to name.
L.CAPTURE_BLOCKED_RULES_NOTRUCE = "%s ne peut pas être capturée maintenant (prérequis)."
L.ZONE_IS_LOCKED      = "%s : zone verrouillée."
L.ALREADY_IN_PROGRESS = "%s déjà en cours..."
L.ZONE_UNDER_CONTROL  = "%s est sous le contrôle de %s."

-- Zones
L.CAPTURE_CANCELLED  = "Capture de %s annulée ! Prérequis perdus."
L.CAPTURE_CANCELLED_BY = "Capture de %s annulée : %s n'est pas à vous."
L.ZONE_NOW_AVAILABLE = "%s est maintenant disponible à la capture !"

-- ZoneControl
L.ENTERED_ZONE       = "Vous êtes entré dans %s ! Capture démarrée !"
L.CAPTURE_NEEDS_PVP = "%s : activez le JcJ (/pvp) pour capturer cet objectif."
L.AUTO_DISMOUNT_CAPTURE_CIRCLE = "Vous volez dans %s : démontage automatique dans %d secondes."
L.AUTO_DISMOUNT_MINE_CIRCLE    = "Vous volez dans le cercle de la mine %s : démontage automatique dans %d secondes."
L.HOLD_TIMER_STARTED = "Minuteur de maintien démarré pour %s (%d:%02d). Restez dans la zone !"
L.CAPTURE_SYNC_WAITING = "Synchronisation initiale en cours : capture de %s temporairement bloquée."
L.ZONE_CONTESTED_OUTNUMBER = "%s : zone contestée ! Ennemis en surnombre (%d vs %d)."
L.ZONE_CONTESTED_EVEN      = "%s : zone contestée ! Effectifs à égalité (%d vs %d)."
L.ZONE_SECURED       = "%s : zone sécurisée ! La capture reprend."
L.BACK_IN_ZONE       = "Vous êtes de retour dans %s ! Capture reprend."
L.LEFT_ZONE          = "Vous avez quitté %s ! La progression se perd..."
L.CAPTURE_LOST       = "Capture de %s perdue ! Retournez-y pour recommencer."
L.CAPTURE_LOST_HELD = "%s : capture repoussée par des défenseurs que vous ne voyez pas. Elle repart toute seule dans %d min, ou tout de suite si vous êtes plus nombreux qu'eux sur le point."
L.ENEMY_CAPTURE_REVERSED = "Capture ennemie de %s annulée ! Zone sécurisée."
-- 2.4.0 (ZoneDefense): defenders the capturer cannot see, and a capture on hold.
L.DEFENSE_UNSEEN_ATTACKER = "%s : %s capture depuis un endroit où vous ne le voyez pas (autre layer). Seul, vous retardez d'une minute un attaquant seul ; à deux ou plus, et au moins aussi nombreux qu'eux, vous les faites reculer. Défenseurs signalés : %d."
L.DEFENSE_UNSEEN_ATTACKER_INFO = "%s : %s capture ici et vous ne voyez aucun ennemi : sans doute un autre layer, où vous ne pouvez ni vous voir ni vous arrêter."
L.CAPTURE_UNSEEN_ALLY = "%s : %s capture déjà ce point, hors de votre vue : ailleurs sur le point, ou sur un autre layer. Vous suivez son minuteur ; votre propre capture ne peut pas démarrer tant que la sienne tourne."
L.CAPTURE_UNSEEN_ENEMY = "%s : %s capture ce point et vous ne le voyez pas : hors de vue sur le point, ou sur un autre layer, où vous ne pouvez ni vous voir ni vous arrêter. Aucune capture ne peut démarrer ici tant que la sienne tourne."
L.CAPTURE_UNSEEN_DEFEND = "%s : %s capture ce point et vous ne le voyez pas : hors de vue sur le point, ou sur un autre layer. Votre présence compte : seul, vous retardez d'une minute un attaquant seul ; à deux ou plus, et au moins aussi nombreux qu'eux, vous faites reculer sa capture."
L.DEFENSE_UNSEEN_DEFENDERS = "%s : %d défenseurs que vous ne voyez pas tiennent ce point (autre layer). Votre capture recule : soyez plus nombreux qu'eux sur le point, dans un même groupe."
L.DEFENSE_UNSEEN_DELAY = "%s : un défenseur que vous ne voyez pas se tient sur ce point (autre layer). Seul, il retarde votre capture d'une minute au plus ; un deuxième membre de votre groupe sur le point met fin à l'attente."
L.CAPTURE_ON_HOLD_RETAKE = "%s : siège en pause, plusieurs points ont été pris derrière lui. Reprenez-les, %s d'abord, dans les %d min : s'il n'en manque plus qu'un, il repart là où il en était."
L.CAPTURE_TAKEN_BEHIND = "%s : %s a été pris derrière vous. Votre capture continue : envoyez quelques joueurs le reprendre."
L.FORTRESS_NEEDS_PLAYERS = "%s : il faut au moins %d joueurs de votre faction sur un fort pour le capturer (%d comptés). Formez un groupe ou un raid pour être tous comptés ; en dessous, la capture ne démarre pas, et celle en cours redescend."
L.CAPTURE_RELIEVED = "%s : %s a quitté le point, vous poursuivez la capture."
L.CAPTURE_HANDED_ON = "%s : %s poursuit votre capture."
L.ZONE_CAPTURED_BY   = "%s : capture par %s !"
L.TOTAL_VICTORY_MSG  = "   VICTOIRE TOTALE DE %s !   "
L.TOTAL_VICTORY_FRONT_MSG = "   VICTOIRE TOTALE DE %s ! Front : %s   "
-- CombatTracker

-- LeaderboardUI
L.LB_TITLE         = "CLASSEMENT"
L.LB_SEARCH_PLACEHOLDER = "Joueur ou guilde..."
L.LB_SEARCH_EMPTY = "Aucun résultat"
L.LB_SEARCH_WORKING = "Recherche..."
L.LB_BUTTON        = "Classement"
L.LB_BUTTON_TOOLTIP = "Ouvrir le classement VH et captures de la semaine"
L.HOF_BUTTON        = "Hall of Fame"
L.HOF_BUTTON_TOOLTIP = "Ouvrir le Panthéon : hommages, exploits et donateurs"
L.DISCORD_BUTTON = "Discord"
L.DISCORD_BUTTON_TOOLTIP = "Rejoindre le serveur Discord"
L.GUILD_BUTTON = "Guilde"
L.GUILD_BUTTON_TOOLTIP = "Ouvrir la fenêtre de guilde : ordres, rassemblements, guerre, défi, et tes victimes par guilde ennemie"
L.DISCORD_POPUP_TITLE = "Rejoindre le serveur Discord"
L.DISCORD_POPUP_HINT = "Ouvrez Discord dans votre navigateur et collez le lien d'invitation ci-dessous."
L.DISCORD_URL_LABEL = "Lien d'invitation Discord"
L.DISCORD_POPUP_COPY_HINT = "Adresse sélectionnée : copier (Ctrl+C)"
L.CONTACT_BUTTON = "Contact"
L.CONTACT_BUTTON_TOOLTIP = "Contacter l'auteur sur X"
L.CONTACT_POPUP_TITLE = "Contacter l'auteur"
L.CONTACT_POPUP_HINT = "Ouvrez X dans votre navigateur et collez le lien ci-dessous."
L.CONTACT_URL_LABEL = "Profil X de l'auteur"
L.WEBSITE_BUTTON = "Site internet"
L.WEBSITE_BUTTON_TOOLTIP = "Ouvrir le site d'Overlord"
L.WEBSITE_POPUP_TITLE = "Site d'Overlord"
L.WEBSITE_POPUP_HINT = "Ouvrez votre navigateur et collez le lien ci-dessous."
L.WEBSITE_URL_LABEL = "Adresse du site"
L.HOF_TITLE = "Hall of Fame"
L.HOF_SECTION_EMPTY = "Aucune entrée pour le moment."
L.HOF_CAT_GUILD = "Hommages de guilde"
L.HOF_CAT_PLAYER = "Hommages joueurs"
L.HOF_CAT_LIFETIME = "Vos exploits"
L.HOF_PROGRESS_COUNT = "%d / %d"
L.HOF_CAT_ALLIANCE = "Alliance"
L.HOF_CAT_HORDE = "Horde"
L.HOF_CAT_WEEKLY = "Exploits hebdo"
L.HOF_CAT_DONORS = "Donateurs"
L.HOF_CAT_BETA = "Bêta"
L.HOF_CAT_BETA_WEEK = "Semaine %d"
L.HOF_DONOR_LINE = "Plus de 100 pièces d'or versées au trésor de guerre"
L.HOF_POINTS_LABEL = "Points de hauts faits des fronts"
L.HOF_RECENT_TITLE = "Hauts faits récents"
L.HOF_PROGRESS_TITLE = "Aperçu de la progression"
L.HOF_PROGRESS_TOTAL = "Hommages obtenus"
L.HOF_SEARCH_NO_RESULTS = "Aucun hommage correspondant."
L.HOF_WEEKLY_PLAYER_RANK_LINE = "Bêta semaine %d, tueurs : rang %d"
L.HOF_WEEKLY_GUILD_RANK_LINE = "Bêta semaine %d, guildes : rang %d"
L.HOF_WEEKLY_CAPTURE_RANK_LINE = "Bêta semaine %d, captures : rang %d"
L.LB_CAMPAIGN_DATE = "Campagne du %s au %s"
L.LB_INFO_ENDS = "Fin de la campagne dans"
L.LB_INFO_RANKED = "Joueurs classés :"
L.LB_INFO_RANKED_VALUE = "|cFF4488FF%s Alliance|r · |cFFFF4444%s Horde|r"
L.LB_INFO_YOU = "Vous :"
L.LB_INFO_UNRANKED = "pas encore classé"
L.LB_INFO_NEXT = "encore %s VH pour passer #%d"
L.LB_INFO_FIRST = "Vous êtes en tête du classement !"
L.LB_RULESET_LABEL = "Campagne %s"
L.LB_RULESET_HOLD = "%s (confirmation...)"
L.LB_RULESET_PAUSED = "%s (en pause - /reload)"
L.RULESET_NAME_PVP = "JcJ"
L.RULESET_NAME_NORMAL = "Normal"
L.RULESET_NAME_RP = "RP"
L.RULESET_NAME_RPPVP = "JdR JcJ"
L.RULESET_NAME_HARDCORE = "Hardcore"
L.LB_CACHED_REFRESHING = "Classement en mémoire · actualisation…"
L.LB_SYNC_RECEIVING = "Réception des données du classement…"
L.LB_SYNC_DONE = "Classement à jour"
L.LB_SYNC_TIP_RECEIVING = "Votre classement est comparé à celui des joueurs Overlord alliés et ennemis joignables ; les entrées manquantes arrivent petit à petit."
L.LB_SYNC_TIP_DONE = "Votre classement correspond à celui de vos voisins. Les nouvelles victoires arrivent en direct."
L.LB_SYNC_TIP_PROGRESS = "Étape %d sur 3 · %s entrées reçues cette session"
L.LB_COL_CLASS     = "Classe"
L.LB_COL_RACE      = "Race"
L.LB_COL_PLAYER    = "Joueur"
L.LB_COL_KILLS     = "VH"
L.LB_COL_MEMBERS = "Membres"
L.LB_COL_RATING = "Cote"
L.LB_TABLE_PLAYER_KILLS = "Victoires des joueurs"
L.LB_TABLE_GUILDS = "Guildes"
L.LB_SORT_HINT = "Cliquer pour trier sur cette colonne."
L.LB_COL_KB = "CF"
L.LB_KB_TIP_TITLE = "Coups fatals"
L.LB_KB_TIP_BODY = "Le dernier coup porté à un joueur ennemi qui a rapporté une victoire honorable, cette semaine."
L.LB_KB_EMPTY = "Aucun coup fatal compté cette semaine pour l'instant."
L.LB_RATING_TIP_TITLE = "Cote des guildes"
L.LB_RATING_TIP_BODY = "Cette semaine : 1 point par victoire honorable, %d par point du front pris par un membre, %d par avant-poste et %d par fort pris par la guilde."
L.LB_RATING_ROW_POINTS = "%s points"
L.LB_RATING_ROW_KILLS = "Victoires honorables"
L.LB_RATING_ROW_ZONES = "Points du front (%d x %d)"
L.LB_RATING_ROW_OUTPOSTS = "Captures d'avant-postes (%d x %d)"
L.LB_RATING_ROW_KEEPS = "Captures de forts (%d x %d)"
L.LB_TOTAL_FORMAT  = "|cFF4488FFAlliance : %d VH|r  |cFFFF4444Horde : %d VH|r"
L.LB_CAPTURES_ALLIANCE = "Alliance: Captures"
L.LB_CAPTURES_HORDE    = "Horde: Captures"
L.LB_CAPTURES_SCROLL_TOOLTIP = "Molette : faire défiler la liste"
L.LB_KILLS_SCROLL_TOOLTIP     = "Molette : faire défiler le classement"
L.LB_ROW_GUILD = "Guilde : %s"
L.LB_ROW_NO_GUILD = "Guilde inconnue"
L.LB_GUILD_TIP_SUMMARY = "%d membres classés, %d VH"
L.LB_GUILD_TIP_MORE = "+ %d autres"
L.LB_GUILD_TIP_TOTAL = "%d VH"
L.LB_GUILD_TIP_CLICK = "Clic : tous ses membres"
L.LB_COL_GUILD                = "Guilde"
L.LB_COL_KEEP                 = "Fort"
L.LB_GUILD_EMPTY              = "Aucune guilde classée pour l'instant."
L.LB_GUILD_KEEP_EMPTY         = "Aucune guilde ne tient de fort."
L.LB_COL_OUTPOST              = "Avant-poste"
L.LB_COL_CAPTURES             = "Captures"
L.LB_OUTPOST_EMPTY            = "Aucune capture d'avant-poste pour l'instant."
L.LB_OUTPOST_CAPTURED_BY      = "Pris par %s"
L.OUTPOST_SHORT               = "Avant-poste"
L.OUTPOST_LOCH_MODAN_NAME     = "Retraite de Katrell"
L.OUTPOST_ARATHI_NAME         = "Tour de Sage"
L.OUTPOST_DUROTAR_NAME        = "Ferme Rêche-pourceau"
L.OUTPOST_ELWYNN_NAME         = "Chutes du Tonnerre"
L.OUTPOST_ASHENVALE_NAME      = "Shobek'Aran"
L.OUTPOST_NEUTRAL             = "Non revendiqué"
L.OUTPOST_CAPTURING           = "Capture en cours…"
L.OUTPOST_NO_GUILD            = "Rejoignez une guilde pour pouvoir capturer."
L.OUTPOST_HOLD_STARTED        = "Capture de %s (%d min)…"
L.OUTPOST_CAPTURE_LOST        = "%s : capture perdue."
L.OUTPOST_UNDER_ATTACK        = "%s : attaque ennemie !"
L.OUTPOST_CONTESTED_OUTNUMBER = "%s : capture contestée ! %d ennemis contre %d des vôtres, votre capture recule."
L.OUTPOST_CONTESTED_EVEN      = "%s : capture contestée ! %d ennemis contre %d des vôtres, votre capture est figée."
L.OUTPOST_INDICATOR_TITLE     = "|cFFFFFF00Capture de guilde|r"
L.OUTPOST_DEFENSE_TITLE       = "|cFFFFFF00Défense de guilde|r"
L.OUTPOST_ON_POINT            = "Vous êtes dans le carré de l'avant-poste."
L.OUTPOST_ASSAULT_READY       = "Assaut possible : tenez le carré %d min."
L.OUTPOST_PANEL_HELD          = "Tenu par %s"
L.OUTPOST_CAPTURE_ALERT_FRIENDLY = "%s : désormais aux mains de la guilde %s !"
L.OUTPOST_CAPTURE_ALERT_ENEMY    = "%s : capture par la guilde %s (%s) !"
L.OUTPOST_DEFENDER_UNDER_ATTACK = "%s : votre guilde est attaquée (%s) !"
L.OUTPOST_DEFENDER_UNDER_ATTACK_BY = "%s : votre guilde est attaquée par la guilde %s (%s) !"
L.OUTPOST_ALLIED_UNDER_ATTACK = "%s : la guilde alliée %s est attaquée (%s) !"
L.OUTPOST_ENEMY_ASSAULT      = "%s : %s a lancé un assaut !"
L.OUTPOST_ENEMY_ASSAULT_VS   = "%s : %s assaille %s !"
L.OUTPOST_ALLY_ASSAULT       = "%s : %s a lancé un assaut."
L.OUTPOST_ALLY_ASSAULT_VS    = "%s : %s a lancé un assaut sur %s."
L.OUTPOST_YIELDED           = "%s : %s a lancé la capture en même temps et continue seule. Vous comptez pour elle."

L.POPUP_OK = "Compris"
L.POPUP_WELCOME_TITLE_ALLIANCE = "Pour l'Alliance"
L.POPUP_WELCOME_TITLE_HORDE    = "Pour la Horde"
L.POPUP_WELCOME_BODY           = "Bienvenue sur le champ de bataille, |cFFFFD100%s|r.\n\nRendez-vous sur un |cFFFFD100|Haddon:Overlord:panel|hfront|h|r et parcourez le |cFFFFD100tutoriel|r (bouton |cFFFFD100Tutoriel|r du panneau Overlord, ouvert par le bouton de la minicarte ou |cFFFFD100/ov show|r)."
L.POPUP_WELCOME_NAME_FALLBACK  = "Champion"
L.POPUP_WELCOME_GUIDE_BTN      = "Ouvrir le tutoriel"
L.POPUP_UPDATE_FOREVER_1000_TITLE = "Overlord Forever"
L.POPUP_UPDATE_FOREVER_1000_BODY  = "|cFFFFD100La guerre est ouverte :|r chaque victoire honorable en monde ouvert compte au classement Overlord, à tout niveau.\n\n|cFFFFFFFFLes fronts de guerre|r\n• |cFFFFD100Hautes-terres d'Arathi|r, |cFFFFD100Loch Modan|r, |cFFFFD100Durotar|r, |cFFFFD100Orneval|r, |cFFFFD100forêt d'Elwynn|r, |cFFFFD100Les Carmines|r et |cFFFFD100contreforts de Hautebrande|r.\n• Monde ouvert uniquement : raids, donjons et champs de bataille restent exclus.\n\nUn |cFFFFD100avant-poste de guilde|r vous attend sur chaque front de guerre."
L.FEATURED_FRONT_ACTIVITY_TITLE      = "Activité récente (5 dernières min)"
L.FEATURED_FRONT_ACTIVITY_DASH       = "..."
L.FEATURED_FRONT_ACTIVITY_JUST_NOW   = "à l'instant"
L.FEATURED_FRONT_ACTIVITY_MIN_AGO    = "il y a %d min"
L.FEATURED_FRONT_ACTIVITY_KILLS      = "%d+ VH"
L.FEATURED_FRONT_ACTIVITY_KILL_ONE    = "1+ VH"
L.FEATURED_FRONT_ACTIVITY_CAPTURE_ONE = "1+ capture"
L.FEATURED_FRONT_ACTIVITY_CAPTURES    = "%d+ captures"

L.ZONE_WAYPOINT_BLOCKED = "|cFFFFD100[Overlord]|r Impossible de placer un repère sur cette carte."
L.ZONE_WAYPOINT_FAIL    = "|cFFFFD100[Overlord]|r Échec de création du repère."

-- MapMarkers
L.MAP_AVAILABLE       = "DISPONIBLE"
L.MAP_LOCKED          = "VERROUILLÉE"
L.MAP_NEUTRAL         = "NEUTRE"
L.MAP_SYNC_PENDING    = "SYNC"
L.FRONT_ZONES_HEADER = "Zones de %s :"
L.TOOLTIP_NO_FRONT    = "Hors d'un front"
L.DISABLED_IN_INSTANCE    = "Overlord est désactivé en instance."
L.MM_NEUTRAL          = "Neutre"
L.ZONE_NEUTRAL        = "Neutre"

-- ZoneIndicator
L.INDICATOR_TITLE = "|cFFFFFF00Zone de capture|r"
L.INDICATOR_CLICK_WAYPOINT = "Clic gauche : placer un repère"
L.IN_THE_ZONE     = "Vous êtes dans la zone !"
L.INDICATOR_DISMOUNT_TO_CAPTURE = "Descendez de votre monture."
L.INDICATOR_ENABLE_PVP = "Activez le JcJ (/pvp)."
L.INDICATOR_STEALTH_TO_CAPTURE   = "Sortez du furtif pour capturer."
L.INDICATOR_HUD_DISABLED         = "Revenez dans la zone de capture."
L.DISTANCE_FORMAT = "Distance : ~%.0f m"
L.COORDS_FORMAT   = "Coords : %.1f, %.1f"

-- Siege (timer capitale)
L.SIEGE_COOLDOWN_LABEL = "Trêve (%s)"
L.MAP_CAPITAL_LABEL = "Capitale"
L.FORCES_PRESENT = "%d %s à proximité"
L.NOT_IN_WARZONE = "Pas dans une zone de guerre"

-- Combat

-- Contrats manuels (or reel)

-- Domination
L.DOMINATION_LABEL = "Domination des territoires cette semaine"

-- Sync
L.SYNC_CAPTURED_FRIENDLY = "%s : capture par %s !"
L.SYNC_CAPTURED_ENEMY    = "%s : capture par %s !"
L.SYNC_CAPTURED_ENEMY_BY = "%s : capture par %s (%s) !"
L.SYNC_CATCHUP_ENEMY     = "Rattrapage : %s a pris %s."
L.ENEMY_CAPTURING        = "%s : attaque par %s !"
L.ENEMY_CAPTURING_BY     = "%s : attaque par %s (%s) !"
L.SYNC_REQUESTED        = "Sync demandée. Vous devriez recevoir l'état à jour sous peu."
L.SYNC_WHISPER_SENT     = "Demande de sync envoyée par chuchotement d'addon à %s."
L.FACTION_CALL_TOOLTIP_TITLE = "Appeler la faction"
L.FACTION_CALL_BUTTON       = "Appel aux armes"
L.GENERAL_BUTTON            = "Commander"
L.FACTION_CALL_TOOLTIP  = "Ouvre les cors de guerre. Le cor de la faction envoie à tous les alliés de votre faction qui ont Overlord un avertissement de raid avec votre front et votre zone."
L.FACTION_CALL_TOOLTIP_SHARED = "Une fois toutes les 4 heures pour toute la faction : un seul héraut à la fois."
L.FACTION_CALL_TOOLTIP_CD = "Disponible dans %s"
L.FACTION_CALL_COOLDOWN_SHARED = "Appel en recharge : un allié vient d'appeler (%s restant)."
L.FACTION_CALL_SENT     = "Appel envoyé à tous les alliés Overlord de votre faction."
L.FACTION_CALL_RECEIVED = "%s appelle la faction : %s (%s) !"
L.FACTION_CALL_RECEIVED_NO_ZONE = "%s appelle la faction : %s !"
L.FACTION_CALL_RECEIVED_GENERIC = "%s appelle la faction !"
L.GUILD_CALL_TOOLTIP_TITLE = "Appeler la guilde"
L.GUILD_CALL_TOOLTIP = "Le cor de la guilde envoie aux membres de votre guilde qui ont Overlord un avertissement de raid avec votre zone et votre position, partout hors instance."
L.GUILD_CALL_TOOLTIP_SHARED = "Une fois toutes les 10 minutes pour toute la guilde."
L.GUILD_CALL_COOLDOWN = "Appel de guilde en recharge : un membre vient d'appeler (%s restant)."
L.GUILD_CALL_SENT = "Appel envoyé aux membres de votre guilde qui ont Overlord."
L.GUILD_CALL_FAILED = "L'appel de guilde n'a pas pu partir."
L.GUILD_CALL_NO_GUILD = "Vous n'êtes pas dans une guilde."
L.GUILD_CALL_RECEIVED = "%s appelle la guilde aux armes : %s !"
L.GUILD_CALL_RECEIVED_GENERIC = "%s appelle la guilde aux armes !"
L.CORNER_WIDGET_LABEL = "Widget de coin"
L.CORNER_WIDGET_TOOLTIP = "Un petit bouton Overlord à placer où vous voulez. Survolez-le pour voir le tableau des guildes et l'activité récente ; cliquez pour ouvrir Overlord."
L.CORNER_WIDGET_NO_GUILDS = "Aucune guilde classée cette semaine."
L.CORNER_WIDGET_QUIET = "Aucun combat ces 5 dernières minutes."
L.CORNER_WIDGET_HINT = "Clic : ouvrir Overlord. Glisser : déplacer."
L.ARENA_TIP_TITLE = "Arène de Gurubashi"
L.ARENA_TIP_BODY = "JcJ libre : n'importe quelle guilde la prend à n'importe quelle autre, même de sa faction. Tenez la fosse 5 minutes sans aucun joueur vivant extérieur à votre guilde dedans. Ne compte pas dans la cote des guildes. Les kills faits dans l'arène ne comptent dans aucun classement."
L.ARENA_COL_GUILDS = "Guildes cette semaine"
L.ARENA_COL_WHEN = "Quand"
L.ARENA_COL_TAKEN = "Prise par (à)"
-- 2.8.1: War Room, My Guild, watched sites, personal feats.
L.WR_TITLE = "Salle de Guerre"
L.WR_TAB_WARROOM = "Salle de Guerre"
L.WR_TAB_MYGUILD = "Ma Guilde"
L.WR_UNCLAIMED = "Neutre"
L.WR_FEATURED = "Front ouvert (+1 Platine/VH)"
L.WR_WATCH_ON = "Surveillance activée pour %s."
L.WR_WATCH_OFF = "Surveillance désactivée pour %s."
L.WR_WATCHED_COUNT = "Surveillés : %d"
L.WR_ARENA_NAME = "Arène de Gurubashi"
L.WR_NO_GUILD = "Rejoignez une guilde pour voir ses objectifs, ses sites, ses membres et ses rivaux."
L.WR_RANK_FIRST = "#1 cette semaine !"
L.WR_RANK_UNRANKED = "Non classée"
L.WR_GAP_KILLS = "+%s VH pour dépasser %s (#%d)"
L.WR_HOLDINGS_HEADER = "Sites détenus"
L.WR_NO_HOLDINGS = "Aucun fort, avant-poste ou arène détenu actuellement."
L.WR_TOP_MEMBERS_HEADER = "Top Contributeurs (semaine)"
L.WR_NO_MEMBERS = "Aucune activité hebdomadaire synchronisée."
L.WR_HK_SHORT = "VH"
L.WR_WATCH_UNKNOWN = "Site inconnu « %s ». Sites : %s"
L.WR_ERR_INSTANCE = "Indisponible en instance et champ de bataille."
L.WR_BUTTON_LABEL = "Salle de Guerre"
L.WR_BUTTON_TIP = "Ouvrir la Salle de Guerre : menaces, occasions, victoires de la semaine et chefs de capitale (/ov war)."
L.WR_ARENA_WATCH_ALERT = "[Surveillé] %s (%s) a pris l'Arène de Gurubashi !"
L.WR_THREATS = "Menaces"
L.WR_CHANCES = "Occasions"
L.WR_NO_THREATS = "Aucune capture ennemie en cours."
L.WR_NO_CHANCES = "Aucun front calme à attaquer pour l'instant."
L.WR_CHANCES_WAIT = "Les fronts calmes s'affichent après vos 5 premières minutes en jeu."
L.WR_TO_FINISH = "à finir %d %%"
L.WR_CHANCE_COUNT = "Points %d · Sites %d"
L.WR_SITES_COUNT = "Sites %d"
L.WR_TIP_FRONT = "Front : %s"
L.WR_TIP_ATTACKER = "Attaquant : %s"
L.WR_TIP_HOLDER = "Détenteur : %s"
L.WR_TIP_PROGRESS = "Capture : %d %%"
L.WR_TIP_POINTS = "Points attaquables : %d"
L.WR_TIP_SITES = "Forts et avant-postes non tenus par votre faction : %d"
L.WR_TIP_QUIET = "Aucun combat sur ce front depuis 5 minutes."
L.WR_CLICK_FRONT = "Clic : afficher ce front dans le panneau et sur la carte. Clic droit : Groupes JcJ."
L.WR_CLICK_SITE = "Clic : poser un repère sur ce site. Clic droit : Groupes JcJ."
L.WR_ASSAULT_LEFT = "Points avant l'assaut : %s - %s"
L.WR_ASSAULT_OPEN = "%s peut assaillir %s"
L.WR_ASSAULT_LIVE = "%s assaille %s (%d %%)"
L.WR_CAPITAL_HELD = "%s tient %s"
L.WR_WINS = "Victoires : %s - %s"
L.WR_FIGHTING = "%d VH (5 min)"
L.WR_VICTORY_TIP = "Un front se gagne en tenant tous les autres points, puis en prenant la capitale ennemie, à partir de 60 minutes après l'ouverture du front. La ligne de front avance alors vers la ville ennemie."
L.WR_RANKS_SUMMARY = "VH #%s · Cote #%s (%s pts)"
L.WR_KILLS_LINE = "Total : %s VH"
L.WR_OBJ_PASS = "Pour dépasser %s (#%d) : fort x%d, avant-poste x%d ou point x%d"
L.WR_OBJ_THREAT = "%s (#%d) vous dépasse avec : fort x%d, avant-poste x%d ou point x%d"
L.WR_OBJ_TOP = "Première de la cote de guilde cette semaine !"
L.WR_VS_HEADER = "Guilde contre guilde (semaine)"
L.WR_VS_TOOK = "Pris"
L.WR_VS_LOST = "Perdus"
L.WR_NO_VS = "Aucun site n'a changé de main entre votre guilde et une autre cette semaine."
L.WR_HOURS_HEADER = "Heures fortes (sites pris cette semaine, votre heure)"
L.WR_HOURS_TIP = "%d h : %d prises, %d à votre guilde"
L.WR_NO_HOURS = "Aucun fort ni avant-poste pris cette semaine pour l'instant."
L.WR_WATCH_MENU = "Sites surveillés : alertes de capture partout"
L.WR_WATCH_TIP = "Clic : choisir les sites surveillés. Leurs alertes de capture vous parviennent où que vous soyez."
L.HELP_WARROOM = "|cFFFFFF00/ov war|r, |cFFFFFF00/ov myguild|r : Salle de Guerre et fenêtre de guilde ; |cFFFFFF00/ov watch <site>|r : surveiller un fort, un avant-poste ou l'arène"
L.FEAT_UNLOCKED_CHAT = "Haut fait débloqué : %s (+%d pts)"
L.FEAT_TITLE_FRONTS_3 = "Éclaireur des fronts"
L.FEAT_SUB_FRONTS_3 = "Capturer un point sur 3 fronts différents."
L.FEAT_TITLE_FRONTS_6 = "Vétéran des fronts"
L.FEAT_SUB_FRONTS_6 = "Capturer un point sur 6 fronts différents."
L.FEAT_TITLE_FRONTS_8 = "Conquérant des fronts"
L.FEAT_SUB_FRONTS_8 = "Capturer un point sur 8 fronts différents."
L.FEAT_TITLE_NEMESIS_1 = "Prime encaissée"
L.FEAT_SUB_NEMESIS_1 = "Porter 1 coup fatal sur un Némésis ennemi."
L.FEAT_TITLE_NEMESIS_10 = "Chasseur de Némésis"
L.FEAT_SUB_NEMESIS_10 = "Porter 10 coups fatals sur des Némésis ennemis."
L.FEAT_TITLE_NEMESIS_50 = "Fléau des légendes"
L.FEAT_SUB_NEMESIS_50 = "Porter 50 coups fatals sur des Némésis ennemis."
L.FEAT_TITLE_CAPTOR_1 = "Œil vigilant"
L.FEAT_SUB_CAPTOR_1 = "Repérer 1 capteur ennemi sur votre layer."
L.FEAT_TITLE_CAPTOR_15 = "Fléau des capteurs"
L.FEAT_SUB_CAPTOR_15 = "Repérer 15 capteurs ennemis sur votre layer."
L.FEAT_TITLE_ARENA_1 = "Combattant de la fosse"
L.FEAT_SUB_ARENA_1 = "Capturer l'Arène de Gurubashi pour votre guilde."
L.FEAT_TITLE_ARENA_5 = "Champion de la fosse"
L.FEAT_SUB_ARENA_5 = "Capturer l'Arène de Gurubashi 5 fois."
L.FEAT_TITLE_ARENA_25 = "Roi de la Fosse"
L.FEAT_SUB_ARENA_25 = "Capturer l'Arène de Gurubashi 25 fois."
L.FEAT_TITLE_SITES_5 = "Pilleur d'avant-postes"
L.FEAT_SUB_SITES_5 = "Capturer 5 forts ou avant-postes de guilde."
L.FEAT_TITLE_KEEPS_5 = "Maître des sièges"
L.FEAT_SUB_KEEPS_5 = "Capturer chacun des 5 Forts de guilde au moins une fois."
L.FEAT_TITLE_GENERAL_CLAIM = "Bannière de chef de guerre"
L.FEAT_SUB_GENERAL_CLAIM = "Prendre le commandement en tant que Général."
L.FEAT_TITLE_GENERAL_SLAY = "Tueur de Général"
L.FEAT_SUB_GENERAL_SLAY = "Porter le coup fatal sur un Général ennemi."
L.FEAT_TITLE_MINER_100 = "Prospecteur"
L.FEAT_SUB_MINER_100 = "Récolter 100 Platine dans les mines contestées."
L.FEAT_TITLE_MINER_1000 = "Maître Mineur"
L.FEAT_SUB_MINER_1000 = "Récolter 1 000 Platine dans les mines contestées."
L.ARENA_EMPTY = "Personne n'a pris l'arène cette semaine."
L.ARENA_HELD_BY = "%s : tenue par %s depuis %s"
L.ARENA_MINUTES = "%d min"
L.ARENA_NEED_GUILD = "Arène de Gurubashi : rejoignez une guilde pour la prendre."
L.ARENA_ALREADY_OURS = "Votre guilde tient l'arène de Gurubashi."
L.ARENA_CONTESTED = "Arène de Gurubashi : un joueur hors de votre guilde est dans la fosse, la prise est en pause."
L.ARENA_HOLD_START = "Arène de Gurubashi : tenez la fosse pendant %s pour la prendre."
L.ARENA_HOLD_LEFT = "Arène de Gurubashi : encore %s."
L.ARENA_TAKEN = "Arène de Gurubashi prise pour votre guilde !"
L.ARENA_TAKEN_BY_US = "%s a pris l'arène de Gurubashi pour votre guilde."
L.ARENA_TAKEN_FROM_US = "%s (%s) a pris l'arène de Gurubashi à votre guilde."
L.LB_COL_HELD_BY = "Tenu par"
L.LB_SITE_FREE = "Non revendiqué"
L.ARENA_UNCLAIMED = "Non revendiquée"
L.LB_SITE_HELD_BY = "Tenu par %s"
L.LB_SITE_WEEK = "Captures cette semaine"
L.GUILD_KILL_ALERT_ENABLED_LABEL = "Alertes de raid de guilde ennemie"
L.GUILD_KILL_ALERT_ENABLED_TOOLTIP = "Prévient dans le chat quand une guilde ennemie fait 50+ VH avec 5+ membres en 5 minutes."
L.GUILD_KILL_ALERT = "Guilde %s : %d+ VH par %d+ membres%s !"
L.GUILD_KILL_ALERT_FRONT = "Guilde %s : %d+ VH par %d+ membres sur %s%s !"
L.GUILD_KILL_DIAG_HEADER = "Alerte de raid de guilde ennemie : %s, seuil %d VH et %d membres en 5 min."
L.GUILD_KILL_ALLY_ALERT = "Carnage de la guilde alliée %s : %d+ VH par %d+ membres%s !"
L.GUILD_KILL_ALLY_ALERT_FRONT = "Carnage de la guilde alliée %s : %d+ VH par %d+ membres sur %s%s !"
L.GUILD_KILL_ALLY_ENABLED_LABEL = "Carnages des guildes alliées"
L.GUILD_KILL_ALLY_ENABLED_TOOLTIP = "Affiche dans le chat, en vert, quand une guilde de votre faction fait 50+ VH avec 5+ membres en 5 minutes (au plus une fois toutes les 10 minutes par guilde)."
L.GUILD_KILL_DIAG_ALLY = "Carnages des guildes alliées : %s."
L.GUILD_KILL_DIAG_EMPTY = "Aucune victoire honorable de guilde reçue ces 5 dernières minutes."
L.GUILD_KILL_DIAG_ROW = "%s (%s) : %d VH, %d membres"
L.HELP_GUILD_KILLS = "|cFFFFFF00/ov guildkills [on || off || allies on || allies off || test]|r : alerte de raid de guilde ennemie, carnages des guildes alliées"
L.FACTION_CALL_NO_ONLINE  = "Aucun allié de votre faction en ligne dans la communauté."
L.FACTION_CALL_COMBAT     = "Impossible d'appeler la faction en combat verrouillé."
L.FACTION_CALL_NOT_IN_FRONT = "Vous devez être sur un front de guerre actif."
L.FACTION_CALL_TOOLTIP_NOT_IN_FRONT = "Disponible uniquement sur un front de guerre actif."
L.GENERAL_TOOLTIP_TITLE_ALLIANCE = "Général de l'Alliance"
L.GENERAL_TOOLTIP_TITLE_HORDE = "Général de la Horde"
L.GENERAL_TOOLTIP = "Prenez le commandement. Votre icône guide tous les alliés sur la carte de guerre. Un général par bannière."
L.GENERAL_TOOLTIP_RELEASE = "Cliquez à nouveau pour abandonner le commandement."
L.GENERAL_ASSUMED_SELF = "Vous êtes le général Alliance sur |cFFFFD100%s|r. La bannière suit vos pas."
L.GENERAL_ASSUMED_SELF_HORDE = "Vous êtes le général Horde sur |cFFFFD100%s|r. La bannière suit vos pas."
L.GENERAL_RELEASED_SELF = "Vous avez abandonné le commandement de la bannière."
L.GENERAL_SLOT_TAKEN = "Le général |cFFFFD100%s|r dirige déjà la bannière."
L.GENERAL_NOT_LEADER = "Seul le chef de groupe ou de raid peut prendre ce rôle."
L.GENERAL_NOT_ON_FRONT = "Vous devez être sur un front de guerre actif."
L.GENERAL_COMBAT = "Impossible de prendre le commandement en combat verrouillé."
L.GENERAL_INSTANCE = "Le commandement est indisponible en instance."
L.GENERAL_RECEIVED = "%s prend le commandement sur |cFFFFD100%s|r !"
L.GENERAL_MAP_TOOLTIP = "Général : %s"
L.GENERAL_ENEMY_MAP_TOOLTIP = "Général ennemi : %s"
L.GENERAL_FALLEN = "Le général %s est tombé ! Tué par %s."
L.GENERAL_COUNTERPART_SLAIN = "Le général ennemi %s a été abattu par %s !"
L.GENERAL_ENEMY_ASSUMED = "Le général ennemi %s prend le commandement sur |cFFFFD100%s|r !"
L.GENERAL_SHARD_UNKNOWN = "Shard différent ou inconnu."
L.VERSION_OUTDATED      = "Une nouvelle version (%s) est disponible. Mettez à jour !"
L.SPOOF_DETECTED        = "Addon modifié détecté chez %s : captures fantômes bloquées et annulées."

-- Export
L.EXPORT_CLOSE          = "Fermer"
L.FOREVER_FEATURE_UNAVAILABLE = "Indisponible sur Overlord Forever."
-- poolTag = FR | EU | US | UNKNOWN (pool Overlord pour l'export : royaume EU, pas la locale client ; frFR sur Ravencrest = EU)

-- === Anti-farming ===
L.FARM_KILL_DETECTED  = "Farming de kills supprimé : %s -> %s (%d+ kills en 5 min, stats non comptées)."

-- Mines / Or (frFR : aucun mélange avec l'anglais ; noms de zones comme dans le client)
L.MINE_AZURELODE        = "Mine de Veine-Azur"
L.MINE_DARROW           = "Colline de Darrow"
L.MINE_ELEMGORGE        = "Mine du Gouffre d'Elem"
L.MINE_STONESSPLINTER   = "Mine de Brisetaille"
L.MINE_JASPERLODE       = "Mine Veine-de-jaspe"
L.GOLD_COUNTER          = "Platine : %d / %d"
L.GOLD_HEADER_TIP       = "Gagnez du platine dans les cercles indiqués. Contreforts de Hautebrande : mine de Veine-Azur et colline de Darrow. Forêt des Pins-Argentés : mine du Gouffre d'Elem. Loch Modan : mine de Brisetaille. Forêt d'Elwynn : mine Veine-de-jaspe."
L.GOLD_NODE_BONUS       = "+%d platine (filon miné)"
L.GOLD_FCT_GAIN         = "+%d platine"
L.GOLD_NOT_ENOUGH       = "Pas assez de platine (%d requis)."
L.GOLD_REINFORCE        = "Attaquer"

-- Fortin de guilde
L.GUILD_KEEP_STONETALON     = "Camp Aparaje"
L.GUILD_KEEP_WETLANDS       = "Donjon de Menethil"
L.GUILD_KEEP_BADLANDS       = "Forteresse d'Angor"
L.GUILD_KEEP_CROSSROADS     = "Bastion de la Savane"
L.GUILD_KEEP_MULGORE        = "Fort des Prairies"
L.GUILD_KEEP_NEUTRAL        = "Non revendiqué"
L.GUILD_KEEP_CAPTURING      = "Capture en cours…"
L.GOLD_BARRICADE        = "Renforcer"
L.ENEMY_MINING_HORDE     = "Alerte ! La Horde mine : %s !"
L.ENEMY_MINING_ALLIANCE  = "Alerte ! L'Alliance mine : %s !"
L.MINE_NEEDS_PVP        = "%s : activez le JcJ (/pvp) pour miner ici."
L.MINE_TOOLTIP          = "Mine de platine : restez dans le cercle pour gagner du platine."
L.MINE_ENTERED          = "Vous entrez dans %s. Gain de platine activé."
L.MINE_LEFT             = "Vous quittez %s. Gain de platine arrêté."
L.MINE_STOCK            = "Réserves de la mine : %d / %d"
L.MINE_DEPLETED         = "%s : réserves épuisées. Elles se reconstituent avec le temps."
L.CATCHUP_PHASE         = "Expérience de rattrapage détectée : Overlord est inactif dans cette phase."
L.CATCHUP_MAP_BANNER    = "Phase de rattrapage : Overlord inactif"


-- ================================================================
-- ESPAGNOL (esES / esMX): Surcharge automatique pour les clients ES
-- ================================================================
elseif Overlord.IsSpanishLocale() then

L.CAPTURE_ALERT_SUBZONE_IN_REGION = "%s (%s)"

L.ZONE_NAMES = {
    stromgarde = "Castillo de Stromgarde",
    faldir     = "Cala de Faldir",
    witherbark = "Poblado Secacorteza",
    goshek     = "Granja Go'shek",
    dabyrie    = "Granja de Dabyrie",
    refuge     = "Refugio de la Zaga",
    highperch  = "Puente Thandol",
    newstead   = "Muralla de Thoradin",
    hammerfell = "Sentencia",
    argorok    = "Círculo de Vínculo Oeste",
    loch_alliance_capital = "Thelsamar",
    loch_horde_capital = "Fortaleza de Mo'grosh",
    loch_valley_of_kings = "Valle de los Reyes",
    loch_south_gate_pass = "Paso de la Puerta Sur",
    loch_silver_stream_mine = "Mina de Fuenteplata",
    loch_algaz_post = "Puesto de Algaz",
    loch_farstrider_lodge = "Avanzada del Errante",
    loch_ironband = "Excavación de Vetaferro",
    loch_the_loch = "El Loch",
    loch_stonewrought_dam = "Presa de Roca Negra",
    durotar_tiragarde_keep = "Fuerte de Tiragarde",
    durotar_alliance_fleet = "Risco Kolkar",
    durotar_senjin_village = "Poblado Sen'jin",
    durotar_razor_hill = "Cerrotajo",
    durotar_deadeye_shore = "Costa de Mortojo",
    durotar_southfury = "Río Furia del Sur",
    durotar_spirit_rock = "Valle de los Retos",
    durotar_thunder_ridge = "Monte del Trueno",
    durotar_drygulch_ravine = "Barranco Árido",
    durotar_dranosh_blockade = "Entrada de Orgrimmar",
    elwynn_westbrook = "Cuartel de Arroyoeste",
    elwynn_goldshire = "Villadorada",
    elwynn_tower_of_azora = "Torre de Azora",
    elwynn_ridgepoint = "Torre de la Peña",
    elwynn_mirror_lake = "Lago de Cristal",
    elwynn_fargodeep = "Mina Abisal",
    elwynn_jerods_landing = "Embarcadero de Jerod",
    elwynn_stone_cairn = "Lago del Hito",
    elwynn_eastvale = "Aserradero de la Vega del Este",
    elwynn_invasion_camp = "Avanzada Roca Negra",
    ash_astranaar = "Astranaar",
    ash_iris_lake = "Lago Iris",
    ash_raynewood = "Refugio de la Algaba",
    ash_night_run = "Senda de la Noche",
    ash_bloodtooth_camp = "Asentamiento Sangradientes",
    ash_silverwind = "Refugio Brisa de Plata",
    ash_mystral_lake = "Lago Mystral",
    ash_fallen_sky_lake = "Lago Cielo Estrellado",
    ash_dor_danil = "Túmulo de Dor'Danil",
    ash_splintertree = "Puesto del Hachazo",
    ash_maestra = "Atalaya de Maestra",
    ash_zoram_strand = "Playa de Zoram",
    ash_darkshore_road = "Camino de Costa Oscura",
    ash_aessina = "Santuario de Aessina",
    ash_stardust = "Ruinas del Polvo Estelar",
}

L.FRONT_ARATHI_NAME = "Tierras Altas de Arathi"
L.FRONT_LOCH_MODAN_NAME = "Loch Modan"
L.FRONT_DUROTAR_NAME = "Durotar"
L.FRONT_ELWYNN_NAME = "Bosque de Elwynn"
L.FRONT_ARATHI_DROPDOWN = "Arathi"
L.FRONT_LOCH_MODAN_DROPDOWN = "Loch Modan"
L.FRONT_DUROTAR_DROPDOWN = "Durotar"
L.FRONT_ELWYNN_DROPDOWN = "Elwynn"
L.FRONT_ASHENVALE_NAME = "Vallefresno"
L.FRONT_ASHENVALE_DROPDOWN = "Vallefresno"

L.THE_HORDE    = "la Horda"
L.THE_ALLIANCE = "la Alianza"

L.VICTORY_FACTION_HORDE    = "LA HORDA"
L.VICTORY_FACTION_ALLIANCE = "LA ALIANZA"

L.DATE_FORMAT = "%d/%m/%Y"

-- Core
L.WEEKLY_RESET    = "¡Nueva semana! La campaña se ha reiniciado."
L.MODULE_ERROR    = "Error del módulo %s: %s"
L.ADDON_LOADED    = "v%s cargado. |cFFFFFF00/ov help|r para ver los comandos."
L.SYNC_LOGIN_WAIT = "Sincronizando datos de zonas... El mapa se actualizará en breve."
L.RULESET_MISMATCH_RELOAD = "Overlord está en pausa durante esta sesión: las reglas de tu reino aún no se conocían cuando se cargó. Escribe /reload para jugar en la campaña correcta."
L.ALL_ZONES_RESET = "¡Todas las zonas se han reiniciado!"
L.FRONT_TRUCE_ENDED_KEPT = "%s: la tregua ha terminado. La capital sigue conquistada hasta que su facción la recupere."
L.FRONT_CAPITAL_LIBERATED = "¡Capital liberada: %s (%s)!"

-- Commands
L.HELP_HEADER   = "|cFF00FF00========== Overlord: Comandos ==========|r"
L.HELP_SHOW     = "|cFFFFFF00/ov show|r: Mostrar la interfaz"
L.HELP_HIDE     = "|cFFFFFF00/ov hide|r: Ocultar la interfaz"
L.HELP_TOGGLE   = "|cFFFFFF00/ov toggle|r: Alternar la interfaz"
L.HELP_STATUS   = "|cFFFFFF00/ov status|r: Mostrar el estado de las zonas"
L.HELP_ZONES    = "|cFFFFFF00/ov zones|r: Mostrar zonas disponibles con coordenadas"
L.HELP_WHERE    = "|cFFFFFF00/ov where|r: Alternar el indicador de zona"
L.HELP_START    = "|cFFFFFF00/ov start <zone>|r: Iniciar la captura de una zona"
L.HELP_LB       = "|cFFFFFF00/ov lb|r: Mostrar la clasificación"
L.HELP_SYNC     = "|cFFFFFF00/ov sync [Jugador-Reino]|r: Pedir sync (susurro al objetivo o grupo/raid/comunidad)"
L.HELP_SCALE    = "|cFFFFFF00/ov scale [0.8-1.2]|r: Escala del panel (también: Esc > Opciones > AddOns > Overlord)"
L.DOM_DEBUG_HEADER = "Dominación semanal:"
L.DOM_DEBUG_COUNTS = "A: %d victorias / H: %d victorias | barra: %s / %s"
L.HELP_GUIDE    = "|cFFFFFF00/ov guide|r: Guía visual rápida"
L.HELP_FOOTER   = "|cFF00FF00=============================================|r"

L.STATUS_HEADER      = "|cFF00FF00========== Overlord: Estado ==========|r"
L.STATUS_IN_PROGRESS = "EN CURSO (%d:%02d de mantenimiento)"
L.STATUS_AVAILABLE   = "DISPONIBLE"
L.STATUS_LOCKED      = "BLOQUEADA"
L.STATUS_TOTAL       = "Total: %d/%d zonas (%d%%)"
L.STATUS_FOOTER      = "|cFF00FF00=============================================|r"

L.NOT_INITIALIZED  = "El addon aún no está inicializado."
L.USAGE_START      = "Uso: /ov start <zone>"
L.ZONE_UNKNOWN     = "Zona desconocida: %s"
L.ZONE_NOT_AVAILABLE = "¡%s no está disponible!"
L.MUST_BE_IN_ZONE  = "¡Debes estar en %s para iniciar la captura! (%.1f, %.1f)"
L.UNKNOWN_COMMAND  = "Comando desconocido: %s"
L.HELP_HINT        = "Escribe /ov help para ver los comandos disponibles."
L.POS_RESET        = "Posición del panel reiniciada."

-- UI
L.CONTROL_ZONES     = "ZONAS DE CONTROL"
L.HOLD_LABEL        = "Mantenimiento"
L.UI_CONTESTED      = "DISPUTADA"
L.UI_PAUSED         = "EN PAUSA: fuera de la zona, el temporizador decae"
L.UI_UNSEEN_DELAY = "ESPERA: defensor fuera de vista, 1 min como máximo"
L.UI_ENEMY_CAPTURING = "ENEMIGO CAPTURANDO %s: ¡disputa la zona!"
L.UI_ENEMY_CAPTURING_UNSEEN = "ENEMIGO CAPTURANDO %s: fuera de vista, quizá otro layer"
L.UI_ALLY_CAPTURING_UNSEEN = "Aliado capturando, fuera de vista: quizá otro layer"
L.ACTION_SHORTCUT_LABEL = "Acceso para la barra de acción"
L.ACTION_SHORTCUT_TOOLTIP = "Pone el icono de Overlord en el cursor: haz clic en una casilla de la barra de acción para dejarlo allí."
L.ACTION_SHORTCUT_COMBAT = "No se puede crear el acceso para la barra de acción durante el combate."
L.ACTION_SHORTCUT_FAILED = "No se pudo crear o recoger el acceso. Asegúrate de estar fuera de combate e inténtalo de nuevo."
L.UI_SCALE_LABEL    = "Escala del panel"
L.UI_SCALE_TOOLTIP  = "Tamaño del panel principal y de la clasificación. También puedes usar |cffffffff/ov scale|r."
L.NOTIFICATION_CHAT_LABEL = "Mensajes de Overlord"
L.NOTIFICATION_CHAT_TOOLTIP = "Pestaña de chat donde aparecen las alertas y mensajes de Overlord."
L.NOTIFICATION_CHAT_DEFAULT = "Chat principal (predeterminado)"
L.CHAT_TAB_LABEL = "Pestaña de Overlord"
L.CHAT_TAB_BUTTON = "Crear pestaña"
L.CHAT_TAB_TOOLTIP = "Crea una pestaña de chat llamada Overlord y envía allí los mensajes de Overlord. Muévela, ocúltala o ciérrala como cualquier pestaña."
L.CHAT_TAB_READY = "Los mensajes de Overlord aparecen ahora en esta pestaña."
L.CHAT_TAB_RELOAD = "Escribe /reload una vez para evitar errores en el chat."
L.CHAT_TAB_FAILED = "No hay pestañas de chat libres. Cierra una e inténtalo de nuevo."
L.ACTION_SHORTCUT_BUTTON = "Coger"
L.SETTINGS_SECTION_GENERAL = "General"
L.SETTINGS_SECTION_CHAT = "Chat"
L.SETTINGS_SECTION_MAP = "Mapa y minimapa"
L.SETTINGS_SECTION_HUD = "Paneles en pantalla"
L.UI_FRONT_SELECT = "Frente de batalla (lista)"
L.UI_FRONT_PICKER_TOOLTIP = "Elige qué lista de zonas mostrar. Tu temporizador de captura y el combate siguen el mapa donde peleas."
L.UI_FRONT_READONLY_TOOLTIP = "Estás viendo otro frente o no estás en una zona de guerra. Los clics no inician capturas; los waypoints usan el mapa del frente seleccionado."
L.UI_CAPTURE_READONLY = "Solo lectura: ve a este frente en el mundo abierto para capturar desde esta lista."
L.MAP_OVERLAY_OPACITY_LABEL   = "Opacidad de capturas (mapa)"
L.MAP_OVERLAY_OPACITY_TOOLTIP = "Transparencia de los círculos de captura en el |cffffffffmapa del mundo|r solamente. Valores más bajos dejan ver más detalle del mapa debajo.\nNo afecta al minimapa (ver Opacidad de capturas (minimapa)) ni a los círculos de minas de platino."
L.MINIMAP_OVERLAY_OPACITY_LABEL   = "Opacidad de capturas (minimapa)"
L.MINIMAP_OVERLAY_OPACITY_TOOLTIP = "Transparencia de los círculos de captura en el |cffffffffminimapa|r. Valores más bajos dejan ver más detalle del mapa debajo.\nNo afecta al mapa del mundo, a los iconos de fortaleza ni a los círculos de minas de platino."
L.MAP_ICON_OPACITY_LABEL = "Opacidad de iconos (mapa)"
L.MAP_ICON_OPACITY_TOOLTIP = "Transparencia de los iconos de puntos de captura, fortalezas y puestos avanzados en el |cffffffffmapa del mundo|r. Un valor bajo deja ver los marcadores de misión en las ciudades. En 0 se ocultan."
L.MAP_ICON_SCALE_LABEL = "Tamaño de iconos (mapa)"
L.MAP_ICON_SCALE_TOOLTIP = "Tamaño de los iconos de capitales, puntos de captura, fortalezas y puestos avanzados en el |cffffffffmapa del mundo|r."
L.MINIMAP_BUTTON_LABEL          = "Botón del minimapa"
L.MINIMAP_BUTTON_TOOLTIP        = "Muestra el botón de Overlord alrededor del minimapa. Actívalo para recuperarlo; los gestores de botones del minimapa pueden guardarlo en su propio menú."
L.MINIMAP_CAPTURE_ZONES_LABEL   = "Iconos del minimapa"
L.MINIMAP_CAPTURE_ZONES_TOOLTIP = "Muestra los iconos de Overlord en el |cffffffffminimapa|r: círculos de captura, generales, minas, fortalezas de hermandad y puestos avanzados. El ratón atraviesa los iconos hasta el rastreo de cazador y comida. Desactiva para ocultarlos todos (el mapa del mundo conserva sus propios ajustes)."
L.MAP_PATH_OPACITY_LABEL      = "Opacidad de rutas (mapa)"
L.MAP_PATH_OPACITY_TOOLTIP    = "Opacidad de las |cfffffffflíneas punteadas|r entre zonas de captura en el mapa del mundo (1 = tenue, 3 = muy visible)."
L.SETTINGS_TOGGLE_ON          = "Activado"
L.SETTINGS_TOGGLE_OFF         = "Desactivado"
L.AUTO_WAYPOINT_LABEL         = "Pin automático de objetivo"
L.AUTO_WAYPOINT_TOOLTIP       = "Coloca el pin de mapa de Blizzard en el próximo objetivo disponible. Si quitas o reemplazas ese pin, Overlord espera a un objetivo nuevo antes de colocarlo otra vez. El pin se retira cuando el objetivo deja de ser válido."
L.SOUND_ENABLED_LABEL         = "Sonidos de Overlord"
L.SOUND_ENABLED_TOOLTIP       = "Silencia todos los sonidos de Overlord (alertas, cuerno de guerra, capturas, paneles, buff de platino, etc.)."
L.SETTINGS_BUTTON             = "Opciones"
L.NET_HEALTH_TITLE = "Red de Overlord"
L.NET_HEALTH_OK = "Todo bien"
L.NET_HEALTH_WARN = "A vigilar"
L.NET_HEALTH_BAD = "Problema"
L.NET_HEALTH_HINT = "Escribe /ov network para ver el detalle."
L.MW_ALERT = "¡Némesis cerca: %s (#%d %s, %d MH esta semana)!"
L.MW_ALERTS_LABEL = "Alertas de Némesis"
L.MW_ALERTS_TOOLTIP = "Calavera en la placa de nombre de los cinco mejores asesinos enemigos de la semana, y aviso en el chat cuando uno está cerca."
L.HONORABLE_KILLS_CONFIRM = "+%d muertes honorables: total: %d"
L.KILL_CHAT_LABEL = "Línea de chat en cada muerte honorable"
L.KILL_CHAT_TOOLTIP = "Muestra «+N muertes honorables: total» en el chat con cada muerte honorable. Desactivado por defecto."
L.ALERT_SCOPE_LABEL = "Alertas de captura"
L.ALERT_SCOPE_TOOLTIP = "De dónde vienen las alertas de captura, de avanzada y de mina que recibes: de la zona en la que estás (por defecto), de tu continente o de todo el mundo. Las fortalezas y avanzadas de tu hermandad, las matanzas, los avisos del Cuerno y las victorias totales te llegan siempre."
L.ALERT_SCOPE_ZONE = "Mi zona"
L.ALERT_SCOPE_CONTINENT = "Mi continente"
L.ALERT_SCOPE_WORLD = "Todo el mundo"
L.OTHER_GUILD_SITE_ALERTS_LABEL = "Alertas de fortalezas y avanzadas de otras hermandades"
L.OTHER_GUILD_SITE_ALERTS_TOOLTIP = "Desactivado: los asaltos, defensas y capturas de fortalezas y avanzadas solo se anuncian si tu hermandad está implicada. Activado: también los de todas las hermandades, dentro del alcance elegido en «Alertas de captura»."
L.PLATINUM_TEXT_LABEL = "Ganancias de platino flotantes"
L.PLATINUM_TEXT_TOOLTIP = "El texto «+1 platino» que sube sobre tu personaje cada vez que ganas platino (minas, muertes). Desactivado por defecto; tu platino se cuenta de todos modos."
-- 2.7.0: the Layers window (LayerJumper.lua).
L.LJ_TITLE = "Layers"
L.LJ_GO = "Llegar a un layer"
L.LJ_EXPLAIN_GO = "Haz clic en Unirse al final de la línea de una captura, una batalla o una matanza de una hermandad, en el chat o en las listas de arriba. En la actividad reciente, un lugar con 10 muertes con honor o más tiene el mismo botón. Overlord pide un sitio en su grupo a un aliado que está allí; si quien captura es un enemigo, se lo pide a un aliado que lo ve en pantalla. Overlord acepta la invitación por ti cuando responde a tu clic. Después el juego te mueve, al momento o tras una espera: fuera de combate, su botón de actualizar lo hace enseguida, y un mensaje en pantalla te lo recuerda. Una vez movido, dejas el grupo automáticamente y sigues en el layer (en el asalto de tu facción a una fortaleza o una avanzada, te quedas en el grupo). Pasa el ratón sobre un lugar para leer a quién se ha oído allí."
L.LJ_EXPLAIN_LEND = "Activado por defecto; la casilla está en Herramientas y en las opciones. Cuando estás sin grupo, un aliado que quiere llegar a una captura o una batalla en tu layer es invitado a tu grupo sin un clic, y lo deja automáticamente una vez movido. Si lideras tu propio grupo o esperas en una cola, nadie entra sin ti: el chat te da su nombre y haces clic para invitarlo. A veces el juego puede moverte a ti a su layer. Nunca en una instancia."
L.LJ_EXPLAIN_RAID = "Desactivado por defecto. Cuando eres líder o ayudante de una banda, los aliados que quieren llegar a tu layer son invitados sin un clic, 10 a la vez como máximo mientras queden sitios, y se van automáticamente una vez movidos. Requiere «Prestar mi layer»."
L.LJ_CODES = "Los códigos de layer"
L.LJ_EXPLAIN_CODES = "El juego oculta los números de layer, así que Overlord da a los layers sus propios códigos, por ejemplo OL37: los jugadores que se ven, o que están en el mismo grupo, acaban compartiendo el mismo. Una alerta indica el código de quien captura o ataca; el tuyo está arriba a la izquierda del panel de Overlord y puede cambiar. Cuando una alerta añade (el tuyo), la captura está en tu layer: está probado. Otro código no prueba nada, y el mismo número sin (el tuyo) tampoco."
L.LJ_EXPLAIN_SPOT = "Capturador a la vista: cuando el juego te muestra a un enemigo que captura un punto de tu frente, Overlord pone el estandarte de su facción junto a su placa de nombre y te lo dice en el chat. Verlo es la prueba más segura: está en tu layer."
L.CAPTOR_SPOTTED = "Capturador a la vista: %s (%s), en tu layer."
L.LJ_YOUR_LAYER = "Tu layer: %s"
L.LJ_CLICK_HINT = "Clic: capturas y batallas del momento, cómo llegar a un layer y cómo prestar el tuyo"
L.LJ_YOURS = "(el tuyo)"
L.LJ_LAYER_UNKNOWN = "desconocida"
L.LJ_ERR_INSTANCE = "No disponible en instancias ni campos de batalla."
L.CHAT_BADGES_LABEL = "Insignias de rango en el chat"
L.CHAT_BADGES_TOOLTIP = "La insignia de los cinco rangos Overlord más altos a la izquierda del nombre de ese jugador en el chat. Nunca en los susurros."
L.FIGHT_ALERTS_LABEL = "Alertas de gran batalla"
L.FIGHT_ALERTS_TOOLTIP = "Una línea de chat cuando un combate alcanza 100 muertes con honor o más en 5 minutos en un frente o en una zona, en cualquier parte del mundo; se repite solo si se duplica (200, 500, 1000…)."
L.GROUP_ALERTS_LABEL = "Alertas de grupos JcJ"
L.GROUP_ALERTS_TOOLTIP = "Una línea de chat cuando un jugador de tu facción crea un grupo JcJ al que puedes unirte, con un enlace para apuntarte. Una línea cada 5 minutos como máximo."
L.JOIN_LAYERS_LABEL = "Prestar mi layer"
L.JOIN_LAYERS_TOOLTIP = "Un aliado que quiere llegar a una captura o una batalla en tu layer es invitado a tu grupo sin un clic, y lo deja una vez movido. Solo cuando estás sin grupo, nunca en una instancia ni en cola. A veces el juego puede moverte a ti a su layer."
L.JOIN_RAID_LABEL = "Abrir mi banda a las solicitudes de layer"
L.JOIN_RAID_TOOLTIP = "Cuando eres líder o ayudante de una banda, los aliados que quieren llegar a tu layer son invitados sin un clic, 10 a la vez como máximo mientras queden sitios. Se van automáticamente una vez movidos. Requiere «Prestar mi layer». Nunca en una instancia ni en cola de campo de batalla."
L.FIGHT_ALERT = "Batalla en %s: %d+ muertes con honor en 5 min"
L.MAP_WORLD_OVERLAYS_LABEL = "Overlord en el mapa del mundo"
L.SETTINGS_BUTTON_TOOLTIP     = "Abre las opciones de Overlord."
L.SETTINGS_OPEN_UNAVAILABLE   = "Las opciones no están disponibles ahora. Usa Esc, luego Opciones, luego AddOns."
L.SCALE_CURRENT     = "Escala del panel: %.1f (rango de %.1f a %.1f)."
L.SCALE_SET         = "Escala del panel: %.1f."
L.ATTACK            = "¡Atacar!"
L.LOCKED            = "Bloqueada"
L.NEXT_OBJECTIVE_HEADER   = "Próximo objetivo"
L.NEXT_OBJECTIVE_COLLAPSE = "Ocultar próximo objetivo"
L.NEXT_OBJECTIVE_NONE = "Ningún objetivo disponible"
L.NEXT_OBJECTIVE_NO_FRONT = "Fuera de un frente de guerra"
-- Outside a war front: one short line for the player's race (faction fallback).
L.HOME_MOTTOS = {
    Human = "Ventormenta resiste.",
    Dwarf = "Forjaz nunca se rinde.",
    Gnome = "¡Gnomeregan resurgirá!",
    NightElf = "Bajo la mirada de Elune.",
    Orc = "¡Lok'tar ogar!",
    Troll = "Los espíritus vigilan.",
    Scourge = "La Dama Oscura vigila.",
    Tauren = "La Madre Tierra guía.",
    Skyborne = "El canto de los vientos.",
    Alliance = "¡Por la Alianza!",
    Horde = "¡Por la Horda!",
}
L.NEXT_OBJECTIVE_OUTSIDE_FRONT = "Entra en un frente para ver tu próximo objetivo."
L.GUIDE_BAR_LABEL           = "Guía"
L.GUIDE_CLOSE               = "Cerrar"
L.GUIDE_TITLE               = "Guía"
L.GUIDE_PAGE_INDICATOR      = "Página %d / %d"
L.GUIDE_PREV                = "Anterior"
L.GUIDE_NEXT                = "Siguiente"
L.GUIDE_PAGE2_TITLE         = "Capturas y recursos"

-- Shard
L.SHARD_TOOLTIP_TITLE          = "Layers"
L.SHARD_TOOLTIP_CURRENT        = "Tu layer: %s"
L.SHARD_TOOLTIP_PLAYERS_HEADER = "Jugadores en tu layer:"
L.SHARD_TOOLTIP_UNDETECTED     = "Aún no hay código. Llega cuando te has cruzado con otro jugador de Overlord aquí, o cuando empiezas una captura."
L.SHARD_TOOLTIP_HINT     = "(el tuyo) en una alerta: mismo layer, probado. Un número solo no prueba nada. Dos códigos distintos pueden ser el mismo layer: los jugadores que no se han visto en él, y no están en el mismo grupo, conservan cada uno el suyo."
L.SHARD_TOOLTIP_GROUP_HEADER = "Tu grupo, layer sin probar (quizá el tuyo):"
L.SHARD_ALERT_TAG              = " layer #%s"
L.SHARD_ALERT_NAME_TAG         = ", layer #%s"
L.SHARD_ALERT_NAME_TAG_OURS         = ", layer #%s (el tuyo)"

L.ASSAULT_LAUNCHED    = "¡Asalto a %s iniciado!"
L.CAPTURE_LAUNCHED    = "¡Captura de %s iniciada!"
L.GO_TO_ZONE          = "¡Ve a %s (%.1f, %.1f) para capturar!"
L.ENEMY_CONTROL_MSG   = "%s está bajo control enemigo. Captura primero los prerrequisitos."
L.CAPTURE_BLOCKED_RULES = "%s aún no se puede capturar (tregua del frente o prerrequisitos)."
-- 2.0.3: from the truce retirement (Zones.TRUCELESS_FROM) there is no truce to name.
L.CAPTURE_BLOCKED_RULES_NOTRUCE = "%s aún no se puede capturar (prerrequisitos)."
L.ZONE_IS_LOCKED      = "La zona %s está bloqueada."
L.ALREADY_IN_PROGRESS = "%s ya en curso..."
L.ZONE_UNDER_CONTROL  = "%s está bajo el control de %s."

-- Zones
L.CAPTURE_CANCELLED  = "¡Captura de %s cancelada! Prerrequisitos perdidos."
L.CAPTURE_CANCELLED_BY = "Captura de %s cancelada: %s no es vuestro."
L.ZONE_NOW_AVAILABLE = "¡%s ya está disponible para capturar!"

-- ZoneControl
L.ENTERED_ZONE       = "¡Has entrado en %s! ¡Captura iniciada!"
L.CAPTURE_NEEDS_PVP = "%s: activa el JcJ (/pvp) para capturar este objetivo."
L.AUTO_DISMOUNT_CAPTURE_CIRCLE = "Estás volando en %s: desmontaje automático en %d segundos."
L.AUTO_DISMOUNT_MINE_CIRCLE    = "Estás volando en el círculo de la mina %s: desmontaje automático en %d segundos."
L.HOLD_TIMER_STARTED = "Temporizador de mantenimiento iniciado para %s (%d:%02d). ¡Permanece en la zona!"
L.CAPTURE_SYNC_WAITING = "Sync inicial pendiente: captura de %s bloqueada temporalmente."
L.ZONE_CONTESTED_OUTNUMBER = "¡Zona %s disputada! Enemigos en superioridad numérica (%d vs %d)."
L.ZONE_CONTESTED_EVEN      = "¡Zona %s disputada! Fuerzas en igualdad (%d vs %d)."
L.ZONE_SECURED       = "¡Zona %s asegurada! La captura continúa."
L.BACK_IN_ZONE       = "¡Has vuelto a %s! La captura continúa."
L.LEFT_ZONE          = "¡Has abandonado %s! El progreso decae..."
L.CAPTURE_LOST       = "¡Captura de %s perdida! Vuelve allí para reiniciar."
L.CAPTURE_LOST_HELD = "%s: captura rechazada por defensores que no ves. Vuelve a empezar sola en %d min, o al momento si sois más que ellos en el punto."
L.ENEMY_CAPTURE_REVERSED = "¡Captura enemiga de %s revertida! Zona asegurada."
-- 2.4.0 (ZoneDefense): defenders the capturer cannot see, and a capture on hold.
L.DEFENSE_UNSEEN_ATTACKER = "%s: %s está capturando desde donde no puedes verlo (otro layer). Si estás solo, retrasas 1 minuto a un único atacante; dos o más, y al menos tantos como ellos, lo hacéis retroceder. Defensores notificados: %d."
L.DEFENSE_UNSEEN_ATTACKER_INFO = "%s: %s está capturando aquí y no ves a ningún enemigo: probablemente otro layer, donde no podéis veros ni deteneros."
L.CAPTURE_UNSEEN_ALLY = "%s: %s ya está capturando este punto, fuera de tu vista: en otra parte del punto, o en otro layer. Sigues su temporizador; tu propia captura no puede empezar mientras la suya siga."
L.CAPTURE_UNSEEN_ENEMY = "%s: %s está capturando este punto y no lo ves: fuera de vista en el punto, o en otro layer, donde no podéis veros ni deteneros. Ninguna captura puede empezar aquí mientras la suya siga."
L.CAPTURE_UNSEEN_DEFEND = "%s: %s está capturando este punto y no lo ves: fuera de vista en el punto, o en otro layer. Tu presencia cuenta: si estás solo, retrasas 1 minuto a un único atacante; dos o más, y al menos tantos como ellos, hacéis retroceder su captura."
L.DEFENSE_UNSEEN_DEFENDERS = "%s: %d defensores que no puedes ver mantienen este punto (otro layer). Tu captura retrocede: sed más que ellos en el punto, en un mismo grupo."
L.DEFENSE_UNSEEN_DELAY = "%s: un defensor que no ves está en este punto (otro layer). Solo, retrasa tu captura 1 minuto como máximo; un segundo miembro de tu grupo en el punto termina la espera."
L.CAPTURE_ON_HOLD_RETAKE = "%s: asedio en pausa, varios puntos fueron tomados a sus espaldas. Recuperadlos, %s primero, en %d min: si solo falta uno, continuará donde estaba."
L.CAPTURE_TAKEN_BEHIND = "%s: %s fue tomado a tus espaldas. Tu captura sigue: manda a unos cuantos a recuperarlo."
L.FORTRESS_NEEDS_PLAYERS = "%s: una fortaleza necesita al menos %d jugadores de tu facción en ella para ser capturada (%d contados). Formad un grupo o banda para que se cuente a todos; con menos, la captura no empieza y la que está en curso retrocede."
L.CAPTURE_RELIEVED = "%s: %s dejó el punto, tú continúas la captura."
L.CAPTURE_HANDED_ON = "%s: %s continúa tu captura."
L.ZONE_CAPTURED_BY   = "¡La zona %s ha sido capturada por %s!"
L.TOTAL_VICTORY_MSG  = "   ¡VICTORIA TOTAL DE %s!   "
L.TOTAL_VICTORY_FRONT_MSG = "   ¡VICTORIA TOTAL DE %s! Frente: %s   "

-- LeaderboardUI
L.LB_TITLE         = "CLASIFICACIÓN"
L.LB_SEARCH_PLACEHOLDER = "Jugador o hermandad..."
L.LB_SEARCH_EMPTY = "Sin resultados"
L.LB_SEARCH_WORKING = "Buscando..."
L.LB_BUTTON        = "Clasificación"
L.LB_BUTTON_TOOLTIP = "Abrir la clasificación semanal de MH y capturas"
L.HOF_BUTTON        = "Salón de la Fama"
L.HOF_BUTTON_TOOLTIP = "Abrir el Salón de la Fama: honores, hazañas y donantes"
L.DISCORD_BUTTON = "Discord"
L.DISCORD_BUTTON_TOOLTIP = "Unirse al servidor Discord"
L.GUILD_BUTTON = "Hermandad"
L.GUILD_BUTTON_TOOLTIP = "Abrir la ventana de hermandad: órdenes, reuniones, guerra, desafío y tus bajas por hermandad enemiga"
L.DISCORD_POPUP_TITLE = "Unirse al servidor Discord"
L.DISCORD_POPUP_HINT = "Abre Discord en tu navegador y pega el enlace de invitación abajo."
L.DISCORD_URL_LABEL = "Enlace de invitación de Discord"
L.DISCORD_POPUP_COPY_HINT = "URL seleccionada: copiar (Ctrl+C)"
L.CONTACT_BUTTON = "Contacto"
L.CONTACT_BUTTON_TOOLTIP = "Contactar con el autor en X"
L.CONTACT_POPUP_TITLE = "Contactar con el autor"
L.CONTACT_POPUP_HINT = "Abre X en tu navegador y pega el enlace de abajo."
L.CONTACT_URL_LABEL = "Perfil de X del autor"
L.WEBSITE_BUTTON = "Sitio web"
L.WEBSITE_BUTTON_TOOLTIP = "Abrir el sitio web de Overlord"
L.WEBSITE_POPUP_TITLE = "Sitio web de Overlord"
L.WEBSITE_POPUP_HINT = "Abre tu navegador y pega el enlace de abajo."
L.WEBSITE_URL_LABEL = "Dirección del sitio"
L.HOF_TITLE = "Salón de la Fama"
L.HOF_SECTION_EMPTY = "Ninguna entrada por ahora."
L.HOF_CAT_GUILD = "Honores de hermandad"
L.HOF_CAT_PLAYER = "Honores de jugadores"
L.HOF_CAT_LIFETIME = "Tus hazañas"
L.HOF_PROGRESS_COUNT = "%d / %d"
L.HOF_CAT_ALLIANCE = "Alianza"
L.HOF_CAT_HORDE = "Horda"
L.HOF_CAT_WEEKLY = "Hazañas semanales"
L.HOF_CAT_DONORS = "Donantes"
L.HOF_CAT_BETA = "Beta"
L.HOF_CAT_BETA_WEEK = "Semana %d"
L.HOF_DONOR_LINE = "Más de 100 monedas de oro al tesoro de guerra"
L.HOF_POINTS_LABEL = "Puntos de hazañas de frentes"
L.HOF_RECENT_TITLE = "Logros recientes"
L.HOF_PROGRESS_TITLE = "Resumen de progreso"
L.HOF_PROGRESS_TOTAL = "Honores obtenidos"
L.HOF_SEARCH_NO_RESULTS = "Ningún honor coincide."
L.HOF_WEEKLY_PLAYER_RANK_LINE = "Beta semana %d, asesinos: puesto %d"
L.HOF_WEEKLY_GUILD_RANK_LINE = "Beta semana %d, hermandades: puesto %d"
L.HOF_WEEKLY_CAPTURE_RANK_LINE = "Beta semana %d, capturas: puesto %d"
L.LB_CAMPAIGN_DATE = "Campaña del %s al %s"
L.LB_INFO_ENDS = "La campaña termina en"
L.LB_INFO_RANKED = "Jugadores clasificados:"
L.LB_INFO_RANKED_VALUE = "|cFF4488FF%s Alianza|r · |cFFFF4444%s Horda|r"
L.LB_INFO_YOU = "Tú:"
L.LB_INFO_UNRANKED = "aún sin clasificar"
L.LB_INFO_NEXT = "%s MH para pasar al #%d"
L.LB_INFO_FIRST = "¡Lideras la clasificación!"
L.LB_RULESET_LABEL = "Campaña %s"
L.LB_RULESET_HOLD = "%s (confirmando...)"
L.LB_RULESET_PAUSED = "%s (en pausa - /reload)"
L.RULESET_NAME_PVP = "JcJ"
L.RULESET_NAME_NORMAL = "Normal"
L.RULESET_NAME_RP = "RP"
L.RULESET_NAME_RPPVP = "Rol JcJ"
L.RULESET_NAME_HARDCORE = "Hardcore"
L.LB_CACHED_REFRESHING = "Clasificación guardada · actualizando…"
L.LB_SYNC_RECEIVING = "Recibiendo datos de la clasificación…"
L.LB_SYNC_DONE = "Clasificación al día"
L.LB_SYNC_TIP_RECEIVING = "Tu clasificación se compara con la de jugadores de Overlord aliados y enemigos accesibles; lo que falta llega poco a poco."
L.LB_SYNC_TIP_DONE = "Tu clasificación coincide con la de tus vecinos. Las nuevas muertes siguen llegando en directo."
L.LB_SYNC_TIP_PROGRESS = "Paso %d de 3 · %s entradas recibidas en esta sesión"
L.LB_COL_CLASS     = "Clase"
L.LB_COL_RACE      = "Raza"
L.LB_COL_PLAYER    = "Jugador"
L.LB_COL_KILLS     = "MH"
L.LB_COL_MEMBERS = "Miembros"
L.LB_COL_RATING = "Puntos"
L.LB_TABLE_PLAYER_KILLS = "Muertes de jugadores"
L.LB_TABLE_GUILDS = "Hermandades"
L.LB_SORT_HINT = "Haz clic para ordenar por esta columna."
L.LB_COL_KB = "GdG"
L.LB_KB_TIP_TITLE = "Golpes de gracia"
L.LB_KB_TIP_BODY = "El último golpe a un jugador enemigo que dio una muerte honorable, esta semana."
L.LB_KB_EMPTY = "Aún no hay golpes de gracia contados esta semana."
L.LB_RATING_TIP_TITLE = "Puntos de hermandad"
L.LB_RATING_TIP_BODY = "Esta semana: 1 punto por muerte honorable, %d por punto del frente tomado por un miembro, %d por avanzada y %d por fortaleza tomadas por la hermandad."
L.LB_RATING_ROW_POINTS = "%s puntos"
L.LB_RATING_ROW_KILLS = "Muertes honorables"
L.LB_RATING_ROW_ZONES = "Puntos del frente (%d x %d)"
L.LB_RATING_ROW_OUTPOSTS = "Capturas de avanzadas (%d x %d)"
L.LB_RATING_ROW_KEEPS = "Capturas de fortalezas (%d x %d)"
L.LB_TOTAL_FORMAT  = "|cFF4488FFAlianza: %d MH|r  |cFFFF4444Horda: %d MH|r"
L.LB_CAPTURES_ALLIANCE = "Alianza: Capturas"
L.LB_CAPTURES_HORDE    = "Horda: Capturas"
L.LB_CAPTURES_SCROLL_TOOLTIP = "Rueda del ratón para desplazar la lista"
L.LB_KILLS_SCROLL_TOOLTIP     = "Rueda del ratón para desplazar la clasificación"
L.LB_ROW_GUILD = "Hermandad: %s"
L.LB_ROW_NO_GUILD = "Hermandad desconocida"
L.LB_GUILD_TIP_SUMMARY = "%d miembros clasificados, %d MH"
L.LB_GUILD_TIP_MORE = "+ %d más"
L.LB_GUILD_TIP_TOTAL = "%d MH"
L.LB_GUILD_TIP_CLICK = "Clic: todos sus miembros"
L.LB_COL_GUILD                = "Hermandad"
L.LB_COL_KEEP                 = "Fortaleza"
L.LB_GUILD_EMPTY              = "Aún no hay hermandades clasificadas."
L.LB_GUILD_KEEP_EMPTY         = "Ninguna hermandad mantiene una fortaleza."
L.LB_COL_OUTPOST              = "Avanzada"
L.LB_COL_CAPTURES             = "Capturas"
L.LB_OUTPOST_EMPTY            = "Aún no hay capturas de avanzadas."
L.LB_OUTPOST_CAPTURED_BY      = "Tomada por %s"
L.OUTPOST_SHORT               = "Avanzada"
L.OUTPOST_LOCH_MODAN_NAME     = "Retiro de Katrell"
L.OUTPOST_ARATHI_NAME         = "Torre de Sage"
L.OUTPOST_DUROTAR_NAME        = "La Pocilga"
L.OUTPOST_ELWYNN_NAME         = "Cataratas del Trueno"
L.OUTPOST_ASHENVALE_NAME      = "Shobek'Aran"
L.OUTPOST_NEUTRAL             = "Sin reclamar"
L.OUTPOST_CAPTURING           = "Capturando…"
L.OUTPOST_NO_GUILD            = "Únete a una hermandad para poder capturar."
L.OUTPOST_HOLD_STARTED        = "Capturando %s (%d min)…"
L.OUTPOST_CAPTURE_LOST        = "%s: captura perdida."
L.OUTPOST_UNDER_ATTACK        = "¡%s está bajo ataque!"
L.OUTPOST_CONTESTED_OUTNUMBER = "¡%s: captura disputada! %d enemigos contra %d de los tuyos, tu captura retrocede."
L.OUTPOST_CONTESTED_EVEN      = "¡%s: captura disputada! %d enemigos contra %d de los tuyos, tu captura está detenida."
L.OUTPOST_INDICATOR_TITLE     = "|cFFFFFF00Captura de hermandad|r"
L.OUTPOST_DEFENSE_TITLE       = "|cFFFFFF00Defensa de hermandad|r"
L.OUTPOST_ON_POINT            = "Estás en el cuadrado de la avanzada."
L.OUTPOST_ASSAULT_READY       = "Asalto disponible: mantén el cuadrado %d min."
L.OUTPOST_PANEL_HELD          = "En manos de %s"
L.OUTPOST_CAPTURE_ALERT_FRIENDLY = "¡%s: ahora en manos de la hermandad %s!"
L.OUTPOST_CAPTURE_ALERT_ENEMY    = "¡Captura de %s por la hermandad %s (%s)!"
L.OUTPOST_DEFENDER_UNDER_ATTACK = "¡%s: tu hermandad está bajo ataque (%s)!"
L.OUTPOST_DEFENDER_UNDER_ATTACK_BY = "¡%s: tu hermandad está bajo ataque de la hermandad %s (%s)!"
L.OUTPOST_ALLIED_UNDER_ATTACK = "¡%s: la hermandad aliada %s está bajo ataque (%s)!"
L.OUTPOST_ENEMY_ASSAULT      = "¡%s: %s lanzó un asalto!"
L.OUTPOST_ENEMY_ASSAULT_VS   = "¡%s: %s asalta a %s!"
L.OUTPOST_ALLY_ASSAULT       = "%s: %s inició un asalto."
L.OUTPOST_ALLY_ASSAULT_VS    = "%s: %s inició un asalto contra %s."
L.OUTPOST_YIELDED           = "%s: %s inició la captura a la vez y sigue sola. Cuentas para ella."

L.POPUP_OK = "Entendido"
L.POPUP_WELCOME_TITLE_ALLIANCE = "Por la Alianza"
L.POPUP_WELCOME_TITLE_HORDE    = "Por la Horda"
L.POPUP_WELCOME_BODY           = "Bienvenido al campo de batalla, |cFFFFD100%s|r.\n\nVe a un |cFFFFD100|Haddon:Overlord:panel|hfrente de guerra|h|r y lee el |cFFFFD100tutorial|r (botón |cFFFFD100Guía|r del panel de Overlord, que se abre con el botón del minimapa o |cFFFFD100/ov show|r)."
L.POPUP_WELCOME_NAME_FALLBACK  = "Campeón"
L.POPUP_WELCOME_GUIDE_BTN      = "Abrir tutorial"
L.POPUP_UPDATE_FOREVER_1000_TITLE = "Overlord Forever"
L.POPUP_UPDATE_FOREVER_1000_BODY  = "|cFFFFD100La guerra ha comenzado:|r cada muerte honorable en el mundo abierto cuenta en la clasificación de Overlord, a cualquier nivel.\n\n|cFFFFFFFFLos frentes de guerra|r\n• |cFFFFD100Tierras Altas de Arathi|r, |cFFFFD100Loch Modan|r, |cFFFFD100Durotar|r, |cFFFFD100Vallefresno|r, |cFFFFD100Bosque de Elwynn|r, |cFFFFD100Montañas Crestagrana|r y |cFFFFD100Laderas de Trabalomas|r.\n• Solo en el mundo abierto: las bandas, mazmorras y campos de batalla siguen excluidos.\n\nUna |cFFFFD100avanzada de hermandad|r te espera en cada frente de guerra."
L.FEATURED_FRONT_ACTIVITY_TITLE      = "Actividad reciente (últimos 5 min)"
L.FEATURED_FRONT_ACTIVITY_DASH       = "..."
L.FEATURED_FRONT_ACTIVITY_JUST_NOW   = "ahora"
L.FEATURED_FRONT_ACTIVITY_MIN_AGO    = "hace %d min"
L.FEATURED_FRONT_ACTIVITY_KILLS      = "%d+ MH"
L.FEATURED_FRONT_ACTIVITY_KILL_ONE    = "1+ MH"
L.FEATURED_FRONT_ACTIVITY_CAPTURE_ONE = "1+ captura"
L.FEATURED_FRONT_ACTIVITY_CAPTURES    = "%d+ capturas"

L.ZONE_WAYPOINT_BLOCKED = "|cFFFFD100[Overlord]|r No se puede colocar un pin en este mapa."
L.ZONE_WAYPOINT_FAIL    = "|cFFFFD100[Overlord]|r No se pudo crear el pin del mapa."

-- MapMarkers
L.MAP_AVAILABLE       = "DISPONIBLE"
L.MAP_LOCKED          = "BLOQUEADA"
L.MAP_NEUTRAL         = "NEUTRO"
L.MAP_SYNC_PENDING    = "SINCRONIZANDO"
L.FRONT_ZONES_HEADER = "Zonas de %s:"
L.TOOLTIP_NO_FRONT    = "Fuera de un frente"
L.DISABLED_IN_INSTANCE    = "Overlord está desactivado en instancias."
L.MM_NEUTRAL          = "Neutral"
L.ZONE_NEUTRAL        = "Neutral"

-- ZoneIndicator
L.INDICATOR_TITLE = "|cFFFFFF00Zona de captura|r"
L.INDICATOR_CLICK_WAYPOINT = "Clic izquierdo: colocar waypoint"
L.IN_THE_ZONE     = "¡Estás en la zona!"
L.INDICATOR_DISMOUNT_TO_CAPTURE = "Desmonta."
L.INDICATOR_ENABLE_PVP = "Activa el JcJ (/pvp)."
L.INDICATOR_STEALTH_TO_CAPTURE   = "Sal del sigilo para capturar."
L.INDICATOR_HUD_DISABLED         = "Vuelve a la zona de captura."
L.DISTANCE_FORMAT = "Distancia: ~%.0f m"
L.COORDS_FORMAT   = "Coordenadas: %.1f, %.1f"

-- Siege
L.SIEGE_COOLDOWN_LABEL = "Tregua (%s)"
L.MAP_CAPITAL_LABEL = "Capital"
L.FORCES_PRESENT = "%d %s cerca"
L.NOT_IN_WARZONE = "No estás en una zona de guerra"

-- Combat

-- Contratos manuales (oro real)

-- Domination
L.DOMINATION_LABEL = "Dominación territorial semanal"

-- Sync
L.SYNC_CAPTURED_FRIENDLY = "¡Captura de %s por %s!"
L.SYNC_CAPTURED_ENEMY    = "¡Toma de %s por %s!"
L.SYNC_CAPTURED_ENEMY_BY = "¡Toma de %s por %s (%s)!"
L.SYNC_CATCHUP_ENEMY     = "Puesta al día: %s tomó %s."
L.ENEMY_CAPTURING        = "¡%s bajo ataque de %s!"
L.ENEMY_CAPTURING_BY     = "¡%s bajo ataque de %s (%s)!"
L.SYNC_REQUESTED        = "Sync solicitada. Deberías recibir el estado actual en breve."
L.SYNC_WHISPER_SENT     = "Solicitud de sync enviada por susurro addon a %s."
L.FACTION_CALL_TOOLTIP_TITLE = "Llamar a la facción"
L.FACTION_CALL_BUTTON       = "Cuerno"
L.GENERAL_BUTTON            = "Comandar"
L.FACTION_CALL_TOOLTIP  = "Abre los cuernos de guerra. El cuerno de la facción envía a todos los aliados de tu facción con Overlord un aviso de banda con tu frente y tu zona."
L.FACTION_CALL_TOOLTIP_SHARED = "Una vez cada 4 horas para toda la facción: solo un heraldo a la vez."
L.FACTION_CALL_TOOLTIP_CD = "Disponible en %s"
L.FACTION_CALL_COOLDOWN_SHARED = "Llamada de facción en recarga: un aliado llamó hace poco (%s restante)."
L.FACTION_CALL_SENT     = "Llamada enviada a todos los aliados de tu facción con Overlord."
L.FACTION_CALL_RECEIVED = "¡%s llama a la facción: %s (%s)!"
L.FACTION_CALL_RECEIVED_NO_ZONE = "¡%s llama a la facción: %s!"
L.FACTION_CALL_RECEIVED_GENERIC = "¡%s llama a la facción!"
L.GUILD_CALL_TOOLTIP_TITLE = "Llamar a la hermandad"
L.GUILD_CALL_TOOLTIP = "El cuerno de la hermandad envía a los miembros de tu hermandad con Overlord un aviso de banda con tu zona y tu posición, en cualquier lugar fuera de instancias."
L.GUILD_CALL_TOOLTIP_SHARED = "Una vez cada 10 minutos para toda la hermandad."
L.GUILD_CALL_COOLDOWN = "Llamada de hermandad en recarga: un miembro llamó hace poco (%s restante)."
L.GUILD_CALL_SENT = "Llamada enviada a los miembros de tu hermandad con Overlord."
L.GUILD_CALL_FAILED = "No se pudo enviar la llamada de hermandad."
L.GUILD_CALL_NO_GUILD = "No estás en una hermandad."
L.GUILD_CALL_RECEIVED = "¡%s llama a la hermandad a las armas: %s!"
L.GUILD_CALL_RECEIVED_GENERIC = "¡%s llama a la hermandad a las armas!"
L.CORNER_WIDGET_LABEL = "Widget de esquina"
L.CORNER_WIDGET_TOOLTIP = "Un pequeño botón de Overlord que puedes arrastrar a cualquier lugar. Pasa el ratón para ver la tabla de hermandades y la actividad reciente; haz clic para abrir Overlord."
L.CORNER_WIDGET_NO_GUILDS = "Ninguna hermandad clasificada esta semana."
L.CORNER_WIDGET_QUIET = "Ningún combate en los últimos 5 minutos."
L.CORNER_WIDGET_HINT = "Clic: abrir Overlord. Arrastrar: mover."
L.ARENA_TIP_TITLE = "Arena Gurubashi"
L.ARENA_TIP_BODY = "Todos contra todos: cualquier hermandad la toma a cualquier otra, incluso de su facción. Mantén el foso 5 minutos sin ningún jugador vivo ajeno a tu hermandad dentro. No cuenta en los puntos de hermandad. Las muertes logradas en la arena no cuentan en ninguna clasificación."
L.ARENA_COL_GUILDS = "Hermandades esta semana"
L.ARENA_COL_WHEN = "Cuándo"
L.ARENA_COL_TAKEN = "Tomada por (a)"
-- 2.8.1: War Room, My Guild, watched sites, personal feats.
L.WR_TITLE = "Sala de Guerra"
L.WR_TAB_WARROOM = "Sala de Guerra"
L.WR_TAB_MYGUILD = "Mi hermandad"
L.WR_UNCLAIMED = "Sin dueño"
L.WR_FEATURED = "Frente abierto (+1 platino/MH)"
L.WR_WATCH_ON = "Vigilando %s."
L.WR_WATCH_OFF = "Ya no vigilas %s."
L.WR_WATCHED_COUNT = "Vigilados: %d"
L.WR_ARENA_NAME = "Arena Gurubashi"
L.WR_NO_GUILD = "Únete a una hermandad para ver sus objetivos, lugares, miembros y rivales."
L.WR_RANK_FIRST = "¡N.º 1 esta semana!"
L.WR_RANK_UNRANKED = "Sin clasificar"
L.WR_GAP_KILLS = "+%s MH para superar a %s (n.º %d)"
L.WR_HOLDINGS_HEADER = "Lugares de la hermandad"
L.WR_NO_HOLDINGS = "Ningún castillo, avanzada ni arena en vuestro poder."
L.WR_TOP_MEMBERS_HEADER = "Mejores de la semana"
L.WR_NO_MEMBERS = "Aún no hay actividad semanal sincronizada."
L.WR_HK_SHORT = "MH"
L.WR_WATCH_UNKNOWN = "Lugar desconocido «%s». Lugares: %s"
L.WR_ERR_INSTANCE = "No disponible en instancias ni campos de batalla."
L.WR_BUTTON_LABEL = "Sala de Guerra"
L.WR_BUTTON_TIP = "Abre la Sala de Guerra: amenazas, ocasiones, victorias de la semana y líderes de capital (/ov war)."
L.WR_ARENA_WATCH_ALERT = "[Vigilado] ¡%s (%s) tomó la Arena Gurubashi!"
L.WR_THREATS = "Amenazas"
L.WR_CHANCES = "Ocasiones"
L.WR_NO_THREATS = "Ninguna captura enemiga en curso."
L.WR_NO_CHANCES = "Ningún frente tranquilo que atacar ahora."
L.WR_CHANCES_WAIT = "Los frentes tranquilos aparecen tras tus primeros 5 minutos en línea."
L.WR_TO_FINISH = "por terminar %d%%"
L.WR_CHANCE_COUNT = "Puntos %d · Lugares %d"
L.WR_SITES_COUNT = "Lugares %d"
L.WR_TIP_FRONT = "Frente: %s"
L.WR_TIP_ATTACKER = "Atacante: %s"
L.WR_TIP_HOLDER = "Poseedor: %s"
L.WR_TIP_PROGRESS = "Captura: %d%%"
L.WR_TIP_POINTS = "Puntos atacables: %d"
L.WR_TIP_SITES = "Castillos y avanzadas que tu facción no tiene: %d"
L.WR_TIP_QUIET = "Ningún combate en este frente en los últimos 5 minutos."
L.WR_CLICK_FRONT = "Clic: mostrar este frente en el panel y en el mapa. Clic derecho: Grupos JcJ."
L.WR_CLICK_SITE = "Clic: marcar este lugar en el mapa. Clic derecho: Grupos JcJ."
L.WR_ASSAULT_LEFT = "Puntos antes del asalto: %s - %s"
L.WR_ASSAULT_OPEN = "%s puede asaltar %s"
L.WR_ASSAULT_LIVE = "%s asalta %s (%d%%)"
L.WR_CAPITAL_HELD = "%s tiene %s"
L.WR_WINS = "Victorias: %s - %s"
L.WR_FIGHTING = "%d MH (5 min)"
L.WR_VICTORY_TIP = "Un frente se gana manteniendo todos los demás puntos y tomando después la capital enemiga, a partir de 60 minutos después de que se abra. La línea de frente avanza entonces hacia la ciudad enemiga."
L.WR_RANKS_SUMMARY = "MH n.º %s · Puntos n.º %s (%s pts)"
L.WR_KILLS_LINE = "Total: %s MH"
L.WR_OBJ_PASS = "Para superar a %s (n.º %d): castillo x%d, avanzada x%d o punto x%d"
L.WR_OBJ_THREAT = "%s (n.º %d) te supera con: castillo x%d, avanzada x%d o punto x%d"
L.WR_OBJ_TOP = "¡Primera en puntos de hermandad esta semana!"
L.WR_VS_HEADER = "Hermandad contra hermandad (semana)"
L.WR_VS_TOOK = "Tomados"
L.WR_VS_LOST = "Perdidos"
L.WR_NO_VS = "Ningún lugar cambió de manos entre tu hermandad y otra esta semana."
L.WR_HOURS_HEADER = "Horas fuertes (lugares tomados esta semana, tu hora)"
L.WR_HOURS_TIP = "%d:00: %d tomas, %d a tu hermandad"
L.WR_NO_HOURS = "Aún no se ha tomado ningún castillo ni avanzada esta semana."
L.WR_WATCH_MENU = "Lugares vigilados: avisos de captura en cualquier parte"
L.WR_WATCH_TIP = "Clic: elige los lugares vigilados. Sus avisos de captura te llegan estés donde estés."
L.HELP_WARROOM = "|cFFFFFF00/ov war|r, |cFFFFFF00/ov myguild|r: Sala de Guerra y ventana de hermandad; |cFFFFFF00/ov watch <lugar>|r: vigilar un castillo, una avanzada o la arena"
L.FEAT_UNLOCKED_CHAT = "Logro desbloqueado: %s (+%d pts)"
L.FEAT_TITLE_FRONTS_3 = "Explorador de frentes"
L.FEAT_SUB_FRONTS_3 = "Captura un punto en 3 frentes distintos."
L.FEAT_TITLE_FRONTS_6 = "Veterano de frentes"
L.FEAT_SUB_FRONTS_6 = "Captura un punto en 6 frentes distintos."
L.FEAT_TITLE_FRONTS_8 = "Conquistador de frentes"
L.FEAT_SUB_FRONTS_8 = "Captura un punto en 8 frentes distintos."
L.FEAT_TITLE_NEMESIS_1 = "Recompensa cobrada"
L.FEAT_SUB_NEMESIS_1 = "Da 1 golpe de gracia a una Némesis enemiga."
L.FEAT_TITLE_NEMESIS_10 = "Cazador de Némesis"
L.FEAT_SUB_NEMESIS_10 = "Da 10 golpes de gracia a Némesis enemigas."
L.FEAT_TITLE_NEMESIS_50 = "Azote de leyendas"
L.FEAT_SUB_NEMESIS_50 = "Da 50 golpes de gracia a Némesis enemigas."
L.FEAT_TITLE_CAPTOR_1 = "Ojo avizor"
L.FEAT_SUB_CAPTOR_1 = "Avista 1 capturador enemigo en tu layer."
L.FEAT_TITLE_CAPTOR_15 = "Azote de capturadores"
L.FEAT_SUB_CAPTOR_15 = "Avista 15 capturadores enemigos en tu layer."
L.FEAT_TITLE_ARENA_1 = "Aspirante del foso"
L.FEAT_SUB_ARENA_1 = "Captura la Arena Gurubashi para tu hermandad."
L.FEAT_TITLE_ARENA_5 = "Campeón del foso"
L.FEAT_SUB_ARENA_5 = "Captura la Arena Gurubashi 5 veces."
L.FEAT_TITLE_ARENA_25 = "Rey del foso"
L.FEAT_SUB_ARENA_25 = "Captura la Arena Gurubashi 25 veces."
L.FEAT_TITLE_SITES_5 = "Asaltante de avanzadas"
L.FEAT_SUB_SITES_5 = "Captura 5 castillos o avanzadas."
L.FEAT_TITLE_KEEPS_5 = "Maestro del asedio"
L.FEAT_SUB_KEEPS_5 = "Captura cada uno de los 5 castillos al menos una vez."
L.FEAT_TITLE_GENERAL_CLAIM = "Estandarte del caudillo"
L.FEAT_SUB_GENERAL_CLAIM = "Toma el mando como General de tu facción."
L.FEAT_TITLE_GENERAL_SLAY = "Matageneral"
L.FEAT_SUB_GENERAL_SLAY = "Da el golpe de gracia a un General enemigo."
L.FEAT_TITLE_MINER_100 = "Prospector"
L.FEAT_SUB_MINER_100 = "Obtén 100 de platino en las minas disputadas."
L.FEAT_TITLE_MINER_1000 = "Maestro minero"
L.FEAT_SUB_MINER_1000 = "Obtén 1000 de platino en las minas disputadas."
L.ARENA_EMPTY = "Nadie ha tomado la arena esta semana."
L.ARENA_HELD_BY = "%s: en manos de %s desde hace %s"
L.ARENA_MINUTES = "%d min"
L.ARENA_NEED_GUILD = "Arena Gurubashi: únete a una hermandad para tomarla."
L.ARENA_ALREADY_OURS = "Tu hermandad tiene la Arena Gurubashi."
L.ARENA_CONTESTED = "Arena Gurubashi: un jugador ajeno a tu hermandad está en el foso, la captura está en pausa."
L.ARENA_HOLD_START = "Arena Gurubashi: mantén el foso durante %s para tomarla."
L.ARENA_HOLD_LEFT = "Arena Gurubashi: quedan %s."
L.ARENA_TAKEN = "¡Arena Gurubashi tomada para tu hermandad!"
L.ARENA_TAKEN_BY_US = "%s tomó la Arena Gurubashi para tu hermandad."
L.ARENA_TAKEN_FROM_US = "%s (%s) le quitó la Arena Gurubashi a tu hermandad."
L.LB_COL_HELD_BY = "En manos de"
L.LB_SITE_FREE = "Sin reclamar"
L.ARENA_UNCLAIMED = "Sin reclamar"
L.LB_SITE_HELD_BY = "En manos de %s"
L.LB_SITE_WEEK = "Capturas esta semana"
L.GUILD_KILL_ALERT_ENABLED_LABEL = "Alertas de raid de hermandad enemiga"
L.GUILD_KILL_ALERT_ENABLED_TOOLTIP = "Avisa en el chat cuando una hermandad enemiga consigue 50+ MH con 5+ miembros en 5 minutos."
L.GUILD_KILL_ALERT = "¡Hermandad %s: %d+ MH por %d+ miembros%s!"
L.GUILD_KILL_ALERT_FRONT = "¡Hermandad %s: %d+ MH por %d+ miembros en %s%s!"
L.GUILD_KILL_DIAG_HEADER = "Alerta de raid de hermandad enemiga: %s, umbral %d MH y %d miembros en 5 min."
L.GUILD_KILL_ALLY_ALERT = "¡La hermandad aliada %s arrasa: %d+ MH por %d+ miembros%s!"
L.GUILD_KILL_ALLY_ALERT_FRONT = "¡La hermandad aliada %s arrasa: %d+ MH por %d+ miembros en %s%s!"
L.GUILD_KILL_ALLY_ENABLED_LABEL = "Matanzas de hermandades aliadas"
L.GUILD_KILL_ALLY_ENABLED_TOOLTIP = "Muestra en el chat, en verde, cuando una hermandad de tu facción consigue 50+ MH con 5+ miembros en 5 minutos (como mucho una vez cada 10 minutos por hermandad)."
L.GUILD_KILL_DIAG_ALLY = "Matanzas de hermandades aliadas: %s."
L.GUILD_KILL_DIAG_EMPTY = "Ninguna MH de hermandad recibida en los últimos 5 minutos."
L.GUILD_KILL_DIAG_ROW = "%s (%s): %d MH, %d miembros"
L.HELP_GUILD_KILLS = "|cFFFFFF00/ov guildkills [on || off || allies on || allies off || test]|r: alerta de raid de hermandad enemiga, matanzas de hermandades aliadas"
L.FACTION_CALL_NO_ONLINE  = "No hay aliados de tu facción en línea en la comunidad."
L.FACTION_CALL_COMBAT     = "No se puede llamar a la facción durante el bloqueo de combate."
L.FACTION_CALL_NOT_IN_FRONT = "Debes estar en un frente de guerra activo."
L.FACTION_CALL_TOOLTIP_NOT_IN_FRONT = "Disponible solo en un frente de guerra activo."
L.GENERAL_TOOLTIP_TITLE_ALLIANCE = "General de la Alianza"
L.GENERAL_TOOLTIP_TITLE_HORDE = "General de la Horda"
L.GENERAL_TOOLTIP = "Asume el mando. Tu icono guía a todos los aliados en el mapa de guerra. Un general por bandera."
L.GENERAL_TOOLTIP_RELEASE = "Haz clic de nuevo para ceder el mando."
L.GENERAL_ASSUMED_SELF = "Eres el general de la Alianza en |cFFFFD100%s|r. La bandera sigue tus pasos."
L.GENERAL_ASSUMED_SELF_HORDE = "Eres el general de la Horda en |cFFFFD100%s|r. La bandera sigue tus pasos."
L.GENERAL_RELEASED_SELF = "Has cedido el mando de la bandera."
L.GENERAL_SLOT_TAKEN = "El general |cFFFFD100%s|r ya dirige la bandera."
L.GENERAL_NOT_LEADER = "Solo el líder de grupo o banda puede asumir este rol."
L.GENERAL_NOT_ON_FRONT = "Debes estar en un frente de guerra activo."
L.GENERAL_COMBAT = "No se puede asumir el mando durante el bloqueo de combate."
L.GENERAL_INSTANCE = "El mando no está disponible en instancias."
L.GENERAL_RECEIVED = "¡%s asume el mando en |cFFFFD100%s|r!"
L.GENERAL_MAP_TOOLTIP = "General: %s"
L.GENERAL_ENEMY_MAP_TOOLTIP = "General enemigo: %s"
L.GENERAL_FALLEN = "¡El general %s ha caído! Abatido por %s."
L.GENERAL_COUNTERPART_SLAIN = "¡El general enemigo %s ha sido abatido por %s!"
L.GENERAL_ENEMY_ASSUMED = "¡El general enemigo %s toma el mando en |cFFFFD100%s|r!"
L.GENERAL_SHARD_UNKNOWN = "Shard diferente o desconocido."
L.VERSION_OUTDATED      = "Hay una versión más reciente (%s). ¡Actualiza!"
L.SPOOF_DETECTED        = "Addon modificado detectado de %s: capturas fantasma bloqueadas y revertidas."

-- Anti-farming
L.FARM_KILL_DETECTED  = "Farmeo de muertes suprimido: %s -> %s (%d+ muertes en 5 min, estadísticas no contadas)."

-- Export
L.EXPORT_CLOSE          = "Cerrar"
L.FOREVER_FEATURE_UNAVAILABLE = "No disponible en Overlord Forever."

-- Mines / Gold
L.MINE_AZURELODE        = "Mina Azur"
L.MINE_DARROW           = "Colinas de Darrow"
L.MINE_ELEMGORGE        = "Mina de Elemgorge"
L.MINE_STONESSPLINTER   = "Mina Partedura"
L.MINE_JASPERLODE       = "Cantera de Jaspe"
L.GOLD_COUNTER          = "Platino: %d / %d"
L.GOLD_HEADER_TIP       = "Gana platino dentro de los círculos marcados. Laderas de Trabalomas: Mina Azur y Colinas de Darrow. Bosque de Argénteos: Mina de Elemgorge. Loch Modan: Mina Partedura. Bosque de Elwynn: Cantera de Jaspe."
L.GOLD_NODE_BONUS       = "+%d de platino (veta minada)"
L.GOLD_FCT_GAIN         = "+%d de platino"
L.GOLD_NOT_ENOUGH       = "Platino insuficiente (se requieren %d)."
L.GOLD_REINFORCE        = "Atacar"

-- Guild Keep
L.GUILD_KEEP_STONETALON     = "Campamento Aparaje"
L.GUILD_KEEP_WETLANDS       = "Castillo de Menethil"
L.GUILD_KEEP_BADLANDS       = "Fortaleza de Angor"
L.GUILD_KEEP_CROSSROADS     = "Bastión de la Sabana"
L.GUILD_KEEP_MULGORE        = "Fuerte de las Praderas"
L.GUILD_KEEP_NEUTRAL        = "Sin reclamar"
L.GUILD_KEEP_CAPTURING      = "Capturando…"
L.GOLD_BARRICADE        = "Reforzar"
L.ENEMY_MINING_HORDE     = "¡Alerta! ¡La Horda está minando en %s!"
L.ENEMY_MINING_ALLIANCE  = "¡Alerta! ¡La Alianza está minando en %s!"
L.MINE_NEEDS_PVP        = "%s: activa el JcJ (/pvp) para minar aquí."
L.MINE_TOOLTIP          = "Mina de platino: permanece dentro del círculo para ganar platino."
L.MINE_ENTERED          = "Has entrado en %s. Generación de platino iniciada."
L.MINE_LEFT             = "Has abandonado %s. Generación de platino detenida."
L.MINE_STOCK            = "Reservas de la mina: %d / %d"
L.MINE_DEPLETED         = "%s: reservas agotadas. Se repondrán con el tiempo."
L.CATCHUP_PHASE         = "Experiencia de recuperación detectada: Overlord está inactivo en esta fase."
L.CATCHUP_MAP_BANNER    = "Fase de recuperación: Overlord inactivo"


-- ================================================================
-- ALLEMAND (deDE): Surcharge automatique pour les clients DE
-- ================================================================
elseif Overlord.IsGermanLocale() then

L.CAPTURE_ALERT_SUBZONE_IN_REGION = "%s (%s)"

L.ZONE_NAMES = {
    stromgarde = "Burg Stromgarde",
    faldir     = "Faldirs Bucht",
    witherbark = "Dorf der Bleichborken",
    goshek     = "Goscheks Farm",
    dabyrie    = "Dabyries Landgut",
    refuge     = "Die Wegstation",
    highperch  = "Thandolübergang",
    newstead   = "Thoradins Wall",
    hammerfell = "Hammerfall",
    argorok    = "Kreis der Westlichen Bindung",
    loch_alliance_capital = "Thelsamar",
    loch_horde_capital = "Festung der Mo'grosh",
    loch_valley_of_kings = "Tal der Könige",
    loch_south_gate_pass = "Pass der Südlichen Pforte",
    loch_silver_stream_mine = "Silberbachmine",
    loch_algaz_post = "Algazposten",
    loch_farstrider_lodge = "Jagdhütte der Weltenbezwinger",
    loch_ironband = "Eisenbands Grabungsstätte",
    loch_the_loch = "Der Loch",
    loch_stonewrought_dam = "Steinwerkdamm",
    durotar_tiragarde_keep = "Tiragardes Festung",
    durotar_alliance_fleet = "Kolkarklippe",
    durotar_senjin_village = "Sen'jin",
    durotar_razor_hill = "Klingenhügel",
    durotar_deadeye_shore = "Deadeye-Küste",
    durotar_southfury = "Südstrom",
    durotar_spirit_rock = "Tal der Prüfungen",
    durotar_thunder_ridge = "Donnergrat",
    durotar_drygulch_ravine = "Ausgetrocknete Schlucht",
    durotar_dranosh_blockade = "Zugang nach Orgrimmar",
    elwynn_westbrook = "Garnison von Westbrook",
    elwynn_goldshire = "Goldhain",
    elwynn_tower_of_azora = "Turm von Azora",
    elwynn_ridgepoint = "Kammwachturm",
    elwynn_mirror_lake = "Kristallsee",
    elwynn_fargodeep = "Tiefenfelsmine",
    elwynn_jerods_landing = "Jerods Landeplatz",
    elwynn_stone_cairn = "Steinhügelsee",
    elwynn_eastvale = "Holzfällerlager des Osttals",
    elwynn_invasion_camp = "Schwarzfelsvorstoß",
    ash_astranaar = "Astranaar",
    ash_iris_lake = "Irissee",
    ash_raynewood = "Rajonholz",
    ash_night_run = "Nachtflucht",
    ash_bloodtooth_camp = "Blutreißerzahnlager",
    ash_silverwind = "Silberwindzuflucht",
    ash_mystral_lake = "Mystralsee",
    ash_fallen_sky_lake = "Himmelssturzsee",
    ash_dor_danil = "Grabhügel von Dor'Danil",
    ash_splintertree = "Splitterholzposten",
    ash_maestra = "Maestras Posten",
    ash_zoram_strand = "Zoramstrand",
    ash_darkshore_road = "Straße zur Dunkelküste",
    ash_aessina = "Schrein von Aessina",
    ash_stardust = "Ruinen von Sternenstaub",
}

L.FRONT_ARATHI_NAME = "Arathihochland"
L.FRONT_LOCH_MODAN_NAME = "Loch Modan"
L.FRONT_DUROTAR_NAME = "Durotar"
L.FRONT_ELWYNN_NAME = "Wald von Elwynn"
L.FRONT_ARATHI_DROPDOWN = "Arathi"
L.FRONT_LOCH_MODAN_DROPDOWN = "Loch Modan"
L.FRONT_DUROTAR_DROPDOWN = "Durotar"
L.FRONT_ELWYNN_DROPDOWN = "Elwynn"
L.FRONT_ASHENVALE_NAME = "Eschental"
L.FRONT_ASHENVALE_DROPDOWN = "Eschental"

L.THE_HORDE    = "die Horde"
L.THE_ALLIANCE = "die Allianz"

L.VICTORY_FACTION_HORDE    = "DIE HORDE"
L.VICTORY_FACTION_ALLIANCE = "DIE ALLIANZ"

L.DATE_FORMAT = "%d.%m.%Y"

-- Core
L.WEEKLY_RESET    = "Neue Woche! Die Kampagne wurde zurückgesetzt."
L.MODULE_ERROR    = "Modulfehler %s: %s"
L.ADDON_LOADED    = "v%s geladen. |cFFFFFF00/ov help|r für Befehle."
L.SYNC_LOGIN_WAIT = "Zonendaten werden synchronisiert... Die Karte wird in Kürze aktualisiert."
L.RULESET_MISMATCH_RELOAD = "Overlord ist für diese Sitzung pausiert: Die Regeln deines Realms waren beim Laden noch nicht bekannt. Gib /reload ein, um in der richtigen Kampagne zu spielen."
L.ALL_ZONES_RESET = "Alle Zonen wurden zurückgesetzt!"
L.FRONT_TRUCE_ENDED_KEPT = "%s: Der Waffenstillstand ist vorbei. Die eroberte Hauptstadt bleibt erobert, bis ihre Fraktion sie zurückerobert."
L.FRONT_CAPITAL_LIBERATED = "Hauptstadt befreit: %s (%s)!"

-- Commands
L.HELP_HEADER   = "|cFF00FF00========== Overlord: Befehle ==========|r"
L.HELP_SHOW     = "|cFFFFFF00/ov show|r: Oberfläche anzeigen"
L.HELP_HIDE     = "|cFFFFFF00/ov hide|r: Oberfläche ausblenden"
L.HELP_TOGGLE   = "|cFFFFFF00/ov toggle|r: Oberfläche umschalten"
L.HELP_STATUS   = "|cFFFFFF00/ov status|r: Zonenstatus anzeigen"
L.HELP_ZONES    = "|cFFFFFF00/ov zones|r: Verfügbare Zonen mit Koordinaten"
L.HELP_WHERE    = "|cFFFFFF00/ov where|r: Zonenanzeige umschalten"
L.HELP_START    = "|cFFFFFF00/ov start <zone>|r: Eroberung starten"
L.HELP_LB       = "|cFFFFFF00/ov lb|r: Rangliste anzeigen"
L.HELP_SYNC     = "|cFFFFFF00/ov sync [Spieler-Realm]|r: Sync anfordern (Ziel-Flüstern oder Gruppe/Schlachtzug/Community)"
L.HELP_SCALE    = "|cFFFFFF00/ov scale [0.8-1.2]|r: Panel-Skalierung (auch: Esc > Optionen > AddOns > Overlord)"
L.DOM_DEBUG_HEADER = "Wöchentliche Dominanz:"
L.DOM_DEBUG_COUNTS = "A: %d Siege / H: %d Siege | Balken: %s / %s"
L.HELP_GUIDE    = "|cFFFFFF00/ov guide|r: Kurzanleitung"
L.HELP_FOOTER   = "|cFF00FF00=============================================|r"

L.STATUS_HEADER      = "|cFF00FF00========== Overlord: Status ==========|r"
L.STATUS_IN_PROGRESS = "IN BEARBEITUNG (%d:%02d Haltezeit)"
L.STATUS_AVAILABLE   = "VERFÜGBAR"
L.STATUS_LOCKED      = "GESPERRT"
L.STATUS_TOTAL       = "Gesamt: %d/%d Zonen (%d%%)"
L.STATUS_FOOTER      = "|cFF00FF00=============================================|r"

L.NOT_INITIALIZED  = "Addon ist noch nicht initialisiert."
L.USAGE_START      = "Verwendung: /ov start <zone>"
L.ZONE_UNKNOWN     = "Unbekannte Zone: %s"
L.ZONE_NOT_AVAILABLE = "%s ist nicht verfügbar!"
L.MUST_BE_IN_ZONE  = "Ihr müsst in %s sein, um die Eroberung zu starten! (%.1f, %.1f)"
L.UNKNOWN_COMMAND  = "Unbekannter Befehl: %s"
L.HELP_HINT        = "Tippt /ov help für verfügbare Befehle."
L.POS_RESET        = "Panelposition wurde zurückgesetzt."

-- UI
L.CONTROL_ZONES     = "KONTROLLZONEN"
L.HOLD_LABEL        = "Halten"
L.UI_CONTESTED      = "UMKÄMPFT"
L.UI_PAUSED         = "PAUSIERT: außerhalb der Zone, Timer sinkt"
L.UI_UNSEEN_DELAY = "WARTEN: Verteidiger außer Sicht, höchstens 1 Min."
L.UI_ENEMY_CAPTURING = "FEIND EROBERT %s: Zone bekämpfen!"
L.UI_ENEMY_CAPTURING_UNSEEN = "FEIND EROBERT %s: außer Sicht, vielleicht ein anderer Layer"
L.UI_ALLY_CAPTURING_UNSEEN = "Verbündeter erobert, außer Sicht: vielleicht ein anderer Layer"
L.ACTION_SHORTCUT_LABEL = "Aktionsleisten-Verknüpfung"
L.ACTION_SHORTCUT_TOOLTIP = "Legt das Overlord-Symbol auf den Mauszeiger: Klickt auf einen Aktionsleistenplatz, um es dort abzulegen."
L.ACTION_SHORTCUT_COMBAT = "Die Aktionsleisten-Verknüpfung kann im Kampf nicht erstellt werden."
L.ACTION_SHORTCUT_FAILED = "Verknüpfung konnte nicht erstellt oder aufgenommen werden. Verlasst den Kampf und versucht es erneut."
L.UI_SCALE_LABEL    = "Panel-Skalierung"
L.UI_SCALE_TOOLTIP  = "Größe des Hauptpanels und der Rangliste. Ihr könnt auch |cffffffff/ov scale|r nutzen."
L.NOTIFICATION_CHAT_LABEL = "Overlord-Meldungen"
L.NOTIFICATION_CHAT_TOOLTIP = "Chat-Tab, in dem Overlord-Alarme und -Meldungen erscheinen."
L.NOTIFICATION_CHAT_DEFAULT = "Hauptchat (Standard)"
L.CHAT_TAB_LABEL = "Overlord-Chat-Tab"
L.CHAT_TAB_BUTTON = "Tab erstellen"
L.CHAT_TAB_TOOLTIP = "Erstellt einen Chat-Tab namens Overlord und leitet Overlord-Meldungen dorthin. Verschiebt, versteckt oder schließt ihn wie jeden anderen Tab."
L.CHAT_TAB_READY = "Overlord-Meldungen erscheinen jetzt in diesem Tab."
L.CHAT_TAB_RELOAD = "Gebt einmal /reload ein, um Chatfehler zu vermeiden."
L.CHAT_TAB_FAILED = "Kein freier Chat-Tab. Schließt einen und versucht es erneut."
L.ACTION_SHORTCUT_BUTTON = "Aufnehmen"
L.SETTINGS_SECTION_GENERAL = "Allgemein"
L.SETTINGS_SECTION_CHAT = "Chat"
L.SETTINGS_SECTION_MAP = "Karte und Minikarte"
L.SETTINGS_SECTION_HUD = "Bildschirmanzeigen"
L.UI_FRONT_SELECT = "Kriegsfront (Liste)"
L.UI_FRONT_PICKER_TOOLTIP = "Auswählen, welche Zonenliste angezeigt wird. Eroberungstimer und Kampf folgen weiter der Karte, auf der Ihr kämpft."
L.UI_FRONT_READONLY_TOOLTIP = "Ihr seht eine andere Front oder seid nicht in einer Kriegszone. Klicks starten keine Eroberungen; Wegpunkte nutzen die gewählte Frontkarte."
L.UI_CAPTURE_READONLY = "Nur Lesen: geht zu dieser Front in der offenen Welt, um von dieser Liste zu erobern."
L.MAP_OVERLAY_OPACITY_LABEL   = "Deckkraft Eroberungen (Karte)"
L.MAP_OVERLAY_OPACITY_TOOLTIP = "Transparenz der Eroberungskreise nur auf der |cffffffffWeltkarte|r. Niedrigere Werte zeigen mehr Kartendetail.\nBetrifft nicht die Minimap (siehe Deckkraft Eroberungen (Minimap)) oder Platinminen-Kreise."
L.MINIMAP_OVERLAY_OPACITY_LABEL   = "Deckkraft Eroberungen (Minimap)"
L.MINIMAP_OVERLAY_OPACITY_TOOLTIP = "Transparenz der Eroberungskreise auf der |cffffffffMinimap|r. Niedrigere Werte zeigen mehr Kartendetail.\nBetrifft nicht die Weltkarte, Gildenfestung-Symbole oder Platinminen-Kreise."
L.MAP_ICON_OPACITY_LABEL = "Deckkraft Symbole (Karte)"
L.MAP_ICON_OPACITY_TOOLTIP = "Transparenz der Symbole von Eroberungspunkten, Festungen und Außenposten auf der |cffffffffWeltkarte|r. Niedrige Werte lassen Questmarkierungen in Städten sichtbar. Bei 0 werden sie ausgeblendet."
L.MAP_ICON_SCALE_LABEL = "Symbolgröße (Karte)"
L.MAP_ICON_SCALE_TOOLTIP = "Größe der Symbole von Hauptstädten, Eroberungspunkten, Festungen und Außenposten auf der |cffffffffWeltkarte|r."
L.MINIMAP_BUTTON_LABEL          = "Minimap-Button"
L.MINIMAP_BUTTON_TOOLTIP        = "Zeigt den Overlord-Button an der Minimap. Aktivieren, um ihn wieder einzublenden; Minimap-Button-Manager können ihn in ihrem eigenen Menü sammeln."
L.MINIMAP_CAPTURE_ZONES_LABEL   = "Minimap-Symbole"
L.MINIMAP_CAPTURE_ZONES_TOOLTIP = "Zeigt Overlords Symbole auf der |cffffffffMinimap|r: Eroberungskreise, Generäle, Minen, Gildenfestungen und Außenposten. Der Mauszeiger geht hindurch zu Jäger- und Essens-Spuren. Deaktivieren, um alle auszublenden (die Weltkarte behält ihre eigenen Einstellungen)."
L.MAP_PATH_OPACITY_LABEL      = "Deckkraft Routen (Karte)"
L.MAP_PATH_OPACITY_TOOLTIP    = "Deckkraft der |cffffffffgestrichelten Linien|r zwischen Eroberungszonen auf der Weltkarte (1 = blass, 3 = sehr sichtbar)."
L.SETTINGS_TOGGLE_ON          = "Aktiviert"
L.SETTINGS_TOGGLE_OFF         = "Deaktiviert"
L.AUTO_WAYPOINT_LABEL         = "Automatische Zielmarkierung"
L.AUTO_WAYPOINT_TOOLTIP       = "Setzt die Blizzard-Kartenmarkierung auf das nächste verfügbare Ziel. Wenn Ihr diese Markierung entfernt oder ersetzt, wartet Overlord bis zum nächsten Ziel, bevor sie erneut gesetzt wird. Die Markierung wird entfernt, wenn das Ziel nicht mehr gültig ist."
L.SOUND_ENABLED_LABEL         = "Overlord-Töne"
L.SOUND_ENABLED_TOOLTIP       = "Schaltet alle Overlord-Töne stumm (Alarme, Kriegshorn, Eroberungen, Panels, Platin-Buff usw.)."
L.SETTINGS_BUTTON             = "Einstellungen"
L.NET_HEALTH_TITLE = "Overlord-Netzwerk"
L.NET_HEALTH_OK = "Alles gut"
L.NET_HEALTH_WARN = "Im Auge behalten"
L.NET_HEALTH_BAD = "Problem"
L.NET_HEALTH_HINT = "Gebt /ov network für Details ein."
L.MW_ALERT = "Nemesis in der Nähe: %s (#%d %s, %d ES diese Woche)!"
L.MW_ALERTS_LABEL = "Nemesis-Warnungen"
L.MW_ALERTS_TOOLTIP = "Totenkopf auf der Namensplakette der fünf besten feindlichen Kämpfer der Woche und Chatwarnung, wenn einer in der Nähe ist."
L.HONORABLE_KILLS_CONFIRM = "+%d ehrenhafte Siege: Gesamt: %d"
L.KILL_CHAT_LABEL = "Chatzeile bei jedem ehrenhaften Sieg"
L.KILL_CHAT_TOOLTIP = "Zeigt „+N ehrenhafte Siege: Gesamt“ im Chat bei jedem ehrenhaften Sieg. Standardmäßig aus."
L.ALERT_SCOPE_LABEL = "Eroberungswarnungen"
L.ALERT_SCOPE_TOOLTIP = "Woher eure Eroberungs-, Außenposten- und Minenwarnungen kommen: aus der Zone, in der ihr seid (Standard), von eurem Kontinent oder aus der ganzen Welt. Die Festungen und Außenposten eurer Gilde, Gemetzel, das Kriegshorn und totale Siege erreichen euch immer."
L.ALERT_SCOPE_ZONE = "Meine Zone"
L.ALERT_SCOPE_CONTINENT = "Mein Kontinent"
L.ALERT_SCOPE_WORLD = "Die ganze Welt"
L.OTHER_GUILD_SITE_ALERTS_LABEL = "Festungs- und Außenpostenwarnungen anderer Gilden"
L.OTHER_GUILD_SITE_ALERTS_TOOLTIP = "Aus: Angriffe, Verteidigungen und Eroberungen von Festungen und Außenposten werden nur gemeldet, wenn eure Gilde beteiligt ist. An: auch die aller Gilden, im unter „Eroberungswarnungen“ gewählten Bereich."
L.PLATINUM_TEXT_LABEL = "Schwebende Platingewinne"
L.PLATINUM_TEXT_TOOLTIP = "Der Text „+1 Platin“, der bei jedem Platingewinn (Minen, Kills) über deinem Charakter aufsteigt. Standardmäßig aus; dein Platin wird in jedem Fall gezählt."
-- 2.7.0: the Layers window (LayerJumper.lua).
L.LJ_TITLE = "Layer"
L.LJ_GO = "Auf einen Layer kommen"
L.LJ_EXPLAIN_GO = "Klickt auf Beitreten am Ende der Zeile einer Eroberung, einer Schlacht oder eines Gildengemetzels, im Chat oder in den Listen oben. In der kürzlichen Aktivität hat ein Ort mit 10 ehrenhaften Siegen oder mehr dieselbe Schaltfläche. Overlord bittet einen Verbündeten, der dort ist, um einen Platz in seiner Gruppe; erobert ein Feind, fragt es einen Verbündeten, der diesen Feind auf dem Bildschirm sieht. Overlord nimmt die Einladung für Euch an, wenn sie auf Euren Klick antwortet. Danach versetzt Euch das Spiel, sofort oder nach einer Wartezeit: Außerhalb des Kampfes macht es sein Aktualisieren-Knopf gleich, und eine Meldung auf dem Bildschirm erinnert Euch daran. Sobald Ihr versetzt wurdet, verlasst Ihr die Gruppe automatisch und bleibt auf dem Layer (beim Angriff Eurer Fraktion auf eine Festung oder einen Außenposten bleibt Ihr in der Gruppe). Fahrt mit der Maus über einen Ort, um zu lesen, wer dort gehört wurde."
L.LJ_EXPLAIN_LEND = "Standardmäßig an; das Kästchen steht in den Werkzeugen und in den Optionen. Wenn Ihr allein seid, wird ein Verbündeter, der zu einer Eroberung oder Schlacht auf Eurem Layer will, ohne Klick in Eure Gruppe eingeladen und verlässt sie automatisch, sobald er versetzt wurde. Wenn Ihr eine eigene Gruppe anführt oder in einer Warteschlange seid, kommt niemand ohne Euch herein: Der Chat nennt Euch den Namen, und Ihr klickt, um einzuladen. Manchmal kann das Spiel stattdessen Euch auf seinen Layer versetzen. Nie in einer Instanz."
L.LJ_EXPLAIN_RAID = "Standardmäßig aus. Wenn Ihr einen Schlachtzug anführt oder dort Assistent seid, werden Verbündete, die auf Euren Layer wollen, ohne Klick eingeladen, höchstens 10 gleichzeitig, solange Plätze frei sind, und gehen automatisch, sobald sie versetzt wurden. Benötigt „Meinen Layer teilen“."
L.LJ_CODES = "Die Layer-Codes"
L.LJ_EXPLAIN_CODES = "Das Spiel verbirgt die Layernummern, deshalb gibt Overlord den Layern eigene Codes, zum Beispiel OL37: Spieler, die einander sehen oder in derselben Gruppe sind, teilen am Ende denselben. Ein Alarm nennt den Code dessen, der erobert oder angreift; Eurer steht oben links im Overlord-Fenster und kann sich ändern. Wenn ein Alarm (deiner) anfügt, läuft die Eroberung auf Eurem Layer: Das ist bewiesen. Ein anderer Code beweist nichts, dieselbe Nummer ohne (deiner) ebenso wenig."
L.LJ_EXPLAIN_SPOT = "Eroberer gesichtet: Wenn das Spiel Euch einen Feind zeigt, der einen Punkt Eurer Front erobert, setzt Overlord das Banner seiner Fraktion neben seine Namensplakette und meldet es im Chat. Ihn zu sehen ist der sicherste Beweis: Er ist auf Eurem Layer."
L.CAPTOR_SPOTTED = "Eroberer gesichtet: %s (%s) ist in Sicht, auf deinem Layer."
L.LJ_YOUR_LAYER = "Euer Layer: %s"
L.LJ_CLICK_HINT = "Klick: aktuelle Eroberungen und Schlachten, wie Ihr auf einen Layer kommt und Euren teilt"
L.LJ_YOURS = "(deiner)"
L.LJ_LAYER_UNKNOWN = "unbekannt"
L.LJ_ERR_INSTANCE = "In Instanzen und Schlachtfeldern nicht verfügbar."
L.CHAT_BADGES_LABEL = "Rangabzeichen im Chat"
L.CHAT_BADGES_TOOLTIP = "Das Abzeichen der fünf höchsten Overlord-Ränge links neben dem Namen eines solchen Spielers im Chat. Nie bei Flüsternachrichten."
L.FIGHT_ALERTS_LABEL = "Warnungen bei großen Schlachten"
L.FIGHT_ALERTS_TOOLTIP = "Eine Chatzeile, wenn ein Kampf an einer Front oder in einer Zone 100 oder mehr ehrenhafte Siege in 5 Minuten erreicht, überall auf der Welt; erneut nur, wenn er sich verdoppelt (200, 500, 1000 …)."
L.GROUP_ALERTS_LABEL = "Warnungen bei PvP-Gruppen"
L.GROUP_ALERTS_TOOLTIP = "Eine Chatzeile, wenn ein Spieler Eurer Fraktion eine PvP-Gruppe startet, der Ihr beitreten könnt, mit einem Link zum Anmelden. Höchstens eine Zeile alle 5 Minuten."
L.JOIN_LAYERS_LABEL = "Meinen Layer teilen"
L.JOIN_LAYERS_TOOLTIP = "Ein Verbündeter, der zu einer Eroberung oder Schlacht auf Eurem Layer will, wird ohne Klick in Eure Gruppe eingeladen und verlässt sie, sobald er versetzt wurde. Nur wenn Ihr allein seid, nie in einer Instanz oder Warteschlange. Manchmal kann das Spiel stattdessen Euch auf seinen Layer versetzen."
L.JOIN_RAID_LABEL = "Meinen Schlachtzug für Layer-Anfragen öffnen"
L.JOIN_RAID_TOOLTIP = "Wenn Ihr einen Schlachtzug anführt oder dort Assistent seid, werden Verbündete, die auf Euren Layer wollen, ohne Klick eingeladen, höchstens 10 gleichzeitig, solange Plätze frei sind. Sie gehen von selbst, sobald sie versetzt wurden. Benötigt „Meinen Layer teilen“. Nie in einer Instanz oder einer Schlachtfeld-Warteschlange."
L.FIGHT_ALERT = "Schlacht in %s: %d+ ehrenhafte Siege in 5 Min."
L.MAP_WORLD_OVERLAYS_LABEL = "Overlord auf der Weltkarte"
L.SETTINGS_BUTTON_TOOLTIP     = "Öffnet die Overlord-Einstellungen."
L.SETTINGS_OPEN_UNAVAILABLE   = "Einstellungen sind gerade nicht verfügbar. Esc, dann Optionen, dann AddOns."
L.SCALE_CURRENT     = "Panel-Skalierung: %.1f (Bereich %.1f bis %.1f)."
L.SCALE_SET         = "Panel-Skalierung: %.1f."
L.ATTACK            = "Angreifen!"
L.LOCKED            = "Gesperrt"
L.NEXT_OBJECTIVE_HEADER   = "Nächstes Ziel"
L.NEXT_OBJECTIVE_COLLAPSE = "Nächstes Ziel ausblenden"
L.NEXT_OBJECTIVE_NONE = "Kein Ziel verfügbar"
L.NEXT_OBJECTIVE_NO_FRONT = "Außerhalb einer Kriegsfront"
-- Outside a war front: one short line for the player's race (faction fallback).
L.HOME_MOTTOS = {
    Human = "Sturmwind steht noch.",
    Dwarf = "Eisenschmiede hält stand.",
    Gnome = "Gnomeregan ersteht neu!",
    NightElf = "Unter Elunes Blick.",
    Orc = "Lok'tar ogar!",
    Troll = "Die Geister wachen, Mann.",
    Scourge = "Die Dunkle Fürstin wacht.",
    Tauren = "Die Erdenmutter führt.",
    Skyborne = "Der Gesang der Winde.",
    Alliance = "Für die Allianz!",
    Horde = "Für die Horde!",
}
L.NEXT_OBJECTIVE_OUTSIDE_FRONT = "Betritt eine Kriegsfront, um dein nächstes Ziel zu sehen."
L.GUIDE_BAR_LABEL           = "Anleitung"
L.GUIDE_CLOSE               = "Schließen"
L.GUIDE_TITLE               = "Anleitung"
L.GUIDE_PAGE_INDICATOR      = "Seite %d / %d"
L.GUIDE_PREV                = "Zurück"
L.GUIDE_NEXT                = "Weiter"
L.GUIDE_PAGE2_TITLE         = "Eroberungen & Ressourcen"

-- Shard
L.SHARD_TOOLTIP_TITLE          = "Layer"
L.SHARD_TOOLTIP_CURRENT        = "Euer Layer: %s"
L.SHARD_TOOLTIP_PLAYERS_HEADER = "Spieler auf Eurem Layer:"
L.SHARD_TOOLTIP_UNDETECTED     = "Noch kein Code. Er kommt, sobald Ihr hier einem anderen Overlord-Spieler begegnet seid oder eine Eroberung beginnt."
L.SHARD_TOOLTIP_HINT     = "(deiner) in einem Alarm: gleicher Layer, bewiesen. Eine Nummer allein beweist nichts. Zwei verschiedene Codes können derselbe Layer sein: Spieler, die sich dort nicht gesehen haben und nicht in derselben Gruppe sind, behalten jeweils ihren eigenen."
L.SHARD_TOOLTIP_GROUP_HEADER = "Eure Gruppe, Layer nicht bewiesen (vielleicht Eurer):"
L.SHARD_ALERT_TAG              = " layer #%s"
L.SHARD_ALERT_NAME_TAG         = ", layer #%s"
L.SHARD_ALERT_NAME_TAG_OURS         = ", layer #%s (deiner)"

L.ASSAULT_LAUNCHED    = "Angriff auf %s gestartet!"
L.CAPTURE_LAUNCHED    = "Eroberung von %s gestartet!"
L.GO_TO_ZONE          = "Geht zu %s (%.1f, %.1f) zum Erobern!"
L.ENEMY_CONTROL_MSG   = "%s ist unter feindlicher Kontrolle. Erobert zuerst die Voraussetzungen."
L.CAPTURE_BLOCKED_RULES = "%s kann noch nicht erobert werden (Front-Waffenstillstand oder Voraussetzungen)."
-- 2.0.3: from the truce retirement (Zones.TRUCELESS_FROM) there is no truce to name.
L.CAPTURE_BLOCKED_RULES_NOTRUCE = "%s kann noch nicht erobert werden (Voraussetzungen)."
L.ZONE_IS_LOCKED      = "%s ist gesperrt."
L.ALREADY_IN_PROGRESS = "%s bereits in Bearbeitung..."
L.ZONE_UNDER_CONTROL  = "%s wird durch %s kontrolliert."

-- Zones
L.CAPTURE_CANCELLED  = "Eroberung von %s abgebrochen! Voraussetzungen verloren."
L.CAPTURE_CANCELLED_BY = "Eroberung von %s abgebrochen: %s gehört euch nicht."
L.ZONE_NOW_AVAILABLE = "%s ist jetzt zur Eroberung verfügbar!"

-- ZoneControl
L.ENTERED_ZONE       = "Ihr habt %s betreten! Eroberung gestartet!"
L.CAPTURE_NEEDS_PVP = "%s: Aktiviert PvP (/pvp), um dieses Ziel zu erobern."
L.AUTO_DISMOUNT_CAPTURE_CIRCLE = "Ihr fliegt in %s: automatisches Absteigen in %d Sekunden."
L.AUTO_DISMOUNT_MINE_CIRCLE    = "Ihr fliegt im Minenkreis %s: automatisches Absteigen in %d Sekunden."
L.HOLD_TIMER_STARTED = "Haltetimer für %s gestartet (%d:%02d). Bleibt in der Zone!"
L.CAPTURE_SYNC_WAITING = "Anfängliche Sync ausstehend: Eroberung von %s vorübergehend blockiert."
L.ZONE_CONTESTED_OUTNUMBER = "%s ist umkämpft! Feinde in Überzahl (%d vs %d)."
L.ZONE_CONTESTED_EVEN      = "%s ist umkämpft! Kräfte ausgeglichen (%d vs %d)."
L.ZONE_SECURED       = "%s gesichert! Eroberung läuft weiter."
L.BACK_IN_ZONE       = "Ihr seid zurück in %s! Eroberung läuft weiter."
L.LEFT_ZONE          = "Ihr habt %s verlassen! Fortschritt sinkt..."
L.CAPTURE_LOST       = "Eroberung von %s verloren! Kehrt dorthin zurück, um neu zu beginnen."
L.CAPTURE_LOST_HELD = "%s: Eroberung von Verteidigern zurückgedrängt, die du nicht siehst. Sie beginnt in %d Min. von selbst neu, oder sofort, wenn ihr mehr als sie auf dem Punkt seid."
L.ENEMY_CAPTURE_REVERSED = "Feindliche Eroberung von %s rückgängig! Zone gesichert."
-- 2.4.0 (ZoneDefense): defenders the capturer cannot see, and a capture on hold.
L.DEFENSE_UNSEEN_ATTACKER = "%s: %s erobert von dort, wo du ihn nicht siehst (anderer Layer). Allein hältst du einen einzelnen Angreifer 1 Minute auf; zu zweit oder mehr, und mindestens so viele wie sie, drängt ihr ihn zurück. Gemeldete Verteidiger: %d."
L.DEFENSE_UNSEEN_ATTACKER_INFO = "%s: %s erobert hier und du siehst keinen Feind: wahrscheinlich ein anderer Layer, wo ihr euch weder sehen noch aufhalten könnt."
L.CAPTURE_UNSEEN_ALLY = "%s: %s erobert diesen Punkt bereits, außer Sicht: anderswo auf dem Punkt oder auf einem anderen Layer. Du folgst seinem Timer; deine eigene Eroberung kann nicht starten, solange seine läuft."
L.CAPTURE_UNSEEN_ENEMY = "%s: %s erobert diesen Punkt und du siehst ihn nicht: außer Sicht auf dem Punkt oder auf einem anderen Layer, wo ihr euch weder sehen noch aufhalten könnt. Hier kann keine Eroberung starten, solange seine läuft."
L.CAPTURE_UNSEEN_DEFEND = "%s: %s erobert diesen Punkt und du siehst ihn nicht: außer Sicht auf dem Punkt oder auf einem anderen Layer. Deine Anwesenheit zählt: Allein hältst du einen einzelnen Angreifer 1 Minute auf; zu zweit oder mehr, und mindestens so viele wie sie, drängt ihr seine Eroberung zurück."
L.DEFENSE_UNSEEN_DEFENDERS = "%s: %d Verteidiger, die du nicht siehst, halten diesen Punkt (anderer Layer). Deine Eroberung geht zurück: Seid mehr als sie auf dem Punkt, in einer Gruppe."
L.DEFENSE_UNSEEN_DELAY = "%s: Ein Verteidiger, den du nicht siehst, steht auf diesem Punkt (anderer Layer). Allein verzögert er deine Eroberung um höchstens 1 Minute; ein zweites Mitglied deiner Gruppe auf dem Punkt beendet das Warten."
L.CAPTURE_ON_HOLD_RETAKE = "%s: Belagerung pausiert, mehrere Punkte wurden dahinter eingenommen. Erobert sie zurück, %s zuerst, binnen %d Min.: Fehlt nur noch einer, läuft sie dort weiter, wo sie stand."
L.CAPTURE_TAKEN_BEHIND = "%s: %s wurde hinter dir eingenommen. Deine Eroberung läuft weiter: Schickt ein paar Spieler, um es zurückzuholen."
L.FORTRESS_NEEDS_PLAYERS = "%s: Für eine Festung braucht ihr mindestens %d Spieler eurer Fraktion darauf (%d gezählt). Bildet eine Gruppe oder einen Schlachtzug, damit alle gezählt werden; mit weniger startet die Eroberung nicht, und eine laufende geht zurück."
L.CAPTURE_RELIEVED = "%s: %s hat den Punkt verlassen, du führst die Eroberung fort."
L.CAPTURE_HANDED_ON = "%s: %s führt deine Eroberung fort."
L.ZONE_CAPTURED_BY   = "%s wurde durch %s erobert!"
L.TOTAL_VICTORY_MSG  = "   TOTALER SIEG: %s!   "
L.TOTAL_VICTORY_FRONT_MSG = "   TOTALER SIEG: %s! Front: %s   "

-- LeaderboardUI
L.LB_TITLE         = "RANGLISTE"
L.LB_SEARCH_PLACEHOLDER = "Spieler oder Gilde..."
L.LB_SEARCH_EMPTY = "Keine Treffer"
L.LB_SEARCH_WORKING = "Suche..."
L.LB_BUTTON        = "Rangliste"
L.LB_BUTTON_TOOLTIP = "Wöchentliche ES- und Eroberungs-Rangliste öffnen"
L.HOF_BUTTON        = "Ruhmeshalle"
L.HOF_BUTTON_TOOLTIP = "Ruhmeshalle öffnen: Ehrungen, Heldentaten und Spender"
L.DISCORD_BUTTON = "Discord"
L.DISCORD_BUTTON_TOOLTIP = "Discord-Server beitreten"
L.GUILD_BUTTON = "Gilde"
L.GUILD_BUTTON_TOOLTIP = "Gildenfenster öffnen: Befehle, Sammelrufe, Krieg, Herausforderung und deine Todesstöße je feindlicher Gilde"
L.DISCORD_POPUP_TITLE = "Discord-Server beitreten"
L.DISCORD_POPUP_HINT = "Öffnet Discord im Browser und fügt den Einladungslink unten ein."
L.DISCORD_URL_LABEL = "Discord-Einladungslink"
L.DISCORD_POPUP_COPY_HINT = "URL markiert: kopieren (Strg+C)"
L.CONTACT_BUTTON = "Kontakt"
L.CONTACT_BUTTON_TOOLTIP = "Den Autor auf X kontaktieren"
L.CONTACT_POPUP_TITLE = "Den Autor kontaktieren"
L.CONTACT_POPUP_HINT = "Öffnet X im Browser und fügt den Link unten ein."
L.CONTACT_URL_LABEL = "X-Profil des Autors"
L.WEBSITE_BUTTON = "Webseite"
L.WEBSITE_BUTTON_TOOLTIP = "Die Overlord-Webseite öffnen"
L.WEBSITE_POPUP_TITLE = "Overlord-Webseite"
L.WEBSITE_POPUP_HINT = "Öffnet Euren Browser und fügt den Link unten ein."
L.WEBSITE_URL_LABEL = "Adresse der Webseite"
L.HOF_TITLE = "Ruhmeshalle"
L.HOF_SECTION_EMPTY = "Noch keine Einträge."
L.HOF_CAT_GUILD = "Gildenehren"
L.HOF_CAT_PLAYER = "Spielerehren"
L.HOF_CAT_LIFETIME = "Eure Heldentaten"
L.HOF_PROGRESS_COUNT = "%d / %d"
L.HOF_CAT_ALLIANCE = "Allianz"
L.HOF_CAT_HORDE = "Horde"
L.HOF_CAT_WEEKLY = "Wochenleistungen"
L.HOF_CAT_DONORS = "Spender"
L.HOF_CAT_BETA = "Beta"
L.HOF_CAT_BETA_WEEK = "Woche %d"
L.HOF_DONOR_LINE = "Über 100 Gold für die Kriegskasse"
L.HOF_POINTS_LABEL = "Erfolgspunkte der Kriegsfronten"
L.HOF_RECENT_TITLE = "Neueste Erfolge"
L.HOF_PROGRESS_TITLE = "Fortschrittsübersicht"
L.HOF_PROGRESS_TOTAL = "Erhaltene Ehren"
L.HOF_SEARCH_NO_RESULTS = "Keine passenden Ehren."
L.HOF_WEEKLY_PLAYER_RANK_LINE = "Beta Woche %d, Kämpfer: Platz %d"
L.HOF_WEEKLY_GUILD_RANK_LINE = "Beta Woche %d, Gilden: Platz %d"
L.HOF_WEEKLY_CAPTURE_RANK_LINE = "Beta Woche %d, Eroberungen: Platz %d"
L.LB_CAMPAIGN_DATE = "Kampagne %s bis %s"
L.LB_INFO_ENDS = "Kampagne endet in"
L.LB_INFO_RANKED = "Platzierte Spieler:"
L.LB_INFO_RANKED_VALUE = "|cFF4488FF%s Allianz|r · |cFFFF4444%s Horde|r"
L.LB_INFO_YOU = "Du:"
L.LB_INFO_UNRANKED = "noch nicht platziert"
L.LB_INFO_NEXT = "%s ES bis Platz #%d"
L.LB_INFO_FIRST = "Du führst die Rangliste an!"
L.LB_RULESET_LABEL = "%s-Kampagne"
L.LB_RULESET_HOLD = "%s (Bestätigung...)"
L.LB_RULESET_PAUSED = "%s (pausiert - /reload)"
L.RULESET_NAME_PVP = "PvP"
L.RULESET_NAME_NORMAL = "Normal"
L.RULESET_NAME_RP = "RP"
L.RULESET_NAME_RPPVP = "RP-PvP"
L.RULESET_NAME_HARDCORE = "Hardcore"
L.LB_CACHED_REFRESHING = "Gespeicherte Rangliste · wird aktualisiert…"
L.LB_SYNC_RECEIVING = "Ranglistendaten werden empfangen…"
L.LB_SYNC_DONE = "Rangliste ist aktuell"
L.LB_SYNC_TIP_RECEIVING = "Eure Rangliste wird mit erreichbaren verbündeten und feindlichen Overlord-Spielern abgeglichen; Fehlendes trifft nach und nach ein."
L.LB_SYNC_TIP_DONE = "Eure Rangliste stimmt mit euren Nachbarn überein. Neue Siege treffen weiter live ein."
L.LB_SYNC_TIP_PROGRESS = "Schritt %d von 3 · %s Einträge in dieser Sitzung empfangen"
L.LB_COL_CLASS     = "Klasse"
L.LB_COL_RACE      = "Volk"
L.LB_COL_PLAYER    = "Spieler"
L.LB_COL_KILLS     = "ES"
L.LB_COL_MEMBERS = "Mitglieder"
L.LB_COL_RATING = "Wertung"
L.LB_TABLE_PLAYER_KILLS = "Siege der Spieler"
L.LB_TABLE_GUILDS = "Gilden"
L.LB_SORT_HINT = "Klicken, um nach dieser Spalte zu sortieren."
L.LB_COL_KB = "TS"
L.LB_KB_TIP_TITLE = "Todesstöße"
L.LB_KB_TIP_BODY = "Der letzte Treffer gegen einen feindlichen Spieler, der diese Woche einen ehrenhaften Sieg einbrachte."
L.LB_KB_EMPTY = "Diese Woche wurden noch keine Todesstöße gezählt."
L.LB_RATING_TIP_TITLE = "Gildenwertung"
L.LB_RATING_TIP_BODY = "Diese Woche: 1 Punkt pro ehrenhaftem Sieg, %d pro Frontpunkt, den ein Mitglied erobert, %d pro Außenposten und %d pro Festung, die die Gilde erobert."
L.LB_RATING_ROW_POINTS = "%s Punkte"
L.LB_RATING_ROW_KILLS = "Ehrenhafte Siege"
L.LB_RATING_ROW_ZONES = "Frontpunkte (%d x %d)"
L.LB_RATING_ROW_OUTPOSTS = "Außenposten-Eroberungen (%d x %d)"
L.LB_RATING_ROW_KEEPS = "Festungs-Eroberungen (%d x %d)"
L.LB_TOTAL_FORMAT  = "|cFF4488FFAllianz: %d ES|r  |cFFFF4444Horde: %d ES|r"
L.LB_CAPTURES_ALLIANCE = "Allianz: Eroberungen"
L.LB_CAPTURES_HORDE    = "Horde: Eroberungen"
L.LB_CAPTURES_SCROLL_TOOLTIP = "Mausrad zum Scrollen der Liste"
L.LB_KILLS_SCROLL_TOOLTIP     = "Mausrad zum Scrollen der Rangliste"
L.LB_ROW_GUILD = "Gilde: %s"
L.LB_ROW_NO_GUILD = "Gilde unbekannt"
L.LB_GUILD_TIP_SUMMARY = "%d platzierte Mitglieder, %d ES"
L.LB_GUILD_TIP_MORE = "+ %d weitere"
L.LB_GUILD_TIP_TOTAL = "%d ES"
L.LB_GUILD_TIP_CLICK = "Klick: alle Mitglieder"
L.LB_COL_GUILD                = "Gilde"
L.LB_COL_KEEP                 = "Festung"
L.LB_GUILD_EMPTY              = "Noch keine Gilden in der Rangliste."
L.LB_GUILD_KEEP_EMPTY         = "Keine Gilde hält eine Festung."
L.LB_COL_OUTPOST              = "Außenposten"
L.LB_COL_CAPTURES             = "Eroberungen"
L.LB_OUTPOST_EMPTY            = "Noch keine Außenposten-Eroberungen."
L.LB_OUTPOST_CAPTURED_BY      = "Erobert von %s"
L.OUTPOST_SHORT               = "Außenposten"
L.OUTPOST_LOCH_MODAN_NAME     = "Katrells Zuflucht"
L.OUTPOST_ARATHI_NAME         = "Sages Turm"
L.OUTPOST_DUROTAR_NAME        = "Stachelhauerhof"
L.OUTPOST_ELWYNN_NAME         = "Donnerfälle"
L.OUTPOST_ASHENVALE_NAME      = "Shobek'Aran"
L.OUTPOST_NEUTRAL             = "Unbeansprucht"
L.OUTPOST_CAPTURING           = "Eroberung läuft…"
L.OUTPOST_NO_GUILD            = "Tretet einer Gilde bei, um erobern zu können."
L.OUTPOST_HOLD_STARTED        = "Eroberung von %s (%d Min)…"
L.OUTPOST_CAPTURE_LOST        = "%s: Eroberung verloren."
L.OUTPOST_UNDER_ATTACK        = "%s wird angegriffen!"
L.OUTPOST_CONTESTED_OUTNUMBER = "%s: Eroberung umkämpft! %d Feinde gegen %d von euch, eure Eroberung sinkt."
L.OUTPOST_CONTESTED_EVEN      = "%s: Eroberung umkämpft! %d Feinde gegen %d von euch, eure Eroberung ruht."
L.OUTPOST_INDICATOR_TITLE     = "|cFFFFFF00Gilden-Eroberung|r"
L.OUTPOST_DEFENSE_TITLE       = "|cFFFFFF00Gilden-Verteidigung|r"
L.OUTPOST_ON_POINT            = "Ihr steht im Außenposten-Feld."
L.OUTPOST_ASSAULT_READY       = "Angriff möglich: Feld %d Min halten."
L.OUTPOST_PANEL_HELD          = "Gehalten von %s"
L.OUTPOST_CAPTURE_ALERT_FRIENDLY = "%s wird jetzt von Gilde %s gehalten!"
L.OUTPOST_CAPTURE_ALERT_ENEMY    = "%s erobert von Gilde %s (%s)!"
L.OUTPOST_DEFENDER_UNDER_ATTACK = "%s: Eure Gilde wird angegriffen (%s)!"
L.OUTPOST_DEFENDER_UNDER_ATTACK_BY = "%s: Eure Gilde wird von Gilde %s angegriffen (%s)!"
L.OUTPOST_ALLIED_UNDER_ATTACK = "%s: Verbündete Gilde %s wird angegriffen (%s)!"
L.OUTPOST_ENEMY_ASSAULT      = "%s: %s greift an!"
L.OUTPOST_ENEMY_ASSAULT_VS   = "%s: %s greift %s an!"
L.OUTPOST_ALLY_ASSAULT       = "%s: %s hat einen Angriff gestartet."
L.OUTPOST_ALLY_ASSAULT_VS    = "%s: %s hat einen Angriff auf %s gestartet."
L.OUTPOST_YIELDED           = "%s: %s hat die Eroberung gleichzeitig gestartet und macht allein weiter. Ihr zählt dafür mit."

L.POPUP_OK = "Verstanden"
L.POPUP_WELCOME_TITLE_ALLIANCE = "Für die Allianz"
L.POPUP_WELCOME_TITLE_HORDE    = "Für die Horde"
L.POPUP_WELCOME_BODY           = "Willkommen auf dem Schlachtfeld, |cFFFFD100%s|r.\n\nGeht zu einer |cFFFFD100|Haddon:Overlord:panel|hKriegsfront|h|r und lest die |cFFFFD100Anleitung|r (Schaltfläche |cFFFFD100Anleitung|r im Overlord-Fenster, geöffnet über den Minimap-Knopf oder |cFFFFD100/ov show|r)."
L.POPUP_WELCOME_NAME_FALLBACK  = "Champion"
L.POPUP_WELCOME_GUIDE_BTN      = "Anleitung öffnen"
L.POPUP_UPDATE_FOREVER_1000_TITLE = "Overlord Forever"
L.POPUP_UPDATE_FOREVER_1000_BODY  = "|cFFFFD100Der Krieg hat begonnen:|r Jeder ehrenhafte Sieg in der offenen Welt zählt in der Overlord-Rangliste, auf jeder Stufe.\n\n|cFFFFFFFFDie Kriegsfronten|r\n• |cFFFFD100Arathihochland|r, |cFFFFD100Loch Modan|r, |cFFFFD100Durotar|r, |cFFFFD100Eschental|r, |cFFFFD100Wald von Elwynn|r, |cFFFFD100Rotkammgebirge|r und |cFFFFD100Vorgebirge des Hügellands|r.\n• Nur offene Welt: Schlachtzüge, Dungeons und Schlachtfelder bleiben ausgeschlossen.\n\nEin |cFFFFD100Gildenaußenposten|r erwartet Euch an jeder Kriegsfront."
L.FEATURED_FRONT_ACTIVITY_TITLE      = "Kürzliche Aktivität (letzte 5 Min.)"
L.FEATURED_FRONT_ACTIVITY_DASH       = "..."
L.FEATURED_FRONT_ACTIVITY_JUST_NOW   = "gerade eben"
L.FEATURED_FRONT_ACTIVITY_MIN_AGO    = "vor %d Min."
L.FEATURED_FRONT_ACTIVITY_KILLS      = "%d+ ES"
L.FEATURED_FRONT_ACTIVITY_KILL_ONE    = "1+ ES"
L.FEATURED_FRONT_ACTIVITY_CAPTURE_ONE = "1+ Eroberung"
L.FEATURED_FRONT_ACTIVITY_CAPTURES    = "%d+ Eroberungen"

L.ZONE_WAYPOINT_BLOCKED = "|cFFFFD100[Overlord]|r Markierung auf dieser Karte nicht möglich."
L.ZONE_WAYPOINT_FAIL    = "|cFFFFD100[Overlord]|r Kartenmarkierung konnte nicht erstellt werden."

-- MapMarkers
L.MAP_AVAILABLE       = "VERFÜGBAR"
L.MAP_LOCKED          = "GESPERRT"
L.MAP_NEUTRAL         = "NEUTRAL"
L.MAP_SYNC_PENDING    = "SYNC LÄUFT"
L.FRONT_ZONES_HEADER = "Zonen von %s:"
L.TOOLTIP_NO_FRONT    = "Nicht an einer Front"
L.DISABLED_IN_INSTANCE    = "Overlord ist in Instanzen deaktiviert."
L.MM_NEUTRAL          = "Neutral"
L.ZONE_NEUTRAL        = "Neutral"

-- ZoneIndicator
L.INDICATOR_TITLE = "|cFFFFFF00Eroberungszone|r"
L.INDICATOR_CLICK_WAYPOINT = "Linksklick: Wegpunkt setzen"
L.IN_THE_ZONE     = "Ihr seid in der Zone!"
L.INDICATOR_DISMOUNT_TO_CAPTURE = "Steigt ab."
L.INDICATOR_ENABLE_PVP = "Aktiviert PvP (/pvp)."
L.INDICATOR_STEALTH_TO_CAPTURE   = "Verlasst die Tarnung zum Erobern."
L.INDICATOR_HUD_DISABLED         = "Kehrt zur Eroberungszone zurück."
L.DISTANCE_FORMAT = "Entfernung: ~%.0f m"
L.COORDS_FORMAT   = "Koords: %.1f, %.1f"

-- Siege
L.SIEGE_COOLDOWN_LABEL = "Waffenstillstand (%s)"
L.MAP_CAPITAL_LABEL = "Hauptstadt"
L.FORCES_PRESENT = "%d %s in der Nähe"
L.NOT_IN_WARZONE = "Nicht in einer Kriegszone"

-- Combat

-- Manuelle Goldverträge

-- Domination
L.DOMINATION_LABEL = "Wöchentliche Gebietsdominanz"

-- Sync
L.SYNC_CAPTURED_FRIENDLY = "%s erobert durch %s!"
L.SYNC_CAPTURED_ENEMY    = "%s eingenommen durch %s!"
L.SYNC_CAPTURED_ENEMY_BY = "%s eingenommen durch %s (%s)!"
L.SYNC_CATCHUP_ENEMY     = "Nachtrag: %s hat %s eingenommen."
L.ENEMY_CAPTURING        = "%s: Angriff durch %s!"
L.ENEMY_CAPTURING_BY     = "%s: Angriff durch %s (%s)!"
L.SYNC_REQUESTED        = "Sync angefordert. Ihr solltet den aktuellen Stand in Kürze erhalten."
L.SYNC_WHISPER_SENT     = "Sync-Anfrage per Addon-Flüstern an %s gesendet."
L.FACTION_CALL_TOOLTIP_TITLE = "Fraktion rufen"
L.FACTION_CALL_BUTTON       = "Kriegshorn"
L.GENERAL_BUTTON            = "Kommando"
L.FACTION_CALL_TOOLTIP  = "Öffnet die Kriegshörner. Das Horn der Fraktion sendet allen Verbündeten Eurer Fraktion mit Overlord eine Schlachtzugswarnung mit Eurer Front und Zone."
L.FACTION_CALL_TOOLTIP_SHARED = "Einmal alle 4 Stunden für die ganze Fraktion: nur ein Herold gleichzeitig."
L.FACTION_CALL_TOOLTIP_CD = "Verfügbar in %s"
L.FACTION_CALL_COOLDOWN_SHARED = "Fraktionsruf in Abklingzeit: ein Verbündeter rief kürzlich (%s verbleibend)."
L.FACTION_CALL_SENT     = "Ruf an alle Overlord-Verbündeten Eurer Fraktion gesendet."
L.FACTION_CALL_RECEIVED = "%s ruft die Fraktion: %s (%s)!"
L.FACTION_CALL_RECEIVED_NO_ZONE = "%s ruft die Fraktion: %s!"
L.FACTION_CALL_RECEIVED_GENERIC = "%s ruft die Fraktion!"
L.GUILD_CALL_TOOLTIP_TITLE = "Gilde rufen"
L.GUILD_CALL_TOOLTIP = "Das Horn der Gilde sendet Euren Gildenmitgliedern mit Overlord eine Schlachtzugswarnung mit Eurer Zone und Position, überall außerhalb von Instanzen."
L.GUILD_CALL_TOOLTIP_SHARED = "Einmal alle 10 Minuten für die ganze Gilde."
L.GUILD_CALL_COOLDOWN = "Gildenruf in Abklingzeit: ein Gildenmitglied rief kürzlich (%s verbleibend)."
L.GUILD_CALL_SENT = "Ruf an Eure Gildenmitglieder mit Overlord gesendet."
L.GUILD_CALL_FAILED = "Der Gildenruf konnte nicht gesendet werden."
L.GUILD_CALL_NO_GUILD = "Ihr seid in keiner Gilde."
L.GUILD_CALL_RECEIVED = "%s ruft die Gilde zu den Waffen: %s!"
L.GUILD_CALL_RECEIVED_GENERIC = "%s ruft die Gilde zu den Waffen!"
L.CORNER_WIDGET_LABEL = "Eck-Widget"
L.CORNER_WIDGET_TOOLTIP = "Ein kleiner Overlord-Knopf, den du überallhin ziehen kannst. Fahre darüber, um die Gildentabelle und die letzte Aktivität zu sehen; klicke, um Overlord zu öffnen."
L.CORNER_WIDGET_NO_GUILDS = "Diese Woche noch keine Gilde in der Rangliste."
L.CORNER_WIDGET_QUIET = "Keine Kämpfe in den letzten 5 Minuten."
L.CORNER_WIDGET_HINT = "Klick: Overlord öffnen. Ziehen: verschieben."
L.ARENA_TIP_TITLE = "Arena der Gurubashi"
L.ARENA_TIP_BODY = "Jeder gegen jeden: Jede Gilde nimmt sie jeder anderen ab, auch der eigenen Fraktion. Haltet die Grube 5 Minuten, ohne dass ein lebender Spieler außerhalb eurer Gilde darin ist. Zählt nicht zur Gildenwertung. Siege in der Arena zählen in keiner Rangliste."
L.ARENA_COL_GUILDS = "Gilden diese Woche"
L.ARENA_COL_WHEN = "Wann"
L.ARENA_COL_TAKEN = "Erobert von (Vorbesitzer)"
-- 2.8.1: War Room, My Guild, watched sites, personal feats.
L.WR_TITLE = "Kriegsraum"
L.WR_TAB_WARROOM = "Kriegsraum"
L.WR_TAB_MYGUILD = "Meine Gilde"
L.WR_UNCLAIMED = "Unbesetzt"
L.WR_FEATURED = "Offene Front (+1 Platin/ES)"
L.WR_WATCH_ON = "%s wird beobachtet."
L.WR_WATCH_OFF = "%s wird nicht mehr beobachtet."
L.WR_WATCHED_COUNT = "Beobachtet: %d"
L.WR_ARENA_NAME = "Arena der Gurubashi"
L.WR_NO_GUILD = "Tritt einer Gilde bei, um Ziele, Besitz, Mitglieder und Rivalen zu sehen."
L.WR_RANK_FIRST = "Platz 1 diese Woche!"
L.WR_RANK_UNRANKED = "Nicht platziert"
L.WR_GAP_KILLS = "+%s ES, um %s zu überholen (#%d)"
L.WR_HOLDINGS_HEADER = "Gildenbesitz"
L.WR_NO_HOLDINGS = "Derzeit keine Burg, kein Außenposten, keine Arena."
L.WR_TOP_MEMBERS_HEADER = "Top-Mitglieder (Woche)"
L.WR_NO_MEMBERS = "Noch keine Wochenaktivität synchronisiert."
L.WR_HK_SHORT = "ES"
L.WR_WATCH_UNKNOWN = "Unbekannter Ort „%s“. Orte: %s"
L.WR_ERR_INSTANCE = "In Instanzen und Schlachtfeldern nicht verfügbar."
L.WR_BUTTON_LABEL = "Kriegsraum"
L.WR_BUTTON_TIP = "Öffnet den Kriegsraum: Bedrohungen, Gelegenheiten, Siege der Woche und Stadtanführer (/ov war)."
L.WR_ARENA_WATCH_ALERT = "[Beobachtet] %s (%s) hat die Arena der Gurubashi erobert!"
L.WR_THREATS = "Bedrohungen"
L.WR_CHANCES = "Gelegenheiten"
L.WR_NO_THREATS = "Keine feindliche Eroberung im Gange."
L.WR_NO_CHANCES = "Gerade keine ruhige Front zum Angreifen."
L.WR_CHANCES_WAIT = "Ruhige Fronten erscheinen nach deinen ersten 5 Minuten online."
L.WR_TO_FINISH = "fertigstellen %d%%"
L.WR_CHANCE_COUNT = "Punkte %d · Orte %d"
L.WR_SITES_COUNT = "Orte %d"
L.WR_TIP_FRONT = "Front: %s"
L.WR_TIP_ATTACKER = "Angreifer: %s"
L.WR_TIP_HOLDER = "Besitzer: %s"
L.WR_TIP_PROGRESS = "Eroberung: %d%%"
L.WR_TIP_POINTS = "Angreifbare Punkte: %d"
L.WR_TIP_SITES = "Burgen und Außenposten, die deine Fraktion nicht hält: %d"
L.WR_TIP_QUIET = "Kein Kampf an dieser Front in den letzten 5 Minuten."
L.WR_CLICK_FRONT = "Klick: diese Front im Fenster und auf der Karte zeigen. Rechtsklick: PvP-Gruppen."
L.WR_CLICK_SITE = "Klick: Wegpunkt auf diesen Ort setzen. Rechtsklick: PvP-Gruppen."
L.WR_ASSAULT_LEFT = "Punkte bis zum Sturm: %s - %s"
L.WR_ASSAULT_OPEN = "%s kann %s stürmen"
L.WR_ASSAULT_LIVE = "%s stürmt %s (%d%%)"
L.WR_CAPITAL_HELD = "%s hält %s"
L.WR_WINS = "Siege: %s - %s"
L.WR_FIGHTING = "%d ES (5 Min.)"
L.WR_VICTORY_TIP = "Eine Front gewinnt, wer alle anderen Punkte hält und dann die feindliche Hauptstadt einnimmt, ab 60 Minuten nach Öffnung der Front. Die Frontlinie rückt dann auf die feindliche Stadt vor."
L.WR_RANKS_SUMMARY = "ES #%s · Wertung #%s (%s Pkt.)"
L.WR_KILLS_LINE = "Gesamt: %s ES"
L.WR_OBJ_PASS = "Um %s (#%d) zu überholen: Burg x%d, Außenposten x%d oder Punkt x%d"
L.WR_OBJ_THREAT = "%s (#%d) überholt euch mit: Burg x%d, Außenposten x%d oder Punkt x%d"
L.WR_OBJ_TOP = "Erste in der Gildenwertung diese Woche!"
L.WR_VS_HEADER = "Gilde gegen Gilde (Woche)"
L.WR_VS_TOOK = "Erobert"
L.WR_VS_LOST = "Verloren"
L.WR_NO_VS = "Diese Woche hat kein Ort zwischen deiner Gilde und einer anderen den Besitzer gewechselt."
L.WR_HOURS_HEADER = "Stoßzeiten (eroberte Orte diese Woche, deine Uhrzeit)"
L.WR_HOURS_TIP = "%d:00 Uhr: %d erobert, %d von deiner Gilde"
L.WR_NO_HOURS = "Diese Woche wurde noch keine Burg und kein Außenposten erobert."
L.WR_WATCH_MENU = "Beobachtete Orte: Eroberungsmeldungen überall"
L.WR_WATCH_TIP = "Klick: beobachtete Orte wählen. Ihre Eroberungsmeldungen erreichen dich überall."
L.HELP_WARROOM = "|cFFFFFF00/ov war|r, |cFFFFFF00/ov myguild|r: Kriegsraum und Gildenfenster; |cFFFFFF00/ov watch <Ort>|r: Burg, Außenposten oder Arena beobachten"
L.FEAT_UNLOCKED_CHAT = "Erfolg freigeschaltet: %s (+%d Pkt.)"
L.FEAT_TITLE_FRONTS_3 = "Frontspäher"
L.FEAT_SUB_FRONTS_3 = "Erobere einen Punkt an 3 verschiedenen Fronten."
L.FEAT_TITLE_FRONTS_6 = "Frontveteran"
L.FEAT_SUB_FRONTS_6 = "Erobere einen Punkt an 6 verschiedenen Fronten."
L.FEAT_TITLE_FRONTS_8 = "Eroberer der Fronten"
L.FEAT_SUB_FRONTS_8 = "Erobere einen Punkt an 8 verschiedenen Fronten."
L.FEAT_TITLE_NEMESIS_1 = "Kopfgeld kassiert"
L.FEAT_SUB_NEMESIS_1 = "Lande 1 Todesstoß gegen eine feindliche Nemesis."
L.FEAT_TITLE_NEMESIS_10 = "Nemesisjäger"
L.FEAT_SUB_NEMESIS_10 = "Lande 10 Todesstöße gegen feindliche Nemesis."
L.FEAT_TITLE_NEMESIS_50 = "Geißel der Legenden"
L.FEAT_SUB_NEMESIS_50 = "Lande 50 Todesstöße gegen feindliche Nemesis."
L.FEAT_TITLE_CAPTOR_1 = "Wachsames Auge"
L.FEAT_SUB_CAPTOR_1 = "Entdecke 1 feindlichen Eroberer auf deinem Layer."
L.FEAT_TITLE_CAPTOR_15 = "Fluch der Eroberer"
L.FEAT_SUB_CAPTOR_15 = "Entdecke 15 feindliche Eroberer auf deinem Layer."
L.FEAT_TITLE_ARENA_1 = "Grubenkämpfer"
L.FEAT_SUB_ARENA_1 = "Erobere die Arena der Gurubashi für deine Gilde."
L.FEAT_TITLE_ARENA_5 = "Grubenchampion"
L.FEAT_SUB_ARENA_5 = "Erobere die Arena der Gurubashi 5-mal."
L.FEAT_TITLE_ARENA_25 = "König der Grube"
L.FEAT_SUB_ARENA_25 = "Erobere die Arena der Gurubashi 25-mal."
L.FEAT_TITLE_SITES_5 = "Außenpostenstürmer"
L.FEAT_SUB_SITES_5 = "Erobere 5 Burgen oder Außenposten."
L.FEAT_TITLE_KEEPS_5 = "Belagerungsmeister"
L.FEAT_SUB_KEEPS_5 = "Erobere jede der 5 Gildenburgen mindestens einmal."
L.FEAT_TITLE_GENERAL_CLAIM = "Banner des Kriegsherrn"
L.FEAT_SUB_GENERAL_CLAIM = "Übernimm das Kommando als General deiner Fraktion."
L.FEAT_TITLE_GENERAL_SLAY = "Generalsbezwinger"
L.FEAT_SUB_GENERAL_SLAY = "Lande den Todesstoß gegen einen feindlichen General."
L.FEAT_TITLE_MINER_100 = "Schürfer"
L.FEAT_SUB_MINER_100 = "Sammle 100 Platin in umkämpften Minen."
L.FEAT_TITLE_MINER_1000 = "Meisterbergmann"
L.FEAT_SUB_MINER_1000 = "Sammle 1.000 Platin in umkämpften Minen."
L.ARENA_EMPTY = "Diese Woche hat niemand die Arena erobert."
L.ARENA_HELD_BY = "%s: gehalten von %s seit %s"
L.ARENA_MINUTES = "%d Min."
L.ARENA_NEED_GUILD = "Arena der Gurubashi: Tretet einer Gilde bei, um sie zu erobern."
L.ARENA_ALREADY_OURS = "Eure Gilde hält die Arena der Gurubashi."
L.ARENA_CONTESTED = "Arena der Gurubashi: Ein Spieler außerhalb eurer Gilde ist in der Grube, die Eroberung ruht."
L.ARENA_HOLD_START = "Arena der Gurubashi: Haltet die Grube %s lang, um sie zu erobern."
L.ARENA_HOLD_LEFT = "Arena der Gurubashi: noch %s."
L.ARENA_TAKEN = "Arena der Gurubashi für eure Gilde erobert!"
L.ARENA_TAKEN_BY_US = "%s hat die Arena der Gurubashi für eure Gilde erobert."
L.ARENA_TAKEN_FROM_US = "%s (%s) hat eurer Gilde die Arena der Gurubashi abgenommen."
L.LB_COL_HELD_BY = "Gehalten von"
L.LB_SITE_FREE = "Unbeansprucht"
L.ARENA_UNCLAIMED = "Unbeansprucht"
L.LB_SITE_HELD_BY = "Gehalten von %s"
L.LB_SITE_WEEK = "Eroberungen diese Woche"
L.GUILD_KILL_ALERT_ENABLED_LABEL = "Warnungen vor feindlichen Gildenraids"
L.GUILD_KILL_ALERT_ENABLED_TOOLTIP = "Warnt im Chat, wenn eine feindliche Gilde mit 5+ Mitgliedern in 5 Minuten 50+ ES erzielt."
L.GUILD_KILL_ALERT = "Gilde %s: %d+ ES von %d+ Mitgliedern%s!"
L.GUILD_KILL_ALERT_FRONT = "Gilde %s: %d+ ES von %d+ Mitgliedern in %s%s!"
L.GUILD_KILL_DIAG_HEADER = "Warnung vor feindlichen Gildenraids: %s, Schwelle %d ES und %d Mitglieder in 5 Min."
L.GUILD_KILL_ALLY_ALERT = "Verbündete Gilde %s wütet: %d+ ES von %d+ Mitgliedern%s!"
L.GUILD_KILL_ALLY_ALERT_FRONT = "Verbündete Gilde %s wütet: %d+ ES von %d+ Mitgliedern in %s%s!"
L.GUILD_KILL_ALLY_ENABLED_LABEL = "Gemetzel verbündeter Gilden"
L.GUILD_KILL_ALLY_ENABLED_TOOLTIP = "Zeigt im Chat in Grün, wenn eine Gilde eurer Fraktion mit 5+ Mitgliedern in 5 Minuten 50+ ES erzielt (höchstens einmal alle 10 Minuten pro Gilde)."
L.GUILD_KILL_DIAG_ALLY = "Gemetzel verbündeter Gilden: %s."
L.GUILD_KILL_DIAG_EMPTY = "In den letzten 5 Minuten keine ES von Gilden empfangen."
L.GUILD_KILL_DIAG_ROW = "%s (%s): %d ES, %d Mitglieder"
L.HELP_GUILD_KILLS = "|cFFFFFF00/ov guildkills [on || off || allies on || allies off || test]|r: Warnung vor feindlichen Gildenraids, Gemetzel verbündeter Gilden"
L.FACTION_CALL_NO_ONLINE  = "Keine Verbündeten Eurer Fraktion online in der Community."
L.FACTION_CALL_COMBAT     = "Fraktionsruf während Kampfsperre nicht möglich."
L.FACTION_CALL_NOT_IN_FRONT = "Ihr müsst auf einer aktiven Kriegsfront sein."
L.FACTION_CALL_TOOLTIP_NOT_IN_FRONT = "Nur auf aktiver Kriegsfront verfügbar."
L.GENERAL_TOOLTIP_TITLE_ALLIANCE = "General der Allianz"
L.GENERAL_TOOLTIP_TITLE_HORDE = "General der Horde"
L.GENERAL_TOOLTIP = "Übernehmt das Kommando. Euer Icon führt alle Verbündeten auf der Kriegskarte. Ein General pro Banner."
L.GENERAL_TOOLTIP_RELEASE = "Erneut klicken, um das Kommando abzugeben."
L.GENERAL_ASSUMED_SELF = "Ihr seid der Allianz-General auf |cFFFFD100%s|r. Das Banner folgt Euren Schritten."
L.GENERAL_ASSUMED_SELF_HORDE = "Ihr seid der Horde-General auf |cFFFFD100%s|r. Das Banner folgt Euren Schritten."
L.GENERAL_RELEASED_SELF = "Ihr habt das Kommando über das Banner abgegeben."
L.GENERAL_SLOT_TAKEN = "General |cFFFFD100%s|r führt bereits das Banner."
L.GENERAL_NOT_LEADER = "Nur der Gruppen- oder Schlachtzug-Anführer kann diese Rolle übernehmen."
L.GENERAL_NOT_ON_FRONT = "Ihr müsst auf einer aktiven Kriegsfront sein."
L.GENERAL_COMBAT = "Kommando kann während Kampfsperre nicht übernommen werden."
L.GENERAL_INSTANCE = "Kommando in Instanzen nicht verfügbar."
L.GENERAL_RECEIVED = "%s übernimmt das Kommando auf |cFFFFD100%s|r!"
L.GENERAL_MAP_TOOLTIP = "General: %s"
L.GENERAL_ENEMY_MAP_TOOLTIP = "Feindlicher General: %s"
L.GENERAL_FALLEN = "General %s ist gefallen! Getötet von %s."
L.GENERAL_COUNTERPART_SLAIN = "Feindlicher General %s wurde von %s erschlagen!"
L.GENERAL_ENEMY_ASSUMED = "Feindlicher General %s führt das Banner auf |cFFFFD100%s|r!"
L.GENERAL_SHARD_UNKNOWN = "Shard anders oder unbekannt."
L.VERSION_OUTDATED      = "Eine neuere Version (%s) ist verfügbar. Bitte aktualisieren!"
L.SPOOF_DETECTED        = "Modifiziertes Addon von %s erkannt: Scheineroberungen blockiert und zurückgesetzt."

-- Anti-farming
L.FARM_KILL_DETECTED  = "Kill-Farming unterdrückt: %s -> %s (%d+ Kills in 5 Min, Statistik nicht gezählt)."

-- Export
L.EXPORT_CLOSE          = "Schließen"
L.FOREVER_FEATURE_UNAVAILABLE = "Auf Overlord Forever nicht verfügbar."

-- Mines / Gold
L.MINE_AZURELODE        = "Azurmine"
L.MINE_DARROW           = "Darrohügel"
L.MINE_ELEMGORGE        = "Elemgorge-Mine"
L.MINE_STONESSPLINTER   = "Steinsplittermine"
L.MINE_JASPERLODE       = "Jaspismine"
L.GOLD_COUNTER          = "Platin: %d / %d"
L.GOLD_HEADER_TIP       = "Verdient Platin in den markierten Kreisen. Vorgebirge des Hügellands: Azurmine und Darrohügel. Silberwald: Elemgorge. Loch Modan: Steinsplitter. Wald von Elwynn: Jaspismine."
L.GOLD_NODE_BONUS       = "+%d Platin (Abbau)"
L.GOLD_FCT_GAIN         = "+%d Platin"
L.GOLD_NOT_ENOUGH       = "Nicht genug Platin (%d nötig)."
L.GOLD_REINFORCE        = "Angriff"

-- Guild Keep
L.GUILD_KEEP_STONETALON     = "Camp Aparaje"
L.GUILD_KEEP_WETLANDS       = "Burg Menethil"
L.GUILD_KEEP_BADLANDS       = "Festung Angor"
L.GUILD_KEEP_CROSSROADS     = "Savannenbastion"
L.GUILD_KEEP_MULGORE        = "Präriefeste"
L.GUILD_KEEP_NEUTRAL        = "Unbeansprucht"
L.GUILD_KEEP_CAPTURING      = "Eroberung läuft…"
L.GOLD_BARRICADE        = "Verstärken"
L.ENEMY_MINING_HORDE     = "Alarm! Die Horde baut Erz ab: %s!"
L.ENEMY_MINING_ALLIANCE  = "Alarm! Die Allianz baut Erz ab: %s!"
L.MINE_NEEDS_PVP        = "%s: Aktiviert PvP (/pvp), um hier abzubauen."
L.MINE_TOOLTIP          = "Platinmine: im Kreis bleiben, um Platin zu verdienen."
L.MINE_ENTERED          = "Ihr habt %s betreten. Platinabbau gestartet."
L.MINE_LEFT             = "Ihr habt %s verlassen. Platinabbau gestoppt."
L.MINE_STOCK            = "Minenreserven: %d / %d"
L.MINE_DEPLETED         = "%s ist erschöpft. Reserven füllen sich mit der Zeit."
L.CATCHUP_PHASE         = "Aufhol-Erfahrung erkannt: Overlord ist in dieser Phase inaktiv."
L.CATCHUP_MAP_BANNER    = "Aufhol-Phase: Overlord inaktiv"


-- ================================================================
-- ZamestoTV (ruRU)
-- ================================================================
elseif Overlord.IsRussianLocale() then

-- Noms des zones
L.ZONE_NAMES = {
    stromgarde = "Крепость Стромгард",
    faldir     = "Бухта Фальдира",
    witherbark = "Деревня Сухокожих",
    goshek     = "Ферма Го'Шека",
    dabyrie    = "Усадьба Дабири",
    refuge     = "Опорный пункт",
    highperch  = "Мост Тандола",
    newstead   = "Стена Торадина",
    hammerfell = "Павший Молот",
    argorok    = "Круг Западного Связывания",
    loch_alliance_capital = "Телсамар",
    loch_horde_capital = "Оплот Мо'грош",
    loch_valley_of_kings = "Долина Королей",
    loch_south_gate_pass = "Застава Южных Ворот",
    loch_silver_stream_mine = "Рудник Серебряных копей",
    loch_algaz_post = "Станция Алгаз",
    loch_farstrider_lodge = "Приют Странников",
    loch_ironband = "Раскопки Сталекрута",
    loch_the_loch = "Озеро Лок",
    loch_stonewrought_dam = "Каменная плотина",
    durotar_tiragarde_keep = "Крепость Тирагард",
    durotar_alliance_fleet = "Утес Колкар",
    durotar_senjin_village = "Деревня Сен'джин",
    durotar_razor_hill = "Колючий холм",
    durotar_deadeye_shore = "Берег Мертвеца",
    durotar_southfury = "Река Строптивая",
    durotar_spirit_rock = "Долина Испытаний",
    durotar_thunder_ridge = "Громовой хребет",
    durotar_drygulch_ravine = "Суходол",
    durotar_dranosh_blockade = "Подступы к Оргриммару",
    elwynn_westbrook = "Гарнизон Западного ручья",
    elwynn_goldshire = "Златоземье",
    elwynn_tower_of_azora = "Башня Азоры",
    elwynn_ridgepoint = "Дозорная башня",
    elwynn_mirror_lake = "Озеро Хрустальное",
    elwynn_fargodeep = "Элвиннский рудник",
    elwynn_jerods_landing = "Пристань Джерода",
    elwynn_stone_cairn = "Озеро Каменных Столбов",
    elwynn_eastvale = "Лесопилка Восточной долины",
    elwynn_invasion_camp = "Аванпост Черной горы",
    ash_astranaar = "Астранаар",
    ash_iris_lake = "Озеро Ирис",
    ash_raynewood = "Приют в Ночных Лесах",
    ash_night_run = "Ночная Поляна",
    ash_bloodtooth_camp = "Лагерь Кровавого Клыка",
    ash_silverwind = "Приют Серебряного Ветра",
    ash_mystral_lake = "Озеро Мистраль",
    ash_fallen_sky_lake = "Озеро Павшего Неба",
    ash_dor_danil = "Обитель Дор'Данил",
    ash_splintertree = "Застава Расщепленного Дерева",
    ash_maestra = "Застава Маэстры",
    ash_zoram_strand = "Зорамское взморье",
    ash_darkshore_road = "Дорога на Темные берега",
    ash_aessina = "Святилище Эссины",
    ash_stardust = "Руины Звездной Пыли",
}

L.FRONT_ARATHI_NAME = "Нагорье Арати"
L.FRONT_LOCH_MODAN_NAME = "Лок Модан"
L.FRONT_DUROTAR_NAME = "Дуротар"
L.FRONT_ELWYNN_NAME = "Элвиннский лес"
-- Libelle court pour le menu front (bouton): mapName reste le nom complet pour alertes / carte.
L.FRONT_ARATHI_DROPDOWN = "Арати"
L.FRONT_LOCH_MODAN_DROPDOWN = "Лок Модан"
L.FRONT_DUROTAR_DROPDOWN = "Дуротар"
L.FRONT_ELWYNN_DROPDOWN = "Элвинн"
L.FRONT_ASHENVALE_NAME = "Ясеневый лес"
L.FRONT_ASHENVALE_DROPDOWN = "Ясеневый лес"
-- Sous-zone puis région du front pour les alertes (ex. « Poste d'Algaz (Loch Modan) »)
L.CAPTURE_ALERT_SUBZONE_IN_REGION = "%s (%s)"

-- Factions (forme narrative pour les messages)
L.THE_HORDE    = "Орда"
L.THE_ALLIANCE = "Альянс"

-- Factions majuscules (victoire totale)
L.VICTORY_FACTION_HORDE    = "ОРДА"
L.VICTORY_FACTION_ALLIANCE = "АЛЬЯНС"

-- Format de date
L.DATE_FORMAT = "%d.%m.%Y"

-- === Core ===
L.WEEKLY_RESET   = "Новая неделя! Кампания сброшена."
L.MODULE_ERROR   = "Ошибка модуля %s: %s"
L.ADDON_LOADED   = "Загружена версия v%s. Введите |cFFFFFF00/ov help|r для просмотра команд."
L.SYNC_LOGIN_WAIT = "Синхронизация данных зон... Карта скоро обновится."
L.RULESET_MISMATCH_RELOAD = "Overlord приостановлен на этот сеанс: правила вашего мира ещё не были известны при загрузке. Введите /reload, чтобы играть в правильной кампании."
L.ALL_ZONES_RESET = "Все зоны были сброшены!"
L.FRONT_TRUCE_ENDED_KEPT = "%s: перемирие окончено. Захваченная столица остаётся захваченной, пока её фракция не вернёт её."
L.FRONT_CAPITAL_LIBERATED = "Столица освобождена: %s (%s)!"


-- === Commands ===
L.HELP_HEADER   = "|cFF00FF00========== Overlord: Команды ==========|r"
L.HELP_SHOW     = "|cFFFFFF00/ov show|r: Показать интерфейс"
L.HELP_HIDE     = "|cFFFFFF00/ov hide|r: Скрыть интерфейс"
L.HELP_TOGGLE   = "|cFFFFFF00/ov toggle|r: Переключить видимость интерфейса"
L.HELP_STATUS   = "|cFFFFFF00/ov status|r: Показать статус зон"
L.HELP_ZONES    = "|cFFFFFF00/ov zones|r: Показать доступные зоны с координатами"
L.HELP_WHERE    = "|cFFFFFF00/ov where|r: Переключить индикатор зоны"
L.HELP_START    = "|cFFFFFF00/ov start <зона>|r: Начать захват зоны"
L.HELP_LB       = "|cFFFFFF00/ov lb|r: Показать таблицу лидеров"
L.HELP_SYNC     = "|cFFFFFF00/ov sync [ИмяИгрока-ИгровойМир]|r: Запросить синхронизацию (личные сообщения цели или группа/рейд/сообщество)"
L.HELP_SCALE    = "|cFFFFFF00/ov scale [0.8-1.2]|r: Масштаб панели UI (также: Esc > Параметры > Модификации > Overlord)"
L.DOM_DEBUG_HEADER = "Еженедельное господство:"
L.DOM_DEBUG_COUNTS = "А: %d побед / О: %d побед | шкала: %s / %s"
L.HELP_GUIDE    = "|cFFFFFF00/ov guide|r: Краткое визуальное руководство"
L.HELP_FOOTER   = "|cFF00FF00=============================================|r"

L.STATUS_HEADER      = "|cFF00FF00========== Overlord: Статус ==========|r"
L.STATUS_IN_PROGRESS = "В ПРОЦЕССЕ (удержание %d:%02d)"
L.STATUS_AVAILABLE   = "ДОСТУПНО"
L.STATUS_LOCKED      = "ЗАБЛОКИРОВАНО"
L.STATUS_TOTAL       = "Всего: %d/%d зон (%d%%)"
L.STATUS_FOOTER      = "|cFF00FF00=============================================|r"

L.NOT_INITIALIZED  = "Аддон еще не инициализирован."
L.USAGE_START      = "Использование: /ov start <зона>"
L.ZONE_UNKNOWN     = "Неизвестная зона: %s"
L.ZONE_NOT_AVAILABLE = "Зона %s недоступна!"
L.MUST_BE_IN_ZONE  = "Вы должны находиться в %s, чтобы начать захват! (%.1f, %.1f)"
L.UNKNOWN_COMMAND  = "Неизвестная команда: %s"
L.HELP_HINT        = "Введите /ov help, чтобы просмотреть доступные команды."
L.POS_RESET        = "Положение панели было сброшено."

-- === UI ===
L.CONTROL_ZONES     = "КОНТРОЛИРУЕМЫЕ ЗОНЫ"
L.HOLD_LABEL        = "Удержание"
L.UI_CONTESTED      = "ОСПАРИВАЕТСЯ"
L.UI_PAUSED         = "ПАУЗА: вне зоны, таймер убывает"
L.UI_UNSEEN_DELAY = "ОЖИДАНИЕ: невидимый защитник, не более 1 мин."
L.UI_ENEMY_CAPTURING = "ВРАГ ЗАХВАТЫВАЕТ %s: оспорьте зону!"
L.UI_ENEMY_CAPTURING_UNSEEN = "ВРАГ ЗАХВАТЫВАЕТ %s: вне поля зрения, возможно другой слой"
L.UI_ALLY_CAPTURING_UNSEEN = "Союзник захватывает вне поля зрения: возможно другой слой"
L.ACTION_SHORTCUT_LABEL = "Ярлык для панели действий"
L.ACTION_SHORTCUT_TOOLTIP = "Берёт значок Overlord на курсор: щёлкните по ячейке панели команд, чтобы положить его туда."
L.ACTION_SHORTCUT_COMBAT = "Ярлык для панели действий невозможно создать во время боя."
L.ACTION_SHORTCUT_FAILED = "Не удалось создать или подобрать ярлык. Убедитесь, что вы находитесь вне боя, и попробуйте снова."
L.UI_SCALE_LABEL    = "Масштаб панели"
L.UI_SCALE_TOOLTIP  = "Размер главной панели и таблицы лидеров. Вы также можете использовать команду |cffffffff/ov scale|r."
L.NOTIFICATION_CHAT_LABEL = "Сообщения Overlord"
L.NOTIFICATION_CHAT_TOOLTIP = "Вкладка чата, где появляются оповещения и сообщения Overlord."
L.NOTIFICATION_CHAT_DEFAULT = "Основной чат (по умолчанию)"
L.CHAT_TAB_LABEL = "Вкладка Overlord"
L.CHAT_TAB_BUTTON = "Создать вкладку"
L.CHAT_TAB_TOOLTIP = "Создаёт вкладку чата «Overlord» и выводит туда сообщения Overlord. Её можно перемещать, скрывать или закрывать, как любую вкладку."
L.CHAT_TAB_READY = "Сообщения Overlord теперь появляются в этой вкладке."
L.CHAT_TAB_RELOAD = "Введите /reload один раз, чтобы избежать ошибок чата."
L.CHAT_TAB_FAILED = "Нет свободных вкладок чата. Закройте одну и попробуйте снова."
L.ACTION_SHORTCUT_BUTTON = "Взять"
L.SETTINGS_SECTION_GENERAL = "Общие"
L.SETTINGS_SECTION_CHAT = "Чат"
L.SETTINGS_SECTION_MAP = "Карта и миникарта"
L.SETTINGS_SECTION_HUD = "Экранные панели"
L.UI_FRONT_SELECT = "Фронт (список)"
L.UI_FRONT_PICKER_TOOLTIP = "Выберите, какой список зон отображать. Ваш таймер захвата и бой всё равно будут привязаны к карте, на которой вы сражаетесь."
L.UI_FRONT_READONLY_TOOLTIP = "Вы просматриваете другой фронт или находитесь вне зоны боевых действий. Клики не запускают захват; путевые точки используют карту выбранного фронта."
L.UI_CAPTURE_READONLY = "Только чтение: чтобы начать захват из этого списка, перейдите на этот фронт в открытом мире."
L.MAP_OVERLAY_OPACITY_LABEL   = "Прозрачность захвата на карте"
L.MAP_OVERLAY_OPACITY_TOOLTIP = "Прозрачность кругов зон захвата только на |cffffffffкарте мира|r. Более низкие значения делают саму карту под ними более заметной.\nНе влияет на мини-карту (см. Прозрачность захвата на мини-карте) или круги платиновых рудников."
L.MINIMAP_OVERLAY_OPACITY_LABEL   = "Прозрачность захвата на мини-карте"
L.MINIMAP_OVERLAY_OPACITY_TOOLTIP = "Прозрачность кругов зон захвата на |cffffffffмини-карте|r. Более низкие значения делают саму карту под ними более заметной.\nНе влияет на карту мира, иконки крепостей гильдий или круги платиновых рудников."
L.MAP_ICON_OPACITY_LABEL = "Прозрачность значков (карта)"
L.MAP_ICON_OPACITY_TOOLTIP = "Прозрачность значков точек захвата, крепостей и аванпостов на |cffffffffкарте мира|r. Низкое значение оставляет видимыми метки заданий в городах. При 0 значки скрыты."
L.MAP_ICON_SCALE_LABEL = "Размер значков (карта)"
L.MAP_ICON_SCALE_TOOLTIP = "Размер значков столиц, точек захвата, крепостей и аванпостов на |cffffffffкарте мира|r."
L.MINIMAP_BUTTON_LABEL          = "Кнопка мини-карты"
L.MINIMAP_BUTTON_TOOLTIP        = "Показывает кнопку Overlord у мини-карты. Включите, чтобы вернуть её; менеджеры кнопок мини-карты могут переместить её в своё меню."
L.MINIMAP_CAPTURE_ZONES_LABEL   = "Значки на мини-карте"
L.MINIMAP_CAPTURE_ZONES_TOOLTIP = "Показывать значки Overlord на |cffffffffмини-карте|r: круги захвата, генералы, рудники, крепости гильдий и аванпосты. Наведение мыши не мешает видеть точки отслеживания охотников или еды. Отключите, чтобы скрыть их все (карта мира сохраняет свои настройки)."
L.MAP_PATH_OPACITY_LABEL      = "Прозрачность путей на карте"
L.MAP_PATH_OPACITY_TOOLTIP    = "Прозрачность |cffffffffпунктирных линий|r между зонами захвата на карте мира (1: блеклые, 3: очень заметные)."
L.SETTINGS_TOGGLE_ON          = "Включено"
L.SETTINGS_TOGGLE_OFF         = "Отключено"
L.AUTO_WAYPOINT_LABEL         = "Автоматическая путевая точка"
L.AUTO_WAYPOINT_TOOLTIP       = "Автоматически ставит стандартную булавку Blizzard на следующую доступную цель. Если вы удалите или замените эту булавку, Overlord дождется появления новой цели, прежде чем поставить её снова. Булавка удаляется, когда цель перестает быть актуальной."
L.SOUND_ENABLED_LABEL         = "Звуки Overlord"
L.SOUND_ENABLED_TOOLTIP       = "Отключить все звуки Overlord (оповещения, боевой горн, захваты, панели, эффект платины и т.д.)."
L.SETTINGS_BUTTON             = "Настройки"
L.NET_HEALTH_TITLE = "Сеть Overlord"
L.NET_HEALTH_OK = "Всё в порядке"
L.NET_HEALTH_WARN = "Стоит присмотреться"
L.NET_HEALTH_BAD = "Проблема"
L.NET_HEALTH_HINT = "Введите /ov network для подробностей."
L.MW_ALERT = "Немезида рядом: %s (#%d %s, %d ПП за неделю)!"
L.MW_ALERTS_LABEL = "Оповещения «Немезида»"
L.MW_ALERTS_TOOLTIP = "Череп над пятью лучшими вражескими бойцами недели и предупреждение в чате, когда один из них рядом."
L.HONORABLE_KILLS_CONFIRM = "+%d почётных побед: Всего: %d"
L.KILL_CHAT_LABEL = "Строка в чате за каждую почётную победу"
L.KILL_CHAT_TOOLTIP = "Показывает «+N почётных побед: Всего» в чате за каждую почётную победу. По умолчанию выключено."
L.ALERT_SCOPE_LABEL = "Оповещения о захватах"
L.ALERT_SCOPE_TOOLTIP = "Откуда приходят оповещения о захватах, аванпостах и рудниках: из зоны, где вы находитесь (по умолчанию), с вашего континента или со всего мира. О крепостях и аванпостах вашей гильдии, разгромах, призывах «К оружию» и полных победах вы узнаёте всегда."
L.ALERT_SCOPE_ZONE = "Моя зона"
L.ALERT_SCOPE_CONTINENT = "Мой континент"
L.ALERT_SCOPE_WORLD = "Весь мир"
L.OTHER_GUILD_SITE_ALERTS_LABEL = "Оповещения о крепостях и аванпостах других гильдий"
L.OTHER_GUILD_SITE_ALERTS_TOOLTIP = "Выкл.: о штурмах, обороне и захватах крепостей и аванпостов сообщается, только если в них участвует ваша гильдия. Вкл.: также обо всех гильдиях, в пределах, выбранных в «Оповещения о захватах»."
L.PLATINUM_TEXT_LABEL = "Всплывающий текст платины"
L.PLATINUM_TEXT_TOOLTIP = "Текст «+1 платина», всплывающий над персонажем при каждом получении платины (шахты, убийства). По умолчанию выключен; платина начисляется в любом случае."
-- 2.7.0: the Layers window (LayerJumper.lua).
L.LJ_TITLE = "Слои"
L.LJ_GO = "Как попасть на слой"
L.LJ_EXPLAIN_GO = "Нажмите «Присоединиться» в конце строки о захвате, сражении или разгроме гильдии, в чате или в списках выше. В недавней активности такая же кнопка есть у мест, где 10 почётных побед и больше. Overlord просит место в группе у союзника, который находится там; если захват ведёт враг — у союзника, который видит этого врага на экране. Overlord принимает приглашение за вас, если оно пришло в ответ на ваш щелчок. Затем игра перемещает вас, сразу или не сразу: вне боя её кнопка обновления делает это тут же, и сообщение на экране напомнит вам о ней. После перемещения вы автоматически покидаете группу и остаётесь на слое (при штурме крепости или аванпоста вашей фракцией вы остаётесь в группе). Наведите курсор на место, чтобы увидеть, кого там заметили."
L.LJ_EXPLAIN_LEND = "Включено по умолчанию; флажок есть в инструментах и в настройках. Когда вы без группы, союзник, который хочет попасть к захвату или сражению на вашем слое, приглашается в вашу группу без щелчка и автоматически покидает её после перемещения. Если вы ведёте собственную группу или стоите в очереди, никто не войдёт без вас: чат покажет имя игрока, и вы пригласите его щелчком. Иногда игра может переместить вас на его слой. Никогда в подземелье."
L.LJ_EXPLAIN_RAID = "Выключено по умолчанию. Когда вы лидер или помощник рейда, союзники, которым нужен ваш слой, приглашаются без щелчка, не больше 10 одновременно, пока есть места, и автоматически уходят после перемещения. Требуется «Делиться своим слоем»."
L.LJ_CODES = "Коды слоёв"
L.LJ_EXPLAIN_CODES = "Игра скрывает номера слоёв, поэтому Overlord даёт слоям собственные коды, например OL37: игроки, которые видят друг друга или состоят в одной группе, в итоге получают общий. Оповещение показывает код того, кто захватывает или штурмует; ваш код — слева вверху панели Overlord, и он может измениться. Если оповещение добавляет (ваш), захват идёт на вашем слое: это доказано. Другой код ничего не доказывает, как и тот же номер без (ваш)."
L.LJ_EXPLAIN_SPOT = "Захватчик замечен: когда игра показывает вам врага, который захватывает точку вашего фронта, Overlord ставит знамя его фракции рядом с его именем и сообщает об этом в чате. Увидеть его — самое надежное доказательство: он на вашем слое."
L.CAPTOR_SPOTTED = "Захватчик замечен: %s (%s) в поле зрения, на вашем слое."
L.LJ_YOUR_LAYER = "Ваш слой: %s"
L.LJ_CLICK_HINT = "Щелчок: текущие захваты и сражения, как попасть на слой и как поделиться своим"
L.LJ_YOURS = "(ваш)"
L.LJ_LAYER_UNKNOWN = "неизвестен"
L.LJ_ERR_INSTANCE = "Недоступно в подземельях и на полях боя."
L.CHAT_BADGES_LABEL = "Значки рангов в чате"
L.CHAT_BADGES_TOOLTIP = "Значок пяти высших рангов Overlord слева от имени такого игрока в чате. Никогда в личных сообщениях."
L.FIGHT_ALERTS_LABEL = "Оповещения о крупных сражениях"
L.FIGHT_ALERTS_TOOLTIP = "Строка в чате, когда бой на фронте или в зоне достигает 100 и более почётных побед за 5 минут, в любой точке мира; повторяется, только если бой удваивается (200, 500, 1000…)."
L.GROUP_ALERTS_LABEL = "Оповещения о PvP-группах"
L.GROUP_ALERTS_TOOLTIP = "Строка в чате, когда игрок вашей фракции собирает PvP-группу, в которую вы можете вступить, со ссылкой для заявки. Не чаще одной строки в 5 минут."
L.JOIN_LAYERS_LABEL = "Делиться своим слоем"
L.JOIN_LAYERS_TOOLTIP = "Союзник, который хочет попасть к захвату или сражению на вашем слое, приглашается в вашу группу без щелчка и покидает её после перемещения. Только когда вы без группы, никогда в подземелье или в очереди. Иногда игра может переместить вас на его слой."
L.JOIN_RAID_LABEL = "Открыть мой рейд для запросов слоя"
L.JOIN_RAID_TOOLTIP = "Когда вы лидер или помощник рейда, союзники, которым нужен ваш слой, приглашаются без щелчка, не больше 10 одновременно, пока есть места. После перемещения они уходят сами. Требуется «Делиться своим слоем». Никогда в подземелье или в очереди на поле боя."
L.FIGHT_ALERT = "Сражение — %s: %d+ почётных побед за 5 мин"
L.MAP_WORLD_OVERLAYS_LABEL = "Overlord на карте мира"
L.SETTINGS_BUTTON_TOOLTIP     = "Открыть настройки Overlord."
L.SETTINGS_OPEN_UNAVAILABLE   = "Настройки сейчас недоступны. Используйте Esc > Параметры > Модификации."
L.SCALE_CURRENT     = "Масштаб панели: %.1f (диапазон от %.1f до %.1f)."
L.SCALE_SET         = "Масштаб панели изменен на %.1f."
L.ATTACK            = "Атака!"
L.LOCKED            = "Заблокировано"
L.NEXT_OBJECTIVE_HEADER   = "Следующая цель"
L.NEXT_OBJECTIVE_COLLAPSE = "Скрыть следующую цель"
L.NEXT_OBJECTIVE_NONE = "Нет доступной цели"
L.NEXT_OBJECTIVE_NO_FRONT = "Вне военного фронта"
-- Outside a war front: one short line for the player's race (faction fallback).
L.HOME_MOTTOS = {
    Human = "Штормград стоит.",
    Dwarf = "Стальгорн не сдаётся.",
    Gnome = "Гномреган возродится!",
    NightElf = "Под взором Элуны.",
    Orc = "Лок'тар огар!",
    Troll = "Духи следят, мон.",
    Scourge = "Тёмная госпожа следит.",
    Tauren = "Мать-Земля ведёт.",
    Skyborne = "Песнь ветров.",
    Alliance = "За Альянс!",
    Horde = "За Орду!",
}
L.NEXT_OBJECTIVE_OUTSIDE_FRONT = "Отправляйтесь на фронт, чтобы увидеть следующую цель."
L.GUIDE_BAR_LABEL           = "Обучение"
L.GUIDE_CLOSE               = "Закрыть"
L.GUIDE_TITLE               = "Обучение"
L.GUIDE_PAGE_INDICATOR      = "Страница %d / %d"
L.GUIDE_PREV                = "Назад"
L.GUIDE_NEXT                = "Вперед"
L.GUIDE_PAGE2_TITLE         = "Захват и ресурсы"

-- Shard (phasing / instance layer ID from NPC GUID)
L.SHARD_TOOLTIP_TITLE          = "Слои"
L.SHARD_TOOLTIP_CURRENT        = "Ваш слой: %s"
L.SHARD_TOOLTIP_PLAYERS_HEADER = "Игроки на вашем слое:"
L.SHARD_TOOLTIP_UNDETECTED     = "Кода пока нет. Он появится, когда вы встретите здесь другого игрока с Overlord или начнете захват."
L.SHARD_TOOLTIP_HINT     = "(ваш) в оповещении: один слой, доказано. Сам номер ничего не доказывает. Два разных кода могут быть одним слоем: игроки, которые не видели там друг друга и не состоят в одной группе, сохраняют каждый свой."
L.SHARD_TOOLTIP_GROUP_HEADER = "Ваша группа, слой не доказан (возможно, ваш):"
L.SHARD_ALERT_TAG              = " слой #%s"
L.SHARD_ALERT_NAME_TAG         = ", слой #%s"
L.SHARD_ALERT_NAME_TAG_OURS         = ", слой #%s (ваш)"

L.ASSAULT_LAUNCHED    = "Нападение на %s началось!"
L.CAPTURE_LAUNCHED    = "Захват %s начался!"
L.GO_TO_ZONE          = "Отправляйтесь в %s (%.1f, %.1f) для захвата!"
L.ENEMY_CONTROL_MSG   = "%s находится под контролем врага. Сначала захватите необходимые точки."
L.CAPTURE_BLOCKED_RULES = "%s пока не может быть захвачена (перемирие фронта или требования)."
-- 2.0.3: from the truce retirement (Zones.TRUCELESS_FROM) there is no truce to name.
L.CAPTURE_BLOCKED_RULES_NOTRUCE = "%s пока не может быть захвачена (требования)."
L.ZONE_IS_LOCKED      = "Зона %s заблокирована."
L.ALREADY_IN_PROGRESS = "%s уже выполняется..."
L.ZONE_UNDER_CONTROL  = "%s находится под контролем фракции %s."

-- === Zones ===
L.CAPTURE_CANCELLED  = "Захват %s отменен! Требования потеряны."
L.CAPTURE_CANCELLED_BY = "Захват %s отменён: точка %s не ваша."
L.ZONE_NOW_AVAILABLE = "Зона %s теперь доступна для захвата!"

-- === ZoneControl ===
L.ENTERED_ZONE       = "Вы вошли в %s! Захват начался!"
L.CAPTURE_NEEDS_PVP = "%s: включите PvP (/pvp), чтобы захватить эту цель."
L.AUTO_DISMOUNT_CAPTURE_CIRCLE = "Вы летите в %s: автоматическое спешивание через %d секунд."
L.AUTO_DISMOUNT_MINE_CIRCLE    = "Вы летите в кругу шахты %s: автоматическое спешивание через %d секунд."
L.HOLD_TIMER_STARTED = "Таймер удержания запущен для %s (%d:%02d). Оставайтесь в зоне!"
L.CAPTURE_SYNC_WAITING = "Ожидание начальной синхронизации: захват %s временно заблокирован."
L.ZONE_CONTESTED_OUTNUMBER = "%s оспаривается! Врагов больше (%d против %d)."
L.ZONE_CONTESTED_EVEN      = "%s оспаривается! Силы равны (%d против %d)."
L.ZONE_SECURED       = "Зона %s защищена! Захват возобновлен."
L.BACK_IN_ZONE       = "Вы вернулись в %s! Захват возобновлен."
L.LEFT_ZONE          = "Вы покинули %s! Прогресс убывает..."
L.CAPTURE_LOST       = "Захват %s потерян! Вернитесь туда, чтобы возобновить."
L.CAPTURE_LOST_HELD = "%s: захват сорван защитниками, которых вы не видите. Он начнётся снова сам через %d мин. или сразу, если на точке вас станет больше, чем их."
L.ENEMY_CAPTURE_REVERSED = "Захват %s врагом отменен! Зона защищена."
-- 2.4.0 (ZoneDefense): defenders the capturer cannot see, and a capture on hold.
L.DEFENSE_UNSEEN_ATTACKER = "%s: %s захватывает оттуда, где вы его не видите (другой слой). В одиночку вы задержите одиночного атакующего на 1 минуту; вдвоём и более, если вас не меньше, чем их, откатите захват. Сообщено защитников: %d."
L.DEFENSE_UNSEEN_ATTACKER_INFO = "%s: %s захватывает здесь, а вы не видите ни одного врага: вероятно, другой слой, где вы не видите и не можете остановить друг друга."
L.CAPTURE_UNSEEN_ALLY = "%s: %s уже захватывает эту точку вне вашего поля зрения: в другом месте точки или на другом слое. Вы следите за его таймером; ваш собственный захват не может начаться, пока идёт его."
L.CAPTURE_UNSEEN_ENEMY = "%s: %s захватывает эту точку, а вы его не видите: вне поля зрения на точке или на другом слое, где вы не видите и не можете остановить друг друга. Здесь не может начаться ни один захват, пока идёт его."
L.CAPTURE_UNSEEN_DEFEND = "%s: %s захватывает эту точку, а вы его не видите: вне поля зрения на точке или на другом слое. Ваше присутствие считается: в одиночку вы задержите одиночного атакующего на 1 минуту; вдвоём и более, если вас не меньше, чем их, откатите захват."
L.DEFENSE_UNSEEN_DEFENDERS = "%s: защитников, которых вы не видите: %d. Они удерживают точку (другой слой). Ваш захват откатывается: соберите на точке больше игроков, чем у них, в одной группе."
L.DEFENSE_UNSEEN_DELAY = "%s: на точке стоит защитник, которого вы не видите (другой слой). В одиночку он задержит захват не более чем на 1 минуту; второй участник вашей группы на точке прекратит ожидание."
L.CAPTURE_ON_HOLD_RETAKE = "%s: осада на паузе, у вас в тылу захвачено несколько точек. Отбейте их, сначала %s, в течение %d мин.: когда не хватает только одной, осада продолжится с того же места."
L.CAPTURE_TAKEN_BEHIND = "%s: точка %s захвачена у вас в тылу. Ваш захват продолжается: отправьте несколько игроков отбить её."
L.FORTRESS_NEEDS_PLAYERS = "%s: для захвата крепости нужно не меньше %d игроков вашей фракции на ней (насчитано: %d). Соберитесь в группу или рейд, чтобы учли всех; если вас меньше, захват не начнётся, а идущий откатывается."
L.CAPTURE_RELIEVED = "%s: %s покинул точку, вы продолжаете захват."
L.CAPTURE_HANDED_ON = "%s: %s продолжает ваш захват."
L.ZONE_CAPTURED_BY   = "Зона %s захвачена фракцией %s!"
L.TOTAL_VICTORY_MSG  = "   ПОЛНАЯ ПОБЕДА: %s!   "
L.TOTAL_VICTORY_FRONT_MSG = "   ПОЛНАЯ ПОБЕДА: %s! Фронт: %s   "
-- === CombatTracker ===

-- === LeaderboardUI ===
L.LB_TITLE         = "ТАБЛИЦА РЕКОРДОВ"
L.LB_SEARCH_PLACEHOLDER = "Игрок или гильдия..."
L.LB_SEARCH_EMPTY = "Нет результатов"
L.LB_SEARCH_WORKING = "Поиск..."
L.LB_BUTTON        = "Таблица рекордов"
L.LB_BUTTON_TOOLTIP = "Открыть еженедельный рейтинг ПП и захватов"
L.HOF_BUTTON        = "Зал славы"
L.HOF_BUTTON_TOOLTIP = "Открыть Зал славы: почести, подвиги и жертвователи"
L.DISCORD_BUTTON = "Discord"
L.DISCORD_BUTTON_TOOLTIP = "Присоединиться к серверу Discord"
L.GUILD_BUTTON = "Гильдия"
L.GUILD_BUTTON_TOOLTIP = "Открыть окно гильдии: приказы, сборы, война, задача недели и ваши убийства по вражеским гильдиям"
L.DISCORD_POPUP_TITLE = "Присоединиться к серверу Discord"
L.DISCORD_POPUP_HINT = "Откройте Discord в браузере и вставьте ссылку-приглашение ниже."
L.DISCORD_URL_LABEL = "Ссылка на Discord"
L.DISCORD_POPUP_COPY_HINT = "URL выбран: скопируйте (Ctrl+C)"
L.CONTACT_BUTTON = "Контакт"
L.CONTACT_BUTTON_TOOLTIP = "Связаться с автором в X"
L.CONTACT_POPUP_TITLE = "Связаться с автором"
L.CONTACT_POPUP_HINT = "Откройте X в браузере и вставьте ссылку ниже."
L.CONTACT_URL_LABEL = "Профиль автора в X"
L.WEBSITE_BUTTON = "Сайт"
L.WEBSITE_BUTTON_TOOLTIP = "Открыть сайт Overlord"
L.WEBSITE_POPUP_TITLE = "Сайт Overlord"
L.WEBSITE_POPUP_HINT = "Откройте браузер и вставьте ссылку ниже."
L.WEBSITE_URL_LABEL = "Адрес сайта"
L.HOF_TITLE = "Зал славы"
L.HOF_SECTION_EMPTY = "Записей пока нет."
L.HOF_CAT_GUILD = "Заслуги гильдий"
L.HOF_CAT_PLAYER = "Заслуги игроков"
L.HOF_CAT_LIFETIME = "Ваши подвиги"
L.HOF_PROGRESS_COUNT = "%d / %d"
L.HOF_CAT_ALLIANCE = "Альянс"
L.HOF_CAT_HORDE = "Орда"
L.HOF_CAT_WEEKLY = "Еженедельные подвиги"
L.HOF_CAT_DONORS = "Вкладчики"
L.HOF_CAT_BETA = "Бета"
L.HOF_CAT_BETA_WEEK = "Неделя %d"
L.HOF_DONOR_LINE = "Пожертвовано более 100 золотых в военную казну"
L.HOF_POINTS_LABEL = "Очки достижений фронта"
L.HOF_RECENT_TITLE = "Недавние подвиги"
L.HOF_PROGRESS_TITLE = "Обзор прогресса"
L.HOF_PROGRESS_TOTAL = "Заработано наград"
L.HOF_SEARCH_NO_RESULTS = "Совпадений не найдено."
L.HOF_WEEKLY_PLAYER_RANK_LINE = "Бета, неделя %d, убийцы: место %d"
L.HOF_WEEKLY_GUILD_RANK_LINE = "Бета, неделя %d, гильдии: место %d"
L.HOF_WEEKLY_CAPTURE_RANK_LINE = "Бета, неделя %d, захваты: место %d"
L.LB_CAMPAIGN_DATE = "Кампания с %s по %s"
L.LB_INFO_ENDS = "Кампания закончится через"
L.LB_INFO_RANKED = "Игроков в рейтинге:"
L.LB_INFO_RANKED_VALUE = "|cFF4488FF%s Альянс|r · |cFFFF4444%s Орда|r"
L.LB_INFO_YOU = "Вы:"
L.LB_INFO_UNRANKED = "пока без места"
L.LB_INFO_NEXT = "ещё %s ПП до #%d"
L.LB_INFO_FIRST = "Вы возглавляете рейтинг!"
L.LB_RULESET_LABEL = "Кампания %s"
L.LB_RULESET_HOLD = "%s (подтверждение...)"
L.LB_RULESET_PAUSED = "%s (пауза - /reload)"
L.RULESET_NAME_PVP = "PvP"
L.RULESET_NAME_NORMAL = "Обычный"
L.RULESET_NAME_RP = "RP"
L.RULESET_NAME_RPPVP = "RP-PvP"
L.RULESET_NAME_HARDCORE = "Hardcore"
L.LB_CACHED_REFRESHING = "Сохранённый рейтинг · обновление…"
L.LB_SYNC_RECEIVING = "Получение данных рейтинга…"
L.LB_SYNC_DONE = "Рейтинг актуален"
L.LB_SYNC_TIP_RECEIVING = "Ваш рейтинг сверяется с доступными союзными и вражескими игроками Overlord; недостающие записи приходят постепенно."
L.LB_SYNC_TIP_DONE = "Ваш рейтинг совпадает с рейтингом соседей. Новые победы приходят в реальном времени."
L.LB_SYNC_TIP_PROGRESS = "Шаг %d из 3 · получено записей за сеанс: %s"
L.LB_COL_CLASS     = "Класс"
L.LB_COL_RACE      = "Раса"
L.LB_COL_PLAYER    = "Игрок"
L.LB_COL_KILLS     = "ПП"
L.LB_COL_MEMBERS = "Участники"
L.LB_COL_RATING = "Очки"
L.LB_TABLE_PLAYER_KILLS = "Победы игроков"
L.LB_TABLE_GUILDS = "Гильдии"
L.LB_SORT_HINT = "Нажмите, чтобы сортировать по этому столбцу."
L.LB_COL_KB = "СУ"
L.LB_KB_TIP_TITLE = "Смертельные удары"
L.LB_KB_TIP_BODY = "Последний удар по вражескому игроку, принёсший почётную победу, на этой неделе."
L.LB_KB_EMPTY = "На этой неделе смертельные удары ещё не засчитаны."
L.LB_RATING_TIP_TITLE = "Очки гильдий"
L.LB_RATING_TIP_BODY = "На этой неделе: 1 очко за почётную победу, %d за точку фронта, захваченную участником, %d за аванпост и %d за крепость, захваченные гильдией."
L.LB_RATING_ROW_POINTS = "Очки: %s"
L.LB_RATING_ROW_KILLS = "Почётные победы"
L.LB_RATING_ROW_ZONES = "Точки фронта (%d x %d)"
L.LB_RATING_ROW_OUTPOSTS = "Захваты аванпостов (%d x %d)"
L.LB_RATING_ROW_KEEPS = "Захваты крепостей (%d x %d)"
L.LB_TOTAL_FORMAT  = "|cFF4488FFАльянс: %d ПП|r  |cFFFF4444Орда: %d ПП|r"
L.LB_CAPTURES_ALLIANCE = "Альянс: Захваты"
L.LB_CAPTURES_HORDE    = "Орда: Захваты"
L.LB_CAPTURES_SCROLL_TOOLTIP = "Колесико мыши: прокрутка списка"
L.LB_KILLS_SCROLL_TOOLTIP     = "Колесико мыши: прокрутка рейтинга"
L.LB_ROW_GUILD = "Гильдия: %s"
L.LB_ROW_NO_GUILD = "Гильдия неизвестна"
L.LB_GUILD_TIP_SUMMARY = "%d участников в рейтинге, %d ПП"
L.LB_GUILD_TIP_MORE = "+ ещё %d"
L.LB_GUILD_TIP_TOTAL = "%d ПП"
L.LB_GUILD_TIP_CLICK = "Щелчок: все участники"
L.LB_COL_GUILD                = "Гильдия"
L.LB_COL_KEEP                 = "Крепость"
L.LB_GUILD_EMPTY              = "Рейтинговых гильдий пока нет."
L.LB_GUILD_KEEP_EMPTY         = "Ни одна гильдия пока не удерживает крепость."
L.LB_COL_OUTPOST              = "Аванпост"
L.LB_COL_CAPTURES             = "Захваты"
L.LB_OUTPOST_EMPTY            = "Захватов аванпостов пока не было."
L.LB_OUTPOST_CAPTURED_BY      = "Захватил(а): %s"
L.OUTPOST_SHORT               = "Аванпост"
L.OUTPOST_LOCH_MODAN_NAME     = "Убежище Katrell"
L.OUTPOST_ARATHI_NAME         = "Башня Sage"
L.OUTPOST_DUROTAR_NAME        = "Ферма Кабана"
L.OUTPOST_ELWYNN_NAME         = "Ревущий водопад"
L.OUTPOST_ASHENVALE_NAME      = "Shobek'Aran"
L.OUTPOST_NEUTRAL             = "Не занято"
L.OUTPOST_CAPTURING           = "Захват…"
L.OUTPOST_NO_GUILD            = "Вступите в гильдию, чтобы захватывать."
L.OUTPOST_HOLD_STARTED        = "Захват %s (%d мин)…"
L.OUTPOST_CAPTURE_LOST        = "%s: захват сорван."
L.OUTPOST_UNDER_ATTACK        = "%s: вражеская атака!"
L.OUTPOST_CONTESTED_OUTNUMBER = "%s: захват оспаривается! %d врагов против %d ваших, ваш захват откатывается."
L.OUTPOST_CONTESTED_EVEN      = "%s: захват оспаривается! %d врагов против %d ваших, ваш захват заморожен."
L.OUTPOST_INDICATOR_TITLE     = "|cFFFFFF00Гильдейский захват|r"
L.OUTPOST_DEFENSE_TITLE       = "|cFFFFFF00Гильдейская оборона|r"
L.OUTPOST_ON_POINT            = "Вы находитесь на точке аванпоста."
L.OUTPOST_ASSAULT_READY       = "Доступен штурм: удерживайте квадрат в течение %d мин."
L.OUTPOST_PANEL_HELD          = "Удерживает: %s"
L.OUTPOST_CAPTURE_ALERT_FRIENDLY = "%s теперь удерживается гильдией %s!"
L.OUTPOST_CAPTURE_ALERT_ENEMY    = "%s: захват гильдией %s (%s)!"
L.OUTPOST_DEFENDER_UNDER_ATTACK = "%s: вашу гильдию атакуют (%s)!"
L.OUTPOST_DEFENDER_UNDER_ATTACK_BY = "%s: вашу гильдию атакует гильдия %s (%s)!"
L.OUTPOST_ALLIED_UNDER_ATTACK = "%s: союзную гильдию %s атакуют (%s)!"
L.OUTPOST_ENEMY_ASSAULT      = "%s: %s идёт на штурм!"
L.OUTPOST_ENEMY_ASSAULT_VS   = "%s: %s штурмует %s!"
L.OUTPOST_ALLY_ASSAULT       = "%s: %s идёт на штурм."
L.OUTPOST_ALLY_ASSAULT_VS    = "%s: %s штурмует %s."
L.OUTPOST_YIELDED           = "%s: %s начала захват одновременно и продолжает одна. Вы учитываетесь в нём."

-- Repere carte depuis le panel des zones (UI.lua)
L.ZONE_WAYPOINT_BLOCKED = "|cFFFFD100[Overlord]|r Невозможно установить индикатор на этой карте."
L.ZONE_WAYPOINT_FAIL    = "|cFFFFD100[Overlord]|r Не удалось создать индикатор на карте."

-- === MapMarkers ===
L.MAP_AVAILABLE       = "ДОСТУПНО"
L.MAP_LOCKED          = "ЗАБЛОКИРОВАНО"
L.MAP_NEUTRAL         = "НЕЙТРАЛЬНО"
L.MAP_SYNC_PENDING    = "СИНХРОНИЗАЦИЯ"
L.FRONT_ZONES_HEADER = "Зоны %s:"
L.TOOLTIP_NO_FRONT    = "Вне фронта"
L.DISABLED_IN_INSTANCE    = "Аддон Overlord отключен в подземельях и рейдах."
L.MM_NEUTRAL          = "Нейтрально"
L.ZONE_NEUTRAL        = "Нейтрально"

-- === ZoneIndicator ===
L.INDICATOR_TITLE = "|cFFFFFF00Зона захвата|r"
L.INDICATOR_CLICK_WAYPOINT = "ЛКМ: установить метку"
L.IN_THE_ZONE     = "Вы в зоне!"
L.INDICATOR_DISMOUNT_TO_CAPTURE = "Слезьте с транспорта."
L.INDICATOR_ENABLE_PVP = "Включите PvP (/pvp)."
L.INDICATOR_STEALTH_TO_CAPTURE   = "Выйдите из незаметности для захвата."
L.INDICATOR_HUD_DISABLED         = "Вернитесь в зону захвата."
L.DISTANCE_FORMAT = "Дистанция: ~%.0f ярдов"
L.COORDS_FORMAT   = "Координаты: %.1f, %.1f"

-- === Siege (capital timer) ===
L.SIEGE_COOLDOWN_LABEL = "Перемирие (%s)"
L.MAP_CAPITAL_LABEL = "Столица"
L.FORCES_PRESENT = "%d %s рядом"
L.NOT_IN_WARZONE = "Не в зоне боевых действий"

-- === Combat ===

-- === Manual gold bounty ===

-- === Domination ===
L.DOMINATION_LABEL = "Еженедельное господство над территорией"


-- === Sync ===
L.SYNC_CAPTURED_FRIENDLY = "Зона %s захвачена фракцией %s!"
L.SYNC_CAPTURED_ENEMY    = "Зона %s захвачена фракцией %s!"
L.SYNC_CAPTURED_ENEMY_BY = "Зона %s захвачена фракцией %s (%s)!"
L.SYNC_CATCHUP_ENEMY     = "Обновление карты: фракция %s захватила %s."
L.ENEMY_CAPTURING        = "%s: под атакой фракции %s!"
L.ENEMY_CAPTURING_BY     = "%s: под атакой фракции %s (%s)!"
L.SYNC_REQUESTED        = "Запрошена синхронизация. Вы скоро получите текущее состояние."
L.SYNC_WHISPER_SENT     = "Запрос синхронизации отправлен игроку %s через личные сообщения аддона."
L.FACTION_CALL_TOOLTIP_TITLE = "Призыв фракции"
L.FACTION_CALL_BUTTON       = "К оружию"
L.GENERAL_BUTTON            = "Управление"
L.FACTION_CALL_TOOLTIP  = "Открывает военные рога. Рог фракции отправляет всем союзникам вашей фракции с Overlord рейдовое предупреждение с вашим фронтом и зоной."
L.FACTION_CALL_TOOLTIP_SHARED = "Раз в 4 часа на всю фракцию: одновременно может трубить только один вестник."
L.FACTION_CALL_TOOLTIP_CD = "Доступно через %s"
L.FACTION_CALL_COOLDOWN_SHARED = "Призыв фракции восстанавливается: союзник протрубил совсем недавно (осталось %s)."
L.FACTION_CALL_SENT     = "Призыв отправлен всем союзникам вашей фракции с Overlord."
L.FACTION_CALL_RECEIVED = "%s призывает фракцию: %s (%s)!"
L.FACTION_CALL_RECEIVED_NO_ZONE = "%s призывает фракцию: %s!"
L.FACTION_CALL_RECEIVED_GENERIC = "%s призывает фракцию!"
L.GUILD_CALL_TOOLTIP_TITLE = "Призыв гильдии"
L.GUILD_CALL_TOOLTIP = "Рог гильдии отправляет членам вашей гильдии с Overlord рейдовое предупреждение с вашей зоной и позицией — где угодно вне подземелий."
L.GUILD_CALL_TOOLTIP_SHARED = "Раз в 10 минут на всю гильдию."
L.GUILD_CALL_COOLDOWN = "Призыв гильдии восстанавливается: соратник протрубил совсем недавно (осталось %s)."
L.GUILD_CALL_SENT = "Призыв отправлен членам вашей гильдии с Overlord."
L.GUILD_CALL_FAILED = "Не удалось отправить призыв гильдии."
L.GUILD_CALL_NO_GUILD = "Вы не состоите в гильдии."
L.GUILD_CALL_RECEIVED = "%s призывает гильдию к оружию: %s!"
L.GUILD_CALL_RECEIVED_GENERIC = "%s призывает гильдию к оружию!"
L.CORNER_WIDGET_LABEL = "Угловой виджет"
L.CORNER_WIDGET_TOOLTIP = "Маленькая кнопка Overlord, которую можно перетащить куда угодно. Наведите курсор, чтобы увидеть таблицу гильдий и недавнюю активность; щёлкните, чтобы открыть Overlord."
L.CORNER_WIDGET_NO_GUILDS = "На этой неделе ещё нет гильдий в рейтинге."
L.CORNER_WIDGET_QUIET = "За последние 5 минут боёв не было."
L.CORNER_WIDGET_HINT = "Щелчок: открыть Overlord. Перетаскивание: переместить."
L.ARENA_TIP_TITLE = "Арена Гурубаши"
L.ARENA_TIP_BODY = "Каждый сам за себя: любая гильдия отбирает её у любой другой, даже своей фракции. Удерживайте яму 5 минут, пока в ней нет живых игроков не из вашей гильдии. Не входит в очки гильдий. Убийства на арене не засчитываются ни в одном рейтинге."
L.ARENA_COL_GUILDS = "Гильдии за неделю"
L.ARENA_COL_WHEN = "Когда"
L.ARENA_COL_TAKEN = "Захватил (у)"
-- 2.8.1: War Room, My Guild, watched sites, personal feats.
L.WR_TITLE = "Штаб"
L.WR_TAB_WARROOM = "Штаб"
L.WR_TAB_MYGUILD = "Моя гильдия"
L.WR_UNCLAIMED = "Ничей"
L.WR_FEATURED = "Открытый фронт (+1 платина/ПП)"
L.WR_WATCH_ON = "Слежение за %s включено."
L.WR_WATCH_OFF = "Слежение за %s выключено."
L.WR_WATCHED_COUNT = "Под наблюдением: %d"
L.WR_ARENA_NAME = "Арена Гурубаши"
L.WR_NO_GUILD = "Вступите в гильдию, чтобы видеть её цели, точки, участников и соперников."
L.WR_RANK_FIRST = "№1 на этой неделе!"
L.WR_RANK_UNRANKED = "Вне рейтинга"
L.WR_GAP_KILLS = "+%s ПП, чтобы обойти %s (№%d)"
L.WR_HOLDINGS_HEADER = "Точки гильдии"
L.WR_NO_HOLDINGS = "Сейчас нет ни крепости, ни аванпоста, ни арены."
L.WR_TOP_MEMBERS_HEADER = "Лучшие за неделю"
L.WR_NO_MEMBERS = "Недельная активность ещё не получена."
L.WR_HK_SHORT = "ПП"
L.WR_WATCH_UNKNOWN = "Неизвестная точка «%s». Точки: %s"
L.WR_ERR_INSTANCE = "Недоступно в подземельях и на полях боя."
L.WR_BUTTON_LABEL = "Штаб"
L.WR_BUTTON_TIP = "Открыть штаб: угрозы, возможности, победы недели и правители столиц (/ov war)."
L.WR_ARENA_WATCH_ALERT = "[Наблюдение] %s (%s) захватила Арену Гурубаши!"
L.WR_THREATS = "Угрозы"
L.WR_CHANCES = "Возможности"
L.WR_NO_THREATS = "Враг сейчас ничего не захватывает."
L.WR_NO_CHANCES = "Сейчас нет спокойного фронта для атаки."
L.WR_CHANCES_WAIT = "Спокойные фронты появятся через 5 минут после входа."
L.WR_TO_FINISH = "добить %d%%"
L.WR_CHANCE_COUNT = "Пункты %d · Точки %d"
L.WR_SITES_COUNT = "Точки %d"
L.WR_TIP_FRONT = "Фронт: %s"
L.WR_TIP_ATTACKER = "Атакующий: %s"
L.WR_TIP_HOLDER = "Владелец: %s"
L.WR_TIP_PROGRESS = "Захват: %d%%"
L.WR_TIP_POINTS = "Пунктов для атаки: %d"
L.WR_TIP_SITES = "Крепостей и аванпостов не у вашей фракции: %d"
L.WR_TIP_QUIET = "На этом фронте не было боёв последние 5 минут."
L.WR_CLICK_FRONT = "ЛКМ: показать фронт в панели и на карте. ПКМ: PvP-группы."
L.WR_CLICK_SITE = "ЛКМ: метка на этой точке. ПКМ: PvP-группы."
L.WR_ASSAULT_LEFT = "Пунктов до штурма: %s - %s"
L.WR_ASSAULT_OPEN = "%s может штурмовать: %s"
L.WR_ASSAULT_LIVE = "%s штурмует: %s (%d%%)"
L.WR_CAPITAL_HELD = "%s удерживает: %s"
L.WR_WINS = "Победы: %s - %s"
L.WR_FIGHTING = "%d ПП (5 мин)"
L.WR_VICTORY_TIP = "Фронт выигрывает тот, кто удерживает все остальные пункты, а затем берёт вражескую столицу — не раньше чем через 60 минут после открытия фронта. Тогда линия фронта сдвигается к вражескому городу."
L.WR_RANKS_SUMMARY = "ПП №%s · Очки №%s (%s)"
L.WR_KILLS_LINE = "Всего: %s ПП"
L.WR_OBJ_PASS = "Чтобы обойти %s (№%d): крепость x%d, аванпост x%d или пункт x%d"
L.WR_OBJ_THREAT = "%s (№%d) обойдёт вас с: крепость x%d, аванпост x%d или пункт x%d"
L.WR_OBJ_TOP = "Первая по очкам гильдий на этой неделе!"
L.WR_VS_HEADER = "Гильдия против гильдии (неделя)"
L.WR_VS_TOOK = "Взято"
L.WR_VS_LOST = "Потеряно"
L.WR_NO_VS = "На этой неделе ни одна точка не переходила между вашей и другой гильдией."
L.WR_HOURS_HEADER = "Горячие часы (точки, взятые за неделю, ваше время)"
L.WR_HOURS_TIP = "%d:00: взято %d, у вашей гильдии %d"
L.WR_NO_HOURS = "На этой неделе ещё не взято ни одной крепости или аванпоста."
L.WR_WATCH_MENU = "Отслеживаемые точки: оповещения о захвате везде"
L.WR_WATCH_TIP = "ЛКМ: выбрать отслеживаемые точки. Оповещения о захвате придут, где бы вы ни были."
L.HELP_WARROOM = "|cFFFFFF00/ov war|r, |cFFFFFF00/ov myguild|r: штаб и окно гильдии; |cFFFFFF00/ov watch <точка>|r: следить за крепостью, аванпостом или ареной"
L.FEAT_UNLOCKED_CHAT = "Достижение получено: %s (+%d очк.)"
L.FEAT_TITLE_FRONTS_3 = "Разведчик фронтов"
L.FEAT_SUB_FRONTS_3 = "Захватите точку на 3 разных фронтах."
L.FEAT_TITLE_FRONTS_6 = "Ветеран фронтов"
L.FEAT_SUB_FRONTS_6 = "Захватите точку на 6 разных фронтах."
L.FEAT_TITLE_FRONTS_8 = "Покоритель фронтов"
L.FEAT_SUB_FRONTS_8 = "Захватите точку на 8 разных фронтах."
L.FEAT_TITLE_NEMESIS_1 = "Награда получена"
L.FEAT_SUB_NEMESIS_1 = "Нанесите 1 смертельный удар вражеской Немезиде."
L.FEAT_TITLE_NEMESIS_10 = "Охотник на Немезид"
L.FEAT_SUB_NEMESIS_10 = "Нанесите 10 смертельных ударов вражеским Немезидам."
L.FEAT_TITLE_NEMESIS_50 = "Бич легенд"
L.FEAT_SUB_NEMESIS_50 = "Нанесите 50 смертельных ударов вражеским Немезидам."
L.FEAT_TITLE_CAPTOR_1 = "Зоркий глаз"
L.FEAT_SUB_CAPTOR_1 = "Заметьте 1 вражеского захватчика на вашем слое."
L.FEAT_TITLE_CAPTOR_15 = "Гроза захватчиков"
L.FEAT_SUB_CAPTOR_15 = "Заметьте 15 вражеских захватчиков на вашем слое."
L.FEAT_TITLE_ARENA_1 = "Боец ямы"
L.FEAT_SUB_ARENA_1 = "Захватите Арену Гурубаши для своей гильдии."
L.FEAT_TITLE_ARENA_5 = "Чемпион ямы"
L.FEAT_SUB_ARENA_5 = "Захватите Арену Гурубаши 5 раз."
L.FEAT_TITLE_ARENA_25 = "Король ямы"
L.FEAT_SUB_ARENA_25 = "Захватите Арену Гурубаши 25 раз."
L.FEAT_TITLE_SITES_5 = "Налётчик"
L.FEAT_SUB_SITES_5 = "Захватите 5 крепостей или аванпостов."
L.FEAT_TITLE_KEEPS_5 = "Мастер осады"
L.FEAT_SUB_KEEPS_5 = "Захватите каждую из 5 крепостей хотя бы раз."
L.FEAT_TITLE_GENERAL_CLAIM = "Знамя полководца"
L.FEAT_SUB_GENERAL_CLAIM = "Примите командование как генерал своей фракции."
L.FEAT_TITLE_GENERAL_SLAY = "Убийца генералов"
L.FEAT_SUB_GENERAL_SLAY = "Нанесите смертельный удар вражескому генералу."
L.FEAT_TITLE_MINER_100 = "Старатель"
L.FEAT_SUB_MINER_100 = "Добудьте 100 платины в спорных шахтах."
L.FEAT_TITLE_MINER_1000 = "Мастер-шахтёр"
L.FEAT_SUB_MINER_1000 = "Добудьте 1000 платины в спорных шахтах."
L.ARENA_EMPTY = "На этой неделе арену никто не захватил."
L.ARENA_HELD_BY = "%s: удерживает %s уже %s"
L.ARENA_MINUTES = "%d мин."
L.ARENA_NEED_GUILD = "Арена Гурубаши: вступите в гильдию, чтобы её захватить."
L.ARENA_ALREADY_OURS = "Ваша гильдия удерживает арену Гурубаши."
L.ARENA_CONTESTED = "Арена Гурубаши: в яме игрок не из вашей гильдии, захват приостановлен."
L.ARENA_HOLD_START = "Арена Гурубаши: удерживайте яму в течение %s, чтобы её захватить."
L.ARENA_HOLD_LEFT = "Арена Гурубаши: осталось %s."
L.ARENA_TAKEN = "Арена Гурубаши захвачена для вашей гильдии!"
L.ARENA_TAKEN_BY_US = "%s захватил(а) арену Гурубаши для вашей гильдии."
L.ARENA_TAKEN_FROM_US = "%s (%s) отобрал(а) арену Гурубаши у вашей гильдии."
L.LB_COL_HELD_BY = "Удерживает"
L.LB_SITE_FREE = "Не занято"
L.ARENA_UNCLAIMED = "Не занята"
L.LB_SITE_HELD_BY = "Удерживает: %s"
L.LB_SITE_WEEK = "Захваты за неделю"
L.GUILD_KILL_ALERT_ENABLED_LABEL = "Оповещения о рейдах вражеских гильдий"
L.GUILD_KILL_ALERT_ENABLED_TOOLTIP = "Предупреждает в чате, когда вражеская гильдия из 5+ игроков совершает 50+ ПП за 5 минут."
L.GUILD_KILL_ALERT = "Гильдия %s: %d+ ПП от %d+ участников%s!"
L.GUILD_KILL_ALERT_FRONT = "Гильдия %s: %d+ ПП от %d+ участников в %s%s!"
L.GUILD_KILL_DIAG_HEADER = "Оповещение о рейдах вражеских гильдий: %s, порог %d ПП и %d участников за 5 мин."
L.GUILD_KILL_ALLY_ALERT = "Союзная гильдия %s сеет хаос: %d+ ПП от %d+ участников%s!"
L.GUILD_KILL_ALLY_ALERT_FRONT = "Союзная гильдия %s сеет хаос: %d+ ПП от %d+ участников в %s%s!"
L.GUILD_KILL_ALLY_ENABLED_LABEL = "Разгромы союзных гильдий"
L.GUILD_KILL_ALLY_ENABLED_TOOLTIP = "Показывает в чате зелёным, когда гильдия вашей фракции из 5+ игроков совершает 50+ ПП за 5 минут (не чаще раза в 10 минут для каждой гильдии)."
L.GUILD_KILL_DIAG_ALLY = "Разгромы союзных гильдий: %s."
L.GUILD_KILL_DIAG_EMPTY = "За последние 5 минут ПП гильдий не получено."
L.GUILD_KILL_DIAG_ROW = "%s (%s): %d ПП, %d участников"
L.HELP_GUILD_KILLS = "|cFFFFFF00/ov guildkills [on || off || allies on || allies off || test]|r: оповещение о рейдах вражеских гильдий, разгромы союзных гильдий"
L.FACTION_CALL_NO_ONLINE  = "В сообществе не найдено союзников вашей фракции, находящихся в сети."
L.FACTION_CALL_COMBAT     = "Нельзя призвать фракцию во время боя."
L.FACTION_CALL_NOT_IN_FRONT = "Вы должны находиться на активном фронте боевых действий."
L.FACTION_CALL_TOOLTIP_NOT_IN_FRONT = "Доступно только на активном фронте боевых действий."
L.GENERAL_TOOLTIP_TITLE_ALLIANCE = "Генерал Альянса"
L.GENERAL_TOOLTIP_TITLE_HORDE = "Генерал Орды"
L.GENERAL_TOOLTIP = "Принять командование. Ваша иконка направляет всех союзников на военной карте. Один генерал на знамя."
L.GENERAL_TOOLTIP_RELEASE = "Нажмите еще раз, чтобы сложить полномочия."
L.GENERAL_ASSUMED_SELF = "Вы стали Генералом Альянса на |cFFFFD100%s|r. Знамя следует за вашими шагами."
L.GENERAL_ASSUMED_SELF_HORDE = "Вы стали Генералом Орды на |cFFFFD100%s|r. Знамя следует за вашими шагами."
L.GENERAL_RELEASED_SELF = "Вы сложили полномочия командующего знаменем."
L.GENERAL_SLOT_TAKEN = "Генерал |cFFFFD100%s|r уже ведет знамя."
L.GENERAL_NOT_LEADER = "Эту роль может взять только лидер группы или рейда."
L.GENERAL_NOT_ON_FRONT = "Вы должны находиться на активном фронте боевых действий."
L.GENERAL_COMBAT = "Нельзя принять командование во время боя."
L.GENERAL_INSTANCE = "Командование недоступно внутри подземелий/рейдов."
L.GENERAL_RECEIVED = "%s принимает командование на |cFFFFD100%s|r!"
L.GENERAL_MAP_TOOLTIP = "Генерал: %s"
L.GENERAL_ENEMY_MAP_TOOLTIP = "Вражеский генерал: %s"
L.GENERAL_FALLEN = "Генерал %s пал! Убит игроком %s."
L.GENERAL_COUNTERPART_SLAIN = "Вражеский генерал %s был убит игроком %s!"
L.GENERAL_ENEMY_ASSUMED = "Вражеский генерал %s ведет знамя на |cFFFFD100%s|r!"
L.GENERAL_SHARD_UNKNOWN = "Другая или неизвестная фаза (шард)."
L.VERSION_OUTDATED      = "Доступна более новая версия (%s). Пожалуйста, обновитесь!"
L.POPUP_OK = "Понятно"
L.POPUP_WELCOME_TITLE_ALLIANCE = "За Альянс"
L.POPUP_WELCOME_TITLE_HORDE    = "За Орду"
L.POPUP_WELCOME_BODY           = "Добро пожаловать на поле боя, |cFFFFD100%s|r.\n\nОтправляйтесь на |cFFFFD100|Haddon:Overlord:panel|hфронт боевых действий|h|r и прочитайте |cFFFFD100обучение|r (кнопка |cFFFFD100Обучение|r в окне Overlord, открывается кнопкой у мини-карты или |cFFFFD100/ov show|r)."
L.POPUP_WELCOME_NAME_FALLBACK  = "Чемпион"
L.POPUP_WELCOME_GUIDE_BTN = "Открыть обучение"
L.POPUP_UPDATE_FOREVER_1000_TITLE = "Overlord Forever"
L.POPUP_UPDATE_FOREVER_1000_BODY  = "|cFFFFD100Война началась:|r каждая почётная победа в открытом мире идёт в таблицу лидеров Overlord, на любом уровне.\n\n|cFFFFFFFFФронты войны|r\n• |cFFFFD100Нагорье Арати|r, |cFFFFD100Лок Модан|r, |cFFFFD100Дуротар|r, |cFFFFD100Ясеневый лес|r, |cFFFFD100Элвиннский лес|r, |cFFFFD100Красногорье|r и |cFFFFD100Предгорья Хилсбрада|r.\n• Только открытый мир: рейды, подземелья и поля боя не учитываются.\n\n|cFFFFD100Гильдейский аванпост|r ждёт вас на каждом фронте войны."
L.FEATURED_FRONT_ACTIVITY_TITLE      = "Недавняя активность (5 мин)"
L.FEATURED_FRONT_ACTIVITY_DASH       = "..."
L.FEATURED_FRONT_ACTIVITY_JUST_NOW   = "только что"
L.FEATURED_FRONT_ACTIVITY_MIN_AGO    = "%d мин. назад"
L.FEATURED_FRONT_ACTIVITY_KILLS      = "%d+ ПП"
L.FEATURED_FRONT_ACTIVITY_KILL_ONE    = "1+ ПП"
L.FEATURED_FRONT_ACTIVITY_CAPTURE_ONE = "1+ захват"
L.FEATURED_FRONT_ACTIVITY_CAPTURES    = "%d+ захватов"
L.SPOOF_DETECTED        = "Обнаружена модифицированная версия аддона у %s: фантомные захваты заблокированы и отменены."

-- === Anti-farming ===
L.FARM_KILL_DETECTED  = "Обнаружен фарм убийств: %s -> %s (%d+ убийств за 5 мин., статистика не засчитана)."

-- === Export ===
L.EXPORT_CLOSE          = "Закрыть"
L.FOREVER_FEATURE_UNAVAILABLE = "Недоступно в Overlord Forever."
-- poolTag = FR | EU | US | UNKNOWN (pool communaute Overlord / export Check PvP, pas la langue du royaume)
-- Format : poolTag, campaignId, startDate, endDate

-- === Mines / Gold ===
L.MINE_AZURELODE        = "Лазуритовый рудник"
L.MINE_DARROW           = "Холм Дарроу"
L.MINE_ELEMGORGE        = "Рудник ущелья Элем"
L.MINE_STONESSPLINTER   = "Рудник Камнедробов"
L.MINE_JASPERLODE       = "Яшмовая шахта"
L.GOLD_COUNTER          = "Платина: %d / %d"
L.GOLD_HEADER_TIP       = "Получайте платину в отмеченных кругах. Предгорья Хилсбрада: Лазуритовый рудник и холм Дарроу. Серебряный бор: рудник ущелья Элем. Лок Модан: рудник Камнедробов. Элвиннский лес: Яшмовая шахта."
-- GOLD_FULL, GOLD_REINFORCE_*, GOLD_BARRICADE_* : numeriques via ApplyGoldLocaleStrings() (Ressources init)
L.GOLD_NODE_BONUS       = "+%d платины (рудная жила)"
-- Texte flottant au-dessus du personnage (gain passif dans le cercle mine)
L.GOLD_FCT_GAIN         = "+%d платины"
L.GOLD_NOT_ENOUGH       = "Недостаточно платины (требуется %d)."
L.GOLD_REINFORCE        = "Атака"

-- Guild Keep
L.GUILD_KEEP_STONETALON     = "Лагерь Апарахе"
L.GUILD_KEEP_WETLANDS       = "Крепость Менетил"
L.GUILD_KEEP_BADLANDS       = "Крепость Ангор"
L.GUILD_KEEP_CROSSROADS     = "Бастион Саванны"
L.GUILD_KEEP_MULGORE        = "Луговой форт"
L.GUILD_KEEP_NEUTRAL        = "Не занято"
L.GUILD_KEEP_CAPTURING      = "Захват…"
L.GOLD_BARRICADE        = "Укрепить"
L.ENEMY_MINING_HORDE     = "Внимание! Орда добывает платину: %s!"
L.ENEMY_MINING_ALLIANCE  = "Внимание! Альянс добывает платину: %s!"
L.MINE_NEEDS_PVP        = "%s: включите PvP (/pvp), чтобы добывать здесь."
L.MINE_TOOLTIP          = "Платиновый рудник: стойте внутри круга, чтобы получать платину."
L.MINE_ENTERED          = "Вы вошли в %s. Начата добыча платины."
L.MINE_LEFT             = "Вы покинули %s. Добыча платины прекращена."
L.MINE_STOCK            = "Запасы рудника: %d / %d"
L.MINE_DEPLETED         = "Запасы в %s исчерпаны. Они восстановятся со временем."
L.CATCHUP_PHASE         = "Обнаружен догоняющий опыт: Overlord неактивен в этой фазе."
L.CATCHUP_MAP_BANNER    = "Фаза догона: Overlord неактивен"


end

-- Textes d'or / renfort : valeurs alignees sur Overlord.RessourcesConstants (defini dans Ressources.lua).
-- Appele en fin de Ressources:Initialize (tooltips au survol = apres init).
function Overlord.ApplyGoldLocaleStrings()
    local R = Overlord.RessourcesConstants
    local Loc = Overlord.L
    if not R or not Loc then return end
    if Overlord.IsFrenchLocale() then
        Loc.GOLD_FULL = string.format("Platine au maximum (%d/%d).", R.GOLD_MAX, R.GOLD_MAX)
        Loc.GOLD_REINFORCE_TIP = string.format(
            "Coûte %d platine. Votre prochaine capture de zone, avant-poste ou fort (hors capitales) se termine %d s plus tôt (temps minimum de maintien : %d s).",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION, R.REINFORCE_MIN_HOLD)
        Loc.GOLD_REINFORCE_SPENT = string.format("Platine dépensé : %d. Votre prochaine capture sera %d s plus courte.",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_ACTIVE = string.format("Attaque prête : votre prochaine capture sera %d s plus courte.", R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_USED = string.format("Attaque utilisée : temps de capture réduit de %d s.", R.REINFORCE_REDUCTION)
        Loc.GOLD_BARRICADE_TIP = string.format(
            "Coûte %d platine. La prochaine fois qu'un ennemi commence une capture sur l'une de vos zones de front, il devra tenir %d s de plus.",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_SPENT = string.format("Platine dépensé : %d. La prochaine capture ennemie sur vos zones durera %d s de plus.",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_ACTIVE = string.format("Renfort prêt : la prochaine capture ennemie sur vos zones durera %d s de plus.", R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_USED = string.format("Renfort déclenché : l'ennemi doit tenir %d s de plus.", R.BARRICADE_INCREASE)
    elseif Overlord.IsSpanishLocale() then
        Loc.GOLD_FULL = string.format("Platino al máximo (%d/%d).", R.GOLD_MAX, R.GOLD_MAX)
        Loc.GOLD_REINFORCE_TIP = string.format(
            "Cuesta %d de platino. Tu próxima captura de zona, avanzada o fortaleza (no capitales) termina %d s antes (tiempo mínimo de mantenimiento: %d s).",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION, R.REINFORCE_MIN_HOLD)
        Loc.GOLD_REINFORCE_SPENT = string.format("Platino gastado: %d. Tu próxima captura será %d s más corta.",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_ACTIVE = string.format("Ataque listo: tu próxima captura será %d s más corta.", R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_USED = string.format("Ataque usado: tiempo de captura reducido %d s.", R.REINFORCE_REDUCTION)
        Loc.GOLD_BARRICADE_TIP = string.format(
            "Cuesta %d de platino. La próxima vez que un enemigo inicie una captura en una de tus zonas de frente, deberá mantener %d s más.",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_SPENT = string.format("Platino gastado: %d. La próxima captura enemiga en tus zonas durará %d s más.",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_ACTIVE = string.format("Refuerzo listo: la próxima captura enemiga en tus zonas durará %d s más.", R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_USED = string.format("Refuerzo activado: el enemigo debe mantener %d s más.", R.BARRICADE_INCREASE)
    elseif Overlord.IsGermanLocale() then
        Loc.GOLD_FULL = string.format("Platin-Maximum erreicht (%d/%d).", R.GOLD_MAX, R.GOLD_MAX)
        Loc.GOLD_REINFORCE_TIP = string.format(
            "Kostet %d Platin. Eure nächste Zonen-, Außenposten- oder Gildenfestungs-Eroberung (keine Hauptstädte) endet %d s früher (Mindesthaltezeit: %d s).",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION, R.REINFORCE_MIN_HOLD)
        Loc.GOLD_REINFORCE_SPENT = string.format("%d Platin ausgegeben. Nächste Eroberung dauert %d s kürzer.",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_ACTIVE = string.format("Angriff bereit: Eure nächste Eroberung dauert %d s kürzer.", R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_USED = string.format("Angriff eingesetzt: Eroberungszeit um %d s verkürzt.", R.REINFORCE_REDUCTION)
        Loc.GOLD_BARRICADE_TIP = string.format(
            "Kostet %d Platin. Beim nächsten feindlichen Eroberungsstart auf einer Eurer Frontzonen muss der Feind %d s länger halten.",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_SPENT = string.format("%d Platin ausgegeben. Nächste feindliche Eroberung auf Euren Zonen dauert %d s länger.",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_ACTIVE = string.format("Verstärkung bereit: Nächste feindliche Eroberung auf Euren Zonen dauert %d s länger.", R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_USED = string.format("Verstärkung ausgelöst: Der Feind muss %d s länger halten.", R.BARRICADE_INCREASE)
    elseif Overlord.IsRussianLocale() then
        Loc.GOLD_FULL = string.format("Достигнут максимум платины (%d/%d).", R.GOLD_MAX, R.GOLD_MAX)
        Loc.GOLD_REINFORCE_TIP = string.format(
            "Стоимость: %d платины. Ваш следующий захват зоны, аванпоста или гильдейской крепости (кроме столиц) завершится на %d сек раньше (минимальное время удержания: %d сек).",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION, R.REINFORCE_MIN_HOLD)
        Loc.GOLD_REINFORCE_SPENT = string.format("Потрачено %d платины. Следующий захват займет на %d сек меньше времени.",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_ACTIVE = string.format("Атака готова: ваш следующий захват займет на %d сек меньше времени.", R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_USED = string.format("Атака использована: время захвата сокращено на %d сек.", R.REINFORCE_REDUCTION)
        Loc.GOLD_BARRICADE_TIP = string.format(
            "Стоимость: %d платины. При следующем начале вражеского захвата на одной из ваших фронтовых зон противнику придется удерживать её на %d сек дольше.",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_SPENT = string.format("Потрачено %d платины. Следующий вражеский захват на ваших зонах займет на %d сек больше времени.",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_ACTIVE = string.format("Усиление готово: следующий вражеский захват на ваших зонах займет на %d сек больше времени.", R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_USED = string.format("Усиление сработало: противник должен удерживать зону на %d сек дольше.", R.BARRICADE_INCREASE)
    elseif Overlord.IsPortugueseLocale() then
        Loc.GOLD_FULL = string.format("Limite de platina atingido (%d/%d).", R.GOLD_MAX, R.GOLD_MAX)
        Loc.GOLD_REINFORCE_TIP = string.format(
            "Custa %d de platina. Sua próxima captura de ponto, posto ou forte (exceto capitais) termina %d segundos antes (tempo mínimo: %d s).",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION, R.REINFORCE_MIN_HOLD)
        Loc.GOLD_REINFORCE_SPENT = string.format("Platina gasta: %d. Sua próxima captura será %d s mais curta.",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_ACTIVE = string.format("Ataque pronto: próxima captura %d s mais curta.", R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_USED = string.format("Ataque usado: captura reduzida em %d s.", R.REINFORCE_REDUCTION)
        Loc.GOLD_BARRICADE_TIP = string.format(
            "Custa %d de platina. A próxima captura inimiga de um dos seus pontos exige mais %d segundos.",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_SPENT = string.format("Platina gasta: %d. Próxima captura inimiga demora mais %d s.",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_ACTIVE = string.format("Reforço pronto: próxima captura inimiga demora mais %d s.", R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_USED = string.format("Reforço ativado: o inimigo precisa segurar por mais %d s.", R.BARRICADE_INCREASE)
    elseif Overlord.IsChineseLocale() then
        Loc.GOLD_FULL = string.format("白金已达上限（%d/%d）。", R.GOLD_MAX, R.GOLD_MAX)
        Loc.GOLD_REINFORCE_TIP = string.format(
            "花费 %d 点白金。下次占领据点、前哨或公会要塞（首都除外）时缩短 %d 秒（最短需 %d 秒）。",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION, R.REINFORCE_MIN_HOLD)
        Loc.GOLD_REINFORCE_SPENT = string.format("已花费 %d 点白金。下次占领缩短 %d 秒。",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_ACTIVE = string.format("进攻准备就绪：下次占领缩短 %d 秒。", R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_USED = string.format("进攻已生效：占领时间缩短 %d 秒。", R.REINFORCE_REDUCTION)
        Loc.GOLD_BARRICADE_TIP = string.format(
            "花费 %d 点白金。敌人下次占领你的一个战线据点时，需额外守住 %d 秒。",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_SPENT = string.format("已花费 %d 点白金。敌人下次占领需额外 %d 秒。",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_ACTIVE = string.format("增援准备就绪：敌人下次占领需额外 %d 秒。", R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_USED = string.format("增援已生效：敌人需额外守住 %d 秒。", R.BARRICADE_INCREASE)
    else
        Loc.GOLD_FULL = string.format("Platinum cap reached (%d/%d).", R.GOLD_MAX, R.GOLD_MAX)
        Loc.GOLD_REINFORCE_TIP = string.format(
            "Costs %d platinum. Your next zone, outpost, or Guild Keep capture (not capitals) finishes %d seconds sooner (minimum hold time %d s).",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION, R.REINFORCE_MIN_HOLD)
        Loc.GOLD_REINFORCE_SPENT = string.format("%d platinum spent. Next capture will be %d s shorter.",
            R.GOLD_SPEND_COST, R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_ACTIVE = string.format("Attack ready: your next capture will be %d s shorter.", R.REINFORCE_REDUCTION)
        Loc.GOLD_REINFORCE_USED = string.format("Attack used: capture time reduced by %d s.", R.REINFORCE_REDUCTION)
        Loc.GOLD_BARRICADE_TIP = string.format(
            "Costs %d platinum. The next time an enemy starts capturing one of your front zones, they must hold %d seconds longer.",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_SPENT = string.format("%d platinum spent. Next enemy capture on your zones will take %d s longer.",
            R.GOLD_SPEND_COST, R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_ACTIVE = string.format("Reinforce ready: the next enemy capture on your zones will take %d s longer.", R.BARRICADE_INCREASE)
        Loc.GOLD_BARRICADE_USED = string.format("Reinforce triggered: enemy must hold %d s longer.", R.BARRICADE_INCREASE)
    end
end
