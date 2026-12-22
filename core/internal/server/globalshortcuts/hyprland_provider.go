package globalshortcuts

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"maps"
	"net"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"
	"unicode"

	"github.com/duxlabs-dev/dux-shell/core/internal/keybinds/providers"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/godbus/dbus/v5"
)

const (
	hyprlandMonitorRule = "type='method_call',interface='org.freedesktop.impl.portal.GlobalShortcuts'"
	hyprlandDebounce    = 200 * time.Millisecond
	hyprlandRetryDelay  = time.Second
	hyprlandMaxTries    = 5
	hyprlandListTimeout = 2 * time.Second
	hyprlandMaxSessions = 256
	// Default app id of Quickshell's GlobalShortcut, used by shell configs and plugins.
	hyprlandShellAppID = "quickshell"
)

type hyprlandBinds interface {
	ReplaceBindsByActionPrefix(prefix string, binds []providers.BindSpec) error
}

type hyprlandListEntry struct {
	Name        string `json:"name"`
	Description string `json:"description"`
}

// One portal BindShortcuts call. appID is empty when its session was created before DMS started.
type hyprlandRequest struct {
	appID     string
	shortcuts map[string]Shortcut
	tries     int
}

// Watches GlobalShortcuts registrations on the bus and writes the chosen keys as Hyprland global binds.
type HyprlandProvider struct {
	conn    *dbus.Conn
	manager *Manager
	binds   hyprlandBinds
	socket  string
	ctx     context.Context
	cancel  context.CancelFunc
	bindMu  sync.Mutex

	mu        sync.Mutex
	sessions  map[dbus.ObjectPath]string
	requests  []*hyprlandRequest
	timer     *time.Timer
	asking    map[string]bool
	dismissed map[string]bool
}

func StartHyprlandProvider(manager *Manager) (*HyprlandProvider, error) {
	signature := os.Getenv("HYPRLAND_INSTANCE_SIGNATURE")
	runtimeDir := os.Getenv("XDG_RUNTIME_DIR")
	binds := providers.NewHyprlandProvider("")
	if signature == "" || runtimeDir == "" || !binds.CanWriteBinds() {
		return nil, ErrNoGrabSupport
	}

	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		return nil, fmt.Errorf("connect to session bus: %w", err)
	}
	// A monitor connection must not send anything after this call.
	if err := conn.BusObject().Call("org.freedesktop.DBus.Monitoring.BecomeMonitor", 0, []string{hyprlandMonitorRule}, uint32(0)).Err; err != nil {
		conn.Close()
		return nil, fmt.Errorf("monitor GlobalShortcuts registrations: %w", err)
	}
	messages := make(chan *dbus.Message, 16)
	conn.Eavesdrop(messages)

	ctx, cancel := context.WithCancel(context.Background())
	p := &HyprlandProvider{
		conn:      conn,
		manager:   manager,
		binds:     binds,
		socket:    filepath.Join(runtimeDir, "hypr", signature, ".socket.sock"),
		ctx:       ctx,
		cancel:    cancel,
		sessions:  make(map[dbus.ObjectPath]string),
		asking:    make(map[string]bool),
		dismissed: make(map[string]bool),
	}
	manager.SetRebinder(p.rebind)
	go p.watch(messages)
	return p, nil
}

func (p *HyprlandProvider) Close() {
	p.cancel()
	p.mu.Lock()
	if p.timer != nil {
		p.timer.Stop()
	}
	p.mu.Unlock()
	p.conn.Eavesdrop(nil)
	p.conn.Close()
}

func (p *HyprlandProvider) watch(messages <-chan *dbus.Message) {
	for {
		select {
		case <-p.ctx.Done():
			return
		case msg, open := <-messages:
			if !open {
				log.Debugf("Session bus closed, Hyprland global shortcuts are no longer watched")
				return
			}
			p.handleMessage(msg)
		}
	}
}

func (p *HyprlandProvider) handleMessage(msg *dbus.Message) {
	if msg.Type != dbus.TypeMethodCall {
		return
	}
	member, _ := msg.Headers[dbus.FieldMember].Value().(string)
	var handle, session dbus.ObjectPath
	switch member {
	case "CreateSession":
		var appID string
		var options map[string]dbus.Variant
		if err := dbus.Store(msg.Body, &handle, &session, &appID, &options); err != nil {
			return
		}
		p.mu.Lock()
		if len(p.sessions) >= hyprlandMaxSessions {
			clear(p.sessions)
		}
		p.sessions[session] = appID
		p.mu.Unlock()
	case "BindShortcuts":
		var shortcuts []gnomeShortcut
		var parent string
		var options map[string]dbus.Variant
		if err := dbus.Store(msg.Body, &handle, &session, &shortcuts, &parent, &options); err != nil {
			return
		}
		p.noteRequest(session, requestedShortcuts(shortcuts))
	}
}

func (p *HyprlandProvider) noteRequest(session dbus.ObjectPath, requested []Shortcut) {
	if len(requested) == 0 || p.ctx.Err() != nil {
		return
	}
	request := &hyprlandRequest{shortcuts: make(map[string]Shortcut, len(requested))}
	for _, shortcut := range requested {
		request.shortcuts[shortcut.ID] = shortcut
	}

	p.mu.Lock()
	defer p.mu.Unlock()
	appID, seen := p.sessions[session]
	if seen && appID == "" {
		return
	}
	request.appID = appID
	p.requests = append(p.requests, request)
	p.armLocked(hyprlandDebounce)
}

func (p *HyprlandProvider) armLocked(delay time.Duration) {
	if p.timer == nil {
		p.timer = time.AfterFunc(delay, p.process)
		return
	}
	p.timer.Reset(delay)
}

func (p *HyprlandProvider) process() {
	if p.ctx.Err() != nil {
		return
	}
	p.mu.Lock()
	requests := p.requests
	p.requests = nil
	p.mu.Unlock()
	if len(requests) == 0 {
		return
	}

	entries, err := readHyprlandShortcutList(p.socket)
	if err != nil {
		log.Warnf("Failed to read Hyprland global shortcuts: %v", err)
	}

	// Hyprland may not have registered the shortcuts yet, so unmatched requests are retried a few times.
	var unmatched []*hyprlandRequest
	matched := make(map[string][]Shortcut)
	for _, request := range requests {
		found := matchRequest(entries, request)
		if len(found) == 0 {
			if request.tries++; request.tries < hyprlandMaxTries {
				unmatched = append(unmatched, request)
			} else {
				log.Debugf("Dropping global shortcut request without a Hyprland match: %v", slices.Sorted(maps.Keys(request.shortcuts)))
			}
			continue
		}
		for appID, shortcuts := range found {
			for _, shortcut := range shortcuts {
				if !slices.ContainsFunc(matched[appID], func(known Shortcut) bool { return known.ID == shortcut.ID }) {
					matched[appID] = append(matched[appID], shortcut)
				}
			}
		}
	}
	if len(unmatched) > 0 {
		p.mu.Lock()
		p.requests = append(p.requests, unmatched...)
		p.armLocked(hyprlandRetryDelay)
		p.mu.Unlock()
	}

	for appID, shortcuts := range unsavedApps(matched, p.manager.GetState().Apps) {
		if p.claim(appID) {
			go p.ask(appID, shortcuts)
		}
	}
}

func (p *HyprlandProvider) claim(appID string) bool {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.asking[appID] || p.dismissed[appID] {
		return false
	}
	p.asking[appID] = true
	return true
}

func (p *HyprlandProvider) ask(appID string, shortcuts []Shortcut) {
	saved, err := p.manager.Bind(p.ctx, appID, shortcuts)

	p.mu.Lock()
	delete(p.asking, appID)
	if errors.Is(err, ErrDenied) {
		p.dismissed[appID] = true
	}
	p.mu.Unlock()

	if err != nil {
		return
	}
	p.rebind(App{ID: appID, Shortcuts: saved})
}

func (p *HyprlandProvider) rebind(app App) {
	p.bindMu.Lock()
	defer p.bindMu.Unlock()
	if err := applyHyprlandBinds(p.binds, app); err != nil {
		log.Warnf("Failed to write global shortcut binds for %s: %v", app.ID, err)
	}
}

// Hyprland's list never shrinks. A request names its app through its session when DMS saw it created,
// otherwise every list entry with a requested shortcut id counts.
func matchRequest(entries []hyprlandListEntry, request *hyprlandRequest) map[string][]Shortcut {
	matched := make(map[string][]Shortcut)
	for _, entry := range entries {
		appID, shortcutID, found := strings.Cut(entry.Name, ":")
		if !found || appID == "" || appID == hyprlandShellAppID || !isPrintable(appID) || !isPrintable(shortcutID) {
			continue
		}
		if request.appID != "" && appID != request.appID {
			continue
		}
		shortcut, requested := request.shortcuts[shortcutID]
		if !requested {
			continue
		}
		if shortcut.Description == "" {
			shortcut.Description = entry.Description
		}
		matched[appID] = append(matched[appID], shortcut)
	}
	return matched
}

func isPrintable(text string) bool {
	return !strings.ContainsFunc(text, func(r rune) bool { return !unicode.IsPrint(r) })
}

// Drops apps whose requested shortcuts the store already holds.
func unsavedApps(matched map[string][]Shortcut, saved []App) map[string][]Shortcut {
	for appID, shortcuts := range matched {
		index := slices.IndexFunc(saved, func(app App) bool { return app.ID == appID })
		if index < 0 {
			continue
		}
		known := saved[index].Shortcuts
		if !slices.ContainsFunc(shortcuts, func(shortcut Shortcut) bool {
			return !slices.ContainsFunc(known, func(k Shortcut) bool { return k.ID == shortcut.ID })
		}) {
			delete(matched, appID)
		}
	}
	return matched
}

func applyHyprlandBinds(binds hyprlandBinds, app App) error {
	var specs []providers.BindSpec
	for _, shortcut := range app.Shortcuts {
		if !isPrintable(app.ID) || !isPrintable(shortcut.ID) {
			continue
		}
		description := strings.Map(func(r rune) rune {
			if unicode.IsPrint(r) {
				return r
			}
			return -1
		}, shortcut.Description)
		for _, trigger := range shortcut.Triggers {
			if !isPrintable(trigger) {
				continue
			}
			specs = append(specs, providers.BindSpec{Key: trigger, Action: "global " + app.ID + ":" + shortcut.ID, Description: description})
		}
	}
	return binds.ReplaceBindsByActionPrefix("global "+app.ID+":", specs)
}

func readHyprlandShortcutList(socket string) ([]hyprlandListEntry, error) {
	conn, err := net.DialTimeout("unix", socket, hyprlandListTimeout)
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	if err := conn.SetDeadline(time.Now().Add(hyprlandListTimeout)); err != nil {
		return nil, err
	}
	if _, err := conn.Write([]byte("j/globalshortcuts")); err != nil {
		return nil, err
	}
	data, err := io.ReadAll(io.LimitReader(conn, 1<<20))
	if err != nil {
		return nil, err
	}
	return parseHyprlandShortcutList(data)
}

func parseHyprlandShortcutList(data []byte) ([]hyprlandListEntry, error) {
	var entries []hyprlandListEntry
	if err := json.Unmarshal(data, &entries); err != nil {
		return nil, fmt.Errorf("parse shortcut list: %w", err)
	}
	return entries, nil
}
