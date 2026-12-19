import QtQuick

Item {
    property string path
    property bool printErrors
    property bool watchChanges
    property string text: MockFiles.texts[path] || ""
    readonly property bool loaded: path !== "" && !MockFiles.missing.includes(path)
    function reload() {
    }
}
