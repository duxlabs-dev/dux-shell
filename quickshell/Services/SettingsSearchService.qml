pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Modules.DDash
import qs.DCommon.Common as DC

Singleton {
    id: root
    readonly property var log: Log.scoped("SettingsSearchService")

    property string query: ""
    property var results: []
    property string targetSection: ""
    property string highlightSection: ""
    property bool _highlightTarget: false
    property var registeredCards: ({})
    // Every item registered under a key, the newest last. Rows for different compositors share one, and only one of them shows
    property var _itemsByKey: ({})
    property var settingsIndex: []
    property bool indexLoaded: false
    property var _translatedCache: []
    property bool _reading: false
    property var _buildItems: []
    property var _buildCache: []
    property bool _rebuildQueued: false
    property bool _building: false
    property var _linesMemo: null
    property var _pageNames: ({})
    property var _knownWords: null
    readonly property url indexUrl: Qt.resolvedUrl("../translations/settings_search_index.json")
    readonly property int buildSliceMs: 2
    property int _scrollPass: 0
    property int _stablePasses: 0
    property real _appliedY: 0
    property string _lastGeometry: ""
    property bool _checksStarted: false
    readonly property int settleInterval: 250
    readonly property int stablePassesNeeded: 4
    readonly property int maxScrollPasses: 12

    Connections {
        target: I18n

        function onTranslationsChanged() {
            root._refreshTranslatedCache();
        }

        function onTranslationsLoadedChanged() {
            root._refreshTranslatedCache();
        }
    }

    Connections {
        target: PluginService

        function onPluginListUpdated() {
            root._refreshTranslatedCache();
        }
    }

    Connections {
        target: UsersService

        function onAdminGroupChanged() {
            root._refreshTranslatedCache();
        }

        function onGreeterGroupChanged() {
            root._refreshTranslatedCache();
        }
    }

    Connections {
        target: SettingsTabs

        function onPageMapChanged() {
            root._refreshTranslatedCache();
        }
    }

    Connections {
        target: PopoutService

        function onSettingsModalChanged() {
            if (PopoutService.settingsModal)
                root._prepareIndex();
        }
    }

    Connections {
        target: SettingsData

        function onSettingsSaved() {
            refreshTimer.restart();
        }

        function onFingerprintReaderMissingChanged() {
            refreshTimer.restart();
        }
    }

    Connections {
        target: SessionData

        function onSaved() {
            refreshTimer.restart();
        }
    }

    Connections {
        target: root._checksStarted ? HyprlandService : null

        function onHyprOptionsReadyChanged() {
            refreshTimer.restart();
        }
    }

    Connections {
        target: root._checksStarted ? MultimediaService : null

        function onUnavailableChanged() {
            refreshTimer.restart();
        }
    }

    Connections {
        target: root._checksStarted ? AudioService : null

        function onSoundsUnavailableChanged() {
            refreshTimer.restart();
        }

        function onMonoSettingUnavailableChanged() {
            refreshTimer.restart();
        }

        function onSoundThemeSupportedChanged() {
            refreshTimer.restart();
        }
    }

    // A slider saves on every step, and the checks answer one by one
    Timer {
        id: refreshTimer
        interval: Timing.debounceShort
        onTriggered: root._refreshResults()
    }

    // Settings creates this service, so its first open lands here rather than in onSettingsModalChanged.
    Component.onCompleted: {
        DC.Host.settingsSearch = root;
        _prepareIndex();
    }

    // Conditions read these, but only their own pages ask for them. They run programs, so the launcher's search doesn't.
    function _startChecks() {
        if (_checksStarted)
            return;
        _checksStarted = true;
        HyprlandService.loadHyprOptionNames();
        MultimediaService.ensureProbed();
        AudioService.probeSounds();
        AudioService.queryMonoSetting(() => {});
        SettingsData.refreshAuthAvailability();
    }

    // The index reads as settings opens, and its cache builds in short slices between events.
    function _buildStep() {
        if (!_building)
            return;
        if (!_buildSlice(buildSliceMs)) {
            Qt.callLater(_buildStep);
            return;
        }
        _refreshResults();
    }

    // By url, or the shell would compile the conditions of every page as it starts.
    // Loads while the cache builds, and at once when a search has to wait for that.
    Loader {
        id: visibility

        active: root.indexLoaded
        asynchronous: root._building
        source: "SettingsSearchVisibility.qml"
    }

    property var pluginSettingLabels: ({})

    Instantiator {
        model: root.indexLoaded ? (PluginService.availablePluginsList || []).filter(plugin => !!plugin.settingsPath) : []

        FileView {
            required property var modelData

            path: "file://" + modelData.settingsPath
            printErrors: false
            onLoaded: root._indexPluginSettings(modelData.id, text())
        }
    }

    property var barWidgetOptions: ({})
    property var _widgetConditions: ({})
    // The options every widget has are on the page itself
    readonly property string generalOptionsFile: "BarWidgetTab.qml"
    // Where the Widgets page lists each widget. A bar or a widget that is switched off counts, its page is still there
    readonly property var barWidgetPlaces: {
        const places = {};
        for (const config of SettingsData.barConfigs) {
            for (const sectionId of _widgetSections(config)) {
                SettingsData.barSectionWidgets(config, sectionId).forEach((entry, index) => {
                    const id = typeof entry === "string" ? entry : entry.id;
                    // The island's own groups share ids with bar widgets, but have their options on the island
                    if (sectionId === "island" && SettingsData.isIslandHomeGroup(id))
                        return;
                    (places[id] ?? (places[id] = [])).push({
                        "barId": config.id,
                        "section": sectionId,
                        "index": index
                    });
                });
            }
        }
        return places;
    }

    // Island bars and Dots keep widget lists saved that they never draw: an island shows its own list instead of a center, and left and right only with satellites
    function _widgetSections(config) {
        if (SettingsData.isDotBarConfig(config))
            return [];
        if (!SettingsData.isIslandBarConfig(config))
            return ["left", "center", "right"];
        return SettingsData.barDrawsSection(config, "left") ? ["left", "island", "right"] : ["island"];
    }

    // The selected bar first
    function widgetPlaces(widgetId) {
        const places = barWidgetPlaces[widgetId] ?? [];
        return places.filter(place => place.barId === SettingsUiState.selectedBarId).concat(places.filter(place => place.barId !== SettingsUiState.selectedBarId));
    }

    // barConfigs is a new object on every change to a bar, but only other widgets change the cache
    readonly property string placedBarWidgetsKey: Object.keys(barWidgetPlaces).sort().join()

    onPlacedBarWidgetsKeyChanged: _refreshTranslatedCache()

    function _barLayoutSearchEntries() {
        return [["island", "Island", "view_in_ar"], ["frame", "Frame", "border_outer"]].map(([id, label, icon]) => ({
                    section: "barLayout",
                    level: 1,
                    label: label,
                    page: "dankbar",
                    category: "Bar",
                    context: ["bar", "layout", "mode"],
                    icon: icon,
                    runtimeType: "barLayout",
                    runtimeId: id
                }));
    }

    function _barWidgetSearchEntries() {
        const entries = [];
        for (const widget of BarWidgetCatalog.widgets) {
            const present = widget.id in barWidgetPlaces;
            entries.push({
                section: "",
                label: widget.text,
                tabIndex: 22,
                category: present ? "Bar widgets" : "Add widget",
                keywords: present ? [widget.id] : [widget.id, "Add widget"],
                context: ["widget", "bar"],
                icon: widget.icon,
                description: widget.description,
                shown: !present && widget.id === "island" ? _islandAddable : null,
                runtimeType: present ? "barWidget" : "barWidgetAdd",
                runtimeId: widget.id
            });
            if (!present)
                continue;
            for (const option of _widgetOptions(widget)) {
                entries.push({
                    section: "",
                    label: option.label,
                    tabIndex: 22,
                    category: widget.text,
                    context: [widget.id],
                    icon: widget.icon,
                    description: "",
                    conditionKey: option.conditionKey,
                    selects: option.selects,
                    target: option.target,
                    needsWidgetName: option.optionFile === generalOptionsFile,
                    runtimeType: "barWidget",
                    runtimeId: widget.id
                });
            }
        }
        return entries;
    }

    function _widgetOptions(widget) {
        const general = BarWidgetCatalog.configurable(widget) ? barWidgetOptions[generalOptionsFile] ?? [] : [];
        return (barWidgetOptions[BarWidgetCatalog.optionsFile(widget.id)] ?? []).concat(general);
    }

    // The conditions of a widget's options that depend on where it sits
    function widgetConditions(widgetId) {
        return _widgetConditions[widgetId] ?? (_widgetConditions[widgetId] = _widgetOptions({
                "id": widgetId
            }).filter(option => option.selects === "widget").map(option => option.conditionKey));
    }

    function _indexPluginSettings(pluginId, source) {
        const labels = [];
        const pattern = /\blabel:\s*(?:I18n\.tr\()?"((?:[^"\\]|\\.)*)"/g;
        let match;
        while ((match = pattern.exec(source)) !== null) {
            if (match[1] && labels.indexOf(match[1]) === -1)
                labels.push(match[1]);
        }
        if (JSON.stringify(pluginSettingLabels[pluginId] ?? []) === JSON.stringify(labels))
            return;
        const next = Object.assign({}, pluginSettingLabels);
        next[pluginId] = labels;
        pluginSettingLabels = next;
        _refreshTranslatedCache();
    }

    FileView {
        id: indexFile
        blockLoading: true
        onLoaded: {
            if (root._reading)
                root._readIndex();
        }
        onLoadFailed: error => root.log.warn("Failed to load index:", error)
    }

    // The index and its search cache stay once built; they build off the open path so neither settings nor a keystroke waits.
    function _prepareIndex() {
        if (indexLoaded || _reading)
            return;
        _reading = true;
        indexFile.path = indexUrl;
    }

    // Blocks until the cache is built; a search only waits on it before the first build finishes.
    function ensureIndex() {
        if (!indexLoaded)
            _readIndex();
        while (_building)
            _buildSlice(Number.POSITIVE_INFINITY);
    }

    function _readIndex() {
        _reading = false;
        indexFile.path = indexUrl;
        const text = indexFile.text();
        Qt.callLater(() => {
            if (!root._reading)
                indexFile.path = "";
        });
        try {
            const options = {};
            settingsIndex = JSON.parse(text).filter(entry => {
                if (entry.runtimeType !== "barWidgetOption")
                    return true;
                options[entry.optionFile] = (options[entry.optionFile] ?? []).concat(entry);
                return false;
            });
            barWidgetOptions = options;
            _widgetConditions = {};
            _startBuild();
            indexLoaded = true;
        } catch (e) {
            log.warn("Failed to parse index:", e);
            settingsIndex = [];
            _translatedCache = [];
        }
    }

    function _startBuild() {
        _buildItems = settingsIndex.concat(_runtimeSearchEntries());
        _buildCache = [];
        _pageNames = _pageNameLines(_buildItems);
        _rebuildQueued = false;
        _linesMemo = Object.create(null);
        _building = true;
        Qt.callLater(_buildStep);
    }

    // Returns true once the cache is complete and no rebuild is queued.
    function _buildSlice(budgetMs) {
        const deadline = Date.now() + budgetMs;
        const items = _buildItems;
        const cache = _buildCache;
        while (cache.length < items.length && Date.now() < deadline)
            cache.push(_cacheEntry(items[cache.length], cache.length));
        if (cache.length < items.length)
            return false;
        _building = false;
        _linesMemo = null;
        _pageNames = {};
        _translatedCache = cache;
        _knownWords = null;
        _buildItems = [];
        _buildCache = [];
        if (!_rebuildQueued)
            return true;
        _startBuild();
        return false;
    }

    function registerCard(settingKey, item, flickable, collapsible) {
        if (!settingKey)
            return;
        var cards = Object.assign({}, registeredCards);
        cards[settingKey] = {
            item: item,
            flickable: flickable,
            collapsible: collapsible ?? null
        };
        registeredCards = cards;
        _itemsByKey[settingKey] = (_itemsByKey[settingKey] ?? []).filter(card => card.item !== item).concat(cards[settingKey]);
        if (targetSection !== settingKey)
            return;
        _expandFor(_shownCard(settingKey));
        scrollTimer.restart();
    }

    function _shownCard(settingKey) {
        const cards = _itemsByKey[settingKey] ?? [];
        for (let i = cards.length - 1; i >= 0; i--) {
            if (cards[i].item?.visible)
                return cards[i];
        }
        return registeredCards[settingKey];
    }

    function unregisterCard(settingKey, item) {
        if (!settingKey)
            return;
        const left = item ? (_itemsByKey[settingKey] ?? []).filter(card => card.item !== item) : [];
        if (left.length > 0)
            _itemsByKey[settingKey] = left;
        else
            delete _itemsByKey[settingKey];
        if (item && registeredCards[settingKey] && registeredCards[settingKey].item !== item)
            return;
        var cards = Object.assign({}, registeredCards);
        delete cards[settingKey];
        if (left.length > 0)
            cards[settingKey] = left[left.length - 1];
        registeredCards = cards;
    }

    // Selects what the result stands for and returns the page to open, or "" when there is nothing to open.
    function openResult(result): string {
        if (!result)
            return "";
        const type = result.runtimeType;
        if (type === "barWidget" || type === "barWidgetAdd")
            return _openBarWidget(result, type === "barWidgetAdd");
        if (type === "barLayout" && result.runtimeId === "island")
            _selectIsland();
        const state = result.selects ? visibility.item?.matchingState(result) : null;
        state?.select(state.modelData);
        if (result.section)
            navigateToSection(result.target || result.section, true);
        return result.page;
    }

    function _selectIsland() {
        const enabled = SettingsData.enabledIslandBarConfigs;
        const bar = enabled.find(cfg => cfg.id === SettingsUiState.selectedBarId) ?? enabled[0] ?? SettingsData.barConfigs.find(cfg => cfg.island === true);
        if (bar)
            SettingsUiState.selectedBarId = bar.id;
    }

    function _openBarWidget(result, addIfMissing) {
        const widgetId = result.runtimeId;
        // The place whose page has the option, else the first one
        let where = (result.selects ? visibility.item?.matchingState(result) : null) ?? widgetPlaces(widgetId)[0];
        if (!where && !addIfMissing)
            return "";
        const barId = where?.barId ?? _barForNewWidget()?.id ?? "";
        const config = SettingsData.getBarConfig(barId);
        const wanted = BarWidgetCatalog.get(widgetId)?.section ?? "right";
        // An island takes the center's place, so a center widget goes to the right
        const section = where?.section ?? (wanted === "center" && SettingsData.isIslandBarConfig(config) ? "right" : wanted);
        // The list isn't on screen, so show the Widgets page instead of adding or opening a hidden widget
        if (!where && !SettingsData.barDrawsSection(config, section)) {
            SettingsUiState.selectedBarId = barId;
            return "dankbar_widgets";
        }
        if (!where) {
            const index = SettingsData.addBarWidget(barId, section, widgetId);
            if (index < 0)
                return "";
            where = {
                "barId": barId,
                "section": section,
                "index": index
            };
        }
        SettingsUiState.selectBarWidget(widgetId, where);
        if (result.target)
            navigateToSection(result.target, true);
        return result.target || BarWidgetCatalog.hasOptions(widgetId) ? "bar_widget" : "dankbar_widgets";
    }

    function _islandAddable() {
        const bar = _barForNewWidget();
        return !SettingsData.isIslandBarConfig(bar) && !SettingsData.islandWidgetBlocked(bar);
    }

    function _barForNewWidget() {
        const bars = SettingsData.barConfigs.filter(cfg => !SettingsData.isDotBarConfig(cfg));
        return bars.find(cfg => cfg.id === SettingsUiState.selectedBarId) ?? bars[0] ?? null;
    }

    function navigateToSection(section, highlight = false) {
        targetSection = _entryLevel(section) > 0 ? "" : section;
        _highlightTarget = highlight;
        _scrollPass = 0;
        _stablePasses = 0;
        _lastGeometry = "";
        scrollTimer.interval = Timing.settleShort;
        const entry = _shownCard(targetSection);
        if (!entry)
            return;
        _expandFor(entry);
        scrollTimer.restart();
    }

    function _expandFor(entry) {
        if (!entry)
            return;
        _expand(entry.collapsible);
        _expand(entry.item);
    }

    function _expand(card) {
        if (!card || card.collapsible !== true || card.expanded)
            return;
        card.expanded = true;
    }

    function scrollToTarget() {
        if (!targetSection)
            return;
        const entry = _shownCard(targetSection);
        if (!entry || !entry.item || !entry.flickable)
            return;
        const flickable = entry.flickable;
        const item = entry.item;
        const contentItem = flickable.contentItem;

        if (!contentItem)
            return;
        const userScrolled = _scrollPass > 0 && Math.abs(flickable.contentY - _appliedY) > 1;
        if (userScrolled) {
            _finishScroll();
            return;
        }
        const mapped = item.mapToItem(contentItem, 0, 0);
        const maxY = Math.max(0, flickable.contentHeight - flickable.height);
        const targetY = Math.min(maxY, Math.max(0, mapped.y - 16));
        flickable.contentY = targetY;
        _appliedY = flickable.contentY;

        if (_highlightTarget) {
            highlightSection = targetSection;
            highlightTimer.restart();
        }
        const geometry = mapped.y + ":" + flickable.contentHeight;
        _stablePasses = geometry === _lastGeometry ? _stablePasses + 1 : 0;
        _lastGeometry = geometry;
        _scrollPass++;
        if (_stablePasses < stablePassesNeeded && _scrollPass < maxScrollPasses) {
            scrollTimer.interval = settleInterval;
            scrollTimer.restart();
            return;
        }
        _finishScroll();
    }

    function _finishScroll() {
        targetSection = "";
        scrollTimer.interval = Timing.settleShort;
    }

    function clearHighlight() {
        highlightSection = "";
    }

    Timer {
        id: scrollTimer
        interval: Timing.settleShort
        onTriggered: root.scrollToTarget()
    }

    Timer {
        id: highlightTimer
        interval: Timing.holdMedium
        onTriggered: root.highlightSection = ""
    }

    function _itemLabel(item) {
        switch (item.runtimeType) {
        case "plugin":
            return item.label;
        case "pageLabel":
            return SettingsTabs.page(SettingsTabs.pageForTabIndex(item.tabIndex))?.text ?? "";
        default:
            return I18n.tr(item.label, item.labelContext);
        }
    }

    function _withArgs(text, args) {
        if (!args)
            return text;
        return args.reduce((acc, arg) => acc.arg(_descriptionArgument(arg)), text);
    }

    function _descriptionArgument(arg) {
        if (typeof arg === "string")
            return arg;
        if (arg?.service !== "UsersService")
            return "";
        switch (arg.property) {
        case "adminGroup":
        case "greeterGroup":
            return UsersService[arg.property];
        default:
            return "";
        }
    }

    function _cacheEntry(item, order) {
        const isPlugin = item.runtimeType === "plugin";
        const label = _itemLabel(item);
        const source = [item.parentLabel, item.category, item.card].filter(name => name);
        const path = source.map(name => I18n.tr(name, name === item.card ? item.cardContext : ""));
        const names = _variants(item.label, label).map(_words);
        const nameText = _joinLines(names);
        const nameSquash = _joinLines(names.map(_withoutBreaks));
        const keywordText = _wordLines(item.keywords);
        const contextText = _wordLines(item.context);
        const pathText = _wordLines(source) + _wordLines(path.filter((name, i) => name !== source[i]));
        const page = _pageOf(item);
        const pageNames = _pageNames[page] ?? "";
        const level = item.level ?? _entryLevel(item.section);
        let descriptionText = "";
        if (item.description && !isPlugin)
            descriptionText = _joinLines(_variants(item.description, I18n.tr(item.description)).map(text => _words(_withArgs(text, item.descriptionArgs))));
        return {
            section: item.section,
            label: label,
            // English, so "Docks" on the page "Dock" is the same name in every language
            singular: _singular((item.label || label).toLowerCase()),
            category: path.join(" › "),
            card: item.card ? path[path.length - 1] : "",
            icon: item.icon || "settings",
            conditionKey: item.conditionKey,
            selects: item.selects,
            target: item.target,
            needsWidgetName: item.needsWidgetName,
            shown: item.shown,
            runtimeType: item.runtimeType || "",
            runtimeId: item.runtimeId || "",
            page: page,
            level: level,
            // A page about two things ("Apps & widgets") isn't the page for either word
            place: level > 0 && !item.label.includes(" & ") ? Object.keys(SettingsTabs.pageMap).indexOf(page) + 1 : 0,
            order: order,
            nameText: nameText,
            nameSquash: nameSquash,
            keywordText: keywordText,
            contextText: contextText,
            pathText: pathText,
            pageNames: pageNames,
            haystack: [nameText, nameSquash, keywordText, contextText, pathText, pageNames, descriptionText].join("")
        };
    }

    function _pageOf(item) {
        if (item.page)
            return item.page;
        return item.runtimeType === "plugin" ? SettingsTabs.pluginPrefix + item.runtimeId : SettingsTabs.pageForTabIndex(item.tabIndex);
    }

    // Phrases are joined by "_", which no query word contains, so "start" alone doesn't find "start menu".
    function _pageNameLines(items) {
        const names = {};
        for (const item of items) {
            if (_entryLevel(item.section) > 0)
                names[_pageOf(item)] = (item.keywords ?? []).concat(item.context ?? []).map(_words);
        }
        const lines = {};
        for (const page in SettingsTabs.pageMap) {
            const all = (names[page] ?? []).concat(names[SettingsTabs.parentOf(page)] ?? []);
            if (all.length)
                lines[page] = all.map(name => name.includes(" ") ? _phraseLine(name.split(" ")) : "\n " + name + "\n").join("");
        }
        return lines;
    }

    function _phraseLine(words) {
        return "\n_" + words.join("_") + "\n";
    }

    function _runtimeSearchEntries() {
        var entries = _barLayoutSearchEntries().concat(_barWidgetSearchEntries());
        for (const entry of DashRegistry.entries) {
            for (const spec of entry.options ?? []) {
                entries.push({
                    section: "dashOptions:" + entry.id + ":" + spec.key,
                    label: spec.text,
                    tabIndex: 43,
                    category: entry.text,
                    parentLabel: "Dashboard",
                    context: [entry.id],
                    icon: entry.icon,
                    description: spec.description ?? ""
                });
            }
        }
        var plugins = PluginService.availablePluginsList || [];
        for (var i = 0; i < plugins.length; i++) {
            var plugin = plugins[i];
            entries.push({
                section: "",
                label: plugin.name || plugin.id,
                tabIndex: 12,
                category: "Plugins",
                keywords: [plugin.id || ""],
                icon: plugin.icon || "extension",
                description: plugin.description || "",
                runtimeType: "plugin",
                runtimeId: plugin.id || ""
            });
            var labels = pluginSettingLabels[plugin.id] || [];
            for (var j = 0; j < labels.length; j++) {
                entries.push({
                    section: "",
                    label: labels[j],
                    tabIndex: 12,
                    category: plugin.name || plugin.id,
                    context: [plugin.id || ""],
                    icon: plugin.icon || "extension",
                    description: "",
                    runtimeType: "plugin",
                    runtimeId: plugin.id || ""
                });
            }
        }
        return entries;
    }

    // V4 regex has no \p{} classes, so word breaks are whitespace and punctuation ranges.
    readonly property var wordBreaks: /[\s!-\/:-@\[-`{-~\u2000-\u206f\u3000-\u303f]+/g

    // Turkish İ turns into i and a combining dot, and I into i instead of ı
    function _words(value) {
        return String(value || "").toLowerCase().replace(/\u0307/g, "").replace(/\u0131/g, "i").replace(wordBreaks, " ").trim();
    }

    function _withoutBreaks(words) {
        return words.split(" ").join("");
    }

    function _variants(source, translated) {
        return source && source !== translated ? [source, translated] : [translated];
    }

    // Every text sits on its own line after a space, so " x" finds the start of a word and "\n x\n" a whole text.
    function _joinLines(texts) {
        return "\n " + texts.join("\n ") + "\n";
    }

    function _wordLines(values) {
        let lines = "";
        for (const value of values ?? [])
            lines += _valueLines(value);
        return lines ? lines + "\n" : "";
    }

    // Paths and keywords repeat across entries. Qt's Map searches its keys one by one, an object doesn't.
    function _valueLines(value) {
        let lines = _linesMemo?.[value];
        if (lines !== undefined)
            return lines;
        const words = _words(value);
        const squashed = _withoutBreaks(words);
        lines = !words ? "" : "\n " + words + (squashed === words ? "" : "\n " + squashed);
        if (_linesMemo)
            _linesMemo[value] = lines;
        return lines;
    }

    function _entryLevel(section) {
        const id = String(section);
        if (id.startsWith("_hub_"))
            return 2;
        if (id.startsWith("_tab_"))
            return 1;
        return 0;
    }

    function _singular(value) {
        if (value.length <= 3 || !value.endsWith("s") || value.endsWith("ss"))
            return value;
        return value.slice(0, -1);
    }

    // The whole part is the rank, the fraction orders entries within it. Anything below `fallback` only counts when nothing else matches.
    readonly property var matchScores: ({
            "exact": 7.9,
            "plural": 7.5,
            "pageWord": 7.4,
            "sameArea": 7.1,
            "start": 6.9,
            "wordStart": 6.6,
            "everyWord": 6.3,
            "pageKeyword": 6,
            "middle": 5,
            "keyword": 4.9,
            "spread": 4,
            "pageContext": 3,
            "fallback": 3,
            "surroundings": 2,
            "description": 1
        })

    // Scripts without word breaks need a match inside the text. `phrases` and `joined` are the runs of two or three query words it is part of.
    function _queryWord(word, index, words) {
        const phrases = [];
        const joined = [];
        for (let length = 2; length <= Math.min(3, words.length); length++) {
            for (let from = Math.max(0, index - length + 1); from <= index && from + length <= words.length; from++) {
                const run = words.slice(from, from + length);
                phrases.push(_phraseLine(run));
                joined.push(" " + run.join(""));
            }
        }
        return {
            text: word,
            start: /[^\x00-\x7f]/.test(word) ? word : " " + word,
            line: "\n " + word + "\n",
            whole: new RegExp(" " + _singular(word) + "s?[ \n]"),
            phrases: phrases,
            joined: joined,
            // "autohide" is also "auto hide". No break before a last "s", or "icons" would find "icon size".
            spaced: new RegExp(" " + word.slice(0, -1).split("").join(" ?") + (word.endsWith("s") ? "" : " ?") + word.slice(-1))
        };
    }

    function _prepareQuery(text) {
        const words = _words(text).split(" ").filter(word => word);
        const squashed = words.join("");
        const singular = _singular(squashed);
        return {
            words: words.map(_queryWord),
            whole: [squashed].map(_queryWord),
            squashed: squashed,
            singular: singular,
            exactLine: "\n " + squashed + "\n",
            singularLine: "\n " + singular + "\n",
            pluralLine: "\n " + singular + "s\n",
            startLine: "\n " + squashed,
            // "autohide" also starts at the "auto" of "auto hide"
            wordStart: new RegExp(" " + squashed.split("").join(" ?"))
        };
    }

    function _mayMatch(entry, query) {
        return entry.haystack.includes(query.singular) || (query.words.length > 1 && query.words.every(word => entry.haystack.includes(word.text)));
    }

    function _matchScore(entry, query) {
        const names = entry.nameSquash;
        if (names.includes(query.squashed)) {
            if (names.includes(query.exactLine))
                return matchScores.exact;
            if (names.includes(query.pluralLine))
                return matchScores.plural;
            if (names.includes(query.startLine))
                return matchScores.start;
            if (query.wordStart.test(entry.nameText))
                return matchScores.wordStart;
        } else if (names.includes(query.singularLine)) {
            return matchScores.plural;
        }
        const isKeyword = entry.keywordText.includes(query.exactLine);
        if (isKeyword && entry.level > 0)
            return matchScores.pageKeyword;
        const score = _wordScore(entry, query.words);
        if (score >= matchScores.middle)
            return score;
        if (isKeyword)
            return matchScores.keyword;
        return query.words.length > 1 ? Math.max(score, _wordScore(entry, query.whole)) : score;
    }

    function _inName(entry, word) {
        return entry.nameText.includes(word.text) || (entry.nameSquash.includes(word.text) && word.spaced.test(entry.nameText));
    }

    function _namedBy(entry, query) {
        return entry.nameSquash.includes(query.singular) || query.words.some(word => _inName(entry, word));
    }

    // "Background" is an option of every widget, so it only counts next to a widget's name
    function _namesWidget(entry, query) {
        return query.words.some(word => entry.pathText.includes(word.start) || entry.contextText.includes(word.start));
    }

    // Once a page is called "dock", the word no longer stands for the longer "docked".
    function _startsWord(text, word) {
        if (!text.includes(word.start))
            return false;
        if (word.whole.test(text))
            return true;
        word.isName = word.isName ?? _translatedCache.some(entry => entry.level > 0 && entry.nameSquash.includes(word.line) && visibility.item?.isListed(entry, {}, {}) !== false);
        return !word.isName;
    }

    function _wordScore(entry, words) {
        let inName = 0;
        let inKeywords = false;
        let inContext = false;
        let inDescription = false;
        for (const word of words) {
            if (_inName(entry, word))
                inName++;
            else if (_startsWord(entry.keywordText, word) || word.joined.some(run => entry.keywordText.includes(run)))
                inKeywords = true;
            else if (_startsWord(entry.contextText, word))
                inContext = true;
            else if (entry.pathText.includes(word.start) || entry.pageNames.includes(word.start) || word.phrases.some(phrase => entry.pageNames.includes(phrase)))
                continue;
            // The haystack only adds the description to the texts above
            else if (entry.haystack.includes(word.start))
                inDescription = true;
            else
                return 0;
        }
        if (inDescription)
            return matchScores.description;
        if (inName === words.length)
            return words.length > 1 ? matchScores.everyWord : matchScores.middle;
        if (inName > 0 || inKeywords)
            return matchScores.spread + 0.8 * inName / words.length;
        return inContext && entry.level > 0 ? matchScores.pageContext : matchScores.surroundings;
    }

    function _refreshResults() {
        if (query && PopoutService.settingsModal)
            results = _searchEntries(query, 15);
    }

    function _refreshTranslatedCache() {
        if (_building) {
            _rebuildQueued = true;
            return;
        }
        if (!indexLoaded)
            return;
        _startBuild();
        _refreshResults();
    }

    function _collectWords() {
        const known = Object.create(null);
        const collect = (word, named) => {
            if (word.length > 2 && known[word] === undefined)
                known[word] = {
                    text: word,
                    letters: _letters(word),
                    named: named
                };
        };
        for (const word of _translatedCache.map(entry => entry.nameText).join("").split(/\s+/)) {
            collect(word, true);
            collect(_singular(word), true);
        }
        for (const word of _translatedCache.map(entry => entry.keywordText + entry.contextText).join("").split(/\s+/))
            collect(word, false);
        return Object.values(known);
    }

    // One bit per letter, enough to rule out most words
    function _letters(word) {
        let bits = 0;
        for (let i = 0; i < word.length; i++)
            bits |= 1 << (word.charCodeAt(i) & 31);
        return bits;
    }

    // Whether `known` starts with `word`, given so many letters too many, missing, wrong or swapped.
    function _startsWithMistakes(known, word, mistakes, at = 0, from = 0) {
        while (from < word.length && word[from] === known[at]) {
            at++;
            from++;
        }
        if (from === word.length)
            return true;
        if (mistakes === 0)
            return false;
        const swapped = word[from] === known[at + 1] && word[from + 1] === known[at];
        return (swapped && _startsWithMistakes(known, word, mistakes - 1, at + 2, from + 2)) || _startsWithMistakes(known, word, mistakes - 1, at + 1, from + 1)
            || _startsWithMistakes(known, word, mistakes - 1, at, from + 1) || _startsWithMistakes(known, word, mistakes - 1, at + 1, from);
    }

    function _closestWord(word, shortest) {
        // In Thai, Chinese, Japanese and Korean one character is too much of a word to guess
        if (word.length < shortest || /[\u0e00-\u0eff\u2e80-\ud7ff]/.test(word) || _translatedCache.some(entry => entry.haystack.includes(word)))
            return word;
        _knownWords = _knownWords ?? _collectWords();
        const letters = _letters(word);
        const stem = _singular(word).length;
        const offBy = known => Math.abs(_singular(known.text).length - stem);
        const sameStart = known => word[0] === known[0] || (word[0] === known[1] && word[1] === known[0]);
        // The shorter the word, the more likely it is another word than a mistake
        const wordEnd = word.length < 6 ? "\n" : "";
        for (let mistakes = 1; mistakes <= (word.length < 8 ? 1 : 2); mistakes++) {
            const closeTo = end => _knownWords.filter(known => {
                let missing = letters & ~known.letters;
                for (let i = 0; i < mistakes; i++)
                    missing &= missing - 1;
                return missing === 0 && (word.length >= 8 || sameStart(known.text)) && _startsWithMistakes(known.text + end, word + end, mistakes);
            });
            let close = closeTo(wordEnd);
            // "satte" is one mistake from the keyword "state", but also from the start of "satellites", and names count more.
            // Four letters say less, so there a start only counts when no whole word is close.
            if (word.length === 5 ? !close.some(known => known.named) : word.length === 4 && close.length === 0) {
                let starts = closeTo("").filter(known => known.named);
                // Of four letters the opening ones are the likeliest to be right, or "satt" reads as "status"
                for (let length = word.length - 1; word.length === 4 && length > 0; length--) {
                    const alike = starts.filter(known => known.text.startsWith(word.slice(0, length)));
                    if (alike.length === 0)
                        continue;
                    starts = alike;
                    break;
                }
                if (starts.length > 0)
                    close = starts;
            }
            if (close.length > 0)
                return close.sort((a, b) => b.named - a.named || offBy(a) - offBy(b) || _singular(b.text).length - _singular(a.text).length || a.text.length - b.text.length)[0].text;
        }
        return word;
    }

    function _searchEntries(text, maxResults, shortestCorrected = 4) {
        const query = _prepareQuery(text);
        if (!query.squashed)
            return [];
        if (_translatedCache.length === 0)
            ensureIndex();

        const rows = visibility.item;
        const pages = {};
        const conditions = {};
        let matches = [];
        let matched = false;
        for (const entry of _translatedCache) {
            if (!_mayMatch(entry, query))
                continue;
            const score = _matchScore(entry, query);
            if (score === 0 || (matched && score < matchScores.fallback) || (entry.needsWidgetName && !_namesWidget(entry, query)) || rows?.isListed(entry, pages, conditions) === false)
                continue;
            const adds = entry.runtimeType === "barWidgetAdd";
            matched = matched || (!adds && score >= matchScores.fallback);
            matches.push({
                entry: entry,
                score: score,
                rank: Math.floor(score),
                level: entry.level,
                adds: adds
            });
        }
        if (matches.length === 0 && shortestCorrected < Infinity && query.words.length <= 8)
            return _searchEntries(query.words.map(word => _closestWord(word.text, shortestCorrected)).join(" "), maxResults, Infinity);
        if (matched)
            matches = matches.filter(match => match.score >= matchScores.fallback);
        _putPagesFirst(matches, query);
        _putSwitchesFirst(matches);

        matches.sort((a, b) => a.adds - b.adds || b.rank - a.rank || b.level - a.level || b.score - a.score
            || !!a.entry.runtimeType - !!b.entry.runtimeType || a.entry.label.length - b.entry.label.length || a.entry.order - b.entry.order);
        _putOwnCardsFirst(matches);
        const listed = _withoutRepeats(matches, query);
        const limit = maxResults > 0 ? maxResults : 15;
        const shown = listed.slice(0, limit);
        // "Add widget" comes last, but the widget with exactly this name shouldn't be cut off
        const cutWidget = listed.slice(limit).find(match => match.adds && match.score === matchScores.exact);
        if (cutWidget)
            shown[limit - 1] = cutWidget;
        return shown.map(match => match.entry);
    }

    // "palett" lists like "palette": what is named by the word a page has further back ranks as if it were typed in full
    function _finishWord(matches, query) {
        const top = Math.floor(matchScores.exact);
        const typed = query.squashed;
        if (typed.length < 3 || query.words.length > 1 || matches.some(match => !match.adds && (match.rank === top || query.words[0].whole.test(match.entry.nameText))))
            return query.words;
        for (const page of matches) {
            if (page.level === 0 || page.score !== matchScores.wordStart)
                continue;
            const word = _singular(page.entry.nameText.split(/\s+/).find(part => part.startsWith(typed)) ?? "");
            const named = matches.filter(({adds, entry}) => word && !adds && (entry.nameSquash.includes("\n " + word + "\n") || entry.nameSquash.includes("\n " + word + "s\n")));
            if (named.length === 0)
                continue;
            for (const match of named) {
                match.rank = top;
                match.score = matchScores.exact;
            }
            return [word].map(_queryWord);
        }
        return query.words;
    }

    // When several pages carry the query in their name and none is called just that, they come before the cards
    // that are, and a card in one of their areas after the other cards.
    function _putPagesFirst(matches, query) {
        const top = Math.floor(matchScores.exact);
        const words = _finishWord(matches, query);
        const cards = matches.filter(match => match.rank === top && match.level === 0 && !match.adds);
        if (cards.length === 0 || matches.some(match => match.level > 0 && match.rank === top))
            return;
        const pages = matches.filter(match => match.level > 0 && match.entry.place > 0 && words.every(word => word.whole.test(match.entry.nameText)));
        if (pages.length < 2)
            return;
        const areaOf = page => SettingsTabs.parentOf(page) || page;
        const areas = new Set();
        for (const page of pages) {
            page.rank = top;
            page.level = 1;
            page.score = matchScores.pageWord - page.entry.place / 1000;
            areas.add(areaOf(page.entry.page));
        }
        for (const card of cards) {
            if (areas.has(areaOf(card.entry.page)))
                card.score = matchScores.sameArea;
        }
    }

    // The switch that turns a page on comes before it
    function _putSwitchesFirst(matches) {
        for (const page of matches) {
            const switchKey = page.level === 0 ? "" : SettingsTabs.page(page.entry.page)?.switchKey;
            if (!switchKey)
                continue;
            const toggle = matches.find(match => match.rank === page.rank && match.entry.section === switchKey);
            if (!toggle)
                continue;
            toggle.level = page.level;
            toggle.score = page.score + 0.001;
        }
    }

    function _needsExtraBar(entry) {
        return /^(island|dot)/.test(entry.section);
    }

    // "Palette" of the theme comes before "Palette" in a card of the island or the Dot. Only for equal names, or those rows would sink in other searches.
    function _putOwnCardsFirst(matches) {
        for (let i = matches.length - 1; i >= 0; i--) {
            const row = matches[i];
            if (!row.entry.card || !_needsExtraBar(row.entry))
                continue;
            const next = matches.findIndex(({entry}) => entry.label === row.entry.label && !(entry.card && _needsExtraBar(entry)));
            if (next < i)
                continue;
            const {entry, rank, score} = matches[next];
            if (entry.card || entry.runtimeType || _needsExtraBar(entry) || rank !== row.rank || score !== row.score)
                continue;
            matches.splice(next + 1, 0, row);
            matches.splice(i, 1);
        }
    }

    function _isRow(entry) {
        return entry.level === 0 && !!entry.section;
    }

    // Two settings can share name and path and still differ, so rows only repeat a page.
    // Of a card and its only listed row the lower one goes, unless a query word is in its own name.
    function _withoutRepeats(matches, query) {
        const listedByKey = {};
        const onlyRowOfCard = {};
        const listed = matches.filter(({entry}) => {
            const key = entry.singular + "\n" + entry.category + "\n" + entry.page;
            if (listedByKey[key] && !(_isRow(listedByKey[key]) && _isRow(entry)))
                return false;
            // "Island widgets" is a section of the Bar widgets page, so that page alone answers "widgets"
            if (entry.section === "islandHomeLayout" && matches.some(({entry: page}) => page.level > 0 && page.page === entry.page && query.words.every(word => _inName(page, word))))
                return false;
            listedByKey[key] = listedByKey[key] ?? entry;
            if (entry.card) {
                const card = entry.card + "\n" + entry.page;
                onlyRowOfCard[card] = card in onlyRowOfCard ? null : entry;
            }
            return true;
        });
        const rowNamed = {};
        const seen = new Set();
        return listed.filter(({entry}) => {
            const card = entry.label + "\n" + entry.page;
            const outer = entry.card + "\n" + entry.page;
            const repeats = _isRow(entry) && (seen.has(onlyRowOfCard[card]) || (rowNamed[outer] && onlyRowOfCard[outer] === entry));
            seen.add(entry);
            rowNamed[card] = rowNamed[card] || _isRow(entry);
            return !repeats || _namedBy(entry, query);
        });
    }

    // Short words are often the name of an app that isn't installed.
    function searchForLauncher(text, corrects = true) {
        return _searchEntries(text, 15, corrects ? 6 : Infinity);
    }

    function search(text) {
        query = text;
        if (!text) {
            results = [];
            return;
        }
        results = _searchEntries(text, 15);
        _startChecks();
    }

    function clear() {
        query = "";
        results = [];
    }
}
