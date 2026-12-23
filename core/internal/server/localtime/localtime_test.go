package localtime

import (
	"os"
	"testing"
	"time"
)

func TestSetZone(t *testing.T) {
	t.Setenv("TZ", "UTC")
	t.Cleanup(func() { zone.Store(nil) })

	if changed, _ := SetZone("America/New_York"); changed {
		t.Fatal("TZ must override the system zone")
	}

	os.Unsetenv("TZ")
	for _, name := range []string{"Europe/Berlin", "America/New_York"} {
		if changed, err := SetZone(name); err != nil || !changed {
			t.Fatalf("SetZone(%q) = %v, %v", name, changed, err)
		}
		want, _ := time.LoadLocation(name)
		if got := Now(); got.Hour() != got.In(want).Hour() || got.Location().String() != name {
			t.Errorf("Now() is in %v, want %s", got.Location(), name)
		}
	}

	if changed, err := SetZone("Not/AZone"); err == nil || changed {
		t.Error("an unknown zone must be rejected")
	}
	if got := Now().Location().String(); got != "America/New_York" {
		t.Errorf("a rejected zone replaced the current one with %s", got)
	}
}
