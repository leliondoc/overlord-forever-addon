-- BattleReport.lua (2.11.0): a recap of each battle the player took part in.
--
-- A battle opens with our first honorable kill, killing blow or death by a player outside
-- instances, on one front (or one zone of the world), and closes three minutes after the last of
-- them, in an instance, or when we fight somewhere else. It keeps:
--   * our honorable kills, our killing blows and on whom, our deaths and who most likely dealt them;
--   * the kills of our own faction heard at that place meanwhile, by player and by capture point;
--   * the points, outposts and keeps taken there during the battle, read from the map at its end.
-- Nothing is sent and nothing is asked: everything comes from what this client already counts
-- (GuildKillAlert.lua, CombatTracker.lua, FrontActivity.lua). Two players may therefore read two
-- different totals, and the window says so. The last ten are kept, per character, with the one in
-- progress: a /reload does not cut it.
Overlord = Overlord or {}
local BR = { IDLE_SEC = 180, KEEP = 10, MIN_KILLS = 5, ALLIES_MAX = 150, ALLIES_KEPT = 40, NAMES_MAX = 40 }
Overlord.BattleReport = BR
local me, armed

local function Now() return GetServerTime and GetServerTime() or time() end

-- write: a deed of ours (a new character has no saved table yet).
local function Store(write)
    if type(OverlordCharDB) ~= "table" then
        if not write then return nil end
        OverlordCharDB = {}
    end
    local data = OverlordCharDB.battles
    if type(data) ~= "table" or type(data.list) ~= "table" then
        data = { list = {} }
        OverlordCharDB.battles = data
    end
    return data
end

local function Bump(names, name)
    if type(name) ~= "string" or name == "" or name == "?" then return end
    if not names[name] then
        local n = 0
        for _ in pairs(names) do n = n + 1 end
        if n >= BR.NAMES_MAX then return end
    end
    names[name] = (names[name] or 0) + 1
end

-- Where we stand: a capture point, else the front, else the map, as our own kills are told.
local function Place()
    local zones, alert, FA = Overlord.Zones, Overlord.GuildKillAlert, Overlord.FrontActivity
    local zone = zones and zones.GetCurrentPlayerZone and zones:GetCurrentPlayerZone()
    local ref = zone and zone.id
    if not ref and Overlord.InActiveFront and Overlord.Fronts and Overlord.Fronts.activeFrontId then
        ref = "@" .. Overlord.Fronts.activeFrontId
    end
    ref = ref or alert and alert.GetLocalMapRef and alert:GetLocalMapRef() or nil
    return FA and FA.FightKey and FA:FightKey(ref) or nil, zone and zone.id or nil
end

-- ============================================================
-- Closing
-- ============================================================

-- The points taken so far, kept with the battle: the map only remembers the last take of each, and
-- none of them once the front is won. (Read at most every TAKES_SEC: a capture lasts minutes.)
local TAKES_SEC, TAKES_MAX = 20, 20
local function KeepTakes(b, to)
    local FA = Overlord.FrontActivity
    if not (FA and FA.CapturesBetween) then return end
    b.takes = type(b.takes) == "table" and b.takes or {}
    for _, c in ipairs(FA:CapturesBetween(b.key, b.start, to)) do
        local known, oldest = c.all, 1
        for i, t in ipairs(b.takes) do
            known = known or t.zone == c.zone and t.at == c.at
            if t.at < b.takes[oldest].at then oldest = i end
        end
        -- (Full: the oldest gives way, the last takes of a front matter most.)
        local slot = #b.takes < TAKES_MAX and #b.takes + 1 or c.at > b.takes[oldest].at and oldest
        if not known and slot then b.takes[slot] = { zone = c.zone, faction = c.faction, at = c.at } end
    end
end

-- The front of the battle under way is about to be emptied (FrontActivity:KeepClosing): its takes
-- are read now, whatever the pace, as far as the report of this battle will look.
function BR:KeepClosingTakes(frontId)
    local data = type(OverlordCharDB) == "table" and OverlordCharDB.battles
    local b = data and data.open
    if type(b) == "table" and b.key == frontId then KeepTakes(b, b.last + self.IDLE_SEC) end
end

-- The points and sites of this place taken during the battle, latest first.
local function Taken(b)
    local list, FA, OP = {}, Overlord.FrontActivity, Overlord.Outpost
    local to = b.last + BR.IDLE_SEC
    if FA and FA.CapturesBetween then
        for _, c in ipairs(FA:CapturesBetween(b.key, b.start, to)) do
            list[#list + 1] = { zone = not c.all and c.zone or nil, all = c.all, faction = c.faction, at = c.at }
        end
    end
    local onMap = #list
    for _, t in ipairs(type(b.takes) == "table" and b.takes or {}) do
        local known = false
        -- (Several points in one second are one entry of the map, without a name.)
        for i = 1, onMap do known = known or list[i].at == t.at and (list[i].all or list[i].zone == t.zone) end
        if not known then list[#list + 1] = { zone = t.zone, faction = t.faction, at = t.at } end
    end
    local map = tonumber(b.key:match("^#(%d+)$"))
    for siteKey, site in pairs(OP and Overlord.OutpostSites or {}) do
        -- (A keep only names its maps, an outpost those it is drawn on too.)
        local here = site.frontId == b.key or map ~= nil and (site.mapIDs and site.mapIDs[map]
            or site.displayMapIDs and site.displayMapIDs[map])
        local st = here and OP:GetState(siteKey)
        -- Under assault, a site is still the one taken before.
        local assault = st and st.status == "in_progress"
        local at = st and (assault or st.status == "held")
            and tonumber(assault and st.previousClaimedAt or st.claimedAt) or 0
        if at > 0 and at >= b.start and at <= to then
            list[#list + 1] = { site = siteKey, at = at, faction = assault and st.previousOwnerFaction or st.ownerFaction,
                guild = assault and st.previousOwnerGuild or st.ownerGuild }
        end
    end
    table.sort(list, function(x, y)
        if x.at ~= y.at then return x.at > y.at end
        return tostring(x.zone or x.site) < tostring(y.zone or y.site)
    end)
    return list
end

-- The allies as a list, the first of them kept whole, the others counted.
local function Allies(b)
    local lb, list, kills = Overlord.Leaderboard, {}, 0
    for name, ally in pairs(b.allies or {}) do
        local info = lb and lb.playerInfo and lb.playerInfo[name]
        local guild = ally.guild or type(info) == "table" and info.guild or nil
        list[#list + 1] = { name = name, kills = ally.kills, guild = guild ~= "" and guild or nil,
            class = type(info) == "table" and info.class or nil }
        kills = kills + ally.kills
    end
    table.sort(list, function(x, y)
        if x.kills ~= y.kills then return x.kills > y.kills end
        return x.name < y.name
    end)
    -- (Those beyond the list still fought: b.more.)
    return list, kills + (b.more or 0)
end

local function Guilds(allies, own)
    local by, list = {}, {}
    for _, ally in ipairs(allies) do
        if ally.guild then by[ally.guild] = (by[ally.guild] or 0) + ally.kills end
    end
    if own.guild and own.hk > 0 then by[own.guild] = (by[own.guild] or 0) + own.hk end
    for guild, kills in pairs(by) do list[#list + 1] = { guild = guild, kills = kills } end
    table.sort(list, function(x, y)
        if x.kills ~= y.kills then return x.kills > y.kills end
        return x.guild < y.guild
    end)
    return list
end

-- What the window reads. A battle in progress is read the same way as a closed one.
local function Report(b, live)
    local allies, heard = Allies(b)
    local r = { key = b.key, start = b.start, last = b.last, live = live or nil, hk = b.hk,
        blows = math.min(b.blows, b.hk), deaths = b.deaths, heard = heard, players = #allies,
        victims = b.victims, killers = b.killers, spots = b.spots, guild = b.guild,
        guilds = Guilds(allies, b), taken = Taken(b), allies = allies }
    while #allies > BR.ALLIES_KEPT do table.remove(allies) end
    while #r.guilds > 8 do table.remove(r.guilds) end
    while #r.taken > 20 do table.remove(r.taken) end
    return r
end

local function Close(data)
    local b = data.open
    data.open = nil
    if type(b) ~= "table" or type(b.allies) ~= "table" then return end
    local r = Report(b)
    -- (One lone kill or one death is no battle.)
    if r.hk + r.heard + r.deaths < BR.MIN_KILLS then return end
    table.insert(data.list, 1, r)
    while #data.list > BR.KEEP do table.remove(data.list) end
    if Overlord.ToolsUI and Overlord.ToolsUI.Refresh then pcall(Overlord.ToolsUI.Refresh, Overlord.ToolsUI) end
end

-- The battle in progress, once the one that ended is put away.
local function Open(data)
    local b = data.open
    if b and (type(b) ~= "table" or Now() - (tonumber(b.last) or 0) > BR.IDLE_SEC) then Close(data) end
    return data.open
end

-- (One timer, only while a battle runs, moved to the end of the quiet it waits for.)
local function Arm(sec)
    if armed or not (C_Timer and C_Timer.After) then return end
    armed = true
    C_Timer.After(sec, function()
        armed = nil
        local data = Store()
        local b = data and Open(data)
        if b then Arm(math.max(1, b.last + BR.IDLE_SEC + 1 - Now())) end
    end)
end

-- Once the map is read again after a /reload or a login (Core.lua): the battle that was running
-- goes on, or is put away when its quiet has passed.
function BR:Resume()
    local data = Store()
    local b = data and Open(data)
    if b then Arm(math.max(1, b.last + self.IDLE_SEC + 1 - Now())) end
end

-- ============================================================
-- What happens in it
-- ============================================================

-- Our own deed: the battle of this place, opened when there is none. nil where nothing is kept.
function BR:Touch()
    if Overlord.InstanceSuspended then return nil end
    local data = Store(true)
    local key, spot = Place()
    if not data or not key then return nil end
    local b, at = Open(data), Now()
    if b and b.key ~= key then
        Close(data)
        b = nil
    end
    if not b then
        local sync, OP = Overlord.Sync, Overlord.Outpost
        me = sync and sync.GetPlayerFullName and sync:GetPlayerFullName() or nil
        local guild = OP and OP.GetLocalPlayerGuild and OP:GetLocalPlayerGuild() or nil
        b = { key = key, start = at, last = at, hk = 0, blows = 0, deaths = 0, guild = guild ~= "" and guild or nil,
            victims = {}, killers = {}, allies = {}, spots = {}, count = 0 }
        data.open = b
    end
    b.last = at
    if at - (tonumber(b.takesAt) or 0) >= TAKES_SEC then
        b.takesAt = at
        KeepTakes(b, at)
    end
    Arm(self.IDLE_SEC + 1)
    return b, spot
end

-- Our honorable kills (CombatTracker CreditHonorableKills; never those of a counter catching up).
function BR:NoteHonor(count)
    local b, spot = self:Touch()
    if not b then return end
    b.hk = b.hk + count
    if spot then b.spots[spot] = (b.spots[spot] or 0) + count end
end

-- Our killing blow on a player (CombatTracker ProcessKill).
function BR:NoteBlow(victim)
    local b = self:Touch()
    if not b then return end
    b.blows = b.blows + 1
    Bump(b.victims, victim)
end

-- Our death (CombatTracker OnPlayerDead). killer: the most likely one, or nil: a death nobody of
-- the other side explains counts in the battle of this place, and opens none.
function BR:NoteDeath(killer)
    if Overlord.InstanceSuspended then return end
    local data = Store(true)
    if not killer then
        local running = Open(data)
        if not running or running.key ~= (Place()) then return end
    end
    local b = self:Touch()
    if not b then return end
    b.deaths = b.deaths + 1
    Bump(b.killers, killer)
end

-- Kills of another player heard with their place, once each (GuildKillAlert FightDelta): one look
-- at the battle in progress, and nothing at all without one.
function BR:NoteHeard(name, faction, guild, zoneRef, kills)
    local data = type(OverlordCharDB) == "table" and OverlordCharDB.battles
    local b = data and data.open
    if not b or faction ~= Overlord.PlayerFaction or Overlord.InstanceSuspended then return end
    if not me then
        local sync = Overlord.Sync
        me = sync and sync.GetPlayerFullName and sync:GetPlayerFullName() or nil
    end
    if name == me or Now() - b.last > self.IDLE_SEC then return end
    local FA = Overlord.FrontActivity
    if not FA or FA:FightKey(zoneRef) ~= b.key then return end
    local ally = b.allies[name]
    if not ally and b.count < self.ALLIES_MAX then
        ally = { kills = 0 }
        b.allies[name], b.count = ally, b.count + 1
    end
    if ally then
        ally.kills = ally.kills + kills
        if type(guild) == "string" and guild ~= "" then ally.guild = guild end
    else
        b.more = (b.more or 0) + kills
    end
    if zoneRef:find("^%w") then b.spots[zoneRef] = (b.spots[zoneRef] or 0) + kills end
end

-- ============================================================
-- Read
-- ============================================================

-- The battles, latest first, the one in progress at the head once it is worth telling.
function BR:List()
    local data, list = Store(), {}
    if not data then return list end
    local b = Open(data)
    if b then
        local r = Report(b, true)
        if r.hk + r.heard + r.deaths >= self.MIN_KILLS then list[1] = r end
    end
    for _, r in ipairs(data.list) do list[#list + 1] = r end
    return list
end

function BR:Latest()
    local data = Store()
    return data and data.list[1] or nil
end

function BR:PlaceName(key)
    local FA = Overlord.FrontActivity
    return FA and FA.FightLabel and FA:FightLabel(key) or "?"
end

function BR:PointName(id)
    local fronts = Overlord.Fronts
    local zone = fronts and fronts.GetZone and fronts:GetZone(id)
    return type(zone) == "table" and zone.name or tostring(id)
end

-- { name = n } as a list, the highest first.
function BR.Ranked(names)
    local list = {}
    for name, n in pairs(names or {}) do list[#list + 1] = { name = name, n = n } end
    table.sort(list, function(x, y)
        if x.n ~= y.n then return x.n > y.n end
        return x.name < y.name
    end)
    return list
end

function BR:OnInstanceSuspend()
    local data = Store()
    if data and data.open then Close(data) end
end
