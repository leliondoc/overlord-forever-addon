-- Tripwire (audit 2026-10-15, Hillsbrad on 10 points): a whole map answer is cut into
-- pages of Sync.ZA_SNAPSHOT_BODY_BYTES and a map of more than Sync.ZA_SNAPSHOT_MAX_PAGES
-- pages is not built at all: no client could answer a map any more, without an error.
-- The worst case (every point owned, ten-digit dates) must keep a margin, so that the
-- commit that adds fronts or points fails here, not in the field. Raising the page cap
-- is a wire change (older receivers refuse more pages). The worst case is the worst pair
-- of open fronts (one per continent, 3.0.0): every point owned everywhere, the closed ones
-- go as their base.
assert(loadfile("tests/forever_world_kills.test.lua"))()
Overlord.L.ZONE_NAMES = {}
Overlord.PlayerFaction = "Alliance"
assert(loadfile("Fronts.lua"))()
-- 3.0.0: one front open on each continent; the points of a closed front travel as their base.
Overlord.Fronts.CAMPAIGN = true
assert(loadfile("Zones.lua"))()
assert(loadfile("ZoneCaptureLease.lua"))()
local sync = Overlord.Sync
OverlordDB.zones, OverlordDB.frontVictories, OverlordDB.frontTruceResetEpoch = {}, {}, {}
Overlord.Fronts:Activate("hillsbrad")
Overlord.Zones:ApplyFactionConfig(Overlord.PlayerFaction)
Overlord:RestoreZoneState()

local zones, frontOf, count = {}, {}, 0
for _, frontId in ipairs(Overlord.Fronts.Order) do
    for _, zone in ipairs(Overlord.Fronts.Registry[frontId].zones) do
        zones[#zones + 1] = zone
        frontOf[zone.id] = frontId
        count = count + 1
    end
end
assert(count == 137, "137 points on the 14 fronts, found " .. count)
local open = {}
Overlord.Fronts.IsEntryOpen = function(_, zoneId) return open[frontOf[zoneId]] == true end
assert(loadfile("Outpost.lua"))()

local kalimdor = { durotar = true, tanaris = true, ashenvale = true, darkshore = true, stonetalon = true, barrens = true }
local cap, margin = sync.ZA_SNAPSHOT_MAX_PAGES, 4
assert(sync.ZA_NAMED_MAX_PAGES <= cap - margin, "the pages kept for names leave no margin")
local worstPlain, worstNamed, pairsRun = 0, 0, 0
for _, east in ipairs(Overlord.Fronts.Order) do
    for west in pairs(kalimdor) do
        if not kalimdor[east] then
            open, pairsRun = { [east] = true, [west] = true }, pairsRun + 1
            -- Worst case: owned, a ten-digit date (a capture row writes it twice), no name yet.
            OverlordDB.pointHolders = {}
            local owned = 0
            for i, zone in ipairs(zones) do
                zone.owner, zone.status = (i % 2 == 0) and "Horde" or "Alliance", "captured"
                zone.capturedTime, zone.updatedAt = 1999999999, 1999999999
                zone._loginSyncUnconfirmed = nil
                if open[frontOf[zone.id]] then owned = owned + 1 end
            end
            local pages = sync:BuildZoneAllSnapshotPages(zones, "G")
            assert(type(pages) == "table" and #pages > 0, "no map built for the worst case")
            -- 3.0.0: a front as it began the week is one entry; its receiver writes back every point of it,
            -- the very entry each would have sent.
            local short = {}
            for _, page in ipairs(pages) do short[#short + 1] = page:match("|(.*)$") end
            short = table.concat(short, ","):gsub("^=%w+%.%w+,", "")
            local said, all, folded = {}, 0, select(2, short:gsub("~", ""))
            for entry in sync:UnfoldMap(short):gmatch("[^,]+") do said[entry:match("^[^:]+")], all = entry, all + 1 end
            assert(folded == 12 and all == #zones, folded .. " fronts folded, " .. all .. " points written back")
            for _, zone in ipairs(zones) do
                assert(said[zone.id] == sync:BuildZoneAllSnapshotPart(zone, false), "another entry for " .. zone.id)
            end
            assert(#pages <= cap - margin, ("the worst-case map takes %d pages of %d: less than %d left before no map is built at all")
                :format(#pages, cap, margin))
            worstPlain = math.max(worstPlain, #pages)
            -- 2.12.0: with the longest guild and name on every point, dated one after the other, the
            -- map is still built, within the pages kept for names, and it is whole: the oldest captures
            -- of the open fronts lose theirs first.
            local first, last
            for i, zone in ipairs(zones) do
                zone.capturedTime, zone.updatedAt = 1999990000 + i, 1999990000 + i
                Overlord.Zones:SetPointHolder(zone.id, zone.owner, zone.capturedTime, string.rep("G", 24),
                    "Abcdefghijklmnopqrstuvwx Abcdefghijklmnopqrstuvwx", true)
                if open[frontOf[zone.id]] then first, last = first or zone, zone end
            end
            local named = sync:BuildZoneAllSnapshotPages(zones, "G")
            assert(#named > 0 and #named <= sync.ZA_NAMED_MAX_PAGES,
                "with names everywhere the map takes " .. #named .. " pages: none is served, or it is too long")
            worstNamed = math.max(worstNamed, #named)
            local wireAll, entries = {}, 0
            for _, page in ipairs(named) do
                assert(#page <= 250, "a page of " .. #page .. " bytes")
                wireAll[#wireAll + 1] = page:match("|(.*)$")
            end
            wireAll = "," .. table.concat(wireAll, ",") .. ","
            for _, zone in ipairs(zones) do
                if open[frontOf[zone.id]] and wireAll:find("," .. zone.id .. ":[AH]:[^,]*" .. zone.capturedTime) then
                    entries = entries + 1
                end
            end
            assert(entries == owned, entries .. " points of " .. owned .. " in the map with names")
            assert(Overlord.Zones:GetPointHolder(first) and Overlord.Zones:GetPointHolder(last), "fixture: no holders")
            assert(wireAll:find("," .. last.id .. ":[AH]::" .. last.capturedTime .. ":GGG"), "the newest capture lost its name")
        end
    end
end
assert(pairsRun == 48, "pairs of open fronts run: " .. pairsRun)
-- The reset and a message of the same second: the week is read again, not the one remembered (a total of
-- the past week entered the new one).
do
    local A, B = 2000000000, 2000000000 + 604800
    local week, clock, realTime = A, 5000, GetTime
    GetTime = function() return clock end
    Overlord.GetCurrentCampaignStartTs = function() return week end
    local function folded()
        local _, count = table.concat(sync:BuildZoneAllSnapshotPages(zones, "G"), ","):gsub("~", "")
        return count
    end
    for _, zone in ipairs(zones) do
        local fixed = Overlord.Zones:GetBaseZoneFixedOwner(zone.id)
        zone.owner, zone.capturedTime, zone.updatedAt = fixed, fixed and B or nil, fixed and B or 0
        zone.status = fixed and "captured" or "locked"
    end
    folded()
    week = B
    sync:ResetVictoryFlag()
    assert(folded() == 14, "after the reset the past week is still the one remembered")
    GetTime = realTime
end
print(("ZA headroom: worst pair of open fronts = %d pages plain, %d named, of %d"):format(worstPlain, worstNamed, cap))
