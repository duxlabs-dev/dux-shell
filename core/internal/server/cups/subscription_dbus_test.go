package cups

import (
	"io"
	"net"
	"sync/atomic"
	"testing"
	"testing/synctest"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/pkg/ipp"
	"github.com/godbus/dbus/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

type leaseServer struct {
	CUPSClientInterface
	suspended atomic.Int64
	maxLease  time.Duration
	lastID    int
	expiry    map[int]time.Time
}

func (s *leaseServer) now() time.Time {
	return time.Now().Add(time.Duration(s.suspended.Load()))
}

func (s *leaseServer) alive(id int) bool {
	expiry, ok := s.expiry[id]
	return ok && s.now().Before(expiry)
}

func (s *leaseServer) SendRequest(_ string, req *ipp.Request, _ io.Writer) (*ipp.Response, error) {
	resp := ipp.NewResponse(ipp.StatusOk, req.RequestId)

	if req.Operation == ipp.OperationCreatePrinterSubscriptions {
		s.lastID++
		s.expiry[s.lastID] = s.now().Add(s.leaseOf(req))
		resp.SubscriptionAttributes = []ipp.Attributes{{"notify-subscription-id": {{Value: s.lastID}}}}
		return resp, nil
	}

	id, ok := req.OperationAttributes["notify-subscription-id"].(int)
	if !ok {
		id = req.OperationAttributes["notify-subscription-ids"].(int)
	}
	if !s.alive(id) {
		return nil, ipp.IPPError{Status: ipp.StatusErrorNotFound}
	}

	switch req.Operation {
	case ipp.OperationRenewSubscription:
		s.expiry[id] = s.now().Add(s.leaseOf(req))
	case ipp.OperationCancelSubscription:
		delete(s.expiry, id)
	}
	return resp, nil
}

func (s *leaseServer) leaseOf(req *ipp.Request) time.Duration {
	if s.maxLease > 0 {
		return s.maxLease
	}
	return time.Duration(req.SubscriptionAttributes["notify-lease-duration"].(int)) * time.Second
}

func offlineBus(t *testing.T) *dbus.Conn {
	pipe, remote := net.Pipe()
	remote.Close()
	conn, err := dbus.NewConn(pipe)
	require.NoError(t, err)
	t.Cleanup(func() { conn.Close() })
	return conn
}

func startLeasedSubscription(t *testing.T, conn *dbus.Conn) (*DBusSubscriptionManager, *leaseServer) {
	server := &leaseServer{expiry: make(map[int]time.Time)}
	sm := NewDBusSubscriptionManager(server, "http://127.0.0.1")
	sm.conn = conn
	sm.running = true
	subID, err := sm.createDBusSubscription()
	require.NoError(t, err)
	sm.subscriptionID = subID

	sm.wg.Add(1)
	go sm.dbusListenerLoop()
	synctest.Wait()
	return sm, server
}

func TestDBusSubscription_OutlivesLease(t *testing.T) {
	conn := offlineBus(t)
	synctest.Test(t, func(t *testing.T) {
		sm, server := startLeasedSubscription(t, conn)
		defer sm.Stop()

		time.Sleep(72*time.Hour + time.Minute)
		synctest.Wait()

		assert.True(t, server.alive(1))
		assert.Equal(t, 1, server.lastID)
		assert.Empty(t, sm.Events())
	})
}

func TestDBusSubscription_RecreatedAfterSuspend(t *testing.T) {
	conn := offlineBus(t)
	synctest.Test(t, func(t *testing.T) {
		sm, server := startLeasedSubscription(t, conn)

		server.suspended.Store(int64(48 * time.Hour))
		time.Sleep(12 * time.Hour)
		synctest.Wait()

		assert.True(t, server.alive(2))
		assert.Equal(t, 2, server.lastID)
		assert.Len(t, sm.Events(), 1)

		sm.Stop()
		assert.False(t, server.alive(2))
	})
}

func TestDBusSubscription_IdleAfterBusLoss(t *testing.T) {
	conn := offlineBus(t)
	watchdog := time.AfterFunc(2*time.Second, func() { panic("listener spins after losing the bus") })
	defer watchdog.Stop()

	synctest.Test(t, func(t *testing.T) {
		sm, server := startLeasedSubscription(t, conn)

		conn.Close()
		synctest.Wait()

		sm.Stop()
		assert.False(t, server.alive(1))
	})
}

func TestSubscription_RecreatedAfterCappedLease(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		server := &leaseServer{expiry: make(map[int]time.Time), maxLease: time.Hour}
		sm := NewSubscriptionManager(server, "http://127.0.0.1")
		require.NoError(t, sm.Start())

		time.Sleep(90 * time.Minute)
		synctest.Wait()

		assert.True(t, server.alive(2))
		assert.Len(t, sm.Events(), 1)

		sm.Stop()
		assert.False(t, server.alive(2))
	})
}
