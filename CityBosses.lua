-- City leaders slain (Thrall, Bolvar...): when a raid kills the leader of an enemy capital, the
-- kill is credited to the guild with the most members in that raid. Shown in the War Room (the
-- eight leaders, this week), beside the Gurubashi Arena in the ranking, and in a guild's tooltip there; not part of the guild rating,
-- no capture, no victory. Weekly, emptied at the reset.
--
-- Who speaks: only members of that guild. Each one counts the raid, keeps the kill at once, waits
-- its turn in the raid list to tell it, and stays silent when a guild mate was heard meanwhile.
-- Wire (last of all in the relay, as the Gurubashi Arena: SyncRelay ARENA):
--   BC  1:<pool>:<ts>:<A|H>:<teller>:<boss>:<members>:<guild>     faction, guild: the killers'
-- and the catch-up of SideBoards.lua (board "B"). A client before 2.9.0 drops both unread.
-- Trust: the guild our ranking (or the all-time board) knows for the teller, else his own word
-- first-hand. A telling never erases another guild's: both stay, and the choice between two guilds
-- that claim one kill is made when reading (Fold): the same on every client once each knows the
-- tellers' guilds. Up to TELLINGS of one guild's are kept: a teller may leave his guild later, and a
-- client that learns the kill then believes it by the others.
--
-- Detection, outdoors only. Two ways, whichever comes first (the game may hide one from addons):
--   1. PARTY_KILL names the victim: the kill is our group's.
--   2. a leader seen alive, marked for our group, then seen dead (or named by UNIT_DIED).
-- Both read the creature number out of the GUID; what the game hides is counted (GetStats).
Overlord = Overlord or {}
local CB = Overlord.CityBosses or {}
Overlord.CityBosses = CB
local SB = Overlord.SideBoards

-- side: the capital's own faction. maps: the city map, Classic number then Retail's.
CB.LIST = {
    { id = 1748,  key = "BOLVAR",      side = "Alliance", maps = { 1453, 84 } },
    { id = 2784,  key = "MAGNI",       side = "Alliance", maps = { 1455, 87 } },
    { id = 7937,  key = "MEKKATORQUE", side = "Alliance", maps = { 1455, 87 } },
    { id = 7999,  key = "TYRANDE",     side = "Alliance", maps = { 1457, 89 } },
    { id = 4949,  key = "THRALL",      side = "Horde",    maps = { 1454, 85 } },
    { id = 10540, key = "VOLJIN",      side = "Horde",    maps = { 1454, 85 } },
    { id = 3057,  key = "CAIRNE",      side = "Horde",    maps = { 1456, 88 } },
    { id = 10181, key = "SYLVANAS",    side = "Horde",    maps = { 1458, 90, 998 } },
}
CB.byId, CB.sideByMap = {}, {}
for _, boss in ipairs(CB.LIST) do
    CB.byId[boss.id] = boss
    for _, map in ipairs(boss.maps) do CB.sideByMap[map] = boss.side end
end

-- (As many as the catch-up can page. A week holds some dozens of kills; nothing leaves below this.)
CB.ROWS_MAX = 900
CB.PAGE_ROWS = 20
CB.TELLINGS = 3
CB.LIVE_SEC = 180
CB.FRESH_SEC = 60
-- Two rows for one leader closer than this are the same kill told twice.
CB.SPACING_SEC = 900
-- Told by two guilds: one kill is told within seconds by both, so further apart than this they are
-- two kills (the leader of another layer).
CB.GUILDS_SEC = 180
-- Seconds from one telling to the next; and between two members of the raid list.
CB.ANNOUNCE_AGAIN = { 30, 45, 45 }
-- The relay did not take it (a busy queue): tried again that much later.
CB.REFUSED_SEC = 15
CB.TURN_SEC = 1.4
-- A leader seen alive this long ago at most, then dead: the death is new.
CB.SEEN_SEC = 30
CB.FOLD_TTL = 30
CB.stats = { refused = {}, evicted = 0, trimmed = 0, hidden = 0, kills = 0 }

local function T(key, fallback)
    local L = Overlord.L
    return (L and L[key]) or fallback
end

function CB:Name(id)
    local boss = self.byId[id]
    return boss and T("CITYBOSS_" .. boss.key, boss.key) or tostring(id)
end

local function WeekStart()
    local lb = Overlord.Leaderboard
    return math.floor(tonumber(lb and lb.GetCurrentCampaignStart and lb:GetCurrentCampaignStart()) or 0)
end

local function Sanitize(guild)
    local op = Overlord.Outpost
    if type(guild) ~= "string" or guild:find("[|=:,;%c]") or not (op and op.SanitizeGuildName) then return "" end
    return op:SanitizeGuildName(guild) or ""
end

local function OwnGuild()
    local op = Overlord.Outpost
    return op and op.GetLocalPlayerGuild and op:GetLocalPlayerGuild() or ""
end

-- ---------------------------------------------------------------- the week's kills

function CB:Refused(why)
    self.stats.refused[why] = (self.stats.refused[why] or 0) + 1
    return false, why
end

function CB:Store()
    if not OverlordDB then return nil end
    OverlordDB.cityBosses = type(OverlordDB.cityBosses) == "table" and OverlordDB.cityBosses or {}
    local pool, week = SB.Pool(), WeekStart()
    -- (The week not known yet, at login: nothing is read, and above all nothing is emptied.)
    if week <= 0 then return nil end
    local s = OverlordDB.cityBosses[pool]
    local same = type(s) == "table" and type(s.rows) == "table" and (s.week == week
        or (week > 0 and (tonumber(s.week) or 0) > 0 and Overlord.CampaignEpochsMatch
            and Overlord:CampaignEpochsMatch(s.week, week)))
    if not same then
        s = { week = week, rows = {} }
        OverlordDB.cityBosses[pool] = s
        self:Changed()
    end
    -- Once a session: what a damaged save holds leaves, the rest of the week stays.
    if self.checked ~= s then
        self.checked = s
        for key, row in pairs(s.rows) do
            if type(row) ~= "table" or not self.byId[row.boss] or not SB.Int(row.ts) or not SB.Int(row.members)
                or type(row.teller) ~= "string" or type(row.guild) ~= "string" or not SB.CodeOf(row.faction) then
                s.rows[key] = nil
            end
        end
    end
    return s, week
end

function CB:Changed()
    self._fold = nil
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

local function Key(row)
    return row.boss .. "|" .. row.ts .. "|" .. row.teller:lower() .. "|" .. row.guild:lower()
end

-- Of two tellings of one kill: the larger count (a teller may not see every guild of the raid),
-- then the first one. The same choice on every client, whatever came first.
local function Stronger(a, b)
    if a.members ~= b.members then return a.members > b.members end
    if a.ts ~= b.ts then return a.ts < b.ts end
    if a.guild ~= b.guild then return a.guild < b.guild end
    return a.teller < b.teller
end

-- "yes": the ranking or our own roster knows the teller in that guild; "no": in another one;
-- "side": on the other side; "wait": nobody knows his guild yet.
function CB:Judge(row)
    local lb = Overlord.Leaderboard
    local info = lb and type(lb.playerInfo) == "table" and lb.playerInfo[row.teller] or nil
    local faction = info and info.faction
    if (faction == "Alliance" or faction == "Horde") and faction ~= row.faction then return "side" end
    local guild = Sanitize(lb and lb.GetHotPlayerGuildState and lb:GetHotPlayerGuildState(row.teller) or "")
    local lifetime = guild == "" and Overlord.Lifetime
    if lifetime and lifetime.Guild then
        local known, side = lifetime:Guild(row.teller)
        if side and side ~= row.faction then return "side" end
        guild = Sanitize(known or "")
    end
    if guild ~= "" then return guild:lower() == row.guild:lower() and "yes" or "no" end
    if row.faction == Overlord.PlayerFaction and OwnGuild():lower() == row.guild:lower()
        and lb and lb.IsLocalGuildRosterMember and lb:IsLocalGuildRosterMember(row.teller) then
        return "yes"
    end
    return "wait"
end

-- How far a row is believed: 2 its teller is of that guild (kept once known: he may leave it later),
-- 1 his own word, heard from him, 0 waiting.
local function Level(row)
    if row.trusted then return 2 end
    local verdict = CB:Judge(row)
    if verdict == "yes" then
        row.trusted = true
        return 2
    end
    return verdict == "wait" and row.heard and 1 or 0
end

-- The kill another row tells too, for the same guild.
local function SameKill(a, b)
    return a.boss == b.boss and a.faction == b.faction and math.abs(a.ts - b.ts) < CB.SPACING_SEC
        and a.guild:lower() == b.guild:lower()
end

-- how: "own", "author" (heard from the teller himself) or "content" (passed on or caught up).
function CB:AddRow(bossId, ts, faction, teller, members, guild, how)
    local boss = self.byId[SB.Int(bossId) or 0]
    if not boss then return self:Refused("boss") end
    ts, members = SB.Int(ts) or 0, SB.Int(members) or 0
    local s, week = self:Store()
    if not s then return self:Refused("store") end
    if week <= 0 or ts < week or ts > SB.ServerNow() + 60 then return self:Refused("date") end
    if (faction ~= "Alliance" and faction ~= "Horde") or faction == boss.side then return self:Refused("faction") end
    if members < 1 or members > 40 then return self:Refused("members") end
    if SB.Canonical(teller) ~= teller then return self:Refused("name") end
    if guild == "" or Sanitize(guild) ~= guild then return self:Refused("guild") end
    local sync = Overlord.Sync
    if how ~= "own" and sync and sync.IsDeniedKillContributor and sync:IsDeniedKillContributor(teller) then
        return self:Refused("blocked")
    end
    local row = { boss = boss.id, ts = ts, faction = faction, teller = teller, members = members, guild = guild,
        trusted = how == "own" or nil, heard = how == "author" or nil }
    if not row.trusted and self:Judge(row) == "side" then return self:Refused("content") end
    local key = Key(row)
    local old = s.rows[key]
    if old then
        if old.trusted or not (row.trusted or row.heard and not old.heard) then return false, "known" end
        row.members = math.max(row.members, old.members)
    end
    local level, better = Level(row), 0
    for other, kept in pairs(s.rows) do
        if other ~= key and SameKill(kept, row) then
            local theirs = Level(kept)
            if theirs > 0 and (theirs > level or (theirs == level and Stronger(kept, row))) then
                -- (Told already, and better, by this teller or by enough others: a copy waiting here
                -- has nothing left to wait for.)
                better = better + (kept.teller == teller and self.TELLINGS or 1)
                if better >= self.TELLINGS then
                    if old then s.rows[key] = nil end
                    return false, "known"
                end
            end
        end
    end
    s.rows[key] = row
    self:Trim(s)
    self:Changed()
    return s.rows[key] ~= nil
end

-- A full week: the rows still waiting go first, then a kill's second and third tellings, then the
-- kills of the guild that holds the most, its oldest first: no guild, and nobody naming one, pushes
-- another's kills out.
function CB:Trim(s)
    local n = 0
    for _ in pairs(s.rows) do n = n + 1 end
    if n <= self.ROWS_MAX then return end
    -- rank: 3 waiting, 2 a kill told better by another row, 1 the only telling of a kill.
    local rank, held, top, byBoss = {}, {}, 1, {}
    for key, row in pairs(s.rows) do
        rank[key] = not row.trusted and Level(row) == 0 and 3 or 1
        top = math.max(top, rank[key])
        byBoss[row.boss] = byBoss[row.boss] or {}
        table.insert(byBoss[row.boss], row)
    end
    if top == 1 then
        for key, row in pairs(s.rows) do
            for _, other in ipairs(byBoss[row.boss]) do
                if other ~= row and SameKill(other, row) and Stronger(other, row) then
                    rank[key], top = 2, 2
                    break
                end
            end
        end
    end
    for key, row in pairs(s.rows) do
        if rank[key] == top then
            local group = row.faction .. row.guild:lower()
            held[group] = (held[group] or 0) + 1
        end
    end
    local victim, at, most
    for key, row in pairs(s.rows) do
        if rank[key] == top then
            local count = held[row.faction .. row.guild:lower()]
            local better
            if not victim then better = true
            elseif count ~= most then better = count > most
            elseif row.ts ~= at.ts then better = row.ts < at.ts
            else better = key < victim end
            if better then victim, at, most = key, row, count end
        end
    end
    s.rows[victim] = nil
    local counter = top == 1 and "evicted" or "trimmed"
    self.stats[counter] = self.stats[counter] + 1
end

local function Newest(a, b)
    if a.ts ~= b.ts then return a.ts > b.ts end
    return Key(a) < Key(b)
end

-- The kills believed, newest first, by leader and by guild, and their checksum. Waiting rows are
-- judged again here (the ranking may have learnt the teller's guild since).
-- Most kills first; of two equal guilds, the one that got there first.
local function RankBefore(a, b)
    if a.kills ~= b.kills then return a.kills > b.kills end
    if a.last ~= b.last then return a.last < b.last end
    return a.faction .. a.guild < b.faction .. b.guild
end

function CB:Fold()
    local now = GetTime and GetTime() or 0
    local s = self:Store()
    local f = self._fold
    if f and now - f.at < self.FOLD_TTL then return f end
    f = { at = now, all = {}, list = {}, byBoss = {}, byGuild = {}, ranking = {}, sum = 0, waiting = 0 }
    local believed, levels = {}, {}
    for _, row in pairs(s and s.rows or {}) do
        levels[row] = Level(row)
        if levels[row] > 0 then believed[#believed + 1] = row else f.waiting = f.waiting + 1 end
    end
    table.sort(believed, function(a, b)
        if levels[a] ~= levels[b] then return levels[a] > levels[b] end
        return Stronger(a, b)
    end)
    -- Strongest first. f.all: the tellings kept per kill and guild (one per teller, TELLINGS at most),
    -- what the neighbours are told (it does not depend on what we choose). f.list: one guild per kill,
    -- by its strongest telling, what is shown and counted.
    local kills, shown = {}, {}
    for _, row in ipairs(believed) do
        local ofBoss = kills[row.boss]
        if not ofBoss then
            ofBoss = {}
            kills[row.boss], shown[row.boss] = ofBoss, {}
        end
        local kill
        for _, known in ipairs(ofBoss) do
            if SameKill(known.row, row) then kill = known break end
        end
        if not kill then
            kill = { row = row, n = 0, tellers = {} }
            ofBoss[#ofBoss + 1] = kill
            local taken = false
            for _, other in ipairs(shown[row.boss]) do
                taken = taken or math.abs(other.ts - row.ts) < self.GUILDS_SEC
            end
            if not taken then
                table.insert(shown[row.boss], row)
                f.list[#f.list + 1] = row
            end
        end
        if kill.n >= self.TELLINGS or kill.tellers[row.teller] then
            s.rows[Key(row)] = nil
        else
            kill.n, kill.tellers[row.teller] = kill.n + 1, true
            f.all[#f.all + 1] = row
            f.sum = (f.sum + SB.Hash(Key(row) .. "|" .. row.members)) % 2147483629
        end
    end
    local ranked = {}
    table.sort(f.all, Newest)
    table.sort(f.list, Newest)
    for _, row in ipairs(f.list) do
        f.byBoss[row.boss] = f.byBoss[row.boss] or {}
        table.insert(f.byBoss[row.boss], row)
        -- (A name may exist on both sides: two guilds.)
        local key = row.faction .. "|" .. row.guild:lower()
        f.byGuild[key] = (f.byGuild[key] or 0) + 1
        local entry = ranked[key]
        if not entry then
            entry = { guild = row.guild, faction = row.faction, kills = 0, last = row.ts }
            ranked[key] = entry
            f.ranking[#f.ranking + 1] = entry
        end
        entry.kills = entry.kills + 1
    end
    table.sort(f.ranking, RankBefore)
    self._fold = f
    return f
end

-- The guilds that slew leaders this week, best first: { guild, faction, kills, last }.
function CB:Ranking() return self:Fold().ranking end

-- How many leaders a guild has slain this week. faction nil: both guilds of that name.
function CB:GuildCount(guild, faction)
    if type(guild) ~= "string" then return 0 end
    local count, key = self:Fold().byGuild, "|" .. guild:lower()
    if faction then return count[faction .. key] or 0 end
    return (count["Alliance" .. key] or 0) + (count["Horde" .. key] or 0)
end

function CB:GetStats()
    local f = self:Fold()
    return #f.list, f.waiting, self.stats.refused, self.stats.evicted, self.stats.hidden, self.stats.trimmed
end

-- ---------------------------------------------------------------- network

-- Row text of the catch-up: "<ts>,<boss>,<A|H>,<members>,<teller>,<guild>".
local function RowText(row)
    return string.format("%d,%d,%s,%d,%s,%s", row.ts, row.boss, SB.CodeOf(row.faction), row.members, row.teller, row.guild)
end

local function TakeText(entry, from)
    local ts, boss, code, members, teller, guild = strsplit(",", entry, 6)
    if from and teller ~= from then return SB:Refused("not-his") end
    return (CB:AddRow(boss, ts, SB.FactionOf(code), teller, members, guild or "", "content"))
end

SB:Register({
    id = "B",
    PAGE_ROWS = CB.PAGE_ROWS,
    PAGES_MAX = math.ceil(CB.ROWS_MAX / CB.PAGE_ROWS),
    -- Our own last kill goes with every ask: told live on a busy evening, nobody may have heard it.
    own = function()
        local sync = Overlord.Sync
        local me = sync and sync.GetPlayerFullName and sync:GetPlayerFullName()
        for _, row in ipairs(CB:Fold().all) do
            if row.teller == me then return RowText(row) end
        end
        return ""
    end,
    takeOwn = TakeText,
    period = WeekStart,
    digest = function()
        local f = CB:Fold()
        return #f.all, f.sum
    end,
    pages = function() return math.ceil(#CB:Fold().all / CB.PAGE_ROWS) end,
    page = function(n)
        local rows, list = {}, CB:Fold().all
        for i = (n - 1) * CB.PAGE_ROWS + 1, math.min(n * CB.PAGE_ROWS, #list) do
            rows[#rows + 1] = RowText(list[i])
        end
        return rows
    end,
    take = function(entry) return TakeText(entry) end,
})

local function Parse(payload)
    local version, pool, ts, code, teller, boss, members, guild = strsplit(":", payload, 8)
    if version ~= "1" or pool ~= SB.Pool() then return nil end
    ts = SB.Int(ts)
    if not ts or ts > SB.ServerNow() + 60 or SB.ServerNow() - ts > CB.LIVE_SEC then return nil end
    return ts, SB.FactionOf(code), teller, SB.Int(boss), SB.Int(members), guild or ""
end

function CB:Broadcast(row)
    local net = SB.Net()
    if not net or not net.Broadcast then return false end
    return (net:Broadcast("BC", string.format("1:%s:%d:%s:%s:%d:%d:%s", SB.Pool(), row.ts, SB.CodeOf(row.faction),
        row.teller, row.boss, row.members, row.guild)) or 0) > 0
end

function CB:OnReceive(kind, payload, sender, channel)
    if kind ~= "BC" or channel ~= "BETA" or type(payload) ~= "string" or not SB.Net() then return end
    local ts, faction, teller, boss, members, guild = Parse(payload)
    if not ts then return self:Refused("stale") end
    local author = SB.FirstHand() and SB.Canonical(sender) == teller and SB.ServerNow() - ts <= self.FRESH_SEC
    -- (A guild mate told our kill: ours need not be told again, see Report.)
    local own = OwnGuild()
    if own ~= "" and boss and members and faction == Overlord.PlayerFaction and guild:lower() == own:lower()
        and SB.Canonical(teller) ~= (Overlord.Sync and Overlord.Sync:GetPlayerFullName()) then
        self.mates = self.mates or {}
        local last = self.mates[boss]
        if not last or ts - last.ts >= self.SPACING_SEC or members > last.members then
            self.mates[boss] = { ts = ts, members = members }
        end
    end
    if self:AddRow(boss, ts, faction, teller, members, guild, author and "author" or "content") then
        self:TellGuild(boss, guild, faction, ts)
    end
end

-- What the member-list chain may pass on (SyncDirectory): a kill our own board took, told lately.
-- Second value: its teller's guild is still unknown here.
function CB:ChainKey(payload)
    if type(payload) ~= "string" then return nil end
    local ts, faction, teller, boss, members, guild = Parse(payload)
    if not ts or not faction or type(teller) ~= "string" or not boss then return nil end
    local s = self:Store()
    local row = s and s.rows[Key({ boss = boss, ts = ts, teller = teller, guild = guild })]
    if not row or row.members ~= members or row.faction ~= faction then return nil end
    local level = Level(row)
    if level == 0 and self:Judge(row) ~= "wait" then return nil end
    return "BC|" .. boss .. "|" .. math.floor(ts / self.SPACING_SEC) .. "|" .. guild:lower(), level < 2
end

-- ---------------------------------------------------------------- a kill

-- One chat line for our own guild, once per kill, and only for a kill the week counts as ours.
function CB:TellGuild(bossId, guild, faction, ts)
    local own = OwnGuild()
    if own == "" or faction ~= Overlord.PlayerFaction or guild:lower() ~= own:lower() then return end
    local ours = false
    for _, row in ipairs(self:Fold().byBoss[bossId] or {}) do
        ours = ours or (row.faction == faction and row.guild:lower() == own:lower() and math.abs(row.ts - ts) < self.SPACING_SEC)
    end
    if not ours then return end
    self.toldAt = self.toldAt or {}
    local last = self.toldAt[bossId]
    if last and math.abs(ts - last) < self.SPACING_SEC then return end
    self.toldAt[bossId] = ts
    if Overlord.PrintNotification then
        Overlord:PrintNotification("|cFFFFD100[Overlord]|r "
            .. string.format(T("CITYBOSS_GUILD_CHAT", "Your guild has slain %s!"), self:Name(bossId)))
    end
end

-- The guilds of our group, by the members we can name: ours from its roster, the others from the
-- game (players near us) or our ranking.
function CB:CountGuilds()
    local counts, names = {}, {}
    local lb, sync = Overlord.Leaderboard, Overlord.Sync
    local own = OwnGuild()
    local function add(guild)
        guild = Sanitize(guild)
        if guild == "" then return end
        local key = guild:lower()
        counts[key] = (counts[key] or 0) + 1
        names[key] = names[key] or guild
    end
    local function unit(token)
        if not UnitExists(token) then return end
        local known, name = pcall(sync.CanonicalForeverNameFromUnit, sync, token)
        if not known or not SB.Readable(name) then name = nil end
        if own ~= "" and name and lb and lb.IsLocalGuildRosterMember and lb:IsLocalGuildRosterMember(name) then return add(own) end
        local guild = GetGuildInfo and GetGuildInfo(token)
        if SB.Readable(guild) and type(guild) == "string" and guild ~= "" then return add(guild) end
        if name and lb and lb.GetHotPlayerGuildState then add(lb:GetHotPlayerGuildState(name) or "") end
    end
    if IsInRaid and IsInRaid() then
        for i = 1, 40 do unit("raid" .. i) end
    else
        add(own)
        for i = 1, 4 do unit("party" .. i) end
    end
    return counts, names
end

-- A leader fell to our group. Every member sees the notice; the members of the largest guild
-- report it, each at its turn.
function CB:OnKill(bossId)
    local boss = self.byId[bossId]
    local faction = Overlord.PlayerFaction
    if not boss or (faction ~= "Alliance" and faction ~= "Horde") or faction == boss.side then return false end
    local ts = SB.ServerNow()
    self.killedAt = self.killedAt or {}
    local before = self.killedAt[bossId]
    if before and ts - before < self.SPACING_SEC and before >= WeekStart() then return false end
    self.killedAt[bossId] = ts
    self.stats.kills = self.stats.kills + 1
    local own = Sanitize(OwnGuild())
    local counts, names = self:CountGuilds()
    local best = 0
    for _, n in pairs(counts) do best = math.max(best, n) end
    local mine = own ~= "" and counts[own:lower()] or 0
    local winner
    for key, n in pairs(counts) do
        if n == best and (not winner or key == own:lower() or (winner ~= own:lower() and key < winner)) then winner = key end
    end
    if UIErrorsFrame and UIErrorsFrame.AddMessage then
        UIErrorsFrame:AddMessage(winner and string.format(T("CITYBOSS_KILL", "%s has fallen to <%s>!"), self:Name(bossId), names[winner])
            or string.format(T("CITYBOSS_KILL_NOGUILD", "%s has fallen!"), self:Name(bossId)), 1, 0.82, 0)
    end
    if mine == 0 or mine < best then return false end
    local sync = Overlord.Sync
    local row = { boss = bossId, ts = ts, faction = faction, guild = own, members = math.min(40, mine),
        teller = sync and sync.GetPlayerFullName and sync:GetPlayerFullName() or "" }
    -- (Kept at once: nothing that happens before our turn loses it, the catch-up would spread it.)
    if not self:AddRow(row.boss, row.ts, row.faction, row.teller, row.members, row.guild, "own") then return false end
    self:TellGuild(row.boss, row.guild, row.faction, row.ts)
    local turn = UnitInRaid and UnitInRaid("player")
    turn = type(turn) == "number" and turn or 0
    if C_Timer and C_Timer.After then
        -- (A copy takes a second or two to cross the relay: time for the next one to hear it. Within
        -- FRESH_SEC, or our word would no longer be first-hand.)
        C_Timer.After(1 + turn * self.TURN_SEC, function() CB:Report(row, 0) end)
    else
        self:Broadcast(row)
    end
    return true
end

-- Our kill told, then again for those who missed it, while it is live. said: how many times it was.
-- In an instance nothing is said: it waits for the way out. A telling the relay refused is none.
function CB:Report(row, said)
    local age = SB.ServerNow() - row.ts
    if age > self.LIVE_SEC - 5 then return end
    local mate = self.mates and self.mates[row.boss]
    if mate and math.abs(mate.ts - row.ts) < self.SPACING_SEC and mate.members >= row.members then return end
    local gap = 30
    if not Overlord.InstanceSuspended then
        if self:Broadcast(row) then
            said = said + 1
            gap = self.ANNOUNCE_AGAIN[said]
        else
            gap = self.REFUSED_SEC
        end
    end
    if gap and C_Timer and C_Timer.After then
        C_Timer.After(gap, function() CB:Report(row, said) end)
    end
end

-- ---------------------------------------------------------------- detection

-- The leader a creature GUID names ("Creature-0-<>-<>-<>-<number>-<>"), or nil.
function CB:BossOf(guid)
    if not SB.Readable(guid) then
        if guid ~= nil then self.stats.hidden = self.stats.hidden + 1 end
        return nil
    end
    if type(guid) ~= "string" then return nil end
    local id = guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    return id and self.byId[tonumber(id)] and tonumber(id) or nil
end

local function Read(fn, unit)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, unit)
    if not ok or not SB.Readable(value) then return nil end
    return value
end

local watched = { "target", "focus", "mouseover", "targettarget", "boss1", "boss2", "boss3", "boss4", "boss5" }
for i = 1, 40 do watched[#watched + 1] = "nameplate" .. i end
for i = 1, 40 do watched[#watched + 1] = "raid" .. i .. "target" end

-- Once a second in an enemy capital, nothing elsewhere.
function CB:Scan()
    if Overlord.InstanceSuspended or not self.watching then return self:StopWatch() end
    local now = GetTime()
    if Read(UnitAffectingCombat, "player") then self.foughtAt = now end
    for _, unit in ipairs(watched) do
        if UnitExists(unit) then
            local guid = UnitGUID(unit)
            local id = SB.Readable(guid) and self:BossOf(guid) or nil
            if id then
                local seen = self.seen[guid]
                if Read(UnitIsDead, unit) == true then
                    if seen then self:Died(guid, id) end
                else
                    if not seen then
                        seen = { id = id }
                        self.seen[guid] = seen
                    end
                    seen.at = now
                    -- Marked for another group by the game: its kill, not ours.
                    local denied = Read(UnitIsTapDenied, unit)
                    if denied ~= nil then seen.ours = not denied end
                end
            end
        end
    end
end

-- A leader this client saw alive is dead.
function CB:Died(guid, id)
    local seen = self.seen[guid]
    self.seen[guid] = nil
    local now = GetTime()
    if not seen or not seen.ours or now - seen.at > self.SEEN_SEC then return false end
    if not self.foughtAt or now - self.foughtAt > self.SEEN_SEC then return false end
    return self:OnKill(id)
end

function CB:OnEvent(event, first, second)
    if event == "PARTY_KILL" then
        local id = self:BossOf(second)
        if id then
            self.seen[second] = nil
            self:OnKill(id)
        end
    elseif event == "UNIT_DIED" then
        local id = self:BossOf(first)
        if id then self:Died(first, id) end
    end
end

function CB:StopWatch()
    if self.ticker then self.ticker:Cancel() end
    self.ticker, self.watching, self.foughtAt, self.seen = nil, nil, nil, {}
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
    self.events:RegisterEvent("PARTY_KILL")
    -- (A client without this event refuses the name.)
    pcall(self.events.RegisterEvent, self.events, "UNIT_DIED")
    if C_Timer and C_Timer.NewTicker then self.ticker = C_Timer.NewTicker(1, function() CB:Scan() end) end
end

function CB:OnInstanceSuspend() self:StopWatch() end
function CB:OnInstanceResume() self:CheckZone() end

CB.seen = {}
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
Overlord.MemoryParts["CityBosses.lua"] = function() return { CB = CB, watched = watched } end
