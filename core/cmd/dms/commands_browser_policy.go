package main

import (
	"strings"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/matugen"
	"github.com/spf13/cobra"
)

// Started through pkexec by theme generation; the polkit rule only allows these exact argument shapes.
var browserPolicyCmd = &cobra.Command{
	Use:    "browser-policy",
	Short:  "Write the Chromium theme color policy (started through pkexec)",
	Hidden: true,
}

var browserPolicySetCmd = &cobra.Command{
	Use:  "set <rrggbb> <browser[,browser...]>",
	Args: cobra.ExactArgs(2),
	Run: func(cmd *cobra.Command, args []string) {
		if err := matugen.WriteChromiumPolicy(args[0], strings.Split(args[1], ",")); err != nil {
			log.Fatalf("browser-policy: %v", err)
		}
	},
}

var browserPolicyClearCmd = &cobra.Command{
	Use:  "clear",
	Args: cobra.NoArgs,
	Run: func(cmd *cobra.Command, args []string) {
		if err := matugen.ClearChromiumPolicy(); err != nil {
			log.Fatalf("browser-policy: %v", err)
		}
	},
}

func init() {
	browserPolicyCmd.AddCommand(browserPolicySetCmd, browserPolicyClearCmd)
}
