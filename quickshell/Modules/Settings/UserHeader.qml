pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    property string draftKey: ""
    property var parentModal: null
    property string settingKey: ""
    property var tags: []

    readonly property bool creating: draftKey === ""
    readonly property bool own: UsersService.isCurrentUser(draftKey)
    // Another user's image is staged under /run/user, which the BSDs don't have.
    readonly property bool editable: own || !UsersService.isBSD
    readonly property var user: UsersService.users.find(u => u.username === draftKey) ?? null
    readonly property string avatar: UsersService.draftValue(draftKey, "avatar")
    readonly property string username: creating ? UsersService.draftValue("", "username") : draftKey
    // The own name is known before the account list arrives.
    readonly property string fullName: UsersService.draftValue(draftKey, "gecos") || (own && !user ? UserInfoService.fullName : "")
    readonly property bool hasMenu: own || avatar !== ""
    readonly property real ringWidth: own ? Theme.avatarRingWidth : 0
    // DCircularImage insets the picture by 2 and centers the ring on that edge.
    readonly property real ringInset: ringWidth > 0 ? 2 + ringWidth / 2 : 0
    readonly property bool highlighted: settingKey !== "" && SettingsSearchService.highlightSection === settingKey
    readonly property int currentRing: rings.findIndex(ring => ring.value === SettingsData.avatarRing)
    property bool menuFromKeys: false

    readonly property var chips: {
        if (!user)
            return [];
        const list = [user.isAdmin ? {
                "icon": "shield_person",
                "text": I18n.tr("Administrator", "user account type"),
                "fill": Theme.secondaryContainer,
                "color": Theme.onSecondaryContainer
            } : {
                "icon": "person",
                "text": I18n.tr("Standard", "user account type")
            }];
        if (user.isGreeter)
            list.push({
                "icon": "login",
                "text": I18n.tr("Greeter", "noun, login screen settings page and greeter account badge")
            });
        if (UsersService.accountsReadable && user.lockKnown && user.locked)
            list.push({
                "icon": "lock",
                "text": I18n.tr("Locked", "badge on a user account that cannot log in"),
                "fill": Theme.errorContainer,
                "color": Theme.readableOnContainer(Theme.errorContainer, Theme.onErrorContainer)
            });
        return list;
    }

    readonly property var rings: [
        {
            "value": "none",
            "label": I18n.tr("None", "avatar ring color option")
        },
        {
            "value": "outline",
            "label": I18n.tr("Outline", "avatar ring color option")
        },
        {
            "value": "primary",
            "label": I18n.tr("Primary", "avatar ring color option")
        },
        {
            "value": "secondary",
            "label": I18n.tr("Secondary", "avatar ring color option")
        },
        {
            "value": "tertiary",
            "label": I18n.tr("Tertiary", "avatar ring color option")
        }
    ]

    function pickAvatar() {
        const key = draftKey;
        // The header can be gone by the time a file is picked.
        parentModal?.openProfileBrowser(undefined, path => {
            if (path !== UsersService.draftValue(key, "avatar"))
                UsersService.setDraftValue(key, "avatar", path);
        });
    }

    function openAvatarMenu(keyboard) {
        const point = avatarButton.mapToItem(root, avatarButton.width / 2, avatarButton.height + Theme.spacingXS);
        menuFromKeys = keyboard;
        // A row clicked last time would still hold focus and take Enter from the highlighted one.
        avatarMenu.contentItem.focus = true;
        avatarMenu.openAt(point.x, point.y);
        // The menu only gets its real width while opening.
        avatarMenu.x = point.x - avatarMenu.width / 2;
        if (keyboard)
            avatarMenu.highlightEdge(false);
    }

    // The popup hands focus back with a reason that draws no focus ring.
    function restoreKeyboardFocus() {
        if (!menuFromKeys || !avatarButton.activeFocus)
            return;
        avatarButton.focus = false;
        avatarButton.forceActiveFocus(Qt.TabFocusReason);
    }

    // A search opened by keyboard lands on the picture, not on whatever the page focused.
    onHighlightedChanged: {
        if (highlighted && (Window.activeFocusItem as T.Control)?.visualFocus)
            avatarButton.forceActiveFocus(Qt.TabFocusReason);
    }

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    width: parent?.width ?? 0
    implicitHeight: column.height

    SettingsSearchRegistration {
        target: root
        settingKey: root.settingKey
    }

    Rectangle {
        anchors.fill: parent
        visible: root.highlighted
        radius: Theme.groupedListOuterRadius
        color: SettingsMetrics.rowHighlightColor
    }

    Column {
        id: column

        width: parent.width
        topPadding: Theme.spacingS
        bottomPadding: Theme.spacingM

        Item {
            width: parent.width
            height: avatarButton.height

            DActionButton {
                id: avatarButton

                readonly property bool editing: hovered || visualFocus || avatarMenu.visible

                anchors.horizontalCenter: parent.horizontalCenter
                buttonSize: SettingsMetrics.headerAvatarSize
                // A draft needs the listed account.
                enabled: root.editable && (root.creating || root.user !== null)
                Accessible.role: root.hasMenu ? Accessible.ButtonMenu : Accessible.Button
                Accessible.name: I18n.tr("Select Profile Image", "profile image file browser title")
                Accessible.ignored: !root.editable
                tooltipText: root.hasMenu ? null : Accessible.name
                onClicked: {
                    if (root.hasMenu)
                        root.openAvatarMenu(visualFocus);
                    else
                        root.pickAvatar();
                }

                // Below the state layer so hover, press and focus tint the avatar
                DCircularImage {
                    z: -1
                    anchors.fill: parent
                    ringWidth: root.ringWidth
                    ringColor: Theme.avatarRingColor
                    // The file path stays the same when the image is replaced, so a cached image would go stale.
                    cacheImages: false
                    imageSource: PortalService.imageUrl(root.avatar)
                    fallbackIcon: "material:person"
                }

                Rectangle {
                    z: -1
                    anchors.fill: parent
                    anchors.margins: root.ringInset
                    radius: Theme.fullRadius(width, height)
                    color: Theme.withAlpha(Theme.scrimColor, Theme.scrimAlpha)
                    opacity: root.editable && avatarButton.editing ? 1 : 0
                    visible: opacity > 0

                    Behavior on opacity {
                        NumberAnimation {
                            duration: SettingsMetrics.fadeDuration
                        }
                    }

                    Column {
                        anchors.centerIn: parent
                        spacing: Theme.spacingXXS

                        DIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            name: "edit"
                            size: Theme.iconSizeLarge
                            color: Theme.contrastLight
                        }

                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: I18n.tr("Edit", "verb, shown on the profile picture while it is hovered")
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: Theme.fontWeightMedium
                            color: Theme.contrastLight
                        }
                    }
                }

                Rectangle {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: Theme.spacingXS
                    visible: root.editable && !avatarButton.editing
                    width: Theme.buttonHeightXS
                    height: width
                    radius: Theme.fullRadius(width, height)
                    color: Theme.secondaryContainer

                    DIcon {
                        anchors.centerIn: parent
                        name: "edit"
                        size: Theme.iconSizeSmall
                        color: Theme.onSecondaryContainer
                    }
                }
            }

            DActionButton {
                anchors.left: avatarButton.right
                anchors.leftMargin: Theme.spacingS
                anchors.verticalCenter: avatarButton.verticalCenter
                visible: UsersService.draftChanged(root.draftKey, "avatar")
                iconName: "undo"
                Accessible.name: I18n.tr("Discard", "undo an unsaved edit")
                Accessible.description: I18n.tr("Profile image", "user account form, avatar row title")
                onClicked: {
                    avatarButton.forceActiveFocus(visualFocus ? Qt.TabFocusReason : Qt.MouseFocusReason);
                    UsersService.revertDraftField(root.draftKey, "avatar");
                }
            }
        }

        StyledText {
            width: parent.width
            topPadding: Theme.spacingM
            text: root.fullName || root.username
            font.pixelSize: Theme.fontSizeXXLarge
            font.weight: Theme.fontWeightMedium
            color: Theme.surfaceText
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }

        StyledText {
            width: parent.width
            text: root.username
            font.pixelSize: Theme.fontSizeLarge
            color: Theme.surfaceVariantText
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }

        Item {
            width: parent.width
            height: chipFlow.height + Theme.spacingM
            visible: !root.creating

            Flow {
                id: chipFlow

                // A Flow can't center its items, so it is only as wide as they are.
                readonly property real itemsWidth: {
                    let total = -spacing;
                    for (let i = 0; i < children.length; i++) {
                        if (children[i].implicitWidth > 0)
                            total += children[i].implicitWidth + spacing;
                    }
                    return Math.ceil(total);
                }

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                width: Math.max(0, Math.min(parent.width, itemsWidth))
                // Held while the account list loads, so nothing below moves when it arrives.
                height: Math.max(implicitHeight, Theme.buttonHeightXS)
                spacing: Theme.spacingS

                Repeater {
                    model: root.chips

                    DDetailChip {
                        id: chip

                        required property var modelData

                        value: modelData.text
                        valueColor: modelData.color ?? Theme.surfaceVariantText
                        color: modelData.fill ?? SettingsMetrics.controlColor
                        radius: Theme.fullRadius(width, height)
                        border.width: 0

                        leading: DIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: chip.modelData.icon
                            size: Theme.iconSizeSmall
                            color: chip.valueColor
                        }
                    }
                }
            }
        }
    }

    DMenu {
        id: avatarMenu

        onClosed: Qt.callLater(root.restoreKeyboardFocus)

        DMenuItem {
            iconName: "image"
            text: I18n.tr("Select Profile Image", "profile image file browser title")
            onClicked: {
                avatarMenu.close();
                root.pickAvatar();
            }
        }

        DMenuItem {
            visible: root.avatar !== ""
            iconName: "close"
            text: I18n.tr("Clear", "remove the profile image")
            onClicked: {
                avatarMenu.close();
                UsersService.setDraftValue(root.draftKey, "avatar", "");
            }
        }

        DMenuDivider {
            visible: root.own
        }

        Column {
            width: parent?.width ?? 0
            visible: root.own
            LayoutMirroring.enabled: I18n.isRtl
            LayoutMirroring.childrenInherit: true

            Item {
                width: parent.width
                height: ringTitle.implicitHeight + Theme.spacingXS * 2

                StyledText {
                    id: ringTitle

                    anchors.left: parent.left
                    anchors.leftMargin: Theme.spacingM
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.tr("Avatar ring", "user accounts menu, colored ring around the profile picture")
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Theme.fontWeightMedium
                    color: Theme.primary
                }

                StyledText {
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.spacingM
                    anchors.verticalCenter: parent.verticalCenter
                    text: ringRow.namedRing?.label ?? ""
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                }
            }

            Row {
                id: ringRow

                property bool stepping: false
                // The highlighted swatch, else the one pointed at, else the applied one.
                readonly property var namedRing: {
                    let named = root.currentRing;
                    for (let i = 0; i < swatches.count; i++) {
                        const swatch = swatches.itemAt(i) as DMenuItem;
                        if (swatch?.highlighted)
                            return root.rings[i];
                        if (swatch?.hovered)
                            named = i;
                    }
                    return root.rings[named];
                }

                // Left and Right move inside the row, Up and Down leave it.
                function step(from, delta) {
                    stepping = true;
                    avatarMenu.highlight(swatches.itemAt((from + delta + swatches.count) % swatches.count));
                    stepping = false;
                }

                function leave(delta) {
                    const items = avatarMenu.navigableItems();
                    const first = items.indexOf(swatches.itemAt(0));
                    const next = delta < 0 ? first - 1 : first + swatches.count;
                    avatarMenu.highlight(items[(next + items.length) % items.length]);
                }

                width: parent.width

                Repeater {
                    id: swatches

                    model: root.rings

                    DMenuItem {
                        id: swatch

                        required property var modelData
                        required property int index
                        readonly property bool current: SettingsData.avatarRing === modelData.value
                        readonly property bool none: modelData.value === "none"

                        width: ringRow.width / root.rings.length
                        implicitWidth: implicitHeight
                        topRadius: Theme.cornerRadiusS
                        bottomRadius: Theme.cornerRadiusS
                        focusPolicy: Qt.NoFocus
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData.label
                        Accessible.description: ringTitle.text
                        Accessible.checkable: true
                        Accessible.checked: current
                        Accessible.onToggleAction: clicked()
                        onClicked: SettingsData.set("avatarRing", modelData.value)

                        // The menu only takes Left and Right for submenus, so the highlighted swatch takes focus to get them.
                        onHighlightedChanged: {
                            if (!highlighted) {
                                avatarMenu.contentItem.focus = true;
                                return;
                            }
                            // Coming from another row lands on the applied ring.
                            const applied = swatches.itemAt(root.currentRing);
                            if (!ringRow.stepping && !current && applied) {
                                avatarMenu.highlight(applied);
                                return;
                            }
                            forceActiveFocus(Qt.TabFocusReason);
                        }
                        Keys.onPressed: event => {
                            if (!highlighted)
                                return;
                            const forward = I18n.isRtl ? Qt.Key_Left : Qt.Key_Right;
                            switch (event.key) {
                            case Qt.Key_Left:
                            case Qt.Key_Right:
                                ringRow.step(index, event.key === forward ? 1 : -1);
                                break;
                            case Qt.Key_Up:
                            case Qt.Key_K:
                                ringRow.leave(-1);
                                break;
                            case Qt.Key_Down:
                            case Qt.Key_J:
                                ringRow.leave(1);
                                break;
                            default:
                                return;
                            }
                            event.accepted = true;
                        }

                        DColorSwatch {
                            anchors.centerIn: parent
                            width: Theme.iconSizeLarge
                            height: width
                            swatchColor: {
                                if (swatch.none)
                                    return swatch.current ? Theme.selectedContainer : Theme.surfaceContainer;
                                return swatch.modelData.value === "outline" ? Theme.surfaceVariant : Theme.roleColor(swatch.modelData.value);
                            }

                            DIcon {
                                anchors.centerIn: parent
                                visible: swatch.none || swatch.current
                                name: swatch.none ? "block" : "check"
                                size: Theme.iconSizeSmall
                                color: {
                                    if (!swatch.none)
                                        return swatch.modelData.value === "outline" ? Theme.surfaceText : Theme.surface;
                                    return swatch.current ? Theme.onSelectedContainer : Theme.surfaceVariantText;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
