-- Real shared capture/control/leaderboard/wire path, with game APIs simulated.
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
        return { GetXY = function() return 0.430, 0.308 end }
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
OverlordDB = { lastResetTimestamp = 1789527600, config = {},
    guildKeeps = { badlands = { status = "held", ownerGuild = "Old Siege" } },
    guildKeepCutoffSnapshots = { large = { historical = true } },
    guildKeepSiegeWinAwards = { daily = 99 },
    outposts = { silverpine = { status = "neutral", updatedAt = now - 100 } },
}
assert(loadfile("GuildKeepSites.lua"))()
assert(loadfile("Zones.lua"))()
assert(loadfile("Outpost.lua"))()
assert(loadfile("GuildKeep.lua"))()
assert(loadfile("OutpostControl.lua"))()
assert(loadfile("SyncStrategicSites.lua"))()
assert(loadfile("SyncOutpost.lua"))()
local op, gk, control, sync, lb = Overlord.Outpost, Overlord.GuildKeep,
    Overlord.OutpostControl, Overlord.Sync, Overlord.Leaderboard
local site = gk:GetSite("badlands")
assert(site == op:GetSite("badlands") and site.holdTimeRequired == 600)
assert(op:GetBaseHoldTimeRequired(op:GetSite("silverpine")) == 300)
local st = gk:GetState("badlands")
assert(st == op:GetState("badlands") and st.status == "neutral")
assert(not OverlordDB.guildKeeps and not OverlordDB.guildKeepCutoffSnapshots
    and not OverlordDB.guildKeepSiegeWinAwards, "Old siege storage survived migration")
assert(OverlordDB.outposts.silverpine.updatedAt == now - 100, "Existing outpost reset")
assert(not gk.IsSiegeWindowOpen and not lb.MaybeAwardGuildKeepDailyWins)
assert(not sync.AppendLeaderboardGuildKeepDailyProofsToSrQueue and not sync.OnReceiveGuildKeepState)
local count = 0
for key, keepSite in pairs(Overlord.GuildKeepSites) do
    count = count + 1
    assert(op:GetSite(key) == keepSite and keepSite.isFortress and keepSite.standaloneOpenWorld)
    assert(gk:ResolveSiteByMapID(keepSite.mapID) == keepSite)
end
assert(count == 5)
assert(gk:ShouldProjectPinOnMap(site, 1415) and not op:ShouldProjectOutpostPinOnMap(site, 1415),
    "Fortress gets two continent pins")
assert(#op:GetSitesOnMap(site.mapID) == 0, "Fortress gets two detail pins")
assert(gk:GetKeepMapIconAtlas(st, site) == "Warfronts-BaseMapIcons-Empty-MainHall")
local sent = {}
for _, method in ipairs({ "Send", "SendToChannel", "BroadcastToRelay" }) do
    sync[method] = function(_, kind, data) sent[#sent + 1] = { kind, data }; return true end
end
-- (These flows are one player's: the 2.8.3 keep minimum is tested at the end of this file.)
assert(control.KEEP_MIN_PLAYERS == 5, "keep minimum is not 5")
control.KEEP_MIN_PLAYERS = 1
-- First capture outside any former siege window.
control:StartHold("badlands", st, site)
assert(st.status == "in_progress" and st.holdTimeRequired == 600)
now = now + 599
control:UpdateHoldTimer("badlands", st, site, 599, true)
assert(st.status == "in_progress", "Fortress finished at outpost speed")
now = now + 1
control:UpdateHoldTimer("badlands", st, site, 1, true)
assert(st.status == "held" and st.expiresAt == 0)
assert(gk:GetKeepMapIconAtlas(st, site) == "Warfronts-BaseMapIcons-Alliance-MainHall")
local row = assert(lb:GetOutpostCaptureCountRow("badlands", guild, "global"))
assert(row.count == 1)
lb:RecordOutpostCapture("badlands", guild, faction, now, "global", sync:GetPlayerFullName())
assert(row.count == 1, "Duplicate capture increased rank")
local keeps = lb:GetSortedGuildKeeps()
assert(#keeps == 1 and keeps[1].wins == 1 and keeps[1].keepSiteKey == "badlands"
    and keeps[1].currentlyHeld and keeps[1].keepAtlas:find("MainHall"))
assert(#lb:GetSortedOutposts() == 0, "Fortress leaked into the outpost ranking column")
local foundState, foundCapture = false, false
for _, message in ipairs(sent) do
    assert(message[1] ~= "GK" and message[1] ~= "GC" and message[1] ~= "GA"
        and message[1] ~= "GH" and message[1] ~= "G7", "Retired wire protocol emitted")
    if message[1] == "OP" then foundState = true end
    if message[1] == "OC" then foundCapture = true end
end
assert(foundState and foundCapture, "Shared state/capture broadcasts missing")
-- Reload preserves the new state and count; cleanup must not run as a reset.
op:RestoreOutposts()
assert(op:GetState("badlands").ownerGuild == guild and row.count == 1)
assert(not OverlordDB.guildKeeps)
-- The opposing guild can capture immediately, using the same duration/decay rule.
guild, faction, Overlord.PlayerFaction = "Enemy Guild", "Horde", "Horde"
assert(op:CanPlayerStartCapture(st))
control:StartHold("badlands", st, site)
now = now + 120
control:UpdateHoldTimer("badlands", st, site, 120, true)
local progress = st.holdTimeElapsed
now = now + 10
control:UpdateHoldTimer("badlands", st, site, 10, false)
assert(st.holdTimeElapsed < progress and st.status == "in_progress", "Leaving fortress does not decay")
control:RevertCapture("badlands", st)
assert(st.status == "held" and st.ownerGuild == "Fortress Guild", "Abandon lost the previous owner")
now = now + 86401
op:TickMaintenance()
assert(st.status == "held" and st.ownerGuild == "Fortress Guild", "Shared permanent ownership rule changed")
assert(lb:GetOutpostCaptureCountRow("badlands", "Fortress Guild", "global").count == 1)
control.KEEP_MIN_PLAYERS = 5
print("Fortresses: shared capture/decay/ownership, reload, ranking separation, icons, migration and OP/OC wire OK")

-- A fresh observer receives the very same OP/LO wire from the capturer himself,
-- including the 600 s rule. Since 1.7.2 a held state and a tenant row are capture
-- claims: announced by anyone else than the character who took the site, they are
-- refused (that is how a forged guild reached the keep and outpost tables).
-- The observer is of the capturer faction (a channel sender always is).
Overlord.PlayerFaction = "Alliance"
local player = sync:GetPlayerFullName()
-- The ladder knows the capturer's guild (his own K / GI): a live claim needs it.
lb.playerInfo[player] = lb.playerInfo[player] or { class = "", faction = "Alliance", level = 0, locale = "", pool = "" }
lb.playerInfo[player].guild, lb.playerInfo[player].guildAuth, lb.playerInfo[player].guildAt = "Fortress Guild", true, now
lb._dedupMetaIndex = nil
local heldPayload = assert(sync:BuildOutpostPayload("badlands"))
assert(heldPayload:find(":" .. player .. "$"), "the held state does not name its capturer: " .. heldPayload)
sent = {}
sync:BroadcastLeaderboardOutpostTenant("badlands", "Fortress Guild", "Alliance", st.claimedAt, player)
local tenantPayload
for _, message in ipairs(sent) do if message[1] == "LO" then tenantPayload = message[2] end end
assert(tenantPayload and tenantPayload:find(":" .. player .. "$"), "Shared tenant row was not sent with its capturer")
local campaign = OverlordDB.lastResetTimestamp
OverlordDB = { lastResetTimestamp = campaign, config = {}, fortressOutpostSchema = 1 }
op:EnsureDB()
local observed = op:GetState("badlands")
sync:OnReceiveOutpostState(heldPayload, "Remote Defender", "CHANNEL")
assert(observed.status == "neutral", "a held state announced by someone else than its capturer was believed")
sync:OnReceiveLeaderboardOutpostTenant(tenantPayload, "Remote Defender", "CHANNEL")
assert(not lb:GetOutpostCaptureCountRow("badlands", "Fortress Guild", "global"),
    "a tenant row announced by someone else than its capturer was counted")
sync:OnReceiveOutpostState(heldPayload, player, "CHANNEL")
assert(observed.status == "held" and observed.ownerGuild == "Fortress Guild",
    "Observer did not receive fortress through OP")
assert(observed.holdTimeRequired == 600, "Receiver lost fortress capture duration")
assert(observed.heldCapturerName == player, "the observer lost the capturer of the held state")
sync:OnReceiveOutpostState(heldPayload, player, "CHANNEL")
sync:OnReceiveLeaderboardOutpostTenant(tenantPayload, player, "CHANNEL")
sync:OnReceiveLeaderboardOutpostTenant(tenantPayload, player, "CHANNEL")
assert(lb:GetOutpostCaptureCountRow("badlands", "Fortress Guild", "global").count == 1,
    "OP/LO replay inflated fortress captures")
local keeps = lb:GetSortedGuildKeeps()
assert(#keeps == 1 and #lb:GetSortedOutposts() == 0)
assert(keeps[1].capturer == player, "the keep row does not name its capturer")
assert(not op:IsRecaptureTerminalAllowed(observed, observed.claimedAt + 300, site),
    "Fortress terminal accepted at the outpost duration")
assert(op:IsRecaptureTerminalAllowed(observed, observed.claimedAt + 600, site))
op:ResetOutpostsForCampaign()
assert(op:GetState("badlands").status == "neutral")
assert(#lb:GetSortedGuildKeeps() == 0, "Campaign reset retained fortress captures")
print("Fortress remote OP/LO replay, capturer-only claims, terminal timing and campaign reset OK")

-- Map/minimap tooltips and the fortress HUD must expire remote observations
-- like the shared engine, without inventing a neutral/captured network event.
local tooltipSite = gk:GetSite("wetlands")
local tooltipState = op:GetState("wetlands")
tooltipState.status, tooltipState.ownerGuild, tooltipState.ownerFaction = "in_progress", "Attack Guild", "Horde"
tooltipState.holdTimeElapsed, tooltipState.holdTimeRequired = 300, 600
tooltipState.updatedAt = now
local observedAt = now
local function activeTooltip()
    return gk:IsKeepCaptureInProgress(tooltipState, "wetlands")
end
assert(activeTooltip(), "Fresh fortress assault hidden")
assert(gk:GetKeepCaptureMapLabel(tooltipState, "wetlands"), "Fresh capture label missing")
assert(not gk:IsKeepNeutralForDisplay(tooltipState, "wetlands"))
now = observedAt + 330
assert(activeTooltip(), "Fortress observation expired before remaining time plus buffer")
now = now + 1
assert(not activeTooltip(), "Expired fortress still appears to be capturing in tooltip/HUD")
assert(not gk:GetKeepCaptureMapLabel(tooltipState, "wetlands"), "Expired capture label remained visible")
assert(gk:IsKeepNeutralForDisplay(tooltipState, "wetlands"), "Expired unowned site lacks neutral presentation")
tooltipState.previousOwnerGuild, tooltipState.previousOwnerFaction = "Defender Guild", "Alliance"
assert(not gk:IsKeepNeutralForDisplay(tooltipState, "wetlands"), "Expired assault hid its previous defender")
assert(gk:GetKeepDisplayTenant(tooltipState, "wetlands") == "Defender Guild")
assert(tooltipState.status == "in_progress" and tooltipState.updatedAt == observedAt,
    "Presentation mutated the remote gameplay state")
tooltipState.updatedAt = now
assert(activeTooltip(), "Fresh heartbeat did not restore capture presentation")
-- A live assault keeps the holder's name on the map; the assault is a line of its own.
assert(op:GetOutpostMapSubtitle(tooltipState, tooltipSite) == "Defender Guild",
    "a live assault hid the holder on the map")
assert(op:IsOutpostCaptureLive(tooltipState, tooltipSite), "live assault not seen")
tooltipState.previousOwnerGuild = ""
assert(op:GetOutpostMapSubtitle(tooltipState, tooltipSite) == (Overlord.L.OUTPOST_NEUTRAL or "Unclaimed"),
    "an assault on a free site did not say it is free")
tooltipState.previousOwnerGuild = "Defender Guild"
do
    local src = io.open("MapMarkersKeep.lua", "rb"):read("*a")
    assert(src:find("local live = Overlord.GuildKeep.GetKeepCaptureMapLabel", 1, true)
        and src:find("    if live then return live end", 1, true),
        "the keep's siege line does not carry the assault")
    assert(select(2, src:gsub('GameTooltip:AddLine%(L%.[A-Z_]*CAPTURING or "Capturing%.%.%."%, 1, 0%.55, 0%.2%)', "")) == 4,
        "the four keep/outpost tooltips do not add the assault after the holder")
    local ctl = io.open("OutpostControl.lua", "rb"):read("*a")
    assert(not ctl:find(".. L.OUTPOST_CAPTURE_LOST)", 1, true)
        and select(2, ctl:gsub("string%.format%(L%.OUTPOST_CAPTURE_LOST, OP:GetDisplayName%(site%)%)", "")) == 2,
        "capture lost does not name its site")
    for _, f in ipairs({ "Locales.lua", "Locales_ptBR.lua", "Locales_zhCN.lua" }) do
        local s = io.open(f, "rb"):read("*a")
        local n = 0
        for v in s:gmatch('\nL%.OUTPOST_CAPTURE_LOST%s*=%s*"([^"]*)"') do
            n = n + 1
            assert(select(2, v:gsub("%%s", "")) == 1, f .. ": capture lost without one %s: " .. v)
        end
        assert(n >= 1, f .. ": no capture lost line")
    end
end
tooltipState.updatedAt = now - 3600
tooltipState.holdAuthorityLocal, tooltipState.isHolding = true, true
assert(activeTooltip(), "Local authoritative capture expired like a remote observation")
tooltipState.isHolding, tooltipState.isPaused = false, true
assert(activeTooltip(), "Local paused capture disappeared")
op:ResetOutpostsForCampaign()
print("Fortress presentation: remote expiry, defender/neutral fallback, fresh heartbeat and local authority OK")

-- 1.5.1: the player who took an outpost is kept with the held state (never shown,
-- never required yet); a name that would break the wire format is refused.
do
    op:ResetOutpostsForCampaign()
    local st = op:GetState("silverpine")
    assert(op:CompleteCapture("silverpine", "Named Guild", "Alliance", nil, nil, true, "Capper Tester"),
        "fixture capture refused")
    assert(st.heldCapturerName == "Capper Tester", "the capturer was not kept with the held state")
    assert(op:NormalizeHeldCapturerName("Bad:Name") == nil and op:NormalizeHeldCapturerName("X") == nil,
        "an unsafe capturer name was accepted")
    op:ResetOutpostsForCampaign()
    assert(op:GetState("silverpine").heldCapturerName == nil, "the capturer survived the campaign reset")
end
print("Outpost held capturer: kept on capture, sanitized, cleared at reset")

-- 2.2.2: two guild mates hold the square together; the mate's signed capture reached our
-- ledger first: finishing our own hold takes the mate's capture, never a second signature
-- (two events for one take, or a capturer that depended on arrival order).
do
    op:ResetOutpostsForCampaign()
    guild, faction, Overlord.PlayerFaction = "Mate Guild", "Alliance", "Alliance"
    local st, site = op:GetState("silverpine"), op:GetSite("silverpine")
    -- Our hold, as StartHold leaves it (its own gates are tested elsewhere).
    st.status, st.ownerGuild, st.ownerFaction, st.pool = "in_progress", "Mate Guild", "Alliance", "global"
    st.holdAuthorityLocal, st.isHolding, st.isPaused, st.holdTimeElapsed = true, true, false, 0
    st.holdTimeRequired = op:GetDefaultHoldTimeRequired(st, site)
    st.updatedAt = now
    local mateAt = now + 1
    assert(lb:RecordOutpostCapture("silverpine", "Mate Guild", "Alliance", mateAt, "global", "Mate Tester"),
        "fixture mate capture refused by the ledger")
    local before = assert(lb:GetOutpostCaptureCountRow("silverpine", "Mate Guild", "global")).count
    sent = {}
    local required = st.holdTimeRequired or 300
    now = now + required
    control:UpdateHoldTimer("silverpine", st, site, required, true)
    assert(st.status == "held" and st.ownerGuild == "Mate Guild" and st.claimedAt == mateAt
        and not st.holdAuthorityLocal, "the second mate did not take the first one's capture")
    assert(st.heldCapturerName == "Mate Tester", "capturer: " .. tostring(st.heldCapturerName))
    assert(lb:GetOutpostCaptureCountRow("silverpine", "Mate Guild", "global").count == before,
        "the second mate signed a second capture")
    for _, message in ipairs(sent) do assert(message[1] ~= "OC", "a second capture was announced") end
    op:ResetOutpostsForCampaign()
end
print("Outpost guild mates: the second to finish takes the first one's signed capture")

-- 2.8.3: a keep is taken by at least KEEP_MIN_PLAYERS (5) players of our faction on its square.
-- Fewer: no start (and the chat says how many are needed and how many are counted); a capture
-- under way falls back while short, on the square, without the "left" line; it never completes
-- short-handed and ends at zero. Raid mates are counted by their map position.
do
    op:ResetOutpostsForCampaign()
    assert(control.KEEP_MIN_PLAYERS == 5)
    guild, faction, Overlord.PlayerFaction = "Raid Guild", "Alliance", "Alliance"
    local site, st = gk:GetSite("badlands"), op:GetState("badlands")
    local L = Overlord.L
    -- The line exists in all 7 languages with its three slots (keep, needed, counted), in order;
    -- the tutorial says 5 in all 7.
    local english, lines = nil, 0
    for _, f in ipairs({ "Locales.lua", "Locales_ptBR.lua", "Locales_zhCN.lua" }) do
        local s = io.open(f, "rb"):read("*a")
        for v in s:gmatch('\nL%.FORTRESS_NEEDS_PLAYERS%s*=%s*"([^"]*)"') do
            lines = lines + 1
            english = english or v
            local slots = {}
            for slot in v:gmatch("%%(.)") do slots[#slots + 1] = slot end
            assert(table.concat(slots) == "sdd", f .. ": keep line slots: " .. v)
        end
    end
    assert(lines == 7, "keep line in " .. lines .. " languages")
    local guide = io.open("GuideLocales.lua", "rb"):read("*a")
    local bodies = 0
    for body in guide:gmatch('GUIDE_GUILD_KEEP_BODY = "([^"]*)"') do
        bodies = bodies + 1
        local bullet = body:match("\\n%- [^\\]*\\n(%- [^\\]*)")
        assert(bullet and bullet:find("5", 1, true), "tutorial keep bullet without 5: " .. tostring(bullet))
        local slots = {}
        for slot in body:gmatch("%%(.)") do slots[#slots + 1] = slot end
        assert(table.concat(slots) == "sd", "tutorial keep body slots changed")
    end
    assert(bodies == 7, "tutorial keep body in " .. bodies .. " languages")
    L.FORTRESS_NEEDS_PLAYERS = L.FORTRESS_NEEDS_PLAYERS or english
    local mates, said = 0, {}
    local saved = { IsInRaid = IsInRaid, UnitExists = UnitExists, UnitIsUnit = UnitIsUnit, UnitGUID = UnitGUID,
        UnitIsConnected = UnitIsConnected, UnitInPhase = UnitInPhase, print = Overlord.PrintNotification,
        GetZone = Overlord.Fronts.GetZone }
    -- (No front in this harness: the keep is a standalone open-world site.)
    Overlord.Fronts.GetZone = function() return nil end
    local function mateIndex(u) return tonumber(type(u) == "string" and u:match("^raid(%d+)$") or nil) end
    IsInRaid = function() return mates > 0 end
    UnitExists = function(u) if u == "player" then return true end local i = mateIndex(u) return i ~= nil and i <= mates end
    UnitIsUnit = function(a, b) return a == b end
    UnitGUID = function(u) if u == "player" then return "Player-1-TEST" end local i = mateIndex(u) return i and ("Player-1-MATE" .. i) or nil end
    UnitIsConnected = function() return true end
    UnitInPhase = function() return true end
    Overlord.PrintNotification = function(_, msg) said[#said + 1] = msg end
    local function count(fmtKey)
        local head = assert(L[fmtKey]:match("^%%s(.-)%%d"), "unexpected " .. fmtKey)
        local n = 0
        for _, m in ipairs(said) do if m:find(head, 1, true) then n = n + 1 end end
        return n
    end
    local function step(dt) now = now + dt; control:Update(dt) end
    -- 4 of us (3 mates): no start, one line naming 5 and 4.
    mates = 3
    step(3)
    assert(st.status ~= "in_progress" and not st.isHolding, "a keep started with 4 players")
    local want = string.format(L.FORTRESS_NEEDS_PLAYERS, op:GetDisplayName(site), 5, 4)
    local found = false
    for _, m in ipairs(said) do if m:find(want, 1, true) then found = true end end
    assert(found, "the keep line does not say 5 needed, 4 counted")
    for _ = 1, 30 do step(3) end
    assert(st.status ~= "in_progress" and count("FORTRESS_NEEDS_PLAYERS") == 1,
        "the keep line repeats while short-handed: " .. count("FORTRESS_NEEDS_PLAYERS"))
    -- 5 of us: it starts and rises.
    mates = 4
    step(3)
    assert(st.status == "in_progress" and st.isHolding and st.holdAuthorityLocal, "a keep did not start with 5")
    for _ = 1, 33 do step(3) end
    local high = st.holdTimeElapsed
    assert(high >= 90 and not st.isPaused, "a keep with 5 did not progress: " .. tostring(high))
    -- Down to 4: it falls back, on the square, with its heartbeat; no "left" line.
    mates, sent = 3, {}
    for _ = 1, 10 do step(3) end
    assert(st.status == "in_progress" and st.isPaused and st.holdTimeElapsed < high,
        "a short-handed keep did not fall back")
    assert(high - st.holdTimeElapsed <= 31, "a short-handed keep fell faster than 1 s/s")
    local beat = false
    for _, message in ipairs(sent) do if message[1] == "OP" then beat = true end end
    assert(beat, "a falling keep stopped its heartbeat")
    if L.LEFT_ZONE then
        local leftHead = L.LEFT_ZONE:match("^%%s(.-)%%") or L.LEFT_ZONE:sub(4, 20)
        for _, m in ipairs(said) do assert(not m:find(leftHead, 1, true), "short-handed keep said 'left': " .. m) end
    end
    assert(count("FORTRESS_NEEDS_PLAYERS") == 2, "the keep line was not said on falling short")
    -- Back to 5: it resumes from where it fell.
    local low = st.holdTimeElapsed
    mates = 4
    step(3); step(3)
    assert(not st.isPaused and st.holdTimeElapsed > low, "a keep back to 5 did not resume")
    -- Short at the very end: it never completes with 4.
    st.holdTimeElapsed = st.holdTimeRequired - 1
    mates = 3
    for _ = 1, 3 do step(3) end
    assert(st.status == "in_progress" and st.holdTimeElapsed < st.holdTimeRequired, "a keep completed with 4")
    -- Short until zero: the capture is lost.
    st.holdTimeElapsed = 5
    for _ = 1, 4 do step(3) end
    assert(st.status ~= "in_progress" and not st.isHolding, "a short-handed keep never ended")
    -- With 5 to the end: taken.
    mates = 4
    step(3)
    assert(st.status == "in_progress", "a keep did not restart with 5")
    for _ = 1, 210 do step(3) end
    assert(st.status == "held" and st.ownerGuild == "Raid Guild", "a keep held by 5 was not taken: " .. tostring(st.status))
    -- A guild mate outside the group (he counts himself alone) on the keep while the group holds it:
    -- he stays an observer of the group's hold (resumed, he would fall back alone, refuse the
    -- group's heartbeats and send a release). Counting 5, he resumes it as before.
    op:ResetOutpostsForCampaign()
    st = op:GetState("badlands") -- (the reset makes new state tables)
    local function groupHold()
        st.status, st.ownerGuild, st.ownerFaction, st.pool = "in_progress", "Raid Guild", "Alliance", "global"
        st.holdAuthorityLocal, st.isHolding, st.isPaused, st.isContested = false, false, false, false
        st.holdTimeElapsed, st.holdTimeRequired, st.updatedAt = 100, 600, now
    end
    mates, sent = 0, {}
    groupHold()
    for _ = 1, 3 do step(3); st.updatedAt = now end
    assert(st.status == "in_progress" and not st.isHolding and not st.holdAuthorityLocal,
        "a mate counted alone took over the group's keep hold")
    assert(st.holdTimeElapsed == 100, "a mate counted alone changed the group's keep hold")
    for _, message in ipairs(sent) do assert(message[1] ~= "OP", "a mate counted alone sent the keep state") end
    mates = 4
    step(3)
    assert(st.isHolding and st.holdAuthorityLocal and st.holdTimeElapsed >= 100,
        "a mate counting 5 did not resume the group's keep hold: " .. tostring(st.status) .. " " .. tostring(st.isHolding) .. " " .. tostring(st.holdAuthorityLocal) .. " " .. tostring(st.holdTimeElapsed) .. " " .. tostring(st.ownerGuild))
    -- Outposts: one player, as before.
    mates = 0
    local ost, osite = op:GetState("silverpine"), op:GetSite("silverpine")
    assert(not osite.isFortress)
    -- (Our hold as StartHold leaves it: the player stands on the keep's map here.)
    ost.status, ost.ownerGuild, ost.ownerFaction, ost.pool = "in_progress", "Raid Guild", "Alliance", "global"
    ost.holdAuthorityLocal, ost.isHolding, ost.isPaused, ost.holdTimeElapsed = true, true, false, 0
    ost.holdTimeRequired, ost.updatedAt = op:GetDefaultHoldTimeRequired(ost, osite), now
    now = now + ost.holdTimeRequired
    control:UpdateHoldTimer("silverpine", ost, osite, ost.holdTimeRequired, true)
    assert(ost.status == "held", "an outpost no longer completes solo: " .. tostring(ost.status))
    IsInRaid, UnitExists, UnitIsUnit, UnitGUID = saved.IsInRaid, saved.UnitExists, saved.UnitIsUnit, saved.UnitGUID
    UnitIsConnected, UnitInPhase, Overlord.PrintNotification = saved.UnitIsConnected, saved.UnitInPhase, saved.print
    Overlord.Fronts.GetZone = saved.GetZone
    op:ResetOutpostsForCampaign()
end
print("Keep minimum: 5 to start, falls back below 5 on the square, never completes short, told once; outposts solo")

-- 2.8.5: two guilds of one faction start on a site in the same second. The guild that comes first
-- keeps the capture, the other gives its hold up, sends nothing and follows; only for a group
-- member of that guild, between two holds just started. One second, two captures: the map follows
-- the ledger.
do
    local saved = { IsInGroup = IsInGroup, UnitIsUnit = UnitIsUnit, IsInRaid = IsInRaid, UnitExists = UnitExists, print = Overlord.PrintNotification,
        name = Overlord.SafeGetUnitName, info = Overlord.SafeGetGuildInfo, key = sync.GetCaptureContributorDedupKey,
        relay = sync.IsUnauthenticatedRelayOrigin, reinforce = Overlord.Ressources,
        trusted = sync.IsStrategicSiteSenderTrusted }
    guild, faction, Overlord.PlayerFaction = "Guild Two", "Alliance", "Alliance"
    -- (The line in all 7 languages, its two slots in order.)
    local lines = 0
    for _, f in ipairs({ "Locales.lua", "Locales_ptBR.lua", "Locales_zhCN.lua" }) do
        for v in io.open(f, "rb"):read("*a"):gmatch('\nL%.OUTPOST_YIELDED%s*=%s*"([^"]*)"') do
            lines = lines + 1
            local _, slots = v:gsub("%%s", "")
            assert(slots == 2 and not v:find("%%[^s]"), f .. ": " .. v)
            Overlord.L.OUTPOST_YIELDED = Overlord.L.OUTPOST_YIELDED or v
        end
    end
    assert(lines == 7, "yield line in " .. lines .. " languages")
    local said, inGroup, mateGuild, relayed, restored = {}, true, "Guild One", false, 0
    UnitIsUnit = function(a, b) return a == b end
    IsInGroup = function() return inGroup end
    IsInRaid = function() return false end
    UnitExists = function(u) return u == "player" or (u == "party1" and inGroup) end
    Overlord.SafeGetUnitName = function(_, u) return u == "player" and "Local Hero" or "Ally Mate" end
    Overlord.SafeGetGuildInfo = function(_, u) return u == "player" and guild or mateGuild end
    sync.GetCaptureContributorDedupKey = function(_, n) return n end
    sync.IsUnauthenticatedRelayOrigin = function() return relayed end
    sync.IsStrategicSiteSenderTrusted = function() return true end
    Overlord.PrintNotification = function(_, msg) said[#said + 1] = msg end
    local reduction = true
    Overlord.Ressources = { RestoreReinforce = function() restored = restored + 1 end,
        ConsumeCaptureReduction = function(_, required) return required - (reduction and 60 or 0), reduction end }
    local siteKey = "badlands"
    local st, site
    local function payload(g, hold, ts)
        return table.concat({ "v1:" .. siteKey, "in_progress", hold, g, "A", 0, 0, ts or now, 600, "global", 0, "", "", 0, 0, "Ally Mate" }, ":")
    end
    local function fresh(hold)
        op:ResetOutpostsForCampaign()
        now = now + 60
        st, site = op:GetState(siteKey), op:GetSite(siteKey)
        sent, said = {}, {}
        control:StartHold(siteKey, st, site)
        assert(st.status == "in_progress" and st.holdAuthorityLocal and st.ownerGuild == "Guild Two", "fixture hold did not start")
        st.holdTimeElapsed = hold or 1
        st.updatedAt = now
        sent, said = {}, {}
    end
    local function receive(g, hold, ts) sync:OnReceiveOutpostState(payload(g, hold, ts), "Ally Mate", "PARTY") end
    local function kept(what)
        assert(st.holdAuthorityLocal and st.isHolding and st.ownerGuild == "Guild Two", "gave up the hold: " .. what)
    end
    -- He gives up: no packet, the other guild's hold is followed, his gold attack comes back, told once.
    fresh()
    receive("Guild One", 2)
    assert(not st.holdAuthorityLocal and not st.isHolding and st.status == "in_progress"
        and st.ownerGuild == "Guild One" and st.ownerFaction == "Alliance" and st.holdTimeElapsed == 2,
        "the hold was not given up: " .. tostring(st.ownerGuild) .. " " .. tostring(st.holdTimeElapsed))
    assert(st.holdTimeRequired == 600 and st.opOfficialCapturerName == nil and st.opRelayCapturerName == "Ally Mate",
        "our own hold time or name stays on the other guild's hold")
    assert(#sent == 0, "a packet left on giving up: " .. tostring(sent[1] and sent[1][1]))
    assert(restored == 1, "the gold attack did not come back")
    assert(#said == 1 and said[1]:find("Guild One", 1, true), "not told once who captures")
    -- He counts for the others and starts nothing while that capture goes on.
    assert(not op:CanPlayerStartCapture(st, site), "a second capture may start next to the first")
    -- Without a gold attack nothing comes back; a mate's resumed hold never gives one either.
    reduction = false
    fresh()
    receive("Guild One", 2)
    assert(not st.holdAuthorityLocal and restored == 1, "a gold attack appeared from nothing")
    reduction = true
    fresh()
    st.isHolding, st.holdAuthorityLocal = false, false
    local shardGeom, state = op.IsPlayerInOutpostGeometry, control.KEEP_MIN_PLAYERS
    op.IsPlayerInOutpostGeometry = function() return true end
    control.KEEP_MIN_PLAYERS = 1
    local onMap = op.IsPlayerOnOutpostMap
    op.IsPlayerOnOutpostMap = function() return true, site end
    control:CheckPosition(0)
    op.IsPlayerOnOutpostMap = onMap
    assert(st.holdAuthorityLocal, "fixture: the mate's hold was not resumed")
    receive("Guild One", 2)
    assert(not st.holdAuthorityLocal and restored == 1, "a resumed hold gave a gold attack back")
    op.IsPlayerInOutpostGeometry, control.KEEP_MIN_PLAYERS = shardGeom, state
    -- The guild that comes first keeps its hold (so two never give up for each other), whatever the case.
    for _, other in ipairs({ "Guild Zed", "GUILD TWO" }) do
        fresh(); mateGuild = other
        receive(other, 2); kept("to " .. other)
    end
    -- Letter case decides nothing: the ledger's order is the lower-case name.
    mateGuild = "guild one"
    fresh(); receive("guild one", 2)
    assert(not st.holdAuthorityLocal, "lower case guild not judged by the ledger's order")
    -- A name that begins another one: in the ledger's order the longer one comes first.
    guild, mateGuild = "Guild Two", "Guild Two Elder"
    fresh(); receive(mateGuild, 2)
    assert(not st.holdAuthorityLocal, "two names alike are not judged by the ledger's order")
    guild, mateGuild = "Guild Two Elder", "Guild Two"
    op:ResetOutpostsForCampaign(); now = now + 60
    st, site = op:GetState(siteKey), op:GetSite(siteKey)
    control:StartHold(siteKey, st, site)
    receive("Guild Two", 2)
    assert(st.holdAuthorityLocal and st.ownerGuild == "Guild Two Elder", "the wrong one of two names alike gave up")
    guild, mateGuild = "Guild Two", "Guild One"
    -- Only two holds just started; not an old copy.
    local w = control.YIELD_WINDOW
    assert(w == 15)
    fresh(w + 1); receive("Guild One", 2); kept("ours was under way")
    fresh(w); receive("Guild One", w)
    assert(not st.holdAuthorityLocal, "the window ends too early")
    fresh(); receive("Guild One", w + 1); kept("theirs was under way")
    fresh(); receive("Guild One", 2, now - w - 1); kept("an old copy")
    -- Only a group member whose guild the roster confirms, of our faction, not a relay's copy.
    fresh(); mateGuild = "Guild Other"; receive("Guild One", 2); kept("a sender of another guild")
    mateGuild = "Guild One"
    fresh(); inGroup = false; receive("Guild One", 2); kept("a sender outside the group")
    inGroup = true
    fresh(); relayed = true; receive("Guild One", 2); kept("a relay's copy")
    relayed = false
    fresh()
    assert(not control:YieldToGuild(siteKey, st, "Guild One", "Horde", 2, now, "party1")); kept("the other faction")
    -- Only a member who stands on the square.
    local position = C_Map.GetPlayerMapPosition
    for _, at in ipairs({ { 0.9, 0.9 }, false }) do
        fresh()
        C_Map.GetPlayerMapPosition = function(...)
            if select(2, ...) ~= "party1" then return position(...) end
            return at and { GetXY = function() return at[1], at[2] end } or nil
        end
        receive("Guild One", 2); kept("a sender off the square")
    end
    C_Map.GetPlayerMapPosition = position
    -- Outposts: the same.
    siteKey = "silverpine"
    local keepMap = mapID
    mapID = op:GetSite(siteKey).mapID
    local square = op:GetOutpostSquares(op:GetSite(siteKey))[1]
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return square[1] / 100, square[2] / 100 end } end
    fresh(); receive("Guild One", 2)
    assert(not st.holdAuthorityLocal and st.ownerGuild == "Guild One", "an outpost hold was not given up")
    mapID, C_Map.GetPlayerMapPosition = keepMap, position
    -- One second, two guilds: the map follows the ledger's, locally; the other way it stays.
    siteKey = "badlands"
    for _, case in ipairs({ { "Guild Two", "Guild One" }, { "Guild One", "Guild Two" } }) do
        op:ResetOutpostsForCampaign()
        now = now + 3600
        assert(op:CompleteCapture("badlands", case[1], "Alliance", now, "global", nil, "First Hero"), "fixture capture refused")
        lb:RecordOutpostCapture("badlands", case[2], "Alliance", now, "global", "Second Hero")
        sent = {}
        op:HasStateAwaitingNetwork()
        st = op:GetState("badlands")
        assert(st.status == "held" and st.ownerGuild == "Guild One" and st.claimedAt == now and #sent == 0,
            "one second, two guilds: the map shows " .. tostring(st.ownerGuild))
        assert(st.heldCapturerName == (case[1] == "Guild One" and "First Hero" or "Second Hero"), "wrong capturer: " .. tostring(st.heldCapturerName))
        assert(not lb:OutpostLedgerAheadOfMap("badlands", st), "the map is still behind its ledger")
    end
    UnitIsUnit = saved.UnitIsUnit
    IsInGroup, IsInRaid, UnitExists, Overlord.PrintNotification = saved.IsInGroup, saved.IsInRaid, saved.UnitExists, saved.print
    Overlord.SafeGetUnitName, Overlord.SafeGetGuildInfo = saved.name, saved.info
    sync.GetCaptureContributorDedupKey, sync.IsUnauthenticatedRelayOrigin = saved.key, saved.relay
    sync.IsStrategicSiteSenderTrusted, Overlord.Ressources = saved.trusted, saved.reinforce
    op:ResetOutpostsForCampaign()
end
print("Two guilds start together: one gives its hold up and follows, nothing sent, gold back; one second follows the ledger")
