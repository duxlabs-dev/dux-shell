package network

import (
	"sync"

	"github.com/Wifx/gonetworkmanager/v2"
	"github.com/godbus/dbus/v5"
)

// profileCache saves a GetSettings call per saved profile on every refresh. Entries are shared, so callers must
// not modify them, and NetworkManager changes connection.timestamp without a signal, so don't read it from here.
type profileCache struct {
	mu         sync.Mutex
	generation uint64
	settings   map[dbus.ObjectPath]gonetworkmanager.ConnectionSettings
}

func newProfileCache() *profileCache {
	return &profileCache{settings: map[dbus.ObjectPath]gonetworkmanager.ConnectionSettings{}}
}

func (c *profileCache) get(conn gonetworkmanager.Connection) (gonetworkmanager.ConnectionSettings, error) {
	if c == nil {
		return conn.GetSettings()
	}
	path := conn.GetPath()
	c.mu.Lock()
	cached, ok := c.settings[path]
	generation := c.generation
	c.mu.Unlock()
	if ok {
		return cached, nil
	}

	settings, err := conn.GetSettings()
	if err != nil {
		return nil, err
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if generation == c.generation {
		c.settings[path] = settings
	}
	return settings, nil
}

func (c *profileCache) forget(path dbus.ObjectPath) {
	if c == nil {
		return
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	c.generation++
	delete(c.settings, path)
}

func (c *profileCache) currentGeneration() uint64 {
	if c == nil {
		return 0
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.generation
}

func (c *profileCache) clear() {
	if c == nil {
		return
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	c.generation++
	clear(c.settings)
}

func (b *NetworkManagerBackend) updateProfile(path dbus.ObjectPath, mutate func(nmSettings) error) error {
	defer b.profiles.forget(path)
	return UpdateConnectionProfile(b.nmObject(path), true, mutate)
}
