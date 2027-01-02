-- City leaders slain (CityBosses.lua): every guild seen fighting the leader is credited, whatever its
-- size; the same set of names on every client whatever the order, the repeats and the cuts; silence per
-- name; the list in the chat, once; what the game hides from addons. Real Sync + Relay.
assert(loadfile("tests/forever_beta_integration.test.lua"))()
assert(loadfile("SideLocales.lua"))()
assert(loadfile("Campaign.lua"))()
assert(loadfile("SideBoards.lua"))()
assert(loadfile("CityBosses.lua"))()
local CB, SB, lb, s, C = Overlord.CityBosses, Overlord.SideBoards, Overlord.Leaderboard, Overlord.Sync, Overlord.Campaign
local server, clock = 1790300100, 1000
local campaign = server - 200000
Overlord.GetCurrentCampaignStartTs = function() return campaign end
lb.GetCurrentCampaignStart = function() return campaign end
GetServerTime = function() return server end
GetTime = function() return clock end
Overlord.ServerNow = function() return server end
Overlord.PlayerFaction, Overlord.InstanceSuspended = "Alliance", false
local POOL = SB.Pool()
CB.events = { RegisterEvent = function() end, UnregisterEvent = function() end }
local THRALL, VOLJIN, CAIRNE, BOLVAR = 4949, 10540, 3057, 1748
local function guid(id, n) return "Creature-0-64978-0-" .. (n or 800347) .. "-" .. id .. "-9162FA3A6D" end

-- The siege, as the register would give it: city, from, to. fallen: its step of the fall, made by the
-- one who saw it (C.Fall, red counts them) or heard before the guilds (hear).
local siege, fallen, red
Overlord.Fronts.CAMPAIGN = true
C.SiegeOf = function(_, c) if siege and c == "K" then return siege[1], siege[2], siege[3] end end
C.Siege = function(_, c) if siege and c == "K" and Overlord.ServerNow() < siege[3] and not fallen then return siege[1] end end
C.FallenCity = function(_, c) if siege and c == "K" and fallen then return siege[1], fallen end end
C.Fall = function(_, c, ts)
    if not siege or c ~= "K" or ts < siege[2] or ts >= siege[3] or fallen then return nil end
    fallen, red = ts, red + 1
    return { ts = ts }
end
local heardStep = false
local chat = {}
Overlord.PrintNotification = function(_, text) chat[#chat + 1] = text end
Overlord.FactionChatIcon = function(_, faction) return "(" .. faction .. ") " end
CB.CityName = function() return "Orgrimmar" end
local notice = 0
UIErrorsFrame = { AddMessage = function() notice = notice + 1 end }

-- Timers, and what is sent. refuse: the relay takes nothing.
local timers, sent, refuse, tv = {}, {}, false, 0
C_Timer = { After = function(delay, fn) timers[#timers + 1] = { at = clock + delay, fn = fn } end,
    NewTicker = function(every, fn)
        local t = { every = every, fn = fn, next = clock + every }
        timers[#timers + 1] = { at = clock + every, tick = t }
        t.Cancel = function() t.off = true end
        return t
    end }
local function go(seconds)
    for _ = 1, seconds do
        clock, server = clock + 1, server + 1
        local list = timers
        timers = {}
        for _, t in ipairs(list) do
            if t.at > clock then timers[#timers + 1] = t
            elseif t.tick then
                if not t.tick.off then t.tick.fn() t.at = clock + t.tick.every timers[#timers + 1] = t end
            else t.fn() end
        end
    end
end
local realNet = Overlord.Relay
local targeted = false
local function stubNet(on)
    Overlord.Relay = on and setmetatable({ Broadcast = function(_, kind, payload)
        if refuse then return 0 end
        sent[#sent + 1] = { kind, payload, at = clock }
        return 1
    end, IsTargetedDispatch = function() return targeted end }, { __index = realNet }) or realNet
end
stubNet(true)
s.BroadcastStep = function() tv = tv + 1 end
s.WasStepHeard = function() return heardStep end
local ownGuild = "Iron Vanguard"
Overlord.GetLocalGuildIdentity = function() return ownGuild end
lb.IsLocalGuildRosterMember = function() return false end
s.GetMapPeerFaction = function(_, name) return name:find("Horde") and "Horde" or "Alliance" end
math.random = function(a) return a and 1 or 0 end

-- The game: players and leaders by token.
local units, inRaid, raidIndex = {}, true, 1
local SECRET = setmetatable({}, { __lt = function() error("a hidden value was compared") end,
    __eq = function() error("a hidden value was compared") end })
issecretvalue = function(v) return rawequal(v, SECRET) end
local function field(name) return function(u) return units[u] and units[u][name] end end
UnitExists = function(u) return units[u] ~= nil end
UnitGUID, UnitIsDead, UnitAffectingCombat = field("guid"), field("dead"), field("combat")
UnitIsVisible, UnitFactionGroup = field("visible"), field("faction")
UnitIsPlayer = function(u) return units[u] ~= nil and units[u].name ~= nil end
GetGuildInfo = function(u) return units[u] and units[u].guild end
UnitDetailedThreatSituation = function(u, mob)
    assert(not mob:find("target$") or mob == "target", "threat asked through " .. mob)
    local raw = units[u] and units[u].raw
    if raw == nil then return end
    return false, 0, 1, 1, raw
end
UnitThreatSituation = function(u) return units[u] and units[u].state end
IsInRaid = function() return inRaid end
IsInGroup = function() return inRaid end
UnitInRaid = function() return inRaid and raidIndex or nil end
local nameOf = s.CanonicalForeverNameFromUnit
s.CanonicalForeverNameFromUnit = function(self, u) return units[u] and units[u].name or nameOf(self, u) end
Overlord.SafeGetUnitName = function(_, u) return units[u] and units[u].name end
local people = 0
local function player(guild, more)
    people = people + 1
    local u = { name = "Person N" .. string.char(97 + people % 26) .. string.char(97 + math.floor(people / 26) % 26), guid = "Player-1-" .. people,
        guild = guild, faction = "Alliance", combat = true, visible = true }
    for k, v in pairs(more or {}) do u[k] = v end
    return u
end
local here = 1454
C_Map.GetBestMapForUnit = function() return here end
local function reset()
    OverlordDB.cityBosses, CB._fold, CB.checked, CB.paintDue = nil, nil, nil, nil
    for k in pairs(CB.session) do CB.session[k] = nil end
    for _, k in ipairs({ "talk", "fell", "slain", "news", "seen", "sight", "proven", "near", "guilds", "done", "dates" }) do CB.session[k] = {} end
    if CB.ticker then CB.ticker:Cancel() end
    CB.ticker, CB.watching = nil, nil
    timers, sent, chat, units, refuse, tv, red, notice = {}, {}, {}, {}, false, 0, 0, 0
    siege, fallen, C_DamageMeter, targeted, ownGuild, inRaid, raidIndex = nil, nil, nil, false, "Iron Vanguard", true, 1
    units.player = player("Iron Vanguard")
    here = 1454
end
local function enter() CB:CheckZone() assert(CB.watching, "not watching the enemy capital") end
-- /reload: the save stays, the rest is gone.
local function reload()
    local db = OverlordDB.cityBosses
    local keep = { siege, fallen, units, chat }
    reset()
    siege, fallen, units, chat = keep[1], keep[2], keep[3], keep[4]
    OverlordDB.cityBosses = db
end
local function names(kill) return table.concat(kill and kill.names or {}, ",") end
local function newest() return CB:Fold().list[1] end
local function hear(id, ts, list, un, from)
    if id == THRALL and siege then C:Fall("K", ts) end
    return CB:OnReceive("BC", "2:" .. POOL .. ":" .. id .. ":" .. ts .. ":" .. (un and 1 or 0) .. ":" .. (list or ""), from or "Ann Alpha", "BETA")
end
local function said(text)
    local n = 0
    for _, line in ipairs(sent) do if line[1] == "BC" and line[2]:find(text, 1, true) then n = n + 1 end end
    return n
end
local function inChat(text)
    local n = 0
    for _, line in ipairs(chat) do if line:find(text, 1, true) then n = n + 1 end end
    return n
end

-- ---------------------------------------------------------------- 1. the object
do
    reset()
    local facts = {}
    for i = 1, 60 do facts[i] = { THRALL, server - 5000 - i % 7 * 300, i % 9 == 0, { "Guild " .. i % 23, "Order " .. i } } end
    local function run(list)
        OverlordDB.cityBosses = nil
        for _, f in ipairs(list) do CB:Join(CB:Store(), f[1], f[2], f[3] or nil, f[4]) end
        CB:Changed()
        local fold, out = CB:Fold(), {}
        for _, k in ipairs(fold.list) do out[#out + 1] = k.boss .. k.ts .. tostring(k.un) .. names(k) end
        for _, e in ipairs(fold.ranking) do out[#out + 1] = e.place .. e.guild .. e.kills end
        return table.concat(CB:AllPieces(), "|") .. CB:Mark(CB:Store(), 0) .. table.concat(out, "|")
    end
    local seed = 1
    local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648 return math.floor(seed / 65536) % n + 1 end
    local function shuffled(list)
        local out = {}
        for i, f in ipairs(list) do out[i] = f end
        for i = #out, 2, -1 do local j = rnd(i) out[i], out[j] = out[j], out[i] end
        for i = 1, 20 do table.insert(out, rnd(#out), out[rnd(#out)]) end
        return out
    end
    local first = run(facts)
    for _ = 1, 50 do assert(run(shuffled(facts)) == first, "the order of arrival changes the result") end
    -- Floods past both caps.
    for i = 1, 400 do facts[#facts + 1] = { THRALL, server - 5000, false, { "Flood " .. i } } end
    for i = 1, 200 do facts[#facts + 1] = { CAIRNE, campaign + i * 900, false, { "Late" } } end
    for i = 1, 150 do facts[#facts + 1] = { VOLJIN, campaign + i * 900, false, { "Late" } } end
    first = run(facts)
    for _ = 1, 4 do assert(run(shuffled(facts)) == first, "a full table keeps what came first") end
    local rows = 0
    for _ in pairs(CB:Store().falls) do rows = rows + 1 end
    assert(rows == CB.FALLS_MAX and CB.stats.evicted > 0 and CB.stats.trimmed > 0, "the caps do not hold: " .. rows)
    -- Rebuilt from its own pieces; a name is never cut; 40 long names.
    OverlordDB.cityBosses = nil
    local long = {}
    for i = 1, 40 do long[i] = ("Гвардия Северного Ветра"):sub(1, 42) .. string.format("%03d", i) end
    table.insert(long, ("Ж"):rep(24))
    local row = CB:Join(CB:Store(), THRALL, server - 60, true, long)
    local pieces, mark = CB:Pieces(row), CB:Mark(CB:Store(), 0)
    OverlordDB.cityBosses = nil
    for i = #pieces, 1, -1 do
        assert(#pieces[i] <= 200 and CB:Valid("2:" .. POOL .. ":" .. pieces[i]), "a piece that is not taken: " .. pieces[i])
        CB:Take(pieces[i], false, false)
    end
    assert(CB:Mark(CB:Store(), 0) == mark and newest().rows[1].names[("Ж"):rep(24)] and #newest().names == 41, "the pieces do not give the row back")
end
-- Two rows of one leader on both sides of a slot's edge: one kill.
do
    reset()
    local edge = math.floor(server / 900) * 900 - 1800
    hear(THRALL, edge - 1, "Left Side") hear(THRALL, edge + 1, "Right Side")
    assert(#CB:Fold().list == 1 and names(newest()) == "Left Side,Right Side" and CB:GuildCount("Left Side") == 1, "a slot's edge made two kills")
    hear(THRALL, edge + 1000, "Right Side")
    assert(#CB:Fold().list == 2 and CB:GuildCount("right side", "Alliance") == 2 and CB:GuildCount("Right Side", "Horde") == 0)
    local r = CB:Fold().ranking
    assert(r[1].guild == "Right Side" and r[1].place == 1 and r[2].place == 2)
    hear(CAIRNE, edge, "Left Side,Third One,Fourth One")
    r = CB:Fold().ranking
    assert(r[1].guild == "Left Side" and r[1].place == 1 and r[2].place == 1 and r[3].place == 3 and r[4].place == 3, "equal guilds do not share a place")
    assert(CB:ByText(newest()) ~= "" and CB:ByText({ names = {} }) == Overlord.L.CITYBOSS_NO_GUILD and CB:ByText({ names = { "A", "B" } }) == "2 guilds"
        and CB:ByText({ names = { "A" } }) == "A")
end
-- What is refused: leader, date, names, version, pool. No limit of age.
do
    reset()
    for _, bad in ipairs({ "99:" .. server .. ":0:A", THRALL .. ":" .. campaign - 5 .. ":0:A", THRALL .. ":" .. server + 61 .. ":0:A",
        THRALL .. ":" .. server .. ":2:A", THRALL .. ":" .. server .. ":0:A,,B", THRALL .. ":" .. server .. ":0: A", THRALL .. ":" .. server .. ":0:A=B",
        THRALL .. ":nan:0:A", THRALL .. ":" .. server .. ":0:" .. ("x"):rep(97), THRALL .. ":" .. server .. ":0:A;B" }) do
        assert(not CB:Valid("2:" .. POOL .. ":" .. bad), "taken: " .. bad)
        CB:OnReceive("BC", "2:" .. POOL .. ":" .. bad, "Ann Alpha", "BETA")
    end
    assert(not CB:Valid("1:" .. POOL .. ":" .. THRALL .. ":" .. server .. ":0:A") and not CB:Valid("2:other:" .. THRALL .. ":" .. server .. ":0:A"))
    assert(#CB:Fold().list == 0 and CB.stats.refused.row == 10)
    hear(THRALL, campaign + 1, "Old One")
    assert(#CB:Fold().list == 1, "a death told late is refused")
    assert(CB:SideOf("2:x:" .. THRALL .. ":1:0:") == "Alliance" and CB:SideOf("2:x:" .. BOLVAR .. ":1:0:") == "Horde" and not CB:SideOf("junk"))
end
-- The save: a damaged one, one of another version, the week unknown for a moment, a new week.
do
    reset()
    hear(THRALL, server - 50, "Kept One")
    local st = CB:Store()
    st.falls.a, st.falls["5.4949"], st.proofs[THRALL], st.told = 5, { boss = THRALL, ts = 1, names = "x" }, 7, nil
    for _, row in pairs(st.falls) do if type(row) == "table" and type(row.names) == "table" then row.names["bad|name"] = 1 end end
    CB.checked, CB._fold = nil, nil
    assert(names(newest()) == "Kept One" and #CB:Fold().list == 1 and not st.proofs[THRALL] and st.told, "a damaged save broke the week")
    local week = campaign
    campaign = 0
    assert(CB:Store() == nil and #CB:Fold().list == 0 and CB:RecentMark() == "")
    campaign = week
    assert(CB:Store() == st and #CB:Fold().list == 1, "the week was emptied while its start was unknown")
    OverlordDB.cityBosses[POOL] = { week = campaign, rows = {} }
    assert(CB:Store().v == 2 and #CB:Fold().list == 0)
    hear(THRALL, server - 50, "Kept One")
    campaign = campaign + 7 * 86400
    assert(#CB:Fold().list == 0, "last week's kills are still shown")
    campaign = week
end

-- ---------------------------------------------------------------- 2. who fought him
local function thrall(token, more)
    units[token] = { guid = guid(THRALL), dead = false, combat = true }
    for k, v in pairs(more or {}) do units[token][k] = v end
end
local function dies(token)
    units[token].dead = true
    go(1)
end
-- A raid: one man of a one-man guild among them, a healer at state 0, hidden threat, an onlooker, a
-- raid beside ours without Overlord, his target.
do
    reset()
    siege = { 1454, server - 1200, server + 2400 }
    ownGuild = ""
    enter()
    units.target = nil
    thrall("nameplate3")
    units.raid1 = units.player
    units.player.raw = 50
    units.raid2 = player("Lone Wolf", { raw = 12 })
    units.raid3 = player("Hidden Healers", { raw = SECRET, state = 0 })
    units.raid4 = player("Onlookers", { raw = 0 })
    units.raid5 = player("Passers By")
    units.raid6 = player("Hidden Nobody", { raw = SECRET })
    units.raid7 = player(nil, { raw = 3 })
    units.nameplate7 = player("Other Raid", { raw = 9 })
    units.nameplate8 = player("Blood Oath", { raw = 9, faction = "Horde" })
    units.nameplate3target = player("The Tank")
    units.raid8 = player("Bad:Name", { raw = 9 })
    units.raid9 = player(SECRET, { raw = 9, visible = false })
    go(5)
    assert(CB.stats.plain > 0 and CB.stats.secret > 0 and CB.stats.unread == 2, "counters: unread " .. CB.stats.unread)
    assert((CB.stats.refused.guild or 0) >= 1, "a guild name refused is not counted")
    -- He leaves before the end, the list keeps him.
    units.raid2 = nil
    go(60)
    dies("nameplate3")
    assert(names(newest()) == "Hidden Healers,Lone Wolf,Other Raid,The Tank" and newest().un, "credited: " .. names(newest()))
    assert(red == 1 and notice == 0 and #sent == 0, "the fall is said at once, the guilds at our turn")
    go(3)
    assert(#sent == 1 and sent[1][2]:find(":1:Hidden Healers,Lone Wolf,Other Raid,The Tank", 1, true), "said: " .. tostring(sent[1] and sent[1][2]))
    assert(tv == 1, "the step of the fall was not told")
    go(220)
    assert(#sent == 2 and sent[2][2] == sent[1][2], "once more, and no more: " .. #sent)
    -- The corpse seen for minutes is not a second death.
    assert(#CB:Fold().list == 1 and CB.stats.deaths == 1)
end
-- Another raid's tag changes nothing; a witness who did not fight says it without a name, once heard nothing.
do
    reset()
    enter()
    units.target = { guid = guid(THRALL), dead = false }
    UnitIsTapDenied = function() return true end
    go(2)
    dies("target")
    assert(newest() and #newest().names == 0 and notice == 1, "a death seen by an onlooker is lost")
    go(3)
    assert(#sent == 1 and sent[1][2]:match(":0:$"), "a death nobody told is not told")
    reset()
    enter()
    units.target = { guid = guid(THRALL), dead = false }
    go(2)
    dies("target")
    hear(THRALL, server, "Somebody Else")
    go(60)
    assert(#sent == 0, "an onlooker repeats what was said")
end
-- PARTY_KILL and UNIT_DIED; the same death by both; another creature, a friendly leader; a hidden GUID.
do
    reset()
    enter()
    thrall("target")
    units.player.raw = 9
    go(2)
    CB:OnEvent("PARTY_KILL", "x", guid(THRALL))
    CB:OnEvent("UNIT_DIED", guid(THRALL))
    assert(CB.stats.deaths and #CB:Fold().list == 1 and names(newest()) == "Iron Vanguard")
    local n = CB.stats.deaths
    CB:OnEvent("PARTY_KILL", "x", guid(THRALL))
    CB:OnEvent("PARTY_KILL", "x", guid(BOLVAR))
    CB:OnEvent("PARTY_KILL", "x", guid(10696))
    assert(CB.stats.deaths == n, "one death counted twice, or one of ours")
    local hidden = CB.stats.hidden
    CB:OnEvent("PARTY_KILL", "x", SECRET)
    assert(CB.stats.hidden == hidden + 1)
    -- Outside a siege: one line for a guild named, once.
    assert(inChat("Your guild took part in slaying Thrall") == 1 and red == 0, table.concat(chat, "\n"))
    hear(THRALL, server, "Another One")
    assert(inChat("Your guild took part") == 1 and #chat == 1, "an announcement outside a siege")
    -- Not seen for more than half a minute: not our business.
    reset()
    enter()
    thrall("target")
    go(1)
    units.target = nil
    go(40)
    CB:OnEvent("UNIT_DIED", guid(THRALL))
    assert(#CB:Fold().list == 0)
end
-- The window: a raid that wiped 20 minutes before, in the siege, and left; a fight before the siege
-- left out; without a siege, a quarter of an hour.
do
    reset()
    siege = { 1454, server + 100, server + 3700 }
    enter()
    thrall("target")
    units.player.raw = 9
    units.raid2 = player("Too Early", { raw = 9 })
    go(40)
    units.raid2 = nil
    go(80)
    units.raid3 = player("Wiped Ones", { raw = 9 })
    go(30)
    units.raid3, units.target = nil, nil
    here = 1
    CB:CheckZone()
    assert(not CB.watching)
    go(1200)
    reload()
    assert(hear(THRALL, server - 2, "Killers"), "the death is not taken")
    assert(names(newest()) == "Iron Vanguard,Killers,Wiped Ones", "the window of the siege: " .. names(newest()))
    go(3)
    assert(#sent == 1 and said("Iron Vanguard,Wiped Ones") == 1, "a raid that wiped and left does not say its guilds")
    -- The same without a siege: nothing of it counts any more.
    siege = nil
    OverlordDB.cityBosses[POOL].falls = {}
    CB.session.talk = {}
    CB:Changed()
    hear(THRALL, server - 2, "Killers")
    assert(names(newest()) == "Killers", "a fight of 20 minutes ago counts without a siege: " .. names(newest()))
end
-- Still fighting on another layer when the death of this one is heard.
do
    reset()
    siege = { 1454, server - 100, server + 3500 }
    enter()
    thrall("target")
    units.player.raw = 9
    go(300)
    hear(THRALL, server - 200, "First Layer")
    assert(names(newest()) == "First Layer,Iron Vanguard", "the other layer's guilds: " .. names(newest()))
end
-- A client the game tells nothing: those in combat near the leader, only then.
do
    reset()
    enter()
    thrall("target")
    units.player.raw, units.player.state = SECRET, nil
    units.raid2 = player("Fighting", { raw = SECRET })
    units.raid3 = player("Far Away", { raw = SECRET, visible = false })
    units.raid4 = player("Resting", { raw = SECRET, combat = false })
    go(10)
    dies("target")
    assert(names(newest()) == "Fighting,Iron Vanguard", "a blind client names: " .. names(newest()))
    reset()
    enter()
    thrall("target")
    units.player.raw = 9
    units.raid2 = player("Fighting", { combat = true })
    units.raid3 = player("Proven", { raw = 5 })
    go(10)
    dies("target")
    assert(names(newest()) == "Iron Vanguard,Proven", "a client that sees guesses all the same: " .. names(newest()))
    -- A mate proven later: what was guessed before is left out.
    reset()
    enter()
    thrall("target")
    units.player.raw = 9
    units.raid2 = player("Fighting", { combat = true })
    go(10)
    units.raid3 = player("Proven", { raw = 5 })
    go(10)
    dies("target")
    assert(names(newest()) == "Iron Vanguard,Proven", "a guess stays beside the proofs: " .. names(newest()))
end
-- The damage meter: hidden first, then plain; a mate gone before; sessions of before left alone; an
-- onlooker and a monster's line.
do
    reset()
    local sessions = { { sessionID = 3, name = "old" } }
    local hidden, reads = true, 0
    local function line(name, amount, mob) return { totalAmount = amount, combatSpellDetails = { unitName = name, isMob = mob or false } } end
    C_DamageMeter = { GetAvailableCombatSessions = function() return sessions end,
        GetCombatSessionSourceFromID = function(id, kind, who, creature)
            assert(kind == 10 and who == nil and id ~= 3, "a session of before the city was read")
            reads = reads + 1
            if creature ~= THRALL then return nil end
            local a = hidden and SECRET or 500
            return { combatSpells = { line(units.player.name, a), line("Gone Mate", a), line("Gone Mate", a), line("Zero Hit", hidden and SECRET or 0),
                line("Kor Guard", a, true), line("Un Known", a) } }
        end }
    s.GetPlayerFullName = function() return units.player.name end
    enter()
    thrall("target")
    units.player.raw = 9
    units.raid2 = player("Meter Guild", { name = "Gone Mate" })
    units.raid3 = player("Zero Guild", { name = "Zero Hit" })
    units.raid4 = player("Iron Vanguard", { raw = 9 })
    go(12)
    units.raid2 = nil
    sessions[2] = { sessionID = 8, name = "Thrall" }
    dies("target")
    assert(names(newest()) == "Iron Vanguard", "before the meter: " .. names(newest()))
    units.player.combat = true
    go(12)
    assert(reads == 0, "the meter read in combat")
    units.player.combat = false
    go(12)
    assert(reads > 0 and CB.stats.meterSecret > 0 and CB.stats.meterRead == 0)
    hidden = false
    go(4)
    assert(names(newest()) == "Iron Vanguard,Meter Guild" and CB.stats.meterRead == 1, "after the meter: " .. names(newest()))
    local before = said("Meter Guild")
    go(8)
    assert(before == 0 and said("Meter Guild") == 1, "a guild known by the meter only is not said")
    local done = reads
    go(60)
    assert(reads == done, "a session is read again and again")
    C_DamageMeter = nil
end

-- ---------------------------------------------------------------- 3. who speaks
-- Silence per name: a mate said two of our three guilds.
do
    reset()
    enter()
    thrall("target")
    units.player.raw = 9
    units.raid2, units.raid3 = player("Second One", { raw = 9 }), player("Third One", { raw = 9 })
    go(3)
    raidIndex = 10
    dies("target")
    hear(THRALL, server, "Iron Vanguard,Third One")
    go(10)
    assert(#sent == 1 and sent[1][2]:match(":0:Second One$"), "said: " .. tostring(sent[1] and sent[1][2]))
    go(60)
    -- The second telling is the full list, in the very bytes of every other client.
    assert(#sent == 2 and sent[2][2]:match(":0:Iron Vanguard,Second One,Third One$"), tostring(sent[2] and sent[2][2]))
    -- All three heard: nothing. The full list heard word for word: not said again.
    reset()
    enter()
    thrall("target")
    units.player.raw = 9
    go(3)
    dies("target")
    hear(THRALL, server, "Iron Vanguard,Zug Zug")
    go(100)
    assert(#sent == 0, "a name already said is said again")
    reset()
    enter()
    thrall("target")
    units.player.raw = 9
    go(3)
    dies("target")
    go(5)
    hear(THRALL, server - 6, "Iron Vanguard,Zug Zug")
    go(100)
    assert(#sent == 1, "the full list heard word for word was said again: " .. #sent)
    -- One neighbour alone holding it is not "said".
    reset()
    enter()
    thrall("target")
    units.player.raw = 9
    go(3)
    dies("target")
    targeted = true
    hear(THRALL, server, "Iron Vanguard")
    targeted = false
    go(5)
    assert(#sent == 1, "an answer to us alone silenced a witness")
end
-- Refused by the relay, then sent. Into an instance before the turn: on the way out. Relog before it.
do
    local function slain()
        reset()
        enter()
        thrall("target")
        units.player.raw = 9
        go(3)
        dies("target")
    end
    slain()
    refuse = true
    go(40)
    assert(#sent == 0)
    refuse = false
    go(20)
    assert(#sent == 1, "a word the relay refused is lost")
    slain()
    Overlord.InstanceSuspended = true
    CB:OnInstanceSuspend()
    go(1000)
    assert(#sent == 0 and not CB.ticker, "said inside an instance")
    Overlord.InstanceSuspended = false
    here = 1
    CB:OnInstanceResume()
    go(8)
    assert(#sent == 1, "what was due inside is lost")
    slain()
    reload()
    here = 1
    CB:RecallDeaths()
    go(8)
    assert(#sent == 1 and sent[1][2]:match("Iron Vanguard$"), "a relog before its turn lost the guild")
    -- Out of an instance nobody is in reach yet: the word waits for contacts, not for ever.
    for _, back in ipairs({ 100, 5000 }) do
        slain()
        inRaid = false
        local since, saved = clock, Overlord.ChannelDirectory
        Overlord.ChannelDirectory = { IsActive = function() return true end,
            ChainContacts = function() return { names = clock - since > back and { "A", "B" } or {} } end }
        go(95)
        assert(#sent == 0, "said to nobody")
        go(205)
        assert(#sent >= 1, "a word waits for ever")
        Overlord.ChannelDirectory = saved
    end
    -- Long after, a login says nothing again.
    go(1000)
    reload()
    CB:RecallDeaths()
    go(60)
    assert(#sent == 0, "an old death told again at each login")
end
-- An answer of a friend of the other faction: our side may have no other way to it.
do
    reset()
    hear(BOLVAR, server - 100, "Blood Oath", false, "Hal Horde")
    go(60)
    assert(#sent == 0)
    targeted = true
    hear(BOLVAR, server - 100, "Blood Oath,Zug Zug", false, "Hal Horde")
    targeted = false
    go(4)
    assert(#sent == 0)
    go(20)
    assert(#sent == 1 and sent[1][2]:match(":0:Zug Zug$"), "what a friend of the other side told stays with us")
    targeted = true
    hear(CAIRNE, server - 5000, "Old Guild", false, "Hal Horde")
    hear(CAIRNE, server - 50, "New Guild", false, "Ann Alpha")
    targeted = false
    go(60)
    assert(said(":" .. CAIRNE .. ":") == 0, "an old death, or an answer of our own side, was told to everybody")
end

-- ---------------------------------------------------------------- 4. the announcement
do
    reset()
    siege = { 1454, server - 600, server + 3000 }
    ownGuild = "Zug Zug"
    local T0 = server
    hear(THRALL, T0, "Blood Oath,Zug Zug")
    assert(red == 1 and #chat == 0, "the fall at once, no guild")
    go(74)
    assert(#chat == 0, "the list came before its time: " .. tostring(chat[1]))
    go(2)
    assert(#chat == 1 and chat[1]:find("(Alliance) Orgrimmar, guilds in the assault (A to Z): <Blood Oath>, <Zug Zug>", 1, true), tostring(chat[1]))
    hear(THRALL, T0, "Late One")
    go(20)
    hear(THRALL, T0, "Later One", true)
    go(38)
    assert(#chat == 1)
    go(3)
    assert(#chat == 3 and chat[2]:find("also in the assault: <Late One>, <Later One>", 1, true)
        and chat[3]:find("players without a guild", 1, true), table.concat(chat, "\n"))
    -- After a /reload nothing is said twice, and a new name still is.
    reload()
    red = 0
    CB:RecallDeaths()
    go(200)
    assert(#chat == 3 and red == 0, "said again after a reload:\n" .. table.concat(chat, "\n"))
    -- A second kill of the same siege: its new guilds only. Six late lines at most.
    hear(THRALL, server, "Blood Oath,Fresh Guild")
    go(70)
    assert(#chat == 4 and chat[4]:find("assault: <Fresh Guild>$"), tostring(chat[4]))
    hear(THRALL, server, "Third Line") go(70)
    for i = 1, 4 do hear(THRALL, server, "Line " .. ("abcd"):sub(i, i)) go(70) end
    assert(#chat == 8 and (names(newest()):find("Line d", 1, true)), "more than six late lines: " .. #chat)
    assert(inChat("Your guild") == 0, "the guild line during a siege")
end
-- Names still coming: put back, 120 s at most. Heard late, in an instance, no name yet, too old.
do
    reset()
    siege = { 1454, server - 600, server + 3000 }
    local T0 = server
    hear(THRALL, T0, "Guild A")
    for i = 1, 13 do go(9) hear(THRALL, T0, "Guild B" .. i) end
    assert(#chat == 0, "the list did not wait for the names still coming")
    go(4)
    assert(inChat("guilds in the assault") == 1, "the list waits for ever")
    reset()
    siege = { 1454, server - 600, server + 3000 }
    hear(THRALL, server, nil)
    go(300)
    assert(red == 1 and #chat == 0, "a list without a guild")
    hear(THRALL, server, "First Name")
    go(12)
    assert(#chat == 1, "the list does not come with its first name")
    reset()
    siege = { 1454, server - 3500, server + 100 }
    Overlord.InstanceSuspended = true
    CB:Join(CB:Store(), THRALL, server - 300, nil, { "Guild A" })
    C:Fall("K", server - 300)
    CB:Announce()
    assert(#chat == 0 and #sent == 0)
    Overlord.InstanceSuspended, here = false, 1
    CB:OnInstanceResume()
    go(12)
    assert(red == 1 and #chat == 1, "nothing said on the way out")
    -- Two hours later: the windows only.
    reset()
    siege = { 1454, server - 10000, server - 6400 }
    hear(THRALL, server - 7500, "Guild A")
    go(100)
    assert(#chat == 0 and #CB:Fold().list == 1)
end
-- The edges of a siege: one second before its end, at its end, a slot begun before it, its siege known later.
do
    for _, case in ipairs({ { -1, 1 }, { 0, 0 } }) do
        reset()
        siege = { 1454, server - 4000, server - 400 }
        hear(THRALL, server - 400 + case[1], "Guild A")
        go(20)
        assert(red == case[2] and inChat("guilds in the assault") == case[2], "a death at the end of the siege: " .. case[1])
    end
    reset()
    local slot = math.floor(server / 900) * 900
    server = slot + 890
    siege = { 1454, slot + 300, slot + 3900 }
    hear(THRALL, slot + 10, "Before It")
    go(20)
    assert(red == 0 and #chat == 0, "slain before the siege only")
    hear(THRALL, slot + 600, "In It")
    go(20)
    assert(red == 1, "the word of his killers is not enough")
    assert(#CB:Fold().list == 1 and names(newest()) == "Before It,In It", names(newest()))
    reset()
    hear(THRALL, server - 30, "Guild A")
    go(100)
    assert(red == 0 and #chat == 0)
    siege = { 1454, server - 1000, server + 2600 }
    CB:RecallDeaths()
    assert(#chat == 0, "told before the step of the fall is heard")
    -- Seen by ourselves before the siege was known: we make the step then.
    CB:Store().slain[THRALL] = server - 130
    local turn = Overlord.CheckCampaignTurn
    Overlord.CheckCampaignTurn = function() CB:RecallDeaths() end -- (the turn of the step, as Core does)
    CB:RecallDeaths()
    Overlord.CheckCampaignTurn = turn
    assert(red == 1, "a death seen before its siege makes no step")
    go(12)
    assert(#chat == 1, "a death heard before its siege is never announced")
end
-- Long lists: cut between names, nothing missing. The author's switch.
do
    reset()
    siege = { 1454, server - 600, server + 3000 }
    for i = 1, 40 do hear(THRALL, server, string.format("Guild With A Long Name %02d", i)) end
    go(90)
    local all = table.concat(chat)
    for i = 1, 40 do assert(all:find(string.format("<Guild With A Long Name %02d>", i), 1, true), "a guild is missing in the chat: " .. i) end
    for _, line in ipairs(chat) do assert(#line <= 232, "a line too long: " .. #line) end
    reset()
    CB.ANNOUNCE_ALWAYS = true
    ownGuild = ""
    hear(CAIRNE, server, "Guild A,Guild B")
    go(90)
    CB.ANNOUNCE_ALWAYS = false
    assert(#chat == 2 and chat[1]:find("Cairne has fallen", 1, true) and chat[2]:find("Cairne, guilds in the assault (A to Z): <Guild A>, <Guild B>", 1, true),
        table.concat(chat, "\n"))
end
-- The tooltip: every guild of the newest, two to a line.
do
    reset()
    hear(THRALL, server - 5000, "Solo Guild") hear(THRALL, server - 60, "A One,B Two,C Three", true)
    local lines = {}
    CB:AddKills({ AddLine = function(_, t) lines[#lines + 1] = t end, AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. b end },
        CB:Fold().byBoss[THRALL], 1, 1, 1, function() return "1 min" end)
    assert(table.concat(lines, "|") == "3 guilds, 1 min ago|<A One><B Two>|<C Three> |Thrall: players without a guild took part.|<Solo Guild>, 1 min ago",
        table.concat(lines, "|"))
end

-- ---------------------------------------------------------------- 5. the roads
-- The map request: a mark, and the pieces when it differs.
do
    reset()
    assert(CB:RecentMark() == "")
    hear(THRALL, server - 7 * 3600, "Long Ago")
    assert(CB:RecentMark() == "", "a death older than six hours in the mark")
    hear(THRALL, server - 60, "Guild A") hear(CAIRNE, server - 90, "Guild B")
    local mark, queue = CB:RecentMark(), {}
    assert(#mark == 5)
    CB:Append(queue)
    assert(#queue == 2 and queue[1].type == "BC" and CB:Valid(queue[1].data) and queue[1].data:find("Guild A", 1, true))
    -- The printed names are the same text and the same mark.
    for _, row in pairs(CB:Store().falls) do for name in pairs(row.names) do row.names[name] = 2 end end
    CB:Changed()
    assert(CB:RecentMark() == mark)
    hear(THRALL, server - 60, "Guild C")
    assert(CB:RecentMark() ~= mark)
end

-- Through the real relay: delivered, passed on only when readable, its place among the others.
do
    stubNet(false)
    reset()
    local function relayed(id, path, payload)
        s:OnBNetMessage("R2:Forever_eu_A:BR:eu|boss-" .. id .. "|" .. server .. "|*|" .. path .. "|BC|" .. payload, 123)
    end
    relayed(1, "Bridge Tester", "2:" .. POOL .. ":" .. THRALL .. ":" .. (server - 10) .. ":0:Bridge Guild")
    assert(CB:GuildCount("Bridge Guild") == 1, "the relay does not deliver a kill")
    relayed(2, "Bridge Tester", "2:otherpool:" .. CAIRNE .. ":" .. (server - 10) .. ":0:Bridge Guild")
    relayed(3, "Bridge Tester", "1:" .. POOL .. ":" .. (server - 10) .. ":A:Bridge Tester:3057:12:Bridge Guild")
    assert(#CB:Fold().list == 1, "a kill of another realm type, or of an older version, was taken")
    relayed(4, "Bridge Tester", "2:" .. POOL .. ":" .. CAIRNE .. ":" .. (server - 40000) .. ":0:Bridge Guild")
    assert(#CB:Fold().list == 2, "a kill told late is refused")
    -- A Battle.net friend's answer, outside the relay's envelope.
    s:DispatchBNetMessage("BC", "2:" .. POOL .. ":" .. THRALL .. ":" .. (server - 10) .. ":0:Friend Guild", "BNet-123", 123)
    assert(CB:GuildCount("Friend Guild") == 1, "a friend's answer is not read")
    stubNet(true)
end

-- The pages of board F, two clients in one: a walk cut short goes on from where it stopped, a page that
-- comes late is read, an older kill missing is found without a new login.
do
    reset()
    local KEEP_AFTER = C_Timer.After
    local wire, later, quiet = {}, {}, true
    C_Timer.After = function(delay, fn) later[#later + 1] = { delay, fn } end
    Overlord.Relay = setmetatable({ context = { hops = 0 }, peers = {},
        GetDirectPeers = function() return { "Peer One" } end,
        Send = function(_, kind, payload, to) if not quiet then return false end wire[#wire + 1] = { kind, payload, to } return true end },
        { __index = function(_, k) if k == "IsTargetedDispatch" or k == "IsEnabled" then return nil end return realNet[k] end })
    local theirs, ours
    local function use(db) OverlordDB.cityBosses = db CB._fold = nil CB.checked = nil end
    local function held() return #CB:AllPieces() end
    for i = 1, 28 do CB:Join(CB:Store(), THRALL, server - 100000 + i * 1000, nil, { "Iron Vanguard" }) end
    theirs = OverlordDB.cityBosses
    local B = SB.boards.F
    local function fresh()
        use(nil) CB:Store() ours = OverlordDB.cityBosses
        B.round, B.nextAt, B.endedAt, B.resume, B.walked, B.walkAt, B.walkedOnce, B.late, B.wantWalk, B.dull = nil
        SB.ask, SB.served, SB.budget = nil, nil, nil
        wire, later = {}, {}
    end
    local asked = {}
    -- One ask and its answer. lose: the answer comes after its time.
    local function turn(lose)
        local ask = table.remove(wire, 1)
        if not ask then return nil end
        assert(ask[1] == "SQ", ask[1])
        asked[#asked + 1] = tonumber((select(7, strsplit(":", ask[2], 8))))
        use(theirs)
        SB:OnReceive("SQ", ask[2], "Asker One", "BETA")
        theirs = OverlordDB.cityBosses
        local reply = table.remove(wire, 1)
        use(ours)
        if not reply then return false end
        if lose then return reply end
        SB:OnReceive("SL", reply[2], "Peer One", "BETA")
        return true
    end
    fresh()
    assert(SB:Step(B) and turn() and turn())
    assert(held() == 16 and asked[2] == 2, "two pages: " .. held())
    -- Page 3 asked; its answer takes more than a minute: the round ends, soon begun again.
    local lateOne = turn(true)
    clock = clock + SB.ASK_TIMEOUT
    later[#later][2]()
    assert(not SB.ask and not B.round and B.resume == 3 and B.nextAt == clock + SB.RETRY_GAP, "the walk does not remember where it was cut")
    clock = clock + SB.RETRY_GAP
    asked = {}
    assert(SB:Step(B) and turn() and turn())
    assert(asked[1] == 1 and asked[2] == 3 and held() == 24, "a cut walk begins again: page " .. tostring(asked[2]))
    assert(turn() and held() == 28 and B.walkedOnce and not B.resume and not B.round, "the walk did not go to its end")
    use(theirs)
    local count, sum = B.digest()
    use(ours)
    assert(count == 28 and select(2, B.digest()) == sum and sum > 0, "two equal boards say different sums")
    -- The late page is worth reading, and moves the place to go on from.
    fresh()
    assert(SB:Step(B) and turn() and turn())
    lateOne = turn(true)
    clock = clock + SB.ASK_TIMEOUT
    later[#later][2]()
    SB:OnReceive("SL", lateOne[2], "Peer One", "BETA")
    assert(held() == 24 and B.resume == 4 and not B.late, "a page that came late was thrown away")
    -- The ask itself refused by our own busy relay: the same.
    fresh()
    assert(SB:Step(B))
    local ask = table.remove(wire, 1)
    use(theirs) SB:OnReceive("SQ", ask[2], "Asker One", "BETA") use(ours)
    local reply = table.remove(wire, 1)
    quiet = false
    SB:OnReceive("SL", reply[2], "Peer One", "BETA")
    quiet = true
    assert(B.resume == 2 and not B.round, "a refused second page is forgotten")
    -- Walked to its end; then an older kill comes to the neighbour: found within the hour, once.
    fresh()
    assert(SB:Step(B))
    while turn() do end
    assert(held() == 28 and B.walkedOnce)
    use(theirs) CB:Join(CB:Store(), CAIRNE, server - 99500, nil, { "Iron Vanguard" }) theirs = OverlordDB.cityBosses use(ours)
    B.walkAt, B.nextAt, SB.budget, SB.served = clock - SB.WALK_EVERY, clock, nil, nil
    clock, asked = clock + 30, {}
    assert(SB:Step(B) and not B.round.walk)
    while turn() do end
    assert(held() == 29 and #asked == 4, "an older kill missing is never found: " .. held() .. ", " .. #asked .. " pages")
    -- Two boards that differ for good: that one is walked once, not every round.
    use(theirs) CB:Join(CB:Store(), CAIRNE, server - 98000, nil, { "Iron Vanguard" })
    theirs = OverlordDB.cityBosses
    local realTake = B.take
    B.take = function() return false end
    use(ours)
    local pagesRead = {}
    for hour = 1, 3 do
        clock = clock + SB.WALK_EVERY
        asked, SB.budget, SB.served, B.nextAt = {}, nil, nil, 0
        SB:Step(B)
        while turn() do end
        while B.round do B.round = nil end
        pagesRead[hour] = #asked
    end
    B.take = realTake
    assert(pagesRead[1] == 4 and pagesRead[2] == 1 and pagesRead[3] == 1,
        "two boards that differ for good: " .. table.concat(pagesRead, " ") .. " pages")
    -- The all-time board has used up its minute: a page of the leaders still leaves.
    use(theirs)
    SB.budget, SB.served, wire = { at = clock, n = SB.ANSWERS_PER_MIN, bytes = SB.ANSWER_BYTES_PER_MIN }, {}, {}
    SB:OnReceive("SQ", string.format("1:F:%s:%d:0:0:1:", POOL, campaign), "Asker Two", "BETA")
    assert(#wire == 1 and wire[1][1] == "SL", "the leaders wait for the all-time board's budget")
    -- A window opened while another ask is out: its walk comes right after.
    use(ours)
    B.round, B.endedAt, B.nextAt, B.wantWalk = nil, nil, clock + 500, nil
    SB.ask = { board = SB.boards.L or {}, peer = "Somebody" }
    SB:Opened("F")
    assert(B.wantWalk and not B.round)
    SB.ask, wire = nil, {}
    assert(SB:Step(B) and B.round.walk and not B.wantWalk, "the catch-up of an opened window was dropped")
    SB.ask, B.round = nil, nil
    C_Timer.After = KEEP_AFTER
    stubNet(false)
end

-- Wiring: in turn with the kills in the relay, said in the group and the guild, cut in instances, loaded.
local function read(path) local f = assert(io.open(path, "rb")); local t = f:read("*a"); f:close(); return t end
assert(read("Overlord.toc"):find("\nSideBoards%.lua\r?\nLayerGate%.lua\r?\nHelpAlert%.lua\r?\nHelpCall%.lua\r?\nCityBosses%.lua\r?\nKillBar%.lua\r?\nFrontPush%.lua\r?\nLifetimeBoard%.lua\r?\n"), "modules not loaded in order")
assert(read("SyncRelay.lua"):find("LW = true, SQ = true, SL = true }, admitBelow", 1, true), "the boards' catch-up is not sent last")
for _, kind in ipairs({ "SQ", "SL" }) do assert(s.CHANNEL_OFF_KINDS[kind], kind .. " may go on the channel") end
assert(not s.CHANNEL_OFF_KINDS.BC, "the guilds of an assault are not said in the group")
local _, cuts = read("Core.lua"):gsub('in ipairs%(%{ "SideBoards", "FrontPush", "CityBosses", "HelpCall", "CampaignUI" %}%)', "")
assert(cuts == 3, "not cut in instances on both paths and resumed: " .. cuts)
print("City leaders: every guild seen fighting, one set on every client, silence per name, the list once, hidden values, board and relay OK")
