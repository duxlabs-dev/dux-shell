.pragma library

// How each bar widget comes and goes. The bar springs two values per widget, like the rest of the shell's spatial
// motion: presence (how much of it is on the bar) and, for a widget the bar sizes, its length. Widgets only report
// targets; nothing here reads what was drawn.

// A value this close to its goal and this slow has arrived.
const presenceEpsilon = 0.001;
const lengthEpsilon = 0.05;

// One spring step from (value, velocity) towards goal. coefficients: SpringSolver.frameCoefficients for the step,
// or null to arrive at once.
function spring(value, velocity, goal, coefficients, epsilon) {
    if (!coefficients)
        return [goal, 0];
    const displacement = value - goal;
    const next = goal + coefficients[0] * displacement + coefficients[1] * velocity;
    const nextVelocity = coefficients[2] * displacement + coefficients[3] * velocity;
    if (Math.abs(next - goal) <= epsilon && Math.abs(nextVelocity) <= epsilon)
        return [goal, 0];
    return [next, nextVelocity];
}

// target: { wanted, length, instant }. instant: the widget animates its own length, so the bar follows it as is.
function advance(state, target, coefficients) {
    const goal = target.wanted ? 1 : 0;
    if (!state)
        return {
            presence: goal,
            presenceVelocity: 0,
            length: target.length,
            velocity: 0
        };
    // Gone once it reaches nothing: past that the spring's overshoot would bring it back for a frame.
    const [sprung, sprungVelocity] = spring(state.presence, state.presenceVelocity, goal, coefficients, presenceEpsilon);
    const [presence, presenceVelocity] = goal === 0 && sprung <= 0 ? [0, 0] : [sprung, sprungVelocity];
    // A widget with nothing on the bar takes its new length at once.
    const [length, velocity] = target.instant || state.presence <= 0 || state.length <= 0 ? [target.length, 0] : spring(state.length, state.velocity, target.length, coefficients, lengthEpsilon);
    return {
        presence,
        presenceVelocity,
        length,
        velocity
    };
}

function presence(state) {
    return state ? Math.max(0, Math.min(1, state.presence)) : 0;
}

function length(state) {
    return state ? Math.max(0, state.length) : 0;
}

function settled(state, target) {
    return !!state && state.presence === (target.wanted ? 1 : 0) && state.presenceVelocity === 0 && state.velocity === 0 && state.length === target.length;
}

// What of a widget shows on the bar. A widget the bar sizes narrows to its minimum before it slides behind a
// neighbour; past the revealed length it is clipped. given is the length the widget draws at, 0 for its own.
function reveal(state, sized, minimum) {
    const shown = presence(state);
    const full = length(state);
    const revealed = full * shown;
    return {
        presence: shown,
        revealed,
        given: !sized || shown <= 0 ? 0 : shown < 1 ? Math.max(Math.min(minimum, full), revealed) : full,
        sliding: shown < 1
    };
}
