-- 3.0.0: what the moving front keeps (OverlordDB.campaignLine, one row per ruleset and week):
-- two rulesets, another week or other rules, impossible saved registers, a week that is only
-- guessed, a /reload in a siege, ResetAll, and the saved points restored under the line.
-- Real Core, Fronts, Campaign, Zones, CityBosses.
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
setmetatable(Overlord.L, { __index = function(_, key) return tostring(key) end })
Overlord.PlayerFaction = "Alliance"
for _, n in ipairs({ "UnitIsDead", "UnitIsDeadOrGhost", "UnitIsGhost" }) do _G[n] = function() return false end end
local WEEK, HOUR = 604800, 3600
local START = 1578384000 + 365 * WEEK + 20 * HOUR -- Wednesday 2027-01-06 04:00 UTC, Ironforge road
local wall, clock, guessed, pool = START + 30, 1000, false, "global"
Overlord.GetCurrentCampaignStartTs = function() return START end
Overlord.IsCampaignWeekGuessed = function() return guessed end
Overlord.ServerNow = function() return wall end
Overlord.GetCurrentLeaderboardSavedVarsPool = function() return pool end
function GetTime() return clock end
function time() return wall end
function GetServerTime() return wall end
date = date or os.date
C_Timer = { After = function() end, NewTimer = function() return { Cancel = function() end } end,
    NewTicker = function() return { Cancel = function() end } end }
for _, f in ipairs({ "Fronts.lua", "Campaign.lua", "Zones.lua", "ZoneCaptureLease.lua", "Outpost.lua",
    "SideBoards.lua", "CityBosses.lua" }) do assert(loadfile(f))() end
local C, F, Z = Overlord.Campaign, Overlord.Fronts, Overlord.Zones
F.CAMPAIGN = true
Overlord.PrintNotification, Overlord.PrintRaidWarning = function() end, function() end
Overlord.SaveState = function() end
Overlord.Ressources = { ResetResources = function() end, IsInOverlordKillZone = function() return false end }
Overlord.UI = setmetatable({}, { __index = function() return function() end end })
for _, front in pairs(F.Registry) do for _, z in ipairs(front.zones) do z.name = z.name or z.id end end

local function dump(v)
    if type(v) ~= "table" then return type(v) .. ":" .. tostring(v) end
    local keys, out = {}, {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. dump(v[k]) end
    return "{" .. table.concat(out, ";") .. "}"
end
local function reload()
    Overlord.Campaign = nil
    assert(loadfile("Campaign.lua"))()
    C = Overlord.Campaign
end
local function win(faction, at)
    wall = at
    local c = "EK"
    local step = C:Win(C:State(c).front, faction, at)
    assert(step, "no step at " .. (at - START))
    return step
end

-- 1. Reading writes nothing.
OverlordDB.campaignLine = nil
assert(C:Get("EK") == nil and C:State("EK").front == "arathi" and C:State("K").front == "stonetalon")
assert(C:Pair() == string.rep("0", 18) and C:Counts() == 0 and C:TakeNews("EK") == nil and not C:FallenCity("EK"))
assert(OverlordDB.campaignLine == nil, "reading made a row")

-- 2. Two rulesets, and the outpost stamps that move the other saved tables.
local pvp = win("Horde", START + 2 * HOUR)
assert(C:State("EK").front == "loch_modan" and OverlordDB.campaignLine.global.EK == pvp)
pool = "pve"
assert(C:Get("EK") == nil and C:State("EK").front == "arathi", "the Normal campaign reads the PvP line")
assert(C:Pair() == string.rep("0", 18) and C:Holder("loch_modan") == "Alliance")
local normal = win("Alliance", START + 3 * HOUR)
assert(C:State("EK").front == "hillsbrad" and OverlordDB.campaignLine.global.EK == pvp)
pool = "global"
assert(C:Get("EK") == pvp and C:State("EK").front == "loch_modan", "our line was lost by a visit elsewhere")
do
    local before = dump(OverlordDB.campaignLine)
    Overlord.RealmPools = { NormalizeRegionPool = function(_, p) return p end }
    OverlordDB.outposts = { a = { pool = "global" }, b = { pool = "global" } }
    OverlordDB.lastSessionPool, OverlordDB.lastResetTimestamp = "pve", START
    Overlord._rulesetWorldChecked = nil
    assert(Overlord:SwapRulesetWorld("pve"), "fixture: the saved world was not swapped")
    assert(dump(OverlordDB.campaignLine) == before, "the ruleset swap moved the front lines")
    Overlord._rulesetWorldChecked = nil
    OverlordDB.outposts = {}
end
assert(normal.o ~= pvp.o)

-- 3. Another week, or other rules: an empty row, kept on disk until a step replaces it.
for _, stale in ipairs({ { week = START - WEEK, rules = C.RULES }, { week = START, rules = C.RULES + 1 },
    { week = START, rules = nil }, { week = nil, rules = C.RULES } }) do
    local old = { week = stale.week, rules = stale.rules, EK = pvp, K = false,
        said = { EK = C:Encode(pvp):sub(1, 8) }, dates = { EK = { [1] = 5 }, K = {} } }
    OverlordDB.campaignLine = { global = old }
    local before = dump(old)
    assert(C:Get("EK") == nil and C:State("EK").front == "arathi" and C:Counts() == 0 and C:TakeNews("EK") == nil)
    assert(dump(OverlordDB.campaignLine.global) == before, "a stale row was rewritten by a read")
end
do
    local step = win("Alliance", START + 2 * HOUR)
    local row = OverlordDB.campaignLine.global
    assert(row.EK == step and row.week == START and row.rules == C.RULES)
    assert(not row.said.EK and row.dates.EK[1] == step.ts and row.K == nil, "the stale row's marks survived")
end

-- 4. A saved register is checked like a received one.
do
    wall = START + 5 * HOUR
    local good = C:StepFrom("EK", nil, "arathi", "Horde", START + HOUR, false)
    local function saved(change)
        local r = { k = good.k, n = good.n, o = good.o, ts = good.ts, path = good.path, check = good.check }
        change(r)
        reload()
        OverlordDB.campaignLine = { global = { rules = C.RULES, week = START, EK = r, said = {}, dates = { EK = {}, K = {} } } }
        return r
    end
    for what, change in pairs({
        ["more steps than the week has room for"] = function(r) r.n, r.path = 2, nil end,
        ["a date before the week"] = function(r) r.ts = START - 10 end,
        ["a date of next week"] = function(r) r.ts = START + WEEK + HOUR end,
        ["more contested steps than steps"] = function(r) r.k = 2 end,
        ["no step"] = function(r) r.n = 0 end,
        ["a front too far for so few steps"] = function(r) r.o = 5 * 2 end, -- riverglades
        ["a front of the other continent"] = function(r) r.o = 12 * 2 end, -- stonetalon
        ["an unknown front"] = function(r) r.o = 50 end,
        ["text"] = function(r) r.ts = "soon" end,
        ["a fraction"] = function(r) r.ts = r.ts + 0.5 end,
    }) do
        saved(change)
        assert(C:Get("EK") == nil and C:State("EK").front == "arathi" and C:Pair() == string.rep("0", 18),
            "a saved register with " .. what .. " was read")
    end
    -- Dated ahead of the clock: not read yet, read unchanged once the clock is there.
    local ahead = saved(function(r) r.ts = wall + C.AHEAD_SEC + 5 end)
    local ts = ahead.ts
    assert(C:Get("EK") == nil)
    wall = wall + 10
    assert(C:Get("EK") == ahead and ahead.ts == ts, "a date ahead was rewritten or lost")
    -- A story that is not this register's: the step stays, the story goes.
    local storyless = saved(function(r) r.path = "0" end)
    assert(C:Get("EK") == storyless and storyless.path == nil and C:Counts() == 0)
end

-- 5. A week that is only guessed, or a ruleset in doubt: nothing read, written, taken or wiped.
do
    reload()
    OverlordDB.campaignLine = nil
    wall = START + 2 * HOUR
    local step = win("Horde", wall)
    local text = C:Encode(step, true)
    local nextStep = C:StepFrom("EK", step, "loch_modan", "Horde", wall + HOUR, false)
    wall = wall + HOUR
    local before = dump(OverlordDB.campaignLine)
    for _, doubt in ipairs({ "guessed", "RulesetHold", "RulesetMismatch" }) do
        guessed = doubt == "guessed"
        Overlord.RulesetHold, Overlord.RulesetMismatch = doubt == "RulesetHold" or nil, doubt == "RulesetMismatch" or nil
        assert(C:Get("EK") == nil and C:State("EK") == nil and C:Key("EK") == nil and C:NextEdge() == 0, doubt)
        assert(C:Hear("EK", C:Encode(nextStep, true)) == nil, doubt .. ": a step was taken")
        assert(C:Win("loch_modan", "Horde", wall) == nil, doubt .. ": a step was made")
        assert(C:TakeNews("EK") == nil and not C:Fall("EK", wall) and not C:FallenCity("EK"), doubt)
        assert(F:GetOpenFrontId("EK") == nil and F:IsFrontClosed("loch_modan") and C:Holder("arathi") == nil, doubt)
        assert(F:IsFactDateOpen("loch_modan", wall) == nil, doubt .. ": a date was judged")
        assert(dump(OverlordDB.campaignLine) == before, doubt .. ": the saved line changed")
    end
    guessed, Overlord.RulesetHold, Overlord.RulesetMismatch = false, nil, nil
    assert(C:Get("EK") == step and C:Full("EK") == text, "the line did not come back with the week")
end

-- 6. /reload in a siege: the same state at once, and nothing is said twice.
do
    reload()
    OverlordDB.campaignLine = nil
    win("Horde", START + 2 * HOUR)
    win("Horde", START + 4 * HOUR)
    local last = win("Horde", START + 6 * HOUR) -- dun_morogh: Ironforge
    wall = last.ts + 30
    local city, side, from, to = C:Siege("EK")
    assert(city == 1455 and side == "Alliance" and from == last.ts and to == last.ts + HOUR, "no siege of Ironforge")
    while C:TakeNews("EK") do end
    local pair, full, key = C:Pair(), C:Full("EK"), C:Key("EK")
    local function story()
        local out = {}
        for _, w in ipairs(C:Victories()) do out[#out + 1] = w.frontId .. w.faction .. tostring(w.victoryTs) end
        return table.concat(out, " ")
    end
    local told = story()
    assert(told == "dun_moroghHorde" .. last.ts .. " loch_modanHorde" .. (START + 4 * HOUR) .. " arathiHorde" .. (START + 2 * HOUR), told)
    reload()
    assert(C:Pair() == pair and C:Full("EK") == full and C:Key("EK") == key and select(1, C:Siege("EK")) == 1455)
    assert(story() == told, "the week's wins changed over a reload: " .. story())
    assert(C:TakeNews("EK") == nil, "the step was announced again")
    -- Its leader slain, on a copy of the save: the fall too comes back from it, and is said once.
    local held = OverlordDB.campaignLine
    OverlordDB.campaignLine = nil
    assert(C:Hear("EK", full) == "ahead" and C:TakeNews("EK") == "won")
    assert(C:Fall("EK", wall) and C:TakeNews("EK") == "fallen")
    reload()
    assert(C:FallenCity("EK") == 1455 and C:State("EK").front == "arathi" and C:TakeNews("EK") == nil and not C:Fall("EK", wall), "the fall was said again")
    OverlordDB.campaignLine = held
    -- The siege ends while we are logged off: told once at the next session, then never.
    wall = last.ts + HOUR + 120
    reload()
    assert(C:State("EK").front == "loch_modan" and C:State("EK").openedAt == last.ts + HOUR)
    assert(C:TakeNews("EK") == "over" and C:TakeNews("EK") == nil)
    reload()
    assert(C:TakeNews("EK") == nil)
end

-- 7. ResetAll: this week's lines stay (run twice in a week), every ruleset's older ones go.
do
    reload()
    OverlordDB.campaignLine = nil
    local mine = win("Horde", START + 2 * HOUR)
    OverlordDB.campaignLine.pve = { rules = C.RULES, week = START, said = {}, dates = { EK = {}, K = {} } }
    OverlordDB.campaignLine.old = { rules = C.RULES, week = START - WEEK, EK = mine }
    OverlordDB.campaignLine.bad = 7
    local function keys()
        local out = {}
        for k in pairs(OverlordDB.campaignLine) do out[#out + 1] = k end
        table.sort(out)
        return table.concat(out, ",")
    end
    OverlordDB.outpostCaptureCounts = {}
    guessed = true
    Overlord:ResetAll()
    assert(keys() == "bad,global,old,pve", "a guessed week dropped a line: " .. keys())
    guessed = false
    Overlord:ResetAll()
    assert(keys() == "global,pve", "kept: " .. keys())
    assert(C:Get("EK") == mine and C:State("EK").front == "loch_modan", "the week's line was lost by a reset")
    -- The next week: an empty line everywhere.
    START, wall = START + WEEK, START + WEEK + 30
    assert(C:Get("EK") == nil and C:State("EK").front == "arathi")
    Overlord:ResetAll()
    assert(keys() == "", "last week's lines stayed: " .. keys())
    -- (Its result stays for one week, also after a second reset; then nothing.)
    Overlord:ResetAll()
    local last = C:LastWeek()
    assert(last and last.Horde == 1 and last.Alliance == 0 and next(last.sieges) == nil, "the past week is lost")
    START = START + WEEK
    assert(C:LastWeek() == nil, "an older week told as the last one")
    START = START - WEEK
    START, wall = START - WEEK, START - WEEK + 2 * HOUR
end

-- 8. The saved points come back as the line says: only the open front's own, later than its opening.
do
    reload()
    OverlordDB.campaignLine = nil
    local step = win("Horde", START + 2 * HOUR) -- arathi closed, loch_modan open since then
    wall = step.ts + 2000
    local open, closed = F:GetFront("loch_modan"), F:GetFront("arathi")
    local function point(front, i)
        local n = 0
        for _, z in ipairs(front.zones) do
            if z.id ~= front.allianceCapitalId and z.id ~= front.hordeCapitalId then
                n = n + 1
                if n == i then return z.id end
            end
        end
    end
    local function row(frontId, id, owner, ts)
        return id, { owner = owner, status = "captured", capturedTime = ts, updatedAt = ts,
            layout = F.Registry[frontId].layoutRev }
    end
    OverlordDB.zones, OverlordDB.frontLayouts = {}, {}
    for id, front in pairs(F.Registry) do OverlordDB.frontLayouts[id] = front.layoutRev end
    local kept, early, dead, fallen = point(open, 1), point(open, 2), point(closed, 1), open.allianceCapitalId
    for _, r in ipairs({ { row("loch_modan", kept, "Horde", step.ts + 500) }, { row("loch_modan", early, "Horde", step.ts - 500) },
        { row("arathi", dead, "Horde", step.ts - 100) }, { row("loch_modan", fallen, "Horde", step.ts + 900) } }) do
        OverlordDB.zones[r[1]] = r[2]
    end
    -- (A guess first: nothing saved is touched.)
    guessed = true
    local before = dump(OverlordDB.zones)
    Overlord:RestoreZoneState()
    assert(dump(OverlordDB.zones) == before, "points were wiped on a guessed week")
    guessed = false
    Overlord:RestoreZoneState()
    local function zone(id) return (Z:GetZone(id)) or (F:GetZone(id)) end
    assert(zone(kept).owner == "Horde" and zone(kept).capturedTime == step.ts + 500, "a capture of the open front was lost")
    assert(zone(early).owner == nil, "a capture from before the opening came back")
    assert(zone(dead).owner == nil, "a capture of a closed front came back")
    assert(zone(fallen).owner == "Alliance" and zone(fallen).capturedTime == START, "a capital is shown fallen")
    assert(OverlordDB.zones[dead].owner == nil and OverlordDB.zones[fallen].owner == "Alliance")
end
print("Forever campaign save: rulesets, other week and rules, bad rows, guessed week, reload in a siege, reset, restored points OK")
