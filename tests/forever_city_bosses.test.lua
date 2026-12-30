-- City leaders slain (CityBosses.lua): credited to the guild with the most members in the raid;
-- two ways to see the kill, both outdoors in an enemy capital only; one telling per kill, the same
-- on every client whatever the order; believed as an arena capture is. Real Sync + Relay.
assert(loadfile("tests/forever_beta_integration.test.lua"))()
assert(loadfile("SideLocales.lua"))()
assert(loadfile("SideBoards.lua"))()
assert(loadfile("CityBosses.lua"))()
local CB, SB, lb, s = Overlord.CityBosses, Overlord.SideBoards, Overlord.Leaderboard, Overlord.Sync
local server, clock = 1790300000, 1000
local campaign = server - 200000
Overlord.GetCurrentCampaignStartTs = function() return campaign end
GetServerTime = function() return server end
GetTime = function() return clock end
Overlord.PlayerFaction, Overlord.InstanceSuspended = "Alliance", false
local POOL = SB.Pool()
local timers = {}
C_Timer.After = function(delay, fn) timers[#timers + 1] = { delay, fn } end
local function runTimers(max)
    local list = timers
    timers = {}
    for _, t in ipairs(list) do if t[1] <= max then t[2]() else timers[#timers + 1] = t end end
end
local sent = {}
local realNet = Overlord.Relay
local function stubNet(on)
    Overlord.Relay = on and setmetatable({ Broadcast = function(_, kind, payload) sent[#sent + 1] = { kind, payload } return 1 end },
        { __index = realNet }) or realNet
end
local function know(name, guild, faction)
    lb.kills[name] = 5
    lb.playerInfo[name] = { class = "WARRIOR", faction = faction or "Alliance", level = 60, locale = "enus",
        guild = guild or "", guildAt = guild and server or 0, guildAuth = guild and true or nil }
end
local function reset()
    OverlordDB.cityBosses, CB._fold, CB.killedAt, CB.toldAt = nil, nil, nil, nil
    CB.seen, timers, sent, CB.mates, CB.paintDue = {}, {}, {}, nil, nil
end

-- 1. Who gets the kill. A raid of 6: four of our guild, two of another.
local me = s:GetPlayerFullName()
local raid = { me, "Ann Alpha", "Bob Beta", "Cid Gamma", "Dan Delta", "Eve Zeta" }
local guildOf = { ["Dan Delta"] = "Other Guild", ["Eve Zeta"] = "Other Guild" }
for _, n in ipairs(raid) do guildOf[n] = guildOf[n] or "Iron Vanguard" end
Overlord.Outpost.GetLocalPlayerGuild = function() return "Iron Vanguard" end
lb.IsLocalGuildRosterMember = function(_, name) return guildOf[name] == "Iron Vanguard" end
local units, targets = {}, {}
UnitExists = function(u) return units[u] ~= nil end
local oldFrom = s.CanonicalForeverNameFromUnit
s.CanonicalForeverNameFromUnit = function(self, u) return units[u] and units[u].name or oldFrom(self, u) end
GetGuildInfo = function(u) return units[u] and guildOf[units[u].name] or nil end
IsInRaid = function() return true end
UnitInRaid = function() return 1 end
for i, n in ipairs(raid) do units["raid" .. i] = { name = n } end
UIErrorsFrame = { AddMessage = function(self, text) self.last = text end }

reset()
stubNet(true)
local THRALL = "Creature-0-64978-0-800347-4949-9162FA3A6D"
CB:OnEvent("PARTY_KILL", "Player-1-ABC", THRALL)
assert(UIErrorsFrame.last and UIErrorsFrame.last:find("Iron Vanguard", 1, true), "the kill was not announced on screen")
-- The ranking shows the kill too: one repaint for it, its window decides whether it is open.
do
    local painted, savedUI = 0, Overlord.LeaderboardUI
    Overlord.LeaderboardUI = { RefreshArena = function() painted = painted + 1 end }
    for i = #timers, 1, -1 do
        if timers[i][1] == 0.5 then table.remove(timers, i)[2]() end
    end
    Overlord.LeaderboardUI = savedUI
    assert(painted == 1 and not CB.paintDue, "a leader slain repaints the ranking " .. painted .. " times")
    local fold = CB:Fold()
    assert(fold.ranking[1].guild == "Iron Vanguard" and fold.list[1].boss == 4949)
end
assert(CB:GuildCount("Iron Vanguard") == 1 and #sent == 0, "the kill is kept at once, and told at our turn only")
runTimers(5)
assert(CB:GuildCount("iron vanguard") == 1 and #sent == 1 and sent[1][1] == "BC", "the kill was not credited and told")
local row = CB:Fold().list[1]
assert(row.boss == 4949 and row.members == 4 and row.teller == me, "wrong row")
-- The same death by the other event, or told twice: one kill.
CB:OnEvent("PARTY_KILL", "Player-1-ABC", THRALL)
runTimers(5)
assert(CB:GuildCount("Iron Vanguard") == 1, "one death counted twice")
-- (Repeats while live, nothing after.)
for _ = 1, 8 do runTimers(200) end
assert(#sent == 4, "the repeats: " .. #sent)
-- Slain, then straight into a dungeon: kept, nothing said inside, told on the way out while it is live.
reset()
CB:OnEvent("PARTY_KILL", "Player-1-ABC", THRALL)
Overlord.InstanceSuspended = true
runTimers(30)
runTimers(30)
assert(#sent == 0, "a kill was told inside an instance")
Overlord.InstanceSuspended = false
runTimers(30)
assert(#sent == 1 and CB:GuildCount("Iron Vanguard") == 1, "a kill was lost by entering an instance")
server = server + 400
runTimers(200)
assert(#sent == 1 and #timers == 0, "a kill too old for the others was told again")
server = server - 400
-- A damaged save: the bad rows leave, the rest of the week stays and is read.
do
    local rows = CB:Store().rows
    rows.a, rows.b, rows.c = 5, { boss = 4949, ts = "x", faction = "Alliance", teller = me, members = 3, guild = "Iron Vanguard", trusted = true },
        { boss = 4949, ts = server, faction = "Alliance", members = 3, guild = "Iron Vanguard", trusted = true }
    CB.checked, CB._fold = nil, nil
    assert(CB:GuildCount("Iron Vanguard") == 1 and not rows.a and not rows.b and not rows.c, "a damaged save broke the week")
end
-- Another creature, a friendly leader, a player: nothing.
reset()
CB:OnEvent("PARTY_KILL", "x", "Creature-0-1-0-1-10696-00")
CB:OnEvent("PARTY_KILL", "x", "Creature-0-1-0-1-1748-00")
CB:OnEvent("PARTY_KILL", "x", "Player-1-0000")
runTimers(5)
assert(#CB:Fold().list == 0 and #sent == 0, "a kill that is no enemy leader was told")
-- Not the largest guild of the raid: silent.
guildOf["Cid Gamma"], guildOf["Bob Beta"] = "Other Guild", "Other Guild"
CB:OnEvent("PARTY_KILL", "x", THRALL)
runTimers(5)
assert(#CB:Fold().list == 0 and #sent == 0, "a minority guild claimed the kill")
guildOf["Cid Gamma"], guildOf["Bob Beta"] = "Iron Vanguard", "Iron Vanguard"
-- A guild mate is heard before our turn, with as many members: we stay silent. With fewer: we speak.
for _, told in ipairs({ { 4, 0 }, { 3, 1 } }) do
    reset()
    know("Ann Alpha", "Iron Vanguard")
    local ctx = realNet.context
    realNet.context = { hops = 0 }
    CB:OnEvent("PARTY_KILL", "x", THRALL)
    CB:OnReceive("BC", string.format("1:%s:%d:A:Ann Alpha:4949:%d:Iron Vanguard", POOL, server, told[1]), "Ann Alpha", "BETA")
    runTimers(5)
    realNet.context = ctx
    assert(#sent == told[2] and CB:GuildCount("Iron Vanguard") == 1, "two members told the same kill: " .. #sent)
end

-- 2. Seen dying, when the game hides the victim of PARTY_KILL.
reset()
local hiddenBefore = CB.stats.hidden
local secret = {}
issecretvalue = function(v) return v == secret end
CB:OnEvent("PARTY_KILL", "x", secret)
assert(CB.stats.hidden == hiddenBefore + 1, "a hidden victim is not counted")
C_Map = C_Map or {}
local map = 1454
local oldMap = C_Map.GetBestMapForUnit
C_Map.GetBestMapForUnit = function() return map end
local registered = {}
CB.events = { RegisterEvent = function(_, e) registered[e] = true end, UnregisterEvent = function(_, e) registered[e] = nil end }
local ticker
C_Timer.NewTicker = function(_, fn) ticker = { fn = fn, Cancel = function(self) self.dead = true end } return ticker end
CB:CheckZone()
assert(CB.watching and registered.PARTY_KILL and registered.UNIT_DIED, "not watching in an enemy capital")
local dead, denied, fighting = false, false, true
units.target = { name = "Thrall", guid = THRALL }
UnitGUID = function(u) return units[u] and units[u].guid end
UnitIsDead = function(u) return u == "target" and dead end
UnitIsTapDenied = function() return denied end
UnitAffectingCombat = function() return fighting end
ticker.fn()
clock = clock + 1
dead = true
ticker.fn()
runTimers(5)
assert(CB:GuildCount("Iron Vanguard") == 1, "a leader seen dying was missed")
-- Found dead (never seen alive): not ours. Marked for another group: not ours.
reset()
ticker.fn()
runTimers(5)
assert(#CB:Fold().list == 0, "a corpse was counted")
dead, denied = false, true
ticker.fn()
dead = true
ticker.fn()
runTimers(5)
assert(#CB:Fold().list == 0, "another group's leader was counted")
-- The watch ends with the capital, and in instances.
map = 1411
CB:CheckZone()
assert(not CB.watching and ticker.dead and not registered.PARTY_KILL, "still watching outside")
map = 1453
CB:CheckZone()
assert(not CB.watching, "watching our own capital")
map = 1454
CB:CheckZone()
CB:OnInstanceSuspend()
assert(not CB.watching and ticker.dead, "still watching in an instance")
C_Map.GetBestMapForUnit = oldMap

-- 3. Any order, one kill, the same teller: the larger count, then the first.
for _, n in ipairs({ "Ann Alpha", "Bob Beta", "Cid Gamma" }) do know(n, "Iron Vanguard") end
know("Hal Horde", "Blood Oath", "Horde")
local tellings = {
    { 4949, server - 1000, "Alliance", "Ann Alpha", 4, "Iron Vanguard" },
    { 4949, server - 998, "Alliance", "Bob Beta", 6, "Iron Vanguard" },
    { 4949, server - 999, "Alliance", "Cid Gamma", 6, "Iron Vanguard" },
    { 4949, server - 9000, "Alliance", "Ann Alpha", 5, "Iron Vanguard" },
    { 1748, server - 500, "Horde", "Hal Horde", 20, "Blood Oath" },
}
local wanted
for _, order in ipairs({ { 1, 2, 3, 4, 5 }, { 5, 4, 3, 2, 1 }, { 3, 1, 5, 2, 4 } }) do
    reset()
    for _, i in ipairs(order) do CB:AddRow(unpack(tellings[i], 1, 6)) end
    local n, sum = SB.boards.B.digest()
    wanted = wanted or sum
    assert(n == 5 and #CB:Fold().list == 3 and sum == wanted, "the list depends on the order it came in: " .. n)
end
assert(CB:GuildCount("Iron Vanguard") == 2 and CB:Fold().byBoss[4949][1].teller == "Cid Gamma", "wrong telling kept")
-- Five tellers of one kill: the three strongest stay, in any order. One of them leaves his guild: a
-- client that learns the kill only then believes it by the two others.
do
    local told, sum = { { "Ann Alpha", 4 }, { "Bob Beta", 6 }, { "Cid Gamma", 5 }, { "Fay Iota", 3 }, { "Gil Kappa", 2 } }, nil
    know("Fay Iota", "Iron Vanguard") know("Gil Kappa", "Iron Vanguard")
    for _, order in ipairs({ { 1, 2, 3, 4, 5 }, { 5, 4, 3, 2, 1 }, { 4, 2, 5, 1, 3 } }) do
        reset()
        for _, i in ipairs(order) do CB:AddRow(4949, server - 700 + i, "Alliance", told[i][1], told[i][2], "Iron Vanguard") end
        local f = CB:Fold()
        sum = sum or f.sum
        assert(#f.all == 3 and #f.list == 1 and f.sum == sum and f.list[1].teller == "Bob Beta", "tellings kept: " .. #f.all)
        assert(CB:GuildCount("Iron Vanguard") == 1, "one kill counted once per teller")
    end
    local page = SB.boards.B.page(1)
    assert(#page == 3)
    reset()
    know("Bob Beta", "Elsewhere")
    for _, entry in ipairs(page) do SB.boards.B.take(entry) end
    assert(CB:GuildCount("Iron Vanguard") == 1 and CB:Fold().list[1].teller == "Cid Gamma",
        "a kill is refused for good once its teller has changed guild")
    know("Bob Beta", "Iron Vanguard")
end
-- Two guilds: told seconds apart it is one kill, minutes apart two (another layer).
do
    know("Dan Delta", "Second Guild")
    for _, case in ipairs({ { 20, 1 }, { 170, 1 }, { 300, 2 } }) do
        reset()
        CB:AddRow(4949, server - 2000, "Alliance", "Ann Alpha", 20, "Iron Vanguard")
        CB:AddRow(4949, server - 2000 + case[1], "Alliance", "Dan Delta", 12, "Second Guild")
        assert(#CB:Fold().list == case[2], "two guilds " .. case[1] .. " s apart: " .. #CB:Fold().list)
    end
end
-- Our own last kill goes with our asks; a row in an ask is the asker's own or nothing.
do
    reset()
    know(me, "Iron Vanguard")
    CB:AddRow(4949, server - 50, "Alliance", me, 9, "Iron Vanguard", "own")
    local own = SB.boards.B.own()
    assert(own == string.format("%d,4949,A,9,%s,Iron Vanguard", server - 50, me), "our own kill: " .. own)
    reset()
    assert(SB.boards.B.own() == "" and not SB.boards.B.takeOwn(own, "Ann Alpha") and #CB:Fold().list == 0, "a row of another's was taken")
    assert(SB.boards.B.takeOwn(own, me) and CB:GuildCount("Iron Vanguard") == 1, "the asker's own kill was not taken")
end
-- A telling the relay refused is none: tried again soon, until it has gone out as often as wanted.
do
    reset()
    local refusals, gone, stub = 5, 0, Overlord.Relay
    Overlord.Relay = setmetatable({ Broadcast = function()
        if refusals > 0 then refusals = refusals - 1 return 0 end
        gone = gone + 1
        return 1
    end }, { __index = realNet })
    local row, t0 = { boss = 4949, ts = server, faction = "Alliance", teller = me, members = 9, guild = "Iron Vanguard" }, server
    CB:Report(row, 0)
    for _ = 1, 20 do
        local _, next = nil, table.remove(timers, 1)
        if not next then break end
        server = server + next[1]
        next[2]()
    end
    assert(gone >= 3, "refused tellings counted as told: " .. gone .. " left")
    server, Overlord.Relay = t0, stub
end
-- Two guilds claim one kill: neither erases the other, whatever comes first; one is shown, and every
-- board tells its neighbours the same rows. A guild it is not, or a teller nobody knows, hides nothing.
do
    know("Dan Delta", "Other Guild")
    local claims = {
        { 4949, server - 500, "Alliance", "Ann Alpha", 25, "Iron Vanguard" },
        { 4949, server - 495, "Alliance", "Dan Delta", 40, "Other Guild" },
        { 4949, server - 600, "Alliance", "Nobody Known", 40, "Third Guild" },
        { 4949, server - 601, "Alliance", "Bob Beta", 40, "Third Guild" },
    }
    local first
    for _, order in ipairs({ { 1, 2, 3, 4 }, { 4, 3, 2, 1 }, { 2, 4, 1, 3 } }) do
        reset()
        for _, i in ipairs(order) do CB:AddRow(unpack(claims[i], 1, 6)) end
        local n, sum = SB.boards.B.digest()
        first = first or sum
        assert(n == 2 and sum == first and #CB:Fold().list == 1, "two guilds, one kill: " .. n)
        assert(CB:GuildCount("Third Guild") == 0 and CB:GuildCount("Other Guild") == 1)
    end
    for key, row in pairs(CB:Store().rows) do if row.guild == "Other Guild" then CB:Store().rows[key] = nil end end
    CB._fold = nil
    assert(CB:GuildCount("Iron Vanguard") == 1, "the kill of the other guild was erased")
end
-- A chain of kills each within the window of the next: the same choice in any order.
do
    local chain, first = { { 0, 10 }, { 120, 12 }, { 240, 11 } }, nil
    for _, order in ipairs({ { 1, 2, 3 }, { 3, 2, 1 }, { 2, 1, 3 } }) do
        reset()
        for _, i in ipairs(order) do
            CB:AddRow(4949, server - 5000 + chain[i][1], "Alliance", ({ "Ann Alpha", "Dan Delta", "Zoe Last" })[i], chain[i][2],
                ({ "Iron Vanguard", "Other Guild", "Last Guild" })[i], "own")
        end
        local f = CB:Fold()
        first = first or f.sum
        assert(f.sum == first and #f.list == 1 and f.list[1].members == 12, "the choice depends on the order")
    end
end
-- Full: one guild cannot push the others' kills out.
do
    reset()
    local keep = CB.ROWS_MAX
    CB.ROWS_MAX = 20
    CB:AddRow(4949, server - 90000, "Alliance", "Ann Alpha", 25, "Iron Vanguard")
    for i = 1, 60 do CB:AddRow(3057, server - 80000 + i * 1000, "Alliance", "Dan Delta", 40, "Other Guild") end
    assert(CB:GuildCount("Iron Vanguard") == 1 and CB:GuildCount("Other Guild") == 19, "a guild flushed the week")
    -- A kill's second telling leaves before any other kill.
    reset()
    for i = 1, 19 do CB:AddRow(3057, server - 80000 + i * 1000, "Alliance", "Dan Delta", 40, "Other Guild") end
    local lost = CB.stats.evicted
    CB:AddRow(4949, server - 90000, "Alliance", "Ann Alpha", 25, "Iron Vanguard")
    CB:AddRow(4949, server - 90001, "Alliance", "Bob Beta", 24, "Iron Vanguard")
    CB:AddRow(2784, server - 90000, "Horde", "Hal Horde", 24, "Blood Oath")
    CB:AddRow(10181, server - 90000, "Alliance", "Cid Gamma", 24, "Iron Vanguard")
    assert(CB.stats.evicted == lost + 2 and CB.stats.trimmed > 0 and CB:GuildCount("Iron Vanguard") == 2
        and CB:GuildCount("Other Guild") == 17, "a kill left before a repeated telling")
    CB.ROWS_MAX = keep
end
-- "Your guild has slain": only for a kill the week counts as ours.
do
    reset()
    local said, oldPrint = 0, Overlord.PrintNotification
    Overlord.PrintNotification = function() said = said + 1 end
    local ctx = realNet.context
    realNet.context = { hops = 2 }
    local function heard(teller, faction, guild)
        CB:OnReceive("BC", string.format("1:%s:%d:%s:%s:%d:30:%s", POOL, server, faction, teller, faction == "A" and 4949 or 1748, guild), teller, "BETA")
    end
    heard("Dan Delta", "A", "Iron Vanguard")
    heard("Nobody Known", "A", "Iron Vanguard")
    heard("Hal Horde", "H", "Iron Vanguard")
    assert(said == 0, "a kill nobody believes was announced to the guild")
    heard("Ann Alpha", "A", "Iron Vanguard")
    heard("Bob Beta", "A", "Iron Vanguard")
    assert(said == 1, "our guild's kill: " .. said .. " lines")
    Overlord.PrintNotification, realNet.context = oldPrint, ctx
end
-- Refused: our own faction's leader, an unknown one, last week, the future, no guild, 41 members,
-- a teller of the other side. Kept waiting: a teller whose guild nobody knows, believed later.
reset()
assert(not CB:AddRow(1748, server, "Alliance", "Ann Alpha", 5, "Iron Vanguard"), "friendly leader")
assert(not CB:AddRow(99, server, "Alliance", "Ann Alpha", 5, "Iron Vanguard"), "unknown creature")
assert(not CB:AddRow(4949, campaign - 5, "Alliance", "Ann Alpha", 5, "Iron Vanguard"), "last week")
assert(not CB:AddRow(4949, server + 500, "Alliance", "Ann Alpha", 5, "Iron Vanguard"), "future")
assert(not CB:AddRow(4949, server, "Alliance", "Ann Alpha", 5, ""), "no guild")
for _, bad in ipairs({ 0 / 0, 1 / 0, "nan", "inf" }) do
    assert(not CB:AddRow(4949, server, "Alliance", "Ann Alpha", bad, "Iron Vanguard")
        and not CB:AddRow(4949, bad, "Alliance", "Ann Alpha", 5, "Iron Vanguard"), "a number that is none was taken")
end
-- The week is not known for a moment (login): nothing is emptied.
do
    local rows, week, n = CB:Store().rows, campaign, 0
    campaign = 0
    assert(CB:Store() == nil and #CB:Fold().list >= 0)
    campaign = week
    assert(CB:Store().rows == rows, "the week was emptied while its start was unknown")
    CB._fold = nil
end
assert(not CB:AddRow(4949, server, "Alliance", "Ann Alpha", 41, "Iron Vanguard"), "too many members")
assert(not CB:AddRow(4949, server, "Alliance", "Hal Horde", 5, "Blood Oath"), "other side")
CB:AddRow(4949, server, "Alliance", "Zed Omega", 5, "New Guild")
assert(CB:GuildCount("New Guild") == 0 and select(2, CB:GetStats()) == 1, "an unknown teller was believed")
know("Zed Omega", "New Guild")
CB._fold = nil
assert(CB:GuildCount("New Guild") == 1, "a waiting kill was not judged again")
-- The guilds ranked by leaders slain: most first, then the one that got there first.
do
    local kept = CB.Store
    local rows = {}
    CB.Store = function() return { rows = rows } end
    local function slain(boss, ago, faction, guild)
        rows[#rows + 1] = { boss = boss, ts = server - ago, faction = faction, guild = guild, members = 5, teller = "Ann Alpha", trusted = true }
    end
    slain(4949, 1000, "Alliance", "Iron Vanguard") slain(3057, 100, "Alliance", "Iron Vanguard")
    slain(1748, 300, "Horde", "Blood Oath") slain(2784, 200, "Horde", "Blood Oath")
    slain(7999, 50, "Horde", "Iron Vanguard") slain(4949, 40, "Alliance", "New Guild")
    CB._fold = nil
    local list = CB:Ranking()
    assert(#list == 4 and list[1].guild == "Blood Oath" and list[1].kills == 2 and list[2].guild == "Iron Vanguard"
        and list[2].faction == "Alliance" and list[2].kills == 2 and list[3].faction == "Horde" and list[3].kills == 1
        and list[4].guild == "New Guild", "the guilds are out of order")
    CB.Store, CB._fold = kept, nil
end
-- A new week starts empty.
campaign = campaign + 7 * 86400
server = server + 7 * 86400
assert(#CB:Fold().list == 0, "last week's kills are still shown")

-- 4. Through the real relay, and what the member-list chain may carry.
stubNet(false)
reset()
for _, n in ipairs({ "Bridge Tester" }) do know(n, "Bridge Guild") end
local function relayed(id, path, payload)
    s:OnBNetMessage("R2:Forever_eu_A:BR:eu|boss-" .. id .. "|" .. server .. "|*|" .. path .. "|BC|" .. payload, 123)
end
local good = string.format("1:%s:%d:A:Bridge Tester:4949:12:Bridge Guild", POOL, server - 10)
assert(CB:ChainKey(good) == nil, "a kill our list does not hold may be passed on")
relayed(1, "Bridge Tester", good)
assert(CB:GuildCount("Bridge Guild") == 1, "the relay does not deliver a kill")
assert(CB:ChainKey(good) == "BC|4949|" .. math.floor((server - 10) / 900) .. "|bridge guild", "wrong chain key: " .. tostring(CB:ChainKey(good)))
relayed(2, "Bridge Tester", string.format("1:%s:%d:A:Bridge Tester:10181:12:Bridge Guild", "otherpool", server - 10))
relayed(3, "Bridge Tester", string.format("1:%s:%d:A:Bridge Tester:10181:12:Bridge Guild", POOL, server - 4000))
assert(#CB:Fold().list == 1, "a kill of another realm type, or an old one, was taken live")

-- 4b. The pages of the catch-up, two clients in one: a walk cut short goes on from where it stopped,
-- a page that comes late is read, an older kill missing is found without a new login.
do
    reset()
    for _, n in ipairs({ "Ann Alpha", "Bob Beta" }) do know(n, "Iron Vanguard") end
    local KEEP_AFTER = C_Timer.After
    local wire, later, quiet = {}, {}, true
    C_Timer.After = function(delay, fn) later[#later + 1] = { delay, fn } end
    Overlord.Relay = setmetatable({ context = { hops = 0 }, peers = {},
        GetDirectPeers = function() return { "Peer One" } end,
        Send = function(_, kind, payload, to) if not quiet then return false end wire[#wire + 1] = { kind, payload, to } return true end },
        { __index = function(_, k) if k == "IsTargetedDispatch" or k == "IsEnabled" then return nil end return realNet[k] end })
    local theirs, ours
    local function use(db) OverlordDB.cityBosses = db CB._fold = nil CB.checked = nil end
    for i = 1, 70 do CB:AddRow(4949, server - 100000 + i * 1000, "Alliance", "Ann Alpha", 20, "Iron Vanguard") end
    theirs = OverlordDB.cityBosses
    local B = SB.boards.B
    local function fresh()
        use(nil) CB:Store() ours = OverlordDB.cityBosses
        B.round, B.nextAt, B.endedAt, B.resume, B.walked, B.walkAt, B.walkedOnce, B.late, B.wantWalk, B.dull = nil
        SB.ask, SB.served, SB.budget = nil, nil, nil
        wire, later = {}, {}
    end
    local asked = {}
    -- One ask and its answer. lose: the answer comes after its time.
    local function turn(lose)
        local ask = table.remove(wire, 1)
        if not ask then return nil end
        assert(ask[1] == "SQ", ask[1])
        asked[#asked + 1] = tonumber((select(7, strsplit(":", ask[2], 8))))
        use(theirs)
        SB:OnReceive("SQ", ask[2], "Asker One", "BETA")
        theirs = OverlordDB.cityBosses
        local reply = table.remove(wire, 1)
        use(ours)
        if not reply then return false end
        if lose then return reply end
        SB:OnReceive("SL", reply[2], "Peer One", "BETA")
        return true
    end
    fresh()
    assert(SB:Step(B) and turn() and turn())
    assert(#CB:Fold().all == 40 and asked[2] == 2, "two pages: " .. #CB:Fold().all)
    -- Page 3 asked; its answer takes more than a minute: the round ends, soon begun again.
    local lateOne = turn(true)
    clock = clock + SB.ASK_TIMEOUT
    later[#later][2]()
    assert(not SB.ask and not B.round and B.resume == 3 and B.nextAt == clock + SB.RETRY_GAP, "the walk does not remember where it was cut")
    clock = clock + SB.RETRY_GAP
    asked = {}
    assert(SB:Step(B) and turn() and turn())
    assert(asked[1] == 1 and asked[2] == 3 and #CB:Fold().all == 60, "a cut walk begins again: page " .. tostring(asked[2]))
    assert(turn() and #CB:Fold().all == 70 and B.walkedOnce and not B.resume and not B.round, "the walk did not go to its end")
    -- The late page is worth reading, and moves the place to go on from.
    fresh()
    assert(SB:Step(B) and turn() and turn())
    lateOne = turn(true)
    clock = clock + SB.ASK_TIMEOUT
    later[#later][2]()
    SB:OnReceive("SL", lateOne[2], "Peer One", "BETA")
    assert(#CB:Fold().all == 60 and B.resume == 4 and not B.late, "a page that came late was thrown away")
    -- The ask itself refused by our own busy relay: the same.
    fresh()
    assert(SB:Step(B))
    local ask = table.remove(wire, 1)
    use(theirs) SB:OnReceive("SQ", ask[2], "Asker One", "BETA") use(ours)
    local reply = table.remove(wire, 1)
    quiet = false
    SB:OnReceive("SL", reply[2], "Peer One", "BETA")
    quiet = true
    assert(B.resume == 2 and not B.round, "a refused second page is forgotten")
    -- Walked to its end; then an older kill comes to the neighbour: found within the hour, once.
    fresh()
    assert(SB:Step(B))
    while turn() do end
    assert(#CB:Fold().all == 70 and B.walkedOnce)
    use(theirs) CB:AddRow(3057, server - 99500, "Alliance", "Bob Beta", 20, "Iron Vanguard") theirs = OverlordDB.cityBosses use(ours)
    B.walkAt, B.nextAt, SB.budget, SB.served = clock - SB.WALK_EVERY, clock, nil, nil
    clock, asked = clock + 30, {}
    assert(SB:Step(B) and not B.round.walk)
    while turn() do end
    assert(#CB:Fold().all == 71 and #asked == 4, "an older kill missing is never found: " .. #CB:Fold().all .. ", " .. #asked .. " pages")
    -- A row only one side believes: that ledger is walked once, not every round.
    use(theirs) know("Gil Kappa", "Iron Vanguard") CB:AddRow(3057, server - 98500, "Alliance", "Gil Kappa", 20, "Iron Vanguard")
    theirs = OverlordDB.cityBosses
    local realTake = B.take
    B.take = function() return false end
    use(ours)
    local pagesRead = {}
    for hour = 1, 3 do
        clock = clock + SB.WALK_EVERY
        asked, SB.budget, SB.served, B.nextAt = {}, nil, nil, 0
        SB:Step(B)
        while turn() do end
        while B.round do B.round = nil end
        pagesRead[hour] = #asked
    end
    B.take = realTake
    assert(pagesRead[1] == 4 and pagesRead[2] == 1 and pagesRead[3] == 1,
        "two ledgers that differ for good: " .. table.concat(pagesRead, " ") .. " pages")
    -- The all-time board has used up its minute: a page of the leaders still leaves.
    use(theirs)
    SB.budget, SB.served, wire = { at = clock, n = SB.ANSWERS_PER_MIN, bytes = SB.ANSWER_BYTES_PER_MIN }, {}, {}
    SB:OnReceive("SQ", string.format("1:B:%s:%d:0:0:1:", POOL, campaign), "Asker Two", "BETA")
    assert(#wire == 1 and wire[1][1] == "SL", "the leaders wait for the all-time board's budget")
    -- A window opened while another ask is out: its walk comes right after.
    use(ours)
    B.round, B.endedAt, B.nextAt, B.wantWalk = nil, nil, clock + 500, nil
    SB.ask = { board = SB.boards.L or {}, peer = "Somebody" }
    SB:Opened("B")
    assert(B.wantWalk and not B.round)
    SB.ask, wire = nil, {}
    assert(SB:Step(B) and B.round.walk and not B.wantWalk, "the catch-up of an opened window was dropped")
    SB.ask, B.round = nil, nil
    C_Timer.After = KEEP_AFTER
    stubNet(false)
end

-- 5. Wiring: last of all in the relay, never on the channel, cut in instances, loaded.
local function read(path) local f = assert(io.open(path, "rb")); local t = f:read("*a"); f:close(); return t end
assert(read("Overlord.toc"):find("\nSideBoards%.lua\r?\nLayerGate%.lua\r?\nHelpAlert%.lua\r?\nHelpCall%.lua\r?\nCityBosses%.lua\r?\nKillBar%.lua\r?\nLifetimeBoard%.lua\r?\n"), "modules not loaded in order")
assert(read("SyncRelay.lua"):find("BC = true, SQ = true, SL = true }, admitBelow", 1, true), "not sent last")
for _, kind in ipairs({ "BC", "SQ", "SL" }) do assert(s.CHANNEL_OFF_KINDS[kind], kind .. " may go on the channel") end
local _, cuts = read("Core.lua"):gsub('in ipairs%(%{ "SideBoards", "CityBosses", "HelpCall" %}%)', "")
assert(cuts == 3, "not cut in instances on both paths and resumed: " .. cuts)
print("City leaders: largest guild credited, two ways to see a kill, one telling per kill, trust, week, relay and chain OK")
