package propwatch

import (
	"testing"

	"github.com/godbus/dbus/v5"
)

func TestGetStateKeepsLastStateWithoutBus(t *testing.T) {
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", "unix:path=/nonexistent")
	w := &Watcher[int]{state: 7, fetch: func(dbus.BusObject) (int, error) { return 0, nil }}

	if got := w.GetState(); got != 7 {
		t.Fatalf("GetState() = %d, want the last known state 7", got)
	}
	if err := w.Call("org.example.Method"); err == nil {
		t.Fatal("Call() succeeded without a system bus")
	}
}
