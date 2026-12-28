package iconfolders

import (
	"encoding/json"
	"image"
	"maps"
	"math"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"sync"
	"sync/atomic"

	"github.com/duxlabs-dev/dux-go/atomicfile"
	"github.com/duxlabs-dev/dux-go/material/color"
	"github.com/duxlabs-dev/dux-go/material/quantizer"
	duxicons "github.com/duxlabs-dev/dux-icons"
	"github.com/duxlabs-dev/dux-shell/core/internal/colorseed"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
)

const (
	// PlateSeedsFile caches what each app logo was sampled to in the state dir, so rebuilds after every theme change stay cheap.
	PlateSeedsFile = "icon-plate-seeds.json"
	// plateSeedsVersion changes whenever an entry would sample differently; an older cache is dropped.
	plateSeedsVersion = 5

	// The pack's own apps keep the theme tile.
	ownAppPrefix = "dev.duxlabs."
	// A logo is small; the quantizer sees at most this many pixels on a side.
	tileSampleDim = 128
	tileMaxColors = 128
	// Below this a logo reads as gray, black or white, and keeps the theme tile.
	minSeedChroma = 8.0
	// Anything bigger is not an app logo worth decoding.
	tileMaxFileSize = 8 << 20
	tileWorkers     = 4
)

var tileFormats = []string{".svg", ".svgz", ".png", ".jpg", ".jpeg"}

// dumpWarned keeps the log to one line while source listing keeps failing.
var dumpWarned atomic.Bool

// GeneratorOptions names the pack options a settings page can offer, as Probe.Options lists them.
var GeneratorOptions = duxicons.Capabilities()

// untiledShape draws app icons without a tile, so no app takes a tile color of its own.
const untiledShape = "none"

// buildTiles constructs in-memory tile overrides for the current style, returning whether source discovery succeeded.
func (o *Options) buildTiles(sess selfBuiltSession, primary string, ramp Ramp) (*duxicons.TilesConfig, bool) {
	spec, err := o.tileSpec(primary)
	if err != nil {
		log.Warnf("Icon tiles: %v", err)
		return nil, false
	}
	cfg := duxicons.TilesConfig{Apps: map[string]duxicons.Tile{}}
	sourcesOK := true
	switch {
	case spec.uniform():
		cfg.Apps, sourcesOK = o.uniformTiles(sess, spec)
		cfg.Shell, cfg.Dux = spec.uniformPalettes()
	default:
		if spec.color != TileTheme && spec.shape != untiledShape {
			var apps map[string]duxicons.Tile
			apps, sourcesOK = o.appTiles(sess, spec)
			if len(apps) > 0 {
				maps.Copy(cfg.Apps, apps)
			}
		}
		cfg.Shell, cfg.Dux = spec.ownPalettes(ramp, len(cfg.Apps) > 0)
	}
	if tilesEmpty(cfg) {
		return nil, sourcesOK
	}
	return &cfg, sourcesOK
}

// appTiles colors each app from its own logo, or returns none to keep the theme tiles.
func (o *Options) appTiles(sess selfBuiltSession, spec tileSpec) (map[string]duxicons.Tile, bool) {
	sources, ok := o.listSources(sess)
	if !ok {
		return nil, false
	}
	// Only absolute paths in a format a logo can be sampled from; the rest take the fallback below.
	sampled := sourcesIn(sources, tileFormats)
	seeds := loadPlateSeeds(o.StateDir)
	logos := seeds.resolve(sampled, o.colorSource())
	seeds.save(sampled)

	apps := make(map[string]duxicons.Tile, len(sources))
	for name := range sources {
		apps[name] = spec.tileFor(logos[name])
	}
	return apps, true
}

// uniformTiles puts every app on the themed styles' one tile; the pack cuts raster logos itself.
// Apps the pack cannot list fall back to the pack's own uniform tile, as the shell icons wear.
func (o *Options) uniformTiles(sess selfBuiltSession, spec tileSpec) (map[string]duxicons.Tile, bool) {
	sources, ok := o.listSources(sess)
	if !ok {
		return map[string]duxicons.Tile{}, false
	}
	tile := spec.uniformTile()
	apps := make(map[string]duxicons.Tile, len(sources))
	for name := range sources {
		apps[name] = tile
	}
	return apps, true
}

func (o *Options) listSources(sess selfBuiltSession) (map[string]string, bool) {
	raw, err := sess.sources()
	if err != nil {
		if !dumpWarned.Swap(true) {
			log.Warnf("Icon tiles: cannot list app icons, keeping the theme tiles: %v", err)
		}
		return nil, false
	}
	dumpWarned.Store(false)
	sources := make(map[string]string, len(raw))
	for name, path := range raw {
		if name != "" && !strings.HasPrefix(name, ownAppPrefix) {
			sources[name] = path
		}
	}
	return sources, true
}

// sourcesIn keeps the absolute paths in one of formats.
func sourcesIn(sources map[string]string, formats []string) map[string]string {
	kept := map[string]string{}
	for name, path := range sources {
		if filepath.IsAbs(path) && slices.Contains(formats, strings.ToLower(filepath.Ext(path))) {
			kept[name] = path
		}
	}
	return kept
}

// plateSeed is one logo's seed and the plate it is drawn on, either "" for none, for the file as it was when sampled.
type plateSeed struct {
	Size    int64     `json:"size"`
	ModTime int64     `json:"modTime"`
	Seed    string    `json:"seed"`
	Plate   string    `json:"plate,omitempty"`
	Reach   float64   `json:"reach,omitempty"`
	Spread  []float64 `json:"spread,omitempty"`
}

type plateSeeds struct {
	path    string
	Version int                  `json:"version"`
	Entries map[string]plateSeed `json:"entries"`
	dirty   bool
}

// plateSeedKey joins a logo's path and color source; the source never holds a "|", so the last one splits them.
func plateSeedKey(path, source string) string {
	return path + "|" + source
}

func plateSeedPath(key string) string {
	if i := strings.LastIndex(key, "|"); i >= 0 {
		return key[:i]
	}
	return key
}

func loadPlateSeeds(stateDir string) *plateSeeds {
	c := &plateSeeds{path: filepath.Join(stateDir, PlateSeedsFile), Version: plateSeedsVersion, Entries: map[string]plateSeed{}}
	data, err := os.ReadFile(c.path)
	if err != nil {
		return c
	}
	// A cache with no version never matches this one.
	c.Version = 0
	if json.Unmarshal(data, c) != nil || c.Entries == nil || c.Version != plateSeedsVersion {
		c.Version, c.Entries, c.dirty = plateSeedsVersion, map[string]plateSeed{}, true
	}
	return c
}

// resolve returns what each app's logo was sampled to, sampling only logos the cache does not hold as they are now.
// An app whose logo has neither a usable color nor a plate, or cannot be read, is left out.
func (c *plateSeeds) resolve(sources map[string]string, source string) map[string]logo {
	type job struct {
		path string
		key  string
		size int64
		mod  int64
	}
	seeds := map[string]plateSeed{}
	var jobs []job
	queued := map[string]bool{}
	for _, path := range sources {
		info, err := os.Stat(path)
		if err != nil || !info.Mode().IsRegular() || info.Size() > tileMaxFileSize {
			continue
		}
		key := plateSeedKey(path, source)
		if entry, ok := c.Entries[key]; ok && entry.Size == info.Size() && entry.ModTime == info.ModTime().UnixNano() {
			seeds[path] = entry
			continue
		}
		if !queued[key] {
			queued[key] = true
			jobs = append(jobs, job{path: path, key: key, size: info.Size(), mod: info.ModTime().UnixNano()})
		}
	}

	var mu sync.Mutex
	parallel(jobs, func(j job) {
		entry := sampleLogo(j.path, source)
		entry.Size, entry.ModTime = j.size, j.mod
		mu.Lock()
		seeds[j.path] = entry
		c.Entries[j.key] = entry
		c.dirty = true
		mu.Unlock()
	})

	found := map[string]logo{}
	for name, path := range sources {
		entry, ok := seeds[path]
		if !ok {
			continue
		}
		var l logo
		if hct, err := parseHct(entry.Seed); entry.Seed != "" && err == nil {
			l.seed, l.seeded = hct, true
		}
		var plate color.ARGB
		if entry.Plate != "" && plate.UnmarshalText([]byte(entry.Plate)) == nil && entry.Reach > 0 {
			l.plate, l.plated, l.reach, l.spread = plate, true, entry.Reach, entry.Spread
		}
		if l.seeded || l.plated {
			found[name] = l
		}
	}
	return found
}

// save drops the logos no app uses and writes the cache if anything changed.
func (c *plateSeeds) save(sources map[string]string) {
	used := map[string]bool{}
	for _, path := range sources {
		used[path] = true
	}
	for key := range c.Entries {
		if !used[plateSeedPath(key)] {
			delete(c.Entries, key)
			c.dirty = true
		}
	}
	if !c.dirty {
		return
	}
	data, err := json.Marshal(c)
	if err != nil {
		return
	}
	if err := atomicfile.WriteFileMkdir(c.path, append(data, '\n'), 0o644, 0o755); err != nil {
		log.Warnf("Icon tiles: failed to write %s: %v", c.path, err)
	}
	c.dirty = false
}

// sampleLogo returns the logo's seed and plate as hex, "" for none; a broken file is logged, never fatal.
func sampleLogo(path, source string) (entry plateSeed) {
	defer func() {
		if r := recover(); r != nil {
			log.Warnf("Icon tiles: skipping %s: %v", path, r)
			entry = plateSeed{}
		}
	}()
	img, err := colorseed.IconImage(path, tileSampleDim)
	if err != nil {
		log.Warnf("Icon tiles: skipping %s: %v", path, err)
		return plateSeed{}
	}
	// Stored and reused as hex, so a cached seed gives the same tile as a fresh one.
	if hct, ok := seedOf(img, source); ok {
		entry.Seed = hct.ToARGB().HexRGB()
	}
	if plate, ok := colorseed.Plate(img); ok {
		entry.Plate, entry.Spread = plate.HexRGB(), colorseed.Spread(img)
		for i, v := range entry.Spread {
			entry.Spread[i] = math.Round(v*1000) / 1000
		}
		entry.Reach = slices.Max(entry.Spread)
	}
	return entry
}

func seedOf(img image.Image, source string) (color.Hct, bool) {
	pixels := colorseed.Pixels(img, tileSampleDim, colorseed.HalfOpaque)
	if len(pixels) == 0 {
		return color.Hct{}, false
	}
	population := quantizer.QuantizeCelebi(pixels, tileMaxColors)
	if source == SourceCommon {
		return colorseed.Common(population, minSeedChroma)
	}
	return colorseed.ScoreIcon(img, population, minSeedChroma)
}

// parallel runs fn over jobs on at most tileWorkers goroutines, all done when it returns.
func parallel[T any](jobs []T, fn func(T)) {
	if len(jobs) == 0 {
		return
	}
	var wg sync.WaitGroup
	work := make(chan T)
	for range min(tileWorkers, runtime.NumCPU(), len(jobs)) {
		wg.Go(func() {
			for j := range work {
				fn(j)
			}
		})
	}
	for _, j := range jobs {
		work <- j
	}
	close(work)
	wg.Wait()
}
