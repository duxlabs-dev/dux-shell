package geolocation

import "time"

const (
	retryMin = 5 * time.Second
	retryMax = 10 * time.Minute
)

type Location struct {
	Latitude  float64
	Longitude float64
}

func (l Location) known() bool { return l.Latitude != 0 || l.Longitude != 0 }

// RetryDelay is how long to wait after the given number of consecutive failed lookups.
func RetryDelay(failures int) time.Duration {
	return min(retryMin<<min(max(failures-1, 0), 10), retryMax)
}

type Client interface {
	GetLocation() (Location, error)

	Subscribe(id string) chan Location
	Unsubscribe(id string)

	Close()
}
