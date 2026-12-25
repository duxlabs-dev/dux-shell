pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Runtime

// The dash's registry as a sandboxed plugin sees it: its own tab and cards, with the options
// the shell resolved for each. Everything else about the dash stays in the shell.
Singleton {
    id: root

    readonly property string pluginPrefix: "plugin_"
    readonly property string overviewId: "overview"
    readonly property string widgetsKey: "widgets"

    readonly property var toneChoices: [
        {
            "value": "",
            "text": I18n.tr("Surface")
        },
        {
            "value": "primary",
            "text": I18n.tr("Primary")
        },
        {
            "value": "secondary",
            "text": I18n.tr("Secondary")
        },
        {
            "value": "tertiary",
            "text": I18n.tr("Tertiary")
        }
    ]

    function toggle(key, text, def, description) {
        return {
            "key": key,
            "text": text,
            "type": "toggle",
            "def": def,
            "description": description ?? ""
        };
    }

    function choice(key, text, def, choices, previewFonts = false) {
        return {
            "key": key,
            "text": text,
            "type": "choice",
            "def": def,
            "choices": choices,
            "previewFonts": previewFonts
        };
    }

    function number(key, text, def, min, max, step, unit) {
        return {
            "key": key,
            "text": text,
            "type": "number",
            "def": def,
            "min": min,
            "max": max,
            "step": step ?? 1,
            "unit": unit ?? ""
        };
    }

    function slider(key, text, def, min, max, step, minimumLabel) {
        return Object.assign(number(key, text, def, min, max, step), {
            "type": "slider",
            "minimumLabel": minimumLabel ?? ""
        });
    }

    function toneOption(def = "") {
        return choice("tone", I18n.tr("Tone", "noun, dashboard widget color tone option label"), def, toneChoices);
    }

    // What the shell said about the tab or card with this entry, and for a card that can be
    // placed more than once, this instance of it.
    function _shown(id, instanceId = "") {
        const all = Bridge.instanceProps;
        let found = null;
        for (const key in all) {
            const props = all[key];
            if (props.entryId !== id)
                continue;
            if ((props.cardInstanceId ?? "") === instanceId)
                return props;
            found = found ?? props;
        }
        return found ?? Bridge.shared.DashRegistry?.entries?.[id] ?? null;
    }

    function entry(id) {
        const shown = _shown(id);
        return shown ? {
            "id": id,
            "pluginId": shown.pluginId,
            "isPlugin": true,
            "text": shown.entryText ?? "",
            "icon": shown.entryIcon ?? "extension",
            "options": shown.optionSpecs ?? []
        } : null;
    }

    function optionSpecs(id) {
        return _shown(id)?.optionSpecs ?? [];
    }

    function sheetOptionSpecs(id, tabScope = false) {
        return optionSpecs(id).filter(spec => spec.settingsOnly !== true && !(tabScope && spec.cardOnly === true));
    }

    // The shell keeps what is one of the options the plugin declares.
    function setOptions(id, values, instanceId = "") {
        Bridge.act("DashRegistry", "setOptions", [String(id), JSON.parse(JSON.stringify(values ?? {})), String(instanceId)]);
    }

    function setOption(id, key, value, instanceId = "") {
        setOptions(id, {
            [key]: value
        }, instanceId);
    }

    function hasOptions(id) {
        return optionSpecs(id).length > 0;
    }

    function storedOptions(id, instanceId = "") {
        return _shown(id, instanceId)?.storedOptions ?? {};
    }

    // The shell resolves the options, so what is asked for here is which stored set: a
    // card placed more than once passes its own.
    function resolvedOptions(id, stored) {
        const all = Bridge.instanceProps;
        for (const key in all) {
            if (all[key].entryId === id && stored !== undefined && all[key].storedOptions === stored)
                return all[key].options ?? {};
        }
        return _shown(id)?.options ?? {};
    }

    function option(id, key, instanceId = "") {
        return (_shown(id, instanceId)?.options ?? {})[key];
    }

    function widgetLayout(id) {
        const value = _shown(id)?.widgetLayout;
        return Array.isArray(value) ? value : null;
    }

    // Arranging a tab's widgets is done in the shell's edit mode, which a sandbox has no part in.
    function setWidgetLayout(id, widgets) {
    }
}
