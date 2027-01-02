-- All-time honorable kills of world PvP: one row for every player who uses Overlord, the count the
-- game itself keeps for the character since its creation, statistic 381 "Honorable kills in the
-- open world" (killed while on the map of the Eastern Kingdoms or Kalimdor: battlegrounds, dungeons
-- and raids are never in it). Every client reads its own total and tells it; the rows travel from
-- board to board, slowly, after everything else (SideBoards.lua, SyncRelay ARENA). Apart from the
-- weekly ranking in every way, never reset.
-- (Board "W" since 2.9.2. The board "L" of 2.9.0 and 2.9.1 carried GetPVPLifetimeStats, battlegrounds
-- included: its rows are dropped, and its clients are not asked, see SideBoards IsOld.)
-- Only a player's own client says his total. Of two rows for one player the later one counts; a
-- false row about somebody is shown to him by the neighbour he asks, and falls at his next word
-- (contested: he speaks again the hour after).
-- The row also says his class, his race and his guild: a guild's total is the sum of its members'
-- (the guilds of the window, GetBoard), counted here, never sent.
--
-- How thousands of rows reach everybody (one question a minute, one answer):
--   * the sweep: the board is cut in buckets of about 32 names. An ask names one bucket and carries a
--     short mark and the date of each row we hold in it; the answer brings the rows we lack and the
--     later ones. The ask also carries the checksums of the 64 buckets from that one on: the
--     answer says which comes next that differs, so only those are read. The whole board is compared
--     so, for ever: a row that was missed once, by anybody, comes at the next turn, and two boards
--     that hold the same rows leave each other alone for half an hour (SideBoards SAME_SEC).
--   * the news: an answer also brings what the neighbour learned since we last asked him, so that a
--     new total does not wait for its bucket.
--   * the top: the TOP highest totals are what everybody looks at first. One ask every TOP_SEC names
--     them instead of a bucket, and at once again while it teaches something: the head of the board is
--     the same everywhere within minutes, whatever is left to sweep.
-- Each client says its own total at most once every PUBLISH_H hours: totals move with every kill,
-- and thousands of players telling each of them would be a stream without end.
--
-- Wire, inside the side boards' packets (SQ ask, SL answer):
--   ask     <buckets>:<bucket>:<salt>:<cursor>:<own row>:<sums>:<marks>
--   answer  <count>:<cursor>:<more>:<next>:<rows joined by "=">
--   bucket  = <buckets>: the top; in place of the sums, the lowest total of ours (none: not TOP rows yet)
--   sums    2 characters a bucket, from <bucket> on, WINDOW of them at most
--   more    1: the bucket was cut, 2: news left, 3: both
--   next    how far the next bucket that differs is, 0 when none of the window does
--   cursor  "-" (no news) or <session>.<last news number seen>, "0" at the first meeting
--   mark    3 characters of name, 2 of date
--   row     "<name>,<A|H><class><race>,<total>,<hour>,<guild>" (numbers in base 36; <race> as the
--           ladder pages write it, "o2" for a male orc)
Overlord = Overlord or {}
local LB = Overlord.Lifetime or {}
Overlord.Lifetime = LB
local SB = Overlord.SideBoards

LB.BOARD_ID = "W"
-- The first release that knows board "W" (major, minor, patch): older neighbours are not asked.
LB.SINCE = { 2, 9, 2 }
-- Statistics category "Honorable kills" and its "in the open world" line (Achievement 381).
LB.STAT_CATEGORY, LB.STAT_WORLD = 136, 381
LB.ROWS_MAX = 20000
LB.TOTAL_MAX = 9999999
LB.PUBLISH_H = 6
-- Our own row is dated again this often while the total does not move; a row nobody dated for
-- EXPIRE_H leaves the board. (Below 2048 h: the dates of the marks go round at 4096.)
LB.REDATE_H = 7 * 24
LB.EXPIRE_H = 80 * 24
LB.FINE = 512
LB.BUCKET_ROWS = 32
LB.WINDOW = 64
LB.ANSWER_ROWS = 40
-- (The relay sends no packet over 3,600 bytes, headers included.)
LB.ANSWER_BYTES = 2600
LB.NEWS_ROWS = 14
LB.NEWS_KEEP = 600
LB.NEWS_FIRST = 60
-- Rows read by one answer at most, whatever the ask says.
LB.WORK_MAX = 400
LB.TOP, LB.TOP_SEC = 64, 300
-- Seconds to the next ask: something more to take, the usual. It is not a board to the minute.
-- (A little under the 30 s of the tick: due at the next one, not the one after.)
LB.GAP_MORE, LB.GAP = 20, 110
-- An answer that taught this many rows: we are behind, the next ask comes sooner.
LB.MANY = 6
LB.VIEW_SEC = 60
-- Neighbour -> where our comparison with him stands { turn, same, cursor }; forgotten past MET_MAX.
LB.MET_MAX = 200
LB.met, LB.metN = {}, 0
LB.stats = { refused = {}, evicted = 0, taken = 0, swept = 0 }

local floor, char, byte = math.floor, string.char, string.byte
local HOUR_SPAN = 2097152 -- 2^21: hour (20 bits) and side (1 bit) under the total
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"

-- One number per player in the save and in memory: total, hour of its date, side.
local function Pack(total, hour, faction) return total * HOUR_SPAN + hour * 2 + (faction == "Horde" and 1 or 0) end
local function Unpack(value)
    local low = value % HOUR_SPAN
    return (value - low) / HOUR_SPAN, floor(low / 2), low % 2 == 1 and "Horde" or "Alliance"
end
LB.Unpack = Unpack

-- Class letters: part of the wire format.
local CLASS_LETTER = { WARRIOR = "w", PALADIN = "p", HUNTER = "h", ROGUE = "r", PRIEST = "i",
    SHAMAN = "s", MAGE = "m", WARLOCK = "l", DRUID = "d" }
local CLASS_OF = {}
for class, letter in pairs(CLASS_LETTER) do CLASS_OF[letter] = class end
LB.GUILD_MAX = 48

-- "<class><race>:<guild>" as kept next to the number, nil when it is not one.
local function Who(look, guild)
    if type(look) ~= "string" or #look > 16 or not look:match("^%l[%a]*[023]?$") then return nil end
    guild = type(guild) == "string" and guild or ""
    if guild ~= "" then
        if #guild > LB.GUILD_MAX or guild:find("[|=:,%c]") then return nil end
        local op = Overlord.Outpost
        if op and op.SanitizeGuildName then guild = op:SanitizeGuildName(guild) or "" end
    end
    return look .. ":" .. guild
end

local function Hour() return floor(SB.ServerNow() / 3600) end

local function Base36(n)
    if n < 1 then return "0" end
    local text = ""
    while n > 0 do
        local d = n % 36
        text = DIGITS:sub(d + 1, d + 1) .. text
        n = (n - d) / 36
    end
    return text
end

local function Code(n, size)
    local text = ""
    for _ = 1, size do
        local d = n % 64
        text = text .. DIGITS:sub(d + 1, d + 1)
        n = (n - d) / 64
    end
    return text
end

-- Two checksums of a name: one gives its bucket, the two together its mark of the day (salt): two
-- names that share a mark in one sweep do not in the next, so none hides another for good.
local function Hashes(name)
    local a, b = 7, 11
    for i = 1, #name do
        local c = byte(name, i)
        a = (a * 31 + c) % 2147483629
        b = (b * 131 + c) % 2147483587
    end
    return a, b
end

local function Mark(a, b, salt) return Code(floor((a * (salt * 2 + 1) + b) % 2147483629 / 8192), 3) end

-- What a row weighs in the checksum of its bucket; a bucket's checksum as an ask says it.
local function Weight(a, value) return (a * 7919 + value % 2147483629) % 2147483629 end
function LB:Sum(count, bucket, salt)
    local sum = 0
    for b = bucket, self.FINE - 1, count do sum = sum + (self.sums[b] or 0) end
    return Code(floor((sum % 2147483629 * (salt * 2 + 1)) % 2147483629 / 8192) % 4096, 2)
end

function LB:Refused(why)
    self.stats.refused[why] = (self.stats.refused[why] or 0) + 1
    return false
end

-- The rows of this realm type and region. Their index (bucket -> names) is built in slices the
-- first time; until then nothing is asked, answered nor added.
function LB:Store()
    if not OverlordDB then return nil end
    -- (The totals of 2.9.0 and 2.9.1, battlegrounds included: none of them is kept.)
    OverlordDB.lifetimeHK = nil
    OverlordDB.worldHK = type(OverlordDB.worldHK) == "table" and OverlordDB.worldHK or {}
    local pool = SB.Pool()
    local s = OverlordDB.worldHK[pool]
    if type(s) ~= "table" or type(s.rows) ~= "table" then
        s = { rows = {} }
        OverlordDB.worldHK[pool] = s
    end
    if type(s.who) ~= "table" then s.who = {} end
    -- (Read again once a day of session: the rows nobody dated for EXPIRE_H leave a board that runs for
    -- days as they leave one just loaded, or the two would never be the same.)
    local now = GetTime and GetTime() or 0
    if self._store == s and self.ready and now - (self.indexedAt or now) >= 86400 then self._store = nil end
    if self._store ~= s then
        self.indexedAt = now
        self._store, self.ready, self.n = s, false, 0
        self.buckets, self.sums, self.news, self.newsFrom, self.newsSeq = {}, {}, {}, {}, 0
        self.met, self.metN = {}, 0
        self.session = Code(math.random(0, 4095), 2)
        self._view, self.dirty, self.floor, self.seenRows = nil, true, nil, nil
        self.top, self.topAt = { low = 0, n = 0, rows = {} }, nil
        self:BuildIndex(s, nil)
    end
    return s
end

local function Valid(name, value, hour)
    if type(value) ~= "number" or type(name) ~= "string" or value ~= value
        or value < HOUR_SPAN or value >= HOUR_SPAN * (LB.TOTAL_MAX + 1) or value ~= floor(value) then return false end
    local total, at = Unpack(value)
    if total > LB.TOTAL_MAX or at > hour or hour - at > LB.EXPIRE_H then return false end
    local sync = Overlord.Sync
    return SB.Canonical(name) == name and not (sync and sync.IsDeniedKillContributor and sync:IsDeniedKillContributor(name))
end

function LB:BuildIndex(s, key)
    local rows, hour, left = s.rows, Hour(), 100
    while left > 0 do
        local name, value = next(rows, key)
        if name == nil then
            self.ready = true
            local ui = Overlord.LifetimeUI
            self.dirty, self._view = true, nil
            if ui and ui.Refresh then pcall(ui.Refresh, ui) end
            return
        end
        if Valid(name, value, hour) and self.n < self.ROWS_MAX then
            local who = s.who[name]
            if type(who) ~= "string" or #who > 100 then s.who[name] = "x:" end
            self:Index(name, value)
        else
            rows[name], s.who[name] = nil, nil
        end
        key, left = name, left - 1
    end
    local function nextSlice() if LB._store == s then LB:BuildIndex(s, key) end end
    if C_Timer and C_Timer.After then C_Timer.After(0, nextSlice) else nextSlice() end
end

-- The TOP highest rows, kept as rows come (value: total, then date, then side: the same order for all).
-- A row of the top that goes down leaves the list to be read again at the next ask or answer.
function LB:NoteTop(name, value)
    local top = self.top
    local held = top.rows[name]
    if held then
        if value < held then top.stale = true end
        top.rows[name] = value
    elseif top.n < self.TOP or value > top.low then
        top.rows[name], top.n = value, top.n + 1
    else
        return
    end
    self.topMoves = (self.topMoves or 0) + 1
    local lowest
    if top.n > self.TOP then
        for other, v in pairs(top.rows) do if not lowest or v < top.rows[lowest] then lowest = other end end
        top.rows[lowest], top.n = nil, top.n - 1
    end
    top.low = value
    for _, v in pairs(top.rows) do if v < top.low then top.low = v end end
end

function LB:Top()
    if self.top.stale then
        self.top = { low = 0, n = 0, rows = {} }
        for name, value in pairs(self._store.rows) do self:NoteTop(name, value) end
    end
    return self.top.rows
end

-- value, old: its row now and before (nil: new on the board).
function LB:Index(name, value, old)
    local a = (Hashes(name))
    local b = a % self.FINE
    self.sums[b] = ((self.sums[b] or 0) + Weight(a, value) - (old and Weight(a, old) or 0)) % 2147483629
    self:NoteTop(name, value)
    if old then return end
    local list = self.buckets[b]
    if not list then list = {} self.buckets[b] = list end
    list[#list + 1] = name
    self.n = self.n + 1
end

-- Full (20,000 players): the lowest totals leave, one in twenty at once, and none as low comes back
-- while the board stays near full.
function LB:Evict(s)
    local totals = {}
    for _, value in pairs(s.rows) do totals[#totals + 1] = floor(value / HOUR_SPAN) end
    table.sort(totals)
    self._view = nil
    self.floor = totals[math.max(1, floor(#totals / 20))]
    for b, list in pairs(self.buckets) do
        local kept, sum = {}, self.sums[b] or 0
        for _, name in ipairs(list) do
            if s.rows[name] < HOUR_SPAN * (self.floor + 1) and not (self.own and self.own.name == name) then
                sum = (sum - Weight((Hashes(name)), s.rows[name])) % 2147483629
                s.rows[name], s.who[name] = nil, nil
                self.n, self.stats.evicted = self.n - 1, self.stats.evicted + 1
            else
                kept[#kept + 1] = name
            end
        end
        self.buckets[b], self.sums[b] = kept, sum
    end
end

function LB:Changed()
    self.dirty = true
    local ui = Overlord.LifetimeUI
    if ui and ui.BoardChanged then pcall(ui.BoardChanged, ui) end
end

-- from: the neighbour it comes from, "own" for our own word. news: worth passing on at once.
-- who: class, race and guild ("wo2:Guild Name").
function LB:AddRow(name, faction, total, hour, from, news, who)
    total, hour = floor(tonumber(total) or 0), floor(tonumber(hour) or 0)
    if not (total >= 1 and total <= self.TOTAL_MAX) then return self:Refused("total") end
    local now = Hour()
    -- (Never ahead: the game's clock is the same for all, and a date to come would keep the true word of
    -- the player himself out.)
    if not (hour <= now and now - hour <= self.EXPIRE_H) then return self:Refused("date") end
    if faction ~= "Alliance" and faction ~= "Horde" then return self:Refused("faction") end
    local s = self:Store()
    if not s or not self.ready then return false end
    local value = Pack(total, hour, faction)
    local old = s.rows[name]
    if old then
        local _, oldHour = Unpack(old)
        if oldHour > hour or (oldHour == hour and old >= value) then return false end
    end
    if SB.Canonical(name) ~= name then return self:Refused("name") end
    if from ~= "own" then
        local sync, ladder = Overlord.Sync, Overlord.Leaderboard
        -- Nobody else speaks for us: a later word about us that is not ours makes us speak again.
        if sync and sync.GetPlayerFullName and sync:GetPlayerFullName() == name then
            self.contested = math.max(self.contested or 0, hour)
            return false
        end
        if sync and sync.IsDeniedKillContributor and sync:IsDeniedKillContributor(name) then return self:Refused("blocked") end
        local info = ladder and type(ladder.playerInfo) == "table" and ladder.playerInfo[name] or nil
        local known = info and info.faction
        if (known == "Alliance" or known == "Horde") and known ~= faction then return self:Refused("side") end
    end
    if not old then
        if self.n >= self.ROWS_MAX then self:Evict(s) end
        if self.floor and self.n < self.ROWS_MAX * 0.9 then self.floor = nil end
        if self.floor and total <= self.floor and from ~= "own" then return self:Refused("full") end
    end
    self:Index(name, value, old)
    s.rows[name], s.who[name] = value, who or "x:"
    self.stats.taken = self.stats.taken + 1
    self.dirty = true
    if news or now - hour <= 2 * self.PUBLISH_H then
        local seq = self.newsSeq + 1
        self.newsSeq, self.news[seq], self.newsFrom[seq] = seq, name, from
        self.news[seq - self.NEWS_KEEP], self.newsFrom[seq - self.NEWS_KEEP] = nil, nil
    end
    return true
end

-- The statistic "Honorable kills in the open world", nil when the game does not give it. Read as the
-- game's own Statistics tab reads it (GetStatistic(category, index) -> quantity, skip, statID; the
-- place of the line is kept), or else by its own number; either way only the line that says it is 381.
local function Quantity(q)
    if not SB.Readable(q) then return nil end
    -- ("--" for none yet.)
    if q == "--" then return 0 end
    -- (A text, "151" in game; a big one may carry the locale's thousands separator.)
    if type(q) == "string" and q:find("%d") then q = q:gsub("[^%d]", "") end
    q = tonumber(q)
    if not q or q ~= q or q < 0 then return nil end
    return floor(q)
end

function LB:WorldKills()
    if type(GetStatistic) ~= "function" then return nil end
    local cat, want = self.STAT_CATEGORY, self.STAT_WORLD
    local at = self.statIndex
    if at then
        local ok, q, _, id = pcall(GetStatistic, cat, at)
        if ok and id == want then return Quantity(q) end
        self.statIndex = nil
    end
    if type(GetCategoryNumAchievements) == "function" then
        local ok, n = pcall(GetCategoryNumAchievements, cat, true)
        n = ok and SB.Readable(n) and SB.Int(n) or 0
        for i = 1, math.min(n, 64) do
            local okI, q, _, id = pcall(GetStatistic, cat, i)
            if okI and id == want then
                self.statIndex = i
                return Quantity(q)
            end
        end
    end
    -- (Asked by its own id, the statistic may come back as its value alone.)
    local ok, q, _, id = pcall(GetStatistic, want)
    if ok and (id == want or id == nil) then return Quantity(q) end
    return nil
end

-- Our total as the game says it now, and our row when it is time to tell it again. Nothing while
-- the counter is not loaded: it reads 0, or less than this character already had.
function LB:ReadOwn()
    if Overlord.InstanceSuspended or not OverlordCharDB then return nil end
    -- (Realm rules not known yet: which board this character belongs to is not known either.)
    if Overlord.RulesetHold or Overlord.RulesetMismatch then return nil end
    local total = self:WorldKills()
    -- (3.0.2: without the kills of the Gurubashi Arena, which count in no ranking: CombatTracker.)
    if total then total = total - (tonumber(OverlordCharDB.arenaHK) or 0) end
    if not total or total < 1 or total > self.TOTAL_MAX then return nil end
    -- (The total of 2.9.0 and 2.9.1, battlegrounds included, is no floor for this one.)
    OverlordCharDB.lifetimeHK = nil
    if total < (tonumber(OverlordCharDB.worldHK) or 0) then
        -- (Still lower ten minutes on: the counter is loaded, what we kept was wrong.)
        local at = GetTime and GetTime() or 0
        self.lowerAt = self.lowerAt or at
        if at - self.lowerAt < 600 then return nil end
    end
    self.lowerAt = nil
    OverlordCharDB.worldHK = total
    local sync = Overlord.Sync
    local name = sync and sync.GetPlayerFullName and sync:GetPlayerFullName() or ""
    local faction = Overlord.PlayerFaction
    if SB.Canonical(name) ~= name or (faction ~= "Alliance" and faction ~= "Horde") then return nil end
    local s = self:Store()
    local _, class = UnitClass("player")
    local race = UnitRace and select(2, UnitRace("player"))
    local op = Overlord.Outpost
    local guild = op and op.GetLocalPlayerGuild and op:GetLocalPlayerGuild() or ""
    local kept = s and s.who[name]
    -- (In a guild whose name the game has not told yet: the one we said last.)
    if guild == "" and kept and IsInGuild and IsInGuild() then guild = kept:match(":(.*)$") or "" end
    local who = Who((CLASS_LETTER[class or ""] or "x")
        .. (sync.EncodeRaceWireField and sync:EncodeRaceWireField(race, UnitSex and UnitSex("player") or 0) or ""), guild) or "x:"
    local own = self.own
    if not own or own.total ~= total or own.name ~= name or own.who ~= who then
        if own then self.dirty = true end
        own = { name = name, faction = faction, total = total, who = who }
        self.own = own
    end
    if s and self.ready then
        local now, old = Hour(), s.rows[name]
        -- (A new guild is told the hour after: its total waits for it.)
        local said, at = 0, 0
        if old then said, at = Unpack(old) end
        local again = self.contested and now > self.contested
        if not old or again or (kept ~= who and now > at) or now - at >= self.REDATE_H or (total ~= said and now - at >= self.PUBLISH_H) then
            if self:AddRow(name, faction, total, now, "own", true, who) then self.contested = nil end
        end
    end
    return own
end

-- This session read the wrong realm rules: our row leaves the board it went to (Core).
function LB:Disown()
    local s, sync = self._store, Overlord.Sync
    local name = sync and sync.GetPlayerFullName and sync:GetPlayerFullName()
    if not s or not name then return end
    s.rows[name], s.who[name] = nil, nil
    self._store, self.ready, self.own, self._view = nil, false, nil, nil
end

-- ============================================================
-- Exchange (SideBoards asks, answers and times out for us)
-- ============================================================

local function Text(name, value, who)
    local total, hour, faction = Unpack(value)
    local look, guild = strsplit(":", who or "x:", 2)
    return name .. "," .. SB.CodeOf(faction) .. look .. "," .. Base36(total) .. "," .. Base36(hour) .. "," .. (guild or "")
end

local function Take(entry, from, news)
    local name, code, total, hour, guild = strsplit(",", entry, 5)
    local who = guild and Who(code:sub(2), guild)
    if not who then return LB:Refused("row") end
    return LB:AddRow(name, SB.FactionOf(code:sub(1, 1)), tonumber(total, 36), tonumber(hour, 36), from, news, who)
end

-- The names of one bucket out of <count> (a power of two): every fine bucket that falls in it.
-- Bucket <count>: the top.
function LB:Names(count, bucket, start, visit)
    if bucket == count then
        for name in pairs(self:Top()) do
            if visit(name) then return true end
        end
        return false
    end
    local steps = self.FINE / count
    for i = 0, steps - 1 do
        local list = self.buckets[bucket + ((start + i) % steps) * count]
        for j = 1, list and #list or 0 do
            if visit(list[j]) then return true end
        end
    end
    return false
end

-- Each neighbour has his own sweep: with one for all, two neighbours asked in turn took every other
-- bucket each, and half of the board was never asked to a friend of the other faction.
function LB:Met(peer)
    local met = self.met[peer]
    if not met then
        if self.metN >= self.MET_MAX then self.met, self.metN = {}, 0 end
        met = { turn = math.random(0, self.FINE - 1), same = 0, cursor = "0" }
        self.met[peer], self.metN = met, self.metN + 1
    end
    return met
end

function LB:AskBody(peer)
    local s = self:Store()
    self:ReadOwn()
    if not s or not self.ready then return nil end
    local rows = math.max(self.n, self.seenRows or 0)
    local count = 1
    while count < self.FINE and rows / count > self.BUCKET_ROWS do count = count * 2 end
    local met = self:Met(peer)
    -- (His last answer taught a lot: twice the names in one ask.)
    if met.behind and count > 1 then count = count / 2 end
    local bucket, salt = met.turn % count, math.random(0, 9999)
    local now = GetTime and GetTime() or 0
    met.top = count > 1 and (not self.topAt or now - self.topAt >= self.TOP_SEC)
    if met.top then bucket = count end
    local marks = {}
    self:Names(count, bucket, 0, function(name)
        local a, b = Hashes(name)
        local _, hour = Unpack(s.rows[name])
        marks[#marks + 1] = Mark(a, b, salt) .. Code(hour % 4096, 2)
        return #marks >= self.WORK_MAX / 4
    end)
    local sums = {}
    if not met.top then
        for i = 0, math.min(self.WINDOW, count) - 1 do sums[i + 1] = self:Sum(count, (bucket + i) % count, salt) end
    elseif self.top.n >= self.TOP then
        sums[1] = Base36((Unpack(self.top.low)))
    end
    met.count = count
    local own = self.own and s.rows[self.own.name]
    return string.format("%d:%d:%d:%s:%s:%s:%s", count, bucket, salt, met.cursor,
        own and Text(self.own.name, own, s.who[self.own.name]) or "", table.concat(sums), table.concat(marks))
end

-- The question has left (a busy relay refuses some): a top asked is not asked again for TOP_SEC.
function LB:Sent(peer)
    if self:Met(peer).top then self.topAt = GetTime and GetTime() or 0 end
end

function LB:AnswerBody(body, asker)
    local count, bucket, salt, cursor, own, sums, marks = strsplit(":", body, 7)
    count, bucket, salt = SB.Int(count), SB.Int(bucket), SB.Int(salt)
    local s = self:Store()
    if not s or not self.ready or not marks or not count or not bucket or not salt then return nil end
    if count < 1 or count > self.FINE or self.FINE % count ~= 0
        or bucket < 0 or bucket > count
        or salt < 0 or salt > 9999 or #marks > 5 * self.WORK_MAX
        or #sums > 2 * self.WINDOW or #sums > 2 * count then
        return self:Refused("ask")
    end
    -- (First-hand: the row of an ask must be the asker's own.)
    if own ~= "" then
        if strsplit(",", own, 2) ~= asker then self:Refused("not-his")
        elseif Take(own, asker, true) then self:Changed() end
    end
    local out, sent, bytes, newsLeft = {}, {}, 0, false
    local now = Hour()
    local function add(name, his)
        local value = s.rows[name]
        local _, hour = Unpack(value or 0)
        if not value or sent[name] or (name == asker and not his) or now - hour > self.EXPIRE_H then return end
        sent[name] = true
        out[#out + 1] = Text(name, value, s.who[name])
        bytes = bytes + #out[#out] + 1
    end
    -- A later word about him than his own, which he did not say: he is shown it (see ReadOwn).
    if own ~= "" and s.rows[asker] and Text(asker, s.rows[asker], s.who[asker]) ~= own then add(asker, true) end
    local reached = self.session .. "." .. self.newsSeq
    if cursor ~= "-" then
        -- (A first meeting starts a little before the present: what is told at login is news too.)
        local session, seen = strsplit(".", cursor, 2)
        seen = SB.Int(seen)
        if session ~= self.session or not seen then
            session, seen = self.session, math.max(0, self.newsSeq - self.NEWS_FIRST)
        end
        if session == self.session and seen and seen >= 0 and seen <= self.newsSeq then
            local seq = math.max(floor(seen), self.newsSeq - self.NEWS_KEEP)
            while seq < self.newsSeq and #out < self.NEWS_ROWS and bytes < self.ANSWER_BYTES do
                seq = seq + 1
                if self.newsFrom[seq] ~= asker then add(self.news[seq]) end
            end
            newsLeft = seq < self.newsSeq
            reached = self.session .. "." .. seq
        end
    end
    local held, work = {}, 0
    for i = 1, #marks - 4, 5 do
        local date = marks:sub(i + 3, i + 4)
        held[marks:sub(i, i + 2)] = (DIGITS:find(date:sub(1, 1), 1, true) or 1) - 1
            + 64 * ((DIGITS:find(date:sub(2, 2), 1, true) or 1) - 1)
    end
    -- (A row below all of his top is no news there: he may hold it, without saying so.)
    local least = 0
    if bucket == count then
        least, sums = tonumber(sums, 36) or 0, ""
    end
    local matched, same = 0, true
    local cut = self:Names(count, bucket, math.random(0, self.FINE - 1), function(name)
        work = work + 1
        if #out >= self.ANSWER_ROWS or bytes >= self.ANSWER_BYTES or work > self.WORK_MAX then return true end
        local a, b = Hashes(name)
        local theirs = held[Mark(a, b, salt)]
        local total, hour = Unpack(s.rows[name])
        if total < least then return end
        local newer = theirs and (hour - theirs) % 4096 or 1
        if theirs then matched = matched + 1 end
        if newer ~= 0 then same = false end
        if newer > 0 and newer < 2048 then add(name) end
    end)
    -- The same names at the same hours, and yet not the same sum: a player told two totals within one
    -- hour (a session lost before its save). Our rows go, the higher total stays (AddRow), on his side
    -- at this answer, on ours at our own ask.
    if not cut and same and matched == floor(#marks / 5) and #sums >= 2
        and sums:sub(1, 2) ~= self:Sum(count, bucket, salt) then
        cut = self:Names(count, bucket, math.random(0, self.FINE - 1), function(name)
            if #out >= self.ANSWER_ROWS or bytes >= self.ANSWER_BYTES then return true end
            add(name)
        end)
    end
    local more = (cut and 1 or 0) + (newsLeft and 2 or 0)
    self.stats.swept = self.stats.swept + 1
    local nextOne = 0
    for i = 1, #sums / 2 - 1 do
        if sums:sub(2 * i + 1, 2 * i + 2) ~= self:Sum(count, (bucket + i) % count, salt) then nextOne = i break end
    end
    return string.format("%d:%s:%d:%d:%s", self.n, reached, more, nextOne, table.concat(out, "="))
end

-- An answer: the seconds until the next ask, and true when the whole board was found the same there.
function LB:TakeBody(body, peer)
    local count, cursor, more, nextOne, rows = strsplit(":", body, 5)
    if not rows then return self.GAP end
    local met = self:Met(peer)
    local n = math.min(self.ROWS_MAX, SB.Int(count) or 0)
    self.seenRows = math.max(n, floor((self.seenRows or 0) * 0.9))
    more = SB.Int(more) or 0
    local window = math.min(self.WINDOW, met.count or 1)
    if #cursor <= 12 then met.cursor = cursor end
    local taken, added, top, moves = 0, 0, met.top, self.topMoves
    met.top = nil
    for entry in rows:gmatch("[^=]+") do
        taken = taken + 1
        if taken > self.ANSWER_ROWS + self.NEWS_ROWS then break end
        if Take(entry, peer) then added = added + 1 end
    end
    if added > 0 then self:Changed() end
    if top then
        -- (It taught something: the next neighbour is asked for his top too.)
        if self.topMoves == moves then return (met.behind or self.n < n * 0.9) and self.GAP_MORE or self.GAP end
        self.topAt = nil
        return self.GAP_MORE
    end
    met.behind = added >= self.MANY
    -- (A bucket answered in part is asked again: what came is marked, the rest follows.)
    if more % 2 == 0 or added == 0 then
        nextOne = SB.Int(nextOne) or 0
        if nextOne < 1 or nextOne >= window then nextOne = window end
        met.turn = met.turn + nextOne
        met.same = added == 0 and nextOne == window and met.same + window or 0
    else
        met.same = 0
    end
    if more > 0 and added > 0 then return self.GAP_MORE end
    -- (No count: the board was read again since our ask, nothing was compared.)
    local same = met.count ~= nil and met.same >= met.count and self.n == n
    if same then met.same = 0 end
    return ((added > 0 and self.n < n * 0.9) or added >= self.MANY) and self.GAP_MORE or self.GAP, same
end

SB:Register({
    id = LB.BOARD_ID,
    since = LB.SINCE,
    exchange = true,
    ask = function(peer) return LB:AskBody(peer) end,
    answer = function(body, asker) return LB:AnswerBody(body, asker) end,
    receive = function(body, peer) return LB:TakeBody(body, peer) end,
    sent = function(peer) LB:Sent(peer) end,
})

-- ============================================================
-- Reading the board (window)
-- ============================================================

-- total, side, class, race, sex, guild of a player of the board.
function LB:Row(name)
    local own, s = self.own, self._store
    local total, faction, who
    if own and own.name == name then
        total, faction, who = own.total, own.faction, own.who
    else
        local value = s and s.rows[name]
        if not value then return nil end
        local _
        total, _, faction = Unpack(value)
        who = s.who[name]
    end
    local look, guild = strsplit(":", who or "x:", 2)
    local sync = Overlord.Sync
    local race, sex
    if #look > 1 and sync and sync.DecodeRaceWireField then race, sex = sync:DecodeRaceWireField(look:sub(2)) end
    return total, faction, CLASS_OF[look:sub(1, 1)], race, sex, guild or ""
end

-- The guild and side of a player, nothing else (a search reads the whole board).
function LB:Guild(name)
    local own, s = self.own, self._store
    local who = own and own.name == name and own.who or s and s.who[name] or "x:"
    local value = s and s.rows[name]
    local side = own and own.name == name and own.faction or value and (value % 2 == 1 and "Horde" or "Alliance")
    return who:sub((who:find(":", 1, true) or #who) + 1), side
end

local function GuildBefore(a, b)
    if a.total ~= b.total then return a.total > b.total end
    if a.guild ~= b.guild then return a.guild < b.guild end
    return a.faction < b.faction
end

-- The window's tables, highest total first, ties by name, our own total as the game says it now:
--   { players = names, guilds = { guild, faction, total, members, place }, place, guildPlace,
--     alliance, horde (sums) }, and our own row.
-- Sorted again at most every VIEW_SEC while the window is open (longer past 2,500 players: 5 ms for
-- 5,000, 20 for 20,000), never while it is closed.
function LB:ViewGap() return self.VIEW_SEC * math.max(1, math.ceil((self.n or 0) / 2500)) end

function LB:GetBoard()
    local own = self:ReadOwn() or self.own
    local now = GetTime and GetTime() or 0
    local view = self._view
    if view and not (self.dirty and now - view.at >= self:ViewGap()) then return view, own end
    local s = self:Store()
    local names, keys, players = {}, {}, {}
    local guilds, byName, sums = {}, { Alliance = {}, Horde = {} }, { Alliance = 0, Horde = 0 }
    local function count(name, total, faction, who)
        local n = #names + 1
        names[n], keys[n] = name, total * 32768 + n
        sums[faction] = sums[faction] + total
        local guild = who and who:sub((who:find(":", 1, true) or #who) + 1) or ""
        if guild == "" then return end
        local entry = byName[faction][guild]
        if not entry then
            entry = { guild = guild, faction = faction, total = 0, members = 0 }
            byName[faction][guild] = entry
            guilds[#guilds + 1] = entry
        end
        entry.total, entry.members = entry.total + total, entry.members + 1
    end
    for name, value in pairs(s and self.ready and s.rows or {}) do
        if not own or name ~= own.name then
            local total, _, faction = Unpack(value)
            count(name, total, faction, s.who[name])
        end
    end
    if own then count(own.name, own.total, own.faction, own.who) end
    table.sort(keys)
    local n, first = #keys, 1
    for i = n, 1, -1 do
        local at = n - i + 1
        players[at] = names[keys[i] % 32768]
        -- A run of equal totals just ended: in the order of the names.
        if i == 1 or floor(keys[i - 1] / 32768) ~= floor(keys[i] / 32768) then
            if at > first then
                local run = {}
                for j = first, at do run[#run + 1] = players[j] end
                table.sort(run)
                for j = first, at do players[j] = run[j - first + 1] end
            end
            first = at + 1
        end
    end
    table.sort(guilds, GuildBefore)
    view = { players = players, guilds = guilds, at = now, alliance = sums.Alliance, horde = sums.Horde }
    if own then
        for i = 1, n do if players[i] == own.name then view.place = i break end end
    end
    local ours = own and own.who:match(":(.+)$")
    for i, entry in ipairs(guilds) do
        entry.place = i
        if entry.guild == ours and entry.faction == own.faction then view.guildPlace = i end
    end
    -- (While the index is being built the board is not all there: nothing to keep.)
    if self.ready then self._view, self.dirty = view, false end
    return view, own
end

-- The window closed: its tables go with it.
function LB:ForgetView() self._view = nil end

function LB:GetStats()
    return self.ready and self.n or 0, self.stats.refused, self.stats.evicted
end

Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["LifetimeBoard.lua"] = function() return { LB = LB } end
