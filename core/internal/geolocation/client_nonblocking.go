package geolocation

import (
	"errors"
	"sync"
)

var errLookupPending = errors.New("location lookup pending")

type nonBlockingClient struct {
	Client
	onReady func()

	mu        sync.Mutex
	looking   bool
	ready     bool
	forgotten bool // during the running lookup, which may still return the old location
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
		c.forgotten = false
		go c.lookup()
	}
	return Location{}, errLookupPending
}

// ForgetIPLocation can wait for a running lookup, so mu is not held meanwhile.
func (c *nonBlockingClient) ForgetIPLocation() {
	c.Client.ForgetIPLocation()

	c.mu.Lock()
	defer c.mu.Unlock()
	c.ready = false
	c.forgotten = true
}

func (c *nonBlockingClient) lookup() {
	_, err := c.Client.GetLocation()

	c.mu.Lock()
	c.looking = false
	c.ready = err == nil && !c.forgotten
	c.mu.Unlock()

	if err != nil {
		return
	}
	c.onReady()
}
