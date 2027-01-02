import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const activity = vm.createContext({});
vm.runInContext(readFileSync(new URL("../Common/LockActivity.js", import.meta.url), "utf8").replace(/^\.pragma.*$/m, ""), activity);

const base = () => ({
    now: 100000,
    lastActivityAt: 0,
    lockSecured: true,
    lockSecuredAt: 90000,
    activityReturnMs: 2000,
    activityAttempts: 0,
    maxAttempts: 3,
    passwdActive: false,
    awaitingUserInput: false,
    authAnswered: false,
    buffer: "",
    faceActive: false,
    unlockInProgress: false,
    u2fPending: false,
    faceAuthDetected: true,
    faceServiceAvailable: false
});

test("activityAllowed requires a provider, stillness after lock and attempt budget", () => {
    assert.equal(activity.activityAllowed(base()), true, "primary-stack face provider armed after stillness");
    assert.equal(activity.activityAllowed({ ...base(), faceAuthDetected: false, faceServiceAvailable: true }), true, "dedicated service armed");
    assert.equal(activity.activityAllowed({ ...base(), faceAuthDetected: false, faceServiceAvailable: false }), false, "no provider");
    assert.equal(activity.activityAllowed({ ...base(), lockSecuredAt: 99000 }), false, "less than the return window since lock");
    assert.equal(activity.activityAllowed({ ...base(), lastActivityAt: 99000 }), false, "stillness gap shorter than the return window");
    assert.equal(activity.activityAllowed({ ...base(), activityAttempts: 3 }), false, "attempt cap reached");
});

test("activityAllowed does not race active contexts, unlock or a pending second factor", () => {
    for (const field of ["lockSecured", "faceActive", "unlockInProgress", "u2fPending"])
        assert.equal(activity.activityAllowed({ ...base(), [field]: field === "lockSecured" ? false : true }), false, field);
});

test("activityAllowed retries a primary-stack prompt only while it is unanswered and empty", () => {
    const prompt = { ...base(), passwdActive: true, awaitingUserInput: true };
    assert.equal(activity.activityAllowed(prompt), true, "idle prompt with an empty buffer can restart the scan");
    assert.equal(activity.activityAllowed({ ...prompt, buffer: "secret" }), false, "typed password is preserved");
    assert.equal(activity.activityAllowed({ ...prompt, authAnswered: true }), false, "verification phase is not restarted");
    assert.equal(activity.activityAllowed({ ...prompt, awaitingUserInput: false }), false, "running scan is not restarted");
    assert.equal(activity.activityAllowed({ ...prompt, passwdActive: false }), true, "dedicated mode has no primary scan");
    assert.equal(activity.activityAllowed({ ...base(), faceAuthDetected: false, faceServiceAvailable: true, passwdActive: true, awaitingUserInput: true }), false, "dedicated mode never restarts a live password prompt");
});

test("fprintAvailabilityRetryDelay schedules bounded wake re-probes and stops when ready, paused, or outside wake window", () => {
    const state = (extra = {}) => ({
        fprintWanted: true,
        wakePaused: false,
        lockFingerprintReady: false,
        customPamDisabled: false,
        fprintConfigLoaded: false,
        requireWakeWindow: false,
        now: 10000,
        lastWakeAt: 9000,
        wakeRecheckWindowMs: 5000,
        attempt: 0,
        schedule: [400, 1400, 2600],
        ...extra
    });

    assert.equal(activity.fprintAvailabilityRetryDelay(state({ attempt: 0 })), 400);
    assert.equal(activity.fprintAvailabilityRetryDelay(state({ attempt: 1 })), 1400);
    assert.equal(activity.fprintAvailabilityRetryDelay(state({ attempt: 2 })), 2600);
    assert.equal(activity.fprintAvailabilityRetryDelay(state({ attempt: 3 })), 0, "stops after schedule is exhausted");

    assert.equal(activity.fprintAvailabilityRetryDelay(state({ requireWakeWindow: true, now: 12000, lastWakeAt: 9000 })), 400, "retries a reader drop within the wake window");
    assert.equal(activity.fprintAvailabilityRetryDelay(state({ requireWakeWindow: true, lastWakeAt: 0 })), 0, "unplugged reader without wake does not poll");
    assert.equal(activity.fprintAvailabilityRetryDelay(state({ requireWakeWindow: true, now: 15000, lastWakeAt: 9000 })), 0, "drop outside wake window does not poll");

    assert.equal(activity.fprintAvailabilityRetryDelay(state({ lockFingerprintReady: true })), 0);
    assert.equal(activity.fprintAvailabilityRetryDelay(state({ wakePaused: true })), 0);
    assert.equal(activity.fprintAvailabilityRetryDelay(state({ fprintWanted: false })), 0);
    assert.equal(activity.fprintAvailabilityRetryDelay(state({ customPamDisabled: true, fprintConfigLoaded: false })), 0);
    assert.equal(activity.fprintAvailabilityRetryDelay(state({ customPamDisabled: true, fprintConfigLoaded: true })), 400);
});
