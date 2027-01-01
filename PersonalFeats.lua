-- PersonalFeats.lua: local, tamper-sealed lifetime PvP Feats for Overlord Forever.
-- Shown inside the Hall of Fame ("Your feats" / "Vos exploits") alongside the 15 Overlord Ranks.
--   * 0 bytes/s network: 100% local, credited only by this client's real gameplay actions.
--   * Sealed per character in OverlordDB.featsByCharacter and mirrored in OverlordCharDB.feats.
--   * Zero activity in instances; zero OnUpdate; zero timers.
Overlord = Overlord or {}
local PF = Overlord.PersonalFeats or {}
Overlord.PersonalFeats = PF

local IS_FR = (GetLocale and GetLocale() == "frFR") or false
local SEAL_MOD = 2147483647
local SEAL_SEED = 48271
local SEAL_VERSION = 1

local FEAT_DEFS = {
    { id = "fronts_3",      kind = "set",   field = "fronts",    goal = 3,    points = 10, icon = "Interface\\Icons\\INV_Misc_Map_01",
      en = { "Front Scout", "Capture a point on 3 different war fronts." },
      fr = { "Éclaireur des fronts", "Capturer un point sur 3 fronts différents." } },
    { id = "fronts_6",      kind = "set",   field = "fronts",    goal = 6,    points = 15, icon = "Interface\\Icons\\INV_Misc_Map02",
      en = { "Front Veteran", "Capture a point on 6 different war fronts." },
      fr = { "Vétéran des fronts", "Capturer un point sur 6 fronts différents." } },
    { id = "fronts_8",      kind = "set",   field = "fronts",    goal = 8,    points = 25, icon = "Interface\\Icons\\Achievement_BG_winAB",
      en = { "Front Conqueror", "Capture a point on 8 different war fronts." },
      fr = { "Conquérant des fronts", "Capturer un point sur 8 fronts différents." } },

    -- 3.0.0: the campaign (CampaignLog.lua). Texts: CampaignLocales.lua.
    { id = "campaign_1",    kind = "count", field = "frontWins", goal = 1,    points = 10, icon = "Interface\\Icons\\INV_BannerPVP_01" },
    { id = "campaign_10",   kind = "count", field = "frontWins", goal = 10,   points = 15, icon = "Interface\\Icons\\INV_Banner_03" },
    { id = "campaign_50",   kind = "count", field = "frontWins", goal = 50,   points = 25, icon = "Interface\\Icons\\INV_Sword_48" },
    { id = "citysiege_1",   kind = "count", field = "sieges",    goal = 1,    points = 10, icon = "Interface\\Icons\\INV_Misc_Key_14" },
    { id = "citysiege_10",  kind = "count", field = "sieges",    goal = 10,   points = 25, icon = "Interface\\Icons\\INV_Misc_Bomb_04" },

    { id = "nemesis_1",     kind = "count", field = "nemesis",   goal = 1,    points = 10, icon = "Interface\\Icons\\Ability_Rogue_Eviscerate",
      en = { "Bounty Claimed", "Land 1 killing blow on an enemy Nemesis." },
      fr = { "Prime encaissée", "Porter 1 coup fatal sur un Némésis ennemi." } },
    { id = "nemesis_10",    kind = "count", field = "nemesis",   goal = 10,   points = 15, icon = "Interface\\Icons\\Ability_DualWield",
      en = { "Nemesis Hunter", "Land 10 killing blows on enemy Nemeses." },
      fr = { "Chasseur de Némésis", "Porter 10 coups fatals sur des Némésis ennemis." } },
    { id = "nemesis_50",    kind = "count", field = "nemesis",   goal = 50,   points = 25, icon = "Interface\\Icons\\Achievement_FeatsofStrength_Gladiator_08",
      en = { "Scourge of Legends", "Land 50 killing blows on enemy Nemeses." },
      fr = { "Fléau des légendes", "Porter 50 coups fatals sur des Némésis ennemis." } },

    { id = "captor_1",      kind = "count", field = "captors",   goal = 1,    points = 10, icon = "Interface\\Icons\\Ability_Hunter_EagleEye",
      en = { "Watchful Eye", "Spot 1 enemy capturer on your layer." },
      fr = { "Œil vigilant", "Repérer 1 capteur ennemi sur votre layer." } },
    { id = "captor_15",     kind = "count", field = "captors",   goal = 15,   points = 20, icon = "Interface\\Icons\\Ability_Hunter_SniperShot",
      en = { "Bane of Capturers", "Spot 15 enemy capturers on your layer." },
      fr = { "Fléau des capteurs", "Repérer 15 capteurs ennemis sur votre layer." } },

    { id = "arena_1",       kind = "count", field = "arena",     goal = 1,    points = 10, icon = "Interface\\Icons\\INV_Helmet_46",
      en = { "Pit Contender", "Capture the Gurubashi Arena for your guild." },
      fr = { "Combattant de la fosse", "Capturer l'Arène de Gurubashi pour votre guilde." } },
    { id = "arena_5",       kind = "count", field = "arena",     goal = 5,    points = 15, icon = "Interface\\Icons\\INV_Crown_01",
      en = { "Pit Champion", "Capture the Gurubashi Arena 5 times." },
      fr = { "Champion de la fosse", "Capturer l'Arène de Gurubashi 5 fois." } },
    { id = "arena_25",      kind = "count", field = "arena",     goal = 25,   points = 25, icon = "Interface\\Icons\\Achievement_Arena_2v2_7",
      en = { "King of the Pit", "Capture the Gurubashi Arena 25 times." },
      fr = { "Roi de la Fosse", "Capturer l'Arène de Gurubashi 25 fois." } },

    { id = "sites_5",       kind = "count", field = "sites",     goal = 5,    points = 15, icon = "Interface\\Icons\\INV_BannerPVP_02",
      en = { "Outpost Raider", "Capture 5 guild keeps or outposts." },
      fr = { "Pilleur d'avant-postes", "Capturer 5 forts ou avant-postes de guilde." } },
    { id = "keeps_5",       kind = "set",   field = "keeps",     goal = 5,    points = 25, icon = "Interface\\Icons\\Achievement_BG_winWSG",
      en = { "Siege Master", "Capture all 5 Guild Keeps at least once." },
      fr = { "Maître des sièges", "Capturer chacun des 5 Forts de guilde au moins une fois." } },

    { id = "general_claim", kind = "count", field = "genClaim",  goal = 1,    points = 15, icon = "Interface\\Icons\\Ability_Warrior_RallyingCry",
      en = { "Warlord's Banner", "Take command as your faction's General." },
      fr = { "Bannière de chef de guerre", "Prendre le commandement en tant que Général." } },
    { id = "general_slay",  kind = "count", field = "genSlay",   goal = 1,    points = 20, icon = "Interface\\Icons\\Ability_Warrior_Rampage",
      en = { "Generalslayer", "Land the killing blow on an enemy General." },
      fr = { "Tueur de Général", "Porter le coup fatal sur un Général ennemi." } },

    { id = "miner_100",     kind = "count", field = "platinum",  goal = 100,  points = 10, icon = "Interface\\Icons\\INV_Pick_02",
      en = { "Prospector", "Harvest 100 Platinum in contested mines." },
      fr = { "Prospecteur", "Récolter 100 Platine dans les mines contestées." } },
    { id = "miner_1000",    kind = "count", field = "platinum",  goal = 1000, points = 20, icon = "Interface\\Icons\\INV_Misc_Coin_01",
      en = { "Master Miner", "Harvest 1,000 Platinum in contested mines." },
      fr = { "Maître Mineur", "Récolter 1 000 Platine dans les mines contestées." } },
}
PF.DEFS = FEAT_DEFS

local COUNT_FIELDS = { "nemesis", "captors", "arena", "sites", "genClaim", "genSlay", "platinum" }
-- Counts added later: in the seal only once they are more than zero, so that a record sealed
-- before them stays valid.
local LATER_FIELDS = { "frontWins", "sieges" }
local SET_FIELDS = { "fronts", "keeps" }

-- The Forever full name ("First Last") only: before it is known (an empty name) nothing is
-- credited, never a first name alone that would seal a second record.
local function LocalName()
    local sync = Overlord.Sync
    local name = sync and sync.GetPlayerFullName and sync:GetPlayerFullName()
    if type(name) == "string" and name ~= "" then return name end
    return nil
end

local function PosInt(v)
    v = math.floor(tonumber(v) or 0)
    return v > 0 and v or 0
end

local function SetSize(tbl)
    if type(tbl) ~= "table" then return 0 end
    local n = 0
    for _, v in pairs(tbl) do if v == true then n = n + 1 end end
    return n
end

local function SortedSetKeys(tbl)
    if type(tbl) ~= "table" then return "" end
    local keys = {}
    for k, v in pairs(tbl) do
        if v == true and type(k) == "string" then keys[#keys + 1] = k end
    end
    table.sort(keys)
    return table.concat(keys, ",")
end

local function HashMix(h, text)
    for i = 1, #text do
        h = (h * 131 + text:byte(i)) % SEAL_MOD
    end
    return h
end

function PF:ComputeSeal(name, rec)
    local h = (SEAL_SEED + SEAL_VERSION * 9973) % SEAL_MOD
    h = HashMix(h, tostring(name or ""):lower())
    h = HashMix(h, "|")
    for i = 1, #COUNT_FIELDS do
        local f = COUNT_FIELDS[i]
        h = HashMix(h, f .. "=" .. tostring(PosInt(rec[f])) .. ";")
    end
    for i = 1, #LATER_FIELDS do
        local n = PosInt(rec[LATER_FIELDS[i]])
        if n > 0 then h = HashMix(h, LATER_FIELDS[i] .. "=" .. n .. ";") end
    end
    for i = 1, #SET_FIELDS do
        local f = SET_FIELDS[i]
        h = HashMix(h, f .. "=" .. SortedSetKeys(rec[f]) .. ";")
    end
    h = HashMix(h, "u=" .. SortedSetKeys(rec.unlocked))
    return h
end

function PF:IsValidRecord(name, rec)
    if type(rec) ~= "table" or rec.v ~= SEAL_VERSION then return false end
    return tonumber(rec.seal) == self:ComputeSeal(name, rec)
end

local function RecordWeight(rec)
    if type(rec) ~= "table" then return -1 end
    local w = SetSize(rec.unlocked) * 10000
    for i = 1, #COUNT_FIELDS do w = w + PosInt(rec[COUNT_FIELDS[i]]) end
    for i = 1, #LATER_FIELDS do w = w + PosInt(rec[LATER_FIELDS[i]]) end
    for i = 1, #SET_FIELDS do w = w + SetSize(rec[SET_FIELDS[i]]) * 100 end
    return w
end

local function CloneRecord(rec)
    local out = { v = SEAL_VERSION, seal = rec.seal, unlocked = {}, fronts = {}, keeps = {} }
    for i = 1, #COUNT_FIELDS do out[COUNT_FIELDS[i]] = PosInt(rec[COUNT_FIELDS[i]]) end
    for i = 1, #LATER_FIELDS do out[LATER_FIELDS[i]] = PosInt(rec[LATER_FIELDS[i]]) end
    for i = 1, #SET_FIELDS do
        local f = SET_FIELDS[i]
        if type(rec[f]) == "table" then
            for k, v in pairs(rec[f]) do if v == true and type(k) == "string" then out[f][k] = true end end
        end
    end
    if type(rec.unlocked) == "table" then
        for k, v in pairs(rec.unlocked) do if v == true and type(k) == "string" then out.unlocked[k] = true end end
    end
    return out
end

local function EmptyRecord(name)
    local rec = { v = SEAL_VERSION, unlocked = {}, fronts = {}, keeps = {} }
    for i = 1, #COUNT_FIELDS do rec[COUNT_FIELDS[i]] = 0 end
    rec.seal = PF:ComputeSeal(name, rec)
    return rec
end

local function MirrorSave(name, rec)
    rec.v = SEAL_VERSION
    rec.seal = PF:ComputeSeal(name, rec)
    if OverlordDB then
        OverlordDB.featsByCharacter = OverlordDB.featsByCharacter or {}
        OverlordDB.featsByCharacter[name] = rec
    end
    if OverlordCharDB then
        OverlordCharDB.feats = CloneRecord(rec)
    end
end

function PF:GetRecord(create)
    local name = LocalName()
    if not name then return nil, nil end
    local dbRec = OverlordDB and type(OverlordDB.featsByCharacter) == "table" and OverlordDB.featsByCharacter[name] or nil
    local charRec = OverlordCharDB and type(OverlordCharDB.feats) == "table" and OverlordCharDB.feats or nil
    local dbOk = dbRec ~= nil and self:IsValidRecord(name, dbRec)
    local charOk = charRec ~= nil and self:IsValidRecord(name, charRec)

    if dbOk and charOk then
        if RecordWeight(charRec) > RecordWeight(dbRec) then
            local restored = CloneRecord(charRec)
            MirrorSave(name, restored)
            return restored, name
        end
        return dbRec, name
    elseif dbOk then
        if OverlordCharDB and not charOk then OverlordCharDB.feats = CloneRecord(dbRec) end
        return dbRec, name
    elseif charOk then
        local restored = CloneRecord(charRec)
        MirrorSave(name, restored)
        return restored, name
    end

    if not create then return nil, name end
    local fresh = EmptyRecord(name)
    MirrorSave(name, fresh)
    return fresh, name
end

local function DefTitle(def)
    local L = Overlord.L
    local k = "FEAT_TITLE_" .. def.id:upper()
    if L and L[k] then return L[k] end
    return def.en and (IS_FR and def.fr[1] or def.en[1]) or def.id
end

local function DefSub(def)
    local L = Overlord.L
    local k = "FEAT_SUB_" .. def.id:upper()
    if L and L[k] then return L[k] end
    return def.en and (IS_FR and def.fr[2] or def.en[2]) or ""
end

local function ProgressOf(rec, def)
    if not rec then return 0 end
    if def.kind == "set" then return SetSize(rec[def.field]) end
    return PosInt(rec[def.field])
end

local function AnnounceFeat(def)
    local title = DefTitle(def)
    local prefix = IS_FR and "Haut fait débloqué : %s (+%d pts)" or "Feat unlocked: %s (+%d pts)"
    local L = Overlord.L
    if L and L.FEAT_UNLOCKED_CHAT then prefix = L.FEAT_UNLOCKED_CHAT end
    local line = string.format(prefix, title, def.points)
    if def.icon then line = "|T" .. def.icon .. ":16:16:0:0|t " .. line end
    if Overlord.PrintNotification then
        Overlord:PrintNotification("|cFFFFD100[Overlord]|r " .. line)
    end
    local toast = Overlord.RankToast
    if toast and toast.ShowCustom then
        pcall(toast.ShowCustom, toast, title, def.icon, def.points)
    end
    local hall = Overlord.HallOfFameUI
    if hall and hall.RequestFeatsRefresh then
        pcall(hall.RequestFeatsRefresh, hall)
    end
end

local function EvaluateAndSave(name, rec)
    local newlyUnlocked = nil
    for i = 1, #FEAT_DEFS do
        local def = FEAT_DEFS[i]
        if not rec.unlocked[def.id] and ProgressOf(rec, def) >= def.goal then
            rec.unlocked[def.id] = true
            newlyUnlocked = newlyUnlocked or {}
            newlyUnlocked[#newlyUnlocked + 1] = def
        end
    end
    MirrorSave(name, rec)
    if newlyUnlocked then
        for i = 1, #newlyUnlocked do
            pcall(AnnounceFeat, newlyUnlocked[i])
        end
    elseif Overlord.HallOfFameUI and Overlord.HallOfFameUI.RequestFeatsRefresh then
        pcall(Overlord.HallOfFameUI.RequestFeatsRefresh, Overlord.HallOfFameUI)
    end
end

local function CreditCount(field, amount)
    if Overlord.InstanceSuspended then return false end
    amount = PosInt(amount or 1)
    if amount <= 0 then return false end
    local rec, name = PF:GetRecord(true)
    if not rec or not name then return false end
    rec[field] = PosInt(rec[field]) + amount
    EvaluateAndSave(name, rec)
    return true
end

local function CreditSet(field, itemKey)
    if Overlord.InstanceSuspended then return false end
    if type(itemKey) ~= "string" or itemKey == "" then return false end
    local rec, name = PF:GetRecord(true)
    if not rec or not name then return false end
    rec[field] = rec[field] or {}
    if rec[field][itemKey] == true then return true end
    rec[field][itemKey] = true
    EvaluateAndSave(name, rec)
    return true
end

-- ============================================================
-- Gameplay Recording Hooks (called from local completion paths)
-- ============================================================

function PF:RecordFrontCapture(frontId)
    return CreditSet("fronts", frontId)
end

-- A front of the campaign won by our side where we have fought; a besieged city where we fight.
function PF:RecordFrontWin() return CreditCount("frontWins", 1) end
function PF:RecordSiege() return CreditCount("sieges", 1) end

function PF:RecordNemesisKill()
    return CreditCount("nemesis", 1)
end

function PF:RecordCaptorSpotted()
    return CreditCount("captors", 1)
end

function PF:RecordArenaCapture()
    return CreditCount("arena", 1)
end

function PF:RecordSiteCapture(siteKey, isFortress)
    if Overlord.InstanceSuspended then return false end
    local rec, name = self:GetRecord(true)
    if not rec or not name then return false end
    rec.sites = PosInt(rec.sites) + 1
    if isFortress and type(siteKey) == "string" and siteKey ~= "" then
        rec.keeps = rec.keeps or {}
        rec.keeps[siteKey] = true
    end
    EvaluateAndSave(name, rec)
    return true
end

function PF:RecordGeneralClaim()
    return CreditCount("genClaim", 1)
end

-- Our own killing blows on players (CombatTracker), the proof a fallen General was ours:
-- the down message names its killer, and anybody can write a name.
PF.OWN_BLOW_SEC = 90
PF._ownBlows = PF._ownBlows or {}

local function BlowKey(name)
    if type(name) ~= "string" or name == "" then return nil end
    return (name:match("^([^%-]+)") or name):lower()
end

function PF:NoteOwnBlowOn(victimName)
    local key = BlowKey(victimName)
    if not key then return end
    local now = GetTime and GetTime() or 0
    for k, at in pairs(self._ownBlows) do
        if now - at > self.OWN_BLOW_SEC then self._ownBlows[k] = nil end
    end
    self._ownBlows[key] = now
end

function PF:RecordGeneralSlay(victimName)
    local key = BlowKey(victimName)
    local at = key and self._ownBlows[key]
    local now = GetTime and GetTime() or 0
    if not at or now - at > self.OWN_BLOW_SEC then return false end
    self._ownBlows[key] = nil
    return CreditCount("genSlay", 1)
end

function PF:RecordMinePlatinum(amount)
    return CreditCount("platinum", amount)
end

-- ============================================================
-- Hall of Fame View Integration (appends to "lifetime" / "Vos exploits")
-- ============================================================

local cachedRows = {}

function PF:GetFeatRows()
    local rec = self:GetRecord(false)
    local earnedCount, earnedPoints = 0, 0
    for i = 1, #FEAT_DEFS do
        local def = FEAT_DEFS[i]
        local row = cachedRows[i]
        if not row then
            row = {
                kind = "lifetime",
                data = { id = "feat_" .. def.id },
                sortOrder = 100 + i,
                icon = def.icon,
                points = def.points,
                title = DefTitle(def),
                subtitle = DefSub(def),
            }
            row.searchHaystack = (row.title .. " " .. row.subtitle):lower()
            cachedRows[i] = row
        end
        local cur = ProgressOf(rec, def)
        local earned = (rec ~= nil and rec.unlocked and rec.unlocked[def.id] == true) or cur >= def.goal
        row.progressTotal = def.goal
        row.progressCurrent = math.min(cur, def.goal)
        row.earned = earned
        if earned then
            earnedCount = earnedCount + 1
            earnedPoints = earnedPoints + def.points
        end
    end
    return cachedRows, earnedCount, earnedPoints
end

function PF:AppendToView(baseView)
    local featRows, featEarned, featPoints = self:GetFeatRows()
    local combined = {}
    local baseRows = (baseView and baseView.rows) or {}
    for i = 1, #baseRows do combined[#combined + 1] = baseRows[i] end
    for i = 1, #featRows do combined[#combined + 1] = featRows[i] end
    local bs = (baseView and baseView.stats) or {}
    local totalCount = #combined
    local earnedCount = (tonumber(bs.earnedCount) or 0) + featEarned
    local totalPoints = (tonumber(bs.totalPoints) or 0) + featPoints
    return {
        rows = combined,
        stats = {
            totalCount = totalCount,
            earnedCount = earnedCount,
            totalPoints = totalPoints,
            donorCount = tonumber(bs.donorCount) or 0,
            lifetimeEarnedCount = earnedCount,
            lifetimeTotalCount = totalCount,
        },
    }
end

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["PersonalFeats.lua"] = function() return { PF = PF, FEAT_DEFS = FEAT_DEFS, cachedRows = cachedRows } end
