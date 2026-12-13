package autostart

import (
	"context"
	"errors"
	"fmt"
	"os"
	"testing"

	"github.com/duxlabs-dev/dux-shell/core/internal/deps"
	"github.com/stretchr/testify/assert"
)

func TestMain(m *testing.M) {
	systemctl = func(context.Context, ...string) (string, error) {
		panic("test reached systemctl")
	}
	systemdBooted = func() bool { return true }
	retryDelay = 0
	os.Exit(m.Run())
}

func TestDecide(t *testing.T) {
	hypr := Facts{Systemd: true, Compositor: deps.WindowManagerHyprland, CompositorOK: true, Unit: "hyprland-session.target", UnitLoaded: true}
	with := func(f Facts, edit func(*Facts)) Facts { edit(&f); return f }

	tests := []struct {
		name  string
		facts Facts
		want  Status
	}{
		{"systemd login with the unit queued and wanting the target is systemd",
			with(hypr, func(f *Facts) { f.UnitStarted, f.UnitWants, f.TargetUp = true, true, true }),
			Status{Controller: ControllerSystemd, Via: "hyprland-session.target", Systemd: true}},
		{"uwsm before the target is up is systemd",
			with(hypr, func(f *Facts) { f.Uwsm = true }),
			Status{Controller: ControllerSystemd, Via: "uwsm", Systemd: true}},
		{"no systemd is dms",
			Facts{Compositor: deps.WindowManagerNiri, CompositorOK: true, Unit: "niri.service"},
			Status{Controller: ControllerDMS}},
		{"hyprland unit never started is dms", hypr,
			Status{Controller: ControllerDMS, Systemd: true}},
		{"unit running without wanting the target needs a fix",
			with(hypr, func(f *Facts) { f.UnitStarted = true }),
			Status{Controller: ControllerNeedsFix, Via: "hyprland-session.target", Systemd: true}},
		{"unit running and wanting an idle target starts them from the next login",
			with(hypr, func(f *Facts) { f.UnitStarted, f.UnitWants = true, true }),
			Status{Controller: ControllerSystemd, Via: "hyprland-session.target", NextLogin: true, Systemd: true}},
		{"other compositor with the target up is systemd",
			Facts{Systemd: true, TargetUp: true},
			Status{Controller: ControllerSystemd, Systemd: true}},
		{"other compositor without the target is none",
			Facts{Systemd: true},
			Status{Controller: ControllerNone, Systemd: true}},
		{"other compositor without systemd is none on a host without systemd",
			Facts{},
			Status{Controller: ControllerNone}},
		{"a probe that failed on a systemd host never lets dms start them",
			with(hypr, func(f *Facts) { f.Unknown = true }),
			Status{Controller: ControllerNone, Unknown: true, Systemd: true}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, tt.want, decide(tt.facts))
		})
	}
}

func TestGet(t *testing.T) {
	const loadedUnit = "Id=niri.service\nLoadState=loaded\nActiveState=%s\nWants=%s\n\n" +
		"Id=xdg-desktop-autostart.target\nLoadState=loaded\nActiveState=inactive\nWants=\n"
	show := func(state, wants string) string {
		return fmt.Sprintf(loadedUnit, state, wants)
	}

	tests := []struct {
		name      string
		booted    bool
		wait      bool
		shows     []string
		showErr   error
		jobs      string
		jobsErr   []error
		uwsm      string
		uwsmErr   error
		want      Controller
		wantProbe int
	}{
		{"a queued start job of the target counts as started", true, false,
			[]string{show("inactive", "xdg-desktop-autostart.target")}, nil,
			"12 xdg-desktop-autostart.target start waiting", nil, "", nil, ControllerSystemd, 1},
		{"a queued stop job does not", true, false,
			[]string{show("inactive", "")}, nil,
			"12 niri.service stop running", nil, "", nil, ControllerDMS, 1},
		{"an active uwsm compositor unit is systemd without further probes", true, false,
			[]string{show("inactive", "")}, nil,
			"", nil, "wayland-wm@niri.desktop.service loaded active running niri", nil, ControllerSystemd, 0},
		{"a running unit without wants needs a fix", true, false,
			[]string{show("active", "graphical-session-pre.target")}, nil, "", nil, "", nil, ControllerNeedsFix, 1},
		{"a wanting unit that starts during the wait is systemd", true, true,
			[]string{show("inactive", "xdg-desktop-autostart.target"), show("activating", "xdg-desktop-autostart.target")}, nil,
			"", nil, "", nil, ControllerSystemd, 2},
		{"failing to list jobs is none", true, false,
			[]string{show("inactive", "")}, nil, "", []error{errors.New("exit status 1")}, "", nil, ControllerNone, 1},
		{"jobs listed on the retry decide", true, true,
			[]string{show("inactive", "")}, nil,
			"12 xdg-desktop-autostart.target start waiting", []error{errors.New("exit status 1"), nil}, "", nil, ControllerSystemd, 2},
		{"a timed out probe is none", true, false, []string{""}, context.DeadlineExceeded, "", nil, "", nil, ControllerNone, 1},
		{"an unreachable user manager is dms", true, false, []string{""}, errors.New("exit status 1"),
			"", []error{errors.New("exit status 1")}, "", errors.New("exit status 1"), ControllerDMS, 1},
		{"a failing show while the user manager answers is none", true, false, []string{""}, errors.New("exit status 1"),
			"", nil, "", nil, ControllerNone, 1},
		{"a timed out uwsm check is none even when the rest answers", true, false,
			[]string{show("inactive", "")}, nil, "", nil, "", context.DeadlineExceeded, ControllerNone, 1},
		{"no systemd as pid 1 is dms without probing", false, false, nil, nil, "", nil, "", nil, ControllerDMS, 0},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Setenv("HOME", t.TempDir())
			t.Setenv("HYPRLAND_INSTANCE_SIGNATURE", "")
			t.Setenv("MANGO_INSTANCE_SIGNATURE", "")
			t.Setenv("NIRI_SOCKET", "/run/niri.sock")
			probes, jobCalls := 0, 0
			stubBooted(t, tt.booted)
			stubSystemctl(t, func(args ...string) (string, error) {
				switch args[0] {
				case "show":
					probes++
					return tt.shows[min(probes, len(tt.shows))-1], tt.showErr
				case "list-jobs":
					jobCalls++
					if jobCalls <= len(tt.jobsErr) && tt.jobsErr[jobCalls-1] != nil {
						return "", tt.jobsErr[jobCalls-1]
					}
					return tt.jobs, nil
				case "list-units":
					return tt.uwsm, tt.uwsmErr
				}
				t.Fatalf("unexpected systemctl %v", args)
				return "", nil
			})

			got := Get(t.Context(), tt.wait)
			assert.Equal(t, tt.want, got.Controller)
			assert.Equal(t, tt.wantProbe, probes)
			if tt.uwsm != "" {
				assert.Zero(t, jobCalls)
			}
		})
	}
}

func stubSystemctl(t *testing.T, fn func(args ...string) (string, error)) {
	old := systemctl
	systemctl = func(_ context.Context, args ...string) (string, error) { return fn(args...) }
	t.Cleanup(func() { systemctl = old })
}

func stubBooted(t *testing.T, booted bool) {
	old := systemdBooted
	systemdBooted = func() bool { return booted }
	t.Cleanup(func() { systemdBooted = old })
}
