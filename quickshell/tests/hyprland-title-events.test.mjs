import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import test from 'node:test';

const source = readFileSync(new URL('../Services/CompositorService.qml', import.meta.url), 'utf8');

// what the events after `before` make the shell do
function effects(before, ...events) {
    const done = { reloads: 0, sorts: 0, signals: 0 };
    const context = vm.createContext({
        _hyprlandActiveAddress: '',
        _hyprlandActiveRetitled: false,
        Hyprland: { refreshToplevels() { done.reloads++; }, refreshMonitors() {} },
        scheduleSort() { done.sorts++; },
        workspaceStateChanged() { done.signals++; }
    });
    context.root = context;
    const handler = source.match(/ {8}function onRawEvent\(event\) \{[^]*?\n {8}\}/);
    assert.ok(handler, 'onRawEvent exists');
    vm.runInContext(handler[0], context);
    const send = ([name, data]) => context.onRawEvent({ name, data });
    before.forEach(send);
    Object.assign(done, { reloads: 0, sorts: 0, signals: 0 });
    events.forEach(send);
    return done;
}

const titled = (address, title) => [['windowtitle', address], ['windowtitlev2', `${address},${title}`]];
const focused = (address, title) => [['activewindow', `kitty,${title}`], ['activewindowv2', address]];
const unfocused = [['activewindow', ','], ['activewindowv2', '']];
const nothing = { reloads: 0, sorts: 0, signals: 0 };

function assertFocusChange(before, ...events) {
    const done = effects(before, ...events);
    for (const effect in done)
        assert.ok(done[effect] > 0, effect);
}

test('a new title of the focused window does nothing', () => {
    const before = focused('a1', 'make');
    assert.deepEqual(effects(before, ...titled('a1', 'make, 10%'), ...focused('a1', 'make, 10%'), ...titled('a1', ''), ...focused('a1', '')), nothing);
});

test('a focus change after a new title still counts', () => {
    assertFocusChange(focused('a1', 'vim'), ...titled('b2', 'done'), ...focused('b2', 'done'));
    assertFocusChange(focused('a1', 'vim'), ...titled('a1', 'done'), ...focused('a1', 'done'), ...focused('b2', 'mail'));
    assertFocusChange([...focused('a1', 'vim'), ...titled('a1', 'done')], ...focused('b2', 'mail'));
    assertFocusChange([...focused('a1', 'vim'), ...unfocused], ...titled('a1', 'done'), ...focused('a1', 'done'));
});

test('the focused window announced again without a new title still counts', () => {
    // Hyprland does this when a drag with the mouse ends, after the last move
    assertFocusChange([...focused('a1', 'vim'), ...titled('a1', 'make'), ...focused('a1', 'make')], ...focused('a1', 'make'));
});
