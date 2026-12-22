package main

import (
	"testing"

	"github.com/duxlabs-dev/dux-shell/core/internal/deps"
	"github.com/duxlabs-dev/dux-shell/core/internal/distros"
)

// PlanVariantSwap reports canonical names, so a legacy name here would never match in switchEffects.
func TestSwitchNamesAreCanonical(t *testing.T) {
	names := append([]string{}, switchFamily...)
	for _, name := range switchAliases {
		names = append(names, name)
	}
	for _, name := range names {
		if canonical := deps.CanonicalName(name); canonical != name {
			t.Errorf("%q is planned as %q", name, canonical)
		}
	}
}

func TestRuntimeSwitchRestartsTheShell(t *testing.T) {
	if _, ok := switchAliases["dux-qt-runtime"]; !ok {
		t.Fatal("dux-qt-runtime is not a switchable package")
	}
	swap := distros.VariantSwap{Dep: deps.CanonicalName("dux-qt-runtime")}
	shellChanges, snapshotLabel := switchEffects([]distros.VariantSwap{swap}, deps.VariantGit)
	if !shellChanges || snapshotLabel != "" {
		t.Errorf("runtime switch: restart=%v backup=%q, want restart and no backup", shellChanges, snapshotLabel)
	}
}
