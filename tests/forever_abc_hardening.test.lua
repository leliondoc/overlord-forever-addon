-- Regression tests for the network fixes, Layers OL kept as released, and the 40v40 performance fixes.
local now = 500
function GetTime() return now end
function time() return 1790016000 + math.floor(now) end
function GetServerTime() return time() end
function GetLocale() return "enUS" end
function wipe(t) for k in pairs(t) do t[k] = nil end; return t end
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

local timers = {}
C_Timer = {
    After = function(d, fn) timers[#timers + 1] = { at = now + d, fn = fn } end,
    NewTicker = function() return { Cancel = function() end } end,
    NewTimer = function() return { Cancel = function() end } end,
}

local frames = {}
local methods = {}
function methods:SetScript(ev, fn) self.scripts = self.scripts or {}; self.scripts[ev] = fn end
function methods:RegisterEvent() end
function methods:UnregisterEvent() end
function methods:RegisterUnitEvent() end
setmetatable(methods, { __index = function(_, key)
    if key:match("^Set") or key:match("^Register") or key == "Hide" or key == "Show" then return function() end end
end })
function CreateFrame() local f = setmetatable({}, { __index = methods }); frames[#frames + 1] = f; return f end

local units = {}
local inCombatByUnit = {}
local playerInCombat = false
local grouped = false
function IsInGroup() return grouped end
function IsInRaid() return false end
function IsInInstance() return false end
function UnitExists(u) return units[u] ~= nil end
function UnitIsPlayer(u) return units[u] ~= nil and units[u].player == true end
function UnitIsUnit(a, b) return a == b end
function UnitIsVisible(u) return units[u] ~= nil and units[u].hidden ~= true end
function UnitInPhase(u) return units[u] == nil or units[u].phasedOut ~= true end
function UnitIsDead() return false end
function UnitIsGhost() return false end
function UnitGUID(u) return units[u] and units[u].guid end
function GetUnitName(u) return units[u] and units[u].name end
UnitName = GetUnitName
function UnitFactionGroup(u) return (units[u] and units[u].faction) or "Alliance" end
function UnitAffectingCombat(u)
    if u == "player" then return playerInCombat end
    return inCombatByUnit[u] == true
end
function InCombatLockdown() return playerInCombat end

-- ============================================================
-- 1. Layers OL stays as released: no merge on a peer's word alone, no hop from plates leaving,
--    no /say sighting, the bench constants unchanged (the bench rule: never loosen the mark).
-- ============================================================
Overlord = { L = {} }
assert(loadfile("Core.lua"))()
local shard = Overlord.Shard
local MARK = shard.MARK
assert(MARK.BROADCAST_GAP == 10 and MARK.GROUP_SCAN == 10,
    "Layers OL bench constants changed: " .. tostring(MARK.BROADCAST_GAP) .. "/" .. tostring(MARK.GROUP_SCAN))
for _, ev in ipairs(shard.PULSE_EVENTS) do
    assert(ev ~= "NAME_PLATE_UNIT_REMOVED" and ev ~= "CHAT_MSG_SAY" and ev ~= "CHAT_MSG_YELL",
        "Layers OL must not listen to " .. ev)
end
Overlord.Sync = {
    CanonicalForeverName = function(_, name)
        if type(name) ~= "string" then return nil end
        return name:match("^([^%-]+)") or name
    end,
    CanonicalForeverNameFromUnit = function(_, unit) return units[unit] and units[unit].name end,
    GetCaptureContributorDedupKey = function(_, name) return ((name:match("^([^%-]+)") or name):lower()) end,
    BroadcastShard = function() end,
    IsSenderLocalPlayer = function(_, name) return name == "Me Player" end,
}
Overlord.InActiveFront = true
shard:Initialize()

local onShardEvent
for _, f in ipairs(frames) do
    if f.scripts and f.scripts.OnEvent then onShardEvent = f.scripts.OnEvent end
end
assert(onShardEvent, "Shard event handler missing")

local function see(token, name, extra)
    local u = { player = true, guid = "Player-1-" .. name:gsub("%s", ""), name = name }
    for k, v in pairs(extra or {}) do u[k] = v end
    units[token] = u
end

-- 1a. A peer's word does not move our mark by itself: the merge waits for the group scan.
shard:ClearSight(0)
shard:SetMark(700001)
see("nameplate1", "Fast Peer")
onShardEvent(nil, "NAME_PLATE_UNIT_ADDED", "nameplate1")
now = now + MARK.GUARD + 1
shard:SetPlayerShard("Fast Peer", 400022, true)
assert(shard:GetCurrentShardID() == 700001,
    "SetPlayerShard merged on the spot: " .. tostring(shard:GetCurrentShardID()))

-- 1b. Plates leaving sight (a mount, a turn of the camera) are no layer hop.
shard:ClearSight(0)
shard:SetMark(500044)
local epochBefore = shard.layerEpoch
for i = 1, 4 do
    local tok = "nameplate" .. (10 + i)
    see(tok, "Flush Player" .. i)
    onShardEvent(nil, "NAME_PLATE_UNIT_ADDED", tok)
end
now = now + 0.5
for i = 1, 4 do
    onShardEvent(nil, "NAME_PLATE_UNIT_REMOVED", "nameplate" .. (10 + i))
end
assert(shard.layerEpoch == epochBefore and shard:GetCurrentShardID() == 500044,
    "4 nameplates leaving changed the layer: epoch " .. tostring(shard.layerEpoch) .. ", mark "
    .. tostring(shard:GetCurrentShardID()))

-- ============================================================
-- 2. SyncRelay (a deferred GROUP task waits for the channel) & SyncDirectory (deferred CommitChain)
-- ============================================================
local relayHost = {
    Version = "2.8.0", RelayEnabled = true, PlayerFaction = "Alliance",
    RealmPools = {
        GetOverlordPoolTag = function() return "global" end,
        NormalizeRegionPool = function(_, p) return p == "global" and p or "" end,
    },
    Sync = {},
}
function relayHost.Sync:CanonicalForeverName(n) return type(n) == "string" and n:match("^%a+ %a+$") and n or nil end
function relayHost.Sync:ForeverIdentitiesMatch(a, b) return tostring(a):lower() == tostring(b):lower() end
function relayHost.Sync:GetPlayerFullName() return "Self Hero" end
function relayHost.Sync:GetChannelId() return nil end
function relayHost.Sync:GetBetaBNetTargets() return {} end
function relayHost.Sync:SendToGroup() return false, "budget" end
function relayHost.Sync:SendToChannel() return false, "budget" end
function relayHost.Sync:SendWhisper() return true end
function relayHost.Sync:ChannelTokenReady() return false end
function relayHost.Sync:OnAddonMessage() end

Overlord = relayHost
assert(loadfile("SyncRelay.lua"))()
local net = relayHost.Relay

-- 2a. GROUP task with defers > 0 is NOT ready when channelReady == false (prevents HoL blocking)
local fakeItem = {
    p = { at = time(), kind = "C" },
    index = 1,
    tasks = { { transport = "GROUP", defers = 1 } },
}
assert(net._taskReady(fakeItem, false, time(), false) == false,
    "Deferred GROUP task must wait when channelReady is false")
assert(net._taskReady(fakeItem, true, time(), false) == true,
    "Deferred GROUP task must be ready when channelReady is true")

-- 2c. SyncDirectory deferred CommitChain does not deduct tokens or poison cover when rejected
Overlord = relayHost
relayHost.GuildLane = {
    ChannelDown = function() return true end,
    IsActive = function() return false end,
    CoverKey = function(_, p) return p.kind .. "|" .. p.payload, 30 end,
}
assert(loadfile("SyncDirectory.lua"))()
local dir = relayHost.ChannelDirectory
dir.IsActive = function() return true end
dir.names = { "Ally One" }
dir.partners["ally one"] = { name = "Ally One", heardAt = now, chainAt = now }
net.peers["ally one"] = { name = "Ally One", at = now, via = "Ally One", transport = "WHISPER", hops = 1 }
dir.chain.tokens = 10
dir.chain.at = now
local pkt = { kind = "OP", payload = "v2:menethil:in_progress:Alliance:1:100", target = "*", path = { "Self Hero" } }
local targets, plan = dir:ChainTargets(pkt, 1, true)
assert(targets and #targets == 1 and plan, "Deferred ChainTargets should return targets and plan")
assert(dir.chain.tokens == 10, "Deferred ChainTargets leaked tokens before commit: " .. tostring(dir.chain.tokens))
assert(next(dir.chain.cover) == nil, "Deferred ChainTargets poisoned chain.cover before commit")
dir:CommitChain(plan)
assert(dir.chain.tokens == 9, "CommitChain did not deduct tokens: " .. tostring(dir.chain.tokens))
assert(next(dir.chain.cover) ~= nil, "CommitChain did not record chain.cover")

-- ============================================================
-- 3. Lot C: ZoneControl combat on-foot fast-path & RankProof combat early-exit
-- ============================================================
local bulkCalls = 0
local spellPresent = {}
bulkAuras = {}
C_Secrets = { ShouldAurasBeSecret = function() return false end, ShouldSpellAuraBeSecret = function() return false end }
C_UnitAuras = {
    GetUnitAuras = function()
        bulkCalls = bulkCalls + 1
        return bulkAuras
    end,
    GetUnitAuraBySpellID = function(_, spellID)
        return spellPresent[spellID] and { spellId = spellID } or nil
    end,
}
Overlord = { L = {}, PlayerFaction = "Alliance" }
assert(loadfile("ZoneControl.lua"))()
local zc = Overlord.ZoneControl
see("raid1", "Tank Ally", { faction = "Alliance" })
inCombatByUnit["raid1"] = true

-- First scan in combat calls GetUnitAuras once and learns raid1 is on foot in combat
assert(zc:IsPlayerInNonCaptureStateForSync("raid1", nil, units["raid1"].guid) == false)
assert(bulkCalls == 1, "First combat scan should run bulk check once")
-- A second scan a moment later skips the bulk read
now = now + 2
assert(zc:IsPlayerInNonCaptureStateForSync("raid1", nil, units["raid1"].guid) == false)
assert(bulkCalls == 1, "Combat on-foot scan within the window should skip GetUnitAuras: bulkCalls=" .. bulkCalls)
-- Combat-castable aura (Vanish 11327) is still caught immediately via targeted check
spellPresent[11327] = true
assert(zc:IsPlayerInNonCaptureStateForSync("raid1", nil, units["raid1"].guid) == true,
    "Vanish in combat must still block capture")
spellPresent[11327] = nil
-- The on-foot proof expires: a mount taken since (combat flag still set) is seen by the bulk read
assert(zc:IsPlayerInNonCaptureStateForSync("raid1", nil, units["raid1"].guid) == false)
local before = bulkCalls
now = now + 7
bulkAuras = { { spellId = 999999, isMounted = true } }
assert(zc:IsPlayerInNonCaptureStateForSync("raid1", nil, units["raid1"].guid) == true,
    "A mount after the on-foot window must block capture")
assert(bulkCalls == before + 1, "Expired on-foot proof must re-run the bulk read")
bulkAuras = {}
-- Leaving combat clears the on-foot stamp and re-enables the bulk check on the next scan
inCombatByUnit["raid1"] = false
before = bulkCalls
assert(zc:IsPlayerInNonCaptureStateForSync("raid1", nil, units["raid1"].guid) == false)
assert(bulkCalls == before + 1, "Leaving combat must re-enable bulk mount check")

-- RankProof TryInspect exits on InCombat before touching UnitFactionGroup
local factionReads = 0
local origUfg = UnitFactionGroup
UnitFactionGroup = function(u) factionReads = factionReads + 1; return origUfg(u) end
playerInCombat = true
Overlord = { L = {}, PlayerFaction = "Alliance", Version = "2.8.0" }
assert(loadfile("RankProof.lua"))()
assert(Overlord.RankProof:TryInspect("nameplate1", false, true) == "combat",
    "RankProof:TryInspect must return combat immediately")
assert(factionReads == 0, "RankProof:TryInspect read UnitFactionGroup during combat: " .. factionReads)

print("Hardening: Layers OL unchanged, GROUP HoL, deferred ChainTargets, combat aura fast-path with expiry, RankProof combat gate OK")
