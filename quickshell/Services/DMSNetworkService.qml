pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services

Singleton {
    id: root
    readonly property var log: Log.scoped("DMSNetworkService")

    property bool networkAvailable: false
    property string backend: ""

    property string networkStatus: "disconnected"
    property string primaryConnection: ""

    property string ethernetIP: ""
    property string ethernetInterface: ""
    property bool ethernetConnected: false
    property string ethernetConnectionUuid: ""
    property var ethernetDevices: []

    property var wiredConnections: []

    property string cellularIP: ""
    property string cellularInterface: ""
    property bool cellularConnected: false
    property bool cellularEnabled: true
    property bool cellularHardwareEnabled: true
    property string cellularConnectionUuid: ""
    property var cellularDevices: []
    property var cellularConnections: []

    readonly property var activeCellularDevice: {
        const devices = cellularDevices || [];
        for (const device of devices) {
            if (device.connected) {
                return device;
            }
        }
        return devices.length > 0 ? devices[0] : null;
    }
    readonly property int cellularSignalStrength: activeCellularDevice?.signalQuality ?? 0
    readonly property string cellularAccessTech: activeCellularDevice?.accessTech ?? ""
    readonly property bool cellularAvailable: (cellularDevices?.length ?? 0) > 0
    readonly property string cellularSignalIcon: {
        if (!cellularAvailable || !cellularEnabled || !cellularHardwareEnabled) {
            return "signal_cellular_off";
        }
        // Daemons older than the ModemManager metrics don't send signalQuality.
        if (activeCellularDevice.signalQuality === undefined) {
            return "network_cell";
        }
        if (cellularSignalStrength >= 80) {
            return "signal_cellular_4_bar";
        }
        if (cellularSignalStrength >= 60) {
            return "signal_cellular_3_bar";
        }
        if (cellularSignalStrength >= 40) {
            return "signal_cellular_2_bar";
        }
        if (cellularSignalStrength >= 20) {
            return "signal_cellular_1_bar";
        }
        return "signal_cellular_0_bar";
    }

    property string wifiIP: ""
    property string wifiInterface: ""
    property bool wifiConnected: false
    property bool wifiEnabled: true
    property string wifiConnectionUuid: ""
    property string wifiDevicePath: ""
    property string activeAccessPointPath: ""
    property var wifiDevices: []
    property string wifiDeviceOverride: SessionData.wifiDeviceOverride || ""
    property string connectingDevice: ""

    property string currentWifiSSID: ""
    property int wifiSignalStrength: 0
    property var wifiNetworks: []
    property var savedConnections: []
    property var ssidToConnectionName: ({})
    // NetworkManager can report Wi-Fi as enabled without an adapter.
    readonly property bool wifiOn: wifiConnected || (wifiDevices.length > 0 && (wifiEnabled || wifiToggling))
    property var wifiSignalIcon: {
        if (isConnecting) {
            return "wifi";
        }
        if (!wifiOn) {
            return "wifi_off";
        }
        if (!wifiConnected) {
            return "wifi";
        }
        if (wifiSignalStrength >= 50) {
            return "wifi";
        }
        if (wifiSignalStrength >= 25) {
            return "wifi_2_bar";
        }
        return "wifi_1_bar";
    }

    readonly property string userPreference: SettingsData.networkPreference
    property bool isConnecting: false
    property string connectingSSID: ""
    property string connectionError: ""

    property bool isScanning: false
    property bool wifiScannedOnce: false
    onWifiEnabledChanged: {
        if (!wifiEnabled)
            wifiScannedOnce = false;
    }
    property bool autoScan: false

    property bool wifiAvailable: true
    property bool wifiToggling: false
    property bool cellularToggling: false
    property bool changingPreference: false
    property string targetPreference: ""
    property var savedWifiNetworks: []
    readonly property int savedWifiStateApiVersion: 26
    readonly property int hotspotApiVersion: 28
    readonly property int connectionEditorApiVersion: 42
    property bool backendConnectionEditorSupported: false
    readonly property bool connectionEditorSupported: DMSService.isConnected && networkAvailable && DMSService.apiVersion >= connectionEditorApiVersion && backendConnectionEditorSupported
    readonly property bool connectivitySupported: connectionEditorSupported
    property string connectivity: "unknown"
    property bool connectivityCheckEnabled: false
    property bool connectivityCheckAvailable: false
    property string connectivityCheckUri: ""
    readonly property bool connectivityPortal: connectivitySupported && connectivityCheckEnabled && connectivity === "portal"
    property string externalConnectionEditor: ""
    property bool externalConnectionEditorProbed: false
    property int connectionProfilesRevision: 0
    readonly property bool ethernetDeviceConnectSupported: DMSService.apiVersion >= connectionEditorApiVersion
    property bool backendHotspotSupported: false
    property bool backendHotspotAvailable: false
    property bool backendHotspotConfigured: false
    property bool backendHotspotEnabled: false
    property bool backendHotspotActivating: false
    property bool backendHotspotSecured: false
    property string backendHotspotSSID: ""
    property string backendHotspotDevice: ""
    property string backendHotspotBand: ""
    property string backendHotspotLastError: ""
    readonly property bool hotspotSupported: DMSService.isConnected && networkAvailable && DMSService.apiVersion >= hotspotApiVersion && backendHotspotSupported
    readonly property bool hotspotAvailable: hotspotSupported && backendHotspotAvailable
    readonly property bool hotspotConfigured: hotspotSupported && backendHotspotConfigured
    readonly property bool hotspotEnabled: hotspotSupported && backendHotspotEnabled
    readonly property bool hotspotActivating: hotspotSupported && backendHotspotActivating
    readonly property bool hotspotSecured: hotspotSupported && backendHotspotSecured
    readonly property bool hotspotWouldDisconnectWifi: hotspotSupported && !hotspotEnabled && !hotspotActivating && hotspotTargetWouldDisconnectWifi(backendHotspotDevice, backendHotspotBand)
    readonly property string hotspotSSID: hotspotSupported ? backendHotspotSSID : ""
    readonly property string hotspotDevice: hotspotSupported ? backendHotspotDevice : ""
    readonly property string hotspotBand: hotspotSupported ? backendHotspotBand : ""
    property int hotspotChannel: 0
    property string hotspotAddress: ""
    property string hotspotUuid: ""
    property string hotspotSecurity: ""
    property bool hotspotHidden: false
    readonly property bool hotspotExtendedSupported: hotspotSupported && DMSService.apiVersion >= connectionEditorApiVersion
    property bool hotspotBusy: false
    property string hotspotError: ""
    property string connectionStatus: ""
    property string lastConnectionError: ""
    property bool passwordDialogShouldReopen: false
    property bool autoRefreshEnabled: false
    property string wifiPassword: ""
    property string forgetSSID: ""

    property var vpnProfiles: []
    property var vpnActive: []
    property bool vpnAvailable: false
    property bool vpnIsBusy: false
    property string lastConnectedVpnUuid: ""
    property string pendingVpnUuid: ""
    property var vpnBusyStartTime: 0
    property string vpnError: ""
    property string vpnErrorUuid: ""
    property string vpnConnectRequest: ""
    property string vpnBrowserLoginUuid: ""
    property int vpnRequestSeq: 0
    readonly property string connectingVpnUuid: vpnBrowserLoginUuid || (vpnActive.find(v => v.state === "activating")?.uuid ?? "")
    readonly property bool vpnConnecting: connectingVpnUuid !== ""

    property var profiles: {
        const mergedProfiles = vpnProfiles ? vpnProfiles.slice() : [];
        const seen = new Set();

        for (const profile of mergedProfiles) {
            if (profile?.uuid)
                seen.add("uuid:" + profile.uuid);
            if (profile?.name)
                seen.add("name:" + profile.name);
        }

        for (const active of vpnActive || []) {
            const entryUuid = active?.uuid || active?.name || "";
            const uuidKey = active?.uuid ? "uuid:" + active.uuid : "";
            const nameKey = active?.name ? "name:" + active.name : "";

            if ((uuidKey && seen.has(uuidKey)) || (!uuidKey && nameKey && seen.has(nameKey)))
                continue;

            mergedProfiles.unshift({
                uuid: entryUuid,
                name: active?.name || I18n.tr("Active VPN"),
                serviceType: active?.serviceType || "",
                type: active?.type || "",
                typeLabel: active?.typeLabel || active?.vpnType || "",
                state: active?.state || "",
                device: active?.device || "",
                transient: true,
                canDelete: false,
                canExpand: false
            });

            if (uuidKey)
                seen.add(uuidKey);
            if (nameKey)
                seen.add(nameKey);
        }

        return mergedProfiles;
    }
    property alias activeConnections: root.vpnActive
    property var activeUuids: vpnActive.map(v => v.uuid).filter(u => !!u)
    property var activeNames: vpnActive.map(v => v.name).filter(n => !!n)
    property string activeUuid: activeUuids.length > 0 ? activeUuids[0] : ""
    property string activeName: activeNames.length > 0 ? activeNames[0] : ""
    property string activeDevice: vpnActive.length > 0 ? (vpnActive[0].device || "") : ""
    property string activeState: vpnActive.length > 0 ? (vpnActive[0].state || "") : ""
    property bool vpnConnected: activeUuids.length > 0
    readonly property string vpnIcon: vpnConnected || vpnIsBusy || vpnConnecting ? "vpn_key" : "vpn_key_off"
    property alias available: root.vpnAvailable
    property alias isBusy: root.vpnIsBusy
    property alias connected: root.vpnConnected

    function vpnStateForUuid(uuid) {
        if (!uuid)
            return "";
        const match = vpnActive.find(v => v.uuid === uuid);
        return match ? (match.state || "") : "";
    }

    function resetVpnBusy() {
        vpnIsBusy = false;
        pendingVpnUuid = "";
        vpnBusyStartTime = 0;
    }

    function isVpnConnectingUuid(uuid) {
        return vpnStateForUuid(uuid) === "activating" || (vpnIsBusy && pendingVpnUuid === uuid) || (!!uuid && uuid === vpnBrowserLoginUuid);
    }

    // Password prompts and plugin dialogs before activation can't be cancelled from here.
    function canCancelVpnConnect(uuid) {
        return !!uuid && (uuid === vpnBrowserLoginUuid || vpnStateForUuid(uuid) === "activating");
    }

    function canToggleVpn(uuid) {
        return !vpnIsBusy || canCancelVpnConnect(uuid);
    }

    function vpnProfileIds(uuidOrName) {
        const profile = vpnProfiles.find(p => p.uuid === uuidOrName || p.name === uuidOrName);
        return [uuidOrName, profile?.uuid, profile?.name].filter(id => !!id);
    }

    property string networkInfoSSID: ""
    property string networkInfoDetails: ""
    property bool networkInfoLoading: false

    property string networkWiredInfoUUID: ""
    property string networkWiredInfoDetails: ""
    property bool networkWiredInfoLoading: false

    property int refCount: 0
    property bool stateInitialized: false
    property var _lastRawState: null

    property string credentialsToken: ""
    property string credentialsSSID: ""
    property string credentialsSetting: ""
    property var credentialsFields: []
    property var credentialsHints: []
    property string credentialsReason: ""
    property bool credentialsRequested: false
    property var closedCredentialTokens: []

    property string pendingConnectionSSID: ""
    property var pendingConnectionStartTime: 0
    property bool wasConnecting: false

    signal networksUpdated
    signal connectionChanged
    signal credentialsNeeded(string token, string ssid, string setting, var fields, var hints, string reason, string connType, string connName, string vpnService, var fieldsInfo)
    signal credentialsClosed(string token)

    readonly property string socketPath: Quickshell.env("DMS_SOCKET")

    readonly property string effectiveWifiDevice: {
        if (!wifiDeviceOverride)
            return "";
        const deviceExists = wifiDevices.some(d => d.name === wifiDeviceOverride);
        return deviceExists ? wifiDeviceOverride : "";
    }

    Component.onCompleted: {
        lastConnectedVpnUuid = SessionData.vpnLastConnected || "";
        if (socketPath && socketPath.length > 0) {
            checkDMSCapabilities();
        }
    }

    Connections {
        target: DMSService

        function onNetworkStateUpdate(data) {
            const networksCount = data.wifiNetworks?.length ?? "null";
            log.debug("Subscription update received, networks:", networksCount);
            updateState(data);
        }
    }

    Connections {
        target: DMSService

        function onConnectionStateChanged() {
            if (DMSService.isConnected) {
                checkDMSCapabilities();
            }
        }
    }

    Connections {
        target: DMSService
        enabled: DMSService.isConnected

        function onCapabilitiesChanged() {
            checkDMSCapabilities();
        }

        function onCredentialsRequest(data) {
            handleCredentialsRequest(data);
        }

        function onCredentialsClosedEvent(data) {
            handleCredentialsClosed(data);
        }
    }

    function checkDMSCapabilities() {
        if (!DMSService.isConnected) {
            return;
        }

        if (DMSService.capabilities.length === 0) {
            return;
        }

        networkAvailable = DMSService.capabilities.includes("network");

        if (networkAvailable && !stateInitialized) {
            stateInitialized = true;
            getState();
        }
    }

    function handleCredentialsClosed(data) {
        const token = data.token || "";
        if (!token)
            return;
        closedCredentialTokens = closedCredentialTokens.concat([token]).slice(-8);
        if (credentialsRequested && token === credentialsToken)
            credentialsRequested = false;
        credentialsClosed(token);
    }

    function handleCredentialsRequest(data) {
        if (closedCredentialTokens.indexOf(data.token) !== -1)
            return;
        credentialsToken = data.token || "";
        credentialsSSID = data.ssid || "";
        credentialsSetting = data.setting || "802-11-wireless-security";
        credentialsFields = data.fields || ["psk"];
        credentialsHints = data.hints || [];
        credentialsReason = data.reason || "Credentials required";
        credentialsRequested = true;

        const connType = data.connType || "";
        const connName = data.name || data.connectionId || "";
        const vpnService = data.vpnService || "";
        const fInfo = data.fieldsInfo || [];

        credentialsNeeded(credentialsToken, credentialsSSID, credentialsSetting, credentialsFields, credentialsHints, credentialsReason, connType, connName, vpnService, fInfo);
    }

    function addRef() {
        refCount++;
        if (refCount !== 1)
            return;
        if (_lastRawState)
            syncLists(_lastRawState);
        if (networkAvailable)
            startAutoScan();
    }

    function removeRef() {
        refCount = Math.max(0, refCount - 1);
        if (refCount === 0) {
            stopAutoScan();
        }
    }

    property bool initialStateFetched: false

    function getState() {
        if (!networkAvailable)
            return;
        DMSService.sendRequest("network.getState", null, response => {
            if (response.result) {
                updateState(response.result);
                if (refCount > 0 && !initialStateFetched && response.result.wifiEnabled && (!response.result.wifiNetworks || response.result.wifiNetworks.length === 0)) {
                    initialStateFetched = true;
                    Qt.callLater(() => scanWifi());
                }
            }
        });
    }

    function keepUnchanged(previous, next) {
        if (!(previous instanceof Array) || !(next instanceof Array))
            return next;
        const byContent = new Map();
        for (const item of previous)
            byContent.set(JSON.stringify(item), item);
        let same = previous.length === next.length;
        const merged = [];
        for (let i = 0; i < next.length; i++) {
            const item = byContent.get(JSON.stringify(next[i])) ?? next[i];
            same = same && item === previous[i];
            merged.push(item);
        }
        return same ? previous : merged;
    }

    function syncLists(state) {
        ethernetDevices = keepUnchanged(ethernetDevices, state.ethernetDevices || []);
        wiredConnections = keepUnchanged(wiredConnections, state.wiredConnections || []);
        cellularDevices = keepUnchanged(cellularDevices, state.cellularDevices || []);
        cellularConnections = keepUnchanged(cellularConnections, state.cellularConnections || []);

        if (state.wifiNetworks) {
            wifiNetworks = keepUnchanged(wifiNetworks, state.wifiNetworks);
        }

        if (!state.wifiNetworks && !state.savedWifiNetworks)
            return;
        const hasSavedWifiState = DMSService.apiVersion >= savedWifiStateApiVersion && state.savedWifiNetworks instanceof Array;
        const sourceSavedNetworks = hasSavedWifiState ? state.savedWifiNetworks : (state.wifiNetworks || []).filter(network => network.saved);
        const normalized = sourceSavedNetworks.map(network => Object.assign({}, network, {
                saved: true,
                outOfRange: hasSavedWifiState ? network.outOfRange === true : false
            }));
        const saved = keepUnchanged(savedWifiNetworks, normalized);
        if (saved !== savedWifiNetworks) {
            const mapping = {};
            for (const network of saved) {
                if (network?.ssid)
                    mapping[network.ssid] = network.ssid;
            }
            savedConnections = saved;
            savedWifiNetworks = saved;
            ssidToConnectionName = mapping;
        }

        networksUpdated();
    }

    function updateState(state) {
        _lastRawState = state;
        const previousConnecting = isConnecting;
        const previousConnectingSSID = connectingSSID;

        backend = state.backend || "";
        vpnAvailable = networkAvailable && backend === "networkmanager";
        networkStatus = state.networkStatus || "disconnected";
        primaryConnection = state.primaryConnection || "";

        ethernetIP = state.ethernetIP || "";
        ethernetInterface = state.ethernetDevice || "";
        ethernetConnected = state.ethernetConnected || false;
        ethernetConnectionUuid = state.ethernetConnectionUuid || "";

        cellularIP = state.cellularIP || "";
        cellularInterface = state.cellularDevice || "";
        cellularConnected = state.cellularConnected || false;
        cellularEnabled = state.cellularEnabled !== undefined ? state.cellularEnabled : true;
        cellularHardwareEnabled = state.cellularHardwareEnabled !== undefined ? state.cellularHardwareEnabled : true;
        cellularConnectionUuid = state.cellularConnectionUuid || "";

        wifiIP = state.wifiIP || "";
        wifiInterface = state.wifiDevice || "";
        wifiConnected = state.wifiConnected || false;
        wifiEnabled = state.wifiEnabled !== undefined ? state.wifiEnabled : true;
        wifiConnectionUuid = state.wifiConnectionUuid || "";
        wifiDevicePath = state.wifiDevicePath || "";
        activeAccessPointPath = state.activeAccessPointPath || "";
        wifiDevices = keepUnchanged(wifiDevices, state.wifiDevices || []);
        connectingDevice = state.connectingDevice || "";

        if (DMSService.apiVersion >= hotspotApiVersion) {
            const supportsHotspot = state.hotspotSupported === true;
            const wasHotspotEnabled = backendHotspotEnabled;
            const wasHotspotActivating = backendHotspotActivating;
            backendHotspotSupported = supportsHotspot;
            backendHotspotAvailable = state.hotspotAvailable === true;
            backendHotspotConfigured = state.hotspotConfigured === true;
            backendHotspotEnabled = state.hotspotEnabled === true;
            backendHotspotActivating = state.hotspotActivating === true;
            backendHotspotSecured = state.hotspotSecured === true;
            backendHotspotSSID = state.hotspotSSID || "";
            backendHotspotDevice = state.hotspotDevice || "";
            backendHotspotBand = state.hotspotBand || "";
            backendHotspotLastError = state.hotspotLastError || "";

            // Activation is asynchronous: only toast outcomes of starts we watched
            // begin, so restoring state after a shell restart stays silent.
            const watchedStart = wasHotspotActivating || hotspotBusy;
            if (watchedStart && !wasHotspotEnabled && backendHotspotEnabled) {
                ToastService.showInfo(I18n.tr("Hotspot started", "hotspot start success message"));
            } else if (wasHotspotActivating && !backendHotspotActivating && !backendHotspotEnabled && backendHotspotLastError) {
                hotspotError = backendHotspotLastError;
                ToastService.showError(I18n.tr("Failed to start hotspot", "hotspot start error title"), hotspotErrorMessage(backendHotspotLastError));
            }
        } else {
            backendHotspotSupported = false;
            backendHotspotAvailable = false;
            backendHotspotConfigured = false;
            backendHotspotEnabled = false;
            backendHotspotActivating = false;
            backendHotspotSecured = false;
            backendHotspotSSID = "";
            backendHotspotDevice = "";
            backendHotspotBand = "";
            backendHotspotLastError = "";
        }

        const hasEditorApi = DMSService.apiVersion >= connectionEditorApiVersion;
        if (hasEditorApi) {
            connectivity = state.connectivity || "unknown";
            connectivityCheckEnabled = state.connectivityCheckEnabled === true;
            connectivityCheckAvailable = state.connectivityCheckAvailable === true;
            connectivityCheckUri = state.connectivityCheckUri || "";
            hotspotChannel = state.hotspotChannel || 0;
            hotspotAddress = state.hotspotAddress || "";
            hotspotUuid = state.hotspotUuid || "";
            hotspotSecurity = state.hotspotSecurity || "";
            hotspotHidden = state.hotspotHidden === true;
        } else {
            connectivity = "unknown";
            connectivityCheckEnabled = false;
            connectivityCheckAvailable = false;
            connectivityCheckUri = "";
            hotspotChannel = 0;
            hotspotAddress = "";
            hotspotUuid = "";
            hotspotSecurity = "";
            hotspotHidden = false;
        }

        backendConnectionEditorSupported = hasEditorApi && state.connectionEditorSupported === true;

        if (hasEditorApi)
            connectionProfilesRevision = state.connectionProfilesRevision || 0;

        currentWifiSSID = wifiConnected ? (state.wifiSSID || "") : "";
        wifiSignalStrength = wifiConnected ? (state.wifiSignal || 0) : 0;

        if (refCount > 0)
            syncLists(state);

        if (state.vpnProfiles) {
            vpnProfiles = keepUnchanged(vpnProfiles, state.vpnProfiles);
        }

        vpnBrowserLoginUuid = state.vpnBrowserLoginUuid || "";

        const previousVpnActive = vpnActive;
        vpnActive = keepUnchanged(vpnActive, state.vpnActive || []);

        if (vpnConnected && activeUuid) {
            lastConnectedVpnUuid = activeUuid;
            SessionData.setVpnLastConnected(activeUuid);
        }

        if (vpnIsBusy) {
            const busyDuration = Date.now() - vpnBusyStartTime;
            const timeout = 30000;

            if (busyDuration > timeout) {
                log.warn("VPN operation timed out after", timeout, "ms");
                resetVpnBusy();
            } else if (pendingVpnUuid) {
                const isPendingVpnActive = activeUuids.includes(pendingVpnUuid);
                // A waiting browser login can be cancelled or replaced, so it doesn't block other connects.
                const isPendingBrowserLogin = !!vpnBrowserLoginUuid && vpnProfileIds(pendingVpnUuid).includes(vpnBrowserLoginUuid);
                if (isPendingVpnActive || isPendingBrowserLogin) {
                    resetVpnBusy();
                }
            } else {
                const previousCount = previousVpnActive ? previousVpnActive.length : 0;
                const currentCount = vpnActive ? vpnActive.length : 0;

                if (previousCount !== currentCount) {
                    vpnIsBusy = false;
                    vpnBusyStartTime = 0;
                }
            }
        }

        const incomingVpnError = state.vpnError || "";
        if (incomingVpnError && (incomingVpnError !== vpnError || (state.vpnErrorUuid || "") !== vpnErrorUuid)) {
            resetVpnBusy();
            const failedProfile = vpnProfiles.find(p => p.uuid === state.vpnErrorUuid);
            const failedName = failedProfile?.name || I18n.tr("VPN", "virtual private network, widget and page title");
            // A failed connect request already showed its own toast with the details.
            if (vpnConnectRequest && (vpnConnectRequest === state.vpnErrorUuid || vpnConnectRequest === failedProfile?.name))
                vpnConnectRequest = "";
            else
                ToastService.showError(I18n.tr("%1: %2", "vpn error toast, %1 is the vpn name, %2 is the error").arg(failedName).arg(incomingVpnError));
        }
        vpnError = incomingVpnError;
        vpnErrorUuid = state.vpnErrorUuid || "";

        isConnecting = state.isConnecting || false;
        connectingSSID = state.connectingSSID || "";
        connectionError = state.lastError || "";
        lastConnectionError = state.lastError || "";

        if (pendingConnectionSSID) {
            if (wifiConnected && currentWifiSSID === pendingConnectionSSID && wifiIP) {
                const elapsed = Date.now() - pendingConnectionStartTime;
                log.info("Successfully connected to", pendingConnectionSSID, "in", elapsed, "ms");
                ToastService.showInfo(I18n.tr("Connected to %1", "wifi toast, %1 is the network name").arg(pendingConnectionSSID));

                if (userPreference === "wifi")
                    applyNetworkPreference("wifi");

                pendingConnectionSSID = "";
                connectionStatus = "connected";
            } else if (previousConnecting && !isConnecting && !wifiConnected) {
                const isCancellationError = connectionError === "user-canceled";
                const isBadCredentials = connectionError === "bad-credentials";

                if (isCancellationError) {
                    connectionStatus = "cancelled";
                    pendingConnectionSSID = "";
                } else if (isBadCredentials) {
                    connectionStatus = "invalid_password";
                    pendingConnectionSSID = "";
                } else {
                    if (connectionError) {
                        ToastService.showError(I18n.tr("Failed to connect to %1", "wifi error toast, %1 is the network name").arg(pendingConnectionSSID));
                    }
                    connectionStatus = "failed";
                    pendingConnectionSSID = "";
                }
            }
        }

        wasConnecting = isConnecting;

        connectionChanged();
    }

    function connectToSpecificWiredConfig(uuid, deviceName = "") {
        if (!networkAvailable)
            return;

        const params = {
            uuid: uuid
        };
        if (deviceName && ethernetDeviceConnectSupported)
            params.device = deviceName;

        DMSService.sendRequest("network.ethernet.connect.config", params, response => {
            if (response.error) {
                ToastService.showError(I18n.tr("Failed to activate configuration"), response.error);
            } else {
                ToastService.showInfo(I18n.tr("Configuration activated"));
            }
        });
    }

    function connectEthernetDevice(deviceName) {
        if (!networkAvailable)
            return;
        DMSService.sendRequest("network.ethernet.connect", {
            device: deviceName
        }, response => {
            if (response.error)
                ToastService.showError(I18n.tr("Connection failed"), response.error);
        });
    }

    function connectCellular() {
        if (!networkAvailable || isConnecting)
            return;
        isConnecting = true;
        connectionError = "";
        connectionStatus = "connecting";

        DMSService.sendRequest("network.cellular.connect", null, response => {
            if (response.error) {
                connectionError = response.error;
                lastConnectionError = response.error;
                connectionStatus = "failed";
                ToastService.showError(I18n.tr("Failed to activate configuration"), response.error);
            } else {
                connectionError = "";
                connectionStatus = "connected";
                ToastService.showInfo(I18n.tr("Configuration activated"));
            }
            isConnecting = false;
        });
    }

    function connectToSpecificCellularConfig(uuid) {
        if (!networkAvailable || isConnecting)
            return;
        isConnecting = true;
        connectionError = "";
        connectionStatus = "connecting";

        DMSService.sendRequest("network.cellular.connect.config", {
            uuid: uuid
        }, response => {
            if (response.error) {
                connectionError = response.error;
                lastConnectionError = response.error;
                connectionStatus = "failed";
                ToastService.showError(I18n.tr("Failed to activate configuration"), response.error);
            } else {
                connectionError = "";
                connectionStatus = "connected";
                ToastService.showInfo(I18n.tr("Configuration activated"));
            }

            isConnecting = false;
        });
    }

    function scanWifi() {
        if (!networkAvailable || isScanning || !wifiEnabled)
            return;
        isScanning = true;
        const params = effectiveWifiDevice ? {
            device: effectiveWifiDevice
        } : null;
        DMSService.sendRequest("network.wifi.scan", params, response => {
            isScanning = false;
            wifiScannedOnce = true;
            if (response.error) {
                log.warn("WiFi scan failed:", response.error);
            } else {
                Qt.callLater(() => getState());
            }
        });
    }

    function scanWifiNetworks() {
        scanWifi();
    }

    function connectToWifi(ssid, password = "", options = ({})) {
        if (!networkAvailable || isConnecting)
            return;
        pendingConnectionSSID = ssid;
        pendingConnectionStartTime = Date.now();
        isConnecting = true;
        connectingSSID = ssid;
        connectionError = "";
        connectionStatus = "connecting";
        credentialsRequested = false;

        const params = {
            ssid: ssid
        };
        if (effectiveWifiDevice)
            params.device = effectiveWifiDevice;
        if (options.hidden)
            params.hidden = true;
        if (options.security)
            params.security = options.security;
        if (options.enterprise)
            params.enterprise = options.enterprise;
        if (password)
            params.password = password;
        if (DMSService.apiVersion >= 7)
            params.interactive = !(password || options.enterprise?.password);

        DMSService.sendRequest("network.wifi.connect", params, response => {
            if (response.error) {
                if (connectionStatus === "cancelled")
                    return;
                connectionError = response.error;
                lastConnectionError = response.error;
                pendingConnectionSSID = "";
                isConnecting = false;
                connectingSSID = "";
                connectionStatus = "failed";
                ToastService.showError(I18n.tr("Failed to start connection to %1", "wifi error toast, %1 is the network name").arg(ssid), response.error);
            }
        });
    }

    function saveWifiProfile(ssid, options, callback) {
        const params = {
            ssid: ssid,
            security: options.security,
            enterprise: options.enterprise,
            saveOnly: true
        };
        if (options.hidden)
            params.hidden = true;
        DMSService.sendRequest("network.wifi.connect", params, response => {
            if (response.error)
                ToastService.showError(I18n.tr("Failed to save profile", "toast title when saving a network or display profile fails"), response.error);
            else
                ToastService.showInfo(I18n.tr("Saved", "wifi network status, network has a saved profile", true));
            if (callback)
                callback(response);
        });
    }

    function parseEapConfig(path, callback) {
        DMSService.sendRequest("network.eapconfig.parse", {
            file: path
        }, response => {
            if (callback)
                callback(response);
        });
    }

    function disconnectWifi() {
        if (!networkAvailable || !wifiInterface)
            return;
        const params = effectiveWifiDevice ? {
            device: effectiveWifiDevice
        } : null;
        DMSService.sendRequest("network.wifi.disconnect", params, response => {
            if (response.error) {
                ToastService.showError(I18n.tr("Failed to disconnect", "toast title when disconnecting a network connection fails"), response.error);
            } else {
                ToastService.showInfo(I18n.tr("Disconnected from Wi-Fi"));
                currentWifiSSID = "";
                connectionStatus = "";
            }
        });
    }

    function submitCredentials(token, secrets, save) {
        log.debug("submitCredentials: networkAvailable=" + networkAvailable + " apiVersion=" + DMSService.apiVersion);

        if (!networkAvailable || DMSService.apiVersion < 7) {
            log.warn("submitCredentials: Aborting - networkAvailable=" + networkAvailable + " apiVersion=" + DMSService.apiVersion);
            return;
        }

        const params = {
            token: token,
            secrets: secrets,
            save: save || false
        };

        credentialsRequested = false;

        if (credentialsReason === "wrong-password" && credentialsSSID && credentialsSetting === "802-11-wireless-security") {
            pendingConnectionSSID = credentialsSSID;
            pendingConnectionStartTime = Date.now();
            connectionStatus = "connecting";
        }

        DMSService.sendRequest("network.credentials.submit", params, response => {
            if (response.error) {
                log.warn("Failed to submit credentials:", response.error);
            }
        });
    }

    function cancelCredentials(token) {
        if (!networkAvailable || DMSService.apiVersion < 7)
            return;
        const params = {
            token: token
        };

        credentialsRequested = false;
        pendingConnectionSSID = "";
        connectionStatus = "cancelled";

        DMSService.sendRequest("network.credentials.cancel", params, response => {
            if (response.error) {
                log.warn("Failed to cancel credentials:", response.error);
            }
        });
    }

    function forgetWifiNetwork(ssid) {
        if (!networkAvailable)
            return;
        forgetSSID = ssid;
        DMSService.sendRequest("network.wifi.forget", {
            ssid: ssid
        }, response => {
            if (response.error) {
                log.warn("Failed to forget network:", response.error);
            } else {
                ToastService.showInfo(I18n.tr("Forgot network %1", "toast after removing a saved wifi network, %1 is its name").arg(ssid));

                savedConnections = savedConnections.filter(s => s.ssid !== ssid);
                savedWifiNetworks = savedWifiNetworks.filter(s => s.ssid !== ssid);

                if (wifiNetworks.some(network => network.ssid === ssid && network.connected))
                    currentWifiSSID = "";
                wifiNetworks = wifiNetworks.map(network => network.ssid !== ssid ? network : Object.assign({}, network, {
                        saved: false,
                        connected: false
                    }));
                networksUpdated();
                Qt.callLater(() => refreshSavedWifiNetworks());
            }
            forgetSSID = "";
        });
    }

    function toggleWifiRadio() {
        if (!networkAvailable || wifiToggling)
            return;
        // Switching off without an adapter would keep one plugged in later off.
        if (wifiEnabled && wifiDevices.length === 0) {
            ToastService.showInfo(I18n.tr("No adapters"));
            return;
        }
        wifiToggling = true;
        DMSService.sendRequest("network.wifi.toggle", null, response => {
            wifiToggling = false;

            if (response.error) {
                ToastService.showError(I18n.tr("Failed to toggle Wi-Fi", "toast title when switching the Wi-Fi radio on or off fails"), response.error);
            } else if (response.result) {
                wifiEnabled = response.result.enabled;
                ToastService.showInfo(wifiEnabled ? I18n.tr("Wi-Fi enabled") : I18n.tr("Wi-Fi disabled"));
            }
        });
    }

    function toggleCellularRadio() {
        if (!networkAvailable || cellularToggling)
            return;
        cellularToggling = true;
        DMSService.sendRequest("network.cellular.toggle", null, response => {
            cellularToggling = false;

            if (response.error) {
                ToastService.showError(I18n.tr("Failed to toggle cellular"), response.error);
            } else if (response.result) {
                cellularEnabled = response.result.enabled;
                ToastService.showInfo(cellularEnabled ? I18n.tr("Cellular enabled") : I18n.tr("Cellular disabled"));
            }
        });
    }

    function enableWifiDevice() {
        if (!networkAvailable)
            return;
        DMSService.sendRequest("network.wifi.enable", null, response => {
            if (response.error) {
                ToastService.showError(I18n.tr("Failed to enable Wi-Fi"), response.error);
            } else {
                ToastService.showInfo(I18n.tr("Wi-Fi enabled"));
            }
        });
    }

    function setNetworkPreference(preference) {
        if (!networkAvailable)
            return;
        SettingsData.set("networkPreference", preference);
        applyNetworkPreference(preference, true);
    }

    function applyNetworkPreference(preference, interactive) {
        changingPreference = true;
        targetPreference = preference;
        DMSService.sendRequest("network.preference.set", {
            preference: preference
        }, response => {
            changingPreference = false;
            targetPreference = "";

            if (response.error) {
                if (interactive)
                    ToastService.showError(I18n.tr("Failed to set network preference", "toast title when switching between Ethernet and WiFi preference fails"), response.error);
                else
                    log.warn("Failed to set network preference:", response.error);
            }
        });
    }

    function toggleNetworkConnection(type) {
        if (!networkAvailable)
            return;
        if (type === "cellular") {
            if (cellularConnected) {
                DMSService.sendRequest("network.cellular.disconnect", null, disconnectResponse);
            } else {
                connectCellular();
            }
        }
    }

    function disconnectEthernetDevice(deviceName) {
        if (!networkAvailable)
            return;
        DMSService.sendRequest("network.ethernet.disconnect", {
            device: deviceName
        }, disconnectResponse);
    }

    function disconnectCellularDevice(deviceName) {
        if (!networkAvailable)
            return;
        DMSService.sendRequest("network.cellular.disconnect", {
            device: deviceName
        }, disconnectResponse);
    }

    function disconnectResponse(response) {
        if (response.error)
            ToastService.showError(I18n.tr("Failed to disconnect", "toast title when disconnecting a network connection fails"), response.error);
    }

    function startAutoScan() {
        autoScan = true;
        autoRefreshEnabled = true;
        if (networkAvailable && wifiEnabled) {
            scanWifi();
        }
    }

    function stopAutoScan() {
        autoScan = false;
        autoRefreshEnabled = false;
    }

    Timer {
        interval: Timing.poll
        repeat: true
        running: root.autoScan && root.networkAvailable && root.wifiEnabled
        onTriggered: root.scanWifi()
    }

    function fetchWiredNetworkInfo(uuid) {
        if (!networkAvailable)
            return;
        networkWiredInfoUUID = uuid;
        networkWiredInfoLoading = true;
        networkWiredInfoDetails = I18n.tr("Loading...");

        DMSService.sendRequest("network.ethernet.info", {
            uuid: uuid
        }, response => {
            networkWiredInfoLoading = false;

            if (response.error) {
                networkWiredInfoDetails = I18n.tr("No information available");
            } else if (response.result) {
                formatWiredNetworkInfo(response.result);
            }
        });
    }

    function formatWiredNetworkInfo(info) {
        let details = "";

        if (!info) {
            details = I18n.tr("No information available");
        } else {
            details += I18n.tr("Interface") + ": " + info.iface + "\\n";
            details += I18n.tr("Driver") + ": " + info.driver + "\\n";
            details += "MAC: " + info.hwAddr + "\\n";
            details += I18n.tr("Speed") + ": " + "%1 Mbps".arg(info.speed) + "\\n" + "\\n";

            const ipv4 = info.IPv4s || {};
            const ipv6 = info.IPv6s || {};
            const ipv4IPs = ipv4.ips || [];
            const ipv6IPs = ipv6.ips || [];

            details += "IPv4" + ":" + "\\n";

            for (const ip4 of ipv4IPs) {
                details += "    " + I18n.tr("IP address") + ": " + ip4 + "\\n";
            }
            details += "    " + I18n.tr("Gateway", "network IP setting label") + ": " + (ipv4.gateway || "") + "\\n";
            details += "    " + "DNS" + ": " + (ipv4.dns || "") + "\\n";

            if (ipv6IPs.length > 0 || ipv6.gateway || ipv6.dns) {
                details += "\\n" + "IPv6" + ":" + "\\n";

                for (const ip6 of ipv6IPs) {
                    details += "    " + I18n.tr("IP address") + ": " + ip6 + "\\n";
                }
                if ((ipv6.gateway || "").length > 0) {
                    details += "    " + I18n.tr("Gateway", "network IP setting label") + ": " + (ipv6.gateway || "") + "\\n";
                }
                if ((ipv6.dns || "").length > 0) {
                    details += "    " + "DNS" + ": " + (ipv6.dns || "") + "\\n";
                }
            }
        }

        networkWiredInfoDetails = details;
    }

    function fetchNetworkInfo(ssid) {
        if (!networkAvailable)
            return;
        networkInfoSSID = ssid;
        networkInfoLoading = true;
        networkInfoDetails = I18n.tr("Loading...");

        DMSService.sendRequest("network.info", {
            ssid: ssid
        }, response => {
            networkInfoLoading = false;

            if (response.error) {
                networkInfoDetails = I18n.tr("No information available");
            } else if (response.result) {
                formatNetworkInfo(response.result);
            }
        });
    }

    function formatNetworkInfo(info) {
        let details = "";

        if (!info || !info.bands || info.bands.length === 0) {
            details = I18n.tr("No information available");
        } else {
            for (const band of info.bands) {
                const freqGHz = band.frequency / 1000;
                let bandName = I18n.tr("Unknown");
                if (band.frequency >= 2400 && band.frequency <= 2500) {
                    bandName = "2.4 GHz";
                } else if (band.frequency >= 5000 && band.frequency <= 6000) {
                    bandName = "5 GHz";
                } else if (band.frequency >= 6000) {
                    bandName = "6 GHz";
                }

                const statusPrefix = band.connected ? "● " : "  ";
                const statusSuffix = band.connected ? " (" + I18n.tr("Connected") + ")" : "";

                details += statusPrefix + bandName + statusSuffix + " - " + band.signal + "%\\n";
                details += "  " + I18n.tr("Channel") + " " + band.channel + " (" + freqGHz.toFixed(1) + " GHz) • " + band.rate + " Mbit/s\\n";
                details += "  BSSID: " + band.bssid + "\\n";
                details += "  " + I18n.tr("Mode") + ": " + band.mode + "\\n";
                details += "  " + I18n.tr("Security") + ": " + (band.secured ? I18n.tr("Secured") : I18n.tr("Open", "network security type", true)) + "\\n";
                if (band.saved) {
                    details += "  " + I18n.tr("Saved", "wifi network status, network has a saved profile", true) + "\\n";
                }
                details += "\\n";
            }
        }

        networkInfoDetails = details;
    }

    function getNetworkInfo(ssid) {
        const network = wifiNetworks.find(n => n.ssid === ssid);
        if (!network) {
            return null;
        }

        return {
            "ssid": network.ssid,
            "signal": network.signal,
            "secured": network.secured,
            "saved": network.saved,
            "connected": network.connected,
            "bssid": network.bssid
        };
    }

    function getWiredNetworkInfo(uuid) {
        const network = wiredConnections.find(n => n.uuid === uuid);
        if (!network) {
            return null;
        }

        return {
            "uuid": uuid
        };
    }

    function refreshVpnProfiles() {
        if (!vpnAvailable)
            return;
        DMSService.sendRequest("network.vpn.profiles", null, response => {
            if (response.result) {
                vpnProfiles = response.result;
            }
        });
    }

    function refreshVpnActive() {
        if (!vpnAvailable)
            return;
        DMSService.sendRequest("network.vpn.active", null, response => {
            if (response.result) {
                vpnActive = response.result;
            }
        });
    }

    function connectVpn(uuidOrName, singleActive = false) {
        if (!vpnAvailable || vpnIsBusy)
            return;
        vpnIsBusy = true;
        pendingVpnUuid = uuidOrName;
        vpnBusyStartTime = Date.now();
        vpnConnectRequest = uuidOrName;
        const requestId = ++vpnRequestSeq;

        const params = {
            uuidOrName: uuidOrName,
            singleActive: singleActive
        };

        DMSService.sendRequest("network.vpn.connect", params, response => {
            const isLatest = requestId === vpnRequestSeq;
            if (response.error) {
                // A cancelled request gets no toast of its own; an activation failure still arrives with the state.
                if (isLatest) {
                    resetVpnBusy();
                    ToastService.showError(I18n.tr("Failed to connect VPN"), response.error);
                }
            } else if (isLatest) {
                // success: false means the login was cancelled, not an error.
                if (response.result?.success === false)
                    resetVpnBusy();
                vpnConnectRequest = "";
            }
        });
    }

    function cancelVpnConnect(uuidOrName) {
        if (!vpnAvailable)
            return;
        const ids = vpnProfileIds(uuidOrName);
        const cancelsPending = ids.includes(pendingVpnUuid);
        const cancelsRequest = ids.includes(vpnConnectRequest);
        if (cancelsPending || cancelsRequest)
            vpnRequestSeq++;
        if (cancelsPending)
            resetVpnBusy();
        if (cancelsRequest)
            vpnConnectRequest = "";

        DMSService.sendRequest("network.vpn.disconnect", {
            uuidOrName: uuidOrName
        }, response => {
            if (response.error)
                ToastService.showError(I18n.tr("Failed to disconnect", "toast title when disconnecting a network connection fails"), response.error);
        });
    }

    function connect(uuidOrName, singleActive = false) {
        connectVpn(uuidOrName, singleActive);
    }

    function disconnectVpn(uuidOrName) {
        if (!vpnAvailable || vpnIsBusy)
            return;
        vpnIsBusy = true;
        pendingVpnUuid = "";
        vpnBusyStartTime = Date.now();

        const params = {
            uuidOrName: uuidOrName
        };

        DMSService.sendRequest("network.vpn.disconnect", params, response => {
            if (response.error) {
                vpnIsBusy = false;
                vpnBusyStartTime = 0;
                ToastService.showError(I18n.tr("Failed to disconnect", "toast title when disconnecting a network connection fails"), response.error);
            }
        });
    }

    function disconnect(uuidOrName) {
        disconnectVpn(uuidOrName);
    }

    function disconnectAllVpns() {
        if (!vpnAvailable || vpnIsBusy)
            return;
        vpnIsBusy = true;
        pendingVpnUuid = "";

        DMSService.sendRequest("network.vpn.disconnectAll", null, response => {
            if (response.error) {
                vpnIsBusy = false;
                ToastService.showError(I18n.tr("Failed to disconnect", "toast title when disconnecting a network connection fails"), response.error);
            }
        });
    }

    function disconnectAllActive() {
        disconnectAllVpns();
    }

    function toggleVpn(uuid) {
        if (uuid) {
            if (canCancelVpnConnect(uuid)) {
                cancelVpnConnect(uuid);
            } else if (isActiveVpnUuid(uuid)) {
                disconnectVpn(uuid);
            } else {
                connectVpn(uuid);
            }
            return;
        }

        if (vpnConnected && !vpnIsBusy) {
            disconnectAllVpns();
            return;
        }

        if (vpnConnecting) {
            cancelVpnConnect(connectingVpnUuid);
            return;
        }

        if (vpnConnected)
            return;

        const targetUuid = lastConnectedVpnUuid || (vpnProfiles.length > 0 ? vpnProfiles[0].uuid : "");
        if (targetUuid) {
            connectVpn(targetUuid);
        }
    }

    function toggle(uuid) {
        toggleVpn(uuid);
    }

    function isActiveVpnUuid(uuid) {
        return activeUuids && activeUuids.indexOf(uuid) !== -1;
    }

    function refreshNetworkState() {
        if (networkAvailable) {
            getState();
        }
    }

    function setWifiDeviceOverride(deviceName) {
        SessionData.setWifiDeviceOverride(deviceName || "");
        if (networkAvailable && wifiEnabled) {
            scanWifi();
        }
    }

    function setWifiAutoconnect(ssid, autoconnect) {
        if (!networkAvailable || DMSService.apiVersion <= 13)
            return;
        const params = {
            ssid: ssid,
            autoconnect: autoconnect
        };

        DMSService.sendRequest("network.wifi.setAutoconnect", params, response => {
            if (response.error) {
                ToastService.showError(I18n.tr("Failed to update autoconnect"), response.error);
            } else {
                ToastService.showInfo(autoconnect ? I18n.tr("Autoconnect enabled") : I18n.tr("Autoconnect disabled"));
                Qt.callLater(() => getState());
            }
        });
    }

    function configureHotspot(ssid, password = "", device = "", band = "", callback = null, options = ({})) {
        if (!hotspotSupported || hotspotBusy)
            return false;

        const params = {
            ssid: ssid
        };
        if (!hotspotExtendedSupported && password)
            params.password = password;
        if (device)
            params.device = device;
        if (band)
            params.band = band;
        if (hotspotExtendedSupported) {
            params.security = options.security ?? (password ? "wpa-psk" : "");
            if (params.security)
                params.password = password;
            params.hidden = options.hidden === true;
            if (options.channel > 0)
                params.channel = options.channel;
            if (options.address)
                params.address = options.address;
        }

        hotspotBusy = true;
        hotspotError = "";

        DMSService.sendRequest("network.hotspot.configure", params, response => {
            hotspotBusy = false;
            if (response.error) {
                hotspotError = response.error;
                ToastService.showError(I18n.tr("Failed to configure hotspot", "hotspot configuration error title"), response.error);
            } else {
                Qt.callLater(() => getState());
            }
            if (callback)
                callback(response);
        });

        return true;
    }

    function startHotspot(callback = null) {
        if (!hotspotAvailable || hotspotBusy)
            return false;

        hotspotBusy = true;
        hotspotError = "";

        DMSService.sendRequest("network.hotspot.start", null, response => {
            hotspotBusy = false;
            if (response.error) {
                hotspotError = response.error;
                ToastService.showError(I18n.tr("Failed to start hotspot", "hotspot start error title"), response.error);
            } else {
                Qt.callLater(() => getState());
            }
            if (callback)
                callback(response);
        });

        return true;
    }

    function stopHotspot(callback = null) {
        if (!hotspotSupported || hotspotBusy)
            return false;

        hotspotBusy = true;
        hotspotError = "";

        DMSService.sendRequest("network.hotspot.stop", null, response => {
            hotspotBusy = false;
            if (response.error) {
                hotspotError = response.error;
                ToastService.showError(I18n.tr("Failed to stop hotspot", "hotspot stop error title"), response.error);
            } else {
                Qt.callLater(() => getState());
            }
            if (callback)
                callback(response);
        });

        return true;
    }

    function configureAndStartHotspot(ssid, password = "", device = "", band = "", callback = null, options = ({})) {
        return configureHotspot(ssid, password, device, band, configureResponse => {
            if (configureResponse.error) {
                if (callback)
                    callback(configureResponse);
                return;
            }
            startHotspot(callback);
        }, options);
    }

    function unsupportedResponse(callback) {
        if (callback)
            callback({
                error: "not supported"
            });
        return false;
    }

    function checkConnectivity(callback = null) {
        if (!connectivitySupported)
            return unsupportedResponse(callback);
        DMSService.sendRequest("network.connectivity.check", null, response => {
            if (response.error)
                ToastService.showError(I18n.tr("Failed to check connectivity", "toast title when the NetworkManager internet check fails"), response.error);
            if (callback)
                callback(response);
        });
        return true;
    }

    function setConnectivityCheckEnabled(enabled, callback = null) {
        if (!connectivitySupported)
            return unsupportedResponse(callback);
        DMSService.sendRequest("network.connectivity.setCheckEnabled", {
            enabled: enabled
        }, response => {
            if (response.error)
                ToastService.showError(I18n.tr("Failed to update connectivity checking", "toast title when turning NetworkManager internet checks on or off fails"), response.error);
            if (callback)
                callback(response);
        });
        return true;
    }

    function openCaptivePortal() {
        if (!connectivityPortal || !connectivityCheckUri)
            return false;
        Qt.openUrlExternally(connectivityCheckUri);
        return true;
    }

    function editorRequest(method, params, callback) {
        if (!connectionEditorSupported)
            return unsupportedResponse(callback);
        DMSService.sendRequest(method, params, response => {
            if (callback)
                callback(response);
        });
        return true;
    }

    function listConnections(callback) {
        return editorRequest("network.connection.list", null, callback);
    }

    function getConnection(uuid, withSecrets, callback) {
        return editorRequest("network.connection.get", {
            uuid: uuid,
            secrets: withSecrets
        }, callback);
    }

    function updateConnection(uuid, settings, persist, callback, enterprise) {
        const params = {
            uuid: uuid,
            settings: settings,
            persist: persist
        };
        if (enterprise)
            params.enterprise = enterprise;
        return editorRequest("network.connection.update", params, callback);
    }

    function addConnection(settings, persist, callback, enterprise) {
        const params = {
            settings: settings,
            persist: persist
        };
        if (enterprise)
            params.enterprise = enterprise;
        return editorRequest("network.connection.add", params, callback);
    }

    function activateConnection(uuid, device, callback) {
        return editorRequest("network.connection.activate", {
            uuid: uuid,
            device: device || ""
        }, response => {
            if (response.error)
                ToastService.showError(I18n.tr("Connection failed"), response.error);
            if (callback)
                callback(response);
        });
    }

    function deactivateConnection(uuid, callback) {
        return editorRequest("network.connection.deactivate", {
            uuid: uuid
        }, response => {
            if (response.error)
                ToastService.showError(I18n.tr("Failed to disconnect", "toast title when disconnecting a network connection fails"), response.error);
            if (callback)
                callback(response);
        });
    }

    function getConnectionEnterprise(uuid, callback) {
        return editorRequest("network.connection.getEnterprise", {
            uuid: uuid
        }, callback);
    }

    function listFirewallZones(callback) {
        return editorRequest("network.connection.firewallZones", {}, callback);
    }

    function deleteConnection(uuid, callback) {
        return editorRequest("network.connection.delete", {
            uuid: uuid
        }, callback);
    }

    function duplicateConnection(uuid, name, callback) {
        return editorRequest("network.connection.duplicate", {
            uuid: uuid,
            name: name
        }, callback);
    }

    function exportConnection(uuid, path, callback) {
        return editorRequest("network.connection.export", {
            uuid: uuid,
            file: path
        }, callback);
    }

    function wireguardKeys(privateKey, callback) {
        return editorRequest("network.wireguard.keys", privateKey ? {
            privateKey: privateKey
        } : null, callback);
    }

    function probeExternalConnectionEditor() {
        if (externalConnectionEditorProbed)
            return;
        externalConnectionEditorProbed = true;
        Proc.runCommand(null, ["sh", "-c", "command -v nm-connection-editor || command -v nmtui"], (out, code) => {
            if (code === 0)
                externalConnectionEditor = String(out).trim().split("\n")[0].split("/").pop();
        });
    }

    function openExternalConnectionEditor(uuid) {
        if (externalConnectionEditor === "nm-connection-editor")
            Quickshell.execDetached(["nm-connection-editor", "--edit=" + uuid]);
        else if (externalConnectionEditor === "nmtui")
            Quickshell.execDetached([SessionData.resolveTerminal() || "xterm", "-e", "nmtui", "edit", "--", uuid]);
    }

    function getHotspotSecrets(callback) {
        if (!hotspotSupported) {
            if (callback)
                callback({
                    error: "hotspot not supported"
                });
            return false;
        }

        DMSService.sendRequest("network.hotspot.getSecrets", null, response => {
            if (callback)
                callback(response);
        });

        return true;
    }

    function hotspotTargetWouldDisconnectWifi(device, band = "") {
        const devices = wifiDevices || [];
        const active = devices.find(d => d.connected);
        if (!active)
            return false;
        if (device) {
            const target = devices.find(d => d.name === device);
            return target ? target.connected : device === active.name;
        }
        // Band capabilities are not exposed per device, so a fixed-band automatic
        // selection cannot safely promise that an idle radio will be usable.
        if (band)
            return true;
        return !devices.some(d => d.apCapable && !d.connected && d.state === "disconnected" && d.name !== active.name);
    }

    function hotspotErrorMessage(code) {
        switch (code) {
        case "hotspot-ip-config-failed":
            return I18n.tr("IP sharing setup failed. Check that %1 is installed.", "hotspot IP configuration failure message, %1 is a package name").arg("dnsmasq");
        case "hotspot-supplicant-failed":
            return I18n.tr("The Wi-Fi adapter could not start access point mode.", "hotspot adapter failure message");
        case "hotspot-wpa3-failed":
            return I18n.tr("This Wi-Fi adapter can't host a WPA3 hotspot. Use WPA2.", "hotspot WPA3 activation failure message");
        default:
            return I18n.tr("Hotspot activation failed.", "generic hotspot activation failure message");
        }
    }

    function refreshSavedWifiNetworks() {
        if (!networkAvailable)
            return;

        getState();
    }
}
