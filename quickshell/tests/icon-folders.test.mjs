import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import vm from "node:vm";
import { loadScript } from "./qml-script.mjs";

const IconFolders = loadScript(new URL("../Common/IconFolders.js", import.meta.url));
const SPEC = loadScript(new URL("../Common/settings/SettingsSpec.js", import.meta.url)).SPEC;
const state = { base: "Papirus-Dark", applied: "Papirus-Dark-dms-1a2b3c4d", recipe: "papirus", inputs: "x" };

test("a state naming anything but a hashed overlay of its base is not applied", () => {
    for (const applied of ["Adwaita", "breeze-dms-00ff00ff", "Papirus-Dark-dms-a", "Papirus-Dark-dms-1A2B3C4D", "Papirus-Dark-dms-1a2b3c4", "Papirus-Dark-dms-1a2b3c4d5", "Papirus-Dark-dms-9f8e7d6c'; rm -rf ~; '", "", null])
        assert.equal(IconFolders.appliedName("Papirus-Dark", true, { base: "Papirus-Dark", applied }), "Papirus-Dark");
    assert.equal(IconFolders.appliedName("Papirus-Dark", true, { base: "breeze", applied: "Papirus-Dark-dms-9f8e7d6c" }), "Papirus-Dark");
});

test("the shell form of baseName strips exactly what the script form does", () => {
    const names = ["Papirus-Dark-dms-9f8e7d6c", "Papirus-Dark-dms-a", "Papirus-Dark-dms-1A2B3C4D", "Papirus-Dark-dms-1a2b3c4", "Papirus-Dark-dms-1a2b3c4d5", "Papirus-Dark", "a-dms-00000000-dms-ffffffff", "x-dms-0123456g"];
    const out = execFileSync("sh", ["-c", `for cur in "$@"; do printf '%s\\n' "${IconFolders.shBase("cur")}"; done`, "sh", ...names], { encoding: "utf8" });
    assert.deepEqual(out.trim().split("\n"), names.map(name => IconFolders.baseName(name)));
});

test("recolored icons resolve to files inside the applied overlay directory", () => {
    const dir = "/home/u/.local/share/icons/Papirus-Dark-dms-1a2b3c4d";
    const full = { ...state, dir, icons: { folder: "48x48/places/folder.svg", constructor: "64x64/places/constructor.svg", up: "../../Papirus/folder.svg", abs: "/etc/passwd", empty: "" } };
    const found = IconFolders.manifest("Papirus-Dark", true, full);
    assert.equal(IconFolders.iconUrl(found, "folder"), "file://" + dir + "/48x48/places/folder.svg");
    assert.equal(IconFolders.iconUrl(found, "constructor"), "file://" + dir + "/64x64/places/constructor.svg");
    for (const name of ["firefox", "toString", "up", "abs", "empty", ""])
        assert.equal(IconFolders.iconUrl(found, name), "", name);
    assert.equal(IconFolders.iconUrl(null, "folder"), "");

    assert.equal(IconFolders.manifest("Papirus-Dark", false, full), null);
    assert.equal(IconFolders.manifest("breeze", true, full), null);
    assert.equal(IconFolders.manifest("Papirus-Dark", true, state), null);
    for (const other of ["/home/u/.local/share/icons/Papirus-Dark-dms-9f8e7d6c", "/home/u/.local/share/icons/Papirus-Dark", dir + "/", "icons/Papirus-Dark-dms-1a2b3c4d", ""])
        assert.equal(IconFolders.manifest("Papirus-Dark", true, { ...full, dir: other }), null, other);
    assert.equal(IconFolders.manifest("Papirus-Dark", true, { ...full, icons: "folder" }), null);
});

test("the backup never saves the picked pack or one of its overlays", () => {
    const dir = mkdtempSync(join(tmpdir(), "dms-icon-backup-"));
    const file = join(dir, "gtk-3.0", "icon-theme.dms-backup");
    const script = IconFolders.backupScript(`'${file}'`, `printf '%s' "$CUR"`, "'Papirus-Dark'");
    const run = cur => {
        rmSync(join(dir, "gtk-3.0"), { recursive: true, force: true });
        execFileSync("sh", ["-c", script], { env: { ...process.env, CUR: cur } });
        return existsSync(file) ? readFileSync(file, "utf8") : null;
    };
    try {
        for (const cur of ["", "Papirus-Dark", "Papirus-Dark-dms-1a2b3c4d", "Papirus-Dark-dms-9f8e7d6c"])
            assert.equal(run(cur), null, cur);
        assert.equal(run("Adwaita"), "Adwaita\n");
        assert.equal(run("breeze-dms-00ff00ff"), "breeze\n");
        execFileSync("sh", ["-c", script], { env: { ...process.env, CUR: "Tela" } });
        assert.equal(readFileSync(file, "utf8"), "breeze\n");
    } finally {
        rmSync(dir, { recursive: true, force: true });
    }
});

test("a finished request runs again once, and only when its overlay is not the one on disk", () => {
    const want = "apply:Papirus-Dark";
    assert.equal(IconFolders.needsRun(want, "", "", false, false), true);
    assert.equal(IconFolders.needsRun(want, "apply:breeze", want, true, true), true);
    assert.equal(IconFolders.needsRun(want, want, "", true, true), false);
    assert.equal(IconFolders.needsRun(want, want, "", false, false), false);
    assert.equal(IconFolders.needsRun(want, want, "", true, false), true);
    assert.equal(IconFolders.needsRun(want, want, want, true, false), false);
    assert.equal(IconFolders.needsRun("clear", "clear", "", false, false), false);
});

function functionSource(name, file = "SettingsData.qml") {
    const source = readFileSync(new URL(`../Common/${file}`, import.meta.url), "utf8");
    const found = source.match(new RegExp(`^    function ${name}\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}`, "m"));
    if (!found)
        throw new Error(`${name} not found in ${file}`);
    return found[0];
}

const cleared = JSON.stringify({ base: "", applied: "", recipe: "", inputs: "" });
const overlay = base => ({ base, applied: base + "-dms-1a2b3c4d" });

function settings(values, session) {
    const calls = { applied: [], runs: [], reloads: 0, restored: 0, saves: 0 };
    const context = vm.createContext(Object.assign({
        IconFolders,
        calls,
        iconThemeDark: "Papirus-Dark",
        iconThemeLight: "Papirus-Light",
        iconThemePerMode: false,
        iconFolderRecolor: true,
        iconStyle: "",
        iconFolderState: null,
        _requestedIconTheme: "",
        _iconFoldersRunning: "",
        _iconFoldersDone: "",
        _iconFoldersRetried: "",
        _iconFoldersGenerated: false,
        _stateDir: "/cache/dms",
        SessionData: Object.assign({ isLightMode: false, lastAppliedIconTheme: "", iconFoldersPresent: false, saveSettings: () => calls.saves++ }, session),
        Proc: { dmsBin: "dms" },
        iconFoldersProcess: {
            command: [],
            _running: false,
            get running() {
                return this._running;
            },
            set running(value) {
                this._running = value;
                if (value)
                    calls.runs.push(this.command.slice(2).join(" "));
            }
        },
        iconFoldersClearDelay: {
            running: false,
            start() {
                this.running = true;
            },
            stop() {
                this.running = false;
            }
        },
        iconFolderStateView: { reload: () => calls.reloads++ },
        // Real writers read the name at call time, so the mock must too.
        updateGtkIconTheme: () => calls.applied.push(context.resolveAppliedIconTheme()),
        updateQtIconTheme() {},
        updateCosmicIconTheme() {},
        restoreIconTheme: () => calls.restored++
    }, values));
    for (const name of ["resolveIconTheme", "resolveAppliedIconTheme", "_generatesIconTheme", "applyStoredIconTheme", "_applyIconTheme", "_reapplyIconThemeIfChanged", "_wantedIconFolders", "_setIconFoldersPresent", "_syncIconFolders", "_startIconFolders", "_startIconFoldersClear", "_iconFoldersFinished", "_iconFoldersStartFailed", "_initIconFolders", "themeRunFinished", "_setIconFolderState"])
        vm.runInContext(functionSource(name), context);
    context.finish = output => {
        context.iconFoldersProcess._running = false;
        context._iconFoldersFinished(output);
    };
    context.clearDelayFires = () => {
        assert.equal(context.iconFoldersClearDelay.running, true, "no clear is waiting");
        context.iconFoldersClearDelay.running = false;
        context._startIconFoldersClear();
    };
    return { context, calls };
}

test("nothing is spawned or scheduled while the feature has never been on", () => {
    for (const iconThemeDark of ["Papirus-Dark", "System Default"]) {
        const { context, calls } = settings({ iconFolderRecolor: false, iconThemeDark });
        context._initIconFolders();
        context.applyStoredIconTheme();
        context.themeRunFinished(false);
        assert.deepEqual(calls.runs, []);
        assert.equal(context.iconFoldersClearDelay.running, false);
        assert.equal(calls.reloads + calls.saves, 0);
    }
});

test("a pack switch generates under the picked name first and applies the overlay once", () => {
    const { context, calls } = settings({ iconFolderState: overlay("breeze"), iconThemePerMode: true }, { isLightMode: true, lastAppliedIconTheme: "breeze-dms-1a2b3c4d" });
    context.applyStoredIconTheme();
    assert.deepEqual(calls.applied, []);
    assert.deepEqual(calls.runs, ["icon-folders --state-dir /cache/dms --icon-theme Papirus-Light --mode light"]);
    assert.equal(context.SessionData.iconFoldersPresent, true);

    context.finish(JSON.stringify(overlay("Papirus-Light")));
    assert.equal(calls.reloads, 1);
    context._setIconFolderState(overlay("Papirus-Light"));
    context._setIconFolderState(overlay("Papirus-Light"));
    assert.deepEqual(calls.applied, ["Papirus-Light-dms-1a2b3c4d"]);
    assert.equal(calls.runs.length, 1);
});

test("turning the feature off applies the picked name, then clears once whatever was last applied", () => {
    const { context, calls } = settings({ iconFolderRecolor: false }, { lastAppliedIconTheme: "Papirus-Dark", iconFoldersPresent: true });
    context.applyStoredIconTheme();
    assert.deepEqual(calls.applied, ["Papirus-Dark"]);
    assert.deepEqual(calls.runs, []);
    context.clearDelayFires();
    assert.deepEqual(calls.runs, ["icon-folders --state-dir /cache/dms --clear"]);

    context.finish(cleared);
    assert.equal(context.SessionData.iconFoldersPresent, false);
    context.applyStoredIconTheme();
    assert.equal(context.iconFoldersClearDelay.running, false);
    assert.equal(calls.runs.length, 1);
});

test("a clear that failed stays owed without being repeated in this session", () => {
    const { context, calls } = settings({ iconFolderRecolor: false, iconThemeDark: "System Default" }, { iconFoldersPresent: true });
    context.applyStoredIconTheme();
    assert.equal(calls.restored, 1);
    context.clearDelayFires();
    context.finish("");
    context.applyStoredIconTheme();
    assert.equal(context.SessionData.iconFoldersPresent, true);
    assert.equal(context.iconFoldersClearDelay.running, false);
    assert.equal(calls.runs.length, 1);
});

test("a pick made while another pack generates is generated next and is the one applied", () => {
    const { context, calls } = settings({ iconThemeDark: "breeze" });
    context.applyStoredIconTheme();
    context.iconThemeDark = "Papirus-Dark";
    context.applyStoredIconTheme();
    assert.equal(calls.runs.length, 1);

    context.finish(JSON.stringify(overlay("breeze")));
    context._setIconFolderState(overlay("breeze"));
    assert.equal(calls.runs[1], "icon-folders --state-dir /cache/dms --icon-theme Papirus-Dark --mode dark");
    assert.deepEqual(calls.applied, []);
    context.finish(JSON.stringify(state));
    context._setIconFolderState(state);
    assert.deepEqual(calls.applied, ["Papirus-Dark-dms-1a2b3c4d"]);
    assert.equal(calls.runs.length, 2);
});

test("a state overwritten by an older run is corrected once, then the picked name is kept", () => {
    const { context, calls } = settings({});
    context.applyStoredIconTheme();
    context.finish(JSON.stringify(state));
    context._setIconFolderState(overlay("breeze"));
    assert.equal(calls.runs.length, 2);
    assert.deepEqual(calls.applied, []);

    context.finish(JSON.stringify(state));
    context._setIconFolderState(overlay("breeze"));
    context._setIconFolderState(overlay("breeze"));
    assert.equal(calls.runs.length, 2);
    assert.deepEqual(calls.applied, ["Papirus-Dark"]);
});

test("a theme run that outlived the feature is cleared again", () => {
    const { context, calls } = settings({ iconFolderRecolor: false }, { iconFoldersPresent: true });
    context.applyStoredIconTheme();
    context.clearDelayFires();
    context.finish(cleared);
    context.themeRunFinished(true);
    assert.equal(context.SessionData.iconFoldersPresent, true);
    context.clearDelayFires();
    assert.deepEqual(calls.runs, ["icon-folders --state-dir /cache/dms --clear", "icon-folders --state-dir /cache/dms --clear"]);
});

const defaultIconStyle = IconFolders.style(SPEC.iconAppStyle.def, SPEC.iconShape.def, SPEC.iconFinish.def, {
    color: SPEC.iconTileColor.def,
    source: SPEC.iconColorSource.def,
    style: SPEC.iconTileStyle.def,
    files: SPEC.iconFileStyle.def,
    strength: SPEC.iconFinishStrength.def
});

// SettingsData.iconStyleRunArgs as its binding in SettingsData.qml evaluates it.
function iconStyleRunArgs(iconTheme, iconStyle = defaultIconStyle) {
    const source = readFileSync(new URL("../Common/SettingsData.qml", import.meta.url), "utf8");
    const found = source.match(/^    readonly property var iconStyleRunArgs: (.+)$/m);
    if (!found)
        throw new Error("iconStyleRunArgs not found in SettingsData.qml");
    return Array.from(vm.runInContext(found[1], vm.createContext({ IconFolders, iconTheme, iconStyle })));
}

function themeRun(iconThemeGenerated, appliedKey, runArgs = iconStyleRunArgs("Papirus-Dark"), settings = {}) {
    const iconStyleRunArgs = runArgs;
    const context = vm.createContext({
        matugenAvailable: true,
        workerRunning: false,
        stateDir: "/cache/dms",
        shellDir: "/shell",
        configDir: "/config",
        colorsFileLoadFailed: false,
        _matugenRunKey: appliedKey,
        CacheData: { matugenAppliedKey: appliedKey },
        Proc: { dmsBin: "dms" },
        Qt: { md5: text => createHash("md5").update(text).digest("hex") },
        log: { info() {}, warn() {}, debug() {} },
        themeGenerationStarting() {},
        systemThemeGenerator: { command: null, running: false },
        // Unset keys read as absent or default, as on a fresh profile.
        SettingsData: new Proxy({ iconThemeGenerated, iconStyleRunArgs, runDmsMatugenTemplates: true, terminalOpacity: 100, terminalPalette: "default", matugenContrast: 0, matugenSpec: "2021", ...settings }, {
            get: (target, key) => key in target ? target[key] : String(key).startsWith("matugenTemplate") || key === "runUserMatugenTemplates"
        })
    });
    vm.runInContext(functionSource("setDesiredTheme", "Theme.qml"), context);
    context.setDesiredTheme("image", "/w/a.png", false, "Papirus-Dark", "scheme-tonal-spot", null);
    return { command: context.systemThemeGenerator.command, key: context._matugenRunKey };
}

test("a theme run asks for folder colors only with the toggle on, and the toggle changes the run key", () => {
    const off = themeRun(false, "");
    // Pre-toggle arguments: any extra flag would re-run every profile once after upgrade.
    assert.deepEqual(Array.from(off.command), ["dms", "matugen", "queue", "--state-dir", "/cache/dms", "--shell-dir", "/shell", "--config-dir", "/config", "--kind", "image", "--value", "/w/a.png", "--mode", "dark", "--icon-theme", "Papirus-Dark", "--matugen-type", "scheme-tonal-spot"]);
    assert.equal(themeRun(false, off.key).command, null);

    const on = themeRun(true, off.key);
    assert.deepEqual(Array.from(on.command), [...off.command, "--icon-folders"]);
    assert.notEqual(on.key, off.key);

    const styled = ["--icon-app-style", "themed", "--icon-shape", "squircle"];
    assert.deepEqual(Array.from(themeRun(true, off.key, styled).command), [...off.command, "--icon-folders", ...styled]);
    assert.equal(themeRun(false, off.key, styled).command, null, "a style alone asks for nothing");
});

test("turning DMS templates off skips every template that has its own switch", () => {
    const skipped = settings => {
        const { command } = themeRun(false, "", undefined, settings);
        return command[command.indexOf("--skip-templates") + 1].split(",").sort();
    };
    const everySwitchOff = Object.fromEntries(Object.keys(SPEC).filter(key => key.startsWith("matugenTemplate")).map(key => [key, false]));
    assert.deepEqual(skipped({ runDmsMatugenTemplates: false }), skipped(everySwitchOff));
});

test("a theme run sends the Dux Icons style only when Dux Icons is the pick", () => {
    const styled = IconFolders.style("themed", "clover", "both", { color: "ring", files: "color" });
    assert.deepEqual(iconStyleRunArgs("dux-icons", styled), ["--icon-app-style", "themed", "--icon-gradient", "--icon-shape", "clover", "--icon-file-style", "color"]);
    // Only the self-built pack takes style flags: older dms builds fail on unknown flags.
    for (const picked of ["Papirus-Dark", "System Default", ""]) {
        assert.deepEqual(iconStyleRunArgs(picked), [], picked);
        assert.deepEqual(iconStyleRunArgs(picked, styled), [], picked);
    }
    const papirus = themeRun(true, "", iconStyleRunArgs("Papirus-Dark", styled));
    assert.equal(papirus.command.filter(arg => arg.startsWith("--icon-")).join(" "), "--icon-theme --icon-folders");
    assert.equal(papirus.key, themeRun(true, "").key, "a Dux Icons setting does not change a Papirus run");
});

test("the None shape draws apps without a tile and drops the tile options", () => {
    assert.deepEqual(Array.from(IconFolders.shapes(null)), Array.from(IconFolders.shapes({ options: [] })));
    assert.ok(!IconFolders.shapes(null).includes("none"), "an older core does not offer None");
    assert.equal(IconFolders.shapes({ options: ["shape-none"] })[0], "none");

    const tile = { color: "edge", source: "common", style: "content", files: "color", strength: 80 };
    assert.equal(IconFolders.style("tinted", "none", "both", tile), "app-style=tinted,shape=none,file-style=color");
    assert.equal(IconFolders.style("color", "none", "flat", tile), "shape=none,file-style=color");
    assert.ok(IconFolders.style("tinted", "squircle", "both", tile).includes("tile-color=edge"));
    assert.equal(IconFolders.tiledApps("color", "none"), false);
    assert.equal(IconFolders.tiledApps("color", "squircle"), true);
    assert.equal(IconFolders.tileStyled("tinted", "edge", "none"), false);

    // Standard folders and file types keep their tiles, and so their finish.
    const standard = Object.assign({}, tile, { files: "standard" });
    assert.equal(IconFolders.style("color", "none", "shaded", standard), "gradient,shape=none,no-highlight,finish-strength=80");
    assert.equal(IconFolders.style("glass", "none", "flat", standard), "app-style=glass,shape=none,no-highlight");
    assert.equal(IconFolders.tilesDrawn("none", "standard"), true);
    assert.equal(IconFolders.tilesDrawn("none", "color"), false);

    const generated = { base: "dux-icons", applied: "dux-icons-dms-1a2b3c4d", dir: "/x/dux-icons-dms-1a2b3c4d", icons: {} };
    assert.equal(IconFolders.tileShape("dux-icons", true, generated, "none"), "");
    assert.equal(IconFolders.tileShape("dux-icons", true, generated, "clover"), "clover");
    assert.match(decodeURIComponent(IconFolders.shapeUrl("none", "#fff")), /stroke-dasharray/);
});
