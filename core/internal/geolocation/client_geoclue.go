package geolocation

import (
	"context"
	"fmt"
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-go/dbusutil"
	"github.com/duxlabs-dev/dux-go/syncmap"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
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
	locationMutex sync.RWMutex
	seedMutex     sync.Mutex

	dbusConn   *dbus.Conn
	clientPath dbus.ObjectPath
	signals    chan *dbus.Signal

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
		dbusConn: dbusConn,
		stopChan: make(chan struct{}),
		signals:  make(chan *dbus.Signal, 256),
		settled:  make(chan struct{}),

		currLocation: &Location{
			Latitude:  0.0,
			Longitude: 0.0,
		},
	}
	c.settle = sync.OnceFunc(func() { close(c.settled) })

	if err := c.setupClient(); err != nil {
		return nil, err
	}

	if err := c.startSignalPump(); err != nil {
		return nil, err
	}

	return c, nil
}

func (c *GeoClueClient) Close() {
	close(c.stopChan)

	c.sigWG.Wait()

	if c.signals != nil {
		c.dbusConn.RemoveSignal(c.signals)
	}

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

func (c *GeoClueClient) setupClient() error {
	managerObj := c.dbusConn.Object(dbusGeoClueService, dbusGeoClueManagerPath)

	ctx, cancel := context.WithTimeout(context.Background(), geoClueSetupTimeout)
	defer cancel()
	if err := managerObj.CallWithContext(ctx, dbusGeoClueManagerGetClient, 0).Store(&c.clientPath); err != nil {
		return fmt.Errorf("failed to create GeoClue2 client: %w", err)
	}

	clientObj := c.dbusConn.Object(dbusGeoClueService, c.clientPath)
	setProperty := func(name string, value any) error {
		return clientObj.CallWithContext(ctx, dbusPropertiesSet, 0, dbusGeoClueClientInterface, name, dbus.MakeVariant(value)).Err
	}
	if err := setProperty("DesktopId", "dms"); err != nil {
		return fmt.Errorf("failed to set desktop ID: %w", err)
	}

	if err := setProperty("TimeThreshold", uint(10)); err != nil {
		return fmt.Errorf("failed to set time threshold: %w", err)
	}

	return nil
}

func (c *GeoClueClient) startSignalPump() error {
	c.dbusConn.Signal(c.signals)

	if err := c.dbusConn.AddMatchSignal(
		dbus.WithMatchObjectPath(c.clientPath),
		dbus.WithMatchInterface(dbusGeoClueClientInterface),
		dbus.WithMatchMember("LocationUpdated"),
	); err != nil {
		return err
	}

	c.sigWG.Go(func() {

		clientObj := c.dbusConn.Object(dbusGeoClueService, c.clientPath)
		started := clientObj.Go(dbusGeoClueClientTimeStart, 0, make(chan *dbus.Call, 1)).Done
		defer clientObj.Call(dbusGeoClueClientTimeStop, 0)
		time.AfterFunc(geoClueFixTimeout, c.settle)

		for {
			select {
			case <-c.stopChan:
				return
			case call := <-started:
				if call.Err != nil {
					log.Warnf("GeoClue: Start failed: %v", call.Err)
					c.settle()
				}
			case sig, ok := <-c.signals:
				if !ok {
					return
				}
				if sig == nil {
					continue
				}

				c.handleSignal(sig)
			}
		}
	})

	return nil
}

func (c *GeoClueClient) handleSignal(sig *dbus.Signal) {
	switch sig.Name {
	case dbusGeoClueClientLocationUpdated:
		if len(sig.Body) != 2 {
			return
		}

		newLocationPath, ok := sig.Body[1].(dbus.ObjectPath)
		if !ok {
			return
		}

		if err := c.handleLocationUpdated(newLocationPath); err != nil {
			log.Warn("GeoClue: Failed to handle location update: %v", err)
			return
		}
	}
}

func (c *GeoClueClient) handleLocationUpdated(path dbus.ObjectPath) error {
	locationObj := c.dbusConn.Object(dbusGeoClueService, path)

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

func (c *GeoClueClient) currentLocation() Location {
	c.locationMutex.RLock()
	defer c.locationMutex.RUnlock()
	if c.currLocation == nil {
		return Location{}
	}
	return *c.currLocation
}
