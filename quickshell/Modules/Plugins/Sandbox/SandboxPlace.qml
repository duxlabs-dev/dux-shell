import QtQuick
import Quickshell.Sandbox

// A surface of a sandboxed plugin that its worker draws only while the shell shows it: the
// worker is told when this comes and goes.
SandboxSurface {
    id: root

    required property var session
    required property string instanceId
    // The worker's name for the content: "popout", "attached", "ccDetail"...
    required property string place
    // For content whose width the shell decides and whose height is its own.
    property bool followsWidth: false
    // What else the content is told of its place.
    property var details: null

    sandbox: session?.sandbox ?? null
    name: place + ":" + instanceId

    function announce() {
        if (followsWidth && width <= 0)
            return;
        session?.sendEvent(instanceId, "open", {
            name: place,
            width: Math.round(width),
            height: Math.round(height),
            details: details
        });
    }

    onDetailsChanged: Qt.callLater(announce)

    onWidthChanged: {
        if (followsWidth)
            announce();
    }
    onSessionChanged: announce()
    Component.onCompleted: announce()
    Component.onDestruction: session?.sendEvent(instanceId, "close", {
        name: place
    })
}
