pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Modals.DLauncherV2
import qs.Widgets as Widgets
import "../../../Common/htmlElide.js" as HtmlElide
import "../ControllerUtils.js" as ControllerUtils
import "../LiveSections.js" as Live

DListItem {
    id: root

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    property real iconMargins: 0
    property real iconFallbackLeftMargin: 0
    property real iconFallbackRightMargin: 0
    property real iconFallbackBottomMargin: 0
    property real iconMaterialSizeAdjustment: Theme.spacingM
    property real iconUnicodeScale: Theme.fontSizeXLarge / Theme.iconSizeLarge
    property real iconSize: LauncherMetrics.iconSize
    // Dense keeps file paths and setting categories: those names repeat across folders and pages
    property bool showDescription: ((SettingsData.dankLauncherV2ShowAppDescriptions || item?.type !== "app") && Theme.densityLevel > -2) || item?.type === "file" || item?.type === "setting"
    property var item: null
    property var controller: null
    property int flatIndex: -1

    signal rightClicked(real mouseX, real mouseY)

    Accessible.name: item?.name ?? ""
    Accessible.description: item?.subtitle ?? ""
    onContextMenuRequested: (mouseX, mouseY) => {
        const pos = mapToItem(null, mouseX, mouseY);
        rightClicked(pos.x, pos.y);
    }
    onPointerMoved: {
        if (controller)
            controller.keyboardNavigationActive = false;
    }

    readonly property string iconValue: {
        if (!item)
            return "";
        switch (item.iconType) {
        case "material":
        case "nerd":
            return "material:" + (item.icon || "apps");
        case "unicode":
            return "unicode:" + (item.icon || "");
        case "image":
        default:
            return item.icon || "";
        }
    }
    readonly property string previewSource: {
        const data = item?.data;
        const raw = data?.imageUrl || data?.imagePath || "";
        if (!raw || !raw.startsWith("/"))
            return raw;
        return "file://" + raw;
    }
    readonly property bool hasClipboardPreview: item?.type === "clipboard" && !!item?.data?.isImage && String(item?.data?.mimeType ?? "").startsWith("image/")
    readonly property string filePreviewPath: (item?.type === "file" && !item?.data?.is_dir) ? (item?.data?.path || item?.id || "") : ""
    readonly property bool hasFilePreview: filePreviewPath.length > 0 && ControllerUtils.isPreviewableMedia(filePreviewPath)
    readonly property bool isFolder: item?.type === "folder"
    readonly property bool showLeadingIcon: isFolder || ((SettingsData.dankLauncherV2ShowAppIcons || item?.type !== "app") && !(item?.type === "dmenu" && item?.data?.nonSelectable && !item?.icon))
    readonly property int folderMemberCount: item?.data?.members?.length ?? 0
    readonly property string subtitleText: {
        if (!isFolder)
            return item?.subtitle ?? "";
        if (folderMemberCount === 1)
            return I18n.tr("%1 app", "launcher folder member count, singular, %1 is 1").arg(folderMemberCount);
        return I18n.tr("%1 apps", "launcher folder member count, plural, %1 is a number").arg(folderMemberCount);
    }

    width: parent?.width ?? Theme.fieldDefaultWidth
    height: LauncherMetrics.rowHeight
    opacity: (root.item?.type === "dmenu" && root.item?.data?.nonSelectable) ? 0.5 : 1.0

    AppIconRenderer {
        id: iconRenderer
        width: root.iconSize
        height: root.iconSize
        anchors.left: parent.left
        anchors.leftMargin: LauncherMetrics.rowPadding
        anchors.verticalCenter: parent.verticalCenter
        visible: !root.isFolder && root.showLeadingIcon && !filePreviewLoader.visible
        iconValue: root.isFolder ? "" : root.iconValue
        iconMargins: root.iconMargins
        fallbackLeftMargin: root.iconFallbackLeftMargin
        fallbackRightMargin: root.iconFallbackRightMargin
        fallbackBottomMargin: root.iconFallbackBottomMargin
        unicodeIconScale: root.iconUnicodeScale
        fallbackRadius: Theme.fullRadius(width, height)
        fallbackBackgroundColor: Theme.primaryContainer
        fallbackTextColor: Theme.onPrimaryContainer
        iconSize: root.iconSize
        fallbackText: (root.item?.name?.length > 0) ? root.item.name.charAt(0).toUpperCase() : "?"
        materialIconSizeAdjustment: root.iconMaterialSizeAdjustment
        iconColor: root.contentColor
    }

    Loader {
        anchors.fill: iconRenderer
        active: root.isFolder
        visible: active
        sourceComponent: Widgets.AppFolderIcon {
            members: root.item?.data?.members ?? []
            materialIcon: root.item?.icon ?? ""
        }
    }

    Loader {
        id: filePreviewLoader
        anchors.fill: iconRenderer
        active: root.hasFilePreview && root.showLeadingIcon
        visible: active && (item?.previewReady ?? false)
        sourceComponent: FileLauncherPreview {
            filePath: root.filePreviewPath
        }
    }

    Item {
        id: textColumn
        anchors.left: root.showLeadingIcon ? iconRenderer.right : parent.left
        anchors.leftMargin: LauncherMetrics.rowPadding
        anchors.right: rightContent.left
        anchors.rightMargin: rightContent.width > 0 ? Theme.spacingM : 0
        anchors.verticalCenter: parent.verticalCenter
        height: nameText.implicitHeight + (subText.visible ? subText.height + Theme.spacingXXS : 0)

        StyledText {
            id: nameText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            text: root.item?._hName ?? root.item?.name ?? ""
            // RichText ignores elide and maximumLineCount, so only dmenu markup rows get it.
            textFormat: !root.item?._hRich ? Text.PlainText : root.item.data?.markup ? Text.RichText : Text.StyledText
            font.pixelSize: Theme.fontSizeLarge
            font.weight: (root.item?.type === "dmenu" && root.item?.data?.urgent) ? Theme.fontWeightBold : Theme.fontWeightMedium
            font.family: Theme.fontFamily
            color: (root.item?.type === "dmenu" && root.item?.data?.urgent) ? Theme.error : root.item?.data?.active ? Theme.primary : root.contentColor
            wrapMode: Text.WordWrap
            maximumLineCount: 1
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignLeft
        }

        StyledTextMetrics {
            id: subProbe
            font.pixelSize: Theme.fontSizeSmall
            elide: Qt.ElideRight
            elideWidth: textColumn.width
            text: root.item?._hRich ? HtmlElide.stripHtmlTags(root.item?._hSub ?? "") : ""
        }

        readonly property int _richBudget: {
            if (!subProbe.text)
                return 0;
            var e = subProbe.elidedText;
            return e.endsWith("…") ? e.length - 1 : e.length;
        }

        StyledText {
            id: subText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: nameText.bottom
            anchors.topMargin: Theme.spacingXXS
            text: root.item?._hRich ? HtmlElide.elideRichText(root.item._hSub ?? "", textColumn._richBudget) : root.subtitleText
            textFormat: !root.item?._hRich ? Text.PlainText : root.item.data?.markup ? Text.RichText : Text.StyledText
            font.pixelSize: Theme.fontSizeSmall
            font.family: Theme.fontFamily
            color: root.supportingContentColor
            wrapMode: Text.WordWrap
            maximumLineCount: 1
            elide: Text.ElideRight
            visible: root.showDescription && root.subtitleText.length > 0
            horizontalAlignment: Text.AlignLeft
        }
    }

    Row {
        id: rightContent
        anchors.right: parent.right
        anchors.rightMargin: LauncherMetrics.rowPadding
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.spacingS

        DIcon {
            name: "push_pin"
            size: Theme.iconSizeSmall
            color: root.contentColor
            visible: root.item?.pinned === true
            anchors.verticalCenter: parent.verticalCenter
        }

        DIcon {
            name: root.item?.data?.checked ? "check_box" : "check_box_outline_blank"
            filled: root.item?.data?.checked === true
            size: Theme.iconSizeSmall
            color: root.item?.data?.checked ? Theme.primary : root.contentColor
            visible: root.item?.type === "dmenu" && root.controller?.dmenuMultiSelect === true
            anchors.verticalCenter: parent.verticalCenter
        }

        Image {
            id: previewImage
            width: LauncherMetrics.previewWidth
            height: LauncherMetrics.previewHeight
            visible: root.previewSource.length > 0 && !root.hasClipboardPreview && !root.hasFilePreview
            source: visible ? root.previewSource : ""
            asynchronous: true
            sourceSize: Qt.size(DCommon.Paths.iconLoadSize(previewImage.source, width, Screen.devicePixelRatio), DCommon.Paths.iconLoadSize(previewImage.source, height, Screen.devicePixelRatio))
            fillMode: Image.PreserveAspectFit
            anchors.verticalCenter: parent.verticalCenter
        }

        Loader {
            active: root.hasClipboardPreview
            visible: active
            width: active ? LauncherMetrics.previewWidth : 0
            height: root.iconSize
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: ClipboardLauncherPreview {
                entry: root.item?.data ?? null
            }
        }

        Loader {
            id: allModeToggle
            active: root.item?.type === "plugin_browse" && !Live.isLive(root.item.section)
            visible: active
            width: active ? Theme.buttonHeightXS : 0
            height: Theme.buttonHeightXS
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: Rectangle {
                id: toggleButton
                Accessible.role: Accessible.Button
                Accessible.name: toggleButton.isAllowed ? I18n.tr("Hide") : I18n.tr("Show")
                readonly property alias hovered: allModeToggleArea.containsMouse
                readonly property string pluginId: root.item?.data?.pluginId ?? ""
                readonly property bool isAllowed: {
                    SettingsData.launcherPluginVisibility;
                    return pluginId.length > 0 && SettingsData.getPluginAllowWithoutTrigger(pluginId);
                }
                radius: Theme.fullRadius(width, height)
                color: allModeToggleArea.containsMouse ? Theme.surfaceHover : Theme.withAlpha(Theme.surfaceHover, 0)

                DIcon {
                    anchors.centerIn: parent
                    name: toggleButton.isAllowed ? "visibility" : "visibility_off"
                    size: Theme.chipIconSize
                    color: toggleButton.isAllowed ? Theme.primary : Theme.onSurfaceVariant
                }

                MouseArea {
                    id: allModeToggleArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!toggleButton.pluginId)
                            return;
                        SettingsData.setPluginAllowWithoutTrigger(toggleButton.pluginId, !toggleButton.isAllowed);
                    }
                }
            }
        }

        Rectangle {
            visible: !!root.item?.type && root.item.type !== "app" && root.item.type !== "folder" && root.item.type !== "plugin_browse" && root.item.type !== "dmenu" && !Live.isLive(root.item.section)
                && (!root.controller?.activePluginName || (root.item.badgeLabel ?? "").length > 0)
            width: typeBadge.implicitWidth + Theme.spacingS * 2
            height: Theme.iconSizeMedium
            radius: Theme.fullRadius(width, height)
            color: Theme.chipSurface
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                id: typeBadge
                font.weight: Theme.fontWeightMedium
                anchors.centerIn: parent
                text: {
                    if (!root.item)
                        return "";
                    if ((root.item.badgeLabel ?? "").length > 0)
                        return root.item.badgeLabel;
                    switch (root.item.type) {
                    case "plugin":
                        return I18n.tr("Plugin", "noun, item type label and fallback plugin name");
                    case "setting":
                        return I18n.tr("Setting", "noun, singular, launcher result type badge");
                    case "clipboard":
                        return I18n.tr("Clipboard");
                    case "file":
                        return root.item.data?.is_dir ? I18n.tr("Folder", "noun, launcher result type label for a directory") : I18n.tr("File", "noun, launcher result type badge, also printer device class");
                    default:
                        return "";
                    }
                }
                font.pixelSize: Theme.fontSizeSmall
                color: root.supportingContentColor
            }
        }

        DIcon {
            visible: root.isFolder
            anchors.verticalCenter: parent.verticalCenter
            name: I18n.isRtl ? "chevron_left" : "chevron_right"
            size: Theme.iconSizeSmall
            color: root.supportingContentColor
        }

        SourceBadge {
            anchors.verticalCenter: parent.verticalCenter
            source: root.item?.type === "app" ? (root.item.source || "") : ""
            glyphSize: Theme.iconSizeSmall
        }
    }
}
