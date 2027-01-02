-- Exercise the real Forever event handlers with Blizzard's session counters.
assert(loadfile("tests/forever_leaderboard.test.lua"))()

local clock, honorableKills, killingBlows = 100, 10, 2
local scheduled = {}
function GetTime() return clock end
function GetPVPSessionStats() return honorableKills, 0 end
function IsInInstance() return false, "none" end
function GetInstanceInfo() return nil, "none" end
function IsInRaid() return false end
function IsInGroup() return false end
function UnitExists() return false end
function UnitGUID(unit) return unit == "player" and "Player-1-LOCAL" or nil end
function UnitNameFromGUID(guid)
    return ({ ["Player-2-VICTIM_A"] = "Victim A",
        ["Player-2-VICTIM_B"] = "Victim B" })[guid]
end
function GetAchievementCriteriaInfo(id, index) if id == 1487 and index == 1 then return "Killing blows", 0, false, killingBlows, 0 end end
C_Timer.After = function(delay, callback)
    scheduled[#scheduled + 1] = { due = clock + delay, callback = callback }
end
local registeredEvents = {}
CreateFrame = function()
    return { RegisterEvent = function(_, event) registeredEvents[event] = true end,
        UnregisterEvent = function(_, event) registeredEvents[event] = nil end,
        RegisterUnitEvent = function() end, SetScript = function() end }
end

local function advance(seconds)
    local untilTime = clock + seconds
    while true do
        local nextIndex, nextDue
        for index, timer in ipairs(scheduled) do
            if timer.due <= untilTime and (not nextDue or timer.due < nextDue) then
                nextIndex, nextDue = index, timer.due
            end
        end
        if not nextIndex then break end
        local timer = table.remove(scheduled, nextIndex)
        clock = timer.due
        timer.callback()
    end
    clock = untilTime
end

Overlord.InActiveFront = false
Overlord.Zones.GetCurrentPlayerZone = function() return nil end
Overlord.Sync.BroadcastKill = function() end
Overlord.L.KILL_CONFIRM = "%s: %d"
assert(loadfile("CombatTracker.lua"))()
Overlord.Combat:Initialize()
local playerName = Overlord.Sync:GetPlayerFullName()
local function score() return Overlord.Leaderboard.kills[playerName] or 0 end

-- Every role gets exactly the official delta, independent of damage/healing.
for _, role in ipairs({ "DAMAGER", "HEALER", "TANK" }) do
    UnitGroupRolesAssigned = function() return role end
    honorableKills = honorableKills + 1
    Overlord.Combat:OnPVPKillsChanged("player")
    Overlord.Combat:OnPVPKillsChanged("player")
end
assert(score() == 3, "Role or duplicate notification changed the official VH count")


-- Named killing blows are evidence, never a second source of leaderboard points.
Overlord.Combat:OnPartyKillEvent("Player-1-LOCAL", "Player-2-VICTIM_A")
assert(score() == 3, "Killing blow added a point before Blizzard awarded an HK")
honorableKills, killingBlows = 14, 3
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 4, "KB before HK counted twice")
honorableKills, killingBlows = 15, 4
Overlord.Combat:OnPVPKillsChanged("player")
Overlord.Combat:OnPartyKillEvent("Player-1-LOCAL", "Player-2-VICTIM_B")
advance(10)
assert(score() == 5, "HK before KB or delayed backup counted twice")

Overlord.InActiveFront = true
Overlord.Fronts.IsFeaturedFrontActive = function() return Overlord.InActiveFront end
local gold = 0
Overlord.Ressources = { AddGold = function(_, count) gold = gold + count end }
honorableKills = 16
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 6 and gold == 1, "Featured front must grant gold but never multiply HK")
Overlord.InActiveFront = false

-- A batched counter increase must not be capped at the old limit of 40.
honorableKills = 96
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 86, "Batched legitimate HKs were lost")

-- Missing data is not zero; the next valid reading keeps the previous reference.
GetPVPSessionStats = function() return nil end
Overlord.Combat:OnPVPKillsChanged("player")
honorableKills = 97
GetPVPSessionStats = function() return honorableKills, 0 end
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 87, "Transient counter outage lost an HK")

-- A daily reset never subtracts weekly points or replays old totals.
honorableKills = 0
Overlord.Combat:OnPVPKillsChanged("player")
honorableKills = 1
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 88, "Daily reset changed weekly history")

-- Instance credits are baselined, including changes while events are suspended.
Overlord.InstanceSuspended = true
honorableKills = 40
Overlord.Combat:OnPVPKillsChanged("player")
Overlord.InstanceSuspended = false
Overlord.Combat:Resume()
honorableKills = 41
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 89, "Instance points leaked into the outdoor leaderboard")
-- 2.2.2: the counter still read its value from before the battleground at the exit (PvP data
-- late): the battleground's kills come with the first outdoor event, never credited.
Overlord.InstanceSuspended = true
Overlord.InstanceSuspended = false
Overlord.Combat:Resume() -- reads 41, the battleground made it 47
honorableKills = 48
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 89, "Battleground kills credited after a late counter")
honorableKills = 49
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 90, "The next outdoor kill was lost")
-- The late counter read again a few seconds after the exit: the first kill then counts.
Overlord.Combat:Resume() -- reads 49, the battleground made it 55
honorableKills = 55
advance(4)
honorableKills = 56
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 91, "The re-read after the exit lost the first outdoor kill")
-- Nothing changes for later events.
honorableKills = 40
Overlord.Combat:OnPVPKillsChanged("player")
honorableKills = 41
Overlord.Combat:OnPVPKillsChanged("player")
Overlord.Leaderboard.kills[playerName] = 89
-- 2.2.2: the guard covers the first minutes after the exit only: kills long after it count.
Overlord.Combat:Resume() -- reads 41
advance(130)
honorableKills = 46
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 94, "Kills two minutes after an instance exit were dropped")
honorableKills = 41
Overlord.Combat:OnPVPKillsChanged("player")
honorableKills = 40
Overlord.Combat:OnPVPKillsChanged("player")
honorableKills = 41
Overlord.Combat:OnPVPKillsChanged("player")
Overlord.Leaderboard.kills[playerName] = 89

-- Prefer the lifetime counter: no daily rollover, no false zero replay.
local lifetime = 2000
GetPVPLifetimeStats = function() return lifetime end
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 89, "Switching counter imported historical HKs")
lifetime = 0
Overlord.Combat:OnPVPKillsChanged("player")
lifetime = 2001
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 90, "Transient lifetime zero duplicated the player's history")

-- 2026-09-29 : the lifetime counter can read 0 at login before PvP data arrives. The
-- first real reading (3434 last week + 50 today) must not be credited as one delta.
lifetime, honorableKills = 0, 50
Overlord.Combat:Resume()
lifetime = 3484
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 90, "Late lifetime data credited the player's whole history")
lifetime, honorableKills = 3485, 51
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 91, "First HK after the late lifetime rebase was lost")
-- A brand-new character really starts at 0: its first HKs still count.
lifetime, honorableKills = 0, 0
Overlord.Combat:Resume()
lifetime, honorableKills = 2, 2
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 93, "A new character's first HKs were dropped")
-- A stale non-zero lifetime read at login is not a valid reference either.
lifetime, honorableKills = 3000, 50
Overlord.Combat:Resume()
lifetime = 3484
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 93, "Stale lifetime reference credited historical HKs")
lifetime, honorableKills = 3487, 53
Overlord.Combat:OnPVPKillsChanged("player")
lifetime, honorableKills = 3587, 153
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 196, "Confirmed reference lost legitimate batched HKs")
-- Without today's counter, a valid non-zero reference keeps batched HKs...
local sessionReader = GetPVPSessionStats
GetPVPSessionStats = function() return nil end
Overlord.Combat:Resume()
lifetime = 3590
Overlord.Combat:OnPVPKillsChanged("player")
lifetime = 3593
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 202, "Missing daily counter dropped legitimate batched HKs")
-- ...while a zero reference still cannot import the whole history.
lifetime = 0
Overlord.Combat:Resume()
lifetime = 3600
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 202, "Missing daily counter let a zero reference import history")
-- ...and a stale non-zero reference cannot either.
lifetime = 3000
Overlord.Combat:Resume()
lifetime = 3484
Overlord.Combat:OnPVPKillsChanged("player")
assert(score() == 202, "Missing daily counter let a stale reference import history")
GetPVPSessionStats = sessionReader

-- Being the target or a nearby priest when someone dies is not an HK.
Overlord.Zones.GetEnemyFaction = function() return "Alliance" end
Overlord.Combat.IdentifyKiller = function() return "Nearby Priest", "Player-2-PRIEST" end
Overlord.Combat.GetEnemyClassFromNameplate = function() return "PRIEST" end
local deathSends = {}
Overlord.Sync.SendToGroup = function(_, kind) deathSends[#deathSends + 1] = "group:" .. kind end
Overlord.Sync.SendToChannel = function(_, kind) deathSends[#deathSends + 1] = "channel:" .. kind end
Overlord.Sync.BroadcastToRelay = function(_, kind) deathSends[#deathSends + 1] = "relay:" .. kind end
Overlord.Combat:OnPlayerDead()
assert((Overlord.Leaderboard.kills["Nearby Priest"] or 0) == 0,
    "A guessed killer received an exportable score")
-- The death notice (EK) feeds front activity only: group and channel, never the
-- relay (each relay copy flooded every Overlord player on every PvP death).
for _, sent in ipairs(deathSends) do
    assert(sent ~= "relay:EK", "A death notice (EK) was sent to the relay")
end
assert(score() == 202)
-- The "+N honorable kills: Total" chat line is an option, off by default (1.7.7).
do
    local lines, realPrint = {}, Overlord.PrintNotification
    Overlord.PrintNotification = function(_, msg) lines[#lines + 1] = msg end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.killChatLine = nil
    Overlord.InstanceSuspended = false
    Overlord.Combat:CreditHonorableKills(1)
    for _, msg in ipairs(lines) do
        assert(not msg:find("Total", 1, true), "the kill chat line showed while the option is off: " .. msg)
    end
    OverlordDB.config.killChatLine = true
    Overlord.Combat:CreditHonorableKills(1)
    local shown = false
    for _, msg in ipairs(lines) do if msg:find("Total", 1, true) then shown = true end end
    assert(shown, "the kill chat line did not show with the option on")
    OverlordDB.config.killChatLine = nil
    Overlord.PrintNotification = realPrint
end
-- 2.5.3: on the lifetime counter, the first +1 after a login or /reload is the kill just made
-- (it pairs with our killing blow); a bigger first jump stays a catch-up, never paired.
do
    local lifetime = 500
    GetPVPLifetimeStats = function() return lifetime end
    local notes, realKB = {}, Overlord.KillingBlows
    Overlord.KillingBlows = { NoteOwnHonorable = function(_, n) notes[#notes + 1] = n end,
        NoteOwnBlow = function() end, ResetPairing = function() end }
    Overlord.InstanceSuspended = false
    Overlord.Combat:Initialize()
    lifetime = 501
    Overlord.Combat:OnPVPKillsChanged("player")
    assert(#notes == 1 and notes[1] == 1, "the first +1 after a reload was taken as a catch-up")
    Overlord.Combat:Initialize()
    lifetime = 504
    Overlord.Combat:OnPVPKillsChanged("player")
    assert(#notes == 1, "a first jump of 3 after a reload paired with a blow")
    lifetime = 505
    Overlord.Combat:OnPVPKillsChanged("player")
    assert(#notes == 2 and notes[2] == 1, "a +1 on a confirmed baseline did not pair")
    -- A baseline of 0 (PvP data not loaded yet): its first step is never paired.
    lifetime = 0
    Overlord.Combat:Initialize()
    lifetime = 1
    Overlord.Combat:OnPVPKillsChanged("player")
    assert(#notes == 2, "a first step from a 0 baseline paired with a blow")
    GetPVPLifetimeStats = nil
    Overlord.KillingBlows = realKB
    Overlord.Combat:Initialize()
end
-- 2.9.0: a /reload in a fight: the kills made while the addon starts are counted once, from the
-- counter read at the reload. Not on a login, not with a counter at 0, not in an instance.
do
    local lifetime = 900
    GetPVPLifetimeStats = function() return lifetime end
    honorableKills = 60 -- (today's)
    local function start(noted, gained, instance)
        advance(60)
        local before = score()
        OverlordDB.reloadKills = nil
        if noted then
            OverlordDB.reloadKills = { name = playerName, total = 900, at = GetServerTime() }
            lifetime = noted
            Overlord.Combat:NoteReloadBaseline()
        end
        lifetime = 900 + gained
        local realIn = IsInInstance
        if instance then IsInInstance = function() return true, "pvp" end end
        Overlord.Combat:Initialize()
        advance(10)
        IsInInstance = realIn
        local got = score() - before
        lifetime = lifetime + 1
        if not instance then Overlord.Combat:OnPVPKillsChanged("player") end
        return got, score() - before
    end
    local got, after = start(900, 3)
    assert(got == 3 and after == 4, "kills made during a /reload: " .. got .. ", then " .. after)
    got, after = start(nil, 3)
    assert(got == 0 and after == 1, "a login credited older kills: " .. got .. ", " .. after)
    got, after = start(0, 3)
    assert(got == 3 and after == 4, "a counter not loaded at the reload: " .. got .. ", " .. after)
    got, after = start(890, 3)
    assert(got == 3 and after == 4, "a late counter at the reload credited kills already counted: " .. got .. ", " .. after)
    got, after = start(902, 3)
    assert(got == 1 and after == 2, "kills of before the reload, that session did not count: " .. got .. ", " .. after)
    got, after = start(900, -5)
    assert(got == 0 and after == 0, "a counter coming back late was taken for new kills: " .. got .. ", " .. after)
    got = start(900, 3, true)
    assert(got == 0, "a /reload inside an instance credited its kills: " .. got)
    -- A kill told by the game before our own look: the whole gain, once.
    lifetime = 900
    Overlord.Combat:Initialize()
    Overlord.Combat:SaveReloadBaseline()
    assert(OverlordDB.reloadKills.total == 900 and OverlordDB.reloadKills.name == playerName)
    Overlord.Combat:NoteReloadBaseline()
    lifetime = 902
    Overlord.Combat:Initialize()
    local before = score()
    lifetime = 903
    Overlord.Combat:OnPVPKillsChanged("player")
    advance(10)
    assert(score() - before == 3, "the kills of a /reload were counted twice or lost: " .. (score() - before))
    -- Another character's save, an old one: nothing.
    for _, saved in ipairs({ { name = "Other Player", total = 900, at = GetServerTime() },
        { name = playerName, total = 900, at = GetServerTime() - 900 } }) do
        OverlordDB.reloadKills, lifetime = saved, 900
        Overlord.Combat:NoteReloadBaseline()
        lifetime, before = 905, score()
        Overlord.Combat:Initialize()
        advance(10)
        assert(score() == before, "a save that is not this reload's credited kills")
    end
    -- Our killing blows of the meantime: the game's total, and the blow still waiting for its
    -- honorable kill, within the honorable kills found again.
    local realKB, credited, waiting = Overlord.KillingBlows, 0, 0
    Overlord.KillingBlows = { NoteOwnHonorable = function() end, NoteOwnBlow = function() end, ResetPairing = function() end,
        Waiting = function() return waiting end, CreditOwn = function(_, n) credited = credited + n end }
    local savedBlows = killingBlows
    for _, case in ipairs({ { 2, 0, 3, 2 }, { 0, 1, 3, 1 }, { 2, 1, 2, 2 }, { 2, 0, 0, 0 }, { 0, 0, 3, 0 } }) do
        killingBlows, lifetime, credited, waiting = 2133, 900, 0, case[2]
        Overlord.Combat:Initialize()
        Overlord.Combat:SaveReloadBaseline()
        assert(OverlordDB.reloadKills.blows == 2133)
        Overlord.Combat:NoteReloadBaseline()
        killingBlows, lifetime = 2133 + case[1], 900 + case[3]
        Overlord.Combat:Initialize()
        advance(10)
        assert(credited == case[4], "killing blows of a /reload: " .. credited .. " for " .. case[4])
    end
    Overlord.KillingBlows, killingBlows = realKB, savedBlows
    OverlordDB.reloadKills = nil
    GetPVPLifetimeStats = nil
    Overlord.Combat:Initialize()
end
-- 2.5.3: a hidden attacker is ours when the total killing blows (achievement 1487, read with
-- GetAchievementCriteriaInfo) moved: the kill reaches the killing blow pairing.
do
    local blows, realKB = 0, Overlord.KillingBlows
    Overlord.KillingBlows = { NoteOwnHonorable = function() end, ResetPairing = function() end,
        NoteOwnBlow = function() blows = blows + 1 end }
    local realAccess = canaccessvalue
    canaccessvalue = function(v) return v ~= "SECRET" end
    killingBlows = killingBlows + 1
    clock = clock + 30
    Overlord.Combat:OnPartyKillEvent("SECRET", "Player-2-VICTIM_C")
    advance(10)
    assert(blows == 1, "a kill with a hidden attacker and a moved killing blow total was not ours")
    clock = clock + 30
    Overlord.Combat:OnPartyKillEvent("SECRET", "Player-2-VICTIM_D")
    advance(10)
    assert(blows == 1, "a kill with a hidden attacker was ours without a new killing blow")
    -- (Usual audit) Our own blows seen with our GUID move the reference: a mate's hidden blow
    -- right after is not read as ours, even when the counter trailed our blow.
    clock = clock + 30
    killingBlows = killingBlows + 1
    Overlord.Combat:OnPartyKillEvent("Player-1-LOCAL", "Player-2-VICTIM_A")
    advance(10)
    local afterVisible = blows
    clock = clock + 30
    Overlord.Combat:OnPartyKillEvent("Player-1-LOCAL", "Player-2-VICTIM_B")
    killingBlows = killingBlows + 1
    clock = clock + 30
    Overlord.Combat:OnPartyKillEvent("SECRET", "Player-2-VICTIM_E")
    advance(10)
    assert(blows == afterVisible + 1, "a mate's hidden blow was read as ours after our own visible blows")
    -- A reference read as 0 (achievement data not loaded yet) is no baseline: the first hidden
    -- blow only sets it, the next real rise is ours.
    local saved = killingBlows
    killingBlows = 0
    Overlord.Combat:Initialize()
    killingBlows = saved
    local before = blows
    clock = clock + 30
    Overlord.Combat:OnPartyKillEvent("SECRET", "Player-2-VICTIM_F")
    advance(10)
    assert(blows == before, "a hidden blow was ours against a reference read as 0")
    killingBlows = killingBlows + 1
    clock = clock + 30
    Overlord.Combat:OnPartyKillEvent("SECRET", "Player-2-VICTIM_G")
    advance(10)
    assert(blows == before + 1, "a hidden blow after the reference was set was not ours")
    canaccessvalue = realAccess
    Overlord.KillingBlows = realKB
end
-- 2.6.0: the honor gain line only feeds /debugkill's trace: heard during its 60 s window only.
assert(not registeredEvents.CHAT_MSG_COMBAT_HONOR_GAIN, "the honor gain line is heard outside /debugkill")
local realPrint = print
print = function() end
Overlord.Combat:SetDebugKill(true)
assert(registeredEvents.CHAT_MSG_COMBAT_HONOR_GAIN, "/debugkill does not hear the honor gain line")
Overlord.Combat:Resume()
assert(registeredEvents.CHAT_MSG_COMBAT_HONOR_GAIN, "a resume during /debugkill dropped the honor gain line")
advance(61)
assert(not registeredEvents.CHAT_MSG_COMBAT_HONOR_GAIN, "the honor gain line outlived /debugkill's window")
Overlord.Combat:Resume()
assert(not registeredEvents.CHAT_MSG_COMBAT_HONOR_GAIN, "a resume after /debugkill heard the honor gain line")
Overlord.Combat:SetDebugKill(true)
Overlord.Combat:SetDebugKill(false)
assert(not registeredEvents.CHAT_MSG_COMBAT_HONOR_GAIN, "/debugkill off kept the honor gain line")
print = realPrint

-- 2.10.1: a victim of our own side (a free-for-all, the Gurubashi pit) gives nothing, if the game's
-- counter rises for it; the kills of enemies around it all count.
do
    local own = Overlord.PlayerFaction
    local foe = own == "Horde" and "Alliance" or "Horde"
    local races = { [own] = own == "Horde" and "Orc" or "Human", [foe] = foe == "Horde" and "Orc" or "Human" }
    GetPlayerInfoByGUID = function(guid)
        local race = guid:find("MATE") and races[own] or guid:find("SKY") and "Skyborne" or guid:find("FOE") and races[foe] or nil
        if not race then return nil end
        return "Mage", "MAGE", race, race, 2, "Some One", ""
    end
    UnitTokenFromGUID = function(guid) return guid:find("SKYM") and "nameplate1" or guid:find("SKYF") and "nameplate2" or nil end
    local realFaction = UnitFactionGroup
    UnitFactionGroup = function(unit) return unit == "nameplate1" and own or unit == "nameplate2" and foe or realFaction(unit) end
    local realKB, ownBlows, honors = Overlord.KillingBlows, 0, 0
    Overlord.KillingBlows = { NoteOwnBlow = function() ownBlows = ownBlows + 1 end, ResetPairing = function() end,
        NoteOwnHonorable = function(_, n) honors = honors + n end, Waiting = function() return 0 end }
    local ffa = true
    UnitIsPVPFreeForAll = function() return ffa end
    honorableKills = 1000
    Overlord.Combat:OnPVPKillsChanged("player")
    advance(200)
    local base
    local function start() advance(30) base, ownBlows, honors = score(), 0, 0 end
    local function blow(guid) Overlord.Combat:OnPartyKillEvent("Player-1-LOCAL", "Player-2-" .. guid) end
    local function rise(n) honorableKills = honorableKills + (n or 1) Overlord.Combat:OnPVPKillsChanged("player") end
    start() blow("MATE1") rise() advance(5)
    assert(score() == base and ownBlows == 0 and honors == 0, "a kill of our own side counted")
    start() rise() advance(0.5) blow("MATE2") advance(5)
    assert(score() == base, "a kill of our own side told after the counter counted")
    start() blow("FOE1") rise() advance(5)
    assert(score() == base + 1 and ownBlows == 1 and honors == 1, "an enemy killed in the pit was lost")
    start() blow("MATE3") blow("FOE2") rise() rise() advance(5)
    assert(score() == base + 1, "one enemy and one of ours: " .. score() - base)
    -- (The game counts no kill of our side: the enemy's still does.)
    start() blow("MATE4") blow("FOE3") rise() advance(5)
    assert(score() == base + 1, "an enemy's kill paid for one of ours the game never counted")
    -- (An enemy already counted explains nothing any more.)
    start() blow("FOE4") rise() advance(2) blow("MATE5") rise() advance(5)
    assert(score() == base + 1, "an enemy killed before let one of ours count")
    start() blow("MATE6") advance(7) rise() advance(5)
    assert(score() == base + 1, "a blow too old took an honorable kill away")
    start() rise(3) advance(5)
    assert(score() == base + 3, "honorable kills nobody's blow explains were lost")
    -- Skyborne play on both sides: the character on screen tells; unknown: counted as before.
    start() blow("SKYM1") rise() advance(5)
    assert(score() == base, "a Skyborne of our side counted")
    start() blow("SKYF1") blow("SKYX1") rise(2) advance(5)
    assert(score() == base + 2, "a Skyborne enemy or unknown was lost")
    -- Outside a free-for-all: at once, as before.
    ffa = false
    start() blow("FOE5") rise()
    assert(score() == base + 1, "an ordinary honorable kill waits")
    -- A mate's blow in the group counts for the filter too, and an instance forgets everything.
    ffa = true
    start() Overlord.Combat:OnPartyKillEvent("Player-9-MATEKILLER", "Player-2-MATE7") rise() advance(5)
    assert(score() == base, "a raid mate's kill of our own side counted for us")
    start() rise(2)
    assert(Overlord.Combat:HeldHonor() == 2 and score() == base, "held")
    Overlord.Combat:Suspend()
    assert(Overlord.Combat:HeldHonor() == 0, "an instance keeps honorable kills held")
    advance(5) Overlord.Combat:Resume() advance(130)
    ffa = false
    Overlord.KillingBlows, UnitFactionGroup = realKB, realFaction
    GetPlayerInfoByGUID, UnitTokenFromGUID, UnitIsPVPFreeForAll = nil, nil, nil
end

-- 2.10.1, its audit: a pet's blow, a hidden victim, two rises in one hold, nothing outside a
-- free-for-all, a counter that ignores our own side, a /reload during the hold.
do
    local own = Overlord.PlayerFaction
    local mate, foe = own == "Horde" and "Orc" or "Human", own == "Horde" and "Human" or "Orc"
    GetPlayerInfoByGUID = function(guid)
        local race = guid:find("MATE") and mate or guid:find("FOE") and foe or nil
        if race then return "x", "MAGE", "local", race, 2, "Some One", "" end
    end
    local realKB, honorAt, credited, blowsSeen = Overlord.KillingBlows, nil, 0, 0
    Overlord.KillingBlows = { NoteOwnBlow = function() blowsSeen = blowsSeen + 1 end, ResetPairing = function() end, Waiting = function() return 0 end,
        NoteOwnHonorable = function(_, _, at) honorAt = at end, CreditOwn = function(_, n) credited = credited + n end }
    local ffa = true
    UnitIsPVPFreeForAll = function() return ffa end
    honorableKills = honorableKills + 100
    Overlord.Combat:OnPVPKillsChanged("player")
    advance(200)
    local base
    local function start() advance(30) base = score() end
    local function blow(guid, from) Overlord.Combat:OnPartyKillEvent(from or "Player-1-LOCAL", guid) end
    local function rise(n) honorableKills = honorableKills + (n or 1) Overlord.Combat:OnPVPKillsChanged("player") end
    start() blow("Player-2-MATE1", "Pet-0-1") rise() advance(5)
    assert(score() == base, "a pet's kill of our own side counted")
    start() blow("Player-2-MATE2") blow("Player-2-FOE1", "Pet-0-1") rise() advance(5)
    assert(score() == base + 1, "an enemy killed by a pet paid for one of ours")
    local realAccess = canaccessvalue
    canaccessvalue = function(v) return v ~= "SECRET" end
    start() blow("Player-2-MATE3") blow("SECRET", "Player-9-FAR") rise() advance(5)
    assert(score() == base + 1, "a hidden victim paid for one of ours")
    canaccessvalue = realAccess
    start() local at = GetTime() rise() advance(1) rise() advance(5)
    assert(score() == base + 2, "a second rise in the same hold was lost")
    assert(honorAt == at, "a held honorable kill lost its time")
    start() blow("Player-2-MATE4") advance(4) rise() advance(5)
    assert(score() == base + 1, "a counter that ignores our own side cost a later kill")
    start() blow("Player-2-MATE8") rise() advance(1.6) rise() advance(5)
    assert(score() == base + 1, "one blow took two honorable kills away")
    -- Outside a free-for-all: a mate under mind control, a raid mate in the pit. Nothing taken away.
    ffa, blowsSeen = false, 0
    start() blow("Player-2-MATE5") blow("Player-2-MATE6", "Player-9-FAR") rise()
    assert(score() == base + 1, "a kill outside a free-for-all was taken away")
    advance(5)
    assert(blowsSeen == 1, "a killing blow outside a free-for-all was dropped")
    -- A /reload during the hold: what will count is counted after it, our own side is not.
    ffa = true
    GetPVPLifetimeStats = function() return honorableKills end
    honorableKills = honorableKills + 5000
    Overlord.Combat:Initialize()
    advance(200)
    start() blow("Player-2-MATE7") rise(3)
    assert(Overlord.Combat:HeldHonor() == 2, "held: " .. Overlord.Combat:HeldHonor())
    Overlord.Combat:SaveReloadBaseline()
    local saved = OverlordDB.reloadKills
    assert(saved and saved.held == 2 and saved.total == honorableKills, "a hold is not saved")
    Overlord.Combat:NoteReloadBaseline()
    assert(Overlord.Combat._reloadBaseline.total == honorableKills - 2, "the kills held are lost by a /reload")
    Overlord.Combat._reloadBaseline, OverlordDB.reloadKills = nil, nil
    advance(5)
    start() rise(2)
    Overlord.Combat:Suspend()
    advance(5)
    assert(score() == base, "kills held came back in an instance")
    Overlord.Combat:Resume() advance(130)
    ffa = false
    Overlord.KillingBlows = realKB
    GetPlayerInfoByGUID, UnitIsPVPFreeForAll, GetPVPLifetimeStats = nil, nil, nil
end
-- 3.0.2: a kill made in the Gurubashi Arena counts nowhere, an enemy's neither: in the pit, in the
-- stands, alone or for a mate. The first kill made elsewhere counts again, and only that one.
do
    local realKB, blowsSeen, honors = Overlord.KillingBlows, 0, 0
    Overlord.KillingBlows = { NoteOwnBlow = function() blowsSeen = blowsSeen + 1 end, ResetPairing = function() end, Waiting = function() return 0 end,
        NoteOwnHonorable = function(_, n) honors = honors + n end }
    local realArena, realMap, realSub, realChar = Overlord.Arena, C_Map, GetSubZoneText, OverlordCharDB
    local onMap, ffa, sub = true, true, ""
    Overlord.Arena = { OnArenaMap = function() return onMap end }
    C_Map = setmetatable({ GetAreaInfo = function(id) return id == 1741 and "Gurubashi Arena" or id == 2177 and "Battle Ring" or "Somewhere" end }, { __index = realMap })
    GetSubZoneText = function() return sub end
    UnitIsPVPFreeForAll = function() return ffa end
    OverlordCharDB = {}
    honorableKills = honorableKills + 100
    advance(200) Overlord.Combat:Resume() advance(130)
    Overlord.Combat:OnPVPKillsChanged("player")
    advance(200)
    local base = score()
    OverlordCharDB, blowsSeen, honors = {}, 0, 0
    local function kill(n, from)
        Overlord.Combat:OnPartyKillEvent(from or "Player-1-LOCAL", "Player-2-ARENAFOE" .. n)
        honorableKills = honorableKills + 1
        Overlord.Combat:OnPVPKillsChanged("player")
        advance(10)
    end
    kill(1)                                        -- in the pit
    ffa, sub = false, "Battle Ring" kill(2)
    sub = "Gurubashi Arena" kill(3)                -- in the stands
    onMap = false kill(4, "Player-9-MATE")         -- (the map not read)
    assert(score() == base and blowsSeen == 0 and honors == 0, "a kill of the Gurubashi Arena counted")
    assert(OverlordCharDB.arenaHK == 4, "the all-time ranking is not told of them")
    assert(Overlord.Combat:HeldHonor() == 0)
    sub = "Battle Ring" kill(5)                    -- a place of that name elsewhere
    assert(score() == base + 1 and blowsSeen == 1 and honors == 1, "a kill made elsewhere is lost")
    onMap, sub = true, "Booty Bay" kill(6)
    sub = "" kill(7)
    assert(score() == base + 3 and blowsSeen == 3 and OverlordCharDB.arenaHK == 4, "Stranglethorn outside the arena does not count")
    -- A /reload in the arena: what was made there stays out.
    sub = "Gurubashi Arena" kill(8)
    sub = "Booty Bay"
    Overlord.Combat:OnPVPKillsChanged("player") advance(10)
    assert(score() == base + 3 and OverlordCharDB.arenaHK == 5, "a kill of the arena came back outside")
    -- And what is made during the /reload itself: neither its honorable kills nor its blows.
    GetPVPLifetimeStats = function() return honorableKills end
    local credited = 0
    Overlord.KillingBlows.CreditOwn = function(_, n) credited = credited + n end
    for _, there in ipairs({ true, false }) do
        sub = there and "Gurubashi Arena" or "Booty Bay"
        advance(30)
        base, credited = score(), 0
        Overlord.Combat._reloadBaseline = { name = Overlord.Sync:GetPlayerFullName(), total = honorableKills, blows = 0, waiting = 2 }
        honorableKills = honorableKills + 3
        Overlord.Combat:Initialize()
        advance(20)
        assert(score() == base + (there and 0 or 3), "the honorable kills of a /reload, in the arena " .. tostring(there) .. ": " .. score() - base)
        assert(credited == (there and 0 or 2), "the killing blows of a /reload, in the arena " .. tostring(there) .. ": " .. credited)
    end
    GetPVPLifetimeStats = nil
    Overlord.Arena, C_Map, GetSubZoneText, OverlordCharDB = realArena, realMap, realSub, realChar
    UnitIsPVPFreeForAll, Overlord.KillingBlows = nil, realKB
end
print("Forever HK: exact Blizzard deltas, all roles, no KB/death/x2 additions, batching, counters, instances, optional chat line and killing blow inputs OK")
