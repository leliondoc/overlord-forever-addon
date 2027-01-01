-- Late-join event snapshots across the beta path: shared sites queued, terminal events keep their
-- priority. (3.0.0: the victory journal is gone, the week's wins travel in the front line.)
assert(loadfile("tests/forever_beta_integration.test.lua"))()
assert(loadfile("SyncDomination.lua"))()

local sync, net = Overlord.Sync, Overlord.Relay
net.peers["bridge tester"] = {
    name = "Bridge Tester", at = GetTime(), via = "Bridge Tester", hops = 0,
}

-- 1.2.1: the legacy zone-time domination (DX) is gone: no receiver, no producer, no buckets.
-- 3.0.0: nor the journal of victories (VB).
assert(sync.OnReceiveDomination == nil and sync.BroadcastDomination == nil
    and sync.BuildDominationPayload == nil, "A legacy DX receiver or producer survived")
assert(sync.OnReceiveVictoryBonus == nil and sync.BuildVictoryBonusPayload == nil, "The victory journal survived")
assert(Overlord.GetDominationTotals == nil, "The frozen zone-time totals are still loaded")
assert(Overlord:GetDominationBarScore() == 50, "A fresh week is not 50/50")

-- Minimal territorial SR includes every live/terminal objective, including
-- neutral outposts that clear an offline observer's stale assault.
local opStates = { "in_progress", "held", "neutral", "neutral", "held", "neutral", "in_progress" }
Overlord.OutpostSites = {}
local outpostRows = {}
for i, status in ipairs(opStates) do
    local key = "outpost" .. i
    Overlord.OutpostSites[key] = {}
    -- A neutral that clears a stale assault is a dated abandon: an undated neutral
    -- can never override in_progress/held (Outpost:ApplyRemoteState).
    outpostRows[key] = { status = status, ownerGuild = status == "held" and "Empire" or "",
        updatedAt = status == "neutral" and 1790016000 or nil }
end
-- A site that never changed state carries no information and is not replayed.
Overlord.OutpostSites.untouched = {}
outpostRows.untouched = { status = "neutral", ownerGuild = "" }
Overlord.Outpost.GetState = function(_, key) return outpostRows[key] end
sync.BuildOutpostPayload = function(_, key) return key end
local queue = {}
sync:AppendOutpostToSrQueue(queue, true)
local seen = {}
for _, row in ipairs(queue) do
    assert(row.type == "OP", "Unexpected outpost replay type")
    seen[row.data] = true
end
for key in pairs(Overlord.OutpostSites) do
    if key ~= "untouched" then assert(seen[key], "Minimal SR omitted outpost " .. key) end
end
assert(not seen.untouched, "Minimal SR replayed a never-touched neutral site")
assert(#queue == 7, "Minimal SR duplicated or dropped an outpost")
Overlord.OutpostSites.untouched, outpostRows.untouched = nil, nil

-- Fortress sites participate in this same replay; the retired GK queue is gone.
for i = 1, 5 do
    local key = "keep" .. i
    Overlord.OutpostSites[key] = { isFortress = true }
    outpostRows[key] = { status = i % 2 == 0 and "in_progress" or "held", ownerGuild = "Empire" }
end
queue = {}
sync:AppendOutpostToSrQueue(queue, true)
seen = {}
for _, row in ipairs(queue) do
    assert(row.type == "OP", "Retired fortress replay type emitted")
    seen[row.data] = true
end
for key in pairs(Overlord.OutpostSites) do
    assert(seen[key], "Minimal SR omitted shared site " .. key)
end
assert(#queue == 12, "Minimal SR duplicated or dropped a shared site")
assert(sync.AppendGuildKeepToSrQueue == nil)
assert(net:IsUrgentPacket("TV", "x") and net:IsUrgentPacket("OC", "x"),
    "Terminal events lost priority under bridge pressure")
print("Forever event replay: no DX nor VB; terminal priority and twelve shared sites queued")
