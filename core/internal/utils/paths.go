package utils

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"syscall"

	"github.com/duxlabs-dev/dux-go/paths"
)

var app = paths.New("dms")

func App() paths.App { return app }

func RuntimeDir() string { return app.SocketDir() }

func XDGStateHome() string { return paths.XDGStateHome() }

func XDGDataHome() string { return paths.XDGDataHome() }

func XDGCacheHome() string { return paths.XDGCacheHome() }

func XDGConfigHome() string { return paths.XDGConfigHome() }

func ExpandPath(path string) (string, error) { return paths.ExpandPath(path) }

func ResolveParent(path string) string {
	parent, err := filepath.EvalSymlinks(filepath.Dir(path))
	if err != nil {
		return path
	}
	return filepath.Join(parent, filepath.Base(path))
}

// IsSafePathComponent rejects ids that aren't a single path component, so filepath.Join can't
// resolve (and later RemoveAll) outside the directory they are joined to.
func IsSafePathComponent(s string) bool {
	if s == "" || s == "." || s == ".." {
		return false
	}
	return !strings.ContainsAny(s, "/\\")
}

// EnsurePrivateDir creates dir as 0700 and refuses one that is a symlink or owned by another user,
// so files written inside cannot be redirected or read by someone else.
func EnsurePrivateDir(dir string) error {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	fi, err := os.Lstat(dir)
	if err != nil {
		return err
	}
	if !fi.IsDir() {
		return fmt.Errorf("%s is not a directory", dir)
	}
	if st, ok := fi.Sys().(*syscall.Stat_t); ok && int(st.Uid) != os.Getuid() {
		return fmt.Errorf("%s is not owned by the current user", dir)
	}
	if fi.Mode().Perm()&0o077 == 0 {
		return nil
	}
	return os.Chmod(dir, 0o700)
}

func XDGPicturesDir() string {
	if dir := os.Getenv("XDG_PICTURES_DIR"); dir != "" {
		if expanded, err := ExpandPath(dir); err == nil {
			return expanded
		}
	}

	data, err := os.ReadFile(filepath.Join(XDGConfigHome(), "user-dirs.dirs"))
	if err != nil {
		return ""
	}

	const prefix = "XDG_PICTURES_DIR="
	for line := range strings.SplitSeq(string(data), "\n") {
		if len(line) == 0 || line[0] == '#' {
			continue
		}
		if !strings.HasPrefix(line, prefix) {
			continue
		}
		path := strings.Trim(line[len(prefix):], "\"")
		expanded, err := ExpandPath(path)
		if err != nil {
			return ""
		}
		return expanded
	}
	return ""
}

func EmacsConfigDir() string {
	home, _ := os.UserHomeDir()

	emacsD := filepath.Join(home, ".emacs.d")
	if info, err := os.Stat(emacsD); err == nil && info.IsDir() {
		return emacsD
	}

	xdgEmacs := filepath.Join(XDGConfigHome(), "emacs")
	if info, err := os.Stat(xdgEmacs); err == nil && info.IsDir() {
		return xdgEmacs
	}

	return ""
}
