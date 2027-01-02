-- CallAnswer.lua: answering a war horn or a keep's assault line (2.9.0).
--
-- A horn received ends with two links: "On my way" (a waypoint, and the caller is told who comes)
-- and "Join" (the caller's client invites, by the game's own invitation: his group, his layer).
-- The line of an assault by our faction on a keep or an outpost carries "Join" too.
-- 2026-12-21: so do the other capture lines. An ally's capture of a front point asks him; an
-- enemy's asks an ally who sees that enemy, so is on his layer (LayerGate.lua says who).
--
-- Whispers on a prefix of their own, only from a click or a key (but M and N), never relayed:
--   C:<kind>          I am coming                       kind: g guild horn, f faction horn
--   J:<kind>[:site]   I want to join your group         and k:<site>, a keep or an outpost,
--                     z:<front point> you are taking, w:<place>:<enemy> whose capturer you see,
--                     b:<front or #map> you fight in that battle
--   F:<name>[:place]  a member of your group was asked this and cannot invite: you can
--   R:f               our group is full
--   R:l:<name>        I cannot invite: your request for our layer went to that player, who can
--                     (these two are the only answers ever sent to a request)
-- and, without a click, one player at a time (Core.lua Shard:Greet):
--   M:<mark>:<front or outpost>   you are on my screen: this is our layer's mark
--   N:<mark>:<front or outpost>   answers M when the other mark is the one that stays
--   C:h  J:h          the same two for a call for help (HelpCall.lua): its caller invites whoever answers
-- The horn itself says that its caller answers (Sync's FC and CG payloads end with ":j"): a horn
-- of an earlier version prints no link. A request nobody answers is said by the asker's own clock.
--
-- Who is invited without a click: whoever answers OUR horn (a guild mate, for the guild horn), when
-- we are alone, lead, or assist a raid; on a keep we are taking, our guild mates. Whoever only wants our layer (z, w, b): anybody of our faction,
-- while we are alone or lead nobody but such players (HelpsLayers, an option); he leaves by himself
-- once moved (LayerGate). Anybody else is one chat line with an "Invite" link. An ordinary member of a
-- group invites nobody: whatever he is asked goes to his leader, or an assistant (F), who has that line.
-- A raid's leader or assistant may open it to those players (HostsRaid, an option, off by default).
--
-- The invitation of a player we asked is accepted for us: "Join" was the click (AutoAccept).
Overlord = Overlord or {}
Overlord.CallAnswer = Overlord.CallAnswer or {}
local CA = Overlord.CallAnswer
local L = Overlord.L

CA.PREFIX = "OverlordCA"
CA.CALL_SEC = 600            -- a horn is answered for ten minutes
CA.SITE_SEC = 300            -- an assault line for five
CA.HELP_SEC = 180            -- a call for help for three
CA.ANSWER_SEC = 25           -- nothing seen by then: the asker is told
CA.PASS_AGAIN = 20           -- the same request is passed on again after that (its line may be used up)
CA.ASK_GAP = 20              -- the same player is asked again after that
CA.INTAKE_BURST, CA.INTAKE_RATE = 20, 2   -- requests read in a row, then a second (a horn heard by thousands)
CA.SENDER_GAP = 10           -- one request of a kind per player
CA.TOLD_MAX = 40             -- players told "full" for one horn
CA.REFUSED_HOLD = 60         -- no whisper of our own accord after a refusal
CA.ROOM_CHECK = 15           -- while players wait: a place that freed up, a raid made elsewhere
CA.INVITE_GAP = 0.5          -- between two invitations
CA.SENDER_MAX = 400          -- players remembered for one horn of ours
CA.ASKED_SEC = 60            -- an invitation stays on a player's screen that long
CA.ROW_TRIES = 2             -- invitations of one player by the click on the horn's row, per horn
CA.WAITING_MAX = 35          -- players kept for the moment our group becomes a raid
CA.LINES_MAX = 10            -- "X wants to join" lines per CALL_SEC
CA.CALLS_MAX = 16            -- calls whose links still work
CA.PLACE_LINES_MAX = 3       -- of LINES_MAX, those who only want to reach our layer
CA.GUEST_AGAIN = 10          -- a player who came for our layer is invited again without a click after that
CA.RAID_GUESTS = 10          -- at most that many of them at once in a raid opened to them
CA.ACCEPT_WAIT = 0.3         -- the game's window is up by then (it opens after or before our own event)
CA.GUEST_SEC = 900           -- ... and still in our group by then, he is a member like any other
CA.WISH_SEC = 150            -- nobody sees that enemy yet: the request waits that long for a witness (past
                             -- the second telling of the first one, LayerGate AGAIN_SEC and its way here)

CA.STEP_SEC = 8              -- a battle: many allies are there, and one alone invites at once: the next is
                             -- asked after that
CA.TRIES_MAX = 6             -- ... and as many of them per click

CA.calls = {}                -- calls heard, oldest first
CA.seq = 0
CA.own = {}                  -- kind -> GetTime() of our own horn
CA.askedAt = {}              -- player -> when we asked him
CA.guests = {}               -- player -> when we invited him to our layer
CA.guestSeen = {}            -- player -> he did come
CA.helpers = {}              -- player -> { at, mate }: came by our call for help
CA.stats = { read = 0, dropped = 0, invited = 0,
    -- (A "Join" for a layer, for /ov network: as the one who asks, then as the ally asked.)
    asked = 0, moved = 0, same = 0, stuck = 0, no = 0, offline = 0, silent = 0, nobody = 0,
    gone = 0, lend = 0, busy = 0, group = 0 }
CA.LATER_SEC = 60            -- clicked while in a group: asked by itself if the group is left within that
CA.REFUSALS_MAX = 10         -- "I cannot" told in a minute, at most

local function Tell(text)
    if text and Overlord.PrintNotification then Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. text) end
end

local function InInstance()
    if Overlord.InstanceSuspended then return true end
    if not IsInInstance then return false end
    local ok, inside = pcall(IsInInstance)
    return ok and inside and true or false
end

-- The key and the clean name of a player, as the PvP Groups list keeps them (one count of
-- invitations for both); nil for what is not a player's name.
local function Key(name)
    local GF = Overlord.GroupFinder
    if not GF or type(name) ~= "string" then return nil end
    return GF:SenderKey(name)
end

-- A name as a chat line shows it.
local function Shown(name)
    local _, canon = Key(name)
    return ((canon or tostring(name or "")):gsub("[|%c]", ""))
end

local function Link(action, id, text)
    return "|cFF71D5FF|Haddon:Overlord:call:" .. action .. ":" .. id .. "|h[" .. text .. "]|h|r"
end

-- Does the request look for any ally on that layer: who sees an enemy (w), who fights there (b)?
local function Roams(call) return call.kind == "w" or call.kind == "b" end

-- A horn, or the line of a capture (k, z, w) or a battle (b)?
local function IsHorn(call) return call.kind == "g" or call.kind == "f" end

-- How long a horn or a call for help is answered.
local function Life(kind) return kind == "h" and CA.HELP_SEC or CA.CALL_SEC end

local function LiveSite(key)
    local OP = Overlord.Outpost
    return type(key) == "string" and key ~= "" and OP and OP.GetSite and OP:GetSite(key) or nil
end

-- ---------------------------------------------------------------------------
-- Calls heard (the links of this session)
-- ---------------------------------------------------------------------------

function CA:CanAnswer(name)
    local sync = Overlord.Sync
    if type(name) ~= "string" or name:find("^BNet%-") or name:find("^Bridge%-") then return false end
    if not (sync and sync.IsValidWhisperTarget and sync:IsValidWhisperTarget(name)) then return false end
    if not (EventRegistry and EventRegistry.RegisterCallback) then return false end
    return not (sync.IsSenderLocalPlayer and sync:IsSenderLocalPlayer(name))
end

function CA:AddCall(call)
    self.seq = self.seq + 1
    call.id, call.at = self.seq, GetTime()
    self.calls[#self.calls + 1] = call
    if IsHorn(call) and Overlord.ToolsUI then Overlord.ToolsUI:Refresh() end
    -- (Out first: what is over, then the oldest assault line. A horn lives longer.)
    while #self.calls > self.CALLS_MAX do
        local out = 1
        for i, other in ipairs(self.calls) do
            if not self:CallIsLive(other) then out = i break end
            if not IsHorn(other) and IsHorn(self.calls[out]) then out = i end
        end
        table.remove(self.calls, out)
    end
    return call
end

function CA:CallIsLive(call)
    if not call or GetTime() - call.at >= ((IsHorn(call) or call.kind == "h") and Life(call.kind) or self.SITE_SEC) then return false end
    if call.kind ~= "k" then return true end
    -- (An assault is over once the site is taken or the attack is off.)
    local st = Overlord.Outpost:GetState(call.place.site)
    return st ~= nil and st.status == "in_progress"
end

function CA:FindCall(id)
    id = tonumber(id)
    for _, call in ipairs(self.calls) do if call.id == id then return call end end
end

-- The newest call still open: what the keys and /ov join answer. coming: horns only.
-- help: the keys, which answer a call for help too.
-- (Answered already, a horn gives way to an older one still waiting for us.)
function CA:LatestCall(coming, help)
    self:RestoreHorns()
    local answered = nil
    for i = #self.calls, 1, -1 do
        local call = self.calls[i]
        -- (z, w and b: a capture's or a battle's line is answered by its own link only, never by the key.)
        if self:CallIsLive(call) and (IsHorn(call) or (help and call.kind == "h" and not (coming and call.comingSent)) or (call.kind == "k" and not call.gate and not coming)) then
            if not (coming and call.comingSent) then return call end
            answered = answered or call
        end
    end
    return answered
end

-- The horns heard, kept with the character: a /reload must not silence a caller still waiting.
function CA:SaveHorn(call)
    if type(OverlordCharDB) ~= "table" then return end
    if type(OverlordCharDB.hornHeard) ~= "table" then OverlordCharDB.hornHeard = {} end
    OverlordCharDB.hornHeard[call.kind] = { name = call.name, place = call.place, coming = call.comingSent,
        at = GetServerTime() - math.floor(GetTime() - call.at) }
end

function CA:RestoreHorns()
    if self._hornsRestored or InInstance() or type(OverlordCharDB) ~= "table" then return end
    self._hornsRestored = true
    local heard = type(OverlordCharDB.hornHeard) == "table" and OverlordCharDB.hornHeard or {}
    for _, kind in ipairs({ "f", "g" }) do
        local row = heard[kind]
        local age = type(row) == "table" and GetServerTime() - (tonumber(row.at) or 0) or -1
        if age >= 0 and age < self.CALL_SEC and type(row.place) == "table" and self:CanAnswer(row.name) then
            self.seq = self.seq + 1
            table.insert(self.calls, 1, { id = self.seq, at = GetTime() - age, kind = kind, name = row.name,
                place = row.place, comingSent = row.coming })
        end
    end
end

-- The horn the Tools flap offers to answer: the call, its caller's name, the seconds it has left.
function CA:OpenHorn()
    local call = self:LatestCall(true)
    if call then return call, Shown(call.name), self.CALL_SEC - (GetTime() - call.at) end
end

-- The links a horn's chat line ends with; "" when its caller cannot be answered.
-- age: seconds since he sounded it.
function CA:HornLinks(kind, sender, place, age)
    if InInstance() or not self:CanAnswer(sender) then return "" end
    self:RestoreHorns()
    local call = self:AddCall({ kind = kind, name = sender, place = place })
    call.at = call.at - (age or 0)
    self:SaveHorn(call)
    return " " .. Link("c", call.id, L.CALL_COMING_LINK) .. " " .. Link("j", call.id, L.CALL_JOIN_LINK)
end

-- The links of a call for help (HelpCall.lua), and its call; "" and nil when its caller cannot be
-- answered. zone: his zone's map. age: seconds since he said it. join: a Join leads to his layer.
function CA:HelpLinks(name, zone, place, age, join)
    if InInstance() or not self:CanAnswer(name) then return "", nil end
    local call = self:AddCall({ kind = "h", name = name, zone = zone, place = place, join = join })
    call.at = call.at - age
    return " " .. Link("c", call.id, L.CALL_COMING_LINK) .. (join and " " .. Link("j", call.id, L.CALL_JOIN_LINK) or ""), call
end

-- The link of an assault by our faction on a keep or an outpost: the player taking it is asked.
function CA:SiteLink(siteKey, name)
    if InInstance() or not LiveSite(siteKey) or not self:CanAnswer(name) then return "" end
    local call = self:AddCall({ kind = "k", name = name, place = { site = siteKey } })
    return " " .. Link("j", call.id, L.CALL_JOIN_LINK)
end

-- The call of a capture (LayerGate place "z.<point>" or "o.<site>") by an ally or an enemy; nil when
-- nobody could be asked. One call per place and capturer: whoever was asked already stays known.
function CA:PlaceCall(place, name, enemy)
    local gate = Overlord.LayerGate
    local kind, id = nil, nil
    if gate then kind, id = gate:Split(place) end
    local _, canon = Key(name)
    if not kind or not canon or InInstance() then return nil end
    if enemy then
        if not (EventRegistry and EventRegistry.RegisterCallback) then return nil end
    elseif not self:CanAnswer(canon) then
        return nil
    end
    local word = enemy and "w" or (kind == "z" and "z" or "k")
    for i, call in ipairs(self.calls) do
        if call.gate == place and call.kind == word and call.name == canon and self:CallIsLive(call) then
            call.at = GetTime()
            table.insert(self.calls, table.remove(self.calls, i))
            return call
        end
    end
    return self:AddCall({ kind = word, name = canon, gate = place, place = kind == "z" and { zoneId = id } or { site = id } })
end

function CA:PlaceLink(place, name, enemy)
    local call = self:PlaceCall(place, name, enemy)
    return call and " " .. Link("j", call.id, L.CALL_JOIN_LINK) or ""
end

-- The call of a battle or of a guild's rampage. key: a front id or "#<map>"; guild: an allied guild
-- on a rampage there, its members are asked first.
function CA:FightCall(key, guild)
    if InInstance() or not (EventRegistry and EventRegistry.RegisterCallback) then return nil end
    local place, call = "b." .. key, nil
    for _, other in ipairs(self.calls) do
        if other.gate == place and other.guild == guild and self:CallIsLive(other) then call = other end
    end
    if call then
        call.at = GetTime()
        return call
    end
    return self:AddCall({ kind = "b", name = Overlord.LayerGate:PlaceLabel(place), gate = place, guild = guild, fight = key })
end

function CA:FightLink(key, guild)
    local call = self:FightCall(key, guild)
    return call and " " .. Link("j", call.id, L.CALL_JOIN_LINK) or ""
end

-- ---------------------------------------------------------------------------
-- Answering
-- ---------------------------------------------------------------------------

function CA:ShowPlace(call)
    local markers, place = Overlord.MapMarkers, call.place
    if not markers or not place then return false end
    local opts = { noToggle = true, silent = true }
    if place.site then
        local site = LiveSite(place.site)
        return site and markers.SetUserWaypointForOutpostSite and markers:SetUserWaypointForOutpostSite(site, opts) or false
    elseif place.mapID then
        return markers.SetUserWaypointAt and markers:SetUserWaypointAt(place.mapID, place.x, place.y) or false
    elseif place.zoneId then
        if not (Overlord.Fronts and Overlord.Fronts.GetZone) then return false end
        local zone, front = Overlord.Fronts:GetZone(place.zoneId, place.frontId)
        return zone and markers.SetUserWaypointForFrontZone
            and markers:SetUserWaypointForFrontZone(zone, front and front.id or place.frontId, opts) or false
    end
    return false
end

-- first: the player did not just whisper us, so he may be offline (the game's "no player named"
-- line is then hidden, as for every whisper of the addon).
function CA:Whisper(target, msg, first)
    local sync = Overlord.Sync
    if InInstance() or not sync or not sync.SendAddonChecked then return false end
    if not (sync.IsValidWhisperTarget and sync:IsValidWhisperTarget(target)) then return false end
    if first and sync._RememberRecentAddonWhisper then sync:_RememberRecentAddonWhisper(target, GetTime()) end
    local called, ok = pcall(sync.SendAddonChecked, sync, msg, "WHISPER", target, self.PREFIX)
    return called and ok == true
end

-- A whisper nobody clicked for: none for a minute after the server refused one.
function CA:TellGroup(msg)
    local sync = Overlord.Sync
    if InInstance() or not sync or not sync.SendAddonChecked or not IsInGroup() then return false end
    local called, ok = pcall(sync.SendAddonChecked, sync, msg, IsInRaid() and "RAID" or "PARTY", nil, self.PREFIX)
    return called and ok == true
end

function CA:Answer(target, msg, first)
    local now = GetTime()
    if self._heldUntil and now < self._heldUntil then return false end
    if self:Whisper(target, msg, first) then return true end
    self._heldUntil = now + self.REFUSED_HOLD
    return false
end

function CA.Ignored(name)
    if not (C_FriendList and C_FriendList.IsIgnored) then return false end
    local ok, yes = pcall(C_FriendList.IsIgnored, name)
    return ok and yes == true
end

-- 3.0.1: a player who asks for our layer and cannot have it is told so at once (three bytes; an older
-- version drops them unread): he asks the next ally instead of waiting for us in silence. why: counted
-- here, never told.
function CA:Refuse(name, why)
    local now, row = GetTime(), self.refusals
    self.stats[why] = self.stats[why] + 1
    if not row or now - row.at >= 60 then
        row = { at = now, n = 0 }
        self.refusals = row
    end
    if row.n >= self.REFUSALS_MAX then return false end
    row.n = row.n + 1
    return self:Answer(name, "R:n")
end

-- A call to answer, or the reason why not, said once.
function CA:Open(call)
    if InInstance() then Tell(L.DISABLED_IN_INSTANCE) return nil end
    if not call then Tell(L.CALL_NONE) return nil end
    if not self:CallIsLive(call) then Tell(L.CALL_ENDED) return nil end
    return call
end

function CA:Coming(call)
    call = self:Open(call)
    if not call or not (IsHorn(call) or call.kind == "h") then return false end
    local marked = self:ShowPlace(call)
    if call.comingSent then return true end
    if not self:Whisper(call.name, "C:" .. call.kind, true) then
        Tell(string.format(L.CALL_NO_ANSWER, Shown(call.name)))
        return false
    end
    call.comingSent = true
    if IsHorn(call) then self:SaveHorn(call) end
    if Overlord.ToolsUI then Overlord.ToolsUI:Refresh() end
    Tell(string.format(L.CALL_COMING_SENT, Shown(call.name)) .. (marked and " " .. L.CALL_PLACE_MARKED or ""))
    return true
end

function CA:Grouped()
    local GF = Overlord.GroupFinder
    return GF and GF.IsGrouped and GF:IsGrouped() or false
end

function CA:Join(call)
    call = self:Open(call)
    if not call then return false end
    if self:Grouped() then
        self:ShowPlace(call)
        -- (Said only where a layer is what he looks for; and not when he is on it already.)
        local key = call.kind == "w" and Key(call.name) or nil
        if key and Overlord.LayerGate and Overlord.LayerGate:Sees(key) then
            Tell(string.format(L.GATE_ON_YOUR_LAYER, Shown(call.name)))
        elseif (call.kind == "z" or Roams(call)) and not self:IsGoing(call) then
            self.later = { call = call, at = GetTime() }
            Tell(L.GATE_LATER)
        else
            Tell(L.CALL_GROUPED)
        end
        return false
    end
    if call.kind == "h" then
        if not call.join then return self:Coming(call) end
        -- (From another zone the border would pass for the move to his layer.)
        if Overlord.GuildKillAlert:GetLocalMapRef() ~= "#" .. call.zone then Tell(L.CALLHELP_FAR) return false end
    end
    call.leaders, call.refused, call.why, call.clicks = nil, nil, nil, nil
    if Roams(call) then
        call.tries, call.silent = 0, nil
        -- (A new click searches anew, unless the same search is still on.)
        if not (self.wish and self.wish.call == call) then call.wishedAt = nil end
        return self:JoinEnemy(call)
    end
    self:ShowPlace(call)
    return self:Ask(call, call.name, "J:" .. call.kind .. (call.kind == "k" and ":" .. call.place.site
        or call.kind == "z" and ":" .. call.place.zoneId or ""))
end

-- In the group of an ally asked for that same place: the move is on its way.
function CA:IsGoing(call)
    local follow = Overlord.LayerGate and Overlord.LayerGate.follow
    local host = follow and follow.joined and follow.host
    return host ~= nil and host ~= false and host.leave == true and host.place == call.gate
end

-- LayerGate, GROUP_LEFT: the click made while in that group leaves now.
function CA:OnGroupLeft()
    local later = self.later
    if not later then return end
    C_Timer.After(1, function()
        if self.later ~= later then return end
        self.later = nil
        if GetTime() - later.at > self.LATER_SEC + 1 or InInstance() or self:Grouped() or self.ask or self.wish
            or not self:CallIsLive(later.call) then return end
        -- (Moved there meanwhile.)
        local reached = Overlord.LayerGate and Overlord.LayerGate.reached
        if reached and reached.place == later.call.gate and reached.at >= later.at then return end
        self:Join(later.call)
    end)
end

-- The request itself. sent: the line that says it left, instead of the usual one. The newest click
-- is the one that counts: it takes the place of a request still waiting for its answer.
-- sent false: nothing said (the third ally asked for one battle is no news).
function CA:Ask(call, name, msg, sent)
    local key, now = Key(name), GetTime()
    if not key then return false end
    if self.askedAt[key] and now - self.askedAt[key] < self.ASK_GAP then
        Tell(string.format(L.CALL_JOIN_SENT, Shown(name)))
        return false
    end
    if not self:Whisper(name, msg, true) then
        -- (Said once per click; a battle's kills wake the search again and again: not for a moment.)
        if not call.refused then Tell(string.format(L.CALL_NO_ANSWER, Shown(name))) end
        call.refused = now
        return false
    end
    for other, at in pairs(self.askedAt) do if now - at >= self.CALL_SEC then self.askedAt[other] = nil end end
    self.askedAt[key], call.refused = now, nil
    local ask = { key = key, name = name, call = call }
    self.ask = ask
    self.wish = nil
    if call.kind == "z" or Roams(call) then self.stats.asked = self.stats.asked + 1 end
    if Overlord.LayerGate then Overlord.LayerGate:Follow(Shown(name), key, call.kind == "z" or Roams(call),
        call.kind == "w" and Key(call.name) or nil, call.gate) end
    if sent ~= false then Tell(sent or string.format(L.CALL_JOIN_SENT, Shown(name))) end
    -- (Another ally is known to see that enemy: this one is given less time.)
    local quick = call.kind == "b" or (call.kind == "w" and Overlord.LayerGate:WitnessFor(call.gate, call.name, call.asked) ~= nil)
    self:AwaitAnswer(ask, quick and self.STEP_SEC or self.ANSWER_SEC)
    return true
end

-- Nothing seen by then: another ally is asked, or the player is told.
function CA:AwaitAnswer(ask, sec)
    local token = {}
    ask.token = token
    C_Timer.After(sec, function()
        if self.ask ~= ask or ask.token ~= token then return end
        self.ask = nil
        if InInstance() or self:Grouped() then return end
        -- (Another ally may see that enemy too.)
        if not ask.clicks then self.stats.silent = self.stats.silent + 1 end
        if Roams(ask.call) and self:CallIsLive(ask.call) then
            if not ask.clicks then ask.call.silent = ask.leaderName or ask.name end
            return self:JoinEnemy(ask.call)
        end
        Tell(string.format(L.CALL_NO_ANSWER, Shown(ask.leaderName or ask.name)))
    end)
end

-- The ally asked cannot take us there (he says so), or is not online (the game says so): the next one
-- is asked at once; nobody left, the player is told.
function CA:OnCannot(ask, text, stat)
    if self.ask ~= ask then return end
    self.ask = nil
    self.askedAt[ask.key] = nil      -- (Answered: the next click may ask him for something else.)
    self.stats[stat] = self.stats[stat] + 1
    if InInstance() or self:Grouped() then return end
    local call = ask.call
    call.why = string.format(text, Shown(ask.leaderName or ask.name))
    if Roams(call) and self:CallIsLive(call) then return self:JoinEnemy(call) end
    Tell(call.why)
    call.why = nil
end

-- SyncAux, from inside a chat filter: nothing is sent nor said there.
function CA:NoteOffline(name)
    local ask, key = self.ask, Key(name)
    if not ask or not key or (key ~= ask.key and key ~= ask.leader) or ask.offline then return end
    ask.offline = true
    C_Timer.After(0, function() self:OnCannot(ask, L.GATE_OFFLINE, "offline") end)
end

-- The ally we asked cannot invite, and sent our request to one who can (his leader, or an assistant):
-- that player needs the time to see it and click. Said once per click of ours and per player (a whole
-- raid may be fighting there). Only a request for a layer, or to help, is passed on so.
function CA:OnPassedOn(ask, leader)
    local key, canon = Key(leader)
    local call, sync = ask.call, Overlord.Sync
    if ask.leader or not key or key == ask.key or not (call.kind == "z" or call.kind == "h" or Roams(call)) or self:Grouped()
        or (sync.IsSenderLocalPlayer and sync:IsSenderLocalPlayer(canon))
        or (sync.IsDeniedKillContributor and sync:IsDeniedKillContributor(canon)) then return end
    ask.leader = key
    -- (His invitation is the one we asked for: the group is left once moved, but by who came to help.)
    if Overlord.LayerGate then Overlord.LayerGate:Follow(Shown(canon), key, call.kind ~= "h",
        call.kind == "w" and Key(call.name) or nil, call.gate, ask.name) end
    call.leaders = call.leaders or {}
    if call.leaders[key] then return end
    call.leaders[key] = true
    ask.leaderName = canon
    Tell(string.format(L.GATE_PASSED_ON, Shown(canon)))
    self:AwaitAnswer(ask, self.ANSWER_SEC)
end

-- An enemy captures: we want to be on HIS layer. We see him ourselves: we are. Else an ally who
-- sees him is asked, one after the other; nobody known yet: the request waits for the first one.
-- A battle: the same, with an ally who fights there. One click names the first ally asked, no other.
function CA:JoinEnemy(call)
    local fight = call.kind == "b"
    local gate, enemy = Overlord.LayerGate, fight and call.name or Shown(call.name)
    local ASKED, SEARCH, NOBODY = L.GATE_ASKED, L.GATE_SEARCH, L.GATE_NOBODY
    if fight then ASKED, SEARCH, NOBODY = L.GATE_FIGHT_ASKED, L.GATE_FIGHT_SEARCH, L.GATE_FIGHT_NOBODY end
    if not gate or (self.ask and self.ask.call == call) then return false end
    self:ShowPlace(call)
    if not fight and gate:Sees((Key(call.name))) then
        self.wish = nil
        Tell(string.format(L.GATE_ON_YOUR_LAYER, enemy))
        return true
    end
    call.asked = call.asked or {}
    -- (A battle has no guild but a rampage's: its name is a place, never a guild to look for.)
    local who = call.name
    if fight then who = call.guild end
    if (call.tries or 0) >= self.TRIES_MAX then
        self.wish = nil
        Tell(string.format(NOBODY, enemy))
        return false
    end
    local witness, ours = gate:WitnessFor(call.gate, who, call.asked, fight)
    while witness do
        local key, now = Key(witness.name), GetTime()
        call.asked[witness.key] = now
        if key and self.askedAt[key] and now - self.askedAt[key] < self.ASK_GAP then
            -- (Asked a moment ago for another capture he sees: one request, one layer, both places.
            -- He said no already: the next one.)
            if self.ask and self.ask.key == key then
                self.ask.call, self.wish = call, nil
                gate:Follow(Shown(witness.name), key, true, call.kind == "w" and Key(call.name) or nil, call.gate)
                Tell(string.format(ASKED, witness.name, enemy))
                return true
            end
        elseif key and self:CanAnswer(witness.name) then
            local first = (call.tries or 0) == 0
            call.tries = (call.tries or 0) + 1
            if self:Ask(call, witness.name, fight and "J:b:" .. call.fight or "J:w:" .. call.gate .. ":" .. enemy,
                first and string.format(ASKED, witness.name, enemy)
                    .. (fight and not gate:AtPlace(call.gate) and " " .. L.GATE_FIGHT_TRAVEL or "")) then return true end
            -- (The game refused the whisper, and would refuse the next one: said once, he stays to be asked.)
            call.asked[witness.key], call.tries = nil, call.tries - 1
            return false
        end
        witness, ours = gate:WitnessFor(call.gate, who, call.asked, fight)
    end
    -- (Nobody left to ask but an ally on our own layer: we are there.)
    if ours then
        self.wish = nil
        Tell(L.GATE_FIGHT_OURS)
        return true
    end
    if self.wish and self.wish.call == call then
        Tell(string.format(SEARCH, enemy))
        return true
    end
    -- (Searched for once already, and everybody asked: said, never a loop.)
    if call.wishedAt and GetTime() - call.wishedAt < self.WISH_SEC then
        -- (The search announced goes on until its own end, which says it.)
        if call.wish and not call.wish.over then
            call.why, call.silent, self.wish = nil, nil, call.wish
            return true
        end
        Tell(string.format(NOBODY, enemy))
        return false
    end
    call.wishedAt = GetTime()
    local wish = { call = call }
    self.wish, call.wish = wish, wish
    -- (An older request still out must not take this search's place when its time is up.)
    self.ask = nil
    if call.why then
        Tell(call.why .. " " .. L.GATE_STILL)
    elseif (call.tries or 0) == 0 then
        Tell(string.format(SEARCH, enemy))
    elseif call.silent then
        Tell(string.format(L.CALL_NO_ANSWER, Shown(call.silent)))
    end
    call.silent, call.why = nil, nil
    C_Timer.After(self.WISH_SEC, function()
        wish.over = true
        if self.wish ~= wish then return end
        self.wish = nil
        if InInstance() or self:Grouped() then return end
        self.stats.nobody = self.stats.nobody + 1
        if fight or (call.tries or 0) > 0 then Tell(string.format(NOBODY, enemy)) return end
        -- (Nobody was ever known there: nothing can take us to that layer, and it is said so; what
        -- that enemy can still do alone is true of a front's points only, ZoneDefense.)
        local kind, id = gate:Split(call.gate)
        local zone = kind == "z" and Overlord.Zones and Overlord.Zones:GetZone(id)
        Tell(string.format(L.GATE_NO_ALLY, enemy) .. (zone and not zone.isCapital and " " .. L.GATE_NO_ALLY_POINT or ""))
    end)
    return true
end

-- LayerGate: an ally says he sees the capturer of this place.
function CA:OnWitness(place)
    local wish = self.wish
    if not wish or InInstance() or self:Grouped() or not self:CallIsLive(wish.call) then return end
    if wish.call.gate ~= place then
        -- (3.0.1: that enemy went on to another point: he is who we look for, wherever he is.)
        local row = wish.call.kind == "w" and Overlord.LayerGate:EnemyRow(place) or nil
        if not row or row.key ~= Key(wish.call.name) then return end
        local kind, id = Overlord.LayerGate:Split(place)
        wish.call.gate, wish.call.place = place, kind == "z" and { zoneId = id } or { site = id }
    end
    if wish.call.refused and GetTime() - wish.call.refused < 5 then return end
    local who = wish.call.name
    if wish.call.kind == "b" then who = wish.call.guild end
    local witness, ours = Overlord.LayerGate:WitnessFor(place, who, wish.call.asked)
    if not witness and not ours then return end
    self:JoinEnemy(wish.call)
end

-- ---------------------------------------------------------------------------
-- The Join buttons of Recent activity and of the Layers window
-- ---------------------------------------------------------------------------

-- What the button of that place shows, and how many allies were heard there. nil: no button; ready: a
-- click asks; asking, moving: a request is out, or we are in the group; none: nobody known to ask;
-- grouped: in a group of ours; here, ours: already there. (Read at every paint: sends nothing.)
function CA:FightState(key)
    local gate = Overlord.LayerGate
    if not gate or type(key) ~= "string" or InInstance() then return nil end
    local place, asked = "b." .. key, nil
    for _, call in ipairs(self.calls) do
        if call.gate == place and not call.guild and self:CallIsLive(call) then asked = call.asked end
    end
    local any, ours, count = gate:JoinView(key, asked)
    local follow, ask, wish = gate.follow, self.ask, self.wish
    local host = follow and follow.joined and follow.host
    if host and host.leave and host.place == place and self:Grouped() then return "moving", count end
    if (ask and ask.call.gate == place) or (wish and wish.call.gate == place) then return "asking", count end
    if gate:InFight(key) and GetTime() - gate.ownKill.at <= gate.HERE_SEC then return "here", count end
    -- (Just moved there by a Join, no kill made yet.)
    local reached = gate.reached
    if reached and reached.place == place and GetTime() - reached.at <= gate.KILL_SEC and gate:AtPlace(place) then return "here", count end
    if not any then return ours and "ours" or "none", count end
    return self:Grouped() and "grouped" or "ready", count
end

-- The button of a row (Recent activity, Layers window). The call is made here, never while painting (CALLS_MAX).
function CA:JoinFight(key)
    local now, state = GetTime(), self:FightState(key)
    if state ~= "ready" and state ~= "grouped" then return false end
    if now - (self._fightClickAt or -1e9) < 1 or not Overlord.LayerGate:Split("b." .. key) then return false end
    self._fightClickAt = now
    local call = self:FightCall(key)
    local sent = call ~= nil and self:Join(call)     -- (grouped: Join says so)
    self:WatchFight()
    return sent
end

-- While a request is out: one look a second, both windows repainted when it changes. Ends with it.
function CA:WatchFight()
    if self._watchingFight then return end
    self._watchingFight = true
    local wasAsk, wasWish = nil, nil
    local function paint()
        if Overlord.Popups and Overlord.Popups.RefreshFeaturedFrontActivity then pcall(Overlord.Popups.RefreshFeaturedFrontActivity, Overlord.Popups) end
        if Overlord.LayerJumper then pcall(Overlord.LayerJumper.RefreshUI, Overlord.LayerJumper) end
    end
    local function look()
        if self.ask ~= wasAsk or self.wish ~= wasWish then
            wasAsk, wasWish = self.ask, self.wish
            paint()
        end
        if (self.ask or self.wish) and not InInstance() then C_Timer.After(1, look) return end
        self._watchingFight = nil
        C_Timer.After(2, paint)     -- (invited: the request is over a moment before we are in the group)
    end
    look()
end

-- ---------------------------------------------------------------------------
-- Being answered
-- ---------------------------------------------------------------------------

-- (Kept with the character: a /reload must not deafen the caller for the rest of his ten minutes.)
function CA:NoteOwnCall(kind)
    local own = { at = GetTime(), coming = {}, count = 0, names = {}, sent = {} }
    self.own[kind] = own
    -- (A call for help leaves a horn under way as it is.)
    if kind ~= "h" then self.invitedAt, self.forwarded, self.told, self._fullSaidAt = nil, nil, nil, nil end
    if type(OverlordCharDB) == "table" then
        if type(OverlordCharDB.hornAt) ~= "table" then OverlordCharDB.hornAt = {} end
        OverlordCharDB.hornAt[kind] = GetServerTime()
        -- (The list itself: those who answer are written into it.)
        if type(OverlordCharDB.hornComing) ~= "table" then OverlordCharDB.hornComing = {} end
        OverlordCharDB.hornComing[kind] = own.names
    end
end

function CA:OwnCall(kind)
    if not self._restored and type(OverlordCharDB) == "table" then
        self._restored = true
        for saved, at in pairs(type(OverlordCharDB.hornAt) == "table" and OverlordCharDB.hornAt or {}) do
            local age = GetServerTime() - (tonumber(at) or 0)
            if not self.own[saved] and age >= 0 and age < Life(saved) then
                local coming = type(OverlordCharDB.hornComing) == "table" and OverlordCharDB.hornComing[saved]
                local own = { at = GetTime() - age, coming = {}, count = 0, sent = {},
                    names = type(coming) == "table" and coming or {} }
                for i = #own.names, 1, -1 do
                    local key = Key(own.names[i])
                    if key and i <= self.SENDER_MAX then own.coming[key] = true else table.remove(own.names, i) end
                end
                own.count = #own.names
                self.own[saved] = own
            end
        end
    end
    local own = self.own[kind]
    return own and GetTime() - own.at < Life(kind) and own or nil
end

function CA:TakeIntake(now)
    local tokens = math.min(self.INTAKE_BURST,
        (self._tokens or self.INTAKE_BURST) + (now - (self._tokensAt or now)) * self.INTAKE_RATE)
    self._tokensAt = now
    if tokens < 1 then
        self._tokens = tokens
        return false
    end
    self._tokens = tokens - 1
    return true
end

-- Does this player ask again at once? Each kind of request counts apart ("on my way", then "join").
function CA:AskedJustNow(word, key, now)
    if now - (self._heardAt or 0) >= self.SENDER_GAP then self.heard, self._heardAt = {}, now end
    if self.heard[word .. key] then return true end
    self.heard[word .. key] = true
    return false
end

-- Who comes: the first three by name, then only how many, less and less often.
local COUNT_LINES = { [5] = true, [10] = true, [20] = true, [40] = true, [80] = true, [160] = true, [320] = true }
function CA:OnComing(kind, sender)
    local own, key = self:OwnCall(kind), Key(sender)
    if not own or not key or own.coming[key] or own.count >= self.SENDER_MAX then return end
    own.coming[key] = true
    own.count = own.count + 1
    own.names[#own.names + 1] = sender
    if Overlord.ToolsUI then Overlord.ToolsUI:Refresh() end
    if own.count <= 3 then
        Tell(string.format(L.CALL_COMING_ONE, Shown(sender)))
    elseif COUNT_LINES[own.count] then
        Tell(string.format(L.CALL_COMING_COUNT, own.count))
    end
end

-- Are we taking this site right now, by our own presence?
function CA:TakingSite(siteKey)
    if not LiveSite(siteKey) then return false end
    local st = Overlord.Outpost:GetState(siteKey)
    return st ~= nil and st.holdAuthorityLocal == true and st.isHolding == true
        and st.ownerFaction == Overlord.PlayerFaction
end

local function MayInvite()
    local GF = Overlord.GroupFinder
    if not GF then return false end
    if GF:CanLead() then return true end
    return GF:IsRaid() and UnitIsGroupAssistant and UnitIsGroupAssistant("player") and true or false
end

CA.MayInvite = MayInvite

-- Whoever has reached our group has come: off the list for good, even if he leaves or is removed.
function CA:NoteArrivals()
    local sync = Overlord.Sync
    if not sync.IsGroupMember then return end
    for _, kind in ipairs({ "g", "f", "h" }) do
        local names = (self:OwnCall(kind) or {}).names or {}
        for i = #names, 1, -1 do
            if sync:IsGroupMember(names[i]) then table.remove(names, i) end
        end
    end
end

-- Those who told us they come and are not here yet, first come first, over both horns:
-- { name, key, asked }. asked: an invitation is with them, or they let ROW_TRIES of them pass.
-- Second value: how many the row's click can invite now.
function CA:Arriving()
    self:NoteArrivals()
    local list, seen, open, sync, GF = {}, {}, 0, Overlord.Sync, Overlord.GroupFinder
    if GF then GF:PruneOutstanding(GetTime()) end
    for _, kind in ipairs({ "g", "f" }) do
        local own = self:OwnCall(kind)
        for _, name in ipairs(own and own.names or {}) do
            local key, canon = Key(name)
            if key and not seen[key] and not (sync.IsDeniedKillContributor and sync:IsDeniedKillContributor(canon)) then
                seen[key] = true
                local at = self.invitedAt and self.invitedAt[key]
                local row = { name = name, key = key, own = own }
                row.asked = at ~= nil and GetTime() - at < self.ASKED_SEC or (own.sent[key] or 0) >= self.ROW_TRIES
                    or GF ~= nil and GF.outstanding[key] ~= nil
                if not row.asked then open = open + 1 end
                list[#list + 1] = row
            end
        end
    end
    if open > 0 and (not MayInvite() or GF:IsRaid() and not self:HasRoom()) then open = 0 end
    return list, open
end

-- One click (the horn's row of the Tools flap): all of them, spaced as every invitation of ours.
-- Beyond the free places they are kept for the raid, which is offered. False: nobody, or not ours
-- to invite.
function CA:InviteComing()
    if InInstance() or not MayInvite() then return false end
    local list = self:Arriving()
    if not list[1] then return false end
    local full = false
    for _, row in ipairs(list) do
        if not row.asked then
            if not full and self:HasRoom() then
                if self:Invite(row.name, true) then row.own.sent[row.key] = (row.own.sent[row.key] or 0) + 1 end
            elseif not Overlord.GroupFinder:IsRaid() then
                full = true
                self:Keep(row.name, row.key)
            end
        end
    end
    if full then
        self._fullSaidAt = nil
        self:OfferRaid()
        self:WatchRoom()
    end
    if Overlord.ToolsUI then Overlord.ToolsUI:Refresh() end
    return true
end

-- Waiting for a battleground, or listed in the game's group finder? A group made now would get in the way.
local function InBattleQueue()
    if GetMaxBattlefieldID and GetBattlefieldStatus then
        for i = 1, GetMaxBattlefieldID() do
            local status = GetBattlefieldStatus(i)
            if status == "queued" or status == "confirm" then return true end
        end
    end
    return false
end
local function InQueue()
    if InBattleQueue() then return true end
    return C_LFGList and C_LFGList.HasActiveEntryInfo and C_LFGList.HasActiveEntryInfo() and true or false
end

-- The option "Lend my layer".
function CA:LendsLayer()
    local cfg = OverlordDB and OverlordDB.config
    return not (cfg and cfg.joinLayers == false)
end

-- A listing of ours takes players now (a planned one, still ahead, needs no place yet).
local function Recruits(GF) return GF.own ~= nil and not GF.Ahead(GF.own) end

-- The option "Open my raid to layers": we lead a raid, or assist in one, and whoever only wants our
-- layer comes in without our click, RAID_GUESTS at a time; he leaves by himself once moved. Not
-- while a listing of ours fills the raid: its places are for those who sign up.
function CA:HostsRaid()
    local cfg, GF, now = OverlordDB and OverlordDB.config, Overlord.GroupFinder, GetTime()
    if not (cfg and cfg.joinRaid == true) or not self:LendsLayer() or InInstance()
        or not GF or Recruits(GF) or not GF:IsRaid() or not MayInvite() then return false end
    local ok, queued = pcall(InBattleQueue)
    if ok and queued then return false end
    local count = 0
    for key, at in pairs(self.guests) do
        if now - at <= (self.guestSeen[key] and self.GUEST_SEC or 90) then count = count + 1 end
    end
    return count < self.RAID_GUESTS
end

local SIGNING = { sent = true, pending = true, invited = true, lost = true }

-- A PvP group we asked to join, still open. key: that leader's only.
function CA:SigningUp(key)
    local apply = Overlord.GroupFinder and Overlord.GroupFinder.apply
    return apply ~= nil and SIGNING[apply.status] == true and (key == nil or apply.key == key)
end

-- May a player who only wants our layer be invited without our click? Only while nobody's group
-- is disturbed: we are alone, or lead a party of such players; no horn of ours calls others, no
-- PvP group of ours, or of somebody we asked, is waiting. Or in a raid we opened to them.
function CA:HelpsLayers()
    if self:HostsRaid() then return true end
    local GF, gate = Overlord.GroupFinder, Overlord.LayerGate
    -- (On our own way to somebody's layer: his invitation may be on our screen.)
    local follow = gate and gate.follow
    if follow and not follow.joined and GetTime() - follow.at <= gate.ASKED_SEC then return false end
    if not self:LendsLayer() or not GF or Recruits(GF) or self.ask or self.wish or InInstance()
        or self:SigningUp() or self:OwnCall("g") or self:OwnCall("f") or self:OwnCall("h") then return false end
    local ok, queued = pcall(InQueue)
    if ok and queued then return false end
    if not GF:IsGrouped() then return true end
    if GF:IsRaid() or not GF:IsLeader() then return false end
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) then
            local at = self.guests[Key(Overlord:SafeGetUnitName(unit, true)) or ""]
            if not at or GetTime() - at > self.GUEST_SEC then return false end
        end
    end
    return true
end

-- Our call for help: does joining us lead to our layer, by us or by who leads our group?
-- (Nobody is taken while queued, nor in a group we only pass through for its layer.)
function CA:HelpersWait()
    local ok, queued = pcall(InQueue)
    local follow = Overlord.LayerGate and Overlord.LayerGate.follow
    return (ok and queued) or (follow and follow.joined and follow.host and follow.host.leave) or false
end
function CA:TakesHelpers()
    if self:HelpersWait() then return false end
    if MayInvite() then return self:LeadsHere() and (self:HasRoom() or not Overlord.GroupFinder:IsRaid()) end
    local leader, runs = self:WhoInvites()
    return leader ~= nil and runs and self:LeaderNear()
end

-- The guests, kept with the character: a /reload does not make them members we chose.
function CA:SaveGuests()
    if type(OverlordCharDB) ~= "table" then return end
    local saved = nil
    for key, at in pairs(self.guests) do
        saved = saved or {}
        saved[key] = GetServerTime() - math.floor(GetTime() - at)
    end
    OverlordCharDB.layerGuests = saved
end

function CA:RestoreGuests()
    local saved, sync = type(OverlordCharDB) == "table" and OverlordCharDB.layerGuests, Overlord.Sync
    if type(saved) ~= "table" then return end
    for key, at in pairs(saved) do
        local age = GetServerTime() - (tonumber(at) or 0)
        if type(key) == "string" and not self.guests[key] and age >= 0 and sync.IsGroupMember and sync:IsGroupMember(key) then
            self.guests[key], self.guestSeen[key] = GetTime() - age, true
        end
    end
    self:SaveGuests()
end

-- Our group changed (GroupFinder OnRosterSettled). While he stays, a guest is known as such: he never
-- earns the trust of a member we chose. Gone, or never come: the next time he may be one.
function CA:OnRoster()
    self:NoteArrivals()
    for other, row in pairs(self.helpers) do if GetTime() - row.at >= self.GUEST_SEC then self.helpers[other] = nil end end
    if not next(self.guests) then return end
    local now, sync, changed = GetTime(), Overlord.Sync, false
    for key, at in pairs(self.guests) do
        if (self.guestSeen[key] or now - at <= 90) and sync.IsGroupMember and sync:IsGroupMember(key) then
            self.guestSeen[key] = true
        elseif self.guestSeen[key] or now - at > 90 then
            self.guests[key], self.guestSeen[key], changed = nil, nil, true
        end
    end
    if changed then self:SaveGuests() end
end

-- The game took us back to our former layer: the ally who had us may be asked again at once.
function CA:AskAgain(key)
    if not key then return end
    self.askedAt[key] = nil
    for _, call in ipairs(self.calls) do if call.asked then call.asked[key] = nil end end
end

function CA:NoteGuest(key, name, place)
    local now = GetTime()
    self.guests[key], self.guestSeen[key] = now, nil
    self:SaveGuests()
    C_Timer.After(95, function() self:OnRoster() end)
    -- (Said for the first one: the group that appears on screen is explained, not every passer-by.)
    if now - (self._guestSaidAt or -1e9) < self.CALL_SEC then return end
    self._guestSaidAt = now
    Tell(string.format(L.GATE_GUEST, Shown(name), Overlord.LayerGate:PlaceLabel(place)))
end

local function LeaderUnit()
    if not GetNumGroupMembers then return nil end
    local raid = Overlord.GroupFinder and Overlord.GroupFinder:IsRaid()
    for i = 1, GetNumGroupMembers() do
        local unit = (raid and "raid" or "party") .. i
        if UnitExists(unit) and UnitIsGroupLeader and UnitIsGroupLeader(unit) then return unit end
    end
end

function CA:LeaderName()
    local unit = LeaderUnit()
    if not unit then return nil end
    local _, name = Key(Overlord:SafeGetUnitName(unit, true))
    return name
end

-- Of the other faction, as far as the game says: no whisper reaches him.
local function IsEnemyUnit(unit)
    local side = unit and UnitFactionGroup and UnitFactionGroup(unit)
    return (side == "Alliance" or side == "Horde") and side ~= Overlord.PlayerFaction
end

CA.IsEnemyUnit = IsEnemyUnit

-- Who gets the request an ordinary member cannot answer himself: his leader, else (a leader without
-- Overlord sees nothing of it) an assistant who runs it. Second result: does he run Overlord?
-- (2.12.1: a mixed group's leader of the other faction hears no whisper of ours.)
function CA:WhoInvites()
    local leader, shard, enemy = self:LeaderName(), Overlord.Shard, IsEnemyUnit(LeaderUnit())
    if not enemy and (not leader or not (shard and shard.RunsOverlord) or shard:RunsOverlord(leader)) then return leader, leader ~= nil end
    if not (shard and shard.RunsOverlord) then return nil, false end
    if IsInRaid and IsInRaid() and UnitIsGroupAssistant then
        for i = 1, GetNumGroupMembers and GetNumGroupMembers() or 0 do
            local unit = "raid" .. i
            if UnitIsGroupAssistant(unit) and not IsEnemyUnit(unit) and not (UnitIsConnected and not UnitIsConnected(unit)) then
                local _, name = Key(Overlord:SafeGetUnitName(unit, true))
                if name and shard:RunsOverlord(name) then return name, true end
            end
        end
    end
    return not enemy and leader or nil, false
end

-- Does joining us lead to OUR layer? The game takes a group to its leader's: alone or leading, yes;
-- an assistant of a raid, only while the game shows him his leader.
function CA:LeadsHere()
    if Overlord.GroupFinder:CanLead() then return true end
    local unit = LeaderUnit()
    return unit ~= nil and UnitIsVisible ~= nil and UnitIsVisible(unit) and true or false
end

-- The same for a request we already have: a leader too far to be shown, on the same map, will do (a
-- raid spreads over a whole city, and the game keeps a group on its leader's layer).
local function UnitNear(unit)
    if not unit or (UnitIsConnected and not UnitIsConnected(unit)) or not (C_Map and C_Map.GetBestMapForUnit) then return false end
    local okOurs, ours = pcall(C_Map.GetBestMapForUnit, "player")
    local okHis, his = pcall(C_Map.GetBestMapForUnit, unit)
    if not okOurs or not okHis or type(ours) ~= "number" or type(his) ~= "number" then return false end
    if canaccessvalue and not (canaccessvalue(ours) and canaccessvalue(his)) then return false end
    return ours == his
end

function CA:LeaderNear()
    return self:LeadsHere() or UnitNear(LeaderUnit())
end

-- A member of our raid, by his key: seen by the game, or on our map.
local function MemberNear(key)
    for i = 1, GetNumGroupMembers and GetNumGroupMembers() or 0 do
        local unit = "raid" .. i
        if UnitExists(unit) and Key(Overlord:SafeGetUnitName(unit, true)) == key then
            return UnitIsVisible and UnitIsVisible(unit) and true or UnitNear(unit)
        end
    end
    return false
end

-- Places left, counted with those the PvP Groups list has given out: one count for both.
function CA:HasRoom()
    local GF = Overlord.GroupFinder
    GF:PruneOutstanding(GetTime())
    local used = GF:GroupSize() + GF.outstandingCount
    if GF:IsRaid() then return used < 40 end
    return used < 5
end

-- In an open raid, a player already invited twice without a click: whoever the leader removes does
-- not come back a third time by himself, his next request is a line and our click.
function CA:CameEnough(key)
    local row = self.raidTries and self.raidTries[key]
    return row ~= nil and row.count >= 2 and GetTime() - row.at < self.CALL_SEC and Overlord.GroupFinder:IsRaid()
end

-- byHand: the player clicked "Invite"; an invitation refused by mistake does not stand in the way.
function CA:Invite(name, byHand)
    local GF, key = Overlord.GroupFinder, Key(name)
    local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if not GF or not key or not invite or InInstance() or not MayInvite() then return false end
    GF:PruneOutstanding(GetTime())
    if GF.outstanding[key] then
        if not byHand then return false end
        GF.outstanding[key] = nil
        GF.outstandingCount = GF.outstandingCount - 1
    end
    if not self:HasRoom() then
        self:Full(name, key)
        return false
    end
    local _, canon = Key(name)
    self.invitedAt = self.invitedAt or {}
    for other, at in pairs(self.invitedAt) do
        if GetTime() - at >= self.CALL_SEC then self.invitedAt[other] = nil end
    end
    self.invitedAt[key] = GetTime()
    if not byHand and GF:IsRaid() then
        self.raidTries = self.raidTries or {}
        for other, row in pairs(self.raidTries) do
            if GetTime() - row.at >= self.CALL_SEC then self.raidTries[other] = nil end
        end
        local row = self.raidTries[key] or { at = GetTime(), count = 0 }
        row.count, self.raidTries[key] = row.count + 1, row
    end
    -- (call: a listing published or withdrawn in PvP Groups leaves this place counted.)
    GF.outstanding[key] = { at = GetTime(), raw = name, sent = true, call = true,
        app = { key = key, name = canon, raw = name, level = 1, manual = true } }
    GF.outstandingCount = GF.outstandingCount + 1
    self.stats.invited = self.stats.invited + 1
    -- One invitation at a time, spaced: a whole guild may answer within a second.
    local now = GetTime()
    local at = math.max(now, (self._inviteAt or 0) + self.INVITE_GAP)
    self._inviteAt = at
    C_Timer.After(at - now, function()
        if InInstance() or not MayInvite() then return end
        local sync = Overlord.Sync
        if sync.IsGroupMember and sync:IsGroupMember(name) then return end
        pcall(securecall, invite, name)
    end)
    return true
end

-- "Our group is full": once per player, TOLD_MAX players per CALL_SEC. False: not told this time.
function CA:TellFull(name, key)
    local now, told = GetTime(), self.told
    if not told or now - told.at >= self.CALL_SEC then
        told = { count = 0, at = now, names = {} }
        self.told = told
    end
    if told.names[key] or told.count >= self.TOLD_MAX then return false end
    told.names[key] = true
    told.count = told.count + 1
    -- (One at a time, spaced as the invitations: a whole guild may ask within a second. One the
    -- game refused is owed still: told at his next click.)
    local function tell()
        if not CA:Answer(name, "R:f") then told.names[key], told.count = nil, told.count - 1 end
    end
    local at = math.max(now, (self._fullAt or 0) + self.INVITE_GAP)
    self._fullAt = at
    if at > now then C_Timer.After(at - now, tell) else tell() end
    return true
end

-- Kept for the next free place, or for the raid.
function CA:Keep(name, key)
    local now = GetTime()
    self.waiting = self.waiting or {}
    for i = #self.waiting, 1, -1 do
        if self.waiting[i].key == key or now - self.waiting[i].at > self.CALL_SEC then table.remove(self.waiting, i) end
    end
    if #self.waiting < self.WAITING_MAX then
        self.waiting[#self.waiting + 1] = { name = name, key = key, at = now }
    end
end

-- No place left. Every seat taken: the player is told. Seats only held for players invited and not
-- here yet: nothing is said, one of them may free up. Either way he is kept.
function CA:Full(name, key)
    local GF = Overlord.GroupFinder
    if GF:GroupSize() >= (GF:IsRaid() and 40 or 5) then self:TellFull(name, key) end
    if GF:IsRaid() then return end
    self:Keep(name, key)
    self:OfferRaid()
    self:WatchRoom()
end

-- The leader of a full party is told once per horn that a raid would let the others in.
function CA:OfferRaid()
    local GF, now = Overlord.GroupFinder, GetTime()
    if GF:IsRaid() or not GF:IsLeader() or GF:GroupSize() < 5 then return end
    if self._fullSaidAt and now - self._fullSaidAt < self.CALL_SEC then return end
    self._fullSaidAt = now
    Tell(L.CALL_GROUP_FULL .. " " .. Link("r", 0, L.CALL_RAID_LINK))
end

-- The players waiting, first come first: as many as there are places. However the place came: an
-- invitation refused, a member gone, a raid made from any window.
function CA:FillRoom()
    local waiting, sync = self.waiting, Overlord.Sync
    if not waiting or InInstance() or not MayInvite() then return end
    while waiting[1] and self:HasRoom() do
        local row = table.remove(waiting, 1)
        local helper = self.helpers[row.key]
        -- (Nobody comes to help any more once that call is over; he may have asked again since, for
        -- a horn: that request stands.)
        if GetTime() - row.at < self.CALL_SEC and not (helper and helper.at >= row.at and not self:OwnCall("h"))
            and not (sync.IsGroupMember and sync:IsGroupMember(row.name)) then
            self:Invite(row.name)
        end
    end
    if waiting[1] then self:OfferRaid() else self.waiting = nil end
end

function CA:WatchRoom()
    if self._watching or not self.waiting then return end
    self._watching = true
    C_Timer.After(self.ROOM_CHECK, function()
        self._watching = nil
        self:FillRoom()
        if self.waiting and GetTime() - self.waiting[#self.waiting].at >= self.CALL_SEC then self.waiting = nil end
        self:WatchRoom()
    end)
end

function CA:MakeRaid()
    local GF = Overlord.GroupFinder
    if InInstance() or not GF then return false end
    if GF:IsRaid() then
        self:FillRoom()
        return true
    end
    if not GF:ConvertToRaid() then return false end
    self._fullSaidAt = nil
    -- (A server slower than this: WatchRoom sees the raid.)
    C_Timer.After(1.5, function() if GF:IsRaid() then self:FillRoom() end end)
    return true
end

-- Somebody we did not call ourselves: the player decides, from a link. where: he wants to reach
-- our layer, for the capture of that place. True: the line is there, new or not yet clicked.
function CA:Offer(name, where)
    local key, now = Key(name), GetTime()
    local may, waits = self:MayOffer(key, where)
    if not may then return waits == true end
    self.seq = self.seq + 1
    self.offers[self.seq] = { name = name, key = key, at = now, where = where }
    Tell((where and string.format(L.GATE_WANTS_IN, Shown(name), where) or string.format(L.CALL_WANTS_IN, Shown(name)))
        .. " " .. Link("i", self.seq, L.CALL_INVITE_LINK))
    return true
end

-- Is this request a new line? Not while the same one waits for our click; LINES_MAX lines in
-- CALL_SEC, PLACE_LINES_MAX of them for a layer.
function CA:MayOffer(key, where)
    if not key then return false end
    local now = GetTime()
    self.offers = self.offers or {}
    local count, places = 0, 0
    for id, row in pairs(self.offers) do
        if now - row.at >= self.CALL_SEC then
            self.offers[id] = nil
        else
            if row.key == key and row.where == where and not row.done then return false, true end
            count = count + 1
            if row.where then places = places + 1 end
        end
    end
    return count < self.LINES_MAX and not (where and places >= self.PLACE_LINES_MAX)
end

-- known: our own horn, or a guild mate on the keep we are taking. Once without a click: a player
-- removed from the group who asks again is for our own hand.
-- place: the capture or battle whose layer he wants to reach (z, w, b), nil for a horn or a keep:
-- anybody then, a guild mate too, only as HelpsLayers says. The option off: no line for a stranger.
-- help: he answers our call for help.
function CA:Receive(name, known, place, help)
    local key, canon = Key(name)
    local sync = Overlord.Sync
    if not key or (sync.IsDeniedKillContributor and sync:IsDeniedKillContributor(canon)) then return end
    if sync.IsGroupMember and sync:IsGroupMember(name) then return end
    if place and not known and not self:LendsLayer() then self:Refuse(name, "lend") return end
    -- (An ordinary member asked for a front point sends it on even then: his leader may make a raid.)
    if place and (MayInvite() or place:sub(1, 2) ~= "z.") and not self:HasRoom() then
        -- (He asked for our layer, not for our raid: told once, nothing offered to us. Places only
        -- held for players invited: nothing is said, he asks somebody else by himself.)
        local GF = Overlord.GroupFinder
        local full = GF:GroupSize() >= (GF:IsRaid() and 40 or 5)
        if not (full and self:TellFull(name, key)) then self:Refuse(name, "busy") end
        return
    end
    local own = help and self:OwnCall("h")
    if own then
        for other, row in pairs(self.helpers) do if GetTime() - row.at >= self.GUEST_SEC then self.helpers[other] = nil end end
        self.helpers[key] = { at = GetTime(), mate = self:IsGuildMate(name) }
    else
        self.helpers[key] = nil
    end
    if MayInvite() then
        local at, muted = self.invitedAt and self.invitedAt[key], Overlord.GroupFinder.muted[key]
        -- (Once without a click for each call for help.)
        local again = own and GetTime() - own.at or place and self.GUEST_AGAIN or self.CALL_SEC
        local welcome = known
        if place then welcome = self:HelpsLayers() and not self:CameEnough(key) end
        if welcome and not (at and GetTime() - at < again)
            and not (muted and muted > GetTime()) then
            if self:Invite(name) and place then self:NoteGuest(key, name, place) end
        else
            local shown = self:Offer(name, place and Overlord.LayerGate:PlaceLabel(place))
            -- (He learns that it waits for our click, or that it does not.)
            if place then
                if shown then self:Answer(name, "R:w") else self:Refuse(name, "busy") end
            end
        end
        return
    end
    -- An ordinary member cannot invite: the request goes to one who can, once per place.
    self.forwarded = self.forwarded or {}
    local now, id = GetTime(), key .. ":" .. (place or "")
    local count, places = 0, 0
    for other, row in pairs(self.forwarded) do
        if now - row.at >= self.CALL_SEC then
            self.forwarded[other] = nil
        else
            count = count + 1
            if row.place then places = places + 1 end
        end
    end
    local leader, runs = self:WhoInvites()
    -- (Nobody here is known to see it: the request is passed on all the same, and he asks elsewhere.)
    if place and not (leader and runs) then self:Refuse(name, "group") end
    if not leader then return end
    local row = self.forwarded[id]
    if not (row and row.to == leader and now - row.sent < self.PASS_AGAIN) then
        -- (He shows no more of them than that.)
        if not row and (count >= self.LINES_MAX or (place and places >= self.PLACE_LINES_MAX)) then
            if place and runs then self:Refuse(name, "group") end
            return
        end
        if not self:Answer(leader, "F:" .. canon .. (place and ":" .. place or ""), true) then return end
        self.forwarded[id] = { at = row and row.at or now, sent = now, to = leader, place = place }
    end
    -- (Said only of a player who can see it, and who leads to this layer.)
    if (place or own) and runs then
        if self:LeaderNear() then self:Answer(name, "R:l:" .. leader) elseif place then self:Refuse(name, "group") end
    end
end

-- A member of our raid was asked for our layer and passed the request on: in a raid opened to these
-- players, no click either. A member's word only: no more of them than an honest one passes on.
-- False: the usual line, and our click.
function CA:TakePassedOn(name, place, sender)
    local key, canon = Key(name)
    local from, now, sync = Key(sender), GetTime(), Overlord.Sync
    if not key or not from or not self:HostsRaid()
        or (sync.IsDeniedKillContributor and sync:IsDeniedKillContributor(canon)) then return false end
    if sync.IsGroupMember and sync:IsGroupMember(canon) then return true end
    local at, muted = self.invitedAt and self.invitedAt[key], Overlord.GroupFinder.muted[key]
    if at and now - at < self.GUEST_AGAIN then return true end
    -- (From a member near us only: whoever is elsewhere passes on the request of another layer.)
    if muted and muted > now or self:CameEnough(key) or not MemberNear(from)
        or not self:LeaderNear() then return false end
    self.passedBy = self.passedBy or {}
    for other, row in pairs(self.passedBy) do if now - row.at >= self.CALL_SEC then self.passedBy[other] = nil end end
    local row = self.passedBy[from]
    if row and row.count >= self.PLACE_LINES_MAX then return false end
    if self:Invite(canon) then
        if not row then row = { at = now, count = 0 } self.passedBy[from] = row end
        row.count = row.count + 1
        self:NoteGuest(key, canon, place)
    end
    return true
end

function CA:IsGuildMate(name)
    local lb, lane = Overlord.Leaderboard, Overlord.GuildLane
    return (lb and lb.IsLocalGuildRosterMember and lb:IsLocalGuildRosterMember(name))
        or (lane and lane.IsGuildMate and lane:IsGuildMate(name)) or false
end

function CA:OnMessage(text, channel, sender)
    -- (A mate's layer mark, the only word of this prefix said to a whole group: Core HearGroupMark.)
    if (channel == "PARTY" or channel == "RAID") and type(text) == "string" and type(sender) == "string" and text:sub(1, 2) == "G:" then
        local sync, shard = Overlord.Sync, Overlord.Shard
        if InInstance() or not sync or not (shard and shard.HearGroupMark)
            or (sync.IsSenderLocalPlayer and sync:IsSenderLocalPlayer(sender)) then return end
        local _, mark, place = strsplit(":", text, 3)
        local _, canon = Key(sender)
        if canon then shard:HearGroupMark(canon, mark, place) end
        return
    end
    if channel ~= "WHISPER" or InInstance() or type(text) ~= "string" or type(sender) ~= "string" then return end
    local sync = Overlord.Sync
    if not sync or (sync.IsSenderLocalPlayer and sync:IsSenderLocalPlayer(sender)) then return end
    local word, field, site, enemy = strsplit(":", text, 4)
    if word == "M" or word == "N" then
        local _, canon = Key(sender)
        if canon and not self:AskedJustNow(word, canon, GetTime()) and Overlord.Shard and Overlord.Shard.HearGreeting then
            Overlord.Shard:HearGreeting(word, canon, field, tostring(site) .. ":" .. tostring(enemy))
        end
        return
    end
    if word == "R" then
        local ask = self.ask
        -- (From the player asked, or from the one who leads his group; a witness invites himself.)
        local from = Key(sender)
        if field == "l" and ask and from == ask.key then return self:OnPassedOn(ask, site) end
        -- (He has a line to click: another ally is asked meanwhile, and his invitation still counts.)
        if field == "w" and ask and from == ask.key and not ask.clicks then
            ask.clicks = true
            if not ask.call.clicks then
                ask.call.clicks = true
                Tell(string.format(L.GATE_WAITS_CLICK, Shown(ask.name)))
            end
            return self:AwaitAnswer(ask, Roams(ask.call) and self.STEP_SEC or 60)
        end
        -- (Passed on: only the one who has the request now can refuse it.)
        if field == "n" and ask and from and from == (ask.leader or ask.key) then
            return self:OnCannot(ask, L.GATE_CANNOT, "no")
        end
        if field == "f" and ask and from and (not Roams(ask.call) or from == ask.key or from == ask.leader) then
            self.ask = nil
            if ask.call.kind ~= "b" then Tell(string.format(L.CALL_FULL_ANSWER, Shown(ask.name))) end
            -- (Another ally may see that enemy, or fight there, too.)
            if Roams(ask.call) and not self:Grouped() and self:CallIsLive(ask.call) then self:JoinEnemy(ask.call) end
        end
        return
    end
    -- Only what concerns us costs a place in the bucket: an answer to our own horn, the site we are
    -- taking, a member of the group we lead, the capture of a point, an enemy we see capturing.
    local key = Key(sender)
    if word == "J" and self.Ignored(sender) then return end
    local horn = (field == "g" or field == "f" or field == "h") and self:OwnCall(field) ~= nil
    local gate = Overlord.LayerGate
    local where = word == "J" and gate and site and ((field == "z" and gate:TakesZone(site) and (not MayInvite() or self:LeaderNear()) and "z." .. site)
        or (field == "w" and enemy and gate:Hosts(site, enemy) and self:LeaderNear() and site)
        or (field == "b" and gate:Hosts("b." .. site) and self:LeaderNear() and "b." .. site)) or nil
    local concerns = (word == "C" and horn) or where ~= nil or (word == "J" and (horn or field == "k" and self:TakingSite(site)))
        -- (Sent on by a member for our layer: only if we lend it.)
        or (word == "F" and (self:LendsLayer() or not (gate and gate:Split(site))) and MayInvite() and self:Grouped()
            -- (One who came to our call for help is a member like another here: a line and our click.)
            and ((sync.SenderIsInOurGroup and sync:SenderIsInOurGroup(sender))
                or (key and self.helpers[key] and sync.IsGroupMember and sync:IsGroupMember(sender))))
    if key and not concerns and word == "J" and (field == "z" or field == "w" or field == "b") and gate
        and gate:Split(field == "w" and site or field .. "." .. tostring(site))
        and not (sync.IsDeniedKillContributor and sync:IsDeniedKillContributor(select(2, Key(sender))))
        and not self:AskedJustNow("gone", key, GetTime()) and self:TakeIntake(GetTime()) then
        self:Refuse(sender, "gone")
    end
    if not key or not concerns then return end
    local label = word == "F" and gate and gate:Split(site) and gate:PlaceLabel(site) or nil
    local open = label ~= nil and self:HostsRaid()
    if word == "F" and not open and not self:MayOffer((Key(field)), label) then return end
    -- (The same name again from the same member: once is enough, and costs the others nothing.)
    if self:AskedJustNow(word == "F" and "F" .. tostring(field) .. ":" or word, key, GetTime()) then return end
    if not self:TakeIntake(GetTime()) then
        self.stats.dropped = self.stats.dropped + 1
        return
    end
    self.stats.read = self.stats.read + 1
    if word == "C" then
        self:OnComing(field, sender)
    elseif word == "J" then
        -- (Counted and named like one who said "On my way". For a horn, when we cannot invite him: our
        -- leader may see nothing of the request, and we ask him ourselves.)
        if field == "h" or (horn and not MayInvite()) then self:OnComing(field, sender) end
        if field == "h" and self:HelpersWait() then return end
        self:Receive(sender, field == "f" or field == "h" or self:IsGuildMate(sender), where, field == "h")
    elseif sync.IsValidWhisperTarget and sync:IsValidWhisperTarget(field) then
        -- (A member's word, so our click, but in a raid we opened to these players.)
        if not (open and self:TakePassedOn(field, site, sender)) then self:Offer(field, label) end
    end
end

-- ---------------------------------------------------------------------------
-- The game's invitation
-- ---------------------------------------------------------------------------

local function InviteShown()
    if not StaticPopup_Visible then return false end
    local ok, shown = pcall(StaticPopup_Visible, "PARTY_INVITE")
    return ok and shown and true or false
end

local function OnlyInviteShown()
    if not StaticPopup_ForEachShownDialog then return true end
    local count = 0
    local ok = pcall(StaticPopup_ForEachShownDialog, function() count = count + 1 end)
    return ok and count <= 1
end

-- The invitation on screen comes from a player we asked by "Join": accepted for us. Never one that
-- would cost a queue, nor a group we signed up to; declined by hand meanwhile, its window is gone.
-- The window is Blizzard's: nothing is written in it, and it is closed only once we are in the
-- group (closing it before would decline). Should the game refuse, it stays there for a click.
function CA:AutoAccept()
    local token = self._inviteToken
    C_Timer.After(self.ACCEPT_WAIT, function()
        local gate = Overlord.LayerGate
        if self._inviteToken ~= token or not AcceptGroup or InInstance() or self:Grouped()
            or not gate:MayAccept() or not InviteShown() then return end
        local ok, queued = pcall(InQueue)
        if ok and queued then return end
        if WillAcceptInviteRemoveQueues then
            local called, costs = pcall(WillAcceptInviteRemoveQueues)
            if not called or costs then return end
        end
        if not pcall(AcceptGroup) then return end
        -- (In the group a moment later: still the answer to our request, however late it came.)
        if gate.follow then gate.follow.auto, gate.follow.at = true, GetTime() end
        local tries = 0
        local function close()
            if self._inviteToken ~= token or InInstance() or not InviteShown() then return end
            tries = tries + 1
            -- (Only while it is the one window of its kind on screen: closing it moves the others,
            -- which the game would then hold against us. Else later, or at its own end.)
            if self:Grouped() and OnlyInviteShown() then
                if StaticPopup_Hide then pcall(StaticPopup_Hide, "PARTY_INVITE") end
            elseif tries < 20 then
                C_Timer.After(0.5, close)
            end
        end
        C_Timer.After(0.5, close)
    end)
end

-- ---------------------------------------------------------------------------
-- Links, keys, instances
-- ---------------------------------------------------------------------------

function CA:OnLink(action, id)
    if action == "c" then return self:Coming(self:FindCall(id)) end
    if action == "j" then return self:Join(self:FindCall(id)) end
    if action == "r" then return self:MakeRaid() end
    if action == "g" then return Overlord.GroupFinder and Overlord.GroupFinder:OnAnnounceLink(id) end
    if action == "i" then
        local row = self.offers and self.offers[tonumber(id) or 0]
        if not row or GetTime() - row.at >= self.CALL_SEC then Tell(L.CALL_ENDED) return false end
        self.guests[row.key], self.guestSeen[row.key], self.helpers[row.key] = nil, nil, nil
        self:SaveGuests()
        -- (Asked again later, he is a new line.)
        row.done = self:Invite(row.name, true)
        return row.done
    end
    return false
end

-- The game's Key Bindings window (Bindings.xml) and /ov horn, /ov coming, /ov join, /ov sos. Never the
-- faction horn: one slip would cost the whole faction its four hours. A call for help on screen is
-- answered before a horn.
function CA:OnKey(what)
    local HC = Overlord.HelpCall
    -- (The call whose window is on screen, else the last one, a horn or a call for help; the
    -- window goes with the answer.)
    local call = nil
    if what == "coming" or what == "join" then
        local shown = HC and HC.card and HC.card.row
        if shown and self:CallIsLive(shown) and not (what == "coming" and shown.comingSent) then call = shown
        else call = self:LatestCall(what == "coming", true) end
    end
    local open = call and HC and HC.card and HC.card.row == call
    if what == "horn" then
        if Overlord.Button and Overlord.Button.OnGuildCallClick then Overlord.Button:OnGuildCallClick() end
    elseif what == "coming" then
        if self:Coming(call) and open then HC:HideCard() end
    elseif what == "join" then
        if self:Join(call) and open then HC:HideCard() end
    elseif what == "help" then
        if HC then HC:Call() end
    end
end

function CA:OnInstanceSuspend()
    self.ask, self.waiting, self.offers, self._fullSaidAt, self.wish = nil, nil, nil, nil, nil
    self.passedBy, self.raidTries, self._inviteToken, self.later = nil, nil, nil, nil
    if self.frame then
        self.frame:UnregisterEvent("CHAT_MSG_ADDON")
        self.frame:UnregisterEvent("PARTY_INVITE_REQUEST")
    end
end

function CA:OnInstanceResume()
    if not self.frame then return end
    self.frame:RegisterEvent("CHAT_MSG_ADDON")
    self.frame:RegisterEvent("PARTY_INVITE_REQUEST")
end

function CA:Initialize()
    if self.frame or not CreateFrame then return end
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(self.PREFIX)
    end
    local frame = CreateFrame("Frame")
    self.frame = frame
    self:OnInstanceResume()
    frame:SetScript("OnEvent", function(_, event, prefix, text, channel, sender, _, otherLayer)
        -- (The game's own invitation is on screen: the request was answered.)
        if event == "PARTY_INVITE_REQUEST" then
            -- (prefix: here, who invites. The game says whether he is on another layer. Somebody we did
            -- not ask: the search for an ally on that layer goes on, should it be declined.)
            local gate, ok, asked = Overlord.LayerGate, nil, nil
            CA._inviteToken = {}
            if Overlord.Shard and Overlord.Shard.NoteInvitation then Overlord.Shard:NoteInvitation(otherLayer) end
            if gate then ok, asked = pcall(gate.NoteInvite, gate, prefix, otherLayer) end
            if not (ok and asked == false and CA.ask and Roams(CA.ask.call)) then CA.ask = nil end
            if ok and asked == true then CA:AutoAccept() end
            return
        end
        -- (A protected value cannot be ours, and comparing it may raise.)
        if canaccessvalue and not canaccessvalue(prefix) then return end
        if prefix ~= CA.PREFIX or Overlord.RulesetHold then return end
        pcall(CA.OnMessage, CA, text, channel, sender)
    end)
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("SetItemRef", function(_, link)
            local action, id = tostring(link):match("^addon:Overlord:call:(%a):(%d+)")
            if action then CA:OnLink(action, id) end
        end, CA)
    end
    BINDING_NAME_OVERLORD_GUILD_HORN = L.CALL_KEY_HORN
    BINDING_NAME_OVERLORD_CALL_COMING = L.CALL_KEY_COMING
    BINDING_NAME_OVERLORD_CALL_JOIN = L.CALL_KEY_JOIN
    BINDING_NAME_OVERLORD_CALL_HELP = L.CALL_KEY_HELP
end

CA:Initialize()
