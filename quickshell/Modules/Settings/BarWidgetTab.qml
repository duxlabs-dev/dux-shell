pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../DBar/OverflowLayout.js" as OverflowLayout

Item {
    id: root

    property var parentModal: null

    // The options files read these through `page`
    readonly property string barId: widget.barId
    readonly property bool dockHosted: widget.dockHosted
    readonly property var entry: widget.entry
    readonly property string widgetType: widget.widgetType
    readonly property bool pillShown: widget.pillShown
    readonly property bool vertical: widget.vertical
    readonly property var store: widget.store
    readonly property var appStore: widget.appStore

    function value(key) {
        return widget.value(key);
    }

    function set(key, newValue) {
        widget.set(key, newValue);
    }

    function setMany(updates) {
        widget.setMany(updates);
    }

    function isDefault(keys) {
        return widget.isDefault(keys);
    }

    function resetToDefault(keys) {
        widget.resetToDefault(keys);
    }

    BarWidgetState {
        id: widget
    }

    function load() {
        const file = root.dockHosted && BarWidgetCatalog.get(widgetType)?.barOnly ? "" : BarWidgetCatalog.optionsFile(widgetType);
        if (!file) {
            optionsLoader.source = "";
            return;
        }
        optionsLoader.setSource("BarWidgetOptions/" + file, {
            "page": root
        });
    }

    // A pill titled by its devices follows edits to them.
    onEntryChanged: {
        const info = BarWidgetCatalog.entryInfo(entry) ?? (widgetType === "sysmon" ? BarWidgetCatalog.get("sysmon") : null);
        if (!info)
            return;
        SettingsUiState.selectedWidgetTitle = info.text;
        SettingsUiState.selectedWidgetDescription = info.description;
    }
    onWidgetTypeChanged: load()
    Component.onCompleted: load()

    SettingsPage {
        SettingsDeferred {
            when: root.widgetType === "weather" // search: false

            SettingsCard {
                title: I18n.tr("Weather")

                SettingsNavRow {
                    title: I18n.tr("Weather")
                    iconName: "partly_cloudy_day"
                    onClicked: keyboard => root.parentModal?.navigateTo("weather", keyboard)
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                settingKey: "barWidgetGeneral"

                SettingsToggleRow {
                    iconName: SettingsUiState.selectedWidgetIcon
                    text: root.dockHosted ? I18n.tr("Show in dock") : I18n.tr("Show in bar")
                    description: SettingsUiState.selectedWidgetDescription
                    checked: root.entry?.enabled !== false
                    onToggled: checked => root.set("enabled", checked)
                }

                SettingsDropdownRow {
                    readonly property string sectionMode: widget.sectionAutoOverflow ? "auto" : "bar"
                    readonly property var placementValues: ["section"].concat(["auto", "bar", "always"].filter(mode => mode !== sectionMode))
                    readonly property var placementLabels: [sectionMode].concat(placementValues.slice(1)).map(mode => mode === "auto" ? I18n.tr("Auto") : mode === "bar" ? I18n.tr("Keep in Bar") : I18n.tr("Always in overflow", "bar widget placement option, the widget always lives in the overflow menu"))
                    readonly property string placementValue: root.value("overflowMode") === sectionMode ? "section" : root.value("overflowMode")

                    visible: !root.dockHosted && !widget.islandHosted && !OverflowLayout.pinned(root.widgetType)
                    resetStore: root.store
                    resetKeys: ["overflowMode"]
                    text: I18n.tr("Placement")
                    description: I18n.tr("Auto moves this widget into overflow when the bar runs out of space", "bar widget placement dropdown description")
                    options: placementLabels
                    currentValue: placementLabels[Math.max(0, placementValues.indexOf(placementValue))]
                    onValueChanged: value => root.set("overflowMode", placementValues[placementLabels.indexOf(value)])
                }

                SettingsSliderRow {
                    visible: !root.dockHosted && !widget.islandHosted && !OverflowLayout.pinned(root.widgetType) && OverflowLayout.placement(root.entry, widget.sectionAutoOverflow ? "auto" : "bar") === "auto"
                    resetStore: root.store
                    resetKeys: ["overflowPriority"]
                    text: I18n.tr("Overflow priority", "bar widget setting, how early an auto widget moves into overflow")
                    description: I18n.tr("Lower priorities move into overflow first", "bar widget overflow priority slider description")
                    value: root.value("overflowPriority")
                    minimum: -10
                    maximum: 10
                    onSliderValueChanged: value => root.set("overflowPriority", value === 0 ? undefined : value)
                }

                SettingsToggleRow {
                    visible: widget.hasPill
                    tags: ["widget", "background", "pill", "transparent"]
                    text: I18n.tr("Background")
                    checked: root.pillShown
                    onToggled: checked => root.set("background", checked === widget.barBackground ? undefined : checked)
                }
            }
        }

        Loader {
            id: optionsLoader
            width: parent.width
            asynchronous: true
            opacity: status === Loader.Ready ? 1 : 0

            Behavior on opacity {
                NumberAnimation {
                    duration: SettingsMetrics.fadeDuration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                }
            }
        }

        Item {
            width: parent.width
            height: optionsLoader.status === Loader.Loading ? Theme.iconButtonSize * 2 : 0
            visible: optionsLoader.status === Loader.Loading

            DSpinner {
                anchors.centerIn: parent
            }
        }
    }
}
