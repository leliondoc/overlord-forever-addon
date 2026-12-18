-- GuildHall.lua: the guild fortress's shared notes (2.9.2). The officers' order, the musters and
-- who comes, the guild war and the week's challenge, written by the guild master and the officers
-- (the guild's first two ranks) and read by every guild mate with Overlord.
--   * Guild addon messages only (prefix OverlordGH): never relayed, never on the faction channel.
--   * Each note carries its author and the moment it was written: the newest wins everywhere, a
--     deletion is a note too (kept a week), so a late copy cannot bring an old one back.
--   * The author must be the guild master or an officer in the reader's own roster; live, the
--     sender must be the author himself. Copies of others' notes ride only inside an answer, as
--     lowercase lines between its "A" (how many lines follow) and its "Z".
--   * At login one ask, carrying digests of every note we hold (a mark only says what to send
--     first). A guild mate whose digests differ answers with what differs; the others stay quiet
--     when his digests equal theirs. What the asker holds that the answerer lacks goes back once.
--     An answer cut short is followed by one more ask, a few times at most.
--   * The war score: our killing blows on the enemy guild's members (each member counts his own).
--   * A reminder 15 minutes before a muster, to those who said they would come.
--   * Fully cut in instances: nothing sent or read; the reminder waits for the way out.
Overlord = Overlord or {}
local GH = Overlord.GuildHall or {}
Overlord.GuildHall = GH

GH.PREFIX = "OverlordGH"
GH.SEP = "\t"
GH.ORDER_MAX = 150
GH.TITLE_MAX = 40
GH.PLACE_MAX = 32
GH.NOTE_MAX = 90
GH.ENEMY_MAX = 72
GH.MAX_EVENTS = 24
GH.ORDER_HOURS_MAX = 168
-- (The calendar shows this month and the next two.)
GH.EVENT_AHEAD_MAX = 93 * 86400
-- A muster stays shown (under way) an hour after its start, and kept six hours.
GH.LIVE_SEC = 3600
GH.KEEP_AFTER_SEC = 6 * 3600
GH.TOMB_SEC = 7 * 86400
GH.REMIND_SEC = 15 * 60
GH.ASK_DELAY = 25
-- The answer's delay: 3 s plus a draw over a span that grows with the guild mates online (half a
-- second each, 6 to 120 s), so in a guild of hundreds the first answer still comes in about 3 s
-- and two rarely start within the second a line takes to arrive.
GH.ANSWER_MIN = 3
GH.ANSWER_SPAN_MIN, GH.ANSWER_SPAN_MAX, GH.ANSWER_SPAN_EACH = 6, 120, 0.5
GH.ANSWER_GAP = 60
-- The safe mark never comes closer than a minute to now (a note stamped a little ahead of the
-- clock cannot hide one written after it).
GH.SYNC_OVERLAP = 60
-- An answer cut short is followed by one more ask, at most this many times in a row; an answer
-- that stopped before its end, by one more ask only.
GH.CONT_ROUNDS = 12
-- No answer heard within 200 s (a holder's minute between answers, his delay, a margin): nobody
-- holds anything we lack, or the one who does answers later (his answer still counts within
-- 15 minutes; a refused announce he tries again himself). Never asked again for silence: in a
-- guild where everybody is up to date, that would triple every login's ask.
GH.ASK_QUIET = 200
GH.LATE_ANSWER_SEC = 900
-- An announce refused is tried again, six times over about a minute and a half.
GH.HEAD_TRIES = 6
-- Asks waiting their turn behind the one we answer next, one per guild mate (a login wave: each
-- holder takes the next one nobody answered yet, so they spread over the holders). The bound is a
-- guard only.
GH.LATER_MAX = 1000
-- A note refused because our roster does not know its writer yet waits 90 s for the roster.
GH.ROSTER_WAIT_SEC = 90
GH.ROSTER_WAIT_MAX = 40
-- Digests leave out the last 20 s (notes still on their way, kills not flushed yet), and split the
-- notes at or before the mark into 32 buckets (a hole costs a thirty-second of the book).
GH.DIGEST_SETTLE = 20
GH.BUCKETS = 32
-- A guild mate's asks after an answer cut short that we would answer: 30 per half hour at most.
GH.AGAIN_MAX = 30
-- Notes received in an answer: one more ask 4 minutes later checks nothing is still missing (a
-- hole left by an answer heard in part, a sign-up that came before its muster...). Nobody answers
-- when nothing differs; three checks per half hour at most.
GH.CHECK_DELAY = 240
GH.CHECK_MAX = 3
-- Holding less than an asker, we ask ourselves at most every 5 minutes.
GH.SELF_ASK_GAP = 300
-- An answer goes out one line a second (the server's own pace for one prefix); a refused line is
-- tried again a few times, then the rest waits for the next ask.
GH.SEND_GAP = 1.1
GH.SEND_RETRY = 2
GH.SEND_TRIES = 3
-- An answer whose lines stop coming for 30 s is over.
GH.REPLAY_WINDOW = 30
GH.ANSWER_MAX_LINES = 120
GH.PENDING_MAX = 64
GH.KILL_FLUSH = 5
GH.RSVP_GAP = 2
GH.BOOK_IDLE_SEC = 60 * 86400
-- The guild roster (up to a thousand lines) is read again at most every 10 s, however often the
-- game says it changed.
GH.ROSTER_GAP = 10
-- (A note refused on a roster older than a promotion: read once more, at most every 2 s.)
GH.ROSTER_FORCE_GAP = 2
GH.HEARD_SEC = 3600

local function Now() return math.floor((GetServerTime and GetServerTime()) or (time and time()) or 0) end
local function Clock() return GetTime and GetTime() or 0 end

local function Readable(v)
    return not canaccessvalue or canaccessvalue(v)
end

local function InInstance()
    if Overlord.InstanceSuspended then return true end
    if IsInInstance then
        local ok, inside = pcall(IsInInstance)
        if ok and inside then return true end
    end
    return false
end
GH.InInstance = InInstance

-- A name as the guild roster and the chat give it, first name and family name, without its realm
-- (written the one way the whole addon writes it).
local function ShortName(name)
    if type(name) ~= "string" or name == "" or not Readable(name) then return nil end
    local sync = Overlord.Sync
    local whole = sync and sync.CanonicalForeverName and sync:CanonicalForeverName(name)
    if whole then return whole end
    local short = name:match("^([^%-]+)") or name
    return short ~= "" and short or nil
end
GH.ShortName = ShortName

-- Our own name, whole: UnitName may give the first name alone, which nobody has in the guild list
-- (our notes were then hidden, and refused by everybody else).
local function Me()
    local sync = Overlord.Sync
    return ShortName(sync and sync.GetPlayerFullName and sync:GetPlayerFullName())
end
GH.Me = Me

-- Text a player typed: one line, no escape codes, no separator, cut on a whole character.
function GH.Clean(text, maxBytes)
    text = tostring(text or "")
    text = text:gsub("[%c|\t]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if #text > maxBytes then
        text = text:sub(1, maxBytes)
        -- (Drop a character cut in the middle: a lead byte missing some of its continuation bytes.)
        local lead = text:find("[\192-\255][\128-\191]*$")
        if lead then
            local b = text:byte(lead)
            local need = b >= 240 and 4 or (b >= 224 and 3 or 2)
            if #text - lead + 1 < need then text = text:sub(1, lead - 1) end
        end
        text = text:gsub("%s+$", "")
    end
    return text
end

-- ---------------------------------------------------------------------------
-- The guild and its roster
-- ---------------------------------------------------------------------------

function GH:GuildName()
    if not (IsInGuild and GetGuildInfo) then return nil end
    local okIn, inGuild = pcall(IsInGuild)
    if not okIn or not inGuild then return nil end
    local ok, guild = pcall(GetGuildInfo, "player")
    if not ok or type(guild) ~= "string" or guild == "" or not Readable(guild) then return nil end
    return guild
end

-- Our own rank in the guild: its name and index (0 = the guild master).
function GH:OwnRank()
    if not GetGuildInfo then return nil, nil end
    local ok, guild, rankName, rankIndex = pcall(GetGuildInfo, "player")
    if not ok or not guild then return nil, nil end
    return rankName, tonumber(rankIndex)
end

function GH:CanEdit()
    local _, index = self:OwnRank()
    return index ~= nil and index <= 1
end

function GH:MarkRosterDirty()
    self._rosterDirty = true
end

-- Members by short name (lowercase) and those online, read again only when the game says the roster
-- changed and somebody reads it, at most every 10 s (2 s when a note waits on it). The tables are
-- reused: a guild of a thousand costs a thousand reads, not a thousand new tables.
function GH:Roster(force)
    local r = self._roster
    local clock = Clock()
    if r and not self._rosterDirty then return r end
    if r and r.size > 0 and clock - (self._rosterAt or -1e9) < (force and self.ROSTER_FORCE_GAP or self.ROSTER_GAP) then
        return r
    end
    if not r then
        r = { byName = {}, online = {}, size = 0, gen = 0, pass = 0 }
        self._roster = r
    end
    local keys = self._lowerKeys
    if not keys or (self._lowerCount or 0) > 4000 then
        keys = {}
        self._lowerKeys, self._lowerCount = keys, 0
    end
    local pass = r.pass + 1
    r.pass = pass
    local byName, online = r.byName, r.online
    for i = #online, 1, -1 do online[i] = nil end
    local size = 0
    local n = GetNumGuildMembers and tonumber((GetNumGuildMembers())) or 0
    for i = 1, n do
        local name, rankName, rankIndex, level, _, _, _, _, isOnline, _, classFile = GetGuildRosterInfo(i)
        local short = ShortName(name)
        if short then
            local key = keys[short]
            if not key then
                key = short:lower()
                keys[short] = key
                self._lowerCount = self._lowerCount + 1
            end
            local m = byName[key]
            if not m then
                m = {}
                byName[key] = m
            end
            m.name, m.rank, m.rankIndex, m.level, m.class = short, rankName, tonumber(rankIndex), level, classFile
            m.online, m.pass = isOnline and true or false, pass
            size = size + 1
            if m.online then online[#online + 1] = m end
        end
    end
    for key, m in pairs(byName) do
        if m.pass ~= pass then byName[key] = nil end
    end
    table.sort(online, function(a, b)
        if (a.rankIndex or 99) ~= (b.rankIndex or 99) then return (a.rankIndex or 99) < (b.rankIndex or 99) end
        return a.name < b.name
    end)
    -- (Offline members hidden in the guild list: the roster cannot judge who is in the guild.)
    local partial = false
    if GetGuildRosterShowOffline then
        local ok, shown = pcall(GetGuildRosterShowOffline)
        partial = ok and shown == false
    end
    r.size, r.gen, r.partial = size, r.gen + 1, partial or (size > 1 and #online == size and n > size)
    self._rosterDirty, self._rosterAt = false, clock
    return r
end

function GH:Member(name)
    local short = ShortName(name)
    return short and self:Roster().byName[short:lower()] or nil
end

function GH:IsOfficer(name)
    local m = self:Member(name)
    return m ~= nil and m.rankIndex ~= nil and m.rankIndex <= 1
end

-- The same two checks for a note just heard: when they fail on a roster the game already said was
-- out of date (a promotion, a newcomer), it is read once more before the note is refused.
function GH:KnownOfficer(name)
    if self:IsOfficer(name) then return true end
    if self._rosterDirty then
        self:Roster(true)
        return self:IsOfficer(name)
    end
    return false
end

function GH:KnownMember(name)
    if self:Member(name) then return true end
    if self._rosterDirty then
        self:Roster(true)
        return self:Member(name) ~= nil
    end
    return false
end

-- Who may have written a note: live, an officer now; a copy, any guild member (an officer
-- since demoted keeps his musters: they count the same for everybody, see Counts).
function GH:Writer(author, from)
    if from then return self:KnownOfficer(author) end
    -- (A roster listing only who is online cannot judge a copy: it is taken.)
    if self:Roster().partial then return true end
    return self:KnownMember(author)
end

-- ---------------------------------------------------------------------------
-- The book: one per guild (and faction), in the account's saved data
-- ---------------------------------------------------------------------------

-- Guild, faction, campaign pool and region: two guilds of the same name on two rulesets or two
-- regions never share a book. (None while the ruleset is still being read.)
function GH:BookKey()
    local guild = self:GuildName()
    if not guild or Overlord.RulesetHold then return nil end
    local pool = Overlord.GetCurrentSavedVarsPool and Overlord:GetCurrentSavedVarsPool() or ""
    local region = GetCurrentRegion and tonumber((GetCurrentRegion())) or 0
    return guild:lower() .. "|" .. tostring(Overlord.PlayerFaction or "") .. "|" .. tostring(pool) .. "|" .. region
end

function GH:Book(create)
    if type(OverlordDB) ~= "table" then return nil end
    local key = self:BookKey()
    if not key then return nil end
    local all = OverlordDB.guildHall
    if not all then
        if not create then return nil end
        all = {}
        OverlordDB.guildHall = all
    end
    local book = all[key]
    if not book and create then
        book = { rev = 0, syncRev = 0, events = {}, rsvp = {}, warKills = {} }
        all[key] = book
    end
    if book then book.seen = Now() end
    return book
end

local function Bump(book, at)
    if at > (book.rev or 0) then book.rev = at end
end

-- Newer wins; on the same second, the author's name decides (the same on every client).
local function Newer(at, author, old)
    if not old then return true end
    local oldAt = tonumber(old.at) or 0
    if at ~= oldAt then return at > oldAt end
    return tostring(author or "") > tostring(old.author or "")
end

-- Old musters, old deletions and books of guilds left long ago go away (at login).
function GH:Prune(book, now)
    now = now or Now()
    local live = {}
    for id, e in pairs(book.events) do
        -- (A deletion is kept a week, and at least until the muster it deleted is past: an old copy
        -- held by somebody away that long cannot bring it back. Deleting a muster never seen, the
        -- deletion keeps as long as that muster could have lasted.)
        local at, was = tonumber(e.at) or 0, tonumber(e.was)
        local dead = (e.start or 0) == 0 and now - at > self.TOMB_SEC
            and (was and now - was > self.KEEP_AFTER_SEC
                or (not was and now - at > self.EVENT_AHEAD_MAX + self.KEEP_AFTER_SEC))
        local past = (e.start or 0) > 0 and now - e.start > self.KEEP_AFTER_SEC
        if dead or past then
            book.events[id] = nil
            book.rsvp[id] = nil
        elseif (e.start or 0) > 0 then
            live[#live + 1] = { id = id, start = e.start }
        end
    end
    for id in pairs(book.rsvp) do
        if not book.events[id] then book.rsvp[id] = nil end
    end
    -- (A flood of musters: the furthest away go first, the same ones on every client whatever the
    -- order they came in; an officer's own calendar already refuses a 25th.)
    if #live > self.MAX_EVENTS then
        table.sort(live, function(a, b)
            if a.start ~= b.start then return a.start < b.start end
            return a.id < b.id
        end)
        for i = self.MAX_EVENTS + 1, #live do
            book.events[live[i].id] = nil
            book.rsvp[live[i].id] = nil
        end
    end
    local o = book.order
    if o and o.text == "" and now - (tonumber(o.at) or 0) > self.TOMB_SEC then book.order = nil end
    local w = book.war
    if w and (w.enemy or "") == "" and now - (tonumber(w.at) or 0) > self.BOOK_IDLE_SEC then book.war = nil end
    local c = book.challenge
    if c and Overlord.GetLastResetTimestamp and (tonumber(c.week) or 0) < Overlord:GetLastResetTimestamp()
        and now - (tonumber(c.at) or 0) > self.TOMB_SEC then
        book.challenge = nil
    end
end

function GH:PruneBooks()
    local all = type(OverlordDB) == "table" and OverlordDB.guildHall
    if type(all) ~= "table" then return end
    local now = Now()
    for key, book in pairs(all) do
        if type(book) ~= "table" or now - (tonumber(book.seen) or 0) > self.BOOK_IDLE_SEC then
            all[key] = nil
        else
            book.events, book.rsvp, book.warKills = book.events or {}, book.rsvp or {}, book.warKills or {}
            book.syncRev = tonumber(book.syncRev) or 0
            self:Prune(book, now)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Applying notes (from us, a guild mate, or an answer to a login ask)
-- ---------------------------------------------------------------------------

function GH:ApplyOrder(book, at, author, untilAt, text)
    local o = book.order
    if not Newer(at, author, o) then return false end
    book.order = { at = at, author = author, untilAt = untilAt, text = text }
    Bump(book, at)
    return true
end

function GH:ApplyEvent(book, id, at, author, start, title, place, note)
    local e = book.events[id]
    if not Newer(at, author, e) then return false end
    local was = start == 0 and e and ((e.start or 0) > 0 and e.start or e.was) or nil
    book.events[id] = { at = at, author = author, start = start, title = title, place = place, note = note, was = was }
    Bump(book, at)
    self:Prune(book)
    return true
end

function GH:ApplyRsvp(book, id, at, name, going)
    local e = book.events[id]
    if not e or (e.start or 0) == 0 then return false end
    local list = book.rsvp[id]
    if not list then
        list = {}
        book.rsvp[id] = list
    end
    local key = name:lower()
    local old = list[key]
    if old and at <= (tonumber(old.at) or 0) then return false end
    list[key] = { name = name, going = going, at = at }
    Bump(book, at)
    return true
end

function GH:ApplyWar(book, at, author, since, enemy, faction)
    local w = book.war
    if not Newer(at, author, w) then return false end
    local sameWar = w and w.since == since and (w.enemy or ""):lower() == enemy:lower()
    book.war = { at = at, author = author, since = since, enemy = enemy, faction = faction }
    if not sameWar then book.warKills = {} end
    Bump(book, at)
    return true
end

function GH:ApplyWarKills(book, since, name, count, at)
    local w = book.war
    if not w or (w.enemy or "") == "" or w.since ~= since then return false end
    local key = name:lower()
    local old = book.warKills[key]
    -- (A member's blows only grow during a war: the higher count wins, so a member whose own
    -- book lagged never takes his score back down.)
    if old then
        local oc = tonumber(old.count) or 0
        if count < oc or (count == oc and at <= (tonumber(old.at) or 0)) then return false end
    end
    book.warKills[key] = { name = name, count = count, at = at }
    Bump(book, at)
    return true
end

function GH:ApplyChallenge(book, at, author, week, goal)
    if not Newer(at, author, book.challenge) then return false end
    book.challenge = { at = at, author = author, week = week, goal = goal }
    Bump(book, at)
    return true
end

-- ---------------------------------------------------------------------------
-- The wire
-- ---------------------------------------------------------------------------

local function Join(...)
    local parts = { ... }
    for i = 1, select("#", ...) do parts[i] = tostring(parts[i] == nil and "" or parts[i]) end
    return table.concat(parts, GH.SEP)
end

local function Split(text)
    local out, start = {}, 1
    while true do
        local at = text:find(GH.SEP, start, true)
        if not at then break end
        out[#out + 1] = text:sub(start, at - 1)
        start = at + 1
    end
    out[#out + 1] = text:sub(start)
    return out
end

function GH:Send(msg)
    if InInstance() or #msg > 255 or not self:GuildName() then return false end
    local sync = Overlord.Sync
    if not (sync and sync.SendAddonChecked) then return false end
    local called, ok = pcall(sync.SendAddonChecked, sync, msg, "GUILD", nil, self.PREFIX)
    return called and ok == true
end

function GH.OrderLine(o) return Join("O", o.at, o.author, o.untilAt or 0, o.text or "") end
function GH.EventLine(id, e)
    return Join("E", id, e.at, e.author, e.start or 0, e.title or "", e.place or "", e.note or "")
end
function GH.RsvpLine(id, r) return Join("R", id, r.at, r.name, r.going and 1 or 0) end
function GH.WarLine(w) return Join("W", w.at, w.author, w.since or 0, w.enemy or "", w.faction or "") end
function GH.KillsLine(since, k) return Join("K", since, k.name, k.count, k.at) end
function GH.ChallengeLine(c) return Join("C", c.at, c.author, c.week or 0, c.goal or 0) end

local function Int(v)
    v = tonumber(v)
    if not v or v ~= v or v < 0 or v > 4e9 then return nil end
    return math.floor(v)
end

-- One note read. from = the guild mate who sent it (live), or nil for a copy inside an answer.
-- Returns true when something changed.
local function Signed(author, from)
    return from == nil or author:lower() == from:lower()
end

function GH:Read(f, from)
    local book = self:Book(true)
    if not book then return false end
    local kind, now = f[1], Now()
    if kind == "O" then
        local at, author, untilAt = Int(f[2]), ShortName(f[3]), Int(f[4])
        local text = self.Clean(f[5], self.ORDER_MAX)
        if not (at and author and untilAt) or at > now + 300 or not Signed(author, from) then return false end
        if not self:Writer(author, from) then return false, "roster" end
        return self:ApplyOrder(book, at, author, untilAt, text)
    elseif kind == "E" then
        local id, at, author, start = f[2], Int(f[3]), ShortName(f[4]), Int(f[5])
        if type(id) ~= "string" or not id:match("^%w+$") or #id > 16 then return false end
        if not (at and author and start) or at > now + 300 or not Signed(author, from) then return false end
        if not self:Writer(author, from) then return false, "roster" end
        if start > 0 and (start > now + self.EVENT_AHEAD_MAX or now - start > self.KEEP_AFTER_SEC) then return false end
        local title = self.Clean(f[6], self.TITLE_MAX)
        if start > 0 and title == "" then return false end
        return self:ApplyEvent(book, id, at, author, start, title,
            self.Clean(f[7], self.PLACE_MAX), self.Clean(f[8], self.NOTE_MAX))
    elseif kind == "R" then
        local id, at, name, v = f[2], Int(f[3]), ShortName(f[4]), f[5]
        if type(id) ~= "string" or not (at and name) or at > now + 300 then return false end
        -- Live, a guild mate answers for himself only; a copy inside an answer names any member.
        if from and name:lower() ~= from:lower() then return false end
        if not self:KnownMember(name) then return false, "roster" end
        return self:ApplyRsvp(book, id, at, name, v == "1")
    elseif kind == "W" then
        local at, author, since = Int(f[2]), ShortName(f[3]), Int(f[4])
        local enemy, faction = self.Clean(f[5], self.ENEMY_MAX), f[6]
        if not (at and author and since) or at > now + 300 or not Signed(author, from) then return false end
        if not self:Writer(author, from) then return false, "roster" end
        if faction ~= "Alliance" and faction ~= "Horde" and faction ~= "" then return false end
        return self:ApplyWar(book, at, author, since, enemy, faction)
    elseif kind == "K" then
        local since, name, count, at = Int(f[2]), ShortName(f[3]), Int(f[4]), Int(f[5])
        if not (since and name and count and at) or at > now + 300 or count > 100000 then return false end
        if from and name:lower() ~= from:lower() then return false end
        if not self:KnownMember(name) then return false, "roster" end
        return self:ApplyWarKills(book, since, name, count, at)
    elseif kind == "C" then
        local at, author, week, goal = Int(f[2]), ShortName(f[3]), Int(f[4]), Int(f[5])
        if not (at and author and week and goal) or at > now + 300 or goal > 1000000 then return false end
        if not Signed(author, from) then return false end
        if not self:Writer(author, from) then return false, "roster" end
        return self:ApplyChallenge(book, at, author, week, goal)
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Login ask and the one answer
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- What two guild mates compare: every note still in force, the same on every client that holds
-- the same notes, whatever it pruned when (the expiry rules are applied here, at one moment both
-- sides name), whatever the roster no longer allows (a demoted officer's notes, a departed
-- member's sign-ups count for nobody), and without the last 20 s (notes still on their way).
-- ---------------------------------------------------------------------------

local P31 = 2147483647
-- (A bucket travels as four characters: its note count, modulo 36, then its sum modulo 36^3.)
local SM = 36 ^ 3
local function CountOf(v) return math.floor(v / SM) end
-- (Two counts modulo 36: which holds more, within 17 notes either way.)
local function CountDiff(x, y) return (x - y + 18) % 36 - 18 end
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

local function Bytes(text)
    text = tostring(text or "")
    local n = 0
    for i = 1, #text do n = n + text:byte(i) * i end
    return n
end

local function Enc(v)
    local out = {}
    for i = 4, 1, -1 do
        local d = v % 36
        out[i] = DIGITS:sub(d + 1, d + 1)
        v = (v - d) / 36
    end
    return table.concat(out)
end

function GH:EncodeBuckets(b)
    local out = {}
    for i = 1, self.BUCKETS do out[i] = Enc(b[i] or 0) end
    return table.concat(out)
end

function GH:DecodeBuckets(text)
    if type(text) ~= "string" or #text ~= 4 * self.BUCKETS or text:find("[^0-9a-z]") then return nil end
    local b = {}
    for i = 1, self.BUCKETS do
        local v = 0
        for j = (i - 1) * 4 + 1, i * 4 do v = v * 36 + (DIGITS:find(text:sub(j, j), 1, true) - 1) end
        b[i] = v
    end
    return b
end

-- Expired at `now` by the same rules Prune applies (so a client that pruned and one that did not
-- yet compare the same notes).
function GH:Expired(kind, n, now)
    local at = tonumber(n.at) or 0
    if kind == "O" then return (n.text or "") == "" and now - at > self.TOMB_SEC end
    if kind == "W" then return (n.enemy or "") == "" and now - at > self.BOOK_IDLE_SEC end
    if kind == "C" then
        local reset = Overlord.GetLastResetTimestamp and Overlord:GetLastResetTimestamp() or 0
        return (tonumber(n.week) or 0) < reset and now - at > self.TOMB_SEC
    end
    local start = n.start or 0
    if start > 0 then return now - start > self.KEEP_AFTER_SEC end
    local was = tonumber(n.was)
    return now - at > self.TOMB_SEC and (was and now - was > self.KEEP_AFTER_SEC
        or (not was and now - at > self.EVENT_AHEAD_MAX + self.KEEP_AFTER_SEC))
end

-- Each note's hash, bucket and roster check (its author, or the one it names, still in the guild:
-- what everybody compares and what the window shows), kept while the note table lives (a changed note is
-- a new table) and the roster is the same: a digest of thousands of sign-ups costs little.
local noteCache = setmetatable({}, { __mode = "k" })
local okCache = setmetatable({}, { __mode = "k" })

local function NoteOk(roster, n, kind)
    local c = okCache[n]
    if not c then
        c = {}
        okCache[n] = c
    end
    if c.gen ~= roster.gen then
        local writer = (kind == "R" or kind == "K") and n.name or n.author
        c.gen, c.ok = roster.gen, roster.size == 0 or roster.partial or roster.byName[(writer or ""):lower()] ~= nil
    end
    return c.ok
end

local function NoteInfo(self, n, kind, k1, k2, value, who, text)
    local c = noteCache[n]
    if not c then
        -- (Whole numbers, as they travel.)
        local at = math.floor(tonumber(n.at) or 0)
        c = { h = ((at % 1000003) * 7919 + math.floor(tonumber(value) or 0) % 1000003 * 104729
                + Bytes(who) * 131 + Bytes(text)) % P31 + 1,
              bucket = Bytes(kind .. tostring(k1 or "") .. tostring(k2 or "")) % self.BUCKETS + 1 }
        noteCache[n] = c
    end
    return c
end

-- Whether a note counts (the same check the comparison uses): the window shows only those.
function GH:Counts(n, kind)
    if not n then return false end
    return NoteOk(self:Roster(), n, kind)
end

-- Every note in force our roster allows: visit(at, head, kind, a, b, bucket, hash). head = what a
-- reader wants first (the order, the war, the challenge, the musters to come).
local function Walk(self, book, now, visit)
    local roster = self:Roster()
    local function emit(n, head, kind, a, b, k1, k2, value, who, text)
        if not NoteOk(roster, n, kind) then return false end
        local c = NoteInfo(self, n, kind, k1, k2, value, who, text)
        visit(tonumber(n.at) or 0, head, kind, a, b, c.bucket, c.h)
        return true
    end
    local o, w, c = book.order, book.war, book.challenge
    if o and not self:Expired("O", o, now) then emit(o, true, "O", o, nil, nil, nil, o.untilAt, o.author, o.text) end
    local warOn = false
    if w and not self:Expired("W", w, now) then
        warOn = emit(w, true, "W", w, nil, nil, nil, w.since, w.author, w.enemy) and (w.enemy or "") ~= ""
    end
    if c and not self:Expired("C", c, now) then emit(c, true, "C", c, nil, nil, nil, c.goal, c.author, c.week) end
    for id, e in pairs(book.events) do
        if not self:Expired("E", e, now) then
            local live = (e.start or 0) > 0
            -- (A deleted muster's sign-ups no longer matter to anybody.)
            if emit(e, live, "E", id, e, id, nil, e.start, e.author,
                (e.title or "") .. (e.place or "") .. (e.note or "")) and live then
                for key, r in pairs(book.rsvp[id] or {}) do
                    emit(r, false, "R", id, r, id, key, r.going and 1 or 0, r.name)
                end
            end
        end
    end
    if warOn then
        for key, k in pairs(book.warKills) do emit(k, false, "K", w.since, k, key, nil, k.count, k.name) end
    end
end

-- Our digests at `cut`: one over the notes stamped after `since` (its sum, and its count as a
-- third value), and one per bucket over those at or before it (where a hole under a wrong mark
-- shows), each with its count.
function GH:Digest(book, since, cut)
    local newer, newerN, sums, counts = 0, 0, {}, {}
    for i = 1, self.BUCKETS do sums[i], counts[i] = 0, 0 end
    if book then
        local settled = cut - self.DIGEST_SETTLE
        Walk(self, book, cut, function(at, _, _, _, _, bucket, h)
            if at > settled then return end
            if at > since then
                newer, newerN = (newer + h) % P31, newerN + 1
            else
                sums[bucket] = (sums[bucket] + h) % SM
                counts[bucket] = counts[bucket] + 1
            end
        end)
    end
    local buckets = {}
    for i = 1, self.BUCKETS do buckets[i] = (counts[i] % 36) * SM + sums[i] end
    return newer, buckets, newerN
end

-- Where ours differ from theirs: the part after `since`, and the buckets at or before it.
function GH:Differ(book, since, cut, newer, buckets)
    local myNewer, myBuckets = self:Digest(book, since, cut)
    local diff, any = {}, myNewer ~= newer
    for i = 1, self.BUCKETS do
        if myBuckets[i] ~= (buckets and buckets[i] or -1) then
            diff[i] = true
            any = true
        end
    end
    return any, myNewer ~= newer, diff, myNewer, myBuckets
end

function GH:LineOf(kind, a, b)
    if kind == "O" then return self.OrderLine(a) end
    if kind == "W" then return self.WarLine(a) end
    if kind == "C" then return self.ChallengeLine(a) end
    if kind == "E" then return self.EventLine(a, b) end
    if kind == "R" then return self.RsvpLine(a, b) end
    return self.KillsLine(a, b)
end

-- Whether we hold anything to send for an ask (no sorting: this runs for every ask heard).
function GH:HasLines(book, since, wantNewer, buckets, now, cursor)
    local any = false
    Walk(self, book, now or Now(), function(at, _, _, _, _, bucket)
        if any or (cursor and at <= cursor) then return end
        if at > since then any = wantNewer else any = buckets and buckets[bucket] or false end
    end)
    return any
end

-- What we send for an ask: the notes after `since` when that part differs, and those at or before
-- it in the buckets that differ. At most `max` lines: first what a reader wants at once (the order,
-- the war, the challenge, the musters to come, soonest first; also what a sign-up or a kill needs),
-- then the rest oldest first. Returns the lines and the stamp up to which a reader of all of them
-- holds everything we sent (where the oldest-first part stopped). `cursor`: an ask following an
-- answer cut short, which already brought the first part and everything up to that stamp.
function GH:Lines(book, since, wantNewer, buckets, max, now, cursor, skip)
    now = now or Now()
    max = max or self.ANSWER_MAX_LINES
    local head, tail = {}, {}
    Walk(self, book, now, function(at, isHead, kind, a, b, bucket)
        if cursor and at <= cursor then return end
        local want
        if at > since then want = wantNewer else want = buckets and buckets[bucket] end
        if not want then return end
        if cursor then isHead = false end
        local item = { at = at, kind = kind, a = a, b = b }
        if isHead then head[#head + 1] = item else tail[#tail + 1] = item end
    end)
    local rank = { O = 1, W = 2, C = 3, E = 4 }
    table.sort(head, function(x, y)
        if x.kind ~= y.kind then return rank[x.kind] < rank[y.kind] end
        local xs, ys = x.b and x.b.start or 0, y.b and y.b.start or 0
        if xs ~= ys then return xs < ys end
        return tostring(x.a) < tostring(y.a)
    end)
    table.sort(tail, function(x, y)
        if x.at ~= y.at then return x.at < y.at end
        if x.kind ~= y.kind then return x.kind < y.kind end
        local xa = tostring(x.a) .. (x.b and x.b.name or "")
        local ya = tostring(y.a) .. (y.b and y.b.name or "")
        return xa < ya
    end)
    -- (`skip`: lines the asker already heard, left out before the cut, so the cut keeps what
    -- he still lacks.)
    local lines = {}
    for i = 1, #head do
        if #lines >= max then break end
        local line = self:LineOf(head[i].kind, head[i].a, head[i].b)
        if line and not (skip and skip(line)) then lines[#lines + 1] = line end
    end
    local upto = math.max(since, cursor or 0, tonumber(book.rev) or 0)
    local sentTail = 0
    for i = 1, #tail do
        if #lines >= max then break end
        local line = self:LineOf(tail[i].kind, tail[i].a, tail[i].b)
        if line and not (skip and skip(line)) then lines[#lines + 1] = line end
        sentTail = i
    end
    if sentTail < #tail then
        local last = sentTail > 0 and tail[sentTail].at or 0
        if tail[sentTail + 1].at == last then last = last - 1 end
        upto = last
    end
    return lines, upto
end

-- ---------------------------------------------------------------------------
-- Asks and answers
-- ---------------------------------------------------------------------------

-- Our ask: our mark (a hint of what to send first, never trusted) and our digests at this moment.
-- rounds = asks made in a row for answers cut short; retried = one more ask after an answer that
-- stopped.
function GH:SendAsk(rounds, retried, since, cursor)
    if InInstance() then return false end
    -- (Not before we have listened 22 s: a digest leaves out the last 20 s, which we must have heard
    -- live. A refused ask is made again by the 30 s catch-up.)
    if Clock() < (self._hearSince or -1e9) + self.DIGEST_SETTLE + 2 then return false end
    local book = self:Book(false)
    since = since or (book and tonumber(book.syncRev)) or 0
    local cut = Now()
    local newer, buckets, newerN = self:Digest(book, since, cut)
    local again = ((rounds or 0) > 0 or retried) and 1 or 0
    local enc = self:EncodeBuckets(buckets)
    if not self:Send(Join("Q", since, cut, newer, again, enc, cursor, newerN)) then return false end
    local ask = { since = since, cursor = cursor, key = self.AskKey(since, cursor, newer, enc), at = Clock(),
        rounds = rounds or 0, retried = retried }
    self._myAsk, self._lastAsk = ask, ask
    return true
end

function GH:Ask()
    if self._asked or InInstance() then return end
    if self:SendAsk(0) then self._asked = true end
end

-- An ask's name: its mark, resume point and digests (not its moment), so two guild mates holding
-- the same notes ask the same and one answer serves both. Every answer names the ask it answers.
function GH.AskKey(since, cursor, newer, enc)
    local text = Join(since, cursor, newer, enc)
    local a, b = 7, 11
    for i = 1, #text do
        local c = text:byte(i)
        a = (a * 31 + c) % 1679609
        b = (b * 37 + c) % 1679593
    end
    return Enc(a) .. Enc(b)
end

-- The answer's delay: 3 s plus a draw over a span that grows with the guild mates online.
function GH:AnswerDelay()
    local users = #self:Roster().online
    local span = math.max(self.ANSWER_SPAN_MIN, math.min(self.ANSWER_SPAN_MAX, users * self.ANSWER_SPAN_EACH))
    return self.ANSWER_MIN + (self.Random or math.random)() * span
end

-- Asks waiting their turn behind the one we wait to answer: a few, each once.
local function Later(self, ask)
    local list = self._later or {}
    self._later = list
    for i, a in ipairs(list) do
        if a.key == ask.key then return end
        -- (One ask per guild mate: his newer one takes the place of the older.)
        if ask.from and a.from == ask.from then
            list[i] = ask
            return
        end
    end
    if #list < self.LATER_MAX then list[#list + 1] = ask end
end

-- Whether a guild mate's answer is going out on the channel now (announced, not ended, its lines
-- still coming).
function GH:StreamOn()
    local clock = Clock()
    for _, st in pairs(self._streams or {}) do
        if st.heard < st.n and clock - st.last < self.REPLAY_WINDOW then return true end
    end
    return false
end

-- The next ask waiting its turn, after our minute between two answers (an ask following an
-- answer cut short does not wait it).
function GH:NextLater()
    local list = self._later
    if self._answer or self._answering or not list or #list == 0 then return end
    local ask = table.remove(list, 1)
    local clock = Clock()
    local after = math.max(0, (ask.notBefore or 0) - clock)
    if not ask.again then after = math.max(after, (self._answeredAt or -1e9) + self.ANSWER_GAP - clock) end
    self:WaitToAnswer(ask, after)
end

-- One answer waiting at a time; `after` = seconds to wait first. Another ask goes behind it.
function GH:WaitToAnswer(ask, after)
    local old = self._answer
    local delay = (after or 0) + self:AnswerDelay()
    local fireAt = Clock() + delay
    if old then
        if old.ask.key ~= ask.key then return Later(self, ask) end
        -- (The same ask, now one that may not wait: the answer comes earlier.)
        if fireAt >= old.fireAt then return end
        ask = old.ask
    end
    local wait = { ask = ask, fireAt = fireAt }
    self._answer = wait
    C_Timer.After(delay, function()
        if self._answer ~= wait then return end
        self._answer = nil
        -- (Another answer going out: ours waits for its end, and leaves out what it sent.)
        if self._answering or self:StreamOn() then
            local list = self._later or {}
            self._later = list
            table.insert(list, 1, wait.ask)
            -- (An answer that stops without its end: we go on once its lines stop coming.)
            C_Timer.After(self.REPLAY_WINDOW + 1, function() GH:NextLater() end)
            return
        end
        self:Answer(wait.ask)
    end)
end

-- Somebody holding less than an asker: we ask ourselves, once in a while, unless a guild mate
-- holding what we hold asks first.
function GH:AskForUs()
    local clock = Clock()
    if self._myAsk or self._selfAsk or clock - (self._selfAskAt or -1e9) < self.SELF_ASK_GAP then return end
    local planned = { at = clock }
    self._selfAsk = planned
    C_Timer.After(self:AnswerDelay(), function()
        if self._selfAsk ~= planned then return end
        self._selfAsk = nil
        if self._myAsk then return end
        self._selfAskAt = Clock()
        self:SendAsk(0)
    end)
end

-- An ask heard. We answer only what differs from what the asker holds, and only when we hold
-- something to send; a guild mate asking often is heard once a minute (an answer cut short a few
-- more times).
function GH:OnAsk(from, ask)
    local book = self:Book(false)
    local clock = Clock()
    -- (His newer ask replaces the one of his still waiting here: his digests have moved.)
    local sender = from:lower()
    local list = self._later
    if list then
        for i = #list, 1, -1 do
            if list[i].from == sender then table.remove(list, i) end
        end
    end
    if self._answer and self._answer.ask.from == sender then
        self._answer = nil
        self:NextLater()
    end
    local any, newerDiff, diff = self:Differ(book, ask.since, ask.cut, ask.newer, ask.buckets)
    if not any then
        -- (He holds what we hold: if we meant to ask for something we lack, he just did.)
        if self._selfAsk then
            self._selfAsk, self._selfAskAt = nil, clock
        end
        return
    end
    -- (No book yet: he holds something we lack.)
    if not book then return self:AskForUs() end
    -- (A guild mate's asks: one a minute is answered, a later one after the minute; continuation
    -- asks 14 per half hour.)
    local key = from:lower()
    self._askFrom = self._askFrom or {}
    local seen = self._askFrom[key] or { at = -1e9, again = 0, againAt = -1e9 }
    self._askFrom[key] = seen
    if not self:HasLines(book, ask.since, newerDiff, diff, ask.cut, ask.cursor) then
        -- (The asker holds more than we do.)
        return self:AskForUs()
    end
    -- (A guild list without its offline members cannot judge what counts: we never answer.)
    if self:Roster().partial then return end
    local senderAfter = 0
    if ask.again then
        if clock - seen.againAt > 1800 then seen.again, seen.againAt = 0, clock end
        seen.again = seen.again + 1
        if seen.again > self.AGAIN_MAX then return end
    else
        senderAfter = math.max(0, seen.at + self.ANSWER_GAP - clock)
        if senderAfter == 0 then seen.at = clock end
    end
    ask.notBefore, ask.from, ask.heardAt = clock + senderAfter, key, clock
    if self._answering then return Later(self, ask) end
    local after = senderAfter
    if not ask.again then
        after = math.max(after, (self._answeredAt or -1e9) + self.ANSWER_GAP - clock)
    end
    self:WaitToAnswer(ask, after)
end

-- Somebody announced an answer to an ask: ours to the same ask (waiting, waiting its turn or just
-- begun) is not needed when, part by part, wherever we differ from the asker, the answerer holds
-- what we hold (he sends the same), or he and the asker agree against us while we hold no more
-- notes there than they do (we lack something, or hold another version: we ask for ourselves, and
-- what we hold that they lack goes out with what answers that ask). A part where we hold more
-- notes than both, or where all three differ, keeps our answer.
function GH:OnAnswerHeard(from, st)
    local book = self:Book(false)
    local mine, doubt
    local function covered(ask)
        if not book or not ask or ask.key ~= st.forKey or not ask.buckets then return false end
        if not mine then
            local n, b, nn = self:Digest(book, st.since, st.cut)
            mine = { newer = n, buckets = b, newerN = nn }
        end
        local againstUs = false
        local function ok(m, a, s, more)
            if m == a or s == m then return true end
            if s ~= a or more then return false end
            againstUs = true
            return true
        end
        local newerMore = ask.newerN ~= nil and mine.newerN > ask.newerN
        if not ok(mine.newer, ask.newer, st.newer, newerMore) then return false end
        for i = 1, self.BUCKETS do
            local m, a = mine.buckets[i], ask.buckets[i]
            if not ok(m, a, st.buckets[i], CountDiff(CountOf(m), CountOf(a)) > 0) then return false end
        end
        doubt = doubt or againstUs
        return true
    end
    local wait = self._answer
    if wait and covered(wait.ask) then
        self._answer = nil
        self:NextLater()
    end
    local list = self._later
    if list then
        for i = #list, 1, -1 do
            if covered(list[i]) then table.remove(list, i) end
        end
    end
    local run, me = self._answering, Me()
    if run and me and from:lower() < me:lower() and covered(run.ask) then run.stop = true end
    if doubt then self:AskForUs() end
    local ask = self._myAsk
    if ask and ask.key == st.forKey then
        ask.deadline = math.max(ask.deadline or 0, Clock() + st.n * (self.SEND_GAP + self.SEND_RETRY) + self.REPLAY_WINDOW)
    end
end

-- Lines on the channel since a moment. An asker listens 22 s before asking: a note that went out
-- live, or in an answer announced, less than 20 s before his ask was heard or after it, reached
-- him (an answer whose announce he heard is taken whole), and is not sent to him again. `at` =
-- that moment (the announce of its answer, for a copy).
function GH:Air(line, at)
    local aired = self._aired
    if not aired or (self._airedN or 0) > 6000 then
        aired = {}
        self._aired, self._airedN = aired, 0
    end
    if not aired[line] then self._airedN = self._airedN + 1 end
    aired[line] = at or Clock()
end

-- Notes came in an answer: a check ask a little later (see CHECK_DELAY).
function GH:PlanCheck()
    local clock = Clock()
    if clock - (self._checkFrom or -1e9) > 1800 then self._checkFrom, self._checks = clock, 0 end
    if self._checkDue or (self._checks or 0) >= self.CHECK_MAX then return end
    self._checkDue = clock + self.CHECK_DELAY
end

-- Our answer to `ask` (its mark, its moment, its digests, its name).
function GH:Answer(ask)
    local book = self:Book(false)
    if not book or InInstance() then return end
    local any, newerDiff, diff, myNewer, myBuckets = self:Differ(book, ask.since, ask.cut, ask.newer, ask.buckets)
    local lines, upto = {}, nil
    if any then
        local aired, heard = self._aired, ask.heardAt
        local skip
        if aired and heard then
            heard = heard - self.DIGEST_SETTLE
            skip = function(line) return (aired[line] or -1e9) >= heard end
        end
        lines, upto = self:Lines(book, ask.since, newerDiff, diff, self.ANSWER_MAX_LINES, ask.cut, ask.cursor, skip)
    end
    local n = #lines
    if n == 0 then return self:NextLater() end
    local _, _, myNewerN = self:Digest(book, ask.since, ask.cut)
    local head = Join("A", book.rev or 0, ask.since, n, ask.cut, myNewer, self:EncodeBuckets(myBuckets),
        ask.cursor, ask.key, myNewerN)
    if not self:Send(head) then
        -- (Refused: tried again a little later, a little later each time.)
        ask.tries = (ask.tries or 0) + 1
        if ask.tries < self.HEAD_TRIES then
            C_Timer.After(self.SEND_RETRY * 2 * ask.tries, function()
                if self._answering or self._answer then return Later(self, ask) end
                self:Answer(ask)
            end)
        else
            self:NextLater()
        end
        return
    end
    self._answeredAt = Clock()
    local headAt = Clock()
    local run = { since = ask.since, cursor = ask.cursor, key = ask.key, ask = ask, sent = 0 }
    self._answering = run
    -- (Copies go lowercase: a reader takes them only inside this answer.)
    local plain = {}
    for i = 1, n do
        plain[i] = lines[i]
        lines[i] = lines[i]:sub(1, 1):lower() .. lines[i]:sub(2)
    end
    lines[n + 1] = Join("Z", upto, n)
    local i, tries = 1, 0
    local function done()
        if self._answering == run then self._answering = nil end
        self._answeredAt = Clock()
        if not InInstance() then self:NextLater() end
    end
    local function step()
        if run.stop or InInstance() or i > n + 1 then return done() end
        if self:Send(lines[i]) then
            if plain[i] then self:Air(plain[i], headAt) end
            i, tries, run.sent = i + 1, 0, run.sent + 1
            C_Timer.After(self.SEND_GAP, step)
        else
            tries = tries + 1
            -- (Refused three times: stopped without its "Z", the askers ask once more.)
            if tries >= self.SEND_TRIES then return done() end
            C_Timer.After(self.SEND_RETRY, step)
        end
    end
    C_Timer.After(self.SEND_GAP, step)
end

-- The end of an answer heard whole (its "A", every line, nothing left waiting for the roster).
-- Our mark moves where it ends (a hint for our next ask). When it answered our ask (by its name,
-- even late): what we still hold that the answerer does not goes out once; an answer cut short is
-- followed by one more ask.
function GH:OnAnswerEnd(key, upto, n)
    local st = self._streams and self._streams[key]
    if self._streams then self._streams[key] = nil end
    -- (An answer over: ours waiting its turn may go, a moment later.)
    if self._later and #self._later > 0 then
        C_Timer.After(self.SEND_GAP, function() GH:NextLater() end)
    end
    if not (st and upto and n) then return end
    if st.broken or n ~= st.n or st.heard ~= n then return end
    local book = self:Book(true)
    if not book then return end
    upto = math.min(upto, st.rev)
    -- (Heard whole, and we now hold just what the answerer holds: nothing left to check.)
    if self._checkDue and not self:Differ(book, st.since, st.cut, st.newer, st.buckets) then
        self._checkDue = nil
    end
    local ask = self._myAsk
    if not (ask and ask.key == st.forKey) then
        local last = self._lastAsk
        ask = last and last.key == st.forKey and Clock() - last.at < self.LATE_ANSWER_SEC and not last.done and last or nil
    end
    local ours = ask ~= nil
    -- (A resumed answer brought only what follows its resume point: it moves the mark only for
    -- the one whose earlier answers brought the rest.)
    if st.since <= (tonumber(book.syncRev) or 0) and (not st.cursor or ours) then
        local mark = math.min(upto, Now() - self.SYNC_OVERLAP)
        if mark > (tonumber(book.syncRev) or 0) then book.syncRev = mark end
    end
    if not ours then
        local mine = self._myAsk
        -- (Not while an answer to our own ask is coming.)
        if mine and mine.stale and not mine.reasked and not mine.deadline then
            mine.reasked = true
            C_Timer.After(self.SEND_GAP + (self.Random or math.random)() * 3, function()
                if GH._myAsk ~= mine or mine.deadline then return end
                GH._myAsk = nil
                if GH:SendAsk(mine.rounds, mine.retried, mine.since, mine.cursor) then
                    GH._myAsk.reasked = true
                else
                    GH._missed, GH._missedAt = true, Clock()
                end
            end)
        end
        return
    end
    ask.done = true
    if self._myAsk and self._myAsk.key == ask.key then self._myAsk = nil end
    if upto < st.rev then
        -- (Cut short: one more ask from where it stopped, as long as each answer brings more; past
        -- the rounds allowed, the catch-up asks again a little later.)
        if ask.cursor and upto <= ask.cursor then return self:PlanCheck() end
        if ask.rounds >= self.CONT_ROUNDS then
            self._missed, self._missedAt = true, Clock()
            return
        end
        local rounds, retried, since, bookKey = ask.rounds + 1, ask.retried, ask.since, self:BookKey()
        C_Timer.After(self.SEND_RETRY + (self.Random or math.random)() * 2, function()
            if GH:BookKey() ~= bookKey then return end
            if not GH:SendAsk(rounds, retried, since, upto) then GH._missed, GH._missedAt = true, Clock() end
        end)
        return
    end
    -- (Whole and not cut: if we still differ from what he holds, we hold something he lacks.)
    if not ask.pushed and not self:Roster().partial then
        local any = self:Differ(book, st.since, st.cut, st.newer, st.buckets)
        if any then
            ask.pushed = true
            local enc = self:EncodeBuckets(st.buckets)
            local push = { since = st.since, cut = st.cut, newer = st.newer, buckets = st.buckets,
                key = self.AskKey(st.since, nil, st.newer, enc), again = true }
            -- (Busy answering: it goes after.)
            if self._answering or self._answer then return Later(self, push) end
            self:Answer(push)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Receiving
-- ---------------------------------------------------------------------------

-- Guild mates online who run Overlord: ourselves, and those heard within the hour on this prefix
-- or on the guild lane. Walks those names, never the whole roster; kept 10 s like the roster, so
-- even hundreds of them cost one walk and one sort every 10 s, not every repaint.
function GH:OverlordOnline()
    local roster = self:Roster()
    local cached = self._overlordOnline
    if cached and cached.gen == roster.gen and Clock() - cached.at < self.ROSTER_GAP then return cached.list end
    local seen, out = {}, {}
    local function add(name)
        local short = ShortName(name)
        local key = short and short:lower()
        if not key or seen[key] then return end
        seen[key] = true
        local m = roster.byName[key]
        if m and m.online then out[#out + 1] = m end
    end
    add(Me())
    local now = Now()
    for key, at in pairs(self.heardAt or {}) do
        if now - at < self.HEARD_SEC then add(key) else self.heardAt[key] = nil end
    end
    local lane = Overlord.GuildLane
    if lane and type(lane.peers) == "table" and lane.IsGuildMate then
        for key in pairs(lane.peers) do
            if type(key) == "string" and not seen[key] then
                local ok, yes = pcall(lane.IsGuildMate, lane, key)
                if ok and yes then add(key) end
            end
        end
    end
    table.sort(out, function(a, b)
        if (a.rankIndex or 99) ~= (b.rankIndex or 99) then return (a.rankIndex or 99) < (b.rankIndex or 99) end
        return a.name < b.name
    end)
    self._overlordOnline = { at = Clock(), gen = roster.gen, list = out }
    return out
end

function GH:OnMessage(text, channel, sender)
    if channel ~= "GUILD" or type(text) ~= "string" or not Readable(text) then return end
    local from = ShortName(sender)
    if not from then return end
    local me = Me()
    if me and from:lower() == me:lower() then return end
    -- (A guild mate heard on this prefix runs Overlord: the window shows their face.)
    self.heardAt = self.heardAt or {}
    -- (Somebody new: the window's list of Overlord users is made again at its next paint.)
    if not self.heardAt[from:lower()] then
        self._overlordOnline = nil
        local ui = Overlord.GuildHallUI
        if ui and ui.MarkDirty then ui:MarkDirty(false) end
    end
    self.heardAt[from:lower()] = Now()
    local f = Split(text)
    local kind = f[1]
    local key = from:lower()
    self._streams = self._streams or {}
    if type(kind) == "string" and #kind == 1 and ("OEWRKC"):find(kind, 1, true) then self:Air(text) end
    if kind == "Q" then
        local since, cut, newer, cursor = Int(f[2]), Int(f[3]), Int(f[4]), Int(f[7])
        local buckets = self:DecodeBuckets(f[6])
        if not (since and cut and newer and buckets) or cut > Now() + 300 or cut < Now() - 1800 then return end
        self:OnAsk(from, { since = since, cut = cut, newer = newer, again = f[5] == "1", buckets = buckets,
            cursor = cursor, key = self.AskKey(since, cursor, newer, f[6]), newerN = Int(f[8]) })
        return
    elseif kind == "A" then
        local rev, since, n, cut, newer = Int(f[2]), Int(f[3]), Int(f[4]), Int(f[5]), Int(f[6])
        local buckets = self:DecodeBuckets(f[7])
        if not (rev and since and n and cut and newer and buckets) then return end
        -- (The moment is the ask's: an answer that waited its turn may come a while after it.)
        if rev > Now() + 300 or cut > Now() + 300 or cut < Now() - 1800 or n < 1 or n > self.ANSWER_MAX_LINES then return end
        local st = { since = since, n = n, heard = 0, rev = rev, last = Clock(), started = Clock(), cut = cut, newer = newer,
            buckets = buckets, cursor = Int(f[8]), forKey = f[9], newerN = Int(f[10]) }
        self._streams[key] = st
        self:OnAnswerHeard(from, st)
        return
    elseif kind == "Z" then
        self:OnAnswerEnd(key, Int(f[2]), Int(f[3]))
        return
    end
    -- A copy (lowercase) is read only inside its sender's answer, as many as he announced; a live
    -- note (uppercase) is always signed by its sender.
    local reader, copyOf = from, nil
    local upper = type(kind) == "string" and kind:upper() or nil
    if kind ~= upper then
        local st = self._streams[key]
        if not st or st.heard >= st.n or Clock() - st.last > self.REPLAY_WINDOW then
            self._streams[key] = nil
            return
        end
        st.heard, st.last = st.heard + 1, Clock()
        f[1], reader = upper, nil
        copyOf = st
        self:Air(upper .. text:sub(2), st.started)
    end
    -- (The roster not read yet at login: the note waits for it, and the answer it came in no
    -- longer counts as heard whole.)
    if self:Roster().size == 0 then
        local st = reader == nil and self._streams[key]
        if st then st.broken = true end
        local q = self._pending or {}
        self._pending = q
        if #q < self.PENDING_MAX then
            q[#q + 1] = { f = f, from = reader }
        else
            self._missed, self._missedAt = true, Clock()
        end
        if #q == 1 and C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
        return
    end
    local ok, why = self:Read(f, reader)
    if ok then
        self:Changed()
        -- (A copy from an answer to somebody else changed our book: our ask waiting somewhere is
        -- out of date, and is made again once that answer ends.)
        local mine = self._myAsk
        if copyOf and mine and copyOf.forKey ~= mine.key then mine.stale = true end
        if copyOf then self:PlanCheck() end
    elseif why == "roster" then
        -- (A writer our roster does not know yet, a promotion or a newcomer: read again once the
        -- game sends the roster, within 90 s.)
        local wait = self._rosterWait or {}
        self._rosterWait = wait
        if #wait < self.ROSTER_WAIT_MAX then
            wait[#wait + 1] = { f = f, from = reader, at = Clock() }
        else
            self._missed, self._missedAt = true, Clock()
        end
        local clock = Clock()
        if clock - (self._rosterAskAt or -1e9) >= self.ROSTER_GAP and C_GuildInfo and C_GuildInfo.GuildRoster then
            self._rosterAskAt = clock
            pcall(C_GuildInfo.GuildRoster)
        end
    end
end

function GH:DrainRosterWait()
    local wait = self._rosterWait
    if not wait or InInstance() then return end
    self._rosterWait = nil
    local clock, changed, keep = Clock(), false, {}
    for _, p in ipairs(wait) do
        local ok, why = self:Read(p.f, p.from)
        if ok then
            changed = true
        elseif why == "roster" then
            if clock - p.at < self.ROSTER_WAIT_SEC then
                keep[#keep + 1] = p
            else
                -- (Still unknown after 90 s: asked again later, from the book of whoever holds it.)
                self:PlanCheck()
            end
        end
    end
    if #keep > 0 then self._rosterWait = keep end
    if changed then self:Changed() end
end

function GH:DrainPending()
    local q = self._pending
    if not q or InInstance() or self:Roster().size == 0 then return end
    self._pending = nil
    local changed = false
    for _, p in ipairs(q) do
        local ok, why = self:Read(p.f, p.from)
        if ok then
            changed = true
        elseif why == "roster" then
            local wait = self._rosterWait or {}
            self._rosterWait = wait
            if #wait < self.ROSTER_WAIT_MAX then wait[#wait + 1] = { f = p.f, from = p.from, at = Clock() } end
        end
    end
    if changed then self:Changed() end
end

-- The window repaints once for a burst of notes.
function GH:Changed()
    local ui = Overlord.GuildHallUI
    if ui and ui.MarkDirty then
        ui:MarkDirty()
    elseif ui and ui.Refresh then
        ui:Refresh()
    end
end

-- ---------------------------------------------------------------------------
-- Our own notes (the window's buttons)
-- ---------------------------------------------------------------------------

-- (Me is defined above, with the answer.)

-- A fresh stamp: never older than the book (two notes in the same second keep their order).
function GH:Stamp(book)
    return math.max(Now(), (tonumber(book.rev) or 0) + 1)
end

-- Our own note sent; refused (an instance, the campaign hold, the server's pace), it is sent again
-- later from the book as it then stands (see ResendOwn).
function GH:SendOwn(key, line)
    local book = self:Book(false)
    if line and self:Send(line) then
        if book and book.unsent then book.unsent[key] = nil end
        self:Air(line)
        return true
    end
    -- (Kept in the saved book: a /reload or a logout does not lose it.)
    if book then
        book.unsent = book.unsent or {}
        book.unsent[key] = true
    end
    return false
end

function GH:OwnLine(book, key, me)
    local low = me:lower()
    local function mine(n) return n and (n.author or ""):lower() == low end
    if key == "O" then return mine(book.order) and self.OrderLine(book.order) or nil end
    if key == "W" then return mine(book.war) and self.WarLine(book.war) or nil end
    if key == "C" then return mine(book.challenge) and self.ChallengeLine(book.challenge) or nil end
    if key == "K" then
        local w, k = book.war, book.warKills[low]
        return w and (w.enemy or "") ~= "" and k and self.KillsLine(w.since, k) or nil
    end
    local kind, id = key:sub(1, 1), key:sub(2)
    local e = book.events[id]
    if kind == "E" then return mine(e) and self.EventLine(id, e) or nil end
    local r = e and (e.start or 0) > 0 and book.rsvp[id] and book.rsvp[id][low]
    return r and self.RsvpLine(id, r) or nil
end

-- Two of our refused notes at most per 30 s tick, once out of instances and the hold.
function GH:ResendOwn()
    local book, me = self:Book(false), Me()
    local u = book and book.unsent
    if not u or not next(u) or InInstance() or Overlord.RulesetHold then return end
    if not me then return end
    local done = 0
    for key in pairs(u) do
        if done >= 2 then break end
        local line = self:OwnLine(book, key, me)
        if not line then
            u[key] = nil
        elseif self:Send(line) then
            self:Air(line)
            u[key] = nil
            done = done + 1
        else
            break
        end
    end
end

function GH:SetOrder(text, hours)
    local book, me = self:Book(true), Me()
    if not (book and me and self:CanEdit()) then return false end
    text = self.Clean(text, self.ORDER_MAX)
    hours = math.max(1, math.min(self.ORDER_HOURS_MAX, math.floor(tonumber(hours) or 24)))
    local at = self:Stamp(book)
    local untilAt = text ~= "" and Now() + hours * 3600 or 0
    self:ApplyOrder(book, at, me, untilAt, text)
    self:SendOwn("O", self.OrderLine(book.order))
    self:Changed()
    return true
end

function GH:NewEventId()
    local r = math.floor(((self.Random or math.random)()) * 4096) % 4096
    -- (A counter too: two musters written in the same second never share an id.)
    self._idCount = ((self._idCount or 0) + 1) % 256
    return string.format("%x%03x%02x", Now(), r, self._idCount)
end

function GH:SaveEvent(id, start, title, place, note)
    local book, me = self:Book(true), Me()
    if not (book and me and self:CanEdit()) then return false end
    title = self.Clean(title, self.TITLE_MAX)
    start = math.floor(tonumber(start) or 0)
    if title == "" or start <= Now() - self.LIVE_SEC or start > Now() + self.EVENT_AHEAD_MAX then return false end
    local old = id and book.events[id]
    if not (old and (old.start or 0) > 0) then
        -- (A full calendar takes no new muster: one must go first.)
        local live = 0
        for _, e in pairs(book.events) do if (e.start or 0) > 0 then live = live + 1 end end
        if live >= self.MAX_EVENTS then return false end
    end
    id = id or self:NewEventId()
    local at = self:Stamp(book)
    -- (The last officer to write it is the one who called it.)
    self:ApplyEvent(book, id, at, me, start, title, self.Clean(place, self.PLACE_MAX), self.Clean(note, self.NOTE_MAX))
    if not book.events[id] then return false end
    self:SendOwn("E" .. id, self.EventLine(id, book.events[id]))
    self:Changed()
    return id
end

function GH:DeleteEvent(id)
    local book, me = self:Book(false), Me()
    if not (book and me and self:CanEdit() and book.events[id]) then return false end
    local at = self:Stamp(book)
    self:ApplyEvent(book, id, at, me, 0, "", "", "")
    if book.events[id] then self:SendOwn("E" .. id, self.EventLine(id, book.events[id])) end
    self:Changed()
    return true
end

function GH:SetGoing(id, going)
    local book, me = self:Book(false), Me()
    if not (book and me and book.events[id] and (book.events[id].start or 0) > 0) then return false end
    local clock = Clock()
    self._rsvpAt = self._rsvpAt or {}
    if clock - (self._rsvpAt[id] or -1e9) < self.RSVP_GAP then return false end
    self._rsvpAt[id] = clock
    local at = self:Stamp(book)
    self:ApplyRsvp(book, id, at, me, going and true or false)
    self:SendOwn("R" .. id, self.RsvpLine(id, book.rsvp[id][me:lower()]))
    self:Changed()
    return true
end

function GH:IsGoing(book, id, name)
    local list = book and book.rsvp[id]
    local r = list and name and list[name:lower()]
    return r ~= nil and r.going == true and self:Counts(r, "R")
end

-- The war in force, when its declaring officer is still in the guild.
function GH:ActiveWar(book)
    local w = book and book.war
    if not w or (w.enemy or "") == "" or not self:Counts(w, "W") then return nil end
    return w
end

function GH:DeclareWar(enemy)
    local book, me = self:Book(true), Me()
    if not (book and me and self:CanEdit()) then return false end
    enemy = self.Clean(enemy, self.ENEMY_MAX)
    local at = self:Stamp(book)
    local faction = ""
    if enemy ~= "" then faction = Overlord.PlayerFaction == "Alliance" and "Horde" or "Alliance" end
    self:ApplyWar(book, at, me, enemy ~= "" and Now() or 0, enemy, faction)
    self:SendOwn("W", self.WarLine(book.war))
    self:Changed()
    return true
end

function GH:SetChallenge(goal)
    local book, me = self:Book(true), Me()
    if not (book and me and self:CanEdit()) then return false end
    goal = math.max(0, math.min(1000000, math.floor(tonumber(goal) or 0)))
    local week = Overlord.GetLastResetTimestamp and Overlord:GetLastResetTimestamp() or 0
    local at = self:Stamp(book)
    self:ApplyChallenge(book, at, me, week, goal)
    self:SendOwn("C", self.ChallengeLine(book.challenge))
    self:Changed()
    return true
end

-- ---------------------------------------------------------------------------
-- The war score: our own killing blows on the enemy guild's members
-- ---------------------------------------------------------------------------

local function VictimGuild(victimName, victimGUID)
    if victimGUID and UnitGUID then
        local units = { "target", "mouseover" }
        for _, unit in ipairs(units) do
            local ok, g = pcall(UnitGUID, unit)
            if ok and g and Readable(g) and g == victimGUID then
                local guild = Overlord.SafeGetGuildInfo and Overlord:SafeGetGuildInfo(unit)
                if guild and guild ~= "" then return guild end
            end
        end
        for i = 1, 40 do
            local unit = "nameplate" .. i
            local okE, exists = pcall(UnitExists, unit)
            if okE and exists then
                local ok, g = pcall(UnitGUID, unit)
                if ok and g and Readable(g) and g == victimGUID then
                    local guild = Overlord.SafeGetGuildInfo and Overlord:SafeGetGuildInfo(unit)
                    if guild and guild ~= "" then return guild end
                    break
                end
            end
        end
    end
    local lb = Overlord.Leaderboard
    local info = lb and lb.playerInfo and victimName and lb.playerInfo[victimName]
    return info and type(info.guild) == "string" and info.guild or nil
end

function GH:NoteOwnBlow(victimName, victimGUID)
    if InInstance() then return end
    local book = self:Book(false)
    local w = book and book.war
    if not w or (w.enemy or "") == "" then return end
    local guild = VictimGuild(victimName, victimGUID)
    if not guild or guild:lower() ~= w.enemy:lower() then return end
    local me = Me()
    if not me then return end
    local key = me:lower()
    local old = book.warKills[key]
    local at = self:Stamp(book)
    self:ApplyWarKills(book, w.since, me, (old and old.count or 0) + 1, at)
    self:Changed()
    -- (A fight's blows leave together, a few seconds later.)
    if not self._killFlush then
        self._killFlush = true
        C_Timer.After(self.KILL_FLUSH, function()
            self._killFlush = nil
            local b = self:Book(false)
            local war = b and b.war
            local k = war and b.warKills[key]
            if k then self:SendOwn("K", self.KillsLine(war.since, k)) end
        end)
    end
end

function GH:WarScore(book)
    local total = 0
    for _, k in pairs(book and book.warKills or {}) do
        if self:Counts(k, "K") then total = total + (tonumber(k.count) or 0) end
    end
    return total
end

-- ---------------------------------------------------------------------------
-- What the window shows
-- ---------------------------------------------------------------------------

-- Musters still to come or under way, the soonest first.
function GH:Upcoming(book, now)
    now = now or Now()
    local list = {}
    for id, e in pairs(book and book.events or {}) do
        if (e.start or 0) > 0 and e.start + self.LIVE_SEC > now and self:Counts(e, "E") then
            list[#list + 1] = { id = id, e = e }
        end
    end
    table.sort(list, function(a, b)
        if a.e.start ~= b.e.start then return a.e.start < b.e.start end
        return a.id < b.id
    end)
    return list
end

function GH:Going(book, id)
    local out = {}
    for _, r in pairs(book and book.rsvp[id] or {}) do
        if r.going and self:Counts(r, "R") then out[#out + 1] = r.name end
    end
    table.sort(out)
    return out
end

function GH:ActiveOrder(book, now)
    local o = book and book.order
    if not o or (o.text or "") == "" or (tonumber(o.untilAt) or 0) <= (now or Now()) or not self:Counts(o, "O") then return nil end
    return o
end

function GH:ActiveChallenge(book)
    local c = book and book.challenge
    local week = Overlord.GetLastResetTimestamp and Overlord:GetLastResetTimestamp() or 0
    if not c or (tonumber(c.goal) or 0) <= 0 or (tonumber(c.week) or 0) ~= week or not self:Counts(c, "C") then return nil end
    return c
end

-- ---------------------------------------------------------------------------
-- The reminder
-- ---------------------------------------------------------------------------

function GH:CheckReminders()
    if InInstance() then return end
    local book = self:Book(false)
    local me = Me()
    if not (book and me) then return end
    local now = Now()
    self._reminded = self._reminded or {}
    for _, item in ipairs(self:Upcoming(book, now)) do
        local e, id = item.e, item.id
        local left = e.start - now
        if left > 0 and left <= self.REMIND_SEC and not self._reminded[id .. ":" .. e.start]
            and self:IsGoing(book, id, me) then
            self._reminded[id .. ":" .. e.start] = true
            local T = self.T or function(k) return k end
            local line = string.format(T("GH_REMIND"), e.title, math.max(1, math.floor(left / 60 + 0.5)))
            if (e.place or "") ~= "" then line = line .. " (" .. e.place .. ")" end
            if Overlord.PrintNotification then Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. line) end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

function GH:OnInstanceSuspend()
    -- (Answers heard in part no longer count; ours waiting is dropped.)
    self._answer, self._later, self._streams, self._selfAsk = nil, nil, nil, nil
end

function GH:OnInstanceResume()
    self._hearSince = Clock()
    self:CheckReminders()
end

-- (Every 30 s: the login ask if it could not leave; our refused notes; one more ask after an answer
-- that stopped; one ask after notes went by unread in an instance or the campaign hold.)
function GH:CatchUp()
    if InInstance() or Overlord.RulesetHold or not self:GuildName() then return end
    if self._askedGuild ~= self:BookKey() then
        self:AskOnce()
        return
    end
    self:ResendOwn()
    if not self:StreamOn() then self:NextLater() end
    if self._rosterWait then
        self:Roster(true)
        self:DrainRosterWait()
    end
    local clock = Clock()
    local ask = self._myAsk
    if ask then
        if ask.deadline and clock > ask.deadline then
            -- (An answer that stopped: one more ask; another that stops, the catch-up a little later,
            -- three times a session at most.)
            self._myAsk = nil
            if not ask.retried then
                if not self:SendAsk(ask.rounds, true, ask.since, ask.cursor) then self._missed, self._missedAt = true, clock end
            elseif (self._stopAsks or 0) < 3 then
                self._stopAsks = (self._stopAsks or 0) + 1
                self._missed, self._missedAt = true, clock
            end
        elseif not ask.deadline and clock - ask.at > self.ASK_QUIET then
            self._myAsk = nil
        end
        return
    end
    if self._missed and clock >= (self._missedAt or 0) + self.ASK_DELAY then
        if self:SendAsk(0) then self._missed = nil end
    elseif self._checkDue and clock >= self._checkDue and not self:StreamOn() then
        if self:SendAsk(0) then
            self._checkDue, self._checks = nil, (self._checks or 0) + 1
        end
    end
end

function GH:OnEvent(event, ...)
    if event == "CHAT_MSG_ADDON" then
        local prefix = ...
        if canaccessvalue and not canaccessvalue(prefix) then return end
        if prefix ~= self.PREFIX then return end
        if InInstance() or Overlord.RulesetHold then
            -- (Unread: asked again once we are out, see CatchUp.)
            local _, text = ...
            if type(text) == "string" and Readable(text) and text:sub(1, 1) ~= "Q" then
                self._missed, self._missedAt = true, Clock()
            end
            return
        end
        local _, text, channel, sender = ...
        local ok, err = pcall(self.OnMessage, self, text, channel, sender)
        if not ok then
            self.messageErrors = (self.messageErrors or 0) + 1
            self.lastMessageError = tostring(err)
        end
    elseif event == "GUILD_ROSTER_UPDATE" then
        -- (The window's own 2 s ticker repaints; the roster is read again only when somebody reads it.)
        self:MarkRosterDirty()
        if self._pending then self:DrainPending() end
        if self._rosterWait then
            self:Roster(true)
            self:DrainRosterWait()
        end
    elseif event == "PLAYER_GUILD_UPDATE" then
        self:MarkRosterDirty()
        -- (Joined a guild: its book is asked for once, nothing of the old one carried over.)
        local bookKey = self:BookKey()
        if self:GuildName() and bookKey and self._askedGuild ~= bookKey then
            if self._answering then self._answering.stop = true end
            self._answer, self._later, self._streams, self._myAsk, self._selfAsk = nil, nil, nil, nil, nil
            self._pending, self._missed, self._askFrom, self._lastAsk, self._rosterWait = nil, nil, nil, nil, nil
            self._hearSince = Clock()
            self._asked = nil
            C_Timer.After(self.ASK_DELAY, function() GH:AskOnce() end)
        end
    end
end

function GH:AskOnce()
    local key = self:BookKey()
    if not key or self._askedGuild == key or InInstance() then return end
    if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
    self._asked = nil
    self:Ask()
    if self._asked then self._askedGuild = key end
end

function GH:Initialize()
    if self.initialized or not CreateFrame then return end
    self.initialized = true
    self._hearSince = Clock()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(self.PREFIX)
    end
    self.T = Overlord.GuildHallUI and Overlord.GuildHallUI.T or self.T
    self:MarkRosterDirty()
    local frame = CreateFrame("Frame")
    self.frame = frame
    frame:RegisterEvent("CHAT_MSG_ADDON")
    frame:RegisterEvent("GUILD_ROSTER_UPDATE")
    frame:RegisterEvent("PLAYER_GUILD_UPDATE")
    frame:SetScript("OnEvent", function(_, event, ...) GH:OnEvent(event, ...) end)
    pcall(self.PruneBooks, self)
    if C_Timer then
        C_Timer.After(self.ASK_DELAY, function() GH:AskOnce() end)
        if C_Timer.NewTicker then
            self._ticker = C_Timer.NewTicker(30, function()
                GH:CheckReminders()
                GH:CatchUp()
            end)
        end
    end
end

if CreateFrame then
    local boot = CreateFrame("Frame")
    boot:RegisterEvent("PLAYER_LOGIN")
    boot:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        GH:Initialize()
    end)
end

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["GuildHall.lua"] = function() return { GH = GH } end
