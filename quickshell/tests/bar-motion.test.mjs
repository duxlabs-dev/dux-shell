import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const motion = loadScript(new URL("../Modules/DBar/BarMotion.js", import.meta.url));
const springMath = loadScript(new URL("../../dux-qml-common/DCommon/Common/SpringMath.js", import.meta.url));
// The shell's defaultSpatial spring.
const coefficients = dt => springMath.coefficients(380, 2 * 0.8 * Math.sqrt(380), 1, dt / 1000);

function step(state, target, dt) {
    return motion.advance(state, target, coefficients(dt));
}

function run(state, target, ms, frame = 16) {
    let current = state;
    for (let t = 0; t < ms; t += frame)
        current = step(current, target, Math.min(frame, ms - t));
    return current;
}

test("a widget's first report takes effect without animating", () => {
    const state = step(null, { wanted: true, length: 120 }, 0);
    assert.equal(motion.presence(state), 1);
    assert.equal(motion.length(state), 120);
    assert.equal(motion.settled(state, { wanted: true, length: 120 }), true);
});

test("a widget slides in and out and settles", () => {
    const hidden = step(null, { wanted: false, length: 80 }, 0);
    const showing = run(hidden, { wanted: true, length: 80 }, 100);
    assert.ok(motion.presence(showing) > 0 && motion.presence(showing) < 1);
    const shown = run(showing, { wanted: true, length: 80 }, 3000);
    assert.equal(motion.settled(shown, { wanted: true, length: 80 }), true);
    const gone = run(shown, { wanted: false, length: 80 }, 3000);
    assert.equal(motion.presence(gone), 0);
    assert.equal(motion.settled(gone, { wanted: false, length: 80 }), true);
});

test("a hiding widget never comes back once gone", () => {
    const shown = step(null, { wanted: true, length: 80 }, 0);
    let state = shown;
    let gone = false;
    for (let t = 0; t < 3000; t += 16) {
        state = step(state, { wanted: false, length: 80 }, 16);
        if (gone)
            assert.equal(motion.presence(state), 0, `back at ${t}ms`);
        gone = gone || motion.presence(state) === 0;
    }
    assert.ok(gone);
});

test("a widget turned back mid-slide carries on smoothly", () => {
    const shown = step(null, { wanted: true, length: 80 }, 0);
    const leaving = run(shown, { wanted: false, length: 80 }, 80);
    const before = motion.presence(leaving);
    // Still leaving on the next frame: the spring keeps its speed rather than reversing at once.
    assert.ok(motion.presence(step(leaving, { wanted: true, length: 80 }, 16)) < before);
    assert.equal(motion.presence(run(leaving, { wanted: true, length: 80 }, 3000)), 1);
});

test("a widget joining from nothing takes its length at once and only slides", () => {
    const hidden = step(null, { wanted: false, length: 0 }, 0);
    const joining = run(hidden, { wanted: true, length: 200 }, 100);
    assert.equal(motion.length(joining), 200);
    assert.ok(motion.presence(joining) > 0 && motion.presence(joining) < 1);
});

test("a bar-sized widget narrows to its minimum before sliding behind its neighbour", () => {
    const shown = step(null, { wanted: true, length: 200 }, 0);
    let early = null;
    let late = null;
    let state = shown;
    for (let t = 0; t < 3000 && !late; t += 16) {
        state = step(state, { wanted: false, length: 200 }, 16);
        const shown = motion.reveal(state, true, 80);
        if (!early && shown.revealed > 80 && shown.revealed < 200)
            early = shown;
        if (shown.revealed > 0 && shown.revealed < 80)
            late = shown;
    }
    assert.equal(early.given, early.revealed);
    assert.equal(late.given, 80);
    assert.equal(motion.reveal(shown, false, 80).given, 0);
});

test("a leaving widget's length follows what it draws", () => {
    const shown = step(null, { wanted: true, length: 150 }, 0);
    const leaving = run(shown, { wanted: false, length: 40 }, 100);
    assert.ok(motion.length(leaving) < 150 && motion.length(leaving) > 40);
    assert.ok(motion.presence(leaving) > 0);
});

test("a length retargeted mid-animation carries on smoothly from where it is", () => {
    const shown = step(null, { wanted: true, length: 100 }, 0);
    const growing = run(shown, { wanted: true, length: 200 }, 80);
    const before = motion.length(growing);
    const turned = step(growing, { wanted: true, length: 50 }, 0);
    assert.ok(Math.abs(motion.length(turned) - before) < 1e-9);
    assert.ok(motion.length(step(turned, { wanted: true, length: 50 }, 16)) > before);
    const done = run(turned, { wanted: true, length: 50 }, 3000);
    assert.equal(motion.length(done), 50);
    assert.equal(motion.settled(done, { wanted: true, length: 50 }), true);
});

test("without a spring, as with motion off, everything arrives at once", () => {
    const shown = motion.advance(null, { wanted: true, length: 100 }, null);
    const next = motion.advance(shown, { wanted: true, length: 180 }, null);
    assert.equal(motion.length(next), 180);
    const gone = motion.advance(next, { wanted: false, length: 180 }, null);
    assert.equal(motion.presence(gone), 0);
});

test("a widget that animates its own length is followed exactly", () => {
    const shown = step(null, { wanted: true, length: 100, instant: true }, 0);
    const next = step(shown, { wanted: true, length: 137, instant: true }, 16);
    assert.equal(motion.length(next), 137);
    assert.equal(motion.settled(next, { wanted: true, length: 137, instant: true }), true);
});
