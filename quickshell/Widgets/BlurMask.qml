import QtQuick
import qs.Services

// Reports a blurred window's most transparent fill, which decides where Hyprland's blur mask cuts.
Item {
    id: root

    visible: false

    required property var targetWindow
    // 1 reports nothing.
    property real fillAlpha: 1
    property real backdropAlpha: 0
    // Only for a shadow with an opacity of its own.
    property real shadowAlpha: 0
    // For fills that never fade in through item opacity.
    property bool sharp: false

    readonly property string _namespace: BlurService.maskNamespace(targetWindow)
    readonly property real _threshold: fillAlpha < 1 ? BlurService.maskThreshold(fillAlpha, backdropAlpha, shadowAlpha, sharp) : 1

    function _report() {
        if (_namespace && _threshold < 1)
            BlurService.reportMask(root, _namespace, _threshold, sharp);
        else
            BlurService.dropMask(root);
    }

    on_NamespaceChanged: _report()
    on_ThresholdChanged: _report()
    onSharpChanged: _report()

    Component.onDestruction: BlurService.dropMask(root)
}
