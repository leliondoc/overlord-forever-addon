-- The diary of the week, our part in it, and the moments told on the spot (CampaignLog.lua), then the
-- window that shows them (CampaignUI.lua).
local T = assert(loadfile("tests/campaign_prelude.lua"))()
local C, fronts = T.C, T.fronts
assert(loadfile("CampaignLog.lua"))()
local CL, L = Overlord.CampaignLog, Overlord.L
T.blank()
for _, key in ipairs({ "LEFT_DEFEND", "LEFT_ATTACK" }) do L["CAMPAIGN_" .. key] = key .. " %s|%d|%s" end
L.CAMPAIGN_ASSAULT_SOON, L.CAMPAIGN_ASSAULT_NOW, L.CAMPAIGN_ASSAULT_DEFEND = "SOON %d", "NOW %s", "DEFEND %s"
local wonCount, siegeCount = 0, 0
Overlord.PersonalFeats = { RecordFrontWin = function() wonCount = wonCount + 1 end, RecordSiege = function() siegeCount = siegeCount + 1 end }
OverlordCharDB = {}
local here = 0
C_Map = { GetBestMapForUnit = function() return here end, GetMapInfo = function(id) return { name = "map" .. id } end }
Overlord.GetPlayerContinent = function() return "EK" end
Overlord.InstanceSuspended, Overlord.ClosedFrontHere = nil, nil
Overlord.PlayerFaction = "Horde"

local open = C:State("EK").front
fronts.activeFrontId, Overlord.InActiveFront = open, true

-- 1. Our kills count only where the campaign is fought.
CL:NoteHonor(3)
CL:NoteHonor(1)
assert(#OverlordCharDB.campaignLog.deeds == 1 and OverlordCharDB.campaignLog.deeds[1].hk == 4)
fronts.activeFrontId = C:Line("EK", 365).fronts[1]
CL:NoteHonor(9)
Overlord.InActiveFront = false
CL:NoteHonor(9)
Overlord.InActiveFront, Overlord.InstanceSuspended, fronts.activeFrontId = true, true, open
CL:NoteHonor(9)
Overlord.InstanceSuspended = nil
assert(select(3, CL:Ours()) == 4, "a kill away from the campaign entered the diary")
CL:Settle()
assert(wonCount == 0, "credited before the front is won")

-- 2. The last minutes before the final assault: one line each, only to those on the front.
T.red = T.red or {}
local function lines() local n = #T.red for i = n, 1, -1 do T.red[i] = nil end return n end
local state = C:State("EK")
local gate = state.openedAt + C.ASSAULT_SEC
lines()
for now = gate - 310, gate + 20 do CL:Tick(now) end
assert(#T.red == 1 and T.red[1] == "SOON 5", "the assault is told while nobody can make it: " .. table.concat(T.red, "/"))
-- (It begins when a side holds every other point: told once, each side its own words.)
local openFront, kept = fronts:GetFront(open), {}
for _, zone in ipairs(openFront.zones) do
    kept[zone] = { zone.owner, zone.status }
    if zone.id ~= openFront.allianceCapitalId then zone.owner, zone.status = "Horde", "captured" end
end
lines()
for now = gate + 21, gate + 60 do CL:Tick(now) end
assert(#T.red == 1 and T.red[1]:find("^NOW "), table.concat(T.red, "/"))
local back = openFront.zones[1].id == openFront.allianceCapitalId and openFront.zones[2] or openFront.zones[1]
back.owner = "Alliance"
CL:Tick(gate + 61)
back.owner = "Horde"
CL:Tick(gate + 62)
assert(lines() == 1, "told again after a point was lost and retaken")
-- (A reload in the middle of it says nothing.)
assert(loadfile("CampaignLog.lua"))()
CL = Overlord.CampaignLog
CL:Tick(gate + 63)
CL:Tick(gate + 64)
assert(lines() == 0, "told at login")
for zone, was in pairs(kept) do zone.owner, zone.status = was[1], was[2] end
Overlord.InActiveFront = false
CL:Tick(gate - 299)
assert(lines() == 0, "told away from the front")
Overlord.InActiveFront = true

-- 3. The Horde wins up to the capital.
local guard = 0
while C:State("EK").front do
    guard = guard + 1
    assert(guard < 9)
    local id = C:State("EK").front
    fronts.activeFrontId = id
    T.at(C:State("EK").openedAt + C.ASSAULT_SEC + 60)
    if guard ~= 2 then CL:NoteHonor(2) end
    local front = fronts:GetFront(id)
    OverlordDB.pointTakes = OverlordDB.pointTakes or { won = {} }
    OverlordDB.pointTakes.won[front.allianceCapitalId .. ":" .. T.wall] = { name = "Grosh", guild = "Oath" }
    assert(C:Win(id, "Horde", T.wall), "no win on " .. id)
    CL:Settle()
    CL:Settle()
end
assert(wonCount == guard - 1, "one credit per front we fought on: " .. wonCount)
local rows = CL:Rows()
assert(#rows == guard + 1 and rows[1].kind == "siege" and rows[1].live and rows[1].faction == "Horde" and rows[2].kind == "won")
assert(rows[2].name == "Grosh" and rows[2].guild == "Oath" and rows[2].hk == 2)
assert(rows[#rows].hk == 6 and rows[#rows - 1].hk == 0, "kills of one opening shown on another")
for i = 2, #rows do assert(rows[i].at <= rows[i - 1].at, "not newest first") end

-- 4. The siege: kills in the city, the minutes left, by side.
local city = C:Siege("EK")
Overlord.InActiveFront = false
CL:NoteHonor(1)
here = city
CL:NoteHonor(1)
CL:NoteHonor(1)
assert(siegeCount == 1 and CL:Rows()[1].hk == 2)
-- (To the other continent and back: the same siege.)
local real = CL.Here
CL.Here = function() return "durotar", 0 end
CL:NoteHonor(1)
CL.Here = real
CL:NoteHonor(1)
assert(siegeCount == 1 and CL:Rows()[1].hk == 3, "one siege counted twice")
local won, sieges, hk = CL:Ours()
assert(won == guard - 1 and sieges == 1 and hk == 4 + 2 * (guard - 1) + 4, won .. "/" .. sieges .. "/" .. hk)
lines()
local to = C:State("EK").to
for now = to - 1900, to - 1 do CL:Tick(now) end
assert(#T.red == 4 and T.red[1]:find("^LEFT_ATTACK") and T.red[1]:find("|30|") and T.red[4]:find("|1|"), table.concat(T.red, "/"))
lines()
here = 0
CL:Tick(to - 600)
assert(lines() == 0, "told away from the city")
Overlord.PlayerFaction, here = "Alliance", city
CL:Tick(to - 300)
assert(#T.red == 1 and T.red[1]:find("^LEFT_DEFEND"), tostring(T.red[1]))
Overlord.PlayerFaction = "Horde"

-- 5. A new week starts a new diary; nothing breaks without a campaign.
T.start = T.start + T.WEEK
assert(#CL:Rows() == 0 and select(3, CL:Ours()) == 0)
T.start = T.start - T.WEEK
fronts.CAMPAIGN = false
CL:Tick(to - 60)
CL:NoteHonor(1)
fronts.CAMPAIGN = true

-- 5b. Fronts won while we were away: credited by their number, without a date; a later win of the same front
-- where we did not fight is not ours.
T.blank()
OverlordCharDB, wonCount, here, T.wall = {}, 0, 0, T.START + 30
Overlord.InActiveFront, fronts.activeFrontId = true, open
T.at(C:State("EK").openedAt + 600)
CL:NoteHonor(5)
local first = C:State("EK").front
T.at(C:State("EK").openedAt + C.ASSAULT_SEC + 60)
assert(C:Win(first, "Horde", T.wall))
T.at(C:State("EK").openedAt + C.ASSAULT_SEC + 60)
assert(C:Win(C:State("EK").front, "Horde", T.wall))
-- (Heard at once with the whole story: no date for the first one.)
local text = C:Encode(C:Get("EK"), true)
T.blank()
C:Hear("EK", text)
fronts.activeFrontId = nil
CL:Settle()
local list = CL:Rows()
assert(wonCount == 1 and list[#list].at == nil and list[#list].hk == 5 and (CL:Ours()) == 1, "a win made while away is lost")
T.at(C:State("EK").openedAt + C.ASSAULT_SEC + 60)
assert(C:Win(C:State("EK").front, "Alliance", T.wall))
T.at(C:State("EK").openedAt + C.ASSAULT_SEC + 60)
assert(C:Win(C:State("EK").front, "Alliance", T.wall))
T.at(C:State("EK").openedAt + C.ASSAULT_SEC + 60)
assert(C:State("EK").front == first and C:Win(C:State("EK").front, "Horde", T.wall))
CL:Settle()
assert(wonCount == 1 and (CL:Rows()[1].hk) == 0, "credited with a front we did not fight on")

-- 5d. Taking points is fighting for a front, without one kill.
T.blank()
OverlordCharDB, wonCount, T.wall = {}, 0, T.START + 30
fronts.activeFrontId = open
T.at(C:State("EK").openedAt + C.ASSAULT_SEC + 60)
CL:NoteHonor(0)
assert(C:Win(open, "Horde", T.wall))
CL:Settle()
local f5, s5, h5 = CL:Ours()
assert(wonCount == 1 and f5 == 1 and s5 == 0 and h5 == 0, "a front won without a kill is not ours")

-- 5e. The last gate, and where the war resumes.
T.blank()
T.wall = T.START + 30
local roadOf = C:Line("EK", 365).fronts
local lastFront = fronts:GetFront(roadOf[#roadOf])
assert(not C:IsLastGate(roadOf[#roadOf], lastFront.allianceCapitalId) and C:AfterSiege("EK") == nil)
while C:State("EK").front do
    local id = C:State("EK").front
    assert(C:IsLastGate(id, fronts:GetFront(id).allianceCapitalId) == (id == lastFront.id)
        and not C:IsLastGate(id, fronts:GetFront(id).hordeCapitalId), "gate of " .. id)
    T.at(C:State("EK").openedAt + C.ASSAULT_SEC + 60)
    assert(C:Win(id, "Horde", T.wall))
end
local after, held = C:AfterSiege("EK")
assert(after == open and held == roadOf[#roadOf - 1], "where the war resumes")
Overlord.ClosedFrontHere, Overlord.InActiveFront = nil, false
here = C:Siege("EK")
assert(fronts:IsFeaturedFrontActive(), "nothing is earned in the besieged city")
here = 0
assert(not fronts:IsFeaturedFrontActive())

-- 5c. A siege that the weekly reset cuts short says so.
T.blank()
assert(C:SiegeEnd(T.start + T.WEEK - 600) == T.start + T.WEEK and C:SiegeEnd(T.start + 9000) == T.start + 9000 + C.SIEGE_SEC)

-- 6. Every text in the seven languages, with the same slots, and none missing from the code.
local function read(path) local f = assert(io.open(path, "rb")) local s = f:read("*a") f:close() return s end
local src = read("CampaignLocales.lua")
local function slots(text) local out = {} for s in text:gmatch("%%[%d$]*[sd]") do out[#out + 1] = s end return table.concat(out) end
local real, tables = Overlord.L, {}
for _, lang in ipairs({ "enUS", "frFR", "esES", "esMX", "deDE", "ruRU", "ptBR", "zhCN", "zhTW" }) do
    Overlord.L = {}
    GetLocale = function() return lang end
    assert(loadfile("CampaignLocales.lua"))()
    tables[lang] = Overlord.L
end
Overlord.L = real
for key, text in pairs(tables.enUS) do
    local _, times = src:gsub("[%s,{]" .. key .. " = ", "")
    assert(times == 7, key .. " is told in " .. times .. " languages")
    for lang, list in pairs(tables) do assert(slots(list[key]) == slots(text), lang .. " " .. key) end
end
local front = read("FrontLocales.lua")
for _, file in ipairs({ "CampaignUI.lua", "CampaignLog.lua" }) do
    for key in read(file):gmatch('"(CAMPAIGN_[%u_]+)"') do
        assert(tables.enUS[key] or front:find(key, 1, true), file .. ": no text for " .. key)
    end
end
print("Forever campaign log: kills, diary, feats, moments and texts OK")
