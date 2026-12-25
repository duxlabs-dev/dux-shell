import assert from "node:assert/strict";
import test from "node:test";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { loadScript } from "./qml-script.mjs";

const Grants = loadScript(new URL("../Common/PluginGrants.js", import.meta.url));

const plain = value => JSON.parse(JSON.stringify(value));
const grantsOf = list => {
    const result = Grants.normalize({ grants: list });
    assert.deepEqual(plain(result.errors), []);
    return result.grants;
};
const errorsOf = list => plain(Grants.normalize({ grants: list }).errors);

const home = "/home/user";
const reserved = ["/home/user/.config/dms", "/home/user/.local/state/dms", "/home/user/.cache/dms", "/usr/share/quickshell/dms"];

test("an invalid grant fails the manifest", () => {
    assert.equal(errorsOf([{ kind: "exec", id: "ok", argv: ["true"] }, { kind: "dbus", name: "org.x" }]).length, 1);
    assert.equal(errorsOf("exec").length, 1);
    assert.equal(errorsOf([null]).length, 1);
    assert.equal(errorsOf([{ kind: "clipboard", mode: "both" }]).length, 1);
    assert.equal(errorsOf([{ kind: "clipboard" }]).length, 1);
    assert.equal(errorsOf([{ kind: "telepathy" }]).length, 1);
    assert.equal(errorsOf([{ kind: "fs", path: "~/Pictures", mode: "rw" }]).length, 1);
    assert.equal(errorsOf([{ kind: "exec", id: "a", argv: ["true"] }, { kind: "exec", id: "a", argv: ["false"] }]).length, 1);
});

test("exec grants need a fixed program and typed placeholders", () => {
    for (const argv of [[], ["{prog:string}"], ["sh", 5], ["echo", "{x:shell}"], ["echo", "{x:}"], ["./run.sh"], ["../bin/x"], ["a\0b"], ["echo", "{x:int}", "{x:string}"]])
        assert.equal(errorsOf([{ kind: "exec", id: "x", argv }]).length, 1, JSON.stringify(argv));
    for (const id of ["", "1x", "has space", "a/b", 7])
        assert.equal(errorsOf([{ kind: "exec", id, argv: ["true"] }]).length, 1, String(id));
    for (const timeout of [0, 99, 60001, "5000", NaN])
        assert.equal(errorsOf([{ kind: "exec", id: "x", argv: ["true"], timeout }]).length, 1, String(timeout));
    assert.equal(grantsOf([{ kind: "exec", id: "x", argv: ["true"], timeout: 2500.4 }])[0].timeout, 2500);
});

test("arguments cannot add options or shell syntax", () => {
    const [qalc] = grantsOf([{ kind: "exec", id: "qalc", argv: ["qalc", "-t", "--", "{expr:string}"] }]);
    assert.deepEqual(plain(Grants.buildArgv(qalc, { expr: "2 + 2" }, []).argv), ["qalc", "-t", "--", "2 + 2"]);
    assert.deepEqual(plain(Grants.buildArgv(qalc, { expr: "-1; rm -rf ~ $(id)" }, []).argv), ["qalc", "-t", "--", "-1; rm -rf ~ $(id)"]);
    assert.ok(Grants.buildArgv(qalc, {}, []).error);
    assert.ok(Grants.buildArgv(qalc, { expr: "1", extra: "2" }, []).error);
    assert.ok(Grants.buildArgv(qalc, { expr: 5 }, []).error);
    assert.ok(Grants.buildArgv(qalc, { expr: "a\0b" }, []).error);
    assert.ok(Grants.buildArgv(qalc, null, []).error);

    const [volume] = grantsOf([{ kind: "exec", id: "volume", argv: ["wpctl", "set-volume", "{sink:string}", "{level:int}%", "--limit={max:number}"] }]);
    assert.deepEqual(plain(Grants.buildArgv(volume, { sink: "@DEFAULT_SINK@", level: 40, max: 1.5 }, []).argv), ["wpctl", "set-volume", "@DEFAULT_SINK@", "40%", "--limit=1.5"]);
    assert.ok(Grants.buildArgv(volume, { sink: "--help", level: 40, max: 1 }, []).error);
    for (const level of ["40; reboot", "4e3", 1.5, "", null, [40]])
        assert.ok(Grants.buildArgv(volume, { sink: "x", level, max: 1 }, []).error, String(level));
    assert.deepEqual(plain(Grants.buildArgv(volume, { sink: "x", level: "-5", max: "-0.5" }, []).argv), ["wpctl", "set-volume", "x", "-5%", "--limit=-0.5"]);
});

test("path arguments stay inside the plugin's directories", () => {
    const [open] = grantsOf([{ kind: "exec", id: "thumb", argv: ["magick", "{file:path}", "-resize", "64x64", "{out:path}"] }]);
    const roots = ["/home/user/Pictures", "/home/user/.local/share/dms/plugins/x"];
    assert.ok(Grants.buildArgv(open, { file: "/home/user/Pictures/a.png", out: "/home/user/.local/share/dms/plugins/x/a.png" }, roots).argv);
    for (const file of ["/home/user/.ssh/id_ed25519", "/home/user/Pictures/../.ssh/id_ed25519", "/home/user/Pictures2/a.png", "Pictures/a.png", "~/Pictures/a.png", "/home/user/Pictures//a.png", "/home/user/Pictures/a.png/", "-rf"])
        assert.ok(Grants.buildArgv(open, { file, out: "/home/user/Pictures/o.png" }, roots).error, file);
});

test("programs that run their input, or are not known, are full access", () => {
    const broad = argv => Grants.execIsBroad(grantsOf([{ kind: "exec", id: "x", argv }])[0]);
    for (const argv of [["sh", "-c", "{cmd:string}"], ["/usr/bin/bash", "run.sh"], ["env", "FOO=1", "true"], ["python3.12", "x.py"], ["curl", "https://example.com"], ["dms", "ipc", "call", "lock", "lock"], ["busctl", "--user", "call", "x"], ["/home/user/.config/dms/plugins/x/helper"], ["/tmp/helper"]])
        assert.equal(broad(argv), true, argv[0]);
    for (const argv of [["notify-send", "{text:string}"], ["/usr/bin/uptime", "-p"], ["wpctl", "get-volume", "@DEFAULT_SINK@"], ["/nix/store/abc-pipewire/bin/wpctl", "status"]])
        assert.equal(broad(argv), false, argv[0]);
    for (const argv of [["qalc", "-t", "--", "{expr:string}"], ["niri", "msg", "action", "spawn", "--", "{c:string}"], ["hyprctl", "dispatch", "exec", "{c:string}"], ["wtype", "{t:string}"], ["some-program"]])
        assert.equal(broad(argv), true, argv[0]);
});

test("only https URLs on granted hosts can be fetched", () => {
    const grants = grantsOf([{ kind: "network", hosts: ["api.example.com", "*.cdn.example.com"] }]);
    for (const url of ["https://api.example.com", "https://api.example.com/v1/rates?base=USD#x", "https://API.Example.com:443/", "https://a.b.cdn.example.com/x.png"])
        assert.ok(Grants.checkUrl(grants, url).host, url);
    for (const url of ["http://api.example.com/", "https://api.example.com:8443/", "https://user:pw@api.example.com/", "https://api.example.com@evil.example/", "https://evil.example/?h=api.example.com", "https://api.example.com.evil.example/", "https://cdn.example.com/", "https://notcdn.example.com/", "https://xcdn.example.com/", "https://127.0.0.1/", "https://localhost/", "https://[::1]/", "https://api.example.com\\@evil.example/", "https://api.example.com /x", "file:///etc/passwd", "//api.example.com/", "", null, 5])
        assert.ok(Grants.checkUrl(grants, url).error, String(url));
    assert.ok(Grants.checkUrl(grantsOf([]), "https://api.example.com/").error);
    for (const host of ["localhost", "10.0.0.1", "**", "*.", "*.com.", "a b.com", "example.com/path", "*.*.example.com", "-a.example.com"])
        assert.equal(errorsOf([{ kind: "network", hosts: [host] }]).length, 1, host);

    const any = grantsOf([{ kind: "network", hosts: ["*"] }]);
    assert.ok(Grants.checkUrl(any, "https://anything.example.org/x").host);
    for (const url of ["https://localhost/", "https://printer.local/", "https://db.internal/", "https://app.localhost/", "https://192.168.1.1/", "http://anything.example.org/"])
        assert.ok(Grants.checkUrl(any, url).error, url);
    assert.equal(Grants.isSensitive(any[0]), true);
    assert.equal(Grants.isSensitive(grants[0]), false);
});

test("directories that overlap the shell's own files are refused", () => {
    const resolve = (path, mode) => Grants.resolveFs(grantsOf([{ kind: "fs", path, mode }]), home, reserved, ["/home/user/.ssh"]);
    assert.deepEqual(plain(resolve("~/Pictures", "read")), { read: ["/home/user/Pictures"], write: [], skipped: [], errors: [] });
    assert.deepEqual(plain(resolve("~/Pictures/Screenshots", "write")), { read: [], write: ["/home/user/Pictures/Screenshots"], skipped: [], errors: [] });
    assert.deepEqual(plain(resolve("/usr/share/backgrounds", "read")).read, ["/usr/share/backgrounds"]);
    assert.deepEqual(plain(resolve("~/.config/niri", "read")).read, ["/home/user/.config/niri"]);
    for (const path of ["~", "~/.ssh", "/home", "~/.config", "~/.config/dms", "~/.config/dms/plugins/other", "~/.local/state/dms", "~/.local", "~/.cache/dms/x", "/usr", "/usr/share/quickshell/dms/Common"])
        assert.equal(resolve(path, "read").errors.length, 1, path);
    for (const path of ["~/.config/niri", "~/.local/bin", "~/.bashrc", "/etc/profile.d", "/tmp/x", "/usr/local/bin"])
        assert.equal(resolve(path, "write").errors.length, 1, path);
    for (const path of ["", "Pictures", "~/a/../b", "~/a//b", "/", "~user/x", "~/a/"])
        assert.equal(errorsOf([{ kind: "fs", path, mode: "read" }]).length, 1, path);
});

test("a folder the user allowed is given as it is on this computer, and what it leads to is checked", () => {
    const at = (real, folder = true) => ({ real, folder });
    const resolve = (path, mode, found) => plain(Grants.resolveFs([{ kind: "fs", path, mode, asked: true }], home, reserved, ["/home/user/.ssh"], found));
    const given = (path, mode, real, folder) => {
        const { read, write, skipped, errors } = resolve(path, mode, { [Grants.expandHome(path, home)]: at(real ?? Grants.expandHome(path, home), folder) });
        return [read, write, skipped.length + errors.length];
    };
    assert.deepEqual(given("~/.config/niri", "write"), [[], ["/home/user/.config/niri"], 0]);
    assert.deepEqual(given("~/.config/niri", "read", "/home/user/dotfiles/niri"), [["/home/user/.config/niri"], [], 0]);
    assert.deepEqual(given("~/.ssh", "read"), [["/home/user/.ssh"], [], 0]);
    // A file can only be read.
    assert.deepEqual(given("~/notes.txt", "write", undefined, false), [["/home/user/notes.txt"], [], 0]);
    // Another plugin that may write the folder can have put a link there.
    assert.deepEqual(given("~/Pictures/x", "read", "/home/user/.ssh/id_ed25519"), [[], [], 1]);
    assert.deepEqual(given("~/Pictures/x", "read", "/home/user"), [[], [], 1]);
    assert.deepEqual(given("~/Pictures/x", "write", "/home/user/.config/dms/plugins"), [[], [], 1]);
    for (const path of ["~/.config", "~/.config/dms/plugins/other", "~", "/"])
        assert.deepEqual(given(path, "read"), [[], [], 1], path);
    // Gone since.
    assert.deepEqual(resolve("~/Notes", "read", {}).skipped, ["~/Notes"]);
});

test("the rate limit allows a burst, then one per interval", () => {
    const bucket = {};
    let taken = 0;
    for (let i = 0; i < 10; i++)
        taken += Grants.takeToken(bucket, 1000, 6, 3) ? 1 : 0;
    assert.equal(taken, 3);
    assert.equal(Grants.takeToken(bucket, 1000 + 9000, 6, 3), false);
    assert.equal(Grants.takeToken(bucket, 1000 + 10000, 6, 3), true);
    assert.equal(Grants.takeToken(bucket, 1000 + 10001, 6, 3), false);
    taken = 0;
    for (let i = 0; i < 10; i++)
        taken += Grants.takeToken(bucket, 10000000, 6, 3) ? 1 : 0;
    assert.equal(taken, 3);
});

test("command lines have to match an exec grant", () => {
    const grants = grantsOf([
        { kind: "exec", id: "volume", argv: ["wpctl", "set-volume", "@DEFAULT_SINK@", "{level:int}%"] },
        { kind: "exec", id: "notify", argv: ["dms", "notify", "--urgency", "{urgency:string}", "{title:string}", "{body:string}"] },
        { kind: "exec", id: "calc", argv: ["qalc", "-t", "--", "{expr:string}"] },
        { kind: "exec", id: "show", argv: ["cat", "--", "{file:path}"] },
        { kind: "exec", id: "pair", argv: ["tool", "--from={a:string}", "--to={a:string}"] },
        { kind: "exec", id: "scale", argv: ["tool", "scale", "{factor:number}"] }
    ]);
    const match = (command, roots = []) => plain(Grants.matchArgv(grants, command, roots));

    assert.deepEqual(match(["wpctl", "set-volume", "@DEFAULT_SINK@", "40%"]).argv, ["wpctl", "set-volume", "@DEFAULT_SINK@", "40%"]);
    assert.equal(match(["wpctl", "set-volume", "@DEFAULT_SINK@", "40%"]).grant.id, "volume");
    assert.deepEqual(match(["dms", "notify", "--urgency", "normal", "Done", "Take a break"]).argv, ["dms", "notify", "--urgency", "normal", "Done", "Take a break"]);
    assert.deepEqual(match(["qalc", "-t", "--", "-1 + 2; $(x)"]).argv, ["qalc", "-t", "--", "-1 + 2; $(x)"]);
    assert.deepEqual(match(["cat", "--", "/data/plugin/notes.txt"], ["/data/plugin"]).argv, ["cat", "--", "/data/plugin/notes.txt"]);
    assert.deepEqual(match(["tool", "--from=x", "--to=x"]).argv, ["tool", "--from=x", "--to=x"]);
    assert.deepEqual(match(["tool", "scale", "1.5"]).argv, ["tool", "scale", "1.5"]);

    for (const command of [
        ["wpctl", "set-volume", "@DEFAULT_SINK@", "40%; rm -rf ~"],
        ["wpctl", "set-volume", "@DEFAULT_SINK@", "loud%"],
        ["wpctl", "set-volume", "@DEFAULT_SOURCE@", "40%"],
        ["wpctl", "set-volume", "@DEFAULT_SINK@"],
        ["wpctl", "set-volume", "@DEFAULT_SINK@", "40%", "--extra"],
        ["/usr/bin/wpctl", "set-volume", "@DEFAULT_SINK@", "40%"],
        ["sh", "-c", "wpctl set-volume @DEFAULT_SINK@ 40%"],
        ["dms", "notify", "--urgency", "normal", "--file=/etc/passwd", "body"],
        ["dms", "ipc", "--urgency", "normal", "a", "b"],
        ["cat", "--", "/etc/passwd"],
        ["cat", "--", "/data/plugin/../../etc/passwd"],
        ["tool", "--from=x", "--to=y"],
        ["tool", "scale", "1e9"],
        ["tool", "scale", "1.5 --all"],
        [],
        ["wpctl", 5],
        "wpctl set-volume",
        null
    ])
        assert.ok(match(command, ["/data/plugin"]).error, JSON.stringify(command));
    assert.ok(plain(Grants.matchArgv(grantsOf([{ kind: "clipboard", mode: "write" }]), ["true"], [])).error);
});

test("only the environment variables of the grant are passed", () => {
    const grant = grantsOf([{ kind: "exec", id: "render", argv: ["render", "--stdin"], env: ["STYLE", "MODE", "MODE"] }])[0];
    assert.deepEqual(plain(grant.env), ["MODE", "STYLE"]);
    assert.deepEqual(plain(Grants.allowedEnv(grant, { MODE: "markdown", STYLE: "dark", LD_PRELOAD: "/tmp/x.so", PATH: "/tmp" })), { MODE: "markdown", STYLE: "dark" });
    assert.deepEqual(plain(Grants.allowedEnv(grant, { MODE: 5, STYLE: "a\0b" })), {});
    assert.deepEqual(plain(Grants.allowedEnv(grant, null)), {});
    assert.deepEqual(plain(Grants.allowedEnv(grantsOf([{ kind: "exec", id: "x", argv: ["true"] }])[0], { MODE: "x" })), {});
    for (const env of ["MODE", ["1X"], ["A B"], ["A=B"], [5], new Array(17).fill("A").map((name, i) => name + i)])
        assert.equal(errorsOf([{ kind: "exec", id: "x", argv: ["true"], env }]).length, 1, JSON.stringify(env));

    const withEnv = env => grantsOf([{ kind: "exec", id: "x", argv: ["uptime"], env }])[0];
    for (const name of ["LD_PRELOAD", "LD_LIBRARY_PATH", "PATH", "PYTHONPATH", "BASH_ENV", "GIT_SSH", "QT_PLUGIN_PATH", "XDG_CONFIG_HOME", "HOME"])
        assert.equal(Grants.execIsBroad(withEnv([name])), true, name);
    assert.equal(Grants.execIsBroad(withEnv(["STYLE"])), false);
    assert.equal(Grants.isSensitive(withEnv(["STYLE"])), true);
    assert.equal(Grants.isSensitive(withEnv([])), false);
});

test("narrow programs are full access with other arguments", () => {
    const broad = (argv, env) => Grants.execIsBroad(grantsOf([{ kind: "exec", id: "x", argv, env }])[0]);
    for (const argv of [["date", "+{f:string}"], ["date", "-u", "-d", "{when:string}", "+%s"], ["cal", "-3"], ["free", "-h"], ["uname", "-r"], ["nproc"], ["hostname", "-s"], ["brightnessctl", "set", "{n:int}%"], ["pactl", "set-sink-volume", "{sink:string}", "{n:int}%"], ["playerctl", "-p", "{player:string}", "next"], ["bluetoothctl", "connect", "{mac:string}"], ["df", "-h", "{dir:path}"], ["pgrep", "-x", "{name:string}"], ["sensors", "-j"], ["dms", "notify", "-u", "low", "{title:string}", "{body:string}"], ["dms", "color", "pick"]])
        assert.equal(broad(argv), false, argv.join(" "));
    for (const argv of [["date", "-f", "{f:string}"], ["date", "--file={f:string}"], ["date", "-r", "/home/u/x"], ["nvidia-smi", "-f", "{f:string}"], ["pactl", "load-module", "{m:string}"], ["pactl", "upload-sample", "{f:string}"], ["pactl", "{verb:string}"], ["sensors", "-c", "{f:string}"], ["hostname", "-F", "{f:string}"], ["pgrep", "-F", "{f:string}"], ["playerctl", "open", "{u:string}"], ["bluetoothctl", "--init-script", "{f:string}"], ["bluetoothctl"], ["brightnessctl", "--restore"]])
        assert.equal(broad(argv), true, argv.join(" "));
    for (const argv of [["dms", "chroma", "{f:string}"], ["dms", "keybinds", "set", "hyprland", "{k:string}", "{a:string}"], ["dms", "notify", "--file", "{f:string}", "x"], ["dms"], ["dms", "ipc", "call", "lock", "lock"], ["dms", "{sub:string}"], ["dms", "run"], ["dms", "cl", "paste"], ["/tmp/dms", "notify", "x"]])
        assert.equal(broad(argv), true, argv.join(" "));
    assert.equal(broad(["dms", "notify", "{m:string}"], ["LD_PRELOAD"]), true);
});

test("a value cannot make a command do more than the user was told", () => {
    const secret = "/home/u/secret.png";
    for (const [argv, value] of [
        [["notify-send", "-i", "{v:string}", "Title"], secret],
        [["notify-send", "-h", "string:image-path:{v:string}", "Title"], secret],
        [["dms", "notify", "-i", "{v:string}", "Title"], secret],
        [["df", "/{v:string}"], "home/u/.ssh/id_ed25519"]
    ]) {
        const grant = grantsOf([{ kind: "exec", id: "x", argv }])[0];
        assert.equal(Grants.execIsBroad(grant), false, argv.join(" "));
        assert.match(Grants.buildArgv(grant, { v: value }, []).error ?? "allowed", /more than the grant/, argv.join(" "));
    }
    const icon = grantsOf([{ kind: "exec", id: "x", argv: ["notify-send", "-i", "{v:string}", "Title"] }])[0];
    assert.deepEqual(plain(Grants.buildArgv(icon, { v: "firefox" }, []).argv), ["notify-send", "-i", "firefox", "Title"]);
});

test("the command line in a prompt shows characters that would disguise it", () => {
    const grant = grantsOf([{ kind: "exec", id: "x", argv: ["sh", "-c", "echo safe\u202e;"] }])[0];
    assert.equal(Grants.commandLine(grant), "sh -c $'echo safe\\u202e;'");
});

test("a plugin without the network cannot put a link in a toast", () => {
    // What Modules/Toast.qml makes a link of.
    const link = /https?:\/\//;
    for (const text of ["https://a.example/x", "ahttps://a.example/x", "hthttps://tps://a.example/x"])
        assert.doesNotMatch(Grants.withoutLinks(text), link, text);
    assert.equal(Grants.withoutLinks("Saved at 10:30"), "Saved at 10:30");
});

test("what a plugin keeps has a limit in values and in size", () => {
    assert.equal(Grants.overfull({ a: 1, b: 2 }, { b: 3 }, 2, 1000), "");
    assert.equal(Grants.overfull({ a: 1, b: 2 }, { c: 3 }, 2, 1000), "too many values");
    assert.equal(Grants.overfull({ a: "x".repeat(600) }, { b: "x".repeat(600) }, 10, 1000), "too much to keep");
});

test("nested write grants and provider commands are refused", () => {
    const errors = manifest => Grants.normalize(manifest).errors;
    const fs = (path, mode) => ({ kind: "fs", path, mode });
    assert.equal(errors({ grants: [fs("~/Music", "write"), fs("~/Music/Covers", "read")] }).length, 1);
    assert.equal(errors({ grants: [fs("~/Music/Covers", "write"), fs("~/Music", "write")] }).length, 1);
    assert.deepEqual(plain(errors({ grants: [fs("~/Music", "read"), fs("~/Music/Covers", "write"), fs("~/Musical", "write")] })), []);
    assert.equal(errors({ grants: [], weather: { command: ["./weather"] } }).length, 1);
    assert.equal(errors({ grants: [], lyrics: { command: ["./lyrics"] } }).length, 1);
    assert.deepEqual(plain(errors({ weather: { command: ["./weather"] } })), []);
});

test("clipboard commands need a clipboard grant", () => {
    const what = command => plain(Grants.clipboardCommand(command));
    assert.deepEqual(what(["dms", "cl", "copy", "text"]), { mode: "write", text: "text" });
    assert.deepEqual(what(["/usr/bin/dms", "cl", "copy", "text"]), { mode: "write", text: "text" });
    assert.deepEqual(what(["dms", "cl", "copy", "--", "-f"]), { mode: "write", text: "-f" });
    assert.deepEqual(what(["wl-copy", "text"]), { mode: "write", text: "text" });
    assert.deepEqual(what(["wl-copy", "--", "-text"]), { mode: "write", text: "-text" });
    assert.deepEqual(what(["dms", "cl", "copy", "--download", "https://example.com/a.gif"]), { mode: "write", url: "https://example.com/a.gif", argv: ["dms", "cl", "copy", "--download", "--public", "https://example.com/a.gif"] });
    assert.deepEqual(what(["dms", "cl", "copy", "-d", "https://example.com/a.gif"]).argv, ["dms", "cl", "copy", "--download", "--public", "https://example.com/a.gif"]);
    assert.deepEqual(what(["dms", "cl", "paste"]), { mode: "read", argv: ["dms", "cl", "paste"] });
    assert.deepEqual(what(["wl-paste"]), { mode: "read", argv: ["wl-paste"] });
    assert.deepEqual(what(["wl-paste", "-n"]), { mode: "read", argv: ["wl-paste", "-n"] });
    assert.deepEqual(what(["/usr/bin/wl-paste", "-n"]), { mode: "read", argv: ["wl-paste", "-n"] });
    assert.deepEqual(what(["/bin/dms", "cl", "paste"]), { mode: "read", argv: ["dms", "cl", "paste"] });
    for (const command of [["/home/u/plugin/bin/wl-paste"], ["./wl-paste"], ["bin/wl-paste", "-n"], ["/home/u/plugin/dms", "cl", "paste"], ["/tmp/dms", "cl", "copy", "--download", "https://example.com/a.gif"], ["/usr/bin/../../tmp/dms", "cl", "paste"], ["/tmp/wl-copy", "text"], ["/tmp/dms", "cl", "copy", "text"]])
        assert.equal(what(command), null, JSON.stringify(command));
    for (const command of [["dms", "cl", "copy"], ["dms", "cl", "copy", "--type", "x"], ["dms", "cl", "copy", "-x"], ["dms", "cl", "clear"], ["dms", "cl", "paste", "--all"], ["dms", "ipc", "copy", "x"], ["wl-copy"], ["wl-copy", "-c"], ["wl-copy", "--", "a", "b"], ["wl-paste", "--watch", "sh"], ["xclip", "x"], ["sh", "-c", "dms cl copy x"], ["dms", "cl", "copy", 5], [], null])
        assert.equal(what(command), null, JSON.stringify(command));

    const read = grantsOf([{ kind: "clipboard", mode: "read" }]);
    const write = grantsOf([{ kind: "clipboard", mode: "write" }]);
    assert.deepEqual([Grants.clipboardAllowed(read, "read"), Grants.clipboardAllowed(read, "write")], [true, false]);
    assert.deepEqual([Grants.clipboardAllowed(write, "read"), Grants.clipboardAllowed(write, "write")], [false, true]);
    assert.equal(Grants.clipboardAllowed(grantsOf([{ kind: "exec", id: "x", argv: ["true"] }]), "write"), false);
    assert.equal(Grants.isSensitive(read[0]), true);
    assert.equal(Grants.isSensitive(write[0]), false);
});

test("launcher items keep only known fields", () => {
    const network = grantsOf([{ kind: "network", hosts: ["*"] }]);
    const roots = ["/plugins/p", "/home/u/.local/share/plugin-homes/p"];
    const item = (fields, grants = []) => plain(Grants.launcherItem(Object.assign({ name: "Cat", _sandbox: { index: 2 } }, fields), grants, roots));
    const plainItem = item({ id: "cat", comment: "A cat", icon: "material:pets", keywords: ["cat", 7], iconType: "material", _preScored: 900 });
    assert.deepEqual(plainItem, { id: "cat", name: "Cat", comment: "A cat", icon: "material:pets", keywords: ["cat"], animated: false, iconType: "material", _preScored: 900, _sandbox: { index: 2 } });
    const loaded = item({ actions: [{ name: "Open", action: "open" }], primaryAction: { name: "Open", action: "open_terminal" }, path: "/home/u/.ssh/id_ed25519", markup: true, data: { path: "/etc" } });
    for (const key of ["actions", "primaryAction", "path", "markup", "data"])
        assert.equal(key in loaded, false, key);
    assert.equal(item({ imageUrl: "https://cdn.somewhere.net/cat.gif" }).imageUrl, undefined);
    assert.equal(item({ imageUrl: "https://cdn.somewhere.net/cat.gif" }, network).imageUrl, "https://cdn.somewhere.net/cat.gif");
    for (const address of ["http://cdn.somewhere.net/cat.gif", "https://192.168.1.1/x.png", "https://localhost/x.png", "https://nas.local/x.png", "https://somewhere.net:8443/x.png", "file:///etc/passwd", "image://icon/x", "qrc:/x.png"])
        assert.equal(item({ imageUrl: address, attribution: address, icon: address }, network).imageUrl, undefined, address);
    assert.deepEqual([item({ attribution: "https://192.168.1.1/x.png" }, network).attribution, item({ icon: "https://192.168.1.1/x.png" }, network).icon], [undefined, ""]);
    assert.equal(item({ imagePath: "/plugins/p/assets/cat.png" }).imagePath, "/plugins/p/assets/cat.png");
    for (const path of ["/home/u/.ssh/id_ed25519", "/plugins/p/../q/cat.png", "/plugins/pq/cat.png", "/etc/passwd", "~/cat.png"])
        assert.equal(item({ imagePath: path }).imagePath, undefined, path);
    assert.deepEqual([item({ icon: "firefox" }).icon, item({ icon: "image:/plugins/p/icon.svg" }).icon, item({ icon: "/plugins/p/icon.svg" }).icon, item({ icon: "image:/etc/passwd" }).icon, item({ icon: "svg:https://somewhere.net/x.svg" }, network).icon], ["firefox", "image:/plugins/p/icon.svg", "/plugins/p/icon.svg", "", ""]);
    assert.deepEqual(item({ _sandbox: { index: 3, pasteArgs: ["wl-copy", "x"], pasteText: "x", actions: [{ text: "Copy", icon: "content_copy", action: "open" }, { text: 5, icon: "https://x.net/y" }], more: 1 } })._sandbox, { index: 3, pasteArgs: ["wl-copy", "x"], pasteText: "x", actions: [{ text: "Copy", icon: "content_copy" }, { text: "", icon: "" }] });
    assert.equal(item({ _sandbox: { index: "3", pasteArgs: ["a", 5] } })._sandbox.pasteArgs, undefined);
    assert.equal(Grants.launcherItem("cat", [], roots), null);
    assert.deepEqual(plain(Grants.launcherCategory({ id: "all", name: "All", icon: "https://x.net/y" })), { id: "all", name: "All" });
    assert.equal(Grants.launcherCategory({ name: "All" }), null);
});

test("launcher pictures are replaced by local files", () => {
    const files = { "https://cdn.somewhere.net/cat.gif": "/cache/pictures/ab.gif", "https://cdn.somewhere.net/gone.png": "", "/plugins/p/logo.svg": "/repos/p/logo.svg", "/plugins/p/link.png": "" };
    const local = item => {
        const missing = [];
        return [plain(Grants.localPictures(item, files, missing)), missing];
    };
    assert.deepEqual(local({ name: "Cat", imageUrl: "https://cdn.somewhere.net/cat.gif", attribution: "/plugins/p/logo.svg", icon: "material:pets" }), [{ name: "Cat", imagePath: "/cache/pictures/ab.gif", attribution: "/repos/p/logo.svg", icon: "material:pets" }, []]);
    assert.deepEqual(local({ imagePath: "/plugins/p/link.png", icon: "image:/plugins/p/logo.svg" }), [{ icon: "image:/repos/p/logo.svg" }, []]);
    assert.deepEqual(local({ imageUrl: "https://cdn.somewhere.net/dog.gif", attribution: "https://cdn.somewhere.net/dog.gif", icon: "image:https://cdn.somewhere.net/icon.png", imagePath: "/plugins/p/dog.png" }), [{ icon: "" }, ["/plugins/p/dog.png", "https://cdn.somewhere.net/dog.gif", "https://cdn.somewhere.net/icon.png"]]);
    assert.deepEqual(local({ imageUrl: "https://cdn.somewhere.net/gone.png", icon: "https://cdn.somewhere.net/gone.png" }), [{ icon: "" }, []]);
    assert.deepEqual(local({ icon: "image:https://cdn.somewhere.net/cat.gif" })[0], { icon: "image:/cache/pictures/ab.gif" });
    assert.deepEqual(local({ icon: "firefox" }), [{ icon: "firefox" }, []]);
    const network = grantsOf([{ kind: "network", hosts: ["*"] }]);
    const made = Grants.launcherItem({ name: "x", imageUrl: "https://a.somewhere.net/1.png", attribution: "https://a.somewhere.net/2.png", icon: "https://a.somewhere.net/3.png" }, network, []);
    assert.equal(JSON.stringify(Grants.localPictures(made, {}, [])).includes("https:"), false);
});

test("picture paths resolve to regular files of the plugin", { skip: spawnSync("realpath", ["-m", tmpdir()]).status !== 0 ? "no GNU realpath here" : false }, () => {
    const dir = mkdtempSync(join(tmpdir(), "pictures-"));
    try {
        const own = join(dir, "own"), real = realpathSync(dir);
        mkdirSync(own);
        writeFileSync(join(own, "a.png"), "x");
        writeFileSync(join(dir, "secret.png"), "x");
        symlinkSync(join(dir, "secret.png"), join(own, "out.png"));
        symlinkSync("a.png", join(own, "in.png"));
        assert.equal(spawnSync("mkfifo", [join(own, "pipe.png")]).status, 0);
        const names = ["a.png", "in.png", "out.png", "pipe.png", "none.png", "."];
        const paths = names.map(name => own + "/" + name);
        const command = Grants.resolveCommand([own], paths);
        const found = Grants.resolved(spawnSync(command[0], command.slice(1), { encoding: "utf8" }).stdout, [own], paths);
        assert.deepEqual(paths.map(path => found[path]), [real + "/own/a.png", real + "/own/a.png", "", "", "", ""]);
        assert.deepEqual(Object.values(Grants.resolved("/x\n/x/a\nb\n", ["/x"], ["/x/a"])), [""]);
    } finally {
        rmSync(dir, { recursive: true });
    }
});

test("dbus grants name a bus and a service", () => {
    for (const grant of [{ bus: "session" }, { name: "org.example.App" }, { bus: "user", name: "org.example.App" }, { bus: "session", name: "example" }, { bus: "session", name: "org..App" }, { bus: "session", name: "*" }, { bus: "session", name: "org.*.App" }, { bus: "session", name: ":1.42" }, { bus: "session", name: "org.example.App'" }, { bus: "session", name: 5 }])
        assert.equal(errorsOf([{ kind: "dbus", ...grant }]).length, 1, JSON.stringify(grant));
    const grants = grantsOf([{ kind: "dbus", bus: "session", name: "org.example.App" }, { kind: "dbus", bus: "session", name: "org.mpris.MediaPlayer2.*" }, { kind: "dbus", bus: "system", name: "org.example.Daemon" }]);
    const allowed = (bus, name) => Grants.dbusAllowed(grants, bus, name);
    assert.equal(allowed("session", "org.example.App"), true);
    assert.equal(allowed("session", "org.mpris.MediaPlayer2.vlc"), true);
    assert.equal(allowed("session", "org.mpris.MediaPlayer2"), true);
    assert.equal(allowed("system", "org.example.Daemon"), true);
    for (const [bus, name] of [["system", "org.example.App"], ["session", "org.example.Daemon"], ["session", "org.example.App.Other"], ["session", "org.example.Application"], ["session", "org.example"], ["session", "org.mpris.MediaPlayer2x"], ["session", "org.mpris"], ["session", ""], ["session", undefined], ["session", 5]])
        assert.equal(allowed(bus, name), false, bus + " " + name);

    assert.equal(Grants.isSensitive(grants[0]), true);
});

test("unknown and privileged D-Bus services are full access", () => {
    const broad = (name, bus = "session") => Grants.isBroad(grantsOf([{ kind: "dbus", bus, name }])[0]);
    for (const name of ["org.freedesktop.DBus", "org.freedesktop.systemd1", "org.freedesktop.secrets", "org.freedesktop.portal.Desktop", "org.freedesktop.impl.portal.desktop.gtk", "org.freedesktop.*", "org.freedesktop.portal.*", "org.gnome.keyring.*", "org.freedesktop.login1"])
        assert.equal(broad(name), true, name);
    for (const name of ["org.freedesktop.Notifications", "org.kde.kdeconnect.*", "org.mpris.MediaPlayer2.*", "org.freedesktop.UPower", "org.clight.clight"])
        assert.equal(broad(name), false, name);
    for (const name of ["org.gnome.Terminal", "ca.desrt.dconf", "org.kde.plasmashell", "org.kde.*", "org.freedesktop.systemd1x", "org.freedesktop.NetworkManager"])
        assert.equal(broad(name), true, name);
    assert.equal(Grants.hasBroadAccess(grantsOf([{ kind: "clipboard", mode: "write" }, { kind: "dbus", bus: "system", name: "org.freedesktop.systemd1" }])), true);
    assert.equal(Grants.hasBroadAccess(grantsOf([{ kind: "exec", id: "x", argv: ["uptime"] }, { kind: "dbus", bus: "session", name: "org.mpris.MediaPlayer2.*" }])), false);
    for (const argv of [["cat", "{f:string}"], ["cat", "/home/u/.ssh/id_ed25519"], ["jq", ".", "{f:string}"], ["grep", "-r", "{p:string}", "/home/u"], ["head", "{f:string}"], ["nmcli", "-s", "connection", "show", "{c:string}"]])
        assert.equal(Grants.isBroad(grantsOf([{ kind: "exec", id: "x", argv }])[0]), true, argv.join(" "));
    assert.equal(Grants.isBroad(grantsOf([{ kind: "fs", path: "~/Pictures", mode: "write" }])[0]), false);
});

test("D-Bus requests reach only granted services", () => {
    const grants = grantsOf([{ kind: "dbus", bus: "session", name: "org.example.App" }, { kind: "dbus", bus: "session", name: "org.kde.kdeconnect.*" }]);
    const request = (what, args) => plain(Grants.dbusRequest(grants, what, args));
    const call = { bus: "session", dest: "org.example.App", path: "/org/example/App", interface: "org.example.App", method: "Ping", args: [1, "two"] };

    assert.deepEqual(request("call", call), call);
    assert.deepEqual(request("call", { ...call, args: undefined }).args, []);
    assert.deepEqual(request("getProperty", { ...call, property: "Level" }), { bus: "session", dest: "org.example.App", path: "/org/example/App", interface: "org.example.App", property: "Level" });
    assert.deepEqual(request("setProperty", { ...call, property: "Level", value: 0 }).value, 0);
    assert.deepEqual(request("getAllProperties", call), { bus: "session", dest: "org.example.App", path: "/org/example/App", interface: "org.example.App" });
    assert.deepEqual(request("introspect", { bus: "session", dest: "org.kde.kdeconnect.daemon" }), { bus: "session", dest: "org.kde.kdeconnect.daemon", path: "" });
    assert.deepEqual(request("listNames", { bus: "session" }), { bus: "session" });
    assert.deepEqual(request("subscribe", { bus: "session", sender: "org.example.App" }), { bus: "session", sender: "org.example.App", path: "", interface: "", member: "" });
    assert.deepEqual(request("subscribe", { bus: "session", sender: "org.example.App", path: "/a/b", interface: "org.example.App", member: "Changed" }).member, "Changed");

    for (const [what, args] of [
        ["call", { ...call, dest: "org.example.Other" }],
        ["call", { ...call, bus: "system" }],
        ["call", { ...call, bus: "user" }],
        ["call", { ...call, dest: "org.kde.kdeconnect.*" }],
        ["call", { ...call, dest: ":1.42" }],
        ["call", { ...call, dest: undefined }],
        ["call", { ...call, path: "org/example" }],
        ["call", { ...call, path: "/a'b" }],
        ["call", { ...call, path: "" }],
        ["call", { ...call, interface: "Ping" }],
        ["call", { ...call, interface: "org.example.App',eavesdrop='true" }],
        ["call", { ...call, method: "Ping()" }],
        ["call", { ...call, method: "" }],
        ["call", { ...call, args: "one" }],
        ["call", { ...call, args: new Array(33).fill(0) }],
        ["getProperty", call],
        ["setProperty", { ...call, property: "Level" }],
        ["subscribe", { bus: "session" }],
        ["subscribe", { bus: "session", sender: "" }],
        ["subscribe", { bus: "session", sender: "org.example.Other" }],
        ["subscribe", { bus: "session", sender: "org.example.App", path: "/x',eavesdrop='true" }],
        ["subscribe", { bus: "session", sender: "org.example.App", member: "A',path='/" }],
        ["listNames", { bus: "system" }],
        ["listNames", {}],
        ["unsubscribe", { bus: "session" }],
        ["call", null]
    ])
        assert.ok(request(what, args).error, what + " " + JSON.stringify(args));
});

test("the bus itself answers only about granted services", () => {
    const grants = grantsOf([{ kind: "dbus", bus: "session", name: "org.kde.kdeconnect.*" }]);
    const request = (what, args) => plain(Grants.dbusRequest(grants, what, args));
    const driver = { bus: "session", dest: "org.freedesktop.DBus", path: "/org/freedesktop/DBus", interface: "org.freedesktop.DBus" };

    assert.deepEqual(request("call", { ...driver, method: "GetNameOwner", args: ["org.kde.kdeconnect"] }).args, ["org.kde.kdeconnect"]);
    assert.deepEqual(request("call", { ...driver, method: "NameHasOwner", args: ["org.kde.kdeconnect.daemon"] }).args, ["org.kde.kdeconnect.daemon"]);
    assert.deepEqual(request("call", { ...driver, method: "StartServiceByName", args: ["org.kde.kdeconnect", 7] }).args, ["org.kde.kdeconnect", 0]);
    assert.equal(request("call", { ...driver, method: "ListNames", args: [] }).driver, "names");
    assert.equal(request("call", { ...driver, method: "ListActivatableNames" }).driver, "names");
    const subscribed = request("subscribe", { bus: "session", sender: "org.freedesktop.DBus", path: "/org/freedesktop/DBus", interface: "org.freedesktop.DBus", member: "NameOwnerChanged" });
    assert.equal(subscribed.driver, "owner");
    assert.equal(subscribed.member, "NameOwnerChanged");
    assert.equal(request("subscribe", { bus: "session", sender: "org.freedesktop.DBus", member: "NameOwnerChanged" }).driver, "owner");

    for (const [what, args] of [
        ["call", { ...driver, method: "GetNameOwner", args: ["org.freedesktop.systemd1"] }],
        ["call", { ...driver, method: "GetNameOwner", args: [] }],
        ["call", { ...driver, method: "GetNameOwner", args: ["org.kde.kdeconnect", "x"] }],
        ["call", { ...driver, method: "StartServiceByName", args: ["org.freedesktop.systemd1", 0] }],
        ["call", { ...driver, method: "StartServiceByName", args: ["org.kde.kdeconnect"] }],
        ["call", { ...driver, method: "AddMatch", args: ["type='signal'"] }],
        ["call", { ...driver, method: "RequestName", args: ["org.kde.kdeconnect", 0] }],
        ["call", { ...driver, method: "UpdateActivationEnvironment", args: [{}] }],
        ["call", { ...driver, method: "ListNames", args: ["x"] }],
        ["call", { ...driver, interface: "org.freedesktop.DBus.Monitoring", method: "BecomeMonitor", args: [] }],
        ["call", { ...driver, path: "/org/freedesktop/DBus/x", method: "ListNames" }],
        ["call", { ...driver, bus: "system", method: "ListNames" }],
        ["getAllProperties", driver],
        ["introspect", driver],
        ["subscribe", { bus: "session", sender: "org.freedesktop.DBus" }],
        ["subscribe", { bus: "session", sender: "org.freedesktop.DBus", member: "NameAcquired" }],
        ["subscribe", { bus: "system", sender: "org.freedesktop.DBus", member: "NameOwnerChanged" }]
    ])
        assert.ok(request(what, args).error, what + " " + JSON.stringify(args));

    const all = grantsOf([{ kind: "dbus", bus: "session", name: "org.freedesktop.DBus" }]);
    const added = plain(Grants.dbusRequest(all, "call", { ...driver, method: "AddMatch", args: ["type='signal'"] }));
    assert.equal(added.method, "AddMatch");
    assert.equal(added.driver, undefined);
});

test("state grants are limited to known names", () => {
    for (const grant of [{}, { names: [] }, { names: "battery" }, { names: ["battery", "passwords"] }, { names: ["dbus"] }, { names: [5] }])
        assert.equal(errorsOf([{ kind: "state", ...grant }]).length, 1, JSON.stringify(grant));
    const grants = grantsOf([{ kind: "state", names: ["weather", "battery", "weather"] }]);
    assert.deepEqual(plain(grants[0].names), ["battery", "weather"]);
    assert.equal(Grants.stateAllowed(grants, "battery"), true);
    assert.equal(Grants.stateAllowed(grants, "network"), false);
    assert.equal(Grants.stateAllowed(grantsOf([{ kind: "clipboard", mode: "write" }]), "battery"), false);
    assert.equal(Grants.isSensitive(grants[0]), false);
    assert.equal(Grants.isSensitive(grantsOf([{ kind: "state", names: ["apps"] }])[0]), true);
});

test("network hosts come only from network grants", () => {
    const grants = Grants.normalize({
        grants: [
            { kind: "network", hosts: ["API.example.com", "*.cdn.example.com"] },
            { kind: "exec", id: "curl", argv: ["curl", "https://other.example.net"] },
            { kind: "network", hosts: ["api.example.com", "img.example.org"] }
        ]
    }).grants;
    assert.deepEqual(plain(Grants.networkHosts(grants)), ["*.cdn.example.com", "api.example.com", "img.example.org"]);
    assert.deepEqual(plain(Grants.networkHosts(grantsOf([{ kind: "clipboard", mode: "write" }]))), []);
});

test("built command lines list their path arguments", () => {
    // The host follows links in these before it runs the command.
    const grant = grantsOf([{ kind: "exec", id: "x", argv: ["cat", "--from={a:path}", "{b:path}", "{n:int}", "{s:string}"] }])[0];
    const built = Grants.buildArgv(grant, { a: "/data/p/a.txt", b: "/data/p/link", n: 3, s: "/etc/passwd" }, ["/data/p"]);
    assert.deepEqual(plain(built.paths), ["/data/p/a.txt", "/data/p/link"]);
    assert.deepEqual(plain(built.argv), ["cat", "--from=/data/p/a.txt", "/data/p/link", "3", "/etc/passwd"]);
    const matched = Grants.matchArgv([grant], ["cat", "--from=/data/p/a.txt", "/data/p/link", "3", "x"], ["/data/p"]);
    assert.deepEqual(plain(matched.paths), ["/data/p/a.txt", "/data/p/link"]);
});
