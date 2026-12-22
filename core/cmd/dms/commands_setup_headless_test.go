package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/duxlabs-dev/dux-shell/core/internal/config"
)

func TestSetupHeadlessStockBindsOnKeptNiriConfig(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("TERMINAL", "kitty")
	niriDir := filepath.Join(home, ".config", "niri")
	if err := os.MkdirAll(filepath.Join(niriDir, "dms"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(niriDir, "config.kdl"), []byte("// mine\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	bindsPath := filepath.Join(niriDir, "dms", "binds.kdl")
	if err := os.WriteFile(bindsPath, []byte("binds { }\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	if err := runSetupHeadless("niri", "", true, false, true, true); err != nil {
		t.Fatal(err)
	}

	got, _ := os.ReadFile(bindsPath)
	if want := strings.ReplaceAll(config.NiriBindsConfig, "{{TERMINAL_COMMAND}}", "kitty"); string(got) != want {
		t.Errorf("binds.kdl was not replaced with the stock set:\n%s", got)
	}
	if kept, _ := os.ReadFile(filepath.Join(niriDir, "config.kdl")); string(kept) != "// mine\n" {
		t.Errorf("config.kdl changed:\n%s", kept)
	}
}
