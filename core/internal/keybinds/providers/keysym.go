package providers

import (
	"fmt"
	"strings"

	"github.com/duxlabs-dev/dux-shell/core/internal/xkbcommon"
)

// canonicalKeysymName resolves a keysym token through xkbcommon so aliases and
// case variants share one identity. Non-keysym tokens pass through unchanged.
func canonicalKeysymName(token string) string {
	trimmed := strings.TrimSpace(token)
	if sym := xkbcommon.FromName(trimmed); sym != xkbcommon.NoSymbol {
		if name, ok := xkbcommon.Name(sym); ok {
			return name
		}
		return fmt.Sprintf("0x%x", sym)
	}
	return trimmed
}

// normalizeKeybindCombo lowercases a combo and canonicalizes its keysym tokens
// for map keys and conflict comparisons, leaving display spelling untouched.
func normalizeKeybindCombo(combo string) string {
	parts := strings.Split(combo, "+")
	for i := range parts {
		parts[i] = strings.ToLower(canonicalKeysymName(parts[i]))
	}
	return strings.Join(parts, "+")
}
