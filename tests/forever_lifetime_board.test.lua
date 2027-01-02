-- All-time honorable kills (LifetimeBoard.lua) and the catch-up of the side boards
-- (SideBoards.lua): each player's own client tells his total, the rows travel from board to board,
-- the weekly ranking is never touched.
assert(loadfile("tests/forever_beta_integration.test.lua"))()
assert(loadfile("SideLocales.lua"))()
assert(loadfile("SideBoards.lua"))()
assert(loadfile("LifetimeBoard.lua"))()
local LT, SB, s, ladder = Overlord.Lifetime, Overlord.SideBoards, Overlord.Sync, Overlord.Leaderboard
local server, clock = 1790300000, 1000
GetServerTime = function() return server end
GetTime = function() return clock end
Overlord.PlayerFaction, Overlord.InstanceSuspended = "Horde", false
OverlordCharDB = OverlordCharDB or {}
local me = s:GetPlayerFullName()
local weekly = {}
for name, kills in pairs(ladder.kills) do weekly[name] = kills end

local hour = function() return math.floor(server / 3600) end
local function total(name) local t = LT:Row(name) return t end
-- (With the board of 2.9.1, battlegrounds included, which is never kept.)
local function db() return { lifetimeHK = { [SB.Pool()] = { rows = { ["Old Total"] = 9000 * 2097152 }, who = {} } } } end
-- The clock of the sliced index: every pending timer, until none is left (timeouts stay out).
local timers = {}
C_Timer.After = function(delay, fn) timers[#timers + 1] = { delay = delay, fn = fn } end
local function slices()
    local more = true
    while more do
        more = false
        local list = timers
        timers = {}
        for _, t in ipairs(list) do
            if t.delay == 0 then t.fn() more = true else timers[#timers + 1] = t end
        end
    end
end
local function as(base) OverlordDB = base LT._store = nil LT:Store() slices() assert(LT.ready) end
as(db())
assert(OverlordDB.lifetimeHK == nil and LT.n == 0, "the totals with battlegrounds were kept")

-- 1. Our own total: the open world line of the game's statistics (381), never the whole total (588) nor
-- the battlegrounds (382); nothing while the counter is not loaded, never back down, told every 6 h.
local counter = 0
GetCategoryNumAchievements = function(cat) return cat == 136 and 4 or 0 end
GetStatistic = function(cat, index)
    if cat ~= 136 then return nil end
    if index == 1 then return "99999", false, 588 end
    if index == 2 then return "77777", false, 382 end
    if index == 3 then return counter == 0 and "--" or tostring(counter), false, 381 end
    if index == 4 then return "55", false, 64180 end
end
-- (The save of 2.9.1, battlegrounds included: dropped, and no floor for the new total.)
OverlordCharDB.lifetimeHK = 99999
assert(LT:ReadOwn() == nil, "a total of 0 was told")
assert(OverlordCharDB.lifetimeHK == 99999, "read before the counter was")
counter = 3993
assert(LT:ReadOwn().total == 3993 and total(me) == 3993, "our total was not read")
assert(OverlordCharDB.lifetimeHK == nil and LT.statIndex == 3, "the old total stayed, or the line was not kept")
local function told() return (LT.Unpack(LT:Store().rows[me])) end
counter = 4000
assert(LT:ReadOwn().total == 4000 and told() == 3993, "told again within the same hours")
local view, own = LT:GetBoard()
assert(own.total == 4000 and view.place == 1, "our own line must follow every kill")
server = server + LT.PUBLISH_H * 3600
LT:ReadOwn()
assert(told() == 4000, "a new total was not told after its hours")
counter = 12
assert(LT:ReadOwn() == nil and told() == 4000, "a counter still loading lowered our total")
issecretvalue = function(v) return tonumber(v) == 4001 end
counter = 4001
assert(LT:ReadOwn() == nil, "a hidden total was read")
issecretvalue = nil
-- What we kept was wrong (a damaged save): the game's counter wins after ten minutes.
OverlordCharDB.worldHK = 88888
counter = 4000
assert(LT:ReadOwn() == nil)
clock = clock + 601
assert(LT:ReadOwn().total == 4000 and OverlordCharDB.worldHK == 4000, "a damaged save silenced this character for good")
-- 3.0.2: the kills of the Gurubashi Arena are in the game's statistic, never in our ranking.
OverlordCharDB.worldHK, OverlordCharDB.arenaHK = nil, 150
assert(LT:ReadOwn().total == 3850 and OverlordCharDB.worldHK == 3850, "the kills of the arena count in the all-time ranking")
OverlordCharDB.worldHK, OverlordCharDB.arenaHK = nil, nil
assert(LT:ReadOwn().total == 4000)
-- The line moved in the list: found again. The game's other shape (GetStatistic(381)) read too; a
-- line that does not say 381 never.
do
    local listed = GetStatistic
    GetStatistic = function(cat, index)
        if index == 3 then return "5", false, 382 end
        if index == 4 then return "4000", false, 381 end
        return listed(cat, index)
    end
    assert(LT:WorldKills() == 4000 and LT.statIndex == 4, "the line was not found again")
    local count = GetCategoryNumAchievements
    GetCategoryNumAchievements = nil
    GetStatistic = function(id, extra) if id == 381 and extra == nil then return "4000", false, 381 end end
    LT.statIndex = nil
    assert(LT:WorldKills() == 4000, "the single number shape was not read")
    -- (As the game gave it in game, 2026-12-18: "151", false, 381; a big one with a separator.)
    GetStatistic = function(id, extra) if id == 381 and extra == nil then return "12,345", false, 381 end end
    assert(LT:WorldKills() == 12345, "a separator was not read through")
    GetStatistic = function(id, extra) if id == 381 and extra == nil then return "12 345", false, 381 end end
    assert(LT:WorldKills() == 12345, "a non-breaking space was not read through")
    GetStatistic = function(id, extra) if id == 381 and extra == nil then return "--", false, 381 end end
    assert(LT:WorldKills() == 0, "no kill yet reads 0")
    GetStatistic = function() return "4000", false, 588 end
    assert(LT:WorldKills() == nil, "a line that is not 381 was read")
    GetStatistic, GetCategoryNumAchievements = listed, count
    LT.statIndex = nil
    assert(LT:WorldKills() == 4000)
end
-- Damaged rows of a save leave at login, the others stay; a guild that is none is forgotten.
do
    local h = hour()
    local rows = { ["Ann Alpha"] = 500 * 2097152 + h * 2, ["Bob Beta"] = 0 / 0, ["Cid Gamma"] = 1 / 0, ["Dan Delta"] = "x",
        ["Eve Epsilon"] = 500 * 2097152 + h * 2 + 0.5, [7] = 12, ["Fay Zeta"] = 600 * 2097152 + h * 2 }
    as({ worldHK = { [SB.Pool()] = { rows = rows, who = { ["Ann Alpha"] = 12, ["Fay Zeta"] = "wh2:Iron Vanguard" } } } })
    assert(LT.n == 2 and total("Ann Alpha") == 500 and LT:Guild("Ann Alpha") == "" and LT:Guild("Fay Zeta") == "Iron Vanguard", "damaged save: " .. LT.n)
    LT:GetBoard()
    LT:ForgetView()
    -- An answer full of numbers that are none changes nothing and does not lead the next ask astray.
    LT:TakeBody("nan:x.nan:nan:nan:", "Far Player")
    LT:TakeBody("inf:x.1:1:inf:", "Far Player")
    local count, bucket = LT:AskBody("Far Player"):match("^(%d+):(%d+):")
    assert(tonumber(count) == 1 and tonumber(bucket) == 0, "an answer led our next ask astray")
    as(db())
    LT:ReadOwn()
end

-- 2. Rows: the later word counts, up or down; nobody speaks for us; bad rows refused.
assert(LT:AddRow("Ann Alpha", "Alliance", 9000, hour() - 5))
assert(not LT:AddRow("Ann Alpha", "Alliance", 8000, hour() - 6), "an older word replaced a later one")
assert(LT:AddRow("Ann Alpha", "Alliance", 9010, hour() - 4))
assert(LT:AddRow("Bob Beta", "Horde", 999999, hour() - 2))
assert(LT:AddRow("Bob Beta", "Horde", 120, hour() - 1), "a false total could not be corrected by his own")
assert(not LT:AddRow("Cid Gamma", "Alliance", 10, hour() + 1), "a date ahead was taken")
for _, bad in ipairs({ 0 / 0, 1 / 0, -1 / 0 }) do
    assert(not LT:AddRow("Cid Gamma", "Alliance", bad, hour()) and not LT:AddRow("Cid Gamma", "Alliance", 10, bad), "a number that is none was taken")
end
assert(not LT:AddRow("Cid Gamma", "Alliance", 0, hour()), "an empty total was taken")
assert(not LT:AddRow("Cid Gamma", "Alliance", 10 ^ 8, hour()), "an impossible total was taken")
assert(not LT:AddRow("Nobody", "Alliance", 10, hour()), "a name no character has was taken")
assert(not LT:AddRow("Asmon Gold", "Alliance", 10, hour()), "a blocked name was taken")
ladder.playerInfo["Hal Horde"] = { faction = "Horde" }
assert(not LT:AddRow("Hal Horde", "Alliance", 10, hour()), "a player of the other side was taken")
clock = clock + LT.VIEW_SEC
local view, mine = LT:GetBoard()
local list, at = view.players, view.place
assert(list[1] == "Ann Alpha" and list[2] == me and list[3] == "Bob Beta" and at == 2 and mine.total == 4000, "wrong order")
-- Somebody told a false total of ours: never taken, and we speak again the hour after.
assert(not LT:AddRow(me, "Horde", 99999, hour()), "somebody else told our total")
server = server + 2 * 3600
LT:ReadOwn()
local _, when = LT.Unpack(LT:Store().rows[me])
assert(when == hour(), "we did not answer a false word about us")

-- 3. Full: the highest totals stay. Equal totals are in the order of the names.
local function name(i)
    return "Ba" .. string.char(97 + math.floor(i / 676) % 26, 97 + math.floor(i / 26) % 26, 97 + i % 26) .. " Tester"
end
local max = LT.ROWS_MAX
LT.ROWS_MAX = 400
as(db())
for i = 0, 999 do LT:AddRow(name(i), "Horde", 100 + i, hour()) end
local n, _, evicted = LT:GetStats()
assert(n <= 400 and n >= 380 and evicted > 0 and total(name(999)) and not total(name(0)), "full board: " .. n)
-- (The sums of a board that let rows go are those of the same board read afresh.)
do
    local kept, sums = LT.sums, {}
    for b, sum in pairs(kept) do if sum ~= 0 then sums[b] = sum end end
    as({ worldHK = { [SB.Pool()] = LT:Store() } })
    for b, sum in pairs(LT.sums) do assert(sums[b] == sum, "a sum went wrong as rows left") sums[b] = nil end
    assert(next(sums) == nil, "a bucket emptied keeps a sum")
end
LT.ROWS_MAX = max
as(db())

-- 3c. The top: what is seen first is compared first, whatever the sweep still has to read.
do
    local read = GetStatistic
    GetStatistic = nil
    LT.own = nil
    local function board(from, step)
        as(db())
        for i = from, 999, step do LT:AddRow(name(i), "Horde", 100 + i, hour() - 20) end
        return OverlordDB
    end
    local function best()
        local out = LT:GetBoard().players
        LT:ForgetView()
        return table.concat(out, ",", 1, 40)
    end
    local odd, even, all = board(1, 2), board(0, 2), board(0, 1)
    as(all) local wanted = best()
    local asks = 0
    for _ = 1, 6 do
        as(odd) local ask = LT:AskBody("Far Player")
        local count, bucket = ask:match("^(%d+):(%d+):")
        assert(count == bucket and ask:match("^%d+:%d+:%d+:[^:]*:[^:]*:%w?%w?%w?%w?:"), "the first ask is not for the top, or carries sums")
        assert(#ask < 420, "an ask of " .. #ask .. " bytes")
        as(even) local answer = LT:AnswerBody(ask, "Near Player")
        as(odd) LT:Met("Far Player").top = true
        assert(LT:TakeBody(answer, "Far Player") == LT.GAP_MORE or best() == wanted, "the rest of the top waits")
        asks = asks + 1
        if best() == wanted then break end
    end
    assert(best() == wanted and asks <= 3, "the top is not the same after " .. asks .. " asks")
    -- Nothing new at the top: the sweep has its turn until TOP_SEC.
    -- (An ask the busy relay refused was no ask: the top stays due until one has left.)
    LT.topAt = nil
    LT:AskBody("Far Player")
    local again = LT:AskBody("Far Player")
    assert(again:match("^(%d+):") == again:match("^%d+:(%d+):"), "a refused ask used up the top's turn")
    SB.boards.W.sent("Far Player")
    local count, bucket = LT:AskBody("Far Player"):match("^(%d+):(%d+):")
    assert(tonumber(bucket) < tonumber(count), "the top is asked again at once")
    clock = clock + LT.TOP_SEC
    count, bucket = LT:AskBody("Far Player"):match("^(%d+):(%d+):")
    assert(bucket == count, "the top is never asked again")
    -- A false total at the top put right: the one it kept out is back.
    as(all)
    LT:AddRow("Zed Faker", "Horde", 9000000, hour() - 2)
    assert(LT:Top()["Zed Faker"] and not LT:Top()[name(999 - LT.TOP + 1)])
    LT:AddRow("Zed Faker", "Horde", 5, hour() - 1)
    assert(not LT:Top()["Zed Faker"] and LT:Top()[name(999 - LT.TOP + 1)], "the top keeps a total put right")
    local n = 0
    for _ in pairs(LT:Top()) do n = n + 1 end
    assert(n == LT.TOP)
    GetStatistic = read
    as(db())
end

-- 3a. Realm rules not known yet, or known to be others: we are not written on this board.
do
    Overlord.RulesetHold = true
    assert(LT:ReadOwn() == nil and not LT:Store().rows[me], "our total went to a board read in doubt")
    Overlord.RulesetHold = nil
    assert(LT:ReadOwn() and LT:Store().rows[me])
    local s = LT:Store()
    LT:AddRow("Ann Alpha", "Alliance", 9, hour())
    LT:Disown()
    assert(not s.rows[me] and not s.who[me] and s.rows["Ann Alpha"], "our row stays in the wrong campaign")
    as(db())
end

-- 3b. One player, two totals dated the same hour on two boards: the higher one reaches both.
do
    local read = GetStatistic
    GetStatistic = nil -- (our own row, which only we may tell, stays out of the comparison)
    LT.own = nil
    local function board(total)
        as(db())
        for i = 1, 20 do LT:AddRow(name(i), "Horde", 100 + i, hour()) end
        LT:AddRow("Ann Alpha", "Alliance", total, hour())
        return OverlordDB
    end
    local high, low = board(5012), board(5000)
    for _, pair in ipairs({ { low, high }, { high, low } }) do -- (the asker first)
        for _ = 1, 3 do
            as(pair[1]) local ask = LT:AskBody("Far Player")
            as(pair[2]) local answer = LT:AnswerBody(ask, "Near Player")
            as(pair[1]) LT:Met("Far Player").count = 1 LT:TakeBody(answer, "Far Player")
        end
    end
    as(low) assert(total("Ann Alpha") == 5012, "the lower total stays for good")
    as(high) assert(total("Ann Alpha") == 5012)
    -- (The same boards: no row goes any more.)
    LT:Met("Far Player").cursor = "-"
    local ask = LT:AskBody("Far Player")
    as(low)
    assert(LT:AnswerBody(ask, "Near Player"):match(":([^:]*)$") == "", "rows go between equal boards")
    GetStatistic = read
end
as(db())
for i = 30, 1, -1 do LT:AddRow(name(i), "Horde", 50, hour()) end
LT._view = nil
list = LT:GetBoard().players
for i = 1, 30 do assert(list[i + 1] == name(i), "equal totals out of order") end

-- The guilds: the sum of their members, told by each member's own row, followed when he changes.
as(db())
local myGuild = "Mdga Forever"
Overlord.Outpost.GetLocalPlayerGuild = function() return myGuild end
Overlord.Outpost.SanitizeGuildName = function(_, text) return (text:gsub("|", "")) end
UnitClass, UnitRace, UnitSex = function() return "Shaman", "SHAMAN" end, function() return "Orc", "Orc" end, function() return 2 end
server = server + 3600
LT:ReadOwn()
assert(LT:Store().who[me] == "so2:Mdga Forever", "our own row says " .. tostring(LT:Store().who[me]))
assert(LT:AddRow("Dan Delta", "Horde", 6000, hour(), "Far Player", nil, "wt3:Mdga Forever"))
assert(LT:AddRow("Eve Epsilon", "Horde", 9000, hour(), "Far Player", nil, "i:Rotten Ones"))
assert(LT:AddRow("Fay Zeta", "Alliance", 500, hour(), "Far Player", nil, "mh2:Mdga Forever"))
assert(LT:AddRow("Gus Eta", "Alliance", 400, hour()))
LT:ForgetView()
view = LT:GetBoard()
local g = view.guilds
assert(#view.players == 5 and view.alliance == 900 and view.horde == 19000, "the sums of the sides are wrong")
assert(#g == 3 and g[1].guild == "Mdga Forever" and g[1].faction == "Horde" and g[1].total == 10000 and g[1].members == 2
    and g[2].guild == "Rotten Ones" and g[3].faction == "Alliance" and g[3].total == 500, "the guild totals are wrong")
assert(view.guildPlace == 1, "our own guild has no place")
local t, side, class, race, sex, guild = LT:Row("Dan Delta")
assert(t == 6000 and side == "Horde" and class == "WARRIOR" and race == "Troll" or race == "Tauren", "row " .. tostring(race))
assert(sex == 3 and guild == "Mdga Forever" and LT:Guild("Dan Delta") == "Mdga Forever")
assert(LT:Guild("Gus Eta") == "" and select(2, LT:Guild("Gus Eta")) == "Alliance")
myGuild = "Rotten Ones"
LT:ReadOwn()
assert(LT:Store().who[me] == "so2:Mdga Forever", "told twice in one hour")
server = server + 3600
LT:ReadOwn()
assert(LT:Store().who[me] == "so2:Rotten Ones", "a new guild was not told")
LT:ForgetView()
g = LT:GetBoard().guilds
assert(g[1].guild == "Rotten Ones" and g[1].total == 13000 and g[2].total == 6000, "the totals did not follow the player")
-- Unguilded for a moment at login: the guild said last stays; really out of it: gone.
myGuild = ""
server = server + 3600
IsInGuild = function() return true end
LT:ReadOwn()
assert(LT:Store().who[me] == "so2:Rotten Ones")
IsInGuild = function() return false end
LT:ReadOwn()
assert(LT:Store().who[me] == "so2:")

-- 4. Two boards of thousands of rows end identical, through the real packets, and a new total goes
-- by the news without waiting for its bucket.
local wire, sizes = {}, 0
Overlord.Relay = { context = { hops = 0 }, IsEnabled = function() return true end,
    GetDirectPeers = function() return { "Peer One" } end,
    Send = function(_, kind, payload, target) wire[#wire + 1] = { kind, payload, target } sizes = math.max(sizes, #payload) return true end }
local N = 3000
local theirs, ours = db(), db()
as(theirs)
for i = 0, N - 1 do LT:AddRow(name(i), i % 2 == 0 and "Horde" or "Alliance", 100 + i, hour() - 30, nil, nil, "wo2:Guild Of Long Names " .. i % 60) end
as(ours)
for i = N - 100, N + 99 do LT:AddRow(name(i), i % 2 == 0 and "Horde" or "Alliance", 200 + i, hour() - 20, nil, nil, "dn3:Guild Of Long Names " .. i % 60) end
-- Each side keeps its own session: what Store resets on a change of board is kept here by hand.
local KEYS = { "_store", "ready", "n", "buckets", "news", "newsFrom", "newsSeq", "met", "metN", "session", "seenRows", "sums", "askedCount", "own", "_view", "dirty" }
local sides = {}
local function use(id, base)
    if sides.now then local keep = {} for _, k in ipairs(KEYS) do keep[k] = LT[k] end sides[sides.now] = keep end
    sides.now = id
    OverlordDB = base
    if sides[id] then for _, k in ipairs(KEYS) do LT[k] = sides[id][k] end else LT._store = nil LT.own, LT.seenRows = nil, nil LT:Store() slices() end
end
sides.now = "ours"
use("theirs", theirs)
use("ours", ours)
local realName = s.GetPlayerFullName
local function exchange()
    clock = clock + 60
    timers = {}
    if not SB:Step(SB.boards.W) then return false end
    while #wire > 0 do
        local kind, payload = wire[1][1], wire[1][2]
        table.remove(wire, 1)
        if kind == "SQ" then
            use("theirs", theirs)
            s.GetPlayerFullName = function() return "Peer One" end
            SB.budget = nil
            SB:OnReceive("SQ", payload, me, "BETA")
            s.GetPlayerFullName = realName
            use("ours", ours)
        else
            SB:OnReceive("SL", payload, "Peer One", "BETA")
        end
    end
    return true
end
local asks = 0
repeat
    asks = asks + 1
    exchange()
until LT.n >= N + 100 + 1 or asks >= 2000
assert(LT.n == N + 101, "rows after the fill: " .. LT.n .. " in " .. asks .. " asks")
print("  " .. asks .. " asks for " .. N .. " rows, largest packet " .. sizes)
assert(asks < 420, "too many asks to fill " .. N .. " rows: " .. asks)
assert(total(name(5)) == 105 and total(name(N - 50)) == 200 + N - 50, "wrong totals after the fill")
assert(LT:Guild(name(5)) == "Guild Of Long Names 5", "the guild did not travel")
assert(sizes < 2600, "a packet of " .. sizes .. " bytes")
use("theirs", theirs)
assert(LT:Row(me) == 4000, "our asks did not carry our total")
assert(LT:AddRow(name(7), "Alliance", 7777, hour(), "Far Friend", true))
use("ours", ours)
for _ = 1, 4 do exchange() end
assert(total(name(7)) == 7777, "the news of a neighbour did not come")
-- (The neighbour learns what we hold, as he would by asking.)
use("theirs", theirs)
for player, value in pairs(ours.worldHK[SB.Pool()].rows) do
    if player ~= me then
        local t, h, side = LT.Unpack(value)
        LT:AddRow(player, side, t, h, "Far Player", nil, ours.worldHK[SB.Pool()].who[player])
    end
end
use("ours", ours)
-- A row that was lost comes back with the sweep, without anybody telling it again.
local lost = name(11)
LT:Store().rows[lost] = nil
LT._store = nil
LT:Store()
slices()
local back = 0
repeat back = back + 1 exchange() until total(lost) or back >= 300
assert(back <= 12, "one row that differs was looked for in every bucket: " .. back .. " asks")
assert(total(lost) == 111, "a lost row never came back")

-- The same rows on both sides: little is asked any more; every sum follows its rows.
for _ = 1, 400 do exchange() end
local before = SB.stats.asked
for _ = 1, 20 do exchange() end
assert(SB.stats.asked - before <= 5, "two identical boards still ask each other: " .. SB.stats.asked - before)
local kept = LT.sums
LT._store = nil
LT:Store()
slices()
for b = 0, LT.FINE - 1 do assert((kept[b] or 0) == (LT.sums[b] or 0), "a bucket's sum drifted: " .. b) end

-- 5. Refused: a relayed packet, a row that is not the asker's, bad buckets; silence costs no ask more.
local function asked(text, from)
    wire, SB.served, SB.budget = {}, nil, nil
    SB:OnReceive("SQ", "1:W:" .. SB.Pool() .. ":" .. text, from or "Far Player", "BETA")
    return #wire
end
assert(asked("1:0:5:-:::") == 1, "a plain ask was not answered")
for _, bad in ipairs({ "3:0:5:-:::", "1024:0:5:-:::", "4:5:5:-:::", "4:-1:5:-:::", "0:0:5:-:::", "1:0:x:-:::", "1:0:99999:-:::", "1:0:5:-::aabb:", "1:0:5:-::", "", "1:0" }) do
    assert(asked(bad) == 0, "answered " .. bad)
end
asked("1:0:5:-:Cid Gamma,A,zzz," .. "awwq::")
assert(not total("Cid Gamma"), "a player told somebody else's total")
for _, bad in ipairs({ "A,zz,", "Aw,zz,", "Aw,zz,%s", "A!,zz,%s,Guild", "Aw,zz,%s,Gu|ild", "Aw9,zz,%s," .. ("x"):rep(60), "Aw,zz,%s,A,B", "X,zz,%s," }) do
    asked("1:0:5:-:Cid Gamma," .. bad:format("awwq") .. "::", "Cid Gamma")
    assert(not total("Cid Gamma"), "a bad row was taken: " .. bad)
end
Overlord.Relay.context.hops = 1
assert(asked("1:0:5:-:::") == 0, "a relayed ask was answered")
Overlord.Relay.context.hops = 0
wire, timers = {}, {}
Overlord.Relay.GetDirectPeers = function() return { "Old One", "Old Two", "Old Six" } end
SB.known, SB.ask, SB.boards.W.follow, SB.boards.W.nextAt, SB.boards.W.silent, SB.boards.W.same = nil, nil, nil, nil, nil, nil
for _ = 1, 10 do
    clock = clock + 30
    SB:Step(SB.boards.W)
    local list = timers
    timers = {}
    for _, t in ipairs(list) do t.fn() end
end
assert(#wire >= 3 and #wire <= 8 and not SB.ask, "asks to silent neighbours: " .. #wire)
-- The only friend of the other faction, silent once: asked again ten minutes later, and followed on
-- his side in place of the neighbour asked meanwhile.
do
    local asked, mute = {}, true
    Overlord.Relay.GetDirectPeers = function() return { "Old One", "Old Two", "Far Friend" } end
    Overlord.Relay.peers = { ["far friend"] = { bnet = 7 }, ["old one"] = {}, ["old two"] = {} }
    local L = SB.boards.W
    L.follow, L.silent, L.same, L.nextAt, SB.ask = nil, nil, nil, nil, nil
    for step = 1, 120 do
        clock = clock + 120
        wire, timers = {}, {}
        if SB:Step(L) then
            local to = SB.ask.peer
            asked[#asked + 1] = { to, clock }
            if to == "Far Friend" and mute then
                mute = false
                for _, t in ipairs(timers) do t.fn() end
            else
                SB:OnAnswer("1:W:" .. SB.Pool() .. ":1:aa.0:0:1:", to)
            end
        end
    end
    local first, n, gap
    for _, a in ipairs(asked) do
        if a[1] == "Far Friend" then
            n = (n or 0) + 1
            if first and not gap then gap = a[2] - first end
            first = first or a[2]
        end
    end
    assert(gap and gap <= 1200, "a friend silent once was left out for " .. tostring(gap) .. " s")
    assert(n >= 40, "the friend of the other faction was asked only " .. tostring(n) .. " times of " .. #asked)
    Overlord.Relay.peers = nil
end
-- A neighbour known to run an older version is not asked (2.9.0 and 2.9.1 know only the board "L" of
-- the totals with battlegrounds); a late answer is read all the same; an ask said to everybody is
-- answered by nobody.
do
    local L = SB.boards.W
    local function fresh() L.follow, L.silent, L.same, L.nextAt, L.late, L.known, L.knownN, SB.ask, SB.known = nil, nil, nil, nil, nil, nil, nil, nil, nil end
    Overlord.Relay.GetPeerReleaseWithin = function(_, who)
        return ({ ["Old One"] = "2.8.6", ["Old Two"] = "1.9.1", ["Mid One"] = "2.9.1", ["New One"] = "2.9.2", ["Next One"] = "2.10.0" })[who]
    end
    Overlord.Relay.GetDirectPeers = function() return { "Old One", "Old Two", "Mid One", "New One" } end
    for _ = 1, 20 do
        fresh()
        assert(SB:Step(L) and SB.ask.peer == "New One", "an older version was asked")
    end
    assert(not SB.IsOld(Overlord.Relay, "Next One", L) and SB.IsOld(Overlord.Relay, "Mid One", L), "versions compared wrong")
    assert(not SB.IsOld(Overlord.Relay, "Mid One", { id = "B" }), "the city leaders' board left 2.9.1 out")
    fresh()
    Overlord.Relay.GetDirectPeers = function() return { "Old One" } end
    assert(not SB:Step(L), "an older version was asked")
    -- (Speaking of another board is no proof of this one.)
    SB:NoteKnown("Old One", { id = "B" })
    clock = clock + 200
    assert(not SB:Step(L), "a neighbour that only knows the other boards was asked")
    SB:NoteKnown("Old One", L)
    clock = clock + 200
    assert(SB:Step(L), "a neighbour that speaks these kinds, updated since, was left out")
    fresh()
    Overlord.Relay.GetDirectPeers = function() return { "New One" } end
    timers = {}
    assert(SB:Step(L))
    clock = clock + SB.ASK_TIMEOUT
    for _, t in ipairs(timers) do t.fn() end
    assert(not SB.ask and L.silent["New One"])
    clock = clock + 20
    SB:OnAnswer("1:W:" .. SB.Pool() .. ":1:aa.0:0:0:Late Row,Aw,zz," .. "awwq" .. ",Some Guild", "New One")
    assert(not L.silent["New One"] and not L.late, "a late answer was thrown away")
    Overlord.Relay.IsTargetedDispatch = function() return false end
    assert(asked("1:0:5:-:::") == 0, "an ask said to everybody was answered")
    Overlord.Relay.IsTargetedDispatch = function() return true end
    assert(asked("1:0:5:-:::") == 1)
    Overlord.Relay.IsTargetedDispatch, Overlord.Relay.GetPeerReleaseWithin = nil, nil
end
-- A false total about a player comes back to him from the honest neighbour he asks, and his own word
-- wins; rows made long on purpose never make an answer the relay would refuse.
do
    local function b36(n) local t = "" while n > 0 do local d = n % 36 t = ("0123456789abcdefghijklmnopqrstuvwxyz"):sub(d + 1, d + 1) .. t n = (n - d) / 36 end return t end
    as(db())
    local mine = "Far Player,Aw,2s," .. b36(hour() - 3) .. ",True Guild"
    assert(asked("1:0:5:-:" .. mine .. "::") == 1 and not wire[1][2]:find("Far Player", 1, true), "his own row was told back to him")
    assert(LT:AddRow("Far Player", "Alliance", 999999, hour() - 1, "Forger Bad", nil, "w:Forged Guild"))
    assert(asked("1:0:5:-:" .. mine .. "::") == 1 and wire[1][2]:find("Far Player,Aw,lflr,", 1, true), "the false total is not shown to him")
    assert(asked("1:0:5:-:Far Player,Aw,2s," .. b36(hour()) .. ",True Guild::") == 1 and total("Far Player") == 100
        and LT:Guild("Far Player") == "True Guild", "his own word did not win")
    local fat = ("é"):rep(12)
    for i = 1, 60 do
        LT:AddRow("X" .. ("a"):rep(9) .. string.char(97 + i % 26, 97 + math.floor(i / 26)) .. " Zz" .. ("b"):rep(18), "Horde", 9999999, hour(), "Forger Bad", true, "w" .. ("a"):rep(14) .. "2:" .. ("g"):rep(48))
    end
    assert(LT.n > 30 and asked("1:0:5:0:::") == 1 and #wire[1][2] < 2900, "an answer too long for the relay: " .. #wire[1][2])
    assert(not LT:TakeBody(("5:x.1:0:0:Abc Def,Aw%s,zz,%s,G"):format(("a"):rep(30), b36(hour())), "Far Player") or not total("Abc Def"), "a race that is none was taken")
end
-- A window opened while the board is being read keeps nothing: full as soon as it is.
do
    LT._store, LT._view = nil, nil
    LT:Store()
    if not LT.ready then
        assert(#LT:GetBoard().players <= 1 and not LT._view, "an unread board was kept")
        slices()
    end
    assert(#LT:GetBoard().players > 30, "the window stays empty after the reading")
end
Overlord.InstanceSuspended = true
clock = clock + 600
wire = {}
assert(not SB:Opened("W"))
assert(asked("1:0:5:-:::") == 0, "the board spoke in an instance")
Overlord.InstanceSuspended = false

-- The weekly ranking has not moved; the board survives a weekly reset, undated rows leave.
for player, kills in pairs(weekly) do assert(ladder.kills[player] == kills, "the weekly ranking changed") end
server = server + 60 * 86400
as(ours)
assert(LT.n == N + 101, "the board was emptied with the weeks")
server = server + 21 * 86400
as(ours)
assert(LT.n == 0 and next(ours.worldHK[SB.Pool()].rows) == nil, "rows nobody dated for 80 days are still there")

-- 6. Texts: the same keys and format slots in the seven languages.
local real = GetLocale
local function slots(text)
    local out = {}
    for spec in text:gmatch("%%([sd])") do out[#out + 1] = spec end
    return table.concat(out)
end
local function load(code)
    GetLocale = function() return code end
    Overlord.L = {}
    assert(loadfile("SideLocales.lua"))()
    return Overlord.L
end
local en = load("enUS")
for _, code in ipairs({ "frFR", "esES", "esMX", "deDE", "ruRU", "ptBR", "zhCN", "zhTW" }) do
    local other, same = load(code), 0
    for key, value in pairs(en) do
        assert(type(other[key]) == "string" and slots(other[key]) == slots(value), code .. " " .. key)
        if other[key] == value and not key:find("^CITYBOSS_%u+$") and not key:find("^WR_COL_")
            and key ~= "CITYBOSS_CELL" and key ~= "LIFETIME_DECIMAL"
            and key ~= "TOOLS_LAYERS" and key ~= "LP_MIN" then same = same + 1 end
    end
    assert(same == 0, code .. ": lines left in English: " .. same)
end
GetLocale = real
print("All-time board: own total only, later word wins, 3,000 rows filled and healed, news, full board, instances, 7 languages OK")
