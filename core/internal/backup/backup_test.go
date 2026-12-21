package backup

import (
	"archive/tar"
	"compress/gzip"
	"os"
	"path/filepath"
	"testing"
)

type archiveEntry struct {
	name     string
	linkname string
	content  string
}

func writeArchiveEntries(t *testing.T, path string, entries []archiveEntry) {
	t.Helper()
	f, err := os.Create(path)
	if err != nil {
		t.Fatal(err)
	}
	gz := gzip.NewWriter(f)
	tw := tar.NewWriter(gz)
	for _, e := range entries {
		header := &tar.Header{Name: e.name, Mode: 0o644, Typeflag: tar.TypeReg, Size: int64(len(e.content))}
		if e.linkname != "" {
			header = &tar.Header{Name: e.name, Mode: 0o777, Typeflag: tar.TypeSymlink, Linkname: e.linkname}
		}
		if err := tw.WriteHeader(header); err != nil {
			t.Fatal(err)
		}
		if _, err := tw.Write([]byte(e.content)); err != nil {
			t.Fatal(err)
		}
	}
	for _, c := range []interface{ Close() error }{tw, gz, f} {
		if err := c.Close(); err != nil {
			t.Fatal(err)
		}
	}
}

func setupConfigHome(t *testing.T) string {
	t.Helper()
	home := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(home, ".config"))
	writeFile(t, filepath.Join(home, ".config", "dms", "settings.json"), `{"configVersion":17}`)
	return home
}

func TestRestoreRoundTrip(t *testing.T) {
	home := setupConfigHome(t)
	configDir := filepath.Join(home, ".config", "dms")
	writeFile(t, filepath.Join(configDir, "plugins", "a.json"), "a")
	if err := os.Symlink("plugins/a.json", filepath.Join(configDir, "link.json")); err != nil {
		t.Fatal(err)
	}

	archive := filepath.Join(home, "backup.tar.gz")
	if err := Create(archive); err != nil {
		t.Fatal(err)
	}
	writeFile(t, filepath.Join(configDir, "settings.json"), `{"configVersion":42}`)

	if _, err := Restore(archive); err != nil {
		t.Fatal(err)
	}
	if got := readFile(t, filepath.Join(configDir, "settings.json")); got != `{"configVersion":17}` {
		t.Fatalf("settings.json = %q", got)
	}
	if got := readFile(t, filepath.Join(configDir, "link.json")); got != "a" {
		t.Fatalf("link.json = %q", got)
	}
}

func TestRestoreRejectsEscapingSymlink(t *testing.T) {
	for _, linkname := range []string{"ABS", "..", "../autostart", "sub/../../autostart"} {
		t.Run(linkname, func(t *testing.T) {
			home := setupConfigHome(t)
			configHome := filepath.Join(home, ".config")
			if linkname == "ABS" {
				linkname = configHome
			}

			archive := filepath.Join(home, "evil.tar.gz")
			writeArchiveEntries(t, archive, []archiveEntry{
				{name: "dms/settings.json", content: "{}"},
				{name: "dms/x", linkname: linkname},
				{name: "dms/x/autostart/evil.desktop", content: "[Desktop Entry]\n"},
			})

			if _, err := Restore(archive); err == nil {
				t.Fatal("Restore accepted a symlink pointing outside the config dir")
			}
			if _, err := os.Lstat(filepath.Join(configHome, "dms", "x")); err == nil {
				t.Fatal("the escaping symlink was created")
			}
			if got := readFile(t, filepath.Join(configHome, "dms", "settings.json")); got != `{"configVersion":17}` {
				t.Fatalf("existing config was not kept, settings.json = %q", got)
			}
		})
	}
}
