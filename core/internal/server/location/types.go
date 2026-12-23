package location

import (
	"sync"
	"sync/atomic"

	"github.com/duxlabs-dev/dux-shell/core/internal/geolocation"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
)

type State struct {
	Latitude  float64 `json:"latitude"`
	Longitude float64 `json:"longitude"`
}

type Manager struct {
	state      *State
	stateMutex sync.RWMutex

	client    geolocation.Client
	startOnce sync.Once
	stale     atomic.Bool
	refresh   chan struct{}

	stopChan chan struct{}

	subscribers pubsub.Broker[State]
	dirty       chan struct{}
	notifierWg  sync.WaitGroup
	watchWg     sync.WaitGroup
}
