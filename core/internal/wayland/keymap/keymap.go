package keymap

import (
	"errors"
	"fmt"
	"strings"

	"github.com/duxlabs-dev/dux-go/wayland/client"
	"github.com/duxlabs-dev/dux-shell/core/internal/xkbcommon"
	"golang.org/x/sys/unix"
)

const FormatXkbV1 = 1

// wl_keyboard.key carries evdev scancodes; xkb keycodes sit 8 above them.
const evdevOffset = 8

var pc105Codes = map[string]uint32{
	"Escape":    1,
	"p":         25,
	"Return":    28,
	"Control_L": 29,
	"Shift_L":   42,
	"v":         47,
	"Alt_L":     56,
	"space":     57,
	"KP_Enter":  96,
	"Control_R": 97,
	"Alt_R":     100,
}

var pc105Syms = invert(pc105Codes)

// Keymap maps evdev scancodes to their first-group, first-level keysym names.
// A nil Keymap answers with pc105 positions.
type Keymap struct {
	symByCode map[uint32]string
	codeBySym map[string]uint32
	// Every group's first-level keysym, not just the first group's, so a key
	// stays recognisable for people who switch between two layouts.
	groupSyms map[uint32][]string
}

// FromEvent owns and closes the keymap fd; nil means no usable xkb keymap.
func FromEvent(e client.KeyboardKeymapEvent) *Keymap {
	k, _ := FromEventWithError(e)
	return k
}

// FromEventWithError owns and closes the keymap fd and reports why no usable
// xkb keymap could be read.
func FromEventWithError(e client.KeyboardKeymapEvent) (*Keymap, error) {
	defer unix.Close(e.Fd)
	if e.Format != FormatXkbV1 {
		return nil, fmt.Errorf("seat keymap format %d is not xkb v1", e.Format)
	}
	text, err := Read(e.Fd, e.Size)
	if err != nil {
		return nil, fmt.Errorf("read keymap: %w", err)
	}
	return ParseWithError(text)
}

func Read(fd int, size uint32) (string, error) {
	data, err := unix.Mmap(fd, 0, int(size), unix.PROT_READ, unix.MAP_PRIVATE)
	if err != nil {
		return "", err
	}
	text := strings.TrimRight(string(data), "\x00")
	return text, unix.Munmap(data)
}

func Parse(text string) *Keymap {
	k, _ := ParseWithError(text)
	return k
}

// ParseWithError compiles an xkb keymap and snapshots its first-level keysyms.
func ParseWithError(text string) (*Keymap, error) {
	if strings.TrimSpace(text) == "" {
		return nil, errors.New("empty xkb keymap")
	}
	compiled, err := xkbcommon.NewKeymap(text)
	if err != nil {
		return nil, err
	}
	defer compiled.Close()

	k := &Keymap{
		symByCode: map[uint32]string{},
		codeBySym: map[string]uint32{},
		groupSyms: map[uint32][]string{},
	}
	layouts := compiled.NumLayouts()
	if layouts == 0 {
		return k, nil
	}

	minCode, maxCode := compiled.MinKeycode(), compiled.MaxKeycode()
	for xkbCode := minCode; ; xkbCode++ {
		syms := make([]string, 0, layouts)
		for layout := uint32(0); layout < layouts; layout++ {
			level := compiled.SymsByLevel(xkbCode, layout, 0)
			if len(level) == 0 {
				continue
			}
			syms = append(syms, keysymName(level[0]))
		}
		if len(syms) > 0 && xkbCode >= evdevOffset {
			code := xkbCode - evdevOffset
			k.symByCode[code] = syms[0]
			if _, seen := k.codeBySym[syms[0]]; !seen {
				k.codeBySym[syms[0]] = code
			}
			k.groupSyms[code] = syms
		}
		if xkbCode == maxCode {
			break
		}
	}
	return k, nil
}

func keysymName(keysym uint32) string {
	if name, ok := xkbcommon.Name(keysym); ok {
		return name
	}
	return fmt.Sprintf("0x%x", keysym)
}

func (k *Keymap) Keysym(code uint32) string {
	if k == nil {
		return pc105Syms[code]
	}
	if sym, ok := k.symByCode[code]; ok {
		return sym
	}
	return pc105Syms[code]
}

func (k *Keymap) Keycode(sym string) uint32 {
	canonical := sym
	if symValue := xkbcommon.FromName(sym); symValue != xkbcommon.NoSymbol {
		if name, ok := xkbcommon.Name(symValue); ok {
			canonical = name
		} else {
			canonical = fmt.Sprintf("0x%x", symValue)
		}
	}
	if k == nil {
		if code, ok := pc105Codes[canonical]; ok {
			return code
		}
		return pc105Codes[sym]
	}
	if code, ok := k.codeBySym[canonical]; ok {
		return code
	}
	if code, ok := pc105Codes[canonical]; ok {
		return code
	}
	return pc105Codes[sym]
}

// Level1ByXkbKeycode reports, for every physical key, the keysyms it produces on
// the first level of each layout group, keyed by xkb keycode because that is
// what Qt reports as nativeScanCode. Compositors resolve bind keysyms at the
// first level, so a keysym absent here cannot be reached by any bind.
func (k *Keymap) Level1ByXkbKeycode() map[uint32][]string {
	out := map[uint32][]string{}
	if k == nil {
		for code, sym := range pc105Syms {
			out[code+evdevOffset] = []string{sym}
		}
		return out
	}
	for code, syms := range k.groupSyms {
		out[code+evdevOffset] = syms
	}
	return out
}

func invert(m map[string]uint32) map[uint32]string {
	out := make(map[uint32]string, len(m))
	for sym, code := range m {
		out[code] = sym
	}
	return out
}
