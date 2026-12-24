package matugen

import (
	"maps"
	"os"
	"path/filepath"
	"testing"
)

func TestPlanQtPlatformThemeEnv(t *testing.T) {
	const T, T6, O, O6, S = envPlatformTheme, envPlatformThemeQt6, envOrig, envOrigQt6, envSet
	type vars = map[string]string
	both := []string{"qtengine", "qt5ct"}
	tests := []struct {
		name      string
		in        vars
		choice    string
		installed []string
		want      vars
		theme     string
		applied   string
	}{
		{"unset, qtengine", vars{}, "qtengine", both,
			vars{T: "qtengine", T6: "qtengine", O: "", O6: "", S: "qtengine"}, "", "qtengine"},
		{"gtk3, qtengine", vars{T: "gtk3", T6: "gtk3"}, "qtengine", both,
			vars{T: "qtengine", T6: "qtengine", O: "gtk3", O6: "gtk3", S: "qtengine"}, "gtk3", "qtengine"},
		{"user's qt6 variable stays", vars{T: "gtk3", T6: "kde"}, "qtengine", both,
			vars{T: "qtengine", T6: "kde", O: "gtk3", S: "qtengine"}, "gtk3", "qtengine"},
		{"choice not installed", vars{T: "gtk3"}, "qt5ct", []string{"qtengine"},
			vars{T: "gtk3"}, "gtk3", ""},
		{"none", vars{T: "gtk3"}, "none", both, vars{T: "gtk3"}, "gtk3", ""},
		{"inherited ours, none",
			vars{T: "qt5ct", T6: "qt5ct", O: "gtk3", O6: "gtk3", S: "qt5ct"}, "none", both,
			vars{T: "gtk3", T6: "gtk3"}, "gtk3", ""},
		{"inherited ours, plugin uninstalled",
			vars{T: "qtengine", T6: "qtengine", O: "gtk3", O6: "gtk3", S: "qtengine"}, "qtengine", []string{"qt5ct"},
			vars{T: "gtk3", T6: "gtk3"}, "gtk3", ""},
		{"inherited ours, changed by the user since",
			vars{T: "kde", O: "gtk3", S: "qtengine"}, "qtengine", both,
			vars{T: "qtengine", T6: "qtengine", O: "kde", O6: "", S: "qtengine"}, "kde", "qtengine"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			installed := func(id string) bool {
				for _, i := range tt.installed {
					if i == id {
						return true
					}
				}
				return false
			}
			got, res := planQtPlatformThemeEnv(tt.in, tt.choice, installed)
			if !maps.Equal(got, tt.want) {
				t.Errorf("vars = %v, want %v", got, tt.want)
			}
			if res.PlatformTheme != tt.theme || res.Applied != tt.applied {
				t.Errorf("result = %+v, want theme %q applied %q", res, tt.theme, tt.applied)
			}
		})
	}
}

func TestApplyQtPlatformThemeEnv(t *testing.T) {
	fixed := isolatePluginDirs(t)
	touch(t, filepath.Join(fixed, "platformthemes/libqt6engine-plugin.so"))
	t.Setenv(envPlatformTheme, "gtk3")
	t.Setenv(envPlatformThemeQt6, "gtk3")
	t.Cleanup(func() { qtPlatformThemeEnvRecorded = nil })

	res := ApplyQtPlatformThemeEnv("qtengine")
	if res.Applied != "qtengine" || res.PlatformTheme != "gtk3" {
		t.Fatalf("first run = %+v", res)
	}
	for _, k := range []string{envPlatformTheme, envPlatformThemeQt6} {
		if got := os.Getenv(k); got != "qtengine" {
			t.Fatalf("%s = %q", k, got)
		}
	}
	if v, ok := os.LookupEnv(envOrig); !ok || v != "gtk3" {
		t.Fatalf("marker = %q, %v", v, ok)
	}
	if got := StartupQtPlatformThemeEnv(); got != res {
		t.Fatalf("StartupQtPlatformThemeEnv() = %+v, want %+v", got, res)
	}
	st := CurrentQtPlatformThemeStatus(false)
	if len(st.Installed) != 1 || st.Installed[0] != "qtengine" || st.Applied != "qtengine" || st.PlatformTheme != "gtk3" {
		t.Fatalf("status = %+v", st)
	}

	res = ApplyQtPlatformThemeEnv("none")
	if res.Applied != "" || res.PlatformTheme != "gtk3" {
		t.Fatalf("restart with none = %+v", res)
	}
	for _, k := range []string{envPlatformTheme, envPlatformThemeQt6} {
		if got := os.Getenv(k); got != "gtk3" {
			t.Errorf("%s = %q, want gtk3", k, got)
		}
	}
	for _, k := range []string{envOrig, envOrigQt6, envSet} {
		if _, ok := os.LookupEnv(k); ok {
			t.Errorf("marker %s still set", k)
		}
	}
}
