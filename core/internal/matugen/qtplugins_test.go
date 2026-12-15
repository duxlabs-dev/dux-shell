package matugen

import (
	"encoding/binary"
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

// styleMetadata builds the CBOR a Qt style plugin embeds, as the plugin
// metadata of Qt 6 lays it out (the Keys list holds one style).
func styleMetadata(iid, style string) []byte {
	out := append([]byte{0xbf, 0x02, 0x78, byte(len(iid))}, iid...)
	out = append(out, 0x03, 0x6b)
	out = append(out, "StylePlugin"...)
	out = append(out, 0x04, 0xa1, 0x64)
	out = append(out, "Keys"...)
	out = append(out, 0x81, 0x60+byte(len(style)))
	out = append(out, style...)
	return append(out, 0xff)
}

func TestQtStyleKeys(t *testing.T) {
	const styleIID = "org.qt-project.Qt.QStyleFactoryInterface"
	desc := func(major byte, style string) []byte {
		return append([]byte{1, major, 12, 3}, styleMetadata(styleIID, style)...)
	}
	note := func(desc []byte) []byte {
		out := []byte{12, 0, 0, 0, byte(len(desc)), 0, 0, 0, 1, 0, 0x51, 0x74}
		out = append(out, "qt-project!\x00"...)
		out = append(out, desc...)
		for len(out)%4 != 0 {
			out = append(out, 0)
		}
		return out
	}
	section := func(desc []byte) []byte { return append([]byte("QTMETADATA !"), desc...) }

	tests := []struct {
		name    string
		section string
		data    []byte
		want    []string
	}{
		{"qt6 note", ".note.qt.metadata", note(desc(6, "Breeze")), []string{"Breeze"}},
		{"qt6 section", ".qtmetadata", section(desc(6, "Union")), []string{"Union"}},
		{"qt5 plugin", ".qtmetadata", section(desc(5, "qtengine")), nil},
		{"not a style plugin", ".qtmetadata", section(append([]byte{1, 6, 12, 3}, styleMetadata("org.qt-project.Qt.QPlatformThemePlugin", "x")...)), nil},
		{"truncated note", ".note.qt.metadata", note(desc(6, "Breeze"))[:20], nil},
		{"garbage", ".qtmetadata", append(section(nil), 1, 6, 12, 3, 0xff, 0xff), nil},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := qtStyleKeys(tt.section, tt.data, binary.LittleEndian); !slices.Equal(got, tt.want) {
				t.Fatalf("qtStyleKeys() = %v, want %v", got, tt.want)
			}
		})
	}
}
