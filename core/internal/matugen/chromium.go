package matugen

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/lazyregexp"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

const (
	chromiumPolicyFile = "dms-theme.json"
	chromiumMarkerFile = "chromium-policy"
)

type chromiumBrowser struct {
	ID        string
	PolicyDir string
	Commands  []string
}

// Helium and ungoogled-chromium read Chromium's policy dir.
var chromiumBrowsers = []chromiumBrowser{
	{"chromium", "/etc/chromium/policies/managed", []string{"chromium", "chromium-browser", "helium", "helium-browser"}},
	{"chrome", "/etc/opt/chrome/policies/managed", []string{"google-chrome-stable", "google-chrome", "google-chrome-beta", "google-chrome-unstable"}},
	{"brave", "/etc/brave/policies/managed", []string{"brave", "brave-browser", "brave-browser-stable"}},
	{"edge", "/etc/opt/edge/policies/managed", []string{"microsoft-edge-stable", "microsoft-edge"}},
}

var chromiumHexRe = lazyregexp.New(`^[0-9a-f]{6}$`)

func chromiumPolicyContent(hex string) []byte {
	return fmt.Appendf(nil, "{\"BrowserThemeColor\": \"#%s\"}\n", hex)
}

func chromiumPolicyPath(b chromiumBrowser) string {
	return filepath.Join(b.PolicyDir, chromiumPolicyFile)
}

// WriteChromiumPolicy runs as root through pkexec and clears the policy from every non-target browser.
func WriteChromiumPolicy(hex string, targets []string) error {
	if !chromiumHexRe().MatchString(hex) {
		return fmt.Errorf("invalid color %q", hex)
	}
	want := map[string]bool{}
	for _, t := range targets {
		if !slices.ContainsFunc(chromiumBrowsers, func(b chromiumBrowser) bool { return b.ID == t }) {
			return fmt.Errorf("unknown browser %q", t)
		}
		want[t] = true
	}
	content := chromiumPolicyContent(hex)
	var errs []error
	for _, b := range chromiumBrowsers {
		if !want[b.ID] {
			if err := os.Remove(chromiumPolicyPath(b)); err != nil && !os.IsNotExist(err) {
				errs = append(errs, err)
			}
			continue
		}
		if err := writeRootPolicy(b.PolicyDir, content); err != nil {
			errs = append(errs, fmt.Errorf("%s: %w", b.PolicyDir, err))
		}
	}
	return errors.Join(errs...)
}

func writeRootPolicy(dir string, content []byte) error {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	if err := checkRootOwnedDir(dir); err != nil {
		return err
	}
	// A fresh O_EXCL name, renamed over the old file so a running browser never sees it missing.
	f, err := os.CreateTemp(dir, ".dms-theme-*")
	if err != nil {
		return err
	}
	_, err = f.Write(content)
	if err == nil {
		err = f.Chmod(0o644)
	}
	if cerr := f.Close(); err == nil {
		err = cerr
	}
	if err == nil {
		err = os.Rename(f.Name(), filepath.Join(dir, chromiumPolicyFile))
	}
	if err != nil {
		os.Remove(f.Name())
	}
	return err
}

// A symlink or a directory another user can write on the way lets them redirect a root write.
func checkRootOwnedDir(dir string) error {
	for p := filepath.Clean(dir); p != "/" && p != "."; p = filepath.Dir(p) {
		info, err := os.Lstat(p)
		if err != nil {
			return err
		}
		st, ok := info.Sys().(*syscall.Stat_t)
		switch {
		case !info.IsDir():
			return fmt.Errorf("%s is not a plain directory", p)
		case !ok || st.Uid != 0:
			return fmt.Errorf("%s is not owned by root", p)
		case info.Mode().Perm()&0o022 != 0:
			return fmt.Errorf("%s is writable by other users", p)
		}
	}
	return nil
}

func ClearChromiumPolicy() error {
	return WriteChromiumPolicy("000000", nil)
}

func detectChromiumBrowsers(checker utils.AppChecker) []string {
	var ids []string
	for _, b := range chromiumBrowsers {
		if checker.AnyCommandExists(b.Commands...) {
			ids = append(ids, b.ID)
		}
	}
	return ids
}

// Lets the privileged helper run only when a file has to change.
func chromiumPolicyCurrent(hex string, targets []string) bool {
	content := chromiumPolicyContent(hex)
	for _, b := range chromiumBrowsers {
		data, err := os.ReadFile(chromiumPolicyPath(b))
		if !slices.Contains(targets, b.ID) {
			if err == nil {
				return false
			}
			continue
		}
		if err != nil || !bytes.Equal(data, content) {
			return false
		}
	}
	return true
}

var runPolicyHelper = func(ctx context.Context, args ...string) error {
	pkexec, err := exec.LookPath("pkexec")
	if err != nil {
		return err
	}
	self, err := os.Executable()
	if err != nil {
		return err
	}
	out, err := exec.CommandContext(ctx, pkexec, append([]string{self}, args...)...).CombinedOutput()
	if err != nil {
		return fmt.Errorf("%w %s", err, strings.TrimSpace(string(out)))
	}
	return nil
}

var chromiumSync struct {
	mu     sync.Mutex
	latest atomic.Uint64
}

// Serializes policy writes and drops any a newer theme superseded.
func queueChromiumPolicy(async, enabled bool, checker utils.AppChecker, color string) {
	gen := chromiumSync.latest.Add(1)
	run := func() {
		chromiumSync.mu.Lock()
		defer chromiumSync.mu.Unlock()
		if chromiumSync.latest.Load() != gen {
			return
		}
		syncChromiumPolicy(enabled, checker, color)
	}
	if async {
		go run()
		return
	}
	run()
}

// The policy is system-wide, so only the account that turned it on clears it.
func syncChromiumPolicy(enabled bool, checker utils.AppChecker, color string) {
	marker := filepath.Join(utils.XDGStateHome(), "dms", chromiumMarkerFile)
	_, err := os.Stat(marker)
	owned := err == nil
	if !enabled && !owned {
		return
	}

	var targets []string
	hex := "000000"
	if enabled {
		targets = detectChromiumBrowsers(checker)
		normalized, err := NormalizeHexColor(color)
		if err != nil {
			log.Warnf("Chromium policy: %v", err)
			return
		}
		hex = strings.ToLower(strings.TrimPrefix(normalized, "#"))
	}
	if !chromiumPolicyCurrent(hex, targets) {
		args := []string{"browser-policy", "clear"}
		if len(targets) > 0 {
			args = []string{"browser-policy", "set", hex, strings.Join(targets, ",")}
		}
		// Bounded so an unanswered password prompt cannot block the next write forever.
		ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
		defer cancel()
		if err := runPolicyHelper(ctx, args...); err != nil {
			log.Warnf("Chromium policy update failed: %v", err)
			return
		}
		log.Infof("Chromium policy: %s for %v", hex, targets)
		defer refreshChromium()
	}
	if enabled {
		writeMarker(marker)
	} else {
		os.Remove(marker)
	}
}

func writeMarker(path string) {
	if _, err := os.Stat(path); err == nil {
		return
	}
	_ = os.MkdirAll(filepath.Dir(path), 0o755)
	_ = os.WriteFile(path, nil, 0o644)
}

var refreshChromium = refreshRunningChromium

// A running browser rereads its policy dir only seconds later; reload it now as chrome://policy does.
func refreshRunningChromium() {
	var wg sync.WaitGroup
	for _, m := range runningChromiumMains() {
		wg.Go(func() {
			ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
			defer cancel()
			cmd := exec.CommandContext(ctx, m.Args[0], append(m.Args[1:], "--refresh-platform-policy", "--no-startup-window")...)
			cmd.Env = append(slices.DeleteFunc(os.Environ(), isChromiumProfileEnv), m.Env...)
			// If the singleton misses, this starts a hidden browser; kill all of it.
			cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
			cmd.Cancel = func() error { return syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL) }
			if err := cmd.Run(); err != nil {
				log.Warnf("Chromium policy refresh for %s: %v", m.Args[0], err)
			}
		})
	}
	wg.Wait()
}

type chromiumMain struct {
	Args []string
	Env  []string
}

// These pick the profile dir, so the refresh must see the browser's own values.
var chromiumProfileEnv = []string{"CHROME_USER_DATA_DIR", "CHROME_CONFIG_HOME", "XDG_CONFIG_HOME"}

func isChromiumProfileEnv(kv string) bool {
	key, _, _ := strings.Cut(kv, "=")
	return slices.Contains(chromiumProfileEnv, key)
}
