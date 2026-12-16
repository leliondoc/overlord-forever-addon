-- 1.3.1: a total victory shows a raid warning, not the old full-screen frame
-- (it got in the way of players still fighting on the front). 2.0.4: no music
-- and no sound any more (the losing faction heard it too).
local now = 100
local callbacks = {}
function GetTime() return now end
function time() return 1790016000 + math.floor(now) end
function GetServerTime() return time() end
function GetLocale() return 'enUS' end
function IsInGroup() return false end
function IsInRaid() return false end
function UnitExists() return false end
function UnitName() return 'Local Tester' end
function UnitFactionGroup() return 'Alliance' end
function GetGuildInfo() return nil end
function wipe(t) for k in pairs(t) do t[k] = nil end; return t end
local methods = {}
setmetatable(methods, { __index = function() return function() end end })
local framesCreated = 0
function CreateFrame() framesCreated = framesCreated + 1; return setmetatable({}, { __index = methods }) end
C_Timer = { After = function(_, fn) callbacks[#callbacks + 1] = fn end,
    NewTicker = function() return {} end, NewTimer = function() return {} end }
Overlord = { L = {} }
assert(loadfile('Core.lua'))()
assert(loadfile('Locales.lua'))()
Overlord.PlayerFaction = 'Alliance'
assert(loadfile('Sync.lua'))()
assert(loadfile('SyncAux.lua'))()
assert(loadfile('UI.lua'))()
local L = Overlord.L
OverlordDB = { config = { soundEnabled = true } }
Overlord.Fronts = { GetCurrentFront = function() return nil end }

local notices, sounds = {}, {}
-- 2.9.1: another addon may define RaidNotice_AddMessage (a pre-12.x shim). Overlord must never
-- write into Blizzard's raid warning frame anyway: that tainted the next real raid warning in a raid
-- (RaidWarning.lua:233 "secret number value (execution tainted by 'Overlord')").
local blizzardWrites = 0
RaidWarningFrame = { AddMessage = function() blizzardWrites = blizzardWrites + 1 end }
function RaidNotice_AddMessage() blizzardWrites = blizzardWrites + 1 end
UIErrorsFrame = { AddMessage = function(_, text, r, g, b)
    notices[#notices + 1] = { text = text, color = { r = r, g = g, b = b } }
end }
local victoryMusicAvailable = false
SOUNDKIT = { UI_WARFRONTS_BATTLE_COMPLETE = 175409, RAID_WARNING = 8959 }
function PlaySound(id)
    sounds[#sounds + 1] = id
    if id == 175409 then return victoryMusicAvailable end
    return true
end

local before = framesCreated
Overlord.UI:ShowVictoryScreen(L.VICTORY_FACTION_HORDE)
assert(#notices == 1, 'Total victory did not raise an alert')
assert(notices[1].text == 'TOTAL VICTORY FOR THE HORDE!', 'Unexpected raid warning text: ' .. tostring(notices[1].text))
assert(framesCreated == before, 'A victory frame was still created')
assert(#sounds == 0, 'A total victory played music or a sound')

-- The same victory delivered again (TV, SR replay) does not repeat the alert.
Overlord.UI:ShowVictoryScreen(L.VICTORY_FACTION_HORDE)
assert(#notices == 1, 'The same victory raised a second alert')

-- Later, an Alliance victory: blue, still silent even when the client has the music.
now = now + 60
sounds = {}
victoryMusicAvailable = true
Overlord.UI:ShowVictoryScreen(L.VICTORY_FACTION_ALLIANCE)
assert(#notices == 2 and notices[2].text == 'TOTAL VICTORY FOR THE ALLIANCE!')
assert(#sounds == 0, 'A total victory played the victory music')

-- Sound option off: the alert stays silent.
now = now + 60
sounds = {}
OverlordDB.config.soundEnabled = false
Overlord.UI:ShowVictoryScreen(L.VICTORY_FACTION_HORDE)
assert(#notices == 3 and #sounds == 0, 'Victory alert played a sound with sounds disabled')
assert(blizzardWrites == 0, "An alert was written into Blizzard's raid warning frame")
Overlord:PrintRaidWarning('|cFFFFD100Keep under attack|r', true)
assert(#notices == 4 and notices[4].text == 'Keep under attack', 'PrintRaidWarning did not use the red error line')
assert(blizzardWrites == 0, "PrintRaidWarning wrote into Blizzard's raid warning frame")
print('Victory raid alert: red line, never the Blizzard raid warning frame, no frame, one alert per victory, no music or sound OK')
