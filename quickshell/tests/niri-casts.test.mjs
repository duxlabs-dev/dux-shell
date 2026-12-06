import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import test from 'node:test';

const source = readFileSync(new URL('../Services/NiriService.qml', import.meta.url), 'utf8');

function service(comms) {
    const context = vm.createContext({
        casts: [],
        backgroundCastProcesses: ['wluma'],
        Quickshell: { processId: 1 },
        castProcessName: {
            path: '',
            text() {
                return comms[this.path] ?? '';
            }
        }
    });
    for (const name of ['isHiddenCast', 'handleCastsChanged', 'handleCastStartedOrChanged']) {
        const match = source.match(new RegExp(`    function ${name}\\([^]*?(?=\\n    function )`));
        assert.ok(match, `function ${name} exists`);
        vm.runInContext(match[0], context);
    }
    return context;
}

test('casts from the shell and from wluma are hidden', () => {
    const s = service({ '/proc/2/comm': 'wluma\n', '/proc/3/comm': 'obs\n' });
    s.handleCastsChanged({ casts: [{ stream_id: 1, pid: 1 }, { stream_id: 2, pid: 2 }, { stream_id: 3, pid: 3 }] });
    assert.equal(s.casts.map(c => c.stream_id).join(), '3');
    s.handleCastStartedOrChanged({ cast: { stream_id: 4, pid: 2 } });
    s.handleCastStartedOrChanged({ cast: { stream_id: 5, pid: 99 } });
    assert.equal(s.casts.map(c => c.stream_id).join(), '3,5');
});
