package network

import (
	"bufio"
	"cmp"
	"context"
	"errors"
	"fmt"
	"maps"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"sort"
	"strings"
	"time"

	"github.com/Wifx/gonetworkmanager/v2"
	"github.com/duxlabs-dev/dux-shell/core/internal/lazyregexp"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/godbus/dbus/v5"
)

// vpnFailureMessage maps NMActiveConnectionStateReason to a user-facing message.
// unasked are login fields DMS left to NetworkManager because their flags say it stores them.
func vpnFailureMessage(reason uint32, unasked []string) string {
	switch reason {
	case 9: // NO_SECRETS
		if len(unasked) > 0 {
			return fmt.Sprintf("Not saved: %s. Save it in nm-connection-editor or set it to ask every time", strings.Join(unasked, ", "))
		}
		return "Authentication required"
	case 10: // LOGIN_FAILED
		return "Authentication failed"
	case 6: // CONNECT_TIMEOUT
		return "Connection timed out"
	case 7, 8: // SERVICE_START_TIMEOUT, SERVICE_START_FAILED
		return "VPN service failed to start"
	default:
		return "VPN connection failed"
	}
}

func (b *NetworkManagerBackend) ListVPNProfiles() ([]VPNProfile, error) {
	s := b.settings
	if s == nil {
		var err error
		s, err = gonetworkmanager.NewSettings()
		if err != nil {
			return nil, fmt.Errorf("failed to get settings: %w", err)
		}
		b.settings = s
	}

	settingsMgr := s.(gonetworkmanager.Settings)
	connections, err := settingsMgr.ListConnections()
	if err != nil {
		return nil, fmt.Errorf("failed to get connections: %w", err)
	}

	plugins := scanVPNPlugins()
	profiles := []VPNProfile{}
	for _, conn := range connections {
		settings, err := conn.GetSettings()
		if err != nil {
			continue
		}

		connMeta, ok := settings["connection"]
		if !ok {
			continue
		}

		connType, _ := connMeta["type"].(string)
		if connType != "vpn" && connType != "wireguard" {
			continue
		}

		connID, _ := connMeta["id"].(string)
		connUUID, _ := connMeta["uuid"].(string)
		autoconnect, _ := connMeta["autoconnect"].(bool)

		profile := VPNProfile{
			Name:        connID,
			UUID:        connUUID,
			Type:        connType,
			Autoconnect: autoconnect,
		}

		if connType == "vpn" {
			if vpnSettings, ok := settings["vpn"]; ok {
				if svcType, ok := vpnSettings["service-type"].(string); ok {
					profile.ServiceType = svcType
				}
				// Get full data map
				if data, ok := vpnSettings["data"].(map[string]string); ok {
					profile.Data = data
					if remote, ok := data["remote"]; ok {
						profile.RemoteHost = remote
					}
					if username, ok := data["username"]; ok {
						profile.Username = username
					}
				}
				// Plugins with a password-flags key store their login in the password secret the panel sets.
				_, panelPassword := profile.Data["password-flags"]
				profile.PluginLogin = !panelPassword && vpnPluginLogin(profile.ServiceType, profile.Data) && authDialogPlugin(plugins, profile.ServiceType) != nil
			}
		}

		profiles = append(profiles, profile)
	}

	sort.Slice(profiles, func(i, j int) bool {
		return strings.ToLower(profiles[i].Name) < strings.ToLower(profiles[j].Name)
	})

	b.stateMutex.Lock()
	b.state.VPNProfiles = profiles
	b.stateMutex.Unlock()

	return profiles, nil
}

func (b *NetworkManagerBackend) ListActiveVPN() ([]VPNActive, error) {
	nm := b.nmConn.(gonetworkmanager.NetworkManager)

	activeConns, err := nm.GetPropertyActiveConnections()
	if err != nil {
		return nil, fmt.Errorf("failed to get active connections: %w", err)
	}

	active := []VPNActive{}
	for _, activeConn := range activeConns {
		connType, err := activeConn.GetPropertyType()
		if err != nil {
			continue
		}

		if connType != "vpn" && connType != "wireguard" {
			continue
		}

		uuid, _ := activeConn.GetPropertyUUID()
		id, _ := activeConn.GetPropertyID()
		state, _ := activeConn.GetPropertyState()

		var stateStr string
		switch state {
		case 0:
			stateStr = "unknown"
		case 1:
			stateStr = "activating"
		case 2:
			stateStr = "activated"
		case 3:
			stateStr = "deactivating"
		case 4:
			stateStr = "deactivated"
		}

		vpnActive := VPNActive{
			Name:   id,
			UUID:   uuid,
			State:  stateStr,
			Type:   connType,
			Plugin: "",
		}

		// Get VPN device
		devices, _ := activeConn.GetPropertyDevices()
		if len(devices) > 0 {
			if iface, err := devices[0].GetPropertyInterface(); err == nil {
				vpnActive.Device = iface
			}
		}

		// Get VPN IP from IP4Config
		if ip4Config, err := activeConn.GetPropertyIP4Config(); err == nil && ip4Config != nil {
			if addrData, err := ip4Config.GetPropertyAddressData(); err == nil && len(addrData) > 0 {
				vpnActive.IP = addrData[0].Address
			}
			if gw, err := ip4Config.GetPropertyGateway(); err == nil {
				vpnActive.Gateway = gw
			}
		}

		// Get MTU from device
		if len(devices) > 0 {
			if mtu, err := devices[0].GetPropertyMtu(); err == nil {
				vpnActive.MTU = mtu
			}
		}

		if connType == "vpn" {
			conn, _ := activeConn.GetPropertyConnection()
			if conn != nil {
				connSettings, err := conn.GetSettings()
				if err == nil {
					if vpnSettings, ok := connSettings["vpn"]; ok {
						if svcType, ok := vpnSettings["service-type"].(string); ok {
							vpnActive.Plugin = svcType
						}
						// Get full data map
						if data, ok := vpnSettings["data"].(map[string]string); ok {
							vpnActive.Data = data
							if remote, ok := data["remote"]; ok {
								vpnActive.RemoteHost = remote
							}
							if username, ok := data["username"]; ok {
								vpnActive.Username = username
							}
						}
					}
				}
			}
		}

		active = append(active, vpnActive)
	}

	b.stateMutex.Lock()
	b.state.VPNActive = active
	b.stateMutex.Unlock()

	return active, nil
}

var errVPNLoginCancelled = errors.New("user cancelled authentication")

func (b *NetworkManagerBackend) ConnectVPN(uuidOrName string, singleActive bool) (err error) {
	failedUUID := uuidOrName
	defer func() {
		// A cancelled browser login cached nothing, and clearing here could
		// wipe what the newer attempt that replaced it has cached.
		if err == nil || errors.Is(err, errVPNBrowserLoginCancelled) {
			return
		}
		b.cachedVPNSecretsMu.Lock()
		b.cachedVPNSecrets = nil
		b.cachedVPNSecretsMu.Unlock()
		b.pendingVPNSaveMu.Lock()
		b.pendingVPNSave = nil
		b.pendingVPNSaveMu.Unlock()
		if vpnConnectCancelled(err) {
			return
		}
		b.stateMutex.Lock()
		b.state.VPNError = "VPN connection failed"
		b.state.VPNErrorUuid = failedUUID
		b.stateMutex.Unlock()
		if b.onStateChange != nil {
			b.onStateChange()
		}
	}()

	// Drop any stale connecting state from a prior attempt that never resolved;
	// a leftover flag makes the secret agent refuse secrets for other VPNs.
	b.stateMutex.Lock()
	b.state.IsConnectingVPN = false
	b.state.ConnectingVPNUUID = ""
	b.state.VPNError = ""
	b.state.VPNErrorUuid = ""
	b.vpnUnaskedFields = nil
	b.stateMutex.Unlock()

	if singleActive {
		active, err := b.ListActiveVPN()
		if err == nil && len(active) > 0 {
			alreadyConnected := false
			for _, vpn := range active {
				if vpn.UUID != uuidOrName && vpn.Name != uuidOrName {
					continue
				}
				switch vpn.State {
				case "activated", "activating":
					alreadyConnected = true
				}
				break
			}

			if alreadyConnected {
				return nil
			}

			if err := b.DisconnectAllVPN(); err != nil {
				log.Warnf("Failed to disconnect existing VPNs: %v", err)
			}
			time.Sleep(500 * time.Millisecond)
		}
	}

	s := b.settings
	if s == nil {
		var err error
		s, err = gonetworkmanager.NewSettings()
		if err != nil {
			return fmt.Errorf("failed to get settings: %w", err)
		}
		b.settings = s
	}

	settingsMgr := s.(gonetworkmanager.Settings)
	connections, err := settingsMgr.ListConnections()
	if err != nil {
		return fmt.Errorf("failed to get connections: %w", err)
	}

	var targetConn gonetworkmanager.Connection
	for _, conn := range connections {
		settings, err := conn.GetSettings()
		if err != nil {
			continue
		}

		connMeta, ok := settings["connection"]
		if !ok {
			continue
		}

		connType, _ := connMeta["type"].(string)
		if connType != "vpn" && connType != "wireguard" {
			continue
		}

		connID, _ := connMeta["id"].(string)
		connUUID, _ := connMeta["uuid"].(string)

		if connUUID == uuidOrName || connID == uuidOrName {
			targetConn = conn
			break
		}
	}

	if targetConn == nil {
		return fmt.Errorf("VPN connection not found: %s", uuidOrName)
	}

	targetSettings, err := targetConn.GetSettings()
	if err != nil {
		return fmt.Errorf("failed to get connection settings: %w", err)
	}

	var targetUUID string
	var connName string
	if connMeta, ok := targetSettings["connection"]; ok {
		if uuid, ok := connMeta["uuid"].(string); ok {
			targetUUID = uuid
			failedUUID = uuid
		}
		if id, ok := connMeta["id"].(string); ok {
			connName = id
		}
	}

	// A new attempt replaces a browser login an earlier one still waits on.
	// Logins the secret agent runs belong to NM activations, which can run side by side.
	b.cancelBrowserLogin(func(o browserLoginOwner) bool { return !o.FromAgent }, false)

	var vpnServiceType string
	var vpnData map[string]string
	if vpnSettings, ok := targetSettings["vpn"]; ok {
		if svc, ok := vpnSettings["service-type"].(string); ok {
			vpnServiceType = svc
		}
		if data, ok := vpnSettings["data"].(map[string]string); ok {
			vpnData = data
		}
	}

	authAction := detectVPNAuthAction(vpnServiceType, vpnData)
	var openConnectAuth *openConnectAuthResult
	var vpnSecrets, storedSecrets map[string]string

	switch authAction {
	case "openvpn_username":
		if b.promptBroker == nil {
			return fmt.Errorf("OpenVPN password authentication requires interactive prompt")
		}
		if err := b.handleOpenVPNUsernameAuth(targetConn, connName, targetUUID, vpnServiceType); err != nil {
			return err
		}
	case "openconnect_password":
		if err := b.ensureOpenConnectAgentFlags(targetConn, vpnData); err != nil {
			return fmt.Errorf("failed to prepare OpenConnect connection: %w", err)
		}

		storedSecrets = storedVPNSecrets(targetConn)
		authCtx, authCancel := context.WithTimeout(context.Background(), 5*time.Minute)
		openConnectAuth, err = b.handleOpenConnectPasswordAuth(
			authCtx, targetConn, connName, targetUUID, vpnServiceType, vpnData, storedSecrets,
		)
		authCancel()
		if openConnectDialogFallback(err, vpnData) {
			if plugin := authDialogPlugin(scanVPNPlugins(), vpnServiceType); plugin != nil {
				log.Infof("[ConnectVPN] %s asked again or for more input, falling back to the plugin's auth dialog", connName)
				plugin.ExternalUIMode = false
				vpnSecrets, err = b.handleVPNAuthDialog(targetConn, *plugin, connName, targetUUID, vpnServiceType, vpnData, storedSecrets)
			} else {
				err = fmt.Errorf("the server asked again or for more input: %w", err)
			}
		}
		if err != nil {
			return fmt.Errorf("OpenConnect authentication failed: %w", err)
		}
	case "fortinet_saml":
		if err := b.ensureOpenConnectAgentFlags(targetConn, vpnData); err != nil {
			return fmt.Errorf("failed to prepare Fortinet connection: %w", err)
		}

		log.Infof("[ConnectVPN] Fortinet SAML/SSO authentication required for %s (gateway=%s)", connName, vpnData["gateway"])

		samlCtx, samlCancel := context.WithTimeout(context.Background(), 5*time.Minute)
		owner := browserLoginOwner{UUID: targetUUID, Name: connName, ConnectionPath: targetConn.GetPath()}
		openConnectAuth, err = b.runBrowserLogin(samlCtx, owner, func(ctx context.Context) (*openConnectAuthResult, error) {
			return b.authenticateFortinetSAML(ctx, fortinetAuthTarget{
				ConnName:       connName,
				ConnUUID:       targetUUID,
				ConnectionPath: string(targetConn.GetPath()),
				VpnService:     vpnServiceType,
				Data:           vpnData,
			})
		})
		samlCancel()
		if err != nil {
			return fmt.Errorf("SAML authentication failed for the Fortinet gateway: %w", err)
		}
	case "gp_saml":
		gateway := vpnData["gateway"]
		protocol := vpnData["protocol"]
		if protocol != "gp" {
			return fmt.Errorf("GlobalProtect SAML authentication only supported for protocol=gp, got: %s", protocol)
		}

		log.Infof("[ConnectVPN] GlobalProtect SAML/SSO authentication required for %s (gateway=%s)", connName, gateway)

		samlCtx, samlCancel := context.WithTimeout(context.Background(), 5*time.Minute)
		owner := browserLoginOwner{UUID: targetUUID, Name: connName, ConnectionPath: targetConn.GetPath()}
		openConnectAuth, err = b.runBrowserLogin(samlCtx, owner, func(ctx context.Context) (*openConnectAuthResult, error) {
			return b.runGlobalProtectSAMLAuth(ctx, gateway, protocol)
		})
		samlCancel()
		if err != nil {
			errMsg := err.Error()
			switch {
			case errors.Is(err, errVPNBrowserLoginCancelled):
				return err
			case strings.Contains(errMsg, "not installed"):
				return fmt.Errorf("gp-saml-gui is not installed (required for GlobalProtect SAML/SSO VPN)")
			case strings.Contains(errMsg, "timed out") || strings.Contains(errMsg, "cancelled"):
				return fmt.Errorf("GlobalProtect SAML authentication timed out — please try again")
			case strings.Contains(errMsg, "no cookie"):
				return fmt.Errorf("GlobalProtect SAML login did not complete — browser was closed before authentication finished")
			case strings.Contains(errMsg, "convert prelogin-cookie"):
				return fmt.Errorf("GlobalProtect VPN authentication succeeded but cookie exchange failed: %w", err)
			default:
				return fmt.Errorf("GlobalProtect SAML authentication failed: %w", err)
			}
		}

		if err := targetConn.ClearSecrets(); err != nil {
			log.Warnf("[ConnectVPN] ClearSecrets failed (non-fatal): %v", err)
		} else {
			log.Infof("[ConnectVPN] Cleared stale stored secrets for %s", connName)
		}

		log.Infof("[ConnectVPN] GlobalProtect SAML cookie cached for %s, proceeding with activation", connName)
	case "":
		plugin := pluginAuthDialog(vpnServiceType, vpnData)
		if plugin == nil {
			break
		}
		if strings.Contains(vpnServiceType, "openconnect") {
			if err := b.ensureOpenConnectAgentFlags(targetConn, vpnData); err != nil {
				return fmt.Errorf("failed to prepare OpenConnect connection: %w", err)
			}
		}
		storedSecrets = storedVPNSecrets(targetConn)
		vpnSecrets, err = b.handleVPNAuthDialog(targetConn, *plugin, connName, targetUUID, vpnServiceType, vpnData, storedSecrets)
		if err != nil {
			return fmt.Errorf("VPN authentication failed: %w", err)
		}
	}

	if openConnectAuth != nil {
		vpnSecrets = openConnectSecrets(openConnectAuth.Cookie, openConnectAuth.Host, openConnectAuth.Fingerprint)
		if authAction == "openconnect_password" && openConnectAuth.Resolve != "" {
			vpnSecrets["resolve"] = openConnectAuth.Resolve
		}
	}
	if (authAction == "" || authAction == "openconnect_password") && markSecretsNotSaved(vpnData, vpnSecrets, storedSecrets) {
		if err := b.writeVPNData(targetConn, vpnData); err != nil {
			return fmt.Errorf("failed to prepare VPN connection: %w", err)
		}
	}
	if vpnSecrets != nil {
		b.cachedVPNSecretsMu.Lock()
		b.cachedVPNSecrets = &cachedVPNSecrets{ConnectionUUID: targetUUID, Secrets: vpnSecrets}
		b.cachedVPNSecretsMu.Unlock()
		log.Infof("[ConnectVPN] VPN authentication cached for %s, proceeding with activation", connName)
	}

	b.stateMutex.Lock()
	b.state.IsConnectingVPN = true
	b.state.ConnectingVPNUUID = targetUUID
	b.connectingVPNPath = ""
	b.connectingVPNAttempt++
	attempt := b.connectingVPNAttempt
	b.stateMutex.Unlock()

	if b.onStateChange != nil {
		b.onStateChange()
	}

	nm := b.nmConn.(gonetworkmanager.NetworkManager)
	activeConn, err := nm.ActivateConnection(targetConn, nil, nil)
	if err != nil {
		b.stateMutex.Lock()
		if b.connectingVPNAttempt == attempt {
			b.state.IsConnectingVPN = false
			b.state.ConnectingVPNUUID = ""
		}
		b.stateMutex.Unlock()

		if b.onStateChange != nil {
			b.onStateChange()
		}

		return fmt.Errorf("failed to activate VPN: %w", err)
	}

	b.stateMutex.Lock()
	current := b.connectingVPNAttempt == attempt
	if current {
		b.connectingVPNPath = activeConn.GetPath()
	}
	b.stateMutex.Unlock()

	// The activation may have failed and gone already, with no further signal to come.
	if current {
		b.updateVPNConnectionState()
		if b.onStateChange != nil {
			b.onStateChange()
		}
	}

	return nil
}

// endConnectingVPN ends the connecting state with its result, unless the attempt
// was cancelled or replaced while its caller was asking NM.
func (b *NetworkManagerBackend) endConnectingVPN(attempt uint64, failed bool) bool {
	b.stateMutex.Lock()
	defer b.stateMutex.Unlock()
	uuid := b.state.ConnectingVPNUUID
	if uuid == "" || b.connectingVPNAttempt != attempt {
		return false
	}
	b.state.IsConnectingVPN = false
	b.state.ConnectingVPNUUID = ""

	if failed {
		b.state.LastError = "VPN connection failed"
		if b.state.VPNError == "" {
			b.state.VPNError = "VPN connection failed"
		}
		b.state.VPNErrorUuid = uuid
		return true
	}
	b.state.LastError = ""
	if b.state.VPNErrorUuid == uuid {
		b.state.VPNError = ""
		b.state.VPNErrorUuid = ""
	}
	return true
}

func detectVPNAuthAction(serviceType string, data map[string]string) string {
	if data == nil {
		return ""
	}

	switch {
	case strings.Contains(serviceType, "openconnect"):
		protocol := data["protocol"]
		if needsExternalBrowserAuth(protocol, data["authtype"], data["username"], data) {
			switch protocol {
			case "gp":
				return "gp_saml"
			case "fortinet":
				return "fortinet_saml"
			default:
				log.Infof("[VPN] External browser auth detected for protocol '%s' but only GlobalProtect (gp) and Fortinet are currently supported", protocol)
				return ""
			}
		}
		if authtype := data["authtype"]; authtype == "password" || authtype == "" {
			return "openconnect_password"
		}
	case strings.Contains(serviceType, "openvpn"):
		connType := data["connection-type"]
		username := data["username"]
		if (connType == "password" || connType == "password-tls") && username == "" {
			return "openvpn_username"
		}
	}
	return ""
}

// vpnPluginLogin reports whether the plugin's auth dialog, not a DMS flow, logs in this profile.
func vpnPluginLogin(serviceType string, data map[string]string) bool {
	switch {
	case data == nil, strings.Contains(serviceType, "openvpn"):
		return false
	case strings.Contains(serviceType, "openconnect"):
		pkcs11 := data["authtype"] == "cert" && strings.HasPrefix(data["usercert"], "pkcs11:")
		return !pkcs11 && detectVPNAuthAction(serviceType, data) == ""
	}
	return true
}

func pluginAuthDialog(serviceType string, data map[string]string) *VPNPlugin {
	if !vpnPluginLogin(serviceType, data) {
		return nil
	}
	return authDialogPlugin(scanVPNPlugins(), serviceType)
}

func setOpenConnectAgentFlags(data map[string]string) bool {
	changed := false
	for _, field := range []string{"cookie", "gateway", "gwcert"} {
		key := field + "-flags"
		if data[key] != "2" {
			data[key] = "2"
			changed = true
		}
	}
	return changed
}

// NM drops secrets an agent returns for keys without flags, which count as system-owned.
// Keys already stored with the same value stay system-owned, or the update would drop them.
func markSecretsNotSaved(data, secrets, stored map[string]string) bool {
	changed := false
	for k, v := range secrets {
		if saved, ok := stored[k]; ok && saved == v {
			continue
		}
		if _, ok := data[k+"-flags"]; !ok {
			data[k+"-flags"] = "2"
			changed = true
		}
	}
	return changed
}

func (b *NetworkManagerBackend) ensureOpenConnectAgentFlags(conn gonetworkmanager.Connection, data map[string]string) error {
	if !setOpenConnectAgentFlags(data) {
		return nil
	}
	return b.writeVPNData(conn, data)
}

func (b *NetworkManagerBackend) writeVPNData(conn gonetworkmanager.Connection, data map[string]string) error {
	err := UpdateConnectionProfile(b.nmObject(conn.GetPath()), true, func(s nmSettings) error {
		if _, ok := s["vpn"]; !ok {
			return fmt.Errorf("VPN settings are missing")
		}
		merged := vpnStringMap(s, "data")
		maps.Copy(merged, data)
		setSettingValue(s, "vpn", "data", merged)
		return nil
	})
	if err != nil {
		return fmt.Errorf("failed to set NetworkManager secret-agent flags: %w", err)
	}
	return nil
}

// vpnStringMap returns a copy of the a{ss} value at vpn.<key>, empty if unset.
func vpnStringMap(s nmSettings, key string) map[string]string {
	out := map[string]string{}
	if m, ok := s["vpn"][key].Value().(map[string]string); ok {
		maps.Copy(out, m)
	}
	return out
}

func (b *NetworkManagerBackend) handleOpenConnectPasswordAuth(
	ctx context.Context,
	targetConn gonetworkmanager.Connection,
	connName, targetUUID, vpnServiceType string,
	data, secrets map[string]string,
) (*openConnectAuthResult, error) {
	username := data["username"]

	password := secrets["password"]
	// A list of pins: an HA gateway answers from several nodes, each with its own certificate.
	trustedCerts := secrets["certificate:"+data["gateway"]]
	if trustedCerts == "" {
		trustedCerts = secrets["gwcert"]
	}

	var reply PromptReply
	if username == "" || password == "" {
		if b.promptBroker == nil {
			return nil, fmt.Errorf("password authentication requires an interactive prompt")
		}

		fieldsInfo := []FieldInfo{}
		if username == "" {
			fieldsInfo = append(fieldsInfo, FieldInfo{Name: "username", Label: "Username", IsSecret: false})
		}
		if password == "" {
			fieldsInfo = append(fieldsInfo, FieldInfo{Name: "password", Label: "Password", IsSecret: true})
		}

		var err error
		reply, err = b.askVPNSecrets(ctx, targetConn, connName, targetUUID, vpnServiceType, fieldsInfo)
		if err != nil {
			return nil, err
		}
		if username == "" {
			username = reply.Secrets["username"]
		}
		if password == "" {
			password = reply.Secrets["password"]
		}
	}

	auth, err := runOpenConnectPasswordAuth(ctx, data, username, password, trustedCerts)
	persistentSecrets := map[string]string{}
	var authErr *openConnectAuthError
	if err != nil && errors.As(err, &authErr) && authErr.serverCert != "" && !serverCertPinned(trustedCerts, authErr.serverCert) {
		if b.promptBroker == nil {
			return nil, fmt.Errorf("VPN server certificate is untrusted: %s", authErr.serverCert)
		}

		reason := "server-certificate"
		if trustedCerts != "" {
			reason = "server-certificate-changed"
		}

		token, promptErr := b.promptBroker.Ask(ctx, PromptRequest{
			Name:           connName,
			ConnType:       "vpn",
			VpnService:     vpnServiceType,
			SettingName:    "vpn",
			Hints:          []string{authErr.serverCert},
			Reason:         reason,
			ConnectionId:   connName,
			ConnectionUuid: targetUUID,
			ConnectionPath: string(targetConn.GetPath()),
		})
		if promptErr != nil {
			return nil, fmt.Errorf("failed to request certificate confirmation: %w", promptErr)
		}
		if _, promptErr = b.promptBroker.Wait(ctx, token); promptErr != nil {
			return nil, fmt.Errorf("certificate confirmation failed: %w", promptErr)
		}

		updatedCerts := appendServerCertPin(trustedCerts, authErr.serverCert)
		auth, err = runOpenConnectPasswordAuth(ctx, data, username, password, updatedCerts)
		if err == nil {
			persistentSecrets["certificate:"+data["gateway"]] = updatedCerts
		}
	}
	if err != nil {
		return nil, err
	}

	if len(reply.Secrets) > 0 || len(persistentSecrets) > 0 {
		creds := &pendingVPNCredentials{
			ConnectionPath:    string(targetConn.GetPath()),
			PersistentSecrets: persistentSecrets,
		}
		if _, ok := reply.Secrets["username"]; ok {
			creds.Username = username
		}
		if reply.Save {
			creds.Username = username
			creds.Password = password
			creds.Secrets = map[string]string{"password": password}
			creds.SavePassword = true
		}
		b.pendingVPNSaveMu.Lock()
		b.pendingVPNSave = creds
		b.pendingVPNSaveMu.Unlock()
	}

	return auth, nil
}

func storedVPNSecrets(conn gonetworkmanager.Connection) map[string]string {
	if stored, err := conn.GetSecrets("vpn"); err == nil {
		if saved, ok := stored["vpn"]["secrets"].(map[string]string); ok {
			return saved
		}
	}
	return map[string]string{}
}

// With one password on stdin, a server that resends its form after a wrong password
// looks the same as one asking for more fields. Fortinet keeps reporting that as an error.
func openConnectDialogFallback(err error, data map[string]string) bool {
	var authErr *openConnectAuthError
	return errors.As(err, &authErr) && authErr.needsInput && data["protocol"] != "fortinet"
}

// In external UI mode the fields the dialog marks to ask go to the DMS prompt instead of its own window.
func (b *NetworkManagerBackend) handleVPNAuthDialog(
	targetConn gonetworkmanager.Connection,
	plugin VPNPlugin,
	connName, targetUUID, vpnServiceType string,
	data, stored map[string]string,
) (map[string]string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()

	secrets, fields, err := runVPNAuthDialog(ctx, vpnAuthDialogRequest{
		Dialog:      plugin.AuthDialog,
		UUID:        targetUUID,
		Name:        connName,
		ServiceType: vpnServiceType,
		ExternalUI:  plugin.ExternalUIMode,
		Data:        data,
		Secrets:     stored,
	})
	if err != nil || !plugin.ExternalUIMode {
		// The openconnect dialog closed without logging in still exits 0, just without a cookie.
		if err == nil && strings.Contains(vpnServiceType, "openconnect") && secrets["cookie"] == "" {
			return nil, errVPNAuthDialogCancelled
		}
		return secrets, err
	}

	secrets = map[string]string{}
	var ask []FieldInfo
	var unasked []string
	for _, f := range fields {
		switch {
		case !secretFlagsAgentAsks(data[f.Name+"-flags"]):
			if f.ShouldAsk {
				unasked = append(unasked, cmp.Or(f.Label, f.Name))
			}
		case f.ShouldAsk:
			ask = append(ask, FieldInfo{Name: f.Name, Label: cmp.Or(f.Label, f.Name), IsSecret: f.IsSecret})
		case f.Value != "":
			secrets[f.Name] = f.Value
		}
	}
	b.stateMutex.Lock()
	b.vpnUnaskedFields = unasked
	b.stateMutex.Unlock()
	if len(ask) == 0 {
		if len(secrets) == 0 {
			return nil, nil
		}
		return secrets, nil
	}
	if b.promptBroker == nil {
		return nil, fmt.Errorf("VPN authentication requires an interactive prompt")
	}

	reply, err := b.askVPNSecrets(ctx, targetConn, connName, targetUUID, vpnServiceType, ask)
	if err != nil {
		return nil, err
	}
	if reply.Cancel {
		return nil, errVPNLoginCancelled
	}

	maps.Copy(secrets, reply.Secrets)
	if reply.Save {
		b.pendingVPNSaveMu.Lock()
		b.pendingVPNSave = &pendingVPNCredentials{
			ConnectionPath: string(targetConn.GetPath()),
			Secrets:        reply.Secrets,
			SavePassword:   true,
		}
		b.pendingVPNSaveMu.Unlock()
	}
	return secrets, nil
}

func (b *NetworkManagerBackend) askVPNSecrets(
	ctx context.Context,
	targetConn gonetworkmanager.Connection,
	connName, targetUUID, vpnServiceType string,
	fieldsInfo []FieldInfo,
) (PromptReply, error) {
	fields := make([]string, len(fieldsInfo))
	for i, f := range fieldsInfo {
		fields[i] = f.Name
	}
	token, err := b.promptBroker.Ask(ctx, PromptRequest{
		Name:           connName,
		ConnType:       "vpn",
		VpnService:     vpnServiceType,
		SettingName:    "vpn",
		Fields:         fields,
		FieldsInfo:     fieldsInfo,
		Reason:         "required",
		ConnectionId:   connName,
		ConnectionUuid: targetUUID,
		ConnectionPath: string(targetConn.GetPath()),
	})
	if err != nil {
		return PromptReply{}, fmt.Errorf("failed to request credentials: %w", err)
	}
	reply, err := b.promptBroker.Wait(ctx, token)
	if err != nil {
		return PromptReply{}, fmt.Errorf("credentials prompt failed: %w", err)
	}
	return reply, nil
}

func serverCertPins(trusted string) []string {
	pins := []string{}
	for pin := range strings.SplitSeq(trusted, ",") {
		if pin = strings.TrimSpace(pin); pin != "" {
			pins = append(pins, pin)
		}
	}
	return pins
}

// Unlike certDigestTrusted, pins are base64 and must match case sensitively.
func serverCertPinned(trusted, pin string) bool {
	return slices.Contains(serverCertPins(trusted), pin)
}

func appendServerCertPin(trusted, pin string) string {
	pins := serverCertPins(trusted)
	if !slices.Contains(pins, pin) {
		pins = append(pins, pin)
	}
	return strings.Join(pins, ",")
}

func suggestedOpenConnectServerCert(output string) string {
	for field := range strings.FieldsSeq(output) {
		field = strings.Trim(field, "'\".,")
		if strings.HasPrefix(field, "pin-sha256:") {
			return field
		}
	}
	return ""
}

func (b *NetworkManagerBackend) handleOpenVPNUsernameAuth(targetConn gonetworkmanager.Connection, connName, targetUUID, vpnServiceType string) error {
	log.Infof("[ConnectVPN] OpenVPN requires username in vpn.data - prompting before activation")

	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()

	reply, err := b.askVPNSecrets(ctx, targetConn, connName, targetUUID, vpnServiceType,
		[]FieldInfo{{Name: "username", Label: "Username", IsSecret: false}, {Name: "password", Label: "Password", IsSecret: true}})
	if err != nil {
		return err
	}

	if reply.Cancel {
		return errVPNLoginCancelled
	}

	username := reply.Secrets["username"]
	password := reply.Secrets["password"]
	if username == "" {
		return nil
	}

	err = UpdateConnectionProfile(b.nmObject(targetConn.GetPath()), true, func(s nmSettings) error {
		data := vpnStringMap(s, "data")
		data["username"] = username
		setSettingValue(s, "vpn", "data", data)
		return nil
	})
	if err != nil {
		return fmt.Errorf("failed to save username: %w", err)
	}
	log.Infof("[ConnectVPN] Username saved to connection")

	if password != "" {
		b.cachedVPNCredsMu.Lock()
		b.cachedVPNCreds = &cachedVPNCredentials{
			ConnectionUUID: targetUUID,
			Password:       password,
			SavePassword:   reply.Save,
		}
		b.cachedVPNCredsMu.Unlock()
		log.Infof("[ConnectVPN] Cached password for GetSecrets")
	}

	return nil
}

func (b *NetworkManagerBackend) DisconnectVPN(uuidOrName string) error {
	cancelled := b.cancelBrowserLoginFor(uuidOrName)

	nm := b.nmConn.(gonetworkmanager.NetworkManager)

	activeConns, err := nm.GetPropertyActiveConnections()
	if err != nil {
		return fmt.Errorf("failed to get active connections: %w", err)
	}

	log.Debugf("[DisconnectVPN] Looking for VPN: %s", uuidOrName)

	for _, activeConn := range activeConns {
		connType, err := activeConn.GetPropertyType()
		if err != nil {
			continue
		}

		if connType != "vpn" && connType != "wireguard" {
			continue
		}

		uuid, _ := activeConn.GetPropertyUUID()
		id, _ := activeConn.GetPropertyID()
		state, _ := activeConn.GetPropertyState()

		log.Debugf("[DisconnectVPN] Found active VPN: uuid=%s id=%s state=%d", uuid, id, state)

		if uuid == uuidOrName || id == uuidOrName {
			log.Infof("[DisconnectVPN] Deactivating VPN: %s (state=%d)", id, state)
			b.stopConnectingVPN(uuid)
			if err := nm.DeactivateConnection(activeConn); err != nil {
				// NM may already have dropped the activation whose secrets request was cancelled.
				if cancelled == nil || !cancelled.FromAgent {
					return fmt.Errorf("failed to deactivate VPN: %w", err)
				}
				log.Warnf("[DisconnectVPN] Failed to deactivate VPN after cancelling its login: %v", err)
			}
			b.ListActiveVPN()
			if b.onStateChange != nil {
				b.onStateChange()
			}
			return nil
		}
	}

	log.Warnf("[DisconnectVPN] VPN not found in active connections: %s", uuidOrName)

	s := b.settings
	if s == nil {
		var err error
		s, err = gonetworkmanager.NewSettings()
		if err != nil {
			return fmt.Errorf("VPN connection not active and cannot access settings: %w", err)
		}
		b.settings = s
	}

	settingsMgr := s.(gonetworkmanager.Settings)
	connections, err := settingsMgr.ListConnections()
	if err != nil {
		return fmt.Errorf("VPN connection not active: %s", uuidOrName)
	}

	for _, conn := range connections {
		settings, err := conn.GetSettings()
		if err != nil {
			continue
		}

		connMeta, ok := settings["connection"]
		if !ok {
			continue
		}

		connType, _ := connMeta["type"].(string)
		if connType != "vpn" && connType != "wireguard" {
			continue
		}

		connID, _ := connMeta["id"].(string)
		connUUID, _ := connMeta["uuid"].(string)

		if connUUID == uuidOrName || connID == uuidOrName {
			log.Infof("[DisconnectVPN] VPN connection exists but not active: %s", connID)
			return nil
		}
	}

	return fmt.Errorf("VPN connection not found: %s", uuidOrName)
}

func (b *NetworkManagerBackend) DisconnectAllVPN() error {
	b.cancelBrowserLogin(func(browserLoginOwner) bool { return true }, true)
	b.stopConnectingVPN("")

	nm := b.nmConn.(gonetworkmanager.NetworkManager)

	activeConns, err := nm.GetPropertyActiveConnections()
	if err != nil {
		return fmt.Errorf("failed to get active connections: %w", err)
	}

	var lastErr error
	var disconnected bool
	for _, activeConn := range activeConns {
		connType, err := activeConn.GetPropertyType()
		if err != nil {
			continue
		}

		if connType != "vpn" && connType != "wireguard" {
			continue
		}

		if err := nm.DeactivateConnection(activeConn); err != nil {
			lastErr = err
			log.Warnf("Failed to deactivate VPN connection: %v", err)
		} else {
			disconnected = true
		}
	}

	if disconnected {
		b.ListActiveVPN()
		if b.onStateChange != nil {
			b.onStateChange()
		}
	}

	return lastErr
}

// stopConnectingVPN drops the connecting state for uuid ("" for any VPN) before
// a deactivation, so the ending activation is not reported as a failure.
func (b *NetworkManagerBackend) stopConnectingVPN(uuid string) {
	b.stateMutex.Lock()
	connecting := b.state.ConnectingVPNUUID
	if connecting == "" || (uuid != "" && connecting != uuid) {
		b.stateMutex.Unlock()
		return
	}
	b.state.IsConnectingVPN = false
	b.state.ConnectingVPNUUID = ""
	b.stateMutex.Unlock()

	b.cachedPKCS11Mu.Lock()
	b.cachedPKCS11PIN = nil
	b.cachedPKCS11Mu.Unlock()
	b.cachedVPNSecretsMu.Lock()
	b.cachedVPNSecrets = nil
	b.cachedVPNSecretsMu.Unlock()
	b.pendingVPNSaveMu.Lock()
	b.pendingVPNSave = nil
	b.pendingVPNSaveMu.Unlock()

	if b.onStateChange != nil {
		b.onStateChange()
	}
}

func (b *NetworkManagerBackend) ClearVPNCredentials(uuidOrName string) error {
	s := b.settings
	if s == nil {
		var err error
		s, err = gonetworkmanager.NewSettings()
		if err != nil {
			return fmt.Errorf("failed to get settings: %w", err)
		}
		b.settings = s
	}

	settingsMgr := s.(gonetworkmanager.Settings)
	connections, err := settingsMgr.ListConnections()
	if err != nil {
		return fmt.Errorf("failed to get connections: %w", err)
	}

	for _, conn := range connections {
		settings, err := conn.GetSettings()
		if err != nil {
			continue
		}

		connMeta, ok := settings["connection"]
		if !ok {
			continue
		}

		connType, _ := connMeta["type"].(string)
		if connType != "vpn" && connType != "wireguard" {
			continue
		}

		connID, _ := connMeta["id"].(string)
		connUUID, _ := connMeta["uuid"].(string)

		if connUUID == uuidOrName || connID == uuidOrName {
			if connType == "vpn" {
				err := UpdateConnectionProfile(b.nmObject(conn.GetPath()), true, func(s nmSettings) error {
					if _, ok := s["vpn"]; !ok {
						return nil
					}
					deleteSettingValue(s, "vpn", "secrets")
					data := vpnStringMap(s, "data")
					data["password-flags"] = "1"
					setSettingValue(s, "vpn", "data", data)
					return nil
				})
				if err != nil {
					return err
				}
			}

			if err := conn.ClearSecrets(); err != nil {
				log.Warnf("ClearSecrets call failed (may not be critical): %v", err)
			}

			log.Infof("Cleared credentials for VPN: %s", connID)
			return nil
		}
	}

	return fmt.Errorf("VPN connection not found: %s", uuidOrName)
}

func (b *NetworkManagerBackend) updateVPNConnectionState() {
	b.stateMutex.RLock()
	isConnectingVPN := b.state.IsConnectingVPN
	connectingVPNUUID := b.state.ConnectingVPNUUID
	activated := b.connectingVPNPath != ""
	attempt := b.connectingVPNAttempt
	b.stateMutex.RUnlock()

	if !isConnectingVPN || connectingVPNUUID == "" {
		return
	}

	nm := b.nmConn.(gonetworkmanager.NetworkManager)
	activeConns, err := nm.GetPropertyActiveConnections()
	if err != nil {
		return
	}

	foundConnection := false
	for _, activeConn := range activeConns {
		connType, err := activeConn.GetPropertyType()
		if err != nil {
			continue
		}

		if connType != "vpn" && connType != "wireguard" {
			continue
		}

		connUUID, err := activeConn.GetPropertyUUID()
		if err != nil {
			continue
		}

		state, _ := activeConn.GetPropertyState()
		stateReason, _ := activeConn.GetPropertyStateFlags()

		if connUUID == connectingVPNUUID {
			foundConnection = true

			switch state {
			case 2:
				log.Infof("[updateVPNConnectionState] VPN connection successful: %s", connUUID)
				if !b.endConnectingVPN(attempt, false) {
					return
				}

				// Clear cached one-shot authentication values on success.
				b.cachedPKCS11Mu.Lock()
				b.cachedPKCS11PIN = nil
				b.cachedPKCS11Mu.Unlock()
				b.cachedVPNSecretsMu.Lock()
				b.cachedVPNSecrets = nil
				b.cachedVPNSecretsMu.Unlock()

				b.pendingVPNSaveMu.Lock()
				pending := b.pendingVPNSave
				b.pendingVPNSave = nil
				b.pendingVPNSaveMu.Unlock()

				if pending != nil {
					go b.saveVPNCredentials(pending)
				}
				return
			case 4:
				log.Warnf("[updateVPNConnectionState] VPN connection failed/deactivated: %s (state=%d, flags=%d)", connUUID, state, stateReason)
				if !b.endConnectingVPN(attempt, true) {
					return
				}

				// Clear cached one-shot authentication values on failure.
				b.cachedPKCS11Mu.Lock()
				b.cachedPKCS11PIN = nil
				b.cachedPKCS11Mu.Unlock()
				b.cachedVPNSecretsMu.Lock()
				b.cachedVPNSecrets = nil
				b.cachedVPNSecretsMu.Unlock()
				b.pendingVPNSaveMu.Lock()
				b.pendingVPNSave = nil
				b.pendingVPNSaveMu.Unlock()
				return
			}
		}
	}

	// Until ActivateConnection returns, NM may not have added the activation yet.
	if !foundConnection && activated {
		log.Warnf("[updateVPNConnectionState] VPN connection no longer exists: %s", connectingVPNUUID)
		if !b.endConnectingVPN(attempt, true) {
			return
		}

		// Clear cached one-shot authentication values.
		b.cachedPKCS11Mu.Lock()
		b.cachedPKCS11PIN = nil
		b.cachedPKCS11Mu.Unlock()
		b.cachedVPNSecretsMu.Lock()
		b.cachedVPNSecrets = nil
		b.cachedVPNSecretsMu.Unlock()
		b.pendingVPNSaveMu.Lock()
		b.pendingVPNSave = nil
		b.pendingVPNSaveMu.Unlock()
	}
}

func (b *NetworkManagerBackend) saveVPNCredentials(creds *pendingVPNCredentials) {
	log.Infof("[saveVPNCredentials] Saving credentials for %s (username=%v, savePassword=%v)",
		creds.ConnectionPath, creds.Username != "", creds.SavePassword)

	newSecrets := maps.Clone(creds.PersistentSecrets)
	if newSecrets == nil {
		newSecrets = map[string]string{}
	}
	if creds.SavePassword {
		toSave := creds.Secrets
		if len(toSave) == 0 {
			toSave = map[string]string{"password": creds.Password}
		}
		maps.Copy(newSecrets, toSave)
	}
	if len(newSecrets) > 0 {
		log.Infof("[saveVPNCredentials] Saving %d secret field(s)", len(newSecrets))
	}

	err := UpdateConnectionProfile(b.nmObject(dbus.ObjectPath(creds.ConnectionPath)), true, func(s nmSettings) error {
		data := vpnStringMap(s, "data")
		if creds.Username != "" {
			data["username"] = creds.Username
		}
		maps.Copy(data, creds.PersistentData)

		if len(newSecrets) > 0 {
			secs := vpnStringMap(s, "secrets")
			for field, value := range newSecrets {
				secs[field] = value
				data[field+"-flags"] = "0"
			}
			setSettingValue(s, "vpn", "secrets", secs)
		}

		setSettingValue(s, "vpn", "data", data)
		return nil
	})
	if err != nil {
		log.Warnf("[saveVPNCredentials] %v", err)
		return
	}
	log.Infof("[saveVPNCredentials] Successfully saved credentials")
}

var vpnPluginDirs = []string{
	"/usr/lib/NetworkManager/VPN",
	"/usr/lib64/NetworkManager/VPN",
	"/etc/NetworkManager/VPN",
}

func scanVPNPlugins() []VPNPlugin {
	plugins := []VPNPlugin{}
	seen := make(map[string]bool)

	for _, dir := range vpnPluginDirs {
		entries, err := os.ReadDir(dir)
		if err != nil {
			continue
		}

		for _, entry := range entries {
			if !strings.HasSuffix(entry.Name(), ".name") {
				continue
			}

			filePath := filepath.Join(dir, entry.Name())
			plugin, err := parseVPNPluginFile(filePath)
			if err != nil {
				log.Debugf("Failed to parse VPN plugin file %s: %v", filePath, err)
				continue
			}

			if seen[plugin.ServiceType] {
				continue
			}
			seen[plugin.ServiceType] = true
			plugins = append(plugins, *plugin)
		}
	}
	return plugins
}

func (b *NetworkManagerBackend) ListVPNPlugins() ([]VPNPlugin, error) {
	plugins := scanVPNPlugins()

	sort.Slice(plugins, func(i, j int) bool {
		return strings.ToLower(plugins[i].Name) < strings.ToLower(plugins[j].Name)
	})

	return plugins, nil
}

func authDialogPlugin(plugins []VPNPlugin, serviceType string) *VPNPlugin {
	for _, plugin := range plugins {
		if plugin.ServiceType != serviceType && plugin.ServiceType != "org.freedesktop.NetworkManager."+serviceType {
			continue
		}
		if !filepath.IsAbs(plugin.AuthDialog) {
			return nil
		}
		info, err := os.Stat(plugin.AuthDialog)
		if err != nil || !info.Mode().IsRegular() || info.Mode()&0o111 == 0 {
			return nil
		}
		return &plugin
	}
	return nil
}

func parseVPNPluginFile(path string) (*VPNPlugin, error) {
	file, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer file.Close()

	plugin := &VPNPlugin{}
	scanner := bufio.NewScanner(file)
	group := ""

	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if strings.HasPrefix(line, "[") {
			group = line
			continue
		}
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}

		parts := strings.SplitN(line, "=", 2)
		if len(parts) != 2 {
			continue
		}

		key := strings.TrimSpace(parts[0])
		value := strings.TrimSpace(parts[1])

		switch key {
		case "name":
			plugin.Name = value
		case "service":
			plugin.ServiceType = value
		case "program":
			plugin.Program = value
		case "supports":
			plugin.Supports = strings.Split(value, ",")
			for i := range plugin.Supports {
				plugin.Supports[i] = strings.TrimSpace(plugin.Supports[i])
			}
		case "auth-dialog":
			if group == "[GNOME]" {
				plugin.AuthDialog = value
			}
		case "supports-external-ui-mode":
			if group == "[GNOME]" {
				plugin.ExternalUIMode = value == "true"
			}
		}
	}

	if plugin.ServiceType == "" {
		return nil, fmt.Errorf("plugin file missing service type")
	}

	plugin.FileExtensions = getVPNFileExtensions(plugin.ServiceType)

	return plugin, nil
}

func getVPNFileExtensions(serviceType string) []string {
	switch {
	case strings.Contains(serviceType, "openvpn"):
		return []string{".ovpn", ".conf"}
	case strings.Contains(serviceType, "wireguard"):
		return []string{".conf"}
	case strings.Contains(serviceType, "vpnc"), strings.Contains(serviceType, "cisco"):
		return []string{".pcf", ".conf"}
	case strings.Contains(serviceType, "openconnect"):
		return []string{".conf"}
	case strings.Contains(serviceType, "pptp"):
		return []string{".conf"}
	case strings.Contains(serviceType, "l2tp"):
		return []string{".conf"}
	case strings.Contains(serviceType, "strongswan"), strings.Contains(serviceType, "ipsec"):
		return []string{".conf", ".sswan"}
	default:
		return []string{".conf"}
	}
}

func (b *NetworkManagerBackend) ImportVPN(filePath string, name string) (*VPNImportResult, error) {
	if _, err := os.Stat(filePath); os.IsNotExist(err) {
		return &VPNImportResult{
			Success: false,
			Error:   fmt.Sprintf("file not found: %s", filePath),
		}, nil
	}

	if cfg := readOpenfortivpnConfig(filePath); cfg != nil {
		if name == "" {
			name = vpnNameFromPath(filePath)
		}
		return b.importOpenfortivpnConfig(cfg, name)
	}

	return b.importVPNWithNmcli(filePath, name)
}

var wgImportNameRe = lazyregexp.New(`[^A-Za-z0-9_=+.-]`)

// wireGuardImportName returns the interface name libnm will derive from the
// file name, and whether the file must be copied under that name first.
func wireGuardImportName(path string) (ifname string, needsCopy bool) {
	base, hasConf := strings.CutSuffix(filepath.Base(path), ".conf")
	if hasConf && len(base) >= 1 && len(base) <= 15 && base != "." && base != ".." && !wgImportNameRe().MatchString(base) {
		return base, false
	}
	clean := wgImportNameRe().ReplaceAllString(base, "")
	if len(clean) > 15 {
		clean = clean[:15]
	}
	if clean == "" || clean == "." || clean == ".." {
		clean = "wg0"
	}
	return clean, true
}

// looksLikeWireGuardConfig reports whether data has an [Interface] section
// containing a PrivateKey line.
func looksLikeWireGuardConfig(data []byte) bool {
	inInterface := false
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "[") {
			inInterface = strings.EqualFold(strings.TrimSpace(strings.Trim(line, "[]")), "interface")
			continue
		}
		if !inInterface {
			continue
		}
		if k, _, ok := strings.Cut(line, "="); ok && strings.EqualFold(strings.TrimSpace(k), "PrivateKey") {
			return true
		}
	}
	return false
}

// stageWireGuardImport copies a wg-quick file whose name libnm would reject to
// a private temp dir under a valid interface name. cleanup is always safe to call.
func stageWireGuardImport(filePath string) (stagedPath string, cleanup func(), err error) {
	cleanup = func() {}
	data, err := readEnterpriseFile("file", filePath)
	if err != nil || !looksLikeWireGuardConfig(data) {
		return filePath, cleanup, nil
	}
	ifname, needsCopy := wireGuardImportName(filePath)
	if !needsCopy {
		return filePath, cleanup, nil
	}
	dir, err := os.MkdirTemp("", "dms-wg-import-")
	if err != nil {
		return "", cleanup, err
	}
	cleanup = func() { _ = os.RemoveAll(dir) }
	staged := filepath.Join(dir, ifname+".conf")
	if err := os.WriteFile(staged, data, 0o600); err != nil {
		cleanup()
		return "", func() {}, err
	}
	return staged, cleanup, nil
}

func (b *NetworkManagerBackend) importVPNWithNmcli(filePath string, name string) (*VPNImportResult, error) {
	importPath, cleanup, err := stageWireGuardImport(filePath)
	defer cleanup()
	if err != nil {
		return &VPNImportResult{Success: false, Error: err.Error()}, nil
	}
	if importPath != filePath && name == "" {
		name = strings.TrimSuffix(filepath.Base(filePath), filepath.Ext(filePath))
	}

	vpnTypes := []string{"openvpn", "wireguard", "vpnc", "pptp", "l2tp", "openconnect", "strongswan"}

	var allErrors []error
	var outputStr string
	for _, vpnType := range vpnTypes {
		cmd := exec.Command("nmcli", "connection", "import", "type", vpnType, "file", importPath)
		cmd.Env = append(os.Environ(), "LC_ALL=C")
		output, err := cmd.CombinedOutput()
		if err == nil {
			outputStr = string(output)
			break
		}
		allErrors = append(allErrors, fmt.Errorf("%s: %s", vpnType, strings.TrimSpace(string(output))))
	}

	if len(allErrors) == len(vpnTypes) {
		return &VPNImportResult{
			Success: false,
			Error:   errors.Join(allErrors...).Error(),
		}, nil
	}
	connName, connUUID := parseNmcliAddedUUID(outputStr)

	if name != "" && connUUID != "" {
		if err := b.renameConnection(connUUID, name); err != nil {
			log.Warnf("Failed to rename imported VPN: %v", err)
		} else {
			connName = name
		}
	}

	if connUUID == "" {
		s := b.settings
		if s == nil {
			var settingsErr error
			s, settingsErr = gonetworkmanager.NewSettings()
			if settingsErr == nil {
				b.settings = s
			}
		}

		if s != nil {
			settingsMgr := s.(gonetworkmanager.Settings)
			connections, _ := settingsMgr.ListConnections()
			baseName := strings.TrimSuffix(filepath.Base(importPath), filepath.Ext(importPath))

			for _, conn := range connections {
				settings, err := conn.GetSettings()
				if err != nil {
					continue
				}
				connMeta, ok := settings["connection"]
				if !ok {
					continue
				}
				connType, _ := connMeta["type"].(string)
				if connType != "vpn" && connType != "wireguard" {
					continue
				}
				connID, _ := connMeta["id"].(string)
				if connID == baseName || (name != "" && connID == name) {
					connUUID, _ = connMeta["uuid"].(string)
					connName = connID
					break
				}
			}
		}
	}

	b.ListVPNProfiles()

	if b.onStateChange != nil {
		b.onStateChange()
	}

	return &VPNImportResult{
		Success: true,
		UUID:    connUUID,
		Name:    connName,
	}, nil
}

var nmcliAddedRe = lazyregexp.New(`'(.*)' \(([0-9a-fA-F-]{36})\)`)

// parseNmcliAddedUUID reads the last "Connection '<name>' (<uuid>)" line of
// C-locale nmcli add/import output.
func parseNmcliAddedUUID(output string) (name, uuid string) {
	matches := nmcliAddedRe().FindAllStringSubmatch(output, -1)
	if len(matches) == 0 {
		return "", ""
	}
	last := matches[len(matches)-1]
	return last[1], last[2]
}

func (b *NetworkManagerBackend) renameConnection(uuid, name string) error {
	settingsMgr, err := b.networkManagerSettings()
	if err != nil {
		return err
	}
	conn, err := settingsMgr.GetConnectionByUUID(uuid)
	if err != nil {
		return fmt.Errorf("connection %s not found: %w", uuid, err)
	}
	return UpdateConnectionProfile(b.nmObject(conn.GetPath()), true, func(s nmSettings) error {
		setSettingValue(s, "connection", "id", name)
		return nil
	})
}

func (b *NetworkManagerBackend) GetVPNConfig(uuidOrName string) (*VPNConfig, error) {
	s := b.settings
	if s == nil {
		var err error
		s, err = gonetworkmanager.NewSettings()
		if err != nil {
			return nil, fmt.Errorf("failed to get settings: %w", err)
		}
		b.settings = s
	}

	settingsMgr := s.(gonetworkmanager.Settings)
	connections, err := settingsMgr.ListConnections()
	if err != nil {
		return nil, fmt.Errorf("failed to get connections: %w", err)
	}

	for _, conn := range connections {
		settings, err := conn.GetSettings()
		if err != nil {
			continue
		}

		connMeta, ok := settings["connection"]
		if !ok {
			continue
		}

		connType, _ := connMeta["type"].(string)
		if connType != "vpn" && connType != "wireguard" {
			continue
		}

		connID, _ := connMeta["id"].(string)
		connUUID, _ := connMeta["uuid"].(string)

		if connUUID != uuidOrName && connID != uuidOrName {
			continue
		}

		autoconnect := true
		if ac, ok := connMeta["autoconnect"].(bool); ok {
			autoconnect = ac
		}

		config := &VPNConfig{
			UUID:        connUUID,
			Name:        connID,
			Type:        connType,
			Autoconnect: autoconnect,
			Data:        make(map[string]string),
		}

		if connType == "vpn" {
			if vpnSettings, ok := settings["vpn"]; ok {
				if svcType, ok := vpnSettings["service-type"].(string); ok {
					config.ServiceType = svcType
				}
				if dataMap, ok := vpnSettings["data"].(map[string]string); ok {
					for k, v := range dataMap {
						if !strings.Contains(strings.ToLower(k), "password") &&
							!strings.Contains(strings.ToLower(k), "secret") &&
							!strings.Contains(strings.ToLower(k), "key") {
							config.Data[k] = v
						}
					}
				}
			}
		}

		return config, nil
	}

	return nil, fmt.Errorf("VPN connection not found: %s", uuidOrName)
}

func (b *NetworkManagerBackend) UpdateVPNConfig(connUUID string, updates map[string]any) error {
	s := b.settings
	if s == nil {
		var err error
		s, err = gonetworkmanager.NewSettings()
		if err != nil {
			return fmt.Errorf("failed to get settings: %w", err)
		}
		b.settings = s
	}

	settingsMgr := s.(gonetworkmanager.Settings)
	connections, err := settingsMgr.ListConnections()
	if err != nil {
		return fmt.Errorf("failed to get connections: %w", err)
	}

	for _, conn := range connections {
		settings, err := conn.GetSettings()
		if err != nil {
			continue
		}

		connMeta, ok := settings["connection"]
		if !ok {
			continue
		}

		connType, _ := connMeta["type"].(string)
		if connType != "vpn" && connType != "wireguard" {
			continue
		}

		existingUUID, _ := connMeta["uuid"].(string)
		if existingUUID != connUUID {
			continue
		}

		err = UpdateConnectionProfile(b.nmObject(conn.GetPath()), true, func(s nmSettings) error {
			if name, ok := updates["name"].(string); ok && name != "" {
				setSettingValue(s, "connection", "id", name)
			}
			if autoconnect, ok := updates["autoconnect"].(bool); ok {
				setSettingValue(s, "connection", "autoconnect", autoconnect)
			}
			if updData, ok := updates["data"].(map[string]any); ok {
				if _, ok := s["vpn"]; ok {
					data := vpnStringMap(s, "data")
					for k, v := range updData {
						if strVal, ok := v.(string); ok {
							data[k] = strVal
						}
					}
					setSettingValue(s, "vpn", "data", data)
				}
			}
			return nil
		})
		if err != nil {
			return err
		}

		b.ListVPNProfiles()

		if b.onStateChange != nil {
			b.onStateChange()
		}

		return nil
	}

	return fmt.Errorf("VPN connection not found: %s", connUUID)
}

func (b *NetworkManagerBackend) SetVPNCredentials(connUUID string, username string, password string, saveToKeyring bool) error {
	s := b.settings
	if s == nil {
		var err error
		s, err = gonetworkmanager.NewSettings()
		if err != nil {
			return fmt.Errorf("failed to get settings: %w", err)
		}
		b.settings = s
	}

	settingsMgr := s.(gonetworkmanager.Settings)
	connections, err := settingsMgr.ListConnections()
	if err != nil {
		return fmt.Errorf("failed to get connections: %w", err)
	}

	for _, conn := range connections {
		settings, err := conn.GetSettings()
		if err != nil {
			continue
		}

		connMeta, ok := settings["connection"]
		if !ok {
			continue
		}

		connType, _ := connMeta["type"].(string)
		if connType != "vpn" && connType != "wireguard" {
			continue
		}

		existingUUID, _ := connMeta["uuid"].(string)
		if existingUUID != connUUID {
			continue
		}

		err = UpdateConnectionProfile(b.nmObject(conn.GetPath()), true, func(s nmSettings) error {
			data := vpnStringMap(s, "data")
			if username != "" {
				data["username"] = username
			}
			if saveToKeyring {
				data["password-flags"] = "0"
			} else {
				data["password-flags"] = "2"
			}
			setSettingValue(s, "vpn", "data", data)

			if password != "" {
				secrets := vpnStringMap(s, "secrets")
				secrets["password"] = password
				setSettingValue(s, "vpn", "secrets", secrets)
			}
			return nil
		})
		if err != nil {
			return err
		}

		log.Infof("Updated VPN credentials for %s (save=%v)", connUUID, saveToKeyring)

		if b.onStateChange != nil {
			b.onStateChange()
		}

		return nil
	}

	return fmt.Errorf("VPN connection not found: %s", connUUID)
}

func (b *NetworkManagerBackend) DeleteVPN(uuidOrName string) error {
	b.cancelBrowserLoginFor(uuidOrName)

	active, _ := b.ListActiveVPN()
	for _, vpn := range active {
		if vpn.UUID == uuidOrName || vpn.Name == uuidOrName {
			if err := b.DisconnectVPN(uuidOrName); err != nil {
				log.Warnf("Failed to disconnect VPN before deletion: %v", err)
			}
			time.Sleep(200 * time.Millisecond)
			break
		}
	}

	s := b.settings
	if s == nil {
		var err error
		s, err = gonetworkmanager.NewSettings()
		if err != nil {
			return fmt.Errorf("failed to get settings: %w", err)
		}
		b.settings = s
	}

	settingsMgr := s.(gonetworkmanager.Settings)
	connections, err := settingsMgr.ListConnections()
	if err != nil {
		return fmt.Errorf("failed to get connections: %w", err)
	}

	for _, conn := range connections {
		settings, err := conn.GetSettings()
		if err != nil {
			continue
		}

		connMeta, ok := settings["connection"]
		if !ok {
			continue
		}

		connType, _ := connMeta["type"].(string)
		if connType != "vpn" && connType != "wireguard" {
			continue
		}

		connID, _ := connMeta["id"].(string)
		connUUID, _ := connMeta["uuid"].(string)

		if connUUID == uuidOrName || connID == uuidOrName {
			if err := conn.Delete(); err != nil {
				return fmt.Errorf("failed to delete VPN: %w", err)
			}

			b.ListVPNProfiles()

			if b.onStateChange != nil {
				b.onStateChange()
			}

			log.Infof("Deleted VPN connection: %s (%s)", connID, connUUID)
			return nil
		}
	}

	return fmt.Errorf("VPN connection not found: %s", uuidOrName)
}
