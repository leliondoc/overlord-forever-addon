-- A call for help (HelpCall.lua, 2.12.0): real HelpCall, LayerGate, SideBoards, GroupFinder and
-- CallAnswer, several clients of both factions on one bus.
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
                if c ~= m.from and c.faction == m.from.faction and m.kind == "CH" then
                    c.HC:OnReceive(m.text, m.from.name, "BETA")
                end
            elseif c.name == canonical(m.target) then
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
    local c = { name = name, faction = faction or "Alliance", here = "#1417", pos = { 0.54, 0.32 }, frames = {}, printed = {}, red = {}, invites = {}, spots = {}, guild = {},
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
    env.GetRealZoneText = function() return "Zone" end
    env.UnitAffectingCombat = function() return c.combat or false end
    env.C_FriendList = { IsIgnored = function(n) return c.ignores == n end }
    env.C_Map = { GetMapInfo = function(id) return { name = "Zone " .. id } end,
        GetPlayerMapPosition = function() return c.pos and { GetXY = function() return c.pos[1], c.pos[2] end } end }
    env.C_Timer.NewTicker = function(sec, fn)
        local t = {}
        local function run() if not t.off then fn() if not t.off then after(sec, run) end end end
        after(sec, run)
        t.Cancel = function() t.off = true end
        return t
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
        PrintRaidWarning = function(_, text) c.red[#c.red + 1] = text end,
        IsPlayerDeadOrGhost = function() return c.dead or false end,
        UI = { CountEnemiesInSight = function() return c.sight or 0 end },
        WarRoom = { Clock = function(s) return string.format("%d:%02d", math.floor(s / 60), s % 60) end },
        HelpAlert = { Paint = function(_, card) c.window, c.painted = card, (c.painted or 0) + 1 end, Hide = function() c.window = nil end },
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
            if c.alone then error("the relay was used without a road") end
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
            IsDeniedKillContributor = function(_, n) return c.denies == n end,
            IsLargeEvent = function() return false end,
            CaptureMarkFor = function(_, _, _, n) return c.marks[n] end,
            SenderIsInOurGroup = function(_, n) return c.group.members[canonical(n) or ""] == true end,
            IsGroupMember = function(_, n)
                for member in pairs(c.group.members) do if member:lower() == (canonical(n) or ""):lower() then return true end end
                return false
            end,
            SendAddonChecked = sendWhisper,
            GetChannelId = function() return not c.alone and 5 or nil end,
            GetBetaBNetTargets = function() return {} end,
            WordSaidAt = function() return now - (c.late or 0) end,
        },
    }
    c.env, c.O = env, env.Overlord
    for _, file in ipairs({ "SideLocales.lua", "SideBoards.lua", "LayerGate.lua", "GroupFinder.lua", "CallAnswer.lua", "HelpCall.lua" }) do
        local chunk = assert(loadfile(file))
        setfenv(chunk, env)
        chunk()
    end
    c.CA, c.Gate, c.HC = c.O.CallAnswer, c.O.LayerGate, c.O.HelpCall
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

local function shard(c) return c.O.Shard end

-- 1. The payload.
reset()
local ann, bob, cat, dan, orc = newClient("Ann Caller"), newClient("Bob Rider"), newClient("Cat Rider"), newClient("Dan Rider"), newClient("Orc Smash", "Horde")
ann.mark, ann.sight = 482137, 3
assert(ann.HC:Call() == true, "the call did not leave")
assert(log[1].kind == "CH" and log[1].text == "1:A:1417:54:32:3:482137:j", "wire: " .. tostring(log[1].text))
local HC = ann.HC
for _, bad in ipairs({ "1:H:1417:54:32:3:0:j", "1:A:01417:54:32:3:0:j", "1:A:0:54:32:3:0:j", "1:A:1417:101:32:3:0:j", "1:A:1417:54:101:3:0:j",
    "1:A:1417:54:32:41:0:j", "1:A:1417:54:32:3:0:x", "1:A:1417:54:32:3:0:j:9", "2:A:1417:54:32:3:0:j", "1:A:1234567:54:32:3:0:j", "", "x",
    "1:A:1417:54:32:3:" .. string.rep("9", 40) .. ":j" }) do
    assert(HC:Valid(bad) == nil, "accepted: " .. bad)
end
assert(HC:Valid(nil) == nil and HC:Valid("1:A:1417:0:0:0:0:-").join == false)

-- 2. Same zone: a red line, a chat line, a window. Everybody else: nothing at all, and nothing kept.
cat.here = "#1453"
dan.env.OverlordDB.config = { helpAlerts = false }
deliver()
assert(#bob.red == 1 and bob.red[1] == bob.O.L.CALLHELP_TITLE:format("Ann Caller"), "red line: " .. tostring(bob.red[1]))
assert(#bob.printed == 1 and bob.printed[1]:find("Ann Caller", 1, true) and bob.printed[1]:find("Zone 1417 (54, 32)", 1, true)
    and bob.printed[1]:find("3 enemies", 1, true) and linkOf(bob.printed[1], "c") and linkOf(bob.printed[1], "j"), "chat line: " .. tostring(bob.printed[1]))
assert(bob.window and bob.window.row.kind == "h" and bob.window.near == false and bob.window.clock == "1:00" and bob.window.place == "3 enemies, Zone 1417" and bob.window.at == "(54, 32)", "no window, or not what it says")
for _, c in ipairs({ cat, dan, orc, ann }) do assert(#c.red == 0 and c.window == nil and not next(c.HC.from), c.name .. " was alerted") end
assert(#cat.printed == 0 and #dan.printed == 0 and #orc.printed == 0 and said(ann, ann.O.L.CALLHELP_SENT))
for _, how in ipairs({ "inInstance", "ignores", "denies" }) do
    reset()
    ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
    bob[how] = how == "inInstance" and true or "Ann Caller"
    ann.HC:Call(); deliver()
    assert(#bob.printed == 0 and #bob.red == 0 and not next(bob.HC.from), "alerted in spite of " .. how)
end
-- (A line of three minutes ago, held on the road: nobody needs it any more; one two minutes and a half old lives thirty seconds.)
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
bob.late = 181
ann.HC:Call(); deliver()
assert(#bob.printed == 0, "a call three minutes old was shown")
bob.late = 150
bob.HC:OnReceive(log[1].text, "Ann Caller", "BETA")
assert(bob.window.clock == "0:30", "the age of the call: " .. bob.window.clock)
bob.HC:HideCard()
bob.HC.from = {}
bob.HC:OnReceive(log[1].text, "Ann Caller", "WHISPER")
assert(bob.window == nil, "taken from a whisper, not from the relay")

-- 3. Many callers: one window a minute, two chat lines more, then nothing. A reader who fights or is dead
-- keeps his alert for later.
reset()
bob = newClient("Bob Rider")
local function call(from, text) bob.HC:OnReceive(text or "1:A:1417:54:32:1:0:-", from, "BETA") end
call("Abe One"); advance(5); call("Ben Two"); call("Cid Three"); call("Dov Four")
assert(#bob.red == 1 and #bob.printed == 3 and bob.window.row.name == "Abe One", "alerts in a minute: " .. #bob.red .. ", lines " .. #bob.printed)
assert(bob.HC.from["dov four"] == nil, "a call nobody was shown counts as shown")
assert(linkOf(bob.printed[1], "c") and not linkOf(bob.printed[1], "j"), "Join towards somebody who takes nobody")
advance(56); call("Dov Four")
assert(#bob.red == 2 and bob.window.row.name == "Dov Four", "a minute later: no alert")
reset()
bob = newClient("Bob Rider")
bob.combat = true; call("Abe One"); bob.combat = false
assert(#bob.red == 0 and #bob.printed == 1 and not bob.window)
bob.dead = true; call("Ben Two"); bob.dead = false
assert(#bob.red == 0 and #bob.printed == 2 and not bob.window)
call("Cid Three")
assert(#bob.red == 1 and bob.window, "the alert was used up by a line read while fighting")

-- 4. The same caller again: 240 s. Our own call: 300 s, whatever the clock does.
advance(120); call("Cid Three"); assert(#bob.printed == 3)
advance(119); call("Cid Three"); assert(#bob.printed == 3, "shown again after 239 s")
advance(2); call("Cid Three"); assert(#bob.printed == 4, "not shown again after 241 s")
reset()
ann = newClient("Ann Caller")
assert(ann.HC:Call())
advance(299); assert(not ann.HC:Call() and last(ann):find("0:01", 1, true), last(ann))
advance(2); assert(ann.HC:Call(), "refused after 301 s")
ann.env.OverlordDB.helpCallAt = ann.env.GetServerTime() + 3600
assert(ann.HC:Left() == 0 and ann.HC:Call(), "a clock set back blocks the call")

-- 5. Nobody to hear it, or nothing leaves: said, and no delay. No map: the same.
reset()
ann = newClient("Ann Caller")
ann.alone = true
assert(not ann.HC:Call() and last(ann):find(ann.O.L.CALLHELP_NOBODY, 1, true) and ann.HC:Left() == 0 and #log == 0)
ann.alone, ann.busy = nil, true
assert(not ann.HC:Call() and last(ann):find(ann.O.L.CALLHELP_NOBODY, 1, true) and ann.HC:Left() == 0)
ann.busy, ann.here = nil, nil
assert(not ann.HC:Call() and last(ann):find(ann.O.L.CALLHELP_NOWHERE, 1, true) and ann.HC:Left() == 0 and #log == 0)
ann.here, ann.inInstance = "#1417", true
assert(not ann.HC:Call() and ann.HC:Left() == 0 and #log == 0)
ann.inInstance, ann.pos = nil, nil
ann.O.RulesetHold = true
assert(not ann.HC:Call() and #log == 0, "said while the realm is not known")
ann.O.RulesetHold = nil
assert(ann.HC:Call() and log[1].text == "1:A:1417:0:0:0:0:j", "no position: " .. tostring(log[1] and log[1].text))

-- 6. Dead: the place of the fall, the enemies seen there, not the graveyard. Alive again: here and now.
reset()
ann = newClient("Ann Caller")
ann.sight = 4
ann.dead = true; ann.HC:NoteLife("PLAYER_DEAD")
ann.here, ann.pos, ann.sight = "#1453", { 0.10, 0.10 }, 0
ann.HC:NoteLife("PLAYER_ALIVE") -- (released: a ghost)
assert(ann.HC:Facts() == "4 enemies, Zone 1417 (54, 32)", tostring(ann.HC:Facts()))
assert(ann.HC:Call() and log[1].text:find("^1:A:1417:54:32:4:"), "the ghost called from the graveyard: " .. log[1].text)
ann.dead = false; ann.HC:NoteLife("PLAYER_UNGHOST")
advance(301)
assert(ann.HC:Call() and log[2].text:find("^1:A:1453:10:10:0:"), "risen, still the old place: " .. log[2].text)
ann.HC:NoteLife("PLAYER_DEAD"); ann.HC:OnInstanceSuspend()
assert(ann.HC.death == nil, "a death from before the instance is kept")

-- 7. The window: a second at a time, gone after a minute, in a fight, dead, in another zone; the links stay.
local function shown(change)
    reset()
    ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
    ann.HC:Call(); deliver()
    assert(bob.window)
    advance(3)
    assert(bob.painted == 4 and bob.window.clock == "0:57", "painted " .. bob.painted)
    if change then change(bob); advance(1) else advance(57) end
    assert(bob.window == nil and bob.HC.ticker == nil and bob.HC.card == nil, "the window stays")
    local lines = bob.painted; advance(5); assert(bob.painted == lines, "still painted")
end
shown() shown(function(c) c.combat = true end) shown(function(c) c.dead = true end)
shown(function(c) c.here = "#1453" end) shown(function(c) c.inInstance = true end)
shown(function(c) c.HC:OnInstanceSuspend() end)
assert(bob.CA:CallIsLive(bob.CA.calls[1]) == true, "the link died with the window")
advance(180)
assert(not bob.CA:CallIsLive(bob.CA.calls[1]), "a call for help lives longer than three minutes")
-- (On the caller's layer already: "On my way" alone.)
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
ann.mark, bob.mark = 482137, 482137
ann.HC:Call(); deliver()
assert(bob.window.near == true, "Join towards our own layer")

-- 7b. The window itself (HelpAlert.lua): what it draws, where it stands, and the whole interface hidden.
do
    local texts, made = {}, {}
    local function widget(parent)
        local w = { s = {}, on = true, parent = parent }
        function w:SetScript(n, fn) self.s[n] = fn end
        function w:Show() self.on = true end
        function w:Hide() local was = self.on self.on = false if was and self.s.OnHide then self.s.OnHide(self) end end
        function w:SetShown(v) if v then self:Show() else self:Hide() end end
        function w:IsShown() return self.on end
        function w:IsVisible() return self.on end
        function w:IsMouseOver() return self.mouse or false end
        function w:SetText(t) self.text = t end
        function w:SetWidth(v) self.w = v end
        function w:SetPoint(...) self.pt = { ... } end
        function w:CreateFontString() local f = widget(self) texts[#texts + 1] = f return f end
        function w:CreateTexture() return widget(self) end
        return setmetatable(w, { __index = function() return function() end end })
    end
    local env = setmetatable({}, { __index = _G })
    env._G, env.UIParent, env.OverlordDB = env, widget(), {}
    env.CreateFrame = function(_, name, parent) local f = widget(parent) made[#made + 1] = f if name then env[name] = f end return f end
    local asked = {}
    env.Overlord = { L = bob.O.L, PlayerFaction = "Alliance", UI = { ApplyWoodDialogBackdrop = function() end, AttachOpenFade = function() end,
            GetEffectiveUiScale = function() return 1 end,
            CreateWC3Button = function(p, _, _, label, fn) local b = widget(p) b.label, b.click = label, fn return b end },
        CallAnswer = { Join = function(_, row) asked[#asked + 1] = row return false end, Coming = function(_, row) asked[#asked + 1] = row return true end },
        HelpCall = { card = { row = "his call" } } }
    local chunk = assert(loadfile("HelpAlert.lua"))
    setfenv(chunk, env)()
    local alert, dropped = env.Overlord.HelpAlert, 0
    alert.onHide = function() dropped = dropped + 1 end
    local call = { shown = "Ann Caller", place = "3 enemies, Westfall", at = "(54, 32)", clock = "0:41", near = false }
    alert:Paint(call)
    local f = env.OverlordHelpAlertFrame
    assert(alert:IsShown() and f.title.text == bob.O.L.CALLHELP_TITLE:format("Ann Caller") and f.place.text == call.place and f.at.text == call.at and f.time.text == "0:41", "what the window says")
    assert(f.join:IsShown() and f.join.w == f.coming.w, "the two answers")
    -- (Never a button that moves under the mouse.)
    f.mouse, call.near = true, true
    alert:Paint(call) assert(f.join:IsShown(), "a button moved under the mouse")
    f.mouse = false
    alert:Paint(call) assert(not f.join:IsShown() and f.coming.w > 250)
    -- (Alt+Z: hidden with its parent, still "shown": the call goes on. Its cross: the call is dropped.)
    f.s.OnHide(f) assert(dropped == 0, "the whole interface hidden, the call was dropped")
    f.join.click() assert(alert:IsShown() and asked[1] == "his call", "an answer that did not leave closed the window")
    f.coming.click() assert(not alert:IsShown() and dropped == 1)
    -- Where: over the title of the Tools, beside the Layers, else on its own; where the player dropped it first of all.
    local where = {}
    function f:SetPoint(...) where = { ... } end
    local function again() alert:Hide() alert:Paint(call) return where[2] end
    assert(again() == env.UIParent)
    env.OverlordLayerJumperFrame = widget() assert(again() == env.OverlordLayerJumperFrame)
    env.OverlordToolsFrame = widget() assert(again() == env.OverlordToolsFrame)
    env.OverlordDB.helpAlertPos = { point = "CENTER", relPoint = "CENTER", x = 5, y = 6 }
    assert(again() == env.UIParent and where[4] == 5)
end

-- 8. "On my way": the caller reads who comes. The key answers the window before an older horn.
click(bob, linkOf(bob.printed[1], "c")); advance(1)
assert(whispers(bob, "^C:h$") == 1 and said(ann, "Bob Rider") and ann.CA:OwnCall("h").count == 1, "the caller does not know who comes")
reset()
ann, bob, cat = newClient("Ann Caller"), newClient("Bob Rider"), newClient("Cat Rider")
bob.CA:AddCall({ kind = "g", name = "Cat Rider", place = {} })
ann.HC:Call(); deliver()
bob.CA:OnKey("coming"); advance(1)
assert(whispers(bob, "^C:h$") == 1 and whispers(bob, "^C:g$") == 0 and bob.window == nil, "the key answered the older horn")
bob.CA:OnKey("coming"); advance(1)
assert(whispers(bob, "^C:g$") == 1, "the window gone, the key no longer answers the horn")
-- (Read while fighting, a chat line only, no window: the keys still answer it, not the older horn.)
reset()
ann, bob, cat = newClient("Ann Caller"), newClient("Bob Rider"), newClient("Cat Rider")
bob.CA:AddCall({ kind = "g", name = "Cat Rider", place = {} })
bob.combat = true; ann.HC:Call(); deliver(); bob.combat = false
assert(bob.window == nil)
bob.CA:OnKey("join"); advance(1)
assert(whispers(bob, "^J:h$") == 1 and whispers(bob, "^J:g$") == 0, "the key joined an older horn")
-- (Join is an answer: the caller reads who comes; in the group, he is no longer on the way.)
assert(said(ann, "Bob Rider") and #ann.CA:OwnCall("h").names == 1, "a Join the caller hears nothing of")
group(ann, bob); ann.CA:OnRoster()
assert(#ann.CA:OwnCall("h").names == 0, "arrived, and still on the way")

-- (A horn heard while the window is up: the keys answer what the player is looking at.)
reset()
ann, bob, cat = newClient("Ann Caller"), newClient("Bob Rider"), newClient("Cat Rider")
ann.HC:Call(); deliver()
advance(2); bob.CA:AddCall({ kind = "g", name = "Cat Rider", place = {} })
assert(bob.window, "fixture: no window")
bob.CA:OnKey("join"); advance(1)
assert(whispers(bob, "^J:h$") == 1 and whispers(bob, "^J:g$") == 0 and bob.window == nil, "the key answered the horn under the window")

-- 9. "Join", the caller alone: one invitation, no click of his; the helper stays in the group.
reset()
ann, bob, cat = newClient("Ann Caller"), newClient("Bob Rider"), newClient("Cat Rider")
ann.HC:Call(); deliver()
assert(ann.CA:HelpsLayers() == false, "strangers who only want a layer come in during a call for help")
click(bob, linkOf(bob.printed[1], "j")); advance(1)
assert(whispers(bob, "^J:h$") == 1 and #ann.invites == 1 and ann.invites[1] == "Bob Rider", "not invited: " .. #ann.invites)
group(ann, bob)
gameEvent(bob, "GROUP_JOINED")
gameEvent(bob, "SHARD_TRANSFER_IMMINENT"); gameEvent(bob, "SHARD_TRANSFER")
advance(400)
assert(not bob.left, "who came to help left the group once moved")
assert(ann.Gate:IsPasser("Bob Rider") == true, "a stranger who came to help may be thanked aloud")
advance(600)
assert(not ann.Gate:IsPasser("Bob Rider"), "a passer-by for ever")
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
ann.guild["Bob Rider"] = true
ann.HC:Call(); deliver()
click(bob, linkOf(bob.printed[1], "j")); advance(1)
assert(#ann.invites == 1)
group(ann, bob)
assert(ann.Gate:IsPasser("Bob Rider") == false, "a guild mate taken for a passer-by")

-- (Queued after the call, or passing through a group for its layer: who comes is said, nobody is invited.)
for _, how in ipairs({ "queue", "pass" }) do
    reset()
    ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
    ann.HC:Call(); deliver()
    if how == "queue" then ann.env.C_LFGList = { HasActiveEntryInfo = function() return true end }
    else ann.Gate.follow = { joined = now, host = { leave = true } } end
    assert(not ann.CA:TakesHelpers(), how .. ": still offers a Join")
    click(bob, linkOf(bob.printed[1], "j")); advance(1)
    assert(#ann.invites == 0 and said(ann, "Bob Rider"), how .. ": invited, or not told")
end

-- (Without a call, or once it is over: nothing.)
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
bob.CA:Whisper("Ann Caller", "J:h"); advance(1)
assert(#ann.invites == 0 and #ann.printed == 0)
ann.HC:Call(); advance(181)
bob.CA:Whisper("Ann Caller", "J:h"); advance(1)
assert(#ann.invites == 0, "invited after the call")
assert(ann.CA:HelpsLayers() == true, "its layer is no longer lent after the call")
-- (From another zone, with an older line: said, nothing sent.)
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
ann.HC:Call(); deliver()
local link = linkOf(bob.printed[1], "j")
bob.here = "#1453"
click(bob, link)
assert(last(bob):find(bob.O.L.CALLHELP_FAR, 1, true) and whispers(bob, "^J") == 0, "asked from another zone")

-- 10. The caller is an ordinary member: his leader clicks, the helper waits for that invitation and stays.
reset()
ann, bob, cat = newClient("Ann Caller"), newClient("Bob Rider"), newClient("Lea Leader")
group(cat, ann)
ann.env.UnitIsVisible = function() return true end
ann.env.UnitIsConnected = function() return true end
ann.CA.LeaderNear = function() return true end
ann.HC:Call(); deliver()
assert(log[1].text:sub(-1) == "j", "a member near his leader offers no Join")
click(bob, linkOf(bob.printed[1], "j")); advance(1)
assert(whispers(ann, "^F:Bob Rider$") == 1 and whispers(ann, "^R:l:Lea Leader$") == 1, "the leader was not asked")
assert(#cat.invites == 0, "the leader's raid was opened without his click")
click(cat, linkOf(last(cat), "i")); advance(1)
assert(cat.invites[1] == "Bob Rider" and bob.Gate.follow.names["lea leader"] and bob.Gate.follow.names["lea leader"].leave == false,
    "the leader's invitation is not awaited, or the helper would leave")

-- 10b. One who came to help and stays is a member: what he passes on reaches the leader.
reset()
ann, bob, cat = newClient("Ann Caller"), newClient("Bob Rider"), newClient("Lea Leader")
group(cat, bob)
cat.CA.helpers["bob rider"] = { at = now }
assert(cat.Gate:IsPasser("Bob Rider"), "fixture: not a helper")
cat.O.Sync.SenderIsInOurGroup = function() return false end
bob.CA:Whisper("Lea Leader", "F:Ann Caller"); advance(1)
assert(linkOf(last(cat), "i"), "the leader hears nothing of the request a helper passed on")

-- 10c. He helped once; he answers a horn of ours later: that request stands.
reset()
ann, bob, cat = newClient("Ann Caller"), newClient("Bob Rider"), newClient("Cat Rider")
ann.HC:Call(); deliver()
click(bob, linkOf(bob.printed[1], "j")); advance(200)
local invited = #ann.invites
local function answered() ann.O.GroupFinder.outstanding, ann.O.GroupFinder.outstandingCount = {}, 0 end
answered()
ann.CA.waiting = { { key = "bob rider", name = "Bob Rider", at = now } }
ann.CA:FillRoom(); advance(3)
assert(#ann.invites == invited + 1, "his answer to the horn was dropped without a word")
answered()
ann.CA.helpers["bob rider"] = { at = now }
ann.CA.waiting = { { key = "bob rider", name = "Bob Rider", at = now } }
ann.CA:FillRoom(); advance(3)
assert(#ann.invites == invited + 1, "the helper of a call that is over was invited")

-- 11. A horn sounded before the call keeps its answers; a guest for a layer is not one of the helpers.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
ann.CA:NoteOwnCall("g")
ann.CA.invitedAt = { x = now }
ann.HC:Call()
assert(ann.CA.invitedAt.x and ann.CA:OwnCall("g") and ann.CA:OwnCall("h"), "the horn was forgotten")

-- 12. The wiring.
local function read(path) local f = assert(io.open(path, "rb")); local t = f:read("*a"):gsub("\r", ""); f:close(); return t end
local relay, sync, aux, core = read("SyncRelay.lua"), read("Sync.lua"), read("SyncAux.lua"), read("Core.lua")
assert(relay:find("FC CH GW", 1, true) and relay:find('or p.kind == "CH" or net.IsMapNews(p)', 1, true), "CH may reach the other faction, or is not relayed")
assert(relay:find("sync:GroupCarries(p.kind, p.payload, #p.path == 1)", 1, true) and sync:find('if kind == "CH" then return isOrigin == true end', 1, true))
assert(aux:find("CH = true, PS = true }", 1, true) and aux:find("CH = 4, PS = 12 }", 1, true), "not capped per sender")
local _, cuts = core:gsub('"CityBosses", "HelpCall", "CampaignUI" }', "")
assert(cuts == 3, "not cut in instances: " .. cuts)
-- 2.12.1: a ghost who reloads still calls from the place of his fall.
reset()
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
ann.sight = 2
ann.dead = true
ann.HC:NoteLife("PLAYER_DEAD")
local kept = ann.env.OverlordCharDB
clients = {}
ann, bob = newClient("Ann Caller"), newClient("Bob Rider")
ann.env.OverlordCharDB, ann.dead, ann.here, ann.pos = kept, true, "#1453", { 0.1, 0.1 }
assert(ann.HC:Call() and log[#log].text:find("^1:A:1417:54:32:2:"), "the call of a ghost after a /reload: " .. log[#log].text)
ann.dead = false
ann.HC:NoteLife("PLAYER_ALIVE")
assert(kept.helpDeath == nil, "the place of a death outlives it")
-- The only mate of the group is of the other faction: he reads nothing of it.
reset()
ann, orc = newClient("Ann Caller"), newClient("Orc Smash", "Horde")
group(ann, orc)
ann.alone, ann.env.UnitIsUnit = true, function() return false end
ann.O.Shard.RunsOverlord = function() return true end
assert(ann.HC:Road() == true)
ann.env.UnitFactionGroup = function() return "Horde" end
assert(ann.HC:Road() == false, "an enemy mate passes for somebody who hears")
-- By whisper alone: the horn wants one whisper, our own call for help a few past the reserve.
local tokens
ann.O.ChannelDirectory = { IsActive = function() return true end, ChainContacts = function() return { names = { "Bob Rider" } } end,
    HelpMayWhisper = function(_, least) return tokens >= (least or 13) end }
for _, case in ipairs({ { 0, false, false }, { 1, true, false }, { 12, true, false }, { 13, true, true } }) do
    tokens = case[1]
    assert(ann.HC:Road(1) == case[2] and ann.HC:Road() == case[3], "heard with " .. tokens .. " whispers left")
end
assert(aux:find("not help:Road(1)", 1, true))

assert(read("Overlord.toc"):find("\nLayerGate.lua\nHelpAlert.lua\nHelpCall.lua\n", 1, true))
assert(read("Bindings.xml"):find('OVERLORD_CALL_HELP', 1, true) and read("Commands.lua"):find('cmd == "sos"', 1, true))
local texts = read("SideLocales.lua")
for key, marks in pairs({ CALLHELP_TITLE = 1, CALLHELP_ALERT = 2, CALLHELP_SENT = 0, CALLHELP_FAR = 0, CALLHELP_WAIT = 1, CALLHELP_NOWHERE = 0,
    CALLHELP_NOBODY = 0, CALLHELP_ENEMY = 0, CALLHELP_ENEMIES = 1, CALLHELP_ALERTS_LABEL = 0, CALLHELP_ALERTS_TOOLTIP = 0, CALL_KEY_HELP = 0,
    TOOLS_HELP = 0, TOOLS_HELP_DESC = 0, TOOLS_HELP_TIP = 0, TOOLS_HELP_LIMIT = 0,
    FIGHT_JOIN_TIP = 0, FIGHT_JOIN_ASKING = 0, FIGHT_JOIN_NONE = 0, FIGHT_JOIN_MOVING = 0, FIGHT_JOIN_ALLIES = 1, FIGHT_JOIN_OURS = 0,
    GATE_FIGHT_TRAVEL = 0, GATE_WAITS_CLICK = 1, GATE_CANNOT = 1, GATE_OFFLINE = 1, GATE_STILL = 0, GATE_LATER = 0,
    LP_HEAD = 0, LP_EMPTY = 0, LP_SIDES = 2, LP_ENEMIES = 0, LP_ALLIES = 0, LP_NOW = 0, LP_MIN = 1, LP_EARLIER = 0, LP_SEEN_ME = 0,
    LP_SEEN_BY = 1, LP_NO_ALLY = 0, LP_MORE = 1, LP_NOTE = 0 }) do
    local seen = 0
    for value in texts:gmatch("\n    " .. key .. ' = ("[^\n]+"),') do
        seen = seen + 1
        local text = assert(loadstring("return " .. value))()
        local _, n = text:gsub("%%[sd]", "")
        assert(n == marks and #text > 0, key .. ": " .. text)
    end
    assert(seen == 7, key .. " in " .. seen .. " languages")
end
local _, told = read("GuideLocales.lua"):gsub("/ov sos", "")
assert(told == 7, "the tutorial speaks of the call for help in " .. told .. " languages")
print("Call for help: wire, who is alerted, limits, dead, window, answers, Join, wiring, seven languages OK")
