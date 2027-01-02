package wallpaper

import (
	"os"
	"testing"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/server/localtime"
)

func TestDailyScheduleFollowsZoneChange(t *testing.T) {
	t.Setenv("TZ", "UTC")
	os.Unsetenv("TZ")
	if _, err := localtime.SetZone("UTC"); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _, _ = localtime.SetZone("UTC") })

	m := newManager(nil, func(map[string]time.Time) {})
	defer m.Close()
	sub := m.Subscribe("test")
	defer m.Unsubscribe("test", sub)

	m.SetConfig(Config{Global: ScheduleConfig{Enabled: true, Mode: "time", Time: "18:00"}})
	awaitRotationHour(t, sub, 18)

	if _, err := localtime.SetZone("Etc/GMT+5"); err != nil {
		t.Fatal(err)
	}
	m.TriggerUpdate()
	awaitRotationHour(t, sub, 23)
}

func awaitRotationHour(t *testing.T, sub <-chan State, utcHour int) {
	t.Helper()
	deadline := time.After(2 * time.Second)
	for {
		select {
		case state := <-sub:
			if !state.NextRotation.IsZero() && state.NextRotation.UTC().Hour() == utcHour {
				return
			}
		case <-deadline:
			t.Fatalf("next rotation never moved to %d:00 UTC", utcHour)
		}
	}
}
