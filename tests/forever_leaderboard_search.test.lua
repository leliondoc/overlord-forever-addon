-- Run the production filter and UI against 5,000 players + 5,000 guilds.
-- Bound work/timers/frames, rather than claiming machine-independent FPS.
local timers, now, callbacks = {}, 0, 0
local function pending()
    local n = 0
    for _, timer in ipairs(timers) do if not timer.cancelled then n = n + 1 end end
    return n
end
C_Timer = {}
function C_Timer.NewTimer(delay, callback)
    local timer = { at = now + delay, callback = callback }
    function timer:Cancel() self.cancelled = true end
    timers[#timers + 1] = timer
    return timer
end
function C_Timer.After(delay, callback) C_Timer.NewTimer(delay, callback) end
function GetTime() return now end
function debugprofilestop() return os.clock() * 1000 end
local lower, reads, maxReads, maxMs = string.lower, 0, 0, 0
string.lower = function(s) reads = reads + 1; return lower(s) end
local function tick()
    table.sort(timers, function(a,b) return a.at < b.at end)
    local timer = table.remove(timers, 1)
    if not timer then return false end
    if not timer.cancelled then
        now, reads = math.max(now, timer.at), 0
        local start = debugprofilestop()
        timer.callback()
        maxMs = math.max(maxMs, debugprofilestop() - start)
        maxReads = math.max(maxReads, reads)
        callbacks = callbacks + 1
        assert(reads <= 256, 'Unbounded population scan in one callback')
    end
    return true
end
local function drain()
    local guard = 0
    while tick() do guard = guard + 1; assert(guard < 10000, 'Search failed to settle') end
end
Overlord = {}
assert(loadfile('LeaderboardSearch.lua'))()
local source = { sortedKills = {}, sortedGuilds = {}, sortedGuildKeeps = {}, sortedOutposts = {},
    byFaction = { Alliance = {}, Horde = {} }, meta = {}, locale = {}, duplicateShortNames = {} }
for i = 1, 5000 do
    source.sortedKills[i] = { name = 'Player ' .. i, kills = 5001 - i }
    source.sortedGuilds[i] = { guild = 'Guild ' .. i, kills = 6001 - i }
end
source.sortedKills[4321].name = 'Éléa Test[100%]'
source.sortedGuilds[4000].guild = 'Test[100%]'
source.sortedGuilds[3999].guild = 'Äther'
source.sortedGuilds[3998].guild = 'ЖУК'
source.byFaction.Alliance[1] = source.sortedKills[4321]
source.sortedGuildKeeps[1] = { guild = 'Test[100%]' }
source.sortedOutposts[1] = { guild = 'Test[100%]' }
-- 2.5.2: the killing blows order (rows of sortedKills) and whether it was built.
source.sortedKB = { source.sortedKills[10], source.sortedKills[4321] }
source.kbByName, source.kbBuilt = { [source.sortedKills[10].name] = 5, [source.sortedKills[4321].name] = 2 }, true
local shown, published, commits = true, nil, 0
local search = Overlord.LeaderboardSearch:New(function() return shown end, function(view)
    published, commits = view, commits + 1
end)
assert(search:Request(source, '') == source and pending() == 0 and reads == 1)
for _, query in ipairs({ 'T', 'Te', 'Tes', 'Test', 'Test[' }) do
    search:Request(source, query)
    assert(pending() == 1, 'Typing accumulated simultaneous searches')
end
search:Request(source, '  TEST[100%]  ')
assert(not published, 'Query scanned synchronously while typing')
drain()
assert(commits == 1 and #published.sortedKills == 1 and #published.sortedGuilds == 1)
assert(published.sortedKills[1] == source.sortedKills[4321] and published.ranks.sortedKills[1] == 4321)
assert(published.ranks.sortedGuilds[1] == 4000 and #published.sortedGuildKeeps == 1
    and #published.sortedOutposts == 1 and #published.byFaction.Alliance == 1)
assert(source.sortedKills[4321].rank == nil and #source.sortedKills == 5000, 'Search mutated scores/ranks')
assert(published.kbBuilt == true and published.kbByName == source.kbByName and #published.sortedKB == 1
    and published.sortedKB[1] == source.sortedKills[4321] and published.ranks.sortedKB[1] == 2,
    'Search lost the killing blows order')
for _ = 1, 100 do assert(search:Request(source, 'test[100%]') == published) end
assert(pending() == 0, 'Repeated refresh rebuilt an unchanged search')
search:Request(source, 'éléa'); drain()
assert(#published.sortedKills == 1 and published.ranks.sortedKills[1] == 4321,
    'An accented uppercase player name did not match lowercase input')
search:Request(source, 'äTHER'); drain()
assert(#published.sortedGuilds == 1 and published.ranks.sortedGuilds[1] == 3999,
    'An accented uppercase guild name did not match mixed-case input')
search:Request(source, 'жук'); drain()
assert(#published.sortedGuilds == 1 and published.ranks.sortedGuilds[1] == 3998,
    'A Cyrillic uppercase guild name did not match lowercase input')
search:Request(source, 'no matches'); drain()
assert(#published.sortedKills == 0 and #published.sortedGuilds == 0)
search:Request(source, 'player'); tick()
local before = commits
search:Request(source, 'guild 4999'); drain()
assert(commits == before + 1 and #published.sortedGuilds == 1 and published.ranks.sortedGuilds[1] == 4999,
    'An older query overwrote newer results')
-- Cache source replacement during work cannot publish mixed generations.
search:Request(source, 'player'); tick()
local previous = source.sortedKills
source.sortedKills = { { name = 'Player new', kills = 1 } }
search:Request(source, 'player'); drain()
assert(#published.sortedKills == 1 and published.sortedKills[1].name == 'Player new')
source.sortedKills = previous
search:Request(source, 'player'); tick()
shown = false; search:Cancel(); before = commits; drain()
assert(commits == before and pending() == 0, 'Closing left search work running')
shown = true; search:Request(source, 'player'); drain()
assert(#published.sortedKills == 4999)
assert(search:Request(source, '') == source and search.result == nil and pending() == 0)
print(string.format('Search worker: 5000 players + 5000 guilds; max %d rows/slice, %.3f ms/callback (local Lua 5.1)',
    maxReads, maxMs))

-- Actual UI: input, painting, scrolling, original ranks, totals and frame pool.
string.lower = lower
local methods, frames, mutations = {}, {}, 0
local function widget(kind, name, parent)
    local w = setmetatable({ shown = true, scripts = {}, width = 400, height = 260,
        parent = parent, kind = kind, nameId = name }, { __index = methods })
    if kind then frames[#frames + 1] = w end
    if name then _G[name] = w end
    return w
end
function methods:CreateFontString() return widget() end
function methods:CreateAnimationGroup()
    local group = { playing = false, plays = 0 }
    function group:Play() self.playing = true; self.plays = self.plays + 1 end
    function group:Stop() self.playing = false end
    function group:SetLooping() end
    function group:CreateAnimation() return widget() end
    return group
end
function methods:CreateTexture() return widget() end
function methods:SetScript(key, callback) self.scripts[key] = callback end
function methods:GetScript(key) return self.scripts[key] end
function methods:HookScript(key, callback)
    local old = self.scripts[key]
    self.scripts[key] = function(...) if old then old(...) end; callback(...) end
end
function methods:SetSize(w,h) self.width,self.height = w,h end
function methods:SetWidth(w) self.width = w end
function methods:SetHeight(h) self.height = h end
function methods:GetWidth() return self.width end
function methods:GetHeight() return self.height end
function methods:GetParent() return self.parent end
function methods:GetScale() return 1 end
function methods:GetTop() return nil end
function methods:GetBottom() return nil end
function methods:GetFrameLevel() return 50 end
function methods:GetVerticalScroll() return self.scroll or 0 end
function methods:GetVerticalScrollRange() return math.max(0, (self.child and self.child.height or 0) - self.height) end
function methods:SetScrollChild(child) self.child = child end
function methods:SetVerticalScroll(n)
    self.scroll = n
    if self.scripts.OnVerticalScroll then self.scripts.OnVerticalScroll() end
end
function methods:IsShown() return self.shown and (not self.parent or self.parent:IsShown()) end
function methods:IsVisible() return self:IsShown() end
function methods:Show() self.shown = true end
function methods:Hide() self.shown = false; if self.scripts.OnHide then self.scripts.OnHide(self) end end
function methods:SetShown(v) if v then self:Show() else self:Hide() end end
function methods:SetText(text)
    self.text = text; mutations = mutations + 1
    if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
end
function methods:GetText() return self.text or '' end
function methods:SetTextColor(r, g, b) self.color = r .. ',' .. g .. ',' .. b end
function methods:GetStringWidth() return #tostring(self.text or '') * 6 end
function methods:GetStringHeight() return 12 end
function methods:SetPoint(...)
    self.point = {...}
    self.points = self.points or {}
    self.points[(...)] = self.point
end
setmetatable(methods, { __index = function(_, key)
    if key:match('^Set') or key:match('^Register') or key:match('^Enable') or key == 'ClearAllPoints'
        or key == 'ClearFocus' then return function() end end
end })
CreateFrame = widget
UIParent = widget(); UIParent:SetSize(1920,1080)
function InCombatLockdown() return false end
Overlord.L = { LB_TITLE = 'LEADERBOARD', LB_TOTAL_FORMAT = 'Alliance %d Horde %d', LB_CAMPAIGN_DATE = '%s - %s' }
function Overlord:GetCampaignDateRange() return 'start','end' end
Overlord.UI = { CreateWC3CloseButton = function(parent, callback)
    local button = widget('Button',nil,parent); button:SetScript('OnClick',callback); return button
end, CreateOfficialIconHolder = function(parent)
    local holder = widget('Frame',nil,parent); holder.icon = widget(); return holder
end }
local ensureCalls = 0
source.alliKills,source.hordeKills = 123456,654321
Overlord.Leaderboard = {
    EnsureDisplayCache = function() ensureCalls = ensureCalls + 1; return source end,
    GetExportPlayerMeta = function() return '', '' end,
}
-- No network API exists in this fixture: any attempted send fails the test.
-- (City leaders slain, CityBosses.lua: what the ranking reads of it.)
local bosses = { ranking = {}, list = {} }
Overlord.CityBosses = { Fold = function() return bosses end, GuildCount = function() return 0 end, ByText = function(_, kill) return kill.guild end, Name = function() return 'Thrall' end }
GameTooltip_Hide = GameTooltip_Hide or function() end
assert(loadfile('LeaderboardUI.lua'))()
local ui = Overlord.LeaderboardUI
ui:Show(); drain()
local frame = OverlordLeaderboardFrame
assert(frame.searchBox and frame.searchBox.point[1] == 'BOTTOMRIGHT')
local frameCount, readsBefore = #frames, ensureCalls
frame.searchBox:SetText('  player 4999  '); drain()
assert(ensureCalls == readsBefore, 'Typing requested/rebuilt the display cache')
assert(#frame._lbView.sortedKills == 1 and frame._lbView.ranks.sortedKills[1] == 4999)
assert(frame.totalText.text:find('Alliance 123456 Horde 654321', 1, true), 'Filter changed global totals')
local row
for _, w in ipairs(frames) do if w.rank and w.name and w:IsShown() and w.rank.text == 4999 then row = w end end
assert(row and row.name.text == 'Player 4999', 'Filtered UI renumbered rank to #1')
frame.searchBox:SetText('éléa'); drain()
assert(#frame._lbView.sortedKills == 1 and frame._lbView.ranks.sortedKills[1] == 4321,
    'The real search box did not apply Unicode case folding')
frame.scrollKills:SetVerticalScroll(1000)
frame.searchBox:SetText('Test[100%]'); drain()
assert(frame.scrollKills:GetVerticalScroll() == 0 and frame._lbView.ranks.sortedKills[1] == 4321)
frame.searchBox:SetText('missing'); drain()
assert(frame.searchStatus.text == 'No matches' and not row:IsShown())
assert(not frame.guildEmptyHint:IsShown(), 'An empty search was presented as a guild data loss')
frame.searchClear.scripts.OnClick(); drain()
assert(#frame._lbView.sortedKills == 5000 and not frame.searchClear:IsShown())
assert(#frames == frameCount, 'Search created frames per matching row')
assert(frame.scrollGuild._lbInputs ~= nil and frame.scrollHorde._lbInputs ~= nil,
    'fixture: the open window recorded no paint inputs')
frame._infoDc = source -- (as the info lines keep the view they were read from)
frame.searchBox:SetText('player'); ui:Hide(); drain()
assert(not frame.search.job, 'Hidden leaderboard continued filtering')
-- 2.5.2: closed, the window holds no copy of a ranking view nor a search result.
assert(frame._lbView == nil and frame._lbSource == nil and frame.search.result == nil and frame.search.source == nil,
    'the closed window kept a ranking view')
assert(frame._infoDc == nil, 'the closed window kept the view of its info lines')
for _, key in ipairs({ 'scrollKills', 'scrollGuild', 'scrollGuildKeep', 'scrollOutpost', 'scrollAlli', 'scrollHorde' }) do
    assert(frame[key]._lbInputs == nil, 'the closed window kept the lists of its last paint: ' .. key)
end
ui:Show(); drain()
assert(#frame._lbView.sortedKills == 4999, 'Reopening lost pending query')
frame.searchBox.scripts.OnEscapePressed(frame.searchBox); drain()
assert(frame._lbView == frame._lbSource and pending() == 0)
-- (Shown again by its parent, not by Show(): the window rebuilds its view by itself.)
frame:Hide(); drain()
assert(frame._lbView == nil, 'the closed window kept a ranking view')
frame:Show(); frame.scripts.OnShow(frame); drain()
assert(frame._lbView and #frame._lbView.sortedKills == 5000, 'the window shown by its parent stayed empty')
-- 2.5.2: the KB header sorts by killing blows; until this session has built that order (the
-- saved login preview holds none), the honorable kills order stays, arrow included.
do
    local headers = frame.playerSortHeaders
    local function first()
        for _, w in ipairs(frames) do
            if w.rank and w.kills and w:IsShown() and w.rank.text == 1 then return w end
        end
    end
    local built = source.sortedKB
    source.sortedKB = nil
    headers.kb.scripts.OnClick(); ui:Refresh(); drain()
    assert(frame.playerSort == 'kb' and headers.kills.arrow:IsShown() and not headers.kb.arrow:IsShown(),
        'the arrow is on killing blows before their order exists')
    assert(first() and first()._olPlayerName == 'Player 1' and not frame.kbEmptyHint:IsShown(),
        'no list (or an empty hint) while the killing blows order is not built')
    source.sortedKB = built
    ui:Refresh(); drain()
    assert(headers.kb.arrow:IsShown() and not headers.kills.arrow:IsShown(), 'the arrow did not follow the built order')
    assert(first() and first()._olPlayerName == 'Player 10' and first().kb.text == 5,
        'the killing blows order is not shown: ' .. tostring(first() and first()._olPlayerName))
    headers.kills.scripts.OnClick(); drain()
    assert(frame.playerSort == 'kills' and headers.kills.arrow:IsShown())
end
-- Expanding from 25 to 500 captures must reuse the same visible row pool.
for _, faction in ipairs({ 'Alliance', 'Horde' }) do
    source.byFaction[faction] = {}
    for i = 1, 25 do
        source.byFaction[faction][i] = { name = faction .. ' Capturer ' .. i,
            count = 501 - i, class = 'UNKNOWN', faction = faction }
    end
end
ui:Refresh(); drain()
local captureFrameCount = #frames
local alliancePool, hordePool = #frame.alliLines, #frame.hordeLines
for _, faction in ipairs({ 'Alliance', 'Horde' }) do
    for i = 26, 500 do
        source.byFaction[faction][i] = { name = faction .. ' Capturer ' .. i,
            count = 501 - i, class = 'UNKNOWN', faction = faction }
    end
end
ui:Refresh(); drain()
assert(#frames == captureFrameCount and #frame.alliLines == alliancePool and #frame.hordeLines == hordePool,
    'Top 500 allocated frames beyond the visible capture rows')
for _, scroll in ipairs({ frame.scrollAlli, frame.scrollHorde }) do
    scroll:SetVerticalScroll(scroll:GetVerticalScrollRange())
end
local function hasLast(pool, faction)
    for _, r in ipairs(pool) do
        if r:IsShown() and r.name.text == faction .. ' Capturer 500' and r.count.text == 1 then return true end
    end
    return false
end
assert(hasLast(frame.alliLines, 'Alliance') and hasLast(frame.hordeLines, 'Horde'),
    'Scrolling cannot reach the 500th capture row')
assert(#frames == captureFrameCount, 'Scrolling allocated more capture frames')
frame.searchBox:SetText('Capturer 500'); drain()
assert(#frame._lbView.byFaction.Alliance == 1 and #frame._lbView.byFaction.Horde == 1,
    'Search missed captures outside the old top 25')
frame.searchClear.scripts.OnClick(); drain()
assert(pending() == 0 and #frames == captureFrameCount)
-- Hovering a player row shows the known guild, read from memory (same source as
-- guild totals), and never sends anything. The mouse wheel still scrolls.
local tip = { lines = {} }
function tip:SetOwner(owner) self.owner, self.lines = owner, {} end
function tip:AddLine(text) self.lines[#self.lines + 1] = text end
function tip:Show() self.shown = true end
function tip:Hide() self.shown = false end
function tip:IsOwned(owner) return self.owner == owner end
GameTooltip = tip
local guildLookups = 0
Overlord.Leaderboard.GetHotPlayerGuildState = function(_, name)
    guildLookups = guildLookups + 1
    if name == 'Player 1' then return 'Iron Watch', 0, false end
    return '', 0, false
end
frame.scrollKills:SetVerticalScroll(0); drain()
local killRow
for _, w in ipairs(frames) do
    if w.rank and w.name and w.kills and w:IsShown() and w._olPlayerName == 'Player 1' then killRow = w end
end
assert(killRow and killRow.scripts.OnEnter, 'Player row has no hover handler')
killRow.scripts.OnEnter(killRow)
assert(tip.shown and tip.owner == killRow and tip.lines[1] == 'Player 1', 'Hover did not name the player')
assert(tip.lines[2] == 'Guild: Iron Watch', 'Hover did not show the guild: ' .. tostring(tip.lines[2]))
local otherRow
for _, w in ipairs(frames) do
    if w.rank and w.kills and w:IsShown() and w._olPlayerName and w._olPlayerName ~= 'Player 1' then otherRow = w; break end
end
otherRow.scripts.OnEnter(otherRow)
assert(tip.lines[2] == 'Guild unknown', 'Unknown guild was not stated')
-- Wheel on a row scrolls the ranking, and a reused row refreshes its open tooltip.
-- The cursor stays put: after a three-row wheel step, Player 4 is the row under it
-- (rows follow their data index, so the tooltip moves to the row now there).
function methods:IsMouseOver() return self._olPlayerName == 'Player 4' end
killRow.scripts.OnEnter(killRow)
local lookupsBefore = guildLookups
killRow.scripts.OnMouseWheel(killRow, -1); drain()
assert(frame.scrollKills:GetVerticalScroll() > 0, 'Mouse wheel over a row no longer scrolls')
if killRow._olPlayerName ~= 'Player 1' then
    assert(guildLookups > lookupsBefore and tip.lines[1] ~= 'Player 1',
        'Tooltip kept the previous player after the row was reused')
end
-- 2.6.0: a scroll step changes no data: the rows that kept their place are not painted again
-- (a drag of the bar painted every row up to 60 times a second); a data pass paints them all.
do
    function methods:IsMouseOver() return false end
    local savedProof, badgeReads = Overlord.RankProof, 0
    Overlord.RankProof = { GetBadgeRank = function() badgeReads = badgeReads + 1 return 0 end }
    frame.scrollKills:SetVerticalScroll(0); drain()
    ui:Refresh(); drain()
    local pooled = badgeReads
    assert(pooled > 0, 'fixture: the data pass read no badge')
    badgeReads = 0
    frame.scrollKills:SetVerticalScroll(10); drain()
    assert(badgeReads == 0, 'a scroll of less than a row painted rows again: ' .. badgeReads)
    frame.scrollKills:SetVerticalScroll(10 + 26); drain()
    assert(badgeReads >= 1 and badgeReads <= 2, 'a one-row step painted more than the rows coming in: ' .. badgeReads)
    -- An entry whose total changed in place is painted on the next step.
    local shown
    for _, w in ipairs(frames) do
        if w.rank and w.kills and w:IsShown() and w._lbShownEntry then shown = w; break end
    end
    shown._lbShownEntry.kills = shown._lbShownEntry.kills + 1
    badgeReads = 0
    frame.scrollKills:SetVerticalScroll(12 + 26); drain()
    assert(badgeReads >= 1 and shown.kills.text == shown._lbShownEntry.kills,
        'a row whose total changed kept its old total on a scroll step')
    shown._lbShownEntry.kills = shown._lbShownEntry.kills - 1
    Overlord.RankProof = savedProof
    frame.scrollKills:SetVerticalScroll(0); drain()
end
-- 1.4.0: hovering a guild row lists its ranked members (top 10 + how many more)
-- from the display cache; nothing is computed or sent on hover.
function tip:AddDoubleLine(left, right) self.lines[#self.lines + 1] = left .. " = " .. right end
local guildRow
for _, w in ipairs(frames) do
    if w._olGuildEntry and w:IsShown() then guildRow = w; break end
end
assert(guildRow and guildRow.scripts.OnEnter, "Guild rows do not react to the mouse")
local asked
Overlord.Leaderboard.GetGuildMembersSummary = function(_, guild)
    asked = guild
    return { count = 12, names = { "Ana Bel", "Bo Rin" }, kills = { 40, 30 } }
end
guildRow.scripts.OnEnter(guildRow)
assert(asked == guildRow._olGuildEntry.guild, "Tooltip looked up another guild")
assert(tip.lines[1] == "<" .. asked .. ">", "Guild name missing: " .. tostring(tip.lines[1]))
assert(tip.lines[2]:find("12", 1, true), "Ranked member count missing: " .. tostring(tip.lines[2]))
assert(tip.lines[3] == "1. Ana Bel = 40" and tip.lines[4] == "2. Bo Rin = 30", "Top members wrong")
assert(tip.lines[5] and tip.lines[5]:find("10", 1, true), "Remaining members not stated")
assert(guildRow.scripts.OnMouseWheel, "Mouse wheel over a guild row no longer scrolls")
-- One guild table: members, HK and rating side by side. It is sorted by rating, and a
-- click on the HK or Rating header changes the order. The window keeps its width; the
-- keep and outpost tables share the room a separate rating table would take.
assert(frame.guildBlock.points.LEFT[2] == frame.leftStackAnchor
    and frame.guildKeepBlock.points.LEFT[2] == frame.guildBlock
    and frame.outpostBlock.points.LEFT[2] == frame.guildKeepBlock,
    'Table order is not players, guilds, keeps, outposts')
-- Every table is named above its column headers (the two capture lists already were).
local titles = {}
for _, key in ipairs({ 'killsTitle', 'guildTitle', 'guildKeepTitle', 'outpostTitle' }) do
    local strip = assert(frame[key], 'No title above a table: ' .. key)
    titles[#titles + 1] = strip.title.text
end
assert(table.concat(titles, ' | ') == 'Player kills | Guilds | Guild Keeps | Guild outposts',
    'Table titles: ' .. table.concat(titles, ' | '))
-- The weekly view is built on its first toggle (nothing built for a view never opened).
assert(frame.sitesWeek == nil, 'The weekly view is built before its first toggle')
local sitesWeekView = Overlord.LeaderboardUI:CreateSitesWeekView(frame._sitesPalette)
assert(frame.killsTitle.parent == frame.headerBand and sitesWeekView.title.title.text == 'Capturers and rivalries',
    'A title does not follow its table, or the weekly view has none')
assert(frame.width == 1550, "The ranking window changed width: " .. tostring(frame.width))
assert(frame.guildRatingBlock == nil and frame.guildBlock.width == 372
    and frame.guildKeepBlock.width == 336 and frame.outpostBlock.width == 336,
    "Column widths: the four tables no longer add up to the window")
-- Keeps and outposts: one row per site (who holds it, its captures this week), every site
-- listed; the Gurubashi Arena board always shown under them, across both columns.
do
    local ui = Overlord.LeaderboardUI
    local SW = Overlord.MemoryParts["LeaderboardUI.lua#2"]().SitesWeek
    assert(frame.guildKeepBlock.height == ui.SitesBlockHeight() and frame.outpostBlock.height == ui.SitesBlockHeight()
        and ui.SitesBlockHeight() == 24 + 4 + 8 * 24 + 8, 'The keep and outpost tables are not 8 rows tall')
    local arena = frame.arenaView
    assert(arena and arena:IsShown() and arena.points.TOPLEFT[2] == frame.guildKeepBlock
        and arena.points.TOPLEFT[3] == 'BOTTOMLEFT' and arena.points.RIGHT[2] == frame.outpostBlock
        and arena.points.BOTTOM[2] == frame.capturesPanel, 'The arena board is not under the keeps and outposts')
    -- The capturers and rivalries view takes the whole column, the arena with it.
    ui:ToggleSitesWeek()
    assert(frame.sitesWeek:IsShown() and not arena:IsShown() and not frame.guildKeepBlock:IsShown()
        and frame.sitesWeek.points.BOTTOM[2] == frame.capturesPanel, 'The weekly view does not cover the arena')
    ui:ToggleSitesWeek()
    assert(not frame.sitesWeek:IsShown() and arena:IsShown() and frame.outpostBlock:IsShown(),
        'The arena board did not come back with the keeps and outposts')
    -- 2.9.0: two columns of two pages each. Left, the arena: its guilds, then (parchment) who took
    -- it from whom; right, the city leaders slain: the guilds, then who fell and to whom.
    do
        local savedArena, now = Overlord.Arena, (GetServerTime or os.time)()
        local board = { holder = { guild = 'Cross', faction = 'Alliance', ts = now - 7200 },
            guilds = { { guild = 'Cross', faction = 'Alliance', captures = 4 } },
            recent = { { ts = now - 600, guild = 'Cross', faction = 'Alliance', previous = 'Blood Oath', previousFaction = 'Horde' } } }
        Overlord.Arena = { GetBoard = function() return board end, CatchUp = function() end }
        bosses.ranking = { { guild = 'Cross', faction = 'Alliance', kills = 2, last = now - 60 } }
        bosses.list = { { boss = 4949, ts = now - 900, guild = 'Cross', faction = 'Alliance' } }
        ui:RefreshArena()
        local left, right = arena.arena, arena.leaders
        assert(left.title.title.text:find('Cross', 1, true) and left.page == 1 and right.page == 1,
            'The arena column does not name its holder, or a column opens on its second page')
        local function row(column) return column.pages[column.page].rows[1] end
        assert(row(left):IsShown() and row(left).cells[2].text:find('Cross', 1, true) and tostring(row(left).cells[3].text) == '4')
        assert(row(right):IsShown() and row(right).cells[2].text:find('Cross', 1, true) and tostring(row(right).cells[3].text) == '2',
            'The guilds that slew leaders are not in the ranking')
        left.pages[1].toggle.scripts.OnClick(left.pages[1].toggle)
        assert(left.page == 2 and not left.pages[1].frame:IsShown() and left.pages[2].frame:IsShown() and right.page == 1
            and row(left).cells[2].text:find('Blood Oath', 1, true), 'The parchment does not show the latest captures')
        right.pages[1].toggle.scripts.OnClick(right.pages[1].toggle)
        assert(right.page == 2 and row(right).cells[2].text == 'Thrall' and row(right).cells[3].text:find('Cross', 1, true),
            'The parchment does not show who fell and to whom')
        right.pages[2].toggle.scripts.OnClick(right.pages[2].toggle)
        left.pages[2].toggle.scripts.OnClick(left.pages[2].toggle)
        assert(left.page == 1 and right.page == 1 and left.pages[1].frame:IsShown(), 'The parchment does not come back')
        bosses.ranking, bosses.list = {}, {}
        ui:RefreshArena()
        assert(not row(right):IsShown() and right.pages[1].empty:IsShown(), 'An emptied week still shows a guild')
        Overlord.Arena = savedArena
    end
    local saved = { Overlord.OutpostSites, Overlord.Outpost, Overlord.GuildKeep, Overlord.Sync, frame._lbSource }
    local names = { GetSite = function(_, k) return { key = k } end,
        GetShortDisplayName = function(_, s) return 'Name ' .. s.key end }
    Overlord.OutpostSites = { keepA = { isFortress = true }, keepB = { isFortress = true }, opA = {}, opB = {}, opC = {} }
    Overlord.Outpost, Overlord.GuildKeep, Overlord.Sync = names, names, nil
    local rows = {
        { outpostSiteKey = 'opB', guild = 'Black Hand', faction = 'Horde', captures = 3 },
        { outpostSiteKey = 'opB', guild = 'Dawn Watch', faction = 'Alliance', captures = 1, currentlyHeld = true,
            capturer = 'Ana', outpostAtlas = 'hall' },
        { outpostSiteKey = 'opA', guild = 'Gronk', faction = 'Horde', captures = 0, currentlyHeld = true },
        { outpostSiteKey = 'keepA', guild = 'Keep Row', faction = 'Horde', captures = 9 },
    }
    local list = SW.BySite(rows, false)
    assert(#list == 3, 'Not one row per outpost: ' .. #list)
    assert(list[1].outpostSiteKey == 'opB' and list[1].guild == 'Dawn Watch' and list[1].faction == 'Alliance'
        and list[1].captures == 4 and list[1].atlas == 'hall' and list[1].capturer == 'Ana'
        and #list[1].guilds == 2 and list[1].guilds[1].guild == 'Black Hand' and list[1].guilds[1].captures == 3,
        'A site row does not name its holder or add up its week')
    assert(list[2].outpostSiteKey == 'opA' and list[2].guild == 'Gronk' and list[2].captures == 0
        and #list[2].guilds == 0, 'A site held without a capture this week is lost')
    assert(list[3].outpostSiteKey == 'opC' and not list[3].currentlyHeld and list[3].guild == ''
        and list[3].siteName == 'Name opC', 'A free site is not listed')
    local keeps = SW.BySite(rows, true)
    assert(#keeps == 2 and keeps[1].keepSiteKey == 'keepA' and keeps[1].captures == 9 and not keeps[1].currentlyHeld
        and keeps[2].keepSiteKey == 'keepB', 'Keeps and outposts mixed')
    local source = { sortedOutposts = rows }
    frame._lbSource = source
    local volatile = Overlord.MemoryParts["LeaderboardUI.lua#2"]().lbVolatileLists
    local builtOutposts = source.sortedOutposts
    source.sortedOutposts = volatile.none
    SW.memo[false][volatile.none] = nil   -- (an earlier paint may have memoized it)
    assert(#SW.ListFor(source, 'sortedOutposts', false) == 0, 'Lists not built yet showed every site as unclaimed')
    source.sortedOutposts = builtOutposts
    local full = SW.ListFor(source, 'sortedOutposts', false)
    assert(SW.ListFor(source, 'sortedOutposts', false) == full, 'The site rows are rebuilt for the same list')
    local searched = SW.ListFor({ sortedOutposts = { rows[1] } }, 'sortedOutposts', false)
    assert(#searched == 1 and searched[1] == full[1], 'A search does not keep the whole line of the sites it names')
    ui.OnSiteRowEnter({ _olSiteEntry = full[1] })
    assert(table.concat(tip.lines, ' | ') == 'Name opB | Held by <Dawn Watch> | Taken by Ana | Captures this week'
        .. ' | Black Hand = 3 | Dawn Watch = 1', 'Site tooltip: ' .. table.concat(tip.lines, ' | '))
    ui.OnSiteRowEnter({ _olSiteEntry = full[3] })
    assert(table.concat(tip.lines, ' | ') == 'Name opC | Unclaimed', 'Free site tooltip: ' .. table.concat(tip.lines, ' | '))
    Overlord.OutpostSites, Overlord.Outpost, Overlord.GuildKeep, Overlord.Sync, frame._lbSource =
        saved[1], saved[2], saved[3], saved[4], saved[5]
    -- The scroll of both tables follows the rows painted (every site), not the raw rows: early in
    -- the week, with fewer captures than visible rows, the outposts past the 8th stayed out of reach.
    local src = io.open('LeaderboardUI.lua', 'rb'):read('*a')
    assert(src:find('lbFrame.scrollGuildKeep, lbFrame.scrollChildGuildKeep,%s+#SitesWeek%.ListFor%(view, "sortedGuildKeeps", true%)')
        and src:find('lbFrame.scrollOutpost, lbFrame.scrollChildOutpost,%s+#SitesWeek%.ListFor%(view, "sortedOutposts", false%)'),
        'The keep/outpost scroll does not count the site rows painted')
end
local function guildRowsShown()
    local count, byRank = 0, {}
    for _, w in ipairs(frames) do
        if w._olGuildEntry and w:IsShown() then count = count + 1; byRank[w.rank.text] = w end
    end
    return count, byRank
end
-- No rating yet (a preview saved before it existed): the guilds are listed by kills,
-- the rating cell waits.
frame.scrollGuild:SetVerticalScroll(0); drain()
local guildCount, guildByRank = guildRowsShown()
assert(guildByRank[1] and guildByRank[1].name.text == 'Guild 1' and guildByRank[1].kills.text == 6000
    and guildByRank[1].points.text == '-', 'Guilds without a rating are not listed by kills')
Overlord.Leaderboard.GUILD_RATING_POINTS = { zone = 100, outpost = 150, keep = 200 }
Overlord.Leaderboard.GetGuildRating = function(_, guild)
    return guild == 'Guild 1' and { points = 7777, kills = 6000, zones = 1, outposts = 0, keeps = 0 } or nil
end
source.sortedGuildRating = {}
for i = 1, 300 do
    source.sortedGuildRating[i] = { guild = 'Rated ' .. i, points = 90000 - i * 100, kills = 60000 - i * 100,
        zones = 4, outposts = 2, keeps = 0, faction = i % 2 == 0 and 'Horde' or 'Alliance' }
end
-- The second guild by kills is fifth by rating: its HK keep their silver there.
source.sortedGuildRating[5].guild = 'Guild 2'
local framesWithGuilds = #frames
ui:Refresh(); drain()
-- By default the table stays sorted by kills (the HK column carries the arrow), with
-- each guild's rating next to it. A click on Rating sorts by the rating.
local sortHeaders = frame.guildSortHeaders
guildCount, guildByRank = guildRowsShown()
assert(guildByRank[1] and guildByRank[1].name.text == 'Guild 1' and guildByRank[1].points.text == 7777
    and sortHeaders.kills.arrow:IsShown() and not sortHeaders.rating.arrow:IsShown(),
    'The guild table is not sorted by kills by default: ' .. tostring(guildByRank[1] and guildByRank[1].name.text))
OverlordDB = OverlordDB or {}
OverlordDB.config = OverlordDB.config or {}
sortHeaders.rating.scripts.OnClick(sortHeaders.rating); drain()
guildCount, guildByRank = guildRowsShown()
local ratingRow = guildByRank[1]
assert(ratingRow and ratingRow.name.text == 'Rated 1' and ratingRow.kills.text == 59900
    and ratingRow.points.text == 89900, 'The guild table is not sorted by rating: '
    .. tostring(ratingRow and ratingRow.name.text))
assert(guildCount > 1 and guildCount < 40 and #frames == framesWithGuilds,
    'The rating made frames of its own: ' .. guildCount)
local GOLD, SILVER, BRONZE = '1,0.84,0', '0.75,0.75,0.75', '0.8,0.5,0.2'
assert(ratingRow.points.color == GOLD and guildByRank[2].points.color == SILVER
    and guildByRank[3].points.color == BRONZE and guildByRank[4].points.color ~= GOLD
    and guildByRank[4].points.color ~= BRONZE, 'Rating medals: gold, silver, bronze on the first three')
assert(guildByRank[5].name.text == 'Guild 2' and guildByRank[5].kills.color == SILVER
    and ratingRow.kills.color ~= GOLD, 'Sorted by rating, the HK medal does not follow the kill rank')
assert(sortHeaders.rating.arrow:IsShown() and not sortHeaders.kills.arrow:IsShown()
    and OverlordDB.config.leaderboardGuildSort == 'rating', 'The sort arrow or the saved choice is not on the Rating column')
-- Hover: the members as before, then where the points come from, one line per kind
-- of capture the guild made (none for the keeps it did not take).
ratingRow.scripts.OnEnter(ratingRow)
local at
for i, line in ipairs(tip.lines) do if line == '89900 points' then at = i end end
assert(tip.lines[1] == '<Rated 1>' and at and at > 2, 'Guild hover lost its members or its rating')
assert(tip.lines[at + 1] == 'Honorable kills = 59900' and tip.lines[at + 2] == 'Front points (4 x 100) = 400'
    and tip.lines[at + 3] == 'Outposts (2 x 150) = 300' and tip.lines[at + 4] == 'Click: all its members'
    and tip.lines[at + 5] == nil,
    'Guild hover does not say where the points come from: ' .. tostring(tip.lines[at + 2]))
-- Click: the guild window opens beside the table with its title; a second click on the
-- same guild closes it, Escape closes it before the leaderboard.
assert(not frame.guildMembersFrame or not frame.guildMembersFrame:IsShown(), 'Guild window open before any click')
ratingRow.IsMouseOver = function() return false end
ratingRow.scripts.OnMouseUp(ratingRow, 'LeftButton')
assert(not frame.guildMembersFrame, 'A button released off the guild row opened its window')
ratingRow.IsMouseOver = function() return true end
ratingRow.scripts.OnMouseUp(ratingRow, 'LeftButton')
local membersFrame = frame.guildMembersFrame
assert(membersFrame and membersFrame:IsShown() and membersFrame.title.text == '<Rated 1>',
    'A click on a guild did not open its window')
ratingRow.scripts.OnMouseUp(ratingRow, 'LeftButton')
assert(not membersFrame:IsShown(), 'A second click on the same guild did not close its window')
ratingRow.scripts.OnMouseUp(ratingRow, 'LeftButton')
frame.scripts.OnKeyDown(frame, 'ESCAPE')
assert(not membersFrame:IsShown() and frame:IsShown(), 'Escape did not close the guild window first')
-- (The guild window's frames are made once, on its first opening: the table's count moves on.)
local framesWithWindow = #frames
ratingRow.scripts.OnMouseUp(ratingRow, 'LeftButton')
ratingRow.scripts.OnMouseUp(ratingRow, 'LeftButton')
assert(#frames == framesWithWindow, 'Opening the guild window again made new frames')
-- Guild window: hovering lights the row (it can be clicked), the open guild stays marked,
-- the members carry captures and HK, and the Captures header sorts them.
ratingRow.scripts.OnEnter(ratingRow)
assert(ratingRow.hover.shown, 'Hovering a guild does not light its row')
ratingRow.scripts.OnLeave(ratingRow)
assert(not ratingRow.hover.shown, 'Leaving a guild row keeps it lit')
Overlord.Leaderboard.GetGuildMembers = function(_, guild)
    assert(guild == 'Rated 1')
    return { { name = 'Ana Bel', kills = 40, captures = 0 }, { name = 'Bo Rin', kills = 30, captures = 3 } }
end
ratingRow.scripts.OnMouseUp(ratingRow, 'LeftButton')
assert(membersFrame:IsShown() and ratingRow.selected.shown, 'The open guild is not marked in the table')
assert(membersFrame.summary.text == '2 ranked members, 70 HK', 'Window summary: ' .. tostring(membersFrame.summary.text))
local firstMember = membersFrame.rows[1]
assert(firstMember and firstMember.name.text == 'Ana Bel' and firstMember.kills.text == '40'
    and firstMember.captures.text == '-' and membersFrame.rows[2].captures.text == '3',
    'The member rows lost their columns')
membersFrame.sortHeaders.captures.scripts.OnClick(membersFrame.sortHeaders.captures)
assert(membersFrame.sort == 'captures' and membersFrame.sortHeaders.captures.arrow.shown
    and not membersFrame.sortHeaders.kills.arrow.shown and membersFrame.rows[1].name.text == 'Bo Rin',
    'The captures header does not sort the members')
ratingRow.scripts.OnMouseUp(ratingRow, 'LeftButton')
assert(not membersFrame:IsShown() and not ratingRow.selected.shown, 'Closing the window left its guild marked')
Overlord.Leaderboard.GetGuildMembers = nil
framesWithGuilds = #frames
frame.scrollGuild:SetVerticalScroll(frame.scrollGuild:GetVerticalScrollRange()); drain()
guildCount, guildByRank = guildRowsShown()
assert(guildByRank[300] and guildByRank[300].name.text == 'Rated 300', 'Scrolling cannot reach the last rated guild')
assert(#frames == framesWithGuilds, 'Scrolling the guilds allocated frames')
frame.searchBox:SetText('rated 250'); drain()
guildCount, guildByRank = guildRowsShown()
assert(#frame._lbView.sortedGuildRating == 1 and guildCount == 1 and guildByRank[250]
    and guildByRank[250].name.text == 'Rated 250', 'Search renumbered or missed the rated guilds')
frame.searchClear.scripts.OnClick(); drain()
assert(#frame._lbView.sortedGuildRating == 300 and #frames == framesWithGuilds)
-- A click on the HK header: the same table by kills, back at the top, each guild's
-- rating read from the display cache; the choice is kept.
OverlordDB = OverlordDB or {}
OverlordDB.config = OverlordDB.config or {}
frame.scrollGuild:SetVerticalScroll(240)
sortHeaders.kills.scripts.OnClick(sortHeaders.kills); drain()
guildCount, guildByRank = guildRowsShown()
assert(frame.scrollGuild:GetVerticalScroll() == 0 and guildByRank[1].name.text == 'Guild 1'
    and guildByRank[1].kills.text == 6000 and guildByRank[1].points.text == 7777
    and guildByRank[2].name.text == 'Guild 2' and guildByRank[2].points.text == '-',
    'A click on HK did not sort the guilds by kills')
assert(guildByRank[1].kills.color == GOLD and guildByRank[2].kills.color == SILVER
    and guildByRank[3].kills.color == BRONZE and guildByRank[4].kills.color ~= BRONZE,
    'Sorted by kills, the HK lost their gold, silver and bronze')
assert(sortHeaders.kills.arrow:IsShown() and not sortHeaders.rating.arrow:IsShown()
    and OverlordDB.config.leaderboardGuildSort == 'kills', 'The sort arrow or the saved choice did not follow')
guildByRank[1].scripts.OnEnter(guildByRank[1])
at = nil
for i, line in ipairs(tip.lines) do if line == '7777 points' then at = i end end
assert(at and tip.lines[at + 2] == 'Front points (1 x 100) = 100', 'Sorted by kills, the hover lost the rating')
sortHeaders.rating.scripts.OnEnter(sortHeaders.rating)
assert(tip.lines[1] == 'Guild rating' and tip.lines[#tip.lines] == 'Click to sort by this column.',
    'The Rating header does not explain itself')
sortHeaders.rating.scripts.OnClick(sortHeaders.rating); drain()
guildCount, guildByRank = guildRowsShown()
assert(guildByRank[1].name.text == 'Rated 1' and OverlordDB.config.leaderboardGuildSort == 'rating',
    'A click on Rating did not sort back by rating')
ratingRow = guildByRank[1]
ratingRow.scripts.OnMouseWheel(ratingRow, 1)
-- Ranking sync badge (1.8.1): one frame next to the title, hidden without catch-up
-- state, arrow animated while syncing, check when up to date (pulsing when live
-- totals grow), hidden in an instance, animation stopped when the panel closes.
local badge = frame.syncBadge
assert(badge and badge.arrow and badge.check and badge.text and badge.anim and badge.pulse, "Sync badge missing")
assert(not badge:IsShown(), "Sync badge shown without any catch-up state")
local framesBeforeBadge = #frames
local badgeState = "SYNCING"
Overlord.Sync = { GetLadderCatchupState = function() return badgeState end }
ui:Refresh(); drain()
assert(badge:IsShown() and badge.arrow:IsShown() and not badge.check:IsShown() and badge.anim.playing,
    "Syncing badge not shown with its moving arrow")
assert(badge.text.text == "Still receiving ranking data...", "Syncing text wrong: " .. tostring(badge.text.text))
-- On the line of the campaign dates and of "You: ..." (it sat between the two header
-- lines: no text of the header was at its height).
assert(badge.point[1] == "CENTER" and badge.point[2] == frame.subtitle and badge.point[3] == "CENTER"
    and badge.point[5] == 0, "The badge is not on the first header line")
local badgeMutations = mutations
ui:Refresh(); drain()
assert(mutations == badgeMutations, "An unchanged badge state rewrote its text")
badgeState = "UP_TO_DATE"
ui:Refresh(); drain()
assert(badge.check:IsShown() and not badge.arrow:IsShown() and not badge.anim.playing
    and badge.text.text == "Ranking up to date", "Up-to-date check not shown")
local pulses = badge.pulse.plays
source.alliKills = source.alliKills + 5
ui:Refresh(); drain()
assert(badge.pulse.plays == pulses + 1 and badge.check:IsShown(), "Live totals did not pulse the check")
now = now + 3
ui:Refresh(); drain()
assert(badge.pulse.plays == pulses + 1, "The check pulsed without new kills")
badge.scripts.OnEnter(badge)
assert(tip.lines[1] == "Ranking up to date", "Badge tooltip title wrong: " .. tostring(tip.lines[1]))
source.fromSavedCache = true
ui:Refresh(); drain()
assert(badge.arrow:IsShown() and badge.anim.playing, "The saved preview did not show the arrow")
assert(not frame.subtitle.text:find("updating", 1, true), "The subtitle still shows a second updating text")
source.fromSavedCache = nil
Overlord.InstanceSuspended = true
ui:Refresh(); drain()
assert(not badge:IsShown() and not badge.anim.playing, "Badge shown in an instance")
Overlord.InstanceSuspended = nil
badgeState = "SYNCING"
ui:Refresh(); drain()
assert(badge.anim.playing, "Badge did not come back after the instance")
ui:Hide(); drain()
assert(not badge.anim.playing, "Closing the panel left the arrow animating")
assert(#frames == framesBeforeBadge and pending() == 0, "Badge created frames or timers on refresh")
-- Shown again by its parent (Alt+Z, cinematic): the badge repaints at once, without
-- waiting for a panel refresh.
frame.shown = true
frame.scripts.OnShow(frame)
assert(badge:IsShown() and badge.arrow:IsShown() and badge.anim.playing,
    "The badge stayed frozen when the panel came back")
ui:Hide(); drain()
Overlord.Sync = nil

-- 2.6.0: the info line reads the player's own row from the display build (found in its sliced
-- walk); a row that no longer matches falls back to the walk; out of the ladder: no walk.
do
    ui:Show(); drain()
    local canonCalls = 0
    Overlord.Sync = { GetLadderCatchupState = function() return badgeState end,
        GetPlayerFullName = function() return 'Info Me-Realm' end,
        CanonicalForeverName = function(_, n) canonCalls = canonCalls + 1 return n end }
    local rows = {}
    for i = 1, 3000 do rows[i] = { name = 'Info Row' .. i, kills = 4000 - i } end
    rows[1200] = { name = 'Info Me-Realm', kills = 2800 }
    local function dcWith(index)
        return { ready = true, sortedKills = rows, rankedAlliance = 10, rankedHorde = 20, meta = {},
            sortedGuilds = {}, selfName = 'Info Me-Realm', selfIndex = index }
    end
    canonCalls = 0
    ui:RefreshInfoLines(dcWith(1200))
    assert(canonCalls <= 2 and frame.infoRight[1]._infoText:find('#1200', 1, true),
        'the build\'s own row was not used: ' .. tostring(frame.infoRight[1]._infoText) .. ' / ' .. canonCalls)
    ui:RefreshInfoLines(dcWith(5))
    assert(frame.infoRight[1]._infoText:find('#1200', 1, true), 'a stale own row was trusted')
    local unranked = dcWith(nil)
    rows[1200] = { name = 'Info Row1200', kills = 2800 }
    canonCalls = 0
    ui:RefreshInfoLines(unranked)
    assert(canonCalls <= 1 and frame.infoRight[1]._infoText:find('not ranked yet', 1, true),
        'a player out of the ladder was looked for again: ' .. canonCalls)
    Overlord.Sync = nil
    ui:Hide(); drain()
end

-- Keep/outpost lists: a mutation every few frames (an assault, a catch-up burst) no
-- longer throws the running build away; the lists are published, then rebuilt.
OverlordDB = OverlordDB or {}
OverlordDB.lastResetTimestamp = 1000
local builds, markers = 0, {}
Overlord.Leaderboard.GetSortedGuildKeeps = function(_, _, yieldWork)
    for _ = 1, 2000 do yieldWork() end
    return {}
end
Overlord.Leaderboard.GetSortedOutposts = function(_, _, yieldWork)
    builds = builds + 1
    for _ = 1, 10 do yieldWork() end
    markers[builds] = { { guild = 'Marker ' .. builds } }
    return markers[builds]
end
ui:Show(); drain()
local startBuilds = builds
local function outposts() return frame._lbSource and frame._lbSource.sortedOutposts end
local ticks = 0
ui:RefreshIfVisible()
while ticks < 400 do
    ticks = ticks + 1
    if ticks % 5 == 0 then ui:RefreshIfVisible() end
    if not tick() then break end
    local list = outposts()
    if list and list[1] and list[1].guild and list[1].guild:find('^Marker ') and builds > startBuilds then break end
end
local list = outposts()
assert(list and list[1] and list[1].guild:find('^Marker '), 'keep/outpost lists were never published while mutations kept coming')
assert(builds - startBuilds <= 3, 'each mutation restarted the keep/outpost build: ' .. (builds - startBuilds))
drain()
-- A single mutation during a build: the build is published, then rebuilt at once
-- (not after the 30 s reuse window).
ui:RefreshIfVisible()
ui:Refresh()
tick(); tick()
local before = builds
ui:RefreshIfVisible()
drain()
assert(builds == before + 2, 'a mutation during the build did not trigger a rebuild: ' .. (builds - before))
-- A weekly reset during a build throws that build away; the next one publishes.
ui:RefreshIfVisible()
ui:Refresh()
tick(); tick()
local resetBuild = builds + 1 -- the build now running (its outposts come last)
OverlordDB.lastResetTimestamp = 2000
ticks = 0
while ticks < 400 do
    ticks = ticks + 1
    assert(outposts() ~= markers[resetBuild], 'a build that straddled the weekly reset was published')
    if not tick() then break end
end
drain()
assert(builds > resetBuild and outposts() == markers[builds], 'the lists built after the weekly reset were not published')
ui:Hide(); drain()
print('Search UI: actual edit box/clear/Escape, bounded frames, original rank, scroll reset, totals, no data reads on typing, guild hover, sync badge, keep/outpost lists under mutations OK')
