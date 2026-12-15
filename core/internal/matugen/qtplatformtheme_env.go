package matugen

import (
	"os"
	"sync"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
)

const (
	envPlatformTheme    = "QT_QPA_PLATFORMTHEME"
	envPlatformThemeQt6 = "QT_QPA_PLATFORMTHEME_QT6"
	envOrig             = "DMS_ORIG_QT_QPA_PLATFORMTHEME"
	envOrigQt6          = "DMS_ORIG_QT_QPA_PLATFORMTHEME_QT6"
	// envSet holds the value this program set, so a restart undoes only that.
	envSet = "DMS_SET_QT_QPA_PLATFORMTHEME"
)

var qtPlatformThemeEnvKeys = []string{envPlatformTheme, envPlatformThemeQt6, envOrig, envOrigQt6, envSet}

type QtPlatformThemeEnv struct {
	// PlatformTheme is QT_QPA_PLATFORMTHEME as the user's environment gave it,
	// not counting a value this program set in an earlier run.
	PlatformTheme string
	// Applied is the value this process set itself, empty when it set none.
	Applied string
}

type QtPlatformThemeStatus struct {
	Installed     []string `json:"installed"`
	PlatformTheme string   `json:"platformTheme"`
	Applied       string   `json:"applied"`
	// Styles and Style are set on request, while an engine that has styles is in use.
	Styles []string `json:"styles,omitempty"`
	Style  string   `json:"style,omitempty"`
}

var (
	qtPlatformThemeEnvMu       sync.RWMutex
	qtPlatformThemeEnvRecorded *QtPlatformThemeEnv
)

// restoreQtPlatformThemeEnv undoes the value this program set before a restart.
// A variable changed to anything else since then is kept. The markers always go.
func restoreQtPlatformThemeEnv(vars map[string]string) map[string]string {
	out := make(map[string]string, len(vars))
	for k, v := range vars {
		out[k] = v
	}
	set, wasSet := out[envSet]
	delete(out, envSet)
	for _, p := range [][2]string{{envPlatformTheme, envOrig}, {envPlatformThemeQt6, envOrigQt6}} {
		variable, marker := p[0], p[1]
		orig, marked := out[marker]
		delete(out, marker)
		if !marked || !wasSet || out[variable] != set {
			continue
		}
		if orig == "" {
			delete(out, variable)
		} else {
			out[variable] = orig
		}
	}
	return out
}

// planQtPlatformThemeEnv returns the variables it handles (absent means unset)
// after the startup steps. installed is only called when it matters.
func planQtPlatformThemeEnv(vars map[string]string, choice string, installed func(id string) bool) (map[string]string, QtPlatformThemeEnv) {
	out := restoreQtPlatformThemeEnv(vars)
	cur := out[envPlatformTheme]
	result := QtPlatformThemeEnv{PlatformTheme: cur}
	if !IsQtPlatformTheme(choice) || !installed(choice) {
		return out, result
	}

	out[envPlatformTheme] = choice
	out[envOrig] = cur
	out[envSet] = choice
	if qt6 := out[envPlatformThemeQt6]; qt6 == "" || qt6 == "gtk3" {
		out[envPlatformThemeQt6] = choice
		out[envOrigQt6] = qt6
	}
	result.Applied = choice
	return out, result
}

func readQtPlatformThemeEnv() map[string]string {
	vars := map[string]string{}
	for _, k := range qtPlatformThemeEnvKeys {
		if v, ok := os.LookupEnv(k); ok {
			vars[k] = v
		}
	}
	return vars
}

// ApplyQtPlatformThemeEnv sets QT_QPA_PLATFORMTHEME for this process and its
// children while the option is installed, even over a value the user set, and
// QT_QPA_PLATFORMTHEME_QT6 too when that is unset or gtk3. Any other choice sets
// nothing. Call once at startup.
func ApplyQtPlatformThemeEnv(choice string) QtPlatformThemeEnv {
	before := readQtPlatformThemeEnv()
	after, result := planQtPlatformThemeEnv(before, choice, qtPlatformThemeInstalled)
	for _, k := range qtPlatformThemeEnvKeys {
		v, ok := after[k]
		var err error
		switch old, had := before[k]; {
		case !ok && had:
			err = os.Unsetenv(k)
		case ok && (!had || old != v):
			err = os.Setenv(k, v)
		}
		if err != nil {
			log.Warnf("Failed to update %s: %v", k, err)
		}
	}

	qtPlatformThemeEnvMu.Lock()
	qtPlatformThemeEnvRecorded = &result
	qtPlatformThemeEnvMu.Unlock()
	return result
}

// StartupQtPlatformThemeEnv returns what ApplyQtPlatformThemeEnv recorded. Without
// a call (CLI processes) it reports the current environment and nothing applied.
func StartupQtPlatformThemeEnv() QtPlatformThemeEnv {
	qtPlatformThemeEnvMu.RLock()
	recorded := qtPlatformThemeEnvRecorded
	qtPlatformThemeEnvMu.RUnlock()
	if recorded != nil {
		return *recorded
	}
	return QtPlatformThemeEnv{PlatformTheme: restoreQtPlatformThemeEnv(readQtPlatformThemeEnv())[envPlatformTheme]}
}

func CurrentQtPlatformThemeStatus(withStyles bool) QtPlatformThemeStatus {
	env := StartupQtPlatformThemeEnv()
	status := QtPlatformThemeStatus{
		Installed:     InstalledQtPlatformThemes(),
		PlatformTheme: env.PlatformTheme,
		Applied:       env.Applied,
	}
	if withStyles {
		status.Styles, status.Style = QtStyles()
	}
	return status
}
