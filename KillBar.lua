-- KillBar.lua - Honorable kills made on the front of the day, per faction: the bar under the
-- weekly domination (UI.lua). For show only: nothing reads it to score anything.
-- Each client counts its own honorable kills there (NoteOwn) and tells its count of the day inside
-- the messages that already carry its kill total (Stamp). Everybody keeps one number per player,
-- the highest heard: order, repeats and roads never matter. What was missed comes from the side
-- boards' catch-up (SideBoards.lua, board "D"). The day's turn empties the table.
Overlord = Overlord or {}
Overlord.KillBar = Overlord.KillBar or {}
local bar = Overlord.KillBar

bar.ROWS_MAX = 16000
bar.ANSWER_BYTES = 2600
bar.BUCKETS = 64
bar.revision = 0
bar.stats = { refused = 0 }

local floor = math.floor
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"
local VALUE = {}
for i = 1, 64 do VALUE[DIGITS:sub(i, i)] = i - 1 end
local ID_SPAN = 16777216 -- 2^24
local PRIME = 67108859 -- under 2^26: the products below stay exact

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

local function Ceiling() return tonumber(Overlord.PLAUSIBLE_SYNC_KILL_CEILING) or 15000 end
local function Side(faction) return faction == "Alliance" and 0 or faction == "Horde" and 1 or nil end

-- The day in force (Fronts GetDayTurn): nil with the trial off, or while the week is unknown.
local function Serial()
    local fronts = Overlord.Fronts
    return fronts and fronts.GetDayTurn and fronts:GetDayTurn() or nil
end

-- A player's key: his id and his side together (two rows never disagree about a side).
local function KeyOf(name, faction)
    local sync, side = Overlord.Sync, Side(faction)
    local identity = side and sync and sync.GetCaptureContributorDedupKey and sync:GetCaptureContributorDedupKey(name)
    if not identity then return nil end
    return (Overlord.SideBoards.Hash(identity) % ID_SPAN) * 2 + side
end

-- The table of this pool and day, the only door to it: another day starts empty. nil when no day is known.
function bar:Data()
    local serial = Serial()
    local boards = Overlord.SideBoards
    if not serial or not boards or type(OverlordDB) ~= "table" then return nil end
    local pool = boards.Pool()
    if pool == "" then return nil end
    local data = self.data
    if data and data.day == serial and data.pool == pool and OverlordDB.killBar and OverlordDB.killBar[pool] == data.saved then
        return data
    end
    if type(OverlordDB.killBar) ~= "table" then OverlordDB.killBar = {} end
    local all = OverlordDB.killBar
    for other, old in pairs(all) do
        if type(old) ~= "table" or old.day ~= serial or type(old.rows) ~= "table" then all[other] = nil end
    end
    local saved = all[pool] or { day = serial, rows = {} }
    all[pool] = saved
    data = { day = serial, pool = pool, saved = saved, rows = saved.rows, n = 0, [0] = 0, [1] = 0 }
    local top = Ceiling()
    for key, count in pairs(saved.rows) do
        if type(key) ~= "number" or key ~= floor(key) or key < 0 or key >= 2 * ID_SPAN
            or type(count) ~= "number" or count ~= floor(count) or count < 1 or count > top then
            saved.rows[key] = nil
        else
            data.n = data.n + 1
            data[key % 2] = data[key % 2] + count
        end
    end
    self.data = data
    self.revision = self.revision + 1
    return data
end

-- true when it taught something: only a higher count is taken.
local function Merge(data, key, count)
    local held = data.rows[key]
    if count <= (held or 0) then return false end
    if count > Ceiling() or (not held and data.n >= bar.ROWS_MAX) then
        bar.stats.refused = bar.stats.refused + 1
        return false
    end
    if not held then data.n = data.n + 1 end
    data.rows[key] = count
    data[key % 2] = data[key % 2] + count - (held or 0)
    bar.revision = bar.revision + 1
    return true
end

-- Honorable kills of ours, credited where we stand (Combat:CreditHonorableKills, before our total leaves).
function bar:NoteOwn(count)
    local fronts = Overlord.Fronts
    if Overlord.InstanceSuspended or not fronts or not fronts:IsFeaturedFrontActive() then return end
    local data, sync = self:Data(), Overlord.Sync
    local key = data and KeyOf(sync and sync:GetPlayerFullName(), Overlord.PlayerFaction)
    -- (On top of the count held for us: after a crash the others gave it back.)
    if key then Merge(data, key, (data.rows[key] or 0) + count) end
end

-- Alliance, Horde, day; nil when no day is known.
function bar:Totals()
    local data = self:Data()
    if not data then return nil end
    return data[0], data[1], data.day, data.n
end

-- ============================================================
-- Token of 4 characters: the day (one), then the count and the side (three). At the end of the
-- place of a kill total ("name:<place>~<token>:total:..."), last field of a bridge copy.
-- ============================================================

-- What we hold for a player, never above the total it travels with (a receiver would refuse it).
function bar:TokenFor(name, faction, total)
    local data = self:Data()
    local key = data and KeyOf(name, faction)
    local count = key and data.rows[key]
    if not count then return nil end
    count = math.min(count, floor(tonumber(total) or 0))
    if count < 1 then return nil end
    return Encode(data.day % 64, 1) .. Encode(count * 2 + key % 2, 3)
end

function bar:TakeToken(token, name, faction, total)
    if type(token) ~= "string" or #token ~= 4 then return false end
    local data = self:Data()
    local day, value = Decode(token:sub(1, 1)), Decode(token:sub(2))
    if not data or not day or not value or day ~= data.day % 64 then return false end
    local count = floor(value / 2)
    if value % 2 ~= Side(faction) or count < 1 or count > (tonumber(total) or 0) then return false end
    local key = KeyOf(name, faction)
    return key ~= nil and Merge(data, key, count)
end

-- Our kill total about to leave, with our count of the day when there is one and it fits.
function bar:Stamp(payload)
    local head, total, tail = payload:match("^([^:]*:[^:]*):(%d+)(:.*)$")
    local sync = Overlord.Sync
    local token = head and self:TokenFor(sync:GetPlayerFullName(), Overlord.PlayerFaction, total)
    if not token or #payload + 5 > (sync.MAX_KILL_PAYLOAD_BYTES or 250) then return payload end
    return head .. "~" .. token .. ":" .. total .. tail
end

-- The place of a received kill total, and the token behind it.
function bar.Split(place)
    if type(place) ~= "string" then return place end
    local clean, token = place:match("^([^~]*)~(.*)$")
    if not clean then return place end
    return clean, token
end

-- ============================================================
-- Catch-up between neighbours. Rows of 7 characters: 4 for the id, 3 for the count and the side.
-- The question holds one mark per bucket (order does not matter; another salt each time, so that
-- a chance match does not last); the answer brings the buckets that differ.
--   question <day>:<salt>:<64 marks of 2 characters>      answer <day>:<1 when cut>:<rows>
-- ============================================================
local function Marks(data, salt)
    local marks, sizes, second = {}, {}, (salt * 48271 + 11) % PRIME
    for b = 0, bar.BUCKETS - 1 do marks[b], sizes[b] = 0, 0 end
    for key, count in pairs(data.rows) do
        local h = (key * salt + count * second) % PRIME
        local b = floor(key / 2) % bar.BUCKETS
        -- (Squared: two players who swapped their counts must not cancel out.)
        marks[b], sizes[b] = (marks[b] + (h * h) % PRIME) % 4096, sizes[b] + 1
    end
    return marks, sizes
end

function bar:AskBody()
    local data = self:Data()
    if not data then return nil end
    local salt = math.random(1, PRIME - 1)
    local marks, out = Marks(data, salt), {}
    for b = 0, self.BUCKETS - 1 do out[b + 1] = Encode(marks[b], 2) end
    return string.format("%d:%d:%s", data.day, salt, table.concat(out))
end

function bar:AnswerBody(text)
    local data = self:Data()
    local day, salt, theirs = tostring(text):match("^(%d+):(%d+):([%w_-]+)$")
    day, salt = tonumber(day), tonumber(salt)
    if not data or not day or salt < 1 or salt >= PRIME or #theirs ~= 2 * self.BUCKETS then return nil end
    -- (Another day, a clock a few seconds apart at the turn: answered, or we would pass for silent.)
    if day ~= data.day then return data.day .. ":0:" end
    local marks, sizes = Marks(data, salt)
    local out, room, more, from = {}, floor(self.ANSWER_BYTES / 7), 0, math.random(0, self.BUCKETS - 1)
    -- (Only the buckets this answer has room for, from a random one on: the table may hold thousands.)
    local wanted, planned
    for i = 0, self.BUCKETS - 1 do
        local b = (from + i) % self.BUCKETS
        if Encode(marks[b], 2) ~= theirs:sub(2 * b + 1, 2 * b + 2) then
            wanted, planned = wanted or {}, planned or 0
            if planned <= room then wanted[b] = {} else more = 1 end
            planned = planned + sizes[b]
        end
    end
    if not wanted then return data.day .. ":0:" end
    for key in pairs(data.rows) do
        local rows = wanted[floor(key / 2) % self.BUCKETS]
        if rows then rows[#rows + 1] = key end
    end
    for i = 0, self.BUCKETS - 1 do
        -- (Written out only for those that leave: the table may hold thousands.)
        for _, key in ipairs(wanted[(from + i) % self.BUCKETS] or {}) do
            if #out >= room then more = 1 break end
            out[#out + 1] = Encode(floor(key / 2), 4) .. Encode(data.rows[key] * 2 + key % 2, 3)
        end
    end
    return string.format("%d:%d:%s", data.day, more, table.concat(out))
end

-- Seconds to the next question. (Never "he holds just what we hold": that leaves a neighbour out
-- for half an hour, and a fight starts in less.)
function bar:TakeBody(text)
    local data = self:Data()
    local day, more, rows = tostring(text):match("^(%d+):([01]):([%w_-]*)$")
    if not data or tonumber(day) ~= data.day or #rows % 7 ~= 0 or #rows > self.ANSWER_BYTES then return 300 end
    local taught = false
    for at = 1, #rows, 7 do
        local id, value = Decode(rows:sub(at, at + 3)), Decode(rows:sub(at + 4, at + 6))
        if value > 1 and Merge(data, id * 2 + value % 2, floor(value / 2)) then taught = true end
    end
    -- (A cut answer goes on once the neighbour's minute is over: asked before, he says nothing.)
    return taught and (more == "1" and 60 or 110) or 300
end

if Overlord.SideBoards and Overlord.SideBoards.Register then
    Overlord.SideBoards:Register({
        id = "D",
        since = { 2, 12, 0 },
        exchange = true,
        budget = bar.ANSWER_BYTES,
        ask = function() return bar:AskBody() end,
        answer = function(text) return bar:AnswerBody(text) end,
        receive = function(text) return bar:TakeBody(text) end,
    })
end
