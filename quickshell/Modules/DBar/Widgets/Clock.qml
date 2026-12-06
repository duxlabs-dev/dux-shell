import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Common
import qs.Modules.DBar
import qs.Modules.Plugins
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import "../../../Common/TimezoneData.js" as TimezoneData

BasePill {
    id: root

    property var widgetData: null
    property var surfaceContext: null
    property bool compactMode: false
    readonly property bool showNotificationBadge: SettingsData.widgetOption("clock", widgetData, "clockNotificationBadge")
    readonly property int notificationCount: surfaceContext?.notificationCount ?? 0
    readonly property string secondaryTimezone: (SettingsData.widgetOption("clock", widgetData, "clockSecondaryTimezone") || "").trim()
    readonly property string secondaryTimezoneLabel: (SettingsData.widgetOption("clock", widgetData, "clockSecondaryTimezoneLabel") || "").trim()
    readonly property bool secondaryNeedsOffset: secondaryTimezone.length > 0 && secondaryTimezone !== "UTC"
    readonly property var tooltipTimezones: SettingsData.widgetOption("clock", widgetData, "clockTooltipTimezones") || []
    property var tzInfo: ({})
    property int _lastOffsetHour: -1
    property string _lastOffsetZones: ""
    readonly property string _tzProcId: "clock-tz-" + Math.random().toString(36).slice(2, 8)
    readonly property bool tooltipBlocked: (barConfig?.hoverPopouts ?? false) || CompositorService.overviewActiveOnScreen(parentScreen?.name ?? "") || (PopoutService.dankDashPopoutLoader?.item?.shouldBeVisible ?? false)
    readonly property bool tooltipClockActive: root.visible && tooltip.shown && !root.tooltipBlocked && root.tooltipTimezones.length > 0
    readonly property var secondaryZoneInfo: TimezoneData.resolveZoneInfo(secondaryTimezone, tzInfo)
    readonly property bool showSecondaryTime: secondaryZoneInfo !== null
    readonly property int secondaryOffsetMins: secondaryZoneInfo?.offsetMins ?? 0
    readonly property string secondaryDisplayLabel: secondaryZoneInfo ? TimezoneData.secondaryLabel(secondaryTimezone, secondaryTimezoneLabel, secondaryZoneInfo.abbr) : ""
    readonly property var _timeFormatOptions: ({
            "use24HourClock": SettingsData.use24HourClock,
            "showSeconds": SettingsData.showSeconds,
            "padHours12Hour": SettingsData.padHours12Hour,
            "showAmPm": SettingsData.showAmPm,
            "amText": I18n.locale().amText,
            "pmText": I18n.locale().pmText
        })
    readonly property var tooltipEntries: buildTooltipEntries(systemClock.date, tooltipTimezones, tzInfo, _timeFormatOptions)
    signal clockClicked

    function refreshTimezoneOffsets() {
        const zones = TimezoneData.collectNonUtcZones(secondaryTimezone, tooltipTimezones);
        if (zones.length === 0) {
            if (Object.keys(tzInfo).length > 0)
                tzInfo = ({});
            _lastOffsetZones = "";
            _lastOffsetHour = -1;
            return;
        }
        const zoneKey = zones.join("\n");
        const nowMs = Math.max(Date.now(), systemClock.enabled ? (systemClock.date?.getTime() ?? 0) : 0);
        const currentHour = Math.floor(nowMs / 3600000);
        if (zoneKey === _lastOffsetZones && currentHour === _lastOffsetHour)
            return;
        Proc.runCommand(root._tzProcId, ["sh", "-c", "for tz in \"$@\"; do printf '%s\\t%s\\n' \"$tz\" \"$(TZ=\"$tz\" date '+%z %Z' 2>/dev/null)\"; done", "sh"].concat(zones), (output, exitCode) => {
            if (exitCode !== 0)
                return;
            root._lastOffsetZones = zoneKey;
            root._lastOffsetHour = currentHour;
            root.tzInfo = TimezoneData.parseZoneOutput(output);
        }, 50, 5000, root);
    }

    function buildTooltipEntries(date, timezones, zoneInfo, formatOptions) {
        if (!date || !Array.isArray(timezones) || timezones.length === 0)
            return [];
        const entries = [];
        for (let i = 0; i < timezones.length; i++) {
            const { timeZone, label: rawLabel } = TimezoneData.normalizeEntry(timezones[i]);
            const info = TimezoneData.resolveZoneInfo(timeZone, zoneInfo);
            if (!info)
                continue;
            entries.push({
                "label": rawLabel || timeZone,
                "time": TimezoneData.formatTimeAtOffset(date, info.offsetMins, formatOptions)
            });
        }
        return entries;
    }

    Component.onDestruction: Proc.release(root._tzProcId)
    onSecondaryTimezoneChanged: {
        if (secondaryNeedsOffset && visible) {
            refreshTimezoneOffsets();
        } else if (!secondaryNeedsOffset && !tooltip.shown && !isMouseHovered && Object.keys(tzInfo).length > 0) {
            tzInfo = ({});
            _lastOffsetZones = "";
            _lastOffsetHour = -1;
        }
    }
    onVisibleChanged: {
        if (visible && secondaryNeedsOffset)
            refreshTimezoneOffsets();
    }
    onTooltipTimezonesChanged: {
        if (tooltip.shown || isMouseHovered)
            refreshTimezoneOffsets();
    }
    onClicked: clockClicked()
    onIsMouseHoveredChanged: {
        if (isMouseHovered && !tooltipBlocked)
            refreshTimezoneOffsets();
    }

    SystemClock {
        id: systemClock
        enabled: root.tooltipClockActive || (root.visible && root.secondaryNeedsOffset)
        precision: root.tooltipClockActive ? (SettingsData.showSeconds ? SystemClock.Seconds : SystemClock.Minutes) : SystemClock.Hours
        onDateChanged: {
            if (root.tooltipClockActive || (root.visible && root.secondaryNeedsOffset))
                root.refreshTimezoneOffsets();
        }
    }

    PillTooltip {
        id: tooltip
        pill: root
        blocked: root.tooltipBlocked
        hasContent: root.tooltipEntries.length > 0
        customContent: GridLayout {
            columns: 2
            columnSpacing: Theme.spacingL
            rowSpacing: Theme.spacingXXS

            Repeater {
                model: root.tooltipEntries.length * 2

                StyledText {
                    required property int index
                    readonly property bool isTime: index % 2 === 1
                    readonly property var entry: root.tooltipEntries[Math.floor(index / 2)] ?? ({})

                    Layout.alignment: isTime ? Qt.AlignRight : Qt.AlignLeft
                    Layout.maximumWidth: isTime ? -1 : Theme.tooltipMaxWidth * 0.65
                    text: isTime ? (entry.time ?? "") : (entry.label ?? "")
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: isTime ? Theme.fontWeightMedium : Theme.fontWeight
                    color: Theme.tooltipText
                    wrapMode: Text.NoWrap
                    maximumLineCount: 1
                    elide: isTime ? Text.ElideNone : Text.ElideRight
                }
            }
        }
    }

    content: Component {
        Item {
            implicitWidth: root.isVerticalOrientation ? root.contentThickness : layout.implicitWidth
            implicitHeight: root.isVerticalOrientation ? layout.implicitHeight : root.contentThickness

            Binding {
                target: root
                property: "splitOffsets"
                value: {
                    if (!clock.split)
                        return [];
                    const base = root.horizontalPadding + layout.x + clock.x;
                    return clock.splitOffsets.map(offset => base + offset);
                }
            }

            Grid {
                id: layout
                anchors.centerIn: parent
                columns: root.isVerticalOrientation ? 1 : Math.max(1, layout.visibleChildren.length)
                spacing: root.isVerticalOrientation ? Theme.spacingXXS : Theme.spacingXS
                horizontalItemAlignment: Grid.AlignHCenter
                verticalItemAlignment: Grid.AlignVCenter

                ClockContent {
                    id: clock
                    vertical: root.isVerticalOrientation
                    segmented: root.surfaceContext?.kind !== "dock" && BarMetrics.widgetStyle(root.barConfig) === "segments" && !root.noBackground
                    displayMode: SettingsData.widgetOption("clock", root.widgetData, "clockCompactMode") ? "time" : "both"
                    dateFirst: root.widgetData?.clockDateOrder === "dateFirst"
                    showTimezone: SettingsData.widgetOption("clock", root.widgetData, "clockShowTimezone")
                    showSecondaryTime: root.showSecondaryTime
                    secondaryOffsetMins: root.secondaryOffsetMins
                    secondaryTimezoneText: root.secondaryDisplayLabel
                    fontSize: Theme.barTextSize(root.barThickness, root.barConfig?.fontScale, root.barConfig?.maximizeWidgetText)
                    availableWidth: root.widgetThickness
                    textColor: root.contentColor
                    dateColor: vertical ? Theme.primary : root.contentColor
                }

                Rectangle {
                    visible: root.showNotificationBadge && root.notificationCount > 0
                    width: Math.max(height, badgeText.implicitWidth + Theme.spacingXS * 2)
                    height: badgeText.implicitHeight + Theme.spacingXXS * 2
                    radius: Theme.fullRadius(width, height)
                    color: Theme.error

                    StyledText {
                        id: badgeText
                        anchors.centerIn: parent
                        text: root.notificationCount
                        font.pixelSize: Math.round(clock.fontSize * 0.75)
                        font.weight: Theme.fontWeightMedium
                        color: Theme.onError
                    }
                }
            }
        }
    }
}
