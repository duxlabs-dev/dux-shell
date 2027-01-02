import Qt.labs.folderlistmodel
import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.Modals.FileBrowser
import qs.DCommon.FileBrowser as FB
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.ControlCenter.Widgets
import qs.Modules.DDash
import "../../DCommon/Common/FocusNavigation.js" as FocusNavigation
import "../../DCommon/Common/MaterialWallpaper.js" as Art
import "../../DCommon/Common/WheelInput.js" as WheelInput
import "../../DCommon/Widgets/ScrollConstants.js" as Scroll
import "../../Common/WallpaperFormats.js" as WallpaperFormats

Item {
    id: root

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    implicitWidth: DashMetrics.contentWidthFor(SettingsData.showWeekNumber, DashMetrics.panelColumnsFor(entryId))
    implicitHeight: DashMetrics.tabMinHeight

    property string wallpaperDir: ""
    readonly property string searchQuery: wallpaperSearchField.text
    property var filteredWallpaperPaths: []
    property int currentPage: 0
    property string entryId: "wallpaper"
    readonly property var options: DashRegistry.resolvedOptions(entryId)
    readonly property bool carousel: !noOwnWallpapers && options.layout === "carousel"
    readonly property bool paged: !noOwnWallpapers && options.layout === "paged"
    readonly property bool scrolling: !carousel && !paged
    readonly property int columns: Math.max(DashMetrics.wallpaperColumnsMin, Math.min(DashMetrics.wallpaperColumnsMax, Number(options.columns) || DashMetrics.wallpaperColumnsMin))
    readonly property int rows: Math.max(DashMetrics.wallpaperRowsMin, Math.min(DashMetrics.wallpaperRowsMax, Number(options.rows) || DashMetrics.wallpaperRowsMin))
    // The scrolling grid is one page of unlimited size.
    readonly property int itemsPerPage: scrolling ? 2147483647 : columns * rows
    readonly property int flatIndex: currentPage * itemsPerPage + gridIndex
    readonly property int wallpaperCount: filteredWallpaperPaths.length
    property int totalPages: Math.max(1, Math.ceil(itemCount / itemsPerPage))
    property bool active: false
    property bool searchExpanded: false
    readonly property Item focusTarget: wallpaperView
    readonly property var focusTargets: [wallpaperView, previousPageButton, pageButton, nextPageButton, sortButton, folderButton, searchExpanded ? wallpaperSearchField : searchToggleButton, collapseSearchButton]
    readonly property Item previousFocusTarget: searchExpanded ? collapseSearchButton : searchToggleButton
    readonly property bool blocksTabNavigation: sortMenu.menuVisible || folderMenu.open || pageJumpPopup.visible || !!wallpaperBrowserLoader.item?.shouldBeVisible
    property int gridIndex: 0
    property Item keyForwardTarget: null
    property var parentPopout: null
    property var transientSurfaceTracker: null
    property bool enableAnimation: false
    property string selectedFileName: ""
    property var targetScreen: null
    property string targetScreenName: targetScreen ? targetScreen.name : ""
    readonly property var wallpaperBrowserSettings: FB.FileBrowserSettings.load("wallpaper")
    readonly property string sortKey: wallpaperBrowserSettings.sortKey
    readonly property bool sortDescending: wallpaperBrowserSettings.sortDesc
    readonly property var sortKeys: ["name", "size", "mtime", "type"]
    readonly property var sortOptions: [I18n.tr("Name"), I18n.tr("Size"), I18n.tr("Modified"), I18n.tr("Type")]
    property int gridRevision: 0
    // A ScriptModel row move drags the view's currentIndex along, and this reapplies it.
    property int viewRevision: 0
    property int pagerCachePages: 1
    property bool libraryHeld: false
    readonly property bool useLibrary: WallpaperLibraryService.enabled
    readonly property int libraryRevision: WallpaperLibraryService.revision
    readonly property url folderUrl: "file://" + wallpaperDir.split('/').map(s => encodeURIComponent(s)).join('/')
    // The model lists the shell's working directory when it is created for a folder that is gone.
    readonly property FolderListModel folderModel: {
        const model = folderModelLoader.item as FolderListModel;
        return model?.folder == folderUrl ? model : null;
    }
    readonly property bool listLoading: useLibrary ? !WallpaperLibraryService.loaded : folderModel?.status === FolderListModel.Loading && folderModel.count === 0
    readonly property bool listReady: useLibrary ? WallpaperLibraryService.loaded : folderModel?.status !== FolderListModel.Loading
    property int selectedCount: 0
    readonly property bool hasWallpapers: useLibrary ? selectedCount > 0 : (folderModel?.count ?? 0) > 0
    readonly property bool noOwnWallpapers: WallpaperLibraryService.folders.length === 0 && listReady && !hasWallpapers
    readonly property bool starterShown: noOwnWallpapers && libraryHeld
    // "" is the Add tile, the rest are Material preset ids. Image entries are absolute paths.
    readonly property var starterEntries: {
        if (!starterShown)
            return [];
        const terms = searchTerms();
        const presets = Art.profiles(SessionData.materialWallpaperProfiles).filter(profile => matchesTerms(terms, MaterialWallpaperOptions.profileLabel(profile), ""));
        return (terms.length === 0 ? [""] : []).concat(presets.map(profile => profile.id));
    }
    readonly property var entries: noOwnWallpapers ? starterEntries : filteredWallpaperPaths
    readonly property int itemCount: entries.length
    readonly property string starterSeed: SessionData.materialWallpaperEntry(SessionData.materialWallpaperTarget(targetScreenName)).seed
    property bool addingWallpaper: false

    function cycleFocus(backwards) {
        return FocusNavigation.moveFocus(focusTargets, backwards);
    }

    function refreshAfterSort() {
        // Defer until FolderListModel finishes reordering.
        Qt.callLater(() => {
            rebuildWallpaperList(true);
        });
    }

    function cleanFilePath(path) {
        return path ? path.toString().replace(/^file:\/\//, '') : "";
    }

    function presetProfile(id) {
        return Art.profiles(SessionData.materialWallpaperProfiles).find(profile => profile.id === id);
    }

    // The entry in use, or null: "" is taken by the Add tile.
    function currentEntry() {
        if (!noOwnWallpapers)
            return listedCurrentWallpaper() || null;
        if (getCurrentWallpaper() !== "")
            return null;
        const entry = SessionData.materialWallpaperEntry(SessionData.materialWallpaperTarget(targetScreenName));
        return Art.resolvePreset(entry.preset, SessionData.materialWallpaperProfiles);
    }

    function applyEntry(entry) {
        if (entry === "")
            openFolderBrowser(true);
        else if (entry.startsWith("/"))
            setCurrentWallpaper(entry);
        else
            SessionData.setMaterialWallpaperPreset(SessionData.materialWallpaperTarget(targetScreenName), entry);
    }

    function pageItemCount(page) {
        return Math.max(0, Math.min(itemsPerPage, itemCount - page * itemsPerPage));
    }

    function searchTerms() {
        const query = searchQuery.trim().toLowerCase();
        return query ? query.split(/\s+/).filter(t => t.length > 0) : [];
    }

    function matchesTerms(terms, fileName, filePath) {
        if (terms.length === 0)
            return true;

        const haystack = (fileName + " " + filePath).toLowerCase();
        for (let i = 0; i < terms.length; i++) {
            if (haystack.indexOf(terms[i]) === -1)
                return false;
        }
        return true;
    }

    function compareText(a, b) {
        return a < b ? -1 : a > b ? 1 : 0;
    }

    // Matches FolderListModel: case-sensitive, ascending Size is largest first, ascending Modified is newest first.
    function libraryPaths(selected) {
        const terms = searchTerms();
        const rows = [];
        for (const item of selected) {
            const name = item.path.substring(item.path.lastIndexOf('/') + 1);
            if (!matchesTerms(terms, name, item.path))
                continue;
            const dot = name.lastIndexOf('.');
            rows.push({
                "path": item.path,
                "name": name,
                "suffix": dot < 0 ? "" : name.substring(dot + 1),
                "size": item.size,
                "mtime": item.mtime
            });
        }

        const primary = {
            "size": (a, b) => b.size - a.size,
            "mtime": (a, b) => b.mtime - a.mtime,
            "type": (a, b) => compareText(a.suffix, b.suffix)
        }[sortKey];
        const direction = sortDescending ? -1 : 1;
        rows.sort((a, b) => direction * ((primary?.(a, b) ?? 0) || compareText(a.name, b.name) || compareText(a.path, b.path)));
        return rows.map(row => row.path);
    }

    function rebuildWallpaperList(preferCurrentWallpaper) {
        const selected = useLibrary ? WallpaperLibraryService.fitting(WallpaperLibraryService.selected(WallpaperLibraryService.items), targetScreenName) : [];
        if (useLibrary)
            selectedCount = selected.length;
        const paths = useLibrary ? libraryPaths(selected) : [];
        if (!useLibrary && folderModel?.status === FolderListModel.Ready) {
            const terms = searchTerms();
            const rowCount = folderModel.count;
            for (let i = 0; i < rowCount; i++) {
                const filePath = cleanFilePath(folderModel.get(i, "filePath"));
                if (!filePath)
                    continue;
                if (terms.length > 0) {
                    const fileName = folderModel.get(i, "fileName") || filePath.substring(filePath.lastIndexOf('/') + 1);
                    if (!matchesTerms(terms, fileName, filePath))
                        continue;
                }
                paths.push(filePath);
            }
        }

        const list = noOwnWallpapers ? starterEntries : paths;
        const selectCurrent = preferCurrentWallpaper && visible && active;
        if (selectCurrent) {
            enableAnimation = false;
            const index = Math.max(0, list.indexOf(currentEntry()));
            currentPage = Math.floor(index / itemsPerPage);
            gridIndex = index % itemsPerPage;
        } else {
            const nextTotal = Math.max(1, Math.ceil(list.length / itemsPerPage));
            if (currentPage >= nextTotal)
                currentPage = Math.max(0, nextTotal - 1);
            const visibleCount = Math.max(0, Math.min(itemsPerPage, list.length - currentPage * itemsPerPage));
            gridIndex = visibleCount > 0 ? Math.min(gridIndex, visibleCount - 1) : 0;
        }

        filteredWallpaperPaths = paths;
        gridRevision++;
        viewRevision++;
        updateSelectedFileName();
        Qt.callLater(revealSelection);
        if (selectCurrent) {
            Qt.callLater(() => {
                enableAnimation = true;
            });
        }
    }

    function openFolderBrowser(adding) {
        addingWallpaper = adding === true;
        wallpaperBrowserLoader.active = true;
        wallpaperBrowserLoader.item.open();
    }

    function openFolderSettings() {
        PopoutService.closeDankDash();
        SettingsSearchService.navigateToSection("wallpaperFolderList");
        PopoutService.openSettingsWithTab("wallpaper_folders");
    }

    function folderMenuItems() {
        const actions = [
            {
                "iconName": "image_search",
                "label": I18n.tr("Browse", "wallpaper folder menu option"),
                "action": () => root.openFolderBrowser()
            },
            {
                "iconName": "settings",
                "label": I18n.tr("Settings", "wallpaper folder menu option"),
                "action": () => root.openFolderSettings()
            }
        ];
        if (!WallpaperLibraryService.enabled)
            return actions;

        const names = WallpaperLibraryService.folders.map(folder => WallpaperLibraryService.folderName(folder.path));
        const folderRows = WallpaperLibraryService.visibleFolders.map(folder => {
            const name = WallpaperLibraryService.folderName(folder.path);
            return {
                "iconName": "folder",
                "label": names.indexOf(name) === names.lastIndexOf(name) ? name : Paths.shortenHome(folder.path),
                "trailingIcon": WallpaperLibraryService.selection.includes(folder.path) ? "check" : "",
                "keepOpen": true,
                "action": () => WallpaperLibraryService.toggleSelected(folder.path)
            };
        });
        const separator = {
            "type": "separator"
        };
        return [
            {
                "iconName": "wallpaper",
                "label": I18n.tr("All", "wallpaper folder menu option"),
                "trailingIcon": WallpaperLibraryService.filtering ? "" : "check",
                "keepOpen": true,
                "action": () => WallpaperLibraryService.clearSelection()
            },
            separator].concat(folderRows, folderRows.length > 0 ? [separator] : [], actions);
    }

    function openFolderMenu(fromKeyboard) {
        closeOverlays();
        folderMenu.openAt(folderButton, fromKeyboard);
    }

    function focusSearch() {
        searchExpanded = true;
        Qt.callLater(() => {
            wallpaperSearchField.forceActiveFocus();
            wallpaperSearchField.selectAll();
        });
    }

    function clearSearch() {
        wallpaperSearchField.clear();
    }

    function collapseSearch() {
        clearSearch();
        searchExpanded = false;
        if (keyForwardTarget)
            keyForwardTarget.forceActiveFocus();
    }

    onSortKeyChanged: refreshAfterSort()
    onSortDescendingChanged: refreshAfterSort()
    onLibraryRevisionChanged: {
        if (useLibrary && libraryHeld)
            rebuildWallpaperList(true);
    }
    onUseLibraryChanged: rebuildWallpaperList(true)
    onFolderModelChanged: Qt.callLater(rebuildWallpaperList, true)
    onStarterShownChanged: Qt.callLater(() => {
        viewRevision++;
        if (visible && active)
            setInitialSelection();
    })
    onSearchQueryChanged: {
        currentPage = 0;
        gridIndex = 0;
        searchDebounce.restart();
    }

    function setSort(key, descending) {
        FB.FileBrowserSettings.save("wallpaper", {
            "sortKey": key,
            "sortDesc": descending
        });
    }

    function getCurrentWallpaper() {
        if (SessionData.perMonitorWallpaper && targetScreenName)
            return SessionData.getMonitorWallpaper(targetScreenName);
        return SessionData.wallpaperPath;
    }

    function listedCurrentWallpaper() {
        const current = getCurrentWallpaper();
        return useLibrary ? WallpaperLibraryService.listedPath(current) : current;
    }

    function setCurrentWallpaper(path) {
        SessionData.applyWallpaperPick(targetScreenName, WallpaperLibraryService.variantPath(path, targetScreenName));
    }

    onCurrentPageChanged: updateSelectedFileName()

    onTotalPagesChanged: {
        if (currentPage >= totalPages)
            currentPage = Math.max(0, totalPages - 1);
    }

    onGridIndexChanged: updateSelectedFileName()

    onItemsPerPageChanged: reselectCurrent()

    function revealSelection() {
        if (scrolling && itemCount > 0)
            scrollGrid.revealIndex(gridIndex);
    }

    function selectFlat(index) {
        if (index < 0 || index >= itemCount)
            return;
        currentPage = Math.floor(index / itemsPerPage);
        gridIndex = index % itemsPerPage;
    }

    onVisibleChanged: {
        if (visible && active)
            setInitialSelection();
    }

    Component.onCompleted: {
        loadWallpaperDirectory();
        if (active)
            holdLibrary();
    }

    function holdLibrary() {
        libraryRelease.stop();
        libraryHeld = true;
        // Another holder may have loaded the list already, which fires no revision.
        if (useLibrary)
            rebuildWallpaperList(true);
    }

    onActiveChanged: {
        if (!active) {
            libraryRelease.restart();
            return;
        }
        holdLibrary();
        if (visible)
            setInitialSelection();
    }

    function goToNextCell(visibleCount) {
        if (gridIndex + 1 < visibleCount) {
            gridIndex++;
        } else if (currentPage < totalPages - 1) {
            gridIndex = 0;
            currentPage++;
        } else if (totalPages > 1) {
            gridIndex = 0;
            currentPage = 0;
        }
    }

    function goToPrevCell() {
        if (gridIndex > 0) {
            gridIndex--;
        } else if (currentPage > 0) {
            currentPage--;
            gridIndex = pageItemCount(currentPage) - 1;
        } else if (totalPages > 1) {
            currentPage = totalPages - 1;
            gridIndex = pageItemCount(currentPage) - 1;
        }
    }

    function closeOverlays() {
        if (sortMenu.menuVisible || folderMenu.open || pageJumpPopup.visible) {
            sortMenu.closeDropdownMenu();
            folderMenu.close();
            pageJumpPopup.visible = false;
            return true;
        }
        return false;
    }

    function openSortMenu() {
        const index = Math.max(0, sortKeys.indexOf(sortKey));
        sortMenu.currentValue = sortOptions[index];
        sortMenu.openDropdownMenu();
    }

    function chooseSort(value) {
        const index = sortMenu.options.indexOf(value);
        if (index < 0)
            return;
        if (index < sortKeys.length) {
            setSort(sortKeys[index], sortDescending);
            return;
        }
        setSort(sortKey, index === sortKeys.length + 1);
    }

    function handleKeyEvent(event) {
        if (event.key === Qt.Key_Escape) {
            if (closeOverlays())
                return true;
            if (searchQuery !== "") {
                clearSearch();
                return true;
            }
            if (searchExpanded) {
                collapseSearch();
                return true;
            }
            return false;
        }

        if (event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) {
            closeOverlays();
            focusSearch();
            return true;
        }

        if (folderMenu.open)
            return true;

        const currentCol = gridIndex % columns;
        const visibleCount = pageItemCount(currentPage);

        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (gridIndex >= 0 && gridIndex < visibleCount) {
                const entry = entries[flatIndex];
                if (entry !== undefined)
                    applyEntry(entry);
            }
            return true;
        }

        if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
            if (I18n.isRtl)
                goToPrevCell();
            else
                goToNextCell(visibleCount);
            return true;
        }

        if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
            if (I18n.isRtl)
                goToNextCell(visibleCount);
            else
                goToPrevCell();
            return true;
        }

        if (root.carousel && (event.key === Qt.Key_Down || event.key === Qt.Key_J || event.key === Qt.Key_PageDown)) {
            goToNextCell(visibleCount);
            return true;
        }

        if (root.carousel && (event.key === Qt.Key_Up || event.key === Qt.Key_K || event.key === Qt.Key_PageUp)) {
            goToPrevCell();
            return true;
        }

        if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
            if (gridIndex + columns < visibleCount) {
                gridIndex += columns;
            } else if (currentPage < totalPages - 1) {
                gridIndex = currentCol;
                currentPage++;
            } else if (totalPages > 1) {
                gridIndex = currentCol;
                currentPage = 0;
            }
            return true;
        }

        if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
            if (gridIndex >= columns) {
                gridIndex -= columns;
            } else if (currentPage > 0) {
                currentPage--;
                const prevPageCount = pageItemCount(currentPage);
                const prevPageRows = Math.ceil(prevPageCount / columns);
                gridIndex = Math.min((prevPageRows - 1) * columns + currentCol, prevPageCount - 1);
            } else if (totalPages > 1) {
                currentPage = totalPages - 1;
                const lastPageCount = pageItemCount(currentPage);
                const lastPageRows = Math.ceil(lastPageCount / columns);
                gridIndex = Math.min((lastPageRows - 1) * columns + currentCol, lastPageCount - 1);
            }
            return true;
        }

        if (scrolling && (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown)) {
            const step = columns * rows * (event.key === Qt.Key_PageUp ? -1 : 1);
            gridIndex = Math.max(0, Math.min(visibleCount - 1, gridIndex + step));
            return true;
        }

        if (event.key === Qt.Key_PageUp && totalPages > 1) {
            gridIndex = 0;
            currentPage = (currentPage - 1 + totalPages) % totalPages;
            return true;
        }

        if (event.key === Qt.Key_PageDown && totalPages > 1) {
            gridIndex = 0;
            currentPage = (currentPage + 1) % totalPages;
            return true;
        }

        if (event.key === Qt.Key_Home && event.modifiers & Qt.ControlModifier) {
            gridIndex = 0;
            currentPage = 0;
            return true;
        }

        if (event.key === Qt.Key_End && event.modifiers & Qt.ControlModifier) {
            currentPage = totalPages - 1;
            gridIndex = Math.max(0, pageItemCount(currentPage) - 1);
            return true;
        }

        return false;
    }

    function setInitialSelection() {
        const index = entries.indexOf(currentEntry());
        const page = index >= 0 ? Math.floor(index / itemsPerPage) : currentPage;
        const cell = index >= 0 ? index % itemsPerPage : 0;
        updateSelectedFileName();
        Qt.callLater(revealSelection);
        if (page === currentPage && cell === gridIndex) {
            enableAnimation = true;
            return;
        }
        enableAnimation = false;
        currentPage = page;
        gridIndex = cell;
        Qt.callLater(() => {
            enableAnimation = true;
        });
    }

    function loadWallpaperDirectory() {
        const currentWallpaper = getCurrentWallpaper();

        if (!currentWallpaper || currentWallpaper.startsWith("#")) {
            // The file browser also remembers folders that were only looked at.
            const recent = SessionData.recentWallpapers[0] ?? "";
            wallpaperDir = recent.substring(0, recent.lastIndexOf('/'));
            return;
        }

        wallpaperDir = currentWallpaper.substring(0, currentWallpaper.lastIndexOf('/'));
    }

    function updateSelectedFileName() {
        const entry = entries[currentPage * itemsPerPage + gridIndex] ?? "";
        if (entry.startsWith("/")) {
            selectedFileName = entry.substring(entry.lastIndexOf('/') + 1);
            return;
        }
        const profile = presetProfile(entry);
        selectedFileName = profile ? MaterialWallpaperOptions.profileLabel(profile) : "";
    }

    function reselectCurrent() {
        loadWallpaperDirectory();
        if (visible && active)
            setInitialSelection();
    }

    readonly property string sessionWallpaperPath: SessionData.wallpaperPath
    readonly property var sessionMonitorWallpapers: SessionData.monitorWallpapers
    readonly property bool sessionPerMonitorWallpaper: SessionData.perMonitorWallpaper

    onSessionWallpaperPathChanged: reselectCurrent()
    onSessionMonitorWallpapersChanged: reselectCurrent()
    onSessionPerMonitorWallpaperChanged: {
        reselectCurrent();
        refitList();
    }

    onTargetScreenNameChanged: {
        reselectCurrent();
        refitList();
    }

    function refitList() {
        if (WallpaperLibraryService.fitFilter && libraryHeld)
            rebuildWallpaperList(true);
    }

    Ref {
        service: WallpaperLibraryService
        active: root.libraryHeld && root.useLibrary
    }

    // The island drops `active` as it starts collapsing, while the grid is still on screen.
    Timer {
        id: libraryRelease

        interval: Theme.extraLongDuration
        onTriggered: {
            root.libraryHeld = false;
            if (root.useLibrary)
                root.filteredWallpaperPaths = [];
        }
    }

    Timer {
        id: searchDebounce

        interval: DashMetrics.searchDebounce
        repeat: false
        onTriggered: root.rebuildWallpaperList(false)
    }

    Loader {
        id: folderModelLoader

        active: !root.useLibrary && root.wallpaperDir !== ""
        sourceComponent: FolderListModel {
            onCountChanged: {
                if (status === FolderListModel.Ready)
                    root.rebuildWallpaperList(true);
            }
            onStatusChanged: root.rebuildWallpaperList(status === FolderListModel.Ready)

            showDirsFirst: false
            showDotAndDotDot: false
            showHidden: false
            caseSensitive: false
            nameFilters: WallpaperFormats.nameFilters(true)
            showFiles: true
            showDirs: false
            sortField: {
                switch (root.sortKey) {
                case "size":
                    return FolderListModel.Size;
                case "mtime":
                    return FolderListModel.Time;
                case "type":
                    return FolderListModel.Type;
                default:
                    return FolderListModel.Name;
                }
            }
            sortReversed: root.sortDescending
            folder: root.folderUrl
        }
    }

    Item {
        id: searchKeyHandler

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                event.accepted = false;
                if (root.keyForwardTarget)
                    root.keyForwardTarget.Keys.pressed(event);
                return;
            }

            const ctrlHomeOrEnd = (event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Home || event.key === Qt.Key_End);
            const plainLeftOrRight = root.itemCount > 0 && !(event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier)) && (event.key === Qt.Key_Left || event.key === Qt.Key_Right);
            const gridNavigationKey = plainLeftOrRight || event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown || event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Escape || ctrlHomeOrEnd;
            if (!gridNavigationKey)
                return;

            event.accepted = root.handleKeyEvent(event);
            if (!event.accepted && root.keyForwardTarget)
                root.keyForwardTarget.Keys.pressed(event);
        }
    }

    Loader {
        id: wallpaperBrowserLoader

        active: false

        sourceComponent: FileBrowserSurfaceModal {
            browserTitle: {
                if (mode === "openFileOrFolder")
                    return I18n.tr("Add image or folder", "wallpaper folders page, row that adds a picture or a folder");
                return root.addingWallpaper ? I18n.tr("Select Wallpaper", "wallpaper file browser title") : I18n.tr("Select Wallpaper Directory", "wallpaper directory file browser title");
            }
            bucket: "wallpaper"
            showHiddenFiles: root.addingWallpaper
            // Folders are listed by the DMS background process.
            mode: root.addingWallpaper && WallpaperLibraryService.connected ? "openFileOrFolder" : "open"
            startPath: root.getCurrentWallpaper()
            filters: WallpaperFormats.nameFilters(true)
            parentPopout: root.parentPopout
            onAccepted: (paths, folder) => {
                if (folder) {
                    WallpaperLibraryService.addFolder(paths[0]);
                    return;
                }
                root.setCurrentWallpaper(paths[0]);
                root.wallpaperDir = paths[0].substring(0, paths[0].lastIndexOf('/'));
            }
            onDialogClosed: {
                root.keyForwardTarget?.focusInitial();
                Qt.callLater(() => wallpaperBrowserLoader.active = false);
            }
        }
    }

    CcMenu {
        id: folderMenu

        forwardKeys: true
        transientSurfaceTracker: root.transientSurfaceTracker
        items: root.folderMenuItems()
    }

    Column {
        id: contentColumn
        anchors.fill: parent
        spacing: 0

        Item {
            id: wallpaperView
            width: parent.width
            height: parent.height - DashMetrics.wallpaperFooterHeight

            Component {
                id: wallpaperHighlight

                WallpaperThumbHighlight {}
            }

            Component {
                id: wallpaperCell

                WallpaperThumbTile {
                    readonly property string entry: modelData ?? ""
                    readonly property bool image: entry.startsWith("/")
                    readonly property var profile: image ? undefined : root.presetProfile(entry)

                    path: image ? entry : ""
                    iconName: entry === "" ? "add_photo_alternate" : ""
                    label: {
                        if (entry === "")
                            return I18n.tr("Add");
                        return profile ? MaterialWallpaperOptions.profileLabel(profile) : "";
                    }
                    composition: profile ? Art.composition({
                        "preset": entry,
                        "seed": root.starterSeed
                    }, SessionData.materialWallpaperProfiles) : null
                    selected: root.currentEntry() === entry
                    onClicked: {
                        root.gridIndex = index;
                        root.applyEntry(entry);
                    }
                }
            }

            Loader {
                anchors.fill: parent
                active: root.carousel
                visible: active

                sourceComponent: WallpaperCarousel {
                    paths: root.filteredWallpaperPaths
                    currentIndex: root.flatIndex
                    currentWallpaper: root.listedCurrentWallpaper()
                    animate: root.enableAnimation
                    onIndexRequested: index => root.selectFlat(index)
                    onActivated: path => root.setCurrentWallpaper(path)
                }
            }

            // Dank* wrappers reset contentY on model change and take the wheel; the pager needs snap-one-item paging.
            ListView {
                id: pager
                anchors.centerIn: parent
                width: parent.width - Theme.spacingS
                height: parent.height - Theme.spacingS
                orientation: ListView.Vertical
                snapMode: ListView.SnapOneItem
                highlightRangeMode: ListView.StrictlyEnforceRange
                preferredHighlightBegin: 0
                preferredHighlightEnd: height
                highlightMoveDuration: root.enableAnimation && DashMetrics.animationsEnabled ? DashMetrics.transitionDuration : 0
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                enabled: root.active
                interactive: root.active
                keyNavigationEnabled: false
                activeFocusOnTab: false
                focus: false
                cacheBuffer: Math.max(0, height * root.pagerCachePages)
                reuseItems: false
                visible: root.paged
                model: root.paged && height > 1 ? root.totalPages : 0

                onCountChanged: {
                    if (count > 0 && currentIndex !== root.currentPage)
                        currentIndex = root.currentPage;
                }

                onCurrentIndexChanged: {
                    if (!moving)
                        return;
                    if (currentIndex >= 0 && currentIndex !== root.currentPage)
                        root.currentPage = currentIndex;
                }

                Component.onCompleted: currentIndex = root.currentPage

                readonly property int rootCurrentPage: root.currentPage

                onRootCurrentPageChanged: {
                    pagerSnapAnim.stop();
                    if (currentIndex !== rootCurrentPage)
                        currentIndex = rootCurrentPage;
                }

                function snapToPage(page) {
                    const target = originY + page * height;
                    pagerSnapAnim.stop();
                    if (Math.abs(target - contentY) < 0.5) {
                        contentY = target;
                        return;
                    }
                    pagerSnapAnim.from = contentY;
                    pagerSnapAnim.to = target;
                    pagerSnapAnim.restart();
                }

                NumberAnimation {
                    id: pagerSnapAnim
                    target: pager
                    property: "contentY"
                    duration: root.enableAnimation && DashMetrics.animationsEnabled ? DashMetrics.transitionDuration : 0
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                }

                // The pager springs back from a wheel notch unless it scrolled past half a page.
                WheelHandler {
                    property int wheelDistance: 0
                    property bool touchpadActive: false

                    enabled: root.active && root.paged
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: event => {
                        const minY = pager.originY;
                        if (event.phase === Qt.ScrollEnd && touchpadActive) {
                            touchpadActive = false;
                            const page = Math.max(0, Math.min(root.totalPages - 1, Math.round((pager.contentY - minY) / Math.max(1, pager.height))));
                            if (page !== root.currentPage) {
                                root.gridIndex = Math.min(root.gridIndex, root.pageItemCount(page) - 1);
                                root.currentPage = page;
                            }
                            pager.snapToPage(page);
                            return;
                        }
                        if (WheelInput.isTouchpad(event)) {
                            touchpadActive = true;
                            pagerSnapAnim.stop();
                            const maxY = Math.max(minY, pager.contentHeight - pager.height + minY);
                            if (event.pixelDelta.y !== 0)
                                pager.contentY = Math.max(minY, Math.min(maxY, pager.contentY - event.pixelDelta.y * Scroll.touchpadSpeed));
                            return;
                        }
                        if (event.angleDelta.y === 0)
                            return;
                        const res = WheelInput.accumulateSteps(wheelDistance, event.angleDelta.y, DashMetrics.wheelNotch);
                        wheelDistance = res.distance;
                        if (res.steps === 0)
                            return;
                        const next = Math.max(0, Math.min(root.totalPages - 1, root.currentPage - res.steps));
                        if (next === root.currentPage)
                            return;
                        root.gridIndex = Math.min(root.gridIndex, root.pageItemCount(next) - 1);
                        root.currentPage = next;
                        event.accepted = true;
                    }
                }

                delegate: GridView {
                    id: pageGrid

                    property int pageIndex: index

                    width: pager.width
                    height: Math.max(1, pager.height)
                    cellWidth: Math.max(1, Math.floor(width / root.columns))
                    cellHeight: Math.max(1, Math.floor(height / root.rows))
                    interactive: false
                    keyNavigationEnabled: false
                    activeFocusOnTab: false
                    focus: false
                    highlightFollowsCurrentItem: true
                    highlightMoveDuration: root.enableAnimation && DashMetrics.animationsEnabled ? DashMetrics.fadeDuration : 0
                    currentIndex: {
                        root.viewRevision; // dependency only
                        return root.currentPage === pageIndex ? root.gridIndex : -1;
                    }

                    highlight: wallpaperHighlight

                    reuseItems: true
                    model: ScriptModel {
                        values: {
                            root.gridRevision; // dependency only
                            const startIndex = pageGrid.pageIndex * root.itemsPerPage;
                            const endIndex = Math.min(startIndex + root.itemsPerPage, root.wallpaperCount);
                            return root.filteredWallpaperPaths.slice(startIndex, endIndex);
                        }
                    }

                    onCountChanged: {
                        if (root.currentPage !== pageIndex || count === 0)
                            return;
                        if (root.gridIndex >= count)
                            root.gridIndex = count - 1;
                    }

                    delegate: wallpaperCell
                }
            }

            DGridView {
                id: scrollGrid

                anchors.centerIn: parent
                width: parent.width - Theme.spacingS
                height: parent.height - Theme.spacingS
                cellWidth: Math.max(1, Math.floor(width / root.columns))
                cellHeight: Math.max(1, Math.floor(height / root.rows))
                clip: true
                enabled: root.active
                interactive: root.active
                keyNavigationEnabled: false
                activeFocusOnTab: false
                focus: false
                visible: root.scrolling
                cacheBuffer: cellHeight * 2
                currentIndex: {
                    root.viewRevision; // dependency only
                    return root.scrolling ? root.gridIndex : -1;
                }
                highlightMoveDuration: root.enableAnimation && DashMetrics.animationsEnabled ? DashMetrics.fadeDuration : 0
                highlight: wallpaperHighlight
                delegate: wallpaperCell
                model: ScriptModel {
                    values: root.scrolling ? root.entries : []
                }

                onCurrentIndexChanged: root.revealSelection()
            }

            DSpinner {
                anchors.centerIn: parent
                size: DashMetrics.spinnerSize
                visible: root.listLoading
            }

            CcEmptyState {
                anchors.centerIn: parent
                visible: root.listReady && root.itemCount === 0 && (!root.noOwnWallpapers || root.searchQuery.trim() !== "")
                iconName: root.searchQuery.trim() !== "" ? "search_off" : "wallpaper"
                title: root.searchQuery.trim() !== "" ? I18n.tr("No results found") : I18n.tr("No wallpapers")

                DButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: I18n.tr("Choose wallpaper folder")
                    visible: root.searchQuery.trim() === ""
                    onClicked: WallpaperLibraryService.connected ? root.openFolderSettings() : root.openFolderBrowser()
                }
            }
        }

        Column {
            width: parent.width
            height: DashMetrics.wallpaperFooterHeight

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                height: DashMetrics.wallpaperControlSize
                spacing: Theme.spacingS

                Row {
                    id: controlsRow
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !root.scrolling
                    spacing: Theme.spacingS

                    FooterButton {
                        id: previousPageButton
                        iconName: "skip_previous"
                        enabled: root.totalPages > 1
                        Accessible.name: I18n.tr("Previous page")
                        onClicked: root.currentPage = (root.currentPage - 1 + root.totalPages) % root.totalPages
                    }

                    DButton {
                        id: pageButton
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.wallpaperCount > 0 ? (root.wallpaperCount === 1 ? I18n.tr("%1 wallpaper  •  %2 / %3", "singular, %1 is 1, %2 current page, %3 total pages").arg(root.wallpaperCount).arg(root.currentPage + 1).arg(root.totalPages) : I18n.tr("%1 wallpapers  •  %2 / %3", "plural, %1 is a count, %2 current page, %3 total pages").arg(root.wallpaperCount).arg(root.currentPage + 1).arg(root.totalPages)) : I18n.tr("No wallpapers")
                        buttonHeight: DashMetrics.wallpaperControlSize
                        horizontalPadding: Theme.spacingS
                        backgroundColor: "transparent"
                        textColor: Theme.onSurfaceVariant
                        onClicked: {
                            if (root.totalPages <= 1)
                                return;
                            sortMenu.closeDropdownMenu();
                            pageJumpPopup.visible = !pageJumpPopup.visible;
                        }
                    }

                    FooterButton {
                        id: nextPageButton
                        iconName: "skip_next"
                        enabled: root.totalPages > 1
                        Accessible.name: I18n.tr("Next page")
                        onClicked: root.currentPage = (root.currentPage + 1) % root.totalPages
                    }
                }

                Row {
                    id: actionButtons

                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spacingS

                    FooterButton {
                        id: sortButton
                        iconName: "filter_list"
                        enabled: root.hasWallpapers
                        tooltipText: I18n.tr("Sort wallpapers")
                        Accessible.description: [root.sortOptions[Math.max(0, root.sortKeys.indexOf(root.sortKey))], root.sortDescending ? I18n.tr("Descending") : I18n.tr("Ascending")].join(" · ")
                        onClicked: {
                            pageJumpPopup.visible = false;
                            if (sortMenu.menuVisible) {
                                sortMenu.closeDropdownMenu();
                                return;
                            }
                            root.openSortMenu();
                        }
                        Keys.onDownPressed: event => {
                            root.openSortMenu();
                            event.accepted = true;
                        }

                        DDropdown {
                            id: sortMenu

                            showTrigger: false
                            popupAnchorItem: sortButton
                            focusReturnTarget: sortButton
                            transientSurfaceTracker: root.transientSurfaceTracker
                            openUpwards: true
                            alignPopupRight: !I18n.isRtl
                            popupWidth: Math.min(root.width, Theme.smallBreakpoint / 2)
                            options: root.sortOptions.concat([I18n.tr("Ascending"), I18n.tr("Descending")])
                            optionIcons: ["sort_by_alpha", "straighten", "history", "category", root.sortDescending ? "arrow_upward" : "check", root.sortDescending ? "check" : "arrow_downward"]
                            onValueChanged: value => root.chooseSort(value)
                        }
                    }

                    FooterButton {
                        id: folderButton
                        iconName: "folder_open"
                        iconColor: root.useLibrary && WallpaperLibraryService.filtering ? Theme.primary : Theme.onSurfaceVariant
                        tooltipText: I18n.tr("Choose wallpaper folder")
                        onClicked: root.openFolderMenu(folderButton.visualFocus)
                        Keys.onDownPressed: event => {
                            root.openFolderMenu(true);
                            event.accepted = true;
                        }
                    }

                    Item {
                        id: searchControl

                        anchors.verticalCenter: parent.verticalCenter
                        width: root.searchExpanded ? DashMetrics.wallpaperSearchWidth : DashMetrics.wallpaperControlSize
                        height: DashMetrics.wallpaperControlSize
                        clip: true

                        Behavior on width {
                            enabled: DashMetrics.animationsEnabled
                            NumberAnimation {
                                duration: Theme.expressiveDurations.expressiveDefaultSpatial
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
                            }
                        }

                        FooterButton {
                            id: searchToggleButton

                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: "search"
                            visible: !root.searchExpanded
                            Accessible.name: I18n.tr("Search", "search field placeholder") + "…"
                            onClicked: root.focusSearch()
                        }

                        DSearchField {
                            id: wallpaperSearchField

                            anchors.fill: parent
                            topPadding: Theme.spacingXS
                            bottomPadding: Theme.spacingXS
                            leftIconSize: Theme.iconSizeSmall
                            showClearButton: false
                            rightAccessoryWidth: (root.searchQuery !== "" ? DashMetrics.wallpaperSmallButtonSize + Theme.spacingXXS : 0) + DashMetrics.wallpaperSmallButtonSize + Theme.spacingXXS
                            placeholderText: I18n.tr("Search", "search field placeholder") + "…"
                            keyForwardTargets: [searchKeyHandler]
                            visible: root.searchExpanded
                        }

                        SearchButton {
                            anchors.right: collapseSearchButton.left
                            iconName: "backspace"
                            visible: root.searchExpanded && root.searchQuery !== ""
                            Accessible.name: I18n.tr("Clear", "verb, button clearing a search, image, job list or notification")
                            onClicked: root.clearSearch()
                        }

                        SearchButton {
                            id: collapseSearchButton

                            anchors.right: parent.right
                            anchors.rightMargin: Theme.spacingXXS
                            iconName: "close"
                            visible: root.searchExpanded
                            Accessible.name: I18n.tr("Close")
                            onClicked: root.collapseSearch()
                        }
                    }
                }
            }

            StyledText {
                width: parent.width
                height: DashMetrics.wallpaperFilenameHeight
                text: root.selectedFileName
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.onSurfaceVariant
                visible: root.selectedFileName !== "" && root.options.filename !== false
                elide: Text.ElideMiddle
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }

    function jumpToPage(value) {
        const n = parseInt(value);
        if (!isNaN(n))
            currentPage = Math.max(0, Math.min(totalPages - 1, n - 1));
        pageJumpPopup.visible = false;
    }

    MouseArea {
        anchors.fill: parent
        z: DashMetrics.overlayZ - 1
        visible: pageJumpPopup.visible
        enabled: visible
        onClicked: root.closeOverlays()
    }

    BackdropBlur {
        visible: pageJumpPopup.visible
        z: DashMetrics.overlayZ
        width: pageJumpPopup.width
        height: pageJumpPopup.height
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: DashMetrics.wallpaperOverlayBottomMargin
        radius: Theme.cornerRadiusM
        sourceItem: contentColumn
    }

    StyledRect {
        id: pageJumpPopup
        width: DashMetrics.pageJumpWidth
        height: jumpColumn.height + Theme.spacingM * 2
        color: Theme.nestedSurface
        border.width: Theme.layerOutlineWidth
        border.color: Theme.outlineMedium
        radius: Theme.cornerRadiusM
        visible: false
        z: DashMetrics.overlayZ + 1
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: DashMetrics.wallpaperOverlayBottomMargin

        onVisibleChanged: {
            if (!visible)
                return;
            pageJumpField.text = (root.currentPage + 1).toString();
            pageJumpField.forceActiveFocus();
            pageJumpField.selectAll();
        }

        Column {
            id: jumpColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.spacingM
            spacing: Theme.spacingXS

            StyledText {
                text: I18n.tr("Jump to page (1 - %1)", "wallpaper page jump prompt, %1 is the last page number").arg(root.totalPages)
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Theme.fontWeightMedium
                color: Theme.onSurfaceVariant
            }

            DTextField {
                id: pageJumpField
                width: parent.width
                placeholderText: "1 - " + root.totalPages
                maximumLength: 6
                topPadding: Theme.spacingS
                bottomPadding: Theme.spacingS
                validator: IntValidator {
                    bottom: 1
                    top: root.totalPages
                }
                onAccepted: root.jumpToPage(text)
            }
        }
    }

    component FooterButton: DActionButton {
        anchors.verticalCenter: parent.verticalCenter
        iconSize: DashMetrics.wallpaperControlIconSize
        buttonSize: DashMetrics.wallpaperControlSize
        tooltipSide: "top"
    }

    component SearchButton: DActionButton {
        focusPolicy: Qt.TabFocus
        anchors.verticalCenter: parent.verticalCenter
        z: 2
        iconSize: Theme.iconSizeSmall
        buttonSize: DashMetrics.wallpaperSmallButtonSize
        tooltipSide: "top"
    }
}
