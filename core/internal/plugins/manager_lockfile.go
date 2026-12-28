package plugins

import (
	"errors"
	"fmt"
	"path/filepath"
	"strings"

	"github.com/duxlabs-dev/dux-shell/core/internal/registries"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/spf13/afero"
)

func (m *Manager) lockStore() *LockStore {
	lockPath := m.lockPath
	if lockPath == "" {
		lockPath = filepath.Join(filepath.Dir(m.pluginsDir), "plugins.lock.json")
	}
	return NewLockStore(m.fs, lockPath)
}

func (m *Manager) GetLockfilePath() string {
	return m.lockStore().Path()
}

func (m *Manager) EnsureLockfile() error {
	_, err := m.ensureLockfile()
	return err
}

func (m *Manager) ensureLockfile() (PluginLockfile, error) {
	store := m.lockStore()
	exists, err := store.Exists()
	if err != nil {
		return PluginLockfile{}, fmt.Errorf("failed to check plugin lockfile: %w", err)
	}
	// An app's lock only records installs made here, so it is never built from what is on disk.
	if m.app != nil {
		lock, err := store.Load()
		// An empty lock with no app claims nothing, so it is taken over.
		if err == nil && exists && lock.App != m.app.ID && (lock.App != "" || len(lock.Plugins) > 0) {
			return PluginLockfile{}, fmt.Errorf("%s is not the %s plugin lockfile", store.Path(), m.app.Name)
		}
		lock.App = m.app.ID
		return lock, err
	}
	if exists {
		return store.Load()
	}

	lock, _, err := m.SnapshotLockfile()
	if err != nil {
		return PluginLockfile{}, err
	}
	if err := store.Write(lock); err != nil {
		return PluginLockfile{}, err
	}
	return lock, nil
}

func (m *Manager) SnapshotLockfile() (PluginLockfile, []string, error) {
	lock := NewPluginLockfile()
	warnings := []string{}

	exists, err := afero.DirExists(m.fs, m.pluginsDir)
	if err != nil {
		return PluginLockfile{}, nil, fmt.Errorf("failed to check plugins directory: %w", err)
	}
	if !exists {
		return lock, warnings, nil
	}

	entries, err := afero.ReadDir(m.fs, m.pluginsDir)
	if err != nil {
		return PluginLockfile{}, nil, fmt.Errorf("failed to read plugins directory: %w", err)
	}

	for _, entry := range entries {
		name := entry.Name()
		if name == ".repos" || strings.HasSuffix(name, ".meta") {
			continue
		}

		pluginPath := filepath.Join(m.pluginsDir, name)
		manifest := m.getPluginManifest(pluginPath)
		if manifest == nil || manifest.ID == "" {
			continue
		}

		locked, repoPath, err := m.lockedPluginFromInstall(pluginPath)
		if err != nil {
			warnings = append(warnings, fmt.Sprintf("%s: %v", manifest.ID, err))
			continue
		}
		commit, err := m.gitClient.CurrentRevision(repoPath)
		if err != nil {
			warnings = append(warnings, fmt.Sprintf("%s: cannot read git revision: %v", manifest.ID, err))
			continue
		}
		locked.Commit = commit
		lock.SetRepositoryCommit(locked.Repo, commit)
		lock.Plugins[manifest.ID] = locked
	}

	if err := lock.Validate(); err != nil {
		return PluginLockfile{}, warnings, err
	}
	return lock, warnings, nil
}

func (m *Manager) lockedPluginFromInstall(pluginPath string) (LockedPlugin, string, error) {
	metaPath := pluginPath + ".meta"
	if metaExists, _ := afero.Exists(m.fs, metaPath); metaExists {
		data, err := afero.ReadFile(m.fs, metaPath)
		if err != nil {
			return LockedPlugin{}, "", fmt.Errorf("failed to read legacy metadata: %w", err)
		}
		metadata := parseLegacyPluginMetadata(string(data))
		repo := metadata["repo"]
		path := metadata["path"]
		repoDir := metadata["repodir"]
		if repo == "" || repoDir == "" {
			return LockedPlugin{}, "", fmt.Errorf("legacy metadata is incomplete")
		}
		if err := validatePluginRepo(repo); err != nil {
			return LockedPlugin{}, "", err
		}
		if !utils.IsSafePathComponent(repoDir) {
			return LockedPlugin{}, "", fmt.Errorf("legacy repository directory is invalid")
		}
		if err := validatePluginRepoPath(path); err != nil {
			return LockedPlugin{}, "", err
		}
		return LockedPlugin{Repo: repo, Path: path}, filepath.Join(m.pluginsDir, ".repos", repoDir), nil
	}

	repo, err := m.gitClient.OriginURL(pluginPath)
	if err != nil {
		return LockedPlugin{}, "", fmt.Errorf("plugin is not a managed git checkout")
	}
	if err := validatePluginRepo(repo); err != nil {
		return LockedPlugin{}, "", err
	}
	return LockedPlugin{Repo: repo}, pluginPath, nil
}

func parseLegacyPluginMetadata(data string) map[string]string {
	metadata := make(map[string]string)
	for line := range strings.SplitSeq(data, "\n") {
		key, value, ok := strings.Cut(line, "=")
		if ok {
			metadata[strings.TrimSpace(key)] = strings.TrimSpace(value)
		}
	}
	return metadata
}

func (m *Manager) recordInstalledPlugin(plugin Plugin, repoPath string) error {
	lock, err := m.ensureLockfile()
	if err != nil {
		return err
	}
	commit, err := m.gitClient.CurrentRevision(repoPath)
	if err != nil {
		return fmt.Errorf("failed to read installed plugin revision: %w", err)
	}

	lock.SetRepositoryCommit(plugin.Repo, commit)
	lock.Plugins[plugin.ID] = LockedPlugin{
		Repo:   plugin.Repo,
		Path:   plugin.Path,
		Commit: commit,
	}
	return m.lockStore().Write(lock)
}

func (m *Manager) WriteCurrentLockfile(outputPath string) ([]string, error) {
	lock, warnings, err := m.SnapshotLockfile()
	if err != nil {
		return warnings, err
	}
	if err := m.lockStore().Write(lock); err != nil {
		return warnings, err
	}
	if outputPath != "" && outputPath != m.GetLockfilePath() {
		if err := NewLockStore(m.fs, outputPath).Write(lock); err != nil {
			return warnings, err
		}
	}
	return warnings, nil
}

func (m *Manager) RestoreFromLockfile(sourcePath string, prune bool) error {
	if sourcePath == "" {
		sourcePath = m.GetLockfilePath()
	}
	sourceStore := NewLockStore(m.fs, sourcePath)
	exists, err := sourceStore.Exists()
	if err != nil {
		return fmt.Errorf("failed to check plugin lockfile: %w", err)
	}
	if !exists {
		return fmt.Errorf("plugin lockfile not found: %s", sourcePath)
	}
	target, err := sourceStore.Load()
	if err != nil {
		return err
	}
	if target.App != "" {
		return fmt.Errorf("lockfile is for %s plugins, restore only covers shell plugins", target.App)
	}
	unlock, err := m.lockFolders()
	if err != nil {
		return err
	}
	defer unlock()

	current, err := m.ensureLockfile()
	if err != nil {
		return err
	}

	for _, id := range target.IDs() {
		wanted := target.Plugins[id]
		removeInstall := func() error { return m.uninstallByID(id) }
		discardReplaced := func() {}
		installedPath, err := m.findInstalledPath(id)
		if err != nil {
			return err
		}

		if wanted.Path != "" {
			sharedRepo := m.repositoryPath(id, wanted)
			if edited, _, err := m.gitClient.LocalChanges(sharedRepo); err == nil && edited && !m.isAt(sharedRepo, wanted.Commit) {
				return fmt.Errorf("failed to restore plugin %q: %w: %s", id, ErrLocalChanges, sharedRepo)
			}
		}

		replacing := false
		if installedPath != "" {
			existing, managed := current.Plugins[id]
			if !managed {
				return fmt.Errorf("plugin %q is already installed but is not managed by the lockfile", id)
			}
			if existing.Repo != wanted.Repo || existing.Path != wanted.Path {
				removeInstall, discardReplaced, err = m.setAside(id, installedPath, current, wanted)
				if err != nil {
					return err
				}
				replacing = true
				installedPath = ""
			}
		}

		plugin := Plugin{ID: id, Name: id, Repo: wanted.Repo, Path: wanted.Path}
		newlyInstalled := installedPath == ""
		if installedPath == "" {
			if err := m.install(plugin); err != nil {
				if replacing {
					err = errors.Join(err, removeInstall())
				}
				return fmt.Errorf("failed to restore plugin %q: %w", id, err)
			}
		}

		repoPath := m.repositoryPath(id, wanted)
		previousCommit, err := m.gitClient.CurrentRevision(repoPath)
		if err != nil {
			if newlyInstalled {
				removeInstall() //nolint:errcheck
			}
			return fmt.Errorf("failed to read current revision for plugin %q: %w", id, err)
		}
		if err := m.checkout(repoPath, wanted.Commit); err != nil {
			if newlyInstalled {
				if rollbackErr := removeInstall(); rollbackErr != nil {
					return fmt.Errorf("failed to restore plugin %q at %s: %w (also failed to remove the partial install: %v)", id, wanted.Commit, err, rollbackErr)
				}
			}
			return fmt.Errorf("failed to restore plugin %q at %s: %w", id, wanted.Commit, err)
		}
		rollback := func(restoreErr error) error {
			if newlyInstalled {
				if rollbackErr := removeInstall(); rollbackErr != nil {
					return fmt.Errorf("%w (also failed to remove the partial install: %v)", restoreErr, rollbackErr)
				}
				return restoreErr
			}
			if rollbackErr := m.checkout(repoPath, previousCommit); rollbackErr != nil {
				return fmt.Errorf("%w (also failed to restore revision %s: %v)", restoreErr, previousCommit, rollbackErr)
			}
			return restoreErr
		}
		pluginPath := installedPath
		if pluginPath == "" {
			pluginPath = filepath.Join(m.pluginsDir, id)
		}
		if actualID := m.getPluginID(pluginPath); actualID != id {
			return rollback(fmt.Errorf("restored plugin %q has manifest id %q", id, actualID))
		}
		if err := m.recordInstalledPlugin(plugin, repoPath); err != nil {
			return rollback(err)
		}
		discardReplaced()
		current, err = m.lockStore().Load()
		if err != nil {
			return err
		}
	}

	if prune {
		for _, id := range current.IDs() {
			if _, wanted := target.Plugins[id]; wanted {
				continue
			}
			if err := m.uninstallByID(id); err != nil {
				return fmt.Errorf("failed to prune plugin %q: %w", id, err)
			}
		}
		return m.lockStore().Write(target)
	}

	merged, err := m.lockStore().Load()
	if err != nil {
		return err
	}
	for id, plugin := range target.Plugins {
		merged.SetRepositoryCommit(plugin.Repo, plugin.Commit)
		merged.Plugins[id] = plugin
	}
	return m.lockStore().Write(merged)
}

// setAside makes room for another source of an installed plugin. Call one of putBack and discard.
func (m *Manager) setAside(id, installedPath string, current PluginLockfile, wanted LockedPlugin) (putBack func() error, discard func(), err error) {
	if m.isSystemPlugin(installedPath) {
		return nil, nil, fmt.Errorf("cannot replace system plugin: %s", id)
	}
	newPath := filepath.Join(m.pluginsDir, id)
	if installedPath != newPath {
		for _, path := range []string{newPath, newPath + ".meta"} {
			exists, err := m.lexists(path)
			if err != nil {
				return nil, nil, fmt.Errorf("failed to check %s: %w", path, err)
			}
			if exists {
				return nil, nil, fmt.Errorf("cannot replace plugin %q: %s is in the way", id, path)
			}
		}
	}
	existing := current.Plugins[id]
	if err := m.requireDiscardable(id, existing, wanted); err != nil {
		return nil, nil, err
	}
	wantedRepo := m.repositoryPath(id, wanted)
	wantedRepoCommit, wantedRepoErr := m.gitClient.CurrentRevision(wantedRepo)
	sidecar, sidecarErr := afero.ReadFile(m.fs, installedPath+".meta")
	previous, err := registries.SetAside(m.fs, installedPath)
	if err != nil {
		return nil, nil, fmt.Errorf("failed to set plugin %q aside: %w", id, err)
	}
	removeUnusedRepo := func(plugin LockedPlugin) {
		if plugin.Path == "" {
			return
		}
		if unused, err := m.shouldCleanupRepo(plugin.Repo, ""); err == nil && unused {
			m.fs.RemoveAll(m.repositoryPath(id, plugin)) //nolint:errcheck
		}
	}

	putBack = func() error {
		if err := errors.Join(m.fs.RemoveAll(newPath), m.fs.RemoveAll(newPath+".meta"), m.fs.Rename(previous, installedPath)); err != nil {
			return err
		}
		if sidecarErr == nil {
			err = afero.WriteFile(m.fs, installedPath+".meta", sidecar, 0o644)
		}
		err = errors.Join(err, m.lockStore().Write(current))
		if wantedRepoErr == nil && !m.isAt(wantedRepo, wantedRepoCommit) {
			return errors.Join(err, m.checkout(wantedRepo, wantedRepoCommit))
		}
		if wantedRepoErr != nil && err == nil {
			removeUnusedRepo(wanted)
		}
		return err
	}
	discard = func() {
		m.fs.RemoveAll(previous) //nolint:errcheck
		if wanted.Path == "" {
			m.fs.Remove(installedPath + ".meta") //nolint:errcheck
		}
		removeUnusedRepo(existing)
	}
	return putBack, discard, nil
}

func (m *Manager) requireDiscardable(id string, existing, wanted LockedPlugin) error {
	if existing.Path != "" {
		unused, err := m.shouldCleanupRepo(existing.Repo, id)
		if err != nil {
			return fmt.Errorf("failed to check repo cleanup: %w", err)
		}
		if !unused || (existing.Repo == wanted.Repo && wanted.Path != "") {
			return nil
		}
	}
	repoPath := m.repositoryPath(id, existing)
	edited, untracked, err := m.gitClient.LocalChanges(repoPath)
	if err != nil {
		return fmt.Errorf("failed to check %s for local changes: %w", repoPath, err)
	}
	if edited || untracked {
		return fmt.Errorf("cannot replace plugin %q: %w: %s", id, ErrLocalChanges, repoPath)
	}
	return nil
}

func (m *Manager) repositoryPath(pluginID string, plugin LockedPlugin) string {
	if plugin.Path != "" {
		return filepath.Join(m.pluginsDir, ".repos", m.getRepoName(plugin.Repo))
	}
	if installedPath, err := m.findInDir(m.pluginsDir, pluginID); err == nil && installedPath != "" {
		return installedPath
	}
	return filepath.Join(m.pluginsDir, pluginID)
}
