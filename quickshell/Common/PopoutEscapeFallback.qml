import QtQuick

Item {
    required property bool contentHandlesKeys

    signal dismissRequested

    visible: !contentHandlesKeys
    enabled: !contentHandlesKeys
    focus: !contentHandlesKeys
    Keys.onEscapePressed: dismissRequested()
}
