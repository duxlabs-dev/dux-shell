package freedesktop

import (
	"fmt"
	"time"

	"github.com/duxlabs-dev/dux-go/dbusutil"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/godbus/dbus/v5"
)

// Every portal backend serving a namespace echoes a write, each in its own order and time,
// so an echo is matched to the write it names, and a write keeps matching until this long
// after it lands. A newer echo never retires an older write.
const iconThemeSettleWindow = 2 * time.Second

// Bounds the pending list if writes outpace their windows.
const maxIconThemeWrites = 8

var (
	writeIconTheme = func(theme string) error {
		return utils.GsettingsSet(gnomeInterfaceSchema, gnomeIconThemeKey, theme)
	}
	iconThemeNow = time.Now
)

type iconThemeWrite struct {
	theme string
	// zero while the write runs
	settlesAt time.Time
}

// SetIconTheme is the shell's one icon theme writer.
func (m *Manager) SetIconTheme(theme string) error {
	m.iconThemeWriteMu.Lock()
	defer m.iconThemeWriteMu.Unlock()

	m.stateMutex.RLock()
	unchanged := m.state.Settings.IconTheme == theme
	m.stateMutex.RUnlock()

	var write *iconThemeWrite
	if !unchanged {
		write = &iconThemeWrite{theme: theme}
		m.iconThemeMu.Lock()
		m.iconThemeWrites = append(m.iconThemeWrites, write)
		if over := len(m.iconThemeWrites) - maxIconThemeWrites; over > 0 {
			m.iconThemeWrites = m.iconThemeWrites[over:]
		}
		m.iconThemeMu.Unlock()
	}

	err := writeIconTheme(theme)

	if write != nil {
		m.iconThemeMu.Lock()
		if err != nil {
			m.forgetIconThemeWrite(write)
		} else {
			write.settlesAt = iconThemeNow().Add(iconThemeSettleWindow)
		}
		m.iconThemeMu.Unlock()
	}
	if err != nil {
		return fmt.Errorf("failed to set icon theme: %w", err)
	}

	m.stateMutex.Lock()
	m.state.Settings.IconTheme = theme
	m.stateMutex.Unlock()
	return nil
}

// Caller holds iconThemeMu.
func (m *Manager) forgetIconThemeWrite(write *iconThemeWrite) {
	for i, pending := range m.iconThemeWrites {
		if pending == write {
			m.iconThemeWrites = append(m.iconThemeWrites[:i], m.iconThemeWrites[i+1:]...)
			return
		}
	}
}

// Expired writes are dropped here, when a notice arrives, rather than by a timer.
func (m *Manager) isIconThemeEcho(theme string) bool {
	m.iconThemeMu.Lock()
	defer m.iconThemeMu.Unlock()

	now := iconThemeNow()
	echo := false
	kept := m.iconThemeWrites[:0]
	for _, write := range m.iconThemeWrites {
		if !write.settlesAt.IsZero() && now.After(write.settlesAt) {
			continue
		}
		kept = append(kept, write)
		echo = echo || write.theme == theme
	}
	clear(m.iconThemeWrites[len(kept):])
	m.iconThemeWrites = kept
	return echo
}

func (m *Manager) handleIconThemeChange(variant dbus.Variant) {
	theme, ok := dbusutil.As[string](variant)
	if !ok || m.isIconThemeEcho(theme) {
		return
	}
	m.followSystemIconTheme(theme)
}

func (m *Manager) followSystemIconTheme(theme string) {
	m.stateMutex.Lock()
	changed := m.state.Settings.IconTheme != theme
	if changed {
		m.state.Settings.IconTheme = theme
		m.state.Settings.IconThemeRevision++
	}
	m.stateMutex.Unlock()

	if changed {
		m.NotifySubscribers()
	}
}

func (m *Manager) readSystemIconTheme(dest string) {
	variant, err := m.readSetting(dest, gnomeInterfaceSchema, gnomeIconThemeKey)
	if err != nil {
		return
	}
	if theme, ok := dbusutil.As[string](variant); ok {
		m.followSystemIconTheme(theme)
	}
}

// A new portal owner never sent notices for what changed before it, so its state is read instead.
func (m *Manager) adoptPortalOwner(owner string) {
	m.portalOwner = owner
	if owner == "" {
		return
	}

	// A read taken during a write would report the theme being replaced.
	m.iconThemeWriteMu.Lock()
	defer m.iconThemeWriteMu.Unlock()
	m.iconThemeMu.Lock()
	m.iconThemeWrites = nil
	m.iconThemeMu.Unlock()

	m.readSystemIconTheme(owner)
	if variant, err := m.readSetting(owner, portalAppearanceNamespace, portalColorSchemeKey); err == nil {
		m.handleColorSchemeChange(variant)
	}
	for _, source := range motionSources {
		if variant, err := m.readSetting(owner, source.namespace, source.key); err == nil {
			m.handleMotionChange(source, variant)
		}
	}
}
