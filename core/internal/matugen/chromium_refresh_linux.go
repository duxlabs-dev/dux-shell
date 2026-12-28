package matugen

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
)

var chromiumBinaries = []string{"chrome", "chromium", "chromium-browser", "brave", "msedge", "helium"}

// The running binary with its own profile selection reaches that instance instead of starting one.
func runningChromiumMains() []chromiumMain {
	entries, err := os.ReadDir("/proc")
	if err != nil {
		return nil
	}
	var mains []chromiumMain
	for _, entry := range entries {
		dir := filepath.Join("/proc", entry.Name())
		exe, err := os.Readlink(filepath.Join(dir, "exe"))
		if err != nil || !slices.Contains(chromiumBinaries, filepath.Base(exe)) {
			continue
		}
		cmdline, err := os.ReadFile(filepath.Join(dir, "cmdline"))
		if err != nil {
			continue
		}
		m := chromiumMain{Args: []string{exe}}
		helper := false
		for arg := range strings.SplitSeq(strings.TrimRight(string(cmdline), "\x00"), "\x00") {
			switch {
			case strings.HasPrefix(arg, "--type="):
				helper = true
			case strings.HasPrefix(arg, "--user-data-dir="):
				m.Args = append(m.Args, arg)
			}
		}
		if helper {
			continue
		}
		environ, err := os.ReadFile(filepath.Join(dir, "environ"))
		if err != nil {
			continue
		}
		for kv := range strings.SplitSeq(string(environ), "\x00") {
			if isChromiumProfileEnv(kv) {
				m.Env = append(m.Env, kv)
			}
		}
		if !slices.ContainsFunc(mains, func(o chromiumMain) bool {
			return slices.Equal(o.Args, m.Args) && slices.Equal(o.Env, m.Env)
		}) {
			mains = append(mains, m)
		}
	}
	return mains
}
