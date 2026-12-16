package iconfolders

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"

	duxicons "github.com/duxlabs-dev/dux-icons"
	"github.com/duxlabs-dev/dux-shell/core/internal/lazyregexp"
)

const (
	// SelfBuilt is the pack whose own command builds the whole theme in the DMS colors.
	SelfBuilt = "dux-icons"

	selfBuiltLabel = "Dux Icons"
	indexHeader    = "[Icon Theme]\n"
	// pathsFile is written by the pack: each Icon= value that is a file path, by the icon built from it.
	pathsFile = "icon-paths.json"
	bareDir   = "bare/apps"
	// legacyCutoutsDir is the old DMS cut-out cache.
	legacyCutoutsDir = "icon-cutouts"
)

var shapeName = lazyregexp.New(`^[a-z0-9][a-z0-9-]{0,31}$`)

type selfBuiltSession interface {
	fingerprint() string
	sources() (map[string]string, error)
	build(tiles *duxicons.TilesConfig) (duxicons.BuildResult, error)
}

type selfBuiltEngine interface {
	salt() string
	capabilities() []string
	fingerprint() (string, error)
	open(opts duxicons.Options) (selfBuiltSession, error)
}

type duxIconsEngine struct{}

func (duxIconsEngine) salt() string           { return "" }
func (duxIconsEngine) capabilities() []string { return duxicons.Capabilities() }
func (duxIconsEngine) fingerprint() (string, error) {
	return duxicons.Fingerprint(nil)
}
func (duxIconsEngine) open(opts duxicons.Options) (selfBuiltSession, error) {
	sess, err := duxicons.OpenSession(opts)
	if err != nil {
		return nil, err
	}
	return duxIconsSession{sess}, nil
}

type duxIconsSession struct {
	*duxicons.Session
}

func (s duxIconsSession) fingerprint() string { return s.Fingerprint() }
func (s duxIconsSession) sources() (map[string]string, error) {
	return s.VendorSources()
}
func (s duxIconsSession) build(tiles *duxicons.TilesConfig) (duxicons.BuildResult, error) {
	return s.Build(tiles)
}

func (o *Options) selfBuiltEngine() selfBuiltEngine {
	if o.engine != nil {
		return o.engine
	}
	return duxIconsEngine{}
}

// findInstalledGenerator locates the dux-icons binary on PATH or ~/.local/bin.
func findInstalledGenerator() string {
	if path, err := exec.LookPath(SelfBuilt); err == nil {
		return path
	}
	// A session started by systemd often has no ~/.local/bin on PATH.
	home, err := os.UserHomeDir()
	if err != nil {
		return ""
	}
	path := filepath.Join(home, ".local", "bin", SelfBuilt)
	if info, err := os.Stat(path); err == nil && info.Mode().IsRegular() && info.Mode()&0o111 != 0 {
		return path
	}
	return ""
}

func (o *Options) hasSelfBuilt() bool {
	return o.engine != nil || findInstalledGenerator() != ""
}

// applySelfBuilt names the theme after what was built via the in-process dux-icons session.
func (o *Options) applySelfBuilt(prev State) (State, error) {
	if !o.hasSelfBuilt() {
		return State{}, forget(o.StateDir)
	}
	// Runs on every theme apply, so with nothing changed neither the source listing nor the build runs.
	own := o.ownKey()
	if o.unchangedSince(prev, own) {
		return prev, nil
	}
	if prev.Key != "" {
		if cached := readPrevState(o.StateDir); cached.Key != "" && o.unchangedSince(cached, own) {
			return o.commit(cached, prev)
		}
	}
	primary, onPrimary, err := loadPrimary(filepath.Join(o.StateDir, "dms-colors.json"), o.Mode)
	if err != nil {
		return o.surviving(prev), err
	}
	ramp, err := o.themeRamp(primary, onPrimary)
	if err != nil {
		return o.surviving(prev), err
	}
	// Named like a crashed run's leftover, so prune removes it if this run dies.
	staging := filepath.Join(o.IconsDir, "."+SelfBuilt+"-dms-00000000.tmp-"+strconv.Itoa(os.Getpid()))
	duxOpts, err := o.duxIconsOptions(staging, ramp)
	if err != nil {
		return o.surviving(prev), err
	}
	if err := os.MkdirAll(o.IconsDir, 0o755); err != nil {
		return o.surviving(prev), err
	}

	defer os.RemoveAll(staging)
	if err := os.RemoveAll(staging); err != nil {
		return o.surviving(prev), err
	}

	sess, err := o.selfBuiltEngine().open(duxOpts)
	if err != nil {
		return o.surviving(prev), err
	}
	tiles, sourcesOK := o.buildTiles(sess, primary, ramp)
	res, err := sess.build(tiles)
	if err != nil {
		return o.surviving(prev), err
	}
	// dux-icons caches its own cut-outs now.
	_ = os.RemoveAll(filepath.Join(o.StateDir, legacyCutoutsDir))
	fingerprint := sess.fingerprint()
	if fingerprint == "" {
		fingerprint = res.Fingerprint
	}
	key := builtKey(own, fingerprint)
	if !sourcesOK {
		key = ""
	}
	if err := markGenerated(staging); err != nil {
		return o.surviving(prev), err
	}
	inputs, err := treeHash(staging)
	if err != nil {
		return o.surviving(prev), err
	}

	name := appliedName(SelfBuilt, inputs)
	dir := filepath.Join(o.IconsDir, name)
	if !isGenerated(dir) {
		if _, err := os.Lstat(dir); err == nil {
			return o.surviving(prev), fmt.Errorf("%s: %w", dir, ErrOccupied)
		}
		if err := os.Rename(staging, dir); err != nil {
			return o.surviving(prev), err
		}
	}
	bare := hasBare(dir)
	if prev.Applied == name && prev.Dir == dir && prev.Bare == bare && prev.Key == key {
		return prev, nil
	}
	return o.commit(State{Base: SelfBuilt, Applied: name, Inputs: inputs, Dir: dir, Icons: pathIcons(dir), Bare: bare, Key: key}, prev)
}

func boolPtr(v bool) *bool { return &v }

func (o *Options) duxIconsOptions(out string, ramp Ramp) (duxicons.Options, error) {
	if o.Shape != "" && !shapeName().MatchString(o.Shape) {
		return duxicons.Options{}, fmt.Errorf("bad icon shape %q", o.Shape)
	}
	label := selfBuiltLabel
	style := o.appStyle()
	opts := duxicons.Options{
		Out:      out,
		Name:     &label,
		Tile:     ramp.Front,
		Glyph:    ramp.Glyph,
		Back:     ramp.Back,
		AppStyle: style,
		Shape:    o.Shape,
		Gradient: boolPtr(o.Gradient),
		// dux-icons cuts raster logos itself.
		AutoCutout: true,
	}
	if tone := clampTone(o.OwnTone); tone != ToneAuto && style == AppColor {
		f := float64(tone)
		opts.OwnTone = &f
	}
	if o.fileStyle() == FilesColor {
		opts.FilesStyle = FilesColor
	}
	if tile := o.ownTile(); tile != OwnTileAuto && style == AppColor {
		opts.OwnTile = tile
	}
	if o.Shadow {
		opts.Shadow = boolPtr(true)
	}
	if strength := clampTone(o.FinishStrength); strength != ToneAuto {
		f := float64(strength)
		opts.FinishStrength = &f
	}
	if o.MinRaster > 0 {
		m := o.MinRaster
		opts.MinRaster = &m
	}
	for _, off := range []struct {
		flag bool
		set  func()
	}{
		{o.NoHighlight, func() { opts.Highlight = boolPtr(false) }},
		{o.NoInitials, func() { opts.Initials = boolPtr(false) }},
		{o.NoOpticalSize, func() { opts.OpticalSize = boolPtr(false) }},
		{o.NoPlateBleed, func() { opts.PlateBleed = boolPtr(false) }},
		{o.NoSmallSizes, func() { opts.SmallSizes = boolPtr(false) }},
		{o.NoSymbolic, func() { opts.Symbolic = boolPtr(false) }},
		{o.NoFolderColors, func() { opts.FolderColors = boolPtr(false) }},
	} {
		if off.flag {
			off.set()
		}
	}
	return opts, nil
}

// hasBare reports whether the pack wrote tile-free app icons.
func hasBare(dir string) bool {
	info, err := os.Stat(filepath.Join(dir, bareDir))
	return err == nil && info.IsDir()
}

// pathIcons reads the icons that stand in for file paths, which no theme lookup would find.
func pathIcons(dir string) map[string]string {
	data, err := readPlain(filepath.Join(dir, pathsFile))
	if err != nil {
		return nil
	}
	var listed map[string]string
	if json.Unmarshal(data, &listed) != nil {
		return nil
	}
	icons := map[string]string{}
	for path, rel := range listed {
		if !filepath.IsLocal(rel) {
			continue
		}
		if info, err := os.Stat(filepath.Join(dir, rel)); err == nil && info.Mode().IsRegular() {
			icons[path] = rel
		}
	}
	return icons
}

// markGenerated adds the key that lets prune delete the directory and nothing it did not write.
func markGenerated(dir string) error {
	path := filepath.Join(dir, "index.theme")
	data, err := readPlain(path)
	if err != nil || !bytes.HasPrefix(data, []byte(indexHeader)) {
		return fmt.Errorf("%s is not an icon theme index", path)
	}
	marked := slices.Concat([]byte(indexHeader+"Hidden=true\n"+generatedKey+"\n"), data[len(indexHeader):])
	return os.WriteFile(path, marked, 0o644)
}

// treeHash covers every path, link target and file content, so equal names mean equal themes.
func treeHash(root string) (string, error) {
	sum := sha256.New()
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		switch {
		case entry.IsDir():
			fmt.Fprintf(sum, "d\x00%s\x00", rel)
		case entry.Type()&fs.ModeSymlink != 0:
			target, err := os.Readlink(path)
			if err != nil {
				return err
			}
			fmt.Fprintf(sum, "l\x00%s\x00%s\x00", rel, target)
		case entry.Type().IsRegular():
			data, err := os.ReadFile(path)
			if err != nil {
				return err
			}
			fmt.Fprintf(sum, "f\x00%s\x00%d\x00", rel, len(data))
			sum.Write(data)
		default:
			return errors.New(rel + " is not a file, link or directory")
		}
		return nil
	})
	if err != nil {
		return "", err
	}
	return hex.EncodeToString(sum.Sum(nil)[:16]), nil
}
