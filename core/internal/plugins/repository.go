package plugins

import (
	"errors"
	"fmt"
	"io/fs"
	"path/filepath"
	"strings"

	"github.com/spf13/afero"
)

// revisionCheck accepts or refuses a revision of the repository in dir, before anything
// installed is moved to it.
type revisionCheck func(dir, revision string) error

// refreshRepository moves a repository to what its remote has now, or clones it if it is not
// there or cannot be moved. Until check accepts the new revision nothing installed changes.
func (m *Manager) refreshRepository(repoPath, url string, check revisionCheck) error {
	revision, err := m.gitClient.Fetch(repoPath)
	if err != nil {
		return m.cloneRepository(repoPath, url, check)
	}
	if err := check(repoPath, revision); err != nil {
		return err
	}
	if err := m.gitClient.FastForward(repoPath, revision); err != nil {
		return m.cloneRepository(repoPath, url, check)
	}
	return nil
}

func (m *Manager) cloneRepository(repoPath, url string, check revisionCheck) error {
	reposDir := filepath.Join(m.pluginsDir, ".repos")
	if err := m.fs.MkdirAll(reposDir, 0o755); err != nil {
		return fmt.Errorf("failed to create repos directory: %w", err)
	}
	staging, err := afero.TempDir(m.fs, reposDir, ".incoming-")
	if err != nil {
		return fmt.Errorf("failed to create a directory to clone to: %w", err)
	}
	defer m.fs.RemoveAll(staging) //nolint:errcheck

	incoming := filepath.Join(staging, "new")
	if err := m.gitClient.PlainClone(incoming, url); err != nil {
		return fmt.Errorf("failed to clone repository: %w", err)
	}
	revision, err := m.gitClient.CurrentRevision(incoming)
	if err != nil {
		return fmt.Errorf("failed to read cloned revision: %w", err)
	}
	if err := check(incoming, revision); err != nil {
		return err
	}

	previous := filepath.Join(staging, "old")
	if err := m.fs.Rename(repoPath, previous); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return fmt.Errorf("failed to replace repository: %w", err)
	}
	if err := m.fs.Rename(incoming, repoPath); err != nil {
		m.fs.Rename(previous, repoPath) //nolint:errcheck
		return fmt.Errorf("failed to put cloned repository in place: %w", err)
	}
	return nil
}

// idsKept refuses a revision in which a plugin installed from the repository has another id.
// Its settings, its state and what the user allowed it go by the id.
func (m *Manager) idsKept(repoPath string) revisionCheck {
	return func(dir, revision string) error {
		for name, path := range m.pluginsFrom(repoPath) {
			id, err := m.idAt(dir, revision, path)
			if path != "" && errors.Is(err, fs.ErrNotExist) {
				// Dropped from the repository it shared with others.
				continue
			}
			if err != nil {
				return fmt.Errorf("the new version of plugin %q was refused: %w", name, err)
			}
			installed := m.getPluginID(filepath.Join(m.pluginsDir, name))
			if installed == "" {
				installed = name
			}
			if id != installed {
				return fmt.Errorf("the new version of plugin %q was refused: its id is now %q", installed, id)
			}
		}
		return nil
	}
}

// pluginsFrom maps the entries of the plugins directory that come from a repository to their
// path in it. Several plugins can link into one below .repos.
func (m *Manager) pluginsFrom(repoPath string) map[string]string {
	if filepath.Dir(repoPath) != filepath.Join(m.pluginsDir, ".repos") {
		return map[string]string{filepath.Base(repoPath): ""}
	}
	plugins := make(map[string]string)
	if m.app != nil {
		// An app's plugins have no .meta next to them.
		lock, _ := m.ensureLockfile()
		for id, plugin := range lock.Plugins {
			if plugin.Path != "" && m.repositoryPath(id, plugin) == repoPath {
				plugins[id] = plugin.Path
			}
		}
		return plugins
	}
	entries, _ := afero.ReadDir(m.fs, m.pluginsDir)
	for _, entry := range entries {
		name, ok := strings.CutSuffix(entry.Name(), ".meta")
		if !ok {
			continue
		}
		data, err := afero.ReadFile(m.fs, filepath.Join(m.pluginsDir, entry.Name()))
		if err != nil {
			continue
		}
		metadata := parseLegacyPluginMetadata(string(data))
		if metadata["repodir"] == filepath.Base(repoPath) {
			plugins[name] = metadata["path"]
		}
	}
	return plugins
}

// idIsFree refuses a plugin with the id of an installed one, which it would be taken for.
func (m *Manager) idIsFree(dir, revision, path string) error {
	id, err := m.idAt(dir, revision, path)
	if err != nil {
		return err
	}
	taken, err := m.findInstalledPath(id)
	if err != nil {
		return err
	}
	if taken != "" {
		return fmt.Errorf("a plugin with the id %q is already installed in %s", id, taken)
	}
	return nil
}

func (m *Manager) idAt(dir, revision, path string) (string, error) {
	data, err := m.gitClient.ReadFile(dir, revision, filepath.Join(path, "plugin.json"))
	if err != nil {
		return "", fmt.Errorf("failed to read its manifest: %w", err)
	}
	id := manifestID(data)
	if id == "" {
		return "", errors.New("its plugin.json has no id")
	}
	return id, nil
}
