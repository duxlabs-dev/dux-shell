package main

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

func writeConfigFile(t *testing.T, path, content string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestNiriFindIncludeNestedRelativeToIncludingFile(t *testing.T) {
	dir := t.TempDir()
	writeConfigFile(t, filepath.Join(dir, "config.kdl"), "include \"dms/dms.kdl\"\n")
	writeConfigFile(t, filepath.Join(dir, "dms", "dms.kdl"), "include \"binds.kdl\"\ninclude \"./outputs.kdl\"\n")

	for _, name := range []string{"binds.kdl", "outputs.kdl"} {
		target := filepath.Join(dir, "dms", name)
		if !niriFindInclude(filepath.Join(dir, "config.kdl"), target, map[string]bool{}, new([]string)) {
			t.Errorf("%s included through dms/dms.kdl not detected", name)
		}
	}

	if niriFindInclude(filepath.Join(dir, "config.kdl"), filepath.Join(dir, "dms", "layout.kdl"), map[string]bool{}, new([]string)) {
		t.Error("layout.kdl reported included without an include line")
	}
}

func TestCheckNiriIncludeReportsOutputBlocksAboveDMS(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "niri")
	writeConfigFile(t, filepath.Join(dir, "config.kdl"), `// output "commented" {}
/-output "slashdashed" {}
output "eDP-1" {
}
include "extra.kdl"
include optional=true "dms/outputs.kdl"
output "after" {}
`)
	writeConfigFile(t, filepath.Join(dir, "extra.kdl"), "  output\t\"Dell Inc. U2720Q Unknown\" { off; }\n")
	writeConfigFile(t, filepath.Join(dir, "dms", "outputs.kdl"), "output \"dms\" {}\n")

	got, err := checkNiriInclude("outputs.kdl")
	if err != nil {
		t.Fatal(err)
	}
	if want := []string{"eDP-1", "Dell Inc. U2720Q Unknown"}; !got.Included || !slices.Equal(got.OutputBlocks, want) {
		t.Errorf("got %+v, want included with output blocks %q", got, want)
	}
}

func TestMangowcFindIncludeResolvesLikeMango(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	dir := filepath.Join(home, ".config", "mango")
	writeConfigFile(t, filepath.Join(dir, "config.conf"), "source=./dms/dms.conf\n")
	// Mango reads ./ from the config dir whichever file sources it, and a bare path from its working directory.
	writeConfigFile(t, filepath.Join(dir, "dms", "dms.conf"), "source=./dms/binds.conf\nsource = cursor.conf\n")
	writeConfigFile(t, filepath.Join(dir, "dms", "binds.conf"), "")
	writeConfigFile(t, filepath.Join(dir, "dms", "cursor.conf"), "")

	for name, want := range map[string]bool{"binds.conf": true, "cursor.conf": false} {
		got, err := checkMangoWCInclude(name)
		if err != nil {
			t.Fatal(err)
		}
		if got.Included != want {
			t.Errorf("%s included = %v, want %v", name, got.Included, want)
		}
	}
}

func TestCheckHyprlandIncludeIgnoresLegacyConf(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	writeConfigFile(t, filepath.Join(xdg, "hypr", "hyprland.conf"), "source = ./dms/colors.conf\n")
	writeConfigFile(t, filepath.Join(xdg, "hypr", "dms", "colors.conf"), "")

	got, err := checkHyprlandInclude("colors.conf")
	if err != nil {
		t.Fatal(err)
	}
	if got.Included {
		t.Fatalf("got %+v; a hyprland.conf source must not count once Hyprland reads only Lua", got)
	}
}

func TestCheckMangoWCIncludeReadsConfigToml(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	dir := filepath.Join(home, ".config", "mango")
	writeConfigFile(t, filepath.Join(dir, "config.toml"), `[global]
source = [
    "./dms/cursor.conf", # pointer
    # "./dms/layout.conf",
]

[bind.default]
"SUPER+Return" = "spawn,foot"

# DMS Include Configs
[global]
source = "./dms/outputs.conf"
`)

	for name, want := range map[string]bool{"cursor.conf": true, "outputs.conf": true, "layout.conf": false} {
		got, err := checkMangoWCInclude(name)
		if err != nil {
			t.Fatal(err)
		}
		if got.Included != want {
			t.Errorf("%s included = %v, want %v", name, got.Included, want)
		}
	}
}

func TestCheckMangoWCIncludeFollowsMangoVars(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	dir := filepath.Join(home, ".config", "mango")
	writeConfigFile(t, filepath.Join(dir, "config.toml"), `[env]
source = "./dms/cursor.conf"
[var]
dms = "./dms"
[global]
source = ["./vars.conf", "$dms/${name}.conf"]
`)
	writeConfigFile(t, filepath.Join(dir, "vars.conf"), "var=name,binds\n")

	for name, want := range map[string]bool{"binds.conf": true, "cursor.conf": false} {
		got, err := checkMangoWCInclude(name)
		if err != nil {
			t.Fatal(err)
		}
		if got.Included != want {
			t.Errorf("%s included = %v, want %v", name, got.Included, want)
		}
	}
}

func TestCheckUmbrielIncludeReadsOptionalFilesAndIgnoresComments(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeConfigFile(t, filepath.Join(dir, "config.toml"), `[include]
files = ["dms/other.toml"]

[include.optional]
files = [
    "dms/layout.toml", # layout
    # "dms/cursor.toml",
]
`)
	for name, want := range map[string]bool{"layout.toml": true, "cursor.toml": false, "missing.toml": false} {
		got, err := checkUmbrielInclude(name)
		if err != nil {
			t.Fatal(err)
		}
		if got.Included != want {
			t.Errorf("%s included = %v, want %v", name, got.Included, want)
		}
	}
}

func TestCheckUmbrielIncludeFollowsNestedAndExpandedPaths(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeConfigFile(t, filepath.Join(dir, "config.toml"), `[include]
files = ["dms/extra.toml"]
[include.optional]
files = ["$XDG_CONFIG_HOME/umbriel/dms/layout.toml", "~/missing.toml"]
`)
	writeConfigFile(t, filepath.Join(dir, "dms", "extra.toml"), "[include.optional]\nfiles = [\"cursor.toml\"]\n")

	for name, want := range map[string]bool{"layout.toml": true, "cursor.toml": true, "missing.toml": false} {
		got, err := checkUmbrielInclude(name)
		if err != nil {
			t.Fatal(err)
		}
		if got.Included != want {
			t.Errorf("%s included = %v, want %v", name, got.Included, want)
		}
	}
}

func TestCheckUmbrielIncludeReportsFragmentExists(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeConfigFile(t, filepath.Join(dir, "config.toml"), "[include.optional]\nfiles = [\"dms/layout.toml\"]\n")
	writeConfigFile(t, filepath.Join(dir, "dms", "layout.toml"), "[layout]\ngap = 8\n")

	got, err := checkUmbrielInclude("layout.toml")
	if err != nil {
		t.Fatal(err)
	}
	if !got.Exists || !got.Included {
		t.Fatalf("got %+v, want exists and included", got)
	}
}

func TestCheckUmbrielIncludeRootDottedAndSymlinkedPath(t *testing.T) {
	xdg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", xdg)
	dir := filepath.Join(xdg, "umbriel")
	writeConfigFile(t, filepath.Join(dir, "config.toml"), `include.optional.files = [
  "dms/layout.toml",
]
`)
	writeConfigFile(t, filepath.Join(dir, "dms", "layout.toml"), "[layout]\ngap = 8\n")

	got, err := checkUmbrielInclude("layout.toml")
	if err != nil {
		t.Fatal(err)
	}
	if !got.Included {
		t.Fatal("root-level dotted include was not detected")
	}

	realDir := filepath.Join(xdg, "dotfiles")
	writeConfigFile(t, filepath.Join(realDir, "cursor.toml"), "[input.cursor]\nsize = 24\n")
	if err := os.RemoveAll(filepath.Join(dir, "dms")); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(realDir, filepath.Join(dir, "dms")); err != nil {
		t.Fatal(err)
	}
	writeConfigFile(t, filepath.Join(dir, "config.toml"), `[include.optional]
files = ["dms/cursor.toml"]
`)
	got, err = checkUmbrielInclude("cursor.toml")
	if err != nil {
		t.Fatal(err)
	}
	if !got.Exists || !got.Included {
		t.Fatalf("symlinked dms directory: got %+v, want exists and included", got)
	}
}

func TestMangoMonitorRulesReadsConfigToml(t *testing.T) {
	path := filepath.Join(t.TempDir(), "config.toml")
	writeConfigFile(t, path, `[[rule.monitor_rule]]
name = "^DP-1$"
width = 2560
hdr = true
icc = "/home/u/display.icc"
[[rule.monitor_rule]]
name = "bad\n"
[bind.default]
"SUPER+m" = "spawn,monitor_rule=x"
`)
	got := strings.Join(mangoMonitorRules(filepath.Dir(path)), "\n")
	if want := "monitor_rule=name:^DP-1$,width:2560,hdr:1,icc:/home/u/display.icc"; got != want {
		t.Errorf("got %q, want %q", got, want)
	}
}

func TestMangoMonitorRulesFollowSources(t *testing.T) {
	dir := t.TempDir()
	writeConfigFile(t, filepath.Join(dir, "config.toml"), `[global]
source = ["./vars.conf", "./dms/outputs.conf"]
[[rule.monitor_rule]]
name = "$monitor"
hdr = true
icc = "$profile"
`)
	writeConfigFile(t, filepath.Join(dir, "vars.conf"), "var=monitor,^DP-1$\nvar=profile,/home/u/display.icc\n")
	writeConfigFile(t, filepath.Join(dir, "dms", "outputs.conf"), "monitor_rule=name:^HDMI-A-1$,width:1920\n")

	got := strings.Join(mangoMonitorRules(dir), "\n")
	if want := "monitor_rule=name:^HDMI-A-1$,width:1920\nmonitor_rule=name:^DP-1$,hdr:1,icc:/home/u/display.icc"; got != want {
		t.Errorf("got %q, want %q", got, want)
	}
}
