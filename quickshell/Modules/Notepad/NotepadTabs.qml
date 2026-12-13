pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets

Column {
    id: root

    property var currentTab: NotepadStorageService.tabs.length > NotepadStorageService.currentTabIndex ? NotepadStorageService.tabs[NotepadStorageService.currentTabIndex] : null
    property bool contentLoaded: false
    property int draggedIndex: -1
    property int dropTargetIndex: -1
    property bool suppressShiftAnimation: false
    property int editingIndex: -1
    readonly property real tabItemSize: tabRow.dynamicTabWidth + Theme.spacingXS

    signal tabSwitched(int tabIndex)
    signal tabClosed(int tabIndex)
    signal newTabRequested

    function commitRename(index, newTitle) {
        if (index >= 0)
            NotepadStorageService.renameTab(index, newTitle);
        editingIndex = -1;
    }

    function hasUnsavedChangesForTab(tab) {
        if (!tab)
            return false;

        if (tab.id === currentTab?.id) {
            return root.parent?.hasUnsavedChanges ? root.parent.hasUnsavedChanges() : false;
        }
        return false;
    }

    spacing: Theme.spacingXS

    Row {
        id: tabRow
        width: parent.width
        height: Theme.buttonHeightXS
        spacing: Theme.spacingXS

        readonly property real dynamicTabWidth: {
            var count = Math.max(1, NotepadStorageService.tabs.length);
            var raw = (tabScroll.width - (count - 1) * Theme.spacingXS) / count;
            return Math.max(128, Math.min(300, raw));
        }

        DFlickable {
            id: tabScroll
            width: parent.width - newTabButton.width - Theme.spacingXS
            height: parent.height
            clip: true
            horizontal: true
            showScrollBar: false
            contentWidth: tabList.width
            contentHeight: height

            Row {
                id: tabList
                spacing: Theme.spacingXS

                Repeater {
                    model: NotepadStorageService.tabs

                    delegate: Item {
                        id: delegateItem
                        required property int index
                        required property var modelData

                        readonly property bool isActive: NotepadStorageService.currentTabIndex === index
                        readonly property bool isHovered: tabMouseArea.containsMouse && !tabCloseButton.hovered
                        readonly property bool editing: root.editingIndex === index
                        readonly property real tabWidth: tabRow.dynamicTabWidth
                        property bool longPressing: false
                        property bool dragging: false
                        property point dragStartPos: Qt.point(0, 0)
                        property int targetIndex: -1
                        property int originalIndex: -1
                        property real dragAxisOffset: 0

                        Timer {
                            id: longPressTimer
                            interval: Timing.longPress
                            repeat: false
                            onTriggered: {
                                if (NotepadStorageService.tabs.length > 1) {
                                    delegateItem.longPressing = true;
                                }
                            }
                        }

                        readonly property real shiftOffset: {
                            if (root.draggedIndex < 0)
                                return 0;
                            if (index === root.draggedIndex)
                                return 0;
                            var dragIdx = root.draggedIndex;
                            var dropIdx = root.dropTargetIndex;
                            var myIdx = index;
                            var shiftAmount = root.tabItemSize;
                            if (dropIdx < 0)
                                return 0;
                            if (dragIdx < dropIdx && myIdx > dragIdx && myIdx <= dropIdx)
                                return -shiftAmount;
                            if (dragIdx > dropIdx && myIdx >= dropIdx && myIdx < dragIdx)
                                return shiftAmount;
                            return 0;
                        }

                        width: tabWidth
                        height: Theme.buttonHeightXS
                        z: dragging ? 100 : 0

                        transform: Translate {
                            x: shiftOffset
                            Behavior on x {
                                enabled: !root.suppressShiftAnimation
                                NumberAnimation {
                                    duration: Theme.expressiveDurations.expressiveFastSpatial
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                                }
                            }
                        }

                        Item {
                            id: tabVisual
                            anchors.fill: parent
                            z: 1
                            layer.enabled: dragging
                            layer.smooth: true

                            transform: Translate {
                                x: dragging ? dragAxisOffset : 0
                            }

                            Rectangle {
                                id: tabRect
                                anchors.fill: parent
                                radius: Theme.cornerRadius
                                color: isActive ? Theme.selectedContainer : isHovered ? Theme.primaryHoverLight : Theme.withAlpha(Theme.primaryPressed, 0)
                                border.width: isActive || dragging ? 0 : 1
                                border.color: dragging ? Theme.primary : Theme.outlineMedium
                                clip: true

                                DRipple {
                                    id: tabRipple
                                    cornerRadius: tabRect.radius
                                    rippleColor: isActive ? Theme.onSelectedContainer : Theme.surfaceText
                                }

                                Row {
                                    id: tabContent
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.spacingM
                                    anchors.rightMargin: Theme.spacingXS
                                    spacing: Theme.spacingXS

                                    StyledText {
                                        id: tabText
                                        visible: !delegateItem.editing
                                        width: parent.width - (tabCloseButton.visible ? tabCloseButton.width + Theme.spacingXS : 0)
                                        text: {
                                            var prefix = "";
                                            if (hasUnsavedChangesForTab(modelData)) {
                                                prefix = "● ";
                                            }
                                            return prefix + (modelData.title || "Untitled");
                                        }
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: isActive ? Theme.onSelectedContainer : Theme.surfaceText
                                        font.weight: Theme.fontWeightMedium
                                        elide: Text.ElideMiddle
                                        maximumLineCount: 1
                                        wrapMode: Text.NoWrap
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    DTextField {
                                        id: renameField
                                        visible: delegateItem.editing
                                        enabled: delegateItem.editing
                                        width: parent.width
                                        height: parent.height
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.weight: Theme.fontWeightMedium
                                        textColor: Theme.primary
                                        backgroundColor: "transparent"
                                        borderWidth: 0
                                        focusedBorderWidth: 0
                                        topPadding: 0
                                        bottomPadding: 0
                                        keyForwardTargets: [renameKeyHandler]

                                        onEditingFinished: root.commitRename(index, text)

                                        Item {
                                            id: renameKeyHandler

                                            Keys.onEscapePressed: event => {
                                                renameField.text = modelData.title || "Untitled";
                                                root.editingIndex = -1;
                                                event.accepted = true;
                                            }
                                        }

                                        // A tab switch re-focuses the editor via Qt.callLater; the
                                        // timer fires afterwards so the field keeps focus + selection.
                                        Timer {
                                            id: renameFocusTimer
                                            interval: Timing.frame
                                            repeat: false
                                            onTriggered: {
                                                renameField.forceActiveFocus();
                                                renameField.selectAll();
                                            }
                                        }

                                        function armRenameFocus() {
                                            if (!visible)
                                                return;
                                            text = modelData.title || "Untitled";
                                            renameFocusTimer.restart();
                                        }

                                        Component.onCompleted: armRenameFocus()
                                        onVisibleChanged: armRenameFocus()
                                    }

                                    DActionButton {
                                        id: tabCloseButton
                                        Accessible.name: I18n.tr("Close")
                                        buttonSize: Theme.iconSize
                                        iconName: "close"
                                        iconSize: Theme.iconSizeSmall
                                        iconColor: Theme.surfaceTextMedium
                                        visible: !delegateItem.editing
                                        anchors.verticalCenter: parent.verticalCenter
                                        onClicked: root.tabClosed(index)
                                    }
                                }

                                Behavior on color {
                                    enabled: !root.suppressShiftAnimation
                                    ColorAnimation {
                                        duration: Theme.expressiveDurations.expressiveFastEffects
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                                    }
                                }
                            }
                        }

                        function resetDragState() {
                            delegateItem.longPressing = false;
                            delegateItem.dragging = false;
                            delegateItem.dragAxisOffset = 0;
                            delegateItem.targetIndex = -1;
                            delegateItem.originalIndex = -1;
                            root.draggedIndex = -1;
                            root.dropTargetIndex = -1;
                        }

                        MouseArea {
                            id: tabMouseArea
                            anchors.fill: parent
                            enabled: !delegateItem.editing
                            hoverEnabled: true
                            preventStealing: dragging || longPressing
                            cursorShape: dragging || longPressing ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton

                            onDoubleClicked: {
                                if (index !== NotepadStorageService.currentTabIndex)
                                    root.tabSwitched(index);
                                root.editingIndex = index;
                            }

                            onPressed: mouse => {
                                if (mouse.button !== Qt.LeftButton)
                                    return;
                                tabRipple.trigger(mouse.x, mouse.y, true);
                                if (NotepadStorageService.tabs.length > 1) {
                                    delegateItem.dragStartPos = Qt.point(mouse.x, mouse.y);
                                    longPressTimer.start();
                                }
                            }

                            onCanceled: {
                                longPressTimer.stop();
                                tabRipple.release();
                                delegateItem.resetDragState();
                            }

                            onReleased: mouse => {
                                longPressTimer.stop();
                                tabRipple.release();
                                var wasDragging = delegateItem.dragging;
                                var didReorder = wasDragging && delegateItem.targetIndex >= 0 && delegateItem.targetIndex !== delegateItem.originalIndex;

                                if (didReorder) {
                                    root.suppressShiftAnimation = true;
                                    NotepadStorageService.reorderTab(delegateItem.originalIndex, delegateItem.targetIndex);
                                }

                                delegateItem.resetDragState();
                                if (didReorder) {
                                    Qt.callLater(() => {
                                        root.suppressShiftAnimation = false;
                                    });
                                }

                                if (wasDragging || mouse.button !== Qt.LeftButton)
                                    return;
                                root.tabSwitched(index);
                            }

                            onPositionChanged: mouse => {
                                if (delegateItem.longPressing && !delegateItem.dragging) {
                                    var distance = Math.sqrt(Math.pow(mouse.x - delegateItem.dragStartPos.x, 2) + Math.pow(mouse.y - delegateItem.dragStartPos.y, 2));
                                    if (distance > 5) {
                                        delegateItem.dragging = true;
                                        delegateItem.targetIndex = index;
                                        delegateItem.originalIndex = index;
                                        root.draggedIndex = index;
                                        root.dropTargetIndex = index;
                                    }
                                }

                                if (!delegateItem.dragging)
                                    return;
                                var axisOffset = mouse.x - delegateItem.dragStartPos.x;
                                delegateItem.dragAxisOffset = axisOffset;

                                var itemSize = root.tabItemSize;
                                var rawSlot = axisOffset / itemSize;
                                var slotOffset = rawSlot >= 0 ? Math.floor(rawSlot + 0.4) : Math.ceil(rawSlot - 0.4);
                                var tabCount = NotepadStorageService.tabs.length;
                                var newTargetIndex = Math.max(0, Math.min(tabCount - 1, delegateItem.originalIndex + slotOffset));

                                if (newTargetIndex !== delegateItem.targetIndex) {
                                    delegateItem.targetIndex = newTargetIndex;
                                    root.dropTargetIndex = newTargetIndex;
                                }
                            }
                        }

                        DTooltipHost {
                            text: tabText.truncated ? (delegateItem.modelData.title || "Untitled") : ""
                            target: delegateItem
                            hoverArea: tabMouseArea
                        }
                    }
                }
            }
        }

        DActionButton {
            id: newTabButton
            buttonSize: Theme.buttonHeightXS
            iconName: "add"
            tooltipText: I18n.tr("New tab")
            iconSize: Theme.iconSizeMedium
            iconColor: Theme.surfaceText
            onClicked: root.newTabRequested()
        }
    }
}
