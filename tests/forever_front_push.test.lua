-- 3.0.1: the kills made anywhere on the map of the open front take its next point (FrontPush.lua): the
-- roads, what is counted, the merge, the trigger, the fall on every kind of map state, what it must
-- never touch, the packets, the catch-up. Real code (tests/campaign_prelude.lua).
local T = assert(loadfile("tests/campaign_prelude.lua"))()
local fronts, C, zones, sync = T.fronts, T.C, T.zones, T.sync
local ticking
C_Timer.NewTicker = function(_, run) ticking = run return { Cancel = function() ticking = nil end } end
assert(loadfile("FrontPush.lua"))()
local FP, SB, lease = Overlord.FrontPush, Overlord.SideBoards, Overlord.CaptureLease
T.blank()
T.go(3700)
local arathi = fronts:GetFront("arathi")
assert(fronts:GetOpenFrontId("EK") == "arathi", "fixture: Arathi open")
Overlord.InActiveFront, Overlord.InstanceSuspended = true, false
Overlord.Relay = Overlord.Relay or {}
local net = Overlord.Relay
net.HashFrac = function() return 0.5 end
net.IsEnabled = function() return true end
net.MapChanged = function() end
net.Broadcast = function() end
net.Send = function() return true end
local me = sync:GetPlayerFullName()

-- Where we stand, what leaves, who is in our group.
local place = { arathi.zones[2].center[1], arathi.zones[2].center[2] }
C_Map = C_Map or {}
C_Map.GetPlayerMapPosition = function() return place and { GetXY = function() return place[1] / 100, place[2] / 100 end } or nil end
fronts.GetMapID = function() return 1417 end
local sent, grouped = {}, false
IsInGroup = function() return grouped end
local function spy(name, road)
    sync[name] = function(_, kind, text, to) sent[#sent + 1] = { road = road, kind = kind, text = text, to = to } return true end
end
spy("SendToGroup", "group") spy("SendToChannel", "channel") spy("BroadcastToRelay", "relay") spy("SendWhisper", "whisper")
sync.SendToBNet = function(_, id, kind, text) sent[#sent + 1] = { road = "bnet", kind = kind, text = text, to = id } return true end
sync.ChannelTokenReady, sync.ChannelKillDue = function() return true end, function() return false end
local function count(kind, road)
    local n = 0
    for _, row in ipairs(sent) do if row.kind == kind and (not road or row.road == road) then n = n + 1 end end
    return n
end
local serial = 0
local function victim() serial = serial + 1 return string.format("Player-1-%08X", serial) end
local function fresh()
    OverlordDB.frontPush = nil
    for lane = 0, 3 do assert(FP:Stage(lane)) end
    FP.startedAt, FP.startedOn, FP.heard, FP.lastHoldAt, FP.declaredAt, FP.outsideAt = T.clock - 1000, T.wall - 1000, nil, nil, nil, T.clock
    sent, T.told = {}, {}
end
local function told() local n = 0 for _, text in ipairs(T.told) do if text:find("PUSH_FELL", 1, true) then n = n + 1 end end return n end
local function near(zone) place = { zone.center[1], zone.center[2] } end
local function other(faction) return faction == "Alliance" and "Horde" or "Alliance" end

-- 1. Roads: two on every front, each point on one, each road contiguous from the Alliance capital.
for _, id in ipairs(fronts.Order) do
    local front, seen = fronts:GetFront(id), {}
    for _, zone in ipairs(front.zones) do
        local road = FP.RoadOf(front, zone.id)
        if zone.isCapital then assert(road == nil, "a capital is on a road") else
            assert(road == 0 or road == 1, "no road: " .. zone.id)
            seen[road] = (seen[road] or 0) + 1
            local first = front.prereqs.Alliance[zone.id][1]
            assert(first == front.allianceCapitalId or FP.RoadOf(front, first) == road, zone.id .. " is cut from its road")
        end
    end
    assert(seen[0] and seen[1], id .. ": one road only")
end
-- (Every point can be taken: from nothing, each side walks the whole front but the capitals.)
for _, id in ipairs(fronts.Order) do
    local front = fronts:GetFront(id)
    for _, side in ipairs({ "Alliance", "Horde" }) do
        local owned = {}
        local real = zones.GetStableZoneView
        zones.GetStableZoneView = function(_, zone) return { owner = owned[zone.id] or zone.id == front.allianceCapitalId and "Alliance"
            or zone.id == front.hordeCapitalId and "Horde" or nil } end
        local steps, most = 0, 0
        for _, zone in ipairs(front.zones) do if not zone.isCapital then most = most + 1 end end
        while true do
            local zone, why = FP:Target(front, 0, side)
            if not zone then assert(why == "none", id .. ": " .. tostring(why)) break end
            assert(not zone.isCapital and owned[zone.id] ~= side)
            owned[zone.id], steps = side, steps + 1
        end
        assert(steps == most, id .. " " .. side .. ": " .. steps .. " of " .. most)
        zones.GetStableZoneView = real
    end
end

-- 2. What is counted: our blows, our deaths, on the road where we stand; three per victim.
fresh()
local top, low = arathi.zones[2], nil
for _, zone in ipairs(arathi.zones) do if FP.RoadOf(arathi, zone.id) ~= FP.RoadOf(arathi, top.id) then low = low or not zone.isCapital and zone end end
local laneTop, laneLow = FP.RoadOf(arathi, top.id), FP.RoadOf(arathi, low.id)
near(top)
FP:NoteBlow(victim(), true, T.clock) FP:NoteBlow(victim(), true, T.clock)
near(low)
FP:NoteBlow(victim(), true, T.clock)
assert(FP.Lead(FP:Stage(laneTop)) == 2 and FP.Lead(FP:Stage(laneLow)) == 1, "the roads are mixed")
FP:NoteOwnDeath(T.clock)
assert(FP.Lead(FP:Stage(laneLow)) == 0, "our death is not the enemy's")
-- (Not a player, a mate's blow, off the front, in an instance.)
FP:NoteBlow("Creature-0-1", true, T.clock) FP:NoteBlow(nil, true, T.clock) FP:NoteBlow(victim(), false, T.clock)
Overlord.InActiveFront = false FP:NoteBlow(victim(), true, T.clock) Overlord.InActiveFront = true
Overlord.InstanceSuspended = true FP:NoteBlow(victim(), true, T.clock) Overlord.InstanceSuspended = false
assert(FP.Lead(FP:Stage(laneLow)) == 0)
-- (The position hidden: the last road, for half a minute.)
place = nil
FP:NoteBlow(victim(), true, T.clock)
assert(FP.Lead(FP:Stage(laneLow)) == 1, "the last road is forgotten")
T.go(31) FP:NoteBlow(victim(), true, T.clock)
assert(FP.Lead(FP:Stage(laneLow)) == 1, "a road was guessed")
near(top)
do
    local one = victim()
    local before = FP.Lead(FP:Stage(laneTop))
    for i = 1, 6 do FP:NoteBlow(one, true, T.clock) FP:NoteBlow(one, true, T.clock) T.go(11) end
    assert(FP.Lead(FP:Stage(laneTop)) == before + 3, "one victim counted more than three times")
    -- A mate's blows feed the same memory.
    local two = victim()
    for i = 1, 3 do FP:NoteBlow(two, false, T.clock) T.go(11) end
    FP:NoteBlow(two, true, T.clock)
    assert(FP.Lead(FP:Stage(laneTop)) == before + 3, "a group shares no limit")
    T.go(600)
    FP:NoteBlow(one, true, T.clock)
    assert(FP.Lead(FP:Stage(laneTop)) == before + 4, "the limit never ends")
end

-- 3. One death told by its slayer and by its victim counts once.
fresh()
do
    local s = FP:Stage(0)
    FP:MergeRow(s, 2, 7, 0) FP:MergeRow(s, 4, 3, 0)   -- two of the Alliance slew ten
    FP:MergeRow(s, 101, 0, 6)                         -- six deaths told by the Horde
    assert(FP.Lead(s) == 10, "counted twice: " .. FP.Lead(s))
    FP:MergeRow(s, 103, 0, 9)
    assert(FP.Lead(s) == 15, "the higher view is not taken")
    FP:MergeRow(s, 101, 4, 6)
    assert(FP.Lead(s) == 11, "the Horde's kills do not push back")
    assert(not FP:MergeRow(s, 101, 4, 5) and not FP:MergeRow(s, 101, 256, 0) and FP.Lead(s) == 11)
end

-- 4. Packets: what is sent is what is read; every bad one is refused whole.
local function block(lane, j, ts, what, totals, rows)
    local keep = OverlordDB.frontPush
    OverlordDB.frontPush = nil
    local s = FP:Stage(lane)
    s.j, s.ts, s.what = j, ts, what
    for i = 1, 4 do s.top[i] = totals and totals[i] or 0 end
    for key, value in pairs(rows or {}) do FP:MergeRow(s, key, math.floor(value / 256), value % 256) end
    local text = FP:LiveBlock(lane, s)
    OverlordDB.frontPush = keep
    return text
end
do
    fresh()
    local rows = {}
    for i = 1, 14 do rows[1000000000 + i * 3] = (i * 17) % 256 * 256 + (i * 29) % 256 end
    local text = block(1, 0, 0, 0, { 4095, 3, 2, 1 }, rows)
    assert(#text == 22 + 14 * 8 and #("PS:" .. text) <= 137, "a live packet is " .. #text)
    FP:OnReceive(text, "Other Player", "WHISPER")
    local s = FP:Stage(1)
    for key, value in pairs(rows) do assert(s.rows[key] == value, "a row changed on its way") end
    assert(FP.Total(s, 1) == 4095 and s.n == 14 and FP.stats.heard == 1)
    fresh()
    local before = FP.stats.heard
    for _, bad in ipairs({ "", "1", text:sub(1, 21), text:sub(1, 29), "2" .. text:sub(2), "14" .. text:sub(3), text .. text:sub(-8),
        text:sub(1, 30) .. "!" .. text:sub(32) }) do FP:OnReceive(bad, "Other Player", "WHISPER") end
    FP:OnReceive(nil, "Other Player", "WHISPER") FP:OnReceive(text, nil, "WHISPER") FP:OnReceive(text, me, "PARTY")
    FP:OnReceive("11zzzz" .. text:sub(7), "Other Player", "WHISPER")
    assert(FP.stats.heard == before and not FP.heard or FP.Lead(FP:Stage(1)) >= 0)
    Overlord.InstanceSuspended = true FP:OnReceive(text, "Other Player", "WHISPER") Overlord.InstanceSuspended = false
    assert(FP.stats.heard == before, "a bad packet was heard")
end

-- 5. Stages: every order of the same messages ends on the same stage and the same count.
do
    local _, _, opened = FP:Stage(0)
    local target = FP.IndexOf(arathi, top.id)
    local t1, t2 = opened + 300, opened + 500
    local packs = {
        block(0, 0, 0, 0, nil, { [20] = 5 * 256 }), block(0, 1, t1, target, nil, { [20] = 2 * 256, [31] = 3 * 256 }),
        block(0, 1, t1 + 9, target, nil, { [20] = 1 * 256 }), block(0, 2, t2, 32 + target, nil, { [20] = 4 * 256, [33] = 1 }),
        block(0, 2, t2, 32 + target, nil, { [40] = 6 * 256 }), block(0, 2, t2, target, nil, { [20] = 9 * 256 }),
    }
    local function run(order)
        fresh()
        for _, i in ipairs(order) do FP:OnReceive(packs[i], "Other Player", "WHISPER") end
        local s = FP:Stage(0)
        return string.format("%d %d %d %d", s.j, s.ts, s.what, FP.Lead(s)), s
    end
    local wanted = run({ 1, 2, 3, 4, 5, 6 })
    assert(wanted:find("^2 " .. t2 .. " " .. 32 + target .. " "), "not the latest stage: " .. wanted)
    local order, tried = { 1, 2, 3, 4, 5, 6 }, 0
    local function each(k)
        if k == 1 then
            tried = tried + 1
            local got = run(order)
            assert(got == wanted, "order " .. table.concat(order) .. ": " .. got .. ", not " .. wanted)
            return
        end
        for i = 1, k do
            each(k - 1)
            local swap = k % 2 == 0 and i or 1
            order[swap], order[k] = order[k], order[swap]
        end
    end
    each(6)
    assert(tried == 720)
    -- Impossible stages: before the front opened, ahead of the clock, too many falls, a capital, no point.
    fresh()
    local capital = FP.IndexOf(arathi, arathi.allianceCapitalId)
    for _, bad in ipairs({ { 1, opened, target }, { 1, T.wall + 120, target }, { 9, opened + 300, target }, { 1, t1, capital }, { 1, t1, 31 }, { 0, t1, 0 } }) do
        FP:OnReceive(block(0, bad[1], bad[2], bad[3]), "Other Player", "WHISPER")
        assert(FP:Stage(0).j == 0, "an impossible stage was taken: " .. bad[1] .. " " .. bad[2] .. " " .. bad[3])
    end
end

-- 6. The trigger.
local alone
local function settle(seconds) for _ = 1, seconds do T.go(1) if not alone then FP.outsideAt = T.clock end FP:Tick() end end
local function push(n, from) for _ = 1, n do FP:NoteBlow(victim(), true, T.clock) end end
local function heardSomebody() FP.heard = { [FP:Stage(0).seal] = true } end
T.blank()
T.go(400)
do
    near(top) fresh() heardSomebody()
    local lane, s = laneTop, FP:Stage(laneTop)
    local zone = FP:Target(arathi, lane, "Alliance")
    assert(zone and zone.owner == nil)
    push(29) settle(40)
    assert(FP:Stage(lane).j == 0 and zone.owner == nil, "a point fell at 29")
    push(1) settle(2)
    -- The lead lost while it settles: nothing falls.
    FP:MergeRow(FP:Stage(lane), 77, 1, 0) settle(40)
    assert(FP:Stage(lane).j == 0, "the lead did not hold and a point fell")
    push(1) settle(9)
    assert(FP:Stage(lane).j == 0, "fell before the lead settled")
    local holders, takes = OverlordDB.pointHolders, OverlordDB.pointTakes
    settle(10)
    local now = FP:Stage(lane)
    assert(now.j == 1 and now.what == FP.IndexOf(arathi, zone.id) and zone.owner == "Alliance" and zone.status == "captured"
        and zone.capturedTime == now.ts, "the next point did not fall")
    assert(FP.Lead(now) == 0 and now.n == 0, "the count did not start again")
    assert(next(holders) == nil and zones:GetPointHolder(zone) == nil and OverlordDB.pointTakes == takes, "somebody captured it")
    assert(told() == 1, "its line: " .. tostring(T.told[1]))
    -- What left: one final state on each road, readable by the former release, no capture.
    assert(count("ZS", "group") >= 1 and count("ZS", "channel") == 1 and count("ZS", "relay") >= 1 and count("C") == 0)
    local text
    for _, row in ipairs(sent) do if row.kind == "ZS" then text = row.text end end
    assert(#text <= 250, "too long: " .. #text)
    local f = { strsplit(":", text) }
    assert(f[1] == zone.id and f[2] == "captured" and f[5] == "A" and tonumber(f[6]) == now.ts and f[9] == me and FP.IsFallWave(f[11]), text)
    assert(lease:WaveBeganAt(f[11]) == now.ts + 1, "the former release would name a capturer")
    -- The same text, come back or heard by somebody else: the same map, the same stage, nothing said twice.
    local stamp = now.ts
    net.GetQueueSummary = function() return { total = 3, catchup = 0, state = 0 } end
    settle(25)
    assert(count("ZS", "group") == 2 and count("ZS", "channel") == 1 and count("ZS", "relay") == 3, "its repeats")
    sync:OnReceiveZoneState(text, me, "RELAY")
    assert(zone.capturedTime == stamp and FP:Stage(lane) == now and told() == 1)
    -- The next one waits its minute, then another point falls.
    push(30)
    local second = FP:Target(arathi, lane, "Alliance")
    assert(second ~= zone)
    settle(20)
    assert(FP:Stage(lane).j == 1, "two falls within a minute")
    settle(40)
    assert(FP:Stage(lane).j == 2 and second.owner == "Alliance", "the second point did not fall")
end
-- A kill made before the news of a fall belongs to the stage before; one made after is kept.
do
    near(top) T.blank() fresh() heardSomebody()
    push(3) T.go(20)
    local at = T.wall T.go(10)
    push(2)
    FP:OnReceive(block(laneTop, 1, at, FP.IndexOf(arathi, top.id)), "Other Player", "WHISPER")
    local s = FP:Stage(laneTop)
    assert(s.j == 1 and FP.Lead(s) == 2, "recounted: " .. FP.Lead(s))
end
-- Login, nobody heard, a point just taken, our own hold, a view not known, every point held.
do
    local zone
    local function ready()
        T.blank() T.go(200) near(top) fresh() heardSomebody() push(30)
        zone = FP:Target(arathi, laneTop, "Alliance")
    end
    local function fell() return FP:Stage(laneTop).j > 0 end
    ready() FP.startedAt = T.clock settle(55)
    assert(not fell(), "fell within a minute of a login")
    settle(25) assert(fell(), "never after a login")
    ready() FP.heard = nil FP.startedAt, FP.startedOn = T.clock, T.wall - 1 settle(170)
    assert(not fell(), "a client that heard nobody declared at once")
    settle(40) assert(fell(), "a player truly alone never pushes")
    ready() FP.heard = nil FP.startedAt, FP.startedOn = T.clock, T.wall + 5 settle(300)
    assert(not fell(), "alone, on a count of before his login")
    ready() FP.heard = { [1] = true } settle(300)
    assert(not fell(), "trusted on the word of another fight")
    ready() T.take(zone, "Horde", T.wall - 60) settle(30)
    assert(not fell(), "a point just taken fell at once")
    settle(50) assert(fell() and zone.owner == "Alliance", "it never falls")
    ready()
    local held = arathi.zones[4]
    held.holdAuthorityLocal = true settle(30)
    assert(not fell(), "fell while we hold a point")
    held.holdAuthorityLocal = nil settle(55) assert(not fell())
    settle(20) assert(fell(), "never after our hold")
    ready()
    local real = zones.GetStableZoneView
    zones.GetStableZoneView = function(_, z) if z == zone then return nil end return real(zones, z) end
    settle(60) assert(not fell(), "declared on a view that is not known")
    zones.GetStableZoneView = real
    ready()
    zone._loginSyncUnconfirmed = true settle(60) assert(not fell(), "declared on an unconfirmed map")
    zone._loginSyncUnconfirmed = nil
    -- Ours is being taken on foot: left to finish, four minutes at most.
    ready()
    zone.status, zone.owner, zone.previousOwner = "in_progress", "Alliance", "Horde"
    zone._remoteCaptureLease = { owner = "Alliance", originKey = "x", base = { owner = "Horde", status = "captured",
        capturedTime = T.wall - 900, updatedAt = T.wall - 900 } }
    settle(200)
    assert(FP:Stage(laneTop).j == 0, "fell while one of ours was taking it")
    settle(100) assert(FP:Stage(laneTop).j == 1, "a hold that never ends stops the road")
    -- All held: an empty fall, no capital.
    ready()
    for _, z in ipairs(arathi.zones) do if not z.isCapital then T.take(z, "Alliance", T.wall - 500) end end
    sent = {} settle(30)
    local s = FP:Stage(laneTop)
    assert(s.j == 1 and s.what == 0 and count("ZS") == 0, "a fall with nothing to take: " .. s.what)
    assert(T.capital("arathi", "Horde").owner == "Horde", "kills took a capital")
    -- The other side's lead is not ours to declare.
    ready()
    local st = FP:Stage(laneTop)
    for i = 1, 30 do FP:MergeRow(st, 2001 + 2 * i, 2, 0) end
    assert(FP.Lead(st) == -30) settle(60)
    assert(not fell(), "we declared for the enemy")
    -- Off the map: nothing.
    ready() Overlord.InActiveFront = false settle(60) assert(not fell()) Overlord.InActiveFront = true
end

-- 7. The fall on every state of a point.
do
    local zone = arathi.zones[3]
    local function at(owner, age) T.blank() T.go(100) if owner then T.take(zone, owner, T.wall - age) end T.told = {} end
    local now = T.wall + 100
    at("Horde", 50)
    assert(not sync:ApplyFrontFall(zone.id, "Alliance", now - 60) and zone.owner == "Horde", "an older fall")
    assert(sync:ApplyFrontFall(zone.id, "Alliance", now - 40) and zone.owner == "Alliance" and zone.capturedTime == now - 40)
    assert(not sync:ApplyFrontFall(zone.id, "Alliance", now - 40), "the same fall twice")
    -- One second, two owners: the same one everywhere.
    local tie = sync:DeterministicCaptureTieOwner(zone.id, now - 30)
    for _, first in ipairs({ "Alliance", "Horde" }) do
        at(nil) now = T.wall
        sync:ApplyFrontFall(zone.id, first, now - 30) sync:ApplyFrontFall(zone.id, other(first), now - 30)
        assert(zone.owner == sync:DeterministicCaptureTieOwner(zone.id, now - 30), "the tie depends on the order")
    end
    at(nil) now = T.wall
    assert(sync:ApplyFrontFall(zone.id, "Horde", now - 5) and zone.owner == "Horde", "a neutral point")
    assert(not sync:ApplyFrontFall(arathi.hordeCapitalId, "Alliance", now) and not sync:ApplyFrontFall(arathi.allianceCapitalId, "Horde", now), "a capital fell")
    assert(not sync:ApplyFrontFall(T.point("elwynn").id, "Horde", now), "a closed front")
    assert(not sync:ApplyFrontFall(zone.id, "Horde", now + 61) and not sync:ApplyFrontFall(zone.id, "Nobody", now) and not sync:ApplyFrontFall("nowhere", "Horde", now))
    Overlord.InstanceSuspended = true assert(not sync:ApplyFrontFall(zone.id, "Alliance", now)) Overlord.InstanceSuspended = false
    -- A restored save not yet confirmed keeps its date; a fall after it is taken.
    at("Horde", 50) zone._loginSyncUnconfirmed = true
    assert(not sync:ApplyFrontFall(zone.id, "Alliance", T.wall - 60) and zone.owner == "Horde")
    assert(sync:ApplyFrontFall(zone.id, "Alliance", T.wall - 40) and zone.owner == "Alliance")
    zone._loginSyncUnconfirmed = nil
    -- A point of an open front where we are not.
    at(nil)
    local far = T.point(fronts:GetOpenFrontId("K"))
    assert(sync:ApplyFrontFall(far.id, "Horde", T.wall - 5) and far.owner == "Horde" and far.capturedTime == T.wall - 5, "the other continent")
    -- Under our own capture: it goes on, from the new owner.
    at("Horde", 500)
    T.take(arathi.zones[2], "Alliance", T.wall - 900) -- (the point before it)
    zone.status, zone.owner, zone.previousOwner, zone.holdAuthorityLocal, zone.isHolding, zone.holdTimeElapsed =
        "in_progress", "Alliance", "Horde", true, true, 40
    zone._localCaptureBase = { owner = "Horde", status = "captured", capturedTime = T.wall - 500, updatedAt = T.wall - 500 }
    assert(sync:ApplyFrontFall(zone.id, "Alliance", T.wall - 2), "under our capture")
    assert(zone.status == "in_progress" and zone.holdAuthorityLocal and zone.holdTimeElapsed == 40
        and zone._localCaptureBase.owner == "Alliance" and zone._localCaptureBase.capturedTime == T.wall - 2, "our capture was cut")
    -- Under a capture we follow, of either side.
    for _, attacker in ipairs({ "Alliance", "Horde" }) do
        at(other(attacker), 500)
        zone.status, zone.owner, zone.previousOwner = "in_progress", attacker, other(attacker)
        zone._remoteCaptureLease = { owner = attacker, originKey = "x", base = { owner = other(attacker), status = "captured",
            capturedTime = T.wall - 500, updatedAt = T.wall - 500 } }
        zone._localCaptureBase = nil
        assert(not lease:MoveBaseUnder(zone, attacker, T.wall - 600), "an older fall under a capture")
        assert(sync:ApplyFrontFall(zone.id, attacker, T.wall - 2), "under " .. attacker)
        assert(zone.status == "in_progress" and zone.owner == attacker and zone._remoteCaptureLease.base.owner == attacker
            and zone.capturedTime == T.wall - 2, "a followed capture was cut")
    end
    T.blank()
end

-- 8. Its line: once, in the scope, none for old news.
do
    local zone = arathi.zones[3]
    T.blank() T.go(300) T.told = {}
    sync:ApplyFrontFall(zone.id, "Horde", T.wall - 121)
    assert(told() == 0, "old news was told")
    T.go(200)
    sync:ApplyFrontFall(zone.id, "Alliance", T.wall - 3) sync:ApplyFrontFall(zone.id, "Alliance", T.wall - 2)
    assert(told() == 1, "told " .. told() .. " times")
    T.go(200) sync:ApplyFrontFall(zone.id, "Horde", T.wall - 119) assert(told() == 2, "news of two minutes was kept silent")
    -- Nobody captured it.
    assert(next(OverlordDB.pointHolders or {}) == nil and next(OverlordDB.pointTakes or {}) == nil
        and zone.zsOfficialCapturerName == nil and zone.holdAuthorityLocal == nil, "a fall gave somebody a capture")
end

-- 9. Received from somebody: his side, his name, his fight.
do
    near(top) T.blank() T.go(600) fresh()
    local zone, s = top, FP:Stage(laneTop)
    local function fall(name, side, ts, j, over)
        local wave = string.format("w%x_%06x_f%x%03x%d", ts + 1, over and over.seal or s.seal, laneTop, j, side == "Horde" and 1 or 0)
        return sync:WithFrontMark(zone.id, string.format("%s:captured:0:0:%s:%d:0:120:%s::%s:Player-1-00000001:120", zone.id,
            side == "Horde" and "H" or "A", ts, name, wave), 250)
    end
    sync:OnReceiveZoneState(fall("Real Name", "Horde", T.wall - 5, 1), "Forged Name", "RELAY")
    assert(zone.owner ~= "Horde" and FP:Stage(laneTop).j == 0, "a fall under another one's name")
    sync:OnReceiveZoneState(fall("Real Name", "Horde", T.wall - 5, 1), "Real Name", "RELAY")
    assert(zone.owner == "Horde" and FP:Stage(laneTop).j == 1 and next(OverlordDB.pointHolders) == nil, "a fall was not taken")
    assert(zone.zsOfficialCapturerName == nil)
    -- Of another count (a former step of the line): the point all the same, never the stage.
    sync:OnReceiveZoneState(fall("Third Name", "Alliance", T.wall - 2, 7, { seal = 5 }), "Third Name", "RELAY")
    assert(zone.owner == "Alliance" and FP:Stage(laneTop).j == 1)
    -- The longest names fit.
    local long = { name = "Abcdefghijkl Abcdefghijkl", at = 0 }
    for _, id in ipairs(fronts.Order) do for _, z in ipairs(fronts:GetFront(id).zones) do
        local real = sync.GetPlayerFullName
        sync.GetPlayerFullName = function() return long.name end
        local text = FP:FallText(3, { seal = 16777215 }, z, 1, T.wall, 4095)
        sync.GetPlayerFullName = real
        assert(text and #text <= 250, z.id .. " does not fit")
        long.at = math.max(long.at, #text)
    end end
end

-- 10. Telling: three times outside, once in the group, nothing without news, never an answer.
do
    near(top) T.blank() fresh() grouped = true
    net.PeerLayoutDiffers, net.IsDirectPeer = function() return false end, function() return true end
    net.IsBNetFriendAlive = function() return true end
    local tokens = 100
    Overlord.ChannelDirectory = { ChainContacts = function() return { names = { "One Contact", "Two Contact" } } end,
        TakeSightToken = function() tokens = tokens - 1 return tokens >= 0 end }
    lease.IsGroupMember = function() return false end
    sync.GetBetaBNetTargets = function() return { 1, 2, 3, 4 } end
    sync.GetBetaBNetTargetInfo = function(_, id) return id < 4 and "Horde" or "Alliance", "Friend " .. id end
    SB.IsOld = function(_, name) return name == "Friend 3" end
    FP.askAt = nil FP.here = true
    for _, run in pairs({ FP.whisperAt, FP.bnetAt }) do run = nil end
    FP.whisperAt, FP.bnetAt, FP.groupSentAt = nil, nil, nil
    push(1) settle(60)
    assert(count("PS", "group") == 1, "group: " .. count("PS", "group"))
    assert(count("PS", "whisper") == 3, "whispers: " .. count("PS", "whisper"))
    assert(count("PS", "bnet") == 9, "friends: " .. count("PS", "bnet"))
    for _, row in ipairs(sent) do assert(row.to ~= 3, "sent to a former release") end
    sent = {} settle(120)
    assert(#sent == 0, "said something with nothing new")
    -- Heard from a whisper: told to the group after a while, unless a mate does; heard from the group: not again.
    local text = block(laneTop, 0, 0, 0, nil, { [500] = 256 })
    FP:OnReceive(text, "Other Player", "WHISPER")
    assert(#sent == 0, "an answer was sent")
    settle(8) assert(count("PS", "group") == 1, "the group was not told")
    sent = {}
    FP:OnReceive(block(laneTop, 0, 0, 0, nil, { [500] = 512 }), "Other Player", "WHISPER")
    FP:OnReceive(block(laneTop, 0, 0, 0, { 9, 9, 9, 9 }, { [500] = 512 }), "Group Mate", "PARTY")
    settle(10) assert(count("PS", "group") == 0, "told after a mate had")
    sent = {}
    FP:OnReceive(block(laneTop, 0, 0, 0, nil, { [500] = 1024 }), "Group Mate", "PARTY")
    settle(10) assert(count("PS", "group") == 0 and count("PS", "whisper") > 0, "the group was told what it said")
    -- No token: no whisper; the channel busy: no group.
    settle(60) sent, tokens = {}, 0
    sync.ChannelTokenReady = function() return false end
    push(1) settle(60)
    assert(count("PS", "group") == 0 and count("PS", "whisper") == 0, "took what belongs to the others")
    sync.ChannelTokenReady, tokens, grouped = function() return true end, 100, false
    Overlord.InstanceSuspended = true sent = {} settle(60) assert(#sent == 0, "spoke in an instance") Overlord.InstanceSuspended = false
end

-- 11. Catch-up: two neighbours end with the same stage and the same rows, in one question each way.
do
    local function as(who, run)
        local keep = OverlordDB.frontPush
        OverlordDB.frontPush = who.saved
        local a, b = run()
        who.saved = OverlordDB.frontPush
        OverlordDB.frontPush = keep
        return a, b
    end
    T.blank() T.go(300) fresh()
    local _, _, opened = FP:Stage(0)
    local a, b = {}, {}
    as(a, function()
        FP:Hear(0, 1, T.wall - 200, FP.IndexOf(arathi, top.id))
        for i = 1, 300 do FP:MergeRow(FP:Stage(0), i * 2, i % 200 + 1, 0) end
        for i = 1, 40 do FP:MergeRow(FP:Stage(3), i * 2 + 1, 1, 2) end
    end)
    as(b, function() for i = 1, 20 do FP:MergeRow(FP:Stage(1), i * 2, 1, 0) end for i = 1, 9 do FP:MergeRow(FP:Stage(0), i * 2, 9, 9) end end)
    for _ = 1, 3 do
        for _, pair in ipairs({ { b, a }, { a, b } }) do
            local question = as(pair[1], function() return FP:AskBody() end)
            assert(#question <= 120, "question of " .. #question)
            local answer = as(pair[2], function() return FP:AnswerBody(question) end)
            assert(#answer <= 2700, "answer of " .. #answer)
            as(pair[1], function() return FP:TakeBody(answer) end)
        end
    end
    local function picture() local out = {} for lane = 0, 3 do local s = FP:Stage(lane) out[#out + 1] = s.j .. "/" .. s.ts .. "/" .. s.n .. "/" .. FP.Lead(s) end return table.concat(out, " ") end
    local pa, pb = as(a, picture), as(b, picture)
    assert(pa == pb and pa:find("^1/%d+/300/"), pa .. " and " .. pb)
    local question = as(a, function() return FP:AskBody() end)
    assert(as(b, function() return FP:AnswerBody(question) end) == "=.=.=.=", "the same is not seen as the same")
    for _, bad in ipairs({ "", "x", "-.-.-", string.rep("z", 26) .. ".-.-.-", ("z"):rep(4000) }) do
        as(b, function() FP:AnswerBody(bad) FP:TakeBody(bad) end)
    end
    assert(as(b, picture) == pb, "a broken question or answer changed the count")
end

-- 12. The save: read again after a /reload; another week's, or a damaged one, is dropped.
do
    near(top) T.blank() fresh() push(4)
    local saved = OverlordDB.frontPush
    local pool = next(saved)
    local copy = {}
    local function deep(t) if type(t) ~= "table" then return t end local o = {} for k, v in pairs(t) do o[k] = deep(v) end return o end
    OverlordDB.frontPush = deep(saved)
    assert(FP.Lead(FP:Stage(laneTop)) == 4, "lost by a /reload")
    push(1) assert(FP.Lead(FP:Stage(laneTop)) == 5)
    copy = deep(saved) copy[pool].week = copy[pool].week - 1
    OverlordDB.frontPush = copy assert(FP.Lead(FP:Stage(laneTop)) == 0, "another week's count")
    copy = deep(saved) copy[pool][laneTop].rows = { a = 1, [5] = "x", [6] = 1e9, [7] = -1, [8] = 1.5, [10] = 512 } copy[pool].log = 5 copy[pool].victims = { [3] = 1, x = { "a" } }
    copy[pool][laneTop].top = "x" copy[pool][laneLow] = 7
    OverlordDB.frontPush = copy
    assert(FP.Lead(FP:Stage(laneTop)) == 2 and FP.Lead(FP:Stage(laneLow)) == 0) push(1)
    OverlordDB.frontPush = "x" assert(FP:Stage(0))
end

-- 13. What is shown: one point for a road, ours or theirs.
do
    near(top) T.blank() fresh() push(7) FP:Tick()
    local zone = FP:Target(arathi, laneTop, "Alliance")
    local text, ours, lead = FP:Shown(zone)
    assert(text == "7/30" and ours and lead == 7, tostring(text))
    local s, n = FP:Stage(laneTop), 0
    for i = 1, 10 do FP:MergeRow(s, 4001 + 2 * i, 2, 0) end
    FP:Tick()
    local theirs = FP:Target(arathi, laneTop, "Horde")
    text, ours = FP:Shown(theirs)
    assert(text == "13/30" and ours == false)
    for _, z in ipairs(arathi.zones) do if FP:Shown(z) then n = n + 1 end end
    assert(n == 1 and FP:Shown(nil) == nil)
end

-- 14. Another fight: a front that moves, a siege, an unknown week start from nothing.
do
    near(top) T.blank() fresh() push(5)
    local seal = FP:Stage(laneTop).seal
    local real = C.State
    C.State = function() return { city = "stormwind", n = 3 } end
    assert(FP:Stage(laneTop) == nil and FP:AskBody() == nil) push(1) FP:Tick()
    C.State = function() return nil end
    assert(FP:Stage(laneTop) == nil) push(1) FP:Tick()
    local moved = { front = "arathi", openedAt = T.wall - 10, n = 4 }
    C.State = function() return moved end
    local s = FP:Stage(laneTop)
    assert(s.seal ~= seal and s.n <= 1, "another fight kept the count")
    C.State = real
end

-- 14b. What the audit of 2027-01-02 found.
do
    -- A road poisoned by a made up total counts again the next day; nobody is out of step with the others.
    near(top) T.blank() T.go(300) fresh()
    FP:OnReceive(block(laneTop, 0, 0, 0, { 4095, 4095, 0, 0 }), "Some Liar", "WHISPER")
    assert(FP.Total(FP:Stage(laneTop), 1) == 4095)
    local seal, _, opened = FP.Fight(0)
    T.go(86400 - (T.wall - (C:Week())) % 86400 + 60)
    local after, _, since = FP.Fight(0)
    assert(after ~= seal and since > opened and (since - (C:Week())) % 86400 == 0, "the same count the day after")
    assert(FP.Total(FP:Stage(laneTop), 1) == 0, "still poisoned")
    T.go(600) assert(FP.Fight(0) == after, "another count the same day")
    -- One player tells two points of one road at once: the second one waits.
    T.go(3600) fresh()
    local function tell(j, ago, index, who) FP:OnReceive(block(laneTop, j, T.wall - ago, index), who, "WHISPER") return FP:Stage(laneTop).j end
    assert(tell(1, 20, 2, "Some Liar") == 1 and tell(2, 10, 3, "Some Liar") == 1, "a map repainted in one breath")
    assert(tell(2, 10, 3, "Another One") == 2, "an honest neighbour was refused")
    -- Another character of the account: his kills are not ours.
    fresh() push(3)
    local log = FP:Pool().log
    assert(#log == 3 and log[1].who == FP:OwnKey())
    for _, row in ipairs(log) do row.who = row.who + 1 end
    FP:Hear(laneTop, 1, T.wall - 100, 2) assert(FP.Lead(FP:Stage(laneTop)) == 0, "another character's kills")
    -- A fall learnt from a mate: what we did since is told to the group by us.
    T.go(300) fresh() grouped = true push(2) settle(20) sent = {}
    FP:OnReceive(block(laneTop, 1, T.wall - 100, 2), "Group Mate", "PARTY")
    assert(FP.Lead(FP:Stage(laneTop)) == 2, "our kills since the fall") settle(5)
    assert(count("PS", "group") == 1, "the group never knew")
    grouped = false
    -- The opening moved (a corrected line): a stage the others would refuse is not kept.
    fresh() FP:Stage(laneTop).j, FP:Stage(laneTop).ts = 2, (select(3, FP:Stage(laneTop))) + 30
    assert(FP:Stage(laneTop).j == 0, "a stage nobody else accepts")
    -- A lead seen, then away: it settles again.
    fresh() push(30) FP:Tick() Overlord.InActiveFront = false settle(300) Overlord.InActiveFront = true
    FP:Tick() assert(FP:Stage(laneTop).j == 0, "fell the second we came back")
end
-- 14c. Our capture goes on when a point behind it falls by kills while one of theirs is taking it on foot.
do
    assert(loadfile("ZoneDefense.lua"))()
    T.blank() T.go(4000) fresh()
    local road = {}
    for _, z in ipairs(arathi.zones) do if not z.isCapital and FP.RoadOf(arathi, z.id) == 0 then road[#road + 1] = z end end
    local target, behind
    for _, z in ipairs(road) do
        local need = arathi.prereqs.Alliance[z.id][1]
        for _, p in ipairs(road) do if p.id == need then target, behind = z, p end end
        if target then break end
    end
    for _, z in ipairs(arathi.zones) do if not z.isCapital then T.take(z, "Alliance", T.wall - 900) end end
    T.take(target, "Horde", T.wall - 800)
    target.status, target.owner, target.previousOwner, target.holdAuthorityLocal, target.isHolding = "in_progress", "Alliance", "Horde", true, true
    target._localCaptureWaveId, target.holdTimeElapsed, target.holdTimeRequired = lease:NewWaveId(), 5, 120
    T.go(60)
    behind.status, behind.owner, behind.previousOwner = "in_progress", "Horde", "Alliance"
    behind._remoteCaptureLease = { owner = "Horde", originKey = "x", waveId = lease:NewWaveId(), base = { owner = "Alliance", status = "captured", capturedTime = T.wall - 900, updatedAt = T.wall - 900 } }
    assert(sync:ApplyFrontFall(behind.id, "Horde", T.wall - 2) and behind.status == "in_progress" and behind.previousOwner == "Horde")
    local fate = Overlord.ZoneDefense:ChainFate(target)
    assert(fate == "go", "our capture was cancelled: " .. tostring(fate))
    T.blank()
end
-- 14d. The boards ask each in its turn: one that is always due silences nobody.
do
    local real, asked = SB.Step, {}
    SB.Step = function(_, board) asked[#asked + 1] = board.id return true end
    SB.ask, SB.turn = nil, nil
    for _, id in ipairs(SB.order) do SB.boards[id].askedAt, SB.boards[id].round = SB.boards[id].askedAt or 1, nil end
    for _ = 1, 2 * #SB.order do SB:Tick() end
    for i, id in ipairs(SB.order) do assert(asked[i] == id and asked[i + #SB.order] == id, "turn " .. i .. ": " .. tostring(asked[i])) end
    SB.Step = real
end

-- 14e. The fork: two fronts of one continent open at once, each with its own count; the one that is not won
-- leaves nothing, and the other keeps what was done there.
do
    T.blank() T.go(7300)
    assert(C:Win("arathi", "Horde", T.wall))
    T.go(60)
    local function stand(id) fronts:Activate(id) near(fronts:GetFront(id).zones[2]) return FP.RoadOf(fronts:GetFront(id), fronts:GetFront(id).zones[2].id) end
    fresh()
    local river = 4 + stand("riverglades") push(3)
    local loch = stand("loch_modan") push(2)
    assert(select(2, FP:Stage(loch)).id == "loch_modan" and select(2, FP:Stage(river)).id == "riverglades")
    assert(FP.Lead(FP:Stage(loch)) == 2 and FP.Lead(FP:Stage(river)) == 3, "the fronts of the fork are mixed")
    -- Six roads in the question, answered in its order; a /reload keeps all.
    local question = FP:AskBody()
    local _, parts = question:gsub("[^.]+", "")
    assert(parts == 6 and #question <= 170 and FP:AnswerBody(question) == "=.=.=.=.=.=", question)
    FP:TakeBody("=.=.=.=.=.=")
    assert(FP.heard[FP:Stage(river).seal] and FP.heard[FP:Stage(loch).seal])
    OverlordDB.frontPush = (function() local function deep(t) if type(t) ~= "table" then return t end local o = {} for k, v in pairs(t) do o[k] = deep(v) end return o end return deep(OverlordDB.frontPush) end)()
    assert(FP.Lead(FP:Stage(river)) == 3, "the second front is lost by a /reload")
    -- The group hears every road in its turn: the one of our fight does not wait behind the others.
    grouped, sent = true, {}
    for lane = 0, 5 do local s = FP:Stage(lane) FP:MergeRow(s, 9000, 1, 0) FP:Changed(lane, s, true) end
    local first = {}
    for _ = 1, 40 do
        T.go(1) FP:TellGroup(T.clock)
        local s = FP:Stage(0) FP:Changed(0, s, true)
    end
    for _, row in ipairs(sent) do if row.kind == "PS" then first[row.text:sub(2, 2)] = true end end
    assert(first["0"] and first["4"] and first["5"], "a road is never told to the group")
    grouped = false
    -- A point of the second front falls by its own count.
    near(fronts:GetFront("riverglades").zones[2]) fronts:Activate("riverglades")
    FP.heard = { [FP:Stage(river).seal] = true }
    push(30) settle(60)
    assert(FP:Stage(river).j == 1 and FP:Stage(loch).j == 0, "no point of the second front fell")
    -- It is won, then lost at the next one: open alone, on the lanes of a front alone; nothing is left behind.
    local old = question
    T.go(3700)
    assert(C:Win("riverglades", "Horde", T.wall)) T.go(3700)
    for lane = 4, 7 do assert(FP:Stage(lane) == nil) end
    local saved = select(2, next(OverlordDB.frontPush))
    assert(saved[4] == nil and saved[5] == nil and saved[0], "the closed fork stays in the save")
    assert(FP:AnswerBody(old) == "-.-.=.=.-.-" or FP:AnswerBody(old):sub(1, 3) == "-.-", "a question of the fork is answered for another front: " .. FP:AnswerBody(old))
    T.blank() fronts:Activate("arathi") near(top)
end
-- 14f. What was done on a front counts whatever its lanes were: the fork known late.
do
    T.blank() T.go(7300) fronts:Activate("arathi")
    assert(C:Win("arathi", "Horde", T.wall)) T.go(60) fresh()
    fronts:Activate("riverglades") near(fronts:GetFront("riverglades").zones[2])
    local road = FP.RoadOf(fronts:GetFront("riverglades"), fronts:GetFront("riverglades").zones[2].id)
    push(3) assert(FP.Lead(FP:Stage(4 + road)) == 3)
    local real, alone = C.State, { front = "riverglades", openedAt = T.wall - 5, n = 3 }
    C.State = function(_, c) return c == "EK" and alone or real(C, c) end
    assert(FP.Lead(FP:Stage(road)) == 3, "our kills are lost when the fork closes")
    C.State = real
    T.blank() fronts:Activate("arathi") near(top)
end
-- 14g. Everybody around him left and the day turned: he counts alone again after ten minutes of silence.
do
    T.blank() T.go(4000) fresh()
    FP.heard, FP.outsideAt = { [1] = true }, T.clock - 30
    push(30)
    assert(not FP:Trusted(FP:Stage(laneTop), laneTop, arathi), "one who was just heard is forgotten")
    FP.outsideAt = T.clock - 601
    assert(FP:Trusted(FP:Stage(laneTop), laneTop, arathi), "alone for good")
    T.blank()
end

-- 15. Words: the same slots in every language.
do
    local f = assert(io.open("FrontLocales.lua", "rb")) local text = f:read("*a") f:close()
    for key, slots in pairs({ PUSH_FELL = "%s%s", PUSH_TIP_OURS = "%d%d%d", PUSH_TIP_THEIRS = "%d%d%d" }) do
        local n = 0
        for line in text:gmatch(key .. ' = "([^\r\n]*)",') do
            n = n + 1
            local found = "" for slot in line:gmatch("%%[sd]") do found = found .. slot end
            assert(found == slots, key .. ": " .. line)
        end
        assert(n == 7, key .. " in " .. n .. " languages")
    end
end
print("Front push: roads, counting, merge in any order, trigger, falls on every state, telling, catch-up, save OK")
