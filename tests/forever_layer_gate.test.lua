-- Reaching the layer of a capture (LayerGate.lua, CallAnswer.lua): real LayerGate, SideBoards,
-- GroupFinder and CallAnswer, several clients of both factions on one bus. A client "sees" the
-- players the test puts in its sight, as the game shows only those of the same layer.
local now, timers, bus, log, clients, seq
local function reset() now, timers, bus, log, clients, seq = 1000, {}, {}, {}, {}, 0 end

local function canonical(name)
    local first, last = tostring(name or ""):match("^(%a[%a']*) (%a[%a']*)")
    return first and (first .. " " .. last) or nil
end
local function after(delay, fn)
    seq = seq + 1
    timers[#timers + 1] = { at = now + delay, fn = fn, id = seq }
end
local function deliver()
    local guard = 0
    while bus[1] do
        guard = guard + 1
        assert(guard < 5000, "message storm")
        local m = table.remove(bus, 1)
        for _, c in ipairs(clients) do
            if m.kind then
                -- The relay: LW goes to the sender's own faction only (SyncRelay ownFactionOnly).
                if c ~= m.from and c.faction == m.from.faction and not c.old then
                    c.Gate:OnReceive(m.kind, m.text, m.from.name, "BETA")
                end
            elseif c.name == canonical(m.target) and not c.mute then
                for _, f in ipairs(c.frames) do
                    if f.events.CHAT_MSG_ADDON and f.handler then f.handler(f, "CHAT_MSG_ADDON", m.prefix, m.text, "WHISPER", m.from.name) end
                end
            end
        end
    end
end
local function advance(seconds)
    local target = now + seconds
    deliver()
    while true do
        local best
        for i, t in ipairs(timers) do
            if t.at <= target and (not best or t.at < timers[best].at or (t.at == timers[best].at and t.id < timers[best].id)) then best = i end
        end
        if not best then break end
        local t = table.remove(timers, best)
        now = math.max(now, t.at)
        t.fn()
        deliver()
    end
    now = target
end

local site = { siteKey = "menethil", center = { 10, 60 } }
local zone = { id = "stromgarde", name = "Stromgarde", center = { 20, 60 } }
local front = { id = "arathi", mapName = "Arathi Highlands" }

local function newClient(name, faction)
    local c = { name = name, faction = faction or "Alliance", frames = {}, printed = {}, invites = {}, spots = {}, guild = {},
        group = { size = 0, raid = false, leader = false, members = {}, units = {} }, zone = {}, marks = {} }
    local env = setmetatable({}, { __index = _G })
    env._G, env.GetLocale = env, function() return "enUS" end
    env.GetTime = function() return now end
    env.GetServerTime = function() return 1700000000 + math.floor(now) end
    env.time = env.GetServerTime
    env.strsplit = function(sep, value, limit)
        local out, start = {}, 1
        while not limit or #out < limit - 1 do
            local at = value:find(sep, start, true)
            if not at then break end
            out[#out + 1] = value:sub(start, at - 1); start = at + #sep
        end
        out[#out + 1] = value:sub(start)
        return unpack(out)
    end
    env.IsInInstance = function() return c.inInstance or false end
    env.IsInGroup = function() return c.group.size > 0 end
    env.IsInRaid = function() return c.group.size > 0 and c.group.raid end
    env.GetNumGroupMembers = function() return c.group.size end
    env.UnitExists = function(unit) return c.group.units[unit] ~= nil end
    env.UnitIsGroupLeader = function(unit)
        if unit == "player" then return c.group.size > 0 and c.group.leader end
        return c.group.units[unit] == c.group.leaderName
    end
    env.UnitIsGroupAssistant = function() return false end
    env.securecall = function(fn, ...) return fn(...) end
    env.canaccessvalue = function() return true end
    env.C_Timer = { After = after, NewTimer = function() return { Cancel = function() end } end,
        NewTicker = function() return { Cancel = function() end } end }
    env.C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
    env.C_PartyInfo = { InviteUnit = function(target) c.invites[#c.invites + 1] = target end, ConvertToRaid = function() c.group.raid = true end,
        LeaveParty = function() c.left = (c.left or 0) + 1 c.group = { size = 0, members = {}, units = {} } end }
    env.CreateFrame = function()
        local f = { events = {} }
        function f:RegisterEvent(e) self.events[e] = true end
        function f:UnregisterEvent(e) self.events[e] = nil end
        function f:UnregisterAllEvents() self.events = {} end
        function f:SetScript(_, fn) self.handler = fn end
        c.frames[#c.frames + 1] = f
        return f
    end
    env.EventRegistry = { RegisterCallback = function(_, event, fn) if event == "SetItemRef" then c.click = fn end end }
    env.OverlordDB, env.OverlordCharDB = {}, {}
    local function sendWhisper(_, text, chatType, target, prefix)
        local m = { from = c, text = text, chatType = chatType, target = target, prefix = prefix }
        log[#log + 1] = m
        bus[#bus + 1] = m
        return true
    end
    env.Overlord = {
        PlayerFaction = c.faction, InstanceSuspended = false, L = {}, InActiveFront = true,
        GetCurrentLeaderboardSavedVarsPool = function() return "pvp" end,
        PrintNotification = function(_, text) c.printed[#c.printed + 1] = text end,
        SafeGetUnitName = function(_, unit) return c.group.units[unit] end,
        Zones = { GetZone = function(_, id) return id == "stromgarde" and c.zone or nil end },
        Fronts = { Order = {}, Registry = {}, activeFrontId = "arathi",
            IsKnownZoneId = function(_, id) return id == "stromgarde" end,
            GetZone = function(_, id) if id == "stromgarde" then return zone, front end end },
        Outpost = { GetSite = function(_, k) if k == "menethil" then return site end end,
            GetDisplayName = function() return "Menethil Keep" end,
            GetState = function() return { status = "in_progress" } end },
        Leaderboard = { IsLocalGuildRosterMember = function(_, n) return c.guild[canonical(n)] or false end },
        MapMarkers = { SetUserWaypointAt = function() return true end,
            SetUserWaypointForFrontZone = function(_, z) c.spots[#c.spots + 1] = z.id return true end,
            SetUserWaypointForOutpostSite = function(_, s) c.spots[#c.spots + 1] = s.siteKey return true end },
        Shard = { IsOurLayer = function(_, id) return id == c.mark end, ValidMark = function(_, id) return tonumber(id) end,
            MarkForSiteLine = function() return c.mark end, DisplayCode = function(_, id) return "OL" .. id % 1000 end,
            SeesNow = function(_, n) return c.sees == n or nil end,
            MeetBySight = function(_, n, mark, at) c.bySight = { n, mark, at } end },
        GuildKillAlert = { GetLocalMapRef = function() return c.here end },
        FrontActivity = { FightKey = function(_, ref) return ref == "stromgarde" and "arathi" or ref end,
            FightLabel = function(_, key) return ({ arathi = "Arathi Highlands", ["#1453"] = "Stormwind" })[key] end },
        Relay = { Send = function() end, Broadcast = function(_, kind, payload)
            if c.busy then return 0 end
            local m = { from = c, kind = kind, text = payload }
            log[#log + 1] = m
            bus[#bus + 1] = m
            return 1
        end },
        Sync = {
            GetPlayerFullName = function() return c.name end,
            CanonicalForeverName = function(_, n) return canonical(n) end,
            IsSenderLocalPlayer = function(_, n) return canonical(n) == c.name end,
            IsValidWhisperTarget = function(_, n) return canonical(n) ~= nil end,
            _RememberRecentAddonWhisper = function() end,
            IsDeniedKillContributor = function() return false end,
            IsLargeEvent = function() return false end,
            CaptureMarkFor = function(_, _, _, n) return c.marks[n] end,
            SenderIsInOurGroup = function(_, n) return c.group.members[canonical(n) or ""] == true end,
            IsGroupMember = function(_, n)
                for member in pairs(c.group.members) do if member:lower() == (canonical(n) or ""):lower() then return true end end
                return false
            end,
            SendAddonChecked = sendWhisper,
        },
    }
    c.env, c.O = env, env.Overlord
    for _, file in ipairs({ "SideLocales.lua", "SideBoards.lua", "LayerGate.lua", "GroupFinder.lua", "CallAnswer.lua" }) do
        local chunk = assert(loadfile(file))
        setfenv(chunk, env)
        chunk()
    end
    c.CA, c.Gate = c.O.CallAnswer, c.O.LayerGate
    clients[#clients + 1] = c
    return c
end

local function last(c) return c.printed[#c.printed] or "" end
local function said(c, text) for _, line in ipairs(c.printed) do if line:find(text, 1, true) then return true end end return false end
local function linkOf(text, action) return text:match("|Haddon:Overlord:call:" .. action .. ":%d+") end
local function click(c, link) c.click(nil, (assert(link, "no link"):gsub("^|H", "")), "", "LeftButton") end
local function count(kind, from)
    local n = 0
    for _, m in ipairs(log) do if m.kind == kind and (not from or m.from == from) then n = n + 1 end end
    return n
end
local function whispers(c, pattern)
    local n = 0
    for _, m in ipairs(log) do if m.from == c and m.prefix == "OverlordCA" and m.text:find(pattern) then n = n + 1 end end
    return n
end
-- Every client of the pool reads the capture's line; `foe` captures.
local PLACE, KEEP = "z.stromgarde", "o.menethil"
local function line(place, faction, name, final)
    for _, c in ipairs(clients) do c.Gate:NoteCapture(place, faction, name, final) end
end
local function group(leader, member)
    for _, c in ipairs({ leader, member }) do
        c.group = { size = 2, raid = false, leader = c == leader, leaderName = leader.name, members = {}, units = {} }
        local other = c == leader and member or leader
        c.group.units.party1, c.group.members[other.name] = other.name, true
    end
end
local function gameEvent(c, event)
    for _, f in ipairs(c.frames) do if f.events[event] and f.handler then f.handler(f, event) end end
end

-- 1. An ally captures a front point: "Join" asks him, he clicks, the game's invitation leaves.
reset()
local rob, bob, cat = newClient("Robert Stone"), newClient("Bob Rider"), newClient("Cat Rider")
rob.zone = { id = "stromgarde", holdAuthorityLocal = true, isHolding = true, owner = "Alliance" }
line(PLACE, "Alliance", "Robert Stone")
click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Robert Stone", false), "j")); advance(1)
assert(whispers(bob, "^J:z:stromgarde$") == 1 and bob.spots[1] == "stromgarde", "the ally who captures was not asked")
assert(rob.invites[1] == "Bob Rider" and last(rob):find("Bob Rider", 1, true) and last(rob):find("Stromgarde", 1, true),
    "a stranger was not invited by himself, or the line does not say why he comes: " .. last(rob))
-- (A guild mate: at once. Somebody who does not capture there: nothing.)
rob.guild["Cat Rider"] = true
click(cat, linkOf(cat.CA:PlaceLink(PLACE, "Robert Stone", false), "j")); advance(1)
assert(rob.invites[2] == "Cat Rider" and not said(rob, "Cat Rider"), "a guild mate waited for a click")
bob.CA:Whisper("Cat Rider", "J:z:stromgarde"); advance(1)
assert(#cat.printed <= 1 and #cat.invites == 0, "a player who captures nothing was asked for a place")

-- 2. An enemy captures. Wes sees him: one witness line, to his faction only; Bob's click asks Wes.
reset()
local wes, gor, ork
wes, bob, cat = newClient("Wes Watcher"), newClient("Bob Rider"), newClient("Cat Rider")
gor, ork = newClient("Gor Mash", "Horde"), newClient("Ork Two", "Horde")
line(PLACE, "Horde", "Gor Mash")
advance(20)
assert(#log == 0, "a capture nobody sees was told by somebody")
wes.Gate:Meet("Gor Mash"); wes.Gate:Meet("Ork Two"); advance(10)
assert(count("LW") == 1 and count("LW", wes) == 1, "the witness said it " .. count("LW") .. " times")
assert(log[1].text == "1:pvp:" .. log[1].text:match("^1:pvp:(%d+)") .. ":A:Wes Watcher:z.stromgarde:Gor Mash", "wire: " .. log[1].text)
assert(not ork.Gate.witnesses[PLACE], "the enemy faction learnt who can be joined")
click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")); advance(1)
assert(whispers(bob, "^J:w:z%.stromgarde:Gor Mash$") == 1, "the witness was not asked")
assert(said(bob, "Wes Watcher"), "Bob does not know whom he asked")
assert(wes.invites[1] == "Bob Rider" and last(wes):find("Bob Rider", 1, true), "the witness did not invite by himself")
-- In the group: the game announces the move, then makes it; each is told once, and Bob leaves.
group(wes, bob)
gameEvent(bob, "GROUP_JOINED")
local before = #bob.printed
gameEvent(bob, "SHARD_TRANSFER_IMMINENT"); gameEvent(bob, "SHARD_TRANSFER_IMMINENT")
gameEvent(bob, "SHARD_TRANSFER"); gameEvent(bob, "SHARD_TRANSFER")
assert(not bob.left, "the group was left at the very moment of the move")
advance(5)
assert(#bob.printed == before + 2 and said(bob, "Wes Watcher"), "the move was told " .. (#bob.printed - before) .. " times")
assert(bob.left == 1, "the group was not left once moved")
advance(60)
assert(bob.left == 1, "left twice")
-- (A player who asked for nothing reads nothing of the game's moves.)
before = #cat.printed
for _, e in ipairs({ "GROUP_JOINED", "SHARD_TRANSFER_IMMINENT", "SHARD_TRANSFER" }) do gameEvent(cat, e) end
assert(#cat.printed == before, "a move we did not ask for was commented")

-- 3. Nobody is known yet: the request waits, and leaves with the first witness.
reset()
wes, bob, gor = newClient("Wes Watcher"), newClient("Bob Rider"), newClient("Gor Mash", "Horde")
line(PLACE, "Horde", "Gor Mash")
local link = linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")
click(bob, link); advance(20)
assert(whispers(bob, "^J") == 0 and #bob.printed == 1, "asked somebody for no reason")
line(PLACE, "Horde", "Gor Mash")
wes.Gate:Meet("Gor Mash"); advance(10)
assert(whispers(bob, "^J:w:") == 1, "the waiting request did not leave with the first witness")
-- Nobody ever: said once, after two minutes and a half.
reset()
bob, gor = newClient("Bob Rider"), newClient("Gor Mash", "Horde")
line(PLACE, "Horde", "Gor Mash")
click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")); advance(155)
assert(#bob.printed == 2 and #log == 0, "nobody sees him: " .. #bob.printed .. " lines, " .. #log .. " messages")

-- 4. A witness who does not answer: the next one is asked, each once per click's round; one tried
-- two minutes ago may be asked again.
reset()
wes, bob, cat = newClient("Wes Watcher"), newClient("Bob Rider"), newClient("Cat Rider")
wes.mute, cat.mute = true, true
bob.Gate:HearWitness(PLACE, "Gor Mash", "Wes Watcher"); now = now + 1
bob.Gate:HearWitness(PLACE, "Gor Mash", "Cat Rider")
line(PLACE, "Horde", "Gor Mash")
link = linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")
click(bob, link); advance(1)
assert(log[1].target == "Cat Rider", "the latest witness first")
advance(40)
assert(#log == 2 and log[2].target == "Wes Watcher", "the second witness was not asked")
advance(40)
assert(#log == 2, "asked again at once")
advance(60)
bob.Gate:HearWitness(PLACE, "Gor Mash", "Cat Rider"); advance(1)
assert(#log == 3 and log[3].target == "Cat Rider", "a witness tried two minutes ago is never asked again")

-- 5. We see him ourselves: nothing is sent, we are told so. The game moved us: we may be wrong now.
reset()
bob, wes = newClient("Bob Rider"), newClient("Wes Watcher")
bob.busy = true
line(PLACE, "Horde", "Gor Mash")
bob.Gate:Meet("Gor Mash")
click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")); advance(1)
assert(#log == 0 and last(bob):find("Gor Mash", 1, true), "we were on his layer and asked somebody")
assert(bob.Gate:List()[1].ours == true, "the window offers Join towards our own layer")
bob.Gate:Moved()
assert(not bob.Gate:Sees("gor mash") and not bob.Gate:Hosts(PLACE, "Gor Mash") and not bob.Gate:List()[1].ours, "a sight of the old layer survives the move")

-- 6. Who may be a witness: with room, never while hidden behind a full group or as a mere member;
-- ten who see him make few lines; a busy queue tries again later.
reset()
local seers = {}
for i, first in ipairs({ "Abe", "Ben", "Cid", "Dov", "Eli", "Fay", "Gus", "Hal", "Ian", "Joe" }) do seers[i] = newClient(first .. " Seer") end
line(PLACE, "Horde", "Gor Mash")
for _, c in ipairs(seers) do c.Gate:Meet("Gor Mash") end
advance(12)
assert(count("LW") >= 1 and count("LW") <= 3, "ten witnesses made " .. count("LW") .. " lines")
for _ = 1, 20 do
    line(PLACE, "Horde", "Gor Mash")
    for _, c in ipairs(seers) do c.Gate:Meet("Gor Mash") end
    advance(5)
end
assert(count("LW") <= 5, "a capture of 100 s made " .. count("LW") .. " lines")
reset()
wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
wes.group = { size = 5, raid = false, leader = true, leaderName = "Wes Watcher", members = {}, units = {} }
line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(12)
assert(count("LW") == 0, "a full group offered itself")
group(bob, wes)
line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(12)
assert(count("LW", wes) == 0, "a member who cannot invite offered himself")
wes.group = { size = 0, members = {}, units = {} }
wes.busy = true
line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(12)
wes.busy = false
for _ = 1, 5 do line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(5) end
assert(count("LW", wes) == 1, "refused by a busy queue once, never said again")

-- 7. A keep: any member of the enemy raid in sight will do, whoever the lines name.
reset()
wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
line(KEEP, "Horde", "Gor Mash"); wes.Gate:Meet("Ork Two")
line(KEEP, "Horde", "Ork Two"); advance(12)
assert(count("LW") == 1 and bob.Gate:WitnessFor(KEEP, "Gor Mash"), "the keep has no witness")
click(bob, linkOf(bob.CA:PlaceLink(KEEP, "Gor Mash", true), "j")); advance(1)
assert(last(wes):find("Bob Rider", 1, true) and last(wes):find("Menethil Keep", 1, true), "the keep's witness was not asked: " .. last(wes))

-- 8. Forged or stale words: in somebody else's name, of another pool, too old, of the other faction,
-- a place unknown, a name that carries a link; a request to a client that sees nobody.
reset()
wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
local at = 1700000000 + now
for _, bad in ipairs({
    "1:pvp:" .. at .. ":A:Cat Rider:z.stromgarde:Gor Mash", "1:other:" .. at .. ":A:Wes Watcher:z.stromgarde:Gor Mash",
    "1:pvp:" .. (at - 70) .. ":A:Wes Watcher:z.stromgarde:Gor Mash", "1:pvp:" .. (at + 60) .. ":A:Wes Watcher:z.stromgarde:Gor Mash",
    "1:pvp:" .. at .. ":H:Wes Watcher:z.stromgarde:Gor Mash", "1:pvp:" .. at .. ":A:Wes Watcher:z.nowhere:Gor Mash",
    "1:pvp:" .. at .. ":A:Wes Watcher:z.stromgarde:|Hx|hEvil", "2:pvp:" .. at .. ":A:Wes Watcher:z.stromgarde:Gor Mash", "", ":::::::" }) do
    bob.Gate:OnReceive("LW", bad, "Wes Watcher", "BETA")
    assert(not bob.Gate.witnesses[PLACE], "believed: " .. bad)
end
bob.Gate:OnReceive("LW", "1:pvp:" .. at .. ":A:Wes Watcher:z.stromgarde:Gor Mash", "Wes Watcher", "GUILD")
assert(not bob.Gate.witnesses[PLACE], "believed from another lane")
wes.CA:Whisper("Bob Rider", "J:w:z.stromgarde:Gor Mash"); wes.CA:Whisper("Bob Rider", "J:z:stromgarde"); advance(1)
assert(#bob.printed == 0 and #bob.invites == 0, "a client that sees nobody was asked for a place")
-- (A crowd asks a witness: the four places, one line; without the option, three lines at most in ten minutes.)
line(PLACE, "Horde", "Gor Mash"); bob.Gate:Meet("Gor Mash")
for i = 1, 15 do
    bob.CA:OnMessage("J:w:z.stromgarde:Gor Mash", "WHISPER", "Early" .. string.char(96 + i) .. " Man"); advance(1)
end
assert(#bob.printed == 1 and #bob.invites == 4, "a crowd: " .. #bob.printed .. " lines, " .. #bob.invites .. " invited")
bob = newClient("Bob Rider"); bob.env.OverlordDB.config = { joinLayers = false }
bob.Gate:NoteCapture(PLACE, "Horde", "Gor Mash"); bob.Gate:Meet("Gor Mash")
for i = 1, 15 do
    bob.CA:OnMessage("J:w:z.stromgarde:Gor Mash", "WHISPER", "Crowd" .. string.char(96 + i) .. " Man"); advance(1)
end
assert(#bob.printed == 0 and #bob.invites == 0 and count("LW", bob) == 0, "the option is off: " .. #bob.printed .. " lines")
bob.guild["Mate Man"] = true
bob.CA:OnMessage("J:w:z.stromgarde:Gor Mash", "WHISPER", "Mate Man"); advance(1)
assert(#bob.printed == 1 and #bob.invites == 0 and last(bob):find("Haddon:Overlord:call:i", 1, true), "a guild mate, the option off")
-- (In a group of his own: three lines at most in ten minutes.)
bob = newClient("Bob Rider")
bob.group = { size = 2, leader = true, leaderName = "Bob Rider", members = {}, units = { party1 = "Old Friend" } }
bob.Gate:NoteCapture(PLACE, "Horde", "Gor Mash"); bob.Gate:Meet("Gor Mash")
for i = 1, 15 do
    bob.CA:OnMessage("J:w:z.stromgarde:Gor Mash", "WHISPER", "Crowd" .. string.char(96 + i) .. " Man"); advance(1)
end
assert(#bob.printed == 3 and #bob.invites == 0, "a crowd wrote " .. #bob.printed .. " lines")

-- 9. The list: over when its lines stop, a taken point three minutes, never ourselves; the front we
-- stand on first; an instance empties everything and listens to nothing.
reset()
bob = newClient("Bob Rider")
bob.Gate:NoteCapture(PLACE, "Horde", "Gor Mash"); bob.Gate:NoteCapture(KEEP, "Alliance", "Cat Rider")
bob.marks["Gor Mash"] = 482137
local list = bob.Gate:List()
assert(#list == 2 and list[1].place == PLACE and list[1].near and list[1].mark == 482137 and list[1].enemy and not list[2].enemy
    and list[1].label == "Stromgarde (Arathi Highlands)", "the list of the window")
-- (2.12.1: a keep our side has taken: nobody can be asked for it any more.)
do
    local getState = bob.O.Outpost.GetState
    bob.O.Outpost.GetState = function() return { status = "held", ownerFaction = "Alliance" } end
    assert(#bob.Gate:List() == 1 and bob.Gate:List()[1].place == PLACE, "a keep already ours is still offered")
    bob.O.Outpost.GetState = getState
    assert(#bob.Gate:List() == 2)
end
bob.Gate:NoteCapture(KEEP, "Alliance", "Bob Rider", true)
assert(#bob.Gate:List() == 1, "our own capture is listed")
advance(95)
assert(#bob.Gate:List() == 0, "a capture whose lines stopped is still listed")
bob.Gate:NoteCapture(PLACE, "Horde", "Gor Mash", true); advance(170)
assert(#bob.Gate:List() == 1, "a point just taken left the list")
advance(20)
assert(#bob.Gate:List() == 0, "a point taken long ago is still listed")
bob.Gate:NoteCapture(PLACE, "Horde", "Gor Mash"); bob.Gate:Meet("Gor Mash")
bob.inInstance = true
bob.Gate:OnInstanceSuspend(); advance(20)
assert(count("LW") == 0 and not next(bob.Gate.rows) and not next(bob.Gate.met) and not bob.Gate.frame.events.GROUP_JOINED
    and not bob.Gate:NoteCapture(PLACE, "Horde", "Gor Mash"), "it goes on in an instance")
bob.inInstance = false
bob.Gate:OnInstanceResume()
assert(bob.Gate.frame.events.SHARD_TRANSFER, "the events did not come back")
advance(400)
assert(#timers == 0, "a timer runs with nothing kept")

-- 10. A crowd of enemies in sight: the memory stays bounded and the capturer is never the one forgotten.
reset()
bob = newClient("Bob Rider")
bob.Gate:NoteCapture(PLACE, "Horde", "Gor Mash"); bob.Gate:Meet("Gor Mash")
for i = 1, 1000 do
    now = now + 0.05
    bob.Gate:Meet("Foe" .. string.char(97 + i % 26) .. string.char(97 + math.floor(i / 26) % 26) .. string.char(97 + math.floor(i / 676)) .. " Man")
end
assert(bob.Gate.metCount <= bob.Gate.MET_MAX and bob.Gate:Sees("gor mash"), "kept " .. bob.Gate.metCount)

-- 11. Wiring.
local function read(path) local f = assert(io.open(path, "rb")); local t = f:read("*a"); f:close(); return t end
local relay, sync = read("SyncRelay.lua"), read("Sync.lua")
assert(relay:find('p.kind == "FC" or p.kind == "LW"', 1, true) and relay:find("AL = true, LW = true, SQ", 1, true), "LW is not last, or reaches the enemy")
assert(sync:find("LayerGate", 1, true) and not read("SyncGuild.lua"):find("LW =", 1, true), "LW is not read, or takes the guild lane")
assert(not read("LayerGate.lua"):find("ShardTransferConfirm", 1, true) and not read("CallAnswer.lua"):find("ShardTransferConfirm", 1, true),
    "the game's move is the player's own click")
-- 12. Thirty players ask a full witness at once: each told once, spaced; nobody twice.
reset()
wes = newClient("Wes Watcher")
wes.Gate:NoteCapture(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash")
wes.group = { size = 5, raid = false, leader = true, leaderName = "Wes Watcher", members = {}, units = {} }
local function asker(i) return "Ask" .. string.char(96 + i) .. " Rider" end
for i = 1, 10 do wes.CA:OnMessage("J:w:z.stromgarde:Gor Mash", "WHISPER", asker(i)) end
assert(#log <= 1, "a crowd was answered within the same instant: " .. #log)
advance(8)
assert(#log == 10, "told full: " .. #log)
now = now + 20
wes.CA:OnMessage("J:w:z.stromgarde:Gor Mash", "WHISPER", asker(1)); advance(2)
assert(whispers(wes, "^R:f$") == 10 and whispers(wes, "^R:n$") == 1, "the same player was told full twice, or left without an answer")

-- 13. Two clicks: the newest one counts. Wes is asked for Gor, who does not answer; meanwhile the
-- search for the keep's assailant keeps its place.
reset()
bob, wes = newClient("Bob Rider"), newClient("Wes Watcher")
wes.old = true
bob.Gate:HearWitness(PLACE, "Gor Mash", "Wes Watcher")
line(PLACE, "Horde", "Gor Mash"); line(KEEP, "Horde", "Ork Two")
click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")); advance(2)
click(bob, linkOf(bob.CA:PlaceLink(KEEP, "Ork Two", true), "j")); advance(40)
bob.Gate:HearWitness(KEEP, "Ork Two", "Cat Rider"); advance(1)
assert(log[#log].target == "Cat Rider", "an older request took the place of the newest search")
-- The same witness for two captures: one request serves both, and both are said.
reset()
bob, wes = newClient("Bob Rider"), newClient("Wes Watcher")
wes.mute = true
bob.Gate:HearWitness(PLACE, "Gor Mash", "Wes Watcher"); bob.Gate:HearWitness(KEEP, "Ork Two", "Wes Watcher")
line(PLACE, "Horde", "Gor Mash"); line(KEEP, "Horde", "Ork Two")
click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")); advance(2)
click(bob, linkOf(bob.CA:PlaceLink(KEEP, "Ork Two", true), "j")); advance(1)
assert(#log == 1 and bob.CA.ask.call.gate == KEEP and #bob.printed == 2, "one witness, two captures: " .. #log)

-- 14. The game refuses our whispers: one line, not one per witness, and nobody is crossed out.
reset()
bob = newClient("Bob Rider")
bob.CA.Whisper = function() return false end
for _, n in ipairs({ "Wes Watcher", "Cat Rider", "Dan Rider" }) do bob.Gate:HearWitness(PLACE, "Gor Mash", n) end
line(PLACE, "Horde", "Gor Mash")
local call = bob.CA:PlaceCall(PLACE, "Gor Mash", true)
bob.CA:Join(call)
assert(#bob.printed == 1 and next(call.asked) == nil, "refused whispers: " .. #bob.printed .. " lines")

-- 14b. 2.12.0: Join from Recent activity. Allies are kept for every place, battle or not; nothing is sent.
do
    local function ally(i) return "Al" .. string.char(97 + math.floor(i / 26)) .. string.char(97 + i % 26) .. " Rider" end
    local function kill(c, name, ref, fed) c.Gate:NoteKill(name, "Alliance", ref or "stromgarde", fed) end
    reset()
    bob, wes = newClient("Bob Rider"), newClient("Wes Watcher")
    bob.here, bob.O.InActiveFront = "#1453", false
    assert(bob.CA:FightState("arathi") == "none")
    bob.Gate:NoteKill("Foe Man", "Horde", "stromgarde")
    assert(not next(bob.Gate.fighters), "an enemy is kept as somebody to ask")
    kill(bob, "Wes Watcher")
    local state, n = bob.CA:FightState("arathi")
    assert(state == "ready" and n == 1 and #log == 0 and not next(bob.Gate.fights), "an ally heard there: " .. tostring(state))
    -- (He fights there with ten kills and no big battle: he invites by himself, the guest leaves once moved.)
    wes.here = "arathi"
    kill(wes, "Wes Watcher")
    assert(bob.CA:JoinFight("arathi") == true); advance(1)
    assert(whispers(bob, "^J:b:arathi$") == 1 and wes.invites[1] == "Bob Rider", "nobody invited")
    local f = bob.Gate.follow.names["wes watcher"]
    assert(f.leave == true and f.place == "b.arathi", "the guest would stay, or watches the wrong place")
    assert(said(bob, bob.O.L.GATE_FIGHT_TRAVEL), "from afar, nothing says he must go there")
    -- (Asked: a second click sends nothing.)
    assert(bob.CA:FightState("arathi") == "asking")
    advance(2); assert(not bob.CA:JoinFight("arathi")); advance(1)
    assert(whispers(bob, "^J") == 1, "asked twice")
    -- (At the place: no such line.)
    reset()
    bob = newClient("Bob Rider"); bob.here = "arathi"
    kill(bob, "Wes Watcher"); bob.CA:JoinFight("arathi")
    assert(#bob.printed == 1 and not said(bob, bob.O.L.GATE_FIGHT_TRAVEL))
    -- Bounded: 20 names a place, 24 places, the oldest out; a known name is one row, its own table.
    reset()
    bob = newClient("Bob Rider")
    for i = 1, 30 do now = now + 1 kill(bob, ally(i)) end
    local list = bob.Gate.fighters.arathi
    assert(#list == bob.Gate.FIGHTERS_MAX and list[1].name == ally(30) and list[#list].name == ally(11), "names kept: " .. #list)
    local row = list[5]
    kill(bob, row.name)
    assert(list[1] == row and #list == bob.Gate.FIGHTERS_MAX and list[2].name == ally(30), "the same name twice")
    for i = 1, 40 do now = now + 1 kill(bob, ally(1), "#" .. (2000 + i)) end
    local places = 0
    for _ in pairs(bob.Gate.fighters) do places = places + 1 end
    assert(places == bob.Gate.FIGHTER_KEYS_MAX and not bob.Gate.fighters.arathi and bob.Gate.fighters["#2040"], "places kept: " .. places)
    advance(400)
    assert(not next(bob.Gate.fighters) and #timers == 0, "allies of long ago are kept, or a timer runs for nothing")
    -- 150 s without a word: nobody to ask any more.
    kill(bob, "Wes Watcher"); now = now + 149
    assert(bob.CA:FightState("arathi") == "ready"); now = now + 2
    assert(bob.CA:FightState("arathi") == "none")
    assert(select(2, bob.CA:FightState("arathi")) == 0, "a grey button says that allies are there, and nobody was asked")
    -- Layers: the only ally is on ours; then one of another layer is known; one without a mark is not asked.
    reset()
    bob = newClient("Bob Rider"); bob.mark = 482137
    local shard = bob.O.Shard
    shard.saidMarks, shard.knownShardSaidAt = {}, {}
    local function says(name, mark) shard.saidMarks[name], shard.knownShardSaidAt[name] = mark, now end
    kill(bob, "Wes Watcher"); says("Wes Watcher", 482137)
    assert(bob.CA:FightState("arathi") == "ours" and not bob.CA:JoinFight("arathi") and #log == 0, "Join towards our own layer")
    kill(bob, "Cat Rider")
    assert(bob.CA:FightState("arathi") == "ours", "an ally whose layer nobody knows was offered instead of ours")
    kill(bob, "Dan Rider"); says("Dan Rider", 999)
    assert(bob.CA:FightState("arathi") == "ready" and bob.CA:JoinFight("arathi")); advance(1)
    assert(#log == 1 and log[1].target == "Dan Rider", "asked " .. tostring(log[1] and log[1].target))
    -- Everybody does not ask the same one: those heard live a moment ago share the clicks; one known by
    -- the ranking feed only is the last resort. Through the click itself.
    local first, SPREAD = {}, 200
    for _ = 1, SPREAD do
        reset()
        bob = newClient("Bob Rider")
        for i = 1, 8 do kill(bob, ally(i)) end
        kill(bob, "Fed Rider", nil, true)
        bob.CA:JoinFight("arathi")
        first[log[1].target] = (first[log[1].target] or 0) + 1
    end
    assert(not first["Fed Rider"], "an ally of the feed was asked before those who fight now")
    for i = 1, 8 do assert((first[ally(i)] or 0) >= 5, ally(i) .. " asked first " .. tostring(first[ally(i)]) .. " times in " .. SPREAD) end
    reset()
    bob = newClient("Bob Rider"); kill(bob, "Fed Rider", nil, true); bob.CA:JoinFight("arathi")
    assert(log[1].target == "Fed Rider", "the only ally known is not asked")
    -- (From afar all the names come from the ranking: shared too. One heard live keeps that.)
    first = {}
    for _ = 1, SPREAD do
        reset()
        bob = newClient("Bob Rider")
        for i = 1, 8 do kill(bob, ally(i), nil, true) end
        bob.CA:JoinFight("arathi")
        first[log[1].target] = (first[log[1].target] or 0) + 1
    end
    for i = 1, 8 do assert((first[ally(i)] or 0) >= 5, "from the ranking, " .. ally(i) .. " asked first " .. tostring(first[ally(i)])) end
    reset()
    bob = newClient("Bob Rider"); kill(bob, "Cat Rider"); now = now + 20; kill(bob, "Cat Rider", nil, true)
    assert(not bob.Gate.fighters.arathi[1].fed and bob.Gate.fighters.arathi[1].at == now - 20, "the ranking covered a kill just heard")
    assert(#bob.Gate:HeardIn("1", 5) == 0)
    kill(bob, "Dan Rider", "#1453"); kill(bob, "Eve Rider", "#1453", true)
    assert(table.concat(bob.Gate:HeardIn("1453", 5), ",") == "Dan Rider")
    -- A guild on a rampage: its member is asked, whoever else is on our own layer.
    reset()
    bob = newClient("Bob Rider"); bob.mark = 482137
    bob.O.Shard.saidMarks, bob.O.Shard.knownShardSaidAt = { ["Cat Rider"] = 482137 }, { ["Cat Rider"] = now }
    bob.O.Leaderboard.playerInfo = { ["Dan Rider"] = { guild = "Rampagers" }, ["Cat Rider"] = { guild = "Others" } }
    kill(bob, "Dan Rider"); kill(bob, "Cat Rider")
    local who, ours = bob.Gate:FighterFor("arathi", nil, "Rampagers")
    assert(who and who.name == "Dan Rider" and not ours, "a rampage cannot be joined")
    who, ours = bob.Gate:FighterFor("arathi")
    assert(who == nil and ours and ours.name == "Cat Rider")
    -- (Nobody of that guild was heard: an ally of our layer there says nothing of the guild's.)
    kill(bob, "Eve Rider")
    who, ours = bob.Gate:FighterFor("arathi", nil, "Nobody Heard")
    assert(who and who.name ~= "Cat Rider" and not ours, "a rampage loses its Join because of an ally of ours")
    -- In a group, whoever invited: the search is over, no second request leaves by itself.
    reset()
    bob, wes = newClient("Bob Rider"), newClient("Wes Watcher")
    kill(bob, "Wes Watcher"); bob.CA:JoinFight("arathi"); advance(30)
    assert(bob.CA.wish, "fixture: no search")
    group(wes, bob); gameEvent(bob, "GROUP_JOINED"); advance(1)
    assert(bob.CA.wish == nil and bob.CA.ask == nil, "the search outlives the group")
    bob.group = { size = 0, members = {}, units = {} }
    local asked = whispers(bob, "^J")
    kill(bob, "Dan Rider"); advance(3)
    assert(whispers(bob, "^J") == asked, "somebody else asked without a click")
    -- Moved by a Join: no button there until the game moves us again, or two or three minutes later.
    reset()
    bob, wes = newClient("Bob Rider"), newClient("Wes Watcher")
    bob.here = "arathi"; kill(bob, "Wes Watcher")
    group(wes, bob)
    local follow = { joined = now, moved = now, names = {}, host = { key = "wes watcher", name = "Wes Watcher", place = "b.arathi", leave = true } }
    bob.Gate.follow = follow; bob.Gate.Host = function() return follow.host end
    assert(bob.Gate:LeaveHost(follow, bob.O.L.GATE_DONE)); bob.Gate.follow = nil
    assert(bob.left == 1 and bob.CA:FightState("arathi") == "here", "on his layer, Join is offered again: " .. tostring(bob.CA:FightState("arathi")))
    bob.Gate:Moved()
    assert(bob.CA:FightState("arathi") == "ready")
    -- In a group: said, nobody asked. In an instance: nothing at all. Fighting there ourselves: no button.
    reset()
    bob, wes = newClient("Bob Rider"), newClient("Wes Watcher")
    kill(bob, "Cat Rider"); group(bob, wes)
    assert(bob.CA:FightState("arathi") == "grouped")
    bob.CA:JoinFight("arathi")
    assert(#log == 0 and last(bob):find(bob.O.L.GATE_LATER, 1, true))
    bob.inInstance = true
    assert(bob.CA:FightState("arathi") == nil and not bob.CA:JoinFight("arathi"))
    bob.O.InstanceSuspended = true
    bob.Gate.fighters = {}; kill(bob, "Dan Rider")
    assert(not next(bob.Gate.fighters), "kept in an instance")
    reset()
    bob = newClient("Bob Rider"); bob.here = "arathi"
    kill(bob, "Cat Rider"); kill(bob, "Bob Rider")
    now = now + 89; assert(bob.CA:FightState("arathi") == "here")
    now = now + 2; assert(bob.CA:FightState("arathi") == "ready", "one kill of ours a minute and a half ago still hides the button")
    -- Out of the fronts: the same. A key nobody could name: nothing.
    reset()
    bob = newClient("Bob Rider"); kill(bob, "Cat Rider", "#1453")
    assert(bob.CA:FightState("#1453") == "ready" and bob.CA:JoinFight("#1453")); advance(1)
    assert(whispers(bob, "^J:b:#1453$") == 1)
    kill(bob, "Cat Rider", "#999")
    now = now + 5
    assert(not bob.CA:JoinFight("#999"), "asked for a place without a name")
    -- Everybody known was asked and nobody came: grey for two minutes, then again.
    reset()
    bob = newClient("Bob Rider"); kill(bob, "Cat Rider"); bob.CA:JoinFight("arathi"); advance(30)
    assert(whispers(bob, "^J") == 1 and bob.CA:FightState("arathi") == "asking", "the search ended with the first silence")
    -- A search still on, and the ally heard is on our own layer: said once, the search over.
    bob.mark = 482137
    bob.O.Shard.saidMarks, bob.O.Shard.knownShardSaidAt = { ["Dan Rider"] = 482137 }, { ["Dan Rider"] = now }
    local lines = #bob.printed
    kill(bob, "Dan Rider"); kill(bob, "Dan Rider")
    assert(bob.CA.wish == nil and #bob.printed == lines + 1 and last(bob):find(bob.O.L.GATE_FIGHT_OURS, 1, true), "found on our own layer: " .. last(bob))
    assert(read("GuildKillAlert.lua"):find("NoteKill, gate, playerName, info.faction, zoneRef, true)", 1, true), "the kills of the feed are not heard")
end

-- 15. The capture failed: its line leaves the list soon after, and nobody offers himself for it.
reset()
bob = newClient("Bob Rider")
line(PLACE, "Horde", "Gor Mash")
bob.zone = { status = "in_progress", owner = "Horde" }
advance(40)
assert(#bob.Gate:List() == 1, "a capture between two lines left the list")
bob.zone = { status = "free", owner = "Alliance" }
assert(#bob.Gate:List() == 0 and not bob.Gate:EnemyRow(PLACE), "a failed capture is still offered")

-- 16. A member who cannot invite passes the request to his leader with the place; an assistant is a
-- witness only while he sees his leader.
reset()
local lea
lea, bob, cat = newClient("Lea Header"), newClient("Bob Rider"), newClient("Cat Rider")
group(lea, bob)
bob.Gate:NoteOwnCapture("stromgarde")
cat.CA:Whisper("Bob Rider", "J:z:stromgarde"); advance(1)
assert(last(lea):find("Cat Rider", 1, true) and last(lea):find("Stromgarde", 1, true), "the leader does not know for which capture: " .. tostring(last(lea)))
bob.group.raid, bob.group.units.raid1 = true, "Lea Header"
bob.env.UnitIsGroupAssistant = function() return true end
bob.env.UnitIsVisible = function() return false end
assert(not bob.Gate:CanHost(), "an assistant whose leader is elsewhere offers his layer")
bob.env.UnitIsVisible = function() return true end
assert(bob.Gate:CanHost(), "an assistant beside his leader cannot be a witness")

-- 17. When a stranger is not invited without a click: the option is off, a real group, our own
-- listing or request, a battleground queue. A party of players passing by takes the next one.
local function asks(setup)
    reset()
    wes = newClient("Wes Watcher")
    wes.Gate:NoteCapture(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash")
    if setup then setup(wes) end
    wes.CA:OnMessage("J:w:z.stromgarde:Gor Mash", "WHISPER", "Zed Stranger"); advance(1)
    return #wes.invites
end
assert(asks() == 1, "fixture: a lone witness does not invite")
assert(asks(function(c) c.env.OverlordDB.config = { joinLayers = false } end) == 0 and #wes.printed == 0, "the option is not read")
assert(asks(function(c) c.O.GroupFinder.apply = { status = "pending", key = "x" } end) == 0, "a stranger while he waits for a PvP group's answer")
assert(asks(function(c) c.CA:NoteOwnCall("g") end) == 0, "a stranger takes the place of those our horn calls")
assert(asks(function(c) c.guild["Zed Stranger"] = true c.group = { size = 2, leader = true, leaderName = c.name, members = {}, units = { party1 = "Old Friend" } } end) == 0
    and last(wes):find("Haddon:Overlord:call:i", 1, true), "a guild mate who only wants the layer was put into a real group")
assert(asks(function(c) c.group = { size = 2, leader = true, leaderName = c.name, members = {}, units = { party1 = "Old Friend" } } end) == 0
    and last(wes):find("Haddon:Overlord:call:i", 1, true), "a stranger was put into a real group")
assert(asks(function(c) c.O.GroupFinder.own = {} end) == 0, "a player with a listing of his own was given a stranger")
assert(asks(function(c) c.env.GetMaxBattlefieldID = function() return 1 end c.env.GetBattlefieldStatus = function() return "queued" end end) == 0,
    "a group was made in a battleground queue")
assert(asks(function(c)
    c.CA.guests["bob rider"] = now
    c.group = { size = 2, leader = true, leaderName = c.name, members = {}, units = { party1 = "Bob Rider" } }
end) == 1, "a party of players passing by does not take the next one")

-- 18. Leaving: at once known to be on that layer; never moved; never a group we did not ask for the
-- layer (a horn's, a friend's); taken back by the game right after: said.
local function joined(kind)
    reset()
    wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
    line(PLACE, "Horde", "Gor Mash")
    if kind == "horn" then
        bob.Gate:Follow("Wes Watcher", "wes watcher", false)
    else
        bob.Gate:HearWitness(PLACE, "Gor Mash", "Wes Watcher")
        click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")); advance(1)
    end
    if kind == "friend" then group(newClient("Old Friend"), bob) else group(wes, bob) end
end
joined()
for _, f in ipairs(bob.frames) do
    if f.events.PARTY_INVITE_REQUEST then f.handler(f, "PARTY_INVITE_REQUEST", "Wes Watcher", false, false, false, false, false) end
end
gameEvent(bob, "GROUP_JOINED"); advance(12)
assert(not bob.left, "left before the game could move us")
advance(10)
assert(bob.left == 1, "already on that layer, and still in his group")
joined(); gameEvent(bob, "GROUP_JOINED"); advance(280)
assert(not bob.left, "a wait of the game cost the place")
advance(30)
assert(bob.left == 1, "never moved: the place was not given back")
for _, kind in ipairs({ "horn", "friend" }) do
    joined(kind); gameEvent(bob, "GROUP_JOINED"); advance(1); gameEvent(bob, "SHARD_TRANSFER"); advance(400)
    assert(not bob.left, "left a group he had not joined for its layer: " .. kind)
end
joined(); gameEvent(bob, "GROUP_JOINED"); advance(1); gameEvent(bob, "SHARD_TRANSFER"); advance(5)
gameEvent(bob, "GROUP_LEFT"); before = #bob.printed
gameEvent(bob, "SHARD_TRANSFER")
assert(#bob.printed == before + 1, "taken back by the game, and not told")

-- 18b. A player there only for a layer earns no trust of a group mate; one invited by hand does.
reset()
wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(10)
click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")); advance(1)
group(wes, bob); gameEvent(bob, "GROUP_JOINED")
assert(wes.Gate:IsPasser("Bob Rider") and bob.Gate:IsPasser("Wes Watcher"), "a passer-by is trusted like a member we chose")
assert(not wes.Gate:IsPasser("Cat Rider") and not bob.Gate:IsPasser("Cat Rider"), "everybody is a passer-by")
wes.CA.offers = { [1] = { name = "Bob Rider", key = "bob rider", at = now } }
wes.CA:OnLink("i", "1")
assert(not wes.Gate:IsPasser("Bob Rider"), "invited by our own hand, and not trusted")

-- 18b2. (Audit of 2026-12-21) Whose group we are in decides, not what was clicked last.
local function invite(c, from, otherLayer)
    for _, f in ipairs(c.frames) do if f.events.PARTY_INVITE_REQUEST then f.handler(f, "PARTY_INVITE_REQUEST", from, false, false, false, false, otherLayer) end end
end
local function wanted()
    reset()
    wes, bob, cat = newClient("Wes Watcher"), newClient("Bob Rider"), newClient("Cat Rider")
    wes.mute = true      -- (He never saw that enemy here: he would say that he cannot.)
    line(PLACE, "Horde", "Gor Mash")
    bob.Gate:HearWitness(PLACE, "Gor Mash", "Wes Watcher")
    click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")); advance(1)
end
-- A guild mate's horn, and a capture's layer asked right after or before: his group is kept.
for _, first in ipairs({ true, false }) do
    if first then
        wanted(); bob.Gate:Follow("Cat Rider", "cat rider", false)
    else
        reset()
        wes, bob, cat = newClient("Wes Watcher"), newClient("Bob Rider"), newClient("Cat Rider")
        bob.Gate:Follow("Cat Rider", "cat rider", false); bob.Gate:Follow("Wes Watcher", "wes watcher", true, nil, PLACE)
    end
    group(cat, bob); invite(bob, "Cat Rider", true); gameEvent(bob, "GROUP_JOINED"); advance(2); gameEvent(bob, "SHARD_TRANSFER"); advance(1000)
    assert(not bob.left and not bob.Gate:IsPasser("Cat Rider"), "thrown out of a group he chose")
end
-- A friend's group, and the ally we asked joins it later: kept, and trusted.
wanted(); local fay = newClient("Fay Friend")
group(fay, bob); invite(bob, "Fay Friend", false); gameEvent(bob, "GROUP_JOINED"); advance(30)
bob.group.members["Wes Watcher"], bob.group.units.party2 = true, "Wes Watcher"
gameEvent(bob, "SHARD_TRANSFER"); advance(1000)
assert(not bob.left and not bob.Gate:IsPasser("Wes Watcher") and not bob.Gate.follow, "thrown out of a friend's group")
-- He signs up to that ally's PvP group meanwhile: a group he chose.
wanted(); bob.Gate:Unfollow("wes watcher"); group(wes, bob); gameEvent(bob, "GROUP_JOINED"); advance(1); gameEvent(bob, "SHARD_TRANSFER"); advance(1000)
assert(not bob.left, "thrown out of a group he signed up to")
-- The game moves him between the click and the group: the rest goes on as usual.
wanted(); gameEvent(bob, "SHARD_TRANSFER"); group(wes, bob); invite(bob, "Wes Watcher", true); gameEvent(bob, "GROUP_JOINED"); advance(1)
assert(bob.Gate:IsPasser("Wes Watcher"), "the host is trusted")
gameEvent(bob, "SHARD_TRANSFER"); advance(5)
assert(bob.left == 1, "a move before the group, and he never leaves")
-- A zone border on the way is no arrival; nor does "same layer" said far away count. Then he is there.
wanted(); bob.O.InActiveFront = false
group(wes, bob); invite(bob, "Wes Watcher", false); gameEvent(bob, "GROUP_JOINED"); advance(3); gameEvent(bob, "SHARD_TRANSFER"); advance(200)
assert(not bob.left, "a border crossed on the way was taken for the arrival")
bob.O.InActiveFront = true; gameEvent(bob, "SHARD_TRANSFER"); advance(5)
assert(bob.left == 1 and said(bob, "You are now on the right layer"), "arrived, and still in the group")
-- The move comes before the names of the new group: told once they are known.
wanted(); gameEvent(bob, "GROUP_JOINED"); bob.group.size = 2; gameEvent(bob, "SHARD_TRANSFER"); group(wes, bob); advance(6)
assert(bob.left == 1 and said(bob, "You are now on the right layer"), "an early move was lost")
-- The ally leaves first: those he had taken in do not stay together, nor trust each other.
wanted(); group(wes, bob); gameEvent(bob, "GROUP_JOINED"); advance(6)
bob.group.members, bob.group.units = { ["Cat Rider"] = true }, { party1 = "Cat Rider" }
assert(bob.Gate:IsPasser("Cat Rider") and not bob.Gate:IsPasser("Bob Rider"), "another guest is trusted like a member we chose")
advance(5)
assert(not bob.left, "one unreadable look at the group, and he leaves")
advance(5)
assert(bob.left == 1 and said(bob, "left the group. You leave it too"), "left with strangers once the ally is gone")
-- Moved at the border of the zone, before Overlord knows the front: that was the arrival.
wanted(); bob.O.InActiveFront = false; group(wes, bob); invite(bob, "Wes Watcher", true); gameEvent(bob, "GROUP_JOINED"); advance(62)
gameEvent(bob, "SHARD_TRANSFER"); advance(1); bob.O.InActiveFront = true; advance(6)
assert(bob.left == 1 and said(bob, "You are now on the right layer"), "moved at the border, and he waits for ever")
-- He invites that ally himself: his own group is never left.
wanted(); group(bob, wes); gameEvent(bob, "GROUP_JOINED"); advance(2); gameEvent(bob, "SHARD_TRANSFER"); advance(400)
assert(not bob.left, "thrown out of the group he leads")
-- Signed up to that ally's PvP group first, then Join on his capture.
wanted(); bob.Gate.follow = nil; bob.O.GroupFinder.apply = { key = "wes watcher", status = "pending" }
bob.Gate:Follow("Wes Watcher", "wes watcher", true, nil, PLACE); bob.O.GroupFinder.apply = nil
group(wes, bob); gameEvent(bob, "GROUP_JOINED"); advance(1); gameEvent(bob, "SHARD_TRANSFER"); advance(400)
assert(not bob.left, "thrown out of a group he had signed up to")
-- The horn of a friend whose leader is the ally asked for a layer: the horn's group is kept.
wanted(); bob.Gate:Follow("Cat Rider", "cat rider", false); group(wes, bob); bob.group.members["Cat Rider"], bob.group.units.party2 = true, "Cat Rider"
invite(bob, "Wes Watcher", true); gameEvent(bob, "GROUP_JOINED"); advance(1); gameEvent(bob, "SHARD_TRANSFER"); advance(400)
assert(not bob.left, "thrown out of the group of a horn he answered")
-- On his way to a layer himself, he takes nobody in. A guest who never came is forgotten.
wanted()
assert(not bob.CA:HelpsLayers(), "invites somebody while an invitation is on his own screen")
wes.CA:NoteGuest("bob rider", "Bob Rider", PLACE); advance(100); group(wes, bob); wes.CA:OnRoster()
assert(not wes.Gate:IsPasser("Bob Rider"), "a guest who never came is one an hour later")
-- A /reload in the middle, on both sides.
wanted(); group(wes, bob); gameEvent(bob, "GROUP_JOINED"); advance(6)
local db, held = bob.env.OverlordCharDB, bob.group
assert(db.layerVisit and db.layerVisit.name == "Wes Watcher", "the visit is not kept")
clients = { wes, cat }
bob = newClient("Bob Rider"); bob.env.OverlordCharDB, bob.group = db, held
gameEvent(bob, "PLAYER_ENTERING_WORLD"); advance(6)
assert(bob.Gate:IsPasser("Wes Watcher"), "a /reload made the ally a member we chose")
gameEvent(bob, "SHARD_TRANSFER"); advance(5)
assert(bob.left == 1, "a /reload, and he stays for good")
gameEvent(bob, "GROUP_LEFT")
assert(not db.layerVisit and not bob.Gate.follow, "the visit outlives the group")
wanted(); wes.Gate:Meet("Gor Mash"); wes.CA:OnMessage("J:w:z.stromgarde:Gor Mash", "WHISPER", "Bob Rider"); advance(1); group(wes, bob)
wes.CA:OnRoster(); db, held = wes.env.OverlordCharDB, wes.group
wes = newClient("Wes Watcher"); wes.env.OverlordCharDB, wes.group = db, held
gameEvent(wes, "PLAYER_ENTERING_WORLD"); advance(6)
assert(wes.Gate:IsPasser("Bob Rider"), "a /reload made the guest a member we chose")
-- He left: the next time he comes as a friend, and is trusted; nobody else is let in for it.
wes.group = { size = 0, members = {}, units = {} }; wes.CA:OnRoster(); group(wes, bob); wes.CA:OnRoster()
assert(not wes.Gate:IsPasser("Bob Rider") and not db.layerGuests and not wes.CA:HelpsLayers(), "a guest for ever")
-- Taken back by the game: the same ally may be asked at once.
wanted(); invite(bob, "Wes Watcher", true); group(wes, bob); gameEvent(bob, "GROUP_JOINED"); advance(1); gameEvent(bob, "SHARD_TRANSFER"); advance(5)
gameEvent(bob, "GROUP_LEFT"); gameEvent(bob, "SHARD_TRANSFER")
before = whispers(bob, "^J:w:")
click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")); advance(1)
assert(whispers(bob, "^J:w:") == before + 1, "click Join again, and nobody is asked")
-- An invitation from somebody else, declined: the search goes on. From the ally asked: it is over.
wanted(); invite(bob, "Fay Friend", true)
assert(bob.CA.ask, "a friend's invitation ended the search")
invite(bob, "Wes Watcher", true)
assert(not bob.CA.ask, "asked again after the answer")

-- 18b3. A silent witness: his silence is said, never "nobody sees him"; and one word per look, not two.
wanted(); wes.old = true; before = #bob.printed; advance(30)
assert(#bob.printed == before + 1 and last(bob):find("Wes Watcher", 1, true), "after a silence: " .. last(bob))
reset()
wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
wes.mark = 482137
wes.O.Shard.SeesNow = function(_, n) wes.Gate:Meet(n) return true end
line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(40)
assert(count("LW", wes) == 1, "a witness said it " .. count("LW", wes) .. " times")
-- Nothing would leave (no member-list whisper now): not counted as said.
reset()
wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
local may = false
wes.O.ChannelDirectory = { SightMayWhisper = function() return may end }
line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(12)
assert(count("LW") == 0, "said into the void")
may = true
for _ = 1, 5 do line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(5) end
assert(count("LW") == 1, "said into the void once, never again")
-- 2.12.1: our kill total is about to leave on the channel: the word waits for it, then goes.
reset()
wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
do
    local due = true
    wes.O.Sync.ChannelKillDue = function() return due end
    for _ = 1, 4 do line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(3) end
    assert(count("LW") == 0, "said when the channel would not take it")
    due = false
    for _ = 1, 4 do line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(3) end
    assert(count("LW") == 1, "never said after the kill total")
end
-- 2.12.1: whispers for one hand only: the word waits a little for three, then takes what there is.
reset()
wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
do
    local hands = 1
    wes.O.ChannelDirectory = { SightMayWhisper = function(_, wanted) return hands >= (wanted or 1) end }
    local function lines(n) for _ = 1, n do line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(3) end end
    lines(4)
    assert(count("LW") == 0, "said with one whisper to spare")
    hands = 3
    lines(4)
    assert(count("LW") == 1, "three whispers to spare, and nothing said")
    reset()
    wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
    wes.O.ChannelDirectory = { SightMayWhisper = function(_, wanted) return (wanted or 1) <= 1 end }
    lines(16)
    assert(count("LW") == 1, "never said when the bucket stays short: " .. count("LW"))
end

-- 18c. A battle: an ally who makes kills there says so with his mark, once for all; its chat line
-- shows that layer and "Join", which asks him.
reset()
wes, bob, cat = newClient("Wes Watcher"), newClient("Bob Rider"), newClient("Cat Rider")
ork = newClient("Ork Two", "Horde")
wes.here, wes.mark, cat.here = "arathi", 482137, "arathi"
for _, c in ipairs(clients) do c.Gate:NoteFight("arathi") end
advance(20)
assert(#log == 0, "somebody without a kill there spoke")
wes.Gate:NoteKill("Wes Watcher", "Alliance", "stromgarde"); cat.Gate:NoteKill("Cat Rider", "Alliance", "stromgarde"); advance(45)
assert(count("LW") >= 1 and count("LW") <= 2, "said " .. count("LW") .. " times")
reset()
wes, bob, ork = newClient("Wes Watcher"), newClient("Bob Rider"), newClient("Ork Two", "Horde")
wes.here, wes.mark = "arathi", 482137
for _, c in ipairs(clients) do c.Gate:NoteFight("arathi") end
wes.Gate:NoteKill("Wes Watcher", "Alliance", "stromgarde"); advance(41)
assert(log[1].text:match("^1:pvp:%d+:A:Wes Watcher:b%.arathi:482137$"), "wire of a battle: " .. tostring(log[1].text))
assert(not ork.Gate.witnesses["b.arathi"], "the enemy learnt who fights there")
local function fightLine(c, guild)
    local text
    c.Gate:TellFight("arathi", "BATTLE", function(l) text = l end, guild)
    return text, function() return text end
end
local text = fightLine(bob)
assert(text and text:find("OL137", 1, true) and linkOf(text, "j"), "the battle's line: " .. tostring(text))
assert(fightLine(wes) == "BATTLE", "one who fights there is offered to join himself")
click(bob, linkOf(text, "j")); advance(1)
assert(whispers(bob, "^J:b:arathi$") == 1 and wes.invites[1] == "Bob Rider", "the ally who fights there did not invite")
assert(said(bob, "Arathi Highlands") and bob.Gate.follow.names["wes watcher"].leave and bob.Gate.follow.names["wes watcher"].place == "b.arathi", "the request")
-- (Our own layer already: said, no "Join".)
bob.mark = 482137
text = fightLine(bob)
assert(not linkOf(text, "j") and text:find(bob.O.L.GATE_FIGHT_OURS, 1, true), "Join towards our own layer: " .. text)
-- He left the place: he is no host any more.
wes.here, wes.O.InActiveFront = "#1453", false
assert(not wes.Gate:Hosts("b.arathi"), "a host who left the battle")

-- 18d. Nobody known: the line waits ten seconds for one, then goes without a number; the allies whose
-- kills there we heard of are asked, eight seconds each, six at most, and one line says who.
reset()
bob = newClient("Bob Rider")
local _, later = fightLine(bob)
assert(later() == nil, "the line did not wait")
for i = 1, 9 do bob.Gate:NoteKill("Killer" .. string.char(96 + i) .. " Man", "Alliance", "stromgarde") end
bob.Gate:NoteKill("Foe Man", "Horde", "stromgarde")
advance(10)
text = later()
assert(text:find("^BATTLE") and not text:find("#", 1, true) and linkOf(text, "j"), "without anybody: " .. tostring(text))
before = #bob.printed
click(bob, linkOf(text, "j")); advance(80)
assert(whispers(bob, "^J:b:arathi$") == bob.CA.TRIES_MAX, "asked " .. whispers(bob, "^J:b:") .. " allies")
assert(#bob.printed == before + 2, "lines of one click: " .. (#bob.printed - before))
for _, m in ipairs(log) do assert(m.target ~= "Foe Man", "an enemy was asked") end
-- In the group, still far away: the place is not given back after five minutes, but after fifteen.
reset()
wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
wes.here, wes.mark, bob.here, bob.O.InActiveFront = "arathi", 482137, "#1453", false
for _, c in ipairs(clients) do c.Gate:NoteFight("arathi") end
wes.Gate:NoteKill("Wes Watcher", "Alliance", "stromgarde"); advance(41)
click(bob, linkOf(fightLine(bob), "j")); advance(1)
group(wes, bob); gameEvent(bob, "GROUP_JOINED"); advance(600)
assert(not bob.left, "left while on his way")
advance(310)
assert(bob.left == 1, "a place kept for ever")
-- An allied guild's rampage: one of its members first.
bob.Gate.witnesses["b.arathi"] = { { key = "a b", name = "A B", at = now }, { key = "c d", name = "C D", at = now } }
bob.O.Leaderboard.playerInfo = { ["C D"] = { guild = "Reds" } }
assert(bob.Gate:FighterFor("arathi", nil, "Reds").name == "C D" and bob.Gate:FighterFor("arathi").name == "A B", "the guild's own member first")
bob.Gate.witnesses["b.arathi"], bob.Gate.fighters.arathi = nil, { { key = "a b", name = "A B", at = now }, { key = "c d", name = "C D", at = now } }
assert(bob.Gate:FighterFor("arathi", nil, "Reds").name == "C D" and bob.Gate:FighterFor("arathi").name == "A B", "the guild's own killer first")
-- Two steps of one battle: in order, whoever is heard between them. A fault never costs the line.
do
    local lines = {}
    local function say(l) lines[#lines + 1] = l end
    bob.Gate.witnesses, bob.O.InActiveFront, bob.here = {}, false, "#1453"
    bob.Gate:TellFight("arathi", "ONE", say); advance(5)
    bob.Gate:HearWitness("b.arathi", nil, "Wes Watcher", now, 482137)
    bob.Gate:TellFight("arathi", "TWO", say); advance(15)
    assert(#lines == 2 and lines[1]:find("^ONE") and lines[2]:find("^TWO"), "out of order: " .. table.concat(lines, " / "))
    local note = bob.Gate.NoteFight
    bob.Gate.NoteFight = function() error("x") end
    bob.Gate:TellFight("arathi", "THREE", say)
    bob.Gate.NoteFight = note
    assert(#lines == 3, "a fault cost the line")
    -- (Chinese: its own marks.)
    bob.O.L.GATE_FIGHT_AT = "\230\156\137 #%s\227\128\130"
    bob.Gate:TellFight("arathi", "\230\156\137", say); bob.Gate:TellFight("arathi", "\230\156\137\239\188\129", say)
    assert(lines[4]:find("^\230\156\137\227\128\130 ") and lines[5]:find("^\230\156\137\239\188\129 "), "the marks between two sentences: " .. lines[5])
end
assert(not bob.Gate:Split("b.#01453") and bob.Gate:Split("b.#1453") == "b", "two spellings of one map")
-- A place nobody knows: the line as it was. An instance forgets the battles.
text = nil
bob.Gate:TellFight("#9", "BATTLE", function(l) text = l end)
assert(text == "BATTLE", "a place without a name")
bob.Gate:OnInstanceSuspend()
assert(not next(bob.Gate.fights) and not next(bob.Gate.fighters), "battles kept in an instance")
bob.inInstance = true
bob.Gate:NoteFight("arathi")
assert(not next(bob.Gate.fights), "a battle noted in an instance")

-- 18e. A witness whose screen shows the enemy at that moment adds his mark: whoever sees the same
-- enemy may take it (Shard:MeetBySight).
reset()
wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
wes.mark, wes.sees = 482137, "Gor Mash"
line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(12)
assert(log[1].text:find(":z%.stromgarde:Gor Mash:482137$") and #log[1].text < 120, "wire: " .. log[1].text)
assert(bob.bySight and bob.bySight[1] == "Gor Mash" and bob.bySight[2] == 482137 and bob.Gate:WitnessFor(PLACE, "Gor Mash"), "the mark was lost")

-- 19. The texts of the move, in seven languages, each with the marks it needs.
do
    local f = assert(io.open("SideLocales.lua", "rb")); local text = f:read("*a"); f:close()
    for key, marks in pairs({ GATE_DONE = 1, GATE_SAME = 1, GATE_STUCK = 1, GATE_HOST_LEFT = 1, GATE_BACK = 0, GATE_GUEST = 2, GATE_MOVED = 1, GATE_ALERT = 1, GATE_ALERT_COMBAT = 1, GATE_REFRESH = 1,
        GATE_FIGHT_ASKED = 2, GATE_FIGHT_SEARCH = 1, GATE_FIGHT_NOBODY = 1, GATE_FIGHT_AT = 1, GATE_FIGHT_OURS = 0 }) do
        local seen = 0
        for value in text:gmatch("\n%s*" .. key .. ' = "([^\n]+)",') do
            seen = seen + 1
            assert(select(2, value:gsub("%%s", "")) == marks, key .. ": " .. value)
        end
        assert(seen == 7, key .. " in " .. seen .. " languages")
    end
end


-- 19. The ally asked is an ordinary member of a raid: his leader has the request, the asker knows it.
local function raidOf(leader, member)
    for _, c in ipairs({ leader, member }) do
        c.group = { size = 12, raid = true, leader = c == leader, leaderName = leader.name,
            members = { [leader.name] = true, [member.name] = true }, units = { raid1 = leader.name, raid2 = member.name } }
        c.group.members[c.name] = nil
    end
end
local lead, memb, ask
local function battle(near, map)
    reset()
    lead, memb, ask = newClient("Lea Header"), newClient("Wes Watcher"), newClient("Bob Rider")
    local here = map or "arathi"
    ask.here, ask.O.InActiveFront = "#1453", false
    for _, c in ipairs({ lead, memb }) do c.here = here if map then c.O.InActiveFront = false end end
    for _, c in ipairs(clients) do c.Gate:NoteFight(here) end
    memb.Gate:NoteKill(memb.name, "Alliance", map or "stromgarde")
    raidOf(lead, memb)
    memb.env.UnitIsVisible = function() return near == "seen" end
    memb.env.UnitIsConnected = function() return near ~= "offline" end
    memb.env.C_Map = { GetBestMapForUnit = function(unit) return (unit == "player" or near ~= "away") and 1457 or 1411 end }
    ask.Gate.fighters, ask.Gate.witnesses = {}, {}
    ask.Gate:NoteKill(memb.name, "Alliance", map or "stromgarde")
    click(ask, linkOf(ask.CA:FightLink(here), "j")); advance(1)
end
for _, near in ipairs({ "seen", "samemap" }) do
    for _, map in ipairs({ false, "#1457" }) do
        battle(near, map or nil)
        assert(whispers(memb, "^F:Bob Rider:b%.") == 1, "the leader was not told (" .. near .. ")")
        assert(said(lead, "Bob Rider") and linkOf(last(lead), "i"), "the leader has no Invite link")
        assert(whispers(memb, "^R:l:Lea Header$") == 1 and said(ask, "Lea Header"), "the asker does not know who has his request")
        assert(#memb.invites == 0 and #lead.invites == 0, "somebody was invited without the leader's click")
    end
end
-- The leader has the time to click: no other ally is asked meanwhile, and his click invites.
ask.Gate:NoteKill("Zoe Fighter", "Alliance", "#1457")
advance(20)
assert(whispers(ask, "^J:b:") == 1, "another ally was asked while the leader decides")
click(lead, linkOf(last(lead), "i")); advance(1)
assert(lead.invites[1] == "Bob Rider", "the leader's click did not invite")
-- His invitation is one we asked for: the group is left once moved.
assert(ask.Gate:NoteInvite("Lea Header", true) == true, "the leader's invitation is a stranger's")
assert(ask.Gate.follow.names["lea header"].leave, "the leader's raid would be kept")
-- Nobody clicks: the next ally is asked after ANSWER_SEC; a second member of the same raid does not
-- start the wait, nor the line, again.
battle("seen")
ask.Gate:NoteKill("Zoe Fighter", "Alliance", "stromgarde")
advance(26)
assert(whispers(ask, "^J:b:") == 2, "the next ally was not asked")
local lines = #ask.printed
ask.CA:OnMessage("R:l:Lea Header", "WHISPER", "Zoe Fighter")
assert(#ask.printed == lines, "the same leader was named twice")
-- Only the ally asked is believed, and once.
battle("seen")
lines = #ask.printed
ask.CA.ask.leader = nil
ask.CA:OnMessage("R:l:Mal Liar", "WHISPER", "Zed Stranger")
assert(#ask.printed == lines and not ask.CA.ask.leader, "a stranger named a leader")
ask.CA.ask.leader = "lea header"
ask.CA:OnMessage("R:l:Mal Liar", "WHISPER", "Wes Watcher")
ask.CA:OnMessage("R:l", "WHISPER", "Wes Watcher")
assert(#ask.printed == lines and not ask.Gate.follow.names["mal liar"], "somebody else's word was taken")
-- His leader is elsewhere or offline: nothing leaves, his raid would not lead here.
for _, near in ipairs({ "away", "offline" }) do
    battle(near)
    assert(whispers(memb, "^F:") == 0 and whispers(memb, "^R:l") == 0 and #lead.printed == 0, "a leader " .. near .. " was told")
    assert(whispers(memb, "^R:n$") == 1, "his leader is " .. near .. ", and the asker waits for nothing")
end
-- The option off, or no place left: his leader is not disturbed; a full raid is said.
battle("seen"); raidOf(lead, memb)
memb.env.OverlordDB.config = { joinLayers = false }
memb.CA:OnMessage("J:b:arathi", "WHISPER", "Zed Stranger"); advance(1)
assert(whispers(memb, "^F:Zed") == 0, "the option is not read by a member")
memb.env.OverlordDB.config, memb.group.size = nil, 40
memb.CA:OnMessage("J:b:arathi", "WHISPER", "Yan Stranger"); advance(1)
assert(whispers(memb, "^F:Yan") == 0 and whispers(memb, "^R:f$") == 1, "a full raid")
-- A witness (an enemy captures) who is an ordinary member: the same way.
reset()
lead, memb, ask = newClient("Lea Header"), newClient("Wes Watcher"), newClient("Bob Rider")
memb.Gate:NoteCapture(PLACE, "Horde", "Gor Mash"); memb.Gate:Meet("Gor Mash")
raidOf(lead, memb)
memb.env.UnitIsVisible = function() return true end
memb.CA:OnMessage("J:w:z.stromgarde:Gor Mash", "WHISPER", "Zed Stranger"); advance(1)
assert(whispers(memb, "^F:Zed Stranger:z%.stromgarde$") == 1 and said(lead, "Zed Stranger"), "a witness in a raid kept the request for himself")


-- 20. The audit of 2.10.1. Nobody clicks: the line names the one who has the request.
battle("seen")
advance(26)
assert(last(ask):find("Lea Header has not answered", 1, true), "the wrong player has not answered: " .. last(ask))
-- A leader who answers late, his line still there: the group is left once moved all the same.
battle("seen")
advance(200)
assert(ask.Gate:NoteInvite("Lea Header", true) == true, "a late invitation is a stranger's")
ask.group = { size = 13, raid = true, leader = false, leaderName = "Lea Header",
    members = { ["Lea Header"] = true, ["Wes Watcher"] = true }, units = {} }
ask.Gate:OnEvent("GROUP_JOINED")
assert(ask.Gate.follow and ask.Gate.follow.joined and ask.Gate:Host(ask.Gate.follow).leave, "a late invitation keeps us in the raid")
-- 2.12.1: the same for the ally asked himself, who clicked "Invite" two minutes later.
reset()
ask = newClient("Bob Rider")
ask.Gate:Follow("Lea Header", "lea header", true, nil, PLACE)
advance(150)
assert(ask.Gate:NoteInvite("Lea Header", true) == true and not ask.Gate:MayAccept(), "a late invitation is accepted for us")
ask.group = { size = 2, raid = false, leader = false, leaderName = "Lea Header", members = { ["Lea Header"] = true }, units = {} }
ask.Gate:OnEvent("GROUP_JOINED")
assert(ask.Gate.follow and ask.Gate.follow.joined and ask.Gate:Host(ask.Gate.follow).leave, "a late click keeps us in his group")
-- A leader named to us counts only with the ally who named him in the group.
battle("seen")
ask.Gate:NoteInvite("Lea Header", true)
ask.group = { size = 13, raid = true, leader = false, leaderName = "Lea Header", members = { ["Lea Header"] = true }, units = {} }
ask.Gate:OnEvent("GROUP_JOINED")
assert(not ask.Gate:Host(ask.Gate.follow) and not ask.Gate:IsPasser("Lea Header"), "a name given by somebody else makes us leave a group")
-- We sign up to the leader's PvP group: a group we chose, whoever of it was asked before.
battle("seen")
ask.Gate:Unfollow("lea header")
ask.group = { size = 13, raid = true, leader = false, leaderName = "Lea Header",
    members = { ["Lea Header"] = true, ["Wes Watcher"] = true }, units = {} }
ask.Gate:NoteInvite("Lea Header", true)
ask.Gate:OnEvent("GROUP_JOINED")
assert(ask.Gate:Host(ask.Gate.follow).leave == false, "a PvP group we signed up to would be left")
-- A second click minutes later: the member still tells who has it; the same line is not shown twice.
battle("seen")
local shown = #lead.printed
advance(150)
ask.CA.wish, ask.CA.ask = nil, nil
for _, c in ipairs(clients) do c.Gate:NoteFight("arathi") end
memb.Gate:NoteKill(memb.name, "Alliance", "stromgarde")
ask.Gate:NoteKill(memb.name, "Alliance", "stromgarde")
local before = #ask.printed
click(ask, linkOf(ask.CA:FightLink("arathi"), "j")); advance(1)
assert(whispers(memb, "^F:") == 2 and whispers(memb, "^R:l:Lea Header$") == 2 and #lead.printed == shown, "a second click: asked twice or silent")
assert(#ask.printed > before and last(ask):find("Lea Header", 1, true), "a second click says nothing")
-- The leader invited him already: the next request, for another place, is a new line.
click(lead, linkOf(last(lead), "i"))
local lines2 = #lead.printed
lead.CA:OnMessage("F:Bob Rider:b.arathi", "WHISPER", "Wes Watcher")
assert(#lead.printed == lines2 + 1, "a player invited once is never shown again")
lead.CA:OnMessage("F:Bob Rider:b.arathi", "WHISPER", "Wes Watcher")
assert(#lead.printed == lines2 + 1, "the same request shown twice")
-- A front point (nobody else to ask): the same name when nobody clicks.
battle("seen")
ask.CA.wish, ask.CA.ask, ask.CA.askedAt = nil, nil, {}
local point = { kind = "z", name = "Wes Watcher", gate = "z.stromgarde", place = { zoneId = "stromgarde" }, at = clock }
ask.CA:Ask(point, "Wes Watcher", "J:z:stromgarde")
ask.CA:OnMessage("R:l:Lea Header", "WHISPER", "Wes Watcher")
advance(26)
assert(last(ask):find("Lea Header has not answered", 1, true), "a front point names the wrong player: " .. last(ask))
-- A member passes on no more requests for a layer than his leader shows.
battle("seen")
for i, who in ipairs({ "Cat Rider", "Dan Rider", "Eve Rider", "Fay Rider" }) do memb.CA:OnMessage("J:b:arathi", "WHISPER", who) end
advance(1)
assert(whispers(memb, "^F:") == 3 and whispers(memb, "^R:l:") == 3, "passed on: " .. whispers(memb, "^F:"))
-- A leader without Overlord: an assistant who runs it, else the leader, and nothing is promised.
for _, helper in ipairs({ true, false }) do
    battle("seen")
    memb.O.Shard.RunsOverlord = function(_, name) return helper and name == "Ana Helper" end
    memb.group.units.raid3 = "Ana Helper"
    memb.env.UnitIsGroupAssistant = function(unit) return unit == "raid3" end
    memb.CA:OnMessage("J:b:arathi", "WHISPER", "Cat Rider"); advance(1)
    assert(whispers(memb, "^F:Cat Rider") == 1, "not passed on")
    assert(whispers(memb, "^R:l:Ana Helper$") == (helper and 1 or 0), "assistant")
    assert(whispers(memb, "^R:l:Lea Header$") == 1, "a leader who cannot see it is promised")
end
-- Nobody known in that battle at the click: the first member of a raid heard killing there is asked.
battle("seen")
reset()
ask = newClient("Bob Rider")
ask.here, ask.O.InActiveFront = "#1453", false
ask.Gate:NoteFight("arathi")
click(ask, linkOf(ask.CA:FightLink("arathi"), "j")); advance(5)
assert(whispers(ask, "^J:b:") == 0 and ask.CA.wish, "fixture: somebody was known")
ask.Gate:NoteKill("Zoe Fighter", "Alliance", "stromgarde")
assert(whispers(ask, "^J:b:arathi$") == 1, "a fighter heard after the click is not asked")

-- 21. The second reading. Invited, moved, gone: the next click brings a new line to the leader.
battle("seen")
click(lead, linkOf(last(lead), "i"))
shown = #lead.printed
advance(30)
memb.CA:OnMessage("J:b:arathi", "WHISPER", "Bob Rider"); advance(1)
assert(#lead.printed == shown + 1 and linkOf(last(lead), "i"), "asked again: the leader sees nothing")
memb.CA:OnMessage("J:b:arathi", "WHISPER", "Bob Rider"); advance(12)
memb.CA:OnMessage("J:b:arathi", "WHISPER", "Bob Rider"); advance(1)
assert(whispers(memb, "^F:Bob Rider") == 2, "a request at every click reaches the leader")
-- The game refuses the whisper while kills are heard: one line, the search goes on.
reset()
ask = newClient("Bob Rider")
ask.here, ask.O.InActiveFront = "#1453", false
ask.Gate:NoteFight("arathi")
click(ask, linkOf(ask.CA:FightLink("arathi"), "j")); advance(5)
local whisper = ask.CA.Whisper
ask.CA.Whisper = function() return false end
before = #ask.printed
for i = 1, 12 do ask.Gate:NoteKill("Zoe Fighter", "Alliance", "stromgarde") advance(6) end
assert(#ask.printed == before + 1 and ask.CA.wish, "a refused whisper: " .. (#ask.printed - before) .. " lines")
ask.CA.Whisper = whisper
ask.Gate:NoteKill("Zoe Fighter", "Alliance", "stromgarde")
assert(whispers(ask, "^J:b:arathi$") == 1, "the search is burnt by refused whispers")
-- Passed on, then another ally is asked two minutes later: the first leader's late click still counts.
battle("seen")
advance(130)
ask.CA.ask, ask.CA.wish = nil, nil
ask.Gate:Follow("Zoe Fighter", "zoe fighter", true, nil, "b.arathi")
assert(ask.Gate:NoteInvite("Lea Header", true) == true, "the first leader is forgotten")
-- Signed up to Dan's PvP group first, then Join asks Bob's friend in it: Dan's group is kept.
reset()
ask = newClient("Bob Rider")
ask.O.GroupFinder.apply = { status = "sent", key = "dan leader", name = "Dan Leader" }
ask.Gate:Follow("Wes Watcher", "wes watcher", true, nil, "b.arathi")
ask.group = { size = 5, raid = false, leader = false, leaderName = "Dan Leader",
    members = { ["Dan Leader"] = true, ["Wes Watcher"] = true }, units = {} }
ask.Gate:NoteInvite("Dan Leader", true)
ask.Gate:OnEvent("GROUP_JOINED")
assert(ask.Gate:Host(ask.Gate.follow).name == "Dan Leader" and not ask.Gate:Host(ask.Gate.follow).leave, "the PvP group signed up to first would be left")
-- A sign-up that came to nothing: a layer asked of the same player later is given back.
reset()
ask = newClient("Bob Rider")
ask.Gate:Follow("Wes Watcher", "wes watcher", true, nil, "b.arathi")
ask.Gate:Unfollow("wes watcher", "Wes Watcher")
assert(ask.Gate.follow.names["wes watcher"].leave == false and ask.Gate.follow.names["wes watcher"].name == "Wes Watcher")
ask.Gate:Follow("Wes Watcher", "wes watcher", true, nil, "b.arathi")
assert(ask.Gate.follow.names["wes watcher"].leave == true, "a dead sign-up keeps us in his group")

-- The PvP group declined us, then Join asks an assistant of the same raid: the group is given back.
reset()
ask = newClient("Bob Rider")
ask.O.GroupFinder.apply = { status = "sent", key = "dan leader", name = "Dan Leader" }
ask.Gate:Follow("Zoe Fighter", "zoe fighter", true, nil, "b.arathi")
ask.O.GroupFinder.apply.status = "declined"
ask.Gate:Follow("Wes Watcher", "wes watcher", true, nil, "b.arathi")
ask.group = { size = 12, raid = true, leader = false, leaderName = "Dan Leader",
    members = { ["Dan Leader"] = true, ["Wes Watcher"] = true }, units = {} }
ask.Gate:NoteInvite("Wes Watcher", true)
ask.Gate:OnEvent("GROUP_JOINED")
assert(ask.Gate:Host(ask.Gate.follow).leave, "a declined sign-up keeps us in the raid")
-- The leader changed meanwhile: the new one has the request at once.
battle("seen")
memb.O.Shard.RunsOverlord = function(_, name) return name == "Ana Helper" end
memb.group.units.raid3 = "Ana Helper"
memb.env.UnitIsGroupAssistant = function(unit) return unit == "raid3" end
advance(12)
memb.CA:OnMessage("J:b:arathi", "WHISPER", "Bob Rider"); advance(1)
assert(whispers(memb, "^F:Bob Rider") == 2 and whispers(memb, "^R:l:Ana Helper$") == 1, "the new one never got the request")

-- 21. A raid opened to the players who only want its layer: an option, off by default.
local function opened(near)
    battle(near or "seen")
    lead.CA.offers, lead.printed, lead.invites = {}, {}, {}
    lead.env.OverlordDB.config = { joinRaid = true }
    -- (The request of the battle itself is just behind.)
    lead.CA._heardAt = nil
    lead.env.UnitIsVisible = function() return near ~= "away" end
    lead.env.C_Map = { GetBestMapForUnit = function(unit) return (unit == "player" or near ~= "away") and 1457 or 1411 end }
end
local function passed(who, from) lead.CA:OnMessage("F:" .. who .. ":b.arathi", "WHISPER", from or "Wes Watcher"); advance(1) end
battle("seen")
assert(not lead.CA:HostsRaid() and not lead.CA:HelpsLayers(), "a raid is open without the option")
opened(); passed("Bob Rider")
assert(#lead.invites == 1 and lead.invites[1] == "Bob Rider" and not linkOf(last(lead), "i"), "passed on by a member: a click is still needed")
assert(lead.Gate:IsPasser("Bob Rider"), "a guest of the raid is trusted like a member we chose")
-- (Asked again at once: neither invited twice nor shown.)
before = #lead.printed
passed("Bob Rider")
assert(#lead.invites == 1 and #lead.printed == before, "the same request twice")
-- A member passes on three; the fourth is a line, and our click.
passed("Cat Rider"); passed("Dan Rider"); passed("Eve Rider")
assert(#lead.invites == 3 and said(lead, "Eve Rider") and linkOf(last(lead), "i"), "one member's word fills the raid: " .. #lead.invites)
-- A member on another map: he passes on the request of the layer he is on, which may not be ours.
opened("away"); lead.CA:OnMessage("F:Bob Rider:b.arathi", "WHISPER", "Wes Watcher"); advance(1)
assert(#lead.invites == 0 and linkOf(last(lead), "i"), "a member far away brings players in without a click")
-- An assistant whose leader is elsewhere: the group leads to the leader's layer. A line, his click.
opened(); lead.CA.LeaderNear = function() return false end
passed("Bob Rider")
lead.CA.LeaderNear = nil
assert(#lead.invites == 0 and linkOf(last(lead), "i"), "a raid led from elsewhere takes players in without a click")
-- A group of ours planned for later takes nobody yet: the raid stays open until its start.
opened(); lead.O.GroupFinder.own = { start = lead.env.GetServerTime() + 3600 }
assert(lead.CA:HostsRaid(), "a planned group closes the raid hours before")
lead.O.GroupFinder.own = nil
-- A guest the leader removes comes back once, then only by our click; the time over, as before.
opened()
for _ = 1, 4 do passed("Bob Rider"); advance(61) end
assert(#lead.invites == 2 and linkOf(last(lead), "i"), "a player removed comes back without end: " .. #lead.invites)
lead.Gate:NoteKill("Lea Header", "Alliance", "stromgarde")
lead.CA:OnMessage("J:b:arathi", "WHISPER", "Bob Rider"); advance(1)
assert(#lead.invites == 2, "and by asking us himself")
advance(lead.CA.CALL_SEC); lead.CA.passedBy = nil
passed("Bob Rider")
assert(#lead.invites == 3, "for ever at the door")
-- One member repeating a name does not spend what we read of the others.
opened()
passed("Bob Rider")
local tokens = lead.CA.stats.read
for _ = 1, 40 do lead.CA:OnMessage("F:Bob Rider:b.arathi", "WHISPER", "Wes Watcher") end
assert(lead.CA.stats.read <= tokens + 1 and lead.CA.stats.dropped == 0, "a repeated line empties the bucket")
-- A horn's answer passed on is not a player who leaves by himself: our click.
opened(); lead.CA:OnMessage("F:Bob Rider", "WHISPER", "Wes Watcher"); advance(1)
assert(#lead.invites == 0 and linkOf(last(lead), "i"), "a horn's answer came in without a click")
-- Not a member of the raid: nothing.
opened(); passed("Bob Rider", "Mal Liar")
assert(#lead.invites == 0 and #lead.printed == 0, "a stranger's word was taken")
-- Asked himself: the same. The option "Lend my layer" off closes the raid too.
opened(); lead.Gate:NoteKill("Lea Header", "Alliance", "stromgarde")
lead.CA:OnMessage("J:b:arathi", "WHISPER", "Zed Stranger"); advance(1)
assert(lead.invites[1] == "Zed Stranger" and lead.Gate:IsPasser("Zed Stranger"), "asked himself, he does not invite")
for why, change in pairs({
    lend = function() lead.env.OverlordDB.config.joinLayers = false end,
    member = function() lead.group.leader = false end,
    party = function() lead.group.raid = false end,
    listed = function() lead.O.GroupFinder.own = {} end,
    instance = function() lead.inInstance = true end,
    queue = function()
        lead.env.GetMaxBattlefieldID = function() return 1 end
        lead.env.GetBattlefieldStatus = function() return "queued" end
    end,
}) do
    opened(); assert(lead.CA:HostsRaid(), "fixture: not open")
    change(); assert(not lead.CA:HostsRaid(), "still open: " .. why)
end
-- Ten at a time; those who left make room again. Never past forty.
opened()
for i = 1, 10 do lead.CA.guests["guest " .. string.char(96 + i)] = now end
assert(not lead.CA:HostsRaid(), "more than ten at once")
passed("Bob Rider")
assert(#lead.invites == 0 and linkOf(last(lead), "i"), "past ten: neither invited nor shown")
advance(100)
assert(lead.CA:HostsRaid(), "guests who never came close the raid")
opened(); lead.group.size = 40; passed("Bob Rider")
assert(#lead.invites == 0, "a full raid invites")
-- Told once why somebody comes, not for each.
opened(); lead.CA._guestSaidAt = nil; passed("Bob Rider"); passed("Cat Rider")
assert(#lead.printed == 1 and said(lead, "Bob Rider"), "a line for each guest: " .. #lead.printed)

-- 22. The invitation asked for by "Join" is accepted for us; the game's window is closed once in the group.
local pop
local function screen(c)
    pop = { shown = true, accepted = 0, hidden = 0, early = 0 }
    c.env.StaticPopup_Visible = function(which) return which == "PARTY_INVITE" and pop.shown or nil end
    c.env.StaticPopup_Hide = function() pop.hidden, pop.shown = pop.hidden + 1, false if c.group.size == 0 then pop.early = pop.early + 1 end end
    c.env.AcceptGroup = function() pop.accepted = pop.accepted + 1 end
end
wanted(); screen(bob); invite(bob, "Wes Watcher", true)
assert(pop.accepted == 0, "accepted before the window is there")
advance(1)
assert(pop.accepted == 1 and pop.hidden == 0, "not accepted, or the window closed too early: that declines")
advance(3); assert(pop.hidden == 0, "closed before the group")
group(wes, bob); gameEvent(bob, "GROUP_JOINED"); advance(1)
assert(pop.accepted == 1 and pop.hidden == 1 and pop.early == 0, "the window stays on screen")
gameEvent(bob, "SHARD_TRANSFER"); advance(5)
assert(bob.left == 1, "accepted for him, and he stays")
-- Another window of the game beside it: ours is closed once that one is gone, never before.
wanted(); screen(bob)
local others = 1
bob.env.StaticPopup_ForEachShownDialog = function(fn) for _ = 1, others + (pop.shown and 1 or 0) do fn({}) end end
invite(bob, "Wes Watcher", true); advance(1)
group(wes, bob); gameEvent(bob, "GROUP_JOINED"); advance(3)
assert(pop.accepted == 1 and pop.hidden == 0, "closed beside another window")
others = 0; advance(1)
assert(pop.hidden == 1, "never closed")
-- Accepted for us while the ally asked through him is with neither of us: his place is given back too.
wanted(); screen(bob)
bob.Gate.follow.names["fay friend"] = { key = "fay friend", name = "Fay Friend", at = now, via = "Wes Watcher", leave = true }
invite(bob, "Fay Friend", true); advance(1)
assert(pop.accepted == 1 and bob.Gate.follow.auto, "fixture: not accepted")
group(fay, bob); gameEvent(bob, "GROUP_JOINED"); advance(1)
local lent = bob.Gate:Host(bob.Gate.follow)
assert(lent and lent.name == "Fay Friend" and lent.leave, "in a stranger's group for good")
-- The game refuses: its window stays, for a click.
wanted(); screen(bob); invite(bob, "Wes Watcher", true); advance(60)
assert(pop.accepted == 1 and pop.hidden == 0 and pop.shown, "the window was taken away")
-- Never accepted: somebody else's, declined by hand at once, already grouped, a queue, an instance,
-- a PvP group signed up to, a click of long ago.
for why, change in pairs({
    stranger = function() return "Fay Friend" end,
    declined = function() after(0.1, function() pop.shown = false end) end,
    grouped = function() after(0.1, function() group(cat, bob) end) end,
    instance = function() after(0.1, function() bob.inInstance = true end) end,
    queue = function() bob.env.WillAcceptInviteRemoveQueues = function() return true end end,
    listed = function() bob.env.C_LFGList = { HasActiveEntryInfo = function() return true end } end,
    signed = function() bob.O.GroupFinder.apply = { key = "cat rider", status = "pending" } end,
    late = function() bob.Gate.follow.names["wes watcher"].at = now - 200 end,
    horn = function() advance(2) bob.Gate:Follow("Hal Horn", "hal horn", false) end,
}) do
    wanted(); screen(bob)
    local from = change() or "Wes Watcher"
    invite(bob, from, true); advance(2)
    assert(pop.accepted == 0, "accepted all the same: " .. why)
end
-- Accepted at the last moment: the group is still the one to leave once moved.
wanted(); screen(bob)
bob.Gate.follow.at, bob.Gate.follow.names["wes watcher"].at = now - 89, now - 89
invite(bob, "Wes Watcher", true); advance(1)
assert(pop.accepted == 1, "fixture: not accepted")
advance(3); group(wes, bob); gameEvent(bob, "GROUP_JOINED")
assert(bob.Gate.follow and bob.Gate.follow.joined, "in a stranger's group for good")
-- Somebody else's invitation right behind: only the one asked for counts, never the one on screen now.
wanted(); screen(bob); invite(bob, "Wes Watcher", true); invite(bob, "Fay Friend", true); advance(2)
assert(pop.accepted == 0, "the invitation of somebody else was accepted")

-- 23. The game's refresh message: a line on screen until the click, the move, or the end of it.
local function watched()
    wanted()
    local shown = { on = false }
    bob.env.UIParent = {}
    local make = bob.env.CreateFrame
    bob.env.CreateFrame = function(...)
        local f = make(...)
        local function no() end
        f.SetFrameStrata, f.SetPoint, f.SetSize = no, no, no
        f.EnableMouse = function(_, on) assert(on == false, "the line catches clicks") end
        f.CreateTexture = function() return { SetAllPoints = no, SetColorTexture = no } end
        f.CreateFontString = function() return { SetPoint = no, SetTextColor = no, SetText = function(_, t) shown.text = t end,
            GetStringWidth = function() return 100 end, GetStringHeight = function() return 14 end } end
        f.Show, f.Hide = function() shown.on = true end, function() shown.on = false end
        return f
    end
    bob.env.InCombatLockdown = function() return shown.fight or false end
    group(wes, bob); invite(bob, "Wes Watcher", true); gameEvent(bob, "GROUP_JOINED"); advance(1)
    return shown
end
local see = watched()
assert(not see.on, "shown before the game's message")
before = #bob.printed
gameEvent(bob, "SHARD_TRANSFER_IMMINENT")
assert(see.on and see.text:find("Wes Watcher", 1, true) and #bob.printed == before + 1, "nothing on screen")
gameEvent(bob, "SHARD_TRANSFER"); assert(not see.on, "still there after the move")
see = watched(); gameEvent(bob, "SHARD_TRANSFER_IMMINENT"); gameEvent(bob, "SHARD_TRANSFER_CANCELLED"); assert(not see.on, "still there, and the game gave up")
before = #bob.printed
gameEvent(bob, "SHARD_TRANSFER_IMMINENT"); assert(see.on and #bob.printed == before, "the second message: no line on screen, or the chat twice")
advance(bob.Gate.REMIND_SEC + 1); assert(not see.on, "on screen for ever")
-- In a fight the game refuses the click: the text says so, and the time counts from its end.
see = watched(); see.fight = true; gameEvent(bob, "SHARD_TRANSFER_IMMINENT"); local first = see.text
advance(100); assert(see.on and see.text == first, "gone during the fight")
see.fight = false; advance(2); assert(see.on and see.text ~= first, "the fight is over, and the text the same")
advance(bob.Gate.REMIND_SEC); assert(not see.on, "on screen for ever after a fight")
see = watched(); gameEvent(bob, "SHARD_TRANSFER_IMMINENT"); bob.group = { size = 0, members = {}, units = {} }; gameEvent(bob, "GROUP_LEFT")
assert(not see.on, "still there without the group")
see = watched(); gameEvent(bob, "SHARD_TRANSFER_IMMINENT"); bob.Gate:OnInstanceSuspend(); assert(not see.on, "in an instance")
-- The names of the group come after the game's message: said then. Not in a group of our own choice.
wanted(); bob.group.size = 2; invite(bob, "Wes Watcher", true); gameEvent(bob, "GROUP_JOINED"); before = #bob.printed
gameEvent(bob, "SHARD_TRANSFER_IMMINENT"); assert(#bob.printed == before, "said without a name")
group(wes, bob); advance(6); assert(said(bob, "refresh button"), "the names came, and nothing is said")
wanted(); bob.Gate.follow = nil; group(cat, bob); gameEvent(bob, "GROUP_JOINED"); before = #bob.printed
gameEvent(bob, "SHARD_TRANSFER_IMMINENT"); advance(6); assert(#bob.printed == before, "a group he chose is told what to click")

-- 20. 3.0.1: every request gets an answer. One who cannot take us says so, and the next ally is asked at once.
do
    local function two()
        reset()
        wes, bob, cat = newClient("Wes Watcher"), newClient("Bob Rider"), newClient("Cat Rider")
        line(PLACE, "Horde", "Gor Mash")
        cat.Gate:Meet("Gor Mash")
        bob.Gate:HearWitness(PLACE, "Gor Mash", "Cat Rider"); now = now + 1
        bob.Gate:HearWitness(PLACE, "Gor Mash", "Wes Watcher")
        return linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")
    end
    local link20 = two()
    click(bob, link20); advance(1)
    assert(whispers(wes, "^R:n$") == 1 and whispers(bob, "^J:w:") == 2 and cat.invites[1] == "Bob Rider",
        "no answer, or the next ally was not asked at once: " .. whispers(wes, "^R:n$") .. " " .. whispers(bob, "^J:w:") .. " " .. tostring(cat.invites[1]) .. " " .. last(bob))
    assert(wes.CA.stats.gone == 1 and bob.CA.stats.no == 1 and bob.CA.stats.asked == 2, "not counted")
    -- Nobody left: the reason and the wait, in one line.
    reset()
    wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
    line(PLACE, "Horde", "Gor Mash"); bob.Gate:HearWitness(PLACE, "Gor Mash", "Wes Watcher")
    click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")); advance(1)
    assert(last(bob):find(string.format(bob.O.L.GATE_CANNOT, "Wes Watcher"), 1, true) and last(bob):find(bob.O.L.GATE_STILL, 1, true) and bob.CA.wish,
        "a refusal is not told, or ends the search: " .. last(bob))
    -- Not online: the game's own word, heard from inside a chat filter. Nothing is sent there.
    link20 = two(); wes.mute = true
    click(bob, link20); advance(1)
    local sentBefore = #log
    bob.CA:NoteOffline("Wes Watcher"); bob.CA:NoteOffline("Wes Watcher")
    assert(#log == sentBefore, "sent from inside the chat filter")
    advance(1)
    assert(whispers(bob, "^J:w:") == 2 and bob.CA.stats.offline == 1 and cat.invites[1] == "Bob Rider", "an ally who is offline holds the request")
    -- A silent one holds it eight seconds while another is known, not twenty-five.
    link20 = two(); wes.mute = true
    click(bob, link20); advance(9)
    assert(whispers(bob, "^J:w:") == 2, "twenty-five seconds lost on a silent ally")
    -- He must click: said once, his line is not lost, and another is asked meanwhile.
    link20 = two(); wes.Gate:Meet("Gor Mash"); wes.env.OverlordDB.config = { joinLayers = true, layerJoin = true }
    wes.CA.HelpsLayers = function() return false end
    click(bob, link20); advance(1)
    assert(whispers(wes, "^R:w$") == 1 and said(bob, string.format(bob.O.L.GATE_WAITS_CLICK, "Wes Watcher")), "he does not know that a click is awaited")
    advance(9)
    assert(whispers(bob, "^J:w:") == 2 and cat.invites[1] == "Bob Rider", "waited for a click only")
    -- At most ten refusals a minute, whoever asks.
    reset()
    wes = newClient("Wes Watcher")
    for i = 1, 15 do
        wes.CA:OnMessage("J:z:stromgarde", "WHISPER", "Abc" .. string.char(96 + i) .. " Asker")
        advance(2)
    end
    assert(whispers(wes, "^R:n$") == 10, "refusals: " .. whispers(wes, "^R:n$"))
    -- Ignored by us: no answer, nothing.
    reset()
    wes = newClient("Wes Watcher"); wes.env.C_FriendList = { IsIgnored = function() return true end }
    wes.CA:OnMessage("J:z:stromgarde", "WHISPER", "Bob Rider"); advance(1)
    assert(#log == 0, "an ignored player is answered")
end

-- 21. Clicked in a group: kept for a minute, sent by itself one second after the group is left.
do
    local function waiting()
        reset()
        wes, bob, cat = newClient("Wes Watcher"), newClient("Bob Rider"), newClient("Cat Rider")
        line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(10)
        group(cat, bob)
        click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j"))
        assert(last(bob):find(bob.O.L.GATE_LATER, 1, true) and whispers(bob, "^J") == 0)
    end
    local function leave() bob.group = { size = 0, members = {}, units = {} } gameEvent(bob, "GROUP_LEFT") end
    waiting(); leave(); advance(2)
    assert(whispers(bob, "^J:w:") == 1, "the click made in the group is lost")
    waiting(); advance(70); leave(); advance(2)
    assert(whispers(bob, "^J") == 0, "a click of long ago leaves by itself")
    waiting(); gameEvent(bob, "GROUP_JOINED"); leave(); advance(2)
    assert(whispers(bob, "^J") == 0, "sent after another group was joined")
end

-- 21b. In the group of the ally asked: nothing is kept for later, and the move ends it all.
do
    reset()
    wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
    line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash"); advance(10)
    local again = linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")
    click(bob, again); advance(1); group(wes, bob); gameEvent(bob, "GROUP_JOINED"); advance(2)
    click(bob, again)
    assert(not bob.CA.later and last(bob):find(bob.O.L.CALL_GROUPED, 1, true), "told to leave the group that takes him there: " .. last(bob))
    gameEvent(bob, "SHARD_TRANSFER"); advance(30); gameEvent(bob, "GROUP_LEFT"); advance(3)
    assert(bob.left == 1 and whispers(bob, "^J:w:") == 1, "asked again once there")
end
-- A refusal during the search: the search goes on to its end, and says so once.
do
    reset()
    wes, bob, cat = newClient("Wes Watcher"), newClient("Bob Rider"), newClient("Cat Rider")
    line(PLACE, "Horde", "Gor Mash"); bob.Gate:HearWitness(PLACE, "Gor Mash", "Wes Watcher")
    click(bob, linkOf(bob.CA:PlaceLink(PLACE, "Gor Mash", true), "j")); advance(1)
    local lines = #bob.printed
    bob.Gate:HearWitness(PLACE, "Gor Mash", "Cat Rider"); advance(2)
    assert(whispers(bob, "^J:w:") == 2 and #bob.printed == lines and bob.CA.wish, "the second refusal ended the search")
    advance(160)
    assert(#bob.printed == lines + 1 and not bob.CA.wish, "its end is said " .. (#bob.printed - lines) .. " times")
    -- Answered no: the next click really asks again.
    assert(not bob.CA.askedAt["wes watcher"], "a click that sends nothing says it did")
end
-- A full group: said once, then a plain refusal, never silence.
do
    reset()
    wes, bob = newClient("Wes Watcher"), newClient("Bob Rider")
    wes.group = { size = 5, raid = false, leader = true, leaderName = "Wes Watcher", members = {}, units = {} }
    line(PLACE, "Horde", "Gor Mash"); wes.Gate:Meet("Gor Mash")
    for _ = 1, 2 do wes.CA:OnMessage("J:w:z.stromgarde:Gor Mash", "WHISPER", "Bob Rider"); advance(12) end
    assert(whispers(wes, "^R:f$") == 1 and whispers(wes, "^R:n$") == 1, "the second request to a full group is not answered")
end

-- 22. The players heard at each place: both sides, by name, nothing sent.
do
    reset()
    bob = newClient("Bob Rider"); bob.here = "#1453"; bob.O.InActiveFront = false
    bob.Gate:NoteKill("Gor Mash", "Horde", "stromgarde")
    bob.Gate:NoteKill("Cat Rider", "Alliance", "stromgarde")
    bob.Gate:NoteKill("Old Horn", "Horde", "stromgarde", true)
    bob.Gate:Meet("Ork Two"); bob.Gate:Meet("Ork Two")
    local foes, allies = bob.Gate:Sides("arathi")
    assert(foes == 2 and allies == 1, foes .. " enemies, " .. allies .. " allies")
    assert(#(bob.Gate.fighters.arathi) == 1, "an enemy could be asked for his layer")
    local list = bob.Gate:Places()
    assert(#list == 2 and list[1].key == "#1453" and list[1].here and list[1].foes == 1 and list[2].label == "Arathi Highlands", "our own place first")
    local names, more = bob.Gate:HeardAt("arathi", 1)
    assert(#names == 1 and names[1].name == "Old Horn" and names[1].fed and more == 1)
    assert(bob.Gate:HeardAt("#1453", 9)[1].seen, "seen on our own screen, and not said")
    line(PLACE, "Horde", "New Cap")
    assert(bob.Gate:Sides("arathi") == 3, "a capturer is not among the enemies of his front")
    line(KEEP, "Horde", "Keep Cap")
    assert(bob.Gate:Sides("arathi") == 3, "a keep's capturer put on a place we do not know")
    assert(#log == 0, "the list sends something")
    bob.Gate:HearWitness(KEEP, "Other Raider", "Cat Rider")
    assert(bob.Gate:SeenBy(KEEP, "Keep Cap") == "Cat Rider", "a keep: any raider seen will do")
    bob.Gate:Meet("Gor Mash")
    for _, w in ipairs((bob.Gate:HeardAt("arathi", 9))) do assert(not w.seen, "seen elsewhere, said of this place") end
    now = now + bob.Gate.READY_SEC + 1
    assert(select(2, bob.Gate:Sides("arathi")) == 0 and bob.CA:FightState("arathi") == "none", "an ally counted beside a grey button")
    now = now - bob.Gate.READY_SEC - 1
    bob.Gate:HearWitness(PLACE, "New Cap", "Cat Rider")
    assert(bob.Gate:SeenBy(PLACE, "New Cap") == "Cat Rider" and not bob.Gate:SeenBy(PLACE, "Gor Mash"))
    for i = 1, 60 do bob.Gate:NoteKill("Foe" .. string.char(97 + i % 26) .. string.char(97 + math.floor(i / 26)) .. " Horde", "Horde", "stromgarde") end
    assert(#bob.Gate.foes.arathi == bob.Gate.FOES_MAX, "the list of a place has no end")
    advance(bob.Gate.FOE_SEC + 40)
    assert(not next(bob.Gate.foes) and #bob.Gate:Places() == 0, "kept for ever")
    bob.Gate:NoteKill("Gor Mash", "Horde", "stromgarde"); bob.Gate:OnInstanceSuspend()
    assert(not next(bob.Gate.foes), "kept in an instance")
end

print("OK: Join towards the layer of a capture, ally or enemy")
