package geolocation

import (
	"errors"
	"sync"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
)

var errClosed = errors.New("geolocation client closed")

type lazyClient struct {
	mu     sync.Mutex
	client Client
	closed bool
}

// NewClient contacts GeoClue only on the first GetLocation or Subscribe, both of which can block.
func NewClient() Client {
	return &lazyClient{}
}

func (c *lazyClient) start() (Client, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.closed {
		return nil, errClosed
	}
	if c.client == nil {
		c.client = connect()
	}
	return c.client, nil
}

func (c *lazyClient) GetLocation() (Location, error) {
	client, err := c.start()
	if err != nil {
		return Location{}, err
	}
	return client.GetLocation()
}

func (c *lazyClient) ForgetIPLocation() {
	c.mu.Lock()
	client := c.client
	c.mu.Unlock()
	if client == nil {
		return
	}
	client.ForgetIPLocation()
}

func (c *lazyClient) Subscribe(id string) chan Location {
	client, err := c.start()
	if err != nil {
		ch := make(chan Location)
		close(ch)
		return ch
	}
	return client.Subscribe(id)
}

func (c *lazyClient) Unsubscribe(id string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.client == nil {
		return
	}
	c.client.Unsubscribe(id)
}

func (c *lazyClient) Close() {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.closed {
		return
	}
	c.closed = true
	if c.client == nil {
		return
	}
	c.client.Close()
}

func connect() Client {
	geoclueClient, err := newGeoClueClient()
	if err != nil {
		log.Warnf("GeoClue2 unavailable: %v", err)
		return newIpClient()
	}
	return geoclueClient
}
