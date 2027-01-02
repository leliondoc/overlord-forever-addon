-- 3.0.0: the bar of the honorable kills of the fight of the moment, one per continent (KillBar.lua): what is
-- counted, what rides on the kill totals, what is refused, the catch-up between neighbours.
assert(loadfile("tests/forever_beta_integration.test.lua"))()
assert(loadfile("SideLocales.lua"))()
assert(loadfile("SideBoards.lua"))()
assert(loadfile("KillBar.lua"))()
local bar, SB, sync = Overlord.KillBar, Overlord.SideBoards, Overlord.Sync
-- serial: the step of the Eastern Kingdoms; kStep: of Kalimdor; here: where we stand.
local serial, kStep, here, onFront = 10, 3, "EK", true
Overlord.Fronts = Overlord.Fronts or {}
Overlord.Fronts.CAMPAIGN = true
Overlord.Campaign = {
    State = function(_, c) local n = c == "K" and kStep or serial return serial and { n = n, front = "front" } or nil end,
    Key = function(_, c) return serial and (c == "K" and "k@" .. kStep or "ek@" .. serial) or nil end,
}
Overlord.GetPlayerContinent = function() return here end
local function fights() local data = bar:Data() return bar:AskBody():match("^([^:]+):") end
Overlord.Fronts.IsFeaturedFrontActive = function() return onFront end
Overlord.PlayerFaction, Overlord.InstanceSuspended = "Horde", false
OverlordDB = {}
local me = sync:GetPlayerFullName()
local function fresh() OverlordDB, bar.data = {}, nil end
local function totals(c) local a, h = bar:Totals(c or "EK") return a, h end

-- 1. Our own kills: on the front of the day only, never in an instance nor on an unknown day.
bar:NoteOwn(1) bar:NoteOwn(2)
local a, h = totals()
assert(a == 0 and h == 3, "own kills: " .. a .. "/" .. h)
onFront = false bar:NoteOwn(1)
onFront, Overlord.InstanceSuspended = true, true bar:NoteOwn(1)
Overlord.InstanceSuspended = false
assert(select(2, totals()) == 3, "a kill off the front, or in an instance, was counted")
-- The other continent has its own count, and a place on none of them has none.
here = "K" bar:NoteOwn(4)
here = nil bar:NoteOwn(9)
here = "EK"
assert(select(2, totals()) == 3 and select(2, totals("K")) == 4, "the two continents are mixed")
serial = nil
bar:NoteOwn(1)
assert(bar:Totals() == nil and bar:AskBody() == nil and bar:AnswerBody("00000000:2:3") == nil and bar:TakeBody("00000000:0:") == 300,
    "an unknown day has a bar")
assert(bar:Stamp("x:y:5:z") == "x:y:5:z", "an unknown day stamps")
serial = 10

-- 2. The token on our kill total, and what a receiver reads: every kind of place, the limits.
local WEEK = 1789527600
for _, place in ipairs({ "", "elwynn_goldshire", "@elwynn", "#1411" }) do
    local plain = assert(sync:BuildKillBroadcastPayload(me, place, 40, "PRIEST", "Horde", WEEK, "", "enus", 0, WEEK, 60))
    local stamped = bar:Stamp(plain)
    assert(#stamped == #plain + 5, "no token on a kill total: " .. stamped)
    local fields = { strsplit(":", stamped) }
    local clean, token = bar.Split(fields[2])
    assert(clean == place and #token == 4, "the place is lost: " .. tostring(clean))
    fields[2] = clean
    assert(table.concat(fields, ":") == plain, "the token moved another field")
end
assert(select(2, bar.Split("elwynn_goldshire")) == nil and bar.Split(nil) == nil)
do
    -- Too long for the token: the total leaves without it. Never above the total.
    local long = me .. ":" .. string.rep("p", 200) .. ":40:" .. string.rep("q", 30)
    assert(bar:Stamp(long) == long and #long < 250, "a token pushed a kill total past its size")
    assert(bar:TokenFor(me, "Horde", 9):sub(1, 1) ~= "0", "fixture")
    bar:NoteOwn(1) -- (the fight he was last in rides)
    local token = bar:TokenFor(me, "Horde", 2)
    fresh()
    assert(bar:TakeToken(token, me, "Horde", 2) and select(2, totals()) == 2, "a count above the total was sent as it is")
end

-- 3. Merge: any order, any repeats, the same table; the sums are the ones of a full count.
do
    local rows, letters = {}, "abcdefghijklmnopqrstuvwxyz"
    for i = 1, 500 do
        local n = (i * 7) % 130
        local name = "Player " .. letters:sub(n % 26 + 1, n % 26 + 1):upper() .. letters:sub(math.floor(n / 26) + 1, math.floor(n / 26) + 1)
        rows[i] = { name = name, side = n % 2 == 0 and "Alliance" or "Horde", count = (i * 37) % 90 + 1 }
    end
    local function run(order)
        fresh()
        for _, i in ipairs(order) do
            local r = rows[i]
            local day = bar.TokenFor
            local keep = bar.data
            -- (The token as the player's own client writes it.)
            local other = { killBar = nil }
            local mine, data = OverlordDB, keep
            OverlordDB, bar.data = other, nil
            local real = sync.GetPlayerFullName
            sync.GetPlayerFullName = function() return r.name end
            Overlord.PlayerFaction = r.side
            bar:NoteOwn(r.count)
            local token = day(bar, r.name, r.side, 9999)
            sync.GetPlayerFullName, Overlord.PlayerFaction = real, "Horde"
            OverlordDB, bar.data = mine, data
            bar:TakeToken(token, r.name, r.side, 9999)
        end
        local copy, sa, sh = {}, 0, 0
        for key, count in pairs(bar:Data().rows) do
            copy[key] = count
            if key % 2 == 0 then sa = sa + count else sh = sh + count end
        end
        local ta, th = totals()
        assert(ta == sa and th == sh, "the running sums left the table")
        return copy, ta, th
    end
    local up, down, mixed = {}, {}, {}
    for i = 1, 500 do up[i], down[i], mixed[i] = i, 501 - i, (i * 211) % 500 + 1 end
    for i = 1, 500 do mixed[500 + i] = i end
    local first, a1, h1 = run(up)
    for _, order in ipairs({ down, mixed }) do
        local again, a2, h2 = run(order)
        assert(a1 == a2 and h1 == h2, "the order of the messages changed the bar")
        for key, count in pairs(first) do assert(again[key] == count) end
    end
    assert(a1 > 0 and h1 > 0)
end

-- 4. Refused: another day, a count above the total or out of reach, a broken token, the wrong side.
do
    fresh()
    bar:NoteOwn(50)
    local token = bar:TokenFor(me, "Horde", 50)
    fresh()
    assert(not bar:TakeToken(token, me, "Horde", 49), "a count above the player's total")
    assert(not bar:TakeToken(token, me, "Alliance", 50), "a count of the other side")
    assert(not bar:TakeToken("a!bc", me, "Horde", 50) and not bar:TakeToken("abc", me, "Horde", 50) and not bar:TakeToken(nil, me, "Horde", 50))
    serial = 11
    assert(not bar:TakeToken(token, me, "Horde", 50), "a count of the front before was taken")
    serial = 10
    assert(bar:TakeToken(token, me, "Horde", 50) and not bar:TakeToken(token, me, "Horde", 50), "taken once, taught once")
    -- (In the board's rows: a count out of reach.)
    local before = select(2, totals())
    bar:TakeBody(fights() .. ":0:0001__X")
    assert(select(2, totals()) == before and bar.stats.refused == 1, "a count out of reach was taken")
    for _, body in ipairs({ fights() .. ":0:123456", fights() .. ":9:", "zzzzzzzz:0:0001005", "", "x" }) do assert(bar:TakeBody(body) == 300) end
    assert(select(2, totals()) == before)
end

-- 5. The turn: the table and its save are emptied; the save of another day is not read.
do
    local held = select(2, totals())
    assert(held == 50)
    here = "K" bar:NoteOwn(6) here = "EK"
    serial = 11
    local ta, th, fight = bar:Totals("EK")
    assert(ta == 0 and th == 0 and fight == "ek@11", "the kills of the front before stayed on the bar")
    assert(select(2, totals("K")) == 6, "a front that moves emptied the other continent")
    for _, saved in pairs(OverlordDB.killBar) do
        local n = 0
        for _ in pairs(saved.rows) do n = n + 1 end
        assert(saved.EK == "ek@11" and n == 1, "old rows stay in the save")
    end
    -- A reload in the same day keeps it; a damaged row goes alone.
    bar:NoteOwn(7)
    local rows = bar:Data().rows
    rows.bad, rows[-3], rows[4.5], rows[12] = 5, 5, 5, "x"
    bar.data = nil
    assert(select(2, totals()) == 7 and rows.bad == nil and rows[12] == nil, "a damaged save")
    -- The save of 2.12 (one count per day) is not read.
    bar.data = nil
    for pool in pairs(OverlordDB.killBar) do OverlordDB.killBar[pool] = { day = 2570, rows = { [6] = 9 } } end
    assert(select(2, totals()) == 0 and totals() == 0, "the count of a day was read as the one of a front")
    serial = 10
end

-- 6. The catch-up: four clients with different tables end equal, whatever pair speaks, answers cut
-- short included; what is known costs an empty answer.
do
    local clients = {}
    for c = 1, 4 do
        fresh()
        local data = bar:Data()
        for i = 1, 600 do if (i * c) % 5 < 2 or i % 4 == c - 1 then
            local side = i % 2
            data.rows[(i * 9973) % 16777216 * 4 + i % 3 % 2 * 2 + side] = (i * c) % 40 + 1
        end end
        bar.data = nil
        clients[c] = { db = OverlordDB }
    end
    local function use(c) OverlordDB, bar.data = clients[c].db, clients[c].data bar:Data() clients[c].data = bar.data end
    local mine = (function() use(1) return fights() end)()
    local most, cut = 0, 0
    local function pull(from, to)
        local seen
        for _ = 1, 40 do
            use(from)
            local ask = bar:AskBody()
            assert(#ask <= 200, "a question of " .. #ask .. " bytes")
            use(to)
            local answer = assert(bar:AnswerBody(ask), "no answer")
            most = math.max(most, #answer)
            use(from)
            local wait = bar:TakeBody(answer)
            if answer:match("^[%w_-]+:1:") then cut = cut + 1 end
            seen = wait
            if not answer:match("^[%w_-]+:1:") then break end
        end
        return seen
    end
    for round = 1, 3 do for c = 1, 4 do pull(c, c % 4 + 1) end end
    local truthA, truthH
    for c = 1, 4 do
        use(c)
        local ta, th = totals()
        local ka, kh = totals("K")
        ta, th = ta + ka * 1e6, th + kh * 1e6
        truthA, truthH = truthA or ta, truthH or th
        assert(ta == truthA and th == truthH, "client " .. c .. " shows another bar")
    end
    assert(most <= bar.ANSWER_BYTES + 12 and cut > 0, "answers: " .. most .. " bytes, " .. cut .. " cut")
    use(1)
    local ask = bar:AskBody()
    use(2)
    assert(bar:AnswerBody(ask) == mine .. ":0:", "equal tables sent rows")
    -- A neighbour one front behind on one continent still gets the other one, and nothing of the first.
    do
        use(3)
        bar:Data().rows[4 * 77 + 2], bar:Data().rows[4 * 78] = 9, 9
        serial = 11
        use(1)
        bar:AnswerBody(bar:AskBody())
        local answer = nil
        local late = bar:AskBody()
        serial = 10
        use(3)
        bar:Data().rows[4 * 77 + 2], bar:Data().rows[4 * 78] = 9, 9
        answer = bar:AnswerBody(late)
        assert(answer:sub(1, 8) == mine and #answer > 11, "a neighbour one front behind got nothing")
        serial = 11
        use(1)
        bar:TakeBody(answer)
        assert(bar:Data().rows[4 * 77 + 2] == 9 and bar:Data().rows[4 * 78] == nil and totals() == 0, "kills of the front before came back")
        serial, kStep = 12, 4
        assert(#bar:AnswerBody(ask) == 11, "another fight got rows")
        serial, kStep = 10, 3
    end
    assert(bar:AnswerBody(mine .. ":0:" .. string.rep("0", 128)) == nil and bar:AnswerBody(mine .. ":5:00") == nil, "a broken question was answered")
end

-- 6b. Its answers are counted apart: a newcomer of the evening does not silence the other boards.
do
    fresh()
    local sent, clockNow = 0, 5000
    local realTime, realNet = GetTime, SB.Net
    GetTime = function() return clockNow end
    for i = 1, 500 do bar:Data().rows[i * 4] = 5 end
    bar.data = nil
    local ask = fights() .. ":5:" .. string.rep("0", 128)
    SB.Net = function() return { Send = function() sent = sent + 1 return true end } end
    SB.budget, SB.ownBudgets, SB.served = nil, nil, nil
    local board = SB.boards.D
    SB:OnExchangeAsk(board, SB.Pool(), ask, "Ann Rider")
    SB:OnExchangeAsk(board, SB.Pool(), ask, "Bob Rider")
    assert(sent == 1, "full answers in one minute: " .. sent)
    local shared = SB:Budget(clockNow)
    assert(shared and shared.n == 0 and shared.bytes == 0, "the bar's answers took from the other boards")
    clockNow = clockNow + 61
    SB:OnExchangeAsk(board, SB.Pool(), ask, "Bob Rider")
    assert(sent == 2, "refused for ever")
    GetTime, SB.Net = realTime, realNet
end

-- 6b2. 2.12.1: a neighbour who taught nothing is not the one followed: two friends following each other
-- kept the same wrong total.
do
    fresh()
    local board, peer = SB.boards.D, SB.Canonical("Ann Rider")
    local receive = board.receive
    for _, case in ipairs({ { 300, nil }, { 60, peer } }) do
        board.silent, board.same, board.follow, board.late = {}, {}, {}, nil
        board.receive = function() return case[1], false end
        SB.ask = { board = board, peer = peer, side = 0, at = GetTime(), page = 1 }
        SB:OnAnswer("1:D:" .. SB.Pool() .. ":x", "Ann Rider")
        assert(SB.ask == nil, "fixture: the answer was not read")
        local followed = board.follow[0]
        assert((followed and followed.name) == case[2], "followed after an answer worth " .. case[1])
    end
    board.receive, board.follow = receive, {}
end

-- 6c. 2.12.1: the kills of the day are asked for before any other board, once.
do
    local real, first = SB.Step, {}
    SB.Step = function(_, board) first[#first + 1] = board.id or board return false end
    local day, asked, order = SB.boards.D, SB.boards.D.askedAt, SB.order
    SB.order, SB.boards.Z = { "Z", "D" }, { id = "Z" }
    day.askedAt, SB.ask = nil, nil
    SB:Tick()
    assert(first[1] == (day.id or day), "another board is asked for first")
    first, day.askedAt = {}, 1
    SB:Tick()
    assert(#first == #SB.order, "the day's board is asked for twice in a pass")
    SB.Step, day.askedAt, SB.order, SB.boards.Z = real, asked, order, nil
end

-- 7. The table does not grow without end.
do
    fresh()
    local keep = bar.ROWS_MAX
    bar.ROWS_MAX = 3
    for i = 1, 5 do bar:TakeBody(fights() .. ":0:000" .. i .. "005") end
    assert(select(4, bar:Totals()) == 3 and bar.stats.refused >= 2, "no bound")
    bar.ROWS_MAX = keep
end
-- What the panel shows (UI.lua): the fight of the continent we stand on, its name, the other one in the tooltip.
do
    local file = assert(io.open("UI.lua", "rb"))
    local text = file:read("*a"):gsub("\r\n", "\n")
    file:close()
    local from = assert(text:find('local killBarContinent = "EK"', 1, true))
    local to = assert(text:find("function Overlord.UI:RefreshDomination()", from, true))
    Overlord.UI = Overlord.UI or {}
    local shown, lines, clock = {}, {}, 5000
    local L = { KILLBAR_TITLE = "HK: %s", KILLBAR_TIP_TITLE = "All" }
    local env = setmetatable({ L = L, GetTime = function() return clock end, GameTooltip = {
        SetOwner = function() end, Show = function() end, AddLine = function() end,
        SetText = function(_, t) lines = { t } end,
        AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " " .. b:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end,
    } }, { __index = _G })
    setfenv(assert(loadstring(text:sub(from, to - 1))), env)()
    local ui = Overlord.UI
    ui.killBar, ui.killBarTitle = {}, { SetText = function(_, t) shown.title = t end }
    ui.PaintSplitBar = function(_, b, _, _, label) b._paintKey, shown.label = label, label end
    Overlord.Campaign.State = function(_, c) return c == "K" and { n = kStep, city = "orgrimmar" } or { n = serial, front = "arathi" } end
    Overlord.Fronts.GetFeaturedFrontDisplayName = function(_, id) return "Front " .. id end
    Overlord.Fronts.EitherName = function(_, id, other) return "Front " .. id .. (other and " / " .. other or "") end
    Overlord.CityBosses = { CityName = function(_, id) return "City " .. id end }
    Overlord.PlayerFaction = "Horde"
    bar.data, OverlordDB.killBar = nil, nil
    here = "EK" bar:NoteOwn(3)
    here = "K" bar:NoteOwn(7)
    here = "EK" ui:RefreshKillBar()
    assert(shown.title == "HK: Front arathi" and shown.label == "0 - 3", tostring(shown.title) .. " " .. tostring(shown.label))
    clock, here = clock + 6, "K" ui:RefreshKillBar()
    assert(shown.title == "HK: City orgrimmar" and shown.label == "0 - 7", "the bar does not follow the player")
    clock, here = clock + 6, nil ui:RefreshKillBar()
    assert(shown.label == "0 - 7", "no place known: the last continent leaves the bar")
    ui.ShowKillBarTooltip({})
    assert(lines[1] == "All" and lines[2] == "City orgrimmar 0 - 7" and lines[3] == "Front arathi 0 - 3", table.concat(lines, "/"))
    clock, here, kStep = clock + 6, "K", kStep + 1 ui:RefreshKillBar()
    assert(shown.label == "0 - 0", "the kills of the front before stay on the bar")
end

print("Kill bar: own kills, tokens, merge in any order, refusals, turn, catch-up between neighbours OK")
