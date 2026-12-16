package themes

import (
	"testing"

	"github.com/spf13/afero"
)

func TestManagerRejectsUnsafeThemeIDs(t *testing.T) {
	for _, id := range []string{"", ".", "..", "../..", "../../..", "a/b", `a\b`} {
		t.Run(id, func(t *testing.T) {
			fs := afero.NewMemMapFs()
			m := &Manager{fs: fs, themesDir: "/home/u/.config/dms/themes"}
			keep := "/home/u/.config/dms/settings.json"
			if err := afero.WriteFile(fs, keep, []byte("{}"), 0o644); err != nil {
				t.Fatal(err)
			}

			if err := m.UninstallByID(id); err == nil {
				t.Fatal("UninstallByID accepted an unsafe id")
			}
			if err := m.Install(Theme{ID: id, Name: "evil"}, "/registry/themes/evil"); err == nil {
				t.Fatal("Install accepted an unsafe id")
			}
			if exists, _ := afero.Exists(fs, keep); !exists {
				t.Fatal("an unsafe theme id removed files outside the themes dir")
			}
			if exists, _ := afero.Exists(fs, "/home/u/.config/theme.json"); exists {
				t.Fatal("an unsafe theme id wrote outside the themes dir")
			}
		})
	}
}
