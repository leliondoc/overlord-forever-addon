-- CallAnswer.lua: answering a war horn or a keep's assault line (2.9.0).
--
-- A horn received ends with two links: "On my way" (a waypoint, and the caller is told who comes)
-- and "Join" (the caller's client invites, by the game's own invitation: his group, his layer).
-- The line of an assault by our faction on a keep or an outpost carries "Join" too.
--
-- Whispers on a prefix of their own, only from a click or a key, never relayed:
--   C:<kind>          I am coming                       kind: g guild horn, f faction horn
--   J:<kind>[:site]   I want to join your group         and k:<site>, a keep or an outpost
--   F:<name>          a member of your group was asked this and cannot invite: you lead
--   R:f               our group is full (the only answer ever sent)
-- The horn itself says that its caller answers (Sync's FC and CG payloads end with ":j"): a horn
-- of an earlier version prints no link. A request nobody answers is said by the asker's own clock.
--
-- Who is invited without a click: whoever answers OUR horn (a guild mate, for the guild horn), when
-- we are alone, lead, or assist a raid; on a keep we are taking, our guild mates. Anybody else is
-- one chat line with an "Invite" link.
Overlord = Overlord or {}
Overlord.CallAnswer = Overlord.CallAnswer or {}
local CA = Overlord.CallAnswer
local L = Overlord.L

CA.PREFIX = "OverlordCA"
CA.CALL_SEC = 600            -- a horn is answered for ten minutes
CA.SITE_SEC = 300            -- an assault line for five
CA.ANSWER_SEC = 25           -- nothing seen by then: the asker is told
CA.ASK_GAP = 20              -- the same player is asked again after that
CA.INTAKE_BURST, CA.INTAKE_RATE = 20, 2   -- requests read in a row, then a second (a horn heard by thousands)
CA.SENDER_GAP = 10           -- one request of a kind per player
CA.TOLD_MAX = 40             -- players told "full" for one horn
CA.REFUSED_HOLD = 60         -- no whisper of our own accord after a refusal
CA.ROOM_CHECK = 15           -- while players wait: a place that freed up, a raid made elsewhere
CA.INVITE_GAP = 0.5          -- between two invitations
CA.SENDER_MAX = 400          -- players remembered for one horn of ours
CA.WAITING_MAX = 35          -- players kept for the moment our group becomes a raid
CA.LINES_MAX = 10            -- "X wants to join" lines per CALL_SEC
CA.CALLS_MAX = 8             -- calls whose links still work

CA.calls = {}                -- calls heard, oldest first
CA.seq = 0
CA.own = {}                  -- kind -> GetTime() of our own horn
CA.askedAt = {}              -- player -> when we asked him
CA.stats = { read = 0, dropped = 0, invited = 0 }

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
    -- (Out first: what is over, then the oldest assault line. A horn lives longer.)
    while #self.calls > self.CALLS_MAX do
        local out = 1
        for i, other in ipairs(self.calls) do
            if not self:CallIsLive(other) then out = i break end
            if other.kind == "k" and self.calls[out].kind ~= "k" then out = i end
        end
        table.remove(self.calls, out)
    end
    return call
end

function CA:CallIsLive(call)
    if not call or GetTime() - call.at >= (call.kind == "k" and self.SITE_SEC or self.CALL_SEC) then return false end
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
function CA:LatestCall(coming)
    for i = #self.calls, 1, -1 do
        local call = self.calls[i]
        if self:CallIsLive(call) and not (coming and call.kind == "k") then return call end
    end
end

-- The links a horn's chat line ends with; "" when its caller cannot be answered.
function CA:HornLinks(kind, sender, place)
    if InInstance() or not self:CanAnswer(sender) then return "" end
    local call = self:AddCall({ kind = kind, name = sender, place = place })
    return " " .. Link("c", call.id, L.CALL_COMING_LINK) .. " " .. Link("j", call.id, L.CALL_JOIN_LINK)
end

-- The link of an assault by our faction on a keep or an outpost: the player taking it is asked.
function CA:SiteLink(siteKey, name)
    if InInstance() or not LiveSite(siteKey) or not self:CanAnswer(name) then return "" end
    local call = self:AddCall({ kind = "k", name = name, place = { site = siteKey } })
    return " " .. Link("j", call.id, L.CALL_JOIN_LINK)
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
function CA:Answer(target, msg, first)
    local now = GetTime()
    if self._heldUntil and now < self._heldUntil then return false end
    if self:Whisper(target, msg, first) then return true end
    self._heldUntil = now + self.REFUSED_HOLD
    return false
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
    if not call or call.kind == "k" then return false end
    local marked = self:ShowPlace(call)
    if call.comingSent then return true end
    if not self:Whisper(call.name, "C:" .. call.kind, true) then
        Tell(string.format(L.CALL_NO_ANSWER, Shown(call.name)))
        return false
    end
    call.comingSent = true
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
    if self:Grouped() then Tell(L.CALL_GROUPED) return false end
    local key, now = Key(call.name), GetTime()
    if not key then return false end
    self:ShowPlace(call)
    if self.askedAt[key] and now - self.askedAt[key] < self.ASK_GAP then
        Tell(string.format(L.CALL_JOIN_SENT, Shown(call.name)))
        return false
    end
    if not self:Whisper(call.name, "J:" .. call.kind .. (call.kind == "k" and ":" .. call.place.site or ""), true) then
        Tell(string.format(L.CALL_NO_ANSWER, Shown(call.name)))
        return false
    end
    for other, at in pairs(self.askedAt) do if now - at >= self.CALL_SEC then self.askedAt[other] = nil end end
    self.askedAt[key] = now
    local ask = { key = key, name = call.name }
    self.ask = ask
    Tell(string.format(L.CALL_JOIN_SENT, Shown(call.name)))
    C_Timer.After(self.ANSWER_SEC, function()
        if self.ask ~= ask then return end
        self.ask = nil
        if InInstance() or self:Grouped() then return end
        Tell(string.format(L.CALL_NO_ANSWER, Shown(ask.name)))
    end)
    return true
end

-- ---------------------------------------------------------------------------
-- Being answered
-- ---------------------------------------------------------------------------

-- (Kept with the character: a /reload must not deafen the caller for the rest of his ten minutes.)
function CA:NoteOwnCall(kind)
    self.own[kind] = { at = GetTime(), coming = {}, count = 0 }
    self.invitedAt, self.forwarded, self.told, self._fullSaidAt = nil, nil, nil, nil
    if type(OverlordCharDB) == "table" then
        if type(OverlordCharDB.hornAt) ~= "table" then OverlordCharDB.hornAt = {} end
        OverlordCharDB.hornAt[kind] = GetServerTime()
    end
end

function CA:OwnCall(kind)
    if not self._restored and type(OverlordCharDB) == "table" then
        self._restored = true
        for saved, at in pairs(type(OverlordCharDB.hornAt) == "table" and OverlordCharDB.hornAt or {}) do
            local age = GetServerTime() - (tonumber(at) or 0)
            if not self.own[saved] and age >= 0 and age < self.CALL_SEC then
                self.own[saved] = { at = GetTime() - age, coming = {}, count = 0 }
            end
        end
    end
    local own = self.own[kind]
    return own and GetTime() - own.at < self.CALL_SEC and own or nil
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

function CA:LeaderName()
    if not GetNumGroupMembers then return nil end
    local raid = Overlord.GroupFinder and Overlord.GroupFinder:IsRaid()
    for i = 1, GetNumGroupMembers() do
        local unit = (raid and "raid" or "party") .. i
        if UnitExists(unit) and UnitIsGroupLeader and UnitIsGroupLeader(unit) then
            local _, name = Key(Overlord:SafeGetUnitName(unit, true))
            return name
        end
    end
end

-- Places left, counted with those the PvP Groups list has given out: one count for both.
function CA:HasRoom()
    local GF = Overlord.GroupFinder
    GF:PruneOutstanding(GetTime())
    local used = GF:GroupSize() + GF.outstandingCount
    if GF:IsRaid() then return used < 40 end
    return used < 5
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
        if sync.SenderIsInOurGroup and sync:SenderIsInOurGroup(name) then return end
        pcall(securecall, invite, name)
    end)
    return true
end

-- No place left. Every seat taken: the player is told. Seats only held for players invited and not
-- here yet: nothing is said, one of them may free up. Either way he is kept.
function CA:Full(name, key)
    local GF, now = Overlord.GroupFinder, GetTime()
    if GF:GroupSize() >= (GF:IsRaid() and 40 or 5) then
        local told = self.told or { count = 0 }
        self.told = told
        if not told[key] and told.count < self.TOLD_MAX then
            told[key] = true
            told.count = told.count + 1
            -- (One at a time, spaced as the invitations: a whole guild may ask within a second. One
            -- the game refused is owed still: told at his next click.)
            local function tell()
                if not CA:Answer(name, "R:f") then told[key], told.count = nil, told.count - 1 end
            end
            local at = math.max(now, (self._fullAt or 0) + self.INVITE_GAP)
            self._fullAt = at
            if at > now then C_Timer.After(at - now, tell) else tell() end
        end
    end
    if GF:IsRaid() then return end
    self.waiting = self.waiting or {}
    for i = #self.waiting, 1, -1 do
        if self.waiting[i].key == key or now - self.waiting[i].at > self.CALL_SEC then table.remove(self.waiting, i) end
    end
    if #self.waiting < self.WAITING_MAX then
        self.waiting[#self.waiting + 1] = { name = name, key = key, at = now }
    end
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
        if GetTime() - row.at < self.CALL_SEC
            and not (sync.SenderIsInOurGroup and sync:SenderIsInOurGroup(row.name)) then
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

-- Somebody we did not call ourselves: the player decides, from a link.
function CA:Offer(name)
    local key, now = Key(name), GetTime()
    if not key then return end
    self.offers = self.offers or {}
    local count = 0
    for id, row in pairs(self.offers) do
        if now - row.at >= self.CALL_SEC then
            self.offers[id] = nil
        else
            if row.key == key then return end
            count = count + 1
        end
    end
    if count >= self.LINES_MAX then return end
    self.seq = self.seq + 1
    self.offers[self.seq] = { name = name, key = key, at = now }
    Tell(string.format(L.CALL_WANTS_IN, Shown(name)) .. " " .. Link("i", self.seq, L.CALL_INVITE_LINK))
end

-- known: our own horn, or a guild mate on the keep we are taking. Once without a click: a player
-- removed from the group who asks again is for our own hand.
function CA:Receive(name, known)
    local key, canon = Key(name)
    local sync = Overlord.Sync
    if not key or (sync.IsDeniedKillContributor and sync:IsDeniedKillContributor(canon)) then return end
    if sync.SenderIsInOurGroup and sync:SenderIsInOurGroup(name) then return end
    if MayInvite() then
        local at, muted = self.invitedAt and self.invitedAt[key], Overlord.GroupFinder.muted[key]
        if known and not (at and GetTime() - at < self.CALL_SEC) and not (muted and muted > GetTime()) then
            self:Invite(name)
        else
            self:Offer(name)
        end
        return
    end
    -- An ordinary member cannot invite: the request goes to the one who leads the group, once.
    self.forwarded = self.forwarded or {}
    local now = GetTime()
    local count = 0
    for other, at in pairs(self.forwarded) do
        if now - at >= self.CALL_SEC then self.forwarded[other] = nil else count = count + 1 end
    end
    -- (The leader shows LINES_MAX of them.)
    if self.forwarded[key] or count >= self.LINES_MAX then return end
    local leader = self:LeaderName()
    if leader and self:Answer(leader, "F:" .. canon, true) then self.forwarded[key] = now end
end

function CA:IsGuildMate(name)
    local lb, lane = Overlord.Leaderboard, Overlord.GuildLane
    return (lb and lb.IsLocalGuildRosterMember and lb:IsLocalGuildRosterMember(name))
        or (lane and lane.IsGuildMate and lane:IsGuildMate(name)) or false
end

function CA:OnMessage(text, channel, sender)
    if channel ~= "WHISPER" or InInstance() or type(text) ~= "string" or type(sender) ~= "string" then return end
    local sync = Overlord.Sync
    if not sync or (sync.IsSenderLocalPlayer and sync:IsSenderLocalPlayer(sender)) then return end
    local word, field, site = strsplit(":", text, 4)
    if word == "R" then
        local ask = self.ask
        -- (From the player asked, or from the one who leads his group.)
        if field == "f" and ask and Key(sender) then
            self.ask = nil
            Tell(string.format(L.CALL_FULL_ANSWER, Shown(ask.name)))
        end
        return
    end
    -- Only what concerns us costs a place in the bucket: an answer to our own horn, the site we are
    -- taking, a member of the group we lead.
    local key = Key(sender)
    local horn = (field == "g" or field == "f") and self:OwnCall(field) ~= nil
    local concerns = (word == "C" and horn) or (word == "J" and (horn or field == "k" and self:TakingSite(site)))
        or (word == "F" and MayInvite() and self:Grouped() and sync.SenderIsInOurGroup and sync:SenderIsInOurGroup(sender))
    if not key or not concerns then return end
    if word ~= "F" and self:AskedJustNow(word, key, GetTime()) then return end
    if not self:TakeIntake(GetTime()) then
        self.stats.dropped = self.stats.dropped + 1
        return
    end
    self.stats.read = self.stats.read + 1
    if word == "C" then
        self:OnComing(field, sender)
    elseif word == "J" then
        self:Receive(sender, field == "f" or self:IsGuildMate(sender))
    elseif sync.IsValidWhisperTarget and sync:IsValidWhisperTarget(field) then
        -- (A member's word, so our click.)
        self:Offer(field)
    end
end

-- ---------------------------------------------------------------------------
-- Links, keys, instances
-- ---------------------------------------------------------------------------

function CA:OnLink(action, id)
    if action == "c" then return self:Coming(self:FindCall(id)) end
    if action == "j" then return self:Join(self:FindCall(id)) end
    if action == "r" then return self:MakeRaid() end
    if action == "i" then
        local row = self.offers and self.offers[tonumber(id) or 0]
        if not row or GetTime() - row.at >= self.CALL_SEC then Tell(L.CALL_ENDED) return false end
        return self:Invite(row.name, true)
    end
    return false
end

-- The game's Key Bindings window (Bindings.xml) and /ov horn, /ov coming, /ov join. Never the
-- faction horn: one slip would cost the whole faction its four hours.
function CA:OnKey(what)
    if what == "horn" then
        if Overlord.Button and Overlord.Button.OnGuildCallClick then Overlord.Button:OnGuildCallClick() end
    elseif what == "coming" then
        self:Coming(self:LatestCall(true))
    elseif what == "join" then
        self:Join(self:LatestCall())
    end
end

function CA:OnInstanceSuspend()
    self.ask, self.waiting, self.offers, self._fullSaidAt = nil, nil, nil, nil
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
    frame:SetScript("OnEvent", function(_, event, prefix, text, channel, sender)
        -- (The game's own invitation is on screen: the request was answered.)
        if event == "PARTY_INVITE_REQUEST" then CA.ask = nil return end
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
end

CA:Initialize()
