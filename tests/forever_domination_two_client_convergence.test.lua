-- Two clients hear the same steps of the front line in different orders, with duplicates. The bar
-- (50 +/- 1 per front won) is computed from the line (Campaign.lua), so both show the same one.
-- (3.0.0: the journal of victories and its replay are gone; so is the wood, removed in 1.2.0.)
local T = assert(loadfile("tests/campaign_prelude.lua"))()
assert(loadfile("SyncDomination.lua"))()
local C, sync = T.C, T.sync
local START, HOUR = T.START, T.HOUR

T.blank()
assert(Overlord:GetDominationBarScore() == 50, "a fresh week is not 50/50")
T.at(START + 6 * HOUR)
local first = T.step("EK", nil, "Horde", START + HOUR)
local second = T.step("EK", first, "Horde", START + 2 * HOUR)
local third = T.step("EK", second, "Alliance", START + 3 * HOUR)
local west = T.step("K", nil, "Horde", START + 4 * HOUR)
local heard = { { "EK", C:Encode(first, true) }, { "EK", C:Encode(second, true) },
    { "EK", C:Encode(third, true) }, { "K", C:Encode(west, true) } }
local function client(order)
    OverlordDB.campaignLine = nil
    T.clock = T.clock + 100
    for _, i in ipairs(order) do C:Hear(heard[i][1], heard[i][2]) end
    local bar, _, alliance, horde = Overlord:GetDominationBarScore()
    return bar, alliance, horde
end
for _, order in ipairs({ { 1, 2, 3, 4 }, { 4, 3, 2, 1 }, { 3, 3, 4, 1, 2, 1, 3 }, { 2, 4, 1, 4, 3 } }) do
    local bar, alliance, horde = client(order)
    assert(alliance == 1 and horde == 3 and bar == 48,
        "order " .. table.concat(order, ",") .. ": " .. alliance .. "/" .. horde .. " = " .. bar)
end

-- The journal, its bonus and the zone-time domination are gone: no receiver, no producer.
for _, name in ipairs({ "OnReceiveVictoryBonus", "BuildVictoryBonusPayload", "AppendVictoryBonusToSrQueue",
    "OnReceiveDomination", "BroadcastDomination", "BroadcastDominationBoost", "AppendWoodBoostToSrQueue" }) do
    assert(sync[name] == nil, name .. " is still loaded")
end
assert(Overlord.ApplyDominationVictoryBonusEvent == nil and Overlord.GetDominationVictoryBonusTotals == nil)

-- Previous weeks never count: after the reset the bar is 50, and last week's texts are refused.
T.start = START + T.WEEK
T.at(T.start + 60)
assert(Overlord:GetDominationBarScore() == 50, "last week's wins are still counted")
for _, h in ipairs(heard) do C:Hear(h[1], h[2]) end
assert(Overlord:GetDominationBarScore() == 50, "a step of last week was taken")
print("Domination bar: same line, same bar in any order; previous week not counted")
