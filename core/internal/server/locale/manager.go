package locale

import (
	"context"
	"fmt"
	"os/exec"
	"slices"
	"strings"
	"time"

	"github.com/duxlabs-dev/dux-go/dbusutil"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/propwatch"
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
	*propwatch.Watcher[State]
}

func NewManager() (*Manager, error) {
	w, err := propwatch.New(dbusDest, dbusPath, State{Locale: map[string]string{}}, fetch)
	if err != nil {
		return nil, err
	}
	return &Manager{w}, nil
}

func fetch(obj dbus.BusObject) (State, error) {
	var props map[string]dbus.Variant
	if err := obj.Call(propsIface+".GetAll", 0, dbusInterface).Store(&props); err != nil {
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
	return m.Obj.Call(dbusInterface+".SetLocale", 0, entries, true).Err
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
