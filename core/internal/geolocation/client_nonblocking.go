package geolocation

import (
	"errors"
	"sync"
)

var errLookupPending = errors.New("location lookup pending")

type nonBlockingClient struct {
	Client
	onReady func()

	mu      sync.Mutex
	looking bool
	ready   bool
}

// NonBlocking fails GetLocation until a background lookup succeeds, then calls onReady.
func NonBlocking(client Client, onReady func()) Client {
	return &nonBlockingClient{Client: client, onReady: onReady}
}

func (c *nonBlockingClient) GetLocation() (Location, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.ready {
		return c.Client.GetLocation()
	}
	if !c.looking {
		c.looking = true
		go c.lookup()
	}
	return Location{}, errLookupPending
}

func (c *nonBlockingClient) lookup() {
	_, err := c.Client.GetLocation()

	c.mu.Lock()
	c.looking = false
	c.ready = err == nil
	c.mu.Unlock()

	if err != nil {
		return
	}
	c.onReady()
}
