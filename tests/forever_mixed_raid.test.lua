-- 2.12.1: a group of both factions, without any Battle.net friend: its members are the only link
-- between the two sides. No whisper crosses them; the group's own messages do.
--  (A) A capture of our side is said there under its author's name and ours, whatever hands it took.
--  (B) A capture of theirs heard there starts again under its author's name and ours.
--  (C) A map asked of a mate of the other side, and its answer, go by the group; nothing else does.
math.randomseed(7)
assert(loadfile("tests/forever_world_kills.test.lua"))()
function GetChannelName() return 5 end
function securecall(fn, ...) return fn(...) end
function strsplit(sep, value, limit)
    local fields, start = {}, 1
    while not limit or #fields < limit - 1 do
        local at = value:find(sep, start, true)
        if not at then break end
        fields[#fields + 1] = value:sub(start, at - 1); start = at + #sep
    end
    fields[#fields + 1] = value:sub(start)
    return (unpack or table.unpack)(fields)
end
C_Club = { GetSubscribedClubs = function() return {} end }
Enum = Enum or {}; Enum.ClubType = Enum.ClubType or { Character = 1 }
local s = Overlord.Sync
assert(loadfile("SyncRelay.lua"))()
local net = Overlord.Relay
net.BridgeChannelHold = { 0, 0 }
Overlord.RelayEnabled = true
Overlord.PlayerFaction = "Horde"
function s:GetChannelId() return 5 end
function s:GetPlayerFullName() return "Local Tester" end
function IsInInstance() return false end
function IsInGroup() return true end

local clock = 1000
function GetTime() return clock end
local timers = {}
C_Timer = { After = function(delay, fn) timers[#timers + 1] = { at = clock + delay, fn = fn } end,
    NewTicker = function() return {} end }
local function advance(seconds)
    local stop = clock + seconds
    while true do
        table.sort(timers, function(a, b) return a.at < b.at end)
        local timer = timers[1]
        if not timer or timer.at > stop then break end
        table.remove(timers, 1)
        clock = timer.at
        timer.fn()
    end
    clock = stop
end

local sent, bnet = {}, {}
function s:SendAddonChecked(msg, chatType, target)
    sent[#sent + 1] = { msg = msg, chatType = chatType, target = target }
    return true
end
function s:SendToBNet(id, kind, payload)
    bnet[#bnet + 1] = { id = id, kind = kind, payload = payload }
    return true
end
local friends = { faction = {} }
function s:GetBetaBNetTargets() return friends end
function s:GetBetaBNetTargetInfo(id)
    for _, f in ipairs(friends) do if f == id then return friends.faction[id], "Abri Bridger" end end
    return nil
end
s.OnAddonMessage = function() end -- only the relay's forwarding is under test

-- Every packet the relay takes for sending.
local queued, group = {}, {}
local realQueue = net.Queue
function net:Queue(p, ...)
    queued[#queued + 1] = p
    return realQueue(self, p, ...)
end
local function queuedWith(marker)
    local out = {}
    for _, p in ipairs(queued) do
        if type(p.payload) == "string" and p.payload:find(marker, 1, true) then out[#out + 1] = p end
    end
    return out
end
local function bnetWith(marker)
    local n = 0
    for _, row in ipairs(bnet) do if tostring(row.payload):find(marker, 1, true) then n = n + 1 end end
    return n
end
local function sentWith(marker, chatType)
    local n = 0
    for _, row in ipairs(sent) do
        if row.msg:find(marker, 1, true) and (not chatType or row.chatType == chatType) then n = n + 1 end
    end
    return n
end
local serial = 0
local function hear(path, kind, payload, sender, transport, bnetID)
    serial = serial + 1
    return net:Receive("eu|x-" .. serial .. "|" .. time() .. "|*|" .. path .. "|" .. kind .. "|" .. payload,
        sender, transport, bnetID)
end
-- (zone : status : owner : hold : side of the capturer : ...)
local function start(zone, side, marker)
    return zone .. ":in_progress::5:" .. side .. ":w1:" .. marker
end


-- Two mates of ours, two of theirs.
local roster = { "Mate One", "Mate Two", "Foe One", "Foe Two" }
local mixed = true
function IsInRaid() return false end
function GetNumGroupMembers() return #roster + 1 end
local function index(unit) return tonumber(tostring(unit):match("^party(%d+)$")) end
function UnitExists(unit) return index(unit) ~= nil and roster[index(unit)] ~= nil end
function UnitFactionGroup(unit)
    local i = index(unit)
    return i and mixed and roster[i]:find("^Foe") and "Alliance" or "Horde"
end
local realName = Overlord.SafeGetUnitName
Overlord.SafeGetUnitName = function(self, unit, withRealm)
    if index(unit) then return roster[index(unit)] end
    return realName(self, unit, withRealm)
end
function s:SendToGroup(kind, payload) group[#group + 1] = kind .. ":" .. tostring(payload); return true end
local function saidToGroup(marker)
    local n = 0
    for _, row in ipairs(group) do if row:find(marker, 1, true) then n = n + 1 end end
    return n
end
local function reset()
    advance(200)
    sent, bnet, queued, group = {}, {}, {}, {}
    for _, name in ipairs({ "Hand Three", "Mate One", "Foe One" }) do
        net.peers[name:lower()] = { name = name, at = clock, via = name, transport = "WHISPER", hops = 1 }
    end
end
s:OnGroupChanged()
local any, count = s:GroupHoldsEnemy()
assert(any == true and count == 2, "mates of the other faction counted: " .. tostring(count))
assert(net:IsEnemyMate("Foe One") and not net:IsEnemyMate("Mate One") and not net:IsEnemyMate("Nobody Here"), "who plays the other faction")
reset()

-- (A) Four names, by whisper: said to the group once, under two names. So is a start, and a release.
hear("Orc Capturer,Hand One,Hand Two,Hand Three", "C", "barrens_crossroads:x:Horde:FOURTHEND", "Hand Three", "WHISPER")
hear("Orc Capturer,Hand One,Hand Two,Hand Three", "ZS", start("barrens_crossroads", "H", "FOURTHSTART"), "Hand Three", "WHISPER")
advance(6)
for _, marker in ipairs({ "FOURTHEND", "FOURTHSTART" }) do
    local rows = queuedWith(marker)
    assert(#rows == 1 and rows[1].groupOnly == true and table.concat(rows[1].path, ",") == "Orc Capturer,Local Tester",
        marker .. " in a group of both factions: " .. (rows[1] and table.concat(rows[1].path, ",") or "not said"))
    assert(saidToGroup(marker) == 1, marker .. " did not leave for the group: " .. saidToGroup(marker))
end
-- One name: the ordinary forward, and one copy for the group (not two).
reset()
hear("Orc Capturer,Hand Three", "C", "barrens_crossroads:x:Horde:NEAREND", "Hand Three", "WHISPER")
advance(6)
assert(saidToGroup("NEAREND") == 1, "copies of one capture for the group: " .. saidToGroup("NEAREND"))
-- A mate said it meanwhile: we do not.
reset()
net.BridgeChannelHold = { 3, 3 }
hear("Orc Capturer,Hand One,Hand Two,Hand Three", "C", "barrens_crossroads:x:Horde:SAIDEND", "Hand Three", "WHISPER")
net:Receive("eu|x-" .. serial .. "|" .. time() .. "|*|Orc Capturer,Mate One|C|barrens_crossroads:x:Horde:SAIDEND", "Mate One", "PARTY")
advance(8)
assert(saidToGroup("SAIDEND") == 0, "a capture a mate had said was said again")
net.BridgeChannelHold = { 0, 0 }
-- A group of our side only: as before, four names stop.
reset()
mixed = false; s:OnGroupChanged(); advance(6)
assert(s:GroupHoldsEnemy() == false, "a group of one side")
hear("Orc Capturer,Hand One,Hand Two,Hand Three", "C", "barrens_crossroads:x:Horde:OWNGROUP", "Hand Three", "WHISPER")
advance(6)
assert(saidToGroup("OWNGROUP") == 0, "four names said again in a group of our side only")
mixed = true; s:OnGroupChanged(); advance(6)
print("Mixed raid: a capture of ours is said once to a group of both factions, whatever hands it took")

-- (B) Theirs, heard from a mate of theirs: two names. From a mate of ours, or a capture of ours: as it is.
reset()
hear("Alda Capturer,Hand One,Hand Two,Foe One", "C", "elwynn_goldshire:x:Alliance:THEIREND", "Foe One", "PARTY")
hear("Alda Capturer,Hand One,Foe One", "ZS", start("elwynn_goldshire", "A", "THEIRSTART"), "Foe One", "PARTY")
hear("Alda Capturer,Hand One,Mate One", "C", "elwynn_goldshire:x:Alliance:BYOURS", "Mate One", "PARTY")
hear("Orc Capturer,Foe One", "C", "barrens_crossroads:x:Horde:OURSBACK", "Foe One", "PARTY")
advance(6)
local function path(marker) local rows = queuedWith(marker); return rows[1] and table.concat(rows[1].path, ",") or "none" end
assert(path("THEIREND") == "Alda Capturer,Local Tester", "their capture, four names: " .. path("THEIREND"))
assert(path("THEIRSTART") == "Alda Capturer,Local Tester", "their start, three names: " .. path("THEIRSTART"))
assert(path("BYOURS") == "Alda Capturer,Hand One,Mate One,Local Tester", "said by a mate of ours: " .. path("BYOURS"))
assert(path("OURSBACK") == "Orc Capturer,Foe One,Local Tester", "a capture of ours, said by one of theirs: " .. path("OURSBACK"))
assert(saidToGroup("THEIREND") == 0 and saidToGroup("THEIRSTART") == 0, "what the group said was said to it again")
print("Mixed raid: a capture of theirs heard in the group starts again under its author's name and ours")

-- (C) Addressed: the map kinds by the group, the ladder not; a mate of ours by whisper as ever.
reset()
assert(net:Send("SR", "ASKFOE", "Foe One") and net:Send("SR", "ASKMATE", "Mate One"))
net:Send("LK", "LADDERFOE", "Foe One")
advance(6)
assert(saidToGroup("ASKFOE") == 1 and sentWith("ASKFOE", "WHISPER") == 0, "a map asked of a mate of the other faction goes by the group")
assert(saidToGroup("ASKMATE") == 0 and sentWith("ASKMATE", "WHISPER") == 1, "a map asked of a mate of ours goes by whisper")
assert(saidToGroup("LADDERFOE") == 0, "the ladder was sent through the group")
-- One of us asks: a request of ours heard in the group within the minute is enough.
local asked = {}
function s:SendSyncRequest(opts) asked[#asked + 1] = opts.betaTarget; return true end
assert(net:AskEnemyMate("Foe One") and not net:AskEnemyMate("Foe Two"), "two requests waiting at once")
advance(14)
assert(#asked == 1 and asked[1] == "Foe One", "asked: " .. table.concat(asked, ","))
clock = clock + 100
assert(net:AskEnemyMate("Foe One"))
hear("Mate One", "SR", "x", "Mate One", "PARTY") -- (addressed to everybody: not such a request)
net:Receive("eu|x-ask|" .. time() .. "|Foe Two|Mate One|SR|x", "Mate One", "PARTY")
advance(14)
assert(#asked == 1, "asked although a mate of ours had just asked")
clock = clock + 100
assert(net:AskEnemyMate("Foe One"))
mixed = false; s:OnGroupChanged()
advance(14)
assert(#asked == 1, "asked somebody who is no longer such a mate")
mixed = true; s:OnGroupChanged(); advance(6)
-- One of theirs asking everybody: the registers he says are heard, no map is built for him.
do
    local read, built, targeted = 0, 0, false
    local real = { Overlord.Campaign, s.IsOutdatedMapPeer, Overlord.IsCaptureSyncPending, net.IsDispatching, net.IsTargetedDispatch }
    Overlord.Campaign = { Hear = function(_, _, _, enemy) if enemy then read = read + 1 end return "same" end, ReadAsked = function(text) return text end }
    s.IsOutdatedMapPeer = function() return false end
    Overlord.IsCaptureSyncPending = function() built = built + 1; return false end
    net.IsDispatching = function() return true end
    net.IsTargetedDispatch = function() return targeted end
    OverlordDB = OverlordDB or {}
    local ask = "A:3.0.0:000000000:000000000::T"
    s:OnSyncRequest("Foe One", ask, "BETA")
    assert(read == 2 and built == 0, "a mate of theirs asking everybody: " .. read .. " read, " .. built .. " answered")
    s:OnSyncRequest("Mate One", ask, "BETA")
    assert(read == 2 and built > 0, "fixture: a mate of ours is answered as ever")
    Overlord.Campaign, s.IsOutdatedMapPeer, Overlord.IsCaptureSyncPending, net.IsDispatching, net.IsTargetedDispatch = unpack(real, 1, 5)
end
-- His map counts as one of the other faction, and what it teaches is told to our side.
assert(s:GetMapPeerFaction("Foe One") == "Alliance" and s:GetMapPeerFaction("Mate One") == "Horde" and s:GetBetaPeerFaction("Foe One") == nil,
    "whose map it is")
s._lastEnemyFullZaAt, s._lastOwnFullZaAt = nil, nil
s:NoteFullMapReceived("Foe One")
assert(s._lastEnemyFullZaAt == clock and s._lastOwnFullZaAt == nil, "a map of theirs counted as one of ours")
net.IsTargetedDispatch = function() return true end
s.IsUnauthenticatedRelayOrigin = function() return false end
assert(s:MapNewsSource("Foe One") == true and s:MapNewsSource("Mate One") == nil, "whose map is told to our side")
-- Such a group is a link between the factions.
clock = clock + 5000
s._enemyFinalAt = nil
assert(not net:NoLinkToOtherFaction(), "a group of both factions is no link")
mixed = false; s:OnGroupChanged(); advance(6)
assert(net:NoLinkToOtherFaction(), "fixture: something else links us")
print("Mixed raid: a map asked of a mate of the other faction goes by the group, once for all of us")
