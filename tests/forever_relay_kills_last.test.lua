-- Relay saturation, 2026-09-30 (queue 123-126/128): every player near an outpost
-- relayed the same routine outpost state, each capture tick queued another copy,
-- and stale items behind the lane heads held slots until their TTL. Now:
--  * an identical routine OP already relayed within 10 min (1 min if the state
--    changed less than 10 min ago) is not queued again;
--  * an unsent in-progress OP of the same origin and site is replaced in place;
--  * relayed shard presence (SH) never displaces anything;
--  * a full queue first frees unsent items that outlived their TTL.
local now = 100
function GetTime() return now end
function time() return 1790016000 + math.floor(now) end
function IsInInstance() return false end
function IsInGroup() return false end
C_Timer = { After = function() end }
function strsplit(sep, value, limit)
    local fields, start = {}, 1
    while not limit or #fields < limit - 1 do
        local at = value:find(sep, start, true)
        if not at then break end
        fields[#fields + 1] = value:sub(start, at - 1)
        start = at + #sep
    end
    fields[#fields + 1] = value:sub(start)
    return (unpack or table.unpack)(fields)
end
Overlord = { Version = "1.2.4", PlayerFaction = "Alliance",
    RealmPools = { GetOverlordPoolTag = function() return "global" end,
        NormalizeRegionPool = function(_, pool) return pool == "global" and pool or "" end }, Sync = {} }
local sync = Overlord.Sync
function sync:GetPlayerFullName() return "Gateway Tester" end
function sync:CanonicalForeverName(name) return type(name) == "string" and name:match("^%a+ %a+$") and name or nil end
function sync:ForeverIdentitiesMatch(a, b) return a:lower() == b:lower() end
function sync:GetChannelId() return nil end
function sync:GetBetaBNetTargets() return { 1 } end
function sync:GetBetaBNetTargetInfo() return "Horde", "Reader Tester" end
function sync:SendToBNet() return true end
function sync:OnAddonMessage() end
function sync:SendSyncRequest() return true end
function sync:SendToChannel() return true end
local function load()
    assert(loadfile("SyncRelay.lua"))()
    local net = Overlord.Relay
    net.peers["reader tester"] = {
        at = now, via = "Reader Tester", name = "Reader Tester", transport = "BNET", bnet = 1, hops = 1,
    }
    return net
end
local net = load()
-- 2.9.1 (audit of 2026-12-16): a full queue gives the slot of a waiting bulk packet to an urgent
-- one; the kill totals (K) go last, after every other table (HK > KB > the others). The oldest
-- waiting packet went, whatever it was: a K displaced was lost until the player's next kill.
local function forwarded(kind, i, payload)
    return net:Queue({ region = "global", id = kind .. i, at = time(),
        target = "*", path = { "Origin" .. i .. " Tester", "Gateway Tester" }, kind = kind,
        payload = payload })
end
local function lanes() return Overlord.MemoryParts["SyncRelay.lua"]() end
local function count(kind)
    local n, lane = 0, lanes().bulkLane
    for i = lane.head, #lane.items do
        local item = lane.items[i]
        if item and item.p.kind == kind then n = n + 1 end
    end
    return n
end
Overlord.MemoryParts = Overlord.MemoryParts or {}
net = load()
-- The kill totals first (the oldest), then other bulk traffic until the queue is full.
for i = 1, 20 do assert(forwarded("K", i, "live-" .. i), "Test setup: a kill total refused") end
local others = 0
for i = 1, 300 do if forwarded("EK", 100 + i, "enemy-" .. i) then others = others + 1 end end
assert(others > 0 and not forwarded("EK", 999, "enemy-full"), "Test setup: the queue never filled " .. others .. " " .. net:GetQueueSummary().total)
local displaced, kills = net.stats.displaced or 0, count("K")
assert(kills == 20, "Test setup: kill totals " .. kills)
-- An urgent packet takes a slot: never a kill total's while another bulk packet waits.
for i = 1, 3 do assert(forwarded("CB", 500 + i, "boss-" .. i), "an urgent packet was refused by a full queue") end
assert((net.stats.displaced or 0) == displaced + 3, "fixture: the urgent packets displaced nothing")
assert(count("K") == 20, "an urgent packet displaced a kill total while other bulk traffic waited: " .. count("K"))
assert((net.stats.killsDisplaced or 0) == 0, "a kill total was counted as displaced")
-- With nothing but kill totals waiting, the oldest goes, counted.
net = load()
for i = 1, 300 do forwarded("K", 2000 + i, "live-" .. i) end
assert(not forwarded("K", 2999, "live-full"), "Test setup: the queue never filled with kill totals")
assert(forwarded("CB", 3000, "boss"), "an urgent packet was refused by a queue of kill totals")
assert((net.stats.killsDisplaced or 0) == 1, "a kill total displaced was not counted")
print("forever_relay_kills_last: OK")
