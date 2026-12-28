package config

import (
	"errors"
	"os"
	"path/filepath"
	"testing"

	"github.com/duxlabs-dev/dux-shell/core/internal/deps"
	"github.com/duxlabs-dev/dux-shell/core/internal/mangoconf"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestDisableSessionRemovesEveryWantsLink(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	for _, unit := range []string{HyprlandSessionTarget, mangoconf.SessionTarget} {
		link := WantsLink(unit)
		require.NoError(t, os.MkdirAll(filepath.Dir(link), 0o755))
		require.NoError(t, os.Symlink("/dev/null", link))
	}
	var reloads int
	prev := systemctlUser
	systemctlUser = func(args ...string) error {
		if args[0] == "daemon-reload" {
			reloads++
		}
		return nil
	}
	t.Cleanup(func() { systemctlUser = prev })

	assert.Equal(t, []string{HyprlandSessionTarget, mangoconf.SessionTarget}, SessionWanted())
	removed, err := DisableSession()
	require.NoError(t, err)
	assert.Equal(t, []string{HyprlandSessionTarget, mangoconf.SessionTarget}, removed)
	assert.Empty(t, SessionWanted())
	assert.Equal(t, 1, reloads)

	removed, err = DisableSession()
	require.NoError(t, err)
	assert.Nil(t, removed)
	assert.Equal(t, 1, reloads)
}

func TestEnableSessionMangoWithoutTarget(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	calls := stubMango(t, false, nil)
	unit, err := EnableSession(deps.WindowManagerMango)
	require.Error(t, err)
	assert.Empty(t, unit)
	assert.Equal(t, 0, *calls)
}

func TestEnableAutostartAddsWantsOnce(t *testing.T) {
	cases := []struct {
		name      string
		wants     string
		link      bool
		wantAdded bool
	}{
		{"not hooked", "Wants=", false, true},
		{"only a similar name", "Wants=dms.service xdg-desktop-autostart.target.bak", false, true},
		{"unit wants the target", "Wants=dms.service xdg-desktop-autostart.target", false, false},
		{"link exists", "Wants=", true, false},
		{"a service ordered before graphical-session.target forms no cycle", "Wants=\nBefore=graphical-session.target", false, true},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			t.Setenv("HOME", t.TempDir())
			if tc.link {
				link := AutostartWantsLink(NiriSessionUnit)
				require.NoError(t, os.MkdirAll(filepath.Dir(link), 0o755))
				require.NoError(t, os.Symlink("/dev/null", link))
			}
			prevOut, prev := systemctlUserOutput, systemctlUser
			t.Cleanup(func() { systemctlUserOutput, systemctlUser = prevOut, prev })
			var added [][]string
			systemctlUserOutput = func(...string) (string, error) { return tc.wants, nil }
			systemctlUser = func(args ...string) error {
				added = append(added, args)
				return nil
			}

			unit, did, err := EnableAutostart(deps.WindowManagerNiri)
			require.NoError(t, err)
			assert.Equal(t, NiriSessionUnit, unit)
			assert.Equal(t, tc.wantAdded, did)
			if tc.wantAdded {
				assert.Equal(t, [][]string{{"add-wants", NiriSessionUnit, AutostartTarget}}, added)
			} else {
				assert.Empty(t, added)
			}
		})
	}
}

func TestEnableAutostartErrors(t *testing.T) {
	cases := []struct {
		name     string
		wm       deps.WindowManager
		target   bool
		show     string
		addWants error
	}{
		{"mango without a session target", deps.WindowManagerMango, false, "", nil},
		{"add-wants failing", deps.WindowManagerNiri, false, "", errors.New("no user bus")},
		{"a target ordered before graphical-session.target would form a cycle", deps.WindowManagerMango, true,
			"Wants=\nBefore=graphical-session.target shutdown.target\nFragmentPath=/home/u/.config/systemd/user/mango-session.target", nil},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			t.Setenv("HOME", t.TempDir())
			stubMango(t, tc.target, nil)
			prev, prevOut := systemctlUser, systemctlUserOutput
			var addCalls int
			systemctlUser = func(...string) error { addCalls++; return tc.addWants }
			systemctlUserOutput = func(...string) (string, error) { return tc.show, nil }
			t.Cleanup(func() { systemctlUser, systemctlUserOutput = prev, prevOut })

			_, added, err := EnableAutostart(tc.wm)
			require.Error(t, err)
			assert.False(t, added)
			if tc.addWants == nil {
				assert.Zero(t, addCalls)
			}
		})
	}
}
