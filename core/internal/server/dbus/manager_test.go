package dbus

import (
	"bufio"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const testBusConfig = `<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:path=%s</listen>
  <auth>EXTERNAL</auth>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>`

func testBus(t *testing.T) (connect func() *dbus.Conn) {
	t.Helper()
	if _, err := exec.LookPath("dbus-daemon"); err != nil {
		t.Skip("requires dbus-daemon for an isolated bus")
	}
	dir := t.TempDir()
	config := filepath.Join(dir, "bus.conf")
	require.NoError(t, os.WriteFile(config, fmt.Appendf(nil, testBusConfig, filepath.Join(dir, "bus")), 0o600))
	cmd := exec.Command("dbus-daemon", "--config-file="+config, "--nofork", "--nopidfile", "--print-address=1")
	stdout, err := cmd.StdoutPipe()
	require.NoError(t, err)
	require.NoError(t, cmd.Start())
	t.Cleanup(func() {
		_ = cmd.Process.Kill()
		_ = cmd.Wait()
	})
	scanner := bufio.NewScanner(stdout)
	require.True(t, scanner.Scan(), "bus did not provide an address")
	address := scanner.Text()
	return func() *dbus.Conn {
		conn, err := dbus.Connect(address)
		require.NoError(t, err)
		t.Cleanup(func() { conn.Close() })
		return conn
	}
}

func own(t *testing.T, conn *dbus.Conn, name string) {
	t.Helper()
	reply, err := conn.RequestName(name, dbus.NameFlagReplaceExisting|dbus.NameFlagAllowReplacement|dbus.NameFlagDoNotQueue)
	require.NoError(t, err)
	require.Equal(t, dbus.RequestNameReplyPrimaryOwner, reply)
}

func newTestManager(t *testing.T, conn *dbus.Conn) *Manager {
	t.Helper()
	m := &Manager{sessionConn: conn, sessionSignals: make(chan *dbus.Signal, 256)}
	conn.Signal(m.sessionSignals)
	go func() {
		for sig := range m.sessionSignals {
			m.dispatchSignal("session", sig)
		}
	}()
	t.Cleanup(m.Close)
	return m
}

func subscribe(t *testing.T, m *Manager, client, sender, path, iface, member string) (string, chan SignalEvent) {
	t.Helper()
	events := m.SubscribeSignals(client)
	result, err := m.Subscribe(nil, client, "session", sender, path, iface, member)
	require.NoError(t, err)
	return result.SubscriptionID, events
}

func next(t *testing.T, events chan SignalEvent) any {
	t.Helper()
	select {
	case event := <-events:
		return event.Body[0]
	case <-time.After(5 * time.Second):
		require.Fail(t, "no signal")
		return nil
	}
}

func emit(t *testing.T, conn *dbus.Conn, path dbus.ObjectPath, body string) {
	t.Helper()
	require.NoError(t, conn.Emit(path, "org.example.Service.Changed", body))
}

func TestSignalSenderOwnership(t *testing.T) {
	connect := testBus(t)
	m := newTestManager(t, connect())
	granted, other, started := connect(), connect(), connect()
	own(t, granted, "org.example.Granted")
	own(t, other, "org.example.Other")

	id, narrow := subscribe(t, m, "narrow", "org.example.Granted", "", "", "")
	_, unique := subscribe(t, m, "unique", other.Names()[0], "", "", "")
	_, everything := subscribe(t, m, "everything", "", "/org/example", "", "")
	_, driver := subscribe(t, m, "driver", busDriver, "", busDriver, "NameOwnerChanged")
	_, later := subscribe(t, m, "later", "org.example.Later", "", "", "")

	emit(t, other, "/org/example", "other")
	assert.Equal(t, "other", next(t, everything))
	assert.Equal(t, "other", next(t, unique))
	emit(t, granted, "/org/example", "granted")
	assert.Equal(t, "granted", next(t, everything))
	assert.Equal(t, "granted", next(t, narrow), "another service's signal came first")

	own(t, started, "org.example.Later")
	emit(t, started, "/org/example", "started")
	assert.Equal(t, "org.example.Later", next(t, driver))
	assert.Equal(t, "started", next(t, later))
	assert.Equal(t, "started", next(t, everything))
	own(t, other, "org.example.Granted")
	emit(t, granted, "/org/example", "replaced")
	assert.Equal(t, "replaced", next(t, everything))
	emit(t, other, "/org/example", "took over")
	assert.Equal(t, "took over", next(t, everything))
	assert.Equal(t, "took over", next(t, narrow))

	require.NoError(t, m.Unsubscribe(id))
	for _, rule := range (&signalSubscription{Sender: "org.example.Granted"}).matchRules() {
		var gone dbus.Error
		require.ErrorAs(t, m.sessionConn.BusObject().Call("org.freedesktop.DBus.RemoveMatch", 0, rule).Err, &gone)
		assert.Equal(t, "org.freedesktop.DBus.Error.MatchRuleNotFound", gone.Name, rule)
	}
}

func TestSignalPathIsExact(t *testing.T) {
	connect := testBus(t)
	m := newTestManager(t, connect())
	_, exact := subscribe(t, m, "exact", "", "/a/b", "", "")
	// Its wider rule brings every signal to the shared connection.
	_, every := subscribe(t, m, "every", "", "", "org.example.Service", "")

	sender := connect()
	for _, path := range []dbus.ObjectPath{"/a/bc", "/a/b/c", "/a", "/a/b"} {
		emit(t, sender, path, string(path))
		assert.Equal(t, string(path), next(t, every))
	}
	assert.Equal(t, "/a/b", next(t, exact))
	assert.Empty(t, exact)
}

// Any peer can send this signal straight to the connection.
func TestNameOwnerChangedOnlyFromTheBus(t *testing.T) {
	m := &Manager{}
	sub := &signalSubscription{Bus: "session", Sender: "org.example.Granted", senderOwner: ":1.1", senderOwnerSeq: 5}
	m.subscriptions.Store("id", sub)
	changed := func(sender, unique string, seq dbus.Sequence) {
		m.dispatchSignal("session", &dbus.Signal{Sender: sender, Path: "/org/freedesktop/DBus", Name: busDriver + ".NameOwnerChanged", Body: []any{"org.example.Granted", ":1.1", unique}, Sequence: seq})
	}
	changed(":1.66", ":1.66", 6)
	assert.True(t, sub.isFrom(":1.1"))
	changed(busDriver, ":1.2", 4)
	assert.True(t, sub.isFrom(":1.1"), "older than what is known")
	changed(busDriver, ":1.3", 7)
	assert.True(t, sub.isFrom(":1.3"))
}
