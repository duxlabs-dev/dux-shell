pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets

Item {
    id: root

    property string appId: ""
    property var window: null
    property real iconSize: Theme.iconSize
    property string fallbackIconName: "apps"
    property color fallbackIconColor: Theme.onSurfaceVariant
    property int _desktopEntriesRevision: 0

    readonly property string _lookupId: appId ? Paths.moddedAppId(appId) : ""
    readonly property var _desktopEntry: {
        _desktopEntriesRevision;
        return _lookupId ? DesktopEntries.heuristicLookup(_lookupId) : null;
    }
    readonly property string _rendererOverride: appId ? Paths.appIconRendererValue(appId, _desktopEntry) : ""

    implicitWidth: iconSize
    implicitHeight: iconSize

    Connections {
        target: DesktopEntries

        function onApplicationsChanged() {
            root._desktopEntriesRevision++;
        }
    }

    Loader {
        anchors.fill: parent
        active: root._rendererOverride !== ""
        visible: active
        sourceComponent: AppIconRenderer {
            iconValue: root._rendererOverride
            iconSize: root.iconSize
            iconColor: root.fallbackIconColor
            materialIconSizeAdjustment: 0
        }
    }

    IconImage {
        id: image

        property string paintedFor: ""
        readonly property bool holdsCurrentIcon: paintedFor !== "" && paintedFor === root.appId
        readonly property bool showsFrame: status === Image.Ready || (holdsCurrentIcon && status === Image.Loading)

        anchors.fill: parent
        source: {
            if (root._rendererOverride !== "" || !root.appId)
                return "";
            return AppSearchService.windowIcon(root.appId, root.window) || Paths.getAppIcon(root.appId, root._desktopEntry);
        }
        backer.sourceSize: {
            const size = DCommon.Paths.iconSourceSize(image.source, root.iconSize, Screen.devicePixelRatio, 1);
            return Qt.size(size, size);
        }
        backer.retainWhileLoading: true
        smooth: true
        mipmap: true
        asynchronous: true
        visible: root._rendererOverride === "" && showsFrame
        onStatusChanged: {
            if (status !== Image.Ready)
                return;
            paintedFor = root.appId;
        }
    }

    DIcon {
        anchors.centerIn: parent
        name: root.fallbackIconName
        size: root.iconSize
        color: root.fallbackIconColor
        visible: root._rendererOverride === "" && (image.status === Image.Error || image.source.toString() === "")
    }
}
