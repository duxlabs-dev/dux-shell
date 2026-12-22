pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets
import "../../../DCommon/Common/MaterialWallpaper.js" as Art

// Built-in wallpapers in the same carousel as the desktop menu strip.
DCarousel {
    id: root

    property string preset: ""
    property string seed: Art.defaultSeed
    property real aspectRatio: Art.designWidth / Art.designHeight
    property bool light: Theme.isLightMode
    readonly property var profiles: SessionData.materialWallpaperProfiles
    readonly property var options: Art.profiles(profiles)
    readonly property var entries: {
        const actions = Art.hiddenBuiltins(profiles).length > 0 ? ["import", "restore"] : ["import"];
        return options.concat(actions.map(action => ({
                    action
                })));
    }
    property int focusIndex: 0
    property bool pointerFocused: false
    readonly property bool keyboardFocused: activeFocus && !pointerFocused
    readonly property real badgeSize: Theme.iconSize + Theme.spacingXS

    signal selected(string preset)
    signal importRequested
    signal restoreRequested

    // Only the leading slots are full size, so a pick slides there and the rest reflow.
    function scrollTo(index, animate) {
        const maxX = originX + Math.max(0, contentWidth - width);
        const target = Math.max(originX, Math.min(maxX, originX + index * (itemWidth + spacing)));
        slide.stop();
        if (!animate || Theme.reduceMotion) {
            contentX = target;
            return;
        }
        slide.to = target;
        slide.start();
    }

    function focusAt(index) {
        if (index < 0 || index >= count)
            return;
        pointerFocused = false;
        focusIndex = index;
        scrollTo(index, true);
    }

    function step(delta) {
        focusAt(focusIndex + (effectiveLayoutDirection === Qt.RightToLeft ? -delta : delta));
    }

    function activate(entry) {
        if (!entry)
            return;
        if (entry.action === "import")
            importRequested();
        else if (entry.action === "restore")
            restoreRequested();
        else if (entry.id !== preset)
            selected(entry.id);
    }

    function presetIndex() {
        return Math.max(0, options.findIndex(option => option.id === preset));
    }

    height: Math.round(itemWidth / Math.max(0.1, aspectRatio))
    itemRadius: Theme.groupedListOuterRadius
    model: entries
    keyNavigationEnabled: false
    activeFocusOnTab: true
    Accessible.role: Accessible.List
    Accessible.name: I18n.tr("Built-in")
    Keys.onLeftPressed: step(-1)
    Keys.onRightPressed: step(1)
    Keys.onReturnPressed: activate(entries[focusIndex])
    Keys.onEnterPressed: activate(entries[focusIndex])
    Keys.onSpacePressed: activate(entries[focusIndex])
    onMovementStarted: slide.stop()
    onActiveFocusChanged: {
        if (!activeFocus) {
            pointerFocused = false;
            return;
        }
        if (!pointerFocused)
            focusAt(presetIndex());
    }
    Component.onCompleted: scrollTo(presetIndex(), false)

    // An overshooting curve would scroll past the ends.
    NumberAnimation {
        id: slide
        target: root
        property: "contentX"
        duration: Theme.expressiveDurations.expressiveDefaultSpatial
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.expressiveCurves.expressiveSlowEffects
    }

    delegate: DCarouselItem {
        id: tile

        required property var modelData
        required property int index
        readonly property bool isAction: !!modelData.action
        readonly property bool current: !isAction && root.preset === modelData.id
        readonly property bool ringShown: root.keyboardFocused && root.focusIndex === index

        onClicked: {
            root.pointerFocused = true;
            root.focusIndex = index;
            root.forceActiveFocus(Qt.MouseFocusReason);
            root.scrollTo(index, true);
            root.activate(modelData);
        }

        Loader {
            anchors.fill: parent
            sourceComponent: tile.isAction ? actionFace : wallpaperFace
        }

        Component {
            id: wallpaperFace

            MaterialWallpaper {
                composition: Art.composition({
                    "preset": tile.modelData.id,
                    "seed": root.seed
                }, root.profiles)
                light: root.light
            }
        }

        Component {
            id: actionFace

            Rectangle {
                color: SettingsMetrics.controlColor

                Column {
                    anchors.centerIn: parent
                    width: tile.maskWidth - Theme.spacingS * 2
                    spacing: Theme.spacingXS

                    DIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        name: tile.modelData.action === "import" ? "add_photo_alternate" : "restore"
                        size: Theme.iconSize
                        color: Theme.surfaceText
                    }

                    StyledText {
                        width: parent.width
                        text: tile.modelData.action === "import" ? I18n.tr("Import") : I18n.tr("Restore")
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        color: Theme.surfaceText
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Theme.fontWeightMedium
                    }
                }
            }
        }

        overlay: [
            Rectangle {
                anchors.fill: parent
                radius: Math.min(root.itemRadius, width / 2)
                color: "transparent"
                border.width: Theme.focusRingWidth
                border.color: Theme.focusRingColor
                visible: tile.ringShown
            },
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Theme.spacingXS
                width: root.badgeSize
                height: width
                radius: width / 2
                color: Theme.primaryContainer
                scale: tile.current ? 1 : 0
                visible: scale > 0

                Behavior on scale {
                    NumberAnimation {
                        duration: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveFastSpatial
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                    }
                }

                DIcon {
                    anchors.centerIn: parent
                    name: "check"
                    size: Theme.iconSizeSmall
                    color: Theme.onPrimaryContainer
                }
            }
        ]
    }
}
