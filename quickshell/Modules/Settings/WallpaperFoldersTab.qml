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
import qs.Widgets
import "../../DCommon/Common/MaterialWallpaper.js" as Art
import "../../Common/WallpaperFormats.js" as WallpaperFormats
import "../../Common/WallpaperPosition.js" as WallpaperPosition

Item {
    id: root

    property var parentModal: null
    property bool pageActive: false

    property var suggestions: []
    property int suggestRequest: 0
    property string openFolder: ""
    readonly property bool connected: WallpaperLibraryService.connected
    readonly property bool outdated: DMSService.isConnected && DMSService.apiVersion > 0 && DMSService.apiVersion < WallpaperLibraryService.requiredApiVersion
    property var _frozenOrder: null
    readonly property var sortedFolders: {
        const list = WallpaperLibraryService.folders ?? [];
        if (root.openFolder !== "" && _frozenOrder) {
            const byPath = new Map(list.map(f => [f.path, f]));
            const ordered = [];
            for (const p of _frozenOrder) {
                const item = byPath.get(p);
                if (item) {
                    ordered.push(item);
                    byPath.delete(p);
                }
            }
            for (const item of byPath.values())
                ordered.push(item);
            return ordered;
        }
        const order = {
            "light": 1,
            "dark": 2
        };
        return list.slice().sort((a, b) => (order[a?.appearance] ?? 0) - (order[b?.appearance] ?? 0));
    }
    onOpenFolderChanged: _frozenOrder = openFolder !== "" ? sortedFolders.map(f => f.path) : null
    readonly property int folderCount: sortedFolders.length
    readonly property bool perMonitor: SessionData.perMonitorWallpaper
    readonly property bool perMode: SessionData.perModeWallpaper
    readonly property string selectedScreen: SettingsUiState.wallpaperScreenName
    readonly property var selectedDisplay: Quickshell.screens.find(screen => screen.name === selectedScreen) ?? null
    readonly property real displayAspectRatio: selectedDisplay ? selectedDisplay.width / selectedDisplay.height : Art.designWidth / Art.designHeight
    readonly property string currentWallpaper: SessionData.getMonitorWallpaper(selectedScreen)
    readonly property string fillModeName: SessionData.getMonitorWallpaperFillMode(selectedScreen)
    readonly property bool wallpaperIsStaticImage: wallpaperIsImage && !WallpaperFormats.isVideo(editWallpaper)
    readonly property var currentPos: {
        SessionData.wallpaperPositions;
        SettingsUiState.liveWallpaperPosition;
        SessionData.perMonitorWallpaper;
        return SettingsUiState.getLiveWallpaperPosition(selectedScreen, editWallpaper);
    }
    readonly property bool positionModified: !WallpaperPosition.isDefault(currentPos.x, currentPos.y, currentPos.scale)
    readonly property bool showPositionRow: wallpaperIsStaticImage && WallpaperPosition.supportsPosition(fillModeName)
    property bool _editorClaimed: false
    readonly property bool editorVisible: root.visible && root.pageActive && (root.parentModal?.shouldBeVisible ?? true)
    readonly property bool cyclingEnabled: perMonitor ? SessionData.getMonitorCyclingSettings(selectedScreen).enabled : SessionData.wallpaperCyclingEnabled
    readonly property bool hasProfiles: ConfigProfileService.profiles.length > 0
    readonly property string transitionReason: hasProfiles && SettingsData.configProfileSwitchTransition === "wallpaper" ? "" : SettingsReason.externalWallpaperElsewhere
    readonly property real thumbCellWidth: SettingsMetrics.contentMaxWidth / SettingsMetrics.wallpaperGridColumns

    property bool editLight: SessionData.isLightMode
    readonly property bool editingLight: perMode ? editLight : SessionData.isLightMode
    readonly property string editWallpaper: SessionData.getMonitorWallpaperForMode(selectedScreen, editingLight)
    readonly property bool wallpaperIsImage: editWallpaper !== "" && !editWallpaper.startsWith("#")
    readonly property string listedCurrent: WallpaperLibraryService.listedPath(editWallpaper)

    readonly property var editTarget: modeTarget(editingLight)
    readonly property var materialEntry: SessionData.materialWallpaperEntry(editTarget)
    readonly property string materialPreset: Art.resolvePreset(materialEntry.preset, SessionData.materialWallpaperProfiles)
    readonly property bool materialWallpaper: editWallpaper === ""

    property string pickedSource: ""
    property bool browseLight: false
    property real suggestionSeed: Math.floor(Math.random() * 4294967296)
    readonly property string source: pickedSource || (materialWallpaper ? "builtin" : "custom")
    readonly property var poolEntries: WallpaperLibraryService.itemsIn(WallpaperLibraryService.items, WallpaperLibraryService.visibleFolders.map(folder => folder.path))

    readonly property string searchTarget: SettingsSearchService.targetSection
    // A search can land on the folders, which only show under Custom.
    function showSearchTarget() {
        if (searchTarget === "wallpaperFolderList" || searchTarget === "wallpaperFolderAdd")
            pickedSource = "custom";
    }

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
    onEditWallpaperChanged: SettingsUiState.clearLiveWallpaperPosition()
    onPerMonitorChanged: SettingsUiState.clearLiveWallpaperPosition()
    onFillModeNameChanged: SettingsUiState.clearLiveWallpaperPosition()
    Component.onDestruction: {
        SettingsUiState.clearLiveWallpaperPosition();
        _syncEditorClaim(false);
    }

    onSearchTargetChanged: showSearchTarget()
    Component.onCompleted: {
        _syncEditorClaim(editorVisible);
        showSearchTarget();
    }

    function loadSuggestions() {
        if (!root.pageActive || !root.connected)
            return;
        const request = ++root.suggestRequest;
        WallpaperLibraryService.suggestFolders(paths => {
            if (request === root.suggestRequest)
                root.suggestions = paths;
        });
    }

    function browse() {
        folderBrowserLoader.active = true;
        (folderBrowserLoader.item as FileBrowserModal)?.open();
    }

    function openGrid(path, keyboard) {
        SettingsUiState.selectedWallpaperFolder = path;
        SettingsUiState.wallpaperEditLight = root.editingLight;
        root.parentModal?.navigateTo("wallpaper_folder", keyboard);
    }

    function remove(path) {
        root.openFolder = "";
        WallpaperLibraryService.removeFolder(path);
    }

    function pick(path, light = root.editingLight) {
        if (path)
            SessionData.applyWallpaperPickForMode(root.selectedScreen, path, light);
    }

    function editMode(light) {
        if (root.perMode)
            root.editLight = light;
    }

    function firstScreenName() {
        return Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "";
    }

    function screenNames() {
        return Quickshell.screens.map(screen => SettingsData.getScreenDisplayName(screen));
    }

    function screenForDisplayName(value) {
        return Quickshell.screens.find(screen => SettingsData.getScreenDisplayName(screen) === value)?.name ?? "";
    }

    function displayNameForScreen(name) {
        const screen = Quickshell.screens.find(screen => screen.name === name);
        return screen ? SettingsData.getScreenDisplayName(screen) : I18n.tr("No displays");
    }

    function modeWallpaper(light) {
        return SessionData.getMonitorWallpaperForMode(root.selectedScreen, light);
    }

    function modeTarget(light) {
        return Object.assign({}, SessionData.materialWallpaperTarget(root.selectedScreen), {
            "light": light
        });
    }

    function modeMaterial(light) {
        return Art.composition(SessionData.materialWallpaperEntry(modeTarget(light)), SessionData.materialWallpaperProfiles);
    }

    function openWallpaperBrowser(light) {
        root.editMode(light);
        root.browseLight = light;
        wallpaperBrowserLoader.active = true;
        (wallpaperBrowserLoader.item as FileBrowserModal)?.open();
    }

    function pickColor(light) {
        const picker = PopoutService.colorPickerModal;
        if (!picker)
            return;
        root.editMode(light);
        const current = root.modeWallpaper(light);
        picker.selectedColor = current.startsWith("#") ? current : Theme.primary;
        picker.pickerTitle = I18n.tr("Choose Wallpaper Color", "wallpaper color picker title");
        picker.onColorSelectedCallback = function (color) {
            root.pick(color.toString(), light);
        };
        picker.show();
    }

    function clearWallpaper(light) {
        root.editMode(light);
        const target = modeTarget(light);
        SessionData.setMaterialWallpaper(target, SessionData.materialWallpaperEntry(target));
    }

    function openLockBrowser() {
        lockBrowserLoader.active = true;
        (lockBrowserLoader.item as FileBrowserModal)?.open();
    }

    function openLockBackground(keyboard) {
        SettingsSearchService.navigateToSection("lockScreenWallpaperPath");
        root.parentModal?.navigateTo("lock_screen", keyboard);
    }

    function installLayout(layout, fallbackName) {
        const id = SessionData.addMaterialWallpaperProfile(layout, fallbackName);
        if (!id) {
            ToastService.showError(I18n.tr("Invalid wallpaper layout", "material wallpaper import error"));
            return;
        }
        SessionData.setMaterialWallpaperPreset(root.editTarget, id);
    }

    function importLayoutFile(path) {
        layoutFile.path = "";
        layoutFile.path = path;
    }

    function openLayoutBrowser() {
        layoutBrowserLoader.active = true;
        (layoutBrowserLoader.item as FileBrowserModal)?.open();
    }

    function folderIcon(folder, unavailable) {
        if (unavailable)
            return "folder_off";
        if (folder.hidden)
            return "visibility_off";
        switch (folder.appearance) {
        case "light":
            return "light_mode";
        case "dark":
            return "dark_mode";
        default:
            return "folder";
        }
    }

    function confirmRemoveProfile(id, label) {
        profileConfirm.showWithOptions({
            "title": I18n.tr("Delete"),
            "message": I18n.tr("Delete wallpaper '%1'?", "material wallpaper delete confirmation").arg(label),
            "confirmText": I18n.tr("Delete"),
            "cancelText": I18n.tr("Cancel"),
            "danger": true,
            "onConfirm": () => SessionData.removeMaterialWallpaperProfile(id)
        });
    }

    onPageActiveChanged: loadSuggestions()
    onConnectedChanged: loadSuggestions()
    onFolderCountChanged: loadSuggestions()

    Ref {
        service: WallpaperLibraryService
        active: root.parentModal?.shouldBeVisible ?? false
    }

    component PreviewCaption: StyledText {
        anchors.horizontalCenter: parent?.horizontalCenter
        width: Math.min(implicitWidth, parent?.width ?? implicitWidth)
        wrapMode: Text.Wrap
        horizontalAlignment: Text.AlignHCenter
        font.pixelSize: Theme.fontSizeSmall
        font.weight: Theme.fontWeightMedium
        color: Theme.surfaceVariantText
    }

    SettingsPage {
        SettingsCard {
            SettingsRow {
                body: Flow {
                    id: previews

                    readonly property int columns: root.perMode && width >= SettingsMetrics.previewTileMinWidth * 3 + spacing * 2 ? 3 : 2
                    readonly property real previewWidth: Math.floor((width - spacing * (columns - 1)) / columns)
                    readonly property real previewHeight: Math.round(previewWidth / root.displayAspectRatio)

                    width: parent.width
                    spacing: Theme.spacingM

                    Repeater {
                        model: root.perMode ? [true, false] : [SessionData.isLightMode]

                        Column {
                            id: modePreview

                            required property bool modelData
                            readonly property bool editing: root.perMode && root.editingLight === modelData

                            width: previews.previewWidth
                            spacing: Theme.spacingS

                            SettingsWallpaperThumb {
                                id: modeThumb

                                readonly property string modePath: root.modeWallpaper(modePreview.modelData)
                                readonly property bool modeIsStaticImage: modePath !== "" && !modePath.startsWith("#") && !WallpaperFormats.isVideo(modePath)
                                readonly property bool modeRepositionable: modeIsStaticImage && WallpaperPosition.supportsPosition(root.fillModeName)
                                readonly property var modePos: {
                                    SessionData.wallpaperPositions;
                                    SettingsUiState.liveWallpaperPosition;
                                    SessionData.perMonitorWallpaper;
                                    return SettingsUiState.getLiveWallpaperPosition(root.selectedScreen, modePath);
                                }
                                readonly property bool modeCanUndo: {
                                    SettingsUiState.wallpaperPositionUndoStack;
                                    SessionData.perMonitorWallpaper;
                                    return SettingsUiState.canUndoWallpaperPosition(root.selectedScreen, modePath);
                                }

                                width: parent.width
                                height: previews.previewHeight
                                radius: Theme.cornerRadiusL
                                showMaterial: true
                                path: modePath
                                materialComposition: root.modeMaterial(modePreview.modelData)
                                materialLight: modePreview.modelData
                                fillModeName: root.fillModeName
                                posX: modePos.x
                                posY: modePos.y
                                zoomScale: modePos.scale
                                monitorKey: root.selectedScreen
                                repositionable: modeRepositionable
                                canUndo: modeCanUndo && modeRepositionable
                                onPositionDragged: (x, y) => {
                                    root.editMode(modePreview.modelData);
                                    SettingsUiState.setLiveWallpaperPosition(root.selectedScreen, modeThumb.modePath, x, y, modeThumb.modePos.scale);
                                }
                                onPositionCommitted: (x, y) => {
                                    root.editMode(modePreview.modelData);
                                    SettingsUiState.commitWallpaperPosition(root.selectedScreen, modeThumb.modePath, x, y, modeThumb.modePos.scale);
                                }
                                onDragCanceled: SettingsUiState.clearLiveWallpaperPosition()
                                onUndoRequested: {
                                    root.editMode(modePreview.modelData);
                                    SettingsUiState.undoWallpaperPosition(root.selectedScreen, modeThumb.modePath);
                                }
                                onBrowse: root.openWallpaperBrowser(modePreview.modelData)
                                onPickColor: root.pickColor(modePreview.modelData)
                                onClear: root.clearWallpaper(modePreview.modelData)

                                StyledRect {
                                    anchors.fill: parent
                                    visible: modePreview.editing
                                    radius: Theme.cornerRadiusL
                                    border.width: Theme.outlineWidthFocused
                                    border.color: Theme.primary
                                }
                            }

                            DButton {
                                visible: root.perMode
                                anchors.horizontalCenter: parent.horizontalCenter
                                maximumWidth: parent.width
                                wrapText: true
                                variant: modePreview.editing ? "tonal" : "text"
                                iconName: modePreview.modelData ? "light_mode" : "dark_mode"
                                text: modePreview.modelData ? I18n.tr("Light", "adjective, light color mode, opposite of dark") : I18n.tr("Dark", "adjective, dark color mode, opposite of light")
                                Accessible.role: Accessible.RadioButton
                                Accessible.checked: modePreview.editing
                                onClicked: root.editMode(modePreview.modelData)
                            }

                            PreviewCaption {
                                visible: !root.perMode
                                text: I18n.tr("Desktop")
                            }
                        }
                    }

                    Column {
                        width: previews.previewWidth
                        spacing: Theme.spacingS

                        SettingsLockPreview {
                            width: parent.width
                            height: previews.previewHeight
                            radius: Theme.cornerRadiusL
                            screenName: root.selectedScreen
                            active: root.pageActive
                            interactive: true
                            onOpenSettings: root.openLockBackground(false)
                            onBrowse: root.openLockBrowser()
                        }

                        PreviewCaption {
                            text: I18n.tr("Lock screen")
                        }

                        DButton {
                            visible: SettingsData.lockScreenWallpaperPath !== ""
                            anchors.horizontalCenter: parent.horizontalCenter
                            maximumWidth: parent.width
                            wrapText: true
                            variant: "tonal"
                            iconName: "sync"
                            text: I18n.tr("Use desktop wallpaper")
                            onClicked: SettingsData.set("lockScreenWallpaperPath", "")
                        }
                    }
                }
            }
        }

        Flow {
            id: sourceTabs

            readonly property var options: [
                {
                    "value": "builtin",
                    "text": I18n.tr("Material", "wallpaper type"),
                    "icon": "interests"
                },
                {
                    "value": "custom",
                    "text": I18n.tr("Custom", "wallpaper source tab, the user's own wallpaper images and folders"),
                    "icon": "photo_library"
                }
            ]
            readonly property real inlinePickerWidth: width - sourceButtons.width - spacing
            readonly property bool pickerInline: inlinePickerWidth >= SettingsMetrics.fieldWidthL

            width: parent?.width ?? 0
            spacing: Theme.spacingS
            LayoutMirroring.enabled: I18n.isRtl
            LayoutMirroring.childrenInherit: true

            Row {
                id: sourceButtons
                height: sourceTabs.pickerInline && displayPicker.visible ? Math.max(implicitHeight, displayPicker.height) : implicitHeight
                spacing: Theme.spacingS

                Repeater {
                    id: sourceRepeater
                    model: sourceTabs.options

                    DButton {
                        required property var modelData
                        required property int index
                        readonly property bool current: root.source === modelData.value

                        anchors.verticalCenter: parent?.verticalCenter
                        variant: current ? "tonal" : "outlined"
                        buttonHeight: Theme.buttonHeightS
                        iconName: modelData.icon
                        text: modelData.text
                        focusPolicy: current || activeFocus ? Qt.StrongFocus : Qt.ClickFocus
                        Accessible.role: Accessible.PageTab
                        Accessible.checked: current
                        onClicked: root.pickedSource = modelData.value
                        Keys.onLeftPressed: sourceRepeater.itemAt(index + (I18n.isRtl ? 1 : -1))?.forceActiveFocus(Qt.TabFocusReason)
                        Keys.onRightPressed: sourceRepeater.itemAt(index + (I18n.isRtl ? -1 : 1))?.forceActiveFocus(Qt.TabFocusReason)
                    }
                }
            }

            // A titleless row rather than a bare dropdown, so settings search still indexes and highlights it.
            SettingsDropdownRow {
                id: displayPicker
                tab: "wallpaper"
                tags: ["monitor", "display", "screen"]
                settingKey: "selectedMonitor"
                visible: root.perMonitor && Quickshell.screens.length > 1
                width: sourceTabs.pickerInline ? sourceTabs.inlinePickerWidth : sourceTabs.width
                text: I18n.tr("Display")
                title: ""
                paintBackground: false
                paddingH: 0
                paddingV: 0
                minHeight: 0
                dropdownWidth: SettingsMetrics.fieldWidthM
                currentValue: root.selectedDisplay ? SettingsData.getScreenDisplayName(root.selectedDisplay) : ""
                options: root.screenNames()
                onValueChanged: value => SettingsUiState.selectedWallpaperScreen = root.screenForDisplayName(value)
            }
        }

        SettingsDeferred {
            when: root.source === "builtin"

            SettingsCard {
                SettingsRow {
                    title: I18n.tr("Style")
                    subtitle: I18n.tr("Shapes use the %1 theme's colors", "Material seed card status, %1 is a theme name").arg(Theme.currentThemeLabel)
                    modified: root.materialWallpaper && root.materialPreset !== Art.defaultPreset
                    onResetRequested: SessionData.setMaterialWallpaperPreset(root.editTarget, Art.defaultPreset)

                    DButton {
                        visible: Art.hiddenBuiltins(SessionData.materialWallpaperProfiles).length > 0
                        variant: "text"
                        text: I18n.tr("Restore")
                        iconName: "restore"
                        onClicked: SessionData.restoreMaterialWallpaperProfiles()
                    }

                    DButton {
                        variant: "tonal"
                        text: I18n.tr("Create")
                        iconName: "open_in_new"
                        tooltipText: Site.wallpaperCreator
                        onClicked: Qt.openUrlExternally(Site.wallpaperCreator)
                    }

                    DButton {
                        variant: "tonal"
                        text: I18n.tr("Import")
                        iconName: "add_photo_alternate"
                        onClicked: root.openLayoutBrowser()
                    }

                    body: MaterialWallpaperPresets {
                        preset: root.materialWallpaper ? root.materialPreset : ""
                        seed: root.materialEntry.seed
                        aspectRatio: root.displayAspectRatio
                        light: root.editingLight
                        onSelected: preset => SessionData.setMaterialWallpaperPreset(root.editTarget, preset)
                        onRemoveRequested: (preset, label) => root.confirmRemoveProfile(preset, label)
                    }
                }
            }
        }

        SettingsNoteRow {
            visible: root.source === "custom" && !root.connected
            text: root.outdated ? I18n.tr("DMS server is outdated (API v%1, expected v%2)", "error toast, %1 is current api version, %2 is required version").arg(DMSService.apiVersion).arg(WallpaperLibraryService.requiredApiVersion) : I18n.tr("%1 not available", "%1 is a folder name").arg("DMS")
        }

        SettingsDeferred {
            when: root.source === "custom" && root.connected && root.poolEntries.length > 0

            SettingsCard {
                title: I18n.tr("Recent")

                headerActions: DActionButton {
                    visible: pool.suggested > 0
                    iconName: "shuffle"
                    iconSize: Theme.iconSizeSmall
                    Accessible.name: I18n.tr("Shuffle")
                    onClicked: root.suggestionSeed = Math.floor(Math.random() * 4294967296)
                }

                SettingsRow {
                    body: Item {
                        width: parent.width
                        height: pool.height

                        DGridView {
                            id: pool

                            readonly property int columns: Math.max(1, Math.floor(width / root.thumbCellWidth))
                            readonly property var recent: {
                                const listed = new Set(root.poolEntries.map(item => item.path));
                                const picks = [root.listedCurrent].concat(SessionData.recentWallpapers.map(path => WallpaperLibraryService.listedPath(path)));
                                return picks.filter((path, index) => listed.has(path) && picks.indexOf(path) === index);
                            }
                            readonly property int suggested: paths.length - Math.min(recent.length, paths.length)
                            readonly property var paths: {
                                const limit = columns * SettingsMetrics.wallpaperPoolRows;
                                const shown = recent.slice(0, limit);
                                const all = root.poolEntries.map(item => item.path);
                                const rest = all.filter(path => !shown.includes(path));
                                if (rest.length <= limit - shown.length)
                                    return shown.concat(rest);
                                // Seeded draws over the whole pool, so picking a suggestion leaves the others in place.
                                let state = root.suggestionSeed;
                                while (shown.length < limit) {
                                    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
                                    const path = all[Math.floor(state / 4294967296 * all.length)];
                                    if (!shown.includes(path))
                                        shown.push(path);
                                }
                                return shown;
                            }

                            function focusCurrent() {
                                const index = paths.indexOf(root.listedCurrent);
                                if (index >= 0)
                                    currentIndex = index;
                            }

                            // Tiles inset their image by spacingXS; the grid bleeds by the same so images meet the row edges
                            x: -Theme.spacingXS
                            width: parent.width + Theme.spacingXS * 2
                            height: Math.ceil(count / columns) * cellHeight
                            cellWidth: Math.floor(width / columns)
                            cellHeight: Math.round(cellWidth * SettingsMetrics.wallpaperThumbRatio)
                            interactive: false
                            wheelEnabled: false
                            showScrollBar: false
                            fadeEdges: false
                            activeFocusOnTab: count > 0
                            highlight: WallpaperThumbHighlight {
                                visible: pool.activeFocus
                            }
                            model: ScriptModel {
                                values: pool.paths
                                onValuesChanged: pool.focusCurrent()
                            }

                            Keys.onSpacePressed: root.pick(paths[currentIndex])
                            Keys.onEnterPressed: root.pick(paths[currentIndex])
                            Keys.onReturnPressed: root.pick(paths[currentIndex])

                            delegate: WallpaperThumbTile {
                                required property string modelData
                                required property int index

                                readonly property var entry: root.poolEntries.find(item => item.path === modelData) ?? null
                                readonly property var sizeSource: entry && entry.variants ? entry.variants[0] : entry

                                path: modelData
                                selected: root.listedCurrent === modelData
                                mismatched: entry !== null && !WallpaperLibraryService.fits(entry, root.selectedScreen)
                                mismatchedOpacity: SettingsMetrics.disabledOpacity
                                sizeText: sizeSource?.width ? sizeSource.width + "×" + sizeSource.height : ""
                                onClicked: {
                                    pool.currentIndex = index;
                                    root.pick(modelData);
                                }
                            }
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            when: root.source === "custom" // search: true

            SettingsCard {
                tab: "wallpaper"
                tags: ["folders", "directories", "library"]
                settingKey: "wallpaperFolderList"
                title: I18n.tr("Folders", "wallpaper folders card title")

                Repeater {
                    // Count model: toggling a folder replaces the array and must not rebuild the open row
                    model: root.folderCount

                    SettingsFoldRow {
                        id: folderRow

                        required property int index
                        readonly property var folder: root.sortedFolders[index] ?? ({
                                "path": ""
                            })
                        readonly property bool unavailable: WallpaperLibraryService.missing.includes(folder.path)
                        readonly property string name: WallpaperLibraryService.folderName(folder.path)
                        readonly property var paths: open ? WallpaperLibraryService.folderItems(folder.path).map(item => item.path) : []

                        title: name
                        subtitle: unavailable ? I18n.tr("%1 not available", "%1 is a folder name").arg(name) : folder.path
                        subtitleColor: unavailable ? Theme.warning : supportingContentColor
                        iconName: root.folderIcon(folder, unavailable)
                        open: root.openFolder === folder.path
                        onToggled: root.openFolder = open ? "" : folder.path

                        body: Loader {
                            width: parent.width
                            visible: active
                            active: folderRow.open

                            sourceComponent: SettingsGroup {
                                slotColor: SettingsMetrics.controlColor

                                SettingsToggleRow {
                                    iconName: "visibility"
                                    text: I18n.tr("Show", "wallpaper folder option")
                                    checked: !(folderRow.folder.hidden ?? false)
                                    onToggled: checked => WallpaperLibraryService.setFolderHidden(folderRow.folder.path, !checked)
                                }

                                SettingsToggleRow {
                                    iconName: "folder_copy"
                                    text: I18n.tr("Include subfolders", "wallpaper folder option")
                                    checked: folderRow.folder.recursive ?? false
                                    onToggled: checked => WallpaperLibraryService.setFolderRecursive(folderRow.folder.path, checked)
                                }

                                SettingsButtonGroupRow {
                                    iconName: "contrast"
                                    text: I18n.tr("Appearance", "wallpaper folder option: which light/dark mode the folder is used in")
                                    model: [I18n.tr("All", "wallpaper folder used in both light and dark mode"), I18n.tr("Light", "wallpaper folder used in light mode"), I18n.tr("Dark", "wallpaper folder used in dark mode")]
                                    values: ["", "light", "dark"]
                                    value: WallpaperLibraryService.normalizeAppearance(folderRow.folder.appearance)
                                    fallbackValue: ""
                                    onValueSelected: selected => WallpaperLibraryService.setFolderAppearance(folderRow.folder.path, selected)
                                }

                                SettingsRow {
                                    visible: folderRow.paths.length > 0

                                    body: Item {
                                        id: preview

                                        readonly property int columns: Math.max(1, Math.floor(width / root.thumbCellWidth))
                                        readonly property real cellWidth: Math.floor((width + Theme.spacingXS * 2) / columns)

                                        width: parent.width
                                        height: Math.round(cellWidth * SettingsMetrics.wallpaperThumbRatio)
                                        opacity: folderRow.folder.hidden ? SettingsMetrics.disabledOpacity : 1

                                        // Tiles inset their image by spacingXS; the row bleeds by the same so images meet the row edges
                                        Row {
                                            anchors.left: parent.left
                                            anchors.leftMargin: -Theme.spacingXS

                                            Repeater {
                                                model: folderRow.paths.slice(0, preview.columns)

                                                WallpaperThumbTile {
                                                    required property string modelData

                                                    width: preview.cellWidth
                                                    height: preview.height
                                                    path: modelData
                                                    selected: root.listedCurrent === modelData
                                                    onClicked: root.pick(modelData)
                                                }
                                            }
                                        }
                                    }
                                }

                                SettingsRow {
                                    visible: !folderRow.unavailable && WallpaperLibraryService.loaded && folderRow.paths.length === 0
                                    title: I18n.tr("No wallpapers", "empty wallpaper folder")
                                    titleColor: Theme.surfaceVariantText
                                }

                                SettingsNavRow {
                                    visible: folderRow.paths.length > 0
                                    iconName: "grid_view"
                                    title: I18n.tr("Wallpapers", "wallpaper folders settings row")
                                    trailingBadge: String(folderRow.paths.length)
                                    onClicked: keyboard => root.openGrid(folderRow.folder.path, keyboard)
                                }

                                SettingsRow {
                                    DButton {
                                        variant: "tonal"
                                        danger: true
                                        iconName: "delete"
                                        text: I18n.tr("Remove", "remove wallpaper folder tooltip")
                                        onClicked: root.remove(folderRow.folder.path)
                                    }
                                }
                            }
                        }
                    }
                }

                SettingsRow {
                    tab: "wallpaper"
                    tags: ["folders", "directories", "library", "add", "browse"]
                    settingKey: "wallpaperFolderAdd"
                    iconName: "create_new_folder"
                    title: I18n.tr("Add folder", "wallpaper folders page, row that adds a folder to the list")

                    DSplitButton {
                        id: addButton
                        text: I18n.tr("Browse")
                        iconName: "folder_open"
                        enabled: root.connected
                        expanded: suggestMenu.menuVisible
                        onClicked: root.browse()
                        onMenuClicked: {
                            if (!root.suggestions.length)
                                return;
                            suggestMenu.currentValue = "";
                            suggestMenu.openDropdownMenu();
                        }

                        DDropdown {
                            id: suggestMenu
                            showTrigger: false
                            popupAnchorItem: addButton.trailingButton
                            focusReturnTarget: addButton.trailingButton
                            alignPopupRight: !I18n.isRtl
                            options: root.suggestions
                            onValueChanged: value => {
                                if (value)
                                    WallpaperLibraryService.addFolder(value);
                            }
                        }

                        Binding {
                            target: addButton.trailingButton
                            property: "enabled"
                            value: root.connected && root.suggestions.length > 0
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "wallpaper"
                tags: ["background", "image", "picture", "fill", "cycling", "transition", "monitor", "display"]
                title: I18n.tr("Wallpaper")
                settingKey: "wallpaperOptions"

                SettingsDropdownRow {
                    id: fillModeRow

                    readonly property var fillModes: ["Stretch", "Fit", "Fill", "Scrolling", "Tile", "TileVertically", "TileHorizontally", "Pad"]
                    readonly property var fillModeLabels: [I18n.tr("Stretch", "wallpaper fill mode"), I18n.tr("Fit", "wallpaper fill mode"), I18n.tr("Fill", "wallpaper fill mode"), I18n.tr("Scroll", "wallpaper fill mode"), I18n.tr("Tile", "wallpaper fill mode"), I18n.tr("Tile Vertically", "wallpaper fill mode"), I18n.tr("Tile Horizontally", "wallpaper fill mode"), I18n.tr("Pad", "wallpaper fill mode")]
                    // dms picks the animation driver at launch from this setting
                    readonly property bool simpleAnimationDriver: Quickshell.env("QSG_USE_SIMPLE_ANIMATION_DRIVER") === "1"
                    readonly property bool driverMismatch: (SettingsData.wallpaperFillMode === "Scrolling") !== simpleAnimationDriver

                    function offers(index) {
                        return fillModes[index] !== "Scrolling" || CompositorService.isNiri || CompositorService.isHyprland || root.fillModeName === "Scrolling";
                    }

                    tab: "wallpaper"
                    tags: ["background", "fill", "fit", "stretch", "tile", "scale"]
                    settingKey: "wallpaperFillMode"
                    resetKeys: root.perMonitor ? [] : ["wallpaperFillMode"]
                    text: I18n.tr("Fill mode")
                    description: driverMismatch ? I18n.tr("Requires restart") : ""
                    visible: root.wallpaperIsImage
                    dropdownWidth: SettingsMetrics.fieldWidthM
                    options: fillModeLabels.filter((label, index) => offers(index))
                    optionIcons: ["aspect_ratio", "fit_screen", "zoom_out_map", "swipe", "grid_view", "view_agenda", "view_column", "padding"].filter((icon, index) => offers(index))
                    currentValue: {
                        const mode = root.perMonitor ? SessionData.getMonitorWallpaperFillMode(root.selectedScreen) : SettingsData.wallpaperFillMode;
                        const idx = fillModes.indexOf(mode);
                        return idx >= 0 ? fillModeLabels[idx] : "";
                    }
                    onValueChanged: value => {
                        const idx = fillModeLabels.indexOf(value);
                        if (idx < 0)
                            return;
                        if (root.perMonitor) {
                            SessionData.setMonitorWallpaperFillMode(root.selectedScreen, fillModes[idx]);
                            return;
                        }
                        SettingsData.set("wallpaperFillMode", fillModes[idx]);
                    }
                }

                SettingsSliderRow {
                    id: scaleRow

                    tab: "wallpaper"
                    tags: ["background", "position", "scale", "zoom", "crop", "align", "center", "offset"]
                    settingKey: "wallpaperPosition"
                    visible: root.showPositionRow
                    text: I18n.tr("Scale", "wallpaper zoom scale slider")
                    minimum: 100
                    maximum: 300
                    step: 5
                    unit: "%"
                    value: Math.round(root.currentPos.scale * 100)
                    resetByKeys: false
                    modified: root.positionModified
                    onSliderValueChanged: newValue => SettingsUiState.setLiveWallpaperPosition(root.selectedScreen, root.editWallpaper, root.currentPos.x, root.currentPos.y, newValue / 100)
                    onSliderDragFinished: finalValue => SettingsUiState.commitWallpaperPosition(root.selectedScreen, root.editWallpaper, root.currentPos.x, root.currentPos.y, finalValue / 100)
                    onDraggingChanged: {
                        if (!scaleRow.dragging && SettingsUiState.isLiveWallpaperPositionFor(root.selectedScreen, root.editWallpaper))
                            SettingsUiState.commitWallpaperPosition(root.selectedScreen, root.editWallpaper, root.currentPos.x, root.currentPos.y, scaleRow.currentValue / 100);
                    }
                    onResetRequested: SettingsUiState.resetWallpaperPosition(root.selectedScreen, root.editWallpaper)
                }

                ColorDropdownRow {
                    tab: "wallpaper"
                    tags: ["background", "color", "fill", "fit", "custom"]
                    settingKey: "wallpaperBackgroundColorMode"
                    resetKeys: ["wallpaperBackgroundColorMode", "wallpaperBackgroundCustomColor"]
                    text: I18n.tr("Background color")
                    visible: root.wallpaperIsImage
                    dropdownWidth: SettingsMetrics.fieldWidthM
                    options: [
                        {
                            "value": "black",
                            "previewColor": SettingsData.wallpaperBackgroundColorFor("black"),
                            "label": I18n.tr("Black", "wallpaper background color option")
                        },
                        {
                            "value": "white",
                            "previewColor": SettingsData.wallpaperBackgroundColorFor("white"),
                            "label": I18n.tr("White", "wallpaper background color option")
                        },
                        {
                            "value": "primary",
                            "previewColor": SettingsData.wallpaperBackgroundColorFor("primary"),
                            "label": I18n.tr("Primary")
                        },
                        {
                            "value": "surface",
                            "previewColor": SettingsData.wallpaperBackgroundColorFor("surface"),
                            "label": I18n.tr("Surface Container")
                        },
                        {
                            "value": "custom",
                            "label": I18n.tr("Custom")
                        }
                    ]
                    currentMode: SettingsData.wallpaperBackgroundColorMode
                    customColor: SettingsData.wallpaperBackgroundCustomColor || "#000000"
                    pickerTitle: I18n.tr("Background color")
                    onModeSelected: mode => SettingsData.set("wallpaperBackgroundColorMode", mode)
                    onCustomColorSelected: selectedColor => SettingsData.set("wallpaperBackgroundCustomColor", selectedColor.toString())
                }

                SettingsToggleRow {
                    tab: "wallpaper"
                    tags: ["per-mode", "light", "dark", "theme"]
                    settingKey: "perModeWallpaper"
                    text: I18n.tr("Separate light and dark")
                    checked: SessionData.perModeWallpaper
                    onToggled: toggled => SessionData.setPerModeWallpaper(toggled)
                }

                SettingsToggleRow {
                    tab: "wallpaper"
                    tags: ["per-monitor", "multi-monitor", "display", "monitor"]
                    settingKey: "perMonitorWallpaper"
                    text: I18n.tr("Separate per display")
                    checked: SessionData.perMonitorWallpaper
                    onToggled: toggled => SessionData.setPerMonitorWallpaper(toggled)
                }

                SettingsRow {
                    visible: root.perMonitor
                    title: I18n.tr("Use default wallpaper", "inherit the global wallpaper on this display")
                    DButton {
                        text: I18n.tr("Reset")
                        onClicked: SessionData.setMonitorWallpaper(root.selectedScreen, "")
                    }
                }

                SettingsDropdownRow {
                    tab: "wallpaper"
                    tags: ["matugen", "target", "monitor", "theming", "dynamic", "colors"]
                    settingKey: "matugenTargetMonitor"
                    visible: root.perMonitor && Quickshell.screens.length > 1 && Theme.currentTheme === Theme.dynamic
                    disabledReason: SettingsReason.matugen
                    text: I18n.tr("Matugen source display")
                    description: I18n.tr("Theme colors come from this display's wallpaper", "matugen source display dropdown description")
                    currentValue: {
                        if (!SettingsData.matugenTargetMonitor)
                            return root.displayNameForScreen(root.firstScreenName()) + " (" + I18n.tr("Default") + ")";
                        return root.displayNameForScreen(SettingsData.matugenTargetMonitor);
                    }
                    options: root.screenNames()
                    onValueChanged: value => {
                        const screen = root.screenForDisplayName(value);
                        if (screen)
                            SettingsData.setMatugenTargetMonitor(screen);
                    }
                }

                SettingsSplitRow {
                    readonly property string blockedReason: SettingsReason.wallpaperCycling(root.selectedScreen)

                    tab: "wallpaper"
                    tags: ["cycling", "automatic", "rotate", "slideshow", "folder", "interval"]
                    settingKey: "wallpaperCyclingEnabled"
                    title: I18n.tr("Automatic cycling")
                    subtitle: blockedReason || (SettingsTabs.page("wallpaper_cycling")?.hint ?? "")
                    switchEnabled: blockedReason === ""
                    checked: root.cyclingEnabled
                    onNavigated: keyboard => root.parentModal?.navigateTo("wallpaper_cycling", keyboard)
                    onToggled: toggled => {
                        if (root.perMonitor) {
                            SessionData.setMonitorCyclingEnabled(root.selectedScreen, toggled);
                            return;
                        }
                        SessionData.setWallpaperCyclingEnabled(toggled);
                    }
                }

                SettingsDropdownRow {
                    tab: "wallpaper"
                    tags: ["transition", "effect", "animation", "change"]
                    settingKey: "wallpaperTransition"
                    resetStore: SessionData
                    resetKeys: ["wallpaperTransition"]
                    text: I18n.tr("Transition", "noun, wallpaper change animation setting label")
                    disabledReason: root.transitionReason

                    currentValue: SessionData.transitionLabel(SessionData.wallpaperTransition)
                    options: [I18n.tr("Random", "wallpaper transition option")].concat(SessionData.availableWallpaperTransitions.map(t => SessionData.transitionLabel(t)))
                    onValueChanged: value => {
                        const transitionMap = {};
                        transitionMap[I18n.tr("Random", "wallpaper transition option")] = "random";
                        SessionData.availableWallpaperTransitions.forEach(t => {
                            transitionMap[SessionData.transitionLabel(t)] = t;
                        });
                        SessionData.setWallpaperTransition(transitionMap[value] || value.toLowerCase());
                    }
                }

                SettingsSliderRow {
                    tab: "wallpaper"
                    tags: ["transition", "duration", "animation", "change", "speed"]
                    settingKey: "wallpaperTransitionDuration"
                    resetStore: SessionData
                    resetKeys: ["wallpaperTransitionDuration"]
                    visible: SessionData.wallpaperTransition !== "none"
                    text: I18n.tr("Transition duration", "wallpaper transition length setting")
                    disabledReason: root.transitionReason
                    minimum: 250
                    maximum: 3000
                    step: 50
                    unit: "ms"
                    value: SessionData.wallpaperTransitionDuration
                    onSliderDragFinished: v => SessionData.setWallpaperTransitionDuration(v)
                }

                SettingsRow {
                    // A profile switch set to Random draws from this list too
                    visible: SessionData.wallpaperTransition === "random" && (root.transitionReason === "" || (root.hasProfiles && SettingsData.configProfileSwitchTransition === "random"))
                    body: Column {
                        width: parent.width
                        spacing: Theme.spacingS

                        StyledText {
                            text: I18n.tr("Include transitions")
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: Theme.fontWeightMedium
                            color: Theme.surfaceText
                        }

                        DFilterChips {
                            width: parent.width
                            multiSelect: true
                            model: SessionData.availableWallpaperTransitions.filter(t => t !== "none").map(t => ({
                                        "value": t,
                                        "label": t.replace(/\b\w/g, c => c.toUpperCase())
                                    }))
                            selectedValues: SessionData.includedTransitions
                            onSelectionToggled: (index, selected) => {
                                const transition = model[index].value;
                                let included = SessionData.includedTransitions.slice();
                                if (selected && !included.includes(transition))
                                    included.push(transition);
                                else if (!selected)
                                    included = included.filter(t => t !== transition);
                                SessionData.set("includedTransitions", included);
                            }
                        }
                    }
                }

                SettingsToggleRow {
                    tab: "wallpaper"
                    tags: ["blur", "overview", "niri", "umbriel"]
                    settingKey: "blurWallpaperOnOverview"
                    visible: CompositorService.supportsNativeOverview
                    text: I18n.tr("Blur on overview")
                    disabledReason: SettingsReason.externalWallpaperElsewhere
                    checked: SettingsData.blurWallpaperOnOverview
                    onToggled: checked => SettingsData.set("blurWallpaperOnOverview", checked)
                }

                SettingsToggleRow {
                    tab: "wallpaper"
                    tags: ["wallpaper", "video", "animated", "battery", "power", "pause"]
                    settingKey: "pauseVideoWallpaperOnBattery"
                    visible: BatteryService.batteryAvailable
                    text: I18n.tr("Pause video wallpaper on battery", "Settings toggle: stop video wallpaper playback while running on battery power")
                    disabledReason: SettingsReason.externalWallpaperElsewhere
                    checked: SettingsData.pauseVideoWallpaperOnBattery
                    onToggled: checked => SettingsData.set("pauseVideoWallpaperOnBattery", checked)
                }

                SettingsToggleRow {
                    tab: "wallpaper"
                    tags: ["fit", "resolution", "aspect", "ratio", "mismatch"]
                    settingKey: "wallpaperHideMismatched"
                    visible: SessionData.wallpaperFolders.length > 0
                    text: I18n.tr("Hide wallpapers that don't fit the display", "wallpaper settings toggle: hide wallpapers whose shape or resolution doesn't suit the display")
                    checked: SessionData.wallpaperHideMismatched
                    onToggled: toggled => SessionData.set("wallpaperHideMismatched", toggled)
                }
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
        id: layoutBrowserLoader
        active: false

        FileBrowserModal {
            parentModal: root.parentModal
            browserTitle: I18n.tr("Import")
            bucket: "wallpaper"
            showHiddenFiles: true
            filters: ["*.json"]
            onAccepted: paths => root.importLayoutFile(paths[0])
        }
    }

    LazyLoader {
        id: folderBrowserLoader
        active: false

        FileBrowserModal {
            parentModal: root.parentModal
            browserTitle: I18n.tr("Choose wallpaper folder", "wallpaper folder file browser title")
            bucket: "wallpaper"
            mode: "openFolder"
            showHiddenFiles: true
            onAccepted: paths => WallpaperLibraryService.addFolder(paths[0])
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
            startPath: root.modeWallpaper(root.browseLight)
            filters: WallpaperFormats.nameFilters(true)
            onAccepted: paths => root.pick(paths[0], root.browseLight)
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
