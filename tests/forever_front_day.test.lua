-- 2.12.0: one front per day. The calendar (same front for everybody, no message), what is dated on
-- a closed day, the turn, the captures heard late, the save of 2.11.0. Real Fronts, Zones, Core and
-- Sync code, on the real calendar (this test runs without front_day_prelude.lua).
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
setmetatable(Overlord.L, { __index = function(_, key) return tostring(key) end })
Overlord.PlayerFaction = "Alliance"
UnitIsDead = UnitIsDead or function() return false end
UnitIsDeadOrGhost = UnitIsDeadOrGhost or function() return false end
UnitIsGhost = UnitIsGhost or function() return false end
local DAY, WEEK, WEEK_ZERO = 86400, 604800, 1578384000
local EU, US, ASIA = 20 * 3600, 7 * 3600, 39 * 3600 -- after Tuesday 08:00 UTC
local START = WEEK_ZERO + 364 * WEEK + EU -- Wednesday 2026-12-30 04:00 UTC
local start, guessed, wall, clock = START, false, START + 3600, 1000
Overlord.GetCurrentCampaignStartTs = function() return start end
Overlord.IsCampaignWeekGuessed = function() return guessed end
Overlord.ServerNow = function() return wall end
function GetTime() return clock end
function time() return wall end
function GetServerTime() return wall end
assert(loadfile("Fronts.lua"))()
assert(loadfile("Zones.lua"))()
assert(loadfile("ZoneCaptureLease.lua"))()
assert(loadfile("Outpost.lua"))()
local fronts, zones, sync = Overlord.Fronts, Overlord.Zones, Overlord.Sync
assert(fronts.ONE_FRONT_PER_DAY == true, "the trial is off: this test is about the trial")
-- (Forward only in the real clock: the test moves it by hand and the day is read again.)
local function at(ts) wall, clock = ts, clock + 60 end
local function dayOf(ts, weekStart) start = weekStart; at(0); fronts:GetDayFrontId(); at(ts); return fronts:GetDayFrontId() end

-- 1. The calendar. Two golden weeks (Europe): a change here moves every player's front.
do
    local GOLDEN = { "redridge", "arathi", "hillsbrad", "ashenvale", "loch_modan", "elwynn", "riverglades",
        "tanaris", "redridge", "durotar", "arathi", "ashenvale", "loch_modan", "hillsbrad" }
    for n, id in ipairs(GOLDEN) do
        local week = START + math.floor((n - 1) / 7) * WEEK
        local got = dayOf(START + (n - 1) * DAY + 5, week)
        assert(got == id, "day " .. n .. ": " .. tostring(got) .. " instead of " .. id
            .. " (the calendar moved: raise DAY_TOKEN)")
    end
    local last, ids = {}, 0
    for id in pairs(fronts.Registry) do ids = ids + 1; last[id] = false end
    assert(ids == 9)
    for n = 0, 2000 do
        local week = START + math.floor(n / 7) * WEEK
        local id = dayOf(START + n * DAY + 100, week)
        assert(last[id] ~= nil, "a front of the calendar is not in the registry")
        if last[id] then
            assert(n - last[id] >= 7 and n - last[id] <= 11, id .. " came back after " .. (n - last[id]) .. " days")
        end
        last[id] = n
        if n >= 11 then for other, seen in pairs(last) do assert(seen and n - seen <= 11, other .. " was forgotten") end end
        -- The other regions open the same front on the same day of their own week.
        for _, offset in ipairs({ US, ASIA }) do
            local shifted = week - EU + offset
            assert(dayOf(shifted + (n % 7) * DAY + 100, shifted) == id, "a region opens another front")
        end
    end
end

-- 2. The turn, to the second; a clock put back; a week not known yet.
do
    local _, ends
    assert(dayOf(START + DAY - 1, START) == "redridge" and not fronts:IsFrontClosed("redridge"))
    _, ends = fronts:GetDayTurn()
    assert(ends == START + DAY, "the day does not say its end")
    assert(dayOf(START + DAY, START) == "arathi" and fronts:IsFrontClosed("redridge") and not fronts:IsFrontClosed("arathi"))
    assert(dayOf(START + 10, START) == "redridge", "a clock put back kept tomorrow's front")
    guessed = true
    at(START + 3 * DAY)
    assert(fronts:GetDayFrontId() == nil and fronts:GetDayTurn() == nil and fronts:IsFrontClosed("ashenvale"),
        "a front was opened on a guessed week")
    assert(fronts:IsFactDateOpen("ashenvale", wall) == nil, "a fact was judged on a guessed week")
    guessed = false
    at(wall + 6)
    assert(fronts:GetDayFrontId() == "ashenvale", "the week known a moment later opened nothing")
    fronts.ONE_FRONT_PER_DAY = false
    assert(fronts:GetDayFrontId() == nil and not fronts:IsFrontClosed("elwynn") and fronts:IsFactDateOpen("elwynn", 5)
        and fronts:GetClosedTag("elwynn") == "", "the trial switched off still closes fronts")
    fronts.ONE_FRONT_PER_DAY = true
    assert(fronts:GetClosedTag("elwynn"):find("FRONT_CLOSED_TAG", 1, true) and fronts:GetClosedTag("ashenvale") == "")
end

-- 3. A fact is judged by its own date: first and last second of the day, one second past (the
-- capital of a victory at the last second), two seconds past, another week.
do
    at(START + 2 * DAY + 100)
    local function open(ts) return fronts:IsFactDateOpen("arathi", ts) end
    assert(open(START + DAY) and open(START + 2 * DAY - 1) and open(START + 2 * DAY) and not open(START + 2 * DAY + 1))
    assert(not open(START + DAY - 1) and not open(START + DAY - WEEK) and not open(0) and not open(nil))
    assert(not fronts:IsRemoteFactOpen("arathi", START + DAY + 5, wall), "a date brought to our own clock was believed")
    -- A capital in its own hands since the week start, on any front; the same one in enemy hands is not.
    for _, front in pairs(fronts.Registry) do
        assert(fronts:IsEntryOpen(front.hordeCapitalId, "Horde", START), "a capital at home was refused: " .. front.id)
        local taken = fronts:IsEntryOpen(front.hordeCapitalId, "Alliance", START)
        assert(taken == (front.id == "redridge"), "a capital taken on a closed day: " .. front.id)
        assert(fronts:IsEntryOpen(front.hordeCapitalId, nil, 0), "a free point was refused")
    end
end

-- 4. On the network. The front of day 2 (arathi) is open; elwynn is closed.
OverlordDB.zones, OverlordDB.frontVictories, OverlordDB.frontTruceResetEpoch = {}, {}, {}
at(START + DAY + 7200)
fronts:Activate("arathi")
zones:ApplyFactionConfig("Alliance")
Overlord:RestoreZoneState()
local told = {}
Overlord.PrintNotification = function(_, text) told[#told + 1] = text end
Overlord.SaveState = function() end
C_Timer.After = function() end
C_Timer.NewTimer = function() return { Cancel = function() end } end
for _, front in pairs(fronts.Registry) do
    for _, zone in ipairs(front.zones) do zone.name, zone._loginSyncUnconfirmed = zone.name or zone.id, nil end
end
if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived(true) end
local function zoneOf(id) return (select(1, fronts:GetZone(id))) end
local function plain(front)
    for _, zone in ipairs(front.zones) do
        if zone.id ~= front.allianceCapitalId and zone.id ~= front.hordeCapitalId then return zone end
    end
end
local function hearC(id, owner, ts, who, guild)
    clock = clock + 5
    sync:OnReceiveCapture(sync:WithFrontMark(id, table.concat({ id, who .. "|WARRIOR", owner, ts,
        "w" .. ts, "Player-1-0000ABCD", 120, guild }, ":")), who)
end
local lb = Overlord.Leaderboard
local allPoints = {}
for _, id in ipairs(fronts.Order) do for _, zone in ipairs(fronts:GetFront(id).zones) do allPoints[#allPoints + 1] = zone end end
-- (Who is credited: the fixture has no presence to vouch for a name.)
local credited = {}
sync.CanCreditDirectCapture = function() return true end
lb.AddPlayerCapture = function(_, name) credited[name] = true end
do
    local open, closed = plain(fronts:GetFront("arathi")), plain(fronts:GetFront("elwynn"))
    hearC(open.id, "Horde", wall - 60, "Open Taker", "Open Guild")
    assert(open.owner == "Horde" and credited["Open Taker"], "a capture of the day was refused")
    hearC(closed.id, "Horde", wall - 60, "Closed Taker", "Closed Guild")
    assert(closed.owner == nil and not credited["Closed Taker"], "a capture on a closed front was taken")
    -- The date of another day, brought to our clock by the reader or not.
    -- (On a point nobody holds: an older date is refused on any other whatever the day.)
    local free
    for _, zone in ipairs(fronts:GetFront("arathi").zones) do
        if zone.id ~= open.id and zone.id ~= fronts:GetFront("arathi").allianceCapitalId and zone.id ~= fronts:GetFront("arathi").hordeCapitalId then free = zone end
    end
    free.owner, free.status, free.capturedTime, free.updatedAt = nil, "locked", nil, 0
    hearC(free.id, "Alliance", START + 100, "Old Taker")
    assert(free.owner == nil and not credited["Old Taker"], "a capture of another day was taken")
    -- An assault on a capital fails on day 2: it goes home under the date of the week's start, and that
    -- end is no capture of another day.
    local capital = fronts:GetFront("arathi").allianceCapitalId
    assert(sync:DayRefusesFact(capital, START, START) and not sync:DayRefusesFact(capital, START, START, "Alliance")
        and sync:DayRefusesFact(capital, START, START, "Horde"), "a capital given back is refused, or taken by the enemy")
    -- A victory of a closed day, one without its front's mark (2.11.0): refused.
    assert(fronts.DAY_TOKEN == 1, "the rules of the days changed: is the version cut still right?")
    assert(sync:TakeVictoryFront("arathi") == nil, "a victory of 2.11.0 is taken")
    assert(sync:DayRefusesVictory("elwynn", wall, wall) and not sync:DayRefusesVictory("arathi", wall, wall), "the day of a victory is not checked")
    -- A start on a closed front leaves no timer.
    sync:OnReceiveZoneState(sync:WithFrontMark(closed.id, closed.id .. ":in_progress:0:0:H:" .. wall .. ":0:120:Closed Taker::w9"), "Closed Taker")
    assert(closed.status ~= "in_progress", "an assault on a closed front was shown")
end

-- 5. Who took it: the guild of the capture, its chat line, its place in the maps and its end.
do
    local open = plain(fronts:GetFront("arathi"))
    local guild, name = zones:GetPointHolder(open)
    assert(guild == "Open Guild" and name == "Open Taker", "the capturer's guild is not kept")
    local pages = sync:BuildZoneAllSnapshotPages(allPoints, "G")
    local wire = table.concat(pages, "\n")
    assert(wire:find(open.id .. ":H::" .. (wall - 60) .. ":Open Guild:Open Taker", 1, true), "the map does not say who took it: " .. wire)
    for _, page in ipairs(pages) do assert(#page <= 250, "a map page is " .. #page .. " bytes") end
    -- A newcomer hears it from the map alone.
    local saved = OverlordDB.pointHolders
    OverlordDB.pointHolders = {}
    for _, zone in ipairs(fronts:GetFront("arathi").zones) do
        if zone.id == open.id then zone.owner, zone.status, zone.capturedTime, zone.updatedAt = nil, "locked", nil, 0 end
    end
    for _, page in ipairs(pages) do sync:OnReceiveZoneAll(page, "Map Giver") end
    assert(open.owner == "Horde" and open.capturedTime == wall - 60, "the map was not taken")
    guild, name = zones:GetPointHolder(open)
    assert(guild == "Open Guild" and name == "Open Taker", "the map lost who took the point")
    -- The point changes hands without a name: the former one says nothing any more.
    open.owner, open.capturedTime = "Alliance", wall
    assert(zones:GetPointHolder(open) == nil, "the former holder stayed on the point")
    open.owner, open.capturedTime = "Horde", wall - 60
    -- A forged guild is no text of ours.
    zones:SetPointHolder(open.id, "Horde", wall, "|cffff0000Bad|r", "Bad:Name", true)
    local row = OverlordDB.pointHolders[open.id]
    assert(not tostring(row.guild):find("|", 1, true) and not tostring(row.name):find(":", 1, true), "a forged holder was stored")
    -- Two captures under one date (a victory restamps the front): the name of one never goes with
    -- the guild of the other; what is only missing is filled in.
    OverlordDB.pointHolders = {}
    zones:SetPointHolder(open.id, "Horde", wall, nil, "First Taker")
    zones:SetPointHolder(open.id, "Horde", wall, "Guild Of Second", "Second Taker")
    row = OverlordDB.pointHolders[open.id]
    assert(row.name == "First Taker" and row.guild == nil, "one player's name under another one's guild: " .. tostring(row.guild))
    zones:SetPointHolder(open.id, "Horde", wall, "Guild Of First", "First Taker")
    assert(row.guild == "Guild Of First", "the missing guild is not filled in")
    OverlordDB.pointHolders = saved
end

-- 6. A map holding a point of a closed day: that point alone is left out.
do
    local open, closed = plain(fronts:GetFront("arathi")), plain(fronts:GetFront("elwynn"))
    local all = {}
    for _, id in ipairs(fronts.Order) do for _, zone in ipairs(fronts:GetFront(id).zones) do all[#all + 1] = zone end end
    closed.owner, closed.status, closed.capturedTime, closed.updatedAt = "Horde", "captured", wall - 30, wall - 30
    local pages = sync:BuildZoneAllSnapshotPages(all, "G")
    assert(not table.concat(pages):find(closed.id .. ":H:", 1, true), "a capture of a closed day is served")
    -- The same map written by a peer that does not clean it.
    local real = fronts.IsEntryOpen
    fronts.IsEntryOpen = function() return true end
    pages = sync:BuildZoneAllSnapshotPages(all, "G")
    fronts.IsEntryOpen = real
    assert(table.concat(pages):find(closed.id .. ":H:", 1, true), "fixture: the peer's map lacks the closed point")
    closed.owner, closed.status, closed.capturedTime, closed.updatedAt = nil, "locked", nil, 0
    open.owner, open.status, open.capturedTime, open.updatedAt = nil, "locked", nil, 0
    for _, page in ipairs(pages) do sync:OnReceiveZoneAll(page, "Dirty Map") end
    assert(open.owner == "Horde", "one point of a closed day cost the whole map")
    assert(closed.owner == nil, "a point of a closed day was taken from a map")
end

-- 7. Heard late: the last capture of the day, a minute or two days after its front closed, gives
-- the same map as the one of the client that was there, with no announcement.
do
    local front = fronts:GetFront("arathi")
    local points = {}
    for _, zone in ipairs(front.zones) do
        if zone.id ~= front.allianceCapitalId and zone.id ~= front.hordeCapitalId then points[#points + 1] = zone end
    end
    local target, last = points[2], START + 2 * DAY - 1
    for _, delay in ipairs({ 1, 60, 2 * DAY }) do
        target.owner, target.status, target.capturedTime, target.updatedAt = nil, "locked", nil, 0
        at(last + delay)
        told = {}
        hearC(target.id, "Horde", last, "Late Teller" .. string.rep("x", delay % 7), "Late Guild")
        assert(target.owner == "Horde" and target.capturedTime == last,
            "the last capture of the day, heard " .. delay .. " s later, was lost")
        assert(#told == 0, "a capture of a closed front was announced: " .. tostring(told[1]))
    end
    -- And one second too late is another day.
    target.owner, target.status, target.capturedTime, target.updatedAt = nil, "locked", nil, 0
    hearC(target.id, "Horde", START + 2 * DAY + 1, "Too Late")
    assert(target.owner == nil, "a capture after the turn was taken")
end

-- 8. The save of 2.11.0, in the middle of a week: every front starts clean, once.
do
    at(START + DAY + 7200)
    local arathi, elwynn = plain(fronts:GetFront("arathi")), plain(fronts:GetFront("elwynn"))
    local function row(ts, layout) return { owner = "Horde", status = "captured", capturedTime = ts, updatedAt = ts, layout = layout } end
    -- (A login: the points hold nothing yet.)
    local function login()
        for _, zone in ipairs(allPoints) do zone.owner, zone.previousOwner, zone.status, zone.capturedTime, zone.updatedAt = nil, nil, "locked", nil, 0 end
        Overlord:RestoreZoneState()
    end
    OverlordDB.frontLayouts = { arathi = 2, tanaris = 2 }
    OverlordDB.zones = { [arathi.id] = row(wall - 500, 2), [elwynn.id] = row(wall - 500) }
    OverlordDB.frontVictories = { elwynn = { timestamp = wall - 500, faction = "Horde" } }
    login()
    assert(arathi.owner ~= "Horde" and elwynn.owner ~= "Horde" and next(OverlordDB.frontVictories) == nil,
        "the week of 2.11.0 came into the trial")
    -- What is captured since stays at the next login, except what a closed day dates.
    local rev = fronts:GetFront("arathi").layoutRev
    OverlordDB.zones[arathi.id] = row(wall - 100, rev)
    OverlordDB.zones[elwynn.id] = row(wall - 100, fronts:GetFront("elwynn").layoutRev)
    OverlordDB.frontVictories = { arathi = { timestamp = wall - 90, faction = "Horde" }, elwynn = { timestamp = wall - 90, faction = "Horde" } }
    login()
    assert(arathi.owner == "Horde" and OverlordDB.frontVictories.arathi, "today's capture was lost at the second login")
    assert(elwynn.owner ~= "Horde" and OverlordDB.frontVictories.elwynn == nil, "a capture of a closed day came back from the save")
end

-- 9. The turn under the player: a hold is given up, nothing is captured, nothing is asked, one line.
do
    local asked = 0
    sync.SendSyncRequest = function() asked = asked + 1 return true end
    Overlord._deferredModuleInitDone = true
    Overlord.CheckWeeklyReset = function() end
    local inside = "arathi"
    Overlord.CheckActiveFrontZone = function(self) self.InActiveFront = not fronts:IsFrontClosed(inside) end
    at(START + 2 * DAY - 30)
    Overlord:CheckDayTurn() -- (the session learns its day)
    Overlord:CheckActiveFrontZone()
    assert(Overlord.InActiveFront, "fixture: not on the front of the day")
    told = {}
    at(START + 2 * DAY)
    Overlord:CheckDayTurn()
    assert(not Overlord.InActiveFront and #told == 1 and told[1]:find("DAY_FRONT_CLOSED", 1, true), "the turn was not said once: " .. #told)
    assert(asked == 0 and Overlord:IsDayTurnQuiet(), "the turn asked the network")
    Overlord:CheckDayTurn()
    assert(#told == 1, "the turn was said twice")
    -- A player elsewhere hears nothing.
    at(START + 3 * DAY)
    Overlord:CheckDayTurn()
    assert(#told == 1, "a player outside the front was told")
    -- The turn learned hours late (out of an instance): nothing is held back.
    clock = clock + 100
    at(START + 4 * DAY + 5000)
    Overlord:CheckDayTurn()
    assert(not Overlord:IsDayTurnQuiet(), "a turn learned late holds the map requests back")
    at(START + 3 * DAY + 60)
    fronts:GetDayFrontId()
    -- The gate of every start: closed today.
    assert(Overlord:CanStartLocalCapture(plain(fronts:GetFront("arathi")), true) == false and #told == 2
        and told[2]:find("UI_CAPTURE_CLOSED", 1, true), "a capture could start on a closed front")
end
-- 10. The weekly reset while our own capital was being retaken: it is ours again, nothing is left to revert.
do
    local capital = zoneOf(fronts:GetFront("arathi").allianceCapitalId)
    capital.owner, capital.previousOwner, capital.status = "Alliance", "Horde", "in_progress"
    capital.isHolding, capital.holdAuthorityLocal, capital._restoredInProgress = true, true, true
    Overlord.Ressources, OverlordDB.outpostCaptureCounts = nil, {}
    Overlord:ResetAll()
    assert(capital.owner == "Alliance" and not capital.holdAuthorityLocal and not capital._restoredInProgress,
        "our hold outlives the reset: our capital would go back to the enemy")
end

-- 11. A front closed today keeps its layer code: people still fight there, and call for help.
do
    Overlord.InActiveFront, Overlord.ClosedFrontHere, Overlord.InstanceSuspended = false, "elwynn", false
    assert(Overlord:IsShardHelperActive(), "no layer code on a closed front")
    Overlord.Shard:SyncLocalContext()
    assert(Overlord.Shard.localContextKey == "front:elwynn", "the closed front has no context: " .. tostring(Overlord.Shard.localContextKey))
    local from = Overlord.Shard.localContextStartedAt
    clock = clock + 5
    Overlord.Shard:SyncLocalContext()
    assert(Overlord.Shard.localContextStartedAt == from, "its context starts again at every look")
    Overlord.ClosedFrontHere = nil
end

-- 12. The fronts' outposts do not close with their front (2.12.1): where the player stands decides.
do
    at(START + DAY + 7200)
    local outpost, fronts = Overlord.Outpost, Overlord.Fronts
    local open, closed = fronts:GetDayFrontId(), nil
    for _, id in ipairs(fronts.Order) do if id ~= open then closed = id break end end
    local realMap, realActive, realIn = outpost.GetPlayerMapID, fronts.activeFrontId, Overlord.InActiveFront
    local realPhase, realInstance = Overlord.IsInCatchUpPhase, rawget(_G, "IsInInstance")
    Overlord.IsInCatchUpPhase = function() return false end
    IsInInstance = function() return false end
    local realInfo, realEnum = C_Map.GetMapInfo, rawget(_G, "Enum")
    Enum = { UIMapType = { Zone = 3 } }
    C_Map.GetMapInfo = function(id) return { mapType = 3, name = "map " .. id, parentMapID = 0 } end
    fronts:Activate(open)
    fronts:Activate(closed) -- (forgets which front each map shows)
    for _, id in ipairs({ open, closed }) do
        local site = select(2, next(outpost:GetSitesForFront(id)))
        assert(site, "fixture: no outpost on " .. id)
        -- (Not in an active front, and the last front entered is another one.)
        Overlord.InActiveFront, fronts.activeFrontId = false, id == open and closed or open
        outpost.GetPlayerMapID = function() return site.mapID end
        assert(outpost:ResolveSiteByMapID(site.mapID) == site, "outpost of " .. id .. " not found on its map")
        assert(outpost:IsGameplayContextActive(site) == true, "outpost of " .. id .. " cannot be taken")
        outpost.GetPlayerMapID = function() return 1 end
        assert(not outpost:IsGameplayContextActive(site), "outpost of " .. id .. " taken from another map")
        local listed = false
        for _, s in ipairs(outpost:GetSitesOnMap(site.mapID)) do listed = listed or s == site end
        assert(listed, "outpost of " .. id .. " not on its map")
        assert(outpost:IsStandaloneOpenWorldDisplayMap(site.mapID) == (id == closed), "who draws the outpost of " .. id)
    end
    C_Map.GetMapInfo, Enum = realInfo, realEnum
    outpost.GetPlayerMapID, fronts.activeFrontId, Overlord.InActiveFront = realMap, realActive, realIn
    Overlord.IsInCatchUpPhase, IsInInstance = realPhase, realInstance
end
print("Front of the day: calendar, dates, network, late captures, guild of a point, saves of 2.11.0 and the turn OK")
