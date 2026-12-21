pragma ComponentBehavior: Bound

import QtQuick
import "OverflowLayout.js" as OverflowLayout

BarSection {
    id: root

    property alias widgetLayoutLoader: layoutLoader
    readonly property var layoutItem: layoutLoader.item
    entryRepeater: layoutItem?.repeater ?? null
    property real contentSize: 0
    property real contentThickness: 0
    property bool layingOut: false
    onLayoutRequested: rolesTimer.restart()
    onPlaceRequested: updateRoles()

    onXChanged: refreshBlur()
    onYChanged: refreshBlur()

    implicitHeight: isVertical ? contentSize : contentThickness
    implicitWidth: isVertical ? widgetThickness : contentSize

    onSegmentedChanged: rolesTimer.restart()

    function updateRoles() {
        if (layingOut) {
            rolesTimer.restart();
            return;
        }
        layingOut = true;
        try {
            placeEntries();
        } finally {
            layingOut = false;
        }
    }

    function placeEntries() {
        const repeater = entryRepeater;
        if (!repeater)
            return;
        const entries = [];
        const participating = [];
        for (let index = 0; index < repeater.count; index++) {
            const wrapper = repeater.itemAt(index);
            entries.push(wrapper?.itemData ?? null);
            participating.push(participation(wrapper, wrapper?.visible ?? false, wrapper?.widgetItem ?? null));
        }
        applyRoles(entries, participating);
        const layout = inlineLayout();
        contentSize = OverflowLayout.exact(layout.totalSize);
        let thickness = overflowCount > 0 ? barThickness : 0;
        for (let index = 0; index < repeater.count; index++) {
            const wrapper = repeater.itemAt(index);
            if (!wrapper || layout.positions[index] === null)
                continue;
            thickness = Math.max(thickness, wrapper.itemHeight);
            // Rounded as a distance from the edge the section is anchored to, which stays put when widgets come and go.
            const along = section === "right" ? contentSize - OverflowLayout.exact(layout.totalSize - layout.positions[index]) : OverflowLayout.exact(layout.positions[index]);
            wrapper.x = isVertical ? 0 : along;
            wrapper.y = isVertical ? along : 0;
        }
        assignHiddenRoom(layout.indices, layout.indices.map(index => index === -1 ? layout.buttonPosition : layout.positions[index]), layout.sizes);
        contentThickness = thickness;
        overflowButtonPosition = layout.buttonPosition ?? 0;
        refreshBlur();
    }

    Timer {
        id: rolesTimer
        interval: 0
        repeat: false
        onTriggered: root.updateRoles()
    }

    Loader {
        id: layoutLoader
        anchors.fill: parent
        sourceComponent: root.isVertical ? columnComponent : rowComponent
        onLoaded: rolesTimer.restart()
    }

    Component {
        id: rowComponent

        Item {
            readonly property int widgetCount: rowRepeater.count
            readonly property alias repeater: rowRepeater

            Repeater {
                id: rowRepeater
                model: root.widgetsModel
                delegate: widgetComponent
                onCountChanged: rolesTimer.restart()
            }
        }
    }

    Component {
        id: columnComponent

        Item {
            readonly property int widgetCount: columnRepeater.count
            readonly property alias repeater: columnRepeater
            width: parent.width

            Repeater {
                id: columnRepeater
                model: root.widgetsModel
                delegate: widgetComponent
                onCountChanged: rolesTimer.restart()
            }
        }
    }

    Component {
        id: widgetComponent

        SectionEntry {
            required property var modelData
            required property int index
            sectionContext: root
            itemData: modelData
            occurrenceOrder: index
            onWidgetItemChanged: rolesTimer.restart()
        }
    }
}
