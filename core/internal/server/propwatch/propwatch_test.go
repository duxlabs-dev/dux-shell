package propwatch

import (
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
)

func TestWatchStopsWhenBusConnectionIsLost(t *testing.T) {
	w := &Watcher[int]{signals: make(chan *dbus.Signal), done: make(chan struct{})}
	defer close(w.done)
	close(w.signals)

	stopped := make(chan struct{})
	go func() {
		w.watch()
		close(stopped)
	}()

	select {
	case <-stopped:
	case <-time.After(5 * time.Second):
		t.Fatal("watch keeps spinning on the closed signal channel")
	}
}
