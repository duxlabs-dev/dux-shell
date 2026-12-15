import assert from "node:assert/strict";
import { chmodSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { execFileSync, spawnSync } from "node:child_process";
import { loadScript } from "./qml-script.mjs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import vm from "node:vm";
import test from "node:test";

const resolve = vm.createContext({});
vm.runInContext(readFileSync(new URL("../Common/ConfigIncludeResolve.js", import.meta.url), "utf8").replace(/^\.pragma.*$/m, ""), resolve);

test("environment repair never creates a missing main config, the other kinds still do", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-includes-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    for (const [compositor, kind, created] of [["niri", "environment", false], ["hyprland", "environment", false], ["mango", "environment", false], ["niri", "outputs", true]]) {
        const configDir = join(directory, compositor + kind);
        const paths = resolve.includePaths(kind, compositor, configDir);
        const result = spawnSync("sh", ["-c", resolve.repairScriptFor(kind, compositor, configDir, paths.configFile + ".backup")]);
        assert.equal(existsSync(paths.configFile), created, compositor + " " + kind);
        assert.equal(resolve.isMissingConfigExit(result.status), !created, compositor + " " + kind);
        assert.equal(existsSync(paths.fragmentFiles[0]), created, compositor + " " + kind + " fragment");
    }
});

test("repair preserves config and fragments, backs up, and adds live includes only once", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-includes-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    for (const [compositor, kind, prefix] of [["niri", "outputs", "//"], ["hyprland", "binds", "--"], ["mango", "binds", "#"]]) {
        const configDir = join(directory, compositor + " space's");
        const paths = resolve.includePaths(kind, compositor, configDir);
        mkdirSync(dirname(paths.configFile), { recursive: true });
        const original = prefix + " user config\n" + paths.includes.map(entry => prefix + " was " + entry.includeLine + "\n").join("");
        writeFileSync(paths.configFile, original);
        const fragment = paths.fragmentFiles[0];
        mkdirSync(dirname(fragment), { recursive: true });
        writeFileSync(fragment, "existing fragment\n");
        assert.notEqual(spawnSync("sh", ["-c", resolve.optedOutScriptFor(kind, compositor, configDir)]).status, 0, compositor + " a mention is not an opt out");
        const backup = paths.configFile + ".backup";
        execFileSync("sh", ["-c", resolve.repairScriptFor(kind, compositor, configDir, backup)]);
        assert.equal(readFileSync(backup, "utf8"), original);
        assert.equal(readFileSync(fragment, "utf8"), "existing fragment\n");
        for (const file of paths.fragmentFiles)
            assert.ok(existsSync(file));
        const repaired = readFileSync(paths.configFile, "utf8");
        assert.ok(repaired.startsWith(original));
        const live = repaired.split("\n").filter(line => !line.trimStart().startsWith(prefix));
        for (const { includeLine } of paths.includes)
            assert.equal(live.filter(line => line === includeLine).length, 1);
        if (compositor === "hyprland")
            assert.ok(live.indexOf(paths.includes[0].includeLine) < live.indexOf(paths.includes[1].includeLine));
        execFileSync("sh", ["-c", resolve.repairScriptFor(kind, compositor, configDir, "")]);
        assert.equal(readFileSync(paths.configFile, "utf8"), repaired);
    }
});

test("stop managing comments the include out in place, keeps the fragment, and setup restores it", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-disable-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const dms = directory + "/dms";
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":false}\\n\'\n', { mode: 0o755 });
    for (const [compositor, kind, configName, before, live, after] of [
        ["niri", "animations", undefined, '// include "dms/animations.kdl"\ninclude optional=true "dms/layout.kdl"\n', ['include optional=true "dms/animations.kdl"'], '\nanimations {\n    slowdown 2.0\n}\n'],
        ["hyprland", "binds", undefined, 'require("dms.outputs")\n', ['require("dms.binds")', '    require "dms.binds-user"'], 'hl.bind("SUPER + Q", hl.dsp.exit())\n'],
        ["mango", "cursor", undefined, "source=./dms/layout.conf\n", ["source = ./dms/cursor.conf"], "cursor_size=24\n"],
        ["mango", "cursor", "config.toml", 'source = [\n    "./dms/layout.conf",\n', ['    "./dms/cursor.conf",'], ']\n[global]\nsource = "./dms/cursorx.conf"\n']
    ]) {
        const configDir = join(directory, compositor + (configName ?? ""));
        const paths = resolve.includePaths(kind, compositor, configDir, configName);
        const real = join(directory, "dotfiles-" + compositor + (configName ?? ""));
        const original = before + live.join("\n") + "\n" + after;
        writeFileSync(real, original);
        mkdirSync(dirname(paths.fragmentFiles[0]), { recursive: true });
        symlinkSync(real, paths.configFile);
        writeFileSync(paths.fragmentFiles[0], "fragment\n");

        const backup = paths.configFile + ".backup";
        const disable = resolve.disableScriptFor(kind, compositor, configDir, backup, configName);
        execFileSync("sh", ["-c", disable]);
        const token = compositor === "niri" ? "//" : compositor === "hyprland" ? "--" : "#";
        const disabled = before + live.map(line => token + " " + line).join("\n") + "\n" + after;
        assert.equal(readFileSync(paths.configFile, "utf8"), disabled, compositor + " disable");
        assert.equal(readFileSync(backup, "utf8"), original);
        assert.ok(lstatSync(paths.configFile).isSymbolicLink(), "a dotfiles symlink stays a link");
        assert.equal(readFileSync(paths.fragmentFiles[0], "utf8"), "fragment\n");
        spawnSync("sh", ["-c", disable]);
        assert.equal(readFileSync(paths.configFile, "utf8"), disabled, compositor + " disable twice");

        assert.equal(spawnSync("sh", ["-c", resolve.optedOutScriptFor(kind, compositor, configDir, configName)]).status, 0, compositor + " opted out");
        execFileSync("sh", ["-c", resolve.repairScriptFor(kind, compositor, configDir, "", configName, dms)]);
        assert.equal(readFileSync(paths.configFile, "utf8"), original, compositor + " setup restores in place");
    }
});

test("stop managing splits a one-line mango toml source array to comment out one element", t => {
    const configDir = mkdtempSync(join(tmpdir(), "dms-disable-array-"));
    t.after(() => rmSync(configDir, { recursive: true, force: true }));
    const dms = configDir + "/dms";
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":false}\\n\'\n', { mode: 0o755 });
    const paths = resolve.includePaths("cursor", "mango", configDir, "config.toml");
    mkdirSync(dirname(paths.configFile), { recursive: true });
    const tail = '[bind.default]\n"SUPER+Return" = "spawn,foot"\n';
    writeFileSync(paths.configFile, '[global]\n  source = [ "./dms/layout.conf", "./dms/cursor.conf" ,"./dms/input.conf" ]\n' + tail);
    const split = element => '[global]\n  source = [\n      "./dms/layout.conf",\n' + element + '\n      "./dms/input.conf",\n  ]\n' + tail;

    execFileSync("sh", ["-c", resolve.disableScriptFor("cursor", "mango", configDir, "", "config.toml")]);
    assert.equal(readFileSync(paths.configFile, "utf8"), split('#       "./dms/cursor.conf",'));
    execFileSync("sh", ["-c", resolve.repairScriptFor("cursor", "mango", configDir, "", "config.toml", dms)]);
    assert.equal(readFileSync(paths.configFile, "utf8"), split('      "./dms/cursor.conf",'));
});

test("stop managing touches only a line that is just the include, in the table mango reads it from", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-disable-edge-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const dms = directory + "/dms";
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":false}\\n\'\n', { mode: 0o755 });
    for (const [name, compositor, configName, original, disabled] of [
        ["a lua statement after the include", "hyprland", undefined, 'require("dms.cursor"); hl.config({})\n', null],
        ["a kdl node after the include", "niri", undefined, 'include "dms/cursor.kdl"; cursor { }\n', null],
        ["a comma inside a quoted toml path", "mango", "config.toml", '[global]\nsource = ["./other,a.conf", "./dms/cursor.conf"]\n', null],
        ["a lua comment after the include", "hyprland", undefined, 'require("dms.cursor") -- mine\n', '-- require("dms.cursor") -- mine\n'],
        ["a conf comment after the include", "mango", undefined, "source=./dms/cursor.conf # mine\n", "# source=./dms/cursor.conf # mine\n"],
        ["a single-quoted toml source with a comment", "mango", "config.toml", "[global]\nsource = './dms/cursor.conf' # mine\n", "[global]\n# source = './dms/cursor.conf' # mine\n"],
        ["an [env] variable named source", "mango", "config.toml", '[env]\nsource = "./dms/cursor.conf"\n[global]\nsource = "./dms/cursor.conf"\n', '[env]\nsource = "./dms/cursor.conf"\n[global]\n# source = "./dms/cursor.conf"\n'],
        ["no final newline", "mango", undefined, "a=1\nsource=./dms/cursor.conf", "a=1\n# source=./dms/cursor.conf"]
    ]) {
        const configDir = join(directory, name.replace(/\W+/g, "-"));
        const paths = resolve.includePaths("cursor", compositor, configDir, configName);
        mkdirSync(dirname(paths.fragmentFiles[0]), { recursive: true });
        writeFileSync(paths.configFile, original);
        spawnSync("sh", ["-c", resolve.disableScriptFor("cursor", compositor, configDir, "", configName)]);
        assert.equal(readFileSync(paths.configFile, "utf8"), disabled ?? original, name);
        if (!disabled)
            continue;
        execFileSync("sh", ["-c", resolve.repairScriptFor("cursor", compositor, configDir, "", configName, dms)]);
        assert.equal(readFileSync(paths.configFile, "utf8"), original, name + " restored");
    }
});

test("umbriel repair adds an optional files include, backs up, and stop managing comments only its entry", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-umbriel-includes-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const dms = join(directory, "dms");
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":%s}\\n\' "$INCLUDED"\n', { mode: 0o755 });
    const env = included => ({ ...process.env, INCLUDED: included ? "true" : "false" });

    for (const [name, original, repaired, disabled, restored] of [
        [
            "no include table",
            "[general]\nxwayland = true\n",
            "[general]\nxwayland = true\n\n# DMS Include Configs\n[include.optional]\nfiles = [\"dms/layout.toml\"]\n",
            "[general]\nxwayland = true\n\n# DMS Include Configs\n[include.optional]\nfiles = [\n#     \"dms/layout.toml\",\n]\n",
            "[general]\nxwayland = true\n\n# DMS Include Configs\n[include.optional]\nfiles = [\n    \"dms/layout.toml\",\n]\n"
        ],
        [
            "existing optional table",
            "[include.optional]\nfiles = [\"other.toml\"]\n",
            "[include.optional]\nfiles = [\"other.toml\", \"dms/layout.toml\"]\n",
            "[include.optional]\nfiles = [\n    \"other.toml\",\n#     \"dms/layout.toml\",\n]\n",
            "[include.optional]\nfiles = [\n    \"other.toml\",\n    \"dms/layout.toml\",\n]\n"
        ],
        [
            "empty multiline array",
            "[include.optional]\nfiles = [\n]\n",
            "[include.optional]\nfiles = [\n    \"dms/layout.toml\",\n]\n",
            "[include.optional]\nfiles = [\n#     \"dms/layout.toml\",\n]\n",
            "[include.optional]\nfiles = [\n    \"dms/layout.toml\",\n]\n"
        ]
    ]) {
        const configDir = join(directory, name.replace(/\W+/g, "-"));
        const paths = resolve.includePaths("layout", "umbriel", configDir);
        mkdirSync(dirname(paths.configFile), { recursive: true });
        writeFileSync(paths.configFile, original);
        mkdirSync(dirname(paths.fragmentFiles[0]), { recursive: true });
        writeFileSync(paths.fragmentFiles[0], "# existing fragment\n");
        const backup = paths.configFile + ".backup";
        execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, backup, undefined, dms)], { env: env(false) });
        assert.equal(readFileSync(backup, "utf8"), original, name + " backup");
        assert.equal(readFileSync(paths.configFile, "utf8"), repaired, name + " repair");
        assert.equal(readFileSync(paths.fragmentFiles[0], "utf8"), "# existing fragment\n", name + " keeps fragment");
        assert.ok(existsSync(paths.fragmentFiles[0]), name + " creates fragment");

        execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, "", undefined, dms)], { env: env(true) });
        assert.equal(readFileSync(paths.configFile, "utf8"), repaired, name + " repair once");

        execFileSync("sh", ["-c", resolve.disableScriptFor("layout", "umbriel", configDir, "", undefined)]);
        assert.equal(readFileSync(paths.configFile, "utf8"), disabled, name + " disable");
        assert.equal(spawnSync("sh", ["-c", resolve.optedOutScriptFor("layout", "umbriel", configDir)]).status, 0, name + " opted out");
        execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, "", undefined, dms)], { env: env(false) });
        assert.equal(readFileSync(paths.configFile, "utf8"), restored, name + " restore");
    }
});

test("umbriel disable splits a one-line optional files array and leaves other entries active", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-umbriel-split-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const dms = join(directory, "dms");
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":false}\\n\'\n', { mode: 0o755 });
    const configDir = join(directory, "umbriel");
    const paths = resolve.includePaths("cursor", "umbriel", configDir);
    mkdirSync(dirname(paths.configFile), { recursive: true });
    writeFileSync(paths.configFile, "[include.optional]\nfiles = [\"other.toml\", \"dms/cursor.toml\"]\n");
    execFileSync("sh", ["-c", resolve.disableScriptFor("cursor", "umbriel", configDir, "", undefined)]);
    assert.equal(readFileSync(paths.configFile, "utf8"), "[include.optional]\nfiles = [\n    \"other.toml\",\n#     \"dms/cursor.toml\",\n]\n");
    execFileSync("sh", ["-c", resolve.repairScriptFor("cursor", "umbriel", configDir, "", undefined, dms)]);
    assert.equal(readFileSync(paths.configFile, "utf8"), "[include.optional]\nfiles = [\n    \"other.toml\",\n    \"dms/cursor.toml\",\n]\n");
});

test("colors setup leaves the starter configs from dms setup alone and extends a hand-written config", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-colors-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const embedded = name => readFileSync(new URL("../../core/internal/config/embedded/" + name, import.meta.url), "utf8");
    for (const [compositor, starter] of [["niri", "niri.kdl"], ["hyprland", "hyprland.lua"], ["mango", "mango.conf"]]) {
        const configDir = join(directory, compositor);
        const paths = resolve.includePaths("colors", compositor, configDir);
        mkdirSync(dirname(paths.configFile), { recursive: true });
        const repair = () => {
            execFileSync("sh", ["-c", resolve.repairScriptFor("colors", compositor, configDir, "")]);
            return readFileSync(paths.configFile, "utf8");
        };
        writeFileSync(paths.configFile, embedded(starter));
        assert.equal(repair(), embedded(starter), compositor + " starter config");
        writeFileSync(paths.configFile, "\n");
        assert.ok(repair().split("\n").includes(paths.includes[0].includeLine), compositor + " hand-written config");
    }
});

test("animations include resolves for every compositor that writes a fragment", () => {
    for (const [compositor, configName, fragment, includeLine] of [
        ["hyprland", undefined, "/c/hypr/dms/animations.lua", 'require("dms.animations")'],
        ["mango", undefined, "/c/mango/dms/animations.conf", "source=./dms/animations.conf"],
        ["mango", "config.toml", "/c/mango/dms/animations.conf", '[global]\nsource = "./dms/animations.conf"']
    ]) {
        const paths = resolve.includePaths("animations", compositor, "/c", configName);
        assert.ok(paths, compositor);
        assert.equal(paths.fragmentFiles.join(), fragment);
        assert.equal(paths.includes.map(entry => entry.includeLine).join(), includeLine);
    }
});

test("mango toml repair sources the fragment from config.toml under its own [global]", t => {
    const configDir = mkdtempSync(join(tmpdir(), "dms-includes-toml-"));
    t.after(() => rmSync(configDir, { recursive: true, force: true }));
    const dms = configDir + "/dms";
    writeFileSync(dms, '#!/bin/sh\n[ "$*" = "config resolve-include mangowc cursor.conf" ] || exit 2\nprintf \'{"exists":true,"included":%s}\\n\' "$INCLUDED"\n', { mode: 0o755 });
    const configFile = configDir + "/mango/config.toml";
    mkdirSync(dirname(configFile), { recursive: true });
    const varSource = '[var]\ndir = "./dms"\n[global]\nsource = "$dir/cursor.conf"\n';
    for (const [name, included, original, want] of [
        ["a source written with a var", "true", varSource, varSource],
        ["no trailing newline", "false", '[global]\nsource = ["./dms/layout.conf"]\n[bind.default]\n"SUPER+Return" = "spawn,foot"', '[global]\nsource = ["./dms/layout.conf"]\n[bind.default]\n"SUPER+Return" = "spawn,foot"\n[global]\nsource = "./dms/cursor.conf"\n'],
        ["a mention core does not count", "false", '[env]\nsource = "./dms/cursor.conf"\n', '[env]\nsource = "./dms/cursor.conf"\n[global]\nsource = "./dms/cursor.conf"\n'],
        ["no dms source yet", "false", '[bind.default]\n"SUPER+Return" = "spawn,foot"\n', '[bind.default]\n"SUPER+Return" = "spawn,foot"\n\n# DMS Include Configs\n[global]\nsource = "./dms/cursor.conf"\n']
    ]) {
        writeFileSync(configFile, original);
        execFileSync("sh", ["-c", resolve.repairScriptFor("cursor", "mango", configDir, "", "config.toml", dms)], { env: { ...process.env, INCLUDED: included } });
        assert.equal(readFileSync(configFile, "utf8"), want, name);
    }
    assert.ok(!existsSync(configDir + "/mango/config.conf"), "a config.conf would shadow config.toml");
});

test("mango input fragment maps choices onto libinput numbers and spells numlock in snake_case", () => {
    const SPEC = loadScript(new URL("../Common/settings/SettingsSpec.js", import.meta.url)).SPEC;
    const source = readFileSync(new URL("../Services/MangoService.qml", import.meta.url), "utf8");
    const found = source.match(/^    function mangoInputLines\([^)]*\) \{\n[\s\S]*?^    \}/m);
    assert.ok(found, "mangoInputLines not found in MangoService.qml");
    const scope = vm.createContext({});
    vm.runInContext(found[0], scope);
    const defaults = Object.fromEntries(Object.keys(SPEC).filter(key => /^(mouse|touchpad|touchscreen|keyboard)[A-Z]|^focusFollowsMouse$/.test(key)).map(key => [key, SPEC[key].def]));
    const lines = overrides => [...scope.mangoInputLines(Object.assign({}, defaults, overrides))];
    const value = (list, key) => list.find(line => line.startsWith(key + "="))?.slice(key.length + 1);

    const stock = lines({});
    assert.equal(value(stock, "trackpad_natural_scrolling"), "1");
    assert.equal(value(stock, "mouse_accel_profile"), undefined, "default profile leaves the key to Mango");
    assert.ok(!stock.some(line => /^(xkb_rules_|repeat_|numlock)/.test(line)), "unconfigured keyboard writes nothing");

    const chosen = lines({ mouseScrollMethod: "no-scroll", touchpadAccelProfile: "adaptive", touchpadScrollMethod: "on-button-down", touchpadClickMethod: "clickfinger", touchpadDisableOnExternalMouse: true, keyboardLayouts: "us,de", keyboardRepeatDelay: 300 });
    assert.equal(value(chosen, "mouse_scroll_method"), "0");
    assert.equal(value(chosen, "trackpad_accel_profile"), "2");
    assert.equal(value(chosen, "trackpad_scroll_method"), "4");
    assert.equal(value(chosen, "trackpad_click_method"), "2");
    assert.equal(value(chosen, "trackpad_send_events_mode"), "2");
    assert.equal(value(chosen, "xkb_rules_layout"), "us,de");
    assert.equal(value(chosen, "xkb_rules_variant"), undefined, "empty fields stay out");
    assert.equal(value(chosen, "repeat_delay"), "300");
    assert.equal(value(chosen, "numlock_on"), "0");
    assert.equal(value(lines({ keyboardNumlock: true }), "numlock_on"), "1");

    assert.equal(value(stock, "sloppy_focus"), undefined, "untouched focus mode stays Mango's");
    for (const mode of [0, 1])
        assert.equal(value(lines({ focusFollowsMouse: mode }), "sloppy_focus"), String(mode));

    assert.equal(value(stock, "device_rule"), undefined, "unmapped touchscreen writes no rule");
    assert.equal(value(lines({ touchscreenMapToOutput: "eDP-1" }), "device_rule"), "type:touch,monitor:eDP-1");
});

test("umbriel repair creates a missing config file and surfaces failures safely", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-umbriel-missing-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const dms = join(directory, "dms");
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":%s}\\n\' "$INCLUDED"\n', { mode: 0o755 });
    const env = included => ({ ...process.env, INCLUDED: included ? "true" : "false" });

    const configDir = join(directory, "umbriel");
    const paths = resolve.includePaths("layout", "umbriel", configDir);
    const backup = paths.configFile + ".backup";
    execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, backup, undefined, dms)], { env: env(false) });
    const expected = "# DMS Include Configs\n[include.optional]\nfiles = [\"dms/layout.toml\"]\n";
    assert.equal(readFileSync(paths.configFile, "utf8"), expected);
    assert.equal(existsSync(backup), false, "no backup for a file that did not exist");

    execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, "", undefined, dms)], { env: env(true) });
    assert.equal(readFileSync(paths.configFile, "utf8"), expected, "repair is idempotent");

    const original = "[include]\noptional = { files = [\"other.toml\"] }\n";
    const badDir = join(directory, "bad");
    const badPaths = resolve.includePaths("layout", "umbriel", badDir);
    mkdirSync(dirname(badPaths.configFile), { recursive: true });
    writeFileSync(badPaths.configFile, original);
    const result = spawnSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", badDir, "", undefined, dms)], { env: env(false) });
    assert.notEqual(result.status, 0, "an unhandled optional form must fail safely");
    assert.equal(readFileSync(badPaths.configFile, "utf8"), original, "failed repair leaves config untouched");
});

test("umbriel repair handles quoted, dotted, commented and inline-closing array forms", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-umbriel-forms-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const dms = join(directory, "dms");
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":%s}\\n\' "$INCLUDED"\n', { mode: 0o755 });
    const env = included => ({ ...process.env, INCLUDED: included ? "true" : "false" });

    for (const [name, original, repaired, restored] of [
        [
            "comment with closing bracket",
            "[include.optional]\nfiles = [\"other.toml\"] # ]\n",
            "[include.optional]\nfiles = [\"other.toml\", \"dms/layout.toml\"] # ]\n",
            "[include.optional]\nfiles = [\n    \"other.toml\",\n    \"dms/layout.toml\",\n] # ]\n"
        ],
        [
            "multiline closing bracket on content line",
            "[include.optional]\nfiles = [\n  \"other.toml\"]\n",
            "[include.optional]\nfiles = [\n  \"other.toml\",\n  \"dms/layout.toml\",\n]\n",
            "[include.optional]\nfiles = [\n  \"other.toml\",\n  \"dms/layout.toml\",\n]\n"
        ],
        [
            "quoted optional table",
            "[include.\"optional\"]\nfiles = [\"other.toml\"]\n",
            "[include.\"optional\"]\nfiles = [\"other.toml\", \"dms/layout.toml\"]\n",
            "[include.\"optional\"]\nfiles = [\n    \"other.toml\",\n    \"dms/layout.toml\",\n]\n"
        ],
        [
            "dotted optional files",
            "[include]\noptional.files = [\"other.toml\"]\n",
            "[include]\noptional.files = [\"other.toml\", \"dms/layout.toml\"]\n",
            "[include]\noptional.files = [\n    \"other.toml\",\n    \"dms/layout.toml\",\n]\n"
        ],
        [
            "dotted multiline optional files",
            "[include]\noptional.files = [\n  \"other.toml\",\n]\n",
            "[include]\noptional.files = [\n  \"other.toml\",\n  \"dms/layout.toml\",\n]\n",
            "[include]\noptional.files = [\n  \"other.toml\",\n  \"dms/layout.toml\",\n]\n"
        ]
    ]) {
        const configDir = join(directory, name.replace(/\W+/g, "-"));
        const paths = resolve.includePaths("layout", "umbriel", configDir);
        mkdirSync(dirname(paths.configFile), { recursive: true });
        writeFileSync(paths.configFile, original);
        execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, "", undefined, dms)], { env: env(false) });
        assert.equal(readFileSync(paths.configFile, "utf8"), repaired, name + " repair");
        execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, "", undefined, dms)], { env: env(true) });
        assert.equal(readFileSync(paths.configFile, "utf8"), repaired, name + " repair idempotent");
        execFileSync("sh", ["-c", resolve.disableScriptFor("layout", "umbriel", configDir, "", undefined)]);
        assert.equal(spawnSync("sh", ["-c", resolve.optedOutScriptFor("layout", "umbriel", configDir)]).status, 0, name + " opted out");
        execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, "", undefined, dms)], { env: env(false) });
        assert.equal(readFileSync(paths.configFile, "utf8"), restored, name + " restore");
    }
});

test("umbriel disable splits one-line arrays with trailing comments and restores them", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-umbriel-comment-split-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const dms = join(directory, "dms");
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":false}\\n\'\n', { mode: 0o755 });
    const cases = [
        [
            "multi",
            "[include.optional]\nfiles = [\"other.toml\", \"dms/cursor.toml\"] # mine\n",
            "[include.optional]\nfiles = [\n    \"other.toml\",\n#     \"dms/cursor.toml\",\n] # mine\n",
            "[include.optional]\nfiles = [\n    \"other.toml\",\n    \"dms/cursor.toml\",\n] # mine\n"
        ],
        [
            "single",
            "[include.optional]\nfiles = [\"dms/cursor.toml\"] # mine\n",
            "[include.optional]\nfiles = [\n#     \"dms/cursor.toml\",\n] # mine\n",
            "[include.optional]\nfiles = [\n    \"dms/cursor.toml\",\n] # mine\n"
        ]
    ];
    for (const [name, original, disabled, restored] of cases) {
        const configDir = join(directory, name);
        const paths = resolve.includePaths("cursor", "umbriel", configDir);
        mkdirSync(dirname(paths.configFile), { recursive: true });
        writeFileSync(paths.configFile, original);
        execFileSync("sh", ["-c", resolve.disableScriptFor("cursor", "umbriel", configDir, "", undefined)]);
        assert.equal(readFileSync(paths.configFile, "utf8"), disabled, name + " disable");
        assert.equal(spawnSync("sh", ["-c", resolve.optedOutScriptFor("cursor", "umbriel", configDir)]).status, 0, name + " opted out");
        execFileSync("sh", ["-c", resolve.repairScriptFor("cursor", "umbriel", configDir, "", undefined, dms)]);
        assert.equal(readFileSync(paths.configFile, "utf8"), restored, name + " restore");
    }
});

function makeUmbrielFake(directory, body) {
    const path = join(directory, "umbriel");
    writeFileSync(path, body, { mode: 0o755 });
    chmodSync(path, 0o755);
    return path;
}

test("umbriel repair inserts the comma before a trailing comment on the last array element", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-umbriel-inline-comment-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const bin = join(directory, "bin");
    mkdirSync(bin);
    makeUmbrielFake(bin, "#!/bin/sh\nexit 0\n");
    const dms = join(directory, "dms");
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":%s}\\n\' "$INCLUDED"\n', { mode: 0o755 });
    const configDir = join(directory, "umbriel");
    const paths = resolve.includePaths("layout", "umbriel", configDir);
    mkdirSync(dirname(paths.configFile), { recursive: true });
    const original = "[include.optional]\nfiles = [\n  \"other.toml\" # keep\n]\n";
    const repaired = "[include.optional]\nfiles = [\n  \"other.toml\", # keep\n  \"dms/layout.toml\",\n]\n";
    writeFileSync(paths.configFile, original);
    const env = included => ({ ...process.env, PATH: `${bin}:/usr/bin:/bin`, INCLUDED: included ? "true" : "false" });
    execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, "", undefined, dms)], { env: env(false) });
    assert.equal(readFileSync(paths.configFile, "utf8"), repaired);
    execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, "", undefined, dms)], { env: env(true) });
    assert.equal(readFileSync(paths.configFile, "utf8"), repaired, "idempotent");
});

test("umbriel repair and disable support root-level dotted include forms", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-umbriel-root-dotted-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const bin = join(directory, "bin");
    mkdirSync(bin);
    makeUmbrielFake(bin, "#!/bin/sh\nexit 0\n");
    const dms = join(directory, "dms");
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":%s}\\n\' "$INCLUDED"\n', { mode: 0o755 });
    const cases = [
        {
            name: "optional-dotted",
            original: 'include.optional.files = ["other.toml"]\n',
            repaired: 'include.optional.files = ["other.toml", "dms/layout.toml"]\n',
            disabled: 'include.optional.files = [\n    "other.toml",\n#     "dms/layout.toml",\n]\n',
            restored: 'include.optional.files = [\n    "other.toml",\n    "dms/layout.toml",\n]\n'
        },
        {
            name: "required-dotted",
            original: 'include.files = ["other.toml"]\n',
            repaired: 'include.files = ["other.toml"]\n\n# DMS Include Configs\n[include.optional]\nfiles = ["dms/layout.toml"]\n',
            disabled: null,
            restored: null
        },
        {
            name: "multiline-root-dotted",
            original: 'include.optional.files = [\n  "other.toml" # keep\n]\n',
            repaired: 'include.optional.files = [\n  "other.toml", # keep\n  "dms/layout.toml",\n]\n',
            disabled: null,
            restored: null
        }
    ];
    for (const entry of cases) {
        const configDir = join(directory, entry.name);
        const paths = resolve.includePaths("layout", "umbriel", configDir);
        mkdirSync(dirname(paths.configFile), { recursive: true });
        writeFileSync(paths.configFile, entry.original);
        const env = included => ({ ...process.env, PATH: `${bin}:/usr/bin:/bin`, INCLUDED: included ? "true" : "false" });
        execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, "", undefined, dms)], { env: env(false) });
        assert.equal(readFileSync(paths.configFile, "utf8"), entry.repaired, entry.name + " repair");
        execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, "", undefined, dms)], { env: env(true) });
        assert.equal(readFileSync(paths.configFile, "utf8"), entry.repaired, entry.name + " idempotent");
        if (!entry.disabled)
            continue;
        execFileSync("sh", ["-c", resolve.disableScriptFor("layout", "umbriel", configDir, "", undefined)], { env: env(true) });
        assert.equal(readFileSync(paths.configFile, "utf8"), entry.disabled, entry.name + " disable");
        execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, "", undefined, dms)], { env: env(false) });
        assert.equal(readFileSync(paths.configFile, "utf8"), entry.restored, entry.name + " restore");
    }
});

test("umbriel repair refuses inline-table include forms without rewriting", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-umbriel-inline-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const bin = join(directory, "bin");
    mkdirSync(bin);
    makeUmbrielFake(bin, "#!/bin/sh\nexit 0\n");
    const dms = join(directory, "dms");
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":false}\\n\'\n', { mode: 0o755 });
    const cases = [
        "[include]\noptional = { files = [\"dms/layout.toml\"] }\n",
        "include = { optional = { files = [\"dms/layout.toml\"] } }\n",
        "include.optional = { files = [\"dms/layout.toml\"] }\n"
    ];
    const env = { ...process.env, PATH: `${bin}:/usr/bin:/bin` };
    for (const [index, original] of cases.entries()) {
        const configDir = join(directory, "case" + index);
        const paths = resolve.includePaths("layout", "umbriel", configDir);
        mkdirSync(dirname(paths.configFile), { recursive: true });
        writeFileSync(paths.configFile, original);
        const result = spawnSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir, "", undefined, dms)], { env });
        assert.notEqual(result.status, 0, "inline form must fail safely: " + original);
        assert.equal(readFileSync(paths.configFile, "utf8"), original, "inline form untouched");
    }
});

test("umbriel validation guard aborts invalid candidates and skips already-warning configs", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-umbriel-validate-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const dms = join(directory, "dms");
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":false}\\n\'\n', { mode: 0o755 });
    const original = "[include.optional]\nfiles = [\"other.toml\"]\n";
    const repaired = "[include.optional]\nfiles = [\"other.toml\", \"dms/layout.toml\"]\n";

    // Reject temp candidates but accept the original config path.
    const rejectBin = join(directory, "reject-bin");
    mkdirSync(rejectBin);
    makeUmbrielFake(rejectBin, `#!/bin/sh
last=""
for arg in "$@"; do last="$arg"; done
case "$last" in
  */config.toml) exit 0 ;;
  *) exit 1 ;;
esac
`);
    const configDir1 = join(directory, "reject");
    const paths1 = resolve.includePaths("layout", "umbriel", configDir1);
    mkdirSync(dirname(paths1.configFile), { recursive: true });
    writeFileSync(paths1.configFile, original);
    const rejected = spawnSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir1, "", undefined, dms)], {
        env: { ...process.env, PATH: `${rejectBin}:/usr/bin:/bin` }
    });
    assert.notEqual(rejected.status, 0, "invalid candidate must fail");
    assert.equal(readFileSync(paths1.configFile, "utf8"), original, "original untouched on validation failure");

    const configDirMissing = join(directory, "reject-missing");
    const pathsMissing = resolve.includePaths("layout", "umbriel", configDirMissing);
    const rejectedMissing = spawnSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDirMissing, "", undefined, dms)], {
        env: { ...process.env, PATH: `${rejectBin}:/usr/bin:/bin` }
    });
    assert.notEqual(rejectedMissing.status, 0, "invalid candidate for missing config must fail");
    assert.equal(existsSync(pathsMissing.configFile), false, "missing config stays missing after validation failure");

    // A missing config is treated as valid baseline even if the validator rejects every path.
    const alwaysRejectBin = join(directory, "always-reject-bin");
    mkdirSync(alwaysRejectBin);
    makeUmbrielFake(alwaysRejectBin, "#!/bin/sh\nexit 1\n");
    const configDirMissing2 = join(directory, "reject-missing-all");
    const pathsMissing2 = resolve.includePaths("layout", "umbriel", configDirMissing2);
    const rejectedMissing2 = spawnSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDirMissing2, "", undefined, dms)], {
        env: { ...process.env, PATH: `${alwaysRejectBin}:/usr/bin:/bin` }
    });
    assert.notEqual(rejectedMissing2.status, 0, "missing config must validate candidate even when original path would fail");
    assert.equal(existsSync(pathsMissing2.configFile), false);

    // If the original already fails validation, skip candidate validation instead of blocking repair.
    const warnBin = join(directory, "warn-bin");
    mkdirSync(warnBin);
    makeUmbrielFake(warnBin, "#!/bin/sh\nexit 1\n");
    const configDir2 = join(directory, "warn");
    const paths2 = resolve.includePaths("layout", "umbriel", configDir2);
    mkdirSync(dirname(paths2.configFile), { recursive: true });
    writeFileSync(paths2.configFile, original);
    execFileSync("sh", ["-c", resolve.repairScriptFor("layout", "umbriel", configDir2, "", undefined, dms)], {
        env: { ...process.env, PATH: `${warnBin}:/usr/bin:/bin` }
    });
    assert.equal(readFileSync(paths2.configFile, "utf8"), repaired, "already-warning config still repaired");
});

test("umbriel disable splits one-line arrays with trailing commas", t => {
    const directory = mkdtempSync(join(tmpdir(), "dms-umbriel-trailing-comma-"));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const bin = join(directory, "bin");
    mkdirSync(bin);
    makeUmbrielFake(bin, "#!/bin/sh\nexit 0\n");
    const dms = join(directory, "dms");
    writeFileSync(dms, '#!/bin/sh\nprintf \'{"exists":true,"included":false}\\n\'\n', { mode: 0o755 });
    const configDir = join(directory, "umbriel");
    const paths = resolve.includePaths("cursor", "umbriel", configDir);
    mkdirSync(dirname(paths.configFile), { recursive: true });
    writeFileSync(paths.configFile, "[include.optional]\nfiles = [\"dms/cursor.toml\",]\n");
    const env = { ...process.env, PATH: `${bin}:/usr/bin:/bin` };
    execFileSync("sh", ["-c", resolve.disableScriptFor("cursor", "umbriel", configDir, "", undefined)], { env });
    assert.equal(readFileSync(paths.configFile, "utf8"), "[include.optional]\nfiles = [\n#     \"dms/cursor.toml\",\n]\n");
    execFileSync("sh", ["-c", resolve.repairScriptFor("cursor", "umbriel", configDir, "", undefined, dms)], { env });
    assert.equal(readFileSync(paths.configFile, "utf8"), "[include.optional]\nfiles = [\n    \"dms/cursor.toml\",\n]\n");
});
