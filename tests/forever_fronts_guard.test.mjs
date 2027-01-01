import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const fronts = readFileSync(new URL("../Fronts.lua", import.meta.url), "utf8");
const toc = readFileSync(new URL("../Overlord.toc", import.meta.url), "utf8");
const outpost = readFileSync(new URL("../Outpost.lua", import.meta.url), "utf8");

test("Forever fronts: eleven Classic map campaigns", () => {
    assert.match(fronts, /Overlord\.Fronts\.Order = \{"arathi", "loch_modan", "durotar", "ashenvale", "elwynn", "redridge", "hillsbrad", "tanaris", "riverglades", "dun_morogh", "tirisfal", "darkshore", "stonetalon", "barrens"\}/);
    // Tanaris: 10 points on the Classic map 1446, Gnome against Goblin, both capitals on
    // the reachable desert floor (nothing on the southern mountains or Land's End Beach).
    assert.match(fronts, /id = "tanaris",\s+(?:--[^\n]*\n\s+)*layoutRev = 2,\s+preferredMapID = 1446,/);
    assert.match(fronts, /Zone\("tanaris_thistleshrub", \{ center = \{29\.8, 66\.8\}, radius = 4\.5,/);
    assert.match(fronts, /Zone\("tanaris_lost_rigger", \{ center = \{72\.7, 46\.5\}, radius = 4\.5,/);
    assert.match(fronts, /Alliance = "GNOME_MALE", Horde = "GOBLIN_MALE"/);
    assert.match(fronts, /tanaris = "Interface\\\\QuestionFrame\\\\Answer-WarBoard-Classic-Tanaris\.blp"/);
    const tanarisBlock = fronts.slice(fronts.indexOf('    tanaris = {'), fronts.indexOf('    riverglades = {'));
    assert.equal((tanarisBlock.match(/Zone\("tanaris_/g) || []).length, 10);
    assert.doesNotMatch(tanarisBlock, /center = \{5[0-9]\.[0-9], (8[5-9]|9[0-9])\./, "a point sits on the unreachable south");
    assert.match(fronts, /activeFrontId = "arathi"/);
    assert.match(fronts, /Zone\("stromgarde"/);
    assert.match(fronts, /center = \{25\.38, 58\.36\}/);
    assert.match(fronts, /id = "ashenvale"/);
    assert.match(
        fronts,
        /ashenvale = "Interface\\\\QuestionFrame\\\\Answer-WarBoard-Classic-Ashenvale\.blp"/,
    );
    assert.doesNotMatch(fronts, /Achievement_Zone_Ashenvale/);
    assert.match(fronts, /id = "elwynn"/);
    assert.match(fronts, /id = "redridge"/);
    assert.match(fronts, /Zone\("redridge_lakeshire", \{ center = \{25\.0, 43\.0\}/);
    assert.match(fronts, /Zone\("redridge_stonewatch_falls", \{ center = \{75\.0, 67\.0\}/);
    assert.match(fronts, /id = "hillsbrad"/);
    // 2.0.3: a full front (10 points), capitals at the usual capital radius.
    assert.match(fronts, /Zone\("hillsbrad_southshore", \{ center = \{50\.9, 46\.0\}, radius = 5,/);
    assert.match(fronts, /Zone\("hillsbrad_tarren_mill", \{ center = \{57\.0, 29\.0\}, radius = 5,/);
    for (const id of ["hillsbrad_western_strand", "hillsbrad_fields", "hillsbrad_internment_camp", "hillsbrad_bridge",
        "hillsbrad_nethander", "hillsbrad_dun_garok", "hillsbrad_thoradin_gate", "hillsbrad_durnholde"]) {
        assert.ok(fronts.includes(`Zone("${id}"`), `${id} is missing`);
    }
    const hillsbradBlock = fronts.slice(fronts.indexOf('hillsbrad = {'), fronts.indexOf('    riverglades = {'));
    assert.doesNotMatch(hillsbradBlock, /radius = 7\.5/);
    assert.doesNotMatch(fronts, /id = "gilneas"/);
    assert.doesNotMatch(fronts, /id = "southern_barrens"/);
});

test("TOC Forever 16001 and CurseForge 1701204", () => {
    assert.match(toc, /^## Interface: 16001$/m);
    assert.match(toc, /^## X-Curse-Project-ID: 1701204$/m);
    assert.match(toc, /HallOfFameData\.lua/);
    assert.match(toc, /HallOfFameUI\.lua/);
    assert.doesNotMatch(toc, /HallOfFameLifetime\.lua/);
    assert.doesNotMatch(toc, /^Bounty\.lua$|^Export\.lua$/m);
    for (const module of ["General", "GeneralSync", "GeneralMap", "GeneralNameplate"]) {
        assert.ok(toc.split(/\r?\n/).includes(`${module}.lua`), `${module} is not loaded`);
    }
    // Every login init stage must tolerate a module that is not loaded.
    const core = readFileSync(new URL("../Core.lua", import.meta.url), "utf8");
    const calls = core.match(/Overlord\[moduleName\]:Initialize\(\)/g) || [];
    const guards = core.match(/if Overlord\[moduleName\] then\s+AddLoginInitStage/g) || [];
    assert.ok(calls.length > 0 && guards.length === calls.length, "A login init stage calls a module that may not be loaded");
    // Gold contracts are disabled on Forever: none of their modules is loaded.
    for (const module of ["ManualBounty", "ManualBountySync", "ManualBountyMail", "ManualBountyMap", "ManualBountyUI"]) {
        assert.ok(!toc.split(/\r?\n/).includes(`${module}.lua`), `${module} is still loaded`);
    }
    const hof = readFileSync(new URL("../HallOfFameData.lua", import.meta.url), "utf8");
    const hofUi = readFileSync(new URL("../HallOfFameUI.lua", import.meta.url), "utf8");
    assert.match(hof, /id = "donors"/);
    assert.match(hof, /Overlord\.DonorHonorEntries/);
    // Weekly champions (top 5 killers, guilds and capturers) are display-only:
    // no Retail map honor sites and no Retail lifetime statistics on Forever. Beta weeks live in
    // their own category; launch categories stay hidden while empty.
    assert.match(hof, /Overlord\.WeeklyChampionEntries/);
    assert.match(hof, /Overlord\.BetaChampionEntries/);
    assert.match(hof, /id = "alliance", labelKey = "HOF_CAT_ALLIANCE", hideWhenEmpty = true/);
    assert.match(hof, /id = "horde", labelKey = "HOF_CAT_HORDE", hideWhenEmpty = true/);
    assert.doesNotMatch(hof, /PlayerHonorEntries|GuildHonorSites|LifetimeStats|HallOfFameLifetime/);
    // "Your feats" is back since the Overlord ranks (2026-10): its rows are the fifteen
    // ranks served by Ranks.lua, local to the player, never the Retail lifetime module.
    assert.match(hof, /id = "lifetime", labelKey = "HOF_CAT_LIFETIME"/);
    assert.match(hof, /local ranks = Overlord\.Ranks/);
    assert.match(hof, /pcall\(ranks\.GetFeatView, ranks\)/);
    assert.match(hofUi, /selectedCategory = Overlord\.HallOfFameData:GetDefaultCategory\(\)/);
});

test("Outposts cover all eight fronts and four open-world sites", () => {
    assert.match(outpost, /tanaris = \{[\s\S]*?frontId = "tanaris"[\s\S]*?center = \{ 53\.0, 45\.8 \}/);
    assert.match(outpost, /frontId = "arathi"/);
    assert.match(outpost, /center = \{ 18[.]5, 67[.]8 \}/);
    assert.match(outpost, /loch_modan = \{[\s\S]*?center = \{ 40\.3, 39\.4 \}/);
    assert.match(outpost, /center = \{ 47\.8, 49\.6 \}/);
    assert.match(outpost, /center = \{ 29\.0, 32\.0 \}/);
    assert.match(outpost, /frontId = "ashenvale"/);
    assert.match(outpost, /frontId = "elwynn"/);
    assert.match(outpost, /frontId = "redridge"/);
    assert.match(outpost, /hillsbrad = \{[\s\S]*?frontId = "hillsbrad"[\s\S]*?center = \{ 20\.8, 48\.6 \}/);
    assert.match(outpost, /aeythyr_lodge = \{[\s\S]*?center = \{ 52\.1, 18\.4 \}/);
    assert.match(outpost, /lesi_bear_cave = \{[\s\S]*?mapIDs = \{ \[62\] = true, \[1439\] = true \}[\s\S]*?center = \{ 43\.4, 45\.8 \}/);
    assert.match(outpost, /anadora = \{[\s\S]*?mapIDs = \{ \[69\] = true, \[1444\] = true \}[\s\S]*?center = \{ 58\.1, 44\.9 \}/);
    assert.doesNotMatch(outpost, /coiled_isle/);
    assert.doesNotMatch(outpost, /11\.2, 70\.5/);
});

test("Forever identity is Prenom Nom with no realm suffix", () => {
    const sync = readFileSync(new URL("../Sync.lua", import.meta.url), "utf8");
    const aux = readFileSync(new URL("../SyncAux.lua", import.meta.url), "utf8");
    const catchup = readFileSync(new URL("../SyncHistoryCatchup.lua", import.meta.url), "utf8");
    assert.match(sync, /function Overlord\.Sync:IsForeverCharacterName/);
    assert.match(sync, /function Overlord\.Sync:CanonicalForeverName/);
    assert.match(sync, /function Overlord\.Sync:HasCompleteContributorIdentity/);
    assert.match(sync, /cachedPlayerFullName = canon/);
    assert.match(sync, /return "Forever_" \.\. Overlord\.RealmPools:GetOverlordPoolTag\(\)/);
    assert.match(sync, /local canon = self:CanonicalForeverName\(name\)/);
    assert.doesNotMatch(sync, /local localRealm = Overlord:SafeGetRealmName\(\)/);
    // 1.4.2: no community club lookup by name any more.
    assert.doesNotMatch(sync, /info\.name:find\("overlord"/);
    assert.doesNotMatch(
        sync,
        /info\.name:find\("overlord"\) and info\.name:find\("forever"\)/,
    );
    assert.doesNotMatch(aux, /memberName \.\. "-" \.\. guidMeta\.realm/);
    assert.match(catchup, /HasCompleteContributorIdentity/);
});

test("Shared fight brackets match the dock's brackets", () => {
    const fa = readFileSync(new URL("../FrontActivity.lua", import.meta.url), "utf8");
    const popups = readFileSync(new URL("../Popups.lua", import.meta.url), "utf8");
    const shared = fa.match(/local FIGHT_BRACKETS = \{([^}]*)\}/);
    const dock = popups.match(/local FRONT_FIGHT_BRACKETS = \{([^}]*)\}/);
    assert.ok(shared && dock, "bracket lists not found");
    assert.equal(shared[1].replace(/\s/g, ""), dock[1].replace(/\s/g, ""));
});

test("Guild keeps use vanilla map IDs and land coords", () => {
    const keep = readFileSync(new URL("../GuildKeepSites.lua", import.meta.url), "utf8");
    assert.match(keep, /mapID = 1413/);
    assert.match(keep, /mapID = 1437/);
    assert.match(keep, /center = \{ 10\.6, 59\.6 \}/);
    // 1.6.0: the Barrens and Mulgore keeps left the quest hubs (Crossroads, Bloodhoof).
    assert.match(keep, /center = { 54[.]0, 46[.]0 }/);
    assert.match(keep, /center = \{ 51\.0, 38\.5 \}/);
    assert.doesNotMatch(keep, /center = \{ 51\.5, 30\.2 \}/);
    assert.doesNotMatch(keep, /center = \{ 47\.5, 60\.2 \}/);
    assert.doesNotMatch(keep, /center = \{ 21\.4, 68\.0 \}/);
    assert.doesNotMatch(keep, /center = \{ 49\.2, 58\.8 \}/);
});

test("Forever capture and kill senders use complete identities", () => {
    const aux = readFileSync(new URL("../SyncAux.lua", import.meta.url), "utf8");
    const core = readFileSync(new URL("../Core.lua", import.meta.url), "utf8");
    const sync = readFileSync(new URL("../Sync.lua", import.meta.url), "utf8");
    assert.match(aux, /function Overlord\.Sync:ForeverIdentitiesMatch/);
    assert.match(aux, /return self:ForeverIdentitiesMatch\(contributor, sender\)/);
    assert.match(aux, /return self:ForeverIdentitiesMatch\(sender, playerName\)/);
});

test("Forever panel greys disabled modules", () => {
    const ui = readFileSync(new URL("../UI.lua", import.meta.url), "utf8");
    const locales = readFileSync(new URL("../Locales.lua", import.meta.url), "utf8");
    assert.match(ui, /SetWC3ButtonUnavailable\(hofBtn/);
    const tools = readFileSync(new URL("../ToolsUI.lua", import.meta.url), "utf8");
    assert.match(tools, /Overlord\.Button:AttachToolRows\(f\.hornBtn, f\.generalBtn\)/);
    assert.match(ui, /not Overlord\.HallOfFameUI/);
    // Contracts and export do not exist on Forever. The Contracts slot (row 1, left)
    // held the Layer Jumper until 1.6.1 and now opens the PvP group finder; nothing
    // of the Layer Jumper is left. The old export placeholder became Contact (1.7.1).
    assert.doesNotMatch(ui, /mbBtn|exportBtn|ManualBountyUI|Overlord\.Export|L\.MB_BUTTON/);
    // 2.10.2: it moved to the Tools flap with the horns and the General; Tools has row 2, left.
    assert.match(ui, /toolsBtn:SetPoint\("TOPLEFT", actionsCard, "TOPLEFT", 4, ActionGridRowY\(2\)\)/);
    assert.doesNotMatch(ui, /groupsBtn|generalBtn|hornBtn/);
    assert.match(tools, /if Overlord\.GroupFinderUI then Overlord\.GroupFinderUI:Toggle\(\) end/);
    // 2.5.0: the layers are back as a list (LayerJumper.lua) opened from the layer number at
    // the top left of the panel and from a Layers button of the grid (row 4, left, where
    // Contact was); no LAYER_JUMPER text.
    assert.doesNotMatch(ui, /layerBtn|LAYER_JUMPER/);
    // 2.9.0: the Layers OL button is gone, the code at the top left still opens the window; the
    // website took its place and the all-time ranking took the website's.
    assert.doesNotMatch(ui, /layersBtn/);
    assert.match(ui, /panelOpen\(zoneListFrame\.lifetimeBtn, nextState\.lifetime\)/);
    assert.match(ui, /shardFrame:SetScript\("OnClick", function\(\)\s+local jumper = Overlord\.LayerJumper\s+if jumper and jumper\.Toggle then jumper:Toggle\(\) end/);
    assert.doesNotMatch(locales, /LAYER_JUMPER/);
    // The author's contact link: no longer a grid button, a button row of the options.
    assert.doesNotMatch(ui, /contactBtn/);
    assert.match(ui, /function Overlord\.UI:ShowContactPopup\(\)/);
    const settings = readFileSync(new URL("../SettingsPanel.lua", import.meta.url), "utf8");
    assert.match(settings, /kind = "button", label = "CONTACT_POPUP_TITLE"[\s\S]{0,400}Overlord\.UI:ShowContactPopup\(\)/);
    assert.match(readFileSync(new URL("../Core.lua", import.meta.url), "utf8"), /Overlord\.CONTACT_URL = "https:\/\/x\.com\/TromaFR"/);
    assert.match(locales, /L\.CONTACT_BUTTON = "Contact"/);
    // 2.9.2: the Guild button at row 1 (PvP Groups to row 4, in place of the website button) opens the guild
    // window; the website address is written under the grid and opens the same link window. The header War
    // Room button stays.
    assert.match(ui, /guildBtn:SetPoint\("TOPLEFT", actionsCard, "TOPLEFT", 4, ActionGridRowY\(1\)\)/);
    assert.match(ui, /Overlord\.GuildHallUI:Toggle\(\)/);
    assert.match(ui, /panelOpen\(zoneListFrame\.guildBtn, nextState\.guild\)/);
    assert.match(ui, /self\.warRoomBtn = warRoomBtn\s+self:LayoutWarRoomButton\(\)/);
    assert.match(ui, /websiteLink:SetPoint\("TOP", actionsCard, "BOTTOM", 0, -3\)/);
    assert.match(ui, /websiteLink:SetScript\("OnClick", function\(\)\s+Overlord\.UI:ShowWebsitePopup\(\)/);
    assert.doesNotMatch(ui, /websiteBtn/);
    assert.match(locales, /L\.GUILD_BUTTON = "Guilde"/);
    assert.match(ui, /linkPopupKind == "website" then return Overlord\.WEBSITE_URL/);
    assert.doesNotMatch(ui, /rankBtn/);
    assert.match(readFileSync(new URL("../Core.lua", import.meta.url), "utf8"), /Overlord\.WEBSITE_URL = "https:\/\/overlord-forever\.com\/"/);
    assert.match(locales, /L\.WEBSITE_BUTTON = "Site internet"/);
    assert.match(locales, /L\.FOREVER_FEATURE_UNAVAILABLE = "Unavailable on Overlord Forever\."/);
    assert.match(locales, /L\.FOREVER_FEATURE_UNAVAILABLE = "Indisponible sur Overlord Forever\."/);
});

test("One-shot popups are marked seen when shown", () => {
    const popups = readFileSync(new URL("../Popups.lua", import.meta.url), "utf8");
    const core = readFileSync(new URL("../Core.lua", import.meta.url), "utf8");
    assert.match(popups, /forever_launch_1_0_0/);
    assert.match(popups, /welcome_first_install/);
    assert.match(popups, /function Overlord\.Popups:CommitPendingPopupMark/);
    assert.match(popups, /self:CommitPendingPopupMark\(\)/);
    assert.match(popups, /popupsSeen\[id\] = true/);
    assert.match(popups, /seen\[id\]\) then return true/);
    assert.match(popups, /v == true or v == 1/);
    assert.doesNotMatch(popups, /if not ACTIVE_ONE_SHOT_POPUP_IDS\[id\] then/);
    assert.match(core, /persist\(Overlord\.Popups, "CommitPendingPopupMark"\)/);
    assert.match(core, /persist\(Overlord\.Popups, "PersistSeenFlags"\)/);
});

test("Domination bar v2 counts events: no zone-time ticker, no DX producer", () => {
    const core = readFileSync(new URL("../Core.lua", import.meta.url), "utf8");
    const aux = readFileSync(new URL("../SyncAux.lua", import.meta.url), "utf8");
    const sync = readFileSync(new URL("../Sync.lua", import.meta.url), "utf8");
    const res = readFileSync(new URL("../Ressources.lua", import.meta.url), "utf8");
    const dom = readFileSync(new URL("../SyncDomination.lua", import.meta.url), "utf8");
    assert.match(dom, /function Overlord:GetDominationBarScore/);
    assert.match(core, /GetDominationBarScore/);
    // The 120 s ticker, the initial grant and the passive accumulators are gone.
    for (const dead of [/StartDominationTicker/, /DominationTick/, /TryDominationInitialGrant/,
        /AccumulatePassiveDominationForInactiveFronts/, /NotifyDominationOwnersChanged/,
        /ApplyWoodDominationBonusSeconds/]) {
        assert.doesNotMatch(core, dead);
    }
    assert.doesNotMatch(aux, /ShouldAccumulateDomination|AccumulatePassiveDomination/);
    // No producer of DX remains: SR queue, passive sync, wood spend, snapshot pushes.
    assert.doesNotMatch(sync, /type = "DX"|BuildDominationPayload|:BroadcastDomination\(/);
    assert.doesNotMatch(aux, /:BroadcastDomination\(/);
    assert.doesNotMatch(res, /BroadcastDomination\(/);
    assert.doesNotMatch(dom, /SendToChannel\("DX"|BroadcastToRelay\("DX"/);
    const zones = readFileSync(new URL("../Zones.lua", import.meta.url), "utf8");
    const popups = readFileSync(new URL("../Popups.lua", import.meta.url), "utf8");
    assert.match(popups, /v == true or v == 1/);
});

test("Forever region catalogs contain no realm classification", () => {
    const pools = readFileSync(new URL("../RealmPools.lua", import.meta.url), "utf8");
    assert.match(pools, /function RealmPools:NormalizeRegionPool/);
    assert.doesNotMatch(pools, /RealmPools\.(FR|DE|RP)\s*=/);
    assert.doesNotMatch(pools, /GetNormalizedRealmName|GetAutoCompleteRealms/);
});
