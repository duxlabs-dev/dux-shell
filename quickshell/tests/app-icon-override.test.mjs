import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const source = readFileSync(new URL("../Common/Paths.qml", import.meta.url), "utf8");
const iconUrl = loadScript(new URL("../DCommon/Common/IconUrl.js", import.meta.url));

function paths(appOverrides, themeless = []) {
    const context = vm.createContext({
        root: { home: "file:///home/u" },
        log: { warn() {} },
        iconResolver: null,
        desktopIconResolver: null,
        IconUrl: iconUrl,
        Quickshell: { iconPath: (name, check) => check === true && !themeless.includes(name) ? "image://icon/" + name : "" },
        SettingsData: { appIdSubstitutions: [] },
        SessionData: { getAppOverride: id => (id && Object.hasOwn(appOverrides, id) ? appOverrides[id] : null) }
    });
    const methods = ["stringify", "strip", "expandTilde", "toFileUrl", "moddedAppId", "themedIconPath", "resolveIconPath", "appIconOverrideValue", "appIconRendererValue", "iconValueUrl", "getAppIcon"];
    const found = [];
    for (const match of source.matchAll(/^    function (\w+)\(([^)]*)\)(?:: \w+)? \{\n[\s\S]*?^    \}/gm)) {
        if (!methods.includes(match[1]))
            continue;
        found.push(match[1]);
        const params = match[2].replace(/: \w+/g, "");
        vm.runInContext(match[0].replace(/^    function (\w+)\([^)]*\)(?:: \w+)? \{/, `function $1(${params}) {`), context);
    }
    assert.deepEqual(found.sort(), [...methods].sort());
    return context;
}

test("an app's launcher icon override reaches every getAppIcon caller, keyed as the launcher keys it", () => {
    const entry = { id: "org.mozilla.firefox", icon: "firefox" };
    assert.equal(paths({}).getAppIcon("firefox", entry), "image://icon/firefox");
    assert.equal(paths({ "org.mozilla.firefox": { icon: "web-browser" } }).getAppIcon("firefox", entry), "image://icon/web-browser");
    assert.equal(paths({ "foot": { icon: "~/icons/term.png" } }).getAppIcon("foot", null), "file:///home/u/icons/term.png");
    assert.equal(paths({ "foot": { icon: "svg:/opt/term.svg" } }).getAppIcon("foot", null), "file:///opt/term.svg");
});

test("a glyph override keeps the app's own image, and is never read as a theme name", () => {
    const entry = { id: "foot", icon: "foot" };
    for (const icon of ["material:terminal", "unicode:★"]) {
        const context = paths({ "foot": { icon } });
        assert.equal(context.getAppIcon("foot", entry), "image://icon/foot");
        assert.equal(context.appIconOverrideValue("foot", entry), icon);
    }
});

test("image and SVG overrides keep their whole URL, as the launcher renders them", () => {
    const icon = value => paths({ "foot": { icon: value } }).getAppIcon("foot", null);
    assert.equal(icon("image:image://qsimage/foot/1"), "image://qsimage/foot/1");
    assert.equal(icon("svg:qrc:/icons/term.svg"), "qrc:/icons/term.svg");
    assert.equal(icon("svg:data:image/svg+xml;utf8,%3Csvg%3E"), "data:image/svg+xml;utf8,%3Csvg%3E");
    assert.equal(icon("svg+corner:/opt/term.svg|star"), "file:///opt/term.svg");
    assert.equal(icon("file:///opt/term.png"), "file:///opt/term.png");
});

test("the first override with an icon wins, so a name-only entry override does not hide the app id's icon", () => {
    const entry = { id: "foot.desktop", icon: "foot" };
    const context = paths({ "foot.desktop": { name: "Terminal" }, "foot": { icon: "utilities-terminal" } });
    assert.equal(context.getAppIcon("foot", entry), "image://icon/utilities-terminal");
    assert.equal(paths({ "foot": { name: "Terminal" } }).getAppIcon("foot", { id: "foot", icon: "foot" }), "image://icon/foot");
});

test("the dock draws only glyph and SVG overrides with the renderer; image overrides take the normalized image URL", () => {
    const entry = { id: "foot", icon: "foot" };
    for (const icon of ["material:terminal", "unicode:★", "svg:/opt/term.svg", "svg+corner:/opt/term.svg|star"])
        assert.equal(paths({ "foot": { icon } }).appIconRendererValue("foot", entry), icon, icon);
    const images = {
        "image:image://qsimage/foot/1": "image://qsimage/foot/1",
        "image:~/icons/term.png": "file:///home/u/icons/term.png",
        "~/icons/term.png": "file:///home/u/icons/term.png",
        "qrc:/icons/term.png": "qrc:/icons/term.png",
        "data:image/png;base64,AAAA": "data:image/png;base64,AAAA",
        "utilities-terminal": "image://icon/utilities-terminal"
    };
    for (const [icon, url] of Object.entries(images)) {
        const context = paths({ "foot": { icon } });
        assert.equal(context.appIconRendererValue("foot", entry), "", icon);
        assert.equal(context.getAppIcon("foot", entry), url, icon);
    }
});

test("an entry without an icon is looked up by its desktop ID before the window's app ID", () => {
    const entry = { id: "org.example.Term", icon: "" };
    assert.equal(paths({}).getAppIcon("term-window", entry), "image://icon/org.example.Term");
    assert.equal(paths({}, ["org.example.Term"]).getAppIcon("term-window", entry), "image://icon/term-window");
    assert.equal(paths({}).getAppIcon("term-window", null), "image://icon/term-window");
});

test("the launcher asks for an iconless entry's icon by its desktop ID", () => {
    const transforms = loadScript(new URL("../Modals/DLauncherV2/ItemTransformers.js", import.meta.url));
    assert.equal(transforms.transformApp({ id: "org.example.Term", name: "Term" }, null, [], "Launch").icon, "org.example.Term");
    assert.equal(transforms.transformApp({ id: "org.example.Term", icon: "utilities-terminal" }, null, [], "Launch").icon, "utilities-terminal");
    assert.equal(transforms.transformApp({ id: "org.example.Term" }, { icon: "material:terminal" }, [], "Launch").icon, "material:terminal");
});
