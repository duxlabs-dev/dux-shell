import QtQuick
import qs.Common
import qs.Modals.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/ConfigIncludeResolve.js" as ConfigIncludeResolve

Item {
    id: root

    readonly property string variable: "QT_QPA_PLATFORMTHEME"
    readonly property var options: ["qtengine", "qt5ct"]
    readonly property var optionLabels: ({
            "qtengine": "qtengine",
            "qt5ct": "qt5ct / qt6ct"
        })

    property var status: null
    property bool running: false
    property int refreshSerial: 0

    // Emitted when a flow ends, saved or not, so the dropdown shows the saved value again.
    signal settled

    readonly property bool managed: include.compositorSupported && !include.readOnly
    readonly property var installed: {
        const found = Array.isArray(status?.installed) ? status.installed : [];
        return options.filter(id => found.includes(id));
    }
    readonly property bool choiceAvailable: installed.includes("qtengine") && installed.includes("qt5ct")
    readonly property string answer: SettingsData.qtPlatformTheme === "none" || options.includes(SettingsData.qtPlatformTheme) ? SettingsData.qtPlatformTheme : ""
    readonly property var styles: Array.isArray(status?.styles) ? status.styles : []
    readonly property string style: status?.style ?? ""
    readonly property string picked: answer === "none" ? "" : answer
    readonly property var dropdownLabels: installed.map(id => optionLabels[id]).concat([I18n.tr("Don't change", "Qt platform theme option, DMS leaves QT_QPA_PLATFORMTHEME as it is")])
    readonly property var dropdownValues: installed.concat(["none"])
    readonly property string fragmentLabel: {
        const spec = ConfigIncludeResolve.includeSpec("environment", CompositorService.compositor, include.configPaths().configName);
        return spec ? "dms/" + spec.fragmentNames[0] : "";
    }

    readonly property ConfigInclude include: ConfigInclude {
        includeKind: "environment"
        autoCheck: false
        onFixed: {
            if (root.running)
                return;
            const value = root.status?.applied || (root.installed.includes(root.picked) ? root.picked : "");
            CompositorService.writeEnvironmentConfig(value);
            check();
        }
    }

    function setsText(assignment) {
        if (managed && fragmentLabel)
            return I18n.tr("Adds %1 to DMS and %2.", "Qt theme engine setup, %1 is an environment variable assignment, %2 a dms config file").arg(assignment).arg(fragmentLabel);
        return I18n.tr("Adds %1 to DMS.", "Qt theme engine setup, %1 is an environment variable assignment").arg(assignment);
    }

    function restartText() {
        return I18n.tr("DMS restarts now. Open Qt apps need a restart.", "Qt theme engine setup confirmation");
    }

    function refresh(done) {
        const serial = ++refreshSerial;
        const self = root;
        let pending = managed ? 2 : 1;
        let nextStatus = null;
        const settle = () => {
            if (--pending > 0 || !Qt.isQtObject(self) || serial !== self.refreshSerial)
                return;
            // A failed read keeps the last status.
            if (nextStatus)
                self.status = nextStatus;
            done?.();
        };
        DMSService.requestQtPlatformThemeStatus(result => {
            nextStatus = result;
            settle();
        }, true);
        if (!managed)
            return;
        // A check already in flight under the same process id reports to this callback too.
        let checked = false;
        include.check(() => {
            if (!checked) {
                checked = true;
                settle();
            }
        });
    }

    // Colors can create the qtengine config, so the shown style is read again afterwards.
    function applyColors(forceQtengine) {
        const self = root;
        Theme.applyQtColors(forceQtengine, result => {
            Theme.reportQtColors(result);
            // While running, another flow waits on its own refresh, which this one would replace.
            if (Qt.isQtObject(self) && !self.running)
                self.refresh();
        });
    }

    function apply() {
        if (running)
            return;
        running = true;
        refresh(() => {
            running = false;
            const current = status?.applied || status?.platformTheme || "";
            const pickInstalled = installed.includes(picked);
            if (installed.length === 0 || (pickInstalled && picked === current) || (answer === "none" && choiceAvailable)) {
                applyColors();
                return;
            }
            // Installed again after DMS started without it, so it needs a restart.
            if (pickInstalled) {
                confirmPick(picked);
                return;
            }
            if (choiceAvailable) {
                choice.ask();
                return;
            }
            const only = installed[0];
            // The user's own qt5ct or qt6ct value stays as it is.
            if (only === "qt5ct" && (status.applied ?? "") === "" && ["qt5ct", "qt6ct"].includes(status.platformTheme)) {
                applyColors();
                return;
            }
            // DMS already runs with the user's own qtengine: keep it without editing the compositor config.
            if (only === "qtengine" && status.platformTheme === "qtengine" && (status.applied ?? "") === "") {
                const flow = beginFlow();
                flow.save("qtengine", true);
                flow.finish();
                applyColors(true);
                return;
            }
            confirmPick(only);
        });
    }

    // The state is rechecked first, as it may have changed since the page opened.
    function change(value) {
        if (running) {
            settled();
            return;
        }
        running = true;
        refresh(() => {
            running = false;
            if (!choiceAvailable || value === answer || !dropdownValues.includes(value)) {
                settled();
                return;
            }
            const applied = status?.applied ?? "";
            if (value === "none" ? applied === "" : applied === value) {
                pick(value);
                return;
            }
            confirmPick(value, () => root.settled());
        });
    }

    function changeStyle(value) {
        if (running) {
            settled();
            return;
        }
        // The shown style is written too: KDE apps or qt5ct can be set to another one.
        running = true;
        const self = root;
        DMSService.requestQtStyle(value, response => {
            if (response.result?.success !== true)
                ToastService.showError(I18n.tr("Failed to apply Qt theme", "error toast, the Qt widget style"), response.error ?? "");
            if (!Qt.isQtObject(self))
                return;
            // A failed pick may have written one of several files, so the status is read either way.
            self.refresh(() => {
                self.running = false;
                self.settled();
            });
        });
    }

    function confirmPick(value, cancelled) {
        if (value === "none") {
            confirm.showWithOptions({
                "title": I18n.tr("Restart DMS"),
                "message": restartText(),
                "confirmText": I18n.tr("Restart", "confirm button, restarts DMS"),
                "onConfirm": () => root.pick(value),
                "onCancel": cancelled
            });
            return;
        }
        confirm.showWithOptions({
            "title": I18n.tr("Apply Qt colors"),
            "message": [setsText(variable + "=" + value), restartText()].join("\n"),
            "confirmText": I18n.tr("Setup", "verb, confirm button that sets up the Qt platform theme"),
            "onConfirm": () => root.pick(value),
            "onCancel": cancelled
        });
    }

    // Flows go on after this page is destroyed (Settings closed or left), so their callbacks
    // only reach singletons and what is captured here.
    function beginFlow() {
        running = true;
        const self = root;
        const finish = () => {
            if (!Qt.isQtObject(self))
                return;
            self.running = false;
            self.settled();
            self.refresh();
        };
        // quiet: the user chose nothing, so a failed save shows nothing.
        const save = (value, quiet) => {
            const previous = SettingsData.qtPlatformTheme;
            const locked = SettingsData.isManaged("qtPlatformTheme");
            if (!locked && SettingsData.set("qtPlatformTheme", value) && SettingsData.saveNow())
                return true;
            if (!locked)
                SettingsData.set("qtPlatformTheme", previous);
            if (!quiet) {
                const warning = locked ? I18n.tr("Managed by administrator policy") : I18n.tr("Settings are read-only. Changes will not persist.", "read-only settings warning for NixOS home-manager users");
                ToastService.showWarning(warning);
            }
            return false;
        };
        const restarted = (output, exitCode) => {
            if (exitCode !== 0)
                ToastService.showError(I18n.tr("Failed to restart %1", "toast title, %1 is a process name").arg("DMS"), output.trim());
            finish();
        };
        return {
            "finish": finish,
            "save": save,
            "restart": () => Proc.runCommand(null, [Proc.dmsBin, "restart"], restarted)
        };
    }

    // value is an id from options or "none" (Don't change). fromApply: the pick answers an Apply Qt colors click.
    function pick(value, fromApply) {
        if (running || (value !== "none" && !options.includes(value)))
            return;
        const flow = beginFlow();
        const applied = status?.applied ?? "";
        if (value === "none") {
            const saved = flow.save("none");
            if (fromApply || !saved || applied === "") {
                flow.finish();
                if (fromApply)
                    applyColors();
                return;
            }
            CompositorService.writeEnvironmentConfig("", () => flow.restart());
            return;
        }
        const repair = repairCommand();
        Theme.applyQtColors(value === "qtengine", result => {
            const title = I18n.tr("Failed to apply %1 colors", "error toast, %1 is GTK or Qt").arg("Qt");
            // -1: matugen unavailable, Theme already showed that. For qtengine a qt.sh failure doesn't block setup.
            if (value === "qtengine" && result.qtengineExit !== 0) {
                if (result.qtengineExit === 2)
                    ToastService.showWarning(title, result.qtengineOutput.trim());
                else if (result.qtengineExit !== -1)
                    ToastService.showError(title, result.qtengineOutput.trim());
                flow.finish();
                return;
            }
            if (value !== "qtengine" && result.qtExit !== 0) {
                if (result.qtExit !== -1)
                    ToastService.showError(title, result.qtOutput.trim());
                flow.finish();
                return;
            }
            if (!flow.save(value)) {
                flow.finish();
                return;
            }
            const writeFragment = () => CompositorService.writeEnvironmentConfig(value, () => {
                if (applied !== value) {
                    flow.restart();
                    return;
                }
                ToastService.showInfo(I18n.tr("Qt colors applied successfully"));
                flow.finish();
            });
            // A failed repair doesn't stop the setup: the banner shows the missing include after the restart.
            if (repair)
                Proc.runCommand(null, repair, writeFragment);
            else
                writeFragment();
        });
    }

    function repairCommand() {
        if (!managed || include.included)
            return null;
        const compositor = CompositorService.compositor;
        const { dir, configName } = include.configPaths();
        const paths = ConfigIncludeResolve.includePaths("environment", compositor, dir, configName);
        if (!paths)
            return null;
        const backupFile = paths.configFile + ".backup" + Math.floor(Date.now() / 1000);
        return ["sh", "-c", ConfigIncludeResolve.repairScriptFor("environment", compositor, dir, backupFile, configName, Proc.dmsBin)];
    }

    ConfirmModal {
        id: confirm
    }

    DModal {
        id: choice

        property var choices: []
        property bool answered: false

        function ask() {
            choices = root.installed.slice();
            answered = false;
            open();
        }

        function choose(value) {
            if (answered)
                return;
            answered = true;
            close();
            root.pick(value, true);
        }

        layerNamespace: "dms:qt-platform-theme-modal"
        keepPopoutsOpen: true
        shouldBeVisible: false
        allowStacking: true
        modalWidth: Math.min(Theme.dialogMaxWidth, screenWidth - Theme.spacingXL * 2)
        modalHeight: contentLoader.item ? Math.min(contentLoader.item.implicitHeight, screenHeight - Theme.spacingXL * 2) : 200
        enableShadow: true
        shouldHaveFocus: true
        onBackgroundClicked: close()
        onOpened: Qt.callLater(() => choice.contentLoader.item?.firstAction?.forceActiveFocus(Qt.TabFocusReason))

        content: DDialog {
            id: choiceDialog

            property alias firstAction: keepButton

            title: I18n.tr("Apply Qt colors")
            supportingText: [root.setsText(root.variable), root.restartText()].join("\n")
            acceptEnabled: false
            onRejected: choice.close()

            actions: [
                DButton {
                    id: keepButton
                    maximumWidth: choiceDialog.actionWidth
                    wrapText: true
                    text: I18n.tr("Don't change", "Qt platform theme option, DMS leaves QT_QPA_PLATFORMTHEME as it is")
                    variant: "text"
                    onClicked: choice.choose("none")
                },
                DButton {
                    maximumWidth: choiceDialog.actionWidth
                    wrapText: true
                    text: root.optionLabels.qtengine
                    variant: "tonal"
                    onClicked: choice.choose("qtengine")
                },
                DButton {
                    visible: choice.choices.includes("qt5ct")
                    maximumWidth: choiceDialog.actionWidth
                    wrapText: true
                    text: root.optionLabels.qt5ct
                    variant: "tonal"
                    onClicked: choice.choose("qt5ct")
                }
            ]
        }
    }
}
