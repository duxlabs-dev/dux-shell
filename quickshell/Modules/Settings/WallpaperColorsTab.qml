pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.Common
import qs.Modals.Common
import qs.Modals.FileBrowser
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.DCommon.Settings as DSettings
import qs.Modules.Settings.Widgets
import "../../Common/Format.js" as Format
import "../../Common/IconFolders.js" as IconFolders
import "../../Common/ThemePalette.js" as ThemePalette
import "../../DCommon/Common/MaterialWallpaper.js" as Art
import "../../Common/WallpaperFormats.js" as WallpaperFormats
import "../../Common/WallpaperPosition.js" as WallpaperPosition

Column {
    id: root

    property var parentModal: null
    readonly property bool perMonitor: SessionData.perMonitorWallpaper
    readonly property string selectedScreen: SettingsUiState.wallpaperScreenName
    readonly property string currentWallpaper: {
        SessionData.monitorWallpapers;
        return perMonitor ? SessionData.getMonitorWallpaper(selectedScreen) : SessionData.wallpaperPath;
    }
    readonly property var materialTarget: SessionData.materialWallpaperTarget(selectedScreen)
    readonly property var materialEntry: SessionData.materialWallpaperEntry(materialTarget)
    readonly property string materialPreset: Art.resolvePreset(materialEntry.preset, SessionData.materialWallpaperProfiles)
    readonly property bool materialWallpaper: currentWallpaper === ""
    readonly property string pendingWallpaperInstall: PopoutService.pendingWallpaperInstall
    readonly property bool dynamicTheme: Theme.currentTheme === Theme.dynamic && Theme.currentThemeCategory !== "registry"
    readonly property var selectedDisplay: Quickshell.screens.find(screen => screen.name === selectedScreen) ?? null
    readonly property real displayAspectRatio: selectedDisplay ? selectedDisplay.width / selectedDisplay.height : Art.designWidth / Art.designHeight
    readonly property bool wallpaperIsImage: currentWallpaper !== "" && !currentWallpaper.startsWith("#")
    readonly property bool wallpaperIsStaticImage: wallpaperIsImage && !WallpaperFormats.isVideo(currentWallpaper)
    readonly property string effectiveFillMode: SessionData.getMonitorWallpaperFillMode(selectedScreen)
    readonly property var currentPos: {
        SessionData.wallpaperPositions;
        SettingsUiState.liveWallpaperPosition;
        SessionData.perMonitorWallpaper;
        return SettingsUiState.getLiveWallpaperPosition(selectedScreen, currentWallpaper);
    }
    readonly property bool canUndoPosition: {
        SettingsUiState.wallpaperPositionUndoStack;
        SessionData.perMonitorWallpaper;
        return SettingsUiState.canUndoWallpaperPosition(selectedScreen, currentWallpaper);
    }
    readonly property bool showPositionControls: wallpaperIsStaticImage && WallpaperPosition.supportsPosition(effectiveFillMode)
    property bool _editorClaimed: false
    readonly property bool editorVisible: root.visible && (root.parentModal?.shouldBeVisible ?? true)
    readonly property var themePalette: ThemePalette.pick({
        "primary": Theme.primary,
        "secondary": Theme.secondary,
        "tertiary": Theme.tertiary,
        "primaryContainer": Theme.primaryContainer,
        "info": Theme.info,
        "error": Theme.error,
        "warning": Theme.warning
    })
    readonly property bool matugenSmartCapable: Theme.matugenAvailable && DMSService.matugenSmartSupported && Theme.currentTheme === Theme.dynamic && (Theme.wallpaperIsImage || SettingsData.matugenSmartMode)
    readonly property string colorModeStatus: {
        if (SettingsData.matugenSmartMode)
            return matugenSmartCapable ? I18n.tr("Wallpaper") : I18n.tr("Manual");
        if (!SessionData.themeModeAutoEnabled)
            return I18n.tr("Manual");
        const label = SessionData.themeModeAutoMode === "location" ? I18n.tr("Location", "noun, automatic mode based on geographic location, also weather location card") : I18n.tr("Schedule", "noun, time based light and dark theme switching mode");
        const next = Format.formatIsoTime(SessionData.themeModeNextTransition);
        if (!next)
            return label;
        return label + " · " + next;
    }

    component StyleTile: Rectangle {
        anchors.verticalCenter: parent?.verticalCenter
        width: Theme.iconButtonSize
        height: width
        radius: Theme.cornerRadiusM
        color: SettingsMetrics.controlColor
    }

    component SurfaceDot: DColorSwatch {
        width: Theme.iconSize
        height: width
    }

    width: parent?.width ?? 0
    spacing: Theme.spacingL

    function _syncEditorClaim(active) {
        if (active === _editorClaimed)
            return;
        _editorClaimed = active;
        if (active)
            SettingsUiState.acquireWallpaperEditor();
        else
            SettingsUiState.releaseWallpaperEditor();
    }

    onEditorVisibleChanged: {
        if (!editorVisible)
            SettingsUiState.clearLiveWallpaperPosition();
        _syncEditorClaim(editorVisible);
    }
    onSelectedScreenChanged: SettingsUiState.clearLiveWallpaperPosition()
    onCurrentWallpaperChanged: SettingsUiState.clearLiveWallpaperPosition()
    onPerMonitorChanged: SettingsUiState.clearLiveWallpaperPosition()
    onEffectiveFillModeChanged: SettingsUiState.clearLiveWallpaperPosition()
    Component.onDestruction: {
        SettingsUiState.clearLiveWallpaperPosition();
        _syncEditorClaim(false);
    }

    Component.onCompleted: {
        _syncEditorClaim(editorVisible);
        WallpaperCyclingService.cyclingActive;
    }

    function openBrowser() {
        wallpaperBrowserLoader.active = true;
        (wallpaperBrowserLoader.item as FileBrowserModal)?.open();
    }

    function applyWallpaper(path) {
        SessionData.applyWallpaperPick(selectedScreen, path);
    }

    function pickColor() {
        const picker = PopoutService.colorPickerModal;
        if (!picker)
            return;
        picker.selectedColor = currentWallpaper.startsWith("#") ? currentWallpaper : Theme.primary;
        picker.pickerTitle = I18n.tr("Choose Wallpaper Color", "wallpaper color picker title");
        picker.onColorSelectedCallback = function (color) {
            root.applyWallpaper(color.toString());
        };
        picker.show();
    }

    function clearWallpaper() {
        SessionData.setMaterialWallpaper(materialTarget, materialEntry);
    }

    property SettingsWallpaperHero desktopPreview: null

    // A closing file picker hands focus back as a window activation, which draws no ring.
    property StyledButton pickerOpener: null
    property bool pickerClosed: false
    readonly property bool openerRefocused: pickerClosed && (pickerOpener?.activeFocus ?? false)

    onOpenerRefocusedChanged: {
        if (!openerRefocused)
            return;
        // A click is the user's own. The hand-back's reason differs between Qt versions.
        if (pickerOpener.focusReason !== Qt.MouseFocusReason)
            pickerOpener.focusReason = Qt.TabFocusReason;
        Qt.callLater(() => root.pickerOpener = null);
    }

    function openAddBrowser(button) {
        pickerClosed = false;
        pickerOpener = button?.visualFocus ? button : null;
        addBrowserLoader.active = true;
        (addBrowserLoader.item as SettingsWallpaperAddBrowser)?.open();
    }

    function openWallpaperFolders(keyboard) {
        SettingsUiState.wallpaperFoldersRequested = true;
        root.parentModal?.navigateTo("wallpaper_folders", keyboard);
    }

    function openLockBrowser() {
        lockBrowserLoader.active = true;
        (lockBrowserLoader.item as FileBrowserModal)?.open();
    }

    function openLockBackground(keyboard) {
        SettingsSearchService.navigateToSection("lockScreenWallpaperPath");
        root.parentModal?.navigateTo("lock_screen", keyboard);
    }

    function setLightMode(light) {
        if (light === SessionData.isLightMode)
            return;
        Theme.screenTransition();
        Theme.setLightMode(light);
    }

    onPendingWallpaperInstallChanged: Qt.callLater(offerPendingInstall)

    function offerPendingInstall() {
        const payload = PopoutService.pendingWallpaperInstall;
        if (!payload)
            return;
        PopoutService.pendingWallpaperInstall = "";
        const layout = Art.parseInstallPayload(payload);
        if (!layout) {
            ToastService.showError(I18n.tr("Invalid wallpaper layout", "material wallpaper import error"));
            return;
        }
        const name = layout.name || Art.profileId("", SessionData.materialWallpaperProfiles);
        profileConfirm.showWithOptions({
            "title": I18n.tr("Install wallpaper", "material wallpaper install dialog title"),
            "message": I18n.tr("Install wallpaper '%1'?", "material wallpaper install confirmation").arg(name),
            "confirmText": I18n.tr("Install", "install action button"),
            "cancelText": I18n.tr("Cancel"),
            "onConfirm": () => root.installLayout(layout, "")
        });
    }

    function installLayout(layout, fallbackName) {
        const id = SessionData.addMaterialWallpaperProfile(layout, fallbackName);
        if (!id) {
            ToastService.showError(I18n.tr("Invalid wallpaper layout", "material wallpaper import error"));
            return;
        }
        SessionData.setMaterialWallpaperPreset(materialTarget, id);
    }

    function importLayoutFile(path) {
        layoutFile.path = "";
        layoutFile.path = path;
    }

    SettingsDeferred {
        SettingsCard {
            tab: "wallpaper"
            tags: ["background", "image", "picture", "preview", "lock", "screen", "wallpapers", "profiles", "settings"]
            settingKey: "wallpaper"

            SettingsDropdownRow {
                tab: "wallpaper"
                tags: ["monitor", "display", "screen"]
                visible: root.perMonitor && Quickshell.screens.length > 1
                text: I18n.tr("Display")
                currentValue: root.selectedScreen
                options: Quickshell.screens.map(screen => SettingsData.getScreenDisplayName(screen))
                optionValues: Quickshell.screens.map(screen => screen.name)
                onValueChanged: value => SettingsUiState.selectedWallpaperScreen = value
            }

            SettingsRow {
                paddingH: SettingsMetrics.heroPadding
                body: SettingsWallpaperHero {
                    Component.onCompleted: root.desktopPreview = this
                    width: parent.width
                    screenName: root.selectedDisplay?.name ?? ""
                    homePath: root.currentWallpaper
                    homeComposition: SessionData.getMonitorMaterialWallpaper(root.selectedScreen)
                    homeFillModeName: root.effectiveFillMode
                    homePosX: root.currentPos.x
                    homePosY: root.currentPos.y
                    homeZoomScale: root.currentPos.scale
                    homeRepositionable: root.showPositionControls
                    homeCanUndo: root.canUndoPosition && root.showPositionControls
                    aspectRatio: root.displayAspectRatio
                    active: root.parentModal?.shouldBeVisible ?? true
                    onHomePositionDragged: (x, y) => SettingsUiState.setLiveWallpaperPosition(root.selectedScreen, root.currentWallpaper, x, y, root.currentPos.scale)
                    onHomePositionCommitted: (x, y) => SettingsUiState.commitWallpaperPosition(root.selectedScreen, root.currentWallpaper, x, y, root.currentPos.scale)
                    onHomeDragCanceled: SettingsUiState.clearLiveWallpaperPosition()
                    onHomeUndoRequested: SettingsUiState.undoWallpaperPosition(root.selectedScreen, root.currentWallpaper)
                    onBrowse: root.openBrowser()
                    onPickColor: root.pickColor()
                    onClear: root.clearWallpaper()
                    onOpenWallpaperSettings: root.parentModal?.navigateTo("wallpaper_folders")
                    onLockActivated: keyboard => root.openLockBackground(keyboard)
                    onBrowseLock: root.openLockBrowser()
                    onClearLock: SettingsData.set("lockScreenWallpaperPath", "")
                }
            }

            SettingsRow {
                body: Flow {
                    readonly property real linksWidth: profilesLink.width + wallpapersLink.width + lockLink.width + spacing * 2

                    width: parent.width
                    spacing: Theme.spacingS
                    leftPadding: Math.max(0, (width - linksWidth) / 2)

                    DButton {
                        id: profilesLink
                        maximumWidth: parent.width
                        wrapText: true
                        iconName: "style"
                        backgroundColor: SettingsMetrics.controlColor
                        textColor: Theme.surfaceText
                        iconColor: Theme.primary
                        text: SettingsTabs.page("profiles")?.text ?? ""
                        onClicked: root.parentModal?.navigateTo("profiles")
                    }

                    DButton {
                        id: wallpapersLink
                        maximumWidth: parent.width
                        wrapText: true
                        iconName: "wallpaper"
                        backgroundColor: SettingsMetrics.controlColor
                        textColor: Theme.surfaceText
                        iconColor: Theme.primary
                        text: SettingsTabs.page("wallpaper_folders")?.text ?? ""
                        onClicked: root.parentModal?.navigateTo("wallpaper_folders")
                    }

                    DButton {
                        id: lockLink
                        maximumWidth: parent.width
                        wrapText: true
                        iconName: "settings"
                        backgroundColor: SettingsMetrics.controlColor
                        textColor: Theme.surfaceText
                        iconColor: Theme.primary
                        text: SettingsTabs.page("lock_screen")?.text ?? ""
                        onClicked: root.parentModal?.navigateTo("lock_screen")
                    }
                }
            }
        }
    }

    SettingsDeferred {
        when: root.materialWallpaper && SessionData.wallpaperFolders.length === 0

        SettingsCard {
            SettingsRow {
                paddingH: SettingsMetrics.heroPadding
                body: Item {
                    id: stripLine
                    readonly property real gap: Theme.spacingS
                    readonly property int cells: SettingsMetrics.wallpaperCarouselItems
                    readonly property real tileWidth: (width - gap * (cells - 1)) / cells

                    width: parent.width
                    height: carousel.height

                    SettingsActionTile {
                        id: addTile

                        anchors.left: parent.left
                        width: stripLine.tileWidth
                        height: carousel.height
                        radius: carousel.itemRadius
                        iconName: "add_photo_alternate"
                        iconColor: Theme.surfaceText
                        text: I18n.tr("Add")
                        labelSize: Theme.fontSizeMedium
                        onActivated: root.openAddBrowser(focusTarget as StyledButton)
                    }

                    MaterialWallpaperCarousel {
                        id: carousel
                        anchors.left: addTile.right
                        anchors.right: createTile.left
                        anchors.leftMargin: stripLine.gap
                        anchors.rightMargin: stripLine.gap
                        preferredItemWidth: stripLine.tileWidth
                        spacing: stripLine.gap
                        preset: root.materialWallpaper ? root.materialPreset : ""
                        seed: root.materialEntry.seed
                        aspectRatio: root.displayAspectRatio
                        onSelected: preset => SessionData.setMaterialWallpaperPreset(root.materialTarget, preset)
                        onRestoreRequested: SessionData.restoreMaterialWallpaperProfiles()
                    }

                    SettingsActionTile {
                        id: createTile
                        anchors.right: parent.right
                        width: stripLine.tileWidth
                        height: carousel.height
                        radius: carousel.itemRadius
                        iconName: "brush"
                        iconColor: Theme.surfaceText
                        text: I18n.tr("Create")
                        labelSize: Theme.fontSizeMedium
                        onActivated: Qt.openUrlExternally(Site.wallpaperCreator)
                    }
                }
            }
        }
    }

    SettingsDeferred {
        SettingsCard {
            tab: "wallpaper"
            tags: ["style", "theme", "light", "dark", "mode", "colors", "icons", "cursor", "fonts"]
            title: I18n.tr("Style")
            settingKey: "styleLinks"

            SettingsSplitRow {
                tab: "wallpaper"
                tags: ["light", "dark", "mode", "schedule", "location", "automatic", "sunset", "sunrise"]
                settingKey: "colorMode"
                title: I18n.tr("Dark mode")
                subtitle: root.colorModeStatus
                checked: !SessionData.isLightMode
                checkedIcon: "dark_mode"
                uncheckedIcon: "light_mode"
                onNavigated: keyboard => root.parentModal?.navigateTo("theme_schedule", keyboard)
                onToggled: checked => root.setLightMode(!checked)
            }

            SettingsNavRow {
                tab: "wallpaper"
                tags: ["theme", "color", "palette", "matugen", "dynamic", "custom", "registry", "auto", "seed"]
                settingKey: "themeNav"
                title: SettingsTabs.page("theme")?.text ?? ""
                hint: root.dynamicTheme ? Theme.getMatugenScheme(SettingsData.matugenScheme).label : Theme.currentThemeLabel
                showChevron: false
                onClicked: keyboard => root.parentModal?.navigateTo("theme", keyboard)

                StyleTile {
                    DPaletteSwatch {
                        anchors.centerIn: parent
                        width: Theme.iconSize
                        height: width
                        primaryColor: root.themePalette.primary
                        secondaryColor: root.themePalette.secondary
                        tertiaryColor: root.themePalette.tertiary
                    }
                }
            }

            SettingsNavRow {
                tab: "wallpaper"
                tags: ["icon", "icons", "theme", "folders", "dux"]
                settingKey: "iconThemeNav"
                title: SettingsTabs.page("theme_icons")?.text ?? ""
                hint: IconFolders.label(SettingsData.iconTheme)
                showChevron: false
                onClicked: keyboard => root.parentModal?.navigateTo("theme_icons", keyboard)

                StyleTile {
                    IconImage {
                        id: folderIcon
                        anchors.centerIn: parent
                        implicitSize: Theme.iconSize
                        source: Paths.resolveIconPath("folder")
                        backer.sourceSize: {
                            const size = DCommon.Paths.iconLoadSize(folderIcon.source, folderIcon.actualSize, Screen.devicePixelRatio);
                            return Qt.size(size, size);
                        }
                        asynchronous: true
                        visible: status === Image.Ready
                    }

                    DIcon {
                        anchors.centerIn: parent
                        visible: !folderIcon.visible
                        name: "folder"
                        filled: true
                        size: Theme.iconSize
                        color: Theme.primary
                    }
                }
            }

            SettingsNavRow {
                tab: "wallpaper"
                tags: ["cursor", "mouse", "pointer", "theme", "size"]
                settingKey: "cursorThemeNav"
                visible: CompositorService.supportsCursorConfig
                title: SettingsTabs.page("theme_cursor")?.text ?? ""
                hint: SettingsData.cursorSettings.theme
                showChevron: false
                onClicked: keyboard => root.parentModal?.navigateTo("theme_cursor", keyboard)

                StyleTile {
                    DIcon {
                        anchors.centerIn: parent
                        name: "mouse"
                        size: Theme.iconSize
                        color: Theme.surfaceVariantText
                    }
                }
            }

            SettingsNavRow {
                tab: "wallpaper"
                tags: ["font", "fonts", "typography", "text", "family", "size", "scale"]
                settingKey: "fontsNav"
                title: SettingsTabs.page("theme_fonts")?.text ?? ""
                hint: SettingsData.fontFamily || Theme.defaultFontFamily
                showChevron: false
                onClicked: keyboard => root.parentModal?.navigateTo("theme_fonts", keyboard)

                StyleTile {
                    StyledText {
                        anchors.centerIn: parent
                        text: "Aa"
                        font.family: SettingsData.fontFamily || Theme.defaultFontFamily
                        font.pixelSize: Theme.fontSizeLarge
                        color: Theme.surfaceVariantText
                    }
                }
            }
        }
    }

    SettingsDeferred {
        SettingsCard {
            tab: "wallpaper"
            tags: ["profile", "setup", "preset", "snapshot", "switch"]
            title: I18n.tr("Profiles", "settings page for saved setups of DMS settings")
            iconName: "style"
            settingKey: "configProfiles"

            // The first profile is only made on the Profiles page, so browsing here never starts the profile service.
            ProfileGrid {
                width: parent?.width ?? 0
                columns: Math.max(2, Math.floor(width / SettingsMetrics.previewTileMinWidth))
                cellSpacing: Theme.spacingS
                compact: true
                targetScreen: root.selectedDisplay
                parentModal: root.parentModal
            }
        }

        when: ConfigProfileService.profiles.length > 1
    }

    readonly property Component advancedContent: Column {
        width: parent?.width ?? 0
        spacing: SettingsMetrics.cardGap

        SettingsCard {
            tab: "wallpaper"
            tags: ["blur", "layer", "external", "disable", "swww", "hyprpaper", "swaybg"]
            title: I18n.tr("Wallpaper layer", "settings card title for how the wallpaper surface is drawn")
            settingKey: "wallpaperAdvanced"

            SettingsToggleRow {
                tab: "wallpaper"
                tags: ["disable", "external", "management", "swww", "hyprpaper", "swaybg"]
                settingKey: "disableWallpapers"
                text: I18n.tr("Use external manager")
                description: I18n.tr("DMS stops drawing wallpapers on every display", "use external wallpaper manager toggle description")
                checked: {
                    const prefs = SettingsData.screenPreferences?.wallpaper;
                    return Array.isArray(prefs) && prefs.length === 0;
                }
                onToggled: checked => {
                    const prefs = Object.assign({}, SettingsData.screenPreferences || {});
                    prefs.wallpaper = checked ? [] : ["all"];
                    SettingsData.set("screenPreferences", prefs);
                }
            }

            SettingsToggleRow {
                tab: "wallpaper"
                tags: ["blur", "duplicate", "layer", "compositor", "niri", "blurwallpaper"]
                settingKey: "blurredWallpaperLayer"
                visible: CompositorService.isNiri
                text: I18n.tr("Blur layer")
                description: I18n.tr("Layer namespace %1, needs a niri blur rule", "blur layer toggle description, %1 is the layer namespace").arg("dms:blurwallpaper")
                disabledReason: SettingsReason.externalWallpaper
                checked: SettingsData.blurredWallpaperLayer
                onToggled: checked => SettingsData.set("blurredWallpaperLayer", checked)
            }
        }

        SettingsCard {
            id: surfacesCard
            tab: "wallpaper"
            tags: ["surface", "color", "bar", "popout", "modal", "card", "chip", "tooltip", "background", "elevation"]
            title: I18n.tr("Surfaces")
            settingKey: "surfaceRoles"

            readonly property var tierRows: [hostSurfaceRow, cardSurfaceRow, chipSurfaceRow, nestedSurfaceRow, tooltipSurfaceRow]
            readonly property string engagedTier: tierRows.find(row => row.engaged)?.tier ?? ""

            SettingsRow {
                settingKey: "surfaceRolesPreview"
                body: DSettings.SettingsSurfacePreview {
                    id: surfacePreview
                    width: parent.width
                    interactive: true
                    highlightedTier: surfacesCard.engagedTier
                    onTierClicked: tier => surfacesCard.tierRows.find(row => row.tier === tier)?.openDropdownMenu()
                }
            }

            SurfaceColorRow {
                id: hostSurfaceRow

                readonly property string tier: "host"
                readonly property bool engaged: hostSurfaceHover.hovered || focusWithin

                tab: "wallpaper"
                tags: ["surface", "color", "host", "bar", "popout", "modal", "window"]
                settingKey: "hostSurfaceColor"
                resetKeys: ["hostSurfaceColor", "hostSurfaceCustomColor"]
                text: I18n.tr("Host")
                defaultColor: Theme.surfaceLadder.host
                currentMode: SettingsData.hostSurfaceColor
                customColor: SettingsData.hostSurfaceCustomColor
                linked: surfacePreview.hoveredTier === tier
                onModeSelected: mode => SettingsData.set("hostSurfaceColor", mode)
                onCustomColorSelected: selectedColor => SettingsData.set("hostSurfaceCustomColor", selectedColor.toString())

                leading: SurfaceDot {
                    swatchColor: Theme.hostSurface
                }

                HoverHandler {
                    id: hostSurfaceHover
                }
            }

            SurfaceColorRow {
                id: cardSurfaceRow

                readonly property string tier: "card"
                readonly property bool engaged: cardSurfaceHover.hovered || focusWithin

                tab: "wallpaper"
                tags: ["surface", "color", "card", "row", "section"]
                settingKey: "cardSurfaceColor"
                resetKeys: ["cardSurfaceColor", "cardSurfaceCustomColor"]
                text: I18n.tr("Cards")
                defaultColor: Theme.surfaceLadder.card
                currentMode: SettingsData.cardSurfaceColor
                customColor: SettingsData.cardSurfaceCustomColor
                linked: surfacePreview.hoveredTier === tier
                onModeSelected: mode => SettingsData.set("cardSurfaceColor", mode)
                onCustomColorSelected: selectedColor => SettingsData.set("cardSurfaceCustomColor", selectedColor.toString())

                leading: SurfaceDot {
                    swatchColor: Theme.cardSurface
                }

                HoverHandler {
                    id: cardSurfaceHover
                }
            }

            SurfaceColorRow {
                id: chipSurfaceRow

                readonly property string tier: "chip"
                readonly property bool engaged: chipSurfaceHover.hovered || focusWithin

                tab: "wallpaper"
                tags: ["surface", "color", "chip", "field", "dropdown", "input"]
                settingKey: "chipSurfaceColor"
                resetKeys: ["chipSurfaceColor", "chipSurfaceCustomColor"]
                text: I18n.tr("Chip", "surface role")
                defaultColor: Theme.surfaceLadder.chip
                currentMode: SettingsData.chipSurfaceColor
                customColor: SettingsData.chipSurfaceCustomColor
                linked: surfacePreview.hoveredTier === tier
                onModeSelected: mode => SettingsData.set("chipSurfaceColor", mode)
                onCustomColorSelected: selectedColor => SettingsData.set("chipSurfaceCustomColor", selectedColor.toString())

                leading: SurfaceDot {
                    swatchColor: Theme.chipSurface
                }

                HoverHandler {
                    id: chipSurfaceHover
                }
            }

            SurfaceColorRow {
                id: nestedSurfaceRow

                readonly property string tier: "nested"
                readonly property bool engaged: nestedSurfaceHover.hovered || focusWithin

                tab: "wallpaper"
                tags: ["surface", "color", "nested", "chip", "control"]
                settingKey: "chipSurfaceNestedColor"
                resetKeys: ["chipSurfaceNestedColor", "chipSurfaceNestedCustomColor"]
                text: I18n.tr("Nested chip", "surface role")
                defaultColor: Theme.surfaceLadder.nested
                currentMode: SettingsData.chipSurfaceNestedColor
                customColor: SettingsData.chipSurfaceNestedCustomColor
                linked: surfacePreview.hoveredTier === tier
                onModeSelected: mode => SettingsData.set("chipSurfaceNestedColor", mode)
                onCustomColorSelected: selectedColor => SettingsData.set("chipSurfaceNestedCustomColor", selectedColor.toString())

                leading: SurfaceDot {
                    swatchColor: Theme.chipSurfaceNested
                }

                HoverHandler {
                    id: nestedSurfaceHover
                }
            }

            SurfaceColorRow {
                id: tooltipSurfaceRow

                readonly property string tier: "tooltip"
                readonly property bool engaged: tooltipSurfaceHover.hovered || focusWithin

                tab: "wallpaper"
                tags: ["surface", "color", "tooltip", "hint", "hover", "toast"]
                settingKey: "tooltipSurfaceColor"
                resetKeys: ["tooltipSurfaceColor", "tooltipSurfaceCustomColor"]
                text: I18n.tr("Tooltip", "surface role")
                defaultColor: Theme.roleColor("inverseSurface")
                currentMode: SettingsData.tooltipSurfaceColor
                customColor: SettingsData.tooltipSurfaceCustomColor
                linked: surfacePreview.hoveredTier === tier
                onModeSelected: mode => SettingsData.set("tooltipSurfaceColor", mode)
                onCustomColorSelected: selectedColor => SettingsData.set("tooltipSurfaceCustomColor", selectedColor.toString())

                leading: SurfaceDot {
                    swatchColor: Theme.tooltipSurface
                }

                HoverHandler {
                    id: tooltipSurfaceHover
                }
            }

            SettingsButtonGroupRow {
                tab: "wallpaper"
                tags: ["settings", "window", "sidebar", "background", "tone", "surface", "pane", "color"]
                settingKey: "settingsWindowSidebarTone"
                text: I18n.tr("Sidebar background", "settings window option: whether the sidebar has its own surface")
                model: [I18n.tr("One tone", "settings window sidebar background option"), I18n.tr("Two tone", "settings window sidebar background option")]
                values: ["one", "two"]
                value: SettingsData.settingsWindowSidebarTone
                fallbackValue: "one"
                disabledReason: Theme.pureBlackSurfaces && Theme.layerOutlineWidth === 0 ? SettingsReason.disabledBy(SettingsReason.path(I18n.tr("Dark mode"), I18n.tr("Black", "dark theme style option"))) : ""
                onValueSelected: value => SettingsData.set("settingsWindowSidebarTone", value)
            }
        }

        SettingsCard {
            tab: "theme"
            tags: ["text", "render", "rendering", "quality"]
            title: I18n.tr("Text rendering", "settings card title for the text renderer options")
            settingKey: "textRendering"

            SettingsButtonGroupRow {
                tab: "theme"
                tags: ["text", "render", "rendering", "type", "native", "qt", "curve", "freetype", "distance-field", "rasterizer"]
                settingKey: "textRenderType"
                text: I18n.tr("Renderer", "text rendering engine setting label")
                model: [I18n.tr("Native", "adjective, text renderer option, native platform rendering"), "Qt", I18n.tr("Curve", "noun, text renderer option, qt curve rendering")]
                currentIndex: {
                    switch (SettingsData.textRenderType) {
                    case SettingsData.TextRenderType.Qt:
                        return 1;
                    case SettingsData.TextRenderType.Curve:
                        return 2;
                    default:
                        return 0;
                    }
                }
                onSelectionChanged: (index, selected) => {
                    if (!selected)
                        return;
                    switch (index) {
                    case 1:
                        SettingsData.set("textRenderType", SettingsData.TextRenderType.Qt);
                        break;
                    case 2:
                        SettingsData.set("textRenderType", SettingsData.TextRenderType.Curve);
                        break;
                    default:
                        SettingsData.set("textRenderType", SettingsData.TextRenderType.Native);
                        break;
                    }
                }
            }

            SettingsDropdownRow {
                id: renderQualityRow
                tab: "theme"
                tags: ["text", "render", "quality", "level"]
                settingKey: "textRenderQuality"
                text: I18n.tr("Quality", "text render quality dropdown label")
                options: [I18n.tr("Default"), I18n.tr("Low", "quality level option"), I18n.tr("Normal", "quality level option"), I18n.tr("High", "quality level option"), I18n.tr("Very High", "quality level option")]
                currentValue: options[SettingsData.textRenderQuality] ?? options[0]
                onValueChanged: value => {
                    const index = renderQualityRow.options.indexOf(value);
                    if (index < 0)
                        return;
                    SettingsData.set("textRenderQuality", index);
                }
            }
        }

        SettingsCard {
            tab: "theme"
            tags: ["render", "control", "cache", "startup", "performance"]
            title: I18n.tr("Performance")
            settingKey: "shellPerformance"

            SettingsToggleRow {
                // dms turns this off for the runtime at launch
                readonly property bool launchedEnabled: Quickshell.env("QS_DISABLE_RENDER_CONTROL") === null

                tab: "theme"
                tags: ["render", "control", "damage", "gpu", "vram", "memory", "performance"]
                settingKey: "renderControlEnabled"
                text: I18n.tr("Render control", "toggle for the shell's own render loop")
                description: checked !== launchedEnabled ? I18n.tr("Requires restart") : I18n.tr("Redraws only what changed on screen", "render control toggle description")
                checked: SettingsData.renderControlEnabled
                onToggled: checked => SettingsData.set("renderControlEnabled", checked)
            }

            SettingsToggleRow {
                // dms turns this off for the runtime at launch
                readonly property bool launchedEnabled: Quickshell.env("QS_DISABLE_DISK_CACHE") === null

                tab: "theme"
                tags: ["cache", "qml", "startup", "start", "disk", "performance"]
                settingKey: "qmlCacheEnabled"
                text: I18n.tr("Startup cache", "toggle for the compiled interface cache")
                description: checked !== launchedEnabled ? I18n.tr("Requires restart") : I18n.tr("Reuses the compiled interface from the last start", "startup cache toggle description")
                checked: SettingsData.qmlCacheEnabled
                onToggled: checked => SettingsData.set("qmlCacheEnabled", checked)
            }
        }
    }

    ConfirmModal {
        id: profileConfirm
    }

    FileView {
        id: layoutFile
        blockLoading: false
        onLoaded: {
            try {
                root.installLayout(JSON.parse(text()), Paths.strip(path).split("/").pop().replace(/\.json$/i, ""));
            } catch (error) {
                ToastService.showError(I18n.tr("Invalid JSON format: %1", "custom theme file error toast, %1 is the error message").arg(error.message));
            }
        }
        onLoadFailed: error => ToastService.showError(I18n.tr("Invalid wallpaper layout", "material wallpaper import error"))
    }

    LazyLoader {
        id: addBrowserLoader
        active: false

        SettingsWallpaperAddBrowser {
            parentModal: root.parentModal
            layouts: true
            onLayoutPicked: path => root.importLayoutFile(path)
            onFilePicked: path => {
                // A picture removes the strip, and the focused Add tile with it.
                if (root.pickerOpener)
                    root.desktopPreview?.focusItem(0, true);
                root.pickerOpener = null;
                root.applyWallpaper(path);
            }
            onFolderPicked: {
                const keyboard = root.pickerOpener !== null;
                root.pickerOpener = null;
                root.openWallpaperFolders(keyboard);
            }
            onDialogClosed: root.pickerClosed = true
        }
    }

    LazyLoader {
        id: wallpaperBrowserLoader
        active: false

        FileBrowserModal {
            parentModal: root.parentModal
            browserTitle: I18n.tr("Select Wallpaper", "wallpaper file browser title")
            bucket: "wallpaper"
            showHiddenFiles: true
            startPath: root.currentWallpaper
            filters: WallpaperFormats.nameFilters(true)
            onAccepted: paths => root.applyWallpaper(paths[0])
        }
    }

    LazyLoader {
        id: lockBrowserLoader
        active: false

        FileBrowserModal {
            parentModal: root.parentModal
            browserTitle: I18n.tr("Select lock screen background image")
            bucket: "wallpaper"
            showHiddenFiles: true
            startPath: SettingsData.lockScreenWallpaperPath || Theme.wallpaperPath
            filters: WallpaperFormats.nameFilters(false)
            onAccepted: paths => SettingsData.set("lockScreenWallpaperPath", paths[0])
        }
    }
}
