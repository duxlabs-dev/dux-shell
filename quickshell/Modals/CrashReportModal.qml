pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Widgets
import "../Common/Crashes.js" as Crashes
import "../DCommon/Common/WheelInput.js" as WheelInput

DFloatingWindow {
    id: root

    readonly property int shortTraceFrames: 5
    readonly property int maxShownLength: 20000

    readonly property string currentId: CrashService.current?.id ?? ""

    property var crash: null
    property string report: ""
    property string issueUrl: ""
    property bool loading: false
    property bool expanded: false
    property bool animateExpansion: false
    property real expansion: expanded ? 1 : 0
    // "", "loading", "done" or "missing"
    property string symbols: ""
    property var reportRequest: null
    property var symbolsRequest: null
    readonly property string shortTrace: Crashes.shortTrace(report, shortTraceFrames)
    readonly property bool mutable: !crash || Crashes.canMute(crash)
    readonly property var entry: crash ? CrashService.desktopEntry(crash) : null

    readonly property real screenHeight: (openingScreen ?? screen)?.height ?? 0

    signal dialogClosed

    objectName: "crashReportModal"
    title: dialog.title
    minimumSize: Qt.size(widthWithin(expanded ? Theme.crashDialogExpandedWidth : Theme.crashDialogWidth, Theme.spacingXL * 2), heightWithin(dialog.implicitHeight, Theme.spacingXL * 2))
    maximumSize: minimumSize
    implicitWidth: minimumSize.width
    implicitHeight: minimumSize.height
    visible: false

    onClosed: {
        visible = false;
        dismiss();
    }
    onVisibleChanged: {
        if (visible)
            Qt.callLater(() => dialog.forceActiveFocus());
    }
    onCurrentIdChanged: Qt.callLater(showCurrent)

    Behavior on expansion {
        enabled: root.animateExpansion && !Theme.reduceMotion
        DCommon.DAnim {
            duration: Theme.expressiveDurations.expressiveSlowEffects
            easing.bezierCurve: Theme.expressiveCurves.expressiveSlowEffects
        }
    }

    onExpandedChanged: {
        traceView.stopMomentum();
        traceView.contentX = 0;
        traceView.contentY = 0;
    }

    function showCurrent() {
        // A replaced request fails, which must not reach the same crash when it is opened again.
        DMSService.cancelRequest(reportRequest);
        DMSService.cancelRequest(symbolsRequest);
        if (symbols === "loading")
            CrashService.cancelSymbols();
        symbols = "";
        if (!currentId) {
            if (loading)
                CrashService.cancelReport();
            visible = false;
            dialogClosed();
            return;
        }
        crash = CrashService.current;
        report = "";
        issueUrl = "";
        animateExpansion = false;
        expanded = false;
        loading = true;
        const crashId = currentId;
        reportRequest = DMSService.sendRequest("coredump.getReport", {
            "id": crashId
        }, response => {
            if (crashId !== currentId)
                return;
            loading = false;
            report = response.result?.report ?? "";
            if (SettingsData.crashDebuginfodEnabled)
                loadSymbols();
        });
        CrashService.fetchIssueTracker(crash, url => {
            if (crashId === currentId)
                issueUrl = url;
        });
        if (visible) {
            dialog.Window.window?.requestActivate();
            return;
        }
        visible = true;
    }

    function loadSymbols(notify = false) {
        if (!CrashService.debuginfodAvailable || report === "" || symbols !== "")
            return;
        symbols = "loading";
        const crashId = currentId;
        symbolsRequest = CrashService.fetchSymbols(crash, (frames, error) => {
            if (crashId !== currentId)
                return;
            if (error) {
                symbols = "";
                if (notify)
                    ToastService.showError(I18n.tr("Failed to download debug symbols", "crash dialog, shown when the symbol lookup failed"), error);
                return;
            }
            symbols = frames ? "done" : "missing";
            if (frames) {
                report = Crashes.addSymbols(report, frames);
                return;
            }
            if (notify)
                ToastService.showInfo(I18n.tr("No debug symbols found", "crash dialog, shown when the symbol server has nothing for the crashed app"));
        });
    }

    function cutReport() {
        const hidden = report.length - maxShownLength;
        if (hidden <= 0)
            return report;
        const count = hidden === 1 ? I18n.tr("%1 character", "singular, notepad status bar character count, %1 is 1") : I18n.tr("%1 characters", "plural, notepad status bar character count, %1 is a count");
        return report.slice(0, maxShownLength) + "... + " + count.arg(hidden);
    }

    function dismiss() {
        CrashService.close();
    }

    DDialog {
        id: dialog

        anchors.fill: parent
        windowControls: controls
        title: root.crash ? CrashService.title(root.crash) : ""
        supportingText: root.crash ? CrashService.summary(root.crash) : ""
        onRejected: root.dismiss()

        headerActions: [
            DActionButton {
                id: symbolsButton

                readonly property bool idle: root.symbols === ""
                readonly property string label: {
                    switch (root.symbols) {
                    case "loading":
                        return I18n.tr("Downloading debug symbols...", "crash dialog, shown while debug symbols are downloaded");
                    case "missing":
                        return I18n.tr("No debug symbols found", "crash dialog, shown when the symbol server has nothing for the crashed app");
                    default:
                        return I18n.tr("Download debug symbols", "crash dialog button and settings toggle");
                    }
                }

                iconName: root.symbols === "loading" ? "" : "download"
                iconColor: idle ? Theme.surfaceVariantText : Theme.onSurface_38
                pressFeedback: idle
                cursorShape: idle ? Qt.PointingHandCursor : Qt.ArrowCursor
                Accessible.name: label
                onEntered: symbolsTooltip.schedule()
                onExited: symbolsTooltip.dismiss()
                onVisualFocusChanged: visualFocus ? symbolsTooltip.showNow() : symbolsTooltip.dismiss()
                visible: CrashService.debuginfodAvailable && root.report !== "" && root.symbols !== "done"
                onClicked: {
                    if (!idle)
                        return;
                    root.loadSymbols(true);
                }

                DLoadingIndicator {
                    anchors.centerIn: parent
                    size: Theme.iconSize
                    visible: root.symbols === "loading"
                }

                DTooltipHost {
                    id: symbolsTooltip

                    multiline: true
                    target: symbolsButton
                    text: symbolsButton.idle ? symbolsButton.label + "\n" + I18n.tr("The symbol server sees which app crashed", "crash dialog, tooltip of the debug symbol download button") : symbolsButton.label
                }
            },
            DActionButton {
                iconName: "content_copy"
                Accessible.name: I18n.tr("Copy")
                enabled: root.report !== ""
                onClicked: {
                    Quickshell.clipboardText = root.report;
                    ToastService.showInfo(I18n.tr("Copied to clipboard"));
                }
            }
        ]

        actions: [
            DButton {
                text: root.expanded ? I18n.tr("Show less", "crash dialog button, collapses the full stack trace") : I18n.tr("Full trace", "crash dialog button, shows the whole stack trace")
                variant: "text"
                iconName: root.expanded ? "expand_less" : "expand_more"
                visible: root.report !== ""
                onClicked: {
                    root.animateExpansion = true;
                    root.expanded = !root.expanded;
                }
            },
            DButton {
                text: I18n.tr("Issue tracker", "crash dialog button, opens the website where bugs of the crashed app are reported")
                variant: "text"
                visible: root.issueUrl !== ""
                onClicked: {
                    Qt.openUrlExternally(root.issueUrl);
                    root.dismiss();
                }
            },
            DButton {
                text: I18n.tr("Reopen", "button, start a crashed app again")
                variant: "tonal"
                visible: root.entry !== null
                onClicked: {
                    SessionService.launchDesktopEntry(root.entry);
                    root.dismiss();
                }
            },
            DButton {
                text: I18n.tr("Close")
                visible: !root.mutable
                onClicked: root.dismiss()
            },
            DSplitButton {
                id: closeButton

                visible: root.mutable

                // Its touch target is taller than the buttons next to it, which the row aligns by their top
                height: visualHeight
                text: I18n.tr("Close")
                expanded: closeMenu.menuVisible
                menuAccessibleName: I18n.tr("More", "tooltip on a button that opens more options")
                onClicked: root.dismiss()
                onMenuClicked: {
                    closeMenu.currentValue = "";
                    closeMenu.openDropdownMenu();
                }

                DDropdown {
                    id: closeMenu

                    showTrigger: false
                    popupAnchorItem: closeButton.trailingButton
                    focusReturnTarget: closeButton.trailingButton
                    alignPopupRight: !I18n.isRtl
                    popupWidth: Theme.fontSizeMedium * 14
                    options: [I18n.tr("Close and mute app", "crash dialog menu item, closes the dialog and stops showing crashes of this app")]
                    optionIcons: ["notifications_off"]
                    onValueChanged: {
                        CrashService.setMuted(Crashes.programName(root.crash), true);
                        root.dismiss();
                    }
                }
            }
        ]

        StyledRect {
            width: parent.width
            height: traceView.height + Theme.spacingM * 2
            color: Theme.nestedSurface

            DFlickable {
                id: traceView

                readonly property real fullHeight: Math.min(fullText.height, root.screenHeight / 2)

                x: Theme.spacingM
                y: Theme.spacingM
                width: parent.width - Theme.spacingM * 2
                height: root.expanded ? fullHeight : shortText.height
                contentWidth: root.expanded ? Math.max(width, fullText.width) : width
                contentHeight: root.expanded ? fullText.height : shortText.height
                flickableDirection: Flickable.HorizontalAndVerticalFlick
                horizontalScrollBar.allowed: true
                clip: true

                Item {
                    width: traceView.contentWidth
                    height: traceView.contentHeight

                    TraceText {
                        id: shortText

                        width: traceView.width
                        text: root.loading ? I18n.tr("Loading...") : root.shortTrace || I18n.tr("No information available")
                        elide: Text.ElideRight
                        opacity: Math.max(0, 1 - root.expansion * 2)
                    }

                    TraceText {
                        id: fullText

                        bottomPadding: Theme.spacingL
                        elide: Text.ElideNone
                        text: root.expanded || root.expansion > 0 ? root.cutReport() : ""
                        opacity: Math.max(0, root.expansion * 2 - 1)
                    }

                    // DFlickable only scrolls one axis with the wheel. A handler blocks the ones below it even for events it
                    // does not accept, so the rest is forwarded.
                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: event => {
                            const room = traceView.contentWidth - traceView.width;
                            if (room <= 0 || !WheelInput.isHorizontal(event)) {
                                traceView.forwardWheel(event);
                                return;
                            }
                            traceView.contentX = Math.max(0, Math.min(room, traceView.contentX - WheelInput.sidewaysDelta(event, traceView.mouseWheelSpeed)));
                        }
                        onActiveChanged: {
                            if (!active)
                                traceView.forwardWheelEnd();
                        }
                    }
                }
            }
        }
    }

    FloatingWindowControls {
        id: controls
        targetWindow: root
    }

    component TraceText: StyledText {
        textFormat: Text.PlainText
        font.family: Theme.monoFontFamily
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.NoWrap
    }
}
