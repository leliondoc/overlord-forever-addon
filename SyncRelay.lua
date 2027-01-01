-- Overlord relay (was "BetaNetwork" until 1.8.0; wire kinds BR/BF unchanged):
-- bounded store-and-forward over group/channel, the guild (SyncGuild.lua) and Battle.net.
-- The last hop is authenticated by WoW/BNet. Earlier authors are vouched for by
-- that peer, not cryptographically authenticated by Blizzard. Keep the original
-- author when dispatching so relays never manufacture additional witnesses.
local addon = Overlord
local sync = addon.Sync
local net = { peers = {}, stats = { sent = 0, received = 0, dropped = 0 } }
addon.Relay = net
local allowed = {}
for kind in ("NH SR K EK C ZS ZR ZA CB NR NC NA FA FK LK LR LC LO LOC TV MN MS OP OC SH HR HB HA CR CA GR GY GI FC CH GW GE GP GX GD GM AC AQ AL BC SQ SL LW"):gmatch("%S+") do
    allowed[kind] = true
end
-- AC/AQ/AL: the Gurubashi Arena (Arena.lua), a capture broadcast and its point-to-point catch-up.
-- SQ/SL (2.9.0): the catch-up of the side boards (SideBoards.lua). Everything said of the arena below
-- holds for them (ARENA.kinds).
-- BC: a city leader slain and the guilds of the assault (CityBosses.lua), in turn with our kills (never URGENT).
-- LW: an ally whose game shows an enemy capturer (LayerGate.lua), sent as they are; own faction only.
-- CH: a call for help (HelpCall.lua), own faction only, in turn with our kills (never URGENT).
-- ZD (2.4.0: defenders a capturer cannot see, ZoneDefense.lua) is read and passed on only while
-- ZoneDefense.HOLDS_CAPTURES is on: off, it means nothing, and nobody's relay pays for it. A relay
-- before 2.4.0 neither reads nor passes it on.
allowed.ZD = (addon.ZoneDefense ~= nil and addon.ZoneDefense.HOLDS_CAPTURES == true) or nil
function net:CarryZoneDefense(on) allowed.ZD = on == true or nil end
local MAX_PACKET, MAX_PATH, TTL = 3600, 4, 120
-- Channel/group fragment size. An addon message carries 255 bytes: "BF:" plus
-- "<id>:<part>:<count>:" leave room for ~228 bytes of packet, but clients up to
-- 1.8.0 refuse a piece longer than 170. Two steps so no version stops reading the
-- others: receivers accept up to FRAGMENT_RECEIVE_MAX since 1.8.1; the sending size
-- went up in 2.0.8 (below), once 1.8.0 was gone. A relayed capture (~185 bytes of
-- wire) now fits one channel message instead of two.
-- 2.0.8 (launch floor, every peer >= 2.0.8): 200. "BF:" + "<id>:<part>:<count>:" stays
-- under 255 with it (tests/forever_front_mark.test.lua), and every relayed C/ZS carries
-- the 7-byte front mark: measured over every point id, names of 8-24 characters and 1-3
-- hops, 170 with the mark cost 6.4 % more fragments, 200 costs 23 % fewer than 2.0.7.
local FRAGMENT_CHUNK, FRAGMENT_RECEIVE_MAX = 200, 230
-- A legal packet (<= MAX_PACKET bytes) needs at most 18 pieces of 200 bytes.
local MAX_FRAGMENTS = 24
-- A legal multi-fragment relay packet can span more than 15 seconds at the
-- reserved 300 B/s share while urgent traffic is continuous. Expire stalled
-- assemblies by inactivity and always by the packet's maximum lifetime.
local ASSEMBLY_IDLE_TIMEOUT = 30
local MAX_BRIDGE_FRIENDS = 5
local MAX_QUEUE = 128
-- Every player re-broadcasts each held outpost every 120 s: an identical routine
-- state is relayed once per 10 min per hop (was 1 min). Any change has a new
-- payload and passes at once.
local ROUTINE_FORWARD_SEC = 600
-- A state changed less than 10 min ago (claimedAt/ts) keeps the old 60 s window:
-- if its first relayed copy was evicted under saturation, the next copy may pass.
local ROUTINE_FRESH_FORWARD_SEC, ROUTINE_FRESH_AGE = 60, 600
-- A capture in progress is ticked every 5 s by EVERY player in the area, and each
-- origin's ticks were relayed. A relayed tick never counts as capture-credit
-- evidence (direct copies only), so far peers only need the site's progress:
-- one forward per (site, attacking guild, faction) per OP_PROGRESS_FORWARD_SEC,
-- whichever origin. A new attacker has another key and passes at once.
local OP_PROGRESS_FORWARD_SEC = 15
local routineForwarded, routineForwardedOrder = {}, {}
-- 2.5.5: the fight brackets (FK, the "Recent activity" panel) have a share of the relay's
-- bytes: FK_SHARE_RATE a second, counted over windows of FK_SHARE_WINDOW. Past it, a bracket
-- relayed for somebody else is not passed on (our own panel still takes it, and our own
-- announcements always leave: they are counted in the share, never held back by it).
-- They had none: on a busy evening, on a client that is the only bridge between the factions
-- (25 neighbours), FK was 45 % of the bytes the relay sent and 3,360 of the 3,610 packets it
-- refused or lost, 169 packets were displaced and 265 expired in the queue. The storm feeds
-- itself (a late bracket makes more players announce: 260 announcements for six battles with
-- no delay, 912 with every whisper 30 s late, 150 whole clients), so the bytes it may take
-- are bounded here, whatever its cause. An ordinary client stays far under the share (about
-- 20 B/s of FK in that bench): only a hub is held to it. The panel of the players behind a
-- hub is then later on such an evening; captures, outposts and the ranking keep their room.
-- A bracket left out here is not queued; another copy of the same packet reaching us later
-- (another neighbour's, or the one a friend of the other faction hands us) is weighed again,
-- and passes if the share has room by then. Else its zone is told again by the next size or
-- the next refresh, minutes later at most, or by another way round the hub.
-- A bracket that has just come from the other faction over Battle.net (crossFrom) has room of
-- its own, up to twice the share in all: we may be its only way in, and our own side's
-- chatter must not close that door. (Still bounded: 300 B/s of the 1,000 at the very most.)
-- The bytes are counted when they leave, not when they are queued: what waits when the share
-- is reached still leaves, so a window may run over, and the next one starts from there.
-- (Fields: this file's main chunk is kept away from the limit of locals.)
-- (Windows of 30 s: six battles crossing a size together make a burst, which a window of
-- 10 s cut on ordinary clients, 1,071 forwards in that bench; the average is what is bounded.)
-- One neighbour may hand us FK_GATEWAY_MAX brackets to pass on per window, whoever it says
-- their authors are (the game names who whispered a packet to us; an author's name is only
-- written in it): a single client cannot use up the share of everybody else.
net.FK_SHARE_RATE, net.FK_SHARE_WINDOW, net.FK_GATEWAY_MAX = 150, 30, 8
-- True once the bytes of FK sent in the running window have used the share (`times` the share
-- for a bracket that has just crossed the factions), or once `gateway`, the neighbour that
-- handed us this bracket, has had its count of the window.
function net:FightShareSpent(times, gateway)
    local row = self.kindStats and self.kindStats.FK
    local sent = row and tonumber(row.bytes) or 0
    local now, share = GetTime(), self.fightShare
    if not share or now - share.at >= self.FK_SHARE_WINDOW or sent < share.base then
        share = { at = now, base = sent }
        self.fightShare = share
    end
    if type(gateway) == "string" then
        local by = share.by
        if not by then
            by = {}
            share.by = by
        end
        local key = gateway:lower()
        by[key] = (by[key] or 0) + 1
        if by[key] > self.FK_GATEWAY_MAX then return true end
    end
    return sent - share.base >= self.FK_SHARE_RATE * self.FK_SHARE_WINDOW * (tonumber(times) or 1)
end
local CATCHUP_QUEUE = 16
local PAGED_QUEUE = 4
local MAP_CATCHUP_EXTRA = 2
local MAP_RELAY_BATCH = 32
local CATCHUP_RATE = 300
local STATE_QUEUE, STATE_RATE = 24, 250
-- Ordinary packets (routine outpost/fortress states, guild/class requests, alerts)
-- are served after urgent ones. A continuous stream of relayed presence/progress
-- kept them waiting until the 120 s TTL expired; after this wait one of them goes
-- first. Terminal events (C, ZR, OC, TV...) still always pass before.
local BULK_MAX_WAIT = 20
-- ... but at most one such aged packet per second. Under overload every bulk item
-- is older than 20 s: unbounded, this inverted priorities for good and the urgent
-- lane (relayed presence included) stopped draining, so far peers lost their route.
local BULK_AGED_SERVE_INTERVAL = 1
local lastBulkAgedServeAt = -1000
-- Presence keeps routes (and the ~lp6 capability) alive for direct catch-up.
-- Ordinary traffic may take back a borrowed presence slot only while presence
-- holds more than half the queue: below that floor a busy hop evicted every
-- relayed NH before it left and far peers lost their route for good.
local PRESENCE_RECLAIM_FLOOR = 64
-- All four lanes share the same 1,000 B/s budget and 128-packet bound.
-- Addressed ranking/map data has a 300 B/s service share; bounded VB
-- snapshots have 250 B/s. Presence and timer updates use the remainder.
local URGENT = {}
-- HR/HA are the tiny catch-up requests and acknowledgements (one every few
-- minutes). Broadcast legacy controls remain urgent; addressed exchanges use
-- the reserved lane below, including their requests and acknowledgements.
for kind in ("NH SH C ZS ZR ZD CB OP OC TV FC GE GP GX GD GM HR HA"):gmatch("%S+") do
    URGENT[kind] = true
end
-- 2.0.1 map news: a broadcast partial map of one to three pages (the shape that
-- Sync:ChannelCarries lets on the channel). Any other partial map stays background.
function net.IsMapNews(p)
    return p ~= nil and p.kind == "ZA" and (p.target == nil or p.target == "*")
        and type(p.payload) == "string" and p.payload:match("^@P%-%d+%-%d+:%d+:[1-3]|") ~= nil
end
-- A victory (TV): who won, and the front (or the one at the gates of the city that fell). Read from the
-- outcome digit of its register ("E"/"K" and the full form, Campaign.lua). nil: without the mark of
-- that front, a version with other rules.
function net.VictoryOf(payload)
    local campaign, mark = addon.Campaign, payload:match(":~f(%w%w%w%w)%w%w%w%w%w%w%w%w%w$")
    local letter, outcome = payload:match("^([EK])%w%w%w(%w)")
    if not mark or not outcome or not campaign or not campaign:Week() then return nil end
    local frontId, winner = campaign:Told(campaign.BY_LETTER[letter], { o = tonumber(outcome, 36) })
    local front = frontId and addon.Fronts:GetFront(frontId)
    if not front or sync:GetFrontMark(front.allianceCapitalId) ~= mark then return nil end
    return winner, frontId
end
-- Fortresses and outposts share priorities: active captures and final OC events
-- stay urgent; routine snapshots wait.
local function isUrgent(p)
    local kind = p and p.kind
    if kind == "OP" then
        return type(p.payload) == "string" and p.payload:match("^v%d+:[^:]*:([^:]*)") == "in_progress"
    end
    -- 2.0.1: map news (a small partial map said once to the faction, see
    -- Sync:QueueMapNews) is live news, not background: it must not wait behind it.
    if kind == "ZA" then return net.IsMapNews(p) end
    return URGENT[kind] == true
end
local function isCatchup(p)
    if p.target == "*" then return false end
    if p.kind == "SR" or p.kind == "ZA" then
        -- Reserve a map exchange only for a target with an unexpired route (without
        -- one nothing leaves at all since 2.0.2, see tasksFor).
        local route = net.peers[p.target:lower()]
        if not route or GetTime() - route.at > 300 then return false end
        local via = type(route.via) == "string" and route.via:lower() or ""
        for _, node in ipairs(p.path or {}) do
            if node:lower() == via then return false end
        end
        return true
    end
    return p.kind == "HR" or p.kind == "HB" or p.kind == "HA"
        or p.kind == "LK" or p.kind == "LC" or p.kind == "LR"
end
local function isMapCatchup(p)
    return p.kind == "SR" or p.kind == "ZA"
end
local function isTargetedMapControl(p)
    return p.kind == "SR" and p.target ~= "*"
        and type(p.payload) == "string" and p.payload:match(":T$") ~= nil
end
local function isPagedCatchup(p)
    return p and type(p.payload) == "string"
        and (p.kind == "HR" or p.kind == "HB" or p.kind == "HA")
        and (p.payload:sub(1, 2) == "5:" or p.payload:sub(1, 2) == "6:" or p.payload:sub(1, 2) == "7:"
            or p.payload:sub(1, 2) == "8:")
end
local function isPagedControl(p)
    return isPagedCatchup(p) and (p.kind == "HR" or p.kind == "HA")
end
-- (3.0.0: the victory journal is gone and nothing else takes this lane: it stays empty, its share
-- and its slots unused, until the queue is worked on for itself.)
local function isReplicatedState(p)
    if type(p.payload) ~= "string" then return false end
    return p.kind == "VB" and #p.payload <= 220
        and p.payload:match("^%d+:[^:]+:") ~= nil
end
-- A completion/release must overtake routine timer updates. Preserve FIFO among
-- terminals: C is emitted before its final ZS, and neither invents a victory.
local function isTerminal(p)
    local kind = p.kind
    if kind == "C" or kind == "ZR" or kind == "OC" or kind == "TV" then return true end
    if kind ~= "ZS" then return false end
    -- 2.6.0: read once per packet (its payload never changes): the pump asks it for every queued
    -- packet of the urgent lane, twice, ten times a second while anything waits.
    local terminal = p._terminal
    if terminal == nil then
        local status = p.payload:match("^[^:]+:([^:]+):")
        terminal = status == "captured" or status == "available" or status == "locked"
        p._terminal = terminal
    end
    return terminal
end
-- The first in_progress ZS of our own capture is the defenders' early warning. When the urgent lane
-- is full of forwarded traffic it may take the slot of an unsent presence/progress copy, like a
-- terminal event (bulk packets were already displaced for it).
local function isOwnSiegeStart(p)
    return p.kind == "ZS" and type(p.path) == "table" and #p.path == 1
        and type(p.payload) == "string"
        and (tonumber(p.payload:match("^[^:]+:in_progress:[^:]*:(%d+):")) or 999) <= 45
end
local urgentLane, bulkLane, catchupLane, stateLane =
    { items = {}, head = 1 }, { items = {}, head = 1 },
    { items = {}, head = 1 }, { items = {}, head = 1 }
local pendingPresence = {}
local pumping = false
local function laneSize(lane) return #lane.items - lane.head + 1 end
local function queuedCount()
    return laneSize(urgentLane) + laneSize(bulkLane)
        + laneSize(catchupLane) + laneSize(stateLane)
end
local function queuedMapCount()
    local count = 0
    for i = catchupLane.head, #catchupLane.items do
        local item = catchupLane.items[i]
        if item and isMapCatchup(item.p) then count = count + 1 end
    end
    return count
end
local function queuedZaCount()
    local count = 0
    for i = catchupLane.head, #catchupLane.items do
        local item = catchupLane.items[i]
        if item and item.p.kind == "ZA" then count = count + 1 end
    end
    return count
end
local function queuedMapControlCount()
    local count = 0
    for i = catchupLane.head, #catchupLane.items do
        local item = catchupLane.items[i]
        if item and isTargetedMapControl(item.p) then count = count + 1 end
    end
    return count
end
local function queuedPagedCount()
    local count = 0
    for i = catchupLane.head, #catchupLane.items do
        local item = catchupLane.items[i]
        if item and isPagedCatchup(item.p) then count = count + 1 end
    end
    return count
end
-- Gurubashi Arena (AC, AQ, AL): a small side feature that never touches what the others send.
-- Admitted only on a quiet queue (fewer than ARENA.admitBelow packets, ARENA.queueMax of its own),
-- sent only once nothing else waits in any lane, and the first packet a full queue gives up
-- (started or not). Never on the channel nor in the group (Sync CHANNEL_OFF_KINDS: both share
-- Blizzard's ~1 message a second with our kill totals). 2.8.2: its bytes come from its own small
-- bucket (ARENA.byteRate), never from the relay's shared one, and only while that shared one is
-- full: a kill right behind an arena copy finds the whole budget. Its whispers take the member-list
-- bucket's spare only while that bucket is full (SyncDirectory ArenaMayWhisper), and a refused
-- arena whisper stops the arena alone (SyncDirectory NoteWhisperRefused).
-- Its refusals, drops and expiries have their own counters (net.stats.arena*, the arena line of
-- /ov network), never the relay's: a refusal by design does not turn the network light yellow.
-- The arena's catch-up fills the gaps.
-- (LW, who sees an enemy capturer, waits here like the arena, with two differences: its author may put
-- it on the channel, and its member-list whispers are paid from the bucket itself, only while it is
-- nearly full, SyncDirectory SIGHT_RESERVE.)
-- (One table: the main chunk is at Lua 5.1's 200 locals.)
local ARENA = { kinds = { AC = true, AQ = true, AL = true, LW = true, SQ = true, SL = true }, admitBelow = 8, queueMax = 4,
    -- (2.9.0: among themselves: the arena, then the boards' catch-up, whose long
    -- pages hold two places at most and give one up to the others. LW with them: it goes last.)
    side = { SQ = true, SL = true, LW = true }, sideMax = 2,
    bytes = 500, byteCap = 500, byteRate = 150 }
local function isArena(p) return p ~= nil and ARENA.kinds[p.kind] == true end
-- An arena copy lost on any path: its own counter, never the relay's (see above).
function ARENA.lost(p, field)
    net.stats[field] = (net.stats[field] or 0) + 1
    ARENA.countKind(p.kind, "dropped")
end
-- 2.8.2: an arena packet given up whole before any of its member-list whispers left: the chain's
-- cover of that capture is given back (SyncDirectory UncoverArena), or the capturer's repeats and
-- every later copy would be "told already" for 360 s and the capture would stop here.
-- (p.chainLeft: one of its member-list whispers really went out; a refused or deferred one is lost
-- for the arena, it never counts. p.anyLeft: any copy at all went out; none did: the capture is
-- not "relayed already" here either, a later copy may go.)
function ARENA.uncover(item)
    local p = item and item.p
    if not p then return end
    if p.arenaRouted and not p.anyLeft then
        ARENA.routed[p.arenaRouted] = nil
        p.arenaRouted = nil
    end
    if not p.chainCover or p.chainLeft then return end
    local dir = addon.ChannelDirectory
    -- (A refusal since its commit: the spare it took is not given back, see ARENA.epoch.)
    if dir and dir.UncoverArena then
        dir:UncoverArena(p.chainCover, p.chainCoverRow, p.chainEpoch == ARENA.epoch() and p.chainSpent or nil, p.kind == "LW")
    end
    p.chainCover, p.chainCoverRow, p.chainSpent, p.chainEpoch = nil, nil, nil, nil
end
-- The member-list bucket's count of refused whispers (SyncDirectory NoteWhisperRefused): an arena
-- copy paid before a refusal sends none of its member-list whispers after it and takes nothing back.
function ARENA.epoch()
    local dir = addon.ChannelDirectory
    return dir and dir.chain and dir.chain.refusals or 0
end
-- (What the chain committed for an arena copy: its cover, and the bucket's spare it took.)
function ARENA.noteCommit(p, plan, tasks)
    p.chainCover, p.chainCoverRow = plan.key, plan.coverRow
    p.chainSpent = (tonumber(plan.granted) or 0) * (tonumber(plan.frags) or 1)
    p.chainEpoch = ARENA.epoch()
    for _, task in ipairs(tasks or {}) do
        if task.chain then task.arenaEpoch, task.arenaPacket = p.chainEpoch, p end
    end
end
-- One arena capture is relayed once per hearer, whatever packet carries it (the capturer's own
-- repeats are new packets: each one went over Battle.net and the groups again). Its own small ring:
-- a flood of made-up captures never pushes the other tables' routine keys out.
ARENA.routed, ARENA.routedOrder, ARENA.ROUTED_SEC = {}, {}, 360
local function notArena(p) return not isArena(p) end
function ARENA.isFirst(p) return isArena(p) and not ARENA.side[p.kind] end
-- pagesOnly: without the witness lines (LW), which never take a page's place.
function ARENA.sideCount(pagesOnly)
    local count = 0
    for i = bulkLane.head, #bulkLane.items do
        local item = bulkLane.items[i]
        if item and ARENA.side[item.p.kind] and not (pagesOnly and item.p.kind == "LW") then count = count + 1 end
    end
    return count
end
local function queuedArenaCount()
    local count = 0
    for i = bulkLane.head, #bulkLane.items do
        local item = bulkLane.items[i]
        if item and isArena(item.p) then count = count + 1 end
    end
    return count
end
local function laneFor(p)
    return isCatchup(p) and catchupLane
        or (isReplicatedState(p) and stateLane or (isUrgent(p) and urgentLane or bulkLane))
end
-- Local content coverage (see the block above tasksFor).
local dedup = { records = {}, order = {} }
local function reclaimablePresenceCount()
    local count = 0
    for i = urgentLane.head, #urgentLane.items do
        local item = urgentLane.items[i]
        if item and item.p.kind == "NH" and item.index == 1
            and not item.tasks[1].sending then count = count + 1 end
    end
    return count
end
local function hasLaneRoom(lane, p, reclaimPresence)
    local total = queuedCount()
    -- Unsent presence may borrow idle reservations, but every data/control
    -- reservation can reclaim it. Never grow the global 128-item queue.
    local presence = total >= MAX_QUEUE - CATCHUP_QUEUE - STATE_QUEUE - PAGED_QUEUE
        and reclaimablePresenceCount() or 0
    if reclaimPresence and presence > 0 then total = total - 1 end
    if total >= MAX_QUEUE then return false end
    if p.kind == "NH" then return true end
    if lane == stateLane then return laneSize(stateLane) < STATE_QUEUE end
    local nonState = queuedCount() - laneSize(stateLane) - presence
    -- Preserve 24 slots for weekly VB before any producer can fill the
    -- global queue with ranking pages or terminal controls. State admission
    -- must not depend on finding a disposable NH/ZS already in the queue.
    if nonState >= MAX_QUEUE - STATE_QUEUE then return false end
    if isPagedCatchup(p) then
        return queuedPagedCount() < PAGED_QUEUE
    end
    -- Keep four of the 104 non-state slots available to the v5/v6 request,
    -- acknowledgement and page stream even when v4 relay rows borrow space.
    if nonState - queuedPagedCount() >= MAX_QUEUE - STATE_QUEUE - PAGED_QUEUE then
        return false
    end
    -- Legacy relays cannot propagate backpressure to the original sender. Let
    -- short bursts borrow idle slots rather than turn the reservation into a
    -- smaller hard cap; live traffic takes a borrowed slot back (see Queue).
    -- Local v5/v6 producers stop at four queued packets.
    if lane == catchupLane then return true end
    return laneSize(urgentLane) + laneSize(bulkLane) - presence
        < MAX_QUEUE - CATCHUP_QUEUE - STATE_QUEUE - PAGED_QUEUE
end
local function forgetPresence(item)
    local key = item.p.kind == "NH" and item.p.path[1]:lower()
    if key and pendingPresence[key] == item then pendingPresence[key] = nil end
end
local function compactLane(lane)
    if lane.head > #lane.items then
        lane.items, lane.head = {}, 1
    elseif lane.head > MAX_QUEUE then
        local remaining = {}
        for i = lane.head, #lane.items do remaining[#remaining + 1] = lane.items[i] end
        lane.items, lane.head = remaining, 1
    end
end
-- Oldest bulk packet whose sending has not started (partially sent packets are
-- kept so their fragments still reassemble).
-- /ov network: relay cost per packet kind (session only, bounded to 64 kinds).
net.kindStats = {}
local kindStatsCount = 0
local function kindRow(kind)
    kind = tostring(kind or "?")
    local row = net.kindStats[kind]
    if not row then
        if kindStatsCount >= 64 then return nil end
        row = { queued = 0, dropped = 0, bytes = 0 }
        net.kindStats[kind] = row
        kindStatsCount = kindStatsCount + 1
    end
    return row
end
local function countKind(kind, field, amount)
    local row = kindRow(kind)
    if row then row[field] = row[field] + (amount or 1) end
end
ARENA.countKind = countKind
-- Instantane ZA relaye pour un autre : le destinataire jette tout le lot s'il
-- manque une page. Une fois une page refusee ici, les suivantes du meme lot ne
-- servent plus a rien en aval ; les refuser d'emblee rend leur budget aux autres.
-- Jamais pour nos propres lots (#path == 1) : le ticker SR local les relance.
local lostZaBatches, lostZaBatchCount = {}, 0
local LOST_ZA_BATCH_SEC = 60
local function forwardedZaBatchKey(p)
    if p.kind ~= "ZA" or type(p.path) ~= "table" or #p.path < 2
        or type(p.payload) ~= "string" then return nil end
    local id = p.payload:match("^@([%w_-]+):%d+:%d+|")
    -- The target is part of the batch: the same page ids fan out to several
    -- recipients, and a refusal for one of them says nothing about the others.
    return id and (tostring(p.path[1]):lower() .. "|" .. tostring(p.target or "*"):lower()
        .. "|" .. id) or nil
end
local function markZaBatchLost(p)
    local key = forwardedZaBatchKey(p)
    if not key then return end
    local lostAt = lostZaBatches[key]
    -- Only the first refusal starts the window: blocked pages must not extend it.
    if lostAt and GetTime() - lostAt < LOST_ZA_BATCH_SEC then return end
    if not lostAt then
        if lostZaBatchCount >= 256 then lostZaBatches, lostZaBatchCount = {}, 0 end
        lostZaBatchCount = lostZaBatchCount + 1
    end
    lostZaBatches[key] = GetTime()
end
local function isZaBatchLost(p)
    local key = forwardedZaBatchKey(p)
    local lostAt = key and lostZaBatches[key]
    return lostAt ~= nil and GetTime() - lostAt < LOST_ZA_BATCH_SEC
end
local function rejectAdmission(p)
    if isArena(p) then
        net.stats.arenaRefused = (net.stats.arenaRefused or 0) + 1
        countKind(p.kind, "dropped")
        return false
    end
    net.stats.dropped = net.stats.dropped + 1
    local field = p.path and #p.path > 1 and "relayRejected" or "localRejected"
    net.stats[field] = (net.stats[field] or 0) + 1
    -- 2.0.2: an own row addressed to one peer; its sender may offer it again (see
    -- net:NoteOfferedAgain, whose callers read this count around their own send).
    if field == "localRejected" and p.target ~= "*" then
        net.stats.localRowsRefused = (net.stats.localRowsRefused or 0) + 1
    end
    countKind(p.kind, "dropped")
    markZaBatchLost(p)
    return false
end
local function rejectNoTask(p, reason)
    if isArena(p) then
        ARENA.lost(p, "arenaDropped")
        return false
    end
    markZaBatchLost(p)
    net.stats.dropped = net.stats.dropped + 1
    local side = p.path and #p.path > 1 and "forward" or "local"
    local category = reason == "loop" and "Loop"
        or ((reason == "missing" or reason == "stale") and "Missing" or "Other")
    local field = side .. "NoTask"
    net.stats[field] = (net.stats[field] or 0) + 1
    field = field .. category
    net.stats[field] = (net.stats[field] or 0) + 1
    countKind(p.kind, "dropped")
    return false
end
-- Catch-up admitted beyond its sixteen protected slots only borrowed idle space.
-- Live traffic takes it back: at an evening peak, forwarded v4 rows held 94 of
-- 128 slots and every live kill/score broadcast was refused. Protection belongs
-- to the admitted item, not its array position: pump can move a map reply ahead
-- of ranking pages for bounded service.
-- Ordinary live traffic takes only forwarded rows: a local producer already
-- advanced past a row once Send accepted it, whereas legacy upstream senders
-- cannot back-pressure. Urgent packets (captures, alerts) may also take a local
-- row, as before; the v4 digest recovers it on the next exchange. Live traffic
-- only reclaims while the lane really exceeds its reservation; a map page
-- replacing catch-up with catch-up (anyLevel) may go below it.
local function borrowedCatchupIndex(anyLevel, includeLocal)
    if not anyLevel and laneSize(catchupLane) <= CATCHUP_QUEUE then return nil end
    for i = catchupLane.head, #catchupLane.items do
        local item = catchupLane.items[i]
        if item and item.index == 1 and not item.protected
            and not item.tasks[1].sending and (includeLocal or #item.p.path > 1) then
            return i
        end
    end
    return nil
end
local function dropBorrowedCatchup(anyLevel, includeLocal)
    local i = borrowedCatchupIndex(anyLevel, includeLocal)
    if not i then return false end
    local item = table.remove(catchupLane.items, i)
    dedup.abandon(item.tasks)
    countKind(item.p.kind, "dropped")
    return true
end
-- An arena packet (see isArena), started or not, whose next copy is not leaving right now:
-- given up before anything else.
local function waitingArenaIndex()
    local first, page
    for i = bulkLane.head, #bulkLane.items do
        local item = bulkLane.items[i]
        local task = item and item.tasks[item.index]
        if item and isArena(item.p) and not (task and task.sending) then
            if item.p.kind == "LW" then return i end
            if ARENA.side[item.p.kind] then page = page or i end
            first = first or i
        end
    end
    return page or first
end
-- sideOnly: for a capture, a side packet; forPage: for a page, a witness line only.
local function dropWaitingArena(sideOnly, forPage)
    local i = waitingArenaIndex()
    if not i or (sideOnly and not ARENA.side[bulkLane.items[i].p.kind])
        or (forPage and bulkLane.items[i].p.kind ~= "LW") then return false end
    local item = table.remove(bulkLane.items, i)
    dedup.abandon(item.tasks, item.index)
    ARENA.uncover(item)
    countKind(item.p.kind, "dropped")
    net.stats.arenaDropped = (net.stats.arenaDropped or 0) + 1
    return true
end
-- (2.8.2: the pump's own re-queue of the others' copies, deferred or refused, takes a waiting arena
-- packet's slot first, as Queue does: the arena never costs them a slot.)
function ARENA.room(lane, p)
    if hasLaneRoom(lane, p) then return true end
    return (not isArena(p) and dropWaitingArena() and hasLaneRoom(lane, p)) == true
end
-- 2.9.1: the oldest waiting bulk packet to give its slot, the kill totals (K) last: they go
-- before every other table (HK > KB > the others), and a K displaced was lost until the next kill.
-- unsent: only a packet none of whose copies is leaving. (One local: the main chunk is at its limit.)
local function dropBulkVictim(unsent)
    for pass = 1, 2 do
        for i = bulkLane.head, #bulkLane.items do
            local item = bulkLane.items[i]
            if item and item.index == 1 and (not unsent or not item.tasks[1].sending)
                and (pass == 2 or not (item.p and item.p.kind == "K")) then
                table.remove(bulkLane.items, i)
                dedup.abandon(item.tasks)
                if isArena(item.p) then ARENA.uncover(item) end
                countKind(item.p and item.p.kind, "dropped")
                if item.p and item.p.kind == "K" then net.stats.killsDisplaced = (net.stats.killsDisplaced or 0) + 1 end
                return true
            end
        end
    end
    return false
end
local function dropWaitingForUrgent()
    -- Borrowed catch-up goes before live bulk traffic (kills, scores).
    if dropBorrowedCatchup(false, true) then return true end
    return dropBulkVictim(false)
end
local function dropWaitingPresence()
    for i = urgentLane.head, #urgentLane.items do
        local item = urgentLane.items[i]
        if item and item.p.kind == "NH" and item.index == 1
            and not item.tasks[1].sending then
            table.remove(urgentLane.items, i)
            forgetPresence(item)
            countKind("NH", "dropped")
            return true
        end
    end
    return false
end
-- 2.0.1: a capture's end (C, final ZS, release) that outlived its TTL with a copy still
-- unsent is counted apart: those recipients never get it, and the network status
-- said "all good" while finals were expiring on a busy bridge (2026-10-12).
function net.IsCaptureEnd(p)
    return p ~= nil and (p.kind == "C" or p.kind == "ZR" or (p.kind == "ZS" and isTerminal(p)))
end
function net.NoteExpiredFinal(p, tasks, from)
    if net.IsCaptureEnd(p) then
        -- (Once per packet: its two channel fragments may wait, and expire, apart.)
        if not p.expiredFinalCounted then
            p.expiredFinalCounted = true
            net.stats.expiredFinals = (net.stats.expiredFinals or 0) + 1
        end
        -- A capture (not a release) by the other faction: our channel, which only we
        -- could tell, gets it as map news, a small partial map, if our own map holds it
        -- (see Sync:NoteMapNews). Only when a channel copy is among those that did not
        -- leave: a Battle.net copy lost alone leaves our channel informed.
        local channelMissed = tasks == nil
        for i = from or 1, tasks and #tasks or 0 do
            if tasks[i].transport == "CHANNEL" then channelMissed = true break end
        end
        local zoneId = channelMissed and (p.kind == "C" or p.payload:match("^[^:]+:captured:"))
            and p.payload:match("^([^:]+):") or nil
        if zoneId and sync.NoteMapNews then pcall(sync.NoteMapNews, sync, zoneId, nil, true) end
    end
end
-- A full queue first gives up an unsent item that has already outlived its TTL:
-- pump only expires lane heads, so stale items behind them held slots for nothing.
local function dropExpiredWaiting()
    local now = (GetServerTime and GetServerTime()) or time()
    for _, lane in ipairs({ bulkLane, urgentLane, catchupLane, stateLane }) do
        for i = lane.head, #lane.items do
            local item = lane.items[i]
            if item and item.index == 1 and not item.tasks[1].sending and now - item.p.at > TTL then
                table.remove(lane.items, i)
                forgetPresence(item)
                dedup.abandon(item.tasks)
                if isArena(item.p) then
                    ARENA.uncover(item)
                    ARENA.lost(item.p, "arenaExpired")
                else
                    countKind(item.p.kind, "dropped")
                    net.stats.expired = (net.stats.expired or 0) + 1
                    net.NoteExpiredFinal(item.p, item.tasks, 1)
                end
                return true
            end
        end
    end
    return false
end
-- One unsent in-progress outpost update per (origin, site): a capture ticks
-- every 5 s with a new hold time, so older queued ticks are only noise.
local function outpostSite(p)
    return p.kind == "OP" and type(p.payload) == "string" and p.payload:match("^v%d+:([^:]*):") or nil
end
local function waitingOutpostItem(p)
    local site = outpostSite(p)
    if not site or not isUrgent(p) then return nil end
    local origin = p.path[1]:lower()
    for i = urgentLane.head, #urgentLane.items do
        local item = urgentLane.items[i]
        if item and item.index == 1 and not item.tasks[1].sending and item.p.kind == "OP" and item.p.target == p.target
            and item.p.path[1]:lower() == origin and outpostSite(item.p) == site then
            return item
        end
    end
    return nil
end
-- Our own kill total (K) is absolute: in a fight it is queued every 2 s, about
-- 1.6 KB each with five bridges, more than the 1,000 B/s budget drains. A newer
-- unsent total for the same zone takes the waiting one's place (nothing is lost:
-- only the latest total counts). A total carrying the owner's race (13 fields,
-- every 10 min) is never replaced by one without it.
local function killFieldCount(payload)
    local _, colons = payload:gsub(":", "")
    return colons + 1
end
-- The channel takes one own total every 30 s (Sync:ChannelCarries): a waiting total
-- holding that copy is never replaced, or the fight's first total never reached the
-- channel (nor the score bridges that read it there).
local function holdsChannelCopy(item)
    for _, task in ipairs(item.tasks) do
        if task.transport == "CHANNEL" then return true end
    end
    return false
end
local function waitingKillItem(p)
    if p.kind ~= "K" or p.target ~= "*" or #p.path ~= 1 or type(p.payload) ~= "string" then return nil end
    -- (The place without the count of the day behind it: KillBar.lua.)
    local zone = p.payload:match("^[^:]*:([^:~]*)")
    if not zone then return nil end
    local withRace = killFieldCount(p.payload) >= 13
    local origin = p.path[1]:lower()
    for i = bulkLane.head, #bulkLane.items do
        local item = bulkLane.items[i]
        local q = item and item.p
        if q and item.index == 1 and not item.tasks[1].sending and q.kind == "K" and q.target == "*"
            and #q.path == 1 and q.path[1]:lower() == origin
            and q.payload:match("^[^:]*:([^:~]*)") == zone
            and (withRace or killFieldCount(q.payload) < 13) and not holdsChannelCopy(item) then
            return item
        end
    end
    return nil
end
-- Place pour un terminal : d'abord une presence (NH), puis un tick de progression
-- relaye pour un autre, et seulement en dernier recours un tick de NOTRE capture
-- (chemin a un seul noeud) : a 60 s de cadence en gros event, le perdre annulait la
-- vague chez les observateurs.
local function dropWaitingForTerminal()
    for pass = 1, 3 do
        for i = urgentLane.head, #urgentLane.items do
            local item = urgentLane.items[i]
            if item and item.index == 1 and not item.tasks[1].sending then
                local p = item.p
                local victim = pass == 1 and p.kind == "NH"
                    or (pass >= 2 and p.kind == "ZS" and (pass == 3 or #p.path > 1)
                        and p.payload:match("^[^:]+:([^:]+):") == "in_progress")
                if victim then
                    table.remove(urgentLane.items, i)
                    forgetPresence(item)
                    countKind(p.kind, "dropped")
                    return true
                end
            end
        end
    end
    return false
end
local function dropWaitingForState()
    -- State snapshots are recoverable from another replica, but an already
    -- admitted page/event must not be silently displaced by an urgent burst.
    -- Reclaim only unsent, lower-priority traffic at the 128-packet limit.
    return dropBulkVictim(true) or dropWaitingForTerminal()
end
local function dropBorrowedLegacyForMapControl()
    for i = catchupLane.head, #catchupLane.items do
        local item = catchupLane.items[i]
        local kind = item and item.p.kind
        if item and item.index == 1 and not item.tasks[1].sending
            and not item.protected and (kind == "LK" or kind == "LC" or kind == "LR") then
            table.remove(catchupLane.items, i)
            countKind(kind, "dropped")
            return true
        end
    end
    return false
end
local function waitingMapControl(p)
    -- A territorial request asks for the current map, not a distinct history
    -- page. Keep only its freshest unsent version for this origin/destination,
    -- including on intermediate bridges. F/S requests are never merged here.
    if p.kind ~= "SR" or type(p.payload) ~= "string"
        or not p.payload:match(":T$") then return nil end
    local lane = laneFor(p)
    for i = lane.head, #lane.items do
        local item = lane.items[i]
        if item and item.index == 1 and not item.tasks[1].sending
            and item.p.kind == "SR" and item.p.payload:match(":T$")
            and item.p.target:lower() == p.target:lower()
            and item.p.path[1]:lower() == p.path[1]:lower() then return item end
    end
end
-- The same state (kind, origin, target, payload) still waiting unsent.
local function waitingStateItem(p)
    if not isReplicatedState(p) then return nil end
    local origin = p.path and p.path[1]
    if not origin then return nil end
    origin = origin:lower()
    for i = stateLane.head, #stateLane.items do
        local item = stateLane.items[i]
        local q = item and item.p
        if q and item.index == 1 and not item.tasks[1].sending and q.kind == p.kind
            and q.payload == p.payload and q.target == p.target
            and q.path[1]:lower() == origin then return item end
    end
end
-- Packets already handled (origin:id). A late copy (bridge hold, queue wait, other
-- path) must still find its entry: at 2,048 a busy channel recycled the ring in
-- ~10 s and duplicates were handled and forwarded again. ~1 MB at 8,192.
-- Ring sizes are never a power of two: a full Lua 5.1 table holding exactly 2^k
-- keys rehashes on every evict-and-insert (measured: ~150 us per packet at 8,192).
local SEEN_RING = 8000
-- Per-player memories whose rule spans minutes (heard on our channel within 300 s,
-- presence forwarded once per 90 s): sized for a launch channel of thousands, not
-- the beta's hundreds (256/512 recycled within seconds and the rules stopped acting).
local PLAYER_RING = 4000
-- Neighbour routes (300 s). A map reply (up to 32 pages at the catch-up rate) lasts
-- about 30 s and every page needs the requester's route: at 512 a launch channel
-- recycled the table in seconds and the later pages of a map were refused, as were
-- whispered ranking pages and activity replies from "unknown" peers (~3 MB at 8,192).
local PEER_RING = 8000
-- Capabilities advertised in first-hand presence (300 s): at 512 most neighbours
-- looked unknown and every ranking pull fell back to a full v7 sweep instead of v8.
local CAPABILITY_RING = 8000
local seen, recent, assemblies = {}, {}, {}
-- Gateways heard on our realm channel (last hop). A group copy coming from one of
-- them is already on that channel: re-emitting it there only burns the Blizzard
-- channel throttle of every raid member.
local channelHeard, channelHeardOrder = {}, {}
-- Each origin's presence (NH) is re-forwarded only when its ORIGIN timestamp is at
-- least NH_FORWARD_SEC after the last forwarded one. Measured on a 3-friend
-- bridge, presence was ~95% of relay bytes. Deciding on the author's timestamp
-- (identical at every hop) instead of the arrival time keeps every relay's
-- choice the same whatever the transit delays.
local NH_FORWARD_SEC = 90
-- Presence heartbeat. Any relayed packet already refreshes its origin's route,
-- so NH only has to keep silent peers and the ~lp6 capability (both 300 s TTL,
-- also in older clients) alive. Every 120 s heartbeat passes the 90 s forward
-- filter; after one lost copy the peer is heard again within 240 s < 300 s.
-- 45 s used to refresh each route six times per TTL for nothing.
local NH_INTERVAL = 120
local nhForwarded, nhForwardedOrder = {}, {}
-- Shard presence (SH) is sent every 60 s by every active-front player and used to be
-- forwarded by every hop with no filter, each copy taking a channel message plus
-- group/BNet copies. Same origin-timestamp rule as NH: a hop forwards an origin's SH
-- only when its timestamp is at least SH_FORWARD_SEC after the last forwarded one, so
-- far peers still hear each player every ~120 s (shard peer TTL is 180 s). The origin's
-- own direct copies are unchanged, and it is always handled locally.
local SH_FORWARD_SEC = 90
local shForwarded, shForwardedOrder = {}, {}
-- Relayed presence (NH that already crossed a hop) only keeps routes alive (300 s TTL,
-- refreshed by every relayed packet of the origin); since 1.7.5 the paged capability
-- comes only from the origin's own first-hand NH.
-- The origin's own copies keep the full fan-out. A hop forwards to every opposite-faction
-- bridge plus NH_RELAY_SLOTS rotating friend (was up to 3), and puts it on the realm channel
-- only for an origin that is not audible there (was every hop and every beat): channel
-- mates already hear the origins on their channel themselves. An origin reachable only
-- through a hop keeps one channel copy per forwarded beat: routes live 300 s and must
-- survive one lost copy.
local NH_RELAY_SLOTS = 1
-- Opposite-faction friends not heard yet that one own presence beat probes (in
-- rotation): 40 friends are all probed within five beats, never in one burst.
local PRESENCE_PROBES = 8
-- A presence capability is only a protocol hint, never proof of an origin's
-- identity or authority. Generic traffic may refresh a route, but not this TTL.
local pagedCapabilities, pagedCapabilityOrder = {}, {}
local seenOrder, recentOrder, assemblyOrder, peerOrder = {}, {}, {}, {}
local function IsPagedSessionPeer(key)
    return sync.IsPagedSessionPeer ~= nil and sync:IsPagedSessionPeer(key) == true
end
-- Broadcast packets handled here whose forward was refused (full queue): a copy
-- of the same origin:id arriving through another bridge may retry the forward
-- only, without being handled locally a second time. Bounded, TTL-limited.
local forwardRetry, forwardRetryOrder = {}, {}
local function forwardRetryKey(wire)
    if type(wire) ~= "string" then return nil end
    local _, id, _, target, path = strsplit("|", wire, 6)
    local origin = path and path:match("^[^,]+")
    if target ~= "*" or not id or not origin then return nil end
    local key = origin:lower() .. ":" .. id
    local at = forwardRetry[key]
    if at and GetTime() - at <= TTL then return key end
    return nil
end
local serial = 0
-- Packet ids are "<session>-<serial>", unique per origin. Base 36 (11 characters
-- instead of 21): ten bytes less in every packet and every fragment header, so
-- more captures and alerts fit one fragment (one channel message instead of two).
local function base36(n, width)
    local digits, out = "0123456789abcdefghijklmnopqrstuvwxyz", ""
    n = tonumber(n) or 0
    if not (n >= 0) or n == math.huge then n = 0 end
    n = math.floor(n)
    repeat
        local d = n % 36
        out = digits:sub(d + 1, d + 1) .. out
        n = math.floor(n / 36)
    until n == 0
    return string.rep("0", (width or 0) - #out) .. out
end
local session = base36(time()) .. base36(math.random(0, 60466175), 5)
-- Map freshness (1.8.1): the newest confirmed capture this client knows, by its event
-- time (identical on every client that holds it). Own presence advertises it as
-- "~m<base 36>"; a neighbour's presence triggers a full map pull only when it knows a
-- newer capture (it used to pull on every new neighbour, about one full map a minute
-- per client on a busy channel, and from whoever spoke, not from who had the news).
-- An orange zone counts by its stable base, the state our map (ZA) serves for it: a
-- siege on the newest capture no longer lowers the stamp (pulls that bring nothing)
-- nor hides that capture from a neighbour that missed it. No base: not counted.
-- Map content (1.8.2). The newest capture alone could not see a hole: a client that
-- missed a capture on one front but held a newer one elsewhere advertised the same
-- date as its neighbours and never pulled again, so the older owner stayed on its
-- map for the week (seen in game: one front frozen while the next one followed). Own
-- presence now also says what the map holds, "~z<digest><sum>": the digest is a
-- hash of every owner and capture date (two equal maps, nothing to pull); the sum
-- adds the capture dates. A capture only ever raises its zone's date, so the client
-- that lacks one has the lower sum: it pulls, the other one waits. (At one step of the
-- campaign only: a front that opens starts empty and the sum falls. So the registers of
-- a presence, "~c", are compared first: HearPresenceStep.) Both are taken
-- from the entry our map would serve for the zone (the confirmed base under a siege
-- or under a final not confirmed yet): a neighbour that holds our map says the same.
-- Map layout (2.0.3): an order-free hash of every front's point ids. Two clients with
-- different layouts refuse each other's whole maps (Sync:OnReceiveZoneAll wants the
-- same zone set), so asking, answering or relaying a map between them only cost
-- traffic (2.0.2 next to the 10-point Hillsbrad: refused pages both ways, pulls that
-- could never repair). Own presence says "~y<layout>"; a neighbour whose presence
-- says another layout, or none, is outside the map exchange (IsOutdatedMapPeer). Live
-- captures (C, ZS) still crossed until 2.0.8. Update required, no fallback. (A field, not
-- a local: this chunk is close to Lua 5.1's 200 locals.)
-- 2.0.8, the launch floor: a salt moves the layout so that 2.0.7 and older (same point
-- ids) leave the map exchange too, together with their unmarked live captures
-- (Sync:FrontMarkRefuses). The front marks stay as they were (tests/forever_front_mark).
net.MAP_LAYOUT_SALT = "2.0.8"
function net.LocalMapLayout()
    if net.mapLayout then return net.mapLayout end
    local hash, count = 0, 0
    for _, front in pairs(addon.Fronts and addon.Fronts.Registry or {}) do
        for _, zone in ipairs(type(front) == "table" and front.zones or {}) do
            local text, h = tostring(zone.id), 5381
            for i = 1, #text do h = (h * 33 + text:byte(i)) % 2147483647 end
            hash, count = (hash + h) % 2147483647, count + 1
        end
        -- (2.9.0: a front redrawn on the same point ids, Fronts layoutRev.)
        if type(front) == "table" and front.layoutRev then
            local text, h = tostring(front.id) .. "#" .. front.layoutRev, 5381
            for i = 1, #text do h = (h * 33 + text:byte(i)) % 2147483647 end
            hash = (hash + h) % 2147483647
        end
    end
    if count == 0 then return "0000" end -- registry not loaded yet: not cached
    if net.MAP_LAYOUT_SALT then
        local text, h = "#" .. net.MAP_LAYOUT_SALT, 5381
        for i = 1, #text do h = (h * 33 + text:byte(i)) % 2147483647 end
        hash = (hash + h) % 2147483647
    end
    net.mapLayout = base36(hash % 1679616, 4)
    return net.mapLayout
end
local mapStampCache = { at = -1000, value = 0, sum = 0, digest = 0 }
local function localMapStamp()
    local now = GetTime()
    if now - mapStampCache.at < 5 then return mapStampCache.value, mapStampCache.sum, mapStampCache.digest end
    local best, sum, digest = 0, 0, 0
    local registry = addon.Fronts and addon.Fronts.Registry
    local zonesApi = addon.Zones
    for _, front in pairs(registry or {}) do
        for _, zone in ipairs(type(front) == "table" and front.zones or {}) do
            local view = zone
            if zone.status == "in_progress" then
                view = zonesApi and zonesApi.GetStableZoneView and zonesApi:GetStableZoneView(zone) or nil
            end
            local code, served
            if view and view.owner and not zone._loginSyncUnconfirmed then
                local ct = math.floor(tonumber(view.capturedTime) or 0)
                code, served = view.owner == "Alliance" and "A" or "H", ct
            end
            if sync.BuildZoneAllSnapshotPart then
                local part = sync:BuildZoneAllSnapshotPart(zone)
                code, served = nil, nil
                if part then code, served = part:match("^[^:]*:([AH]):[^:]*:(%d+)$") end
                served = tonumber(served)
            end
            if code and served then
                if served > best then best = served end
                sum = sum + served
                -- Order-free: the registry is not walked in the same order everywhere.
                local text = tostring(zone.id) .. code .. served
                local hash = 5381
                for i = 1, #text do hash = (hash * 33 + text:byte(i)) % 2147483647 end
                digest = (digest + hash) % 2147483647
            end
        end
    end
    -- Keeps and outposts ride the same map reply: their tenants are part of the content.
    if sync.GetOutpostMapContent then
        local siteSum, siteDigest = sync:GetOutpostMapContent()
        sum, digest = sum + siteSum, (digest + siteDigest) % 2147483647
    end
    -- The last step of each continent (Campaign.lua), without the two check characters (two clients
    -- at one step may not know the same story): at another step, never "the same map".
    local campaign = addon.Campaign
    if campaign then
        local pair = campaign:Pair()
        local text, hash = pair:sub(1, 8) .. pair:sub(10, 17), 5381
        for i = 1, #text do hash = (hash * 33 + text:byte(i)) % 2147483647 end
        digest = (digest + hash) % 2147483647
    end
    mapStampCache.at, mapStampCache.value, mapStampCache.sum, mapStampCache.digest = now, best, sum, digest
    return best, sum, digest
end
-- 2.0.1: a map reply just changed our map. The stamp is read again for the next
-- presence (it was kept for five seconds: a beat in that window said the old map, and
-- the next one came two minutes later).
function net:MapChanged() mapStampCache.at = -1000 end
-- Keeps and outposts (1.8.2): the same map reply carries their captures, and a capture
-- missed live is believed from nothing else than a reply we asked for (1.7.2). The
-- zone stamp alone skipped the pulls that brought them: they have their own stamp,
-- "~o<base 36>" (Sync GetOutpostMapStamps). A neighbour that advertises none says
-- nothing about them and is pulled as before the stamps. A capture the reply cannot
-- make us accept (its capturer is not ranked here yet) is asked three times per half
-- hour at most, not on every presence.
-- Packet dates use Blizzard's shared server clock: a PC clock more than 30 s
-- ahead made every relayed packet from that player invisible to all others.
local function serverNow() return (GetServerTime and GetServerTime()) or time() end
local function enabled() return addon.RelayEnabled ~= false end
-- (2026-12-07: nor while the campaign is still being confirmed at login, Core RulesetHold: every
-- send is refused then, and the relay counted them as losses and its friends as gone.)
local function active() return enabled() and not addon.InstanceSuspended and not addon.RulesetHold and not IsInInstance() end
-- Battle.net friends heard from (any Overlord message, game account id -> time).
-- Only a friend running Overlord outside an instance sends anything: those are
-- the real bridges. A friend without the addon, or one inside an instance (it
-- drops everything it gets), only wasted the 1000 B/s budget when it sat among
-- the first five of the friend list. Own presence goes out every 120 s, so a
-- live bridge is heard again well within this window.
local BNET_ALIVE_SEC = 300
local bnetHeard, bnetHeardCount = {}, 0
-- 2.0.2: since when each friend has been heard without a silence of more than 180 s (a
-- presence every 120 s and a margin), and since when this session listens at all (see
-- EnemyBridgeHeardAround).
net.bnetSince, net.bnetWatchFrom = {}, GetTime()
local function noteBNetHeard(id)
    if id == nil then return end
    local last = bnetHeard[id]
    if not last or GetTime() - last > 180 then net.bnetSince[id] = GetTime() end
    if bnetHeard[id] == nil then
        -- Bounded at 64 game accounts: every Battle.net sender lands here, same-faction
        -- friends and friends beyond our 40 included. Full: forget the stale ones, else
        -- the one heard longest ago (a friend who just spoke is always recorded).
        if bnetHeardCount >= 64 then
            local now, oldestKey, oldestAt = GetTime(), nil, nil
            for key, at in pairs(bnetHeard) do
                if now - at > BNET_ALIVE_SEC then
                    bnetHeard[key] = nil; bnetHeardCount = bnetHeardCount - 1
                    net.bnetSince[key] = nil
                elseif not oldestAt or at < oldestAt then
                    oldestKey, oldestAt = key, at
                end
            end
            if bnetHeardCount >= 64 and oldestKey then
                bnetHeard[oldestKey] = nil; bnetHeardCount = bnetHeardCount - 1
                net.bnetSince[oldestKey] = nil
            end
        end
        bnetHeardCount = bnetHeardCount + 1
    end
    bnetHeard[id] = GetTime()
end
local function bnetAlive(id)
    local at = id ~= nil and bnetHeard[id] or nil
    return at ~= nil and GetTime() - at <= BNET_ALIVE_SEC
end
function net:NoteBNetHeard(id) noteBNetHeard(id) end
-- /ov network (2.0.2): was a friend of the other faction heard both before and after the
-- moment `secondsAgo` seconds back, without a gap? An enemy capture made at that moment
-- should then have crossed live; otherwise no bridge existed and nothing could cross.
-- "After" also means heard within the last 150 s (one presence period and a margin).
function net:EnemyBridgeHeardAround(secondsAgo)
    local mine = addon.PlayerFaction
    local now = GetTime()
    local moment = now - (tonumber(secondsAgo) or 0)
    local targets = sync.GetBetaBNetTargets and sync:GetBetaBNetTargets() or {}
    for _, id in ipairs(targets) do
        local faction = sync.GetBetaBNetTargetInfo and sync:GetBetaBNetTargetInfo(id)
        local since, last = net.bnetSince[id], bnetHeard[id]
        if (faction == "Alliance" or faction == "Horde") and faction ~= mine
            and since and last and since <= moment and (last >= moment or now - last <= 150) then
            return true
        end
    end
    return false
end
function net:IsBNetFriendAlive(id) return bnetAlive(id) end
function net:HasLiveEnemyBridge()
    local mine = addon.PlayerFaction
    if mine ~= "Alliance" and mine ~= "Horde" then return false end
    local targets = sync.GetBetaBNetTargets and sync:GetBetaBNetTargets() or {}
    for _, id in ipairs(targets) do
        local faction = sync.GetBetaBNetTargetInfo and sync:GetBetaBNetTargetInfo(id)
        if (faction == "Alliance" or faction == "Horde") and faction ~= mine and bnetAlive(id) then
            return true
        end
    end
    return false
end
local function region() return addon.RealmPools:GetOverlordPoolTag() end
local function canonical(name) return sync:CanonicalForeverName(name) end
local function same(a, b) return sync:ForeverIdentitiesMatch(a, b) end
-- FIFO ring (order.first..order.last): same eviction order as before, but O(1).
-- Removing the first array slot shifted up to 2048 keys for every received packet.
local function remember(values, order, key, value, limit, keep)
    if values[key] == nil then
        local first, last = order.first or 1, order.last or 0
        local count = last - first + 1
        if count >= limit then
            -- keep (neighbour table only, 1.8.0): the peers of a running ranking
            -- session move to the newest end instead of being forgotten. On a busy
            -- channel an entry lived ~12 s (5,000 members, 512 entries), shorter
            -- than a page exchange: replies left unrouted and were dropped.
            local rotated = 0
            while keep and rotated < count and keep(order[first]) do
                last = last + 1
                order[last], order[first] = order[first], nil
                first, rotated = first + 1, rotated + 1
            end
            if rotated < count then
                values[order[first]] = nil
                order[first] = nil
                first = first + 1
            end
        end
        last = last + 1
        order[last] = key
        order.first, order.last = first, last
    end
    values[key] = value
end
-- Held forwards (1.4.2). Two cases share one mechanism:
--  * bridge: a broadcast that reached this client over Battle.net reached every
--    other bridge of the faction in the same second; each one then put its copy on
--    the channel (only the LK bridge had an election). Wait 2-15 s (1-4 s for a
--    terminal event) before forwarding. A copy heard on the channel meanwhile means
--    another bridge did it: our channel copy is dropped, the Battle.net copies to
--    friends the channel cannot reach still go out.
--  * group: a broadcast heard on the channel is heard by our group mates too, except
--    the ones whose channel join failed. Instead of 40 raid copies per packet, the
--    group copy waits the same window and is dropped if a mate's copy is heard in the
--    raid/party first.
-- Entries are counted, never evicted: a forward in flight is never lost; above the
-- cap the packet is forwarded at once. Tests set BridgeChannelHold to { 0, 0 }.
-- djb2 over the text, spread by the golden ratio into [0, 1): names differing only
-- in their last letters map to neighbouring hashes, which a plain modulus kept
-- clustered. Shared by the held forwards and the LK bridge election.
local function hashFrac(text)
    local h = 5381
    for i = 1, #text do h = (h * 33 + text:byte(i)) % 2147483647 end
    return (h * 0.6180339887498949) % 1
end
net.HashFrac = hashFrac
-- Bridge election (launch scale). Every same-faction client that hears a broadcast
-- forwards it once, Battle.net legs included: with hundreds of players holding a
-- live opposite-faction friend, each routine packet crossed hundreds of times and
-- burnt everyone's 1,000 B/s budget. Clients with a live enemy bridge say so in
-- their own presence ("~b"); each client counts those it heard first-hand in the
-- last 5 min. Up to CROSS_FULL_BRIDGES nothing changes (every hearer crosses, as
-- on the beta). Above, a forwarder crosses a ROUTINE packet only when a hash of
-- (itself, origin, packet id) falls under CROSS_TARGET / bridges: about four
-- forwarders per packet, a different set for each packet. Never elected away: the
-- origin's own copies, terminal events (captures, releases, victories), and the
-- channel/group/same-faction copies. Transport only, never acceptance.
local CROSS_FULL_BRIDGES, CROSS_TARGET, CROSS_MIN_SHARE = 8, 4, 0.02
local CROSS_ELECTED_KINDS = { NH = true, SH = true, ZS = true, OP = true, GW = true,
    FK = true, MN = true, MS = true, GP = true, ZD = true, AC = true, BC = true }
-- (2.8.2: AC, the arena's captures, now that the member-list chain carries them to a whole side.)
local sameFactionBridges, sameFactionBridgesOrder = {}, {}
local bridgeCountCache = { at = -1000, value = 0 }
local function sameFactionBridgeCount()
    local now = GetTime()
    if now - bridgeCountCache.at < 10 then return bridgeCountCache.value end
    local count = 0
    for _, at in pairs(sameFactionBridges) do
        if now - at <= 300 then count = count + 1 end
    end
    bridgeCountCache.at, bridgeCountCache.value = now, count
    return count
end
local function crossShare()
    local bridges = sameFactionBridgeCount()
    if bridges <= CROSS_FULL_BRIDGES then return 1 end
    return math.max(CROSS_TARGET / bridges, CROSS_MIN_SHARE)
end
local function crossElected(p)
    -- (A copy made to cross only was elected when it was made, CrossHands: not drawn twice.)
    if p.crossOnly then return true end
    if #p.path < 2 or not CROSS_ELECTED_KINDS[p.kind] or isTerminal(p) then return true end
    -- A siege start (defenders' early warning) and an assault given up (neutral
    -- outpost) are rare and matter: never elected away either.
    if type(p.payload) == "string" then
        if p.kind == "ZS" and (tonumber(p.payload:match("^[^:]+:in_progress:[^:]*:(%d+):")) or 999) <= 10 then
            return true
        end
        if p.kind == "OP" and p.payload:match("^v%d+:[^:]*:([^:]*)") == "neutral" then return true end
    end
    local share = crossShare()
    if share >= 1 then return true end
    local me = sync.GetPlayerFullName and sync:GetPlayerFullName() or ""
    return hashFrac(tostring(me):lower() .. "|" .. tostring(p.path[1]):lower()
        .. "|" .. tostring(p.id)) < share
end
-- 2.12.1: a mate of our group who plays the other faction (the game's roster). No whisper crosses the
-- factions: what is addressed to him went nowhere, and a raid formed after a battle kept two maps, each
-- side its own. The map packets addressed to him go by the group (tasksFor); the others stay as they
-- were (the ladder is far too large for the raid's one message a second).
function net:IsEnemyMate(name)
    if not IsInGroup() or not sync.GetGroupMemberFaction then return false end
    local side = sync:GetGroupMemberFaction(name)
    return (side == "Alliance" or side == "Horde") and side ~= addon.PlayerFaction
end
net.ENEMY_MATE_KINDS = { SR = true, ZA = true, ZS = true, TV = true, OP = true, LO = true, LOC = true }
-- One of our side asks for all: each waits a moment of its own, and gives way to a request of ours heard
-- in the group within the last minute (Receive). What the answer teaches is told to the group and to our
-- side as map news (Sync QueueMapNews), as for a Battle.net friend.
function net:AskEnemyMate(name)
    if self.enemyMateAsk then return false end
    self.enemyMateAsk = true
    local size = GetNumGroupMembers and tonumber(GetNumGroupMembers()) or 5
    C_Timer.After(0.5 + math.random() * math.min(12, size * 0.5), function()
        net.enemyMateAsk = nil
        if addon.InstanceSuspended or not active() or not net:IsEnemyMate(name)
            or GetTime() - (net.enemyMateAskedAt or -1000) < 60 then return end
        if sync:SendSyncRequest({ betaTarget = name }) then
            net.enemyMateAskedAt = GetTime()
            net.stats.enemyMateAsked = (net.stats.enemyMateAsked or 0) + 1
        end
    end)
    return true
end
-- 2.12.1: has nothing linked us to the other faction for half an hour? No live friend of ours, no
-- player around who says he has one, no capture of theirs heard. Its captures then reach us no more
-- than ours reach it. Not before five minutes of play (our loading): nobody has been heard yet.
local loadedAt = GetTime()
function net:NoLinkToOtherFaction()
    local now = GetTime()
    -- (Nothing is heard inside an instance: the wait starts again on the way out.)
    if addon.InstanceSuspended or IsInInstance() then return false end
    local since = now - math.max(loadedAt, tonumber(sync._instanceResumeTime) or 0)
    if since < (sync._instanceResumeTime and 1800 or 300) or self:HasLiveEnemyBridge() then return false end
    if sync._enemyFinalAt and now - sync._enemyFinalAt <= 1800 then return false end
    if sync.GroupHoldsEnemy and sync:GroupHoldsEnemy() then return false end
    for _, at in pairs(sameFactionBridges) do
        if at > 0 and now - at <= 1800 then return false end
    end
    return true
end
function net:GetCrossElection() return sameFactionBridgeCount(), crossShare() end
-- 2.5.0: a capture in progress (its start "ZS in_progress", its release "ZR") between the factions.
-- A packet carries four names at most, and a Battle.net friend's copy came with three or four of
-- them most of the time: the friend saw the capture begin and could tell nobody, or was not told
-- at all because its own friend stood fifth in line. Measured on 304 whole clients with two
-- bridges, 2.4.0 and 2.5.0 alike: 0 to 12 of 24 players of the other side saw a capture begin.
--  * Heard from a Battle.net friend of the other side: the hands it took over there are not
--    counted over here. Its author stays, then us (Receive adds our name): two more hands
--    after us on our side, three rows of whispers with the fans the chain gives a capture of
--    the other side (SyncDirectory ChainTargets, two levels up: 10, 10, 6 for a small list),
--    about what the four rows of a capture of ours cost (10, 6, 3, 2). Keeping the friend's
--    name, one hand less, left 12 of 24 players of the other side without it in one world out
--    of three. Nothing of it goes back to the friend it came from (crossFrom, tasksFor). Same
--    packet id: a client that has had it drops it, and the chain tells one fact once.
--  * Heard on our side with its four names (nothing more is passed on here): the start of a
--    capture of ours still goes to our live friends of the other side, and to nobody else
--    (crossOnly, tasksFor), under the author's name and ours. Once per packet (not for a copy
--    that only retries a forward), and with many bridges about (crossShare) only by the share
--    of them an ordinary packet crosses by: this fifth row is the widest.
-- Transport only: what a client takes of a ZS or a ZR is unchanged.
-- A fight bracket (FK, the "Recent activity" panel) takes the first of the two ways, like a
-- release: it names no side. Measured on the same world: each bracket reached the two friends of
-- the other side at once and then took 60 to 75 s to go round the 24 players behind them.
-- 3.0.0: a victory (TV) takes both ways, and the first one whatever names it came with: no map
-- shows a capital taken, so nothing tells it again here as map news does for the other captures.
-- A city leader slain (BC) takes both too, with many bridges about by their share only (crossShare).
-- The side of a release (it names none): its author's, else who was taking that point here.
function net.ReleaseSide(p)
    local side = sync.GetBetaPeerFaction and sync:GetBetaPeerFaction(p.path[1])
    if side == "Alliance" or side == "Horde" then return side end
    local id = p.payload:match("^([^:]+)")
    local zone = id and addon.Fronts and addon.Fronts.GetZone and select(1, addon.Fronts:GetZone(id))
    if not zone then return nil end
    if zone.status == "in_progress" then return zone.owner end
    return GetTime() - (tonumber(zone._remoteLeaseExpiredAt) or -1000) < 30 and zone._remoteLeaseExpiredOwner or nil
end
function net:CrossHands(p, transport, bnetID, me, retry)
    local mine = addon.PlayerFaction
    if (mine ~= "Alliance" and mine ~= "Horde") or type(p.payload) ~= "string" or type(me) ~= "string" then return end
    local side
    -- 2.12.1: the end of a capture of ours that reaches us with its four names takes the second way
    -- too, never elected away (crossElected). When it reached every bridge so, the other side learnt
    -- it from a map only: 4 to 7 minutes for all of its players at once, measured.
    local done
    if p.kind == "ZS" then
        local status, code = p.payload:match("^[^:]*:([^:]*):[^:]*:[^:]*:([AH]):")
        if status == "captured" then done = true elseif status ~= "in_progress" then return end
        side = code == "A" and "Alliance" or "Horde"
    elseif p.kind == "C" then
        side, done = p.payload:match("^[^:]*:[^:]*:([^:]*):"), true
    elseif p.kind == "TV" then
        side, done = net.VictoryOf(p.payload), true
        if not side then return end
    elseif p.kind == "BC" then
        side = addon.CityBosses and addon.CityBosses:SideOf(p.payload)
        if not side then return end
    elseif p.kind ~= "ZR" and p.kind ~= "FK" then
        return
    end
    local faction = transport == "BNET" and sync.GetBetaBNetTargetInfo and sync:GetBetaBNetTargetInfo(bnetID) or nil
    -- (One of ours heard from a friend of our own side takes the second way like any other copy.)
    if (transport == "RAID" or transport == "PARTY") and side ~= mine and not retry
        and self:IsEnemyMate(p.path[#p.path]) then
        -- 2.12.1: heard in a group of both factions from a mate of the other one: as from a Battle.net
        -- friend. (The whole raid heard it: a few of us pass it on, SyncDirectory MULTICAST_SPEAKERS.)
        p.path = { p.path[1] }
        self.stats.crossHandsReset = (self.stats.crossHandsReset or 0) + 1
    elseif transport == "BNET" and not (side == mine and faction == mine) then
        -- 2.12.1: the end of a capture of theirs that came with its four names starts again under its
        -- author's name and ours, as its start does: told as map news only, it came later and without
        -- its name, and whoever followed another assault of that point left it out. With fewer names
        -- it goes on as it is.
        if done and p.kind ~= "TV" and #p.path < MAX_PATH then return end
        if (faction ~= "Alliance" and faction ~= "Horde") or faction == mine or side == mine then return end
        -- (A release says no side: not one whose author we know as a player of ours.)
        if not side and sync.GetBetaPeerFaction and sync:GetBetaPeerFaction(p.path[1]) == mine then return end
        p.path, p.crossFrom = { p.path[1] }, bnetID
        self.stats.crossHandsReset = (self.stats.crossHandsReset or 0) + 1
    elseif (side or p.kind == "ZR" and net.ReleaseSide(p)) == mine and not retry and #p.path >= MAX_PATH
        and self:HasLiveEnemyBridge() then
        -- (3.0.0: a release too. The start had crossed and not the end: two minutes more of a capture given up.)
        local share = (done or p.kind == "ZR") and 1 or crossShare()
        if share < 1 and hashFrac(me:lower() .. "|" .. tostring(p.path[1]):lower() .. "|" .. tostring(p.id)) >= share then
            self.stats.crossElectionSkipped = (self.stats.crossElectionSkipped or 0) + 1
            return
        end
        local copy = { region = p.region, id = p.id, at = p.at, target = "*", path = { p.path[1], me },
            kind = p.kind, payload = p.payload, crossOnly = true, skipChannel = true, skipGroup = true,
            skipGuild = true, heardOn = transport }
        if self:Queue(copy) == true then
            self.stats.crossHandsSent = (self.stats.crossHandsSent or 0) + 1
        end
    end
end
-- 2.5.0: did this player's own presence, heard first-hand in the last `maxAge` seconds (half an
-- hour by default: a contact that hears us sends none again), say it holds a live Battle.net
-- friend of the other faction? (SyncDirectory: such contacts are served first.)
function net:IsKnownBridge(name, maxAge)
    local at = type(name) == "string" and sameFactionBridges[name:lower()] or nil
    -- (at > 0: a bridge that stopped saying so is written -1000, which is "lately" on a machine
    -- started a few minutes ago.)
    return at ~= nil and at > 0 and GetTime() - at <= (tonumber(maxAge) or 1800)
end
-- Two maps that differ (1.8.2, see localMapStamp). Decided per difference, not per
-- neighbour: a hundred neighbours holding the same other map are one question. The
-- difference is known by the gap between the two digests: the digest is a sum of
-- entry hashes, so a capture both sides learn leaves that gap unchanged. A
-- difference no reply can repair (a keep whose capturer is not ranked here) thus
-- keeps its place in the retry schedule through every later capture, instead of
-- being asked again at once each time the map moves.
--  * The neighbour's sum is not lower: it holds a capture we lack. Pull now; if our
--    map did not change (reply lost or refused), again after 1, 2, 4, 8, 16, then every
--    30 min (2.0.2; a Battle.net friend: every 10 min).
--  * Its sum is lower: it lacks one of ours and pulls on our own presence. It may
--    still hold one we lack; that shows once it has caught up (its sum passes ours).
--    Should it never catch up, it is pulled anyway after 5 min by about MAP_DIFF_ASKERS
--    of the channel neighbours that hear it, drawn afresh every 10 min, or by us when it
--    is a Battle.net friend (only its friends hear it). 2.0.2: past 20 min the draw
--    thins out (half as many askers, then a quarter, then a sixth from the hour on), and
--    each asker waits 10, 20, 40, then 60 min between its own pulls (a friend: 10 min).
-- Returns the difference's row when a pull is due (the caller stamps it once sent).
-- 2.0.2: 64 differences remembered (at 16, a seventeenth evicted the oldest, which was
-- then asked again at once), and a difference that answers do not repair is asked on a
-- doubling pace: 1, 2, 4, 8, 16, then every 30 min (was every 10 min for ever) on the
-- upper branch. On the lower one the pace per client alone changed little on a busy
-- channel (the askers are drawn afresh each 10 min: about 4 pulls every 10 min for ever),
-- so the draw itself thins out with the difference's age. A keep claim part of the
-- clients refuse (capturer's guild unknown to their ranking) is such a difference:
-- bench of 86 clients, 4 of them = 117 KB of whispers a minute against 12-17 with none.
-- A Battle.net friend keeps the 10 min: it is our only way to the other faction's map.
net.MAP_DIFF_ROWS, net.MAP_DIFF_ASKERS = 64, 4
net.MAP_DIFF_MAX_WAIT, net.MAP_DIFF_MAX_WAIT_LOW, net.MAP_DIFF_FRIEND_WAIT = 1800, 3600, 600
-- A 1.8.1 neighbour only says its newest capture: when that is not newer than ours
-- it cannot tell a hole, and it is pulled no more than once per this many seconds
-- for its whole side (the pace of the periodic pull), not on every presence.
net.STAMP_ONLY_GAP = 150
-- tonumber(text, 36) stops at 32 bits on some builds; the sum of the dates is larger.
function net.ParseBase36(text)
    local value = 0
    for i = 1, #text do
        local byte = text:byte(i)
        local digit = (byte >= 48 and byte <= 57 and byte - 48) or (byte >= 97 and byte <= 122 and byte - 87) or nil
        if not digit then return nil end
        value = value * 36 + digit
    end
    return #text > 0 and value or nil
end
-- 2.1.1: a presence said in the guild is heard by all of it in the same second, and few
-- presences are said there: routes stay a small part of the guild, so CountDirectPeers says
-- little about how many hear this one. Without this, each guild mate lacking a capture would
-- pull the same player at once (the channel avoids it with map news, which a guild may not
-- carry). About MAP_DIFF_ASKERS of them ask, others per 10 min; a client still waiting for
-- its login map always asks.
function net:GuildPresenceLeavesUsQuiet(origin, now)
    local guildLane = addon.GuildLane
    if not guildLane then return false end
    if addon.IsCaptureSyncPending and addon:IsCaptureSyncPending() then return false end
    local share = self.MAP_DIFF_ASKERS / math.max(1, guildLane:PeerCount())
    if share >= 1 then return false end
    local me = sync.GetPlayerFullName and sync:GetPlayerFullName() or ""
    return hashFrac(tostring(me):lower() .. "|" .. tostring(origin):lower() .. "|"
        .. math.floor(now / 600)) >= share
end
-- 2.12.1: the same for a presence said to a raid, when only the capture it names is news to us: a few ask
-- (MAP_DIFF_ASKERS), the others ask the next mate that names it. A party asks at once.
function net:RaidPresenceLeavesUsQuiet(origin, now, transport)
    local size = transport == "RAID" and GetNumGroupMembers and tonumber(GetNumGroupMembers()) or 0
    if size <= 8 or (addon.IsCaptureSyncPending and addon:IsCaptureSyncPending()) then return false end
    local me = sync.GetPlayerFullName and sync:GetPlayerFullName() or ""
    return hashFrac(tostring(me):lower() .. "|" .. tostring(origin):lower() .. "|"
        .. math.floor(now / 600)) >= self.MAP_DIFF_ASKERS / size
end
-- newer: its newest capture is later than ours: we lack that one whatever the sums say (2.12.1).
function net:MapDiffDue(digest, sum, peerDigest, peerSum, origin, now, friend, newer)
    local rows = self.mapDiffs
    if not rows then rows = {}; self.mapDiffs = rows end
    local key = (peerDigest - digest) % 2147483647
    local row = rows[key]
    if not row then
        local count, oldestKey, oldestAt = 0, nil, nil
        for other, entry in pairs(rows) do
            count = count + 1
            if not oldestAt or entry.seen < oldestAt then oldestKey, oldestAt = other, entry.seen end
        end
        if count >= self.MAP_DIFF_ROWS and oldestKey then rows[oldestKey] = nil end
        row = { first = now, seen = now, at = -100000, tries = 0 }
        rows[key] = row
    end
    row.seen = now
    if peerSum >= sum or newer then
        local cap = friend and net.MAP_DIFF_FRIEND_WAIT or net.MAP_DIFF_MAX_WAIT
        -- A keep claim refused because our ranking did not know its capturer (or under that
        -- guild) becomes acceptable once the ranking learns him: then 10 min at most, as in
        -- 2.0.1 (SyncOutpost GetLearnedCapturerGeneration).
        local learned = sync.GetLearnedCapturerGeneration and sync:GetLearnedCapturerGeneration() or 0
        if learned > (row.learned or 0) then cap = math.min(cap, 600) end
        local wait = row.tries == 0 and 0 or math.min(cap, 60 * 2 ^ (row.tries - 1))
        if now - row.at < wait then return nil end
        -- Taken as the new baseline only once the pull is really sent (the caller): a
        -- pull held back by the budget or the origin gap keeps the shorter wait.
        row.learnedSeen = learned
        return row
    end
    local lowCap = friend and net.MAP_DIFF_FRIEND_WAIT or net.MAP_DIFF_MAX_WAIT_LOW
    if now - row.first < 300 or now - row.at < math.min(lowCap, 600 * 2 ^ math.max(0, row.tries - 1)) then
        return nil
    end
    local spread = math.min(6, 2 ^ math.floor((now - row.first) / 1200))
    local share = friend and 1 or self.MAP_DIFF_ASKERS / math.max(1, self:CountDirectPeers()) / spread
    if share < 1 then
        local me = sync.GetPlayerFullName and sync:GetPlayerFullName() or ""
        if hashFrac(tostring(me):lower() .. "|" .. tostring(origin):lower() .. "|"
            .. math.floor(now / 600)) >= share then return nil end
    end
    return row
end
local heldForwards, heldCount = {}, { bridge = 0, group = 0 }
-- (2.2.2: group 256: whispered chain facts are held too, a busy raid filled 128.)
local HELD_FORWARD_MAX = { bridge = 256, group = 256 }
local function holdForward(key, p, mode, groupHeardOn)
    local hold = net.BridgeChannelHold or {}
    local lo, hi = tonumber(hold[1]) or 0, tonumber(hold[2]) or 0
    if heldForwards[key] then return true end
    if hi <= 0 or heldCount[mode] >= HELD_FORWARD_MAX[mode] then return false end
    -- Only a client with a channel is a bridge to it; elsewhere forward at once.
    if mode == "bridge" and not (sync.GetChannelId and sync:GetChannelId()) then return false end
    -- 2.2.2: nor while the channel does not carry (the hold spaces bridges on a live channel).
    local lane = addon.GuildLane
    if mode == "bridge" and lane and lane.ChannelDown and lane:ChannelDown() then return false end
    -- Terminal events and urgent ones (siege start, active capture, call to arms)
    -- wait 1-4 s only: a Battle.net alert reached remote defenders ~8 s late.
    if isTerminal(p) or isUrgent(p) then lo, hi = math.min(lo, 1), math.min(hi, 4) end
    -- One delay per (client, origin) pair, not per packet: packets of the same
    -- origin keep their order through the hold (C before TV), while different
    -- clients spread over the window.
    local me = sync.GetPlayerFullName and sync:GetPlayerFullName() or ""
    local frac = hashFrac(tostring(me):lower() .. "|" .. tostring(p.path[1] or ""):lower())
    local entry = { p = p, mode = mode }
    heldForwards[key] = entry
    heldCount[mode] = heldCount[mode] + 1
    C_Timer.After(lo + frac * math.max(0, hi - lo), function()
        if heldForwards[key] ~= entry then return end
        heldForwards[key] = nil
        heldCount[mode] = heldCount[mode] - 1
        if entry.heard then
            if mode == "group" then return end
            -- Keep only what the channel cannot reach: enemy bridges and friends
            -- never heard on our channel.
            p.skipChannel, p.skipGroup, p.heardOn = true, true, "CHANNEL"
        end
        -- 2.6.0: a group hold makes its group-only copy now: most holds are cancelled by a mate's
        -- copy (entry.heard above), and the copy made on arrival was garbage.
        local out = p
        if mode == "group" then
            out = { region = p.region, id = p.id, at = p.at, target = p.target, path = p.path,
                kind = p.kind, payload = p.payload, groupOnly = true, skipChannel = true,
                heardOn = groupHeardOn }
        end
        if net:Queue(out) == true then
            local stat = mode == "group" and "groupCopiesSent" or "bridgeForwardsSent"
            net.stats[stat] = (net.stats[stat] or 0) + 1
        elseif mode == "bridge" then
            remember(forwardRetry, forwardRetryOrder, key, GetTime(), 250)
        end
    end)
    return true
end
-- A copy of a held packet heard on the channel (bridge entry) or in the group
-- (group entry): someone else carried it there. Only the id and the origin are
-- read from the wire, without copying its body.
local function noteHeardCopy(wire, transport)
    if type(wire) ~= "string" then return end
    if transport ~= "CHANNEL" and transport ~= "RAID" and transport ~= "PARTY" then return end
    if heldCount.bridge + heldCount.group == 0 then return end
    local id, origin = wire:match("^[^|]*|([^|]*)|[^|]*|[^|]*|([^|,]*)")
    if not id or not origin or origin == "" then return end
    local key = origin:lower() .. ":" .. id
    if transport == "CHANNEL" then
        local entry = heldForwards[key]
        if entry and not entry.heard then
            entry.heard = true
            net.stats.bridgeForwardsCancelled = (net.stats.bridgeForwardsCancelled or 0) + 1
        end
    elseif transport == "RAID" or transport == "PARTY" then
        local entry = heldForwards["G:" .. key]
        if entry and not entry.heard then
            entry.heard = true
            net.stats.groupCopiesCancelled = (net.stats.groupCopiesCancelled or 0) + 1
        end
    end
end
-- Duplicate check on the raw wire, before decode and identity work. Same key as
-- Receive records (origin = first path node, which decode requires canonical).
-- A seal holds the packet's origin timestamp: a copy is a duplicate only when its
-- origin:id AND its timestamp match. The origin of a relayed copy is not
-- authenticated and ids are predictable (session + serial): a forged relayed copy
-- carrying a victim's next ids used to seal them on every hearer and silence the
-- victim's genuine packets.
-- Seal of a handled packet: its origin time AND a sample of its content (kind, then
-- length and first/last 48 bytes of the payload). Ids are predictable (session +
-- serial): a forged relayed copy reusing a victim's next id in the same second only
-- seals itself, the genuine packet (whose content the forger cannot know) is still
-- handled. Every copy of one packet carries the same kind and payload.
-- One table for the seal helpers: this chunk is close to Lua 5.1's 200 locals.
local sealer = { MOD = 1048573 }
function sealer.range(s, from, to, h)
    local mod = sealer.MOD
    local stop = math.min(to, from + 47)
    for i = from, stop do h = (h * 31 + s:byte(i)) % mod end
    for i = math.max(stop + 1, to - 47), to do h = (h * 31 + s:byte(i)) % mod end
    return (h * 31 + math.max(0, to - from + 1)) % mod
end
-- origin time * 2^20 + sample (exact below 2^53 for any 21st-century date)
function sealer.of(at, kind, payload)
    local h = sealer.range(kind, 1, #kind, 7)
    return math.floor(tonumber(at) or 0) * 1048576 + sealer.range(payload, 1, #payload, h)
end
-- Same value from the raw wire's "kind|payload" tail, without splitting it.
function sealer.body(at, body)
    local bar = body:find("|", 1, true)
    if not bar then return nil end
    local h = sealer.range(body, 1, bar - 1, 7)
    return math.floor(tonumber(at) or 0) * 1048576 + sealer.range(body, bar + 1, #body, h)
end
local function alreadySeen(wire, sender)
    if type(wire) ~= "string" then return false end
    local pool, id, at, target, path, body = strsplit("|", wire, 6)
    local origin = path and path:match("^[^,]+")
    local sealed = id ~= nil and origin ~= nil and seen[origin:lower() .. ":" .. id] or nil
    local known = sealed ~= nil and type(body) == "string" and sealed == sealer.body(at, body)
    local item = known and pendingPresence[origin:lower()]
    -- An authenticated last hop that sends back this exact presence already has
    -- it. Cancel only that peer's remaining copy, never another peer's or the
    -- realm/group broadcast. No change to heartbeat cadence or peer lifetime.
    if not item or item.p.id ~= id or item.p.region ~= pool or item.p.at ~= tonumber(at)
        or item.p.target ~= target or type(body) ~= "string" then return known end
    local kind, payload = strsplit("|", body, 2)
    if kind == "NH" and item.p.payload == payload and same(path:match("[^,]+$"), sender) then
        for i = item.index, #item.tasks do
            local task = item.tasks[i]
            if not task.skip and not task.sending and task.recipient and same(task.recipient, sender) then
                task.skip = true
                net.stats.presenceCopiesSkipped = (net.stats.presenceCopiesSkipped or 0) + 1
            end
        end
    end
    return known
end
local function encode(p)
    return table.concat({ p.region, p.id, tostring(p.at), p.target,
        table.concat(p.path, ","), p.kind, p.payload }, "|")
end
local function decode(wire)
    if type(wire) ~= "string" or #wire > MAX_PACKET then return nil end
    local pool, id, at, target, path, kind, payload = strsplit("|", wire, 7)
    at = tonumber(at)
    local normalizedPool = addon.RealmPools:NormalizeRegionPool(pool)
    if normalizedPool ~= region() or not id or #id > 64 or not id:match("^[%w%-]+$")
        or not at or at ~= math.floor(at) or serverNow() - at > TTL or at - serverNow() > 30
        or not allowed[kind] or not payload or payload:find("[%c]")
        or (target ~= "*" and canonical(target) ~= target) then return nil end
    if type(path) ~= "string" or path == "" then return nil end
    local nodes
    if not path:find(",", 1, true) then
        -- One hop (the origin heard first-hand, most packets): the loop below would
        -- yield this single name, so its verdict is canonical(path) == path.
        if canonical(path) ~= path then return nil end
        nodes = { path }
    else
        local unique = {}
        nodes = {}
        for name in path:gmatch("[^,]+") do
            if canonical(name) ~= name or unique[name:lower()] then return nil end
            nodes[#nodes + 1] = name
            unique[name:lower()] = true
        end
        if #nodes < 1 or #nodes > MAX_PATH or table.concat(nodes, ",") ~= path then return nil end
    end
    return { region = normalizedPool, id = id, at = at, target = target, path = nodes, kind = kind, payload = payload }
end
-- (A route written for a greeting, row.directory, only carries that whisper: nobody is a
-- peer before something of theirs came back. See NoteDirectoryRoute.)
function net:IsPeer(name)
    local key = canonical(name)
    local row = key and self.peers[key:lower()]
    return row ~= nil and GetTime() - row.at <= 300 and not row.directory
end
-- Path length of the freshest known route to a peer (1 = heard directly from it,
-- e.g. our own Battle.net friend). nil when unknown or stale.
function net:GetPeerHops(name)
    local key = canonical(name)
    local row = key and self.peers[key:lower()]
    if not row or GetTime() - row.at > 300 or row.directory then return nil end
    return tonumber(row.hops)
end
-- 2.2.0: a player found in the channel's member list (SyncDirectory.lua) is greeted by
-- whisper, and an addressed packet needs a route: this one goes straight to that player. It
-- makes no neighbour (IsPeer, GetDirectPeers and the counts leave it out) until a packet of
-- theirs comes back: Receive then writes the route that packet came by and drops the mark (a
-- neighbour when it came first-hand, a relayed route otherwise). A live route is never replaced.
-- mate (2.12.1): a member of our group, reached by whisper whatever we heard of him: a route through
-- somebody else is replaced (a presence is never passed on, the greeting was lost there).
function net:NoteDirectoryRoute(name, mate)
    local key = canonical(name)
    if not key or same(key, sync:GetPlayerFullName()) then return false end
    local lower = key:lower()
    local row = self.peers[lower]
    if row and GetTime() - row.at <= 300 and not (mate and not row.bnet and (tonumber(row.hops) or 1) > 1) then return false end
    if row then
        row.name, row.at, row.via, row.transport, row.bnet, row.hops, row.directory =
            key, GetTime(), key, "WHISPER", nil, 1, true
    else
        remember(self.peers, peerOrder, lower, { name = key, at = GetTime(), via = key,
            transport = "WHISPER", hops = 1, directory = true }, self.PEER_RING_LIMIT or PEER_RING, IsPagedSessionPeer)
    end
    return true
end
-- 2.2.2: the game said this player is offline ("no player named", SyncDirectory NoteUnreachable):
-- a direct whisper route to it is no neighbour any more. Battle.net routes are left alone.
function net:ForgetDirectRoute(name)
    local key = canonical(name)
    local row = key and self.peers[key:lower()]
    if not row or row.bnet or row.transport ~= "WHISPER" then return false end
    row.at = GetTime() - 301
    return true
end
-- Secondes depuis le dernier paquet de ce pair (nil si inconnu ou perime).
-- Catch-up is point-to-point since 1.2.4: a map, ranking or history exchange only
-- runs between direct neighbours (same channel/group/whisper, or a Battle.net
-- friend). The relay carries live traffic only. Forwarding every exchange across
-- up to four hops multiplied one reply into thousands of copies at evening peaks.
-- Guild/class hints answered by many peers (GY, CA) and their targeted requests
-- (GR, CR; a relayed one is ignored on arrival anyway) follow the same rule.
-- Guild identity (GI) is never relayed either: OnReceiveGuildIdentity only
-- applies the owner's own direct copy (KillSyncSenderOwnsPlayer rejects any relayed
-- origin), so forwarded GI was dropped by every receiver while costing about a
-- quarter of relay bytes (2026-10-01). The owner still sends its own copies to its
-- channel, group and Battle.net friends.
local CATCHUP_KINDS = {}
for kind in ("SR ZA HR HA HB LK LC LR LO LOC GY CA GR CR AQ AL SQ SL"):gmatch("%S+") do CATCHUP_KINDS[kind] = true end
local function isPointToPointCatchup(kind, target)
    return CATCHUP_KINDS[kind] == true and target ~= nil and target ~= "*"
end
function net:IsDirectPeer(name)
    return self:GetPeerHops(name) == 1
end
-- Direct neighbours to pick catch-up partners from (callers keep one to three): at
-- most DIRECT_PEER_SAMPLE live routes read around the route ring from a random
-- place (every neighbour equally likely; walking from the newest end made every
-- client ask the same recent logins), plus every Battle.net friend's route, sorted
-- by name. With a launch-size table (8,000) every caller sorted thousands of names.
local DIRECT_PEER_SAMPLE = 250
function net:GetDirectPeers()
    local now, names, taken = GetTime(), {}, {}
    local function take(row)
        if row and not taken[row] and now - row.at <= 300 and tonumber(row.hops) == 1 and not row.directory then
            taken[row] = true
            names[#names + 1] = row.name
        end
    end
    local first, last = peerOrder.first or 1, peerOrder.last or 0
    if last - first + 1 <= DIRECT_PEER_SAMPLE then
        -- Small table: every route (cheap, and independent of the ring's order).
        for _, row in pairs(self.peers) do take(row) end
    else
        local size = last - first + 1
        local start = math.random(0, size - 1)
        for step = 0, size - 1 do
            if #names >= DIRECT_PEER_SAMPLE then break end
            local key = peerOrder[first + (start + step) % size]
            if key then take(self.peers[key]) end
        end
    end
    local targets = sync.GetBetaBNetTargets and sync:GetBetaBNetTargets() or {}
    for _, id in ipairs(targets) do
        local _, character = nil, nil
        if sync.GetBetaBNetTargetInfo then _, character = sync:GetBetaBNetTargetInfo(id) end
        if type(character) == "string" then take(self.peers[character:lower()]) end
    end
    table.sort(names)
    return names
end
-- Relais en service (option activee) : la taille des combats est alors partagee.
function net:IsEnabled() return enabled() end
-- Every live direct route (GetDirectPeers only returns a sample). Read for
-- every broadcast request received (answer chance): kept 5 s, the table holds
-- thousands of neighbours at launch.
local directCountCache = { at = -1000, value = 0, peers = nil, routes = 0 }
function net:CountDirectPeers()
    local now = GetTime()
    -- 2.6.0: routes held, O(1) (peerOrder spans the keys remember() put in self.peers).
    local routes = (peerOrder.last or 0) - (peerOrder.first or 1) + 1
    -- The walk costs ~1-2.5 ms in one frame at 8,000 routes. Past 200 neighbours the count is
    -- kept 30 s while the route table grew or shrank by less than a fifth: readers only scale
    -- answer chances with it (a count kept high only lowers them); a login wave still
    -- recounts every 5 s.
    local ttl = 5
    if directCountCache.value >= 200
        and math.abs(routes - directCountCache.routes) * 5 <= directCountCache.routes then
        ttl = 30
    end
    if directCountCache.peers == self.peers and now - directCountCache.at < ttl then
        return directCountCache.value
    end
    local count = 0
    for _, row in pairs(self.peers) do
        if now - row.at <= 300 and tonumber(row.hops) == 1 and not row.directory then count = count + 1 end
    end
    directCountCache.at, directCountCache.value, directCountCache.peers, directCountCache.routes =
        now, count, self.peers, routes
    return count
end
-- 2.0.3: does this neighbour's own last presence (150 s at most, by its own clock and by
-- ours) say it holds the map we would serve? Same content digest and date sum ("~z", see
-- localMapStamp): the map pages of an answer to it alone would carry nothing it lacks.
-- Only for a request of the same session as that presence (a relay session is new at
-- every load: after a /reload the old presence says nothing of the reloaded map).
net.PEER_MAP_FRESH_SEC = 150
function net:PeerHoldsOurMap(name, session)
    if type(session) ~= "string" or session == "" then return false end
    local key = canonical(name)
    local row = key and pagedCapabilities[key:lower()]
    local fresh = self.PEER_MAP_FRESH_SEC
    -- (row.at: when that very presence was heard; the map fields are only written for it.)
    if not row or not row.mapDigest or not row.mapSum or row.mapSession ~= session or GetTime() - (row.at or 0) > fresh
        or serverNow() - (tonumber(row.originAt) or 0) > fresh then return false end
    -- Our own map as it is now, not as cached up to 5 s ago (a live capture since).
    mapStampCache.at = -1000
    local _, sum, digest = localMapStamp()
    -- An empty stamp of ours (every zone still waiting for a login map) proves nothing.
    -- (A neighbour in that state shows an empty stamp, which never equals ours.)
    if (tonumber(digest) or 0) == 0 or (tonumber(sum) or 0) == 0 then return false end
    return row.mapDigest == digest and row.mapSum == sum
end
-- The release a neighbour's own presence states ("2.0.1"), for the report only.
function net:GetPeerRelease(name)
    local key = canonical(name)
    local row = key and pagedCapabilities[key:lower()]
    if not row or GetTime() - row.at > 300 then return nil end
    return row.release
end
-- 2.2.2: the same, from a presence heard up to `maxAge` seconds ago (a release does not change
-- under a running client; the ranking's wide rounds only need to know it is not older).
function net:GetPeerReleaseWithin(name, maxAge)
    local key = canonical(name)
    local row = key and pagedCapabilities[key:lower()]
    if not row or GetTime() - row.at > (tonumber(maxAge) or 300) then return nil end
    return row.release
end
function net:GetPeerPagedProtocol(name)
    local key = canonical(name)
    local row = key and pagedCapabilities[key:lower()]
    if not row or GetTime() - row.at > 300 then return nil end
    return row.version
end
-- 1.8.2: a neighbour whose own presence says less than v7 runs a client from before
-- 1.7.0. Such a client gives a kept capital back to its faction 15 min after every
-- truce and serves that as a newer capture. Its map is neither asked for nor taken,
-- and it is not served ours. Update required, no fallback (as for the ranking since
-- 1.7.5). What it sent to neighbours that are not updated yet still comes back in
-- their maps, as any capture does.
net.MAP_MIN_PROTOCOL = 7
-- 2.0.2: from the day the truce is retired (Zones.TRUCELESS_FROM) a client whose own
-- presence does not say "~t0" still runs the truce: after a victory it refuses the
-- loser's captures for fifteen minutes, then serves the front with a newer date. Same
-- treatment from that day on: its map is neither asked for nor taken, and it is not
-- served ours. Update required, no fallback. Before that day the mark changes nothing.
function net.MapCutActive()
    local from = addon.Zones and tonumber(addon.Zones.TRUCELESS_FROM)
    return from ~= nil and ((GetServerTime and GetServerTime()) or time()) >= from
end
-- From that day a neighbour whose presence was never heard is out as well: its map pages
-- could be an older client's re-dated front, taken blind. A presence is heard within two
-- minutes, and every pull is made on one. A presence heard once keeps saying what it said
-- (a release does not change within a session): an instance or two lost presences no
-- longer put an updated neighbour out for a while.
function net:IsOutdatedMapPeer(name)
    local key = canonical(name)
    local row = key and pagedCapabilities[key:lower()]
    if not row then return net.MapCutActive() end
    if row.version < self.MAP_MIN_PROTOCOL then return true end
    -- "truceless" holds the map layout its presence says (2.0.3), true for a "~t0"
    -- presence without one, nil for an older one (one field: the row keeps 8 keys).
    local layout = type(row.truceless) == "string" and row.truceless or nil
    if layout ~= net.LocalMapLayout() then return true end
    -- "~y" comes with "~t0": a neighbour saying our layout runs no truce.
    return false
end
-- 2.2.0: has a presence of this player been heard first-hand this session (whatever it said)?
function net:HeardPresenceOf(name)
    local key = canonical(name)
    return key ~= nil and pagedCapabilities[key:lower()] ~= nil
end
-- A neighbour whose own presence says a map layout, and another one than ours. A
-- presence without one (2.0.2) is not "another" here: the request's stated version
-- decides for it (Sync:IsOutdatedMapPeer).
function net:PeerLayoutDiffers(name)
    local key = canonical(name)
    local row = key and pagedCapabilities[key:lower()]
    local layout = row and type(row.truceless) == "string" and row.truceless or nil
    return layout ~= nil and layout ~= net.LocalMapLayout()
end
-- 2.12.1: the members of our group whose own presence states another map layout ("Name (2.11.0)"):
-- their points are not ours, and nothing on screen said so.
function net:OutdatedGroupMates()
    local out = {}
    if not IsInGroup() or not sync.CanonicalForeverNameFromUnit then return out end
    local prefix, count = "party", 4
    if IsInRaid() then prefix, count = "raid", GetNumGroupMembers() or 0 end
    for i = 1, count do
        local unit = prefix .. i
        local name = UnitExists(unit) and not UnitIsUnit(unit, "player") and sync:CanonicalForeverNameFromUnit(unit)
        if type(name) == "string" and name ~= "" and self:PeerLayoutDiffers(name) then
            local release = pagedCapabilities[canonical(name):lower()].release
            out[#out + 1] = name .. (release and (" (" .. release .. ")") or "")
        end
    end
    return out
end
function net:IsDispatching(sender)
    return self.context ~= nil and same(self.context.origin, sender)
end
-- Only the last hop is authenticated by WoW/BNet. Any earlier origin is written
-- by that gateway: a modified client can put any name in path[1]. Such an origin
-- must never own a score, a capture credit or an identity claim.
function net:IsRelayedOrigin(sender)
    local context = self.context
    return context ~= nil and (tonumber(context.hops) or 0) > 0 and same(context.origin, sender)
end
function net:IsTargetedDispatch()
    return self.context ~= nil and self.context.targeted == true
end
-- The same broadcast was queued by this client within 2 s: its channel/group
-- copies already carry it, a legacy direct copy would only duplicate it.
function net:CarriesBroadcast(kind, payload)
    if not active() then return false end
    local at = recent[tostring(kind) .. "|*|" .. tostring(payload or "")]
    return at ~= nil and GetTime() - at < 2
end
-- Packet dispatched straight from its author over our channel or group.
-- Heard first-hand on the faction channel (not in a group, not through a hop).
function net:IsDirectChannelDispatch()
    local c = self.context
    if c == nil or (tonumber(c.hops) or 0) ~= 0 then return false end
    -- 2.1.1: with no channel of our own, the guild stands in for it (map news: said, heard).
    return c.transport == "CHANNEL" or (c.transport == "GUILD" and not sync:GetChannelId())
end
-- 2.12.1: first-hand in our group: a map news said there is heard too (it is told outside as well).
function net:IsDirectGroupDispatch()
    local c = self.context
    return c ~= nil and (tonumber(c.hops) or 0) == 0 and (c.transport == "RAID" or c.transport == "PARTY")
end
function net:IsDirectLocalDispatch()
    local c = self.context
    return c ~= nil and (tonumber(c.hops) or 0) == 0
        and (c.transport == "CHANNEL" or c.transport == "RAID" or c.transport == "PARTY")
end
-- Rows sorted by bytes actually sent: what costs the most on the relay.
function net:GetKindDiagnostics(maxRows)
    local list = {}
    for kind, row in pairs(self.kindStats) do
        list[#list + 1] = { kind = kind, row = row }
    end
    table.sort(list, function(a, b)
        if a.row.bytes ~= b.row.bytes then return a.row.bytes > b.row.bytes end
        return a.kind < b.kind
    end)
    local lines = { "Relay by type since login (KB sent / admitted / refused or dropped):" }
    local parts = {}
    for i = 1, math.min(#list, tonumber(maxRows) or 12) do
        local e = list[i]
        parts[#parts + 1] = string.format("%s %.1f/%d/%d", e.kind, e.row.bytes / 1024, e.row.queued, e.row.dropped)
        if #parts == 4 then
            lines[#lines + 1] = "  " .. table.concat(parts, ", ")
            parts = {}
        end
    end
    if #parts > 0 then lines[#lines + 1] = "  " .. table.concat(parts, ", ") end
    if #list == 0 then lines[#lines + 1] = "  nothing relayed yet" end
    lines[#lines + 1] = string.format("Catch-up relay: %d queued (%d reserved), %d B/s reserved within 1000 B/s; NH saved: %d copies, %d replaced.",
        laneSize(catchupLane), CATCHUP_QUEUE, CATCHUP_RATE,
        self.stats.presenceCopiesSkipped or 0, self.stats.presenceCoalesced or 0)
    local mapQueued, pagedQueued = queuedMapCount(), queuedPagedCount()
    lines[#lines + 1] = string.format("Catch-up detail now: %d map, %d paged v5-v7 (max %d), %d legacy/other; paged producer backpressure checks: %d.",
        mapQueued, pagedQueued, PAGED_QUEUE,
        laneSize(catchupLane) - mapQueued - pagedQueued,
        self.stats.pagedBackpressureChecks or 0)
    lines[#lines + 1] = string.format("Relay outcomes since login: local admission refused %d, forward admission refused %d, evicted %d, expired %d, failed BNet copies %d, retry abandoned %d, channel copies skipped %d.",
        self.stats.localRejected or 0, self.stats.relayRejected or 0,
        self.stats.displaced or 0, self.stats.expired or 0,
        self.stats.bnetAbandoned or 0, self.stats.retryAbandoned or 0,
        self.stats.channelSkipped or 0)
    -- 2.9.1: kill totals evicted all the same (every other waiting packet went first; the next
    -- kill or a pull brings the total back), and third-party totals held to the first-contact
    -- bound (a pull raises them).
    lines[#lines + 1] = string.format("Kill totals: evicted from the queue %d; totals of players new to us held to the first-contact bound %d.",
        self.stats.killsDisplaced or 0,
        self.stats.unsolicitedTotalsClamped or 0)
    -- "dropped" mixes intentional refusals with real losses: break it down.
    local noRoute = (self.stats.localNoTask or 0) + (self.stats.forwardNoTask or 0)
    lines[#lines + 1] = string.format("Drops explained: %d copies relayed for others refused by the relay budget (incl. %d pages of already incomplete maps skipped on purpose); %d own messages refused (%d of them rows for one peer, offered again by their sender); %d evicted and %d expired in the queue; %d without a route.",
        self.stats.relayRejected or 0, self.stats.zaBatchSkipped or 0,
        self.stats.localRejected or 0, self.stats.localRetried or 0, self.stats.displaced or 0,
        self.stats.expired or 0, noRoute)
    lines[#lines + 1] = string.format("No forwarding task: local %d (route missing/stale %d, loop %d), forward %d (route missing/stale %d, loop %d); path limit %d.",
        self.stats.localNoTask or 0, self.stats.localNoTaskMissing or 0,
        self.stats.localNoTaskLoop or 0, self.stats.forwardNoTask or 0,
        self.stats.forwardNoTaskMissing or 0, self.stats.forwardNoTaskLoop or 0,
        self.stats.forwardPathExhausted or 0)
    -- 2.0.2: rows of somebody else's exchange that clients before 2.0.2 still fan out.
    lines[#lines + 1] = string.format("Copies addressed to somebody else, not passed on: %d (%d had no route from here, the others were overheard on the channel or in a group). Broadcasts of others with nobody to pass them to here: %d.",
        self.stats.addressedNotPassed or 0, self.stats.addressedNoRoute or 0, self.stats.broadcastNowhere or 0)
    -- 2.0.2: keeps and outposts left out of our map answers because the requester holds them.
    if sync.GetOutpostKnownSkipped then
        lines[#lines + 1] = string.format("Keep and outpost rows left out of our map answers (the requester holds them): %d.",
            sync:GetOutpostKnownSkipped())
    end
    lines[#lines + 1] = string.format("VB relay: %d queued (max %d), %d B/s share, %d waiting updates coalesced.",
        laneSize(stateLane), STATE_QUEUE, STATE_RATE, self.stats.stateCoalesced or 0)
    lines[#lines + 1] = string.format("Waiting SR duplicates coalesced: %d (same origin/target only). Guild identities not relayed: %d. Outpost repeats not relayed: %d routine, %d progress. Waiting kill totals replaced by a newer one: %d.",
        self.stats.mapRequestsCoalesced or 0, self.stats.giForwardSkipped or 0,
        self.stats.routineForwardSkipped or 0, self.stats.progressForwardSkipped or 0,
        self.stats.killCoalesced or 0)
    -- 2.5.5: the fight brackets' share of the relay.
    lines[#lines + 1] = string.format("Fight brackets (FK): %d B/s share; relayed for others and not passed on past it: %d.",
        self.FK_SHARE_RATE, self.stats.fightShareSkipped or 0)
    -- 1.3.2 cross-faction live totals: what reached us, and what our own bridge did.
    lines[#lines + 1] = string.format("Enemy live totals received: %d from the channel, %d from Battle.net friends"
        .. " (their own kills: %d). Your bridge: %d posted on the channel, %d sent to enemy friends,"
        .. " %d skipped (already on the channel). Bridge share: %d%% (%d held back as fallback).",
        self.stats.enemyTotalsFromChannel or 0, self.stats.enemyTotalsFromFriends or 0,
        self.stats.enemyFriendKills or 0, self.stats.bridgeLKChannel or 0,
        self.stats.bridgeOut or 0, self.stats.bridgeLKCovered or 0,
        math.floor((net.GetBridgeShare and net:GetBridgeShare() or 1) * 100 + 0.5),
        self.stats.bridgeLKDeferred or 0)
    lines[#lines + 1] = string.format("Bridge election: %d same-faction bridges heard, crossing share %d%%"
        .. " (100%% up to %d), %d enemy copies of routine traffic and %d score rows left to the elected forwarders;"
        .. " %d captures not sent back to the side that made them.",
        sameFactionBridgeCount(), math.floor(crossShare() * 100 + 0.5), CROSS_FULL_BRIDGES,
        self.stats.crossElectionSkipped or 0, self.stats.bridgeOutElectedAway or 0,
        self.stats.captureBackSkipped or 0)
    -- 2.0.2: what our direct neighbours say they run (their own presence, last 5 min).
    do
        local counts, order, now = {}, {}, GetTime()
        for _, row in pairs(pagedCapabilities) do
            if type(row) == "table" and now - (row.at or 0) <= 300 then
                local release = row.release or "not stated"
                if not counts[release] then
                    counts[release] = 0
                    order[#order + 1] = release
                end
                counts[release] = counts[release] + 1
            end
        end
        table.sort(order, function(a, b)
            if counts[a] ~= counts[b] then return counts[a] > counts[b] end
            return a > b
        end)
        local parts = {}
        for i = 1, math.min(#order, 8) do parts[#parts + 1] = order[i] .. " x" .. counts[order[i]] end
        lines[#lines + 1] = "Neighbours by stated release (last 5 min): "
            .. (#parts > 0 and table.concat(parts, ", ") or "none heard")
            .. (#order > 8 and (", " .. (#order - 8) .. " other releases") or "") .. "."
    end
    local lb = addon.Leaderboard
    if lb and lb.GetHotIndexStats then
        local h = lb:GetHotIndexStats()
        lines[#lines + 1] = string.format("Ranking index rebuilds: %d full + %d meta-only finished;"
            .. " %d refreshed later (change not replayable); restarted %d.",
            h.completed or 0, h.metaOnly or 0, h.metaDrift or 0, h.abortedOther or 0)
    end
    return lines
end
-- /ov network: the bridges to the other faction and what the map exchange skipped.
-- The relay's own counters are in GetKindDiagnostics (/ov relay).
function net:GetBridgeDiagnostics()
    local lines = {}
    local enemies, live = 0, 0
    -- Named, with what each can do: "why no data from my friend of the other faction?"
    local named = {}
    local targets = sync.GetBetaBNetTargets and sync:GetBetaBNetTargets() or {}
    for _, id in ipairs(targets) do
        local faction, character
        if sync.GetBetaBNetTargetInfo then faction, character = sync:GetBetaBNetTargetInfo(id) end
        if (faction == "Alliance" or faction == "Horde") and faction ~= addon.PlayerFaction then
            enemies = enemies + 1
            local heard = bnetAlive(id)
            if heard then live = live + 1 end
            if #named < 4 and type(character) == "string" and character ~= "" then
                local capability = self:GetPeerPagedProtocol(character)
                local release = heard and self:GetPeerRelease(character) or nil
                named[#named + 1] = character .. " [" .. (not heard and "not heard under Overlord"
                    or capability and capability < self.MAP_MIN_PROTOCOL
                        and "before 1.7.0: no map, no ranking (update required)"
                    or self:IsOutdatedMapPeer(character)
                        and "outdated release or map layout: no map exchange (update required)"
                    or capability and capability < (sync.PAGED_ASK_PROTOCOL or 8)
                        and "live bridge; before 1.8.0: no ranking catch-up"
                    or capability and capability < (sync.PAGED_PROTOCOL or 9)
                        and "live bridge; 1.8.0: kills and captures, no races"
                    or capability and "live bridge; ranking catch-up"
                    or "live bridge; version not heard yet") .. (release and ("; states " .. release) or "") .. "]"
            end
        end
    end
    lines[#lines + 1] = string.format("Battle.net bridges: %d of %d opposite-faction friends heard in the last %d min"
        .. " (the others only get rotating copies)%s.", live, enemies, BNET_ALIVE_SEC / 60,
        #named > 0 and (": " .. table.concat(named, ", ") .. (enemies > #named and " ..." or "")) or "")
    lines[#lines + 1] = string.format("Map pulls on a neighbour's presence skipped (same map, or its turn to pull): %d;"
        .. " sent for a different map: %d; for a keep or outpost capture: %d.",
        self.stats.mapPullsNoNews or 0, self.stats.mapPullsForDiff or 0, self.stats.mapPullsForSites or 0)
    if (self.stats.mapPagesHeldSkipped or 0) > 0 then
        lines[#lines + 1] = string.format("Map answers sent without their map pages (the requester's presence"
            .. " showed this very map): %d.", self.stats.mapPagesHeldSkipped)
    end
    -- 2.3.2: answers that carried only the fronts the requester's marks showed different.
    if (self.stats.mapFrontsOnly or 0) + (self.stats.mapFrontsHeldSkipped or 0) > 0 then
        lines[#lines + 1] = string.format("Map answers with only the differing fronts: %d; with no front"
            .. " (the requester's marks showed this very map): %d.", self.stats.mapFrontsOnly or 0,
            self.stats.mapFrontsHeldSkipped or 0)
    end
    if (self.stats.outdatedPresences or 0) + (self.stats.outdatedMaps or 0) + (self.stats.outdatedRequests or 0) > 0 then
        lines[#lines + 1] = string.format("Outdated clients (update required): %d presences not asked for a map,"
            .. " %d map pages not taken, %d requests not answered.", self.stats.outdatedPresences or 0,
            self.stats.outdatedMaps or 0, self.stats.outdatedRequests or 0)
    end
    return lines
end
function net:IsUrgentPacket(kind, payload) return isUrgent({ kind = kind, payload = payload }) end
-- Queue sizes for the /ov sync summary (no mutation).
function net:GetQueueSummary()
    -- (2.8.2: total without the arena's queued packets: Sync's late copy of our own capture reads
    -- it, and the arena must never hold that back. They are counted apart.)
    local arena = queuedArenaCount()
    return { total = queuedCount() - arena, arena = arena, catchup = laneSize(catchupLane),
        catchupMax = CATCHUP_QUEUE, state = laneSize(stateLane), stateMax = STATE_QUEUE }
end
function net:IsEcho(kind, payload)
    return self.context and self.context.kind == kind and self.context.payload == payload
end
local pump
local function schedule()
    if pumping then return end
    pumping = true
    C_Timer.After(0.1, pump)
end
-- One budget for all beta packets, including each BNet recipient and each
-- group/channel copy. Never use one independent budget per gateway.
local tokens, budgetAt = 500, GetTime()
local catchupCredit, catchupAt = 500, GetTime()
local stateCredit, stateAt = 500, GetTime()
local mapServiceRun = 0
local mapControlCooldown = 0
local pagedServiceRun = 0
local function spend(bytes)
    local now = GetTime()
    tokens = math.min(500, tokens + math.max(0, now - budgetAt) * 1000)
    budgetAt = now
    -- (The arena never spends here: ARENA.gate.)
    if bytes > tokens then return false end
    tokens = tokens - bytes
    return true
end
-- Local-only content coverage for broadcast content (OP, LO, LOC and TV).
-- Every origin re-broadcasts the same converged
-- payload, and each copy used to open a complete fan-out here (channel + group +
-- bridges + 3 rotating friends). Track per content who already has it, from what
-- this client queued/sent or saw on a path. A later identical copy (another
-- origin) then
--   * replaces a rotating slot that would repeat a covered friend by the next
--     friend that has not got the content yet, so every copy reaches new friends
--     (this relay never reaches a friend later than before);
--   * still repeats covered friends/channel/group exactly like before while the
--     queue is quiet (a lost copy is retried by the next origin as before);
--   * while the queue is busy, drops only repeats beyond COVER_COPIES per target,
--     and the whole copy when nothing else is left. Local dispatch and the wire
--     format are untouched.

-- FK : meme palier dans la meme tranche de 30 s chez tous ceux qui l'annoncent.
local DEDUP_KINDS = { OP = true, LO = true, LOC = true, TV = true, FK = true, BC = true }
-- COVER_TTL: how long a sent copy counts. COVER_PENDING: how long a copy still
-- waiting in the queue counts (an evicted/expired one is voided at once).
local COVER_TTL, COVER_PENDING, COVER_RECORDS = 60, 20, 128
-- Copies one target may still receive while busy: an older relay forwards each
-- copy to three more of its own friends, so a friend with many friends needs more
-- than one.
local COVER_COPIES = 2
function dedup.key(p)
    if p.target ~= "*" or not DEDUP_KINDS[p.kind] or type(p.payload) ~= "string" then return nil end
    return p.kind .. "|" .. p.payload
end
-- Live copies of this content already sent (or still waiting) to one target.
function dedup.count(list, now)
    local n = 0
    for i = 1, list and #list or 0 do
        local entry = list[i]
        -- Entries keep a two-field state shared with the task, never the task itself
        -- (a task table is ~1 KB and records live up to COVER_TTL).
        local state = entry.state
        local live
        if not state then live = now - entry.at <= COVER_TTL
        elseif state.sentAt then live = now - state.sentAt <= COVER_TTL
        else live = not state.gone and now - entry.at <= COVER_PENDING end
        if live then n = n + (entry.weight or 1) end
    end
    return n
end
function dedup.add(rec, field, id, entry, now)
    local group = rec[field]
    local list = group[id]
    if not list then list = {}; group[id] = list end
    if #list >= 4 then
        local live = {}
        for i = 1, #list do
            if dedup.count({ list[i] }, now) > 0 then live[#live + 1] = list[i] end
        end
        list = live
        group[id] = list
    end
    list[#list + 1] = entry
end
-- Half of the lane reservation is queued: an identical repeat must not take a
-- slot a fresh packet needs.
function dedup.busy(p)
    local lane = laneFor(p)
    if lane == stateLane then return laneSize(lane) * 2 >= STATE_QUEUE end
    -- (2.8.2: the arena's few queued packets never make the others' copies look busy.)
    local arena = queuedArenaCount()
    return (laneSize(lane) - (lane == bulkLane and arena or 0)) * 2 >= MAX_QUEUE - CATCHUP_QUEUE - STATE_QUEUE - PAGED_QUEUE
        or (queuedCount() - arena) * 4 >= MAX_QUEUE * 3
end
-- Called once a packet is accepted (or skipped as fully covered), never for a
-- refused one: the coverage must describe what is really going to be sent.
function dedup.commit(tasks)
    local cover = tasks and tasks.cover
    if not cover then return end
    local now = GetTime()
    local rec = dedup.records[cover.key]
    if not rec or now - rec.at > COVER_TTL then
        rec = { at = now, friends = {}, carriers = {} }
        remember(dedup.records, dedup.order, cover.key, rec, COVER_RECORDS)
    end
    -- Friends on the path already hold it: as good as COVER_COPIES copies.
    for _, id in ipairs(cover.path or {}) do
        dedup.add(rec, "friends", id, { at = now, weight = COVER_COPIES }, now)
    end
    -- One copy per target, whatever the number of fragments.
    local counted = {}
    for _, task in ipairs(tasks) do
        local field, id = "friends", task.covId
        if id == nil then field, id = "carriers", task.covCarrier end
        if id ~= nil and not counted[field .. tostring(id)] then
            counted[field .. tostring(id)] = true
            local state = task.covState
            if not state then state = {}; task.covState = state end
            dedup.add(rec, field, id, { at = now, state = state }, now)
        end
    end
end
function dedup.abandon(tasks, from)
    for i = from or 1, #tasks do
        local task = tasks[i]
        task.data = nil
        if task.covState then task.covState.gone = true end
    end
end
local function tasksFor(p, wire)
    local tasks, fragments = {}, {}
    local ckey, pathFriends, trimmed, coverId, coverCarrier, groupSuppressed, unheard
    -- Same test as the lanes (v5, v6 and v7 pages): a page is never broadcast.
    local paged = isPagedCatchup(p)
    -- A piece and its "BF:<id>:<part>:<count>:" header stay within an addon message even
    -- for a relayed packet with a long id (up to 64 characters are accepted on receive).
    local chunk = math.min(FRAGMENT_CHUNK, 252 - (#tostring(p.id) + 12))
    local count = math.ceil(#wire / chunk)
    for i = 1, count do
        fragments[i] = p.id .. ":" .. i .. ":" .. count .. ":"
            .. wire:sub((i - 1) * chunk + 1, i * chunk)
    end
    local route = p.target ~= "*" and net.peers[p.target:lower()] or nil
    local routeFailure = not route and "missing" or nil
    if route and GetTime() - route.at > 300 then route, routeFailure = nil, "stale" end
    if route then
        for _, name in ipairs(p.path) do
            if same(name, route.via) then route, routeFailure = nil, "loop"; break end
        end
    end
    -- Bulk v5 catch-up is always addressed over an established route. Never
    -- flood the realm/group or fan out to friends to discover a missing path.
    if paged and (p.target == "*" or not route) then
        return tasks, p.target == "*" and "untargeted" or routeFailure
    end
    local function add(transport, data, kind, target, recipient)
        local task = { transport = transport, data = data, kind = kind, target = target,
            bytes = #data + 64, packetKind = p.kind, recipient = recipient,
            covId = coverId, covCarrier = coverCarrier }
        tasks[#tasks + 1] = task
        return task
    end
    local function bnet(id)
        local _, recipient
        if p.kind == "NH" and sync.GetBetaBNetTargetInfo then _, recipient = sync:GetBetaBNetTargetInfo(id) end
        if #wire <= 430 then add("BNET", wire, "BR", id, recipient)
        else for _, fragment in ipairs(fragments) do add("BNET", fragment, "BF", id, recipient) end end
    end
    if p.groupOnly then
        if IsInGroup() then
            for _, fragment in ipairs(fragments) do add("GROUP", fragment, "BF") end
        end
        return tasks, #tasks == 0 and "no_transport" or nil
    end
    if route and route.bnet then
        bnet(route.bnet)
    elseif route and net.ENEMY_MATE_KINDS[p.kind] and net:IsEnemyMate(p.target) then
        for _, fragment in ipairs(fragments) do add("GROUP", fragment, "BF") end
    elseif route then
        -- Any other route (channel, whisper, group) is a same-faction neighbour: one whisper.
        for _, fragment in ipairs(fragments) do add("WHISPER", fragment, "BF", route.via, route.via) end
    elseif p.target ~= "*" then
        -- 2.0.2: an addressed packet only ever follows a route. Without one (missing,
        -- older than five minutes, or leading back to a client already on the path), or
        -- with a group route, it used to take the broadcast fan-out below: group,
        -- faction channel and every Battle.net bridge. Each row of a map answer to a
        -- group mate (truce ends, victory journal, siege states) was then passed on by
        -- every client that heard it, and put on the other faction's channel by its
        -- bridges with the priority of a capture end (seen in game on 2026-10-13: half
        -- of a lone bridge's channel messages were truce ends addressed to somebody
        -- else). Every producer already asks for a known peer (Sync:SendWhisper,
        -- map requests, named peers): nothing relied on that discovery.
        return tasks, routeFailure or "missing"
    else
        -- The realm channel only carries what Blizzard's ~1 msg/s allows to be useful.
        local channelCopy = not p.skipChannel
            and (not sync.ChannelCarries or sync:ChannelCarries(p.kind, p.payload, #p.path == 1))
        local relayedPresence = p.kind == "NH" and #p.path > 1
        if channelCopy and relayedPresence then
            -- An origin we hear ourselves on the channel is heard by every channel mate too.
            local heard = channelHeard[p.path[1]:lower()]
            channelCopy = not (heard ~= nil and GetTime() - heard <= 300)
        end
        -- A presence packet (SH) whose content the channel already carries (we sent it
        -- directly and Blizzard accepted it, or a peer's identical message was heard there)
        -- would be one more message on the same ~1 msg/s quota. Decided once per packet when
        -- its first channel fragment is due (see emit). Alerts and terminal events keep every
        -- copy: the relay copy is what channel hearers forward to their own friends and
        -- groups, hence to the other faction. (Separate from the content dedup below, which
        -- only handles DEDUP_KINDS.)
        local chanCover = channelCopy and not isTerminal(p)
            and { kind = p.kind, payload = p.payload, origin = p.path[1] } or nil
        -- A terminal event relayed for someone else (an enemy capture that just came
        -- over Battle.net, typically) takes a priority channel token like the
        -- origin's own copy: it no longer waits behind this client's routine traffic.
        local chanCritical = channelCopy and isTerminal(p) and #p.path > 1
        local now, rec, trim, groupAgain, channelAgain = GetTime()
        ckey = dedup.key(p)
        if ckey then
            rec = dedup.records[ckey]
            pathFriends, trimmed = {}, 0
            -- Only copies relayed for others are trimmed, never our own broadcast.
            -- FK : copies identiques coupees meme hors charge (une rafale de joueurs
            -- franchit le meme palier en meme temps).
            trim = #p.path > 1 and (p.kind == "FK" or dedup.busy(p))
            groupAgain = rec ~= nil and dedup.count(rec.carriers.group, now) >= COVER_COPIES
            channelAgain = rec ~= nil and dedup.count(rec.carriers.channel, now) >= COVER_COPIES
        end
        -- Meme reserve Blizzard que le canal : pas de copie de fond au groupe pour une
        -- diffusion. (Un paquet adresse ne passe plus ici : il suit sa route.)
        -- (2.5.0: never to the partner of a layer change, a two-player group of a few seconds.)
        local groupCopy = not p.skipGroup
            and not (Overlord.LayerJumper and Overlord.LayerJumper.IsHopGroup and Overlord.LayerJumper:IsHopGroup())
            and (not sync.GroupCarries or sync:GroupCarries(p.kind, p.payload, #p.path == 1))
        groupSuppressed = not p.skipGroup and not groupCopy
        -- Group all GROUP fragments together before CHANNEL fragments so a multi-fragment packet
        -- finishes one transport cleanly instead of interleaving and stalling both on the shared token.
        if groupCopy then
            for _, fragment in ipairs(fragments) do
                if trim and groupAgain then trimmed = trimmed + 1
                elseif not (trim and not IsInGroup()) then coverCarrier = "group"; add("GROUP", fragment, "BF") end
            end
        end
        if channelCopy then
            for _, fragment in ipairs(fragments) do
                if trim and channelAgain then trimmed = trimmed + 1
                elseif not (trim and sync.GetChannelId and not sync:GetChannelId()) then
                    coverCarrier = "channel"
                    local task = add("CHANNEL", fragment, "BF")
                    task.chanCover, task.critical = chanCover, chanCritical
                end
            end
        end
        coverCarrier = nil
        -- Opposite-faction friends are the only Horde/Alliance bridges: each packet
        -- reaches the live ones (heard from within BNET_ALIVE_SEC, bounded). The
        -- other opposite-faction friends (no addon, in an instance, not heard yet)
        -- join the rotating slots, so a bridge that comes online is still found.
        -- Same-faction friends already hear it on the channel and share the same
        -- rotating slots. Friends already on the path have the packet and are skipped.
        -- Our own presence (one small NH every 120 s) also goes to PRESENCE_PROBES
        -- opposite-faction friends not heard yet, in rotation: two friends running
        -- Overlord find each other within a few beats (five with 40 silent friends),
        -- then exchange everything as live bridges.
        local friends = sync.GetBetaBNetTargets and sync:GetBetaBNetTargets() or {}
        local myFaction = addon.PlayerFaction
        local ownPresence = p.kind == "NH" and #p.path == 1
        -- A call to arms (FC) is only ever shown to its own faction: the other
        -- faction's bridges dropped it after spending budget and a channel slot.
        -- 2.0.1: map news (a small partial map, see Sync:QueueMapNews) tells our faction
        -- what the other one already knows: no copy goes back there.
        -- LW names an ally who can be joined, CH says where a lone player stands: nothing for the other faction.
        local ownFactionOnly = p.kind == "FC" or p.kind == "LW" or p.kind == "CH" or net.IsMapNews(p)
        -- A capture (C, or ZS in progress / captured) is only ever accepted from its
        -- author: relayed for someone else, the side that made it already has it, and
        -- a copy sent back there over Battle.net only burnt the bridge's budget.
        local backToCapturer = false
        if #p.path > 1 and (p.kind == "C" or p.kind == "ZS") and type(p.payload) == "string"
            and (myFaction == "Alliance" or myFaction == "Horde") then
            local side
            if p.kind == "C" then
                side = p.payload:match("^[^:]*:[^:]*:([^:]*):")
            else
                local status, code = p.payload:match("^[^:]*:([^:]*):[^:]*:[^:]*:([AH]):")
                if status == "in_progress" or status == "captured" then
                    side = code == "A" and "Alliance" or "Horde"
                end
            end
            backToCapturer = (side == "Alliance" or side == "Horde") and side ~= myFaction
        end
        local crossing = ownFactionOnly or crossElected(p)
        local bridges, others, probes = {}, {}, {}
        local pathKeys = {}
        for _, node in ipairs(p.path) do pathKeys[node:lower()] = true end
        for _, id in ipairs(friends) do
            local faction, character
            if sync.GetBetaBNetTargetInfo then faction, character = sync:GetBetaBNetTargetInfo(id) end
            -- Friend names and path nodes are canonical Forever names.
            local onPath = (type(character) == "string" and pathKeys[character:lower()] == true)
                or (p.crossFrom ~= nil and id == p.crossFrom)
            if onPath then
                if pathFriends then pathFriends[#pathFriends + 1] = id end
            else
                local enemy = (faction == "Alliance" or faction == "Horde")
                    and (myFaction == "Alliance" or myFaction == "Horde") and faction ~= myFaction
                local alive = enemy and bnetAlive(id)
                if enemy and ownFactionOnly then
                    net.stats.ownFactionOnlySkipped = (net.stats.ownFactionOnlySkipped or 0) + 1
                elseif enemy and backToCapturer then
                    net.stats.captureBackSkipped = (net.stats.captureBackSkipped or 0) + 1
                elseif enemy and not crossing then
                    net.stats.crossElectionSkipped = (net.stats.crossElectionSkipped or 0) + 1
                elseif alive and #bridges < MAX_BRIDGE_FRIENDS then
                    bridges[#bridges + 1] = id
                elseif enemy and not alive and ownPresence then
                    probes[#probes + 1] = id
                else
                    -- A same-faction friend we hear on our channel heard this channel
                    -- copy too; only friends on another realm (never on our channel)
                    -- still need the Battle.net copy.
                    local heardAt = p.heardOn == "CHANNEL" and type(character) == "string"
                        and channelHeard[character:lower()] or nil
                    -- 2.1.1: likewise a friend we hear in the guild this copy came from.
                    if p.heardOn == "GUILD" and addon.GuildLane then heardAt = addon.GuildLane:HeardAt(character) end
                    if p.crossOnly then
                        -- (2.5.0, CrossHands: our side has it already.)
                    elseif heardAt ~= nil and GetTime() - heardAt <= 300 then
                        net.stats.friendCopiesOnChannelSkipped = (net.stats.friendCopiesOnChannelSkipped or 0) + 1
                    elseif #p.path > 1 and not bnetAlive(id) then
                        -- A copy relayed for someone else rotates among friends heard
                        -- under Overlord only: every hearer forwards it, and three
                        -- copies each to friends without the addon (or on another
                        -- ruleset, or in an instance) filled queues at launch scale.
                        -- Our own packets keep the full rotation and the presence
                        -- probes, which find new bridges.
                        unheard = true
                        net.stats.friendCopiesUnheardSkipped = (net.stats.friendCopiesUnheardSkipped or 0) + 1
                    else
                        others[#others + 1] = id
                    end
                end
            end
        end
        -- Same selection as ever: every bridge, then `slots` rotating friends
        -- (the cursor advances identically). Coverage only adds substitutes and,
        -- while busy, removes repeats.
        local entries, picked = {}, {}
        -- (2.12.1: whispers of the member list only, SyncDirectory WaitForToken: its friends had it.)
        if p.chainOnly then bridges, others, probes = {}, {}, {} end
        for _, id in ipairs(bridges) do entries[#entries + 1] = { id = id } end
        if #probes > 0 then
            local start = net.probeCursor or 0
            for i = 1, math.min(PRESENCE_PROBES, #probes) do
                entries[#entries + 1] = { id = probes[(start + i - 1) % #probes + 1] }
            end
            net.probeCursor = (start + math.min(PRESENCE_PROBES, #probes)) % #probes
        end
        local total, slots = #others, math.max(1, 3 - #bridges)
        if relayedPresence then slots = NH_RELAY_SLOTS end
        -- (2.8.2: the arena turns its own wheel: the others' copies reach the friends they would have.)
        local wheel = isArena(p) and ARENA or net
        local cursor = wheel.friendCursor or 0
        for i = 1, math.min(slots, total) do
            local id = others[(cursor + i - 1) % total + 1]
            picked[id] = true
            entries[#entries + 1] = { id = id }
        end
        if total > 0 then wheel.friendCursor = (cursor + math.min(slots, total)) % total end
        if rec then
            local spare = 0
            for _, entry in ipairs(entries) do
                local copies = dedup.count(rec.friends[entry.id], now)
                entry.again = copies >= COVER_COPIES
                entry.covered = copies >= 1 and picked[entry.id] == true
                if entry.covered then spare = spare + 1 end
            end
            -- A rotating slot that would repeat a covered friend goes to the next
            -- friend, in rotation order, that has not got this content yet.
            local first = cursor + math.min(slots, total)
            local step, swapped = 0, 0
            while swapped < spare and step < total do
                local id = others[(first + step) % total + 1]
                if not picked[id] and dedup.count(rec.friends[id], now) == 0 then
                    picked[id] = true
                    entries[#entries + 1] = { id = id }
                    swapped = swapped + 1
                end
                step = step + 1
            end
            -- Busy: the covered friend that was replaced is not repeated.
            for _, entry in ipairs(entries) do
                if swapped > 0 and entry.covered and trim then
                    entry.again, swapped = true, swapped - 1
                end
            end
        end
        for _, entry in ipairs(entries) do
            if trim and entry.again then trimmed = trimmed + 1
            else coverId = entry.id; bnet(entry.id) end
        end
        coverId = nil
        -- 2.2.0: the channel does not work here: a live fact goes from hand to hand along its
        -- member list, by whisper (SyncDirectory.lua, ChainTargets). Deferred commit avoids
        -- leaking chain tokens or poisoning chain.cover if net:Queue later rejects the packet.
        local directory = addon.ChannelDirectory
        if directory and directory.ChainTargets and not p.crossOnly then
            local okChain, chainTargets, chainPlan = pcall(directory.ChainTargets, directory, p, count, true)
            if not okChain then
                directory.lastError = tostring(chainTargets)
            elseif chainTargets then
                tasks.chainPlan = chainPlan
                for _, name in ipairs(chainTargets) do
                    for _, fragment in ipairs(fragments) do add("WHISPER", fragment, "BF", name, name).chain = true end
                end
            end
        end
        -- 2.1.1: the channel does not work here: the guild, rarely (SyncGuild.lua). Last, so
        -- that nothing else of this packet waits for it.
        local guildLane = addon.GuildLane
        if guildLane and not p.crossOnly and guildLane:Carries(p, count) then
            local task = add("GUILD", "", "BF")
            task.guildPacket, task.guildFragments = p, fragments
            -- A release may be the last thing out before a loading screen, and the other copies
            -- can spend the byte budget this one does not use (Queue stops there, for the pump).
            if p.kind == "ZR" then table.insert(tasks, 1, table.remove(tasks)) end
        end
    end
    if ckey then tasks.cover = { key = ckey, path = pathFriends } end
    if trimmed and trimmed > 0 then
        -- Everything this copy would send is already covered and the queue is busy.
        if #tasks == 0 then return tasks, "redundant" end
        net.stats.contentDedupTrimmed = (net.stats.contentDedupTrimmed or 0) + trimmed
    end
    -- Only a background group copy was left out on purpose: not a loss.
    if #tasks == 0 and groupSuppressed then return tasks, "suppressed" end
    -- Only friends never heard under Overlord were left: not a loss either.
    if #tasks == 0 and unheard then return tasks, "unheard" end
    return tasks, #tasks == 0 and (routeFailure or "no_transport") or nil
end
-- What an arena copy needs before it leaves (see ARENA): the relay's shared byte bucket full, its
-- own bytes, and for a whisper a full member-list bucket. false: it waits; "drop": lost, nothing sent
-- (a member-list whisper paid before a refusal).
function ARENA.gate(task)
    local at = GetTime()
    tokens = math.min(500, tokens + math.max(0, at - budgetAt) * 1000)
    budgetAt = at
    if tokens < 500 then return false end
    ARENA.bytes = math.min(ARENA.byteCap, ARENA.bytes + math.max(0, at - (ARENA.byteAt or at)) * ARENA.byteRate)
    ARENA.byteAt = at
    if ARENA.bytes < task.bytes then return false end
    local dir = addon.ChannelDirectory
    if task.transport == "WHISPER" and dir and dir.ArenaMayWhisper then
        if task.chain then
            if task.arenaEpoch ~= ARENA.epoch() then return "drop" end
            if task.packetKind == "LW" then
                -- (Paid at the commit, above the others' reserve.)
                if GetTime() < (dir.chain.arenaHold or 0) then return false end
            elseif not dir:ArenaMayWhisper() then return false end
        elseif not dir:TakeArenaSpare(1) then
            return false
        end
    end
    ARENA.bytes = ARENA.bytes - task.bytes
    return true
end
local function emit(task)
    task.spent = nil
    if task.skip then return true end
    -- 2.1.1: the guild lane decides when and whether, on its own budget: nothing waits here.
    if task.transport == "GUILD" then
        local guildLane = addon.GuildLane
        if guildLane then guildLane:Offer(task.guildPacket, task.guildFragments) end
        task.guildPacket, task.guildFragments = nil, nil
        return true
    end
    -- Missing optional local paths are not send failures; a throttled channel
    -- that is present must, however, retry the same fragment.
    if task.transport == "GROUP" and (not IsInGroup()
        or (Overlord.LayerJumper and Overlord.LayerJumper.IsHopGroup and Overlord.LayerJumper:IsHopGroup())) then
        return true
    end
    if task.transport == "CHANNEL" and not sync:GetChannelId() then return true end
    local cover = task.transport == "CHANNEL" and task.chanCover or nil
    if cover then
        if cover.skip == nil then
            cover.skip = sync.ChannelAlreadyCovers ~= nil
                and sync:ChannelAlreadyCovers(cover.kind, cover.payload, cover.origin) == true
            if cover.skip then
                net.stats.channelCoveredSkipped = (net.stats.channelCoveredSkipped or 0) + 1
            end
        end
        if cover.skip then return true end
    end
    local arena = ARENA.kinds[task.packetKind] == true
    if arena then
        local gate = ARENA.gate(task)
        if gate == "drop" then
            local p = task.arenaPacket
            if p and not p.arenaDropCounted then
                p.arenaDropCounted = true
                ARENA.lost(p, "arenaDropped")
            end
            return true
        end
        if not gate then return false end
        task.arenaBytes = true
    elseif not spend(task.bytes) then
        return false
    end
    task.spent = task.bytes
    task.sending = true
    -- (Sync SendAddonChecked: a refusal of this send is the arena's alone.)
    sync._arenaSending = arena or nil
    local sent, reason
    if task.transport == "BNET" then sent = sync:SendToBNet(task.target, task.kind, task.data)
    elseif task.transport == "WHISPER" then sent = sync:SendWhisper(task.kind, task.data, task.target)
    elseif task.transport == "GROUP" then sent, reason = sync:SendToGroup(task.kind, task.data)
    else
        -- /ov network: a relay copy is a BF fragment; count it under its real kind.
        sync._channelSendKind = tostring(task.packetKind or "?") .. "*"
        -- Priority token for relayed terminals, at most one every 1.25 s: a burst
        -- (truce end, victory) would otherwise outrun Blizzard's ~1 msg/s and be refused.
        local critical = false
        if task.critical == true and GetTime() - (net._lastRelayCriticalAt or -10) >= 1.25 then
            critical = true
            net._lastRelayCriticalAt = GetTime()
        end
        sent, reason = sync:SendToChannel(task.kind, task.data, critical)
        sync._channelSendKind = nil
    end
    sync._arenaSending = nil
    task.sending = nil
    if sent ~= true then
        -- A BNet recipient can log out after route selection. There is no
        -- throttling retry here; let catchup rediscover a path instead of
        -- blocking every other peer behind a dead friend for the full TTL.
        if task.transport == "BNET" then
            if task.covState then task.covState.gone = true end
            if ARENA.kinds[task.packetKind] then
                net.stats.arenaDropped = (net.stats.arenaDropped or 0) + 1
                return true
            end
            net.stats.dropped = net.stats.dropped + 1
            net.stats.bnetAbandoned = (net.stats.bnetAbandoned or 0) + 1
            return true
        end
        -- Our own channel message budget is empty: retry this copy later without
        -- holding the Battle.net/whisper copies. A Blizzard refusal is retried too.
        task.deferred = reason == "budget"
        task.refused = not task.deferred
        -- Nothing left the client: give the shared relay bytes back to the others.
        if task.deferred then
            if task.arenaBytes then ARENA.bytes = math.min(ARENA.byteCap, ARENA.bytes + task.bytes)
            else tokens = math.min(500, tokens + task.bytes) end
            task.spent = nil
        end
        return false
    end
    -- A sent task is never sent again: release its text; content dedup only needs
    -- the send time, kept in the small shared state.
    task.data = nil
    task.sentReal = true
    if task.covState then task.covState.sentAt = GetTime() end
    net.stats.sent = net.stats.sent + 1
    net.stats.bytes = (net.stats.bytes or 0) + task.bytes
    if task.arenaBytes then net.stats.arenaBytes = (net.stats.arenaBytes or 0) + task.bytes end
    countKind(task.packetKind, "bytes", task.bytes)
    return true
end
-- A relayed copy whose fan-out is entirely covered is not a failure: it is
-- handled (like a forwarded one) and the coverage of its path is kept.
local function noTask(p, tasks, reason)
    -- (2.12.1: a capture waiting for whispers, tried again: it waits on or was told meanwhile. No loss.)
    if p.chainOnly and (reason == "missing" or reason == "no_transport") then return false end
    if reason == "suppressed" then
        net.stats.groupCopySuppressed = (net.stats.groupCopySuppressed or 0) + 1
        return true
    end
    if reason == "unheard" then return true end
    -- 2.0.2: a copy of somebody else's broadcast that has nobody to go to here (heard on
    -- the channel, no group, no live Battle.net friend: an ordinary morning) is not a drop.
    -- It made /ov relay read hundreds "dropped" in red with nothing lost. Only the count
    -- changes: it still returns false, so a later copy may be passed on once a group or a
    -- friend is there (forward retry), and the rest of a ZA batch keeps its early refusal.
    if p.target == "*" and p.path and #p.path > 1 and (reason == "missing" or reason == "no_transport") then
        net.stats.broadcastNowhere = (net.stats.broadcastNowhere or 0) + 1
        markZaBatchLost(p)
        return false
    end
    -- 2.0.2: addressed to somebody else and no route to its target from here. Not ours
    -- to deliver and not a loss: clients before 2.0.2 still fan such rows out to every
    -- Battle.net friend (see tasksFor). Counted apart.
    if p.target ~= "*" and p.path and #p.path > 1
        and (reason == "missing" or reason == "stale" or reason == "loop") then
        net.stats.addressedNotPassed = (net.stats.addressedNotPassed or 0) + 1
        net.stats.addressedNoRoute = (net.stats.addressedNoRoute or 0) + 1
        return false
    end
    if reason ~= "redundant" then return rejectNoTask(p, reason) end
    dedup.commit(tasks)
    net.stats.contentDedupSkipped = (net.stats.contentDedupSkipped or 0) + 1
    return true
end
-- 3.0.0: a capture given up at once. Its release goes first in the queue and overtook its start, still
-- waiting there: the start then travelled after it, showed the point as being taken to whoever had
-- missed the release, and the next start of that point, within the minute, was taken everywhere for
-- this one told again (SIEGE cover): half the players did not see the real capture at all.
-- A start whose release is known is not sent any more, and not passed on either.
net.RELEASED_START_SEC = 150
net.releasedStarts, net.releasedStartCount = {}, 0
-- (author, point and wave of a start or of a release told to everybody; nil for anything else)
function net.StartKey(p)
    if p.target ~= "*" or type(p.payload) ~= "string" or type(p.path) ~= "table" or type(p.path[1]) ~= "string" then return nil end
    local zone, wave
    if p.kind == "ZR" then
        zone, wave = p.payload:match("^([^:]+):([^:]+)")
    elseif p.kind == "ZS" then
        zone, wave = p.payload:match("^([^:]+):in_progress:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([^:]+)")
    end
    return zone and wave and (p.path[1]:lower() .. "|" .. zone .. "|" .. wave) or nil
end
function net:NoteRelease(p)
    local key = p.kind == "ZR" and net.StartKey(p) or nil
    if not key or self.releasedStarts[key] then return end
    if self.releasedStartCount >= 200 then self.releasedStarts, self.releasedStartCount = {}, 0 end
    self.releasedStarts[key], self.releasedStartCount = GetTime(), self.releasedStartCount + 1
    for _, lane in ipairs({ urgentLane, bulkLane }) do
        for i = #lane.items, lane.head, -1 do
            local item = lane.items[i]
            if item and item.p.kind == "ZS" and net.StartKey(item.p) == key then
                if item.index == 1 and not item.tasks[1].sending then
                    dedup.abandon(item.tasks)
                    table.remove(lane.items, i)
                else
                    -- (Partly sent: the copy on its way is the last one.)
                    dedup.abandon(item.tasks, item.index + 1)
                    for j = #item.tasks, item.index + 1, -1 do item.tasks[j] = nil end
                end
                self.stats.releasedStartsDropped = (self.stats.releasedStartsDropped or 0) + 1
            end
        end
    end
end
function net:IsReleasedStart(p)
    if p.kind ~= "ZS" or self.releasedStartCount == 0 then return false end
    local at = self.releasedStarts[net.StartKey(p) or ""]
    return at ~= nil and GetTime() - at < net.RELEASED_START_SEC
end
function net:Queue(p, immediate)
    if not p or not allowed[p.kind] then return false end
    if p.kind == "ZR" then
        self:NoteRelease(p)
    elseif self:IsReleasedStart(p) then
        self.stats.releasedStartsDropped = (self.stats.releasedStartsDropped or 0) + 1
        return true
    end
    if not p.chainOnly and isZaBatchLost(p) then
        self.stats.zaBatchSkipped = (self.stats.zaBatchSkipped or 0) + 1
        return rejectAdmission(p)
    end
    if isArena(p) then
        local side = ARENA.side[p.kind]
        -- (The pages of the side boards waiting here never close the door to a capture.)
        if queuedCount() - (side and 0 or ARENA.sideCount()) >= ARENA.admitBelow or (side and ARENA.sideCount(p.kind ~= "LW") >= ARENA.sideMax)
            or (queuedArenaCount() >= ARENA.queueMax and (p.kind == "LW" or not dropWaitingArena(true, side))) then
            return rejectAdmission(p)
        end
    end
    local urgent = isUrgent(p)
    local catchup = isCatchup(p)
    local mapCatchup = catchup and isMapCatchup(p)
    local mapControl = catchup and isTargetedMapControl(p)
    local localMap = mapCatchup and #p.path == 1
    local requestPrevious = waitingMapControl(p)
    if mapControl and not requestPrevious and queuedMapControlCount() >= 2 then
        return rejectAdmission(p)
    end
    -- The local SR ticker uses two extra slots and retries on backpressure.
    -- An upstream relay cannot retry a refused page, so hold one complete
    -- 32-page addressed ZA batch here instead of accepting pages to evict them.
    if p.kind == "ZA" and mapCatchup and laneSize(catchupLane) >= CATCHUP_QUEUE
        and queuedZaCount() >= (localMap and MAP_CATCHUP_EXTRA
            or MAP_RELAY_BATCH) then return rejectAdmission(p) end
    -- Keep the freshest unsent presence in its original place in the queue.
    -- Once any copy has started, finish it instead of disrupting its fragments.
    -- (A presence addressed to one player, a greeting of SyncDirectory.lua, neither replaces our
    -- broadcast one nor is replaced by it. Only our own presences come here: another player's is
    -- never forwarded, see forwardPresence in Receive.)
    local presenceKey = p.kind == "NH" and p.target == "*" and p.path[1]:lower()
    local previous = presenceKey and pendingPresence[presenceKey]
    -- A held group-only copy must never replace the full forward of the same packet.
    local statePrevious = not p.groupOnly and not p.crossOnly and not p.chainOnly and waitingStateItem(p) or nil
    if statePrevious and p.at < statePrevious.p.at then return true end
    local replace = previous and previous.index == 1
        and not previous.tasks[1].sending and p.at >= previous.p.at
    if statePrevious then previous, replace = statePrevious, true end
    if requestPrevious then
        previous, replace = requestPrevious, p.at >= requestPrevious.p.at
        if not replace then return true end
    end
    local outpostPrevious = not previous and not p.groupOnly and waitingOutpostItem(p) or nil
    if outpostPrevious then
        previous, replace = outpostPrevious, p.at >= outpostPrevious.p.at
        if not replace then return true end
    end
    local killPrevious = not previous and not p.groupOnly and waitingKillItem(p) or nil
    if killPrevious then
        previous, replace = killPrevious, p.at >= killPrevious.p.at
        if not replace then return true end
        -- 2.2.0: its whispers along the chain had not left: the newer total takes them over.
        for _, task in ipairs(killPrevious.tasks or {}) do
            if task.chain then p.chainRetake = true; break end
        end
    end
    local lane = laneFor(p)
    local wire, item
    local roomy = replace or hasLaneRoom(lane, p)
    if not roomy and dropExpiredWaiting() then roomy = hasLaneRoom(lane, p) end
    if not roomy then
        -- Priority lanes may always take back a slot an unsent presence borrowed.
        -- Ordinary packets (guild/class requests, alerts, broadcast SR) only when
        -- presence exceeds PRESENCE_RECLAIM_FLOOR, so routes keep a lane.
        -- Relayed shard presence (SH) is routine: it never displaces anything.
        local routineShard = p.kind == "SH" and #p.path > 1
        local reclaimPresence = p.kind ~= "NH" and not routineShard and hasLaneRoom(lane, p, true)
            and (catchup or urgent or lane == stateLane
                or reclaimablePresenceCount() > PRESENCE_RECLAIM_FLOOR)
        -- Live packets that may displace something are encoded first too: a
        -- redundant or oversized copy must not evict a queued item for nothing.
        local liveReclaim = not catchup and p.kind ~= "NH" and not routineShard
            and (urgent or (lane == bulkLane and borrowedCatchupIndex() ~= nil))
        -- A malformed or unroutable map page must not evict a live progress
        -- packet just because it claimed a known target.
        -- (Also before taking an arena slot: a copy that cannot be queued takes nothing.)
        if mapCatchup or lane == stateLane or reclaimPresence or liveReclaim
            or (not isArena(p) and waitingArenaIndex() ~= nil) then
            wire = encode(p)
            if #wire > MAX_PACKET then return false end
            local tasks, reason = tasksFor(p, wire)
            item = { p = p, tasks = tasks, index = 1,
                protected = mapCatchup or lane == stateLane or isPagedCatchup(p)
                    or (catchup and laneSize(catchupLane) < CATCHUP_QUEUE) }
            if #item.tasks == 0 then return noTask(p, tasks, reason) end
        end
        -- Full: an urgent packet displaces the oldest waiting bulk packet instead
        -- of being refused. Bulk packets are refused as before. Any packet takes a waiting
        -- arena packet's slot first (see isArena; counted as the arena's).
        -- (Not for a lane whose own cap is full: a freed bulk slot does not lift it, and paged
        -- ranking pages keep their backpressure.)
        local laneCapped = (lane == stateLane and laneSize(stateLane) >= STATE_QUEUE)
            or (isPagedCatchup(p) and queuedPagedCount() >= PAGED_QUEUE)
        local tookArena = not isArena(p) and not laneCapped and dropWaitingArena()
        if not tookArena and not ((reclaimPresence and dropWaitingPresence())
            or (lane == stateLane and laneSize(stateLane) < STATE_QUEUE
                and dropWaitingForState())
            or (mapControl and (dropBorrowedLegacyForMapControl()
                or dropWaitingForTerminal()))
            or (p.kind == "ZA" and mapCatchup
                and queuedZaCount() < (localMap and MAP_CATCHUP_EXTRA
                or MAP_RELAY_BATCH)
                and (dropBorrowedCatchup(true) or dropWaitingForTerminal()))
            or (urgent and p.kind ~= "NH" and not routineShard
                and not catchup and (dropWaitingForUrgent()
                or ((isTerminal(p) or isOwnSiegeStart(p)) and dropWaitingForTerminal())))
            or (lane == bulkLane and not catchup and dropBorrowedCatchup())) then
            return rejectAdmission(p)
        end
        -- (A slot taken from the arena is counted as the arena's: nothing of the others displaced.)
        if not tookArena then
            self.stats.dropped = self.stats.dropped + 1
            self.stats.displaced = (self.stats.displaced or 0) + 1
        end
    end
    -- The ordinary path still rejects overload before encoding fragments.
    if not item then
        wire = encode(p)
        if #wire > MAX_PACKET then return false end
        local tasks, reason = tasksFor(p, wire)
        item = { p = p, tasks = tasks, index = 1,
            protected = lane == stateLane or isPagedCatchup(p) or mapControl
                or (catchup and (laneSize(catchupLane) < CATCHUP_QUEUE
                or (p.kind == "ZA" and mapCatchup and queuedZaCount() < (localMap and MAP_CATCHUP_EXTRA
                    or MAP_RELAY_BATCH)))) }
        if #item.tasks == 0 then return noTask(p, tasks, reason) end
    end
    if replace then
        dedup.abandon(previous.tasks)
        dedup.commit(item.tasks)
        if item.tasks.chainPlan and addon.ChannelDirectory and addon.ChannelDirectory.CommitChain then
            addon.ChannelDirectory:CommitChain(item.tasks.chainPlan)
            if isArena(p) then ARENA.noteCommit(p, item.tasks.chainPlan, item.tasks) end
            item.tasks.chainPlan = nil
        end
        previous.p, previous.tasks = p, item.tasks
        if requestPrevious then
            if mapControl then previous.protected = true end
            self.stats.mapRequestsCoalesced = (self.stats.mapRequestsCoalesced or 0) + 1
            return true
        end
        if outpostPrevious then
            self.stats.outpostCoalesced = (self.stats.outpostCoalesced or 0) + 1
            return true
        end
        if killPrevious then
            self.stats.killCoalesced = (self.stats.killCoalesced or 0) + 1
            return true
        end
        if presenceKey then
            self.stats.presenceCoalesced = (self.stats.presenceCoalesced or 0) + 1
        else
            self.stats.stateCoalesced = (self.stats.stateCoalesced or 0) + 1
        end
        return true
    end
    if presenceKey then pendingPresence[presenceKey] = item end
    item.queuedAt = GetTime()
    dedup.commit(item.tasks)
    if item.tasks.chainPlan and addon.ChannelDirectory and addon.ChannelDirectory.CommitChain then
        addon.ChannelDirectory:CommitChain(item.tasks.chainPlan)
        if isArena(p) then ARENA.noteCommit(p, item.tasks.chainPlan, item.tasks) end
        item.tasks.chainPlan = nil
    end
    countKind(p.kind, "queued")
    if isArena(p) then p.arenaQueued = true end
    -- A lease release may use the currently available budget synchronously before
    -- entering an instance, but never bypasses that budget.
    if immediate and p.kind == "ZR" then
        local waiting
        while item.tasks[item.index] do
            local task = item.tasks[item.index]
            if emit(task) then
                item.index = item.index + 1
            elseif task.deferred then
                -- The direct ZR just spent the channel token: the Battle.net copies,
                -- the release's only way to the other faction, leave now; this copy
                -- waits at the end of the item (as in pump). Stopping here left them
                -- to a pump the loading screen may suspend before its first tick.
                task.deferred = nil
                task.defers = (task.defers or 0) + 1
                waiting = waiting or {}
                waiting[#waiting + 1] = task
                item.index = item.index + 1
            elseif task.refused then
                -- A refused group copy (Blizzard's shared quota right after the direct
                -- ZR) must not hold the Battle.net copies either: as in pump, it is
                -- retried from the end of the item (the pump keeps its retry count).
                task.refused = nil
                self.stats.refused = (self.stats.refused or 0) + 1
                waiting = waiting or {}
                waiting[#waiting + 1] = task
                item.index = item.index + 1
            else
                break -- shared relay byte budget: the pump retries
            end
        end
        for i = 1, waiting and #waiting or 0 do item.tasks[#item.tasks + 1] = waiting[i] end
        if not item.tasks[item.index] then return true end
        table.insert(lane.items, lane.head, item)
    else lane.items[#lane.items + 1] = item end
    schedule()
    return true
end
-- 2.0.2: a row the queue refused `count` times was offered again by its sender (the
-- ticker of a map answer, the ranking pages) and is now ACCEPTED: those refusals were
-- flow control, reported apart from losses. The sender counts them itself (the growth of
-- stats.localRowsRefused around each of its sends) and only says so on acceptance: the
-- refusals of a row that never leaves (an answer given up at its deadline), like those
-- of a single-shot row, stay losses.
function net:NoteOfferedAgain(count)
    count = math.floor(tonumber(count) or 0)
    if count <= 0 then return end
    local room = (self.stats.localRowsRefused or 0) - (self.stats.localRetried or 0)
    self.stats.localRetried = (self.stats.localRetried or 0) + math.max(0, math.min(count, room))
end
function net:CanSendLeaderboardPage()
    local ready = queuedPagedCount() < PAGED_QUEUE
    if not ready then
        self.stats.pagedBackpressureChecks = (self.stats.pagedBackpressureChecks or 0) + 1
    end
    return ready
end
-- 2.5.0: the bytes of payload our next packet to `target` holds in `pieces` whispers (its own
-- header counted: region|id|at|target|path|kind|, see encode and tasksFor), and the size of a
-- piece. The ranking feed fills its whispers with it (SyncLeaderboardPages feedSend). To a
-- Battle.net friend a packet leaves whole up to 430 bytes (tasksFor): that much, and no piece.
function net:PayloadRoom(kind, target, pieces)
    local id = #tostring(session) + 1 + #tostring(serial + 1)
    local chunk = math.min(FRAGMENT_CHUNK, 252 - (id + 12))
    local head = #tostring(region()) + id + #tostring(serverNow()) + #tostring(target)
        + #tostring(sync:GetPlayerFullName() or "") + #tostring(kind) + 6
    local route = type(target) == "string" and self.peers[target:lower()] or nil
    if route and route.bnet then return 430 - head, 0 end
    return pieces * chunk - head, chunk
end
-- The pump's lane filters, made once (they were three new closures per tick, 10 Hz while
-- anything waits). Fields of net: the chunk keeps its local count.
function net._pumpIsMapPage(p) return isMapCatchup(p) and not isTargetedMapControl(p) end
function net._pumpIsPagedPage(p) return isPagedCatchup(p) and not isPagedControl(p) end
function net._pumpIsLegacy(p) return not isMapCatchup(p) and not isPagedCatchup(p) end
-- Hoisted out of pump() to avoid allocating a closure every 0.1 s tick, and checks both
-- CHANNEL and GROUP (which share TakeChannelToken) so deferred GROUP tasks never HoL-block.
function net._taskReady(it, channelReady, now, criticalReady)
    local task = it.tasks[it.index]
    return channelReady or now - it.p.at > TTL or not task
        or (task.transport ~= "CHANNEL" and task.transport ~= "GROUP") or not task.defers
        or (task.critical == true and criticalReady)
end
function net._readyIndex(lane, predicate, channelReady, now, criticalReady)
    local firstReady, firstTerminal
    for i = lane.head, #lane.items do
        local it = lane.items[i]
        if (not predicate or predicate(it.p)) and net._taskReady(it, channelReady, now, criticalReady) then
            if lane ~= urgentLane then return i end
            if net.IsCaptureEnd(it.p) then return i end
            if it.index > 1 or isTerminal(it.p) then firstTerminal = firstTerminal or i end
            firstReady = firstReady or i
        end
    end
    return firstTerminal or firstReady
end
-- Single-pass scan over catchupLane (replaces 5 separate linear scans per pump tick).
function net._scanCatchupLane(channelReady, now, criticalReady)
    local mapControlIdx, mapPageIdx, pagedControlIdx, pagedPageIdx, legacyIdx
    for i = catchupLane.head, #catchupLane.items do
        local it = catchupLane.items[i]
        if net._taskReady(it, channelReady, now, criticalReady) then
            local p = it.p
            if isMapCatchup(p) then
                if isTargetedMapControl(p) then
                    if not mapControlIdx then mapControlIdx = i end
                elseif not mapPageIdx then
                    mapPageIdx = i
                end
            elseif isPagedCatchup(p) then
                if isPagedControl(p) then
                    if not pagedControlIdx then pagedControlIdx = i end
                elseif not pagedPageIdx then
                    pagedPageIdx = i
                end
            elseif not legacyIdx then
                legacyIdx = i
            end
            if mapControlIdx and mapPageIdx and pagedControlIdx and pagedPageIdx and legacyIdx then break end
        end
    end
    return mapControlIdx, mapPageIdx, pagedControlIdx, pagedPageIdx, legacyIdx
end
pump = function()
    pumping = false
    if not active() then
        if enabled() and queuedCount() > 0 then C_Timer.After(2, schedule) end
        return
    end
    -- Leave quota-blocked copies in place, including when both lane heads wait.
    -- Look for useful work behind them without allocating another retry item on
    -- every tick. The queue bounds this scan to at most 128 entries.
    local channelReady = not sync.ChannelTokenReady or sync:ChannelTokenReady()
    local now = serverNow()
    -- 2.0.1: the priority token of relayed terminals (one per 1.25 s, see emit) also
    -- makes a waiting fragment ready. It used to wait for the ordinary channel budget,
    -- which the priority sends themselves keep empty on a busy bridge: the second
    -- fragment of a relayed capture stayed behind until its packet was too old (seen in
    -- game: 14 of 55 capture ends expired on the only bridge of a faction, whose channel
    -- then never heard them).
    local criticalReady = GetTime() - (net._lastRelayCriticalAt or -10) >= 1.25
    local urgentIndex = net._readyIndex(urgentLane, nil, channelReady, now, criticalReady)
    local bulkIndex = net._readyIndex(bulkLane, notArena, channelReady, now, criticalReady)
    local stateIndex = net._readyIndex(stateLane, nil, channelReady, now, criticalReady)
    local mapControlIndex, mapPageIndex, pagedControlIndex, pagedPageIndex, legacyIndex =
        net._scanCatchupLane(channelReady, now, criticalReady)
    local mapIndex = mapControlIndex and (not mapPageIndex or mapControlCooldown == 0)
        and mapControlIndex or mapPageIndex or mapControlIndex
    local rankingIndex = pagedControlIndex
        or (pagedPageIndex and (not legacyIndex or pagedServiceRun < 3)
            and pagedPageIndex or legacyIndex or pagedPageIndex)
    -- A four-to-one map/ranking service ratio gets one complete ZA batch past
    -- a long-path busy bridge before packet TTL, while ranking still advances.
    local catchupIndex = mapIndex and (not rankingIndex or mapServiceRun < 4)
        and mapIndex or rankingIndex or mapIndex
    local stamp = GetTime()
    catchupCredit = math.min(500, catchupCredit + math.max(0, stamp - catchupAt) * CATCHUP_RATE)
    catchupAt = stamp
    stateCredit = math.min(500, stateCredit + math.max(0, stamp - stateAt) * STATE_RATE)
    stateAt = stamp
    -- Finish a bulk packet already partly sent, otherwise urgent first.
    local lane, index = urgentLane, urgentIndex
    if bulkIndex and (not urgentIndex or bulkLane.items[bulkIndex].index > 1) then
        lane, index = bulkLane, bulkIndex
    end
    if lane == urgentLane and bulkIndex and urgentIndex
        and not isTerminal(urgentLane.items[urgentIndex].p)
        and stamp - lastBulkAgedServeAt >= BULK_AGED_SERVE_INTERVAL then
        local waiting = bulkLane.items[bulkIndex]
        if stamp - (waiting.queuedAt or stamp) >= BULK_MAX_WAIT then
            lane, index = bulkLane, bulkIndex
            lastBulkAgedServeAt = stamp
        end
    end
    local terminalReady = urgentIndex and isTerminal(urgentLane.items[urgentIndex].p)
    if stateIndex and not terminalReady then
        local it = stateLane.items[stateIndex]
        local task = it.tasks[it.index]
        if not (urgentIndex or catchupIndex) or not task or now - it.p.at > TTL
            or stateCredit >= task.bytes then
            lane, index = stateLane, stateIndex
        end
    end
    if catchupIndex then
        local it = catchupLane.items[catchupIndex]
        local task = it.tasks[it.index]
        -- The share is a minimum, not a ceiling: without live urgent traffic,
        -- recover ranking data before routine history. Old v4 producers send
        -- one whole row/s and cannot obey per-hop backpressure.
        if not (urgentIndex or stateIndex) or not task or now - it.p.at > TTL
            or catchupCredit >= task.bytes then
            lane, index = catchupLane, catchupIndex
        end
    end
    -- Historical keep proofs and idle snapshots use only otherwise idle service.
    -- They never delay a ready request, ranking row, map page or live state.
    -- The arena only when nothing else waits at all (see isArena).
    if not index and queuedCount() == queuedArenaCount() then
        index = net._readyIndex(bulkLane, ARENA.isFirst, channelReady, now, criticalReady)
            or net._readyIndex(bulkLane, isArena, channelReady, now, criticalReady)
        if index then lane = bulkLane end
    end
    if not index then
        if queuedCount() > 0 then schedule() end
        return
    end
    if index ~= lane.head then
        table.insert(lane.items, lane.head, table.remove(lane.items, index))
    end
    local item = lane.items[lane.head]
    -- Drain the available shared byte budget, not just one fragment per tick.
    -- The old 10-fragment/s ceiling unnecessarily backed up full snapshots.
    for _ = 1, 16 do
        local task = item.tasks[item.index]
        if serverNow() - item.p.at > TTL or not task then
            if task then
                dedup.abandon(item.tasks, item.index)
                countKind(item.p.kind, "dropped")
                if isArena(item.p) then
                    ARENA.uncover(item)
                    net.stats.arenaExpired = (net.stats.arenaExpired or 0) + 1
                else
                    net.stats.expired = (net.stats.expired or 0) + 1
                end
                net.NoteExpiredFinal(item.p, item.tasks, item.index)
            end
            item.index = #item.tasks + 1
            break
        end
        if lane == catchupLane and (urgentIndex or stateIndex) and not task.skip
            and catchupCredit < task.bytes then break end
        if lane == stateLane and (urgentIndex or catchupIndex) and not task.skip
            and stateCredit < task.bytes then break end
        local emitted = emit(task)
        if lane == catchupLane and task.spent then catchupCredit = math.max(0, catchupCredit - task.spent) end
        if lane == stateLane and task.spent then stateCredit = math.max(0, stateCredit - task.spent) end
        if emitted then
            if isArena(item.p) and task.sentReal then
                item.p.anyLeft = true
                if task.chain then item.p.chainLeft = true end
            end
            item.index = item.index + 1
        elseif task.deferred and isTerminal(item.p) then
            -- 2.0.1: a terminal's channel fragment that must wait for its token stays
            -- at the front of the lane, behind the fragments already waiting there
            -- (arrival order), while the item's other copies (Battle.net, whisper) go
            -- on. Sent to the end of the lane, the second fragment of a capture waited
            -- behind every terminal queued meanwhile and the first one was wasted
            -- (nobody can assemble half a packet after 30 s).
            task.deferred = nil
            task.defers = (task.defers or 0) + 1
            if item.waitingFragment then break end -- already in its place: just wait
            item.index = item.index + 1
            if ARENA.room(lane, item.p) then
                local pos = lane.head + 1
                while lane.items[pos] and lane.items[pos].waitingFragment do pos = pos + 1 end
                table.insert(lane.items, pos, { p = item.p, tasks = { task }, index = 1,
                    protected = item.protected, queuedAt = item.queuedAt, waitingFragment = true })
            else
                item.tasks[#item.tasks + 1] = task
                break
            end
        elseif task.deferred then
            -- Channel message budget empty: this copy waits at the end of its lane
            -- while the item's Battle.net/whisper copies keep going in this tick.
            task.deferred = nil
            task.defers = (task.defers or 0) + 1
            item.index = item.index + 1
            local deferLane = lane
            if isArena(item.p) then
                ARENA.lost(item.p, "arenaDropped")
            elseif ARENA.room(deferLane, item.p) then
                deferLane.items[#deferLane.items + 1] = {
                    p = item.p, tasks = { task }, index = 1, protected = item.protected, queuedAt = item.queuedAt,
                }
            elseif lane == stateLane or (lane == catchupLane and isPagedCatchup(item.p))
                or isTerminal(item.p) then
                -- Keep an accepted state or paged packet's deferred copy in its
                -- bounded item while its reservation is full. A terminal's too: a
                -- capture's second channel fragment always meets the quota, and
                -- dropping it wasted the first one (nobody could assemble it).
                item.tasks[#item.tasks + 1] = task
                break
            else
                net.stats.channelSkipped = (net.stats.channelSkipped or 0) + 1
            end
        elseif task.refused then
            -- A refused channel/group/whisper copy must not stall the Battle.net
            -- copies behind it: retry it later on its own, at most three times.
            task.refused = nil
            task.retries = (task.retries or 0) + 1
            if not isArena(item.p) then net.stats.refused = (net.stats.refused or 0) + 1 end
            item.index = item.index + 1
            local retryLane = lane
            if isArena(item.p) then
                ARENA.lost(item.p, "arenaDropped")
                -- (A page of the side boards goes to one player: a piece short, the rest is no use.)
                if ARENA.side[item.p.kind] and item.p.kind ~= "LW" then item.index = #item.tasks + 1 end
            elseif task.retries <= 3 and ARENA.room(retryLane, item.p) then
                retryLane.items[#retryLane.items + 1] = {
                    p = item.p, tasks = { task }, index = 1, protected = item.protected, queuedAt = item.queuedAt,
                }
            elseif task.retries <= 3 and (lane == stateLane
                or (lane == catchupLane and isPagedCatchup(item.p)) or isTerminal(item.p)) then
                item.tasks[#item.tasks + 1] = task
            else
                net.stats.dropped = net.stats.dropped + 1
                net.stats.retryAbandoned = (net.stats.retryAbandoned or 0) + 1
            end
            break
        else
            -- Shared relay byte budget: wait for the next tick.
            break
        end
    end
    if item.index > #item.tasks then
        -- An arena packet done with none of its member-list whispers sent: the cover goes back.
        if isArena(item.p) then ARENA.uncover(item) end
        if lane == catchupLane then
            mapServiceRun = isMapCatchup(item.p) and math.min(4, mapServiceRun + 1) or 0
            if isTargetedMapControl(item.p) then mapControlCooldown = 4
            elseif isMapCatchup(item.p) then
                mapControlCooldown = math.max(0, mapControlCooldown - 1)
            end
            if not isMapCatchup(item.p) then
                pagedServiceRun = isPagedCatchup(item.p)
                    and math.min(3, pagedServiceRun + 1) or 0
            end
        end
        forgetPresence(item)
        lane.items[lane.head] = false; lane.head = lane.head + 1
    end
    compactLane(urgentLane)
    compactLane(bulkLane)
    compactLane(catchupLane)
    compactLane(stateLane)
    if queuedCount() > 0 then schedule() end
end
function net:Send(kind, payload, target, immediate)
    if not active() or not allowed[kind] or type(payload) ~= "string"
        or payload:find("[%c]") then return false end
    -- The startup heartbeat calls Broadcast with the plain addon version.
    -- Annotate at the producer boundary.
    -- "~lr" (1.7.0): ranking pages v7, race in each score row. It stays before
    -- "~lp6" because older clients only read the suffix and still see lp6.
    -- "~ld" (1.8.0): ranking pages v8 (only differing rows); v7 clients still read v7.
    -- "~b" (1.8.1): we hold a live opposite-faction Battle.net bridge (election
    -- below). Inserted before "~ld~lr~lp6", which older clients still find.
    -- "~l9" (1.8.1): ranking capability 9, v8 pages with the Skyborne race. Since
    -- 1.8.2 a peer advertising 8 (1.8.0) is asked and served kills and captures,
    -- without the race stream; below 8, neither (SyncLeaderboardPages).
    if kind == "NH" and payload == tostring(addon.Version or "") then
        -- 2.0.3: until our login (or instance-exit) map has come, our map is not ours to
        -- vouch for: empty content and site stamps, so that no neighbour leaves the map
        -- pages out of an answer to us (PeerHoldsOurMap; kept sites alone could match) nor
        -- pulls us for news we do not serve yet. Asked first: it may lift the gate.
        local pending = addon.IsCaptureSyncPending and addon:IsCaptureSyncPending()
        -- Read fresh once the gate is lifted (the cache may still hold the quarantine view).
        if not pending then mapStampCache.at = -1000 end
        local stamp, sum, digest = localMapStamp()
        local sites = sync.GetOutpostMapStamps and sync:GetOutpostMapStamps() or 0
        if pending then sum, digest, sites = 0, 0, 0 end
        -- "~t0" (2.0.2): this client opens no truce from Zones.TRUCELESS_FROM on (see
        -- IsOutdatedMapPeer). After "~b", whose readers look for "~b~".
        -- "~y" (2.0.3): the map layout, right after "~t0" whose readers look for "~t0~".
        -- "~q" (2.0.5): our Overlord rank from 11 on with one week of our own word
        -- (".<week>-<kills>"), nothing below (RankProof). After the
        -- layout, whose readers stop at the next "~".
        local rankProof = addon.RankProof
        local okToken, rankToken = false, ""
        if rankProof and rankProof.PresenceToken then okToken, rankToken = pcall(rankProof.PresenceToken, rankProof) end
        if not okToken or type(rankToken) ~= "string" or not rankToken:match("^~q[%w%.%-]*$") then rankToken = "" end
        -- "~s" (2.2.0): our layer, read like an SH by those who hear this presence first-hand.
        -- Without the channel (refused) the SH of other players no longer reaches us; this
        -- presence still does (the channel's member list, the guild), at no extra message.
        local layerToken, shard = "", addon.Shard
        if shard and shard.GetCurrentShardID and addon.IsShardHelperActive then
            local okActive, activeHere = pcall(addon.IsShardHelperActive, addon)
            local okLayer, rawLayer = false, nil
            if okActive and activeHere then okLayer, rawLayer = pcall(shard.GetCurrentShardID, shard) end
            local layer = okLayer and tonumber(rawLayer) or nil
            if layer and layer >= 0 and layer < 1e9 and layer == math.floor(layer) then
                layerToken = "~s" .. string.format("%d", layer)
                local jumper = addon.LayerJumper
                if jumper and jumper.GetHelpMode then
                    local okHelp, mode = pcall(jumper.GetHelpMode, jumper)
                    if okHelp and mode == "auto" then layerToken = layerToken .. "~h" end
                end
            end
        end
        payload = payload .. (self:HasLiveEnemyBridge() and "~b" or "") .. "~t0~y" .. net.LocalMapLayout()
            .. rankToken .. layerToken
            .. "~m" .. base36(stamp) .. "~o" .. base36(sites)
            .. "~z" .. base36(digest, 6) .. base36(sum)
            -- "~c" (3.0.0): the last step of both continents (Campaign.lua). It is saved, not learnt
            -- from a map: said while our login map is still awaited too.
            .. (addon.Campaign and "~c" .. addon.Campaign:Pair() or "")
            -- "~lb" (2.5.2): killing blows ride the ranking pages and the feed (capability 11,
            -- KillingBlows). Before "~la~l9~ld~lr~lp6", which older clients still find.
            .. (addon.KillingBlows and "~lb" or "") .. "~la~l9~ld~lr~lp6"
    end
    -- Handlers may rebroadcast received snapshots. The existing packet is already
    -- forwarded below; do not give that replay a fresh author or hop budget.
    if self:IsEcho(kind, payload) and not target then return false end
    local name = sync:GetPlayerFullName()
    if canonical(name) ~= name or name == "" then return false end
    target = target or "*"
    if target ~= "*" and canonical(target) ~= target then return false end
    -- A catch-up exchange never starts toward a peer that is not a direct neighbour.
    if isPointToPointCatchup(kind, target) and not self:IsDirectPeer(target) then
        self.stats.catchupNotDirect = (self.stats.catchupNotDirect or 0) + 1
        return false
    end
    local key = kind .. "|" .. target .. "|" .. payload
    local now = GetTime()
    if recent[key] and now - recent[key] < 2 then return true end
    serial = serial + 1
    local p = { region = region(), id = session .. "-" .. serial, at = serverNow(),
        target = target, path = { name }, kind = kind, payload = payload }
    if not self:Queue(p, immediate) then return false end
    remember(recent, recentOrder, key, now, 500)
    remember(seen, seenOrder, name:lower() .. ":" .. p.id, sealer.of(p.at, p.kind, p.payload), SEEN_RING)
    return true
end
function net:Broadcast(kind, payload, extras)
    local sent = self:Send(kind, payload or "")
    -- Producers bundle further payloads (resource stocks)
    -- with the first message. Preserve every payload and their order.
    for _, extra in ipairs(extras or {}) do
        if extra.type and extra.payload then
            if not self:Send(extra.type, extra.payload) then sent = false end
        end
    end
    return sent and 1 or 0
end
-- The registers a presence says ("~c", Campaign.lua), heard before its map is compared with ours.
-- enemy: it comes from a friend or a mate of the other faction. What becomes of its map:
--   "ahead": one of its steps is ours now: what it holds of the new front is worth asking.
--   "behind": it lacks a step of ours, or the front its step opens cannot hold a capture yet: no map
--     is asked. (It reads ours in our own presence; nothing is sent for that.)
--   "same", or nil (no register said): the maps are compared as they are.
net.STEP_PULL_AFTER = 60
function net:HearPresenceStep(p, enemy)
    local campaign = addon.Campaign
    local e, k = p.payload:match("~c(%w%w%w%w%w%w%w%w%w)(%w%w%w%w%w%w%w%w%w)~")
    if not campaign or not e or p.payload:match("~t0~y(%w+)~") ~= net.LocalMapLayout() then return nil end
    local heldE, heldK = campaign:Get("EK"), campaign:Get("K")
    local ok, said = pcall(campaign.HearPair, campaign, e, k,
        enemy or (#p.path == 1 and p.payload:find("~b~", 1, true) ~= nil))
    if not ok then self.stats.lastError = tostring(said); return nil end
    if said ~= "ahead" then return said end
    local worthAsking = false
    for _, c in ipairs(campaign.CONTINENTS) do
        local state = campaign:State(c)
        if state and campaign:Get(c) ~= (c == "EK" and heldE or c == "K" and heldK or nil) then
            if serverNow() - (state.openedAt or state.from) >= self.STEP_PULL_AFTER then worthAsking = true end
            -- A friend of the other faction told us: our side may have no other way to it.
            if enemy and sync.SayVictoryNews then pcall(sync.SayVictoryNews, sync, c) end
        end
    end
    return worthAsking and "ahead" or "behind"
end
-- seenChecked: ReceiveFragment already ran alreadySeen on this wire (its result).
function net:Receive(wire, sender, transport, bnetID, decoded, seenChecked)
    if not active() then return false end
    if transport == "BNET" then noteBNetHeard(bnetID) end
    -- Copies of an already processed packet (other bridges, group + channel) are
    -- rejected before any decode; the result is the same false as below. The one
    -- exception is a broadcast whose forward was refused here: that copy only
    -- retries the forward.
    local retryForward = false
    -- A copy someone else carried to the channel or the group: see holdForward.
    -- (ReceiveFragment noted it already when it hands over a decoded packet.)
    if not decoded then noteHeardCopy(wire, transport) end
    local wasSeen
    if decoded and seenChecked ~= nil then wasSeen = seenChecked else wasSeen = alreadySeen(wire, sender) end
    if wasSeen then
        if not forwardRetryKey(wire) then return false end
        retryForward = true
    end
    local p = decoded or decode(wire)
    if not p or not sender or not same(p.path[#p.path], sender) then return false end
    local me = sync:GetPlayerFullName()
    local meKey = type(me) == "string" and me:lower() or nil
    -- Path nodes and our own name are canonical: case-insensitive equality is same().
    for _, node in ipairs(p.path) do if node:lower() == meKey then return false end end
    local origin = p.path[1]
    local key = origin:lower() .. ":" .. p.id
    local seal = sealer.of(p.at, p.kind, p.payload)
    if seen[key] == seal and not retryForward then return false end
    local addressed = p.target == "*" or same(p.target, me)
    if p.kind == "SR" and p.target ~= "*" and (transport == "RAID" or transport == "PARTY")
        and self:IsEnemyMate(p.target) then self.enemyMateAskedAt = GetTime() end
    -- An intermediate targeted hop can reject a packet after route lookup or
    -- queue admission. Do not seal origin:id until at least one forwarding task
    -- is accepted, so another verified path can deliver the same packet.
    -- Local delivery, broadcasts, and the deliberately unrelayed K retain the
    -- original immediate replay seal.
    local pendingForward = not addressed and p.kind ~= "K" and p.kind ~= "EK"
    if not pendingForward then remember(seen, seenOrder, key, seal, SEEN_RING) end
    local previousRoute = self.peers[origin:lower()]
    -- A direct route outlives relayed copies for two presence intervals (4 min):
    -- a peer is heard first-hand only every ~2 min, while relayed copies of the
    -- same presence keep arriving; letting them win after 60 s made a Battle.net
    -- friend look "far" half of the time, and catch-up only runs with direct peers.
    local keepRoute = previousRoute and tonumber(previousRoute.hops) == 1 and 240 or 60
    if not previousRoute then
        remember(self.peers, peerOrder, origin:lower(), {
            name = origin, at = GetTime(), via = sender, transport = transport, bnet = bnetID, hops = #p.path,
        }, self.PEER_RING_LIMIT or PEER_RING, IsPagedSessionPeer)
    elseif previousRoute.directory or GetTime() - previousRoute.at > keepRoute or #p.path <= previousRoute.hops then
        -- Refreshed in place (same values, same ring order): a new table per received
        -- packet was tens of KB/s of garbage on a launch channel. No caller keeps a
        -- route row from one call to the next.
        previousRoute.name, previousRoute.at, previousRoute.via = origin, GetTime(), sender
        previousRoute.transport, previousRoute.bnet, previousRoute.hops = transport, bnetID, #p.path
        -- 2.2.0: the provisional route of a greeting (NoteDirectoryRoute) gives way to the one
        -- this packet came by: a neighbour when it came first-hand.
        previousRoute.directory = nil
    end
    -- 2.2.2: a contact of the member list passing a broadcast on by whisper is online and reached
    -- directly: its own route is refreshed (the game names it, the packet proves nothing else).
    -- A quiet contact used to count as a stranger at the next hand, and the chain stopped there.
    if transport == "WHISPER" and #p.path >= 2 then
        local directory = addon.ChannelDirectory
        local hop = canonical(sender)
        if hop and directory and directory.KeepsContactAlive and directory:KeepsContactAlive(hop) then
            local hopRow = self.peers[hop:lower()]
            if not hopRow then
                remember(self.peers, peerOrder, hop:lower(), { name = hop, at = GetTime(), via = hop,
                    transport = "WHISPER", hops = 1 }, self.PEER_RING_LIMIT or PEER_RING, IsPagedSessionPeer)
            elseif not hopRow.bnet and (hopRow.transport == "WHISPER" or GetTime() - hopRow.at > 300) then
                hopRow.name, hopRow.at, hopRow.via, hopRow.transport, hopRow.bnet, hopRow.hops, hopRow.directory =
                    hop, GetTime(), hop, "WHISPER", nil, 1, nil
            end
        end
    end
    self.stats.received = self.stats.received + 1
    if retryForward then
        -- Already handled locally: skip delivery, capability and pulls.
    elseif addressed and p.kind ~= "NH" then
        local previous = self.context
        self.context = { origin = origin, gateway = sender, hops = #p.path - 1,
            kind = p.kind, payload = p.payload, targeted = p.target ~= "*", transport = transport,
            session = tostring(p.id or ""):match("^(.-)%-"), at = p.at, path = p.path }
        -- BETA is explicit: do not masquerade the relay as a direct WoW whisper.
        local ok, err = pcall(sync.OnAddonMessage, sync, "OverlordF",
            p.kind .. ":" .. p.payload, "BETA", origin)
        -- 2.2.0: a map news taken on a contact's word (SyncDirectory VouchesMapNews) is passed on.
        p.vouched = self.context and self.context.vouched == true or nil
        self.context = previous
        if not ok then self.stats.lastError = tostring(err) end
    elseif p.kind == "NH" then
        -- Old peers forward NH payloads unchanged and ignore the suffix. Keep
        -- only the origin's most recent advertised capability for five minutes.
        -- A delayed older NH must not downgrade a fresher lp6 advertisement.
        local advertised = p.payload:match("~lp(%d+)$")
        local originKey, version = origin:lower(), advertised == "6" and 6 or 5
        if version == 6 and p.payload:find("~lr~lp6", 1, true) then version = 7 end
        if version == 7 and p.payload:find("~ld~lr~lp6", 1, true) then version = 8 end
        if version == 8 and p.payload:find("~l9~ld~lr~lp6", 1, true) then version = 9 end
        -- "~la" (2.4.0): ranking of 10,000 rows (SyncLeaderboardPages FULL_PROTOCOL). Before
        -- "~l9~ld~lr~lp6", which older clients still find.
        if version == 9 and p.payload:find("~la~l9~ld~lr~lp6", 1, true) then version = 10 end
        if version == 10 and p.payload:find("~lb~la~l9~ld~lr~lp6", 1, true) then version = 11 end
        local previous = pagedCapabilities[originKey]
        -- First-hand presence of a same-faction player (never one that came over
        -- Battle.net: that is the other faction): count its bridge flag.
        -- 2.0.5: its Overlord rank claim, believed by nobody until proven (RankProof).
        -- First-hand only; over Battle.net only from a friend the game itself shows in
        -- our faction (its copy may be the first one heard, the channel's is then a
        -- duplicate).
        local rankProof = addon.RankProof
        if #p.path == 1 and rankProof and rankProof.OnPresence then
            local sameSide = transport ~= "BNET"
            if sameSide and (transport == "PARTY" or transport == "RAID") and sync.GetGroupMemberFaction then
                -- A group can hold the other faction: the group roster says which side he is on.
                local okSide, side = pcall(sync.GetGroupMemberFaction, sync, origin)
                if okSide and type(side) == "string" and side ~= addon.PlayerFaction then sameSide = false end
            end
            if not sameSide and transport == "BNET" and sync.GetResolvedBNetPlayerFaction then
                local okFaction, faction = pcall(sync.GetResolvedBNetPlayerFaction, sync, origin)
                sameSide = okFaction and faction ~= nil and faction == addon.PlayerFaction
            end
            if sameSide then
                pcall(rankProof.OnPresence, rankProof, origin, p.payload:match("~q([%w%.%-]+)~"))
            end
        end
        -- 2.2.0: its layer ("~s", see Send), first-hand only, as an SH from it would be. By whisper
        -- only from a player of the channel's member list (anybody can whisper).
        local directory = addon.ChannelDirectory
        -- 2.5.4: "of the member list" as the directory itself means it (Known): read in the list
        -- now or, while the game gives us no list at all, a player of our book (greeted from a
        -- list of the last days, and who answered). Asked of the list alone, a client without a
        -- list dropped every whispered layer and helper mark: its Layers window stayed empty
        -- (0 players of 39 on a bench front, with 21 contacts), and the game keeps most clients
        -- out of the list while it refuses the channel.
        local ownWord = #p.path == 1 and (transport ~= "WHISPER" or (directory and directory.Known
            and directory:Known(origin))) and true or false
        local layer = ownWord and tonumber(p.payload:match("~s(%d+)~")) or nil
        -- 2.5.4: over Battle.net it is a friend of the other faction unless the game itself shows
        -- that character in ours (the rule of the rank claim above): its layer still serves the
        -- captures (Overlord.Shard), the Layers window lists our side only.
        -- (In a group: the roster says which side a group mate is on, as for the rank claim.)
        local ourSide = true
        if layer and transport == "BNET" then
            local okFaction, faction = false, nil
            if sync.GetResolvedBNetPlayerFaction then
                okFaction, faction = pcall(sync.GetResolvedBNetPlayerFaction, sync, origin)
            end
            ourSide = okFaction and faction ~= nil and faction == addon.PlayerFaction or false
        elseif layer and (transport == "PARTY" or transport == "RAID") and sync.GetGroupMemberFaction then
            local okSide, side = pcall(sync.GetGroupMemberFaction, sync, origin)
            if okSide and type(side) == "string" and side ~= addon.PlayerFaction then ourSide = false end
        end
        if layer and not ourSide and addon.LayerJumper and addon.LayerJumper.NoteEnemy then
            pcall(addon.LayerJumper.NoteEnemy, addon.LayerJumper, origin)
        end
        -- 2.7.0: when this presence was said, as a GetTime(): its packet may have waited two
        -- minutes in its sender's queue (a busy or refused channel). Dated "now", the mark of
        -- the layer its player just left came after its SH 0 and was merged with.
        local presenceSaidAt = GetTime() - math.max(0, serverNow() - (tonumber(p.at) or serverNow()))
        if layer and addon.Shard and addon.Shard.SetPlayerShard then
            -- (Third argument: its own word ON OUR SIDE, see Shard:SetPlayerShard.)
            local okLayer, taken = pcall(addon.Shard.SetPlayerShard, addon.Shard, origin, layer, ourSide, presenceSaidAt)
            if not okLayer then self.stats.lastError = tostring(taken) end
            -- (A layer said and refused, out of range or no room for one more player: the layer
            -- the window listed for that player is no longer its own word either.)
            if okLayer and taken == false and addon.LayerJumper and addon.LayerJumper.ForgetLayer then
                pcall(addon.LayerJumper.ForgetLayer, addon.LayerJumper, origin)
            end
        elseif ownWord and not layer and addon.Shard and addon.Shard.SetPlayerShard
            and type(addon.Shard.knownShards) == "table" and addon.Shard.knownShards[origin] ~= nil
            and (not addon.Shard.ValidMark or addon.Shard:ValidMark(addon.Shard.knownShards[origin]) ~= nil) then
            -- 2.7.0: its own presence names no mark: it holds none now (it changed layer, or
            -- left the fronts), and the one we held for it is let go at once. Only over a MARK
            -- we hold: a row of 0 for every contact off the fronts would fill the table of known
            -- players, and a 0 over the chance number of a 2.6.0 client would make us say our
            -- mark to a client that cannot read it.
            local okForget, forgetError = pcall(addon.Shard.SetPlayerShard, addon.Shard, origin, 0, false, presenceSaidAt)
            if not okForget then self.stats.lastError = tostring(forgetError) end
        end
        -- 2.5.1: "~h", its "Help others" option, by the same word and under the same rule. A
        -- presence without it takes the mark back (the option was turned off).
        if ownWord and addon.Shard and addon.Shard.SetPlayerHelper then
            pcall(addon.Shard.SetPlayerHelper, addon.Shard, origin, p.payload:find("~h~", 1, true) ~= nil)
        end
        if #p.path == 1 and transport ~= "BNET" then
            if p.payload:find("~b~", 1, true) then
                remember(sameFactionBridges, sameFactionBridgesOrder, originKey, GetTime(), 500)
            elseif sameFactionBridges[originKey] then
                sameFactionBridges[originKey] = -1000
            end
        end
        -- 1.7.5 : seul le NH de premier ordre (envoye par le voisin lui-meme) dit sa
        -- capacite. Un relais ecrivait "Voisin,Relais" sans suffixe : le voisin honnete
        -- passait en v5, n'etait plus interroge, et le relais restait seul candidat.
        if #p.path == 1 and (not previous or GetTime() - previous.at > 300
            or p.at > previous.originAt
            or (p.at == previous.originAt and version > previous.version)) then
            -- Sized like self.peers (CAPABILITY_RING): too small, most direct neighbours
            -- of a busy channel looked "unknown" and were asked the slower v7 sweep.
            remember(pagedCapabilities, pagedCapabilityOrder, originKey,
                { version = version, at = GetTime(), originAt = p.at,
                    -- 2.0.3: the map layout it says ("~t0~y<layout>"), true for "~t0" alone.
                    truceless = p.payload:match("~t0~y(%w+)~")
                        or (p.payload:find("~t0~", 1, true) and true) or nil,
                    release = p.payload:match("^(%d%d?%d?%.%d%d?%d?%.%d%d?%d?)%f[%D]") }, CAPABILITY_RING)
            if sync.CheckRemoteVersion then sync.CheckRemoteVersion(pagedCapabilities[originKey].release) end
        end
        -- For a Battle.net friend of the other faction only a map of that faction
        -- counts: maps of our own side arrive all the time on a busy channel and
        -- kept the only way to the other faction's map closed.
        local friendFaction = transport == "BNET" and sync.GetBetaPeerFaction
            and sync:GetBetaPeerFaction(origin) or nil
        local enemyFriend = (friendFaction == "Alliance" or friendFaction == "Horde")
            and (addon.PlayerFaction == "Alliance" or addon.PlayerFaction == "Horde")
            and friendFaction ~= addon.PlayerFaction
        -- 2.12.1: a group mate of the other faction is such a friend, reached by the group.
        local enemyMate = #p.path == 1 and (transport == "RAID" or transport == "PARTY") and self:IsEnemyMate(origin)
        enemyFriend = enemyFriend or enemyMate
        -- Before our own map is read below, and before the greeting, whose answer says our registers.
        local step = self:HearPresenceStep(p, enemyFriend)
        -- 2.2.0: a presence addressed to us alone, whispered by its own author: a player who
        -- found us in the channel's member list, or the answer to our greeting (SyncDirectory.lua),
        -- with its relay session (a new one after a /reload or a relog).
        if #p.path == 1 and transport == "WHISPER" and p.target ~= "*" and addressed and addon.ChannelDirectory then
            local okGreeting, greetingError = pcall(addon.ChannelDirectory.OnGreeting, addon.ChannelDirectory, origin,
                tostring(p.id or ""):match("^(.-)%-"))
            if not okGreeting then self.stats.lastError = tostring(greetingError) end
        end
        -- Like Retail's community login, pull the territorial map first. Ranking
        -- already has its own paged catch-up; an SR:F on every new peer crowded
        -- the same bridge with redundant leaderboard responses during login.
        -- At most two targeted map pulls per minute, with no roster/club needed.
        local now = GetTime()
        if not self.pullWindow or now - self.pullWindow >= 60 then
            self.pullWindow, self.pulls, self.friendPulls = now, 0, 0
        end
        self.requested = self.requested or {}
        local last = self.requested[origin:lower()] or -300
        -- A complete global map arrived moments ago: another full map pulled just
        -- because a new peer spoke would only repeat it. Periodic and login map
        -- catch-ups are unchanged.
        local lastMapAt = sync._lastFullZaAt
        if enemyFriend then lastMapAt = sync._lastEnemyFullZaAt end
        local recentFullMap = lastMapAt and now - lastMapAt < 45
        -- A neighbour whose map holds what ours holds has nothing a full map would
        -- add; one that holds something else is pulled by whoever lacks a capture
        -- (see MapDiffDue). A 1.8.1 neighbour only says its newest capture (see
        -- STAMP_ONLY_GAP); an older one says nothing and is pulled as before the
        -- stamps. Periodic and login catch-ups are unchanged.
        local advertisedMap = p.payload:match("~m(%w+)~")
        local peerStamp = advertisedMap and tonumber(advertisedMap, 36) or nil
        local advertisedSites = p.payload:match("~o(%w+)~")
        local peerSites = advertisedSites and tonumber(advertisedSites, 36) or nil
        local content = p.payload:match("~z(%w+)~")
        local peerDigest = content and #content > 6 and self.ParseBase36(content:sub(1, 6)) or nil
        local peerSum = peerDigest and self.ParseBase36(content:sub(7)) or nil
        -- 2.0.3: what its map holds, kept with its capability (PeerHoldsOurMap).
        local capabilityRow = #p.path == 1 and pagedCapabilities[originKey] or nil
        if capabilityRow and capabilityRow.originAt == p.at then
            capabilityRow.mapDigest, capabilityRow.mapSum = peerDigest, peerSum
            capabilityRow.mapSession = tostring(p.id or ""):match("^(.-)%-")
        end
        local noNews, diffRow, stampOnly = false, nil, false
        -- 2.12.1, while the channel is refused: this neighbour names a capture later than all of ours. No
        -- map received a moment ago held it, nor our last request to him: only the pace of the
        -- difference (MapDiffDue) and the two pulls a minute limit the question.
        local newerSaid = peerStamp ~= nil and peerStamp > (localMapStamp())
            and addon.ChannelDirectory ~= nil and addon.ChannelDirectory.IsActive ~= nil and addon.ChannelDirectory:IsActive()
        local guildQuiet = transport == "GUILD" and self:GuildPresenceLeavesUsQuiet(origin, now)
        if step == "behind" then
            noNews = true
        elseif peerDigest and peerSum and peerSites ~= nil then
            local newest, sum, digest = localMapStamp()
            -- An empty stamp (a neighbour still waiting for its own login map) holds
            -- nothing to pull and no difference to keep: no news.
            if peerDigest ~= digest and peerSum > 0 and not guildQuiet then
                diffRow = self:MapDiffDue(digest, sum, peerDigest, peerSum, origin, now, transport == "BNET" or enemyMate,
                    enemyMate or (peerStamp ~= nil and peerStamp > newest
                        and not (peerSum < sum and self:RaidPresenceLeavesUsQuiet(origin, now, transport))))
            end
            noNews = diffRow == nil
        elseif peerStamp and peerStamp <= (localMapStamp()) then
            -- Counted from the last such request too, not only from the last map
            -- received: a lost or refused reply must not raise the pace.
            local asked = enemyFriend and self.stampPullEnemyAt or self.stampPullAt
            noNews = (lastMapAt ~= nil and now - lastMapAt < self.STAMP_ONLY_GAP)
                or (asked ~= nil and now - asked < self.STAMP_ONLY_GAP)
            if not noNews then stampOnly = true end
        end
        -- 3.0.0: our step came by its short token and we lack its story (the weekly bar): this neighbour
        -- has it, or repeats a mark it was told: asked for ten minutes at most, or a story nobody holds would
        -- be asked for without end. The paces of any other request below still hold, and a few guild mates
        -- ask for all (guildQuiet), not the whole guild the same player at once.
        if noNews and step == "same" and addon.Campaign and not guildQuiet then
            local e, k = p.payload:match("~c%w%w%w%w%w%w%w%w(%w)%w%w%w%w%w%w%w%w(%w)~")
            for c, his in pairs({ EK = e, K = k }) do
                local held = addon.Campaign:Get(c)
                if held and not held.path and his ~= "0" then
                    local lack = self.storyLack or {}
                    self.storyLack = lack
                    if lack[c] ~= held then lack[c], lack[c .. "At"] = held, now end
                    if now - lack[c .. "At"] < 600 and not self:RaidPresenceLeavesUsQuiet(origin, now, transport) then
                        noNews = false
                    end
                end
            end
        end
        -- A keep or outpost capture we do not hold (see the "~o" stamp above).
        local forSites = false
        if noNews and step ~= "behind" and peerSites and sync.GetOutpostMapStamps and not guildQuiet then
            local _, known = sync:GetOutpostMapStamps()
            local asked = self.sitesPull
            if peerSites > known and (not asked or peerSites > asked.stamp or now - asked.at >= 1800
                or asked.tries < 3) then
                noNews, forSites = false, true
            end
        end
        -- A Battle.net friend is the only way to the other faction's map: its
        -- presence (one per friend every 120 s) has one pull a minute of its own,
        -- which a busy channel cannot use up.
        -- 2.0.1: the second pull of the minute is kept for a neighbour whose presence
        -- says something about its map (a content stamp, a newest capture, a keep or
        -- outpost capture). Neighbours that say nothing (clients before 1.8.1) took
        -- both pulls on a busy channel, each for a whole map with nothing new most of
        -- the time, while the neighbour that held news waited its turn.
        local budget = self.pulls < ((diffRow or forSites or peerStamp) and 2 or 1)
        local friendPull = not budget and transport == "BNET" and (self.friendPulls or 0) < 1
        if noNews and #p.path == 1 and (budget or friendPull) and now - last >= 300 and not recentFullMap then
            self.stats.mapPullsNoNews = (self.stats.mapPullsNoNews or 0) + 1
        end
        -- Only a direct neighbour is asked: its map reply never needs a relay. A
        -- client from before 1.7.0 is never asked (see MAP_MIN_PROTOCOL).
        -- 2.0.1: a Battle.net friend of the other faction whose map now differs in a new
        -- way is asked again after one minute, not five. The five minutes were counted
        -- from our last request to it, whatever it had answered: the routine request of
        -- a few minutes earlier (answered with nothing new) then kept the door shut for
        -- the captures its side had just made. Retries of one same difference keep their
        -- own schedule (MapDiffDue), and the friend's budget stays one pull a minute.
        -- 2.12.1: likewise a group mate: two players side by side compare their maps.
        -- 3.0.0: and whoever just told us a step: no map we had before it held the front it opened.
        local originGap = (diffRow and (enemyFriend or newerSaid or step == "ahead" or (#p.path == 1 and sync.IsGroupMember
            and sync:IsGroupMember(origin)))) and 60 or 300
        if (newerSaid or step == "ahead") and diffRow then recentFullMap = false end
        if #p.path == 1 and (version < self.MAP_MIN_PROTOCOL
            or p.payload:match("~t0~y(%w+)~") ~= net.LocalMapLayout()
            or (net.MapCutActive() and not p.payload:find("~t0~", 1, true))) then
            self.stats.outdatedPresences = (self.stats.outdatedPresences or 0) + 1
        elseif #p.path == 1 and (budget or friendPull) and now - last >= originGap and not recentFullMap and not noNews then
            if friendPull then self.friendPulls = (self.friendPulls or 0) + 1 else self.pulls = self.pulls + 1 end
            -- Bound this cache by the same live peer population.
            self.requested = self.requested or {}
            if not self.requestOrder then self.requestOrder = {} end
            local asked
            if enemyMate then asked = self:AskEnemyMate(origin) else asked = sync:SendSyncRequest({ betaTarget = origin }) end
            if asked then
                remember(self.requested, self.requestOrder, origin:lower(), now, 125)
                if stampOnly then
                    if enemyFriend then self.stampPullEnemyAt = now else self.stampPullAt = now end
                end
                if diffRow and not forSites then
                    diffRow.at, diffRow.tries = now, diffRow.tries + 1
                    diffRow.learned = diffRow.learnedSeen or diffRow.learned
                    self.stats.mapPullsForDiff = (self.stats.mapPullsForDiff or 0) + 1
                end
                if forSites then
                    local asked = self.sitesPull
                    if not asked or peerSites > asked.stamp or now - asked.at >= 1800 then
                        self.sitesPull = { stamp = peerSites, tries = 1, at = now }
                    else
                        asked.tries = asked.tries + 1
                    end
                    self.stats.mapPullsForSites = (self.stats.mapPullsForSites or 0) + 1
                end
            end
        end
    end
    -- A relayed kill is never credited (only its author's direct copy counts, anti-
    -- forgery since 1.0.19): forwarding it only burned relay and channel budget. The
    -- death notice EK (front activity only) is not forwarded either.
    local forwardPresence = true
    if p.kind == "NH" or p.kind == "SH" then
        local window = p.kind == "NH" and NH_FORWARD_SEC or SH_FORWARD_SEC
        local last = (p.kind == "NH" and nhForwarded or shForwarded)[origin:lower()]
        local at = tonumber(p.at) or 0
        -- A timestamp going backwards (clock fix, stale copy) never blocks a newer one.
        forwardPresence = not last or at - last >= window or at < last - window
        -- Presence only needs to reach direct neighbours since catch-up became
        -- point to point (1.2.4), and each player already sends its own to its
        -- channel, group and Battle.net friends: another player's NH is never
        -- relayed (it was about half of the relay budget). Shard presence (SH,
        -- small, feeds the layer tooltip) keeps one Battle.net hop.
        if p.kind == "NH" or #p.path > 2 or (#p.path == 2 and transport ~= "BNET") then
            forwardPresence = false
        end
    end
    local forwarded = false
    -- Catch-up addressed to someone else is not relayed (point-to-point only).
    -- Broadcast map, guild and class requests are not relayed either: only the
    -- requester's direct neighbours answer them since 1.2.4, first-hand.
    -- 1.7.2: a keep/outpost capture (OC, LO, LOC, held OP) is only believed from
    -- its capturer or inside a reply the receiver asked for; a forwarded copy would
    -- be refused by every receiver, so none is relayed. Assaults in progress and
    -- releases (neutral) still cross factions through the relay.
    local captureClaim = p.kind == "OC" or p.kind == "LO" or p.kind == "LOC"
        or (p.kind == "OP" and type(p.payload) == "string"
            and p.payload:match("^v%d+:[^:]*:([^:]*)") == "held")
    -- 1.8.2: the map of a client from before 1.7.0 (see MAP_MIN_PROTOCOL) is not
    -- taken here and not passed on: a receiver one hop further does not hear that
    -- client's presence and would take it.
    local relayable = not captureClaim and not isPointToPointCatchup(p.kind, p.target)
        and not ((p.kind == "SR" or p.kind == "GR" or p.kind == "CR") and p.target == "*")
        and p.kind ~= "GI" and not (p.kind == "ZA" and self:IsOutdatedMapPeer(origin) and not p.vouched)
    -- A live capture or zone state of another layout of its front is refused by every client of
    -- our version (Sync:FrontMarkRefuses): not carried further.
    if relayable and (p.kind == "C" or p.kind == "ZS") and sync.TakeFrontMark then
        local body, mark = sync:TakeFrontMark(p.payload)
        local ours = type(body) == "string" and sync:GetFrontMark(body:match("^([^:]+)"))
        if ours and ours ~= mark then relayable = false end
    end
    -- (Nor a victory of other rules. Its step is never compared with ours: another one passes.)
    if relayable and p.kind == "TV" and addon.Campaign and not net.VictoryOf(p.payload) then relayable = false end
    -- A call for help nobody of our faction would take (malformed, or the other faction's, heard in a
    -- mixed group): it says where a lone player stands.
    if relayable and p.kind == "CH" and not (addon.HelpCall and addon.HelpCall:Valid(p.payload)) then relayable = false end
    -- (Nor guilds of an assault that no client would take.)
    if relayable and p.kind == "BC" and not (addon.CityBosses and addon.CityBosses:Valid(p.payload)) then relayable = false end
    -- (Nor the other faction's horn, heard in a mixed group: nobody behind us would show it.)
    if relayable and p.kind == "FC" and p.payload:sub(1, 1) ~= (addon.PlayerFaction == "Horde" and "H" or "A") then relayable = false end
    if p.kind == "GI" then
        self.stats.giForwardSkipped = (self.stats.giForwardSkipped or 0) + 1
    end
    -- 2.0.2: a packet addressed to somebody else is passed on by the next hop of its
    -- route only, the client it was sent to point to point (whisper, Battle.net). A
    -- copy overheard on the channel or in the group is the fan-out of a client before
    -- 2.0.2 (see tasksFor): every hearer passed it on, one whisper each to the target
    -- and one copy to each bridge of the other faction.
    if relayable and not addressed and transport ~= "WHISPER" and transport ~= "BNET" then
        -- (Not sealed: the same packet may still reach us point to point, as the next
        -- hop of an older sender's Battle.net copy.)
        relayable = false
        self.stats.addressedNotPassed = (self.stats.addressedNotPassed or 0) + 1
    elseif not relayable and not addressed then
        self.stats.catchupNotRelayed = (self.stats.catchupNotRelayed or 0) + 1
        -- Never relayed: seal it so duplicate copies are not decoded again.
        remember(seen, seenOrder, key, seal, SEEN_RING)
    end
    -- K et EK ne sont jamais retransmis : un avis de mort d'un ancien client ne doit
    -- plus inonder le relais a travers nous (il reste livre localement).
    if p.kind == "ZR" then self:NoteRelease(p) end
    -- 2.5.0: a capture in progress between the factions (CrossHands).
    if relayable and p.target == "*" and (p.kind == "ZS" or p.kind == "ZR" or p.kind == "FK" or p.kind == "C" or p.kind == "TV" or p.kind == "BC") and #p.path > 1 then
        self:CrossHands(p, transport, bnetID, me, retryForward)
    end
    -- 2.12.1: a capture of the other side that came with all its hands used stopped here: only this
    -- player showed it. Told again as map news (once, if our map holds it: Sync:NoteMapNews).
    if relayable and not retryForward and transport == "BNET" and p.target == "*" and #p.path >= MAX_PATH
        and (p.kind == "C" or (p.kind == "ZS" and isTerminal(p))) and sync.NoteMapNews then
        pcall(sync.NoteMapNews, sync, p.payload:match("^([^:]+)"), nil, true)
    end
    -- 2.12.1: a group of both factions: a capture of our side is said there under its author's name and
    -- ours, whatever hands it took to reach us. With all four spent it was not said there at all, with
    -- three the other side heard it and could tell nobody. Held as any group copy: one of us says it.
    local mixedCopy
    if relayable and not retryForward and p.target == "*" and (p.kind == "C" or p.kind == "ZS" or p.kind == "ZR")
        and transport ~= "RAID" and transport ~= "PARTY" and sync.GroupHoldsEnemy and sync:GroupHoldsEnemy()
        and not (addon.LayerJumper and addon.LayerJumper.IsHopGroup and addon.LayerJumper:IsHopGroup()) then
        local copyPath = { origin }
        if type(me) == "string" and not same(origin, me) then copyPath[2] = me end
        mixedCopy = { region = p.region, id = p.id, at = p.at, target = "*", path = copyPath, kind = p.kind, payload = p.payload }
        if holdForward("G:" .. key, mixedCopy, "group", transport) then
            self.stats.groupCopiesHeld = (self.stats.groupCopiesHeld or 0) + 1
        else
            -- (Hold table full: said at once.)
            mixedCopy.groupOnly, mixedCopy.skipChannel, mixedCopy.heardOn = true, true, transport
            if self:Queue(mixedCopy) ~= true then mixedCopy = nil end
        end
    end
    if relayable and p.kind ~= "K" and p.kind ~= "EK" and forwardPresence and #p.path < MAX_PATH
        and (p.target == "*" or not addressed) then
        p.path[#p.path + 1] = me
        p.heardOn = transport
        -- A copy heard on the channel was heard by our group mates too (same realm,
        -- same faction): in a 40-man raid every hearer re-sent it to the raid.
        -- 2.2.2: and a whispered copy (the chain whispers most of the list, a raid with it):
        -- every holder re-sent it to the raid. Its group copy is held below, as the channel's.
        p.skipGroup = transport == "RAID" or transport == "PARTY" or transport == "CHANNEL"
            or transport == "GUILD" or transport == "WHISPER"
        -- 2.1.1: what the guild has heard is never said there again.
        p.skipGuild = transport == "GUILD"
        -- Whoever gave us a group copy either put it on the channel or got it from
        -- there. Only a gateway we never hear on our channel (another realm) needs it.
        local heardAt = (transport == "RAID" or transport == "PARTY") and channelHeard[sender:lower()] or nil
        p.skipChannel = transport == "CHANNEL"
            or (heardAt ~= nil and GetTime() - heardAt <= 300)

        -- The same routine outpost state (held/neutral, identical payload from any
        -- origin) already relayed within 10 min is handled, not queued again; the
        -- same site's progress within 15 s likewise (see OP_PROGRESS_FORWARD_SEC).
        -- Channel receivers trust OP from any origin, so the origin is not part of
        -- the key.
        local routineKey, routineWindow
        if p.kind == "OP" and p.target == "*" then
            if not isUrgent(p) then
                routineKey, routineWindow = "OP|" .. p.payload, ROUTINE_FORWARD_SEC
                local claimed, stamped = p.payload:match(
                    "^v%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([^:]*):[^:]*:([^:]*)")
                local changedAt = math.max(tonumber(claimed) or 0, tonumber(stamped) or 0)
                if changedAt > 0 and (tonumber(p.at) or 0) - changedAt < ROUTINE_FRESH_AGE then
                    routineWindow = ROUTINE_FRESH_FORWARD_SEC
                end
            else
                local site, guild, fac = p.payload:match("^v%d+:([^:]*):[^:]*:[^:]*:([^:]*):([^:]*)")
                if site then
                    routineKey = "OPP|" .. site .. "|" .. guild:lower() .. "|" .. fac
                    routineWindow = OP_PROGRESS_FORWARD_SEC
                end
            end
        end
        local routineBook, routineOrder, routineMax = routineForwarded, routineForwardedOrder, 250
        if not routineKey and (p.kind == "AC" or p.kind == "LW") and p.target == "*" then
            local ts, capturer, place = p.payload:match("^1:[^:]*:(%d+):[^:]*:([^:]*):([^:]*)")
            if ts then
                routineKey, routineWindow = p.kind .. "|" .. ts .. "|" .. capturer:lower(), ARENA.ROUTED_SEC
                -- (One witness may name two places within one second.)
                if p.kind == "LW" then routineKey = routineKey .. "|" .. place end
                routineBook, routineOrder, routineMax = ARENA.routed, ARENA.routedOrder, 64
                p.arenaRouted = routineKey
            end
        end
        -- Remembered at admission, even if that copy is later evicted: under
        -- saturation, re-admitting each duplicate only churned the queue (1.2.4 test).
        local routineAt = routineKey and routineBook[routineKey]
        if routineAt and GetTime() - routineAt < routineWindow then
            forwarded = true
            if routineWindow == OP_PROGRESS_FORWARD_SEC then
                self.stats.progressForwardSkipped = (self.stats.progressForwardSkipped or 0) + 1
            else
                self.stats.routineForwardSkipped = (self.stats.routineForwardSkipped or 0) + 1
            end
        -- 2.5.5: a fight bracket relayed for somebody else, past the share of the brackets
        -- (FK_SHARE_RATE) or past its neighbour's count (FK_GATEWAY_MAX): handled, not passed on.
        -- (Left as "not forwarded": a later copy of this packet is weighed again, below.)
        elseif p.kind == "FK" and p.target == "*"
            and self:FightShareSpent(p.crossFrom ~= nil and 2 or 1, sender) then
            self.stats.fightShareSkipped = (self.stats.fightShareSkipped or 0) + 1
        -- (2.1.1: a guild mate's copy too, for a client whose channel does work: it bridges.)
        -- (2.3.0: and a whispered one, the chain of a player whose channel is refused: every contact
        -- it was whispered to put it on its working channel at once, a capture with the priority token.)
        elseif (transport == "BNET" or transport == "GUILD" or transport == "WHISPER") and p.target == "*"
            and p.kind ~= "NH" and p.kind ~= "SH" and not p.skipChannel and not isArena(p)
            and holdForward(key, p, "bridge") then
            forwarded = true
            self.stats.bridgeForwardsHeld = (self.stats.bridgeForwardsHeld or 0) + 1
            if routineKey then
                remember(routineBook, routineOrder, routineKey, GetTime(), routineMax)
            end
        else
            forwarded = self:Queue(p) == true
            -- (An arena capture handled with nothing queued, no whisper allowed yet, is not "relayed
            -- already": the capturer's next repeat may still go.)
            if forwarded and routineKey and (not p.arenaRouted or p.arenaQueued) then
                remember(routineBook, routineOrder, routineKey, GetTime(), routineMax)
            end
        end
        if p.target == "*" then
            if forwarded then
                forwardRetry[key] = nil
            elseif not retryForward and not isArena(p) then
                -- (Never the arena's: it has its own catch-up, and this ring is the others' retries.)
                remember(forwardRetry, forwardRetryOrder, key, GetTime(), 250)
            end
        end
        -- Group mates without the channel still need a copy: one held group-only
        -- copy per hearer, dropped as soon as a mate's copy is heard in the group.
        if (transport == "CHANNEL" or transport == "GUILD" or transport == "WHISPER") and p.target == "*" and p.kind ~= "NH"
            and p.kind ~= "SH" and IsInGroup() and not retryForward and not mixedCopy
            and not (Overlord.LayerJumper and Overlord.LayerJumper.IsHopGroup and Overlord.LayerJumper:IsHopGroup())
            and (not sync.GroupCarries or sync:GroupCarries(p.kind, p.payload)) then
            if holdForward("G:" .. key, p, "group", transport) then
                self.stats.groupCopiesHeld = (self.stats.groupCopiesHeld or 0) + 1
            -- Hold table full (a crowd): only terminal events and siege starts still
            -- get an immediate group copy. Re-sending every routine packet from all 40 raid members
            -- was the amplifier the hold removes; mates without the channel catch
            -- routine state up through the periodic map request.
            elseif (not ((tonumber((net.BridgeChannelHold or {})[2]) or 0) > 0)
                    or isTerminal(p) or isOwnSiegeStart(p))
                and self:Queue({ region = p.region, id = p.id, at = p.at, target = p.target, path = p.path,
                    kind = p.kind, payload = p.payload, groupOnly = true, skipChannel = true,
                    heardOn = transport }) == true then
                self.stats.groupCopiesSent = (self.stats.groupCopiesSent or 0) + 1
            end
        end
        if forwarded then
            if pendingForward then remember(seen, seenOrder, key, seal, SEEN_RING) end
            if p.kind == "NH" then
                remember(nhForwarded, nhForwardedOrder, origin:lower(), p.at, PLAYER_RING)
            elseif p.kind == "SH" then
                remember(shForwarded, shForwardedOrder, origin:lower(), p.at, PLAYER_RING)
            end
        end
    end
    if pendingForward and not forwarded then
        if #p.path >= MAX_PATH then
            self.stats.forwardPathExhausted = (self.stats.forwardPathExhausted or 0) + 1
        end
        return false
    end
    return true
end
-- (taken: Receive has checked the last hop, and may have added us to the path.)
function net:NoteGuildCopy(p, sender, taken)
    local guildLane = addon.GuildLane
    if p and guildLane and p.target == "*" and (taken or same(p.path[#p.path], sender)) then
        guildLane:NoteHeardPacket(p, not same(p.path[1], sender))
    end
end
function net:ReceiveFragment(payload, sender, transport, bnetID)
    if not active() or type(payload) ~= "string" or #payload > 252 then return false end
    if transport == "BNET" then noteBNetHeard(bnetID) end
    local id, part, count, chunk = strsplit(":", payload, 4)
    part, count = tonumber(part), tonumber(count)
    local name = canonical(sender)
    if not name or not id or #id > 64 or not id:match("^[%w%-]+$") or not chunk
        or #chunk > FRAGMENT_RECEIVE_MAX or not part or not count or count < 1 or count > MAX_FRAGMENTS
        or part < 1 or part > count or part ~= math.floor(part) or count ~= math.floor(count) then return false end
    local nameKey = name:lower()
    if transport == "CHANNEL" then
        remember(channelHeard, channelHeardOrder, nameKey, GetTime(), PLAYER_RING)
    end
    local wire
    if count == 1 then
        -- Most packets fit one fragment: no assembly. They used to take a slot of
        -- the 64-entry assembly ring each, and on a busy channel evicted the
        -- multi-fragment packets still waiting for their next piece (a capture's
        -- second fragment comes >= 1.25 s later at the channel's pace).
        wire = chunk
    else
        local key = nameKey .. ":" .. id
        local a = assemblies[key]
        if not a or GetTime() - a.at > TTL
            or GetTime() - (a.lastAt or a.at) > ASSEMBLY_IDLE_TIMEOUT then
            a = { at = GetTime(), lastAt = GetTime(), count = count, got = 0, bytes = 0, chunks = {} }
            -- Only multi-fragment packets live here (singles skip it): 1,000 pending
            -- packets cover tens of seconds of a launch channel. Each holds at most
            -- MAX_PACKET bytes (below), so a flooder cannot pin more than ~3.6 MB.
            remember(assemblies, assemblyOrder, key, a, 1000)
        end
        if a.count ~= count then return false end
        if a.chunks[part] and a.chunks[part] ~= chunk then return false end
        if not a.chunks[part] then
            if a.bytes + #chunk > MAX_PACKET then return false end
            a.chunks[part] = chunk
            a.got = a.got + 1
            a.bytes = a.bytes + #chunk
            a.lastAt = GetTime()
        end
        if a.got ~= count then return true end
        wire = table.concat(a.chunks)
    end
    noteHeardCopy(wire, transport)
    -- Every later duplicate fragment of a completed packet lands here again.
    -- Let refused broadcast forwards reach Receive's retry-only path as well.
    local wasSeen = alreadySeen(wire, name)
    if wasSeen and not forwardRetryKey(wire) then
        -- 2.1.1: said in the guild, even if we already had it: nothing left to say there.
        if transport == "GUILD" then self:NoteGuildCopy(decode(wire), name) end
        return false
    end
    local p = decode(wire)
    if not p or p.id ~= id then return false end
    local taken = self:Receive(wire, name, transport, bnetID, p, wasSeen)
    -- 2.1.1: only a copy the relay took counts as said.
    if taken and transport == "GUILD" then self:NoteGuildCopy(p, name, true) end
    return taken
end
-- Same-faction peers reachable by a plain whisper: heard directly (hops == 1) and
-- recently, on a transport that is same-faction by construction (channel, group,
-- whisper) or with a known same-faction character (Battle.net friend). Whispers
-- never cross factions, and a peer routed through a bridge is not one hop away.
local LOCAL_PEER_FRESH = 200
function net:GetLocalPeers(exclude)
    local now, mine, out = GetTime(), addon.PlayerFaction, {}
    for key, row in pairs(self.peers) do
        if now - row.at <= LOCAL_PEER_FRESH and tonumber(row.hops) == 1 and not row.directory
            and not (exclude and exclude[key]) then
            local t = row.transport
            local direct = t == "CHANNEL" or t == "WHISPER" or t == "RAID" or t == "PARTY" or t == "GUILD"
            local faction = sync.GetBetaPeerFaction and sync:GetBetaPeerFaction(row.name)
            if ((faction ~= nil and faction == mine) or (faction == nil and direct))
                and not (sync.SenderIsInOurGroup and sync:SenderIsInOurGroup(row.name)) then
                out[#out + 1] = row.name
            end
        end
    end
    return out
end
-- Live-score bridge. An opposite-faction player's live total (K) only reaches that
-- player's own Battle.net friends: a relayed K is never credited, and channel and
-- group copies stay on the other faction. The friend that accepted the owner's own
-- K (hop 0, sender == subject) re-emits that same total as a plain LK row, a form
-- every client since 1.1.0 accepts for a subject it already knows, to a few
-- same-faction peers. Bounded: one row per subject per 60 s (newest total wins), at
-- most 6 rows/min for the whole client, 3 peers per row (least recently served
-- first). Only totals accepted from the owner's own K are passed on, only when they
-- grew here, and never a jump larger than 30 kills plus one per second since the
-- last total this client vouched for.
local BRIDGE_LK_SUBJECT_GAP, BRIDGE_LK_PER_MIN, BRIDGE_LK_FANOUT = 60, 6, 3
local BRIDGE_LK_ALLOWANCE, BRIDGE_LK_MAX_ROWS = 30, 250
-- bridgeLK: enemy totals passed on to our own faction (channel, whispers as fallback).
-- bridgeOut (1.3.2): our own faction's totals, heard from their owners, passed on to
-- our opposite-faction Battle.net friends, whose clients then put them on their
-- channel. Same bounds for both: one row per subject per 60 s, 6 rows/min, 3 targets.
local bridgeLK = { rows = {}, order = {}, queue = {}, sent = {}, peerAt = {}, peerOrder = {} }
local bridgeOut = { rows = {}, order = {}, queue = {}, sent = {}, outbound = true }
-- Random wait before a channel copy (seconds); tests may set { 0, 0 }.
net.BridgeChannelHold = { 2, 15 }
-- Bridge election (2026-10-02). Every client that receives an enemy total over
-- Battle.net is a channel bridge for it. With hundreds of them, the 2-15 s hold and
-- the "already on the channel" cancel still let dozens of copies through (those sent
-- in the same second). Each client counts the channel copies of every enemy total
-- and adapts the share of subjects it posts first: copies ~ bridges x share, so
-- share x TARGET / copies brings them back to about TARGET. Which subjects a client
-- keeps is a hash of (client, subject): each client decides alone, no message.
-- With few bridges the share stays 1, today's behaviour. A client not elected for a
-- subject keeps its copy as a fallback 20-60 s later (spread by the same hash),
-- cancelled as soon as another copy is heard: a total can be late, never lost.
local ELECTION_TARGET, ELECTION_MIN_SHARE = 3, 0.005
local ELECTION_FALLBACK_MIN, ELECTION_FALLBACK_SPAN = 20, 40
local bridgeCopies, bridgeCopiesOrder = {}, {}
bridgeLK.share = 1
local function electionRoll(salt, subjectKey)
    local me = sync.GetPlayerFullName and sync:GetPlayerFullName() or ""
    return hashFrac(salt .. "|" .. tostring(me or ""):lower() .. "|" .. subjectKey)
end
-- One more channel copy of an enemy total (heard, or our own post). When a newer
-- total of the same subject shows up, the previous one is complete: its copies,
-- divided by the share in force when it started, estimate how many bridges carry
-- this subject. That estimate is smoothed and the share set to TARGET / bridges.
-- (Scaling the share by each sample instead compounded stale samples and swung it
-- from 1 to the floor and back.) A total seen once or not at all means bridges are
-- scarce: the estimate shrinks and the share grows back toward 1.
bridgeLK.bridges = ELECTION_TARGET
local function noteBridgeCopy(name, total, sender)
    local key, now = name:lower(), math.floor(tonumber(total) or 0)
    local who = type(sender) == "string" and sender:lower() or "?"
    local record = bridgeCopies[key]
    if record and record.total == now then
        -- One copy per sender: a single channel member repeating a row cannot
        -- push everyone's share down.
        if not record.senders[who] then
            record.senders[who] = true
            record.count = record.count + 1
        end
        return
    end
    -- A lower total is an old copy heard late, unless the record itself is old:
    -- after the weekly reset totals restart near 0 and last week's records must
    -- not freeze the estimate for the rest of the session.
    if record and now < record.total and GetTime() - (record.at or 0) < 120 then return end
    if record and now < record.total then record = nil end
    if record then
        local estimate = bridgeLK.bridges or ELECTION_TARGET
        if record.count <= 1 then
            estimate = math.max(ELECTION_TARGET, estimate * 0.6)
        else
            local sample = record.count / math.max(ELECTION_MIN_SHARE, record.share or 1)
            estimate = estimate * 0.7 + sample * 0.3
        end
        bridgeLK.bridges = estimate
        -- Dead zone: up to twice the target the share stays exactly 1, so a stray
        -- burst of copies never changes the behaviour of small groups of bridges.
        if estimate <= 2 * ELECTION_TARGET then
            bridgeLK.share = 1
        else
            bridgeLK.share = math.max(ELECTION_MIN_SHARE, math.min(1, ELECTION_TARGET / estimate))
        end
    end
    -- 1024 subjects (was 256): a crowd of active enemies evicted records before
    -- their next total and froze the estimate exactly where it is needed.
    remember(bridgeCopies, bridgeCopiesOrder, key,
        { total = now, count = 1, share = bridgeLK.share or 1, senders = { [who] = true },
            at = GetTime() }, 1000)
end
function net:GetBridgeShare() return bridgeLK.share or 1 end
local bridgeFlush
function net:EmitBridgeLK(row, payload)
    local now = GetTime()
    local reached = 0
    -- 1.3.2: one copy on our faction channel reaches every same-faction player
    -- there. The three whispers below date from 1.2.0, when Blizzard refused most
    -- channel traffic; they stay the fallback when the channel is unavailable or
    -- its send budget is spent.
    local onChannel, why = false, nil
    if sync.SendBridgeLKToChannel then onChannel, why = sync:SendBridgeLKToChannel(payload) end
    if onChannel then
        -- Group members on our channel heard it there: no second copy.
        self.stats.bridgeLK = (self.stats.bridgeLK or 0) + 1
        self.stats.bridgeLKChannel = (self.stats.bridgeLKChannel or 0) + 1
        -- Our own copy counts too: we never receive our own channel line back.
        if row and row.name and row.pendingTotal then
            noteBridgeCopy(row.name, row.pendingTotal, sync.GetPlayerFullName and sync:GetPlayerFullName())
        end
        return true
    end
    -- Channel only busy: retry shortly (the flush waits 5 s); whisper only when the
    -- channel is unavailable (not joined, instance).
    if why == "wait" then return false end
    -- One neighbour list per flush (bridgeFlush sets flushPeers to false, then clears it):
    -- every queued row walked the whole peer table and sorted it, tens of rows in one frame
    -- when nobody could be reached. Same peers, the subject itself left out as before.
    local memo = bridgeLK.flushPeers
    if not memo then
        local names = self:GetLocalPeers()
        local keys = {}
        for i = 1, #names do keys[i] = names[i]:lower() end
        memo = { names = names, keys = keys }
        if bridgeLK.flushPeers == false then bridgeLK.flushPeers = memo end
    end
    -- Spread the load: the BRIDGE_LK_FANOUT peers served longest ago, at random among equals
    -- (what the shuffle before the sort gave), without sorting the whole list.
    local candidates, pickAt, pickRoll, peerAt = {}, {}, {}, bridgeLK.peerAt
    for i = 1, #memo.names do
        local key = memo.keys[i]
        if key ~= row.key then
            local at, roll = peerAt[key] or -1, math.random()
            local slot = #candidates + 1
            while slot > 1 and (at < pickAt[slot - 1]
                or (at == pickAt[slot - 1] and roll < pickRoll[slot - 1])) do
                slot = slot - 1
            end
            if slot <= BRIDGE_LK_FANOUT then
                table.insert(candidates, slot, memo.names[i])
                table.insert(pickAt, slot, at)
                table.insert(pickRoll, slot, roll)
                if #candidates > BRIDGE_LK_FANOUT then
                    candidates[#candidates] = nil
                    pickAt[#pickAt] = nil
                    pickRoll[#pickRoll] = nil
                end
            end
        end
    end
    for i = 1, #candidates do
        local name = candidates[i]
        if sync:SendWhisper("LK", payload, name, true) then
            remember(bridgeLK.peerAt, bridgeLK.peerOrder, name:lower(), now, 250)
            bridgeLK.peerAt[name:lower()] = now
            reached = reached + 1
        end
    end
    if IsInGroup() and sync:SendToGroup("LK", payload) then reached = reached + 1 end
    self.stats.bridgeLK = (self.stats.bridgeLK or 0) + (reached > 0 and 1 or 0)
    return reached > 0
end
-- Opposite-faction Battle.net friends (game account ids), from the cached list:
-- the live bridges first (see bnetAlive), then the others in list order.
local function enemyBNetFriends()
    local out, quiet, mine = {}, {}, addon.PlayerFaction
    local targets = sync.GetBetaBNetTargets and sync:GetBetaBNetTargets() or {}
    for _, id in ipairs(targets) do
        local faction = sync.GetBetaBNetTargetInfo and sync:GetBetaBNetTargetInfo(id)
        if (faction == "Alliance" or faction == "Horde") and faction ~= mine then
            if bnetAlive(id) then out[#out + 1] = id else quiet[#quiet + 1] = id end
        end
    end
    for _, id in ipairs(quiet) do out[#out + 1] = id end
    return out
end
-- Live friends only (heard under Overlord within BNET_ALIVE_SEC): a friend without
-- the addon, on another ruleset or in an instance drops the row.
function net:EmitBridgeOut(row, payload)
    local reached, tried = 0, 0
    for _, id in ipairs(enemyBNetFriends()) do
        if tried >= BRIDGE_LK_FANOUT or not bnetAlive(id) then break end
        tried = tried + 1
        if sync.SendToBNet and sync:SendToBNet(id, "LK", payload) then reached = reached + 1 end
    end
    self.stats.bridgeOut = (self.stats.bridgeOut or 0) + (reached > 0 and 1 or 0)
    return reached > 0
end
-- One timer chain at most per bridge: only its own firing clears `armed`. Direct
-- calls from a new row flush what is ready now and never start a second chain.
bridgeFlush = function(state)
    local now, sent, wait, keep = GetTime(), state.sent, math.huge, {}
    while sent[1] and now - sent[1] >= 60 do table.remove(sent, 1) end
    bridgeLK.flushPeers = false -- one neighbour list per flush (EmitBridgeLK)
    for _, key in ipairs(state.queue) do
        local row = state.rows[key]
        if row and row.pending and now - row.pendingAt <= 300 then
            local ready = (row.sentAt or -math.huge) + BRIDGE_LK_SUBJECT_GAP
            if not active() then
                wait = math.min(wait, 10)
                keep[#keep + 1] = key
            elseif row.holdUntil and now < row.holdUntil then
                wait = math.min(wait, row.holdUntil - now)
                keep[#keep + 1] = key
            elseif now < ready then
                wait = math.min(wait, ready - now)
                keep[#keep + 1] = key
            elseif #sent >= BRIDGE_LK_PER_MIN then
                wait = math.min(wait, sent[1] + 60 - now)
                keep[#keep + 1] = key
            else
                local payload, emitted = row.pending, false
                -- An unexpected error on one row must not block the rows behind it.
                local ok, result = pcall(state.outbound and net.EmitBridgeOut or net.EmitBridgeLK,
                    net, row, payload)
                emitted = ok and result == true
                if emitted then
                    row.pending, row.sentAt = nil, now
                    sent[#sent + 1] = now
                else
                    -- nobody to tell right now, or the channel is busy: try again
                    -- shortly, with a fresh random hold for channel copies so the
                    -- bridges that were all busy do not retry in the same second.
                    if not state.outbound then
                        local hold = net.BridgeChannelHold or {}
                        local hi = math.floor(tonumber(hold[2]) or 0)
                        if hi > 0 then row.holdUntil = now + 2 + math.random() * math.max(0, math.min(6, hi) - 2) end
                    end
                    wait = math.min(wait, 5)
                    keep[#keep + 1] = key
                end
            end
        elseif row then
            row.pending = nil
        end
    end
    bridgeLK.flushPeers = nil
    state.queue = keep
    -- One live timer per bridge, moved earlier when a nearer row arrives: a stale
    -- 30 s timer let rows wait for the next kill, heard in the same second by
    -- every bridge. Superseded timers see a newer token and do nothing.
    if #keep > 0 then
        local due = now + math.max(1, math.min(30, wait))
        if not state.armed or due < (state.due or math.huge) - 0.5 then
            local token = (state.token or 0) + 1
            state.armed, state.due, state.token = true, due, token
            C_Timer.After(due - now, function()
                if state.token ~= token then return end
                state.armed, state.due = false, nil
                bridgeFlush(state)
            end)
        end
    end
end
local function queueBridgeRow(state, name, faction, total, before, class, locale, epoch, bucketToken, levelToken)
    total, before = math.floor(tonumber(total) or 0), math.floor(tonumber(before) or 0)
    epoch = math.floor(tonumber(epoch) or 0)
    levelToken, bucketToken, class, locale = tostring(levelToken or ""), tostring(bucketToken or ""),
        tostring(class or ""), tostring(locale or "")
    -- A subject this client did not know before, or a total that did not grow, is
    -- not news: peers only accept rows for subjects they know anyway.
    if before <= 0 or total <= before or epoch <= 0 then return false end
    if not levelToken:match("^%d+$") or not bucketToken:match("^B%d+$")
        or class:find(":", 1, true) or locale:find(":", 1, true) or name:find(":", 1, true) then return false end
    local now, key = GetTime(), name:lower()
    local row = state.rows[key]
    if not row then
        -- First contact: vouch for what this client already held (assumed at most 5
        -- minutes old). Created before the check so that a refused jump is remembered.
        remember(state.rows, state.order, key,
            { key = key, name = name, trusted = before, trustedAt = now - 300 }, BRIDGE_LK_MAX_ROWS)
        row = state.rows[key]
    end
    -- Plausibility against the last total this client vouched for (not against what
    -- it merely accepted): a jump refused here stays refused on the next row, so a
    -- forged total cannot be walked through in two steps.
    if total - row.trusted > BRIDGE_LK_ALLOWANCE + (now - row.trustedAt) then return false end
    local payload = table.concat({ name, tostring(total), class, faction, tostring(epoch), locale,
        "", "0", bucketToken, levelToken }, ":")
    if #payload > 250 then return false end
    -- 2.12.0: his honorable kills on the front of the day, when known (KillBar.lua).
    local dayKills = Overlord.KillBar and Overlord.KillBar:TokenFor(name, faction, total)
    if dayKills and #payload + 5 <= 250 then payload = payload .. ":" .. dayKills end
    row.name, row.trusted, row.trustedAt = name, total, now
    if not row.pending then
        state.queue[#state.queue + 1] = key
        -- Channel copies wait 2-15 s at random: every bridge hears the same kill at
        -- the same moment, so without it they all sent before hearing each other
        -- and the coverage rule (NoteChannelBridgeRow) never applied.
        local hold = net.BridgeChannelHold or {}
        local lo, hi = math.floor(tonumber(hold[1]) or 0), math.floor(tonumber(hold[2]) or 0)
        -- Counted from when the row may leave (60 s per subject): bridges that all sent
        -- or all heard the previous copy at the same moment stay spread out.
        if not state.outbound and hi > 0 then
            local from = math.max(now, (row.sentAt or -math.huge) + BRIDGE_LK_SUBJECT_GAP)
            local share = state.share or 1
            if share < 1 and electionRoll("E", key) >= share then
                -- Not elected for this subject: fallback copy only (see election).
                row.holdUntil = from + ELECTION_FALLBACK_MIN
                    + electionRoll("F", key) * ELECTION_FALLBACK_SPAN
                net.stats.bridgeLKDeferred = (net.stats.bridgeLKDeferred or 0) + 1
            else
                row.holdUntil = from + math.max(0, lo) + math.random() * (hi - math.max(0, lo))
            end
        end
    end
    row.pending, row.pendingAt, row.pendingTotal = payload, now, total
    if #state.queue > 64 then
        -- Rows cancelled by a copy heard meanwhile still sit in the queue until the
        -- next flush: drop them first, before evicting a row that is still due.
        local live = {}
        for _, queued in ipairs(state.queue) do
            local r = state.rows[queued]
            if r and r.pending then live[#live + 1] = queued end
        end
        state.queue = live
    end
    if #state.queue > 64 then
        -- The dropped subject must be queueable again on its next accepted row.
        local dropped = state.rows[table.remove(state.queue, 1)]
        if dropped then dropped.pending = nil end
    end
    bridgeFlush(state)
    return true
end
-- Called by Sync:OnReceiveKill once an owner's own K was accepted (score raised).
function net:NoteOwnerKill(name, faction, total, before, class, locale, epoch, bucketToken, levelToken)
    if not active() or type(name) ~= "string" then return false end
    local c, mine = self.context, addon.PlayerFaction
    if (mine ~= "Alliance" and mine ~= "Horde") or (faction ~= "Alliance" and faction ~= "Horde") then
        return false
    end
    if faction == mine then
        -- 1.3.2: an own-faction owner heard first-hand; worth passing on only when
        -- this client has an opposite-faction Battle.net friend to tell.
        local t, b = tonumber(total) or 0, tonumber(before) or 0
        if b <= 0 or t <= b then return false end
        -- Every client of the faction hears the owner's total on the channel: with
        -- many bridges (see crossShare) only about CROSS_TARGET of them, chosen per
        -- subject by hash, pass it on. The owner's own K still reaches its own
        -- opposite-faction friends directly. (Checked before the friend scan.)
        local share = crossShare()
        if share < 1 then
            local me = sync.GetPlayerFullName and sync:GetPlayerFullName() or ""
            -- The electors of a subject change every 15 min: a subject whose few
            -- electors have no live bridge is not left out for good.
            local bucket = math.floor(serverNow() / 900)
            if hashFrac("O|" .. bucket .. "|" .. tostring(me):lower() .. "|" .. name:lower()) >= share then
                self.stats.bridgeOutElectedAway = (self.stats.bridgeOutElectedAway or 0) + 1
                return false
            end
        end
        if not self:HasLiveEnemyBridge() then return false end
        return queueBridgeRow(bridgeOut, name, faction, total, before, class, locale,
            epoch, bucketToken, levelToken)
    end
    -- Enemy owner: only a K that reached us over Battle.net from its owner (the
    -- friend link is what makes this client the bridge).
    if not c or c.transport ~= "BNET" or (tonumber(c.hops) or 0) ~= 0 then return false end
    self.stats.enemyFriendKills = (self.stats.enemyFriendKills or 0) + 1
    return queueBridgeRow(bridgeLK, name, faction, total, before, class, locale,
        epoch, bucketToken, levelToken)
end
-- 1.3.2: an enemy total that an opposite-faction Battle.net friend passed on (its
-- own channel heard it from the owner) and that raised our ranking: put it on our
-- channel. Rows heard on the channel never come back here, so there is no loop.
function net:NoteBridgedEnemyTotal(name, faction, total, before, class, locale, epoch, bucketToken, levelToken)
    if not active() or type(name) ~= "string" then return false end
    local mine = addon.PlayerFaction
    if (mine ~= "Alliance" and mine ~= "Horde") or (faction ~= "Alliance" and faction ~= "Horde")
        or faction == mine then return false end
    return queueBridgeRow(bridgeLK, name, faction, total, before, class, locale,
        epoch, bucketToken, levelToken)
end
-- 1.3.2: another bridge already put this total (or a newer one) on our channel:
-- drop our pending copy, so several bridges do not repeat the same row.
function net:NoteChannelBridgeRow(name, total, faction, sender)
    if type(name) ~= "string" then return false end
    -- Only enemy totals are bridge copies (own-faction LK on our channel is not).
    local mine = addon.PlayerFaction
    if (faction == "Alliance" or faction == "Horde") and faction ~= mine then
        noteBridgeCopy(name, total, sender)
    end
    local row = bridgeLK.rows[name:lower()]
    total = tonumber(total)
    if not (row and row.pending and total and total >= (row.pendingTotal or math.huge)) then return false end
    row.pending, row.sentAt = nil, GetTime()
    self.stats.bridgeLKCovered = (self.stats.bridgeLKCovered or 0) + 1
    return true
end
function net:ScheduleReturnPresence()
    if not enabled() or not self.started or self.returnPresencePending then return end
    self.returnPresencePending = true
    C_Timer.After(5 + math.random() * 10, function()
        net.returnPresencePending = nil
        if active() then net:Broadcast("NH", addon.Version) end
    end)
end
function net:Start()
    if not enabled() or self.started then return end
    self.started = true
    local function hello()
        if active() then net:Broadcast("NH", addon.Version) end
    end
    -- 2.0.8: the first hello waits for our channel while its join is still seating
    -- (2-40 s at login, SyncAux ChannelSeatStep): sent at 3 s it reached group and
    -- Battle.net only, and channel peers kept the newcomer out of their map exchange
    -- until the next one, 120 s later. Still one hello, never more.
    local tries = 0
    local function firstHello()
        tries = tries + 1
        if active() and sync.GetChannelId and not sync:GetChannelId() and sync._joinChannelAttemptPending and tries < 14 then
            C_Timer.After(3, firstHello)
            return
        end
        hello()
    end
    C_Timer.After(3, firstHello)
    self.ticker = C_Timer.NewTicker(NH_INTERVAL, hello)
    -- 2.2.0: the channel's member list, used while the channel does not carry.
    if addon.ChannelDirectory then addon.ChannelDirectory:Start() end
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["SyncRelay.lua"] = function() return { addon = addon, sync = sync, net = net, allowed = allowed, MAX_PACKET = MAX_PACKET, MAX_PATH = MAX_PATH, TTL = TTL, FRAGMENT_CHUNK = FRAGMENT_CHUNK, FRAGMENT_RECEIVE_MAX = FRAGMENT_RECEIVE_MAX, MAX_FRAGMENTS = MAX_FRAGMENTS, ASSEMBLY_IDLE_TIMEOUT = ASSEMBLY_IDLE_TIMEOUT, MAX_BRIDGE_FRIENDS = MAX_BRIDGE_FRIENDS, MAX_QUEUE = MAX_QUEUE, ROUTINE_FORWARD_SEC = ROUTINE_FORWARD_SEC, ROUTINE_FRESH_FORWARD_SEC = ROUTINE_FRESH_FORWARD_SEC, ROUTINE_FRESH_AGE = ROUTINE_FRESH_AGE, OP_PROGRESS_FORWARD_SEC = OP_PROGRESS_FORWARD_SEC, routineForwarded = routineForwarded, routineForwardedOrder = routineForwardedOrder, CATCHUP_QUEUE = CATCHUP_QUEUE, PAGED_QUEUE = PAGED_QUEUE, MAP_CATCHUP_EXTRA = MAP_CATCHUP_EXTRA, MAP_RELAY_BATCH = MAP_RELAY_BATCH, CATCHUP_RATE = CATCHUP_RATE, STATE_QUEUE = STATE_QUEUE, STATE_RATE = STATE_RATE, BULK_MAX_WAIT = BULK_MAX_WAIT, BULK_AGED_SERVE_INTERVAL = BULK_AGED_SERVE_INTERVAL, lastBulkAgedServeAt = lastBulkAgedServeAt, PRESENCE_RECLAIM_FLOOR = PRESENCE_RECLAIM_FLOOR, URGENT = URGENT, urgentLane = urgentLane, bulkLane = bulkLane, catchupLane = catchupLane, stateLane = stateLane, pendingPresence = pendingPresence, pumping = pumping, dedup = dedup, kindStatsCount = kindStatsCount, lostZaBatches = lostZaBatches, lostZaBatchCount = lostZaBatchCount, LOST_ZA_BATCH_SEC = LOST_ZA_BATCH_SEC, SEEN_RING = SEEN_RING, PLAYER_RING = PLAYER_RING, PEER_RING = PEER_RING, CAPABILITY_RING = CAPABILITY_RING, seen = seen, recent = recent, assemblies = assemblies, channelHeard = channelHeard } end
Overlord.MemoryParts["SyncRelay.lua#2"] = function() return { channelHeardOrder = channelHeardOrder, NH_FORWARD_SEC = NH_FORWARD_SEC, NH_INTERVAL = NH_INTERVAL, nhForwarded = nhForwarded, nhForwardedOrder = nhForwardedOrder, SH_FORWARD_SEC = SH_FORWARD_SEC, shForwarded = shForwarded, shForwardedOrder = shForwardedOrder, NH_RELAY_SLOTS = NH_RELAY_SLOTS, PRESENCE_PROBES = PRESENCE_PROBES, pagedCapabilities = pagedCapabilities, pagedCapabilityOrder = pagedCapabilityOrder, seenOrder = seenOrder, recentOrder = recentOrder, assemblyOrder = assemblyOrder, peerOrder = peerOrder, forwardRetry = forwardRetry, forwardRetryOrder = forwardRetryOrder, serial = serial, session = session, mapStampCache = mapStampCache, BNET_ALIVE_SEC = BNET_ALIVE_SEC, bnetHeard = bnetHeard, bnetHeardCount = bnetHeardCount, CROSS_FULL_BRIDGES = CROSS_FULL_BRIDGES, CROSS_TARGET = CROSS_TARGET, CROSS_MIN_SHARE = CROSS_MIN_SHARE, CROSS_ELECTED_KINDS = CROSS_ELECTED_KINDS, sameFactionBridges = sameFactionBridges, sameFactionBridgesOrder = sameFactionBridgesOrder, loadedAt = loadedAt, bridgeCountCache = bridgeCountCache, heldForwards = heldForwards, heldCount = heldCount, HELD_FORWARD_MAX = HELD_FORWARD_MAX, sealer = sealer, CATCHUP_KINDS = CATCHUP_KINDS, DIRECT_PEER_SAMPLE = DIRECT_PEER_SAMPLE, directCountCache = directCountCache, pump = pump, tokens = tokens, budgetAt = budgetAt, catchupCredit = catchupCredit, catchupAt = catchupAt, stateCredit = stateCredit, stateAt = stateAt, mapServiceRun = mapServiceRun, mapControlCooldown = mapControlCooldown, pagedServiceRun = pagedServiceRun, DEDUP_KINDS = DEDUP_KINDS, COVER_TTL = COVER_TTL } end
Overlord.MemoryParts["SyncRelay.lua#3"] = function() return { COVER_PENDING = COVER_PENDING, COVER_RECORDS = COVER_RECORDS, COVER_COPIES = COVER_COPIES, LOCAL_PEER_FRESH = LOCAL_PEER_FRESH, BRIDGE_LK_SUBJECT_GAP = BRIDGE_LK_SUBJECT_GAP, BRIDGE_LK_PER_MIN = BRIDGE_LK_PER_MIN, BRIDGE_LK_FANOUT = BRIDGE_LK_FANOUT, BRIDGE_LK_ALLOWANCE = BRIDGE_LK_ALLOWANCE, BRIDGE_LK_MAX_ROWS = BRIDGE_LK_MAX_ROWS, bridgeLK = bridgeLK, bridgeOut = bridgeOut, ELECTION_TARGET = ELECTION_TARGET, ELECTION_MIN_SHARE = ELECTION_MIN_SHARE, ELECTION_FALLBACK_MIN = ELECTION_FALLBACK_MIN, ELECTION_FALLBACK_SPAN = ELECTION_FALLBACK_SPAN, bridgeCopies = bridgeCopies, bridgeCopiesOrder = bridgeCopiesOrder, bridgeFlush = bridgeFlush } end
