date = os.date
-- Tests for #6 (War Room), #9 (My Guild & Site Watchlist), and #10 (Sealed Personal PvP Feats in Hall of Fame).
local now = 1000
function GetTime() return now end
function time() return 1795000000 + math.floor(now) end
function GetServerTime() return time() end
function GetLocale() return "frFR" end
function IsInInstance() return false end
function IsInGuild() return true end
function GetGuildInfo() return "Iron Vanguard" end
function wipe(t) for k in pairs(t) do t[k] = nil end; return t end
function strsplit(sep, value, limit)
    local fields, start = {}, 1
    while not limit or #fields < limit - 1 do
        local at = value:find(sep, start, true)
        if not at then break end
        fields[#fields + 1] = value:sub(start, at - 1)
        start = at + #sep
    end
    fields[#fields + 1] = value:sub(start)
    return (unpack or table.unpack)(fields)
end

local printed, toasts = {}, {}
OverlordDB = {}
OverlordCharDB = {}
Overlord = {
    L = {},
    PlayerFaction = "Alliance",
    PrintNotification = function(_, msg) printed[#printed + 1] = msg end,
    RankToast = {
        ShowCustom = function(_, title, icon, points)
            toasts[#toasts + 1] = { title = title, icon = icon, points = points }
        end,
    },
    Sync = {
        GetPlayerFullName = function() return "Troma Hero" end,
        CanonicalForeverName = function(_, n) return n end,
    },
}

assert(loadfile("PersonalFeats.lua"))()
assert(loadfile("WarRoom.lua"))()
local PF = Overlord.PersonalFeats
local WR = Overlord.WarRoom

-- ============================================================
-- 1. Personal Feats (#10): progression, seal, restore, instance guard, toast, HallOfFame merge
-- ============================================================
assert(PF:GetRecord(false) == nil, "read alone must not create a record")

-- Instance suspension blocks crediting
Overlord.InstanceSuspended = true
assert(PF:RecordNemesisKill() == false)
assert(PF:GetRecord(false) == nil, "instance credit must be ignored")
Overlord.InstanceSuspended = false

-- Credit Nemesis kill -> unlocks nemesis_1 (+10 pts) with toast & chat line
assert(PF:RecordNemesisKill() == true)
assert(#toasts == 1 and toasts[1].points == 10, "nemesis_1 should fire RankToast.ShowCustom")
assert(#printed == 1, "nemesis_1 should print unlock notice")

-- Fronts (8 distinct -> fronts_3, fronts_6, fronts_8)
for _, fid in ipairs({ "arathi", "loch_modan", "durotar", "ashenvale", "elwynn", "redridge", "hillsbrad", "tanaris", "riverglades" }) do
    PF:RecordFrontCapture(fid)
end
-- Duplicate front capture does not re-unlock
PF:RecordFrontCapture("arathi")

-- Keeps & Sites (5 distinct keeps -> sites_5 + keeps_5)
for i = 1, 5 do PF:RecordSiteCapture("keep_" .. i, true) end
-- Arena, CaptorSpot, General, Mining
PF:RecordArenaCapture()
PF:RecordCaptorSpotted()
PF:RecordGeneralClaim()
-- General slain: the down message's killer name is no proof; only our own blow on him is.
assert(PF:RecordGeneralSlay("Enemy General") == false, "a General's fall without our blow must not credit")
PF:NoteOwnBlowOn("Enemy General")
assert(PF:RecordGeneralSlay("Other General") == false, "our blow on somebody else proves nothing")
assert(PF:RecordGeneralSlay("Enemy General") == true, "our blow on the fallen General credits")
assert(PF:RecordGeneralSlay("Enemy General") == false, "one blow credits one fall")
PF:NoteOwnBlowOn("Late General")
now = now + PF.OWN_BLOW_SEC + 1
assert(PF:RecordGeneralSlay("Late General") == false, "an old blow is no proof")
PF:RecordMinePlatinum(100)

local rec, name = PF:GetRecord(false)
assert(rec and PF:IsValidRecord(name, rec), "saved feats record must carry valid seal")
assert(rec.unlocked.fronts_3 and rec.unlocked.fronts_6 and rec.unlocked.fronts_8, "all 3 front feats unlocked")
assert(rec.unlocked.sites_5 and rec.unlocked.keeps_5, "site and 5-keep feats unlocked")
assert(rec.unlocked.arena_1 and rec.unlocked.captor_1 and rec.unlocked.general_claim and rec.unlocked.general_slay and rec.unlocked.miner_100,
    "core PvP feats unlocked")

-- Tamper resistance: corrupt OverlordDB record -> automatically restored from OverlordCharDB.feats
OverlordDB.featsByCharacter[name].nemesis = 9999
assert(not PF:IsValidRecord(name, OverlordDB.featsByCharacter[name]), "tampered record must fail seal check")
local restored = PF:GetRecord(false)
assert(restored and restored.nemesis == 1 and PF:IsValidRecord(name, restored),
    "corrupted OverlordDB record should restore from intact OverlordCharDB.feats")

-- Before the full name is known nothing is credited (never a first name alone)
Overlord.Sync.GetPlayerFullName = function() return "" end
assert(PF:RecordNemesisKill() == false, "no credit before the full name is known")
Overlord.Sync.GetPlayerFullName = function() return "Troma Hero" end

-- If BOTH DB and CharDB are tampered, record is treated as invalid (returns nil on read, fresh on write)
OverlordDB.featsByCharacter[name].nemesis = 9999
OverlordCharDB.feats.nemesis = 9999
assert(PF:GetRecord(false) == nil, "double-tampered record must not be trusted")
OverlordCharDB.feats = nil
OverlordDB.featsByCharacter = {}
PF:RecordNemesisKill()

-- HallOfFameData integration ("lifetime" merges 15 ranks + 17 personal feats = 32 rows)
Overlord.Ranks = {
    GetFeatView = function()
        local r = {}
        for i = 1, 15 do
            r[i] = { kind = "lifetime", title = "Rank " .. i, subtitle = "Desc", points = 10, earned = i == 1, searchHaystack = "rank " .. i }
        end
        return { rows = r, stats = { totalCount = 15, earnedCount = 1, totalPoints = 10, donorCount = 0 } }
    end,
}
assert(loadfile("HallOfFameData.lua"))()
local view = Overlord.HallOfFameData:GetHonorView("lifetime")
assert(#view.rows == 15 + #PF.DEFS, "lifetime view must include 15 ranks + all Personal Feats: " .. #view.rows)
assert(view.stats.earnedCount == 2 and view.stats.totalPoints == 20,
    "lifetime stats must sum rank + personal feat counts/points: " .. tostring(view.stats.earnedCount) .. "/" .. tostring(view.stats.totalPoints))
local filtered = Overlord.HallOfFameData:GetHonorView("lifetime", "mineur")
assert(#filtered.rows >= 1, "search inside lifetime must find French Personal Feats")

-- ============================================================
-- 2. War Room: threats, openings, this week's victories (real Outpost/Zones API shapes)
-- ============================================================
Overlord.L = {
    CAMPAIGN_UI_PROTECT = "Protect %s!", CAMPAIGN_UI_SLAY = "Slay %s!", CAMPAIGN_UI_LEADER_SIEGE = "Siege: %s",
    GUILD_KEEP_WETLANDS = "Donjon de Menethil",
    OUTPOST_ARATHI_NAME = "Avant-poste d'Arathi",
    OUTPOST_SILVERPINE_NAME = "Avant-poste des Pins-Argent",
}
local zonesByFront = {
    arathi = {
        { id = "farm", name = "Farm", owner = "Alliance", status = "captured" },
        -- Horde attacks the mine the Alliance holds: the owner is the attacker while in progress.
        { id = "mine", name = "Mine", owner = "Horde", previousOwner = "Alliance", status = "in_progress",
            holdTimeElapsed = 60, holdTimeRequired = 120 },
        { id = "refuge", name = "Refuge", owner = "Alliance", status = "captured" },
        { id = "hammerfall", name = "Hammerfall", owner = "Horde", status = "captured" },
    },
    hillsbrad = {
        { id = "southshore", name = "Southshore", owner = "Alliance", status = "captured" },
        { id = "tarren", name = "Tarren Mill", owner = "Horde", status = "captured", attackable = true },
        { id = "durnholde", name = "Durnholde", owner = "Alliance", previousOwner = "Horde", status = "in_progress",
            holdTimeElapsed = 30, holdTimeRequired = 120 },
        -- The Horde holding its own point (a defence): no threat, no opening.
        { id = "hold", name = "Hold", owner = "Horde", previousOwner = "Horde", status = "in_progress",
            holdTimeElapsed = 10, holdTimeRequired = 100 },
    },
}
local capitals = { refuge = "Alliance", hammerfall = "Horde" }
Overlord.Fronts = {
    Order = { "arathi", "hillsbrad" },
    GetFeaturedFrontId = function() return "hillsbrad" end,
    GetFeaturedFrontDisplayName = function(_, id) return id == "arathi" and "Arathi" or "Hillsbrad" end,
    GetFront = function(_, id)
        return { id = id, preferredMapID = id == "arathi" and 1417 or 1424, zones = zonesByFront[id] }
    end,
    GetEnemyCapitalId = function(_, side, fid)
        if fid ~= "arathi" then return nil end
        return side == "Alliance" and "hammerfall" or "refuge"
    end,
    GetZone = function(_, zid, fid)
        for _, z in ipairs(zonesByFront[fid] or {}) do if z.id == zid then return z end end
    end,
}
Overlord.Zones = {
    GetInterruptedCaptureRevertOwner = function(_, z) return z.previousOwner end,
    IsZoneAttackable = function(_, z) return z.attackable == true end,
    GetBaseZoneFixedOwner = function(_, zid) return capitals[zid] end,
}
local activity = { { frontId = "arathi", active = true, kills = 200, captures = 2, ageSeconds = 10 } }
Overlord.FrontActivity = { GetActivityRows = function() return activity end }
local victories = {
    { frontId = "arathi", faction = "Alliance" }, { frontId = "arathi", faction = "Horde" },
    { frontId = "hillsbrad", faction = "Alliance" }, { frontId = "hillsbrad", faction = "Alliance" },
    { frontId = "hillsbrad", faction = "Neutral" },
}
Overlord.GetDominationVictoryList = function() return victories end
-- Real keys and fields: displayNameKey, no name; fortresses flagged as GuildKeepSites does.
Overlord.OutpostSites = {
    wetlands = { id = "wetlands_guild_keep", siteKey = "wetlands", displayNameKey = "GUILD_KEEP_WETLANDS", isFortress = true, mapID = 1437 },
    arathi = { id = "arathi_outpost", siteKey = "arathi", displayNameKey = "OUTPOST_ARATHI_NAME", frontId = "arathi", mapID = 1417 },
    silverpine = { id = "silverpine_outpost", siteKey = "silverpine", displayNameKey = "OUTPOST_SILVERPINE_NAME", standaloneOpenWorld = true, mapID = 1421, center = { 50, 50 } },
}
local opStates = {
    wetlands = { status = "held", ownerGuild = "Iron Vanguard", ownerFaction = "Alliance", heldCapturerName = "Troma Hero" },
    arathi = { status = "held", ownerGuild = "Blood Oath", ownerFaction = "Horde" },
    -- Under assault by the Horde: the shown tenant is still the guild holding it (ours).
    silverpine = { status = "in_progress", ownerGuild = "Blood Oath", ownerFaction = "Horde",
        previousOwnerGuild = "Iron Vanguard", previousOwnerFaction = "Alliance", holdTimeElapsed = 90, holdTimeRequired = 100 },
}
local L = Overlord.L
Overlord.Outpost = {
    GetLocalPlayerGuild = function() return "Iron Vanguard" end,
    GetSite = function(_, k) return Overlord.OutpostSites[k] end,
    GetState = function(_, k) return opStates[k] end,
    GetDisplayName = function(_, site)
        if site and site.displayNameKey and L[site.displayNameKey] then return L[site.displayNameKey] end
        return "Outpost"
    end,
    -- (The real one: held -> owner; in_progress -> the previous owner.)
    GetOutpostDisplayTenant = function(_, st)
        if not st then return "", nil end
        if st.status == "held" then return st.ownerGuild or "", st.ownerFaction end
        if st.status == "in_progress" then return st.previousOwnerGuild or "", st.previousOwnerFaction end
        return "", nil
    end,
    IsOutpostCaptureLive = function(_, st) return st and st.status == "in_progress" or false end,
}
local arenaFold = {
    holder = { guild = "Iron Vanguard", faction = "Alliance", capturer = "Troma Hero", ts = time() },
    recent = {
        { guild = "Iron Vanguard", faction = "Alliance", previous = "Shadow Clan", previousFaction = "Horde" },
        { guild = "Shadow Clan", faction = "Horde", previous = "Iron Vanguard", previousFaction = "Alliance" },
        { guild = "Shadow Clan", faction = "Horde" },
    },
}
Overlord.Arena = { MAP_SITE = { mapID = 1434, center = { 30.6, 47.3 } }, Fold = function() return arenaFold end }

-- 2a. Right now: threats first our guild's site, then our points; openings wait 5 minutes online.
WR._loadAt = now
local nowView = WR:BuildNow()
do
    -- The Tools flap's reading: the same captures against us, nothing else, and the first to end.
    local list, first = WR:AgainstUs()
    assert(#list == 2 and list[1].left == 10 and first == 10 and #WR:BuildNow(true).chances <= #nowView.chances, "against us: " .. #list .. ", " .. tostring(first))
    for _, row in ipairs(WR:BuildNow(true).chances) do assert(row.kind ~= "front", "the quiet fronts read for nothing") end
    -- (A neutral point the enemy takes is a threat, not a capture against us.)
    local refuge = zonesByFront.arathi[1]
    refuge.owner, refuge.status, refuge.holdTimeElapsed, refuge.holdTimeRequired = "Horde", "in_progress", 119, 120
    list, first = WR:AgainstUs()
    assert(#WR:BuildNow(true).threats == 3 and #list == 2 and first == 10, "a neutral grab counts against us")
    refuge.owner, refuge.status, refuge.holdTimeElapsed, refuge.holdTimeRequired = "Alliance", "captured", nil, nil
    local kept = Overlord.Outpost.GetState
    Overlord.Outpost.GetState = function(o, k) local st = {} for a, b in pairs(kept(o, k)) do st[a] = b end st.isContested = true return st end
    local held = WR:AgainstUs()
    assert(held[1].left == nil and held[1].pct == 90, "a time on a contested capture")
    Overlord.Outpost.GetState = kept
    -- (Told 4 s ago and seen from afar: the same percentage, the time runs on; ours to hold: as it is.)
    local mine, server = zonesByFront.arathi[2], Overlord.ServerNow
    Overlord.ServerNow = function() return 5000 end
    mine.updatedAt = 4996
    list = WR:AgainstUs()
    assert(list[2].name == "Mine" and list[2].pct == 50 and list[2].left == 56, "the mine: " .. tostring(list[2].left))
    mine.isContested = true
    assert(WR:AgainstUs()[2].left == nil, "a time on a contested point")
    mine.isContested, mine._restoredInProgress = nil, true
    assert(WR:AgainstUs()[2].left == nil, "a time nobody confirmed since login")
    mine._restoredInProgress, mine._remoteCaptureLease = nil, { rising = false }
    assert(WR:AgainstUs()[2].left == nil, "a time on a capture that goes back")
    mine._remoteCaptureLease = { rising = true }
    assert(WR:AgainstUs()[2].left == 56)
    mine._remoteCaptureLease = nil
    mine.updatedAt = 4000
    assert(WR:AgainstUs()[2].left == nil, "a time below zero")
    mine.updatedAt, Overlord.ServerNow = nil, server
end
-- 2.12.1: an assault of a keep seen from afar: silent for three minutes, no time told; for five, no threat.
do
    local kept, server, at, ours = Overlord.Outpost.GetState, Overlord.ServerNow, 0, nil
    Overlord.ServerNow = function() return 90000 end
    Overlord.Outpost.GetState = function(o, k)
        local st = {}
        for a, b in pairs(kept(o, k)) do st[a] = b end
        st.updatedAt, st.holdAuthorityLocal, st.holdTimeElapsed, st.holdTimeRequired = 90000 - at, ours, 10, 900
        return st
    end
    local function site() for _, r in ipairs(WR:BuildNow(true).threats) do if r.siteKey == "silverpine" then return r end end end
    at = 170 assert(site() and site().left, "an assault told of lately has no time")
    at = 190 assert(site() and not site().left, "the time of a silent assault runs to a capture nobody makes")
    at = 310 assert(not site(), "an assault silent for five minutes is still a threat")
    ours = true assert(site() and site().left, "the capture we hold ourselves is taken for silent")
    Overlord.Outpost.GetState, Overlord.ServerNow = kept, server
end
assert(#nowView.threats == 2, "two enemy captures expected: " .. #nowView.threats)
local t1, t2 = nowView.threats[1], nowView.threats[2]
assert(t1.kind == "site" and t1.siteKey == "silverpine" and t1.ours and t1.pct == 90
    and t1.attacker == "Blood Oath" and t1.holder == "Iron Vanguard", "our guild's site comes first")
assert(t2.kind == "zone" and t2.name == "Mine" and t2.pct == 50 and t2.holderFaction == "Alliance"
    and t2.attackerFaction == "Horde" and t2.prio == 3, "then our faction's point")
assert(nowView.waiting and #nowView.chances == 1 and nowView.chances[1].name == "Durnholde"
    and nowView.chances[1].ally and nowView.chances[1].pct == 25,
    "before 5 minutes online, only allied captures to finish")
now = now + WR.QUIET_SEC + 1
nowView = WR:BuildNow()
assert(not nowView.waiting and #nowView.chances == 2, "a quiet front shows after 5 minutes")
local quiet = nowView.chances[2]
assert(quiet.kind == "front" and quiet.frontId == "hillsbrad" and quiet.points == 1 and quiet.sites == 0,
    "Hillsbrad is quiet with one point to attack (Arathi is fighting)")
activity = {}
now = now + 1 -- (activity is read once per refresh: a new frame)
nowView = WR:BuildNow()
local arathiQuiet
for _, c in ipairs(nowView.chances) do if c.frontId == "arathi" and c.kind == "front" then arathiQuiet = c end end
assert(arathiQuiet and arathiQuiet.points == 0 and arathiQuiet.sites == 1,
    "a quiet Arathi offers its outpost held by the Horde")
zonesByFront.arathi[1]._loginSyncUnconfirmed = true
for _, c in ipairs(WR:BuildNow().chances) do
    assert(c.frontId ~= "arathi" or c.kind ~= "front", "a front not confirmed since login is never called quiet")
end
zonesByFront.arathi[1]._loginSyncUnconfirmed = nil
activity = { { frontId = "arathi", active = true, kills = 200, captures = 2, ageSeconds = 10 } }
now = now + 1

-- 2b. Victories: a point under capture counts for its defender; points before the assault.
-- 3.0.0: the capital waits for its hour (Campaign.AssaultHour); a closed front has a holder.
local assaultFrom = time() + 3600
local closedArathi = false -- (as the real one: a closed front waits for no hour)
Overlord.Campaign = { AssaultHour = function(_, id) return not closedArathi and id == "arathi" and assaultFrom or nil end,
    Holder = function() end }
local vic = WR:BuildVictoryRows()
assert(#vic == 2, "one row per front")
local ar, hb = vic[1], vic[2]
assert(ar.alliance == 3 and ar.horde == 1 and ar.total == 4, "the mine counts for the Alliance while taken")
assert(ar.missing.Alliance == 0 and ar.missing.Horde == 2, "points before the assault: " .. ar.missing.Horde)
assert(ar.open and ar.open.faction == "Alliance" and ar.open.capital == "Hammerfall" and not ar.assault,
    "the Alliance may assault Hammerfall")
assert(ar.wins.Alliance == 1 and ar.wins.Horde == 1, "wins of the week on the front")
assert(ar.assaultFrom == assaultFrom and hb.assaultFrom == nil, "the hour of the assault")
Overlord.Fronts.GetClosedTag = function(_, id) return id == "arathi" and " (closed)" or "" end
closedArathi = true
local shut = WR:BuildVictoryRows()
assert(shut[1].closedTag == " (closed)" and shut[1].assaultFrom == nil and shut[2].closedTag == nil,
    "a closed front reads as one in play, or promises a victory")
local wasClosed = Overlord.Fronts.IsFrontClosed
Overlord.Fronts.IsFrontClosed = function(_, id) return id == "arathi" end
shut = WR:BuildVictoryRows()
assert(shut[1].frontId == "hillsbrad" and shut[2].frontId == "arathi", "the open front is not on top")
Overlord.Fronts.IsFrontClosed = wasClosed
Overlord.Fronts.GetClosedTag = nil
closedArathi = false
assert(ar.activity and ar.activity.kills == 200, "the front's fighting")
assert(hb.featured and hb.wins.Alliance == 2 and hb.wins.Horde == 0,
    "Hillsbrad: featured, two Alliance wins, a neutral entry ignored")
assert(hb.alliance == 1 and hb.horde == 3, "Durnholde counts for the Horde while the Alliance takes it")
zonesByFront.arathi[4].status, zonesByFront.arathi[4].owner = "in_progress", "Alliance"
zonesByFront.arathi[4].previousOwner, zonesByFront.arathi[4].holdTimeElapsed = "Horde", 30
zonesByFront.arathi[4].holdTimeRequired = 60
ar = WR:BuildVictoryRows()[1]
assert(ar.assault and ar.assault.faction == "Alliance" and ar.assault.pct == 50, "the capital assault under way")
zonesByFront.arathi[4].status, zonesByFront.arathi[4].owner = "captured", "Alliance"
ar = WR:BuildVictoryRows()[1]
assert(ar.fallen and ar.fallen.faction == "Alliance" and ar.fallen.capital == "Hammerfall", "Hammerfall held by the Alliance")
zonesByFront.arathi[4].owner, zonesByFront.arathi[4].previousOwner = "Horde", nil

-- 2c. Watchlist: shown names, known keys only.
assert(WR:IsSiteWatched("wetlands") == false and WR:GetWatchedCount() == 0)
assert(WR:ToggleWatchSite("nowhere", true) == false, "an unknown key must not be watched")
assert(WR:ToggleWatchSite("wetlands", true) == true)
assert(WR:ToggleWatchSite(WR.ARENA_SITE_KEY, true) == true)
assert(WR:IsSiteWatched("wetlands") and WR:IsSiteWatched(WR.ARENA_SITE_KEY) and WR:GetWatchedCount() == 2)
assert(WR:ResolveSiteKey("Donjon de Menethil") == "wetlands", "a shown name resolves to its key")
assert(WR:ResolveSiteKey("ARATHI") == "arathi" and WR:ResolveSiteKey("arena") == WR.ARENA_SITE_KEY)
assert(WR:ResolveSiteKey("nowhere") == nil)
assert(WR:GetSiteDisplayName("arathi") == "Avant-poste d'Arathi")
local keys = WR:KnownSiteKeys()
assert(#keys == 4 and keys[#keys] == WR.ARENA_SITE_KEY, "every site and the arena in the watch menu")

-- 2d. My Guild: ranks, the captures that pass the guild above or let the one below pass.
local memberWalks = 0
local weekly = {
    rivalries = {
        { taker = "Iron Vanguard", takerFaction = "Alliance", victim = "Blood Oath", victimFaction = "Horde", count = 3 },
        { taker = "Blood Oath", takerFaction = "Horde", victim = "Iron Vanguard", victimFaction = "Alliance", count = 1 },
        { taker = "Apex Horde", takerFaction = "Horde", victim = "Other Lions", victimFaction = "Alliance", count = 5 },
    },
    hours = {}, lossHours = { ["iron vanguard"] = {} },
}
-- (Index 22 = 21:00: the ledger counts hours from 1.)
for h = 1, 24 do weekly.hours[h] = h == 22 and 6 or 0; weekly.lossHours["iron vanguard"][h] = h == 22 and 2 or 0 end
Overlord.Leaderboard = {
    GUILD_RATING_POINTS = { zone = 100, outpost = 150, keep = 200 },
    _displayCache = {
        sortedGuilds = {
            { guild = "Apex Horde", faction = "Horde", kills = 1500 },
            { guild = "Iron Vanguard", faction = "Alliance", kills = 1080 },
        },
        sortedGuildRating = {
            { guild = "Apex Horde", faction = "Horde", points = 420 },
            { guild = "Iron Vanguard", faction = "Alliance", points = 400 },
            { guild = "Low Guild", faction = "Horde", points = 250 },
        },
    },
    playerInfo = { ["Troma Hero"] = { class = "WARRIOR" }, ["Ally Two"] = { class = "MAGE" } },
    GetGuildMembers = function()
        memberWalks = memberWalks + 1
        return { { name = "Troma Hero", kills = 600 }, { name = "Ally Two", kills = 480 } }
    end,
    PeekOutpostWeeklyStats = function() return weekly end,
}
local snap = WR:BuildMyGuildSnapshot()
assert(snap.guild == "Iron Vanguard", "guild name")
assert(snap.killsRank == 2 and snap.killsGap == 421 and snap.killsAboveGuild == "Apex Horde",
    "kills gap mismatch: " .. tostring(snap.killsGap))
assert(snap.ratingRank == 2 and snap.ratingGap == 21 and snap.ratingAboveGuild == "Apex Horde",
    "rating gap mismatch: " .. tostring(snap.ratingGap))
assert(snap.ratingBelowGuild == "Low Guild" and snap.ratingBelowGap == 151, "the guild below: " .. tostring(snap.ratingBelowGap))
local k, o, z = WR:CapturesForGap(snap.ratingGap)
assert(k == 1 and o == 1 and z == 1, "21 points: one keep, one outpost or one point")
k, o, z = WR:CapturesForGap(snap.ratingBelowGap)
assert(k == 1 and o == 2 and z == 2, "151 points: one keep, two outposts or two points")
assert(#snap.holdings == 3, "keep + besieged outpost + arena in holdings: " .. #snap.holdings)
assert(#snap.members == 2 and snap.members[1].name == "Troma Hero" and snap.members[1].share == 56,
    "top member mismatch: " .. tostring(snap.members[1] and snap.members[1].share))
-- Guild against guild: the ledger (our pairs only) and the arena (any guild).
assert(#snap.vs == 2, "Blood Oath and Shadow Clan, not Apex Horde's own fights: " .. #snap.vs)
assert(snap.vs[1].guild == "Blood Oath" and snap.vs[1].took == 3 and snap.vs[1].lost == 1, "Blood Oath 3 / 1")
assert(snap.vs[2].guild == "Shadow Clan" and snap.vs[2].took == 1 and snap.vs[2].lost == 1, "Shadow Clan 1 / 1 at the arena")
assert(snap.hours == weekly.hours and snap.lossHours == weekly.lossHours["iron vanguard"], "our hours")
-- Members: one walk of the kill index per 30 s, not per refresh.
local walks = memberWalks
WR:BuildMyGuildSnapshot()
assert(memberWalks == walks, "a refresh within 30 s must reuse the member list")
now = now + WR.MEMBERS_TTL + 1
WR:BuildMyGuildSnapshot()
assert(memberWalks == walks + 1, "the member list refreshes after 30 s")
-- First in the rating: no guild above.
Overlord.Leaderboard._displayCache.sortedGuildRating[1].points = 100
table.sort(Overlord.Leaderboard._displayCache.sortedGuildRating, function(a, b) return a.points > b.points end)
snap = WR:BuildMyGuildSnapshot()
assert(snap.ratingRank == 1 and snap.ratingGap == nil and snap.ratingBelowGuild == "Low Guild", "first in the rating")

-- 2e. Arena watchlist alert fires when another guild takes Gurubashi Arena.
local arenaPrints = {}
Overlord.PrintNotification = function(_, msg) arenaPrints[#arenaPrints + 1] = msg end
assert(loadfile("Arena.lua"))()
Overlord.Arena:TellGuild(
    { guild = "Blood Oath", capturer = "Orc One" },
    { guild = "Shadow Clan", capturer = "Orc Two" }
)
assert(#arenaPrints == 1 and arenaPrints[1]:find("Shadow Clan", 1, true),
    "Watched Gurubashi Arena should notify when another guild takes it")
-- (Arena.lua fills the table it finds: a fresh mock again.)
Overlord.Arena = { MAP_SITE = { mapID = 1434, center = { 30.6, 47.3 } }, Fold = function() return arenaFold end }

-- ============================================================
-- 3. The window: built once, both tabs painted, clicks and tooltips, no stray global
-- ============================================================
local function noop() end
local frames = {}
local Frame = {}
Frame.__index = function(_, key)
    local m = rawget(Frame, key)
    if m ~= nil then return m end
    -- (Methods only: a field the code set itself, or never set, stays nil.)
    if type(key) == "string" and key:match("^%u") then return noop end
    return nil
end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:SetShown(v) self.shown = v and true or false end
function Frame:IsShown() return self.shown == true end
function Frame:SetText(t) self.text = t end
function Frame:GetText() return self.text end
function Frame:SetScript(name, fn) self.scripts[name] = fn end
function Frame:GetScript(name) return self.scripts[name] end
function Frame:SetSize(w, h) self.w, self.h = w, h end
function Frame:SetWidth(w) self.w = w end
function Frame:SetHeight(h) self.h = h end
function Frame:GetWidth() return self.w or 0 end
function Frame:GetHeight() return self.h or 0 end
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:SetFrameLevel(l) self.level = l end
function Frame:GetParent() return self.parent end
local function NewObject(kind, parent)
    local o = setmetatable({ kind = kind, parent = parent, scripts = {}, shown = kind ~= "Frame" and kind ~= "Button" }, Frame)
    frames[#frames + 1] = o
    return o
end
function Frame:CreateTexture() return NewObject("Texture", self) end
function Frame:CreateMaskTexture() return NewObject("MaskTexture", self) end
function Frame:CreateFontString() return NewObject("FontString", self) end
function CreateFrame(kind, _, parent) local f = NewObject(kind, parent); f.shown = true; return f end
UIParent = NewObject("Frame")
UISpecialFrames = {}
tinsert = table.insert
function BreakUpLargeNumbers(n) return tostring(n) end
function InCombatLockdown() return false end
RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 }, MAGE = { r = 0.41, g = 0.8, b = 0.94 } }
local tickers = {}
C_Timer = { NewTicker = function(sec, fn)
    local t = { fn = fn }
    function t:Cancel() self.cancelled = true end
    tickers[#tickers + 1] = t
    return t
end }
local tipLines = {}
GameTooltip = {
    SetOwner = noop, Show = noop, Hide = noop,
    AddLine = function(_, text) tipLines[#tipLines + 1] = text end,
    AddDoubleLine = function(_, text) tipLines[#tipLines + 1] = text end,
}
local mapOpened, waypoints, groupsShown = {}, 0, {}
C_Map = C_Map or {}
C_Map.OpenWorldMap = function(id) mapOpened[#mapOpened + 1] = id end
-- Called from an addon, the global one taints the map until a /reload.
function OpenWorldMap() error("the global OpenWorldMap taints the world map") end
Overlord.MapMarkers = { SetUserWaypointForOutpostSite = function() waypoints = waypoints + 1 end }
Overlord.GroupFinder = { IsValidTarget = function() return true end }
Overlord.GroupFinderUI = {
    form = {},
    Show = function() groupsShown[#groupsShown + 1] = "show" end,
    SetFormTarget = function(_, kindArg, target) groupsShown[#groupsShown + 1] = kindArg .. ":" .. tostring(target) end,
}
-- The window is drawn with the ranking's own pieces: the real ones.
GameTooltip_Hide = noop
function Frame:GetStringWidth() return 10 end
function Frame:GetFont() return "font", 12, "" end
function CreateColor(r, g, b, a) return { r, g, b, a } end
do
    local board = Overlord.Leaderboard
    Overlord.Leaderboard = { CAPTURE_RANK_LIMIT = 500 }
    assert(loadfile("SideLocales.lua"))()
    assert(loadfile("UIShared.lua"))()
    assert(loadfile("LeaderboardUI.lua"))()
    Overlord.Leaderboard = board
end
-- A paint error is raised, never swallowed.
function geterrorhandler() return function(e) error(e, 0) end end

-- Every global the window reads must be a known one (a typo reads as a global and fails silently).
local known = {
    Overlord = true, OverlordDB = true, OverlordCharDB = true, CreateFrame = true, UIParent = true,
    UISpecialFrames = true, tinsert = true, BreakUpLargeNumbers = true, InCombatLockdown = true,
    RAID_CLASS_COLORS = true, C_Timer = true, GameTooltip = true, GetTime = true,
    date = true, time = true, GetLocale = true, IsInInstance = true, IsInGuild = true, GetGuildInfo = true,
    C_Texture = true, Fancy24Font = true, C_Map = true, UiMapPoint = true, C_SuperTrack = true,
    FACTION_ALLIANCE = true, FACTION_HORDE = true, geterrorhandler = true, CreateColor = true,
    GetGameTime = true, GameFontNormal = true, CLASS_ICON_TCOORDS = true,
    math = true, string = true, table = true, pairs = true, ipairs = true, type = true, tostring = true,
    tonumber = true, pcall = true, next = true, select = true, unpack = true, error = true,
}
local unknown = {}
setmetatable(_G, { __index = function(_, name)
    if not known[name] then unknown[#unknown + 1] = tostring(name) end
    return nil
end })

-- City leaders slain (CityBosses.lua): a tab of their own.
do
    local LIST = {}
    local keys = { "BOLVAR", "MAGNI", "MEKKATORQUE", "TYRANDE", "THRALL", "VOLJIN", "CAIRNE", "SYLVANAS" }
    for i = 1, 8 do LIST[i] = { id = i, key = keys[i], side = i <= 4 and "Alliance" or "Horde", maps = { 1452 + i }, main = true } end
    local thrall = { { names = { "Iron Vanguard" }, faction = "Alliance", ts = time() - 100 }, { names = { "Blood Oath", "Lone Wolf" }, faction = "Alliance", ts = time() - 900 } }
    local ranking, falls = {}, { { boss = 5, names = { "Iron Vanguard", "Lone Wolf" }, faction = "Alliance", ts = time() - 7200 } }
    for i = 1, 20 do ranking[i] = { place = i == 2 and 1 or i, guild = i == 1 and "Iron Vanguard" or "Guild " .. i, faction = i % 2 == 1 and "Alliance" or "Horde", kills = 21 - i } end
    Overlord.CityBosses = { LIST = LIST, byId = LIST, HEADS = { THRALL = "Thrall's head" }, Name = function(_, id) return "Leader " .. id end,
        CityName = function(_, map) return "City " .. map end, LeaderName = function(_, map) return "Leader of " .. map end,
        ByText = function(_, kill) return kill.names[2] and #kill.names .. " guilds" or kill.names[1] end,
        AddKills = function(_, tip, kills) for _, k in ipairs(kills) do tip:AddLine(table.concat(k.names, " + ")) end end,
        Fold = function() return { byBoss = { [5] = thrall }, ranking = ranking, list = falls } end }
    Overlord.SideBoards = { ServerNow = function() return time() end, Opened = noop }
end
-- The table of the War Room (WarTable.lua): Arathi open, Hillsbrad held by the Horde.
local siege
do
    assert(loadfile("WarTable.lua"))()
    local C = Overlord.Campaign
    C.CONTINENTS = { "EK", "K" }
    function C:Week() return 0, 2 end
    function C:Key() return siege and "s" or "a" end
    function C:State(c) return c == "EK" and (siege or { front = "arathi" }) or nil end
    local road = { Horde = 1458, Alliance = 1455, fronts = { "hillsbrad", "arathi" } }
    function C:Roads(c) return c == "EK" and { road } or nil end
    function C.IsOpen(state, id) return state ~= nil and id ~= nil and (state.front == id or state.other == id) end
    function C:GateOf() return "arathi" end
    function C:Holder(id) return id == "hillsbrad" and "Horde" or nil end
    function C:FallenCity() return nil end
    Overlord.CampaignUI = { HEAD_ART = {}, Clock = function(sec) return sec .. " s" end, FallenText = function() return "fallen" end }
    Overlord.ServerNow = function() return time() end
    Overlord.Fronts.GetFeaturedFrontArtPath = function() return "art" end
    Overlord.MapMarkers.CampaignRect = function() return 0.4, 0.5, 0.4, 0.5 end
    Overlord.MapMarkers.CampaignShape = function(_, id) return id == "hillsbrad" and { file = 1, pctX = 1, pctY = 0.66, left = 0.4, top = 0.3, w = 0.1, h = 0.1 } or nil end
    C_Map.GetMapArtLayers = function() return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } } end
    C_Map.GetMapArtLayerTextures = function() local t = {} for i = 1, 12 do t[i] = i end return t end
end
function Frame:SetVertexColor(r, g, b) self.rgb = { r, g, b } end
WR._loadAt = now - WR.QUIET_SEC - 1
assaultFrom = time() + 3600
WR:Show("warroom")
local f = WR.frame
assert(f and f.shown and #tickers == 1, "the window opens with its 2 s ticker")
local built = #frames
local function rowsShown(list)
    local n = 0
    for _, r in ipairs(list) do if (r.frame or r).shown then n = n + 1 end end
    return n
end
local pane = f.warPane
assert(rowsShown(pane.threats.rows) == 2 and not pane.threats.empty.shown, "two threats painted")
assert(pane.threats.rows[1].cells[2].text == "90%  0:10", "the besieged outpost at 90 %: " .. tostring(pane.threats.rows[1].cells[2].text))
local east = pane.sheets[2]
local vic = { east.pins.arathi, east.pins.hillsbrad }
assert(east.o.c == "EK" and vic[1].shown and vic[2].shown and not east.pins.elwynn.shown and not pane.sheets[1].pins.tanaris.shown,
    "a place per front of the week")
assert(vic[1].art.shown and vic[1].title.text == "Arathi" and vic[1].count.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") == "3 - 1"
    and vic[1].wins.text:find("1", 1, true) and not vic[1].banner.shown, "the open front in full light")
assert(vic[2].banner.shown and not vic[2].art.shown and vic[2].name.text == "Hillsbrad" and east.tints.hillsbrad[1].shown
    and east.tints.hillsbrad[1].rgb[1] > east.tints.hillsbrad[1].rgb[3], "a held front: its banner, its land in red")
assert(east.pins[1455].shown and east.pins[1458].name.text == "City 1458" and east.pins[1453].shown, "the cities of the continent")
assert(#east.dots > 0 and east.dots[1][1].shown, "the road is drawn")
assert(pane.marks[1].shown and pane.marks[1].pct.text == "90%" and not pane.marks[2].shown, "the besieged outpost on the table")
pane.marks[1].scripts.OnEnter(pane.marks[1])
east.pins[1455].scripts.OnEnter(east.pins[1455])
tipLines = {}
vic[1].scripts.OnEnter(vic[1])
assert(table.concat(tipLines, "\n"):find(date("%H:%M", assaultFrom), 1, true), "the assault hour: " .. table.concat(tipLines, " / "))
pane.threats.rows[1].scripts.OnEnter(pane.threats.rows[1])
assert(pane.pointer.shown, "a line pointed at lights its place")
pane.threats.rows[1].scripts.OnLeave(pane.threats.rows[1])
assert(not pane.pointer.shown, "the light stays after the pointer left")
do
    -- A row of the recent activity: a front as here, "#mapID" its map, said when combat forbids it.
    local opened, said, asked = {}, 0, {}
    local realMap, realFront, realSay, realCombat = C_Map.OpenWorldMap, WR.ActivateNowRow, Overlord.PrintNotification, rawget(_G, "InCombatLockdown")
    C_Map.OpenWorldMap = function(id) opened[#opened + 1] = id end
    InCombatLockdown = function() return said == 1 end
    WR.ActivateNowRow = function(_, d, button) asked[#asked + 1] = d.kind .. d.frontId .. tostring(button) end
    Overlord.PrintNotification = function() said = said + 1 end
    WR:OpenActivity("arathi", "RightButton")
    WR:OpenActivity("#1434", "LeftButton")
    WR:OpenActivity("#1434", "RightButton")
    WR:OpenActivity(nil, "LeftButton")
    assert(asked[1] == "frontarathiRightButton" and #asked == 1 and #opened == 1 and opened[1] == 1434 and said == 0)
    said = 1
    WR:OpenActivity("#1434", "LeftButton")
    assert(#opened == 1 and said == 2, "the map asked for in combat")
    C_Map.OpenWorldMap, WR.ActivateNowRow, Overlord.PrintNotification, InCombatLockdown = realMap, realFront, realSay, realCombat
end
assert(#tipLines > 4, "tooltips filled")
pane.threats.rows[1].scripts.OnClick(pane.threats.rows[1], "LeftButton")
assert(waypoints == 1, "a click on a site sets its waypoint")
pane.threats.rows[2].scripts.OnClick(pane.threats.rows[2], "RightButton")
assert(groupsShown[1] == "show" and groupsShown[2] == "z:mine", "a right-click opens PvP Groups on that point")
vic[2].scripts.OnClick(vic[2], "LeftButton")
assert(mapOpened[#mapOpened] == 1424, "a click on a front shows it on the map")
for _, t in ipairs(tickers) do t.fn() end
assert(#frames == built, "a refresh makes no frame")
do
    -- A beat that brings nothing new writes nothing on the table: no text, no place.
    local writes, text, point = 0, Frame.SetText, rawget(Frame, "SetPoint")
    local function OnTable(o)
        while o do
            if o == pane.threats.panel or o == pane.chances.panel then return false end
            if o == pane then return true end
            o = o.parent
        end
        return false
    end
    function Frame:SetText(t) if OnTable(self) then writes = writes + 1 end text(self, t) end
    function Frame:SetPoint() if OnTable(self) then writes = writes + 1 end end
    pane.threats.empty.parent, pane.chances.empty.parent = nil, nil
    WR:RefreshUI()
    assert(writes == 0, "a beat with nothing new wrote " .. writes .. " times on the table")
    Frame.SetText, Frame.SetPoint = text, point
end
-- A siege: the city takes the light, its clock moves every second.
siege = { city = 1455, side = "Alliance", from = time(), to = time() + 2100 }
WR:RefreshUI()
do
    local city = east.pins[1455]
    assert(city.halo.shown and city.count.text == "2100 s" and city.swords.shown and not vic[1].art.shown, "the besieged city")
    assert(city.state.text == "Protect Leader of 1455!", "the word to its defenders: " .. tostring(city.state.text))
    now = now + 1
    tickers[#tickers].fn()
    assert(city.count.text == "2099 s", "the clock of the siege: " .. city.count.text)
    now = now - 1
end
-- Its leader on his banner: in orange, with the same clock.
WR:SelectTab("leaders")
do
    local stand, other = f.bossPane.leaders.Alliance[3], f.bossPane.leaders.Alliance[1]
    assert(stand.cells[3].text:find("2100 s", 1, true) and not other.to, "the besieged leader: " .. tostring(stand.cells[3].text))
    now = now + 1
    tickers[#tickers].fn()
    assert(stand.cells[3].text:find("2099 s", 1, true), "the clock of his siege: " .. stand.cells[3].text)
    now = now - 1
end
WR:SelectTab("warroom")
siege = nil
WR:RefreshUI()
assert(vic[1].art.shown and not east.pins[1455].halo.shown, "the siege is over")
built = #frames -- (a longer road made its dots: kept for good)
WR:RefreshUI()
assert(#frames == built, "the road makes its dots again")
-- City leaders: the eight cells, every guild reached with the wheel, the last to fall.
f.tabBosses = f.tabBosses or error("no City leaders tab")
WR:SelectTab("leaders")
do
    local bp = f.bossPane
    assert(bp.shown and not pane.shown, "one tab at a time")
    assert(f.tabGuild == nil and f.guildPane == nil, "2.9.2: no My Guild tab in the War Room (the guild window has it)")
    local slain, safe = bp.leaders.Horde[1], bp.leaders.Alliance[1]
    assert(slain.cells[1].text == "Leader 5 (2)" and slain.cells[3].text == "Iron Vanguard" and slain.cells[4].text == "0h01"
        and safe.cells[1].text == "Leader 1" and safe.cells[3].text == Overlord.L.CITYBOSS_STANDING and safe.cells[4].text == "",
        "a leader's banner is wrong")
    local rank = bp.ranking
    assert(rowsShown(rank.rows) == 12 and rank.rows[1].cells[1].text == 1 and rank.rows[2].cells[1].text == 1 and rank.rows[3].cells[1].text == 3 and rank.rows[1].cells[2].text == "Iron Vanguard"
        and rank.rows[1].cells[3].text == 20 and not rank.empty.shown, "the guilds that slew leaders are not ranked")
    assert(rank.rows[1].glow.shown and not rank.rows[5].glow.shown, "our guild is not marked")
    assert(rank.down.shown and not rank.up.shown, "nothing says that the list goes on")
    for _ = 1, 6 do rank.panel.scripts.OnMouseWheel(rank.panel, -1) end
    assert(rank.up.shown and not rank.down.shown, "the end of the list is not told")
    assert(rank.rows[12].cells[2].text == "Guild 20" and rank.rows[12].cells[1].text == 20 and rowsShown(rank.rows) == 12,
        "the wheel does not reach the last guild")
    assert(not rank.rows[1].glow.shown, "a reused row keeps our guild's mark")
    for _ = 1, 9 do rank.panel.scripts.OnMouseWheel(rank.panel, 1) end
    assert(rank.rows[1].cells[2].text == "Iron Vanguard", "the wheel does not come back to the top")
    local falls = bp.falls
    assert(rowsShown(falls.rows) == 1 and falls.rows[1].cells[1].text == "2h00" and falls.rows[1].cells[2].text == "Leader 5"
        and falls.rows[1].cells[3].text == "2 guilds", "the last to fall are wrong")
    tipLines = {}
    slain.scripts.OnEnter(slain)
    assert(table.concat(tipLines, "|"):find("Iron Vanguard|Blood Oath + Lone Wolf", 1, true), "the guilds of a leader: " .. table.concat(tipLines, "|"))
    tipLines = {}
    falls.rows[1].scripts.OnEnter(falls.rows[1])
    assert(table.concat(tipLines, "|"):find("Iron Vanguard + Lone Wolf", 1, true), "the guilds of a kill: " .. table.concat(tipLines, "|"))
    safe.scripts.OnEnter(safe)
    bp.ranking.title.scripts.OnEnter(bp.ranking.title)
    for _, t in ipairs(tickers) do t.fn() end
    assert(#frames == built, "the leaders tab makes frames as it is painted")
end
WR:SelectTab("warroom")
assert(pane.shown and not f.bossPane.shown, "back to the War Room")

-- Watch menu: a click on a row watches or unwatches the site, the counter follows.
f.watchMenu.shown = false
WR:ToggleWatchMenu()
assert(f.watchMenu.shown and #f.watchMenu.rows == 4, "the watch menu lists every site")
local silverRow
for _, r in ipairs(f.watchMenu.rows) do if r.siteKey == "silverpine" then silverRow = r end end
assert(silverRow.holderFS.text == "Iron Vanguard", "the shown tenant of the besieged outpost")
silverRow.scripts.OnClick(silverRow)
assert(WR:IsSiteWatched("silverpine") and f.watchBadge.text:find("3", 1, true), "watched from the menu")

WR:SelectTab("leaders")
assert(not f.watchMenu.shown, "a tab change closes the menu")
-- The guild's week: built and painted here, shown in the guild window (GuildHallUI.lua).
local gp = WR:BuildGuildWeekPane(f, 114, 1008)
gp.shown = true
WR:PaintGuildWeek(gp)
assert(gp.titleFS.text == "Iron Vanguard" and gp.lines[2].text:find("Premi", 1, true), "first in the rating")
assert(gp.lines[3].text:find("Low Guild", 1, true), "the guild below and what it needs")
assert(rowsShown(gp.members.rows) == 2 and rowsShown(gp.versus.rows) == 2 and not gp.versus.empty.shown,
    "members and rivals: " .. rowsShown(gp.members.rows) .. " " .. rowsShown(gp.versus.rows))
assert(gp.members.rows[1].cells[2].text == "Troma Hero" and gp.members.rows[1].cells[4].text == "56%", "the first member")
assert(rowsShown(gp.holdings.rows) == 3 and rowsShown(gp.hours.rows) == 1, "holdings, and the only busy hour")
local busy = gp.hours.rows[1]
assert(busy.cells[1].text == "21:00 - 22:00" and busy.cells[2].text == 6 and busy.cells[3].text == 2, "busy hours: 21:00 only")
busy.scripts.OnEnter(busy)
assert(tipLines[#tipLines]:find("21", 1, true), "the hour's tooltip")
-- No guild: a plain line, nothing stale.
local savedGuild = Overlord.Outpost.GetLocalPlayerGuild
Overlord.Outpost.GetLocalPlayerGuild = function() return "" end
IsInGuild = function() return false end
WR:PaintGuildWeek(gp)
assert(gp.lines[1].text == WR.T("WR_NO_GUILD") and rowsShown(gp.members.rows) == 0 and rowsShown(gp.versus.rows) == 0,
    "no guild: no stale rows")
Overlord.Outpost.GetLocalPlayerGuild = savedGuild
WR:Hide()
assert(not f.shown and tickers[1].cancelled, "closing stops the ticker")
setmetatable(_G, nil)
assert(#unknown == 0, "the window read unknown globals: " .. table.concat(unknown, ", "))

print("War Room (threats, openings, victories), My Guild (objective, guild against guild, hours), watch menu and Personal Feats OK")
