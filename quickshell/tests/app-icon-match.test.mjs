import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const AppIconMatch = loadScript(new URL("../Common/AppIconMatch.js", import.meta.url));

const vscode = { id: "com.microsoft.VSCode", startupClass: "com.microsoft.VSCode", icon: "vscode", command: ["/usr/share/code/code"] };
const urlHandler = { id: "com.microsoft.VSCode.UrlHandler", startupClass: "", icon: "vscode", command: ["/usr/share/code/code", "--open-url"] };
const chrome = { id: "google-chrome", startupClass: "", icon: "google-chrome", command: ["/usr/bin/google-chrome-stable", "--enable-features=VaapiVideoDecodeLinuxGL"] };
const distrobox = { id: "fedora-distrobox", startupClass: "", icon: "terminal-distrobox-icon", command: ["/usr/bin/distrobox-enter", "fedora", "--", "codeium"] };
const entries = [chrome, distrobox, vscode, urlHandler];

test("a window app ID finds its entry by Exec program, class or ID, never by substring", () => {
    assert.equal(AppIconMatch.entryIcon("code", entries), "vscode");
    assert.equal(AppIconMatch.entryIcon("Code", entries), "vscode");
    assert.equal(AppIconMatch.entryIcon("com.microsoft.vscode", entries), "vscode");
    assert.equal(AppIconMatch.entryIcon("vscode", entries), "vscode");
    assert.equal(AppIconMatch.entryIcon("code", [chrome, distrobox]), "");
    assert.equal(AppIconMatch.entryIcon("chrome", entries), "");
    assert.equal(AppIconMatch.entryIcon("", entries), "");
});

test("a program several apps share names none of them", () => {
    const a = { id: "org.example.A", icon: "a", command: ["flatpak", "run", "org.example.A"] };
    const b = { id: "org.example.B", icon: "b", command: ["flatpak", "run", "org.example.B"] };
    assert.equal(AppIconMatch.entryIcon("flatpak", [a, b]), "");
    assert.equal(AppIconMatch.entryIcon("a", [a, b]), "a");
});

test("env and its assignments are looked through", () => {
    assert.equal(AppIconMatch.programName(["env", "GDK_BACKEND=x11", "-u", "X", "/opt/foo/foo-bin", "--x"]), "foo-bin");
    assert.equal(AppIconMatch.programName(["/usr/bin/env", "A=1", "/opt/foo/foo-bin"]), "foo-bin");
    const foo = { id: "foo-app", icon: "foo", command: ["env", "A=1", "/opt/foo/foo-bin"] };
    assert.equal(AppIconMatch.entryIcon("foo-bin", [foo]), "foo");
    assert.equal(AppIconMatch.entryIcon("foo", [{ ...foo, command: ["/opt/foo/foo"] }]), "foo");
    assert.equal(AppIconMatch.entryIcon("foo-bin", [{ ...foo, command: ["/opt/foo/foo"] }]), "foo");
});

test("launchers and commands opening a document cannot claim their Exec program", () => {
    for (const launcher of ["flatpak", "sh", "python3", "java", "electron", "wine", "steam", "distrobox-enter"]) {
        const entry = { id: "org.example.App", icon: "app", command: [launcher] };
        assert.equal(AppIconMatch.entryIcon(launcher, [entry]), "");
    }
    for (const arg of ["file.txt", "https://example.org", "--app-id=example", "--app=https://example.org"])
        assert.equal(AppIconMatch.programName(["browser", arg]), "");
    assert.equal(AppIconMatch.programName(["editor", "%F"]), "editor");
    assert.equal(AppIconMatch.programName(["env", "-S", "foo --x"]), "");
    assert.equal(AppIconMatch.programName(["nohup", "a=b", "foo"]), "");
});

test("exact names win over the suffix fallback and iconless entries count as claims", () => {
    const foo = { id: "org.example.First", icon: "foo", command: ["foo"] };
    const bin = { id: "org.example.Second", icon: "bin", command: ["foo-bin"] };
    const iconless = { ...bin, icon: "" };
    assert.equal(AppIconMatch.entryIcon("foo-bin", [foo, bin]), "bin");
    assert.equal(AppIconMatch.entryIcon("foo-bin", [foo]), "foo");
    assert.equal(AppIconMatch.entryIcon("foo-bin", [foo, iconless]), "");
    assert.equal(AppIconMatch.entryIcon("foo-bin", [bin, iconless]), "");
    assert.equal(AppIconMatch.entryIcon("foo-bin", [iconless, bin]), "");
});

test("a generic ID suffix alone cannot claim a window", () => {
    for (const tail of ["Client", "App", "Desktop", "Browser", "Studio", "Launcher"]) {
        const id = "org.example." + tail;
        const entry = { id, icon: "example" };
        assert.equal(AppIconMatch.entryIcon(tail, [entry]), "");
        assert.equal(AppIconMatch.entryIcon(id, [entry]), "example");
        assert.equal(AppIconMatch.entryIcon(tail, [{ ...entry, startupClass: tail }]), "example");
    }
    assert.equal(AppIconMatch.entryIcon("vscode", [vscode]), "vscode");
});
