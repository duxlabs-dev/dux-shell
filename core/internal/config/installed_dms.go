package config

import (
	"bufio"
	"bytes"
	"context"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/deps"
)

var DMSCommand = "dms"

// DeployWithInstalledDMS has the installed dms write the compositor config, falling back to the installer templates.
func (cd *ConfigDeployer) DeployWithInstalledDMS(ctx context.Context, wm deps.WindowManager, terminal deps.Terminal, installedDeps []deps.Dependency, replaceConfigs map[string]bool, useSystemd bool) ([]DeploymentResult, error) {
	dms, ok := headlessDMS(ctx)
	if !ok {
		cd.log("The installed dms cannot deploy configs, using the installer's templates")
		return cd.deployConfigurationsInternal(ctx, wm, terminal, installedDeps, replaceConfigs, nil, useSystemd)
	}
	cd.log("Deploying the compositor config with " + dms)
	results, err := cd.runDMS(ctx, dms, terminal.Command(), headlessSetupArgs(wm, replaceConfigs, useSystemd))
	if err != nil {
		return results, fmt.Errorf("dms setup headless failed: %w", err)
	}
	// dms 2.2.0 and older skip --stock-binds when the niri config is kept.
	if wm == deps.WindowManagerNiri && replaceConfigs[BindsConfigType] && !hasResult(results, "Niri") && !hasResult(results, BindsConfigType) {
		result, err := cd.replaceNiriBindsFrom(ctx, dms, terminal.Command())
		results = append(results, result)
		if err != nil {
			return results, err
		}
	}
	terminalResults, err := cd.deployTerminalSelective(terminal, replaceConfigs)
	return append(results, terminalResults...), err
}

func hasResult(results []DeploymentResult, configType string) bool {
	for _, result := range results {
		if result.ConfigType == configType {
			return true
		}
	}
	return false
}

func (cd *ConfigDeployer) replaceNiriBindsFrom(ctx context.Context, dms, terminalCommand string) (DeploymentResult, error) {
	result := DeploymentResult{ConfigType: BindsConfigType}
	home, err := os.MkdirTemp("", "duxinstall-niri-")
	if err != nil {
		return result, err
	}
	defer os.RemoveAll(home)
	cmd := exec.CommandContext(ctx, dms, "setup", "headless", "--compositor", "niri", "--force", "--no-systemd")
	// XDG_CONFIG_HOME too, or --no-systemd removes the real user's dms.service wants link.
	cmd.Env = append(os.Environ(), "HOME="+home, "XDG_CONFIG_HOME="+filepath.Join(home, ".config"), "TERMINAL="+terminalCommand)
	if out, err := cmd.CombinedOutput(); err != nil {
		return result, fmt.Errorf("dms could not generate stock niri binds: %w: %s", err, bytes.TrimSpace(out))
	}
	binds, err := os.ReadFile(filepath.Join(home, ".config", "niri", "dms", "binds.kdl"))
	if err != nil {
		return result, fmt.Errorf("dms did not generate stock niri binds: %w", err)
	}
	cd.replaceBinds = true
	return cd.writeNiriBinds(string(binds))
}

func headlessDMS(ctx context.Context) (string, bool) {
	path, err := exec.LookPath(DMSCommand)
	if err != nil {
		return "", false
	}
	ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	// A dms without the subcommand prints the help of `setup`, which has no --stock-binds.
	out, err := exec.CommandContext(ctx, path, "setup", "headless", "--help").Output()
	return path, err == nil && bytes.Contains(out, []byte("--stock-binds"))
}

func headlessSetupArgs(wm deps.WindowManager, replaceConfigs map[string]bool, useSystemd bool) []string {
	compositor, configType := "niri", "Niri"
	switch wm {
	case deps.WindowManagerHyprland:
		compositor, configType = "hyprland", "Hyprland"
	case deps.WindowManagerMango:
		compositor, configType = "mango", "Mango"
	}
	args := []string{"setup", "headless", "--compositor", compositor, "--skip-existing"}
	if replace, ok := replaceConfigs[configType]; !ok || replace {
		args[4] = "--force"
	}
	if replaceConfigs[BindsConfigType] {
		args = append(args, "--stock-binds")
	}
	if !useSystemd {
		args = append(args, "--no-systemd")
	}
	return args
}

func (cd *ConfigDeployer) runDMS(ctx context.Context, dms, terminalCommand string, args []string) ([]DeploymentResult, error) {
	cmd := exec.CommandContext(ctx, dms, args...)
	cmd.Env = append(os.Environ(), "TERMINAL="+terminalCommand)
	out, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	cmd.Stderr = cmd.Stdout
	if err := cmd.Start(); err != nil {
		return nil, err
	}
	var results []DeploymentResult
	last := ""
	scanner := bufio.NewScanner(out)
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" {
			continue
		}
		cd.log(line)
		last = line
		if deployed, ok := strings.CutPrefix(line, "✓ "); ok {
			configType, path, _ := strings.Cut(deployed, ": ")
			results = append(results, DeploymentResult{ConfigType: configType, Path: path, Deployed: true})
		} else if backup, ok := strings.CutPrefix(line, "Backup: "); ok && len(results) > 0 {
			results[len(results)-1].BackupPath = backup
		}
	}
	if scanner.Err() != nil {
		// Drained so dms cannot block on a full pipe while Wait waits for it.
		_, _ = io.Copy(io.Discard, out)
	}
	if err := cmd.Wait(); err != nil {
		if last != "" {
			return results, fmt.Errorf("%s: %w", last, err)
		}
		return results, err
	}
	return results, nil
}
