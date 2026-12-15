package matugen

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestAddImportOrder(t *testing.T) {
	cases := map[string]struct{ in, want string }{
		"empty":     {"", zenImportLine + "\n"},
		"namespace": {"@namespace url(x);\n", zenImportLine + "\n@namespace url(x);\n"},
		"charset":   {"@charset \"UTF-8\";\n#nav {}\n", "@charset \"UTF-8\";\n" + zenImportLine + "\n#nav {}\n"},
		"present":   {zenImportLine + "\n#nav {}\n", zenImportLine + "\n#nav {}\n"},
	}
	for name, c := range cases {
		got := addImport(c.in, zenImportLine)
		assert.Equal(t, c.want, got, name)
		if name != "present" {
			assert.Equal(t, c.in, removeImport(got, zenImportLine), name)
		}
	}
}

func TestGeckoProfilesReadsRelativeAndAbsolute(t *testing.T) {
	root := t.TempDir()
	abs := t.TempDir()
	require.NoError(t, os.MkdirAll(filepath.Join(root, "abc.default-release"), 0o755))
	ini := "[Install4F96D1932A9F858E]\nDefault=abc.default-release\n\n" +
		"[Profile0]\nName=default-release\nIsRelative=1\nPath=abc.default-release\n\n" +
		"[Profile1]\nName=other\nIsRelative=0\nPath=" + abs + "\n\n" +
		"[Profile2]\nIsRelative=1\nPath=missing\n\n[General]\nVersion=2\n"
	require.NoError(t, os.WriteFile(filepath.Join(root, "profiles.ini"), []byte(ini), 0o644))

	assert.Equal(t, []string{filepath.Join(root, "abc.default-release"), abs}, geckoProfiles(root))
}

func TestZenProfileWireAndUnwire(t *testing.T) {
	profile := t.TempDir()
	chrome := filepath.Join(profile, "chrome")
	require.NoError(t, os.MkdirAll(chrome, 0o755))
	own := "#urlbar { color: red; }\n"
	require.NoError(t, os.WriteFile(filepath.Join(chrome, "userChrome.css"), []byte(own), 0o644))
	require.NoError(t, os.WriteFile(filepath.Join(profile, "user.js"), []byte(`user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", false);`), 0o644))

	require.NoError(t, wireZenProfile(profile, []byte(":root {}\n")))
	require.NoError(t, wireZenProfile(profile, []byte(":root {}\n")))

	userChrome, _ := os.ReadFile(filepath.Join(chrome, "userChrome.css"))
	assert.Equal(t, zenImportLine+"\n"+own, string(userChrome))
	userJS, _ := os.ReadFile(filepath.Join(profile, "user.js"))
	assert.NotContains(t, string(userJS), "true", "a pref the user set is left alone")

	unwireZenProfile(profile)
	userChrome, _ = os.ReadFile(filepath.Join(chrome, "userChrome.css"))
	assert.Equal(t, own, string(userChrome))
	assert.NoFileExists(t, filepath.Join(chrome, zenProfileCSS))
}

func TestFirefoxProfileSwapsMaterialFoxColorsAndRestores(t *testing.T) {
	profile := t.TempDir()
	chrome := filepath.Join(profile, "chrome")
	require.NoError(t, os.MkdirAll(chrome, 0o755))
	colors := filepath.Join(chrome, materialFoxColors)
	require.NoError(t, os.WriteFile(colors, []byte("original"), 0o644))

	require.NoError(t, wireFirefoxProfile(profile, []byte("dms v1")))
	require.NoError(t, wireFirefoxProfile(profile, []byte("dms v2")))
	got, _ := os.ReadFile(colors)
	assert.Equal(t, "dms v2", string(got))

	unwireFirefoxProfile(profile)
	got, _ = os.ReadFile(colors)
	assert.Equal(t, "original", string(got))

	bare := t.TempDir()
	require.NoError(t, wireFirefoxProfile(bare, []byte("dms")))
	assert.NoDirExists(t, filepath.Join(bare, "chrome"), "profiles without Material Fox are left alone")
}
