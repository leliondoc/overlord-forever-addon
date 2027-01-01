-- The guild window (2.9.2): the officers' notes (order, musters, sign-ups, war, challenge) on guild
-- addon messages, the one answer to a login ask, the instance cut, the reminder, and the window.
local clock = 1000
local now = 1795000000
function GetTime() return clock end
function GetServerTime() return now end
time = function(t) if t then return os.time(t) end return now end
date = os.date
function GetLocale() return "frFR" end
local inInstance = false
function IsInInstance() return inInstance end
local inGuild = true
function IsInGuild() return inGuild end
local myRank = 1
function GetGuildInfo(unit)
    if unit ~= "player" or not inGuild then return nil end
    return "Iron Vanguard", myRank == 0 and "Guild Master" or (myRank == 1 and "Officer" or "Member"), myRank
end
function UnitName(unit) if unit == "player" then return "Troma" end end
function canaccessvalue() return true end
local roster = {
    { "Troma-Forever", "Officer", 1, "WARRIOR", true },
    { "Kaelith-Forever", "Guild Master", 0, "MAGE", true },
    { "Waldo-Forever", "Member", 4, "ROGUE", true },
    { "Neon-Forever", "Member", 4, "PRIEST", false },
    { "Quiet-Forever", "Member", 4, "MAGE", true },
}
local rosterShown = true
function GetNumGuildMembers() return rosterShown and #roster or 0 end
function GetGuildRosterInfo(i)
    local r = roster[i]
    return r[1], r[2], r[3], 60, nil, "Arathi", "", "", r[5], 0, r[4]
end
local timers = {}
local function RunTimers(upTo)
    local ran = true
    while ran do
        ran = false
        table.sort(timers, function(a, b) return a.at < b.at end)
        for i, t in ipairs(timers) do
            if t.at <= upTo then
                table.remove(timers, i)
                clock = math.max(clock, t.at)
                t.fn()
                ran = true
                break
            end
        end
    end
    clock = math.max(clock, upTo)
end
local tickers = {}
C_Timer = {
    After = function(sec, fn) timers[#timers + 1] = { at = clock + sec, fn = fn } end,
    NewTicker = function(sec, fn)
        local t = { fn = fn }
        function t:Cancel() self.cancelled = true end
        tickers[#tickers + 1] = t
        return t
    end,
}
C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
C_GuildInfo = { GuildRoster = function() end }

local sent, printed = {}, {}
OverlordDB = {}
Overlord = {
    L = {},
    PlayerFaction = "Alliance",
    PrintNotification = function(_, msg) printed[#printed + 1] = msg end,
    GetLastResetTimestamp = function() return now - 2 * 86400 end,
    Sync = {
        GetPlayerFullName = function() return "Troma" end,
        SendAddonChecked = function(_, msg, chatType, target, prefix)
            assert(chatType == "GUILD" and target == nil and prefix == "OverlordGH", "guild messages only")
            assert(#msg <= 255, "a message over 255 bytes")
            sent[#sent + 1] = msg
            return true
        end,
    },
    Leaderboard = { playerInfo = { ["Grom-Forever"] = { guild = "Blood Oath" } } },
}

assert(loadfile("GuildHallLocales.lua"))()
assert(loadfile("GuildHall.lua"))()
local GH = Overlord.GuildHall
GH.Random = function() return 0.5 end
GH.T = function(k) return Overlord.L[k] or k end
assert(Overlord.L.GH_TITLE == "Forteresse de guilde", "French texts")

local function from(sender, ...)
    GH:OnEvent("CHAT_MSG_ADDON", "OverlordGH", table.concat({ ... }, "\t"), "GUILD", sender)
end

-- ============================================================
-- 1. Typed text: one line, no escape codes, cut on a whole character.
-- ============================================================
assert(GH.Clean("  Rally |cFFFF0000now|r\tat\nthe keep  ", 150) == "Rally cFFFF0000now r at the keep", "escape codes stay out")
local cut = GH.Clean("Défense é", 9)
assert(cut == "Défense", "a character cut in two is dropped: [" .. cut .. "]")
assert(GH.Clean("aé", 3) == "aé" and GH.Clean("aéb", 3) == "aé", "a whole character at the cut stays")

-- ============================================================
-- 2. The order: officers only, the newest wins.
-- ============================================================
assert(GH:SetOrder("Everyone to Arathi at 21:00", 3))
local book = GH:Book(false)
assert(book.order.author == "Troma" and book.order.untilAt == now + 3 * 3600, "our own order is kept")
assert(#sent == 1 and sent[1]:sub(1, 2) == "O\t", "and sent once")
-- A member cannot write one, even naming an officer as the author... only the roster's officers count.
from("Waldo-Forever", "O", now + 5, "Waldo", now + 3600, "Waldo was here")
assert(book.order.author == "Troma", "a member's order is refused")
-- Nor can he sign one with an officer's name: live, the sender must be the author.
from("Waldo-Forever", "O", now + 6, "Kaelith", now + 3600, "Forged in Kaelith's name")
assert(book.order.author == "Troma", "a live note signed by somebody else is refused")
-- An older order of the guild master loses to ours, a newer one wins.
from("Kaelith-Forever", "O", now - 10, "Kaelith", now + 3600, "Old order")
assert(book.order.text == "Everyone to Arathi at 21:00", "an older order loses")
from("Kaelith-Forever", "O", now + 10, "Kaelith", now + 7200, "Defend Stromgarde")
assert(book.order.text == "Defend Stromgarde" and GH:ActiveOrder(book).author == "Kaelith", "a newer order wins")
-- Cleared: an empty order, and nothing shown.
from("Kaelith-Forever", "O", now + 20, "Kaelith", 0, "")
assert(GH:ActiveOrder(book) == nil, "a cleared order shows nothing")

-- ============================================================
-- 3. Musters and sign-ups.
-- ============================================================
sent = {}
local start = now + 600
local id = GH:SaveEvent(nil, start, "Raid on Tarren Mill", "Southshore", "Bring potions")
assert(id and book.events[id].title == "Raid on Tarren Mill" and #sent == 1, "a muster saved and sent")
assert(not GH:SaveEvent(nil, now - 7200, "Too late", "", ""), "a muster in the past is refused")
-- A guild mate signs up for himself; nobody signs up for another.
from("Waldo-Forever", "R", id, now + 30, "Waldo", 1)
from("Waldo-Forever", "R", id, now + 31, "Neon", 1)
local going = GH:Going(book, id)
assert(#going == 1 and going[1] == "Waldo", "Waldo goes, Neon was not signed up by Waldo")
-- Our own sign-up: once every 2 s at most.
assert(GH:SetGoing(id, true) and GH:IsGoing(book, id, "Troma"))
assert(not GH:SetGoing(id, false), "a second click within 2 s does nothing")
clock = clock + 3
-- A muster from a member is refused.
from("Waldo-Forever", "E", "abc123", now + 40, "Waldo", now + 900, "Fake", "", "")
assert(book.events.abc123 == nil, "a member cannot call a muster")
-- Deleted: a tombstone, and an older copy cannot bring it back.
sent = {}
local copy = GH.EventLine(id, book.events[id])
-- (Sign-ups go with the muster itself, not with the deletion: the same lists on every client,
-- whatever came first.)
assert(GH:DeleteEvent(id) and book.events[id].start == 0 and book.events[id].was == start, "deleted, its start kept")
local parts = {}
for part in (copy .. "\t"):gmatch("([^\t]*)\t") do parts[#parts + 1] = part end
from("Kaelith-Forever", unpack(parts))
assert(book.events[id].start == 0, "an older copy does not bring a deleted muster back")
assert(#GH:Upcoming(book) == 0, "nothing to come")

-- ============================================================
-- 4. The login ask: answered only by who holds something else; one answer, its copies lowercase,
--    closed by "Z"; never twice a minute unless the asker follows an answer cut short.
-- ============================================================
-- (An ask and an announce as another client sends them: the mark, the moment, the digests. The
-- moment is past our newest stamp and the 20 s a digest leaves out, so our notes just made count.)
local EMPTY = GH:EncodeBuckets({})
local function Cut() return math.min(now + 290, math.max(now, tonumber(book.rev) or 0) + GH.DIGEST_SETTLE + 10) end
-- (Each answer names the ask it answers: by default ours.)
local function AskAs(name, since, again, newer, buckets)
    local enc = buckets or EMPTY
    from(name, "Q", since, Cut(), newer or 0, again and 1 or 0, enc)
    return GH.AskKey(since, nil, newer or 0, enc)
end
local function AnnounceAs(name, rev, since, n, newer, buckets, forKey)
    forKey = forKey or (GH._myAsk and GH._myAsk.key) or (GH._lastAsk and GH._lastAsk.key) or "none"
    from(name, "A", rev, since, n, Cut(), newer or 0, buckets or EMPTY, "", forKey)
end
id = GH:SaveEvent(nil, now + 1200, "Defend Hammerfall", "Arathi", "")
GH:SetGoing(id, true)
-- (Past the 20 s within which an asker heard our notes live.)
clock = clock + 25
sent = {}
AskAs("Neon-Forever", 0)
assert(#sent == 0, "no answer at once")
RunTimers(clock + 20)
local a = {}
for part in (sent[1] .. "\t"):gmatch("([^\t]*)\t") do a[#a + 1] = part end
assert(a[1] == "A" and tonumber(a[3]) == 0 and tonumber(a[4]) == #sent - 2, "the answer announces its lines: " .. sent[1])
local kinds = {}
for i = 2, #sent - 1 do kinds[sent[i]:sub(1, 1)] = (kinds[sent[i]:sub(1, 1)] or 0) + 1 end
assert(kinds.o == 1 and kinds.e == 2 and kinds.r == 1, "order, both musters (one deleted) and our sign-up, as copies: " .. table.concat(sent, " | "))
assert(sent[2]:sub(1, 1) == "o" and sent[#sent]:find("^Z\t"), "the order first, the end last")
local lastAnswer = #sent
sent = {}
AskAs("Neon-Forever", 0)
RunTimers(clock + 20)
assert(#sent == 0, "not twice within a minute (the second waits for its end)")
AskAs("Neon-Forever", 0, true)
RunTimers(clock + 20)
assert(#sent == lastAnswer, "but again right away for an answer cut short")
clock = clock + 61
-- Somebody else announces an answer from the same mark, holding what we hold: we stay quiet.
sent = {}
local mine, myBuckets = GH:Digest(book, 0, Cut())
local neonKey = AskAs("Neon-Forever", 0)
AnnounceAs("Kaelith-Forever", book.rev, 0, 3, mine, GH:EncodeBuckets(myBuckets), neonKey)
RunTimers(clock + 20)
assert(#sent == 0, "another answered for everybody")
-- One holding something else does not silence us: what he lacks may be what the asker lacks.
clock = clock + 61
local waldoKey = AskAs("Waldo-Forever", 0)
AnnounceAs("Kaelith-Forever", book.rev, 0, 3, mine + 1, GH:EncodeBuckets(myBuckets), waldoKey)
RunTimers(clock + 70)
assert(#sent > 0 and sent[1]:find("^A\t"), "we still answer when the other holds something else")
-- An asker holding what we hold gets nothing.
sent = {}
clock = clock + 61
AskAs("Neon-Forever", 0, false, mine, GH:EncodeBuckets(myBuckets))
RunTimers(clock + 20)
assert(#sent == 0, "the asker holds the same notes")
-- One whose mark is wrong (a note below it he never got) gets that note back from the buckets.
clock = clock + 61
local holed = {}
for i = 1, GH.BUCKETS do holed[i] = myBuckets[i] end
holed[1] = (holed[1] + 7) % (36 ^ 4)
local _, underBuckets = GH:Digest(book, Cut(), Cut())
local full
for i = 1, GH.BUCKETS do
    holed[i] = underBuckets[i]
    if not full and underBuckets[i] ~= 0 then full = i end
end
-- (One bucket where we hold a note: his sum there is short of it.)
holed[full] = (holed[full] + 7) % (36 ^ 4)
AskAs("Gogeta-Forever", Cut(), false, 0, GH:EncodeBuckets(holed))
RunTimers(clock + 70)
assert(#sent > 0 and sent[1]:find("^A\t"), "a hole under the mark is answered")
-- Our own mark: moved by an answer heard whole from at or below it, never by a part of one.
local mark0 = book.syncRev
from("Kaelith-Forever", "Z", now - 500, 2)
assert(book.syncRev == mark0, "an end heard without its start moves nothing")
AnnounceAs("Kaelith-Forever", book.rev, 0, 2)
from("Kaelith-Forever", "o", now + 20, "Kaelith", 0, "")
from("Kaelith-Forever", "Z", now - 500, 2)
assert(book.syncRev == mark0, "an answer with a line missing moves nothing")
AnnounceAs("Kaelith-Forever", book.rev, 0, 1)
from("Kaelith-Forever", "o", now + 20, "Kaelith", 0, "")
from("Kaelith-Forever", "Z", now - 500, 1)
assert(book.syncRev == now - 500, "a whole answer moves the mark: " .. tostring(book.syncRev))
AnnounceAs("Kaelith-Forever", book.rev, 0, 1)
from("Kaelith-Forever", "o", now + 20, "Kaelith", 0, "")
from("Kaelith-Forever", "Z", now + 400, 1)
assert(book.syncRev == now - GH.SYNC_OVERLAP, "never closer than a minute to now")
-- A copy outside an answer is not read.
from("Kaelith-Forever", "o", now + 30, "Kaelith", now + 3600, "A stray copy")
assert(not GH:ActiveOrder(book), "a stray copy is dropped")
-- Our ask after an answer cut short: one more ask from the new mark.
sent = {}
book.syncRev = 0
assert(GH:SendAsk(0) and sent[1]:find("^Q\t0\t"), "our ask carries the mark")
sent = {}
AnnounceAs("Kaelith-Forever", now + 50, 0, 1)
from("Kaelith-Forever", "o", now + 20, "Kaelith", 0, "")
from("Kaelith-Forever", "Z", now - 300, 1)
RunTimers(clock + 5)
assert(#sent == 1 and sent[1]:find("^Q\t[^\t]*\t[^\t]*\t[^\t]*\t1\t"), "cut short: asked once more: " .. tostring(sent[1]))
-- An answer that stops before its end: one more ask, never two.
GH._askedGuild = GH:BookKey()
sent = {}
GH._myAsk = nil
assert(GH:SendAsk(0))
AnnounceAs("Kaelith-Forever", now + 50, 0, 5)
from("Kaelith-Forever", "o", now + 20, "Kaelith", 0, "")
clock = clock + 120
GH:CatchUp()
assert(#sent == 2 and sent[2]:find("^Q\t"), "a stopped answer: asked once more")
AnnounceAs("Kaelith-Forever", now + 50, 0, 5)
clock = clock + 120
GH:CatchUp()
assert(#sent == 2, "never twice: " .. table.concat(sent, " | "))
GH._myAsk = nil

-- ============================================================
-- 5. The roster not read yet: notes wait for it.
-- ============================================================
rosterShown = false
GH:MarkRosterDirty()
from("Kaelith-Forever", "O", now + 100, "Kaelith", now + 3600, "Hold the bridge")
assert(not GH:ActiveOrder(book), "waits for the roster")
rosterShown = true
GH:OnEvent("GUILD_ROSTER_UPDATE")
assert(GH:ActiveOrder(book).text == "Hold the bridge", "read once the roster is there")

-- ============================================================
-- 6. Instances: nothing sent, nothing read.
-- ============================================================
inInstance = true
sent = {}
assert(not GH:SetOrder("x", 1) or #sent == 0, "nothing leaves in an instance")
from("Kaelith-Forever", "O", now + 200, "Kaelith", now + 3600, "Read in a dungeon")
assert(GH:ActiveOrder(book).text ~= "Read in a dungeon", "nothing is read in an instance")
inInstance = false

-- ============================================================
-- 7. The war: our killing blows on the enemy guild.
-- ============================================================
sent = {}
assert(GH:DeclareWar("Blood Oath") and book.war.faction == "Horde" and book.war.since == now, "war declared")
GH:NoteOwnBlow("Grom-Forever", nil)
GH:NoteOwnBlow("Grom-Forever", nil)
GH:NoteOwnBlow("Somebody-Forever", nil)
assert(GH:WarScore(book) == 2, "two blows on Blood Oath, none on an unknown guild")
sent = {}
RunTimers(clock + 6)
assert(#sent == 1 and sent[1]:find("^K\t") and sent[1]:find("\t2\t", 1, true), "the blows leave together: " .. tostring(sent[1]))
from("Waldo-Forever", "K", book.war.since, "Waldo", 3, now + 300)
from("Waldo-Forever", "K", book.war.since, "Neon", 9, now + 300)
assert(GH:WarScore(book) == 5, "Waldo's three count, nobody counts for another")
from("Waldo-Forever", "K", book.war.since - 50, "Waldo", 40, now + 400)
assert(GH:WarScore(book) == 5, "kills of another war do not count")
-- Inside an answer, the kills of others ride along as copies, no more than announced; live, nobody
-- writes another's kills.
AnnounceAs("Kaelith-Forever", book.rev, 0, 1)
from("Kaelith-Forever", "k", book.war.since, "Neon", 4, now + 200)
assert(GH:WarScore(book) == 9, "Neon's kills came in Kaelith's answer: " .. GH:WarScore(book))
from("Kaelith-Forever", "k", book.war.since, "Waldo", 50, now + 250)
assert(GH:WarScore(book) == 9, "no more copies than announced")
from("Kaelith-Forever", "K", book.war.since, "Waldo", 50, now + 250)
assert(GH:WarScore(book) == 9, "live, nobody writes another's kills")
AnnounceAs("Kaelith-Forever", now + 900, 0, 1)
from("Kaelith-Forever", "k", book.war.since, "Waldo", 50, now + 260)
assert(GH:WarScore(book) == 9, "an answer from the future opens nothing")
now = now + 500
GH:DeclareWar("")
assert((book.war.enemy or "") == "" and GH:WarScore(book) == 0, "war over")

-- ============================================================
-- 8. The week's challenge.
-- ============================================================
assert(GH:SetChallenge(1500) and GH:ActiveChallenge(book).goal == 1500, "challenge set")
local reset = Overlord.GetLastResetTimestamp
Overlord.GetLastResetTimestamp = function() return now + 10 end
assert(GH:ActiveChallenge(book) == nil, "a challenge ends with its week")
Overlord.GetLastResetTimestamp = reset

-- ============================================================
-- 9. The reminder: 15 minutes before, once, to those who go.
-- ============================================================
printed = {}
local soon = GH:SaveEvent(nil, now + 14 * 60, "Siege of Stromgarde", "Arathi", "")
local other = GH:SaveEvent(nil, now + 10 * 60, "Not for me", "", "")
clock = clock + 3
GH:SetGoing(soon, true)
GH:CheckReminders()
GH:CheckReminders()
-- (Defend Hammerfall, joined in part 4, starts within 15 minutes too; "Not for me" is not joined.)
local all = table.concat(printed, " / ")
assert(#printed == 2 and all:find("Siege of Stromgarde", 1, true) and all:find("Arathi", 1, true)
    and all:find("Defend Hammerfall", 1, true) and not all:find("Not for me", 1, true),
    "one reminder per muster we go to, once: " .. all)
assert(other)

-- ============================================================
-- 10. Officers only: a member's buttons do nothing.
-- ============================================================
myRank = 4
assert(not GH:CanEdit() and not GH:SetOrder("x", 1) and not GH:SaveEvent(nil, now + 900, "x", "", "")
    and not GH:DeclareWar("x") and not GH:SetChallenge(10), "a member writes nothing")
myRank = 1

-- ============================================================
-- 11. The window: built once, the fortress painted from the book, the week tab, the form.
-- ============================================================
local function noop() end
local frames = {}
local Frame = {}
Frame.__index = function(_, key)
    local m = rawget(Frame, key)
    if m ~= nil then return m end
    if type(key) == "string" and key:match("^%u") then return noop end
    return nil
end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:SetShown(v) self.shown = v and true or false end
function Frame:IsShown() return self.shown == true end
function Frame:SetText(t) self.text = t end
function Frame:GetText() return self.text end
function Frame:SetScript(name, fn) self.scripts[name] = fn end
function Frame:GetScript(name) return self.scripts[name] end
function Frame:SetSize(w, h) self.w, self.h = w, h end
function Frame:SetWidth(w) self.w = w end
function Frame:SetHeight(h) self.h = h end
function Frame:GetWidth() return self.w or 0 end
function Frame:GetHeight() return self.h or 0 end
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:SetFrameLevel(l) self.level = l end
function Frame:GetParent() return self.parent end
function Frame:GetStringWidth() return 10 end
function Frame:GetFont() return "font", 12, "" end
function Frame:GetTexCoord() return 0, 1, 0, 1 end
local function NewObject(kind, parent)
    local o = setmetatable({ kind = kind, parent = parent, scripts = {}, shown = kind ~= "Frame" and kind ~= "Button" }, Frame)
    frames[#frames + 1] = o
    return o
end
function Frame:CreateTexture() return NewObject("Texture", self) end
function Frame:CreateMaskTexture() return NewObject("MaskTexture", self) end
function Frame:CreateFontString() return NewObject("FontString", self) end
function CreateFrame(kind, _, parent) local f = NewObject(kind, parent); f.shown = true; return f end
UIParent = NewObject("Frame")
UISpecialFrames = {}
tinsert = table.insert
function BreakUpLargeNumbers(n) return tostring(n) end
function InCombatLockdown() return false end
RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 }, MAGE = { r = 0.41, g = 0.8, b = 0.94 },
    ROGUE = { r = 1, g = 0.96, b = 0.41 }, PRIEST = { r = 1, g = 1, b = 1 } }
local tipLines = {}
GameTooltip = {
    SetOwner = noop, Show = noop, Hide = noop,
    AddLine = function(_, text) tipLines[#tipLines + 1] = text end,
    AddDoubleLine = function(_, text) tipLines[#tipLines + 1] = text end,
}
GameTooltip_Hide = noop
function CreateColor(r, g, b, a) return { r, g, b, a } end
function geterrorhandler() return function(e) error(e, 0) end end
do
    local board = Overlord.Leaderboard
    Overlord.Leaderboard = { CAPTURE_RANK_LIMIT = 500 }
    assert(loadfile("SideLocales.lua"))()
    assert(loadfile("UIShared.lua"))()
    assert(loadfile("LeaderboardUI.lua"))()
    Overlord.Leaderboard = board
end
assert(loadfile("WarRoom.lua"))()
assert(loadfile("GuildKills.lua"))()
assert(loadfile("GuildKillsUI.lua"))()
assert(loadfile("GuildHallUI.lua"))()
local UI = Overlord.GuildHallUI
local WR = Overlord.WarRoom
WR.BuildMyGuildSnapshot = function()
    return { guild = "Iron Vanguard", faction = "Alliance", killsRank = 3, killsTotal = 900, guildCount = 41,
        ratingTotal = 0, holdings = {}, members = {}, vs = { { guild = "Blood Oath", faction = "Horde", took = 2, lost = 1 } } }
end
Overlord.GuildLane = { PeerCount = function() return 4 end }

-- A war and a challenge to show.
now = now + 10
GH:DeclareWar("Blood Oath")
GH:NoteOwnBlow("Grom-Forever", nil)
GH:SetChallenge(1200)
from("Kaelith-Forever", "O", now + 5, "Kaelith", now + 7200, "Hold Hammerfall tonight")

UI:Show()
local f = UI.frame
assert(f and f.shown and f.fortressPane.shown and not f.weekPane.shown, "the window opens on the fortress")
local p = f.fortressPane
local hero = p.orders
assert(p.titleFS.text == "Iron Vanguard" and hero.shown and hero.quote.text:find("Hold Hammerfall", 1, true), "the guild and the order")
-- Four online; Quiet never sent a word under Overlord: three run it (us, Kaelith and Waldo heard here).
assert(p.online.main.text == string.format(Overlord.L.GH_ONLINE_N, 3, 4) and p.lines[2].text:find("900", 1, true),
    "online, with Overlord, kills: " .. tostring(p.online.main.text))
assert(p.lines[1].text ~= "" and p.lines[3].text == string.format(Overlord.L.GH_PLACE, 3, 41), "our rank, the faction place")
assert(hero.write.shown and hero.clear.shown, "an officer sees the order buttons")
local nextCard = p.muster
assert(nextCard.name.text == "Not for me", "the soonest muster first: " .. tostring(nextCard.name.text))
-- The calendar: every day of this month with a muster is marked, and no other.
local function CheckMarks()
    local b, want, marked = date("*t", now), {}, 0
    for _, item in ipairs(GH:Upcoming(GH:Book(false))) do
        local t = date("*t", item.e.start)
        if t.year == b.year and t.month == b.month then want[t.day] = true end
    end
    for _, cell in ipairs(p.cal.cells) do
        if cell.shown then
            assert(cell.flag.shown == (want[cell.date.day] == true), "the days with a muster: " .. cell.date.day)
            if cell.flag.shown then marked = marked + 1 end
        end
    end
    return marked
end
CheckMarks()
assert(p.war.main.text == "Blood Oath" and p.war.detail.text:find("1|r", 1, true)
    and p.war.detail.text:find(string.format(Overlord.L.GH_WAR_SITES, 2, 1), 1, true), "the war: " .. tostring(p.war.detail.text))
assert(p.challenge.main.text:find("1200", 1, true) and p.challenge.detail.text:find("75 %", 1, true),
    "the challenge: " .. tostring(p.challenge.detail.text))
-- Only those who run Overlord show: Quiet is online but never heard.
local function Names() return p.online.detail.text end
assert(Names():find("Troma", 1, true) and Names():find("Kaelith", 1, true) and Names():find("Waldo", 1, true)
    and not Names():find("Quiet", 1, true), "only the names of Overlord users: " .. Names())
tipLines = {}
p.online.scripts.OnEnter(p.online)
assert(#tipLines == 1 + 3, "every name on hover: " .. #tipLines)
-- Heard on the guild lane only counts too.
Overlord.GuildLane.peers = { quiet = 1 }
Overlord.GuildLane.IsGuildMate = function(_, name) return name == "quiet" end
UI:Refresh()
assert(not Names():find("Quiet", 1, true), "the list of Overlord users is kept 10 s")
clock = clock + 11
UI:Refresh()
assert(Names():find("Quiet", 1, true), "a guild lane peer shows")
Overlord.GuildLane.peers, Overlord.GuildLane.IsGuildMate = nil, nil
-- More than names fit (hundreds in big guilds): how many of each class, names on hover.
local many = {}
for i = 1, 600 do many[i] = { name = "M" .. i, class = i <= 400 and "MAGE" or "PRIEST", rankIndex = 4, online = true } end
local realOnline = GH.OverlordOnline
GH.OverlordOnline = function() return many end
UI:Refresh()
local cells = {}
for _, cell in ipairs(p.online.classes) do if cell.shown then cells[cell.class] = cell end end
assert(Names() == "" and cells.MAGE.shown and cells.MAGE.count.text == 400 and cells.PRIEST.count.text == 200
    and not cells.DRUID, "counted by class, only the classes present")
assert(#cells.MAGE.names == UI.CLASS_TIP_MAX, "the hover lists the first 30 names")
tipLines = {}
cells.MAGE.scripts.OnEnter(cells.MAGE)
assert(#tipLines == 1 + UI.CLASS_TIP_MAX + 1, "class line, 30 names, then ...: " .. #tipLines)
GH.OverlordOnline = realOnline
UI:Refresh()
assert(not cells.MAGE.shown and Names():find("Troma", 1, true), "names again when all fit")
-- A click on a day with a muster shows it; clicked again, the next one that day.
local soonDay = date("*t", now + 14 * 60)
UI:ClickDay({ year = soonDay.year, month = soonDay.month, day = soonDay.day })
assert(nextCard.title.title.text == Overlord.L.GH_DAY_PILL, "a clicked day pins its muster")
-- Going: the button flips.
clock = clock + 3
local before = GH:IsGoing(GH:Book(false), UI._shownEvent, "Troma")
nextCard.going.scripts.OnClick(nextCard.going)
assert(GH:IsGoing(GH:Book(false), UI._shownEvent, "Troma") ~= before, "the button signs up or withdraws")
-- The month's list: a click shows that muster, its box signs up or withdraws.
do
    local list = p.events
    assert(#list.items >= 1 and list.rows[1].item == list.items[1], "the month's musters are listed")
    local last = list.items[#list.items]
    UI:PickEvent(last)
    assert(UI._shownEvent == last.id and nextCard.name.text == last.e.title, "a picked muster is shown")
    clock = clock + 3
    local row = list.rows[1]
    local id, was = row.item.id, row.item.mine
    row.check.scripts.OnClick(row.check)
    UI:Refresh()
    assert(GH:IsGoing(GH:Book(false), id, "Troma") ~= was and row.item.mine ~= was and row.check.mark.shown ~= was, "the box signs up")
    clock = clock + 3
    row.check.scripts.OnClick(row.check)
    UI:Refresh()
    UI:ClickDay({ year = soonDay.year, month = soonDay.month, day = soonDay.day })
end
-- The form: a muster typed by an officer.
UI:OpenEditor("event", nil, { year = soonDay.year, month = soonDay.month, day = soonDay.day })
local ed = f.editor
assert(ed.shown and ed.rows[1].box.shown and ed.rows[5].box.shown, "five fields for a muster")
local t2 = date("*t", now + 2 * 86400)
ed.rows[1].box:SetText("Tarren Mill again")
ed.rows[2].box:SetText(string.format("%02d/%02d", t2.day, t2.month))
ed.rows[3].box:SetText("21:15")
ed.rows[4].box:SetText("Hillsbrad")
UI:SubmitEditor()
assert(not ed.shown, "published, the form closes")
local found
for _, e in pairs(GH:Book(false).events) do if e.title == "Tarren Mill again" then found = e end end
assert(found and date("*t", found.start).hour == 21 and date("*t", found.start).min == 15, "the muster at 21:15")
if date("*t", now).month == t2.month then assert(CheckMarks() >= 1, "its day is marked") end
UI:OpenEditor("event")
ed.rows[1].box:SetText("Bad")
ed.rows[2].box:SetText("45/13")
UI:SubmitEditor()
assert(ed.shown and ed.error.text == Overlord.L.GH_BAD_INPUT, "a wrong date is told")
UI:CloseEditor()
-- Every officer link, clicked as a player would.
local function click(b, what) assert(b and b.shown, "the link is shown: " .. what); b.scripts.OnClick(b) end
-- New order, then Clear.
now = now + 2; clock = clock + 2
click(hero.write, "new order")
assert(ed.shown and ed.kind == "order", "New order opens its form")
ed.rows[1].box:SetText("Hold the farm at Arathi")
UI:SubmitEditor()
local order = GH:ActiveOrder(GH:Book(false))
assert(not ed.shown and order and order.text == "Hold the farm at Arathi", "the order is set")
assert(hero.quote.text:find("Hold the farm", 1, true), "and shown in the banner")
now = now + 2; clock = clock + 2
click(hero.clear, "clear")
UI:Refresh()
assert(not GH:ActiveOrder(GH:Book(false)), "Clear removes the order")
-- Edit opens the muster shown, filled in; Delete removes it.
UI._shownEvent, UI._pinned = found.id or UI._shownEvent, true
UI:Refresh()
local shownId = UI._shownEvent
click(nextCard.edit, "edit")
assert(ed.shown and ed.kind == "event" and ed.eventId == shownId
    and ed.rows[1].box:GetText() == GH:Book(false).events[shownId].title, "Edit opens the muster, filled in")
UI:CloseEditor()
now = now + 2; clock = clock + 2
click(nextCard.delete, "delete")
assert(GH:Book(false).events[shownId].start == 0, "Delete removes the muster")
-- The months: this one and the two after, no further either way.
local base = date("*t", now)
local function monthIndex() local m = UI._month or base return m.year * 12 + m.month end
click(p.cal.next, "next"); click(p.cal.next, "next")
assert(monthIndex() == base.year * 12 + base.month + 2 and not p.cal.next.shown, "two months ahead, then no further")
click(p.cal.prev, "prev"); click(p.cal.prev, "prev")
assert(monthIndex() == base.year * 12 + base.month and not p.cal.prev.shown, "back to this month, no earlier")
-- War: declared from its form, ended by the same link.
now = now + 2; clock = clock + 2
local hadWar = (GH:Book(false).war or {}).enemy
if hadWar and hadWar ~= "" then click(p.war.action, "war"); now = now + 2; clock = clock + 2; UI:Refresh() end
click(p.war.action, "war")
assert(ed.shown and ed.kind == "war", "the war link opens its form")
ed.rows[1].box:SetText("GET REKT")
UI:SubmitEditor()
assert(GH:Book(false).war.enemy == "GET REKT", "war declared")
now = now + 2; clock = clock + 2
click(p.war.action, "war")
assert((GH:Book(false).war.enemy or "") == "", "war ended")
-- Challenge: its form sets the goal.
now = now + 2; clock = clock + 2
UI:Refresh()
click(p.challenge.action, "challenge")
assert(ed.shown and ed.kind == "challenge", "the challenge link opens its form")
ed.rows[1].box:SetText("2000")
UI:SubmitEditor()
assert(GH:ActiveChallenge(GH:Book(false)).goal == 2000, "challenge goal set")
-- Parsing moments: a day already past is next year's.
local nowT = date("*t", now)
local past = date("*t", now - 40 * 86400)
local at = UI.ParseMoment(string.format("%d/%d", past.day, past.month), "20h", now)
assert(at and date("*t", at).year == nowT.year + 1, "a past day is next year's")
assert(UI.ParseMoment("12/12", "25:00", now) == nil and UI.ParseMoment("31/02", "20:00", now) == nil, "bad moments refused")
-- The week tab paints the War Room's former My Guild.
UI:SelectTab("week")
assert(f.weekPane.shown and not f.fortressPane.shown, "the week tab")
-- A member sees no officer link.
myRank = 4
UI:SelectTab("fortress")
assert(not hero.write.shown and not hero.clear.shown and not nextCard.add.shown and not nextCard.edit.shown and not nextCard.delete.shown
    and not p.war.action.shown and not p.challenge.action.shown, "no officer button for a member")
myRank = 1
-- No guild: the same page says so, without any button but those of the enemy guilds.
inGuild = false
UI:Refresh()
assert(p.titleFS.text == Overlord.L.GH_NOT_IN_GUILD and p.lines[1].text == Overlord.L.GH_NO_GUILD and not hero.shown, "no guild: the fortress says so")
assert(not nextCard.going.shown and not nextCard.add.shown and not p.war.action.shown and #p.events.items == 0
    and p.online.detail.text == "", "nothing of a guild left")
-- The enemy guilds without a guild: on the home page, still the first one, and behind its button.
do
    local GK, e, home = Overlord.GuildKills, f.enemiesPane, p.enemies
    UI:Hide()
    UI.activeTab = nil
    UI:Show()
    assert(f.fortressPane.shown and not e.shown and not f.weekPane.shown, "the home page first")
    assert(#home.list.items == 0 and home.list.empty.shown and home.all.shown, "an empty list invites")
    home.all.scripts.OnClick(home.all)
    assert(UI.activeTab == "enemies" and e.shown and not f.fortressPane.shown, "its button opens the whole list")
    assert(#e.list.items == 0 and e.list.empty.shown and not e.stop.shown and e.titleFS.text == Overlord.L.GK_NO_TRACK, "an empty list says so")
    assert(e.note.text == Overlord.L.GK_NOTE and e.foot.cells[4].text == "-")
    local hot = Overlord.Leaderboard.GetHotPlayerGuildState
    Overlord.Leaderboard.GetHotPlayerGuildState = function(_, name) return name:match("^(.-) %d+$") or "", 0, false end
    for i = 1, 3 do GK:NoteBlow("Skull " .. i, nil) end
    GK:NoteBlow("Blood Oath 1", nil)
    GK:NoteBlow("Nobody", nil)
    RunTimers(clock + 0.3) -- (One paint for the burst.)
    local rows = e.list.rows
    assert(#e.list.items == 2 and rows[1].cells[2].text == "Skull" and rows[1].cells[3].text == "3" and rows[1].cells[4].text == "3"
        and not rows[1].icon.shown and rows[2].cells[1].text == 2, "painted by itself")
    assert(e.foot.cells[3].text == "1" and e.foot.cells[4].text == "1" and e.note.text ~= Overlord.L.GK_NOTE, "the unknown ones at the foot")
    -- A click tracks, the guild comes first and the banner tells it; the button stops.
    rows[2].scripts.OnClick(rows[2], "LeftButton")
    RunTimers(clock + 0.3)
    assert(rows[1].cells[2].text == "Blood Oath" and rows[1].cells[1].text == 2 and rows[1].icon.shown and e.stop.shown
        and e.titleFS.text == "Blood Oath" and e.lines[1].text:find("1", 1, true), "tracked, first, on the banner")
    e.stop.scripts.OnClick(e.stop)
    RunTimers(clock + 0.3)
    assert(rows[1].cells[2].text == "Skull" and not e.stop.shown and e.titleFS.text == Overlord.L.GK_NO_TRACK, "stopped")
    -- The home page: the most killed this week, the tracked guild pinned over them, five rows at most.
    UI:SelectTab("fortress")
    for i = 1, 6 do for _ = 1, 6 + i do GK:NoteBlow("Clan" .. i .. " 1", nil) end end
    RunTimers(clock + 0.3)
    local hr = home.list.rows
    assert(#home.list.items == 5 and hr[1].cells[2].text == "Clan6" and hr[1].cells[3].text == "12" and hr[5].cells[2].text == "Clan2"
        and not hr[1].icon.shown and home.hint.text == Overlord.L.GK_HOME_TRACK, "the week's first five")
    local oath
    for _, g in ipairs(GK:List()) do if g.name == "Blood Oath" then oath = g.key end end
    GK:Track(oath)
    UI:Refresh()
    assert(#home.list.items == 5 and hr[1].cells[2].text == "Blood Oath" and hr[1].icon.shown and hr[1].cells[1].text == 8
        and hr[2].cells[2].text == "Clan6" and hr[5].cells[2].text == "Clan3" and home.hint.text == Overlord.L.GK_HOME_STOP, "the tracked one pinned")
    hr[2].scripts.OnClick(hr[2], "LeftButton")
    RunTimers(clock + 0.3)
    assert(GK:Tracked().name == "Clan6" and hr[1].cells[2].text == "Clan6" and #home.list.items == 5, "a click tracks another")
    hr[1].scripts.OnClick(hr[1], "LeftButton")
    RunTimers(clock + 0.3)
    assert(not GK:Tracked() and not hr[1].icon.shown, "clicked again, no more")
    Overlord.Leaderboard.GetHotPlayerGuildState = hot
    assert(not e.shown and f.fortressPane.shown)
    -- Victims of no known guild alone: the home page tells their count too.
    local saved = OverlordCharDB.guildKills
    OverlordCharDB.guildKills = nil
    GK:NoteBlow("Nobody", nil)
    UI:Refresh()
    assert(#home.list.items == 0 and home.list.empty.shown and home.hint.text == Overlord.L.GK_UNKNOWN .. "  1", "the unknown ones on the home page")
    OverlordCharDB.guildKills = saved
    -- Painting makes nothing new, with a guild or without.
    for _, within in ipairs({ true, false }) do
        inGuild = within
        UI:SelectTab("week") UI:SelectTab("enemies") UI:SelectTab("fortress")
        local made = #frames
        for _, tab in ipairs({ "fortress", "week", "enemies", "fortress" }) do UI:SelectTab(tab) UI:Refresh() end
        assert(#frames == made, "a repaint made " .. #frames - made .. " objects")
    end
end
inGuild = true
-- Paints: once for a burst of notes; the ticker only when something changed, the minute turned,
-- or 10 s went by.
local paints, realPaint = 0, UI.PaintWindow
UI.PaintWindow = function(...) paints = paints + 1 return realPaint(...) end
UI:Refresh()
paints = 0
GH:Changed(); GH:Changed(); GH:Changed()
RunTimers(clock + 1)
assert(paints == 1, "three notes, one paint: " .. paints)
paints = 0
UI._paintedMinute, UI._paintedAt = math.floor(now / 60), clock
UI:TickPaint()
assert(paints == 0, "nothing changed: no paint")
clock = clock + 11
UI:TickPaint()
assert(paints == 1, "10 s later: one paint")
UI.PaintWindow = realPaint
-- Instances close the window.
UI:OnInstanceSuspend()
assert(not f.shown, "closed in an instance")
inInstance = true
UI:Show()
assert(not f.shown, "does not open in an instance")
inInstance = false

-- ============================================================
-- 12. A full calendar: no new muster past 24, and one written from outside never breaks it.
-- ============================================================
clock = clock + 3
local made = 0
for i = 1, 40 do
    if GH:SaveEvent(nil, now + 3600 * (i + 1), "Muster " .. i, "", "") then made = made + 1 end
end
local live = 0
for _, e in pairs(GH:Book(false).events) do if (e.start or 0) > 0 then live = live + 1 end end
assert(live == GH.MAX_EVENTS, "24 musters at most: " .. live)
from("Kaelith-Forever", "E", "farone", now + 50, "Kaelith", now + 80 * 86400, "Far away", "", "")
live = 0
for _, e in pairs(GH:Book(false).events) do if (e.start or 0) > 0 then live = live + 1 end end
-- (The cut depends only on the musters held, never on the order they came in: the furthest goes,
-- on every client.)
assert(not GH:Book(false).events.farone and live == GH.MAX_EVENTS, "the furthest muster goes, still 24")

-- ============================================================
-- 13. A sign-up flipped within two seconds is a different note in the digest.
-- ============================================================
do
    local b1 = { events = { x = { at = 10, author = "Troma", start = now + 7200, title = "T" } },
        rsvp = { x = { neon = { name = "Neon", going = true, at = now - 100 } } }, warKills = {} }
    local b2 = { events = b1.events, rsvp = { x = { neon = { name = "Neon", going = false, at = now - 99 } } }, warKills = {} }
    local n1, k1 = GH:Digest(b1, 0, now)
    local n2, k2 = GH:Digest(b2, 0, now)
    assert(n1 ~= n2, "going at t and not going at t + 1 differ")
    local b3 = { events = { x = { at = 10, author = "Troma", start = now + 7200, title = "Other title" } },
        rsvp = b1.rsvp, warKills = {} }
    assert(GH:Digest(b3, 0, now) ~= n1, "a changed title differs")
end

-- ============================================================
-- 14. War counts only grow; a newly promoted officer's live note waits for the roster.
-- ============================================================
clock = clock + 3
now = now + 600
assert(GH:DeclareWar("Blood Oath"), "a new war")
local since14 = book.war.since
from("Waldo-Forever", "K", since14, "Waldo", 7, now + 10)
from("Waldo-Forever", "K", since14, "Waldo", 3, now + 20)
assert(GH:WarScore(book) == 7, "a lower count later never takes the score down: " .. GH:WarScore(book))
-- Quiet is promoted; his order arrives before our roster knows it.
from("Quiet-Forever", "O", now + 30, "Quiet", now + 3600, "Promoted and posting")
assert(not (GH:ActiveOrder(book) and GH:ActiveOrder(book).text == "Promoted and posting"), "not an officer in our roster yet")
assert(GH._rosterWait and #GH._rosterWait == 1, "the note waits for the roster")
roster[5][3] = 1
GH:OnEvent("GUILD_ROSTER_UPDATE")
assert(GH:ActiveOrder(book) and GH:ActiveOrder(book).text == "Promoted and posting", "read once the roster knows him")
roster[5][3] = 4
GH:MarkRosterDirty()
GH:Roster(true)

-- ============================================================
-- 15. A guild list showing online members only cannot judge copies: they are taken, and shown.
-- ============================================================
do
    local realShow = GetGuildRosterShowOffline
    GetGuildRosterShowOffline = function() return false end
    GH:MarkRosterDirty()
    clock = clock + 11
    assert(GH:Roster(true).partial, "the roster knows it is partial")
    AnnounceAs("Kaelith-Forever", book.rev, 0, 1, 0, nil, "x")
    from("Kaelith-Forever", "e", "offl1", now + 40, "Gone", now + 9000, "By an officer offline", "", "")
    local shown = false
    for _, item in ipairs(GH:Upcoming(book)) do if item.id == "offl1" then shown = true end end
    assert(shown, "a muster by an officer not listed is shown")
    GetGuildRosterShowOffline = realShow
    GH:MarkRosterDirty()
    clock = clock + 11
    GH:Roster(true)
end

print("Guild window: orders, musters, sign-ups, login answer, war, challenge, reminder, officers only, window OK")
