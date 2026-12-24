package plugins

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/spf13/afero"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func setupTestManager(t *testing.T) (*Manager, afero.Fs, string) {
	t.Helper()
	fs := afero.NewMemMapFs()
	pluginsDir := "/test-plugins"
	manager := &Manager{
		fs:         fs,
		pluginsDir: pluginsDir,
		lockPath:   "/config/plugins.lock.json",
		gitClient:  &mockGitClient{},
	}
	return manager, fs, pluginsDir
}

func TestInstall(t *testing.T) {
	t.Run("returns error when plugin already installed", func(t *testing.T) {
		manager, fs, pluginsDir := setupTestManager(t)

		plugin := Plugin{ID: "test-plugin", Name: "TestPlugin"}
		pluginPath := filepath.Join(pluginsDir, plugin.ID)
		err := fs.MkdirAll(pluginPath, 0o755)
		require.NoError(t, err)

		err = manager.Install(plugin)
		assert.Error(t, err)
		assert.Contains(t, err.Error(), "already installed")
	})
}

func TestManagerUpdate(t *testing.T) {
	t.Run("returns error when plugin not installed", func(t *testing.T) {
		manager, _, _ := setupTestManager(t)

		err := manager.UpdateByIDOrName("non-existent", nil)
		assert.Error(t, err)
		assert.Contains(t, err.Error(), "not found")
	})
}

func TestUninstall(t *testing.T) {
	t.Run("uninstalls plugin successfully", func(t *testing.T) {
		manager, fs, pluginsDir := setupTestManager(t)

		plugin := Plugin{ID: "test-plugin", Name: "TestPlugin"}
		pluginPath := filepath.Join(pluginsDir, plugin.ID)
		err := fs.MkdirAll(pluginPath, 0o755)
		require.NoError(t, err)

		err = manager.UninstallByIDOrName(plugin.ID, nil)
		assert.NoError(t, err)

		exists, _ := afero.DirExists(fs, pluginPath)
		assert.False(t, exists)
	})

	t.Run("returns error when plugin not installed", func(t *testing.T) {
		manager, _, _ := setupTestManager(t)

		err := manager.UninstallByIDOrName("non-existent", nil)
		assert.Error(t, err)
		assert.Contains(t, err.Error(), "not found")
	})
}

func TestListInstalled(t *testing.T) {
	t.Run("ignores files and .repos directory", func(t *testing.T) {
		manager, fs, pluginsDir := setupTestManager(t)

		err := fs.MkdirAll(pluginsDir, 0o755)
		require.NoError(t, err)
		err = fs.MkdirAll(filepath.Join(pluginsDir, "Plugin1"), 0o755)
		require.NoError(t, err)
		err = afero.WriteFile(fs, filepath.Join(pluginsDir, "Plugin1", "plugin.json"), []byte(`{"id":"Plugin1"}`), 0o644)
		require.NoError(t, err)
		err = fs.MkdirAll(filepath.Join(pluginsDir, ".repos"), 0o755)
		require.NoError(t, err)
		err = afero.WriteFile(fs, filepath.Join(pluginsDir, "README.md"), []byte("test"), 0o644)
		require.NoError(t, err)

		installed, err := manager.ListInstalled()
		assert.NoError(t, err)
		assert.Len(t, installed, 1)
		assert.Equal(t, "Plugin1", installed[0])
	})
}

func TestInstallUpdatesLockfile(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	plugin := Plugin{ID: "test-plugin", Name: "Test Plugin", Repo: "https://github.com/test/plugin.git"}
	manager.gitClient = &mockGitClient{
		manifest: `{"id":"test-plugin"}`,
		cloneFunc: func(path, _ string) error {
			require.NoError(t, fs.MkdirAll(path, 0o755))
			return afero.WriteFile(fs, filepath.Join(path, "plugin.json"), []byte(`{"id":"test-plugin"}`), 0o644)
		},
		revisionFunc: func(string) (string, error) { return testCommit, nil },
	}

	require.NoError(t, manager.Install(plugin))
	lock, err := manager.lockStore().Load()
	require.NoError(t, err)
	assert.Equal(t, LockedPlugin{Repo: plugin.Repo, Commit: testCommit}, lock.Plugins[plugin.ID])
	exists, err := afero.Exists(fs, filepath.Join(pluginsDir, plugin.ID))
	require.NoError(t, err)
	assert.True(t, exists)
}

func TestUpdateRefreshesLockedCommit(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	plugin := Plugin{ID: "test-plugin", Name: "Test Plugin", Repo: "https://github.com/test/plugin.git"}
	pluginPath := filepath.Join(pluginsDir, plugin.ID)
	require.NoError(t, fs.MkdirAll(pluginPath, 0o755))
	require.NoError(t, afero.WriteFile(fs, filepath.Join(pluginPath, "plugin.json"), []byte(`{"id":"test-plugin"}`), 0o644))
	require.NoError(t, manager.lockStore().Write(PluginLockfile{
		LockfileVersion: 1,
		Plugins: map[string]LockedPlugin{
			plugin.ID: {Repo: plugin.Repo, Commit: testCommit},
		},
	}))
	newCommit := "1123456789abcdef0123456789abcdef01234567"
	manager.gitClient = &mockGitClient{
		manifest:     `{"id":"test-plugin"}`,
		revisionFunc: func(string) (string, error) { return newCommit, nil },
	}

	require.NoError(t, manager.UpdateByIDOrName(plugin.ID, nil))
	lock, err := manager.lockStore().Load()
	require.NoError(t, err)
	assert.Equal(t, newCommit, lock.Plugins[plugin.ID].Commit)
}

func TestUpdateResolvesRenamedPluginDirectory(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	plugin := Plugin{ID: "test-plugin", Name: "Test Plugin", Repo: "https://github.com/test/plugin.git"}
	pluginPath := filepath.Join(pluginsDir, "renamed-dir")
	require.NoError(t, fs.MkdirAll(pluginPath, 0o755))
	require.NoError(t, afero.WriteFile(fs, filepath.Join(pluginPath, "plugin.json"), []byte(`{"id":"test-plugin"}`), 0o644))
	require.NoError(t, manager.lockStore().Write(PluginLockfile{
		LockfileVersion: 1,
		Plugins: map[string]LockedPlugin{
			plugin.ID: {Repo: plugin.Repo, Commit: testCommit},
		},
	}))
	var fetchedPath string
	manager.gitClient = &mockGitClient{
		manifest: `{"id":"test-plugin"}`,
		fetchFunc: func(path string) (string, error) {
			fetchedPath = path
			return testCommit, nil
		},
		cloneFunc: func(path, _ string) error {
			t.Fatalf("unexpected clone to %s", path)
			return nil
		},
		revisionFunc: func(string) (string, error) { return testCommit, nil },
	}

	require.NoError(t, manager.UpdateByIDOrName(plugin.ID, nil))
	assert.Equal(t, pluginPath, fetchedPath)
}

func TestUninstallRemovesLockedPlugin(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	plugin := Plugin{ID: "test-plugin", Name: "Test Plugin", Repo: "https://github.com/test/plugin.git"}
	pluginPath := filepath.Join(pluginsDir, plugin.ID)
	require.NoError(t, fs.MkdirAll(pluginPath, 0o755))
	require.NoError(t, afero.WriteFile(fs, filepath.Join(pluginPath, "plugin.json"), []byte(`{"id":"test-plugin"}`), 0o644))
	require.NoError(t, manager.lockStore().Write(PluginLockfile{
		LockfileVersion: 1,
		Plugins: map[string]LockedPlugin{
			plugin.ID: {Repo: plugin.Repo, Commit: testCommit},
		},
	}))

	require.NoError(t, manager.UninstallByIDOrName(plugin.ID, nil))
	lock, err := manager.lockStore().Load()
	require.NoError(t, err)
	assert.NotContains(t, lock.Plugins, plugin.ID)
}

func TestRestoreFromLockfileInstallsExactCommit(t *testing.T) {
	manager, fs, _ := setupTestManager(t)
	wantedCommit := "2123456789abcdef0123456789abcdef01234567"
	incoming := PluginLockfile{
		LockfileVersion: 1,
		Plugins: map[string]LockedPlugin{
			"restored": {Repo: "https://github.com/test/restored.git", Commit: wantedCommit},
		},
	}
	require.NoError(t, NewLockStore(fs, "/incoming.lock.json").Write(incoming))
	currentCommit := testCommit
	manager.gitClient = &mockGitClient{
		manifest: `{"id":"restored"}`,
		cloneFunc: func(path, _ string) error {
			require.NoError(t, fs.MkdirAll(path, 0o755))
			return afero.WriteFile(fs, filepath.Join(path, "plugin.json"), []byte(`{"id":"restored"}`), 0o644)
		},
		revisionFunc: func(string) (string, error) { return currentCommit, nil },
		checkoutFunc: func(_ string, revision string) error {
			currentCommit = revision
			return nil
		},
	}

	require.NoError(t, manager.RestoreFromLockfile("/incoming.lock.json", false))
	lock, err := manager.lockStore().Load()
	require.NoError(t, err)
	assert.Equal(t, wantedCommit, lock.Plugins["restored"].Commit)
}

func TestSnapshotLockfileMigratesLegacyMonorepoMetadata(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	pluginPath := filepath.Join(pluginsDir, "legacy")
	repoPath := filepath.Join(pluginsDir, ".repos", "legacy-repo")
	require.NoError(t, fs.MkdirAll(pluginPath, 0o755))
	require.NoError(t, fs.MkdirAll(repoPath, 0o755))
	require.NoError(t, afero.WriteFile(fs, filepath.Join(pluginPath, "plugin.json"), []byte(`{"id":"legacy"}`), 0o644))
	require.NoError(t, afero.WriteFile(fs, pluginPath+".meta", []byte("repo=https://github.com/test/suite.git\npath=plugins/legacy\nrepodir=legacy-repo"), 0o644))
	manager.gitClient = &mockGitClient{
		revisionFunc: func(path string) (string, error) {
			assert.Equal(t, repoPath, path)
			return testCommit, nil
		},
	}

	lock, warnings, err := manager.SnapshotLockfile()
	require.NoError(t, err)
	assert.Empty(t, warnings)
	assert.Equal(t, LockedPlugin{
		Repo:   "https://github.com/test/suite.git",
		Path:   "plugins/legacy",
		Commit: testCommit,
	}, lock.Plugins["legacy"])
}

func TestRecordInstalledPluginUpdatesSharedRepositoryCommit(t *testing.T) {
	manager, _, _ := setupTestManager(t)
	repo := "https://github.com/test/suite.git"
	require.NoError(t, manager.lockStore().Write(PluginLockfile{
		LockfileVersion: 1,
		Plugins: map[string]LockedPlugin{
			"one": {Repo: repo, Path: "plugins/one", Commit: testCommit},
			"two": {Repo: repo, Path: "plugins/two", Commit: testCommit},
		},
	}))
	newCommit := "3123456789abcdef0123456789abcdef01234567"
	manager.gitClient = &mockGitClient{
		revisionFunc: func(string) (string, error) { return newCommit, nil },
	}

	require.NoError(t, manager.recordInstalledPlugin(Plugin{ID: "one", Repo: repo, Path: "plugins/one"}, "/repo"))
	lock, err := manager.lockStore().Load()
	require.NoError(t, err)
	assert.Equal(t, newCommit, lock.Plugins["one"].Commit)
	assert.Equal(t, newCommit, lock.Plugins["two"].Commit)
}

func TestRestoreFromLockfilePrunesManagedPlugins(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	pluginPath := filepath.Join(pluginsDir, "old")
	require.NoError(t, fs.MkdirAll(pluginPath, 0o755))
	require.NoError(t, afero.WriteFile(fs, filepath.Join(pluginPath, "plugin.json"), []byte(`{"id":"old","name":"Old"}`), 0o644))
	require.NoError(t, manager.lockStore().Write(PluginLockfile{
		LockfileVersion: 1,
		Plugins: map[string]LockedPlugin{
			"old": {Repo: "https://github.com/test/old.git", Commit: testCommit},
		},
	}))
	require.NoError(t, NewLockStore(fs, "/empty.lock.json").Write(NewPluginLockfile()))

	require.NoError(t, manager.RestoreFromLockfile("/empty.lock.json", true))
	exists, err := afero.Exists(fs, pluginPath)
	require.NoError(t, err)
	assert.False(t, exists)
	lock, err := manager.lockStore().Load()
	require.NoError(t, err)
	assert.Empty(t, lock.Plugins)
}

func TestRestoreMissingLockfileDoesNotPrune(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	pluginPath := filepath.Join(pluginsDir, "kept")
	require.NoError(t, fs.MkdirAll(pluginPath, 0o755))
	require.NoError(t, afero.WriteFile(fs, filepath.Join(pluginPath, "plugin.json"), []byte(`{"id":"kept"}`), 0o644))
	require.NoError(t, manager.lockStore().Write(PluginLockfile{
		LockfileVersion: 1,
		Plugins: map[string]LockedPlugin{
			"kept": {Repo: "https://github.com/test/kept.git", Commit: testCommit},
		},
	}))

	err := manager.RestoreFromLockfile("/missing.lock.json", true)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	exists, statErr := afero.Exists(fs, pluginPath)
	require.NoError(t, statErr)
	assert.True(t, exists)
}

func TestRestoreFailedRevisionRemovesPartialInstall(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	incoming := PluginLockfile{
		LockfileVersion: 1,
		Plugins: map[string]LockedPlugin{
			"broken": {Repo: "https://github.com/test/broken.git", Commit: testCommit},
		},
	}
	require.NoError(t, NewLockStore(fs, "/incoming.lock.json").Write(incoming))
	manager.gitClient = &mockGitClient{
		manifest: `{"id":"broken"}`,
		cloneFunc: func(path, _ string) error {
			require.NoError(t, fs.MkdirAll(path, 0o755))
			return afero.WriteFile(fs, filepath.Join(path, "plugin.json"), []byte(`{"id":"broken"}`), 0o644)
		},
		revisionFunc: func(string) (string, error) { return testCommit, nil },
		checkoutFunc: func(string, string) error {
			return errors.New("revision unavailable")
		},
	}

	err := manager.RestoreFromLockfile("/incoming.lock.json", false)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "revision unavailable")
	exists, statErr := afero.Exists(fs, filepath.Join(pluginsDir, "broken"))
	require.NoError(t, statErr)
	assert.False(t, exists)
	lock, loadErr := manager.lockStore().Load()
	require.NoError(t, loadErr)
	assert.NotContains(t, lock.Plugins, "broken")
}

const forgeRepo = "https://github.com/test/duxForge.git"

var forge = Plugin{ID: "duxForge", Name: "Dux Forge", Capabilities: []string{"dux-edit"}, Repo: forgeRepo}

// setupEditor adds a Dux Edit folder and a git client whose clones carry the repository's name as id.
func setupEditor(t *testing.T) (*Manager, *Manager, afero.Fs) {
	t.Helper()
	manager, fs, _ := setupTestManager(t)
	git := &mockGitClient{
		fs: fs,
		cloneFunc: func(path, url string) error {
			writeManifest(t, fs, path, `{"id":"`+strings.TrimSuffix(filepath.Base(url), ".git")+`"}`)
			return nil
		},
		revisionFunc: func(string) (string, error) { return testCommit, nil },
	}
	manager.gitClient = git
	editor := &Manager{fs: fs, pluginsDir: "/test-edit-plugins", lockPath: "/config/edit.lock.json", systemDir: "/test-edit-system", gitClient: git, app: &App{ID: "dux-edit"}}
	manager.apps = []*Manager{editor}
	return manager, editor, fs
}

func writeManifest(t *testing.T, fs afero.Fs, dir, manifest string) string {
	t.Helper()
	require.NoError(t, fs.MkdirAll(dir, 0o755))
	path := filepath.Join(dir, "plugin.json")
	require.NoError(t, afero.WriteFile(fs, path, []byte(manifest), 0o644))
	return path
}

func requireExists(t *testing.T, fs afero.Fs, path string, want bool) {
	t.Helper()
	exists, err := afero.Exists(fs, path)
	require.NoError(t, err)
	require.Equal(t, want, exists, path)
}

func TestDuxEditPluginInstallsIntoEditorDir(t *testing.T) {
	manager, editor, fs := setupEditor(t)

	require.NoError(t, manager.Install(forge))

	requireExists(t, fs, filepath.Join(editor.pluginsDir, "duxForge", "plugin.json"), true)
	requireExists(t, fs, filepath.Join(manager.pluginsDir, "duxForge"), false)
	installed, err := manager.IsInstalled(forge)
	require.NoError(t, err)
	assert.True(t, installed)
	ids, err := manager.ListInstalled()
	require.NoError(t, err)
	assert.Equal(t, []string{"duxForge"}, ids)

	require.NoError(t, manager.UninstallByIDOrName("duxForge", nil))
	requireExists(t, fs, filepath.Join(editor.pluginsDir, "duxForge"), false)
}

func TestRestorePruneLeavesEditorPluginsAlone(t *testing.T) {
	manager, editor, fs := setupEditor(t)
	shared := Plugin{ID: "shared", Capabilities: []string{"dux-edit"}, Repo: "https://github.com/test/shared.git"}
	require.NoError(t, manager.Install(shared))
	shellPath := filepath.Join(manager.pluginsDir, "shared")
	writeManifest(t, fs, shellPath, `{"id":"shared"}`)
	require.NoError(t, manager.lockStore().Write(PluginLockfile{
		LockfileVersion: 1,
		Plugins: map[string]LockedPlugin{
			"shared": {Repo: "https://github.com/test/shared.git", Commit: testCommit},
		},
	}))
	require.NoError(t, NewLockStore(fs, "/empty.lock.json").Write(NewPluginLockfile()))

	require.NoError(t, manager.RestoreFromLockfile("/empty.lock.json", true))

	requireExists(t, fs, shellPath, false)
	requireExists(t, fs, filepath.Join(editor.pluginsDir, "shared", "plugin.json"), true)
	lock, err := editor.lockStore().Load()
	require.NoError(t, err)
	assert.Contains(t, lock.Plugins, "shared")
}

func TestHandInstalledEditorPluginIsLeftAlone(t *testing.T) {
	manager, editor, fs := setupEditor(t)
	manager.gitClient.(*mockGitClient).hasUpdatesFunc = func(string) (bool, string, string, error) {
		return true, testCommit, testCommit, nil
	}
	manifest := writeManifest(t, fs, filepath.Join(editor.pluginsDir, "duxForge"), `{"id":"duxForge"}`)
	listed := []Plugin{forge}

	require.ErrorIs(t, manager.UpdateByIDOrName("duxForge", listed), ErrNotManaged)
	require.ErrorIs(t, manager.UninstallByIDOrName("duxForge", listed), ErrNotManaged)
	hasUpdates, _, err := manager.HasUpdates("duxForge", listed)
	require.NoError(t, err)
	assert.False(t, hasUpdates)

	requireExists(t, fs, manifest, true)
	requireExists(t, fs, editor.lockPath, false)
}

func TestReplacedEditorPluginIsLeftAlone(t *testing.T) {
	// Each replacement returns the id the folder then answers to.
	for name, replace := range map[string]func(*Manager, afero.Fs, string) string{
		"another manifest id": func(_ *Manager, fs afero.Fs, path string) string {
			writeManifest(t, fs, path, `{"id":"mine"}`)
			return "mine"
		},
		"another app's lock": func(editor *Manager, _ afero.Fs, _ string) string {
			lock, err := editor.lockStore().Load()
			require.NoError(t, err)
			lock.App = "dux-files"
			require.NoError(t, editor.lockStore().Write(lock))
			return "duxForge"
		},
	} {
		t.Run(name, func(t *testing.T) {
			manager, editor, fs := setupEditor(t)
			require.NoError(t, manager.Install(forge))
			path := filepath.Join(editor.pluginsDir, "duxForge")

			id := replace(editor, fs, path)

			require.ErrorIs(t, manager.UninstallByIDOrName(id, []Plugin{forge}), ErrNotManaged)
			require.ErrorIs(t, manager.UpdateByIDOrName(id, []Plugin{forge}), ErrNotManaged)
			requireExists(t, fs, filepath.Join(path, "plugin.json"), true)
		})
	}
}

func TestEditorMonorepoPluginKeepsNoSidecar(t *testing.T) {
	dir := t.TempDir()
	fs := afero.NewOsFs()
	git := &mockGitClient{
		fs:        fs,
		fetchFunc: func(string) (string, error) { return "", os.ErrNotExist },
		cloneFunc: func(path, _ string) error {
			require.NoError(t, os.MkdirAll(filepath.Join(path, "forge"), 0o755))
			return os.WriteFile(filepath.Join(path, "forge", "plugin.json"), []byte(`{"id":"duxForge"}`), 0o644)
		},
		revisionFunc: func(string) (string, error) { return testCommit, nil },
	}
	editor := &Manager{fs: fs, pluginsDir: filepath.Join(dir, "edit"), lockPath: filepath.Join(dir, "edit.lock.json"), gitClient: git, app: &App{ID: "dux-edit"}}
	manager := &Manager{fs: fs, pluginsDir: filepath.Join(dir, "shell"), lockPath: filepath.Join(dir, "shell.lock.json"), systemDir: filepath.Join(dir, "system"), gitClient: git, apps: []*Manager{editor}}
	plugin := forge
	plugin.Path = "forge"

	require.NoError(t, manager.Install(plugin))
	requireExists(t, fs, filepath.Join(editor.pluginsDir, "duxForge", "plugin.json"), true)
	requireExists(t, fs, filepath.Join(editor.pluginsDir, "duxForge.meta"), false)

	require.NoError(t, manager.UninstallByIDOrName("duxForge", nil))
	requireExists(t, fs, filepath.Join(editor.pluginsDir, "duxForge"), false)
}

func TestEditorPluginUnderAnotherManifestIDIsNotInstalled(t *testing.T) {
	manager, editor, fs := setupEditor(t)
	manager.gitClient.(*mockGitClient).cloneFunc = func(path, _ string) error {
		writeManifest(t, fs, path, `{"id":"other"}`)
		return nil
	}

	require.Error(t, manager.Install(forge))

	requireExists(t, fs, filepath.Join(editor.pluginsDir, "duxForge"), false)
}

func TestPluginGoesToItsOwnApp(t *testing.T) {
	manager, editor, fs := setupEditor(t)
	files := &Manager{fs: fs, pluginsDir: "/test-files-plugins", lockPath: "/config/files.lock.json", gitClient: manager.gitClient, app: &App{ID: "dux-files"}}
	manager.apps = append(manager.apps, files)
	plugin := Plugin{ID: "tagger", Name: "Tagger", Capabilities: []string{"dux-files"}, Repo: "https://github.com/test/tagger.git"}

	require.NoError(t, manager.Install(plugin))

	requireExists(t, fs, filepath.Join(files.pluginsDir, "tagger", "plugin.json"), true)
	requireExists(t, fs, editor.pluginsDir, false)

	require.NoError(t, manager.UninstallByIDOrName("tagger", nil))
	requireExists(t, fs, filepath.Join(files.pluginsDir, "tagger"), false)
}

func TestUninstallPrefersAnIDOverAFolderOrDisplayName(t *testing.T) {
	manager, editor, fs := setupEditor(t)
	shellManifest := writeManifest(t, fs, filepath.Join(manager.pluginsDir, "handMade"), `{"id":"other","name":"handMade"}`)
	require.NoError(t, manager.Install(Plugin{ID: "handMade", Capabilities: []string{"dux-edit"}, Repo: "https://github.com/test/handMade.git"}))
	listed := []Plugin{{ID: "other", Name: "handMade"}}

	require.NoError(t, manager.UninstallByIDOrName("handMade", listed))

	requireExists(t, fs, shellManifest, true)
	requireExists(t, fs, filepath.Join(editor.pluginsDir, "handMade"), false)
}

func TestWriteByANameTwoPluginsShareIsRefused(t *testing.T) {
	manager, editor, fs := setupEditor(t)
	shell := writeManifest(t, fs, filepath.Join(manager.pluginsDir, "one"), `{"id":"one","name":"Manual"}`)
	other := writeManifest(t, fs, filepath.Join(editor.pluginsDir, "two"), `{"id":"two","name":"Manual"}`)

	require.ErrorContains(t, manager.UninstallByIDOrName("Manual", nil), "more than one")

	requireExists(t, fs, shell, true)
	requireExists(t, fs, other, true)
}

func TestWriteByARegistryNameTwoPluginsShareIsRefused(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	one := writeManifest(t, fs, filepath.Join(pluginsDir, "one"), `{"id":"one","name":"Old One"}`)
	two := writeManifest(t, fs, filepath.Join(pluginsDir, "two"), `{"id":"two","name":"Old Two"}`)
	listed := []Plugin{{ID: "one", Name: "Shared Name"}, {ID: "two", Name: "Shared Name"}}

	require.ErrorContains(t, manager.UninstallByIDOrName("Shared Name", listed), "more than one")

	requireExists(t, fs, one, true)
	requireExists(t, fs, two, true)
}

func TestInstallRefusesAnIDTheFolderUsesItself(t *testing.T) {
	manager, _, fs := setupEditor(t)

	require.Error(t, manager.Install(Plugin{ID: "tagger.meta", Capabilities: []string{"dux-edit"}, Repo: "https://github.com/test/tagger.meta.git"}))

	requireExists(t, fs, "/test-edit-plugins/tagger.meta", false)
}

func TestUninstallByANameWithASlash(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	path := filepath.Join(pluginsDir, "ioMonitor")
	writeManifest(t, fs, path, `{"id":"ioMonitor","name":"I/O Monitor"}`)

	require.NoError(t, manager.UninstallByIDOrName("I/O Monitor", nil))

	requireExists(t, fs, path, false)
}

func TestUninstallOfAnEmptyNameMatchesNothing(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	bare := filepath.Join(pluginsDir, "bare")
	require.NoError(t, fs.MkdirAll(bare, 0o755))

	require.Error(t, manager.UninstallByIDOrName("", nil))

	requireExists(t, fs, bare, true)
}

func TestUpdateCheckByNameUsesTheLockedRepository(t *testing.T) {
	manager, fs, pluginsDir := setupTestManager(t)
	repo := "https://github.com/test/suite.git"
	writeManifest(t, fs, filepath.Join(pluginsDir, "mono"), `{"id":"mono","name":"Mono Name"}`)
	require.NoError(t, manager.lockStore().Write(PluginLockfile{
		LockfileVersion: 1,
		Plugins:         map[string]LockedPlugin{"mono": {Repo: repo, Path: "plugins/mono", Commit: testCommit}},
	}))
	var checked string
	manager.gitClient = &mockGitClient{hasUpdatesFunc: func(path string) (bool, string, string, error) {
		checked = path
		return false, "", "", nil
	}}

	_, _, err := manager.HasUpdates("Mono Name", nil)

	require.NoError(t, err)
	assert.Equal(t, filepath.Join(pluginsDir, ".repos", manager.getRepoName(repo)), checked)
}

func TestWriteToAnIDInTwoAppsIsRefused(t *testing.T) {
	manager, editor, fs := setupEditor(t)
	require.NoError(t, manager.Install(Plugin{ID: "shared", Capabilities: []string{"dux-edit"}, Repo: "https://github.com/test/shared.git"}))
	shell := writeManifest(t, fs, filepath.Join(manager.pluginsDir, "shared"), `{"id":"shared"}`)

	require.ErrorContains(t, manager.UninstallByIDOrName("shared", nil), "more than one")
	require.ErrorContains(t, manager.UpdateByIDOrName("shared", nil), "more than one")

	requireExists(t, fs, shell, true)
	requireExists(t, fs, filepath.Join(editor.pluginsDir, "shared", "plugin.json"), true)
}

func TestHandPlacedNamesakeDoesNotBlockTheShellPlugin(t *testing.T) {
	manager, editor, fs := setupEditor(t)
	shellPath := filepath.Join(manager.pluginsDir, "shared")
	writeManifest(t, fs, shellPath, `{"id":"shared"}`)
	editorManifest := writeManifest(t, fs, filepath.Join(editor.pluginsDir, "shared"), `{"id":"shared"}`)

	require.NoError(t, manager.UninstallByIDOrName("shared", nil))

	requireExists(t, fs, shellPath, false)
	requireExists(t, fs, editorManifest, true)
}

func TestRestoreRejectsAnAppLockfile(t *testing.T) {
	manager, _, fs := setupEditor(t)
	lock := NewPluginLockfile()
	lock.App = "dux-edit"
	lock.Plugins["duxForge"] = LockedPlugin{Repo: forgeRepo, Commit: testCommit}
	require.NoError(t, NewLockStore(fs, "/edit.lock.json").Write(lock))

	require.Error(t, manager.RestoreFromLockfile("/edit.lock.json", false))

	requireExists(t, fs, filepath.Join(manager.pluginsDir, "duxForge"), false)
}
