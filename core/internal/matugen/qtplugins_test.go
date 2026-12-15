package matugen

import (
	"os"
	"path/filepath"
	"slices"
	"testing"
)

func touch(t *testing.T, path string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, nil, 0o644); err != nil {
		t.Fatal(err)
	}
}

// isolatePluginDirs replaces the fixed search dirs with one empty temp dir.
func isolatePluginDirs(t *testing.T) string {
	t.Helper()
	fixed := t.TempDir()
	orig := qtFixedPluginDirs
	qtFixedPluginDirs = func() []string { return []string{fixed, ""} }
	t.Cleanup(func() { qtFixedPluginDirs = orig })
	t.Setenv("QT_PLUGIN_PATH", "")
	t.Setenv("DMS_ORIG_QT_PLUGIN_PATH", "")
	return fixed
}

func TestInstalledQtPlatformThemes(t *testing.T) {
	const qt5engine = "platformthemes/libqt5engine-plugin.so"
	tests := []struct {
		name  string
		files []string
		want  []string
	}{
		{"nothing", nil, []string{}},
		{"qt6ct", []string{"platformthemes/libqt6ct.so"}, []string{"qt5ct"}},
		{"qt5ct alone", []string{"platformthemes/libqt5ct.so"}, []string{}},
		{"qtengine and qt6ct", []string{qt5engine, "platformthemes/libqt6ct.so"}, []string{"qtengine", "qt5ct"}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			fixed := isolatePluginDirs(t)
			for _, f := range tt.files {
				touch(t, filepath.Join(fixed, f))
			}
			if got := InstalledQtPlatformThemes(); !slices.Equal(got, tt.want) {
				t.Fatalf("InstalledQtPlatformThemes() = %v, want %v", got, tt.want)
			}
		})
	}
}
