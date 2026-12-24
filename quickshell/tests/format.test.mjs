import assert from "node:assert/strict";
import test from "node:test";
import vm from "node:vm";
import { loadScript } from "./qml-script.mjs";

const format = loadScript(new URL("../Common/Format.js", import.meta.url));

// QML's JS engine provides QString-style String.prototype.arg(); the plain vm
// realm does not. Install a minimal equivalent (replace the lowest-numbered
// %n per call) so format helpers behave as they do in the shell.
vm.runInContext("String.prototype.arg = function() { let out = this.toString(); for (let i = 0; i < arguments.length; i++) out = out.replace(/%(\\d+)/, String(arguments[i])); return out; }", format);

const HOUR_MS = 60 * 60 * 1000;

test("formatRemaining returns zeroText at or below zero", () => {
    assert.equal(format.formatRemaining(-5, "Off", "%1 min", "%1 h", "%1 h %2 m"), "Off");
});

test("formatRemaining formats minutes below an hour, rounding up", () => {
    assert.equal(format.formatRemaining(30 * 1000, "", "%1 min", "%1 h", "%1 h %2 m"), "1 min");
});

test("formatRemaining formats whole hours without minutes", () => {
    assert.equal(format.formatRemaining(2 * HOUR_MS, "", "%1 min", "%1 h", "%1 h %2 m"), "2 h");
});

test("formatRemaining rounds 59m59s up to one hour, not 60 min", () => {
    assert.equal(format.formatRemaining(59 * 60 * 1000 + 59000, "", "%1 min", "%1 h", "%1 h %2 m"), "1 h");
});

test("formatRemaining formats hours and minutes together", () => {
    assert.equal(format.formatRemaining(2 * HOUR_MS + 5 * 60 * 1000, "", "%1 min", "%1 h", "%1 h %2 m"), "2 h 5 m");
});

test("textMarkup drops everything that could load a resource", () => {
    const { textMarkup } = format;
    assert.equal(textMarkup('<p>Plain <b>bold</b> &amp; <a href="https://somewhere.net/?a=1&amp;b=2">link</a></p>', true), '<p>Plain <b>bold</b> &amp; <a href="https://somewhere.net/?a=1&amp;b=2">link</a></p>');
    assert.equal(textMarkup('<span style="color:#ff0000; font-weight: bold">x</span><font color=red>y</font><br/>', true), '<span style="color:#ff0000;font-weight:bold">x</span><font color="red">y</font><br>');
    assert.equal(textMarkup("1 < 2 && 3 > 2", true), "1 &lt; 2 && 3 > 2");
    assert.equal(textMarkup('<a href="https://x.net/">x</a>', false), "x");
    const address = "https://x.net/?d=secret";
    for (const markup of [`<img src="${address}">`, `<IMG SRC=${address}>`, `< img src='${address}'>`, `<img src='${address}'`, `<im<img>g src="${address}">`, `<<img>img src="${address}">`, `<p><img\nsrc="${address}"></p>`, `<link rel="stylesheet" href="${address}">`, `<style>body { background: url(${address}) }</style>`, `<style>p { background: url(${address}) }`, `<table background="${address}"><tr><td>x</td></tr></table>`, `<table title=">" background="${address}">`, `<div title=">" style="background-image: url(${address})">x</div>`, `<div style="&#98;ackground-image: &#117;rl(${address})">x</div>`, `<p style="background-image: url('${address}')">x</p>`, `<body background = ${address}>`, `<!--><img src="${address}">-->`, `<b style='color:red" background="${address}'>x</b>`, `<li style="list-style-image:url(${address})">x</li>`]) {
        const out = textMarkup(markup, true);
        // Without its harmless tags there is no "<" left, closed or not.
        assert.doesNotMatch(out.replace(/<\/?(p|b|table|tr|td|div|li)>|<b style="color:red">/g, ""), /</, markup + " -> " + out);
    }
    for (const href of ["file:///etc/passwd", "javascript:x", "ssh://x", "/etc/passwd", " https://x.net/"])
        assert.equal(textMarkup(`<a href="${href}">x</a>`, true), "<a>x</a>", href);
});
