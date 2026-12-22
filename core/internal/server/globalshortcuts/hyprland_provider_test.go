package globalshortcuts

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/duxlabs-dev/dux-shell/core/internal/keybinds/providers"
)

func TestApplyHyprlandBinds(t *testing.T) {
	const seed = `hl.bind("SUPER + T", hl.dsp.exec_cmd("kitty"))
hl.bind("CTRL + ALT + M", hl.dsp.global("org.test.alpha:old"))
hl.bind("CTRL + ALT + N", hl.dsp.global("org.test.beta:keep"))
hl.bind("SUPER + F9", hl.dsp.global("org.test.alpha:other"))
`
	tests := []struct {
		name       string
		app        App
		want       []string
		wantAbsent []string
	}{
		{
			name: "replaces the app's old binds only",
			app: App{ID: "org.test.alpha", Shortcuts: []Shortcut{
				{ID: "mute", Description: "Mute", Triggers: []string{"Ctrl+Alt+k"}},
			}},
			want:       []string{`"SUPER + T"`, `"CTRL + ALT + N"`, `hl.dsp.global("org.test.beta:keep")`, `"CTRL + ALT + K"`, `hl.dsp.global("org.test.alpha:mute")`},
			wantAbsent: []string{`alpha:old`, `alpha:other`, `"CTRL + ALT + M"`},
		},
		{
			name:       "no triggers or no shortcuts drops the app's binds",
			app:        App{ID: "org.test.alpha", Shortcuts: []Shortcut{{ID: "mute", Triggers: []string{}}}},
			want:       []string{`"SUPER + T"`, `hl.dsp.global("org.test.beta:keep")`},
			wantAbsent: []string{`org.test.alpha`},
		},
		{
			name: "a key taken from another app moves to the new one",
			app: App{ID: "org.test.alpha", Shortcuts: []Shortcut{
				{ID: "mute", Triggers: []string{"Ctrl+Alt+n"}},
			}},
			want:       []string{`hl.dsp.global("org.test.alpha:mute")`},
			wantAbsent: []string{`beta:keep`},
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			dir := t.TempDir()
			if err := os.WriteFile(filepath.Join(dir, "hyprland.lua"), nil, 0o644); err != nil {
				t.Fatal(err)
			}
			if err := os.MkdirAll(filepath.Join(dir, "dms"), 0o755); err != nil {
				t.Fatal(err)
			}
			path := filepath.Join(dir, "dms", "binds-user.lua")
			if err := os.WriteFile(path, []byte(seed), 0o644); err != nil {
				t.Fatal(err)
			}

			if err := applyHyprlandBinds(providers.NewHyprlandProvider(dir), tt.app); err != nil {
				t.Fatal(err)
			}

			data, err := os.ReadFile(path)
			if err != nil {
				t.Fatal(err)
			}
			got := string(data)
			for _, want := range tt.want {
				if !strings.Contains(got, want) {
					t.Errorf("missing %s in:\n%s", want, got)
				}
			}
			for _, absent := range tt.wantAbsent {
				if strings.Contains(got, absent) {
					t.Errorf("unexpected %s in:\n%s", absent, got)
				}
			}
		})
	}
}

func TestMatchRequest(t *testing.T) {
	entries := []hyprlandListEntry{
		{Name: "org.test.alpha:mute", Description: "Mute"},
		{Name: "org.test.alpha:talk", Description: "Talk"},
		{Name: "org.test.beta:mute"},
		{Name: "quickshell:mute"},
		{Name: "org.test.bad\u200b:mute"},
	}
	shortcuts := map[string]Shortcut{
		"mute": {ID: "mute", Triggers: []string{"Ctrl+Alt+m"}},
		"talk": {ID: "talk"},
	}

	named := matchRequest(entries, &hyprlandRequest{appID: "org.test.beta", shortcuts: shortcuts})
	if len(named) != 1 || len(named["org.test.beta"]) != 1 {
		t.Fatalf("a request with a known app only matches that app, got %v", named)
	}

	unknown := matchRequest(entries, &hyprlandRequest{shortcuts: shortcuts})
	if len(unknown) != 2 || len(unknown["org.test.alpha"]) != 2 || unknown["org.test.alpha"][0].Description != "Mute" {
		t.Fatalf("want alpha (2) and beta, no shell or unprintable app, got %v", unknown)
	}

	saved := []App{{ID: "org.test.beta", Shortcuts: []Shortcut{{ID: "mute"}}}}
	if left := unsavedApps(unknown, saved); len(left) != 1 || left["org.test.alpha"] == nil {
		t.Fatalf("an app the store holds is not asked again, got %v", left)
	}
}

func TestTriggerFromAccelerator(t *testing.T) {
	tests := map[string]string{
		"<Control>m": "Ctrl+m",
		"CTRL+ALT+m": "Ctrl+Alt+m",
		"<Logo>m":    "Super+m",
		"LOGO+k":     "Super+k",
		"NUM+m":      "m",
	}
	for accelerator, want := range tests {
		if got := triggerFromAccelerator(accelerator); got != want {
			t.Errorf("%q: got %q, want %q", accelerator, got, want)
		}
	}
}
