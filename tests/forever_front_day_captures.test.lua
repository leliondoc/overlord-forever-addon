-- 2.12.1: a capture the map or the ledger knows of counts in the ranking, for those who did not
-- follow the siege too, once whatever the paths it comes by. Real Fronts, Zones, Core, Sync,
-- SyncAux and Leaderboard code (same fixture as forever_front_day).
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
setmetatable(Overlord.L, { __index = function(_, key) return tostring(key) end })
Overlord.PlayerFaction = "Alliance"
UnitIsDead = UnitIsDead or function() return false end
UnitIsDeadOrGhost = UnitIsDeadOrGhost or function() return false end
UnitIsGhost = UnitIsGhost or function() return false end
local DAY = 86400
local START = 1578384000 + 364 * 604800 + 20 * 3600 -- Wednesday 2026-12-30 04:00 UTC, Redridge
local wall, clock = START + 7200, 1000
Overlord.GetCurrentCampaignStartTs = function() return START end
Overlord.IsCampaignWeekGuessed = function() return false end
Overlord.ServerNow = function() return wall end
function GetTime() return clock end
function time() return wall end
function GetServerTime() return wall end
for _, file in ipairs({ "Fronts.lua", "Leaderboard.lua", "Zones.lua", "ZoneCaptureLease.lua", "Outpost.lua" }) do assert(loadfile(file))() end
local fronts, zones, sync, lb = Overlord.Fronts, Overlord.Zones, Overlord.Sync, Overlord.Leaderboard
OverlordDB.zones, OverlordDB.frontVictories, OverlordDB.frontTruceResetEpoch = {}, {}, {}
OverlordDB.lastResetTimestamp, OverlordDB.pointHolders, OverlordDB.pointTakes = START, {}, nil
lb.GetCurrentCampaignStart = function() return START end
lb.EnsureWritableCampaignBucket = function() return true end
fronts:Activate("redridge")
zones:ApplyFactionConfig("Alliance")
Overlord:RestoreZoneState()
Overlord.PrintNotification = function() end
Overlord.SaveState = function() end
local timers = {}
C_Timer.After = function(delay, fn) timers[#timers + 1] = { delay, fn } end
C_Timer.NewTimer = function() return { Cancel = function() end } end
for _, front in pairs(fronts.Registry) do
    for _, zone in ipairs(front.zones) do zone.name, zone._loginSyncUnconfirmed = zone.name or zone.id, nil end
end
if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived(true) end
local front = fronts:GetFront("redridge")
local points = {}
for _, zone in ipairs(front.zones) do
    if zone.id ~= front.allianceCapitalId and zone.id ~= front.hordeCapitalId then points[#points + 1] = zone end
end
local witnessed = false
sync.CanCreditDirectCapture = function() return witnessed end
local function hear(zone, owner, who, ts)
    wall, clock = math.max(wall, ts), clock + 5
    sync:OnReceiveCapture(sync:WithFrontMark(zone.id, table.concat({ zone.id, who .. "|WARRIOR", owner, ts,
        "w" .. ts, "Player-1-0000ABCD", 120, "Some Guild" }, ":")), who)
end
local function count(who) return lb:GetMaxCapturesForDedupName(who) end
local function is(who, n, what) assert(count(who) == n, what .. ": " .. who .. " has " .. count(who) .. ", not " .. n) end
local T = wall

-- 1. Heard without having followed the siege: counted once, on his side of the table.
hear(points[1], "Horde", "Far Taker", T)
assert(points[1].owner == "Horde", "fixture: the capture was refused")
is("Far Taker", 1, "a capture nobody here followed")
assert(lb.playerInfo["Far Taker"].faction == "Horde", "the capturer has no side: he shows in no column")
assert(lb.captures["Far Taker"][1] == points[1].id, "the point he took is not in his list")
-- Its final state, straight from him with the proof of the siege, comes behind: nothing more.
witnessed = true
assert(sync:ShouldSkipDuplicateLbCaptureBatch(points[1].id, T, "Far Taker"), "the same capture would count again")
lb:CreditPlayerObjectiveCapture("Far Taker", points[1].id, "Horde", T, true)
is("Far Taker", 1, "the same capture by its final state")

-- 2. Followed live: the credit of always, and no second one.
hear(points[2], "Horde", "Near Taker", T + 10)
is("Near Taker", 1, "a capture followed live")
witnessed = false

-- 3. Known by the map alone, said again by every map, then by the late capture itself.
do
    hear(points[3], "Horde", "Map Taker", T + 20)
    local all = {}
    for _, id in ipairs(fronts.Order) do for _, zone in ipairs(fronts:GetFront(id).zones) do all[#all + 1] = zone end end
    local pages = sync:BuildZoneAllSnapshotPages(all, "G")
    OverlordDB.pointHolders, OverlordDB.pointTakes = {}, nil
    sync.CampaignRemovedNames = function() return { "Map Taker" } end
    OverlordDB.leaderboard = { captureCount = lb.captureCount, captures = lb.captures }
    assert(lb:DropCampaignRemovedRows(), "fixture: his row did not leave")
    sync.CampaignRemovedNames = nil
    is("Map Taker", 0, "fixture")
    points[3].owner, points[3].status, points[3].capturedTime, points[3].updatedAt = nil, "locked", nil, 0
    for _ = 1, 3 do
        clock = clock + 60
        for _, page in ipairs(pages) do sync:OnReceiveZoneAll(page, "Map Giver") end
    end
    assert(points[3].owner == "Horde", "fixture: the map was not taken")
    is("Map Taker", 1, "a capture known by the maps")
    is("Near Taker", 1, "a map says again a capture counted live")
    witnessed = true
    lb:CreditPlayerObjectiveCapture("Map Taker", points[3].id, "Horde", T + 20, true)
    is("Map Taker", 1, "the capture after the map")
    witnessed = false
end

-- 4. A total that already holds more does not move.
lb:SetPlayerCaptureCount("Big Taker", 5, true)
hear(points[4], "Horde", "Big Taker", T + 30)
is("Big Taker", 5, "a total already holding it")
-- (It did not move from the map: his capture followed live keeps its credit of always.)
assert(not lb:IsTakeCounted(points[4].id, T + 30, "Big Taker"), "a live credit is taken away from a total that did not move")
-- An older row than the last take known is no news.
do
    local rows = OverlordDB.pointHolders
    OverlordDB.pointHolders = { [points[4].id] = { owner = "Horde", at = T + 25, name = "Old Row" } }
    lb:NoteKnownTake(points[4].id)
    is("Old Row", 0, "a row older than the last take")
    OverlordDB.pointHolders = rows
end

-- 4b. Two names under one date and one owner: the same one everywhere, whatever came last.
do
    local id, at = points[2].id, T + 60
    local function row() return OverlordDB.pointHolders[id] end
    for _, order in ipairs({ { "Ann Tester", "Bob Tester" }, { "Bob Tester", "Ann Tester" } }) do
        for _, sure in ipairs({ true, false }) do
            OverlordDB.pointHolders[id] = nil
            zones:SetPointHolder(id, "Horde", at, order[1] == "Ann Tester" and "Guild Ann" or "Guild Bob", order[1], true)
            zones:SetPointHolder(id, "Horde", at, order[2] == "Ann Tester" and "Guild Ann" or "Guild Bob", order[2], sure)
            assert(row().name == "Ann Tester" and row().guild == "Guild Ann",
                "two names under one date: " .. tostring(row().name) .. " of " .. tostring(row().guild))
        end
    end
    -- A victory dates it again under Ann, whom another take had replaced: no second capture for her.
    local taker = "Twice Tester"
    hear(points[2], "Horde", taker, T + 90)
    is(taker, 1, "fixture")
    hear(points[2], "Alliance", "Between Tester", T + 220)
    zones:SetPointHolder(id, "Horde", T + 350, nil, taker)
    lb:NoteKnownTake(id)
    is(taker, 1, "a map that names an older taker again counted his capture twice")
end

-- 5. A victory dates every held point again under the same names: nothing new was taken.
hear(points[1], "Alliance", "Other Side", T + 400)
is("Other Side", 1, "the point taken back")
hear(points[1], "Horde", "Far Taker", T + 800)
is("Far Taker", 2, "a real second capture")
do
    local before = {}
    for name, n in pairs(lb.captureCount) do before[name] = n end
    zones:ForceSyncFrontToWinner("redridge", "Horde", T + 1500)
    assert(points[1].capturedTime == T + 1500, "fixture: the victory did not date the points again")
    lb:RaiseAllKnownCaptures()
    for _, zone in ipairs(front.zones) do lb:NoteKnownTake(zone.id) end
    for name, n in pairs(lb.captureCount) do assert(n == before[name], "a victory gave a capture to " .. name) end
end

-- 6. A capture of a closed day is none; last week's takes are forgotten.
do
    local elwynn = fronts:GetFront("elwynn").zones[3]
    zones:SetPointHolder(elwynn.id, "Horde", T + 5, nil, "Closed Taker", true)
    assert(not lb:NoteKnownTake(elwynn.id, T + 5), "a capture of a closed front counts")
    is("Closed Taker", 0, "a closed front")
    local key = next(lb:GetPointTakes().n)
    assert(key, "fixture")
    OverlordDB.pointTakes.week = START - 7 * DAY
    assert(next(lb:GetPointTakes().n) == nil, "last week's takes count this week")
end

-- 7. A signed outpost: counted a moment later, never beside its own credit.
do
    Overlord.OutpostSites = Overlord.OutpostSites or {}
    local site
    for key, row in pairs(Overlord.OutpostSites) do if row.frontId == "redridge" then site = key end end
    assert(site, "fixture: Redridge has no outpost")
    local id = Overlord.OutpostSites[site].id
    timers = {}
    local function flush() for _, t in ipairs(timers) do t[2]() end timers = {} end
    lb:RecordOutpostCapture(site, "Some Guild", "Alliance", T + 100, nil, "Site Taker")
    is("Site Taker", 0, "before its own message had its chance")
    flush()
    is("Site Taker", 1, "an outpost the ledger knows")
    lb:CreditPlayerObjectiveCapture("Site Taker", id, "Alliance", T + 100, true)
    is("Site Taker", 1, "its own message, late")
    lb:RecordOutpostCapture(site, "Some Guild", "Alliance", T + 1100, nil, "Site Holder")
    lb:CreditPlayerObjectiveCapture("Site Holder", id, "Alliance", T + 1100, true)
    flush()
    is("Site Holder", 1, "an outpost credited at once")
end
print("Overlord: known captures OK")
