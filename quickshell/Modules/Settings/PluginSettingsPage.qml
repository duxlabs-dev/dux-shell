pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modals.Common
import qs.Modules.Settings.Widgets
import "../../Common/PluginGrants.js" as PluginGrants

FocusScope {
    id: root

    property string pluginId: ""
    property var parentModal: null
    property bool isReloading: false
    property bool operationPending: false
    property string actionError: ""

    readonly property var pluginData: PluginService.availablePlugins[pluginId] ?? null
    readonly property bool isLoaded: PluginService.loadedPlugins[pluginId] !== undefined
    readonly property bool isDesktopPlugin: pluginData?.type === "desktop"
    readonly property bool hasSettings: !!pluginData?.settings && !isDesktopPlugin
    readonly property bool hasCustomSettings: {
        void SettingsData.pluginSettings;
        return SettingsData.hasPluginSettings(pluginId);
    }
    readonly property bool isSystemPlugin: pluginData?.source === "system"
    readonly property string pluginName: pluginData?.name || pluginId
    readonly property string pluginRepo: DMSService.installedPlugins.find(entry => entry.id === pluginId)?.repo ?? ""
    readonly property string requiresDms: pluginData?.requires_dms || ""
    readonly property bool meetsRequirements: requiresDms ? PluginService.checkPluginCompatibility(requiresDms) : true
    readonly property var permissions: Array.isArray(pluginData?.permissions) ? pluginData.permissions : []
    // Where the plugin runs, known once it has been loaded.
    readonly property var runtime: PluginService.pluginRuntimes[pluginId] ?? null
    readonly property bool isSandboxed: runtime?.sandboxed === true
    readonly property bool isConfined: !!pluginData?.grants
    readonly property var grants: isConfined ? PluginGrants.sorted(pluginData.grants) : []
    readonly property var grantErrors: pluginData?.grantErrors ?? []
    readonly property var refused: PluginSandboxService.sessions[pluginId]?.refused ?? []
    // What the plugin asks for and whether it has it, as PluginPermissions.listed() has it.
    readonly property var listedPermissions: {
        void PluginService._sessionAccess;
        return runtime !== null ? PluginService.listedPermissions(pluginId) : [];
    }
    readonly property bool isEnabled: PluginService.isPluginEnabled(pluginId)
    readonly property bool hasFullAccess: PluginService.hasFullAccess(pluginId)
    readonly property bool sharesWorker: PluginSandboxService.sessions[pluginId]?.worker.launch.shared === true
    readonly property bool hasManifestSettings: (pluginData?.manifestSettings?.length ?? 0) > 0
    // The settings page of a plugin that runs outside of the shell is drawn by its worker.
    readonly property bool hasSandboxSettings: isSandboxed && !!pluginData?.settingsPath
    readonly property bool hasUpdate: {
        if (DMSService.apiVersion < 8)
            return false;
        const installed = DMSService.installedPlugins || [];
        return installed.some(plugin => plugin.hasUpdate === true && (plugin.id === root.pluginId || plugin.name === root.pluginName));
    }
    readonly property string settingsStatus: {
        if (!root.isLoaded)
            return I18n.tr("Enable plugin to access settings");
        if (!root.hasSettings)
            return I18n.tr("No configurable settings");
        if (settingsHost.status === Loader.Error)
            return I18n.tr("Failed to load settings");
        return "";
    }

    onPluginIdChanged: flickable.contentY = 0

    Connections {
        target: PluginService

        function onPluginLoaded(loadedId) {
            if (loadedId === root.pluginId)
                root.isReloading = false;
        }

        function onPluginLoadFailed(failedId, error) {
            if (failedId !== root.pluginId)
                return;
            root.isReloading = false;
            root.actionError = error;
        }

        function onPluginDataChanged(changedId) {
            if (changedId !== root.pluginId || !root.isLoaded || root.isReloading)
                return;
            const plugin = PluginService.availablePlugins[changedId];
            const isLauncher = plugin?.type === "launcher" || (plugin?.capabilities?.includes("launcher") ?? false);
            if (!isLauncher)
                return;
            root.isReloading = true;
            PluginService.reloadPlugin(changedId);
        }
    }

    // The user's own wish to have the plugin inside the shell is the user allowing it there.
    function setRunInShell(inShell) {
        SettingsData.setPluginSetting(pluginId, "runInShell", inShell);
        PluginService.setPermission(pluginId, "in_shell", inShell);
        if (isLoaded || isEnabled)
            PluginService.reloadPlugin(pluginId);
    }

    function setOwnWorker(alone) {
        SettingsData.setPluginSetting(pluginId, "ownWorker", alone);
        if (isLoaded)
            PluginService.reloadPlugin(pluginId);
    }

    function setPermission(id, allowed) {
        PluginService.setPermission(pluginId, id, allowed);
        if (isLoaded || isEnabled)
            PluginService.reloadPlugin(pluginId);
    }

    readonly property var allowedCommands: {
        void SettingsData.pluginSettings;
        void PluginService._sessionAccess;
        return PluginService.allowedCommands(pluginId);
    }
    readonly property var refusedCommands: {
        void SettingsData.pluginSettings;
        void PluginService._sessionAccess;
        return PluginService.refusedCommands(pluginId);
    }

    // Where a permission comes from and how long it is given, after what it means.
    function permissionNotes(listed) {
        const notes = [PluginService.accessDescription(pluginId, listed.id)];
        if (listed.detected && !listed.declared)
            notes.push(I18n.tr("The plugin does not declare this. The shell found it in its code.", "plugin permission, the plugin's manifest does not list it"));
        else if (!listed.declared && !listed.optional && listed.id !== "in_shell" && listed.id !== "notepad")
            notes.push(I18n.tr("The plugin asked for this while it was running.", "plugin permission, neither its manifest nor its code lists it"));
        if (listed.granted && !listed.lasting)
            notes.push(I18n.tr("Allowed until the shell restarts.", "plugin permission"));
        return notes.filter(Boolean).join(" ");
    }

    function forgetCommand(key) {
        PluginService.forgetCommand(pluginId, key);
    }

    function setEnabled(enabled) {
        actionError = "";
        if (enabled) {
            PluginService.enablePlugin(pluginId, (ok, reason) => {
                if (ok || reason === "cancelled")
                    return;
                const error = PluginService.pluginLoadErrors[pluginId];
                actionError = error ? [error.title, error.details].filter(Boolean).join("\n") : I18n.tr("Failed to enable plugin: %1").arg(pluginName);
            });
            return;
        }
        if (!PluginService.disablePlugin(pluginId))
            actionError = I18n.tr("Failed to disable plugin: %1", "plugin error message, %1 is the plugin name").arg(pluginName);
    }

    function reload() {
        actionError = "";
        isReloading = true;
        if (PluginService.reloadPlugin(pluginId))
            return;
        actionError = I18n.tr("Failed to reload plugin: %1", "plugin error message, %1 is the plugin name").arg(pluginName);
        isReloading = false;
    }

    function requestResetSettings() {
        operationConfirm.showWithOptions({
            title: I18n.tr("Reset to default"),
            message: I18n.tr("Reset all settings for %1 to their default values?", "plugin settings reset confirmation, %1 is the plugin name").arg(pluginName),
            confirmText: I18n.tr("Reset"),
            danger: true,
            onConfirm: () => resetSettings()
        });
    }

    function resetSettings() {
        if (operationPending)
            return;
        actionError = "";
        if (isLoaded)
            isReloading = true;
        if (!PluginService.resetPluginData(pluginId)) {
            actionError = I18n.tr("Failed to reload plugin: %1", "plugin error message, %1 is the plugin name").arg(pluginName);
            isReloading = false;
            return;
        }
    }

    function requestUpdate() {
        const plugin = DMSService.installedPlugins.find(entry => entry.id === pluginId);
        operationConfirm.showWithOptions({
            title: I18n.tr("Update %1?", "plugin update confirmation").arg(pluginName),
            message: I18n.tr("Plugin updates can change the code running in your session. Review the changes before updating.", "plugin update audit reminder"),
            reviewUrl: plugin?.diffUrl || plugin?.repo || "",
            confirmText: I18n.tr("Update"),
            onConfirm: () => update()
        });
    }

    function update() {
        if (operationPending)
            return;
        const id = pluginId;
        operationPending = true;
        actionError = "";
        PluginService.updatePlugin(id, response => {
            operationPending = false;
            if (response.error) {
                actionError = I18n.tr("Update failed: %1", "plugin update error, %1 is the error message").arg(response.error);
                return;
            }
            PluginService.pendingSettingsRevealPluginId = id;
        });
    }

    function requestUninstall() {
        operationConfirm.showWithOptions({
            title: I18n.tr("Uninstall"),
            message: I18n.tr("Uninstall %1?", "plugin removal confirmation").arg(pluginName),
            confirmText: I18n.tr("Uninstall"),
            danger: true,
            onConfirm: () => uninstall()
        });
    }

    function uninstall() {
        if (operationPending)
            return;
        const id = pluginId;
        const name = pluginName;
        const wasEnabled = isLoaded;
        const repo = pluginRepo;
        operationPending = true;
        actionError = "";
        DMSService.uninstall(id, response => {
            operationPending = false;
            if (response.error) {
                actionError = I18n.tr("Uninstall failed: %1").arg(response.error);
                return;
            }
            PluginService.scanPlugins();
            PluginService.noteUninstalled(id, name, wasEnabled, repo);
            root.parentModal?.setPage("plugins");
        });
    }

    ConfirmDialogOverlay {
        id: operationConfirm
        parent: root.parentModal?.dialogHostFor(root) ?? root
    }

    SettingsPage {
        id: flickable

        SettingsDeferred {
            when: root.pluginData !== null

            SettingsCard {
                settingKey: "pluginHeader"

                SettingsToggleRow {
                    iconName: root.pluginData?.icon || "extension"
                    text: root.pluginName
                    enabled: !root.operationPending
                    checked: root.isLoaded
                    onToggled: checked => root.setEnabled(checked)
                }

                SettingsRow {
                    iconName: "error"
                    title: I18n.tr("Requires DMS %1", "plugin incompatibility notice, %1 is the required DMS version").arg(root.requiresDms)
                    subtitleColor: Theme.error
                    visible: !root.meetsRequirements
                }

                SettingsRow {
                    visible: root.actionError !== ""
                    subtitle: root.actionError
                    subtitleColor: Theme.error
                }
            }
        }

        SettingsDeferred {
            when: root.pluginData === null

            SettingsCard {
                settingKey: "pluginMissing"

                SettingsRow {
                    iconName: "error"
                    title: I18n.tr("Plugin not found: %1", "plugin settings page error, %1 is the plugin id").arg(root.pluginId)
                }
            }
        }

        SettingsDeferred {
            when: root.pluginData !== null && root.isDesktopPlugin

            SettingsCard {
                settingKey: "pluginDesktopWidgets"

                SettingsNavRow {
                    iconName: "widgets"
                    title: I18n.tr("Desktop widgets")
                    hint: I18n.tr("Desktop widget plugins are configured per widget instance")
                    onClicked: keyboard => root.parentModal?.navigateTo("desktop_widgets", keyboard)
                }
            }
        }

        SettingsCard {
            title: I18n.tr("Settings")
            settingKey: "pluginSettings"
            visible: root.pluginData !== null && (!root.isDesktopPlugin || root.hasManifestSettings)

            SettingsRow {
                subtitle: root.settingsStatus
                visible: root.settingsStatus !== ""
            }

            PluginSettingsHost {
                id: settingsHost
                width: parent.width
                height: implicitHeight
                active: root.isLoaded && root.hasSettings && !root.hasManifestSettings && !root.isSandboxed
                settingsPath: PluginService.pluginComponentUrl(root.pluginId, root.pluginData?.settingsPath)
                visible: loaded
            }

            // By URL: a runtime that cannot sandbox has no type for it, and this page still loads there.
            Loader {
                width: parent.width
                active: root.isLoaded && root.hasSandboxSettings && (Window.window?.visible ?? false)
                visible: active
                source: active ? Qt.resolvedUrl("../Plugins/Sandbox/SandboxedSettings.qml") : ""
                onLoaded: item.pluginId = Qt.binding(() => root.pluginId)
            }

            PluginManifestSettings {
                pluginId: root.isLoaded ? root.pluginId : ""
            }
        }

        SettingsDeferred {
            when: root.pluginData !== null

            SettingsCard {
                title: I18n.tr("Access", "plugin settings page, what the plugin can reach on this computer")
                settingKey: "pluginAccess"
                visible: PluginService.confinesPlugins

                SettingsRow {
                    readonly property bool confined: root.isSandboxed && !root.hasFullAccess

                    iconName: confined ? "shield" : "lock_open"
                    iconColor: confined ? Theme.primary : Theme.warning
                    title: confined ? I18n.tr("Confined", "plugin access level") : I18n.tr("Full access", "plugin access level")
                    subtitle: confined ? I18n.tr("Runs outside the shell. Your files, the network and other programs are out of its reach, apart from what is allowed here.", "plugin access level description") : root.isSandboxed ? I18n.tr("Runs outside the shell, and reaches everything your account can through what is allowed here.", "plugin access level description") : I18n.tr("Runs inside the shell. It reaches everything your account can, and the shell itself.", "plugin access level description")
                    visible: root.runtime !== null && root.isLoaded
                }

                Repeater {
                    model: root.listedPermissions

                    SettingsToggleRow {
                        required property var modelData

                        iconName: PluginService.permissionIcon(modelData.id)
                        text: PluginService.permissionLabel(modelData.id)
                        description: root.permissionNotes(modelData)
                        // The user's own wish to have it in the shell has a switch of its own.
                        visible: modelData.id !== "in_shell" || root.runtime?.reason !== "setting"
                        enabled: !root.operationPending
                        checked: modelData.granted
                        onToggled: checked => root.setPermission(modelData.id, checked)
                    }
                }

                Repeater {
                    model: root.allowedCommands

                    SettingsRow {
                        required property var modelData

                        iconName: "terminal"
                        iconColor: Theme.warning
                        title: modelData.text
                        subtitle: modelData.lasting ? I18n.tr("A command you allowed it", "plugin settings page, below a command line") : I18n.tr("A command you allowed it until the shell restarts", "plugin settings page, below a command line")

                        DActionButton {
                            iconName: "close"
                            tooltipText: I18n.tr("Do not allow it any more", "plugin settings page, tooltip")
                            onClicked: root.forgetCommand(modelData.key)
                        }
                    }
                }

                Repeater {
                    model: root.refusedCommands

                    SettingsRow {
                        required property var modelData

                        iconName: "terminal"
                        title: modelData.text
                        subtitle: modelData.lasting ? I18n.tr("A command you do not allow it", "plugin settings page, below a command line") : I18n.tr("A command you do not allow it until the shell restarts", "plugin settings page, below a command line")

                        DActionButton {
                            iconName: "undo"
                            tooltipText: I18n.tr("Ask again", "plugin settings page, tooltip: the plugin may ask for a refused command again")
                            onClicked: root.forgetCommand(modelData.key)
                        }
                    }
                }

                SettingsToggleRow {
                    iconName: "move_item"
                    text: I18n.tr("Run inside the shell", "plugin setting, run the plugin in the shell's own process instead of one of its own")
                    description: I18n.tr("For a plugin that misbehaves outside of it. Inside the shell nothing is kept from it.", "plugin setting description")
                    visible: !root.isConfined && root.runtime !== null && (root.isSandboxed || root.runtime.reason === "setting")
                    enabled: !root.operationPending
                    checked: root.runtime?.reason === "setting"
                    onToggled: checked => root.setRunInShell(checked)
                }

                SettingsToggleRow {
                    iconName: "call_split"
                    text: I18n.tr("Keep in a process of its own", "plugin setting, do not share a worker process with other plugins")
                    description: I18n.tr("Plugins with the same access share a process. One of its own takes more memory, and keeps a fault in this plugin from the others.", "plugin setting description")
                    visible: root.isSandboxed && !root.isConfined && (root.sharesWorker || SettingsData.getPluginSetting(root.pluginId, "ownWorker", false) === true)
                    enabled: !root.operationPending
                    checked: SettingsData.getPluginSetting(root.pluginId, "ownWorker", false) === true
                    onToggled: checked => root.setOwnWorker(checked)
                }

                Repeater {
                    model: root.grants

                    SettingsRow {
                        required property var modelData
                        readonly property bool sensitive: PluginGrants.isSensitive(modelData)

                        iconName: PluginService.grantIcon(modelData)
                        iconColor: sensitive ? Theme.warning : Theme.primary
                        title: PluginService.grantLabel(modelData)
                        subtitle: modelData.reason ? I18n.trFor(root.pluginId, modelData.reason) : ""
                    }
                }

                SettingsRow {
                    iconName: "block"
                    title: root.sharesWorker ? I18n.tr("Commands refused to it or to a plugin it shares a process with", "sandboxed plugin access list, commands the shell did not run") : I18n.tr("Commands it was refused", "sandboxed plugin access list, commands the plugin tried to run without a grant for them")
                    subtitle: root.refused.join("\n")
                    visible: root.refused.length > 0
                }

                SettingsRow {
                    iconName: "error"
                    title: I18n.tr("The plugin asks for access the shell cannot grant", "sandboxed plugin load error")
                    subtitle: root.grantErrors.join("\n")
                    subtitleColor: Theme.error
                    visible: root.grantErrors.length > 0
                }
            }
        }

        SettingsDeferred {
            when: root.pluginData !== null

            SettingsCard {
                title: I18n.tr("Plugin details", "plugin metadata and maintenance")
                settingKey: "pluginDetails"
                collapsible: true
                expanded: false

                SettingsRow {
                    title: [root.pluginData?.version, root.pluginData?.author].filter(Boolean).join(" · ")
                }
                SettingsRow {
                    subtitle: root.pluginData?.description || ""
                    visible: subtitle !== ""
                }

                SettingsLinkRow {
                    iconName: "code"
                    title: I18n.tr("Plugin Source Code", "plugin settings page, plugin details")
                    subtitle: I18n.tr("Opens %1", "plugin settings page, plugin details, %1 is the link to the plugin source code").arg(root.pluginRepo)
                    visible: root.pluginRepo !== ""
                    url: root.pluginRepo
                }

                SettingsRow {
                    visible: root.permissions.length > 0 && !root.isSandboxed
                    body: Flow {
                        width: parent.width
                        spacing: Theme.spacingXS

                        Repeater {
                            model: root.permissions

                            DBadge {
                                required property string modelData

                                text: modelData
                                color: Theme.primaryHover
                                textColor: Theme.primary
                            }
                        }
                    }
                }

                SettingsRow {
                    iconName: "download"
                    title: I18n.tr("Update plugin")
                    clickable: true
                    visible: DMSService.dmsAvailable && root.isLoaded && root.hasUpdate && !root.isSystemPlugin
                    enabled: !root.operationPending
                    onClicked: root.requestUpdate()
                }

                SettingsRow {
                    iconName: "refresh"
                    title: I18n.tr("Reload plugin")
                    clickable: true
                    visible: root.isLoaded
                    enabled: !root.isReloading && !root.operationPending
                    onClicked: root.reload()
                }

                SettingsRow {
                    iconName: "restart_alt"
                    title: I18n.tr("Reset to default")
                    clickable: true
                    visible: root.hasSettings
                    enabled: !root.operationPending && !root.isReloading && root.hasCustomSettings
                    onClicked: root.requestResetSettings()
                }

                SettingsRow {
                    iconName: "delete"
                    title: I18n.tr("Uninstall plugin")
                    clickable: true
                    visible: DMSService.dmsAvailable && !root.isSystemPlugin
                    enabled: !root.operationPending
                    onClicked: root.requestUninstall()
                }
            }
        }
    }
}
