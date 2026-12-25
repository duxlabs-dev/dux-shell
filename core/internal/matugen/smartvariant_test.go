package matugen

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Mimics matugen 4.2, where scheme-smart only judges images.
const fakeMatugen = `#!/bin/sh
echo "$*" >> "$FAKE_MATUGEN_LOG"
[ "$1" = "--version" ] && { echo "matugen 4.2.0"; exit; }
kind=$1 seed=$3
prev=
for arg in "$@"; do
	[ "$prev" = "-c" ] && [ "$kind" = image ] && grep -q "source_color_index = 9" "$arg" && { echo "index 9 is out of bounds" >&2; exit 1; }
	prev=$arg
done
[ "$kind" = image ] && seed="#111111"
while [ $# -gt 0 ]; do [ "$1" = "-t" ] && type=$2; shift; done
if [ "$type" = scheme-smart ]; then
	type=scheme-tonal-spot
	[ "$kind" = image ] && type=scheme-fruit-salad
	[ "$kind" = image ] && printf 'Scheme: mode=\033[1mdark\033[0m, variant=\033[1m\033[36mSchemeFruitSalad\033[0m\n' >&2
fi
c="$type $seed"
printf '{\n"mode": "dark", "colors": {"source_color": {"dark": "%s"}, "primary": {"dark": "%s", "light": "%s"}}}\n' "$seed" "$c" "$c"
`

func useFakeMatugen(t *testing.T) (runs func() []string) {
	t.Helper()
	dir := t.TempDir()
	logPath := filepath.Join(dir, "runs.log")
	require.NoError(t, os.WriteFile(filepath.Join(dir, "matugen"), []byte(fakeMatugen), 0o755))
	t.Setenv("HOME", dir)
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	t.Setenv("FAKE_MATUGEN_LOG", logPath)
	resetMatugenVersion := func() {
		matugenVersionMu.Lock()
		matugenVersionOK = false
		matugenVersionMu.Unlock()
	}
	resetMatugenVersion()
	t.Cleanup(resetMatugenVersion)
	return func() []string {
		data, _ := os.ReadFile(logPath)
		var image []string
		for line := range strings.SplitSeq(string(data), "\n") {
			if strings.HasPrefix(line, "image ") {
				image = append(image, line)
			}
		}
		return image
	}
}

func TestSmartVariantSurvivesTheHexSeed(t *testing.T) {
	imageRuns := useFakeMatugen(t)
	stateDir := t.TempDir()
	wallpaper := filepath.Join(stateDir, "wall.png")
	require.NoError(t, os.WriteFile(wallpaper, []byte("a"), 0o644))

	for range 2 {
		opts := &Options{Kind: "image", Value: wallpaper, Mode: ColorModeDark, MatugenType: schemeSmart}
		resolveSmartVariant(opts, loadSeedCache(stateDir), wallpaper, "4.2.0", dryRun{})

		opts.Kind, opts.Value = "hex", "#222222"
		run, err := runMatugenDryRun(opts)
		require.NoError(t, err)
		assert.Equal(t, "scheme-fruit-salad #222222", extractMatugenColor(run.json, "primary", "dark"))
	}
	assert.Len(t, imageRuns(), 1, "the variant is cached per wallpaper")
}

func TestSmartVariantLeavesSeedColorOverridesAlone(t *testing.T) {
	imageRuns := useFakeMatugen(t)
	opts := &Options{Kind: "image", Value: "wall.png", Mode: ColorModeDark, MatugenType: schemeSmart, SeedColor: "#222222"}
	resolveSmartVariant(opts, loadSeedCache(t.TempDir()), "wall.png", "4.2.0", dryRun{})
	assert.Equal(t, schemeSmart, opts.renderType())
	assert.Empty(t, imageRuns())
}

func TestSmartVariantReachesUserTemplates(t *testing.T) {
	useFakeMatugen(t)
	configDir := t.TempDir()
	writeUserMatugenConfig(t, configDir, "[config]\n\n[templates.mine]\ntype = 'SchemeSmart'\n\n[templates.other]\ntype = \"SchemeContent\"\n")
	wallpaper := filepath.Join(configDir, "wall.png")
	require.NoError(t, os.WriteFile(wallpaper, []byte("a"), 0o644))

	opts := &Options{
		Kind: "image", Value: wallpaper, Mode: ColorModeDark, MatugenType: "scheme-tonal-spot",
		ConfigDir: configDir, ShellDir: t.TempDir(), RunUserTemplates: true, AppChecker: utils.DefaultAppChecker{},
	}
	resolveSmartVariant(opts, loadSeedCache(t.TempDir()), wallpaper, "4.2.0", dryRun{})
	assert.Equal(t, "scheme-tonal-spot", opts.renderType(), "the shell keeps its own scheme")

	cfgPath, err := writeMergedConfig(opts, t.TempDir(), "templates.toml")
	require.NoError(t, err)
	merged, err := os.ReadFile(cfgPath)
	require.NoError(t, err)
	assert.Contains(t, string(merged), `[templates.mine]
type = "SchemeFruitSalad"`)
	assert.Contains(t, string(merged), `type = "SchemeContent"`)
}

func TestSmartPreviewUsesTheBuildSeed(t *testing.T) {
	useFakeMatugen(t)
	previews, err := PreviewSchemes("#222222", 0, "wall.png", "")
	require.NoError(t, err)
	assert.Equal(t, "scheme-fruit-salad #222222", previews[schemeSmart].Dark.Primary)
}

func TestOutOfRangeUserIndexDoesNotFailTheDryRun(t *testing.T) {
	useFakeMatugen(t)
	configDir := t.TempDir()
	writeUserMatugenConfig(t, configDir, "[config]\nsource_color_index = 9\n")
	run, err := runMatugenDryRun(&Options{
		Kind: "image", Value: "wall.png", Mode: ColorModeDark, MatugenType: "scheme-tonal-spot",
		ConfigDir: configDir, RunUserTemplates: true,
	})
	require.NoError(t, err)
	seed, err := matugenSeed(run.json)
	require.NoError(t, err)
	assert.Equal(t, "#111111", seed)
}
