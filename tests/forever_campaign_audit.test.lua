-- What the audit of 3.0.0 found on the campaign, each with its own scene.
local T = assert(loadfile("tests/campaign_prelude.lua"))()
local C, fronts, zones, sync = T.C, T.fronts, T.zones, T.sync
local L = Overlord.L
-- (The prelude loads the ranking before the fronts: its list of points is read again.)
assert(loadfile("Leaderboard.lua"))()
T.lb = Overlord.Leaderboard
T.lb.GetCurrentCampaignStart = function() return T.start end
T.lb.EnsureWritableCampaignBucket = function() return true end
T.blank()
Overlord._deferredModuleInitDone = true
Overlord.InstanceSuspended = nil
Overlord.GetPlayerContinent = function() return "EK" end
local function empty(list) for i = #list, 1, -1 do list[i] = nil end end

-- 1. A hold given back by the save whose front closed during the /reload: back to base at the first
-- turn of the session (the line has no key yet then).
do
    local first = C:State("K").front
    local point = T.point(first, 1)
    T.at(C:State("K").openedAt + C.ASSAULT_SEC + 60)
    assert(C:Win(first, "Horde", T.wall))
    point.status, point.owner, point.previousOwner = "in_progress", "Alliance", "Horde"
    point._restoredInProgress, point.holdAuthorityLocal, point.holdTimeElapsed = true, nil, 23
    Overlord:CheckCampaignTurn()
    assert(point.status ~= "in_progress" and not point.owner, "a dead hold stays on a closed front: " .. tostring(point.status))
end

-- 2. Made up steps: the map follows each, the words come once in ten minutes.
do
    empty(T.told) empty(T.screens)
    T.at(T.START + 30 * T.HOUR)
    for n = 4, 9 do
        local o = (function() for i, id in ipairs(C._CODES) do if id == "arathi" then return (i - 1) * 2 + 1 end end end)()
        C:Hear("EK", C:Encode({ k = 1, n = n, o = o, ts = T.wall }))
        Overlord:CheckCampaignTurn()
        assert(C:Get("EK").n == n, "the register is refused")
        T.go(60)
    end
    local moved = 0
    for _, text in ipairs(T.told) do if text:find("MOVED", 1, true) then moved = moved + 1 end end
    assert(moved == 1 and #T.screens == 1, "told " .. moved .. " times, on screen " .. #T.screens)
    T.go(700)
    C:Hear("EK", C:Encode({ k = 1, n = 10, o = C:Get("EK").o, ts = T.wall }))
    Overlord:CheckCampaignTurn()
    assert(#T.screens == 2, "a step is not told any more")
end

-- 3. The story of these steps is known by nobody: ten minutes later the same empty one for all.
do
    assert(C:Get("EK").path == nil)
    C:Counts()
    T.go(601)
    for _, win in ipairs(C:Victories()) do assert(C:ContinentOf(win.frontId) == "K", "a lost story still counts here") end
end

-- 3b. Who just caught up with a step made long ago still hears the real one that follows minutes later.
do
    OverlordDB.campaignLine = nil
    Overlord:CheckCampaignTurn()
    T.at(math.max(T.wall + 700, C:State("EK").openedAt + C.ASSAULT_SEC + 5))
    assert(C:Win(C:State("EK").front, "Horde", T.wall))
    T.go(3300)
    empty(T.told) empty(T.screens)
    Overlord:CheckCampaignTurn()
    assert(#T.told == 1 and #T.screens == 0, "the old step is not told once")
    T.at(C:State("EK").openedAt + C.ASSAULT_SEC + 1)
    assert(C:Win(C:State("EK").front, "Horde", T.wall))
    Overlord:CheckCampaignTurn()
    assert(#T.screens == 1, "a real win is silent for who just logged in")
    T.go(700)
end

-- 4. The siege told to each side its own way; then the fall.
do
    OverlordDB.campaignLine = nil
    Overlord:CheckCampaignTurn()
    T.go(700)
    L.CAMPAIGN_CITY_SIEGE_DEFEND = "DEFEND %s|%d|%s"
    for _ = 1, 3 do
        T.at(math.max(T.wall, C:State("EK").openedAt + C.ASSAULT_SEC + 5))
        empty(T.told)
        assert(C:Win(C:State("EK").front, "Horde", T.wall))
        Overlord:CheckCampaignTurn()
    end
    local all = table.concat(T.told, "/")
    assert(C:Siege("EK") and all:find("DEFEND", 1, true) and not all:find("SIEGE ", 1, true), all)
end

-- 5. Who took the capital travels with the step: a client its capture never reached counts it, once.
do
    local step = C:Get("EK")
    local frontId = C:Victories()[1].frontId
    local capital = fronts:GetFront(frontId).allianceCapitalId
    zones:SetPointHolder(capital, "Horde", step.ts, nil, "Grosh Ironmaw", true)
    local payload = assert(sync:BuildVictoryPayload("EK"))
    assert(payload:find(":Grosh Ironmaw:~f", 1, true), payload)
    OverlordDB.pointHolders, OverlordDB.pointTakes = {}, nil
    assert(not sync:BuildVictoryPayload("EK"):find("Grosh", 1, true))
    local lb, noted = T.lb, 0
    local real = lb.NoteKnownTake
    lb.NoteKnownTake = function(self, zoneId, at)
        noted = noted + 1
        assert(zoneId == capital and at == step.ts)
        return real(self, zoneId, at)
    end
    sync:OnReceiveTotalVictory(payload, "Morg Skull", "CHANNEL")
    assert(noted == 1 and OverlordDB.pointHolders[capital].name == "Grosh Ironmaw", "the taker is not kept")
    sync:OnReceiveTotalVictory(payload, "Morg Skull", "CHANNEL")
    local n = 0
    for _, count in pairs(lb:GetPointTakes().n) do n = n + count end
    assert(n == 1, "counted " .. n .. " times")
    sync:OnReceiveTotalVictory((payload:gsub(":Grosh Ironmaw", "")), "Morg Skull", "CHANNEL")
    lb.NoteKnownTake = real
end

-- 6. A front on no road says so; the pick of the panel survives the line of the other side.
L.UI_CAPTURE_OFF_ROAD, L.UI_CAPTURE_CLOSED = "OFF", "CLOSED_YET"
assert(Overlord:GetClosedFrontText("tanaris") == "OFF" and Overlord:GetClosedFrontText("redridge") == "CLOSED_YET" and Overlord:GetClosedFrontText("tirisfal") == "CLOSED_YET")

-- 7. A hold given back by the save, kept at login by who stood in the circle and could not take it up
-- (dead, mounted): back to base once he is out of it.
do
    local open = C:State("K").front
    fronts:Activate(open)
    local point, zoneControl, here = T.point(open, 1), Overlord.ZoneControl, nil
    here = point
    local getZone = zones.GetCurrentPlayerZone
    zones.GetCurrentPlayerZone = function() return here end
    C_Map.GetBestMapForUnit = function() return 99999 end
    C_Map.GetPlayerMapPosition = function() return {} end
    UnitIsDead = function() return true end
    UnitIsDeadOrGhost = UnitIsDead
    point.status, point.owner, point.previousOwner = "in_progress", "Alliance", nil
    point._restoredInProgress, point.holdAuthorityLocal, point.holdTimeElapsed, point.isHolding = true, nil, 53, false
    zones:FinalizeRestoredInProgressAfterReload()
    assert(point.status == "in_progress", "the hold is gone under his feet")
    here = nil
    zoneControl:Update(1)
    assert(point.status ~= "in_progress", "a hold nobody can take up stays on our map alone")
    zones.GetCurrentPlayerZone = getZone
end

-- 8. The front picked in the panel outlives the login, not a change of front.
do
    fronts:Activate("arathi")
    Overlord.IsInitialized, OverlordDB.config.uiPanelFrontId = false, "loch_modan"
    fronts:Activate("stonetalon")
    assert(OverlordDB.config.uiPanelFrontId == "loch_modan", "the login forgets the picked front")
    Overlord.IsInitialized = true
    fronts:Activate("arathi")
    assert(OverlordDB.config.uiPanelFrontId == nil, "a change of front keeps the picked one")
end
print("Forever campaign audit: restored hold, pace of the news, lost story, siege words, taker OK")
