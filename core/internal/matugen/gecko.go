package matugen

import (
	"bufio"
	"bytes"
	"os"
	"path/filepath"
	"strings"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

const (
	geckoMarkerFile   = "browser-profiles"
	zenProfileCSS     = "dms-zen.css"
	zenImportLine     = `@import "dms-zen.css"; /* DMS */`
	materialFoxColors = "theme-material-blue.css"
	materialFoxBackup = "theme-material-blue.css.dms-orig"
)

type geckoBrowser struct {
	Template string
	Roots    []string
}

// Firefox-family profiles take the Material Fox color file; Zen takes a full userChrome import.
var geckoBrowsers = []geckoBrowser{
	{"firefox", []string{
		".mozilla/firefox",
		".config/mozilla/firefox",
		".var/app/org.mozilla.firefox/.mozilla/firefox",
		".var/app/org.mozilla.firefox/config/mozilla/firefox",
		".librewolf",
		".var/app/io.gitlab.librewolf-community/.librewolf",
		".floorp",
		".var/app/one.ablaze.floorp/.floorp",
		".waterfox",
		".var/app/net.waterfox.waterfox/.waterfox",
	}},
	{"zenbrowser", []string{
		".zen",
		".config/zen",
		".var/app/app.zen_browser.zen/.zen",
		".var/app/app.zen_browser.zen/config/zen",
	}},
}

func geckoProfiles(root string) []string {
	f, err := os.Open(filepath.Join(root, "profiles.ini"))
	if err != nil {
		return nil
	}
	defer f.Close()

	var profiles []string
	var path string
	relative := true
	flush := func() {
		if path == "" {
			return
		}
		if relative {
			path = filepath.Join(root, path)
		}
		if info, err := os.Stat(path); err == nil && info.IsDir() {
			profiles = append(profiles, path)
		}
		path, relative = "", true
	}
	inProfile := false
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if strings.HasPrefix(line, "[") {
			flush()
			inProfile = strings.HasPrefix(line, "[Profile")
			continue
		}
		if !inProfile {
			continue
		}
		key, value, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		switch key {
		case "Path":
			path = value
		case "IsRelative":
			relative = value != "0"
		}
	}
	flush()
	return profiles
}

// writeIfChanged never writes through a symlink: one there is the user's own setup.
func writeIfChanged(path string, data []byte) error {
	if info, err := os.Lstat(path); err == nil && info.Mode()&os.ModeSymlink != 0 {
		return nil
	}
	if cur, err := os.ReadFile(path); err == nil && bytes.Equal(cur, data) {
		return nil
	}
	// A fresh O_EXCL name: a fixed one could be a planted link, as a flatpak can write here.
	f, err := os.CreateTemp(filepath.Dir(path), ".dms-*")
	if err != nil {
		return err
	}
	_, err = f.Write(data)
	if err == nil {
		err = f.Chmod(0o644)
	}
	if cerr := f.Close(); err == nil {
		err = cerr
	}
	if err == nil {
		err = os.Rename(f.Name(), path)
	}
	if err != nil {
		os.Remove(f.Name())
	}
	return err
}

func ensureUserPrefs(profile string, prefs []string) error {
	path := filepath.Join(profile, "user.js")
	data, err := os.ReadFile(path)
	if err != nil && !os.IsNotExist(err) {
		return err
	}
	var add []string
	for _, pref := range prefs {
		// A pref the user already set either way, in either quote style, is left alone.
		if !bytes.Contains(data, []byte(`"`+pref+`"`)) && !bytes.Contains(data, []byte(`'`+pref+`'`)) {
			add = append(add, `user_pref("`+pref+`", true);`)
		}
	}
	if len(add) == 0 {
		return nil
	}
	if len(data) > 0 && !bytes.HasSuffix(data, []byte("\n")) {
		data = append(data, '\n')
	}
	data = append(data, []byte(strings.Join(add, "\n")+"\n")...)
	return writeIfChanged(path, data)
}

// The import has to precede every rule but @charset.
func addImport(css, line string) string {
	if strings.Contains(css, line) {
		return css
	}
	if strings.HasPrefix(css, "@charset") {
		head, rest, _ := strings.Cut(css, "\n")
		return head + "\n" + line + "\n" + rest
	}
	return line + "\n" + css
}

func removeImport(css, line string) string {
	return strings.Replace(css, line+"\n", "", 1)
}

func wireZenProfile(profile string, css []byte) error {
	chrome := filepath.Join(profile, "chrome")
	if err := os.MkdirAll(chrome, 0o755); err != nil {
		return err
	}
	if err := writeIfChanged(filepath.Join(chrome, zenProfileCSS), css); err != nil {
		return err
	}
	userChrome := filepath.Join(chrome, "userChrome.css")
	cur, err := os.ReadFile(userChrome)
	if err != nil && !os.IsNotExist(err) {
		return err
	}
	// The documented manual setup links userChrome.css to zen.css; nothing to add then.
	if target, err := os.Readlink(userChrome); err == nil && strings.HasSuffix(target, "/dms/zen.css") {
		return nil
	}
	if err := writeIfChanged(userChrome, []byte(addImport(string(cur), zenImportLine))); err != nil {
		return err
	}
	return ensureUserPrefs(profile, []string{"toolkit.legacyUserProfileCustomizations.stylesheets"})
}

func unwireZenProfile(profile string) error {
	chrome := filepath.Join(profile, "chrome")
	userChrome := filepath.Join(chrome, "userChrome.css")
	if cur, err := os.ReadFile(userChrome); err == nil {
		if err := writeIfChanged(userChrome, []byte(removeImport(string(cur), zenImportLine))); err != nil {
			return err
		}
	}
	if err := os.Remove(filepath.Join(chrome, zenProfileCSS)); err != nil && !os.IsNotExist(err) {
		return err
	}
	return nil
}

// Only profiles with Material Fox installed are wired: firefox.css only fills its color variables.
func wireFirefoxProfile(profile string, css []byte) error {
	colors := filepath.Join(profile, "chrome", materialFoxColors)
	info, err := os.Lstat(colors)
	if err != nil || info.Mode()&os.ModeSymlink != 0 {
		return nil
	}
	backup := filepath.Join(profile, "chrome", materialFoxBackup)
	// Copied, not moved: a failed write below must not leave the profile without the file.
	if _, err := os.Lstat(backup); os.IsNotExist(err) {
		orig, err := os.ReadFile(colors)
		if err != nil {
			return err
		}
		if err := writeIfChanged(backup, orig); err != nil {
			return err
		}
	}
	if err := writeIfChanged(colors, css); err != nil {
		return err
	}
	return ensureUserPrefs(profile, []string{
		"toolkit.legacyUserProfileCustomizations.stylesheets",
		"svg.context-properties.content.enabled",
		"userChrome.theme-material",
	})
}

func unwireFirefoxProfile(profile string) error {
	chrome := filepath.Join(profile, "chrome")
	backup := filepath.Join(chrome, materialFoxBackup)
	if info, err := os.Lstat(backup); err != nil || !info.Mode().IsRegular() {
		return nil
	}
	return os.Rename(backup, filepath.Join(chrome, materialFoxColors))
}

func syncGeckoProfiles(opts *Options) {
	marker := filepath.Join(utils.XDGStateHome(), "dms", geckoMarkerFile)
	if !opts.BrowserProfiles {
		if _, err := os.Stat(marker); err != nil {
			return
		}
		failed := false
		forEachGeckoProfile(func(tmpl, profile string) {
			unwire := unwireFirefoxProfile
			if tmpl == "zenbrowser" {
				unwire = unwireZenProfile
			}
			if err := unwire(profile); err != nil {
				log.Warnf("Browser profile %s: %v", profile, err)
				failed = true
			}
		})
		// Kept on failure so the next run tries again.
		if !failed {
			os.Remove(marker)
		}
		return
	}

	writeMarker(marker)
	sources := map[string][]byte{}
	for tmpl, name := range map[string]string{"firefox": "firefox.css", "zenbrowser": "zen.css"} {
		if opts.ShouldSkipTemplate(tmpl) {
			continue
		}
		if data, err := os.ReadFile(filepath.Join(utils.XDGConfigHome(), "dms", name)); err == nil {
			sources[tmpl] = data
		}
	}
	forEachGeckoProfile(func(tmpl, profile string) {
		css, ok := sources[tmpl]
		if !ok {
			return
		}
		wire := wireFirefoxProfile
		if tmpl == "zenbrowser" {
			wire = wireZenProfile
		}
		if err := wire(profile, css); err != nil {
			log.Warnf("Browser profile %s: %v", profile, err)
		}
	})
}

func forEachGeckoProfile(fn func(tmpl, profile string)) {
	home, err := os.UserHomeDir()
	if err != nil {
		return
	}
	for _, b := range geckoBrowsers {
		for _, root := range b.Roots {
			for _, profile := range geckoProfiles(filepath.Join(home, root)) {
				if !insideFlatpakApp(home, root, profile) {
					continue
				}
				fn(b.Template, profile)
			}
		}
	}
}

// A flatpak writes its own profiles.ini, so its profiles must stay in its app dir.
func insideFlatpakApp(home, root, profile string) bool {
	rel, ok := strings.CutPrefix(root, ".var/app/")
	if !ok {
		return true
	}
	appID, _, _ := strings.Cut(rel, "/")
	appDir, err := filepath.EvalSymlinks(filepath.Join(home, ".var/app", appID))
	if err != nil {
		return false
	}
	resolved, err := filepath.EvalSymlinks(profile)
	if err != nil {
		return false
	}
	return strings.HasPrefix(resolved, appDir+string(filepath.Separator))
}
