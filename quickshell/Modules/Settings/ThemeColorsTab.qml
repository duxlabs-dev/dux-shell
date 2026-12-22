pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Modals.Common
import qs.Modals.FileBrowser
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/ThemePalette.js" as ThemePalette
import "../../DCommon/Common/MaterialWallpaper.js" as Art

Item {
    id: themeColorsTab

    property var parentModal: null
    property bool pageActive: false
    property string pendingExtractJson: ""
    property var cachedSourceModes: Theme.availableSourceModes.map(option => option.label)
    readonly property string matugenPreviewKey: MatugenPreviewService.key
    readonly property bool matugenAvailable: Theme.matugenAvailable
    readonly property bool dynamicTheme: Theme.currentTheme === Theme.dynamic && Theme.currentThemeCategory !== "registry"
    readonly property var currentPalette: ThemePalette.pick({
        "primary": Theme.primary,
        "secondary": Theme.secondary,
        "tertiary": Theme.tertiary,
        "primaryContainer": Theme.primaryContainer,
        "info": Theme.info,
        "error": Theme.error,
        "warning": Theme.warning
    })
    readonly property var matugenSpecs: [
        {
            "value": "2021",
            "text": "2021"
        },
        {
            "value": "2025",
            "text": "2025"
        },
        {
            "value": "dms",
            "text": "Dux"
        }
    ]
    readonly property var surfaceTints: [
        {
            "value": "off",
            "text": I18n.tr("Off")
        },
        {
            "value": "low",
            "text": I18n.tr("Low")
        },
        {
            "value": "default",
            "text": I18n.tr("Default")
        },
        {
            "value": "high",
            "text": I18n.tr("High")
        }
    ]
    readonly property var presetThemes: ["blue", "purple", "green", "orange", "red", "cyan", "pink", "amber", "coral", "monochrome"]
    readonly property string themeSource: {
        if (Theme.currentThemeCategory === "registry")
            return "registry";
        if (Theme.currentTheme === Theme.dynamic)
            return "dynamic";
        if (Theme.currentThemeName === "custom")
            return "custom";
        return "generic";
    }
    readonly property var themeSources: {
        const sources = [
            {
                "value": "dynamic",
                "text": I18n.tr("Wallpaper", "theme category option"),
                "icon": "wallpaper"
            },
            {
                "value": "generic",
                "text": I18n.tr("Generic", "theme category option"),
                "icon": "palette"
            },
            {
                "value": "custom",
                "text": I18n.tr("Custom", "theme category option"),
                "icon": "colorize"
            }
        ];
        if (DMSService.dmsAvailable)
            sources.push({
                "value": "registry",
                "text": I18n.tr("Browse", "theme category option"),
                "icon": "travel_explore"
            });
        return sources;
    }
    readonly property bool materialWallpaper: Theme.rawWallpaperPath === ""
    readonly property var materialTarget: SessionData.materialWallpaperTarget(Theme.wallpaperSourceScreen)
    readonly property var materialEntry: SessionData.materialWallpaperEntry(materialTarget)
    readonly property string pendingThemeInstall: PopoutService.pendingThemeInstall
    // Cached pages stay alive off screen, so previews are only rebuilt while this one is shown.
    onPageActiveChanged: {
        if (pageActive)
            MatugenPreviewService.refresh();
    }
    onMatugenPreviewKeyChanged: {
        if (pageActive)
            MatugenPreviewService.refresh();
    }
    onMatugenAvailableChanged: {
        if (pageActive)
            MatugenPreviewService.refresh();
    }
    onPendingThemeInstallChanged: {
        if (pendingThemeInstall)
            showThemeBrowser();
    }
    readonly property var log: Log.scoped("ThemeColorsTab")
    property var installedRegistryThemes: []
    readonly property var activeRegistryTheme: {
        const file = SettingsData.customThemeFile;
        if (Theme.currentThemeCategory !== "registry" || Theme.currentTheme !== Theme.custom || !file)
            return null;
        return installedRegistryThemes.find(t => file.endsWith((t.sourceDir || t.id) + "/theme.json")) ?? null;
    }

    function selectSeed(seed) {
        if (!SessionData.setMaterialWallpaperSeed(materialTarget, seed))
            return;
        SettingsData.setMatugenSeedColor("");
    }

    function pickSeed() {
        const picker = PopoutService.colorPickerModal;
        if (!picker)
            return;
        picker.selectedColor = materialEntry.seed;
        picker.pickerTitle = I18n.tr("Seed color", "color picker title, the color the dynamic palette is built from");
        picker.onColorSelectedCallback = function (color) {
            themeColorsTab.selectSeed(Theme.withAlpha(color, 1).toString());
        };
        picker.show();
    }

    function selectThemeSource(source) {
        if (source === themeSource)
            return;
        switch (source) {
        case "generic":
            Theme.switchThemeCategory("generic", "blue");
            break;
        case "dynamic":
            Theme.setAutoTheme(true);
            break;
        case "custom":
            Theme.switchThemeCategory("custom", "custom");
            break;
        case "registry":
            Theme.switchThemeCategory("registry", "");
            break;
        }
    }

    function openCustomThemeBrowser() {
        customThemeBrowserLoader.active = true;
        (customThemeBrowserLoader.item as FileBrowserModal)?.open();
    }

    function extractTheme() {
        pendingExtractJson = Theme.extractCurrentTheme();
        saveBrowserLoader.active = true;
        if (saveBrowserLoader.item)
            saveBrowserLoader.item.open();
    }

    function registryThemeDir(theme) {
        return Quickshell.env("HOME") + "/.config/dms/themes/" + (theme.sourceDir || theme.id);
    }
    Component.onCompleted: {
        if (DMSService.dmsAvailable)
            DMSService.listInstalledThemes();
    }

    Connections {
        target: DMSService
        function onInstalledThemesReceived(themes) {
            themeColorsTab.installedRegistryThemes = themes;
        }
    }

    SettingsPage {
        id: mainColumn

        SettingsDeferred {
            SettingsCard {
                tab: "theme"
                tags: ["color", "theme", "appearance", "wallpaper", "preset", "custom", "browse", "extract", "export", "json"]
                title: I18n.tr("Theme")
                settingKey: "themeColor"
                iconName: "palette"

                SettingsRow {
                    body: SettingsLabeledSegments {
                        width: parent.width
                        options: themeColorsTab.themeSources
                        currentValue: themeColorsTab.themeSource
                        onSelected: value => themeColorsTab.selectThemeSource(value)
                    }
                }

                SettingsRow {
                    readonly property string registryThemeName: themeColorsTab.activeRegistryTheme?.name ?? ""

                    title: I18n.tr("Current Theme: %1", "current theme label").arg(Theme.currentThemeCategory === "registry" && registryThemeName ? registryThemeName : Theme.currentThemeLabel)
                    subtitle: {
                        if (Theme.currentTheme === Theme.dynamic)
                            return I18n.tr("Material colors generated from wallpaper", "dynamic theme description");
                        if (Theme.currentThemeCategory === "registry")
                            return I18n.tr("Color theme from DMS registry", "registry theme description");
                        if (Theme.currentTheme === Theme.custom)
                            return I18n.tr("Custom theme loaded from JSON file", "custom theme description");
                        return I18n.tr("Material Design inspired color themes", "generic theme description");
                    }

                    DActionButton {
                        visible: themeColorsTab.dynamicTheme
                        iconName: "download"
                        iconColor: Theme.primary
                        tooltipText: I18n.tr("Extract theme to JSON", "extract theme tooltip")
                        onClicked: themeColorsTab.extractTheme()
                    }
                }

                SettingsRow {
                    id: presetRow
                    readonly property bool genericTheme: Theme.currentThemeCategory === "generic" && Theme.currentTheme !== Theme.dynamic && Theme.currentThemeName !== "custom"

                    visible: genericTheme
                    body: Item {
                        width: parent.width
                        height: presetDots.height

                        SettingsSwatchGrid {
                            id: presetDots
                            anchors.horizontalCenter: parent.horizontalCenter
                            compact: true
                            dots: true
                            dotColor: SettingsMetrics.controlColor
                            spacing: Theme.spacingS
                            availableWidth: parent.width
                            options: themeColorsTab.presetThemes.map(name => {
                                const colors = Theme.getThemeColors(name);
                                const palette = ThemePalette.pick(colors) ?? {};
                                return {
                                    "value": name,
                                    "label": colors.name,
                                    "primary": palette.primary ?? Theme.primary.toString(),
                                    "secondary": palette.secondary,
                                    "tertiary": palette.tertiary
                                };
                            })
                            currentValue: presetRow.genericTheme ? Theme.currentThemeName : ""
                            onSelected: value => Theme.switchTheme(value)
                        }
                    }
                }

                SettingsNoteRow {
                    readonly property bool failed: ToastService.wallpaperErrorStatus === "error"

                    visible: themeColorsTab.dynamicTheme && (failed || !Theme.matugenAvailable)
                    noteIconName: "error"
                    tint: Theme.error
                    tintBackground: Theme.errorHover
                    text: Theme.matugenAvailable ? I18n.tr("Wallpaper processing failed", "wallpaper processing error") : I18n.tr("Install the %1 package for dynamic theming", "matugen installation hint, %1 is the package name").arg("matugen")
                }

                SettingsRow {
                    visible: Theme.currentThemeName === "custom" && Theme.currentThemeCategory !== "registry"
                    body: Column {
                        width: parent.width
                        spacing: Theme.spacingM

                        Row {
                            width: parent.width
                            spacing: Theme.spacingM

                            DActionButton {
                                buttonSize: Theme.minimumTouchTargetSize
                                iconName: "folder_open"
                                Accessible.name: I18n.tr("Browse Files")
                                iconSize: Theme.iconSize
                                backgroundColor: Theme.primaryHover
                                iconColor: Theme.primary
                                onClicked: themeColorsTab.openCustomThemeBrowser()
                            }

                            DPaletteSwatch {
                                id: customSwatch
                                width: Theme.minimumTouchTargetSize
                                height: Theme.minimumTouchTargetSize
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !!SettingsData.customThemeFile
                                primaryColor: themeColorsTab.currentPalette.primary
                                secondaryColor: themeColorsTab.currentPalette.secondary
                                tertiaryColor: themeColorsTab.currentPalette.tertiary
                            }

                            Column {
                                width: parent.width - Theme.minimumTouchTargetSize - Theme.spacingM - (customSwatch.visible ? customSwatch.width + Theme.spacingM : 0)
                                spacing: Theme.spacingXS
                                anchors.verticalCenter: parent.verticalCenter

                                StyledText {
                                    text: SettingsData.customThemeFile ? SettingsData.customThemeFile.split('/').pop() : I18n.tr("No custom theme file", "no custom theme file status")
                                    font.pixelSize: Theme.fontSizeLarge
                                    color: Theme.surfaceText
                                    elide: Text.ElideMiddle
                                    maximumLineCount: 1
                                    width: parent.width
                                }

                                StyledText {
                                    text: SettingsData.customThemeFile || I18n.tr("Click to select a custom theme JSON file", "custom theme file hint")
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                    elide: Text.ElideMiddle
                                    maximumLineCount: 1
                                    width: parent.width
                                }
                            }
                        }
                    }
                }

                SettingsRow {
                    visible: Theme.currentThemeCategory === "registry"
                    body: Column {
                        width: parent.width
                        spacing: Theme.spacingM

                        SettingsSwatchGrid {
                            minTileWidth: SettingsMetrics.previewTileMinWidth
                            visible: themeColorsTab.installedRegistryThemes.length > 0
                            currentValue: themeColorsTab.activeRegistryTheme?.id ?? ""
                            options: themeColorsTab.installedRegistryThemes.map(theme => ({
                                        "value": theme.id,
                                        "label": theme.name,
                                        "deletable": true
                                    }))
                            resolveOption: option => {
                                const theme = themeColorsTab.installedRegistryThemes.find(t => t.id === option.value);
                                if (!theme)
                                    return {};
                                const mode = Theme.isLightMode ? "light" : "dark";
                                const variant = theme.hasVariants ? SettingsData.getRegistryThemeVariant(theme.id, theme.variants?.default || "") : "";
                                const palette = ThemePalette.pick((Theme.isLightMode ? theme.light : theme.dark) ?? theme.dark) ?? {};
                                const variantCount = theme.variants?.type === "multi" ? theme.variants?.accents?.length : theme.variants?.options?.length;
                                return {
                                    "preview": themeColorsTab.registryThemeDir(theme) + "/preview-" + (variant ? variant + "-" : "") + mode + ".svg",
                                    "primary": palette.primary ?? Theme.primary.toString(),
                                    "secondary": palette.secondary,
                                    "tertiary": palette.tertiary,
                                    "badge": theme.hasVariants && variantCount ? String(variantCount) : ""
                                };
                            }
                            onSelected: value => {
                                const theme = themeColorsTab.installedRegistryThemes.find(t => t.id === value);
                                if (!theme)
                                    return;
                                SettingsData.set("customThemeFile", themeColorsTab.registryThemeDir(theme) + "/theme.json");
                                Theme.switchTheme("custom", true, true);
                            }
                            onDeleteRequested: value => {
                                const theme = themeColorsTab.installedRegistryThemes.find(t => t.id === value);
                                if (!theme)
                                    return;
                                uninstallThemeConfirm.showWithOptions({
                                    "title": I18n.tr("Uninstall"),
                                    "message": I18n.tr("Uninstall %1?", "plugin removal confirmation").arg(theme.name),
                                    "confirmText": I18n.tr("Uninstall"),
                                    "danger": true,
                                    "onConfirm": () => themeColorsTab.uninstallRegistryTheme(theme)
                                });
                            }
                        }

                        StyledText {
                            text: I18n.tr("No themes installed. Browse themes to install from the registry.", "no registry themes installed hint")
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                            wrapMode: Text.WordWrap
                            width: parent.width
                            visible: themeColorsTab.installedRegistryThemes.length === 0
                            horizontalAlignment: Text.AlignHCenter
                        }

                        DButton {
                            text: I18n.tr("Browse Themes", "browse themes button")
                            iconName: "store"
                            anchors.horizontalCenter: parent.horizontalCenter
                            onClicked: themeColorsTab.showThemeBrowser()
                        }
                    }
                }

                SettingsRow {
                    visible: variantSelector.hasVariants
                    body: Column {
                        id: variantSelector
                        width: parent.width
                        spacing: Theme.spacingS
                        readonly property bool hasVariants: activeThemeId !== "" && activeThemeVariants !== null && (isMultiVariant || (activeThemeVariants.options && activeThemeVariants.options.length > 0))

                        property string activeThemeId: {
                            switch (Theme.currentThemeCategory) {
                            case "registry":
                                return themeColorsTab.activeRegistryTheme?.id ?? "";
                            case "custom":
                                return Theme.currentThemeId || "";
                            default:
                                return "";
                            }
                        }
                        property var activeThemeVariants: {
                            if (!activeThemeId)
                                return null;
                            switch (Theme.currentThemeCategory) {
                            case "registry":
                                return themeColorsTab.activeRegistryTheme?.hasVariants ? themeColorsTab.activeRegistryTheme.variants : null;
                            case "custom":
                                return Theme.currentThemeVariants || null;
                            default:
                                return null;
                            }
                        }
                        property bool isMultiVariant: activeThemeVariants?.type === "multi"
                        property string colorMode: Theme.isLightMode ? "light" : "dark"
                        property var multiDefaults: {
                            if (!isMultiVariant || !activeThemeVariants?.defaults)
                                return {};
                            return activeThemeVariants.defaults[colorMode] || activeThemeVariants.defaults.dark || {};
                        }
                        property var storedMulti: activeThemeId ? SettingsData.getRegistryThemeMultiVariant(activeThemeId, multiDefaults, colorMode) : multiDefaults
                        property string selectedFlavor: {
                            var sf = storedMulti.flavor || multiDefaults.flavor || "";
                            for (var i = 0; i < flavorOptions.length; i++) {
                                if (flavorOptions[i].id === sf)
                                    return sf;
                            }
                            if (flavorOptions.length > 0)
                                return flavorOptions[0].id;
                            return sf;
                        }
                        property string selectedAccent: storedMulti.accent || multiDefaults.accent || ""
                        property var flavorOptions: {
                            if (!isMultiVariant || !activeThemeVariants?.flavors)
                                return [];
                            return activeThemeVariants.flavors.filter(f => {
                                if (f.mode)
                                    return f.mode === colorMode || f.mode === "both";
                                return !!f[colorMode];
                            });
                        }
                        property var flavorNames: flavorOptions.map(f => f.name)
                        property int flavorIndex: {
                            for (var i = 0; i < flavorOptions.length; i++) {
                                if (flavorOptions[i].id === selectedFlavor)
                                    return i;
                            }
                            return 0;
                        }
                        property string selectedVariant: activeThemeId ? SettingsData.getRegistryThemeVariant(activeThemeId, activeThemeVariants?.default || "") : ""
                        property var variantNames: {
                            if (!activeThemeVariants?.options)
                                return [];
                            return activeThemeVariants.options.map(v => v.name);
                        }
                        property int selectedIndex: {
                            if (!activeThemeVariants?.options || !selectedVariant)
                                return 0;
                            for (var i = 0; i < activeThemeVariants.options.length; i++) {
                                if (activeThemeVariants.options[i].id === selectedVariant)
                                    return i;
                            }
                            return 0;
                        }

                        Item {
                            width: parent.width
                            height: flavorButtonGroup.implicitHeight + Theme.focusRingOffset * 2
                            clip: true
                            visible: variantSelector.isMultiVariant && variantSelector.flavorOptions.length > 1

                            DButtonGroup {
                                id: flavorButtonGroup
                                arrowKeysSelect: false
                                anchors.centerIn: parent
                                property int _count: variantSelector.flavorNames.length
                                property real _maxPerItem: _count > 1 ? (parent.width - (_count - 1) * spacing) / _count : parent.width
                                buttonPadding: _maxPerItem < 55 ? Theme.spacingXS : (_maxPerItem < 75 ? Theme.spacingS : Theme.spacingL)
                                minButtonWidth: Math.min(_maxPerItem < 55 ? 28 : (_maxPerItem < 75 ? 44 : 64), Math.max(28, Math.floor(_maxPerItem)))
                                textSize: _maxPerItem < 55 ? Theme.fontSizeXSmall : (_maxPerItem < 75 ? Theme.fontSizeSmall : Theme.fontSizeMedium)
                                checkEnabled: _maxPerItem >= 55
                                property int pendingIndex: -1
                                model: variantSelector.flavorNames
                                currentIndex: pendingIndex >= 0 ? pendingIndex : variantSelector.flavorIndex
                                selectionMode: "single"
                                onSelectionChanged: (index, selected) => {
                                    if (!selected)
                                        return;
                                    pendingIndex = index;
                                }
                                onAnimationCompleted: {
                                    if (pendingIndex < 0 || pendingIndex >= variantSelector.flavorOptions.length)
                                        return;
                                    const flavorId = variantSelector.flavorOptions[pendingIndex]?.id;
                                    const idx = pendingIndex;
                                    pendingIndex = -1;
                                    if (!flavorId || flavorId === variantSelector.selectedFlavor)
                                        return;
                                    Theme.screenTransition();
                                    SettingsData.setRegistryThemeMultiVariant(variantSelector.activeThemeId, flavorId, variantSelector.selectedAccent, variantSelector.colorMode);
                                }
                            }
                        }

                        Item {
                            width: parent.width
                            height: accentColorsGrid.implicitHeight
                            visible: variantSelector.isMultiVariant && variantSelector.activeThemeVariants?.accents?.length > 0

                            Grid {
                                id: accentColorsGrid
                                property int accentCount: variantSelector.activeThemeVariants?.accents?.length ?? 0
                                property int dotSize: parent.width < 300 ? Theme.buttonHeightXXS : Theme.buttonHeightXS
                                columns: accentCount > 0 ? Math.ceil(accentCount / 2) : 1
                                rowSpacing: Theme.spacingS
                                columnSpacing: Theme.spacingS
                                anchors.horizontalCenter: parent.horizontalCenter

                                Repeater {
                                    model: variantSelector.activeThemeVariants?.accents || []

                                    DColorButton {
                                        required property var modelData
                                        required property int index
                                        readonly property string accentId: modelData.id

                                        width: accentColorsGrid.dotSize
                                        height: accentColorsGrid.dotSize
                                        swatchColor: modelData.color || modelData[variantSelector.selectedFlavor]?.primary || Theme.primary
                                        selected: accentId === variantSelector.selectedAccent
                                        tooltipText: modelData.name
                                        onClicked: {
                                            if (selected)
                                                return;
                                            Theme.screenTransition();
                                            SettingsData.setRegistryThemeMultiVariant(variantSelector.activeThemeId, variantSelector.selectedFlavor, accentId, variantSelector.colorMode);
                                        }
                                    }
                                }
                            }
                        }

                        Item {
                            width: parent.width
                            height: variantButtonGroup.implicitHeight + Theme.focusRingOffset * 2
                            clip: true
                            visible: !variantSelector.isMultiVariant && variantSelector.variantNames.length > 0

                            DButtonGroup {
                                id: variantButtonGroup
                                arrowKeysSelect: false
                                anchors.centerIn: parent
                                property int _count: variantSelector.variantNames.length
                                property real _maxPerItem: _count > 1 ? (parent.width - (_count - 1) * spacing) / _count : parent.width
                                buttonPadding: _maxPerItem < 55 ? Theme.spacingXS : (_maxPerItem < 75 ? Theme.spacingS : Theme.spacingL)
                                minButtonWidth: Math.min(_maxPerItem < 55 ? 28 : (_maxPerItem < 75 ? 44 : 64), Math.max(28, Math.floor(_maxPerItem)))
                                textSize: _maxPerItem < 55 ? Theme.fontSizeXSmall : (_maxPerItem < 75 ? Theme.fontSizeSmall : Theme.fontSizeMedium)
                                checkEnabled: _maxPerItem >= 55
                                property int pendingIndex: -1
                                model: variantSelector.variantNames
                                currentIndex: pendingIndex >= 0 ? pendingIndex : variantSelector.selectedIndex
                                selectionMode: "single"
                                onSelectionChanged: (index, selected) => {
                                    if (!selected)
                                        return;
                                    pendingIndex = index;
                                }
                                onAnimationCompleted: {
                                    if (pendingIndex < 0 || !variantSelector.activeThemeVariants?.options)
                                        return;
                                    const variantId = variantSelector.activeThemeVariants.options[pendingIndex]?.id;
                                    const idx = pendingIndex;
                                    pendingIndex = -1;
                                    if (!variantId || variantId === variantSelector.selectedVariant)
                                        return;
                                    Theme.screenTransition();
                                    SettingsData.setRegistryThemeVariant(variantSelector.activeThemeId, variantId);
                                }
                            }
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            when: themeColorsTab.materialWallpaper

            SettingsCard {
                tab: "theme"
                tags: ["material", "seed", "color", "palette", "hue", "matugen", "dynamic", "theme"]
                title: I18n.tr("Theme color", "Material wallpaper seed card")
                settingKey: "materialSeed"

                SettingsNoteRow {
                    visible: !Theme.matugenAvailable && !themeColorsTab.dynamicTheme
                    text: I18n.tr("Install the %1 package for dynamic theming", "matugen installation hint, %1 is the package name").arg("matugen")
                }

                SettingsRow {
                    visible: Theme.matugenAvailable && !themeColorsTab.dynamicTheme
                    title: I18n.tr("Dynamic theme is off", "Material seed card status")
                    subtitle: I18n.tr("Shapes use the %1 theme's colors", "Material seed card status, %1 is a theme name").arg(Theme.currentThemeLabel)
                    DButton {
                        text: I18n.tr("Use Dynamic", "switch the shell theme to the dynamic palette")
                        onClicked: themeColorsTab.selectThemeSource("dynamic")
                    }
                }

                SettingsRow {
                    visible: themeColorsTab.dynamicTheme && SettingsData.matugenSeedColor !== ""
                    title: I18n.tr("A custom seed color overrides this", "Material seed card status")
                    leading: DColorSwatch {
                        width: SettingsMetrics.heroLeadingSize
                        height: width
                        swatchColor: SettingsData.matugenSeedColor
                    }
                    DButton {
                        text: I18n.tr("Remove override", "clear the custom matugen seed color")
                        onClicked: SettingsData.setMatugenSeedColor("")
                    }
                }

                SettingsRow {
                    tab: "theme"
                    tags: ["seed", "hue", "color", "material", "palette"]
                    settingKey: "materialSeedColor"
                    visible: themeColorsTab.dynamicTheme
                    enabled: Theme.matugenAvailable
                    title: I18n.tr("Seed color", "color picker title, the color the dynamic palette is built from")
                    subtitle: I18n.tr("The shell palette is built from this color. Shapes take their colors from that palette.", "Material seed picker description")
                    modified: themeColorsTab.materialEntry.seed !== Art.defaultSeed
                    onResetRequested: themeColorsTab.selectSeed(Art.defaultSeed)
                    DActionButton {
                        iconName: "colorize"
                        iconColor: Theme.primary
                        backgroundColor: SettingsMetrics.controlColor
                        enabled: Theme.matugenAvailable
                        Accessible.name: I18n.tr("Custom color")
                        tooltipText: Accessible.name
                        onClicked: themeColorsTab.pickSeed()
                    }
                    body: MaterialSeedPicker {
                        id: seedPicker
                        seed: themeColorsTab.materialEntry.seed
                        enabled: Theme.matugenAvailable
                        onSeedSelected: seed => themeColorsTab.selectSeed(seed)
                    }
                }

                SettingsSliderRow {
                    tab: "theme"
                    tags: ["hue", "seed", "color", "material", "warm", "cool"]
                    settingKey: "materialSeedHue"
                    visible: themeColorsTab.dynamicTheme
                    enabled: Theme.matugenAvailable
                    text: I18n.tr("Hue", "Hue angle in the color picker")
                    description: I18n.tr("Fine-tune the seed around the color wheel", "Material seed hue slider description")
                    minimum: 0
                    maximum: 359
                    unit: "°"
                    value: Math.round(Art.hueOf(themeColorsTab.materialEntry.seed)) % 360
                    onSliderDragFinished: finalValue => themeColorsTab.selectSeed(Art.seedForHue(finalValue, themeColorsTab.materialEntry.seed))
                    trackGradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop {
                            position: 0
                            color: Art.seedForHue(0)
                        }
                        GradientStop {
                            position: 1 / 12
                            color: Art.seedForHue(30)
                        }
                        GradientStop {
                            position: 2 / 12
                            color: Art.seedForHue(60)
                        }
                        GradientStop {
                            position: 3 / 12
                            color: Art.seedForHue(90)
                        }
                        GradientStop {
                            position: 4 / 12
                            color: Art.seedForHue(120)
                        }
                        GradientStop {
                            position: 5 / 12
                            color: Art.seedForHue(150)
                        }
                        GradientStop {
                            position: 6 / 12
                            color: Art.seedForHue(180)
                        }
                        GradientStop {
                            position: 7 / 12
                            color: Art.seedForHue(210)
                        }
                        GradientStop {
                            position: 8 / 12
                            color: Art.seedForHue(240)
                        }
                        GradientStop {
                            position: 9 / 12
                            color: Art.seedForHue(270)
                        }
                        GradientStop {
                            position: 10 / 12
                            color: Art.seedForHue(300)
                        }
                        GradientStop {
                            position: 11 / 12
                            color: Art.seedForHue(330)
                        }
                        GradientStop {
                            position: 1
                            color: Art.seedForHue(360)
                        }
                    }
                }

                SettingsRow {
                    visible: themeColorsTab.dynamicTheme && MatugenPreviewService.seedPreviewFailed
                    title: I18n.tr("Color previews unavailable", "Material seed card status")
                    subtitle: I18n.tr("Swatches show the seed color itself", "Material seed card status")
                    DButton {
                        text: I18n.tr("Retry")
                        onClicked: seedPicker.retry()
                    }
                }
            }
        }

        SettingsDeferred {
            when: themeColorsTab.dynamicTheme

            SettingsCard {
                tab: "theme"
                tags: ["matugen", "palette", "spec", "scheme", "dynamic"]
                title: I18n.tr("Palette")
                settingKey: "matugenPalette"

                SettingsRow {
                    tab: "theme"
                    tags: ["matugen", "spec", "version", "expressive", "dux", "vivid", "saturated", "bold", "dynamic"]
                    settingKey: "matugenSpec"
                    title: I18n.tr("Version")
                    enabled: Theme.matugenAvailable
                    body: SettingsLabeledSegments {
                        width: parent.width
                        options: themeColorsTab.matugenSpecs
                        currentValue: SettingsData.matugenSpec
                        onSelected: value => SettingsData.setMatugenSpec(value)
                    }
                }

                SettingsRow {
                    tab: "theme"
                    tags: ["matugen", "surface", "tint", "background", "neutral", "gray", "browser", "dynamic"]
                    settingKey: "matugenSurfaceTint"
                    title: I18n.tr("Surface tint", "theme setting, how much of the palette's hue backgrounds take")
                    subtitle: I18n.tr("How much of the wallpaper's color backgrounds take, in the shell and themed apps", "surface tint setting description")
                    visible: SettingsData.matugenSpec === "dms"
                    enabled: Theme.matugenAvailable
                    body: SettingsLabeledSegments {
                        width: parent.width
                        options: themeColorsTab.surfaceTints
                        currentValue: SettingsData.matugenSurfaceTint
                        onSelected: value => SettingsData.set("matugenSurfaceTint", value)
                    }
                }

                SettingsRow {
                    tab: "theme"
                    tags: ["matugen", "palette", "scheme", "algorithm", "dynamic"]
                    settingKey: "matugenScheme"
                    title: I18n.tr("Matugen palette")
                    subtitle: {
                        const scheme = Theme.getMatugenScheme(SettingsData.matugenScheme);
                        return scheme.description + " (" + scheme.value + ")";
                    }
                    enabled: Theme.matugenAvailable
                    body: Item {
                        width: parent.width
                        height: schemeDots.height

                        SettingsSwatchGrid {
                            id: schemeDots
                            anchors.horizontalCenter: parent.horizontalCenter
                            compact: true
                            dots: true
                            dotColor: SettingsMetrics.controlColor
                            spacing: Theme.spacingS
                            availableWidth: parent.width
                            options: MatugenPreviewService.schemeOptions
                            currentValue: SettingsData.matugenScheme
                            enabled: MatugenPreviewService.ready
                            opacity: MatugenPreviewService.ready ? 1 : Theme.pendingOpacity
                            onSelected: value => SettingsData.setMatugenScheme(value)

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: Theme.expressiveDurations.expressiveFastEffects
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                                }
                            }
                        }

                        DSpinner {
                            anchors.centerIn: parent
                            running: !MatugenPreviewService.ready
                            visible: running
                        }
                    }
                }

                SettingsDropdownRow {
                    tab: "theme"
                    tags: ["matugen", "seed", "source", "wallpaper", "dynamic"]
                    settingKey: "matugenSourceMode"
                    text: I18n.tr("Source color")
                    description: I18n.tr("Which wallpaper color the palette is built from", "matugen source color dropdown description")
                    options: themeColorsTab.cachedSourceModes
                    currentValue: Theme.getSourceMode(SettingsData.matugenSourceMode).label
                    visible: !SettingsData.matugenSeedColor && !!Theme.rawWallpaperPath
                    enabled: Theme.matugenAvailable
                    onValueChanged: value => {
                        for (var i = 0; i < Theme.availableSourceModes.length; i++) {
                            var option = Theme.availableSourceModes[i];
                            if (option.label === value) {
                                SettingsData.setMatugenSourceMode(option.value);
                                break;
                            }
                        }
                    }
                }

                ColorDropdownRow {
                    tab: "theme"
                    tags: ["matugen", "seed", "pick", "eyedropper", "dynamic"]
                    settingKey: "matugenSeedColor"
                    text: I18n.tr("Derived color", "matugen dropdown label, which color the palette is derived from")
                    description: I18n.tr("Custom builds the palette from a color you pick", "matugen derived color dropdown description")
                    enabled: Theme.matugenAvailable
                    options: [
                        {
                            "value": "default",
                            "previewColor": (!Theme.rawWallpaperPath ? Theme.materialWallpaperSeed : Theme.getMatugenColor("source_color", Theme.primary)),
                            "label": Theme.rawWallpaperPath ? I18n.tr("From wallpaper", "matugen seed color option") : I18n.tr("Material", "wallpaper type")
                        },
                        {
                            "value": "custom",
                            "label": I18n.tr("Custom")
                        }
                    ]
                    currentMode: SettingsData.matugenSeedColor ? "custom" : "default"
                    customColor: SettingsData.matugenSeedColor || (!Theme.rawWallpaperPath ? Theme.materialWallpaperSeed : Theme.getMatugenColor("source_color", Theme.primary))
                    pickerTitle: I18n.tr("Seed color", "color picker title, the color the dynamic palette is built from")
                    onModeSelected: mode => {
                        if (mode !== "custom") {
                            SettingsData.setMatugenSeedColor("");
                            return;
                        }
                        if (SettingsData.matugenSeedColor)
                            return;
                        SettingsData.setMatugenSeedColor((!Theme.rawWallpaperPath ? Theme.materialWallpaperSeed : Theme.getMatugenColor("source_color", Theme.primary)).toString());
                    }
                    onCustomColorSelected: selectedColor => SettingsData.setMatugenSeedColor(Theme.withAlpha(selectedColor, 1).toString())
                }

                SettingsSliderRow {
                    id: contrastRow
                    tab: "theme"
                    tags: ["matugen", "contrast", "dynamic"]
                    settingKey: "matugenContrast"
                    text: I18n.tr("Contrast", "noun, slider label for color or display contrast")
                    value: Math.round(SettingsData.matugenContrast * 100)
                    minimum: -100
                    maximum: 100
                    enabled: Theme.matugenAvailable
                    onSliderDragFinished: finalValue => {
                        const clamped = SettingsData.matugenSpec !== "2021" ? Math.max(0, finalValue) : finalValue;
                        SettingsData.setMatugenContrast(clamped / 100);
                        if (clamped !== finalValue)
                            contrastRow.resync();
                    }
                }
            }
        }

        SettingsDeferred {
            when: Theme.matugenAvailable

            SettingsCard {
                tab: "theme"
                tags: ["matugen", "startup", "theming"]
                title: I18n.tr("Startup Behavior", "theme settings card title, what happens to the dynamic theme when DMS starts")
                settingKey: "themeStartupBehavior"
                iconName: "power_settings_new"

                SettingsToggleRow {
                    tab: "theme"
                    tags: ["matugen", "startup", "generate"]
                    settingKey: "generateThemeAtStartup"
                    text: I18n.tr("Generate Theme at Startup", "theme settings toggle, rerun matugen on every shell start")
                    description: I18n.tr("Regenerate matugen colors when DMS starts, even if nothing changed.", "generate theme at startup toggle description")
                    checked: SettingsData.generateThemeAtStartup
                    onToggled: checked => SettingsData.set("generateThemeAtStartup", checked)
                }
            }
        }
    }

    LazyLoader {
        id: customThemeBrowserLoader
        active: false

        FileBrowserModal {
            browserTitle: I18n.tr("Select Custom Theme", "custom theme file browser title")
            bucket: "theme"
            filters: ["*.json"]
            showHiddenFiles: true
            onAccepted: paths => {
                SettingsData.set("customThemeFile", paths[0]);
                Theme.switchTheme("custom");
            }
            onDialogClosed: Qt.callLater(() => customThemeBrowserLoader.active = false)
        }
    }

    LazyLoader {
        id: saveBrowserLoader
        active: false

        FileBrowserSurfaceModal {
            id: saveBrowser

            browserTitle: I18n.tr("Save Extracted Theme", "extract theme save dialog title")
            bucket: "theme"
            filters: ["*.json"]
            mode: "save"
            defaultName: "dms-extracted-theme.json"
            onAccepted: paths => themeColorsTab.saveExtractedTheme(themeColorsTab.pendingExtractJson, paths[0])
            onDialogClosed: Qt.callLater(() => saveBrowserLoader.active = false)
        }
    }

    LazyLoader {
        id: themeBrowserLoader
        active: false
        onItemChanged: {
            if (!themeColorsTab._themeBrowserShowQueued || !themeBrowserLoader.item)
                return;
            themeColorsTab._themeBrowserShowQueued = false;
            themeBrowserLoader.item.show();
        }

        ThemeBrowser {
            parentModal: themeColorsTab.parentModal
            onVisibleChanged: {
                if (visible)
                    return;
                Qt.callLater(() => themeBrowserLoader.active = false);
            }
        }
    }

    property bool _themeBrowserShowQueued: false

    function showThemeBrowser() {
        themeBrowserLoader.active = true;
        if (themeBrowserLoader.item) {
            themeBrowserLoader.item.show();
            return;
        }
        // LazyLoader can't incubate on its first event-loop tick; show once item lands
        _themeBrowserShowQueued = true;
    }

    FileView {
        id: extractSaveFileView
        blockWrites: true
        preload: false
        atomicWrites: true
        printErrors: true

        onSaved: {
            ToastService.showInfo(I18n.tr("Theme extracted to: %1", "extract theme success").arg(Paths.strip(extractSaveFileView.path)));
        }

        onSaveFailed: error => {
            ToastService.showError(I18n.tr("Failed to extract theme", "extract theme error"));
            log.warn("Failed to write extracted theme to " + extractSaveFileView.path + ": " + error);
        }
    }

    function saveExtractedTheme(json, outputPath) {
        extractSaveFileView.path = outputPath;
        extractSaveFileView.setText(json);
    }

    function uninstallRegistryTheme(theme) {
        Theme.releaseRegistryTheme(theme.id);
        ToastService.showInfo(I18n.tr("Uninstalling: %1", "uninstallation progress").arg(theme.name));
        DMSService.uninstallTheme(theme.id, response => {
            if (response.error) {
                ToastService.showError(I18n.tr("Uninstall failed: %1", "uninstallation error").arg(response.error));
                return;
            }
            ToastService.showInfo(I18n.tr("Uninstalled: %1", "uninstallation success").arg(theme.name));
            DMSService.listInstalledThemes();
        });
    }

    ConfirmDialogOverlay {
        id: uninstallThemeConfirm
        parent: themeColorsTab.parentModal?.dialogHostFor(themeColorsTab) ?? themeColorsTab
    }
}
