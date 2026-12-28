import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import "ControllerUtils.js" as Utils
import "LiveSections.js" as Live
import "../../Common/settings/AppFolders.js" as AppFolders

DContextMenu {
    id: root

    property var item: null
    property var controller: null
    property var searchField: null
    property var parentHandler: null
    property string pinDockId: ""

    readonly property bool isCoreApp: item?.type === "app" && !!item?.isCore
    readonly property var coreAppData: isCoreApp ? item?.data ?? null : null
    readonly property var desktopEntry: !isCoreApp ? (item?.data ?? null) : null
    readonly property string appId: {
        if (isCoreApp)
            return item?.id || coreAppData?.builtInPluginId || "";
        return desktopEntry?.id || desktopEntry?.execString || "";
    }
    readonly property bool isPinned: SessionData.isDockAppPinned(pinDockId, appId)
    readonly property bool isRegularApp: item?.type === "app" && !item.isCore && desktopEntry
    readonly property bool isFlatpakApp: isRegularApp && (item?.source === "flatpak" || !!item?.flatpakId || Utils.classifyAppSource(desktopEntry) === "flatpak")
    readonly property string flatpakAppId: item?.flatpakId || (isFlatpakApp ? Utils.extractFlatpakAppId(desktopEntry) : "")
    readonly property bool isPluginItem: item?.type === "plugin"
    readonly property bool isFolderItem: item?.type === "folder"

    property var pendingAfterHide: null
    property bool foldersExpanded: false

    signal editAppRequested(var app)

    layerNamespace: "dms:launcher-context-menu"
    keyboardNavigable: true

    menuItems: {
        if (isFolderItem)
            return folderMenuItems();

        if (item?.type === "live_section")
            return liveSectionMenuItems();

        if (isPluginItem)
            return getPluginContextMenuActions().map(act => ({
                        type: "item",
                        icon: act.icon || "play_arrow",
                        text: act.text || act.name || "",
                        action: () => executePluginAction(act)
                    }));

        if (item?.type !== "app" && item?.actions?.length > 0)
            return item.actions.map(act => ({
                        type: "item",
                        icon: act.icon || "play_arrow",
                        text: act.name || "",
                        action: () => executeLauncherAction(act)
                    }));

        const items = [];
        if (item?.type === "app" && pinDockId)
            items.push({
                type: "item",
                icon: isPinned ? "keep_off" : "push_pin",
                text: isPinned ? I18n.tr("Unpin from Dock") : I18n.tr("Pin to Dock"),
                action: togglePin
            });
        if (isRegularApp) {
            items.push({
                type: "item",
                icon: "visibility_off",
                text: I18n.tr("Hide App"),
                action: hideCurrentApp
            });
            items.push({
                type: "item",
                icon: "edit",
                text: I18n.tr("Edit App"),
                action: editCurrentApp
            });
        }
        if (item?.type === "app") {
            items.push({
                type: "separator"
            });
            items.push(...appFolderMenuItems());
        }
        if (item?.actions?.length > 0) {
            items.push({
                type: "separator"
            });
            for (const act of item.actions)
                items.push({
                    type: "item",
                    icon: act.icon || "play_arrow",
                    text: act.name || "",
                    action: () => executeDesktopAction(act)
                });
        }
        items.push({
            type: "separator"
        });
        if (isRegularApp && SessionService.nvidiaCommand)
            items.push({
                type: "item",
                icon: "memory",
                text: I18n.tr("Launch on dGPU"),
                action: launchWithNvidia
            });
        items.push({
            type: "item",
            icon: "launch",
            text: I18n.tr("Launch", "verb, start an application"),
            action: launchApp
        });
        if (isFlatpakApp && flatpakAppId)
            items.push({
                type: "separator"
            }, {
                type: "item",
                icon: "delete",
                text: I18n.tr("Uninstall", "context menu action to uninstall app") + "…",
                isDestructive: true,
                action: uninstallCurrentApp
            });
        return items;
    }

    onRenderActiveChanged: {
        foldersExpanded = false;
        if (renderActive)
            return;
        if (parentHandler)
            parentHandler.enabled = true;
        if (searchField?.visible)
            Qt.callLater(() => searchField.forceActiveFocus());
        if (!pendingAfterHide)
            return;
        // Run after search refocus so the rename field keeps focus.
        Qt.callLater(pendingAfterHide);
        pendingAfterHide = null;
    }

    function hasContextMenuActions(spotlightItem) {
        if (!spotlightItem)
            return false;
        if (spotlightItem.type === "app" || spotlightItem.type === "folder" || spotlightItem.type === "live_section")
            return true;
        if (spotlightItem.type === "plugin" && spotlightItem.pluginId) {
            const instance = PluginService.pluginInstances[spotlightItem.pluginId];
            if (typeof instance?.getContextMenuActions !== "function")
                return false;
            const actions = instance.getContextMenuActions(spotlightItem.data);
            return Array.isArray(actions) && actions.length > 0;
        }
        return spotlightItem.actions?.length > 0;
    }

    function appFolderMenuItems() {
        if (SessionData.launcherFolderForApp(appId))
            return [{
                    type: "item",
                    icon: "folder_off",
                    text: I18n.tr("Remove from folder"),
                    action: removeFromFolder
                }];

        return [
            {
                type: "item",
                icon: "create_new_folder",
                text: I18n.tr("Create folder"),
                action: createFolder
            }
        ].concat(AppFolders.addToFolderEntries(SessionData.launcherFolders, {
            header: I18n.tr("Add to folder"),
            label: folder => I18n.tr("Add to %1").arg(folder.name),
            indent: Theme.spacingS,
            expanded: root.foldersExpanded,
            toggle: () => root.foldersExpanded = !root.foldersExpanded,
            add: folder => root.addToFolder(folder.id)
        }));
    }

    // Hidden sections are not shown, so any section header offers to show them again
    function liveSectionMenuItems() {
        const section = item.data;
        const set = (patch, id = Live.pluginOf(section.id)) => ({[id]: patch});
        const entry = (icon, text, patches) => ({
                type: "item",
                icon: icon,
                text: text,
                action: () => controller.patchLiveSections(patches)
            });
        const settings = SettingsData.launcherSectionSettings ?? {};
        const ids = Object.keys(PluginService.availablePlugins).filter(id => PluginService.availablePlugins[id].launcherSection);
        const show = id => entry("visibility", I18n.tr("Show %1", "launcher live section menu, %1 is a hidden section's plugin name").arg(controller.getPluginMetadata(id).name), set({mode: undefined}, id));
        const hidden = ids.filter(id => controller.liveSections && settings[id]?.mode === "hidden").map(show);
        if (!Live.isLive(section.id) || section.when === "hidden")
            return hidden;
        const items = [
            entry("visibility_off", I18n.tr("Hide", "launcher live section menu"), set({mode: "hidden"})),
            entry(section.when === "empty" ? "check_box" : "check_box_outline_blank", I18n.tr("Only with empty search", "launcher live section menu"), set({mode: section.when === "empty" ? "shown" : "empty"}))
        ];
        for (const [step, icon, text] of [[-1, "arrow_upward", I18n.tr("Move up", "launcher live section menu")], [1, "arrow_downward", I18n.tr("Move down", "launcher live section menu")]]) {
            const orders = Live.move(controller.sections, section.id, step, ids, settings);
            if (orders)
                items.push(entry(icon, text, orders));
        }
        return items.concat(hidden);
    }

    function folderMenuItems() {
        return [
            {
                type: "item",
                icon: "folder_open",
                text: I18n.tr("Open"),
                action: openFolder
            },
            {
                type: "item",
                icon: "edit",
                text: I18n.tr("Rename"),
                action: renameFolder
            },
            {
                type: "separator"
            },
            {
                type: "item",
                icon: "folder_delete",
                text: I18n.tr("Dissolve folder"),
                action: dissolveFolder
            }
        ];
    }

    function getPluginContextMenuActions() {
        if (!isPluginItem || !item?.pluginId)
            return [];
        const instance = PluginService.pluginInstances[item.pluginId];
        if (typeof instance?.getContextMenuActions !== "function")
            return [];
        const actions = instance.getContextMenuActions(item.data);
        return Array.isArray(actions) ? actions : [];
    }

    function show(x, y, spotlightItem, fromKeyboard) {
        if (!spotlightItem?.data)
            return;
        item = spotlightItem;
        if (!menuItems.length)
            return;

        const modal = parentHandler?.parentModal ?? null;
        const screenRef = modal?.effectiveScreen ?? parentHandler?.Window?.window?.screen ?? searchField?.Window?.window?.screen ?? null;
        const screenX = screenRef?.x || 0;
        const screenY = screenRef?.y || 0;
        const screenRelativeX = modal ? ((modal.alignedX ?? 0) + x) : ((parentHandler ? parentHandler.mapToGlobal(x, y).x : x) - screenX);
        const screenRelativeY = modal ? ((modal.alignedY ?? 0) + y) : ((parentHandler ? parentHandler.mapToGlobal(x, y).y : y) - screenY);

        pinDockId = SettingsData.dockConfigForAction(screenRef)?.id ?? "";
        if (parentHandler)
            parentHandler.enabled = false;
        IdleSurfaces.surfaceFor("context-menu", screenRef?.name ?? "")?.remap();
        Qt.callLater(open, screenRef, screenRelativeX + Theme.spacingXS, screenRelativeY + Theme.spacingXS, fromKeyboard);
    }

    function executePluginAction(actionOrObj) {
        const actionFunc = typeof actionOrObj === "function" ? actionOrObj : actionOrObj?.action;
        const closeLauncher = typeof actionOrObj === "object" && actionOrObj?.closeLauncher;
        if (typeof actionFunc === "function")
            actionFunc();
        if (closeLauncher)
            controller?.itemExecuted();
        else
            controller?.performSearch();
        hide();
    }

    function executeLauncherAction(actionData) {
        if (!controller || !item || !actionData)
            return;
        controller.executeAction(item, actionData);
        hide();
    }

    function togglePin() {
        if (!appId || !SettingsData.getDockConfig(pinDockId))
            return;
        if (!isPinned)
            SettingsData.ensureDockApps(pinDockId);
        SessionData.setDockAppPinned(pinDockId, appId, !isPinned);
        hide();
    }

    function removeFromFolder() {
        if (!appId)
            return;
        SessionData.removeAppFromLauncherFolder(appId);
    }

    function addToFolder(folderId) {
        if (!appId)
            return;
        SessionData.addAppToLauncherFolder(folderId, appId);
    }

    function runAfterHide(fn) {
        pendingAfterHide = fn;
        hide();
    }

    function createFolder() {
        if (!appId || !controller)
            return;
        const ids = [appId];
        const target = controller;
        runAfterHide(() => target.createFolderWith(ids));
    }

    function openFolder() {
        const folderId = item?.data?.folderId;
        if (!folderId)
            return;
        controller?.openLauncherFolder(folderId);
    }

    function renameFolder() {
        const folderId = item?.data?.folderId;
        if (!folderId || !controller)
            return;
        const target = controller;
        runAfterHide(() => target.openLauncherFolder(folderId, true));
    }

    function dissolveFolder() {
        const folderId = item?.data?.folderId;
        if (!folderId)
            return;
        SessionData.dissolveLauncherFolder(folderId);
    }

    function hideCurrentApp() {
        if (!appId)
            return;
        SessionData.hideApp(appId);
        controller?.performSearch();
        hide();
    }

    function editCurrentApp() {
        if (!desktopEntry)
            return;
        editAppRequested(desktopEntry);
        hide();
    }

    function uninstallCurrentApp() {
        if (!isFlatpakApp || !flatpakAppId)
            return;
        const targetFlatpakId = flatpakAppId;
        const appName = item?.name || desktopEntry?.name || flatpakAppId;
        const currentAppId = appId;
        hide();
        controller?.itemExecuted();
        AppSearchService.requestUninstallFlatpak(currentAppId, appName, targetFlatpakId);
    }

    function launchApp() {
        if (isCoreApp) {
            if (!coreAppData)
                return;
            AppSearchService.executeCoreApp(coreAppData);
            controller?.itemExecuted();
            hide();
            return;
        }
        if (!desktopEntry)
            return;
        SessionService.launchDesktopEntry(desktopEntry);
        AppUsageHistoryData.addAppUsage(desktopEntry);
        controller?.itemExecuted();
        hide();
    }

    function launchWithNvidia() {
        if (!desktopEntry)
            return;
        SessionService.launchDesktopEntry(desktopEntry, true);
        AppUsageHistoryData.addAppUsage(desktopEntry);
        controller?.itemExecuted();
        hide();
    }

    function executeDesktopAction(actionData) {
        if (!desktopEntry || !actionData)
            return;
        SessionService.launchDesktopAction(desktopEntry, actionData.actionData || actionData);
        AppUsageHistoryData.addAppUsage(desktopEntry);
        controller?.itemExecuted();
        hide();
    }
}
