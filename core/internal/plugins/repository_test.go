package plugins

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/go-git/go-git/v6"
	"github.com/go-git/go-git/v6/plumbing/object"
	"github.com/spf13/afero"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// testRemote is a git repository to install plugins from.
type testRemote struct {
	t    *testing.T
	path string
}

func newTestRemote(t *testing.T, files map[string]string) *testRemote {
	t.Helper()
	t.Setenv("GIT_CONFIG_GLOBAL", "")
	t.Setenv("GIT_CONFIG_SYSTEM", "")
	r := &testRemote{t: t, path: t.TempDir()}
	_, err := git.PlainInit(r.path, false)
	require.NoError(t, err)
	r.commit(files)
	return r
}

// commit writes files and removes the ones without content. "->target" makes a link.
func (r *testRemote) commit(files map[string]string) {
	r.t.Helper()
	repo, err := git.PlainOpen(r.path)
	require.NoError(r.t, err)
	worktree, err := repo.Worktree()
	require.NoError(r.t, err)
	for name, content := range files {
		path := filepath.Join(r.path, name)
		require.NoError(r.t, os.RemoveAll(path))
		require.NoError(r.t, os.MkdirAll(filepath.Dir(path), 0o755))
		target, link := strings.CutPrefix(content, "->")
		switch {
		case content == "":
		case link:
			require.NoError(r.t, os.Symlink(target, path))
		default:
			require.NoError(r.t, os.WriteFile(path, []byte(content), 0o644))
		}
	}
	require.NoError(r.t, worktree.AddWithOptions(&git.AddOptions{All: true}))
	_, err = worktree.Commit("change", &git.CommitOptions{Author: &object.Signature{Name: "DMS Test", Email: "test@example.com", When: time.Unix(1, 0)}})
	require.NoError(r.t, err)
}

func newRealManager(t *testing.T) *Manager {
	t.Helper()
	dir := t.TempDir()
	return &Manager{
		fs:         afero.NewOsFs(),
		pluginsDir: filepath.Join(dir, "plugins"),
		systemDir:  filepath.Join(dir, "system"),
		lockPath:   filepath.Join(dir, "plugins.lock.json"),
		gitClient:  &realGitClient{},
	}
}

func (m *Manager) testFile(t *testing.T, name string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(m.pluginsDir, name))
	require.NoError(t, err)
	return string(data)
}

func requireAbsent(t *testing.T, path string) {
	t.Helper()
	_, err := os.Lstat(path)
	require.ErrorIs(t, err, os.ErrNotExist)
}

func TestUpdateRejectsChangedID(t *testing.T) {
	for name, manifest := range map[string]string{
		"another id":     `{"id":"victim"}`,
		"other key case": `{"id":"victim","ID":"weather"}`,
		"no manifest":    "",
		"link":           "->other.json",
	} {
		t.Run(name, func(t *testing.T) {
			remote := newTestRemote(t, map[string]string{"plugin.json": `{"id":"weather"}`, "main.qml": "one", "other.json": `{"id":"weather"}`})
			manager := newRealManager(t)
			plugin := Plugin{ID: "weather", Name: "Weather", Repo: remote.path}
			require.NoError(t, manager.Install(plugin))
			locked, err := manager.lockStore().Load()
			require.NoError(t, err)
			require.Contains(t, locked.Plugins, "weather")

			remote.commit(map[string]string{"plugin.json": manifest, "main.qml": "two"})
			// Without a lock entry the update goes by the directory alone.
			for _, lock := range []PluginLockfile{locked, NewPluginLockfile()} {
				require.NoError(t, manager.lockStore().Write(lock))
				assert.ErrorContains(t, manager.UpdateByIDOrName("weather", nil), `new version of plugin "weather" was refused`)
				assert.Equal(t, `{"id":"weather"}`, manager.testFile(t, "weather/plugin.json"))
				assert.Equal(t, "one", manager.testFile(t, "weather/main.qml"))
				after, err := manager.lockStore().Load()
				require.NoError(t, err)
				assert.Equal(t, lock.Plugins, after.Plugins)
			}
		})
	}
}

func TestUpdateKeepsUntrackedFiles(t *testing.T) {
	remote := newTestRemote(t, map[string]string{"plugin.json": `{"id":"weather"}`, "main.qml": "one"})
	manager := newRealManager(t)
	plugin := Plugin{ID: "weather", Name: "Weather", Repo: remote.path}
	require.NoError(t, manager.Install(plugin))
	require.NoError(t, os.WriteFile(filepath.Join(manager.pluginsDir, "weather", "notes"), []byte("mine"), 0o644))

	remote.commit(map[string]string{"main.qml": "two"})
	require.NoError(t, manager.UpdateByIDOrName(plugin.ID, []Plugin{plugin}))
	assert.Equal(t, "two", manager.testFile(t, "weather/main.qml"))
	assert.Equal(t, "mine", manager.testFile(t, "weather/notes"))
}

func TestFailedClonePreservesInstall(t *testing.T) {
	remote := newTestRemote(t, map[string]string{"plugin.json": `{"id":"weather"}`, "main.qml": "one"})
	manager := newRealManager(t)
	plugin := Plugin{ID: "weather", Name: "Weather", Repo: remote.path}
	require.NoError(t, manager.Install(plugin))
	// A local change makes the update clone again.
	local := filepath.Join(manager.pluginsDir, "weather", "main.qml")
	require.NoError(t, os.WriteFile(local, []byte("local"), 0o644))

	away := filepath.Join(t.TempDir(), "away")
	require.NoError(t, os.Rename(remote.path, away))
	require.Error(t, manager.UpdateByIDOrName(plugin.ID, []Plugin{plugin}))
	assert.Equal(t, "local", manager.testFile(t, "weather/main.qml"))
	require.NoError(t, os.Rename(away, remote.path))

	remote.commit(map[string]string{"main.qml": "two"})
	require.NoError(t, manager.UpdateByIDOrName(plugin.ID, []Plugin{plugin}))
	assert.Equal(t, "two", manager.testFile(t, "weather/main.qml"))
	entries, err := os.ReadDir(filepath.Join(manager.pluginsDir, ".repos"))
	require.NoError(t, err)
	assert.Empty(t, entries)
}

func TestSharedRepositoryChecksEveryPlugin(t *testing.T) {
	remote := newTestRemote(t, map[string]string{
		"a/plugin.json": `{"id":"a"}`, "a/main.qml": "one",
		"b/plugin.json": `{"id":"b"}`,
		"c/plugin.json": `{"id":"c"}`,
	})
	manager := newRealManager(t)
	a := Plugin{ID: "a", Name: "A", Repo: remote.path, Path: "a"}
	require.NoError(t, manager.Install(a))
	require.NoError(t, manager.Install(Plugin{ID: "b", Name: "B", Repo: remote.path, Path: "b"}))

	for _, changed := range []map[string]string{
		{"b/plugin.json": `{"id":"victim"}`},
		{"b": "->a"},
	} {
		// go-git does not add a link in place of a directory it still tracks.
		remote.commit(map[string]string{"b": "", "a/main.qml": "two"})
		remote.commit(changed)
		assert.ErrorContains(t, manager.UpdateByIDOrName(a.ID, []Plugin{a}), `new version of plugin "b" was refused`)
		assert.ErrorContains(t, manager.Install(Plugin{ID: "c", Name: "C", Repo: remote.path, Path: "c"}), `new version of plugin "b" was refused`)
		assert.Equal(t, "one", manager.testFile(t, "a/main.qml"))
		assert.Equal(t, `{"id":"b"}`, manager.testFile(t, "b/plugin.json"))
		requireAbsent(t, filepath.Join(manager.pluginsDir, "c"))
	}

	// A plugin that left the repository does not block the others, and cannot come back as another.
	remote.commit(map[string]string{"b": "", "a/main.qml": "three"})
	require.NoError(t, manager.UpdateByIDOrName(a.ID, []Plugin{a}))
	assert.Equal(t, "three", manager.testFile(t, "a/main.qml"))
	remote.commit(map[string]string{"b/plugin.json": `{"id":"victim"}`})
	assert.Error(t, manager.UpdateByIDOrName(a.ID, []Plugin{a}))
	requireAbsent(t, filepath.Join(manager.pluginsDir, "b", "plugin.json"))
}

func TestSharedAppRepositoryChecksEveryPlugin(t *testing.T) {
	remote := newTestRemote(t, map[string]string{
		"a/plugin.json": `{"id":"a"}`, "a/main.qml": "one",
		"b/plugin.json": `{"id":"b"}`,
	})
	manager := newRealManager(t)
	manager.app = &App{ID: "dux-edit"}
	a := Plugin{ID: "a", Name: "A", Repo: remote.path, Path: "a"}
	require.NoError(t, manager.Install(a))
	require.NoError(t, manager.Install(Plugin{ID: "b", Name: "B", Repo: remote.path, Path: "b"}))

	remote.commit(map[string]string{"b/plugin.json": `{"id":"victim"}`, "a/main.qml": "two"})
	assert.ErrorContains(t, manager.UpdateByIDOrName(a.ID, []Plugin{a}), `new version of plugin "b" was refused`)
	assert.Equal(t, "one", manager.testFile(t, "a/main.qml"))
}

func TestInstallRejectsDuplicateID(t *testing.T) {
	remote := newTestRemote(t, map[string]string{"plugin.json": `{"id":"victim"}`, "sub/plugin.json": `{"id":"victim"}`})
	manager := newRealManager(t)
	installed := filepath.Join(manager.pluginsDir, "some-directory")
	require.NoError(t, os.MkdirAll(installed, 0o755))
	require.NoError(t, os.WriteFile(filepath.Join(installed, "plugin.json"), []byte(`{"id":"victim"}`), 0o644))

	for _, path := range []string{"", "sub"} {
		err := manager.Install(Plugin{ID: "impostor", Name: "Impostor", Repo: remote.path, Path: path})
		assert.ErrorContains(t, err, `id "victim" is already installed`)
		requireAbsent(t, filepath.Join(manager.pluginsDir, "impostor"))
	}
}
