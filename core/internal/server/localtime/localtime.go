// Package localtime follows system time zone changes, because Go loads
// time.Local only once per process.
package localtime

import (
	"os"
	"sync/atomic"
	"time"
)

var zone atomic.Pointer[time.Location]

func Now() time.Time {
	now := time.Now()
	if loc := zone.Load(); loc != nil {
		return now.In(loc)
	}
	return now
}

// SetZone reports whether the zone used by Now changed. A TZ environment variable overrides the system zone.
func SetZone(name string) (bool, error) {
	if _, ok := os.LookupEnv("TZ"); ok || name == "" {
		return false, nil
	}
	if loc := zone.Load(); loc != nil && loc.String() == name {
		return false, nil
	}
	loc, err := time.LoadLocation(name)
	if err != nil {
		return false, err
	}
	zone.Store(loc)
	return true, nil
}
