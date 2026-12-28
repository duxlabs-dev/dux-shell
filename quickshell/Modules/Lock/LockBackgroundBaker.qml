import QtQuick

Item {
    id: root

    required property Item sourceItem
    required property string renderKey
    required property string path
    required property bool ready
    property bool busy: false
    readonly property bool wanted: ready && sourceItem.width > 0 && sourceItem.height > 0 && (sourceItem.Window.window?.visible ?? false)

    signal baked(string key)
    signal failed(string key)

    onWantedChanged: bake()

    function bake() {
        if (!wanted || busy)
            return;
        const key = renderKey;
        busy = sourceItem.grabToImage(result => {
            busy = false;
            if (key !== renderKey) {
                bake();
                return;
            }
            if (result.saveToFile(path))
                baked(key);
            else
                failed(key);
        }, Qt.size(sourceItem.width, sourceItem.height));
        if (!busy)
            failed(key);
    }
}
