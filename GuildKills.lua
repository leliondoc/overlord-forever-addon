-- GuildKills.lua (3.0.0): how many killing blows this character dealt to each enemy guild.
--
-- Fed by our own killing blow (CombatTracker.lua, ProcessKill): the only kill the game gives us
-- with a victim. An assist has no name, so it is not counted here, and the window says so.
--   * The guild is read on the victim still in sight, else from the ranking, by direct lookups.
--   * Neither knows it: the kill goes to "unknown guild". The name is kept a quarter of an hour and
--     looked up again; the kill moves if its guild turns up. It is never guessed.
--   * One guild can be tracked: the window puts it first and shows its count above the list.
-- Nothing is sent and nothing is asked. Kept per character (OverlordCharDB.guildKills), so two
-- characters, or two campaigns, never mix. Shown in the guild window (GuildKillsUI.lua).
Overlord = Overlord or {}
local GK = { MAX_GUILDS = 200, MAX_PENDING = 40, PENDING_SEC = 900, RETRY = { 10, 60, 300 } }
Overlord.GuildKills = GK

local WEEK_SEC = 7 * 86400
-- (The same reset can be read up to 39 hours apart, guessed then told: a new week is further than that.)
local WEEK_GAP = 48 * 3600

local function Now() return GetServerTime and GetServerTime() or time() end
local function Stopped() return Overlord.InstanceSuspended or (IsInInstance and IsInInstance()) or false end
local function Count(v) return math.max(0, math.floor(tonumber(v) or 0)) end
local function Size(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- ============================================================
-- The save
-- ============================================================

-- A save read for the first time: what is not a count leaves it.
local function Check(d)
    for _, name in ipairs({ "guilds", "pending", "unknown" }) do
        if type(d[name]) ~= "table" then d[name] = {} end
    end
    local now = Now()
    d.since, d.week = Count(d.since), tonumber(d.week)
    if d.since == 0 or d.since > now then d.since = now end
    d.unknown.all, d.unknown.week = Count(d.unknown.all), Count(d.unknown.week)
    for key, g in pairs(d.guilds) do
        if type(key) ~= "string" or type(g) ~= "table" or type(g.name) ~= "string" or Count(g.all) == 0 then
            d.guilds[key] = nil
        else
            g.all, g.week, g.last = Count(g.all), Count(g.week), math.min(Count(g.last), now)
        end
    end
    for name, p in pairs(d.pending) do
        if type(name) ~= "string" or type(p) ~= "table" or Count(p.n) == 0 then
            d.pending[name] = nil
        else
            p.n, p.week, p.at = Count(p.n), Count(p.week), Count(p.at)
        end
    end
    if not d.guilds[d.track or ""] then d.track = nil end
end

-- The counts of the week start afresh at the addon's own weekly reset.
local function Roll(d)
    local week = Count(Overlord.GetCurrentCampaignStartTs and Overlord:GetCurrentCampaignStartTs())
    if d.week and Overlord.IsCampaignWeekGuessed and Overlord:IsCampaignWeekGuessed() then
        -- (The game has not told the reset yet: only whole weeks from the one we know.)
        week = d.week + math.max(0, math.floor((Now() - d.week) / WEEK_SEC)) * WEEK_SEC
    end
    if week <= 0 then return end
    -- (An earlier one, or the same told a little apart, only corrects the one we had.)
    if d.week and week - d.week > WEEK_GAP then
        d.unknown.week = 0
        for _, g in pairs(d.guilds) do g.week = 0 end
        for _, p in pairs(d.pending) do p.week = 0 end
        GK._list = nil
    end
    d.week = week
end

-- write: a kill of ours (a new character has no saved table yet).
local function Store(write)
    if type(OverlordCharDB) ~= "table" then
        if not write then return nil end
        OverlordCharDB = {}
    end
    local d = OverlordCharDB.guildKills
    if type(d) ~= "table" then
        if not write then return nil end
        d = {}
        OverlordCharDB.guildKills = d
    end
    if GK._checked ~= d then
        Check(d)
        GK._checked, GK._list = d, nil
    end
    Roll(d)
    return d
end

-- Something changed: the list is made again when it is next read. (Two of the window's tabs show it.)
local function Touch()
    GK._list = nil
    local UI = Overlord.GuildHallUI
    if UI and UI.MarkDirty and UI.activeTab ~= "week" then UI:MarkDirty() end
end

-- ============================================================
-- Whose guild
-- ============================================================

local function Clean(guild)
    if guild == nil or canaccessvalue and not canaccessvalue(guild) or type(guild) ~= "string" then return nil end
    guild = guild:gsub("[|%c]", ""):match("^%s*(.-)%s*$")
    return guild ~= "" and guild or nil
end

-- The victim as the game still shows him. Nil says nothing: no guild, or not loaded yet.
local function GuildInSight(guid)
    if not (guid and Overlord.SafeGetGuildInfo) then return nil end
    local unit
    if UnitTokenFromGUID then
        local ok, token = pcall(UnitTokenFromGUID, guid)
        unit = ok and token or nil
    end
    for _, token in ipairs({ "target", "mouseover" }) do
        if unit then break end
        local ok, same = pcall(function() return UnitGUID(token) == guid end)
        if ok and same then unit = token end
    end
    return unit and Clean(Overlord:SafeGetGuildInfo(unit)) or nil
end

-- One guild, one line: the ranking cuts a name at 24 bytes and drops a few signs, so a long Cyrillic
-- name read in sight and the same one read there share this key.
local function KeyOf(guild)
    guild = guild:gsub("[=:,]", ""):match("^%s*(.-)%s*$")
    local cut = 24
    while (guild:byte(cut + 1) or 0) >= 128 and guild:byte(cut + 1) < 192 do cut = cut - 1 end
    return guild:sub(1, cut):match("^(.-)%s*$"):lower()
end

local function GuildInRanking(name)
    local lb = Overlord.Leaderboard
    if not (lb and lb.GetHotPlayerGuildState) then return nil end
    local ok, guild = pcall(lb.GetHotPlayerGuildState, lb, name)
    return ok and Clean(guild) or nil
end

-- ============================================================
-- Counting
-- ============================================================

-- Full: the guild killed the least leaves, the oldest of them first; never the tracked one.
local function MakeRoom(d)
    if Size(d.guilds) < GK.MAX_GUILDS then return end
    local out
    for key, g in pairs(d.guilds) do
        local o = out and d.guilds[out]
        if key ~= d.track and (not o or g.all < o.all or g.all == o.all and g.last < o.last) then out = key end
    end
    if out then d.guilds[out] = nil end
end

local function Add(d, guild, all, week, at)
    local key = KeyOf(guild)
    local g = d.guilds[key]
    if not g then
        MakeRoom(d)
        g = { name = guild, all = 0, week = 0, last = 0 }
        d.guilds[key] = g
    end
    -- (The whole name stays, once seen.)
    if #guild >= #g.name then g.name = guild end
    g.all, g.week, g.last = g.all + all, g.week + week, math.max(g.last, at)
end

-- The guild of a victim turned up: his kills leave the unknown ones. (Not those of an older session:
-- he may have changed guild since. The last look comes five minutes late at most.)
local function Settle(d, name, guild)
    local p = d.pending[name]
    if not p then return end
    d.pending[name] = nil
    if math.abs(Now() - p.at) > GK.PENDING_SEC + 300 then return end
    d.unknown.all = math.max(0, d.unknown.all - p.n)
    d.unknown.week = math.max(0, d.unknown.week - p.week)
    Add(d, guild, p.n, p.week, p.at)
end

local function Wait(d, name, at)
    local p = d.pending[name]
    if not p then
        if Size(d.pending) >= GK.MAX_PENDING then
            local oldest
            for other, o in pairs(d.pending) do
                if not oldest or o.at < d.pending[oldest].at then oldest = other end
            end
            d.pending[oldest] = nil
        end
        p = { n = 0, week = 0 }
        d.pending[name] = p
    end
    p.n, p.week, p.at = p.n + 1, p.week + 1, at
end

-- One timer, only while a name waits: 10 s, a minute, then every five.
local function Arm(step)
    if not (C_Timer and C_Timer.After) then return end
    local turn = {}
    GK._turn, GK._step = turn, step
    C_Timer.After(GK.RETRY[step], function()
        if GK._turn == turn then
            GK._turn = nil
            GK:Sweep(step)
        end
    end)
end

-- The names that wait, looked up again. They are 40 at most.
function GK:Sweep(step)
    if Stopped() then return end
    local d = Store(false)
    if not d then return end
    local names, now, moved = {}, Now(), false
    for name in pairs(d.pending) do names[#names + 1] = name end
    for _, name in ipairs(names) do
        local guild = GuildInRanking(name)
        if guild then
            Settle(d, name, guild)
            moved = true
        elseif math.abs(now - d.pending[name].at) >= self.PENDING_SEC then
            d.pending[name] = nil
        end
    end
    if next(d.pending) then Arm(math.min((step or 0) + 1, #self.RETRY)) end
    if moved then Touch() end
end

-- Our killing blow on an enemy player ("?": the game hid his name).
function GK:NoteBlow(name, guid)
    if Stopped() then return end
    local d, at = Store(true), Now()
    if canaccessvalue and not canaccessvalue(name) or type(name) ~= "string" or name == "" or name == "?" then name = nil end
    -- (A hidden value read there is no guild, never a lost kill.)
    local ok, guild = pcall(GuildInSight, guid)
    guild = ok and guild or name and GuildInRanking(name)
    if guild then
        if name then Settle(d, name, guild) end
        Add(d, guild, 1, 1, at)
    else
        d.unknown.all, d.unknown.week = d.unknown.all + 1, d.unknown.week + 1
        if name then
            Wait(d, name, at)
            if not self._turn or self._step > 1 then Arm(1) end
        end
    end
    Touch()
end

-- ============================================================
-- What the window reads
-- ============================================================

-- The guilds, the most killed first, with their place; the tracked one in front, at its own place.
-- Second value: the kills of unknown guild { all, week }.
function GK:List()
    local d = Store(false)
    if not d then return {}, { all = 0, week = 0 } end
    if not self._list then
        local list = {}
        for key, g in pairs(d.guilds) do
            list[#list + 1] = { key = key, name = g.name, all = g.all, week = g.week, last = g.last, tracked = key == d.track }
        end
        table.sort(list, function(a, b)
            if a.all ~= b.all then return a.all > b.all end
            if a.last ~= b.last then return a.last > b.last end
            return a.key < b.key
        end)
        for i, g in ipairs(list) do g.place = i end
        for i, g in ipairs(list) do
            if g.tracked then
                table.insert(list, 1, table.remove(list, i))
                break
            end
        end
        self._list = list
    end
    return self._list, d.unknown
end

function GK:Tracked()
    local first = self:List()[1]
    return first and first.tracked and first or nil
end

-- A click on a guild: track it, or stop.
function GK:Track(key)
    local d = Store(false)
    if not (d and d.guilds[key]) then return end
    d.track = d.track ~= key and key or nil
    Touch()
end

-- When this character's count began.
function GK:Since()
    local d = Store(false)
    return d and d.since or nil
end

-- ============================================================
-- Instances, login
-- ============================================================

function GK:OnInstanceSuspend() self._turn = nil end

function GK:OnInstanceResume()
    local d = Store(false)
    if d and next(d.pending) then Arm(1) end
end

if CreateFrame then
    local boot = CreateFrame("Frame")
    boot:RegisterEvent("PLAYER_LOGIN")
    boot:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        GK:OnInstanceResume()
    end)
end

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["GuildKills.lua"] = function() return { GK = GK } end
