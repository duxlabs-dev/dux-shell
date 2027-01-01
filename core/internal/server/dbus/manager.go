package dbus

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"strings"

	"github.com/duxlabs-dev/dux-go/dbusutil"
	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/systembus"
	"github.com/godbus/dbus/v5"
)

func NewManager() (*Manager, error) {
	systemConn, err := dbus.SystemBus()
	if err != nil {
		return nil, fmt.Errorf("failed to connect to system bus: %w", err)
	}

	sessionConn, err := dbus.SessionBus()
	if err != nil {
		return nil, fmt.Errorf("failed to connect to session bus: %w", err)
	}

	m := &Manager{
		systemConn:  systemConn,
		sessionConn: sessionConn,
		stopChan:    make(chan struct{}),
	}

	m.forwardSignals("system", systemConn)
	m.forwardSignals("session", sessionConn)
	m.wg.Go(func() {
		systembus.Follow("dbus", systemConn, m.stopChan, m.rebindSystem)
	})

	return m, nil
}

func (m *Manager) rebindSystem(conn *dbus.Conn) error {
	m.systemMu.Lock()
	defer m.systemMu.Unlock()

	var rules [][]dbus.MatchOption
	m.subscriptions.Range(func(_ string, sub *signalSubscription) bool {
		if sub.Bus == "system" {
			rules = append(rules, sub.matchOptions())
		}
		return true
	})
	signals, err := systembus.Subscribe(conn, rules)
	if err != nil {
		return fmt.Errorf("failed to restore match rules: %w", err)
	}
	m.systemConn = conn
	m.pumpSignals("system", conn, signals)
	return nil
}

func (m *Manager) getConn(bus string) (*dbus.Conn, error) {
	defer m.holdBus(bus)()
	return m.connLocked(bus)
}

// holdBus keeps the system bus from being rebound. The session bus never is.
func (m *Manager) holdBus(bus string) (release func()) {
	if bus != "system" {
		return func() {}
	}
	m.systemMu.RLock()
	return m.systemMu.RUnlock
}

func (m *Manager) connLocked(bus string) (*dbus.Conn, error) {
	switch bus {
	case "system":
		if m.systemConn == nil {
			return nil, fmt.Errorf("system bus not connected")
		}
		return m.systemConn, nil
	case "session":
		if m.sessionConn == nil {
			return nil, fmt.Errorf("session bus not connected")
		}
		return m.sessionConn, nil
	default:
		return nil, fmt.Errorf("invalid bus: %s (must be 'system' or 'session')", bus)
	}
}

func (m *Manager) Call(bus, dest, path, iface, method string, args []any) (*CallResult, error) {
	conn, err := m.getConn(bus)
	if err != nil {
		return nil, err
	}

	obj := conn.Object(dest, dbus.ObjectPath(path))
	fullMethod := iface + "." + method

	convertedArgs := convertArgs(args)
	call := obj.Call(fullMethod, 0, convertedArgs...)
	if call.Err != nil {
		return nil, fmt.Errorf("dbus call failed: %w", call.Err)
	}

	return &CallResult{Values: dbusutil.NormalizeSlice(call.Body)}, nil
}

func convertArgs(args []any) []any {
	result := make([]any, len(args))
	for i, arg := range args {
		result[i] = convertArg(arg)
	}
	return result
}

func convertArg(arg any) any {
	switch v := arg.(type) {
	case float64:
		if v == float64(uint32(v)) && v >= 0 && v <= float64(^uint32(0)) {
			return uint32(v)
		}
		if v == float64(int32(v)) {
			return int32(v)
		}
		return v
	case []any:
		return convertArgs(v)
	case map[string]any:
		result := make(map[string]any)
		for k, val := range v {
			result[k] = convertArg(val)
		}
		return result
	default:
		return arg
	}
}

func (m *Manager) GetProperty(bus, dest, path, iface, property string) (*PropertyResult, error) {
	conn, err := m.getConn(bus)
	if err != nil {
		return nil, err
	}

	obj := conn.Object(dest, dbus.ObjectPath(path))

	var variant dbus.Variant
	err = obj.Call("org.freedesktop.DBus.Properties.Get", 0, iface, property).Store(&variant)
	if err != nil {
		return nil, fmt.Errorf("failed to get property: %w", err)
	}

	return &PropertyResult{Value: dbusutil.Normalize(variant.Value())}, nil
}

func (m *Manager) SetProperty(bus, dest, path, iface, property string, value any) error {
	conn, err := m.getConn(bus)
	if err != nil {
		return err
	}

	obj := conn.Object(dest, dbus.ObjectPath(path))

	call := obj.Call("org.freedesktop.DBus.Properties.Set", 0, iface, property, dbus.MakeVariant(value))
	if call.Err != nil {
		return fmt.Errorf("failed to set property: %w", call.Err)
	}

	return nil
}

func (m *Manager) GetAllProperties(bus, dest, path, iface string) (map[string]any, error) {
	conn, err := m.getConn(bus)
	if err != nil {
		return nil, err
	}

	obj := conn.Object(dest, dbus.ObjectPath(path))

	var props map[string]dbus.Variant
	err = obj.Call("org.freedesktop.DBus.Properties.GetAll", 0, iface).Store(&props)
	if err != nil {
		return nil, fmt.Errorf("failed to get properties: %w", err)
	}

	result := make(map[string]any)
	for k, v := range props {
		result[k] = dbusutil.Normalize(v.Value())
	}

	return result, nil
}

func (m *Manager) Introspect(bus, dest, path string) (*IntrospectResult, error) {
	conn, err := m.getConn(bus)
	if err != nil {
		return nil, err
	}

	obj := conn.Object(dest, dbus.ObjectPath(path))

	var xml string
	err = obj.Call("org.freedesktop.DBus.Introspectable.Introspect", 0).Store(&xml)
	if err != nil {
		return nil, fmt.Errorf("failed to introspect: %w", err)
	}

	return &IntrospectResult{XML: xml}, nil
}

func (m *Manager) ListNames(bus string) (*ListNamesResult, error) {
	conn, err := m.getConn(bus)
	if err != nil {
		return nil, err
	}

	var names []string
	err = conn.BusObject().Call("org.freedesktop.DBus.ListNames", 0).Store(&names)
	if err != nil {
		return nil, fmt.Errorf("failed to list names: %w", err)
	}

	return &ListNamesResult{Names: names}, nil
}

func (s *signalSubscription) matchOptions() []dbus.MatchOption {
	var options []dbus.MatchOption
	if s.Sender != "" {
		options = append(options, dbus.WithMatchSender(s.Sender))
	}
	if s.Path != "" {
		options = append(options, dbus.WithMatchObjectPath(dbus.ObjectPath(s.Path)))
	}
	if s.Interface != "" {
		options = append(options, dbus.WithMatchInterface(s.Interface))
	}
	if s.Member != "" {
		options = append(options, dbus.WithMatchMember(s.Member))
	}
	return options
}

func (m *Manager) Subscribe(owner *ipc.ConnWriter, clientID, bus, sender, path, iface, member string) (*SubscribeResult, error) {
	defer m.holdBus(bus)()

	conn, err := m.connLocked(bus)
	if err != nil {
		return nil, err
	}

	subID := generateSubscriptionID()
	sub := &signalSubscription{
		Bus:       bus,
		Sender:    sender,
		Path:      path,
		Interface: iface,
		Member:    member,
		ClientID:  clientID,
		Owner:     owner,
	}

	if err := conn.AddMatchSignal(sub.matchOptions()...); err != nil {
		return nil, fmt.Errorf("failed to add match rule: %w", err)
	}
	m.subscriptions.Store(subID, sub)

	log.Debugf("dbus: subscribed %s to %s %s %s %s", subID, sender, path, iface, member)

	return &SubscribeResult{SubscriptionID: subID}, nil
}

func (m *Manager) Unsubscribe(subID string) error {
	sub, ok := m.subscriptions.Load(subID)
	if !ok {
		return fmt.Errorf("subscription not found: %s", subID)
	}
	defer m.holdBus(sub.Bus)()
	if _, ok := m.subscriptions.LoadAndDelete(subID); !ok {
		return fmt.Errorf("subscription not found: %s", subID)
	}

	conn, err := m.connLocked(sub.Bus)
	if err != nil {
		return err
	}

	if err := conn.RemoveMatchSignal(sub.matchOptions()...); err != nil {
		log.Warnf("dbus: failed to remove match rule: %v", err)
	}

	log.Debugf("dbus: unsubscribed %s", subID)

	return nil
}

// Match rules live as long as the request connection that added them, not the
// subscribe socket, which the shell re-dials whenever its service list changes.
func (m *Manager) ReleaseOnClose(ctx context.Context, owner *ipc.ConnWriter) {
	if _, loaded := m.owners.LoadOrStore(owner, struct{}{}); loaded {
		return
	}
	go func() {
		<-ctx.Done()
		m.owners.Delete(owner)
		m.unsubscribeOwner(owner)
	}()
}

func (m *Manager) unsubscribeOwner(owner *ipc.ConnWriter) {
	var toDelete []string
	m.subscriptions.Range(func(subID string, sub *signalSubscription) bool {
		if sub.Owner == owner {
			toDelete = append(toDelete, subID)
		}
		return true
	})

	for _, subID := range toDelete {
		_ = m.Unsubscribe(subID)
	}
}

// A re-dialed subscribe socket can register before the old one tears down, so
// the old release must only drop the channel it created. Channels are never
// closed here because dispatchSignal may be mid-send on another goroutine.
func (m *Manager) SubscribeSignals(clientID string) chan SignalEvent {
	ch := make(chan SignalEvent, 64)
	m.subscribersMu.Lock()
	m.signalSubscribers.Store(clientID, ch)
	m.subscribersMu.Unlock()
	return ch
}

func (m *Manager) UnsubscribeSignals(clientID string, ch chan SignalEvent) {
	m.subscribersMu.Lock()
	defer m.subscribersMu.Unlock()
	if current, ok := m.signalSubscribers.Load(clientID); ok && current == ch {
		m.signalSubscribers.Delete(clientID)
	}
}

func (m *Manager) forwardSignals(bus string, conn *dbus.Conn) {
	signals := make(chan *dbus.Signal, 256)
	conn.Signal(signals)
	m.pumpSignals(bus, conn, signals)
}

func (m *Manager) pumpSignals(bus string, conn *dbus.Conn, signals chan *dbus.Signal) {
	m.wg.Go(func() {
		systembus.Pump(conn, signals, m.stopChan, func(sig *dbus.Signal) { m.dispatchSignal(bus, sig) })
	})
}

func (m *Manager) dispatchSignal(bus string, sig *dbus.Signal) {
	path := string(sig.Path)
	iface := ""
	member := sig.Name

	if idx := strings.LastIndex(sig.Name, "."); idx != -1 {
		iface = sig.Name[:idx]
		member = sig.Name[idx+1:]
	}

	m.subscriptions.Range(func(subID string, sub *signalSubscription) bool {
		if sub.Bus != bus {
			return true
		}
		if sub.Path != "" && sub.Path != path && !strings.HasPrefix(path, sub.Path) {
			return true
		}
		if sub.Interface != "" && sub.Interface != iface {
			return true
		}
		if sub.Member != "" && sub.Member != member {
			return true
		}

		event := SignalEvent{
			SubscriptionID: subID,
			Sender:         sig.Sender,
			Path:           path,
			Interface:      iface,
			Member:         member,
			Body:           dbusutil.NormalizeSlice(sig.Body),
		}

		ch, ok := m.signalSubscribers.Load(sub.ClientID)
		if !ok {
			return true
		}

		select {
		case ch <- event:
		default:
			log.Warnf("dbus: channel full for %s, dropping signal", subID)
		}

		return true
	})
}

func (m *Manager) Close() {
	close(m.stopChan)
	m.wg.Wait()

	m.signalSubscribers.Range(func(clientID string, ch chan SignalEvent) bool {
		close(ch)
		m.signalSubscribers.Delete(clientID)
		return true
	})
}

func generateSubscriptionID() string {
	b := make([]byte, 8)
	if _, err := rand.Read(b); err != nil {
		log.Warnf("dbus: failed to generate random subscription ID: %v", err)
	}
	return hex.EncodeToString(b)
}
