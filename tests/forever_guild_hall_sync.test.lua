-- Guild window notes between several clients on one guild channel: each client its own copy of
-- GuildHall.lua, one fake clock, lines delivered 0.3 s after they leave. Run under Lua 5.1.
local clock, now = 1000, 1795000000
local timers = {}

local function After(sec, fn)
    timers[#timers + 1] = { at = clock + sec, fn = fn }
end

local function Run(upTo)
    while true do
        local best, bi
        for i, t in ipairs(timers) do
            if t.at <= upTo and (not best or t.at < best.at) then best, bi = t, i end
        end
        if not best then break end
        table.remove(timers, bi)
        if best.at > clock then
            now = now + (best.at - clock)
            clock = best.at
        end
        best.fn()
    end
    if upTo > clock then
        now = now + (upTo - clock)
        clock = upTo
    end
end

local roster, clients, wire
-- (A generator in plain Lua, the same draws on every Lua 5.1: Park-Miller, exact in doubles.)
local seedAll = 20261218
local function Draw()
    seedAll = (seedAll * 16807) % 2147483647
    return seedAll / 2147483647
end

local function Reset(members)
    timers, clients = {}, {}
    wire = { lines = 0, kinds = {}, from = {} }
    roster = {}
    for _, m in ipairs(members) do roster[#roster + 1] = { name = m[1], rank = m[2], online = true } end
end

local function Count(kind, name)
    local n = 0
    for _, w in ipairs(wire.from) do
        if w.kind == kind and (not name or w.name == name) then n = n + 1 end
    end
    return n
end

local function NewClient(name, rank, opts)
    opts = opts or {}
    local c = { name = name, rank = rank, inInstance = false, online = opts.online ~= false }
    local env = setmetatable({}, { __index = _G })
    env.GetServerTime = function() return math.floor(now) end
    env.time = function() return math.floor(now) end
    env.GetTime = function() return clock end
    env.IsInInstance = function() return c.inInstance end
    env.IsInGuild = function() return true end
    env.GetGuildInfo = function() return "Cross", "Rank", c.rank end
    -- (As on Forever: UnitName gives the first name alone, the guild list and the chat the whole one.)
    env.UnitName = function(u) if u == "player" then return c.name:match("^%S+") end end
    env.canaccessvalue = function() return true end
    env.GetCurrentRegion = function() return 3 end
    env.GetNumGuildMembers = function() return #roster end
    env.GetGuildRosterInfo = function(i)
        local m = roster[i]
        return m.name .. "-Forever", "Rank", m.rank, 60, nil, nil, nil, nil, m.online, nil, "MAGE"
    end
    env.C_Timer = { After = After, NewTicker = function() return { Cancel = function() end } end }
    env.C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
    env.C_GuildInfo = { GuildRoster = function() end }
    env.CreateFrame = nil
    env.OverlordDB = {}
    env.Overlord = {
        PlayerFaction = "Alliance",
        GetLastResetTimestamp = function() return now - 86400 end,
        GetCurrentSavedVarsPool = function() return "global" end,
        Leaderboard = { playerInfo = {} },
        GuildLane = opts.lane,
        Sync = {
            GetPlayerFullName = function() return c.name end,
            SendAddonChecked = function(_, msg, chatType, target, prefix)
                assert(chatType == "GUILD" and target == nil and prefix == "OverlordGH" and #msg <= 255)
                if c.inInstance or not c.online or c.refuse then return false end
                wire.lines = wire.lines + 1
                wire.from[#wire.from + 1] = { kind = msg:sub(1, 1), name = c.name }
                After(wire.lat or 0.3, function()
                    for _, o in ipairs(clients) do
                        if o ~= c and o.online then
                            o.GH:OnEvent("CHAT_MSG_ADDON", "OverlordGH", msg, "GUILD", c.name .. "-Forever")
                        end
                    end
                end)
                return true
            end,
        },
    }
    local fn = assert(loadfile("GuildHall.lua"))
    setfenv(fn, env)
    fn()
    c.GH, c.env = env.Overlord.GuildHall, env
    c.GH.Random = opts.draw or Draw
    clients[#clients + 1] = c
    return c
end

local function BookOf(c) return c.GH:Book(false) end

-- The 30 s ticker of every client (reminders, catch-up), on the fake clock.
local function StartTicks()
    local world = clients
    local function tick()
        if clients ~= world then return end
        for _, c in ipairs(clients) do
            if c.online and not c.inInstance then c.GH:CatchUp() end
        end
        After(30, tick)
    end
    After(30, tick)
end

local function SetRank(name, rank)
    for _, m in ipairs(roster) do if m.name == name then m.rank = rank end end
    for _, c in ipairs(clients) do
        if c.name == name then c.rank = rank end
        c.GH:MarkRosterDirty()
    end
end

-- Every online client's notes, as one comparable string.
local function Fingerprint(c)
    local b = BookOf(c)
    if not b then return "" end
    local parts = {}
    if b.order and (b.order.text or "") ~= "" then parts[#parts + 1] = "O" .. b.order.at .. b.order.text end
    for id, e in pairs(b.events) do
        if (e.start or 0) > 0 then
            parts[#parts + 1] = "E" .. id .. ":" .. e.at
            for k, r in pairs(b.rsvp[id] or {}) do parts[#parts + 1] = "R" .. id .. k .. ":" .. r.at end
        end
    end
    if b.war and (b.war.enemy or "") ~= "" then
        parts[#parts + 1] = "W" .. b.war.at
        for k, kk in pairs(b.warKills) do parts[#parts + 1] = "K" .. k .. kk.count end
    end
    table.sort(parts)
    return table.concat(parts, ",")
end

local function AllSame(list)
    local first = Fingerprint(list[1])
    for i = 2, #list do
        if Fingerprint(list[i]) ~= first then return false, list[i].name, Fingerprint(list[i]), first end
    end
    return true
end

local function Rsvps(c, id)
    local n = 0
    for _ in pairs(BookOf(c) and BookOf(c).rsvp[id] or {}) do n = n + 1 end
    return n
end

-- ============================================================
-- 1. A note missed while away comes back even when a live note arrives before the ask.
-- ============================================================
Reset({ { "Troma", 1 }, { "Meli", 4 }, { "Gogeta", 4 } })
local troma, meli, gogeta = NewClient("Troma", 1), NewClient("Meli", 4), NewClient("Gogeta", 4)
local e1 = troma.GH:SaveEvent(nil, now + 7200, "Raid on Hammerfall", "Arathi", "")
Run(clock + 5)
assert(BookOf(gogeta).events[e1], "everybody online reads the muster")
gogeta.online = false
Run(clock + 60)
local e2 = troma.GH:SaveEvent(nil, now + 9000, "Assault on Krol'dok", "Riverglades", "")
Run(clock + 5)
assert(BookOf(meli).events[e2] and not BookOf(gogeta).events[e2], "Gogeta was away")
Run(clock + 600)
gogeta.online = true
-- (Before his ask, a live sign-up on the first muster: his newest stamp is now past the missed note.)
meli.GH:SetGoing(e1, true)
Run(clock + 5)
assert(BookOf(gogeta).rev > BookOf(meli).events[e2].at, "his newest stamp is past the missed muster")
gogeta.GH:AskOnce()
Run(clock + 120)
assert(BookOf(gogeta).events[e2] and BookOf(gogeta).events[e2].title == "Assault on Krol'dok",
    "the missed muster came back")
-- (Two holders drawing within the 0.3 s a line takes may both start: the later name stops.)
assert(Count("A") <= 2, "one answer, two at most: " .. Count("A"))

-- ============================================================
-- 2. A big book, two clients only: answers cut at 120 lines go on until everything arrived.
-- ============================================================
local members = { { "Troma", 1 }, { "Newbie", 4 } }
for i = 1, 250 do members[#members + 1] = { "M" .. i, 4 } end
Reset(members)
troma = NewClient("Troma", 1)
local newbie = NewClient("Newbie", 4, { online = false })
local big = troma.GH:SaveEvent(nil, now + 7200, "Siege of Stromgarde", "Arathi", "")
local tb = BookOf(troma)
for i = 1, 250 do troma.GH:ApplyRsvp(tb, big, math.floor(now) - 1000 + i, "M" .. i, true) end
Run(clock + 70)
newbie.online = true
newbie.GH:AskOnce()
Run(clock + 1200)
assert(Rsvps(newbie, big) == 250, "every sign-up arrived: " .. Rsvps(newbie, big))
assert(Count("A") >= 3 and Count("A") <= 4, "cut in a few answers: " .. Count("A"))
assert(BookOf(newbie).syncRev > 0, "his mark moved up")
local asks = Count("Q", "Newbie")
Run(clock + 600)
assert(Count("Q", "Newbie") == asks, "and stopped asking")

-- ============================================================
-- 3. Two hundred guild mates hold the book: one ask, about one answer.
-- ============================================================
members = { { "Troma", 1 }, { "Zed", 4 } }
for i = 1, 199 do members[#members + 1] = { string.format("H%03d", i), 4 } end
Reset(members)
local peers = {}
for _, m in ipairs(members) do peers[m[1]:lower()] = 1 end
local lane = { peers = peers, IsGuildMate = function(_, key) return peers[key] ~= nil end }
troma = NewClient("Troma", 1, { lane = lane })
for i = 1, 199 do NewClient(string.format("H%03d", i), 4, { lane = lane }) end
local zed = NewClient("Zed", 4, { online = false, lane = lane })
local e3 = troma.GH:SaveEvent(nil, now + 7200, "Defend Menethil Keep", "Wetlands", "")
Run(clock + 5)
for i = 1, 5 do clients[1 + i].GH:SetGoing(e3, true) end
Run(clock + 70)
wire = { lines = 0, kinds = {}, from = {} }
zed.online = true
zed.GH:AskOnce()
Run(clock + 300)
assert(Rsvps(zed, e3) == 5 and BookOf(zed).events[e3], "Zed holds the muster and its sign-ups: "
    .. Rsvps(zed, e3) .. " A=" .. Count("A") .. " Q=" .. Count("Q") .. " lines=" .. wire.lines)
-- (Two draws within the 0.3 s a line takes may both start; the later name stops within two lines.)
assert(Count("A") <= 6, "a few announces at most for 200 holders: " .. Count("A"))
assert(wire.lines <= 9 + 3 * (Count("A") - 1), "one whole answer on the channel: " .. wire.lines)
print(string.format("200 holders, one ask: %d answer(s), %d lines on the channel", Count("A"), wire.lines))

-- ============================================================
-- 4. An answer that stops in the middle (its sender enters a dungeon): one more ask, answered.
-- ============================================================
Reset({ { "Troma", 1 }, { "Meli", 4 }, { "Newbie", 4 } })
troma, meli = NewClient("Troma", 1), NewClient("Meli", 4)
newbie = NewClient("Newbie", 4, { online = false })
local e4 = troma.GH:SaveEvent(nil, now + 7200, "Gurubashi Arena night", "Stranglethorn Vale", "")
troma.GH:SetOrder("Everyone to Hammerfall tonight", 6)
Run(clock + 5)
meli.GH:SetGoing(e4, true)
Run(clock + 70)
newbie.online = true
newbie.GH._askedGuild = nil
newbie.GH:AskOnce()
local limit = clock + 120
while Count("A") == 0 and clock < limit do Run(clock + 0.5) end
assert(Count("A") >= 1, "an answer started")
Run(clock + 1.5)
-- (The one still streaming goes into a dungeon: of two that started, the first name goes on.)
local streamer
for _, w in ipairs(wire.from) do
    if w.kind == "A" and (not streamer or w.name < streamer) then streamer = w.name end
end
for _, c in ipairs(clients) do if c.name == streamer then c.inInstance = true end end
Run(clock + 120)
newbie.GH:CatchUp()
Run(clock + 120)
local trace = {}
for _, w in ipairs(wire.from) do trace[#trace + 1] = w.name .. ":" .. w.kind end
assert(BookOf(newbie).events[e4] and Rsvps(newbie, e4) == 1, "the muster and its sign-up arrived: " .. table.concat(trace, " "))
assert(newbie.GH:ActiveOrder(BookOf(newbie)), "the order arrived")
assert(Count("Q", "Newbie") == 2, "asked once more, no more: " .. table.concat(trace, " "))
newbie.GH:CatchUp()
Run(clock + 300)
newbie.GH:CatchUp()
-- (Plus the one check ask four minutes after notes came in an answer, answered by nobody.)
assert(Count("Q", "Newbie") <= 3, "never asked again and again: " .. Count("Q", "Newbie"))
local checks = Count("Q", "Newbie")
Run(clock + 1200)
assert(Count("Q", "Newbie") == checks, "the check found nothing: no more asks")

-- ============================================================
-- 5. A guild mate who comes online in the middle of an answer does not move his mark.
-- ============================================================
Reset({ { "Troma", 1 }, { "Asker", 4 }, { "Late", 4 } })
troma = NewClient("Troma", 1)
local asker = NewClient("Asker", 4, { online = false })
local late = NewClient("Late", 4, { online = false })
for i = 1, 6 do troma.GH:SaveEvent(nil, now + 3600 * (i + 1), "Muster " .. i, "", "") end
Run(clock + 70)
asker.online = true
asker.GH:AskOnce()
limit = clock + 120
while Count("A") == 0 and clock < limit do Run(clock + 0.5) end
assert(Count("A") == 1, "an answer started")
Run(clock + 3)
late.online = true
Run(clock + 60)
assert(BookOf(asker).syncRev > 0, "the asker heard it whole: his mark moved")
assert(not BookOf(late) or (BookOf(late).syncRev or 0) == 0, "the late one did not")

-- ============================================================
-- 6. A guild mate missing a note answers first: the one who holds it still answers.
-- ============================================================
Reset({ { "Troma", 1 }, { "Cid", 4 }, { "Bob", 4 } })
local function Zero() return 0 end
local function High() return 0.99 end
troma = NewClient("Troma", 1, { draw = High })
local cid = NewClient("Cid", 4, { draw = Zero })
local bob = NewClient("Bob", 4, { draw = High })
local base = troma.GH:SaveEvent(nil, now + 7200, "Raid on Hammerfall", "Arathi", "")
Run(clock + 5)
-- (Bob's mark set by a whole answer; then Bob and Cid go away.)
BookOf(bob).syncRev = now - 61
cid.online, bob.online = false, false
Run(clock + 300)
local missed = troma.GH:SaveEvent(nil, now + 9000, "Assault on Krol'dok", "Riverglades", "")
Run(clock + 300)
cid.online = true
-- (Cid holds a newer note than Bob, but not the muster: a live sign-up while Bob is away.)
cid.GH:SetGoing(base, true)
Run(clock + 5)
bob.online = true
bob.GH:SendAsk(0)
Run(clock + 300)
assert(BookOf(bob).events[missed], "Bob got the muster though Cid answered first")
-- And once more, from scratch: Troma away when Cid answers; Bob gets it when Troma is back.
cid.online = false
Run(clock + 5)
local missed2 = troma.GH:SaveEvent(nil, now + 9500, "Defend Menethil Keep", "Wetlands", "")
Run(clock + 5)
cid.online, troma.online = true, false
cid.GH:SetGoing(base, false)
Run(clock + 70)
bob.online = false
Run(clock + 5)
bob.online = true
bob.GH:SendAsk(0)
Run(clock + 300)
troma.online = true
troma.GH:SendAsk(0)
Run(clock + 300)
bob.GH._myAsk = nil
bob.GH:SendAsk(0)
Run(clock + 300)
assert(BookOf(bob).events[missed2], "and later, from Troma back online")
assert(AllSame({ troma, cid, bob }), "all three hold the same notes")

-- ============================================================
-- 7. An officer demoted: the musters he wrote still count, the same for everybody, and nobody
--    answers the same ask again and again for them.
-- ============================================================
Reset({ { "Troma", 0 }, { "Alice", 1 }, { "Dan", 4 }, { "Meli", 4 } })
troma, meli = NewClient("Troma", 0), NewClient("Meli", 4)
local alice = NewClient("Alice", 1)
local dan = NewClient("Dan", 4, { online = false })
local byAlice = alice.GH:SaveEvent(nil, now + 7200, "Alice's raid", "", "")
Run(clock + 5)
SetRank("Alice", 2)
Run(clock + 20)
dan.online = true
dan.GH:SendAsk(0)
Run(clock + 200)
assert(BookOf(dan).events[byAlice], "Dan got the muster Alice wrote as an officer")
for _, c in ipairs({ troma, meli, alice, dan }) do
    assert(#c.GH:Upcoming(BookOf(c)) == 1, c.name .. " shows her muster")
end
assert(AllSame({ troma, meli, alice, dan }), "all four hold the same notes")
wire = { lines = 0, kinds = {}, from = {} }
for _ = 1, 2 do
    dan.GH._myAsk = nil
    dan.GH:SendAsk(0)
    Run(clock + 200)
end
assert(Count("A") == 0, "asking again brings no answer: " .. Count("A"))

-- ============================================================
-- 8. Our own note refused (a dungeon), sent again once out, even after others moved on.
-- ============================================================
Reset({ { "Troma", 1 }, { "Meli", 4 }, { "Gogeta", 4 } })
troma, meli = NewClient("Troma", 1), NewClient("Meli", 4)
gogeta = NewClient("Gogeta", 4, { online = false })
StartTicks()
local e8 = troma.GH:SaveEvent(nil, now + 7200, "Gurubashi Arena night", "Stranglethorn Vale", "")
Run(clock + 5)
meli.refuse = true
meli.GH:SetGoing(e8, true)
meli.refuse = false
meli.inInstance = true
Run(clock + 5)
assert(BookOf(meli).unsent and next(BookOf(meli).unsent), "the refused note is kept in the saved book")
gogeta.online = true
gogeta.GH:AskOnce()
Run(clock + 300)
meli.inInstance = false
Run(clock + 120)
assert(Rsvps(troma, e8) == 1 and Rsvps(gogeta, e8) == 1, "Meli's sign-up reached everybody")

-- ============================================================
-- 9. A login ask within a minute of the only holder's last answer is answered after the minute.
-- ============================================================
Reset({ { "Troma", 1 }, { "Meli", 4 }, { "Gogeta", 4 } })
troma = NewClient("Troma", 1)
meli = NewClient("Meli", 4, { online = false })
gogeta = NewClient("Gogeta", 4, { online = false })
local e9 = troma.GH:SaveEvent(nil, now + 7200, "Siege of Stromgarde", "Arathi", "")
Run(clock + 5)
meli.online = true
meli.GH:AskOnce()
Run(clock + 30)
gogeta.online = true
gogeta.GH:AskOnce()
Run(clock + 200)
assert(BookOf(meli).events[e9] and BookOf(gogeta).events[e9], "both got the muster")

-- ============================================================
-- 10. A continuation that cannot leave is asked again later.
-- ============================================================
members = { { "Troma", 1 }, { "Newbie", 4 } }
for i = 1, 250 do members[#members + 1] = { "M" .. i, 4 } end
Reset(members)
troma = NewClient("Troma", 1)
newbie = NewClient("Newbie", 4, { online = false })
StartTicks()
big = troma.GH:SaveEvent(nil, now + 7200, "Siege of Stromgarde", "Arathi", "")
tb = BookOf(troma)
for i = 1, 250 do troma.GH:ApplyRsvp(tb, big, math.floor(now) - 1000 + i, "M" .. i, true) end
Run(clock + 70)
newbie.online = true
newbie.GH:AskOnce()
local limit10 = clock + 300
while Count("Z") == 0 and clock < limit10 do Run(clock + 0.5) end
newbie.refuse = true
Run(clock + 10)
newbie.refuse = false
Run(clock + 1500)
assert(Rsvps(newbie, big) == 250, "every sign-up arrived in the end: " .. Rsvps(newbie, big))

-- ============================================================
-- 11. A random evening: logins, dungeons, refused sends, notes; then everybody agrees.
-- ============================================================
members = { { "Troma", 0 }, { "Kael", 1 } }
for i = 1, 10 do members[#members + 1] = { "P" .. i, 4 } end
Reset(members)
local everyone = {}
for _, m in ipairs(members) do everyone[#everyone + 1] = NewClient(m[1], m[2], { online = Draw() < 0.6 }) end
StartTicks()
local ids = {}
for step = 1, 120 do
    local c = everyone[1 + math.floor(Draw() * #everyone)]
    local r = Draw()
    if not c.online then
        if r < 0.3 then c.online = true c.GH._askedGuild = nil c.GH._asked = nil c.GH:AskOnce() end
    elseif r < 0.08 then
        c.online = false
    elseif r < 0.16 then
        c.inInstance = not c.inInstance
        if c.inInstance then c.GH:OnInstanceSuspend() end
    elseif r < 0.22 then
        c.refuse = true
    elseif r < 0.30 then
        c.refuse = false
    elseif c.rank <= 1 and r < 0.45 then
        local id = c.GH:SaveEvent(nil, now + 3600 + math.floor(Draw() * 86400), "Muster " .. step, "", "")
        if id then ids[#ids + 1] = id end
    elseif c.rank <= 1 and r < 0.5 then
        c.GH:SetOrder("Order " .. step, 12)
    elseif #ids > 0 then
        c.GH:SetGoing(ids[1 + math.floor(Draw() * #ids)], Draw() < 0.7)
    end
    Run(clock + 5 + Draw() * 40)
end
-- (The evening ends: everybody back, out of dungeons, sends allowed; each asks once.)
for _, c in ipairs(everyone) do
    c.online, c.inInstance, c.refuse = true, false, false
end
Run(clock + 120)
wire = { lines = 0, kinds = {}, from = {} }
for _, c in ipairs(everyone) do
    c.GH._myAsk = nil
    c.GH:SendAsk(0)
    Run(clock + 20)
end
Run(clock + 900)
local same, who, got, want = AllSame(everyone)
assert(same, "everybody agrees: " .. tostring(who) .. "\n" .. tostring(got) .. "\n" .. tostring(want))
print(string.format("Random evening: %d lines for the final asks", wire.lines))

-- ============================================================
-- 12. A wrong mark over a big book: 200 old sign-ups lost under it come back in a few answers that
--     go on from where the last one stopped, not the whole book each time.
-- ============================================================
members = { { "Troma", 1 }, { "Newbie", 4 } }
for i = 1, 250 do members[#members + 1] = { "M" .. i, 4 } end
Reset(members)
troma = NewClient("Troma", 1)
newbie = NewClient("Newbie", 4)
big = troma.GH:SaveEvent(nil, now + 7200, "Siege of Stromgarde", "Arathi", "")
tb = BookOf(troma)
for i = 1, 250 do troma.GH:ApplyRsvp(tb, big, math.floor(now) - 1000 + i, "M" .. i, true) end
Run(clock + 5)
local nb = BookOf(newbie)
nb.events[big] = {}
for k, v in pairs(tb.events[big]) do nb.events[big][k] = v end
nb.rsvp[big] = {}
for i = 201, 250 do nb.rsvp[big]["m" .. i] = tb.rsvp[big]["m" .. i] end
nb.rev, nb.syncRev = tb.rev, math.floor(now) - 61
Run(clock + 70)
wire = { lines = 0, kinds = {}, from = {} }
newbie.GH._myAsk = nil
newbie.GH:SendAsk(0)
Run(clock + 1500)
assert(Rsvps(newbie, big) == 250, "the lost sign-ups came back: " .. Rsvps(newbie, big))
assert(wire.lines <= 260, "about once each, not the whole book per answer: " .. wire.lines)
print(string.format("Wrong mark, 200 lost: %d answers, %d lines", Count("A"), wire.lines))

-- ============================================================
-- 13. The same guild mate asks twice within a minute (two reloads), a note written in between:
--     the second ask is answered once the minute is over.
-- ============================================================
Reset({ { "Troma", 1 }, { "Meli", 4 } })
troma = NewClient("Troma", 1)
meli = NewClient("Meli", 4, { online = false })
StartTicks()
local e13 = troma.GH:SaveEvent(nil, now + 7200, "Gurubashi Arena night", "Stranglethorn Vale", "")
Run(clock + 70)
meli.online = true
meli.GH:AskOnce()
Run(clock + 20)
meli.online = false
local e13b = troma.GH:SaveEvent(nil, now + 9000, "Siege of Stromgarde", "Arathi", "")
Run(clock + 10)
-- (A reload: listening again from now, the ask made by the catch-up once 22 s are heard.)
meli.online = true
meli.GH._askedGuild, meli.GH._asked, meli.GH._myAsk = nil, nil, nil
meli.GH._hearSince = clock
meli.GH:AskOnce()
assert(Count("Q", "Meli") == 1, "no ask before 22 s of listening")
Run(clock + 300)
-- (Then asked; and one check ask later, since notes came in an answer.)
assert(Count("Q", "Meli") >= 2 and Count("Q", "Meli") <= 3, "then asked: " .. Count("Q", "Meli"))
assert(BookOf(meli).events[e13] and BookOf(meli).events[e13b], "both musters reached Meli")

-- ============================================================
-- 14. An officer back online holds a note nobody else holds: 200 guild mates each lack it, a few
--     of them ask, not all.
-- ============================================================
members = { { "Troma", 1 } }
for i = 1, 200 do members[#members + 1] = { string.format("H%03d", i), 4 } end
Reset(members)
troma = NewClient("Troma", 1)
local holders = {}
for i = 1, 200 do holders[i] = NewClient(string.format("H%03d", i), 4) end
troma.GH:SaveEvent(nil, now + 3600, "Evening muster", "Hillsbrad", "")
Run(clock + 70)
-- (At night Troma writes a muster nobody is there to hear, then logs out.)
for i = 1, 200 do holders[i].online = false end
local e14 = troma.GH:SaveEvent(nil, now + 7200, "Night raid", "Hillsbrad", "")
Run(clock + 5)
troma.online = false
for i = 1, 200 do holders[i].online = true end
Run(clock + 70)
troma.online = true
troma.GH._askedGuild, troma.GH._asked, troma.GH._myAsk = nil, nil, nil
wire = { lines = 0, kinds = {}, from = {} }
troma.GH:AskOnce()
Run(clock + 400)
local got = 0
for i = 1, 200 do if BookOf(holders[i]).events[e14] then got = got + 1 end end
assert(got == 200, "everybody got the muster: " .. got)
assert(Count("Q") <= 8, "a few asks, not two hundred: " .. Count("Q"))
-- (The holders answer what differs, which Troma already holds; Troma sends the night raid back.)
assert(Count("A") <= 8, "a few answers: " .. Count("A"))
assert(wire.lines <= 3 * Count("A") + 4, "each short: " .. wire.lines)
print(string.format("Officer back with a note: %d asks, %d answers, %d lines", Count("Q"), Count("A"), wire.lines))

-- ============================================================
-- 15. Two guild mates ask a few seconds apart with different holes: each gets his own.
-- ============================================================
Reset({ { "Troma", 1 }, { "Xan", 4 }, { "Yul", 4 }, { "Meli", 4 } })
troma, meli = NewClient("Troma", 1), NewClient("Meli", 4)
local xan, yul = NewClient("Xan", 4), NewClient("Yul", 4)
local e15 = troma.GH:SaveEvent(nil, now + 7200, "Gurubashi Arena night", "Stranglethorn Vale", "")
Run(clock + 5)
meli.GH:SetGoing(e15, true)
Run(clock + 70)
-- (Xan lost Meli's sign-up under a mark that says he holds it; Yul was away for a new muster.)
BookOf(xan).rsvp[e15] = {}
BookOf(xan).syncRev = math.floor(now) - 61
yul.online = false
local m15 = troma.GH:SaveEvent(nil, now + 9000, "Siege of Stromgarde", "Arathi", "")
Run(clock + 70)
yul.online = true
xan.GH._myAsk, yul.GH._myAsk = nil, nil
xan.GH:SendAsk(0)
Run(clock + 3)
yul.GH:SendAsk(0)
Run(clock + 600)
assert(Rsvps(xan, e15) == 1, "Xan got the sign-up back")
assert(BookOf(yul).events[m15], "Yul got the new muster")
assert(AllSame({ troma, meli, xan, yul }), "all four hold the same notes")

-- ============================================================
-- 16. The only holder's announce is refused: tried again, or asked again; it arrives.
-- ============================================================
Reset({ { "Troma", 1 }, { "Newbie", 4 } })
troma = NewClient("Troma", 1)
newbie = NewClient("Newbie", 4, { online = false })
StartTicks()
local e16 = troma.GH:SaveEvent(nil, now + 7200, "Defend Menethil Keep", "Wetlands", "")
Run(clock + 70)
newbie.online = true
newbie.GH:AskOnce()
troma.refuse = true
Run(clock + 40)
troma.refuse = false
Run(clock + 700)
assert(BookOf(newbie) and BookOf(newbie).events[e16], "the muster arrived in the end")

-- ============================================================
-- 17. Guild mates with no book at all hear an officer who holds a note: they ask for it.
-- ============================================================
members = { { "Troma", 1 } }
for i = 1, 60 do members[#members + 1] = { string.format("N%03d", i), 4 } end
Reset(members)
troma = NewClient("Troma", 1, { online = false })
local fresh = {}
-- (They logged in earlier and made their login ask: nobody held anything then.)
for i = 1, 60 do
    fresh[i] = NewClient(string.format("N%03d", i), 4)
    fresh[i].GH._askedGuild = fresh[i].GH:BookKey()
end
StartTicks()
Run(clock + 5)
troma.online = true
-- (They were not listening when it went out: none of them holds a book at all.)
for i = 1, 60 do fresh[i].online = false end
local e17 = troma.GH:SaveEvent(nil, now + 7200, "First muster", "Hillsbrad", "")
Run(clock + 5)
for i = 1, 60 do fresh[i].online = true end
for i = 1, 60 do assert(BookOf(fresh[i]) == nil, "no book yet") end
Run(clock + 30)
wire = { lines = 0, kinds = {}, from = {} }
troma.GH._myAsk = nil
troma.GH:SendAsk(0)
Run(clock + 900)
local got17 = 0
for i = 1, 60 do if BookOf(fresh[i]) and BookOf(fresh[i]).events[e17] then got17 = got17 + 1 end end
assert(got17 == 60, "everybody got it: " .. got17)
assert(Count("Q") <= 10, "a few asks: " .. Count("Q"))

-- ============================================================
-- 18. 200 holders, lines taking a full second to arrive: still a few announces, one answer each.
-- ============================================================
members = { { "Troma", 1 }, { "Zed", 4 } }
for i = 1, 199 do members[#members + 1] = { string.format("H%03d", i), 4 } end
Reset(members)
troma = NewClient("Troma", 1)
for i = 1, 199 do NewClient(string.format("H%03d", i), 4) end
zed = NewClient("Zed", 4, { online = false })
local e18 = troma.GH:SaveEvent(nil, now + 7200, "Defend Menethil Keep", "Wetlands", "")
Run(clock + 70)
wire = { lines = 0, kinds = {}, from = {}, lat = 1 }
zed.online = true
zed.GH:AskOnce()
Run(clock + 400)
assert(BookOf(zed).events[e18], "Zed holds the muster")
assert(Count("A") <= 8, "a few announces: " .. Count("A"))
print(string.format("200 holders, 1 s lines: %d announces, %d lines", Count("A"), wire.lines))

-- ============================================================
-- 19. A war: kills written by each, read by one who was away.
-- ============================================================
Reset({ { "Troma", 1 }, { "Meli", 4 }, { "Gogeta", 4 } })
troma, meli = NewClient("Troma", 1), NewClient("Meli", 4)
gogeta = NewClient("Gogeta", 4, { online = false })
troma.GH:DeclareWar("Blood Oath")
Run(clock + 5)
local mb = BookOf(meli)
meli.GH:ApplyWarKills(mb, mb.war.since, "Meli", 5, meli.GH:Stamp(mb))
meli.GH:SendOwn("K", meli.GH.KillsLine(mb.war.since, mb.warKills.meli))
Run(clock + 70)
gogeta.online = true
gogeta.GH:AskOnce()
Run(clock + 300)
assert(gogeta.GH:WarScore(BookOf(gogeta)) == 5, "Gogeta reads the war and Meli's 5 kills: " .. gogeta.GH:WarScore(BookOf(gogeta)))

-- ============================================================
-- 20. A login wave: 30 guild mates each missing a different sign-up ask within a few seconds.
--     Each gets his own short answer; nobody pushes for another's.
-- ============================================================
members = { { "Troma", 1 } }
for i = 1, 120 do members[#members + 1] = { "M" .. i, 4 } end
Reset(members)
troma = NewClient("Troma", 1)
local wave = {}
local WAVE = 60
for i = 1, WAVE do wave[i] = NewClient("M" .. i, 4) end
local e20 = troma.GH:SaveEvent(nil, now + 7200, "Siege of Stromgarde", "Arathi", "")
tb = BookOf(troma)
for i = 1, 120 do troma.GH:ApplyRsvp(tb, e20, math.floor(now) - 2000 + i, "M" .. i, true) end
for i = 1, WAVE do
    local b = wave[i].GH:Book(true)
    b.events[e20] = tb.events[e20]
    b.rsvp[e20] = {}
    for k, r in pairs(tb.rsvp[e20]) do b.rsvp[e20][k] = r end
    -- (Each lost one sign-up, a different one, under his mark.)
    b.rsvp[e20]["m" .. i] = nil
    b.rev, b.syncRev = tb.rev, math.floor(now) - 100
end
Run(clock + 70)
wire = { lines = 0, kinds = {}, from = {} }
for i = 1, WAVE do
    wave[i].GH._myAsk = nil
    wave[i].GH:SendAsk(0)
    Run(clock + 0.2)
end
Run(clock + 3600)
for i = 1, WAVE do assert(Rsvps(wave[i], e20) == 120, wave[i].name .. " got his sign-up back: " .. Rsvps(wave[i], e20)) end
assert(wire.lines <= WAVE * 12, "short answers: " .. wire.lines)
print(string.format("Login wave of %d, each one hole: %d answers, %d lines", WAVE, Count("A"), wire.lines))

-- ============================================================
-- 21. Bob lacks a new muster and an old sign-up; Cid lacks the muster too but holds the sign-up
--     and answers first; Troma holds both. Bob gets the muster.
-- ============================================================
Reset({ { "Troma", 1 }, { "Cid", 4 }, { "Bob", 4 }, { "Meli", 4 } })
local function Zero21() return 0 end
local function High21() return 0.99 end
troma = NewClient("Troma", 1, { draw = High21 })
cid = NewClient("Cid", 4, { draw = Zero21 })
bob = NewClient("Bob", 4, { draw = High21 })
meli = NewClient("Meli", 4, { draw = High21 })
StartTicks()
local e21 = troma.GH:SaveEvent(nil, now + 7200, "Gurubashi Arena night", "Stranglethorn Vale", "")
Run(clock + 5)
meli.GH:SetGoing(e21, true)
Run(clock + 70)
BookOf(bob).rsvp[e21] = {}
BookOf(bob).syncRev = math.floor(now) - 61
cid.online, bob.online = false, false
local m21 = troma.GH:SaveEvent(nil, now + 9000, "Siege of Stromgarde", "Arathi", "")
Run(clock + 70)
cid.online, bob.online = true, true
bob.GH._myAsk = nil
bob.GH:SendAsk(0)
Run(clock + 900)
assert(BookOf(bob).events[m21], "Bob got the new muster")
assert(Rsvps(bob, e21) == 1, "and the old sign-up")
assert(AllSame({ troma, cid, bob, meli }), "all four hold the same notes")

-- ============================================================
-- 22. Fifty guild mates lacking the same ten sign-ups, each with his own mark, ask within a minute:
--     the ten go out about once, not once per asker.
-- ============================================================
members = { { "Troma", 1 }, { "Meli", 4 } }
for i = 1, 60 do members[#members + 1] = { "S" .. i, 4 } end
Reset(members)
troma, meli = NewClient("Troma", 1), NewClient("Meli", 4)
local same = {}
for i = 1, 50 do same[i] = NewClient("S" .. i, 4) end
local e22 = troma.GH:SaveEvent(nil, now + 7200, "Siege of Stromgarde", "Arathi", "")
Run(clock + 5)
tb = BookOf(troma)
local mbk = BookOf(meli)
tb.rsvp[e22], mbk.rsvp[e22] = tb.rsvp[e22] or {}, mbk.rsvp[e22] or {}
for i = 1, 60 do
    local r = { name = "S" .. i, going = true, at = math.floor(now) - 3000 + i }
    tb.rsvp[e22]["s" .. i] = r
    mbk.rsvp[e22]["s" .. i] = r
end
for i = 1, 50 do
    local b = BookOf(same[i])
    b.rsvp[e22] = b.rsvp[e22] or {}
    for k = 1, 60 do
        if k > 10 then b.rsvp[e22]["s" .. k] = tb.rsvp[e22]["s" .. k] end
    end
    b.syncRev = math.floor(now) - 4000 + i * 13
end
Run(clock + 70)
wire = { lines = 0, kinds = {}, from = {} }
for i = 1, 50 do
    same[i].GH._myAsk = nil
    same[i].GH:SendAsk(0)
    Run(clock + 1)
end
Run(clock + 1800)
for i = 1, 50 do assert(Rsvps(same[i], e22) == 60, same[i].name .. " holds all sixty: " .. Rsvps(same[i], e22)) end
-- (Fifty asks, at most fifty asks made again by those an answer to another brought up to date,
-- one whole answer and a few short ones.)
assert(Count("A") <= 6 and wire.lines - Count("Q") <= 61 + 30, "the ten went out about once: "
    .. wire.lines .. " lines, " .. Count("A") .. " answers, " .. Count("Q") .. " asks")
print(string.format("Fifty asks for the same ten: %d answers, %d lines", Count("A"), wire.lines))

-- (A muster and its sign-ups written straight into the books of `holders`, stamped long ago.)
local function SeedRsvps(holders, id, count)
    for _, c in ipairs(holders) do
        local b = BookOf(c)
        b.rsvp[id] = b.rsvp[id] or {}
        for i = 1, count do
            b.rsvp[id]["g" .. i] = { name = "G" .. i, going = true, at = math.floor(now) - 3000 + i }
        end
    end
end
-- (Runs until the next answer is announced.)
local function UntilAnswer()
    local n0 = Count("A")
    for _ = 1, 300 do
        if Count("A") > n0 then return end
        Run(clock + 1)
    end
end
local function GuildOf(n)
    local m = { { "Troma", 1 }, { "Meli", 4 }, { "Bob", 4 }, { "Ana", 4 } }
    for i = 1, n do m[#m + 1] = { "G" .. i, 4 } end
    return m
end

-- ============================================================
-- 23. Ana reloads while a long answer to Bob is going out, and asks 25 s later: she missed its
--     announce, so its lines are not counted as hers; she gets all of them.
-- ============================================================
Reset(GuildOf(200))
troma, meli, bob = NewClient("Troma", 1), NewClient("Meli", 4), NewClient("Bob", 4)
local ana = NewClient("Ana", 4)
StartTicks()
local e23 = troma.GH:SaveEvent(nil, now + 7200, "Siege of Stromgarde", "Arathi", "")
Run(clock + 70)
SeedRsvps({ troma, meli }, e23, 200)
BookOf(bob).syncRev, BookOf(ana).syncRev = math.floor(now) - 4000, math.floor(now) - 4000
Run(clock + 70)
bob.GH._myAsk = nil
bob.GH:SendAsk(0)
UntilAnswer()
Run(clock + 10)
ana.online = false
Run(clock + 10)
ana.online = true
ana.GH._streams, ana.GH._myAsk, ana.GH._hearSince = nil, nil, clock
Run(clock + 25)
ana.GH:SendAsk(0)
Run(clock + 3600)
assert(Rsvps(bob, e23) == 200, "Bob holds the two hundred: " .. Rsvps(bob, e23))
assert(Rsvps(ana, e23) == 200, "Ana holds the two hundred: " .. Rsvps(ana, e23))
assert(AllSame({ troma, meli, bob, ana }), "all four the same")

-- ============================================================
-- 24. Bob holds a muster but not its sign-ups; Ana holds neither. Both ask at once: the sign-ups
--     she heard before the muster reached her come back to her.
-- ============================================================
Reset(GuildOf(20))
troma, meli, bob = NewClient("Troma", 1), NewClient("Meli", 4), NewClient("Bob", 4)
ana = NewClient("Ana", 4)
StartTicks()
local e24 = troma.GH:SaveEvent(nil, now + 7200, "Siege of Stromgarde", "Arathi", "")
Run(clock + 70)
SeedRsvps({ troma, meli }, e24, 20)
BookOf(ana).events[e24], BookOf(ana).rsvp[e24] = nil, nil
Run(clock + 70)
-- (Bob's mark past the muster: his answer brings the sign-ups alone.)
BookOf(bob).syncRev, BookOf(ana).syncRev = math.floor(now) - 60, math.floor(now) - 4000
bob.GH._myAsk, ana.GH._myAsk = nil, nil
bob.GH:SendAsk(0)
UntilAnswer()
Run(clock + 2)
ana.GH:SendAsk(0)
Run(clock + 1800)
assert(BookOf(ana).events[e24], "Ana got the muster")
assert(Rsvps(ana, e24) == 20, "and its twenty sign-ups: " .. Rsvps(ana, e24))
assert(AllSame({ troma, meli, bob, ana }), "all four the same")
print(string.format("Sign-ups before their muster: %d asks, %d answers, %d lines", Count("Q"), Count("A"), wire.lines))

-- ============================================================
-- 25. Names as Forever gives them, first name and family name: what an officer publishes shows in
--     his own window and in the others', the sign-up of one shows to the other.
-- ============================================================
Reset({ { "Troma Orcbane", 1 }, { "Troma Lionhart", 4 }, { "Meli Warbrand", 4 } })
troma, bob, meli = NewClient("Troma Orcbane", 1), NewClient("Troma Lionhart", 4), NewClient("Meli Warbrand", 4)
local e25 = troma.GH:SaveEvent(nil, now + 7200, "Siege of Stromgarde", "Arathi", "Bring potions")
assert(e25, "published")
local mine25 = troma.GH:Upcoming(BookOf(troma))
assert(#mine25 == 1 and mine25[1].e.author == "Troma Orcbane" and mine25[1].e.note == "Bring potions",
    "the officer sees the muster he published")
assert(troma.GH:SetOrder("Hold the mill", 24) and troma.GH:ActiveOrder(BookOf(troma)), "and his order")
Run(clock + 5)
for _, c in ipairs({ bob, meli }) do
    assert(#c.GH:Upcoming(BookOf(c)) == 1, c.name .. " sees it live")
    assert(c.GH:ActiveOrder(BookOf(c)), c.name .. " sees the order live")
end
assert(meli.GH:SetGoing(e25, true), "Meli signs up")
assert(bob.GH:SetGoing(e25, true), "another Troma signs up")
Run(clock + 5)
for _, c in ipairs({ troma, bob, meli }) do
    assert(#c.GH:Going(BookOf(c), e25) == 2, c.name .. " sees both sign-ups")
end
assert(#troma.GH:OverlordOnline() == 3, "the officer counts himself and the two heard")

print("Guild notes between clients: missed note back, big book in parts, one answer for 200, stopped answer, late listener OK")
