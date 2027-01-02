-- 3.0.1: the update in the middle of a week. What 3.0.0 saved of the campaign goes on: the same front open
-- since the same second, the same bar, the same points taken; the fork opens on that week's road.
-- Rows as 3.0.0 wrote them (rules 1). Real Core, Fronts, Campaign, Zones.
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
setmetatable(Overlord.L, { __index = function(_, key) return tostring(key) end })
Overlord.PlayerFaction = "Alliance"
local WEEK, HOUR = 604800, 3600
local START = 1578384000 + 364 * WEEK + 20 * HOUR
local start, wall, clock = START, START + 30, 1000
Overlord.GetCurrentCampaignStartTs = function() return start end
Overlord.IsCampaignWeekGuessed = function() return false end
Overlord.ServerNow = function() return wall end
Overlord.GetCurrentLeaderboardSavedVarsPool = function() return "global" end
function GetTime() return clock end
function time() return wall end
function GetServerTime() return wall end
C_Timer = { After = function() end, NewTimer = function() return { Cancel = function() end } end,
    NewTicker = function() return { Cancel = function() end } end }
for _, f in ipairs({ "Fronts.lua", "Campaign.lua", "Zones.lua", "ZoneCaptureLease.lua", "Outpost.lua",
    "SideBoards.lua", "CityBosses.lua" }) do assert(loadfile(f))() end
local C, F = Overlord.Campaign, Overlord.Fronts
F.CAMPAIGN = true
Overlord.PrintNotification, Overlord.PrintRaidWarning = function() end, function() end
Overlord.UI = setmetatable({}, { __index = function() return function() end end })
Overlord.Ressources = { ResetResources = function() end, IsInOverlordKillZone = function() return false end }
for _, front in pairs(F.Registry) do for _, z in ipairs(front.zones) do z.name = z.name or z.id end end
-- bits: who won each step, 1 the Horde, as 3.0.0 wrote them.
local function path(bits)
    local out = ""
    for i = 1, #bits, 5 do
        local five = (bits:sub(i, i + 4) .. "0000"):sub(1, 5)
        local v = tonumber(five, 2)
        out = out .. ("0123456789abcdefghijklmnopqrstuvwxyz"):sub(v + 1, v + 1)
    end
    return out
end
local function saved(ek, k)
    clock = clock + 100000
    OverlordDB.campaignLine = { global = { rules = 1, week = start, EK = ek, K = k, said = {}, dates = { EK = {}, K = {} } } }
    return OverlordDB.campaignLine.global
end
local O = { arathiA = 4, arathiH = 5, riverH = 11, riverA = 10, redH = 13, elwynnH = 15, hillsA = 2, stoneH = 25, barrensA = 26 }

-- 1. Nothing won yet: the front 3.0.0 had open, and since when.
saved(nil, nil)
assert(C:State("EK").front == "riverglades" and C:State("EK").other == nil and C:State("EK").openedAt == START and C:State("K").front == "stonetalon")
assert(C:ContinentOf("tirisfal") == nil, "a front 3.0.0 kept closed that week")

-- 2. Riverglades won by the Horde, then lost again further: bar, dates, said, and the fork when it comes.
do
    wall = START + 30 * HOUR
    local ts = START + 20 * HOUR
    local row = saved({ k = 3, n = 4, o = O.arathiH, ts = ts, path = path("1001") }, { k = 1, n = 1, o = O.stoneH, ts = ts - 8 * HOUR, path = path("1") })
    row.dates.EK = { ts - 9 * HOUR, ts - 6 * HOUR, ts - 3 * HOUR, ts }
    row.said.EK = C:Encode({ k = 3, n = 4, o = O.arathiH, ts = ts }):sub(1, 8)
    local state = C:State("EK")
    assert(state.front == "loch_modan" and state.other == "riverglades" and state.openedAt == ts and state.n == 4, "the fork does not open on the line of 3.0.0")
    assert(C:State("K").front == "ashenvale" and C:State("K").openedAt == ts - 8 * HOUR)
    local a, h = C:Counts()
    assert(a == 2 and h == 3, "the bar of the week: " .. a .. " to " .. h)
    local list = C:Victories()
    assert(#list == 5 and list[1].frontId == "arathi" and list[1].victoryTs == ts and list[2].frontId == "riverglades" and list[2].faction == "Alliance"
        and list[3].frontId == "redridge" and list[5].frontId == "riverglades" and list[5].faction == "Horde")
    assert(C:TakeNews("EK") == nil, "an old win is announced again")
    assert(OverlordDB.campaignLine.global == row and row.rules == C.RULES and row.EK.k == 0)
    -- It travels, and goes on.
    local r = C:Get("EK")
    assert(C:Encode(C:Decode("EK", C:Encode(r, true)), true) == C:Encode(r, true))
    local late = { k = 0, n = 9, o = O.arathiH, ts = START + 29 * HOUR }
    assert(C:Win("loch_modan", "Horde", wall) and C:State("EK").front == "dun_morogh" and C:State("EK").other == nil and C:Get("EK").path)
    C:NoteEnemyHeard() wall = wall + HOUR + 10
    assert(C:Win("dun_morogh", "Alliance", wall) and C:State("EK").front == "loch_modan" and C:State("EK").other == nil)
    assert(C:Valid("EK", late) and C:Hear("EK", C:Encode(late)) == "behind", "a late update undoes what was fought for since")
end

-- 3. A siege going on, a city that held, a leader slain: the same city, the same end.
do
    local ts = wall - 600
    saved({ k = 0, n = 3, o = O.elwynnH, ts = ts, path = path("111") })
    local state = C:State("EK")
    assert(state.city == 1453 and state.side == "Alliance" and state.to == ts + HOUR)
    wall = ts + HOUR + 5
    assert(C:State("EK").front == "redridge" and C:State("EK").held and C:State("EK").n == 4, "where 3.0.0 sent the war back")
    saved({ k = 0, n = 6, o = 35, ts = wall - 60, path = path("111011") }) -- held, won again, slain
    assert(C:State("EK").front == "riverglades" and C:Get("EK").path == nil, "a story that is not one is kept")
    saved({ k = 0, n = 4, o = 35, ts = wall - 60, path = path("1111") })
    assert(C:State("EK").front == "riverglades" and C:FallenCity("EK") == 1453 and C:Get("EK").path)
    saved({ k = 0, n = 4, o = 34, ts = wall - 60, path = path("0000") })
    assert(C:State("EK").front == "riverglades" and C:FallenCity("EK") == 1458)
end

-- 4. What is not a register is dropped; another week's row is not read.
saved({ k = "x", n = {}, o = 5, ts = wall }, "nonsense")
assert(C:Get("EK") == nil and C:Get("K") == nil and C:State("EK").front == "riverglades")
saved({ k = 0, n = 1, o = O.riverH, ts = START + 5 * HOUR, path = path("1") }).week = START - WEEK
assert(C:Get("EK") == nil)

-- 5. The points taken before the update stay, but for a front that was redrawn.
do
    wall = START + 40 * HOUR
    saved({ k = 0, n = 1, o = O.arathiH, ts = START + 30 * HOUR })
    local function row(layout) return { owner = "Horde", status = "captured", capturedTime = START + 31 * HOUR, updatedAt = START + 31 * HOUR, layout = layout } end
    local river, stone, arathi = F:GetFront("riverglades"), F:GetFront("stonetalon"), F:GetFront("arathi")
    local function old(front, base) return 97713000 + base end
    local function save(at)
        OverlordDB.frontLayouts = { riverglades = at + 30, stonetalon = at + 30, arathi = at + 32 }
        OverlordDB.zones = { [river.zones[2].id] = row(at + 30), [stone.zones[3].id] = row(at + 30), [arathi.zones[2].id] = row(at + 32) }
        Overlord:ForgetRedrawnFronts()
        return OverlordDB.zones
    end
    local zones = save(97713000)
    assert(zones[river.zones[2].id] and zones[river.zones[2].id].layout == river.layoutRev and zones[arathi.zones[2].id], "the points taken are lost by the update")
    assert(not zones[stone.zones[3].id], "a point of the former Stonetalon is kept")
    Overlord:ForgetRedrawnFronts()
    assert(OverlordDB.zones[river.zones[2].id], "lost at the next login")
    assert(next(save(5000)) == nil, "another version's points are kept")
    start = START + WEEK wall = start + 60
    assert(next(save(97713000)) == nil, "kept a week later")
end

-- 6. At the next reset: the roads of every week, and the past one told from the adopted row.
do
    start, wall = START, START + 50 * HOUR
    saved({ k = 2, n = 2, o = O.redH, ts = START + 20 * HOUR, path = path("11") })
    start = START + WEEK wall = start + 30
    C:KeepLastWeek()
    assert(C:LastWeek().Horde == 2 and C:LastWeek().Alliance == 0)
    assert(C:State("EK").front == "arathi" and C:ContinentOf("tirisfal") == "EK" and C:Get("EK") == nil)
    saved({ k = 2, n = 2, o = O.arathiH, ts = start + 2 * HOUR, path = path("01") })
    wall = start + 3 * HOUR
    assert(C:Get("EK") == nil, "the line of 3.0.0 is taken again after the week of the update")
end
print("Campaign of 3.0.0 taken over by 3.0.1: front, bar, diary, sieges, points OK")
