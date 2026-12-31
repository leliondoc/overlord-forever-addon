-- 2.12.0: the bar of the honorable kills made today on the front of the day (KillBar.lua): what is
-- counted, what rides on the kill totals, what is refused, the catch-up between neighbours.
assert(loadfile("tests/forever_beta_integration.test.lua"))()
assert(loadfile("SideLocales.lua"))()
assert(loadfile("SideBoards.lua"))()
assert(loadfile("KillBar.lua"))()
local bar, SB, sync = Overlord.KillBar, Overlord.SideBoards, Overlord.Sync
local serial, onFront = 2570, true
Overlord.Fronts = Overlord.Fronts or {}
Overlord.Fronts.GetDayTurn = function() if serial then return serial, 0 end end
Overlord.Fronts.IsFeaturedFrontActive = function() return onFront end
Overlord.PlayerFaction, Overlord.InstanceSuspended = "Horde", false
OverlordDB = {}
local me = sync:GetPlayerFullName()
local function fresh() OverlordDB, bar.data = {}, nil end
local function totals() local a, h = bar:Totals() return a, h end

-- 1. Our own kills: on the front of the day only, never in an instance nor on an unknown day.
bar:NoteOwn(1) bar:NoteOwn(2)
local a, h = totals()
assert(a == 0 and h == 3, "own kills: " .. a .. "/" .. h)
onFront = false bar:NoteOwn(1)
onFront, Overlord.InstanceSuspended = true, true bar:NoteOwn(1)
Overlord.InstanceSuspended = false
assert(select(2, totals()) == 3, "a kill off the front, or in an instance, was counted")
serial = nil
bar:NoteOwn(1)
assert(bar:Totals() == nil and bar:AskBody() == nil and bar:AnswerBody("1:2:3") == nil and bar:TakeBody("1:0:") == 300,
    "an unknown day has a bar")
assert(bar:Stamp("x:y:5:z") == "x:y:5:z", "an unknown day stamps")
serial = 2570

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
    serial = 2571
    assert(not bar:TakeToken(token, me, "Horde", 50), "yesterday's count was taken")
    serial = 2570
    assert(bar:TakeToken(token, me, "Horde", 50) and not bar:TakeToken(token, me, "Horde", 50), "taken once, taught once")
    -- (In the board's rows: a count out of reach.)
    local before = select(2, totals())
    bar:TakeBody("2570:0:0001___")
    assert(select(2, totals()) == before and bar.stats.refused == 1, "a count out of reach was taken")
    for _, body in ipairs({ "2570:0:123456", "2570:9:", "2569:0:0001002", "", "x" }) do assert(bar:TakeBody(body) == 300) end
    assert(select(2, totals()) == before)
end

-- 5. The turn: the table and its save are emptied; the save of another day is not read.
do
    local held = select(2, totals())
    assert(held == 50)
    serial = 2571
    local ta, th, day = bar:Totals()
    assert(ta == 0 and th == 0 and day == 2571, "yesterday's kills stayed on the bar")
    for _, saved in pairs(OverlordDB.killBar) do assert(saved.day == 2571 and next(saved.rows) == nil, "yesterday's rows stay in the save") end
    -- A reload in the same day keeps it; a damaged row goes alone.
    bar:NoteOwn(7)
    local rows = bar:Data().rows
    rows.bad, rows[-3], rows[4.5], rows[12] = 5, 5, 5, "x"
    bar.data = nil
    assert(select(2, totals()) == 7 and rows.bad == nil and rows[12] == nil, "a damaged save")
    serial = 2570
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
            data.rows[(i * 9973) % 16777216 * 2 + side] = (i * c) % 40 + 1
        end end
        bar.data = nil
        clients[c] = { db = OverlordDB }
    end
    local function use(c) OverlordDB, bar.data = clients[c].db, clients[c].data bar:Data() clients[c].data = bar.data end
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
            if answer:match("^%d+:1:") then cut = cut + 1 end
            seen = wait
            if not answer:match("^%d+:1:") then break end
        end
        return seen
    end
    for round = 1, 3 do for c = 1, 4 do pull(c, c % 4 + 1) end end
    local truthA, truthH
    for c = 1, 4 do
        use(c)
        local ta, th = totals()
        truthA, truthH = truthA or ta, truthH or th
        assert(ta == truthA and th == truthH, "client " .. c .. " shows another bar")
    end
    assert(most <= bar.ANSWER_BYTES + 12 and cut > 0, "answers: " .. most .. " bytes, " .. cut .. " cut")
    use(1)
    local ask = bar:AskBody()
    use(2)
    assert(bar:AnswerBody(ask) == "2570:0:", "equal tables sent rows")
    serial = 2571
    use(3)
    assert(bar:AnswerBody(ask) == "2571:0:", "another day got rows")
    serial = 2570
    assert(bar:AnswerBody("2570:0:" .. string.rep("0", 128)) == nil and bar:AnswerBody("2570:5:00") == nil, "a broken question was answered")
end

-- 6b. Its answers are counted apart: a newcomer of the evening does not silence the other boards.
do
    fresh()
    local sent, clockNow = 0, 5000
    local realTime, realNet = GetTime, SB.Net
    GetTime = function() return clockNow end
    for i = 1, 500 do bar:Data().rows[i * 2] = 5 end
    bar.data = nil
    local ask = "2570:5:" .. string.rep("0", 128)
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
    for i = 1, 5 do bar:TakeBody("2570:0:000" .. i .. "003") end
    assert(select(4, bar:Totals()) == 3 and bar.stats.refused >= 2, "no bound")
    bar.ROWS_MAX = keep
end
print("Kill bar: own kills, tokens, merge in any order, refusals, turn, catch-up between neighbours OK")
