package matugen

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/dank16"
	"github.com/duxlabs-dev/dux-shell/core/internal/iconfolders"
	"github.com/duxlabs-dev/dux-shell/core/internal/lazyregexp"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/godbus/dbus/v5"
	"github.com/lucasb-eyer/go-colorful"
)

var ErrNoChanges = errors.New("no color changes")

type ColorMode string

const (
	ColorModeDark  ColorMode = "dark"
	ColorModeLight ColorMode = "light"
	ColorModeSmart ColorMode = "smart"
)

type TemplateKind int

const (
	TemplateKindNormal TemplateKind = iota
	TemplateKindTerminal
	TemplateKindGTK
	TemplateKindVSCode
	TemplateKindEmacs
)

type TemplateDef struct {
	ID                 string
	Commands           []string
	Flatpaks           []string
	ConfigDirs         []string
	ConfigFile         string
	FlatpakConfigDir   string // the app's config dir inside each flatpak's ~/.var/app/<id>
	Kind               TemplateKind
	RunUnconditionally bool
	RequiredEnv        string
}

var discordFlatpaks = []string{"com.discordapp.Discord", "com.discordapp.DiscordCanary"}

var templateRegistry = []TemplateDef{
	{ID: "gtk", Kind: TemplateKindGTK, RunUnconditionally: true},
	{ID: "niri", Commands: []string{"niri"}, ConfigFile: "niri.toml"},
	{ID: "hyprland", Commands: []string{"Hyprland"}, ConfigFile: "hyprland.toml"},
	{ID: "mangowc", Commands: []string{"mango"}, ConfigFile: "mangowc.toml", RequiredEnv: "MANGO_INSTANCE_SIGNATURE"},
	{ID: "umbriel", Commands: []string{"umbriel"}, ConfigFile: "umbriel.toml"},
	{ID: "qt5ct", Commands: []string{"qt5ct"}, ConfigFile: "qt5ct.toml"},
	{ID: "qt6ct", Commands: []string{"qt6ct"}, ConfigFile: "qt6ct.toml"},
	{ID: "fcitx5", Commands: []string{"fcitx5"}, ConfigDirs: []string{"fcitx5"}, ConfigFile: "fcitx5.toml"},
	{ID: "firefox", Commands: []string{"firefox", "librewolf", "floorp", "waterfox"}, Flatpaks: []string{"org.mozilla.firefox", "io.gitlab.librewolf-community", "one.ablaze.floorp", "net.waterfox.waterfox"}, ConfigFile: "firefox.toml"},
	{ID: "pywalfox", Commands: []string{"pywalfox"}, ConfigFile: "pywalfox.toml"},
	{ID: "zenbrowser", Commands: []string{"zen", "zen-browser", "zen-beta", "zen-twilight"}, Flatpaks: []string{"app.zen_browser.zen"}, ConfigFile: "zenbrowser.toml"},
	{ID: "vesktop", Commands: []string{"vesktop"}, Flatpaks: []string{"dev.vencord.Vesktop"}, ConfigDirs: []string{"vesktop"}, ConfigFile: "vesktop.toml", FlatpakConfigDir: "config"},
	{ID: "vencord", Commands: []string{"discord", "Discord", "discord-canary", "DiscordCanary"}, Flatpaks: discordFlatpaks, ConfigDirs: []string{"Vencord"}, ConfigFile: "vencord.toml", FlatpakConfigDir: "config"},
	{ID: "equicord", Flatpaks: discordFlatpaks, ConfigDirs: []string{"Equicord"}, ConfigFile: "equicord.toml", FlatpakConfigDir: "config"},
	{ID: "betterdiscord", Flatpaks: discordFlatpaks, ConfigDirs: []string{"BetterDiscord"}, ConfigFile: "betterdiscord.toml", FlatpakConfigDir: "config"},
	{ID: "equibop", Commands: []string{"equibop"}, ConfigDirs: []string{"equibop"}, ConfigFile: "equibop.toml"},
	{ID: "ghostty", Commands: []string{"ghostty"}, ConfigFile: "ghostty.toml", Kind: TemplateKindTerminal},
	{ID: "witty", Commands: []string{"witty"}, ConfigFile: "witty.toml", Kind: TemplateKindTerminal},
	{ID: "kitty", Commands: []string{"kitty"}, ConfigFile: "kitty.toml", Kind: TemplateKindTerminal},
	{ID: "foot", Commands: []string{"foot"}, ConfigFile: "foot.toml", Kind: TemplateKindTerminal},
	{ID: "alacritty", Commands: []string{"alacritty"}, ConfigFile: "alacritty.toml", Kind: TemplateKindTerminal},
	{ID: "wezterm", Commands: []string{"wezterm"}, ConfigFile: "wezterm.toml", Kind: TemplateKindTerminal},
	{ID: "nvim", Commands: []string{"nvim"}, ConfigFile: "neovim.toml", Kind: TemplateKindTerminal},
	{ID: "dgop", Commands: []string{"dgop"}, ConfigFile: "dgop.toml"},
	{ID: "kcolorscheme", ConfigFile: "kcolorscheme.toml", RunUnconditionally: true},
	{ID: "vscode", Kind: TemplateKindVSCode},
	{ID: "emacs", Commands: []string{"emacs"}, ConfigFile: "emacs.toml", Kind: TemplateKindEmacs},
	{ID: "zed", Commands: []string{"zed", "zeditor", "zedit"}, ConfigFile: "zed.toml"},
}

var (
	matugenVersionMu      sync.Mutex
	matugenVersionOK      bool
	matugenSupportsCOE    bool
	matugenIsV4           bool
	matugenIsV42          bool
	matugenSupportsPrefer bool
	matugenVersionStr     string
)

type Options struct {
	StateDir            string
	ShellDir            string
	ConfigDir           string
	Kind                string
	Value               string
	Mode                ColorMode
	IconTheme           string
	MatugenType         string
	Contrast            float64
	SourceMode          string
	SeedColor           string
	Spec                string
	SurfaceTint         string // off, low, default or high; SpecDMS only
	RunUserTemplates    bool
	ColorsOnly          bool
	StockColors         string
	SyncModeWithPortal  bool
	ChromiumPolicy      bool
	BrowserProfiles     bool
	TerminalsAlwaysDark bool
	TerminalOpacity     int
	TerminalPalette     string
	TerminalColors      string
	SkipTemplates       string
	IconFolders         bool
	IconAppStyle        string // color, tinted, themed, monochrome or glass
	IconShape           string
	IconGradient        bool
	IconTileColor       string // theme, app, edge or ring
	IconColorSource     string
	IconTileStyle       string
	IconTileTone        int    // HCT tone 0–100; -1 keeps the theme's own
	IconOwnTone         int    // HCT tone 0–100; -1 keeps the pack's default
	IconFileStyle       string // standard or color
	IconNoHighlight     bool
	IconOwnTile         string // auto, deep or theme
	IconNoInitials      bool
	IconShadow          bool
	IconFinishStrength  int // 0–100; -1 keeps the pack's default
	AppChecker          utils.AppChecker

	smartVariant              string
	asyncBrowsers             bool // set by the queue, whose daemon outlives the run
	browserDark, browserLight string
}

type ColorsOutput struct {
	Colors struct {
		Dark  map[string]string `json:"dark"`
		Light map[string]string `json:"light"`
	} `json:"colors"`
}

type SchemeColors struct {
	Primary   string `json:"primary"`
	Secondary string `json:"secondary"`
	Tertiary  string `json:"tertiary"`
}

type SchemePreview struct {
	Dark  SchemeColors `json:"dark"`
	Light SchemeColors `json:"light"`
}

func schemeColors(output, mode string) SchemeColors {
	return SchemeColors{
		Primary:   extractMatugenColor(output, "primary", mode),
		Secondary: extractMatugenColor(output, "secondary", mode),
		Tertiary:  extractMatugenColor(output, "tertiary", mode),
	}
}

func nestedSchemeColors(colors, mode string) SchemeColors {
	return SchemeColors{
		Primary:   extractNestedColor(colors, "primary", mode),
		Secondary: extractNestedColor(colors, "secondary", mode),
		Tertiary:  extractNestedColor(colors, "tertiary", mode),
	}
}

const schemeSmart = "scheme-smart"

var previewSchemeTypes = []string{
	"scheme-tonal-spot",
	"scheme-vibrant",
	"scheme-content",
	"scheme-expressive",
	"scheme-fidelity",
	"scheme-fruit-salad",
	"scheme-monochrome",
	"scheme-neutral",
	"scheme-rainbow",
}

func PreviewSchemes(sourceColor string, contrast float64, imagePath, spec string) (map[string]SchemePreview, error) {
	if sourceColor == "" {
		return nil, fmt.Errorf("source color is required")
	}

	previews := make(map[string]SchemePreview, len(previewSchemeTypes)+1)
	for _, schemeType := range previewSchemeTypes {
		preview, err := previewScheme(sourceColor, schemeType, contrast, spec)
		if err != nil {
			return nil, err
		}
		previews[schemeType] = preview
	}

	smart, err := previewScheme(sourceColor, previewSmartVariant(imagePath), contrast, Spec2021)
	if err != nil {
		return nil, err
	}
	previews[schemeSmart] = smart
	return previews, nil
}

func previewScheme(sourceColor, schemeType string, contrast float64, spec string) (SchemePreview, error) {
	if UsesSpecGenerator(spec, schemeType) {
		colors, err := GenerateSpecColors(sourceColor, schemeType, contrast, ColorModeDark, spec, "")
		if err != nil {
			return SchemePreview{}, fmt.Errorf("preview %s: %w", schemeType, err)
		}
		return SchemePreview{Dark: nestedSchemeColors(colors, "dark"), Light: nestedSchemeColors(colors, "light")}, nil
	}
	run, err := runMatugenDryRun(&Options{
		Kind:        "hex",
		Value:       sourceColor,
		Mode:        ColorModeDark,
		MatugenType: schemeType,
		Contrast:    contrast,
	})
	if err != nil {
		return SchemePreview{}, fmt.Errorf("preview %s: %w", schemeType, err)
	}
	preview := SchemePreview{Dark: schemeColors(run.json, "dark"), Light: schemeColors(run.json, "light")}
	if preview.Dark.Primary == "" || preview.Light.Primary == "" {
		return SchemePreview{}, fmt.Errorf("preview %s: primary colors missing from matugen output", schemeType)
	}
	return preview, nil
}

// The source color already is the build's seed, so only the variant comes from the image.
func previewSmartVariant(imagePath string) string {
	const fallback = "scheme-tonal-spot"
	if imagePath == "" || !SupportsSmart() {
		return fallback
	}
	opts := &Options{Kind: "image", Value: imagePath, Mode: ColorModeDark, MatugenType: schemeSmart}
	_, cleanup, err := stageImageSource(opts)
	if err != nil {
		log.Warnf("Smart scheme preview failed falling back to tonal-spot: %v", err)
		return fallback
	}
	defer cleanup()
	run, err := runMatugenDryRun(opts)
	if err != nil {
		log.Warnf("Smart scheme preview failed falling back to tonal-spot: %v", err)
		return fallback
	}
	if run.smartVariant == "" {
		log.Warn("Smart scheme preview falling back to tonal-spot: matugen did not report a variant")
		return fallback
	}
	return run.smartVariant
}

func (o *Options) renderType() string {
	if o.MatugenType == schemeSmart && o.smartVariant != "" {
		return o.smartVariant
	}
	return o.MatugenType
}

func (o *Options) ColorsOutput() string {
	return filepath.Join(o.StateDir, "dms-colors.json")
}

func (o *Options) colorsStaging() string {
	return o.ColorsOutput() + ".tmp"
}

func (o *Options) ShouldSkipTemplate(name string) bool {
	if o.SkipTemplates == "" {
		return false
	}
	for skip := range strings.SplitSeq(o.SkipTemplates, ",") {
		if strings.TrimSpace(skip) == name {
			return true
		}
	}
	return false
}

func acquireMatugenLock(stateDir string) (*os.File, error) {
	f, err := os.OpenFile(filepath.Join(stateDir, "matugen.lock"), os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return nil, fmt.Errorf("failed to open matugen lock: %w", err)
	}

	deadline := time.Now().Add(45 * time.Second)
	for {
		switch err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err {
		case nil:
			return f, nil
		case syscall.EWOULDBLOCK:
			if time.Now().After(deadline) {
				f.Close()
				return nil, fmt.Errorf("timed out waiting for matugen lock")
			}
			time.Sleep(100 * time.Millisecond)
		default:
			f.Close()
			return nil, fmt.Errorf("failed to lock matugen: %w", err)
		}
	}
}

func releaseMatugenLock(f *os.File) {
	if f == nil {
		return
	}
	_ = syscall.Flock(int(f.Fd()), syscall.LOCK_UN)
	f.Close()
}

func Run(opts Options) error {
	if opts.StateDir == "" {
		return fmt.Errorf("state-dir is required")
	}
	if opts.ShellDir == "" {
		return fmt.Errorf("shell-dir is required")
	}
	if opts.ConfigDir == "" {
		return fmt.Errorf("config-dir is required")
	}
	if opts.Kind == "" {
		return fmt.Errorf("kind is required")
	}
	if opts.Value == "" {
		return fmt.Errorf("value is required")
	}
	if opts.Mode == "" {
		opts.Mode = ColorModeDark
	}
	if opts.MatugenType == "" {
		opts.MatugenType = "scheme-tonal-spot"
	}
	if opts.IconTheme == "" {
		opts.IconTheme = "System Default"
	}
	if opts.AppChecker == nil {
		opts.AppChecker = utils.DefaultAppChecker{}
	}

	if err := os.MkdirAll(opts.StateDir, 0o755); err != nil {
		return fmt.Errorf("failed to create state dir: %w", err)
	}

	lock, err := acquireMatugenLock(opts.StateDir)
	if err != nil {
		return err
	}
	// Registered first so it runs after the lock is released: a password prompt must not hold it.
	defer syncBrowsers(&opts)
	defer releaseMatugenLock(lock)

	log.Infof("Building theme: %s %s (%s)", opts.Kind, opts.Value, opts.Mode)

	changed, buildErr := buildOnce(&opts)
	if buildErr != nil {
		return buildErr
	}

	if opts.SyncModeWithPortal {
		syncColorScheme(opts.Mode)
	}

	if !changed {
		log.Info("No color changes detected, skipping refresh")
		return ErrNoChanges
	}

	log.Info("Done")
	return nil
}

func buildOnce(opts *Options) (bool, error) {
	defer os.Remove(opts.colorsStaging())

	flags, err := detectMatugenVersion()
	if err != nil {
		return false, err
	}
	sourceImage, cleanup, err := stageImageSource(opts)
	if err != nil {
		return false, err
	}
	defer cleanup()
	seeds := loadSeedCache(opts.StateDir)
	if hasUserConfig(opts) {
		seeds.userConfig = userConfigSection(opts)
	}
	smartRun, err := resolveSmartMode(opts, seeds, sourceImage, flags)
	if err != nil {
		return false, err
	}
	smartRun = resolveSmartVariant(opts, seeds, sourceImage, flags.version, smartRun)

	tmpDir, err := os.MkdirTemp("", "matugen-templates-*")
	if err != nil {
		return false, fmt.Errorf("failed to create temp dir: %w", err)
	}
	defer os.RemoveAll(tmpDir)

	oldColors, _ := os.ReadFile(opts.ColorsOutput())

	var primaryDark, primaryLight, surfaceDark, surfaceLight, containerDark, containerLight string
	var browserDark, browserLight string
	var dank16JSON string
	var importArgs, args []string

	if opts.StockColors == "" && opts.SeedColor != "" {
		seed, err := NormalizeHexColor(opts.SeedColor)
		if err != nil {
			return false, err
		}
		log.Infof("Seed color override: %s -> %s", opts.Value, seed)
		opts.Kind = "hex"
		opts.Value = seed
		opts.SourceMode = SourceModeDominant
	}

	if opts.StockColors == "" && opts.Kind == "image" && opts.SourceMode == SourceModeColorful {
		seed, err := seeds.resolve(sourceImage, opts.SourceMode, flags.version, func() (string, error) {
			return ExtractSourceColor(opts.Value)
		})
		if err != nil {
			log.Warnf("Colorful source extraction failed for %s, using matugen's own: %v", opts.Value, err)
		} else {
			log.Infof("Colorful source color: %s -> %s", opts.Value, seed)
			opts.Kind = "hex"
			opts.Value = seed
		}
	}

	if opts.StockColors != "" {
		log.Info("Using stock/custom theme colors with matugen base")
		primaryDark = extractNestedColor(opts.StockColors, "primary", "dark")
		primaryLight = extractNestedColor(opts.StockColors, "primary", "light")
		surfaceDark = extractNestedColor(opts.StockColors, "surface", "dark")
		surfaceLight = extractNestedColor(opts.StockColors, "surface", "light")
		containerDark = extractNestedColor(opts.StockColors, "primary_container", "dark")
		containerLight = extractNestedColor(opts.StockColors, "primary_container", "light")
		browserDark = extractNestedColor(opts.StockColors, "surface_container", "dark")
		browserLight = extractNestedColor(opts.StockColors, "surface_container", "light")

		if primaryDark == "" {
			return false, fmt.Errorf("failed to extract primary dark from stock colors")
		}
		if primaryLight == "" {
			primaryLight = primaryDark
		}

		dank16JSON = generateDank16Variants(primaryDark, primaryLight, surfaceDark, surfaceLight, containerDark, containerLight, opts.Mode, "", themePalettes{})
		dank16TermJSON := generateDank16Variants(primaryDark, primaryLight, surfaceDark, surfaceLight, containerDark, containerLight, opts.Mode, opts.TerminalPalette, parseTerminalColors(opts.TerminalColors))
		importData := fmt.Sprintf(`{"colors": %s, "dank16": %s, "dank16term": %s}`, opts.StockColors, dank16JSON, dank16TermJSON)
		importArgs = []string{"--import-json-string", importData}

		log.Info("Running matugen color hex with stock color overrides")
		args = []string{"color", "hex", primaryDark, "-m", string(opts.Mode), "-t", opts.MatugenType}
	} else {
		log.Infof("Using dynamic theme from %s: %s", opts.Kind, opts.Value)

		if opts.Kind == "image" {
			seed, err := seeds.resolve(sourceImage, opts.SourceMode, flags.version, func() (string, error) {
				if seed, err := matugenSeed(smartRun.json); err == nil {
					return seed, nil
				}
				run, err := runMatugenDryRun(opts)
				if err != nil {
					return "", err
				}
				return matugenSeed(run.json)
			})
			if err != nil {
				log.Warnf("Seed resolution failed for %s, running matugen on the image: %v", sourceImage, err)
			} else {
				log.Infof("Seed color: %s -> %s", sourceImage, seed)
				opts.Kind = "hex"
				opts.Value = seed
			}
		}

		run, err := runMatugenDryRun(opts)
		if err != nil {
			return false, fmt.Errorf("matugen dry-run failed: %w", err)
		}
		matJSON := run.json

		// The 2025 spec is generated here from the seed matugen settled on and
		// overrides matugen's own roles through the import, so templates,
		// {{image}} and the user's own config keep working unchanged.
		var specColors string
		if UsesSpecGenerator(opts.Spec, opts.MatugenType) {
			seed := opts.Value
			if opts.Kind != "hex" {
				seed = extractMatugenColor(matJSON, "source_color", "dark")
			}
			specColors, err = GenerateSpecColors(seed, opts.MatugenType, opts.Contrast, opts.Mode, opts.Spec, opts.SurfaceTint)
			if err != nil {
				return false, fmt.Errorf("spec %s palette failed: %w", opts.Spec, err)
			}
		}

		extract := func(role, mode string) string {
			if specColors != "" {
				return extractNestedColor(specColors, role, mode)
			}
			return extractMatugenColor(matJSON, role, mode)
		}
		primaryDark = extract("primary", "dark")
		primaryLight = extract("primary", "light")
		surfaceDark = extract("surface", "dark")
		surfaceLight = extract("surface", "light")
		containerDark = extract("primary_container", "dark")
		containerLight = extract("primary_container", "light")
		browserDark = extract("surface_container", "dark")
		browserLight = extract("surface_container", "light")

		if primaryDark == "" {
			return false, fmt.Errorf("failed to extract primary color")
		}
		if primaryLight == "" {
			primaryLight = primaryDark
		}

		dank16JSON = generateDank16Variants(primaryDark, primaryLight, surfaceDark, surfaceLight, containerDark, containerLight, opts.Mode, "", themePalettes{})
		// The terminal palette only reaches the terminal templates; editor themes and user templates keep dank16.
		dank16Term := paletteInjection{Namespace: "dank16term", JSON: generateDank16Variants(primaryDark, primaryLight, surfaceDark, surfaceLight, containerDark, containerLight, opts.Mode, opts.TerminalPalette, themePalettes{})}
		injections := append([]paletteInjection{dank16Term}, InjectedPalettes(opts.ConfigDir, sourceImage, opts.Mode)...)
		importArgs = []string{"--import-json-string", buildImportData(dank16JSON, sourceImage, specColors, injections)}

		log.Infof("Running matugen %s with dank16 injection", opts.Kind)
		switch opts.Kind {
		case "hex":
			args = []string{"color", "hex", opts.Value}
		default:
			args = []string{opts.Kind, opts.Value}
		}
		args = append(args, "-m", string(opts.Mode), "-t", opts.renderType())
	}
	args = appendContrastArg(args, opts.Contrast)
	args = append(args, importArgs...)

	changed, err := renderColors(opts, args, tmpDir, oldColors)
	if err != nil {
		return false, err
	}
	if opts.ColorsOnly {
		return changed, nil
	}
	if err := renderTemplates(opts, args, tmpDir); err != nil {
		return false, err
	}
	signalTerminals(opts)
	opts.browserDark, opts.browserLight = browserDark, browserLight

	// Before the gate: a newly picked icon theme needs its overlay even when the colors did not move.
	iconTheme, regenerated := syncIconFolders(opts)
	syncQtengine := func() {
		// qtengine points at the .colors file kcolorscheme writes, so it is skipped along with it.
		if opts.ShouldSkipTemplate("qtengine") || opts.ShouldSkipTemplate("kcolorscheme") || !QtengineActive() {
			return
		}
		if err := SyncQtengineConfigAt(opts.ConfigDir, iconTheme); err != nil {
			log.Warnf("Failed to sync qtengine config: %v", err)
		}
	}
	if !changed {
		if regenerated {
			syncQtengine()
		}
		return false, nil
	}

	if isDMSGTKActive(opts.ConfigDir) {
		switch opts.Mode {
		case ColorModeLight:
			syncAccentColor(primaryLight)
		default:
			syncAccentColor(primaryDark)
		}
		// Switch the mode before pulsing so apps following it never show the new
		// colors in the old mode; the pulse reaches apps that pin their own scheme
		if opts.SyncModeWithPortal {
			syncColorScheme(opts.Mode)
		}
		pulseReducedMotion()
		refreshGTKColorScheme()
	}

	if isDMSKDEColorSchemeActive(opts.ConfigDir) {
		applyKDEColorScheme(opts.Mode)
	}

	if !opts.ShouldSkipTemplate("qt6ct") && appExists(opts.AppChecker, []string{"qt6ct"}, nil) {
		refreshQt6ct()
	}

	syncQtengine()

	if !opts.ShouldSkipTemplate("fcitx5") && appExists(opts.AppChecker, []string{"fcitx5"}, nil) {
		refreshFcitx5()
	}

	return true, nil
}

// Chromium builds its frame from the policy color and picks light or dark from it, so it gets the surface.
func syncBrowsers(opts *Options) {
	if opts.browserDark == "" {
		return
	}
	syncGeckoProfiles(opts)
	color := opts.browserDark
	if opts.Mode == ColorModeLight {
		color = opts.browserLight
	}
	queueChromiumPolicy(opts.asyncBrowsers, opts.ChromiumPolicy, opts.AppChecker, color)
}

// RunIconFolders takes the run lock so it lands after a run in flight, whose options may be stale.
func RunIconFolders(opts iconfolders.Options, clearAll bool) (iconfolders.State, error) {
	if opts.StateDir == "" {
		return iconfolders.State{}, fmt.Errorf("state-dir is required")
	}
	if err := os.MkdirAll(opts.StateDir, 0o755); err != nil {
		return iconfolders.State{}, fmt.Errorf("failed to create state dir: %w", err)
	}
	lock, err := acquireMatugenLock(opts.StateDir)
	if err != nil {
		return iconfolders.State{}, err
	}
	defer releaseMatugenLock(lock)

	if clearAll {
		return iconfolders.State{}, iconfolders.Clear(opts)
	}
	return iconfolders.Apply(opts)
}

func syncIconFolders(opts *Options) (string, bool) {
	// Without folder colors, leave any overlay alone: a script may run while the shell has it applied.
	if !opts.IconFolders {
		return opts.IconTheme, false
	}

	before := iconfolders.ReadState(opts.StateDir).Applied
	state, err := iconfolders.Apply(opts.iconFolderOptions())
	if err != nil {
		log.Warnf("Failed to recolor folder icons: %v", err)
	}
	if state.Applied == "" {
		return opts.IconTheme, false
	}
	if state.Applied != before {
		log.Infof("Folder icons recolored: %s", state.Applied)
	}
	return state.Applied, state.Applied != before
}

func (opts *Options) iconFolderOptions() iconfolders.Options {
	return iconfolders.Options{
		StateDir:       opts.StateDir,
		IconTheme:      opts.IconTheme,
		Mode:           string(opts.Mode),
		AppStyle:       opts.IconAppStyle,
		Shape:          opts.IconShape,
		Gradient:       opts.IconGradient,
		TileColor:      opts.IconTileColor,
		ColorSource:    opts.IconColorSource,
		TileStyle:      opts.IconTileStyle,
		TileTone:       opts.IconTileTone,
		OwnTone:        opts.IconOwnTone,
		FileStyle:      opts.IconFileStyle,
		NoHighlight:    opts.IconNoHighlight,
		OwnTile:        opts.IconOwnTile,
		NoInitials:     opts.IconNoInitials,
		Shadow:         opts.IconShadow,
		FinishStrength: opts.IconFinishStrength,
	}
}

// persistColorsStateCopy writes the committed colors file to the XDG state dir
// as a durable copy for greeters, which read it before any user session exists
// (see dux-greeter issue #48: user caches can be volatile, e.g. tmpfs mounts).
func persistColorsStateCopy(data []byte) {
	stateDir := filepath.Join(utils.XDGStateHome(), "dms")
	if err := os.MkdirAll(stateDir, 0o755); err != nil {
		log.Warnf("matugen: failed to create state dir for colors copy: %v", err)
		return
	}
	target := filepath.Join(stateDir, "dms-colors.json")
	tmp := target + ".tmp"
	if err := os.WriteFile(tmp, data, 0o644); err != nil {
		log.Warnf("matugen: failed to write colors state copy: %v", err)
		return
	}
	if err := os.Rename(tmp, target); err != nil {
		log.Warnf("matugen: failed to commit colors state copy: %v", err)
	}
}

// The shell only needs dms-colors.json, so it is rendered and committed on its own before the template pass.
func renderColors(opts *Options, args []string, tmpDir string, oldColors []byte) (bool, error) {
	colorsOpts := *opts
	colorsOpts.ColorsOnly = true
	cfgPath, err := writeMergedConfig(&colorsOpts, tmpDir, "colors.toml")
	if err != nil {
		return false, err
	}
	if err := runMatugen(append(slices.Clone(args), "-c", cfgPath), opts.SourceMode); err != nil {
		return false, err
	}
	newColors, err := os.ReadFile(opts.colorsStaging())
	if err != nil {
		return false, fmt.Errorf("matugen did not produce colors output: %w", err)
	}
	if bytes.Equal(oldColors, newColors) && len(oldColors) > 0 {
		return false, nil
	}
	if err := os.Rename(opts.colorsStaging(), opts.ColorsOutput()); err != nil {
		return false, fmt.Errorf("failed to commit colors output: %w", err)
	}
	persistColorsStateCopy(newColors)
	return true, nil
}

func renderTemplates(opts *Options, args []string, tmpDir string) error {
	cfgPath, err := writeMergedConfig(opts, tmpDir, "templates.toml")
	if err != nil {
		return err
	}
	return runMatugen(append(slices.Clone(args), "-c", cfgPath), opts.SourceMode)
}

func writeMergedConfig(opts *Options, tmpDir, name string) (string, error) {
	cfgFile, err := os.Create(filepath.Join(tmpDir, name))
	if err != nil {
		return "", fmt.Errorf("failed to create temp config: %w", err)
	}
	defer cfgFile.Close()
	if err := buildMergedConfig(opts, cfgFile, tmpDir); err != nil {
		return "", fmt.Errorf("failed to build config: %w", err)
	}
	return cfgFile.Name(), nil
}

func appendContrastArg(args []string, contrast float64) []string {
	if contrast == 0 {
		return args
	}
	return append(args, "--contrast", strconv.FormatFloat(contrast, 'f', -1, 64))
}

// buildImportData is the JSON passed to matugen's --import-json-string. image is
// set only when the source was rewritten from a wallpaper to a hex color, where
// matugen leaves {{image}} unset and templates using it would render "Null".
// colors, when set, is a full role map that replaces matugen's own palette.
// Each injection is exposed under its own namespace (e.g. {{mypalette.color0}}),
// skipping any name already emitted so the object stays valid.
func buildImportData(dank16JSON, image, colors string, injections []paletteInjection) string {
	fields := []string{fmt.Sprintf(`"dank16": %s`, dank16JSON)}
	if image != "" {
		path, _ := json.Marshal(image)
		fields = append(fields, fmt.Sprintf(`"image": %s`, path))
	}
	if colors != "" {
		fields = append(fields, fmt.Sprintf(`"colors": %s`, colors))
	}
	seen := map[string]bool{"dank16": true, "image": true, "colors": true}
	for _, inj := range injections {
		if inj.Namespace == "" || inj.JSON == "" || seen[inj.Namespace] {
			continue
		}
		seen[inj.Namespace] = true
		nsKey, _ := json.Marshal(inj.Namespace)
		fields = append(fields, fmt.Sprintf(`%s: %s`, nsKey, inj.JSON))
	}
	return "{" + strings.Join(fields, ", ") + "}"
}

const emptyConfigSection = "[config]\n\n"

func hasUserConfig(opts *Options) bool {
	return strings.TrimSpace(userConfigSection(opts)) != strings.TrimSpace(emptyConfigSection)
}

func userConfigSection(opts *Options) string {
	if !opts.RunUserTemplates || opts.ConfigDir == "" {
		return emptyConfigSection
	}
	data, err := os.ReadFile(filepath.Join(opts.ConfigDir, "matugen", "config.toml"))
	if err != nil {
		return emptyConfigSection
	}
	section := extractTOMLSection(string(data), "[config]", "\n[templates")
	if section == "" {
		return emptyConfigSection
	}
	return section + "\n"
}

func buildMergedConfig(opts *Options, cfgFile *os.File, tmpDir string) error {
	cfgFile.WriteString(userConfigSection(opts))

	baseConfigPath := filepath.Join(opts.ShellDir, "matugen", "configs", "base.toml")
	if data, err := os.ReadFile(baseConfigPath); err == nil {
		content := string(data)
		lines := strings.SplitSeq(content, "\n")
		for line := range lines {
			if strings.TrimSpace(line) == "[config]" {
				continue
			}
			cfgFile.WriteString(substituteVars(line, opts.ShellDir) + "\n")
		}
		cfgFile.WriteString("\n")
	}

	fmt.Fprintf(cfgFile, `[templates.dank]
input_path = '%s/matugen/templates/dank.json'
output_path = '%s'

`, opts.ShellDir, opts.colorsStaging())

	if opts.ColorsOnly {
		return nil
	}

	homeDir, _ := os.UserHomeDir()
	for _, tmpl := range templateRegistry {
		if opts.ShouldSkipTemplate(tmpl.ID) {
			continue
		}
		if !templateSessionActive(tmpl) {
			continue
		}

		switch tmpl.Kind {
		case TemplateKindGTK:
			appendConfig(opts, cfgFile, nil, nil, nil, "gtk.toml")
		case TemplateKindTerminal:
			appendTerminalConfig(opts, cfgFile, tmpDir, tmpl.Commands, tmpl.Flatpaks, tmpl.ConfigFile)
		case TemplateKindVSCode:
			for _, editor := range vscodeEditors {
				appendVSCodeConfig(cfgFile, editor.name, editor.extensionsDir(homeDir), opts.ShellDir)
			}
		case TemplateKindEmacs:
			if utils.EmacsConfigDir() != "" {
				appendConfig(opts, cfgFile, tmpl.Commands, tmpl.Flatpaks, tmpl.ConfigDirs, tmpl.ConfigFile)
			}
		default:
			if tmpl.FlatpakConfigDir == "" {
				appendConfig(opts, cfgFile, tmpl.Commands, tmpl.Flatpaks, tmpl.ConfigDirs, tmpl.ConfigFile)
				continue
			}
			if tmpl.Commands != nil || configDirExists(tmpl.ConfigDirs) {
				appendConfig(opts, cfgFile, tmpl.Commands, nil, tmpl.ConfigDirs, tmpl.ConfigFile)
			}
			for _, configPath := range flatpakConfigPaths(opts.AppChecker, tmpl) {
				appendFlatpakConfig(opts, cfgFile, tmpl.ConfigFile, configPath)
			}
		}
	}

	for _, section := range userTemplateSections(opts) {
		cfgFile.WriteString(pinSmartTemplates(section, opts.smartVariant) + "\n")
	}

	return nil
}

func userTemplateSections(opts *Options) []string {
	var sections []string
	if opts.RunUserTemplates {
		if data, err := os.ReadFile(filepath.Join(opts.ConfigDir, "matugen", "config.toml")); err == nil {
			if section := extractTOMLSection("\n"+string(data), "\n[templates", "\n[config]"); section != "" {
				sections = append(sections, section)
			}
		}
	}

	pluginConfigDir := filepath.Join(opts.ConfigDir, "matugen", "dms", "configs")
	entries, err := os.ReadDir(pluginConfigDir)
	if err != nil {
		return sections
	}
	for _, entry := range entries {
		if !strings.HasSuffix(entry.Name(), ".toml") {
			continue
		}
		if data, err := os.ReadFile(filepath.Join(pluginConfigDir, entry.Name())); err == nil {
			sections = append(sections, string(data))
		}
	}
	return sections
}

var smartTemplateRe = lazyregexp.New(`(\btype\s*=\s*)["']SchemeSmart["']`)

// matugen cannot resolve SchemeSmart once the wallpaper has become a hex seed.
func pinSmartTemplates(section, variant string) string {
	if variant == "" {
		return section
	}
	name := ""
	for word := range strings.SplitSeq(variant, "-") {
		name += strings.ToUpper(word[:1]) + word[1:]
	}
	return smartTemplateRe().ReplaceAllString(section, `${1}"`+name+`"`)
}

func wantsSmartVariant(opts *Options) bool {
	if opts.MatugenType == schemeSmart {
		return true
	}
	return !opts.ColorsOnly && slices.ContainsFunc(userTemplateSections(opts), smartTemplateRe().MatchString)
}

func appendConfig(
	opts *Options,
	cfgFile *os.File,
	checkCmd []string,
	checkFlatpaks []string,
	checkConfigDirs []string,
	fileName string,
) {
	appendConfigContent(opts, cfgFile, checkCmd, checkFlatpaks, checkConfigDirs, fileName, "")
}

func appendFlatpakConfig(opts *Options, cfgFile *os.File, fileName, configPath string) {
	appendConfigContent(opts, cfgFile, nil, nil, nil, fileName, configPath)
}

// Only flatpaks that already hold the app's dir, so plain Discord never gets a Vencord dir.
func flatpakConfigPaths(checker utils.AppChecker, tmpl TemplateDef) []string {
	home, err := os.UserHomeDir()
	if err != nil {
		return nil
	}
	var paths []string
	for _, id := range tmpl.Flatpaks {
		if !checker.FlatpakExists(id) {
			continue
		}
		configPath := id + "/" + tmpl.FlatpakConfigDir
		for _, dir := range tmpl.ConfigDirs {
			info, err := os.Stat(filepath.Join(home, ".var", "app", configPath, dir))
			if err == nil && info.IsDir() {
				paths = append(paths, configPath)
				break
			}
		}
	}
	return paths
}

func appendConfigContent(
	opts *Options,
	cfgFile *os.File,
	checkCmd []string,
	checkFlatpaks []string,
	checkConfigDirs []string,
	fileName string,
	flatpakConfigPath string,
) {
	configPath := filepath.Join(opts.ShellDir, "matugen", "configs", fileName)
	if _, err := os.Stat(configPath); err != nil {
		return
	}
	if !appExists(opts.AppChecker, checkCmd, checkFlatpaks) && !configDirExists(checkConfigDirs) {
		log.Debugf("Skipping template %s: app not detected", strings.TrimSuffix(fileName, ".toml"))
		return
	}
	data, err := os.ReadFile(configPath)
	if err != nil {
		return
	}
	content := string(data)
	if flatpakConfigPath != "" {
		content = strings.ReplaceAll(content, "'CONFIG_DIR/", "'FLATPAK_CONFIG_DIR/"+flatpakConfigPath+"/")
		lines := strings.Split(content, "\n")
		for i, line := range lines {
			if strings.HasPrefix(line, "[templates.") && strings.HasSuffix(line, "]") {
				lines[i] = strings.TrimSuffix(line, "]") + "-flatpak-" + flatpakSectionSuffix(flatpakConfigPath) + "]"
			}
		}
		content = strings.Join(lines, "\n")
	}
	cfgFile.WriteString(substituteVars(content, opts.ShellDir))
	cfgFile.WriteString("\n")
}

func flatpakSectionSuffix(configPath string) string {
	id, _, _ := strings.Cut(configPath, "/")
	return strings.ToLower(strings.ReplaceAll(id, ".", "-"))
}

func appendTerminalConfig(opts *Options, cfgFile *os.File, tmpDir string, checkCmd []string, checkFlatpaks []string, fileName string) {
	configPath := filepath.Join(opts.ShellDir, "matugen", "configs", fileName)
	if _, err := os.Stat(configPath); err != nil {
		return
	}
	if !appExists(opts.AppChecker, checkCmd, checkFlatpaks) {
		log.Debugf("Skipping template %s: app not detected", strings.TrimSuffix(fileName, ".toml"))
		return
	}
	data, err := os.ReadFile(configPath)
	if err != nil {
		return
	}

	content := string(data)

	if !opts.TerminalsAlwaysDark && !terminalOpacityManaged(opts) {
		cfgFile.WriteString(substituteVars(content, opts.ShellDir))
		cfgFile.WriteString("\n")
		return
	}

	lines := strings.SplitSeq(content, "\n")
	for line := range lines {
		if !strings.Contains(line, "input_path") || !strings.Contains(line, "SHELL_DIR/matugen/templates/") {
			continue
		}

		start := strings.Index(line, "'SHELL_DIR/matugen/templates/")
		if start == -1 {
			continue
		}
		end := strings.Index(line[start+1:], "'")
		if end == -1 {
			continue
		}
		templateName := line[start+len("'SHELL_DIR/matugen/templates/") : start+1+end]
		origPath := filepath.Join(opts.ShellDir, "matugen", "templates", templateName)

		origData, err := os.ReadFile(origPath)
		if err != nil {
			continue
		}

		modified := applyTerminalTemplate(templateName, string(origData), opts)
		tmpPath := filepath.Join(tmpDir, templateName)
		if err := os.WriteFile(tmpPath, []byte(modified), 0o644); err != nil {
			continue
		}

		content = strings.ReplaceAll(content,
			fmt.Sprintf("'SHELL_DIR/matugen/templates/%s'", templateName),
			fmt.Sprintf("'%s'", tmpPath))
	}

	cfgFile.WriteString(substituteVars(content, opts.ShellDir))
	cfgFile.WriteString("\n")
}

func terminalOpacityManaged(opts *Options) bool {
	return opts.TerminalOpacity >= 1 && opts.TerminalOpacity <= 100
}

func applyTerminalTemplate(name, content string, opts *Options) string {
	if opts.TerminalsAlwaysDark {
		content = strings.ReplaceAll(content, ".default.", ".dark.")
	}
	if !terminalOpacityManaged(opts) {
		return content
	}
	v := strconv.FormatFloat(float64(opts.TerminalOpacity)/100, 'f', -1, 64)
	var snippet string
	switch name {
	case "kitty.conf":
		snippet = "background_opacity " + v + "\ndynamic_background_opacity yes\n"
	case "foot.ini":
		snippet = "alpha=" + v + "\n"
	case "ghostty.conf", "witty.conf":
		snippet = "background-opacity = " + v + "\n"
	case "alacritty.toml":
		snippet = "[window]\nopacity = " + v + "\n"
	default:
		return content
	}
	if content != "" && !strings.HasSuffix(content, "\n") {
		content += "\n"
	}
	return content + snippet
}

func templateSessionActive(tmpl TemplateDef) bool {
	if tmpl.RequiredEnv == "" {
		return true
	}
	socket := os.Getenv(tmpl.RequiredEnv)
	if socket == "" {
		return false
	}
	_, err := os.Stat(socket)
	return err == nil
}

func configDirExists(names []string) bool {
	configHome := utils.XDGConfigHome()
	if configHome == "" {
		return false
	}
	for _, name := range names {
		info, err := os.Stat(filepath.Join(configHome, name))
		if err == nil && info.IsDir() {
			return true
		}
	}
	return false
}

func appExists(checker utils.AppChecker, checkCmd []string, checkFlatpaks []string) bool {
	// Both nil is treated as "skip check" / unconditionally run
	if checkCmd == nil && checkFlatpaks == nil {
		return true
	}
	if checkCmd != nil && checker.AnyCommandExists(checkCmd...) {
		return true
	}
	if checkFlatpaks != nil && checker.AnyFlatpakExists(checkFlatpaks...) {
		return true
	}
	return false
}

type vscodeEditor struct {
	name    string
	dataDir string
}

var vscodeEditors = []vscodeEditor{
	{"vscode", ".vscode"},
	{"vscode-flatpak", filepath.Join(".var", "app", "com.visualstudio.code", "data", "vscode")},
	{"codium", ".vscode-oss"},
	{"codium-flatpak", filepath.Join(".var", "app", "com.vscodium.codium", "data", "codium")},
	{"cursor", ".cursor"},
	{"windsurf", ".windsurf"},
	{"positron", ".positron"},
	{"antigravity", ".antigravity-ide"},
	{"vscode-insiders", ".vscode-insiders"},
}

func (e vscodeEditor) extensionsDir(homeDir string) string {
	return filepath.Join(homeDir, e.dataDir, "extensions")
}

func appendVSCodeConfig(cfgFile *os.File, name, extBaseDir, shellDir string) {
	pattern := filepath.Join(extBaseDir, "danklinux.dms-theme-*")
	matches, err := filepath.Glob(pattern)
	if err != nil || len(matches) == 0 {
		return
	}

	extDir := matches[0]
	templateDir := filepath.Join(shellDir, "matugen", "templates")
	fmt.Fprintf(cfgFile, `[templates.dms%sdefault]
input_path = '%s/vscode-color-theme-default.json'
output_path = '%s/themes/dankshell-default.json'

[templates.dms%sdark]
input_path = '%s/vscode-color-theme-dark.json'
output_path = '%s/themes/dankshell-dark.json'

[templates.dms%slight]
input_path = '%s/vscode-color-theme-light.json'
output_path = '%s/themes/dankshell-light.json'

`, name, templateDir, extDir,
		name, templateDir, extDir,
		name, templateDir, extDir)
	log.Infof("Added %s theme config (extension found at %s)", name, extDir)
}

func substituteVars(content, shellDir string) string {
	result := strings.ReplaceAll(content, "'SHELL_DIR/", "'"+shellDir+"/")
	result = strings.ReplaceAll(result, "'CONFIG_DIR/", "'"+utils.XDGConfigHome()+"/")
	result = strings.ReplaceAll(result, "'DATA_DIR/", "'"+utils.XDGDataHome()+"/")
	result = strings.ReplaceAll(result, "'CACHE_DIR/", "'"+utils.XDGCacheHome()+"/")
	if homeDir, err := os.UserHomeDir(); err == nil {
		result = strings.ReplaceAll(result, "'FLATPAK_CONFIG_DIR/", "'"+filepath.Join(homeDir, ".var", "app")+"/")
	}
	if emacsDir := utils.EmacsConfigDir(); emacsDir != "" {
		result = strings.ReplaceAll(result, "'EMACS_DIR/", "'"+emacsDir+"/")
	}
	return result
}

func extractTOMLSection(content, startMarker, endMarker string) string {
	startIdx := strings.Index(content, startMarker)
	if startIdx == -1 {
		return ""
	}

	if endMarker == "" {
		return content[startIdx:]
	}

	endIdx := strings.Index(content[startIdx:], endMarker)
	if endIdx == -1 {
		return content[startIdx:]
	}
	return content[startIdx : startIdx+endIdx]
}

type matugenFlags struct {
	supportsCOE    bool
	isV4           bool
	isV42          bool
	supportsPrefer bool
	version        string
}

func detectMatugenVersion() (matugenFlags, error) {
	matugenVersionMu.Lock()
	defer matugenVersionMu.Unlock()

	if matugenVersionOK {
		return matugenFlags{matugenSupportsCOE, matugenIsV4, matugenIsV42, matugenSupportsPrefer, matugenVersionStr}, nil
	}

	return detectMatugenVersionLocked()
}

func SupportsSmart() bool {
	flags, err := detectMatugenVersion()
	return err == nil && flags.isV42
}

func redetectMatugenVersion(old matugenFlags) (matugenFlags, bool) {
	matugenVersionMu.Lock()
	defer matugenVersionMu.Unlock()

	matugenVersionOK = false
	flags, err := detectMatugenVersionLocked()
	if err != nil {
		return old, false
	}
	changed := flags.supportsCOE != old.supportsCOE || flags.isV4 != old.isV4 || flags.isV42 != old.isV42 ||
		flags.supportsPrefer != old.supportsPrefer
	return flags, changed
}

func detectMatugenVersionLocked() (matugenFlags, error) {
	cmd := exec.Command("matugen", "--version")
	cmd.Env = utils.EnvWithUserBinPath(nil)
	output, err := cmd.Output()
	if err != nil {
		return matugenFlags{}, fmt.Errorf("failed to get matugen version: %w", err)
	}

	versionStr := strings.TrimSpace(string(output))
	versionStr = strings.TrimPrefix(versionStr, "matugen ")

	parts := strings.Split(versionStr, ".")
	if len(parts) < 2 {
		return matugenFlags{}, fmt.Errorf("unexpected matugen version format: %q", versionStr)
	}

	major, err := strconv.Atoi(parts[0])
	if err != nil {
		return matugenFlags{}, fmt.Errorf("failed to parse matugen major version %q: %w", parts[0], err)
	}

	minor, err := strconv.Atoi(parts[1])
	if err != nil {
		return matugenFlags{}, fmt.Errorf("failed to parse matugen minor version %q: %w", parts[1], err)
	}

	matugenSupportsCOE = major > 3 || (major == 3 && minor >= 1)
	matugenIsV4 = major >= 4
	matugenIsV42 = major > 4 || (major == 4 && minor >= 2)
	// --prefer landed in 4.1; 4.0.x has --source-color-index but not --prefer,
	// and clap aborts on an unknown argument rather than ignoring it.
	matugenSupportsPrefer = major > 4 || (major == 4 && minor >= 1)
	matugenVersionStr = versionStr
	matugenVersionOK = true

	if matugenSupportsCOE {
		log.Debugf("Matugen %s detected: continue-on-error support enabled", versionStr)
	}
	if matugenIsV4 {
		log.Debugf("Matugen %s detected: using v4 compatibility flags", versionStr)
	}
	if matugenIsV4 && !matugenSupportsPrefer {
		log.Debugf("Matugen %s detected: --prefer unavailable, source modes fall back to the dominant color", versionStr)
	}
	return matugenFlags{matugenSupportsCOE, matugenIsV4, matugenIsV42, matugenSupportsPrefer, matugenVersionStr}, nil
}

func buildMatugenArgs(baseArgs []string, flags matugenFlags, sourceMode string) []string {
	args := make([]string, 0, len(baseArgs)+4)
	if flags.supportsCOE {
		args = append(args, "--continue-on-error")
	}
	args = append(args, baseArgs...)
	// matugen 3 has neither flag. matugen 4's --source-color-index help notes
	// "In earlier versions the default was 0", so omitting both on v3 gives the
	// same seed the flag would have asked for.
	if flags.isV4 {
		args = append(args, sourceSelectionArgs(sourceMode, flags.supportsPrefer)...)
	}
	return args
}

func runMatugen(baseArgs []string, sourceMode string) error {
	flags, err := detectMatugenVersion()
	if err != nil {
		return err
	}

	runErr := execMatugen(buildMatugenArgs(baseArgs, flags, sourceMode))
	if runErr == nil {
		return nil
	}

	log.Warnf("Matugen failed (v4=%v): %v", flags.isV4, runErr)

	newFlags, changed := redetectMatugenVersion(flags)
	if !changed {
		return runErr
	}

	log.Warnf("Matugen version changed (v4: %v -> %v), retrying", flags.isV4, newFlags.isV4)
	return execMatugen(buildMatugenArgs(baseArgs, newFlags, sourceMode))
}

// matugen's stderr is echoed as before and its tail travels in the error, so a failure
// reaching the shell through the socket still names the broken template or option.
// It goes through a file, not a pipe: with a pipe, Wait blocks until every hook
// child that inherited stderr exits, and a backgrounded post_hook never does (#3901).
func execMatugen(args []string) error {
	stderrFile, err := os.CreateTemp("", "matugen-stderr-*")
	if err != nil {
		return fmt.Errorf("matugen: %w", err)
	}
	defer os.Remove(stderrFile.Name())
	defer stderrFile.Close()

	cmd := exec.Command("matugen", args...)
	cmd.Env = utils.EnvWithUserBinPath(nil)
	cmd.Stdout = os.Stdout
	cmd.Stderr = stderrFile
	runErr := cmd.Run()

	stderr, _ := os.ReadFile(stderrFile.Name())
	os.Stderr.Write(stderr)
	if runErr == nil {
		return nil
	}
	tail := stderrTail(string(stderr), 6)
	if tail == "" {
		return fmt.Errorf("matugen: %w", runErr)
	}
	return fmt.Errorf("matugen: %w\n%s", runErr, tail)
}

var ansiEscapeRe = lazyregexp.New(`\x1b\[[0-9;]*[a-zA-Z]`)

func stderrTail(output string, maxLines int) string {
	var lines []string
	for _, line := range strings.Split(ansiEscapeRe().ReplaceAllString(output, ""), "\n") {
		if line = strings.TrimSpace(line); line != "" {
			lines = append(lines, line)
		}
	}
	if len(lines) > maxLines {
		lines = lines[len(lines)-maxLines:]
	}
	return strings.Join(lines, "\n")
}

type dryRun struct {
	json         string
	smartVariant string
}

func runMatugenDryRun(opts *Options) (dryRun, error) {
	flags, err := detectMatugenVersion()
	if err != nil {
		return dryRun{}, err
	}

	run, dryErr := execDryRun(opts, flags)
	if dryErr == nil {
		return run, nil
	}

	log.Warnf("Matugen dry-run failed (v4=%v): %v", flags.isV4, dryErr)

	newFlags, changed := redetectMatugenVersion(flags)
	if !changed {
		return dryRunWithoutUserConfig(opts, flags, dryErr)
	}

	log.Warnf("Matugen version changed (v4: %v -> %v), retrying dry-run", flags.isV4, newFlags.isV4)
	return execDryRun(opts, newFlags)
}

// A source_color_index can be valid for one wallpaper and out of range for the next.
func dryRunWithoutUserConfig(opts *Options, flags matugenFlags, dryErr error) (dryRun, error) {
	if opts.Kind != "image" || !hasUserConfig(opts) {
		return dryRun{}, dryErr
	}
	plain := *opts
	plain.RunUserTemplates = false
	run, err := execDryRun(&plain, flags)
	if err != nil {
		return dryRun{}, dryErr
	}
	log.Warnf("matugen rejected the [config] in matugen/config.toml for %s, picking its color without it", opts.Value)
	return run, nil
}

// matugen aborts on a config file it cannot deserialize, and without -c it
// reads the user's own ~/.config/matugen/config.toml, so a dry run gets a
// config of its own instead of inheriting whatever is there.
func writeDryRunConfig(opts *Options) (string, error) {
	cfgFile, err := os.CreateTemp("", "matugen-dryrun-*.toml")
	if err != nil {
		return "", fmt.Errorf("failed to create dry-run config: %w", err)
	}
	defer cfgFile.Close()

	cfgFile.WriteString(userConfigSection(opts))
	cfgFile.WriteString("[templates]\n")
	return cfgFile.Name(), nil
}

func execDryRun(opts *Options, flags matugenFlags) (dryRun, error) {
	cfgPath, err := writeDryRunConfig(opts)
	if err != nil {
		return dryRun{}, err
	}
	defer os.Remove(cfgPath)

	var baseArgs []string
	switch opts.Kind {
	case "hex":
		baseArgs = []string{"color", "hex", opts.Value}
	default:
		baseArgs = []string{opts.Kind, opts.Value}
	}
	baseArgs = append(baseArgs, "-m", string(opts.Mode), "-t", opts.renderType(), "-c", cfgPath, "--json", "hex", "--dry-run")
	baseArgs = appendContrastArg(baseArgs, opts.Contrast)
	if flags.isV4 {
		baseArgs = append(baseArgs, sourceSelectionArgs(opts.SourceMode, flags.supportsPrefer)...)
		baseArgs = append(baseArgs, "--old-json-output")
	}

	// matugen 4.2 names the variant scheme-smart picked only in the verbose log.
	judgesImage := opts.renderType() == schemeSmart && opts.Kind == "image"
	if judgesImage {
		baseArgs = append(baseArgs, "--verbose")
	}

	cmd := exec.Command("matugen", baseArgs...)
	cmd.Env = utils.EnvWithUserBinPath(nil)
	var stderr strings.Builder
	cmd.Stderr = &stderr
	output, err := cmd.Output()
	if err != nil {
		if tail := stderrTail(stderr.String(), 6); tail != "" {
			return dryRun{}, fmt.Errorf("matugen %v failed (v4=%v): %s", baseArgs, flags.isV4, tail)
		}
		return dryRun{}, fmt.Errorf("matugen %v failed (v4=%v): %w", baseArgs, flags.isV4, err)
	}
	clean := string(output)
	// Some matugen builds print a warning line to stdout (e.g. scheme-smart
	// falling back to defaults for a non-image source) ahead of the JSON
	// payload. The pretty-printed JSON always opens with a line containing
	// only '{', so drop anything before that
	if !strings.HasPrefix(clean, "{") {
		if idx := strings.Index(clean, "\n{\n"); idx != -1 {
			clean = clean[idx+1:]
		}
	}
	run := dryRun{json: strings.ReplaceAll(clean, "\n", "")}
	if judgesImage {
		run.smartVariant = parseSmartVariant(stderr.String())
	}
	return run, nil
}

var smartVariantRe = lazyregexp.New(`variant=(Scheme\w+)`)

func parseSmartVariant(stderr string) string {
	match := smartVariantRe().FindStringSubmatch(ansiEscapeRe().ReplaceAllString(stderr, ""))
	if match == nil {
		return ""
	}
	for _, schemeType := range previewSchemeTypes {
		if strings.EqualFold(strings.ReplaceAll(schemeType, "-", ""), match[1]) {
			return schemeType
		}
	}
	return ""
}

func extractMatugenColor(jsonStr, colorName, variant string) string {
	var data map[string]any
	if err := json.Unmarshal([]byte(jsonStr), &data); err != nil {
		return ""
	}

	colors, ok := data["colors"].(map[string]any)
	if !ok {
		return ""
	}

	colorData, ok := colors[colorName].(map[string]any)
	if !ok {
		return ""
	}

	variantData, ok := colorData[variant].(string)
	if !ok {
		return ""
	}

	return variantData
}

func extractTopLevelString(jsonStr, key string) string {
	var data map[string]any
	if err := json.Unmarshal([]byte(jsonStr), &data); err != nil {
		return ""
	}
	if val, ok := data[key].(string); ok {
		return val
	}
	return ""
}

func resolveSmartMode(opts *Options, seeds *seedCache, sourceImage string, flags matugenFlags) (dryRun, error) {
	if opts.MatugenType == schemeSmart && !flags.isV42 {
		return dryRun{}, fmt.Errorf("scheme-smart requires matugen 4.2+")
	}
	if opts.Mode != ColorModeSmart {
		return dryRun{}, nil
	}
	if !flags.isV42 {
		return dryRun{}, fmt.Errorf("smart mode requires matugen 4.2+")
	}
	if opts.Kind != "image" || opts.StockColors != "" {
		opts.Mode = ColorModeDark
		return dryRun{}, nil
	}
	var run dryRun
	resolved, err := seeds.resolve(sourceImage, smartModeKey, flags.version, func() (string, error) {
		var err error
		run, err = runMatugenDryRun(opts)
		if err != nil {
			return "", err
		}
		mode := extractTopLevelString(run.json, "mode")
		if mode != string(ColorModeLight) && mode != string(ColorModeDark) {
			return "", fmt.Errorf("unexpected mode %q", mode)
		}
		return mode, nil
	})
	if err != nil {
		return dryRun{}, fmt.Errorf("smart mode resolution failed: %w", err)
	}
	log.Infof("Smart mode resolved to %s", resolved)
	opts.Mode = ColorMode(resolved)
	return run, nil
}

// Must run while the source is still the image. Returns the dry run so the seed can reuse it.
func resolveSmartVariant(opts *Options, seeds *seedCache, sourceImage, matugenVersion string, prior dryRun) dryRun {
	if opts.Kind != "image" || opts.StockColors != "" || opts.SeedColor != "" || !wantsSmartVariant(opts) {
		return prior
	}
	variant, err := seeds.resolve(sourceImage, smartVariantKey, matugenVersion, func() (string, error) {
		if prior.smartVariant == "" {
			judge := *opts
			judge.MatugenType = schemeSmart
			run, err := runMatugenDryRun(&judge)
			if err != nil {
				return "", err
			}
			prior = run
		}
		if prior.smartVariant == "" {
			return "", fmt.Errorf("matugen did not report a variant")
		}
		return prior.smartVariant, nil
	})
	if err != nil {
		log.Warnf("Smart scheme resolution failed for %s, matugen will use tonal-spot: %v", sourceImage, err)
		return prior
	}
	log.Infof("Smart scheme resolved to %s", variant)
	opts.smartVariant = variant
	return prior
}

func matugenSeed(dryRunJSON string) (string, error) {
	seed := extractMatugenColor(dryRunJSON, "source_color", "dark")
	if seed == "" {
		return "", fmt.Errorf("matugen output has no source_color")
	}
	return seed, nil
}

func extractNestedColor(jsonStr, colorName, variant string) string {
	var data map[string]any
	if err := json.Unmarshal([]byte(jsonStr), &data); err != nil {
		return ""
	}

	colorData, ok := data[colorName].(map[string]any)
	if !ok {
		return ""
	}

	variantData, ok := colorData[variant].(map[string]any)
	if !ok {
		return ""
	}

	color, ok := variantData["color"].(string)
	if !ok {
		return ""
	}

	return color
}

type themePalettes struct {
	dark, light *dank16.Palette
}

// A theme's own terminal palettes; a missing or invalid one falls back to dank16.
func parseTerminalColors(raw string) themePalettes {
	if raw == "" {
		return themePalettes{}
	}
	var modes map[string]json.RawMessage
	if err := json.Unmarshal([]byte(raw), &modes); err != nil {
		log.Warnf("Ignoring terminal colors: %v", err)
		return themePalettes{}
	}
	return themePalettes{
		dark:  parseTerminalPalette("dark", modes["dark"]),
		light: parseTerminalPalette("light", modes["light"]),
	}
}

func parseTerminalPalette(mode string, raw json.RawMessage) *dank16.Palette {
	if len(raw) == 0 || string(raw) == "null" {
		return nil
	}
	var colors []string
	if err := json.Unmarshal(raw, &colors); err != nil {
		log.Warnf("Ignoring %s terminal colors: %v", mode, err)
		return nil
	}
	var hex [16]string
	if len(colors) != len(hex) {
		log.Warnf("Ignoring %s terminal colors: got %d, need %d", mode, len(colors), len(hex))
		return nil
	}
	for i, color := range colors {
		normalized, err := NormalizeHexColor(color)
		if err != nil {
			log.Warnf("Ignoring %s terminal colors: color %d: %v", mode, i, err)
			return nil
		}
		hex[i] = normalized
	}
	palette := dank16.NewPalette(hex)
	return &palette
}

func generateDank16Variants(primaryDark, primaryLight, surfaceDark, surfaceLight, containerDark, containerLight string, mode ColorMode, profile string, fixed themePalettes) string {
	variantOpts := dank16.VariantOptions{
		PrimaryDark:     primaryDark,
		PrimaryLight:    primaryLight,
		BackgroundDark:  surfaceDark,
		BackgroundLight: surfaceLight,
		ContainerDark:   containerDark,
		ContainerLight:  containerLight,
		UseDPS:          true,
		IsLightMode:     mode == ColorModeLight,
		Profile:         profile,
		FixedDark:       fixed.dark,
		FixedLight:      fixed.light,
	}
	variantColors := dank16.GenerateVariantPalette(variantOpts)
	return dank16.GenerateVariantJSON(variantColors)
}

// Must match dank_colors_active in quickshell/scripts/gtk.sh.
func isDMSGTKActive(configDir string) bool {
	for _, dir := range []string{"gtk-4.0", "gtk-3.0"} {
		if cssUsesDankColors(filepath.Join(configDir, dir, "gtk.css")) {
			return true
		}
	}
	return false
}

// A user-managed symlink (home-manager) points elsewhere but can still import us.
func cssUsesDankColors(path string) bool {
	if target, err := os.Readlink(path); err == nil && strings.Contains(target, "dank-colors.css") {
		return true
	}
	data, err := os.ReadFile(path)
	return err == nil && strings.Contains(string(data), "dank-colors.css")
}

// isDMSKDEColorSchemeActive only flips the scheme when the user is already on a
// DankMatugen one, leaving Breeze (or anything else) untouched.
func isDMSKDEColorSchemeActive(configDir string) bool {
	data, err := os.ReadFile(filepath.Join(configDir, "kdeglobals"))
	if err != nil {
		return false
	}

	inGeneral := false
	for line := range strings.SplitSeq(string(data), "\n") {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "[") {
			inGeneral = line == "[General]"
			continue
		}
		if !inGeneral {
			continue
		}
		if name, ok := strings.CutPrefix(line, "ColorScheme="); ok {
			return strings.HasPrefix(strings.TrimSpace(name), "DankMatugen")
		}
	}
	return false
}

func applyKDEColorScheme(mode ColorMode) {
	if !utils.CommandExists("plasma-apply-colorscheme") {
		return
	}

	scheme := "DankMatugenDark"
	if mode == ColorModeLight {
		scheme = "DankMatugenLight"
	}

	log.Infof("Applying KDE color scheme: %s", scheme)
	if err := exec.Command("plasma-apply-colorscheme", scheme).Run(); err != nil {
		log.Warnf("Failed to apply KDE color scheme: %v", err)
	}
}

var colorSchemeEchoHook func(scheme string)

func SetColorSchemeEchoHook(hook func(scheme string)) {
	colorSchemeEchoHook = hook
}

func expectColorSchemeEcho(scheme string) {
	if colorSchemeEchoHook != nil {
		colorSchemeEchoHook(scheme)
	}
}

// The color-scheme round trip is the only mechanism that makes running GTK4
// apps reload ~/.config/gtk-4.0 CSS (a gtk-theme flip does not). But apps
// following the portal color-scheme (Chromium) can drop the restore signal
// mid-repaint and latch the wrong mode, so this is opt-in.
// GTK 4.22+ re-reads gtk.css imports when prefers-reduced-motion changes, so a
// round trip refreshes open apps without the flash of a color-scheme flip.
func pulseReducedMotion() {
	const schema, key = "org.gnome.desktop.a11y.interface", "reduced-motion"
	output, err := utils.GsettingsGet(schema, key)
	if err != nil {
		return
	}
	current := strings.Trim(output, "'")
	toggle := "reduce"
	if current == "reduce" {
		toggle = "no-preference"
	}
	if err := utils.GsettingsSet(schema, key, toggle); err != nil {
		log.Debugf("Failed to toggle reduced-motion for GTK4 refresh: %v", err)
		return
	}
	// Let the portal emit the first change before restoring.
	time.Sleep(100 * time.Millisecond)
	if err := utils.GsettingsSet(schema, key, current); err != nil {
		log.Warnf("Failed to restore reduced-motion after GTK4 refresh: %v", err)
	}
}

func refreshGTKColorScheme() {
	if os.Getenv("DMS_ENABLE_GTK_REFRESH") != "1" {
		return
	}
	output, err := utils.GsettingsGet("org.gnome.desktop.interface", "color-scheme")
	if err != nil {
		return
	}
	current := strings.Trim(output, "'")

	var toggle string
	if current == "prefer-dark" {
		toggle = "default"
	} else {
		toggle = "prefer-dark"
	}

	expectColorSchemeEcho(toggle)
	if err := utils.GsettingsSet("org.gnome.desktop.interface", "color-scheme", toggle); err != nil {
		log.Warnf("Failed to toggle color-scheme for GTK refresh: %v", err)
		return
	}
	time.Sleep(50 * time.Millisecond)
	expectColorSchemeEcho(current)
	if err := utils.GsettingsSet("org.gnome.desktop.interface", "color-scheme", current); err != nil {
		log.Warnf("Failed to restore color-scheme for GTK refresh: %v", err)
	}
}

func refreshQt6ct() {
	confPath := filepath.Join(utils.XDGConfigHome(), "qt6ct", "qt6ct.conf")
	now := time.Now()
	if err := os.Chtimes(confPath, now, now); err != nil {
		log.Warnf("Failed to touch qt6ct.conf: %v", err)
	}
}

func refreshFcitx5() {
	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		log.Debugf("Failed to connect to session bus for Fcitx5 refresh: %v", err)
		return
	}
	defer conn.Close()

	obj := conn.Object("org.fcitx.Fcitx5", dbus.ObjectPath("/controller"))
	if err := obj.Call("org.fcitx.Fcitx.Controller1.ReloadAddonConfig", dbus.FlagNoAutoStart, "classicui").Err; err != nil {
		log.Debugf("Failed to refresh Fcitx5 theme: %v", err)
	}
}

func signalTerminals(opts *Options) {
	if !opts.ShouldSkipTemplate("kitty") && appExists(opts.AppChecker, []string{"kitty"}, nil) {
		signalByName("kitty", syscall.SIGUSR1)
		signalByName(".kitty-wrapped", syscall.SIGUSR1)
	}
	if !opts.ShouldSkipTemplate("ghostty") && appExists(opts.AppChecker, []string{"ghostty"}, nil) {
		signalByName("ghostty", syscall.SIGUSR2)
		signalByName(".ghostty-wrappe", syscall.SIGUSR2)
	}
	if !opts.ShouldSkipTemplate("witty") && appExists(opts.AppChecker, []string{"witty"}, nil) {
		signalByName("witty", syscall.SIGUSR2)
	}
}

func colorSchemeTarget(mode ColorMode, current string) (string, bool) {
	scheme := "prefer-dark"
	if mode == ColorModeLight {
		scheme = "default"
	}
	if current == scheme || (mode == ColorModeLight && current == "prefer-light") {
		return scheme, false
	}
	return scheme, true
}

func currentColorScheme() string {
	cur, err := utils.GsettingsGet("org.gnome.desktop.interface", "color-scheme")
	if err != nil {
		return ""
	}
	return strings.Trim(cur, "'")
}

func syncColorScheme(mode ColorMode) {
	scheme, needed := colorSchemeTarget(mode, currentColorScheme())
	if !needed {
		return
	}

	if err := utils.GsettingsSet("org.gnome.desktop.interface", "color-scheme", scheme); err != nil {
		log.Warnf("Failed to sync color-scheme: %v", err)
	}
}

var adwaitaAccents = []struct {
	name   string
	colors []colorful.Color
}{
	{"blue", hexColors("#3f8ae5", "#438de6", "#a4caee")},
	{"green", hexColors("#26a269", "#39ac76", "#81d5ad")},
	{"orange", hexColors("#f17738", "#ff7800", "#ffc994")},
	{"pink", hexColors("#e4358a", "#e64392", "#f9b3d5")},
	{"purple", hexColors("#954ab5", "#9c46b9", "#d099d6")},
	{"red", hexColors("#e84053", "#e01b24", "#f2a1a5")},
	{"slate", hexColors("#557b9f", "#6a8daf", "#b4c6d6")},
	{"teal", hexColors("#129eb0", "#2190a4", "#7bdff4")},
	{"yellow", hexColors("#cbac10", "#d4b411", "#f5c211")},
}

func hexColors(hexes ...string) []colorful.Color {
	out := make([]colorful.Color, len(hexes))
	for i, h := range hexes {
		out[i], _ = colorful.Hex(h)
	}
	return out
}

func closestAdwaitaAccent(primaryHex string) string {
	c, err := colorful.Hex(primaryHex)
	if err != nil {
		return "blue"
	}

	best := "blue"
	bestDist := math.MaxFloat64
	for _, a := range adwaitaAccents {
		for _, ref := range a.colors {
			d := c.DistanceCIEDE2000(ref)
			if d < bestDist {
				bestDist = d
				best = a.name
			}
		}
	}
	return best
}

func syncAccentColor(primaryHex string) {
	accent := closestAdwaitaAccent(primaryHex)
	if cur, err := utils.GsettingsGet("org.gnome.desktop.interface", "accent-color"); err == nil && strings.Trim(cur, "'") == accent {
		return
	}
	log.Infof("Setting GNOME accent color: %s", accent)
	if err := utils.GsettingsSet("org.gnome.desktop.interface", "accent-color", accent); err != nil {
		log.Warnf("Failed to set accent-color: %v", err)
	}
}

type TemplateCheck struct {
	ID       string `json:"id"`
	Detected bool   `json:"detected"`
}

func CheckTemplates(checker utils.AppChecker) []TemplateCheck {
	if checker == nil {
		checker = utils.DefaultAppChecker{}
	}

	homeDir, _ := os.UserHomeDir()
	checks := make([]TemplateCheck, 0, len(templateRegistry)+1)

	for _, tmpl := range templateRegistry {
		detected := false

		switch {
		case tmpl.RunUnconditionally:
			detected = true
		case tmpl.Kind == TemplateKindVSCode:
			detected = checkVSCodeExtension(homeDir)
		case tmpl.Kind == TemplateKindEmacs:
			detected = appExists(checker, tmpl.Commands, tmpl.Flatpaks) && utils.EmacsConfigDir() != ""
		case tmpl.FlatpakConfigDir != "":
			detected = (tmpl.Commands != nil && checker.AnyCommandExists(tmpl.Commands...)) || configDirExists(tmpl.ConfigDirs) || len(flatpakConfigPaths(checker, tmpl)) > 0
		default:
			detected = (appExists(checker, tmpl.Commands, tmpl.Flatpaks) || configDirExists(tmpl.ConfigDirs)) && templateSessionActive(tmpl)
		}

		checks = append(checks, TemplateCheck{ID: tmpl.ID, Detected: detected})
	}

	// qtengine is not a matugen template and ships no binary, so it has no
	// templateRegistry entry to detect; the settings row still needs an honest
	// indicator, which is the platform theme env var.
	checks = append(checks, TemplateCheck{ID: "qtengine", Detected: QtengineActive()})

	return checks
}

func checkVSCodeExtension(homeDir string) bool {
	for _, editor := range vscodeEditors {
		pattern := filepath.Join(editor.extensionsDir(homeDir), "danklinux.dms-theme-*")
		if matches, err := filepath.Glob(pattern); err == nil && len(matches) > 0 {
			return true
		}
	}
	return false
}
