package config

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/duxlabs-dev/dux-shell/core/internal/deps"
)

func fakeDMS(t *testing.T, help string) (record string) {
	t.Helper()
	record = filepath.Join(t.TempDir(), "args")
	installFakeDMS(t, help, "echo \"$* TERMINAL=$TERMINAL\" > '"+record+"'\n"+
		"echo '✓ Keybinds: /home/u/.config/niri/dms/binds.kdl'\necho '  Backup: /home/u/binds.kdl.backup'\n")
	return record
}

func installFakeDMS(t *testing.T, help, run string) {
	t.Helper()
	path := filepath.Join(t.TempDir(), "dms")
	script := "#!/bin/sh\ncase \"$*\" in *--help*) echo '" + help + "'; exit 0;; esac\n" + run
	if err := os.WriteFile(path, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	old := DMSCommand
	DMSCommand = path
	t.Cleanup(func() { DMSCommand = old })
}

func keptNiriHome(t *testing.T) string {
	t.Helper()
	home := t.TempDir()
	t.Setenv("HOME", home)
	niriDir := filepath.Join(home, ".config", "niri")
	if err := os.MkdirAll(niriDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(niriDir, "config.kdl"), []byte("// mine\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	return home
}

func TestInstalledDMSWritesTheCompositorConfig(t *testing.T) {
	home := keptNiriHome(t)
	record := fakeDMS(t, "--stock-binds")
	replace := map[string]bool{"Niri": false, BindsConfigType: true}

	results, err := NewConfigDeployer(nil).DeployWithInstalledDMS(context.Background(), deps.WindowManagerNiri, deps.TerminalKitty, nil, replace, false)
	if err != nil {
		t.Fatal(err)
	}
	if len(results) == 0 || results[0] != (DeploymentResult{ConfigType: BindsConfigType, Path: "/home/u/.config/niri/dms/binds.kdl", BackupPath: "/home/u/binds.kdl.backup", Deployed: true}) {
		t.Errorf("dms output was not reported as a result: %+v", results)
	}

	got, err := os.ReadFile(record)
	if err != nil {
		t.Fatal("dms was not asked to deploy:", err)
	}
	if want := "setup headless --compositor niri --skip-existing --stock-binds --no-systemd TERMINAL=kitty\n"; string(got) != want {
		t.Errorf("dms ran with %q, want %q", got, want)
	}
	if _, err := os.Stat(filepath.Join(home, ".config", "niri", "dms", "binds.kdl")); err == nil {
		t.Error("the installer wrote its own niri binds")
	}
	if _, err := os.Stat(filepath.Join(home, ".config", "kitty", "kitty.conf")); err != nil {
		t.Error("the installer did not deploy the terminal config:", err)
	}
}

func TestDMSWithoutHeadlessGetsTheInstallerTemplates(t *testing.T) {
	home := keptNiriHome(t)
	record := fakeDMS(t, "Usage: dms setup [command]")
	replace := map[string]bool{"Niri": false, BindsConfigType: true, "Kitty": false}

	if _, err := NewConfigDeployer(nil).DeployWithInstalledDMS(context.Background(), deps.WindowManagerNiri, deps.TerminalKitty, nil, replace, false); err != nil {
		t.Fatal(err)
	}

	if _, err := os.Stat(record); err == nil {
		t.Error("ran setup headless on a dms without it")
	}
	binds, _ := os.ReadFile(filepath.Join(home, ".config", "niri", "dms", "binds.kdl"))
	if !strings.Contains(string(binds), "binds") {
		t.Errorf("the installer did not write its stock binds:\n%s", binds)
	}
}

// The fake mimics dms 2.2.0, which warns and skips --stock-binds when the niri config is kept.
func TestStableDMSStillReplacesKeptNiriBinds(t *testing.T) {
	home := keptNiriHome(t)
	bindsPath := filepath.Join(home, ".config", "niri", "dms", "binds.kdl")
	if err := os.MkdirAll(filepath.Dir(bindsPath), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(bindsPath, []byte("binds { mine }\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	installFakeDMS(t, "--stock-binds", `case "$*" in
*--skip-existing*) echo "⚠ Skipping niri config, already exists: $HOME/.config/niri/config.kdl" ;;
*--force*) mkdir -p "$XDG_CONFIG_HOME/niri/dms" && echo "binds { $TERMINAL }" > "$XDG_CONFIG_HOME/niri/dms/binds.kdl" && echo "✓ Niri: $HOME/.config/niri/config.kdl" ;;
esac
`)
	replace := map[string]bool{"Niri": false, BindsConfigType: true, "Kitty": false}

	results, err := NewConfigDeployer(nil).DeployWithInstalledDMS(context.Background(), deps.WindowManagerNiri, deps.TerminalKitty, nil, replace, false)
	if err != nil {
		t.Fatal(err)
	}

	binds, _ := os.ReadFile(bindsPath)
	if string(binds) != "binds { kitty }\n" {
		t.Errorf("binds.kdl is %q, want the installed dms's stock binds", binds)
	}
	if config, _ := os.ReadFile(filepath.Join(home, ".config", "niri", "config.kdl")); string(config) != "// mine\n" {
		t.Errorf("the kept niri config changed to %q", config)
	}
	if len(results) == 0 || results[0].ConfigType != BindsConfigType || results[0].BackupPath == "" {
		t.Fatalf("want a keybinds result with its backup, got %+v", results)
	}
	if backup, _ := os.ReadFile(results[0].BackupPath); string(backup) != "binds { mine }\n" {
		t.Errorf("backup holds %q", backup)
	}
}
