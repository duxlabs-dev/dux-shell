package network

import (
	"bufio"
	"errors"
	"fmt"
	"os/exec"
	"sync"
	"testing"
	"time"

	"github.com/Wifx/gonetworkmanager/v2"
	mock_gonetworkmanager "github.com/duxlabs-dev/dux-shell/core/internal/mocks/github.com/Wifx/gonetworkmanager/v2"
	mock_dbus "github.com/duxlabs-dev/dux-shell/core/internal/mocks/github.com/godbus/dbus/v5"
	"github.com/godbus/dbus/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestNetworkManagerBackend_ScanWiFi_RecoversDevice(t *testing.T) {
	for _, tc := range []struct {
		name   string
		stale  bool
		device string
		busy   bool
	}{
		{name: "missing"},
		{name: "replaced", stale: true},
		{name: "missing named device", device: "wlan0"},
		{name: "replaced named device", stale: true, device: "wlan0"},
		{name: "scan initially busy", busy: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			nm := mock_gonetworkmanager.NewMockNetworkManager(t)
			wifi := mock_gonetworkmanager.NewMockDeviceWireless(t)
			backend, err := NewNetworkManagerBackend(nm)
			require.NoError(t, err)
			backend.settings = emptySettingsMock(t)
			backend.state.WiFiEnabled = true
			var signals chan *dbus.Signal
			if tc.name == "replaced" {
				backend.dbusConn = privateNetworkTestBus(t)
				signals = make(chan *dbus.Signal, 4)
				backend.dbusConn.Signal(signals)
				t.Cleanup(func() { backend.dbusConn.RemoveSignal(signals) })
			}
			if tc.stale {
				old := mock_gonetworkmanager.NewMockDeviceWireless(t)
				old.EXPECT().GetPath().Return(dbus.ObjectPath("/org/freedesktop/NetworkManager/Devices/1"))
				backend.setWifiDeviceInfo("wlan0", &wifiDeviceInfo{device: old, wireless: old, name: "wlan0"})
				backend.wifiDevice, backend.wifiDev = old, old
			}

			discovery := nm.EXPECT().GetDevices().Return([]gonetworkmanager.Device{wifi}, nil)
			if tc.busy {
				discovery.Twice()
				wifi.EXPECT().RequestScan().Return(errors.New("scan temporarily unavailable")).Once()
			} else {
				discovery.Once()
			}
			wifi.EXPECT().GetPath().Return(dbus.ObjectPath("/org/freedesktop/NetworkManager/Devices/2"))
			wifi.EXPECT().GetPropertyInterface().Return("wlan0", nil)
			wifi.EXPECT().GetPropertyHwAddress().Return("00:11:22:33:44:55", nil)
			wifi.EXPECT().GetPropertyState().Return(gonetworkmanager.NmDeviceStateDisconnected, nil)
			wifi.EXPECT().GetPropertyManaged().Return(true, nil)
			wifi.EXPECT().GetPropertyWirelessCapabilities().Return(uint32(0), nil)
			wifi.EXPECT().RequestScan().Return(nil).Once()
			reads := 2
			if tc.device != "" {
				reads = 1
			}
			aps := expectAccessPointReads(t, backend, reads, accessPointFixture("Recovered", "00:11:22:33:44:66", 75, 2412))
			wifi.EXPECT().GetAccessPoints().Return(aps, nil)

			if tc.busy {
				require.ErrorContains(t, backend.ScanWiFi(), "scan temporarily unavailable")
			}
			if tc.device == "" {
				require.NoError(t, backend.ScanWiFi())
			} else {
				require.NoError(t, backend.ScanWiFiDevice(tc.device))
			}
			assert.Same(t, wifi, backend.wifiDevice)
			assert.Same(t, wifi, backend.wifiDevices["wlan0"].wireless)
			state, err := backend.GetCurrentState()
			require.NoError(t, err)
			assert.Equal(t, "wlan0", state.WiFiDevice)
			require.Len(t, state.WiFiDevices, 1)
			assert.Equal(t, "wlan0", state.WiFiDevices[0].Name)
			require.Len(t, state.WiFiDevices[0].Networks, 1)
			assert.Equal(t, "Recovered", state.WiFiDevices[0].Networks[0].SSID)
			if tc.device == "" {
				require.Len(t, state.WiFiNetworks, 1)
				assert.Equal(t, "Recovered", state.WiFiNetworks[0].SSID)
			}
			if signals != nil {
				for _, path := range []dbus.ObjectPath{
					"/org/freedesktop/NetworkManager/Devices/1",
					"/org/freedesktop/NetworkManager/Devices/2",
				} {
					require.NoError(t, backend.dbusConn.Emit(path, dbusPropsInterface+".PropertiesChanged", dbusNMWirelessInterface, map[string]dbus.Variant{}, []string{}))
				}
				timeout := time.NewTimer(2 * time.Second)
				defer timeout.Stop()
			waitForProperties:
				for {
					select {
					case signal := <-signals:
						if signal.Name != dbusPropsInterface+".PropertiesChanged" {
							continue
						}
						assert.Equal(t, dbus.ObjectPath("/org/freedesktop/NetworkManager/Devices/2"), signal.Path)
						break waitForProperties
					case <-timeout.C:
						t.Fatal("rediscovered device property changes were not subscribed")
					}
				}
			}
		})
	}
}

func accessPointFixture(ssid, bssid string, strength uint8, freq uint32) map[string]dbus.Variant {
	return map[string]dbus.Variant{
		"Ssid":       dbus.MakeVariant([]byte(ssid)),
		"HwAddress":  dbus.MakeVariant(bssid),
		"Strength":   dbus.MakeVariant(strength),
		"Frequency":  dbus.MakeVariant(freq),
		"Mode":       dbus.MakeVariant(uint32(gonetworkmanager.Nm80211ModeInfra)),
		"Flags":      dbus.MakeVariant(uint32(0)),
		"WpaFlags":   dbus.MakeVariant(uint32(0)),
		"RsnFlags":   dbus.MakeVariant(uint32(0)),
		"MaxBitrate": dbus.MakeVariant(uint32(54000)),
	}
}

func expectAccessPointReads(t *testing.T, backend *NetworkManagerBackend, reads int, fixtures ...map[string]dbus.Variant) []gonetworkmanager.AccessPoint {
	t.Helper()
	objects := make(map[dbus.ObjectPath]dbus.BusObject, len(fixtures))
	aps := make([]gonetworkmanager.AccessPoint, 0, len(fixtures))
	for i, props := range fixtures {
		path := dbus.ObjectPath(fmt.Sprintf("/org/freedesktop/NetworkManager/AccessPoint/%d", i+1))
		obj := mock_dbus.NewMockBusObject(t)
		obj.EXPECT().Call(dbusPropsInterface+".GetAll", dbus.Flags(0), dbusNMAccessPointInterface).
			Return(&dbus.Call{Body: []any{props}}).Times(reads)
		objects[path] = obj
		ap := mock_gonetworkmanager.NewMockAccessPoint(t)
		ap.EXPECT().GetPath().Return(path)
		aps = append(aps, ap)
	}
	backend.nmObjectFn = func(path dbus.ObjectPath) dbus.BusObject {
		require.Contains(t, objects, path)
		return objects[path]
	}
	return aps
}

func privateNetworkTestBus(t *testing.T) *dbus.Conn {
	t.Helper()
	path, err := exec.LookPath("dbus-daemon")
	if err != nil {
		t.Skip("dbus-daemon is required to verify device subscriptions")
	}
	command := exec.Command(path, "--session", "--nofork", "--print-address=1")
	stdout, err := command.StdoutPipe()
	require.NoError(t, err)
	require.NoError(t, command.Start())
	t.Cleanup(func() {
		command.Process.Kill()
		command.Wait()
	})
	scanner := bufio.NewScanner(stdout)
	require.True(t, scanner.Scan(), "private D-Bus did not provide an address")
	conn, err := dbus.Connect(scanner.Text())
	require.NoError(t, err)
	t.Cleanup(func() { conn.Close() })
	return conn
}

func TestNetworkManagerBackend_ScanWiFi_RetriesDiscovery(t *testing.T) {
	nm := mock_gonetworkmanager.NewMockNetworkManager(t)
	wifi := mock_gonetworkmanager.NewMockDeviceWireless(t)
	backend, err := NewNetworkManagerBackend(nm)
	require.NoError(t, err)
	backend.settings = emptySettingsMock(t)
	backend.state.WiFiEnabled = true

	nm.EXPECT().GetDevices().Return(nil, errors.New("NetworkManager unavailable")).Once()
	require.ErrorContains(t, backend.ScanWiFi(), "NetworkManager unavailable")
	nm.EXPECT().GetDevices().Return(nil, nil).Once()
	require.ErrorContains(t, backend.ScanWiFi(), "no WiFi device available")
	nm.EXPECT().GetDevices().Return([]gonetworkmanager.Device{wifi}, nil).Once()
	wifi.EXPECT().GetPath().Return(dbus.ObjectPath("/org/freedesktop/NetworkManager/Devices/2"))
	wifi.EXPECT().GetPropertyInterface().Return("wlan0", nil)
	wifi.EXPECT().GetPropertyHwAddress().Return("", nil)
	wifi.EXPECT().GetPropertyState().Return(gonetworkmanager.NmDeviceStateDisconnected, nil)
	wifi.EXPECT().GetPropertyManaged().Return(true, nil)
	wifi.EXPECT().GetPropertyWirelessCapabilities().Return(uint32(0), nil)
	wifi.EXPECT().RequestScan().Return(nil).Once()
	wifi.EXPECT().GetAccessPoints().Return(nil, nil)
	require.NoError(t, backend.ScanWiFi())
}

func TestNetworkManagerBackend_WiFiReplacementBeforeRemoval(t *testing.T) {
	nm := mock_gonetworkmanager.NewMockNetworkManager(t)
	old := mock_gonetworkmanager.NewMockDeviceWireless(t)
	wifi := mock_gonetworkmanager.NewMockDeviceWireless(t)
	oldPath := dbus.ObjectPath("/org/freedesktop/NetworkManager/Devices/1")
	newPath := dbus.ObjectPath("/org/freedesktop/NetworkManager/Devices/2")
	old.EXPECT().GetPath().Return(oldPath)
	wifi.EXPECT().GetPath().Return(newPath)
	backend, err := NewNetworkManagerBackend(nm)
	require.NoError(t, err)
	backend.wifiDevice, backend.wifiDev = old, old
	backend.setWifiDeviceInfo("wlan0", &wifiDeviceInfo{device: old, wireless: old, name: "wlan0"})
	backend.setWifiDeviceInfo("wlan0", &wifiDeviceInfo{device: wifi, wireless: wifi, name: "wlan0"})
	backend.removeWifiDeviceByPath(oldPath)
	dev, wireless := backend.selectedWiFiDevice()
	assert.Same(t, wifi, dev)
	assert.Same(t, wifi, wireless)

	var workers sync.WaitGroup
	workers.Go(func() {
		for range 100 {
			backend.removeWifiDeviceByPath(newPath)
			backend.setWifiDeviceInfo("wlan0", &wifiDeviceInfo{device: wifi, wireless: wifi, name: "wlan0"})
		}
	})
	workers.Go(func() {
		for range 100 {
			backend.selectedWiFiDevice()
			backend.wifiDevicesSnapshot()
		}
	})
	workers.Wait()
	dev, wireless = backend.selectedWiFiDevice()
	assert.Same(t, wifi, dev)
	assert.Same(t, wifi, wireless)
}

func TestNetworkManagerBackend_ConnectWiFi_AlreadyConnected(t *testing.T) {
	mockNM := mock_gonetworkmanager.NewMockNetworkManager(t)
	mockDeviceWireless := mock_gonetworkmanager.NewMockDeviceWireless(t)

	backend, err := NewNetworkManagerBackend(mockNM)
	assert.NoError(t, err)

	backend.wifiDevice = mockDeviceWireless
	backend.wifiDev = mockDeviceWireless
	backend.wifiDevices = map[string]*wifiDeviceInfo{
		"wlan0": {
			device:    nil,
			wireless:  mockDeviceWireless,
			name:      "wlan0",
			hwAddress: "00:11:22:33:44:55",
		},
	}

	mockDeviceWireless.EXPECT().GetPropertyInterface().Return("wlan0", nil)

	backend.stateMutex.Lock()
	backend.state.WiFiConnected = true
	backend.state.WiFiSSID = "TestNetwork"
	backend.state.WiFiDevice = "wlan0"
	backend.stateMutex.Unlock()

	req := ConnectionRequest{SSID: "TestNetwork", Password: "password"}
	err = backend.ConnectWiFi(req)
	assert.NoError(t, err)
}

func TestNetworkManagerBackend_UpdateSavedWiFiNetworksPreservesVisibleSavedNetworks(t *testing.T) {
	mockNM := mock_gonetworkmanager.NewMockNetworkManager(t)
	mockSettings := mock_gonetworkmanager.NewMockSettings(t)
	mockConn := mock_gonetworkmanager.NewMockConnection(t)
	mockOfficeConn := mock_gonetworkmanager.NewMockConnection(t)
	mockCafeConn := mock_gonetworkmanager.NewMockConnection(t)

	backend, err := NewNetworkManagerBackend(mockNM)
	assert.NoError(t, err)
	backend.settings = mockSettings

	backend.stateMutex.Lock()
	backend.state.WiFiNetworks = []WiFiNetwork{
		{
			SSID:   "Home",
			Signal: 76,
		},
	}
	// wlan0's device snapshot is stale (Cafe is gone, Home was stronger);
	// Office is only in range of the second radio.
	backend.state.WiFiDevice = "wlan0"
	backend.state.WiFiDevices = []WiFiDevice{
		{Name: "wlan0", Networks: []WiFiNetwork{{SSID: "Home", Signal: 90, Device: "wlan0"}, {SSID: "Cafe", Signal: 60, Device: "wlan0"}}},
		{Name: "wlan1", Networks: []WiFiNetwork{{SSID: "Office", Signal: 40, Device: "wlan1"}}},
	}
	backend.stateMutex.Unlock()

	wifiSettings := func(ssid string) gonetworkmanager.ConnectionSettings {
		return gonetworkmanager.ConnectionSettings{
			"connection": {
				"type":        "802-11-wireless",
				"autoconnect": true,
			},
			"802-11-wireless": {
				"ssid": []byte(ssid),
			},
			"802-11-wireless-security": {},
		}
	}
	mockSettings.EXPECT().ListConnections().Return([]gonetworkmanager.Connection{mockConn, mockOfficeConn, mockCafeConn}, nil)
	mockConn.EXPECT().GetSettings().Return(wifiSettings("Home"), nil)
	mockOfficeConn.EXPECT().GetSettings().Return(wifiSettings("Office"), nil)
	mockCafeConn.EXPECT().GetSettings().Return(wifiSettings("Cafe"), nil)

	err = backend.updateSavedWiFiNetworks()
	assert.NoError(t, err)

	backend.stateMutex.RLock()
	savedNetworks := append([]WiFiNetwork(nil), backend.state.SavedWiFiNetworks...)
	wifiNetworks := append([]WiFiNetwork(nil), backend.state.WiFiNetworks...)
	backend.stateMutex.RUnlock()

	assert.Len(t, wifiNetworks, 1)
	assert.True(t, wifiNetworks[0].Saved)
	require.Len(t, savedNetworks, 3)
	assert.Equal(t, "Home", savedNetworks[0].SSID)
	assert.True(t, savedNetworks[0].Saved)
	assert.False(t, savedNetworks[0].OutOfRange)
	assert.Equal(t, uint8(76), savedNetworks[0].Signal)
	assert.Empty(t, savedNetworks[0].Device)
	assert.Equal(t, "Office", savedNetworks[1].SSID)
	assert.False(t, savedNetworks[1].OutOfRange)
	assert.Equal(t, "wlan1", savedNetworks[1].Device)
	assert.Equal(t, "Cafe", savedNetworks[2].SSID)
	assert.True(t, savedNetworks[2].OutOfRange)
}

func TestAPNeedsCredentials(t *testing.T) {
	const (
		privacy = uint32(gonetworkmanager.Nm80211APFlagsPrivacy)
		ccmp    = uint32(gonetworkmanager.Nm80211APSecPairCCMP) | uint32(gonetworkmanager.Nm80211APSecGroupCCMP)
		psk     = uint32(gonetworkmanager.Nm80211APSecKeyMgmtPSK)
		sae     = uint32(gonetworkmanager.Nm80211APSecKeyMgmtSAE)
		owe     = uint32(gonetworkmanager.Nm80211APSecKeyMgmtOWE)
		oweTM   = uint32(gonetworkmanager.Nm80211APSecKeyMgmtOWETM)
	)

	tests := []struct {
		name                      string
		flags, wpaFlags, rsnFlags uint32
		want                      bool
	}{
		{"open", 0, 0, 0, false},
		{"owe", privacy, 0, owe | ccmp, false},
		{"owe transition open bss", 0, 0, oweTM, false},
		{"wep", privacy, 0, 0, true},
		{"wpa2 psk", privacy, 0, psk | ccmp, true},
		{"wpa3 transition", privacy, 0, psk | sae | ccmp, true},
		{"sae with owe", privacy, 0, sae | owe | ccmp, true},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, tt.want, apNeedsCredentials(tt.flags, tt.wpaFlags, tt.rsnFlags))
		})
	}
}

func TestNetworkManagerBackend_UpdateWiFiNetworksDescribesAssociatedAP(t *testing.T) {
	type apInfo struct {
		bssid    string
		strength uint8
		freq     uint32
	}
	strong24 := apInfo{bssid: "AA:00:00:00:00:24", strength: 100, freq: 2437}
	weak5 := apInfo{bssid: "AA:00:00:00:00:50", strength: 58, freq: 5180}

	for _, tc := range []struct {
		name       string
		associated string
		order      []apInfo
		want       apInfo
	}{
		{name: "associated after stronger", associated: weak5.bssid, order: []apInfo{strong24, weak5}, want: weak5},
		{name: "associated before stronger", associated: weak5.bssid, order: []apInfo{weak5, strong24}, want: weak5},
		{name: "not connected", order: []apInfo{weak5, strong24}, want: strong24},
	} {
		t.Run(tc.name, func(t *testing.T) {
			backend, err := NewNetworkManagerBackend(mock_gonetworkmanager.NewMockNetworkManager(t))
			require.NoError(t, err)
			backend.settings = emptySettingsMock(t)
			wifi := mock_gonetworkmanager.NewMockDeviceWireless(t)
			backend.wifiDev = wifi
			if tc.associated != "" {
				backend.state.WiFiConnected = true
				backend.state.WiFiSSID = "Home"
				backend.state.WiFiBSSID = tc.associated
			}

			var fixtures []map[string]dbus.Variant
			for _, info := range tc.order {
				fixtures = append(fixtures, accessPointFixture("Home", info.bssid, info.strength, info.freq))
			}
			aps := expectAccessPointReads(t, backend, 1, fixtures...)
			wifi.EXPECT().GetAccessPoints().Return(aps, nil)
			wifi.EXPECT().GetPropertyBitrate().Return(uint32(1297000), nil).Maybe()

			networks, err := backend.updateWiFiNetworks()
			require.NoError(t, err)
			require.Len(t, networks, 1)
			assert.Equal(t, tc.want.bssid, networks[0].BSSID)
			assert.Equal(t, tc.want.strength, networks[0].Signal)
			assert.Equal(t, tc.want.freq, networks[0].Frequency)
			assert.Equal(t, frequencyToChannel(tc.want.freq), networks[0].Channel)
		})
	}
}
