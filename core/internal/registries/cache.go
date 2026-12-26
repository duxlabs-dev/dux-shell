package registries

import (
	"errors"
	"fmt"
	"path/filepath"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/spf13/afero"
)

const maxAge = 5 * time.Minute

var errServingOld = errors.New("serving the last clone")

type Cache struct {
	Fs  afero.Fs
	Dir string
	Git GitClient
}

// Update syncs each source and passes its clone to load, all under the cache lock. A failing
// registry is reported in the joined error but does not block the others.
func (c Cache) Update(sources []Source, force bool, load func(dir string) error) error {
	unlock, err := LockCache()
	if err != nil {
		return err
	}
	defer unlock()

	c.resetLegacy()
	var errs []error
	for _, src := range sources {
		dir := filepath.Join(c.Dir, src.Name)
		if err := c.sync(dir, src.URL, force); err != nil {
			errs = append(errs, fmt.Errorf("registry %s: %w", src.Name, err))
			if !errors.Is(err, errServingOld) {
				continue
			}
		}
		if err := load(dir); err != nil {
			errs = append(errs, fmt.Errorf("registry %s: %w", src.Name, err))
		}
	}
	return errors.Join(errs...)
}

// A cached clone is reused only when its origin still matches the configured
// URL; renamed or re-pointed registries re-clone instead of pulling from the
// stale remote. A clone pulled within maxAge is used as is unless forced.
func (c Cache) sync(dir, url string, force bool) error {
	_ = RecoverClone(c.Fs, dir)
	exists, err := afero.DirExists(c.Fs, dir)
	if err != nil {
		return fmt.Errorf("failed to check cache directory: %w", err)
	}

	if exists {
		origin, originErr := c.Git.OriginURL(dir)
		if originErr == nil && origin == url {
			return c.refresh(dir, url, force)
		}
		if err := c.Fs.RemoveAll(dir); err != nil {
			return fmt.Errorf("failed to remove stale registry cache: %w", err)
		}
	}

	if err := c.Fs.MkdirAll(c.Dir, 0o700); err != nil {
		return fmt.Errorf("failed to create cache directory: %w", err)
	}
	if err := c.Git.PlainClone(dir, url); err != nil {
		return fmt.Errorf("failed to clone: %w", err)
	}
	c.touch(dir)
	return nil
}

func (c Cache) refresh(dir, url string, force bool) error {
	if !force && c.fresh(dir) {
		return nil
	}
	if pullErr := c.Git.Pull(dir); pullErr != nil {
		if err := ReplaceClone(c.Fs, c.Git, dir, url); err != nil {
			log.Warn("registry update failed, serving the last clone", "dir", dir, "pullErr", pullErr, "err", err)
			return fmt.Errorf("%w: %w", errServingOld, err)
		}
	}
	c.touch(dir)
	return nil
}

func stampPath(dir string) string {
	return dir + ".pulled"
}

func (c Cache) fresh(dir string) bool {
	info, err := c.Fs.Stat(stampPath(dir))
	if err != nil {
		return false
	}
	// A stamp from the future (clock change, tampering) would otherwise never expire.
	age := time.Since(info.ModTime())
	return age >= 0 && age < maxAge
}

func (c Cache) touch(dir string) {
	path := stampPath(dir)
	if err := afero.WriteFile(c.Fs, path, nil, 0o600); err != nil {
		return
	}
	now := time.Now()
	_ = c.Fs.Chtimes(path, now, now)
}

// Pre-multi-registry caches were a single clone at the base dir; the per-name
// layout nests under it, so a leftover clone is deleted wholesale first.
func (c Cache) resetLegacy() {
	if exists, _ := afero.DirExists(c.Fs, filepath.Join(c.Dir, ".git")); exists {
		_ = c.Fs.RemoveAll(c.Dir)
	}
}
