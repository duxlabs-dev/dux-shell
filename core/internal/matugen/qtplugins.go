package matugen

import (
	"os"
	"path/filepath"
)

// qtFixedPluginDirs lists the glob patterns for distro and Nix plugin dirs.
// A var so tests can point it at temp dirs.
var qtFixedPluginDirs = func() []string {
	home := os.Getenv("HOME")
	return []string{
		"/usr/lib/qt6/plugins",
		"/usr/lib/qt/plugins",
		"/usr/lib/qt5/plugins",
		"/usr/lib64/qt6/plugins",
		"/usr/lib64/qt5/plugins",
		"/usr/lib/*-linux-gnu/qt6/plugins",
		"/usr/lib/*-linux-gnu/qt5/plugins",
		"/run/current-system/sw/lib/qt-6/plugins",
		"/run/current-system/sw/lib/qt-5.15*/plugins",
		"/etc/profiles/per-user/" + os.Getenv("USER") + "/lib/qt-6/plugins",
		"/etc/profiles/per-user/" + os.Getenv("USER") + "/lib/qt-5.15*/plugins",
		home + "/.nix-profile/lib/qt-6/plugins",
		home + "/.nix-profile/lib/qt-5.15*/plugins",
	}
}

// qtPluginSearchDirs returns the plugin dirs Qt may load from: QT_PLUGIN_PATH,
// then the user's original value that the Nix wrapper replaces, then the fixed list.
func qtPluginSearchDirs() []string {
	var dirs []string
	for _, env := range []string{"QT_PLUGIN_PATH", "DMS_ORIG_QT_PLUGIN_PATH"} {
		dirs = append(dirs, filepath.SplitList(os.Getenv(env))...)
	}
	for _, pattern := range qtFixedPluginDirs() {
		if matches, err := filepath.Glob(pattern); err == nil {
			dirs = append(dirs, matches...)
		}
	}
	return dirs
}

func qtPluginFileExists(subdir string, files ...string) bool {
	for _, dir := range qtPluginSearchDirs() {
		if dir == "" {
			continue
		}
		for _, file := range files {
			if _, err := os.Stat(filepath.Join(dir, subdir, file)); err == nil {
				return true
			}
		}
	}
	return false
}

// qtPlatformThemes lists the platform theme options DMS can set. The id is
// also the QT_QPA_PLATFORMTHEME value: qt6ct's plugin answers to both "qt6ct"
// and "qt5ct", so "qt5ct" loads qt5ct in Qt5 apps and qt6ct in Qt6 apps.
var qtPlatformThemes = []struct {
	id    string
	files []string
}{
	{"qtengine", []string{"libqt6engine-plugin.so", "libqt5engine-plugin.so"}},
	// Needs qt6ct: with qt5ct alone, Qt6 apps and the shell would load no platform theme.
	{"qt5ct", []string{"libqt6ct.so"}},
}

func IsQtPlatformTheme(id string) bool {
	for _, o := range qtPlatformThemes {
		if o.id == id {
			return true
		}
	}
	return false
}

func qtPlatformThemeInstalled(id string) bool {
	for _, o := range qtPlatformThemes {
		if o.id == id {
			return qtPluginFileExists("platformthemes", o.files...)
		}
	}
	return false
}

// InstalledQtPlatformThemes returns the option ids whose plugin is on disk, in
// table order. It only stats files, since qmake and qtpaths are usually missing.
func InstalledQtPlatformThemes() []string {
	installed := []string{}
	for _, o := range qtPlatformThemes {
		if qtPluginFileExists("platformthemes", o.files...) {
			installed = append(installed, o.id)
		}
	}
	return installed
}

func qtStylePluginInstalled(file string) bool {
	return qtPluginFileExists("styles", file)
}
