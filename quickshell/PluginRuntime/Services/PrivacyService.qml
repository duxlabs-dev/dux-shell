pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's PrivacyService as a sandboxed plugin sees it: whether something uses the
// microphone, a camera or the screen.
Singleton {
    id: root

    readonly property var d: Bridge.shared.PrivacyService ?? ({})
    readonly property bool microphoneActive: d.microphoneActive ?? false
    readonly property bool cameraActive: d.cameraActive ?? false
    readonly property bool screensharingActive: d.screensharingActive ?? false
    readonly property bool anyPrivacyActive: microphoneActive || cameraActive || screensharingActive
    property int refCount: 0

    function addRef() {
        refCount++;
        Bridge.act("PrivacyService", "addRef", []);
    }

    function removeRef() {
        refCount = Math.max(0, refCount - 1);
        Bridge.act("PrivacyService", "removeRef", []);
    }
}
