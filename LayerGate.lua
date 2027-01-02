-- LayerGate.lua: reaching the layer of a capture.
--
-- The game shows no layer number and gives no way to pick a layer. One thing still takes a player
-- to another layer: joining the group of somebody who is on it (the game's own invitation, then
-- the move the game makes by itself or offers with its refresh button).
--   * An ally captures: his own group is the way in. "Join" on the line asks him (CallAnswer.lua).
--   * An enemy captures: nobody can join him. But an ally whose game SHOWS that enemy on his screen
--     is on the same layer, and nothing proves it better. That ally is a witness: "Join" on
--     the enemy's line asks him. Layer codes (#OL37) are never compared to find one: an enemy and
--     an ally of one layer mostly carry two different codes.
--
-- What is kept here, all of it in memory:
--   rows      the captures heard on every front, keep and outpost, one per place (the Layers OL
--             window lists them). Read from lines the addon receives anyway.
--   met       enemy players this client saw a moment ago on its present layer.
--   host      places where WE saw the enemy capturer: we may be asked for a place in our group.
--   witnesses allies who said they see one, per place.
--   fights    battles of the moment (who says LW). fighters: allies whose kills we heard of, for every
--             place, battle or not (asked when nobody said he is there, at no extra message).
--
-- What is sent: one line per place and enemy capture, by a witness who can invite, after a random
-- wait and only when no ally said it first:
--   LW  1:<pool>:<ts>:<A|H>:<witness>:<place>:<enemy>[:<mark>]  place: z.<front point>, o.<keep or outpost>
-- (mark: the witness's own, when that enemy is on his screen at that very moment: whoever sees the
-- same enemy takes it, Shard:MeetBySight.) A battle (FrontActivity, 50 honorable kills in five
-- minutes) or a guild's rampage has no capturer: an ally who makes kills there says so the same way,
--   LW  1:<pool>:<ts>:<A|H>:<ally>:b.<front or #map>:<his mark, or 0>
-- to our own faction only, last of all in the relay (SyncRelay ARENA), never in the group, on the
-- channel (when it works) from its author only. A defender's report (ZoneDefense ZD) says the same
-- for free: an "s" after his mark.
-- Nobody answers either. A client before this version drops LW unread and ignores the "s".
Overlord = Overlord or {}
local Gate = Overlord.LayerGate or {}
Overlord.LayerGate = Gate
local SB = Overlord.SideBoards

Gate.LIVE_SEC = 90           -- a capture under way whose lines stopped is forgotten after that
Gate.ENDED_SEC = 25          -- ... or after that, when our own map says it is over
Gate.DONE_SEC = 180          -- a point taken stays listed that long (its capturer is still there)
Gate.OWN_SEC = 300           -- one we took ourselves: as long as the line that offers it (CallAnswer SITE_SEC)
Gate.NAME_HOLD = 30          -- a raid's lines name each member in turn: the first name holds the row
Gate.MET_SEC, Gate.MET_MAX = 120, 240
Gate.HOST_SEC = 240          -- we saw him that long ago at most: his layer is still ours to give
Gate.WITNESS_SEC, Gate.WITNESS_MAX = 240, 4
Gate.QUIET_SEC = 100         -- an ally said he sees him: we need not
Gate.AGAIN_SEC = 90          -- our own line for one place is said again after that (CA.WISH_SEC outlives it)
Gate.WAIT_MIN, Gate.WAIT_SPREAD, Gate.WAIT_CROWD = 1, 8, 20
Gate.SHORT_SEC = 15          -- few whispers left: our word waits that long for a better moment
Gate.WAIT_BUSY = 10          -- one who would have to click to invite lets the others speak first
Gate.TELL_SEC = 60           -- a line older than that when it arrives names nobody any more
Gate.EARLY_SEC = 10          -- a move that long before we are known to be there was the right one
Gate.ASKED_SEC = 90          -- a group joined that long after the last request has nothing to do with it
Gate.FOLLOW_SEC = 2100       -- the game may offer the move up to half an hour after the group
Gate.LEAVE_SEC = 4           -- moved: the group is left that long after (the layer stays)
Gate.SAME_SEC = 15           -- in the group and already on its layer: left after that. Nobody we asked
                             -- found in it by then: not a group for a layer
Gate.STUCK_SEC = 300         -- the game did not move us by then: the place is given back
Gate.BACK_SEC = 15           -- the game may take a player back right after he left
Gate.REMIND_SEC = 30         -- the reminder of the game's refresh message stays that long, out of combat
Gate.LIST_MAX = 7
Gate.FIGHT_SEC = 600         -- a battle without a new sign of it is forgotten after that
Gate.FIGHT_MIN = 50          -- honorable kills in five minutes: allies there begin to say so
Gate.FIGHT_AGAIN = 200       -- ... again after that, one of them for all
Gate.FIGHT_SPREAD = 40       -- ... within that long, each at a moment of his own
Gate.FIGHT_WAIT = 10         -- the battle's chat line waits that long for an ally there, once
Gate.KILL_SEC = 240          -- a kill of ours that long ago at most: we are in that battle
Gate.FIGHTERS_MAX, Gate.FIGHTS_MAX, Gate.FIGHTER_KEYS_MAX = 20, 12, 24
Gate.JOIN_MIN = 10           -- a place of Recent activity with that many honorable kills has a Join button
Gate.READY_SEC = 150         -- ... lit by an ally heard there that long ago at most (asked: KILL_SEC)
Gate.FRESH_SEC = 60          -- ... one heard live that long ago is asked first, any of them
Gate.HERE_SEC = 90           -- a kill of ours there that long ago: we are in it, no button
Gate.FOE_SEC, Gate.FOES_MAX = 600, 40     -- the enemies heard at a place (the Layers window), that long, that many
Gate.TRAVEL_SEC = 900        -- in the group, still on the way: the place is given back after that

Gate.rows = {}
Gate.met, Gate.metCount, Gate.metNoted = {}, 0, {}
Gate.foes = {}               -- battle -> the enemies heard there, as Gate.fighters
Gate.host, Gate.saidAt, Gate.armed, Gate.shortSince = {}, {}, {}, {}
Gate.witnesses = {}
Gate.wanted = {}             -- enemy key -> place, for the captures of rows
Gate.ownTaken = {}           -- front point -> when we took it ourselves
Gate.fights, Gate.fighters = {}, {}
Gate.stats = { said = 0 }    -- (read by the benches)
Gate.telling = {}            -- battle -> its chat line that waits for an ally there

local function InInstance()
    if Overlord.InstanceSuspended then return true end
    if not IsInInstance then return false end
    local ok, inside = pcall(IsInInstance)
    return ok and inside and true or false
end

local function KeyOf(name)
    local sync = Overlord.Sync
    if type(name) ~= "string" or name == "" or #name > 60 or name:find("[|:%c]")
        or not (sync and sync.CanonicalForeverName) then return nil end
    local canon = sync:CanonicalForeverName(name)
    if type(canon) ~= "string" or canon == "" then return nil end
    return canon:lower(), canon
end

local function Me()
    local sync = Overlord.Sync
    return sync and sync.GetPlayerFullName and sync:GetPlayerFullName() or ""
end

-- "z.<id>" or "o.<key>" of a place this client knows: its kind and its id.
function Gate:Split(place)
    local kind, id = tostring(place or ""):match("^([zob])%.(#?[%w_%-]+)$")
    if not kind then return nil end
    if kind == "b" then
        local FA = Overlord.FrontActivity
        -- (One spelling per map: "#01411" would be another place.)
        if id:find("#", 1, true) and not id:find("^#[1-9]%d*$") then return nil end
        return FA and FA.FightLabel and FA:FightLabel(id) and kind or nil, id
    end
    if kind == "o" then
        local OP = Overlord.Outpost
        return OP and OP.GetSite and OP:GetSite(id) and kind or nil, id
    end
    local zones, fronts = Overlord.Zones, Overlord.Fronts
    local known = (zones and zones.GetZone and zones:GetZone(id))
        or (fronts and fronts.IsKnownZoneId and fronts:IsKnownZoneId(id))
    return known and kind or nil, id
end

-- ---------------------------------------------------------------------------
-- The captures heard
-- ---------------------------------------------------------------------------

-- A capture line that passed the gates of the sync (Sync.lua ZS and C, SyncOutpost.lua OP). final:
-- the place is taken. Nothing is sent from here but the wait of a witness (Watch).
function Gate:NoteCapture(place, faction, name, final)
    if InInstance() or (faction ~= "Alliance" and faction ~= "Horde") then return false end
    local now = GetTime()
    local row = self.rows[place]
    local enemy = faction ~= Overlord.PlayerFaction
    local key, canon
    if row and row.raw == name then key, canon = row.key, row.name else key, canon = KeyOf(name) end
    if not key then return false end
    -- (On a keep every member of the raid sends his own line: any of them in sight will do.)
    if enemy then
        self:Watch(place, key, canon)
        -- (A front's point says where he is; a keep's capturer stays in the list of captures.)
        local FA = Overlord.FrontActivity
        if place:sub(1, 2) == "z." and FA and FA.FightKey then
            self:NoteFoe(FA:FightKey(place:sub(3)), canon, now)
        end
    end
    if row and row.key ~= key and row.faction == faction and not row.final and not final
        and now - row.at < self.NAME_HOLD then
        row.lineAt = now
        return true
    end
    if not row then
        if not self:Split(place) then return false end
        row = {}
        self.rows[place] = row
    end
    if row.key ~= key or row.faction ~= faction then
        if row.key and self.wanted[row.key] == place then self.wanted[row.key] = nil end
        row.place, row.faction, row.key, row.name, row.since = place, faction, key, canon, now
    end
    row.raw, row.at, row.lineAt = name, now, now
    row.final = final and (row.final or now) or nil
    if enemy then self.wanted[key] = place end
    self:ArmSweep()
    return true
end

-- Nothing to join there any more.
function Gate:Drop(place)
    local row = self.rows[place]
    if not row then return end
    if row.key and self.wanted[row.key] == place then self.wanted[row.key] = nil end
    self.rows[place] = nil
end

-- Our map no longer shows this capture: it failed or was given up.
function Gate:IsOver(row)
    local kind, id = self:Split(row.place)
    local st, owner = nil, nil
    if kind == "o" then
        st = Overlord.Outpost.GetState and Overlord.Outpost:GetState(id)
        owner = st and st.ownerFaction
    elseif kind == "z" then
        st = Overlord.Zones and Overlord.Zones.GetZone and Overlord.Zones:GetZone(id)
        owner = st and st.owner
    end
    return st ~= nil and st.status ~= nil and st.status ~= "in_progress" and owner ~= row.faction
end

function Gate:IsLive(row, now)
    if not row then return false end
    now = now or GetTime()
    if row.final then return now - row.final <= self.DONE_SEC end
    local quiet = now - (row.lineAt or row.at)
    return quiet <= self.ENDED_SEC or (quiet <= self.LIVE_SEC and not self:IsOver(row))
end

function Gate:EnemyRow(place)
    local row = self.rows[place]
    if row and row.faction ~= Overlord.PlayerFaction and self:IsLive(row) then return row end
end

-- ---------------------------------------------------------------------------
-- Who we see (Shard:NoteSeenUnit, CaptorSpot:OnUnit)
-- ---------------------------------------------------------------------------

function Gate:Sees(key)
    local at = key and self.met[key]
    return at ~= nil and GetTime() - at <= self.MET_SEC
end

-- The game shows us this enemy player now. name: already "First Last".
function Gate:Meet(name)
    if type(name) ~= "string" or name == "" then return end
    local key, now = name:lower(), GetTime()
    if not self.met[key] then
        if self.metCount >= self.MET_MAX then
            local kept = 0
            for other, at in pairs(self.met) do
                -- (Never the capturers looked for; the others as they age.)
                if now - at > self.MET_SEC / 2 and not self.wanted[other] then self.met[other], self.metNoted[other] = nil, nil else kept = kept + 1 end
            end
            self.metCount = kept
            if kept >= self.MET_MAX and not self.wanted[key] then return end
        end
        self.metCount = self.metCount + 1
    end
    self.met[key] = now
    if now - (self.metNoted[key] or -1e9) >= 30 then
        self.metNoted[key] = now
        if not InInstance() then self:NoteFoe(self:LocalFight(), name, now) end
    end
    local place = self.wanted[key]
    if place then self:Watch(place, key, name) end
end

-- Shard:ClearSight: whoever we saw may be on the layer we just left.
function Gate:ForgetMet()
    if self.metCount > 0 then self.met, self.metCount, self.metNoted = {}, 0, {} end
end

-- We changed layer for sure (the game said so), or left the place: what we could give is gone.
function Gate:Moved()
    self:ForgetMet()
    self.host, self.armed, self.ownTaken, self.ownKill, self.reached = {}, {}, {}, nil, nil
end

-- ---------------------------------------------------------------------------
-- Being a witness
-- ---------------------------------------------------------------------------

-- Can somebody join us at all? Alone, or at the head of a group with a place left.
function Gate:CanHost()
    local GF, CA = Overlord.GroupFinder, Overlord.CallAnswer
    if not GF or not CA or not CA.HasRoom or not CA.MayInvite or not CA:LendsLayer() then return false end
    return CA.MayInvite() and CA:LeadsHere() and CA:HasRoom()
end

function Gate:Watch(place, key, name)
    if not self:Sees(key) then return false end
    local now = GetTime()
    self.host[place] = { key = key, name = name, at = now }
    self:ArmSay(place, now)
    return true
end

local function IsFight(place) return tostring(place):sub(1, 2) == "b." end

-- Our word for this place, after a random wait, unless somebody says it first.
function Gate:ArmSay(place, now)
    if self.armed[place] or now - (self.saidAt[place] or -1e9) < self:AgainSec(place)
        or self:HeardLately(place, now) or not SB or not SB.Net() then return end
    local token = {}
    self.armed[place] = token
    local sync = Overlord.Sync
    local crowd = sync and sync.IsLargeEvent and sync:IsLargeEvent()
    local wait = self.WAIT_MIN + math.random() * (crowd and self.WAIT_CROWD or self.WAIT_SPREAD)
    local CA = Overlord.CallAnswer
    -- (A battle: everybody there could say it, and one word is enough.)
    if IsFight(place) then wait = math.random() * self.FIGHT_SPREAD end
    if CA and CA.HelpsLayers and not CA:HelpsLayers() then wait = wait + self.WAIT_BUSY end
    C_Timer.After(wait, function()
        if self.armed[place] ~= token then return end
        self.armed[place] = nil
        pcall(self.SayWitness, self, place)
    end)
end

function Gate:AgainSec(place) return IsFight(place) and self.FIGHT_AGAIN or self.AGAIN_SEC end

function Gate:HeardLately(place, now)
    for _, w in ipairs(self.witnesses[place] or {}) do
        if now - w.at < (IsFight(place) and self.FIGHT_AGAIN or self.QUIET_SEC) then return true end
    end
    return false
end

function Gate:SayWitness(place)
    local now, host, fight = GetTime(), self.host[place], IsFight(place)
    local net, code = SB.Net(), SB.CodeOf(Overlord.PlayerFaction)
    if InInstance() or not net or not net.Broadcast or not code or self:HeardLately(place, now) then return false end
    -- (Nothing would leave now, or nobody could join us: looked at again a little later.)
    local dir, again = Overlord.ChannelDirectory, now - self:AgainSec(place)
    if not self:CanHost() then self.saidAt[place] = again + 20 return false end
    if Overlord.Sync.ChannelKillDue and Overlord.Sync:ChannelKillDue() then self.saidAt[place] = again + 3 return false end
    if dir and dir.SightMayWhisper then
        -- (Three whispers at once, or what there is after SHORT_SEC of waiting.)
        local since = self.shortSince[place]
        if since and now - since > 60 then since = nil end
        if not dir:SightMayWhisper(since and now - since >= self.SHORT_SEC and 1 or 3) then
            self.shortSince[place], self.saidAt[place] = since or now, again + 5
            return false
        end
        self.shortSince[place] = nil
    end
    local _, me = KeyOf(Me())
    if not me or (fight and not self:InFight(place:sub(3)))
        or (not fight and (not host or not self:Sees(host.key) or not self:EnemyRow(place))) then return false end
    -- (Said, before the look at our screen below: seeing him there would arm a second word.)
    self.saidAt[place] = now
    local shard, word = Overlord.Shard, host and host.name
    -- (An enemy who has just appeared: the word leaves without our mark, it may be the old layer's.)
    local seen = not fight and shard and shard.SeesNow and shard:SeesNow(host.name, true)
    local mark = shard and shard.MarkForSiteLine and shard:MarkForSiteLine() or nil
    if fight then
        word = string.format("%d", mark or 0)
    elseif seen and mark then
        word = word .. ":" .. string.format("%d", mark)
    end
    local payload = string.format("1:%s:%d:%s:%s:%s:%s", SB.Pool(), SB.ServerNow(), code, me, place, word)
    if (net:Broadcast("LW", payload) or 0) > 0 then
        self.stats.said = self.stats.said + 1
        return true
    end
    -- (A busy queue refused it: the capture's next line, a few seconds from now, tries again.)
    self.saidAt[place] = again + 10
    return false
end

-- Somebody asks us for a place in our group to reach this capture's layer (CallAnswer).
function Gate:Hosts(place, enemyName)
    if IsFight(place) then return self:InFight(tostring(place):sub(3)) end
    local host = self.host[place]
    if not host or GetTime() - host.at > self.HOST_SEC then return false end
    return tostring(place):sub(1, 1) == "o" or host.key == (KeyOf(enemyName))
end

-- Are we the ally who takes this front point, now or a moment ago?
function Gate:TakesZone(zoneId)
    local at = self.ownTaken[zoneId]
    if at and GetTime() - at <= self.OWN_SEC then return true end
    local zones = Overlord.Zones
    local zone = zones and zones.GetZone and zones:GetZone(zoneId)
    return zone ~= nil and zone.holdAuthorityLocal == true and zone.isHolding == true
        and zone.owner == Overlord.PlayerFaction
end

function Gate:NoteOwnCapture(zoneId)
    if type(zoneId) == "string" then self.ownTaken[zoneId] = GetTime() end
end

-- ---------------------------------------------------------------------------
-- Battles: 50 honorable kills in five minutes somewhere, or a guild's rampage
-- ---------------------------------------------------------------------------

-- The battle's key for where we stand (as FrontActivity counts it): a front id or "#<map>".
function Gate:LocalFight()
    local fronts = Overlord.Fronts
    if Overlord.InActiveFront and fronts and fronts.activeFrontId then return fronts.activeFrontId end
    local GKA, FA = Overlord.GuildKillAlert, Overlord.FrontActivity
    if not (GKA and GKA.GetLocalMapRef and FA and FA.FightKey) then return nil end
    return FA:FightKey(GKA:GetLocalMapRef())
end

-- We make kills in that battle, and still stand there.
function Gate:InFight(key)
    local own = self.ownKill
    return own ~= nil and own.key == key and GetTime() - own.at <= self.KILL_SEC and self:LocalFight() == key
end

-- A battle is on there (the shared count of its kills, or a rampage told).
function Gate:NoteFight(key)
    if type(key) ~= "string" or InInstance() then return end
    local now = GetTime()
    if not self.fights[key] then
        local count, oldest = 0, nil
        for other, at in pairs(self.fights) do
            count = count + 1
            if not oldest or at < self.fights[oldest] then oldest = other end
        end
        if count >= self.FIGHTS_MAX then self.fights[oldest] = nil end
    end
    self.fights[key] = now
    if self:InFight(key) then self:ArmSay("b." .. key, now) end
    self:ArmSweep()
end

-- An ally whose kill at that place was heard, the newest first. fed: from the ranking feed, so older
-- than the kills his own client says. Rows are used again: nothing is allocated for a known name.
-- book, max: the table to write in and its size per place (the enemies: NoteFoe).
function Gate:NoteFighter(key, name, now, fed, book, max)
    book, max = book or self.fighters, max or self.FIGHTERS_MAX
    local list = book[key]
    if not list then
        local count, oldest, oldestAt = 0, nil, nil
        for other, rows in pairs(book) do
            count = count + 1
            local at = rows[1] and rows[1].at or 0
            if not oldestAt or at < oldestAt then oldest, oldestAt = other, at end
        end
        if count >= self.FIGHTER_KEYS_MAX then book[oldest] = nil end
        list = {}
        book[key] = list
        self:ArmSweep()
    end
    local row
    for i = 1, #list do
        if list[i].name == name then row = table.remove(list, i) break end
    end
    if not row and #list >= max then row = table.remove(list) end
    row = row or {}
    -- (A kill just heard says more than the ranking's word of the same one.)
    local known = fed and row.name == name and not row.fed and now - row.at < self.FRESH_SEC
    if row.name ~= name then row.key, row.name = name:lower(), name end
    if not known then row.at, row.fed = now, fed end
    table.insert(list, 1, row)
end

-- 3.0.1: an enemy heard, or seen by us, at that place: for the Layers window only, nothing is sent.
function Gate:NoteFoe(key, name, now, fed)
    local sync = Overlord.Sync
    if not key or not name or (sync and sync.IsDeniedKillContributor and sync:IsDeniedKillContributor(name)) then return end
    self:NoteFighter(key, name, now, fed, self.foes, self.FOES_MAX)
end

-- How many enemies and allies were heard at that place.
function Gate:Sides(key)
    -- (An ally counts as long as he can be asked: the button beside says the same, JoinView.)
    local now, foes, allies = GetTime(), 0, 0
    for _, w in ipairs(self.foes[key] or {}) do if now - w.at <= self.FOE_SEC then foes = foes + 1 end end
    local list = self.fighters[key] or {}
    for _, w in ipairs(list) do if now - w.at <= self.READY_SEC then allies = allies + 1 end end
    for _, w in ipairs(self.witnesses["b." .. key] or {}) do
        local twice = false
        for _, f in ipairs(list) do if f.key == w.key and now - f.at <= self.READY_SEC then twice = true break end end
        if not twice and now - w.at <= self.WITNESS_SEC then allies = allies + 1 end
    end
    return foes, allies
end

-- The places where somebody was heard, for the window. Ours first, then those with an ally to ask,
-- then by name: never by number.
function Gate:Places()
    local list, done, FA, here = {}, {}, Overlord.FrontActivity, self:LocalFight()
    for from = 1, 2 do
        for key in pairs(from == 1 and self.foes or self.fighters) do
            local label = not done[key] and FA and FA.FightLabel and FA:FightLabel(key)
            done[key] = true
            local foes, allies = self:Sides(key)
            if label and foes + allies > 0 then
                list[#list + 1] = { key = key, label = label, foes = foes, allies = allies, here = key == here }
            end
        end
    end
    table.sort(list, function(a, b)
        if a.here ~= b.here then return a.here end
        if (a.allies > 0) ~= (b.allies > 0) then return a.allies > 0 end
        if a.label ~= b.label then return a.label < b.label end
        return a.key < b.key
    end)
    return list
end

-- Their names, newest first, max a side: { name, age, fed, seen (our own screen shows him) }, and how
-- many more. fed: from the ranking, dated again by each who passes it on: no figure is true.
function Gate:HeardAt(key, max)
    local now, here = GetTime(), key == self:LocalFight()
    local function names(list, life)
        local out, more = {}, 0
        for _, w in ipairs(list or {}) do
            if now - w.at <= life then
                if #out < max then
                    out[#out + 1] = { name = w.name, age = now - w.at, fed = w.fed, seen = here and self:Sees(w.key) }
                else
                    more = more + 1
                end
            end
        end
        return out, more
    end
    local foes, moreFoes = names(self.foes[key], self.FOE_SEC)
    local allies, moreAllies = names(self.fighters[key], self.READY_SEC)
    for _, w in ipairs(self.witnesses["b." .. key] or {}) do
        local twice = now - w.at > self.WITNESS_SEC
        for _, a in ipairs(allies) do twice = twice or a.name == w.name end
        if not twice and #allies < max then allies[#allies + 1] = { name = w.name, age = now - w.at } end
    end
    return foes, moreFoes, allies, moreAllies
end

-- The ally who says he sees this capturer now, if any.
function Gate:SeenBy(place, name)
    -- (A keep: any member of the enemy raid, as WitnessFor.)
    local now, key, site = GetTime(), KeyOf(name), place:sub(1, 1) == "o"
    for _, w in ipairs(self.witnesses[place] or {}) do
        if now - w.at <= self.WITNESS_SEC and (site or w.enemyKey == key) then return w.name end
    end
end

-- The allies heard killing on that zone's map lately, max at most: a call for help goes to them first
-- (SyncDirectory).
function Gate:HeardIn(map, max)
    local FA, names, now = Overlord.FrontActivity, {}, GetTime()
    local key = map and FA and FA.FightKey and FA:FightKey("#" .. map)
    for _, w in ipairs(key and self.fighters[key] or {}) do
        if #names < max and not w.fed and now - w.at <= self.KILL_SEC then names[#names + 1] = w.name end
    end
    return names
end

-- A kill total heard, or ours, with where it was made (GuildKillAlert), on every kill. Allies are kept
-- for every place, battle or not: the Join buttons of Recent activity ask them.
function Gate:NoteKill(name, faction, zoneRef, fed)
    local FA = Overlord.FrontActivity
    if (faction ~= "Alliance" and faction ~= "Horde") or Overlord.InstanceSuspended or not (FA and FA.FightKey) then return end
    local key = FA:FightKey(zoneRef)
    if not key then return end
    local now = GetTime()
    if faction ~= Overlord.PlayerFaction then return self:NoteFoe(key, name, now, fed) end
    if name == Me() then
        self.ownKill = { key = key, at = now }
        local on = self.fights[key]
        if on and now - on <= self.FIGHT_SEC and self:InFight(key) then self:ArmSay("b." .. key, now) end
        return
    end
    self:NoteFighter(key, name, now, fed)
    -- (A click waits for somebody who fights there: a member of a raid only shows by his kills.)
    local CA = Overlord.CallAnswer
    if CA and CA.wish then pcall(CA.OnWitness, CA, "b." .. key) end
end

-- His own word of the last 180 s (Core SHARD_PEER_TTL), read straight from the table: GetKnownPlayerShard would clean up a
-- missing player at every paint. (0, "no mark", is no mark.)

local function MarkOf(w)
    if w.mark then return w.mark end
    local shard = Overlord.Shard
    local said = shard and shard.saidMarks and shard.saidMarks[w.name]
    if not said or GetTime() - (shard.knownShardSaidAt[w.name] or -1e9) > 180 then return nil end
    return shard:ValidMark(said)
end
local function IsOurs(mark)
    local shard = Overlord.Shard
    return mark ~= nil and shard ~= nil and shard.IsOurLayer ~= nil and shard:IsOurLayer(mark)
end
local function Tried(asked, w, now) return asked ~= nil and asked[w.key] ~= nil and now - asked[w.key] < 120 end

-- Who to ask for that battle: an ally who said he is there, the same guild's first, else one whose
-- kills there we heard of (spread: any of those heard live a moment ago, or everybody would ask the
-- same one). Never an ally proven on our own layer: he is the second result, and then only one who
-- carries another mark is worth asking.
function Gate:FighterFor(key, asked, guild, spread)
    local now, ours, marked = GetTime(), nil, nil
    local lb = Overlord.Leaderboard
    local function free(w, life)
        if now - w.at > life then return false end
        local mark = MarkOf(w)
        if IsOurs(mark) then ours = ours or w return false end
        if Tried(asked, w, now) then return false end
        if mark then marked = marked or w end
        return true
    end
    local function mate(w)
        local info = guild and lb and lb.playerInfo and lb.playerInfo[w.name]
        return info ~= nil and info ~= false and info.guild == guild
    end
    local function pick(list, life)
        local first
        for _, w in ipairs(list or {}) do
            if free(w, life) then
                if mate(w) then return w end
                first = first or w
            end
        end
        return first
    end
    local witness = pick(self.witnesses["b." .. key], self.WITNESS_SEC)
    local list = self.fighters[key]
    local fighter = pick(list, self.KILL_SEC)
    -- (A guild on a rampage: its own members before anybody else, wherever an ally of our layer is.)
    if witness and mate(witness) then return witness end
    if fighter and mate(fighter) then return fighter end
    -- (An ally of ours there says nothing of the layer of a guild on a rampage.)
    if ours and (marked or not guild) then return marked, ours end
    if witness then return witness end
    if spread and not guild and fighter then
        -- (From afar, all the names may come from the ranking: one of those of the minute, then.)
        local n, chosen, fedCount, fedChosen = 0, nil, 0, nil
        for _, w in ipairs(list) do
            if now - w.at <= self.FRESH_SEC and free(w, self.KILL_SEC) then
                if w.fed then
                    fedCount = fedCount + 1
                    if math.random(fedCount) == 1 then fedChosen = w end
                else
                    n = n + 1
                    if math.random(n) == 1 then chosen = w end
                end
            end
        end
        fighter = chosen or fedChosen or fighter
    end
    return fighter, not fighter and ours or nil
end

-- For a Join button: is there an ally to ask, is one there on our own layer, how many were heard.
-- (Painted for every row: no table, no closure.)
function Gate:JoinView(key, asked)
    local now, count, any, marked, ours = GetTime(), 0, false, false, false
    local told, list = self.witnesses["b." .. key], self.fighters[key]
    for from = 1, 2 do
        local rows = from == 1 and told or from == 2 and list or nil
        for i = 1, rows and #rows or 0 do
            local w = rows[i]
            local twice = false
            if from == 2 and told then
                for j = 1, #told do
                    if told[j].key == w.key and now - told[j].at <= self.WITNESS_SEC then twice = true break end
                end
            end
            if not twice and now - w.at <= (from == 1 and self.WITNESS_SEC or self.KILL_SEC) then
                local mark = MarkOf(w)
                local here = IsOurs(mark)
                if here then ours = true end
                -- (Counted while he can still be asked: a grey button never says "allies there".)
                if here or from == 1 or now - w.at <= self.READY_SEC then
                    count = count + 1
                    if not here and not Tried(asked, w, now) then
                        any = true
                        if mark then marked = true end
                    end
                end
            end
        end
    end
    if ours then any = marked end
    return any, ours, count
end

-- What ends the chat line of a battle or a rampage: the layer an ally fights on there, and "Join".
function Gate:FightTail(key, guild)
    local L, shard, CA = Overlord.L or {}, Overlord.Shard, Overlord.CallAnswer
    if not (CA and CA.FightLink) then return "" end
    local w, ours = self:FighterFor(key, nil, guild)
    local mark = w and w.mark
    if ours and not w then
        return L.GATE_FIGHT_OURS and " " .. L.GATE_FIGHT_OURS or ""
    end
    local code = mark and shard and shard.DisplayCode and shard:DisplayCode(mark)
    return (code and L.GATE_FIGHT_AT and " " .. string.format(L.GATE_FIGHT_AT, code) or "") .. CA:FightLink(key, guild)
end

-- A sentence follows this line: what it still lacks to end, in the language of our texts.
local function EndOf(text)
    if text:find("[%.!%?]$") or text:sub(-3) == "\239\188\129" or text:sub(-3) == "\227\128\130" then return "" end
    return tostring((Overlord.L or {}).GATE_FIGHT_AT):sub(-3) == "\227\128\130" and "\227\128\130" or "."
end

-- The chat line itself: at once when an ally there is known (or we are there), else FIGHT_WAIT
-- seconds later, the time for one to say so. say: prints the line it is given. Whatever goes wrong
-- here, the line is said.
function Gate:TellFight(key, text, say, guild)
    if type(key) ~= "string" or not self:Split("b." .. key) then say(text) return end
    -- (An older line of this battle still waits: it goes first.)
    local older = self.telling[key]
    if older then older() end
    pcall(self.NoteFight, self, key)
    local ok, there = pcall(self.InFight, self, key)
    if ok and there then say(text) return end
    local told
    local function tell()
        if told then return end
        told = true
        if self.telling[key] == tell then self.telling[key] = nil end
        if InInstance() then return end
        local fine, tail = pcall(self.FightTail, self, key, guild)
        if not fine or tail == "" then say(text) return end
        say(text .. (tail:find("^ |c") and "" or EndOf(text)) .. tail)
    end
    local known = self.witnesses["b." .. key]
    if known and known[1] and GetTime() - known[1].at <= self.WITNESS_SEC then return tell() end
    self.telling[key] = tell
    C_Timer.After(self.FIGHT_WAIT, tell)
end

-- ---------------------------------------------------------------------------
-- Witnesses heard
-- ---------------------------------------------------------------------------

-- name: an ally who sees the capturer `enemyName` of this place, or (mark) fights in this battle.
-- at: when he said it.
function Gate:HearWitness(place, enemyName, name, at, mark)
    local kind = self:Split(place)
    local key, canon = KeyOf(name)
    local enemyKey = kind == "b" or KeyOf(enemyName)
    local sync, now = Overlord.Sync, GetTime()
    at = math.min(now, tonumber(at) or now)
    if not kind or not key or not enemyKey or now - at > self.WITNESS_SEC or canon == Me()
        or (sync.IsDeniedKillContributor and sync:IsDeniedKillContributor(canon)) then return false end
    local list, kept = self.witnesses[place] or {}, {}
    for _, w in ipairs(list) do
        if w.key ~= key and now - w.at <= self.WITNESS_SEC then kept[#kept + 1] = w end
    end
    table.insert(kept, 1, { key = key, name = canon, enemyKey = enemyKey, at = at, mark = mark })
    while #kept > self.WITNESS_MAX do table.remove(kept) end
    self.witnesses[place] = kept
    self:ArmSweep()
    -- A player clicked "Join" before anybody was known: his request leaves now.
    local CA = Overlord.CallAnswer
    if CA and CA.OnWitness then pcall(CA.OnWitness, CA, place) end
    return true
end

-- The witness to ask for this capture, the latest heard first; asked: when each was tried. (For a
-- battle, enemyName is the guild on a rampage there, if any; second result and spread: FighterFor.)
function Gate:WitnessFor(place, enemyName, asked, spread)
    if IsFight(place) then return self:FighterFor(tostring(place):sub(3), asked, enemyName, spread) end
    local enemyKey, now = KeyOf(enemyName), GetTime()
    local site = tostring(place):sub(1, 1) == "o"
    for _, w in ipairs(self.witnesses[place] or {}) do
        if now - w.at <= self.WITNESS_SEC and (site or w.enemyKey == enemyKey)
            and not (asked and asked[w.key] and now - asked[w.key] < 120) then return w end
    end
end

local function Parse(payload)
    local version, pool, ts, code, witness, place, enemy, mark = strsplit(":", payload, 8)
    if version ~= "1" or pool ~= SB.Pool() or SB.FactionOf(code) ~= Overlord.PlayerFaction then return nil end
    ts = SB.Int(ts)
    local age = ts and SB.ServerNow() - ts
    if not age or age < -30 or age > Gate.TELL_SEC then return nil end
    if not Gate:Split(place) or not KeyOf(witness) then return nil end
    if IsFight(place) then enemy, mark = nil, enemy elseif not KeyOf(enemy) then return nil end
    local shard = Overlord.Shard
    return ts, witness, place, enemy, shard and shard.ValidMark and shard:ValidMark(mark) or nil
end

function Gate:OnReceive(kind, payload, sender, channel)
    if kind ~= "LW" or channel ~= "BETA" or type(payload) ~= "string" or InInstance() or not SB or not SB.Net() then return end
    local ts, witness, place, enemy, mark = Parse(payload)
    -- (His own word only: a line in somebody else's name is dropped.)
    if not ts or KeyOf(sender) ~= KeyOf(witness) then return end
    local at = GetTime() - math.max(0, SB.ServerNow() - ts)
    if self:HearWitness(place, enemy, witness, at, mark) and enemy and mark then
        local _, canon = KeyOf(enemy)
        Overlord.Shard:MeetBySight(canon, mark, at)
    end
end

-- What the member-list chain may pass on (SyncDirectory): one witness per place, enemy and couple
-- of minutes, whoever he is.
function Gate:ChainKey(payload)
    if type(payload) ~= "string" or not SB then return nil end
    local ts, _, place, enemy = Parse(payload)
    if not ts then return nil end
    local enemyKey = enemy and tostring(place):sub(1, 1) ~= "o" and KeyOf(enemy) or ""
    return "LW|" .. place .. "|" .. enemyKey .. "|" .. math.floor(ts / self:AgainSec(place))
end

-- ---------------------------------------------------------------------------
-- The Layers OL window's list
-- ---------------------------------------------------------------------------

function Gate:PlaceLabel(place)
    local kind, id = self:Split(place)
    if kind == "b" then
        return Overlord.FrontActivity:FightLabel(id)
    elseif kind == "o" then
        local OP = Overlord.Outpost
        local site = OP:GetSite(id)
        return OP.GetDisplayName and OP:GetDisplayName(site) or id
    elseif kind == "z" then
        local fronts = Overlord.Fronts
        local zone, front
        if fronts and fronts.GetZone then zone, front = fronts:GetZone(id) end
        local label = zone and zone.name or id
        local map = front and front.mapName
        return type(map) == "string" and map ~= "" and map ~= label and (label .. " (" .. map .. ")") or label
    end
    return tostring(place)
end

local function RowBefore(a, b)
    if a.near ~= b.near then return a.near end
    if (a.final ~= nil) ~= (b.final ~= nil) then return a.final == nil end
    if a.since ~= b.since then return a.since > b.since end
    return a.place < b.place
end

-- The captures of the moment, those of the front we stand on first: at most LIST_MAX rows of
-- { place, label, name, faction, enemy, mark, ours, final }.
function Gate:List()
    local now, list, sync = GetTime(), {}, Overlord.Sync
    local fronts, shard = Overlord.Fronts, Overlord.Shard
    for place, row in pairs(self.rows) do
        local kind, id = self:Split(place)
        -- (A keep or an outpost our side has taken: over, nobody is asked for it any more.)
        local st = kind == "o" and row.faction == Overlord.PlayerFaction and Overlord.Outpost
            and Overlord.Outpost.GetState and Overlord.Outpost:GetState(id)
        local taken = st and st.status and st.status ~= "in_progress"
        if not taken and self:IsLive(row, now) and row.name ~= Me() then
            local near = kind == "z" and Overlord.InActiveFront == true and fronts and fronts.GetZone
                and (select(2, fronts:GetZone(id)) or {}).id == fronts.activeFrontId or false
            local mark = sync and sync.CaptureMarkFor and sync:CaptureMarkFor(kind, id, row.name) or nil
            local enemy = row.faction ~= Overlord.PlayerFaction
            list[#list + 1] = { place = place, label = self:PlaceLabel(place), name = row.name, faction = row.faction,
                enemy = enemy, mark = mark, near = near, final = row.final, since = row.since,
                ours = (enemy and self:Sees(row.key)) or (mark ~= nil and shard and shard.IsOurLayer and shard:IsOurLayer(mark)) or false }
        end
    end
    table.sort(list, RowBefore)
    while #list > self.LIST_MAX do table.remove(list) end
    return list
end

-- ---------------------------------------------------------------------------
-- Upkeep, the game's own move, instances
-- ---------------------------------------------------------------------------

function Gate:Sweep()
    local now, left = GetTime(), 0
    for place, row in pairs(self.rows) do
        if self:IsLive(row, now) then left = left + 1 else self:Drop(place) end
    end
    for place, host in pairs(self.host) do if now - host.at > self.HOST_SEC then self.host[place] = nil else left = left + 1 end end
    for place, at in pairs(self.shortSince) do if now - at > 60 then self.shortSince[place] = nil end end
    for place, at in pairs(self.saidAt) do if now - at > self:AgainSec(place) then self.saidAt[place] = nil end end
    for place, list in pairs(self.witnesses) do
        if not list[1] or now - list[1].at > self.WITNESS_SEC then self.witnesses[place] = nil else left = left + 1 end
    end
    for key, at in pairs(self.fights) do
        if now - at > self.FIGHT_SEC then self.fights[key] = nil else left = left + 1 end
    end
    for key, list in pairs(self.fighters) do
        if not list[1] or now - list[1].at > self.KILL_SEC then self.fighters[key] = nil else left = left + 1 end
    end
    for key, list in pairs(self.foes) do
        if not list[1] or now - list[1].at > self.FOE_SEC then self.foes[key] = nil else left = left + 1 end
    end
    for id, at in pairs(self.ownTaken) do if now - at > self.OWN_SEC then self.ownTaken[id] = nil end end
    return left
end

-- (One timer at a time, only while something is kept.)
function Gate:ArmSweep()
    if self._sweeping or not C_Timer or not C_Timer.After then return end
    self._sweeping = true
    C_Timer.After(30, function()
        self._sweeping = nil
        if self:Sweep() > 0 then self:ArmSweep() end
    end)
end

-- "Join" was clicked and the request left (CallAnswer): whose layer we are going to.
-- leave: he only wanted the layer (a front point, an enemy, a battle), so the group is left once
-- moved. enemyKey: the enemy he wants to reach. place: the capture or the battle.
-- Several players may be asked in a row: each keeps what he was asked for, and only the one whose
-- group is joined counts. A guild mate whose horn was answered is a group we chose, whatever else
-- was clicked around it.
-- via: named to us by the ally we asked (he passed our request on): his group, only with that ally in it.
function Gate:Follow(name, key, leave, enemyKey, place, via)
    local now, follow = GetTime(), self.follow
    if not follow or follow.joined or now - follow.at > self.ASKED_SEC then
        local names, CA = {}, Overlord.CallAnswer
        -- (A request passed on waits as long as its line does.)
        for id, asked in pairs(follow and not follow.joined and follow.names or {}) do
            if asked.via and now - asked.at < CA.CALL_SEC then names[id] = asked end
        end
        -- (Signed up to a PvP group already: his group first, whoever of it is asked now.)
        local apply = Overlord.GroupFinder and Overlord.GroupFinder.apply
        if apply and apply.key and CA and CA.SigningUp and CA:SigningUp() then
            names[apply.key] = { name = apply.name or apply.key, key = apply.key, leave = false, signed = true, at = now }
        end
        follow = { names = names }
        self.follow = follow
    end
    follow.at, follow.last = now, name
    if not key then return end
    -- (Signed up to that player's PvP group as well: a group he chose.)
    local CA = Overlord.CallAnswer
    local signing = CA and CA.SigningUp and CA:SigningUp(key)
    if signing then leave = false end
    -- (Sign-ups that came to nothing.)
    for id, row in pairs(follow.names) do
        if row.signed and not (CA and CA.SigningUp and CA:SigningUp(id)) then follow.names[id] = nil end
    end
    local asked = follow.names[key]
    if asked and not asked.via then via = nil end
    follow.names[key] = { name = name, key = key, enemy = enemyKey, place = place, via = via, at = now,
        signed = signing or nil, leave = leave == true and (asked == nil or asked.leave) }
end

-- He signs up to that player's PvP group (GroupFinder): from now on a group he chose, whoever else
-- in it was asked for a layer.
function Gate:Unfollow(key, name)
    local follow = self.follow
    if follow and not follow.joined and key then
        follow.names[key] = { name = name or key, key = key, leave = false, signed = true, at = GetTime() }
    end
end

function Gate:EndFollow()
    self.follow = nil
    self:HideReminder()
    if type(OverlordCharDB) == "table" then OverlordCharDB.layerVisit = nil end
end

-- Do we stand where this capture or battle is? (nil: a horn, no place to compare with.)
function Gate:AtPlace(place)
    local kind, id = self:Split(place)
    if kind == "b" then return self:LocalFight() == id end
    if kind == "z" then
        local fronts = Overlord.Fronts
        local front = fronts and fronts.GetZone and select(2, fronts:GetZone(id))
        return front ~= nil and Overlord.InActiveFront == true and front.id == fronts.activeFrontId
    elseif kind == "o" then
        local OP = Overlord.Outpost
        local on, site
        if OP.IsPlayerOnOutpostMap then on, site = OP:IsPlayerOnOutpostMap() end
        return on and site ~= nil and (site.siteKey or site.id) == id or false
    end
    return place == nil
end

-- The game's invitation is on screen. otherLayer: whether the game says he is on another layer.
-- True: from a player we asked; false: from somebody else; nil: his name is not ours to read.
function Gate:NoteInvite(name, otherLayer)
    if issecretvalue and (issecretvalue(name) or issecretvalue(otherLayer)) then return nil end
    local follow, key = self.follow, KeyOf(name)
    if not key then return nil end
    if not follow or follow.joined then return false end
    follow.inviter = key
    local asked = follow.names[key]
    if not asked then return false end
    -- (Our request waits for his click as long as his line does: his answer, however late.)
    if GetTime() - asked.at < Overlord.CallAnswer.CALL_SEC then follow.at = GetTime() end
    -- (From far away the answer says nothing of the place we are going to.)
    if type(otherLayer) == "boolean" then asked.same = not otherLayer and self:AtPlace(asked.place) end
    return true
end

-- Is the invitation on screen the answer to a click on "Join" of a moment ago (CallAnswer:AutoAccept)?
-- Not while a PvP group we signed up to may still invite us, nor for a leader who took minutes.
function Gate:MayAccept()
    local follow, CA = self.follow, Overlord.CallAnswer
    if not follow or follow.joined or not follow.inviter then return false end
    local asked = follow.names[follow.inviter]
    -- (A horn answered since: the group he chose last. The game's window waits for his own click.)
    if asked and asked.leave then
        for _, other in pairs(follow.names) do
            if not other.leave and other.at > asked.at and GetTime() - other.at <= self.ASKED_SEC then return false end
        end
    end
    return asked ~= nil and not asked.signed and GetTime() - asked.at <= self.ASKED_SEC
        and not (CA and CA.SigningUp and CA:SigningUp())
end

local function Tell(text)
    if text and Overlord.PrintNotification then Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. text) end
end

local function IsMember(name)
    local sync = Overlord.Sync
    return sync ~= nil and sync.IsGroupMember ~= nil and sync:IsGroupMember(name)
end

local function IsHost(asked) return IsMember(asked.name) and (asked.via == nil or IsMember(asked.via)) end

-- Whose group we are in, among those we asked, found once: the one who invited us, else one of them
-- who is in it (his leader may have invited for him). Nil in a group of somebody else.
function Gate:Host(follow)
    if follow.host or not follow.joined then return follow.host end
    -- (We lead: that ally came to us.)
    if Overlord.GroupFinder:IsLeader() then return nil end
    local host = follow.inviter and follow.names[follow.inviter]
    -- (Accepted for us: whoever of those we asked invited us, his place is given back, even when the
    -- ally we asked through him is in no group with us.)
    if host and not IsHost(host) and not (follow.auto and IsMember(host.name)) then host = nil end
    -- (One of them whose group we chose is in it: his group first, whoever invited.)
    if not host or host.leave then
        for _, asked in pairs(follow.names) do
            if (not host or not asked.leave) and IsHost(asked) then host = asked end
        end
    end
    follow.host = host
    -- (Kept with the character: after a /reload the place we were lent is still given back.)
    if host and host.leave and type(OverlordCharDB) == "table" then
        OverlordCharDB.layerVisit = { name = host.name, place = host.place, at = GetServerTime() }
    end
    return host
end

-- Is this member of our group there only for a layer: a player invited without our click (to help us
-- too, but a guild mate), or anybody in the group we were lent a place in? None of them was chosen by
-- the other.
function Gate:IsPasser(name)
    local CA, follow = Overlord.CallAnswer, self.follow
    if not (follow and follow.joined) then follow = nil end
    if not follow and not (CA and (next(CA.guests) or next(CA.helpers))) then return false end
    local key, canon = KeyOf(name)
    if not key or canon == Me() then return false end
    if CA and CA.guests[key] then return true end
    local helper = CA and CA.helpers[key]
    if helper and not helper.mate and GetTime() - helper.at < CA.GUEST_SEC then return true end
    if not follow then return false end
    local host = self:Host(follow)
    if host then return host.leave and IsMember(canon) end
    local asked = follow.names[key]
    return asked ~= nil and asked.leave and not asked.via
end

function Gate:FollowName(follow)
    local CA, host = Overlord.CallAnswer, self:Host(follow)
    return host and host.name or (CA and CA.LeaderName and CA:LeaderName()) or follow.last
end

-- The place we were lent is given back, and we are told why. Never a group we did not ask for the layer.
function Gate:LeaveHost(follow, text)
    if self.follow ~= follow or follow.leaving or InInstance() then return false end
    local host = self:Host(follow)
    local leave = (C_PartyInfo and C_PartyInfo.LeaveParty) or LeaveParty
    if not host or not host.leave or not leave then return false end
    if not Overlord.GroupFinder:IsGrouped() then self:EndFollow() return false end
    follow.leaving = true
    self.leftAt, self.leftKey = follow.moved and GetTime() or nil, host.key
    self.leftVia = host.via and KeyOf(host.via) or nil
    -- (On his layer now: the button of that battle says so until the game moves us again.)
    local texts, stats = Overlord.L or {}, Overlord.CallAnswer and Overlord.CallAnswer.stats
    local fate = follow.moved and "moved" or text == texts.GATE_SAME and "same" or text == texts.GATE_STUCK and "stuck" or nil
    if stats and fate and stats[fate] then stats[fate] = stats[fate] + 1 end
    if follow.moved or text == texts.GATE_SAME then self.reached = { place = host.place, at = GetTime() } end
    Tell(text and string.format(text, host.name))
    pcall(leave, LE_PARTY_CATEGORY_HOME)
    -- (Refused by the game, in a fight for one: again, for five minutes.)
    local tries = 0
    local function again()
        if self.follow ~= follow or InInstance() then return end
        tries = tries + 1
        if not Overlord.GroupFinder:IsGrouped() or tries > 30 then self:EndFollow() return end
        pcall(leave, LE_PARTY_CATEGORY_HOME)
        C_Timer.After(10, again)
    end
    C_Timer.After(10, again)
    return true
end

-- Is that ally's character really there, on our screen?
local function HostInSight(host)
    local raid = Overlord.GroupFinder:IsRaid()
    for i = 1, raid and 40 or 4 do
        local unit = (raid and "raid" or "party") .. i
        if UnitExists(unit) and KeyOf(Overlord:SafeGetUnitName(unit, true)) == host.key then
            return UnitIsVisible(unit) and true or false
        end
    end
    return false
end

function Gate:HostInSight(host)
    if not UnitIsVisible then return false end
    local ok, seen = pcall(HostInSight, host)
    return ok and seen
end

function Gate:Arrived(host) return self:AtPlace(host.place) or self:HostInSight(host) end

-- In the group, and no move yet: we may still be on our way, have been on that layer all along, or
-- the game may not move us at all. One look every 5 s, only then.
function Gate:LookFollow(follow)
    if self.follow ~= follow or follow.moved or follow.leaving or InInstance() then return false end
    if not Overlord.GroupFinder:IsGrouped() then self:EndFollow() return false end
    local L, age, host = Overlord.L or {}, GetTime() - follow.joined, self:Host(follow)
    if not host then
        -- (The names of a new group may come late. Nobody we asked is in it: a group of our own choice.)
        if age < self.SAME_SEC then return true end
        self:EndFollow()
        return false
    end
    if follow.waits then self:SayRefresh(follow) end
    if not host.leave then return false end
    -- (He has left: those who came the same way would stay together for nothing. Two looks in a row:
    -- the names of a group may be unreadable for a moment.)
    if not IsMember(host.name) then
        follow.missed = (follow.missed or 0) + 1
        return follow.missed < 2 or self:LeaveHost(follow, L.GATE_HOST_LEFT) and false
    end
    follow.missed = nil
    local there = self:AtPlace(host.place)
    local seen = self:HostInSight(host)
    -- (Moved at the border of the zone: Overlord knows the front a second or two later.)
    if follow.early and GetTime() - follow.early <= self.EARLY_SEC and (there or seen) then
        follow.moved = GetTime()
        return self:LeaveHost(follow, L.GATE_DONE) and false
    end
    if age >= self.SAME_SEC then
        local met = host.enemy and self.met[host.enemy]
        if seen or (there and ((met and met > follow.joined) or (host.same and not follow.told))) then
            return self:LeaveHost(follow, L.GATE_SAME) and false
        end
    end
    -- (Still on his way: the game moves nobody before he is there.)
    if not there then follow.away = age end
    if age - (follow.away or 0) >= self.STUCK_SEC or age >= self.TRAVEL_SEC then
        return self:LeaveHost(follow, L.GATE_STUCK) and false
    end
    return true
end

function Gate:WatchFollow(follow)
    C_Timer.After(5, function()
        local ok, on = pcall(self.LookFollow, self, follow)
        if on or not ok then
            if GetTime() - follow.joined < self.FOLLOW_SEC and self.follow == follow then self:WatchFollow(follow) end
        end
    end)
end

-- After a /reload, or an instance: still in the group of the ally who lent us a place?
function Gate:Restore()
    if InInstance() or self.follow or type(OverlordCharDB) ~= "table" then return end
    local CA, visit = Overlord.CallAnswer, OverlordCharDB.layerVisit
    if CA and CA.RestoreGuests then CA:RestoreGuests() end
    if type(visit) ~= "table" then return end
    local key, name = KeyOf(visit.name)
    local age = GetServerTime() - (tonumber(visit.at) or 0)
    if not key or age < 0 or age > self.FOLLOW_SEC or not IsMember(name) then OverlordCharDB.layerVisit = nil return end
    local now = GetTime()
    self.follow = { at = now, joined = now, last = name, names = {
        [key] = { name = name, key = key, leave = true, place = self:Split(visit.place) and visit.place or nil } } }
    self:Host(self.follow)
    self:WatchFollow(self.follow)
end

-- ---------------------------------------------------------------------------
-- On screen: the game's refresh message waits for our click
-- ---------------------------------------------------------------------------

-- One line of text on a dark band, no mouse, gone after REMIND_SEC out of combat (the game refuses
-- the click in a fight), at the move, or with the group.
local function Banner(self)
    if self.banner or not UIParent or not CreateFrame then return self.banner end
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetFrameStrata("HIGH")
    f:SetPoint("TOP", UIParent, "TOP", 0, -210)
    f:EnableMouse(false)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0, 0, 0, 0.6)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.text:SetPoint("CENTER")
    f.text:SetTextColor(1, 0.82, 0)
    f:Hide()
    self.banner = f
    return f
end

function Gate:HideReminder()
    self.reminder = nil
    if self.banner then self.banner:Hide() end
end

function Gate:Remind(follow)
    local L, f = Overlord.L or {}, Banner(self)
    if not f or not L.GATE_ALERT or not L.GATE_ALERT_COMBAT then return end
    local row = { left = self.REMIND_SEC }
    self.reminder = row
    local function tick()
        if self.reminder ~= row then return end
        if InInstance() or self.follow ~= follow or follow.moved or follow.leaving then return self:HideReminder() end
        local fight = InCombatLockdown and InCombatLockdown() and true or false
        if not fight then row.left = row.left - 1 end
        if row.left < 0 then return self:HideReminder() end
        if row.fight ~= fight then
            row.fight = fight
            f.text:SetText(string.format(fight and L.GATE_ALERT_COMBAT or L.GATE_ALERT, self:FollowName(follow)))
            f:SetSize((f.text:GetStringWidth() or 0) + 40, (f.text:GetStringHeight() or 0) + 18)
        end
        C_Timer.After(1, tick)
    end
    tick()
    if self.reminder == row then f:Show() end
end

-- Said once in the chat, and on screen each time the game's message opens.
function Gate:SayRefresh(follow)
    local L = Overlord.L or {}
    follow.waits = nil
    if not follow.told then
        follow.told = true
        Tell(L.GATE_REFRESH and string.format(L.GATE_REFRESH, self:FollowName(follow)))
    end
    pcall(self.Remind, self, follow)
end

-- The game moves the players of a group to its leader's layer by itself, at once or after a wait
-- it announces with a button. Only the player clicks that button; we say what it is for.
-- (It also changes a player's layer at many zone borders, group or not: a move counts once there.)
-- category: which group joined or left; a battleground's own group says nothing of ours.
function Gate:OnEvent(event, category)
    local L, follow = Overlord.L or {}, self.follow
    if (event == "GROUP_JOINED" or event == "GROUP_LEFT") and category ~= nil
        and category == LE_PARTY_CATEGORY_INSTANCE then return end
    if event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(5, function() self:Restore() end)
        return
    end
    local group = Overlord.GroupFinder and Overlord.GroupFinder:IsGrouped()
    if follow and GetTime() - (follow.joined or follow.at) > self.FOLLOW_SEC then
        self:EndFollow()
        follow = nil
    end
    if event == "GROUP_JOINED" then
        -- (In a group, whoever it is: the request and the search for somebody else are over.)
        local CA = Overlord.CallAnswer
        if CA then CA.ask, CA.wish, CA.later = nil, nil, nil end
        if follow and (follow.joined or GetTime() - follow.at > self.ASKED_SEC) then
            self:EndFollow()
            follow = nil
        end
        if follow then
            follow.joined = GetTime()
            self:Host(follow)
            for _, asked in pairs(follow.names) do
                if asked.leave then self:WatchFollow(follow) break end
            end
        end
    elseif event == "GROUP_LEFT" then
        if follow and follow.joined then self:EndFollow() end
        local CA = Overlord.CallAnswer
        if CA and CA.OnGroupLeft then CA:OnGroupLeft() end
    elseif event == "SHARD_TRANSFER_IMMINENT" then
        -- (The names of a group just joined may come later: said then, LookFollow.)
        if follow and follow.joined and group and not follow.moved then
            follow.waits = true
            if self:Host(follow) then self:SayRefresh(follow) end
        end
    elseif event == "SHARD_TRANSFER_CANCELLED" then
        if follow then follow.waits = nil end
        self:HideReminder()
    elseif event == "SHARD_TRANSFER" then
        if follow then follow.waits = nil end
        self:HideReminder()
        self:Moved()
        if follow and follow.joined and group then
            if follow.moved or follow.leaving then return end
            local host = self:Host(follow)
            follow.early = GetTime()
            if not host then return end
            if not host.leave then
                Tell(L.GATE_MOVED and string.format(L.GATE_MOVED, host.name))
                self:EndFollow()
            elseif self:Arrived(host) then
                follow.moved = GetTime()
                C_Timer.After(self.LEAVE_SEC, function() self:LeaveHost(follow, L.GATE_DONE) end)
            end
            return
        end
        if not group and self.leftAt and GetTime() - self.leftAt <= self.BACK_SEC then
            Tell(L.GATE_BACK)
            local CA = Overlord.CallAnswer
            if CA and CA.AskAgain then
                CA:AskAgain(self.leftKey)
                if self.leftVia then CA:AskAgain(self.leftVia) end
            end
        end
        self.leftAt = nil
        -- (Between the click and the group, the request goes on.)
        if follow and follow.joined then self:EndFollow() end
    end
end

Gate.EVENTS = { "GROUP_JOINED", "GROUP_LEFT", "SHARD_TRANSFER", "SHARD_TRANSFER_IMMINENT", "SHARD_TRANSFER_CANCELLED", "PLAYER_ENTERING_WORLD" }

function Gate:OnInstanceSuspend()
    self:Moved()
    self:HideReminder()
    self.rows, self.wanted, self.witnesses, self.follow, self.leftAt = {}, {}, {}, nil, nil
    self.fights, self.fighters, self.telling, self.foes = {}, {}, {}, {}
    -- (A dungeon or a raid entered with that group: a group he chose. A battleground is not.)
    local ok, _, kind = pcall(IsInInstance or function() end)
    if ok and (kind == "party" or kind == "raid") then self:EndFollow() end
    if self.frame then self.frame:UnregisterAllEvents() end
end

function Gate:OnInstanceResume()
    if not self.frame then return end
    -- (An event the game does not know raises: the others stay.)
    for _, event in ipairs(self.EVENTS) do pcall(self.frame.RegisterEvent, self.frame, event) end
    if type(OverlordCharDB) == "table" and (OverlordCharDB.layerVisit or OverlordCharDB.layerGuests) then
        C_Timer.After(5, function() self:Restore() end)
    end
end

if CreateFrame then
    Gate.frame = CreateFrame("Frame")
    Gate.frame:SetScript("OnEvent", function(_, event, category) pcall(Gate.OnEvent, Gate, event, category) end)
    Gate:OnInstanceResume()
end

Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["LayerGate.lua"] = function() return { Gate = Gate } end
