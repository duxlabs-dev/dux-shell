pragma Singleton
pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property int defaultFreqCap: 200

    property var freqRanking: ({})
    property var freqCaps: ({})
    property bool _saving: false
    property bool _hasLoaded: false
    property bool _parseError: false

    Component.onCompleted: {
        loadSettings();
    }

    function loadSettings() {
        parseSettings(settingsFile.text());
    }

    function parseSettings(content) {
        _parseError = false;
        try {
            if (content && content.trim()) {
                var settings = JSON.parse(content);
                freqRanking = settings.freqRanking || {};
                freqCaps = settings.freqCaps || {};
            }
            _hasLoaded = true;
        } catch (e) {
            _parseError = true;
        }
    }

    function saveSettings() {
        if (_parseError || !_hasLoaded)
            return;
        settingsFile.setText(JSON.stringify({
            "freqRanking": freqRanking,
            "freqCaps": freqCaps
        }, null, 2));
    }

    function _hasEntry(bucket, itemText) {
        return Object.prototype.hasOwnProperty.call(bucket, itemText);
    }

    function _applyUsage(bucket, itemText) {
        var entry = _hasEntry(bucket, itemText) ? bucket[itemText] : null;
        bucket[itemText] = {
            "usageCount": (entry ? entry.usageCount : 0) + 1,
            "lastUsed": Date.now()
        };
    }

    function _effectiveCap(freqKey, cap) {
        if (cap > 0)
            return cap;
        if (_hasEntry(freqCaps, freqKey))
            return freqCaps[freqKey];
        return defaultFreqCap;
    }

    function _rememberCap(freqKey, cap) {
        if (cap <= 0 || freqCaps[freqKey] === cap)
            return;
        var caps = Object.assign({}, freqCaps);
        caps[freqKey] = cap;
        freqCaps = caps;
    }

    function _evictOldest(bucket, limit) {
        var keys = Object.keys(bucket);
        while (keys.length > limit) {
            var oldestKey = keys[0];
            for (var i = 1; i < keys.length; i++) {
                if (bucket[keys[i]].lastUsed < bucket[oldestKey].lastUsed)
                    oldestKey = keys[i];
            }
            delete bucket[oldestKey];
            keys.splice(keys.indexOf(oldestKey), 1);
        }
    }

    function recordUsage(freqKey, itemText, cap) {
        if (!freqKey || !itemText || !SettingsData.launcherHistoryEnabled)
            return;

        _rememberCap(freqKey, cap);
        var buckets = Object.assign({}, freqRanking);
        var bucket = Object.assign({}, buckets[freqKey] || {});
        _applyUsage(bucket, itemText);
        _evictOldest(bucket, _effectiveCap(freqKey, cap));
        buckets[freqKey] = bucket;

        freqRanking = buckets;
        _saving = true;
        saveSettings();
        _saving = false;
    }

    function recordUsageBatch(freqKey, itemTexts, cap) {
        if (!freqKey || !itemTexts || itemTexts.length === 0 || !SettingsData.launcherHistoryEnabled)
            return;

        _rememberCap(freqKey, cap);
        var buckets = Object.assign({}, freqRanking);
        var bucket = Object.assign({}, buckets[freqKey] || {});
        for (var i = 0; i < itemTexts.length; i++)
            _applyUsage(bucket, itemTexts[i]);
        _evictOldest(bucket, _effectiveCap(freqKey, cap));
        buckets[freqKey] = bucket;

        freqRanking = buckets;
        _saving = true;
        saveSettings();
        _saving = false;
    }

    function clear() {
        freqRanking = {};
        freqCaps = {};
        saveSettings();
    }

    function getUsage(freqKey, itemText) {
        var bucket = (freqRanking || {})[freqKey];
        if (!bucket || !_hasEntry(bucket, itemText))
            return null;
        return {
            "usageCount": bucket[itemText].usageCount || 0
        };
    }

    FileView {
        id: settingsFile

        path: StandardPaths.writableLocation(StandardPaths.GenericStateLocation) + "/dms/dmenufreq.json"
        blockLoading: true
        blockWrites: true
        watchChanges: SettingsData.launcherHistoryEnabled
        onLoaded: {
            if (root._saving)
                return;
            parseSettings(settingsFile.text());
        }
        onLoadFailed: error => {}
    }
}
