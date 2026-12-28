package server

import (
	"encoding/binary"
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const panelGeometry = `panel_width 3024
panel_height 1964
notch_rows 74
camera_above_active_area 0
cutout 1328 0 368 63 0 20 10 12
`

func writeFile(t *testing.T, path string, data []byte) {
	t.Helper()
	require.NoError(t, os.MkdirAll(filepath.Dir(path), 0o755))
	require.NoError(t, os.WriteFile(path, data, 0o644))
}

func cells(values ...uint32) []byte {
	out := make([]byte, 4*len(values))
	for i, value := range values {
		binary.BigEndian.PutUint32(out[i*4:], value)
	}
	return out
}

func writeTree(t *testing.T, root string) {
	writeFile(t, filepath.Join(root, "aliases", "dcp"), []byte("/soc/dcp@1\x00"))
	node := filepath.Join(root, "soc", "dcp@1")
	writeFile(t, filepath.Join(node, "apple,notch-height"), cells(64))
	writeFile(t, filepath.Join(node, "apple,panel-cutout-join-radius"), cells(9))
	writeFile(t, filepath.Join(node, "apple,panel-cutout"), cells(2560, 1664, 1125, 0, 310, 58, 0, 20))
}

func TestReadPanelCutouts(t *testing.T) {
	tree := PanelCutout{PanelWidth: 2560, PanelHeight: 1664, X: 1125, Width: 310, Height: 58, BottomRadius: 20, JoinRadius: 9, NotchRows: 64}
	tests := map[string]struct {
		files map[string]string
		tree  bool
		want  map[string]PanelCutout
	}{
		"panel geometry wins and keeps the wider join": {
			files: map[string]string{"card0-eDP-1/panel_geometry": panelGeometry, "card0-eDP-1/cutout_geometry": "1 1 0 0 1 1 0 0 1"},
			tree:  true,
			want:  map[string]PanelCutout{"eDP-1": {PanelWidth: 3024, PanelHeight: 1964, X: 1328, Width: 368, Height: 63, BottomRadius: 20, JoinRadius: 12, NotchRows: 74}},
		},
		"cutout geometry borrows the tree join radius": {
			files: map[string]string{"card0-eDP-1/cutout_geometry": "3024 1964 1328 0 368 63 0 20 74\n"},
			tree:  true,
			want:  map[string]PanelCutout{"eDP-1": {PanelWidth: 3024, PanelHeight: 1964, X: 1328, Width: 368, Height: 63, BottomRadius: 20, JoinRadius: 9, NotchRows: 74}},
		},
		"the tree covers a single panel without sysfs": {
			files: map[string]string{"card0-eDP-1/status": "connected"},
			tree:  true,
			want:  map[string]PanelCutout{"eDP-1": tree},
		},
		"a bezel camera has no cutout": {
			files: map[string]string{"card0-eDP-1/panel_geometry": panelGeometry + "camera_above_active_area 1\n"},
			tree:  true,
		},
		"a connector name on two cards is ambiguous": {
			files: map[string]string{"card0-eDP-1/panel_geometry": panelGeometry, "card1-eDP-1/panel_geometry": panelGeometry},
		},
		"external outputs and malformed geometry are ignored": {
			files: map[string]string{"card0-DP-1/panel_geometry": panelGeometry, "card0-eDP-1/cutout_geometry": "3024 1964 2900 0 368 63 0 20 74"},
		},
	}
	for name, tt := range tests {
		t.Run(name, func(t *testing.T) {
			drm, dt := t.TempDir(), t.TempDir()
			for path, content := range tt.files {
				writeFile(t, filepath.Join(drm, path), []byte(content))
			}
			if tt.tree {
				writeTree(t, dt)
			}
			assert.Equal(t, tt.want, readPanelCutouts(drm, dt))
		})
	}
}
