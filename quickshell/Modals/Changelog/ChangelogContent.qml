pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.Settings.Widgets

Column {
    id: root

    readonly property var features: [
        {
            "icon": "memory",
            "shape": "softBurst",
            "hoverShape": "flower",
            "accent": "purple",
            "heading": "dux-qt-runtime",
            "description": I18n.tr("Starts up to 3x faster than 2.1 and uses up to 40% less memory and 35% less GPU memory.", "release highlight description"),
            "target": Site.web + "/blog/v2-2-release#dux-qt-runtime"
        },
        {
            "icon": "tune",
            "shape": "cookie9",
            "hoverShape": "sunny",
            "accent": "blue",
            "heading": I18n.tr("Control Center"),
            "description": I18n.tr("Multiple pages, improved editor, new Airplane Mode and screenshot tiles.", "release highlight description"),
            "target": Site.web + "/blog/v2-2-release#control-center"
        },
        {
            "icon": "switch_account",
            "shape": "clover4",
            "hoverShape": "cookie4",
            "accent": "green",
            "heading": I18n.tr("Profiles"),
            "description": I18n.tr("Save and switch settings profiles. Try out a new rice and go back anytime, or share it with others.", "release highlight description"),
            "target": "profiles"
        },
        {
            "icon": "lan",
            "shape": "sunny",
            "hoverShape": "softBurst",
            "accent": "pink",
            "heading": I18n.tr("Network"),
            "description": I18n.tr("Manage all your NetworkManager connections from Settings, including enterprise networks and VPNs.", "release highlight description"),
            "target": "network_connections"
        },
        {
            "icon": "palette",
            "shape": "flower",
            "hoverShape": "sunny",
            "accent": "green",
            "heading": I18n.tr("Appearance"),
            "description": I18n.tr("Install and preview cursor themes, see fonts as you pick them, and theme KDE apps outside Plasma.", "release highlight description"),
            "target": "personalization"
        },
        {
            "icon": "draw",
            "shape": "cookie6",
            "hoverShape": "gem",
            "accent": "orange",
            "heading": I18n.tr("Annotation", "release highlight title"),
            "description": I18n.tr("Draw on screenshots or on your screen directly, with arrow, text and pixelation tools.", "release highlight description"),
            "target": "screenshot"
        },
        {
            "icon": "folder_special",
            "shape": "clover8",
            "hoverShape": "puffy",
            "accent": "yellow",
            "heading": "Dux Files",
            "description": I18n.tr("A new window layout with tabs, navigation controls, and a status bar.", "release highlight description"),
            "target": Site.docs + "/dfiles"
        },
        {
            "icon": "edit_note",
            "shape": "gem",
            "hoverShape": "cookie6",
            "accent": "orange",
            "heading": "Dux Edit",
            "description": I18n.tr("Edit text and Markdown with tabs, preview, spellcheck, and crash recovery.", "release highlight description"),
            "target": Site.docs + "/dedit"
        },
        {
            "icon": "interests",
            "shape": "puffy",
            "hoverShape": "clover8",
            "accent": "teal",
            "heading": "Dux Icons",
            "description": I18n.tr("Match app, folder, and file icons to your Material colors.", "release highlight description"),
            "target": Site.docs + "/dicons"
        }
    ]

    readonly property var additions: [
        {
            "icon": "folder_open",
            "accent": "teal",
            "title": I18n.tr("Launcher"),
            "subtitle": I18n.tr("Group apps in folders. Browse the icons view and see thumbnails for media files.", "release highlight description"),
            "target": "launcher"
        },
        {
            "icon": "monitor_heart",
            "accent": "pink",
            "title": I18n.tr("System Monitor"),
            "subtitle": I18n.tr("CPU, memory, and more in one bar widget and dash card. Pause processes or change their priority.", "release highlight description"),
            "target": "system_monitor"
        },
        {
            "icon": "lock",
            "accent": "purple",
            "title": I18n.tr("Lock screen"),
            "subtitle": I18n.tr("Fade in and out of the lock screen. Show blurred wallpaper on inactive monitors.", "release highlight description"),
            "target": "lock_screen"
        },
        {
            "icon": "animation",
            "accent": "teal",
            "title": I18n.tr("Compositors", "release highlight title"),
            "subtitle": I18n.tr("Choose animation styles for niri, Hyprland, or mangowm. Use a scratchpad on niri.", "release highlight description"),
            "target": "compositor_animations"
        },
        {
            "icon": "schedule",
            "accent": "orange",
            "title": I18n.tr("Clock"),
            "subtitle": I18n.tr("Show a second time zone beside the clock, or more time zones on hover.", "release highlight description"),
            "target": "date_time"
        },
        {
            "icon": "extension",
            "accent": "pink",
            "title": I18n.tr("Plugins"),
            "subtitle": I18n.tr("Reset a plugin's settings, or disable all plugins and restore them later.", "release highlight description"),
            "target": "plugins"
        },
        {
            "icon": "timer",
            "accent": "blue",
            "title": I18n.tr("Live activities"),
            "subtitle": I18n.tr("Plugins can now show timers, progress and more in the island. We plan to use this more in future releases.", "release highlight description"),
            "target": Site.docs + "/dms/island#live-activities"
        },
        {
            "icon": "deployed_code",
            "accent": "green",
            "title": I18n.tr("New distributions", "release highlight title"),
            "subtitle": I18n.tr("Install DMS on Linux Mint and AerynOS with the Dux installer.", "release highlight description"),
            "target": Site.docs + "/duxinstall"
        }
    ]

    function open(target) {
        if (target.startsWith("https://")) {
            Qt.openUrlExternally(target);
            return;
        }
        if (target === "system_monitor") {
            PopoutService.showProcessListModal();
            return;
        }
        PopoutService.openSettingsWithTab(target);
    }

    spacing: Theme.spacingL

    ChangelogHero {
        width: parent.width
    }

    Grid {
        id: grid

        readonly property real cardWidth: (width - columnSpacing * (columns - 1)) / columns
        readonly property real cellHeight: {
            let tallest = 0;
            for (const card of children)
                tallest = Math.max(tallest, card.implicitHeight ?? 0);
            return tallest;
        }

        width: parent.width
        columns: 3
        rowSpacing: Theme.spacingS
        columnSpacing: Theme.spacingS
        layoutDirection: I18n.isRtl ? Qt.RightToLeft : Qt.LeftToRight

        Repeater {
            model: root.features

            delegate: FeatureCard {
                required property var modelData

                width: grid.cardWidth
                height: grid.cellHeight
                iconName: modelData.icon
                shape: modelData.shape
                hoverShape: modelData.hoverShape
                accent: modelData.accent
                heading: modelData.heading
                description: modelData.description
                onClicked: root.open(modelData.target)
            }
        }
    }

    SettingsCard {
        title: I18n.tr("More in %1", "changelog card title, %1 is a version").arg(ChangelogService.currentVersion)

        Repeater {
            model: root.additions

            delegate: SettingsRow {
                id: addition

                required property var modelData

                readonly property var accentPair: Theme.accent(modelData.accent)

                title: modelData.title
                subtitle: modelData.subtitle
                resetKeys: []
                clickable: modelData.target !== ""
                showChevron: clickable
                onClicked: root.open(modelData.target)

                leading: Rectangle {
                    width: SettingsMetrics.navIconSize
                    height: width
                    radius: Theme.fullRadius(width, height)
                    color: addition.accentPair?.container ?? Theme.primaryContainer

                    DIcon {
                        anchors.centerIn: parent
                        name: addition.modelData.icon
                        size: Theme.iconSizeMedium
                        color: addition.accentPair?.onContainer ?? Theme.onPrimaryContainer
                    }
                }
            }
        }
    }

    Column {
        width: parent.width
        visible: ChangelogService.release !== null
        spacing: 0

        SettingsSectionLabel {
            text: I18n.tr("What changed", "changelog section heading listing the changes in a release")
        }

        ReleaseNotesCard {
            width: parent.width
            release: ChangelogService.release
            showTitle: false
        }
    }
}
