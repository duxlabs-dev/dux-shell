import QtTest
import "../../Common/KeyUtils.js" as KeyUtils

TestCase {
    name: "KeyUtilsInetKeys"

    // inet(evdev) sends XF86Tools for physical F13, so an F13 bind has to match it.
    function test_f13BindsMatchXf86Tools() {
        compare(KeyUtils.xkbKeyFromQtKey(Qt.Key_Tools, false, false, 0), "XF86Tools");
        compare(KeyUtils.qtKeyFromName("f13"), Qt.Key_F13);
        compare(KeyUtils.qtKeyFromName("XF86Tools"), Qt.Key_Tools);
        verify(KeyUtils.eventMatchesCombo({
            key: Qt.Key_Tools,
            modifiers: Qt.ControlModifier
        }, "Ctrl+f13"));
        verify(KeyUtils.eventMatchesCombo({
            key: Qt.Key_Tools,
            modifiers: Qt.ControlModifier
        }, "Ctrl+XF86Tools"));
    }
}
