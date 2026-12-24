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
