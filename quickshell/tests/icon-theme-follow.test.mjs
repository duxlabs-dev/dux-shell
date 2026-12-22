import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const source = readFileSync(new URL("../Common/SettingsData.qml", import.meta.url), "utf8");
const portalSource = readFileSync(new URL("../Services/PortalService.qml", import.meta.url), "utf8");
const serviceSource = readFileSync(new URL("../Services/IconThemeService.qml", import.meta.url), "utf8");
const traySource = readFileSync(new URL("../Common/TrayMenuManager.qml", import.meta.url), "utf8");
const iconUrl = loadScript(new URL("../DCommon/Common/IconUrl.js", import.meta.url));
const iconFolders = loadScript(new URL("../Common/IconFolders.js", import.meta.url));

function slice(text, methods, context) {
    const found = [];
    for (const match of text.matchAll(/^    function (\w+)\([^)]*\) \{\n[\s\S]*?^    \}/gm)) {
        if (!methods.includes(match[1]))
            continue;
        found.push(match[1]);
        vm.runInContext(match[0], context);
    }
    assert.deepEqual(found.sort(), [...methods].sort());
}

function settings(picked, lastApplied) {
    const toasts = [];
    const spawned = [];
    const context = vm.createContext({
        IconFolders: iconFolders,
        SessionData: { lastAppliedIconTheme: lastApplied },
        PortalService: { systemIconTheme: "" },
        ToastService: { showWarning: text => toasts.push(text) },
        I18n: { tr: text => text },
        GSettings: { getCmd: () => "gsettings get org.gnome.desktop.interface icon-theme" },
        Quickshell: { env: () => "" },
        Paths: { strip: path => path },
        StandardPaths: { writableLocation: () => "/home/u" },
        Proc: { runCommand: (id, command, callback) => spawned.push({ command, callback }) },
        iconThemeDark: picked,
        iconThemeLight: picked,
        systemDefaultIconTheme: "",
        availableIconThemes: [],
        resolveIconTheme: () => context.picked,
        picked,
        released: 0,
        setIconThemeUnmanaged() {
            context.released++;
            context.picked = "System Default";
        }
    });
    context.root = context;
    slice(source, ["_portalIconTheme", "_releaseDriftedIconTheme", "followSystemIconTheme", "detectAvailableIconThemes"], context);
    return { context, toasts, spawned };
}

test("a theme set outside DMS releases the one DMS applied and becomes the system default", () => {
    const { context, toasts } = settings("Papirus", "Papirus-dms-0001abcd");
    context.followSystemIconTheme("Papirus-dms-0002abcd");
    context.followSystemIconTheme("Papirus-dms-0001abcd");
    assert.equal(context.released, 0, "DMS's own pack, in any generation");
    context.followSystemIconTheme("breeze-dark");
    assert.equal(context.released, 1);
    assert.equal(toasts.length, 1);
    assert.equal(context.systemDefaultIconTheme, "breeze-dark");
});

test("with System Default a pushed theme becomes the system default, by its base name", () => {
    const { context } = settings("System Default", "");
    context.followSystemIconTheme("breeze-dark");
    assert.equal(context.systemDefaultIconTheme, "breeze-dark");
    context.followSystemIconTheme("Papirus-dms-0123abcd");
    assert.equal(context.systemDefaultIconTheme, "Papirus");
    assert.equal(context.released, 0);
});

test("the picker takes the portal's default over its own sample, and then skips sampling", () => {
    const { context, spawned } = settings("System Default", "");
    context.detectAvailableIconThemes();
    assert.match(spawned[0].command[2], /SYSDEFAULT/);
    context.PortalService.systemIconTheme = "breeze";
    spawned[0].callback("SYSDEFAULT:Adwaita\nbreeze\n");
    assert.equal(context.systemDefaultIconTheme, "breeze");

    context.detectAvailableIconThemes();
    assert.doesNotMatch(spawned[1].command[2], /SYSDEFAULT/);
    spawned[1].callback("breeze\n");
    assert.equal(context.systemDefaultIconTheme, "breeze");
});

function portal() {
    const requests = [];
    const context = vm.createContext({
        DMSService: { sendRequest: (method, params, callback) => requests.push({ method, params, callback }) },
        log: { warn() {} },
        freedeskAvailable: true,
        systemIconTheme: "",
        iconThemeRevision: -1
    });
    slice(portalSource, ["applyIconTheme", "setSystemIconTheme"], context);
    return { context, requests };
}

test("subscription pushes and getState replies apply through one revision, so a stale one cannot replay an older theme", () => {
    const { context } = portal();
    context.applyIconTheme({ iconTheme: "Adwaita", iconThemeRevision: 1 });
    assert.equal(context.systemIconTheme, "Adwaita");
    context.applyIconTheme({ iconTheme: "breeze", iconThemeRevision: 3 });
    // A getState reply sent before that push arrives after it.
    context.applyIconTheme({ iconTheme: "Adwaita", iconThemeRevision: 2 });
    context.applyIconTheme({ iconTheme: "Adwaita", iconThemeRevision: 3 });
    assert.equal(context.systemIconTheme, "breeze");
    assert.equal(context.iconThemeRevision, 3);
});

test("DMS's own write is taken at once, and pushes of the revision before it do not undo it", () => {
    const { context, requests } = portal();
    context.applyIconTheme({ iconTheme: "Adwaita", iconThemeRevision: 1 });
    assert.equal(context.setSystemIconTheme("Papirus"), true);
    assert.equal(requests[0].params.iconTheme, "Papirus");
    assert.equal(context.systemIconTheme, "Papirus");
    context.applyIconTheme({ iconTheme: "Adwaita", iconThemeRevision: 1 });
    assert.equal(context.systemIconTheme, "Papirus");

    const unserved = portal();
    unserved.context.setSystemIconTheme("Papirus");
    assert.equal(unserved.context.systemIconTheme, "", "a portal that serves no icon theme stays without one");
    unserved.context.freedeskAvailable = false;
    assert.equal(unserved.context.setSystemIconTheme("Papirus"), false);
});

function service({ portal = "", settingsTheme = "", initialized = true } = {}) {
    const spawned = [];
    const followed = [];
    const context = vm.createContext({
        IconFolders: iconFolders,
        GSettings: { getCmd: () => "gsettings get org.gnome.desktop.interface icon-theme" },
        Quickshell: { env: () => "" },
        Proc: { runCommand: (id, command, callback) => spawned.push(callback) },
        SettingsData: {
            followSystemIconTheme(theme) {
                followed.push(theme);
                // A release clears settingsTheme, whose change handler probes again.
                if (context.releaseOnFollow) {
                    context.settingsTheme = "";
                    context._probeSystemTheme();
                }
            }
        },
        portalIconTheme: portal,
        settingsTheme,
        systemProbedTheme: "",
        releaseOnFollow: false,
        _portalSeen: false,
        _probeRevision: 0,
        _probing: false,
        _initialized: initialized
    });
    context.root = context;
    slice(serviceSource, ["_followPortalIconTheme", "_probeSystemTheme"], context);
    context.push = theme => {
        context.portalIconTheme = theme;
        context._followPortalIconTheme();
    };
    return { context, spawned, followed };
}

test("with System Default the portal's theme wins over the local probe, and spares its spawn", () => {
    const { context, spawned, followed } = service({ portal: "Adwaita" });
    context._probeSystemTheme();
    assert.equal(spawned.length, 0);
    assert.equal(context.systemProbedTheme, "Adwaita");

    const started = service();
    started.context._probeSystemTheme();
    started.context.push("Adwaita");
    assert.deepEqual(started.followed, ["Adwaita"]);
    assert.equal(started.context.systemProbedTheme, "Adwaita");
    assert.equal(followed.length, 0);
});

test("a probe still running when the portal pushes cannot overwrite the pushed theme", () => {
    const { context, spawned } = service();
    context._probeSystemTheme();
    assert.equal(spawned.length, 1);
    context.push("Adwaita");
    spawned[0]("Papirus\n");
    assert.equal(context.systemProbedTheme, "Adwaita");
    assert.equal(context._probing, false);

    const quiet = service();
    quiet.context._probeSystemTheme();
    quiet.spawned[0]("Papirus\n");
    assert.equal(quiet.context.systemProbedTheme, "Papirus");
});

test("a managed theme ignores the first pushed value, which the startup drift read covers", () => {
    const { context, followed } = service({ settingsTheme: "Papirus" });
    context.push("Papirus");
    context.push("breeze");
    assert.deepEqual(followed, ["breeze"]);
    assert.equal(context.systemProbedTheme, "");
});

test("a push that releases a managed theme takes the pushed theme without spawning a probe", () => {
    const { context, spawned } = service({ settingsTheme: "Papirus" });
    context.push("Papirus");
    context.releaseOnFollow = true;
    context.push("breeze-dark");
    assert.equal(spawned.length, 0);
    assert.equal(context.systemProbedTheme, "breeze-dark");
});

test("a tray icon asks for its surface's color only as a plain theme icon, on a runtime that draws it", () => {
    const context = vm.createContext({ IconUrl: iconUrl, Quickshell: { iconThemeRevision: 2 }, _iconColorSupported: true });
    slice(traySource, ["coloredIcon"], context);
    const text = { a: 1, toString: () => "#e6e9ef" };
    const faded = { a: 0.38, toString: () => "#61e6e9ef" };
    const clear = { a: 0, toString: () => "#00000000" };

    assert.equal(context.coloredIcon("image://icon/application-exit", text), "image://icon/application-exit?color=e6e9ef&rev=2");
    assert.equal(context.coloredIcon("image://icon/a?fallback=b", faded), "image://icon/a?fallback=b&color=e6e9ef&rev=2");
    assert.equal(context.coloredIcon("image://icon/application-exit", clear), "image://icon/application-exit?rev=2");
    for (const url of ["", "file:///opt/a.svg", "image://icon//opt/a.svg", "image://icon/a?path=/opt", "image://icon/a?fallback=b&rev=1", "image://icon/a?fallback=/opt/b.svg", "image://icon/a#b", "image://service.sni/1/0"])
        assert.equal(context.coloredIcon(url, text), url);

    context._iconColorSupported = false;
    assert.equal(context.coloredIcon("image://icon/application-exit", text), "image://icon/application-exit");
});
