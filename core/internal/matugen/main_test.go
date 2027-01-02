package matugen

import (
	"fmt"
	"os"
	"testing"
)

// Tests must never read or write the real home or the real Qt setup.
func TestMain(m *testing.M) {
	dir, err := os.MkdirTemp("", "matugen-test-")
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	os.Setenv("HOME", dir)
	for _, k := range []string{"CONFIG", "DATA", "STATE", "CACHE"} {
		os.Setenv("XDG_"+k+"_HOME", dir+"/xdg-"+k)
	}
	os.Setenv("XDG_CONFIG_DIRS", dir+"/xdg-dirs")
	for _, k := range []string{
		"QTENGINE_CONFIG", "QT_QPA_PLATFORMTHEME", "QT_QPA_PLATFORMTHEME_QT6",
		"QT_PLUGIN_PATH", "DMS_ORIG_QT_PLUGIN_PATH", "DMS_ORIG_QT_QPA_PLATFORMTHEME",
		"DMS_ORIG_QT_QPA_PLATFORMTHEME_QT6", "DMS_SET_QT_QPA_PLATFORMTHEME",
	} {
		os.Unsetenv(k)
	}
	code := m.Run()
	os.RemoveAll(dir)
	os.Exit(code)
}
