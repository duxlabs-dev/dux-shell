import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs.Common
import qs.Modules.Plugins
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Widgets

BasePill {
    id: root

    property var widgetData: null
    property bool showAppName: SettingsData.widgetOption("focusedWindow", widgetData, "focusedWindowShowAppName")
    property bool showWindowTitle: SettingsData.widgetOption("focusedWindow", widgetData, "focusedWindowShowWindowTitle")
    property bool showIcon: SettingsData.widgetOption("focusedWindow", widgetData, "focusedWindowShowIcon")
    readonly property real textSize: Theme.barTextSize(barThickness, barConfig?.fontScale, barConfig?.maximizeWidgetText)
    readonly property int sizeIndex: Math.max(0, Math.min(3, SettingsData.widgetOption("focusedWindow", widgetData, "focusedWindowSize") ?? 1))
    readonly property real maxWidth: textSize * 18 * (sizeIndex + 1)
    readonly property real appNameMaxWidth: maxWidth / 3
    // Overflow cap from the bar (0 when unconstrained); drives text eliding.
    property real allottedPrimarySize: 0
    // Animated length the bar wants drawn this frame (0 when unhosted, e.g. overflow popup).
    property real drawnPrimarySize: 0
    readonly property real availableWidth: allottedPrimarySize > 0 ? allottedPrimarySize : maxWidth
    readonly property real naturalPrimarySize: isVerticalOrientation ? height : Theme.pxCeil(Math.min(contentItem?.naturalWidth ?? 0, maxWidth - horizontalPadding * 2) + horizontalPadding * 2, dpr)
    readonly property real minimumPrimarySize: isVerticalOrientation ? height : Math.min(naturalPrimarySize, Theme.snap((contentItem?.minimumWidth ?? 0) + horizontalPadding * 2, dpr))
    readonly property real effectiveHorizontalWidth: Math.max(0, Math.min(maxWidth, availableWidth))
    readonly property real effectiveHorizontalInnerWidth: Math.max(0, effectiveHorizontalWidth - horizontalPadding * 2)
    readonly property real drawnWidth: drawnPrimarySize > 0 ? drawnPrimarySize : (shown ? naturalPrimarySize : 0)
    readonly property real drawnInnerWidth: Math.max(0, drawnWidth - horizontalPadding * 2)
    property var activeWindow: null
    property var activeDesktopEntry: null
    readonly property string coreIcon: AppSearchService.windowIcon(activeWindow?.appId, activeWindow)
    readonly property string liveAppId: activeWindow?.appId ?? ""
    readonly property string liveAppName: liveAppId ? Paths.getAppName(liveAppId, activeDesktopEntry) : ""
    readonly property string liveTitle: activeWindow?.title ?? ""
    readonly property string liveIconSource: liveAppId ? IconThemeService.bareIcon(coreIcon || Paths.getAppIcon(liveAppId, activeDesktopEntry)) : ""
    readonly property bool liveIsDms: !!liveAppId && !coreIcon && Paths.isDmsAppId(liveAppId)
    readonly property bool liveIsSteam: !!liveAppId && Paths.isSteamApp(liveAppId)
    // Retain plain window fields atomically while sliding out after activeWindow turns null (e.g. empty niri workspace).
    property var heldDisplay: null
    readonly property bool showingHeld: !activeWindow && !!heldDisplay && drawnPrimarySize > 0
    readonly property bool hasDisplayWindow: !!activeWindow || showingHeld
    readonly property string displayAppName: activeWindow ? liveAppName : (showingHeld ? heldDisplay.appName : "")
    readonly property string displayTitle: activeWindow ? liveTitle : (showingHeld ? heldDisplay.title : "")
    readonly property string displayIconSource: activeWindow ? liveIconSource : (showingHeld ? heldDisplay.iconSource : "")
    readonly property bool displayIsDms: activeWindow ? liveIsDms : (showingHeld ? heldDisplay.isDms : false)
    readonly property bool displayIsSteam: activeWindow ? liveIsSteam : (showingHeld ? heldDisplay.isSteam : false)
    readonly property bool surfaceHidden: !shown
    property bool isHovered: isMouseHovered

    readonly property string screenName: parentScreen?.name ?? ""
    readonly property bool popoutVisible: focusedWindowPopoutLoader.item?.shouldBeVisible ?? false

    function updateActiveWindow() {
        activeWindow = CompositorService.activeWindowForScreen(parentScreen ? parentScreen.name : null, activeWindow, popoutVisible);
    }

    Component.onCompleted: {
        updateActiveWindow();
        updateDesktopEntry();
    }

    readonly property Toplevel managerActiveToplevel: ToplevelManager.activeToplevel

    onManagerActiveToplevelChanged: updateActiveWindow()

    Connections {
        target: CompositorService
        function onToplevelsChanged() {
            root.updateActiveWindow();
        }
        function onWorkspaceStateChanged() {
            root.updateActiveWindow();
        }
    }

    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            root.updateDesktopEntry();
        }
    }

    function syncPopoutState() {
        const popout = focusedWindowPopoutLoader.item;
        if (!popout || !activeWindow || !root.parentScreen)
            return;
        popout.currentWindow = activeWindow;
        popout.processId = CompositorService.windowPid(activeWindow);
        root.positionPopout(popout);
    }

    function syncHeldDisplay() {
        if (!activeWindow)
            return;
        if (!(liveTitle || liveAppId)) {
            heldDisplay = null;
            return;
        }
        heldDisplay = {
            appName: liveAppName,
            title: liveTitle,
            iconSource: liveIconSource,
            isDms: liveIsDms,
            isSteam: liveIsSteam
        };
    }

    onLiveAppIdChanged: syncHeldDisplay()
    onLiveAppNameChanged: syncHeldDisplay()
    onLiveTitleChanged: syncHeldDisplay()
    onLiveIconSourceChanged: syncHeldDisplay()
    onLiveIsDmsChanged: syncHeldDisplay()
    onLiveIsSteamChanged: syncHeldDisplay()
    onDrawnPrimarySizeChanged: {
        if (drawnPrimarySize <= 0 && !activeWindow)
            heldDisplay = null;
    }
    onEditingBarChanged: {
        if (editingBar && !activeWindow)
            heldDisplay = null;
    }

    onActiveWindowChanged: {
        updateDesktopEntry();
        if (!activeWindow && (drawnPrimarySize <= 0 || editingBar))
            heldDisplay = null;
        else
            syncHeldDisplay();
        if (focusedWindowPopoutLoader.item?.shouldBeVisible) {
            if (activeWindow) {
                syncPopoutState();
                Qt.callLater(() => root.syncPopoutState());
            } else {
                focusedWindowPopoutLoader.item.close();
            }
        }
    }

    readonly property var settingsAppIdSubstitutions: SettingsData.appIdSubstitutions

    onSettingsAppIdSubstitutionsChanged: updateDesktopEntry()

    function updateDesktopEntry() {
        if (activeWindow && activeWindow.appId) {
            const moddedId = Paths.moddedAppId(activeWindow.appId);
            activeDesktopEntry = DesktopEntries.heuristicLookup(moddedId);
        } else {
            activeDesktopEntry = null;
        }
    }
    readonly property bool hasWindowsOnCurrentWorkspace: {
        CompositorService.windowStateRevision;
        if (!activeWindow || !(activeWindow.title || activeWindow.appId))
            return false;
        return CompositorService.windowOnActiveWorkspace(screenName, activeWindow, popoutVisible);
    }
    property bool editingBar: false
    readonly property bool editingPlaceholder: editingBar
    readonly property bool shown: hasWindowsOnCurrentWorkspace || editingPlaceholder

    // From the widget's own state only, never from the length the bar gives it.
    width: isVerticalOrientation ? barThickness : visualWidth
    height: isVerticalOrientation ? visualHeight : barThickness

    content: Component {
        Item {
            readonly property bool iconShown: horizontalAppIcon.visible || horizontalFallbackIcon.visible
            readonly property real appTextNatural: appText.visible ? (root.editingPlaceholder ? appText.implicitWidth : Math.min(appText.implicitWidth, root.appNameMaxWidth)) : 0
            readonly property bool desktopShown: !root.hasDisplayWindow && !root.editingPlaceholder
            readonly property real naturalWidth: {
                if (desktopShown)
                    return contentRow.iconSize;
                const parts = [];
                if (iconShown)
                    parts.push(contentRow.iconSize);
                if (appText.visible)
                    parts.push(appTextNatural);
                if (appSeparator.visible)
                    parts.push(appSeparator.width);
                if (titleText.visible)
                    parts.push(titleText.implicitWidth);
                return parts.reduce((sum, part) => sum + part, 0) + Math.max(0, parts.length - 1) * contentRow.spacing;
            }
            readonly property real minimumWidth: (iconShown ? contentRow.iconSize + contentRow.spacing : 0) + Math.min(root.textSize * 4, appText.visible ? appTextNatural : titleText.visible ? titleText.implicitWidth : 0)
            implicitWidth: {
                if (root.isVerticalOrientation)
                    return root.contentThickness;
                return root.drawnInnerWidth;
            }
            width: root.isVerticalOrientation ? root.contentThickness : root.drawnInnerWidth
            implicitHeight: root.contentThickness
            clip: false

            DIcon {
                anchors.centerIn: parent
                visible: parent.desktopShown
                name: "desktop_windows"
                size: contentRow.iconSize
                color: root.contentColor
            }

            IconImage {
                id: appIcon
                anchors.centerIn: parent
                width: 18
                height: 18
                visible: root.isVerticalOrientation && !root.editingPlaceholder && root.hasDisplayWindow && status === Image.Ready
                source: root.displayIconSource
                backer.sourceSize: {
                    const size = DCommon.Paths.iconLoadSize(appIcon.source, appIcon.width, Screen.devicePixelRatio);
                    return Qt.size(size, size);
                }
                smooth: true
                mipmap: true
                asynchronous: true
                layer.enabled: root.hasDisplayWindow && root.displayIsDms
                layer.smooth: true
                layer.mipmap: true
                layer.effect: MultiEffect {
                    saturation: 0
                    colorization: 1
                    colorizationColor: Theme.primary
                }
            }

            DIcon {
                anchors.centerIn: parent
                size: 18
                name: root.editingPlaceholder ? "window" : "sports_esports"
                color: Theme.widgetIconColor
                visible: root.isVerticalOrientation && (root.editingPlaceholder || (root.hasDisplayWindow && appIcon.status !== Image.Ready && root.displayIsSteam))
            }

            StyledText {
                anchors.centerIn: parent
                visible: root.isVerticalOrientation && !root.editingPlaceholder && root.hasDisplayWindow && appIcon.status !== Image.Ready && !root.displayIsSteam
                text: root.displayAppName ? root.displayAppName.charAt(0).toUpperCase() : "?"
                font.pixelSize: 10
                color: root.contentColor
            }

            Item {
                clip: true
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: root.barThickness

                Row {
                    id: contentRow
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    spacing: Theme.spacingS
                    visible: !root.isVerticalOrientation

                    readonly property real iconSize: Theme.barIconSize(root.barThickness, undefined, root.barConfig?.maximizeWidgetIcons, root.barConfig?.iconScale)

                    IconImage {
                        id: horizontalAppIcon
                        width: contentRow.iconSize
                        height: contentRow.iconSize
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.editingPlaceholder && root.showIcon && root.hasDisplayWindow && status === Image.Ready
                        source: root.displayIconSource
                        backer.sourceSize: {
                            const size = DCommon.Paths.iconLoadSize(horizontalAppIcon.source, contentRow.iconSize, Screen.devicePixelRatio);
                            return Qt.size(size, size);
                        }
                        smooth: true
                        mipmap: true
                        asynchronous: true
                        layer.enabled: root.hasDisplayWindow && root.displayIsDms
                        layer.smooth: true
                        layer.mipmap: true
                        layer.effect: MultiEffect {
                            saturation: 0
                            colorization: 1
                            colorizationColor: Theme.primary
                        }
                    }

                    DIcon {
                        id: horizontalFallbackIcon
                        width: contentRow.iconSize
                        size: contentRow.iconSize
                        anchors.verticalCenter: parent.verticalCenter
                        name: root.editingPlaceholder ? "window" : "sports_esports"
                        color: Theme.widgetIconColor
                        visible: root.showIcon && (root.editingPlaceholder || (root.hasDisplayWindow && horizontalAppIcon.status !== Image.Ready && root.displayIsSteam))
                    }

                    StyledText {
                        id: appText
                        text: {
                            if (root.editingPlaceholder)
                                return I18n.tr("Focused window", "Placeholder label for the focused window bar widget while editing the bar");
                            if (!root.showAppName)
                                return "";
                            return root.displayAppName;
                        }
                        font.pixelSize: root.textSize
                        color: root.contentColor
                        anchors.verticalCenter: parent.verticalCenter
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        width: {
                            const sp = contentRow.spacing;
                            const used = iconShown ? contentRow.iconSize + sp : 0;
                            const budget = Math.max(0, root.effectiveHorizontalInnerWidth - used);
                            return root.editingPlaceholder ? Math.min(implicitWidth, budget) : Math.min(implicitWidth, root.appNameMaxWidth, budget);
                        }
                        visible: text.length > 0
                    }

                    StyledText {
                        id: appSeparator
                        text: "•"
                        font.pixelSize: root.textSize
                        color: Theme.outlineButton
                        anchors.verticalCenter: parent.verticalCenter
                        visible: appText.visible && titleText.visible
                    }

                    StyledText {
                        id: titleText
                        text: {
                            const title = root.displayTitle;
                            const appName = root.displayAppName;
                            if (!root.showWindowTitle)
                                return appName ? "" : title;
                            const stripped = appName && title.endsWith(appName) ? title.substring(0, title.length - appName.length).replace(/ (-|—) $/, "") : title;
                            return stripped || (root.showAppName ? "" : appName);
                        }
                        font.pixelSize: root.textSize
                        color: root.contentColor
                        anchors.verticalCenter: parent.verticalCenter
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        width: {
                            const sp = contentRow.spacing;
                            let used = iconShown ? contentRow.iconSize + sp : 0;
                            if (appText.visible)
                                used += appText.width + sp;
                            if (appSeparator.visible)
                                used += appSeparator.width + sp;
                            const budget = root.effectiveHorizontalInnerWidth - used;
                            return Math.min(implicitWidth, Math.max(0, budget));
                        }
                        visible: !root.editingPlaceholder && text.length > 0
                    }
                }
            }
        }
    }

    MouseArea {
        id: mouseArea
        x: -root.leftMargin
        y: -root.topMargin
        width: root.width + root.leftMargin + root.rightMargin
        height: root.height + root.topMargin + root.bottomMargin
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton
        onClicked: {
            if (!activeWindow || !root.parentScreen)
                return;
            tooltip.suppress();

            // No context menu from inside the overflow popup; behave like a task switcher.
            const owner = BarWidgetService.registrationForItem(root)?.context?.owner;
            if (owner?.overflowAnchor) {
                CompositorService.activateToplevel(activeWindow);
                owner.overflowSurface?.close();
                return;
            }

            focusedWindowPopoutLoader.active = true;
            if (!focusedWindowPopoutLoader.item)
                return;

            root.syncPopoutState();
            focusedWindowPopoutLoader.item.toggle();
        }
    }

    PillTooltip {
        id: tooltip
        pill: root
        anchorItem: mouseArea
        text: {
            if (!root.isVerticalOrientation || !root.liveAppId)
                return "";
            return root.liveAppName + (root.liveTitle ? " • " + root.liveTitle : "");
        }
    }

    Loader {
        id: focusedWindowPopoutLoader
        active: false
        source: "FocusedWindowContextMenu.qml"
    }

    Connections {
        target: focusedWindowPopoutLoader.item
        function onPopoutClosed() {
            root.updateActiveWindow();
        }
    }

    onPopoutVisibleChanged: {
        if (!popoutVisible)
            updateActiveWindow();
    }
}
