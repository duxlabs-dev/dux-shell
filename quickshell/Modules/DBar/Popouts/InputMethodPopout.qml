import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets

DPopout {
    id: root

    property var triggerScreen: null
    property var groupNames: []
    property string activeGroup: ""
    property var groupItems: []
    property var catalog: ({})

    // fcitx5 only exports its status area actions (e.g. Hangul/Hanja) in the tray menu, after the IMs and before
    // the fixed Restart / Settings / Exit entries.
    readonly property var menuEntries: menuOpener.children ? menuOpener.children.values : []
    readonly property var actionEntries: menuEntries.slice(0, Math.max(0, menuEntries.length - 3)).filter(entry => !entry.isSeparator && !entry.hasChildren && entry.buttonType !== 2)

    layerNamespace: "dms:input-method"
    popupWidth: Theme.iconButtonSize * 8
    popupHeight: contentLoader.item ? contentLoader.item.implicitHeight : 0
    triggerWidth: Theme.iconButtonSize
    positioning: ""
    screen: triggerScreen
    shouldBeVisible: false

    function prepareForTrigger() {
        refresh();
    }

    function refresh() {
        if (!Fcitx5Service.configurable)
            return;
        Fcitx5Service.request("availableIMs", null, (result, error) => {
            if (error || !result)
                return;
            const map = {};
            for (const im of result.inputMethods)
                map[im.uniqueName] = im;
            root.catalog = map;
        }, true);
        Fcitx5Service.request("getGroups", null, (result, error) => {
            if (error || !result)
                return;
            root.groupNames = result.groups;
            root.activeGroup = result.current;
            root.loadGroup(result.current);
        }, true);
    }

    function loadGroup(name) {
        Fcitx5Service.request("getGroup", {
            "name": name
        }, (result, error) => {
            if (error || !result)
                return;
            root.groupItems = result.items;
        }, true);
    }

    function imName(unique) {
        return Fcitx5Service.displayName(catalog[unique]?.name, unique);
    }

    function selectIM(name) {
        Fcitx5Service.request("setCurrentIM", {
            "name": name
        }, (result, error) => {
            if (error)
                return;
            Fcitx5Service.currentIM = name;
            root.close();
        });
    }

    function selectGroup(name) {
        if (name === activeGroup)
            return;
        Fcitx5Service.request("switchGroup", {
            "name": name
        }, (result, error) => {
            if (error)
                return;
            root.refresh();
            Fcitx5Service.resolve();
        });
    }

    onBackgroundClicked: close()

    QsMenuOpener {
        id: menuOpener

        menu: root.shouldBeVisible ? (Fcitx5Service.fcitxItem?.menu ?? null) : null
    }

    content: Component {
        Item {
            implicitHeight: contentColumn.implicitHeight + PopoutMetrics.contentPadding * 2
            focus: true

            Keys.onPressed: event => {
                if (event.key !== Qt.Key_Escape)
                    return;
                root.close();
                event.accepted = true;
            }

            Column {
                id: contentColumn

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: PopoutMetrics.contentPadding
                spacing: PopoutMetrics.contentGap

                DDropdown {
                    width: parent.width
                    dropdownWidth: width
                    visible: root.groupNames.length > 1
                    options: root.groupNames
                    optionValues: root.groupNames
                    currentValue: root.activeGroup
                    Accessible.name: I18n.tr("Group", "fcitx5 input method group")
                    onValueChanged: value => root.selectGroup(value)
                }

                Column {
                    id: imList

                    width: parent.width
                    spacing: Theme.groupedListGap

                    Repeater {
                        id: imRepeater

                        model: root.groupItems

                        DListItem {
                            required property var modelData
                            required property int index

                            width: imList.width
                            isSelected: modelData.name === Fcitx5Service.currentIM
                            firstInGroup: index === 0
                            lastInGroup: index === imRepeater.count - 1
                            Accessible.name: root.imName(modelData.name)
                            onClicked: root.selectIM(modelData.name)

                            StyledText {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: Theme.spacingL
                                anchors.rightMargin: Theme.spacingL
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.imName(parent.modelData.name)
                                font.pixelSize: Theme.fontSizeMedium
                                color: parent.contentColor
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                Column {
                    id: actionList

                    width: parent.width
                    visible: root.actionEntries.length > 0
                    spacing: Theme.groupedListGap

                    Repeater {
                        id: actionRepeater

                        model: root.actionEntries

                        DListItem {
                            required property var modelData
                            required property int index

                            width: actionList.width
                            enabled: modelData.enabled
                            isSelected: modelData.buttonType !== 0 && modelData.checkState === 2
                            firstInGroup: index === 0
                            lastInGroup: index === actionRepeater.count - 1
                            Accessible.name: modelData.text
                            onClicked: modelData.triggered()

                            StyledText {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: Theme.spacingL
                                anchors.rightMargin: Theme.spacingL
                                anchors.verticalCenter: parent.verticalCenter
                                text: parent.modelData.text
                                font.pixelSize: Theme.fontSizeMedium
                                color: parent.contentColor
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                DListItem {
                    width: parent.width
                    visible: Fcitx5Service.configurable
                    Accessible.name: I18n.tr("Input method settings", "button in the input method bar popout")
                    onClicked: {
                        root.close();
                        PopoutService.openSettingsWithTab("fcitx5");
                    }

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.spacingL
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingS

                        DIcon {
                            name: "settings"
                            size: Theme.iconSizeSmall
                            color: parent.parent.contentColor
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            text: I18n.tr("Input method settings", "button in the input method bar popout")
                            font.pixelSize: Theme.fontSizeMedium
                            color: parent.parent.contentColor
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }
        }
    }
}
