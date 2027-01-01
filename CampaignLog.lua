-- CampaignLog.lua (3.0.0): the diary of the week's campaign, and what the player did in it.
--
-- The line of the fronts itself is Campaign.lua's. Here, and nowhere sent:
--   * the diary: every front won, every siege, every city leader slain (CampaignUI.lua shows it);
--   * our own honorable kills on each open front and in each besieged city, per character and per
--     week, and the feats they give (PersonalFeats.lua);
--   * the moments of a battle told to those who are in it: the last minutes before the enemy
--     capital can be assaulted, and the time left in a siege. One red line each, nobody else.
-- Nothing runs on its own: the 1 s strategic tick calls Tick (Core.lua).
Overlord = Overlord or {}
local CL = { DEEDS_MAX = 200, SOON_SEC = 300, LATE_SEC = 8, SIEGE_MARKS = { 1800, 600, 300, 60 } }
Overlord.CampaignLog = CL

local function Now() return Overlord.ServerNow() end

-- ---------------------------------------------------------------- what we did

-- OverlordCharDB.campaignLog = { week, deeds = { { place, step, hk, done } } }, oldest first.
-- place: a front's id, or "city:<map>". step: how many steps its line had made (Campaign:State().n): the
-- fight of an opened front ends with the next step, the siege of a city was opened by that one. By number
-- and never by date: the story of the line gives the steps made while we were away without their hour.
local function Deeds(write)
    local week = Overlord.Campaign and Overlord.Campaign:Week()
    if not week then return nil end
    local data = type(OverlordCharDB) == "table" and OverlordCharDB.campaignLog
    if type(data) ~= "table" or type(data.deeds) ~= "table" or tonumber(data.week) ~= week then
        if not write then return nil end
        data = { week = week, deeds = {} }
        OverlordCharDB = type(OverlordCharDB) == "table" and OverlordCharDB or {}
        OverlordCharDB.campaignLog = data
    end
    return data.deeds
end

-- The city of a siege is under our feet (either number of its map).
local function InCity(map)
    local boss = Overlord.CityBosses and Overlord.CityBosses:LeaderOf(map)
    local here = boss and C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    for _, id in ipairs(here and boss.maps or {}) do if id == here then return true end end
    return false
end

-- Where the campaign is being fought and we stand: place, steps made by its line; nil elsewhere.
function CL:Here()
    local C, fronts = Overlord.Campaign, Overlord.Fronts
    if not C or not fronts or not fronts.CAMPAIGN or Overlord.InstanceSuspended then return nil end
    if Overlord.InActiveFront then
        local id = fronts.activeFrontId
        local c = C:ContinentOf(id)
        local state = c and C:State(c)
        if state and state.front == id then return id, state.n end
        return nil
    end
    local c = Overlord:GetPlayerContinent()
    local state = c and C:State(c)
    if state and state.city and InCity(state.city) then return "city:" .. state.city, state.n end
    return nil
end

-- Our honorable kills, as the recap of our battles counts them (CombatTracker.lua); 0: we took a point
-- there (ZoneControl.lua), which is fighting for that front too.
function CL:NoteHonor(count)
    local place, step = self:Here()
    local deeds = place and Deeds(true)
    if not deeds then return end
    local last
    for i = #deeds, 1, -1 do
        if deeds[i].place == place and deeds[i].step == step then last = deeds[i] break end
    end
    if not last then
        if #deeds >= self.DEEDS_MAX then table.remove(deeds, 1) end
        last = { place = place, step = step, hk = 0 }
        deeds[#deeds + 1] = last
        if place:find("^city:") and Overlord.PersonalFeats then
            pcall(Overlord.PersonalFeats.RecordSiege, Overlord.PersonalFeats)
        end
    end
    last.hk = last.hk + (tonumber(count) or 1)
end

-- Our honorable kills at a place while its line had made that many steps, and whether we were there.
local function KillsAt(deeds, place, step)
    for _, deed in ipairs(deeds or {}) do
        if deed.place == place and deed.step == step then return deed.hk, true end
    end
    return 0, false
end

-- ---------------------------------------------------------------- the diary

-- The line a front is on this week: its continent, the line, whether `winner` takes its last front.
local function LastOf(frontId, winner)
    local C = Overlord.Campaign
    local c = C:ContinentOf(frontId)
    local _, number = C:Week()
    local line = c and C:Line(c, number)
    local fronts = line and line.fronts
    if not fronts then return nil end
    return line, fronts[winner == "Horde" and #fronts or 1] == frontId
end

-- Who took the enemy capital of a front at that second, when this client heard it: name, guild.
function CL:TakerOf(frontId, winner, at)
    local front = Overlord.Fronts:GetFront(frontId)
    local takes = OverlordDB and OverlordDB.pointTakes
    local won = front and at and type(takes) == "table" and type(takes.won) == "table" and takes.won
    local zoneId = front and (winner == "Horde" and front.allianceCapitalId or front.hordeCapitalId)
    local row = won and won[tostring(zoneId) .. ":" .. math.floor(at)]
    if type(row) ~= "table" then return nil end
    return row.name, row.guild
end

-- The week, newest first. Rows:
--   { kind = "won", at, frontId, faction, name, guild, hk }   at nil: date not known here
--   { kind = "siege", at, to, city, faction = the attacker, hk, live, fell = true the city fell, false it held, nil not known }
--   { kind = "leader", at, boss, faction = the killers', kill }
function CL:Rows()
    local rows, C = {}, Overlord.Campaign
    local deeds, now = Deeds(), Now()
    local wins = C and C:Victories() or {}
    for _, win in ipairs(wins) do
        local line, last = LastOf(win.frontId, win.faction)
        if last then
            local city = line[win.faction == "Horde" and "Alliance" or "Horde"]
            local to = win.fellAt or win.victoryTs and C:SiegeEnd(win.victoryTs)
            local hk, there = KillsAt(deeds, "city:" .. city, win.step)
            local live, fell = win.fell == nil and to ~= nil and now < to, win.fell
            -- (A siege over by its clock is held: a fall heard later corrects it.)
            if fell == nil and to and not live then fell = false end
            rows[#rows + 1] = { kind = "siege", at = win.victoryTs, to = to, city = city, faction = win.faction,
                live = live, fell = fell, hk = hk, there = there }
        end
        local hk, there = KillsAt(deeds, win.frontId, win.step - 1)
        local name, guild = self:TakerOf(win.frontId, win.faction, win.victoryTs)
        rows[#rows + 1] = { kind = "won", at = win.victoryTs, frontId = win.frontId, faction = win.faction,
            name = name, guild = guild, hk = hk, there = there }
    end
    local CB = Overlord.CityBosses
    local ok, fold = pcall(function() return CB:Fold() end)
    local kills = ok and type(fold) == "table" and fold.list or {}
    -- (Both lists are newest first already: one walk.)
    local out, k = {}, 1
    for _, row in ipairs(rows) do
        while kills[k] and row.at and kills[k].ts >= row.at do
            out[#out + 1] = { kind = "leader", at = kills[k].ts, boss = kills[k].boss, faction = kills[k].faction, kill = kills[k] }
            k = k + 1
        end
        out[#out + 1] = row
    end
    for i = k, #kills do
        out[#out + 1] = { kind = "leader", at = kills[i].ts, boss = kills[i].boss, faction = kills[i].faction, kill = kills[i] }
    end
    return out
end

-- Fronts we helped to win and sieges we fought in, this week (rows: those of Rows, when at hand).
function CL:Ours(rows)
    local fronts, sieges, hk = 0, 0, 0
    for _, row in ipairs(rows or self:Rows()) do
        if row.there then
            if row.kind == "siege" then sieges = sieges + 1
            elseif row.faction == Overlord.PlayerFaction then fronts = fronts + 1 end
        end
    end
    for _, deed in ipairs(Deeds() or {}) do hk = hk + deed.hk end
    return fronts, sieges, hk
end

-- "Last week, as last seen here: Alliance 18, Horde 21. Sieges: Ironforge 2." after `before`; nil: nothing known.
function CL:LastWeekText(before)
    local C, L = Overlord.Campaign, Overlord.L
    local last = C and L and L.CAMPAIGN_LAST_WEEK and C:LastWeek()
    if not last then return nil end
    local text, cities = string.format(L.CAMPAIGN_LAST_WEEK, last.Alliance, last.Horde), {}
    for city, times in pairs(last.sieges) do cities[#cities + 1] = Overlord.CityBosses:CityName(city) .. " " .. times end
    table.sort(cities)
    if cities[1] then text = text .. " " .. string.format(L.CAMPAIGN_LAST_SIEGES, table.concat(cities, ", ")) end
    return (before or "") .. text
end

-- A front won by our side where we have fought: once per opening, on each character (Core.lua, after
-- every turn of the line and at login).
function CL:Settle()
    local deeds, feats = Deeds(), Overlord.PersonalFeats
    if not deeds or not feats or not feats.RecordFrontWin then return end
    local wins = Overlord.Campaign:Victories()
    for _, deed in ipairs(deeds) do
        for _, win in ipairs(not deed.done and wins or {}) do
            if win.frontId == deed.place and win.step == deed.step + 1 then
                deed.done = true
                if win.faction == Overlord.PlayerFaction then pcall(feats.RecordFrontWin, feats) end
                break
            end
        end
    end
end

-- ---------------------------------------------------------------- the moments of the battle

local said, ready = {}, {}
local function Tell(c, mark, key, ...)
    if said[c] == mark then return end
    said[c] = mark
    local L = Overlord.L
    if L and L[key] then Overlord:PrintRaidWarning(string.format(L[key], ...), true) end
end

-- In the besieged city, or on the front at its gates.
local function AtSiege(c, city, side)
    if InCity(city) then return true end
    local _, number = Overlord.Campaign:Week()
    local fronts = Overlord.Campaign:Line(c, number).fronts
    return Overlord.ClosedFrontHere == fronts[side == "Alliance" and #fronts or 1]
end

-- The side that holds every point of the open front but the enemy capital; nil: none.
function CL:Storming(frontId)
    local front = Overlord.Fronts:GetFront(frontId)
    for _, side in ipairs(front and { "Alliance", "Horde" } or {}) do
        local capital, left = side == "Horde" and front.allianceCapitalId or front.hordeCapitalId, 0
        for _, zone in ipairs(front.zones or {}) do
            local owner = Overlord.Zones:GetPointSide(zone)
            if zone.id ~= capital and owner ~= side then left = left + 1 end
        end
        if left == 0 then return side, capital end
    end
end

-- Every second. Two reads and a few comparisons; a line only to a player who stands there.
function CL:Tick(now)
    local C = Overlord.Campaign
    if not C or Overlord.InstanceSuspended or not Overlord.Fronts.CAMPAIGN then return end
    for _, c in ipairs(C.CONTINENTS) do
        local state = C:State(c)
        if state and state.city then
            local left = state.to - now
            for _, mark in ipairs(self.SIEGE_MARKS) do
                if left <= mark and left > mark - self.LATE_SEC then
                    if said[c] ~= state.to - mark and AtSiege(c, state.city, state.side) then
                        Tell(c, state.to - mark, state.side == Overlord.PlayerFaction and "CAMPAIGN_LEFT_DEFEND"
                            or "CAMPAIGN_LEFT_ATTACK", Overlord.CityBosses:CityName(state.city), mark / 60,
                            Overlord.CityBosses:LeaderName(state.city))
                    end
                    break
                end
            end
        elseif state and Overlord.InActiveFront and Overlord.Fronts.activeFrontId == state.front then
            -- Before the hour: how long still. At the hour or later: once, when a side comes to hold all
            -- that the assault needs. (Seen by us to become true: a login or an arrival says nothing.)
            local wait, mark = state.openedAt + C.ASSAULT_SEC - now, state.openedAt
            if wait <= self.SOON_SEC and wait > self.SOON_SEC - self.LATE_SEC and said[c] ~= mark + 1
                and C:AssaultHour(state.front) then
                Tell(c, mark + 1, "CAMPAIGN_ASSAULT_SOON", math.floor(self.SOON_SEC / 60))
            end
            local side, capital
            if wait <= 0 then side, capital = self:Storming(state.front) end
            local seen = ready[c]
            if not seen then seen = {} ready[c] = seen end
            if side and seen.mark == mark and seen.side ~= side and said[c] ~= mark + 2 then
                local target = Overlord.Fronts:GetZone(capital)
                Tell(c, mark + 2, side == Overlord.PlayerFaction and "CAMPAIGN_ASSAULT_NOW" or "CAMPAIGN_ASSAULT_DEFEND",
                    target and target.name or "")
            end
            seen.mark, seen.side = mark, side
        end
    end
end

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["CampaignLog.lua"] = function() return { CL = CL, said = said, ready = ready } end
