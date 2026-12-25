pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.UPower

// The shell's PowerProfileWatcher as a sandboxed plugin sees it, over the profiles the shell
// sends to a plugin that uses them. The shell asks the user before it changes one.
Singleton {
    id: root

    readonly property int currentProfile: PowerProfiles.profile
    property int previousProfile: -1
    property int _known: -1
    readonly property bool available: true
    readonly property var availableProfiles: [PowerProfile.PowerSaver, PowerProfile.Balanced].concat(PowerProfiles.hasPerformanceProfile ? [PowerProfile.Performance] : [])

    signal profileChanged(int profile)

    onCurrentProfileChanged: _changed()
    Component.onCompleted: _known = currentProfile

    function _changed() {
        if (_known === -1 || _known === currentProfile)
            return;
        previousProfile = _known;
        _known = currentProfile;
        profileChanged(currentProfile);
    }

    function profileSlug(profile: int): string {
        return ["power-saver", "balanced", "performance"][[PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance].indexOf(profile)] ?? "unknown";
    }

    function parseProfileSlug(slug: string): int {
        switch (String(slug ?? "").toLowerCase().trim()) {
        case "power-saver":
        case "powersaver":
        case "saver":
        case "0":
            return PowerProfile.PowerSaver;
        case "balanced":
        case "1":
            return PowerProfile.Balanced;
        case "performance":
        case "2":
            return PowerProfile.Performance;
        }
        return -1;
    }

    // Whether it was asked for: the answer is the profile changing.
    function applyProfile(profile: int): bool {
        if (availableProfiles.indexOf(profile) === -1)
            return false;
        PowerProfiles.profile = profile;
        return true;
    }

    function cycleProfile(): bool {
        const profiles = availableProfiles;
        return applyProfile(profiles[(profiles.indexOf(PowerProfiles.profile) + 1) % profiles.length]);
    }
}
