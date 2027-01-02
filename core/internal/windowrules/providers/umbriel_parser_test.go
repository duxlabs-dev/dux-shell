package providers

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/duxlabs-dev/dux-shell/core/internal/windowrules"
)

func writeUmbrielFile(t *testing.T, path, content string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestParseUmbrielWindowRulesIncludesPlacementAndMatchFields(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), `[include.optional]
files = ["dms/windowrules.toml", "extra.toml"]
`)
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), `# @id=dms-floating-windows @name=DMS Floating Windows
[[window_rule]]
match.app_id = "^(dev\\.duxlabs\\.shell|com\\.danklinux\\.dms)$"
default_floating = true
`)
	writeUmbrielFile(t, filepath.Join(dir, "extra.toml"), `[[window_rule]]
match.app_id = "^firefox$"
match.title = "^(Picture-in-Picture|Picture in picture)$"
default_floating = true
default_maximize = false
default_position = { x = 20, y = 20, anchor = "bottom_right" }
blur = true
`)

	result, err := ParseUmbrielWindowRules(dir)
	if err != nil {
		t.Fatal(err)
	}
	if !result.DMSRulesIncluded {
		t.Fatal("DMS rules should be detected as included")
	}
	if len(result.Rules) != 2 {
		t.Fatalf("got %d rules, want 2: %+v", len(result.Rules), result.Rules)
	}
	dms := result.Rules[0]
	if dms.ID != "dms-floating-windows" || dms.Source != "dms/windowrules.toml" {
		t.Errorf("DMS rule identity = %q from %q", dms.ID, dms.Source)
	}
	converted := ConvertUmbrielRulesToWindowRules(result.Rules)
	if converted[0].MatchCriteria.AppID != `^(dev\.duxlabs\.shell|com\.danklinux\.dms)$` {
		t.Errorf("app id = %q", converted[0].MatchCriteria.AppID)
	}
	if converted[0].Actions.OpenFloating == nil || !*converted[0].Actions.OpenFloating {
		t.Error("floating rule did not set openFloating")
	}
	external := converted[1]
	if external.Source != "extra.toml" || external.MatchCriteria.AppID != "^firefox$" {
		t.Errorf("external rule = %+v", external)
	}
	if external.Actions.OpenMaximized == nil || *external.Actions.OpenMaximized {
		t.Error("default_maximize = false was not preserved")
	}
	if external.Actions.DefaultFloatingX == nil || *external.Actions.DefaultFloatingX != 20 || external.Actions.DefaultFloatingRelativeTo != "bottom-right" {
		t.Errorf("position = %+v", external.Actions)
	}
	if external.Actions.BackgroundBlur == nil || !*external.Actions.BackgroundBlur {
		t.Error("blur = true was not mapped")
	}
}

func TestUmbrielWindowRuleWritesFloatingRuleAndPreservesUnmodeledFields(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), `# @id=existing @name=Existing
[[window_rule]]
match.app_id = "^app$"
default_floating = true
default_floating_size_px = { width = 800, height = 600 }
border_width = 0
`)
	provider := NewUmbrielWritableProvider(dir)
	if err := provider.SetRule(windowrules.WindowRule{
		ID:      "dms-floating-windows",
		Name:    "DMS Floating Windows",
		Enabled: true,
		MatchCriteria: windowrules.MatchCriteria{
			AppID: `^(dev\.duxlabs\.shell|com\.danklinux\.dms)$`,
		},
		Actions: windowrules.Actions{
			OpenFloating: boolPtr(true),
		},
	}); err != nil {
		t.Fatal(err)
	}
	existing, err := provider.LoadDMSRules()
	if err != nil {
		t.Fatal(err)
	}
	if len(existing) != 2 {
		t.Fatalf("existing rules = %d, want 2", len(existing))
	}
	// LoadDMSRules on the same provider populated raw fields; update the old rule
	// through SetRule to verify unmodeled fields survive.
	if err := provider.SetRule(windowrules.WindowRule{
		ID:            "existing",
		Name:          "Renamed",
		Enabled:       true,
		MatchCriteria: windowrules.MatchCriteria{AppID: "^app$"},
		Actions:       windowrules.Actions{OpenFloating: boolPtr(false)},
	}); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
	if err != nil {
		t.Fatal(err)
	}
	content := string(data)
	for _, want := range []string{
		`# @id=existing @name=Renamed`,
		`default_floating = false`,
		`default_floating_size_px.width = 800`,
		`border_width = 0`,
		`# @id=dms-floating-windows @name=DMS Floating Windows`,
		`default_floating = true`,
		`match.app_id = "^(dev\\.duxlabs\\.shell|com\\.danklinux\\.dms)$"`,
	} {
		if !strings.Contains(content, want) {
			t.Errorf("written rules missing %q:\n%s", want, content)
		}
	}
	parsed, err := ParseUmbrielWindowRules(dir)
	if err != nil {
		t.Fatal(err)
	}
	if len(parsed.Rules) != 2 {
		t.Fatalf("parsed rules = %d, want 2", len(parsed.Rules))
	}
	converted := ConvertUmbrielRulesToWindowRules(parsed.Rules)
	if converted[0].ID != "existing" || converted[0].Name != "Renamed" {
		t.Errorf("metadata roundtrip failed: %+v", converted[0])
	}
	if converted[0].Actions.OpenFloating == nil || *converted[0].Actions.OpenFloating {
		t.Error("default_floating = false did not roundtrip")
	}
	if converted[0].Actions.SizeWidth != "fixed 800" {
		t.Errorf("floating size did not roundtrip: %+v", converted[0].Actions)
	}
}

func boolPtr(v bool) *bool { return &v }

func TestUmbrielWindowRuleClearsFloatingSize(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), `# @id=existing @name=Existing
[[window_rule]]
match.app_id = "^app$"
default_floating_size_px = { width = 800, height = 600 }
`)
	if err := NewUmbrielWritableProvider(dir).SetRule(windowrules.WindowRule{
		ID:            "existing",
		MatchCriteria: windowrules.MatchCriteria{AppID: "^app$"},
		RawFields:     map[string]any{"match.app_id": "^app$"},
	}); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(data), "default_floating_size") {
		t.Errorf("cleared size was kept:\n%s", data)
	}
}

func TestUmbrielWindowRuleWriterQuotesBraceStrings(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), `# @id=r1 @name=Braces
[[window_rule]]
match.title = "{foo}"
title_bar_font = "{bar}"
`)
	previous := validateUmbrielWindowRulesFile
	validateUmbrielWindowRulesFile = func(string) error { return nil }
	defer func() { validateUmbrielWindowRulesFile = previous }()

	provider := NewUmbrielWritableProvider(dir)
	rules, err := provider.LoadDMSRules()
	if err != nil {
		t.Fatal(err)
	}
	if len(rules) != 1 {
		t.Fatalf("loaded %d rules", len(rules))
	}
	rules[0].Name = "Renamed"
	if err := provider.SetRule(rules[0]); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
	if err != nil {
		t.Fatal(err)
	}
	content := string(data)
	for _, want := range []string{`match.title = "{foo}"`, `title_bar_font = "{bar}"`} {
		if !strings.Contains(content, want) {
			t.Errorf("written rule missing %q:\n%s", want, content)
		}
	}
	if parsed := parseUmbrielRules(content); len(parsed) != 1 || parsed[0].Fields["title_bar_font"] != "{bar}" {
		t.Errorf("brace string did not roundtrip: %+v", parsed)
	}
	if got := formatUmbrielValue("{foo}"); got != `"{foo}"` {
		t.Errorf("formatUmbrielValue({foo}) = %q", got)
	}
}

func TestUmbrielWindowRuleWriterEscapesControlCharacters(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), `# @id=r1 @name=Control
[[window_rule]]
match.app_id = "^app$"
title_bar_font = "a\u0001b"
`)
	previous := validateUmbrielWindowRulesFile
	validateUmbrielWindowRulesFile = func(string) error { return nil }
	defer func() { validateUmbrielWindowRulesFile = previous }()

	provider := NewUmbrielWritableProvider(dir)
	rules, err := provider.LoadDMSRules()
	if err != nil {
		t.Fatal(err)
	}
	rules[0].Name = "Renamed"
	if err := provider.SetRule(rules[0]); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
	if err != nil {
		t.Fatal(err)
	}
	content := string(data)
	if !strings.Contains(content, `title_bar_font = "a\u0001b"`) {
		t.Errorf("control character not escaped for TOML:\n%s", content)
	}
	if strings.Contains(content, `\x01`) {
		t.Errorf("Go \\x escape leaked into TOML:\n%s", content)
	}
	if parsed := parseUmbrielRules(content); len(parsed) != 1 || parsed[0].Fields["title_bar_font"] != "a\x01b" {
		t.Errorf("control character did not roundtrip: %+v", parsed)
	}
}

func TestUmbrielWindowRuleWriterLeavesOldFileWhenValidationFails(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
	original := "# @id=r1 @name=Old\n[[window_rule]]\nmatch.app_id = \"^app$\"\n"
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), original)

	previous := validateUmbrielWindowRulesFile
	validateUmbrielWindowRulesFile = func(string) error { return os.ErrInvalid }
	defer func() { validateUmbrielWindowRulesFile = previous }()

	provider := NewUmbrielWritableProvider(dir)
	err := provider.SetRule(windowrules.WindowRule{
		ID:            "r1",
		Name:          "New",
		Enabled:       true,
		MatchCriteria: windowrules.MatchCriteria{AppID: "^app$"},
	})
	if err == nil {
		t.Fatal("SetRule succeeded despite validation failure")
	}
	data, readErr := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
	if readErr != nil {
		t.Fatal(readErr)
	}
	if string(data) != original {
		t.Errorf("rules file changed on validation failure:\n%s", data)
	}
	entries, readDirErr := os.ReadDir(filepath.Join(dir, "dms"))
	if readDirErr != nil {
		t.Fatal(readDirErr)
	}
	if len(entries) != 1 || entries[0].Name() != "windowrules.toml" {
		t.Errorf("leftover temp files after validation failure: %v", entries)
	}
}

func TestUmbrielWindowRuleWriterPreservesSymlink(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	target := filepath.Join(xdg, "dotfiles", "windowrules.toml")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
	writeUmbrielFile(t, target, "# @id=r1 @name=Old\n[[window_rule]]\nmatch.app_id = \"^app$\"\n")
	if err := os.MkdirAll(filepath.Join(dir, "dms"), 0o755); err != nil {
		t.Fatal(err)
	}
	link := filepath.Join(dir, "dms", "windowrules.toml")
	if err := os.Symlink(target, link); err != nil {
		t.Fatal(err)
	}

	provider := NewUmbrielWritableProvider(dir)
	if err := provider.SetRule(windowrules.WindowRule{
		ID:            "r1",
		Name:          "Updated",
		Enabled:       true,
		MatchCriteria: windowrules.MatchCriteria{AppID: "^app$"},
	}); err != nil {
		t.Fatal(err)
	}
	info, err := os.Lstat(link)
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode()&os.ModeSymlink == 0 {
		t.Fatal("rules symlink was replaced by a regular file")
	}
	data, err := os.ReadFile(target)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(data), "@name=Updated") {
		t.Errorf("symlink target not updated:\n%s", data)
	}
}

func TestUmbrielWindowRuleFloatingSizePxPrecedenceAndRoundtrip(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), `# @id=r1 @name=Sizes
[[window_rule]]
match.app_id = "^app$"
default_floating_size = { width = 0.5, height = 0.6 }
default_floating_size_px = { width = 800, height = 600 }
`)
	provider := NewUmbrielWritableProvider(dir)
	rules, err := provider.LoadDMSRules()
	if err != nil {
		t.Fatal(err)
	}
	if rules[0].Actions.SizeWidth != "fixed 800" || rules[0].Actions.SizeHeight != "fixed 600" {
		t.Fatalf("px size did not take precedence: %+v", rules[0].Actions)
	}
	rules[0].Name = "Renamed"
	if err := provider.SetRule(rules[0]); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
	if err != nil {
		t.Fatal(err)
	}
	content := string(data)
	for _, want := range []string{
		"default_floating_size.width = 0.5",
		"default_floating_size.height = 0.6",
		"default_floating_size_px.width = 800",
		"default_floating_size_px.height = 600",
	} {
		if !strings.Contains(content, want) {
			t.Errorf("unchanged size did not preserve %q:\n%s", want, content)
		}
	}

	rules[0].Actions.SizeWidth = "proportion 0.4"
	rules[0].Actions.SizeHeight = "proportion 0.4"
	if err := provider.SetRule(rules[0]); err != nil {
		t.Fatal(err)
	}
	data, err = os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
	if err != nil {
		t.Fatal(err)
	}
	content = string(data)
	if !strings.Contains(content, "default_floating_size.width = 0.4") || !strings.Contains(content, "default_floating_size.height = 0.4") {
		t.Errorf("fractional edit not written:\n%s", content)
	}
	if strings.Contains(content, "default_floating_size_px") {
		t.Errorf("stale px size left after fractional edit:\n%s", content)
	}
}

func TestUmbrielDefaultScrollingExtentWholeProportionRoundtrip(t *testing.T) {
	for _, tc := range []struct {
		name string
		raw  string
	}{
		{"float literal", `default_scrolling_extent = 1.0`},
		{"integer value", `default_scrolling_extent = 1`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			xdg := t.TempDir()
			t.Setenv("XDG_CONFIG_HOME", xdg)
			dir := filepath.Join(xdg, "umbriel")
			writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
			writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), "# @id=r1 @name=Whole\n[[window_rule]]\nmatch.app_id = \"^app$\"\n"+tc.raw+"\n")
			stubUmbrielValidator(t, func(string) error { return nil })

			provider := NewUmbrielWritableProvider(dir)
			rules, err := provider.LoadDMSRules()
			if err != nil {
				t.Fatal(err)
			}
			if len(rules) != 1 || rules[0].Actions.DefaultColumnWidth != "proportion 1" {
				t.Fatalf("whole proportion did not load: %+v", rules)
			}
			rules[0].Name = "Renamed"
			if err := provider.SetRule(rules[0]); err != nil {
				t.Fatal(err)
			}
			data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
			if err != nil {
				t.Fatal(err)
			}
			if !strings.Contains(string(data), "default_scrolling_extent = 1.0") {
				t.Errorf("whole proportion was not written as a TOML float:\n%s", data)
			}
			reloaded, err := provider.LoadDMSRules()
			if err != nil {
				t.Fatal(err)
			}
			if len(reloaded) != 1 || reloaded[0].Name != "Renamed" || reloaded[0].Actions.DefaultColumnWidth != "proportion 1" {
				t.Errorf("whole proportion did not survive rewrite: %+v", reloaded)
			}
		})
	}
}

func TestUmbrielWindowRuleWorkspacePreservesType(t *testing.T) {
	for _, tc := range []struct {
		name      string
		raw       string
		workspace string
		want      string
	}{
		{"named numeric workspace", `default_workspace = "2"`, "", `default_workspace = "2"`},
		{"positional workspace", `default_workspace = 2`, "", `default_workspace = 2`},
		{"named workspace edited to number", `default_workspace = "chat"`, "2", `default_workspace = 2`},
		{"positional workspace edited to name", `default_workspace = 2`, "chat", `default_workspace = "chat"`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			xdg := t.TempDir()
			t.Setenv("XDG_CONFIG_HOME", xdg)
			dir := filepath.Join(xdg, "umbriel")
			writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
			writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), "# @id=r1 @name=Workspace\n[[window_rule]]\nmatch.app_id = \"^app$\"\n"+tc.raw+"\n")
			provider := NewUmbrielWritableProvider(dir)
			rules, err := provider.LoadDMSRules()
			if err != nil {
				t.Fatal(err)
			}
			rules[0].Name = "Renamed"
			if tc.workspace != "" {
				rules[0].Actions.OpenOnWorkspace = tc.workspace
			}
			if err := provider.SetRule(rules[0]); err != nil {
				t.Fatal(err)
			}
			data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
			if err != nil {
				t.Fatal(err)
			}
			if !strings.Contains(string(data), tc.want) {
				t.Errorf("workspace type changed; want %q in:\n%s", tc.want, data)
			}
			if tc.workspace != "" {
				reloaded, err := provider.LoadDMSRules()
				if err != nil {
					t.Fatal(err)
				}
				if len(reloaded) != 1 || reloaded[0].Actions.OpenOnWorkspace != tc.workspace {
					t.Errorf("workspace did not reload as %q: %+v", tc.workspace, reloaded)
				}
			}
		})
	}
}

func TestUmbrielWindowRulePreservesBlockCaptureFalse(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), `# @id=r1 @name=False
[[window_rule]]
match.app_id = "^app$"
block_capture = false
`)
	provider := NewUmbrielWritableProvider(dir)
	rules, err := provider.LoadDMSRules()
	if err != nil {
		t.Fatal(err)
	}
	if rules[0].Actions.BlockOutFrom != "" {
		t.Fatalf("block_capture=false mapped as blocking: %+v", rules[0].Actions)
	}
	rules[0].Name = "Renamed"
	if err := provider.SetRule(rules[0]); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(data), "block_capture = false") {
		t.Errorf("block_capture=false was dropped:\n%s", data)
	}
}

func TestUmbrielWindowRulePreservesBlockCaptureTrue(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), `# @id=r1 @name=True
[[window_rule]]
match.app_id = "^app$"
block_capture = true
`)
	provider := NewUmbrielWritableProvider(dir)
	rules, err := provider.LoadDMSRules()
	if err != nil {
		t.Fatal(err)
	}
	if rules[0].Actions.BlockOutFrom != "screencast" {
		t.Fatalf("block_capture=true not mapped: %+v", rules[0].Actions)
	}
	rules[0].Name = "Renamed"
	if err := provider.SetRule(rules[0]); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(data), "block_capture = true") {
		t.Errorf("block_capture=true was lost:\n%s", data)
	}
}

func TestUmbrielWindowRuleOmitsIncompletePosition(t *testing.T) {
	for _, raw := range []string{
		`default_position = { anchor = "center" }`,
		`default_position = { x = 10 }`,
	} {
		xdg := t.TempDir()
		t.Setenv("XDG_CONFIG_HOME", xdg)
		dir := filepath.Join(xdg, "umbriel")
		writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
		writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), "# @id=r1 @name=Pos\n[[window_rule]]\nmatch.app_id = \"^app$\"\n"+raw+"\n")
		provider := NewUmbrielWritableProvider(dir)
		rules, err := provider.LoadDMSRules()
		if err != nil {
			t.Fatal(err)
		}
		rules[0].Name = "Renamed"
		if err := provider.SetRule(rules[0]); err != nil {
			t.Fatal(err)
		}
		data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
		if err != nil {
			t.Fatal(err)
		}
		if strings.Contains(string(data), "default_position") {
			t.Errorf("incomplete position %q was emitted:\n%s", raw, data)
		}
	}
}

func TestUmbrielMetadataLessDMSRuleIDsMatchAcrossParseAndLoad(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"extra.toml\", \"dms/windowrules.toml\"]\n")
	writeUmbrielFile(t, filepath.Join(dir, "extra.toml"), "[[window_rule]]\nmatch.app_id = \"^user$\"\n")
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), "[[window_rule]]\nmatch.app_id = \"^one$\"\n\n[[window_rule]]\nmatch.app_id = \"^two$\"\n")

	parsed, err := ParseUmbrielWindowRules(dir)
	if err != nil {
		t.Fatal(err)
	}
	var dmsIDs []string
	for _, rule := range parsed.Rules {
		if rule.Source == "dms/windowrules.toml" {
			dmsIDs = append(dmsIDs, rule.ID)
		}
	}
	provider := NewUmbrielWritableProvider(dir)
	loaded, err := provider.LoadDMSRules()
	if err != nil {
		t.Fatal(err)
	}
	var loadedIDs []string
	for _, rule := range loaded {
		loadedIDs = append(loadedIDs, rule.ID)
	}
	if strings.Join(dmsIDs, ",") != "dms_rule_0,dms_rule_1" {
		t.Errorf("parse IDs = %v", dmsIDs)
	}
	if strings.Join(loadedIDs, ",") != strings.Join(dmsIDs, ",") {
		t.Errorf("LoadDMSRules IDs = %v, parse IDs = %v", loadedIDs, dmsIDs)
	}
	loaded[0].Name = "Updated"
	if err := provider.SetRule(loaded[0]); err != nil {
		t.Fatal(err)
	}
	updated, err := provider.LoadDMSRules()
	if err != nil {
		t.Fatal(err)
	}
	if len(updated) != 2 || updated[0].Name != "Updated" || updated[0].MatchCriteria.AppID != "^one$" {
		t.Errorf("updating metadata-less rule duplicated or lost rules: %+v", updated)
	}
}

func TestUmbrielMetadataSurvivesTripleQuotesInStringsAndComments(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), `# @id=one @name=One
[[window_rule]]
match.app_id = "^one$"
match.title = 'a"""b'
title_bar_font = "a'''b" # trailing comment with '''
default_floating = true

# @id=two @name=Two
[[window_rule]]
match.app_id = "^two$"
title_bar_font = """
keep ''' literal
"""
default_floating = true
`)
	stubUmbrielValidator(t, func(string) error { return nil })

	provider := NewUmbrielWritableProvider(dir)
	rules, err := provider.LoadDMSRules()
	if err != nil {
		t.Fatal(err)
	}
	if len(rules) != 2 || rules[0].ID != "one" || rules[0].Name != "One" || rules[1].ID != "two" || rules[1].Name != "Two" {
		t.Fatalf("triple-quoted content corrupted metadata: %+v", rules)
	}
	rules[0].Name = "One Updated"
	if err := provider.SetRule(rules[0]); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
	if err != nil {
		t.Fatal(err)
	}
	content := string(data)
	for _, want := range []string{"# @id=one @name=One Updated", "# @id=two @name=Two"} {
		if !strings.Contains(content, want) {
			t.Errorf("rewritten rules missing %q:\n%s", want, content)
		}
	}
	reloaded, err := provider.LoadDMSRules()
	if err != nil {
		t.Fatal(err)
	}
	if len(reloaded) != 2 || reloaded[1].ID != "two" || reloaded[1].Name != "Two" {
		t.Errorf("metadata did not survive rewrite: %+v", reloaded)
	}
}

func stubUmbrielValidator(t *testing.T, fn func(string) error) {
	t.Helper()
	previous := validateUmbrielWindowRulesFile
	validateUmbrielWindowRulesFile = fn
	t.Cleanup(func() { validateUmbrielWindowRulesFile = previous })
}

func TestUmbrielValidRuleHeadersUnknownSectionsAndMultilineStringsSurviveWrites(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), `# @id=first @name=Spaced Header
[[ window_rule ]]
match.app_id = "^a$"
title_bar_font = """
Inter
"""

[["window_rule"]]
match.app_id = "^b$"
title_bar_font = '''Mono
Face'''

[[scratchpad]]
name = "terminal"

[[layer_rule]]
match.namespace = "^dms:scratch$"
block_capture = true
`)
	stubUmbrielValidator(t, func(string) error { return nil })

	provider := NewUmbrielWritableProvider(dir)
	rules, err := provider.LoadDMSRules()
	if err != nil {
		t.Fatal(err)
	}
	if len(rules) != 2 {
		t.Fatalf("loaded %d rules, want 2: %+v", len(rules), rules)
	}
	if rules[0].ID != "first" || rules[0].Name != "Spaced Header" || rules[1].MatchCriteria.AppID != "^b$" {
		t.Fatalf("alternate headers/metadata not parsed: %+v", rules)
	}
	if err := provider.SetRule(windowrules.WindowRule{
		ID:            "added",
		Name:          "Added",
		Enabled:       true,
		MatchCriteria: windowrules.MatchCriteria{AppID: "^c$"},
		Actions:       windowrules.Actions{OpenFloating: boolPtr(true)},
	}); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
	if err != nil {
		t.Fatal(err)
	}
	content := string(data)
	for _, want := range []string{"# @id=first @name=Spaced Header", `[[scratchpad]]`, `name = "terminal"`, `[[layer_rule]]`, `match.namespace = "^dms:scratch$"`, `block_capture = true`} {
		if !strings.Contains(content, want) {
			t.Errorf("rewritten file missing %q:\n%s", want, content)
		}
	}
	parsed, extras, _, err := parseUmbrielFile(content)
	if err != nil {
		t.Fatal(err)
	}
	if len(parsed) != 3 || parsed[0].ID != "first" || parsed[1].Fields["title_bar_font"] != "Mono\nFace" || parsed[2].ID != "added" {
		t.Fatalf("roundtrip rules wrong: %+v", parsed)
	}
	if parsed[0].Fields["title_bar_font"] != "Inter\n" {
		t.Errorf("multiline basic string = %q, want %q", parsed[0].Fields["title_bar_font"], "Inter\n")
	}
	if _, ok := extras["scratchpad"]; !ok {
		t.Errorf("scratchpad section lost: %#v", extras)
	}
	if _, ok := extras["layer_rule"]; !ok {
		t.Errorf("layer_rule section lost: %#v", extras)
	}
}

func TestUmbrielValidationGatingAllowsOnlyContextWarnings(t *testing.T) {
	allowed := umbrielValidationDiagnostic{
		Severity: "warning",
		Message:  "ignoring window_rule[0].default_scratchpad (unknown scratchpad 'terminal')",
	}
	if err := evaluateUmbrielValidation([]umbrielValidationDiagnostic{allowed}, false); err != nil {
		t.Fatalf("context warning should be allowed: %v", err)
	}
	for _, message := range []string{
		"unknown key window_rule[0].unknown_key",
		"ignoring window_rule[0].default_scratchpad (expected non-empty string)",
	} {
		if err := evaluateUmbrielValidation([]umbrielValidationDiagnostic{{Severity: "warning", Message: message}}, false); err == nil {
			t.Errorf("warning %q should be rejected", message)
		}
	}
	if err := evaluateUmbrielValidation([]umbrielValidationDiagnostic{{Severity: "error", Message: "syntax error"}}, false); err == nil {
		t.Error("error diagnostic should be rejected")
	}
	if err := evaluateUmbrielValidation(nil, false); err == nil {
		t.Error("invalid result without diagnostics should be rejected")
	}
	if err := evaluateUmbrielValidation(nil, true); err != nil {
		t.Errorf("valid result returned error: %v", err)
	}
}

func TestValidateUmbrielWindowRulesFileUsesJSONGating(t *testing.T) {
	binDir := t.TempDir()
	script := filepath.Join(binDir, "umbriel")
	writeUmbrielFile(t, script, `#!/bin/sh
printf '%s\n' "$FAKE_UMBRIEL_JSON"
exit "${FAKE_UMBRIEL_EXIT:-0}"
`)
	if err := os.Chmod(script, 0o755); err != nil {
		t.Fatal(err)
	}
	previousPath := os.Getenv("PATH")
	t.Setenv("PATH", binDir+":"+previousPath)
	path := filepath.Join(t.TempDir(), "rules.toml")
	t.Setenv("FAKE_UMBRIEL_JSON", `{"valid":false,"diagnostics":[{"severity":"warning","message":"ignoring window_rule[0].window_effect (unknown effect 'glass')"}]}`)
	t.Setenv("FAKE_UMBRIEL_EXIT", "1")
	if err := validateUmbrielWindowRulesFile(path); err != nil {
		t.Fatalf("allowed context warning failed validation: %v", err)
	}
	t.Setenv("FAKE_UMBRIEL_JSON", `{"valid":false,"diagnostics":[{"severity":"warning","message":"unknown key window_rule[0].unknown_key"}]}`)
	if err := validateUmbrielWindowRulesFile(path); err == nil {
		t.Fatal("unknown-key warning should fail validation")
	}
}

func TestUmbrielConvertToDMSKeepsUnmodeledFields(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), `[include.optional]
files = ["dms/windowrules.toml"]
[[window_rule]]
match.app_id = "^external$"
match.layout = "stacking"
border_width = 0
title_bar = "forced"
shadow = false
`)
	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), "")
	stubUmbrielValidator(t, func(string) error { return nil })

	result, err := ParseUmbrielWindowRules(dir)
	if err != nil {
		t.Fatal(err)
	}
	converted := ConvertUmbrielRulesToWindowRules(result.Rules)
	if len(converted) != 1 {
		t.Fatalf("converted %d rules", len(converted))
	}
	ruleData := converted[0]
	ruleData.ID = "copy"
	ruleData.Name = "Copied"
	raw, err := json.Marshal(ruleData)
	if err != nil {
		t.Fatal(err)
	}
	var roundTripped windowrules.WindowRule
	if err := json.Unmarshal(raw, &roundTripped); err != nil {
		t.Fatal(err)
	}
	if len(roundTripped.RawFields) == 0 {
		t.Fatal("rawFields did not survive JSON roundtrip")
	}
	provider := NewUmbrielWritableProvider(dir)
	if err := provider.SetRule(roundTripped); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "dms", "windowrules.toml"))
	if err != nil {
		t.Fatal(err)
	}
	content := string(data)
	for _, want := range []string{`match.layout = "stacking"`, "border_width = 0", `title_bar = "forced"`, "shadow = false", `match.app_id = "^external$"`} {
		if !strings.Contains(content, want) {
			t.Errorf("copied rule missing %q:\n%s", want, content)
		}
	}
}

func TestUmbrielDMSStatusSemanticsAndOverrides(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n")
	result, err := ParseUmbrielWindowRules(dir)
	if err != nil {
		t.Fatal(err)
	}
	if result.DMSStatus.Exists || result.DMSStatus.Included || result.DMSStatus.Effective {
		t.Fatalf("missing fragment status = %+v, want exists/included/effective false", result.DMSStatus)
	}
	if result.DMSStatus.StatusMessage != umbrielRulesMessages.Missing {
		t.Errorf("missing status message = %q", result.DMSStatus.StatusMessage)
	}

	writeUmbrielFile(t, filepath.Join(dir, "dms", "windowrules.toml"), "# @id=dms1 @name=DMS\n[[window_rule]]\nmatch.app_id = \"^dms$\"\n")
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/windowrules.toml\"]\n[[window_rule]]\nmatch.app_id = \"^after$\"\n")
	result, err = ParseUmbrielWindowRules(dir)
	if err != nil {
		t.Fatal(err)
	}
	if !result.DMSStatus.Exists || !result.DMSStatus.Included || !result.DMSStatus.Effective {
		t.Fatalf("included fragment status = %+v", result.DMSStatus)
	}
	if result.DMSStatus.RulesAfterDMS != 1 || result.DMSStatus.OverriddenBy != 1 {
		t.Errorf("override counts = rulesAfter:%d overriddenBy:%d, want 1/1", result.DMSStatus.RulesAfterDMS, result.DMSStatus.OverriddenBy)
	}
}

func TestUmbrielSymlinkedDMSPathIsIncludedAndNotDuplicated(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	realDMS := filepath.Join(xdg, "dotfiles", "dms")
	writeUmbrielFile(t, filepath.Join(realDMS, "windowrules.toml"), "# @id=s1 @name=Sym\n[[window_rule]]\nmatch.app_id = \"^sym$\"\n")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(realDMS, filepath.Join(dir, "dms")); err != nil {
		t.Fatal(err)
	}
	writeUmbrielFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = ["+strconvQuote(filepath.Join(realDMS, "windowrules.toml"))+"]\n")
	result, err := ParseUmbrielWindowRules(dir)
	if err != nil {
		t.Fatal(err)
	}
	if !result.DMSRulesIncluded || result.DMSStatus == nil || !result.DMSStatus.Effective {
		t.Fatalf("symlinked DMS path not detected as included: %+v", result.DMSStatus)
	}
	dmsRules := 0
	for _, rule := range result.Rules {
		if rule.Source == "dms/windowrules.toml" {
			dmsRules++
		}
	}
	if dmsRules != 1 || len(result.Rules) != 1 {
		t.Fatalf("symlinked DMS rules duplicated or missing: %+v", result.Rules)
	}
}

func strconvQuote(value string) string {
	b, _ := json.Marshal(value)
	return string(b)
}
