pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's UserInfoService as a sandboxed plugin sees it, with the `session` state grant:
// who is logged in, and on which machine.
Singleton {
    readonly property var d: Bridge.shared.UserInfoService ?? ({})
    readonly property string username: d.username ?? ""
    readonly property string fullName: d.fullName ?? ""
    readonly property string hostname: d.hostname ?? ""
    readonly property int uid: d.uid ?? -1
    readonly property string profilePicture: d.profilePicture ?? ""
    readonly property bool profileAvailable: d.profileAvailable ?? false
}
