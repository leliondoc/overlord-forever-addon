-- Commands.lua - Commandes slash pour contrôle manuel
Overlord = Overlord or {}

local L = Overlord.L

-- Mapping des alias de zones (pour faciliter les commandes)
local zoneAliases = {
    ["stromgarde"] = "stromgarde",
    ["strom"] = "stromgarde",
    ["faldir"] = "faldir",
    ["witherbark"] = "witherbark",
    ["wither"] = "witherbark",
    ["goshek"] = "goshek",
    ["dabyrie"] = "dabyrie",
    ["refuge"] = "refuge",
    ["highperch"] = "highperch",
    ["high"] = "highperch",
    ["perch"] = "highperch",
    ["newstead"] = "newstead",
    ["hammerfell"] = "hammerfell",
    ["hammer"] = "hammerfell",
    ["argorok"] = "argorok",
    ["argo"] = "argorok",
    ["thelsamar"] = "loch_alliance_capital",
    ["mogrosh"] = "loch_horde_capital",
    ["mo'grosh"] = "loch_horde_capital",
    ["vallee"] = "loch_valley_of_kings",
    ["valley"] = "loch_valley_of_kings",
    ["rois"] = "loch_valley_of_kings",
    ["portesud"] = "loch_south_gate_pass",
    ["southgate"] = "loch_south_gate_pass",
    ["ru"] = "loch_silver_stream_mine",
    ["ruissant"] = "loch_silver_stream_mine",
    ["silverstream"] = "loch_silver_stream_mine",
    ["algaz"] = "loch_algaz_post",
    ["postealgaz"] = "loch_algaz_post",
    ["farstrider"] = "loch_farstrider_lodge",
    ["peregrins"] = "loch_farstrider_lodge",
    ["ironband"] = "loch_ironband",
    ["excavations"] = "loch_ironband",
    ["loch"] = "loch_the_loch",
    ["barrage"] = "loch_stonewrought_dam",
    ["formepierre"] = "loch_stonewrought_dam",
    ["stonewrought"] = "loch_stonewrought_dam",
}

-- Résout un alias de zone
local function ResolveZoneAlias(input)
    if not input then return nil end
    local lower = string.lower(input)
    if lower == "alliance_capital" or lower == "base_alliance" then
        return Overlord.Fronts and Overlord.Fronts:GetCapitalId("Alliance") or lower
    elseif lower == "horde_capital" or lower == "base_horde" then
        return Overlord.Fronts and Overlord.Fronts:GetCapitalId("Horde") or lower
    end
    return zoneAliases[lower] or lower
end

-- Affiche l'aide des commandes
local function ShowFrontDebug()
    Overlord:CheckActiveFrontZone()
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    local mapName = "?"
    if ok and mapID and C_Map.GetMapInfo then
        local okInfo, info = pcall(C_Map.GetMapInfo, mapID)
        if okInfo and info and info.name then mapName = info.name end
    end
    local playerFront = Overlord.GetPlayerMapFront and Overlord:GetPlayerMapFront()
    local reason = Overlord.GetFrontDetectionBlockReason and Overlord:GetFrontDetectionBlockReason()
    Overlord:PrintNotification("|cFFFFD100[Overlord]|r Diagnostic front :")
    local killScoring = Overlord.IsKillScoringActive and Overlord:IsKillScoringActive()
    local killZone = Overlord.Ressources and Overlord.Ressources.IsInOverlordKillZone
        and Overlord.Ressources:IsInOverlordKillZone()
    Overlord:PrintNotification(string.format("  InActiveFront=%s  KillScoring=%s  KillZone=%s  InstanceSuspended=%s",
        tostring(Overlord.InActiveFront), tostring(killScoring), tostring(killZone),
        tostring(Overlord.InstanceSuspended)))
    Overlord:PrintNotification(string.format("  Carte=%s (UiMapID %s)  Front=%s  Actif=%s  Panel=%s",
        mapName, tostring(mapID),
        playerFront and playerFront.id or "nil",
        Overlord.Fronts and Overlord.Fronts.activeFrontId or "?",
        Overlord.UI and Overlord.UI:GetPanelViewFrontId() or "?"))
    if reason then
        Overlord:PrintNotification("  Blocage: |cFFFF4444" .. reason .. "|r")
    else
        Overlord:PrintNotification("  Blocage: |cFF00FF00aucun|r (activation attendue)")
    end
    local okInst, _, instType, _, _, _, _, _, instID = pcall(GetInstanceInfo)
    if okInst then
        Overlord:PrintNotification(string.format("  GetInstanceInfo: type=%s instID=%s  catchup=%s",
            tostring(instType), tostring(instID),
            tostring(Overlord.IsInCatchUpPhase and Overlord:IsInCatchUpPhase())))
    end
end

-- Diagnostic demande explicitement : conserver une trace exploitable meme quand
-- le client ne fournit aucun GUID sur place (PNJ / nameplates desactives).
local function ShowShardDebug()
    local shard = Overlord.Shard
    if not shard then return end
    shard:Update()
    local age = shard.currentShardID ~= nil and (GetTime() - shard.lastUpdateAt) or nil
    Overlord:PrintNotification(string.format(
        "|cFFFFD100[Overlord]|r Shard=%s  context=%s  source=%s  age=%s  groupRequest=%s",
        tostring(shard.currentShardID or "?") .. " (#" .. tostring(shard.DisplayCode and shard:DisplayCode(shard.currentShardID) or "OL?")
            .. (shard.IsMarkPinned and shard:IsMarkPinned() and ", pinned" or "") .. ")", tostring(shard.localContextKey),
        tostring(shard.localShardSource or "?"), age and string.format("%.1fs", age) or "?",
        tostring(shard.keepShardRequest ~= nil)))
    -- Our group: what the game says of each mate's layer, beside the mark he said. Shown, never used.
    local mates = shard.GroupMarks and shard:GroupMarks() or {}
    if #mates > 0 then
        local function read(fn, ...)
            local ok, value = pcall(fn, ...)
            if not ok then return "?" end
            if issecretvalue and issecretvalue(value) then return "secret" end
            return tostring(value)
        end
        local map = C_Map and C_Map.GetBestMapForUnit
        Overlord:PrintNotification(string.format("  me: partyShard=%s  map=%s  moveIn=%s",
            read(UnitInPartyShard, "player"), read(map, "player"), read(GetEvictionTimeRemaining)))
        for i = 1, math.min(#mates, 5) do
            local m = mates[i]
            local far = tonumber((read(UnitDistanceSquared, m.unit)))
            Overlord:PrintNotification(string.format(
                "  %s: mark=%s  age=%s  ours=%s  visible=%s  phase=%s  partyShard=%s  map=%s  yards=%s",
                m.name, tostring(m.mark or "-"), m.age and string.format("%.0fs", m.age) or "-",
                tostring(shard:IsOurLayer(m.mark)), read(UnitIsVisible, m.unit), read(UnitPhaseReason, m.unit),
                read(UnitInPartyShard, m.unit), read(map, m.unit), far and string.format("%.0f", math.sqrt(far)) or "?"))
        end
    end
    local gk = Overlord.GuildKeep
    if not gk then return end
    local onMap, site, mapKnown = gk:IsPlayerOnKeepMap()
    local inKeep, positionKnown = gk:IsPlayerInKeepGeometry(site)
    local st = site and gk:GetState(site.siteKey or site.id)
    Overlord:PrintNotification(string.format(
        "  Keep=%s  mapKnown=%s  inside=%s  positionKnown=%s  status=%s  anchor=%s  progress=%s",
        onMap and gk:GetDisplayName(site) or "?", tostring(mapKnown), tostring(inKeep),
        tostring(positionKnown), st and st.status or "?",
        st and tostring(st.assaultShardId or "?") or "?",
        st and tostring(math.floor(st.holdTimeElapsed or 0)) or "?"))
end

-- /ov sync : resume en tete (vert = OK, jaune = a surveiller, rouge = probleme),
-- puis le detail technique en gris, compteurs de pertes/refus > 0 en rouge.
-- Une seule table locale : Commands.lua reste loin de la limite de 200 locals.
local SyncReport = {}
do
    local GREEN, YELLOW, RED = "|cFF00FF00", "|cFFFFD100", "|cFFFF4444"
    local GREY, GOLD, WHITE = "|cFF9D9D9D", "|cFFFFD100", "|cFFFFFFFF"
    local ICON = {
        ok = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t",
        warn = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:14|t",
        bad = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14|t",
    }
    local LEVEL_COLOR = { ok = GREEN, warn = YELLOW, bad = RED }
    local LEVEL_RANK = { ok = 1, warn = 2, bad = 3 }
    local LEVEL_WORD = { ok = "all good", warn = "worth watching", bad = "problem" }
    local PREFIX = GOLD .. "[Overlord]|r "
    -- 2.2.1: /ov network and /ov relay also land in a window (his request: a small chat window
    -- made screenshots and copies of the reports a chore). Plain text there, the check icons as
    -- words, so that "Select all" then Ctrl+C copies something readable.
    function SyncReport.Plain(text)
        local s = tostring(text or "")
        s = s:gsub("|T[^|]*ReadyCheck%-Ready[^|]*|t", "[OK]"):gsub("|T[^|]*ReadyCheck%-Waiting[^|]*|t", "[!]")
        s = s:gsub("|T[^|]*ReadyCheck%-NotReady[^|]*|t", "[X]"):gsub("|T[^|]*|t", "")
        s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%[Overlord%] ", "")
        return s
    end
    -- Lines of the report being printed go to this sheet too (Begin, then sheet = nil).
    function SyncReport.Begin()
        SyncReport.sheet = { lines = {} }
        return SyncReport.sheet
    end
    function SyncReport.Add(sheet, text)
        if sheet and #sheet.lines < 400 then sheet.lines[#sheet.lines + 1] = SyncReport.Plain(text) end
    end
    function SyncReport.Print(text)
        Overlord:PrintNotification(PREFIX .. text)
        if SyncReport.sheet then SyncReport.Add(SyncReport.sheet, text) end
    end
    -- refresh: only while this sheet is the one on screen (the 30 s of /ov relay).
    function SyncReport.ShowSheet(sheet, refresh)
        local f = SyncReport.frame
        if refresh and not (f and f:IsShown() and f.sheet == sheet) then return end
        if not f then
            f = CreateFrame("Frame", "OverlordReportFrame", UIParent, "BasicFrameTemplateWithInset")
            f:SetSize(760, 480)
            f:SetPoint("CENTER")
            f:SetFrameStrata("DIALOG")
            f:SetClampedToScreen(true)
            f:SetMovable(true)
            f:EnableMouse(true)
            f:RegisterForDrag("LeftButton")
            f:SetScript("OnDragStart", f.StartMoving)
            f:SetScript("OnDragStop", f.StopMovingOrSizing)
            local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            title:SetPoint("TOP", 0, -5)
            title:SetText(L.REPORT_WINDOW_TITLE or "Overlord network report")
            local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
            scroll:SetPoint("TOPLEFT", 12, -32)
            scroll:SetPoint("BOTTOMRIGHT", -32, 42)
            local edit = CreateFrame("EditBox", nil, scroll)
            edit:SetMultiLine(true)
            edit:SetAutoFocus(false)
            edit:SetFontObject(ChatFontNormal)
            edit:SetWidth(700)
            edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() f:Hide() end)
            -- Read only: whatever is typed gives the report back.
            edit:SetScript("OnTextChanged", function(self, typed) if typed then self:SetText(f.text or "") end end)
            scroll:SetScrollChild(edit)
            f.edit = edit
            local selectAll = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
            selectAll:SetSize(240, 22)
            selectAll:SetPoint("BOTTOMLEFT", 12, 12)
            selectAll:SetText(L.REPORT_SELECT_ALL or "Select all (then Ctrl+C)")
            selectAll:SetScript("OnClick", function() edit:SetFocus() edit:HighlightText() end)
            f:SetScript("OnHide", function() edit:ClearFocus() end)
            if Overlord.UI and Overlord.UI.BindEscapeClose then
                Overlord.UI.BindEscapeClose(f, function(self) self:Hide() end)
            end
            SyncReport.frame = f
        end
        f.sheet, f.text = sheet, table.concat(sheet.lines, "\n")
        f.edit:SetText(f.text)
        if not refresh then f.edit:SetCursorPosition(0) end
        f:Show()
    end
    function SyncReport.Worst(a, b) return LEVEL_RANK[b] > LEVEL_RANK[a] and b or a end
    function SyncReport.Header(level, label)
        SyncReport.Print(GOLD .. "===== " .. (label or "Network status") .. ": |r" .. LEVEL_COLOR[level] .. LEVEL_WORD[level]
            .. "|r" .. GOLD .. " =====|r")
    end
    function SyncReport.Status(level, title, text)
        SyncReport.Print(ICON[level] .. " " .. LEVEL_COLOR[level] .. title .. "|r  " .. WHITE .. text .. "|r")
    end
    -- Nombre en rouge s'il est > 0, puis retour a la couleur de base de la ligne.
    local function hot(n, base)
        n = tonumber(n) or 0
        if n > 0 then return RED .. n .. "|r" .. base end
        return tostring(n)
    end
    local WORDS = { "refused", "evicted", "expired", "abandoned", "dropped" }
    function SyncReport.Detail(line, mode)
        local base, body = GREY, tostring(line or "")
        if mode == "relayKinds" then
            body = body:gsub("(%u+%*?) ([%d%.]+)/(%d+)/(%d+)", function(k, kb, ok, bad)
                return k .. " " .. kb .. "/" .. ok .. "/" .. hot(bad, base)
            end)
        elseif mode == "channelKinds" then
            body = body:gsub("(%u+%*?) (%d+)/(%d+)", function(k, bad, total)
                return k .. " " .. hot(bad, base) .. "/" .. total
            end)
        else
            for _, word in ipairs(WORDS) do
                body = body:gsub("(" .. word .. " )(%d+)", function(w, n) return w .. hot(n, base) end)
                body = body:gsub("(%d+)( " .. word .. ")", function(n, w) return hot(n, base) .. w end)
            end
        end
        local label, rest = body:match("^([^:|]+:)(.*)$")
        if label and body:sub(1, 2) ~= "  " then
            body = GOLD .. label .. "|r" .. base .. rest
        else
            body = base .. body
        end
        SyncReport.Print(body .. "|r")
    end
    function SyncReport.Title(text) SyncReport.Print(GOLD .. text .. "|r") end
end

-- /ov network: the summary (shared with the main panel indicator, NetworkHealth.lua)
-- and what concerns the map between the two factions. The relay's own counters, the
-- ranking catch-up and the 30 s of incoming packets are in /ov relay (2.0.2: one
-- report had grown past two screens).
function SyncReport.Network()
    local sync, net = Overlord.Sync, Overlord.Relay
    local R = SyncReport
    local overall, rows = "ok", {}
    if Overlord.NetworkHealth and Overlord.NetworkHealth.Compute then
        overall, rows = Overlord.NetworkHealth:Compute()
    end
    R.Header(overall)
    for _, row in ipairs(rows) do R.Status(row.level, row.title, row.text) end
    R.Title("Details:")
    local joins = Overlord.CallAnswer and Overlord.CallAnswer.stats
    if joins and joins.asked then
        R.Detail(string.format("Join towards a layer since login: %d asked; %d moved us, %d were on our layer already, %d left without a move; "
            .. "%d could not, %d not online, %d did not answer, %d searches found nobody. Asked of us and refused: %d (no longer there), %d (layer not lent), %d (no line or place left), %d (our leader cannot).",
            joins.asked, joins.moved, joins.same, joins.stuck, joins.no, joins.offline, joins.silent, joins.nobody, joins.gone, joins.lend, joins.busy, joins.group))
    end
    -- 1.4.0: each Forever ruleset runs its own campaign.
    local pools = Overlord.RealmPools
    if pools and pools.GetRuleset then
        R.Detail("Campaign: " .. pools:GetRuleset() .. " ruleset (pool " .. pools:GetOverlordPoolTag()
            .. ", channel OverlordF" .. pools:GetChannelSuffix() .. ")"
            .. (pools._rulesetAssumed and " ASSUMED: game rules and realm name gave no answer" or ""))
        R.Detail("Campaign detected from: " .. pools:DescribeDetection())
        if Overlord.RulesetMismatch then
            R.Detail("Campaign PAUSED: the game now says " .. tostring(Overlord.RulesetMismatch)
                .. " ruleset; nothing is sent or received until /reload")
        elseif Overlord.RulesetHold then
            R.Detail("Campaign HELD: Normal was read before the realm was known; nothing is sent or received until it is confirmed (60-90 s after login)")
        end
        if Overlord.DescribeCampaignWeek then R.Detail("Campaign week: " .. Overlord:DescribeCampaignWeek()) end
        if sync.IsChannelClosed and sync:IsChannelClosed() and not sync._channelRefusedAt then
            R.Detail("Channel: cannot be joined (tried again at login, /reload or on leaving an instance)")
        end
    end
    local guildLane = Overlord.GuildLane
    if guildLane and guildLane.GetDiagnostics then R.Detail(guildLane:GetDiagnostics()) end
    local directory = Overlord.ChannelDirectory
    if directory and directory.GetDiagnostics then R.Detail(directory:GetDiagnostics()) end
    -- 2.4.0: what the capture rules did since login (on hold, one timer, carried on, unseen attacker).
    local defense = Overlord.ZoneDefense
    if defense and defense.GetDiagnostics then R.Detail(defense:GetDiagnostics()) end
    if sync.GetEnemyCaptureFinalDiagnostics then R.Detail(sync:GetEnemyCaptureFinalDiagnostics()) end
    if sync.GetCrossFactionDiagnostics then
        for _, line in ipairs(sync:GetCrossFactionDiagnostics()) do R.Detail(line) end
    end
    if net and net.GetBridgeDiagnostics then
        for _, line in ipairs(net:GetBridgeDiagnostics()) do R.Detail(line) end
    end
    if sync.GetChannelOpDiagnostics then R.Detail(sync:GetChannelOpDiagnostics()) end
    local groupFinder = Overlord.GroupFinder
    if groupFinder and (groupFinder.messageErrors or 0) > 0 then
        R.Detail(string.format("PvP Groups: %d message errors (last: %s)", groupFinder.messageErrors,
            tostring(groupFinder.lastMessageError):sub(1, 160)))
    end
    R.Detail("More: /ov relay (relay queue, traffic by type, ranking catch-up, 30 s of incoming packets).")
end

-- /ov relay. Opt-in observation of actual incoming packets, independent of the relay's
-- preferred-route cache. No payloads, BattleTags or account IDs are displayed.
local networkProbeRunning = false
local function StartNetworkProbe()
    if networkProbeRunning then
        Overlord:PrintNotification("[Overlord] Network observation already running (30s).")
        return
    end
    networkProbeRunning = true
    local sheet = SyncReport.Begin()
    local counts, rows, order = {}, {}, {}
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("CHAT_MSG_ADDON")
    frame:RegisterEvent("BN_CHAT_MSG_ADDON")
    frame:SetScript("OnEvent", function(_, event, prefix, message, channel, sender)
        if Overlord.InstanceSuspended or IsInInstance() then return end
        -- 2.9.1 : aucune comparaison sur une valeur secrete.
        if canaccessvalue and (not canaccessvalue(prefix) or not canaccessvalue(message)
            or not canaccessvalue(channel) or not canaccessvalue(sender)) then return end
        if prefix ~= "OverlordF" or type(message) ~= "string" then return end
        local transport = event == "BN_CHAT_MSG_ADDON" and "BNET" or channel
        if type(transport) ~= "string" then return end
        if transport ~= "BNET" and Overlord.Sync:IsSenderLocalPlayer(sender) then return end
        counts[transport] = (counts[transport] or 0) + 1
        local name = sender
        if transport == "BNET" then
            name = "Battle.net contact"
            local getGameAccount = C_BattleNet and C_BattleNet.GetGameAccountInfoByID
            if getGameAccount then
                local ok, game = pcall(getGameAccount, sender)
                if ok and game and game.characterName then name = game.characterName end
            end
        end
        if type(name) ~= "string" then return end
        local key = transport .. ":" .. name
        local row = rows[key]
        if not row and #order < 100 then
            row = { name = name, transport = transport, count = 0 }
            rows[key] = row
            order[#order + 1] = row
        end
        if row then row.count = row.count + 1 end
    end)
    -- Le rapport ne doit jamais empecher la fermeture de la fenetre d'observation de 30 s
    -- (frame CHAT_MSG_ADDON enregistree plus haut) : une erreur est affichee, pas propagee.
    local reportOk, reportErr = pcall(function()
        local sync, net = Overlord.Sync, Overlord.Relay
        local R = SyncReport
        local relayStats = net and net.stats
        -- For debugging: grey, with any loss or refusal counter in red.
        R.Title("Relay and ranking catch-up (summary and map: /ov network):")
        if sync.GetSuspiciousSenderDiagnostics then R.Detail(sync:GetSuspiciousSenderDiagnostics()) end
        if sync.GetThirdPartyInflationDiagnostics then R.Detail(sync:GetThirdPartyInflationDiagnostics()) end
        if sync.GetHistoryCatchupDiagnostics then
            for _, line in ipairs(sync:GetHistoryCatchupDiagnostics()) do R.Detail(line) end
        end
        if sync.GetCatchupNeighbourDiagnostics then R.Detail(sync:GetCatchupNeighbourDiagnostics()) end
        if sync.GetPagedLeaderboardDiagnostics then R.Detail(sync:GetPagedLeaderboardDiagnostics()) end
        if sync.GetChannelKindDiagnostics then
            for i, line in ipairs(sync:GetChannelKindDiagnostics(12)) do
                R.Detail(line, i > 1 and "channelKinds" or nil)
            end
        end
        if net and net.GetKindDiagnostics then
            local lines = net:GetKindDiagnostics(12)
            for i, line in ipairs(lines) do
                R.Detail(line, (i > 1 and line:sub(1, 2) == "  ") and "relayKinds" or nil)
            end
        end
        if relayStats then
            R.Detail(string.format(
                "Relay since login: %d sent, %d received, %d dropped, %d refused then retried, %d channel copies skipped.",
                relayStats.sent or 0, relayStats.received or 0, relayStats.dropped or 0, relayStats.refused or 0,
                relayStats.channelSkipped or 0))
        end
        R.Detail("Network observation: 30s. Use /ov sync now.")
    end)
    SyncReport.sheet = nil
    if not reportOk then
        Overlord:PrintNotification("|cFFFF4444[Overlord]|r /ov relay report error: " .. tostring(reportErr))
        SyncReport.Add(sheet, "/ov relay report error: " .. tostring(reportErr))
    end
    pcall(SyncReport.ShowSheet, sheet)
    C_Timer.After(30, function()
        frame:UnregisterAllEvents()
        frame:SetScript("OnEvent", nil)
        networkProbeRunning = false
        local function emit(text)
            Overlord:PrintNotification(text)
            SyncReport.Add(sheet, text)
        end
        emit("|cFFFFD100[Overlord] Incoming Overlord packets (30s; includes fragments, not score changes):|r")
        local transports = {}
        for transport in pairs(counts) do transports[#transports + 1] = transport end
        table.sort(transports)
        for _, transport in ipairs(transports) do emit(transport .. " = " .. counts[transport]) end
        if #transports == 0 then emit("No packets observed. Try outside instances.") end
        if (counts.BNET or 0) > 0 then
            emit("Battle.net reception confirmed on this client.")
        else
            emit("No Battle.net reception here during this sample; upstream Battle.net remains possible.")
        end
        -- Prefer known opposite-faction senders in the bounded output. Faction
        -- is leaderboard metadata, not a Blizzard-authenticated observation.
        for _, row in ipairs(order) do
            local info = Overlord.Leaderboard and Overlord.Leaderboard:GetPlayerInfo(row.name)
            row.faction = info and info.faction or "?"
            row.enemy = (row.faction == "Horde" or row.faction == "Alliance")
                and row.faction ~= Overlord.PlayerFaction
        end
        table.sort(order, function(a, b)
            if a.enemy ~= b.enemy then return a.enemy end
            if a.count ~= b.count then return a.count > b.count end
            return a.transport .. a.name < b.transport .. b.name
        end)
        emit("Direct senders; faction from stored leaderboard metadata (may be stale):")
        for i = 1, math.min(15, #order) do
            local row = order[i]
            emit(string.format("%s [%s] %s x%d", row.name, row.faction, row.transport, row.count))
        end
        emit("Up to 15 senders shown; this does not identify earlier hops or validate payloads.")
        pcall(SyncReport.ShowSheet, sheet, true)
    end)
end

-- Opt-in profiler (/ov perf [seconds]): times every function of the Overlord
-- modules for a bounded window, prints any single call over 50 ms immediately,
-- then a top list, and restores the original functions. Off by default.
-- It also sums the Lua memory each call allocates (collectgarbage("count") before
-- and after, inclusive of nested calls; a GC step inside a call can only make the
-- figure smaller), to find what keeps refilling the addon's garbage.
local PERF_MODULES = {
    "ActionShortcut", "Button", "CaptureLease", "Combat", "FrontActivity", "Fronts",
    "General", "GeneralMap", "GeneralNameplate", "GeneralSync", "GroupFinder", "GroupFinderUI",
    "GuildKeep", "GuildKillAlert", "HallOfFameUI", "Leaderboard",
    "LeaderboardUI", "MapMarkers", "MostWanted", "NetworkHealth", "Outpost", "OutpostControl",
    "Popups", "Ressources", "SettingsPanel", "Shard", "Sync", "UI", "ZoneControl",
    "ZoneIndicator", "Zones", "Relay", "RankProof", "Ranks", "RanksUI",
    -- 2.3.0: the whisper mesh and the guild lane carry the data while the channel is refused.
    "ChannelDirectory", "GuildLane",
    -- 2.5.1: the Layers window and the action bar shortcut.
    "LayerJumper", "LifetimeUI", "CallAnswer", "ToolsUI",
    -- 2.7.0: the banner on the nameplate of an enemy capturer in sight.
    "CaptorSpot", "LayerGate",
    -- 2.8.0: Arena, ZoneDefense, MapWorldEmblems, CornerWidget, KillingBlows; 2.8.1: WarRoom, PersonalFeats.
    "Arena", "ZoneDefense", "MapWorldEmblems", "CornerWidget", "KillingBlows", "WarRoom", "PersonalFeats",
    -- 2.9.0: city leaders slain, all-time honorable kills and the catch-up they share.
    "CityBosses", "Lifetime", "SideBoards",
    -- 3.0.0: the moving front and what the map draws of it.
    "Campaign", "MapCampaign", "CampaignLog", "CampaignUI",
}
local PERF_SPIKE_MS = 50
local perfState = nil

local function PerfFinish(label, startedAt, startKb, sliced, ...)
    local state = perfState
    if state then
        if not sliced then state.depth = state.depth - 1 end
        local elapsed = debugprofilestop() - startedAt
        local allocated = math.max(0, collectgarbage("count") - startKb)
        -- Inside a coroutine the clock also runs while the worker is paused between
        -- frames: that is elapsed wall time, not one frame. Keep it apart.
        if sliced then label = label .. " (sliced, multi-frame)" end
        local row = state.stats[label]
        if not row then
            row = { calls = 0, total = 0, max = 0 }
            state.stats[label] = row
        end
        row.calls = row.calls + 1
        row.total = row.total + elapsed
        row.kb = (row.kb or 0) + allocated
        if elapsed > row.max then row.max = elapsed end
        -- Only the outermost call is reported live, so one freeze prints one line.
        if not sliced and elapsed >= PERF_SPIKE_MS and state.depth == 0 then
            state.spikes = state.spikes + 1
            Overlord:PrintNotification(string.format("|cFFFF4444[Overlord perf]|r %d ms  %s",
                math.floor(elapsed + 0.5), label))
        end
        -- The frame's total: a peak can be many small calls in one frame (a burst of
        -- messages), none slow on its own. Outermost calls only (nested ones are inside).
        if not sliced and state.depth == 0 then
            state.outerMs, state.outerKb = state.outerMs + elapsed, state.outerKb + allocated
            state.frameMs = state.frameMs + elapsed
            state.frameTop[label] = (state.frameTop[label] or 0) + elapsed
            state.frameCount[label] = (state.frameCount[label] or 0) + 1
        end
    end
    return ...
end

local function PerfWrap(label, fn)
    return function(...)
        local state = perfState
        if not state then return fn(...) end
        local sliced = coroutine.running() ~= nil
        if not sliced then state.depth = state.depth + 1 end
        return PerfFinish(label, debugprofilestop(), collectgarbage("count"), sliced, fn(...))
    end
end

local function StopPerf()
    local state = perfState
    if not state then return end
    perfState = nil
    for i = #state.wrapped, 1, -1 do
        local item = state.wrapped[i]
        if item.owner[item.key] == item.wrapper then item.owner[item.key] = item.original end
    end
    state.frame:SetScript("OnUpdate", nil)
    local rows = {}
    for label, row in pairs(state.stats) do
        rows[#rows + 1] = { label = label, calls = row.calls, total = row.total, max = row.max,
            kb = row.kb or 0 }
    end
    -- Multi-frame (sliced) timings are wall time: excluded from both rankings.
    local frameRows = {}
    for _, r in ipairs(rows) do
        if not r.label:find("(sliced", 1, true) then frameRows[#frameRows + 1] = r end
    end
    rows = frameRows
    -- 2.3.0: a report like /ov network (his request): a verdict per line, the detail below, and
    -- the copyable window. Thresholds: a frame lasts 16.7 ms at 60 fps; a call or a frame of
    -- ours over 50 ms is a freeze the player sees, over 16 ms a stutter.
    local R = SyncReport
    local seconds = math.max(1, (GetTime and GetTime() or state.startedAt) - state.startedAt)
    local sheet = R.Begin()
    local reportOk, reportErr = pcall(function()
        table.sort(rows, function(a, b) return a.max > b.max end)
        local slowest, heaviest = rows[1], state.heavy[1]
        local lines, overall = {}, "ok"
        local function verdict(level, title, text)
            lines[#lines + 1] = { level, title, text }
            overall = R.Worst(overall, level)
        end
        local worst = slowest and slowest.max or 0
        verdict(state.spikes > 0 and "bad" or (worst >= 16 and "warn" or "ok"), "Freezes",
            string.format("%d calls over %d ms in %ds; slowest %.1f ms%s", state.spikes, PERF_SPIKE_MS,
                math.floor(seconds + 0.5), worst, slowest and (" (" .. slowest.label .. ")") or ""))
        local frameMs = heaviest and heaviest.ms or 0
        verdict(frameMs >= PERF_SPIKE_MS and "bad" or (frameMs >= 16 and "warn" or "ok"), "Heaviest frame",
            string.format("%.1f ms of Overlord in one frame%s", frameMs,
                heaviest and (" (" .. heaviest.parts .. ")") or ""))
        local perSec = state.outerMs / seconds
        verdict(perSec >= 30 and "bad" or (perSec >= 10 and "warn" or "ok"), "Average load",
            string.format("%.1f ms per second (%.1f%% of one core)", perSec, perSec / 10))
        local kbSec = state.outerKb / seconds
        verdict(kbSec >= 500 and "bad" or (kbSec >= 100 and "warn" or "ok"), "Garbage",
            string.format("%.0f KB allocated per second (the game collects it later)", kbSec))
        -- The addon's memory, read once now (never in combat: it walks every addon).
        local update = UpdateAddOnMemoryUsage or (C_AddOns and C_AddOns.UpdateAddOnMemoryUsage)
        local usage = GetAddOnMemoryUsage or (C_AddOns and C_AddOns.GetAddOnMemoryUsage)
        if update and usage and not (InCombatLockdown and InCombatLockdown()) then
            local okUpdate = pcall(update)
            local okUsage, kb = pcall(usage, "Overlord")
            if okUpdate and okUsage and type(kb) == "number" then
                verdict("ok", "Overlord memory", string.format("%.1f MB right now", kb / 1024))
            end
        end
        R.Header(overall, "Performance")
        for _, line in ipairs(lines) do R.Status(line[1], line[2], line[3]) end
        R.Title("Details:")
        R.Detail("Slowest single calls in one frame (max ms / total ms / calls):")
        for i = 1, math.min(12, #rows) do
            local r = rows[i]
            R.Detail(string.format("  %.1f / %.0f / %d  %s", r.max, r.total, r.calls, r.label))
        end
        table.sort(rows, function(a, b) return a.total > b.total end)
        R.Detail("Most total time:")
        for i = 1, math.min(8, #rows) do
            local r = rows[i]
            R.Detail(string.format("  %.0f ms / %d calls  %s", r.total, r.calls, r.label))
        end
        table.sort(rows, function(a, b) return a.kb > b.kb end)
        R.Detail("Most memory allocated (KB, includes nested calls):")
        for i = 1, math.min(10, #rows) do
            local r = rows[i]
            if r.kb < 1 then break end
            R.Detail(string.format("  %.0f KB / %d calls  %s", r.kb, r.calls, r.label))
        end
        -- What the addon list's peaks are made of: the heaviest frames, with what ran in them.
        if #state.heavy > 0 then
            R.Detail("Heaviest frames (ms in Overlord: biggest calls ms x count):")
            for _, frame in ipairs(state.heavy) do
                R.Detail(string.format("  %.1f ms  %s", frame.ms, frame.parts))
            end
        end
        R.Detail(string.format("Timed %d functions for %ds; timing adds a little to every call it measures.",
            #state.wrapped, math.floor(seconds + 0.5)))
    end)
    SyncReport.sheet = nil
    if not reportOk then
        Overlord:PrintNotification("|cFFFF4444[Overlord]|r /ov perf report error: " .. tostring(reportErr))
        SyncReport.Add(sheet, "/ov perf report error: " .. tostring(reportErr))
    end
    pcall(SyncReport.ShowSheet, sheet)
end

-- At each frame's end: keep the three heaviest frames of the window (what ran in each,
-- biggest first), then start the next frame's sums.
local function PerfCloseFrame(state)
    local ms = state.frameMs
    local heavy = state.heavy
    if ms > 0 and (#heavy < 3 or ms > heavy[#heavy].ms) then
        local parts = {}
        for label, spent in pairs(state.frameTop) do parts[#parts + 1] = { label = label, ms = spent } end
        table.sort(parts, function(a, b) return a.ms > b.ms end)
        local text = {}
        for i = 1, math.min(4, #parts) do
            text[i] = string.format("%s %.1f x%d", parts[i].label, parts[i].ms, state.frameCount[parts[i].label] or 1)
        end
        if #parts > 4 then text[#text + 1] = string.format("+%d more", #parts - 4) end
        heavy[#heavy + 1] = { ms = ms, parts = table.concat(text, ", ") }
        table.sort(heavy, function(a, b) return a.ms > b.ms end)
        if #heavy > 3 then heavy[4] = nil end
    end
    if ms > 0 then
        state.frameMs = 0
        for label in pairs(state.frameTop) do state.frameTop[label] = nil end
        for label in pairs(state.frameCount) do state.frameCount[label] = nil end
    end
end

local function StartPerf(seconds)
    if perfState then
        Overlord:PrintNotification("[Overlord perf] Already running. /ov perf stop to end it now.")
        return
    end
    local state = { stats = {}, wrapped = {}, depth = 0, frame = CreateFrame("Frame"),
        frameMs = 0, frameTop = {}, frameCount = {}, heavy = {},
        spikes = 0, outerMs = 0, outerKb = 0, startedAt = GetTime and GetTime() or 0 }
    local function wrapTable(owner, prefix)
        if type(owner) ~= "table" then return end
        for key, value in pairs(owner) do
            if type(value) == "function" and type(key) == "string" then
                local wrapper = PerfWrap(prefix .. key, value)
                state.wrapped[#state.wrapped + 1] = { owner = owner, key = key, original = value, wrapper = wrapper }
            end
        end
    end
    wrapTable(Overlord, "Core:")
    for _, name in ipairs(PERF_MODULES) do
        local module = Overlord[name]
        -- Frames and Blizzard objects are skipped: only plain module tables.
        if type(module) == "table" and not module.GetObjectType then wrapTable(module, name .. ":") end
    end
    for _, item in ipairs(state.wrapped) do item.owner[item.key] = item.wrapper end
    -- An error inside a timed call skips PerfFinish; never let depth drift across frames.
    -- Once a frame: that frame's sums are closed too.
    state.frame:SetScript("OnUpdate", function()
        if perfState then
            perfState.depth = 0
            PerfCloseFrame(perfState)
        end
    end)
    perfState = state
    Overlord:PrintNotification(string.format(
        "[Overlord perf] Timing %d functions for %ds. Calls over %d ms print here.",
        #state.wrapped, seconds, PERF_SPIKE_MS))
    C_Timer.After(seconds, function()
        if perfState == state then StopPerf() end
    end)
end

-- /ov perf mem (2.5.2): what holds Overlord's memory, measured once in the real game. One walk
-- of every table reachable from Overlord and its saves, spread over frames (never inside a
-- pairs loop, so a table changed meanwhile cannot break it); each object charged to the first
-- part reaching it (the saves first, then each module's fields), sizes estimated as Lua 5.1
-- lays them out. Then the frames met on the way, walked last as one part: Overlord's own, with
-- their fields, children and regions. Ours = not forbidden, and up its parents an Overlord name
-- comes before any other name (UIParent ends the climb; another named parent, a Blizzard
-- window, map canvas or nameplate, means Blizzard's: never entered, so our unnamed frames
-- under Blizzard windows are not counted; a frame without parent is taken as ours, as our
-- event frames are). Functions and the code are not measured: the
-- gap to the addon's total is theirs, the module locals' without a probe and the frames' never
-- reached.
local memWalk = nil
-- (The files' probes, taken once here: no other addon can read them afterwards.)
local memoryParts = type(Overlord._TakeMemoryParts) == "function" and Overlord._TakeMemoryParts() or nil
Overlord._TakeMemoryParts = nil
local function StartMemoryWalk()
    if memWalk then
        Overlord:PrintNotification("[Overlord perf] Memory walk already running.")
        return
    end
    if (InCombatLockdown and InCombatLockdown()) or Overlord.InstanceSuspended or (IsInInstance and IsInInstance()) then
        Overlord:PrintNotification("[Overlord perf] Memory walk: out of combat and out of instances only.")
        return
    end
    local parts, seen = {}, {}
    local frames, frameMet = {}, {}
    local function widget(t) return type(rawget(t, 0)) == "userdata" end
    local function meet(w)
        if not frameMet[w] then frameMet[w] = true; frames[#frames + 1] = w end
    end
    local function add(label, value)
        if type(value) == "table" then
            if widget(value) then meet(value)
            else parts[#parts + 1] = { label = label, value = value, bytes = 0 } end
        end
    end
    if type(OverlordDB) == "table" then
        for key, value in pairs(OverlordDB) do add("DB." .. tostring(key), value) end
    end
    for key, module in pairs(Overlord) do
        if type(module) == "table" and not widget(module) then
            for field, value in pairs(module) do add(tostring(key) .. "." .. tostring(field), value) end
        elseif type(module) == "table" then
            meet(module)
        end
    end
    -- Each file's own tables (MemoryParts, at the end of each file), after the modules' fields.
    local fileParts = {}
    for label, probe in pairs(memoryParts or (type(Overlord.MemoryParts) == "table" and Overlord.MemoryParts) or {}) do
        local ok, found = pcall(probe)
        if ok and type(found) == "table" then
            for name, value in pairs(found) do fileParts[#fileParts + 1] = { tostring(label):gsub("#%d+$", "") .. ":" .. tostring(name), value } end
        end
    end
    table.sort(fileParts, function(a, b) return a[1] < b[1] end)
    for _, item in ipairs(fileParts) do add(item[1], item[2]) end
    add("Overlord (rest)", Overlord)
    add("OverlordDB (rest)", OverlordDB)
    -- (The addon's total is read before the walk: its own bookkeeping would count in it after.
    -- A full collect first, so it is what the addon really holds: a short freeze, only here.)
    collectgarbage("collect")
    local total
    local update = UpdateAddOnMemoryUsage or (C_AddOns and C_AddOns.UpdateAddOnMemoryUsage)
    local usage = GetAddOnMemoryUsage or (C_AddOns and C_AddOns.GetAddOnMemoryUsage)
    if update and usage and pcall(update) then
        local ok, kb = pcall(usage, "Overlord")
        if ok and type(kb) == "number" then total = kb * 1024 end
    end
    -- (A slice ends on 4 ms of work, or every 4,000 tables without a fine clock.)
    local clock = debugprofilestop
    local state = { objects = 0, sliceAt = 0 }
    local function due(n, every)
        if clock then return n % 32 == 0 and clock() - state.sliceAt >= 4 end
        return n % every == 0
    end
    memWalk = state
    local function size(part)
        local stack, n, bytes = { part.value }, 1, 0
        local function visit(x)
            local kind = type(x)
            if kind == "string" then
                if not seen[x] then seen[x] = true; bytes = bytes + 24 + #x end
            elseif kind == "table" and not seen[x] then
                if widget(x) then
                    meet(x)
                else
                    n = n + 1
                    stack[n] = x
                end
            end
        end
        while n > 0 do
            local t = stack[n]
            stack[n], n = nil, n - 1
            if not seen[t] then
                seen[t] = true
                local arr, hash = #t, 0
                for k, v in pairs(t) do
                    if not (type(k) == "number" and k >= 1 and k <= arr and k % 1 == 0) then hash = hash + 1 end
                    visit(k)
                    visit(v)
                end
                local slots = 1
                while slots < hash do slots = slots * 2 end
                bytes = bytes + 40 + arr * 16 + (hash > 0 and slots * 40 or 0)
                state.objects = state.objects + 1
                if due(state.objects, 4000) then coroutine.yield() end
            end
        end
        part.bytes = part.bytes + bytes
    end
    -- (Any error, or a missing method, reads as "not ours".)
    local function call(w, method)
        local fn = rawget(w, method) or w[method]
        if type(fn) ~= "function" then return false end
        return pcall(fn, w)
    end
    local function pack(fn, w) return { fn(w) } end
    local function mine(w)
        local ok, forbidden = call(w, "IsForbidden")
        if not ok or forbidden then return false end
        local node = w
        for _ = 1, 30 do
            local okName, name = call(node, "GetName")
            if not okName then return false end
            if type(name) == "string" then return name:find("^Overlord") ~= nil end
            local okParent, parent = call(node, "GetParent")
            if not okParent then return false end
            if parent == nil or parent == UIParent then return true end
            if type(parent) ~= "table" then return false end
            node = parent
        end
        return false
    end
    local framePart = { label = "Frames (Overlord's, fields included)", bytes = 0, count = 0 }
    local FRAME_MAX = 50000
    local co = coroutine.create(function()
        for _, part in ipairs(parts) do size(part) end
        -- (Frames last: whatever a part already reached stays that part's.)
        local i = 1
        while i <= #frames and framePart.count < FRAME_MAX do
            local w = frames[i]
            i = i + 1
            if mine(w) then
                framePart.count = framePart.count + 1
                framePart.value = w
                size(framePart)
                for _, getter in ipairs({ "GetChildren", "GetRegions" }) do
                    local fn = w[getter]
                    local ok, list = false, nil
                    if type(fn) == "function" then ok, list = pcall(pack, fn, w) end
                    if ok and list then for _, child in ipairs(list) do if type(child) == "table" then meet(child) end end end
                end
            end
            -- (Every frame looked at counts, ours or not.)
            if due(i, 500) then coroutine.yield() end
        end
        framePart.value = nil
        if framePart.count > 0 then parts[#parts + 1] = framePart end
    end)
    local function report()
        memWalk = nil
        table.sort(parts, function(a, b) return a.bytes > b.bytes end)
        local reached = 0
        for _, part in ipairs(parts) do reached = reached + part.bytes end
        local R = SyncReport
        local sheet = R.Begin()
        pcall(function()
            R.Header("ok", "Memory")
            R.Status("ok", "Overlord memory", total and string.format("%.1f MB held (after a full collect)", total / 1048576) or "unknown")
            R.Status("ok", "Reached tables", string.format("%.1f MB in %d tables", reached / 1048576, state.objects))
            R.Status("ok", "Frames", string.format("%d of Overlord's: %.1f MB with their fields (in the total above)%s",
                framePart.count, framePart.bytes / 1048576, framePart.count >= FRAME_MAX and ", more not walked" or ""))
            if total then
                R.Status("ok", "Not reached", string.format("%.1f MB (code, functions, module locals, frames never reached)",
                    math.max(0, total - reached) / 1048576))
            end
            R.Title("Details:")
            R.Detail("Biggest parts (MB, each object counted once, for the first part reaching it):")
            for i = 1, math.min(25, #parts) do
                local part = parts[i]
                if part.bytes < 51200 then break end
                R.Detail(string.format("  %.2f  %s", part.bytes / 1048576, part.label))
            end
        end)
        SyncReport.sheet = nil
        pcall(SyncReport.ShowSheet, sheet)
    end
    local function step()
        if memWalk ~= state then return end
        if (InCombatLockdown and InCombatLockdown()) or Overlord.InstanceSuspended then
            memWalk = nil
            Overlord:PrintNotification("[Overlord perf] Memory walk stopped (combat or instance).")
            return
        end
        if clock then state.sliceAt = clock() end
        local ok, err = coroutine.resume(co)
        if not ok then
            memWalk = nil
            Overlord:PrintNotification("[Overlord perf] Memory walk error: " .. tostring(err))
        elseif coroutine.status(co) == "dead" then
            report()
        else
            C_Timer.After(0, step)
        end
    end
    Overlord:PrintNotification("[Overlord perf] Measuring memory over a few seconds...")
    C_Timer.After(0, step)
end

local function ShowHelp()
    Overlord:PrintNotification(L.HELP_HEADER)
    Overlord:PrintNotification(L.HELP_SHOW)
    Overlord:PrintNotification(L.HELP_HIDE)
    Overlord:PrintNotification(L.HELP_TOGGLE)
    Overlord:PrintNotification(L.HELP_STATUS)
    Overlord:PrintNotification(L.HELP_ZONES)
    Overlord:PrintNotification(L.HELP_WHERE)
    Overlord:PrintNotification(L.HELP_START)
    Overlord:PrintNotification(L.HELP_LB)
    Overlord:PrintNotification(L.HELP_SYNC)
    Overlord:PrintNotification(L.HELP_MAP)
    Overlord:PrintNotification(L.HELP_NETWORK)
    if L.HELP_GUILD_LANE then Overlord:PrintNotification(L.HELP_GUILD_LANE) end
    Overlord:PrintNotification(L.HELP_SCALE)
    Overlord:PrintNotification(L.HELP_GUIDE)
    if L.HELP_GUILD_KILLS then Overlord:PrintNotification(L.HELP_GUILD_KILLS) end
    if L.HELP_TOOLS then Overlord:PrintNotification(L.HELP_TOOLS) end
    if L.HELP_BATTLES then Overlord:PrintNotification(L.HELP_BATTLES) end
    if L.HELP_MARK then Overlord:PrintNotification(L.HELP_MARK) end
    if L.HELP_GROUPS then Overlord:PrintNotification(L.HELP_GROUPS) end
    if L.HELP_CALLS then Overlord:PrintNotification(L.HELP_CALLS) end
    if L.HELP_WARROOM then Overlord:PrintNotification(L.HELP_WARROOM) end
    Overlord:PrintNotification(L.HELP_FOOTER)
end

-- Affiche le statut de toutes les zones
local function ShowStatus()
    Overlord:PrintNotification(L.STATUS_HEADER)
    
    for _, zone in ipairs(Overlord.ZoneDatabase) do
        local statusIcon = ""
        local statusText = ""
        local color = ""
        
        local pf = Overlord.PlayerFaction
        local ef = Overlord.Zones:GetEnemyFaction()
        if zone.status == "in_progress" then
            local elapsed = zone.holdTimeElapsed or 0
            statusIcon = "[~]"
            statusText = string.format(L.STATUS_IN_PROGRESS,
                math.floor(elapsed / 60), 
                math.floor(elapsed % 60))
            color = "|cFFFFD100"
        elseif pf and zone.owner == pf then
            statusIcon = "[" .. pf:sub(1,1) .. "]"
            statusText = pf:upper()
            color = "|cFF4488FF"
        elseif ef and zone.owner == ef then
            statusIcon = "[" .. ef:sub(1,1) .. "]"
            statusText = ef:upper()
            color = "|cFFFF4444"
        elseif zone.status == "available" then
            statusIcon = "[!]"
            statusText = L.STATUS_AVAILABLE
            color = "|cFFFFFF00"
        else
            statusIcon = "[X]"
            statusText = L.STATUS_LOCKED
            color = "|cFF9D9D9D"
        end
        
        Overlord:PrintNotification(string.format("%s %s%s|r : %s", statusIcon, color, zone.name, statusText))
    end
    
    local captured = Overlord.Zones:GetCapturedCount()
    local total = Overlord.Zones:GetTotalCount()
    local pct = total > 0 and math.floor((captured / total) * 100) or 0
    
    Overlord:PrintNotification(L.STATUS_FOOTER)
    Overlord:PrintNotification(string.format("|cFF00FF00" .. L.STATUS_TOTAL .. "|r", captured, total, pct))
end

-- Diagnostic barre domination hebdo v2 : victoires + depenses de bois par faction.
local function ShowDominationDebug()
    if not OverlordDB then
        Overlord:PrintNotification("|cFFFF0000[Overlord]|r " .. L.NOT_INITIALIZED)
        return
    end
    local allyPct, hordePct, victoriesA, victoriesH = 50, 50, 0, 0
    if Overlord.GetDominationBarScore then
        allyPct, hordePct, victoriesA, victoriesH = Overlord:GetDominationBarScore()
    end
    local function FmtPct(v)
        local s = string.format("%.2f", (v or 0) * 100)
        if Overlord.UsesCommaDecimalLocale and Overlord.UsesCommaDecimalLocale() then
            s = s:gsub("%.", ",")
        end
        return s
    end
    Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. (L.DOM_DEBUG_HEADER or "Weekly domination:"))
    Overlord:PrintNotification(string.format(
        L.DOM_DEBUG_COUNTS or "A: %d victories / H: %d victories | bar: %s / %s",
        victoriesA, victoriesH, FmtPct(allyPct / 100), FmtPct(hordePct / 100)))
end

-- Diagnostic pin avant-poste sur carte monde (Warchief's Watch / Durotar, etc.).
local function ShowOutpostMapDebug()
    if not OverlordDB then
        Overlord:PrintNotification("|cFFFF0000[Overlord]|r " .. L.NOT_INITIALIZED)
        return
    end
    local mapID
    if WorldMapFrame and WorldMapFrame.GetMapID then
        local ok, mid = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
        if ok then mapID = mid end
    end
    if not mapID and C_Map and C_Map.GetBestMapForUnit then
        local ok, mid = pcall(C_Map.GetBestMapForUnit, "player")
        if ok then mapID = mid end
    end
    local frontOverlay = Overlord.Fronts and mapID
        and Overlord.Fronts:ResolveFrontByOverlayMapID(mapID)
    local frontMap = Overlord.Fronts and mapID
        and Overlord.Fronts:ResolveFrontByMapID(mapID)
    local activeId = Overlord.Fronts and Overlord.Fronts.activeFrontId or "?"
    local sites = (Overlord.Outpost and mapID and activeId ~= "?")
        and Overlord.Outpost:GetSitesOnMap(mapID, activeId) or {}
    Overlord:PrintNotification("|cFFFFD100[Overlord]|r Outpost map debug:")
    Overlord:PrintNotification(string.format("  mapID=%s | front actif=%s | overlay=%s | map=%s | sites=%d",
        tostring(mapID or "?"), tostring(activeId),
        frontOverlay and frontOverlay.id or "nil",
        frontMap and frontMap.id or "nil",
        #sites))
    if Overlord.Outpost and activeId ~= "?" then
        for _, site in pairs(Overlord.Outpost:GetSitesForFront(activeId)) do
            local geom = Overlord.Outpost:GetGeometryMapID(site)
            Overlord:PrintNotification(string.format("  %s geom=%s center=%.1f,%.1f",
                tostring(site.siteKey), tostring(geom),
                site.center and site.center[1] or 0, site.center and site.center[2] or 0))
        end
    end
end

-- /ov scale [valeur] : echelle panneau + classement (paliers 0.1, plage 0.8-1.2)
local function RunScaleCommand(args)
    if not Overlord.UI or not OverlordDB or not OverlordDB.config then
        Overlord:PrintNotification("|cFFFF0000[Overlord]|r " .. L.NOT_INITIALIZED)
        return
    end
    local lo, hi = 0.8, 1.2
    local raw = args[2] and tostring(args[2]):gsub(",", ".")
    local v = raw and tonumber(raw)
    if not v then
        local s = Overlord.UI:GetEffectiveUiScale()
        Overlord:PrintNotification(string.format("|cFF00FF00[Overlord]|r " .. L.SCALE_CURRENT, s, lo, hi))
        return
    end
    if v > 2 then
        v = v / 100
    end
    v = math.max(lo, math.min(hi, v))
    v = math.floor(v * 10 + 0.5) / 10
    OverlordDB.config.uiScale = v
    Overlord.UI:ApplyUiScale()
    Overlord.UI:UpdateUiScaleSlider()
    Overlord:PrintNotification(string.format("|cFF00FF00[Overlord]|r " .. L.SCALE_SET, v))
end

-- Read-only evidence: distinguishes an unloaded save from a campaign rollover.
local function ShowPersistenceStatus()
    local function emit(message)
        Overlord:PrintNotification("|cFFFFD100[Overlord:persistence]|r " .. message)
    end
    local function totals(bucket)
        local kills, captures = 0, 0
        for _, n in pairs(type(bucket.kills) == "table" and bucket.kills or {}) do
            kills = kills + math.max(0, tonumber(n) or 0)
        end
        for _, n in pairs(type(bucket.captureCount) == "table" and bucket.captureCount
            or type(bucket.captureCounts) == "table" and bucket.captureCounts or {}) do
            captures = captures + math.max(0, tonumber(n) or 0)
        end
        return tostring(kills) .. " kills, " .. tostring(captures) .. " captures"
    end
    local db = OverlordDB or {}
    emit("Save at login: " .. tostring(Overlord.SavedVariablesLoadedAtLogin))
    emit("Campaign at login: " .. tostring(Overlord.SavedVariablesCampaignAtLogin)
        .. "; active: " .. tostring(db.lastResetTimestamp))
    emit("Active: " .. totals(db.leaderboard or {}))
    local latest
    for _, row in pairs(db.history or {}) do
        if type(row) == "table" and (not latest
            or (tonumber(row.campaignStart) or 0) > (tonumber(latest.campaignStart) or 0)) then
            latest = row
        end
    end
    if latest then emit("Latest archive: " .. tostring(latest.campaignStart) .. "; " .. totals(latest)) end
    if Overlord.SavedVariablesLoadedAtLogin == false then
        emit("No save loaded (first login or beta loader issue). Network sync can recover shared scores.")
    end
end

-- Handler principal des commandes
local function CommandHandler(msg)
    local args = {}
    for word in string.gmatch(msg, "%S+") do
        table.insert(args, word)
    end
    
    local cmd = args[1] and string.lower(args[1]) or nil
    if cmd == "persistence" then ShowPersistenceStatus(); return end
    
    if not cmd or cmd == "help" then
        ShowHelp()
        return
    end

    if not Overlord.IsInitialized then
        Overlord:PrintNotification("|cFFFF0000[Overlord]|r " .. L.NOT_INITIALIZED)
        return
    end

    -- Commandes lecture seule autorisees en instance (status, lb, hide)
    if Overlord.InstanceSuspended then
        if cmd == "status" then ShowStatus(); return
        elseif cmd == "dom" or cmd == "domination" then ShowDominationDebug(); return
        elseif cmd == "hide" then if Overlord.UI then Overlord.UI:Hide() end; return
        elseif cmd == "lb" or cmd == "leaderboard" then
            if Overlord.LeaderboardUI then Overlord.LeaderboardUI:Toggle() end; return
        elseif cmd == "scale" then
            RunScaleCommand(args)
            return
        elseif cmd == "perf" and args[2] == "stop" then
            -- (A profiler started outside must be stoppable in here: it times every call.)
            StopPerf()
            return
        end
        Overlord:PrintNotification("|cFF00FF00[Overlord]|r " .. L.DISABLED_IN_INSTANCE)
        return
    end

    if cmd == "show" then
        if Overlord.UI then Overlord.UI:Show() end

    elseif cmd == "guide" or cmd == "helpme" then
        if Overlord.Popups then Overlord.Popups:ShowQuickGuide() end

    elseif cmd == "hide" then
        if Overlord.UI then Overlord.UI:Hide() end
        
    elseif cmd == "toggle" then
        if Overlord.UI then Overlord.UI:Toggle() end
        
    elseif cmd == "status" then
        ShowStatus()

    elseif cmd == "dom" or cmd == "domination" then
        ShowDominationDebug()

    elseif cmd == "outpost" then
        ShowOutpostMapDebug()
        
    elseif cmd == "zones" then
        if Overlord.MapMarkers then Overlord.MapMarkers:ShowAvailableZones() end
        
    elseif cmd == "where" then
        if Overlord.ZoneIndicator then Overlord.ZoneIndicator:Toggle() end

    elseif cmd == "front" then
        ShowFrontDebug()

    elseif cmd == "shard" then
        ShowShardDebug()

    elseif cmd == "layer" or cmd == "layers" then
        -- 2.7.0: the Layers OL window (how the codes Overlord gives to layers work).
        if Overlord.LayerJumper then Overlord.LayerJumper:HandleCommand(args) end

    elseif cmd == "tools" or cmd == "outils" then
        if Overlord.ToolsUI then Overlord.ToolsUI:Toggle() end

    elseif cmd == "campaign" or cmd == "campagne" then
        if Overlord.CampaignUI then Overlord.CampaignUI:Toggle() end

    elseif cmd == "battles" or cmd == "battle" then
        if Overlord.BattleReportUI then Overlord.BattleReportUI:Toggle() end

    elseif cmd == "mark" then
        if Overlord.MostWanted then
            Overlord.MostWanted:HandleMark(args[2] and table.concat(args, " ", 2) or nil)
        end

    elseif cmd == "groups" or cmd == "group" then
        if Overlord.GroupFinder then Overlord.GroupFinder:HandleCommand(args) end

    elseif cmd == "horn" or cmd == "coming" or cmd == "join" then
        if Overlord.CallAnswer then Overlord.CallAnswer:OnKey(cmd) end

    elseif cmd == "sos" then
        if Overlord.HelpCall then Overlord.HelpCall:Call() end

    elseif cmd == "war" or cmd == "warroom" then
        if Overlord.WarRoom and Overlord.WarRoom.Toggle then Overlord.WarRoom:Toggle("warroom") end

    elseif cmd == "myguild" or cmd == "maguilde" then
        if Overlord.GuildHallUI and Overlord.GuildHallUI.Toggle then Overlord.GuildHallUI:Toggle() end

    elseif cmd == "watch" then
        local wr = Overlord.WarRoom
        if wr then
            local typed = args[2] and table.concat(args, " ", 2) or nil
            if typed and typed ~= "" then
                local key = wr.ResolveSiteKey and wr:ResolveSiteKey(typed)
                if key then
                    wr:ToggleWatchSite(key)
                else
                    Overlord:PrintNotification(string.format(wr.T("WR_WATCH_UNKNOWN"), typed,
                        table.concat(wr:KnownSiteKeys(), ", ")))
                end
            else
                wr:Show("warroom")
            end
        end

    elseif cmd == "proof" then
        if Overlord.RankProof and Overlord.RankProof.HandleCommand then Overlord.RankProof:HandleCommand() end

    elseif cmd == "guildkills" then
        if Overlord.GuildKillAlert then Overlord.GuildKillAlert:HandleCommand(args) end

    elseif cmd == "map" or cmd == "carte" then
        -- /ov map : mode suivant (complet, compact, cercles seuls, masque) ;
        -- /ov map compact|full|circles|off : ce mode.
        -- /ov map war : le mode campagne des deux continents (3.0.0).
        -- /ov map button : affiche ou masque le bouton du coin de la carte (2.3.2).
        local mm = Overlord.MapMarkers
        local sub = string.lower(args[2] or "")
        if (sub == "button" or sub == "bouton") and mm and mm.SetMapModeButtonShown then
            local shown = not mm:IsMapModeButtonShown()
            mm:SetMapModeButtonShown(shown)
            Overlord:PrintNotification("[Overlord] " .. (shown and (L.MAP_BUTTON_SHOWN or "Map button shown.")
                or (L.MAP_BUTTON_HIDDEN or "Map button hidden. To bring it back: the map's Filters menu, the options or /ov map button.")))
        elseif (sub == "war" or sub == "guerre") and mm and mm.SetCampaignMapOn then
            local on = not mm:IsCampaignMapOn()
            mm:SetCampaignMapOn(on)
            Overlord:PrintNotification(string.format("[Overlord] %s: %s", L.TOOLS_MAP or "Campaign mode on the map",
                on and (L.TOOLS_ON or "On") or (L.TOOLS_OFF or "Off")))
        elseif mm and mm.SetWorldMapDisplayMode then
            local named = ({ full = "full", on = "full", complet = "full", compact = "compact",
                circles = "circles", cercles = "circles",
                hidden = "hidden", off = "hidden", masque = "hidden" })[sub]
            mm:SetWorldMapDisplayMode(named or mm:GetNextWorldMapDisplayMode())
            Overlord:PrintNotification("[Overlord] " .. string.format(L.MAP_MODE_STATUS or "World map display: %s",
                mm.GetWorldMapModeText(mm:GetWorldMapDisplayMode())))
        end

    elseif cmd == "network" or cmd == "reseau" then
        local sheet = SyncReport.Begin()
        local reportOk, reportErr = pcall(SyncReport.Network)
        SyncReport.sheet = nil
        if not reportOk then
            Overlord:PrintNotification("|cFFFF4444[Overlord]|r /ov network report error: " .. tostring(reportErr))
            SyncReport.Add(sheet, "/ov network report error: " .. tostring(reportErr))
        end
        pcall(SyncReport.ShowSheet, sheet)

    elseif cmd == "relay" or cmd == "relais" then
        StartNetworkProbe()

    elseif cmd == "guild" or cmd == "guilde" then
        -- 2.1.1: the player's own guild messages (what is heard from others stays read).
        local guildLane = Overlord.GuildLane
        local choice = string.lower(args[2] or "")
        if guildLane and (choice == "on" or choice == "off") then guildLane:SetSwitchedOff(choice == "off") end
        if guildLane then
            Overlord:PrintNotification("[Overlord] " .. (guildLane:IsSwitchedOff() and L.GUILD_LANE_OFF or L.GUILD_LANE_ON))
        end

    elseif cmd == "perf" then
        if args[2] == "stop" then
            StopPerf()
        elseif args[2] == "mem" then
            StartMemoryWalk()
        else
            local seconds = math.floor(tonumber(args[2]) or 60)
            StartPerf(math.max(10, math.min(600, seconds)))
        end
        
    elseif cmd == "start" then
        local zoneInput = args[2]
        if not zoneInput then
            Overlord:PrintNotification("|cFFFF0000[Overlord]|r " .. L.USAGE_START)
            return
        end

        local zoneId = ResolveZoneAlias(zoneInput)
        local zone = Overlord.Zones:GetZone(zoneId)

        if not zone then
            Overlord:PrintNotification("|cFFFF0000[Overlord]|r " .. string.format(L.ZONE_UNKNOWN, zoneInput))
            return
        end

        if zone.status ~= "available" and zone.status ~= "in_progress" then
            Overlord:PrintNotification(string.format("|cFFFF0000[Overlord]|r " .. L.ZONE_NOT_AVAILABLE, zone.name))
            return
        end

        -- Verifie que le joueur est physiquement dans la zone
        local playerZone = Overlord.Zones:GetCurrentPlayerZone()
        if not playerZone or playerZone.id ~= zone.id then
            Overlord:PrintNotification(string.format("|cFFFFD100[Overlord]|r " .. L.MUST_BE_IN_ZONE,
                zone.name, zone.center[1], zone.center[2]))
            return
        end

        if not Overlord.Zones:IsZoneAvailable(zone.id) then
            local rules = Overlord.Zones:IsTruceRetired() and L.CAPTURE_BLOCKED_RULES_NOTRUCE or L.CAPTURE_BLOCKED_RULES
            Overlord:PrintNotification(string.format("|cFFFF0000[Overlord]|r " .. rules, zone.name))
            return
        end

        -- The usual 1 s check starts it, with all its guards (PvP flag, mount, death,
        -- an ally's capture already running, the entry snapshot grace); starting by
        -- hand skipped them all.
        Overlord.ZoneControl:StartManually(zone)
        Overlord:MarkDirty()
        if Overlord.UI then Overlord.UI:RequestRefresh() end
        
    elseif cmd == "lb" or cmd == "leaderboard" then
        if Overlord.LeaderboardUI then Overlord.LeaderboardUI:Toggle() end

    elseif cmd == "debugkill" then
        if not (OverlordDB and OverlordDB.config and OverlordDB.config.debug) then
            Overlord:PrintNotification("|cFFFF0000[Overlord]|r Kill debug requires debug mode.")
            return
        end
        if Overlord.Combat then
            Overlord.Combat:SetDebugKill(true)
        end
        return

    elseif cmd == "resetpos" then
        if OverlordDB then
            OverlordDB.panelPos = nil
            OverlordDB.panelAnchor = nil
            OverlordDB.helpAlertPos = nil
        end
        if Overlord.UI then
            Overlord.UI:ResetPosition()
        end
        Overlord:PrintNotification("|cFF00FF00[Overlord]|r " .. L.POS_RESET)

    elseif cmd == "scale" then
        RunScaleCommand(args)

    elseif cmd == "sync" then
        if Overlord.Sync then
            -- Cible canonique Blizzard Nom-Royaume (ex. "Melicole-Hyjal").
            local target = args[2] and table.concat(args, " ", 2) or nil
            if target and target ~= "" then
                -- Seule une action explicite peut demander l'historique complet, et
                -- OnSyncRequest ne l'honore qu'en transport direct.
                local sent = Overlord.Sync:SendWhisper(
                    "SR", Overlord.Sync:GetSRPayload("F"), target)
                if sent and Overlord.Sync.ExpectDirectFullLeaderboardResponse then
                    Overlord.Sync:ExpectDirectFullLeaderboardResponse(target)
                end
                Overlord:PrintNotification(string.format("|cFF00FF00[Overlord]|r " .. L.SYNC_WHISPER_SENT, target))
            else
                -- Trois vagues territoriales legeres ; la derniere ajoute UNE demande
                -- historique complete au lieu de provoquer un dump chez tous les pairs.
                for i = 1, 3 do
                    local firstWave = i == 1
                    C_Timer.After((i - 1) * 2, function()
                        if not Overlord.InstanceSuspended then
                            Overlord.Sync:SendSyncRequest()
                            if i == 3 and Overlord.Sync.BroadcastToRelay then
                                Overlord.Sync:BroadcastToRelay("SR", Overlord.Sync:GetSRPayload("F"))
                            end
                            -- La premiere vague interroge aussi directement chaque porteur
                            -- de timer GK deja prouve. Cela repare le cas ou tous les pairs
                            -- choisis par le fan-out ont encore l'ancien tenant.
                            if firstWave and Overlord.Sync.RequestActiveGuildKeepAuthorityCatchup then
                                Overlord.Sync:RequestActiveGuildKeepAuthorityCatchup()
                            end
                        end
                    end)
                end
                Overlord:PrintNotification("|cFF00FF00[Overlord]|r " .. L.SYNC_REQUESTED)
            end
        end

    else
        Overlord:PrintNotification("|cFFFF0000[Overlord]|r " .. string.format(L.UNKNOWN_COMMAND, cmd))
        Overlord:PrintNotification("|cFFFFFF00" .. L.HELP_HINT .. "|r")
    end
end

-- Enregistre la commande slash
SLASH_OVERLORD1 = "/ov"
SLASH_OVERLORD2 = "/overlord"
SlashCmdList["OVERLORD"] = CommandHandler

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["Commands.lua"] = function() return { zoneAliases = zoneAliases, SyncReport = SyncReport, networkProbeRunning = networkProbeRunning, PERF_MODULES = PERF_MODULES, PERF_SPIKE_MS = PERF_SPIKE_MS, perfState = perfState, memWalk = memWalk } end
