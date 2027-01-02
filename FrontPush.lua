-- FrontPush.lua - The kills made anywhere on the map of an open front push it forward: with a lead of
-- PUSH deaths on a road, the next point of that road falls to the side that leads, even with nobody
-- standing on it, and the count of the road starts again. A capital never falls this way.
-- Two facts, each with its own rule, that never correct each other:
-- * the fall: an ordinary fact of the map (this point, this owner, this date; the newest date wins). It
--   travels as a final state (ZS) and in the maps (Sync:ApplyFrontFall);
-- * the count: for each road ("lane"), a stage { j, ts, what } - how many falls so far, the date and the
--   point of the last one - and one row per player (enemies slain, own deaths) for that stage alone.
--   A later stage replaces the whole; within a stage every number only goes up: order, repeats and roads
--   never matter.
-- PS carries the count between neighbours: direct only, never passed on by the relay, never an answer.
-- What was missed comes from the side boards' catch-up (SideBoards.lua, board "P").
Overlord = Overlord or {}
Overlord.FrontPush = Overlord.FrontPush or {}
local FP = Overlord.FrontPush

FP.PUSH = 30         -- lead in deaths that takes the next point
FP.GAP = 60          -- seconds between two falls on one road, and after any capture on it
FP.SETTLE = 10       -- seconds the lead must hold before the point falls
FP.TARGET_AGE = 120  -- a point just taken does not fall at once
FP.VICTIM_MAX, FP.VICTIM_SEC, FP.VICTIMS_KEPT = 3, 600, 400
FP.HOLD_WAIT = 240   -- our own side is taking the point on foot: it is left to finish
FP.LOGIN_WAIT, FP.ALONE, FP.SILENCE = 60, 180, 600
FP.ROWS_MAX, FP.LOG_MAX, FP.LIVE_ROWS, FP.BOARD_ROWS = 1500, 300, 14, 300
FP.GROUP_EVERY, FP.WHISPER_EVERY, FP.BNET_EVERY, FP.TELLINGS = 5, 5, 10, 3
FP.RELEASE = { 3, 0, 1 }
FP.stats = { sent = 0, heard = 0, otherFight = 0, refused = 0, declared = 0, applied = 0 }

local floor, max, min = math.floor, math.max, math.min
local EPOCH = 1700000000
local TOP = 4095
local HEAD, ROW = 22, 8
-- The fights under way: the front open on each continent and, at a fork of its road, the second one. A
-- lane is a road of a fight: twice its number, plus 0 or 1.
local CONTINENT = { [0] = "EK", [1] = "K", [2] = "EK", [3] = "K" }
FP.FIGHTS, FP.LANES = 3, 7
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"
local VALUE = {}
for i = 1, 64 do VALUE[DIGITS:sub(i, i)] = i - 1 end

local function Encode(value, size)
    local out = ""
    for _ = 1, size do
        local digit = value % 64
        out = DIGITS:sub(digit + 1, digit + 1) .. out
        value = (value - digit) / 64
    end
    return out
end
local function Decode(text)
    local value = 0
    for i = 1, #text do
        local digit = VALUE[text:sub(i, i)]
        if not digit then return nil end
        value = value * 64 + digit
    end
    return value
end
local function Whole(value, least, most)
    return type(value) == "number" and value == floor(value) and value >= least and value <= most
end
local function ServerNow() return floor((Overlord.ServerNow and Overlord.ServerNow()) or time()) end
local function SideOf(faction) return faction == "Alliance" and 0 or faction == "Horde" and 1 or nil end

-- ============================================================
-- The fights and their roads
-- ============================================================

-- The seal (the same for all who hold the same step of the same line, the same day of the week, on the
-- same map), the front and the second it opened. Every day starts a new count, at the hour of the weekly
-- reset: a total made up by somebody would otherwise hold a road for as long as its front stays open.
-- nil: no such fight now (the siege of a city, no fork), or the week is unknown.
-- (Campaign:State gives the same table until something changes.)
local fights = {}
function FP.Fight(c)
    local campaign, fronts, boards = Overlord.Campaign, Overlord.Fronts, Overlord.SideBoards
    local state = campaign and fronts and fronts.CAMPAIGN and boards and campaign:State(CONTINENT[c])
    local open = state and (c > 1 and state.other or c <= 1 and state.front)
    local front = open and fronts:GetFront(open)
    if not front or not front.zones or not front.zones[1] then return nil end
    local pool, known, start, week = boards.Pool(), fights[c], campaign:Week()
    if pool == "" or not start then return nil end
    local day = floor((ServerNow() - start) / 86400)
    if not known or known.state ~= state or known.pool ~= pool or known.day ~= day then
        local mark = Overlord.Sync:GetFrontMark(front.zones[1].id)
        if not mark then return nil end
        known = { state = state, pool = pool, day = day, since = max(state.openedAt, start + day * 86400),
            seal = boards.Hash(string.format("%d|%d|%s|%s|%s|%d|%s", week, day, pool, front.id, mark, state.n,
            state.held and "h" or "")) % 16777216 }
        fights[c] = known
    end
    return known.seal, front, known.since, week
end

-- The road of a point, 0 or 1: its first prerequisites followed down to the one that leans on the
-- Alliance capital; roads numbered by the order of those in the front. nil for a capital.
local roads = {}
function FP.RoadOf(front, zoneId)
    local known = roads[front.id]
    if not known or known.front ~= front then
        known = { front = front, of = {} }
        local needs, home = front.prereqs and front.prereqs.Alliance or {}, front.allianceCapitalId
        local number, roots = 0, {}
        for _, zone in ipairs(front.zones) do
            local first = needs[zone.id] and needs[zone.id][1]
            if not zone.isCapital and first == home then
                roots[zone.id] = min(1, number)
                number = number + 1
            end
        end
        for _, zone in ipairs(front.zones) do
            if not zone.isCapital then
                local at = zone.id
                for _ = 1, #front.zones do
                    if roots[at] then break end
                    at = needs[at] and needs[at][1]
                    if not at then break end
                end
                known.of[zone.id] = at and roots[at] or 0
            end
        end
        roads[front.id] = known
    end
    return known.of[zoneId]
end
function FP.IndexOf(front, zoneId)
    for index, zone in ipairs(front.zones) do if zone.id == zoneId then return index end end
    return 0
end

-- On the map of an open front, the game world around us.
function FP:Fighting()
    local fronts = Overlord.Fronts
    return not Overlord.InstanceSuspended and Overlord.InActiveFront == true and fronts ~= nil
        and fronts.activeFrontId ~= nil and not fronts:IsFrontClosed(fronts.activeFrontId)
end
-- The fight on whose front we stand, and that front.
function FP:FightHere()
    if not self:Fighting() then return nil end
    for c = 0, self.FIGHTS do
        local _, front = self.Fight(c)
        if front and front.id == Overlord.Fronts.activeFrontId then return c, front end
    end
    return nil
end
-- The lane where we stand: the road of the nearest point that is no capital.
function FP:LaneHere()
    local c, front = self:FightHere()
    if not c then return nil end
    local map = Overlord.Fronts:GetMapID(front.id)
    local ok, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
    local x, y
    if ok and pos and pos.GetXY then x, y = pos:GetXY() end
    if not x or not y or (x == 0 and y == 0) then
        -- (Not read this time: the road we were on a moment ago.)
        if self.lastLane and GetTime() - self.lastLaneAt < 30 and floor(self.lastLane / 2) == c then return self.lastLane end
        return nil
    end
    x, y = x * 100, y * 100
    local best, road
    for _, zone in ipairs(front.zones) do
        if not zone.isCapital and zone.center then
            -- (Maps are half as wide again as they are high.)
            local dx, dy = (zone.center[1] - x) * 1.5, zone.center[2] - y
            local far = dx * dx + dy * dy
            if not best or far < best then best, road = far, self.RoadOf(front, zone.id) end
        end
    end
    if not road then return nil end
    self.lastLane, self.lastLaneAt = c * 2 + road, GetTime()
    return self.lastLane
end

-- ============================================================
-- What we hold (saved: OverlordDB.frontPush[pool] = { week, [lane] = stage, log, victims })
-- ============================================================

local function NewStage(seal, j, ts, what)
    return { seal = seal, j = j, ts = ts, what = what, rows = {}, n = 0, sum = { 0, 0, 0, 0 }, top = { 0, 0, 0, 0 } }
end
-- A saved stage, checked like a received one; its sums are counted again.
local function ReadStage(s)
    if type(s) ~= "table" or not Whole(s.seal, 0, 16777215) or not Whole(s.j, 0, TOP) or not Whole(s.ts, 0, 4e9)
        or not Whole(s.what, 0, 63) or type(s.rows) ~= "table" then return nil end
    local out = NewStage(s.seal, s.j, s.ts, s.what)
    for i = 1, 4 do
        local top = type(s.top) == "table" and s.top[i]
        out.top[i] = Whole(top, 0, TOP) and top or 0
    end
    for key, value in pairs(s.rows) do
        if Whole(key, 0, 2147483647) and Whole(value, 1, 65535) and out.n < FP.ROWS_MAX then
            out.rows[key], out.n = value, out.n + 1
            local side = key % 2
            out.sum[1 + side], out.sum[3 + side] = out.sum[1 + side] + floor(value / 256), out.sum[3 + side] + value % 256
        end
    end
    return out
end

local cache
function FP:Pool()
    local boards, campaign = Overlord.SideBoards, Overlord.Campaign
    if type(OverlordDB) ~= "table" or not boards or not campaign then return nil end
    local pool, _, week = boards.Pool(), campaign:Week()
    if pool == "" or not week then return nil end
    if type(OverlordDB.frontPush) ~= "table" then OverlordDB.frontPush = {} end
    local all = OverlordDB.frontPush
    if cache and cache == all[pool] and self._pool == pool and cache.week == week then return cache end
    -- (Another week's counts are of no use to anybody.)
    for name, old in pairs(all) do
        if type(old) ~= "table" or old.week ~= week then all[name] = nil end
    end
    local old, saved = all[pool] or {}, { week = week, log = {}, victims = {} }
    for lane = 0, self.LANES do saved[lane] = ReadStage(old[lane]) end
    for _, row in ipairs(type(old.log) == "table" and old.log or {}) do
        if type(row) == "table" and Whole(row.at, 1, 4e9) and Whole(row.lane, 0, self.LANES) and #saved.log < self.LOG_MAX then
            saved.log[#saved.log + 1] = { at = row.at, lane = row.lane, k = row.k and true or nil, who = row.who, front = row.front }
        end
    end
    for id, times in pairs(type(old.victims) == "table" and old.victims or {}) do
        local good = type(id) == "string" and type(times) == "table" and #times <= self.VICTIM_MAX
        for _, at in ipairs(good and times or {}) do good = good and Whole(at, 1, 4e9) end
        if good then saved.victims[id] = times end
    end
    all[pool], cache, self._pool = saved, saved, pool
    return saved
end

-- What goes with a stage and is not saved: what is left to tell, the settling of a lead.
local runs = {}
local function Run(lane, s)
    local run = runs[lane]
    if not run or run.of ~= s then
        run = { of = s, tellW = 0, tellB = 0, recent = {} }
        runs[lane] = run
    end
    return run
end

-- How many falls a road can count at that second.
function FP.MostFalls(openedAt, ts) return min(TOP, 1 + floor((ts - openedAt) / FP.GAP)) end

-- The stage of a lane, the only door to it: a lane whose fight changed starts empty.
function FP:Stage(lane)
    local seal, front, openedAt = self.Fight(floor(lane / 2))
    local saved = seal and self:Pool()
    if not saved then
        -- (A fork that closed leaves nothing behind it.)
        if lane > 3 and cache and cache[lane] and Overlord.Campaign:State(CONTINENT[floor(lane / 2)]) then
            cache[lane], runs[lane] = nil, nil
        end
        return nil
    end
    local s = saved[lane]
    -- (Judged as a received one is: the opening may have moved since, by a corrected line.)
    if not s or s.seal ~= seal or (s.j > 0 and (s.ts <= openedAt or s.j > FP.MostFalls(openedAt, s.ts))) then
        s = NewStage(seal, 0, 0, 0)
        saved[lane] = s
        self:Recount(s, lane, openedAt)
    end
    return s, front, openedAt
end

-- true when it taught something. key: the player's id and side; k, d: enemies slain, own deaths.
function FP:MergeRow(s, key, k, d)
    local held = s.rows[key]
    if k > 255 or d > 255 or (k == 0 and d == 0) then return false end
    if not held and s.n >= self.ROWS_MAX then
        self.stats.refused = self.stats.refused + 1
        return false
    end
    local hk, hd = floor((held or 0) / 256), (held or 0) % 256
    local nk, nd = max(hk, k), max(hd, d)
    if held and nk == hk and nd == hd then return false end
    if not held then s.n = s.n + 1 end
    s.rows[key] = nk * 256 + nd
    local side = key % 2
    s.sum[1 + side], s.sum[3 + side] = s.sum[1 + side] + nk - hk, s.sum[3 + side] + nd - hd
    return true
end

-- Kills of the Alliance, of the Horde, deaths of the Alliance, of the Horde: our rows, or a higher total heard.
function FP.Total(s, i) return min(TOP, max(s.sum[i], s.top[i])) end
-- The lead of the Alliance (below zero: of the Horde). The kills of a side and the deaths of the other
-- are two views of the same deaths: the higher one, never both.
function FP.Lead(s)
    return max(FP.Total(s, 1), FP.Total(s, 4)) - max(FP.Total(s, 2), FP.Total(s, 3))
end

function FP:OwnKey()
    local sync, side = Overlord.Sync, SideOf(Overlord.PlayerFaction)
    local name = side and sync and sync:GetPlayerFullName()
    local identity = name and sync:GetCaptureContributorDedupKey(name)
    if not identity then return nil end
    return (Overlord.SideBoards.Hash(identity) % 1073741824) * 2 + side
end

-- What this character did on that road after that second, from our log: enemies slain, own deaths, key.
-- (The log is the account's: another character's lines are not ours.)
function FP:Logged(lane, since)
    local saved, key, k, d = self:Pool(), self:OwnKey(), 0, 0
    local _, front = self.Fight(floor(lane / 2))
    for _, row in ipairs(saved and key and saved.log or {}) do
        -- (The front says which fight; the same front changes its lanes when the fork closes.)
        if row.lane % 2 == lane % 2 and row.at > since and row.who == key and front and row.front == front.id then
            if row.k then k = k + 1 else d = d + 1 end
        end
    end
    return k, d, key
end
-- Our own row of a stage, from it. true: there is one.
function FP:Recount(s, lane, since)
    local k, d, key = self:Logged(lane, since)
    return key ~= nil and self:MergeRow(s, key, min(255, k), min(255, d))
end

-- ============================================================
-- Stages
-- ============================================================

-- Total order: number, then the later date (the map's own rule), then what fell.
local function Better(j, ts, what, s)
    if j ~= s.j then return j > s.j end
    if ts ~= s.ts then return ts > s.ts end
    return what > s.what
end
function FP.Valid(front, openedAt, j, ts, what)
    if j == 0 then return ts == 0 and what == 0 end
    if ts <= openedAt or ts > ServerNow() + 60 then return false end
    if j > FP.MostFalls(openedAt, ts) then return false end
    local zone = front.zones[what % 32]
    return what % 32 == 0 or (zone ~= nil and not zone.isCapital)
end

-- "ahead" (taken: ours is replaced, the point falls here too), "same", "behind", or nil (no fight, or
-- impossible); then our stage.
function FP:Hear(lane, j, ts, what, own, fromGroup)
    local s, front, openedAt = self:Stage(lane)
    if not s or not self.Valid(front, openedAt, j, ts, what) then return nil end
    if s.j == j and s.ts == ts and s.what == what then return "same", s end
    if not Better(j, ts, what, s) then return "behind", s end
    s = NewStage(s.seal, j, ts, what)
    self:Pool()[lane] = s
    -- (What we did since that fall, nobody else can tell.)
    if self:Recount(s, lane, ts) then own, fromGroup = true, nil end
    self:Changed(lane, s, own, fromGroup)
    if what % 32 > 0 and Overlord.Sync:ApplyFrontFall(front.zones[what % 32].id, what >= 32 and "Horde" or "Alliance", ts) then
        self.stats.applied = self.stats.applied + 1
    end
    return "ahead", s
end

-- Something new to tell: to our group (at once when it is ours, never what the group just told us), to
-- contacts and friends.
function FP:Changed(lane, s, own, fromGroup)
    local run, now = Run(lane, s), GetTime()
    run.tellW, run.tellB = self.TELLINGS, self.TELLINGS
    if fromGroup then return end
    local at = now + (own and 1.5 or 3 + math.random() * 3)
    run.groupAt = min(run.groupAt or at, at)
    run.groupOwn = run.groupOwn or own or nil
end

-- ============================================================
-- Counting
-- ============================================================

-- A death counts three times at most in ten minutes for one victim (our group shares what it sees:
-- PARTY_KILL tells us its blows). The same death told twice counts once.
function FP:VictimAllowed(id)
    local saved = self:Pool()
    if not saved then return false end
    local now, times = ServerNow(), saved.victims[id] or {}
    if times[#times] and now - times[#times] < 10 then return false end
    while times[1] and now - times[1] >= self.VICTIM_SEC do table.remove(times, 1) end
    if #times >= self.VICTIM_MAX then return false end
    if not saved.victims[id] then
        local count, oldest, oldestAt = 0, nil, math.huge
        for other, seen in pairs(saved.victims) do
            local last = seen[#seen] or 0
            if now - last >= self.VICTIM_SEC then
                saved.victims[other] = nil
            else
                count = count + 1
                if last < oldestAt then oldest, oldestAt = other, last end
            end
        end
        if count >= self.VICTIMS_KEPT and oldest then saved.victims[oldest] = nil end
        saved.victims[id] = times
    end
    times[#times + 1] = now
    return true
end

-- A killing blow of our group (CombatTracker OnPartyKillEvent). mine: dealt by us.
function FP:NoteBlow(victim, mine, eventAt)
    if type(victim) ~= "string" or not victim:match("^Player%-") or not self:Fighting() then return end
    if self:VictimAllowed(victim) and mine then self:AddOwn(true, eventAt) end
end
-- Our own death at the hands of an enemy we know of (CombatTracker OnPlayerDead).
function FP:NoteOwnDeath(at)
    if self:Fighting() and self:VictimAllowed("me") then self:AddOwn(false, at) end
end

function FP:AddOwn(kill, eventAt)
    local lane = self:LaneHere()
    local s, front = nil, nil
    if lane then s, front = self:Stage(lane) end
    local key = s and self:OwnKey()
    if not key then return end
    local at, log = floor(ServerNow() - max(0, GetTime() - (eventAt or GetTime()))), self:Pool().log
    log[#log + 1] = { at = at, lane = lane, k = kill or nil, who = key, front = front.id }
    if #log > self.LOG_MAX then table.remove(log, 1) end
    -- (It belongs to the stage that has just closed.)
    if at <= s.ts then return end
    -- (On top of what the others gave us back after a crash.)
    local held = s.rows[key] or 0
    local k, d = floor(held / 256) + (kill and 1 or 0), held % 256 + (kill and 0 or 1)
    if self:MergeRow(s, key, min(255, k), min(255, d)) then
        self:Changed(lane, s, true)
    end
end

-- ============================================================
-- The next point, and its fall
-- ============================================================

-- The point of a lane that `side` can take next (never a capital), its place in the front and its
-- settled state; a road taken whole pushes the other one. nil, "none": all are ours; nil, "unknown".
function FP:Target(front, lane, side)
    local zones, fronts = Overlord.Zones, Overlord.Fronts
    local needs = front.prereqs and front.prereqs[side]
    if not needs then return nil, "unknown" end
    for pass = 0, 1 do
        local road = (lane + pass) % 2
        for index, zone in ipairs(front.zones) do
            if not zone.isCapital and self.RoadOf(front, zone.id) == road then
                local view = zones:GetStableZoneView(zone)
                if not view then return nil, "unknown" end
                if view.owner ~= side then
                    local open = true
                    for _, id in ipairs(needs[zone.id] or {}) do
                        local before = zones:GetStableZoneView((fronts:GetZone(id, front.id)))
                        if not before then return nil, "unknown" end
                        if before.owner ~= side then open = false break end
                    end
                    if open then return zone, index, view end
                end
            end
        end
    end
    return nil, "none"
end

-- May this client make a point fall? Not just after a login, not before it has heard the count of the
-- others; a player with nobody around him counts alone what he did himself since he came.
function FP:Trusted(s, lane, front)
    local since = GetTime() - (self.startedAt or GetTime())
    if since < self.LOGIN_WAIT or (Overlord.IsCaptureSyncPending and Overlord:IsCaptureSyncPending()) then return false end
    for _, zone in ipairs(front.zones) do if zone._loginSyncUnconfirmed then return false end end
    if self.heard and self.heard[s.seal] then return true end
    if since < self.ALONE or self.heard and GetTime() - (self.outsideAt or -1000) < self.SILENCE then return false end
    local k, d = self:Logged(lane, max(s.ts, self.startedOn or 0))
    return k - d >= self.PUSH
end

function FP:Check(lane, front)
    local s, _, openedAt = self:Stage(lane)
    if not s then return end
    local lead, run = self.Lead(s), Run(lane, s)
    if (Overlord.PlayerFaction == "Alliance" and lead or -lead) < self.PUSH then run.due = nil return end
    local now = GetTime()
    if not run.due then
        if not self:Trusted(s, lane, front) then return end
        -- One of us declares it, drawn by name: the others wait a little longer, and hear him.
        local ours, side = 0, SideOf(Overlord.PlayerFaction)
        for key in pairs(s.rows) do if key % 2 == side then ours = ours + 1 end end
        local h = Overlord.Relay.HashFrac(string.format("%s|%d|%d|%d", Overlord.Sync:GetPlayerFullName(), s.seal, lane, s.j))
        run.due = now + self.SETTLE + max(0, 3 * math.log(max(1, ours) * max(1e-4, h)))
            + (now - (self.outsideAt or -1000) > 60 and 15 or 0)
        -- (The count leaves at once: the other side may hold deaths we do not know of.)
        run.tellW, run.tellB = self.TELLINGS, self.TELLINGS
        self.whisperAt, self.bnetAt = 0, 0
        return
    end
    if now < run.due then return end
    local wall = ServerNow()
    if wall < s.ts + self.GAP or wall <= openedAt or not self:Trusted(s, lane, front) then return end
    -- (A former release reads a fall as a capture of the one who tells it, if he held a point just before.)
    if now - (self.lastHoldAt or -1000) < 60 or now - (self.declaredAt or -1000) < 30 then return end
    local zone, index, view = self:Target(front, lane, Overlord.PlayerFaction)
    if index == "unknown" then return end
    if zone then
        -- (A road that has just moved settles first.)
        for _, other in ipairs(front.zones) do
            if self.RoadOf(front, other.id) == lane % 2 then
                local seen = Overlord.Zones:GetStableZoneView(other)
                if seen and wall - (tonumber(seen.capturedTime) or 0) < self.GAP then return end
            end
        end
        if view.owner and wall - (tonumber(view.capturedTime) or 0) < self.TARGET_AGE then return end
        if zone.status == "in_progress" and zone.owner == Overlord.PlayerFaction and now - run.due < self.HOLD_WAIT then return end
    end
    self:Declare(lane, s, zone, zone and index or 0, wall)
end

-- The fall as a final state of the map. Its wave is ours alone: "w<date+1>_<seal>_f<lane><j><side>" (a
-- wave begun after its own capture names nobody as its capturer, for a former release too).
function FP:FallText(lane, s, zone, side, ts, j)
    local sync = Overlord.Sync
    local name, guid = sync:GetPlayerFullName(), UnitGUID("player")
    if not name or not guid then return nil end
    return sync:WithFrontMark(zone.id, string.format("%s:captured:0:0:%s:%d:0:120:%s::w%x_%06x_f%x%03x%d:%s:120",
        zone.id, side == 1 and "H" or "A", ts, name, ts + 1, s.seal, lane, j, side, guid), 250)
end
function FP.IsFallWave(wave)
    return type(wave) == "string" and #wave < 40 and wave:match("^w%x+_%x%x%x%x%x%x_f%x%x%x%x%x$") ~= nil
end

function FP:Declare(lane, s, zone, index, ts)
    local side = SideOf(Overlord.PlayerFaction)
    local j, text = min(TOP, s.j + 1), nil
    if zone then
        text = self:FallText(lane, s, zone, side, ts, j)
        if not text then return end
    end
    self.declaredAt = GetTime()
    self.stats.declared = self.stats.declared + 1
    -- The same path as everybody: the stage, then the point.
    self:Hear(lane, j, ts, side * 32 + index, true)
    if text then self:SendFall(text, zone.id, ts) end
end

function FP:SendFall(text, zoneId, ts)
    local sync, faction = Overlord.Sync, Overlord.PlayerFaction
    sync:SendToGroup("ZS", text)
    sync:SendToChannel("ZS", text, true)
    sync:BroadcastToRelay("ZS", text)
    local function stands()
        if Overlord.InstanceSuspended or not Overlord:MayRepeatFinalCapture() then return false end
        local view = Overlord.Zones:GetStableZoneView((Overlord.Fronts:GetZone(zoneId)))
        return view ~= nil and view.owner == faction and floor(tonumber(view.capturedTime) or 0) == ts
    end
    C_Timer.After(2.5, function() if stands() then sync:SendToGroup("ZS", text) end end)
    C_Timer.After(3, function() if stands() then sync:BroadcastToRelay("ZS", text) end end)
    C_Timer.After(20, function()
        -- (Each copy crosses the whole relay: the last one only while our own queue is calm.)
        local net = Overlord.Relay
        local queue = stands() and net and net.GetQueueSummary and net:GetQueueSummary()
        if not queue or (tonumber(queue.total) or 0) - (tonumber(queue.catchup) or 0) - (tonumber(queue.state) or 0) > 16 then return end
        sync:BroadcastToRelay("ZS", text)
    end)
end

-- A fall told by its final state (Sync OnReceiveZoneState).
function FP:OnFallState(zoneId, code, rawTs, wave, name, sender)
    local sync = Overlord.Sync
    local ts = tonumber(rawTs)
    local faction = code == "A" and "Alliance" or code == "H" and "Horde" or nil
    if not faction or not Whole(ts, 1, 4e9) or not sync:CaptureContributorMatchesSender(name, sender)
        or not sync:AdmitCaptureFinalRate(name, zoneId, ts, sender) then return end
    local seal, lane, j, side = wave:match("^w%x+_(%x+)_f(%x)(%x%x%x)(%x)$")
    lane = tonumber(lane, 16)
    local s, front = nil, nil
    if lane <= self.LANES then s, front = self:Stage(lane) end
    if s and s.seal == tonumber(seal, 16) and tonumber(side, 16) == SideOf(faction) and self.IndexOf(front, zoneId) > 0 then
        self:Hear(lane, tonumber(j, 16), ts, SideOf(faction) * 32 + self.IndexOf(front, zoneId))
    end
    -- (The fact of the map counts even when the count had already moved on.)
    if sync:ApplyFrontFall(zoneId, faction, ts) then self.stats.applied = self.stats.applied + 1 end
    sync:NoteLiveZoneTraffic(zoneId, faction)
end

-- ============================================================
-- PS: one block. 1, lane (1), seal (4), j (2), date (5), what (1), four totals (2 each), then rows of 8:
-- the player's id (5), his side, deaths and kills (3).
-- ============================================================

local function RowText(key, value)
    return Encode(floor(key / 2), 5) .. Encode(key % 2 + 2 * (value % 256) + 512 * floor(value / 256), 3)
end
function FP:Head(lane, s)
    local out = "1" .. Encode(lane, 1) .. Encode(s.seal, 4) .. Encode(s.j, 2)
        .. Encode(s.ts > 0 and max(0, s.ts - EPOCH) or 0, 5) .. Encode(s.what, 1)
    for i = 1, 4 do out = out .. Encode(self.Total(s, i), 2) end
    return out
end

-- Our own row, the last ones that changed, then the others in turn.
function FP:LiveBlock(lane, s)
    local run, out, done = Run(lane, s), { self:Head(lane, s) }, {}
    local function add(key)
        if #out <= self.LIVE_ROWS and key and s.rows[key] and not done[key] then
            done[key] = true
            out[#out + 1] = RowText(key, s.rows[key])
        end
    end
    add(self:OwnKey())
    for i = #run.recent, 1, -1 do add(run.recent[i]) end
    for _ = 1, min(s.n, self.LIVE_ROWS) do
        run.cursor = next(s.rows, run.cursor) or next(s.rows)
        add(run.cursor)
    end
    return table.concat(out)
end
local function NoteRecent(run, key)
    local recent = run.recent
    for i = #recent, 1, -1 do if recent[i] == key then table.remove(recent, i) end end
    recent[#recent + 1] = key
    if #recent > FP.LIVE_ROWS then table.remove(recent, 1) end
end

-- "ahead", "same", "behind", "other" (another fight) or nil (unreadable); then whether it taught something.
function FP:TakeBlock(text, most, fromGroup, sender)
    local rows = (#text - HEAD) / ROW
    if not Whole(rows, 0, most) or text:sub(1, 1) ~= "1" then return nil end
    local lane, seal, j, ts, what = Decode(text:sub(2, 2)), Decode(text:sub(3, 6)), Decode(text:sub(7, 8)),
        Decode(text:sub(9, 13)), Decode(text:sub(14, 14))
    if not lane or lane > self.LANES or not seal or not j or not ts or not what then return nil end
    local s, front = self:Stage(lane)
    if not s then return "other", false, lane end
    if s.seal ~= seal then
        self.stats.otherFight = self.stats.otherFight + 1
        return "other", false, lane
    end
    ts = ts > 0 and ts + EPOCH or 0
    -- (Told by one player: one point in 25 s on a road, like any capture.)
    if sender and what % 32 > 0 and Better(j, ts, what, s) then
        local zone = front.zones[what % 32]
        if zone and not Overlord.Sync:AdmitCaptureFinalRate(sender .. "~" .. lane, zone.id, ts, sender) then return nil end
    end
    local state
    state, s = self:Hear(lane, j, ts, what, nil, fromGroup)
    if not state then return nil end
    self.heard = self.heard or {}
    self.heard[seal] = true
    if state == "behind" then return state, false, lane end
    local taught, run = state == "ahead", Run(lane, s)
    for i = 1, 4 do
        local total = Decode(text:sub(13 + 2 * i, 14 + 2 * i))
        if not total then return nil end
        if total > self.Total(s, i) then s.top[i], taught = total, true end
    end
    for at = HEAD + 1, #text, ROW do
        local id, value = Decode(text:sub(at, at + 4)), Decode(text:sub(at + 5, at + 7))
        if not id or not value or value > 131071 then return nil end
        local key = id * 2 + value % 2
        if self:MergeRow(s, key, floor(value / 512), floor(value / 2) % 256) then
            taught = true
            NoteRecent(run, key)
            if not fromGroup then run.groupNews = RowText(key, s.rows[key]) end
        end
    end
    if taught then self:Changed(lane, s, nil, fromGroup) end
    return state, taught, lane, s
end

function FP:OnReceive(payload, sender, channel)
    if Overlord.InstanceSuspended or Overlord.RulesetHold or type(payload) ~= "string" then return end
    local boards = Overlord.SideBoards
    local from = boards.Canonical(sender)
    if not from or from == boards.Canonical(Overlord.Sync:GetPlayerFullName()) then return end
    local group = channel == "PARTY" or channel == "RAID"
    local state, _, lane, s = self:TakeBlock(payload, self.LIVE_ROWS, group, from)
    if not state or state == "other" then return end
    self.stats.heard = self.stats.heard + 1
    if not group then self.outsideAt = GetTime() end
    if state == "behind" then
        -- (Only the next one we would have whispered to anyway: no message more.)
        if channel == "WHISPER" then self.want = from end
        return
    end
    local run = Run(lane, s)
    if group and run.groupAt and not run.groupOwn then
        -- A mate has just told the group as much as we would.
        for i = 1, 4 do if Decode(payload:sub(13 + 2 * i, 14 + 2 * i)) < self.Total(s, i) then return end end
        if run.groupNews and not payload:find(run.groupNews, HEAD + 1, true) then return end
        run.groupAt, run.groupNews = nil, nil
    end
end

-- ============================================================
-- Telling
-- ============================================================

-- A contact of our side that reads PS, out of our group (it heard the group), or nil.
function FP:PickContact()
    local net, dir, boards, lease = Overlord.Relay, Overlord.ChannelDirectory, Overlord.SideBoards, Overlord.CaptureLease
    local board = boards.boards.P
    local function fits(name)
        return not boards.IsOld(net, name, board) and not net:PeerLayoutDiffers(name) and not boards.OtherSide(name)
            and not lease:IsGroupMember(name)
    end
    local want = self.want
    self.want = nil
    if want and net:IsDirectPeer(want) and fits(want) then return want end
    local names = dir and dir.ChainContacts and dir:ChainContacts(net).names
    if not names or #names == 0 then
        if GetTime() - (self.peersAt or -1000) >= 60 then self.peers, self.peersAt = net:GetDirectPeers(), GetTime() end
        names = self.peers
    end
    local count = #names
    if count == 0 then return nil end
    local first = math.random(0, count - 1)
    for step = 0, min(count, 12) - 1 do
        local name = names[(first + step) % count + 1]
        if fits(name) then return name end
    end
    return nil
end

local function NextLane(from, field)
    local count = FP.LANES + 1
    for step = 1, count do
        local lane = (from + step) % count
        local run = runs[lane]
        if run and run[field] > 0 and FP:Stage(lane) == run.of then return lane, run end
    end
    return nil
end

function FP:TellGroup(now)
    local sync = Overlord.Sync
    for step = 1, self.LANES + 1 do
        local lane = ((self.groupLane or self.LANES) + step) % (self.LANES + 1)
        local run = runs[lane]
        if run and run.groupAt and now >= run.groupAt then
            if not IsInGroup() or self:Stage(lane) ~= run.of then
                run.groupAt, run.groupOwn = nil, nil
            elseif now - (self.groupSentAt or -1000) >= self.GROUP_EVERY and sync:ChannelTokenReady() and not sync:ChannelKillDue() then
                self.groupSentAt, self.groupLane = now, lane
                if sync:SendToGroup("PS", self:LiveBlock(lane, run.of)) ~= false then
                    self.stats.sent = self.stats.sent + 1
                end
                run.groupAt, run.groupOwn, run.groupNews = nil, nil, nil
                return
            end
        end
    end
end

function FP:TellContact(now)
    if now < (self.whisperAt or 0) then return end
    local lane, run = NextLane(self.whisperLane or 0, "tellW")
    local dir, sync = Overlord.ChannelDirectory, Overlord.Sync
    if not lane or not dir or not dir.TakeSightToken then return end
    self.whisperAt = now + self.WHISPER_EVERY
    local name = self:PickContact()
    if not name or not dir:TakeSightToken() then return end
    self.whisperLane = lane
    -- (A refusal of this whisper never holds back the captures' own.)
    sync._arenaSending = true
    local ok, sent = pcall(sync.SendWhisper, sync, "PS", self:LiveBlock(lane, run.of), name, true)
    sync._arenaSending = nil
    if ok and sent then
        run.tellW = run.tellW - 1
        self.stats.sent = self.stats.sent + 1
    end
end

-- Battle.net: the only direct road to the other side. Two friends there, one of ours.
function FP:TellFriends(now)
    if now < (self.bnetAt or 0) then return end
    local lane, run = NextLane(self.bnetLane or 0, "tellB")
    if not lane then return end
    local net, sync, boards = Overlord.Relay, Overlord.Sync, Overlord.SideBoards
    self.bnetAt, self.bnetLane = now + self.BNET_EVERY, lane
    local targets = sync.GetBetaBNetTargets and sync:GetBetaBNetTargets() or {}
    local text, theirs, ours, count = nil, 2, 1, #targets
    self.bnetTurn = (self.bnetTurn or 0) + 1
    for step = 0, count - 1 do
        local id = targets[(self.bnetTurn + step) % count + 1]
        local faction, name = sync:GetBetaBNetTargetInfo(id)
        local other = faction and faction ~= Overlord.PlayerFaction
        if faction and net:IsBNetFriendAlive(id) and ((other and theirs or not other and ours) or 0) > 0
            and not (name and boards.IsOld(net, name, boards.boards.P)) then
            text = text or self:LiveBlock(lane, run.of)
            if sync:SendToBNet(id, "PS", text) then
                self.stats.sent = self.stats.sent + 1
                if other then theirs = theirs - 1 else ours = ours - 1 end
            end
        end
    end
    run.tellB = run.tellB - 1
end

-- ============================================================
-- Catch-up between neighbours: one part for each lane under way, joined by ".".
--   question: a block without rows and a mark of our rows (4)
--   answer:   in the same order: "=" (the same), "-" (another fight, or none), or a block with our rows
-- ============================================================

local function Digest(s)
    local sum = 0
    for key, value in pairs(s.rows) do
        local h = (key % 67108859 * 48271 + value * 16807 + floor(key / 67108859)) % 67108859
        sum = (sum + (h * h) % 67108859) % 16777216
    end
    return Encode(sum, 4)
end

function FP:AskBody()
    local out, asked = {}, {}
    for lane = 0, self.LANES do
        local s = self:Stage(lane)
        if s then out[#out + 1], asked[#asked + 1] = self:Head(lane, s) .. Digest(s), s.seal end
    end
    self.asked = asked
    return out[1] and table.concat(out, ".") or nil
end

local function Parts(text)
    local out = {}
    for part in (tostring(text) .. "."):gmatch("([^.]*)%.") do out[#out + 1] = part end
    return #out <= FP.LANES + 1 and out or nil
end

function FP:AnswerBody(text)
    local parts = #tostring(text) <= (self.LANES + 1) * (HEAD + 5) and Parts(text)
    if not parts then return nil end
    local out, lacks = {}, {}
    for i, part in ipairs(parts) do
        local lane, answer = Decode(part:sub(2, 2)), "-"
        if #part == HEAD + 4 and lane then
            -- (His question already tells where he stands.)
            local head = part:sub(1, HEAD)
            local state = self:TakeBlock(head, 0)
            local s = state and state ~= "other" and self:Stage(lane)
            if s and self:Head(lane, s) == head and Digest(s) == part:sub(HEAD + 1) then
                answer = "="
            elseif s then
                lacks[#lacks + 1] = { lane = lane, s = s, at = i }
            end
        end
        out[i] = answer
    end
    -- (The short roads first: what they leave free goes to the long ones.)
    table.sort(lacks, function(a, b) if a.s.n ~= b.s.n then return a.s.n < b.s.n end return a.lane < b.lane end)
    local room = self.BOARD_ROWS
    for i, row in ipairs(lacks) do
        local s, share = row.s, floor(room / (#lacks + 1 - i))
        local rows, skip = { self:Head(row.lane, s) }, s.n > share and math.random(0, s.n - share) or 0
        room = room - min(share, s.n)
        for key, value in pairs(s.rows) do
            if share <= 0 then break end
            if skip > 0 then skip = skip - 1 else rows[#rows + 1], share = RowText(key, value), share - 1 end
        end
        out[row.at] = table.concat(rows)
    end
    return table.concat(out, ".")
end

-- Seconds to the next question.
function FP:TakeBody(text)
    local parts, more = Parts(text), false
    local asked = self.asked
    if not parts or not asked or #parts ~= #asked then return 300 end
    for i, part in ipairs(parts) do
        if part == "=" then
            self.heard = self.heard or {}
            self.heard[asked[i]] = true
        elseif part ~= "-" then
            local _, taught = self:TakeBlock(part, self.BOARD_ROWS)
            more = more or taught
        end
    end
    self.outsideAt = GetTime()
    return more and 110 or 300
end

if Overlord.SideBoards and Overlord.SideBoards.Register then
    Overlord.SideBoards:Register({
        id = "P",
        since = FP.RELEASE,
        exchange = true,
        budget = 2600,
        ask = function() return FP:AskBody() end,
        answer = function(text) return FP:AnswerBody(text) end,
        receive = function(text) return FP:TakeBody(text) end,
    })
end

-- ============================================================
-- What is shown: the lead on the one point at stake
-- ============================================================

-- "18/30", and whether the lead is ours; nil for any other point.
function FP:Shown(zone)
    local row = zone and self.shown and self.shown[zone.id]
    if not row then return nil end
    return row.text, row.ours, row.lead
end

function FP:RefreshShown(now)
    local shown, any = {}, false
    for lane = 0, self.LANES do
        local s, front = self:Stage(lane)
        local lead = s and self.Lead(s) or 0
        if lead ~= 0 then
            local side = lead > 0 and "Alliance" or "Horde"
            local zone = self:Target(front, lane, side)
            lead = min(self.PUSH, math.abs(lead))
            if zone and not (shown[zone.id] and shown[zone.id].lead >= lead) then
                shown[zone.id] = { lead = lead, ours = side == Overlord.PlayerFaction, text = lead .. "/" .. self.PUSH }
                any = true
            end
        end
    end
    local before = self.shown or {}
    self.shown = any and shown or nil
    local changed = false
    for id, row in pairs(shown) do
        if not before[id] or before[id].text ~= row.text or before[id].ours ~= row.ours then changed = true end
    end
    for id in pairs(before) do if not shown[id] then changed = true end end
    if changed then
        self.mapStale = true
        if Overlord.UI and Overlord.UI.RefreshPushLines then Overlord.UI:RefreshPushLines() end
    end
    if self.mapStale and now - (self.mapAt or -1000) >= 3 and WorldMapFrame and WorldMapFrame:IsShown()
        and Overlord.MapMarkers and Overlord.MapMarkers.RequestOverlayRefresh then
        self.mapStale, self.mapAt = nil, now
        Overlord.MapMarkers:RequestOverlayRefresh(true)
    end
end

-- ============================================================
-- Clock
-- ============================================================

function FP:Tick()
    if Overlord.InstanceSuspended or Overlord.RulesetHold or Overlord.RulesetMismatch then return end
    local now = GetTime()
    local c, front = self:FightHere()
    -- (A lead seen before we left that front settles again when we come back.)
    for lane, run in pairs(runs) do if floor(lane / 2) ~= c then run.due = nil end end
    if c then
        -- (Or standing in an ally's capture, which we may take over.)
        for _, zone in ipairs(front.zones) do
            if zone.holdAuthorityLocal or (zone.isHolding and zone.owner == Overlord.PlayerFaction) then self.lastHoldAt = now end
        end
        self:Check(c * 2, front)
        self:Check(c * 2 + 1, front)
    end
    -- The others' count, asked soon after a login, a way out of an instance, a front entered.
    if c and not self.here then self.askAt = min(self.askAt or math.huge, now + 2) end
    self.here = c ~= nil
    if self.askAt and now >= self.askAt then
        local boards = Overlord.SideBoards
        local board = boards.boards.P
        self.askAt = nil
        if board and now - (board.askedAt or -1000) >= boards.OPEN_GAP and not boards:Step(board, true) then
            self.askTries = (self.askTries or 0) + 1
            if self.askTries < 6 then self.askAt = now + 15 end
        else
            self.askTries = nil
        end
    end
    if Overlord.Relay and (not Overlord.Relay.IsEnabled or Overlord.Relay:IsEnabled()) then
        self:TellGroup(now)
        self:TellContact(now)
        self:TellFriends(now)
    end
    self:RefreshShown(now)
end

function FP:Start()
    if self.ticker or Overlord.InstanceSuspended or not (C_Timer and C_Timer.NewTicker) then return end
    local now = GetTime()
    self.startedAt, self.startedOn, self.heard, self.outsideAt = now, ServerNow(), nil, nil
    self.askAt, self.askTries = now + 20, nil
    self.ticker = C_Timer.NewTicker(1, function() FP:Tick() end)
end
function FP:OnInstanceSuspend()
    if self.ticker then self.ticker:Cancel() end
    self.ticker, self.here, self.want = nil, nil, nil
    for _, run in pairs(runs) do run.due, run.groupAt, run.groupOwn = nil, nil, nil end
end
function FP:OnInstanceResume() self:Start() end

if CreateFrame then
    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_LOGIN")
    events:SetScript("OnEvent", function() C_Timer.After(1, function() FP:Start() end) end)
    FP.events = events
end

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["FrontPush.lua"] = function() return { FP = FP, fights = fights, roads = roads, runs = runs } end
