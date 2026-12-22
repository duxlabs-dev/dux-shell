package server

import (
	"encoding/binary"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
)

// Read once: the device tree only changes across reboots.
var deviceCompatible = sync.OnceValue(func() []string {
	data, err := os.ReadFile("/proc/device-tree/compatible")
	if err != nil {
		return nil
	}
	return parseCompatible(data)
})

func parseCompatible(data []byte) []string {
	var out []string
	for entry := range strings.SplitSeq(string(data), "\x00") {
		if entry != "" {
			out = append(out, entry)
		}
	}
	return out
}

// PanelCutout is a built-in panel's camera housing in native full-panel pixels.
type PanelCutout struct {
	PanelWidth   int `json:"panelWidth"`
	PanelHeight  int `json:"panelHeight"`
	X            int `json:"x"`
	Y            int `json:"y"`
	Width        int `json:"width"`
	Height       int `json:"height"`
	TopRadius    int `json:"topRadius"`
	BottomRadius int `json:"bottomRadius"`
	JoinRadius   int `json:"joinRadius"`
	NotchRows    int `json:"notchRows"`
}

func (c PanelCutout) valid() bool {
	return c.PanelWidth > 0 && c.PanelHeight > 0 && c.Width > 0 && c.Height > 0 && c.X >= 0 && c.Y >= 0 &&
		c.X+c.Width <= c.PanelWidth && c.Y+c.Height < c.PanelHeight && c.NotchRows > 0 && c.NotchRows < c.PanelHeight
}

// Keyed by connector name; read once, the panel never changes.
var panelCutouts = sync.OnceValue(func() map[string]PanelCutout {
	return readPanelCutouts("/sys/class/drm", "/proc/device-tree")
})

var edpConnector = regexp.MustCompile(`^card[0-9]+-(eDP-[0-9]+)$`)

// Kernel sysfs first (Aurora), then the device tree (Asahi and older Aurora kernels).
func readPanelCutouts(drmRoot, dtRoot string) map[string]PanelCutout {
	entries, err := os.ReadDir(drmRoot)
	if err != nil {
		return nil
	}
	var connectors []string
	dirs := map[string]string{}
	for _, entry := range entries {
		match := edpConnector.FindStringSubmatch(entry.Name())
		if match == nil {
			continue
		}
		if _, seen := dirs[match[1]]; seen {
			dirs[match[1]] = ""
			continue
		}
		connectors = append(connectors, match[1])
		dirs[match[1]] = filepath.Join(drmRoot, entry.Name())
	}

	tree := readTreeCutout(dtRoot)
	out := map[string]PanelCutout{}
	for _, connector := range connectors {
		dir := dirs[connector]
		if dir == "" {
			continue
		}
		cutout, settled := readConnectorCutout(dir, tree)
		if !settled && len(connectors) == 1 {
			cutout = tree
		}
		if cutout.valid() {
			out[connector] = cutout
		}
	}
	if len(out) == 0 {
		return nil
	}
	return out
}

// Unsettled means sysfs said nothing, so the device tree decides.
func readConnectorCutout(dir string, tree PanelCutout) (cutout PanelCutout, settled bool) {
	if data, err := os.ReadFile(filepath.Join(dir, "panel_geometry")); err == nil {
		geometry, cameraInPanel := parsePanelGeometry(string(data))
		if !cameraInPanel || geometry.valid() {
			return geometry, true
		}
	}
	data, err := os.ReadFile(filepath.Join(dir, "cutout_geometry"))
	if err != nil {
		return PanelCutout{}, false
	}
	cutout = parseCutoutGeometry(string(data))
	cutout.JoinRadius = tree.JoinRadius
	return cutout, true
}

func ints(fields []string) ([]int, bool) {
	out := make([]int, len(fields))
	for i, field := range fields {
		value, err := strconv.Atoi(field)
		if err != nil || value < 0 {
			return nil, false
		}
		out[i] = value
	}
	return out, true
}

// "panel_width panel_height x y width height top_radius bottom_radius notch_rows"
func parseCutoutGeometry(text string) PanelCutout {
	values, ok := ints(strings.Fields(text))
	if !ok || len(values) != 9 {
		return PanelCutout{}
	}
	return PanelCutout{
		PanelWidth: values[0], PanelHeight: values[1],
		X: values[2], Y: values[3], Width: values[4], Height: values[5],
		TopRadius: values[6], BottomRadius: values[7], NotchRows: values[8],
	}
}

// Key-value lines; the second result is false when the camera sits in the bezel above the panel.
func parsePanelGeometry(text string) (PanelCutout, bool) {
	var cutout PanelCutout
	for line := range strings.Lines(text) {
		fields := strings.Fields(line)
		if len(fields) < 2 {
			continue
		}
		values, ok := ints(fields[1:])
		if !ok {
			continue
		}
		switch fields[0] {
		case "panel_width":
			cutout.PanelWidth = values[0]
		case "panel_height":
			cutout.PanelHeight = values[0]
		case "notch_rows":
			cutout.NotchRows = values[0]
		case "camera_above_active_area":
			if values[0] != 0 {
				return PanelCutout{}, false
			}
		case "cutout":
			if len(values) < 6 {
				continue
			}
			cutout.X, cutout.Y, cutout.Width, cutout.Height = values[0], values[1], values[2], values[3]
			cutout.TopRadius, cutout.BottomRadius = values[4], values[5]
			for _, join := range values[6:] {
				cutout.JoinRadius = max(cutout.JoinRadius, join)
			}
		}
	}
	return cutout, true
}

func readCells(path string) []int {
	data, err := os.ReadFile(path)
	if err != nil || len(data)%4 != 0 {
		return nil
	}
	cells := make([]int, len(data)/4)
	for i := range cells {
		cells[i] = int(binary.BigEndian.Uint32(data[i*4:]))
	}
	return cells
}

// apple,panel-cutout is <panel_width panel_height x y width height top_radius bottom_radius>.
func readTreeCutout(dtRoot string) PanelCutout {
	alias, err := os.ReadFile(filepath.Join(dtRoot, "aliases", "dcp"))
	if err != nil {
		return PanelCutout{}
	}
	path := strings.TrimRight(string(alias), "\x00")
	if !strings.HasPrefix(path, "/") || strings.Contains(path, "..") {
		return PanelCutout{}
	}
	node := filepath.Join(dtRoot, path)
	var cutout PanelCutout
	if rows := readCells(filepath.Join(node, "apple,notch-height")); len(rows) == 1 {
		cutout.NotchRows = rows[0]
	}
	if joins := readCells(filepath.Join(node, "apple,panel-cutout-join-radius")); len(joins) > 0 {
		cutout.JoinRadius = max(joins[0], joins[len(joins)-1])
	}
	if cells := readCells(filepath.Join(node, "apple,panel-cutout")); len(cells) == 8 {
		cutout.PanelWidth, cutout.PanelHeight = cells[0], cells[1]
		cutout.X, cutout.Y, cutout.Width, cutout.Height = cells[2], cells[3], cells[4], cells[5]
		cutout.TopRadius, cutout.BottomRadius = cells[6], cells[7]
	}
	return cutout
}
