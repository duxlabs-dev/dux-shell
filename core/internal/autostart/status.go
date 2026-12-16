package autostart

import (
	"context"
	"errors"
	"os/exec"
	"strings"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/config"
	"github.com/duxlabs-dev/dux-shell/core/internal/deps"
)

type Controller string

const (
	ControllerSystemd  Controller = "systemd"
	ControllerNeedsFix Controller = "systemd-needs-fix"
	ControllerDMS      Controller = "dms"
	// ControllerNone means nothing starts them: a compositor DMS doesn't handle without the target,
	// or a systemd state that couldn't be read (Status.Unknown).
	ControllerNone Controller = "none"
)

// Status says who starts the autostart entries in this login. Via is "uwsm", the session unit or "".
type Status struct {
	Controller Controller `json:"controller"`
	Via        string     `json:"via"`
	NextLogin  bool       `json:"nextLogin"`
	Systemd    bool       `json:"systemd"`
	Unknown    bool       `json:"unknown"`
}

// Facts is what decide needs to know about the login. Unknown marks a systemd host whose
// probe failed halfway, so a queued start of the target may have been missed.
type Facts struct {
	Systemd      bool
	Compositor   deps.WindowManager
	CompositorOK bool
	Uwsm         bool
	TargetUp     bool
	Unit         string
	UnitLoaded   bool
	UnitStarted  bool
	UnitWants    bool
	Unknown      bool
}

const probeTimeout = 2 * time.Second

var retryDelay = 2 * time.Second

var systemctl = func(ctx context.Context, args ...string) (string, error) {
	cmd := exec.CommandContext(ctx, "systemctl", append([]string{"--user"}, args...)...)
	cmd.WaitDelay = 500 * time.Millisecond
	out, err := cmd.Output()
	if ctx.Err() != nil {
		return "", ctx.Err()
	}
	return string(out), err
}

var systemdBooted = config.SystemdUsable

// Get works out who starts the entries. With waitForSession, a session unit that wants the
// target but hasn't started yet gets one more look after retryDelay. A probe runs up to three
// systemctl calls of at most 2.5 s each, so Get takes up to about 8 s, or 17 s with the retry,
// unless ctx ends it sooner.
func Get(ctx context.Context, waitForSession bool) Status {
	f := probe(ctx)
	s := decide(f)
	pending := f.Unknown || s.Controller == ControllerDMS && f.UnitLoaded && f.UnitWants
	if !waitForSession || !pending {
		return s
	}
	select {
	case <-ctx.Done():
	case <-time.After(retryDelay):
	}
	return decide(probe(ctx))
}

func decide(f Facts) Status {
	s := Status{Systemd: f.Systemd}
	switch {
	case !f.CompositorOK:
		if !f.Systemd || !f.TargetUp && !f.Uwsm {
			s.Controller = ControllerNone
			return s
		}
		s.Controller = ControllerSystemd
		if f.Uwsm {
			s.Via = "uwsm"
		}
	case !f.Systemd:
		s.Controller = ControllerDMS
	case f.Uwsm:
		s.Controller, s.Via = ControllerSystemd, "uwsm"
	case f.TargetUp:
		s.Controller = ControllerSystemd
		if f.UnitWants {
			s.Via = f.Unit
		}
	case f.UnitStarted && f.UnitWants:
		s.Controller, s.Via, s.NextLogin = ControllerSystemd, f.Unit, true
	case f.UnitStarted:
		s.Controller, s.Via = ControllerNeedsFix, f.Unit
	case f.Unknown:
		// Not knowing whether systemd will start them must never end in a second launch.
		s.Controller = ControllerNone
	default:
		s.Controller = ControllerDMS
	}
	s.Unknown = s.Controller == ControllerNone && f.Unknown
	return s
}

func probe(ctx context.Context) Facts {
	var f Facts
	f.Compositor, f.CompositorOK = config.RunningCompositor()
	if !systemdBooted() {
		return f
	}
	if f.CompositorOK {
		f.Unit = config.SessionUnitName(f.Compositor)
	}
	call := func(args ...string) (string, error) {
		ctx, cancel := context.WithTimeout(ctx, probeTimeout)
		defer cancel()
		return systemctl(ctx, args...)
	}

	uwsm, uwsmErr := call("list-units", "--plain", "--no-legend", "--state=active,activating", "wayland-wm@*.service")
	if uwsmErr == nil && strings.TrimSpace(uwsm) != "" {
		f.Systemd, f.Uwsm = true, true
		return f
	}
	// Jobs first: a start job that finishes before show then reads as active instead of missed.
	jobs, jobsErr := call("list-jobs", "--plain", "--no-legend")
	units := []string{config.AutostartTarget}
	if f.Unit != "" {
		units = append(units, f.Unit)
	}
	out, err := call(append([]string{"show", "-p", "Id,LoadState,ActiveState,Wants"}, units...)...)
	switch {
	case timedOut(err) || timedOut(uwsmErr) || timedOut(jobsErr):
		f.Systemd, f.Unknown = true, true
		return f
	case err != nil && (uwsmErr == nil || jobsErr == nil):
		// The manager answered the other calls, so the session unit may still pull the target in.
		f.Systemd, f.Unknown = true, true
		return f
	case err != nil:
		// The user manager doesn't answer, so nothing can start the target.
		return f
	}
	f.Systemd = true
	f.Unknown = uwsmErr != nil || jobsErr != nil
	props := parseShow(out)
	queued := queuedStarts(jobs)

	target := props[config.AutostartTarget]
	f.TargetUp = started(target["ActiveState"]) || queued[config.AutostartTarget]
	if f.Unit != "" {
		unit := props[f.Unit]
		f.UnitLoaded = unit["LoadState"] == "loaded"
		f.UnitStarted = started(unit["ActiveState"]) || queued[f.Unit]
		f.UnitWants = config.WantsAutostart(f.Unit, unit["Wants"])
	}
	return f
}

func timedOut(err error) bool {
	return errors.Is(err, context.DeadlineExceeded) || errors.Is(err, context.Canceled)
}

func parseShow(out string) map[string]map[string]string {
	units := map[string]map[string]string{}
	for block := range strings.SplitSeq(out, "\n\n") {
		props := map[string]string{}
		for line := range strings.SplitSeq(block, "\n") {
			if key, value, ok := strings.Cut(line, "="); ok {
				props[key] = value
			}
		}
		if id := props["Id"]; id != "" {
			units[id] = props
		}
	}
	return units
}

func queuedStarts(jobs string) map[string]bool {
	queued := map[string]bool{}
	for line := range strings.Lines(jobs) {
		if fields := strings.Fields(line); len(fields) >= 3 && fields[2] != "stop" {
			queued[fields[1]] = true
		}
	}
	return queued
}

func started(state string) bool {
	switch state {
	case "active", "activating", "reloading", "refreshing":
		return true
	}
	return false
}
