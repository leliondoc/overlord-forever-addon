-- The join of the realm channel, and what stops it.
-- Run from the addon root under Lua 5.1 (lua5.1 tests/forever_join_chain.test.lua).
--  (1) Open or slow channel: the join chain is the one of always (4 calls at 0, 3, 9, 18 s),
--      restarted by the 60 s ticker, and nothing new runs.
--  (2) The game answers our join with a request of its own: joining stops for the
--      session, the player is told once, the finder is told to repaint.
--  (3) The next tries are the way out of an instance and a login, never a timer.
--  (4) Wiring read in the source: one join call site, the event in both register lists,
--      its branch behind the instance barrier.
--  (5) 2.0.8, where it lands: after 2 s of calm in the player's channel list, so ours never
--      takes a number of theirs (2.3.1: no temporary pad channels any more).
assert(loadfile("tests/forever_beta_integration.test.lua"))()

local sync = Overlord.Sync
local now, pending, tickers = 1000, {}, {}
local function pump(seconds)
    local stop = now + (seconds or 0)
    while true do
        table.sort(pending, function(a, b) return a.at < b.at end)
        local first = pending[1]
        if not first or first.at > stop then break end
        table.remove(pending, 1)
        now = first.at
        first.run()
    end
    now = stop
end
GetTime = function() return now end
C_Timer = {
    After = function(delay, callback) pending[#pending + 1] = { at = now + delay, run = callback } end,
    NewTicker = function(period, callback)
        local ticker = { period = period, run = callback, Cancel = function(self) self.cancelled = true end }
        tickers[#tickers + 1] = ticker
        return ticker
    end,
}
IsInInstance = function() return false end
Overlord.InstanceSuspended = false
Overlord.IsInitialized = true

local channelId, joins, printed, touched = 0, {}, {}, 0
local onJoin
GetChannelName = function(which)
    if which == 1 then return 1 end           -- the game's own channels are there
    return channelId
end
-- A calm list (2.0.8: the join waits for it, 2 s); no temporary channels here, so no pads.
GetChannelList = function() return 1, "General", false end
JoinChannelByName = function(name, password, frame, voice)
    joins[#joins + 1] = { name = name, password = password, frame = frame, at = now }
    if onJoin then onJoin(name) end
end
securecall = function(fn, ...) return fn(...) end
canaccessvalue = nil
Overlord.PrintNotification = function(_, text) printed[#printed + 1] = text end
Overlord.GroupFinder = { Touch = function() touched = touched + 1 end }
sync.SendSyncRequest = function() end

local function reset()
    pending, joins, printed, touched, onJoin = {}, {}, {}, 0, nil
    channelId = 0
    sync._joinChannelAttemptPending = nil
    sync._joinChainFailures, sync._joinRetryAt, sync._channelOpAt, sync._zoneSwapAt = nil, nil, nil, nil
    if OverlordDB then OverlordDB.channelRefusedAt = nil end
    -- A login: the latch only lives in memory, cleared here the way Resume does it.
    channelId = 1
    sync:JoinChannel()
    channelId = 0
    pending, joins = {}, {}
end
local function name() return joins[1] and joins[1].name end

-- (1) The chain of always, and the ticker.
reset()
sync:JoinChannel()
pump(40)
assert(#joins == 4, "an unanswered join chain makes " .. #joins .. " calls, expected 4")
assert(joins[1].at == 1002 and joins[2].at - joins[1].at == 3 and joins[3].at - joins[2].at == 6
    and joins[4].at - joins[3].at == 9, "the chain no longer calls at 2, 5, 11 and 20 s (after the 2 s calm)")
assert(joins[1].password == nil and joins[1].frame == 0, "the join must stay hidden and plain")
local channel = name()
assert(type(channel) == "string" and channel:find("^OverlordF"), "unexpected channel name " .. tostring(channel))
assert(not sync:IsChannelClosed() and #printed == 0)
sync:StartChannelRetryLoop()
local ticker = tickers[#tickers]
assert(ticker and ticker.period == 60)
-- 2.2.2: a refused chain is tried again after 60 s, then 120, 240... (up to 15 min), whoever asks.
ticker.run()
sync:JoinChannel(1)
pump(5)
assert(#joins == 4, "a chain restarted right after a refused one")
pump(60)
ticker.run()
pump(40)
-- 2.3.0: after a refused chain, a single plain join (no burst of joins and leaves).
assert(#joins == 5, "a retry after a refused chain made " .. (#joins - 4) .. " joins, expected 1")
local heldUntil = sync._joinRetryAt
assert(heldUntil and heldUntil - now > 60 and heldUntil - now <= 120, "the second wait is not doubled")
pump(heldUntil - now - 1)
ticker.run()
pump(1)
assert(#joins == 5, "the doubled wait was not kept")
pump(2)
ticker.run()
pump(40)
assert(#joins == 6, "the ticker never came back after the doubled wait")
-- 2.2.2: off a zone change: a join asked within 6 s of one waits for the game's own channels.
reset()
sync:NoteZoneSwap()
sync:JoinChannel()
pump(5)
assert(#joins == 0, "our join met the game's own channel swap")
pump(10)
assert(#joins >= 1 and sync._zoneSwapAt + 6 <= joins[1].at,
    "the join never came after the zone change")
pump(40)
-- A join that works: one call, and the chain ends.
reset()
onJoin = function() channelId = 5 end
sync:JoinChannel()
pump(40)
assert(#joins == 1 and sync:GetChannelId() == 5)
sync:JoinChannel()
ticker.run()
pump(40)
assert(#joins == 1, "a client inside the channel joined again")

-- (2) The game answers our join with a request of its own.
reset()
sync:JoinChannel()
pump(3)
assert(#joins == 1)
-- Somebody else's channel, an unreadable value, nothing at all: none of our business.
sync:OnChannelJoinRefused("SomeOtherChannel")
sync:OnChannelJoinRefused(nil)
sync:OnChannelJoinRefused(42)
canaccessvalue = function() return false end
sync:OnChannelJoinRefused(channel)
canaccessvalue = nil
assert(not sync:IsChannelClosed() and #printed == 0 and touched == 0, "a foreign request closed our channel")
pump(3)
assert(#joins == 2, "a foreign request stopped the chain")
-- Ours, whatever the letter case the game hands back.
sync:OnChannelJoinRefused(channel:upper())
assert(sync:IsChannelClosed(), "the request for our channel was not taken")
assert(#printed == 1 and touched == 1, "the player or the finder was not told")
sync:OnChannelJoinRefused(channel:lower())
sync:OnChannelJoinRefused(channel)
assert(#printed == 1 and touched == 1, "told more than once")
-- Nothing joins any more: not the chain in flight, not the ticker, not the direct callers.
pump(60)
ticker.run()
sync:JoinChannel()
sync:JoinChannel(1)
pump(120)
assert(#joins == 2, "a join left after the refusal: " .. #joins .. " calls")
-- The request raised inside the join call itself (same frame) stops the chain as well.
reset()
onJoin = function(joined) sync:OnChannelJoinRefused(joined) end
sync:JoinChannel()
pump(120)
assert(#joins == 1 and sync:IsChannelClosed(), "a synchronous request let the chain go on: " .. #joins)
assert(#printed == 0, "the chat line is said once per session")
-- A request that arrives after a join that worked changes nothing.
reset()
channelId = 5
sync:OnChannelJoinRefused(channel)
assert(not sync:IsChannelClosed() and touched == 0)
-- Inside after all: no longer closed, and the
-- next call forgets the refusal for good.
reset()
sync:JoinChannel()
pump(3)
sync:OnChannelJoinRefused(channel)
assert(sync:IsChannelClosed())
channelId = 5
assert(not sync:IsChannelClosed(), "closed is said of a channel we are in")
sync:JoinChannel()
channelId = 0
sync:JoinChannel()
pump(3)
assert(#joins == 2, "the refusal was not forgotten once inside")

-- (3) The way out of an instance tries once more; a timer never does.
reset()
sync:JoinChannel()
pump(3)
sync:OnChannelJoinRefused(channel)
local before = #joins
for _, method in ipairs({ "StartChannelRetryLoop", "StartProximitySync", "StartPassiveSync",
    "ResumePendingKillBroadcast" }) do
    if sync[method] then sync[method] = function() end end
end
-- Resume registers its events on the sync frame of the fixture; only the join matters here.
local _, err = pcall(function() sync:Resume() end)
pump(3)
assert(#joins == before + 1, "leaving an instance did not try the channel again (" .. tostring(err) .. ")")
-- Inside when the 60 s ticker looks: a refusal met earlier no longer stands, so a later
-- way out of the channel is retried like any other.
reset()
sync:JoinChannel()
pump(3)
sync:OnChannelJoinRefused(channel)
channelId = 5
ticker.run()
channelId = 0
assert(not sync:IsChannelClosed(), "a refusal outlived a channel we were back in")
ticker.run()
pump(3)
assert(#joins == 2, "the ticker did not retry after the channel was lost again")

-- (3b) The map requests that follow a join (at once, then 15 and 35 s): broadcast before
-- the truce's retirement; from that day one neighbour heard as updated instead (2.0.2).
for _, cut in ipairs({ false, true }) do
    reset()
    local broadcasts, targeted = 0, 0
    sync.SendSyncRequest = function() broadcasts = broadcasts + 1 end
    local realPeer = sync.SendLoginMapPeerRequest
    sync.SendLoginMapPeerRequest = function() if cut then targeted = targeted + 1 end return cut end
    onJoin = function() channelId = 5 end
    sync:JoinChannel()
    pump(40)
    assert(sync:GetChannelId() == 5, "fixture: the join did not work")
    if cut then
        assert(broadcasts == 0 and targeted == 3, "after the cut a join still broadcast: " .. broadcasts .. " / " .. targeted)
    else
        assert(broadcasts == 3 and targeted == 0, "before the cut a join lost its requests: " .. broadcasts .. " / " .. targeted)
    end
    sync.SendSyncRequest, sync.SendLoginMapPeerRequest = function() end, realPeer
end

-- (4) Wiring, read in the source.
local function read(path) return assert(io.open(path, "r")):read("*a") end
local source = read("Sync.lua")
local _, sites = source:gsub("JoinChannelByName", "")
assert(sites == 1, "Sync.lua must hold one join call site, found " .. sites)
for _, path in ipairs({ "Core.lua", "SyncAux.lua", "SyncRelay.lua", "GroupFinder.lua", "GroupFinderUI.lua" }) do
    assert(not read(path):find("JoinChannelByName", 1, true), path .. " joins a channel by itself")
end
local _, registrations = source:gsub('RegisterEvent, syncFrame, "CHANNEL_PASSWORD_REQUEST"', "")
assert(registrations == 2, "the event must be registered at start and on leaving an instance, found " .. registrations)
local barrier = source:find("if Overlord.InstanceSuspended or IsInInstance() then return end", 1, true)
local branch = source:find('elseif event == "CHANNEL_PASSWORD_REQUEST" then', 1, true)
assert(barrier and branch and branch > barrier, "the event branch must sit behind the instance barrier")
local gate = source:find("function Overlord.Sync:JoinChannel%(attempt, generation%)%s*%-%-[^\n]*\n[^\n]*\n%s*if priv.channelClosed then")
assert(gate, "the refusal must be the first test of JoinChannel")
local resume = source:find("function Overlord.Sync:Resume()", 1, true)
local cleared = source:find("priv.channelClosed = nil\n    self:JoinChannel()", resume, true)
    or source:find("priv.channelClosed = nil\r\n    self:JoinChannel()", resume, true)
assert(cleared, "leaving an instance must forget the refusal just before joining")
-- The addon only ever joins: it administers nothing and closes no dialog of the game.
for _, word in ipairs({ "SetChannel", "ChannelBan", "ChannelKick", "LeaveChannelByName", "StaticPopup_Hide" }) do
    assert(not source:find(word, 1, true), "Sync.lua must not use " .. word)
end
-- At start the event is only registered outside instances, like the four others.
local guard = source:find("if not Overlord.InstanceSuspended and not IsInInstance() then", 1, true)
local firstRegistration = source:find('RegisterEvent, syncFrame, "CHANNEL_PASSWORD_REQUEST"', 1, true)
local guardEnd = guard and source:find("\n    end", guard)
assert(guard and firstRegistration and guardEnd and firstRegistration > guard and firstRegistration < guardEnd,
    "the event must be registered inside the 'not in an instance' block at start")
for _, workflow in ipairs({ ".github/workflows/validate.yml", ".github/workflows/release.yml" }) do
    assert(read(workflow):find("lua5.1 tests/forever_join_chain.test.lua", 1, true), workflow .. " misses this test")
end

-- (5) Where it lands. A small model of the game: a join takes the lowest number that is
-- neither held nor kept for a server channel not joined now (Trade outside a city), as
-- measured on 2026-10-21; temporary channels behave the same and say nothing.
local held, kept, tempJoins, left
local function model(channels, reserved)
    held, kept, tempJoins, left = {}, {}, {}, {}
    for n, nm in pairs(channels) do held[n] = nm end
    for n, nm in pairs(reserved or {}) do kept[n] = nm end
end
local function lowestFree()
    local n = 1
    while held[n] or kept[n] do n = n + 1 end
    return n
end
local function numberOf(nm)
    for n, v in pairs(held) do if v:upper() == nm:upper() then return n end end
    return 0
end
GetChannelName = function(which)
    if type(which) == "number" then return held[which] and which or 0 end
    return numberOf(which)
end
GetChannelList = function()
    local out, ids = {}, {}
    for n in pairs(held) do ids[#ids + 1] = n end
    for n in pairs(kept) do ids[#ids + 1] = n end
    table.sort(ids)
    for _, n in ipairs(ids) do
        out[#out + 1] = n; out[#out + 1] = held[n] or kept[n]; out[#out + 1] = held[n] == nil
    end
    return unpack(out)
end
GetNumDisplayChannels = function() return 0 end
JoinChannelByName = function(nm) joins[#joins + 1] = { name = nm, at = now }; held[lowestFree()] = nm end
JoinTemporaryChannel = function(nm) tempJoins[#tempJoins + 1] = nm; held[lowestFree()] = nm end
LeaveChannelByName = function(nm)
    local n = numberOf(nm)
    if n > 0 then held[n] = nil; left[#left + 1] = nm end
end
local function seat(channels, reserved, seconds)
    pending, joins, printed = {}, {}, {}
    sync._joinChannelAttemptPending, sync._channelSeat, sync._channelPads = nil, nil, nil
    sync._joinChainFailures, sync._joinRetryAt = nil, nil
    if OverlordDB then OverlordDB.channelRefusedAt = nil end
    model(channels, reserved)
    local startedAt = now
    sync:JoinChannel()
    pump(seconds or 20)
    return GetChannelName(channel), startedAt
end
-- 2.3.1: no temporary pad channels any more. Ours waits for the player's list to be calm, then
-- takes the lowest free number; nothing of the player's moves. (His character on the beta: a
-- hole at /4, /3 and /5 kept for Trade and Local Trade.)
-- 2.5.4: that free number below his channels makes the calm last 10 s the first time (it could
-- be a channel of the game still to come); it outlasted the wait, so it is his own: remembered
-- for this character, and the next login waits the usual 2 s.
if OverlordDB then OverlordDB.channelHoles = nil end
local at, startedAt = seat({ [1] = "LocalDefense", [2] = "General" }, { [3] = "Trade", [5] = "TradeLocal" }, 9)
assert(at == 0 and #joins == 0, "ours joined within 9 s with a number free below the player's channels")
at, startedAt = seat({ [1] = "LocalDefense", [2] = "General" }, { [3] = "Trade", [5] = "TradeLocal" }, 20)
assert(at == 4, "ours did not take the lowest free number: /" .. at)
assert(held[1] == "LocalDefense" and held[2] == "General" and kept[3] and kept[5], "a channel of the player moved")
assert(#tempJoins == 0 and #left == 0, "a pad was joined or a channel left: " .. #tempJoins .. "/" .. #left)
assert(#joins == 1 and joins[1].at >= startedAt + 10, "our join did not wait 10 s for a list with a free number")
local myName = sync:GetPlayerFullName()
-- (Remembered only once the same numbers are still held a minute after our join.)
assert(sync.CHANNEL_HOLE_CONFIRM_SEC == 60 and not (OverlordDB.channelHoles and OverlordDB.channelHoles[myName]),
    "a free number was remembered before it was seen again after the join")
pump(60)
assert(OverlordDB.channelHoles and OverlordDB.channelHoles[myName] == "1,2,3,5",
    "a free number that outlasted the wait was not remembered: " .. tostring(OverlordDB.channelHoles and OverlordDB.channelHoles[myName]))
at, startedAt = seat({ [1] = "LocalDefense", [2] = "General" }, { [3] = "Trade", [5] = "TradeLocal" }, 9)
assert(at == 4 and #joins == 1 and joins[1].at >= startedAt + 2 and joins[1].at < startedAt + 9,
    "a free number already waited for was waited for again")
-- Another list (he left a channel since): waited for in full again, and remembered in its turn.
at, startedAt = seat({ [2] = "General" }, { [3] = "Trade", [5] = "TradeLocal" }, 9)
assert(at == 0, "a new free number was not waited for")
at = seat({ [2] = "General" }, { [3] = "Trade", [5] = "TradeLocal" }, 20)
assert(at == 1 and OverlordDB.channelHoles[myName] == "1,2,3,5", "the new list was remembered before its minute")
pump(60)
assert(OverlordDB.channelHoles[myName] == "2,3,5", "the new list was not remembered")
-- A very slow login: the game's first channels stay alone for the whole wait, ours joins at /1,
-- and General only comes afterwards (pushed to /2). The list changed after our join: it is NOT
-- remembered, or every later login would wait 2 s only and repeat the fault for good.
do
    pending, joins, printed = {}, {}, {}
    sync._joinChannelAttemptPending, sync._channelSeat, sync._channelPads = nil, nil, nil
    sync._joinChainFailures, sync._joinRetryAt = nil, nil
    OverlordDB.channelRefusedAt, OverlordDB.channelHoles = nil, nil
    model({ [6] = "LookingForGroup", [7] = "Trade" })
    sync:JoinChannel()
    pump(20)
    assert(#joins == 1 and GetChannelName(channel) == 1, "fixture: ours did not join after the whole wait")
    held[lowestFree()] = "General"
    pump(60)
    assert(OverlordDB.channelHoles == nil, "a list that changed after our join was remembered: "
        .. tostring(OverlordDB.channelHoles and OverlordDB.channelHoles[myName]))
    -- The same wait, and an instance entered before the minute: nothing is remembered there.
    pending, joins = {}, {}
    sync._joinChannelAttemptPending, sync._channelSeat = nil, nil
    sync._joinChainFailures, sync._joinRetryAt = nil, nil
    model({ [6] = "LookingForGroup", [7] = "Trade" })
    sync:JoinChannel()
    pump(20)
    Overlord.InstanceSuspended = true
    pump(60)
    Overlord.InstanceSuspended = false
    assert(OverlordDB.channelHoles == nil, "a list was remembered from inside an instance")
    -- A remembered list is looked at again a minute after each join: still the same, it stays;
    -- contradicted (the channel that was missing came back after our join), it is forgotten and
    -- the next login waits in full again. Kept, it cut the wait to 2 s for good.
    OverlordDB.channelHoles = { [myName] = "6,7" }
    pending, joins = {}, {}
    sync._joinChannelAttemptPending, sync._channelSeat = nil, nil
    model({ [6] = "LookingForGroup", [7] = "Trade" })
    local began = now
    sync:JoinChannel()
    pump(8)
    assert(#joins == 1 and joins[1].at < began + 8, "a remembered list was waited for in full")
    pump(60)
    assert(OverlordDB.channelHoles and OverlordDB.channelHoles[myName] == "6,7", "a remembered list still true was forgotten")
    pending, joins = {}, {}
    sync._joinChannelAttemptPending, sync._channelSeat = nil, nil
    model({ [6] = "LookingForGroup", [7] = "Trade" })
    sync:JoinChannel()
    pump(8)
    held[lowestFree()] = "General"
    pump(60)
    assert(OverlordDB.channelHoles == nil, "a remembered list contradicted after the join was kept")
    -- The game already says "instance" before our own suspension: the wait stops, nothing joins.
    pending, joins = {}, {}
    sync._joinChannelAttemptPending, sync._channelSeat = nil, nil
    model({ [1] = "General" })
    sync:JoinChannel()
    local savedInside = IsInInstance
    IsInInstance = function() return true, "pvp" end
    pump(20)
    IsInInstance = savedInside
    assert(#joins == 0 and sync._joinChannelAttemptPending == nil, "our channel was joined while the game said instance")
    OverlordDB.channelHoles = { [myName] = "2,3,5" }
end
-- The report of 2026-11-16: every number held once the game is done (General /1 ... Trade /7),
-- but Trade and LookingForGroup come first and General a few seconds later. Ours waits for the
-- free numbers below them, lands after the last one, nothing of the player's moves, and nothing
-- is remembered (no number stayed free).
do
    pending, joins, printed = {}, {}, {}
    sync._joinChannelAttemptPending, sync._channelSeat, sync._channelPads = nil, nil, nil
    sync._joinChainFailures, sync._joinRetryAt = nil, nil
    OverlordDB.channelRefusedAt = nil
    assert(OverlordDB.channelHoles[myName] == "2,3,5", "fixture: the list remembered above is gone")
    model({ [6] = "LookingForGroup", [7] = "Trade" })
    local began = now
    sync:JoinChannel()
    pump(4)
    assert(#joins == 0, "ours joined at /1 while the game's first channels were still to come")
    held[1], held[2] = "General", "LocalDefense"
    pump(3)
    held[3], held[4], held[5] = "Services", "TradeLocal", "OOC"
    pump(20)
    assert(#joins == 1 and GetChannelName(channel) == 8, "ours did not land after the player's last channel: /"
        .. GetChannelName(channel))
    assert(held[1] == "General" and held[7] == "Trade", "a channel of the player moved")
    assert(joins[1].at >= began + 9 and joins[1].at < began + 9 + 5, "a full list waited more than its usual 2 s")
    assert(OverlordDB.channelHoles == nil, "a list without a free number kept what an older list had left")
end
-- A new character: General, Trade kept, LocalDefense.
at = seat({ [1] = "General", [3] = "LocalDefense" }, { [2] = "Trade" })
assert(at == 4 and held[1] == "General" and held[3] == "LocalDefense" and #tempJoins == 0,
    "a new character's channels moved or a pad was joined: /" .. at)
-- One channel operation for the whole chain that works: our join.
do
    local ops, quickJoin, quickLeave = {}, JoinChannelByName, LeaveChannelByName
    JoinChannelByName = function(nm) ops[#ops + 1] = now; return quickJoin(nm) end
    LeaveChannelByName = function(nm) ops[#ops + 1] = now; return quickLeave(nm) end
    at = seat({ [1] = "General", [3] = "LocalDefense" }, { [2] = "Trade" })
    JoinChannelByName, LeaveChannelByName = quickJoin, quickLeave
    assert(at == 4 and #ops == 1, "a join that works made " .. #ops .. " channel operations")
end
-- The addon never joins a temporary channel again.
for _, file in ipairs({ "Sync.lua", "SyncAux.lua", "SyncGuild.lua", "SyncDirectory.lua" }) do
    local f = assert(io.open(file, "r"))
    local text = f:read("*a")
    f:close()
    assert(not text:find("JoinTemporaryChannel", 1, true), file .. " joins a temporary channel")
end
-- 2.3.0: a chain refused earlier this session: the next one is one plain join, no pad, no leave.
do
    local quickJoin = JoinChannelByName
    JoinChannelByName = function(nm) joins[#joins + 1] = { name = nm, at = now } end   -- refused
    pending, joins, printed = {}, {}, {}
    sync._joinChannelAttemptPending, sync._channelSeat, sync._channelPads = nil, nil, nil
    sync._joinChainFailures, sync._joinRetryAt = 1, nil
    model({ [1] = "General", [3] = "LocalDefense" }, { [2] = "Trade" })
    sync:JoinChannel()
    pump(40)
    JoinChannelByName = quickJoin
    assert(#joins == 1 and #tempJoins == 0 and #left == 0,
        "a retry made " .. #joins .. " joins, " .. #tempJoins .. " pads, " .. #left .. " leaves")
    assert(sync._joinChainFailures == 2 and sync._joinRetryAt and not sync._joinChannelAttemptPending,
        "the single join did not end its chain as refused")
    -- A login or /reload within 6 h of a refusal (only the saved date is left): one plain join too,
    -- still after the calm wait; once it works, the refusal is forgotten (four tries again).
    assert(OverlordDB and OverlordDB.channelRefusedAt, "the refusal was not saved")
    JoinChannelByName = function(nm) joins[#joins + 1] = { name = nm, at = now } end
    pending, joins = {}, {}
    sync._joinChannelAttemptPending, sync._channelSeat, sync._channelPads = nil, nil, nil
    sync._joinChainFailures, sync._joinRetryAt = nil, nil
    model({ [1] = "General", [3] = "LocalDefense" }, { [2] = "Trade" })
    local startedAt = now
    sync:JoinChannel()
    pump(40)
    assert(#joins == 1 and #tempJoins == 0 and joins[1].at >= startedAt + 2,
        "a login after a saved refusal made " .. #joins .. " joins, " .. #tempJoins .. " pads")
    JoinChannelByName = quickJoin
    pending, joins = {}, {}
    sync._joinChannelAttemptPending, sync._channelSeat, sync._channelPads = nil, nil, nil
    sync._joinChainFailures, sync._joinRetryAt = nil, nil
    model({ [1] = "General", [3] = "LocalDefense" }, { [2] = "Trade" })
    sync:JoinChannel()
    pump(20)
    assert(#joins == 1 and OverlordDB.channelRefusedAt == nil, "a join that worked kept the refusal")
    OverlordDB.channelRefusedAt = time() - 7 * 3600
    assert(not sync:ChannelRefusedLately(), "a refusal older than 6 h still counts")
    OverlordDB.channelRefusedAt = nil
end
-- 2.3.1: the join takes a number but the server refuses what we send there (live since
-- 2026-11-05). That seat is no success: the next chain stays a single plain join, the wait grows,
-- and the refusal is saved; a channel that carries again forgets it.
do
    pending, joins = {}, {}
    sync._joinChannelAttemptPending, sync._channelSeat, sync._channelPads = nil, nil, nil
    sync._joinChainFailures, sync._joinRetryAt, sync._channelRefusedAt = nil, nil, nil
    OverlordDB.channelRefusedAt = nil
    sync._channelRefusedAt = now    -- (SyncGuild NoteChannelRefused, tested in forever_guild_lane)
    model({ [1] = "General", [3] = "LocalDefense" }, { [2] = "Trade" })
    sync:JoinChannel()
    pump(20)
    assert(#joins == 1 and #tempJoins == 0 and #left == 0,
        "a channel refusing our messages was joined with " .. #tempJoins .. " pads and " .. #left .. " leaves")
    assert(numberOf(channel) > 0, "fixture: the join took a number")
    assert(sync._joinChainFailures == 1 and sync._joinRetryAt and OverlordDB.channelRefusedAt,
        "a seat in a channel refusing our messages counted as a success")
    sync._channelRefusedAt, OverlordDB.channelRefusedAt = nil, nil
    sync._joinChainFailures, sync._joinRetryAt = nil, nil
end
-- Every number up to the player's last one taken: no pad at all.
at = seat({ [1] = "General", [2] = "LocalDefense", [3] = "A", [4] = "B", [5] = "C", [6] = "Mine" })
assert(at == 7 and #tempJoins == 0, "pads joined with no hole to fill")
-- Too many holes (a single channel far down): no pads, the join of always.
at = seat({ [12] = "Mine" })
assert(#tempJoins == 0 and at == 1, "more than six pads were joined")
-- Already in (a /reload): nothing moves, nothing is padded.
model({ [1] = "LocalDefense", [2] = "General", [4] = channel }, { [3] = "Trade" })
pending, joins = {}, {}
sync._joinChannelAttemptPending = nil
sync:JoinChannel()
pump(20)
assert(#joins == 0 and #tempJoins == 0 and GetChannelName(channel) == 4, "a joined channel was moved")
-- An instance in the middle of the calm wait: no join.
model({ [1] = "LocalDefense", [2] = "General" }, { [3] = "Trade", [5] = "TradeLocal" })
pending, joins = {}, {}
sync._joinChannelAttemptPending, sync._channelSeat, sync._channelPads = nil, nil, nil
sync:JoinChannel()
pump(1)
Overlord.InstanceSuspended = true
pump(20)
Overlord.InstanceSuspended = false
assert(#joins == 0 and GetChannelName(channel) == 0, "an instance let the seat join")
-- Pads of 2.0.8-2.3.0 left by a /reload after the update are still swept at start.
model({ [1] = "LocalDefense", [2] = "General", [4] = "OvPadabc1231" })
sync:ReleaseChannelPads(true)
assert(not held[4] and left[1] == "OvPadabc1231", "a pad left by a /reload was not swept")
-- An unexpected error in the seat: the join goes plainly, nothing stays pending.
model({ [1] = "LocalDefense", [2] = "General" }, { [3] = "Trade" })
pending, joins = {}, {}
sync._joinChannelAttemptPending, sync._channelSeat, sync._channelPads = nil, nil, nil
local realRead = sync.ReadPlayerChannels
sync.ReadPlayerChannels = function() error("unexpected") end
sync:JoinChannel()
pump(10)
sync.ReadPlayerChannels = realRead
assert(#joins == 1 and GetChannelName(channel) > 0 and not sync._joinChannelAttemptPending,
    "an error in the seat held the join")
-- Only the exact pad names are pads; a protected name is never read.
assert(not sync:IsChannelPad("OvPadabc") and not sync:IsChannelPad("OvPadzzzzzz1") and sync:IsChannelPad("OvPad0a1b2c3"))
canaccessvalue = function(v) return v ~= "OvPad0a1b2c3" end
assert(not sync:IsChannelPad("OvPad0a1b2c3"), "a protected name was read")
canaccessvalue = nil
-- 2.2.0: a pad whose leave the server refused ("you are going too fast", seen in game
-- 2026-11-06) is swept by the 60 s ticker, once no join is under way; never during a seat.
-- (2.3.1: only a pad left by 2.3.0 or older can still be there.)
model({ [1] = "LocalDefense", [5] = "OvPad296c3f1" })
held[6] = channel
sync._joinChannelAttemptPending, sync._channelPads = nil, nil
-- (The ticker of part 1: StartChannelRetryLoop is a stub since part 3.)
sync._joinChannelAttemptPending = 99
ticker.run()
assert(held[5] == "OvPad296c3f1", "a pad was swept during a join")
sync._joinChannelAttemptPending = nil
ticker.run()
pump(3)   -- (2.2.2: one channel operation per CHANNEL_OP_GAP, whatever sequence it belongs to)
assert(not held[5] and held[6] == channel and held[1] == "LocalDefense", "the stray pad stayed, or more was left")

-- 2.8.7: General given back its /1 (report 2026-12-08). A character shifted once (General saved
-- at /2, /1 free for good): ours lands on /1 at every login. Right after that join, ours and
-- General swap, General keeps its colour, and nothing else of the player's moves.
do
    local swaps, colours = {}, {}
    local plainName = GetChannelName
    GetChannelName = function(which)
        if type(which) == "number" then
            if held[which] then return which, held[which] end
            return 0
        end
        return plainName(which)
    end
    C_ChatInfo = C_ChatInfo or {}
    local realSwap, realDescribe = C_ChatInfo.SwapChatChannelsByChannelIndex, C_ChatInfo.GetChannelInfoFromIdentifier
    C_ChatInfo.SwapChatChannelsByChannelIndex = function(a, b)
        swaps[#swaps + 1] = { a, b }
        held[a], held[b] = held[b], held[a]
    end
    C_ChatInfo.GetChannelInfoFromIdentifier = function(nm)
        if type(nm) ~= "string" then return nil end
        return { name = nm, zoneChannelID = nm:find("^General") and 1 or (nm:find("^Trade") and 2 or 0) }
    end
    local realColours, realChange = ChatTypeInfo, ChangeChatColor
    ChatTypeInfo = {}
    for n = 1, 20 do ChatTypeInfo["CHANNEL" .. n] = { r = n / 100, g = 0.5, b = 0.25 } end
    ChangeChatColor = function(kind, r, g, b) colours[#colours + 1] = { kind = kind, r = r, g = g, b = b } end
    local function fresh() swaps, colours = {}, {} end

    -- The shifted character: General /2, Trade /3, LocalDefense /4, /1 free.
    fresh()
    OverlordDB.channelHoles = nil
    at = seat({ [2] = "General - Elwynn Forest", [4] = "LocalDefense" }, { [3] = "Trade" }, 20)
    assert(#swaps == 1 and swaps[1][1] == 1 and swaps[1][2] == 2, "ours on /1 ahead of General did not swap with it")
    assert(held[1] == "General - Elwynn Forest" and GetChannelName(channel) == 2 and held[4] == "LocalDefense" and kept[3],
        "General is not back on /1, or another channel moved")
    assert(#colours == 2 and colours[1].kind == "CHANNEL1" and colours[1].r == 0.02
        and colours[2].kind == "CHANNEL2" and colours[2].r == 0.01, "General did not keep its colour")
    -- (The free /1 is not remembered as the player's own: the list changed after our join.)
    pump(60)
    assert(not (OverlordDB.channelHoles and OverlordDB.channelHoles[myName] == "2,3,4"),
        "the free /1 was remembered after General got it back")
    -- The next login: General saved on /1, ours lands after it, nothing swaps.
    fresh()
    at = seat({ [1] = "General - Elwynn Forest", [4] = "LocalDefense" }, { [3] = "Trade" }, 20)
    assert(at == 2 and #swaps == 0 and #colours == 0, "a character already repaired was swapped again: /" .. at)
    -- Ours on /1 but /2 is not General (the player left General): nothing moves.
    fresh()
    at = seat({ [2] = "Trade - City", [3] = "LocalDefense" }, nil, 20)
    assert(at == 1 and #swaps == 0 and held[2] == "Trade - City", "a channel other than General was swapped")
    -- Ours anywhere but /1: nothing moves.
    fresh()
    at = seat({ [1] = "LocalDefense", [3] = "General - Elwynn Forest" }, nil, 20)
    assert(at == 2 and #swaps == 0, "ours off /1 swapped a channel")
    fresh()
    at = seat({ [1] = "LocalDefense", [2] = "General - Elwynn Forest" }, nil, 20)
    assert(at == 3 and #swaps == 0 and held[1] == "LocalDefense", "ours on /3 swapped the player's /1 and /2")
    fresh()
    local distinct = ChatTypeInfo
    ChatTypeInfo = {}
    for n = 1, 20 do ChatTypeInfo["CHANNEL" .. n] = { r = 1, g = 0.75, b = 0.75 } end
    at = seat({ [2] = "General - Elwynn Forest", [4] = "LocalDefense" }, { [3] = "Trade" }, 20)
    assert(#swaps == 1 and #colours == 0, "equal colours were written again")
    ChatTypeInfo = distinct
    -- A protected name is never read, and an instance swaps nothing.
    fresh()
    canaccessvalue = function(v) return v ~= "General - Elwynn Forest" end
    at = seat({ [2] = "General - Elwynn Forest" }, nil, 20)
    canaccessvalue = nil
    assert(at == 1 and #swaps == 0, "a protected channel name was read")
    model({ [1] = channel, [2] = "General - Elwynn Forest" })
    fresh()
    Overlord.InstanceSuspended = true
    local savedInside = IsInInstance
    IsInInstance = function() return true, "pvp" end
    assert(sync:GiveBackGeneralSeat(1) == false and #swaps == 0, "a swap was made inside an instance")
    IsInInstance = savedInside
    Overlord.InstanceSuspended = false
    -- No swap API on the client: nothing, and no error.
    C_ChatInfo.SwapChatChannelsByChannelIndex = nil
    assert(sync:GiveBackGeneralSeat(1) == false, "a client without the swap API swapped")
    C_ChatInfo.SwapChatChannelsByChannelIndex, C_ChatInfo.GetChannelInfoFromIdentifier = realSwap, realDescribe
    ChatTypeInfo, ChangeChatColor = realColours, realChange
    GetChannelName = plainName
end

print("forever_join_chain: ok")
