package iconfolders

import (
	"os"
	"path/filepath"
	"testing"

	duxicons "github.com/duxlabs-dev/dux-icons"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func setupRealEnv(t *testing.T) (opts Options, iconsDir, stateDir string) {
	t.Helper()
	root := t.TempDir()
	home := filepath.Join(root, "home")
	dataHome := filepath.Join(root, "data")
	cacheHome := filepath.Join(root, "cache")
	binDir := filepath.Join(root, "bin")
	stateDir = filepath.Join(root, "state")
	iconsDir = filepath.Join(dataHome, "icons")
	sysData := filepath.Join(root, "sys")

	for _, dir := range []string{
		home,
		filepath.Join(dataHome, "applications"),
		filepath.Join(dataHome, "icons/hicolor/scalable/apps"),
		cacheHome,
		binDir,
		stateDir,
		iconsDir,
		sysData,
	} {
		require.NoError(t, os.MkdirAll(dir, 0o755))
	}

	desktop := "[Desktop Entry]\nType=Application\nName=PlatedApp\nIcon=org.test.Plated\nExec=plated\n"
	require.NoError(t, os.WriteFile(filepath.Join(dataHome, "applications/org.test.Plated.desktop"), []byte(desktop), 0o644))
	svgIcon := `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><circle cx="32" cy="32" r="30" fill="#1e88e5"/><circle cx="32" cy="32" r="10" fill="#ffffff"/></svg>`
	require.NoError(t, os.WriteFile(filepath.Join(dataHome, "icons/hicolor/scalable/apps/org.test.Plated.svg"), []byte(svgIcon), 0o644))

	colors := `{"colors":{"dark":{"primary":"#69b2ff","on_primary":"#003055"},"light":{"primary":"#005e9e","on_primary":"#edf3ff"}}}`
	require.NoError(t, os.WriteFile(filepath.Join(stateDir, "dms-colors.json"), []byte(colors), 0o644))

	t.Setenv("HOME", home)
	t.Setenv("XDG_DATA_HOME", dataHome)
	t.Setenv("XDG_CACHE_HOME", cacheHome)
	t.Setenv("XDG_DATA_DIRS", sysData)
	t.Setenv("PATH", binDir)

	opts = NewOptions()
	opts.StateDir = stateDir
	opts.IconTheme = SelfBuilt
	opts.Mode = "dark"
	opts.IconsDir = iconsDir
	opts.BaseDirs = []string{iconsDir}
	opts.AppStyle = AppColor
	opts.Shape = "squircle"
	opts.TileColor = TileEdge
	opts.FileStyle = FilesColor
	return opts, iconsDir, stateDir
}

func TestRealSelfBuiltEngineEndToEnd(t *testing.T) {
	opts, _, _ := setupRealEnv(t)

	// Modular PATH gate: missing dux-icons executable disables Dux Icons.
	missingProbe := ProbeTheme(opts)
	assert.Equal(t, CodeNoGenerator, missingProbe.Code)

	// Creating the executable on PATH activates the linked in-process engine.
	binDir := filepath.Join(filepath.Dir(opts.StateDir), "bin")
	require.NoError(t, os.WriteFile(filepath.Join(binDir, SelfBuilt), []byte("#!/bin/sh\nexit 0\n"), 0o755))

	readyProbe := ProbeTheme(opts)
	assert.Equal(t, CodeSelfColored, readyProbe.Code)
	assert.Equal(t, duxicons.Capabilities(), readyProbe.Options)

	// Build each style/tile combination via the real linked dux-icons engine.
	cases := []struct {
		name      string
		style     string
		tileColor string
	}{
		{name: "color-edge", style: AppColor, tileColor: TileEdge},
		{name: "color-ring", style: AppColor, tileColor: TileRing},
		{name: "themed", style: AppThemed, tileColor: TileEdge},
		{name: "monochrome", style: AppMonochrome, tileColor: TileEdge},
		{name: "glass", style: AppGlass, tileColor: TileEdge},
	}

	var firstState State
	for i, tc := range cases {
		o := opts
		o.AppStyle = tc.style
		o.TileColor = tc.tileColor
		state, err := Apply(o)
		require.NoError(t, err, tc.name)
		if i == 0 {
			firstState = state
		}
		assert.Equal(t, SelfBuilt, state.Base, tc.name)
		assert.NotEmpty(t, state.Key, tc.name)
		assert.True(t, state.Bare, tc.name)
		assert.True(t, isGenerated(state.Dir), tc.name)
		assert.FileExists(t, filepath.Join(state.Dir, "scalable/apps/org.test.Plated.svg"), tc.name)
		assert.FileExists(t, filepath.Join(state.Dir, "bare/apps/org.test.Plated.svg"), tc.name)
		assert.FileExists(t, filepath.Join(state.Dir, "scalable/places/folder.svg"), tc.name)
		indexData, err := os.ReadFile(filepath.Join(state.Dir, "index.theme"))
		require.NoError(t, err, tc.name)
		assert.Contains(t, string(indexData), generatedKey, tc.name)
	}

	// Re-apply color-edge: should reuse existing dir and match firstState.
	dark, err := Apply(opts)
	require.NoError(t, err)
	assert.Equal(t, firstState.Key, dark.Key)
	assert.Equal(t, firstState.Applied, dark.Applied)
	infoBefore, err := os.Stat(filepath.Join(dark.Dir, "index.theme"))
	require.NoError(t, err)
	sameDark, err := Apply(opts)
	require.NoError(t, err)
	assert.Equal(t, dark, sameDark)
	infoAfter, err := os.Stat(filepath.Join(dark.Dir, "index.theme"))
	require.NoError(t, err)
	assert.Equal(t, infoBefore.ModTime(), infoAfter.ModTime(), "unchanged apply must skip rebuild")

	// Mode flip dark -> light -> dark reuses the kept dark generation.
	lightOpts := opts
	lightOpts.Mode = "light"
	light, err := Apply(lightOpts)
	require.NoError(t, err)
	assert.NotEqual(t, dark.Applied, light.Applied)

	reusedDark, err := Apply(opts)
	require.NoError(t, err)
	assert.Equal(t, dark, reusedDark)
	infoReused, err := os.Stat(filepath.Join(dark.Dir, "index.theme"))
	require.NoError(t, err)
	assert.Equal(t, infoBefore.ModTime(), infoReused.ModTime(), "mode flip must reuse kept dark generation")
}
