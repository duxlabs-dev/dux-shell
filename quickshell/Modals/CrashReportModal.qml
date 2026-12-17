pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Modals.Common
import qs.Services
import qs.DCommon.Widgets
import "../Common/Crashes.js" as Crashes
import "../DCommon/Common/WheelInput.js" as WheelInput

DModal {
    id: root

    readonly property int shortTraceFrames: 5
    readonly property int maxShownLength: 20000

    readonly property string currentId: CrashService.current?.id ?? ""

    // Kept while the dialog animates out, when the service has already moved on.
    property var crash: null
    property string report: ""
    property string issueUrl: ""
    property bool loading: false
    property bool expanded: false
    // "", "loading", "done" or "missing"
    property string symbols: ""
    readonly property string shortTrace: Crashes.shortTrace(report, shortTraceFrames)
    readonly property var entry: crash ? CrashService.desktopEntry(crash) : null

    visible: false
    layerNamespace: "dms:crash-report"
    modalWidth: Math.min(expanded ? 900 : Theme.dialogMaxWidth, screenWidth - Theme.spacingXL * 2)
    modalHeight: Math.min(dialog.implicitHeight, screenHeight - Theme.spacingXL * 2)
    directContent: dialog
    useOverlayLayer: true
    allowStacking: true
    keepPopoutsOpen: true
    closeOnEscapeKey: false
    closeOnBackgroundClick: false
    onOpened: Qt.callLater(() => dialog.forceActiveFocus())
    onCurrentIdChanged: Qt.callLater(showCurrent)
    onExpandedChanged: {
        traceView.stopMomentum();
        traceView.contentX = 0;
        traceView.contentY = 0;
    }

    function showCurrent() {
        if (symbols === "loading")
            CrashService.cancelSymbols();
        symbols = "";
        if (!currentId) {
            close();
            return;
        }
        crash = CrashService.current;
        report = "";
        issueUrl = "";
        expanded = false;
        loading = true;
        const crashId = currentId;
        DMSService.sendRequest("coredump.getReport", {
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
        open();
    }

    function loadSymbols() {
        if (!CrashService.debuginfodAvailable || report === "" || symbols !== "")
            return;
        symbols = "loading";
        const crashId = currentId;
        CrashService.fetchSymbols(crash, frames => {
            if (crashId !== currentId)
                return;
            symbols = frames ? "done" : "missing";
            if (frames)
                report = Crashes.addSymbols(report, frames);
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
        if (crash)
            CrashService.close(crash);
    }

    DDialog {
        id: dialog

        maximumWidth: root.modalWidth
        title: root.crash ? CrashService.title(root.crash) : ""
        supportingText: root.crash ? CrashService.summary(root.crash) : ""
        onRejected: root.dismiss()

        actions: [
            DButton {
                text: I18n.tr("Copy")
                variant: "text"
                enabled: root.report !== ""
                onClicked: {
                    Quickshell.clipboardText = root.report;
                    ToastService.showInfo(I18n.tr("Copied to clipboard"));
                }
            },
            DButton {
                text: I18n.tr("Open issue tracker", "crash dialog button, opens the website where bugs of the crashed app are reported")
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
            DSplitButton {
                id: closeButton

                // Its touch target is taller than the buttons next to it, which the row aligns by their top
                height: visualHeight
                text: I18n.tr("Close")
                expanded: closeMenu.menuVisible
                menuTooltipText: I18n.tr("More")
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
                    options: [I18n.tr("Close and mute", "crash dialog menu item, closes the dialog and stops showing crashes of this app")]
                    optionIcons: ["notifications_off"]
                    onValueChanged: {
                        CrashService.setMuted(Crashes.programName(root.crash), true);
                        root.dismiss();
                    }
                }
            }
        ]

        DFlickable {
            id: traceView

            width: parent.width
            height: Math.min(contentHeight, root.screenHeight / 2)
            contentWidth: Math.max(width, trace.width)
            contentHeight: trace.height
            flickableDirection: Flickable.HorizontalAndVerticalFlick
            horizontalScrollBar.allowed: true
            clip: true

            StyledText {
                id: trace

                width: root.expanded ? undefined : traceView.width
                bottomPadding: root.expanded ? Theme.spacingL : 0
                text: {
                    if (root.loading)
                        return I18n.tr("Loading...");
                    const shown = root.expanded ? root.cutReport() : root.shortTrace;
                    return shown || I18n.tr("No information available");
                }
                textFormat: Text.PlainText
                font.family: Theme.monoFontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                wrapMode: Text.NoWrap
                elide: root.expanded ? Text.ElideNone : Text.ElideRight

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

        Flow {
            width: parent.width
            spacing: Theme.spacingS

            DButton {
                text: root.expanded ? I18n.tr("Show less") : I18n.tr("Show full trace", "crash dialog button, shows the whole stack trace")
                variant: "text"
                iconName: root.expanded ? "expand_less" : "expand_more"
                visible: root.report !== ""
                onClicked: root.expanded = !root.expanded
            }

            DButton {
                text: {
                    switch (root.symbols) {
                    case "loading":
                        return I18n.tr("Downloading debug symbols...", "crash dialog, shown while debug symbols are downloaded");
                    case "missing":
                        return I18n.tr("No debug symbols found", "crash dialog, shown when the symbol server has nothing for the crashed app");
                    default:
                        return I18n.tr("Download debug symbols", "crash dialog button and settings toggle");
                    }
                }
                variant: "text"
                iconName: "download"
                tooltipText: I18n.tr("The symbol server sees which app crashed", "crash dialog, tooltip of the debug symbol download button")
                enabled: root.symbols === ""
                visible: CrashService.debuginfodAvailable && root.report !== "" && root.symbols !== "done"
                onClicked: {
                    SettingsData.set("crashDebuginfodEnabled", true);
                    root.loadSymbols();
                }
            }
        }
    }
}
