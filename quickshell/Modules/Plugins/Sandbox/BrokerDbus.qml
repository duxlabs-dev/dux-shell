pragma ComponentBehavior: Bound

import QtQuick
import qs.Services
import "../../../Common/PluginGrants.js" as PluginGrants
import "../../../Common/PluginPermissions.js" as PluginPermissions

// A plugin's D-Bus calls, for the services its dbus grants name. The calls are made by the
// shell's daemon, as the shell's own are.
QtObject {
    id: root

    // The SandboxSession this works for.
    required property var session

    readonly property int maxSubscriptions: 32
    // Subscription id -> the bus it is on, for the ones made for this plugin, and whether
    // it listens to the bus itself, which tells of every service.
    property var subscriptions: ({})
    property int subscriptionCount: 0
    property var bucket: ({})

    function _answer(request) {
        return response => {
            if (request?.pending)
                request.reply(response ?? {});
        };
    }

    function _subscribe(request, checked) {
        if (subscriptionCount >= maxSubscriptions) {
            request.fail("too many subscriptions");
            return;
        }
        // Counted before the answer, which is when a plugin could ask for the next one.
        subscriptionCount++;
        DMSService.dbusSubscribe(checked.bus, checked.sender, checked.path, checked.interface, checked.member, response => {
            const id = response?.result?.subscriptionId;
            if (response?.error || typeof id !== "string") {
                root.subscriptionCount--;
            } else if (!request?.pending) {
                // The worker went away while the daemon answered.
                root.subscriptionCount--;
                DMSService.dbusUnsubscribe(id);
                return;
            } else {
                root.subscriptions[id] = {
                    bus: checked.bus,
                    driver: checked.driver === "owner"
                };
            }
            if (request?.pending)
                request.reply(response ?? {});
        });
    }

    function _unsubscribe(request) {
        const id = request.args?.subscriptionId;
        // Its own, not a name every object has.
        if (typeof id !== "string" || !Object.prototype.hasOwnProperty.call(subscriptions, id)) {
            request.fail("not a subscription of this plugin");
            return;
        }
        delete subscriptions[id];
        subscriptionCount--;
        DMSService.dbusUnsubscribe(id, _answer(request));
    }

    function _granted(bus, names, open) {
        return open ? names : names.filter(name => PluginGrants.dbusAllowed(root.session.granted, bus, name));
    }

    function _listNames(request, checked, open) {
        DMSService.dbusListNames(checked.bus, response => {
            if (!request?.pending)
                return;
            const names = response?.result?.names;
            if (response?.error || !Array.isArray(names)) {
                request.reply(response ?? {});
                return;
            }
            request.reply({
                result: {
                    names: root._granted(checked.bus, names, open)
                }
            });
        });
    }

    // The bus's own list of names, cut down to the ones the plugin was granted.
    function _driverNames(request, checked) {
        DMSService.dbusCall(checked.bus, checked.dest, checked.path, checked.interface, checked.method, [], response => {
            if (!request?.pending)
                return;
            const names = response?.result?.values?.[0];
            if (response?.error || !Array.isArray(names)) {
                request.reply(response?.error ? response : {
                    error: "unexpected answer"
                });
                return;
            }
            request.reply({
                result: {
                    values: [root._granted(checked.bus, names, false)]
                }
            });
        });
    }

    function dropSubscriptions() {
        for (const id in subscriptions)
            DMSService.dbusUnsubscribe(id);
        subscriptions = ({});
        subscriptionCount = 0;
    }

    // True if the request was one of this broker's, answered or held.
    function handle(request) {
        if (!request.name.startsWith("dbus."))
            return false;
        const what = request.name.substring(5);
        if (!PluginGrants.takeToken(bucket, Date.now(), 1200, 120)) {
            request.fail("too many D-Bus requests");
            return true;
        }
        request.hold();
        if (what === "unsubscribe") {
            _unsubscribe(request);
            return true;
        }
        if (session.open) {
            _carry(request, what, Object.assign({}, request.args), true);
            return true;
        }
        const checked = PluginGrants.dbusRequest(session.granted, what, request.args);
        if (!checked.error) {
            _carry(request, what, checked, false);
            return true;
        }
        // The services there are, as far as they are its business.
        if (what === "listNames" && session.derived) {
            request.reply({
                result: {
                    names: []
                }
            });
            return true;
        }
        const permission = session.derived ? _missing(what, request.args) : "";
        session.ask(request, permission ? {
            permission: permission
        } : null, () => {
            const allowed = PluginGrants.dbusRequest(session.granted.concat(PluginPermissions.grants([permission]).filter(grant => grant.kind === "dbus")), what, request.args);
            if (allowed.error)
                request.fail(allowed.error);
            else
                _carry(request, what, allowed, false);
        }, () => request.fail(checked.error));
        return true;
    }

    // The permission for the service a request is about, "" if it is not about one.
    function _missing(what, args) {
        const peer = what === "subscribe" ? args?.sender : args?.dest;
        const name = peer === PluginGrants.DBUS_DRIVER ? PluginGrants.askedOfDriver(args) : peer;
        const permission = PluginPermissions.servicePermission(args?.bus, name);
        // One that is allowed already was refused for something else.
        return permission && PluginGrants.dbusAllowed(session.granted, args.bus, name) ? "" : permission;
    }

    // `open` for a plugin that is not confined: that is passed on as it asked, as it is inside
    // the shell.
    function _carry(request, what, checked, open) {
        switch (what) {
        case "call":
            if (checked.driver === "names") {
                _driverNames(request, checked);
                break;
            }
            DMSService.dbusCall(checked.bus, checked.dest, checked.path, checked.interface, checked.method, checked.args, _answer(request));
            break;
        case "getProperty":
            DMSService.dbusGetProperty(checked.bus, checked.dest, checked.path, checked.interface, checked.property, _answer(request));
            break;
        case "setProperty":
            DMSService.dbusSetProperty(checked.bus, checked.dest, checked.path, checked.interface, checked.property, checked.value, _answer(request));
            break;
        case "getAllProperties":
            DMSService.dbusGetAllProperties(checked.bus, checked.dest, checked.path, checked.interface, _answer(request));
            break;
        case "introspect":
            DMSService.dbusIntrospect(checked.bus, checked.dest, checked.path, _answer(request));
            break;
        case "listNames":
            _listNames(request, checked, open);
            break;
        case "subscribe":
            _subscribe(request, checked);
            break;
        }
    }

    // True if the message was one of this broker's.
    function message(name, data) {
        return false;
    }

    readonly property Connections signals: Connections {
        target: DMSService
        enabled: root.subscriptionCount > 0

        function onDbusSignalReceived(subscriptionId, data) {
            const subscription = root.subscriptions[subscriptionId];
            if (!subscription)
                return;
            // NameOwnerChanged names the service that came or went first.
            if (subscription.driver && !PluginGrants.dbusAllowed(root.session.granted, subscription.bus, data?.body?.[0]))
                return;
            root.session.send("dbus.signal", {
                subscriptionId: subscriptionId,
                data: data
            });
        }
    }

    // A worker that stopped, crashed or is being restarted no longer listens.
    readonly property Connections worker: Connections {
        target: root.session.sandbox

        function onRunningChanged() {
            if (!root.session.sandbox.running)
                root.dropSubscriptions();
        }
    }

    Component.onDestruction: dropSubscriptions()
}
