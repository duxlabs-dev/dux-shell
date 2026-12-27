import QtQuick

Item {
    property string path
    property bool printErrors
    property bool watchChanges
    property string pendingLoad: ""
    readonly property bool loaded: path !== "" && !MockFiles.missing.includes(path)
    signal loadFailed(int error)
    function text() {
        return MockFiles.texts[path] || "";
    }
    function reload() {
        checkLoad();
    }
    function checkLoad() {
        const requested = path;
        if (requested === "" || pendingLoad === requested)
            return;
        pendingLoad = requested;
        Qt.callLater(() => {
            if (pendingLoad !== requested)
                return;
            pendingLoad = "";
            if (path === requested && !loaded)
                loadFailed(2);
        });
    }
    onPathChanged: checkLoad()
    Component.onCompleted: checkLoad()
}
