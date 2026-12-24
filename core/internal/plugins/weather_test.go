package plugins

import (
	"path/filepath"
	"testing"

	"github.com/spf13/afero"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestWeatherProvider(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	write := func(id, manifest string) {
		require.NoError(t, afero.WriteFile(fs, filepath.Join(pluginsDir, id, "plugin.json"), []byte(manifest), 0o644))
	}
	write("meteoswiss", `{"id":"meteoswiss","name":"MeteoSwiss","weather":{"command":"bin/fetch","url":"https://meteoswiss.admin.ch"}}`)
	write("named", `{"id":"named","name":"Plugin","weather":{"command":"fetch","name":"Provider"}}`)
	write("nocommand", `{"id":"nocommand","name":"Empty","weather":{"name":"Empty"}}`)
	write("lyricsonly", `{"id":"lyricsonly","name":"Lyrics","lyrics":{"command":"fetch"}}`)
	write("confined", `{"id":"confined","name":"Confined","grants":[],"weather":{"command":"fetch"},"lyrics":{"command":"fetch"}}`)

	provider, ok := manager.WeatherProvider("meteoswiss")
	require.True(t, ok)
	assert.Equal(t, WeatherProvider{Command: filepath.Join(pluginsDir, "meteoswiss", "bin/fetch"), Name: "MeteoSwiss", URL: "https://meteoswiss.admin.ch"}, provider)

	provider, ok = manager.WeatherProvider("named")
	require.True(t, ok)
	assert.Equal(t, "Provider", provider.Name)

	write("escapes", `{"id":"escapes","name":"Escapes","weather":{"command":"../../../../usr/bin/env"},"lyrics":{"command":"../other/fetch"}}`)
	write("absolute", `{"id":"absolute","name":"Absolute","weather":{"command":"/usr/bin/env"},"lyrics":{"command":"."}}`)
	for _, id := range []string{"escapes", "absolute"} {
		_, ok := manager.WeatherProvider(id)
		assert.False(t, ok, id)
		_, ok = manager.LyricsProvider(id)
		assert.False(t, ok, id)
	}

	for _, id := range []string{"nocommand", "lyricsonly", "missing", "confined"} {
		_, ok := manager.WeatherProvider(id)
		assert.False(t, ok, id)
	}

	// A provider command runs on the host, outside of the grants.
	_, ok = manager.LyricsProvider("confined")
	assert.False(t, ok)
	_, ok = manager.LyricsProvider("lyricsonly")
	assert.True(t, ok)
}

// Go has to read manifest keys as JavaScript does, or it runs commands the user was not asked about.
func TestManifestKeysAreExact(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	write := func(id, manifest string) {
		require.NoError(t, afero.WriteFile(fs, filepath.Join(pluginsDir, id, "plugin.json"), []byte(manifest), 0o644))
	}
	const providers = `"lyrics":{"command":"fetch"},"weather":{"command":"fetch"}`
	refused := map[string]string{
		"othercase":  `{"id":"othercase","grants":[],"GRANTS":null,` + providers + `}`,
		"longs":      `{"id":"longs","grants":[],"grant\u017f":null,` + providers + `}`,
		"lastcounts": `{"id":"lastcounts","grants":null,"grants":[],` + providers + `}`,
		"block":      `{"id":"block","Lyrics":{"command":"fetch"},"WEATHER":{"command":"fetch"}}`,
		"command":    `{"id":"command","lyrics":{"Command":"fetch"},"weather":{"COMMAND":"fetch"}}`,
	}
	for id, manifest := range refused {
		write(id, manifest)
		_, ok := manager.LyricsProvider(id)
		assert.False(t, ok, id)
		_, ok = manager.WeatherProvider(id)
		assert.False(t, ok, id)
	}

	write("last", `{"id":"last","grants":[],"grants":null,"lyrics":{"command":"first","command":"second","COMMAND":"third"}}`)
	provider, ok := manager.LyricsProvider("last")
	require.True(t, ok)
	assert.Equal(t, filepath.Join(pluginsDir, "last", "second"), provider.Command)

	write("directory", `{"id":"real","ID":"other","name":5}`)
	assert.Equal(t, "real", manager.getPluginID(filepath.Join(pluginsDir, "directory")))
}
