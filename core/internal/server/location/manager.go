package location

import (
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/geolocation"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/loginctl"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
)

func NewManager(client geolocation.Client) (*Manager, error) {
	m := &Manager{
		client:   client,
		dirty:    make(chan struct{}, 1),
		refresh:  make(chan struct{}, 1),
		stopChan: make(chan struct{}),
		state:    &State{},
	}

	m.notifierWg.Add(1)
	go m.notifier()

	return m, nil
}

// The geolocation client may fetch IP location on first use, so nothing
// touches it until a consumer actually asks for location data.
func (m *Manager) ensureStarted() {
	m.startOnce.Do(func() {
		m.stale.Store(false)
		go m.watch()
	})
}

// Close does not wait for watch, a lookup can hold it for seconds.
func (m *Manager) Close() {
	close(m.stopChan)
	m.notifierWg.Wait()
	m.watchWg.Wait()

	m.subscribers.Close()
}

func (m *Manager) Subscribe(id string) chan State {
	m.ensureStarted()
	ch := m.subscribers.Subscribe(id)
	m.refreshIfWanted()
	return ch
}

func (m *Manager) Unsubscribe(id string, ch chan State) {
	m.subscribers.Unsubscribe(id, ch)
}

// WatchLoginctl looks up the IP location again after a resume, the machine may have moved.
func (m *Manager) WatchLoginctl(lm *loginctl.Manager) {
	ch := lm.Subscribe("location")
	m.watchWg.Go(func() {
		defer lm.Unsubscribe("location", ch)
		slept := false
		for {
			select {
			case <-m.stopChan:
				return
			case state, ok := <-ch:
				if !ok {
					return
				}
				if state.PreparingForSleep {
					slept = true
					continue
				}
				if slept {
					slept = false
					m.markStale()
				}
			}
		}
	})
}

func (m *Manager) markStale() {
	m.stale.Store(true)
	m.refreshIfWanted()
}

// Without subscribers the lookup waits for the next one.
func (m *Manager) refreshIfWanted() {
	if !m.stale.Load() || m.subscribers.Len() == 0 {
		return
	}
	select {
	case m.refresh <- struct{}{}:
	default:
	}
}

// watch retries failed lookups until one succeeds or the client reports a location.
func (m *Manager) watch() {
	updates := m.client.Subscribe("locationManager")
	defer m.client.Unsubscribe("locationManager")

	lookup := time.NewTimer(0)
	defer lookup.Stop()

	failures := 0
	for {
		select {
		case <-m.stopChan:
			return
		case location, ok := <-updates:
			if !ok {
				return
			}
			lookup.Stop()
			m.handleLocationChange(location)
		case <-m.refresh:
			if !m.stale.Swap(false) {
				continue
			}
			m.client.ForgetIPLocation()
			failures = 0
			lookup.Reset(0)
		case <-lookup.C:
			if failures > 0 && m.subscribers.Len() == 0 {
				lookup.Reset(geolocation.RetryDelay(failures))
				continue
			}
			location, err := m.client.GetLocation()
			if err != nil {
				failures++
				delay := geolocation.RetryDelay(failures)
				log.Warnf("Location lookup failed, retrying in %s: %v", delay, err)
				lookup.Reset(delay)
				continue
			}
			m.handleLocationChange(location)
		}
	}
}

func (m *Manager) handleLocationChange(location geolocation.Location) {
	m.stateMutex.Lock()
	defer m.stateMutex.Unlock()

	m.state.Latitude = location.Latitude
	m.state.Longitude = location.Longitude

	m.notifySubscribers()
}

func (m *Manager) notifySubscribers() {
	select {
	case m.dirty <- struct{}{}:
	default:
	}
}

func (m *Manager) GetState() State {
	m.ensureStarted()
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()
	if m.state == nil {
		return State{
			Latitude:  0.0,
			Longitude: 0.0,
		}
	}
	stateCopy := *m.state
	return stateCopy
}

func (m *Manager) notifier() {
	defer m.notifierWg.Done()
	pubsub.RunDebouncedNotifier(pubsub.DebouncedConfig[State]{
		MinGap:   200 * time.Millisecond,
		Stop:     m.stopChan,
		Dirty:    m.dirty,
		Snapshot: m.GetState,
		Changed:  stateChanged,
		Broker:   &m.subscribers,
	})
}

func stateChanged(old, new *State) bool {
	if old == nil || new == nil {
		return true
	}
	if old.Latitude != new.Latitude {
		return true
	}
	if old.Longitude != new.Longitude {
		return true
	}

	return false
}
