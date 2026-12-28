package matugen

import (
	"context"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

func TestChromiumPolicyOnlyTheOwnerClears(t *testing.T) {
	dir := t.TempDir()
	prev := chromiumBrowsers
	chromiumBrowsers = []chromiumBrowser{{"chrome", dir, []string{"google-chrome-stable"}}}
	prevHelper, prevRefresh := runPolicyHelper, refreshChromium
	t.Cleanup(func() { chromiumBrowsers, runPolicyHelper, refreshChromium = prev, prevHelper, prevRefresh })
	refreshChromium = func() {}

	var calls [][]string
	helperErr := error(nil)
	runPolicyHelper = func(_ context.Context, args ...string) error {
		calls = append(calls, args)
		return helperErr
	}

	state := t.TempDir()
	t.Setenv("XDG_STATE_HOME", state)
	marker := filepath.Join(state, "dms", chromiumMarkerFile)
	if err := os.WriteFile(filepath.Join(dir, chromiumPolicyFile), chromiumPolicyContent("112233"), 0o644); err != nil {
		t.Fatal(err)
	}

	syncChromiumPolicy(false, nil, "")
	if len(calls) != 0 {
		t.Fatalf("an account that never turned it on cleared the policy: %v", calls)
	}

	writeMarker(marker)
	helperErr = os.ErrPermission
	syncChromiumPolicy(false, nil, "")
	if _, err := os.Stat(marker); err != nil {
		t.Fatal("a failed clear dropped the marker, so it is never retried")
	}

	helperErr = nil
	syncChromiumPolicy(false, nil, "")
	if got := calls[len(calls)-1]; !slices.Equal(got, []string{"browser-policy", "clear"}) {
		t.Fatalf("helper args = %v", got)
	}
	if _, err := os.Stat(marker); !os.IsNotExist(err) {
		t.Fatal("marker left after a successful clear")
	}
}

func TestCheckRootOwnedDirRefusesUserDirs(t *testing.T) {
	if os.Geteuid() == 0 {
		t.Skip("temp dirs are root-owned when run as root")
	}
	dir := t.TempDir()
	link := filepath.Join(dir, "link")
	if err := os.Symlink("/etc", link); err != nil {
		t.Fatal(err)
	}
	for _, p := range []string{dir, link} {
		if err := checkRootOwnedDir(p); err == nil {
			t.Errorf("%s accepted for a root write", p)
		}
	}
}

func TestWriteIfChangedIgnoresPlantedTempLink(t *testing.T) {
	dir := t.TempDir()
	victim := filepath.Join(dir, "victim")
	if err := os.WriteFile(victim, []byte("keep"), 0o644); err != nil {
		t.Fatal(err)
	}
	target := filepath.Join(dir, "userChrome.css")
	for _, name := range []string{target + ".dms-tmp", target + ".tmp"} {
		if err := os.Symlink(victim, name); err != nil {
			t.Fatal(err)
		}
	}
	if err := writeIfChanged(target, []byte("new")); err != nil {
		t.Fatal(err)
	}
	if data, _ := os.ReadFile(victim); string(data) != "keep" {
		t.Fatalf("write followed a planted link: victim = %q", data)
	}
}

func TestEnsureUserPrefsKeepsSingleQuotedPref(t *testing.T) {
	profile := t.TempDir()
	const userJS = "user_pref('userChrome.theme-material', false);\n"
	if err := os.WriteFile(filepath.Join(profile, "user.js"), []byte(userJS), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := ensureUserPrefs(profile, []string{"userChrome.theme-material"}); err != nil {
		t.Fatal(err)
	}
	if data, _ := os.ReadFile(filepath.Join(profile, "user.js")); string(data) != userJS {
		t.Fatalf("user's single-quoted false was overridden:\n%s", data)
	}
}

func TestFlatpakProfilesStayInTheirAppDir(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	root := filepath.Join(home, ".var/app/app.zen_browser.zen/.zen")
	outside := filepath.Join(home, ".config/autostart")
	for _, d := range []string{filepath.Join(root, "inside"), outside} {
		if err := os.MkdirAll(d, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	ini := "[Profile0]\nPath=inside\nIsRelative=1\n\n[Profile1]\nPath=" + outside + "\nIsRelative=0\n"
	if err := os.WriteFile(filepath.Join(root, "profiles.ini"), []byte(ini), 0o644); err != nil {
		t.Fatal(err)
	}
	var seen []string
	forEachGeckoProfile(func(_, profile string) { seen = append(seen, profile) })
	if len(seen) != 1 || !strings.HasSuffix(seen[0], "/inside") {
		t.Fatalf("profiles = %v, want only the one inside the app dir", seen)
	}
}
