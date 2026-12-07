package firewall

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/godbus/dbus/v5"
)

const (
	firewalldName       = "org.fedoraproject.FirewallD1"
	firewalldPath       = "/org/fedoraproject/FirewallD1"
	firewalldConfigPath = "/org/fedoraproject/FirewallD1/config"
	firewalldZoneIface  = firewalldName + ".zone"
	firewalldConfig     = firewalldName + ".config"
	firewalldConfigZone = firewalldName + ".config.zone"

	actionConfig = firewalldName + ".config"

	nmName         = "org.freedesktop.NetworkManager"
	nmPath         = "/org/freedesktop/NetworkManager"
	nmDeviceIface  = nmName + ".Device"
	nmActiveIface  = nmName + ".Connection.Active"
	nmSettingsConn = nmName + ".Settings.Connection"
	nmUnsaved      = uint32(0x1)
	nmNotManaged   = uint32(0x2 | 0x4 | 0x8) // generated, volatile, external

	polkitName       = "org.freedesktop.PolicyKit1"
	polkitPath       = "/org/freedesktop/PolicyKit1/Authority"
	polkitCheckAuth  = "org.freedesktop.PolicyKit1.Authority.CheckAuthorization"
	polkitCancelAuth = "org.freedesktop.PolicyKit1.Authority.CancelCheckAuthorization"

	dbusDaemonIface = "org.freedesktop.DBus"

	callTimeout   = 15 * time.Second
	promptTimeout = 5 * time.Minute

	relockPoll = 15 * time.Second
)

// Docker, NetworkManager and libvirt rewrite these zones, so edits would not last.
func isManagedZone(name string) bool {
	return name == "docker" || name == "nm-shared" || strings.HasPrefix(name, "libvirt")
}

var builtinZones = []string{"block", "dmz", "drop", "external", "home", "internal", "public", "trusted", "work"}

func isBuiltinZone(name string) bool {
	return slices.Contains(builtinZones, name)
}

// firewalld caps zone names at 17 characters.
func validateZoneName(name string) error {
	if name == "" || len(name) > 17 {
		return errors.New("zone name must be 1 to 17 characters")
	}
	for _, r := range name {
		valid := r == '-' || r == '_' || r >= '0' && r <= '9' || r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z'
		if !valid {
			return fmt.Errorf("invalid character %q in zone name", r)
		}
	}
	return nil
}

type firewalldBus interface {
	Running() bool
	Authorized(ctx context.Context, action string, interactive bool) (bool, error)
	Call(path, method string, args []any, ret ...any) error
	SetNMZone(iface, zone string) (bool, error)
}

type systemBus struct {
	conn *dbus.Conn
}

func (b *systemBus) Running() bool {
	var owned bool
	obj := b.conn.Object(dbusDaemonIface, "/org/freedesktop/DBus")
	if err := obj.Call(dbusDaemonIface+".NameHasOwner", 0, firewalldName).Store(&owned); err != nil {
		return false
	}
	return owned
}

var promptSeq atomic.Uint64

type polkitSubject struct {
	Kind    string
	Details map[string]dbus.Variant
}

// Authorized asks polkit directly. firewalld's own check always allows interaction and
// blocks its main loop while a prompt is open, so nothing gated may reach firewalld first.
func (b *systemBus) Authorized(ctx context.Context, action string, interactive bool) (bool, error) {
	names := b.conn.Names()
	if len(names) == 0 {
		return false, errors.New("no bus name")
	}
	subject := polkitSubject{
		Kind:    "system-bus-name",
		Details: map[string]dbus.Variant{"name": dbus.MakeVariant(names[0])},
	}
	flags, timeout, cancelID := uint32(0), callTimeout, ""
	if interactive {
		flags, timeout = 1, promptTimeout
		cancelID = fmt.Sprintf("dms-firewall-%d", promptSeq.Add(1))
	}
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	if interactive {
		// Dropping the call alone leaves the password dialog open.
		stop := context.AfterFunc(ctx, func() { b.cancelPrompt(cancelID) })
		defer stop()
	}

	var result struct {
		Authorized bool
		Challenge  bool
		Details    map[string]string
	}
	call := b.conn.Object(polkitName, polkitPath).CallWithContext(ctx, polkitCheckAuth, 0,
		subject, action, map[string]string{}, flags, cancelID)
	if interactive && ctx.Err() != nil {
		return false, ErrAuthDismissed
	}
	if call.Err != nil {
		return false, call.Err
	}
	if err := call.Store(&result); err != nil {
		return false, err
	}
	if result.Authorized {
		return true, nil
	}
	if !interactive {
		return false, nil
	}
	if result.Details["polkit.dismissed"] != "" {
		return false, ErrAuthDismissed
	}
	return false, errors.New("authorization failed, is a polkit agent running?")
}

func (b *systemBus) cancelPrompt(cancelID string) {
	ctx, cancel := context.WithTimeout(context.Background(), callTimeout)
	defer cancel()
	call := b.conn.Object(polkitName, polkitPath).CallWithContext(ctx, polkitCancelAuth, 0, cancelID)
	if call.Err != nil {
		log.Warnf("[Firewall] polkit cancel failed: %v", call.Err)
	}
}

func (b *systemBus) Call(path, method string, args []any, ret ...any) error {
	ctx, cancel := context.WithTimeout(context.Background(), callTimeout)
	defer cancel()
	call := b.conn.Object(firewalldName, dbus.ObjectPath(path)).CallWithContext(ctx, method, 0, args...)
	if call.Err != nil {
		return call.Err
	}
	if len(ret) == 0 {
		return nil
	}
	return call.Store(ret...)
}

func (b *systemBus) SetNMZone(iface, zone string) (bool, error) {
	ctx, cancel := context.WithTimeout(context.Background(), callTimeout)
	defer cancel()

	var device dbus.ObjectPath
	if err := b.conn.Object(nmName, nmPath).CallWithContext(ctx, nmName+".GetDeviceByIpIface", 0, iface).Store(&device); err != nil {
		return false, nil
	}
	var active dbus.ObjectPath
	if err := b.nmProperty(ctx, device, nmDeviceIface, "ActiveConnection", &active); err != nil || active == "/" {
		return false, nil
	}
	var connPath dbus.ObjectPath
	if err := b.nmProperty(ctx, active, nmActiveIface, "Connection", &connPath); err != nil || connPath == "/" {
		return false, nil
	}
	var flags uint32
	if err := b.nmProperty(ctx, connPath, nmSettingsConn, "Flags", &flags); err != nil || flags&nmNotManaged != 0 {
		return false, nil
	}

	conn := b.conn.Object(nmName, connPath)
	var settings map[string]map[string]dbus.Variant
	if err := conn.CallWithContext(ctx, nmSettingsConn+".GetSettings", 0).Store(&settings); err != nil {
		return false, err
	}
	if settings["connection"] == nil {
		return false, nil
	}
	// NM ignores address-data and route-data when the deprecated keys come back with them.
	for _, family := range []string{"ipv4", "ipv6"} {
		delete(settings[family], "addresses")
		delete(settings[family], "routes")
	}
	settings["connection"]["zone"] = dbus.MakeVariant(zone)
	// Update writes the profile to disk, which an in-memory one must not end up on.
	method := ".Update"
	if flags&nmUnsaved != 0 {
		method = ".UpdateUnsaved"
	}
	if err := conn.CallWithContext(ctx, nmSettingsConn+method, 0, settings).Err; err != nil {
		return false, err
	}
	return true, nil
}

func (b *systemBus) nmProperty(ctx context.Context, path dbus.ObjectPath, iface, name string, out any) error {
	var value dbus.Variant
	call := b.conn.Object(nmName, path).CallWithContext(ctx, "org.freedesktop.DBus.Properties.Get", 0, iface, name)
	if err := call.Store(&value); err != nil {
		return err
	}
	return value.Store(out)
}

type firewalldBackend struct {
	bus  firewalldBus
	conn *dbus.Conn

	mu          sync.Mutex
	notify      func()
	relock      *time.Timer
	closed      bool
	cancelAuth  context.CancelFunc
	services    []Service
	servicesGen uint64

	signals chan *dbus.Signal
	stop    chan struct{}
	wg      sync.WaitGroup
}

func newFirewalldBackend() (*firewalldBackend, error) {
	conn, err := dbus.SystemBus()
	if err != nil {
		return nil, fmt.Errorf("system bus connection failed: %w", err)
	}
	return &firewalldBackend{bus: &systemBus{conn: conn}, conn: conn}, nil
}

func (b *firewalldBackend) Name() string  { return BackendFirewalld }
func (b *firewalldBackend) Running() bool { return b.bus.Running() }

func (b *firewalldBackend) Snapshot() (State, error) {
	state := State{Backend: BackendFirewalld, Zones: []Zone{}, Rules: []Rule{}, Warnings: []string{}}
	if !b.Running() {
		return state, nil
	}
	state.Active = true

	var names []string
	if err := b.bus.Call(firewalldPath, firewalldZoneIface+".getZones", nil, &names); err != nil {
		return state, err
	}
	var active map[string]map[string][]string
	if err := b.bus.Call(firewalldPath, firewalldZoneIface+".getActiveZones", nil, &active); err != nil {
		return state, err
	}
	if err := b.bus.Call(firewalldPath, firewalldName+".getDefaultZone", nil, &state.DefaultZone); err != nil {
		return state, err
	}

	authorized := b.authorized()
	state.Locked = !authorized
	if authorized {
		b.armRelock()
	}

	for _, name := range names {
		binding, isActive := active[name]
		zone := Zone{
			Name:       name,
			Active:     isActive,
			ReadOnly:   isManagedZone(name),
			Builtin:    isBuiltinZone(name),
			Interfaces: append([]string{}, binding["interfaces"]...),
			Rules:      []Rule{},
		}
		if authorized {
			if err := b.readZone(&zone); err != nil {
				return state, err
			}
		}
		state.Zones = append(state.Zones, zone)
	}
	return state, nil
}

type firewalldPort struct {
	Port  string
	Proto string
}

func (b *firewalldBackend) readZone(zone *Zone) error {
	var settings map[string]dbus.Variant
	if err := b.bus.Call(firewalldPath, firewalldZoneIface+".getZoneSettings2", []any{zone.Name}, &settings); err != nil {
		return err
	}
	rules := []Rule{}
	var services []string
	if value, ok := settings["services"]; ok {
		if err := value.Store(&services); err != nil {
			return err
		}
	}
	for _, service := range services {
		rules = append(rules, Rule{ID: KindService + ":" + service, Kind: KindService, Action: ActionAllow, Target: service})
	}

	var ports []firewalldPort
	if value, ok := settings["ports"]; ok {
		if err := value.Store(&ports); err != nil {
			return err
		}
	}
	for _, port := range ports {
		rules = append(rules, Rule{ID: KindPort + ":" + port.Port + "/" + port.Proto, Kind: KindPort, Action: ActionAllow, Target: port.Port, Proto: port.Proto})
	}

	var richRules []string
	if value, ok := settings["rules_str"]; ok {
		if err := value.Store(&richRules); err != nil {
			return err
		}
	}
	for _, rich := range richRules {
		rules = append(rules, parseRichRule(rich))
	}
	zone.Rules = rules
	return nil
}

func (b *firewalldBackend) Unlock() error {
	if !b.Running() {
		return errors.New("firewalld is not running")
	}
	return b.authorize()
}

func (b *firewalldBackend) authorizeWrite() error {
	return b.authorize()
}

// Polkit sends no signal when a temporary authorization lapses and does not say when it
// was granted, so poll it. Armed only while unlocked, so a locked page stays idle.
func (b *firewalldBackend) armRelock() {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.relock != nil || b.closed {
		return
	}
	b.relock = time.AfterFunc(relockPoll, b.checkRelock)
}

func (b *firewalldBackend) authorized() bool {
	authorized, err := b.bus.Authorized(context.Background(), actionConfig, false)
	if err != nil {
		log.Warnf("[Firewall] polkit check failed: %v", err)
	}
	return authorized
}

func (b *firewalldBackend) checkRelock() {
	authorized := b.authorized()

	b.mu.Lock()
	b.relock = nil
	notify := b.notify
	b.mu.Unlock()

	if authorized {
		b.armRelock()
		return
	}
	if notify != nil {
		notify()
	}
}

func (b *firewalldBackend) authorize() error {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	b.mu.Lock()
	if b.closed {
		b.mu.Unlock()
		return ErrAuthDismissed
	}
	b.cancelAuth = cancel
	b.mu.Unlock()

	authorized, err := b.bus.Authorized(ctx, actionConfig, true)
	if err != nil {
		return err
	}
	if !authorized {
		return errors.New("not authorized")
	}
	// Without a kept authorization firewalld would open its own blocking prompt on every read.
	if !b.authorized() {
		return errors.New("the polkit policy for " + actionConfig + " keeps no authorization; set it to auth_admin_keep")
	}
	b.armRelock()
	return nil
}

type firewalldItem struct {
	kind  string
	value string
	proto string
}

func specItems(spec RuleSpec) []firewalldItem {
	items := []firewalldItem{}
	for _, proto := range spec.protocols() {
		switch {
		case spec.needsRichRule():
			items = append(items, firewalldItem{kind: KindRaw, value: spec.richRule(proto)})
		case spec.Kind == KindService:
			items = append(items, firewalldItem{kind: KindService, value: spec.Target})
		default:
			items = append(items, firewalldItem{kind: KindPort, value: spec.Target, proto: proto})
		}
	}
	return items
}

func itemFromID(id string) (firewalldItem, error) {
	kind, value, ok := strings.Cut(id, ":")
	if !ok || value == "" {
		return firewalldItem{}, fmt.Errorf("invalid rule id: %q", id)
	}
	switch kind {
	case KindService, KindRaw:
		return firewalldItem{kind: kind, value: value}, nil
	case KindPort:
		port, proto, ok := strings.Cut(value, "/")
		if !ok {
			return firewalldItem{}, fmt.Errorf("invalid rule id: %q", id)
		}
		return firewalldItem{kind: kind, value: port, proto: proto}, nil
	}
	return firewalldItem{}, fmt.Errorf("invalid rule id: %q", id)
}

func (i firewalldItem) method(verb string) string {
	switch i.kind {
	case KindService:
		return verb + "Service"
	case KindPort:
		return verb + "Port"
	}
	return verb + "RichRule"
}

func (i firewalldItem) args() []any {
	if i.kind == KindPort {
		return []any{i.value, i.proto}
	}
	return []any{i.value}
}

// Permanent alone would need a reload, which drops runtime state owned by other tools.
func (b *firewalldBackend) applyItem(zone string, item firewalldItem, add bool) error {
	verb, benign := "remove", "NOT_ENABLED"
	if add {
		verb, benign = "add", "ALREADY_ENABLED"
	}

	configPath, err := b.configZonePath(zone)
	if err != nil {
		return err
	}
	method := item.method(verb)
	err = b.bus.Call(configPath, firewalldConfigZone+"."+method, item.args())
	if err != nil && !strings.Contains(err.Error(), benign) {
		return err
	}

	runtimeArgs := append([]any{zone}, item.args()...)
	if add {
		runtimeArgs = append(runtimeArgs, int32(0))
	}
	err = b.bus.Call(firewalldPath, firewalldZoneIface+"."+method, runtimeArgs)
	if err != nil && !strings.Contains(err.Error(), benign) {
		return fmt.Errorf("saved, but not applied until firewalld reloads: %w", err)
	}
	return nil
}

func (b *firewalldBackend) configZonePath(zone string) (string, error) {
	var path dbus.ObjectPath
	if err := b.bus.Call(firewalldConfigPath, firewalldConfig+".getZoneByName", []any{zone}, &path); err != nil {
		return "", err
	}
	return string(path), nil
}

func (b *firewalldBackend) SetInterfaceZone(iface, zone string) error {
	if isManagedZone(zone) {
		return fmt.Errorf("zone %s is managed by another program", zone)
	}
	if err := b.authorizeWrite(); err != nil {
		return err
	}

	// NetworkManager reapplies connection.zone on every activation, so firewalld's own
	// config must not hold such an interface.
	handled, err := b.bus.SetNMZone(iface, zone)
	if err != nil {
		return err
	}
	if handled {
		if err := b.leavePermanentZone(iface); err != nil {
			return err
		}
		return b.changeRuntimeZone(iface, zone)
	}

	var previous string
	if err := b.bus.Call(firewalldConfigPath, firewalldConfig+".getZoneOfInterface", []any{iface}, &previous); err != nil {
		return err
	}
	if previous != zone {
		if err := b.movePermanentInterface(iface, previous, zone); err != nil {
			return err
		}
	}

	return b.changeRuntimeZone(iface, zone)
}

func (b *firewalldBackend) changeRuntimeZone(iface, zone string) error {
	err := b.bus.Call(firewalldPath, firewalldZoneIface+".changeZoneOfInterface", []any{zone, iface})
	if err != nil {
		return fmt.Errorf("saved, but not applied until firewalld reloads: %w", err)
	}
	return nil
}

func (b *firewalldBackend) leavePermanentZone(iface string) error {
	var previous string
	if err := b.bus.Call(firewalldConfigPath, firewalldConfig+".getZoneOfInterface", []any{iface}, &previous); err != nil {
		return err
	}
	if previous == "" {
		return nil
	}
	return b.changePermanentInterface(previous, iface, "remove", "NOT_ENABLED")
}

// An interface can sit in only one permanent zone, so it has to leave the old one first.
func (b *firewalldBackend) movePermanentInterface(iface, previous, zone string) error {
	if previous != "" {
		if err := b.changePermanentInterface(previous, iface, "remove", "NOT_ENABLED"); err != nil {
			return err
		}
	}
	err := b.changePermanentInterface(zone, iface, "add", "ALREADY_ENABLED")
	if err == nil || previous == "" {
		return err
	}
	if restoreErr := b.changePermanentInterface(previous, iface, "add", "ALREADY_ENABLED"); restoreErr != nil {
		return fmt.Errorf("%w, and could not return to zone %s: %v", err, previous, restoreErr)
	}
	return err
}

func (b *firewalldBackend) changePermanentInterface(zone, iface, verb, benign string) error {
	path, err := b.configZonePath(zone)
	if err != nil {
		return err
	}
	err = b.bus.Call(path, firewalldConfigZone+"."+verb+"Interface", []any{iface})
	if err != nil && !strings.Contains(err.Error(), benign) {
		return err
	}
	return nil
}

func (b *firewalldBackend) AddRule(zone string, spec RuleSpec) error {
	if isManagedZone(zone) {
		return fmt.Errorf("zone %s is managed by another program", zone)
	}
	if spec.Name != "" {
		return errors.New("firewalld rules have no names")
	}
	if err := b.authorizeWrite(); err != nil {
		return err
	}
	for _, item := range specItems(spec) {
		if err := b.applyItem(zone, item, true); err != nil {
			return err
		}
	}
	return nil
}

// One authorization for the whole edit, since a policy without a kept one prompts per call.
func (b *firewalldBackend) UpdateRule(zone, id string, spec RuleSpec) error {
	if isManagedZone(zone) {
		return fmt.Errorf("zone %s is managed by another program", zone)
	}
	if spec.Name != "" {
		return errors.New("firewalld rules have no names")
	}
	old, err := itemFromID(id)
	if err != nil {
		return err
	}
	if err := b.authorizeWrite(); err != nil {
		return err
	}
	current := Zone{Name: zone}
	if err := b.readZone(&current); err != nil {
		return err
	}
	index := slices.IndexFunc(current.Rules, func(r Rule) bool { return r.ID == id })
	if index < 0 {
		return errors.New("no such rule")
	}
	if _, err := current.Rules[index].spec(); err != nil {
		return err
	}

	if err := b.applyItem(zone, old, false); err != nil {
		return err
	}
	for _, item := range specItems(spec) {
		if err = b.applyItem(zone, item, true); err != nil {
			break
		}
	}
	if err == nil {
		return nil
	}
	if restoreErr := b.applyItem(zone, old, true); restoreErr != nil {
		return fmt.Errorf("%w, and the old rule could not be restored: %v", err, restoreErr)
	}
	return err
}

func (b *firewalldBackend) RemoveRule(zone, id string) error {
	if isManagedZone(zone) {
		return fmt.Errorf("zone %s is managed by another program", zone)
	}
	item, err := itemFromID(id)
	if err != nil {
		return err
	}
	if err := b.authorizeWrite(); err != nil {
		return err
	}
	return b.applyItem(zone, item, false)
}

func (b *firewalldBackend) SetDefaults(change DefaultsChange) error {
	if change.Zone == "" {
		return errors.New("a zone is required")
	}
	if isManagedZone(change.Zone) {
		return fmt.Errorf("zone %s is managed by another program", change.Zone)
	}
	if err := b.authorizeWrite(); err != nil {
		return err
	}
	return b.bus.Call(firewalldPath, firewalldName+".setDefaultZone", []any{change.Zone})
}

func (b *firewalldBackend) zoneNames() ([]string, error) {
	var names []string
	err := b.bus.Call(firewalldConfigPath, firewalldConfig+".getZoneNames", nil, &names)
	return names, err
}

// Permanent zone changes only reach the runtime through a reload, so a new zone could
// not be used otherwise. Runtime-only state of other tools is lost, as with any reload.
func (b *firewalldBackend) reload() error {
	return b.bus.Call(firewalldPath, firewalldName+".reload", nil)
}

func (b *firewalldBackend) AddZone(name string) error {
	if err := validateZoneName(name); err != nil {
		return err
	}
	if isManagedZone(name) {
		return fmt.Errorf("zone %s is managed by another program", name)
	}
	if err := b.authorizeWrite(); err != nil {
		return err
	}
	names, err := b.zoneNames()
	if err != nil {
		return err
	}
	if slices.Contains(names, name) {
		var loaded []string
		if err := b.bus.Call(firewalldPath, firewalldZoneIface+".getZones", nil, &loaded); err != nil {
			return err
		}
		if slices.Contains(loaded, name) {
			return fmt.Errorf("zone %s already exists", name)
		}
		return b.reload()
	}
	var path dbus.ObjectPath
	if err := b.bus.Call(firewalldConfigPath, firewalldConfig+".addZone2", []any{name, map[string]dbus.Variant{}}, &path); err != nil {
		return err
	}
	return b.reload()
}

// Only custom, inactive zones may change, and never the default one.
func (b *firewalldBackend) checkCustomZone(name string) error {
	if isManagedZone(name) {
		return fmt.Errorf("zone %s is managed by another program", name)
	}
	if isBuiltinZone(name) {
		return fmt.Errorf("zone %s is built in", name)
	}
	return nil
}

func (b *firewalldBackend) checkZoneFree(name string) error {
	var defaultZone string
	if err := b.bus.Call(firewalldPath, firewalldName+".getDefaultZone", nil, &defaultZone); err != nil {
		return err
	}
	if defaultZone == name {
		return fmt.Errorf("zone %s is the default zone", name)
	}
	var active map[string]map[string][]string
	if err := b.bus.Call(firewalldPath, firewalldZoneIface+".getActiveZones", nil, &active); err != nil {
		return err
	}
	if _, ok := active[name]; ok {
		return fmt.Errorf("zone %s still has interfaces", name)
	}
	return nil
}

func (b *firewalldBackend) RenameZone(name, newName string) error {
	if err := validateZoneName(newName); err != nil {
		return err
	}
	if isManagedZone(newName) {
		return fmt.Errorf("zone %s is managed by another program", newName)
	}
	if err := b.checkCustomZone(name); err != nil {
		return err
	}
	if err := b.authorizeWrite(); err != nil {
		return err
	}
	names, err := b.zoneNames()
	if err != nil {
		return err
	}
	if slices.Contains(names, newName) {
		return fmt.Errorf("zone %s already exists", newName)
	}
	if err := b.checkZoneFree(name); err != nil {
		return err
	}
	path, err := b.configZonePath(name)
	if err != nil {
		return err
	}
	if err := b.bus.Call(path, firewalldConfigZone+".rename", []any{newName}); err != nil {
		return err
	}
	return b.reload()
}

func (b *firewalldBackend) RemoveZone(name string) error {
	if err := b.checkCustomZone(name); err != nil {
		return err
	}
	if err := b.authorizeWrite(); err != nil {
		return err
	}
	if err := b.checkZoneFree(name); err != nil {
		return err
	}
	path, err := b.configZonePath(name)
	if err != nil {
		return err
	}
	if err := b.bus.Call(path, firewalldConfigZone+".remove", nil); err != nil {
		return err
	}
	return b.reload()
}

func (b *firewalldBackend) ListServices() ([]Service, error) {
	if !b.authorized() {
		return nil, errHelperLocked
	}

	b.mu.Lock()
	cached, gen := b.services, b.servicesGen
	b.mu.Unlock()
	if cached != nil {
		return cached, nil
	}

	var names []string
	if err := b.bus.Call(firewalldPath, firewalldName+".listServices", nil, &names); err != nil {
		return nil, err
	}
	slices.Sort(names)

	services := make([]Service, 0, len(names))
	for _, name := range names {
		services = append(services, Service{Name: name, Ports: b.servicePorts(name)})
	}
	b.mu.Lock()
	if b.notify != nil && b.servicesGen == gen {
		b.services = services
	}
	b.mu.Unlock()
	return services, nil
}

func (b *firewalldBackend) servicePorts(name string) []string {
	out := []string{}
	var settings map[string]dbus.Variant
	if err := b.bus.Call(firewalldPath, firewalldName+".getServiceSettings2", []any{name}, &settings); err != nil {
		return out
	}
	var ports []firewalldPort
	if value, ok := settings["ports"]; ok {
		if err := value.Store(&ports); err != nil {
			return out
		}
	}
	for _, port := range ports {
		out = append(out, port.Port+"/"+port.Proto)
	}
	return out
}

var firewalldZoneSignals = []string{
	"ServiceAdded", "ServiceRemoved", "PortAdded", "PortRemoved", "RichRuleAdded", "RichRuleRemoved",
	"InterfaceAdded", "InterfaceRemoved", "ZoneOfInterfaceChanged", "ZoneUpdated",
}

func firewalldMatchRules() [][]dbus.MatchOption {
	rules := [][]dbus.MatchOption{
		{dbus.WithMatchSender(firewalldName), dbus.WithMatchInterface(firewalldName), dbus.WithMatchMember("DefaultZoneChanged")},
		{dbus.WithMatchSender(firewalldName), dbus.WithMatchInterface(firewalldName), dbus.WithMatchMember("Reloaded")},
		{dbus.WithMatchSender(dbusDaemonIface), dbus.WithMatchInterface(dbusDaemonIface), dbus.WithMatchMember("NameOwnerChanged"), dbus.WithMatchArg(0, firewalldName)},
	}
	for _, member := range firewalldZoneSignals {
		rules = append(rules, []dbus.MatchOption{dbus.WithMatchSender(firewalldName), dbus.WithMatchInterface(firewalldZoneIface), dbus.WithMatchMember(member)})
	}
	return rules
}

// The system bus is shared process-wide, so other managers' signals land on this channel too.
func isFirewalldSignal(sig *dbus.Signal) bool {
	if sig == nil {
		return false
	}
	if sig.Name == dbusDaemonIface+".NameOwnerChanged" {
		return len(sig.Body) > 0 && sig.Body[0] == firewalldName
	}
	return strings.HasPrefix(sig.Name, firewalldName+".")
}

func (b *firewalldBackend) Start(notify func()) error {
	b.mu.Lock()
	b.notify = notify
	b.mu.Unlock()
	for _, rule := range firewalldMatchRules() {
		if err := b.conn.AddMatchSignal(rule...); err != nil {
			return err
		}
	}
	b.signals = make(chan *dbus.Signal, 64)
	b.stop = make(chan struct{})
	b.conn.Signal(b.signals)

	b.wg.Go(func() {
		for {
			select {
			case <-b.stop:
				return
			case sig, ok := <-b.signals:
				if !ok {
					return
				}
				if isFirewalldSignal(sig) {
					if sig.Name == firewalldName+".Reloaded" || sig.Name == dbusDaemonIface+".NameOwnerChanged" {
						b.dropServiceCache()
					}
					notify()
				}
			}
		}
	})
	return nil
}

// Service definitions only change on reload or when firewalld restarts.
func (b *firewalldBackend) dropServiceCache() {
	b.mu.Lock()
	b.services = nil
	b.servicesGen++
	b.mu.Unlock()
}

func (b *firewalldBackend) Close() {
	b.mu.Lock()
	b.services = nil
	b.servicesGen++
	if b.relock != nil {
		b.relock.Stop()
		b.relock = nil
	}
	b.notify = nil
	b.closed = true
	if b.cancelAuth != nil {
		b.cancelAuth()
	}
	b.mu.Unlock()
	if b.stop == nil {
		return
	}
	close(b.stop)
	b.conn.RemoveSignal(b.signals)
	b.wg.Wait()
	for _, rule := range firewalldMatchRules() {
		_ = b.conn.RemoveMatchSignal(rule...)
	}
	b.stop = nil
}
