.pragma library

// A passive scan must not start at lock time (#3775): return activity after
// stillness arms the primary stack or the dedicated dankshell-face context.
function activityAllowed(state) {
    if (!state.lockSecured || state.faceActive || state.unlockInProgress || state.u2fPending)
        return false;
    if (!state.faceAuthDetected && !state.faceServiceAvailable)
        return false;
    // in primary-stack mode a failed scan can leave passwd idle at an unanswered prompt
    if (state.passwdActive && (state.faceServiceAvailable || !state.awaitingUserInput || state.authAnswered || state.buffer))
        return false;
    const gap = state.lastActivityAt > 0 ? state.now - state.lastActivityAt : state.activityReturnMs;
    if (state.now - state.lockSecuredAt < state.activityReturnMs || gap < state.activityReturnMs)
        return false;
    return state.activityAttempts < state.maxAttempts;
}

// Bounded wake re-probe schedule for fingerprint readers that re-enumerate after
// suspend, lid-open, or monitor wake. Returns the next delay in ms, or 0 to stop.
function fprintAvailabilityRetryDelay(state) {
    if (!state.fprintWanted || state.wakePaused || state.lockFingerprintReady)
        return 0;
    if (state.customPamDisabled && !state.fprintConfigLoaded)
        return 0;
    if (state.requireWakeWindow && !(state.lastWakeAt > 0 && state.now - state.lastWakeAt < state.wakeRecheckWindowMs))
        return 0;
    const schedule = state.schedule;
    if (!schedule || state.attempt < 0 || state.attempt >= schedule.length)
        return 0;
    return schedule[state.attempt];
}
