pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

Singleton {
    function scoped(module) {
        return {
            debug: function (...args) {
                console.debug(`[${module}]`, ...args);
            },
            info: function (...args) {
                console.info(`[${module}]`, ...args);
            },
            warn: function (...args) {
                console.warn(`[${module}]`, ...args);
            },
            error: function (...args) {
                console.error(`[${module}]`, ...args);
            },
            fatal: function (...args) {
                console.error(`[${module}]`, ...args);
            }
        };
    }
}
