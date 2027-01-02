package server

import (
	"encoding/json"
	"testing"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestMatugenQueueOptionsIconTiles(t *testing.T) {
	opts := matugenQueueOptions(ipc.Request{Params: map[string]any{}})
	assert.Equal(t, "", opts.IconTileColor)
	assert.Equal(t, "", opts.IconColorSource)
	assert.Equal(t, "", opts.IconTileStyle)
	assert.Equal(t, -1, opts.IconTileTone, "a client that sends no tone keeps the theme's")
	assert.Equal(t, -1, opts.IconOwnTone)
	assert.Equal(t, "", opts.IconFileStyle, "a client that sends no file style gets the standard one")
	assert.Equal(t, "", opts.IconAppStyle, "a client that sends no app style gets the color one")
	assert.False(t, opts.IconNoHighlight, "a client that sends no highlight keeps the pack's")
	assert.Equal(t, "", opts.IconOwnTile, "a client that sends no own tile leaves it unset so the backend default applies")
	assert.False(t, opts.IconNoInitials)
	assert.False(t, opts.IconShadow)
	assert.Equal(t, -1, opts.IconFinishStrength, "a client that sends no strength keeps the pack's")

	// Params arrive as JSON, so numbers are float64.
	var req ipc.Request
	require.NoError(t, json.Unmarshal([]byte(`{"method":"matugen.queue","params":{
		"iconGradient":true,"iconTileColor":"ring","iconColorSource":"common","iconTileStyle":"neutral",
		"iconTileTone":0,"iconOwnTone":42,"iconFileStyle":"color","iconAppStyle":"themed",
		"iconNoHighlight":true,"iconOwnTile":"deep","iconNoInitials":true,"iconShadow":true,"iconFinishStrength":80}}`), &req))
	opts = matugenQueueOptions(req)
	assert.True(t, opts.IconGradient)
	assert.Equal(t, "ring", opts.IconTileColor)
	assert.Equal(t, "common", opts.IconColorSource)
	assert.Equal(t, "neutral", opts.IconTileStyle)
	assert.Equal(t, 0, opts.IconTileTone)
	assert.Equal(t, 42, opts.IconOwnTone)
	assert.Equal(t, "color", opts.IconFileStyle)
	assert.Equal(t, "themed", opts.IconAppStyle)
	assert.True(t, opts.IconNoHighlight)
	assert.Equal(t, "deep", opts.IconOwnTile)
	assert.True(t, opts.IconNoInitials)
	assert.True(t, opts.IconShadow)
	assert.Equal(t, 80, opts.IconFinishStrength)
}

func TestMatugenQueueOptionsTerminalColors(t *testing.T) {
	colors := `{"dark":["#090618"]}`
	opts := matugenQueueOptions(ipc.Request{Params: map[string]any{"terminalColors": colors}})
	assert.Equal(t, colors, opts.TerminalColors)
}
