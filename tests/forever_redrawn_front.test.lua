-- 2.9.0: a front redrawn on the same point ids (Arathi: the Alliance capital moved from
-- Stromgarde to Refuge Pointe). Its week starts again once at the first login on the new
-- map: a Refuge the Horde held as a plain point must not come back as a capital taken.
-- Its live mark and the map layout say the redraw. Real Core, Fronts, Zones and Sync code.
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
setmetatable(Overlord.L, { __index = function(_, key) return tostring(key) end })
Overlord.PlayerFaction = "Alliance"
assert(loadfile("Fronts.lua"))()
assert(loadfile("Zones.lua"))()
local front = Overlord.Fronts:GetFront("arathi")
-- (2.12.0: every front also says the rules of the day, ten per change: Fronts DAY_TOKEN.)
local REV = front.layoutRev
assert(front.allianceCapitalId == "refuge" and front.hordeCapitalId == "hammerfell" and front.layoutRev % 10 == 2)
local function zoneOf(id) return (select(1, Overlord.Fronts:GetZone(id))) end
assert(zoneOf("refuge").isCapital and not zoneOf("stromgarde").isCapital, "capital flags")
assert(#front.prereqs.Alliance.refuge == 0 and #front.prereqs.Horde.refuge == 2, "both routes end at Refuge")

local start = Overlord:GetCurrentCampaignStartTs()
local at = start + 3600
local function row(owner, layout) return { layout = layout, owner = owner, status = "captured", capturedTime = at, updatedAt = at } end
-- (Elwynn was saved under the rules of today: its week stays.)
local elwynnRev = Overlord.Fronts:GetFront("elwynn").layoutRev
OverlordDB.frontLayouts = { elwynn = elwynnRev }
OverlordDB.zones = { refuge = row("Horde"), stromgarde = row("Horde"), tanaris_watchers = row("Horde"),
    elwynn_goldshire = row("Horde", elwynnRev) }
OverlordDB.frontVictories = { arathi = { timestamp = at, faction = "Horde" }, elwynn = { timestamp = at, faction = "Horde" } }
OverlordDB.frontTruceResetEpoch = { arathi = at }
OverlordDB.lastVictoryTimestamp, OverlordDB.lastVictoryFaction, OverlordDB.lastVictoryFrontId = at, "Horde", "arathi"
Overlord.Fronts:Activate("arathi")
Overlord.Zones:ApplyFactionConfig("Alliance")
Overlord:RestoreZoneState()
assert(zoneOf("refuge").owner == "Alliance", "the former map's Refuge came back as a capital taken")
assert(zoneOf("stromgarde").owner ~= "Horde", "a point of the former map came back")
assert(zoneOf("hammerfell").owner == "Horde", "the Horde lost its capital")
assert(zoneOf("elwynn_goldshire").owner == "Horde", "another front lost its week")
assert(OverlordDB.zones.tanaris_watchers == nil, "a point no front has any more is kept in the saves")
assert(OverlordDB.frontVictories.arathi == nil and OverlordDB.frontVictories.elwynn, "victories")
assert(OverlordDB.lastVictoryFrontId == nil, "the last victory of the former map is kept")

-- A victory of the former map stays in the journal: its bonus, and its six hours, the same on every
-- client whenever each one updated (a date of our own made them disagree on the next victory).
do
    local real, journal = Overlord.GetLatestDominationVictoryForFront, GetServerTime() - 60
    Overlord.GetLatestDominationVictoryForFront = function() return journal, "Horde" end
    assert(not Overlord.Zones:IsFrontVictoryAllowed("arathi", GetServerTime() + 600), "the spacing depends on when this client updated")
    assert(Overlord.Zones:IsFrontVictoryAllowed("arathi", GetServerTime() + 6 * 3600), "a victory is held back past six hours")
    assert(OverlordDB.frontLayoutAt == nil, "a date of this client alone is saved")
    assert(not Overlord.Zones:IsFrontVictoryAllowed("elwynn", GetServerTime() + 600), "the six hours of another front are gone")
    Overlord.GetLatestDominationVictoryForFront = real
end

-- Once only: what is captured on the new map survives the next login, whatever wrote the row.
local taken = zoneOf("refuge")
taken.owner, taken.status, taken.capturedTime, taken.updatedAt = "Horde", "captured", at + 60, at + 60
Overlord.Ressources = nil
Overlord:SaveState()
assert(OverlordDB.zones.refuge.layout == REV and OverlordDB.zones.elwynn_goldshire.layout == elwynnRev, "a saved point does not say its layout")
OverlordDB.frontVictories.arathi = { timestamp = at + 60, faction = "Horde" }
Overlord:RestoreZoneState()
assert(zoneOf("refuge").owner == "Horde" and OverlordDB.frontVictories.arathi, "the new map's week was dropped at the second login")

-- An older version opened in between (it rewrites every row without the field): its Arathi goes too.
OverlordDB.zones.refuge = row("Horde")
taken.owner, taken.status, taken.capturedTime, taken.updatedAt = "Alliance", "captured", nil, 0 -- (a new login)
Overlord:RestoreZoneState()
assert(OverlordDB.zones.refuge == nil)
assert(zoneOf("refuge").owner == "Alliance" and OverlordDB.frontVictories.arathi == nil,
    "a session on the former map came back as a capital taken")
assert(zoneOf("elwynn_goldshire").owner == "Horde", "another front lost its week to that session")

-- The mark and the layout move with layoutRev, and with nothing else of the front.
local sync = Overlord.Sync
sync._frontMarks = {}
local new = sync:GetFrontMark("refuge")
front.layoutRev, sync._frontMarks = nil, {}
assert(sync:GetFrontMark("refuge") == "jdmc" and new ~= "jdmc", "2.8.6 would share its Arathi captures with the new map")
assert(loadfile("SyncRelay.lua"))()
local relay = Overlord.Relay
local without = relay.LocalMapLayout()
front.layoutRev, relay.mapLayout = REV, nil
assert(relay.LocalMapLayout() ~= without, "the map layout does not see the redraw")
print("Forever redrawn front: former week dropped once, other fronts kept, mark and layout moved OK")
