package registries

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/spf13/afero"
)

type GitClient interface {
	PlainClone(path string, url string) error
	Pull(path string) error
	OriginURL(path string) (string, error)
}

// The plugin scan in core skips only .repos and *.meta, the one in QML skips dotted names.
func siblingPath(target, kind string) string {
	return filepath.Join(filepath.Dir(target), "."+filepath.Base(target)+"."+kind+".meta")
}

// ReplaceClone clones url and swaps it in for target, which is left as it was on failure.
// The sibling names are fixed, so the caller must hold a lock covering target.
func ReplaceClone(fs afero.Fs, git GitClient, target, url string) error {
	if err := RecoverClone(fs, target); err != nil {
		return fmt.Errorf("failed to clear an interrupted clone: %w", err)
	}

	staging := siblingPath(target, "new")
	defer func() { _ = fs.RemoveAll(staging) }()
	if err := git.PlainClone(staging, url); err != nil {
		return fmt.Errorf("failed to clone: %w", err)
	}
	if err := swap(fs, staging, target); err != nil {
		return fmt.Errorf("failed to replace clone: %w", err)
	}
	return nil
}

// SetAside moves target to where RecoverClone finds it, under the same lock.
func SetAside(fs afero.Fs, target string) (previous string, err error) {
	previous = siblingPath(target, "old")
	return previous, fs.Rename(target, previous)
}

// RecoverClone undoes what a crash in ReplaceClone or after SetAside left behind, under the same lock.
func RecoverClone(fs afero.Fs, target string) error {
	previous := siblingPath(target, "old")
	exists, err := afero.Exists(fs, target)
	if err != nil {
		return err
	}
	if !exists {
		if err := fs.Rename(previous, target); err != nil && !errors.Is(err, os.ErrNotExist) {
			return err
		}
	}
	return errors.Join(fs.RemoveAll(previous), fs.RemoveAll(siblingPath(target, "new")))
}

// RecoverClones runs RecoverClone on every target in dir that has siblings, under the same lock.
func RecoverClones(fs afero.Fs, dir string) error {
	entries, err := afero.ReadDir(fs, dir)
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return err
	}
	var errs []error
	for _, entry := range entries {
		// A regular file is the sidecar of a plugin whose id looks like a sibling name.
		if entry.Mode().IsRegular() {
			continue
		}
		for _, kind := range []string{"old", "new"} {
			name, hidden := strings.CutPrefix(entry.Name(), ".")
			name, sibling := strings.CutSuffix(name, "."+kind+".meta")
			if hidden && sibling && name != "" {
				errs = append(errs, RecoverClone(fs, filepath.Join(dir, name)))
			}
		}
	}
	return errors.Join(errs...)
}

func swap(fs afero.Fs, staging, target string) error {
	if _, ok := fs.(*afero.OsFs); ok && exchange(staging, target) == nil {
		return nil
	}

	previous := siblingPath(target, "old")
	if err := fs.Rename(target, previous); err != nil && !errors.Is(err, os.ErrNotExist) {
		return err
	}
	if err := fs.Rename(staging, target); err != nil {
		_ = fs.Rename(previous, target)
		return err
	}
	_ = fs.RemoveAll(previous)
	return nil
}
