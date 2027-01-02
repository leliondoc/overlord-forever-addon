-- The moving front: what a closed front keeps. Who took a point of the open front (its guild in the
-- map and its end, 2.12.0), the layer code where people still fight (2.12.0) and the outposts, which
-- never close with their front (2.12.1). Real code (tests/campaign_prelude.lua).
local T = assert(loadfile("tests/campaign_prelude.lua"))()
local fronts, C, zones, sync = T.fronts, T.C, T.zones, T.sync
local START = T.START
T.blank()
T.go(3700)
assert(fronts:GetOpenFrontId("EK") == "arathi" and fronts:IsFrontClosed("elwynn"), "fixture: Arathi open, Elwynn closed")
local allPoints = T.allZones()

-- 1. Who took it: the guild of the capture, its place in the maps and its end.
Overlord.Leaderboard.AddPlayerCapture = function() end
sync.CanCreditDirectCapture = function() return true end
do
    local open = T.point("arathi")
    sync:OnReceiveCapture(sync:WithFrontMark(open.id, table.concat({ open.id, "Open Taker|WARRIOR", "Horde",
        T.wall - 60, "w1", "Player-1-0000ABCD", 120, "Open Guild" }, ":")), "Open Taker")
    assert(open.owner == "Horde", "fixture: the capture was refused")
end
do
    local wall = T.wall
    local open = T.point("arathi")
    local guild, name = zones:GetPointHolder(open)
    assert(guild == "Open Guild" and name == "Open Taker", "the capturer's guild is not kept")
    local pages = sync:BuildZoneAllSnapshotPages(allPoints, "G")
    local wire = table.concat(pages, "\n")
    assert(wire:find(open.id .. ":H::" .. (wall - 60) .. ":Open Guild:Open Taker", 1, true), "the map does not say who took it: " .. wire)
    for _, page in ipairs(pages) do assert(#page <= 250, "a map page is " .. #page .. " bytes") end
    -- A newcomer hears it from the map alone.
    local saved = OverlordDB.pointHolders
    OverlordDB.pointHolders = {}
    for _, zone in ipairs(fronts:GetFront("arathi").zones) do
        if zone.id == open.id then zone.owner, zone.status, zone.capturedTime, zone.updatedAt = nil, "locked", nil, 0 end
    end
    for _, page in ipairs(pages) do sync:OnReceiveZoneAll(page, "Map Giver") end
    assert(open.owner == "Horde" and open.capturedTime == wall - 60, "the map was not taken")
    guild, name = zones:GetPointHolder(open)
    assert(guild == "Open Guild" and name == "Open Taker", "the map lost who took the point")
    -- The point changes hands without a name: the former one says nothing any more.
    open.owner, open.capturedTime = "Alliance", wall
    assert(zones:GetPointHolder(open) == nil, "the former holder stayed on the point")
    open.owner, open.capturedTime = "Horde", wall - 60
    -- A forged guild is no text of ours.
    zones:SetPointHolder(open.id, "Horde", wall, "|cffff0000Bad|r", "Bad:Name", true)
    local row = OverlordDB.pointHolders[open.id]
    assert(not tostring(row.guild):find("|", 1, true) and not tostring(row.name):find(":", 1, true), "a forged holder was stored")
    -- Two captures under one date (a victory restamps the front): the name of one never goes with
    -- the guild of the other; what is only missing is filled in.
    OverlordDB.pointHolders = {}
    zones:SetPointHolder(open.id, "Horde", wall, nil, "First Taker")
    zones:SetPointHolder(open.id, "Horde", wall, "Guild Of Second", "Second Taker")
    row = OverlordDB.pointHolders[open.id]
    assert(row.name == "First Taker" and row.guild == nil, "one player's name under another one's guild: " .. tostring(row.guild))
    zones:SetPointHolder(open.id, "Horde", wall, "Guild Of First", "First Taker")
    assert(row.guild == "Guild Of First", "the missing guild is not filled in")
    OverlordDB.pointHolders = saved
end


-- 2. A closed front keeps its layer code: people still fight there, and call for help.
do
    Overlord.InActiveFront, Overlord.ClosedFrontHere, Overlord.InstanceSuspended = false, "elwynn", false
    assert(Overlord:IsShardHelperActive(), "no layer code on a closed front")
    Overlord.Shard:SyncLocalContext()
    assert(Overlord.Shard.localContextKey == "front:elwynn", "the closed front has no context: " .. tostring(Overlord.Shard.localContextKey))
    local from = Overlord.Shard.localContextStartedAt
    T.go(5)
    Overlord.Shard:SyncLocalContext()
    assert(Overlord.Shard.localContextStartedAt == from, "its context starts again at every look")
    Overlord.ClosedFrontHere = nil
end

-- 2b. The front opens under us: the mark holds until InActiveFront follows, three seconds at most.
do
    local shard, realReason, realSay = Overlord.Shard, Overlord.GetFrontDetectionBlockReason, sync.BroadcastShard
    local active, said, reason = fronts.activeFrontId, {}, "closed"
    Overlord.GetFrontDetectionBlockReason = function() return reason, fronts:GetFront("elwynn") end
    sync.BroadcastShard = function(_, id) said[#said + 1] = id end
    Overlord.InActiveFront, Overlord.InstanceSuspended, fronts.activeFrontId = false, false, "elwynn"
    assert(not Overlord:IsPlayerInActiveFront() and Overlord.ClosedFrontHere == "elwynn", "fixture: a closed front")
    shard:SyncLocalContext()
    shard:SetMark(500037)
    reason = nil
    assert(Overlord:IsPlayerInActiveFront() and Overlord.ClosedFrontHere == nil, "fixture: the front opens")
    T.go(1)
    shard:Update()
    assert(shard:GetCurrentShardID() == 500037 and shard.localContextKey == "front:elwynn", "the front opened and our code was lost")
    for _, id in ipairs(said) do assert(id ~= 0, "our mark was said gone") end
    -- Gone elsewhere, or never entered: no mark is carried.
    T.go(4)
    shard:Update()
    assert(shard:GetCurrentShardID() == nil, "the mark outlived an opening that came to nothing")
    reason = "closed"; Overlord:IsPlayerInActiveFront()
    reason = nil; Overlord:IsPlayerInActiveFront()
    reason = "notfrontmap"; Overlord:IsPlayerInActiveFront()
    assert(not Overlord:IsShardHelperActive(), "the opening followed us off the front")
    Overlord.GetFrontDetectionBlockReason, sync.BroadcastShard = realReason, realSay
    fronts.activeFrontId, Overlord.ClosedFrontHere = active, nil
end

-- 3. The outposts do not close with their front: where the player stands decides.
do
    local outpost, fronts = Overlord.Outpost, Overlord.Fronts
    local open, closed = fronts:GetOpenFrontId(), nil
    for _, id in ipairs(fronts.Order) do if id ~= open then closed = id break end end
    local realMap, realActive, realIn = outpost.GetPlayerMapID, fronts.activeFrontId, Overlord.InActiveFront
    local realPhase, realInstance = Overlord.IsInCatchUpPhase, rawget(_G, "IsInInstance")
    Overlord.IsInCatchUpPhase = function() return false end
    IsInInstance = function() return false end
    local realInfo, realEnum = C_Map.GetMapInfo, rawget(_G, "Enum")
    Enum = { UIMapType = { Zone = 3 } }
    C_Map.GetMapInfo = function(id) return { mapType = 3, name = "map " .. id, parentMapID = 0 } end
    fronts:Activate(open)
    fronts:Activate(closed) -- (forgets which front each map shows)
    for _, id in ipairs({ open, closed }) do
        local site = select(2, next(outpost:GetSitesForFront(id)))
        assert(site, "fixture: no outpost on " .. id)
        -- (Not in an active front, and the last front entered is another one.)
        Overlord.InActiveFront, fronts.activeFrontId = false, id == open and closed or open
        outpost.GetPlayerMapID = function() return site.mapID end
        assert(outpost:ResolveSiteByMapID(site.mapID) == site, "outpost of " .. id .. " not found on its map")
        assert(outpost:IsGameplayContextActive(site) == true, "outpost of " .. id .. " cannot be taken")
        outpost.GetPlayerMapID = function() return 1 end
        assert(not outpost:IsGameplayContextActive(site), "outpost of " .. id .. " taken from another map")
        local listed = false
        for _, s in ipairs(outpost:GetSitesOnMap(site.mapID)) do listed = listed or s == site end
        assert(listed, "outpost of " .. id .. " not on its map")
        assert(outpost:IsStandaloneOpenWorldDisplayMap(site.mapID) == (id == closed), "who draws the outpost of " .. id)
    end
    C_Map.GetMapInfo, Enum = realInfo, realEnum
    outpost.GetPlayerMapID, fronts.activeFrontId, Overlord.InActiveFront = realMap, realActive, realIn
    Overlord.IsInCatchUpPhase, IsInInstance = realPhase, realInstance
end
print("Forever campaign closed front: holder of a point, layer code and outposts OK")
