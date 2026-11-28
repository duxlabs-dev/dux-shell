import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs.Common
import qs.Modules.Plugins
import qs.Services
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
    property real allottedPrimarySize: 0
    property real availableWidth: allottedPrimarySize > 0 ? allottedPrimarySize : maxWidth
    readonly property real naturalPrimarySize: isVerticalOrientation ? height : Theme.pxCeil(Math.min(contentItem?.naturalWidth ?? 0, maxWidth - horizontalPadding * 2) + horizontalPadding * 2, dpr)
    readonly property real minimumPrimarySize: isVerticalOrientation ? height : Math.min(naturalPrimarySize, Theme.snap((contentItem?.minimumWidth ?? 0) + horizontalPadding * 2, dpr))
    readonly property real effectiveHorizontalWidth: Math.max(0, Math.min(maxWidth, availableWidth))
    readonly property real effectiveHorizontalInnerWidth: Math.max(0, effectiveHorizontalWidth - horizontalPadding * 2)
    property var activeWindow: null
    property var activeDesktopEntry: null
    // Leaving an empty workspace the pill keeps the last focused window, which the compositor service retains; with no
    // window at all it shows a desktop icon rather than going blank as the bar slides it out.
    readonly property bool surfaceHidden: !shown
    readonly property string coreIcon: AppSearchService.windowIcon(activeWindow?.appId, activeWindow)
    property bool isHovered: mouseArea.containsMouse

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

    onActiveWindowChanged: {
        updateDesktopEntry();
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
            readonly property bool desktopShown: !activeWindow && !root.editingPlaceholder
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
                if (desktopShown)
                    return contentRow.iconSize;
                return Math.min(contentRow.implicitWidth, root.effectiveHorizontalInnerWidth);
            }
            width: root.isVerticalOrientation ? root.contentThickness : Math.min(implicitWidth, root.effectiveHorizontalInnerWidth)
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
                visible: root.isVerticalOrientation && !root.editingPlaceholder && activeWindow && status === Image.Ready
                source: {
                    if (!activeWindow || !activeWindow.appId)
                        return "";
                    return IconThemeService.bareIcon(root.coreIcon || Paths.getAppIcon(activeWindow.appId, activeDesktopEntry));
                }
                smooth: true
                mipmap: true
                asynchronous: true
                layer.enabled: activeWindow && !root.coreIcon && Paths.isDmsAppId(activeWindow.appId)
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
                color: root.contentColor
                visible: root.isVerticalOrientation && (root.editingPlaceholder || (activeWindow && activeWindow.appId && appIcon.status !== Image.Ready && Paths.isSteamApp(activeWindow.appId)))
            }

            StyledText {
                anchors.centerIn: parent
                visible: root.isVerticalOrientation && !root.editingPlaceholder && activeWindow && activeWindow.appId && appIcon.status !== Image.Ready && !Paths.isSteamApp(activeWindow.appId)
                text: {
                    if (!activeWindow || !activeWindow.appId)
                        return "?";
                    const appName = Paths.getAppName(activeWindow.appId, activeDesktopEntry);
                    return appName.charAt(0).toUpperCase();
                }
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
                        visible: !root.editingPlaceholder && root.showIcon && activeWindow && status === Image.Ready
                        source: {
                            if (!activeWindow || !activeWindow.appId)
                                return "";
                            return IconThemeService.bareIcon(root.coreIcon || Paths.getAppIcon(activeWindow.appId, activeDesktopEntry));
                        }
                        smooth: true
                        mipmap: true
                        asynchronous: true
                        layer.enabled: activeWindow && !root.coreIcon && Paths.isDmsAppId(activeWindow.appId)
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
                        color: root.contentColor
                        visible: root.showIcon && (root.editingPlaceholder || (activeWindow && activeWindow.appId && horizontalAppIcon.status !== Image.Ready && Paths.isSteamApp(activeWindow.appId)))
                    }

                    StyledText {
                        id: appText
                        text: {
                            if (root.editingPlaceholder)
                                return I18n.tr("Focused window", "Placeholder label for the focused window bar widget while editing the bar");
                            if (!root.showAppName || !activeWindow || !activeWindow.appId)
                                return "";
                            return Paths.getAppName(activeWindow.appId, activeDesktopEntry);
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
                            const title = activeWindow?.title ?? "";
                            const appName = activeWindow?.appId ? Paths.getAppName(activeWindow.appId, activeDesktopEntry) : "";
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
        hoverEnabled: root.isVerticalOrientation
        cursorShape: Qt.PointingHandCursor
        onEntered: {
            if (root.isVerticalOrientation && activeWindow && activeWindow.appId && root.parentScreen) {
                tooltipLoader.active = true;
                if (tooltipLoader.item) {
                    const localPos = mapToItem(null, width / 2, height / 2);
                    const currentScreen = root.parentScreen;
                    const adjustedY = localPos.y + root.minTooltipY;
                    const tooltipX = root.axis?.edge === "left" ? (Theme.barHeight + (barConfig?.spacing ?? 4) + Theme.spacingXS) : (currentScreen.width - Theme.barHeight - (barConfig?.spacing ?? 4) - Theme.spacingXS);

                    const appName = Paths.getAppName(activeWindow.appId, activeDesktopEntry);
                    const title = activeWindow.title || "";
                    const tooltipText = appName + (title ? " • " + title : "");

                    const isLeft = root.axis?.edge === "left";
                    tooltipLoader.item.show(tooltipText, tooltipX, adjustedY, currentScreen, isLeft, !isLeft);
                }
            }
        }
        onExited: {
            if (tooltipLoader.item) {
                tooltipLoader.item.hide();
            }
            tooltipLoader.active = false;
        }

        acceptedButtons: Qt.LeftButton
        onClicked: {
            if (!activeWindow || !root.parentScreen)
                return;
            if (tooltipLoader.item)
                tooltipLoader.item.hide();
            tooltipLoader.active = false;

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

    Loader {
        id: tooltipLoader
        active: false
        sourceComponent: DTooltip {}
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
