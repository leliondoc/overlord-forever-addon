-- KillBar.lua - Honorable kills of each side in the fight of the moment, one fight per continent: the open
-- front since it opened, or the besieged city (Campaign.lua). The bar under the weekly domination
-- (UI.lua). For show only: nothing reads it to score anything.
-- Each client counts its own honorable kills there (NoteOwn) and tells its count inside the messages
-- that already carry its kill total (Stamp). Everybody keeps one number per player and continent, the
-- highest heard: order, repeats and roads never matter. What was missed comes from the side boards'
-- catch-up (SideBoards.lua, board "D"). A front that moves empties the count of its continent.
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

-- The fight of a continent (0: EK, 1: K): its key, the same for all who hold the same step of the line, and
-- its turn, another at every change. nil with the campaign off, or while the week is unknown.
local CONTINENT = { [0] = "EK", [1] = "K" }
local INDEX = { EK = 0, K = 1 }
local function Fight(c)
    local campaign = Overlord.Campaign
    local state = campaign and Overlord.Fronts and Overlord.Fronts.CAMPAIGN and campaign:State(CONTINENT[c])
    if not state then return nil end
    return campaign:Key(CONTINENT[c]), (state.n * 3 + (state.city and 1 or state.held and 2 or 0)) % 32
end
local function Seal(key) return Encode(Overlord.SideBoards.Hash(key) % ID_SPAN, 4) end

-- A player's key: his id, the continent and his side together (two rows never disagree about a side).
local function KeyOf(name, faction, c)
    local sync, side = Overlord.Sync, Side(faction)
    local identity = side and sync and sync.GetCaptureContributorDedupKey and sync:GetCaptureContributorDedupKey(name)
    if not identity then return nil end
    return (Overlord.SideBoards.Hash(identity) % ID_SPAN) * 4 + c * 2 + side
end

-- The table of this pool, the only door to it: a continent whose fight changed starts empty. nil when the
-- campaign is not known. data[0..3]: the sums, by continent * 2 + side.
function bar:Data()
    local ek, k = Fight(0), Fight(1)
    local boards = Overlord.SideBoards
    if not ek or not k or not boards or type(OverlordDB) ~= "table" then return nil end
    local pool = boards.Pool()
    if pool == "" then return nil end
    local data = self.data
    if data and data.EK == ek and data.K == k and data.pool == pool and OverlordDB.killBar and OverlordDB.killBar[pool] == data.saved then
        return data
    end
    if type(OverlordDB.killBar) ~= "table" then OverlordDB.killBar = {} end
    local all = OverlordDB.killBar
    for other, old in pairs(all) do
        if type(old) ~= "table" or not (old.EK == ek or old.K == k) or type(old.rows) ~= "table" then all[other] = nil end
    end
    local saved = all[pool] or { rows = {} }
    all[pool] = saved
    local same = { [0] = saved.EK == ek, [1] = saved.K == k }
    saved.EK, saved.K = ek, k
    data = { EK = ek, K = k, pool = pool, saved = saved, rows = saved.rows, n = 0, last = {}, [0] = 0, [1] = 0, [2] = 0, [3] = 0 }
    local top = Ceiling()
    for key, count in pairs(saved.rows) do
        if type(key) ~= "number" or key ~= floor(key) or key < 0 or key >= 4 * ID_SPAN or not same[floor(key / 2) % 2]
            or type(count) ~= "number" or count ~= floor(count) or count < 1 or count > top then
            saved.rows[key] = nil
        else
            data.n = data.n + 1
            data[key % 4] = data[key % 4] + count
        end
    end
    self.data = data
    self.revision = self.revision + 1
    return data
end

-- true when it taught something: only a higher count is taken.
local function Merge(data, key, count)
    local held = data.rows[key]
    data.last[floor(key / 4)] = floor(key / 2) % 2 -- (where he was last heard to fight)
    if count <= (held or 0) then return false end
    if count > Ceiling() or (not held and data.n >= bar.ROWS_MAX) then
        bar.stats.refused = bar.stats.refused + 1
        return false
    end
    if not held then data.n = data.n + 1 end
    data.rows[key] = count
    data[key % 4] = data[key % 4] + count - (held or 0)
    bar.revision = bar.revision + 1
    return true
end

-- Honorable kills of ours, credited where we stand (Combat:CreditHonorableKills, before our total leaves).
function bar:NoteOwn(count)
    local fronts = Overlord.Fronts
    if Overlord.InstanceSuspended or not fronts or not fronts:IsFeaturedFrontActive() then return end
    local data, sync = self:Data(), Overlord.Sync
    local c = data and INDEX[Overlord:GetPlayerContinent() or ""]
    local key = c and KeyOf(sync and sync:GetPlayerFullName(), Overlord.PlayerFaction, c)
    -- (On top of the count held for us: after a crash the others gave it back.)
    if key then Merge(data, key, (data.rows[key] or 0) + count) end
end

-- Of a continent ("EK", "K"): Alliance, Horde, the key of its fight; nil when it is not known.
function bar:Totals(continent)
    local data, at = self:Data(), (INDEX[continent] or 0) * 2
    if not data then return nil end
    return data[at], data[at + 1], data[continent], data.n
end

-- ============================================================
-- Token of 4 characters: continent and turn of its line (one), then the count and the side (three). At the end of the
-- place of a kill total ("name:<place>~<token>:total:..."), last field of a bridge copy.
-- ============================================================

-- What we hold for a player, never above the total it travels with (a receiver would refuse it).
function bar:TokenFor(name, faction, total)
    local data = self:Data()
    local key = data and KeyOf(name, faction, 0)
    -- (The fight he was last heard in; the other one comes by the catch-up.)
    local c = key and data.last[floor(key / 4)] or 0
    if key and not data.rows[key + 2 * c] then c = 1 - c end
    key = key and key + 2 * c
    local count = key and data.rows[key]
    if not count then return nil end
    count = math.min(count, floor(tonumber(total) or 0))
    if count < 1 then return nil end
    return Encode(c * 32 + select(2, Fight(c)), 1) .. Encode(count * 2 + key % 2, 3)
end

function bar:TakeToken(token, name, faction, total)
    if type(token) ~= "string" or #token ~= 4 then return false end
    local data = self:Data()
    local day, value = Decode(token:sub(1, 1)), Decode(token:sub(2))
    if not data or not day or not value then return false end
    local c = floor(day / 32)
    if day % 32 ~= select(2, Fight(c)) then return false end
    local count = floor(value / 2)
    if value % 2 ~= Side(faction) or count < 1 or count > (tonumber(total) or 0) then return false end
    local key = KeyOf(name, faction, c)
    return key ~= nil and Merge(data, key, count)
end

-- Our kill total about to leave, with our count of the fight when there is one and it fits.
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
-- Catch-up between neighbours. Rows of 7 characters: 4 for the id, 3 for the count, the continent and
-- the side. The question holds one mark per bucket, half of them for each continent (order does not
-- matter; another salt each time, so that a chance match does not last); the answer brings the buckets
-- that differ, of the continents whose fight is the same for both.
--   fights: 4 characters for EK, 4 for K
--   question <fights>:<salt>:<64 marks of 2 characters>      answer <fights>:<1 when cut>:<rows>
-- ============================================================
local HALF = bar.BUCKETS / 2
local function BucketOf(key) return (floor(key / 2) % 2) * HALF + floor(key / 4) % HALF end
local function Fights(data)
    if not data.seals then data.seals = Seal(data.EK) .. Seal(data.K) end
    return data.seals
end
local function Marks(data, salt)
    local marks, sizes, second = {}, {}, (salt * 48271 + 11) % PRIME
    for b = 0, bar.BUCKETS - 1 do marks[b], sizes[b] = 0, 0 end
    for key, count in pairs(data.rows) do
        local h = (key * salt + count * second) % PRIME
        local b = BucketOf(key)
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
    return string.format("%s:%d:%s", Fights(data), salt, table.concat(out))
end

function bar:AnswerBody(text)
    local data = self:Data()
    local fights, salt, theirs = tostring(text):match("^([%w_-]+):(%d+):([%w_-]+)$")
    salt = tonumber(salt)
    if not data or not salt or #fights ~= 8 or salt < 1 or salt >= PRIME or #theirs ~= 2 * self.BUCKETS then return nil end
    local ours = Fights(data)
    local same = { [0] = fights:sub(1, 4) == ours:sub(1, 4), [1] = fights:sub(5) == ours:sub(5) }
    -- (Another fight, at the turn of a front: answered, or we would pass for silent.)
    if not same[0] and not same[1] then return ours .. ":0:" end
    local marks, sizes = Marks(data, salt)
    local out, room, more, from = {}, floor(self.ANSWER_BYTES / 7), 0, math.random(0, self.BUCKETS - 1)
    -- (Only the buckets this answer has room for, from a random one on: the table may hold thousands.)
    local wanted, planned
    for i = 0, self.BUCKETS - 1 do
        local b = (from + i) % self.BUCKETS
        if same[floor(b / HALF)] and Encode(marks[b], 2) ~= theirs:sub(2 * b + 1, 2 * b + 2) then
            wanted, planned = wanted or {}, planned or 0
            if planned <= room then wanted[b] = {} else more = 1 end
            planned = planned + sizes[b]
        end
    end
    if not wanted then return ours .. ":0:" end
    for key in pairs(data.rows) do
        local rows = wanted[BucketOf(key)]
        if rows then rows[#rows + 1] = key end
    end
    for i = 0, self.BUCKETS - 1 do
        -- (Written out only for those that leave: the table may hold thousands.)
        for _, key in ipairs(wanted[(from + i) % self.BUCKETS] or {}) do
            if #out >= room then more = 1 break end
            out[#out + 1] = Encode(floor(key / 4), 4) .. Encode(data.rows[key] * 4 + key % 4, 3)
        end
    end
    return string.format("%s:%d:%s", ours, more, table.concat(out))
end

-- Seconds to the next question. (Never "he holds just what we hold": that leaves a neighbour out
-- for half an hour, and a fight starts in less.)
function bar:TakeBody(text)
    local data = self:Data()
    local fights, more, rows = tostring(text):match("^([%w_-]+):([01]):([%w_-]*)$")
    if not data or not fights or #fights ~= 8 or #rows % 7 ~= 0 or #rows > self.ANSWER_BYTES then return 300 end
    local taught, ours = false, Fights(data)
    local same = { [0] = fights:sub(1, 4) == ours:sub(1, 4), [1] = fights:sub(5) == ours:sub(5) }
    for at = 1, #rows, 7 do
        local id, value = Decode(rows:sub(at, at + 3)), Decode(rows:sub(at + 4, at + 6))
        if value > 3 and same[floor(value / 2) % 2] and Merge(data, id * 4 + value % 4, floor(value / 4)) then taught = true end
    end
    -- (A cut answer goes on once the neighbour's minute is over: asked before, he says nothing.)
    return taught and (more == "1" and 60 or 110) or 300
end

if Overlord.SideBoards and Overlord.SideBoards.Register then
    Overlord.SideBoards:Register({
        id = "D",
        since = { 3, 0, 0 },
        exchange = true,
        budget = bar.ANSWER_BYTES,
        ask = function() return bar:AskBody() end,
        answer = function(text) return bar:AnswerBody(text) end,
        receive = function(text) return bar:TakeBody(text) end,
    })
end
