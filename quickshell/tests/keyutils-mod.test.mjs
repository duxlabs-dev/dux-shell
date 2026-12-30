import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const keys = loadScript(new URL("../Common/KeyUtils.js", import.meta.url));
const norm = key => keys.normalizeKeyCombo(key, "Super", "Mod");

test("symbolic Mod uses Super labels by default and supports Mac glyphs", () => {
    assert.deepEqual([...keys.formatKeyTokens("Mod+T", "Alt", "Mod")], ["Alt", "T"]);
    assert.deepEqual([...keys.formatKeyTokens("Mod+T", "Alt", "Mod", "mac")], ["⌥", "T"]);
    assert.deepEqual([...keys.formatKeyTokens("Mod+T", "Super", "Mod")], ["Super", "T"]);
});

test("conflict normalization treats sway Mod4 as Super", () => {
    assert.equal(keys.normalizeKeyCombo("Mod4+Return", "Super", ""), keys.normalizeKeyCombo("Super+Return", "Super", ""));
});

test("captured modifiers stay literal when the provider has no symbol", () => {
    assert.deepEqual([...keys.withSymbolicMod(["Super", "Shift"], "Super", "")], ["Super", "Shift"]);
});

test("IME commit sink follows Qt's first requested input-context module", () => {
    assert.equal(keys.compositorTextInputSelected(null, null), true, "unset env loads the wayland text-input context");
    assert.equal(keys.compositorTextInputSelected(null, "fcitx"), false, "an in-process module never enables text-input-v3");
    assert.equal(keys.compositorTextInputSelected("fcitx;wayland", "wayland"), false, "QT_IM_MODULES wins and its first entry decides");
    assert.equal(keys.compositorTextInputSelected(";;", "wayland"), true, "empty QT_IM_MODULES entries fall back to QT_IM_MODULE");
});

test("conflict normalization ignores modifier order like niri does", () => {
    const same = [
        ["Shift+Alt+T", "Alt+Shift+T"],
        ["Mod+Shift+Ctrl+Q", "Ctrl+Super+Shift+Q"],
        ["Shift+Alt", "Alt+Shift"],
        ["ISO_Level3_Shift+T", "Mod5+T"]
    ];
    for (const [a, b] of same)
        assert.equal(norm(a), norm(b), `${a} vs ${b}`);
    assert.equal(norm("Alt+Shift_L"), "alt+shift+shift_l", "a modifier keysym trigger keeps its own name");
    assert.notEqual(norm("Mod"), norm("Mod+T"));
});

test("a bare modifier conflicts with its sided keysyms like niri's conflicts_with", () => {
    const cases = [
        ["Alt", "Alt_L", true],
        ["Alt_R", "Alt", true],
        ["Alt_L", "Alt_R", false],
        ["Ctrl+Alt", "Ctrl+Alt_L", true],
        ["Alt", "Ctrl+Alt_L", false],
        ["Alt+T", "Alt_L+T", false]
    ];
    for (const [a, b, want] of cases)
        assert.equal(keys.keyCombosConflict(a, b, "Super", "Mod"), want, `${a} vs ${b}`);

    const binds = [{ action: "spawn user", keys: [{ key: "Alt_L" }, { key: "Alt_R" }] }, { action: "spawn other", keys: [{ key: "Alt_R" }] }];
    assert.equal(keys.getConflictingBinds("Alt", "spawn dms", binds, "Super", "Mod").length, 2);
    assert.equal(keys.getConflictingBinds("Alt_L", "spawn dms", binds, "Super", "Mod").length, 1);
});

test("a lone modifier capture becomes a bare-modifier trigger", () => {
    const meta = 16777250, superL = 16777299, shift = 16777248, altMask = 0x08000000;
    assert.equal(keys.bareModifierToken(keys.heldModifiers(superL, 0, []), "Super", "Mod"), "Mod");
    assert.equal(keys.bareModifierToken(keys.heldModifiers(meta, 0x10000000, []), "Alt", "Mod"), "Super");
    const alt = keys.heldModifiers(16777251, 0, []);
    assert.equal(keys.bareModifierToken(keys.heldModifiers(shift, altMask, alt), "Super", "Mod"), "Alt+Shift");
});

test("release and pass-through follow niri's trigger rules", () => {
    const cases = [
        ["Mod+T", true, false],
        ["Mod", true, false],
        ["Mod+MouseLeft", false, false],
        ["Mod+WheelScrollDown", false, true],
        ["Mod+TouchpadScrollUp", false, true],
        ["TabletStylusButton1", false, false]
    ];
    for (const [key, keyboard, scroll] of cases) {
        assert.equal(keys.isKeyboardTrigger(key), keyboard, key);
        assert.equal(keys.isScrollTrigger(key), scroll, key);
    }
});

test("keyboard backlight brightness keys resolve for shortcut capture and search", () => {
    assert.equal(keys.chordToken(16777397, 0, [], 0, "Super", "Mod"), "XF86KbdBrightnessUp");
    assert.equal(keys.chordToken(16777398, 0, [], 0, "Super", "Mod"), "XF86KbdBrightnessDown");
    assert.equal(
        keys.shortcutFromSearchKey({ key: 16777397, modifiers: 0, text: "", nativeScanCode: 0 }, "Super", "Mod"),
        "XF86KbdBrightnessUp"
    );
    assert.equal(
        keys.shortcutFromSearchKey({ key: 16777398, modifiers: 0, text: "", nativeScanCode: 0 }, "Super", "Mod"),
        "XF86KbdBrightnessDown"
    );
});

const xkbStub = {
    fromName(name) {
        const names = {
            "page_up": 0xff55,
            "prior": 0xff55,
            "page_down": 0xff56,
            "next": 0xff56,
            "q": 0x71,
            "a": 0x61,
            "control_l": 0xffe3,
            "control_r": 0xffe4,
            "shift_l": 0xffe1,
            "shift_r": 0xffe2,
            "alt_l": 0xffe9,
            "alt_r": 0xffea,
            "super_l": 0xffeb,
            "super_r": 0xffec,
            "break": 0xff6b,
            "clear": 0xff0b,
            "select": 0xff60
        };
        const lower = String(name || "").toLowerCase();
        if (lower.startsWith("xf86"))
            return 0;
        return names[lower] ?? 0;
    },
    name(value) {
        const names = { 0xff55: "Prior", 0xff56: "Next", 0x71: "q", 0x61: "a", 0x2c: "comma", 0xc4: "Adiaeresis" };
        return names[value] ?? "";
    },
    fromUnicode(cp) {
        if (cp === 44) return 0x2c;
        if (cp === 196) return 0xc4;
        if (cp >= 0x20 && cp <= 0x7e) return cp;
        return 0;
    },
    lower(value) { return value >= 0x41 && value <= 0x5a ? value + 0x20 : value; },
    upper(value) { return value >= 0x61 && value <= 0x7a ? value - 0x20 : value; }
};

test("Xkb resolver gives niri-style alias and XF86 parity", () => {
    const withXkb = key => keys.normalizeKeyCombo(key, "Super", "Mod", xkbStub);
    assert.equal(withXkb("Mod+Page_Up"), withXkb("Mod+Prior"));
    assert.equal(withXkb("Mod+Page_Down"), withXkb("Mod+Next"));
    assert.equal(withXkb("Mod+XF86Break"), withXkb("Mod+xf86break"));
    assert.notEqual(withXkb("Mod+XF86Break"), withXkb("Mod+break"));
    assert.equal(withXkb("Mod+XF86AudioMute"), withXkb("Mod+AudioMute"));
    assert.equal(keys.keyCombosConflict("Mod+Page_Up", "Mod+Prior", "Super", "Mod", xkbStub), true);
    assert.equal(keys.getConflictingBinds("Mod+Page_Up", "spawn x", [{ action: "spawn y", keys: [{ key: "Mod+Prior" }] }], "Super", "Mod", xkbStub).length, 1);
});

test("Xkb resolver resolves capture names through Unicode", () => {
    assert.equal(keys.xkbKeyFromQtKey(44, false, false, 0, xkbStub), "comma");
    assert.equal(keys.xkbKeyFromQtKey(196, false, false, 0, xkbStub), "Adiaeresis");
});
