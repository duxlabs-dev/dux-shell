package evdev

import (
	"errors"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/fsnotify/fsnotify"
	evdev "github.com/holoplot/go-evdev"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	mocks "github.com/duxlabs-dev/dux-shell/core/internal/mocks/evdev"
)

func TestManager_UpdateCapsLock(t *testing.T) {
	mockDevice := mocks.NewMockEvdevDevice(t)
	mockDevice.EXPECT().ReadOne().Return(nil, errors.New("test")).Maybe()

	m := &Manager{
		devices:        []EvdevDevice{mockDevice},
		monitoredPaths: make(map[string]bool),
		state:          State{Available: true, CapsLock: false},
		closeChan:      make(chan struct{}),
	}

	ch := m.Subscribe("test-client")

	ledStateOn := evdev.StateMap{ledCapslockKey: true}
	mockDevice.EXPECT().State(evdev.EvType(evLedType)).Return(ledStateOn, nil).Once()

	go func() {
		m.readAndUpdateCapsLockState(0)
	}()

	newState := <-ch
	assert.True(t, newState.CapsLock)

	ledStateOff := evdev.StateMap{ledCapslockKey: false}
	mockDevice.EXPECT().State(evdev.EvType(evLedType)).Return(ledStateOff, nil).Once()

	go func() {
		m.readAndUpdateCapsLockState(0)
	}()

	newState = <-ch
	assert.False(t, newState.CapsLock)
}

func TestManager_Close(t *testing.T) {
	mockDevice := mocks.NewMockEvdevDevice(t)
	mockDevice.EXPECT().Close().Return(nil).Once()
	mockDevice.EXPECT().ReadOne().Return(nil, errors.New("test")).Maybe()

	m := &Manager{
		devices:        []EvdevDevice{mockDevice},
		monitoredPaths: make(map[string]bool),
		state:          State{Available: true, CapsLock: false},
		closeChan:      make(chan struct{}),
	}

	ch1 := m.Subscribe("client1")
	ch2 := m.Subscribe("client2")

	m.Close()

	select {
	case _, ok := <-ch1:
		assert.False(t, ok, "channel 1 should be closed")
	default:
		t.Error("channel 1 should be closed")
	}

	select {
	case _, ok := <-ch2:
		assert.False(t, ok, "channel 2 should be closed")
	default:
		t.Error("channel 2 should be closed")
	}

	assert.Equal(t, 0, m.subscribers.Len())

	m.Close()
}

func TestIsKeyboard(t *testing.T) {
	tests := []struct {
		name     string
		devName  string
		expected bool
	}{
		{"keyboard in name", "AT Translated Set 2 keyboard", true},
		{"kbd in name", "USB kbd", true},
		{"input and key", "input key device", true},
		{"random device", "Mouse", false},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			mockDevice := mocks.NewMockEvdevDevice(t)
			mockDevice.EXPECT().Name().Return(tt.devName, nil).Once()

			if !tt.expected {
				mockDevice.EXPECT().State(evdev.EvType(evKeyType)).Return(evdev.StateMap{}, nil).Maybe()
			}

			result := isKeyboard(mockDevice)
			assert.Equal(t, tt.expected, result)
		})
	}
}

func TestIsKeyboard_ErrorHandling(t *testing.T) {
	mockDevice := mocks.NewMockEvdevDevice(t)
	mockDevice.EXPECT().Name().Return("", errors.New("device error")).Once()

	result := isKeyboard(mockDevice)
	assert.False(t, result)
}

func TestManager_MonitorDevice(t *testing.T) {
	t.Run("caps lock key press updates state", func(t *testing.T) {
		mockDevice := mocks.NewMockEvdevDevice(t)

		capsLockEvent := &evdev.InputEvent{
			Type:  evKeyType,
			Code:  keyCapslockKey,
			Value: keyStateOn,
		}

		ledState := evdev.StateMap{ledCapslockKey: true}

		mockDevice.EXPECT().ReadOne().Return(capsLockEvent, nil).Once()
		mockDevice.EXPECT().State(evdev.EvType(evLedType)).Return(ledState, nil).Once()
		mockDevice.EXPECT().ReadOne().Return(nil, errors.New("stop")).Maybe()
		mockDevice.EXPECT().Close().Return(nil).Maybe()

		m := &Manager{
			devices:   []EvdevDevice{mockDevice},
			state:     State{Available: true, CapsLock: false},
			closeChan: make(chan struct{}),
		}

		ch := m.Subscribe("test")

		go m.monitorDevice(mockDevice, 0)

		state := <-ch
		assert.True(t, state.CapsLock)

		m.Close()
	})
}

func TestIsClosedError(t *testing.T) {
	tests := []struct {
		name     string
		err      error
		expected bool
	}{
		{"nil error", nil, false},
		{"closed error", errors.New("device closed"), true},
		{"bad file descriptor", errors.New("bad file descriptor"), true},
		{"other error", errors.New("some other error"), false},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			result := isClosedError(tt.err)
			assert.Equal(t, tt.expected, result)
		})
	}
}

func TestCapsLockFromDevices(t *testing.T) {
	t.Run("caps lock is off", func(t *testing.T) {
		mockDevice := mocks.NewMockEvdevDevice(t)
		ledState := evdev.StateMap{
			ledCapslockKey: false,
		}
		mockDevice.EXPECT().State(evdev.EvType(evLedType)).Return(ledState, nil).Once()

		result, ok := capsLockFromDevices([]EvdevDevice{mockDevice})
		assert.True(t, ok)
		assert.False(t, result)
	})

	t.Run("error reading LED state", func(t *testing.T) {
		mockDevice := mocks.NewMockEvdevDevice(t)
		mockDevice.EXPECT().State(evdev.EvType(evLedType)).Return(nil, errors.New("read error")).Once()

		result, ok := capsLockFromDevices([]EvdevDevice{mockDevice})
		assert.False(t, ok)
		assert.False(t, result)
	})

	t.Run("falls back past device without LED state", func(t *testing.T) {
		noLedDevice := mocks.NewMockEvdevDevice(t)
		noLedDevice.EXPECT().State(evdev.EvType(evLedType)).Return(evdev.StateMap{}, nil).Once()

		ledDevice := mocks.NewMockEvdevDevice(t)
		ledState := evdev.StateMap{
			ledCapslockKey: true,
		}
		ledDevice.EXPECT().State(evdev.EvType(evLedType)).Return(ledState, nil).Once()

		result, ok := capsLockFromDevices([]EvdevDevice{noLedDevice, nil, ledDevice})
		assert.True(t, ok)
		assert.True(t, result)
	})
}

func TestLedLockState(t *testing.T) {
	writeLeds := func(t *testing.T, leds map[string]string) string {
		dir := t.TempDir()
		for name, brightness := range leds {
			assert.NoError(t, os.MkdirAll(filepath.Join(dir, name), 0o755))
			assert.NoError(t, os.WriteFile(filepath.Join(dir, name, "brightness"), []byte(brightness+"\n"), 0o644))
		}
		return dir
	}

	tests := []struct {
		name      string
		leds      map[string]string
		wantOn    bool
		wantFound bool
	}{
		{"no leds", map[string]string{"asus::kbd_backlight": "3"}, false, false},
		{"off", map[string]string{"input3::capslock": "0", "input3::numlock": "1"}, false, true},
		{"on in any keyboard", map[string]string{"input3::capslock": "0", "input7::capslock": "1"}, true, true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			leds := openSysfsLeds(writeLeds(t, tt.leds))
			defer leds.close()
			on, found := leds.state(ledCapslockKey)
			assert.Equal(t, tt.wantOn, on)
			assert.Equal(t, tt.wantFound, found)
		})
	}

	noWatcher := func() *fsnotify.Watcher { return nil }

	t.Run("manager reads initial state", func(t *testing.T) {
		m, err := NewLedManager(writeLeds(t, map[string]string{"input3::capslock": "1", "input3::numlock": "0"}), noWatcher)
		require.NoError(t, err)
		defer m.Close()
		assert.Equal(t, State{Available: true, CapsLock: true, NumLock: false}, m.GetState())
	})

	t.Run("manager accepts numlock only", func(t *testing.T) {
		m, err := NewLedManager(writeLeds(t, map[string]string{"input3::numlock": "1"}), noWatcher)
		require.NoError(t, err)
		defer m.Close()
		assert.Equal(t, State{Available: true, NumLock: true}, m.GetState())
	})

	awaitState := func(t *testing.T, ch chan State) State {
		select {
		case state := <-ch:
			return state
		case <-time.After(2 * time.Second):
			t.Fatal("no state published")
			return State{}
		}
	}

	t.Run("manager publishes polled changes", func(t *testing.T) {
		dir := writeLeds(t, map[string]string{"input3::capslock": "0", "input3::numlock": "0"})
		m, err := NewLedManager(dir, noWatcher)
		require.NoError(t, err)
		defer m.Close()
		ch := m.Subscribe("test")

		require.NoError(t, os.WriteFile(filepath.Join(dir, "input3::numlock", "brightness"), []byte("1\n"), 0o644))

		assert.True(t, awaitState(t, ch).NumLock)
	})

	t.Run("manager follows keyboard unplug and replug", func(t *testing.T) {
		dir := writeLeds(t, map[string]string{"input3::capslock": "1"})
		devInput := t.TempDir()
		eventNode := filepath.Join(devInput, "event3")
		require.NoError(t, os.WriteFile(eventNode, nil, 0o644))
		watcher, err := fsnotify.NewWatcher()
		require.NoError(t, err)
		require.NoError(t, watcher.Add(devInput))

		m, err := NewLedManager(dir, func() *fsnotify.Watcher { return watcher })
		require.NoError(t, err)
		defer m.Close()
		ch := m.Subscribe("test")

		require.NoError(t, os.RemoveAll(filepath.Join(dir, "input3::capslock")))
		require.NoError(t, os.Remove(eventNode))
		assert.False(t, awaitState(t, ch).CapsLock)

		ledDir := filepath.Join(dir, "input9::capslock")
		require.NoError(t, os.MkdirAll(ledDir, 0o755))
		require.NoError(t, os.WriteFile(filepath.Join(ledDir, "brightness"), []byte("1\n"), 0o644))
		assert.True(t, awaitState(t, ch).CapsLock)
	})
}
