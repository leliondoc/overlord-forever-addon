-- SyncDomination.lua - barre de domination hebdo.
-- alliancePct = clamp(50 + (victoiresA - victoiresH), 0, 100). Une victoire de front = +1 pour le
-- vainqueur ; les comptes viennent de la ligne de front (Campaign.lua), les memes chez tous.
Overlord = Overlord or {}

local DM_BAR_BASE = 50

-- Valeur de la barre : 50 +/- 1 par victoire de front ; pourcentages puis compteurs.
function Overlord:GetDominationBarScore()
    local victoriesA, victoriesH = 0, 0
    if self.GetDominationVictoryCounts then
        victoriesA, victoriesH = self:GetDominationVictoryCounts()
    end
    local alliancePct = DM_BAR_BASE + (victoriesA - victoriesH)
    if alliancePct < 0 then alliancePct = 0 elseif alliancePct > 100 then alliancePct = 100 end
    return alliancePct, 100 - alliancePct, victoriesA, victoriesH
end

-- (/ov perf mem: this file's own tables, out of reach of a walk from Overlord otherwise.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["SyncDomination.lua"] = function() return { DM_BAR_BASE = DM_BAR_BASE } end
