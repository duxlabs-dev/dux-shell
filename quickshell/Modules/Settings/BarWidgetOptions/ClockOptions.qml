import QtQuick
import qs.Common
import qs.Modules.Settings.Widgets
import qs.DCommon.Widgets
import "../../../Common/TimezoneData.js" as TimezoneData

Column {
    id: root

    property var page: null
    property string newTimezoneLabel: ""
    property string searchQuery: ""
    property string tzSheetMode: "tooltip"
    property int renamingIndex: -1

    readonly property string secondaryTimezone: (root.page?.value("clockSecondaryTimezone") ?? "").trim()
    readonly property string secondaryTimezoneLabel: (root.page?.value("clockSecondaryTimezoneLabel") ?? "").trim()
    readonly property var tooltipTimezones: root.page?.value("clockTooltipTimezones") ?? []
    readonly property var filteredTimezones: {
        const q = searchQuery.trim().toLowerCase();
        if (!q)
            return TimezoneData.TIMEZONES;
        return TimezoneData.TIMEZONES.filter(entry => entry.label.toLowerCase().includes(q) || entry.id.toLowerCase().includes(q));
    }

    // The clock shows no tooltip while its bar opens popouts on hover.
    readonly property string tooltipReason: {
        if (root.page.dockHosted)
            return "";
        return SettingsData.barOpensPopoutsOnHover(SettingsData.getBarConfig(root.page.barId)) ? SettingsReason.disabledBy(SettingsReason.path(I18n.tr("General", "adjective, settings page and section title for general options"), I18n.tr("Hover popouts"))) : "";
    }

    width: parent?.width ?? 0
    spacing: Theme.spacingL

    function openTimezoneSheet(mode) {
        root.tzSheetMode = mode;
        root.searchQuery = "";
        root.newTimezoneLabel = mode === "secondary" ? root.secondaryTimezoneLabel : "";
        tzSheet.opened = true;
    }

    function setTooltipTimezones(list) {
        root.page.set("clockTooltipTimezones", list);
    }

    function pickTimezone(timeZone) {
        const tz = (timeZone || "").trim();
        if (!tz)
            return;
        if (root.tzSheetMode === "secondary") {
            root.page.setMany({
                "clockSecondaryTimezone": tz,
                "clockSecondaryTimezoneLabel": newTimezoneLabel.trim()
            });
            root.newTimezoneLabel = "";
            tzSheet.opened = false;
            return;
        }
        const updated = tooltipTimezones.slice();
        updated.push({
            "label": newTimezoneLabel.trim(),
            "timeZone": tz
        });
        setTooltipTimezones(updated);
        root.newTimezoneLabel = "";
        tzSheet.opened = false;
    }

    function clearSecondaryTimezone() {
        root.page.setMany({
            "clockSecondaryTimezone": "",
            "clockSecondaryTimezoneLabel": ""
        });
    }

    function removeTimezone(index) {
        if (root.renamingIndex === index)
            root.renamingIndex = -1;
        else if (index < root.renamingIndex)
            root.renamingIndex -= 1;
        const updated = tooltipTimezones.slice();
        updated.splice(index, 1);
        setTooltipTimezones(updated);
    }

    function reorderTimezones(indices) {
        root.renamingIndex = -1;
        const reordered = [];
        for (let i = 0; i < indices.length; i++) {
            const item = tooltipTimezones[indices[i]];
            if (item !== undefined)
                reordered.push(item);
        }
        setTooltipTimezones(reordered);
    }

    function commitRename(index, newLabel) {
        root.renamingIndex = -1;
        if (index < 0 || index >= tooltipTimezones.length)
            return;
        const { timeZone } = TimezoneData.normalizeEntry(tooltipTimezones[index]);
        if (!timeZone)
            return;
        const updated = tooltipTimezones.slice();
        updated[index] = {
            "label": (newLabel || "").trim(),
            "timeZone": timeZone
        };
        setTooltipTimezones(updated);
    }

    SettingsCard {
        settingKey: "barWidgetClock"

        SettingsToggleRow {
            text: I18n.tr("Compact mode")
            checked: root.page.value("clockCompactMode")
            onToggled: checked => root.page.set("clockCompactMode", checked)
        }

        SettingsButtonGroupRow {
            resetStore: root.page
            resetKeys: ["clockDateOrder"]
            text: I18n.tr("Order", "noun, clock widget option for time and date order")
            disabledReason: root.page.value("clockCompactMode") ? SettingsReason.disabledBy(I18n.tr("Compact mode")) : ""
            model: [I18n.tr("Time first"), I18n.tr("Date first")]
            currentIndex: root.page.value("clockDateOrder") === "dateFirst" ? 1 : 0
            onSelectionChanged: (index, selected) => {
                if (!selected)
                    return;
                root.page.set("clockDateOrder", index === 1 ? "dateFirst" : "timeFirst");
            }
        }

        SettingsToggleRow {
            text: I18n.tr("Show time zone", "clock widget option: show the local time zone abbreviation next to the time")
            checked: root.page.value("clockShowTimezone")
            onToggled: checked => root.page.set("clockShowTimezone", checked)
        }

        SettingsRow {
            resetStore: root.page
            resetKeys: ["clockSecondaryTimezone", "clockSecondaryTimezoneLabel"]
            title: I18n.tr("Secondary time zone", "clock widget option: show a second time zone inline next to the local time")
            subtitle: {
                if (!root.secondaryTimezone)
                    return I18n.tr("None", "no secondary time zone selected");
                return root.secondaryTimezoneLabel ? "%1 (%2)".arg(root.secondaryTimezoneLabel).arg(root.secondaryTimezone) : root.secondaryTimezone;
            }

            DButton {
                id: secondaryTzBtn
                text: root.secondaryTimezone ? I18n.tr("Edit") : I18n.tr("Select")
                buttonHeight: Theme.buttonHeightXS
                onClicked: root.openTimezoneSheet("secondary")
            }

            SettingsDeleteButton {
                visible: root.secondaryTimezone.length > 0
                Accessible.name: I18n.tr("Clear")
                onClicked: root.clearSecondaryTimezone()
            }
        }

        SettingsTextFieldRow {
            readonly property string savedLabel: root.secondaryTimezoneLabel

            resetStore: root.page
            resetKeys: ["clockSecondaryTimezoneLabel"]
            text: I18n.tr("Label (optional)", "optional short label for the inline secondary time zone")
            visible: root.secondaryTimezone.length > 0
            alwaysFloatLabel: true
            placeholderText: root.secondaryTimezone === "UTC" ? "UTC" : I18n.tr("Default")
            value: savedLabel
            onSavedLabelChanged: value = savedLabel
            onEditingFinished: value => root.page.set("clockSecondaryTimezoneLabel", value.trim())
        }

        SettingsToggleRow {
            text: I18n.tr("Notification badge", "clock widget option: unread notification count next to the time")
            checked: root.page.value("clockNotificationBadge")
            onToggled: checked => root.page.set("clockNotificationBadge", checked)
        }

        SettingsDropdownRow {
            readonly property var actions: ["dash", "settings", "command", "none"]

            resetStore: root.page
            resetKeys: ["clockClickAction"]
            text: I18n.tr("Click action", "clock widget option: what clicking the clock opens")
            options: [I18n.tr("Dashboard"), I18n.tr("Region", "settings page name for language, formats and location"), I18n.tr("Custom command"), I18n.tr("None", "bar click action")]
            currentValue: options[actions.indexOf(root.page.value("clockClickAction"))] ?? options[0]
            onValueChanged: value => root.page.set("clockClickAction", actions[options.indexOf(value)] ?? "dash")
        }

        SettingsTextFieldRow {
            resetStore: root.page
            resetKeys: ["clockClickCommand"]
            text: I18n.tr("Custom command")
            visible: root.page.value("clockClickAction") === "command"
            placeholderText: "gnome-clocks"
            value: root.page.value("clockClickCommand")
            onEditingFinished: value => root.page.set("clockClickCommand", value.trim())
        }

        SettingsDateFormatRow {
            tags: ["clock", "date", "format", "bar"]
            settingKey: "clockDateFormat"
            text: I18n.tr("Date format", "date format setting label")
            description: I18n.tr("Applies to all bar clocks", "clock widget date format note") + " · " + preview
            format: SettingsData.clockDateFormat
            defaultLabel: I18n.tr("Follow region", "date format option: use the Region page's date format")
            defaultFormat: SettingsData.effectiveRegionDateFormat
            placeholderText: I18n.tr("Enter custom top bar format (e.g., ddd MMM d)")
            onFormatPicked: format => SettingsData.set("clockDateFormat", format)
        }

        SettingsNavRow {
            iconName: "globe"
            title: I18n.tr("Region", "settings page name for language, formats and location")
            hint: SettingsTabs.page("region")?.hint ?? ""
            onClicked: keyboard => root.page.parentModal?.navigateTo("region", keyboard)
        }
    }

    SettingsCard {
        settingKey: "barWidgetClockTooltipTimezones"
        tags: ["clock", "timezone", "time zone", "tooltip", "world"]
        iconName: "public"
        title: I18n.tr("Tooltip time zones", "card title, clock widget hover tooltip time zones")

        headerActions: DButton {
            id: addTzBtn
            enabled: root.tooltipReason === ""
            text: I18n.tr("Add")
            iconName: "add"
            buttonHeight: Theme.buttonHeightXS
            onClicked: root.openTimezoneSheet("tooltip")
        }

        SettingsRow {
            enabled: root.tooltipReason === ""
            subtitle: root.tooltipReason || I18n.tr("Show additional time zones when hovering the clock, e.g. \"UTC\" or \"Asia/Tokyo\"", "explains the clock tooltip time zones list")
        }

        SettingsReorderList {
            id: tzReorderList
            enabled: root.tooltipReason === ""
            visible: root.tooltipTimezones.length > 0
            model: root.tooltipTimezones
            onReordered: indices => root.reorderTimezones(indices)

            delegate: SettingsReorderRow {
                id: tzRow
                required property var modelData
                readonly property var normalized: TimezoneData.normalizeEntry(modelData)
                readonly property string timeZone: normalized.timeZone
                readonly property string label: normalized.label

                reorderList: tzReorderList
                title: label || timeZone
                subtitle: label ? timeZone : ""

                body: Loader {
                    width: parent.width
                    height: active ? implicitHeight : 0
                    active: root.renamingIndex === tzRow.index
                    visible: active && !tzRow.dragging
                    sourceComponent: Row {
                        width: parent.width
                        spacing: Theme.spacingS

                        DTextField {
                            id: inlineLabelField
                            width: parent.width - confirmRenameBtn.width - parent.spacing
                            outlined: true
                            labelText: I18n.tr("Label", "tooltip time zone display label")
                            placeholderText: tzRow.timeZone
                            text: tzRow.label
                            Component.onCompleted: {
                                forceActiveFocus();
                                selectAll();
                            }
                            Keys.onEscapePressed: root.renamingIndex = -1
                            onAccepted: root.commitRename(tzRow.index, text)
                        }

                        DActionButton {
                            id: confirmRenameBtn
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: "check"
                            tooltipText: I18n.tr("Save")
                            Accessible.name: I18n.tr("Save")
                            onClicked: root.commitRename(tzRow.index, inlineLabelField.text)
                        }
                    }
                }

                DActionButton {
                    iconName: root.renamingIndex === tzRow.index ? "close" : "edit"
                    tooltipText: root.renamingIndex === tzRow.index ? I18n.tr("Cancel") : I18n.tr("Rename")
                    Accessible.name: tooltipText
                    onClicked: root.renamingIndex = root.renamingIndex === tzRow.index ? -1 : tzRow.index
                }

                SettingsDeleteButton {
                    Accessible.name: I18n.tr("Remove")
                    onClicked: root.removeTimezone(tzRow.index)
                }
            }
        }

        SettingsEmptyRow {
            visible: root.tooltipTimezones.length === 0
            text: I18n.tr("No tooltip time zones", "empty state, clock tooltip time zones list")
        }
    }

    DBottomSheet {
        id: tzSheet

        parent: root.page?.parentModal?.dialogHostFor(root.page) ?? root.page?.parentModal ?? root
        title: root.tzSheetMode === "secondary" ? I18n.tr("Secondary time zone", "bottom sheet title for selecting an inline secondary time zone") : I18n.tr("Add time zone", "bottom sheet title for selecting a time zone")
        returnFocusItem: root.tzSheetMode === "secondary" ? secondaryTzBtn : addTzBtn
        initialFocusItem: tzSearchField
        onDismissRequested: opened = false

        Column {
            width: parent.width
            spacing: Theme.spacingM

            DSearchField {
                id: tzSearchField
                width: parent.width
                placeholderText: I18n.tr("Search city or time zone...", "search field placeholder in time zone picker")
                text: root.searchQuery
                onTextChanged: root.searchQuery = text
            }

            DTextField {
                width: parent.width
                outlined: true
                labelText: I18n.tr("Label (optional)", "optional short label for a tooltip time zone")
                placeholderText: root.tzSheetMode === "secondary" ? "UTC" : "Tokyo"
                text: root.newTimezoneLabel
                onTextChanged: root.newTimezoneLabel = text
            }

            DListView {
                width: parent.width
                height: Theme.listItemHeight * 7
                clip: true
                model: root.filteredTimezones

                delegate: DListItem {
                    id: tzPickItem
                    required property var modelData

                    width: ListView.view.width
                    height: Theme.listItemHeight
                    onClicked: root.pickTimezone(tzPickItem.modelData.id)

                    StyledText {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: Theme.spacingM
                        anchors.rightMargin: Theme.spacingM
                        anchors.verticalCenter: parent.verticalCenter
                        text: tzPickItem.modelData.label
                        font.pixelSize: Theme.fontSizeMedium
                        color: tzPickItem.contentColor
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
