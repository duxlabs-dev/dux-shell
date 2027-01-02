import QtQuick
import qs.Common
import qs.Services

SettingsNavRow {
    id: root

    property string target: ""
    property string section: ""
    property string settingLabel: ""
    property string reason: ""
    property var parentModal: null

    readonly property string resolvedTarget: target || "frame"
    readonly property string tabName: {
        switch (resolvedTarget) {
        case "surfaces":
            return "theme_surfaces";
        case "shadows":
            return "surface_shadows";
        case "appearance":
            return "dankbar_appearance";
        default:
            return section === "frameConnectedOptions" ? "dankbar_settings" : "dankbar_appearance";
        }
    }

    title: settingLabel
    hint: reason
    iconName: {
        switch (resolvedTarget) {
        case "surfaces":
            return "layers";
        case "shadows":
            return "tonality";
        case "appearance":
            return "rounded_corner";
        default:
            return "frame_source";
        }
    }
    trailingBadge: {
        switch (resolvedTarget) {
        case "surfaces":
            return I18n.tr("Interface style");
        case "shadows":
            return I18n.tr("Shadows");
        case "appearance":
            return I18n.tr("Open Appearance", "settings: button that opens the bar Appearance tab");
        default:
            return I18n.tr("Open Frame", "settings: button that opens the Frame tab");
        }
    }
    onClicked: keyboard => {
        if (!parentModal)
            return;
        if (section)
            SettingsSearchService.navigateToSection(section);
        parentModal.navigateTo(tabName, keyboard);
    }
}
