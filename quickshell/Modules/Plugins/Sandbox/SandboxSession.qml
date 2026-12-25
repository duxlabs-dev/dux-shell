pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import "../../../Common/Format.js" as Format
import "../../../Common/PluginGrants.js" as PluginGrants

// One plugin that runs outside of the shell: where the shell shows it, and what its worker
// reports of it. The worker itself may be shared with other plugins; see SandboxWorker.
QtObject {
    id: root

    readonly property var log: Log.scoped("PluginSandbox")

    required property string pluginId
    required property string pluginName
    // The shell singletons the plugin's code mentions.
    required property var uses
    // Changes when the plugin's files do.
    required property string stamp
    // Where its code really is, which is how its worker knows it.
    required property string codeDir
    // Whether its translations are files of its own, which the worker may be shown.
    required property bool translated
    // Whether it has something to do that nobody asks it for: a daemon, or a startup check.
    required property bool standing
    // The SandboxWorker it runs in.
    required property var worker

    readonly property bool needed: standing || launched || Object.keys(instances).length > 0
    // Whether the launcher has asked it for something. It may keep what it was asked, so it
    // stays from then on, as a launcher inside the shell does.
    property bool launched: false

    readonly property var sandbox: worker.sandbox
    readonly property bool ready: worker.ready
    readonly property bool open: worker.open
    readonly property var refused: worker.refused

    // Instance id -> where the shell shows it; instance id -> what the worker reports for it.
    property var instances: ({})
    property var instanceStates: ({})
    // What of it the user opened and has not closed, which closes if the plugin starts again: a
    // popout, a detail page.
    property var _places: ({})
    readonly property bool showing: Object.keys(_places).length > 0
    // The last report for each kind of instance. A new instance starts from it: the shell asks
    // what a plugin's widget has (a popout, a detail page) the moment it creates one.
    property var kindStates: ({})
    property string failure: ""
    // Why the plugin's own settings page could not be shown, if it could not.
    property string settingsError: ""

    // `section` is null for results, and what the plugin's live section looks like for its cards.
    signal launcherItems(int seq, string query, var items, var categories, var section)
    signal launcherChanged
    signal popoutCloseRequested(string instanceId)
    // Something the worker says about one instance, for the stand-in that shows it. The
    // stand-in checks what it is given.
    signal instanceMessage(string instanceId, string name, var data)
    // The worker runs the plugin: its startup check, if it has one, let it.
    signal started
    signal failed(string reason)
    signal startupFailed(var result)
    signal settingRequested(string key, var value)
    signal stateRequested(string key, var value, bool remove)

    // Whether there is something in it for `dms ipc call plugins toggle`. A launcher is only
    // made when it is asked for, and has its say then.
    property bool toggles: !!PluginService.availablePlugins[pluginId]?.componentPaths?.launcher

    // To the worker, about this plugin.
    function send(name, data) {
        if (name === "launcher" || name === "toggle") {
            launched = true;
            if (data?.op === "query" || data?.op === "section")
                _asked[data.op] = data.seq;
        }
        worker.send(name, {
            plugin: pluginId,
            data: data ?? null
        });
    }

    function setInstance(id, props) {
        const next = Object.assign({}, instances);
        next[id] = props;
        instances = next;
        worker.send("instance.set", {
            plugin: pluginId,
            id: id,
            props: props
        });
    }

    function removeInstance(id) {
        if (!(id in instances))
            return;
        const next = Object.assign({}, instances);
        delete next[id];
        instances = next;
        for (const place of Object.keys(_places).filter(place => place.startsWith(id + "\n")))
            _place(place, false);
        const states = Object.assign({}, instanceStates);
        delete states[id];
        instanceStates = states;
        worker.send("instance.remove", {
            id: id
        });
    }

    function _place(place, open) {
        if (place in _places === open)
            return;
        const next = Object.assign({}, _places);
        delete next[place];
        _places = open ? Object.assign(next, {
            [place]: true
        }) : next;
    }

    function sendEvent(id, name, data) {
        if (name === "open" || name === "close")
            _place(id + "\n" + data?.name, name === "open");
        worker.send("instance.event", {
            id: id,
            name: name,
            data: data ?? null
        });
    }

    function _text(value, limit) {
        return worker._text(value, limit);
    }

    // What a worker says went wrong is shown where the shell shows its own errors, some of
    // which draw markup: it is text, so nothing in it begins a tag or an entity.
    function _said(value, limit) {
        const text = _text(value, limit).replace(/</g, "\u2039").replace(/&/g, "\uFF06");
        return worker.linked ? text : PluginGrants.withoutLinks(text);
    }

    function _color(value) {
        return worker._color(value);
    }

    function _number(value, low, high, fallback) {
        return worker._number(value, low, high, fallback);
    }

    function _sized(value) {
        return worker._sized(value);
    }

    // The worker's report for one instance, reduced to what the shell draws from.
    function _state(kind, raw) {
        const s = raw && typeof raw === "object" ? raw : {};
        switch (kind) {
        case "desktop":
            return _desktopState(s);
        case "dash":
        case "dashCard":
            return _dashState(s);
        case "settings":
            return _settingsState(s);
        }
        return _widgetState(s);
    }

    function _desktopState(s) {
        return {
            minWidth: _number(s.minWidth, 20, 4096, 100),
            minHeight: _number(s.minHeight, 20, 4096, 100),
            defaultWidth: _number(s.defaultWidth, 20, 4096, 0),
            defaultHeight: _number(s.defaultHeight, 20, 4096, 0),
            forceSquare: s.forceSquare === true,
            resizable: s.resizable !== false,
            acceptsKeyboardFocus: s.acceptsKeyboardFocus === true
        };
    }

    function _dashState(s) {
        const actions = Array.isArray(s.menuActions) ? s.menuActions.slice(0, 16) : [];
        return {
            implicitHeight: _number(s.implicitHeight, 0, 8192, 0),
            clickable: s.clickable === true,
            opensTab: s.opensTab !== false,
            blocksTabNavigation: s.blocksTabNavigation === true,
            menuActions: actions.map(action => ({
                        label: _text(action?.label, 64),
                        iconName: _text(action?.iconName, 64),
                        enabled: action?.enabled !== false
                    }))
        };
    }

    function _settingsState(s) {
        return {};
    }

    function _widgetState(s) {
        return {
            pillIcon: _text(s.pillIcon, 64),
            pillText: _text(s.pillText),
            pillActive: s.pillActive === true,
            pillSpinning: s.pillSpinning === true,
            pillIconColor: _color(s.pillIconColor),
            pillTextColor: _color(s.pillTextColor),
            customPill: s.customPill === true,
            hasPopout: s.hasPopout === true,
            popoutWidth: Number.isFinite(s.popoutWidth) ? Math.max(120, Math.min(1200, s.popoutWidth)) : 400,
            popoutHeight: _number(s.popoutHeight, 0, 2000, 0),
            hasAttached: s.hasAttached === true,
            dropAction: s.dropAction === true,
            layerNamespace: /^[a-zA-Z0-9_-]{1,32}$/.test(s.layerNamespace) ? s.layerNamespace : "plugin",
            hasCcExpanded: s.hasCcExpanded === true,
            ccExpandedMinimumHeight: _number(s.ccExpandedMinimumHeight, 0, 1000, Theme.listItemHeight),
            hasCcDetail: s.hasCcDetail === true,
            ccDetailHeight: _number(s.ccDetailHeight, 0, 2000, 250),
            clickAction: s.clickAction === true,
            rightClickAction: s.rightClickAction === true,
            middleClickAction: s.middleClickAction === true,
            wheelAction: s.wheelAction === true,
            visible: s.visible !== false,
            ccIcon: _text(s.ccIcon, 64),
            ccPrimaryText: _text(s.ccPrimaryText),
            ccSecondaryText: _text(s.ccSecondaryText),
            ccIsActive: s.ccIsActive === true,
            ccIsToggle: s.ccIsToggle !== false
        };
    }

    readonly property int maxKeys: 512
    readonly property int maxSettings: 512 * 1024
    readonly property int maxState: 4 * 1024 * 1024
    property var _storeBucket: ({})

    // Why one more value is too much for what is kept already, or "". A plugin's values are
    // each held to a size; this holds all of them together, and how often it writes: the
    // shell copies and saves them on the thread that draws it.
    function _overfull(kept, key, value, limit) {
        if (!PluginGrants.takeToken(_storeBucket, Date.now(), 1200, 200))
            return "too many writes";
        return PluginGrants.overfull(kept, {
            [key]: value
        }, maxKeys, limit);
    }

    // Whether one of its desktop widgets may keep one more value of its own.
    function takesConfig(config, key, value) {
        const full = open ? "" : _overfull(config, key, value, maxSettings);
        if (full)
            log.warn(pluginId, "could not save", key, "of a desktop widget:", full);
        return full === "";
    }

    function _settingsSet(request) {
        const key = request.args?.key;
        if (typeof key !== "string" || !/^[a-zA-Z][a-zA-Z0-9_]{0,63}$/.test(key) || PluginService.reservedSettings.indexOf(key) !== -1 || !_sized(request.args.value) || (key === "variants" && !_variants(request.args.value))) {
            request.fail("not a setting this plugin can store");
            return;
        }
        const full = open ? "" : _overfull(SettingsData.getPluginSettingsForPlugin(pluginId), key, request.args.value, maxSettings);
        if (full) {
            request.fail(full);
            return;
        }
        settingRequested(key, request.args.value);
        request.reply();
    }

    // Variants name widgets the shell lists, so their shape is the shell's to check.
    function _variants(value) {
        return Array.isArray(value) && value.length <= 32 && value.every(variant => variant && typeof variant === "object" && typeof variant.id === "string" && /^[a-zA-Z0-9_-]{1,64}$/.test(variant.id) && typeof variant.name === "string");
    }

    // The questions the launcher last asked, until each is answered: "query" for results and
    // "section" for the cards of a live section -> seq.
    property var _asked: ({})
    // The launcher's items as the worker last gave them, for each of the two, with the files
    // that their pictures of the plugin's own are.
    property var _shown: ({})
    // The other pictures: address -> the file the shell's daemon fetched it to, "" for one it
    // could not fetch.
    property var _pictures: ({})
    property var _pictureAsked: ({})
    property var _pictureQueue: []
    property var _pictureBucket: ({})
    property int _pictureFetches: 0
    property Timer _pictureArrived: Timer {
        interval: 150
        onTriggered: Object.values(root._shown).forEach(root._show)
    }

    function _show(shown) {
        if (!shown.files)
            return;
        const missing = [];
        launcherItems(shown.seq, shown.query, shown.items.map(item => PluginGrants.localPictures(item, Object.assign({}, _pictures, shown.files), missing)), shown.categories, shown.section);
        for (const address of missing) {
            if (_pictureAsked[address] || address.startsWith("/"))
                continue;
            _pictureAsked[address] = true;
            _pictureQueue.push({
                kind: shown.kind,
                address: address
            });
        }
        _fetchPictures();
    }

    // Shows the answer once it is known where the files it names lead.
    function _resolvePictures(shown, roots) {
        const missing = [];
        for (const item of shown.items)
            PluginGrants.localPictures(item, {}, missing);
        const paths = missing.filter(path => path.startsWith("/")).slice(0, 256);
        const show = files => {
            if (_shown[shown.kind] !== shown)
                return;
            shown.files = files;
            _show(shown);
        };
        if (paths.length === 0) {
            show({});
            return;
        }
        Proc.runCommand(null, PluginGrants.resolveCommand(roots, paths), output => show(PluginGrants.resolved(output, roots, paths)), 0);
    }

    function _fetchPictures() {
        while (_pictureFetches < 6 && _pictureQueue.length > 0) {
            const address = _pictureQueue.shift().address;
            if (!PluginGrants.takeToken(_pictureBucket, Date.now(), 600, 120)) {
                delete _pictureAsked[address];
                continue;
            }
            _pictureFetches++;
            DMSService.sendRequest("plugins.picture", {
                url: address,
                hosts: PluginGrants.networkHosts(worker.granted)
            }, response => {
                if (!root)
                    return;
                root._pictureFetches--;
                delete root._pictureAsked[address];
                if (Object.keys(root._pictures).length >= 500)
                    root._pictures = ({});
                root._pictures[address] = response.error ? "" : String(response.result?.path ?? "");
                if (root._pictures[address])
                    root._pictureArrived.start();
                root._fetchPictures();
            }, 20000);
        }
    }

    property string _builtInSent: ""

    // Only when it changed: the shell's settings say so for every plugin's entry at once.
    function sendBuiltIn(own) {
        const text = JSON.stringify(own);
        if (text === _builtInSent)
            return;
        _builtInSent = text;
        send("builtin", own);
    }

    // The entry the shell's settings keep under this plugin's own id, and no other.
    function _builtInSet(request) {
        const key = request.args?.key;
        if (typeof key !== "string" || !/^[a-zA-Z][a-zA-Z0-9_]{0,63}$/.test(key) || !_sized(request.args.value)) {
            request.fail("not a value this plugin can store");
            return;
        }
        // The shell draws some of these as markup. From a plugin that may not reach the network,
        // markup that makes the shell fetch something, or a link, would be a way to.
        const value = !open && typeof request.args.value === "string" ? Format.textMarkup(request.args.value, PluginGrants.networkHosts(worker.granted).length > 0) : request.args.value;
        const full = open ? "" : _overfull(SettingsData.builtInPluginSettings[pluginId] ?? {}, key, value, maxSettings);
        if (full) {
            request.fail(full);
            return;
        }
        SettingsData.setBuiltInPluginSetting(pluginId, key, value);
        request.reply();
    }

    function _stateSet(request, remove) {
        const key = request.args?.key;
        if (typeof key !== "string" || key.length === 0 || key.length > 64 || (!remove && !_sized(request.args.value))) {
            request.fail("not state this plugin can store");
            return;
        }
        if (!open && !remove) {
            const kept = {};
            for (const name of PluginService.pluginStateKeys(pluginId))
                kept[name] = PluginService.loadPluginState(pluginId, name, null);
            const full = _overfull(kept, key, request.args.value, maxState);
            if (full) {
                request.fail(full);
                return;
            }
        }
        stateRequested(key, remove ? undefined : request.args.value, remove);
        request.reply();
    }

    // A request of the worker's to keep something under this plugin's name.
    function store(request) {
        switch (request.name) {
        case "settings.set":
            _settingsSet(request);
            return;
        case "state.set":
            _stateSet(request, false);
            return;
        case "state.remove":
            _stateSet(request, true);
            return;
        case "builtin.set":
            _builtInSet(request);
            return;
        }
    }

    // How the launcher shows the plugin's live section.
    function _section(raw) {
        return {
            title: _text(raw.title, 64),
            icon: _text(raw.icon, 64),
            priority: _number(raw.priority, 0, 100, 1.5),
            when: raw.when === "empty" || raw.when === "always" ? raw.when : undefined,
            maxCards: Number.isInteger(raw.maxCards) && raw.maxCards > 0 ? raw.maxCards : 0
        };
    }

    function _launcherAnswer(data) {
        const section = data?.section && typeof data.section === "object" ? _section(data.section) : null;
        const kind = section ? "section" : "query";
        // Only an answer, and one to each question: what it names is fetched.
        if (!Number.isInteger(data?.seq) || !Array.isArray(data.items) || (!open && data.seq !== _asked[kind]))
            return;
        delete _asked[kind];
        const query = _text(data.query, 1024);
        const items = data.items.slice(0, 200);
        const categories = Array.isArray(data.categories) ? data.categories.slice(0, 64) : [];
        if (open) {
            launcherItems(data.seq, query, items, categories, section);
            return;
        }
        const roots = [codeDir].concat(worker.launch.pathRoots, worker.launch.pictureRoots ?? []);
        const shown = _shown[kind] = {
            kind: kind,
            seq: data.seq,
            query: query,
            items: items.map(item => PluginGrants.launcherItem(item, worker.granted, roots)).filter(Boolean),
            categories: categories.map(PluginGrants.launcherCategory).filter(Boolean),
            section: section,
            files: null
        };
        // Pictures of an answer that is no longer shown are not worth fetching.
        for (const waiting of _pictureQueue) {
            if (waiting.kind === kind)
                delete _pictureAsked[waiting.address];
        }
        _pictureQueue = _pictureQueue.filter(waiting => waiting.kind !== kind);
        _resolvePictures(shown, roots);
    }

    // What the worker says about this plugin or one of its instances.
    function told(name, data) {
        switch (name) {
        case "instance.state":
            {
                const kind = instances[data.id].kind;
                const state = _state(kind, data.state);
                instanceStates = Object.assign({}, instanceStates, {
                    [data.id]: state
                });
                kindStates = Object.assign({}, kindStates, {
                    [kind]: state
                });
                return;
            }
        case "instance.closePopout":
            popoutCloseRequested(data.id);
            return;
        case "instance.message":
            if (typeof data.name === "string")
                instanceMessage(data.id, data.name.slice(0, 64), data.data ?? null);
            return;
        case "launcher.items":
            _launcherAnswer(data);
            return;
        case "variant.removed":
            if (typeof data?.id === "string" && /^[a-zA-Z0-9_-]{1,64}$/.test(data.id))
                PluginService.removeWidgetFromDankBar(pluginId + ":" + data.id);
            return;
        case "launcher.changed":
            launcherChanged();
            return;
        case "started":
            toggles = data.toggles === true;
            started();
            return;
        case "startup.failed":
            startupFailed({
                title: _said(data?.title, 200),
                details: _said(data?.details, 2000)
            });
            return;
        case "failed":
            // A settings page that does not load is no reason to stop the plugin.
            if (data?.surface === "settings") {
                settingsError = _said(data.error, 2000) || "the settings page could not be loaded";
                log.warn(pluginId, "failed to load its settings page:", settingsError);
                return;
            }
            failure = _said(data?.error, 2000) || "the plugin could not be loaded";
            log.error(pluginId, "failed to load", _text(data?.surface, 32), failure);
            failed(failure);
            return;
        }
    }
}
