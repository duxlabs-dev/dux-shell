import QtQuick
import qs.Common
import qs.Services
import "../../../Common/PluginGrants.js" as PluginGrants

// The launcher's view of a sandboxed launcher plugin. The launcher asks and expects an answer
// at once, so this hands back what the worker last said and asks it again.
Item {
    id: root

    property string pluginId: ""
    property var pluginService: null
    readonly property var session: PluginSandboxService.sessions[pluginId] ?? null

    property var categories: []
    property int seq: 0

    // What the launcher shows the plugin's live section under.
    property string sectionTitle: ""
    property string sectionIcon: ""
    property real sectionPriority: 1.5
    property var sectionWhen
    property int sectionMaxCards: 0

    signal itemsChanged

    // One of the two things a launcher is asked for: results, or the cards of its section.
    component Asked: QtObject {
        id: asked

        required property string op
        property string answeredQuery: "\u0000"
        property string askedQuery: "\u0000"
        property var items: []
        property int seq: 0

        function get(query) {
            const text = String(query ?? "");
            if (text !== answeredQuery && text !== askedQuery)
                ask(text);
            return items;
        }

        function ask(query) {
            if (!root.session)
                return;
            askedQuery = query;
            seq = ++root.seq;
            root.session.send("launcher", {
                op: op,
                seq: seq,
                query: query
            });
        }

        function answer(query, made) {
            answeredQuery = query;
            askedQuery = "\u0000";
            for (const item of made) {
                if (item?._sandbox)
                    item._sandbox.seq = seq;
            }
            items = made;
        }

        function again() {
            const query = answeredQuery;
            answeredQuery = "\u0000";
            if (query !== "\u0000")
                ask(query);
        }
    }

    Asked {
        id: results
        op: "query"
    }

    Asked {
        id: cards
        op: "section"
    }

    function getItems(query) {
        return results.get(query);
    }

    function getSectionItems(query) {
        return cards.get(query);
    }

    function _ref(item, extra) {
        return Object.assign({
            seq: item?._sandbox?.seq ?? -1,
            index: item?._sandbox?.index ?? -1,
            item: item
        }, extra);
    }

    function executeItem(item) {
        session?.send("launcher", _ref(item, {
            op: "execute"
        }));
    }

    // What the launcher runs to paste an item is run by the shell, as the user. A plugin
    // that may run commands names it; from any other, only putting text on the clipboard
    // is taken, and the shell writes that command itself.
    function getPasteArgs(item) {
        const args = item?._sandbox?.pasteArgs;
        // The launcher asks only for this where it is there, so it speaks for getPasteText too.
        if (args === undefined || args === null) {
            const own = getPasteText(item);
            return typeof own === "string" && own !== "" && own.length <= 65536 ? [Proc.dmsBin, "cl", "copy", "--", own] : null;
        }
        if (!Array.isArray(args) || args.length === 0 || args.length > 64 || args.some(arg => typeof arg !== "string"))
            return null;
        if (session?.open)
            return args;
        const text = PluginGrants.clipboardCommand(args)?.text;
        return typeof text === "string" && text.length <= 65536 ? [Proc.dmsBin, "cl", "copy", "--", text] : null;
    }

    function getPasteText(item) {
        return item?._sandbox?.pasteText ?? null;
    }

    function getContextMenuActions(item) {
        const actions = item?._sandbox?.actions;
        if (!Array.isArray(actions))
            return [];
        return actions.map((action, index) => ({
                    text: action.text,
                    icon: action.icon,
                    action: () => root.session?.send("launcher", root._ref(item, {
                            op: "action",
                            action: index
                        }))
                }));
    }

    function getCategories() {
        return categories;
    }

    function setCategory(id) {
        session?.send("launcher", {
            op: "category",
            id: id
        });
    }

    Connections {
        target: root.session

        function onLauncherItems(seq, query, items, categories, section) {
            const asked = section ? cards : results;
            if (seq !== asked.seq)
                return;
            asked.answer(query, items);
            if (section) {
                root.sectionTitle = section.title;
                root.sectionIcon = section.icon;
                root.sectionPriority = section.priority;
                root.sectionWhen = section.when;
                root.sectionMaxCards = section.maxCards;
            } else {
                root.categories = categories;
            }
            root.itemsChanged();
            root.pluginService?.requestLauncherUpdate(root.pluginId);
        }

        // The plugin's results changed on its own, so the next question is new again.
        function onLauncherChanged() {
            results.again();
            cards.again();
        }
    }
}
