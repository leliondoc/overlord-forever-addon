-- NetworkHealth.lua : etat du reseau Overlord, partage par /ov network et par le
-- voyant du panneau principal. Lecture seule de compteurs deja tenus localement :
-- aucun paquet, aucun scan, rien en instance.
Overlord = Overlord or {}
local NH = Overlord.NetworkHealth or {}
Overlord.NetworkHealth = NH

local LEVEL_RANK = { ok = 1, warn = 2, bad = 3 }
NH.REFRESH_SEC = 5

local function T(key, fallback)
    local L = Overlord.L
    return (L and L[key]) or fallback
end

local function Worst(a, b)
    return LEVEL_RANK[b] > LEVEL_RANK[a] and b or a
end
NH.Worst = Worst

-- Refus Blizzard et pertes du relais jugés sur les 10 dernières minutes, pas depuis
-- le login : une rafale (entrée dans un groupe, victoire) ne laisse plus la pastille
-- jaune toute la session. Un relevé des compteurs au plus par minute, pris quand un
-- message part (Sync:SendAddonChecked) : aucun minuteur, rien en instance.
local SAMPLE_SEC, WINDOW_SEC, WINDOW_LABEL = 60, 600, " · last 10 min"
local SEND_TYPES = { "CHANNEL", "GUILD", "RAID", "PARTY", "WHISPER" }
local samples = {}
local lastSampleAt

-- Copies d'autres joueurs que le relais refuse de faire suivre, volontairement :
-- destinataire sans route (parti, route de plus de 5 min ou boucle) ou budget du
-- relais. Aucune donnee du joueur n'est perdue : l'expediteur repasse par un autre
-- voisin. Comptees dans "dropped", elles ne colorent pas le voyant. (2.0.2 : une copie
-- adressee a un autre joueur et sans route d'ici n'est plus dans "dropped" ; elle est
-- dite a part, voir addressedNoRoute.)
local function NotForwarded(stats)
    if not stats then return 0 end
    return (tonumber(stats.forwardNoTask) or 0) + (tonumber(stats.relayRejected) or 0)
end

local function CurrentTotals()
    local sync, net = Overlord.Sync, Overlord.Relay
    local totals = {}
    local sendStats = sync and sync._addonSendStats
    for _, chatType in ipairs(SEND_TYPES) do
        local row = sendStats and sendStats[chatType]
        totals[chatType] = row and { ok = row.ok, refused = row.refused } or { ok = 0, refused = 0 }
    end
    local relay = net and net.stats
    totals.sent = relay and relay.sent or 0
    totals.dropped = relay and relay.dropped or 0
    totals.received = relay and relay.received or 0
    totals.notForwarded = NotForwarded(relay)
    totals.retried = relay and relay.localRetried or 0
    totals.rowsRefused = relay and relay.localRowsRefused or 0
    totals.noRoute = relay and relay.addressedNoRoute or 0
    totals.expired = relay and relay.expired or 0
    totals.expiredFinals = relay and relay.expiredFinals or 0
    return totals
end

function NH:NoteSend(now)
    if lastSampleAt and now - lastSampleAt < SAMPLE_SEC then return end
    -- (2.2.2: after a silence longer than the window, an instance say, the base before it no
    -- longer counted the hours before as "last 10 min": the window starts again here.)
    if lastSampleAt and now - lastSampleAt > WINDOW_SEC then
        for i = #samples, 1, -1 do samples[i] = nil end
    end
    lastSampleAt = now
    samples[#samples + 1] = { at = now, totals = CurrentTotals() }
    -- Garder un seul relevé antérieur au début de la fenêtre : c'est la base.
    while #samples > 1 and samples[2].at <= now - WINDOW_SEC do table.remove(samples, 1) end
end

-- Base de la fenêtre : le relevé le plus ancien encore utile (nil = tout depuis le login).
local function WindowBase()
    -- (2.2.2: a silence longer than the window, an instance say, leaves no valid base:
    -- counted since login, unlabelled, until the next send starts the window again.)
    if lastSampleAt and GetTime() - lastSampleAt > WINDOW_SEC then return nil, nil end
    return samples[1] and samples[1].totals or nil, samples[1] and samples[1].at or nil
end

function NH:_ResetWindow()
    samples, lastSampleAt = {}, nil
end

-- Lignes de resume : { id, level, title, text }, et le pire niveau, partagees avec
-- /ov network. Refus Blizzard et pertes du relais : 10 dernieres minutes ; un refus
-- isole ou 1 % au plus reste vert.
function NH:Compute()
    local sync, net = Overlord.Sync, Overlord.Relay
    local rows, overall = {}, "ok"
    local function add(id, level, title, text, short)
        rows[#rows + 1] = { id = id, level = level, title = title, text = text, short = short }
        overall = Worst(overall, level)
    end
    local base, baseAt = WindowBase()
    local label = base and WINDOW_LABEL or ""
    local sendStats = sync and sync._addonSendStats
    if sendStats then
        local refused, attempts, parts = 0, 0, {}
        local groupRefused, groupAttempts = 0, 0
        local asideRefused, asideAttempts = 0, 0
        -- 2.2.1: a channel the server refuses (its probe every 5 min, code 7 on a channel the
        -- game suspended) is no throttle: "Channel and guild" says it. Seen 2026-11-06: red for
        -- 3 probes in 10 min while everything else was green.
        local channelRefused = sync._channelRefusedAt ~= nil
        for _, chatType in ipairs(SEND_TYPES) do
            local row = sendStats[chatType]
            if row then
                local b = base and base[chatType]
                local rowRefused = math.max(0, row.refused - (b and b.refused or 0))
                local rowAttempts = math.max(rowRefused, row.ok + row.refused - (b and (b.ok + b.refused) or 0))
                refused, attempts = refused + rowRefused, attempts + rowAttempts
                if chatType == "PARTY" or chatType == "RAID" then
                    groupRefused, groupAttempts = groupRefused + rowRefused, groupAttempts + rowAttempts
                elseif chatType == "CHANNEL" and channelRefused then
                    asideRefused, asideAttempts = rowRefused, rowAttempts
                end
                -- Blizzard's last refusal code, to tell a throttle from a channel not joined yet.
                local code = rowRefused > 0 and row.lastCode ~= nil
                    and (not baseAt or (tonumber(row.lastCodeAt) or 0) >= baseAt)
                    and (" code " .. tostring(row.lastCode)) or ""
                parts[#parts + 1] = string.format("%s %d/%d%s", chatType:lower(), rowRefused,
                    rowAttempts, code)
            end
        end
        -- Un refus isolé ou 1 % au plus : normal (Blizzard ne laisse qu'environ un
        -- message par seconde au groupe, au raid et au canal réunis).
        local function judge(no, of)
            local ratio = of > 0 and no / of or 0
            return (no <= 1 or ratio <= 0.01) and "ok" or ((ratio < 0.05 or no < 3) and "warn" or "bad")
        end
        -- 2.2.1: the group's refusals never turn it red. The relay sends a refused group copy
        -- again (a /reload in a group: a burst of them, then nothing); what never leaves shows
        -- under "Relay losses".
        local level = judge(refused - groupRefused - asideRefused, attempts - groupAttempts - asideAttempts)
        local groupLevel = judge(groupRefused, groupAttempts)
        level = Worst(level, groupLevel == "bad" and "warn" or groupLevel)
        add("throttle", level, "Blizzard throttle",
            string.format("%d refused (%s)%s", refused, table.concat(parts, ", "), label))
    end
    local relayStats = net and net.stats
    if relayStats then
        local sent = math.max(0, (relayStats.sent or 0) - (base and base.sent or 0))
        local notForwarded = math.max(0, NotForwarded(relayStats) - (base and base.notForwarded or 0))
        -- 2.0.2: own rows for one peer the queue refused (a map answer's row, a ranking
        -- page): their sender offers them again, nothing is lost. They made a busy
        -- answerer read "problem" for what is flow control.
        local retried = math.max(0, (relayStats.localRetried or 0) - (base and base.retried or 0))
        -- Never more than the rows refused in this window. A row refused before the window
        -- and accepted inside it can still offset as many of the window's refusals (rows
        -- retry within a second, so only around the window's start).
        retried = math.min(retried, math.max(0, (relayStats.localRowsRefused or 0) - (base and base.rowsRefused or 0)))
        -- Pertes du joueur seulement : les copies d'autrui non relayees sont a part.
        local dropped = math.max(0, (relayStats.dropped or 0) - (base and base.dropped or 0) - notForwarded - retried)
        local received = math.max(0, (relayStats.received or 0) - (base and base.received or 0))
        local pct = sent > 0 and dropped * 100 / sent or 0
        local others = notForwarded > 0
            and string.format(", %d copies for others not forwarded", notForwarded) or ""
        if retried > 0 then
            others = others .. string.format(", %d own rows offered again", retried)
        end
        -- 2.0.2: rows addressed to somebody else that reached us point to point while we
        -- hold no route to their target (never counted in "dropped").
        local noRoute = math.max(0, (relayStats.addressedNoRoute or 0) - (base and base.noRoute or 0))
        if noRoute > 0 then
            others = others .. string.format(", %d copies for others without a route from here", noRoute)
        end
        -- 2.0.1: copies that waited in the queue until their packet was too old. They
        -- were counted nowhere here: a bridge showed "all good" with 233 of them, three
        -- capture ends included. A capture end that expires is worth watching.
        local expired = math.max(0, (relayStats.expired or 0) - (base and base.expired or 0))
        local expiredFinals = math.max(0, (relayStats.expiredFinals or 0) - (base and base.expiredFinals or 0))
        local waited = expired > 0 and string.format(", %d expired in the queue%s", expired,
            expiredFinals > 0 and string.format(" (%d capture ends)", expiredFinals) or "") or ""
        local level = (dropped <= 1 or pct < 1) and "ok" or ((pct < 5 or sent < 500) and "warn" or "bad")
        if expiredFinals > 0 then level = Worst(level, "warn") end
        add("relay", level,
            "Relay losses", string.format("%d lost of %d sent (%.1f%%), %d received%s%s%s",
                dropped, sent, pct, received, others, waited, label))
    end
    local ladderAlive = false
    if sync and sync.GetPagedLeaderboardSummary then
        local lb = sync:GetPagedLeaderboardSummary()
        ladderAlive = type(lb.lastPartAge) == "number" and lb.lastPartAge < 120
        local stuck = lb.status:find("interrupted", 1, true) ~= nil
        add("ladder", stuck and "warn" or "ok", "Leaderboard catch-up",
            string.format("%s, %d pages / %d rows (v%d)", lb.status, lb.pages, lb.rows, lb.protocol))
    end
    if sync and sync.GetHistoryCatchupSummary then
        local hr = sync:GetHistoryCatchupSummary()
        local long = hr.running and hr.step == "paged ladder catch-up" and hr.stepAge > 600
        -- (2.3.0: a big ladder over whispers takes more than 10 min: pages still coming is no wait.)
        local waiting = long and not ladderAlive
        local text = hr.running and string.format("%s, %ds ago", tostring(hr.step or "?"), hr.stepAge) or "idle"
        if long and ladderAlive then
            text = string.format("paged ladder catch-up, pages still coming for %ds", hr.stepAge)
        end
        add("history", waiting and "warn" or "ok", "Capture history catch-up",
            waiting and string.format("waiting on one peer for %ds", hr.stepAge) or text)
    end
    if sync and sync.GetOutpostClaimStats then
        local accepted, refused, last, noCapturer, reasons, watched = sync:GetOutpostClaimStats()
        noCapturer = tonumber(noCapturer) or 0
        watched = tonumber(watched) or 0
        -- The other refusals by cause, most frequent first (at most four).
        local causes = {}
        for reason, count in pairs(reasons or {}) do causes[#causes + 1] = { reason, count } end
        table.sort(causes, function(a, b)
            if a[2] ~= b[2] then return a[2] > b[2] end
            return a[1] < b[1]
        end)
        local parts = {}
        for i = 1, math.min(4, #causes) do parts[i] = causes[i][1] .. " " .. causes[i][2] end
        add("claims", "ok", "Keep/outpost captures",
            string.format("%d accepted%s, %d refused%s%s%s", accepted,
                watched > 0 and string.format(" (%d of them ending an assault seen here)", watched) or "", refused,
                noCapturer > 0 and string.format(", of which %d routine copies without capturer", noCapturer) or "",
                #parts > 0 and ("; by cause: " .. table.concat(parts, ", ")) or "",
                last and (" (last: " .. last .. ")") or ""))
    end
    local arena = Overlord.Arena
    if arena and arena.GetStats then
        local kept, waiting, refused, evicted, evictedWaiting = arena:GetStats()
        evictedWaiting = tonumber(evictedWaiting) or 0
        local parts = {}
        for reason, count in pairs(refused or {}) do parts[#parts + 1] = reason .. " " .. count end
        table.sort(parts)
        -- (The relay sends the arena last: refused on a busy queue, given up for any other packet.)
        local rs = Overlord.Relay and Overlord.Relay.stats or {}
        local relayRefused, relayDropped, relayExpired = tonumber(rs.arenaRefused) or 0,
            tonumber(rs.arenaDropped) or 0, tonumber(rs.arenaExpired) or 0
        add("arena", evicted > 0 and "warn" or "ok", "Gurubashi Arena",
            string.format("%d captures kept (%d waiting to be judged)%s%s%s%s", kept, waiting,
                evicted > 0 and string.format(", %d older captures pushed out of the full ledger", evicted) or "",
                evictedWaiting > 0 and string.format(", %d waiting rows pushed out", evictedWaiting) or "",
                #parts > 0 and ("; refused: " .. table.concat(parts, ", ")) or "",
                (relayRefused + relayDropped + relayExpired) > 0 and string.format(
                    "; sent last by the relay: %d refused on a busy queue, %d given up for other packets, %d expired",
                    relayRefused, relayDropped, relayExpired) or ""))
    end
    -- 2.9.0: the two boards of SideBoards.lua (their catch-up leaves with the arena's, counted there).
    local side, bosses, lifetime = Overlord.SideBoards, Overlord.CityBosses, Overlord.Lifetime
    if side and bosses and lifetime then
        local function causes(refused)
            local parts = {}
            for reason, count in pairs(refused or {}) do parts[#parts + 1] = reason .. " " .. count end
            table.sort(parts)
            return #parts > 0 and ("; refused: " .. table.concat(parts, ", ")) or ""
        end
        local kills, b = bosses:GetStats()
        add("cityBosses", (b.evicted > 0 or b.trimmed > 0) and "warn" or "ok", "City leaders slain",
            string.format("%d this week, %d seen here%s%s%s%s", kills, b.deaths,
                b.evicted > 0 and string.format(", %d kills pushed out of the full list", b.evicted) or "",
                b.trimmed > 0 and string.format(", %d guilds pushed out of a full kill", b.trimmed) or "",
                b.hidden > 0 and string.format(", %d deaths hidden by the game", b.hidden) or "", causes(b.refused)))
        -- (What this client could read of an assault: the game may hide some of it from addons.)
        if b.seen + b.meterRead + b.meterSecret > 0 then
            add("cityAssault", "ok", "City assaults seen here",
                string.format("leader seen %d times; threat read %d times, hidden %d; fighters proven %d by threat, %d as his target, %d by the damage meter; "
                    .. "meter read %d, hidden %d, empty %d; %d times by who stood near; %d guilds unreadable",
                    b.seen, b.plain, b.secret, b.p1, b.p2, b.p3, b.meterRead, b.meterSecret, b.meterEmpty, b.near, b.unread))
        end
        local rows, rowRefused, rowEvicted = lifetime:GetStats()
        add("lifetime", "ok", "All-time kills",
            string.format("%d players of %d at most%s%s", rows, lifetime.ROWS_MAX,
                rowEvicted > 0 and string.format(", %d left for a higher total", rowEvicted) or "", causes(rowRefused)))
        local killBar = Overlord.KillBar
        local ally, horde, fight, players, ally2, horde2, fight2 = nil, nil, nil, nil, nil, nil, nil
        if killBar then ally, horde, fight, players = killBar:Totals("EK") end
        if ally then
            ally2, horde2, fight2 = killBar:Totals("K")
            add("killBar", "ok", "Kills in the fights of the moment",
                string.format("%s %d - %d, %s %d - %d, %d players counted%s", fight, ally, horde, fight2, ally2, horde2, players,
                    killBar.stats.refused > 0 and string.format(", %d rows refused", killBar.stats.refused) or ""))
        end
        local push = Overlord.FrontPush
        for lane = 0, push and push.LANES or -1 do
            local stage, front = push:Stage(lane)
            if stage then
                add("push" .. lane, "ok", "Kills pushing the front",
                    string.format("%s, road %d: fall %d at %d, lead %+d for the Alliance (%d rows); %d sent, %d heard, %d of another fight, %d refused, %d declared here",
                        front.id, lane % 2 + 1, stage.j, stage.ts, push.Lead(stage), stage.n, push.stats.sent, push.stats.heard,
                        push.stats.otherFight, push.stats.refused, push.stats.declared))
            end
        end
        local st = side.stats
        add("sideBoards", "ok", "Side boards catch-up",
            string.format("%d pages asked, %d given, %d asks unanswered%s", st.asked, st.answered, st.silent,
                causes(st.refused)))
    end
    -- 3.0.0: the front line of each continent as we hold it. Two players who read the same two lines
    -- have the same fronts open (hours in UTC, the same text in every time zone).
    local line = Overlord.Fronts and Overlord.Fronts.CAMPAIGN and Overlord.Campaign
    for _, c in ipairs(line and line.CONTINENTS or {}) do
        local state = line:State(c)
        add("line" .. c, "ok", c == "K" and "Front line, Kalimdor" or "Front line, Eastern Kingdoms",
            state and string.format(state.front and "%s, open since %s UTC; step %d of the week, register %s"
                or "%s, besieged until %s UTC; step %d of the week, register %s",
                state.front and state.front .. (state.other and " and " .. state.other or "") or "city " .. state.city, date("!%d/%m %H:%M:%S", state.openedAt or state.to),
                state.n, line:Full(c))
                or "not known yet (the week or the ruleset is still a guess)")
    end
    if net and net.GetQueueSummary then
        local q = net:GetQueueSummary()
        add("queue", q.catchup >= q.catchupMax and "warn" or "ok", "Relay queue",
            string.format("%d waiting (catch-up %d/%d, domination %d/%d)", q.total, q.catchup, q.catchupMax,
                q.state, q.stateMax))
    end
    -- 2.12.1: a group mate on another version holds another map ("two data sets" in one group).
    local mates = net and net.OutdatedGroupMates and net:OutdatedGroupMates() or {}
    if #mates > 0 then
        local shown = table.concat(mates, ", ", 1, math.min(4, #mates)) .. (#mates > 4 and " ..." or "")
        add("mates", "warn", "Group mates on another version",
            "Their map is not yours: everyone needs the same version of Overlord (yours: "
                .. tostring(Overlord.Version) .. "). " .. shown)
    end
    -- 2.12.1: (in the tooltip only, the dot stays as it is: nothing is broken.)
    if net and net.NoLinkToOtherFaction and net:NoLinkToOtherFaction() then
        add("link", "warn", "Other faction",
            "No player around you has a Battle.net friend of the other faction playing with Overlord: "
                .. "its captures may be missing on your map, and yours on its map. One such friend is enough for everyone.")
    end
    -- 2.1.1: the channel can be refused without any send failing: the dot stayed green with
    -- nothing received. Says what carries our data (SyncGuild.lua).
    local guildLane = Overlord.GuildLane
    if guildLane and guildLane.Describe then
        local level, text, short = guildLane:Describe()
        add("transport", level, "Channel and guild", text, short)
    end
    return overall, rows
end

-- Niveau du voyant : seulement ce qui touche le joueur (refus Blizzard, pertes du
-- relais, file saturee). Un tour de rattrapage interrompu est normal (un voisin
-- part en instance) et ne doit pas inquieter : il reste visible dans l'infobulle.
local INDICATOR_IDS = { throttle = true, relay = true, queue = true, transport = true, mates = true }
function NH:IndicatorLevel()
    local ok, overall, rows = pcall(self.Compute, self)
    if not ok then return "ok", {} end
    local level = "ok"
    for _, row in ipairs(rows or {}) do
        if INDICATOR_IDS[row.id] then level = Worst(level, row.level) end
    end
    return level, rows or {}, overall
end

local TEXTURE = {
    ok = "Interface\\COMMON\\Indicator-Green",
    warn = "Interface\\COMMON\\Indicator-Yellow",
    bad = "Interface\\COMMON\\Indicator-Red",
}
local WORD_KEY = { ok = "NET_HEALTH_OK", warn = "NET_HEALTH_WARN", bad = "NET_HEALTH_BAD" }
local WORD_FALLBACK = { ok = "All good", warn = "Worth watching", bad = "Problem" }
local COLOR = { ok = { 0.55, 0.82, 0.55 }, warn = { 0.92, 0.76, 0.42 }, bad = { 0.88, 0.48, 0.45 } }

-- Pastille Blizzard desaturee puis teintee : couleurs douces, meme forme.
local function Tint(icon, level)
    icon:SetTexture(TEXTURE[level] or TEXTURE.ok)
    if icon.SetDesaturated then icon:SetDesaturated(true) end
    local c = COLOR[level] or COLOR.ok
    icon:SetVertexColor(c[1], c[2], c[3], 0.9)
end

local function InInstance()
    if Overlord.InstanceSuspended then return true end
    if IsInInstance then
        local ok, inside = pcall(IsInInstance)
        if ok and inside then return true end
    end
    return false
end

local function Paint(button)
    if InInstance() then return end
    local level = NH:IndicatorLevel()
    button._level = level
    Tint(button.icon, level)
end

local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t"
local function ShowTooltip(button)
    if InInstance() or not GameTooltip then return end
    local level, rows = NH:IndicatorLevel()
    GameTooltip:SetOwner(button, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine(T("NET_HEALTH_TITLE", "Overlord network"), 1, 0.82, 0)
    local c = COLOR[level] or COLOR.ok
    GameTooltip:AddLine(T(WORD_KEY[level], WORD_FALLBACK[level]), c[1], c[2], c[3])
    -- 2.2.0: one line per row, a check while it is fine; the figures only for a row worth
    -- watching, and what carries our data, wrapped under their title (/ov network has them all).
    for _, row in ipairs(rows) do
        local rc = COLOR[row.level] or COLOR.ok
        if row.level == "ok" then
            GameTooltip:AddDoubleLine(row.title, CHECK, rc[1], rc[2], rc[3], 1, 1, 1)
        else
            GameTooltip:AddLine(row.title, rc[1], rc[2], rc[3])
        end
        if row.level ~= "ok" or (row.id == "transport" and row.short ~= "channel open") then
            GameTooltip:AddLine(row.short or row.text, 0.8, 0.8, 0.8, true)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T("NET_HEALTH_HINT", "Type /ov network for details."), 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

-- Voyant du panneau principal : un point colore, repeint toutes les 5 s seulement
-- quand le panneau est visible (aucun minuteur sinon).
function NH:AttachIndicator(parent, anchor)
    if not parent or self.indicator or not CreateFrame then return self.indicator end
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(12, 12)
    if anchor then
        button:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
    else
        button:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -40, -36)
    end
    local icon = button:CreateTexture(nil, "OVERLAY")
    icon:SetAllPoints()
    Tint(icon, "ok")
    button.icon = icon
    button:SetScript("OnEnter", ShowTooltip)
    button:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    local function stopTicker()
        if button.ticker then button.ticker:Cancel(); button.ticker = nil end
        if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(button) then GameTooltip:Hide() end
    end
    local function startTicker()
        stopTicker()
        Paint(button)
        if C_Timer and C_Timer.NewTicker then
            button.ticker = C_Timer.NewTicker(NH.REFRESH_SEC, function()
                if not parent:IsShown() then stopTicker(); return end
                Paint(button)
            end)
        end
    end
    if parent.HookScript then
        parent:HookScript("OnShow", startTicker)
        parent:HookScript("OnHide", stopTicker)
    end
    if parent.IsShown and parent:IsShown() then startTicker() end
    self.indicator = button
    return button
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["NetworkHealth.lua"] = function() return { NH = NH, LEVEL_RANK = LEVEL_RANK, SAMPLE_SEC = SAMPLE_SEC, WINDOW_SEC = WINDOW_SEC, WINDOW_LABEL = WINDOW_LABEL, SEND_TYPES = SEND_TYPES, samples = samples, lastSampleAt = lastSampleAt, INDICATOR_IDS = INDICATOR_IDS, TEXTURE = TEXTURE, WORD_KEY = WORD_KEY, WORD_FALLBACK = WORD_FALLBACK, COLOR = COLOR, CHECK = CHECK } end
