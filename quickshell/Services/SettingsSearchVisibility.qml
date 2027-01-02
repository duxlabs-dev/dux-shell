pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets

// Tells which settings are on their page right now, without opening it.
Scope {
    id: root
    readonly property var log: Log.scoped("SettingsSearchVisibility")

    property var _failed: ({})

    SettingsSearchConditions {
        id: rules
    }

    // One object per bar and dock, so a condition can be tried for each without moving the user's selection.
    Instantiator {
        id: barStates

        model: ScriptModel {
            values: SettingsData.barConfigs.filter(config => !SettingsData.isDotBarConfig(config)).map(config => config.id)
        }

        BarSelectionState {
            required property string modelData

            selectedBarId: modelData
        }
    }

    Instantiator {
        id: dockStates

        model: ScriptModel {
            values: SettingsData.dockConfigs.map(config => config.id)
        }

        DockSelectionState {
            required property string modelData

            selectedDockId: modelData
        }
    }

    function _isMet(name) {
        try {
            return !!rules[name]();
        } catch (e) {
            if (!_failed[name])
                log.warn("Listing", name, "without its condition:", e);
            _failed[name] = true;
            return true;
        }
    }

    // The bar, dock or place of a widget the entry shows for, the selected one first
    function matchingState(entry) {
        if (entry.selects === "widget")
            return SettingsSearchService.widgetPlaces(entry.runtimeId).find(place => {
                _showWidget(place);
                return _isMet(entry.conditionKey);
            }) ?? null;
        const isBar = entry.selects === "bar";
        const states = isBar ? barStates : dockStates;
        const selectedId = isBar ? SettingsUiState.selectedBarId : SettingsUiState.dockHubSelection;
        const all = [];
        for (let i = 0; i < states.count; i++)
            all.push(states.objectAt(i));
        const inOrder = all.filter(state => state.modelData === selectedId).concat(all.filter(state => state.modelData !== selectedId));
        return inOrder.find(state => {
            rules[isBar ? "searchBar" : "searchDock"] = state;
            return _isMet(entry.conditionKey);
        }) ?? null;
    }

    function _showWidget(place) {
        rules.searchWidget.barId = place.barId;
        rules.searchWidget.section = place.section;
        rules.searchWidget.index = place.index;
    }

    // Whether a place of the widget shows the option. Moving to a place costs far more than a condition,
    // so each place answers for all options of the widget at once, and a query moves there once at most.
    function _widgetShows(entry, conditions) {
        const id = ":" + entry.runtimeId;
        const widget = conditions[id] ?? (conditions[id] = {
                "places": SettingsSearchService.widgetPlaces(entry.runtimeId),
                "names": SettingsSearchService.widgetConditions(entry.runtimeId),
                "met": {}
            });
        while (!widget.met[entry.conditionKey] && widget.places.length > 0) {
            _showWidget(widget.places.shift());
            for (const name of widget.names)
                widget.met[name] = widget.met[name] || _isMet(name);
        }
        return widget.met[entry.conditionKey] === true;
    }

    function _isPageVisible(id) {
        const page = SettingsTabs.page(id);
        return !page || (SettingsTabs.isVisible(page) && (!page.parentId || SettingsTabs.isVisible(SettingsTabs.page(page.parentId))));
    }

    // `pages` and `conditions` keep the answers of one query
    function isListed(entry, pages, conditions): bool {
        const page = entry.page;
        if (!(pages[page] ?? (pages[page] = _isPageVisible(page))))
            return false;
        const name = entry.conditionKey;
        if (name && !(entry.selects === "widget" ? _widgetShows(entry, conditions) : conditions[name] ?? (conditions[name] = entry.selects ? matchingState(entry) !== null : _isMet(name))))
            return false;
        return !entry.shown || entry.shown();
    }
}
