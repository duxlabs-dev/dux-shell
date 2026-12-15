package matugen

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"golang.org/x/sys/unix"
)

// Options.IconTheme defaults to this UI label rather than a real icon theme name.
const qtenginePlaceholderIconTheme = "System Default"

// Vars so tests can point them at temp files.
var (
	qtengineSystemConfigDir = "/etc/xdg"
	qtengineExampleConfig   = "/etc/qtengine/config.example.json"
)

// ErrQtengineConfigReadOnly is returned, wrapped with the path, when the file
// qtengine reads can't be written (a symlink into the Nix store, for example).
var ErrQtengineConfigReadOnly = errors.New("qtengine config is read-only")

// QtengineActive reports whether qtengine is the selected Qt platform theme. Qt
// never auto-loads a platform theme plugin and only reads the unsuffixed
// variable, so QT_QPA_PLATFORMTHEME_QT6 alone doesn't count.
func QtengineActive() bool {
	return os.Getenv("QT_QPA_PLATFORMTHEME") == "qtengine"
}

// QtengineColorSchemePath returns the KColorScheme file DMS points qtengine at.
func QtengineColorSchemePath() string {
	return filepath.Join(utils.XDGDataHome(), "color-schemes", "DankMatugen.colors")
}

// QtengineConfigTarget is the config file qtengine reads. Path may be a symlink.
type QtengineConfigTarget struct {
	Path     string
	Exists   bool
	ReadOnly bool

	seedCfg map[string]any
}

// ResolveQtengineConfig follows qtengine's lookup (QTENGINE_CONFIG, configDir or
// XDG_CONFIG_HOME, ~/.config). qtengine reads only the first file it finds, so a
// new config is seeded from the one it reads now to keep the user's style and fonts.
func ResolveQtengineConfig(configDir string) QtengineConfigTarget {
	if configDir == "" {
		configDir = utils.XDGConfigHome()
	}
	userPaths := []string{filepath.Join(configDir, "qtengine", "config.json")}
	// qtengine skips ~/.config when HOME is unset.
	if home := os.Getenv("HOME"); home != "" {
		userPaths = append(userPaths, filepath.Join(home, ".config", "qtengine", "config.json"))
	}

	var t QtengineConfigTarget
	var fallbacks []string
	if env := os.Getenv("QTENGINE_CONFIG"); env != "" {
		t.Path = env
		fallbacks = userPaths
	} else {
		t.Path = userPaths[0]
		if len(userPaths) > 1 && !fileExists(t.Path) && fileExists(userPaths[1]) {
			t.Path = userPaths[1]
		}
	}
	t.Exists = fileExists(t.Path)
	t.ReadOnly = !qtengineConfigWritable(resolveFileLink(t.Path))
	if t.Exists {
		return t
	}

	systemDirs := filepath.SplitList(os.Getenv("XDG_CONFIG_DIRS"))
	if len(systemDirs) == 0 {
		systemDirs = []string{qtengineSystemConfigDir}
	}
	for _, dir := range systemDirs {
		if dir != "" {
			fallbacks = append(fallbacks, filepath.Join(dir, "qtengine", "config.json"))
		}
	}
	fallbacks = append(fallbacks, qtengineExampleConfig)

	for _, path := range fallbacks {
		if filepath.Clean(path) == filepath.Clean(t.Path) {
			continue
		}
		data, err := os.ReadFile(path)
		if err != nil {
			continue
		}
		if cfg, _, err := parseQtengineConfig(data); err == nil {
			t.seedCfg = cfg
			break
		}
	}
	return t
}

// SyncQtengineConfig merges the DMS colour scheme path and icon theme into
// qtengine's config, preserving every other key, and writes it atomically. The
// write's mtime bump is what trips qtengine's watcher and repaints running apps.
// Map round trip rather than a typed struct so keys from qtengine versions we
// have not seen survive.
func SyncQtengineConfig(iconTheme string) error {
	return SyncQtengineConfigAt("", iconTheme)
}

func SyncQtengineConfigAt(configDir, iconTheme string) error {
	return syncQtengineConfig(configDir, iconTheme, true)
}

// syncQtengineConfig leaves colorScheme alone when colors is false, since the
// .colors file it points at isn't regenerated with the KColorScheme template off.
func syncQtengineConfig(configDir, iconTheme string, colors bool) error {
	qtConfigMu.Lock()
	defer qtConfigMu.Unlock()
	target := ResolveQtengineConfig(configDir)
	path := resolveFileLink(target.Path)
	scheme := QtengineColorSchemePath()
	// Only written if the file exists: qtengine resolves a missing path to an
	// empty config and resets the palette to its built-in default.
	setScheme := colors && fileExists(scheme)
	setIcons := iconTheme != "" && iconTheme != qtenginePlaceholderIconTheme

	if target.ReadOnly {
		if target.Exists {
			if data, err := os.ReadFile(path); err == nil {
				if _, theme, err := parseQtengineConfig(data); err == nil &&
					(!setScheme || theme["colorScheme"] == scheme) &&
					(!setIcons || theme["iconTheme"] == iconTheme) {
					return nil
				}
			}
		}
		return fmt.Errorf("%w: %s", ErrQtengineConfigReadOnly, target.Path)
	}

	cfg, theme, mode, err := loadQtengineConfig(target, path)
	if err != nil {
		return err
	}

	if setScheme {
		theme["colorScheme"] = scheme
	}
	if setIcons {
		theme["iconTheme"] = iconTheme
	}
	// qtengine falls back to Fusion without a style. An existing config without
	// one is the user's choice, so only a new one gets Breeze.
	if style, _ := theme["style"].(string); !target.Exists && style == "" && qtStylePluginInstalled("breeze6.so") {
		theme["style"] = "Breeze"
	}
	return saveQtengineConfig(path, cfg, theme, mode)
}

// loadQtengineConfig returns the config to edit: the file's, or the seed while
// the file doesn't exist yet.
func loadQtengineConfig(target QtengineConfigTarget, path string) (cfg, theme map[string]any, mode os.FileMode, err error) {
	cfg, theme = target.seedCfg, map[string]any{}
	if cfg == nil {
		cfg = map[string]any{}
	} else if obj, ok := cfg["theme"].(map[string]any); ok {
		theme = obj
	}
	mode = 0o644
	if !target.Exists {
		return cfg, theme, mode, nil
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, nil, 0, fmt.Errorf("failed to read %s: %w", path, err)
	}
	if cfg, theme, err = parseQtengineConfig(data); err != nil {
		return nil, nil, 0, fmt.Errorf("refusing to overwrite %s: %w", path, err)
	}
	if info, err := os.Stat(path); err == nil {
		mode = info.Mode().Perm()
	}
	return cfg, theme, mode, nil
}

func saveQtengineConfig(path string, cfg, theme map[string]any, mode os.FileMode) error {
	cfg["theme"] = theme
	out, err := json.MarshalIndent(cfg, "", "  ")
	if err != nil {
		return fmt.Errorf("failed to encode %s: %w", path, err)
	}
	return writeFileAtomic(path, append(out, '\n'), mode)
}

// Plasma manages its own style, and "qtengine" isn't a KDE style.
func kdeWidgetStyle(style, desktop string) string {
	if style == "" || strings.EqualFold(style, "qtengine") {
		return ""
	}
	if slices.Contains(strings.Split(desktop, ":"), "KDE") {
		return ""
	}
	return style
}

// SyncKdeWidgetStyle copies qtengine's style to kdeglobals: outside Plasma,
// KDE Frameworks apps take their style from there, not from the platform theme.
func SyncKdeWidgetStyle(configDir string) {
	if configDir == "" {
		configDir = utils.XDGConfigHome()
	}
	data, err := os.ReadFile(resolveFileLink(ResolveQtengineConfig(configDir).Path))
	if err != nil {
		return
	}
	_, theme, err := parseQtengineConfig(data)
	if err != nil {
		return
	}
	styleName, _ := theme["style"].(string)
	writeKdeWidgetStyle(configDir, styleName)
}

// writeKdeWidgetStyle sets kdeglobals' widgetStyle, except on Plasma and for the
// qtengine proxy style.
func writeKdeWidgetStyle(configDir, styleName string) {
	if configDir == "" {
		configDir = utils.XDGConfigHome()
	}
	style := kdeWidgetStyle(styleName, os.Getenv("XDG_CURRENT_DESKTOP"))
	if style == "" {
		return
	}

	tools := []string{"kwriteconfig6", "kwriteconfig5"}
	i := slices.IndexFunc(tools, utils.CommandExists)
	if i < 0 {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, tools[i], "--file", filepath.Join(configDir, "kdeglobals"), "--group", "KDE", "--key", "widgetStyle", style)
	cmd.Env = utils.EnvWithUserBinPath(nil)
	cmd.WaitDelay = time.Second
	if out, err := cmd.CombinedOutput(); err != nil {
		log.Warnf("Failed to write KDE widget style: %v: %s", err, strings.TrimSpace(string(out)))
	}
}

// parseQtengineConfig treats an empty file and JSON null as an empty config,
// as qtengine does, and rejects a theme that isn't an object.
func parseQtengineConfig(data []byte) (map[string]any, map[string]any, error) {
	cfg := map[string]any{}
	if len(bytes.TrimSpace(data)) > 0 {
		if err := json.Unmarshal(data, &cfg); err != nil {
			return nil, nil, err
		}
	}
	if cfg == nil {
		cfg = map[string]any{}
	}
	theme := map[string]any{}
	if existing := cfg["theme"]; existing != nil {
		obj, isObject := existing.(map[string]any)
		if !isObject {
			return nil, nil, fmt.Errorf("%q is %T, not an object", "theme", existing)
		}
		theme = obj
	}
	return cfg, theme, nil
}

// writeFileAtomic writes next to path and renames, so qtengine's watcher never
// sees a torn file.
func writeFileAtomic(path string, data []byte, mode os.FileMode) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return fmt.Errorf("failed to create %s: %w", dir, err)
	}
	tmp, err := os.CreateTemp(dir, "config-*.json.tmp")
	if err != nil {
		return fmt.Errorf("failed to create temp config in %s: %w", dir, err)
	}
	tmpPath := tmp.Name()
	defer os.Remove(tmpPath)

	if _, err := tmp.Write(data); err != nil {
		tmp.Close()
		return fmt.Errorf("failed to write %s: %w", tmpPath, err)
	}
	if err := tmp.Close(); err != nil {
		return fmt.Errorf("failed to close %s: %w", tmpPath, err)
	}
	if err := os.Chmod(tmpPath, mode); err != nil {
		return fmt.Errorf("failed to set mode on %s: %w", tmpPath, err)
	}
	if err := os.Rename(tmpPath, path); err != nil {
		return fmt.Errorf("failed to replace %s: %w", path, err)
	}
	return nil
}

// resolveFileLink follows symlinks at path itself, dangling ones included, so
// the rename replaces the real file and the link stays. A relative target is
// resolved from the link's real directory, as the kernel does.
func resolveFileLink(path string) string {
	for range 40 {
		info, err := os.Lstat(path)
		if err != nil || info.Mode()&os.ModeSymlink == 0 {
			return path
		}
		dest, err := os.Readlink(path)
		if err != nil {
			return path
		}
		if !filepath.IsAbs(dest) {
			dir := filepath.Dir(path)
			if real, err := filepath.EvalSymlinks(dir); err == nil {
				dir = real
			}
			dest = filepath.Join(dir, dest)
		}
		path = dest
	}
	return path
}

// qtengineConfigWritable checks the file and the directory the rename happens in
// (its first existing ancestor when the directory is still missing).
func qtengineConfigWritable(path string) bool {
	if _, err := os.Stat(path); err == nil && unix.Access(path, unix.W_OK) != nil {
		return false
	}
	dir := filepath.Dir(path)
	for {
		if _, err := os.Stat(dir); err == nil {
			break
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			break
		}
		dir = parent
	}
	return unix.Access(dir, unix.W_OK) == nil
}

func fileExists(path string) bool {
	_, err := os.Stat(path)
	return err == nil
}
