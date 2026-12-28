package themes

import (
	"encoding/json"
	"reflect"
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

func TestInstallAndUpdateKeepUnknownKeys(t *testing.T) {
	fs := afero.NewMemMapFs()
	source := `{"id":"kanagawa","name":"Kanagawa","futureKey":1,
		"dark":{"primary":"#7e9cd8","matugen_type":"scheme-fidelity","accents":{"red":"#c34043"},"containerTint":0,"terminalColors":["#090618"]},
		"variants":{"type":"multi","flavors":[{"id":"wave","dark":{"terminalColors":["#16161d"]}}],
			"accents":[{"id":"blue","wave":{"tertiary":"#98bb6c"}}]}}`
	if err := afero.WriteFile(fs, "/registry/themes/kana/theme.json", []byte(source), 0o644); err != nil {
		t.Fatal(err)
	}
	loaded, err := (&Registry{fs: fs}).loadThemesFrom("/registry")
	if err != nil || len(loaded) != 1 {
		t.Fatalf("loaded %d themes, err %v", len(loaded), err)
	}

	var want map[string]any
	if err := json.Unmarshal([]byte(source), &want); err != nil {
		t.Fatal(err)
	}
	want["sourceDir"] = "kana"

	m := &Manager{fs: fs, themesDir: "/themes"}
	for name, write := range map[string]func() error{
		"install": func() error { return m.Install(loaded[0], "/registry/themes/kana") },
		"update":  func() error { return m.Update(loaded[0]) },
	} {
		if name == "update" {
			if err := afero.WriteFile(fs, "/themes/kanagawa/theme.json", []byte("{}"), 0o644); err != nil {
				t.Fatal(err)
			}
		} else if err := fs.RemoveAll("/themes/kanagawa"); err != nil {
			t.Fatal(err)
		}
		if err := write(); err != nil {
			t.Fatal(name, err)
		}
		data, err := afero.ReadFile(fs, "/themes/kanagawa/theme.json")
		if err != nil {
			t.Fatal(err)
		}
		var got map[string]any
		if err := json.Unmarshal(data, &got); err != nil {
			t.Fatal(err)
		}
		if !reflect.DeepEqual(got, want) {
			t.Errorf("%s wrote %v, want %v", name, got, want)
		}
	}
}
