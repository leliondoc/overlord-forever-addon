-- Call to arms (1.2.1, sound 1.2.2): one call every 4 hours for the whole faction, only from an active
-- front, no nearby-enemy condition, sent on the faction's Overlord channel (plus relay and
-- group), received as a raid warning without any popup. Real SyncAux on the beta fixture.
assert(loadfile("tests/forever_beta_integration.test.lua"))()

local sync = Overlord.Sync
local server = 1790100000
GetServerTime = function() return server end
IsInInstance = function() return false end
IsInGroup, IsInRaid = function() return false end, function() return false end
Overlord.InstanceSuspended = false
Overlord.PlayerFaction = "Alliance"
OverlordDB.factionCallSharedAt, OverlordDB.factionCallLastAt = nil, nil
Overlord.Zones.GetZone = Overlord.Zones.GetZone or function(_, id) return { name = "Goldshire" } end
Overlord.Fronts.GetFront = Overlord.Fronts.GetFront or function(_, id) return { name = "Elwynn Forest" } end
Overlord.L.FACTION_CALL_RECEIVED = Overlord.L.FACTION_CALL_RECEIVED or "%s calls the faction: %s (%s)!"
Overlord.L.FACTION_CALL_RECEIVED_NO_ZONE = Overlord.L.FACTION_CALL_RECEIVED_NO_ZONE or "%s calls the faction: %s!"
Overlord.L.FACTION_CALL_RECEIVED_GENERIC = Overlord.L.FACTION_CALL_RECEIVED_GENERIC or "%s calls the faction!"
Overlord.UI = Overlord.UI or {}

-- The fixture leaves a checking stub on the relay: count relay sends instead.
local relay = 0
Overlord.Relay.Broadcast = function(_, kind)
    if kind == "FC" then relay = relay + 1 end
    return 1
end
local channel = {}
sync.SendToChannel = function(_, kind, payload)
    channel[#channel + 1] = { kind = kind, payload = payload }
    return true
end
local warnings, popups = {}, 0
Overlord.PrintRaidWarning = function(_, text) warnings[#warnings + 1] = text end
Overlord.PrintNotification = function() end
Overlord.Popups = Overlord.Popups or {}
Overlord.Popups.ShowFactionCall = function() popups = popups + 1 end

-- 1. Outside an active front the call is refused.
Overlord.InActiveFront = false
assert(sync:BroadcastFactionCall("A:elwynn_goldshire:elwynn:1") == 0, "A call left from outside a front")
assert(#channel == 0, "A refused call still reached the channel")

-- 2. On a front, with no enemy nearby, the call goes out on the faction channel.
Overlord.InActiveFront = true
assert(sync:BroadcastFactionCall("A:elwynn_goldshire:elwynn:1") > 0, "A front call without enemies was refused")
assert(#channel == 1 and channel[1].kind == "FC", "The call did not use the faction's Overlord channel")
assert(relay == 1, "The call did not also go through the relay")
local remaining = sync:GetFactionCallCooldownRemaining()
assert(remaining > 4 * 3600 - 5 and remaining <= 4 * 3600, "Faction cooldown is not 4 hours: " .. remaining)

-- 2b. 2.12.1: nobody can hear it: nothing leaves, and the four hours do not start.
do
    local shared, road = OverlordDB.factionCallSharedAt, false
    OverlordDB.factionCallSharedAt = {}
    Overlord.HelpCall = { Road = function() return road end }
    assert(sync:BroadcastFactionCall("A:elwynn_goldshire:elwynn:1") == 0 and #channel == 1 and relay == 1, "a call left for nobody")
    assert(sync:GetFactionCallCooldownRemaining() == 0, "a call nobody heard costs four hours")
    road = true
    assert(sync:BroadcastFactionCall("A:elwynn_goldshire:elwynn:1") > 0 and #channel == 2)
    Overlord.HelpCall, OverlordDB.factionCallSharedAt = nil, shared
end

-- 3. Still on cooldown 3 h 59 later; free again after 4 h.
server = server + 4 * 3600 - 60
assert(sync:BroadcastFactionCall("A:elwynn_goldshire:elwynn:2") == 0, "A second call passed within 4 hours")
server = server + 61
assert(sync:GetFactionCallCooldownRemaining() == 0, "Cooldown outlived 4 hours")

-- 4. Receiving: a raid warning, no popup; the relay copy of the same call is ignored,
--    and so is any other call during the faction cooldown it starts.
OverlordDB.factionCallSharedAt = {}
sync:OnReceiveFactionCall("A:elwynn_goldshire:elwynn:3", "Ally Herald-Realm")
assert(#warnings == 1 and popups == 0, "A received call must be a raid warning without popup")
assert(warnings[1]:find("Ally Herald", 1, true), "The raid warning does not name the caller")
sync:OnReceiveFactionCall("A:elwynn_goldshire:elwynn:3", "Ally Herald-Realm")
sync:OnReceiveFactionCall("A:arathi_refuge:arathi:4", "Other Herald-Realm")
assert(#warnings == 1, "A duplicate or a second call during the faction cooldown was shown")
assert(sync:GetFactionCallCooldownRemaining() > 4 * 3600 - 5, "Receiving a call did not start the faction cooldown")

-- 4b. 2.9.0: the payload says the caller answers, and the chat line then ends with the links.
assert(sync:BuildFactionCallPayload():find(":j$"), "the faction horn does not say its caller answers")
do
    local line, place
    local print0 = Overlord.PrintNotification
    Overlord.PrintNotification = function(_, text) line = text end
    Overlord.CallAnswer = { HornLinks = function(_, kind, _, at) place = kind .. ":" .. at.zoneId .. ":" .. at.frontId return " LINKS" end }
    OverlordDB.factionCallSharedAt = {}
    sync:OnReceiveFactionCall("A:elwynn_goldshire:elwynn:9:j", "Third Herald-Realm")
    assert(#warnings == 2 and not warnings[2]:find("LINKS", 1, true), "the raid warning carries links")
    assert(line:find("LINKS$") and place == "f:elwynn_goldshire:elwynn", "the chat line lost its links")
    table.remove(warnings)
    -- 2.12.1: sounded between two points, the call says where its caller stands; a late copy, how late.
    local oldMap, oldWord, at, late = C_Map, sync.WordSaidAt, nil, nil
    C_Map = { GetBestMapForUnit = function() return 1429 end, GetMapInfo = function(m) return m == 1429 and { name = "Elwynn" } or nil end,
        GetPlayerMapPosition = function() return { GetXY = function() return 0.412, 0.533 end } end }
    sync.WordSaidAt = function(_, channel) return GetTime() - (channel == "BETA" and 70 or 0) end
    local oldZone = Overlord.Zones.GetCurrentPlayerZone
    Overlord.Zones.GetCurrentPlayerZone = function() return nil end
    local wire = sync:BuildFactionCallPayload()
    assert(wire:find("^A::[%w_]*:1429%.41%.53:j$"), "the call between two points: " .. wire)
    Overlord.CallAnswer = { HornLinks = function(_, _, _, where, age) at, late = where, age return "" end }
    local function heard(payload, name, channel)
        OverlordDB.factionCallSharedAt = {}
        sync:OnReceiveFactionCall(payload, name, channel)
        table.remove(warnings)
    end
    heard("A::elwynn:1429.41.53:j", "Fourth Herald-Realm", "BETA")
    assert(at.mapID == 1429 and at.x == 41 and at.y == 53 and late == 70, "the caller's place is lost")
    -- (A point named wins; a map or a place that is none: the front alone, as before.)
    heard("A:elwynn_goldshire:elwynn:1429.41.53:j", "Fifth Herald-Realm")
    assert(at.zoneId == "elwynn_goldshire" and not at.mapID and late == 0)
    for i, bad in ipairs({ "77.41.53", "1429.0.53", "1429.41.101", "1429.41", "12345" }) do
        heard("A::elwynn:" .. bad .. ":j", ("Herald %s-Realm"):format(string.char(96 + i):rep(4)))
        assert(not at.mapID and at.frontId == "elwynn", "taken for a place: " .. bad)
    end
    C_Map, sync.WordSaidAt, Overlord.Zones.GetCurrentPlayerZone = oldMap, oldWord, oldZone
    Overlord.CallAnswer, Overlord.PrintNotification = nil, print0
end

-- 5. A call carrying the other faction's code is ignored.
OverlordDB.factionCallSharedAt = {}
sync:OnReceiveFactionCall("H:elwynn_goldshire:elwynn:5", "Enemy Herald-Realm")
assert(#warnings == 1, "An enemy faction call was shown")
-- 6. The call plays the capital bell; if the client refuses it, a fallback still sounds.
do
    local played = {}
    local savedPlaySound, savedSoundKit = PlaySound, SOUNDKIT
    SOUNDKIT = { PVP_WARNING_ALLIANCE = 8332, PVP_WARNING_HORDE = 8174, RAID_WARNING = 8959 }
    PlaySound = function(kit) played[#played + 1] = kit; return kit ~= 6594 and kit ~= 6595 end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.soundEnabled = true
    Overlord.PlayerFaction = "Alliance"
    assert(Overlord.PlayAddonSound, "PlayAddonSound is not loaded")
    Overlord:PlayAddonSound("faction_call")
    assert(played[1] == 6594 and played[#played] == 8332, "Bell not tried first, or no fallback when refused")
    played = {}
    PlaySound = function(kit) played[#played + 1] = kit; return kit == 8959 end
    SOUNDKIT.PVP_WARNING_ALLIANCE = nil
    Overlord:PlayAddonSound("faction_call")
    assert(played[#played] == 8959, "The raid warning is not the last-resort call sound")
    for _, kit in ipairs(played) do
        assert(kit ~= 8174, "An Alliance player was given the Horde PvP warning")
    end
    PlaySound, SOUNDKIT = savedPlaySound, savedSoundKit
end
-- 7. The total victory chat line names the front (shared place resolver).
do
    Overlord.L.TOTAL_VICTORY_MSG = "   TOTAL VICTORY FOR %s!   "
    Overlord.L.TOTAL_VICTORY_FRONT_MSG = "   TOTAL VICTORY FOR %s! Front: %s   "
    local savedGetFront = Overlord.Fronts.GetFront
    Overlord.Fronts.GetFront = function(_, id) return id == "elwynn" and { mapName = "Elwynn Forest" } or nil end
    assert(sync:FormatTotalVictoryMessage("THE ALLIANCE", "elwynn") == "   TOTAL VICTORY FOR THE ALLIANCE! Front: Elwynn Forest   ",
        "The total victory message does not name the front")
    assert(sync:FormatTotalVictoryMessage("THE HORDE", nil) == "   TOTAL VICTORY FOR THE HORDE!   ",
        "A missing front must keep the plain message")
    assert(sync:FormatTotalVictoryMessage("THE HORDE", "not_a_front") == "   TOTAL VICTORY FOR THE HORDE!   ",
        "An unknown front id must never be shown raw")
    Overlord.Fronts.GetFront = savedGetFront
end
print("Forever call to arms: 4 h faction cooldown, front only, no enemy condition, channel + raid warning, sound fallback OK")
