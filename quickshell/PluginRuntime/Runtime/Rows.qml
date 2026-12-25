import QtQuick
import Quickshell

// One object for each row the shell sends, for as long as the row is there, so that a plugin
// can hold on to a player, a window or a device as it does in the shell. A model, with the
// objects in `values`.
ScriptModel {
    id: root

    // The file of the type. A name would have every worker compile it, used or not.
    required property string type
    property var rows: []
    property string key: "id"

    property var _objects: ({})
    property Component _maker: null

    onRowsChanged: _update()

    function _update() {
        if (!_maker) {
            if (!rows?.length)
                return;
            _maker = Qt.createComponent(type);
        }
        const next = {};
        const list = [];
        for (const row of rows ?? []) {
            const id = row?.[key];
            if (id === undefined || id in next)
                continue;
            const object = _objects[id] ?? _maker.createObject(root, {
                row: row
            });
            if (!object)
                continue;
            object.row = row;
            next[id] = object;
            list.push(object);
        }
        const gone = Object.keys(_objects).filter(id => !(id in next)).map(id => _objects[id]);
        _objects = next;
        values = list;
        for (const object of gone)
            object.destroy();
    }

    function find(id) {
        return _objects[id] ?? null;
    }
}
