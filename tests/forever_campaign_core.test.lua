-- 3.0.0: the moving front, pure half and register (Campaign.lua, Fronts.lua). Golden tokens, random
-- weeks, registers heard in any order, gossips, what each function of the contract answers.
-- (Works with or without front_day_prelude.lua.)
Overlord = { L = setmetatable({ ZONE_NAMES = {}, FRONT_CLOSED_TAG = "(closed)", FRONT_HELD_TAG = "(held: %s)" },
    { __index = function() return nil end }), PlayerFaction = "Alliance" }
OverlordDB = { config = {} }
C_Map = { GetMapInfo = function() return nil end }
C_Timer = { After = function() end }
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
local WEEK, ZERO, HOUR = 604800, 1578384000, 3600
local EU = 20 * HOUR -- after Tuesday 08:00 UTC
local RELEASE = ZERO + 365 * WEEK + EU -- Wednesday 2027-01-06 04:00 UTC
local start, guessed, wall, clock, pool, here = RELEASE, false, RELEASE, 1000, "global", nil
function Overlord:GetCurrentCampaignStartTs() return start end
function Overlord:IsCampaignWeekGuessed() return guessed end
function Overlord.ServerNow() return wall end
function Overlord:GetCurrentLeaderboardSavedVarsPool() return pool end
function Overlord:GetPlayerContinent() return here end
function GetTime() return clock end
function time() return wall end
assert(loadfile("Fronts.lua"))()
local plainRev = Overlord.Fronts.Registry.elwynn.layoutRev
assert(loadfile("Campaign.lua"))()
local C, F = Overlord.Campaign, Overlord.Fronts
F.CAMPAIGN = true
math.randomseed(20270101)
local random = math.random
local turns, redraws = 0, 0
function Overlord:CheckCampaignTurn() turns = turns + 1 end
Overlord.UI = { RefreshDomination = function() redraws = redraws + 1 end }
Overlord.Sync = {}
Overlord.Relay = { MapChanged = function(self) self.changed = (self.changed or 0) + 1 end }
local function fresh(at) OverlordDB = { config = {} }; wall = at or RELEASE; clock = clock + 100000 end
local function same(a, b) return a.k == b.k and a.n == b.n and a.ts == b.ts and a.o == b.o end

-- 1. The roads: shared as far as Arathi, then one to each city of the Alliance, both open at once.
do
    local roads = C:Roads("EK")
    assert(#roads == 2 and roads[1].fronts[5] == "dun_morogh" and roads[2].fronts[6] == "elwynn" and #C:Roads("K") == 1 and C:Roads("XX") == nil)
    for _, offset in ipairs({ 7 * HOUR, EU, 39 * HOUR }) do
        start = ZERO + 365 * WEEK + offset
        assert(select(2, C:Week()) == 365, "a region counts another week")
    end
    for number = 365, 368 do
        start, wall = RELEASE + (number - 365) * WEEK, RELEASE + (number - 365) * WEEK + 50
        assert(C:State("EK").front == "arathi" and C:State("EK").other == nil and C:State("K").front == "stonetalon" and C:State("EK").openedAt == start)
    end
    start = RELEASE
    for _, c in ipairs(C.CONTINENTS) do
        for _, road in ipairs(C:Roads(c)) do for _, id in ipairs(road.fronts) do
            assert(F:GetFront(id), id .. " is not in the registry")
            assert(C:ContinentOf(id) == c)
        end end
    end
    assert(C:ContinentOf("tanaris") == nil and C:ContinentOf("nowhere") == nil)
    assert(C:GateOf(1455) == "dun_morogh" and C:GateOf(1453) == "elwynn" and C:GateOf(1458) == "tirisfal" and C:GateOf(1454) == "durotar" and C:GateOf(1) == nil)
    -- The start of the roads is one name: nothing else assumes it is the middle.
    local ways = C.WAYS.EK
    ways.start = "hillsbrad"
    fresh(RELEASE + 3700)
    assert(C:StateOf("EK", nil, wall).front == "hillsbrad")
    local r = C:StepFrom("EK", nil, "hillsbrad", "Alliance", RELEASE + HOUR, false)
    r = C:StepFrom("EK", r, "tirisfal", "Alliance", RELEASE + 2 * HOUR, false)
    assert(C:StateOf("EK", r, r.ts).city == 1458 and C:StateOf("EK", r, r.ts + HOUR).front == "hillsbrad")
    assert(C:StateOf("EK", assert(C:FallFrom("EK", r, r.ts + 5, false)), wall).front == "hillsbrad")
    assert(C._Walk(ways, r.path, r.n) == r.o)
    ways.start = "arathi"
end

-- 2. Golden tokens: a change here makes two versions read each other wrong (raise C.RULES).
do
    fresh(RELEASE + 5 * HOUR)
    assert(C:Encode(nil) == "000000000")
    local a = C:StepFrom("EK", nil, "arathi", "Horde", RELEASE + HOUR, false)
    local b = C:StepFrom("EK", a, "loch_modan", "Horde", RELEASE + 2 * HOUR + 7, true)
    local c = C:StepFrom("EK", b, "dun_morogh", "Alliance", RELEASE + 4 * HOUR, true)
    local d = C:StepFrom("EK", a, "riverglades", "Horde", RELEASE + 2 * HOUR + 7, true)
    local k = C:StepFrom("K", nil, "stonetalon", "Alliance", RELEASE + HOUR + 59, false)
    local got = table.concat({ C:Encode(a, true), C:Encode(b, true), C:Encode(c, true), C:Encode(d, true), C:Encode(k) }, " ")
    local GOLDEN = "00157ck06g 06277fc7eo 0c387kw0eo 062b7fc7is 001o7clnl"
    assert(got == GOLDEN, "the tokens changed: " .. got)
    assert(C:LayoutText() == "2|3600|3600|3600|28|tirisfal,hillsbrad,arathi,loch_modan,dun_morogh,riverglades,redridge,elwynn,durotar,tanaris,ashenvale,darkshore,stonetalon,barrens|1458,1455,1453,1454,1457"
        .. "|arathi|tirisfal,hillsbrad,arathi,loch_modan,dun_morogh:1458:1455|tirisfal,hillsbrad,arathi,riverglades,redridge,elwynn:1458:1453"
        .. "|stonetalon|durotar,barrens,stonetalon,ashenvale,darkshore:1454:1457|riverglades|hillsbrad,arathi,loch_modan,dun_morogh:1458:1455|hillsbrad,arathi,riverglades,redridge,elwynn:1458:1453", C:LayoutText())
    -- The rules are in the layout of every front, once however often the file is loaded.
    local rev = F.Registry.elwynn.layoutRev
    assert(plainRev == 30 and rev > 1000 and rev % 1000 == 30 and F.Registry.arathi.layoutRev % 1000 == 32, "the rules are not in the layout")
    assert(not tostring(rev):find("[^%d]"), "the layout is not written as a whole number")
end

-- One of the open fronts.
local function pick(state) return state.other and random() < 0.5 and state.other or state.front end
-- A random branch on top of r, n more steps; horde: chance of a Horde win. Stops with the week.
local function grow(c, r, more, horde, gap)
    for _ = 1, more do
        local at = r and r.ts or start
        local state = C:StateOf(c, r, at)
        if state.city and random() < 0.5 then
            local fall = C:FallFrom(c, r, math.min(at + random(0, HOUR - 1), start + WEEK - 1), random() < 0.5)
            assert(fall and C:Valid(c, fall), "the fall of a city is not valid")
            r = fall
            state = nil
        elseif state.city then at = state.to; state = C:StateOf(c, r, at) end
        if state then
        local ts = math.max(at, state.openedAt) + HOUR + random(0, gap or 4000)
        if ts >= start + WEEK then return r, true end
        local step = C:StepFrom(c, r, pick(state), random() < horde and "Horde" or "Alliance", ts, random() < 0.5)
        assert(step and C:Valid(c, step), "a step of the line is not valid")
        r = step
        end
    end
    return r
end

-- 3. Random weeks: every step valid, encode = decode, the story replays, the sizes.
do
    local longest, most = 0, 0
    for w = 1, 40 do
        start = RELEASE + (w % 2) * WEEK
        for _, c in ipairs(C.CONTINENTS) do
            local r, horde, ally, hordeWins, falls, full = nil, random(), 0, 0, 0, false
            while not full do
                local before = r
                r, full = grow(c, r, 1, horde, w % 3 == 0 and 30 or 20000)
                if full then break end
                wall = r.ts
                if r.o >= 28 then falls = falls + 1 elseif r.o % 2 == 1 then hordeWins = hordeWins + 1 else ally = ally + 1 end
                local text = C:Encode(r, true)
                local back, short = C:Decode(c, text), C:Decode(c, C:Encode(r))
                assert(back and same(back, r) and back.path == r.path and same(short, r) and short.path == nil)
                -- Whoever was one step behind continues the story from the short token alone.
                local merged = C:Merge(c, before, short)
                assert(merged == short and merged.path == r.path, "the story is lost at step " .. r.n)
                longest, most = math.max(longest, #text), math.max(most, r.n)
            end
            local a, h, f, held, last, besieger, besieged = 0, 0, 0, 0, nil, nil, nil
            C._Walk(C.WAYS[c], r.path, r.n, function(step, frontId, isHorde, city)
                if city then
                    assert(besieger ~= nil and city == besieged, "another city")
                    if isHorde == besieger then f = f + 1 else held = held + 1 end
                elseif isHorde then h = h + 1 else a = a + 1 end
                besieger = isHorde
                last = frontId
                besieged = frontId and select(3, C:Leads(frontId, isHorde and "Horde" or "Alliance"))
                assert(step == a + h + f + held)
            end)
            assert(a == ally and h == hordeWins and f == falls and last == C._CODES[math.floor(r.o / 2) + 1], "the story is not the week's")
            -- Last week's token, and one dated ahead: refused; the latter is taken unchanged later.
            local text = C:Encode(r, true)
            wall = r.ts - C.AHEAD_SEC - 1
            assert(C:Decode(c, text) == nil, "a date ahead was taken")
            wall = wall + 1
            assert(same(C:Decode(c, text), r), "a date was rewritten")
            start = start + WEEK
            wall = start + 10
            assert(C:Decode(c, text) == nil, "a step of last week was taken")
            start = start - WEEK
        end
    end
    assert(most >= 130 and most <= 215 and longest <= 9 + math.ceil(most * 1.5 / 5), "sizes: " .. most .. " steps, " .. longest .. " characters")
    start = RELEASE
end

-- 4. Forged or broken texts: nothing is taken, nothing breaks.
do
    fresh(RELEASE + 30 * HOUR)
    local r = grow("EK", nil, 3, 0.5, 100)
    local good = C:Encode(r)
    for _, text in ipairs({ "", "0", "00000000", good:sub(1, 8), good:upper() .. "A", "EK" .. good, good .. ":", "zzzzzzzzz", ("z"):rep(200) }) do
        assert(C:Decode("EK", text) == nil, "a broken text was read: " .. text)
    end
    assert(C:Decode("EK", nil) == nil and C:Decode("EK", 12) == nil and C:Decode("XX", good) == nil)
    local forged = { k = r.k, n = 169, o = r.o, ts = r.ts }
    assert(not C:Valid("EK", forged) and C:Decode("EK", C:Encode(forged)) == nil, "169 steps in a day")
    assert(C:Decode("EK", C:Encode({ k = 4, n = 3, o = r.o, ts = r.ts })) == nil, "more contested steps than steps")
    assert(C:Decode("K", good) == nil, "a step of the other continent")
    assert(C:Decode("EK", C:Encode({ k = 0, n = 1, o = 14, ts = r.ts })) == nil, "a front three steps away, won by the first one")
    local lying = C:Decode("EK", good .. "v")
    assert(lying and same(lying, r) and lying.path == nil, "a false story was kept, or its step lost")
    for _ = 1, 20000 do
        local out = {}
        for i = 1, random(8, 14) do local d = random(1, 36); out[i] = ("0123456789abcdefghijklmnopqrstuvwxyz"):sub(d, d) end
        local read = C:Decode("EK", table.concat(out))
        assert(not read or C:Valid("EK", read))
    end
end

-- A pool of contradictory registers: branches of one or several stems, same seconds, same steps.
local function rivals(c)
    local out, stem = {}, grow(c, nil, random(0, 3), 0.5, 50)
    out[1] = stem
    for _ = 1, random(2, 5) do
        local r = grow(c, random() < 0.7 and stem or nil, random(1, 3), 0.5, random() < 0.5 and 1 or 500)
        out[#out + 1] = r
        if random() < 0.4 then out[#out + 1] = { k = r.k, n = r.n, o = r.o, ts = r.ts + random(-1, 1), path = r.path } end
    end
    return out
end

-- 5. One register whatever the order, short and full copies mixed. And the order is strict.
do
    wall = RELEASE + 60 * HOUR
    for _ = 1, 800 do
        local c = C.CONTINENTS[random(1, 2)]
        local set, texts = rivals(c), {}
        for _, r in ipairs(set) do
            if C:Valid(c, r) then
                texts[#texts + 1] = C:Encode(r)
                texts[#texts + 1] = C:Encode(r, true)
            end
        end
        local result
        for _ = 1, 6 do
            for i = #texts, 2, -1 do local j = random(1, i); texts[i], texts[j] = texts[j], texts[i] end
            local ours
            for _, text in ipairs(texts) do
                local r = C:Decode(c, text)
                local kept = C:Merge(c, ours, r)
                assert(not C:Better(ours, kept), "a worse register was kept")
                ours = kept
            end
            local got = ours and C:Encode(ours, true) or "none"
            assert(result == nil or result == got, "two registers from the same texts: " .. tostring(result) .. " " .. got)
            result = got
        end
        local a, b = set[random(1, #set)], set[random(1, #set)]
        if a and b then assert(not (C:Better(a, b) and C:Better(b, a))) end
    end
    -- k, then n, then the earlier date, then o: one field at a time.
    local base = { k = 2, n = 5, ts = 1000, o = 4 }
    local function with(field, value) local r = { k = 2, n = 5, ts = 1000, o = 4 }; r[field] = value; return r end
    for _, case in ipairs({ { "k", 3 }, { "n", 6 }, { "ts", 999 }, { "o", 3 }, { "path", "a" } }) do
        assert(C:Better(with(case[1], case[2]), base) and not C:Better(base, with(case[1], case[2])), "the order ignores " .. case[1])
    end
    assert(C:Better({ k = 3, n = 3, ts = 9000, o = 9 }, base), "a longer branch won alone beats a contested one")
    assert(not C:Better(base, { k = 2, n = 5, ts = 1000, o = 4 }) and not C:Better(nil, base) and C:Better(base, nil))
end

-- 6. Gossips of 8 clients with losses, then one full exchange: one register, one story.
do
    for round = 1, 200 do
        local c, ours = C.CONTINENTS[round % 2 + 1], {}
        for i = 1, 8 do ours[i] = false end
        wall = RELEASE
        for _ = 1, 25 do
            wall = wall + 1500
            local who = random(1, 8)
            local state = C:StateOf(c, ours[who] or nil, wall)
            if state.front and random() < 0.5 then
                local step = C:StepFrom(c, ours[who] or nil, pick(state), random() < 0.5 and "Horde" or "Alliance", wall, random() < 0.4)
                if step then ours[who] = step end
            elseif state.city and random() < 0.5 then
                ours[who] = assert(C:FallFrom(c, ours[who], wall, random() < 0.5))
            end
            for _ = 1, 4 do
                local from, to = random(1, 8), random(1, 8)
                local r = C:Decode(c, C:Encode(ours[from] or nil, random() < 0.3))
                if r then ours[to] = C:Merge(c, ours[to] or nil, r) or false end
            end
        end
        for _ = 1, 2 do
            for from = 1, 8 do
                for to = 1, 8 do
                    local r = C:Decode(c, C:Encode(ours[from] or nil, true))
                    if r then ours[to] = C:Merge(c, ours[to] or nil, r) or false end
                end
            end
        end
        for i = 2, 8 do
            assert(C:Encode(ours[i] or nil, true) == C:Encode(ours[1] or nil, true), "two clients, two lines")
        end
    end
end

-- 7. The life of a line through the contract: nothing won, steps, siege, the start again.
do
    fresh(RELEASE + 60)
    assert(C:Get("EK") == nil and C:Key("EK") == "arathi@" .. RELEASE and C:Token("arathi") == "000000000")
    assert(C:Pair() == ("0"):rep(18) and C:Full("EK") == "000000000" and C:Token("elwynn") == "000000000" and C:Token(nil) == "000000000")
    assert(C:State("EK") == C:State("EK"), "a table for each call")
    assert(C:AssaultFrom("arathi") == RELEASE + HOUR and C:AssaultFrom("hillsbrad") == nil and C:AssaultFrom("elwynn") == nil)
    assert(C:NextEdge() == RELEASE + HOUR)
    assert(C:Holder("tirisfal") == "Horde" and C:Holder("dun_morogh") == "Alliance" and C:Holder("arathi") == nil
        and C:Holder("elwynn") == "Alliance" and C:Holder("tanaris") == nil and C:Holder("durotar") == "Horde" and C:Holder("ashenvale") == "Alliance")
    assert(not F:IsFrontClosed("arathi") and not F:IsFrontClosed("stonetalon") and F:IsFrontClosed("hillsbrad") and F:IsFrontClosed("elwynn"))
    assert(F:GetClosedTag("arathi") == "" and F:GetClosedTag("tirisfal"):find("(held: Horde)", 1, true)
        and F:GetClosedTag("elwynn"):find("(held: Alliance)", 1, true) and F:GetClosedTag("tanaris"):find("(closed)", 1, true))
    assert(F:GetOpenFrontId() == "arathi" and F:GetOpenFrontId("K") == "stonetalon")
    here = "K"
    assert(F:GetOpenFrontId() == "stonetalon")
    here = nil
    assert(next(OverlordDB) == "config" and next(OverlordDB, "config") == nil, "reading wrote in the save")
    -- Too early, by a second; then the capital of the open front only.
    assert(C:Win("arathi", "Horde", RELEASE + HOUR - 1) == nil and C:Win("loch_modan", "Horde", RELEASE + HOUR) == nil)
    wall = RELEASE + HOUR
    assert(C:NextEdge() == RELEASE + WEEK)
    turns = 0
    local r = C:Win("arathi", "Horde", wall)
    assert(r and r == C:Get("EK") and turns == 0 and r.n == 1 and r.k == 0, "the win is not kept, or turns too early")
    assert(C:Win("arathi", "Horde", wall) == nil, "the same front was won twice")
    assert(C:State("EK").front == "loch_modan" and C:State("EK").other == "riverglades" and C:Key("EK") == "loch_modan+riverglades@" .. wall and C:Token("arathi") == C:Encode(r)
        and C:Token("tirisfal") == C:Token("arathi") and C:Pair() == C:Encode(r) .. "000000000")
    assert(C:Holder("arathi") == "Horde" and F:IsFrontClosed("arathi"))
    -- The opening second itself does not count; a capital counts only at home.
    assert(F:IsFactDateOpen("loch_modan", wall) == false and F:IsFactDateOpen("loch_modan", wall + 1) == true
        and F:IsFactDateOpen("arathi", wall - 5) == false and F:IsFactDateOpen("elwynn", wall) == false)
    assert(F:IsRemoteFactOpen("loch_modan", wall + 1, wall + 1) and not F:IsRemoteFactOpen("loch_modan", wall, wall + 1))
    for _, front in pairs(F.Registry) do
        local point
        for _, zone in ipairs(front.zones) do if not zone.isCapital then point = zone.id end end
        assert(F:IsEntryOpen(front.hordeCapitalId, "Horde", RELEASE) == true and F:IsEntryOpen(front.hordeCapitalId, nil, 0) == true)
        assert(F:IsEntryOpen(front.hordeCapitalId, "Alliance", wall + 5) == false and F:IsEntryOpen(front.hordeCapitalId, "Alliance", RELEASE) == false
            and F:IsEntryOpen(front.allianceCapitalId, "Alliance", wall + 5) == false, "a capital is not at its week's start: " .. front.id)
        assert(F:IsEntryOpen(point, "Horde", wall + 5) == (front.id == "loch_modan" or front.id == "riverglades" or front.id == "stonetalon"), "a point of " .. front.id)
    end
    -- Contested: an enemy's register heard less than 30 min ago.
    wall = wall + HOUR
    C:NoteEnemyHeard()
    clock = clock + C.CONTESTED_SEC - 1
    assert(C:Win("loch_modan", "Horde", wall).k == 1)
    clock = clock + 1
    wall = wall + HOUR + 5
    r = C:Win("dun_morogh", "Horde", wall)
    assert(r.k == 1 and r.n == 3)
    -- The siege, by the clock alone.
    local city, side, from, to = C:Siege("EK")
    assert(city == 1455 and side == "Alliance" and from == wall and to == wall + HOUR and C:Siege("K") == nil)
    assert(C:Key("EK") == "1455@" .. wall and C:NextEdge() == to and C:AssaultFrom("dun_morogh") == nil)
    for _, id in ipairs(C:Roads("EK")[1].fronts) do assert(F:IsFrontClosed(id) and C:Holder(id) == "Horde") end
    for _, id in ipairs({ "riverglades", "redridge", "elwynn" }) do assert(F:IsFrontClosed(id) and C:Holder(id) == "Alliance", "the road not taken is theirs") end
    assert(F:GetOpenFrontId("EK") == nil and F:IsFactDateOpen("arathi", wall + 10) == false and not F:IsFrontClosed("stonetalon"))
    local back, held, orThere = C:AfterSiege("EK")
    assert(back == "arathi" and held == "loch_modan" and orThere == "riverglades" and C:AfterSiege("K") == nil and C:FallenCity("EK") == nil)
    local saved, atGate = OverlordDB.campaignLine, C:Full("EK")
    assert(C:Fall("EK", from - 1) == nil and C:Fall("EK", to) == nil and C:Fall("K", wall) == nil and C:Full("EK") == atGate)
    -- The leader is slain: the siege ends at once, the line starts again from the middle, for the one who
    -- saw it as for the one who hears its nine characters, even after he thought the city had held.
    OverlordDB.campaignLine = nil
    assert(C:Hear("EK", atGate) == "ahead")
    wall = to - 60
    local fall = assert(C:Fall("EK", wall))
    assert(fall.n == 4 and fall.k == 1 and fall.ts == wall and C:Siege("EK") == nil and C:State("EK").front == "arathi"
        and C:State("EK").openedAt == wall and C:AssaultFrom("arathi") == wall + HOUR and C:Fall("EK", wall) == nil)
    assert(C:FallenCity("EK") == 1455 and select(2, C:FallenCity("EK")) == wall and C:FallenCity("K") == nil)
    assert(select(2, C:SiegeOf("EK")) == from and select(3, C:SiegeOf("EK")) == to)
    assert(C:Victories()[1].frontId == "dun_morogh" and C:Victories()[1].fell == true and C:Victories()[1].fellAt == wall
        and #C:Victories() == 3 and select(2, C:Counts()) == 3, "a fall is no front won")
    local told, whole = C:Encode(fall), C:Full("EK")
    OverlordDB.campaignLine = nil
    C:Hear("EK", atGate)
    wall = to + 600
    assert(C:State("EK").front == "loch_modan" and C:Hear("EK", told) == "ahead" and C:State("EK").front == "arathi" and C:Full("EK") == whole)
    -- Who never knew the step before: the city all the same.
    OverlordDB.campaignLine = nil
    assert(C:Hear("EK", told) == "ahead" and C:SiegeOf("EK") == 1455 and select(3, C:SiegeOf("EK")) > fall.ts)
    OverlordDB.campaignLine, wall = saved, to - 1
    assert(C:Siege("EK"))
    -- The city held out its hour: one front back, by the clock alone.
    wall = to
    assert(C:Siege("EK") == nil and C:State("EK").front == "loch_modan" and C:State("EK").openedAt == to and C:State("EK").n == 4
        and C:AssaultFrom("loch_modan") == to + HOUR and C:Holder("dun_morogh") == "Alliance" and C:Holder("arathi") == "Horde")
    wall = to - 1
    assert(C:Siege("EK"), "a clock put back kept the end of the siege")
    wall = to + HOUR
    assert(C:Win("loch_modan", "Alliance", wall).n == 5 and C:State("EK").front == "arathi")
    C:Win("stonetalon", "Alliance", wall + 1)
    -- The bar and the list: newest first.
    local ally, horde = C:Counts()
    assert(ally == 2 and horde == 3 and select(2, Overlord:GetDominationVictoryCounts()) == 3)
    local list, names = C:Victories(), {}
    for i, win in ipairs(list) do names[i] = win.frontId .. win.faction:sub(1, 1); assert(win.victoryTs) end
    assert(list[3].fell == false and list[2].fell == nil)
    assert(table.concat(names, " ") == "stonetalonA loch_modanA dun_moroghH loch_modanH arathiH", table.concat(names, " "))
    assert(C:Victories() == list and Overlord:GetDominationVictoryList() == list, "the list is built at each call")
end

-- 8. Hear: the word, the turn, the story, the silence.
do
    fresh(RELEASE + 20 * HOUR)
    local one = C:StepFrom("EK", nil, "arathi", "Horde", RELEASE + HOUR, false)
    local two = C:StepFrom("EK", one, "loch_modan", "Alliance", RELEASE + 2 * HOUR, false)
    local three = C:StepFrom("EK", two, "arathi", "Alliance", RELEASE + 3 * HOUR, false)
    turns, redraws, Overlord.Relay.changed, Overlord.Sync._lastAcceptedZaPayload = 0, 0, 0, "x"
    local zeros = "000000000"
    assert(C:Hear("EK", zeros) == "same" and C:Hear("EK", "nonsense") == nil and C:Hear("EK", nil) == nil and C:Hear("XX", zeros) == nil)
    assert(next(OverlordDB, "config") == nil and next(OverlordDB) == "config", "a text that says nothing wrote in the save")
    assert(C:Hear("EK", C:Encode(two)) == "ahead" and turns == 1 and Overlord.Relay.changed == 1 and Overlord.Sync._lastAcceptedZaPayload == nil)
    assert(C:Get("EK").path == nil and select(1, C:Counts()) == 0)
    -- Its short token again is the same step; its story is stored and moves nothing.
    assert(C:Hear("EK", C:Encode(two)) == "same" and redraws == 0)
    assert(C:HasNewsFor("EK", zeros) and C:HasNewsFor("EK", C:Encode(one, true)) and not C:HasNewsFor("EK", C:Encode(two)))
    assert(C:Hear("EK", C:Encode(two, true)) == "same" and redraws == 1 and turns == 1 and Overlord.Relay.changed == 1)
    assert(C:Hear("EK", C:Encode(two)) == "same" and C:Hear("EK", C:Encode(two, true)) == "same" and redraws == 1)
    assert(C:HasNewsFor("EK", C:Encode(two)) and not C:HasNewsFor("EK", C:Encode(two, true)) and not C:HasNewsFor("K", zeros))
    assert(C:Full("EK") == C:Encode(two, true) and select(2, C:Counts()) == 1)
    assert(C:Hear("EK", C:Encode(one, true)) == "behind" and C:Hear("EK", zeros) == "behind" and turns == 1)
    -- The next step by its short token: the story goes on by itself. Dates: only the ones we heard.
    assert(C:Hear("EK", C:Encode(three)) == "ahead" and C:Get("EK").path == three.path and turns == 2)
    local list = C:Victories()
    assert(#list == 3 and list[1].victoryTs == three.ts and list[2].victoryTs == two.ts and list[3].victoryTs == nil)
    -- A better step without its story: the bar keeps the last one known.
    local other = { k = 3, n = 3, o = three.o, ts = three.ts + 5 }
    assert(C:Hear("EK", C:Encode(other)) == "ahead" and #C:Victories() == 3)
    -- A branch that was not ours takes the place: the dates of our steps are not its steps'.
    local first = C:StepFrom("EK", nil, "arathi", "Alliance", RELEASE + 5 * HOUR, true)
    local rival = C:StepFrom("EK", first, "hillsbrad", "Alliance", RELEASE + 7 * HOUR, true)
    fresh(RELEASE + 20 * HOUR)
    assert(C:Hear("EK", C:Encode(two, true)) == "ahead" and C:Hear("EK", C:Encode(three)) == "ahead")
    assert(C:Hear("EK", C:Encode(rival, true)) == "ahead")
    list = C:Victories()
    local dates = OverlordDB.campaignLine.global.dates.EK
    assert(#list == 2 and list[1].victoryTs == rival.ts and list[2].faction == "Alliance" and list[2].victoryTs == nil
        and dates[2] == rival.ts and dates[1] == nil and dates[3] == nil, "a date of the other branch was kept")
    C:Hear("EK", C:Encode(other))
    -- Pairs.
    local k = C:StepFrom("K", nil, "stonetalon", "Horde", RELEASE + HOUR, false)
    assert(C:HearPair(C:Encode(one), C:Encode(k)) == "ahead" and C:HearPair(zeros, C:Encode(k)) == "behind"
        and C:HearPair(C:Encode(other), C:Encode(k)) == "same")
    assert(C:Pair() == C:Encode(other) .. C:Encode(k))
    -- An enemy is noted by what can be read, a zero included.
    fresh(RELEASE + 20 * HOUR)
    C:Hear("EK", "nonsense", true)
    assert(C:Win("arathi", "Horde", wall - 8 * HOUR).k == 0)
    C:Hear("K", zeros, true)
    assert(C:Win("loch_modan", "Horde", wall - 7 * HOUR).k == 1)
    -- In an instance: nothing.
    Overlord.InstanceSuspended = true
    assert(C:Hear("EK", C:Encode(other)) == nil and C:Get("EK").n == 2)
    Overlord.InstanceSuspended = false
end

-- 9. Not known (guessed week, ruleset on hold or wrong): nothing read, written, taken or wiped.
do
    fresh(RELEASE + 20 * HOUR)
    local one = C:StepFrom("EK", nil, "arathi", "Horde", RELEASE + HOUR, false)
    local two = C:StepFrom("EK", one, "loch_modan", "Horde", RELEASE + 2 * HOUR, false)
    assert(C:Hear("EK", C:Encode(one, true)) == "ahead")
    local row = OverlordDB.campaignLine.global
    local function unknown(why)
        assert(C:State("EK") == nil and C:Get("EK") == nil and C:Key("EK") == nil and C:Siege("EK") == nil and C:NextEdge() == 0
            and C:Token("arathi") == "000000000" and C:Pair() == ("0"):rep(18) and C:AssaultFrom("arathi") == nil, why)
        assert(C:Hear("EK", C:Encode(two)) == nil and C:Win("loch_modan", "Horde", wall) == nil and C:TakeNews("EK") == nil, why)
        assert(F:IsFrontClosed("loch_modan") and F:IsFactDateOpen("loch_modan", wall) == nil and F:GetOpenFrontId("EK") == nil
            and F:GetClosedTag("arathi") == "" and F:IsEntryOpen("dm_gates", "Horde", wall) == nil
            and F:IsEntryOpen("dm_gates", "Alliance", RELEASE) == true, why)
        assert(OverlordDB.campaignLine.global == row and row.EK.n == 1, why .. ": the save was touched")
    end
    guessed = true; unknown("guessed week"); guessed = false
    Overlord.RulesetHold = true; unknown("hold"); Overlord.RulesetHold = nil
    Overlord.RulesetMismatch = true; unknown("wrong ruleset"); Overlord.RulesetMismatch = nil
    assert(C:State("EK").front == "loch_modan" and C:Get("EK").n == 1)
    -- One line per ruleset.
    pool = "pve"
    assert(C:Get("EK") == nil and C:State("EK").front == "arathi" and C:Counts() == 0 and select(2, C:Counts()) == 0, "a ruleset reads another one's line")
    pool = "global"
    assert(C:Get("EK").n == 1 and select(2, C:Counts()) == 1)
    -- Other rules, another week: an empty row, replaced only when something is kept.
    row.rules = 99
    assert(C:Get("EK") == nil and OverlordDB.campaignLine.global == row)
    row.rules = C.RULES
    assert(C:Get("EK").n == 1)
    start, wall = RELEASE + 2 * WEEK, RELEASE + 2 * WEEK + 2 * HOUR
    assert(C:Get("EK") == nil and C:State("EK").front == "arathi" and #C:Victories() == 0 and OverlordDB.campaignLine.global == row)
    assert(C:Win("arathi", "Alliance", wall) and OverlordDB.campaignLine.global ~= row and OverlordDB.campaignLine.global.week == start)
    start = RELEASE
    -- A save is read like a message: impossible steps are not believed, a false story is dropped.
    fresh(RELEASE + 20 * HOUR)
    for _, bad in ipairs({ { k = 0, n = 90, o = 5, ts = wall - 10 }, { k = 0, n = 1, o = 5, ts = wall + 600 }, { k = 0, n = 1, o = 14, ts = wall }, "text", { n = 1 } }) do
        OverlordDB.campaignLine = { global = { rules = C.RULES, week = RELEASE, EK = bad } }
        assert(C:Get("EK") == nil and C:State("EK").front == "arathi", "an impossible save was believed")
        assert(C:Hear("EK", C:Encode(one, true)) == "ahead" and C:Get("EK").n == 1)
    end
    OverlordDB.campaignLine = { global = { rules = C.RULES, week = RELEASE, EK = { k = 0, n = 1, o = one.o, ts = one.ts, path = "0" } } }
    assert(C:Get("EK").n == 1 and C:Get("EK").path == nil)
end

-- 10. What is still to be said: once per register, across /reload; the line corrected; the siege over.
do
    fresh(RELEASE + 3 * HOUR)
    assert(C:TakeNews("EK") == nil and next(OverlordDB, "config") == nil)
    local function reload() -- a fresh copy of the saved tables, as SavedVariables gives
        local function copy(t) local out = {}; for k, v in pairs(t) do out[k] = type(v) == "table" and copy(v) or v end return out end
        OverlordDB = copy(OverlordDB)
    end
    local one = C:StepFrom("K", nil, "stonetalon", "Horde", RELEASE + HOUR, false)
    local other = C:StepFrom("K", nil, "stonetalon", "Horde", RELEASE + HOUR - 0, true)
    C:Hear("K", C:Encode(one))
    local kind, age, frontId, winner, city = C:TakeNews("K")
    assert(kind == "won" and age == 2 * HOUR and frontId == "stonetalon" and winner == "Horde" and city == nil and C:TakeNews("K") == nil)
    reload()
    assert(C:Get("K").n == 1 and C:TakeNews("K") == nil, "a step is said again after /reload")
    -- The same win by another capturer: silent. Another winner at the same step: corrected.
    assert(C:Hear("K", C:Encode(other)) == "ahead" and C:TakeNews("K") == nil)
    local lost = C:StepFrom("K", nil, "stonetalon", "Alliance", RELEASE + HOUR - 0, true)
    lost.k, lost.ts = 1, other.ts
    assert(C:Better(lost, other) and C:Hear("K", C:Encode(lost)) == "ahead")
    assert(C:TakeNews("K") == "fixed" and C:TakeNews("K") == nil)
    -- The last front, its siege, its end; heard late, both are told one after the other.
    fresh(RELEASE + 4 * HOUR)
    local two = C:StepFrom("K", C:StepFrom("K", one, "ashenvale", "Horde", RELEASE + 2 * HOUR, false), "darkshore", "Horde", RELEASE + 3 * HOUR, false)
    C:Hear("K", C:Encode(two, true))
    kind, age, frontId, winner, city = C:TakeNews("K")
    assert(kind == "won" and frontId == "darkshore" and city == 1457)
    kind, age, frontId, winner, city = C:TakeNews("K")
    assert(kind == "over" and age == 0 and city == 1457 and winner == "Horde" and C:TakeNews("K") == nil)
    fresh(RELEASE + 4 * HOUR - 1)
    C:Hear("K", C:Encode(two, true))
    assert(C:TakeNews("K") == "won" and C:TakeNews("K") == nil)
    reload()
    wall = wall + 30
    assert(C:TakeNews("K") == "over" and C:TakeNews("K") == nil)
    reload()
    assert(C:TakeNews("K") == nil)
    -- Its leader slain, even heard after the end was told: once. Told by another witness: silent.
    local fall = C:FallFrom("K", two, two.ts + 1800, false)
    C:Hear("K", C:Encode(fall))
    kind, age, frontId, winner, city = C:TakeNews("K")
    assert(kind == "fallen" and age == wall - fall.ts and frontId == "darkshore" and winner == "Horde" and city == 1457 and C:TakeNews("K") == nil)
    assert(C:Hear("K", C:Encode(C:FallFrom("K", two, fall.ts - 2, false))) == "ahead" and C:TakeNews("K") == nil)
    reload()
    assert(C:TakeNews("K") == nil)
end

-- 11. The seam of the older tests: every front open, no date refused. And the calendar day stays.
do
    fresh(RELEASE + 26 * HOUR)
    local serial, ends = F:GetDayTurn()
    assert(serial == 365 * 7 + 1 and ends == RELEASE + 48 * HOUR)
    Overlord.InActiveFront, F.activeFrontId = true, "arathi"
    assert(F:IsFeaturedFrontActive() == true)
    F.activeFrontId = "stonetalon"
    assert(F:IsFeaturedFrontActive() == true)
    F.activeFrontId = "elwynn"
    assert(F:IsFeaturedFrontActive() == false)
    F.CAMPAIGN = false
    assert(not F:IsFrontClosed("elwynn") and F:IsFactDateOpen("elwynn", 5) and F:IsEntryOpen("dm_gates", "Horde", 5)
        and F:GetClosedTag("elwynn") == "" and F:GetOpenFrontId() == nil and F:GetDayTurn() == nil)
    F.CAMPAIGN = true
end
-- 12. The fork: both fronts are open, the first one won is the next step and closes the other.
do
    local function open() local s = C:State("EK") return (s.front or s.city) .. (s.other and "+" .. s.other or "") end
    local function win(front, side) wall = wall + HOUR + 1 return C:Win(front, side, wall) end
    fresh(RELEASE)
    assert(win("arathi", "Horde") and open() == "loch_modan+riverglades")
    local opened = wall
    assert(not F:IsFrontClosed("loch_modan") and not F:IsFrontClosed("riverglades") and F:IsFrontClosed("redridge") and F:IsFrontClosed("dun_morogh"))
    assert(C:AssaultFrom("loch_modan") == opened + HOUR and C:AssaultFrom("riverglades") == opened + HOUR and C:NextEdge() == opened + HOUR)
    assert(C:Holder("loch_modan") == nil and C:Holder("riverglades") == nil and C:Holder("arathi") == "Horde" and C:Holder("redridge") == "Alliance" and C:Holder("dun_morogh") == "Alliance")
    -- The one we stood on last is "the open front"; away from both, the first.
    F.activeFrontId = "riverglades" assert(F:GetOpenFrontId("EK") == "riverglades")
    F.activeFrontId = "stonetalon" assert(F:GetOpenFrontId("EK") == "loch_modan")
    local from = C:Get("EK")
    -- Both won within seconds by two clients apart: the same one for everybody, whatever is heard first.
    local a = C:StepFrom("EK", from, "riverglades", "Horde", opened + HOUR + 5, false)
    local b = C:StepFrom("EK", from, "loch_modan", "Alliance", opened + HOUR + 9, false)
    wall = opened + HOUR + 30
    local saved = OverlordDB
    for _, order in ipairs({ { a, b }, { b, a } }) do
        OverlordDB = { config = {} }
        C:Hear("EK", C:Encode(from, true))
        C:Hear("EK", C:Encode(order[1])) C:Hear("EK", C:Encode(order[2]))
        assert(C:State("EK").front == "redridge" and C:State("EK").openedAt == a.ts, "two fronts for two clients")
        C:Hear("EK", C:Encode(a, true)) assert(C:Get("EK").path == a.path)
    end
    -- To Stormwind, and the two ends of its siege.
    assert(open() == "redridge" and C:Holder("loch_modan") == "Alliance" and C:Holder("riverglades") == "Horde" and C:Holder("elwynn") == "Alliance")
    assert(win("redridge", "Horde") and open() == "elwynn" and C:IsLastGate("elwynn", F:GetFront("elwynn").allianceCapitalId))
    assert(win("elwynn", "Horde") and C:Siege("EK") == 1453 and C:Ahead("EK") == "Horde")
    assert(C:Holder("loch_modan") == "Alliance" and C:Holder("dun_morogh") == "Alliance" and C:Holder("elwynn") == "Horde" and C:Holder("arathi") == "Horde")
    local _, held, orThere = C:AfterSiege("EK")
    assert(held == "loch_modan" and orThere == "riverglades")
    wall = wall + HOUR assert(open() == "loch_modan+riverglades" and C:Ahead("EK") == "Horde", "a city that holds gives the choice back")
    -- The other way this time; its story holds both.
    assert(win("loch_modan", "Horde") and open() == "dun_morogh" and win("dun_morogh", "Horde") and C:Siege("EK") == 1455)
    local fall = C:Fall("EK", wall + 60) wall = wall + 60
    assert(fall and open() == "arathi" and C:FallenCity("EK") == 1455 and C:Ahead("EK") == nil)
    local told = {}
    for i, won in ipairs(C:Victories()) do told[i] = won.frontId:sub(1, 2) .. won.faction:sub(1, 1) .. (won.fell == nil and "" or won.fell and "!" or "-") end
    assert(table.concat(told, " ") == "duH! loH elH- reH riH arH", table.concat(told, " "))
    -- Lost at the fork: back to Arathi, whichever it was.
    for _, id in ipairs({ "loch_modan", "riverglades" }) do
        assert(win("arathi", "Horde") and win(id, "Alliance") and open() == "arathi", id)
    end
    -- One step back from further: that road alone.
    assert(win("arathi", "Horde") and win("riverglades", "Horde") and win("redridge", "Alliance") and open() == "riverglades" and F:IsFrontClosed("loch_modan"))
    assert(win("riverglades", "Alliance") and open() == "arathi")
    local front, other, city = C:Leads("arathi", "Horde")
    assert(front == "loch_modan" and other == "riverglades" and city == nil and C:Leads("arathi", "Alliance") == "hillsbrad")
    assert(select(3, C:Leads("elwynn", "Horde")) == 1453 and select(3, C:Leads("tirisfal", "Alliance")) == 1458 and C:Leads("tanaris", "Horde") == nil)
    assert(C:Won("EK", C:Get("EK")) == "riverglades" and select(2, C:Won("EK", C:Get("EK"))) == "Alliance" and C:Won("EK", fall) == nil)
    OverlordDB = saved
end
-- 13. The campaign window lays the roads out: what they share once, then a row for each.
do
    fresh(RELEASE)
    wall = wall + HOUR + 1
    assert(C:Win("arathi", "Horde", wall))
    assert(loadfile("CampaignUI.lua"))()
    local function row(c)
        local tiles, state, wide, rows, fork = Overlord.CampaignUI:Road(c)
        local out, right = {}, 0
        for i, d in ipairs(tiles) do
            out[i] = (d.row or "") .. (d.city or d.frontId) .. (d.open and "*" or d.next and "+" or "")
            right = math.max(right, d.x + (d.city and 68 or 104))
        end
        assert(right == wide and state and (rows > 1) == (fork ~= nil), c .. ": the width of the roads")
        return table.concat(out, " ")
    end
    assert(row("EK") == "1458 tirisfal hillsbrad arathi+ 1loch_modan* 1dun_morogh+ 11455 2riverglades* 2redridge+ 2elwynn 21453", row("EK"))
    assert(row("K") == "1454 durotar barrens+ stonetalon* ashenvale+ darkshore 1457", row("K"))
    local side, first, second = C:OpensAfter("arathi")
    assert(side == "Alliance" and first == "loch_modan" and second == "riverglades")
    side, first, second = C:OpensAfter("elwynn")
    assert(side == "Horde" and first == "redridge" and second == nil and C:OpensAfter("loch_modan") == nil and C:OpensAfter("tanaris") == nil)
    wall = wall + HOUR + 1
    assert(C:Win("riverglades", "Horde", wall))
    side, first, second = C:OpensAfter("arathi")
    assert(side == "Alliance" and first == "riverglades" and second == nil, "the road not taken does not open Arathi")
    side, first, second = C:OpensAfter("loch_modan")
    assert(side == "Horde" and first == "arathi" and second == nil)
end
print("Forever campaign core: lines, golden tokens, random weeks, orders, gossips, register, save, news OK")
