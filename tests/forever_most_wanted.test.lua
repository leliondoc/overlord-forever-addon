-- Most Wanted (top five enemies, local only) and the network health indicator level.
local now = 1000
GetTime = function() return now end
IsInInstance = function() return false end
CreateFrame = nil -- no event frame in the harness: handlers are called directly
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }
local printed = {}
Overlord = {
    PlayerFaction = "Alliance",
    InstanceSuspended = false,
    L = {},
    PrintNotification = function(_, text) printed[#printed + 1] = text end,
    SafeGetUnitName = function(_, unit) return unit end,
    Zones = { GetEnemyFactionName = function() return "Horde" end },
    Sync = { CanonicalForeverName = function(_, name) return name end },
}
OverlordDB = { config = {} }
local units = {}
UnitExists = function(unit) return units[unit] ~= nil end
UnitIsPlayer = function(unit) return units[unit] ~= nil end
UnitFactionGroup = function(unit) return units[unit] end

-- Display cache already sorted by kills, with faction in meta[name][2].
Overlord.Leaderboard = { kills = {} }
Overlord.Leaderboard._displayCache = {
        sortedKills = {
            { name = "Ally One", kills = 9000 }, { name = "Horde One", kills = 8000 },
            { name = "Horde Two", kills = 7000 }, { name = "Ally Two", kills = 6500 },
            { name = "Horde Three", kills = 6000 }, { name = "Horde Four", kills = 5000 },
            { name = "Horde Five", kills = 4000 }, { name = "Horde Six", kills = 3000 },
        },
        meta = {
            ["Ally One"] = { "WARRIOR", "Alliance" }, ["Ally Two"] = { "MAGE", "Alliance" },
            ["Horde One"] = { "ROGUE", "Horde" }, ["Horde Two"] = { "SHAMAN", "Horde" },
            ["Horde Three"] = { "HUNTER", "Horde" }, ["Horde Four"] = { "WARLOCK", "Horde" },
            ["Horde Five"] = { "PRIEST", "Horde" }, ["Horde Six"] = { "DRUID", "Horde" },
        },
    killSource = Overlord.Leaderboard.kills,
}

assert(loadfile("Nemesis.lua"))()
local MW = Overlord.MostWanted
MW:Refresh(true)
assert(#MW.list == 5, "Most Wanted must hold five enemies")
assert(MW.list[1].name == "Horde One" and MW.list[1].rank == 1, "first enemy is not #1")
assert(MW:IsWanted("Horde Five") and not MW:IsWanted("Horde Six"), "sixth enemy listed")
assert(not MW:IsWanted("Ally One"), "an ally was listed as Most Wanted")

-- 2.12.1: the ranking moves and no window asks for it: a new view is asked for, ten minutes apart.
do
    local lb, asked = Overlord.Leaderboard, 0
    lb.EnsureDisplayCache = function() asked = asked + 1 end
    lb._displayCache.epoch, lb._displayCacheEpoch, Overlord._deferredModuleInitDone = 4, 4, true
    for _ = 1, 20 do now = now + 61 MW:Refresh() end
    assert(asked == 0, "a view asked for while nothing has changed")
    lb._displayCacheEpoch = 5
    for _ = 1, 20 do now = now + 61 MW:Refresh() end
    assert(asked == 2 and #MW.list == 5, "views asked for in twenty minutes: " .. asked)
    lb.EnsureDisplayCache, lb._displayCache.epoch = nil, 5
end

-- Alert once, then per-player-- Alert once, then per-player and global delays.
units["Horde Two"], units["Horde Three"], units["Ally One"] = "Horde", "Horde", "Alliance"
MW:OnNameplateAdded("Horde Two")
assert(#printed == 1 and printed[1]:find("Horde Two", 1, true) and printed[1]:find("#2", 1, true),
    "Most Wanted alert missing or wrong rank")
MW:OnNameplateAdded("Horde Two")
assert(#printed == 1, "same enemy alerted twice")
now = now + 5
MW:OnNameplateAdded("Horde Three")
assert(#printed == 1, "global alert gap not respected")
now = now + 30
MW:OnNameplateAdded("Horde Three")
assert(#printed == 2, "second Most Wanted enemy not alerted after the global gap")
MW:OnNameplateAdded("Ally One")
assert(#printed == 2, "an ally triggered an alert")

-- Nothing in an instance; alerts can be switched off.
now = now + 1000
Overlord.InstanceSuspended = true
MW:OnNameplateAdded("Horde Two")
assert(#printed == 2, "Most Wanted alerted inside an instance")
Overlord.InstanceSuspended = false
-- 2.0.4: switched in the options only (no /ov wanted command any more).
MW:SetAlertsEnabled(false)
assert(OverlordDB.config.mostWantedAlerts == false, "switching the alerts off did not stick")
MW:OnNameplateAdded("Horde Two")
assert(#printed == 2, "a Nemesis alert showed while switched off")
MW:SetAlertsEnabled(true)

-- Weekly reset: a display cache of the previous campaign never names last week's players.
local lastWeek = Overlord.Leaderboard._displayCache
Overlord.Leaderboard.kills = {} -- the reset swaps in a new score table
local ensured = 0
Overlord.Leaderboard.EnsureDisplayCache = function() ensured = ensured + 1 end
MW:Refresh(true)
assert(#MW.list == 0 and not MW:IsWanted("Horde One"), "last week's Most Wanted survived the reset")
assert(ensured == 1, "a stale view did not ask for a fresh one")
-- The reset itself empties the list at once (no 60 s wait for the ticker).
lastWeek.killSource = Overlord.Leaderboard.kills
MW:Refresh(true)
assert(MW:IsWanted("Horde One"), "fixture: list not rebuilt")
MW:ResetForCampaign()
assert(#MW.list == 0 and not MW:IsWanted("Horde One"), "the weekly reset kept last week's Most Wanted")
lastWeek.killSource = Overlord.Leaderboard.kills
MW:Refresh(true)
assert(#MW.list == 5, "a current view was not used")

-- Skull on the Blizzard nameplate, right of the health bar; gone when the plate is
-- recycled, in an instance and at the weekly reset.
local function stubFrame()
    local f = { shown = false }
    function f:SetSize() end
    function f:SetPoint(_, anchor) self.anchor = anchor end
    function f:ClearAllPoints() end
    function f:SetParent(p) self.parent = p end
    function f:GetParent() return self.parent end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:CreateTexture() return { SetAllPoints = function() end, SetTexture = function() end, SetTexCoord = function() end } end
    return f
end
CreateFrame = function(_, _, parent) local f = stubFrame(); f.parent = parent; return f end
local plates = {}
C_NamePlate = { GetNamePlateForUnit = function(unit) return plates[unit] end }
plates["Horde Four"] = { UnitFrame = { healthBar = {} } }
units["Horde Four"] = "Horde"
now = now + 1000
MW:OnNameplateAdded("Horde Four")
local skull = MW.skulls["Horde Four"]
assert(skull and skull.shown and skull.anchor == plates["Horde Four"].UnitFrame.healthBar,
    "no skull next to the health bar of a Most Wanted enemy")
MW:HideSkull("Horde Four")
assert(not skull.shown, "the skull stayed on a recycled nameplate")
MW:OnNameplateAdded("Horde Four")
MW:OnInstanceSuspend()
assert(not skull.shown, "a skull stayed visible in an instance")
MW:OnNameplateAdded("Horde Four")
MW:ResetForCampaign()
assert(not skull.shown, "last week's skull survived the weekly reset")
assert(skull.anchor == plates["Horde Four"].UnitFrame.healthBar, "skull not anchored on the health bar")

-- 2.11.0: the enemies the player marks: their own icon and line, apart from the five Nemesis.
do
    OverlordCharDB = {}
    local target
    local realName, realExists = Overlord.SafeGetUnitName, UnitExists
    Overlord.SafeGetUnitName = function(_, unit) if unit == "target" then return target end return unit end
    UnitExists = function(unit) return units[unit == "target" and target or unit] ~= nil end
    UnitIsPlayer = function(unit) return unit ~= "Horde Boar" and units[unit == "target" and target or unit] ~= nil end
    UnitFactionGroup = function(unit) return units[unit == "target" and target or unit] end
    C_NamePlate.GetNamePlates = function() local out = {} for unit in pairs(plates) do out[#out + 1] = { namePlateUnitToken = unit } end return out end
    units["Horde Nine"] = "Horde"
    plates["Horde Nine"] = { UnitFrame = { healthBar = {} } }
    now = now + 5000
    MW:Refresh(true)
    local base = #printed
    MW:HandleMark()
    target = "Ally One"
    MW:HandleMark()
    assert(#printed == base + 2 and #MW:MarkNames() == 0 and printed[#printed]:find("Target an enemy", 1, true), "an ally marked")
    target = "Horde Nine"
    MW:HandleMark()
    local icon = MW.skulls["Horde Nine"]
    assert(MW:MarkNames()[1] == "Horde Nine" and icon and icon.shown and icon._marked, "no mark on the plate in sight")
    assert(not MW:IsWanted("Horde Nine") and MW:PayBounty("Horde Nine") == 0, "a mark counts as a Nemesis")
    -- (No alert for the one just marked; then as a Nemesis, also with the Nemesis alerts off.)
    base = #printed
    MW:OnNameplateAdded("Horde Nine")
    assert(#printed == base, "told of the enemy in front of us")
    now = now + 700
    MW:SetAlertsEnabled(false)
    UnitOnTaxi = function() return true end
    MW:OnNameplateAdded("Horde Nine")
    assert(#printed == base, "told on a flight path")
    UnitOnTaxi = function() return false end
    MW:OnNameplateAdded("Horde Nine")
    assert(#printed == base + 1 and printed[#printed]:find("Marked enemy nearby: Horde Nine", 1, true), "no word of a marked enemy")
    MW:OnNameplateAdded("Horde Four")
    assert(not MW.skulls["Horde Four"].shown, "a Nemesis shown with the alerts off")
    MW:SetAlertsEnabled(true)
    -- (The weekly reset and a /reload keep it; a Nemesis wears the skull.)
    MW:ResetForCampaign()
    assert(icon.shown and MW:Watching(), "the weekly reset took the mark away")
    OverlordCharDB.enemyMarks[2], OverlordCharDB.enemyMarks[3] = "Horde Nine", 12
    MW.markByKey = {}
    MW:LoadMarks()
    assert(#OverlordCharDB.enemyMarks == 1 and MW.markByKey["horde nine"], "the marks are not read back")
    MW:Refresh(true)
    target = "Horde Four"
    MW:HandleMark()
    assert(MW.skulls["Horde Four"].shown and not MW.skulls["Horde Four"]._marked)
    -- (One frame per plate: the icon changes with who stands there.)
    MW.byKey["horde nine"] = MW.byKey["horde four"]
    MW:OnNameplateAdded("Horde Nine")
    assert(icon.shown and not icon._marked, "a marked enemy who becomes a Nemesis keeps the mark")
    MW.byKey["horde nine"] = nil
    MW:OnNameplateAdded("Horde Nine")
    assert(icon._marked)
    -- Twenty at most: the oldest goes, and it is said. Removed by the same click or by name.
    for i = 1, 19 do
        target = "Foe " .. string.char(64 + i)
        units[target] = "Horde"
        MW:HandleMark()
    end
    local list = MW:MarkNames()
    assert(#list == 20 and list[1] == "Horde Four" and list[20] == "Foe S" and printed[#printed]:find("Horde Nine", 1, true) and not icon.shown,
        "the oldest mark: " .. #list .. " " .. list[1])
    MW:HandleMark()
    assert(#MW:MarkNames() == 19 and not MW.markByKey["foe s"])
    MW:HandleMark("foe a")
    MW:HandleMark("nobody")
    assert(#MW:MarkNames() == 18 and not MW.markByKey["foe a"] and printed[#printed]:find("nobody is not marked", 1, true))
    IsInInstance = function() return true end
    MW:HandleMark()
    assert(#MW:MarkNames() == 18, "marked in an instance")
    IsInInstance = function() return false end
    MW:HideAllSkulls()
    -- (A new character has no saved table yet.)
    MW.markByKey, OverlordCharDB = {}, nil
    target = "Horde Nine"
    MW:HandleMark()
    assert(OverlordCharDB.enemyMarks[1] == "Horde Nine", "a click with no effect and no word")
    -- (The game's own events: read back at login, seen with the Nemesis alerts off.)
    local handler, savedMW = nil, Overlord.MostWanted
    local plain = CreateFrame
    CreateFrame = function(...)
        local w = plain(...)
        w.RegisterEvent = function() end
        w.SetScript = function(_, _, fn) handler = fn end
        return w
    end
    Overlord.MostWanted = nil
    assert(loadfile("Nemesis.lua"))()
    local fresh = Overlord.MostWanted
    fresh:SetAlertsEnabled(false)
    handler(nil, "PLAYER_ENTERING_WORLD")
    handler(nil, "NAME_PLATE_UNIT_ADDED", "Horde Nine")
    assert(fresh.skulls["Horde Nine"].shown and fresh.skulls["Horde Nine"]._marked, "the marks do not come back at login")
    handler(nil, "NAME_PLATE_UNIT_REMOVED", "Horde Nine")
    assert(not fresh.skulls["Horde Nine"].shown)
    fresh:SetAlertsEnabled(true)
    Overlord.MostWanted, CreateFrame, OverlordCharDB = savedMW, plain, nil
    MW.markByKey = {}
    Overlord.SafeGetUnitName, UnitExists = realName, realExists
end
CreateFrame, C_NamePlate = nil, nil

-- 2.0.4: our killing blow on a Most Wanted pays 10 coins, once per wanted player per
-- half hour, nothing for someone else, nothing in an instance.
do
    local sync = Overlord.Sync
    local canon = sync and sync.CanonicalForeverName and sync:CanonicalForeverName("Horde One") or "Horde One"
    MW.byKey = { [canon:lower()] = { name = "Horde One", key = canon:lower(), rank = 1 } }
    local paid, shown = 0, 0
    local savedRes = Overlord.Ressources
    Overlord.Ressources = { AddGold = function(_, amount) paid = paid + amount; shown = shown + 1; return amount end }
    assert(MW:PayBounty("Horde One") == 10 and paid == 10 and shown == 1, "no bounty on a Most Wanted")
    assert(MW:PayBounty("Horde One") == 0 and paid == 10, "the same Most Wanted paid twice in half an hour")
    assert(MW:PayBounty("Horde Nobody") == 0, "a bounty on a player without the skull")
    now = now + MW.BOUNTY_PER_PLAYER_SEC
    assert(MW:PayBounty("Horde One") == 10 and paid == 20, "the bounty did not come back after half an hour")
    now = now + MW.BOUNTY_PER_PLAYER_SEC
    IsInInstance = function() return true end
    assert(MW:PayBounty("Horde One") == 0, "a bounty paid in an instance")
    IsInInstance = function() return false end
    -- At the 100 cap nothing is gained, and that player's half hour is not used up.
    now = now + MW.BOUNTY_PER_PLAYER_SEC
    local fullGold = Overlord.Ressources.AddGold
    Overlord.Ressources.AddGold = function() return 0 end
    assert(MW:PayBounty("Horde One") == 0, "a bounty was paid above the cap")
    Overlord.Ressources.AddGold = fullGold
    assert(MW:PayBounty("Horde One") == 10, "a kill at the cap used up the half hour")
    MW:ResetForCampaign()
    assert(next(MW.bountyAt) == nil, "bounty memory survived the weekly reset")
    Overlord.Ressources = savedRes
end

-- Network indicator: a stuck ladder round alone stays green; real losses turn it orange.
assert(loadfile("NetworkHealth.lua"))()
local NH = Overlord.NetworkHealth
Overlord.Sync._addonSendStats = { CHANNEL = { ok = 100, refused = 0 }, WHISPER = { ok = 50, refused = 0 } }
Overlord.Relay = { stats = { sent = 1000, dropped = 2, received = 900 },
    GetQueueSummary = function() return { total = 1, catchup = 0, catchupMax = 16, state = 0, stateMax = 24 } end }
Overlord.Sync.GetPagedLeaderboardSummary = function()
    return { status = "interrupted (no reply); bucket retained", pages = 3, rows = 30, protocol = 6 }
end
local level, rows, overall = NH:IndicatorLevel()
assert(level == "ok" and overall == "warn" and #rows == 4, "an interrupted catch-up colored the indicator")
Overlord.Relay.stats.dropped = 30 -- 3 % of 1000
level = NH:IndicatorLevel()
assert(level == "warn", "relay losses did not turn the indicator orange")
print("Most Wanted: top five enemies, alert delays, instance cutoff, toggle; network indicator levels OK")
