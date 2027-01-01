-- City leaders slain (Thrall, Bolvar...): every guild seen fighting the leader gets the kill, whatever
-- its size. Shown in the War Room (the eight leaders, this week), beside the Gurubashi Arena in the
-- ranking, and in a guild's tooltip there; not part of the guild rating, no capture, no victory.
-- While a city is besieged (Campaign.lua), the death of its main leader is also told to the whole
-- ruleset (TellFallen, Announce). Nothing waits for it: the siege ends by the clock.
--
-- What is shared is a SET of full guild names per kill; two sets of one kill are joined (Join): no main
-- guild, no count, no order of arrival. Every client of the killers' side tells every guild it saw,
-- whatever its own; silence is per name ("somebody said that guild"), never "somebody spoke".
-- Wire:
--   BC  2:<pool>:<leader>:<ts>:<0|1>:<guild>,<guild>...     1: players without a guild fought too
-- sent in turn with the kills; the catch-up is the map request's (SR: RecentMark, Append) for six
-- hours, then board "F" of SideBoards.lua.
--
-- Who fought, outdoors in the enemy capital only, once a second: on the leader's threat list, or his
-- target; then, out of combat, the game's damage meter. A client the game tells nothing names its
-- group mates in combat near a leader in combat. The proofs are dated, saved, and used for a death
-- dated inside their siege (or the 15 minutes before it).
Overlord = Overlord or {}
local CB = Overlord.CityBosses or {}
Overlord.CityBosses = CB
local SB = Overlord.SideBoards
local B36 = Overlord.Campaign.B36

-- side: the capital's own faction. maps: the city map, Classic number then Retail's. main: the one to
-- slay when his city is besieged at the end of a front line.
CB.LIST = {
    { id = 1748,  key = "BOLVAR",      side = "Alliance", maps = { 1453, 84 }, main = true },
    { id = 2784,  key = "MAGNI",       side = "Alliance", maps = { 1455, 87 }, main = true },
    { id = 7937,  key = "MEKKATORQUE", side = "Alliance", maps = { 1455, 87 } },
    { id = 7999,  key = "TYRANDE",     side = "Alliance", maps = { 1457, 89 }, main = true },
    { id = 4949,  key = "THRALL",      side = "Horde",    maps = { 1454, 85 }, main = true },
    { id = 10540, key = "VOLJIN",      side = "Horde",    maps = { 1454, 85 } },
    { id = 3057,  key = "CAIRNE",      side = "Horde",    maps = { 1456, 88 } },
    { id = 10181, key = "SYLVANAS",    side = "Horde",    maps = { 1458, 90, 998 }, main = true },
}
-- The painted head of each, the same in every window. (Bolvar and Vol'jin have none: a man and a troll.)
local HEADS = "Interface\\Icons\\Achievement_"
CB.HEADS = { BOLVAR = HEADS .. "Character_Human_Male", MAGNI = HEADS .. "Leader_King_Magni_Bronzebeard",
    MEKKATORQUE = HEADS .. "Boss_Zuldazar_Mekkatorque", TYRANDE = HEADS .. "Leader_Tyrande_Whisperwind",
    THRALL = HEADS .. "Leader_ Thrall", VOLJIN = HEADS .. "Character_Troll_Male",
    CAIRNE = HEADS .. "Leader_Cairne Bloodhoof", SYLVANAS = HEADS .. "Leader_Sylvanas" }
CB.byId, CB.sideByMap, CB.mainByMap = {}, {}, {}
for _, boss in ipairs(CB.LIST) do
    CB.byId[boss.id] = boss
    for _, map in ipairs(boss.maps) do
        CB.sideByMap[map] = boss.side
        if boss.main then CB.mainByMap[map] = boss end
    end
end

-- SLOT: the deaths of one leader in one quarter of an hour are one row. NAMES_MAX, FALLS_MAX: of a kill
-- and of a week. PIECE_BYTES: of a row's text in one message. RECENT_SEC: told by the map request.
CB.SLOT, CB.NAMES_MAX, CB.FALLS_MAX, CB.PIECE_BYTES, CB.RECENT_SEC = 900, 200, 300, 200, 21600
CB.NAME_BYTES = 96
CB.ANSWER_PIECES = 40
-- A leader seen alive this long ago at most, then dead: the death is new. And the same death seen twice.
CB.SEEN_SEC, CB.SAME_SEC = 30, 30
-- A player proven is asked again after that; a proof still counts that long after the death; kept so
-- long (a whole siege and a quarter of an hour).
CB.PROOF_GAP, CB.AFTER_SEC, CB.PROOF_KEPT = 20, 30, 4500
-- A player near us read without a guild that long has none.
CB.LOOSE_SEC = 3
CB.GROUP_EVERY, CB.METER_EVERY, CB.METER_SEC = 10, 3, 600
-- The word of each: after TURN_BASE, one member of the raid list after the other; once more later; and
-- again that much later when the relay did not take it.
CB.TURN_BASE, CB.TURN_SEC, CB.AGAIN_SEC, CB.REFUSED_SEC = 2, 0.7, 45, 15
-- (Tries made for contacts that are not back yet: some four minutes, then it is said anyway.)
CB.ALONE_TRIES = 8
-- The leader of a besieged city told to everybody (TV): from one member of the raid list to the next,
-- the longest wait, and the second telling.
CB.FALLEN_TURN_SEC, CB.FALLEN_TURN_MAX = 0.5, 8
-- The list in the chat: after the death, at most; the names that come later; nothing of an older death.
CB.LIST_SEC, CB.LIST_MAX, CB.LATE_SEC, CB.LATE_LINES, CB.CHAT_SEC, CB.LINE_BYTES = 75, 120, 60, 6, 7200, 200
-- true: the kills outside a siege, and of the lesser leaders, are announced to everybody too.
CB.ANNOUNCE_ALWAYS = false
CB.stats = { refused = {}, evicted = 0, trimmed = 0, hidden = 0, deaths = 0, seen = 0, plain = 0, secret = 0,
    p1 = 0, p2 = 0, p3 = 0, meterRead = 0, meterSecret = 0, meterEmpty = 0, near = 0, unread = 0 }

-- What is forgotten with the session.
--   talk: per death, what was heard and what we still have to say. fell: when we saw each leader die.
--   seen: leaders alive, by GUID. sight: when each was last seen. proven, near: players, by GUID.
--   guilds: of our group mates, by name (for the meter). done, dates: meter sessions read.
local function NewSession()
    return { talk = {}, fell = {}, news = {}, seen = {}, sight = {}, proven = {}, near = {},
        guilds = {}, done = {}, dates = {} }
end
CB.session = NewSession()

local function T(key, fallback)
    local L = Overlord.L
    return (L and L[key]) or fallback
end

function CB:Name(id)
    local boss = self.byId[id]
    return boss and T("CITYBOSS_" .. boss.key, boss.key) or tostring(id)
end

-- Of a city, by its map: its main leader, his name, and the city's own name (given by the game).
function CB:LeaderOf(map) return self.mainByMap[map] end
function CB:LeaderName(map)
    local boss = self:LeaderOf(map)
    return boss and self:Name(boss.id) or ""
end
function CB:CityName(map)
    local boss = self:LeaderOf(map)
    for _, id in ipairs(boss and boss.maps or {}) do
        local ok, info = pcall(C_Map.GetMapInfo, id)
        if ok and info and info.name and info.name ~= "" then return info.name end
    end
    return self:LeaderName(map)
end

local function WeekStart()
    local lb = Overlord.Leaderboard
    return math.floor(tonumber(lb and lb.GetCurrentCampaignStart and lb:GetCurrentCampaignStart()) or 0)
end

local function KillersOf(boss) return boss.side == "Alliance" and "Horde" or "Alliance" end

-- A guild name whole, as the game gives it ("" when it is not one fit for a message). Not the ranking's
-- SanitizeGuildName: that one may cut a long name in another alphabet in half.
function CB:CleanGuild(guild)
    if type(guild) ~= "string" or guild:find("[|=:,;%c]") then return "" end
    guild = guild:match("^%s*(.-)%s*$")
    return #guild <= self.NAME_BYTES and guild or ""
end

-- Ours; "": none; nil: not known yet.
local function OwnGuild()
    local guild = Overlord.GetLocalGuildIdentity and Overlord:GetLocalGuildIdentity() or nil
    if guild == nil or guild == "" then return guild end
    guild = CB:CleanGuild(guild)
    return guild ~= "" and guild or nil
end

function CB:Refused(why)
    self.stats.refused[why] = (self.stats.refused[why] or 0) + 1
    return false, why
end

-- ---------------------------------------------------------------- the week's kills

CB.SLOT, CB.NAMES_MAX, CB.FALLS_MAX, CB.PIECE_BYTES, CB.RECENT_SEC = 900, 200, 300, 200, 21600
local function Slot(ts) return math.floor(ts / CB.SLOT) end
local function ByName(a, b) -- a to z, by bytes: the same on every client
    local x, y = a:lower(), b:lower()
    if x ~= y then return x < y end
    return a < b
end
-- What a full table gives up is chosen by its content, never by the order of arrival.
local function ByHash(a, b)
    local x, y = SB.Hash(a), SB.Hash(b)
    if x ~= y then return x < y end
    return a < b
end
local function Newest(a, b) -- keys "<slot>.<leader>"
    local x, y = tonumber(a:match("^%d+")), tonumber(b:match("^%d+"))
    if x ~= y then return x > y end
    return a < b
end
local function Trim(set, most, before)
    local list = {}
    for key in pairs(set) do list[#list + 1] = key end
    if #list <= most then return 0 end
    table.sort(list, before)
    for i = most + 1, #list do set[list[i]] = nil end
    return #list - most
end
-- THE ONLY WAY IN: a death joined to what we hold (union of the names, earliest date, `un` stays true).
-- names[name]: 1 known, 2 printed in our chat (never sent). Returns its row, and whether it taught something.
local written = setmetatable({}, { __mode = "k" }) -- (Written, below: a row's texts, kept until it changes)
function CB:Join(s, boss, ts, un, names)
    local key, news = Slot(ts) .. "." .. boss, false
    local row = s.falls[key]
    if not row then
        row, news = { boss = boss, ts = ts, names = {} }, true
        s.falls[key] = row
        self.stats.evicted = self.stats.evicted + Trim(s.falls, self.FALLS_MAX, Newest)
    end
    if ts < row.ts then row.ts, news = ts, true end
    if un and not row.un then row.un, news = true, true end
    for _, name in ipairs(names) do
        if not row.names[name] then row.names[name], news = 1, true end
    end
    if news then
        written[row] = nil
        self.stats.trimmed = self.stats.trimmed + Trim(row.names, self.NAMES_MAX, ByHash)
    end
    return row, news
end
-- A row as text, in as many pieces as needed: "<leader>:<ts>:<0|1>:<name>,<name>..."; a name is never cut.
-- only: just the pieces that hold one of these names.
function CB:Pieces(row, only)
    local all, out, head = {}, {}, row.boss .. ":" .. row.ts .. ":" .. (row.un and 1 or 0) .. ":"
    for name in pairs(row.names) do all[#all + 1] = name end
    table.sort(all, ByName)
    local text, wanted = head, only == nil
    for _, name in ipairs(all) do
        if #text > #head and #text + 1 + #name > self.PIECE_BYTES then
            if wanted then out[#out + 1] = text end
            text, wanted = head, only == nil
        end
        text = text .. (#text > #head and "," or "") .. name
        wanted = wanted or only[name] ~= nil
    end
    if wanted then out[#out + 1] = text end
    return out
end
-- Five characters for the deaths since `from`: same text, same lists. "": none.
-- (Mix: two sets of look-alike names never share a sum.)
local function Mix(text)
    local h = SB.Hash(text)
    return (h % 65521) * (h % 65519)
end
-- A row's names (a to z), pieces and share of the mark. Written once and kept until the row changes: a
-- week of sieges holds thousands of names, and one more death must not write them all again.
local function Written(key, row)
    local w = written[row]
    if not w then
        local names, sum = {}, Mix(key .. ":" .. row.ts .. (row.un and ":1" or ":0"))
        for name in pairs(row.names) do
            names[#names + 1], sum = name, sum + Mix(key .. ":" .. name)
        end
        table.sort(names, ByName)
        w = { names = names, sum = sum, pieces = CB:Pieces(row) }
        written[row] = w
    end
    return w
end
function CB:Mark(s, from)
    local sum, any, slot = 0, false, Slot(from)
    for key, row in pairs(s.falls) do
        if Slot(row.ts) >= slot then any, sum = true, sum + Written(key, row).sum end
    end
    return any and B36(sum % 60466176, 5) or ""
end
-- What is shown, newest first. Two rows of one leader dated less than SLOT apart are one kill, told on both
-- sides of a slot's edge. A function of the rows alone.
function CB:Kills(s)
    local rows, out, open, newest = {}, {}, {}, {}
    for _, row in pairs(s.falls) do rows[#rows + 1] = row end
    table.sort(rows, function(a, b) if a.ts ~= b.ts then return a.ts < b.ts end return a.boss < b.boss end)
    for _, row in ipairs(rows) do
        local kill = open[row.boss]
        if not kill or row.ts - kill.ts >= self.SLOT then
            kill = { boss = row.boss, ts = row.ts, rows = {} }
            open[row.boss] = kill
            newest[#newest + 1] = kill
        end
        kill.un, kill.rows[#kill.rows + 1] = kill.un or row.un, row
    end
    for i = #newest, 1, -1 do
        local kill = newest[i]
        out[#out + 1] = kill
        -- (Most kills are one row: its list as it is, never changed by who reads it.)
        kill.names = Written(Slot(kill.ts) .. "." .. kill.boss, kill.rows[1]).names
        if kill.rows[2] then
            local has, names = {}, {}
            for _, row in ipairs(kill.rows) do
                for name in pairs(row.names) do
                    if not has[name] then has[name], names[#names + 1] = true, name end
                end
            end
            table.sort(names, ByName)
            kill.names = names
        end
    end
    return out
end

-- ---------------------------------------------------------------- the save

-- Once a session: what a damaged save holds leaves, the rest of the week stays.
local function Check(s)
    for key, row in pairs(s.falls) do
        local ok = type(row) == "table" and CB.byId[row.boss] and SB.Int(row.ts) and type(row.names) == "table"
            and key == Slot(row.ts) .. "." .. row.boss
        if not ok then
            s.falls[key] = nil
        else
            for name in pairs(row.names) do
                if name == "" or CB:CleanGuild(name) ~= name then row.names[name] = nil end
            end
        end
    end
    s.proofs = type(s.proofs) == "table" and s.proofs or {}
    for id, p in pairs(s.proofs) do
        if not CB.byId[id] or type(p) ~= "table" or type(p.names) ~= "table" or type(p.near) ~= "table"
            or type(p.mates) ~= "table" then
            s.proofs[id] = nil
        end
    end
    s.told = type(s.told) == "table" and s.told or {}
    s.slain = type(s.slain) == "table" and s.slain or {}
end

function CB:Store()
    if not OverlordDB then return nil end
    OverlordDB.cityBosses = type(OverlordDB.cityBosses) == "table" and OverlordDB.cityBosses or {}
    local pool, week = SB.Pool(), WeekStart()
    -- (The week not known yet, at login: nothing is read, and above all nothing is emptied.)
    if week <= 0 then return nil end
    local s = OverlordDB.cityBosses[pool]
    local same = type(s) == "table" and s.v == 2 and type(s.falls) == "table" and (s.week == week
        or ((tonumber(s.week) or 0) > 0 and Overlord.CampaignEpochsMatch and Overlord:CampaignEpochsMatch(s.week, week)))
    if not same then
        s = { v = 2, week = week, falls = {}, proofs = {}, told = {}, slain = {} }
        OverlordDB.cityBosses[pool] = s
        self:Changed()
    end
    if self.checked ~= s then
        self.checked = s
        Check(s)
    end
    return s, week
end

function CB:Changed()
    self._fold, self._marks, self._pieces = nil, nil, nil
    -- (A page of the catch-up is one repaint, not twenty. Each window repaints only while shown.)
    if self.paintDue then return end
    local function paint()
        CB.paintDue = nil
        local room, ranking = Overlord.WarRoom, Overlord.LeaderboardUI
        if room and room.RefreshUI and room.IsShown and room:IsShown() then pcall(room.RefreshUI, room) end
        if ranking and ranking.RefreshArena then pcall(ranking.RefreshArena, ranking) end
    end
    if C_Timer and C_Timer.After then
        self.paintDue = true
        C_Timer.After(0.5, paint)
    else
        paint()
    end
end

-- ---------------------------------------------------------------- what the windows read

-- Most kills first. The place is shared: of two equal guilds none stands above the other.
local function RankBefore(a, b)
    if a.kills ~= b.kills then return a.kills > b.kills end
    if a.guild ~= b.guild then return ByName(a.guild, b.guild) end
    return a.faction < b.faction
end

-- list: the kills, newest first { boss, ts, faction, un, names (a to z) }; byBoss: the same by leader;
-- ranking: { guild, faction, kills, place }; byGuild: kills, by the name the ranking writes; pieces: what
-- the board pages. Rebuilt on a change only.
function CB:Fold()
    local s = self:Store()
    local f = self._fold
    if f and f.of == s then return f end
    f = { of = s, list = s and self:Kills(s) or {}, byBoss = {}, byGuild = {}, ranking = {} }
    local ranked, op = {}, Overlord.Outpost
    for _, kill in ipairs(f.list) do
        kill.faction = KillersOf(self.byId[kill.boss])
        f.byBoss[kill.boss] = f.byBoss[kill.boss] or {}
        table.insert(f.byBoss[kill.boss], kill)
        local counted = {}
        for _, name in ipairs(kill.names) do
            -- (A name may exist on both sides: two guilds.)
            local key = kill.faction .. "|" .. name:lower()
            local entry = ranked[key]
            if not entry then
                entry = { guild = name, faction = kill.faction, kills = 0 }
                ranked[key] = entry
                f.ranking[#f.ranking + 1] = entry
            end
            if not counted[key] then counted[key], entry.kills = true, entry.kills + 1 end
        end
    end
    table.sort(f.ranking, RankBefore)
    for i, entry in ipairs(f.ranking) do
        local above = f.ranking[i - 1]
        entry.place = above and above.kills == entry.kills and above.place or i
        local short = op and op.SanitizeGuildName and op:SanitizeGuildName(entry.guild) or entry.guild
        local key = entry.faction .. "|" .. short:lower()
        f.byGuild[key] = math.max(f.byGuild[key] or 0, entry.kills)
    end
    self._fold = f
    return f
end

-- The deaths as they travel, newest first (built when somebody asks for them).
function CB:AllPieces()
    local s, pieces = self:Store(), self._pieces
    if pieces and pieces.of == (s or false) then return pieces end
    local rows = {}
    pieces = { of = s or false }
    for _, row in pairs(s and s.falls or {}) do rows[#rows + 1] = row end
    table.sort(rows, function(a, b) if a.ts ~= b.ts then return a.ts > b.ts end return a.boss < b.boss end)
    for _, row in ipairs(rows) do
        for _, piece in ipairs(Written(Slot(row.ts) .. "." .. row.boss, row).pieces) do pieces[#pieces + 1] = piece end
    end
    self._pieces = pieces
    return pieces
end

-- How many leaders fell with this guild this week. faction nil: both guilds of that name.
function CB:GuildCount(guild, faction)
    if type(guild) ~= "string" then return 0 end
    local count, key = self:Fold().byGuild, "|" .. guild:lower()
    if faction then return count[faction .. key] or 0 end
    return (count["Alliance" .. key] or 0) + (count["Horde" .. key] or 0)
end

-- "By" in a table: the guild when it was alone, else how many they were.
function CB:ByText(kill)
    if #kill.names == 1 then return kill.names[1] end
    if #kill.names == 0 then return T("CITYBOSS_NO_GUILD", "No guild seen") end
    return string.format(T("CITYBOSS_GUILDS", "%d guilds"), #kill.names)
end

-- The lines of a tooltip: every guild of the newest of these kills, two to a line, then the older ones
-- in a line each. r, g, b: the killers' side. ago(ts): an age as text.
function CB:AddKills(tip, kills, r, g, b, ago)
    for i = 1, math.min(8, #kills) do
        local kill, names = kills[i], kills[i].names
        tip:AddLine(#names == 0 and self:ByText(kill) .. ", " .. string.format(T("DOM_TIP_AGO", "%s ago"), ago(kill.ts))
            or #names == 1 and string.format(T("CITYBOSS_LINE", "<%s>, %s ago"), names[1], ago(kill.ts))
            or string.format(T("CITYBOSS_LINE_N", "%d guilds, %s ago"), #names, ago(kill.ts)), r, g, b)
        if i == 1 then
            for n = 1, #names > 1 and #names or 0, 2 do
                tip:AddDoubleLine("<" .. names[n] .. ">", names[n + 1] and "<" .. names[n + 1] .. ">" or " ", 1, 1, 1, 1, 1, 1)
            end
            if kill.un then
                tip:AddLine(string.format(T("CITYBOSS_LIST_UNGUILDED", "%s: players without a guild took part."),
                    self:Name(kill.boss)), 0.7, 0.7, 0.7, true)
            end
        end
    end
end

-- deaths kept, and the counters (/ov network).
function CB:GetStats() return #self:Fold().list, self.stats end

-- ---------------------------------------------------------------- who fought him

local function Read(fn, unit)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, unit)
    if not ok or not SB.Readable(value) then return nil end
    return value
end

-- dates of a name, oldest first; one per PROOF_GAP is enough.
local function Stamp(set, name, ts)
    local dates = set[name]
    if type(dates) ~= "table" then
        dates = {}
        set[name] = dates
    end
    -- (The meter, read later, gives an older date.)
    local at = #dates
    while at > 0 and dates[at] > ts do at = at - 1 end
    if at > 0 and ts - dates[at] < CB.PROOF_GAP then return end
    table.insert(dates, at + 1, ts)
    while dates[1] < dates[#dates] - CB.PROOF_KEPT do table.remove(dates, 1) end
end

local function Within(dates, from, to)
    for _, ts in ipairs(type(dates) == "table" and dates or {}) do
        if ts >= from and ts <= to then return true end
    end
    return false
end

-- Our proofs about a leader: names ("" : players without a guild), near (a client the game tells
-- nothing), mates: when somebody of our group other than us was proven.
local function ProofsOf(s, id)
    local p = s.proofs[id]
    if not p then
        p = { names = {}, near = {}, mates = {} }
        s.proofs[id] = p
    end
    return p
end

-- What nobody can need any more.
local function DropOldProofs(s)
    local oldest = SB.ServerNow() - CB.PROOF_KEPT
    for id, p in pairs(s.proofs) do
        for _, set in ipairs({ p.names, p.near, p.mates }) do
            for name, dates in pairs(set) do
                if type(dates) ~= "table" or (tonumber(dates[#dates]) or 0) < oldest then set[name] = nil end
            end
        end
        if not next(p.names) and not next(p.near) then s.proofs[id] = nil end
    end
end

-- Was this leader the one of a besieged city at ts? The continent, the siege's start and end.
local function SiegeOfDeath(id, ts)
    local C = Overlord.Campaign
    if not (Overlord.Fronts and Overlord.Fronts.CAMPAIGN) then return nil end
    for _, c in ipairs(C.CONTINENTS) do
        local city, from, to = C:SiegeOf(c)
        local boss = city and CB:LeaderOf(city)
        -- (A slot begun just before the siege belongs to it: see Kills.)
        if boss and boss.id == id and Slot(ts) >= Slot(from) and ts < to then return c, from, to end
    end
    return nil
end

-- The guilds our proofs give for a death dated ts, and whether players without a guild were there.
function CB:OurNames(s, id, ts)
    local p, names, un = s.proofs[id], {}, nil
    if not p then return names, nil end
    local _, from = SiegeOfDeath(id, ts)
    -- (A siege opened after the death: the usual window.)
    if not from or ts < from then from = ts - self.SLOT end
    local to = ts + self.AFTER_SEC
    local function take(set)
        for name, dates in pairs(set) do
            if Within(dates, from, to) then
                if name == "" then un = true else names[#names + 1] = name end
            end
        end
    end
    take(p.names)
    -- Blind: nobody of our group but us was ever proven. Too many rather than one forgotten.
    if not Within(p.mates[1], from, to) and next(p.near) then
        self.stats.near = self.stats.near + 1
        take(p.near)
    end
    table.sort(names, ByName)
    return names, un
end

local function NameOf(unit)
    local sync = Overlord.Sync
    local ok, name = pcall(sync.CanonicalForeverNameFromUnit, sync, unit)
    return ok and SB.Readable(name) and name or nil
end

-- The guild of a player we see; "": none; nil: not readable. Never by the ranking: an old guild would
-- be credited.
local function GuildOf(unit)
    if unit == "player" then return OwnGuild() end
    local lb, name = Overlord.Leaderboard, NameOf(unit)
    if name and lb and lb.IsLocalGuildRosterMember and lb:IsLocalGuildRosterMember(name) then return OwnGuild() end
    local ok, guild = pcall(GetGuildInfo, unit)
    if not ok or SB.Hidden(guild) then return nil end -- (hidden is not "none")
    if type(guild) == "string" and guild ~= "" then
        guild = CB:CleanGuild(guild)
        if guild == "" then return nil, CB:Refused("guild") end
        return guild
    end
    return Read(UnitIsVisible, unit) and "" or nil
end

-- On the leader's threat list? 0 is the ordinary fighter below the tank. mob: target, a nameplate...,
-- never the target of somebody else (the game hides the threat then).
local function OnList(unit, mob)
    local ok, _, _, _, _, raw = pcall(UnitDetailedThreatSituation, unit, mob)
    if not ok then return false end
    if SB.Readable(raw) then
        CB.stats.plain = CB.stats.plain + 1
        return raw > 0
    end
    if not SB.Hidden(raw) then return false end
    CB.stats.secret = CB.stats.secret + 1
    local fine, state = pcall(UnitThreatSituation, unit, mob)
    return fine and SB.Readable(state)
end

-- The guild of a player proven (known: his entry in session.proven), read until the game gives it.
local function Credit(p, known, unit, ts, now)
    local guild, refused = GuildOf(unit)
    known.none = guild == "" or nil
    if guild == nil then
        if not known.unread then
            known.unread = true
            CB.stats.unread = CB.stats.unread + 1
        end
        known.open = refused == nil
        return
    end
    if known.unread then known.unread, CB.stats.unread = nil, CB.stats.unread - 1 end
    if guild == "" and unit ~= "player" and now - known.since < CB.LOOSE_SEC then return end
    known.open = false
    Stamp(p.names, guild, ts)
end

local group = { player = { "player" }, party = { "player" }, raid = { "player" } }
for i = 1, 4 do group.party[i + 1] = "party" .. i end
for i = 1, 40 do group.raid[i + 1] = "raid" .. i end
local plates, direct, targetOf = {}, { "target", "focus", "mouseover", "boss1", "boss2", "boss3", "boss4", "boss5" }, {}
for i = 1, 40 do
    plates[i] = "nameplate" .. i
    direct[#direct + 1] = plates[i]
end
for _, unit in ipairs(direct) do targetOf[unit] = unit .. "target" end
local indirect = { "targettarget" }
for i = 1, 40 do indirect[#indirect + 1] = "raid" .. i .. "target" end

local function Group()
    if IsInRaid and IsInRaid() then return group.raid end
    return IsInGroup and IsInGroup() and group.party or group.player
end

local function IsAlly(unit)
    return Read(UnitIsPlayer, unit) == true and Read(UnitFactionGroup, unit) == Overlord.PlayerFaction
end

-- One player and one leader alive, named by mob. how: "p1" his threat, "p2" the leader attacks him.
local function Ask(id, p, mob, unit, how, ts, now, me)
    local guid = Read(UnitGUID, unit)
    local book = CB.session.proven[id]
    local known = guid and book[guid]
    if known and now - known.at < CB.PROOF_GAP then
        if known.open then Credit(p, known, unit, ts, now) end
        return
    end
    if how == "p1" and not OnList(unit, mob) then return end
    CB.stats[how] = CB.stats[how] + 1
    known = known or { since = now }
    known.at, known.open = now, true
    if guid then book[guid] = known end
    Credit(p, known, unit, ts, now)
    return guid ~= me
end

-- A leader alive under a direct token: who fights him.
local function ReadFighters(id, mob, ts, now)
    local s = CB:Store()
    if not s then return end
    CB.stats.seen = CB.stats.seen + 1
    local p, session = ProofsOf(s, id), CB.session
    session.proven[id] = session.proven[id] or {}
    local me, mates = Read(UnitGUID, "player"), Group()
    for _, unit in ipairs(mates) do
        if UnitExists(unit) and Ask(id, p, mob, unit, "p1", ts, now, me) then Stamp(p.mates, 1, ts) end
    end
    for _, unit in ipairs(plates) do
        if UnitExists(unit) and IsAlly(unit) then Ask(id, p, mob, unit, "p1", ts, now, me) end
    end
    local victim = targetOf[mob]
    if UnitExists(victim) and IsAlly(victim) then Ask(id, p, mob, victim, "p2", ts, now, me) end
    -- Nobody of our group proven lately: those in combat beside us, kept apart.
    local lately = p.mates[1] and p.mates[1][#p.mates[1]]
    if (lately and ts - lately < CB.SLOT) or Read(UnitAffectingCombat, mob) ~= true then return end
    for _, unit in ipairs(mates) do
        local guid = UnitExists(unit) and Read(UnitGUID, unit)
        if guid and now - (session.near[guid] or -CB.PROOF_GAP) >= CB.PROOF_GAP
            and Read(UnitAffectingCombat, unit) == true and Read(UnitIsVisible, unit) == true then
            local guild = GuildOf(unit)
            if guild and (guild ~= "" or unit == "player") then
                session.near[guid] = now
                Stamp(p.near, guild, ts)
            end
        end
    end
end

-- The guilds of our group mates, by name: the meter gives names, and after they left.
local function NoteGroup()
    local guilds = CB.session.guilds
    for _, unit in ipairs(Group()) do
        if unit ~= "player" and UnitExists(unit) then
            local guild = GuildOf(unit)
            if guild then
                local name, ok, shown = NameOf(unit), pcall(Overlord.SafeGetUnitName, Overlord, unit, true)
                -- (Not loaded for a moment does not take away what we knew.)
                if name and (guild ~= "" or not guilds[name]) then guilds[name] = guild end
                if ok and SB.Readable(shown) and (guild ~= "" or not guilds[shown]) then guilds[shown] = guild end
            end
        end
    end
end

-- ---- the game's damage meter: who of our group damaged this creature, readable out of combat

local ENEMY_DAMAGE_TAKEN = 10

-- The numbers of its sessions, oldest first (they only rise); nil: none to read.
local function MeterSessions()
    local ok, list = pcall(function() return C_DamageMeter.GetAvailableCombatSessions() end)
    if not ok or not SB.Readable(list) or type(list) ~= "table" then return nil end
    local ids = {}
    for _, entry in ipairs(list) do
        if SB.Readable(entry.sessionID) then ids[#ids + 1] = entry.sessionID end
    end
    table.sort(ids)
    return ids
end

-- Names that damaged this leader in a session; nil: the game hides them still.
local function MeterNames(session, leader)
    local source = C_DamageMeter.GetCombatSessionSourceFromID(session, ENEMY_DAMAGE_TAKEN, nil, leader)
    local names = {}
    if SB.Hidden(source) then return nil end
    if source == nil then return names end
    if not SB.Readable(source.combatSpells) then return nil end
    for _, spell in ipairs(source.combatSpells) do
        local who = spell.combatSpellDetails
        if not SB.Readable(spell.totalAmount) or not SB.Readable(who) or not SB.Readable(who.unitName)
            or not SB.Readable(who.isMob) then return nil end
        if spell.totalAmount > 0 and not who.isMob then names[who.unitName] = true end
    end
    return names
end

-- The guild of a name of the meter, as GuildOf.
local function GuildOfName(name)
    local sync, lb = Overlord.Sync, Overlord.Leaderboard
    local full = SB.Canonical(name) or name
    if full == sync:GetPlayerFullName() then return OwnGuild(), true end
    local guilds = CB.session.guilds
    local guild = guilds[name] or guilds[full]
    if guild then return guild end
    if lb and lb.IsLocalGuildRosterMember and lb:IsLocalGuildRosterMember(full) then return OwnGuild() end
    return nil
end

function CB:StopMeter()
    local job = self.session.meter
    if job then job.ticker:Cancel() end
    self.session.meter = nil
end

-- A leader dead or lost to us at ts: the meter is read as soon as it can be.
function CB:ReadMeterSoon(ts, died)
    local session = self.session
    if not session.meterBase or not (C_Timer and C_Timer.NewTicker) then return end
    local ids = died and MeterSessions()
    -- (The last fight may have gone on without us after we read it: once more.)
    if ids and ids[1] then session.done[ids[#ids]] = nil end
    local job = session.meter
    if not job then
        job = { ticker = C_Timer.NewTicker(self.METER_EVERY, function() CB:ReadMeter() end) }
        session.meter = job
    end
    job.ts, job.till = ts, GetTime() + self.METER_SEC
end

function CB:ReadMeter()
    local session, s = self.session, self:Store()
    local job = session.meter
    if not job then return end
    if Overlord.InstanceSuspended or not s or GetTime() > job.till then return self:StopMeter() end
    if Read(UnitAffectingCombat, "player") ~= false then return end
    local hidden = false
    for _, number in ipairs(MeterSessions() or {}) do
        if number > session.meterBase and not session.done[number] then
            -- (A session has no date: the end of the fight, as it was when first read.)
            local ts = session.dates[number] or job.ts
            local found, plain, any = {}, true, false
            for _, boss in ipairs(self.LIST) do
                if boss.side ~= Overlord.PlayerFaction then
                    local ok, names = pcall(MeterNames, number, boss.id)
                    if not ok or not names then plain = false break end
                    found[boss.id] = names
                end
            end
            if not plain then
                hidden = true
                self.stats.meterSecret = self.stats.meterSecret + 1
            else
                session.done[number], session.dates[number] = true, ts
                for id, names in pairs(found) do
                    for name in pairs(names) do
                        any = true
                        local p = ProofsOf(s, id)
                        local guild, me = GuildOfName(name)
                        self.stats.p3 = self.stats.p3 + 1
                        if guild and not me then Stamp(p.mates, 1, ts) end
                        if guild then Stamp(p.names, guild, ts) else self.stats.unread = self.stats.unread + 1 end
                    end
                end
                local counter = any and "meterRead" or "meterEmpty"
                self.stats[counter] = self.stats[counter] + 1
            end
        end
    end
    if hidden then return end
    self:StopMeter()
    self:RecallDeaths(5)
end

-- ---------------------------------------------------------------- network: a death, and its guilds

-- "<leader>:<ts>:<0|1>:<names>" read; nil when a field is not fit to be kept.
function CB:ReadPiece(piece)
    if type(piece) ~= "string" or #piece > self.PIECE_BYTES then return nil end
    local id, ts, un, list = piece:match("^(%d+):(%d+):([01]):([^:]*)$")
    id, ts = SB.Int(id), SB.Int(ts)
    local week = WeekStart()
    if not ts or not self.byId[id] or week <= 0 or ts < week or ts > SB.ServerNow() + 60 then return nil end
    local names = {}
    for name in (list ~= "" and list .. "," or ""):gmatch("([^,]*),") do
        if name == "" or self:CleanGuild(name) ~= name then return nil end
        names[#names + 1] = name
    end
    return id, ts, un == "1", names
end

-- A BC: its piece, or nil when it is of another version or realm type.
local function PieceOf(payload)
    local pool, piece = tostring(payload):match("^2:([^:]*):(.*)$")
    return pool == SB.Pool() and piece or nil
end

-- May the relay and the member-list chain pass it on?
function CB:Valid(payload)
    local piece = PieceOf(payload)
    return piece ~= nil and self:ReadPiece(piece) ~= nil
end

-- The side that slew him, for the roads to the other faction.
function CB:SideOf(payload)
    local boss = self.byId[tonumber(tostring(payload):match("^2:[^:]*:(%d+):"))]
    return boss and KillersOf(boss) or nil
end

-- What is known of the talk about a death. names: [guild] = "heard", "due" (ours to say) or "said";
-- un: the same for the players without a guild; any: somebody told this death to everybody; pieces:
-- the texts heard; said: what we say once more.
local function TalkOf(row)
    local key, talk = Slot(row.ts) .. "." .. row.boss, CB.session.talk
    local t = talk[key]
    if not t then
        for other, old in pairs(talk) do
            if SB.ServerNow() - old.ts > CB.CHAT_SEC + CB.SLOT then talk[other] = nil end
        end
        t = { ts = row.ts, names = {}, pieces = {}, said = {}, tries = 0 }
        talk[key] = t
    end
    return t, key
end

-- Our place in the raid list; 0: no raid.
local function RaidTurn()
    local turn = UnitInRaid and UnitInRaid("player")
    return type(turn) == "number" and turn or 0
end

local function Turn()
    local turn = RaidTurn()
    return CB.TURN_BASE + (turn > 0 and turn * CB.TURN_SEC or math.random() * 3)
end

-- what: "Speak" or "Repeat", one wait of each per death.
function CB:Plan(key, t, what, delay)
    if t[what] then return end
    t[what] = true
    C_Timer.After(delay, function()
        if CB.session.talk[key] ~= t then return end
        t[what] = nil
        CB[what](CB, key, t)
    end)
end

-- Sends those pieces; each(names) for every one the relay took. False: one was refused.
function CB:Send(pieces, each)
    local net, all = SB.Net(), true
    for _, piece in ipairs(pieces) do
        if net and net.Broadcast and (net:Broadcast("BC", "2:" .. SB.Pool() .. ":" .. piece) or 0) > 0 then
            local _, _, un, names = self:ReadPiece(piece)
            if each and names then each(names, un) end
        else
            all = false
        end
    end
    return all
end

-- The row of a talk still worth a word, or nil. In an instance: kept for the way out.
function CB:RowToTell(key, t, what)
    local s = self:Store()
    local row = s and s.falls[key]
    if not row or SB.ServerNow() - row.ts > self.CHAT_SEC then return nil end
    if Overlord.InstanceSuspended then
        t.held = t.held or {}
        t.held[what] = true
        return nil
    end
    return row
end

-- Is there anybody to hear us? Out of an instance or at a login our contacts come back after a minute or
-- two; the relay takes our word before that, and it reaches nobody.
local function Alone(net)
    local dir = Overlord.ChannelDirectory
    if (IsInGroup and IsInGroup()) or not (net and dir and dir.IsActive and dir:IsActive()) then return false end
    return #dir:ChainContacts(net).names < 2
end

function CB:Retry(key, t, what)
    t.tries = t.tries + 1
    self:Plan(key, t, what, t.tries > 5 and 4 * self.REFUSED_SEC or self.REFUSED_SEC)
end

-- Our turn: the guilds we saw that nobody has said. None left: silence, unless nobody told the death.
function CB:Speak(key, t)
    local row = self:RowToTell(key, t, "Speak")
    if not row then return end
    local mine, any = {}, t.un == "due"
    for name, state in pairs(t.names) do
        if state == "due" then mine[name], any = 1, true end
    end
    if not any and (t.any or not t.saw) then row.due = nil return end
    if t.tries < self.ALONE_TRIES and Alone(SB.Net()) then return self:Retry(key, t, "Speak") end
    local spoke = false
    local all = self:Send(self:Pieces({ boss = row.boss, ts = row.ts, un = t.un == "due", names = mine }), function(names, un)
        spoke, t.any = true, true
        for _, name in ipairs(names) do t.names[name], t.said[name] = "said", true end
        if un then t.un = "said" end
    end)
    if spoke then
        t.tries = 0
        local wait = math.max(row.ts + self.AGAIN_SEC + math.random() * 6 - SB.ServerNow(), 30)
        self:Plan(key, t, "Repeat", wait)
    end
    if all then row.due = nil else self:Retry(key, t, "Speak") end
end

-- Once more, by those who spoke: the pieces of the FULL list that hold a guild they said. Equal lists
-- give equal texts, and the relay carries those once.
function CB:Repeat(key, t)
    local row = self:RowToTell(key, t, "Repeat")
    if not row then return end
    local pieces = {}
    for _, piece in ipairs(self:Pieces(row, next(row.names) and t.said or nil)) do
        if not t.pieces[piece] then pieces[#pieces + 1] = piece end
    end
    if pieces[1] and t.tries < self.ALONE_TRIES and Alone(SB.Net()) then return self:Retry(key, t, "Repeat") end
    if self:Send(pieces) then t.said, t.tries = {}, 0 else self:Retry(key, t, "Repeat") end
end

-- We hold proofs for a death seen (saw) or only heard: the raid that wiped and left, the other layer.
-- They join the row, and what nobody said of them will be said. Returns whether the row learnt something.
function CB:Witness(s, row, saw, wait)
    if KillersOf(self.byId[row.boss]) ~= Overlord.PlayerFaction then return false end
    local names, un = self:OurNames(s, row.boss, row.ts)
    if not saw and #names == 0 and not un then return false end
    local t, key = TalkOf(row)
    -- (What the save held already of a death that is not recent was said before; row.due: not yet, we left
    -- before our turn.)
    local recent, due = SB.ServerNow() - row.ts < self.SLOT or row.due, saw and not t.any
    t.saw = t.saw or saw
    for _, name in ipairs(names) do
        if not t.names[name] and (recent or not row.names[name]) then t.names[name], due = "due", true end
    end
    if un and not t.un and (recent or not row.un) then t.un, due = "due", true end
    local _, news = self:Join(s, row.boss, row.ts, un, names)
    if due then
        row.due = true
        self:Plan(key, t, "Speak", wait or Turn())
    end
    return news
end

-- What a row that changed shows and says here.
function CB:Learnt(s, row)
    self:Changed()
    self:TellGuild(s, row)
    self:Announce()
end

-- Our proofs changed, or the line moved (a siege we had not heard of): the deaths of the last two hours
-- are read again.
function CB:RecallDeaths(wait)
    local s = not Overlord.InstanceSuspended and self:Store()
    if not s then return end
    local now = SB.ServerNow()
    local rows = {}
    for _, row in pairs(s.falls) do rows[#rows + 1] = row end
    for _, row in ipairs(rows) do -- (Learnt may add a row)
        if now - row.ts < self.CHAT_SEC and s.proofs[row.boss] and self:Witness(s, row, false, wait) then
            self:Learnt(s, row)
        end
    end
    self:Announce()
end

-- A death and its guilds, heard. heard: said to everybody. passOn: an answer of a friend of the other
-- faction, which our side may have no other way to know.
function CB:Take(piece, heard, passOn)
    local id, ts, un, names = self:ReadPiece(piece)
    if not id then return self:Refused("row") end
    local s = self:Store()
    local had = s.falls[Slot(ts) .. "." .. id]
    local fresh = {}
    for _, name in ipairs(passOn and names or {}) do
        if not (had and had.names[name]) then fresh[#fresh + 1] = name end
    end
    local freshUn = un and not (had and had.un)
    local row, news = self:Join(s, id, ts, un, names)
    if heard then
        local t = TalkOf(row)
        t.any, t.pieces[piece] = true, true
        for _, name in ipairs(names) do
            if t.names[name] ~= "said" then t.names[name] = "heard" end
        end
        if un and t.un ~= "said" then t.un = "heard" end
    elseif passOn and news and SB.ServerNow() - ts < self.SLOT then
        local t, key = TalkOf(row)
        t.saw = true
        for _, name in ipairs(fresh) do t.names[name] = t.names[name] or "due" end
        if freshUn then t.un = t.un or "due" end
        self:Plan(key, t, "Speak", 5 + math.random() * 15)
    end
    news = self:Witness(s, row) or news
    if news then self:Learnt(s, row) end
    return news
end

function CB:OnReceive(kind, payload, sender, channel)
    local net, sync = SB.Net(), Overlord.Sync
    if kind ~= "BC" or not net then return end
    local piece = PieceOf(payload)
    if not piece then return self:Refused("version") end
    if sync.IsDeniedKillContributor and sync:IsDeniedKillContributor(sender) then return self:Refused("blocked") end
    -- (To us alone: one neighbour holds it, which says nothing of what the others heard.)
    local heard = channel == "BETA" and not (net.IsTargetedDispatch and net:IsTargetedDispatch())
    local faction = not heard and sync.GetMapPeerFaction and sync:GetMapPeerFaction(sender) or nil
    return self:Take(piece, heard, faction ~= nil and faction ~= Overlord.PlayerFaction)
end

-- What a map request says of the deaths of the last six hours ("" : none).
function CB:RecentMark()
    local s = self:Store()
    if not s then return "" end
    -- (Its own cache: a map request does not build what only the windows read.)
    local from, marks = SB.ServerNow() - self.RECENT_SEC, self._marks
    local slot = Slot(from)
    if not marks or marks.of ~= s or marks.slot ~= slot then
        marks = { of = s, slot = slot, text = self:Mark(s, from) }
        self._marks = marks
    end
    return marks.text
end

-- To a neighbour whose mark is not ours: those deaths, the newest first.
function CB:Append(queue)
    local head, oldest = "2:" .. SB.Pool() .. ":", Slot(SB.ServerNow() - self.RECENT_SEC)
    for i, piece in ipairs(self:AllPieces()) do
        -- (Past that many, board "F" brings the rest.)
        if i > self.ANSWER_PIECES or Slot(tonumber(piece:match("^%d+:(%d+)"))) < oldest then return end
        queue[#queue + 1] = { type = "BC", data = head .. piece }
    end
end

SB:Register({
    id = "F",
    since = { 3, 0, 0 },
    PAGE_ROWS = 8,
    PAGES_MAX = 75,
    period = WeekStart,
    digest = function()
        -- (Never Fold: what the windows read is not built for a question to a neighbour.)
        local all = CB:AllPieces()
        all.sum = all.sum or (all.of and tonumber(CB:Mark(all.of, 0), 36)) or 0
        return #all, all.sum
    end,
    pages = function() return math.ceil(#CB:AllPieces() / 8) end,
    page = function(n)
        local rows, pieces = {}, CB:AllPieces()
        for i = (n - 1) * 8 + 1, math.min(n * 8, #pieces) do rows[#rows + 1] = pieces[i] end
        return rows
    end,
    take = function(entry) return CB:Take(entry, false, false) end,
})

-- ---------------------------------------------------------------- what is said here

local function Say(text)
    Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. text)
end

-- One chat line for a guild named, outside a siege (there, the list names it).
function CB:TellGuild(s, row)
    local own = OwnGuild()
    if not own or own == "" or not row.names[own] or row.told or KillersOf(self.byId[row.boss]) ~= Overlord.PlayerFaction
        or SB.ServerNow() - row.ts >= self.CHAT_SEC or SiegeOfDeath(row.boss, row.ts) then return end
    row.told = true
    for _, other in pairs(s.falls) do
        if other ~= row and other.boss == row.boss and other.told and math.abs(other.ts - row.ts) < self.SLOT then return end
    end
    Say(string.format(T("CITYBOSS_GUILD_CHAT", "Your guild took part in slaying %s!"), self:Name(row.boss)))
end

-- The names, cut between two of them in lines of LINE_BYTES.
local function SayNames(head, names)
    local text = head
    for i, name in ipairs(names) do
        name = "<" .. name .. ">" .. (i < #names and ", " or "")
        if #text + #name > CB.LINE_BYTES and text ~= "" then
            Overlord:PrintNotification(text)
            text = ""
        end
        text = text .. name
    end
    Overlord:PrintNotification(text)
end

-- One kill announced: the whole list LIST_SEC after the death, then the names that come later. from: what
-- tells this kill from the next one under the same key. Returns when to look again, or nil.
function CB:TellList(s, key, from, rows, ts, place, boss)
    local now = SB.ServerNow()
    if now - ts >= self.CHAT_SEC then return nil end
    local told, news = s.told[key], self.session.news[key]
    -- (The start of a siege may move by seconds: the same win told by another capturer.)
    if type(told) ~= "table" or math.abs((tonumber(told.from) or 0) - from) >= self.SLOT then
        told = { from = from, late = 0 }
        s.told[key] = told
    end
    if not news or math.abs(news.from - from) >= self.SLOT then
        news = { from = from, first = now, count = 0 }
        self.session.news[key] = news
    end
    local seen, printed, names, un = {}, {}, {}, false
    for _, row in ipairs(rows) do
        un = un or row.un
        for name, state in pairs(row.names) do
            if state == 2 then printed[name] = true end
            if not seen[name] then seen[name], seen[#seen + 1] = true, name end
        end
    end
    if #seen ~= news.count then news.count, news.nameAt = #seen, now end
    for _, name in ipairs(seen) do
        if not printed[name] then names[#names + 1] = name end
    end
    un = un and not told.un
    if #names == 0 and not un then return nil end
    local at
    if told.list then
        if told.late >= self.LATE_LINES then return nil end
        news.lateAt = news.lateAt or now + self.LATE_SEC
        at = news.lateAt
    else
        at = math.min(math.max(ts + self.LIST_SEC, news.first + 10, (news.nameAt or now) + 10),
            math.max(ts + self.LIST_MAX, news.first + 10))
    end
    if now < at then return at end
    news.lateAt = nil
    if #names > 0 then
        table.sort(names, ByName)
        local text = told.list and T("CITYBOSS_LIST_ALSO", "%s, also in the assault: %s")
            or T("CITYBOSS_LIST", "%s, guilds in the assault (A to Z): %s")
        SayNames("|cFFFFD100[Overlord]|r " .. Overlord:FactionChatIcon(KillersOf(boss)) .. string.format(text, place, ""), names)
        if told.list then told.late = told.late + 1 end
        told.list = true
        for _, row in ipairs(rows) do
            for name in pairs(row.names) do row.names[name] = 2 end
        end
    end
    if un then
        told.un = true
        Say(string.format(T("CITYBOSS_LIST_UNGUILDED", "%s: players without a guild took part."), place))
    end
    return nil
end

-- The guilds of the sieges, read from the rows whatever road they came by: after every Join, at the end
-- of a turn of the line, on the way out of an instance and at login. (The fall itself: a step of the
-- line, told by its turn. Its row is made here for who knows nothing else of it.)
function CB:Announce()
    local C, s = Overlord.Campaign, not Overlord.InstanceSuspended and self:Store()
    if not s then return end
    local wake, inSiege
    local function later(at) if at and (not wake or at < wake) then wake = at end end
    for _, c in ipairs(Overlord.Fronts and Overlord.Fronts.CAMPAIGN and C.CONTINENTS or {}) do
        local city, from, to = C:SiegeOf(c)
        local boss = city and self:LeaderOf(city)
        local rows, first = {}, nil
        local map, at = C:FallenCity(c)
        local fallen = boss ~= nil and map == city
        -- (We saw him die before we knew of the siege: the turn of that step comes back here.)
        -- (Saved with the week: a witness who reloaded still mends a line that lost the fall.)
        local slain = boss and not fallen and s.slain[boss.id]
        if slain and self:TellFallen(boss, slain) then return end
        for _, row in pairs(boss and s.falls or {}) do
            if row.boss == boss.id and Slot(row.ts) >= Slot(from) and row.ts < to then
                rows[#rows + 1] = row
                if row.ts >= from then first = math.min(first or row.ts, row.ts) end
            end
        end
        if fallen and not rows[1] then
            first = at
            rows[1] = self:Join(s, boss.id, at, nil, {})
            TalkOf(rows[1]).any = true -- (nobody has to say it again without a name)
            self:Witness(s, rows[1])
            self:Changed()
        end
        -- (Slain during a siege that still runs here: the step is on its way.)
        if rows[1] and (fallen or C:Siege(c) == city) then
            if fallen then later(self:TellList(s, c, from, rows, first or from, self:CityName(city), boss)) else later(to) end
            inSiege = inSiege or {}
            for _, row in ipairs(rows) do inSiege[row] = true end
        end
    end
    for _, kill in ipairs(self.ANNOUNCE_ALWAYS and self:Fold().list or {}) do
        if SB.ServerNow() - kill.ts < self.CHAT_SEC and not (inSiege and inSiege[kill.rows[1]]) then
            local key = kill.boss .. "." .. Slot(kill.ts)
            if not s.told[key] then
                Say(Overlord:FactionChatIcon(kill.faction) .. string.format(T("CITYBOSS_KILL_NOGUILD", "%s has fallen!"), self:Name(kill.boss)))
            end
            later(self:TellList(s, key, kill.ts, kill.rows, kill.ts, self:Name(kill.boss), self.byId[kill.boss]))
        end
    end
    local session = self.session
    if not wake or (session.wake and session.wake <= wake) then return end
    session.wake = wake
    C_Timer.After(math.max(0.5, wake - SB.ServerNow()), function()
        if CB.session ~= session or session.wake ~= wake then return end
        session.wake = nil
        CB:Announce()
    end)
end

-- ---------------------------------------------------------------- a death seen here

-- The main leader of a city fell during the siege of that city: a step of the line (Campaign Fall), made
-- by all who saw it. One of them tells the whole ruleset, whatever his guild: each waits his turn in the
-- raid list, and says nothing once he heard the step he holds. True: made here.
function CB:TellFallen(boss, ts)
    local C, c = Overlord.Campaign, SiegeOfDeath(boss.id, ts)
    local step = c and not Overlord.InstanceSuspended and C:Fall(c, ts)
    if not step then return false end
    if Overlord.CheckCampaignTurn then Overlord:CheckCampaignTurn() end
    C_Timer.After(math.min(self.FALLEN_TURN_MAX, RaidTurn() * self.FALLEN_TURN_SEC), function()
        if not Overlord.InstanceSuspended and not Overlord.Sync:WasStepHeard(c) then Overlord.Sync:BroadcastStep(c, step) end
    end)
    return true
end

-- A leader of the other side died before us (or for our group).
function CB:OnFall(id)
    local boss, faction = self.byId[id], Overlord.PlayerFaction
    if not boss or (faction ~= "Alliance" and faction ~= "Horde") or faction == boss.side then return false end
    local now, ts, session = GetTime(), SB.ServerNow(), self.session
    local last = session.fell[id]
    if last and now - last < self.SAME_SEC then return false end
    session.fell[id] = now
    self.stats.deaths = self.stats.deaths + 1
    local s = self:Store()
    if not s then return false end
    s.slain[id] = ts
    for _, known in pairs(session.proven[id] or {}) do
        if known.open and known.none then Stamp(ProofsOf(s, id).names, "", ts) end
    end
    self:ReadMeterSoon(ts, true)
    self:TellFallen(boss, ts)
    local row = self:Join(s, id, ts, nil, {})
    self:Witness(s, row, true)
    if not SiegeOfDeath(id, ts) and UIErrorsFrame and UIErrorsFrame.AddMessage then
        UIErrorsFrame:AddMessage(string.format(T("CITYBOSS_KILL_NOGUILD", "%s has fallen!"), self:Name(id)), 1, 0.82, 0)
    end
    self:Learnt(s, row)
    return true
end

-- The leader a creature GUID names ("Creature-0-<>-<>-<>-<number>-<>"), or nil.
function CB:BossOf(guid)
    if not SB.Readable(guid) then
        if SB.Hidden(guid) then self.stats.hidden = self.stats.hidden + 1 end
        return nil
    end
    if type(guid) ~= "string" then return nil end
    local id = guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    return id and self.byId[tonumber(id)] and tonumber(id) or nil
end

-- mobs: the first direct token of each leader alive, for this scan.
local mobs = {}
local function Look(units, now, named)
    local seen = CB.session.seen
    for _, unit in ipairs(units) do
        if UnitExists(unit) then
            local guid = UnitGUID(unit)
            local id = SB.Readable(guid) and CB:BossOf(guid) or nil
            if id and Read(UnitIsDead, unit) == true then
                CB:Died(guid, id)
            elseif id then
                seen[guid] = now
                CB.session.sight[id] = CB.session.sight[id] or {}
                CB.session.sight[id].at, CB.session.sight[id].ts = now, SB.ServerNow()
                if named then mobs[id] = mobs[id] or unit end
            end
        end
    end
end

-- Once a second in an enemy capital, nothing elsewhere.
function CB:Scan()
    if Overlord.InstanceSuspended or not self.watching then return self:StopWatch() end
    local now, ts, session = GetTime(), SB.ServerNow(), self.session
    for id in pairs(mobs) do mobs[id] = nil end
    Look(direct, now, true)
    Look(indirect, now)
    for id, mob in pairs(mobs) do ReadFighters(id, mob, ts, now) end
    if now - (session.groupAt or -self.GROUP_EVERY) >= self.GROUP_EVERY then
        session.groupAt = now
        NoteGroup()
    end
    for id, sight in pairs(session.sight) do
        if now - sight.at > self.METER_EVERY then
            session.sight[id] = nil
            self:ReadMeterSoon(sight.ts)
        end
    end
end

-- A leader this client saw alive is dead.
function CB:Died(guid, id)
    local seen = self.session.seen
    local at = seen[guid]
    seen[guid] = nil
    if not at or GetTime() - at > self.SEEN_SEC then return false end
    self.session.sight[id] = nil
    return self:OnFall(id)
end

function CB:OnEvent(event, first, second)
    if event == "PARTY_KILL" then
        local id = self:BossOf(second)
        if id then
            self.session.seen[second], self.session.sight[id] = nil, nil
            self:OnFall(id)
        end
    elseif event == "UNIT_DIED" then
        local id = self:BossOf(first)
        if id then self:Died(first, id) end
    end
end

function CB:StopWatch()
    if self.ticker then self.ticker:Cancel() end
    local session = self.session
    for _, sight in pairs(session.sight) do self:ReadMeterSoon(sight.ts) end
    self.ticker, self.watching = nil, nil
    session.seen, session.sight, session.proven, session.near = {}, {}, {}, {}
    if self.events then
        self.events:UnregisterEvent("PARTY_KILL")
        pcall(self.events.UnregisterEvent, self.events, "UNIT_DIED")
    end
end

function CB:CheckZone()
    local ok, map = false, nil
    if C_Map and C_Map.GetBestMapForUnit and not Overlord.InstanceSuspended then
        ok, map = pcall(C_Map.GetBestMapForUnit, "player")
    end
    local side = ok and map and self.sideByMap[map] or nil
    local enemy = side ~= nil and Overlord.PlayerFaction ~= nil and side ~= Overlord.PlayerFaction
    if not enemy then
        if self.watching then self:StopWatch() end
        return
    end
    if self.watching or not self.events then return end
    self.watching = true
    local s = self:Store()
    if s then DropOldProofs(s) end
    -- The fights the meter held before we came are not this city's.
    if not self.session.meter then
        local ids = MeterSessions()
        self.session.meterBase = ids and (ids[#ids] or 0) or nil
    end
    self.events:RegisterEvent("PARTY_KILL")
    -- (A client without this event refuses the name.)
    pcall(self.events.RegisterEvent, self.events, "UNIT_DIED")
    if C_Timer and C_Timer.NewTicker then self.ticker = C_Timer.NewTicker(1, function() CB:Scan() end) end
end

function CB:OnInstanceSuspend()
    self:StopWatch()
    self:StopMeter()
end

-- What was due to be said inside is said now.
function CB:OnInstanceResume()
    self:CheckZone()
    for key, t in pairs(self.session.talk) do
        local held = t.held or {}
        t.held = nil
        for what in pairs(held) do self:Plan(key, t, what, 2 + math.random() * 5) end
    end
    self:RecallDeaths()
end

if CreateFrame then
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS" }) do
        events:RegisterEvent(event)
    end
    CB.events = events
    events:SetScript("OnEvent", function(_, event, ...)
        if event == "PARTY_KILL" or event == "UNIT_DIED" then
            pcall(CB.OnEvent, CB, event, ...)
        else
            pcall(CB.CheckZone, CB)
        end
    end)
end

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["CityBosses.lua"] = function() return { CB = CB, direct = direct, indirect = indirect } end
