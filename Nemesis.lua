-- Nemesis.lua : les cinq meilleurs ennemis de la semaine, les Némésis (ex Most Wanted) (Overlord Forever).
-- Calcule localement depuis le cache deja trie du classement : aucun paquet, aucun
-- tri en plus. Un crane sur leur barre de nom et une alerte dans le chat quand l'un
-- d'eux apparait, avec des delais pour ne jamais inonder. Coupe en instance.
Overlord = Overlord or {}
local MW = Overlord.MostWanted or {}
Overlord.MostWanted = MW

MW.SIZE = 5
MW.REFRESH_SEC = 60
MW.ALERT_PER_PLAYER_SEC = 600
MW.ALERT_GLOBAL_GAP = 20
MW.ALERT_MEMORY_MAX = 64
MW.list = MW.list or {}
MW.byKey = MW.byKey or {}
MW.alertedAt = MW.alertedAt or {}
-- 2.0.4: our killing blow on one of the five Nemesis pays 10 platinum, shown like a mine's
-- gain (Ressources:AddGold). Local only and capped, as all platinum. Once per player per
-- half hour within a session (a /reload clears it; the 100 cap bounds any farming).
MW.BOUNTY = 10
MW.BOUNTY_PER_PLAYER_SEC = 1800
MW.bountyAt = MW.bountyAt or {}
-- 2.11.0: the enemies the player marks, kept with the character (OverlordCharDB.enemyMarks, names,
-- oldest first) and told to nobody. The same place on the nameplate and the same line of chat as a
-- Nemesis, with their own icon; apart from the five: no bounty, no skull in the ranking, nothing
-- erased at the weekly reset, and heard even with the Nemesis alerts off.
MW.MARKS_MAX = 20
MW.markByKey = MW.markByKey or {}

local function T(key, fallback)
    local L = Overlord.L
    return (L and L[key]) or fallback
end

local function KeyOf(name)
    if type(name) ~= "string" or name == "" then return nil end
    local sync = Overlord.Sync
    local canon = sync and sync.CanonicalForeverName and sync:CanonicalForeverName(name) or name
    return type(canon) == "string" and canon ~= "" and canon:lower() or nil
end

local function EnemyFaction()
    local mine = Overlord.PlayerFaction
    if mine == "Alliance" then return "Horde" end
    if mine == "Horde" then return "Alliance" end
    return nil
end

local function Say(text) Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. text) end

local function InInstance()
    if Overlord.InstanceSuspended then return true end
    if IsInInstance then
        local ok, inside = pcall(IsInInstance)
        if ok and inside then return true end
    end
    return false
end

function MW:AlertsEnabled()
    local cfg = OverlordDB and OverlordDB.config
    return not (cfg and cfg.mostWantedAlerts == false)
end

function MW:SetAlertsEnabled(enabled)
    if not OverlordDB then return end
    OverlordDB.config = OverlordDB.config or {}
    OverlordDB.config.mostWantedAlerts = enabled and true or false
end

-- Les cinq premiers ennemis du cache d'affichage (deja trie par kills). Le cache est
-- construit par tranches par le classement lui-meme ; ici une simple lecture.
function MW:Refresh(force)
    if InInstance() then return end
    local now = GetTime()
    if not force and self._refreshedAt and now - self._refreshedAt < self.REFRESH_SEC then return end
    self._refreshedAt = now
    local lb = Overlord.Leaderboard
    local enemy = EnemyFaction()
    if not lb or not enemy then return end
    -- Le dernier cache construit par le classement ou le dock (jamais de reconstruction
    -- ici) ; sans aucun cache, le demander au plus une fois par 10 min.
    local cache = lb._displayCache
    -- Un cache d'une autre campagne (reset hebdo) ou d'un autre ruleset ne compte pas :
    -- jamais les joueurs de la semaine passee. On vide la liste et on redemande la vue.
    local current = type(cache) == "table" and type(cache.sortedKills) == "table"
        and cache.killSource == lb.kills
        and (not lb.IsDisplayCacheScopeCurrent or lb:IsDisplayCacheScopeCurrent(cache))
    if not current then
        self.list, self.byKey = {}, {}
        self._shortWalkList = nil
        self:RefreshPlates()
        local stale = type(cache) == "table" and type(cache.sortedKills) == "table"
            and #cache.sortedKills > 0
        local gap = stale and 60 or 600
        if lb.EnsureDisplayCache and now - (self._ensureAt or -1e9) >= gap then
            self._ensureAt = now
            pcall(lb.EnsureDisplayCache, lb)
        end
        return
    end
    -- (2.12.1: the ranking has moved since this view, and no window of ours asks for a new one: the
    -- five stayed those of the login. Ten minutes apart, read again once it is built.)
    if cache.epoch ~= (lb._displayCacheEpoch or 0) and self:AlertsEnabled() and Overlord._deferredModuleInitDone
        and lb.EnsureDisplayCache and now - (self._ensureAt or -1e9) >= 600 then
        self._ensureAt = now
        pcall(lb.EnsureDisplayCache, lb)
    end
    -- Fewer than five enemies in this very view last time: the walk went to the end
    -- and would again (a ladder change builds a new view). Keep the list.
    if cache.sortedKills == self._shortWalkList and enemy == self._shortWalkEnemy then return end
    local meta = type(cache.meta) == "table" and cache.meta or {}
    local list, byKey, rank = {}, {}, 0
    for i = 1, #cache.sortedKills do
        local row = cache.sortedKills[i]
        local info = row and meta[row.name]
        if info and info[2] == enemy and (tonumber(row.kills) or 0) > 0 then
            rank = rank + 1
            local key = KeyOf(row.name)
            if key then
                local entry = { name = row.name, key = key, kills = tonumber(row.kills) or 0, rank = rank }
                list[#list + 1] = entry
                byKey[key] = entry
            end
            if #list >= self.SIZE then break end
        end
    end
    if #list < self.SIZE then
        self._shortWalkList, self._shortWalkEnemy = cache.sortedKills, enemy
    else
        self._shortWalkList = nil
    end
    -- Barres de nom deja visibles repeintes seulement si les cinq noms ont change.
    local changed = #list ~= #self.list
    for i = 1, #list do
        if not changed and list[i].key ~= self.list[i].key then changed = true end
    end
    self.list, self.byKey = list, byKey
    if changed and self.RefreshPlates then self:RefreshPlates() end
end

-- Reset hebdo (Overlord:ResetAll) : la liste de la semaine passee disparait tout de
-- suite ; la prochaine lecture repart du cache de la nouvelle campagne.
function MW:ResetForCampaign()
    self.list, self.byKey, self.alertedAt, self.bountyAt = {}, {}, {}, {}
    self._refreshedAt, self._ensureAt, self._lastAlertAt = nil, nil, nil
    self._shortWalkList = nil
    self:RefreshPlates()
end

-- Lecture seule pour le classement (aucun recalcul pendant le dessin des lignes).
function MW:IsWanted(name)
    if not next(self.byKey) then return nil end
    local key = KeyOf(name)
    return key and self.byKey[key] or nil
end

-- Our killing blow (Combat:ProcessKill): the bounty if the victim wears the skull.
-- Returns the platinum really gained (0 at the 100 cap, which also shows nothing; a kill
-- at the cap does not use up that player's half hour).
function MW:PayBounty(victimName)
    if not next(self.byKey) or InInstance() then return 0 end
    local entry = self:IsWanted(victimName)
    if not entry then return 0 end
    local now = GetTime()
    local last = self.bountyAt[entry.key]
    if last and now - last < self.BOUNTY_PER_PLAYER_SEC then return 0 end
    -- Personal Feats (#10): credit Nemesis killing blow (per-target 30-min gate, even at 100p cap).
    self._featCreditAt = self._featCreditAt or {}
    local lastFeat = self._featCreditAt[entry.key]
    if (not lastFeat or now - lastFeat >= self.BOUNTY_PER_PLAYER_SEC)
        and Overlord.PersonalFeats and Overlord.PersonalFeats.RecordNemesisKill then
        self._featCreditAt[entry.key] = now
        pcall(Overlord.PersonalFeats.RecordNemesisKill, Overlord.PersonalFeats)
    end
    local res = Overlord.Ressources
    if not res or not res.AddGold then return 0 end
    local gained = tonumber(res:AddGold(self.BOUNTY)) or 0
    if gained > 0 then self.bountyAt[entry.key] = now end
    return gained
end

local function ShortName(name)
    return type(name) == "string" and (name:match("^(.-)%-") or name) or "?"
end

-- Crane sur la barre de nom Blizzard, a gauche de la barre de vie. Un cadre a nous par
-- unite de nameplate (40 au plus), reutilise ; jamais en instance. 2.0.2 : le crane revient
-- a la place de la couronne (11 octobre), qu'on confondait avec les insignes de rang.
MW.SKULL_SIZE = 16
MW.skulls = MW.skulls or {}
local SKULL_TEXTURE = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local MARK_TEXTURE = "Interface\\Icons\\Ability_Hunter_MarkedForDeath"
local MARK_MARKUP = "|T" .. MARK_TEXTURE .. ":14:14:0:0:64:64:5:59:5:59|t"
-- Meme image dans une ligne de texte (chat, classement, tutoriel) : taille en parametre.
local skullMarkup = {}
function MW.SkullMarkup(size)
    local markup = skullMarkup[size]
    if not markup then
        markup = "|T" .. SKULL_TEXTURE .. ":" .. size .. ":" .. size .. "|t"
        skullMarkup[size] = markup
    end
    return markup
end

function MW:HideSkull(unit)
    local skull = unit and self.skulls[unit]
    if skull then skull:Hide() end
end

function MW:HideAllSkulls()
    for _, skull in pairs(self.skulls) do skull:Hide() end
end

function MW:ShowSkull(unit, marked)
    local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit)
    local parent = plate and (plate.UnitFrame or plate)
    if not parent or not CreateFrame then return end
    local anchor = parent.healthBar or parent
    local skull = self.skulls[unit]
    if not skull then
        skull = CreateFrame("Frame", nil, parent)
        skull:SetSize(self.SKULL_SIZE, self.SKULL_SIZE)
        skull.icon = skull:CreateTexture(nil, "OVERLAY")
        skull.icon:SetAllPoints()
        self.skulls[unit] = skull
    end
    marked = marked == true
    if skull._marked ~= marked then
        skull._marked = marked
        skull.icon:SetTexture(marked and MARK_TEXTURE or SKULL_TEXTURE)
        if marked then skull.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) else skull.icon:SetTexCoord(0, 1, 0, 1) end
    end
    if skull:GetParent() ~= parent or skull._anchor ~= anchor then
        skull:SetParent(parent)
        skull:ClearAllPoints()
        skull:SetPoint("RIGHT", anchor, "LEFT", -3, 0)
        skull._anchor = anchor
    end
    skull:Show()
end

-- Anybody to look for on the nameplates? (The cheapest test, first in every event.)
function MW:Watching()
    return next(self.markByKey) ~= nil or next(self.byKey) ~= nil and self:AlertsEnabled()
end

-- The name of an enemy player and its key, or nil.
local function EnemyPlayer(unit)
    if not unit or not UnitExists(unit) or not UnitIsPlayer(unit) then return nil end
    local enemy = EnemyFaction()
    if not enemy or UnitFactionGroup(unit) ~= enemy then return nil end
    local name = Overlord.SafeGetUnitName and Overlord:SafeGetUnitName(unit, true)
    if canaccessvalue and not canaccessvalue(name) then return nil end
    return name, KeyOf(name)
end

-- Le Most Wanted affiche sur cette barre de nom, ou l'ennemi marque par le joueur, ou nil.
local function WantedEntryForUnit(unit)
    local _, key = EnemyPlayer(unit)
    if not key then return nil end
    return MW:AlertsEnabled() and MW.byKey[key] or MW.markByKey[key]
end

-- Liste changee (toutes les 60 s au plus) : repeindre les barres de nom deja visibles.
function MW:RefreshPlates()
    self:HideAllSkulls()
    if InInstance() or not self:Watching() then return end
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        local entry = unit and WantedEntryForUnit(unit)
        if entry then self:ShowSkull(unit, entry.mark) end
    end
end

function MW:OnNameplateAdded(unit)
    self:HideSkull(unit)
    if InInstance() or not self:Watching() then return end
    local entry = WantedEntryForUnit(unit)
    if not entry then return end
    self:ShowSkull(unit, entry.mark)
    -- (On a flight path nothing can be done about it: no line, and the next meeting still tells.)
    if UnitOnTaxi and UnitOnTaxi("player") then return end
    local key = entry.key
    local now = GetTime()
    if now - (self._lastAlertAt or -1e9) < self.ALERT_GLOBAL_GAP then return end
    if now - (self.alertedAt[key] or -1e9) < self.ALERT_PER_PLAYER_SEC then return end
    self._lastAlertAt = now
    local count = 0
    for k, at in pairs(self.alertedAt) do
        if now - at >= self.ALERT_PER_PLAYER_SEC then self.alertedAt[k] = nil else count = count + 1 end
    end
    if count >= self.ALERT_MEMORY_MAX then return end
    self.alertedAt[key] = now
    if entry.mark then
        Overlord:PrintNotification("|cFFFF4444[Overlord]|r " .. MARK_MARKUP .. " "
            .. string.format(T("MW_MARK_ALERT", "Marked enemy nearby: %s!"), ShortName(entry.name)))
        return
    end
    local factionName = Overlord.Zones and Overlord.Zones.GetEnemyFactionName
        and Overlord.Zones:GetEnemyFactionName() or EnemyFaction() or "?"
    local text = string.format(T("MW_ALERT", "Nemesis nearby: %s (#%d %s, %d HK this week)!"),
        ShortName(entry.name), entry.rank, factionName, entry.kills)
    if Overlord.PrintNotification then
        Overlord:PrintNotification("|cFFFF4444[Overlord]|r " .. MW.SkullMarkup(14) .. " " .. text)
    end
end

-- ---------- The player's own marks ----------
-- create: on a click of the player's (a new character has no saved table yet).
local function StoredMarks(create)
    if type(OverlordCharDB) ~= "table" then
        if not create then return nil end
        OverlordCharDB = {}
    end
    if type(OverlordCharDB.enemyMarks) ~= "table" then OverlordCharDB.enemyMarks = {} end
    return OverlordCharDB.enemyMarks
end

function MW:LoadMarks()
    local names = StoredMarks()
    self.markByKey = {}
    for i = #(names or {}), 1, -1 do
        local key = KeyOf(names[i])
        if key and not self.markByKey[key] then
            self.markByKey[key] = { name = names[i], key = key, mark = true }
        else
            table.remove(names, i)
        end
    end
end

-- The names, oldest mark first.
function MW:MarkNames()
    local out = {}
    for i, name in ipairs(StoredMarks() or {}) do out[i] = ShortName(name) end
    return out
end

local function RemoveMark(names, key)
    for i = #names, 1, -1 do
        if KeyOf(names[i]) == key then table.remove(names, i) end
    end
    MW.markByKey[key] = nil
end

-- /ov mark, and the right click on the Nemesis choice of the Tools flap: the target marked, or its
-- mark removed. typed: the mark of that name removed (who is out of sight cannot be targeted).
function MW:HandleMark(typed)
    if InInstance() then return Say(T("DISABLED_IN_INSTANCE", "Overlord is disabled in instances.")) end
    local names = StoredMarks(true)
    local name, key
    if typed then
        key = KeyOf(typed)
        for _, stored in ipairs(names) do
            if KeyOf(stored) == key or ShortName(stored):lower() == typed:lower() then name, key = stored, KeyOf(stored) end
        end
        if not name then return Say(string.format(T("MW_MARK_UNKNOWN", "%s is not marked."), typed)) end
    else
        name, key = EnemyPlayer("target")
        if not key then return Say(T("MW_MARK_TARGET", "Target an enemy player first.")) end
    end
    if self.markByKey[key] then
        RemoveMark(names, key)
        Say(string.format(T("MW_MARK_OFF", "%s is no longer marked."), ShortName(name)))
    else
        local oldest = #names >= self.MARKS_MAX and names[1]
        if oldest then RemoveMark(names, KeyOf(oldest)) end
        names[#names + 1] = name
        self.markByKey[key] = { name = name, key = key, mark = true }
        -- (He is on screen: no alert for him at once.)
        self.alertedAt[key] = GetTime()
        Say(oldest and string.format(T("MW_MARK_OLDEST", "%s is marked. Your oldest mark, %s, is removed (%d at most)."),
                ShortName(name), ShortName(oldest), self.MARKS_MAX)
            or string.format(T("MW_MARK_ON", "%s is marked (%d of %d)."), ShortName(name), #names, self.MARKS_MAX))
    end
    self:RefreshPlates()
    -- (The banner of a capturer in sight makes room for the mark, or takes its place back.)
    if Overlord.CaptorSpot and Overlord.CaptorSpot.AskLook then Overlord.CaptorSpot:AskLook() end
end

-- Instance : plus aucun evenement lu (voir Overlord:SuspendForInstance).
function MW:OnInstanceSuspend()
    if self.frame then
        self.frame:UnregisterEvent("NAME_PLATE_UNIT_ADDED")
        self.frame:UnregisterEvent("NAME_PLATE_UNIT_REMOVED")
    end
    self:HideAllSkulls()
end

local function EnsureTicker()
    if MW.ticker or not C_Timer or not C_Timer.NewTicker then return end
    MW.ticker = C_Timer.NewTicker(MW.REFRESH_SEC, function() pcall(MW.Refresh, MW, true) end)
end
MW.EnsureTicker = EnsureTicker

function MW:OnInstanceResume()
    if self.frame then
        self.frame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
        self.frame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
    end
    EnsureTicker()
    self:Refresh(true)
end

if CreateFrame then
    local frame = CreateFrame("Frame")
    MW.frame = frame
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    frame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
    frame:SetScript("OnEvent", function(_, event, unit)
        if event == "NAME_PLATE_UNIT_ADDED" then
            -- Le plus courant et le moins cher d'abord ; jamais d'unite lue en instance.
            -- Une barre recyclee ne garde jamais le crane de l'unite precedente.
            if unit and MW.skulls[unit] then MW.skulls[unit]:Hide() end
            if not MW:Watching() or InInstance() then return end
            pcall(MW.OnNameplateAdded, MW, unit)
        elseif event == "NAME_PLATE_UNIT_REMOVED" then
            if unit and MW.skulls[unit] then MW.skulls[unit]:Hide() end
        elseif event == "PLAYER_ENTERING_WORLD" then
            MW:LoadMarks()
            EnsureTicker()
            if not InInstance() and C_Timer and C_Timer.After then
                C_Timer.After(10, function() pcall(MW.Refresh, MW, true) end)
            end
        end
    end)
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["Nemesis.lua"] = function() return { MW = MW, skullMarkup = skullMarkup } end
