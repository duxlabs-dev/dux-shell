// Package xkbcommon loads libxkbcommon through purego so keysyms and keymaps
// resolve with the same tables as the compositor.
package xkbcommon

import (
	"errors"
	"fmt"
	"sync"
	"unsafe"

	"github.com/ebitengine/purego"
)

const (
	NoSymbol uint32 = 0

	keymapFormatTextV1    uint32 = 1
	compileNoFlags        uint32 = 0
	keysymCaseInsensitive uint32 = 1 << 0

	xkbLogLevelCritical int32 = 10
)

var (
	loadOnce sync.Once
	loadErr  error

	xkbKeysymGetName        func(keysym uint32, buf []byte, size uintptr) int32
	xkbKeysymFromName       func(name string, flags uint32) uint32
	xkbKeysymToLower        func(keysym uint32) uint32
	xkbKeysymToUpper        func(keysym uint32) uint32
	xkbUTF32ToKeysym        func(codepoint uint32) uint32
	xkbContextNew           func(flags uint32) uintptr
	xkbContextUnref         func(context uintptr)
	xkbContextSetLogLevel   func(context uintptr, level int32)
	xkbKeymapNewFromString  func(context uintptr, text string, format uint32, flags uint32) uintptr
	xkbKeymapUnref          func(keymap uintptr)
	xkbKeymapMinKeycode     func(keymap uintptr) uint32
	xkbKeymapMaxKeycode     func(keymap uintptr) uint32
	xkbKeymapNumLayouts     func(keymap uintptr) uint32
	xkbKeymapKeyGetSymsByLv func(keymap uintptr, keycode, layout, level uint32, symsOut **uint32) int32
)

func load() error {
	loadOnce.Do(func() {
		handle, err := purego.Dlopen("libxkbcommon.so.0", purego.RTLD_NOW|purego.RTLD_LOCAL)
		if err != nil {
			loadErr = fmt.Errorf("load libxkbcommon.so.0: %w", err)
			return
		}
		defer func() {
			if recovered := recover(); recovered != nil {
				loadErr = fmt.Errorf("resolve libxkbcommon symbols: %v", recovered)
			}
		}()

		purego.RegisterLibFunc(&xkbKeysymGetName, handle, "xkb_keysym_get_name")
		purego.RegisterLibFunc(&xkbKeysymFromName, handle, "xkb_keysym_from_name")
		purego.RegisterLibFunc(&xkbKeysymToLower, handle, "xkb_keysym_to_lower")
		purego.RegisterLibFunc(&xkbKeysymToUpper, handle, "xkb_keysym_to_upper")
		purego.RegisterLibFunc(&xkbUTF32ToKeysym, handle, "xkb_utf32_to_keysym")
		purego.RegisterLibFunc(&xkbContextNew, handle, "xkb_context_new")
		purego.RegisterLibFunc(&xkbContextUnref, handle, "xkb_context_unref")
		purego.RegisterLibFunc(&xkbContextSetLogLevel, handle, "xkb_context_set_log_level")
		purego.RegisterLibFunc(&xkbKeymapNewFromString, handle, "xkb_keymap_new_from_string")
		purego.RegisterLibFunc(&xkbKeymapUnref, handle, "xkb_keymap_unref")
		purego.RegisterLibFunc(&xkbKeymapMinKeycode, handle, "xkb_keymap_min_keycode")
		purego.RegisterLibFunc(&xkbKeymapMaxKeycode, handle, "xkb_keymap_max_keycode")
		purego.RegisterLibFunc(&xkbKeymapNumLayouts, handle, "xkb_keymap_num_layouts")
		purego.RegisterLibFunc(&xkbKeymapKeyGetSymsByLv, handle, "xkb_keymap_key_get_syms_by_level")
	})
	return loadErr
}

// ErrUnavailable is returned when libxkbcommon cannot be loaded or resolved.
var ErrUnavailable = errors.New("libxkbcommon unavailable")

func checkLoaded() error {
	if err := load(); err != nil {
		return fmt.Errorf("%w: %v", ErrUnavailable, err)
	}
	return nil
}

// explicitName returns the canonical name libxkbcommon writes for a keysym.
// Unnamed hex fallbacks and algorithmic Unicode placeholders are not names.
// The library must already be loaded.
func explicitName(keysym uint32) (string, bool) {
	var stack [64]byte
	length := xkbKeysymGetName(keysym, stack[:], uintptr(len(stack)))
	if length < 0 {
		return "", false
	}
	if int(length) < len(stack) {
		return nameFromBytes(stack[:length])
	}
	larger := make([]byte, int(length)+1)
	length = xkbKeysymGetName(keysym, larger, uintptr(len(larger)))
	if length < 0 || int(length) >= len(larger) {
		return "", false
	}
	return nameFromBytes(larger[:length])
}

// isUnicodePlaceholderBytes matches xkbcommon's algorithmic Uxxxx names.
// Versions before 1.9 pad non-BMP names to eight hex digits.
func isUnicodePlaceholderBytes(name []byte) bool {
	if len(name) < 5 || len(name) > 9 || name[0] != 'U' {
		return false
	}
	for _, c := range name[1:] {
		if !((c >= '0' && c <= '9') || (c >= 'A' && c <= 'F')) {
			return false
		}
	}
	return true
}

func nameFromBytes(name []byte) (string, bool) {
	if len(name) >= 2 && name[0] == '0' && (name[1] == 'x' || name[1] == 'X') {
		return "", false
	}
	if isUnicodePlaceholderBytes(name) {
		return "", false
	}
	return string(name), true
}

// Name returns the canonical xkbcommon name of a keysym. Unnamed keysyms,
// algorithmic Unicode placeholders and NoSymbol return "", false.
func Name(keysym uint32) (string, bool) {
	if keysym == NoSymbol || checkLoaded() != nil {
		return "", false
	}
	return explicitName(keysym)
}

// FromName resolves a keysym name using xkbcommon's case-insensitive alias
// rules. Unknown names return NoSymbol.
func FromName(name string) uint32 {
	if name == "" || checkLoaded() != nil {
		return NoSymbol
	}
	return xkbKeysymFromName(name, keysymCaseInsensitive)
}

// Lower returns keysym unchanged when xkbcommon has no lowercase mapping.
func Lower(keysym uint32) uint32 {
	if keysym == NoSymbol || checkLoaded() != nil {
		return keysym
	}
	return xkbKeysymToLower(keysym)
}

// Upper returns keysym unchanged when xkbcommon has no uppercase mapping.
func Upper(keysym uint32) uint32 {
	if keysym == NoSymbol || checkLoaded() != nil {
		return keysym
	}
	return xkbKeysymToUpper(keysym)
}

// FromUnicode maps a Unicode codepoint to its keysym, returning NoSymbol when
// the codepoint has none or is out of range.
func FromUnicode(codepoint uint32) uint32 {
	if codepoint == 0 || codepoint > 0x10ffff ||
		(codepoint >= 0xd800 && codepoint <= 0xdfff) || checkLoaded() != nil {
		return NoSymbol
	}
	keysym := xkbUTF32ToKeysym(codepoint)
	// libxkbcommon < 1.9 rejected Unicode noncharacters, while newer versions
	// encode them directly; normalize to the newer behavior.
	if keysym == NoSymbol &&
		((codepoint >= 0xfdd0 && codepoint <= 0xfdef) || (codepoint&0xfffe) == 0xfffe) {
		return codepoint | 0x01000000
	}
	return keysym
}

// Keymap wraps an xkbcommon keymap and its context. Call Close when done.
type Keymap struct {
	context uintptr
	keymap  uintptr
}

// NewKeymap compiles an XKB keymap string. The caller owns the returned keymap
// and must call Close.
func NewKeymap(text string) (*Keymap, error) {
	if err := checkLoaded(); err != nil {
		return nil, err
	}
	context := xkbContextNew(0)
	if context == 0 {
		return nil, errors.New("xkbcommon: could not create context")
	}
	// Callers report parse failures through DMS logging, not raw stderr.
	xkbContextSetLogLevel(context, xkbLogLevelCritical)
	keymap := xkbKeymapNewFromString(context, text, keymapFormatTextV1, compileNoFlags)
	if keymap == 0 {
		xkbContextUnref(context)
		return nil, errors.New("xkbcommon: could not compile keymap")
	}
	return &Keymap{context: context, keymap: keymap}, nil
}

// Close releases the xkbcommon keymap and context.
func (k *Keymap) Close() {
	if k == nil {
		return
	}
	if k.keymap != 0 {
		xkbKeymapUnref(k.keymap)
		k.keymap = 0
	}
	if k.context != 0 {
		xkbContextUnref(k.context)
		k.context = 0
	}
}

// MinKeycode returns the keymap's minimum xkb keycode.
func (k *Keymap) MinKeycode() uint32 {
	if k == nil || k.keymap == 0 {
		return 0
	}
	return xkbKeymapMinKeycode(k.keymap)
}

// MaxKeycode returns the keymap's maximum xkb keycode.
func (k *Keymap) MaxKeycode() uint32 {
	if k == nil || k.keymap == 0 {
		return 0
	}
	return xkbKeymapMaxKeycode(k.keymap)
}

// NumLayouts returns the number of layout groups in the keymap.
func (k *Keymap) NumLayouts() uint32 {
	if k == nil || k.keymap == 0 {
		return 0
	}
	return xkbKeymapNumLayouts(k.keymap)
}

// SymsByLevel returns the keysyms produced by a keycode at a layout group and
// level. The slice is a copy owned by Go.
func (k *Keymap) SymsByLevel(keycode, layout, level uint32) []uint32 {
	if k == nil || k.keymap == 0 {
		return nil
	}
	var syms *uint32
	count := xkbKeymapKeyGetSymsByLv(k.keymap, keycode, layout, level, &syms)
	if count <= 0 || syms == nil {
		return nil
	}
	out := make([]uint32, int(count))
	copy(out, unsafe.Slice(syms, int(count)))
	return out
}
