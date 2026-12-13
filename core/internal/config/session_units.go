package config

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/deps"
	"github.com/duxlabs-dev/dux-shell/core/internal/mangoconf"
)

// dms.service is wanted by the compositor's own session unit rather than enabled
// for graphical-session.target, so it never starts under GNOME or KDE on the same user.
const (
	HyprlandSessionTarget = "hyprland-session.target"
	NiriSessionUnit       = "niri.service"

	// AutostartTarget runs the entries in ~/.config/autostart; a session unit has to want it.
	AutostartTarget = "xdg-desktop-autostart.target"
)

const (
	systemctlTimeout = 10 * time.Second
	// Verbs that reload the manager re-run every generator, which takes longer than a property read.
	reloadTimeout = 60 * time.Second
)

var systemdBooted = SystemdUsable

// SystemdBooted reports whether the host booted with systemd, systemd's own sd_booted test.
// A systemctl stand-in without it (Artix and Devuan ship some) doesn't count.
func SystemdBooted() bool {
	_, err := os.Stat("/run/systemd/system")
	return err == nil
}

// SystemdUsable is SystemdBooted plus a systemctl on PATH to talk to it.
func SystemdUsable() bool {
	if !SystemdBooted() {
		return false
	}
	_, err := exec.LookPath("systemctl")
	return err == nil
}

var sessionUnits = []string{HyprlandSessionTarget, NiriSessionUnit, mangoconf.SessionTarget}

var systemctlUser = func(args ...string) error {
	timeout := systemctlTimeout
	if len(args) > 0 && (args[0] == "daemon-reload" || args[0] == "add-wants") {
		timeout = reloadTimeout
	}
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()
	output, err := exec.CommandContext(ctx, "systemctl", append([]string{"--user"}, args...)...).CombinedOutput()
	if err == nil {
		return nil
	}
	if detail := strings.TrimSpace(string(output)); detail != "" {
		return fmt.Errorf("%s: %w", detail, err)
	}
	return err
}

var systemctlUserOutput = func(args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), systemctlTimeout)
	defer cancel()
	output, err := exec.CommandContext(ctx, "systemctl", append([]string{"--user"}, args...)...).Output()
	var exitErr *exec.ExitError
	if errors.As(err, &exitErr) {
		if detail := strings.TrimSpace(string(exitErr.Stderr)); detail != "" {
			err = fmt.Errorf("%s: %w", detail, err)
		}
	}
	return strings.TrimSpace(string(output)), err
}

// SessionUnitName is the unit dms.service is wanted by under wm, with no side effects.
func SessionUnitName(wm deps.WindowManager) string {
	switch wm {
	case deps.WindowManagerHyprland:
		return HyprlandSessionTarget
	case deps.WindowManagerNiri:
		return NiriSessionUnit
	case deps.WindowManagerMango:
		return mangoconf.SessionTarget
	}
	return ""
}

// SessionUnit returns the unit dms.service should be wanted by under wm, making sure it
// exists. Hyprland before 0.57 gets our target written; Mango before 0.17.1 has none and yields "".
func SessionUnit(wm deps.WindowManager) (string, error) {
	switch wm {
	case deps.WindowManagerHyprland:
		if _, err := EnsureHyprlandSessionTarget(); err != nil {
			return "", fmt.Errorf("write %s: %w", HyprlandSessionTarget, err)
		}
		return HyprlandSessionTarget, nil
	case deps.WindowManagerNiri:
		return NiriSessionUnit, nil
	case deps.WindowManagerMango:
		if !mangoSessionTargetInstalled() {
			return "", nil
		}
		return mangoconf.SessionTarget, nil
	}
	return "", fmt.Errorf("unsupported compositor %v", wm)
}

// WantsLink is the add-wants symlink that starts dms.service with unit.
func WantsLink(unit string) string {
	return filepath.Join(os.Getenv("HOME"), ".config", "systemd", "user", unit+".wants", "dms.service")
}

func AutostartWantsLink(unit string) string {
	return filepath.Join(os.Getenv("HOME"), ".config", "systemd", "user", unit+".wants", AutostartTarget)
}

// WantsAutostart reports whether unit starts the autostart target, given the value of its
// Wants property or a wants link of ours.
func WantsAutostart(unit, wantsProperty string) bool {
	if slices.Contains(strings.Fields(wantsProperty), AutostartTarget) {
		return true
	}
	_, err := os.Lstat(AutostartWantsLink(unit))
	return err == nil
}

// SessionWanted lists the compositor units that currently pull dms.service in.
func SessionWanted() []string {
	var wanted []string
	for _, unit := range sessionUnits {
		if _, err := os.Lstat(WantsLink(unit)); err == nil {
			wanted = append(wanted, unit)
		}
	}
	return wanted
}

// EnableSession makes wm's session unit want dms.service and returns that unit.
func EnableSession(wm deps.WindowManager) (string, error) {
	unit, err := SessionUnit(wm)
	if err != nil {
		return "", err
	}
	if unit == "" {
		return "", errors.New("this Mango has no mango-session.target (added in 0.17.1); start DMS from the Mango config instead")
	}
	if err := systemctlUser("add-wants", unit, "dms"); err != nil {
		return unit, fmt.Errorf("add-wants %s dms: %w", unit, err)
	}
	return unit, nil
}

// EnableAutostart makes wm's session unit want the autostart target, unless it already
// does, and returns that unit and whether a link was added.
func EnableAutostart(wm deps.WindowManager) (unit string, added bool, err error) {
	unit, err = SessionUnit(wm)
	if err != nil {
		return "", false, err
	}
	if unit == "" {
		return "", false, errors.New("this Mango has no mango-session.target (added in 0.17.1)")
	}
	out, err := systemctlUserOutput("show", "-p", "Wants,Before,FragmentPath", unit)
	if err != nil {
		return unit, false, fmt.Errorf("read Wants of %s: %w", unit, err)
	}
	props := map[string]string{}
	for line := range strings.Lines(out) {
		if key, value, ok := strings.Cut(strings.TrimSpace(line), "="); ok {
			props[key] = value
		}
	}
	// A target orders itself after what it wants, and every entry runs after graphical-session.target.
	if strings.HasSuffix(unit, ".target") && slices.Contains(strings.Fields(props["Before"]), "graphical-session.target") {
		msg := fmt.Sprintf("%s has Before=graphical-session.target, which forms an ordering cycle with %s", unit, AutostartTarget)
		if path := props["FragmentPath"]; path != "" {
			msg += "; remove that line from " + path
		}
		return unit, false, errors.New(msg)
	}
	if WantsAutostart(unit, props["Wants"]) {
		return unit, false, nil
	}
	if err := systemctlUser("add-wants", unit, AutostartTarget); err != nil {
		return unit, false, fmt.Errorf("add-wants %s %s: %w", unit, AutostartTarget, err)
	}
	return unit, true, nil
}

// DisableSession drops dms.service from every compositor session unit and returns the ones it was wanted by.
func DisableSession() ([]string, error) {
	var removed []string
	for _, unit := range sessionUnits {
		if err := os.Remove(WantsLink(unit)); err != nil {
			if os.IsNotExist(err) {
				continue
			}
			return removed, err
		}
		removed = append(removed, unit)
	}
	if len(removed) == 0 {
		return nil, nil
	}
	return removed, systemctlUser("daemon-reload")
}

// RunningCompositor identifies the compositor of the current session from its environment.
func RunningCompositor() (deps.WindowManager, bool) {
	switch {
	case os.Getenv("HYPRLAND_INSTANCE_SIGNATURE") != "":
		return deps.WindowManagerHyprland, true
	case os.Getenv("NIRI_SOCKET") != "":
		return deps.WindowManagerNiri, true
	case os.Getenv("MANGO_INSTANCE_SIGNATURE") != "":
		return deps.WindowManagerMango, true
	}
	return 0, false
}

// systemdAutostart makes the compositor session start dms.service and returns false when
// that is not possible, so the deployed config keeps starting DMS itself.
func (cd *ConfigDeployer) systemdAutostart(wm deps.WindowManager, useSystemd bool) bool {
	name := SessionUnitName(wm)
	if !useSystemd {
		if err := os.Remove(WantsLink(name)); err == nil {
			cd.log("Removed dms.service from " + name)
		}
		// Mango 0.17.1+ and Hyprland 0.57+ start their own session target whenever systemd runs; niri.service never starts.
		if systemdBooted() && startsOwnSessionTarget(wm) {
			HookAutostart(wm, cd.log)
		}
		return false
	}
	unit, err := EnableSession(wm)
	if err != nil {
		cd.log(fmt.Sprintf("Warning: %v; starting DMS from the compositor config instead", err))
		if unit == "" {
			if err := os.Remove(WantsLink(name)); err == nil {
				cd.log("Removed dms.service from " + name)
			}
		}
		return false
	}
	cd.log("DMS starts as dms.service with " + unit)
	HookAutostart(wm, cd.log)
	return true
}

func startsOwnSessionTarget(wm deps.WindowManager) bool {
	switch wm {
	case deps.WindowManagerMango:
		return mangoSessionTargetInstalled()
	case deps.WindowManagerHyprland:
		return packagedHyprlandSessionTarget(packagedHyprlandSessionTargetDirs) != ""
	}
	return false
}

// HookAutostart runs EnableAutostart and reports the outcome through logf. A failure is only a
// warning, so it never changes how DMS itself is set up.
func HookAutostart(wm deps.WindowManager, logf func(string)) {
	unit, added, err := EnableAutostart(wm)
	switch {
	case err != nil:
		logf(fmt.Sprintf("Warning: autostart entries may not start: %v", err))
	case added:
		logf("Autostart entries start with " + unit)
	}
}

// An already active session unit ignores a new wants link until next login, so a deploy
// from inside that session starts dms.service itself.
func (cd *ConfigDeployer) startInLiveSession(wm deps.WindowManager) {
	if running, ok := RunningCompositor(); !ok || running != wm {
		return
	}
	if systemctlUser("is-active", "--quiet", SessionUnitName(wm)) != nil {
		return
	}
	if err := systemctlUser("start", "--no-block", "dms.service"); err != nil {
		cd.log(fmt.Sprintf("Warning: failed to start dms.service: %v", err))
		return
	}
	cd.log("Started dms.service in the running session")
}
