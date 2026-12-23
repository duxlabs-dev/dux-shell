package geolocation

import "time"

const (
	retryMin = 5 * time.Second
	retryMax = 10 * time.Minute

	ipLocationFresh = time.Minute
)

type Location struct {
	Latitude  float64
	Longitude float64
}

func (l Location) known() bool { return l.Latitude != 0 || l.Longitude != 0 }

// Wall clock, the monotonic one stops during suspend.
func lookedUpRecently(at time.Time) bool {
	age := time.Now().Round(0).Sub(at.Round(0))
	return age >= 0 && age < ipLocationFresh
}

// RetryDelay is how long to wait after the given number of consecutive failed lookups.
func RetryDelay(failures int) time.Duration {
	return min(retryMin<<min(max(failures-1, 0), 10), retryMax)
}

type Client interface {
	GetLocation() (Location, error)
	// ForgetIPLocation makes the next GetLocation look up the IP location again.
	// A GeoClue fix and a lookup from the last minute are kept, so several consumers can call it after one resume.
	ForgetIPLocation()

	Subscribe(id string) chan Location
	Unsubscribe(id string)

	Close()
}
