package coredump

import (
	"encoding/xml"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

// Programs that ship no AppStream metadata.
var knownIssueURLs = map[string]string{
	"dms":          "https://github.com/duxlabs-dev/dux-shell/issues",
	"niri":         "https://github.com/niri-wm/niri/issues",
	"Hyprland":     "https://github.com/hyprwm/Hyprland/issues",
	"sway":         "https://github.com/swaywm/sway/issues",
	"river":        "https://codeberg.org/river/river/issues",
	"wayfire":      "https://github.com/WayfireWM/wayfire/issues",
	"labwc":        "https://github.com/labwc/labwc/issues",
	"mango":        "https://github.com/mangowm/mango/issues",
	"miracle-wm":   "https://github.com/miracle-wm-org/miracle-wm/issues",
	"scroll":       "https://github.com/dawsers/scroll/issues",
	"umbriel":      "https://github.com/noctalia-dev/umbriel/issues",
	"kwin_wayland": "https://bugs.kde.org/enter_bug.cgi?product=kwin",
}

type metainfo struct {
	ID          string   `xml:"id"`
	Launchables []string `xml:"launchable"`
	Binaries    []string `xml:"provides>binary"`
	URLs        []struct {
		Type string `xml:"type,attr"`
		URL  string `xml:",chardata"`
	} `xml:"url"`
}

func (m metainfo) describes(program, desktopID string) bool {
	if slices.ContainsFunc(m.Binaries, func(b string) bool { return strings.TrimSpace(b) == program }) {
		return true
	}
	if desktopID == "" {
		return false
	}
	return slices.ContainsFunc(append(m.Launchables, m.ID), func(id string) bool {
		return strings.TrimSuffix(strings.TrimSpace(id), ".desktop") == desktopID
	})
}

func (m metainfo) issueURL() string {
	for _, u := range m.URLs {
		if u.Type != "bugtracker" {
			continue
		}
		link := strings.TrimSpace(u.URL)
		if parsed, err := url.Parse(link); err == nil && (parsed.Scheme == "https" || parsed.Scheme == "http") {
			return link
		}
	}
	return ""
}

func dataDirs() []string {
	dirs := os.Getenv("XDG_DATA_DIRS")
	if dirs == "" {
		dirs = "/usr/local/share:/usr/share"
	}
	return append([]string{utils.XDGDataHome()}, filepath.SplitList(dirs)...)
}

// findIssueURL returns an empty string when the program names no issue tracker.
func findIssueURL(dirs []string, program, desktopID string) string {
	if known := knownIssueURLs[program]; known != "" {
		return known
	}
	desktopID = strings.TrimSuffix(desktopID, ".desktop")
	for _, dir := range dirs {
		for _, pattern := range []string{"metainfo/*.xml", "appdata/*.xml"} {
			files, _ := filepath.Glob(filepath.Join(dir, pattern))
			for _, path := range files {
				data, err := os.ReadFile(path)
				if err != nil {
					continue
				}
				var info metainfo
				if xml.Unmarshal(data, &info) != nil || !info.describes(program, desktopID) {
					continue
				}
				if link := info.issueURL(); link != "" {
					return link
				}
			}
		}
	}
	return ""
}
