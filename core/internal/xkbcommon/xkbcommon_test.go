package xkbcommon

import "testing"

func TestNameAndFromName(t *testing.T) {
	if name, ok := Name(0x61); !ok || name != "a" {
		t.Errorf("Name(0x61) = %q, %v, want a", name, ok)
	}
	if name, ok := Name(0xff1b); !ok || name != "Escape" {
		t.Errorf("Name(0xff1b) = %q, %v, want Escape", name, ok)
	}
	if name, ok := Name(0xdead); ok || name != "" {
		t.Errorf("Name(0xdead) = %q, %v, want empty", name, ok)
	}
	if name, ok := Name(0x01000100); ok || name != "" {
		t.Errorf("Name(0x01000100) = %q, %v, want empty placeholder", name, ok)
	}
	if name, ok := Name(0x0101f600); ok || name != "" {
		t.Errorf("Name(0x0101f600) = %q, %v, want empty placeholder", name, ok)
	}
	if name, ok := Name(0); ok || name != "" {
		t.Errorf("Name(0) = %q, %v, want empty", name, ok)
	}

	if got := FromName("escape"); got != 0xff1b {
		t.Errorf("FromName(escape) = %#x, want 0xff1b", got)
	}
	if got := FromName("BracketLeft"); got != 0x5b {
		t.Errorf("FromName(BracketLeft) = %#x, want 0x5b", got)
	}
	if got := FromName("not_a_keysym"); got != NoSymbol {
		t.Errorf("FromName(not_a_keysym) = %#x, want NoSymbol", got)
	}
}

func TestCaseMappingAndUnicode(t *testing.T) {
	if got := Lower(0x41); got != 0x61 {
		t.Errorf("Lower(A) = %#x, want a", got)
	}
	if got := Upper(0x61); got != 0x41 {
		t.Errorf("Upper(a) = %#x, want A", got)
	}
	if got := Lower(0xff1b); got != 0xff1b {
		t.Errorf("Lower(Escape) = %#x, want unchanged", got)
	}
	if got := FromUnicode(0x1f600); got != 0x0101f600 {
		t.Errorf("FromUnicode(0x1f600) = %#x, want 0x0101f600", got)
	}
	if got := FromUnicode(0x110000); got != NoSymbol {
		t.Errorf("FromUnicode(0x110000) = %#x, want NoSymbol", got)
	}
	for _, invalid := range []uint32{0, 0xd800, 0xdfff} {
		if got := FromUnicode(invalid); got != NoSymbol {
			t.Errorf("FromUnicode(%#x) = %#x, want NoSymbol", invalid, got)
		}
	}
	if got := FromUnicode(0xfdd0); got != 0x0100fdd0 {
		t.Errorf("FromUnicode(0xfdd0) = %#x, want 0x0100fdd0", got)
	}
}

func TestKeymap(t *testing.T) {
	text := `xkb_keymap {
xkb_keycodes "(unnamed)" {
	minimum = 8;
	maximum = 255;
	<AB04> = 56;
	<LCTL> = 38;
	<AE01> = 10;
};
xkb_types "(unnamed)" {
	type "TWO_LEVEL" {
		modifiers = Shift;
		map[Shift] = Level2;
	};
};
xkb_compat "(unnamed)" {};
xkb_symbols "(unnamed)" {
	key <AB04> { type= "TWO_LEVEL", [ 0x76, 0x56 ] };
	key <LCTL> { [ Control_L ] };
	key <AE01> { [ 0x31, degree ] };
};
};`
	km, err := NewKeymap(text)
	if err != nil {
		t.Fatalf("NewKeymap: %v", err)
	}
	defer km.Close()

	if got := km.SymsByLevel(56, 0, 0); len(got) != 1 || got[0] != 0x76 {
		t.Errorf("SymsByLevel(56, 0, 0) = %#x, want [0x76]", got)
	}
	if got := km.SymsByLevel(56, 0, 1); len(got) != 1 || got[0] != 0x56 {
		t.Errorf("SymsByLevel(56, 0, 1) = %#x, want [0x56]", got)
	}
	if got := km.MaxKeycode(); got < 56 {
		t.Errorf("MaxKeycode() = %d, want >= 56", got)
	}
	if got := km.NumLayouts(); got != 1 {
		t.Errorf("NumLayouts() = %d, want 1", got)
	}
	if got := km.SymsByLevel(60, 0, 0); len(got) != 0 {
		t.Errorf("unmapped keycode returned %#x", got)
	}
}

func TestInvalidKeymap(t *testing.T) {
	if _, err := NewKeymap("not an xkb keymap"); err == nil {
		t.Error("NewKeymap accepted invalid keymap")
	}
	if _, err := NewKeymap(""); err == nil {
		t.Error("NewKeymap accepted empty keymap")
	}
}
