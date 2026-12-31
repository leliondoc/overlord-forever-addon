-- Keep and outpost captures are claims signed by the character who made them
-- (1.7.2). Live, only that character, as the sender WoW authenticates, can state a
-- capture; a reply we asked for may carry claims we did not witness, judged by
-- content (ranked capturer, matching guild). A forged guild ("EMPIRE HACKS")
-- therefore needs a real character that announces every capture under his own
-- name, at most one per hold time. Every rule here is the same on every client.
assert(loadfile("tests/forever_leaderboard.test.lua"))()
local now = 1790018000
local mapID, guild, faction = 1418, "Fortress Guild", "Alliance"
function time() return now end
function GetServerTime() return now end
function GetTime() return now - 1790016000 end
function GetGuildInfo() return guild end
function IsInInstance() return false end
function IsInGroup() return false end
function IsInRaid() return false end
function UnitIsDead() return false end
function UnitIsGhost() return false end
function UnitExists(unit) return unit == "player" end
function UnitGUID(unit) return unit == "player" and "Player-1-TEST" end
function UnitFactionGroup() return faction end
function UnitIsPlayer() return true end
function strsplit(sep, value, limit)
    local fields, start = {}, 1
    while not limit or #fields < limit - 1 do
        local at = value:find(sep, start, true)
        if not at then break end
        fields[#fields + 1] = value:sub(start, at - 1); start = at + #sep
    end
    fields[#fields + 1] = value:sub(start)
    return unpack(fields)
end
C_Map = {
    GetBestMapForUnit = function() return mapID end,
    GetMapInfo = function() return { parentMapID = 0 } end,
    GetPlayerMapPosition = function()
        return { GetXY = function() return 0.1, 0.1 end }
    end,
}
Overlord.ZoneControl = nil
Overlord.Fronts.ResolveFrontByOverlayMapID = function() return nil end
Overlord.Fronts.ResolveFrontByMapID = function() return nil end
Overlord.Fronts.Activate = function() end
Overlord.InActiveFront, Overlord.WaitingForSync, Overlord.InstanceSuspended = false, false, false
Overlord.IsInCatchUpPhase = function() return false end
Overlord.CanStartLocalCapture = function() return true end
Overlord.IsCaptureSyncGateActive = function() return false end
Overlord.IsCaptureSyncPending = function() return false end
Overlord.SaveState = function() end
Overlord.PlayerFaction = faction
OverlordDB = { lastResetTimestamp = 1789527600, config = {}, outposts = {} }
assert(loadfile("GuildKeepSites.lua"))()
assert(loadfile("Zones.lua"))()
assert(loadfile("Outpost.lua"))()
assert(loadfile("GuildKeep.lua"))()
assert(loadfile("OutpostControl.lua"))()
assert(loadfile("SyncStrategicSites.lua"))()
assert(loadfile("SyncOutpost.lua"))()
assert(loadfile("SyncResolution.lua"))()
local op, sync, lb = Overlord.Outpost, Overlord.Sync, Overlord.Leaderboard
local sent = {}
for _, method in ipairs({ "Send", "SendToChannel", "BroadcastToRelay" }) do
    sync[method] = function(_, kind, data) sent[#sent + 1] = { kind, data }; return true end
end
Overlord.PrintNotification = function() end
-- The red line mid-screen (2.0.4, our guild's sites) is counted apart from chat lines.
Overlord.PrintRaidWarning = function() end
local EPOCH = OverlordDB.lastResetTimestamp

local function code(fac) return fac == "Alliance" and "A" or "H" end
local function heldWire(siteKey, g, fac, claimedAt, capturer, holdReq, updatedAt)
    return string.format("v1:%s:held:0:%s:%s:%d:0:%d:%d:global:0:::0:0:%s",
        siteKey, g, code(fac), claimedAt, updatedAt or claimedAt, holdReq or 300, capturer or "")
end
local function loWire(siteKey, g, fac, claimedAt, capturer)
    return string.format("%s:%s:%s:%d:%d:global:%s", siteKey, g, code(fac), claimedAt, EPOCH, capturer or "")
end
local function locWire(siteKey, g, fac, events)
    local parts = {}
    for _, e in ipairs(events) do parts[#parts + 1] = e[1] .. "=" .. e[2] end
    return string.format("%s:%s:%s:%d:global:%s", siteKey, g, code(fac), EPOCH, table.concat(parts, ","))
end
local function ocWire(siteKey, g, fac, ts, capturer)
    return string.format("%s:%s:%s:%d:global:%s", siteKey, g, code(fac), ts, capturer or "")
end
local function know(name, g, kills)
    lb.kills[name] = kills or 5
    lb.playerInfo[name] = { class = "WARRIOR", faction = "Alliance", level = 30, locale = "enus",
        guild = g or "", guildAt = g and now or 0, guildAuth = g and true or nil }
end
local function count(siteKey, g)
    local row = lb:GetOutpostCaptureCountRow(siteKey, g, "global")
    return row and math.floor(tonumber(row.count) or 0) or 0
end
local function resetWorld()
    OverlordDB.outposts, OverlordDB.outpostTenants, OverlordDB.outpostCaptureCounts = {}, {}, {}
    op:EnsureDB()
end
local function tick(sec) now = now + (sec or 20) end
local function rowsFor(siteKey)
    local found = {}
    for _, row in ipairs(lb:GetSortedOutposts()) do if row.outpostSiteKey == siteKey then found[#found + 1] = row end end
    for _, row in ipairs(lb:GetSortedGuildKeeps()) do if row.keepSiteKey == siteKey then found[#found + 1] = row end end
    return found
end

-- ===== (1) the live attack: forged rows for an invented guild from the channel
resetWorld()
local fake, troll = "EMPIRE HACKS", "Troll Player-Forever"
know("Troll Player", "Real Guild")
local ts = now - 60
sync:OnReceiveLeaderboardOutpostTenant(loWire("silverpine", fake, "Alliance", ts, "Fake Capper"), troll, "CHANNEL")
sync:OnReceiveLeaderboardOutpostCount(locWire("silverpine", fake, "Alliance", { { ts, "Fake Capper" } }), troll, "CHANNEL")
sync:OnReceiveOutpostState(heldWire("silverpine", fake, "Alliance", ts, "Fake Capper"), troll, "CHANNEL")
sync:OnReceiveOutpostCapture(ocWire("silverpine", fake, "Alliance", ts, "Fake Capper"), troll, "CHANNEL")
assert(count("silverpine", fake) == 0 and next(OverlordDB.outpostTenants) == nil,
    "a capture announced by someone else than its capturer entered the tables")
assert(op:GetState("silverpine").status == "neutral", "a held state announced by someone else than its capturer entered the map")
assert(#rowsFor("silverpine") == 0, "the forged guild is listed")
-- The attacker's own character, but a guild the ladder does not know for him.
sync:OnReceiveOutpostState(heldWire("silverpine", fake, "Alliance", ts, "Troll Player"), troll, "CHANNEL")
sync:OnReceiveLeaderboardOutpostTenant(loWire("silverpine", fake, "Alliance", ts, "Troll Player"), troll, "CHANNEL")
assert(count("silverpine", fake) == 0 and op:GetState("silverpine").status == "neutral",
    "a capture credited to a guild the capturer is not known to belong to was believed")
-- Names no character can have, and the 1.7.1 wire without a capturer.
sync:OnReceiveOutpostState(heldWire("silverpine", "Real Guild", "Alliance", ts, "TROLL PLAYER"), "TROLL PLAYER-Forever", "CHANNEL")
sync:OnReceiveLeaderboardOutpostTenant(string.format("silverpine:Real Guild:A:%d:%d:global", ts, EPOCH), troll, "CHANNEL")
sync:OnReceiveLeaderboardOutpostCount(string.format("silverpine:Real Guild:A:1:%d:%d:global", ts, EPOCH), troll, "CHANNEL")
sync:OnReceiveOutpostCapture(string.format("silverpine:Real Guild:A:%d:global", ts), troll, "CHANNEL")
-- A routine held copy from someone who never learnt the capturer: refused, counted apart.
sync:OnReceiveOutpostState(heldWire("silverpine", "Real Guild", "Alliance", ts, nil), troll, "CHANNEL")
assert(count("silverpine", "Real Guild") == 0 and op:GetState("silverpine").status == "neutral",
    "a claim without a plausible capturer was believed")
local accepted, refused, _, noCapturer = sync:GetOutpostClaimStats()
assert(accepted == 0 and refused >= 8, "refusals are not counted: " .. tostring(refused))
assert(noCapturer >= 1 and noCapturer < refused, "held copies without a capturer are not told apart: " .. tostring(noCapturer))
print("Outpost claims: forged guild rows (LO, LOC, OP held, OC) refused from the channel, no capturer / wrong guild / impossible name refused")

-- ===== (2) the capturer himself: accepted live, idempotent, named in the table
tick()
local capper = "Capper Tester"
know(capper, "Fortress Guild")
ts = now - 30
sync:OnReceiveOutpostCapture(ocWire("badlands", "Fortress Guild", "Alliance", ts, capper), capper .. "-Forever", "CHANNEL")
local st = op:GetState("badlands")
assert(st.status == "held" and st.ownerGuild == "Fortress Guild" and st.heldCapturerName == capper,
    "the capturer's own final did not take the keep")
assert(count("badlands", "Fortress Guild") == 1, "the capture was not counted")
assert(OverlordDB.outpostTenants.badlands and OverlordDB.outpostTenants.badlands.capturer == capper,
    "the tenant row does not name the capturer")
sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", "Fortress Guild", "Alliance", ts, capper), capper .. "-Forever", "CHANNEL")
sync:OnReceiveOutpostState(heldWire("badlands", "Fortress Guild", "Alliance", ts, capper, 600), capper .. "-Forever", "CHANNEL")
assert(count("badlands", "Fortress Guild") == 1, "the same capture was counted twice")
-- Anyone may repeat an event we already hold (routine state), never add one.
tick(5)
local _, refusedBefore = sync:GetOutpostClaimStats()
sync:OnReceiveOutpostState(heldWire("badlands", "Fortress Guild", "Alliance", ts, capper, 600), "Observer Tester-Forever", "CHANNEL")
local _, refusedAfter = sync:GetOutpostClaimStats()
assert(st.status == "held" and count("badlands", "Fortress Guild") == 1 and refusedAfter == refusedBefore,
    "a known event repeated by a third party was refused")
sync:OnReceiveOutpostState(heldWire("badlands", "Fortress Guild", "Alliance", ts + 1, capper, 600), "Observer Tester-Forever", "CHANNEL")
assert(count("badlands", "Fortress Guild") == 1, "a third party added an event by changing its time")
local keeps = rowsFor("badlands")
assert(#keeps == 1 and keeps[1].capturer == capper and keeps[1].currentlyHeld, "the keep row does not name its capturer")
-- A character whose guild the ladder does not know yet cannot name one live...
tick()
local second = "Second Tester"
ts = now - 30
sync:OnReceiveOutpostState(heldWire("silverpine", "Night Guild", "Alliance", ts, second), second .. "-Forever", "CHANNEL")
assert(op:GetState("silverpine").status == "neutral" and count("silverpine", "Night Guild") == 0,
    "a capturer with no known guild named one live")
-- ... his own guild register (K / GI) makes him heard, no score needed.
lb.playerInfo[second] = { class = "", faction = "Alliance", level = 0, locale = "", guild = "Night Guild", guildAt = now, guildAuth = true }
sync:OnReceiveOutpostState(heldWire("silverpine", "Night Guild", "Alliance", ts, second), second .. "-Forever", "CHANNEL")
assert(op:GetState("silverpine").status == "held" and count("silverpine", "Night Guild") == 1,
    "a capturer with a known guild but no score was refused")
-- A known event is not known with the other faction code (the faction belongs to it).
local _, refusedBeforeFlip = sync:GetOutpostClaimStats()
sync:OnReceiveOutpostState(heldWire("silverpine", "Night Guild", "Horde", ts, second), "Observer Tester-Forever", "CHANNEL")
local _, refusedAfterFlip = sync:GetOutpostClaimStats()
assert(refusedAfterFlip == refusedBeforeFlip + 1 and op:GetState("silverpine").ownerFaction == "Alliance",
    "a known event with the other faction was believed")
-- Locally too, a capture without its capturer is not a capture.
assert(not op:CompleteCapture("aeythyr_lodge", "Night Guild", "Alliance", now, "global", true),
    "a capture without a capturer completed")
assert(op:GetState("aeythyr_lodge").status == "neutral")
print("Outpost claims: the capturer himself is believed live (OC, LO, OP held), once per event, and named in the tables")

-- ===== (3) a relayed copy is never the capturer, even under his name
tick()
Overlord.Relay = {
    IsRelayedOrigin = function() return true end, IsTargetedDispatch = function() return false end,
    IsPeer = function() return true end, IsDispatching = function() return true end,
    IsEcho = function() return false end, context = { hops = 1 },
}
ts = now - 30
sync:OnReceiveOutpostState(heldWire("aeythyr_lodge", "Fortress Guild", "Alliance", ts, capper), capper, "BETA")
sync:OnReceiveLeaderboardOutpostTenant(loWire("aeythyr_lodge", "Fortress Guild", "Alliance", ts, capper), capper, "BETA")
sync:OnReceiveOutpostCapture(ocWire("aeythyr_lodge", "Fortress Guild", "Alliance", ts, capper), capper, "BETA")
assert(op:GetState("aeythyr_lodge").status == "neutral" and count("aeythyr_lodge", "Fortress Guild") == 0,
    "a relayed copy written under the capturer's name was believed")
Overlord.Relay = nil
print("Outpost claims: a relayed origin is never the capturer")

-- ===== (4) one capture per hold time per character
tick()
ts = now - 30
sync:OnReceiveOutpostState(heldWire("silverpine", "Night Guild", "Alliance", ts, second), second .. "-Forever", "CHANNEL")
tick()
sync:OnReceiveOutpostState(heldWire("aeythyr_lodge", "Night Guild", "Alliance", ts + 100, second), second .. "-Forever", "CHANNEL")
assert(count("aeythyr_lodge", "Night Guild") == 0, "two captures 100 s apart by one character were believed")
tick(400)
sync:OnReceiveOutpostState(heldWire("aeythyr_lodge", "Night Guild", "Alliance", ts + 400, second), second .. "-Forever", "CHANNEL")
assert(count("aeythyr_lodge", "Night Guild") == 1, "a capture a hold time later was refused")
print("Outpost claims: a character cannot announce two captures within a hold time")

-- ===== (5) catch-up: only a reply we asked for, only ranked capturers of that guild
tick()
resetWorld()
local third, helper = "Third Tester", "Helper Tester-Forever"
know(third, "Fortress Guild")
ts = now - 30
sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", "Fortress Guild", "Alliance", ts, third), helper, "WHISPER")
assert(count("badlands", "Fortress Guild") == 0, "an unrequested whisper carried a capture")
assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::T"))
sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", "Fortress Guild", "Alliance", ts, third), helper, "WHISPER")
assert(count("badlands", "Fortress Guild") == 1 and OverlordDB.outpostTenants.badlands.capturer == third,
    "the reply we asked for was refused")
tick(5)
sync:OnReceiveLeaderboardOutpostCount(locWire("badlands", "Fortress Guild", "Alliance",
    { { ts - 700, third }, { ts - 1400, third }, { ts - 2100, "Nobody Tester" } }), helper, "WHISPER")
assert(count("badlands", "Fortress Guild") == 3, "the signed history of a ranked capturer was not taken: " .. count("badlands", "Fortress Guild"))
sync:OnReceiveLeaderboardOutpostCount(locWire("badlands", "Other Guild", "Alliance", { { ts - 2800, third } }), helper, "WHISPER")
assert(count("badlands", "Other Guild") == 0, "a capture credited to another guild than the capturer's was taken from a reply")
-- A guild register alone (no score row) does not make a capturer ranked.
lb.playerInfo["Ghost Tester"] = { class = "", faction = "Alliance", level = 0, locale = "", guild = "Fortress Guild", guildAt = now, guildAuth = true }
sync:OnReceiveLeaderboardOutpostTenant(loWire("aeythyr_lodge", "Fortress Guild", "Alliance", ts - 50, "Ghost Tester"), helper, "WHISPER")
assert(count("aeythyr_lodge", "Fortress Guild") == 0, "an unranked capturer was taken from a reply")
-- The live rule does not relax inside the window: a channel copy is still refused.
sync:OnReceiveLeaderboardOutpostTenant(loWire("silverpine", "Fortress Guild", "Alliance", ts - 3500, third), helper, "CHANNEL")
assert(count("silverpine", "Fortress Guild") == 0, "a channel copy was believed because its sender was asked by whisper")
tick(121)
sync:OnReceiveLeaderboardOutpostTenant(loWire("silverpine", "Fortress Guild", "Alliance", ts - 3500, third), helper, "WHISPER")
assert(count("silverpine", "Fortress Guild") == 0, "the reply window did not close")
print("Outpost claims: catch-up replies accepted from the peer we asked, by content (ranked capturer, same guild), inside the window")

-- ===== (6) the ledger converges whatever the order of arrival
local function replay(order)
    OverlordDB.outpostTenants, OverlordDB.outpostCaptureCounts = {}, {}
    for _, e in ipairs(order) do lb:RecordOutpostCapture("badlands", "Fortress Guild", "Alliance", e[1], "global", e[2]) end
    local row = lb:GetOutpostCaptureCountRow("badlands", "Fortress Guild", "global")
    local tenant = OverlordDB.outpostTenants.badlands
    return row.count .. "|" .. tostring(row.lastCapturer) .. "|" .. tenant.capturer .. "|" .. tenant.claimedAt
end
local a = replay({ { ts, third }, { ts - 700, capper }, { ts - 1400, third } })
local b = replay({ { ts - 1400, third }, { ts, third }, { ts - 700, capper } })
local c = replay({ { ts - 700, capper }, { ts - 1400, third }, { ts, third }, { ts, third } })
assert(a == b and b == c and a == "3|" .. third .. "|" .. third .. "|" .. ts, "order of arrival changed the ledger: " .. a .. " / " .. b .. " / " .. c)
print("Outpost claims: same events, same ledger, whatever the order")

-- ===== (7) replies carry the signed events (LO with capturer, LOC as ts=name)
local queue = {}
sync:AppendLeaderboardOutpostToSrQueue(queue)
assert(#queue == 1 and queue[1].type == "LO" and queue[1].data:find(":" .. third .. "$"), "the tenant reply does not name the capturer")
local realAfter = C_Timer.After
C_Timer.After = function(_, fn) fn() end
lb:EnsureOutpostLedgerPrepared(true)
assert(lb:EnsureOutpostLedgerPrepared(true) == true, "the ledger snapshot was not built")
C_Timer.After = realAfter
queue = {}
sync:AppendLeaderboardOutpostCountToSrQueue(queue, 0, false)
assert(#queue == 1 and queue[1].type == "LOC", "one LOC packet expected, got " .. #queue)
local events = 0
for _ in queue[1].data:gmatch("%d+=[^,]+") do events = events + 1 end
assert(events == 3 and queue[1].data:find(tostring(ts) .. "=" .. third, 1, true), "LOC does not list the signed events: " .. queue[1].data)
-- A fresh client that asked this peer takes the whole row from that one packet.
local packet = queue[1].data
resetWorld()
tick(5)
assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
sync:OnReceiveLeaderboardOutpostCount(packet, helper, "WHISPER")
assert(count("badlands", "Fortress Guild") == 3, "the history packet was not taken by the client that asked")
print("Outpost claims: SR replies carry the capturer of every event")

-- ===== (8) saved rows of the release week are dropped once (none names its capturer)
local cutoff = lb.OUTPOST_CLAIM_MIN_TS
local oldState = { status = "held", ownerGuild = fake, ownerFaction = "Alliance", claimedAt = cutoff - 3600,
    updatedAt = cutoff - 3600, heldCapturerName = "Fake Capper", holdTimeRequired = 300, pool = "global" }
OverlordDB.outposts.silverpine = oldState
OverlordDB.outpostTenants = { silverpine = { guild = fake, guildKey = fake:lower(), faction = "Alliance", claimedAt = cutoff - 3600, pool = "global" },
    badlands = OverlordDB.outpostTenants.badlands }
OverlordDB.outpostCaptureCounts["silverpine:global:" .. fake:lower()] = { siteKey = "silverpine", guild = fake, guildKey = fake:lower(),
    faction = "Alliance", count = 7, events = { [tostring(cutoff - 3600)] = true }, locAnchors = { ["7"] = cutoff - 3600 }, pool = "global" }
OverlordDB.worldsByPool = { pve = { epoch = EPOCH, outposts = { badlands = { status = "held", ownerGuild = fake, ownerFaction = "Horde", claimedAt = cutoff - 10, updatedAt = cutoff - 10 } },
    outpostTenants = { badlands = { guild = fake, faction = "Horde", claimedAt = cutoff - 10, pool = "pve" } },
    outpostCaptureCounts = { ["badlands:pve:" .. fake:lower()] = { siteKey = "badlands", guild = fake, count = 2, events = { [tostring(cutoff - 10)] = true } } } } }
OverlordDB.outpostCapturerLedgerVersion = nil
assert(lb:EnsureOutpostCapturerLedger() == true, "the one-shot purge did not run")
assert(OverlordDB.outposts.silverpine.status == "neutral" and (OverlordDB.outposts.silverpine.ownerGuild or "") == ""
    and OverlordDB.outposts.silverpine.heldCapturerName == nil, "a held state of the release week survived")
assert(OverlordDB.outpostTenants.silverpine == nil and OverlordDB.outpostCaptureCounts["silverpine:global:" .. fake:lower()] == nil,
    "unsigned rows survived the purge")
assert(OverlordDB.outpostTenants.badlands and OverlordDB.outpostTenants.badlands.capturer == third
    and count("badlands", "Fortress Guild") == 3, "signed rows were purged")
local parked = OverlordDB.worldsByPool.pve
assert(parked.outposts.badlands.status == "neutral" and next(parked.outpostTenants) == nil and next(parked.outpostCaptureCounts) == nil,
    "the parked world kept its unsigned rows")
assert(OverlordDB.outpostCapturerLedgerVersion == 1 and lb:EnsureOutpostCapturerLedger() == false, "the purge is not one-shot")
-- A state of an older week is not touched (the fixture itself is weeks before the cut-off).
OverlordDB.outposts.badlands = { status = "held", ownerGuild = "Fortress Guild", ownerFaction = "Alliance", claimedAt = ts, updatedAt = ts, heldCapturerName = third }
OverlordDB.outpostCapturerLedgerVersion = nil
lb:EnsureOutpostCapturerLedger()
assert(OverlordDB.outposts.badlands.status == "held", "a state outside the release week was purged")
OverlordDB.worldsByPool = nil
-- On the wire, a claim of the release week is refused by everyone alike.
know("Fourth Tester", "Fortress Guild")
local ok, why = sync:AuthorizeOutpostClaim("silverpine", "Fortress Guild", "Alliance", cutoff - 10, "Fourth Tester", "Fourth Tester-Forever", "CHANNEL", "global")
assert(ok == false and why == "stale", "a release-week claim was believed: " .. tostring(why))
ok, why = sync:AuthorizeOutpostClaim("silverpine", "Fortress Guild", "Alliance", now - 10, "Fourth Tester", "Fourth Tester-Forever", "CHANNEL", "global")
assert(ok == true and why == "owner", "a claim from before the release week was refused: " .. tostring(why))
print("Outpost claims: release-week rows and states purged once, old claims refused on the wire")

-- ===== (9) a stale enemy assault is probed a few times, not forever
resetWorld()
local stale = op:GetState("silverpine")
stale.status, stale.ownerGuild, stale.ownerFaction = "in_progress", "Horde Guild", "Horde"
stale.holdTimeElapsed, stale.holdTimeRequired, stale.updatedAt, stale.pool = 10, 300, now - 1000, "global"
local polls = 0
local realPoll = sync.PollIfStaleObserverOutpost
sync.PollIfStaleObserverOutpost = function() polls = polls + 1; return true end
for _ = 1, 12 do op:TickMaintenance(); tick(30) end
assert(polls == 2, "a stale assault was probed " .. polls .. " times")
stale.updatedAt = now
op:TickMaintenance()
stale.updatedAt = now - 1000
tick(30)
op:TickMaintenance()
assert(polls == 2, "a heartbeat of the same assault re-armed the probes")
sync.PollIfStaleObserverOutpost = realPoll
print("Outpost claims: stale assault probes bounded to two per episode")
-- ===== (10) the time of a capture is its identity, even from a clock running ahead
resetWorld()
tick()
local fast = "Fast Tester"
know(fast, "Fortress Guild")
ts = now + 30
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Fortress Guild", "Alliance", ts, fast), fast .. "-Forever", "CHANNEL")
sync:OnReceiveLeaderboardOutpostTenant(loWire("silverpine", "Fortress Guild", "Alliance", ts, fast), fast .. "-Forever", "CHANNEL")
tick(11)
sync:OnReceiveOutpostState(heldWire("silverpine", "Fortress Guild", "Alliance", ts, fast), fast .. "-Forever", "CHANNEL")
tick(11)
assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
sync:OnReceiveLeaderboardOutpostCount(locWire("silverpine", "Fortress Guild", "Alliance", { { ts, fast } }), helper, "WHISPER")
local fastRow = lb:GetOutpostCaptureCountRow("silverpine", "Fortress Guild", "global")
assert(fastRow and fastRow.count == 1 and fastRow.events[tostring(ts)] == fast,
    "a capture dated 30 s ahead was split or re-dated: " .. tostring(fastRow and fastRow.count))
assert(OverlordDB.outpostTenants.silverpine.claimedAt == ts, "the claim time was rewritten to the local clock")
assert(op:GetState("silverpine").claimedAt <= now + 5 and op:GetState("silverpine").claimedAt < ts,
    "the map ran ahead of the clock: " .. tostring(op:GetState("silverpine").claimedAt - now))
assert(sync:AuthorizeOutpostClaim("silverpine", "Fortress Guild", "Alliance", now + 301, fast, fast .. "-Forever", "CHANNEL", "global") == false,
    "a claim beyond the clock skew was believed")
print("Outpost claims: the written time is the event, never the local clock")

-- ===== (11) the pace follows the shortest contract (gold reduction)
tick()
local gold = "Gold Tester"
know(gold, "Gold Guild")
ts = now - 300
sync:OnReceiveOutpostState(heldWire("badlands", "Gold Guild", "Alliance", ts, gold, 600), gold .. "-Forever", "CHANNEL")
sync:OnReceiveOutpostState(heldWire("silverpine", "Gold Guild", "Alliance", ts + 100, gold), gold .. "-Forever", "CHANNEL")
assert(count("silverpine", "Gold Guild") == 0, "two captures 100 s apart were believed")
sync:OnReceiveOutpostState(heldWire("silverpine", "Gold Guild", "Alliance", ts + 250, gold), gold .. "-Forever", "CHANNEL")
assert(count("silverpine", "Gold Guild") == 1, "a capture at the reduced contract (240 s) was refused")
print("Outpost claims: pace measured on the shortest contract")

-- ===== (12) the faction the transport proves, and the one the ladder knows
local okf, whyf = sync:AuthorizeOutpostClaim("aeythyr_lodge", "Horde Guild", "Horde", now - 10, "Horde Tester", "Horde Tester-Forever", "CHANNEL", "global")
assert(okf == false and whyf == "owner-faction", "a channel sender claimed a capture of the other faction: " .. tostring(whyf))
know("Red Tester", "Red Guild")
lb.playerInfo["Red Tester"].faction = "Horde"
okf, whyf = sync:AuthorizeOutpostClaim("aeythyr_lodge", "Red Guild", "Alliance", now - 10, "Red Tester", "Red Tester-Forever", "CHANNEL", "global")
assert(okf == false and whyf == "capturer-faction", "a Horde capturer was credited to an Alliance capture: " .. tostring(whyf))
print("Outpost claims: faction checked against the transport and the ladder")

-- ===== (13) defenders are warned even when the assailant does not know the tenant
resetWorld()
tick()
Overlord.L.OUTPOST_DEFENDER_UNDER_ATTACK = "%s: UNDER ATTACK (%s)"
Overlord.L.OUTPOST_DEFENDER_UNDER_ATTACK_BY = "%s: UNDER ATTACK by %s (%s)"
assert(op:CompleteCapture("silverpine", guild, "Alliance", now - 100, "global", true, capper), "fixture capture refused")
local warned = 0
Overlord.PrintNotification = function(_, text) if type(text) == "string" and text:find("UNDER ATTACK", 1, true) then warned = warned + 1 end end
-- 2.0.4: the red line mid-screen for our guild's site (silent), counted apart from chat.
local savedRaidWarning, onScreen = Overlord.PrintRaidWarning, 0
Overlord.PrintRaidWarning = function(_, _, silent) if silent then onScreen = onScreen + 1 end end
-- (2.3.0: past half the capture, 160 of 300 s, so the warning is due at once.)
sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:160:Horde Guild:H:0:0:%d:300:global:0:::0:0:Horde Attacker", now), "Horde Attacker-Forever", "CHANNEL")
assert(warned == 1, "an assault naming no previous tenant did not warn the defenders: " .. warned)
assert(onScreen == 1, "our guild's outpost under attack showed no silent red line mid-screen")
Overlord.PrintRaidWarning = savedRaidWarning
Overlord.PrintNotification = function() end
print("Outpost claims: defender alert without the previous tenant in the assault")

-- ===== (14) a reply we asked for has a budget of events
resetWorld()
tick()
know(third, "Fortress Guild")
assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
local base = now - 60
for packet = 0, 80 do
    local events = {}
    -- Spaced by the keep contract (the pace by content applies to replies too).
    for i = 1, 6 do events[#events + 1] = { base - (packet * 6 + i) * 540, third } end
    sync:OnReceiveLeaderboardOutpostCount(locWire("badlands", "Fortress Guild", "Alliance", events), helper, "WHISPER")
end
assert(count("badlands", "Fortress Guild") == 480, "the reply budget was not applied: " .. count("badlands", "Fortress Guild"))
-- Another request right away extends the window but does not refill the budget...
assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
sync:OnReceiveLeaderboardOutpostCount(locWire("badlands", "Fortress Guild", "Alliance", { { base - 490 * 540, third } }), helper, "WHISPER")
assert(count("badlands", "Fortress Guild") == 480, "a second request refilled the budget at once")
-- ... a minute later it does.
tick(61)
assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
sync:OnReceiveLeaderboardOutpostCount(locWire("badlands", "Fortress Guild", "Alliance", { { base - 491 * 540, third } }), helper, "WHISPER")
assert(count("badlands", "Fortress Guild") == 481, "the budget was not refilled after a minute")
print("Outpost claims: at most 480 events judged per reply window")

-- ===== (14b) a claim refused because the ranking did not know its capturer: once it does,
-- the generation read by the map difference pace moves (2.0.2)
do
    local stranger = "Stranger Tester"
    local before = sync:GetLearnedCapturerGeneration()
    tick(61)
    assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::T"))
    local okU, whyU = sync:AuthorizeOutpostClaim("wetlands", "Marsh Guild", "Alliance", now - 4000, stranger, helper, "WHISPER", "global")
    assert(okU == false and whyU == "catch-up-unknown", "not refused as unknown: " .. tostring(whyU))
    tick(21)
    assert(sync:GetLearnedCapturerGeneration() == before, "the generation moved before the ranking learnt him")
    know(stranger, "Other Guild")
    tick(21)
    assert(sync:GetLearnedCapturerGeneration() == before, "learnt under another guild, the claim is still refused")
    know(stranger, "Marsh Guild")
    tick(21)
    assert(sync:GetLearnedCapturerGeneration() == before + 1, "the ranking learnt him and nothing moved")
    tick(21)
    assert(sync:GetLearnedCapturerGeneration() == before + 1, "the same capturer counted twice")
    lb.kills[stranger], lb.playerInfo[stranger] = nil, nil
    -- A capturer never learnt is forgotten after 30 min: learnt later, nothing moves.
    local ghost = "Ghost Tester"
    tick(61)
    assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::T"))
    sync:AuthorizeOutpostClaim("wetlands", "Marsh Guild", "Alliance", now - 3000, ghost, helper, "WHISPER", "global")
    tick(1801)
    assert(sync:GetLearnedCapturerGeneration() == before + 1, "the generation moved for a capturer never learnt")
    know(ghost, "Marsh Guild")
    tick(21)
    assert(sync:GetLearnedCapturerGeneration() == before + 1, "a capturer forgotten after 30 min still counted")
    lb.kills[ghost], lb.playerInfo[ghost] = nil, nil
end
print("Outpost claims: a capturer the ranking learns makes refused claims worth asking again")

-- ===== (15) long histories are served in slices, whole rows never starve
resetWorld()
tick()
for i = 1, 20 do lb:RecordOutpostCapture("badlands", "Fortress Guild", "Alliance", base - i * 600, "global", third) end -- (2.8.3: separate takes, more than the keep gap apart)
lb:RecordOutpostCapture("silverpine", "Night Guild", "Alliance", base - 50, "global", second)
C_Timer.After = function(_, fn) fn() end
lb:EnsureOutpostLedgerPrepared(true)
assert(lb:EnsureOutpostLedgerPrepared(true) == true)
C_Timer.After = realAfter
local seen = {}
for _, nonce in ipairs({ 0, 16, 32 }) do
    queue = {}
    sync:AppendLeaderboardOutpostCountToSrQueue(queue, nonce, true)
    local badlandsPackets = 0
    for _, item in ipairs(queue) do
        if item.data:find("^badlands:") then
            badlandsPackets = badlandsPackets + 1
            for eventTs in item.data:gmatch("(%d+)=") do seen[eventTs] = true end
        end
    end
    assert(badlandsPackets == 3, "a long row took " .. badlandsPackets .. " packets of one reply")
    assert(#queue == 4, "the other row was starved: " .. #queue)
end
local covered = 0
for _ in pairs(seen) do covered = covered + 1 end
assert(covered == 20, "successive replies did not cover the whole history: " .. covered)
print("Outpost claims: long histories sliced across replies")

-- ===== (16) a stale assault pulls one direct neighbour of the other faction first
local requests = {}
local realSendSync = sync.SendSyncRequest
sync.SendSyncRequest = function(_, opts) requests[#requests + 1] = opts; return true end
local realPeerFaction = sync.GetBetaPeerFaction
sync.GetBetaPeerFaction = function(_, name) return name == "Enemy Peer" and "Horde" or "Alliance" end
Overlord.Relay = { GetDirectPeers = function() return { "Ally Peer", "Enemy Peer" } end,
    IsRelayedOrigin = function() return false end, IsTargetedDispatch = function() return false end,
    IsPeer = function() return false end, IsDispatching = function() return false end, IsEcho = function() return false end }
tick(100)
assert(sync:PollIfStaleObserverOutpost(999, true) == true, "the probe was not sent")
assert(#requests == 1 and requests[1].betaTarget == "Enemy Peer",
    "the stale probe did not pull the enemy neighbour alone (no broadcast herd)")
-- A pull the relay refuses is not a spent probe (and is not replaced by a broadcast).
sync.SendSyncRequest = function(_, opts) requests[#requests + 1] = opts; return false end
requests = {}
tick(100)
assert(sync:PollIfStaleObserverOutpost(999, true) == false and #requests == 1 and requests[1].betaTarget,
    "a refused stale pull counted as a probe or fell back to a broadcast")
sync.SendSyncRequest = function(_, opts) requests[#requests + 1] = opts; return true end
-- 1.8.2: a client from before 1.7.0 is never asked (update required): the pull goes
-- to the updated neighbour, here of our own side.
Overlord.Relay.IsOutdatedMapPeer = function(_, name) return name == "Enemy Peer" end
requests = {}
tick(100)
assert(sync:PollIfStaleObserverOutpost(999, true) == true and #requests == 1 and requests[1].betaTarget == "Ally Peer",
    "the stale probe pulled a client from before 1.7.0")
-- 2.0.3: every direct neighbour outside the map exchange: no pull, and no channel
-- request either (their maps would all be refused).
Overlord.Relay.IsOutdatedMapPeer = function() return true end
requests = {}
tick(100)
assert(sync:PollIfStaleObserverOutpost(999, true) == false and #requests == 0,
    "the stale probe fell back to a channel request although every neighbour was outdated")
Overlord.Relay.IsOutdatedMapPeer = nil
-- Without any direct neighbour, the broadcast request is the fallback.
Overlord.Relay.GetDirectPeers = function() return {} end
requests = {}
tick(100)
assert(sync:PollIfStaleObserverOutpost(999, true) == true and #requests == 1 and requests[1].criticalChannel,
    "without a neighbour the stale probe sent no broadcast")
-- Callers without a pull (defence check, login snapshot) keep the broadcast.
requests = {}
tick(100)
assert(sync:PollIfStaleObserverOutpost(999) == true and #requests == 1 and requests[1].criticalChannel,
    "a probe without a pull lost its broadcast")
Overlord.Relay = nil
sync.SendSyncRequest, sync.GetBetaPeerFaction = realSendSync, realPeerFaction
print("Outpost claims: a stale assault probe pulls a direct neighbour, broadcast only without one")

-- ===== (17) the weekly reset rebuilds the LOC snapshot; a waiting site keeps the periodic pull
lb._outpostLedgerDirty = false
op:ResetOutpostsForCampaign()
assert(lb._outpostLedgerDirty == true, "the weekly reset left the past week in the LOC snapshot")
assert(not op:HasStateAwaitingNetwork(), "a fresh world waits for the network")
local waiting = op:GetState("silverpine")
waiting.status, waiting.ownerGuild, waiting.ownerFaction, waiting.updatedAt = "in_progress", "Horde Guild", "Horde", now
assert(not op:HasStateAwaitingNetwork(), "an observed assault keeps the periodic pull (its end is probed)")
waiting.status, waiting.ownerGuild, waiting.ownerFaction, waiting._loginSyncUnconfirmed = "held", "Horde Guild", "Horde", true
assert(op:HasStateAwaitingNetwork(), "a held site waiting for its snapshot does not keep the periodic pull")
waiting._loginSyncUnconfirmed = nil
print("Outpost claims: weekly reset and periodic pull keep the ledger fresh")

-- ===== (18) the outpost history round is confirmed by an accepted row only
resetWorld()
tick()
function GetChannelName() return 5 end
function securecall(fn, ...) return fn(...) end
function sync:GetChannelId() return 5 end
local acks = 0
sync.NoteOutpostHistoryDelivery = function() acks = acks + 1; return true end
lb.playerInfo["Ghost Tester"] = { class = "", faction = "Alliance", level = 0, locale = "", guild = "Fortress Guild", guildAt = now, guildAuth = true }
assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
sync:OnAddonMessage("OverlordF", "LO:" .. loWire("badlands", "Fortress Guild", "Alliance", now - 30, "Ghost Tester"), "WHISPER", helper)
assert(acks == 0, "a refused history row confirmed the round")
sync:OnAddonMessage("OverlordF", "LO:" .. loWire("badlands", "Fortress Guild", "Alliance", now - 30, third), "WHISPER", helper)
assert(acks == 1 and count("badlands", "Fortress Guild") == 1, "an accepted history row did not confirm the round: " .. acks)
sync.NoteOutpostHistoryDelivery = nil
print("Outpost claims: history round confirmed by accepted rows only")
-- ===== (19) a character announces at most a game hour of captures, backdated or not
tick()
local budgetAccepted = 0
know("Budget Tester", "Budget Guild")
for i = 0, 24 do
    local okb = sync:AuthorizeOutpostClaim("silverpine", "Budget Guild", "Alliance", now - 10 - i * 300, "Budget Tester", "Budget Tester-Forever", "CHANNEL", "global")
    if okb then budgetAccepted = budgetAccepted + 1 end
end
assert(budgetAccepted == 16, "backdated claims escaped the hourly budget: " .. budgetAccepted)
print("Outpost claims: hourly budget per character holds against backdated claims")
-- ===== (20) the ledger itself is bounded (rows of invented guilds)
resetWorld()
lb:ResetOutpostLedgerCounters()
local created = 0
for i = 1, 4100 do
    if lb:RecordOutpostCapture("badlands", "Guild " .. i, "Alliance", now - 50000 - i, "global", third) then created = created + 1 end
end
assert(created == 4096, "the ledger accepted " .. created .. " rows")
assert(lb:RecordOutpostCapture("badlands", "Guild 1", "Alliance", now - 100, "global", third), "an existing row refused a new event")
resetWorld()
lb:ResetOutpostLedgerCounters()
print("Outpost claims: ledger rows bounded")
-- ===== (21) one spelling of the capturer everywhere (map and ledger agree)
resetWorld()
tick()
ts = now - 30
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Fortress Guild", "Alliance", ts, capper .. "-Forever"), capper .. "-Forever", "CHANNEL")
local spelled = lb:GetOutpostCaptureCountRow("silverpine", "Fortress Guild", "global")
assert(spelled and spelled.count == 1 and spelled.events[tostring(ts)] == capper, "the realm suffix reached the ledger")
assert(op:GetState("silverpine").heldCapturerName == capper, "the realm suffix reached the map")
assert(OverlordDB.outpostTenants.silverpine.capturer == capper, "the realm suffix reached the tenant")
-- A time that is not a number is not a capture, even from the capturer.
sync:OnReceiveOutpostCapture("silverpine:Fortress Guild:A:nan:global:" .. capper, capper .. "-Forever", "CHANNEL")
assert(spelled.count == 1 and op:GetState("silverpine").claimedAt == ts, "a NaN time was believed")
print("Outpost claims: capturer spelled the same in map, tenant and ledger")
-- ===== (22) one character, one second: a burst over several sites or guilds is one capture
resetWorld()
tick()
local burst = "Burst Tester"
know(burst, "Burst Guild")
ts = now - 30
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Burst Guild", "Alliance", ts, burst), burst .. "-Forever", "CHANNEL")
sync:OnReceiveOutpostCapture(ocWire("badlands", "Burst Guild", "Alliance", ts, burst), burst .. "-Forever", "CHANNEL")
sync:OnReceiveOutpostCapture(ocWire("aeythyr_lodge", "Burst Guild", "Alliance", ts, burst), burst .. "-Forever", "CHANNEL")
assert(count("silverpine", "Burst Guild") + count("badlands", "Burst Guild") + count("aeythyr_lodge", "Burst Guild") == 1,
    "a same-second burst over several sites was counted")
sync:OnReceiveOutpostState(heldWire("badlands", "Other Guild", "Alliance", ts, burst, 600), burst .. "-Forever", "CHANNEL")
assert(count("badlands", "Other Guild") == 0, "a same-second claim for another guild was believed")
print("Outpost claims: one second, one capture, whatever the site or the guild")

-- ===== (23) a reply we asked for obeys the pace by content too
resetWorld()
tick()
assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
sync:OnReceiveLeaderboardOutpostCount(locWire("badlands", "Fortress Guild", "Alliance",
    { { ts, third }, { ts - 10, third }, { ts - 20, third }, { ts - 30, third }, { ts - 40, third }, { ts - 50, third } }), helper, "WHISPER")
assert(count("badlands", "Fortress Guild") == 1, "six captures 10 s apart were taken from a reply: " .. count("badlands", "Fortress Guild"))
tick(5)
sync:OnReceiveLeaderboardOutpostCount(locWire("badlands", "Fortress Guild", "Alliance",
    { { ts - 600, third }, { ts - 1200, third }, { ts - 1800, third } }), helper, "WHISPER")
assert(count("badlands", "Fortress Guild") == 4, "captures a keep contract apart were refused: " .. count("badlands", "Fortress Guild"))
-- The budget of a window refills at most once a minute, not on every request.
local peerRow = nil
assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
print("Outpost claims: catch-up replies paced by content")

-- ===== (24) a release never erases a tenant; an assault keeps the tenant we know
resetWorld()
tick(300) -- the capturer of the previous scenarios is paced
know("Horde Attacker", "Horde Guild")
lb.playerInfo["Horde Attacker"].faction = "Horde"
ts = now - 60
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Fortress Guild", "Alliance", ts, capper), capper .. "-Forever", "CHANNEL")
local held = op:GetState("silverpine")
assert(held.status == "held" and held.ownerGuild == "Fortress Guild", "fixture capture refused")
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:neutral:0:::0:0:%d:300:global:0", now), "Troll Player-Forever", "CHANNEL")
assert(held.status == "held" and held.ownerGuild == "Fortress Guild", "a forged release erased a tenant")
-- An enemy assault that names no tenant keeps ours; its abandon gives the site back.
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:10:Horde Guild:H:0:0:%d:300:global:0:::0:0:Horde Attacker", now), "Horde Attacker-Forever", "CHANNEL")
assert(held.status == "in_progress" and held.previousOwnerGuild == "Fortress Guild" and held.previousClaimedAt == ts,
    "the assault lost the tenant we knew")
assert(select(1, op:GetOutpostDisplayTenant(held, "silverpine")) == "Fortress Guild", "the table lost the tenant during the assault")
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:neutral:0:::0:0:%d:300:global:0", now), "Horde Attacker-Forever", "CHANNEL")
assert(held.status == "held" and held.ownerGuild == "Fortress Guild" and held.claimedAt == ts and held.heldCapturerName == capper,
    "an abandoned assault did not give the site back to its tenant")
-- The assailant putting the tenant back himself (a held state we cannot authorize) is accepted the same way.
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:10:Horde Guild:H:0:0:%d:300:global:0:::0:0:Horde Attacker", now), "Horde Attacker-Forever", "CHANNEL")
tick(5)
sync:OnReceiveOutpostState(heldWire("silverpine", "Fortress Guild", "Alliance", ts, capper, nil, now), "Horde Attacker-Forever", "CHANNEL")
assert(held.status == "held" and held.ownerGuild == "Fortress Guild" and held.claimedAt == ts, "the restored tenant was refused")
-- A stale copy of the tenant (older than the assault we hold) never cancels an assault.
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:10:Horde Guild:H:0:0:%d:300:global:0:::0:0:Horde Attacker", now), "Horde Attacker-Forever", "CHANNEL")
tick(5)
sync:OnReceiveOutpostState(heldWire("silverpine", "Fortress Guild", "Alliance", ts, capper, nil, ts), "Any Peer-Forever", "CHANNEL")
assert(held.status == "in_progress", "a stale copy of the tenant cancelled the assault")
-- A stranger cannot end a live assault, with a fresh release or a fresh copy of the tenant...
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:neutral:0:::0:0:%d:300:global:0", now), "Troll Player-Forever", "CHANNEL")
assert(held.status == "in_progress", "a stranger hid a live assault with a release")
tick(5)
sync:OnReceiveOutpostState(heldWire("silverpine", "Fortress Guild", "Alliance", ts, capper, nil, now), "Troll Player-Forever", "CHANNEL")
assert(held.status == "in_progress", "a stranger hid a live assault with a copy of the tenant")
-- ... but once the assault went quiet, anyone may put the tenant we knew back.
tick(400)
sync:OnReceiveOutpostState(heldWire("silverpine", "Fortress Guild", "Alliance", ts, capper, nil, now), "Any Peer-Forever", "CHANNEL")
assert(held.status == "held" and held.ownerGuild == "Fortress Guild", "a quiet assault kept the tenant away")
-- On a neutral site, an assault may not invent a previous tenant.
resetWorld()
tick(5)
sync:OnReceiveOutpostState(string.format("v1:badlands:in_progress:10:Horde Guild:H:0:0:%d:600:global:0:%s:A:%d:0:Horde Attacker", now, fake, now - 500),
    "Horde Attacker-Forever", "CHANNEL")
local invented = op:GetState("badlands")
assert(invented.status == "in_progress" and (invented.previousOwnerGuild or "") == "", "an assault invented a previous tenant")
assert(#rowsFor("badlands") == 0, "the invented tenant is listed")
print("Outpost claims: releases and assaults never erase or invent a tenant")

-- ===== (25) an event keeps its first capturer
resetWorld()
tick(300) -- the capturer of the previous scenarios is paced
ts = now - 60
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Fortress Guild", "Alliance", ts, capper), capper .. "-Forever", "CHANNEL")
-- (2.8.3) A take keeps one signature, the same on every client whatever the order of
-- arrival: in the same second the smaller name. A larger one never renames it...
know("Zzz Late", "Fortress Guild")
tick(5)
sync:OnReceiveOutpostState(heldWire("silverpine", "Fortress Guild", "Alliance", ts, "Zzz Late"), "Zzz Late-Forever", "CHANNEL")
assert(op:GetState("silverpine").heldCapturerName == capper and OverlordDB.outpostTenants.silverpine.capturer == capper
    and lb:GetOutpostCaptureCountRow("silverpine", "Fortress Guild", "global").events[tostring(ts)] == capper,
    "a capture was re-attributed to a larger name")
-- ... a smaller one does, on the ledger, the tenant and the map alike, and the count stays one.
know("Aaa Mate", "Fortress Guild")
tick(5)
sync:OnReceiveOutpostState(heldWire("silverpine", "Fortress Guild", "Alliance", ts, "Aaa Mate"), "Aaa Mate-Forever", "CHANNEL")
local takeRow = lb:GetOutpostCaptureCountRow("silverpine", "Fortress Guild", "global")
assert(op:GetState("silverpine").heldCapturerName == "Aaa Mate" and OverlordDB.outpostTenants.silverpine.capturer == "Aaa Mate"
    and takeRow.events[tostring(ts)] == "Aaa Mate" and takeRow.count == 1,
    "the same take kept a capturer that depends on the order of arrival")
print("Outpost claims: a take keeps one capturer, the same whatever the order")

-- ===== (26) a claim ahead of the clock never pins the map in the future
resetWorld()
tick()
ts = now + 29
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Fortress Guild", "Alliance", ts, fast), fast .. "-Forever", "CHANNEL")
local ahead = op:GetState("silverpine")
assert(count("silverpine", "Fortress Guild") == 1 and ahead.status == "held" and ahead.claimedAt <= now + 5,
    "the map was pinned ahead: " .. tostring(ahead.claimedAt - now))
sync:OnReceiveOutpostCapture(ocWire("badlands", "Fortress Guild", "Alliance", now + 31, fast), fast .. "-Forever", "CHANNEL")
assert(count("badlands", "Fortress Guild") == 0, "a claim further ahead than the shared clock allows was believed")
print("Outpost claims: map time bounded by the clock")

-- ===== (27) a capture the ledger knows but the map lacks is taken on the periodic round
-- (2.5.3: from the ledger itself, without a pull)
resetWorld()
tick()
lb:RecordOutpostCapture("badlands", "Fortress Guild", "Alliance", now - 100, "global", third)
assert(not op:HasStateAwaitingNetwork(), "a tenant the ledger holds still asked for the map")
local fromLedger = op:GetState("badlands")
assert(fromLedger.status == "held" and fromLedger.ownerGuild == "Fortress Guild" and fromLedger.heldCapturerName == third,
    "the map did not take its own ledger's tenant: " .. tostring(fromLedger.status))
sync:OnReceiveOutpostState(heldWire("badlands", "Fortress Guild", "Alliance", now - 100, third, 600), "Any Peer-Forever", "CHANNEL")
assert(op:GetState("badlands").status == "held", "the known held state was lost to its own heartbeat")
assert(not op:HasStateAwaitingNetwork(), "the map caught up but the pull goes on")
print("Outpost claims: the map follows the ledger on the periodic round")

-- ===== (28) probes are re-armed by another assault, not by a heartbeat
resetWorld()
tick()
local probeSite = op:GetState("silverpine")
probeSite.status, probeSite.ownerGuild, probeSite.ownerFaction = "in_progress", "Horde Guild", "Horde"
probeSite.holdTimeElapsed, probeSite.holdTimeRequired, probeSite.updatedAt, probeSite.pool = 10, 300, now - 1000, "global"
local probeCalls, probePulls = 0, 0
local realProbe = sync.PollIfStaleObserverOutpost
sync.PollIfStaleObserverOutpost = function(_, _, withPull) probeCalls = probeCalls + 1; if withPull then probePulls = probePulls + 1 end; return true end
for _ = 1, 8 do op:TickMaintenance(); tick(30) end
assert(probeCalls == 2 and probePulls == 2, "probes " .. probeCalls .. ", pulls " .. probePulls)
probeSite.updatedAt = now
op:TickMaintenance()
probeSite.updatedAt = now - 1000
tick(30)
op:TickMaintenance()
assert(probeCalls == 2, "a heartbeat of the same assault re-armed the probes")
probeSite.ownerGuild = "Other Horde Guild"
op:TickMaintenance()
assert(probeCalls == 3, "a new assault did not re-arm the probes")
sync.PollIfStaleObserverOutpost = realProbe
print("Outpost claims: probes re-armed by a new assault only")

-- ===== (29) names no guild can have, on every state
resetWorld()
tick()
local _, refusedBeforeGuild = sync:GetOutpostClaimStats()
sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:10:X\n[GM] hi:H:0:0:%d:300:global:0:::0:0:Horde Attacker", now), "Horde Attacker-Forever", "CHANNEL")
assert(not (op:GetState("silverpine").ownerGuild or ""):find("\n"), "a line break reached the assault guild")
sync:OnReceiveLeaderboardOutpostTenant(loWire("silverpine", "Real\226\128\139Guild", "Alliance", now - 30, "Troll Player"), troll, "CHANNEL")
assert(count("silverpine", "Real\226\128\139Guild") == 0, "a look-alike guild name with an invisible character was believed")
assert(sync.IsValidGuildSyncToken and not sync:IsValidGuildSyncToken("Real\226\128\139Guild")
    and not sync:IsValidGuildSyncToken("Real\226\128\131Guild") and not sync:IsValidGuildSyncToken("Real Guild\194\160")
    and not sync:IsValidGuildSyncToken("Real\227\128\128Guild") and sync:IsValidGuildSyncToken("Real Guild"),
    "invisible characters pass the guild token")
local okf2, whyf2 = sync:AuthorizeOutpostClaim("silverpine", "Night Guild", "Alliance", now - 30, second, second .. "-Forever", "PARTY", "global")
assert(okf2 == false and whyf2 == "owner-faction", "a sender whose faction nothing proves was believed: " .. tostring(whyf2))
print("Outpost claims: guild names validated on every state, unproven factions refused")

-- ===== (30) the history round is confirmed with its freshness
resetWorld()
tick()
local freshSeen = {}
sync.NoteOutpostHistoryDelivery = function(_, _, fresh) freshSeen[#freshSeen + 1] = fresh == true end
assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", "Fortress Guild", "Alliance", now - 30, third), helper, "WHISPER")
tick(13)
sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", "Fortress Guild", "Alliance", now - 43, third), helper, "WHISPER")
assert(#freshSeen == 2 and freshSeen[1] == true and freshSeen[2] == false, "freshness of the history reply not reported")
sync.NoteOutpostHistoryDelivery = nil
print("Outpost claims: history round confirmed with its freshness")
-- ===== (31) keep then outpost 300 s later is honest, in both orders of arrival
resetWorld()
tick()
local pairOne, pairTwo = "Pair Tester", "Pair Two"
know(pairOne, "Pair Guild")
know(pairTwo, "Pair Guild")
ts = now - 600
sync:OnReceiveOutpostCapture(ocWire("badlands", "Pair Guild", "Alliance", ts, pairOne), pairOne .. "-Forever", "CHANNEL")
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Pair Guild", "Alliance", ts + 300, pairOne), pairOne .. "-Forever", "CHANNEL")
assert(count("badlands", "Pair Guild") == 1 and count("silverpine", "Pair Guild") == 1, "keep then outpost 300 s later refused live")
resetWorld()
tick(5)
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Pair Guild", "Alliance", ts + 300, pairTwo), pairTwo .. "-Forever", "CHANNEL")
sync:OnReceiveOutpostCapture(ocWire("badlands", "Pair Guild", "Alliance", ts, pairTwo), pairTwo .. "-Forever", "CHANNEL")
assert(count("badlands", "Pair Guild") == 1 and count("silverpine", "Pair Guild") == 1,
    "keep then outpost refused when the outpost arrived first: " .. count("badlands", "Pair Guild") .. "/" .. count("silverpine", "Pair Guild"))
-- The same pair as a reply (newest first) to a client that asked.
resetWorld()
tick(5)
assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
sync:OnReceiveLeaderboardOutpostTenant(loWire("silverpine", "Pair Guild", "Alliance", ts + 300, pairOne), helper, "WHISPER")
sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", "Pair Guild", "Alliance", ts, pairOne), helper, "WHISPER")
assert(count("badlands", "Pair Guild") == 1 and count("silverpine", "Pair Guild") == 1, "the pair was refused from a newest-first reply")
-- Outpost then keep 300 s later is impossible (the keep takes 540 s at least), in both orders.
resetWorld()
tick(5)
local pairBad = "Pair Bad"
know(pairBad, "Pair Guild")
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Pair Guild", "Alliance", ts, pairBad), pairBad .. "-Forever", "CHANNEL")
sync:OnReceiveOutpostCapture(ocWire("badlands", "Pair Guild", "Alliance", ts + 300, pairBad), pairBad .. "-Forever", "CHANNEL")
assert(count("badlands", "Pair Guild") == 0, "outpost then keep 300 s later was believed")
resetWorld()
tick(5)
local pairBadTwo = "Pair Worse"
know(pairBadTwo, "Pair Guild")
sync:OnReceiveOutpostCapture(ocWire("badlands", "Pair Guild", "Alliance", ts + 300, pairBadTwo), pairBadTwo .. "-Forever", "CHANNEL")
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Pair Guild", "Alliance", ts, pairBadTwo), pairBadTwo .. "-Forever", "CHANNEL")
assert(count("silverpine", "Pair Guild") == 0, "outpost then keep 300 s later was believed when the keep arrived first")
print("Outpost claims: the pace of a pair follows its later capture, whatever the order")

-- ===== (32) a tenant the map refuses for good stops the periodic pull after a few tries
resetWorld()
tick()
-- 2.5.3: the map takes the ledger's tenant locally; only our own live hold keeps it off.
local holdingSite = op:GetState("badlands")
holdingSite.status, holdingSite.ownerGuild, holdingSite.ownerFaction, holdingSite.pool = "in_progress", guild, "Alliance", "global"
holdingSite.holdAuthorityLocal, holdingSite.isHolding, holdingSite.holdTimeElapsed = true, true, 30
lb:RecordOutpostCapture("badlands", "Fortress Guild", "Alliance", now - 100, "global", third)
local kept = 0
for _ = 1, 6 do if op:HasStateAwaitingNetwork() then kept = kept + 1 end end
assert(kept == 4, "the ledger-ahead pull is not bounded: " .. kept)
print("Outpost claims: ledger-ahead pulls bounded")

-- ===== (33) a same-faction retake after a missed enemy capture follows the ledger
resetWorld()
tick(300)
ts = now - 1500 -- far enough from the previous capture of the same character
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Fortress Guild", "Alliance", ts, capper), capper .. "-Forever", "CHANNEL")
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:10:Horde Guild:H:0:0:%d:300:global:0:::0:0:Horde Attacker", now), "Horde Attacker-Forever", "CHANNEL")
local retaken = op:GetState("silverpine")
assert(retaken.status == "in_progress" and retaken.previousOwnerGuild == "Fortress Guild", "fixture assault not observed")
-- The Horde capture itself is missed live, learned later from a reply; then an
-- Alliance guild takes the site back.
tick(700)
know("Horde Capper", "Horde Guild")
lb.playerInfo["Horde Capper"].faction = "Horde"
assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
sync:OnReceiveLeaderboardOutpostCount(locWire("silverpine", "Horde Guild", "Horde", { { now - 400, "Horde Capper" } }), helper, "WHISPER")
assert(count("silverpine", "Horde Guild") == 1, "the missed enemy capture was not learned from the reply")
-- 2.3.0: the assault went quiet long ago (only its besieged tenant shows): the map follows the
-- missed capture the reply brought, as for a held site, instead of keeping the old tenant.
assert(retaken.status == "held" and retaken.ownerGuild == "Horde Guild" and retaken.ownerFaction == "Horde",
    "a stale assault kept the map off the ledger's tenant: " .. tostring(retaken.status) .. " " .. tostring(retaken.ownerGuild))
local retaker = "Retake Tester"
know(retaker, "Night Guild")
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Night Guild", "Alliance", now - 10, retaker), retaker .. "-Forever", "CHANNEL")
tick(5)
sync:OnReceiveOutpostState(heldWire("silverpine", "Night Guild", "Alliance", now - 15, retaker, nil, now), retaker .. "-Forever", "CHANNEL")
assert(retaken.status == "held" and retaken.ownerGuild == "Night Guild",
    "the map stayed on a missed enemy capture: " .. tostring(retaken.status) .. " " .. tostring(retaken.ownerGuild))
print("Outpost claims: the map follows the ledger after a missed capture")
-- ===== (34) 2.5.3: a same-faction swap the ledger holds as newest tenant is on every map
-- (before, a map that already showed an allied tenant kept it for good, the others moved).
resetWorld()
tick(300)
ts = now - 1500
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Fortress Guild", "Alliance", ts, capper), capper .. "-Forever", "CHANNEL")
local swapSite = op:GetState("silverpine")
assert(swapSite.status == "held" and swapSite.ownerGuild == "Fortress Guild", "fixture capture refused")
local rival = "Rival One"
know(rival, "Rival Guild")
tick(5)
sync:OnReceiveOutpostState(heldWire("silverpine", "Rival Guild", "Alliance", ts + 600, rival, nil, now), rival .. "-Forever", "CHANNEL")
assert(count("silverpine", "Rival Guild") == 1, "the signed claim left the ledger")
assert(swapSite.status == "held" and swapSite.ownerGuild == "Rival Guild" and swapSite.heldCapturerName == rival,
    "the map kept an allied tenant the ledger replaced: " .. tostring(swapSite.ownerGuild))
-- An older allied capture arriving late never moves the map back.
tick(5)
sync:OnReceiveOutpostState(heldWire("silverpine", "Fortress Guild", "Alliance", ts, capper, nil, now), capper .. "-Forever", "CHANNEL")
assert(swapSite.ownerGuild == "Rival Guild", "an older allied capture took the map back")
print("Outpost claims: a swap between allied guilds the ledger holds is on the map")

-- ===== (34b) 2.5.3: a map stuck on an allied tenant (Menethil keep) catches up with its own
-- ledger without the network, on the periodic round.
resetWorld()
tick(300)
ts = now - 1500
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Fortress Guild", "Alliance", ts, capper), capper .. "-Forever", "CHANNEL")
local stuck = op:GetState("silverpine")
assert(stuck.status == "held" and stuck.ownerGuild == "Fortress Guild", "fixture capture refused")
lb:RecordOutpostCapture("silverpine", "Rival Guild", "Alliance", ts + 600, "global", rival)
assert(stuck.ownerGuild == "Fortress Guild", "fixture: the ledger write moved the map by itself")
op:HasStateAwaitingNetwork()
assert(stuck.status == "held" and stuck.ownerGuild == "Rival Guild" and stuck.ownerFaction == "Alliance"
    and stuck.claimedAt == ts + 600 and stuck.heldCapturerName == rival,
    "the map stayed off its own ledger's tenant: " .. tostring(stuck.ownerGuild))
assert(not op:HasStateAwaitingNetwork(), "a tenant taken locally still asks for the map")
print("Outpost claims: a map stuck on an allied tenant follows its own ledger")

-- ===== (34c) 2.5.3 usual audit: a fresh "held" of the besieged side never ends a live assault
-- of the other faction through the ledger (2.5.2 refused it by the same-faction rule).
resetWorld()
tick(300)
ts = now - 1500
sync:OnReceiveOutpostCapture(ocWire("badlands", "Fortress Guild", "Alliance", ts, capper), capper .. "-Forever", "CHANNEL")
local besieged = op:GetState("badlands")
tick(5)
sync:OnReceiveOutpostState(string.format("v1:badlands:in_progress:160:Horde Guild:H:0:0:%d:600:global:0:::0:0:Horde Attacker", now), "Horde Attacker-Forever", "CHANNEL")
assert(besieged.status == "in_progress" and besieged.ownerFaction == "Horde", "fixture assault not observed")
local defender = "Defender Two"
know(defender, "Rival Guild")
tick(5)
-- (The ledger takes the signed claim; the map is left to its own merge, as in 2.5.2: never
-- adopted from the ledger over the live assault.)
local realAdopt, adopted = op.AdoptLedgerTenant, 0
op.AdoptLedgerTenant = function(...) adopted = adopted + 1; return realAdopt(...) end
sync:OnReceiveOutpostState(heldWire("badlands", "Rival Guild", "Alliance", now, defender, 600, now), defender .. "-Forever", "CHANNEL")
op.AdoptLedgerTenant = realAdopt
assert(count("badlands", "Rival Guild") == 1, "the signed claim left the ledger")
assert(adopted == 0, "a fresh held of the besieged side was adopted from the ledger over a live assault")
print("Outpost claims: a live assault is never overwritten from the ledger by the besieged side")

-- ===== (35) the local final waits for the pace of its own signature
resetWorld()
tick(300)
if not UnitClass then function UnitClass() return "Warrior", "WARRIOR" end end
local me = sync:GetPlayerFullName()
lb:RecordOutpostCapture("silverpine", guild, "Alliance", now - 100, "global", me)
local localSite = op:GetSite("aeythyr_lodge")
local localState = op:GetState("aeythyr_lodge")
localState.status, localState.ownerGuild, localState.ownerFaction, localState.pool = "in_progress", guild, "Alliance", "global"
localState.holdAuthorityLocal, localState.isHolding, localState.holdTimeElapsed, localState.holdTimeRequired = true, true, 300, 300
Overlord.OutpostControl:CompleteCapture("aeythyr_lodge", localState, localSite)
assert(localState.status == "in_progress", "a final signed 100 s after another capture of the same character went out")
tick(300)
Overlord.OutpostControl:CompleteCapture("aeythyr_lodge", localState, localSite)
assert(localState.status == "held" and localState.heldCapturerName == me, "the paced final never completed")
print("Outpost claims: the local final respects the pace of its signature")

-- ===== (36) alerts are re-armed after a restored tenant
resetWorld()
tick(300)
ts = now - 1500
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Fortress Guild", "Alliance", ts, capper), capper .. "-Forever", "CHANNEL")
local warnedAgain = 0
Overlord.PrintNotification = function(_, text) if type(text) == "string" and text:find("UNDER ATTACK", 1, true) then warnedAgain = warnedAgain + 1 end end
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:160:Horde Guild:H:0:0:%d:300:global:0:::0:0:Horde Attacker", now), "Horde Attacker-Forever", "CHANNEL")
assert(warnedAgain == 1, "fixture assault did not warn: " .. warnedAgain)
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:neutral:0:::0:0:%d:300:global:0", now), "Horde Attacker-Forever", "CHANNEL")
assert(op:GetState("silverpine").status == "held", "fixture abandon did not restore the tenant")
tick(400)
sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:160:Horde Guild:H:0:0:%d:300:global:0:::0:0:Horde Attacker", now), "Horde Attacker-Forever", "CHANNEL")
assert(warnedAgain == 2, "the defenders were not warned of the next assault: " .. warnedAgain)
-- Same when the assailant ends it by putting the tenant back himself.
tick(5)
sync:OnReceiveOutpostState(heldWire("silverpine", "Fortress Guild", "Alliance", ts, capper, nil, now), "Horde Attacker-Forever", "CHANNEL")
assert(op:GetState("silverpine").status == "held", "the assailant's own tenant copy did not end his assault")
tick(400)
sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:160:Horde Guild:H:0:0:%d:300:global:0:::0:0:Horde Attacker", now), "Horde Attacker-Forever", "CHANNEL")
assert(warnedAgain == 3, "the defenders were not warned after a tenant copy: " .. warnedAgain)
Overlord.PrintNotification = function() end
print("Outpost claims: alerts re-armed after a restored tenant")

-- ===== (37) an observer copy naming nobody keeps the assailant we know
resetWorld()
tick(300)
ts = now - 1500
sync:OnReceiveOutpostCapture(ocWire("silverpine", "Fortress Guild", "Alliance", ts, capper), capper .. "-Forever", "CHANNEL")
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:160:Horde Guild:H:0:0:%d:300:global:0:::0:0:Horde Attacker", now), "Horde Attacker-Forever", "CHANNEL")
tick(1)
sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:12:Horde Guild:H:0:0:%d:300:global:0:::0:0:", now), "Observer Tester-Forever", "CHANNEL")
assert(op:GetState("silverpine").opRelayCapturerName == "Horde Attacker", "an observer copy erased the assailant")
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:neutral:0:::0:0:%d:300:global:0", now), "Horde Attacker-Forever", "CHANNEL")
assert(op:GetState("silverpine").status == "held", "the assailant could not end his assault after an observer copy")
-- A stranger naming himself assailant of another guild ends nothing.
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:160:Other Horde:H:0:0:%d:300:global:0:::0:0:Troll Player", now), "Troll Player-Forever", "CHANNEL")
tick(5)
sync:OnReceiveOutpostState(string.format("v1:silverpine:neutral:0:::0:0:%d:300:global:0", now), "Troll Player-Forever", "CHANNEL")
assert(op:GetState("silverpine").status == "in_progress", "a stranger naming himself assailant hid an assault")
print("Outpost claims: the assailant we know is kept, a self-named stranger is not one")

-- ===== (38) a guild name cut by the byte limit stays a valid name
local cyrillic = "a" .. string.rep("\208\177", 12)
local cut = op:SanitizeGuildName(cyrillic)
assert(#cut <= 24 and #cut >= 20, "the cut name has an odd length: " .. #cut)
assert(sync:IsValidGuildSyncToken(cut), "a guild name cut in the middle of a character is refused: " .. #cut)
print("Outpost claims: byte-limited guild names stay valid")

-- ===== (39) a history reply that moves the ledger past the map moves the map too
do
    local function hordeHeld(site, at)
        local st = op:GetState(site)
        st.status, st.ownerGuild, st.ownerFaction, st.claimedAt, st.updatedAt = "held", "Horde Guild", "Horde", at, at
        st.holdAuthorityLocal, st.isHolding = false, false
        return st
    end
    local follower = "Follow Tester"
    know(follower, "Fortress Guild")
    -- (a) LO caught up: an Alliance capture newer than the Horde tenant the map shows.
    resetWorld()
    tick(4000)
    local st = hordeHeld("badlands", now - 3000)
    assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
    sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", "Fortress Guild", "Alliance", now - 100, follower), helper, "WHISPER")
    assert(count("badlands", "Fortress Guild") == 1, "fixture: the caught-up capture was refused")
    assert(st.status == "held" and st.ownerGuild == "Fortress Guild" and st.ownerFaction == "Alliance"
        and st.claimedAt == now - 100 and st.heldCapturerName == follower,
        "the map kept the old tenant after a caught-up capture: " .. tostring(st.ownerGuild))
    assert(not op:HasStateAwaitingNetwork(), "the map follows the ledger yet still pulls")
    -- (b) Same as (a) through LOC.
    resetWorld()
    tick(4000)
    st = hordeHeld("silverpine", now - 3000)
    assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
    sync:OnReceiveLeaderboardOutpostCount(locWire("silverpine", "Fortress Guild", "Alliance", { { now - 100, follower } }), helper, "WHISPER")
    assert(st.ownerGuild == "Fortress Guild" and st.claimedAt == now - 100, "a caught-up LOC did not move the map")
    -- (c) 2.5.3: an allied swap the ledger holds is adopted too (every map shows one tenant).
    resetWorld()
    tick(4000)
    st = hordeHeld("badlands", now - 3000)
    st.ownerGuild, st.ownerFaction = "Old Guild", "Alliance"
    assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
    sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", "Fortress Guild", "Alliance", now - 100, follower), helper, "WHISPER")
    assert(st.ownerGuild == "Fortress Guild" and st.claimedAt == now - 100,
        "an allied swap the ledger holds was not adopted: " .. tostring(st.ownerGuild))
    -- (d) A local capture and (e) a live assault on the map are left alone.
    for _, case in ipairs({ "local", "assault" }) do
        resetWorld()
        tick(4000)
        st = hordeHeld("badlands", now - 3000)
        if case == "local" then
            st.holdAuthorityLocal, st.isHolding = true, true
        else
            st.status, st.previousOwnerGuild, st.previousOwnerFaction, st.previousClaimedAt = "in_progress", "Horde Guild", "Horde", now - 3000
            st.ownerGuild, st.ownerFaction, st.claimedAt = "Assault Guild", "Alliance", 0
            -- (live: heard just now, its clock still running)
            st.updatedAt, st.holdTimeElapsed = now, 10
        end
        assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
        sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", "Fortress Guild", "Alliance", now - 100, follower), helper, "WHISPER")
        assert(count("badlands", "Fortress Guild") == 1, "fixture: the caught-up capture was refused (" .. case .. ")")
        assert(st.ownerGuild ~= "Fortress Guild", "a caught-up capture overrode the map during a " .. case .. " capture")
    end
end
print("Outpost claims: a caught-up capture moves the map, never over a local capture or a live assault")
-- ===== (40) keep/outpost stamps for the map pulls (1.8.2): what a reply of ours
-- states with its capturer, and what our own map already holds
do
    tick(6) -- (stamps cached 5 s)
    local served0, known0 = sync:GetOutpostMapStamps()
    local st = op:GetState("silverpine")
    local saved = {}
    for k, v in pairs(st) do saved[k] = v end
    local newest = math.max(known0, now) + 1000
    st.status, st.ownerGuild, st.ownerFaction, st.claimedAt, st.updatedAt = "held", "Stamp Guild", "Alliance", newest, newest
    st.heldCapturerName, st.heldCapturerGuild, st._loginSyncUnconfirmed = nil, nil, nil
    local cachedServed, cachedKnown = sync:GetOutpostMapStamps()
    assert(cachedServed == served0 and cachedKnown == known0, "the stamps are rebuilt on every presence")
    tick(6)
    local served, known = sync:GetOutpostMapStamps()
    assert(known == newest, "a held site is not in our own stamp: " .. tostring(known))
    assert(served < newest, "a held site without its capturer is advertised (no reply could state it)")
    st.heldCapturerName, st.heldCapturerGuild = "Capper Tester", "Stamp Guild"
    tick(6)
    served, known = sync:GetOutpostMapStamps()
    assert(served == newest and known == newest, "a held site with its capturer is not advertised")
    -- A site still waiting for its login snapshot is neither served nor known.
    st._loginSyncUnconfirmed = true
    tick(6)
    served, known = sync:GetOutpostMapStamps()
    assert(served < newest and known < newest, "an unconfirmed login state is advertised")
    st._loginSyncUnconfirmed = nil
    -- Under assault: the besieged tenant is still what we know, but no reply states it.
    st.status, st.previousOwnerGuild, st.previousOwnerFaction, st.previousClaimedAt = "in_progress", "Stamp Guild", "Alliance", newest
    st.ownerGuild, st.ownerFaction, st.claimedAt = "Assault Guild", "Horde", 0
    tick(6)
    served, known = sync:GetOutpostMapStamps()
    assert(known == newest and served < newest, "an observed assault hid its tenant from our stamp, or advertised it")
    for k in pairs(st) do st[k] = nil end
    for k, v in pairs(saved) do st[k] = v end
    tick(6)
end
-- ===== (41) keep/outpost content for the map pulls (1.8.2): every tenant with its
-- date, so that a capture missed under a newer one is seen ("~o" only sees a newer one)
do
    tick(6) -- (cached 5 s)
    local sum0, digest0 = sync:GetOutpostMapContent()
    local st = op:GetState("silverpine")
    local saved = {}
    for k, v in pairs(st) do saved[k] = v end
    for k in pairs(st) do st[k] = nil end
    tick(6)
    local emptySum, emptyDigest = sync:GetOutpostMapContent()
    local older = now - 5000 -- older than other captures this map holds: "~o" would not see it
    st.status, st.ownerGuild, st.ownerFaction, st.claimedAt, st.updatedAt = "held", "Stamp Guild", "Alliance", older, older
    local cachedSum, cachedDigest = sync:GetOutpostMapContent()
    assert(cachedSum == emptySum and cachedDigest == emptyDigest, "the content is rebuilt on every presence")
    tick(6)
    local sum, digest = sync:GetOutpostMapContent()
    assert(sum == emptySum + older and digest ~= emptyDigest, "a held site is not in the content of our map")
    -- Same tenant written with another case: the same content.
    st.ownerGuild = "STAMP guild"
    tick(6)
    local sumCase, digestCase = sync:GetOutpostMapContent()
    assert(sumCase == sum and digestCase == digest, "the case of a guild name changed the content")
    -- Another tenant at the same date, or the same tenant at another date: another content.
    st.ownerGuild = "Other Guild"
    tick(6)
    local _, digestOther = sync:GetOutpostMapContent()
    assert(digestOther ~= digest, "another tenant gave the same content")
    st.ownerGuild, st.claimedAt = "Stamp Guild", older + 1
    tick(6)
    local sumLater, digestLater = sync:GetOutpostMapContent()
    assert(sumLater == sum + 1 and digestLater ~= digest, "another capture date gave the same content")
    st.claimedAt = older
    -- Under an observed assault the besieged tenant still counts, exactly as when held:
    -- a neighbour that missed the assault holds the same map.
    st.status, st.previousOwnerGuild, st.previousOwnerFaction, st.previousClaimedAt = "in_progress", "Stamp Guild", "Alliance", older
    st.ownerGuild, st.ownerFaction, st.claimedAt = "Assault Guild", "Horde", 0
    tick(6)
    local sumSiege, digestSiege = sync:GetOutpostMapContent()
    assert(sumSiege == sum and digestSiege == digest, "an observed assault changed the content of our map")
    -- A site still waiting for its login snapshot counts for nothing.
    st.status, st.ownerGuild, st.ownerFaction, st.claimedAt = "held", "Stamp Guild", "Alliance", older
    st.previousOwnerGuild, st.previousClaimedAt, st._loginSyncUnconfirmed = nil, nil, true
    tick(6)
    local sumLogin, digestLogin = sync:GetOutpostMapContent()
    assert(sumLogin == emptySum and digestLogin == emptyDigest, "an unconfirmed login state is in the content")
    for k in pairs(st) do st[k] = nil end
    for k, v in pairs(saved) do st[k] = v end
    tick(6)
    local sumBack, digestBack = sync:GetOutpostMapContent()
    assert(sumBack == sum0 and digestBack == digest0, "fixture: the site was not restored")
    -- A site added after a release stays out of both stamps until its date (2.0.5,
    -- Feralas): a client of the previous release holds the same map until then.
    local site = assert(op:GetSite("anadora"), "fixture: no Feralas outpost")
    -- (Its date is the end of the beta; the gate is checked with a date still to come.)
    local stampFrom = assert(site.stampFrom, "fixture: the Feralas outpost has no stamp date")
    site.stampFrom = now + 3600
    local fresh = op:GetState("anadora")
    local savedFresh = {}
    for k, v in pairs(fresh) do savedFresh[k] = v end
    local _, knownBefore = sync:GetOutpostMapStamps()
    fresh.status, fresh.ownerGuild, fresh.ownerFaction = "held", "Moon Guild", "Alliance"
    local moonAt = now - 60
    fresh.claimedAt, fresh.updatedAt, fresh.heldCapturerGuild, fresh.heldCapturerName = moonAt, moonAt, "Moon Guild", "Moon Tester"
    tick(6)
    local sumGate, digestGate = sync:GetOutpostMapContent()
    local _, knownGate = sync:GetOutpostMapStamps()
    assert(sumGate == sum0 and digestGate == digest0 and knownGate == knownBefore,
        "a site held before its stamp date changed our stamps")
    site.stampFrom = now - 1
    tick(6)
    local sumOpen, digestOpen = sync:GetOutpostMapContent()
    assert(sumOpen == sum0 + moonAt and digestOpen ~= digest0, "a site past its stamp date is not in our stamps")
    -- 2.12.1: the same for an outpost held since a day its front was closed, until every client takes it.
    local realFronts, realFrontId = Overlord.Fronts, site.frontId
    site.frontId = "arathi"
    Overlord.Fronts = setmetatable({ IsFactDateOpen = function(_, _, at) return at ~= moonAt end }, { __index = realFronts })
    tick(6)
    if now < 1799247600 then
        assert(sync:GetOutpostMapContent() == sum0, "an outpost taken on a closed day keeps two versions apart")
        -- (The newest capture says it all the same: nobody of the other faction would ask for the map.)
        fresh.claimedAt, moonAt = now, now
        tick(6)
        local served, known = sync:GetOutpostMapStamps()
        assert(served == now - 6 and known == now - 6 and sync:GetOutpostMapContent() == sum0, "a capture of a closed day is never asked for")
    end
    Overlord.Fronts, site.frontId = realFronts, realFrontId
    site.stampFrom = stampFrom
    for k in pairs(fresh) do fresh[k] = nil end
    for k, v in pairs(savedFresh) do fresh[k] = v end
    tick(6)
end
print("Outpost claims: keep/outpost stamps (served with capturer, known with the besieged tenant)")
-- ===== Ledger catch-up pages: every row past the first 16 sits in the block and
-- sub-page of its key's djb2 hash (the bucketing every client shares), and the
-- build no longer yields once per character of each key.
do
    local letters = "abcdefghijklmnopqrst"
    local stamp = EPOCH + 3600
    for i = 0, 99 do
        local first, second = math.floor(i / 20) + 1, i % 20 + 1
        local g = "Longnamed Guild " .. letters:sub(first, first) .. letters:sub(second, second)
        lb:RecordOutpostCapture("badlands", g, "Alliance", stamp + i, "global", third)
        lb:RecordOutpostCapture("silverpine", g, "Alliance", stamp + 200 + i, "global", third)
    end
    local slices = 0
    local realAfterTimer = C_Timer.After
    C_Timer.After = function(_, fn) slices = slices + 1; fn() end
    lb._outpostLedgerPrepared = false
    lb:EnsureOutpostLedgerPrepared(true)
    assert(lb:EnsureOutpostLedgerPrepared(true) == true, "the ledger snapshot was not rebuilt")
    C_Timer.After = realAfterTimer
    local snap = assert(lb._outpostSyncSnapshot, "no ledger snapshot")
    local function djb2(v)
        local h = 5381
        for i = 1, #v do h = (h * 33 + v:byte(i)) % 2147483647 end
        return h
    end
    local checked, keyBytes = 0, 0
    for i, row in ipairs(snap.rows) do
        if i > 16 then
            local h = djb2(row._syncKey)
            local b, sp = math.floor((h % 256) / 16) + 1, math.floor((h % 4096) / 256) % 16 + 1
            local inBlock, inPage = false, false
            for _, r in ipairs(snap.blocks[b]) do if r == row then inBlock = true end end
            for _, r in ipairs(snap.subPages[b][sp]) do if r == row then inPage = true end end
            assert(inBlock and inPage, "a ledger row left its hash bucket: " .. row._syncKey)
            checked, keyBytes = checked + 1, keyBytes + #row._syncKey
        end
    end
    assert(checked >= 20, "fixture: too few ledger rows past the first 16: " .. checked)
    -- Hashing alone used to cost 2 yields per key byte (64 per slice).
    assert(slices < keyBytes / 32, "the ledger build still yields inside key hashing: " .. slices .. " slices for "
        .. keyBytes .. " key bytes")
    -- 2.6.0: the sliced pass also builds the pace counters when none are held (login): the first
    -- capture heard after login built them in one block. Same counters as that lazy build.
    local function snapshotCounters()
        local copy = {}
        for key, list in pairs(lb._outpostCapturerIndex or {}) do
            local items = {}
            for i, e in ipairs(list) do items[i] = e.ts .. "/" .. e.gap end
            copy[key] = table.concat(items, ",")
        end
        return lb._outpostLedgerRows, lb._outpostLedgerEvents, copy
    end
    lb:ResetOutpostLedgerCounters()
    lb:IsOutpostCapturerPaced(third, stamp + 9999, 60) -- the lazy build
    local lazyRows, lazyEvents, lazyIndex = snapshotCounters()
    assert(lazyRows and lazyRows > 0 and next(lazyIndex), "fixture: no lazy counters")
    lb:ResetOutpostLedgerCounters()
    C_Timer.After = function(_, fn) fn() end
    lb._outpostLedgerPrepared = false
    lb:EnsureOutpostLedgerPrepared(true)
    C_Timer.After = realAfterTimer
    assert(lb._outpostLedgerCountersSource == lb:GetOutpostCaptureCountsTable() and lb._outpostLedgerRows,
        "the sliced pass did not publish the pace counters")
    local primedRows, primedEvents, primedIndex = snapshotCounters()
    assert(primedRows == lazyRows and primedEvents == lazyEvents, "primed row/event counts differ from the lazy build")
    for key, items in pairs(lazyIndex) do
        assert(primedIndex[key] == items, "primed pace list differs for " .. tostring(key))
    end
    for key in pairs(primedIndex) do assert(lazyIndex[key], "primed pace list has an extra capturer " .. tostring(key)) end
    -- A capture recorded while the pass runs: the pass publishes nothing (the capture built them).
    lb:ResetOutpostLedgerCounters()
    local queued = {}
    C_Timer.After = function(_, fn) queued[#queued + 1] = fn end
    lb._outpostLedgerPrepared = false
    lb:EnsureOutpostLedgerPrepared(true)
    lb:RecordOutpostCapture("badlands", "Late Guild", "Alliance", stamp + 5000, "global", third)
    local held = lb._outpostCapturerIndex
    assert(held, "the capture did not build the counters")
    for _ = 1, 10000 do
        local fn = table.remove(queued, 1)
        if not fn then break end
        fn()
    end
    C_Timer.After = realAfterTimer
    assert(lb._outpostCapturerIndex == held, "the pass replaced the counters a capture had built meanwhile")
end
print("Outpost claims: a guild mate on the game's roster needs no ladder row, nothing else changes")
do
    resetWorld()
    local realRoster = lb.IsLocalGuildRosterMember
    lb.IsLocalGuildRosterMember = function(_, name) return name == "Mate Player" end
    tick(7200)
    local at = now - 60
    sync:OnReceiveOutpostCapture(ocWire("silverpine", guild, "Alliance", at, "Other Player"), "Other Player-Forever", "WHISPER")
    assert(count("silverpine", guild) == 0, "a stranger to the ladder and to the roster was believed")
    sync:OnReceiveOutpostCapture(ocWire("silverpine", "Other Guild", "Alliance", at, "Mate Player"), "Mate Player-Forever", "WHISPER")
    assert(count("silverpine", "Other Guild") == 0, "a guild mate named another guild")
    sync:OnReceiveOutpostCapture(ocWire("silverpine", guild, "Alliance", at, "Mate Player"), "Other Player-Forever", "WHISPER")
    assert(count("silverpine", guild) == 0, "someone else spoke for a guild mate")
    sync:OnReceiveOutpostCapture(ocWire("silverpine", guild, "Alliance", at, "Mate Player"), "Mate Player-Forever", "WHISPER")
    assert(count("silverpine", guild) == 1, "a guild mate's own capture was refused for want of a ladder row")
    assert(op:GetState("silverpine").status == "held" and op:GetState("silverpine").ownerGuild == guild,
        "a guild mate's own capture did not reach the map")
    -- The same in a catch-up reply, for whoever missed the capture; our own guild only.
    tick(61)
    assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::T"))
    sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", "Other Guild", "Alliance", at - 3000, "Mate Player"), "Helper Tester-Forever", "WHISPER")
    assert(count("badlands", "Other Guild") == 0, "a catch-up reply credited a guild mate to another guild")
    sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", guild, "Alliance", at - 3000, "Other Player"), "Helper Tester-Forever", "WHISPER")
    assert(count("badlands", guild) == 0, "a catch-up reply believed a stranger to the ladder and to the roster")
    sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", guild, "Horde", at - 3000, "Mate Player"), "Helper Tester-Forever", "WHISPER")
    assert(count("badlands", guild) == 0, "a catch-up reply gave a capture of the other faction to our guild, in a guild mate's name")
    sync:OnReceiveLeaderboardOutpostTenant(loWire("badlands", guild, "Alliance", at - 3000, "Mate Player"), "Helper Tester-Forever", "WHISPER")
    assert(count("badlands", guild) == 1, "a guild mate's capture was refused in a catch-up reply")
    -- Heard in the guild: the relay hands it over as "BETA", and the guild proves the faction.
    -- (A mate with no capture yet: a character captures at most once per contract.)
    lb.IsLocalGuildRosterMember = function(_, name) return name == "Second Mate" end
    local realRelay = Overlord.Relay
    Overlord.Relay = { IsRelayedOrigin = function() return false end, IsTargetedDispatch = function() return false end,
        IsPeer = function() return true end, IsDispatching = function() return true end,
        IsEcho = function() return false end, context = { hops = 1, transport = "BNET" } }
    local okGuild, whyGuild = sync:AuthorizeOutpostClaim("wetlands", guild, "Alliance", now - 30, "Second Mate",
        "Second Mate-Forever", "BETA", "global")
    assert(okGuild == false and whyGuild == "owner-faction", "only the guild proves the faction here: " .. tostring(whyGuild))
    Overlord.Relay.context.transport = "GUILD"
    okGuild, whyGuild = sync:AuthorizeOutpostClaim("wetlands", "Red Guild", "Horde", now - 30, "Second Mate",
        "Second Mate-Forever", "BETA", "global")
    assert(okGuild == false and whyGuild == "owner-faction", "a guild mate claimed for the other faction: " .. tostring(whyGuild))
    okGuild, whyGuild = sync:AuthorizeOutpostClaim("wetlands", guild, "Alliance", now - 30, "Second Mate",
        "Second Mate-Forever", "BETA", "global")
    assert(okGuild == true, "a capture told in the guild by its capturer was refused: " .. tostring(whyGuild))
    Overlord.Relay = realRelay
    lb.IsLocalGuildRosterMember = realRoster
end
-- ===== (42) the assault this map watches ends with its assailant's claim, even when the
-- ranking knows him under no guild yet (no kill since the weekly reset): the guild and the
-- name are already on this map. Anything else is still refused.
resetWorld()
tick(300)
do
    local raider = "Raider Nobody"
    sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:10:Raid Guild:H:0:0:%d:300:global:0:::0:0:%s",
        now, raider), raider .. "-Forever", "CHANNEL")
    local watched = op:GetState("silverpine")
    assert(watched.status == "in_progress" and watched.ownerGuild == "Raid Guild", "fixture assault not observed")
    local function solicited(g, fac, ts, who)
        assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
        return (sync:AuthorizeOutpostClaim("silverpine", g, fac, ts, who, helper, "WHISPER", "global"))
    end
    assert(not solicited("Raid Guild", "Horde", now, "Someone Else"), "a claim naming another capturer ended the assault")
    assert(not solicited("Other Guild", "Horde", now, raider), "a claim of another guild ended the assault")
    assert(not solicited("Raid Guild", "Alliance", now, raider), "a claim of the other faction ended the assault")
    assert(not solicited("Raid Guild", "Horde", now - 600, raider), "a claim dated before the assault ended it")
    assert(not sync:AuthorizeOutpostClaim("silverpine", "Raid Guild", "Horde", now, raider,
        "Stranger One-Forever", "CHANNEL", "global"), "an unsolicited copy ended the assault")
    assert(count("silverpine", "Raid Guild") == 0, "a refused claim entered the ledger")
    local function heartbeat(who, held)
        sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:%d:Raid Guild:H:0:0:%d:300:global:0:::0:0:%s",
            held, now, who), who .. "-Forever", "CHANNEL")
    end
    -- A heartbeat stating the assault began long ago does not move what this map saw.
    heartbeat(raider, 290)
    assert(not solicited("Raid Guild", "Horde", now - 300, raider), "a heartbeat's own age widened the claim window")
    -- Several holders take turns: the one who completes signs, even when he is not the last named.
    heartbeat("Raider Two", 30)
    -- One the ranking knows under another guild stays refused, even named by the assault.
    local three = "Raider Three"
    lb.kills[three] = 5
    lb.playerInfo[three] = { class = "WARRIOR", faction = "Horde", level = 30, locale = "enus",
        guild = "Other Guild", guildAt = now, guildAuth = true }
    heartbeat(three, 40)
    local _, _, _, _, _, watchedBefore = sync:GetOutpostClaimStats()
    assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
    local okThree, whyThree = sync:AuthorizeOutpostClaim("silverpine", "Raid Guild", "Horde", now, three, helper,
        "WHISPER", "global")
    assert(not okThree and whyThree == "catch-up-guild",
        "a capturer known under another guild ended the assault: " .. tostring(whyThree))
    assert(solicited("Raid Guild", "Horde", now, "Raider Two"), "an earlier holder of the same assault was refused")
    local _, _, _, _, _, watchedAfter = sync:GetOutpostClaimStats()
    assert(watchedAfter == watchedBefore + 1, "the claims ending a watched assault are not counted")
    -- Quiet for 15 min: the watch is forgotten (an earlier holder no longer ends the assault).
    tick(901)
    assert(op:GetState("silverpine").status == "in_progress", "fixture: the assault went away")
    assert(not solicited("Raid Guild", "Horde", now, "Raider Two"), "a watch quiet for 15 min still ended the assault")
    heartbeat(raider, 50)
    -- His own live claim (owner path, heard by a Horde player) is believed and counted the same way.
    local ownFaction = Overlord.PlayerFaction
    Overlord.PlayerFaction = "Horde"
    local okOwn, whyOwn = sync:AuthorizeOutpostClaim("silverpine", "Raid Guild", "Horde", now, raider, raider .. "-Forever",
        "CHANNEL", "global")
    assert(okOwn, "the assailant's own live claim was refused: " .. tostring(whyOwn))
    Overlord.PlayerFaction = ownFaction
    local _, _, _, _, _, watchedOwner = sync:GetOutpostClaimStats()
    assert(watchedOwner == watchedAfter + 1, "the owner path does not count the claims ending a watched assault")
    -- The real reply (the map a pull brings back): believed, counted, and the map shows it.
    tick(300)
    assert(sync:NoteOutpostClaimPeer("Helper Tester", "A:1.7.2:0::H"))
    sync:OnReceiveOutpostState(heldWire("silverpine", "Raid Guild", "Horde", now - 10, raider, nil, now), helper, "WHISPER")
    assert(count("silverpine", "Raid Guild") == 1, "the assailant's capture was refused")
    assert(watched.status == "held" and watched.ownerGuild == "Raid Guild" and watched.ownerFaction == "Horde",
        "the watched assault did not end with its capture: " .. tostring(watched.status))
end
print("Outpost claims: a watched assault ends with its assailant's claim, nothing else")

-- ===== (2.8.3) co-holders who finish one take together each sign it: one event, one capturer
do
    local gap = lb:GetOutpostSiteGap("silverpine")
    local names = {}
    for i, n in ipairs({ "Cosign Alpha", "Cosign Bravo", "Cosign Charlie", "Cosign Delta", "Cosign Echo", "Cosign Fox" }) do
        know(n, "Pair Guild"); names[i] = n
    end
    local A, B = names[1], names[2]
    local function take(siteKey) return lb:GetOutpostTakeWinner(siteKey, "Pair Guild", "Alliance", now - 100, "global") end
    local function pace(name, at) return lb:IsOutpostCapturerPaced(name, at, gap) end
    -- Ledger: the same second, in both orders.
    for _, order in ipairs({ { B, A }, { A, B } }) do
        resetWorld(); lb:ResetOutpostLedgerCounters(); tick(gap * 3)
        local at = now - 100
        lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", at, "global", order[1])
        lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", at, "global", order[2])
        local tsKept, kept = take("silverpine")
        assert(count("silverpine", "Pair Guild") == 1 and tsKept == at and kept == A,
            "same second: the take kept " .. tostring(kept) .. " x" .. count("silverpine", "Pair Guild"))
        assert(OverlordDB.outpostTenants.silverpine.capturer == A, "same second: the tenant kept the order of arrival")
        assert(pace(B, at + 10) and not pace(A, at + 10), "same second: the pace index kept the replaced capturer")
    end
    -- Ledger: a few seconds apart, in both orders; the earliest wins and the count stays one.
    for _, order in ipairs({ { 3, 0 }, { 0, 3 }, { 1, 0 } }) do
        resetWorld(); lb:ResetOutpostLedgerCounters(); tick(gap * 3)
        local at = now - 100
        lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", at + order[1], "global", order[1] == 0 and B or A)
        lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", at + order[2], "global", order[2] == 0 and B or A)
        local row = lb:GetOutpostCaptureCountRow("silverpine", "Pair Guild", "global")
        local tsKept, kept = take("silverpine")
        assert(row.count == 1 and tsKept == at and kept == B and row.lastTs == at and row.lastCapturer == B,
            "seconds apart: kept " .. tostring(kept) .. "@" .. tostring(tsKept) .. " x" .. tostring(row.count))
        assert(OverlordDB.outpostTenants.silverpine.capturer == B and OverlordDB.outpostTenants.silverpine.claimedAt == at,
            "seconds apart: the tenant kept the later signature")
        assert(pace(A, at + order[1] + 10), "seconds apart: the dropped signature still paces its capturer")
    end
    -- Two takes farther apart than the gap stay two captures.
    resetWorld(); lb:ResetOutpostLedgerCounters(); tick(gap * 3)
    lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", now - 100 - gap, "global", A)
    lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", now - 100, "global", B)
    assert(count("silverpine", "Pair Guild") == 2, "two real takes were merged")
    -- The live finals (OC), the later one heard first: the map follows the take the ledger keeps.
    resetWorld(); lb:ResetOutpostLedgerCounters(); tick(gap * 3)
    local at = now - 30
    sync:OnReceiveOutpostCapture(ocWire("silverpine", "Pair Guild", "Alliance", at + 2, names[3]), names[3] .. "-Forever", "CHANNEL")
    local st = op:GetState("silverpine")
    assert(st.status == "held" and st.heldCapturerName == names[3], "fixture: the first final was refused")
    sync:OnReceiveOutpostCapture(ocWire("silverpine", "Pair Guild", "Alliance", at, names[4]), names[4] .. "-Forever", "CHANNEL")
    assert(st.status == "held" and st.claimedAt == at and st.heldCapturerName == names[4]
        and count("silverpine", "Pair Guild") == 1, "the map kept the later signature: " .. tostring(st.heldCapturerName))
    -- A co-holder's held heartbeat with his own (later) signature never renames the map.
    tick(5)
    sync:OnReceiveOutpostState(heldWire("silverpine", "Pair Guild", "Alliance", at + 2, names[3], nil, now),
        names[3] .. "-Forever", "CHANNEL")
    assert(st.claimedAt == at and st.heldCapturerName == names[4] and count("silverpine", "Pair Guild") == 1,
        "a co-holder's heartbeat renamed the take: " .. tostring(st.heldCapturerName) .. "@" .. tostring(st.claimedAt))
    -- Saved before 2.8.3: two signatures of one take (a keep), the tenant and the map on the later
    -- one. The ledger pass keeps the earliest, the tenant and the map follow.
    resetWorld(); lb:ResetOutpostLedgerCounters(); tick(1200)
    local early, late = now - 300, now - 297
    OverlordDB.outpostCaptureCounts["badlands:global:pair guild"] = { siteKey = "badlands", guild = "Pair Guild",
        guildKey = "pair guild", faction = "Alliance", pool = "global", count = 2, lastTs = late, lastCapturer = names[6],
        events = { [tostring(early)] = names[5], [tostring(late)] = names[6] } }
    assert(lb:GetOutpostCaptureCountRow("badlands", "Pair Guild", "global"), "fixture: the saved row key")
    OverlordDB.outpostTenants.badlands = { guild = "Pair Guild", guildKey = "pair guild", faction = "Alliance",
        claimedAt = late, pool = "global", capturer = names[6] }
    local keep = op:GetState("badlands")
    keep.status, keep.ownerGuild, keep.ownerFaction, keep.claimedAt, keep.updatedAt = "held", "Pair Guild", "Alliance", late, late
    keep.heldCapturerName, keep.heldCapturerGuild, keep.pool = names[6], "Pair Guild", "global"
    local after = C_Timer.After
    C_Timer.After = function(_, fn) fn() end
    lb:RequestOutpostLedgerRebuild()
    lb:EnsureOutpostLedgerPrepared(true)
    C_Timer.After = after
    local row = lb:GetOutpostCaptureCountRow("badlands", "Pair Guild", "global")
    assert(row.count == 1 and row.events[tostring(early)] == names[5] and row.events[tostring(late)] == nil
        and row.lastTs == early, "the saved take kept two signatures: x" .. tostring(row.count))
    assert(OverlordDB.outpostTenants.badlands.claimedAt == early and OverlordDB.outpostTenants.badlands.capturer == names[5],
        "the saved tenant kept the dropped signature")
    assert(keep.claimedAt == early and keep.heldCapturerName == names[5], "the map kept the dropped signature")
    -- Saved with another guild's capture between them: two takes, the pass keeps both.
    resetWorld(); lb:ResetOutpostLedgerCounters(); tick(1200)
    early, late = now - 300, now - 297
    OverlordDB.outpostCaptureCounts["badlands:global:pair guild"] = { siteKey = "badlands", guild = "Pair Guild",
        guildKey = "pair guild", faction = "Alliance", pool = "global", count = 2, lastTs = late, lastCapturer = names[6],
        events = { [tostring(early)] = names[5], [tostring(late)] = names[6] } }
    OverlordDB.outpostCaptureCounts["badlands:global:other guild"] = { siteKey = "badlands", guild = "Other Guild",
        guildKey = "other guild", faction = "Alliance", pool = "global", count = 1, lastTs = early + 1, lastCapturer = "Other Capper",
        events = { [tostring(early + 1)] = "Other Capper" } }
    C_Timer.After = function(_, fn) fn() end
    lb:RequestOutpostLedgerRebuild()
    lb:EnsureOutpostLedgerPrepared(true)
    C_Timer.After = after
    row = lb:GetOutpostCaptureCountRow("badlands", "Pair Guild", "global")
    assert(row.count == 2 and row.events[tostring(late)] == names[6], "the pass merged two takes split by another guild's capture")
    -- Another guild's capture between two signatures of one guild makes them two takes: a take
    -- never moves behind it (alternating signatures would walk it back until the site went to its
    -- previous holder), and a step that stays after it replaces the take as usual.
    resetWorld(); lb:ResetOutpostLedgerCounters(); tick(1200)
    local T = now - 100
    lb:RecordOutpostCapture("silverpine", "Other Guild", "Alliance", T - 10, "global", "Other Capper")
    lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", T, "global", names[6])
    assert(OverlordDB.outpostTenants.silverpine.guild == "Pair Guild", "fixture: the newest take is not the tenant")
    lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", T - gap + 1, "global", names[5])
    local walked = lb:GetOutpostCaptureCountRow("silverpine", "Pair Guild", "global")
    assert(walked.count == 2 and walked.events[tostring(T)] == names[6] and OverlordDB.outpostTenants.silverpine.guild == "Pair Guild"
        and OverlordDB.outpostTenants.silverpine.claimedAt == T, "the take moved behind another guild's capture")
    lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", T - 5, "global", names[4])
    assert(walked.count == 2 and walked.events[tostring(T - 5)] == names[4] and walked.events[tostring(T)] == nil
        and OverlordDB.outpostTenants.silverpine.claimedAt == T - 5,
        "an earlier signature that stays after the other guild's capture did not replace the take")
    -- Two allied guilds finishing together (G at t and t+3, J at t+1): every order of arrival
    -- ends with the same ledger and tenant, once the history rows went round.
    local t0 = now - 400
    local G1, G2, J1 = { "Pair Guild", t0, names[1] }, { "Pair Guild", t0 + 3, names[2] }, { "Other Guild", t0 + 1, "Other Capper" }
    local outcomes = {}
    for _, order in ipairs({ { G1, G2, J1 }, { G2, J1, G1 }, { G2, G1, J1 }, { J1, G2, G1 }, { G1, J1, G2 } }) do
        resetWorld(); lb:ResetOutpostLedgerCounters()
        for _, e in ipairs(order) do lb:RecordOutpostCapture("silverpine", e[1], "Alliance", e[2], "global", e[3]) end
        -- (a later history round re-sends every row a peer holds)
        for _, e in ipairs({ G1, G2, J1 }) do lb:RecordOutpostCapture("silverpine", e[1], "Alliance", e[2], "global", e[3]) end
        local g = lb:GetOutpostCaptureCountRow("silverpine", "Pair Guild", "global")
        local t = OverlordDB.outpostTenants.silverpine
        outcomes[#outcomes + 1] = string.format("%d:%s:%s:%s@%d", g.count, tostring(g.events[tostring(t0)]),
            tostring(g.events[tostring(t0 + 3)]), t.guild, t.claimedAt)
    end
    for i = 2, #outcomes do
        assert(outcomes[i] == outcomes[1], "allied co-captures depend on the order of arrival: " .. table.concat(outcomes, " / "))
    end
    assert(outcomes[1] == string.format("2:%s:%s:Pair Guild@%d", names[1], names[2], t0 + 3), "allied co-captures: " .. outcomes[1])
    -- On a map that does not hold the site, an assault naming the take's other signature as its
    -- besieged tenant keeps that tenant, under the second the ledger keeps.
    resetWorld(); lb:ResetOutpostLedgerCounters(); tick(1200)
    at = now - 60
    lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", at, "global", names[4])
    tick(5)
    sync:OnReceiveOutpostState(string.format(
        "v1:silverpine:in_progress:10:Horde Guild:H:0:0:%d:300:global:0:Pair Guild:A:%d:0:Horde Attacker", now, at + 2),
        "Horde Attacker-Forever", "CHANNEL")
    local named = op:GetState("silverpine")
    assert(named.status == "in_progress" and named.previousOwnerGuild == "Pair Guild" and named.previousClaimedAt == at,
        "an assault lost the besieged take named by its other signature: " .. tostring(named.previousOwnerGuild))
    -- A co-holder's held heartbeat with his own later signature, while an enemy assault is watched:
    -- merged as the kept take, it changes nothing (the assault stays, the besieged take is the kept one).
    resetWorld(); lb:ResetOutpostLedgerCounters(); tick(1200)
    at = now - 60
    sync:OnReceiveOutpostCapture(ocWire("silverpine", "Pair Guild", "Alliance", at, names[4]), names[4] .. "-Forever", "CHANNEL")
    local sieged = op:GetState("silverpine")
    assert(sieged.status == "held" and sieged.claimedAt == at, "fixture: the kept take")
    tick(5)
    sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:10:Horde Guild:H:0:0:%d:300:global:0:::0:0:Horde Attacker", now),
        "Horde Attacker-Forever", "CHANNEL")
    assert(sieged.status == "in_progress" and sieged.previousClaimedAt == at, "fixture: the watched assault")
    for _ = 1, 2 do
        tick(5)
        sync:OnReceiveOutpostState(heldWire("silverpine", "Pair Guild", "Alliance", at + 2, names[3], nil, now),
            names[3] .. "-Forever", "CHANNEL")
        assert(sieged.status == "in_progress" and sieged.previousClaimedAt == at and count("silverpine", "Pair Guild") == 1,
            "a co-holder's later signature ended a watched assault: " .. tostring(sieged.status))
    end
    -- The assailant puts the besieged guild back with a co-holder's later signature (his map kept
    -- it): the take the ledger keeps comes back.
    tick(5)
    sync:OnReceiveOutpostState(heldWire("silverpine", "Pair Guild", "Alliance", at + 2, names[3], nil, now),
        "Horde Attacker-Forever", "CHANNEL")
    assert(sieged.status == "held" and sieged.claimedAt == at and sieged.heldCapturerName == names[4],
        "the assailant's restore with a later signature was refused or renamed the take: " .. tostring(sieged.status))
    -- The besieged take learns its kept signature during the assault; a release gives that one back.
    resetWorld(); lb:ResetOutpostLedgerCounters(); tick(1200)
    at = now - 60
    sync:OnReceiveOutpostCapture(ocWire("silverpine", "Pair Guild", "Alliance", at + 3, names[3]), names[3] .. "-Forever", "CHANNEL")
    sieged = op:GetState("silverpine")
    tick(5)
    sync:OnReceiveOutpostState(string.format("v1:silverpine:in_progress:10:Horde Guild:H:0:0:%d:300:global:0:::0:0:Horde Attacker", now),
        "Horde Attacker-Forever", "CHANNEL")
    assert(sieged.status == "in_progress" and sieged.previousClaimedAt == at + 3, "fixture: the besieged take")
    lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", at, "global", names[4])
    assert(sieged.previousClaimedAt == at and sieged.heldCapturerName == names[4],
        "the besieged take kept a dropped signature: " .. tostring(sieged.previousClaimedAt))
    tick(5)
    sync:OnReceiveOutpostState(string.format("v1:silverpine:neutral:0:::0:0:%d:300:global:0", now), "Horde Attacker-Forever", "CHANNEL")
    assert(sieged.status == "held" and sieged.claimedAt == at and sieged.heldCapturerName == names[4],
        "the release gave back a dropped signature: " .. tostring(sieged.heldCapturerName))
    -- An earlier signature heard on any path (a history row here) renames the held map at once.
    resetWorld(); lb:ResetOutpostLedgerCounters(); tick(1200)
    early, late = now - 300, now - 297
    lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", late, "global", names[6])
    local held = op:GetState("silverpine")
    held.status, held.ownerGuild, held.ownerFaction, held.claimedAt, held.updatedAt = "held", "Pair Guild", "Alliance", late, late
    held.heldCapturerName, held.heldCapturerGuild, held.pool = names[6], "Pair Guild", "global"
    lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", early, "global", names[5])
    assert(held.claimedAt == early and held.heldCapturerName == names[5] and count("silverpine", "Pair Guild") == 1,
        "the held map kept a dropped signature: " .. tostring(held.heldCapturerName))
    -- A map take the ledger does not hold is looked for once per ledger change, never missed after one.
    resetWorld(); lb:ResetOutpostLedgerCounters(); tick(1200)
    at = now - 60
    held = op:GetState("silverpine")
    held.status, held.ownerGuild, held.ownerFaction, held.claimedAt, held.updatedAt = "held", "Pair Guild", "Alliance", at, at
    held.heldCapturerName, held.heldCapturerGuild, held.pool = names[3], "Pair Guild", "global"
    assert(not op:AlignHeldToLedgerTake("silverpine") and not op:AlignHeldToLedgerTake("silverpine"), "fixture: nothing to align")
    lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", at - 2, "global", names[4])
    assert(op:AlignHeldToLedgerTake("silverpine") and held.claimedAt == at - 2 and held.heldCapturerName == names[4],
        "a miss remembered past a ledger change kept the map off its take")
    -- The kept signature came first by another path (the map did not hold the site yet): a later
    -- co-holder's final puts the take on the map as the ledger keeps it, not as he signed it.
    resetWorld(); lb:ResetOutpostLedgerCounters(); tick(1200)
    at = now - 30
    lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", at, "global", names[4])
    sync:OnReceiveOutpostCapture(ocWire("silverpine", "Pair Guild", "Alliance", at + 2, names[3]), names[3] .. "-Forever", "CHANNEL")
    held = op:GetState("silverpine")
    assert(held.status == "held" and held.claimedAt == at and held.heldCapturerName == names[4],
        "a later co-holder's final put his own signature on the map: " .. tostring(held.heldCapturerName))
    -- The map already holds the guild under the later signature: his final renames it to the kept one.
    resetWorld(); lb:ResetOutpostLedgerCounters(); tick(1200)
    at = now - 30
    lb:RecordOutpostCapture("silverpine", "Pair Guild", "Alliance", at, "global", names[4])
    held = op:GetState("silverpine")
    held.status, held.ownerGuild, held.ownerFaction, held.claimedAt, held.updatedAt = "held", "Pair Guild", "Alliance", at + 2, at + 2
    held.heldCapturerName, held.heldCapturerGuild, held.pool = names[3], "Pair Guild", "global"
    sync:OnReceiveOutpostCapture(ocWire("silverpine", "Pair Guild", "Alliance", at + 2, names[3]), names[3] .. "-Forever", "CHANNEL")
    assert(held.claimedAt == at and held.heldCapturerName == names[4],
        "the held map kept the later signature after its final: " .. tostring(held.heldCapturerName))
end
print("Outpost claims: co-holders' signatures of one take make one capture, the same capturer everywhere")

print("Forever outpost capturer claims: forged rows refused, capturer believed live, catch-up by content, convergent ledger, purge, bounded probes, ledger buckets")
