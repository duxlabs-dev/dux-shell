package providers

import "testing"

func TestMiracleKeyCodeToNameUsesXkbcommon(t *testing.T) {
	cases := map[string]string{
		"KEY_A":         "a",
		"KEY_1":         "1",
		"KEY_SPACE":     "space",
		"KEY_ESCAPE":    "Escape",
		"KEY_ESC":       "Escape",
		"KEY_BACKSPACE": "BackSpace",
		"KEY_PAGEUP":    "Page_Up",
		"KEY_PAGEDOWN":  "Page_Down",
		"KEY_ENTER":     "Return",
		"KEY_F1":        "F1",
		"KEY_COMMA":     "comma",
		"KEY_VOLUMEUP":  "XF86AudioRaiseVolume",
	}
	for input, want := range cases {
		if got := miracleKeyCodeToName(input); got != want {
			t.Errorf("miracleKeyCodeToName(%q) = %q, want %q", input, got, want)
		}
	}
}
