-- HelpCall.lua: a player asks the allies of his zone for help (2.12.0).
--
-- One click in the Tools (or a key, or /ov sos), alive, dead or a ghost, in any outdoor zone. Overlord
-- users of the same faction who stand in the same zone see a small window (HelpAlert.lua), the red
-- line and a chat line with "On my way" and "Join" (CallAnswer.lua, kind "h").
--
-- Wire, on the relay, to our own faction only:
--   CH  1:<A|H>:<zone map>:<x>:<y>:<enemies>:<layer mark or 0>:<j|->
-- x, y: whole percents on that map, 0:0 when unreadable. enemies: nameplates in sight, 0 unknown.
-- j: a Join leads to the caller's layer. The caller is the packet's author and the time the
-- packet's own: neither is written. Whoever is elsewhere, or has the option off, passes it on and
-- shows nothing. Nobody answers but by a click.
Overlord = Overlord or {}
local HC = Overlord.HelpCall or {}
Overlord.HelpCall = HC
local L = Overlord.L

HC.OWN_GAP, HC.FROM_GAP = 300, 240  -- between two calls of ours; the same caller shown again (clocks differ)
HC.ALERT_GAP, HC.QUIET_MAX = 60, 2  -- window, red line and sound once a minute; then that many chat lines
HC.CARD_SEC = 60                    -- the window leaves the screen, the links live on
HC.DEAD_JOIN = true                 -- a dead caller still offers "Join"
HC.from, HC.quiet = {}, 0

local function InInstance()
    if Overlord.InstanceSuspended then return true end
    if not IsInInstance then return false end
    local ok, inside = pcall(IsInInstance)
    return ok and inside and true or false
end

local function Tell(text)
    if text then Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. text) end
end

local function Dead() return Overlord:IsPlayerDeadOrGhost() and true or false end

local function Ignored(name)
    if not (C_FriendList and C_FriendList.IsIgnored) then return false end
    local ok, yes = pcall(C_FriendList.IsIgnored, name)
    return ok and yes == true
end

local function MapName(map)
    local ok, info = pcall(C_Map.GetMapInfo, map)
    return ok and info and info.name or nil
end

-- "3 enemies, Zone" and "(54, 32)": what is unknown is left out.
local function Facts(at)
    local place = MapName(at.map)
    if not place then return nil end
    if at.n == 1 then place = L.CALLHELP_ENEMY .. ", " .. place
    elseif at.n > 1 then place = string.format(L.CALLHELP_ENEMIES, at.n) .. ", " .. place end
    return place, at.x > 0 and at.y > 0 and string.format("(%d, %d)", at.x, at.y) or nil
end

local function Whole(facts, where) return facts and facts .. (where and " " .. where or "") end

-- A payload of our faction, or nil. Also what the member list asks before passing one on.
function HC:Valid(payload)
    if type(payload) ~= "string" or #payload > 48 then return nil end
    local side, map, x, y, n, mark, join = payload:match("^1:([AH]):([1-9]%d*):(%d+):(%d+):(%d+):(%d+):([j%-])$")
    if not side or Overlord.SideBoards.FactionOf(side) ~= Overlord.PlayerFaction then return nil end
    x, y, n = tonumber(x), tonumber(y), tonumber(n)
    if #map > 6 or x > 100 or y > 100 or n > 40 then return nil end
    return { map = tonumber(map), x = x, y = y, n = n, join = join == "j",
        mark = Overlord.Shard and Overlord.Shard.ValidMark and Overlord.Shard:ValidMark(mark) or nil }
end

-- Where we stand and who is in sight; nil when the game does not say the zone.
function HC:Look()
    local ref = Overlord.GuildKillAlert:GetLocalMapRef()
    local map = ref and tonumber(ref:sub(2))
    if not map then return nil end
    local x, y = 0, 0
    local ok, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
    if ok and pos and pos.GetXY then
        local px, py = pos:GetXY()
        if px and py then
            x = math.max(0, math.min(100, math.floor(px * 100 + 0.5)))
            y = math.max(0, math.min(100, math.floor(py * 100 + 0.5)))
        end
    end
    local shard = Overlord.Shard
    return { map = map, x = x, y = y, n = math.min(40, Overlord.UI:CountEnemiesInSight()),
        mark = shard and shard.MarkForSiteLine and shard:MarkForSiteLine() or 0 }
end

-- What the others would read, for the tooltip of the row.
function HC:Facts()
    if InInstance() then return nil end
    local at = self:Where()
    if not at then return nil end
    return Whole(Facts(at))
end

-- (Core.lua, PLAYER_DEAD, PLAYER_ALIVE, PLAYER_UNGHOST.) A dead player's call tells where he fell, not
-- the graveyard.
-- (Kept with the character: a ghost who reloads still calls from there.)
function HC:SetDeath(at)
    self.death = at
    if type(OverlordCharDB) == "table" then OverlordCharDB.helpDeath = at end
end

function HC:NoteLife(event)
    if InInstance() then self:SetDeath(nil)
    elseif event == "PLAYER_DEAD" then self:SetDeath(self:Look())
    elseif not Dead() then self:SetDeath(nil) end
end

function HC:Where()
    if not Dead() then return self:Look() end
    local saved = type(OverlordCharDB) == "table" and OverlordCharDB.helpDeath
    return self.death or (type(saved) == "table" and saved.map and saved) or self:Look()
end

-- Seconds before our next call (server clock, the whole account; a clock set back blocks nothing).
function HC:Left()
    local at, now = tonumber(OverlordDB and OverlordDB.helpCallAt) or 0, Overlord.SideBoards.ServerNow()
    return at > now + self.OWN_GAP and 0 or math.max(0, self.OWN_GAP - (now - at))
end

-- Can anybody hear us? The relay accepts a message even when nothing can carry it.
-- A member of our group known to run Overlord (the others read nothing of it).
local function GroupHears()
    if not IsInGroup() then return false end
    local raid = IsInRaid()
    for i = 1, raid and 40 or 4 do
        local unit = (raid and "raid" or "party") .. i
        if UnitExists(unit) and not UnitIsUnit(unit, "player") and not Overlord.CallAnswer.IsEnemyUnit(unit) then
            local _, name = Overlord.GroupFinder:SenderKey(Overlord:SafeGetUnitName(unit, true))
            if name and Overlord.Shard:RunsOverlord(name) then return true end
        end
    end
    return false
end

-- (least: the whispers wanted in the bucket, for the horn, which goes without a reserve.)
function HC:Road(least)
    local sync, net, lane, dir = Overlord.Sync, Overlord.Relay, Overlord.GuildLane, Overlord.ChannelDirectory
    if sync:GetChannelId() and not (lane and lane:ChannelDown()) then return true end
    if GroupHears() or (lane and lane:IsActive() and lane:PeerCount() > 0) then return true end
    if dir and dir:IsActive() and dir:ChainContacts(net).names[1] and dir:HelpMayWhisper(least) then return true end
    for _, id in ipairs(sync:GetBetaBNetTargets()) do
        if sync:GetBetaBNetTargetInfo(id) == Overlord.PlayerFaction and net:IsBNetFriendAlive(id) then return true end
    end
    return false
end

-- The row of the Tools, the key, /ov sos. Every refusal is said here; none starts the delay.
function HC:Call()
    if InInstance() then Tell(L.DISABLED_IN_INSTANCE) return false end
    local left = self:Left()
    if left > 0 then
        Tell(string.format(L.CALLHELP_WAIT, Overlord.WarRoom.Clock(math.ceil(left))))
        return false
    end
    local dead = Dead()
    local at = self:Where()
    if not at then Tell(L.CALLHELP_NOWHERE) return false end
    local CA, net = Overlord.CallAnswer, Overlord.Relay
    local code = Overlord.SideBoards.CodeOf(Overlord.PlayerFaction)
    local join = CA:TakesHelpers() and (not dead or self.DEAD_JOIN)
    if Overlord.RulesetHold or not code or not net or not self:Road()
        or (net:Broadcast("CH", string.format("1:%s:%d:%d:%d:%d:%d:%s", code, at.map, at.x, at.y, at.n,
            at.mark or 0, join and "j" or "-")) or 0) == 0 then
        Tell(L.CALLHELP_NOBODY)
        return false
    end
    OverlordDB.helpCallAt = Overlord.SideBoards.ServerNow()
    CA:NoteOwnCall("h")
    Tell(L.CALLHELP_SENT)
    if Overlord.ToolsUI then Overlord.ToolsUI:Refresh() end
    return true
end

-- A call heard. (Cheap first: the zone is read before anything is kept.)
function HC:OnReceive(payload, sender, channel)
    if channel ~= "BETA" or InInstance() then return end
    local cfg = OverlordDB and OverlordDB.config
    if cfg and cfg.helpAlerts == false then return end
    local call = self:Valid(payload)
    if not call or Overlord.GuildKillAlert:GetLocalMapRef() ~= "#" .. call.map then return end
    local sync, CA, now = Overlord.Sync, Overlord.CallAnswer, GetTime()
    local key, name = Overlord.GroupFinder:SenderKey(sender)
    if not key or (sync.IsSenderLocalPlayer and sync:IsSenderLocalPlayer(name)) or sync:IsDeniedKillContributor(name)
        or Ignored(name) then return end
    if self.from[key] and now - self.from[key] < self.FROM_GAP then return end
    local age = now - sync:WordSaidAt(channel)
    if age >= CA.HELP_SEC then return end
    -- (Fighting or dead, he can help nobody: a chat line only, and the minute's alert stays for later.)
    local busy = UnitAffectingCombat("player") or Dead()
    if now - (self.quietAt or -1e9) >= self.ALERT_GAP then self.quietAt, self.quiet = now, 0 end
    local loud = not busy and now - (self.alertAt or -1e9) >= self.ALERT_GAP
    if not loud then
        if self.quiet >= self.QUIET_MAX then return end
        self.quiet = self.quiet + 1
    end
    for other, at in pairs(self.from) do if now - at >= self.FROM_GAP then self.from[other] = nil end end
    self.from[key] = now
    local facts, where = Facts(call)
    if not facts then return end
    local short = name:match("^(.-)%-") or name
    local links, row = CA:HelpLinks(name, call.map, call.x > 0 and call.y > 0 and { mapID = call.map, x = call.x, y = call.y } or nil,
        age, call.join and not sync:IsGroupMember(name))
    Overlord:PrintNotification("|cFFFFD100[Overlord]|r |cFFFF4444" .. string.format(L.CALLHELP_ALERT, short, Whole(facts, where)) .. "|r" .. links)
    if not loud then return end
    self.alertAt = now
    -- (The name alone: the zone is the reader's own, and a longer line runs across the window.)
    Overlord:PrintRaidWarning(string.format(L.CALLHELP_TITLE, short))
    if row then self:ShowCard(row, short, facts, where, call.mark) end
end

-- ---------------------------------------------------------------------------
-- The window: what it shows, second by second, and when it goes
-- ---------------------------------------------------------------------------

function HC:ShowCard(row, short, facts, where, mark)
    if not Overlord.HelpAlert then return end
    self:HideCard()
    self.card = { row = row, shown = short, place = facts, at = where, mark = mark, untilAt = GetTime() + self.CARD_SEC }
    Overlord.HelpAlert.onHide = function() HC:DropCard() end
    self:PaintCard()
    self.ticker = C_Timer.NewTicker(1, function() HC:PaintCard() end)
end

function HC:PaintCard()
    local card, CA, shard = self.card, Overlord.CallAnswer, Overlord.Shard
    if not card then return end
    local left = CA.HELP_SEC - (GetTime() - card.row.at)
    if left <= 0 or GetTime() >= card.untilAt or InInstance() or Dead() or UnitAffectingCombat("player")
        or Overlord.GuildKillAlert:GetLocalMapRef() ~= "#" .. card.row.zone then
        return self:HideCard()
    end
    -- (It reaches 0:00 when the window goes.)
    card.clock = Overlord.WarRoom.Clock(math.ceil(math.min(left, card.untilAt - GetTime())))
    -- (On his layer already, or in a group: "On my way" alone.)
    card.near = not card.row.join or CA:Grouped()
        or (card.mark ~= nil and shard ~= nil and shard.IsOurLayer ~= nil and shard:IsOurLayer(card.mark)) or false
    Overlord.HelpAlert:Paint(card)
end

function HC:DropCard()
    if self.ticker then self.ticker:Cancel() end
    self.card, self.ticker = nil, nil
end

function HC:HideCard()
    if self.card and Overlord.HelpAlert then Overlord.HelpAlert:Hide() end
    self:DropCard()
end

function HC:OnInstanceSuspend()
    self:SetDeath(nil)
    self:HideCard()
end

function HC:OnInstanceResume() end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["HelpCall.lua"] = function() return { HC = HC } end
