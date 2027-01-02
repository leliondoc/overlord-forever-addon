-- Campaign.lua - the moving front: the roads of war fronts of each continent, one open on each, two at a fork.
-- All that is shared is one small register per continent: the last step of the line. Registers
-- merge by a strict order (Better), so any delivery order gives one state; everything else (the
-- fronts open, since when, the besieged city, the weekly bar) is computed from the register, the
-- server clock and the week. Where the road forks both ways are open: the first front won there is the
-- next step, and closes the other. Nothing heard is ever refused because of what this client believes.
Overlord = Overlord or {}
local C = Overlord.Campaign or {}
Overlord.Campaign = C

-- Part of the front marks and of the map layout (Fronts.lua): raise it with ANY change below.
C.RULES = 2
C.SIEGE_SEC, C.ASSAULT_SEC, C.STEP_SEC, C.AHEAD_SEC = 3600, 3600, 3600, 60
C.CONTESTED_SEC = 1800

local M4 = 1679616 -- 36^4 seconds, 19.4 days
local MAX_N = 215 -- steps in a week: the most that four digits hold with k and o (a win an hour is 168)
local WEEK, WEEK_ZERO = 604800, 1578384000
-- The roads of a continent, each from the Horde's city to the Alliance's: a Horde win goes right, an
-- Alliance win left. Roads share their first fronts, then part: after a Horde win on the last shared one,
-- the next front of every road is open at once (the fork).
-- start: the front open at the weekly reset, and again when the leader of a city is slain.
local WAYS = {
    EK = { start = "arathi", roads = {
        { fronts = { "tirisfal", "hillsbrad", "arathi", "loch_modan", "dun_morogh" }, Horde = 1458, Alliance = 1455 },
        { fronts = { "tirisfal", "hillsbrad", "arathi", "riverglades", "redridge", "elwynn" }, Horde = 1458, Alliance = 1453 },
    } },
    K = { start = "stonetalon", roads = {
        { fronts = { "durotar", "barrens", "stonetalon", "ashenvale", "darkshore" }, Horde = 1454, Alliance = 1457 },
    } },
    -- The Eastern Kingdoms in the week of 3.0.1 only: the road 3.0.0 was on that week, and the fork. What
    -- was won before the update goes on (Adopt, below); the roads above begin at the next weekly reset.
    EK_JOINED = { start = "riverglades", roads = {
        { fronts = { "hillsbrad", "arathi", "loch_modan", "dun_morogh" }, Horde = 1458, Alliance = 1455 },
        { fronts = { "hillsbrad", "arathi", "riverglades", "redridge", "elwynn" }, Horde = 1458, Alliance = 1453 },
    } },
}
local JOINED = 364 -- the number of that week (see C:Week)
-- A place of the war: { fronts = { one, or both of a fork } } or { city, side }. By continent:
-- at[front] = its place alone, order[front] = how far from the Horde, road[front] = its road (nil: shared),
-- before[front] = the front next to it towards the Horde, to[horde][front] = the place a win there leads to, held[city] = the place once that city held out.
for _, ways in pairs(WAYS) do
    ways.at, ways.order, ways.road, ways.to, ways.held = {}, {}, {}, { [true] = {}, [false] = {} }, {}
    ways.gate, ways.before = {}, {}
    local first, seen = ways.roads[1].fronts, {}
    for r, road in ipairs(ways.roads) do
        for i, id in ipairs(road.fronts) do
            seen[id] = (seen[id] or 0) + 1
            ways.at[id], ways.order[id], ways.road[id] = ways.at[id] or { fronts = { id } }, i, r
            ways.before[id] = road.fronts[i - 1]
        end
    end
    local shared = 0
    for i, id in ipairs(first) do
        if seen[id] == #ways.roads and #ways.roads > 1 then ways.road[id], shared = nil, i end
    end
    local fork = { fronts = {} }
    for r, road in ipairs(ways.roads) do if #ways.roads > 1 then fork.fronts[r] = road.fronts[shared + 1] end end
    ways.fork = #ways.roads > 1 and fork or nil
    for _, road in ipairs(ways.roads) do
        local last = #road.fronts
        for i, id in ipairs(road.fronts) do
            ways.to[true][id] = i == last and { city = road.Alliance, side = "Alliance" }
                or ways.fork and i == shared and fork or ways.at[road.fronts[i + 1]]
            ways.to[false][id] = i == 1 and { city = road.Horde, side = "Horde" } or ways.at[road.fronts[i - 1]]
        end
        ways.gate[road.Alliance], ways.gate[road.Horde] = road.fronts[last], road.fronts[1]
        -- (A city that holds sends the war back one front, or to the fork of its road.)
        ways.held[road.Alliance] = ways.fork or ways.at[road.fronts[last - 1]]
        ways.held[road.Horde] = ways.at[road.fronts[2]]
    end
end
WAYS.EK_JOINED.held[1453] = WAYS.EK_JOINED.at.redridge -- (as in 3.0.0)
C.WAYS = WAYS
-- The roads of a continent in a week (by default the current one).
local function Ways(c, number)
    if c ~= "EK" then return WAYS[c] end
    if not number then number = select(2, C:Week()) end
    return number == JOINED and WAYS.EK_JOINED or WAYS.EK
end
-- Outcome codes: the front's place in this list, twice, plus one for a Horde win. Only ever add at the end.
local CODES = { "tirisfal", "hillsbrad", "arathi", "loch_modan", "dun_morogh", "riverglades",
    "redridge", "elwynn", "durotar", "tanaris", "ashenvale", "darkshore", "stonetalon", "barrens" }
local CODE_OF = {}
for i, id in ipairs(CODES) do CODE_OF[id] = i - 1 end
-- The fall of a besieged city is a step of its own (Fall): a code each, after the fronts'. A city that
-- holds out its hour needs none: the clock says it to everybody, and the next win carries it in its story.
local CITIES, FALL = { 1458, 1455, 1453, 1454, 1457 }, 28
local CITY_CODE = {}
for i, city in ipairs(CITIES) do CITY_CODE[city] = FALL + i - 1 end
C.CONTINENTS = { "EK", "K" }
C.BY_LETTER = { E = "EK", K = "K" } -- a continent in a message: its first letter

local floor = math.floor
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function B36(value, size)
    local out = ""
    for _ = 1, size do
        local d = value % 36
        out = DIGITS:sub(d + 1, d + 1) .. out
        value = (value - d) / 36
    end
    return out
end
C.B36 = B36

-- ---------------------------------------------------------------- the week and the roads

-- Start and number of the week, or nil while it is only a guess: then nothing is read or written.
function C:Week()
    local start = Overlord.GetCurrentCampaignStartTs and Overlord:GetCurrentCampaignStartTs() or 0
    if start <= 0 or (Overlord.IsCampaignWeekGuessed and Overlord:IsCampaignWeekGuessed()) then return nil end
    return start, floor((start - WEEK_ZERO) / WEEK + 0.5)
end

-- The roads of a continent: { { fronts = { ... }, Horde = city, Alliance = city }, ... }. Read only.
function C:Roads(c)
    local ways = Ways(c)
    return ways and ways.roads
end

-- The continent of a front; nil: on no road, closed all the time.
function C:ContinentOf(frontId)
    for _, c in ipairs(self.CONTINENTS) do if Ways(c).at[frontId] then return c end end
    return nil
end
-- The front at the gates of a city.
function C:GateOf(city)
    for _, c in ipairs(self.CONTINENTS) do if Ways(c).gate[city] then return Ways(c).gate[city] end end
    return nil
end

-- ---------------------------------------------------------------- the register: { k, n, o, ts, path, check }

-- Strict total order. k first: a branch won with nobody of the other side in reach never erases a
-- contested one. Never compare n alone: it can go down.
function C:Better(a, b)
    if not b then return a ~= nil end
    if not a then return false end
    if a.k ~= b.k then return a.k > b.k end
    if a.n ~= b.n then return a.n > b.n end
    if a.ts ~= b.ts then return a.ts < b.ts end
    if a.o ~= b.o then return a.o < b.o end
    return (a.path or "") > (b.path or "")
end
local function SameStep(a, b) return a and b and a.k == b.k and a.n == b.n and a.ts == b.ts and a.o == b.o end

-- path: the week's story in bits, 5 to a character: for each step who won (1: the Horde), and at a fork
-- one more, which of the two fronts (1: the second). With the roads it gives every front of the week.
-- After the last front of a road comes the end of its siege: the attacker, the leader was slain and the
-- war starts again from the middle; the other, the city held.
-- check: one character of it in the short token (0: its author did not know it), so that the next
-- step heard by its token is added to our story only when that story is the same.
local function CheckOf(path)
    local h = 7
    for i = 1, #path do h = (h * 31 + path:byte(i)) % 1000003 end
    return h % 35 + 1
end
local function PathWith(path, size, bit) -- size bits already in path
    local value = bit and 2 ^ (4 - size % 5) or 0
    if size % 5 == 0 then return path .. DIGITS:sub(value + 1, value + 1) end
    local last = tonumber(path:sub(-1), 36) + value
    return path:sub(1, -2) .. DIGITS:sub(last + 1, last + 1)
end
local function BitOf(path, i) -- from 0; nil: malformed or too short
    local value = tonumber(path:sub(floor(i / 5) + 1, floor(i / 5) + 1), 36)
    if not value or value > 31 then return nil end
    return floor(value / 2 ^ (4 - i % 5)) % 2 == 1
end
-- What a code says: the front won, by the Horde or not; or nil, the same, and the city that fell.
-- nil alone: no such code on this continent.
local function Outcome(ways, o)
    if o >= FALL then
        local city = CITIES[o - FALL + 1]
        local gate = city and ways.gate[city]
        if not gate then return nil end
        return nil, ways.to[true][gate].city == city, city
    end
    local front = CODES[floor(o / 2) + 1]
    if not front or not ways.at[front] then return nil end
    return front, o % 2 == 1
end
-- Walks the story: each(step, frontId, horde, city, bits) when given, bits: those read before this step;
-- frontId nil: the siege of that city ended, horde the attacker's side or not. Returns the last code (nil:
-- malformed, or it ends on a city that held: no step says that alone), where the war is, the bits read.
local function Walk(ways, path, n, each)
    local place, code, bits = ways.at[ways.start], nil, 0
    for step = 1, n do
        local horde, before = BitOf(path, bits), bits
        if horde == nil then return nil end
        bits = bits + 1
        if place.fronts then
            local front = place.fronts[1]
            if place.fronts[2] then
                local second = BitOf(path, bits)
                if second == nil then return nil end
                front, bits = place.fronts[second and 2 or 1], bits + 1
            end
            code = CODE_OF[front] * 2 + (horde and 1 or 0)
            if each then each(step, front, horde, nil, before) end
            place = ways.to[horde][front]
        else
            local fell = horde == (place.side == "Alliance")
            code = fell and CITY_CODE[place.city] or nil
            if each then each(step, nil, horde, place.city, before) end
            place = fell and ways.at[ways.start] or ways.held[place.city]
        end
    end
    if #path ~= math.ceil(bits / 5) then return nil end
    return code, place, bits
end

-- The only tests on a register: its own fields, the week, the line. Never what we hold.
function C:Valid(c, r)
    local start, ways = self:Week(), Ways(c)
    if not start or not ways or type(r) ~= "table" then return false end
    local k, n, o, ts = tonumber(r.k), tonumber(r.n), tonumber(r.o), tonumber(r.ts)
    if not k or not n or not o or not ts or k % 1 + n % 1 + o % 1 + ts % 1 ~= 0 then return false end
    local front, horde, city = Outcome(ways, o)
    if horde == nil then return false end
    -- (The war moves one front at a time: so many steps at least before that one.)
    local far = math.abs(ways.order[front or ways.gate[city]] - ways.order[ways.start]) + (city and 1 or 0)
    -- (Every step takes its hour but a fall, and there is one in four steps at most.)
    return n > far and n <= MAX_N and k >= 0 and k <= n
        and ts >= start + (n - floor(n / 4)) * self.STEP_SEC and ts < start + WEEK
end

-- A token as text: 9 characters (k, n, o in four; ts in four; check), then the path when it is known
-- and asked for. Nothing won yet this week: nine zeros.
function C:Encode(r, full)
    if not r then return "000000000" end
    return B36((r.k * (MAX_N + 1) + r.n) * 36 + r.o, 4) .. B36(r.ts % M4, 4)
        .. B36(r.path and CheckOf(r.path) or r.check or 0, 1) .. (full and r.path or "")
end
-- The register a text says, or nil: none, malformed, of another week, or dated ahead (then it comes
-- again later: never rewritten).
function C:Decode(c, text)
    local start, ways = self:Week(), Ways(c)
    if not start or not ways or type(text) ~= "string" or text:find("[^0-9a-z]") then return nil end
    local head, t, check, path = text:match("^(%w%w%w%w)(%w%w%w%w)(%w)(%w*)$")
    head = head and tonumber(head, 36)
    if not head or head == 0 then return nil end
    local now = Overlord.ServerNow()
    local top = now + 300
    local r = { o = head % 36, check = tonumber(check, 36) }
    head = floor(head / 36)
    r.n, r.k = head % (MAX_N + 1), floor(head / (MAX_N + 1))
    r.ts = top - (top - tonumber(t, 36)) % M4
    if r.ts > now + self.AHEAD_SEC or not self:Valid(c, r) then return nil end
    if path ~= "" and CheckOf(path) == r.check and Walk(ways, path, r.n) == r.o then r.path = path end
    return r
end

-- ---------------------------------------------------------------- what is open

-- A siege lasts an hour, until the leader of the city is slain, or until the weekly reset.
function C:SiegeEnd(ts)
    local start = self:Week()
    return start and math.min(ts + self.SIEGE_SEC, start + WEEK) or ts + self.SIEGE_SEC
end

-- Pure: the state a register gives at a time. front (other: the second one open, at a fork) + openedAt
-- (held: a city held out just before), or city (its side) + from + to.
local function Opened(place, at, n, held)
    return { front = place.fronts[1], other = place.fronts[2], openedAt = at, n = n, held = held }
end
function C:StateOf(c, r, now)
    local start, ways = self:Week(), Ways(c)
    if not start or not ways then return nil end
    local middle = ways.at[ways.start]
    if not r then return Opened(middle, start, 0) end
    local front, horde = Outcome(ways, r.o)
    if not front then return Opened(middle, r.ts, r.n) end
    local place = ways.to[horde][front]
    if place.fronts then return Opened(place, r.ts, r.n) end
    local to = self:SiegeEnd(r.ts)
    if now < to then return { city = place.city, side = place.side, from = r.ts, to = to, n = r.n } end
    return Opened(ways.held[place.city], to, r.n + 1, true)
end
-- Is that front one of the open ones of this state?
function C.IsOpen(state, frontId)
    return state ~= nil and frontId ~= nil and (state.front == frontId or state.other == frontId)
end

-- The story of r up to the step o heard after it; nil: ours is not known, or steps are missing between
-- the two (a city that held out is none: see StateOf), or that front was not open there.
local function PathTo(ways, r, n, o)
    if r and not r.path then return nil end
    local at, path = r and r.n or 0, r and r.path or ""
    local _, place, bits = Walk(ways, path, at)
    if not place then return nil end
    if n == at + 2 and place.city then
        path, bits, at = PathWith(path, bits, place.side == "Horde"), bits + 1, at + 1
        place = ways.held[place.city]
    end
    if n ~= at + 1 then return nil end
    local front, horde, city = Outcome(ways, o)
    if city then return place.city == city and PathWith(path, bits, horde) or nil end
    if not place.fronts or not C.IsOpen({ front = place.fronts[1], other = place.fronts[2] }, front) then return nil end
    path = PathWith(path, bits, horde)
    return place.fronts[2] and PathWith(path, bits + 1, front == place.fronts[2]) or path
end
local function StepAfter(ways, r, n, o, ts, contested)
    return { k = (r and r.k or 0) + (contested and 1 or 0), n = n, o = o, ts = ts, path = PathTo(ways, r, n, o) }
end

-- The winner's step: only the client that took the enemy capital of the open front makes one.
function C:StepFrom(c, r, frontId, faction, ts, contested)
    local state = self:StateOf(c, r, ts)
    if not self.IsOpen(state, frontId) or ts < state.openedAt + self.ASSAULT_SEC then return nil end
    return StepAfter(Ways(c), r, state.n + 1, CODE_OF[frontId] * 2 + (faction == "Horde" and 1 or 0), ts, contested)
end
-- The raid's: only a client that saw the leader of the besieged city die makes one.
function C:FallFrom(c, r, ts, contested)
    local state = self:StateOf(c, r, ts)
    if not state or not state.city or ts < state.from then return nil end
    return StepAfter(Ways(c), r, state.n + 1, CITY_CODE[state.city], ts, contested)
end

-- What we keep after hearing r: r, ours, or one of them with the story the other one lacks.
function C:Merge(c, ours, r)
    if not self:Better(r, ours) then return ours end
    -- The step right after ours, heard by its short token: our story goes on by itself.
    if not r.path then
        local path = PathTo(Ways(c), ours, r.n, r.o)
        if path and (r.check == 0 or r.check == CheckOf(path)) and Walk(Ways(c), path, r.n) == r.o then r.path = path end
    end
    return r
end
C._Walk, C._CODES = Walk, CODES
-- The front a register says won, and by whom; nil: a city fell.
function C:Won(c, r)
    local front, horde = Outcome(Ways(c), r.o)
    return front, front and (horde and "Horde" or "Alliance")
end

-- ---------------------------------------------------------------- our register (saved: OverlordDB.campaignLine)
-- campaignLine[pool] = { rules, week, EK = register, K = register, said = {}, dates = { EK = {}, K = {} } }
-- The saved register is the live one. A register is never changed once kept: a new one replaces it,
-- so "the same table" means "nothing changed" for all that is computed from it (live, below).

local ZEROS = "000000000"
local NOTHING = {}
local live = { EK = {}, K = {} }
local enemyHeardAt

-- A row 3.0.0 saved in the week of the update becomes one of ours, once: the same steps at the same hours,
-- so the same front open since the same second, the same bar and the same diary. On that week's road the
-- story only lacks, at the fork, which of the two fronts was won: there was one, the second. k goes back to
-- 0: the line of those who updated later never undoes what was fought for since under the new rules.
local function Adopt(row)
    for _, c in ipairs(C.CONTINENTS) do
        local r, ways = row[c], Ways(c, JOINED)
        local n, o, ts = type(r) == "table" and tonumber(r.n), type(r) == "table" and tonumber(r.o), type(r) == "table" and tonumber(r.ts)
        row[c] = nil
        if n and o and ts then
            -- (34, 35: the city of that side of the line fell.)
            if o == 34 or o == 35 then
                local road = ways.roads[#ways.roads]
                o = CITY_CODE[o == 35 and road.Alliance or road.Horde]
            end
            local path, bits, place = "", 0, ways.at[ways.start]
            for step = 1, type(r.path) == "string" and n or 0 do
                local horde = BitOf(r.path, step - 1)
                if horde == nil then break end
                path, bits = PathWith(path, bits, horde), bits + 1
                if place.fronts then
                    if place.fronts[2] then path, bits = PathWith(path, bits, true), bits + 1 end
                    place = ways.to[horde][place.fronts[2] or place.fronts[1]]
                else
                    place = horde == (place.side == "Alliance") and ways.at[ways.start] or ways.held[place.city]
                end
            end
            local new = { k = 0, n = n, o = o, ts = ts }
            if Walk(ways, path, n) == o then new.path = path end
            local said = type(row.said) == "table" and row.said[c]
            if type(said) == "string" then
                row.said[c] = said:sub(1, 8) == C:Encode(r):sub(1, 8) and C:Encode(new):sub(1, 8) .. said:sub(9) or nil
            end
            row[c] = new
        end
    end
    row.rules = C.RULES
end
local function WeekOf(row) return floor(((tonumber(row.week) or 0) - WEEK_ZERO) / WEEK + 0.5) end

-- The row of this ruleset and this week, and the week's start. nil while either is not sure: nothing
-- is then read, written, taken or wiped. Nothing saved yet (or another week's, other rules'): an
-- empty row, made for good only when a register is kept (create).
local function Row(create)
    local db = OverlordDB
    if not db or Overlord.RulesetHold or Overlord.RulesetMismatch then return nil end
    local start, number = C:Week()
    if not start then return nil end
    local pool = Overlord.GetCurrentLeaderboardSavedVarsPool and Overlord:GetCurrentLeaderboardSavedVarsPool() or ""
    local lines = db.campaignLine
    local row = type(lines) == "table" and lines[pool]
    if type(row) == "table" and row.rules == 1 and number == JOINED and WeekOf(row) == number then Adopt(row) end
    if type(row) ~= "table" or row.rules ~= C.RULES or WeekOf(row) ~= number then
        if not create then return NOTHING, start, number end
        if type(lines) ~= "table" then lines = {}; db.campaignLine = lines end
        row = { rules = C.RULES, week = start }
        lines[pool] = row
    end
    if create then
        if type(row.said) ~= "table" then row.said = {} end
        if type(row.dates) ~= "table" then row.dates = {} end
    end
    return row, start, number
end

-- The register of a row, checked like a received one the first time it is read.
local function Read(row, c, start)
    local r, v = row[c], live[c]
    if not r or not v then return nil end
    if v.read == r and v.readWeek == start then return r end
    if not C:Valid(c, r) or r.ts > Overlord.ServerNow() + C.AHEAD_SEC then return nil end
    if r.path ~= nil and (type(r.path) ~= "string" or Walk(Ways(c), r.path, r.n) ~= r.o) then r.path = nil end
    v.read, v.readWeek = r, start
    return r
end

-- Our register, or nil (none yet this week, or not known: State tells them apart).
function C:Get(c)
    local row, start = Row()
    return row and Read(row, c, start)
end

-- { front, other (at a fork), openedAt, n } or, during a siege, { city, side, from, to, n }; nil: not known. Read only:
-- the same table until the register, the week or the clock changes it.
function C:State(c)
    local v = live[c]
    local row, start = Row()
    if not row or not v then return nil end
    local r, now = Read(row, c, start), Overlord.ServerNow()
    if v.state and v.stateOf == (r or false) and v.stateWeek == start and now >= v.stateFrom and now < v.stateTo then
        return v.state
    end
    local state = self:StateOf(c, r, now)
    v.state, v.stateOf, v.stateWeek = state, r or false, start
    -- (A siege ends by the clock alone: the only change a register goes through.)
    v.stateFrom = r and state.front and state.openedAt ~= r.ts and state.openedAt or 0
    v.stateTo = state.to or math.huge
    v.key = (state.front or state.city) .. (state.other and "+" .. state.other or "") .. "@" .. (state.openedAt or state.from)
    return state
end

-- "front@openedAt" ("front+other@..." at a fork) or "city@from" (the city's map); nil: not known. Another
-- key = the line moved.
function C:Key(c)
    return self:State(c) and live[c].key
end

-- The second at which the clock alone changes something (an assault becomes possible, a siege ends,
-- the week ends): before it, and with no new register, every key stays. 0: not known.
function C:NextEdge()
    local row, start = Row()
    if not row then return 0 end
    local now, edge = Overlord.ServerNow(), start + WEEK
    for _, c in ipairs(self.CONTINENTS) do
        local state = self:State(c)
        local at = state.to or state.openedAt + self.ASSAULT_SEC
        if at > now and at < edge then edge = at end
    end
    return edge
end

-- ---------------------------------------------------------------- texts for the network

local function Texts(c)
    local r = C:Get(c)
    if not r then return ZEROS, ZEROS end
    local v = live[c]
    if v.textOf ~= r then v.textOf, v.short, v.full = r, C:Encode(r), C:Encode(r, true) end
    return v.short, v.full
end

-- The 9 characters of the continent of a front (zeros: nothing won, not known, front on no line).
function C:Token(frontId)
    local c = frontId and self:ContinentOf(frontId)
    return c and (Texts(c)) or ZEROS
end

-- The 18 characters of both continents, EK then K.
local pairOf = {}
function C:Pair()
    local e, k = Texts("EK"), (Texts("K"))
    if pairOf.e ~= e or pairOf.k ~= k then pairOf.e, pairOf.k, pairOf.text = e, k, e .. k end
    return pairOf.text
end

-- The full form of one continent: 9 characters, then the story when we have it.
function C:Full(c)
    return (select(2, Texts(c)))
end
-- The same in a map request, the one message that carries no mark of the layout: the number of the rules
-- first. Two clients of other rules read nothing of each other (the same letters name other places).
function C:Asked(c) return self.RULES .. "=" .. self:Full(c) end
function C.ReadAsked(text)
    local rules, full = tostring(text):match("^(%d+)=(%w+)$")
    return tonumber(rules) == C.RULES and full or nil
end

-- ---------------------------------------------------------------- hearing and winning

function C:NoteEnemyHeard() enemyHeardAt = GetTime() end
local function Contested() return enemyHeardAt ~= nil and GetTime() - enemyHeardAt < C.CONTESTED_SEC end

-- How many first steps two stories have in common (0 when one is not known).
local function Common(c, a, b)
    if not a.path or not b.path then return 0 end
    local most, first = math.min(a.n, b.n), {}
    Walk(Ways(c), a.path, a.n, function(step, front, horde) first[step] = (front or "") .. (horde and "H" or "A") end)
    local same = 0
    Walk(Ways(c), b.path, b.n, function(step, front, horde)
        if same == step - 1 and step <= most and first[step] == (front or "") .. (horde and "H" or "A") then same = step end
    end)
    return same
end

-- What was already announced of a register is known by its first 8 characters (k, n, o, ts).
local function SaidKey(r) return C:Encode(r):sub(1, 8) end

local function Keep(c, r)
    local row, start = Row(true)
    local old, v, said = Read(row, c, start), live[c], row.said
    if type(row.dates[c]) ~= "table" then row.dates[c] = {} end
    local dates = row.dates[c]
    if old and not SameStep(old, r) then
        -- The dates of the steps the two stories do not share are not this story's.
        for step = Common(c, old, r) + 1, old.n do dates[step] = nil end
        if old.n == r.n and old.o == r.o then
            -- The same win told by another capturer: what was announced stays announced.
            local was, now = SaidKey(old), SaidKey(r)
            if said[c] and said[c]:sub(1, 8) == was then said[c] = now .. said[c]:sub(9) end
        else
            v.fixed = r.n <= old.n and r or nil
        end
    end
    dates[r.n] = r.ts
    row[c] = r
    v.read, v.readWeek = r, start
end

-- THE ONLY WAY IN for what the network says of a continent (short or full form). enemy: its
-- author is of the other faction, or has one of them in reach.
-- "ahead": his step was better, it is ours now and the turn is made. "same": the step we hold.
-- "behind": he lacks ours. nil: unreadable, or not known here, or in an instance.
function C:Hear(c, text, enemy)
    if Overlord.InstanceSuspended or not live[c] then return nil end
    local row, start = Row()
    if not row then return nil end
    local ours, r = Read(row, c, start), self:Decode(c, text)
    if not r and text ~= ZEROS then return nil end
    if enemy then self:NoteEnemyHeard() end
    if not r then return ours and "behind" or "same" end
    local kept = self:Merge(c, ours, r)
    if SameStep(r, ours) then
        -- (Only its story was missing: the bar, nothing on the map.)
        if kept ~= ours then
            Keep(c, kept)
            if Overlord.UI and Overlord.UI.RefreshDomination then Overlord.UI:RefreshDomination() end
        end
        return "same"
    end
    if kept == ours then return "behind" end
    Keep(c, kept)
    -- The same map text may be read otherwise now.
    if Overlord.Sync then Overlord.Sync._lastAcceptedZaPayload = nil end
    if Overlord.Relay and Overlord.Relay.MapChanged then Overlord.Relay:MapChanged() end
    if Overlord.CheckCampaignTurn then Overlord:CheckCampaignTurn() end
    return "ahead"
end

-- Both continents: "ahead" if one was taken, else "behind" if he lacks one, else "same".
function C:HearPair(e, k, enemy)
    local a, b = self:Hear("EK", e, enemy), self:Hear("K", k, enemy)
    if a == "ahead" or b == "ahead" then return "ahead" end
    return (a == "behind" or b == "behind") and "behind" or "same"
end

-- For an answer: what we hold of a continent is better than what this text says, its story included.
function C:HasNewsFor(c, text)
    local ours = self:Get(c)
    return ours ~= nil and self:Better(ours, self:Decode(c, text))
end

-- Our own capture of the enemy capital at ts: the next step, kept. No turn here: the caller first
-- sends the capture, which carries the new token. nil: week or ruleset not sure, front not open,
-- too early.
function C:Win(frontId, faction, ts)
    local c = frontId and self:ContinentOf(frontId)
    if not c or not Row() then return nil end
    local step = self:StepFrom(c, self:Get(c), frontId, faction, ts, Contested())
    if not step or not self:Valid(c, step) then return nil end
    Keep(c, step)
    return step
end
-- The leader of the city our register besieges died before us at ts: the same, for CityBosses.
function C:Fall(c, ts)
    if not Row() then return nil end
    local step = self:FallFrom(c, self:Get(c), ts, Contested())
    if not step or not self:Valid(c, step) then return nil end
    Keep(c, step)
    return step
end

-- ---------------------------------------------------------------- reading the line

-- From when the enemy capital of an open front can be assaulted; nil: front not open.
function C:AssaultFrom(frontId)
    local c = frontId and self:ContinentOf(frontId)
    local state = c and self:State(c)
    return self.IsOpen(state, frontId) and state.openedAt + self.ASSAULT_SEC or nil
end

-- The same hour, to be shown; nil when the weekly reset comes first.
function C:AssaultHour(frontId)
    local from, start = self:AssaultFrom(frontId), self:Week()
    return from and start and from < start + WEEK and from or nil
end

-- The capital whose fall opens the siege of a city: the last front of a road, on the side it would go.
function C:IsLastGate(frontId, zoneId)
    local c = frontId and self:ContinentOf(frontId)
    if not c or not self.IsOpen(self:State(c), frontId) then return false end
    local to, front = Ways(c).to, Overlord.Fronts:GetFront(frontId)
    return to[true][frontId].city ~= nil and front.allianceCapitalId == zoneId
        or to[false][frontId].city ~= nil and front.hordeCapitalId == zoneId
end

-- During a siege: the front where the war goes if the leader is slain, and if the city holds out (nil:
-- the weekly reset comes first), with the second one at a fork.
function C:AfterSiege(c)
    local state, start = self:State(c), self:Week()
    if not state or not state.city then return nil end
    local ways = Ways(c)
    local held = state.to < start + WEEK and ways.held[state.city].fronts or {}
    return ways.start, held[1], held[2]
end
-- Who has pushed the line past its middle, or the one who besieges a city; nil: neither, or not known.
function C:Ahead(c)
    local state = self:State(c)
    if not state then return nil end
    if state.side then return state.side == "Alliance" and "Horde" or "Alliance" end
    local order = Ways(c).order
    local far = order[state.front] - order[Ways(c).start]
    return far > 0 and "Horde" or far < 0 and "Alliance" or nil
end
-- Where a win of that side on that front would take the war: a front (and a second one), or nil, nil and a city.
function C:Leads(frontId, faction)
    local c = self:ContinentOf(frontId)
    local place = c and Ways(c).to[faction == "Horde"][frontId]
    if not place then return nil end
    if place.city then return nil, nil, place.city end
    return place.fronts[1], place.fronts[2]
end

-- What opens a closed front: the side that must win, on which front (or on either, behind a fork). nil:
-- open, on no road, or a city is besieged.
function C:OpensAfter(frontId)
    local holder, c = self:Holder(frontId), self:ContinentOf(frontId)
    local state = holder and self:State(c)
    if not state or not state.front then return nil end
    if holder == "Alliance" then return "Horde", Ways(c).before[frontId] end
    local first, second = nil, nil
    for _, id in ipairs(Ways(c).to[true][frontId].fronts) do
        if self.IsOpen(state, id) or self:Holder(id) == "Horde" then
            if first then second = id else first = id end
        end
    end
    return "Alliance", first, second
end

-- At the weekly reset, before the lines of the past week are deleted: fronts won by each side and sieges
-- of each city, as this client last saw them. Shown only, never sent. OverlordDB.campaignLast[pool].
function C:KeepLastWeek()
    local start, number = self:Week()
    local lines, last = OverlordDB.campaignLine, {}
    for pool, row in pairs(start and type(lines) == "table" and lines or {}) do
        local past = type(row) == "table" and WeekOf(row) == number - 1
        if past and row.rules == 1 and number - 1 == JOINED then Adopt(row) end
        if past and row.rules == self.RULES then
            local out = { week = start, Alliance = 0, Horde = 0, sieges = {} }
            for _, c in ipairs(self.CONTINENTS) do
                local r, ways = row[c], Ways(c, number - 1)
                if type(r) == "table" and type(r.path) == "string" and tonumber(r.n) then
                    Walk(ways, r.path, r.n, function(_, frontId, horde)
                        if not frontId then return end
                        local side = horde and "Horde" or "Alliance"
                        out[side] = out[side] + 1
                        local city = ways.to[horde][frontId].city
                        if city then out.sieges[city] = (out.sieges[city] or 0) + 1 end
                    end)
                end
            end
            if out.Alliance + out.Horde > 0 then last[pool] = out end
        end
    end
    if next(last) or type(OverlordDB.campaignLast) ~= "table" then OverlordDB.campaignLast = last end
end
function C:LastWeek()
    local start, pool = self:Week(), Overlord.GetCurrentLeaderboardSavedVarsPool and Overlord:GetCurrentLeaderboardSavedVarsPool() or ""
    local last = type(OverlordDB.campaignLast) == "table" and OverlordDB.campaignLast[pool]
    return start and type(last) == "table" and math.abs((tonumber(last.week) or 0) - start) < WEEK / 2 and last or nil
end

-- Who holds a closed front; nil: open, on no road, or not known. During a siege: the attacker. The road
-- where the war did not go is still the Alliance's.
function C:Holder(frontId)
    local c = frontId and self:ContinentOf(frontId)
    local state = c and self:State(c)
    if not state or self.IsOpen(state, frontId) then return nil end
    local ways = Ways(c)
    local where = state.front or ways.gate[state.city]
    local road = ways.road[frontId]
    if road and road ~= ways.road[where] and not (state.other and road == ways.road[state.other]) then return "Alliance" end
    if state.side then return state.side == "Alliance" and "Horde" or "Alliance" end
    return ways.order[frontId] < ways.order[where] and "Horde" or "Alliance"
end

-- The besieged city of a continent: its map, its side, from, to; nil: none.
function C:Siege(c)
    local state = self:State(c)
    if not state or not state.city then return nil end
    return state.city, state.side, state.from, state.to
end

-- What a register tells: the front won, or the one at the gates of the city that fell, its winner,
-- and that city's map.
function C:Told(c, r)
    local front, horde, city = Outcome(Ways(c), r.o)
    return front or Ways(c).gate[city], horde and "Horde" or "Alliance", city
end

-- The siege our register opened or ended, also once it is over: the city's map, from, to; nil: none.
function C:SiegeOf(c)
    local r, row = self:Get(c), Row()
    if not r then return nil end
    local _, _, city = self:Told(c, r)
    if city then
        -- (When it began: what we hold of the step before, or the most it can have lasted.)
        local dates = type(row.dates) == "table" and row.dates[c]
        local from = type(dates) == "table" and tonumber(dates[r.n - 1])
        if not from or from > r.ts or r.ts - from > self.SIEGE_SEC then from = r.ts - self.SIEGE_SEC + 1 end
        return city, from, from + self.SIEGE_SEC
    end
    local state = self:StateOf(c, r, r.ts)
    if not state or not state.city then return nil end
    return state.city, r.ts, self:SiegeEnd(r.ts)
end

-- The city that fell last on a continent, until the next front is won there, and when; nil: none.
function C:FallenCity(c)
    local r = self:Get(c)
    if not r then return nil end
    local _, _, city = self:Told(c, r)
    return city, city and r.ts
end

-- The wins of the week, from the stories. A continent whose story is not known keeps the last one,
-- ten minutes.
local wins = { list = {}, Alliance = 0, Horde = 0 }
local function Wins()
    local row, start = Row()
    if not row then return wins end
    local changed = false
    for _, c in ipairs(C.CONTINENTS) do
        local r, v = Read(row, c, start), live[c]
        if v.winsRow ~= row then v.winsRow, v.winsOf, v.wins, changed = row, nil, {}, true end
        if r and r.path and v.winsOf ~= r then
            local list, dates, n = {}, type(row.dates) == "table" and row.dates[c], r.n
            Walk(Ways(c), r.path, n, function(step, frontId, horde, city)
                local at = step == n and r.ts or type(dates) == "table" and tonumber(dates[step]) or nil
                local last = list[#list]
                if city then
                    last.fell, last.fellAt = (last.faction == "Horde") == horde, at
                else
                    list[#list + 1] = { frontId = frontId, faction = horde and "Horde" or "Alliance", step = step, victoryTs = at }
                end
            end)
            for i = 1, floor(#list / 2) do list[i], list[#list + 1 - i] = list[#list + 1 - i], list[i] end
            v.winsOf, v.wins, changed = r, list, true
        elseif r and not r.path and v.winsOf ~= r then
            -- A story nobody gave us for ten minutes is lost for everybody: the same empty one for all.
            if v.lackOf ~= r then v.lackOf, v.lackAt = r, GetTime() end
            if GetTime() - v.lackAt > 600 then v.winsOf, v.wins, changed = r, {}, true end
        end
    end
    if not changed then return wins end
    -- Both lists are newest first. A step of unknown date goes just after the one that follows it.
    local list, count = {}, { Alliance = 0, Horde = 0 }
    local a, b = live.EK.wins, live.K.wins
    local i, j, atA, atB = 1, 1, math.huge, math.huge
    while a[i] or b[j] do
        local ta = a[i] and math.min(a[i].victoryTs or atA - 1, atA)
        local tb = b[j] and math.min(b[j].victoryTs or atB - 1, atB)
        local win
        if not tb or (ta and ta >= tb) then win, i, atA = a[i], i + 1, ta else win, j, atB = b[j], j + 1, tb end
        list[#list + 1] = win
        count[win.faction] = count[win.faction] + 1
    end
    wins = { list = list, Alliance = count.Alliance, Horde = count.Horde }
    return wins
end

-- Fronts won this week: Alliance, Horde.
function C:Counts()
    local w = Wins()
    return w.Alliance, w.Horde
end

-- Every win, newest first: { frontId, faction, step (its number on its line), victoryTs or nil (not known
-- here), fell (the win opened a siege: true the city fell, false it held, nil not known yet), fellAt }.
-- Read only.
function C:Victories()
    return Wins().list
end
function Overlord:GetDominationVictoryCounts() return C:Counts() end
function Overlord:GetDominationVictoryList() return C:Victories() end

-- ---------------------------------------------------------------- what is still to be said

-- One announcement per register, across /reload and characters. To be called until it gives nil,
-- at the end of every turn: kind, its age in seconds, the front won, the winner, and the city's map
-- when it was the last front of the line.
--   "won": a new step. "fixed": a step not higher than ours took its place (the line was corrected).
--   "fallen": the leader of that city was slain. "over": that city held out its siege.
function C:TakeNews(c)
    local r = self:Get(c)
    if not r then return nil end
    local said, key, v = Row(true).said, SaidKey(r), live[c]
    local frontId, winner, fallen = self:Told(c, r)
    local now, city = Overlord.ServerNow(), fallen or self:StateOf(c, r, r.ts).city
    if not said[c] or said[c]:sub(1, 8) ~= key then
        said[c] = key
        local kind = fallen and "fallen" or v.fixed == r and "fixed" or "won"
        v.fixed = nil
        -- (The same fall on a corrected line: said once.)
        local before = fallen and tonumber(said[c .. "fell"])
        if fallen then said[c .. "fell"] = r.ts end
        if before and math.abs(r.ts - before) < self.SIEGE_SEC then return nil end
        return kind, now - r.ts, frontId, winner, city
    end
    if city and not fallen and said[c] == key and now >= r.ts + self.SIEGE_SEC then
        said[c] = key .. "+"
        return "over", now - r.ts - self.SIEGE_SEC, frontId, winner, city
    end
    return nil
end

-- ---------------------------------------------------------------- these rules in the map layout

-- Everything two clients must share to read a register the same way.
function C:LayoutText()
    local out = { self.RULES, self.SIEGE_SEC, self.ASSAULT_SEC, self.STEP_SEC, FALL, table.concat(CODES, ","), table.concat(CITIES, ",") }
    for _, c in ipairs({ "EK", "K", "EK_JOINED" }) do
        out[#out + 1] = WAYS[c].start
        for _, road in ipairs(WAYS[c].roads) do out[#out + 1] = table.concat(road.fronts, ",") .. ":" .. road.Horde .. ":" .. road.Alliance end
    end
    return table.concat(out, "|")
end

-- Its hash goes into the layoutRev of every front (Fronts DAY_TOKEN), so into the mark of live
-- captures, the map layout of a presence and the saved points: one change here cuts all three.
-- (What 3.0.0 saved of a front whose points did not move is kept: same points, same hours.)
function C:KeepsPointsOf(front, savedRev)
    local _, number = self:Week()
    number = number or floor((Overlord.ServerNow() - WEEK_ZERO) / WEEK)
    return number == JOINED and tonumber(savedRev) == 97713000 + front.layoutRev % 1000
end
do
    local hash = 5381
    local text = C:LayoutText()
    for i = 1, #text do hash = (hash * 33 + text:byte(i)) % 999983 end
    for _, front in pairs(Overlord.Fronts and Overlord.Fronts.Registry or {}) do
        front.layoutRev = (tonumber(front.layoutRev) or 0) % 1000 + 1000 * hash
    end
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["Campaign.lua"] = function() return { live = live, wins = wins } end
