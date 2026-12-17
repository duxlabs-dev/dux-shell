pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Modals.Common
import qs.Services
import qs.DCommon.Widgets
import "../Common/Crashes.js" as Crashes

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
    readonly property string shortTrace: Crashes.shortTrace(report, shortTraceFrames)
    readonly property var entry: crash ? CrashService.desktopEntry(crash) : null

    visible: false
    layerNamespace: "dms:crash-report"
    modalWidth: Math.min(expanded ? 720 : Theme.dialogMaxWidth, screenWidth - Theme.spacingXL * 2)
    modalHeight: Math.min(dialog.implicitHeight, screenHeight - Theme.spacingXL * 2)
    directContent: dialog
    useOverlayLayer: true
    allowStacking: true
    keepPopoutsOpen: true
    closeOnEscapeKey: false
    closeOnBackgroundClick: false
    onOpened: Qt.callLater(() => dialog.forceActiveFocus())
    onCurrentIdChanged: Qt.callLater(showCurrent)

    function showCurrent() {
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
        });
        CrashService.fetchIssueTracker(crash, url => {
            if (crashId === currentId)
                issueUrl = url;
        });
        open();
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
                text: I18n.tr("Mute")
                variant: "text"
                tooltipText: I18n.tr("Stop showing crashes of this app", "crash dialog, tooltip of the mute button")
                onClicked: {
                    CrashService.setMuted(Crashes.programName(root.crash), true);
                    root.dismiss();
                }
            },
            DButton {
                text: I18n.tr("Copy report")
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
            DButton {
                text: I18n.tr("Close")
                onClicked: root.dismiss()
            }
        ]

        StyledText {
            width: parent.width
            text: {
                if (root.loading)
                    return I18n.tr("Loading...");
                const trace = root.expanded ? root.cutReport() : root.shortTrace;
                return trace || I18n.tr("No information available");
            }
            textFormat: Text.PlainText
            font.family: Theme.monoFontFamily
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: root.expanded ? Text.WrapAnywhere : Text.NoWrap
            elide: root.expanded ? Text.ElideNone : Text.ElideRight
        }

        DButton {
            text: root.expanded ? I18n.tr("Show less") : I18n.tr("Show full trace", "crash dialog button, shows the whole stack trace")
            variant: "text"
            iconName: root.expanded ? "expand_less" : "expand_more"
            visible: root.report !== ""
            onClicked: root.expanded = !root.expanded
        }
    }
}
