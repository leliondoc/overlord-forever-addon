-- Tripwire (audit 2026-10-15, Hillsbrad on 10 points): a whole map answer is cut into
-- pages of Sync.ZA_SNAPSHOT_BODY_BYTES and a map of more than Sync.ZA_SNAPSHOT_MAX_PAGES
-- pages is not built at all: no client could answer a map any more, without an error.
-- The worst case (every point owned, ten-digit dates) must keep a margin, so that the
-- commit that adds fronts or points fails here, not in the field. Raising the page cap
-- is a wire change (older receivers refuse more pages).
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
Overlord.PlayerFaction = "Alliance"
assert(loadfile("Fronts.lua"))()
assert(loadfile("Zones.lua"))()
assert(loadfile("ZoneCaptureLease.lua"))()
local sync = Overlord.Sync
OverlordDB.zones, OverlordDB.frontVictories, OverlordDB.frontTruceResetEpoch = {}, {}, {}
Overlord.Fronts:Activate("hillsbrad")
Overlord.Zones:ApplyFactionConfig(Overlord.PlayerFaction)
Overlord:RestoreZoneState()

local zones, count = {}, 0
for _, frontId in ipairs(Overlord.Fronts.Order) do
    for _, zone in ipairs(Overlord.Fronts.Registry[frontId].zones) do
        zones[#zones + 1] = zone
        count = count + 1
        -- Worst case: owned, a ten-digit date (a capture row writes it twice).
        zone.owner, zone.status = (count % 2 == 0) and "Horde" or "Alliance", "captured"
        zone.capturedTime, zone.updatedAt = 1999999999, 1999999999
        zone._loginSyncUnconfirmed = nil
    end
end
assert(count == 87, "87 points on the 9 fronts (Riverglades), found " .. count)
local pages, built = sync:BuildZoneAllSnapshotPages(zones, "G")
assert(type(pages) == "table" and #pages > 0, "no map built for the worst case")
local cap = sync.ZA_SNAPSHOT_MAX_PAGES
local margin = 4
assert(#pages <= cap - margin, ("the worst-case map takes %d pages of %d: less than %d left before no map is built at all")
    :format(#pages, cap, margin))
-- 2.12.0: with the longest guild and name on every point, dated one after the other, the map is
-- still built, within the pages kept for names, and it is whole: the oldest captures lose theirs.
assert(loadfile("Outpost.lua"))()
OverlordDB.pointHolders = {}
for i, zone in ipairs(zones) do
    zone.capturedTime, zone.updatedAt = 1999990000 + i, 1999990000 + i
    Overlord.Zones:SetPointHolder(zone.id, zone.owner, zone.capturedTime, string.rep("G", 24),
        "Abcdefghijklmnopqrstuvwx Abcdefghijklmnopqrstuvwx", true)
end
assert(Overlord.Zones:GetPointHolder(zones[1]) and Overlord.Zones:GetPointHolder(zones[count]), "fixture: no holders")
local named = sync:BuildZoneAllSnapshotPages(zones, "G")
assert(#named > 0 and #named <= sync.ZA_NAMED_MAX_PAGES and sync.ZA_NAMED_MAX_PAGES <= cap - margin,
    "with names everywhere the map takes " .. #named .. " pages: none is served, or it is too long")
local wireAll, entries = {}, 0
for _, page in ipairs(named) do
    assert(#page <= 250, "a page of " .. #page .. " bytes")
    wireAll[#wireAll + 1] = page:match("|(.*)$")
end
wireAll = "," .. table.concat(wireAll, ",") .. ","
for _, zone in ipairs(zones) do
    if wireAll:find("," .. zone.id .. ":[AH]:[^,]*" .. zone.capturedTime) then entries = entries + 1 end
end
assert(entries == count, entries .. " points of " .. count .. " in the map with names")
assert(wireAll:find("," .. zones[count].id .. ":[AH]::" .. zones[count].capturedTime .. ":GGG"), "the newest capture lost its name")
assert(not wireAll:find("," .. zones[1].id .. ":[AH]::"), "the oldest capture kept its name before a newer one")
print(("ZA headroom: worst-case whole map of %d points = %d pages of %d"):format(count, #pages, cap))
