package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/autostart"
	"github.com/duxlabs-dev/dux-shell/core/internal/config"
	"github.com/duxlabs-dev/dux-shell/core/internal/deps"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/spf13/cobra"
)

var autostartCmd = &cobra.Command{
	Use:   "autostart",
	Short: "Manage XDG autostart entries (~/.config/autostart)",
	Long: `Autostart entries are started by systemd when the compositor session wants
xdg-desktop-autostart.target, and by DMS itself otherwise.`,
}

var autostartStatusCmd = &cobra.Command{
	Use:   "status",
	Short: "Show what starts the autostart entries",
	Args:  cobra.NoArgs,
	Run: func(cmd *cobra.Command, args []string) {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		status := autostart.Get(ctx, false)
		if asJSON, _ := cmd.Flags().GetBool("json"); asJSON {
			printAutostartJSON(status)
			return
		}
		fmt.Println(describeAutostart(status))
	},
}

var autostartFixCmd = &cobra.Command{
	Use:   "fix",
	Short: "Make the compositor session start the autostart entries",
	Args:  cobra.NoArgs,
	Run: func(cmd *cobra.Command, args []string) {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		switch status := autostart.Get(ctx, false); status.Controller {
		case autostart.ControllerSystemd:
			fmt.Println("Nothing to fix. " + describeAutostart(status))
			return
		case autostart.ControllerDMS:
			autostartFail("DMS starts the autostart entries itself, there is nothing to fix")
		case autostart.ControllerNone:
			if status.Unknown {
				autostartFail("Couldn't read the systemd state")
			}
			autostartFail("No systemd session unit to hook on this compositor")
		}
		wm, ok := config.RunningCompositor()
		if !ok {
			autostartFail("No running compositor found; run this from inside the session")
		}
		unit, added, err := config.EnableAutostart(wm)
		if err != nil {
			autostartFail(err.Error())
		}
		if added {
			fmt.Printf("Autostart entries start with %s from the next login\n", unit)
			return
		}
		fmt.Printf("%s already starts autostart entries\n", unit)
	},
}

var autostartEntriesCmd = &cobra.Command{
	Use:   "entries",
	Short: "List the autostart entries DMS would start",
	Long: `Lists the autostart entries that apply to this session.

With --claim the list is only returned when DMS is the one starting the
entries and this login has not been claimed yet; otherwise it is empty.`,
	Args: cobra.NoArgs,
	Run: func(cmd *cobra.Command, args []string) {
		claim, _ := cmd.Flags().GetBool("claim")
		asJSON, _ := cmd.Flags().GetBool("json")
		entries := []autostart.Entry{}
		if !claim || claimAutostart() {
			entries = autostart.Select(autostart.DefaultDirs(), autostart.CurrentDesktops(), exec.LookPath)
		}
		if asJSON {
			printAutostartJSON(entries)
			return
		}
		for _, e := range entries {
			fmt.Printf("%s\t%s\n", e.ID, e.Name)
		}
	},
}

// claimAutostart reports whether this call won the right to start the entries
// for the login. Only DMS as the controller may claim.
func claimAutostart() bool {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	if autostart.Get(ctx, true).Controller != autostart.ControllerDMS {
		return false
	}
	instance := compositorInstance()
	if instance == "" {
		return false
	}
	claimed, err := autostart.Claim(os.Getenv("XDG_RUNTIME_DIR"), instance)
	if err != nil {
		log.Warnf("autostart: not starting entries, claim failed: %v", err)
	}
	return err == nil && claimed
}

func compositorInstance() string {
	wm, ok := config.RunningCompositor()
	if !ok {
		return ""
	}
	switch wm {
	case deps.WindowManagerHyprland:
		return os.Getenv("HYPRLAND_INSTANCE_SIGNATURE")
	case deps.WindowManagerNiri:
		return os.Getenv("NIRI_SOCKET")
	case deps.WindowManagerMango:
		return os.Getenv("MANGO_INSTANCE_SIGNATURE")
	}
	return ""
}

func describeAutostart(s autostart.Status) string {
	switch s.Controller {
	case autostart.ControllerSystemd:
		line := "Started by: systemd"
		if s.Via != "" {
			line += " (" + s.Via + ")"
		}
		if s.NextLogin {
			line += ", from the next login"
		}
		return line
	case autostart.ControllerNeedsFix:
		return fmt.Sprintf("Not started: %s doesn't want %s (run 'dms autostart fix')", s.Via, config.AutostartTarget)
	case autostart.ControllerDMS:
		return "Started by: DMS"
	}
	if s.Unknown {
		return "Couldn't read the systemd state"
	}
	return "Not started by DMS on this compositor"
}

func printAutostartJSON(v any) {
	out, err := json.Marshal(v)
	if err != nil {
		autostartFail(err.Error())
	}
	fmt.Println(string(out))
}

// autostartFail prints on stdout because the shell only reads that stream.
func autostartFail(msg string) {
	fmt.Println("Error: " + msg)
	os.Exit(1)
}

func init() {
	autostartStatusCmd.Flags().Bool("json", false, "Print the status as JSON")
	autostartEntriesCmd.Flags().Bool("json", false, "Print the entries as a JSON array")
	autostartEntriesCmd.Flags().Bool("claim", false, "Only list when DMS starts the entries and this login is unclaimed")
	autostartCmd.AddCommand(autostartStatusCmd, autostartFixCmd, autostartEntriesCmd)
	rootCmd.AddCommand(autostartCmd)
}
