package locale

import (
	"context"
	"errors"
	"fmt"
	"os/exec"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-go/dbusutil"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
	"github.com/godbus/dbus/v5"
)

const (
	dbusDest      = "org.freedesktop.locale1"
	dbusPath      = "/org/freedesktop/locale1"
	dbusInterface = "org.freedesktop.locale1"
	propsIface    = "org.freedesktop.DBus.Properties"
)

type State struct {
	Locale map[string]string `json:"locale"`
}

type Manager struct {
	conn        *dbus.Conn
	obj         dbus.BusObject
	signals     chan *dbus.Signal
	subscribers pubsub.Broker[State]
	done        chan struct{}
	closeOnce   sync.Once

	mu    sync.RWMutex
	state State
}

func NewManager() (*Manager, error) {
	conn, err := dbus.SystemBus()
	if err != nil {
		return nil, fmt.Errorf("failed to connect to system bus: %w", err)
	}

	var activatable []string
	if err := conn.BusObject().Call("org.freedesktop.DBus.ListActivatableNames", 0).Store(&activatable); err != nil {
		return nil, err
	}
	if !slices.Contains(activatable, dbusDest) {
		return nil, errors.New("locale1 is not available")
	}

	m := &Manager{
		conn:    conn,
		obj:     conn.Object(dbusDest, dbusPath),
		signals: make(chan *dbus.Signal, 16),
		done:    make(chan struct{}),
		state:   State{Locale: map[string]string{}},
	}

	conn.Signal(m.signals)
	if err := conn.AddMatchSignal(
		dbus.WithMatchSender(dbusDest),
		dbus.WithMatchObjectPath(dbusPath),
		dbus.WithMatchInterface(propsIface),
		dbus.WithMatchMember("PropertiesChanged"),
	); err != nil {
		conn.RemoveSignal(m.signals)
		return nil, err
	}

	go m.watch()
	return m, nil
}

// GetState returns the last known state when localed cannot be reached.
func (m *Manager) GetState() State {
	state, err := m.fetch()
	m.mu.Lock()
	defer m.mu.Unlock()
	if err != nil {
		return m.state
	}
	m.state = state
	return state
}

func (m *Manager) fetch() (State, error) {
	var props map[string]dbus.Variant
	if err := m.obj.Call(propsIface+".GetAll", 0, dbusInterface).Store(&props); err != nil {
		return State{}, err
	}
	return State{Locale: parseLocale(dbusutil.GetOr(props, "Locale", []string(nil)))}, nil
}

func parseLocale(entries []string) map[string]string {
	out := make(map[string]string, len(entries))
	for _, e := range entries {
		k, v, ok := strings.Cut(e, "=")
		if !ok || k == "" {
			continue
		}
		out[k] = v
	}
	return out
}

// ListLocales returns the locales generated on this system, like localectl list-locales.
func (m *Manager) ListLocales() ([]string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, "locale", "-a").Output()
	if err != nil {
		return nil, err
	}
	return parseLocaleList(string(out)), nil
}

func parseLocaleList(out string) []string {
	var locales []string
	for line := range strings.SplitSeq(out, "\n") {
		line = strings.TrimSpace(line)
		if line == "" || line == "C" || line == "POSIX" {
			continue
		}
		locales = append(locales, normalizeCodeset(line))
	}
	slices.Sort(locales)
	return slices.Compact(locales)
}

// normalizeCodeset spells utf8 as UTF-8 like localectl, which is what locale.conf
// usually holds, so a set value matches its list entry.
func normalizeCodeset(name string) string {
	base, rest, ok := strings.Cut(name, ".")
	if !ok {
		return name
	}
	codeset, modifier, hasModifier := strings.Cut(rest, "@")
	if !strings.EqualFold(codeset, "utf8") && !strings.EqualFold(codeset, "utf-8") {
		return name
	}
	if hasModifier {
		return base + ".UTF-8@" + modifier
	}
	return base + ".UTF-8"
}

// SetLocale replaces the whole system locale. Empty values are dropped, so an
// empty map resets it.
func (m *Manager) SetLocale(vars map[string]string) error {
	entries, err := buildEntries(vars)
	if err != nil {
		return err
	}
	return m.obj.Call(dbusInterface+".SetLocale", 0, entries, true).Err
}

func buildEntries(vars map[string]string) ([]string, error) {
	entries := make([]string, 0, len(vars))
	for k, v := range vars {
		if k != "LANG" && k != "LANGUAGE" && !strings.HasPrefix(k, "LC_") {
			return nil, fmt.Errorf("invalid locale variable: %s", k)
		}
		if v == "" {
			continue
		}
		if strings.ContainsAny(v, "=\n") {
			return nil, fmt.Errorf("invalid value for %s", k)
		}
		entries = append(entries, k+"="+v)
	}
	slices.Sort(entries)
	return entries, nil
}

func (m *Manager) Subscribe(id string) chan State {
	return m.subscribers.Subscribe(id)
}

func (m *Manager) Unsubscribe(id string, ch chan State) {
	m.subscribers.Unsubscribe(id, ch)
}

func (m *Manager) Close() {
	m.closeOnce.Do(func() {
		close(m.done)
		m.conn.RemoveSignal(m.signals)
		_ = m.conn.RemoveMatchSignal(
			dbus.WithMatchSender(dbusDest),
			dbus.WithMatchObjectPath(dbusPath),
			dbus.WithMatchInterface(propsIface),
			dbus.WithMatchMember("PropertiesChanged"),
		)
		m.subscribers.Close()
	})
}

func (m *Manager) watch() {
	for {
		select {
		case <-m.done:
			return
		case sig := <-m.signals:
			if sig == nil || sig.Path != dbusPath {
				continue
			}
			m.subscribers.PublishLatest(m.GetState())
		}
	}
}
