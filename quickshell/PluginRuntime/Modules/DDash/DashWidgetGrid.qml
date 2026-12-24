pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import "../../Common/GridLayout.js" as GridUtils
import "utils/widgets.js" as WidgetUtils

// The dash's widget grid for a tab that runs in a sandbox: the widgets a tab defines, laid
// out as the shell's own grid lays them out. It shows the layout; changing it is not offered.
Item {
    id: root

    property string entryId: ""
    property var definitions: []
    property bool editMode: false
    property bool live: Window.window?.visible ?? false
    property int columns: width < Theme.smallBreakpoint ? 2 : 4
    property real cardRadius: Theme.cornerRadiusXL
    property var transientSurfaceTracker: null
    property var editSession: null
    readonly property var widgets: WidgetUtils.resolve(definitions, DashRegistry.widgetLayout(entryId))
    readonly property var addable: []
    readonly property Item focusTarget: root
    readonly property bool sheetShown: false
    readonly property bool blocksTabNavigation: false
    readonly property bool cardResizing: false
    readonly property bool cardInteracting: false
    readonly property var slotLayout: GridUtils.packCards(widgets, widgets.map((widget, index) => index), columns, width, DashMetrics.gridGap, DashMetrics.gridRowUnit, I18n.isRtl, id => root.specFor(id) !== null)

    implicitHeight: Math.max(DashMetrics.tabMinHeight, slotLayout.totalHeight)

    function specFor(id) {
        return definitions.find(d => d.id === id) ?? null;
    }

    function save(items) {
    }

    function resetWidgets() {
    }

    function clearWidgets() {
    }

    function openAddMenu(anchor) {
    }

    function handleKeyEvent(event) {
        return false;
    }

    function cycleFocus(backwards) {
        return false;
    }

    Repeater {
        model: root.widgets

        Loader {
            id: slot

            required property var modelData
            required property int index
            readonly property var cell: root.slotLayout.slots[index] ?? null
            readonly property var spec: root.specFor(modelData.id)

            x: cell?.x ?? 0
            y: cell?.y ?? 0
            width: cell?.w ?? 0
            height: cell?.h ?? 0
            active: spec !== null && cell !== null
            sourceComponent: spec?.component ?? null
            clip: true
            onLoaded: {
                if ("live" in item)
                    item.live = Qt.binding(() => root.live);
                if ("widgetId" in item)
                    item.widgetId = slot.modelData.id;
                if ("widgetOptions" in item)
                    item.widgetOptions = Qt.binding(() => slot.modelData);
            }
        }
    }
}
