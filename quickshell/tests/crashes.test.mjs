import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const crashes = loadScript(new URL("../Common/Crashes.js", import.meta.url));

test("program names survive Nix wrappers, replaced binaries and a missing exe", () => {
    assert.equal(crashes.programName({ exe: "/nix/store/x/bin/.niri-wrapped", comm: "niri" }), "niri");
    assert.equal(crashes.programName({ exe: "/usr/bin/dms (deleted)", comm: "dms" }), "dms");
    assert.equal(crashes.programName({ comm: "sway" }), "sway");
});

test("an interpreter crash is named after its script, and cannot be muted without one", () => {
    const python = { exe: "/usr/bin/python3.14", comm: "python3", interpreter: true };
    assert.equal(crashes.programName({ ...python, script: "bottles" }), "bottles");
    assert.equal(crashes.canMute({ ...python, script: "bottles" }), true);
    assert.equal(crashes.canMute(python), false);
    assert.equal(crashes.canMute({ exe: "/usr/bin/kitty", comm: "kitty" }), true);
});

test("only an entry that starts the crashed binary matches", () => {
    assert.equal(crashes.startsProgram(["/usr/bin/discord", "--x"], "Discord"), true);
    assert.equal(crashes.startsProgram(["flatpak", "run", "com.discordapp.Discord"], "Discord"), false);
    assert.equal(crashes.startsProgram(undefined, "Discord"), false);
});

test("an entry named differently is found by its command, unless that is ambiguous", () => {
    const mixer = { id: "org.pulseaudio.pavucontrol", command: ["pavucontrol", "--tab=3"] };
    const script = { id: "tray", command: ["/usr/bin/python3", "/usr/lib/tray.py"] };
    assert.equal(crashes.entryStarting([script, mixer], "pavucontrol"), mixer);
    assert.equal(crashes.entryStarting([mixer, { command: ["pavucontrol"] }], "pavucontrol"), null);
    assert.equal(crashes.entryStarting([script, mixer], "python3"), null);
});

test("the short trace is the top of the crashed thread", () => {
    const report = [
        "       Message: Process 1 (sh) of user 1000 dumped core.",
        "                ",
        "                Stack trace of thread 1:",
        "                #0  0x00007fc5fa83e8fb kill (libc.so.6 + 0x3e8fb)",
        "                #1  0x0000557438625b11 n/a (bash + 0xc2b11)",
        "                ",
        "                Stack trace of thread 2:",
        "                #0  0x00007fc5fa83e8fb poll (libc.so.6 + 0x1)"
    ].join("\n");
    assert.equal(crashes.shortTrace(report, 5), "#0 kill (libc.so.6 + 0x3e8fb)\n#1 n/a (bash + 0xc2b11)");
    assert.equal(crashes.shortTrace(report, 1), "#0 kill (libc.so.6 + 0x3e8fb)");
    assert.equal(crashes.shortTrace("Message: no trace", 5), "");
});

test("symbols fill in frames and keep the module offsets", () => {
    const report = [
        "                #0  0x01 n/a (kitty + 0x10)",
        "                #1  0x02 ns::run(int) (libc.so.6 + 0x20)",
        "                #2  0x03 n/a (libc.so.6 + 0x30)",
        "                #3  0x04 n/a (/usr/lib/libfoo.so (deleted) + 0x40)"
    ].join("\n");
    const frames = { "0x01": { name: "main_loop", source: "kitty/glfw.c:3:5" }, "0x02": {}, "0x04": { name: "draw" } };
    assert.equal(crashes.addSymbols(report, frames), [
        "                #0  0x01 main_loop (kitty + 0x10) kitty/glfw.c:3:5",
        "                #1  0x02 ns::run(int) (libc.so.6 + 0x20)",
        "                #2  0x03 n/a (libc.so.6 + 0x30)",
        "                #3  0x04 draw (/usr/lib/libfoo.so (deleted) + 0x40)"
    ].join("\n"));
});
