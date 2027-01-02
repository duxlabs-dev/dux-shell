package brightness

import (
	"os"
	"path/filepath"
	"syscall"
	"testing"
	"time"

	"github.com/pilebones/go-udev/netlink"
)

func setupTestManager(t *testing.T) (*Manager, string) {
	tmpDir := t.TempDir()

	backlightDir := filepath.Join(tmpDir, "backlight", "intel_backlight")
	if err := os.MkdirAll(backlightDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(backlightDir, "max_brightness"), []byte("1000\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(backlightDir, "brightness"), []byte("500\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	sysfs := &SysfsBackend{
		basePath: tmpDir,
		classes:  []string{"backlight"},
	}
	if err := sysfs.scanDevices(); err != nil {
		t.Fatal(err)
	}

	m := &Manager{
		sysfsBackend: sysfs,
		nativeReady:  true,
		stopChan:     make(chan struct{}),
	}

	m.state = State{
		Devices: []Device{
			{
				Class:          ClassBacklight,
				ID:             "backlight:intel_backlight",
				Name:           "intel_backlight",
				Current:        500,
				Max:            1000,
				CurrentPercent: 50,
				Backend:        "sysfs",
			},
		},
	}

	return m, tmpDir
}

func TestHandleUdevBrightnessChange_UpdatesState(t *testing.T) {
	m, _ := setupTestManager(t)

	m.handleUdevBrightnessChange("backlight:intel_backlight", 750)

	state := m.GetState()
	if len(state.Devices) != 1 {
		t.Fatalf("expected 1 device, got %d", len(state.Devices))
	}

	dev := state.Devices[0]
	if dev.Current != 750 {
		t.Errorf("expected Current=750, got %d", dev.Current)
	}
	if dev.CurrentPercent != 75 {
		t.Errorf("expected CurrentPercent=75, got %d", dev.CurrentPercent)
	}
}

func TestHandleUdevBrightnessChange_NoChangeWhenSameValue(t *testing.T) {
	m, _ := setupTestManager(t)

	updateCh := m.SubscribeUpdates("test")
	defer m.UnsubscribeUpdates("test", updateCh)

	m.handleUdevBrightnessChange("backlight:intel_backlight", 500)

	select {
	case <-updateCh:
		t.Error("should not broadcast when brightness unchanged")
	default:
	}
}

func TestHandleUdevBrightnessChange_BroadcastsOnChange(t *testing.T) {
	m, _ := setupTestManager(t)

	updateCh := m.SubscribeUpdates("test")
	defer m.UnsubscribeUpdates("test", updateCh)

	m.handleUdevBrightnessChange("backlight:intel_backlight", 750)

	select {
	case update := <-updateCh:
		if update.Device.Current != 750 {
			t.Errorf("broadcast had wrong Current: got %d, want 750", update.Device.Current)
		}
	default:
		t.Error("expected broadcast on brightness change")
	}
}

func TestHandleUdevBrightnessChange_DeviceNotInState(t *testing.T) {
	m, _ := setupTestManager(t)

	m.sysfsBackend.deviceCache.Store("backlight:other_device", &sysfsDevice{
		class:         ClassBacklight,
		id:            "backlight:other_device",
		name:          "other_device",
		maxBrightness: 100,
		minValue:      1,
	})

	m.handleUdevBrightnessChange("backlight:other_device", 50)

	state := m.GetState()
	for _, d := range state.Devices {
		if d.ID == "backlight:other_device" {
			t.Error("device should not be added to state via udev change event")
		}
	}
}

func TestHandleEvent_ChangeAction(t *testing.T) {
	m, tmpDir := setupTestManager(t)
	um := &UdevMonitor{stop: make(chan struct{})}

	brightnessPath := filepath.Join(tmpDir, "backlight", "intel_backlight", "brightness")
	if err := os.WriteFile(brightnessPath, []byte("800\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	event := netlink.UEvent{
		Action: netlink.CHANGE,
		Env: map[string]string{
			"SUBSYSTEM": "backlight",
			"DEVPATH":   "/devices/pci0000:00/0000:00:02.0/drm/card0/card0-eDP-1/intel_backlight",
		},
	}

	um.handleEvent(m, event)

	state := m.GetState()
	if state.Devices[0].Current != 800 {
		t.Errorf("expected Current=800 after change event, got %d", state.Devices[0].Current)
	}
}

func TestHandleChange_InvalidBrightnessValue(t *testing.T) {
	m, tmpDir := setupTestManager(t)
	um := &UdevMonitor{stop: make(chan struct{})}

	brightnessPath := filepath.Join(tmpDir, "backlight", "intel_backlight", "brightness")
	if err := os.WriteFile(brightnessPath, []byte("not_a_number\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	um.handleChange(m, "backlight", "intel_backlight")

	state := m.GetState()
	if state.Devices[0].Current != 500 {
		t.Error("state should be unchanged with invalid brightness value")
	}
}

func TestReadEvents_CloseEndsTheWait(t *testing.T) {
	m, _ := setupTestManager(t)
	um := &UdevMonitor{stop: make(chan struct{})}
	fds, err := syscall.Socketpair(syscall.AF_UNIX, syscall.SOCK_DGRAM, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer syscall.Close(fds[1])

	done := make(chan error, 1)
	conn := &netlink.UEventConn{NetlinkConn: netlink.NetlinkConn{Fd: fds[0]}}
	go func() { done <- um.readEvents(m, conn, &netlink.RuleDefinitions{}) }()

	// Not from udev, so it is dropped and the monitor goes on waiting.
	if err := syscall.Sendto(fds[1], []byte("forged"), 0, nil); err != nil {
		t.Fatal(err)
	}
	select {
	case err := <-done:
		t.Fatalf("monitor stopped by itself: %v", err)
	case <-time.After(50 * time.Millisecond):
	}

	um.Close()
	select {
	case err := <-done:
		if err != nil {
			t.Errorf("expected a clean stop, got %v", err)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("monitor still waiting after Close")
	}
}
