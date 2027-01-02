import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const settingsTabsSource = readFileSync(new URL("../Common/SettingsTabs.qml", import.meta.url), "utf8");

function loadFunctions(source, names) {
    const parents = {
        lock_screen: "security_accounts",
        theme_schedule: "personalization",
        wallpaper_folders: "personalization"
    };
    const context = vm.createContext({
        page: id => (id in parents ? { parentId: parents[id] } : null)
    });
    for (const name of names) {
        const match = source.match(new RegExp(`^    function ${name}\\([^)]*\\) \\{[\\s\\S]*?^    \\}`, "m"));
        assert.ok(match, `${name} not found in SettingsTabs.qml`);
        vm.runInContext(match[0], context);
    }
    return context;
}

test("activeCategoryFor keeps the origin category highlighted for cross-category navigation", () => {
    const tabs = loadFunctions(settingsTabsSource, ["parentOf", "activeCategoryFor"]);

    assert.equal(tabs.activeCategoryFor("lock_screen", ["personalization"]), "personalization");
    assert.equal(tabs.activeCategoryFor("lock_screen", ["personalization", "wallpaper_folders"]), "personalization");
    assert.equal(tabs.activeCategoryFor("lock_screen", ["wallpaper_folders"]), "personalization");
    assert.equal(tabs.activeCategoryFor("lock_screen", []), "security_accounts");
    assert.equal(tabs.activeCategoryFor("lock_screen", null), "security_accounts");
    assert.equal(tabs.activeCategoryFor("personalization", []), "personalization");
    assert.equal(tabs.activeCategoryFor("theme_schedule", ["personalization"]), "personalization");
    assert.equal(tabs.activeCategoryFor("", []), "");
});
