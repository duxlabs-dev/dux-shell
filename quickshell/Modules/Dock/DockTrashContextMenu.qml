import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets

DockContextMenuBase {
    id: root

    property var dockApps: null

    layerNamespace: "dms:dock-trash-context-menu"

    function showForButton(button, dockHeight, dockScreen, parentDockApps) {
        dockApps = parentDockApps || null;
        options = parentDockApps?.options ?? ({});
        show(button, dockHeight, dockScreen);
    }

    DMenuItem {
        iconName: "folder_open"
        text: I18n.tr("Open Trash")
        onClicked: {
            TrashService.openTrash(root.options);
            root.close();
        }
    }

    DMenuItem {
        iconName: "delete_forever"
        danger: true
        enabled: !TrashService.isEmpty
        text: TrashService.isEmpty ? I18n.tr("Empty Trash") : I18n.tr("Empty Trash (%1)", "verb, dock trash menu action, %1 is the item count").arg(TrashService.count)
        onClicked: {
            TrashService.requestEmptyTrash();
            root.close();
        }
    }

    DMenuDivider {}

    DMenuItem {
        iconName: "settings"
        text: I18n.tr("Settings")
        onClicked: {
            SettingsSearchService.navigateToSection("dockTrash");
            PopoutService.openSettingsWithTab("dock_widgets");
            root.close();
        }
    }
}
