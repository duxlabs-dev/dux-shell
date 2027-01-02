package geolocation

import (
	"context"
	"fmt"
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-go/dbusutil"
	"github.com/duxlabs-dev/dux-go/syncmap"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/systembus"
	"github.com/godbus/dbus/v5"
)

const (
	dbusGeoClueService   = "org.freedesktop.GeoClue2"
	dbusGeoCluePath      = "/org/freedesktop/GeoClue2"
	dbusGeoClueInterface = dbusGeoClueService
	dbusPropertiesSet    = "org.freedesktop.DBus.Properties.Set"

	dbusGeoClueManagerPath      = dbusGeoCluePath + "/Manager"
	dbusGeoClueManagerInterface = dbusGeoClueInterface + ".Manager"
	dbusGeoClueManagerGetClient = dbusGeoClueManagerInterface + ".GetClient"

	dbusGeoClueClientInterface       = dbusGeoClueInterface + ".Client"
	dbusGeoClueClientTimeStart       = dbusGeoClueClientInterface + ".Start"
	dbusGeoClueClientTimeStop        = dbusGeoClueClientInterface + ".Stop"
	dbusGeoClueClientLocationUpdated = dbusGeoClueClientInterface + ".LocationUpdated"

	dbusGeoClueLocationInterface = dbusGeoClueInterface + ".Location"
	dbusGeoClueLocationLatitude  = dbusGeoClueLocationInterface + ".Latitude"
	dbusGeoClueLocationLongitude = dbusGeoClueLocationInterface + ".Longitude"
)

// GetClient can stay unanswered until geoclue quits, 60s later.
const geoClueSetupTimeout = 3 * time.Second

const geoClueFixTimeout = 5 * time.Second

type GeoClueClient struct {
	currLocation  *Location
	seededAt      time.Time // when currLocation came from the IP lookup, zero for a GeoClue fix
	locationMutex sync.RWMutex
	seedMutex     sync.Mutex

	stopChan chan struct{}
	sigWG    sync.WaitGroup

	settled chan struct{}
	settle  func()

	subscribers syncmap.Map[string, chan Location]
}

func newGeoClueClient() (*GeoClueClient, error) {
	dbusConn, err := dbus.SystemBus()
	if err != nil {
		return nil, fmt.Errorf("system bus connection failed: %w", err)
	}

	c := &GeoClueClient{
		stopChan: make(chan struct{}),
		settled:  make(chan struct{}),

		currLocation: &Location{
			Latitude:  0.0,
			Longitude: 0.0,
		},
	}
	c.settle = sync.OnceFunc(func() { close(c.settled) })

	if err := c.bind(dbusConn); err != nil {
		return nil, err
	}
	c.sigWG.Go(func() { systembus.Follow("geoclue", dbusConn, c.stopChan, c.bind) })

	return c, nil
}

func (c *GeoClueClient) bind(conn *dbus.Conn) error {
	clientPath, err := setupClient(conn)
	if err != nil {
		return err
	}
	return c.startSignalPump(conn, clientPath)
}

func (c *GeoClueClient) Close() {
	close(c.stopChan)

	c.sigWG.Wait()

	c.subscribers.Range(func(key string, ch chan Location) bool {
		close(ch)
		c.subscribers.Delete(key)
		return true
	})
}

func (c *GeoClueClient) Subscribe(id string) chan Location {
	ch := make(chan Location, 64)
	c.subscribers.Store(id, ch)
	return ch
}

func (c *GeoClueClient) Unsubscribe(id string) {
	if ch, ok := c.subscribers.LoadAndDelete(id); ok {
		close(ch)
	}
}

func setupClient(conn *dbus.Conn) (dbus.ObjectPath, error) {
	managerObj := conn.Object(dbusGeoClueService, dbusGeoClueManagerPath)

	ctx, cancel := context.WithTimeout(context.Background(), geoClueSetupTimeout)
	defer cancel()
	var clientPath dbus.ObjectPath
	if err := managerObj.CallWithContext(ctx, dbusGeoClueManagerGetClient, 0).Store(&clientPath); err != nil {
		return "", fmt.Errorf("failed to create GeoClue2 client: %w", err)
	}

	clientObj := conn.Object(dbusGeoClueService, clientPath)
	setProperty := func(name string, value any) error {
		return clientObj.CallWithContext(ctx, dbusPropertiesSet, 0, dbusGeoClueClientInterface, name, dbus.MakeVariant(value)).Err
	}
	if err := setProperty("DesktopId", "dms"); err != nil {
		return "", fmt.Errorf("failed to set desktop ID: %w", err)
	}

	if err := setProperty("TimeThreshold", uint(10)); err != nil {
		return "", fmt.Errorf("failed to set time threshold: %w", err)
	}

	return clientPath, nil
}

func (c *GeoClueClient) startSignalPump(conn *dbus.Conn, clientPath dbus.ObjectPath) error {
	rules := [][]dbus.MatchOption{{
		dbus.WithMatchObjectPath(clientPath),
		dbus.WithMatchInterface(dbusGeoClueClientInterface),
		dbus.WithMatchMember("LocationUpdated"),
	}}
	signals, err := systembus.Subscribe(conn, rules)
	if err != nil {
		return err
	}

	clientObj := conn.Object(dbusGeoClueService, clientPath)
	go func() {
		if err := clientObj.Call(dbusGeoClueClientTimeStart, 0).Err; err != nil {
			log.Warnf("GeoClue: Start failed: %v", err)
			c.settle()
		}
	}()
	time.AfterFunc(geoClueFixTimeout, c.settle)

	c.sigWG.Go(func() {
		defer systembus.RemoveMatches(conn, rules)
		defer clientObj.Call(dbusGeoClueClientTimeStop, 0)
		systembus.Pump(conn, signals, c.stopChan, func(sig *dbus.Signal) { c.handleSignal(conn, sig) })
	})

	return nil
}

func (c *GeoClueClient) handleSignal(conn *dbus.Conn, sig *dbus.Signal) {
	switch sig.Name {
	case dbusGeoClueClientLocationUpdated:
		if len(sig.Body) != 2 {
			return
		}

		newLocationPath, ok := sig.Body[1].(dbus.ObjectPath)
		if !ok {
			return
		}

		if err := c.handleLocationUpdated(conn, newLocationPath); err != nil {
			log.Warn("GeoClue: Failed to handle location update: %v", err)
			return
		}
	}
}

func (c *GeoClueClient) handleLocationUpdated(conn *dbus.Conn, path dbus.ObjectPath) error {
	locationObj := conn.Object(dbusGeoClueService, path)

	lat, err := locationObj.GetProperty(dbusGeoClueLocationLatitude)
	if err != nil {
		return err
	}

	long, err := locationObj.GetProperty(dbusGeoClueLocationLongitude)
	if err != nil {
		return err
	}

	c.locationMutex.Lock()
	c.currLocation.Latitude = dbusutil.AsOr(lat, 0.0)
	c.currLocation.Longitude = dbusutil.AsOr(long, 0.0)
	c.seededAt = time.Time{}
	c.locationMutex.Unlock()

	c.settle()
	c.notifySubscribers()
	return nil
}

func (c *GeoClueClient) notifySubscribers() {
	currentLocation := c.currentLocation()
	if !currentLocation.known() {
		return
	}

	c.subscribers.Range(func(key string, ch chan Location) bool {
		select {
		case ch <- currentLocation:
		default:
			log.Warn("GeoClue: subscriber channel full, dropping update")
		}
		return true
	})
}

// seedLocation keeps a GeoClue fix that arrived during the IP lookup.
func (c *GeoClueClient) seedLocation(loc Location) Location {
	c.locationMutex.Lock()
	defer c.locationMutex.Unlock()
	if c.currLocation.known() {
		return *c.currLocation
	}
	log.Info("Seeded GeoClue2 with IP location")
	*c.currLocation = loc
	c.seededAt = time.Now()
	return loc
}

func (c *GeoClueClient) GetLocation() (Location, error) {
	if loc := c.currentLocation(); loc.known() {
		return loc, nil
	}

	select {
	case <-c.settled:
	case <-c.stopChan:
		return Location{}, errClosed
	}

	c.seedMutex.Lock()
	defer c.seedMutex.Unlock()
	if loc := c.currentLocation(); loc.known() {
		return loc, nil
	}

	ipLoc, err := fetchIPLocation()
	if err != nil {
		return Location{}, fmt.Errorf("GeoClue2 has no fix, IP location seed failed: %w", err)
	}
	return c.seedLocation(ipLoc.Location), nil
}

func (c *GeoClueClient) ForgetIPLocation() {
	c.locationMutex.Lock()
	defer c.locationMutex.Unlock()
	if c.seededAt.IsZero() || lookedUpRecently(c.seededAt) {
		return
	}
	*c.currLocation = Location{}
	c.seededAt = time.Time{}
}

func (c *GeoClueClient) currentLocation() Location {
	c.locationMutex.RLock()
	defer c.locationMutex.RUnlock()
	if c.currLocation == nil {
		return Location{}
	}
	return *c.currLocation
}
