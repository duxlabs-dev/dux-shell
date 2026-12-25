package distros

import (
	"context"
	"testing"

	"github.com/duxlabs-dev/dux-shell/core/internal/deps"
)

func TestParseMossInstalled(t *testing.T) {
	out := "\x1b[1mdux-shell\x1b[0m      \x1b[35m2.1.2\x1b[0m-\x1b[2m5\x1b[0m - Dux Modular Shell\n" +
		"\x1b[2mniri\x1b[0m           \x1b[35m26.04\x1b[0m-\x1b[2m3\x1b[0m - Scrollable-tiling compositor\n"
	got := parseMossList(out)
	if got["dux-shell"] != "2.1.2-5" || got["niri"] != "26.04-3" || len(got) != 2 {
		t.Fatalf("parseMossList = %v", got)
	}
}

// Install skips any dependency without a mapping, so a missing one would install nothing silently.
func TestAerynOSMapsEveryDetectedDependency(t *testing.T) {
	d := NewAerynOSDistribution(Registry["aerynos"], nil)
	for _, wm := range []deps.WindowManager{deps.WindowManagerNiri, deps.WindowManagerHyprland, deps.WindowManagerMango} {
		dependencies, err := d.DetectDependenciesWithTerminal(context.Background(), wm, deps.TerminalGhostty)
		if err != nil {
			t.Fatal(err)
		}
		mapping := d.GetPackageMapping(wm)
		for _, dep := range dependencies {
			pkg, ok := mapping[dep.Name]
			if !ok {
				t.Errorf("%v: %s has no package mapping", wm, dep.Name)
				continue
			}
			if pkg.Repository != RepoTypeSystem {
				t.Errorf("%v: %s maps to %s, want system repo", wm, dep.Name, pkg.Repository)
			}
		}
	}
}
