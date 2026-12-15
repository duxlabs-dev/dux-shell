package matugen

import (
	"bytes"
	"debug/elf"
	"encoding/binary"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"unicode"

	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/fxamacker/cbor/v2"
)

const (
	qtBuiltinStyle  = "Fusion"
	qtStyleIID      = "org.qt-project.Qt.QStyleFactoryInterface"
	qtMetadataLimit = 1 << 16
)

// The proxy styles of the engines themselves, not styles to pick.
var qtProxyStyles = []string{"qtengine", "qt6ct-style", "qt5ct-style"}

// qtConfigMu serializes this process's edits of the engine configs.
var qtConfigMu sync.Mutex

// qtStyleKeys returns the style names a Qt 6 style plugin registers, read from
// its ELF metadata section (the .note.qt.metadata note, or .qtmetadata in older
// builds). Plugins of other Qt versions and other kinds give nothing.
func qtStyleKeys(section string, data []byte, order binary.ByteOrder) []string {
	var payload []byte
	switch section {
	case ".note.qt.metadata":
		if len(data) < 12 {
			return nil
		}
		nameLen, descLen := order.Uint32(data[0:4]), order.Uint32(data[4:8])
		start := 12 + (uint64(nameLen)+3)&^3
		if start+uint64(descLen) > uint64(len(data)) {
			return nil
		}
		payload = data[start : start+uint64(descLen)]
	case ".qtmetadata":
		payload = bytes.TrimPrefix(data, []byte("QTMETADATA !"))
	}
	// Four header bytes (flags, Qt major, Qt minor, architecture) precede the CBOR.
	if len(payload) <= 4 || payload[1] != 6 {
		return nil
	}

	var meta struct {
		IID      string `cbor:"2,keyasint"`
		MetaData struct {
			Keys []string
		} `cbor:"4,keyasint"`
	}
	if err := cbor.NewDecoder(bytes.NewReader(payload[4:])).Decode(&meta); err != nil || meta.IID != qtStyleIID {
		return nil
	}
	return meta.MetaData.Keys
}

func qtStylePluginKeys(path string) []string {
	f, err := elf.Open(path)
	if err != nil {
		return nil
	}
	defer f.Close()
	for _, name := range []string{".note.qt.metadata", ".qtmetadata"} {
		sec := f.Section(name)
		if sec == nil || sec.Size > qtMetadataLimit {
			continue
		}
		if data, err := sec.Data(); err == nil {
			return qtStyleKeys(name, data, f.ByteOrder)
		}
	}
	return nil
}

// Names go into INI and JSON values as they are, so only plain ones are offered.
func validQtStyleName(name string) bool {
	return name != "" && !strings.ContainsFunc(name, func(r rune) bool {
		return !unicode.IsLetter(r) && !unicode.IsDigit(r) && !strings.ContainsRune(" ._+-", r)
	})
}

// InstalledQtStyles lists Fusion and the styles the installed Qt 6 style plugins
// register, without duplicates and in a stable order.
func InstalledQtStyles() []string {
	styles := []string{qtBuiltinStyle}
	for _, dir := range qtPluginSearchDirs() {
		if dir == "" {
			continue
		}
		files, _ := filepath.Glob(filepath.Join(dir, "styles", "*.so"))
		for _, file := range files {
			for _, key := range qtStylePluginKeys(file) {
				if validQtStyleName(key) && !hasQtStyle(styles, key) && !hasQtStyle(qtProxyStyles, key) {
					styles = append(styles, key)
				}
			}
		}
	}
	slices.SortFunc(styles[1:], func(a, b string) int { return strings.Compare(strings.ToLower(a), strings.ToLower(b)) })
	return styles
}

func hasQtStyle(styles []string, name string) bool {
	return slices.ContainsFunc(styles, func(s string) bool { return strings.EqualFold(s, name) })
}

type qtStyleEngine string

const (
	qtStyleNone     qtStyleEngine = ""
	qtStyleQtengine qtStyleEngine = "qtengine"
	qtStyleQtct     qtStyleEngine = "qtct"
)

const (
	qtctConfigGroup = "[Appearance]"
	qtctConfigStyle = "style"
	qtct6ConfigFile = "qt6ct/qt6ct.conf"
	qtct5ConfigFile = "qt5ct/qt5ct.conf"
)

// currentQtStyleEngine is the engine DMS runs with, whoever set it, while its
// Qt 6 plugin is installed.
func currentQtStyleEngine() qtStyleEngine {
	env := StartupQtPlatformThemeEnv()
	id := env.Applied
	if id == "" {
		id = env.PlatformTheme
	}
	switch id {
	case "qtengine":
		if qtPlatformThemeInstalled("qtengine") {
			return qtStyleQtengine
		}
	case "qt5ct", "qt6ct":
		// One plugin answers to both ids, and Qt 6 apps need it.
		if qtPlatformThemeInstalled("qt5ct") {
			return qtStyleQtct
		}
	}
	return qtStyleNone
}

// QtStyles returns the selectable styles and the one the engine in use has
// configured, or nil without such an engine. A configured style that isn't
// installed stays in the list, so the picker can still show it.
func QtStyles() (styles []string, current string) {
	engine := currentQtStyleEngine()
	if engine == qtStyleNone {
		return nil, ""
	}
	current = readQtStyle(engine)
	styles = InstalledQtStyles()
	if i := slices.IndexFunc(styles, func(s string) bool { return strings.EqualFold(s, current) }); i >= 0 {
		return styles, styles[i]
	}
	return append(styles, current), current
}

// qtengineReadPath is the file qtengine itself loads. Unlike ResolveQtengineConfig
// it knows no fallback to /etc/xdg or the example config, which qtengine ignores.
func qtengineReadPath() string {
	var paths []string
	if env := os.Getenv("QTENGINE_CONFIG"); env != "" {
		paths = append(paths, env)
	}
	if env := os.Getenv("XDG_CONFIG_HOME"); env != "" {
		paths = append(paths, filepath.Join(env, "qtengine", "config.json"))
	}
	if env := os.Getenv("HOME"); env != "" {
		paths = append(paths, filepath.Join(env, ".config", "qtengine", "config.json"))
	}
	for _, dir := range filepath.SplitList(os.Getenv("XDG_CONFIG_DIRS")) {
		paths = append(paths, filepath.Join(dir, "qtengine", "config.json"))
	}
	for _, path := range paths {
		if fileExists(path) {
			return path
		}
	}
	return ""
}

func qtengineReadStyle() string {
	path := qtengineReadPath()
	if path == "" {
		return ""
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	_, theme, _ := parseQtengineConfig(data)
	style, _ := theme["style"].(string)
	return style
}

func readQtStyle(engine qtStyleEngine) string {
	var style string
	switch engine {
	case qtStyleQtengine:
		style = qtengineReadStyle()
	case qtStyleQtct:
		style = qtctStyle(filepath.Join(utils.XDGConfigHome(), qtct6ConfigFile))
	}
	if style == "" {
		return qtBuiltinStyle
	}
	return style
}

// SetQtStyle writes the style to the config of the engine in use and, outside
// Plasma, to kdeglobals, which KDE apps read instead. The style must be one of
// InstalledQtStyles.
func SetQtStyle(style string) error {
	engine := currentQtStyleEngine()
	if err := setQtStyle(engine, style, InstalledQtStyles()); err != nil {
		return err
	}
	writeKdeWidgetStyle("", style)
	return nil
}

func setQtStyle(engine qtStyleEngine, style string, known []string) error {
	i := slices.IndexFunc(known, func(s string) bool { return strings.EqualFold(s, style) })
	if i < 0 {
		return fmt.Errorf("the Qt style %q is not installed", style)
	}
	style = known[i]

	qtConfigMu.Lock()
	defer qtConfigMu.Unlock()
	switch engine {
	case qtStyleQtengine:
		return setQtengineStyle(style)
	case qtStyleQtct:
		return setQtctStyle(style)
	}
	return errors.New("no Qt theme engine in use")
}

func setQtengineStyle(style string) error {
	target := ResolveQtengineConfig("")
	path := resolveFileLink(target.Path)
	cfg, theme, mode, err := loadQtengineConfig(target, path)
	if err != nil {
		return err
	}
	if target.ReadOnly {
		if cur, _ := theme["style"].(string); target.Exists && cur == style {
			return nil
		}
		return fmt.Errorf("%w: %s", ErrQtengineConfigReadOnly, target.Path)
	}
	theme["style"] = style
	// A config created from a fallback gets the DMS colors, as the sync does.
	if scheme := QtengineColorSchemePath(); !target.Exists && fileExists(scheme) {
		theme["colorScheme"] = scheme
	}
	return saveQtengineConfig(path, cfg, theme, mode)
}

// setQtctStyle edits qt6ct.conf, and qt5ct.conf when qt5ct is installed. Every
// file is checked first, so a read-only one leaves the others as they were.
func setQtctStyle(style string) error {
	files := []string{filepath.Join(utils.XDGConfigHome(), qtct6ConfigFile)}
	if utils.CommandExists("qt5ct") {
		files = append(files, filepath.Join(utils.XDGConfigHome(), qtct5ConfigFile))
	}
	type edit struct {
		path string
		data []byte
		mode os.FileMode
	}
	var edits []edit
	for _, file := range files {
		path := resolveFileLink(file)
		old, err := os.ReadFile(path)
		if err != nil && !errors.Is(err, os.ErrNotExist) {
			return fmt.Errorf("failed to read %s: %w", path, err)
		}
		next := []byte(setINIStyle(string(old), style))
		mode := os.FileMode(0o644)
		if info, err := os.Stat(path); err == nil {
			mode = info.Mode().Perm()
		}
		if bytes.Equal(old, next) {
			continue
		}
		if !qtengineConfigWritable(path) {
			return fmt.Errorf("%s is read-only", file)
		}
		edits = append(edits, edit{path, next, mode})
	}
	for _, e := range edits {
		if err := writeFileAtomic(e.path, e.data, e.mode); err != nil {
			return err
		}
	}
	return nil
}

// qtctAppearanceStyle finds the [Appearance] section: the index of its first
// header (-1 when missing) and of every style line inside it.
func qtctAppearanceStyle(lines []string) (header int, styleLines []int) {
	header = -1
	inGroup := false
	for i, l := range lines {
		t := strings.TrimSpace(l)
		if strings.HasPrefix(t, "[") {
			inGroup = t == qtctConfigGroup
			if inGroup && header < 0 {
				header = i
			}
		} else if key, _, ok := strings.Cut(t, "="); inGroup && ok && strings.TrimSpace(key) == qtctConfigStyle {
			styleLines = append(styleLines, i)
		}
	}
	return header, styleLines
}

// qtctStyle returns the style key of the [Appearance] section, or "".
func qtctStyle(path string) string {
	data, err := os.ReadFile(resolveFileLink(path))
	if err != nil {
		return ""
	}
	lines := strings.Split(string(data), "\n")
	_, styleLines := qtctAppearanceStyle(lines)
	if len(styleLines) == 0 {
		return ""
	}
	_, value, _ := strings.Cut(lines[styleLines[len(styleLines)-1]], "=")
	return strings.Trim(strings.TrimSpace(value), `"`)
}

// setINIStyle sets the style key of the [Appearance] section and leaves every
// other line and section as it is. A missing key is added at the top of the
// section, as qt.sh does for its keys.
func setINIStyle(content, style string) string {
	line := qtctConfigStyle + "=" + style
	lines := strings.Split(content, "\n")
	header, styleLines := qtctAppearanceStyle(lines)
	for _, i := range styleLines {
		lines[i] = line
	}
	switch {
	case len(styleLines) > 0:
		return strings.Join(lines, "\n")
	case header >= 0:
		return strings.Join(slices.Insert(lines, header+1, line), "\n")
	case content == "":
		return qtctConfigGroup + "\n" + line + "\n"
	}
	if !strings.HasSuffix(content, "\n") {
		content += "\n"
	}
	return content + "\n" + qtctConfigGroup + "\n" + line + "\n"
}
