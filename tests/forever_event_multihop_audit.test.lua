-- Deliver a production victory (TV) across three real Relay forwarding hops into the
-- production dispatcher. (3.0.0: what it says of the front line is heard by Campaign, whose
-- merge takes a repeated copy once: forever_campaign_*.)
assert(loadfile("tests/forever_event_replay_audit.test.lua"))()

local receiver = Overlord
local receiverNet = receiver.Relay
local receiverSync = receiver.Sync
local startTime = time()
local now, pending = 100, {}
function GetTime() return now end
function time() return startTime + math.floor(now - 100) end
function GetServerTime() return time() end
C_Timer.After = function(delay, callback)
    pending[#pending + 1] = { at = now + delay, run = callback }
end

local nodes = {}
local function node(name, faction)
    local addon = {
        Version = "1.0.0", RelayEnabled = true,
        PlayerFaction = faction, name = name, Sync = {},
        RealmPools = {
            GetOverlordPoolTag = function() return "global" end,
            NormalizeRegionPool = function(_, pool)
                return pool == "global" and pool or ""
            end,
        },
    }
    local sync = addon.Sync
    function sync:CanonicalForeverName(value)
        return type(value) == "string" and value:match("^%a+ %a+$") and value or nil
    end
    function sync:ForeverIdentitiesMatch(a, b)
        return type(a) == "string" and type(b) == "string" and a:lower() == b:lower()
    end
    function sync:GetPlayerFullName() return name end
    function sync:GetChannelId() return nil end
    function sync:SendToGroup() return false end
    function sync:SendToChannel() return false end
    function sync:GetBetaBNetTargets() return { 1 } end
    function sync:GetBetaBNetTargetInfo()
        return addon.nextFaction, addon.nextName
    end
    function sync:SendToBNet(_, kind, data)
        if addon.nextIsProduction then
            -- The final hop enters through the real Battle.net dispatcher,
            -- which resolves the authenticated gateway before Relay.
            receiverSync:OnBNetMessage("R2:Forever_eu_A:" .. kind .. ":" .. data, 123)
            return true
        end
        local nextNet = assert(addon.nextNet)
        if kind == "BR" then
            return nextNet:Receive(data, name, "BNET", 1)
        elseif kind == "BF" then
            return nextNet:ReceiveFragment(data, name, "BNET", 1)
        end
        return false
    end
    function sync:OnAddonMessage() end
    Overlord = addon
    assert(loadfile("SyncRelay.lua"))()
    nodes[#nodes + 1] = addon
    return addon
end

local origin = node("Origin Tester", "Alliance")
local relay = node("Relay Tester", "Horde")
local bridge = node("Bridge Tester", "Alliance")
Overlord = receiver
origin.nextNet, origin.nextName, origin.nextFaction = relay.Relay, relay.name, relay.PlayerFaction
relay.nextNet, relay.nextName, relay.nextFaction = bridge.Relay, bridge.name, bridge.PlayerFaction
bridge.nextNet, bridge.nextName, bridge.nextFaction = receiverNet,
    receiverSync:GetPlayerFullName(), receiver.PlayerFaction
bridge.nextIsProduction = true

-- 1.2.1: an old (<= 1.1.10) client's DX is no longer relayed at all, nor a VB (3.0.0).
assert(origin.Relay:Broadcast("DX", "730:270:1:redridge:1:Origin Tester:global:0:0:11") == 0,
    "The relay still carries legacy DX")
assert(origin.Relay:Broadcast("VB", "1790016000:global:front1,A,1,1,20,1000") == 0, "The relay still carries VB")
local got = {}
receiverSync.OnReceiveTotalVictory = function(_, payload, sender) got[#got + 1] = { payload, sender } end

local tv = "E000000000:12:34:~fabcd000000000"
assert(origin.Relay:Broadcast("TV", tv) == 1)
local function drain()
    local ticks = 0
    while #pending > 0 do
        ticks = ticks + 1
        assert(ticks < 10000, "Three-hop event relay did not settle")
        table.sort(pending, function(a, b) return a.at < b.at end)
        local nextTimer = table.remove(pending, 1)
        now = nextTimer.at
        nextTimer.run()
    end
end
drain()
assert(not receiverNet.stats.lastError, receiverNet.stats.lastError)
assert(#got == 1 and got[1][1] == tv and got[1][2] == "Origin Tester", "Three-hop TV was lost: " .. #got)
assert(receiverNet.peers["origin tester"] and receiverNet.peers["origin tester"].hops == 3,
    "Receiver did not learn the three-hop origin route")
print("Forever event multihop: a victory survives three relay hops under its author's name; DX and VB not relayed")
