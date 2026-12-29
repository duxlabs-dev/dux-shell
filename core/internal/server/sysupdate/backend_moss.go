package sysupdate

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/lazyregexp"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

const (
	mossSystemRoot   = "/.moss"
	mossConfigDir    = "/etc/moss"
	mossStaleRootAge = time.Hour
)

var (
	mossUpdateRe  = lazyregexp.New(`(\S+)\s+(\S+) -> (\S+)`)
	mossPackageRe = lazyregexp.New(`(\S+)\s+(\S+)`)
)

func init() {
	RegisterSystemBackend(func() Backend { return &mossBackend{} })
}

type mossBackend struct{}

func (mossBackend) ID() string                         { return "moss" }
func (mossBackend) DisplayName() string                { return "Moss" }
func (mossBackend) Repo() RepoKind                     { return RepoSystem }
func (mossBackend) NeedsAuth() bool                    { return true }
func (mossBackend) RunsInTerminal() bool               { return false }
func (mossBackend) IsAvailable(_ context.Context) bool { return mossManaged() }

// moss is also installed on other distros to build packages.
func mossManaged() bool {
	if !commandExists("moss") {
		return false
	}
	_, err := os.Stat(filepath.Join(mossSystemRoot, "db", "state"))
	return err == nil
}

func (b mossBackend) CheckUpdates(ctx context.Context) ([]Package, error) {
	root, err := newMossCheckRoot()
	if err != nil {
		return nil, err
	}
	defer os.RemoveAll(root)

	out, err := mossCapture(ctx, mossDryRunArgv(root))
	if err != nil {
		return nil, err
	}
	updates, removals := parseMossSync(out, b.ID())
	if len(updates) == 0 || len(removals) == 0 {
		return updates, nil
	}

	explicit, err := mossCapture(ctx, []string{"moss", "-D", root, "pkg", "list", "--explicit"})
	if err != nil {
		return nil, err
	}
	return append(updates, keepExplicit(removals, explicit)...), nil
}

func (b mossBackend) Upgrade(ctx context.Context, opts UpgradeOptions, onLine func(string)) error {
	if opts.DryRun {
		root, err := newMossCheckRoot()
		if err != nil {
			return err
		}
		defer os.RemoveAll(root)
		return Run(ctx, mossDryRunArgv(root), RunOptions{OnLine: onLine})
	}
	if !BackendHasTargets(b, opts.Targets, opts.IncludeAUR, opts.IncludeFlatpak) {
		return nil
	}
	return Run(ctx, mossUpgradeArgv(opts), RunOptions{OnLine: onLine, AttachStdio: opts.AttachStdio})
}

// With /etc/moss/system-model.kdl present sync follows that file, otherwise the installed state.
func mossUpgradeArgv(opts UpgradeOptions) []string {
	return privilegedArgv(opts, withAutoYes(opts, []string{"moss", "sync", "--update"}, "--yes")...)
}

func mossDryRunArgv(root string) []string {
	return []string{"moss", "-D", root, "sync", "--update", "--dry-run"}
}

// Only root can refresh the system's repository indexes, so checks run in a throwaway root.
func newMossCheckRoot() (string, error) {
	base := filepath.Join(privateStateBase(), "moss-check")
	if err := utils.EnsurePrivateDir(base); err != nil {
		return "", err
	}
	removeStaleMossRoots(base)
	root, err := os.MkdirTemp(base, "root-")
	if err != nil {
		return "", err
	}
	if err := seedMossCheckRoot(root); err != nil {
		os.RemoveAll(root)
		return "", err
	}
	return root, nil
}

// A killed check never reaches its cleanup.
func removeStaleMossRoots(base string) {
	roots, _ := filepath.Glob(filepath.Join(base, "root-*"))
	for _, root := range roots {
		info, err := os.Lstat(root)
		if err != nil || time.Since(info.ModTime()) < mossStaleRootAge {
			continue
		}
		os.RemoveAll(root)
	}
}

func seedMossCheckRoot(root string) error {
	db := filepath.Join(root, ".moss", "db")
	usr := filepath.Join(root, "usr")
	for _, dir := range []string{db, usr} {
		if err := os.MkdirAll(dir, 0o700); err != nil {
			return err
		}
	}
	if err := os.Symlink("/usr/share", filepath.Join(usr, "share")); err != nil {
		return err
	}

	lock, err := os.Open(filepath.Join(mossSystemRoot, ".moss-lockfile"))
	if err != nil {
		return err
	}
	defer lock.Close()
	if err := syscall.Flock(int(lock.Fd()), syscall.LOCK_SH|syscall.LOCK_NB); err != nil {
		return errors.New("another moss operation is running")
	}
	// Copies, not links: a newer moss migrates the schema on open and needs to write.
	for _, name := range []string{"state", "install"} {
		if err := copyFile(filepath.Join(mossSystemRoot, "db", name), filepath.Join(db, name)); err != nil {
			return err
		}
	}
	if err := copyFile("/usr/.stateID", filepath.Join(usr, ".stateID")); err != nil {
		return err
	}
	return copyMossConfig(filepath.Join(root, mossConfigDir))
}

// Copied because moss rewrites outdated repository files, even on a dry run.
// Links are followed: a relative one would dangle here and hide the system model.
func copyMossConfig(dst string) error {
	for _, dir := range []string{"", "repo.d"} {
		if err := os.MkdirAll(filepath.Join(dst, dir), 0o700); err != nil {
			return err
		}
		files, err := filepath.Glob(filepath.Join(mossConfigDir, dir, "*"))
		if err != nil {
			return err
		}
		for _, src := range files {
			info, err := os.Stat(src)
			if errors.Is(err, os.ErrNotExist) {
				continue
			}
			if err != nil {
				return err
			}
			if !info.Mode().IsRegular() {
				continue
			}
			if err := copyFile(src, filepath.Join(dst, dir, filepath.Base(src))); err != nil {
				return err
			}
		}
	}
	return nil
}

func mossCapture(ctx context.Context, argv []string) (string, error) {
	out, err := exec.CommandContext(ctx, argv[0], argv[1:]...).Output()
	if err == nil {
		return string(out), nil
	}
	if ctx.Err() != nil {
		return "", ctx.Err()
	}
	return "", mossError(string(out), err)
}

// moss reports errors on stdout, except for repository formats it handles separately.
func mossError(out string, err error) error {
	for line := range strings.SplitSeq(out, "\n") {
		if msg, ok := strings.CutPrefix(line, "Error: "); ok {
			return errors.New(msg)
		}
	}
	if strings.Contains(out, "new repository format") {
		return errors.New("a repository uses an outdated format, run 'sudo moss repo update' in a terminal")
	}
	if exitErr, ok := errors.AsType[*exec.ExitError](err); ok && strings.Contains(string(exitErr.Stderr), "unsupported repo format") {
		return errors.New("a repository uses a format this version of moss does not support")
	}
	return err
}

// moss prints as many "name  version" or "name  old -> new" columns as fit the width.
func parseMossSync(out, backendID string) (updates, removals []Package) {
	removing := false
	for line := range strings.SplitSeq(out, "\n") {
		if strings.HasPrefix(line, "The following ") {
			removing = strings.Contains(line, "will be removed")
			continue
		}
		if removing {
			for _, m := range mossPackageRe().FindAllStringSubmatch(line, -1) {
				removals = append(removals, Package{Name: m[1], Repo: RepoSystem, Backend: backendID, FromVersion: m[2], Uninstall: true})
			}
			continue
		}
		for _, m := range mossUpdateRe().FindAllStringSubmatch(line, -1) {
			updates = append(updates, Package{Name: m[1], Repo: RepoSystem, Backend: backendID, FromVersion: m[2], ToVersion: m[3]})
		}
	}
	return updates, removals
}

// Orphaned dependencies are routine, but a system model also removes packages the user added without listing them.
func keepExplicit(removals []Package, explicitList string) []Package {
	explicit := make(map[string]bool)
	for line := range strings.SplitSeq(explicitList, "\n") {
		name, _, _ := strings.Cut(line, " ")
		explicit[name] = true
	}
	return slices.DeleteFunc(removals, func(p Package) bool { return !explicit[p.Name] })
}

// `moss search-file` matches substrings: "/usr/bin/dms from dux-shell"
func parseMossFileOwner(out, path string) string {
	for line := range strings.SplitSeq(out, "\n") {
		if name, ok := strings.CutPrefix(line, path+" from "); ok {
			return strings.TrimSpace(name)
		}
	}
	return ""
}

func parseMossVersion(installed, name string) string {
	for line := range strings.SplitSeq(installed, "\n") {
		fields := strings.Fields(line)
		if len(fields) >= 2 && fields[0] == name {
			return fields[1]
		}
	}
	return ""
}
