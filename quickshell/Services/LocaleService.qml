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

    // What the running session started with. Kept across unsubscribes, since the session only picks up changes on its next login.
    property var sessionLocale: null
    readonly property bool changedSinceLogin: {
        if (!sessionLocale)
            return false;
        const names = new Set(Object.keys(sessionLocale).concat(Object.keys(locale)));
        for (const name of names) {
            if ((sessionLocale[name] ?? "") !== (locale[name] ?? ""))
                return true;
        }
        return false;
    }

    function updateState(data) {
        locale = data.locale || {};
        if (!sessionLocale)
            sessionLocale = locale;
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
    function setVariable(name, value) {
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
        setLocale(vars);
    }

    function setLocale(vars) {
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
        }, 300000);
    }
}
