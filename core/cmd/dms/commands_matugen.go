package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"time"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-shell/core/internal/iconfolders"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/matugen"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/spf13/cobra"
)

var matugenCmd = &cobra.Command{
	Use:   "matugen",
	Short: "Generate Material Design themes",
	Long:  "Generate Material Design themes using matugen with dank16 color integration",
}

var matugenGenerateCmd = &cobra.Command{
	Use:     "generate",
	Short:   "Generate theme synchronously",
	PreRunE: checkStyleFlags("icon-file-style", "icon-app-style", "icon-own-tile"),
	Run:     runMatugenGenerate,
}

var matugenQueueCmd = &cobra.Command{
	Use:     "queue",
	Short:   "Queue theme generation (uses socket if available)",
	PreRunE: checkStyleFlags("icon-file-style", "icon-app-style", "icon-own-tile"),
	Run:     runMatugenQueue,
}

var matugenCheckCmd = &cobra.Command{
	Use:   "check",
	Short: "Check which template apps are detected",
	Run:   runMatugenCheck,
}

var matugenPreviewCmd = &cobra.Command{
	Use:   "preview",
	Short: "Preview Matugen scheme colors without applying them",
	Run:   runMatugenPreview,
}

var matugenQtengineCmd = &cobra.Command{
	Use:   "qtengine",
	Short: "Sync qtengine's config with the current DMS theme",
	Run:   runMatugenQtengine,
}

var matugenIconFoldersCmd = &cobra.Command{
	Use:     "icon-folders",
	Short:   "Recolor the icon theme's folders to the current DMS theme",
	PreRunE: checkStyleFlags("file-style", "app-style", "own-tile"),
	Run:     runMatugenIconFolders,
}

// checkStyleFlags refuses a file style other than standard or color, an app style other than
// color, tinted, themed, monochrome or glass, or an own tile other than auto, deep or theme, before anything runs.
func checkStyleFlags(fileStyle, appStyle, ownTile string) func(*cobra.Command, []string) error {
	return func(cmd *cobra.Command, _ []string) error {
		style, _ := cmd.Flags().GetString(fileStyle)
		if _, err := iconfolders.ParseFileStyle(style); err != nil {
			return err
		}
		style, _ = cmd.Flags().GetString(appStyle)
		if _, err := iconfolders.ParseAppStyle(style); err != nil {
			return err
		}
		tile, _ := cmd.Flags().GetString(ownTile)
		_, err := iconfolders.ParseOwnTile(tile)
		return err
	}
}

func init() {
	matugenCmd.AddCommand(matugenGenerateCmd)
	matugenCmd.AddCommand(matugenQueueCmd)
	matugenCmd.AddCommand(matugenCheckCmd)
	matugenCmd.AddCommand(matugenPreviewCmd)
	matugenCmd.AddCommand(matugenQtengineCmd)
	matugenCmd.AddCommand(matugenIconFoldersCmd)

	for _, cmd := range []*cobra.Command{matugenGenerateCmd, matugenQueueCmd} {
		cmd.Flags().String("state-dir", "", "State directory for cache files")
		cmd.Flags().String("shell-dir", "", "DMS shell installation directory")
		cmd.Flags().String("config-dir", "", "User config directory")
		cmd.Flags().String("kind", "image", "Source type: image or hex")
		cmd.Flags().String("value", "", "Wallpaper path or hex color")
		cmd.Flags().String("mode", "dark", "Color mode: dark, light, or smart (smart requires matugen 4.2+ and an image source)")
		cmd.Flags().String("icon-theme", "System Default", "Icon theme name")
		cmd.Flags().String("matugen-type", "scheme-tonal-spot", "Matugen scheme type (supports scheme-smart on matugen 4.2+)")
		cmd.Flags().Bool("run-user-templates", true, "Run user matugen templates")
		cmd.Flags().String("stock-colors", "", "Stock theme colors JSON")
		cmd.Flags().Bool("sync-mode-with-portal", false, "Sync color scheme with GNOME portal")
		cmd.Flags().Bool("chromium-policy", false, "Set the theme color in Chromium-family browsers through a managed policy (asks for admin rights through pkexec)")
		cmd.Flags().Bool("browser-profiles", false, "Wire the generated CSS into Zen and Material Fox profiles of Firefox-family browsers")
		cmd.Flags().Bool("terminals-always-dark", false, "Force terminal themes to dark variant")
		cmd.Flags().Int("terminal-opacity", 0, "Terminal background opacity percent, 1-100 (0 leaves the terminal's own setting)")
		cmd.Flags().String("terminal-palette", "", "Terminal palette: default, low, medium or high")
		cmd.Flags().String("terminal-colors", "", "The theme's own terminal colors, JSON with 16 hex colors under dark and light (needs --stock-colors, replaces --terminal-palette)")
		cmd.Flags().String("skip-templates", "", "Comma-separated list of templates to skip")
		cmd.Flags().Bool("icon-folders", false, "Recolor the icon theme's folders to the theme colors")
		cmd.Flags().String("icon-app-style", "color", "With --icon-folders and Dux Icons, app icons: color (each logo in its own colors), tinted (each logo repainted in its tile's tones), themed (a glyph on one theme-colored tile), monochrome (a glyph on one neutral tile) or glass (a glyph on one tile of tinted glass)")
		cmd.Flags().String("icon-shape", "", "With --icon-folders and Dux Icons, the tile shape (default: the pack's own)")
		cmd.Flags().Bool("icon-gradient", false, "With --icon-folders and Dux Icons, shade the tiles")
		cmd.Flags().String("icon-tile-color", "theme", "With --icon-folders and Dux Icons, app icon tiles: theme, app (each from its own logo), edge (the plate the logo is drawn on) or ring (a neutral tile ringed in the app's color)")
		cmd.Flags().String("icon-color-source", "score", "With --icon-tile-color app, edge or ring, the logo color: score (most colorful prominent) or common (most common)")
		cmd.Flags().String("icon-tile-style", "tonal", "With --icon-tile-color app, the tile chroma: tonal, content or neutral")
		cmd.Flags().Int("icon-tile-tone", -1, "With --icon-folders and Dux Icons, the tile tone 0-100 (-1: the theme's own)")
		cmd.Flags().Int("icon-own-tone", -1, "With --icon-folders and Dux Icons, the tone 0-100 of the pack's own icons (-1: the pack's default)")
		cmd.Flags().String("icon-file-style", "standard", "With --icon-folders and Dux Icons, files and folders: standard (on the theme tile) or color (colored folders and file types)")
		cmd.Flags().Bool("icon-no-highlight", false, "With --icon-folders and Dux Icons, draw the tiles without the lit rim inside their edge")
		cmd.Flags().String("icon-own-tile", "theme", "With --icon-folders and Dux Icons in the color style, the Dux apps' tile: theme (the tile every app wears), deep (a deep tile under their light art) or auto (the pack's choice)")
		cmd.Flags().Bool("icon-no-initials", false, "With --icon-folders and Dux Icons, leave an app whose icon is found nowhere without its letter on a tile")
		cmd.Flags().Bool("icon-shadow", false, "With --icon-folders and Dux Icons, the 3D finish: tiles drawn a little smaller over a soft shadow")
		cmd.Flags().Int("icon-finish-strength", -1, "With --icon-folders and Dux Icons, how strong the shading, highlight and shadow are and how frosted glass tiles are, 0-100 (-1: the pack's default)")
		cmd.Flags().Float64("contrast", 0, "Contrast value from -1 to 1 (0 = standard)")
		cmd.Flags().String("source-mode", "", "Source color selection: dominant, colorful, darkness, lightness, saturation, less-saturation, value")
		cmd.Flags().String("seed-color", "", "Hex color to build the palette from instead of extracting one from the wallpaper")
		cmd.Flags().String("spec", "", "Material color spec: 2021 (matugen native, default), 2025 (Material 3 Expressive) or dms (2025 accents on neutral surfaces)")
		cmd.Flags().String("surface-tint", "", "With --spec dms, how much of the palette's hue surfaces take: off, low, default or high")
	}

	matugenQueueCmd.Flags().Bool("wait", true, "Wait for completion")
	matugenQueueCmd.Flags().Duration("timeout", 90*time.Second, "Timeout for waiting")
	matugenPreviewCmd.Flags().String("source-color", "", "Source color used to generate previews")
	matugenPreviewCmd.Flags().String("image", "", "Wallpaper image used to resolve the scheme-smart preview")
	matugenPreviewCmd.Flags().Float64("contrast", 0, "Contrast value from -1 to 1 (0 = standard)")
	matugenPreviewCmd.Flags().String("spec", "", "Material color spec: 2021 (matugen native, default), 2025 (Material 3 Expressive) or dms (2025 accents on neutral surfaces)")
	matugenQtengineCmd.Flags().String("config-dir", "", "User config directory")
	matugenQtengineCmd.Flags().String("icon-theme", "", "Icon theme name")
	matugenIconFoldersCmd.Flags().String("icon-theme", "", "Icon theme the user picked")
	matugenIconFoldersCmd.Flags().String("mode", "dark", "Color mode: dark or light")
	matugenIconFoldersCmd.Flags().String("state-dir", "", "State directory holding dms-colors.json (default: $XDG_CACHE_HOME/dms)")
	matugenIconFoldersCmd.Flags().String("app-style", "color", "With Dux Icons, app icons: color (each logo in its own colors), tinted (each logo repainted in its tile's tones), themed (a glyph on one theme-colored tile), monochrome (a glyph on one neutral tile) or glass (a glyph on one tile of tinted glass)")
	matugenIconFoldersCmd.Flags().String("shape", "", "With Dux Icons, the tile shape (default: the pack's own)")
	matugenIconFoldersCmd.Flags().Bool("gradient", false, "With Dux Icons, shade the tiles")
	matugenIconFoldersCmd.Flags().String("tile-color", "theme", "With Dux Icons, app icon tiles: theme, app (each from its own logo), edge (the plate the logo is drawn on) or ring (a neutral tile ringed in the app's color)")
	matugenIconFoldersCmd.Flags().String("color-source", "score", "With --tile-color app, edge or ring, the logo color: score (most colorful prominent) or common (most common)")
	matugenIconFoldersCmd.Flags().String("tile-style", "tonal", "With --tile-color app, the tile chroma: tonal, content or neutral")
	matugenIconFoldersCmd.Flags().Int("tile-tone", -1, "With Dux Icons, the tile tone 0-100 (-1: the theme's own)")
	matugenIconFoldersCmd.Flags().Int("own-tone", -1, "With Dux Icons, the tone 0-100 of the pack's own icons (-1: the pack's default)")
	matugenIconFoldersCmd.Flags().String("file-style", "standard", "With Dux Icons, files and folders: standard (on the theme tile) or color (colored folders and file types)")
	matugenIconFoldersCmd.Flags().Bool("no-highlight", false, "With Dux Icons, draw the tiles without the lit rim inside their edge")
	matugenIconFoldersCmd.Flags().String("own-tile", "theme", "With Dux Icons in the color style, the Dux apps' tile: theme (the tile every app wears), deep (a deep tile under their light art) or auto (the pack's choice)")
	matugenIconFoldersCmd.Flags().Bool("no-initials", false, "With Dux Icons, leave an app whose icon is found nowhere without its letter on a tile")
	matugenIconFoldersCmd.Flags().Bool("shadow", false, "With Dux Icons, the 3D finish: tiles drawn a little smaller over a soft shadow")
	matugenIconFoldersCmd.Flags().Int("finish-strength", -1, "With Dux Icons, how strong the shading, highlight and shadow are and how frosted glass tiles are, 0-100 (-1: the pack's default)")
	matugenIconFoldersCmd.Flags().Bool("clear", false, "Remove every generated overlay and the state")
	matugenIconFoldersCmd.Flags().Bool("probe", false, "Report whether the icon theme can be recolored, without writing")
}

func buildMatugenOptions(cmd *cobra.Command) matugen.Options {
	stateDir, _ := cmd.Flags().GetString("state-dir")
	shellDir, _ := cmd.Flags().GetString("shell-dir")
	configDir, _ := cmd.Flags().GetString("config-dir")
	kind, _ := cmd.Flags().GetString("kind")
	value, _ := cmd.Flags().GetString("value")
	mode, _ := cmd.Flags().GetString("mode")
	iconTheme, _ := cmd.Flags().GetString("icon-theme")
	matugenType, _ := cmd.Flags().GetString("matugen-type")
	runUserTemplates, _ := cmd.Flags().GetBool("run-user-templates")
	stockColors, _ := cmd.Flags().GetString("stock-colors")
	syncModeWithPortal, _ := cmd.Flags().GetBool("sync-mode-with-portal")
	chromiumPolicy, _ := cmd.Flags().GetBool("chromium-policy")
	browserProfiles, _ := cmd.Flags().GetBool("browser-profiles")
	terminalsAlwaysDark, _ := cmd.Flags().GetBool("terminals-always-dark")
	terminalOpacity, _ := cmd.Flags().GetInt("terminal-opacity")
	terminalPalette, _ := cmd.Flags().GetString("terminal-palette")
	terminalColors, _ := cmd.Flags().GetString("terminal-colors")
	skipTemplates, _ := cmd.Flags().GetString("skip-templates")
	iconFolders, _ := cmd.Flags().GetBool("icon-folders")
	iconAppStyle, _ := cmd.Flags().GetString("icon-app-style")
	iconShape, _ := cmd.Flags().GetString("icon-shape")
	iconGradient, _ := cmd.Flags().GetBool("icon-gradient")
	iconTileColor, _ := cmd.Flags().GetString("icon-tile-color")
	iconColorSource, _ := cmd.Flags().GetString("icon-color-source")
	iconTileStyle, _ := cmd.Flags().GetString("icon-tile-style")
	iconTileTone, _ := cmd.Flags().GetInt("icon-tile-tone")
	iconOwnTone, _ := cmd.Flags().GetInt("icon-own-tone")
	iconFileStyle, _ := cmd.Flags().GetString("icon-file-style")
	iconNoHighlight, _ := cmd.Flags().GetBool("icon-no-highlight")
	iconOwnTile, _ := cmd.Flags().GetString("icon-own-tile")
	iconNoInitials, _ := cmd.Flags().GetBool("icon-no-initials")
	iconShadow, _ := cmd.Flags().GetBool("icon-shadow")
	iconFinishStrength, _ := cmd.Flags().GetInt("icon-finish-strength")
	contrast, _ := cmd.Flags().GetFloat64("contrast")
	sourceMode, _ := cmd.Flags().GetString("source-mode")
	seedColor, _ := cmd.Flags().GetString("seed-color")
	spec, _ := cmd.Flags().GetString("spec")
	surfaceTint, _ := cmd.Flags().GetString("surface-tint")

	return matugen.Options{
		StateDir:            stateDir,
		ShellDir:            shellDir,
		ConfigDir:           configDir,
		Kind:                kind,
		Value:               value,
		Mode:                matugen.ColorMode(mode),
		IconTheme:           iconTheme,
		MatugenType:         matugenType,
		Contrast:            contrast,
		RunUserTemplates:    runUserTemplates,
		StockColors:         stockColors,
		SyncModeWithPortal:  syncModeWithPortal,
		ChromiumPolicy:      chromiumPolicy,
		BrowserProfiles:     browserProfiles,
		TerminalsAlwaysDark: terminalsAlwaysDark,
		TerminalOpacity:     terminalOpacity,
		TerminalPalette:     terminalPalette,
		TerminalColors:      terminalColors,
		SkipTemplates:       skipTemplates,
		IconFolders:         iconFolders,
		IconAppStyle:        iconAppStyle,
		IconShape:           iconShape,
		IconGradient:        iconGradient,
		IconTileColor:       iconTileColor,
		IconColorSource:     iconColorSource,
		IconTileStyle:       iconTileStyle,
		IconTileTone:        iconTileTone,
		IconOwnTone:         iconOwnTone,
		IconFileStyle:       iconFileStyle,
		IconNoHighlight:     iconNoHighlight,
		IconOwnTile:         iconOwnTile,
		IconNoInitials:      iconNoInitials,
		IconShadow:          iconShadow,
		IconFinishStrength:  iconFinishStrength,
		SourceMode:          sourceMode,
		SeedColor:           seedColor,
		Spec:                spec,
		SurfaceTint:         surfaceTint,
	}
}

func runMatugenGenerate(cmd *cobra.Command, args []string) {
	opts := buildMatugenOptions(cmd)
	err := matugen.Run(opts)
	switch {
	case errors.Is(err, matugen.ErrNoChanges):
		os.Exit(2)
	case err != nil:
		log.Fatalf("Theme generation failed: %v", err)
	}
}

func runMatugenQueue(cmd *cobra.Command, args []string) {
	opts := buildMatugenOptions(cmd)
	wait, _ := cmd.Flags().GetBool("wait")
	timeout, _ := cmd.Flags().GetDuration("timeout")

	request := ipc.Request{
		ID:     1,
		Method: "matugen.queue",
		Params: map[string]any{
			"stateDir":            opts.StateDir,
			"shellDir":            opts.ShellDir,
			"configDir":           opts.ConfigDir,
			"kind":                opts.Kind,
			"value":               opts.Value,
			"mode":                opts.Mode,
			"iconTheme":           opts.IconTheme,
			"matugenType":         opts.MatugenType,
			"runUserTemplates":    opts.RunUserTemplates,
			"stockColors":         opts.StockColors,
			"syncModeWithPortal":  opts.SyncModeWithPortal,
			"chromiumPolicy":      opts.ChromiumPolicy,
			"browserProfiles":     opts.BrowserProfiles,
			"terminalsAlwaysDark": opts.TerminalsAlwaysDark,
			"terminalOpacity":     opts.TerminalOpacity,
			"terminalPalette":     opts.TerminalPalette,
			"terminalColors":      opts.TerminalColors,
			"skipTemplates":       opts.SkipTemplates,
			"iconFolders":         opts.IconFolders,
			"iconAppStyle":        opts.IconAppStyle,
			"iconShape":           opts.IconShape,
			"iconGradient":        opts.IconGradient,
			"iconTileColor":       opts.IconTileColor,
			"iconColorSource":     opts.IconColorSource,
			"iconTileStyle":       opts.IconTileStyle,
			"iconTileTone":        opts.IconTileTone,
			"iconOwnTone":         opts.IconOwnTone,
			"iconFileStyle":       opts.IconFileStyle,
			"iconNoHighlight":     opts.IconNoHighlight,
			"iconOwnTile":         opts.IconOwnTile,
			"iconNoInitials":      opts.IconNoInitials,
			"iconShadow":          opts.IconShadow,
			"iconFinishStrength":  opts.IconFinishStrength,
			"contrast":            opts.Contrast,
			"sourceMode":          opts.SourceMode,
			"seedColor":           opts.SeedColor,
			"spec":                opts.Spec,
			"surfaceTint":         opts.SurfaceTint,
			"wait":                wait,
		},
	}

	if !wait {
		if err := sendServerRequestFireAndForget(request); err != nil {
			log.Info("Server unavailable, running synchronously")
			err := matugen.Run(opts)
			switch {
			case errors.Is(err, matugen.ErrNoChanges):
				os.Exit(2)
			case err != nil:
				log.Fatalf("Theme generation failed: %v", err)
			}
			return
		}
		fmt.Println("Theme generation queued")
		return
	}

	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()

	resultCh := make(chan error, 1)
	go func() {
		resp, ok := tryServerRequest(request)
		if !ok {
			log.Info("Server unavailable, running synchronously")
			err := matugen.Run(opts)
			switch {
			case errors.Is(err, matugen.ErrNoChanges):
				resultCh <- matugen.ErrNoChanges
			case err != nil:
				resultCh <- err
			default:
				resultCh <- nil
			}
			return
		}
		if resp.Error != "" {
			resultCh <- fmt.Errorf("server error: %s", resp.Error)
			return
		}
		resultCh <- nil
	}()

	select {
	case err := <-resultCh:
		switch {
		case errors.Is(err, matugen.ErrNoChanges):
			os.Exit(2)
		case err != nil:
			log.Fatalf("Theme generation failed: %v", err)
		}
		fmt.Println("Theme generation completed")
	case <-ctx.Done():
		log.Fatalf("Timeout waiting for theme generation")
	}
}

func runMatugenCheck(cmd *cobra.Command, args []string) {
	checks := matugen.CheckTemplates(nil)
	data, err := json.Marshal(checks)
	if err != nil {
		log.Fatalf("Failed to marshal check results: %v", err)
	}
	fmt.Println(string(data))
}

func runMatugenPreview(cmd *cobra.Command, args []string) {
	sourceColor, _ := cmd.Flags().GetString("source-color")
	imagePath, _ := cmd.Flags().GetString("image")
	contrast, _ := cmd.Flags().GetFloat64("contrast")
	spec, _ := cmd.Flags().GetString("spec")
	previews, err := matugen.PreviewSchemes(sourceColor, contrast, imagePath, spec)
	if err != nil {
		log.Fatalf("Failed to generate Matugen previews: %v", err)
	}
	data, err := json.Marshal(previews)
	if err != nil {
		log.Fatalf("Failed to marshal Matugen previews: %v", err)
	}
	fmt.Println(string(data))
}

func runMatugenQtengine(cmd *cobra.Command, args []string) {
	configDir, _ := cmd.Flags().GetString("config-dir")
	iconTheme, _ := cmd.Flags().GetString("icon-theme")

	err := matugen.SyncQtengineConfigAt(configDir, iconTheme)
	if iconTheme == "" {
		matugen.SyncKdeWidgetStyle(configDir)
	}
	if errors.Is(err, matugen.ErrQtengineConfigReadOnly) {
		fmt.Println(err)
		os.Exit(2)
	}
	if err != nil {
		exitWithStdoutError(err)
	}
}

func runMatugenIconFolders(cmd *cobra.Command, args []string) {
	iconTheme, _ := cmd.Flags().GetString("icon-theme")
	mode, _ := cmd.Flags().GetString("mode")
	stateDir, _ := cmd.Flags().GetString("state-dir")
	clearAll, _ := cmd.Flags().GetBool("clear")
	probe, _ := cmd.Flags().GetBool("probe")
	appStyle, _ := cmd.Flags().GetString("app-style")
	shape, _ := cmd.Flags().GetString("shape")
	gradient, _ := cmd.Flags().GetBool("gradient")
	tileColor, _ := cmd.Flags().GetString("tile-color")
	colorSource, _ := cmd.Flags().GetString("color-source")
	tileStyle, _ := cmd.Flags().GetString("tile-style")
	tileTone, _ := cmd.Flags().GetInt("tile-tone")
	ownTone, _ := cmd.Flags().GetInt("own-tone")
	fileStyle, _ := cmd.Flags().GetString("file-style")
	noHighlight, _ := cmd.Flags().GetBool("no-highlight")
	ownTile, _ := cmd.Flags().GetString("own-tile")
	noInitials, _ := cmd.Flags().GetBool("no-initials")
	shadow, _ := cmd.Flags().GetBool("shadow")
	finishStrength, _ := cmd.Flags().GetInt("finish-strength")

	if stateDir == "" {
		stateDir = filepath.Join(utils.XDGCacheHome(), "dms")
	}
	opts := iconfolders.Options{
		StateDir: stateDir, IconTheme: iconTheme, Mode: mode, AppStyle: appStyle, Shape: shape, Gradient: gradient,
		TileColor: tileColor, ColorSource: colorSource, TileStyle: tileStyle, TileTone: tileTone, OwnTone: ownTone,
		FileStyle: fileStyle, NoHighlight: noHighlight, OwnTile: ownTile, NoInitials: noInitials,
		Shadow: shadow, FinishStrength: finishStrength,
	}
	out, err := iconFoldersResult(opts, clearAll, probe)
	if err != nil {
		log.Fatalf("Failed to update folder icons: %v", err)
	}
	fmt.Println(string(out))
}

// iconFoldersResult is the one stdout line the shell reads; a failure must leave stdout empty.
func iconFoldersResult(opts iconfolders.Options, clearAll, probe bool) ([]byte, error) {
	if probe {
		return json.Marshal(iconfolders.ProbeTheme(opts))
	}
	state, err := matugen.RunIconFolders(opts, clearAll)
	if err != nil {
		return nil, err
	}
	if state.Icons == nil {
		state.Icons = map[string]string{}
	}
	return json.Marshal(state)
}
