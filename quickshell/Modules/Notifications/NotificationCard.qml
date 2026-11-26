import QtQuick
import QtQuick.Shapes
import Quickshell.Widgets
import Quickshell.Services.Notifications
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import "../../Common/HtmlSanitize.js" as HtmlSanitize

Rectangle {
    id: root

    property color surfaceColor: Theme.foregroundColor(Theme.cardSurface, Theme.isFloatingWindow(root))
    property color chipColor: Theme.chipSurface
    property var notificationData: null
    property bool interactive: true
    property bool headerOnly: false
    property bool descriptionExpanded: false
    property bool privacyMode: false
    property bool showActions: true
    property bool reserveActionRow: false
    property bool showDismiss: true
    property bool showClose: false
    property var transientSurfaceTracker: null
    property var popupSurface: null
    property string closeTooltip: I18n.tr("Close")
    property bool revealControls: true
    property bool showTime: true
    property bool bodyInvokesAction: false
    property bool persistImage: false
    property bool keyboardSelected: false
    property bool keyboardHints: false
    property bool animateHeight: true
    property var heightSpring: NotificationMetrics.heightSpring
    property bool groupExpanded: false
    property int groupCount: 1
    property real outerRadius: Theme.groupedListOuterRadius
    property bool firstInGroup: true
    property bool lastInGroup: true
    property real topRoundness: 0
    property real bottomRoundness: 0
    property real contentOpacity: 1
    readonly property bool hasMoreText: bodyText.truncated || summaryText.truncated
    readonly property bool hasBody: (notificationData?.htmlBody || "").replace(/<[^>]*>/g, "").trim().length > 0
    readonly property string appIcon: NotificationService.notificationAppIcon(notificationData?.appIcon || "", notificationData?.desktopEntry || "")
    readonly property bool dmsIcon: appIcon === "dev.duxlabs.shell" || appIcon === "com.danklinux.dms"
    readonly property string contentImageSource: notificationData?.hasDisplayImage ? notificationData?.displayImage || "" : ""
    readonly property bool hasContentImage: contentImageSource.length > 0 && contentImage.status !== Image.Error
    readonly property bool contentVisible: !headerOnly && (!privacyMode || descriptionExpanded)
    // Layout keys off this, never Item.visible (false while the surface is hidden) or the async decode
    readonly property bool contentImageShown: contentVisible && hasContentImage
    // A screenshot is the one case where the full image is the content; others keep the thumbnail
    readonly property bool isScreenshot: notificationData?.summary === "Screenshot captured" && (notificationData?.appName === "DMS" || notificationData?.appName === "niri")
    readonly property bool largeImage: descriptionExpanded && isScreenshot
    readonly property bool canExpand: !headerOnly && (hasMoreText || (hasContentImage && (isScreenshot || privacyMode)) || descriptionExpanded || (hasBody && privacyMode))
    readonly property real targetHeight: Math.max(NotificationMetrics.appIconSize, content.implicitHeight) + NotificationMetrics.cardPadding * 2
    readonly property bool isAnimating: heightMotion.running
    property bool _laidOut: false
    property real _collapsedHeight: 0
    property real _expandedHeight: 0
    readonly property real imageReveal: isScreenshot ? reveal.value : 0
    // how far the shown height is from the laid out one while the description opens or closes
    readonly property real revealShift: reveal.running ? (reveal.value - reveal.target) * Math.max(0, _expandedHeight - _collapsedHeight) : 0

    signal closeRequested
    signal dismissRequested
    signal actionRequested(var action)
    signal expandRequested
    signal groupToggleRequested
    signal bodyClicked

    function openMenu(anchor, x, y) {
        menuLoader.active = true;
        menuLoader.item.openAt(anchor, root.popupSurface, x, y);
    }

    function forceLayout() {
        messageText.forceLayout();
        actions.forceLayout();
        content.forceLayout();
    }

    function saveDisplayImage() {
        const data = root.notificationData;
        if (!root.persistImage || !data?.notification || !data.hasDisplayImage || data.persistedImagePath)
            return;
        const image = data.image || "";
        if (!image.startsWith("image://qsimage/") && !NotificationService.notificationIconFromImage(image).startsWith("/"))
            return;
        if (!NotificationService.findHistoryEntry(data))
            return;
        const path = NotificationService.getImageCachePath(data);
        contentImage.grabToImage(result => {
            if (root.notificationData !== data || data.image !== image || !result.saveToFile(path))
                return;
            data.persistedImagePath = path;
            const id = data.notification?.id?.toString() || "";
            if (id)
                NotificationService.updateHistoryImage(id, path);
        }, Qt.size(Math.max(1, contentImage.implicitWidth), Math.max(1, contentImage.implicitHeight)));
    }

    // positioners size on polish; measure the first height here or the card grows into place on screen
    function settleLayout() {
        if (_laidOut || width <= 0)
            return;
        forceLayout();
        heightMotion.snapTo(targetHeight);
        _laidOut = true;
    }

    implicitHeight: targetHeight
    height: heightMotion.value
    onDescriptionExpandedChanged: {
        if (_laidOut)
            reveal.retarget(descriptionExpanded ? 1 : 0);
        else
            reveal.snapTo(descriptionExpanded ? 1 : 0);
    }
    onTargetHeightChanged: {
        if (descriptionExpanded)
            _expandedHeight = targetHeight;
        else
            _collapsedHeight = targetHeight;
        if (_laidOut && animateHeight) {
            heightMotion.retarget(targetHeight);
            return;
        }
        heightMotion.snapTo(targetHeight);
    }
    onWidthChanged: Qt.callLater(settleLayout)
    Component.onCompleted: {
        heightMotion.snapTo(targetHeight);
        settleLayout();
    }
    radius: Theme.groupedListInnerRadius
    topLeftRadius: radius + (outerRadius - radius) * (firstInGroup ? 1 : topRoundness)
    topRightRadius: topLeftRadius
    bottomLeftRadius: radius + (outerRadius - radius) * (lastInGroup ? 1 : bottomRoundness)
    bottomRightRadius: bottomLeftRadius
    color: keyboardSelected ? Theme.selectedContainer : surfaceColor
    border.width: Theme.layerOutlineWidth
    border.color: Theme.outlineMedium
    clip: true
    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true
    Accessible.role: Accessible.ListItem
    Accessible.name: headerOnly ? notificationData?.appName || "" : [notificationData?.appName, notificationData?.summary].filter(Boolean).join(". ")
    Accessible.description: headerOnly ? "" : privacyMode && !descriptionExpanded ? I18n.tr("Message Content", "notification privacy mode placeholder") : (notificationData?.body || "")
    Accessible.onPressAction: {
        if (interactive)
            root.bodyClicked();
    }

    NotificationHeightMotion {
        id: heightMotion
        spring: root.heightSpring
    }

    NotificationHeightMotion {
        id: reveal
        spring: root.heightSpring
        positionEpsilon: 0.001
    }

    Behavior on color {
        enabled: NotificationMetrics.animationsEnabled
        ColorAnimation {
            duration: Theme.expressiveDurations.expressiveEffects
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomLeftRadius: root.bottomLeftRadius
        bottomRightRadius: root.bottomRightRadius
        color: "transparent"
        border.width: Theme.focusRingWidth
        border.color: Theme.focusRingColor
        visible: root.keyboardSelected
        z: 1
    }

    Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.outlineWidthFocused
        height: parent.height - NotificationMetrics.cardPadding * 2
        radius: Theme.fullRadius(width, height)
        color: Theme.primary
        opacity: root.contentOpacity
        visible: root.notificationData?.urgency === NotificationUrgency.Critical
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.interactive
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                if (root.transientSurfaceTracker !== null)
                    root.openMenu(root, mouse.x, mouse.y);
                return;
            }
            root.bodyClicked();
        }
    }

    Item {
        id: iconBox
        width: NotificationMetrics.appIconSize
        height: width
        anchors.left: parent.left
        anchors.leftMargin: NotificationMetrics.cardPadding
        y: NotificationMetrics.cardPadding
        opacity: root.contentOpacity

        Image {
            id: appImage
            anchors.fill: parent
            asynchronous: true
            smooth: true
            fillMode: Image.PreserveAspectFit
            sourceSize: {
                const size = DCommon.Paths.iconLoadSize(appImage.source, NotificationMetrics.appIconSize, Screen.devicePixelRatio);
                return Qt.size(size, size);
            }
            source: NotificationService.notificationImageSource("", root.appIcon)
            visible: status === Image.Ready
        }

        AppIconRenderer {
            anchors.fill: parent
            visible: !appImage.visible
            iconValue: root.dmsIcon ? "svg:" + Theme.shellDir + "/assets/duxlogo.svg" : IconThemeService.bareIconValue(NotificationService.notificationFallbackIcon(root.notificationData?.image || "", root.appIcon))
            iconSize: NotificationMetrics.appIconSize
            iconColor: Theme.onSurfaceVariant
            colorOverride: root.dmsIcon ? Theme.primary : "transparent"
            fallbackText: (root.notificationData?.appName || "?").charAt(0).toUpperCase()
            fallbackRadius: Theme.fullRadius(width, height)
            fallbackBackgroundColor: Theme.secondaryContainer
            fallbackTextColor: Theme.onSecondaryContainer
        }
    }

    Column {
        id: content
        anchors.left: iconBox.right
        anchors.leftMargin: NotificationMetrics.iconSpacing
        anchors.right: parent.right
        anchors.rightMargin: NotificationMetrics.cardPadding
        y: NotificationMetrics.cardPadding
        spacing: NotificationMetrics.contentSpacing
        opacity: root.contentOpacity

        Item {
            id: messageBlock
            readonly property real thumbnailReserve: !root.largeImage && root.contentImageShown ? NotificationMetrics.thumbnailSize + Theme.spacingM : 0
            readonly property real thumbnailTop: header.height + Theme.spacingS
            readonly property real textHeight: header.height + (root.headerOnly ? 0 : NotificationMetrics.contentSpacing + messageText.implicitHeight)
            width: parent.width
            height: root.largeImage ? textHeight + (root.contentImageShown ? NotificationMetrics.contentSpacing + imagePreview.largeWidth / contentImage.aspectRatio : 0) : Math.max(textHeight, root.contentImageShown ? thumbnailTop + NotificationMetrics.thumbnailSize - (actionsRow.visible ? NotificationMetrics.contentSpacing + actionsRow.height : 0) : 0)

            Item {
                id: header
                anchors.left: parent.left
                anchors.right: parent.right
                height: NotificationMetrics.controlSize

                StyledText {
                    anchors.left: parent.left
                    anchors.right: controls.left
                    anchors.rightMargin: Theme.spacingXS
                    anchors.verticalCenter: parent.verticalCenter
                    text: (root.notificationData?.appName || "") + (root.showTime && root.notificationData?.timeStr ? " · " + root.notificationData.timeStr : "")
                    horizontalAlignment: Text.AlignLeft
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.onSurfaceVariant
                    elide: Text.ElideRight
                }

                Row {
                    id: controls
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spacingXXS
                    opacity: root.revealControls ? 1 : 0
                    visible: opacity > 0

                    Behavior on opacity {
                        enabled: NotificationMetrics.animationsEnabled
                        NumberAnimation {
                            duration: Theme.expressiveDurations.expressiveFastEffects
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                        }
                    }

                    Loader {
                        active: !root.interactive && root.groupCount > 1
                        visible: active

                        sourceComponent: Rectangle {
                            width: notificationCount.implicitWidth + Theme.spacingS * 2
                            height: Theme.iconSize
                            radius: Theme.fullRadius(width, height)
                            color: root.chipColor

                            StyledText {
                                id: notificationCount
                                anchors.centerIn: parent
                                text: root.groupCount.toString()
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.onSurfaceVariant
                            }
                        }
                    }

                    Loader {
                        active: root.interactive && root.groupCount > 1
                        visible: active

                        sourceComponent: DButton {
                            text: root.groupCount.toString()
                            iconName: root.groupExpanded ? "expand_less" : "expand_more"
                            buttonHeight: NotificationMetrics.controlSize
                            horizontalPadding: Theme.spacingS
                            backgroundColor: root.chipColor
                            textColor: Theme.onSurfaceVariant
                            Accessible.name: root.groupExpanded ? I18n.tr("Collapse") : I18n.tr("Expand")
                            onClicked: root.groupToggleRequested()
                        }
                    }

                    Loader {
                        active: root.interactive && root.canExpand && root.groupCount <= 1
                        visible: active

                        sourceComponent: DActionButton {
                            iconName: root.descriptionExpanded ? "expand_less" : "expand_more"
                            buttonSize: NotificationMetrics.controlSize
                            iconSize: Theme.iconSizeSmall
                            Accessible.name: root.descriptionExpanded ? I18n.tr("Collapse") : I18n.tr("Expand")
                            onClicked: root.expandRequested()
                        }
                    }

                    Loader {
                        active: root.interactive && root.transientSurfaceTracker !== null
                        visible: active

                        sourceComponent: DActionButton {
                            id: menuButton
                            iconName: "more_horiz"
                            buttonSize: NotificationMetrics.controlSize
                            iconSize: Theme.iconSizeSmall
                            tooltipText: I18n.tr("More")
                            onClicked: root.openMenu(menuButton)
                        }
                    }

                    Loader {
                        active: root.interactive && root.showDismiss && root.transientSurfaceTracker === null
                        visible: active

                        sourceComponent: DActionButton {
                            id: dismissButton
                            buttonSize: NotificationMetrics.controlSize
                            iconSize: Theme.iconSizeSmall
                            tooltipText: I18n.tr("Clear from history")
                            onClicked: root.dismissRequested()

                            Shape {
                                x: (dismissButton.width - dismissButton.iconSize) / 2
                                y: (dismissButton.height - dismissButton.iconSize) / 2
                                width: 24
                                height: 24
                                scale: dismissButton.iconSize / 24
                                transformOrigin: Item.TopLeft
                                preferredRendererType: Shape.CurveRenderer

                                ShapePath {
                                    strokeColor: dismissButton.iconColor
                                    strokeWidth: 2.8
                                    fillColor: "transparent"
                                    capStyle: ShapePath.RoundCap

                                    PathSvg {
                                        path: "M21.5 2.5 L13.4 10.6"
                                    }
                                }

                                ShapePath {
                                    strokeColor: "transparent"
                                    fillColor: dismissButton.iconColor

                                    PathSvg {
                                        path: "M12.62 10 C8.94 9.65 5.72 10.92 3.42 12.99 L2.04 13.22 L3.54 14.6 L1.93 15.29 L3.88 16.44 L2.96 17.59 L4.8 17.93 L4.8 19.55 L6.41 19.08 L6.99 20.81 L8.25 19.66 L9.52 21.73 L10.32 20.35 C12.74 17.93 14.23 14.83 14 11.38 Z"
                                    }
                                }
                            }
                        }
                    }

                    Loader {
                        active: root.interactive && root.showClose
                        visible: active

                        sourceComponent: DActionButton {
                            iconName: "close"
                            buttonSize: NotificationMetrics.controlSize
                            iconSize: Theme.iconSizeSmall
                            tooltipText: root.closeTooltip
                            onClicked: root.closeRequested()
                        }
                    }
                }
            }

            Item {
                width: parent.width
                height: parent.height + Math.min(0, root.revealShift)
                clip: root.revealShift < 0

                Column {
                    id: messageText
                    anchors.left: parent.left
                    y: header.height + NotificationMetrics.contentSpacing
                    width: Math.max(0, parent.width - messageBlock.thumbnailReserve)
                    visible: !root.headerOnly
                    spacing: NotificationMetrics.contentSpacing

                    StyledText {
                        id: summaryText
                        width: parent.width
                        visible: !root.headerOnly && text.length > 0
                        text: root.notificationData?.summary || ""
                        horizontalAlignment: Text.AlignLeft
                        font.pixelSize: NotificationMetrics.summarySize
                        font.weight: Theme.fontWeightMedium
                        color: Theme.onSurface
                        elide: root.descriptionExpanded ? Text.ElideNone : Text.ElideRight
                        maximumLineCount: root.descriptionExpanded ? -1 : 1
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    }

                    StyledText {
                        id: bodyText
                        width: parent.width
                        visible: !root.headerOnly && text.length > 0 && (!root.privacyMode || root.descriptionExpanded)
                        text: root.interactive ? root.notificationData?.htmlBody || "" : (root.notificationData?.body || "").replace(/<[^>]*>/g, '')
                        textFormat: root.interactive ? Text.StyledText : Text.PlainText
                        horizontalAlignment: Text.AlignLeft
                        font.pixelSize: NotificationMetrics.bodySize
                        color: Theme.onSurfaceVariant
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        maximumLineCount: root.descriptionExpanded ? -1 : NotificationMetrics.collapsedLines
                        elide: root.descriptionExpanded ? Text.ElideNone : Text.ElideRight
                        linkColor: Theme.primary
                        onLinkActivated: link => {
                            if (root.interactive && HtmlSanitize.isSafeLink(link))
                                Qt.openUrlExternally(link);
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: root.interactive
                            cursorShape: Qt.PointingHandCursor
                            onPressed: mouse => {
                                if (bodyText.hoveredLink)
                                    mouse.accepted = false;
                            }
                            onClicked: mouse => {
                                if (bodyText.hoveredLink)
                                    return;
                                if (root.bodyInvokesAction) {
                                    root.bodyClicked();
                                    return;
                                }
                                if (root.canExpand)
                                    root.expandRequested();
                            }
                        }
                    }

                    StyledText {
                        width: parent.width
                        visible: !root.headerOnly && root.privacyMode && !root.descriptionExpanded && root.hasBody
                        text: I18n.tr("Message Content", "notification privacy mode placeholder")
                        horizontalAlignment: Text.AlignLeft
                        font.pixelSize: NotificationMetrics.bodySize
                        color: Theme.onSurfaceVariant
                    }
                }
            }

            ClippingRectangle {
                id: imagePreview
                readonly property real thumbnailWidth: Math.min(NotificationMetrics.thumbnailSize, NotificationMetrics.thumbnailSize * contentImage.aspectRatio)
                readonly property real largeWidth: Math.min(parent.width, NotificationMetrics.imageMaxHeight * contentImage.aspectRatio)
                readonly property real largeY: messageBlock.textHeight + NotificationMetrics.contentSpacing
                x: (parent.width - width) * (I18n.isRtl ? root.imageReveal : 1 - root.imageReveal)
                y: messageBlock.thumbnailTop + (largeY - messageBlock.thumbnailTop) * root.imageReveal
                width: thumbnailWidth + (largeWidth - thumbnailWidth) * root.imageReveal
                height: width / contentImage.aspectRatio
                radius: Theme.cornerRadiusM
                color: "transparent"
                visible: root.contentImageShown

                Image {
                    id: contentImage
                    readonly property real aspectRatio: implicitWidth > 0 && implicitHeight > 0 ? implicitWidth / implicitHeight : 1
                    readonly property real decodeSize: root.persistImage || root.largeImage || root.imageReveal > 0 ? NotificationMetrics.imageDecodeSize : NotificationMetrics.thumbnailSize * 2
                    anchors.fill: parent
                    source: root.contentVisible || root.persistImage ? root.contentImageSource : ""
                    sourceSize: Qt.size(decodeSize, decodeSize)
                    asynchronous: true
                    retainWhileLoading: true
                    cache: !root.persistImage
                    smooth: true
                    fillMode: Image.Stretch
                    onStatusChanged: {
                        if (status === Image.Ready)
                            root.saveDisplayImage();
                    }
                }
            }
        }

        Item {
            id: actionsRow
            x: I18n.isRtl ? messageBlock.thumbnailReserve : 0
            width: parent.width - messageBlock.thumbnailReserve
            height: actions.implicitHeight || (root.reserveActionRow ? NotificationMetrics.reservedActionRowHeight : 0)
            visible: root.interactive && !root.headerOnly && root.showActions && (actionRepeater.count > 0 || root.reserveActionRow)
            transform: Translate {
                y: root.revealShift
            }

            Flow {
                id: actions
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: -NotificationMetrics.actionPadding
                spacing: Theme.spacingXS

                Repeater {
                    id: actionRepeater
                    model: root.showActions ? (root.notificationData?.actions || []) : []
                    DButton {
                        required property var modelData
                        required property int index
                        // Hidden, not filtered: keyboard (n) hints index the raw actions array.
                        visible: !(modelData.identifier === "default" && (modelData.text || "").trim() === "")
                        text: (modelData.text || I18n.tr("Open")) + (root.keyboardHints && index < 9 ? " (" + (index + 1) + ")" : "")
                        maximumWidth: actions.width
                        wrapText: true
                        buttonHeight: NotificationMetrics.actionHeight
                        horizontalPadding: NotificationMetrics.actionPadding
                        minimumWidth: 0
                        variant: "text"
                        onClicked: root.actionRequested(modelData)
                    }
                }
            }
        }
    }

    Loader {
        id: menuLoader
        active: false
        visible: false

        sourceComponent: NotificationMuteMenu {
            transientSurfaceTracker: root.transientSurfaceTracker
            notification: root.notificationData
            canClear: root.showDismiss
            onMuted: root.closeRequested()
            onClearRequested: root.dismissRequested()
        }
    }
}
