-- 2026-12-07 (KuYaMafY: his guild rode to its Tanaris keep, the assailants were on another layer):
-- a keep or outpost assault alert names the assailant's layer code, the one his OWN OP line of
-- this assault carried in its contested field ("0.<mark>"), or none. Every release reads that
-- field as "contested" only when it is exactly "1". Never a mark looked up by name, never a
-- contested line's or an old line's word. Real OP lines through OnReceiveOutpostState.
-- Also: the half-capture alert judges against the state before the assault, even when more lines
-- of the assault arrive before its half (the snapshot table is reused by every line).
assert(loadfile("tests/forever_outpost_assault_alert.test.lua"))()
local op, sync, shard = Overlord.Outpost, Overlord.Sync, Overlord.Shard
local L = Overlord.L
L.SHARD_ALERT_NAME_TAG = ", layer #%s"
L.SHARD_ALERT_NAME_TAG_OURS = ", layer #%s (yours)"
L.OUTPOST_ENEMY_ASSAULT_VS = "ASSAULT %s %s %s"
L.OUTPOST_ENEMY_ASSAULT = "ASSAULT %s %s"
local printed = {}
Overlord.PrintNotification = function(_, text) printed[#printed + 1] = text end
assert(type(sync.GetPriv) == "function" and sync:GetPriv().NoteLineMark, "fixture: priv.NoteLineMark not reachable")
assert(shard and shard.DisplayCode and shard:DisplayCode(482100137) == "OL137", "fixture: no layer codes")

local siteKey = "silverpine"
local now0 = time()
local clock = now0
time = function() return clock end
GetServerTime = time
GetTime = function() return clock - 1790016000 end
Overlord.ServerNow = time

-- An enemy assault line (Horde guild on the observer's site) with the given contested field and
-- capturer name, held for `held` seconds.
local function wire(guild, contested, capturer, held)
    local st = op:GetState(siteKey)
    local saved = {}
    for k, v in pairs(st) do saved[k] = v end
    st.status, st.ownerGuild, st.ownerFaction = "in_progress", guild, "Horde"
    st.holdTimeElapsed, st.claimedAt, st.updatedAt, st.pool = held or 160, clock, clock, "global"
    local payload = assert(sync:BuildOutpostPayload(siteKey))
    for k in pairs(st) do st[k] = nil end
    for k, v in pairs(saved) do st[k] = v end
    local f = {}
    for x in (payload .. ":"):gmatch("([^:]*):") do f[#f + 1] = x end
    -- v1 site status hold guild fac ca ex ts holdReq pool contested prevG prevF prevCa prevEx capturer
    assert(f[3] == "in_progress" and f[12] == "0" and #f == 17, "fixture: unexpected OP shape " .. payload)
    f[12], f[17] = contested, capturer or ""
    return table.concat(f, ":")
end
local function fresh(guild)
    -- The site after an abandoned assault (its clock ran out long ago: the next assault is a new
    -- one, told as such), past the alert's cooldown, no mark noted.
    clock = clock + 900
    local st = op:GetState(siteKey)
    for k in pairs(st) do st[k] = nil end
    st.status, st.ownerGuild, st.ownerFaction, st.pool = "in_progress", "Old Guild", "Horde", "global"
    st.claimedAt, st.updatedAt, st.holdTimeElapsed = clock - 5000, clock - 5000, 10
    local priv = sync:GetPriv()
    for k in pairs(priv.alertMarks or {}) do
        if k:sub(1, #siteKey + 3) == "op:" .. siteKey then priv.alertMarks[k] = nil end
    end
    for _, t in ipairs({ shard.knownShards, shard.saidMarks, shard.knownShardSaidAt, shard.knownShardUpdatedAt }) do
        for k in pairs(t) do t[k] = nil end
    end
    for i = #printed, 1, -1 do printed[i] = nil end
    return guild
end
local function siteSlots()
    local n = 0
    for k in pairs(sync:GetPriv().alertMarks or {}) do
        if k:sub(1, #siteKey + 3) == "op:" .. siteKey then n = n + 1 end
    end
    return n
end
local function lastAlert()
    for i = #printed, 1, -1 do
        if printed[i]:find("Enemy Tester", 1, true) or printed[i]:find("ASSAULT", 1, true)
            or printed[i]:find(siteKey, 1, true) then return printed[i] end
    end
    return printed[#printed]
end

-- 1. The assailant's own line carries his mark: the alert names his code, "First Last" only.
local g = fresh("Raiders One")
sync:OnReceiveOutpostState(wire(g, "0.482100137", "Enemy Tester-Forever"), "Enemy Tester-Forever", "CHANNEL")
assert(op:GetState(siteKey).status == "in_progress" and op:GetState(siteKey).isContested == false,
    "a line carrying a mark was not read as an uncontested assault")
assert(#printed > 0, "fixture: no alert printed")
local text = table.concat(printed, "\n")
assert(text:find("(Enemy Tester, layer #OL137)", 1, true), "the assailant's code is not printed: " .. text)
assert(not text:find("Enemy Tester-Forever", 1, true), "the name was not printed as First Last: " .. text)

-- 2. A contested line ("1") is contested, as for every release, and says nothing of the mark.
g = fresh("Raiders Two")
sync:OnReceiveOutpostState(wire(g, "1", "Enemy Tester"), "Enemy Tester", "CHANNEL")
assert(op:GetState(siteKey).isContested == true, "a contested line was not read as contested")
assert(not table.concat(printed, "\n"):find("layer #", 1, true), "a contested line printed a code")
assert(siteSlots() == 0, "a contested line noted a mark")

-- 3. A line of a release before this one ("0"): no code, and nothing noted of his mark.
g = fresh("Raiders Three")
shard:SetPlayerShard("Enemy Tester", 482100555, false, GetTime())
sync:OnReceiveOutpostState(wire(g, "0", "Enemy Tester"), "Enemy Tester", "CHANNEL")
assert(not table.concat(printed, "\n"):find("layer #", 1, true), "a line without a mark printed a code (looked up by name)")
assert(shard.saidMarks["Enemy Tester"] == 482100555, "a plain 0 overwrote the assailant's own word")

-- 4. "0.0": his own line says he holds no mark now. No code; his old word is replaced.
g = fresh("Raiders Four")
shard:SetPlayerShard("Enemy Tester", 482100555, false, GetTime())
sync:OnReceiveOutpostState(wire(g, "0.0", "Enemy Tester"), "Enemy Tester", "CHANNEL")
assert(not table.concat(printed, "\n"):find("layer #", 1, true), "a line saying 'no mark' printed a code")
assert(shard.saidMarks["Enemy Tester"] == 0, "his own 'no mark' did not replace his old word: " .. tostring(shard.saidMarks["Enemy Tester"]))

-- 5. A mark without a number, or a field that is not a mark: no code.
g = fresh("Raiders Five")
sync:OnReceiveOutpostState(wire(g, "0.482100000", "Enemy Tester"), "Enemy Tester", "CHANNEL")
assert(not table.concat(printed, "\n"):find("layer #", 1, true), "a mark without a number printed a code")
for _, bad in ipairs({ "0.-5", "0.12x", "0.99999999999", "2.482100137", "1.482100137" }) do
    g = fresh("Raiders Bad")
    sync:OnReceiveOutpostState(wire(g, bad, "Enemy Tester"), "Enemy Tester", "CHANNEL")
    assert(not table.concat(printed, "\n"):find("layer #", 1, true), "a malformed field printed a code: " .. bad)
    -- (Contested only when the field is exactly "1": the same map as every release draws.)
    assert(op:GetState(siteKey).isContested == false, "a field other than 1 was read as contested: " .. bad)
end

-- 5b. A capturer name the alert could never print (an escape code, digits): no slot is made for
-- it (any string made one, three minutes each; usual audit 2026-12-07).
for _, bad in ipairs({ "Enemy|cffTester", "Enemy9 Tester" }) do
    g = fresh("Raiders Odd")
    sync:OnReceiveOutpostState(wire(g, "0.482100137", bad), bad, "CHANNEL")
    assert(siteSlots() == 0, "an unprintable capturer name made a slot: " .. bad)
end

-- 5c. A line carrying a mark sent by another player than the assailant it names: no release
-- writes one, so it is forged. No slot, no code (2026-12-07).
g = fresh("Raiders Forged")
sync:OnReceiveOutpostState(wire(g, "0.482100999", "Enemy Tester"), "Forger Person", "CHANNEL")
assert(siteSlots() == 0, "a mark written into another player's line was noted")
assert(not table.concat(printed, "\n"):find("layer #", 1, true), "a forged line printed a code")

-- 5d. A made-up assailant per line fills no table: 32 per site at most (usual audit 2026-12-07).
g = fresh("Raiders Many")
for i = 1, 40 do
    local who = "Raider " .. string.char(65 + math.floor((i - 1) / 26)) .. string.char(97 + (i - 1) % 26) .. "x"
    sync:OnReceiveOutpostState(wire(g, "0.482100137", who), who, "CHANNEL")
end
assert(siteSlots() == 32, "the assailants of one site are not capped at 32: " .. siteSlots())

-- 6. A raid: every member's line names himself. One heard straight from him, another's through
-- the relay: the alert names the code of the member the site's state names, never another's.
g = fresh("Raiders Six")
sync:OnReceiveOutpostState(wire(g, "0.482100777", "Other Player"), "Other Player", "CHANNEL")
local realRelayed = sync.IsUnauthenticatedRelayOrigin
sync.IsUnauthenticatedRelayOrigin = function(_, who) return who == "Enemy Tester" end
clock = clock + 5
sync:OnReceiveOutpostState(wire(g, "0.482100137", "Enemy Tester"), "Enemy Tester", "CHANNEL")
sync.IsUnauthenticatedRelayOrigin = realRelayed
local st6 = op:GetState(siteKey)
assert(st6.opRelayCapturerName == "Enemy Tester", "fixture: the second member's line was not taken: " .. tostring(st6.opRelayCapturerName))
local tail6 = sync._OutpostCapturerTail(st6, siteKey)
assert(tail6 == " (Enemy Tester, layer #OL137)", "the named member's code is not printed: " .. tostring(tail6))
-- (A mark noted for another member is never printed for him.)
clock = clock + 5
sync:OnReceiveOutpostState(wire(g, "0", "Third Member"), "Third Member", "CHANNEL")
assert(not sync._OutpostCapturerTail(op:GetState(siteKey), siteKey):find("OL", 1, true), "another member's code was printed")
-- (Slots unused for three minutes go when the site's next line is noted.)
clock = clock + 200
sync:OnReceiveOutpostState(wire(g, "0.482100137", "Enemy Tester", 360), "Enemy Tester", "CHANNEL")
assert(siteSlots() == 1, "old slots of the site stayed: " .. siteSlots())

-- 7. The assailant's side: his own line carries his mark (MarkForSiteLine: never made nor
-- pinned for it); contested, the field stays "1"; an observer's line carries none.
do
    local called, give = 0, 482100137
    local real = shard.MarkForSiteLine
    shard.MarkForSiteLine = function() called = called + 1; return give end
    local realGetState, realFull = op.GetState, sync.GetPlayerFullName
    sync.GetPlayerFullName = function() return "Mine Tester-Forever" end
    local mine = { status = "in_progress", ownerFaction = Overlord.PlayerFaction, ownerGuild = "Raiders",
        holdAuthorityLocal = true, isHolding = true, updatedAt = clock, holdTimeElapsed = 10, pool = "global" }
    op.GetState = function() return mine end
    local function field12(p) local f = {} for x in (p .. ":"):gmatch("([^:]*):") do f[#f + 1] = x end return f[12], f[17] end
    local c, who = field12(assert(sync:BuildOutpostPayload(siteKey)))
    assert(c == "0.482100137" and who ~= "" and called >= 1, "the assailant's line does not carry his mark: " .. tostring(c))
    give = nil
    c = field12(sync:BuildOutpostPayload(siteKey))
    assert(c == "0.0", "a capturer without a mark did not say so: " .. tostring(c))
    give = 482100137
    mine.isContested = true
    c = field12(sync:BuildOutpostPayload(siteKey))
    assert(c == "1", "a contested line of the assailant is not plain 1: " .. tostring(c))
    mine.isContested = false
    called = 0
    mine.holdAuthorityLocal = false
    c, who = field12(sync:BuildOutpostPayload(siteKey))
    assert(called == 0 and c == "0" and who == "", "an observer's line read or carried a mark: " .. tostring(c))
    op.GetState, sync.GetPlayerFullName = realGetState, realFull
    shard.MarkForSiteLine = real
end

-- 7b. MarkForSiteLine itself: no mark, none is made; an unnumbered one gets its number; never a
-- pin (the raid's members still meet as one mark during the assault).
do
    local realActive, realCtx = Overlord.IsShardHelperActive, shard.SyncLocalContext
    Overlord.IsShardHelperActive = function() return true end
    shard.SyncLocalContext = function() return true end
    local savedMark, savedPin, savedQuiet = shard.currentShardID, shard._markPinnedUntil, shard._markQuietUntil
    shard._markQuietUntil, shard._markPinnedUntil = nil, nil
    shard.currentShardID = nil
    assert(shard:MarkForSiteLine() == nil and shard.currentShardID == nil, "a site line made a mark")
    shard.currentShardID = 482100000
    local m = shard:MarkForSiteLine()
    assert(m and m % 1000 >= 1 and math.floor(m / 1000) == 482100, "a site line's mark was not numbered: " .. tostring(m))
    assert(not shard:IsMarkPinned(), "a site line pinned the mark")
    -- (Each line confirms it: a mark older than RELEASE_SEC is not dropped mid-assault.)
    assert(shard._markConfirmedAt == GetTime(), "a site line did not confirm the mark")
    shard.currentShardID, shard._markPinnedUntil, shard._markQuietUntil = savedMark, savedPin, savedQuiet
    Overlord.IsShardHelperActive, shard.SyncLocalContext = realActive, realCtx
end

-- 8. Half-capture alert: more lines of the same assault arrive before its half; the alert still
-- judges against the site as it was before the assault (it was never printed on that path).
do
    local timers = {}
    local savedAfter = C_Timer.After
    C_Timer.After = function(delay, fn) timers[#timers + 1] = { delay = delay, fn = fn } end
    g = fresh("Raiders Half")
    local start = clock
    sync:OnReceiveOutpostState(wire(g, "0.482100137", "Enemy Tester", 10), "Enemy Tester", "CHANNEL")
    assert(#timers >= 1, "fixture: no wait for the half")
    local half = timers[#timers]
    for i = 1, 6 do
        clock = start + i * 10
        sync:OnReceiveOutpostState(wire(g, "0.482100137", "Enemy Tester", 10 + i * 10), "Enemy Tester", "CHANNEL")
    end
    for i = #printed, 1, -1 do printed[i] = nil end
    clock = start + half.delay
    half.fn()
    local said = table.concat(printed, "\n")
    assert(said:find("Raiders Half", 1, true), "the half-capture alert was not printed after more lines of the assault")
    assert(said:find("layer #OL137", 1, true), "the half-capture alert did not name the assailant's code: " .. said)
    C_Timer.After = savedAfter
end

-- 9. Our map took the assault on OUR guild's site from a map page before any of its lines (no
-- alert there): its first line still tells the defender, once.
do
    L.OUTPOST_DEFENDER_UNDER_ATTACK = "DEFEND %s %s"
    L.OUTPOST_DEFENDER_UNDER_ATTACK_BY = "DEFEND %s %s %s"
    g = fresh("Raiders Nine")
    local st = op:GetState(siteKey)
    st.ownerGuild, st.ownerFaction, st.updatedAt, st.claimedAt, st.holdTimeElapsed = g, "Horde", clock - 20, clock - 160, 140
    st.previousOwnerGuild, st.previousOwnerFaction = "Observer Guild", "Alliance"
    st.previousClaimedAt, st.previousExpiresAt = clock - 3600, clock + 86400
    sync:OnReceiveOutpostState(wire(g, "0.482100137", "Enemy Tester", 160), "Enemy Tester", "CHANNEL")
    local said = table.concat(printed, "\n")
    assert(said:find("DEFEND", 1, true), "a defender whose map knew the assault was not told: " .. said)
    assert(said:find("layer #OL137", 1, true), "the defender's alert did not name the assailant's code: " .. said)
    local count = select(2, said:gsub("DEFEND", ""))
    clock = clock + 10
    sync:OnReceiveOutpostState(wire(g, "0.482100137", "Enemy Tester", 170), "Enemy Tester", "CHANNEL")
    assert(select(2, table.concat(printed, "\n"):gsub("DEFEND", "")) == count, "the defender was told twice")
    -- (The same, heard before the half: told at the half. Another site: one alert per assault.)
    local timers = {}
    local savedAfter = C_Timer.After
    C_Timer.After = function(delay, fn) timers[#timers + 1] = { delay = delay, fn = fn } end
    local firstKey = siteKey
    for key in pairs(Overlord.OutpostSites) do
        if key ~= firstKey then siteKey = key break end
    end
    g = fresh("Raiders Ten")
    st = op:GetState(siteKey)
    st.ownerGuild, st.ownerFaction, st.updatedAt, st.claimedAt, st.holdTimeElapsed = g, "Horde", clock - 5, clock - 10, 5
    st.previousOwnerGuild, st.previousOwnerFaction = "Observer Guild", "Alliance"
    st.previousClaimedAt, st.previousExpiresAt = clock - 3600, clock + 86400
    sync:OnReceiveOutpostState(wire(g, "0.482100137", "Enemy Tester", 10), "Enemy Tester", "CHANNEL")
    assert(not table.concat(printed, "\n"):find("DEFEND", 1, true), "told before the half")
    local half = assert(timers[#timers], "fixture: no wait for the half")
    clock = clock + half.delay
    half.fn()
    said = table.concat(printed, "\n")
    assert(said:find("DEFEND", 1, true), "a defender whose map knew the assault was not told at the half: " .. said)
    siteKey = firstKey
    C_Timer.After = savedAfter
end

print("Keep assault mark: the assailant's own line carries his code, contested stays 1, half alerts restored OK")
