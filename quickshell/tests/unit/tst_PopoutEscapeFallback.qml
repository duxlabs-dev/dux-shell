import QtQuick
import QtTest
import "../../Common"

Item {
    id: fixture

    Component {
        id: clipboardPopout

        FocusScope {
            id: popout
            property bool clipboardUnavailable: true

            Item {
                enabled: !popout.clipboardUnavailable
                focus: enabled
            }

            PopoutEscapeFallback {
                contentHandlesKeys: !popout.clipboardUnavailable
                onDismissRequested: popout.visible = false
            }
        }
    }

    TestCase {
        name: "PopoutEscapeFallback"
        when: windowShown

        function test_escapeDismissesUnavailableClipboard() {
            const popout = createTemporaryObject(clipboardPopout, fixture);
            popout.forceActiveFocus();
            keyClick(Qt.Key_A);
            verify(popout.visible);
            keyClick(Qt.Key_Escape);
            verify(!popout.visible);
        }

        function test_escapeRemainsWithAvailableClipboardContent() {
            const popout = createTemporaryObject(clipboardPopout, fixture, { clipboardUnavailable: false });
            popout.forceActiveFocus();
            keyClick(Qt.Key_Escape);
            verify(popout.visible);
        }
    }
}
