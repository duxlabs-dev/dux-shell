package utils

import (
	"bufio"
	"context"
	"fmt"
	"os"
	"os/exec"

	"github.com/duxlabs-dev/dux-shell/core/internal/deps"
	"github.com/duxlabs-dev/dux-shell/core/internal/privesc"
)

var validateSudoPassword = privesc.ValidatePassword

func GreeterCompositor(wm deps.WindowManager) string {
	switch wm {
	case deps.WindowManagerNiri:
		return "niri"
	case deps.WindowManagerMango:
		return "mango"
	default:
		return "Hyprland"
	}
}

// dms-greeter refuses sudo and escalates itself, so it runs as the user with the installer's tool pinned.
func GreeterInstallCommand(wm deps.WindowManager) (*exec.Cmd, error) {
	binary, err := exec.LookPath("dms-greeter")
	if err != nil {
		return nil, fmt.Errorf("dms-greeter binary not found; install the dux-greeter package and run 'dms-greeter install'")
	}
	cmd := exec.Command(binary, "install", "--yes", "--compositor", GreeterCompositor(wm))
	cmd.Env = os.Environ()
	if tool, err := privesc.Detect(); err == nil {
		cmd.Env = append(cmd.Env, privesc.EnvVar+"="+tool.Name())
	}
	return cmd, nil
}

func RunDmsGreeterInstall(sudoPassword string, wm deps.WindowManager, logFunc func(string)) error {
	cmd, err := GreeterInstallCommand(wm)
	if err != nil {
		return err
	}

	if sudoPassword != "" {
		if err := validateSudoPassword(context.Background(), sudoPassword); err != nil {
			return fmt.Errorf("could not refresh sudo credentials for greeter setup: %w", err)
		}
	}

	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	cmd.Stderr = cmd.Stdout

	if err := cmd.Start(); err != nil {
		return err
	}
	scanner := bufio.NewScanner(stdout)
	for scanner.Scan() {
		logFunc(scanner.Text())
	}
	return cmd.Wait()
}
