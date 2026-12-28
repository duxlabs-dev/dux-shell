package iconfolders

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const (
	fingerprintA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	fingerprintB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
)

func (e selfEnv) applyOpts(o Options) State {
	state, err := Apply(o)
	require.NoError(e.t, err)
	return state
}

// tiledOpts colors app tiles from their logos, so a build also lists the pack's sources.
func (e selfEnv) tiledOpts() Options {
	o := e.opts()
	o.TileColor = TileApp
	return o
}

func TestSelfBuiltSkipsTheBuildWhenNothingChanged(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	e.eng.fp = fingerprintA
	e.setSources(map[string]string{"org.red.App": "/nowhere/red.png"})

	first := e.applyOpts(e.tiledOpts())
	require.Equal(t, 1, e.eng.buildCalls)
	require.Equal(t, 1, e.eng.dumpCalls)
	assert.Regexp(t, `^[0-9a-f]{32}-`+fingerprintA+`$`, first.Key)
	assert.Equal(t, 0, e.eng.fpCalls, "a build reports its fingerprint itself")
	assert.Equal(t, first, ReadState(e.state), "the key is committed with the state")

	for range 2 {
		assert.Equal(t, first, e.applyOpts(e.tiledOpts()))
	}
	assert.Equal(t, 1, e.eng.buildCalls, "nothing changed, so nothing is built")
	assert.Equal(t, 1, e.eng.dumpCalls, "nor are the sources listed again")
	assert.Equal(t, 2, e.eng.fpCalls)
}

func TestSelfBuiltRebuildsWhenAnInputChanges(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	e.eng.fp = fingerprintA
	o := e.opts()
	state := e.applyOpts(o)
	builds := 1

	rebuilt := func(why string, o Options, asked int) {
		t.Helper()
		fingerprinted := e.eng.fpCalls
		next := e.applyOpts(o)
		builds++
		require.Equal(t, builds, e.eng.buildCalls, why)
		assert.Equal(t, fingerprinted+asked, e.eng.fpCalls, why)
		assert.NotEqual(t, state.Key, next.Key, why)
		state = e.applyOpts(o)
		assert.Equal(t, next, state, why+": and the new key holds")
		require.Equal(t, builds, e.eng.buildCalls, why+": once")
	}

	// What DMS decides itself needs no fingerprint to tell it changed.
	o.Shape = "square"
	rebuilt("an argument", o, 0)
	o.TileColor = TileRing
	rebuilt("a tile option", o, 0)
	o.NoHighlight = true
	rebuilt("the highlight", o, 0)
	o.OwnTile = OwnTileDeep
	rebuilt("the own tile", o, 0)
	o.NoInitials = true
	rebuilt("the initials", o, 0)
	e.colors("#ffb4a8", "#690003")
	rebuilt("the colors", o, 0)
	o.Mode = "light"
	rebuilt("the mode", o, 0)
	e.eng.engineSalt = "v2"
	rebuilt("the engine", o, 0)
	// The pack's own fingerprint covers its code, src and the apps and icon dirs it reads.
	e.eng.fp = fingerprintB
	rebuilt("the apps and icons", o, 1)

	require.NoError(t, os.RemoveAll(state.Dir))
	next := e.applyOpts(o)
	assert.Equal(t, builds+1, e.eng.buildCalls, "a pack deleted from under the state is built again")
	assert.Equal(t, state.Applied, next.Applied)
	assert.DirExists(t, next.Dir)
}

func TestSelfBuiltKeyTakesTheSessionsFingerprint(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	// Pre-build fingerprint captured at session open vs mutated external fingerprint.
	e.eng.dumpFP = fingerprintA
	e.eng.fp = fingerprintB
	state := e.applyOpts(e.tiledOpts())
	assert.True(t, strings.HasSuffix(state.Key, "-"+fingerprintA), state.Key)

	e.eng.dumpFP = ""
	e.applyOpts(e.tiledOpts())
	assert.Equal(t, 2, e.eng.buildCalls, "so the next apply builds again")
	e.applyOpts(e.tiledOpts())
	assert.Equal(t, 2, e.eng.buildCalls)
}

func TestSelfBuiltSameContentKeepsItsNameAndTakesTheNewKey(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	e.eng.fp = fingerprintA
	first := e.applyOpts(e.opts())

	// An app installed without an icon of its own changes nothing in the pack.
	e.eng.fp = fingerprintB
	second := e.applyOpts(e.opts())
	assert.Equal(t, 2, e.eng.buildCalls)
	assert.Equal(t, first.Applied, second.Applied)
	assert.NotEqual(t, first.Key, second.Key)
	assert.Equal(t, second, ReadState(e.state))
	e.applyOpts(e.opts())
	assert.Equal(t, 2, e.eng.buildCalls)
}

func TestSelfBuiltWithoutAFingerprintAlwaysBuilds(t *testing.T) {
	for _, tc := range []struct {
		name string
		fp   string
	}{
		{name: "missing fingerprint", fp: ""},
		{name: "malformed fingerprint", fp: "usage"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			e := newSelfEnv(t)
			e.colors("#69b2ff", "#003055")
			e.eng.fp = tc.fp
			first := e.applyOpts(e.tiledOpts())
			assert.Empty(t, first.Key)
			second := e.applyOpts(e.tiledOpts())
			assert.Equal(t, first, second)
			assert.Equal(t, 2, e.eng.buildCalls, "every apply builds")
			assert.Equal(t, 0, e.eng.fpCalls)
		})
	}
}

func TestSelfBuiltStateWithoutAKeyRebuilds(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	e.eng.fp = fingerprintA
	first := e.applyOpts(e.opts())

	// A state written before keys, as an older DMS left it.
	old := first
	old.Key = ""
	data, err := json.Marshal(old)
	require.NoError(t, err)
	assert.NotContains(t, string(data), `"key"`)
	require.NoError(t, os.WriteFile(filepath.Join(e.state, StateFile), data, 0o644))
	require.Equal(t, old, ReadState(e.state))

	assert.Equal(t, first, e.applyOpts(e.opts()))
	assert.Equal(t, 2, e.eng.buildCalls)
	e.applyOpts(e.opts())
	assert.Equal(t, 2, e.eng.buildCalls)
}

func TestSelfBuiltKeyIsNotReusedForAnotherIconsDir(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	e.eng.fp = fingerprintA
	first := e.applyOpts(e.opts())

	o := e.opts()
	o.IconsDir = t.TempDir()
	moved := e.applyOpts(o)
	assert.Equal(t, 2, e.eng.buildCalls, "a pack in another icons dir is not the committed one")
	assert.Equal(t, filepath.Join(o.IconsDir, first.Applied), moved.Dir)
}

func TestSelfBuiltFailureThatFellBackIsNotKept(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	e.eng.fp = fingerprintA

	// A source listing that fails keeps the theme tiles for this build only.
	e.eng.dumpFail = true
	assert.Empty(t, e.applyOpts(e.tiledOpts()).Key)
	e.eng.dumpFail = false
	e.setSources(map[string]string{"org.red.App": "/nowhere/red.png"})
	listed := e.applyOpts(e.tiledOpts())
	assert.Equal(t, 2, e.eng.buildCalls, "the next apply lists and builds again")
	assert.NotEmpty(t, listed.Key)
	dumpWarned.Store(false)
}

func TestSelfBuiltModeFlipReusesKeptPreviousPack(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	e.eng.fp = fingerprintA

	darkOpts := e.opts()
	darkOpts.Mode = "dark"
	dark := e.applyOpts(darkOpts)
	require.Equal(t, 1, e.eng.buildCalls)

	lightOpts := e.opts()
	lightOpts.Mode = "light"
	light := e.applyOpts(lightOpts)
	require.Equal(t, 2, e.eng.buildCalls)
	assert.NotEqual(t, dark.Applied, light.Applied)

	// Flipping back to dark reuses the kept dark generation without rebuilding.
	reusedDark := e.applyOpts(darkOpts)
	assert.Equal(t, 2, e.eng.buildCalls)
	assert.Equal(t, dark, reusedDark)
	assert.Equal(t, dark, ReadState(e.state))

	// Flipping back to light reuses the kept light generation as well.
	reusedLight := e.applyOpts(lightOpts)
	assert.Equal(t, 2, e.eng.buildCalls)
	assert.Equal(t, light, reusedLight)
	assert.Equal(t, light, ReadState(e.state))

	// Deleting the kept directory forces a rebuild on the next flip back.
	require.NoError(t, os.RemoveAll(dark.Dir))
	rebuiltDark := e.applyOpts(darkOpts)
	assert.Equal(t, 3, e.eng.buildCalls)
	assert.Equal(t, dark.Applied, rebuiltDark.Applied)
	assert.DirExists(t, rebuiltDark.Dir)
}

func TestSelfBuiltNoneShapeSamplesNoAppTiles(t *testing.T) {
	e := newSelfEnv(t)
	e.colors("#69b2ff", "#003055")
	e.eng.fp = fingerprintA
	e.setSources(map[string]string{"org.red.App": "/nowhere/red.png"})

	o := e.tiledOpts()
	o.Shape = untiledShape
	e.applyOpts(o)
	require.Equal(t, 1, e.eng.buildCalls)
	assert.Equal(t, 0, e.eng.dumpCalls, "apps without a tile take no tile color")
	if e.eng.lastTiles != nil {
		assert.Empty(t, e.eng.lastTiles.Apps)
	}
}
