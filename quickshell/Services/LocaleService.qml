pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common

Singleton {
    id: root
    readonly property var log: Log.scoped("LocaleService")

    readonly property bool available: DMSService.isConnected && DMSService.capabilities.includes("locale")

    property int refCount: 0

    property var locale: ({})
    // A setVariable merge into the pre-load {} would drop LANG.
    property bool loaded: false
    property var locales: []
    property int pending: 0
    readonly property bool busy: pending > 0

    onRefCountChanged: syncSubscription()
    onAvailableChanged: syncSubscription()

    function syncSubscription() {
        const subscribed = DMSService.activeSubscriptions.includes("locale");
        const wanted = refCount > 0 && available;
        if (wanted && !subscribed) {
            DMSService.addSubscription("locale");
            getState();
            return;
        }
        if (wanted || !subscribed)
            return;
        DMSService.removeSubscription("locale");
        locales = [];
        loaded = false;
    }

    Connections {
        target: DMSService

        function onLocaleStateUpdate(data) {
            root.updateState(data);
        }
    }

    readonly property var categories: ["LC_CTYPE", "LC_NUMERIC", "LC_TIME", "LC_COLLATE", "LC_MONETARY", "LC_MESSAGES", "LC_PAPER", "LC_NAME", "LC_ADDRESS", "LC_TELEPHONE", "LC_MEASUREMENT", "LC_IDENTIFICATION"]
    readonly property var sessionLocale: {
        const env = {};
        for (const name of ["LANG", "LC_ALL"].concat(categories))
            env[name] = Quickshell.env(name) || "";
        return env;
    }
    // Compares effective values, since setVariable clears a category by setting it equal to LANG.
    readonly property bool changedSinceLogin: {
        if (!loaded)
            return false;
        const lang = locale.LANG ?? "";
        if ((sessionLocale.LC_ALL || sessionLocale.LANG) !== lang)
            return true;
        return categories.some(name => (sessionLocale.LC_ALL || sessionLocale[name] || sessionLocale.LANG) !== (locale[name] || lang));
    }

    function updateState(data) {
        locale = data.locale || {};
        loaded = true;
    }

    function getState() {
        if (!available)
            return;
        DMSService.sendRequest("locale.getState", null, response => {
            if (response.result)
                root.updateState(response.result);
        });
    }

    function loadLocales() {
        if (!available || locales.length > 0)
            return;
        DMSService.sendRequest("locale.listLocales", null, response => {
            if (response.error) {
                root.log.warn("locale.listLocales failed: " + response.error);
                return;
            }
            root.locales = response.result || [];
        });
    }

    // localed keeps variables left out and rejects empty values or a LANGUAGE list, so one is only cleared by
    // setting it equal to LANG. LANGUAGE is left out unless it is being cleared, to not resend a list it refuses.
    function setVariable(name, value, onError) {
        if (!loaded) {
            root.log.warn("setVariable before the locale state loaded, ignored: " + name);
            return;
        }
        const vars = Object.assign({}, locale);
        delete vars.LANGUAGE;
        vars[name] = value;
        const lang = vars.LANG ?? "";
        if (value === "" && name.startsWith("LC_")) {
            if (lang === "")
                return;
            vars[name] = lang;
        }
        // LANGUAGE outranks LANG for translations, so a kept one would leave the old language in place.
        if (name === "LANG" && locale.LANGUAGE && value !== "")
            vars.LANGUAGE = value;
        setLocale(vars, onError);
    }

    function setLocale(vars, onError) {
        pending++;
        // wait for 5 minutes, same as polkit prompt expiry time
        DMSService.sendRequest("locale.setLocale", {
            "locale": vars
        }, response => {
            if (response.error) {
                root.log.warn("locale.setLocale failed: " + response.error);
                ToastService.showError(I18n.tr("Could not change the system locale", "toast title when a system locale change is rejected"), response.error);
            }
            // Stay busy until the cache is fresh: the next change merges into it, and a stale one would undo this change.
            DMSService.sendRequest("locale.getState", null, state => {
                pending--;
                if (state.result)
                    root.updateState(state.result);
            }, 5000);
            // Last, since it throws when the page that asked is already gone.
            if (response.error)
                onError?.();
        }, 300000);
    }
}
