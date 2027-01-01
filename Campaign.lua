-- Campaign.lua - the moving front: one line of war fronts per continent, one front open on each.
-- All that is shared is one small register per continent: the last step of the line. Registers
-- merge by a strict order (Better), so any delivery order gives one state; everything else (the
-- front open, since when, the besieged city, the weekly bar) is computed from the register, the
-- server clock and the week. Nothing heard is ever refused because of what this client believes.
Overlord = Overlord or {}
local C = Overlord.Campaign or {}
Overlord.Campaign = C

-- Part of the front marks and of the map layout (Fronts.lua): raise it with ANY change below.
C.RULES = 1
C.SIEGE_SEC, C.ASSAULT_SEC, C.STEP_SEC, C.AHEAD_SEC = 3600, 3600, 3600, 60
C.CONTESTED_SEC = 1800
C.IRONFORGE_WEEK = 1 -- parity of the weeks of the Ironforge road (the release week, 2027-01-05, is number 365)

local M4 = 1679616 -- 36^4 seconds, 19.4 days
local MAX_N = 215 -- steps in a week: the most that four digits hold with k and o (a win an hour is 168)
local WEEK, WEEK_ZERO = 604800, 1578384000
-- From the Horde's city to the Alliance's. A Horde win moves the line right, an Alliance win left.
-- start: the place of the front open at the weekly reset, and again when the leader of a city is slain.
local IRONFORGE = { fronts = { "tirisfal", "hillsbrad", "arathi", "loch_modan", "dun_morogh" }, start = 3, Horde = 1458, Alliance = 1455 }
local STORMWIND = { fronts = { "hillsbrad", "arathi", "riverglades", "redridge", "elwynn" }, start = 3, Horde = 1458, Alliance = 1453 }
local KALIMDOR = { fronts = { "durotar", "barrens", "stonetalon", "ashenvale", "darkshore" }, start = 3, Horde = 1454, Alliance = 1457 }
-- Outcome codes: the place in this list, twice, plus one for a Horde win. Only ever add at the end.
local CODES = { "tirisfal", "hillsbrad", "arathi", "loch_modan", "dun_morogh", "riverglades",
    "redridge", "elwynn", "durotar", "tanaris", "ashenvale", "darkshore", "stonetalon", "barrens" }
local CODE_OF = {}
for i, id in ipairs(CODES) do CODE_OF[id] = i - 1 end
-- The fall of a besieged city is a step of its own (Fall): these two codes, by an Alliance or a Horde
-- raid; its city is the one on that side of the line. A city that holds out its hour needs none: the
-- clock says it to everybody, and the next win carries it in its story.
local FALL = 34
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

-- ---------------------------------------------------------------- the week and the line

-- Start and number of the week, or nil while it is only a guess: then nothing is read or written.
function C:Week()
    local start = Overlord.GetCurrentCampaignStartTs and Overlord:GetCurrentCampaignStartTs() or 0
    if start <= 0 or (Overlord.IsCampaignWeekGuessed and Overlord:IsCampaignWeekGuessed()) then return nil end
    return start, floor((start - WEEK_ZERO) / WEEK + 0.5)
end

function C:Line(c, number)
    if c == "K" then return KALIMDOR end
    if c ~= "EK" or not number then return nil end
    return number % 2 == self.IRONFORGE_WEEK and IRONFORGE or STORMWIND
end
local function Middle(line) return line.start end
local function PlaceIn(line, frontId)
    for i, id in ipairs(line.fronts) do if id == frontId then return i end end
    return nil
end

-- The continent of a front on this week's lines; nil: on no line, closed all week.
function C:ContinentOf(frontId)
    local _, number = self:Week()
    for _, c in ipairs(self.CONTINENTS) do
        local line = self:Line(c, number)
        if line and PlaceIn(line, frontId) then return c end
    end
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

-- path: who won each step, 5 to a character. With the line it gives every front of the week's story.
-- After the last front of a side comes the end of its siege: that side, the leader was slain and the
-- war starts again from the middle; the other, the city held and the war goes back one front.
-- check: one character of it in the short token (0: its author did not know it), so that the next
-- step heard by its token is added to our story only when that story is the same.
local function CheckOf(path)
    local h = 7
    for i = 1, #path do h = (h * 31 + path:byte(i)) % 1000003 end
    return h % 35 + 1
end
local function PathWith(path, n, horde) -- n steps already in path
    local bit = horde and 2 ^ (4 - n % 5) or 0
    if n % 5 == 0 then return path .. DIGITS:sub(bit + 1, bit + 1) end
    local last = tonumber(path:sub(-1), 36) + bit
    return path:sub(1, -2) .. DIGITS:sub(last + 1, last + 1)
end
-- Where a win on a front takes the line: the next place, or none and the city of the siege it opens.
local function Onward(line, at, horde)
    at = at + (horde and 1 or -1)
    if line.fronts[at] then return at end
    return nil, line[horde and "Alliance" or "Horde"]
end
-- The front open once the city held out: the one before the front at its gates.
local function PushedBack(line, horde) return horde and #line.fronts - 1 or 2 end
-- What a code says: the front won (nil: a fall), by the Horde or not, and its place.
local function Outcome(line, o)
    local horde, front = o % 2 == 1, CODES[floor(o / 2) + 1]
    return front, horde, front and PlaceIn(line, front)
end
-- Walks the story: each(step, frontId, horde, city) when given; frontId nil: the siege of that city
-- ended, horde the attacker's side or not. Returns the last code, or nil (malformed, or it ends on a
-- city that held: no step says that alone).
local function Walk(line, path, n, each)
    if #path ~= math.ceil(n / 5) then return nil end
    local at, code, besieger, city = Middle(line), nil, nil, nil
    for step = 1, n do
        local value = tonumber(path:sub(floor((step - 1) / 5) + 1, floor((step - 1) / 5) + 1), 36)
        if not value or value > 31 then return nil end
        local horde = floor(value / 2 ^ (4 - (step - 1) % 5)) % 2 == 1
        if at then
            code = CODE_OF[line.fronts[at]] * 2 + (horde and 1 or 0)
            if each then each(step, line.fronts[at], horde, nil) end
            at, city = Onward(line, at, horde)
            besieger = horde
        else
            local fell = horde == besieger
            code = fell and FALL + (horde and 1 or 0) or nil
            if each then each(step, nil, horde, city) end
            at = fell and Middle(line) or PushedBack(line, besieger)
        end
    end
    return code
end

-- The only tests on a register: its own fields, the week, the line. Never what we hold.
function C:Valid(c, r)
    local start, number = self:Week()
    local line = self:Line(c, number)
    if not start or not line or type(r) ~= "table" then return false end
    local k, n, o, ts = tonumber(r.k), tonumber(r.n), tonumber(r.o), tonumber(r.ts)
    if not k or not n or not o or not ts or k % 1 + n % 1 + o % 1 + ts % 1 ~= 0 then return false end
    local _, _, at = Outcome(line, o)
    -- (Every step takes its hour but a fall, and there is one in four steps at most.)
    return n >= 1 and n <= MAX_N and k >= 0 and k <= n and (at ~= nil or floor(o / 2) * 2 == FALL
        and n > math.min(line.start, #line.fronts - line.start + 1))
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
    local start, number = self:Week()
    if not start or type(text) ~= "string" or text:find("[^0-9a-z]") then return nil end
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
    if path ~= "" and CheckOf(path) == r.check and Walk(self:Line(c, number), path, r.n) == r.o then r.path = path end
    return r
end

-- ---------------------------------------------------------------- what is open

-- A siege lasts an hour, until the leader of the city is slain, or until the weekly reset.
function C:SiegeEnd(ts)
    local start = self:Week()
    return start and math.min(ts + self.SIEGE_SEC, start + WEEK) or ts + self.SIEGE_SEC
end

-- Pure: the state a register gives at a time. front + openedAt (held: a city held out just before), or
-- city (its side) + from + to.
function C:StateOf(c, r, now)
    local start, number = self:Week()
    local line = self:Line(c, number)
    if not start or not line then return nil end
    if not r then return { front = line.fronts[Middle(line)], openedAt = start, n = 0 } end
    local front, horde, at = Outcome(line, r.o)
    if not front then return { front = line.fronts[Middle(line)], openedAt = r.ts, n = r.n } end
    local city
    at, city = Onward(line, at, horde)
    if at then return { front = line.fronts[at], openedAt = r.ts, n = r.n } end
    local to = self:SiegeEnd(r.ts)
    if now < to then
        return { city = city, side = horde and "Alliance" or "Horde", from = r.ts, to = to, n = r.n }
    end
    return { front = line.fronts[PushedBack(line, horde)], openedAt = to, n = r.n + 1, held = true }
end

-- The story of r up to a step heard after it, won by that side; nil: ours is not known, or steps are
-- missing between the two (a city that held out is none: see StateOf).
local function PathTo(line, r, n, horde)
    local at, path = r and r.n or 0, r and r.path or ""
    if r and not r.path then return nil end
    if n == at + 2 then
        local front, attacker, place = Outcome(line, r and r.o or FALL)
        if not front or Onward(line, place, attacker) then return nil end
        path, at = PathWith(path, at, not attacker), at + 1
    end
    return n == at + 1 and PathWith(path, at, horde) or nil
end
local function StepAfter(line, r, n, o, ts, contested)
    return { k = (r and r.k or 0) + (contested and 1 or 0), n = n, o = o, ts = ts, path = PathTo(line, r, n, o % 2 == 1) }
end

-- The winner's step: only the client that took the enemy capital of the open front makes one.
function C:StepFrom(c, r, frontId, faction, ts, contested)
    local state, _, number = self:StateOf(c, r, ts), self:Week()
    if not state or state.front ~= frontId or ts < state.openedAt + self.ASSAULT_SEC then return nil end
    return StepAfter(self:Line(c, number), r, state.n + 1, CODE_OF[frontId] * 2 + (faction == "Horde" and 1 or 0), ts, contested)
end
-- The raid's: only a client that saw the leader of the besieged city die makes one.
function C:FallFrom(c, r, ts, contested)
    local state, _, number = self:StateOf(c, r, ts), self:Week()
    if not state or not state.city or ts < state.from then return nil end
    return StepAfter(self:Line(c, number), r, state.n + 1, FALL + (state.side == "Alliance" and 1 or 0), ts, contested)
end

-- What we keep after hearing r: r, ours, or one of them with the story the other one lacks.
function C:Merge(c, ours, r)
    if not self:Better(r, ours) then return ours end
    -- The step right after ours, heard by its short token: our story goes on by itself.
    if not r.path then
        local _, number = self:Week()
        local line = self:Line(c, number)
        local path = PathTo(line, ours, r.n, r.o % 2 == 1)
        if path and (r.check == 0 or r.check == CheckOf(path)) and Walk(line, path, r.n) == r.o then r.path = path end
    end
    return r
end
C._Walk, C._CODES = Walk, CODES

-- ---------------------------------------------------------------- our register (saved: OverlordDB.campaignLine)
-- campaignLine[pool] = { rules, week, EK = register, K = register, said = {}, dates = { EK = {}, K = {} } }
-- The saved register is the live one. A register is never changed once kept: a new one replaces it,
-- so "the same table" means "nothing changed" for all that is computed from it (live, below).

local ZEROS = "000000000"
local NOTHING = {}
local live = { EK = {}, K = {} }
local enemyHeardAt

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
    if type(row) ~= "table" or row.rules ~= C.RULES
        or floor(((tonumber(row.week) or 0) - WEEK_ZERO) / WEEK + 0.5) ~= number then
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
local function Read(row, c, start, number)
    local r, v = row[c], live[c]
    if not r or not v then return nil end
    if v.read == r and v.readWeek == start then return r end
    if not C:Valid(c, r) or r.ts > Overlord.ServerNow() + C.AHEAD_SEC then return nil end
    if r.path ~= nil and (type(r.path) ~= "string" or Walk(C:Line(c, number), r.path, r.n) ~= r.o) then r.path = nil end
    v.read, v.readWeek = r, start
    return r
end

-- Our register, or nil (none yet this week, or not known: State tells them apart).
function C:Get(c)
    local row, start, number = Row()
    return row and Read(row, c, start, number)
end

-- { front, openedAt, n } or, during a siege, { city, side, from, to, n }; nil: not known. Read only:
-- the same table until the register, the week or the clock changes it.
function C:State(c)
    local v = live[c]
    local row, start, number = Row()
    if not row or not v then return nil end
    local r, now = Read(row, c, start, number), Overlord.ServerNow()
    if v.state and v.stateOf == (r or false) and v.stateWeek == start and now >= v.stateFrom and now < v.stateTo then
        return v.state
    end
    local state = self:StateOf(c, r, now)
    v.state, v.stateOf, v.stateWeek = state, r or false, start
    -- (A siege ends by the clock alone: the only change a register goes through.)
    v.stateFrom = r and state.front and state.openedAt ~= r.ts and state.openedAt or 0
    v.stateTo = state.to or math.huge
    v.key = (state.front or state.city) .. "@" .. (state.openedAt or state.from)
    return state
end

-- "front@openedAt" or "city@from" (the city's map); nil: not known. Another key = the line moved.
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

-- ---------------------------------------------------------------- hearing and winning

function C:NoteEnemyHeard() enemyHeardAt = GetTime() end
local function Contested() return enemyHeardAt ~= nil and GetTime() - enemyHeardAt < C.CONTESTED_SEC end

-- How many first steps two stories have in common (0 when one is not known).
local function Common(a, b)
    if not a.path or not b.path then return 0 end
    local most = math.min(a.n, b.n)
    for step = 1, most do
        local at, bit = floor((step - 1) / 5) + 1, 2 ^ (4 - (step - 1) % 5)
        if floor(tonumber(a.path:sub(at, at), 36) / bit) % 2 ~= floor(tonumber(b.path:sub(at, at), 36) / bit) % 2 then
            return step - 1
        end
    end
    return most
end

-- What was already announced of a register is known by its first 8 characters (k, n, o, ts).
local function SaidKey(r) return C:Encode(r):sub(1, 8) end

local function Keep(c, r)
    local row, start, number = Row(true)
    local old, v, said = Read(row, c, start, number), live[c], row.said
    if type(row.dates[c]) ~= "table" then row.dates[c] = {} end
    local dates = row.dates[c]
    if old and not SameStep(old, r) then
        -- The dates of the steps the two stories do not share are not this story's.
        for step = Common(old, r) + 1, old.n do dates[step] = nil end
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
    local row, start, number = Row()
    if not row then return nil end
    local ours, r = Read(row, c, start, number), self:Decode(c, text)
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
    return state and state.front == frontId and state.openedAt + self.ASSAULT_SEC or nil
end

-- The same hour, to be shown; nil when the weekly reset comes first.
function C:AssaultHour(frontId)
    local from, start = self:AssaultFrom(frontId), self:Week()
    return from and start and from < start + WEEK and from or nil
end

-- The capital whose fall opens the siege of a city: the last front of the line, on the side it would go.
function C:IsLastGate(frontId, zoneId)
    local c = frontId and self:ContinentOf(frontId)
    local state, _, number = c and self:State(c), self:Week()
    if not state or state.front ~= frontId then return false end
    local fronts, front = self:Line(c, number).fronts, Overlord.Fronts:GetFront(frontId)
    return fronts[#fronts] == frontId and front.allianceCapitalId == zoneId
        or fronts[1] == frontId and front.hordeCapitalId == zoneId
end

-- During a siege: the front where the war goes if the leader is slain, and if the city holds out (nil:
-- the weekly reset comes first).
function C:AfterSiege(c)
    local state, start, number = self:State(c), self:Week()
    if not state or not state.city then return nil end
    local line = self:Line(c, number)
    return line.fronts[Middle(line)], state.to < start + WEEK and line.fronts[PushedBack(line, state.side == "Alliance")] or nil
end

-- At the weekly reset, before the lines of the past week are deleted: fronts won by each side and sieges
-- of each city, as this client last saw them. Shown only, never sent. OverlordDB.campaignLast[pool].
function C:KeepLastWeek()
    local start, number = self:Week()
    local lines, last = OverlordDB.campaignLine, {}
    for pool, row in pairs(start and type(lines) == "table" and lines or {}) do
        if type(row) == "table" and row.rules == self.RULES
            and floor(((tonumber(row.week) or 0) - WEEK_ZERO) / WEEK + 0.5) == number - 1 then
            local out = { week = start, Alliance = 0, Horde = 0, sieges = {} }
            for _, c in ipairs(self.CONTINENTS) do
                local r, line = row[c], self:Line(c, number - 1)
                if type(r) == "table" and type(r.path) == "string" and tonumber(r.n) then
                    Walk(line, r.path, r.n, function(_, frontId, horde)
                        if not frontId then return end
                        local side = horde and "Horde" or "Alliance"
                        out[side] = out[side] + 1
                        if line.fronts[horde and #line.fronts or 1] == frontId then
                            local city = line[horde and "Alliance" or "Horde"]
                            out.sieges[city] = (out.sieges[city] or 0) + 1
                        end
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

-- Who holds a closed front; nil: open, on no line, or not known. During a siege: the attacker.
function C:Holder(frontId)
    local c = frontId and self:ContinentOf(frontId)
    local state = c and self:State(c)
    if not state or state.front == frontId then return nil end
    if state.side then return state.side == "Alliance" and "Horde" or "Alliance" end
    local _, number = self:Week()
    local line = self:Line(c, number)
    return PlaceIn(line, frontId) < PlaceIn(line, state.front) and "Horde" or "Alliance"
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
    local _, number = self:Week()
    local line = self:Line(c, number)
    local front, horde = Outcome(line, r.o)
    return front or line.fronts[horde and #line.fronts or 1], horde and "Horde" or "Alliance",
        not front and line[horde and "Alliance" or "Horde"] or nil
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
    local row, start, number = Row()
    if not row then return wins end
    local changed = false
    for _, c in ipairs(C.CONTINENTS) do
        local r, v = Read(row, c, start, number), live[c]
        if v.winsRow ~= row then v.winsRow, v.winsOf, v.wins, changed = row, nil, {}, true end
        if r and r.path and v.winsOf ~= r then
            local list, dates, n = {}, type(row.dates) == "table" and row.dates[c], r.n
            Walk(C:Line(c, number), r.path, n, function(step, frontId, horde, city)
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
    local out = { self.RULES, self.SIEGE_SEC, self.ASSAULT_SEC, self.STEP_SEC, self.IRONFORGE_WEEK, FALL, table.concat(CODES, ",") }
    for _, line in ipairs({ IRONFORGE, STORMWIND, KALIMDOR }) do
        out[#out + 1] = table.concat(line.fronts, ",") .. ":" .. line.start .. ":" .. line.Horde .. ":" .. line.Alliance
    end
    return table.concat(out, "|")
end

-- Its hash goes into the layoutRev of every front (Fronts DAY_TOKEN), so into the mark of live
-- captures, the map layout of a presence and the saved points: one change here cuts all three.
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
