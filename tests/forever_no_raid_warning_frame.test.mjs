import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import test from "node:test";

// 2.9.1. Report of 2026-12-14: in a raid, every raid warning gave
// "Blizzard_RaidWarning/RaidWarning.lua:233: attempt to perform arithmetic on a secret number
// value (execution tainted by 'Overlord')". RaidNotice_AddMessage does not exist on this client,
// but another addon can define it; Overlord's alerts then went through it into Blizzard's raid
// warning frame, whose counter and pool stayed tainted for the session. Overlord never names
// Blizzard's center-screen raid warning frames: alerts use UIErrorsFrame:AddMessage (a C method).
const root = new URL("../", import.meta.url);
const sources = readdirSync(root)
    .filter((name) => name.endsWith(".lua"))
    .map((name) => ({ name, text: readFileSync(new URL(name, root), "utf8") }));

function withoutComments(text) {
    return text.split(/\r?\n/).map((line) => line.replace(/--.*$/, ""));
}

test("Overlord never touches Blizzard's raid warning frames", () => {
    assert.ok(sources.length > 40, "the addon's Lua files were not found");
    const banned = /\b(RaidNotice_AddMessage|RaidWarningFrame|RaidBossEmoteFrame|RaidWarningUtil|DeadlyDebuffFrame|PrivateRaidBossEmoteFrameAnchor)\b/;
    const found = [];
    for (const { name, text } of sources) {
        withoutComments(text).forEach((code, index) => {
            if (banned.test(code)) found.push(`${name}:${index + 1}: ${code.trim()}`);
        });
    }
    assert.deepEqual(found, [], "Blizzard's raid warning frame is named again:\n" + found.join("\n"));
});

// 2.9.1 taint audit: guards that are hard to drive from a Lua test are pinned here.
test("the taint-audit guards stay in place", () => {
    const code = (name) => {
        const source = sources.find((entry) => entry.name === name);
        assert.ok(source, `${name} is missing`);
        return withoutComments(source.text).join("\n");
    };
    // The contact / Discord / website window is cut in instances like everything else.
    assert.match(code("UI.lua"), /function Overlord\.UI:ShowDiscordPopup\(\)\s*if Overlord\.InstanceSuspended then/);
    // /ov relay compares no secret addon-message argument.
    assert.match(code("Commands.lua"), /if canaccessvalue and \(not canaccessvalue\(prefix\) or not canaccessvalue\(message\)/);
    // A secret group GUID is never a table key in the combat caches.
    assert.match(code("CombatTracker.lua"), /local g = UnitGUID\(unit\)\s*if \(not canaccessvalue or canaccessvalue\(g\)\) and g then/);
});
