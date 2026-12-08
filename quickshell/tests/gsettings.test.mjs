import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const GSettings = loadScript(new URL("../Common/GSettings.js", import.meta.url));

test("setCmd hands dconf and gsettings the value as one GVariant string, whatever it contains", () => {
    const dir = mkdtempSync(join(tmpdir(), "dms-gsettings-"));
    const log = join(dir, "log");
    for (const tool of ["dconf", "gsettings"]) {
        writeFileSync(join(dir, tool), `#!/bin/sh\nprintf '${tool}' >> "${log}"; for a in "$@"; do printf ' [%s]' "$a" >> "${log}"; done; echo >> "${log}"\n`);
        chmodSync(join(dir, tool), 0o755);
    }
    const run = (backend, value) => {
        writeFileSync(log, "");
        execFileSync("sh", ["-c", GSettings.setCmd("org.gnome.desktop.sound", "theme-name", value)], { env: { ...process.env, PATH: dir + ":" + process.env.PATH, GSETTINGS_BACKEND: backend } });
        return readFileSync(log, "utf8").trim();
    };
    try {
        for (const [value, variant] of [["freedesktop", "'freedesktop'"], ["it's", "'it\\'s'"], ["a\\b", "'a\\\\b'"], ["x'; touch pwned; '", "'x\\'; touch pwned; \\''"], ["$(id)`id`", "'$(id)`id`'"]]) {
            assert.equal(run("dconf", value), `dconf [write] [/org/gnome/desktop/sound/theme-name] [${variant}]`, value);
            assert.equal(run("memory", value), `gsettings [set] [org.gnome.desktop.sound] [theme-name] [${variant}]`, value);
        }
    } finally {
        rmSync(dir, { recursive: true, force: true });
    }
});
