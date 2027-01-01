-- Our killing blows by enemy guild (GuildKills.lua): one blow counted once through the real
-- CombatTracker and ranking, the guild found later, the unknown ones, the week, the tracked guild,
-- the caps, instances, a reload, two characters. Its tab is driven in forever_guild_hall.test.lua.
assert(loadfile("tests/forever_leaderboard.test.lua"))()
local clock, server, timers = 100, 1795000000, {}
local WEEK = 7 * 86400
local week, guessed = server - 86400, false
function GetTime() return clock end
function GetServerTime() return server end
time = function(t) if t then return os.time(t) end return server end
local function pass(sec)
    local stop = clock + sec
    while true do
        local best
        for i, t in ipairs(timers) do if t.at <= stop and (not best or t.at < timers[best].at) then best = i end end
        if not best then break end
        local t = table.remove(timers, best)
        server, clock = server + t.at - clock, t.at
        t.fn()
    end
    server, clock = server + stop - clock, stop
end
C_Timer = { After = function(sec, fn) timers[#timers + 1] = { at = clock + sec, fn = fn } end,
    NewTicker = function() return { Cancel = function() end } end,
    NewTimer = function() return { Cancel = function() end } end }
local inside = false
function IsInInstance() return inside, inside and "pvp" or "none" end
function GetInstanceInfo() return nil, inside and "pvp" or "none" end
function GetPVPSessionStats() return 10, 0 end
function IsInRaid() return false end
function IsInGroup() return false end
function UnitExists() return false end
function UnitGUID(unit) return unit == "player" and "Player-1-LOCAL" or nil end
function UnitNameFromGUID(guid) return ({ A = "Grom Hell", B = "Zug Zug", C = "Nobody Known" })[guid:match("^Player%-2%-(%a)")] end
local seen, seenGuild = nil, nil
function UnitTokenFromGUID(guid) return guid == seen and "nameplate3" or nil end
function GetGuildInfo(unit) if unit == "nameplate3" then return seenGuild end end
function Overlord:GetCurrentCampaignStartTs() return week end
function Overlord:IsCampaignWeekGuessed() return guessed end
Overlord.InActiveFront = false
Overlord.Zones.GetCurrentPlayerZone = function() return nil end
OverlordCharDB = {}
local account = OverlordDB
assert(loadfile("CombatTracker.lua"))()
assert(loadfile("GuildKills.lua"))()
local GK, LB = Overlord.GuildKills, Overlord.Leaderboard
local ME = "Player-1-LOCAL"
local function blow(guid) Overlord.Combat:OnPartyKillEvent(ME, guid) end
local function row(key) for _, g in ipairs((GK:List())) do if g.key == key then return g end end end
local function unknown() return select(2, GK:List()) end

-- 1. One blow counts once: the same victim told twice, a mate's blow, a creature add nothing.
LB:SetPlayerInfo("Grom Hell", "WARRIOR", "Horde")
LB:SetPlayerGuild("Grom Hell", "Blood Oath", false, true, server)
blow("Player-2-A1")
blow("Player-2-A1")
assert(row("blood oath") and row("blood oath").all == 1 and row("blood oath").week == 1, "one blow, one kill")
assert(row("blood oath").name == "Blood Oath" and row("blood oath").last == server and row("blood oath").place == 1)
Overlord.Combat:OnPartyKillEvent("Player-3-MATE", "Player-2-B1")
blow("Creature-2-NPC")
assert(#GK:List() == 1 and unknown().all == 0, "a mate's blow or a creature was counted")
pass(6)
blow("Player-2-A1")
assert(row("blood oath").all == 2, "the same enemy slain again counts again")

-- 2. The guild in sight comes before the ranking's, and its spelling is kept.
pass(6)
seen, seenGuild = "Player-2-A1", "GET REKT"
blow("Player-2-A1")
assert(row("get rekt").all == 1 and row("blood oath").all == 2, "the guild on his plate")
seen = nil

-- 3. Nobody knows his guild: counted apart, then moved once it turns up, with its count and its date.
pass(6)
blow("Player-2-B1")
pass(6)
blow("Player-2-B1")
assert(unknown().all == 2 and unknown().week == 2 and #GK:List() == 2, "never guessed")
local at = server
pass(30)
assert(unknown().all == 2, "still unknown")
LB:SetPlayerInfo("Zug Zug", "MAGE", "Horde")
LB:SetPlayerGuild("Zug Zug", "Night Fall", false, true, server)
pass(70)
assert(unknown().all == 0 and unknown().week == 0, "the kills left the unknown ones")
assert(row("night fall").all == 2 and row("night fall").week == 2 and row("night fall").last == at, "moved with their date")
assert(#timers == 0, "no timer once nobody waits")

-- 4. A name never resolved stays unknown, and is forgotten after a quarter of an hour.
blow("Player-2-C1")
pass(1300)
assert(unknown().all == 1 and next(OverlordCharDB.guildKills.pending) == nil and #timers == 0, "given up")
LB:SetPlayerInfo("Nobody Known", "MAGE", "Horde")
LB:SetPlayerGuild("Nobody Known", "Late Comers", false, true, server)
pass(1300)
assert(unknown().all == 1 and not row("late comers"), "too late to move")
-- A victim the game never named waits for nothing.
GK:NoteBlow("?", nil)
GK:NoteBlow(nil, "Player-2-D1")
assert(unknown().all == 3 and next(OverlordCharDB.guildKills.pending) == nil and #timers == 0)
-- A later blow with his guild in sight settles the earlier one at once.
GK:NoteBlow("Shy One", "Player-2-S1")
seen, seenGuild = "Player-2-S1", "Shy Guild"
GK:NoteBlow("Shy One", "Player-2-S1")
seen = nil
assert(row("shy guild").all == 2 and unknown().all == 3, "the earlier kill follows")

-- 5. The week: zeroed at the addon's reset, the total kept; a reset told an hour apart is the same.
week = week + 3600
assert(row("blood oath").week == 2, "the same reset, read an hour apart")
server = week + WEEK - 50 -- (A kill of the week's last minute.)
GK:NoteBlow("Waiting One", nil)
server, week = server + 100, week + WEEK
assert(row("blood oath").week == 0 and row("blood oath").all == 2 and unknown().week == 0, "a new week")
LB:SetPlayerInfo("Waiting One", "MAGE", "Horde")
LB:SetPlayerGuild("Waiting One", "Old Week", false, true, server)
pass(300)
assert(row("old week").all == 1 and row("old week").week == 0, "a kill of last week moves to the total only")
GK:NoteBlow("Grom Hell", nil)
assert(row("blood oath").week == 1 and row("blood oath").all == 3)
-- The game has not told the reset yet: our own week goes on, and only ends after seven days.
guessed, week = true, week - 3 * 86400
assert(row("blood oath").week == 1, "a guessed week empties nothing")
server = server + WEEK
assert(row("blood oath").week == 0, "seven days later it is another week all the same")
guessed, week = false, week + 3 * 86400 + WEEK
GK:NoteBlow("Grom Hell", nil)
assert(row("blood oath").week == 1)

-- 6. One tracked guild: in front at its own place, a second click stops, an unknown key does nothing.
assert(GK:Tracked() == nil and GK:List()[1].key == "blood oath")
GK:Track("get rekt")
local first = GK:List()[1]
assert(first.key == "get rekt" and first.tracked and first.place == 5 and GK:Tracked() == first, "pinned, its place kept: " .. first.place)
assert(GK:List()[2].key == "blood oath" and GK:List()[2].place == 1)
GK:Track("old week")
assert(GK:Tracked().key == "old week" and not row("get rekt").tracked, "one at a time")
GK:Track("no such guild")
assert(GK:Tracked().key == "old week")
GK:Track("old week")
assert(GK:Tracked() == nil and GK:List()[1].key == "blood oath", "stopped")

-- 7. Nothing in an instance: no count, no timer; the names that wait are taken up at the exit.
GK:NoteBlow("Exit One", nil)
assert(#timers == 1)
local before = unknown().all
inside, Overlord.InstanceSuspended = true, true
GK:OnInstanceSuspend()
blow("Player-2-A9")
GK:NoteBlow("Grom Hell", nil)
pass(120)
assert(row("blood oath").all == 4 and unknown().all == before and #timers == 0, "an instance counted")
inside, Overlord.InstanceSuspended = false, false
LB:SetPlayerInfo("Exit One", "MAGE", "Horde")
LB:SetPlayerGuild("Exit One", "Way Out", false, true, server)
GK:OnInstanceResume()
pass(11)
assert(row("way out").all == 1 and unknown().all == before - 1, "taken up at the exit")

-- 8. A reload: the save alone brings everything back, the names that wait included.
GK:Track("blood oath")
GK:NoteBlow("Reload One", nil)
timers = {}
local copy
copy = function(v) if type(v) ~= "table" then return v end local o = {} for k, x in pairs(v) do o[k] = copy(x) end return o end
OverlordCharDB = copy(OverlordCharDB)
local boot
CreateFrame = function() return { RegisterEvent = function(_, e) assert(e == "PLAYER_LOGIN") end, UnregisterAllEvents = function() end,
    SetScript = function(f, _, fn) boot = function() fn(f) end end } end
assert(loadfile("GuildKills.lua"))()
GK = Overlord.GuildKills
assert(GK:Tracked().key == "blood oath" and row("blood oath").all == 4 and row("blood oath").week == 1, "read back")
LB:SetPlayerInfo("Reload One", "MAGE", "Horde")
LB:SetPlayerGuild("Reload One", "Back Again", false, true, server)
boot()
pass(11)
assert(row("back again").all == 1, "the name that waited before the reload")
-- A damaged save is mended, never an error.
OverlordCharDB.guildKills = { guilds = { [1] = {}, bad = 3, ok = { name = "Ok", all = "4" } }, pending = { x = 1 }, unknown = "?", track = "gone", week = "no" }
assert(#GK:List() == 1 and row("ok").all == 4 and row("ok").week == 0 and not GK:Tracked() and unknown().all == 0)
-- A date out of reach (another clock) never breaks the page that writes it.
OverlordCharDB.guildKills = { since = 9e15, guilds = { far = { name = "Far", all = 2, last = 9e15 } } }
assert(row("far").last == server and GK:Since() == server)
-- A name that waited in an older session is too old to move, whatever the ranking now says of him.
OverlordCharDB.guildKills = { unknown = { all = 1, week = 1 }, guilds = {}, pending = { ["Grom Hell"] = { n = 1, week = 1, at = server - 7200 } } }
GK:OnInstanceResume()
pass(11)
assert(#GK:List() == 0 and unknown().all == 1 and next(OverlordCharDB.guildKills.pending) == nil, "an old name moved")

-- 8b. One guild is one line: accents, magic characters, pipes, and a long name cut by the ranking.
OverlordCharDB = {}
local LONG = "Непобедимые Воины Света"
local function sighted(guild) seen, seenGuild = "Player-2-Z", guild GK:NoteBlow("Zed Zed", "Player-2-Z") seen = nil end
sighted("100% [Élite] %s. (pro)")
sighted("|cffff0000Red|r  ")
sighted(LONG)
LB:SetPlayerInfo("Long Name", "MAGE", "Horde")
LB:SetPlayerGuild("Long Name", LONG, false, true, server)
assert(LB:GetHotPlayerGuildState("Long Name") ~= LONG, "the ranking cuts it")
GK:NoteBlow("Long Name", nil)
sighted("A: B, C=D")
LB:SetPlayerInfo("Sign Name", "MAGE", "Horde")
LB:SetPlayerGuild("Sign Name", "A: B, C=D", false, true, server)
GK:NoteBlow("Sign Name", nil)
local byName = {}
for _, g in ipairs((GK:List())) do byName[g.name] = g.all end
assert(#GK:List() == 4 and byName["100% [Élite] %s. (pro)"] == 1 and byName["cffff0000Redr"] == 1 and byName[LONG] == 2 and byName["A: B, C=D"] == 2,
    "two spellings of one guild")
-- A hidden value read on the victim is no guild, and the kill still counts.
do
    local guildOf = Overlord.SafeGetGuildInfo
    Overlord.SafeGetGuildInfo = function() error("secret value") end
    sighted("Hidden")
    Overlord.SafeGetGuildInfo = guildOf
    assert(unknown().all == 1, "a hidden guild lost the kill")
end

-- 8c. Our pet's blow names its victim; a mate's pet counts nothing.
do
    local blows, guidOf = 5, UnitGUID
    function GetAchievementCriteriaInfo() return nil, nil, nil, blows end
    function UnitGUID(unit) if unit == "pet" then return "Pet-0-9" end return guidOf(unit) end
    pass(6)
    Overlord.Combat:OnPartyKillEvent("Pet-0-9", "Creature-2-NPC") -- (The counter's first reading.)
    pass(6)
    blows = 6
    Overlord.Combat:OnPartyKillEvent("Pet-0-9", "Player-2-A7")
    assert(row("blood oath") and row("blood oath").all == 1 and unknown().all == 1, "our pet's blow")
    pass(6)
    Overlord.Combat:OnPartyKillEvent("Pet-0-4", "Player-2-A8")
    pass(6)
    assert(row("blood oath").all == 1 and unknown().all == 1, "a mate's pet")
    -- (A victim the game does not name, his guild still in sight.)
    blows, seen, seenGuild = 7, "Player-2-Q1", "Seen By Pet"
    Overlord.Combat:OnPartyKillEvent("Pet-0-9", "Player-2-Q1")
    pass(6)
    seen = nil
    assert(row("seen by pet") and row("seen by pet").all == 1, "our pet's victim in sight")
    -- (The counter rose late, on another pet's blow: a kill of ours, whose victim is not this one.)
    blows = 8
    Overlord.Combat:OnPartyKillEvent("Pet-0-4", "Player-2-A9")
    pass(6)
    assert(row("blood oath").all == 1 and unknown().all == 2, "never guessed from another's pet")
    UnitGUID, GetAchievementCriteriaInfo = guidOf, nil
end

-- 8d. A first week only guessed still ends, and the reset told later empties nothing twice.
OverlordCharDB = {}
do
    local told = week
    guessed, week = true, server - 86400
    GK:NoteBlow("Grom Hell", nil)
    guessed, week = false, week + 39 * 3600
    assert(row("blood oath").week == 1, "the reset told is the one guessed")
    week = week - WEEK
    assert(row("blood oath").week == 1, "an earlier one corrects the guess")
    week = week + WEEK
    assert(row("blood oath").week == 0 and row("blood oath").all == 1, "then the week ends")
    OverlordCharDB = {}
    guessed, week = true, server - 3600
    GK:NoteBlow("Grom Hell", nil)
    server = server + WEEK
    assert(row("blood oath").week == 0, "a guess that lasts ends its week too")
    guessed, week = false, math.max(told, server - 3600)
end

-- 9. Campaigns kept apart: each character has its own save, nothing goes to the account's.
OverlordCharDB = {}
assert(#GK:List() == 0 and unknown().all == 0 and OverlordCharDB.guildKills == nil, "reading creates nothing")
GK:NoteBlow("Grom Hell", nil)
assert(row("blood oath").all == 1 and GK:Since() == server)
assert(OverlordDB == account and OverlordDB.guildKills == nil, "nothing in the account's save")

-- 10. The caps: 200 guilds (the smallest, then the oldest, leaves; never the tracked one), 40 names.
OverlordCharDB = {}
local function guildBlow(i)
    seen, seenGuild = "Player-2-G", "Guild " .. i
    GK:NoteBlow("Member " .. i, "Player-2-G")
    seen = nil
    server = server + 1
end
for i = 1, GK.MAX_GUILDS do guildBlow(i) end
guildBlow(2)
GK:Track("guild 1")
guildBlow("new")
assert(#GK:List() == GK.MAX_GUILDS and row("guild new") and row("guild 1") and row("guild 2") and not row("guild 3"),
    "the oldest of the smallest leaves, neither the tracked one nor a bigger one")
for i = 1, 60 do GK:NoteBlow("Hidden " .. i, nil) server = server + 1 end
local names = 0
for _ in pairs(OverlordCharDB.guildKills.pending) do names = names + 1 end
assert(names == GK.MAX_PENDING and not OverlordCharDB.guildKills.pending["Hidden 1"] and OverlordCharDB.guildKills.pending["Hidden 60"])
assert(unknown().all == 60, "a forgotten name stays counted")

-- 11. Wired, listed, local, and told in the seven languages.
local function read(path) local f = assert(io.open(path, "rb")) local t = f:read("*a") f:close() return (t:gsub("\r\n", "\n")) end
local core, toc, engine = read("Core.lua"), read("Overlord.toc"), read("GuildKills.lua")
assert(core:find('"BattleReport", "GuildKills" }', 1, true) and core:find("pcall(Overlord.GuildKills.OnInstanceResume, Overlord.GuildKills)", 1, true))
assert(toc:find("\nGuildKills.lua\nGuildKillsUI.lua\nGuildHallUI.lua\n", 1, true))
assert(not engine:find("Overlord.Sync", 1, true) and not engine:find("SendAddon", 1, true), "nothing is sent")
local texts, page = read("GuildHallLocales.lua"), read("GuildKillsUI.lua")
local told = 0
for key in page:gmatch('"(GK_[%u_%d]+)"') do
    told = told + 1
    assert(select(2, texts:gsub("\n    " .. key .. " = ", "")) == 7, key)
end
assert(told >= 18 and select(2, texts:gsub("\n    GH_TAB_ENEMIES = ", "")) == 7)
print("forever guild kills: ok")
