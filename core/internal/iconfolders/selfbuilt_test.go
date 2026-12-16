package iconfolders

import (
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"testing"

	duxicons "github.com/duxlabs-dev/dux-icons"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

type fakeEngine struct {
	mu         sync.Mutex
	caps       []string
	fp         string
	dumpFP     string
	engineSalt string
	dumpFail   bool
	buildFail  bool
	noIndex    bool
	bare       bool
	paths      string
	sources    map[string]string
	buildCalls int
	dumpCalls  int
	fpCalls    int
	lastOpts   duxicons.Options
	lastTiles  *duxicons.TilesConfig
}

func (f *fakeEngine) salt() string {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.engineSalt
}

func (f *fakeEngine) capabilities() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.caps != nil {
		return f.caps
	}
	return GeneratorOptions
}

func (f *fakeEngine) fingerprint() (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.fpCalls++
	if f.fp == "" {
		return "", errors.New("no fingerprint")
	}
	return f.fp, nil
}

func (f *fakeEngine) open(opts duxicons.Options) (selfBuiltSession, error) {
	return &fakeSession{eng: f, opts: opts}, nil
}

type fakeSession struct {
	eng  *fakeEngine
	opts duxicons.Options
}

func (s *fakeSession) fingerprint() string {
	s.eng.mu.Lock()
	defer s.eng.mu.Unlock()
	if s.eng.dumpFP != "" {
		return s.eng.dumpFP
	}
	return s.eng.fp
}

func (s *fakeSession) sources() (map[string]string, error) {
	s.eng.mu.Lock()
	defer s.eng.mu.Unlock()
	s.eng.dumpCalls++
	if s.eng.dumpFail {
		return nil, errors.New("timed out")
	}
	if s.eng.sources == nil {
		return map[string]string{}, nil
	}
	return maps.Clone(s.eng.sources), nil
}

func (s *fakeSession) build(tiles *duxicons.TilesConfig) (duxicons.BuildResult, error) {
	s.eng.mu.Lock()
	defer s.eng.mu.Unlock()
	if s.eng.buildFail {
		return duxicons.BuildResult{}, errors.New("cannot build")
	}
	s.eng.buildCalls++
	s.eng.lastOpts = s.opts
	s.eng.lastTiles = tiles

	out := s.opts.Out
	if err := os.MkdirAll(filepath.Join(out, "scalable/places"), 0o755); err != nil {
		return duxicons.BuildResult{}, err
	}
	name := "Dux Icons"
	if s.opts.Name != nil {
		name = *s.opts.Name
	}
	if !s.eng.noIndex {
		index := fmt.Sprintf("[Icon Theme]\nName=%s\nDirectories=scalable/places\n", name)
		if err := os.WriteFile(filepath.Join(out, "index.theme"), []byte(index), 0o644); err != nil {
			return duxicons.BuildResult{}, err
		}
	}
	folder := fmt.Sprintf("%s %s %s %s", s.opts.Tile, s.opts.Glyph, s.opts.Back, s.opts.AppStyle)
	if err := os.WriteFile(filepath.Join(out, "scalable/places/folder.svg"), []byte(folder), 0o644); err != nil {
		return duxicons.BuildResult{}, err
	}
	if err := os.Symlink("folder.svg", filepath.Join(out, "scalable/places/inode-directory.svg")); err != nil {
		return duxicons.BuildResult{}, err
	}
	shape := "default"
	if s.opts.Shape != "" {
		shape = s.opts.Shape
	}
	grad := "flat"
	if s.opts.Gradient != nil && *s.opts.Gradient {
		grad = "shaded"
	}
	if err := os.WriteFile(filepath.Join(out, "scalable/places/style"), []byte(shape+" "+grad), 0o644); err != nil {
		return duxicons.BuildResult{}, err
	}
	if s.eng.paths != "" {
		if err := os.WriteFile(filepath.Join(out, pathsFile), []byte(s.eng.paths), 0o644); err != nil {
			return duxicons.BuildResult{}, err
		}
	}
	if s.eng.bare {
		if err := os.MkdirAll(filepath.Join(out, bareDir), 0o755); err != nil {
			return duxicons.BuildResult{}, err
		}
	}
	if s.opts.OwnTone != nil {
		tone := strconv.FormatFloat(*s.opts.OwnTone, 'f', -1, 64)
		if err := os.WriteFile(filepath.Join(out, "scalable/places/own-tone"), []byte(tone), 0o644); err != nil {
			return duxicons.BuildResult{}, err
		}
	}
	if s.opts.FilesStyle != "" {
		if err := os.WriteFile(filepath.Join(out, "scalable/places/files-style"), []byte(s.opts.FilesStyle), 0o644); err != nil {
			return duxicons.BuildResult{}, err
		}
	}
	if tiles != nil {
		data, err := json.Marshal(tiles)
		if err != nil {
			return duxicons.BuildResult{}, err
		}
		if err := os.WriteFile(filepath.Join(out, "tiles.json"), data, 0o644); err != nil {
			return duxicons.BuildResult{}, err
		}
	}
	return duxicons.BuildResult{Fingerprint: s.eng.fp}, nil
}

type selfEnv struct {
	env
	eng *fakeEngine
}

func newSelfEnv(t *testing.T) selfEnv {
	return selfEnv{env: newEnv(t), eng: &fakeEngine{}}
}

func (e selfEnv) opts() Options {
	o := e.env.opts(SelfBuilt)
	o.engine = e.eng
	return o
}

func (e selfEnv) apply(style string) State {
	o := e.opts()
	o.AppStyle = style
	state, err := Apply(o)
	require.NoError(e.t, err)
	return state
}

func (e selfEnv) setSources(apps map[string]string) {
	e.eng.mu.Lock()
	e.eng.sources = apps
	e.eng.mu.Unlock()
}

func TestSelfBuiltPackIsNamedAfterItsContent(t *testing.T) {
	e := newSelfEnv(t)
	ramp := e.colors("#69b2ff", "#003055")

	state := e.apply(AppColor)
	require.Regexp(t, regexp.MustCompile(`^dux-icons-dms-[0-9a-f]{8}$`), state.Applied)
	assert.Equal(t, "dux-icons-dms-"+state.Inputs[:8], state.Applied)
	assert.Equal(t, SelfBuilt, state.Base)
	assert.Equal(t, filepath.Join(e.icons, state.Applied), state.Dir)
	assert.Equal(t, state, ReadState(e.state))
	assert.Equal(t, []string{state.Applied}, e.generated(), "the staging directory must be gone")

	assert.Equal(t, ramp.Front+" "+ramp.Glyph+" "+ramp.Back+" color", e.overlay(state.Applied, "scalable/places/folder.svg"))
	index := e.overlay(state.Applied, "index.theme")
	assert.Contains(t, index, "[Icon Theme]\nHidden=true\n"+generatedKey+"\nName=Dux Icons\n")
	target, err := os.Readlink(filepath.Join(state.Dir, "scalable/places/inode-directory.svg"))
	require.NoError(t, err)
	assert.Equal(t, "folder.svg", target)

	assert.Equal(t, state, e.apply(AppColor), "the same build keeps its name")
	assert.Equal(t, []string{state.Applied}, e.generated())

	mono := e.apply(AppThemed)
	assert.NotEqual(t, state.Applied, mono.Applied)
	assert.Contains(t, e.overlay(mono.Applied, "scalable/places/folder.svg"), " themed")
	assert.ElementsMatch(t, []string{state.Applied, mono.Applied}, e.generated(), "running apps may still read the previous one")

	e.colors("#a1d39a", "#0a390f")
	recolored := e.apply(AppThemed)
	assert.ElementsMatch(t, []string{mono.Applied, recolored.Applied}, e.generated())

	require.NoError(t, Clear(e.opts()))
	assert.Empty(t, e.generated())
	assert.Equal(t, State{}, ReadState(e.state))
}

func TestSelfBuiltPackTakesItsShapeAndShading(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")

	plain := e.apply(AppColor)
	assert.Equal(t, "default flat", e.overlay(plain.Applied, "scalable/places/style"))

	o := e.opts()
	o.Shape, o.Gradient = "squircle", true
	styled, err := Apply(o)
	require.NoError(t, err)
	assert.NotEqual(t, plain.Applied, styled.Applied)
	assert.Equal(t, "squircle shaded", e.overlay(styled.Applied, "scalable/places/style"))

	o.Shape = "../square"
	state, err := Apply(o)
	require.ErrorContains(t, err, "bad icon shape")
	assert.Equal(t, styled, state)
	assert.ElementsMatch(t, []string{plain.Applied, styled.Applied}, e.generated())
}

func TestSelfBuiltPackTakesItsFileStyle(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")

	plain := e.apply(AppColor)
	o := e.opts()
	o.FileStyle = FilesStandard
	standard, err := Apply(o)
	require.NoError(t, err)
	assert.Equal(t, plain, standard, "standard is the build without the flag")
	assert.NoFileExists(t, filepath.Join(e.icons, plain.Applied, "scalable/places/files-style"))

	o.FileStyle = FilesColor
	colored, err := Apply(o)
	require.NoError(t, err)
	assert.NotEqual(t, plain.Applied, colored.Applied, "a new file style is a new theme")
	assert.Equal(t, "color", e.overlay(colored.Applied, "scalable/places/files-style"))
}

func TestSelfBuiltPackListsTheIconsThatStandInForFilePaths(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	e.eng.paths = `{"/opt/app/icon.png": "scalable/places/folder.svg", "/opt/gone.png": "scalable/places/absent.svg", "/opt/out.png": "../folder.svg"}`

	state := e.apply(AppColor)
	assert.Equal(t, map[string]string{"/opt/app/icon.png": "scalable/places/folder.svg"}, state.Icons)
	assert.Equal(t, state, ReadState(e.state))

	e.eng.paths = "not json"
	assert.Empty(t, e.apply(AppColor).Icons)
}

func TestSelfBuiltPackReportsItsTileFreeAppIcons(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	assert.False(t, e.apply(AppColor).Bare)

	e.eng.bare = true
	state := e.apply(AppColor)
	assert.True(t, state.Bare)
	assert.Equal(t, state, ReadState(e.state))

	// A state written before Bare existed names the same build.
	old := state
	old.Bare = false
	data, err := json.Marshal(old)
	require.NoError(t, err)
	o := e.opts()
	require.NoError(t, os.WriteFile(o.statePath(), data, 0o644))
	assert.True(t, e.apply(AppColor).Bare)
}

func TestSelfBuiltPackWithoutItsCommandIsLeftAsInstalled(t *testing.T) {
	e := newSelfEnv(t)
	t.Setenv("PATH", t.TempDir())
	t.Setenv("HOME", t.TempDir())
	missing := e.env.opts(SelfBuilt)

	state, err := Apply(missing)
	require.NoError(t, err)
	assert.Equal(t, State{}, state)
	assert.NoFileExists(t, filepath.Join(e.state, StateFile))
	assert.Empty(t, e.generated())

	assert.Equal(t, CodeNoGenerator, ProbeTheme(missing).Code)
	probe := ProbeTheme(e.opts())
	assert.Equal(t, CodeSelfColored, probe.Code)
	assert.False(t, probe.Supported, "the folder toggle has nothing to add to this pack")
	assert.Equal(t, GeneratorOptions, probe.Options)
	assert.Empty(t, e.generated(), "a probe builds nothing")
}

// The probe tells the settings page which options the built-in engine takes.
func TestSelfBuiltProbeListsThePacksOptions(t *testing.T) {
	e := newSelfEnv(t)
	assert.Equal(t, GeneratorOptions, ProbeTheme(e.opts()).Options)
	data, err := json.Marshal(ProbeTheme(e.opts()))
	require.NoError(t, err)
	assert.Contains(t, string(data), `"options":["highlight","own-tile","initials",`)
}

func TestSelfBuiltPackGlassStyle(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	e.setSources(map[string]string{"org.vector.App": "/nowhere/v.svg"})
	o := e.opts()
	o.AppStyle = AppGlass
	state, err := Apply(o)
	require.NoError(t, err)
	spec, err := o.tileSpec("#69b2ff")
	require.NoError(t, err)
	assert.Equal(t, AppGlass, strings.Fields(e.overlay(state.Applied, "scalable/places/folder.svg"))[3])
	var got duxicons.TilesConfig
	require.NoError(t, json.Unmarshal([]byte(e.overlay(state.Applied, "tiles.json")), &got))
	tile := spec.uniformTile()
	assert.Equal(t, tile, got.Apps["org.vector.App"])
	assert.Equal(t, &tile, got.Shell)
}

func TestSelfBuiltPackOptionsReachTheBuild(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	e.setSources(map[string]string{"org.red.App": "/nowhere/red.png"})

	o := e.opts()
	o.TileColor, o.MinRaster, o.NoHighlight, o.NoInitials = TileEdge, 48, true, true
	_, err := Apply(o)
	require.NoError(t, err)
	assert.Equal(t, "theme", e.eng.lastOpts.OwnTile)
	require.NotNil(t, e.eng.lastOpts.MinRaster)
	assert.Equal(t, 48, *e.eng.lastOpts.MinRaster)
	require.NotNil(t, e.eng.lastOpts.Highlight)
	assert.False(t, *e.eng.lastOpts.Highlight)
	require.NotNil(t, e.eng.lastOpts.Initials)
	assert.False(t, *e.eng.lastOpts.Initials)

	o.MinRaster, o.NoHighlight, o.NoInitials, o.OwnTile = 0, false, false, OwnTileAuto
	_, err = Apply(o)
	require.NoError(t, err)
	assert.Empty(t, e.eng.lastOpts.OwnTile)
	assert.Nil(t, e.eng.lastOpts.MinRaster)
	assert.Nil(t, e.eng.lastOpts.Highlight)
	assert.Nil(t, e.eng.lastOpts.Initials)
}

func TestSelfBuiltPackIsFoundInTheUserBinDir(t *testing.T) {
	bin := t.TempDir()
	gen := filepath.Join(bin, SelfBuilt)
	require.NoError(t, os.WriteFile(gen, []byte("#!/bin/sh\n"), 0o755))

	home := t.TempDir()
	t.Setenv("PATH", t.TempDir())
	t.Setenv("HOME", home)
	require.NoError(t, os.MkdirAll(filepath.Join(home, ".local", "bin"), 0o755))
	require.NoError(t, os.Symlink(gen, filepath.Join(home, ".local", "bin", SelfBuilt)))

	assert.Equal(t, filepath.Join(home, ".local", "bin", SelfBuilt), findInstalledGenerator())

	require.NoError(t, os.Chmod(gen, 0o644))
	assert.Empty(t, findInstalledGenerator(), "a file that cannot run is not the command")
}

func TestFailedSelfBuildKeepsThePreviousTheme(t *testing.T) {
	tests := []struct {
		name  string
		setup func(*fakeEngine)
		want  string
	}{
		{name: "the engine fails", setup: func(eng *fakeEngine) { eng.buildFail = true }, want: "cannot build"},
		{name: "the engine writes no index", setup: func(eng *fakeEngine) { eng.noIndex = true }, want: "is not an icon theme index"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			e := newSelfEnv(t)
			prev := e.apply(AppColor)
			e.colors("#a1d39a", "#0a390f")
			tc.setup(e.eng)

			state, err := Apply(e.opts())
			require.ErrorContains(t, err, tc.want)
			assert.Equal(t, prev, state)
			assert.Equal(t, prev, ReadState(e.state))
			assert.Equal(t, []string{prev.Applied}, e.generated())
		})
	}
}

func TestSelfBuiltPackNeverReplacesWhatItDidNotWrite(t *testing.T) {
	e := newSelfEnv(t)
	state := e.apply(AppColor)
	index := filepath.Join(state.Dir, "index.theme")
	require.NoError(t, os.WriteFile(index, []byte("[Icon Theme]\nName=Mine\n"), 0o644))
	require.NoError(t, os.Remove(filepath.Join(e.state, StateFile)))

	_, err := Apply(e.opts())
	require.ErrorIs(t, err, ErrOccupied)
	assert.Equal(t, "[Icon Theme]\nName=Mine\n", e.overlay(state.Applied, "index.theme"))
}
