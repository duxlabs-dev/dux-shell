pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets
import "../../Common/IconFolders.js" as IconFolders

Item {
    id: root

    property var parentModal: null
    property var cachedIconThemes: SettingsData.availableIconThemes
    property bool editLight: SessionData.isLightMode
    readonly property string editThemeKey: SettingsData.iconThemePerMode && editLight ? "iconThemeLight" : "iconThemeDark"
    // The pack being edited, which is not the active one while the picker targets the other mode.
    readonly property string pickedIconTheme: editThemeKey === "iconThemeLight" ? SettingsData.iconThemeLight : SettingsData.iconThemeDark
    readonly property string pickedIconMode: SettingsData.iconThemePerMode ? (editLight ? "light" : "dark") : (SessionData.isLightMode ? "light" : "dark")
    // Dux Icons is built in the theme colors; it has its own options in place of folder recoloring.
    readonly property bool pickedSelfBuiltIcons: IconFolders.isSelf(pickedIconTheme)
    readonly property bool tiledAppIcons: IconFolders.tiledApps(SettingsData.iconAppStyle)
    // In the order of IconFolders.shapes().
    readonly property var iconShapeLabels: [I18n.tr("Circle", "icon shape"), I18n.tr("Squircle", "icon shape"), I18n.tr("Rounded square", "icon shape"), I18n.tr("Square", "icon shape"), I18n.tr("Hexagon", "icon shape"), I18n.tr("Cookie", "icon shape, a circle with a scalloped edge"), I18n.tr("Clover", "icon shape, a square with rounded lobes at its corners")]
    readonly property var iconShapeImages: IconFolders.shapes().map(shape => "svg:" + IconFolders.shapeUrl(shape, Theme.primary.toString()))
    readonly property bool selfBuiltIconsMissing: pickedSelfBuiltIcons && iconFolderProbeDone && iconFolderProbe?.code === "no-generator"
    readonly property bool offersIconFinishStrength: pickedSelfBuiltIcons && IconFolders.offers(iconFolderProbe, "finish-strength")
    // A pack that cannot turn its highlight off only shades or not.
    readonly property var iconFinishes: IconFolders.offers(iconFolderProbe, "highlight") ? IconFolders.finishes() : ["flat", "shaded"]
    readonly property var iconFinishLabels: ({
            "flat": I18n.tr("Flat", "Dux Icons tile finish option, plain tiles"),
            "shaded": I18n.tr("Shaded", "Dux Icons tile finish option, tiles shaded from lighter at the top to darker at the bottom"),
            "highlight": I18n.tr("Highlight", "Dux Icons tile finish option, a thin lit rim just inside each tile edge"),
            "both": I18n.tr("Shaded + highlight", "Dux Icons tile finish option, shaded tiles with a lit rim")
        })
    readonly property var iconAppStyles: IconFolders.appStyles(iconFolderProbe)
    readonly property var iconAppStyleLabels: ({
            "color": I18n.tr("Color", "Dux Icons app icon style option, each app keeps its own colors"),
            "tinted": I18n.tr("Tinted", "Dux Icons app icon style option, each app's own icon repainted in two tones of its tile color"),
            "themed": I18n.tr("Themed", "Dux Icons app icon style option, every app icon is drawn in tones of the theme color"),
            "monochrome": I18n.tr("Monochrome", "Dux Icons app icon style option, every app icon is drawn in near-gray tones"),
            "glass": I18n.tr("Glass", "Dux Icons app icon style option, every app icon is a frosted glyph on a see-through tinted glass tile")
        })
    property string iconFolderProbeTheme: ""
    property var iconFolderProbe: null
    property bool iconFolderProbeDone: false
    property bool iconFolderEnabling: false
    property bool pageActive: false
    property bool previewsBuilt: false
    readonly property var modeTargets: [
        {
            "value": "dark",
            "text": I18n.tr("Dark"),
            "icon": "dark_mode"
        },
        {
            "value": "light",
            "text": I18n.tr("Light"),
            "icon": "light_mode"
        }
    ]
    // A generation of Dux Icons is a new directory, so its preview files move with every rebuild.
    readonly property string iconGeneration: SettingsData.iconFolderState?.applied ?? ""
    property bool libraryStale: false
    onIconGenerationChanged: {
        if (!pageActive) {
            libraryStale = true;
            return;
        }
        themePacks.loadLibrary();
    }
    // Empty while folder recoloring can be turned on for the picked pack.
    readonly property string iconFolderBlocker: {
        if (pickedIconTheme === "System Default")
            return iconFolderProbeText("system-default", "");
        if (!Theme.matugenAvailable)
            return I18n.tr("Install the %1 package for dynamic theming", "matugen installation hint, %1 is the package name").arg("matugen");
        if (!iconFolderProbeDone || iconFolderProbe?.supported)
            return "";
        return iconFolderProbeText(iconFolderProbe?.code ?? "", iconFolderProbe?.reason ?? "");
    }

    // The Go probe's English reason is shown only for a code this shell does not know yet.
    function iconFolderProbeText(code, reason) {
        const unsupported = I18n.tr("%1 is not supported", "folder recolor toggle, %1 is an icon theme name").arg(pickedIconTheme);
        switch (code) {
        case "system-default":
            return I18n.tr("Pick an icon theme first", "folder recolor toggle, disabled while System Default is selected");
        case "not-found":
            return I18n.tr("%1 is not installed", "folder recolor toggle, %1 is an icon theme name").arg(pickedIconTheme);
        case "unreadable":
            return I18n.tr("%1 could not be read", "folder recolor toggle, %1 is an icon theme name").arg(pickedIconTheme);
        case "no-colored-folders":
            return I18n.tr("%1 has no folders that can be recolored", "folder recolor toggle, %1 is an icon theme name").arg(pickedIconTheme);
        case "unsupported-pack":
            return unsupported;
        }
        return reason || unsupported;
    }

    onPickedIconThemeChanged: {
        if (pageActive)
            probeIconFolders(false);
    }
    // Cached pages stay alive off screen, so the theme list and probe catch up only when shown.
    onPageActiveChanged: {
        if (!pageActive)
            return;
        if (!previewsBuilt) {
            previewsBuilt = true;
            libraryStale = false;
            themePacks.refresh();
        } else if (libraryStale) {
            libraryStale = false;
            themePacks.loadLibrary();
        }
        if (iconFolderProbeTheme !== pickedIconTheme)
            probeIconFolders(false);
    }

    function probeIconFolders(enable) {
        const theme = pickedIconTheme;
        iconFolderProbeTheme = theme;
        iconFolderProbe = null;
        iconFolderProbeDone = false;
        iconFolderEnabling = false;
        if (theme === "System Default" || !(enable || SettingsData.iconFolderRecolor || IconFolders.isSelf(theme)))
            return;
        iconFolderEnabling = enable;
        Proc.runCommand(null, [Proc.dmsBin, "matugen", "icon-folders", "--icon-theme", theme, "--mode", pickedIconMode, "--state-dir", Theme.stateDir, "--probe"], (output, exitCode) => {
            if (theme !== root.iconFolderProbeTheme)
                return;
            root.iconFolderProbe = exitCode === 0 ? IconFolders.parseProbe(output) : null;
            root.iconFolderProbeDone = true;
            if (!root.iconFolderEnabling)
                return;
            root.iconFolderEnabling = false;
            if (root.iconFolderProbe?.supported)
                SettingsData.set("iconFolderRecolor", true);
        }, 0, undefined, root);
    }

    function warnIfMissingQtTheme() {
        DMSService.requestQtPlatformThemeStatus(status => {
            if (["gtk3", "qt6ct", "kde"].includes(Quickshell.env("QT_QPA_PLATFORMTHEME")) || Quickshell.env("QT_QPA_PLATFORMTHEME_QT6") === "qt6ct" || SettingsData.qtengineActive || (status?.applied ?? "") !== "")
                return;
            ToastService.showError(I18n.tr("Missing Environment Variables", "qt theme env error title"), I18n.tr("Set one of these environment variables, then restart the shell:\n%1\n\nOnly %2 requires %3 to be installed.", "qt theme env error body, %1 is a list of variable assignments, %2 and %3 are package names").arg(["QT_QPA_PLATFORMTHEME=gtk3", "QT_QPA_PLATFORMTHEME=qt6ct", "QT_QPA_PLATFORMTHEME=qtengine"].join("\n")).arg("qt6ct").arg("qt6ct-kde"));
        });
    }

    ThemePackManager {
        id: themePacks
        kind: "icon"
        parentModal: root.parentModal
    }

    SettingsPage {
        SettingsCard {
            tab: "theme"
            tags: ["icon", "theme", "system"]
            title: I18n.tr("Icons", "settings card title for icon theme and icon options")

            SettingsToggleRow {
                tab: "theme"
                tags: ["icon", "theme", "light", "dark", "mode"]
                settingKey: "iconThemePerMode"
                text: I18n.tr("Separate light and dark")
                checked: SettingsData.iconThemePerMode
                onToggled: checked => SettingsData.setIconThemePerMode(checked)
            }

            ThemePackPicker {
                tab: "theme"
                tags: ["icon", "theme", "system", "light", "dark", "mode", "install", "remove", "delete", "preview", "archive", "manage"]
                settingKey: "iconTheme"
                title: I18n.tr("Theme")
                packs: themePacks
                themes: root.cachedIconThemes || []
                currentValue: root.pickedIconTheme
                previewsActive: root.previewsBuilt
                labelOf: name => IconFolders.label(name)
                detailOf: name => name === "System Default" ? SettingsData.systemDefaultIconTheme : ""
                previewsOf: name => themePacks.iconLibrary[name === "System Default" ? SettingsData.systemDefaultIconTheme : name]?.icons ?? []
                marksOf: name => {
                    if (!SettingsData.iconThemePerMode)
                        return [];
                    return (name === SettingsData.iconThemeDark ? ["dark_mode"] : []).concat(name === SettingsData.iconThemeLight ? ["light_mode"] : []);
                }
                removableOf: name => (themePacks.iconLibrary[name]?.removable ?? false) && ![SettingsData.iconThemeDark, SettingsData.iconThemeLight, SettingsData.systemDefaultIconTheme].includes(name)
                targetOptions: SettingsData.iconThemePerMode ? root.modeTargets : []
                targetValue: root.editLight ? "light" : "dark"
                resetKeys: [root.editThemeKey]
                resetByKeys: false
                onResetRequested: SettingsData.setIconThemeForMode(SettingsData.specDefault(root.editThemeKey), root.editThemeKey === "iconThemeLight")
                onTargetPicked: value => root.editLight = value === "light"
                onPicked: name => {
                    SettingsData.setIconThemeForMode(name, root.editThemeKey === "iconThemeLight");
                    root.warnIfMissingQtTheme();
                }
            }

            SettingsDropdownRow {
                visible: root.pickedSelfBuiltIcons
                tab: "theme"
                tags: ["icon", "shape", "tile", "base", "plate", "badge", "circle", "squircle", "rounded", "square", "hexagon", "cookie", "clover", "dux"]
                settingKey: "iconShape"
                text: I18n.tr("Icon shape", "Dux Icons setting, the outline of the tile behind every icon")
                enabled: !root.selfBuiltIconsMissing
                options: root.iconShapeLabels
                optionValues: IconFolders.shapes()
                optionImages: root.iconShapeImages
                currentValue: SettingsData.iconShape
                onValueChanged: value => SettingsData.set("iconShape", value)
            }

            SettingsDropdownRow {
                visible: root.pickedSelfBuiltIcons
                tab: "theme"
                tags: ["icon", "app", "style", "color", "colour", "tinted", "duotone", "themed", "monochrome", "mono", "gray", "grey", "tint", "clear", "glass", "translucent", "dux", "dynamic"]
                settingKey: "iconAppStyle"
                text: I18n.tr("App icon style", "Dux Icons setting, how app icons are colored")
                enabled: !root.selfBuiltIconsMissing
                options: root.iconAppStyles.map(style => root.iconAppStyleLabels[style])
                optionValues: root.iconAppStyles
                currentValue: SettingsData.iconAppStyle
                onValueChanged: value => SettingsData.set("iconAppStyle", value)
            }

            SettingsDropdownRow {
                visible: root.pickedSelfBuiltIcons
                tab: "theme"
                tags: ["icon", "finish", "gradient", "shade", "shaded", "shading", "highlight", "rim", "edge", "shine", "flat", "tile", "base", "plate", "badge", "dux"]
                settingKey: "iconFinish"
                text: I18n.tr("Tile finish", "Dux Icons setting, how each icon tile is shaded and lit")
                description: SettingsData.iconAppStyle === "glass" ? I18n.tr("Glass app tiles keep their own sheen and rim", "Dux Icons tile finish description when the Glass app style is picked") : ""
                enabled: !root.selfBuiltIconsMissing
                options: root.iconFinishes.map(finish => root.iconFinishLabels[finish])
                optionValues: root.iconFinishes
                currentValue: SettingsData.iconFinish
                onValueChanged: value => SettingsData.set("iconFinish", value)
            }

            // -1 is the pack's own strength; quantized stops and debounced commit avoid rebuilding while dragging or stepping.
            SettingsToggleSliderRow {
                visible: root.offersIconFinishStrength && (SettingsData.iconFinish !== "flat" || SettingsData.iconAppStyle === "glass")
                tab: "theme"
                tags: ["icon", "finish", "strength", "shade", "highlight", "glass", "frost", "frosted", "clear", "liquid", "transparency", "opacity", "dux"]
                settingKey: "iconFinishStrength"
                text: I18n.tr("Finish strength", "Dux Icons setting, how strong the tile shading and highlight are")
                sliderText: I18n.tr("Strength")
                enabled: !root.selfBuiltIconsMissing
                checked: SettingsData.iconFinishStrength >= 0
                value: Math.max(0, SettingsData.iconFinishStrength)
                minimum: 0
                maximum: 100
                step: 10
                showStops: true
                modified: checked
                onToggled: checked => {
                    finishStrengthCommit.stop();
                    finishStrengthCommit.pendingValue = -1;
                    SettingsData.set("iconFinishStrength", checked ? 50 : -1);
                }
                onResetRequested: {
                    finishStrengthCommit.stop();
                    finishStrengthCommit.pendingValue = -1;
                    SettingsData.set("iconFinishStrength", -1);
                }
                onSliderDragFinished: finalValue => {
                    finishStrengthCommit.pendingValue = finalValue;
                    finishStrengthCommit.restart();
                }
                Component.onDestruction: {
                    if (finishStrengthCommit.running && finishStrengthCommit.pendingValue >= 0) {
                        const finalValue = finishStrengthCommit.pendingValue;
                        finishStrengthCommit.stop();
                        finishStrengthCommit.pendingValue = -1;
                        SettingsData.set("iconFinishStrength", finalValue);
                    }
                }

                Timer {
                    id: finishStrengthCommit

                    property int pendingValue: -1

                    interval: Timing.debounceLong
                    repeat: false
                    onTriggered: {
                        if (pendingValue < 0)
                            return;
                        const finalValue = pendingValue;
                        pendingValue = -1;
                        SettingsData.set("iconFinishStrength", finalValue);
                    }
                }
            }

            SettingsDropdownRow {
                visible: root.pickedSelfBuiltIcons && root.tiledAppIcons
                tab: "theme"
                tags: ["icon", "tile", "base", "plate", "badge", "color", "colour", "app", "theme", "edge", "match", "ring", "dux"]
                settingKey: "iconTileColor"
                text: I18n.tr("Tile color", "Dux Icons setting, where the color of the tile behind each app icon comes from")
                enabled: !root.selfBuiltIconsMissing
                options: [I18n.tr("Theme", "Dux Icons tile color option, tiles take the theme colors"), I18n.tr("App color", "Dux Icons tile color option, each tile takes a color from its app's icon"), I18n.tr("Edge Match", "Dux Icons tile color option, each tile takes the color of the app icon's own background, and the icon grows to fill it without touching the edge"), I18n.tr("Ring", "Dux Icons tile color option, a neutral tile with a ring in the app's color")]
                optionValues: ["theme", "app", "edge", "ring"]
                currentValue: SettingsData.iconTileColor
                onValueChanged: value => SettingsData.set("iconTileColor", value)
            }

            SettingsDropdownRow {
                visible: root.pickedSelfBuiltIcons && root.tiledAppIcons && ["app", "edge", "ring"].includes(SettingsData.iconTileColor)
                tab: "theme"
                tags: ["icon", "tile", "base", "plate", "badge", "color", "colour", "app", "source", "common", "dux"]
                settingKey: "iconColorSource"
                text: I18n.tr("App color", "Dux Icons setting, how the tile color is picked from an app's icon")
                enabled: !root.selfBuiltIconsMissing
                options: [I18n.tr("Best match", "Dux Icons app color source option, picks the color the way the wallpaper's theme color is picked"), I18n.tr("Most common", "Dux Icons app color source option, picks the color that covers most of the icon")]
                optionValues: ["score", "common"]
                currentValue: SettingsData.iconColorSource
                onValueChanged: value => SettingsData.set("iconColorSource", value)
            }

            SettingsDropdownRow {
                visible: root.pickedSelfBuiltIcons && IconFolders.tileStyled(SettingsData.iconAppStyle, SettingsData.iconTileColor)
                tab: "theme"
                tags: ["icon", "tile", "base", "plate", "badge", "style", "vivid", "muted", "tonal", "app", "dux"]
                settingKey: "iconTileStyle"
                text: I18n.tr("Tile style", "Dux Icons setting, how strong the app's own color is on its tile")
                enabled: !root.selfBuiltIconsMissing
                options: [I18n.tr("Tonal", "Dux Icons tile style option, a soft tone of the app's color"), I18n.tr("Vivid", "Dux Icons tile style option, the app's color as strong as in its icon"), I18n.tr("Muted", "Dux Icons tile style option, a near-gray tint of the app's color", true)]
                optionValues: ["tonal", "content", "neutral"]
                currentValue: SettingsData.iconTileStyle
                onValueChanged: value => SettingsData.set("iconTileStyle", value)
            }

            SettingsDropdownRow {
                visible: root.pickedSelfBuiltIcons
                tab: "theme"
                tags: ["icon", "file", "files", "folder", "folders", "mime", "type", "color", "colour", "tile", "standard", "base", "papirus", "dux"]
                settingKey: "iconFileStyle"
                text: I18n.tr("Files & folders", "Dux Icons setting, how file and folder icons are drawn")
                enabled: !root.selfBuiltIconsMissing
                options: [I18n.tr("Standard", "Dux Icons files and folders option, files and folders sit on the theme tile like every other icon"), I18n.tr("Color", "Dux Icons files and folders option, colored folders and a color for each file type, like Papirus")]
                optionValues: ["standard", "color"]
                currentValue: SettingsData.iconFileStyle
                onValueChanged: value => SettingsData.set("iconFileStyle", value)
            }

            SettingsToggleRow {
                visible: !root.pickedSelfBuiltIcons
                tab: "theme"
                tags: ["icon", "folder", "color", "recolor", "theme", "matugen", "dynamic"]
                settingKey: "iconFolderRecolor"
                text: I18n.tr("Match folder colors to theme", "icon theme toggle, recolors the picked icon pack's folders with the theme colors")
                enabled: SettingsData.iconFolderRecolor || root.iconFolderBlocker === ""
                toggling: root.iconFolderEnabling
                checked: SettingsData.iconFolderRecolor
                onToggled: checked => {
                    if (checked)
                        root.probeIconFolders(true);
                    else
                        SettingsData.set("iconFolderRecolor", false);
                }
            }
        }
    }
}
