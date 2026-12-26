package registries

import (
	"fmt"
	"os"
	"path/filepath"
	"syscall"

	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

func LockCache() (unlock func(), err error) {
	return lock("registry")
}

// LockPlugins covers every app's plugin folder. Never take it while holding LockCache.
func LockPlugins() (unlock func(), err error) {
	return lock("plugins")
}

// flock is per open file, so concurrent goroutines contend like separate processes.
func lock(name string) (unlock func(), err error) {
	dir := filepath.Join(utils.RuntimeDir(), "dms")
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, fmt.Errorf("create %s lock dir: %w", name, err)
	}

	f, err := os.OpenFile(filepath.Join(dir, name+".lock"), os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		return nil, fmt.Errorf("open %s lock: %w", name, err)
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX); err != nil {
		f.Close()
		return nil, fmt.Errorf("acquire %s lock: %w", name, err)
	}
	return func() {
		_ = syscall.Flock(int(f.Fd()), syscall.LOCK_UN)
		f.Close()
	}, nil
}
