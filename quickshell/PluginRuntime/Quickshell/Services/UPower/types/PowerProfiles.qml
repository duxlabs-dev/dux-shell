pragma Singleton

import QtQml
import qs.Runtime

// The power profile, which a plugin may set as it can with `dms ipc call powerprofile`.
QtObject {
    id: root

    readonly property var d: Bridge.shared.PowerProfiles ?? ({})
    property int profile: 1
    readonly property bool hasPerformanceProfile: d.hasPerformanceProfile ?? false
    readonly property int degradationReason: d.degradationReason ?? 0
    readonly property var holds: []
    property bool _taking: false

    onDChanged: {
        _taking = true;
        profile = d.profile ?? 1;
        _taking = false;
    }
    onProfileChanged: {
        if (!_taking)
            Bridge.act("PowerProfiles", "setProfile", [profile]);
    }
}
