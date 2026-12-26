package plugins

import (
	"errors"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/go-git/go-git/v6"
	"github.com/go-git/go-git/v6/plumbing/object"
	"github.com/spf13/afero"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func setupTestManager(t *testing.T) (*Manager, afero.Fs, string) {
	t.Helper()
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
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
		pullFunc:     func(string) error { return nil },
		revisionFunc: func(string) (string, error) { return newCommit, nil },
	}

	require.NoError(t, manager.UpdateByIDOrName(plugin.ID, nil))
	lock, err := manager.lockStore().Load()
	require.NoError(t, err)
	assert.Equal(t, newCommit, lock.Plugins[plugin.ID].Commit)
}

func failingGitClient() *mockGitClient {
	return &mockGitClient{
		pullFunc:  func(string) error { return errors.New("offline") },
		cloneFunc: func(string, string) error { return errors.New("offline") },
	}
}

func TestFailedUpdateKeepsStandalonePlugin(t *testing.T) {
	manager, _, fs := setupEditor(t)
	plugin := Plugin{ID: "alone", Repo: "https://github.com/test/alone.git"}
	require.NoError(t, manager.Install(plugin))
	manager.gitClient = failingGitClient()

	require.ErrorContains(t, manager.UpdateByIDOrName("alone", nil), "offline")

	requireExists(t, fs, filepath.Join(manager.pluginsDir, "alone", "plugin.json"), true)
}

func TestFailedUpdateKeepsSharedRepository(t *testing.T) {
	manager, _, _ := setupTestManager(t)
	fs := afero.NewOsFs()
	manager.fs, manager.pluginsDir, manager.lockPath = fs, t.TempDir(), filepath.Join(t.TempDir(), "plugins.lock.json")
	manager.gitClient = &mockGitClient{cloneFunc: func(path, _ string) error {
		writeManifest(t, fs, filepath.Join(path, "one"), `{"id":"one"}`)
		writeManifest(t, fs, filepath.Join(path, "two"), `{"id":"two"}`)
		return nil
	}}
	for _, id := range []string{"one", "two"} {
		require.NoError(t, manager.Install(Plugin{ID: id, Repo: "https://github.com/test/suite.git", Path: id}))
	}
	manager.gitClient = failingGitClient()

	require.ErrorContains(t, manager.UpdateByIDOrName("one", nil), "offline")

	requireExists(t, fs, filepath.Join(manager.pluginsDir, "one", "plugin.json"), true)
	requireExists(t, fs, filepath.Join(manager.pluginsDir, "two", "plugin.json"), true)
}

func commitFile(t *testing.T, repoPath, content string) {
	t.Helper()
	repo, err := git.PlainOpen(repoPath)
	require.NoError(t, err)
	worktree, err := repo.Worktree()
	require.NoError(t, err)
	require.NoError(t, os.WriteFile(filepath.Join(repoPath, "value.txt"), []byte(content), 0o644))
	require.NoError(t, worktree.AddGlob("."))
	signature := &object.Signature{Name: "DMS Test", Email: "test@example.com", When: time.Unix(1, 0)}
	_, err = worktree.Commit(content, &git.CommitOptions{Author: signature})
	require.NoError(t, err)
}

func setupClonedPlugin(t *testing.T) (manager *Manager, upstream, valuePath string) {
	t.Helper()
	manager, _, _ = setupTestManager(t)
	upstream = t.TempDir()
	_, err := git.PlainInit(upstream, false)
	require.NoError(t, err)
	writeManifest(t, afero.NewOsFs(), upstream, `{"id":"cloned"}`)
	commitFile(t, upstream, "base")
	manager.fs, manager.pluginsDir, manager.lockPath = afero.NewOsFs(), t.TempDir(), filepath.Join(t.TempDir(), "plugins.lock.json")
	manager.gitClient = &realGitClient{}
	require.NoError(t, manager.Install(Plugin{ID: "cloned", Repo: upstream}))
	return manager, upstream, filepath.Join(manager.pluginsDir, "cloned", "value.txt")
}

func stageFile(t *testing.T, path, content string) {
	t.Helper()
	require.NoError(t, os.WriteFile(path, []byte(content), 0o644))
	repo, err := git.PlainOpen(filepath.Dir(path))
	require.NoError(t, err)
	worktree, err := repo.Worktree()
	require.NoError(t, err)
	_, err = worktree.Add(filepath.Base(path))
	require.NoError(t, err)
}

func blockLockfileWrites(t *testing.T, manager *Manager) {
	t.Helper()
	require.NoError(t, os.Mkdir(manager.lockPath+".tmp", 0o755))
}

func requireContent(t *testing.T, path, want string) {
	t.Helper()
	data, err := os.ReadFile(path)
	require.NoError(t, err)
	require.Equal(t, want, string(data))
}

func TestUpdateKeepsTrackedEdit(t *testing.T) {
	manager, upstream, valuePath := setupClonedPlugin(t)
	commitFile(t, upstream, "newer")
	require.NoError(t, os.WriteFile(valuePath, []byte("mine"), 0o644))

	err := manager.UpdateByIDOrName("cloned", nil)

	requireContent(t, valuePath, "mine")
	require.ErrorContains(t, err, "plugin has local changes")
}

func TestForcePushedUpstreamReplacesOnlyACleanPlugin(t *testing.T) {
	manager, upstream, valuePath := setupClonedPlugin(t)
	client := &realGitClient{}
	base, err := client.CurrentRevision(upstream)
	require.NoError(t, err)
	forcePush := func(content string) {
		require.NoError(t, client.CheckoutRevision(upstream, base))
		commitFile(t, upstream, content)
	}
	commitFile(t, upstream, "first")
	require.NoError(t, manager.UpdateByIDOrName("cloned", nil))

	forcePush("second")
	require.NoError(t, manager.UpdateByIDOrName("cloned", nil))
	requireContent(t, valuePath, "second")

	commitFile(t, filepath.Dir(valuePath), "mine")
	forcePush("third")
	err = manager.UpdateByIDOrName("cloned", nil)

	requireContent(t, valuePath, "mine")
	require.ErrorContains(t, err, "plugin has local changes")
}

func TestUpdateKeepsStagedEditOfHandClonedPlugin(t *testing.T) {
	manager, upstream, valuePath := setupClonedPlugin(t)
	require.NoError(t, manager.lockStore().Write(NewPluginLockfile()))
	commitFile(t, upstream, "newer")
	stageFile(t, valuePath, "mine")

	err := manager.UpdateByIDOrName("cloned", nil)

	requireContent(t, valuePath, "mine")
	require.ErrorIs(t, err, ErrLocalChanges)
}

func TestFailedLockfileWriteKeepsTrackedEdit(t *testing.T) {
	manager, _, valuePath := setupClonedPlugin(t)
	require.NoError(t, os.WriteFile(valuePath, []byte("mine"), 0o644))
	blockLockfileWrites(t, manager)

	require.ErrorContains(t, manager.UpdateByIDOrName("cloned", nil), "temporary plugin lockfile")

	requireContent(t, valuePath, "mine")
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
	var pulledPath string
	manager.gitClient = &mockGitClient{
		pullFunc: func(path string) error {
			pulledPath = path
			return nil
		},
		cloneFunc: func(path, _ string) error {
			t.Fatalf("unexpected clone to %s", path)
			return nil
		},
		revisionFunc: func(string) (string, error) { return testCommit, nil },
	}

	require.NoError(t, manager.UpdateByIDOrName(plugin.ID, nil))
	assert.Equal(t, pluginPath, pulledPath)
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

func TestFailedRestoreFromAnotherRepoKeepsPlugin(t *testing.T) {
	manager, _, fs := setupEditor(t)
	require.NoError(t, manager.Install(Plugin{ID: "moved", Repo: "https://github.com/test/old.git"}))
	marker := filepath.Join(manager.pluginsDir, "moved", "old")
	require.NoError(t, afero.WriteFile(fs, marker, nil, 0o644))
	before, err := manager.lockStore().Load()
	require.NoError(t, err)
	incoming := NewPluginLockfile()
	incoming.Plugins["moved"] = LockedPlugin{Repo: "https://github.com/test/new.git", Commit: testCommit}
	require.NoError(t, NewLockStore(fs, "/incoming.lock.json").Write(incoming))
	badRevision := *manager.gitClient.(*mockGitClient)
	badRevision.checkoutFunc = func(string, string) error { return errors.New("offline") }

	for _, client := range []*mockGitClient{failingGitClient(), &badRevision} {
		manager.gitClient = client

		require.ErrorContains(t, manager.RestoreFromLockfile("/incoming.lock.json", false), "offline")

		requireExists(t, fs, marker, true)
		after, err := manager.lockStore().Load()
		require.NoError(t, err)
		require.Equal(t, before, after)
	}
}

func setupUpstream(t *testing.T, ids ...string) (upstream, revision string) {
	t.Helper()
	upstream = t.TempDir()
	_, err := git.PlainInit(upstream, false)
	require.NoError(t, err)
	for _, id := range ids {
		writeManifest(t, afero.NewOsFs(), filepath.Join(upstream, id), `{"id":"`+id+`"}`)
	}
	commitFile(t, upstream, "base")
	return upstream, headOf(t, upstream)
}

func headOf(t *testing.T, repoPath string) string {
	t.Helper()
	revision, err := (&realGitClient{}).CurrentRevision(repoPath)
	require.NoError(t, err)
	return revision
}

func restore(t *testing.T, manager *Manager, wanted map[string]LockedPlugin) error {
	t.Helper()
	lock := NewPluginLockfile()
	lock.Plugins = wanted
	path := filepath.Join(t.TempDir(), "incoming.lock.json")
	require.NoError(t, NewLockStore(manager.fs, path).Write(lock))
	return manager.RestoreFromLockfile(path, false)
}

func TestFailedRestoreOfRenamedPluginKeepsUnrelatedFiles(t *testing.T) {
	manager, upstream, valuePath := setupClonedPlugin(t)
	unrelated := filepath.Dir(valuePath)
	renamed := filepath.Join(manager.pluginsDir, "renamed")
	require.NoError(t, os.Rename(unrelated, renamed))
	require.NoError(t, os.WriteFile(unrelated, []byte("notes"), 0o644))
	require.NoError(t, os.WriteFile(unrelated+".meta", []byte("notes"), 0o644))

	require.Error(t, restore(t, manager, map[string]LockedPlugin{
		"cloned": {Repo: "file://" + upstream, Commit: headOf(t, upstream)},
	}))

	requireContent(t, unrelated, "notes")
	requireContent(t, unrelated+".meta", "notes")
	requireContent(t, filepath.Join(renamed, "value.txt"), "base")
}

func TestRestoreKeepsLocalChanges(t *testing.T) {
	for name, test := range map[string]struct {
		file        string
		otherSource bool
		sameCommit  bool
		want        error
	}{
		"edit at the locked commit":     {file: "value.txt", sameCommit: true},
		"edit at another commit":        {file: "value.txt", want: ErrLocalChanges},
		"edit under another source":     {file: "value.txt", otherSource: true, sameCommit: true, want: ErrLocalChanges},
		"new file under another source": {file: "notes.txt", otherSource: true, sameCommit: true, want: ErrLocalChanges},
	} {
		t.Run(name, func(t *testing.T) {
			manager, upstream, valuePath := setupClonedPlugin(t)
			wanted := LockedPlugin{Repo: upstream, Commit: headOf(t, upstream)}
			if !test.sameCommit {
				commitFile(t, upstream, "newer")
				wanted.Commit = headOf(t, upstream)
			}
			if test.otherSource {
				wanted.Repo = "file://" + upstream
			}
			edited := filepath.Join(filepath.Dir(valuePath), test.file)
			require.NoError(t, os.WriteFile(edited, []byte("mine"), 0o644))

			err := restore(t, manager, map[string]LockedPlugin{"cloned": wanted})

			require.ErrorIs(t, err, test.want)
			requireContent(t, edited, "mine")
		})
	}
}

func TestRestoreIntoSharedRepositoryKeepsEditOfAnotherPlugin(t *testing.T) {
	manager, _, _ := setupClonedPlugin(t)
	suite, base := setupUpstream(t, "cloned", "other")
	commitFile(t, suite, "newer")
	require.NoError(t, manager.Install(Plugin{ID: "other", Repo: suite, Path: "other"}))
	before, err := manager.lockStore().Load()
	require.NoError(t, err)
	edited := filepath.Join(manager.pluginsDir, "other", "plugin.json")
	require.NoError(t, os.WriteFile(edited, []byte(`{"id":"other","name":"Mine"}`), 0o644))

	err = restore(t, manager, map[string]LockedPlugin{"cloned": {Repo: suite, Path: "cloned", Commit: base}})

	require.ErrorIs(t, err, ErrLocalChanges)
	requireContent(t, edited, `{"id":"other","name":"Mine"}`)
	after, err := manager.lockStore().Load()
	require.NoError(t, err)
	require.Equal(t, before, after)
}

func TestFailedRestorePutsSharedRepositoryBack(t *testing.T) {
	for name, breakRestore := range map[string]func(*testing.T, *Manager){
		"missing revision":   func(*testing.T, *Manager) {},
		"read-only lockfile": blockLockfileWrites,
	} {
		t.Run(name, func(t *testing.T) {
			manager, _, _ := setupClonedPlugin(t)
			suite, base := setupUpstream(t, "cloned", "other")
			require.NoError(t, manager.Install(Plugin{ID: "other", Repo: suite, Path: "other"}))
			commitFile(t, suite, "newer")
			breakRestore(t, manager)

			require.Error(t, restore(t, manager, map[string]LockedPlugin{
				"cloned": {Repo: suite, Path: "cloned", Commit: testCommit},
			}))

			lock, err := manager.lockStore().Load()
			require.NoError(t, err)
			require.Equal(t, base, lock.Plugins["other"].Commit)
			require.Equal(t, base, headOf(t, filepath.Join(manager.pluginsDir, ".repos", manager.getRepoName(suite))))
		})
	}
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

const forgeRepo = "https://github.com/test/forge.git"

var forge = Plugin{ID: "duxForge", Name: "Dux Forge", Capabilities: []string{"dux-edit"}, Repo: forgeRepo}

// setupEditor adds a Dux Edit folder and a git client whose clones carry the folder name as id.
func setupEditor(t *testing.T) (*Manager, *Manager, afero.Fs) {
	t.Helper()
	manager, fs, _ := setupTestManager(t)
	git := &mockGitClient{
		cloneFunc: func(path, _ string) error {
			require.NoError(t, fs.MkdirAll(path, 0o755))
			return afero.WriteFile(fs, filepath.Join(path, "plugin.json"), []byte(`{"id":"`+filepath.Base(path)+`"}`), 0o644)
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
	shared := Plugin{ID: "shared", Capabilities: []string{"dux-edit"}, Repo: forgeRepo}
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
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	dir := t.TempDir()
	fs := afero.NewOsFs()
	git := &mockGitClient{
		cloneFunc: func(path, _ string) error {
			require.NoError(t, os.MkdirAll(filepath.Join(path, "forge"), 0o755))
			return os.WriteFile(filepath.Join(path, "forge", "plugin.json"), []byte(`{"id":"duxForge"}`), 0o644)
		},
		revisionFunc: func(string) (string, error) { return testCommit, nil },
	}
	editor := &Manager{fs: fs, pluginsDir: filepath.Join(dir, "edit"), lockPath: filepath.Join(dir, "edit.lock.json"), gitClient: git, app: &App{ID: "dux-edit"}}
	manager := &Manager{fs: fs, pluginsDir: filepath.Join(dir, "shell"), lockPath: filepath.Join(dir, "shell.lock.json"), gitClient: git, apps: []*Manager{editor}}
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
	plugin := Plugin{ID: "tagger", Name: "Tagger", Capabilities: []string{"dux-files"}, Repo: forgeRepo}

	require.NoError(t, manager.Install(plugin))

	requireExists(t, fs, filepath.Join(files.pluginsDir, "tagger", "plugin.json"), true)
	requireExists(t, fs, editor.pluginsDir, false)

	require.NoError(t, manager.UninstallByIDOrName("tagger", nil))
	requireExists(t, fs, filepath.Join(files.pluginsDir, "tagger"), false)
}

func TestUninstallPrefersAnIDOverAFolderOrDisplayName(t *testing.T) {
	manager, editor, fs := setupEditor(t)
	shellManifest := writeManifest(t, fs, filepath.Join(manager.pluginsDir, "handMade"), `{"id":"other","name":"handMade"}`)
	require.NoError(t, manager.Install(Plugin{ID: "handMade", Capabilities: []string{"dux-edit"}, Repo: forgeRepo}))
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

	require.Error(t, manager.Install(Plugin{ID: "tagger.meta", Capabilities: []string{"dux-edit"}, Repo: forgeRepo}))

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
	require.NoError(t, manager.Install(Plugin{ID: "shared", Capabilities: []string{"dux-edit"}, Repo: forgeRepo}))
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
