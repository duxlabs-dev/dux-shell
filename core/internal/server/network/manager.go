package network

import (
	"errors"
	"fmt"
	"slices"
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
	"github.com/duxlabs-dev/dux-shell/core/internal/systembus"
	"github.com/godbus/dbus/v5"
	"github.com/yeqown/go-qrcode/v2"
	"github.com/yeqown/go-qrcode/writer/standard"
)

// ErrNoNetworkBackend is returned when no supported network management daemon
// (NetworkManager, iwd, systemd-networkd, ConnMan, wpa_supplicant) is present
// on the system.
var ErrNoNetworkBackend = errors.New("no supported network backend found")

// ErrHotspotNotSupported is returned when the active backend does not implement
// hotspot operations.
var ErrHotspotNotSupported = errors.New("hotspot not supported by active network backend")

func newBackend(detection *DetectResult) (Backend, error) {
	switch detection.Backend {
	case BackendNetworkManager:
		nm, err := NewNetworkManagerBackend()
		if err != nil {
			return nil, fmt.Errorf("failed to create NetworkManager backend: %w", err)
		}
		return nm, nil

	case BackendIwd:
		iwd, err := NewIWDBackend()
		if err != nil {
			return nil, fmt.Errorf("failed to create iwd backend: %w", err)
		}
		return iwd, nil

	case BackendNetworkd:
		if detection.HasIwd && !detection.HasNM {
			wifi, err := NewIWDBackend()
			if err != nil {
				return nil, fmt.Errorf("failed to create iwd backend: %w", err)
			}
			l3, err := NewSystemdNetworkdBackend()
			if err != nil {
				return nil, fmt.Errorf("failed to create networkd backend: %w", err)
			}
			hybrid, err := NewHybridIwdNetworkdBackend(wifi, l3)
			if err != nil {
				return nil, fmt.Errorf("failed to create hybrid backend: %w", err)
			}
			return hybrid, nil
		} else {
			nd, err := NewSystemdNetworkdBackend()
			if err != nil {
				return nil, fmt.Errorf("failed to create networkd backend: %w", err)
			}
			return nd, nil
		}

	case BackendWpaSupplicant:
		wpa, err := NewWpaSupplicantBackend()
		if err != nil {
			return nil, fmt.Errorf("failed to create wpa_supplicant backend: %w", err)
		}
		return wpa, nil

	default:
		return nil, fmt.Errorf("%w: %s", ErrNoNetworkBackend, detection.ChosenReason)
	}
}

func NewManager() (*Manager, error) {
	// Taken first, so a loss while the backend starts is seen too.
	conn, connErr := dbus.SystemBus()

	detection, err := DetectNetworkStack()
	if err != nil {
		return nil, fmt.Errorf("failed to detect network stack: %w", err)
	}

	log.Infof("Network backend detection: %s", detection.ChosenReason)

	backend, err := newBackend(detection)
	if err != nil {
		return nil, err
	}

	m := &Manager{
		backend: backend,
		stack:   detection,
		state: &NetworkState{
			NetworkStatus:     StatusDisconnected,
			Preference:        PreferenceAuto,
			WiFiNetworks:      []WiFiNetwork{},
			SavedWiFiNetworks: []WiFiNetwork{},
			CellularDevices:   []CellularDevice{},
		},
		stateMutex: sync.RWMutex{},

		stopChan:              make(chan struct{}),
		dirty:                 make(chan struct{}, 1),
		credentialSubscribers: pubsub.Broker[CredentialPrompt]{BufSize: 16},
		closedSubscribers:     pubsub.Broker[CredentialClosed]{BufSize: 16},
	}

	m.promptBroker = NewSubscriptionBroker(m.broadcastCredentialPrompt, m.broadcastCredentialClosed)
	if err := backend.SetPromptBroker(m.promptBroker); err != nil {
		return nil, fmt.Errorf("failed to set prompt broker: %w", err)
	}

	if err := backend.Initialize(); err != nil {
		return nil, fmt.Errorf("failed to initialize backend: %w", err)
	}

	if err := m.syncStateFromBackend(); err != nil {
		return nil, fmt.Errorf("failed to sync initial state: %w", err)
	}

	m.notifierWg.Add(1)
	go m.notifier()

	if err := backend.StartMonitoring(m.onBackendStateChange); err != nil {
		m.Close()
		return nil, fmt.Errorf("failed to start monitoring: %w", err)
	}

	if connErr != nil {
		conn, connErr = dbus.SystemBus()
	}
	if connErr == nil && detection.Backend != BackendWpaSupplicant {
		m.followWG.Go(func() {
			systembus.Follow("network", conn, m.stopChan, m.replaceBackend)
		})
	}

	return m, nil
}

func (m *Manager) currentBackend() Backend {
	m.backendMu.RLock()
	defer m.backendMu.RUnlock()
	return m.backend
}

// Backends cache bus objects throughout, so a lost connection needs a new backend.
func (m *Manager) replaceBackend(conn *dbus.Conn) error {
	// First, since both agents may end up on the same connection and path.
	if !m.backendRetired {
		m.backendRetired = true
		m.promptBroker.Close()
		m.backend.Close()
	}

	next, err := newBackend(m.stack)
	if err != nil {
		return err
	}
	// Live before the backend, whose agent may prompt while it is still starting.
	broker := NewSubscriptionBroker(m.broadcastCredentialPrompt, m.broadcastCredentialClosed)
	m.backendMu.Lock()
	m.promptBroker = broker
	m.backendMu.Unlock()
	err = m.startBackend(next, broker)
	if err == nil && !conn.Connected() {
		err = errors.New("connection lost while starting the backend")
	}
	if err != nil {
		broker.Close()
		next.Close()
		return err
	}

	m.backendMu.Lock()
	m.backend = next
	m.backendMu.Unlock()
	m.backendRetired = false

	m.onBackendStateChange()
	return nil
}

func (m *Manager) startBackend(backend Backend, broker PromptBroker) error {
	if err := backend.SetPromptBroker(broker); err != nil {
		return fmt.Errorf("failed to set prompt broker: %w", err)
	}
	if err := backend.Initialize(); err != nil {
		return fmt.Errorf("failed to initialize backend: %w", err)
	}
	if err := backend.StartMonitoring(m.onBackendStateChange); err != nil {
		return fmt.Errorf("failed to start monitoring: %w", err)
	}
	return nil
}

// ErrConnectionEditorNotSupported is returned when the active backend does not
// implement the connection editor.
var ErrConnectionEditorNotSupported = errors.New("connection editor not supported by active network backend")

func (m *Manager) editorBackend() (ConnectionEditorBackend, bool) {
	backend, ok := m.currentBackend().(ConnectionEditorBackend)
	return backend, ok
}

func (m *Manager) ListConnectionProfiles() ([]ConnectionProfile, error) {
	backend, ok := m.editorBackend()
	if !ok {
		return nil, ErrConnectionEditorNotSupported
	}
	return backend.ListConnectionProfiles()
}

func (m *Manager) GetConnectionSettings(uuid string, withSecrets bool) (map[string]map[string]any, error) {
	backend, ok := m.editorBackend()
	if !ok {
		return nil, ErrConnectionEditorNotSupported
	}
	return backend.GetConnectionSettings(uuid, withSecrets)
}

// withEnterprise makes cfg authoritative for the 802-1x section.
func withEnterprise(patch SettingsPatch, cfg *EnterpriseConfig, isNew bool) (SettingsPatch, error) {
	if cfg == nil {
		return patch, nil
	}
	section, err := enterprise8021xPatch(*cfg, isNew)
	if err != nil {
		return nil, err
	}
	if patch == nil {
		patch = SettingsPatch{}
	}
	if _, dup := patch["802-1x"]; dup {
		log.Debugf("connection editor: dropping 802-1x from settings, enterprise param wins")
	}
	patch["802-1x"] = section
	return patch, nil
}

func (m *Manager) UpdateConnectionSettings(uuid string, patch SettingsPatch, persist bool, enterprise *EnterpriseConfig) error {
	backend, ok := m.editorBackend()
	if !ok {
		return ErrConnectionEditorNotSupported
	}
	patch, err := withEnterprise(patch, enterprise, false)
	if err != nil {
		return err
	}
	if err := backend.UpdateConnectionSettings(uuid, patch, persist); err != nil {
		return err
	}
	m.notifySubscribers()
	return nil
}

func (m *Manager) AddConnectionProfile(settings SettingsPatch, persist bool, enterprise *EnterpriseConfig) (string, error) {
	backend, ok := m.editorBackend()
	if !ok {
		return "", ErrConnectionEditorNotSupported
	}
	settings, err := withEnterprise(settings, enterprise, true)
	if err != nil {
		return "", err
	}
	uuid, err := backend.AddConnectionProfile(settings, persist)
	if err != nil {
		return "", err
	}
	m.notifySubscribers()
	return uuid, nil
}

func (m *Manager) GetConnectionEnterprise(uuid string) (EnterpriseConfig, error) {
	s, err := m.GetConnectionSettings(uuid, false)
	if err != nil {
		return EnterpriseConfig{}, err
	}
	cfg, ok := enterpriseConfigFromSettings(s)
	if !ok {
		return EnterpriseConfig{}, errors.New("connection has no 802.1X settings")
	}
	return cfg, nil
}

func (m *Manager) ActivateConnectionProfile(uuid, device string) error {
	backend, ok := m.editorBackend()
	if !ok {
		return ErrConnectionEditorNotSupported
	}
	if err := backend.ActivateConnectionProfile(uuid, device); err != nil {
		return err
	}
	m.notifySubscribers()
	return nil
}

func (m *Manager) DeactivateConnectionProfile(uuid string) error {
	backend, ok := m.editorBackend()
	if !ok {
		return ErrConnectionEditorNotSupported
	}
	if err := backend.DeactivateConnectionProfile(uuid); err != nil {
		return err
	}
	m.notifySubscribers()
	return nil
}

func (m *Manager) FirewallZones() ([]string, error) {
	backend, ok := m.editorBackend()
	if !ok {
		return nil, ErrConnectionEditorNotSupported
	}
	return backend.FirewallZones()
}

func (m *Manager) DeleteConnectionProfile(uuid string) error {
	backend, ok := m.editorBackend()
	if !ok {
		return ErrConnectionEditorNotSupported
	}
	if err := backend.DeleteConnectionProfile(uuid); err != nil {
		return err
	}
	m.notifySubscribers()
	return nil
}

func (m *Manager) DuplicateConnectionProfile(uuid, name string) (string, error) {
	backend, ok := m.editorBackend()
	if !ok {
		return "", ErrConnectionEditorNotSupported
	}
	newUUID, err := backend.DuplicateConnectionProfile(uuid, name)
	if err != nil {
		return "", err
	}
	m.notifySubscribers()
	return newUUID, nil
}

func (m *Manager) ExportConnectionProfile(uuid, path string) error {
	backend, ok := m.editorBackend()
	if !ok {
		return ErrConnectionEditorNotSupported
	}
	return backend.ExportConnectionProfile(uuid, path)
}

func (m *Manager) CheckConnectivity() (string, error) {
	backend, ok := m.editorBackend()
	if !ok {
		return "", ErrConnectionEditorNotSupported
	}
	state, err := backend.CheckConnectivity()
	if err != nil {
		return "", err
	}
	m.notifySubscribers()
	return state, nil
}

func (m *Manager) SetConnectivityCheckEnabled(enabled bool) error {
	backend, ok := m.editorBackend()
	if !ok {
		return ErrConnectionEditorNotSupported
	}
	if err := backend.SetConnectivityCheckEnabled(enabled); err != nil {
		return err
	}
	m.notifySubscribers()
	return nil
}

func (m *Manager) hotspotBackend() (HotspotBackend, bool) {
	backend, ok := m.currentBackend().(HotspotBackend)
	return backend, ok
}

func (m *Manager) syncStateFromBackend() error {
	// A slow read of a replaced backend must not land on top of the new one.
	m.syncMu.Lock()
	defer m.syncMu.Unlock()

	backendState, err := m.currentBackend().GetCurrentState()
	if err != nil {
		return err
	}
	_, hotspotSupported := m.hotspotBackend()
	_, editorSupported := m.editorBackend()

	m.stateMutex.Lock()
	m.state.ConnectionEditorSupported = editorSupported
	m.state.ConnectionProfilesRevision = backendState.ConnectionProfilesRevision
	m.state.Backend = backendState.Backend
	m.state.NetworkStatus = backendState.NetworkStatus
	m.state.EthernetIP = backendState.EthernetIP
	m.state.EthernetDevice = backendState.EthernetDevice
	m.state.EthernetConnected = backendState.EthernetConnected
	m.state.EthernetConnectionUuid = backendState.EthernetConnectionUuid
	m.state.EthernetDevices = backendState.EthernetDevices
	m.state.CellularIP = backendState.CellularIP
	m.state.CellularDevice = backendState.CellularDevice
	m.state.CellularConnected = backendState.CellularConnected
	m.state.CellularEnabled = backendState.CellularEnabled
	m.state.CellularHardwareEnabled = backendState.CellularHardwareEnabled
	m.state.CellularConnectionUuid = backendState.CellularConnectionUuid
	m.state.CellularDevices = backendState.CellularDevices
	m.state.CellularConnections = backendState.CellularConnections
	m.state.WiFiIP = backendState.WiFiIP
	m.state.WiFiDevice = backendState.WiFiDevice
	m.state.WiFiConnected = backendState.WiFiConnected
	m.state.WiFiEnabled = backendState.WiFiEnabled
	m.state.WiFiSSID = backendState.WiFiSSID
	m.state.WiFiBSSID = backendState.WiFiBSSID
	m.state.WiFiSignal = backendState.WiFiSignal
	m.state.WiFiNetworks = backendState.WiFiNetworks
	m.state.SavedWiFiNetworks = backendState.SavedWiFiNetworks
	m.state.WiFiDevices = backendState.WiFiDevices
	m.state.HotspotSupported = hotspotSupported
	if hotspotSupported {
		m.state.HotspotAvailable = backendState.HotspotAvailable
		m.state.HotspotConfigured = backendState.HotspotConfigured
		m.state.HotspotEnabled = backendState.HotspotEnabled
		m.state.HotspotActivating = backendState.HotspotActivating
		m.state.HotspotSecured = backendState.HotspotSecured
		m.state.HotspotSSID = backendState.HotspotSSID
		m.state.HotspotDevice = backendState.HotspotDevice
		m.state.HotspotBand = backendState.HotspotBand
		m.state.HotspotLastError = backendState.HotspotLastError
		m.state.HotspotChannel = backendState.HotspotChannel
		m.state.HotspotAddress = backendState.HotspotAddress
		m.state.HotspotUUID = backendState.HotspotUUID
		m.state.HotspotSecurity = backendState.HotspotSecurity
		m.state.HotspotHidden = backendState.HotspotHidden
	} else {
		m.state.HotspotAvailable = false
		m.state.HotspotConfigured = false
		m.state.HotspotEnabled = false
		m.state.HotspotActivating = false
		m.state.HotspotSecured = false
		m.state.HotspotSSID = ""
		m.state.HotspotDevice = ""
		m.state.HotspotBand = ""
		m.state.HotspotLastError = ""
		m.state.HotspotChannel = 0
		m.state.HotspotAddress = ""
		m.state.HotspotUUID = ""
		m.state.HotspotSecurity = ""
		m.state.HotspotHidden = false
	}
	m.state.Connectivity = backendState.Connectivity
	m.state.ConnectivityCheckEnabled = backendState.ConnectivityCheckEnabled
	m.state.ConnectivityCheckAvailable = backendState.ConnectivityCheckAvailable
	m.state.ConnectivityCheckURI = backendState.ConnectivityCheckURI
	m.state.WiredConnections = backendState.WiredConnections
	m.state.VPNProfiles = backendState.VPNProfiles
	m.state.VPNActive = backendState.VPNActive
	m.state.IsConnecting = backendState.IsConnecting
	m.state.ConnectingSSID = backendState.ConnectingSSID
	m.state.ConnectingDevice = backendState.ConnectingDevice
	m.state.LastError = backendState.LastError
	m.state.VPNError = backendState.VPNError
	m.state.VPNErrorUuid = backendState.VPNErrorUuid
	m.state.VPNBrowserLoginUuid = backendState.VPNBrowserLoginUuid
	m.stateMutex.Unlock()

	return nil
}

func (m *Manager) onBackendStateChange() {
	if err := m.syncStateFromBackend(); err != nil {
		log.Errorf("failed to sync state from backend: %v", err)
	}
	m.notifySubscribers()
}

func signalChangeSignificant(old, new uint8) bool {
	if old == 0 || new == 0 {
		return true
	}
	diff := int(new) - int(old)
	if diff < 0 {
		diff = -diff
	}
	return diff >= 5
}

func (m *Manager) snapshotState() NetworkState {
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()
	s := *m.state
	s.WiFiNetworks = append([]WiFiNetwork(nil), m.state.WiFiNetworks...)
	s.SavedWiFiNetworks = append([]WiFiNetwork(nil), m.state.SavedWiFiNetworks...)
	s.WiFiDevices = append([]WiFiDevice(nil), m.state.WiFiDevices...)
	s.WiredConnections = append([]WiredConnection(nil), m.state.WiredConnections...)
	s.EthernetDevices = append([]EthernetDevice(nil), m.state.EthernetDevices...)
	s.CellularConnections = append([]WiredConnection(nil), m.state.CellularConnections...)
	s.CellularDevices = append([]CellularDevice(nil), m.state.CellularDevices...)
	s.VPNProfiles = append([]VPNProfile(nil), m.state.VPNProfiles...)
	s.VPNActive = append([]VPNActive(nil), m.state.VPNActive...)
	return s
}

func stateChangedMeaningfully(old, new *NetworkState) bool {
	if old.NetworkStatus != new.NetworkStatus {
		return true
	}
	if old.Preference != new.Preference {
		return true
	}
	if old.EthernetConnected != new.EthernetConnected {
		return true
	}
	if old.EthernetIP != new.EthernetIP {
		return true
	}
	if old.CellularConnected != new.CellularConnected {
		return true
	}
	if old.CellularEnabled != new.CellularEnabled {
		return true
	}
	if old.CellularHardwareEnabled != new.CellularHardwareEnabled {
		return true
	}
	if old.CellularIP != new.CellularIP {
		return true
	}
	if old.WiFiConnected != new.WiFiConnected {
		return true
	}
	if old.WiFiEnabled != new.WiFiEnabled {
		return true
	}
	if old.WiFiSSID != new.WiFiSSID {
		return true
	}
	if old.WiFiBSSID != new.WiFiBSSID {
		return true
	}
	if old.WiFiIP != new.WiFiIP {
		return true
	}
	if old.HotspotSupported != new.HotspotSupported {
		return true
	}
	if old.ConnectionProfilesRevision != new.ConnectionProfilesRevision {
		return true
	}
	if old.ConnectionEditorSupported != new.ConnectionEditorSupported {
		return true
	}
	if old.HotspotAvailable != new.HotspotAvailable {
		return true
	}
	if old.HotspotConfigured != new.HotspotConfigured {
		return true
	}
	if old.HotspotEnabled != new.HotspotEnabled {
		return true
	}
	if old.HotspotActivating != new.HotspotActivating {
		return true
	}
	if old.HotspotSecured != new.HotspotSecured {
		return true
	}
	if old.HotspotLastError != new.HotspotLastError {
		return true
	}
	if old.HotspotSSID != new.HotspotSSID {
		return true
	}
	if old.HotspotDevice != new.HotspotDevice {
		return true
	}
	if old.HotspotBand != new.HotspotBand {
		return true
	}
	if old.HotspotChannel != new.HotspotChannel ||
		old.HotspotAddress != new.HotspotAddress ||
		old.HotspotUUID != new.HotspotUUID ||
		old.HotspotSecurity != new.HotspotSecurity ||
		old.HotspotHidden != new.HotspotHidden {
		return true
	}
	if old.Connectivity != new.Connectivity ||
		old.ConnectivityCheckEnabled != new.ConnectivityCheckEnabled ||
		old.ConnectivityCheckAvailable != new.ConnectivityCheckAvailable ||
		old.ConnectivityCheckURI != new.ConnectivityCheckURI {
		return true
	}
	if old.WiFiSignal != new.WiFiSignal && signalChangeSignificant(old.WiFiSignal, new.WiFiSignal) {
		return true
	}
	if old.IsConnecting != new.IsConnecting {
		return true
	}
	if old.ConnectingSSID != new.ConnectingSSID {
		return true
	}
	if old.LastError != new.LastError {
		return true
	}
	if old.VPNError != new.VPNError || old.VPNErrorUuid != new.VPNErrorUuid {
		return true
	}
	if old.VPNBrowserLoginUuid != new.VPNBrowserLoginUuid {
		return true
	}
	if len(old.WiFiNetworks) != len(new.WiFiNetworks) {
		return true
	}
	if len(old.SavedWiFiNetworks) != len(new.SavedWiFiNetworks) {
		return true
	}
	if len(old.WiFiDevices) != len(new.WiFiDevices) {
		return true
	}
	if len(old.WiredConnections) != len(new.WiredConnections) {
		return true
	}
	if len(old.EthernetDevices) != len(new.EthernetDevices) {
		return true
	}
	if len(old.CellularDevices) != len(new.CellularDevices) {
		return true
	}
	if len(old.CellularConnections) != len(new.CellularConnections) {
		return true
	}

	for i := range old.WiFiNetworks {
		oldNet := &old.WiFiNetworks[i]
		newNet := &new.WiFiNetworks[i]
		if oldNet.SSID != newNet.SSID {
			return true
		}
		if oldNet.Connected != newNet.Connected {
			return true
		}
		if oldNet.Saved != newNet.Saved {
			return true
		}
		if oldNet.Autoconnect != newNet.Autoconnect {
			return true
		}
	}

	for i := range old.SavedWiFiNetworks {
		oldNet := &old.SavedWiFiNetworks[i]
		newNet := &new.SavedWiFiNetworks[i]
		if oldNet.SSID != newNet.SSID {
			return true
		}
		if oldNet.Connected != newNet.Connected {
			return true
		}
		if oldNet.Autoconnect != newNet.Autoconnect {
			return true
		}
		if oldNet.OutOfRange != newNet.OutOfRange {
			return true
		}
	}

	// Per-device signal strength is intentionally not compared: it churns
	// constantly and the primary device's signal is already debounced above.
	for i := range old.WiFiDevices {
		oldDev := &old.WiFiDevices[i]
		newDev := &new.WiFiDevices[i]
		if oldDev.Name != newDev.Name {
			return true
		}
		if oldDev.State != newDev.State {
			return true
		}
		if oldDev.Connected != newDev.Connected {
			return true
		}
		if oldDev.APCapable != newDev.APCapable {
			return true
		}
		if oldDev.SSID != newDev.SSID {
			return true
		}
	}

	for i := range old.WiredConnections {
		oldNet := &old.WiredConnections[i]
		newNet := &new.WiredConnections[i]
		if oldNet.ID != newNet.ID {
			return true
		}
		if oldNet.IsActive != newNet.IsActive {
			return true
		}
		if oldNet.Device != newNet.Device {
			return true
		}
	}

	for i := range old.EthernetDevices {
		oldDev := &old.EthernetDevices[i]
		newDev := &new.EthernetDevices[i]
		if oldDev.Name != newDev.Name {
			return true
		}
		if oldDev.Connected != newDev.Connected {
			return true
		}
		if oldDev.State != newDev.State {
			return true
		}
		if oldDev.IP != newDev.IP {
			return true
		}
		if oldDev.ConnectionUUID != newDev.ConnectionUUID {
			return true
		}
		if !slices.Equal(oldDev.ProfileUUIDs, newDev.ProfileUUIDs) {
			return true
		}
	}

	for i := range old.CellularConnections {
		oldNet := &old.CellularConnections[i]
		newNet := &new.CellularConnections[i]
		if oldNet.ID != newNet.ID {
			return true
		}
		if oldNet.IsActive != newNet.IsActive {
			return true
		}
	}

	for i := range old.CellularDevices {
		oldDev := &old.CellularDevices[i]
		newDev := &new.CellularDevices[i]
		if oldDev.Name != newDev.Name {
			return true
		}
		if oldDev.Connected != newDev.Connected {
			return true
		}
		if oldDev.State != newDev.State {
			return true
		}
		if oldDev.IP != newDev.IP {
			return true
		}
		if oldDev.AccessTech != newDev.AccessTech {
			return true
		}
		if oldDev.SignalQuality != newDev.SignalQuality &&
			signalChangeSignificant(uint8(oldDev.SignalQuality), uint8(newDev.SignalQuality)) {
			return true
		}
	}

	// Check VPN profiles count
	if len(old.VPNProfiles) != len(new.VPNProfiles) {
		return true
	}

	// Check active VPN connections count or state
	if len(old.VPNActive) != len(new.VPNActive) {
		return true
	}

	// Check if any active VPN changed
	for i := range old.VPNActive {
		oldVPN := &old.VPNActive[i]
		newVPN := &new.VPNActive[i]
		if oldVPN.UUID != newVPN.UUID {
			return true
		}
		if oldVPN.State != newVPN.State {
			return true
		}
	}

	return false
}

func (m *Manager) GetState() NetworkState {
	return m.snapshotState()
}

func (m *Manager) Subscribe(id string) chan NetworkState {
	return m.subscribers.Subscribe(id)
}

func (m *Manager) Unsubscribe(id string, ch chan NetworkState) {
	m.subscribers.Unsubscribe(id, ch)
}

func (m *Manager) SubscribeCredentials(id string) chan CredentialPrompt {
	return m.credentialSubscribers.Subscribe(id)
}

func (m *Manager) UnsubscribeCredentials(id string, ch chan CredentialPrompt) {
	m.credentialSubscribers.Unsubscribe(id, ch)
}

func (m *Manager) SubscribeCredentialsClosed(id string) chan CredentialClosed {
	return m.closedSubscribers.Subscribe(id)
}

func (m *Manager) UnsubscribeCredentialsClosed(id string, ch chan CredentialClosed) {
	m.closedSubscribers.Unsubscribe(id, ch)
}

func (m *Manager) broadcastCredentialClosed(c CredentialClosed) {
	m.closedSubscribers.Publish(c)
}

func (m *Manager) broadcastCredentialPrompt(prompt CredentialPrompt) {
	m.credentialSubscribers.Publish(prompt)
}

func (m *Manager) notifier() {
	defer m.notifierWg.Done()
	pubsub.RunDebouncedNotifier(pubsub.DebouncedConfig[NetworkState]{
		MinGap:   100 * time.Millisecond,
		Stop:     m.stopChan,
		Dirty:    m.dirty,
		Snapshot: m.snapshotState,
		Changed:  stateChangedMeaningfully,
		Broker:   &m.subscribers,
	})
}

func (m *Manager) notifySubscribers() {
	select {
	case m.dirty <- struct{}{}:
	default:
	}
}

func (m *Manager) SubmitCredentials(token string, secrets map[string]string, save bool) error {
	return m.answerPrompt(token, PromptReply{Secrets: secrets, Save: save})
}

func (m *Manager) CancelCredentials(token string) error {
	return m.answerPrompt(token, PromptReply{Cancel: true})
}

func (m *Manager) answerPrompt(token string, reply PromptReply) error {
	m.backendMu.RLock()
	broker := m.promptBroker
	m.backendMu.RUnlock()
	if broker == nil {
		return errors.New("prompt broker not initialized")
	}
	return broker.Resolve(token, reply)
}

func (m *Manager) GetPromptBroker() PromptBroker {
	return m.currentBackend().GetPromptBroker()
}

func (m *Manager) Close() {
	close(m.stopChan)
	m.notifierWg.Wait()
	m.followWG.Wait()

	if m.backend != nil && !m.backendRetired {
		m.backend.Close()
	}

	m.subscribers.Close()
	m.credentialSubscribers.Close()
	m.closedSubscribers.Close()
}

func (m *Manager) ScanWiFi() error {
	return m.currentBackend().ScanWiFi()
}

func (m *Manager) GetWiFiNetworks() []WiFiNetwork {
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()
	networks := make([]WiFiNetwork, len(m.state.WiFiNetworks))
	copy(networks, m.state.WiFiNetworks)
	return networks
}

func (m *Manager) GetNetworkInfo(ssid string) (*WiFiNetwork, error) {
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()

	for _, network := range m.state.WiFiNetworks {
		if network.SSID == ssid {
			return &network, nil
		}
	}

	return nil, fmt.Errorf("network not found: %s", ssid)
}

func (m *Manager) GetNetworkInfoDetailed(ssid string) (*NetworkInfoResponse, error) {
	return m.currentBackend().GetWiFiNetworkDetails(ssid)
}

func (m *Manager) GetWiFiQRContent(ssid string) (string, error) {
	return m.currentBackend().GetWiFiQRCodeContent(ssid)
}

func (m *Manager) GetNetworkQRCode(ssid string) ([2]string, error) {
	content, err := m.currentBackend().GetWiFiQRCodeContent(ssid)
	if err != nil {
		return [2]string{}, err
	}

	qrc, err := qrcode.New(content)
	if err != nil {
		return [2]string{}, fmt.Errorf("failed to create QR code for `%s`: %w", ssid, err)
	}

	pathThemed, pathNormal := qrCodePaths(ssid)
	if err := saveQRCodePNG(qrc, pathThemed, standard.WithBgTransparent(), standard.WithFgColorRGBHex("#ffffff")); err != nil {
		return [2]string{}, fmt.Errorf("failed to save QR code for `%s`: %w", ssid, err)
	}
	if err := saveQRCodePNG(qrc, pathNormal); err != nil {
		return [2]string{}, fmt.Errorf("failed to save QR code for `%s`: %w", ssid, err)
	}

	return [2]string{pathThemed, pathNormal}, nil
}

func (m *Manager) ToggleWiFi() error {
	enabled, err := m.currentBackend().GetWiFiEnabled()
	if err != nil {
		return fmt.Errorf("failed to get WiFi state: %w", err)
	}

	err = m.currentBackend().SetWiFiEnabled(!enabled)
	if err != nil {
		return fmt.Errorf("failed to toggle WiFi: %w", err)
	}

	return nil
}

func (m *Manager) EnableWiFi() error {
	err := m.currentBackend().SetWiFiEnabled(true)
	if err != nil {
		return fmt.Errorf("failed to enable WiFi: %w", err)
	}

	return nil
}

func (m *Manager) DisableWiFi() error {
	err := m.currentBackend().SetWiFiEnabled(false)
	if err != nil {
		return fmt.Errorf("failed to disable WiFi: %w", err)
	}

	return nil
}

func (m *Manager) ToggleCellular() error {
	enabled, err := m.currentBackend().GetCellularEnabled()
	if err != nil {
		return fmt.Errorf("failed to get cellular state: %w", err)
	}

	err = m.currentBackend().SetCellularEnabled(!enabled)
	if err != nil {
		return fmt.Errorf("failed to toggle cellular: %w", err)
	}

	return nil
}

func (m *Manager) EnableCellular() error {
	err := m.currentBackend().SetCellularEnabled(true)
	if err != nil {
		return fmt.Errorf("failed to enable cellular: %w", err)
	}

	return nil
}

func (m *Manager) DisableCellular() error {
	err := m.currentBackend().SetCellularEnabled(false)
	if err != nil {
		return fmt.Errorf("failed to disable cellular: %w", err)
	}

	return nil
}

func (m *Manager) ConnectWiFi(req ConnectionRequest) error {
	if _, ok := m.editorBackend(); !ok && (req.SaveOnly || req.Enterprise != nil) {
		return ErrConnectionEditorNotSupported
	}
	return m.currentBackend().ConnectWiFi(req)
}

func (m *Manager) DisconnectWiFi() error {
	return m.currentBackend().DisconnectWiFi()
}

func (m *Manager) ConfigureHotspot(req HotspotRequest) error {
	backend, ok := m.hotspotBackend()
	if !ok {
		return ErrHotspotNotSupported
	}

	if err := backend.ConfigureHotspot(req); err != nil {
		return err
	}

	if err := m.syncStateFromBackend(); err != nil {
		return err
	}
	m.notifySubscribers()

	return nil
}

func (m *Manager) StartHotspot() error {
	backend, ok := m.hotspotBackend()
	if !ok {
		return ErrHotspotNotSupported
	}

	if err := backend.StartHotspot(); err != nil {
		return err
	}

	if err := m.syncStateFromBackend(); err != nil {
		return err
	}
	m.notifySubscribers()

	return nil
}

func (m *Manager) StopHotspot() error {
	backend, ok := m.hotspotBackend()
	if !ok {
		return ErrHotspotNotSupported
	}

	if err := backend.StopHotspot(); err != nil {
		return err
	}

	if err := m.syncStateFromBackend(); err != nil {
		return err
	}
	m.notifySubscribers()

	return nil
}

func (m *Manager) GetHotspotSecrets() (string, error) {
	backend, ok := m.hotspotBackend()
	if !ok {
		return "", ErrHotspotNotSupported
	}

	return backend.GetHotspotSecrets()
}

func (m *Manager) ForgetWiFiNetwork(ssid string) error {
	return m.currentBackend().ForgetWiFiNetwork(ssid)
}

func (m *Manager) GetWiredConfigs() []WiredConnection {
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()
	configs := make([]WiredConnection, len(m.state.WiredConnections))
	copy(configs, m.state.WiredConnections)
	return configs
}

func (m *Manager) GetWiredNetworkInfoDetailed(uuid string) (*WiredNetworkInfoResponse, error) {
	return m.currentBackend().GetWiredNetworkDetails(uuid)
}

func (m *Manager) ConnectEthernet() error {
	return m.currentBackend().ConnectEthernet()
}

func (m *Manager) ConnectEthernetDevice(device string) error {
	return m.currentBackend().ConnectEthernetDevice(device)
}

func (m *Manager) DisconnectEthernet() error {
	return m.currentBackend().DisconnectEthernet()
}

func (m *Manager) DisconnectEthernetDevice(device string) error {
	return m.currentBackend().DisconnectEthernetDevice(device)
}

func (m *Manager) GetEthernetDevices() []EthernetDevice {
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()
	devices := make([]EthernetDevice, len(m.state.EthernetDevices))
	copy(devices, m.state.EthernetDevices)
	return devices
}

func (m *Manager) ConnectCellular() error {
	return m.currentBackend().ConnectCellular()
}

func (m *Manager) DisconnectCellular() error {
	return m.currentBackend().DisconnectCellular()
}

func (m *Manager) DisconnectCellularDevice(device string) error {
	return m.currentBackend().DisconnectCellularDevice(device)
}

func (m *Manager) GetCellularDevices() []CellularDevice {
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()
	devices := make([]CellularDevice, len(m.state.CellularDevices))
	copy(devices, m.state.CellularDevices)
	return devices
}

func (m *Manager) activateConnection(uuid, device string) error {
	return m.currentBackend().ActivateWiredConnection(uuid, device)
}

func (m *Manager) activateCellularConnection(uuid string) error {
	return m.currentBackend().ActivateCellularConnection(uuid)
}

func (m *Manager) ListVPNProfiles() ([]VPNProfile, error) {
	return m.currentBackend().ListVPNProfiles()
}

func (m *Manager) ListActiveVPN() ([]VPNActive, error) {
	return m.currentBackend().ListActiveVPN()
}

func (m *Manager) ConnectVPN(uuidOrName string, singleActive bool) error {
	return m.currentBackend().ConnectVPN(uuidOrName, singleActive)
}

func (m *Manager) DisconnectVPN(uuidOrName string) error {
	return m.currentBackend().DisconnectVPN(uuidOrName)
}

func (m *Manager) DisconnectAllVPN() error {
	return m.currentBackend().DisconnectAllVPN()
}

func (m *Manager) ClearVPNCredentials(uuidOrName string) error {
	return m.currentBackend().ClearVPNCredentials(uuidOrName)
}

func (m *Manager) ListVPNPlugins() ([]VPNPlugin, error) {
	return m.currentBackend().ListVPNPlugins()
}

func (m *Manager) ImportVPN(filePath string, name string) (*VPNImportResult, error) {
	return m.currentBackend().ImportVPN(filePath, name)
}

func (m *Manager) GetVPNConfig(uuidOrName string) (*VPNConfig, error) {
	return m.currentBackend().GetVPNConfig(uuidOrName)
}

func (m *Manager) UpdateVPNConfig(uuid string, updates map[string]any) error {
	return m.currentBackend().UpdateVPNConfig(uuid, updates)
}

func (m *Manager) DeleteVPN(uuidOrName string) error {
	return m.currentBackend().DeleteVPN(uuidOrName)
}

func (m *Manager) SetVPNCredentials(uuid, username, password string, save bool) error {
	return m.currentBackend().SetVPNCredentials(uuid, username, password, save)
}

func (m *Manager) SetWiFiAutoconnect(ssid string, autoconnect bool) error {
	return m.currentBackend().SetWiFiAutoconnect(ssid, autoconnect)
}

func (m *Manager) GetWiFiDevices() []WiFiDevice {
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()
	devices := make([]WiFiDevice, len(m.state.WiFiDevices))
	copy(devices, m.state.WiFiDevices)
	return devices
}

func (m *Manager) ScanWiFiDevice(device string) error {
	return m.currentBackend().ScanWiFiDevice(device)
}

func (m *Manager) DisconnectWiFiDevice(device string) error {
	return m.currentBackend().DisconnectWiFiDevice(device)
}
