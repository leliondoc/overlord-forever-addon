-- Catch-up shared by the small side boards (city leaders slain: CityBosses.lua; all-time honorable
-- kills: LifetimeBoard.lua). One direct neighbour is asked at a time, with the checksum of what we
-- hold; it answers with its rows, newest first, and the walk stops as soon as a page teaches
-- nothing. Both kinds go out as the Gurubashi Arena's packets do (SyncRelay ARENA): only when
-- nothing else waits, the first a full queue gives up, never on the channel nor in the group.
--   SQ  1:<board>:<pool>:<period>:<count>:<sum>:<page>:<own>    an ask; own: the asker's own row
--   SL  1:<board>:<pool>:<period>:<page>:<pages>:<count>:<sum>:<rows>   its answer, rows joined by "="
-- A client before 2.9.0 knows neither kind: it drops them unread, and answers nothing.
--
-- A board: { id, PAGE_ROWS, PAGES_MAX, period() -> number, digest() -> count, sum, page(n) -> rows,
--   pages, take(entry) -> true when it taught something, own() -> the row an ask carries or nil,
--   takeOwn(entry, sender), changed() }.
-- Or, for a board of thousands of rows (LifetimeBoard.lua), its own question and answer inside the
-- same two packets, one at a time, SQ 1:<board>:<pool>:<question> and SL 1:<board>:<pool>:<answer>:
--   { id, exchange = true, ask(peer) -> text or nil, answer(text, asker) -> text or nil,
--     receive(text, peer) -> seconds to the next ask, true when he holds just what we hold,
--     sent(peer), once the question has really left }.
Overlord = Overlord or {}
local SB = Overlord.SideBoards or {}
Overlord.SideBoards = SB

SB.FIRST_DELAY = 120
SB.TICK = 30
SB.EVERY = 600
-- A window just opened asks again when the last round is older than this.
SB.OPEN_GAP = 120
SB.RETRY_GAP = 120
-- (A full answer takes some 12 s to leave the quiet queue, 25 when two neighbours ask at once: at 20 s
-- it came for nothing, and a healthy neighbour was left out.)
SB.ASK_TIMEOUT = 60
SB.ASK_TRIES = 3
SB.ANSWER_PER_ASKER_SEC = 20
-- (The quiet queue sends 150 bytes a second: what it cannot send in a minute is not promised.)
SB.ANSWERS_PER_MIN = 12
SB.ANSWER_BYTES_PER_MIN = 6000
-- (And that much more for the paged boards alone: a board of thousands of rows never uses up their share.)
SB.PAGED_ANSWERS, SB.PAGED_BYTES = 3, 3000
-- A late answer is worth reading: it is not asked for again.
SB.LATE_SEC = 120
SB.PAGES_MAX = 15
-- Two boards that differ while the first page teaches nothing: what is missing is older. All the
-- pages are read then, once an hour at most and once per content of the neighbour's board.
SB.WALK_EVERY = 3600
SB.KNOWN_MAX = 200
SB.boards = {}
SB.order = {}
SB.stats = { asked = 0, answered = 0, silent = 0, refused = {} }

local function Now() return GetTime and GetTime() or 0 end

function SB.ServerNow()
    return math.floor((GetServerTime and GetServerTime()) or (time and time()) or 0)
end

function SB.Pool()
    local pool = Overlord.GetCurrentLeaderboardSavedVarsPool and Overlord:GetCurrentLeaderboardSavedVarsPool() or ""
    return type(pool) == "string" and pool or ""
end

function SB.Canonical(name)
    local sync = Overlord.Sync
    return type(name) == "string" and sync and sync.CanonicalForeverName and sync:CanonicalForeverName(name) or nil
end

function SB.FactionOf(code)
    if code == "A" then return "Alliance" end
    if code == "H" then return "Horde" end
    return nil
end

function SB.CodeOf(faction)
    return faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
end

-- A value the game lets an addon read (some are hidden from addons in fights).
function SB.Readable(value)
    return not SB.Hidden(value) and value ~= nil
end

-- A value the game gives but hides. (Asked before any comparison, nil included: that alone may be an error.)
function SB.Hidden(value)
    return (issecretvalue and issecretvalue(value)) or (canaccessvalue and not canaccessvalue(value)) or false
end

-- A whole number of a packet or of a save, nil for anything else ("nan" and "inf" are numbers too).
function SB.Int(value)
    value = tonumber(value)
    if not value or value ~= value or value < -2147483648 or value > 2147483647 then return nil end
    return math.floor(value)
end

-- Checksum of one row's text, for the boards' digests.
function SB.Hash(text, h)
    h = h or 7
    for i = 1, #text do h = (h * 31 + text:byte(i)) % 2147483629 end
    return h
end

function SB:Refused(why)
    self.stats.refused[why] = (self.stats.refused[why] or 0) + 1
    return false, why
end

function SB:Register(board)
    if not self.boards[board.id] then self.order[#self.order + 1] = board.id end
    self.boards[board.id] = board
end

-- The relay, when this client may use the network at all: not in an instance, not while the
-- realm type is still unsure (Core ActivateRulesetHold).
function SB.Net()
    if Overlord.InstanceSuspended or Overlord.RulesetHold or Overlord.RulesetMismatch then return nil end
    local net = Overlord.Relay
    if not net or not net.Send or (net.IsEnabled and not net:IsEnabled()) then return nil end
    return net
end

-- A packet heard from its own author, not passed on by somebody.
function SB.FirstHand()
    local net = Overlord.Relay
    local ctx = net and net.context
    return ctx ~= nil and tonumber(ctx.hops) == 0
end

local function SamePeriod(a, b)
    a, b = SB.Int(a) or -1, SB.Int(b) or -2
    if a == b then return true end
    return a > 0 and b > 0 and Overlord.CampaignEpochsMatch and Overlord:CampaignEpochsMatch(a, b) == true
end

-- Neighbours that speak these kinds (they asked or answered this session) are asked first: the
-- others are tried too, one time in three, or a new one would never be found.
-- (A board younger than the others keeps its own list: speaking of one is no proof of the other.)
function SB:NoteKnown(name, board)
    if board and board.since then
        board.known = board.known or {}
        if not board.known[name] then
            board.knownN = (board.knownN or 0) + 1
            if board.knownN > self.KNOWN_MAX then board.known, board.knownN = {}, 1 end
            board.known[name] = true
        end
    end
    self.known = self.known or {}
    if self.known[name] then return end
    self.knownN = (self.knownN or 0) + 1
    if self.knownN > self.KNOWN_MAX then self.known, self.knownN = {}, 1 end
    self.known[name] = true
end

local function Known(board, name)
    local list = board and board.since and board.known or not (board and board.since) and SB.known
    return list and list[name] or false
end

-- A neighbour whose own presence says a version that knows nothing of these kinds: asking him would cost
-- a minute of silence (most of them are, the days after a release).
-- board.since { major, minor, patch }: a board younger than 2.9.0 (the all-time board "W" of 2.9.2);
-- a neighbour counts as knowing it once he asked us about that board itself.
function SB.IsOld(net, name, board)
    local since = board and board.since
    if Known(board, name) then return false end
    local release = net.GetPeerReleaseWithin and net:GetPeerReleaseWithin(name, 3 * 3600)
    local x, y, z = tostring(release or ""):match("^(%d+)%.(%d+)%.(%d+)")
    if not x then return false end
    -- (Field by field, no table: run for every neighbour at each choice of peer.)
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    local a, b, c = 2, 9, 0
    if since then a, b, c = since[1], since[2], since[3] end
    if x ~= a then return x < a end
    if y ~= b then return y < b end
    return z < c
end

-- A friend of the other faction: the only neighbour that brings what our side does not hold.
function SB.OtherSide(name)
    local sync = Overlord.Sync
    local faction = sync and sync.GetResolvedBNetPlayerFaction and sync:GetResolvedBNetPlayerFaction(name)
    return (faction == "Alliance" or faction == "Horde") and faction ~= Overlord.PlayerFaction
end

-- Every other pick goes to a Battle.net friend when there is one (of the other faction first): the only neighbours that may be
-- of the other faction (measured: without it, half of the other side's totals missing after 40 min
-- behind a single pair of friends).
-- tried: the neighbours left out (default: those of the round under way).
function SB:PickPeer(board, tried)
    local net = self.Net()
    if not net or not net.GetDirectPeers then return nil end
    tried = tried or board.round.tried
    local all, known, friends, others = {}, {}, {}, {}
    for _, name in ipairs(net:GetDirectPeers()) do
        if not tried[name] and not self.IsOld(net, name, board) then
            all[#all + 1] = name
            if Known(board, name) then known[#known + 1] = name end
            local route = net.peers and net.peers[name:lower()]
            if route and route.bnet then
                friends[#friends + 1] = name
                if self.OtherSide(name) then others[#others + 1] = name end
            end
        end
    end
    if #others > 0 then friends = others end
    -- (Each board its own turn: with one for all, two boards asking one after the other left the
    -- same one without a friend for ever.)
    board.friendTurn = not board.friendTurn
    if board.friendTurn and #friends > 0 then
        all = friends
    elseif #known > 0 and math.random(3) > 1 then
        all = known
    end
    if #all == 0 then return nil end
    return all[math.random(#all)]
end

function SB:EndRound(board, short)
    local now = Now()
    board.round = nil
    board.nextAt = now + (short and self.RETRY_GAP or self.EVERY)
    if not short then board.endedAt = now end
end

-- One step of a board's round. force: its window was just opened.
function SB:Step(board, force)
    if self.ask or not self.Net() then return false end
    local now = Now()
    if board.exchange then return self:StepExchange(board, force) end
    local round = board.round
    force = force or board.wantWalk
    board.wantWalk = nil
    if not round then
        local due = now >= (board.nextAt or 0)
        if not due and not (force and now - (board.endedAt or -self.OPEN_GAP) >= self.OPEN_GAP) then return false end
        -- The first round of a session, a window opened and a walk cut short read every page that
        -- still differs.
        round = { tried = {}, tries = 0, fails = 0, walk = force == true or not board.walkedOnce or board.resume ~= nil }
        board.round = round
    elseif force then
        round.walk = true
    end
    if round.tries >= self.ASK_TRIES then
        self:EndRound(board)
        return false
    end
    local peer = self:PickPeer(board)
    if not peer then
        self:EndRound(board, round.tries == 0)
        return false
    end
    if self:Ask(board, peer, 1) then
        round.tried[peer], round.tries = true, round.tries + 1
        return true
    end
    -- (The relay takes these packets on a quiet queue only: tried again at the next tick.)
    round.fails = round.fails + 1
    if round.fails >= self.ASK_TRIES then self:EndRound(board, true) end
    return false
end

-- A board that talks for itself: one question, when it is due. One neighbour of each side is followed
-- (asked three times in four, for what he learned since the last time), the others at random; a
-- followed one changes every FOLLOW_TURNS asks, so that no two boards only follow each other.
-- A neighbour that did not answer is left out for SILENT_SEC, never longer: the one Battle.net friend
-- of the other faction, silent once behind a busy queue, was not asked again of the whole session.
SB.FOLLOW_TURNS = 20
SB.SILENT_SEC = 600
-- A neighbour that holds just what we hold: not asked again for half an hour. Once they all do, the
-- board asks nobody.
SB.SAME_SEC = 1790
function SB:StepExchange(board, force)
    local now = Now()
    if now < (board.nextAt or 0) and not (force and now - (board.askedAt or -self.OPEN_GAP) >= self.OPEN_GAP) then return false end
    local net = self.Net()
    board.silent, board.same, board.follow = board.silent or {}, board.same or {}, board.follow or {}
    board.turns = (board.turns or 0) + 1
    local side = board.turns % 2
    local leftOut = {}
    for name, at in pairs(board.silent) do
        if now - at >= self.SILENT_SEC then board.silent[name] = nil else leftOut[name] = true end
    end
    for name, at in pairs(board.same) do
        if now - at >= self.SAME_SEC then board.same[name] = nil else leftOut[name] = true end
    end
    local followed = board.follow[side]
    if followed then
        followed.turns = followed.turns + 1
        -- (Side 1 is the friends': somebody else is followed there only while none can be asked.)
        local still, friend, isFriend = false, false, false
        local theirs = false
        for _, name in ipairs(net.GetDirectPeers and net:GetDirectPeers() or {}) do
            local route = net.peers and net.peers[name:lower()]
            if name == followed.name then still = true end
            if route and route.bnet and not leftOut[name] and not self.IsOld(net, name, board) then
                friend = true
                theirs = theirs or self.OtherSide(name)
            end
        end
        -- (Past 250 neighbours that list is a sample: the one we follow is looked up by name.)
        if not still and net.IsDirectPeer then still = net:IsDirectPeer(followed.name) end
        local route = net.peers and net.peers[followed.name:lower()]
        isFriend = route and route.bnet and (not theirs or self.OtherSide(followed.name)) or false
        if not still or leftOut[followed.name] or (side == 1 and friend and not isFriend) or followed.turns > self.FOLLOW_TURNS then followed, board.follow[side] = nil, nil end
    end
    local peer = followed and followed.name
    if not peer or math.random(4) == 1 then
        board.friendTurn = side == 0
        peer = self:PickPeer(board, leftOut)
        if not peer then
            -- (Nobody to learn from: looked at again later.)
            board.nextAt = now + self.RETRY_GAP
            return false
        end
    end
    local text = board.ask(peer)
    if not text or not net:Send("SQ", string.format("1:%s:%s:%s", board.id, self.Pool(), text), peer) then
        -- (Not ready, or the queue is not quiet: tried again at the next tick.)
        return false
    end
    if board.sent then board.sent(peer) end
    board.askedAt, board.nextAt = now, now + self.ASK_TIMEOUT
    local ask = { board = board, peer = peer, side = side, at = now }
    self.ask = ask
    self.stats.asked = self.stats.asked + 1
    if C_Timer and C_Timer.After then
        C_Timer.After(self.ASK_TIMEOUT, function()
            if SB.ask ~= ask then return end
            SB.ask = nil
            SB.stats.silent = SB.stats.silent + 1
            -- (A board with a budget of its own: he most likely had none left this minute, which he
            -- does not say. Left alone past that minute only, or a cut answer cost him ten.)
            -- (At a time of our own: two who ask him in the same minute would meet there each time.)
            board.silent[peer] = Now() - (board.budget and SB.SILENT_SEC - 75 - math.random(0, 60) or 0)
            board.late = ask
            local f = board.follow[side]
            if f and f.name == peer then board.follow[side] = nil end
        end)
    end
    return true
end

function SB:Ask(board, peer, page)
    local net = self.Net()
    if not net then return false end
    -- (Our own row first: reading it may change the board.)
    local own = page == 1 and board.own and board.own() or ""
    local count, sum = board.digest()
    local payload = string.format("1:%s:%s:%d:%d:%d:%d:%s", board.id, self.Pool(), board.period(), count, sum, page, own)
    if not net:Send("SQ", payload, peer) then return false end
    local ask = { board = board, peer = peer, page = page, at = Now() }
    self.ask = ask
    self.stats.asked = self.stats.asked + 1
    if C_Timer and C_Timer.After then
        C_Timer.After(self.ASK_TIMEOUT, function()
            if SB.ask ~= ask then return end
            SB.ask = nil
            SB.stats.silent = SB.stats.silent + 1
            board.late = ask
            if not board.round then return end
            -- (A later page unanswered: what came so far stays, the next round goes on from there.)
            if page == 1 then SB:Step(board) else SB:CutShort(board, page) end
        end)
    end
    return true
end

-- A walk stopped before its end: the next round, soon, reads the first page and goes on from there.
function SB:CutShort(board, page)
    board.resume = page
    self:EndRound(board, true)
end

function SB:OnReceive(kind, payload, sender, channel)
    if channel ~= "BETA" or type(payload) ~= "string" or not self.Net() then return end
    -- (Between direct neighbours only: a relayed page names an author nobody checked.)
    if not self.FirstHand() then return self:Refused("hops") end
    -- (And for us alone: an ask said to everybody would have everybody answer.)
    local net = Overlord.Relay
    if net.IsTargetedDispatch and not net:IsTargetedDispatch() then return self:Refused("everybody") end
    if kind == "SQ" then return self:OnAsk(payload, sender) end
    if kind == "SL" then return self:OnAnswer(payload, sender) end
end

-- What is left of this minute's answers, nil when they are spent. paged: for a paged board.
-- own: a board counted apart (board.budget bytes a minute), so that it takes nothing from the others.
function SB:Budget(now, paged, own)
    if own then
        self.ownBudgets = self.ownBudgets or {}
        local apart = self.ownBudgets[own.id]
        if not apart or now - apart.at >= 60 then
            apart = { at = now, n = 0, bytes = 0 }
            self.ownBudgets[own.id] = apart
        end
        return apart.n < self.ANSWERS_PER_MIN and apart.bytes < own.budget and apart or nil
    end
    local budget = self.budget
    if not budget or now - budget.at >= 60 then
        budget = { at = now, n = 0, bytes = 0 }
        self.budget = budget
        for k, v in pairs(self.served) do
            if now - v.at > 2 * self.ASK_TIMEOUT then self.served[k] = nil end
        end
    end
    return budget.n < self.ANSWERS_PER_MIN + (paged and self.PAGED_ANSWERS or 0)
        and budget.bytes < self.ANSWER_BYTES_PER_MIN + (paged and self.PAGED_BYTES or 0) and budget or nil
end

function SB:OnExchangeAsk(board, pool, text, sender)
    local asker = self.Canonical(sender)
    if not asker or not text or pool ~= self.Pool() then return end
    self:NoteKnown(asker, board)
    local now = Now()
    self.served = self.served or {}
    local key = board.id .. "|" .. asker
    local last = self.served[key]
    if last and now - last.at < self.ANSWER_PER_ASKER_SEC then return self:Refused("ask-asker") end
    local budget = self:Budget(now, nil, board.budget and board)
    if not budget then return self:Refused("ask-budget") end
    self.served[key] = { at = now }
    local reply = board.answer(text, asker)
    local net = self.Net()
    if reply and net and net:Send("SL", string.format("1:%s:%s:%s", board.id, self.Pool(), reply), sender) then
        budget.n, budget.bytes = budget.n + 1, budget.bytes + #reply
        self.stats.answered = self.stats.answered + 1
    end
end

function SB:OnAsk(payload, sender)
    local v, name, realm, text = strsplit(":", payload, 4)
    local talker = v == "1" and self.boards[name] or nil
    if talker and talker.exchange then return self:OnExchangeAsk(talker, realm, text, sender) end
    local version, id, pool, period, count, sum, page, own = strsplit(":", payload, 8)
    local board = version == "1" and self.boards[id] or nil
    if not board or pool ~= self.Pool() then return end
    local asker = self.Canonical(sender)
    if not asker or not SamePeriod(period, board.period()) then return end
    self:NoteKnown(asker, board)
    if own and own ~= "" and board.takeOwn then board.takeOwn(own, asker) end
    page = self.Int(page) or 0
    local most = board.PAGES_MAX or self.PAGES_MAX
    if page < 1 or page > most then return self:Refused("ask-page") end
    local now = Now()
    local key = id .. "|" .. asker
    self.served = self.served or {}
    local last = self.served[key]
    -- (Or straight from the first page to the one a walk was cut at.)
    local follows = page > 1 and last and (last.page == page - 1 or last.page == 1) and now - last.at < 2 * self.ASK_TIMEOUT
    if page > 1 and not follows then return self:Refused("ask-turn") end
    if not follows and last and now - last.at < self.ANSWER_PER_ASKER_SEC then return self:Refused("ask-asker") end
    -- (A walk begun is not cut for the minute's budget: the quiet queue sets its pace.)
    local budget = self:Budget(now, true) or follows and self.budget
    if not budget then return self:Refused("ask-budget") end
    local n, digest = board.digest()
    local rows, pages = "", 0
    if not (tonumber(count) == n and tonumber(sum) == digest) then
        pages = math.min(most, board.pages())
        rows = table.concat(board.page(page) or {}, "=")
    end
    local net = self.Net()
    local reply = string.format("1:%s:%s:%d:%d:%d:%d:%d:%s", id, self.Pool(), board.period(), page, pages, n, digest, rows)
    if net and net:Send("SL", reply, sender) then
        self.served[key] = { at = now, page = page }
        budget.n, budget.bytes = budget.n + 1, budget.bytes + #reply
        self.stats.answered = self.stats.answered + 1
    end
end

function SB:OnAnswer(payload, sender)
    local _, about, _, _, number = strsplit(":", payload, 6)
    local board, from = self.boards[about], self.Canonical(sender)
    if not board or not from then return end
    local function answers(ask)
        return ask and ask.board == board and ask.peer == from and (board.exchange or ask.page == self.Int(number))
    end
    local ask = self.ask
    if not answers(ask) then
        -- Late: read all the same, and he is no longer called silent.
        ask = board.late
        if not answers(ask) or Now() - ask.at > self.LATE_SEC then return end
    end
    if board.exchange then
        local v, name, realm, text = strsplit(":", payload, 4)
        if v ~= "1" or name ~= board.id or realm ~= self.Pool() or not text then return end
        if self.ask == ask then self.ask = nil end
        board.late = nil
        self:NoteKnown(ask.peer, board)
        board.silent[ask.peer] = nil
        if not board.follow[ask.side] then board.follow[ask.side] = { name = ask.peer, turns = 0 } end
        local gap, same = board.receive(text, ask.peer)
        -- (2.12.1, kill bar: he taught nothing. Two friends following each other kept one wrong total.)
        if board.budget and gap >= 300 then board.follow[ask.side] = nil end
        -- (Counted from the ask: the answer took its time already.)
        board.nextAt = math.max(Now(), (board.askedAt or Now()) + gap)
        if same then board.same[ask.peer] = Now() end
        return
    end
    local version, id, pool, period, page, pages, count, sum, rows = strsplit(":", payload, 9)
    if version ~= "1" or id ~= board.id or pool ~= self.Pool() or not SamePeriod(period, board.period()) then return end
    page, pages = self.Int(page) or 0, self.Int(pages) or 0
    local late = self.ask ~= ask
    if late then board.late = nil else self.ask = nil end
    self:NoteKnown(ask.peer, board)
    local added, taken = 0, 0
    for entry in tostring(rows or ""):gmatch("[^=]+") do
        taken = taken + 1
        if taken > board.PAGE_ROWS then break end
        if board.take(entry) then added = added + 1 end
    end
    if added > 0 and board.changed then board.changed() end
    local last = math.min(pages, board.PAGES_MAX or self.PAGES_MAX)
    if late then
        -- (The round went on without it: only the place to go on from moves.)
        if board.resume == page then board.resume = page < last and page + 1 or nil end
        return
    end
    local round = board.round
    if not round then return end
    if board.wantWalk then round.walk, board.wantWalk = true, nil end
    local n, digest = board.digest()
    local differs = not (tonumber(count) == n and tonumber(sum) == digest)
    if not differs then
        board.walkedOnce, board.resume = true, nil
        return self:EndRound(board)
    end
    local theirs = tostring(count) .. ":" .. tostring(sum)
    if not round.walk and added == 0 and page < last and board.walked ~= theirs
        and Now() - (board.walkAt or -self.WALK_EVERY) >= self.WALK_EVERY then
        round.walk = true
    end
    if page < last and (added > 0 or round.walk) then
        local following = page + 1
        if round.walk then
            board.walkAt = Now()
            -- (Nothing new on the first page: straight to where the last walk was cut.)
            if page == 1 and added == 0 and board.resume and board.resume <= last then
                following, round.jumped = math.max(2, board.resume), true
            end
        end
        if not self:Ask(board, ask.peer, following) then self:CutShort(board, following) end
        return
    end
    if round.walk then
        board.walkedOnce, board.resume = true, nil
        if not round.jumped then board.walked = theirs end
        return self:EndRound(board)
    end
    -- A neighbour that taught us nothing is not the end of the round, once per ledger it holds:
    -- two boards that differ for good must not cost three asks every round.
    if added == 0 and board.dull ~= theirs then
        board.dull = theirs
        return self:Step(board)
    end
    return self:EndRound(board)
end

-- A window showing a board was opened. (Another ask is out: the walk it wants comes right after.)
function SB:Opened(id)
    local board = self.boards[id]
    if not board then return end
    if not board.exchange and Now() - (board.endedAt or -self.OPEN_GAP) >= self.OPEN_GAP then board.wantWalk = true end
    return self:Step(board, true)
end

function SB:Tick()
    if self.ask then return end
    -- (The kills of the day once before anything else: the bar of the panel is on screen from the start.)
    local push = self.boards.P
    if push and not push.askedAt and self:Step(push) then return end
    local day = self.boards.D
    if day and not day.askedAt and self:Step(day) then return end
    -- A round under way first, then the next board that is due.
    for _, id in ipairs(self.order) do
        if self.boards[id].round then return self:Step(self.boards[id]) end
    end
    -- (Each in its turn, after the last one that asked: one due every minute would silence those behind it.)
    local count, from = #self.order, self.turn or 0
    for step = 1, count do
        local at = (from + step - 1) % count + 1
        if self:Step(self.boards[self.order[at]]) then self.turn = at return end
    end
end

function SB:Start()
    if self.ticker or Overlord.InstanceSuspended or not (C_Timer and C_Timer.NewTicker) then return end
    self.ticker = C_Timer.NewTicker(self.TICK, function() SB:Tick() end)
end

function SB:OnInstanceSuspend()
    if self.ticker then self.ticker:Cancel() end
    self.ticker, self.ask = nil, nil
    for _, id in ipairs(self.order) do self.boards[id].round = nil end
end

function SB:OnInstanceResume()
    self:Start()
end

if CreateFrame then
    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_LOGIN")
    events:SetScript("OnEvent", function()
        if C_Timer and C_Timer.After then
            C_Timer.After(SB.FIRST_DELAY, function() SB:Start() end)
        end
    end)
    SB.events = events
end

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["SideBoards.lua"] = function() return { SB = SB } end
