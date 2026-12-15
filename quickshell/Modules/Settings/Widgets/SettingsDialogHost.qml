import QtQuick
import qs.DCommon.Widgets

// Loads a DDialog on open. Parent to the page dialog host so it covers the content column; focus returns to the opener on close.
Loader {
    id: root

    readonly property bool opened: _opened
    readonly property DDialog dialog: item as DDialog

    property bool _opened: false
    property Item _returnFocusTo: null

    anchors.fill: parent
    z: 1000
    active: false
    onLoaded: dialog.opened = true

    function open() {
        if (_opened)
            return;
        _returnFocusTo = Window.window?.activeFocusItem ?? null;
        _opened = true;
        if (dialog)
            dialog.opened = true;
        else
            active = true;
    }

    function hide() {
        if (!_opened)
            return;
        _opened = false;
        if (dialog)
            dialog.opened = false;
        const focusItem = _returnFocusTo;
        _returnFocusTo = null;
        if (focusItem?.visible && focusItem.enabled)
            focusItem.forceActiveFocus(Qt.OtherFocusReason);
    }

    readonly property bool dialogActive: dialog?.active ?? false

    // Deferred: unloading destroys the dialog this property reads.
    onDialogActiveChanged: Qt.callLater(_unloadIfClosed)

    function _unloadIfClosed() {
        if (!dialogActive && !_opened)
            active = false;
    }
}
