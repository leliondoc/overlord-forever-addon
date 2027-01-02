-- Answers to the war horns and to an allied assault (CallAnswer.lua, 2.9.0): real CallAnswer.lua
-- and real GroupFinder.lua (its count of invitations is the only one), several clients on one bus.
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
    while bus[1] do
        local msg = table.remove(bus, 1)
        for _, c in ipairs(clients) do
            if c.name == canonical(msg.target) then
                for _, f in ipairs(c.frames) do
                    if f.events.CHAT_MSG_ADDON and f.handler then
                        f.handler(f, "CHAT_MSG_ADDON", msg.prefix, msg.text, "WHISPER", msg.from.name)
                    end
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
            if t.at <= target and (not best or t.at < timers[best].at
                or (t.at == timers[best].at and t.id < timers[best].id)) then best = i end
        end
        if not best then break end
        local t = table.remove(timers, best)
        now = math.max(now, t.at)
        t.fn()
        deliver()
    end
    now = target
end

local site = { key = "menethil", center = { 10, 60 } }

local function newClient(name)
    local c = { name = name, frames = {}, printed = {}, invites = {}, spots = {}, guild = {},
        group = { size = 0, raid = false, leader = false, members = {}, units = {} } }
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
    env.UnitIsGroupAssistant = function() return c.group.assistant or false end
    env.securecall = function(fn, ...) return fn(...) end
    env.canaccessvalue = function() return true end
    env.C_Timer = { After = after, NewTimer = function() return { Cancel = function() end } end,
        NewTicker = function() return { Cancel = function() end } end }
    env.C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
    env.C_PartyInfo = { InviteUnit = function(target) c.invites[#c.invites + 1] = { target = target, at = now } end,
        ConvertToRaid = function() c.group.raid = true end }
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
    env.Overlord = {
        PlayerFaction = "Alliance", InstanceSuspended = false, L = {},
        PrintNotification = function(_, text) c.printed[#c.printed + 1] = text end,
        SafeGetUnitName = function(_, unit) return c.group.units[unit] end,
        Fronts = { Order = {}, Registry = {}, GetZone = function(_, id)
            if id == "stromgarde" then return { id = id, center = { 20, 60 } } end end },
        Outpost = { GetSite = function(_, k) if k == "menethil" then return site end end,
            GetState = function() return c.site or { status = "in_progress" } end },
        Leaderboard = { IsLocalGuildRosterMember = function(_, n) return c.guild[canonical(n)] or false end },
        MapMarkers = {
            SetUserWaypointAt = function(_, m, x, y) c.spots[#c.spots + 1] = m .. ":" .. x .. ":" .. y return true end,
            SetUserWaypointForFrontZone = function(_, z, f) c.spots[#c.spots + 1] = z.id .. ":" .. tostring(f) return true end,
            SetUserWaypointForOutpostSite = function(_, s) c.spots[#c.spots + 1] = s.key return true end,
        },
        Sync = {
            GetPlayerFullName = function() return c.name end,
            CanonicalForeverName = function(_, n) return canonical(n) end,
            IsSenderLocalPlayer = function(_, n) return canonical(n) == c.name end,
            IsValidWhisperTarget = function(_, n) return canonical(n) ~= nil end,
            _RememberRecentAddonWhisper = function() end,
            SenderIsInOurGroup = function(_, n) return c.group.members[canonical(n) or ""] == true end,
            SendAddonChecked = function(_, text, chatType, target, prefix)
                local m = { from = c, text = text, chatType = chatType, target = target, prefix = prefix }
                log[#log + 1] = m
                if c.refused then return false end
                bus[#bus + 1] = m
                return true
            end,
        },
    }
    c.env, c.O = env, env.Overlord
    for _, file in ipairs({ "SideLocales.lua", "GroupFinder.lua", "CallAnswer.lua" }) do
        local chunk = assert(loadfile(file))
        setfenv(chunk, env)
        chunk()
    end
    c.CA = c.O.CallAnswer
    clients[#clients + 1] = c
    return c
end

-- Puts these clients in one group, the first one leading.
local function group(raid, ...)
    local all = { ... }
    for _, c in ipairs(all) do
        c.group = { size = #all, raid = raid, leader = c == all[1], leaderName = all[1].name, members = {}, units = {} }
        local n = 0
        for _, other in ipairs(all) do
            if raid or other ~= c then n = n + 1; c.group.units[(raid and "raid" or "party") .. n] = other.name end
            if other ~= c then c.group.members[other.name] = true end
        end
    end
end

local function fill(c, size)
    c.group = { size = size, raid = false, leader = true, leaderName = c.name, members = {}, units = {} }
end

local function last(c) return c.printed[#c.printed] or "" end
local function linkOf(text, action) return text:match("|Haddon:Overlord:call:" .. action .. ":%d+") end
local function click(c, link) c.click(nil, (assert(link, "no link"):gsub("^|H", "")), "", "LeftButton") end
local function horn(caller, hearer, kind, place)
    caller.guild[hearer.name] = true
    caller.CA:NoteOwnCall(kind or "g")
    return hearer.CA:HornLinks(kind or "g", caller.name, place or { mapID = 1437, x = 45, y = 62 })
end
local function sent(c, pattern)
    local n = 0
    for _, m in ipairs(log) do if m.from == c and m.text:find(pattern) then n = n + 1 end end
    return n
end

-- 1. "On my way": the place on the map, one whisper to the caller, who reads the name.
reset()
local ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
local links = horn(ann, bob)
click(bob, linkOf(links, "c")); advance(1)
assert(bob.spots[1] == "1437:45:62", "the horn's place is not marked: " .. tostring(bob.spots[1]))
assert(last(ann):find("Bob Rider is on the way", 1, true), "the caller did not read who comes: " .. last(ann))
assert(#ann.invites == 0, "coming alone must not invite")
click(bob, linkOf(links, "c")); advance(1)
assert(sent(bob, "^C:") == 1, "a second click whispered again")
assert(log[1].prefix == "OverlordCA" and log[1].chatType == "WHISPER", "wrong lane")

-- 2. "Join": the caller's client invites by itself, through the game's invitation.
click(bob, linkOf(links, "j")); advance(1)
assert(#ann.invites == 1 and ann.invites[1].target == "Bob Rider", "the caller did not invite")
assert(ann.O.GroupFinder.outstandingCount == 1, "the invitation is not in the PvP Groups count")
advance(30)
assert(last(bob):find("has not answered yet", 1, true), "a player nobody took in was left without a word")
-- (An invitation on screen is an answer: nothing is said.)
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
links = horn(ann, bob)
click(bob, linkOf(links, "j")); advance(1)
bob.CA.frame.handler(bob.CA.frame, "PARTY_INVITE_REQUEST", "Ann Caller"); advance(60)
assert(last(bob):find("Request sent", 1, true), "told there was no answer with the invitation on screen")
-- A second click at once is answered, not sent again.
assert(sent(bob, "^J:") == 1, "asked twice")
-- Asked again in the same horn (left, or was removed): the caller's own click decides.
click(bob, linkOf(links, "j")); advance(40)
assert(#ann.invites == 1, "a player was invited twice by himself for one horn")
-- (His click, even while the first invitation still holds its place.)
assert(last(ann):find("Bob Rider wants to join", 1, true), "asked again: the caller was not told")
ann.O.GroupFinder.outstanding["bob rider"] = { at = now, raw = "Bob Rider", sent = true }
ann.O.GroupFinder.outstandingCount = 1
click(ann, linkOf(last(ann), "i")); advance(2)
assert(#ann.invites == 2 and ann.O.GroupFinder.outstandingCount == 1, "the Invite link is dead")
-- A listing withdrawn in PvP Groups forgets its own places, not these.
ann.O.GroupFinder.outstanding["dan other"] = { at = now, raw = "Dan Other" }
ann.O.GroupFinder.outstandingCount = 2
ann.O.GroupFinder:ClearPending()
assert(ann.O.GroupFinder.outstandingCount == 1 and ann.O.GroupFinder.outstanding["bob rider"], "the horn's place was wiped")
-- The guild horn: a stranger who forged an answer is a line, never an invitation by itself.
newClient("Eve Outsider").CA:Whisper("Ann Caller", "J:g"); advance(1)
assert(#ann.invites == 2 and last(ann):find("Eve Outsider wants to join", 1, true), "a stranger answered the guild horn")

-- 3. Nobody who did not sound a horn invites or prints anything; nor ten minutes later.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
bob.CA:Whisper("Ann Caller", "J:g"); bob.CA:Whisper("Ann Caller", "C:g"); advance(1)
assert(#ann.invites == 0 and #ann.printed == 0, "a client that called nobody answered")
links = horn(ann, bob)
advance(601)
click(bob, linkOf(links, "j")); advance(1)
assert(last(bob):find("This call is over", 1, true) and sent(bob, "^J:") == 2 - 1, "an old link still asked")
bob.CA:Whisper("Ann Caller", "J:g"); advance(1)
assert(#ann.invites == 0, "a horn ten minutes old still invites")

-- 4. A party of five: the player is told, the leader once; as a raid the waiting ones get in.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
local cat = newClient("Cat Rider")
fill(ann, 5)
click(bob, linkOf(horn(ann, bob), "j")); click(cat, linkOf(horn(ann, cat), "j")); advance(1)
assert(#ann.invites == 0, "a sixth player was invited in a party")
assert(last(bob):find("Ann Caller's group is full", 1, true), "the player does not know the group is full: " .. last(bob))
local said = 0
for _, line in ipairs(ann.printed) do if line:find("Your group is full", 1, true) then said = said + 1 end end
assert(said == 1, "the leader was told " .. said .. " times")
click(ann, linkOf(last(ann), "r")); advance(5)
assert(ann.group.raid and #ann.invites == 2, "the players waiting did not get in with the raid: " .. #ann.invites)
-- Full counts the places PvP Groups has given out.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
fill(ann, 4)
ann.O.GroupFinder.outstanding["dan other"] = { at = now, raw = "Dan Other" }
ann.O.GroupFinder.outstandingCount = 1
click(bob, linkOf(horn(ann, bob), "j")); advance(1)
assert(#ann.invites == 0, "the place given out by the group list was given twice")


-- 4b. Alone, and six answers within a second: four places held, nobody is told "full" while the
-- caller stands alone, and the next ones get the places that free up.
reset()
ann = newClient("Ann Caller")
local riders = {}
for i, first in ipairs({ "Abe", "Ben", "Cid", "Dov", "Eli", "Fay" }) do riders[i] = newClient(first .. " Rider") end
for _, rider in ipairs(riders) do click(rider, linkOf(horn(ann, rider, "f"), "j")) end
advance(5)
assert(#ann.invites == 4 and sent(ann, "^R:") == 0, "alone: " .. #ann.invites .. " invited, " .. sent(ann, "^R:") .. " told full")
-- (Two came, two did not: their places go to the two waiting, a minute after.)
ann.group = { size = 3, raid = false, leader = true, leaderName = "Ann Caller", units = {},
    members = { ["Abe Rider"] = true, ["Ben Rider"] = true } }
advance(90)
assert(#ann.invites == 6 and ann.invites[5].target == "Eli Rider" and ann.invites[6].target == "Fay Rider",
    "the places that freed up were lost: " .. #ann.invites)
assert(not ann.CA.waiting and #timers == 0, "the watch goes on with nobody waiting")
-- A raid made from another window lets them in too.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
fill(ann, 5)
click(bob, linkOf(horn(ann, bob), "j")); advance(1)
ann.group.raid = true; advance(20)
assert(#ann.invites == 1, "a raid made elsewhere left the waiting players out")
-- One player hammering a full group is told once; a refused whisper stops the rest.
reset()
ann, bob, cat = newClient("Ann Caller"), newClient("Bob Rider"), newClient("Cat Rider")
fill(ann, 5); ann.CA:NoteOwnCall("f")
for _ = 1, 100 do bob.CA:Whisper("Ann Caller", "J:f"); advance(1) end
assert(sent(ann, "^R:") == 1, "told " .. sent(ann, "^R:") .. " times")
ann.refused = true
cat.CA:Whisper("Ann Caller", "J:f"); advance(1); newClient("Dan Rider").CA:Whisper("Ann Caller", "J:f"); advance(1)
assert(sent(ann, "^R:") == 2, "whispers went on after a refusal")

-- 4b2. Those on their way: listed until they are in the group, invited by one click, spaced; beyond the
-- free places they wait for the raid, which is offered.
reset()
ann = newClient("Ann Caller")
ann.O.Sync.IsGroupMember = function(_, n) return ann.group.members[canonical(n) or ""] == true end
local riders = {}
for i = 1, 7 do riders[i] = newClient("Rider " .. string.char(64 + i)) end
ann.CA:NoteOwnCall("f")
assert(#ann.CA:Arriving() == 0 and not ann.CA:InviteComing(), "somebody comes to a call nobody answered")
for _, rider in ipairs(riders) do rider.CA:Whisper("Ann Caller", "C:f"); advance(1) end
riders[1].CA:Whisper("Ann Caller", "C:f"); advance(20)
local coming = ann.CA:Arriving()
assert(#coming == 7 and coming[1].name:find("Rider A", 1, true) and not coming[1].asked and #ann.invites == 0, "on the way: " .. #coming)
assert(ann.CA:InviteComing())
advance(10)
assert(#ann.invites == 4 and ann.invites[2].at - ann.invites[1].at >= 0.4, "invited: " .. #ann.invites)
assert(ann.CA:Arriving()[1].asked and not ann.CA:Arriving()[5].asked)
ann.CA:InviteComing(); advance(5)
assert(#ann.invites == 4, "a second click invites them again at once")
group(false, ann, riders[1], riders[2], riders[3], riders[4])
assert(#ann.CA:Arriving() == 3, "those who are here still come")
advance(61)
ann.CA:InviteComing()
assert(last(ann):find("raid", 1, true) and #ann.invites == 4, "a full group: no raid offered")
click(ann, linkOf(last(ann), "r")); advance(20)
assert(#ann.invites == 7, "the raid does not take the others in: " .. #ann.invites)
assert(sent(ann, "^R:") == 0, "whispers to players who only said they come")
-- (A member of somebody else's group invites nobody.)
ann.group.leader = false
assert(not ann.CA:InviteComing() and select(2, ann.CA:Arriving()) == 0)
-- Two invitations at most by this click, a minute apart; a guild horn's answers too; whoever was here
-- and left does not come back on the list; a refused player never is; kept over a /reload.
reset()
ann, bob, cat = newClient("Ann Caller"), newClient("Bob Rider"), newClient("Cat Rider")
local dan = newClient("Dan Rider")
ann.O.Sync.IsGroupMember = function(_, n) return ann.group.members[canonical(n) or ""] == true end
ann.O.Sync.IsDeniedKillContributor = function(_, n) return n == "Dan Rider" end
ann.guild["Bob Rider"], ann.guild["Cat Rider"], ann.guild["Dan Rider"] = true, true, true
ann.CA:NoteOwnCall("g")
for _, c in ipairs({ bob, cat, dan }) do c.CA:Whisper("Ann Caller", "C:g"); advance(3) end
local who, open = ann.CA:Arriving()
assert(#who == 2 and open == 2, "a guild horn: " .. #who .. ", " .. open)
ann.CA:InviteComing(); advance(5)
ann.CA:NoteOwnCall("f") -- (another horn: the invitations still out are known)
assert(#ann.invites == 2 and select(2, ann.CA:Arriving()) == 0)
ann.CA.own.f = nil
advance(61)
assert(select(2, ann.CA:Arriving()) == 2, "never invited again")
ann.CA:InviteComing(); advance(61)
ann.CA:InviteComing(); advance(5)
assert(#ann.invites == 4 and select(2, ann.CA:Arriving()) == 0, "invited without end: " .. #ann.invites)
ann.group.members["Bob Rider"] = true
ann.CA:OnRoster()
ann.group.members["Bob Rider"] = nil
who = ann.CA:Arriving()
assert(#who == 1 and who[1].name:find("Cat", 1, true), "who left is on the way again")
ann.CA.own, ann.CA._restored = {}, nil
who, open = ann.CA:Arriving()
assert(#who == 1 and open == 1, "the list is lost with a /reload")
bob.CA:Whisper("Ann Caller", "C:g"); advance(5)
assert(#ann.CA:Arriving() == 2, "nobody is heard after a /reload")
-- The last places of a raid are held for players invited: no click offered either.
ann.group.size, ann.group.raid, ann.group.leader = 38, true, true
local room = ann.CA.HasRoom
ann.CA.HasRoom = function() return false end
assert(select(2, ann.CA:Arriving()) == 0, "a click that does nothing is offered")
ann.CA.HasRoom = room
-- A full raid: nothing offered, nothing sent.
ann.group.size, ann.group.raid, ann.group.leader = 40, true, true
assert(select(2, ann.CA:Arriving()) == 0 and ann.CA:InviteComing())
advance(5)
assert(#ann.invites == 4 and not ann.CA.waiting)

-- 4c. A /reload does not deafen the caller; ten minutes after the horn, nothing is left of it.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
links = horn(ann, bob)
advance(100)
ann.CA.own, ann.CA._restored = {}, nil
click(bob, linkOf(links, "j")); advance(1)
assert(#ann.invites == 1, "a caller who reloaded hears nobody")
ann.CA.own, ann.CA._restored = {}, nil
advance(500)
assert(not ann.CA:OwnCall("g"), "an old horn came back with the reload")
-- The asker's whisper refused: said at once.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
bob.refused = true
links = horn(ann, bob)
click(bob, linkOf(links, "j"))
assert(last(bob):find("has not answered", 1, true), "a click with no effect and no word")
-- More lines heard than are kept: an assault line leaves before the horn; a site taken ends its link.
for _ = 1, 20 do bob.CA:SiteLink("menethil", "Cat Rider") end
assert(bob.CA:LatestCall(true) and #bob.CA.calls == bob.CA.CALLS_MAX, "the assaults pushed the horn out")
bob.site = { status = "captured" }
assert(bob.CA:LatestCall().kind == "g", "an assault that is over can still be joined")

-- 5. The caller is an ordinary member: his leader reads who asks, and his click invites.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
local lea = newClient("Lea Leader")
group(true, lea, ann)
click(bob, linkOf(horn(ann, bob, "f", { zoneId = "stromgarde", frontId = "arathi" }), "j")); advance(1)
assert(bob.spots[1] == "stromgarde:arathi", "the front's point is not marked")
assert(#ann.invites == 0 and #lea.invites == 0, "an invitation left without the leader's word")
assert(last(lea):find("Bob Rider wants to join", 1, true), "the leader was not asked")
click(lea, linkOf(last(lea), "i")); advance(1)
assert(#lea.invites == 1 and lea.invites[1].target == "Bob Rider", "the leader's click did not invite")
-- A stranger cannot use that road.
bob.CA:Whisper("Lea Leader", "F:Eve Outsider"); advance(1)
assert(not last(lea):find("Eve", 1, true), "a player outside the group made the leader a request")
-- A raid assistant invites by himself.
ann.group.assistant = true
click(bob, linkOf(horn(ann, bob), "j")); advance(25)
assert(#ann.invites <= 1, "assistant")

-- 6. A keep: guild mates at once, anybody else by a click, nobody when we are not taking it.
reset()
ann, bob, cat = newClient("Ann Caller"), newClient("Bob Rider"), newClient("Cat Rider")
ann.guild["Bob Rider"] = true
local link = linkOf(bob.CA:SiteLink("menethil", "Ann Caller"), "j")
assert(bob.CA:SiteLink("nowhere", "Ann Caller") == "" and bob.CA:SiteLink("menethil", "BNet-12") == ""
    and bob.CA:SiteLink("menethil", "") == "" and bob.CA:SiteLink("menethil", "Bob Rider") == "", "a dead link was printed")
click(bob, link); advance(1)
assert(bob.spots[1] == "menethil" and #ann.invites == 0, "a player not taking the keep invited")
advance(30)
ann.site = { holdAuthorityLocal = true, isHolding = true, ownerFaction = "Alliance", status = "in_progress" }
click(bob, link); click(cat, linkOf(cat.CA:SiteLink("menethil", "Ann Caller"), "j")); advance(2)
assert(#ann.invites == 1 and ann.invites[1].target == "Bob Rider", "the guild mate was not invited")
assert(last(ann):find("Cat Rider wants to join", 1, true), "the stranger was not shown")
click(ann, linkOf(last(ann), "i")); advance(1)
assert(#ann.invites == 2 and ann.invites[2].target == "Cat Rider", "the click did not invite the stranger")

-- 7. A horn heard by a crowd: 400 answers in one second. Read by the bucket, no whisper back but
-- to the few who are told the group is full, few chat lines, invitations spaced.
reset()
ann = newClient("Ann Caller")
ann.CA:NoteOwnCall("f")
ann.group = { size = 2, raid = true, leader = true, leaderName = "Ann Caller", members = {}, units = {} }
local letters = "abcdefghijklmnopqrstuvwxyz"
for i = 1, 400 do
    local a, b = i % 26 + 1, math.floor(i / 26) + 1
    local name = "Crowd" .. letters:sub(a, a) .. letters:sub(b, b) .. " Man"
    ann.CA:OnMessage(i % 2 == 0 and "J:f" or "C:f", "WHISPER", name)
end
advance(30)
assert(#log == 0, "the crowd made the caller whisper " .. #log .. " times")
assert(#ann.invites >= 5 and #ann.invites <= 20, "invitations: " .. #ann.invites)
for i = 2, #ann.invites do assert(ann.invites[i].at - ann.invites[i - 1].at >= 0.49, "invitations not spaced") end
assert(#ann.printed <= 6, "the crowd wrote " .. #ann.printed .. " chat lines")
assert(ann.CA.stats.dropped == 380, "bucket: " .. ann.CA.stats.dropped)
-- A party that is full answers at most what it reads.
fill(ann, 5); ann.O.GroupFinder.outstanding, ann.O.GroupFinder.outstandingCount = {}, 0
for i = 1, 400 do ann.CA:OnMessage("J:f", "WHISPER", "Late" .. letters:sub(i % 26 + 1, i % 26 + 1) .. letters:sub(math.floor(i / 26) + 1, math.floor(i / 26) + 1) .. " Man") end
assert(#log <= 20, "a full party whispered " .. #log .. " times at once")
advance(400)
for i = 1, 400 do ann.CA:OnMessage("J:f", "WHISPER", "Last" .. letters:sub(i % 26 + 1, i % 26 + 1) .. letters:sub(math.floor(i / 26) + 1, math.floor(i / 26) + 1) .. " Man") advance(0.5) end
assert(#log <= 40, "one horn made a full party whisper " .. #log .. " times")

-- 8. Already grouped: nothing asked. In an instance: nothing read, sent nor listened to.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
links = horn(ann, bob)
fill(bob, 2)
click(bob, linkOf(links, "j"))
assert(#log == 0 and last(bob):find("already in a group", 1, true), "a grouped player asked to join")
bob.group.size = 0
bob.inInstance = true
click(bob, linkOf(links, "j")); click(bob, linkOf(links, "c"))
assert(#log == 0 and bob.CA:HornLinks("g", "Ann Caller", {}) == "", "the horn lives on in an instance")
ann.CA:OnInstanceSuspend()
assert(not ann.CA.frame.events.CHAT_MSG_ADDON, "the event stays on in an instance")
ann.CA:OnInstanceResume()
assert(ann.CA.frame.events.CHAT_MSG_ADDON, "the event did not come back")

-- 9. The keys: the newest open call; "coming" passes over a keep; nothing open is said.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
bob.CA:OnKey("join")
assert(#log == 0 and last(bob):find("No call to answer", 1, true))
horn(ann, bob); bob.CA:SiteLink("menethil", "Cat Rider")
bob.CA:OnKey("coming"); bob.CA:OnKey("join")
assert(log[1].text == "C:g" and log[1].target == "Ann Caller" and log[2].text == "J:k:menethil"
    and log[2].target == "Cat Rider", "the keys answered the wrong call")
local horns = 0
bob.O.Button = { OnGuildCallClick = function() horns = horns + 1 end, OnClick = function() error("a key sounded the faction horn") end }
bob.CA:OnKey("horn")
assert(horns == 1, "the guild horn's key is dead")
local xml = assert(io.open("Bindings.xml", "rb")):read("*a")
for name, what in pairs({ OVERLORD_GUILD_HORN = "horn", OVERLORD_CALL_COMING = "coming", OVERLORD_CALL_JOIN = "join" }) do
    assert(xml:find('name="' .. name .. '"', 1, true) and xml:find('OnKey("' .. what .. '")', 1, true), name)
    assert(type(bob.env["BINDING_NAME_" .. name]) == "string", name .. " has no label")
end

-- 9b. 2.12.1. Two horns: once the newest is answered, the row offers the older one still waiting.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
local cat = newClient("Cat Caller")
horn(ann, bob); horn(cat, bob, "f")
assert(select(2, bob.CA:OpenHorn()) == "Cat Caller")
bob.CA:OnKey("coming"); advance(1)
assert(select(2, bob.CA:OpenHorn()) == "Ann Caller", "the first caller is forgotten")
bob.CA:OnKey("coming"); advance(1)
assert(sent(bob, "^C:g") == 1 and sent(bob, "^C:f") == 1 and last(ann):find("Bob Rider", 1, true) and select(2, bob.CA:OpenHorn()) == "Cat Caller")
-- A /reload: both are still there, answered, and the older caller's time still runs.
advance(100)
do
    local saved = bob.env.OverlordCharDB
    for i, c in ipairs(clients) do if c == bob then table.remove(clients, i) end end
    bob = newClient("Bob Rider")
    bob.env.OverlordCharDB = saved
    local call, name, left = bob.CA:OpenHorn()
    assert(call and call.comingSent and name == "Cat Caller" and left > 490 and left < 500, "a /reload lost the horns heard: " .. tostring(left))
    horn(ann, bob)
    assert(#bob.CA.calls == 3 and select(2, bob.CA:OpenHorn()) == "Ann Caller")
    advance(700)
    assert(not bob.CA:OpenHorn(), "an old horn never ends")
end
-- A horn heard late ends with its caller's own ten minutes.
bob.CA:HornLinks("f", "Cat Caller", {}, 110)
assert(select(3, bob.CA:OpenHorn()) == bob.CA.CALL_SEC - 110, "a late horn outlives its caller's")

-- 9c. 2.12.1. The caller is an ordinary member and his leader has no Overlord: he reads who asks to join.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
local lea = newClient("Lea Header")
links = horn(ann, bob, "f")
group(false, lea, ann)
ann.O.Shard = { RunsOverlord = function() return false end }
click(bob, linkOf(links, "j")); advance(1)
assert(#ann.invites == 0 and last(ann):find("Bob Rider is on the way", 1, true), "the caller never knew he asked: " .. last(ann))
-- Led by the other faction: no whisper can reach him, and nobody is told the request was passed on.
reset()
ann, bob, lea = newClient("Ann Caller"), newClient("Bob Rider"), newClient("Lea Header")
group(false, lea, ann)
ann.O.Shard = { RunsOverlord = function() return true end }
assert(select(2, ann.CA:WhoInvites()) == true)
ann.env.UnitFactionGroup = function() return "Horde" end
local who, runs = ann.CA:WhoInvites()
assert(who == nil and runs == false and not ann.CA:TakesHelpers(), "an enemy leader is asked to invite")

-- 9d. A player alone on the PvP Groups list: one click of the leader is one invitation of the game.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
do
    local GF = ann.O.GroupFinder
    GF:OnListing("L:3:A:h:w::1:1:0:0:1:60:390", "Bob Rider-Forever")
    assert(GF.soloCount == 1 and GF:InviteSolo("bob rider"))
    advance(1)
    assert(#ann.invites == 1 and ann.invites[1].target == "Bob Rider" and #log == 0, "invitations: " .. #ann.invites)
    assert(GF.outstandingCount == 1 and GF:SoloInvited("bob rider"))
    local ok, why = GF:InviteSolo("bob rider")
    assert(not ok and why == "GF_ERR_WAIT"); advance(1)
    assert(#ann.invites == 1)
    -- A party of five: not asked of the game, and he is not told that the group is full.
    GF:OnListing("L:3:A:h:w::1:1:0:0:1:60:390", "Cat Rider")
    ann.group.size, ann.group.leader = 5, true
    ok, why = GF:InviteSolo("cat rider"); advance(1)
    assert(not ok and why == "GF_NEED_RAID" and #ann.invites == 1 and #log == 0, tostring(why))
    -- An ordinary member invites nobody.
    ann.group.size, ann.group.leader = 3, false
    assert(select(2, GF:InviteSolo("cat rider")) == "GF_ERR_INVITE_LEADER")
    -- Listed himself, his layer is not lent without a click.
    ann.group.size = 0
    assert(ann.CA:HelpsLayers(), "fixture: he lends his layer")
    assert(GF:Publish({ solo = true, intent = "h", kind = "w", target = "" }))
    assert(not ann.CA:HelpsLayers())
end

-- 9c. A mate's layer mark: read in our party or raid only, never from a whisper or our own.
do
    local kept, heard = ann.O.Shard, {}
    local shard = {}
    ann.O.Shard = shard
    shard.HearGroupMark = function(_, name, mark, place) heard[#heard + 1] = name .. "|" .. mark .. "|" .. place end
    ann.CA:OnMessage("G:100044:front:stonetalon", "PARTY", "Bob Rider")
    ann.CA:OnMessage("G:100044:front:stonetalon", "RAID", "Bob Rider")
    ann.CA:OnMessage("G:100044:front:stonetalon", "WHISPER", "Bob Rider")
    ann.CA:OnMessage("C:g", "PARTY", "Bob Rider")
    assert(#heard == 2 and heard[1] == "Bob Rider|100044|front:stonetalon", table.concat(heard, " "))
    ann.O.Shard = kept
end

-- 10. A name never opens a link or a colour of its own.
ann.CA:NoteOwnCall("g")
ann.CA:OnMessage("C:g", "WHISPER", "|cFFFF0000|Hx|hEvil")
assert(not last(ann):find("Evil", 1, true), "a name that is none was printed")
print("OK: answers to the horns and to allied assaults")
