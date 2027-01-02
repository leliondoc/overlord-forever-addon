-- The moving front on the wire: every reader takes the step before it refuses anything (a relayed,
-- duplicate, stale or refused capture, state, request, map or victory), a step never refuses a
-- message, its date is never rewritten, and the sizes at the end of a very busy week.
-- Real code (tests/campaign_prelude.lua).
local T = assert(loadfile("tests/campaign_prelude.lua"))()
local fronts, C, zones, sync, lb = T.fronts, T.C, T.zones, T.sync, T.lb
local START, HOUR, ZEROS = T.START, T.HOUR, "000000000"
Overlord.CheckCampaignTurn = function() end -- (the turn has its own test)
Overlord._deferredModuleInitDone = true

Overlord.MayRepeatFinalCapture = function() return true end
C_ChatInfo = C_ChatInfo or { SendAddonMessage = function() return 0 end }
securecall = securecall or function(f, ...) return f(...) end
sync.GetChannelId = function() return 5 end
local witnessed = false
sync.CanCreditDirectCapture = function() return witnessed end

local function tail(zoneId, token) return ":~f" .. sync:GetFrontMark(zoneId) .. token end
local waves = 0
local function capture(zoneId, owner, who, ts, token)
    waves = waves + 1
    local zone = select(1, fronts:GetZone(zoneId))
    return table.concat({ zoneId, who .. "|WARRIOR", owner, ts, "w" .. waves, "Player-1-0000ABCD",
        zone.isCapital and 480 or 120, "Some Guild" }, ":") .. tail(zoneId, token)
end
local function state(zoneId, status, owner, who, ts, token)
    waves = waves + 1
    return table.concat({ zoneId, status, 0, status == "captured" and 0 or 60, owner, ts, 0, 120, who, "",
        "w" .. waves, "Player-1-0000ABCD", status == "captured" and 120 or "" }, ":") .. tail(zoneId, token)
end
-- Our register and the delivery ledger forgotten; the map as the week starts.
local function forget(keepLedger)
    T.blank()
    if not keepLedger then
        local priv = sync:GetPriv()
        priv.captureDedup, priv.captureDedupCount = {}, 0
        priv.victoryNews, priv.victoryHeard = nil, nil
    end
end

-- The step the Horde made on the middle front, as its capturer holds it.
local made = START + 5000
T.at(made + 5)
local step = T.step("EK", nil, "Horde", made, true)
assert(step.ts == made and C:StateOf("EK", step, made).front == "loch_modan")
local token, full = C:Encode(step), C:Encode(step, true)
local function taught(label)
    local r = C:Get("EK")
    assert(r and r.ts == made and r.n == 1 and r.k == 1, label .. " taught nothing")
    assert(C:Get("K") == nil, label .. " touched the other continent")
end

-- 1. A capture (C): heard first, whatever becomes of it.
do
    local point = T.point("loch_modan")
    forget()
    sync:OnReceiveCapture(capture(point.id, "Horde", "Real Taker", made + 2, token), "Some Relay")
    taught("a relayed capture")
    assert(point.owner == nil, "fixture: a relayed C paints nothing")

    forget()
    local message = capture(point.id, "Horde", "Twice Taker", made + 2, token)
    sync:OnReceiveCapture(message, "Twice Taker")
    assert(point.owner == "Horde", "a capture of the front that just opened was refused: " .. tostring(point.owner))
    forget(true) -- (the ledger still holds this delivery)
    T.go(1)
    sync:OnReceiveCapture(message, "Twice Taker")
    taught("a duplicate capture")

    forget()
    sync:OnReceiveCapture(capture(T.point("tirisfal").id, "Horde", "Closed Taker", made + 2, token), "Closed Taker")
    taught("a capture on a closed front")

    forget()
    T.take(point, "Alliance", T.wall)
    sync:OnReceiveCapture(capture(point.id, "Horde", "Stale Taker", made + 2, token), "Stale Taker")
    taught("a stale capture")
    assert(point.owner == "Alliance", "fixture: the stale capture was applied")

    forget()
    sync:OnReceiveCapture(capture(point.id, "Horde", "Fast Clock", T.wall + 4000, token), "Fast Clock")
    taught("a capture dated far ahead")

    forget()
    sync:OnReceiveCapture(capture(point.id, "Horde", "Old Timer", START - 500, token), "Old Timer")
    taught("a capture of last week")

    -- Another mark is another layout: nothing of it is believed, its step neither.
    forget()
    sync:OnReceiveCapture((capture(point.id, "Horde", "Other Rules", made + 2, token):gsub("~f%w%w%w%w", "~fzzzz")), "Other Rules")
    assert(C:Get("EK") == nil and point.owner == nil, "a message of other rules was read")

    -- And a step never refuses a message: one behind us, and one unreadable.
    forget()
    assert(C:Hear("EK", full) == "ahead")
    local behind, unreadable = T.point("loch_modan", 2), T.point("loch_modan", 3)
    sync:OnReceiveCapture(capture(behind.id, "Alliance", "One Behind", made + 3, ZEROS), "One Behind")
    assert(behind.owner == "Alliance", "a capture from a client one step behind was refused")
    sync:OnReceiveCapture(capture(unreadable.id, "Alliance", "Other Week", made + 3, "zzzzzzzzz"), "Other Week")
    assert(unreadable.owner == "Alliance", "a capture with a step we cannot read was refused")
    taught("(our own step)")
end

-- 2. A state (ZS).
do
    local point = T.point("loch_modan", 4)
    forget()
    sync:OnReceiveZoneState(state(point.id, "in_progress", "H", "Some Body", made + 3, token), "Some Relay", "CHANNEL")
    taught("a relayed assault")
    forget()
    sync:OnReceiveZoneState(state(point.id, "captured", "H", "Some Body", START - 500, token), "Some Relay", "CHANNEL")
    taught("a state of last week")
    forget()
    sync:OnReceiveZoneState(state(point.id, "captured", "H", "Some Body", T.wall + 4000, token), "Some Relay", "CHANNEL")
    taught("a state dated far ahead")
    forget()
    sync:OnReceiveZoneState(state(T.point("hillsbrad").id, "in_progress", "H", "Some Body", made + 3, token), "Some Body", "CHANNEL")
    taught("an assault on a closed front")
    assert(T.point("hillsbrad").status ~= "in_progress", "an assault of a closed front is shown")
    forget()
    sync:OnReceiveZoneState((state(point.id, "captured", "H", "Some Body", made + 3, token):gsub("~f%w%w%w%w", "~fzzzz")), "Some Relay", "CHANNEL")
    assert(C:Get("EK") == nil, "a state of other rules was read")
end

-- 3. A request (SR): heard even when it is not answered.
do
    forget()
    assert(C:Hear("EK", full) == "ahead")
    local request = sync:GetSRPayload("T"):gsub("^Alliance:[^:]*:", "Alliance:3.0.1~5:")
    assert(request:find(":2=" .. full .. ":2=" .. ZEROS .. "::", 1, true), request)
    forget()
    local realRelay = Overlord.Relay
    Overlord.Relay = { IsDispatching = function() return true end, IsTargetedDispatch = function() return false end,
        context = { hops = 2, session = "s", transport = "WHISPER" } }
    sync:OnSyncRequest("Far Asker", request, "BETA")
    taught("a relayed request nobody answers")
    Overlord.Relay = realRelay
    forget()
    sync:OnSyncRequest("Old Asker", (request:gsub("3%.0%.1~5", "3.0.0~5")), "WHISPER")
    assert(C:Get("EK") == nil, "an outdated version taught a step")
    -- (The same letters under other rules name other places.)
    sync:OnSyncRequest("Other Rules", (request:gsub("2=", "3=")), "WHISPER")
    sync:OnSyncRequest("No Rules", (request:gsub("2=", "")), "WHISPER")
    assert(C:Get("EK") == nil, "a request of other rules taught a step")
end

-- 4. A map (ZA): its steps are heard even when its points are refused, and again when it repeats.
do
    forget()
    assert(C:Hear("EK", full) == "ahead")
    local point = T.point("loch_modan")
    T.take(point, "Horde", made + 2)
    local pages = sync:BuildZoneAllSnapshotPages(T.allZones(), "G")
    for _, page in ipairs(pages) do assert(#page <= 250, "a map page of " .. #page .. " bytes") end
    local one = sync:BuildZoneAllSnapshotPages({ point }, "G") -- one point said to be the whole map
    local again = sync:BuildZoneAllSnapshotPages({ point }, "G") -- the same, under another batch
    forget()
    for _, page in ipairs(one) do sync:OnReceiveZoneAll(page, "Half Map") end
    taught("a refused map")
    assert(point.owner == nil, "fixture: half a map was taken as the whole one")
    forget()
    for _, page in ipairs(again) do sync:OnReceiveZoneAll(page, "Half Map") end
    taught("the same refused map again")
    forget()
    for _, page in ipairs(pages) do sync:OnReceiveZoneAll(page, "Map Giver") end
    taught("a whole map")
    assert(point.owner == "Horde" and point.capturedTime == made + 2, "the map was judged before its step")
end

-- 5. A victory (TV).
do
    forget()
    local capital = fronts:GetFront("arathi").allianceCapitalId
    local tv = "E" .. full .. ":12:34" .. tail(capital, token)
    for _, bad in ipairs({ (tv:gsub("~f%w%w%w%w", "~fzzzz")), tv:sub(1, -2), "X" .. tv:sub(2), "K" .. tv:sub(2),
        "E:1:2" .. tail(capital, token), "E" .. full .. ":1" .. tail(capital, token), "E" .. full, "" }) do
        sync:OnReceiveTotalVictory(bad, "Some Ally", "CHANNEL")
        assert(C:Get("EK") == nil and C:Get("K") == nil, "taken: " .. bad)
    end
    sync:OnReceiveTotalVictory(tv, "Some Ally", "CHANNEL")
    taught("a victory")
    assert(C:Get("EK").path == step.path)
    sync:OnReceiveTotalVictory(tv, "Some Ally", "CHANNEL")
    taught("a victory twice")
end

-- 6. The date of a step is its author's, never ours: up to a minute ahead it is kept as written,
-- further ahead that copy is left, and the next one is taken unchanged.
do
    local ahead = { k = 1, n = 1, o = step.o, ts = T.wall + 40, path = step.path }
    forget()
    assert(C:Hear("EK", C:Encode(ahead, true)) == "ahead" and C:Get("EK").ts == ahead.ts,
        "a date a little ahead was changed: " .. tostring(C:Get("EK") and C:Get("EK").ts))
    ahead.ts = T.wall + 90
    local text = C:Encode(ahead, true)
    forget()
    assert(C:Hear("EK", text) == nil and C:Get("EK") == nil, "a date 90 s ahead was taken")
    T.go(31)
    assert(C:Hear("EK", text) == "ahead" and C:Get("EK").ts == ahead.ts, "the same step, later: not taken as written")
end

-- 7. The story rebuilt from the short token; our own step by its short token is "same".
do
    forget()
    assert(C:Hear("EK", full) == "ahead")
    assert(C:Hear("EK", token) == "same" and C:Full("EK") == full, "our own step, short, is not ours")
    local t2 = math.max(T.wall, made) + HOUR
    T.at(t2 + 5)
    local two = T.step("EK", C:Get("EK"), "Horde", t2, true)
    assert(C:Hear("EK", C:Encode(two)) == "ahead" and C:Get("EK").path == two.path,
        "the story is lost by a short token: " .. tostring(C:Get("EK").path))
    assert(C:Full("EK") == C:Encode(two, true) and C:Hear("EK", token) == "behind")
    -- Two steps at once by a short token: the step is taken, the story is not invented.
    forget()
    assert(C:Hear("EK", C:Encode(two)) == "ahead" and C:Get("EK").path == nil and #C:Full("EK") == 9)
    assert(C:Hear("EK", C:Encode(two, true)) == "same" and C:Get("EK").path == two.path, "the story heard later is not taken")
    local a, h = C:Counts()
    assert(a == 0 and h == 2, "the bar: " .. a .. "/" .. h)
end

-- 8. Our own capture of the enemy capital: its C carries the NEW step, and it is enough by itself.
do
    forget()
    Overlord.CheckCampaignTurn = function() end
    sync.BroadcastTotalVictory = function() end
    local sent = {}
    for _, name in ipairs({ "SendToGroup", "SendToChannel", "SendToBNetFriends", "BroadcastToRelay" }) do
        sync[name] = function(_, kind, data) sent[#sent + 1] = { kind, data } return true end
    end
    -- (The longest the message gets: a long name and a long guild.)
    local guild = string.rep("Gui", 16)
    sync.GetPlayerFullName = function() return "Abcdefghijkl Mnopqrstuvwxyz" end
    Overlord.Outpost.GetLocalPlayerGuild = function() return guild end
    local lease = Overlord.CaptureLease
    local getWave = lease.GetWaveId
    lease.GetWaveId = function() return "w1790000000_123456_99" end
    Overlord.InActiveFront, Overlord.PlayerFaction = true, "Alliance"
    T.at(T.wall + 10)
    local arathiCap = T.capital("arathi", "Horde")
    arathiCap.status, arathiCap.previousOwner, arathiCap.isHolding, arathiCap.holdAuthorityLocal = "in_progress", "Horde", true, true
    arathiCap.holdTimeRequired = 480
    Overlord.ZoneControl:CaptureZone(arathiCap)
    local mine = assert(C:Get("EK"), "our capture made no step")
    assert(mine.ts == T.wall and C:State("EK").front == "hillsbrad")
    local c
    for _, row in ipairs(sent) do
        if row[1] == "C" then c = row[2] end
        assert(#row[1] + 1 + #row[2] <= 255, "a " .. row[1] .. " of " .. #row[2] .. " bytes")
    end
    assert(c, "no C went out with a long name and a long guild")
    assert(c:sub(-9) == C:Token("arathi") and c:sub(-9) ~= ZEROS, "the C of a capital carries the old step: " .. c:sub(-9))
    local path, want = mine.path, mine.ts
    forget()
    sync:OnReceiveCapture(c, "Abcdefghijkl Mnopqrstuvwxyz")
    assert(C:Get("EK") and C:Get("EK").ts == want and C:Get("EK").path == path, "the C alone does not give the step")
    assert(C:State("EK").front == "hillsbrad" and arathiCap.owner == "Horde", "a capital is shown taken")
    lease.GetWaveId = getWave
end

-- 9. The end of the busiest week possible, both continents: sizes. Every step of the same side; then
-- Arathi won by one and the fork by the other, the longest story a week can tell.
for _, busy in ipairs({ "one side", "to and fro" }) do
    T.start, T.wall = START, START forget()
    local rows = {}
    for _, c in ipairs(C.CONTINENTS) do
        local r, now, faction = nil, START, "Horde"
        while true do
            local s = C:StateOf(c, r, now)
            if s.city then now = s.to else
                now = now + HOUR
                if now >= START + T.WEEK - 10 then break end
                if busy == "to and fro" and not s.other then faction = s.front == C.WAYS[c].start and "Horde" or "Alliance"
                elseif busy == "to and fro" then faction = "Alliance" end
                r = assert(C:StepFrom(c, r, s.other or s.front, faction, now, true))
            end
        end
        rows[c] = r
    end
    T.at(START + T.WEEK - 5)
    for _, c in ipairs(C.CONTINENTS) do
        assert(rows[c].n >= 100, "fixture: only " .. rows[c].n .. " steps")
        assert(C:Hear(c, C:Encode(rows[c], true)) == "ahead", c .. ": the longest story is refused")
        local _, _, bits = C._Walk(C.WAYS[c], rows[c].path, rows[c].n)
        assert(C:Get(c).path == rows[c].path and #C:Full(c) == 9 + math.ceil(bits / 5) and #C:Full(c) <= 60)
    end
    local request = sync:GetSRPayload("T")
    assert(#("SR:" .. sync:WithoutKeepMarks(request)) <= 255, "the group copy of a request: " .. #sync:WithoutKeepMarks(request))
    for _, c in ipairs(C.CONTINENTS) do
        local tv = assert(sync:BuildVictoryPayload(c))
        assert(#("TV:" .. tv) <= 255, "TV of " .. #tv)
    end
    local pages = sync:BuildZoneAllSnapshotPages(T.allZones(), "G")
    for _, page in ipairs(pages) do assert(#("ZA:" .. page) <= 255, "a map page of " .. #page) end
end
print("forever_campaign_wire ok")
