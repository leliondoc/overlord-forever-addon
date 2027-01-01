-- The recap of our battles (BattleReport.lua): opened by our own deed, fed by the kills heard at
-- that place, closed after three quiet minutes, in an instance or somewhere else; nothing sent.
-- Then its lines (BattleReportUI.lua; the panel itself is in forever_tools_window), and the calls
-- that feed it.
local clock, timers = 1795000000, {}
function GetServerTime() return clock end
function time() return clock end
function GetTime() return clock - 1794000000 end
function GetLocale() return "enUS" end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function tinsert(t, v) t[#t + 1] = v end
C_Timer = { After = function(sec, fn) timers[#timers + 1] = { at = clock + sec, fn = fn } end,
    NewTicker = function(_, fn) return { fn = fn, Cancel = function(self) self.gone = true end } end }
local function pass(sec)
    local stop = clock + sec
    while true do
        local best
        for i, t in ipairs(timers) do if t.at <= stop and (not best or t.at < timers[best].at) then best = i end end
        if not best then break end
        local t = table.remove(timers, best)
        clock = t.at
        t.fn()
    end
    clock = stop
end
local function read(path) local f = assert(io.open(path, "rb")) local t = f:read("*a") f:close() return (t:gsub("\r\n", "\n")) end

OverlordCharDB, OverlordDB = {}, {}
local spot, front, refreshed, captures = "ash_a", "ashenvale", 0, {}
local fronts = { ash_a = "ashenvale", ash_b = "ashenvale", ["@ashenvale"] = "ashenvale", tan_a = "tanaris", ["@tanaris"] = "tanaris", ["#1519"] = "#1519" }
local sent, state = 0, {}
Overlord = { L = {}, PlayerFaction = "Alliance", InActiveFront = true,
    Fronts = { activeFrontId = "ashenvale", GetZone = function(_, id) return { name = "Point " .. id } end },
    Zones = { GetCurrentPlayerZone = function() return spot and { id = spot } or nil end },
    GuildKillAlert = { GetLocalMapRef = function() return "#1519" end },
    Outpost = { GetLocalPlayerGuild = function() return "Iron" end, GetDisplayName = function(_, s) return s.name end,
        GetSite = function(_, k) return Overlord.OutpostSites[k] end,
        GetState = function(_, k) return state[k] or { status = "held", claimedAt = k == "op1" and clock - 5 or clock - 5000, ownerFaction = "Horde", ownerGuild = "Skull" } end },
    OutpostSites = { op1 = { frontId = "ashenvale", name = "Outpost one" }, op2 = { frontId = "ashenvale", name = "old" }, op3 = { frontId = "tanaris", name = "far" } },
    Leaderboard = { playerInfo = { Bram = { guild = "Iron", class = "MAGE" } } },
    ToolsUI = { Refresh = function() refreshed = refreshed + 1 end },
    FrontActivity = { FightKey = function(_, ref) return ref and fronts[ref] or nil end, FightLabel = function(_, k) return "<" .. k .. ">" end,
        CapturesBetween = function(_, key, from, to)
            local out = {}
            for _, c in ipairs(captures) do if c.key == key and c.at >= from and c.at <= to then out[#out + 1] = c end end
            return out
        end },
    Sync = setmetatable({ GetPlayerFullName = function() return "Me Self" end }, { __index = function(_, k)
        return function() if k:find("Send") or k:find("Broadcast") then sent = sent + 1 end end end }),
}
assert(loadfile("BattleReport.lua"))()
local BR = Overlord.BattleReport

-- 1. Kills heard open nothing; ours do. Only our faction, this front, and never ourselves twice.
BR:NoteHeard("Aldren", "Alliance", "Iron", "ash_a", 3)
assert(not (OverlordCharDB.battles and OverlordCharDB.battles.open) and #timers == 0, "a battle we are not in")
BR:NoteDeath(nil)
assert(#BR:List() == 0 and not OverlordCharDB.battles.open, "a fall from a cliff opened a battle")
BR:NoteHonor(2)
BR:NoteBlow("Grom")
BR:NoteBlow("Grom")
BR:NoteBlow("?")
BR:NoteHeard("Aldren", "Alliance", "Iron", "ash_b", 3)
BR:NoteHeard("Aldren", "Alliance", nil, "@ashenvale", 1)
BR:NoteHeard("Bram", "Alliance", nil, "ash_b", 6)
BR:NoteHeard("Me Self", "Alliance", "Iron", "ash_a", 50)
BR:NoteHeard("Zug", "Horde", "Skull", "ash_a", 50)
BR:NoteHeard("Cora", "Alliance", "Iron", "tan_a", 50)
captures = { { key = "ashenvale", zone = "ash_b", faction = "Alliance", at = clock + 60 }, { key = "ashenvale", zone = "ash_a", faction = "Horde", at = clock - 60 } }
pass(170)
BR:NoteDeath("Garrosh")
BR:NoteDeath(nil)
local live = BR:List()[1]
assert(live and live.live and live.hk == 2 and live.deaths == 2 and live.heard == 10 and live.players == 2, "the battle in progress")
assert(live.blows == 2, "more killing blows than kills")
assert(#timers == 1, "one timer at a time: " .. #timers)
local started = live.start

-- 2. A /reload in the middle: the file is read again, the battle goes on.
timers = {}
assert(loadfile("BattleReport.lua"))()
BR = Overlord.BattleReport
BR:NoteHeard("Me Self", "Alliance", "Iron", "ash_a", 50)
BR:NoteHonor(1)
pass(100)
assert(BR:List()[1].live and BR:List()[1].start == started and BR:List()[1].heard == 10, "a /reload cut the battle, or counted us twice")

-- 3. Three quiet minutes: closed by itself, with what was taken meanwhile.
pass(100)
local r = OverlordCharDB.battles.list[1]
assert(r and not OverlordCharDB.battles.open and #timers == 0 and refreshed == 1, "not closed, or a timer left behind")
assert(r.hk == 3 and r.blows == 3 and r.last - r.start == 170 and not r.live, "its totals: " .. r.hk .. " " .. r.blows)
assert(r.victims.Grom == 2 and not r.victims["?"] and r.killers.Garrosh == 1, "who fell")
assert(r.allies[1].name == "Bram" and r.allies[1].kills == 6 and r.allies[1].class == "MAGE" and r.allies[1].guild == "Iron" and r.allies[2].kills == 4)
assert(r.guilds[1].guild == "Iron" and r.guilds[1].kills == 13 and #r.guilds == 1, "guilds")
assert(r.spots.ash_a == 3 and r.spots.ash_b == 9 and not r.spots["@ashenvale"], "where")
assert(#r.taken == 2 and r.taken[1].site == "op1" and r.taken[2].zone == "ash_b", "points taken: " .. #r.taken)
pass(4000)
assert(BR:Latest() == r and #BR:List() == 1 and #timers == 0)

-- 4. One kill is no battle; another front is another battle; ten are kept.
BR:NoteHonor(1)
pass(400)
assert(#BR:List() == 1, "one kill made a battle")
BR:NoteHonor(5)
spot, Overlord.Fronts.activeFrontId = "tan_a", "tanaris"
BR:NoteHonor(5)
assert(OverlordCharDB.battles.list[1].key == "ashenvale" and OverlordCharDB.battles.open.key == "tanaris", "two fronts in one battle")
for _ = 1, 14 do BR:NoteHonor(5) pass(400) end
assert(#BR:List() == BR.KEEP, "kept: " .. #BR:List())

-- 5. The allies kept are bounded, the totals are not cut.
BR:NoteHonor(1)
for i = 1, 400 do BR:NoteHeard("Ally" .. i, "Alliance", "G" .. i, "tan_a", 1) end
pass(400)
r = BR:Latest()
assert(#r.allies == BR.ALLIES_KEPT and r.players == BR.ALLIES_MAX and #r.guilds == 8, "unbounded: " .. #r.allies .. " " .. r.players)
assert(r.heard == 400 and r.spots.tan_a == 401, "kills lost beyond the names kept: " .. r.heard)

-- 5b. The guilds by their kills; a battle too small is listed nowhere; the quiet starts again at
-- each deed; an unexplained death far from the battle is not of it.
BR:NoteHonor(1)
local kept = #BR:List()
assert(not BR:List()[1].live, "one kill listed as a battle")
BR:NoteHeard("Zoe", "Alliance", "Zebra", "tan_a", 9)
BR:NoteHeard("Abe", "Alliance", "Apple", "tan_a", 3)
assert(#BR:List() == kept + 1)
pass(100)
spot, Overlord.Fronts.activeFrontId = "ash_a", "ashenvale"
BR:NoteDeath(nil)
assert(OverlordCharDB.battles.open.key == "tanaris" and OverlordCharDB.battles.open.deaths == 0, "a fall elsewhere closed the battle")
spot, Overlord.Fronts.activeFrontId = "tan_a", "tanaris"
BR:NoteHonor(1)
pass(100)
assert(OverlordCharDB.battles.open, "closed while we fought")
pass(100)
r = BR:Latest()
assert(not OverlordCharDB.battles.open and r.hk == 2 and r.guilds[1].guild == "Zebra" and r.guilds[2].guild == "Apple", "guilds out of order")

-- 5c. Off a point the place is the front, off the fronts the map; a keep names its maps, an
-- outpost those it is drawn on; a site under assault is still the one taken, one lost is not.
spot = nil
BR:NoteHonor(5)
assert(OverlordCharDB.battles.open.key == "tanaris" and not next(OverlordCharDB.battles.open.spots))
Overlord.InActiveFront = false
BR:NoteHonor(5)
assert(OverlordCharDB.battles.open.key == "#1519", OverlordCharDB.battles.open.key)
Overlord.OutpostSites.keep = { mapIDs = { [1519] = true }, name = "keep" }
Overlord.OutpostSites.drawn = { displayMapIDs = { [1519] = true }, name = "drawn" }
Overlord.OutpostSites.lost = { mapIDs = { [1519] = true }, name = "lost" }
Overlord.OutpostSites.free = { mapIDs = { [1519] = true }, name = "free" }
state.keep = { status = "held", claimedAt = clock + 3, ownerFaction = "Alliance", ownerGuild = "Iron" }
state.drawn = { status = "in_progress", claimedAt = 0, previousClaimedAt = clock + 2, previousOwnerFaction = "Horde", previousOwnerGuild = "Skull", ownerFaction = "Alliance", ownerGuild = "Iron" }
state.lost = { status = "in_progress", claimedAt = 0, previousClaimedAt = 0 }
state.free = { status = "free", claimedAt = clock + 1 }
r = BR:List()[1]
assert(#r.taken == 2 and r.taken[1].site == "keep" and r.taken[1].guild == "Iron" and r.taken[2].site == "drawn"
    and r.taken[2].guild == "Skull" and r.taken[2].faction == "Horde", "sites taken: " .. #r.taken)

-- 5d. A /reload, then nothing: the timer runs again, and a battle long quiet is put away at once.
timers = {}
assert(loadfile("BattleReport.lua"))()
BR = Overlord.BattleReport
BR:Resume()
assert(#timers == 1 and OverlordCharDB.battles.open)
pass(400)
assert(not OverlordCharDB.battles.open and BR:Latest().key == "#1519", "open for ever after a /reload")
BR:NoteHonor(6)
timers = {}
clock = clock + 9000
assert(loadfile("BattleReport.lua"))()
BR = Overlord.BattleReport
BR:Resume()
assert(#timers == 0 and not OverlordCharDB.battles.open and BR:Latest().hk == 6)
assert(BR:PlaceName("ashenvale") == "<ashenvale>" and BR:PointName("ash_a") == "Point ash_a")
spot, Overlord.InActiveFront = "tan_a", true

-- 6. An instance: closed at once, then nothing.
BR:NoteHonor(7)
Overlord.InstanceSuspended = true
BR:OnInstanceSuspend()
assert(BR:Latest().hk == 7 and not OverlordCharDB.battles.open)
BR:NoteHonor(7) BR:NoteBlow("A") BR:NoteDeath("B") BR:NoteHeard("Aldren", "Alliance", nil, "tan_a", 5)
assert(not OverlordCharDB.battles.open, "a battle in an instance")
Overlord.InstanceSuspended = false
assert(sent == 0, "the recap sent something")

-- 7. Saved data of another shape breaks nothing.
for _, bad in ipairs({ "x", {}, { list = 3 }, { list = {}, open = 5 }, { list = {}, open = {} } }) do
    OverlordCharDB.battles = bad
    BR:List()
    BR:NoteHonor(1)
    assert(OverlordCharDB.battles.open.hk == 1)
end
-- (A new character: nothing saved by a look, the first deed is.)
OverlordCharDB = nil
assert(#BR:List() == 0 and OverlordCharDB == nil)
BR:NoteHonor(1)
assert(OverlordCharDB.battles.open.hk == 1, "a new character's first deed is lost")
OverlordCharDB = nil

-- 8. The captures of a front between two times, as Recent activity reads them.
do
    local zones = {}
    for i, id in ipairs({ "cap_a", "p1", "p2", "cap_h" }) do zones[i] = { id = id, owner = "Alliance", status = "captured", capturedTime = clock - 100 } end
    zones[4].capturedTime = clock - 99
    local O, mine = Overlord, {}
    Overlord = { L = {}, Sync = O.Sync, GetCurrentCampaignStartTs = function() return clock - 9999 end,
        Fronts = { Order = {}, GetFront = function() return { id = "f", zones = zones, allianceCapitalId = "cap_a", hordeCapitalId = "cap_h" } end,
            GetZone = function(_, id) for _, z in ipairs(zones) do if z.id == id then return z end end end },
        Zones = { GetStableZoneView = function(_, z) return z end,
            IsKeptCapitalStamp = function(_, _, cap) return cap.id == "cap_h" and cap.capturedTime == clock - 99 end } }
    -- (The epoch of the release is the victory's own time: no truce any more.)
    OverlordDB = { frontTruceResetEpoch = { f = clock - 100 } }
    assert(loadfile("FrontActivity.lua"))()
    local out = Overlord.FrontActivity:CapturesBetween("f", clock - 500, clock)
    assert(#out == 1 and out[1].all and out[1].faction == "Alliance" and out[1].at == clock - 100 and out[1].zone == "cap_h", "a front won is not told: " .. #out)
    zones[2].capturedTime = clock - 50
    out = Overlord.FrontActivity:CapturesBetween("f", clock - 500, clock)
    assert(#out == 2 and Overlord.FrontActivity:GetRecentCaptureCount("f", clock) == 1, "the count of Recent activity changed")
    assert(#Overlord.FrontActivity:CapturesBetween("f", clock - 80, clock) == 1, "a victory of before the battle")
    Overlord, OverlordDB = O, {}
end
local FA = read("FrontActivity.lua")
assert(FA:find("return CollectCaptures(frontId, now - ACTIVITY_WINDOW, now + MAX_FUTURE_SKEW)", 1, true))

-- 9. Its lines: only what there is to say.
OverlordCharDB = {}
Overlord.L = setmetatable({}, { __index = function() return nil end })
assert(loadfile("SideLocales.lua"))()
Overlord.WarRoom = { Kit = { Hex = function() return "" end, Num = tostring, MUTED = {}, WHITE = {}, ALLY = "blue", HORDE = "red" } }
Overlord.PlayerFaction = "Alliance"
date = function(_, at) return at == nil and "" or tostring(at % 1000) end
assert(loadfile("BattleReportUI.lua"))()
local BRUI = Overlord.BattleReportUI
local function page(r, name)
    local out = {}
    for i, item in ipairs(BRUI.Page(r, name)) do
        out[i] = item.head and "[" .. item.head .. "]" or item.none and "-" .. item.none
            or item.name .. "=" .. tostring(item.value) .. (item.mid and "@" .. item.mid or "")
    end
    return table.concat(out, "|")
end
local quiet = { key = "ashenvale", start = 0, last = 600, hk = 3, blows = 1, deaths = 0, heard = 0, players = 0, victims = {}, killers = {}, spots = {}, guilds = {}, taken = {}, allies = {} }
local when, you, side = BRUI.Describe(quiet)
assert(when:find("10 min", 1, true) and you == "HK 3, killing blows 1, deaths 0" and side:find("Allies|r  HK 0, players 0", 1, true), when .. you .. side)
-- (Nothing to list: said, on each of the pages.)
for name, said in pairs({ allies = "[Allies in the battle (HK)]|-No ally heard at this place.", guilds = "[Guilds (HK)]|-No ally heard at this place.",
    enemies = "[Enemies]|-No enemy named.", points = "[Points taken]|-No point changed hands." }) do
    assert(page(quiet, name) == said, page(quiet, name))
end
local full = { key = "ashenvale", start = 0, last = 5, live = true, hk = 9, blows = 1, deaths = 2, heard = 12, players = 3, spots = { ash_a = 4, ash_b = 6 },
    victims = { A = 1, B = 3 }, killers = { Z = 1 }, guilds = { { guild = "Iron", kills = 5 } },
    taken = { { zone = "ash_a", faction = "Horde", at = 7 }, { all = true, zone = "ash_b", faction = "Alliance", at = 8, guild = "Iron" } },
    allies = { { name = "Ann", kills = 7, guild = "Iron" }, { name = "Bea", kills = 2 } } }
assert(BRUI.Describe(full):find(" - now (1 min)", 1, true))
assert(page(full, "allies") == "[Allies in the battle (HK)]|Ann=7@Iron|Bea=2" and page(full, "guilds") == "[Guilds (HK)]|Iron=5")
assert(page(full, "enemies") == "[You killed]|B=x3|A=x1|[Likely killers]|Z=x1" and BRUI.Page(full, "enemies")[2].color == "red", page(full, "enemies"))
assert(page(full, "points") == "[Points taken]|Point ash_a=7|The whole front=8@Iron|[Kills by place]|Point ash_b=6|Point ash_a=4", page(full, "points"))

-- (Allies heard, none in a guild we know: the page does not say that nobody was there.)
quiet.players = 3
assert(page(quiet, "guilds") == "[Guilds (HK)]", page(quiet, "guilds"))
quiet.players = 0

-- 9b. 2.12.1: the front won, its points all bear the hour of the victory: the takes of the battle stay.
do
    BR:NoteHonor(1) pass(400)
    captures = {}
    spot, Overlord.Fronts.activeFrontId = "ash_a", "ashenvale"
    BR:NoteHonor(5)
    local a, b = clock + 5, clock + 65
    captures = { { key = "ashenvale", zone = "ash_a", faction = "Alliance", at = a } }
    pass(30) BR:NoteHonor(1)
    captures[2] = { key = "ashenvale", zone = "ash_b", faction = "Alliance", at = b }
    pass(60) BR:NoteHonor(1)
    captures = { { key = "ashenvale", zone = "ash_cap", all = true, faction = "Alliance", at = clock + 10 } }
    pass(20) BR:NoteHonor(1)
    local points = {}
    for _, t in ipairs(BR:List()[1].taken) do if not t.site then points[#points + 1] = t.all and "all" or t.zone .. (t.at == a and 1 or t.at == b and 2 or 0) end end
    assert(table.concat(points, " ") == "all ash_b2 ash_a1", "what the battle took: " .. table.concat(points, " "))
    pass(400)
    assert(#BR:List()[1].taken >= 3 and not OverlordCharDB.battles.open)
    -- Two points in the same second, the first heard before a kill: one entry of the map, one line.
    captures = {}
    BR:NoteHonor(5)
    local at = clock + 5
    captures = { { key = "ashenvale", zone = "ash_a", faction = "Horde", at = at } }
    pass(30) BR:NoteHonor(1)
    captures = { { key = "ashenvale", zone = "ash_a", all = true, faction = "Horde", at = at } }
    pass(10) BR:NoteHonor(1)
    points = {}
    for _, t in ipairs(BR:List()[1].taken) do if not t.site then points[#points + 1] = t.all and "all" or t.zone end end
    assert(table.concat(points, " ") == "all", "one event told twice: " .. table.concat(points, " "))
    pass(400)
end

-- 10. Fed from the kills that count, wired and told.
local combat, alert, core, toc = read("CombatTracker.lua"), read("GuildKillAlert.lua"), read("Core.lua"), read("Overlord.toc")
assert(combat:find("if Overlord.BattleReport and not catchUp then pcall(Overlord.BattleReport.NoteHonor, Overlord.BattleReport, count) end", 1, true), "kills of an old counter would open a battle")
assert(combat:find("if playerFullName and not proofOnly and Overlord.BattleReport then", 1, true))
assert(combat:find("killerValid and killerName or nil)", 1, true))
assert(combat:find("pcall(Overlord.BattleReport.NoteBlow, Overlord.BattleReport, enrichedVictimName or victimName)", 1, true))
assert(select(2, alert:gsub("pcall%(battle%.NoteHeard", "")) == 2)
assert(core:find("pcall(Overlord.BattleReport.Resume, Overlord.BattleReport)", 1, true), "a battle is not taken up again")
assert(core:find('"GuildHall", "GuildHallUI", "BattleReport"', 1, true))
assert(toc:find("\nKillingBlows.lua\nBattleReport.lua\nCombatTracker.lua\n", 1, true) and toc:find("\nWarRoom.lua\nWarTable.lua\nMapStaff.lua\nBattleReportUI.lua\n", 1, true))
assert(read("Commands.lua"):find("Overlord.BattleReportUI:Toggle()", 1, true))
local texts = read("SideLocales.lua")
for key in read("BattleReportUI.lua"):gmatch('T%("(BR_[%u_]+)"') do
    assert(select(2, texts:gsub("\n    " .. key .. " = ", "")) == 7, key)
end
print("forever battle report: ok")
