import QtQuick
import qs.Runtime

// The shell's file browser, asked for from inside a sandbox. The shell shows it and answers
// with what the user picked, once the plugin can use it.
Item {
    id: root

    property string mode: folderMode ? "openFolder" : saveMode ? "save" : "open"
    property var filters: fileExtensions
    property bool multiple: false
    property string defaultName: defaultFileName
    property string startPath: revealPath
    property string bucket: browserType

    property string browserTitle: ""
    property string browserIcon: "folder_open"
    property string browserType: "generic"
    property var fileExtensions: []
    property alias filterExtensions: root.fileExtensions
    property bool showHiddenFiles: false
    property bool saveMode: false
    property bool folderMode: false
    property string defaultFileName: ""
    property string revealPath: ""
    property var parentPopout: null
    property bool shouldBeVisible: false
    property bool allowStacking: false
    property bool keepPopoutsOpen: false
    property int asked: 0

    signal accepted(var paths)
    signal rejected
    signal fileSelected(string path)
    signal opened
    signal dialogClosed

    visible: false
    width: 0
    height: 0

    function open() {
        const ticket = ++asked;
        shouldBeVisible = true;
        opened();
        Bridge.call("pick.file", {
            files: Bridge.files(),
            mode: mode,
            title: browserTitle,
            filters: Array.isArray(filters) ? filters.map(String) : [],
            multiple: multiple,
            defaultName: defaultName,
            startPath: startPath,
            bucket: bucket,
            showHidden: showHiddenFiles
        }, (result, error) => {
            if (ticket !== root.asked)
                return;
            root.shouldBeVisible = false;
            const paths = Array.isArray(result?.paths) ? result.paths : [];
            if (error || paths.length === 0) {
                root.rejected();
            } else {
                root.accepted(paths);
                root.fileSelected(paths[0]);
            }
            root.dialogClosed();
        });
    }

    function close() {
        if (shouldBeVisible)
            Bridge.call("pick.cancel", null);
    }

    function show() {
        open();
    }

    function hide() {
        close();
    }
}
