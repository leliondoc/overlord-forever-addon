-- 3.0.1 (GitHub issue 39): a line of ours added to a chat window scrolled up moves its scroll
-- position from our code; the game's battleground line then reads it "tainted by Overlord" and
-- fails at every frame. Our lines wait for the player to come back down.
assert(loadfile("tests/forever_leaderboard.test.lua"))()
-- (That file silences PrintNotification: the real one is read from Core.lua.)
do
    local f = assert(io.open("Core.lua", "rb"))
    local core = f:read("*a")
    f:close()
    local from = assert(core:find("function Overlord:PrintNotification(text)", 1, true))
    local to = assert(core:find("\nend", from, true))
    assert(loadstring("local Overlord = Overlord " .. core:sub(from, to + 4)))()
end
local timers, realAfter = {}, C_Timer.After
C_Timer.After = function(wait, fn) timers[#timers + 1] = { wait, fn } end
local function tick()
    local due = timers
    timers = {}
    for _, t in ipairs(due) do t[2]() end
    return #due
end
-- (Blizzard's AddMessage: a window scrolled up is moved by one line, by whoever adds the line.)
local function window()
    local f = { offset = 0, lines = {}, tainted = false }
    function f:GetScrollOffset() return self.offset end
    function f:AddMessage(text)
        self.lines[#self.lines + 1] = text
        if self.offset ~= 0 then self.offset, self.tainted = self.offset + 1, true end
    end
    return f
end
local general, tab = window(), window()
DEFAULT_CHAT_FRAME, ChatFrame3, GetChatWindowInfo = general, tab, nil
local realPrint = print
print = function(text) DEFAULT_CHAT_FRAME:AddMessage(text) end
IsInInstance = function() return false end
Overlord.InstanceSuspended = false
OverlordDB.config = OverlordDB.config or {}
OverlordDB.config.notificationChatFrame = 0

Overlord:PrintNotification("one")
assert(general.lines[1] == "one" and #timers == 0, "at the bottom: written at once, no timer")

general.offset = 4
Overlord:PrintNotification("two")
Overlord:AddChatLine("three")
assert(#general.lines == 1 and not general.tainted and general.offset == 4, "scrolled up: nothing touches the window")
assert(#timers == 1, "one timer for the wait")
assert(tick() == 1 and #timers == 1 and #general.lines == 1, "still up: asked again, one timer")

-- Another window, at the bottom, is not held by the first.
OverlordDB.config.notificationChatFrame = 3
Overlord:PrintNotification("tab")
assert(tab.lines[1] == "tab" and #timers == 1)
tab.offset = 2
Overlord:PrintNotification("tab two")
OverlordDB.config.notificationChatFrame = 0
assert(#tab.lines == 1)

-- Back down: a line that comes before the tick keeps its place behind those waiting.
general.offset = 0
Overlord:PrintNotification("four")
assert(#general.lines == 1)
tick()
assert(table.concat(general.lines, ",") == "one,two,three,four" and not general.tainted)
assert(#tab.lines == 1 and #timers == 1, "the other window still waits")
tab.offset = 0
tick()
assert(tab.lines[2] == "tab two" and #timers == 0 and Overlord._chatWaiting == nil, "nothing left: no timer")
Overlord:PrintNotification("five")
assert(general.lines[5] == "five")

-- A long absence keeps the last lines only.
general.offset = 1
for i = 1, Overlord.CHAT_WAIT_MAX + 5 do Overlord:PrintNotification("n" .. i) end
general.offset = 0
tick()
assert(#general.lines == 5 + Overlord.CHAT_WAIT_MAX and general.lines[6] == "n6")

-- In an instance the wait stops and the old alerts are dropped; a pause outside keeps them.
general.offset, general.lines = 1, {}
Overlord:PrintNotification("paused")
Overlord.InstanceSuspended = true
tick()
assert(#timers == 1, "suspended in the open world: kept")
IsInInstance = function() return true, "pvp" end
tick()
assert(#timers == 0 and Overlord._chatWaiting == nil and #general.lines == 0 and not general.tainted)

-- No scroll position to read (another chat): as before.
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) general.last = text end }
Overlord.InstanceSuspended = false
Overlord:PrintNotification("plain")
assert(general.last == "plain")
print, C_Timer.After = realPrint, realAfter

-- No line of ours goes round it: outside Core's own writer and the debug lines, nothing adds a
-- line to a chat window.
for file in io.lines("Overlord.toc") do
    file = file:gsub("%s+$", "")
    if file:match("^[%w_]+%.lua$") then
        local f = assert(io.open(file, "rb"))
        local text = f:read("*a")
        f:close()
        for line in text:gmatch("[^\n]+") do
            if line:find(":AddMessage(", 1, true) and not line:match("^%s*%-%-") then
                assert(line:find("UIErrorsFrame:AddMessage", 1, true)
                    or (file == "Core.lua" and line:find("if frame then frame:AddMessage(text)", 1, true)), file .. ": " .. line)
            end
            if not line:match("^%s*%-%-") then
                for _, word in ipairs({ "TransformMessages", "AdjustMessageColors", "RemoveMessagesByPredicate",
                    "FADEFRAMES", "UIFrameFade", "UIFrameFlash", "FCF_Fade", "SetTabAlphas" }) do
                    assert(not line:find(word, 1, true), file .. " works inside the game's chat or fades: " .. line)
                end
                assert(file == "SettingsPanel.lua" or not line:find("FCF_", 1, true), file .. ": " .. line)
            end
            if line:find("DEFAULT_CHAT_FRAME", 1, true) and not line:match("^%s*%-%-") then assert(file == "Core.lua", file) end
        end
    end
end
print("forever chat scrolled: a line waits for the window to come back down OK")
