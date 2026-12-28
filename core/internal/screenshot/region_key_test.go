package screenshot

import "testing"

func TestHandleKeyEscapeCancels(t *testing.T) {
	for _, phase := range []selectorPhase{phaseSelect, phaseScroll} {
		r := &RegionSelector{running: true, phase: phase}
		r.handleKey("Escape", 1)
		if !r.cancelled || r.running {
			t.Errorf("phase %v: cancelled=%v running=%v after Escape", phase, r.cancelled, r.running)
		}
	}
}

func TestHandleKeyIgnoresReleaseAndCapsLock(t *testing.T) {
	r := &RegionSelector{running: true}
	r.handleKey("Escape", 0)
	r.handleKey("Caps_Lock", 1)
	if r.cancelled || !r.running {
		t.Errorf("cancelled=%v running=%v, want untouched", r.cancelled, r.running)
	}
}

func TestHandleKeyTogglesCapturedCursor(t *testing.T) {
	r := &RegionSelector{running: true, showCapturedCursor: true}
	r.handleKey("p", 1)
	if r.showCapturedCursor {
		t.Error("p did not toggle captured cursor off")
	}
	r.handleKey("p", 1)
	if !r.showCapturedCursor {
		t.Error("p did not toggle captured cursor back on")
	}
}

func TestHandleKeyTracksModifiers(t *testing.T) {
	r := &RegionSelector{running: true}
	r.handleKey("Control_R", 1)
	r.handleKey("Alt_L", 1)
	if !r.ctrlHeld || !r.altHeld {
		t.Errorf("ctrl=%v alt=%v after press, want both held", r.ctrlHeld, r.altHeld)
	}
	r.handleKey("Control_R", 0)
	r.handleKey("Alt_L", 0)
	if r.ctrlHeld || r.altHeld {
		t.Errorf("ctrl=%v alt=%v after release, want both released", r.ctrlHeld, r.altHeld)
	}
}

func TestHandleKeyConfirmWaitsForRelease(t *testing.T) {
	r := &RegionSelector{
		running:   true,
		selection: SelectionState{hasSelection: true},
	}

	// Releasing a confirm key that was never pressed in the overlay must be ignored.
	r.handleKey("space", 0)
	if !r.running || r.pendingConfirmSym != "" {
		t.Fatalf("unpressed release modified state: running=%v pending=%q", r.running, r.pendingConfirmSym)
	}

	// Pressing space arms confirmation without tearing down the overlay early.
	r.handleKey("space", 1)
	if !r.running || r.pendingConfirmSym != "space" {
		t.Fatalf("after space press: running=%v pending=%q, want true / \"space\"", r.running, r.pendingConfirmSym)
	}

	// Key repeat and mismatched key presses/releases must not confirm or overwrite.
	r.handleKey("space", 2)
	r.handleKey("Return", 1)
	r.handleKey("Return", 0)
	if !r.running || r.pendingConfirmSym != "space" {
		t.Fatalf("after repeat/mismatched key: running=%v pending=%q, want true / \"space\"", r.running, r.pendingConfirmSym)
	}

	// Releasing space triggers finishSelection (which stops running when no surfaces exist).
	r.handleKey("space", 0)
	if r.running || r.pendingConfirmSym != "" {
		t.Fatalf("after space release: running=%v pending=%q, want false / \"\"", r.running, r.pendingConfirmSym)
	}
}

func TestHandleKeyConfirmEdgeCases(t *testing.T) {
	// Confirm press without a selection or hovered target must not arm.
	empty := &RegionSelector{running: true}
	empty.handleKey("space", 1)
	if empty.pendingConfirmSym != "" {
		t.Fatalf("empty selection armed pendingConfirmSym=%q", empty.pendingConfirmSym)
	}

	// Escape clears pendingConfirmSym.
	esc := &RegionSelector{
		running:   true,
		selection: SelectionState{hasSelection: true},
	}
	esc.handleKey("space", 1)
	esc.handleKey("Escape", 1)
	if !esc.cancelled || esc.running || esc.pendingConfirmSym != "" {
		t.Fatalf("after Escape: cancelled=%v running=%v pending=%q", esc.cancelled, esc.running, esc.pendingConfirmSym)
	}

	// Scroll phase waits for Return release and ignores space.
	scroll := &RegionSelector{running: true, phase: phaseScroll}
	scroll.handleKey("space", 1)
	if scroll.pendingConfirmSym != "" {
		t.Fatalf("phaseScroll armed space: pending=%q", scroll.pendingConfirmSym)
	}
	scroll.handleKey("Return", 1)
	if !scroll.running || scroll.pendingConfirmSym != "Return" {
		t.Fatalf("phaseScroll after Return press: running=%v pending=%q", scroll.running, scroll.pendingConfirmSym)
	}
	scroll.handleKey("Return", 0)
	if scroll.running || scroll.pendingConfirmSym != "" {
		t.Fatalf("phaseScroll after Return release: running=%v pending=%q", scroll.running, scroll.pendingConfirmSym)
	}
}
