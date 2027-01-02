-- The moving front: the turn (Core CheckCampaignTurn). Its order, a front opened twice, the capture
-- of the enemy capital, the city ended by the clock, the weekly reset during a siege, a week known
-- late and an instance. Real code (tests/campaign_prelude.lua), with the real way out of a front.
local T = assert(loadfile("tests/campaign_prelude.lua"))()
local fronts, C, zones, sync = T.fronts, T.C, T.zones, T.sync
local START, HOUR = T.START, T.HOUR
local told = T.told
local function said(prefix)
    local n, last = 0, nil
    for _, line in ipairs(told) do if line:find(prefix, 1, true) then n, last = n + 1, line end end
    return n, last
end
local function quiet() for i = #told, 1, -1 do told[i] = nil end for i = #T.screens, 1, -1 do T.screens[i] = nil end end

-- What goes out, what is kept before a front empties, what is let go.
local sent, kept, expired = {}, {}, {}
for _, name in ipairs({ "BroadcastCapture", "BroadcastZoneState", "BroadcastTotalVictory", "SendSyncRequest",
    "BroadcastCompactZoneSnapshot", "Send", "SendToChannel", "SendToGroup", "SendToBNetFriends", "BroadcastToRelay" }) do
    sync[name] = function(_, a, b) sent[#sent + 1] = { name = name, a = a, b = b, token = C:Token("arathi") } return true end
end
local watched
Overlord.FrontActivity = { KeepClosing = function(_, frontId)
    kept[#kept + 1] = { front = frontId, owner = watched and watched.owner }
end }
Overlord.CaptureLease.ExpireRemote = function(_, zone, reason)
    expired[zone.id] = reason
    zone._remoteCaptureLease = nil
end
Overlord.IsInitialized, Overlord._deferredModuleInitDone, Overlord.InstanceSuspended = true, true, false
-- The player's map, for the real IsPlayerInActiveFront / CheckActiveFrontZone / OnLeaveFront.
local onMap
local function mapOf(frontId)
    for id in pairs(fronts:GetFront(frontId).mapIDs) do return id end
end
C_Map.GetBestMapForUnit = function() return onMap end
C_Map.GetMapInfo = C_Map.GetMapInfo or function() return nil end
C_Scenario = { IsInScenario = function() return false end }
GetInstanceInfo = function() return nil, "none", nil, nil, nil, nil, nil, 0 end
local function standOn(frontId)
    onMap = mapOf(frontId)
    fronts:Activate(frontId)
    Overlord.InActiveFront = true
    assert(Overlord:IsPlayerInActiveFront(), "fixture: not on " .. frontId)
end

-- 1. The first look of a session: nothing is emptied, said or held back.
standOn("arathi")
T.take(T.point("arathi"), "Alliance", START + 20)
Overlord:CheckCampaignTurn()
assert(#told == 0 and #kept == 0 and T.point("arathi").owner == "Alliance" and not Overlord:IsDayTurnQuiet(),
    "the first look of a session changed something")

-- 2. The enemy capital: locked before its hour, open at that second.
local arathi = fronts:GetFront("arathi")
local cap = T.capital("arathi", "Horde")
for _, zone in ipairs(arathi.zones) do if zone ~= cap then T.take(zone, "Alliance", zone.capturedTime == START and START or START + 20) end end
T.capital("arathi", "Alliance").capturedTime = START
zones:_DoUpdateAvailableZones()
assert(cap.status == "locked" and not zones:IsZoneAttackable(cap), "the capital is open before the hour: " .. cap.status)
assert(not Overlord:CanStartLocalCapture(cap, true) and said("ASSAULT_AT") == 1, "a start before the hour, or no line said")
-- A hold that ends before the hour is no capture and no step.
cap.status, cap.previousOwner = "in_progress", "Horde"
Overlord.ZoneControl:CaptureZone(cap)
assert(cap.owner == "Horde" and C:Get("EK") == nil and #sent == 0, "a capital was taken before its hour")
assert(C:NextEdge() == START + HOUR, "the tick will not look again at the hour: " .. tostring(C:NextEdge()))
T.at(START + HOUR - 1)
Overlord:CheckCampaignTurn()
zones:_DoUpdateAvailableZones()
assert(cap.status ~= "available" and not zones:IsZoneAttackable(cap), "open one second early: " .. cap.status)
T.at(START + HOUR)
Overlord:CheckCampaignTurn()
assert(cap.status == "available", "the capital did not open at its hour: " .. cap.status)
quiet()

-- 3. Our own capture of it IS the step; the order of the turn that follows.
local point, openerPoint = T.point("arathi"), T.point("hillsbrad")
point._remoteCaptureLease, openerPoint._remoteCaptureLease = { waveId = "a" }, { waveId = "b" }
openerPoint.status = "in_progress"
watched, sent, kept = point, {}, {}
cap.status, cap.previousOwner, cap.isHolding, cap.holdAuthorityLocal = "in_progress", "Horde", true, true
local wonAt = T.wall
Overlord.ZoneControl:CaptureZone(cap)
local step = assert(C:Get("EK"), "no step was made")
assert(step.ts == wonAt and step.n == 1 and C:State("EK").front == "hillsbrad" and C:State("EK").openedAt == wonAt)
local newToken, named = C:Token("arathi"), {}
for _, message in ipairs(sent) do
    named[message.name] = true
    if message.name == "BroadcastCapture" or message.name == "BroadcastZoneState" or message.name == "BroadcastTotalVictory" then
        assert(message.token == newToken, message.name .. " went out before the step was kept")
    end
end
assert(named.BroadcastCapture and named.BroadcastZoneState and named.BroadcastTotalVictory, "a message of the win is missing")
assert(kept[1] and kept[1].front == "arathi" and kept[1].owner == "Alliance",
    "the captures were not kept before the front was emptied")
assert(expired[point.id] and expired[openerPoint.id], "a followed assault survived the turn: closing "
    .. tostring(expired[point.id]) .. ", opening " .. tostring(expired[openerPoint.id]))
assert(openerPoint.status ~= "in_progress", "the opening front starts with an assault of before")
for _, zone in ipairs(arathi.zones) do
    local home = zone.id == arathi.allianceCapitalId and "Alliance" or zone.id == arathi.hordeCapitalId and "Horde" or nil
    assert(zone.owner == home, "after the turn " .. zone.id .. " is " .. tostring(zone.owner))
    assert(not home or zone.capturedTime == START, "a base is not dated the week's start: " .. zone.id)
end
assert(not Overlord.InActiveFront, "still on the closed front")
assert(said("MOVED") == 1 and #T.screens == 1 and T.screens[1] == "Alliance:arathi", "the win was not told once")
assert(said("CLOSED") == 0, "the closed line is said on top of the news")
assert(Overlord:IsDayTurnQuiet() and Overlord:MayRepeatFinalCapture())
Overlord:CheckCampaignTurn()
assert(said("MOVED") == 1 and #T.screens == 1, "told twice")
assert(fronts:IsFactDateOpen("hillsbrad", wonAt) == false and fronts:IsFactDateOpen("hillsbrad", wonAt + 1) == true,
    "a fact dated the second of the opening counts")

-- 4. A front opened again without us: steps missed, only the last heard.
quiet()
T.go(100)
standOn("hillsbrad")
local old, fresh = T.point("hillsbrad", 1), T.point("hillsbrad", 2)
T.take(old, "Alliance", T.wall - 10)
local held = T.point("hillsbrad", 3)
held.status, held.owner, held.isHolding, held.holdAuthorityLocal, held.holdTimeElapsed = "in_progress", "Alliance", true, true, 30
-- The Horde pushes back, then we take Arathi again.
local t2 = wonAt + HOUR + 200
local back = T.step("EK", step, "Horde", t2)
local t3 = t2 + HOUR + 200
local again = T.step("EK", back, "Alliance", t3)
T.at(t3 + 300)
T.take(fresh, "Alliance", t3 + 100)
assert(C:Hear("EK", C:Encode(again, true)) == "ahead")
assert(C:State("EK").front == "hillsbrad" and C:State("EK").openedAt == t3)
assert(old.owner == nil, "a point of the former opening stayed: " .. tostring(old.owner))
assert(fresh.owner == "Alliance" and fresh.capturedTime == t3 + 100, "a point of this opening was lost")
assert(not held.holdAuthorityLocal and held.status ~= "in_progress", "our hold of the former opening goes on")
assert(Overlord.InActiveFront, "left the front that is open again")
assert(not Overlord:IsDayTurnQuiet(), "an opening 5 minutes old holds the map requests back")

-- 5. The same win told by another capturer, 20 s earlier: nothing is wiped, our hold goes on.
T.take(fresh, "Alliance", t3 + 100)
held.status, held.owner, held.previousOwner, held.isHolding, held.holdAuthorityLocal = "in_progress", "Alliance", nil, true, true
local earlier = { k = again.k, n = again.n, o = again.o, ts = again.ts - 20, path = again.path }
quiet()
kept = {}
assert(C:Hear("EK", C:Encode(earlier, true)) == "ahead", "the earlier date did not win")
assert(fresh.owner == "Alliance" and held.status == "in_progress" and held.holdAuthorityLocal and #kept == 0,
    "20 seconds on the same opening emptied the front")
assert(said("MOVED") == 0 and #T.screens == 0, "the same win announced twice")
held.status, held.owner, held.isHolding, held.holdAuthorityLocal = "locked", nil, false, nil

-- 6. The city: besieged by the clock, and back to the middle front by the clock.
quiet()
local kalimdor = T.point("stonetalon")
T.take(kalimdor, "Horde", T.wall)
local t4 = t3 + HOUR + 200
local far = T.step("EK", earlier, "Alliance", t4)
T.at(t4 + 5)
assert(C:Hear("EK", C:Encode(far, true)) == "ahead" and C:State("EK").front == "tirisfal")
local t5 = t4 + HOUR + 200
local siege = T.step("EK", far, "Alliance", t5)
T.at(t5 + 5)
kept, sent = {}, {}
quiet()
assert(C:Hear("EK", C:Encode(siege, true)) == "ahead")
assert(C:State("EK").city == 1458 and C:State("EK").side == "Horde" and C:State("EK").to == t5 + HOUR, "no siege of Undercity")
assert(fronts:GetOpenFrontId("EK") == nil and fronts:GetOpenFrontId("K") == "stonetalon")
for _, id in ipairs({ "tirisfal", "hillsbrad", "arathi", "loch_modan", "dun_morogh" }) do
    assert(fronts:IsFrontClosed(id) and C:Holder(id) == "Alliance", "during the siege " .. id .. " is " .. tostring(C:Holder(id)))
    assert(fronts:IsFactDateOpen(id, T.wall) == false, "a fact counts during a siege: " .. id)
end
for _, zone in ipairs(T.allZones()) do
    local front = select(2, fronts:GetZone(zone.id))
    if C:ContinentOf(front.id) == "EK" and zone.id ~= front.allianceCapitalId and zone.id ~= front.hordeCapitalId then
        assert(zone.owner == nil, "a point survived the siege: " .. zone.id)
    end
end
assert(kalimdor.owner == "Horde", "the other continent was emptied")
for _, row in ipairs(kept) do assert(row.front ~= "stonetalon", "the other continent was turned") end
local count, line = said("SIEGE")
assert(count == 1 and line:find("|60|", 1, true), "the siege was not announced with its minutes: " .. tostring(line))
T.at(t5 + HOUR - 1)
Overlord:CheckCampaignTurn()
assert(C:State("EK").city == 1458 and said("OVER") == 0)
assert(C:NextEdge() == t5 + HOUR, "the tick does not know the end of the siege: " .. tostring(C:NextEdge()))
quiet()
sent = {}
T.at(t5 + HOUR)
Overlord:CheckCampaignTurn()
assert(C:State("EK").front == "hillsbrad" and C:State("EK").openedAt == t5 + HOUR and C:State("EK").n == siege.n + 1)
assert(said("OVER") == 1, "the end of the siege was not told")
assert(#sent == 0, "the end of a siege sent " .. tostring(sent[1] and sent[1].name))
Overlord:CheckCampaignTurn()
assert(said("OVER") == 1, "told twice")
assert(fronts:IsFactDateOpen("hillsbrad", t5 + HOUR) == false and fronts:IsFactDateOpen("hillsbrad", t5 + HOUR + 1) == true)
local pushed = fronts:GetFront("hillsbrad")
for _, zone in ipairs(pushed.zones) do
    if zone.id ~= pushed.allianceCapitalId and zone.id ~= pushed.hordeCapitalId then
        assert(zone.owner == nil, "the front after the siege does not start blank: " .. zone.id)
    end
end

-- 7. The weekly reset during a siege: back to the start front, nothing of last week.
do
    -- (Alliance from hillsbrad: tirisfal, the city.)
    local r = siege
    local ts = t5 + HOUR
    for _ = 1, 2 do
        ts = ts + HOUR + 200
        r = T.step("EK", r, "Alliance", ts)
        T.at(ts + 5)
        assert(C:Hear("EK", C:Encode(r, true)) == "ahead")
    end
    assert(C:State("EK").city == 1458, "fixture: no second siege")
    quiet()
    local oldToken = C:Encode(r, true)
    T.start = START + T.WEEK
    T.at(T.start + 60)
    Overlord:CheckCampaignTurn()
    assert(C:Get("EK") == nil and C:State("EK").front == "arathi" and C:State("EK").openedAt == T.start)
    assert(said("OVER") == 0 and said("MOVED") == 0 and said("SIEGE") == 0, "last week is announced after the reset: " .. tostring(told[1]))
    assert(C:Holder("loch_modan") == "Alliance" and fronts:IsFrontClosed("loch_modan"), "a front of last week stays open")
    local a, h = C:Counts()
    assert(a == 0 and h == 0, "the wins of last week are still counted: " .. a .. "/" .. h)
    assert(C:Hear("EK", oldToken) == nil and C:Get("EK") == nil, "last week's step was taken")
    -- ResetAll keeps this week's lines and drops an older one.
    local pool = next(OverlordDB.campaignLine)
    local rNew = T.step("EK", nil, "Horde", T.start + HOUR + 10)
    T.at(T.start + HOUR + 20)
    assert(C:Hear("EK", C:Encode(rNew, true)) == "ahead")
    OverlordDB.campaignLine.other = { rules = C.RULES, week = START }
    Overlord.Ressources, OverlordDB.outpostCaptureCounts = nil, {}
    Overlord:ResetAll()
    assert(C:Get("EK") and C:Get("EK").ts == rNew.ts, "a reset of this week lost its line")
    assert(OverlordDB.campaignLine.other == nil, "last week's line is kept: " .. tostring(pool))
end

-- 8. A week not known yet: nothing read, written, wiped or said; then no storm and no silence.
do
    T.start = START + 2 * T.WEEK
    T.guessed = true
    T.at(T.start + 2 * HOUR)
    local before = OverlordDB.campaignLine
    local probe = T.point("arathi")
    T.take(probe, "Horde", T.wall - 100)
    quiet()
    kept = {}
    Overlord:CheckCampaignTurn()
    assert(C:State("EK") == nil and C:Get("EK") == nil and C:Hear("EK", "000000000") == nil, "a guessed week opens a front")
    assert(probe.owner == "Horde" and OverlordDB.campaignLine == before and #told == 0 and #kept == 0,
        "a guessed week changed the map, the save or spoke")
    assert(C:NextEdge() == 0)
    T.guessed = false
    Overlord:CheckCampaignTurn()
    assert(C:State("EK").front == "arathi" and #kept == 0 and not Overlord:IsDayTurnQuiet() and #told == 0,
        "the week learnt late made a turn")
    assert(probe.owner == "Horde" and probe.capturedTime == T.wall - 100, "a capture of the open front was wiped")
end

-- 9. An instance: nothing is heard or turned; out of it, the news go by their age.
do
    local base = T.start
    local one = T.step("EK", nil, "Horde", base + 2 * HOUR + 10)
    T.at(base + 2 * HOUR + 60)
    Overlord.InstanceSuspended = true
    quiet()
    assert(C:Hear("EK", C:Encode(one, true)) == nil and C:Get("EK") == nil, "heard inside an instance")
    Overlord:CheckCampaignTurn()
    assert(#told == 0)
    Overlord.InstanceSuspended = false
    T.at(one.ts + 1800)
    assert(C:Hear("EK", C:Encode(one, true)) == "ahead")
    assert(said("MOVED") == 1 and #T.screens == 0, "half an hour later: a chat line and no red one")
    local two = T.step("EK", one, "Alliance", one.ts + HOUR + 10)
    T.at(two.ts + 3 * HOUR)
    quiet()
    assert(C:Hear("EK", C:Encode(two, true)) == "ahead")
    assert(said("MOVED") == 0 and #T.screens == 0, "a win three hours old is announced")
end

-- 10. The line corrected (a step not higher than ours takes its place): one quiet line.
do
    local ours = assert(C:Get("EK"))
    quiet()
    local other = { k = ours.k + 1, n = ours.n, o = ours.o, ts = T.wall - 100, path = ours.path }
    -- The other winner of the same front.
    other.o = ours.o % 2 == 1 and ours.o - 1 or ours.o + 1
    other.path = nil
    assert(C:Hear("EK", C:Encode(other)) == "ahead", "fixture: the contested branch did not win")
    assert(said("FIXED") == 1 and said("MOVED") == 0, "the correction was not said as one: " .. tostring(told[1]))
    Overlord:CheckCampaignTurn()
    assert(said("FIXED") == 1)
end
-- 11. The front closes under a player who is taking a point, learnt hours later: the hold is given up,
-- no map is asked, and one line says the front is closed (the news itself is too old to be told).
do
    local state = C:State("EK")
    standOn(state.front)
    local zone = T.point(state.front, 1)
    zone.status, zone.owner, zone.previousOwner, zone.isHolding, zone.holdAuthorityLocal = "in_progress", "Alliance", nil, true, true
    local late = T.step("EK", C:Get("EK"), "Horde", math.max(state.openedAt + HOUR, T.wall))
    T.at(late.ts + 3 * HOUR)
    quiet()
    sent = {}
    assert(C:Hear("EK", C:Encode(late, true)) == "ahead")
    assert(fronts:IsFrontClosed(state.front), "fixture: still open")
    assert(not zone.holdAuthorityLocal and zone.status ~= "in_progress" and not Overlord.InActiveFront, "the hold goes on")
    for _, message in ipairs(sent) do assert(message.name ~= "SendSyncRequest", "a map is asked") end
    assert(said("CLOSED") == 1 and said("MOVED") == 0, "the player is not told his front closed: " .. tostring(told[1]))
end
-- 12. The fork: two fronts open at once, both emptied; the first one won closes the other under its players.
do
    T.blank()
    local now = T.wall
    T.start = now - (now - START) % T.WEEK
    T.at(T.start + T.WEEK + 30) T.start = T.start + T.WEEK
    T.blank() standOn("arathi") Overlord:CheckCampaignTurn()
    T.go(2 * HOUR)
    T.take(T.point("loch_modan"), "Alliance", T.wall) T.take(T.point("riverglades"), "Alliance", T.wall)
    assert(C:Win("arathi", "Horde", T.wall)) Overlord:CheckCampaignTurn()
    for _, id in ipairs({ "loch_modan", "riverglades" }) do
        assert(not fronts:IsFrontClosed(id) and T.point(id).owner == nil, id .. " did not open empty")
    end
    T.go(300)
    local other, taken = T.point("loch_modan", 2), T.point("riverglades")
    T.take(taken, "Horde", T.wall) T.take(T.point("loch_modan"), "Horde", T.wall)
    standOn("loch_modan")
    other.status, other.owner, other.previousOwner, other.isHolding, other.holdAuthorityLocal = "in_progress", "Alliance", nil, true, true
    T.go(HOUR) quiet() kept = {}
    local win = {}
    for k, v in pairs(C:Get("EK")) do win[k] = v end
    local step = assert(C:StepFrom("EK", C:Get("EK"), "riverglades", "Horde", T.wall))
    assert(C:Hear("EK", C:Encode(step, true)) == "ahead")
    assert(fronts:IsFrontClosed("loch_modan") and fronts:IsFrontClosed("riverglades") and not fronts:IsFrontClosed("redridge"))
    assert(not other.holdAuthorityLocal and other.status ~= "in_progress" and not Overlord.InActiveFront, "the hold on the road not taken goes on")
    assert(T.point("loch_modan").owner == nil and taken.owner == nil, "a front of the fork is not emptied when it closes")
    assert(C:Holder("loch_modan") == "Alliance" and C:Holder("riverglades") == "Horde", "the road not taken is not the Alliance's")
    local closing = {}
    for _, row in ipairs(kept) do closing[row.front] = true end
    assert(closing.loch_modan and closing.riverglades and not closing.arathi, "the last captures of the fork are not kept")
    assert(said("CLOSED") == 0 and said("MOVED") == 1 and #told == 1, "what is said at the end of the fork: " .. table.concat(told, " / "))
    -- The other front had been won two minutes before, far from us: the words told are put right, once.
    T.go(60)
    local first = assert(C:StepFrom("EK", { k = win.k, n = win.n, ts = win.ts, o = win.o, path = win.path, enemy = win.enemy }, "loch_modan", "Horde", step.ts - 120))
    local function read() local out = {} for _, line in ipairs(told) do out[#out + 1] = line end return table.concat(out, " / ") end
    assert(C:Hear("EK", C:Encode(first, true)) == "ahead", "fixture: the earlier win did not stand")
    assert(not fronts:IsFrontClosed("dun_morogh") and fronts:IsFrontClosed("redridge"))
    assert(said("FIXED") == 1, "the front told is not the front open: " .. read())
    Overlord:CheckCampaignTurn()
    assert(said("FIXED") == 1, "put right twice")
end
print("forever_campaign_turn ok")
