pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime
import qs.Services

// A plugin's launcher component, answering the shell's launcher from inside the sandbox.
// The shell's launcher expects answers at once, so every answer carries what it may ask
// about an item next: what to paste for it and which actions it has.
Scope {
    id: root

    readonly property var log: Log.scoped("Launcher")

    required property string pluginId

    readonly property int maxItems: 200
    // Made for the first question, as inside the shell.
    property QtObject launcher: null
    // The items of the newest answers, as the plugin made them: seq -> list.
    property var answers: ({})
    property var order: []

    function plain(value) {
        try {
            return JSON.parse(JSON.stringify(value ?? null));
        } catch (e) {
            return null;
        }
    }

    function call(name, args) {
        if (typeof root.launcher?.[name] !== "function")
            return undefined;
        try {
            return root.launcher[name](...args);
        } catch (e) {
            log.warn("launcher", name, "failed:", e);
            return undefined;
        }
    }

    function remember(seq, items) {
        answers[seq] = items;
        order.push(seq);
        while (order.length > 8)
            delete answers[order.shift()];
    }

    // The cards of the plugin's live section, and what the launcher shows them under. A card
    // of the plugin's own making cannot cross, so none has more to it to expand.
    function answerSection(seq, query) {
        const items = answer(seq, query, "getSectionItems");
        for (const item of items)
            delete item.expandable;
        Bridge.send("launcher.items", {
            plugin: root.pluginId,
            seq: seq,
            query: query,
            items: items,
            section: {
                title: String(launcher?.sectionTitle ?? ""),
                icon: String(launcher?.sectionIcon ?? ""),
                priority: launcher?.sectionPriority,
                when: launcher?.sectionWhen,
                maxCards: launcher?.sectionMaxCards
            }
        });
    }

    function answerItems(seq, query) {
        Bridge.send("launcher.items", {
            plugin: root.pluginId,
            seq: seq,
            query: query,
            items: answer(seq, query, "getItems"),
            categories: plain(call("getCategories", [])) ?? []
        });
    }

    function answer(seq, query, getter) {
        const made = call(getter, [query]);
        const items = Array.isArray(made) ? made.slice(0, maxItems) : [];
        remember(seq, items);
        const hasPasteArgs = typeof launcher?.getPasteArgs === "function";
        const hasPasteText = typeof launcher?.getPasteText === "function";
        const hasActions = typeof launcher?.getContextMenuActions === "function";
        const out = [];
        for (let i = 0; i < items.length; i++) {
            const item = plain(items[i]);
            if (!item || typeof item !== "object")
                continue;
            const extra = {
                index: i
            };
            if (hasPasteArgs)
                extra.pasteArgs = plain(call("getPasteArgs", [items[i]]));
            else if (hasPasteText)
                extra.pasteText = plain(call("getPasteText", [items[i]]));
            if (hasActions) {
                const actions = call("getContextMenuActions", [items[i]]);
                extra.actions = Array.isArray(actions) ? actions.slice(0, 16).map(action => ({
                            text: String(action?.text ?? ""),
                            icon: String(action?.icon ?? "")
                        })) : [];
            }
            item._sandbox = extra;
            out.push(item);
        }
        return out;
    }

    function original(data) {
        const items = answers[data.seq];
        const item = items ? items[data.index] : undefined;
        return item !== undefined ? item : data.item;
    }

    Connections {
        target: Bridge

        function onLauncherRequest(pluginId, data) {
            if (pluginId !== root.pluginId)
                return;
            root.launcher = PluginService.ensureLauncherInstance(root.pluginId);
            switch (data?.op) {
            case "query":
                root.answerItems(data.seq, String(data.query ?? ""));
                return;
            case "section":
                root.answerSection(data.seq, String(data.query ?? ""));
                return;
            case "execute":
                root.call("executeItem", [root.original(data)]);
                return;
            case "action":
                {
                    const actions = root.call("getContextMenuActions", [root.original(data)]);
                    const action = Array.isArray(actions) ? actions[data.action] : null;
                    if (typeof action?.action === "function")
                        action.action();
                    return;
                }
            case "category":
                root.call("setCategory", [data.id]);
                Bridge.send("launcher.changed", {
                    plugin: root.pluginId
                });
                return;
            }
        }
    }

    Connections {
        target: root.launcher
        ignoreUnknownSignals: true

        function onItemsChanged() {
            Bridge.send("launcher.changed", {
                plugin: root.pluginId
            });
        }
    }
}
