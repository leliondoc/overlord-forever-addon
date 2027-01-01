-- Shared setup of forever_campaign_turn / wire / repair: the real Fronts, Campaign, Zones, Core,
-- ZoneControl, CityBosses, Leaderboard and Sync code with the campaign on, on a clock the test moves.
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
local L = Overlord.L
L.CAMPAIGN_FRONT_MOVED = "MOVED %s|%s|%s"
L.CAMPAIGN_CITY_SIEGE = "SIEGE %s|%d|%s"
L.CAMPAIGN_CITY_OVER = "OVER %s|%s"
L.CAMPAIGN_LINE_FIXED = "FIXED %s"
L.CAMPAIGN_ASSAULT_AT = "ASSAULT_AT %s"
L.DAY_FRONT_CLOSED = "CLOSED %s"
setmetatable(L, { __index = function(_, key) return tostring(key) end })
FACTION_ALLIANCE, FACTION_HORDE = "Alliance", "Horde"
Overlord.PlayerFaction = "Alliance"
for _, name in ipairs({ "UnitIsDead", "UnitIsDeadOrGhost", "UnitIsGhost" }) do _G[name] = function() return false end end
date = date or os.date

local T = {}
T.WEEK, T.HOUR = 604800, 3600
-- Europe, week 365 (the release week): the Ironforge road, both continents on their middle front.
T.START = 1578384000 + 365 * 604800 + 20 * 3600
T.start, T.guessed, T.wall, T.clock = T.START, false, T.START + 30, 1000
Overlord.GetCurrentCampaignStartTs = function() return T.start end
Overlord.GetLastResetTimestamp = function() return T.start end
Overlord.IsCampaignWeekGuessed = function() return T.guessed end
Overlord.ServerNow = function() return T.wall end
function GetTime() return T.clock end
function time() return T.wall end
function GetServerTime() return T.wall end

T.timers = {}
C_Timer = {
    After = function(delay, run) T.timers[#T.timers + 1] = { at = T.clock + delay, run = run } end,
    NewTimer = function() return { Cancel = function() end } end,
    NewTicker = function() return { Cancel = function() end } end,
}
function T.go(seconds)
    T.wall, T.clock = T.wall + seconds, T.clock + seconds
    local list = T.timers
    T.timers = {}
    table.sort(list, function(a, b) return a.at < b.at end)
    for _, timer in ipairs(list) do
        if timer.at <= T.clock then timer.run() else T.timers[#T.timers + 1] = timer end
    end
end
function T.at(ts) assert(ts >= T.wall, "the test clock only goes forward"); T.go(ts - T.wall) end

for _, file in ipairs({ "Fronts.lua", "Campaign.lua", "Zones.lua", "ZoneCaptureLease.lua", "Outpost.lua",
    "SideBoards.lua", "CityBosses.lua", "ZoneControl.lua" }) do
    assert(loadfile(file))()
end
local fronts, C, zones, sync = Overlord.Fronts, Overlord.Campaign, Overlord.Zones, Overlord.Sync
fronts.CAMPAIGN = true -- (front_day_prelude turns it off for the older tests)
T.fronts, T.C, T.zones, T.sync, T.lb = fronts, C, zones, sync, Overlord.Leaderboard
OverlordDB.zones, OverlordDB.frontVictories, OverlordDB.frontTruceResetEpoch = {}, {}, {}
OverlordDB.lastResetTimestamp, OverlordDB.pointHolders, OverlordDB.pointTakes = T.START, {}, nil
OverlordDB.campaignLine, OverlordDB.lastCampaignStats = nil, nil
T.lb.GetCurrentCampaignStart = function() return T.start end
T.lb.EnsureWritableCampaignBucket = function() return true end
fronts:Activate("arathi")
zones:ApplyFactionConfig(Overlord.PlayerFaction)
Overlord:RestoreZoneState()

T.told, T.red, T.screens, T.saves = {}, {}, {}, 0
Overlord.PrintNotification = function(_, text) T.told[#T.told + 1] = text end
Overlord.PrintRaidWarning = function(_, text) T.red[#T.red + 1] = text end
Overlord.UI = setmetatable({
    ShowVictoryScreen = function(_, faction, frontId) T.screens[#T.screens + 1] = faction .. ":" .. frontId end,
    IsVisible = function() return false end,
}, { __index = function() return function() end end })
Overlord.SaveState = function() T.saves = T.saves + 1 end
Overlord.CheckWeeklyReset = function() end
for _, front in pairs(fronts.Registry) do
    for _, zone in ipairs(front.zones) do zone.name, zone._loginSyncUnconfirmed = zone.name or zone.id, nil end
end
if Overlord.MarkCaptureSyncReceived then Overlord:MarkCaptureSyncReceived(true) end
Overlord.WaitingForSync = nil

-- Every point of every front, in the order of the registry.
function T.allZones()
    local list = {}
    for _, id in ipairs(fronts.Order) do for _, zone in ipairs(fronts:GetFront(id).zones) do list[#list + 1] = zone end end
    return list
end
-- The n-th point of a front that is no capital.
function T.point(frontId, n)
    local front, seen = fronts:GetFront(frontId), 0
    for _, zone in ipairs(front.zones) do
        if zone.id ~= front.allianceCapitalId and zone.id ~= front.hordeCapitalId then
            seen = seen + 1
            if seen == (n or 1) then return zone end
        end
    end
end
function T.capital(frontId, faction) return (select(1, fronts:GetZone(fronts:GetCapitalId(faction, frontId)))) end
function T.take(zone, owner, ts)
    zone.owner, zone.previousOwner, zone.status, zone.capturedTime, zone.updatedAt = owner, nil, "captured", ts, ts
end
-- Nothing won yet, every point as the week starts.
function T.blank()
    OverlordDB.campaignLine, OverlordDB.lastCampaignStats, OverlordDB.pointHolders, OverlordDB.pointTakes = nil, nil, {}, nil
    for _, id in ipairs(fronts.Order) do
        local front = fronts:GetFront(id)
        for _, zone in ipairs(front.zones) do
            local home = zone.id == front.allianceCapitalId and "Alliance" or zone.id == front.hordeCapitalId and "Horde" or nil
            zone.owner, zone.previousOwner = home, nil
            zone.status = home and (home == Overlord.PlayerFaction and "captured" or "locked") or "locked"
            zone.capturedTime = home and T.start or nil
            zone.updatedAt = home and T.start or 0
            zone.isHolding, zone.holdAuthorityLocal, zone._restoredInProgress = false, nil, nil
            zone._remoteCaptureLease, zone._captureFinalUnattested, zone._loginSyncUnconfirmed = nil, nil, nil
        end
    end
end
-- The step the winner of the open front of a continent would make at ts, on top of `from`.
function T.step(c, from, faction, ts, contested)
    local state = C:StateOf(c, from, ts)
    assert(state and state.front, "no open front at that time")
    return assert(C:StepFrom(c, from, state.front, faction, ts, contested), "no step can be made on " .. state.front)
end
return T
