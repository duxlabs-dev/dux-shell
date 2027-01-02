package plugins

import (
	"encoding/json"
	"errors"
	"net"
	"net/http"
	"net/http/cgi"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/clipolicy"
	"github.com/duxlabs-dev/dux-shell/core/internal/registries"
	"github.com/go-git/go-git/v6"
	"github.com/go-git/go-git/v6/config"
	"github.com/go-git/go-git/v6/plumbing"
	"github.com/go-git/go-git/v6/plumbing/object"
	"github.com/spf13/afero"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/crypto/ssh/agent"
)

const testRegistryURL = "https://example.com/test-registry.git"

type mockGitClient struct {
	cloneFunc      func(path string, url string) error
	pullFunc       func(path string) error
	originFunc     func(path string) (string, error)
	hasUpdatesFunc func(path string) (bool, string, string, error)
	revisionFunc   func(path string) (string, error)
	checkoutFunc   func(path string, revision string) error
}

func (m *mockGitClient) PlainClone(path string, url string) error {
	if m.cloneFunc != nil {
		return m.cloneFunc(path, url)
	}
	return nil
}

func (m *mockGitClient) Pull(path string) error {
	if m.pullFunc != nil {
		return m.pullFunc(path)
	}
	return nil
}

func (m *mockGitClient) OriginURL(path string) (string, error) {
	if m.originFunc != nil {
		return m.originFunc(path)
	}
	return "https://github.com/test/plugin.git", nil
}

func (m *mockGitClient) HasUpdates(path string) (bool, string, string, error) {
	if m.hasUpdatesFunc != nil {
		return m.hasUpdatesFunc(path)
	}
	return false, "", "", nil
}

func (m *mockGitClient) CurrentRevision(path string) (string, error) {
	if m.revisionFunc != nil {
		return m.revisionFunc(path)
	}
	return "0123456789abcdef0123456789abcdef01234567", nil
}

func (m *mockGitClient) CheckoutRevision(path string, revision string) error {
	if m.checkoutFunc != nil {
		return m.checkoutFunc(path, revision)
	}
	return nil
}

func (m *mockGitClient) LocalChanges(string) (bool, bool, error) {
	return false, false, nil
}

func TestRealGitClientRevisionCheckout(t *testing.T) {
	t.Setenv("GIT_CONFIG_GLOBAL", "")
	t.Setenv("GIT_CONFIG_SYSTEM", "")

	repoPath := t.TempDir()
	repo, err := git.PlainInit(repoPath, false)
	require.NoError(t, err)
	worktree, err := repo.Worktree()
	require.NoError(t, err)
	filePath := filepath.Join(repoPath, "value.txt")
	signature := &object.Signature{Name: "DMS Test", Email: "test@example.com", When: time.Unix(1, 0)}

	require.NoError(t, os.WriteFile(filePath, []byte("one"), 0o644))
	_, err = worktree.Add("value.txt")
	require.NoError(t, err)
	first, err := worktree.Commit("first", &git.CommitOptions{Author: signature})
	require.NoError(t, err)

	require.NoError(t, os.WriteFile(filePath, []byte("two"), 0o644))
	_, err = worktree.Add("value.txt")
	require.NoError(t, err)
	second, err := worktree.Commit("second", &git.CommitOptions{Author: signature})
	require.NoError(t, err)

	client := &realGitClient{}
	revision, err := client.CurrentRevision(repoPath)
	require.NoError(t, err)
	assert.Equal(t, second.String(), revision)
	require.NoError(t, client.CheckoutRevision(repoPath, first.String()))

	revision, err = client.CurrentRevision(repoPath)
	require.NoError(t, err)
	assert.Equal(t, first.String(), revision)
	data, err := os.ReadFile(filePath)
	require.NoError(t, err)
	assert.Equal(t, "one", string(data))
}

func setupTestRegistry(t *testing.T) (*Registry, afero.Fs, string) {
	t.Helper()
	fs := afero.NewMemMapFs()
	tmpDir := "/test-cache"
	registry := &Registry{
		fs:         fs,
		cacheDir:   tmpDir,
		registries: []registries.Source{{Name: "test", URL: testRegistryURL}},
		plugins:    []Plugin{},
		git:        &mockGitClient{},
	}
	return registry, fs, tmpDir
}

func createTestPlugin(t *testing.T, fs afero.Fs, dir string, filename string, plugin Plugin) {
	pluginsDir := filepath.Join(dir, "plugins")
	err := fs.MkdirAll(pluginsDir, 0o755)
	require.NoError(t, err)

	data, err := json.Marshal(plugin)
	require.NoError(t, err)

	err = afero.WriteFile(fs, filepath.Join(pluginsDir, filename), data, 0o644)
	require.NoError(t, err)
}

func TestLoadPlugins(t *testing.T) {
	t.Run("loads valid plugin files", func(t *testing.T) {
		registry, fs, tmpDir := setupTestRegistry(t)

		plugin1 := Plugin{
			Name:         "TestPlugin1",
			Capabilities: []string{"dankbar-widget"},
			Category:     "monitoring",
			Repo:         "https://github.com/test/plugin1",
			Author:       "Test Author",
			Description:  "Test plugin 1",
			Compositors:  []string{"niri"},
			Distro:       []string{"any"},
		}

		plugin2 := Plugin{
			Name:         "TestPlugin2",
			Capabilities: []string{"system-tray"},
			Category:     "utilities",
			Repo:         "https://github.com/test/plugin2",
			Author:       "Another Author",
			Description:  "Test plugin 2",
			Dependencies: []string{"dep1", "dep2"},
			Compositors:  []string{"hyprland", "niri"},
			Distro:       []string{"arch"},
			Screenshot:   "https://example.com/screenshot.png",
		}

		createTestPlugin(t, fs, tmpDir, "plugin1.json", plugin1)
		createTestPlugin(t, fs, tmpDir, "plugin2.json", plugin2)

		plugins, err := registry.loadPluginsFrom(tmpDir)
		assert.NoError(t, err)
		assert.Len(t, plugins, 2)

		assert.Equal(t, "TestPlugin1", plugins[0].Name)
		assert.Equal(t, "TestPlugin2", plugins[1].Name)
	})

	t.Run("skips non-json files", func(t *testing.T) {
		registry, fs, tmpDir := setupTestRegistry(t)

		pluginsDir := filepath.Join(tmpDir, "plugins")
		err := fs.MkdirAll(pluginsDir, 0o755)
		require.NoError(t, err)

		err = afero.WriteFile(fs, filepath.Join(pluginsDir, "README.md"), []byte("# Test"), 0o644)
		require.NoError(t, err)

		plugin := Plugin{
			Name:         "ValidPlugin",
			Capabilities: []string{"test"},
			Category:     "test",
			Repo:         "https://github.com/test/test",
			Author:       "Test",
			Description:  "Test",
			Compositors:  []string{"niri"},
			Distro:       []string{"any"},
		}
		createTestPlugin(t, fs, tmpDir, "valid.json", plugin)

		plugins, err := registry.loadPluginsFrom(tmpDir)
		assert.NoError(t, err)
		assert.Len(t, plugins, 1)
		assert.Equal(t, "ValidPlugin", plugins[0].Name)
	})

	t.Run("skips invalid json files", func(t *testing.T) {
		registry, fs, tmpDir := setupTestRegistry(t)

		pluginsDir := filepath.Join(tmpDir, "plugins")
		err := fs.MkdirAll(pluginsDir, 0o755)
		require.NoError(t, err)

		err = afero.WriteFile(fs, filepath.Join(pluginsDir, "invalid.json"), []byte("{invalid json}"), 0o644)
		require.NoError(t, err)

		plugin := Plugin{
			Name:         "ValidPlugin",
			Capabilities: []string{"test"},
			Category:     "test",
			Repo:         "https://github.com/test/test",
			Author:       "Test",
			Description:  "Test",
			Compositors:  []string{"niri"},
			Distro:       []string{"any"},
		}
		createTestPlugin(t, fs, tmpDir, "valid.json", plugin)

		plugins, err := registry.loadPluginsFrom(tmpDir)
		assert.NoError(t, err)
		assert.Len(t, plugins, 1)
		assert.Equal(t, "ValidPlugin", plugins[0].Name)
	})

	t.Run("missing plugins directory is a themes-only registry", func(t *testing.T) {
		registry, _, _ := setupTestRegistry(t)

		plugins, err := registry.loadPluginsFrom(registry.cacheDir)
		assert.NoError(t, err)
		assert.Empty(t, plugins)
	})
}

func TestLoadPluginsReadsEditorEntries(t *testing.T) {
	registry, fs, tmpDir := setupTestRegistry(t)
	createTestPlugin(t, fs, tmpDir, "shell.json", Plugin{ID: "shellPlugin", Capabilities: []string{"dankbar-widget", "dux-edit"}})
	createTestPlugin(t, fs, filepath.Join(tmpDir, "edit"), "forge.json", Plugin{ID: "duxForge"})

	plugins, err := registry.loadPluginsFrom(tmpDir)
	require.NoError(t, err)

	byID := map[string][]string{}
	for _, plugin := range plugins {
		byID[plugin.ID] = plugin.Capabilities
	}
	assert.Equal(t, map[string][]string{
		"shellPlugin": {"dankbar-widget"},
		"duxForge":    {"dux-edit"},
	}, byID)
}

func TestList(t *testing.T) {
	t.Run("updates and loads plugins when cache is empty", func(t *testing.T) {
		registry, fs, _ := setupTestRegistry(t)

		plugin := Plugin{
			Name:         "NewPlugin",
			Capabilities: []string{"test"},
			Category:     "test",
			Repo:         "https://github.com/test/test",
			Author:       "Test",
			Description:  "Test",
			Compositors:  []string{"niri"},
			Distro:       []string{"any"},
		}

		registry.git = &mockGitClient{
			cloneFunc: func(path string, url string) error {
				createTestPlugin(t, fs, path, "plugin.json", plugin)
				return nil
			},
		}

		plugins, err := registry.List()
		assert.NoError(t, err)
		assert.Len(t, plugins, 1)
		assert.Equal(t, "NewPlugin", plugins[0].Name)
	})

	t.Run("partial registry failure still returns loaded plugins", func(t *testing.T) {
		registry, fs, _ := setupTestRegistry(t)

		registry.registries = []registries.Source{
			{Name: "test", URL: testRegistryURL},
			{Name: "broken", URL: "https://example.com/broken.git"},
		}
		registry.git = &mockGitClient{
			cloneFunc: func(path string, url string) error {
				if url != testRegistryURL {
					return errors.New("clone failed")
				}
				createTestPlugin(t, fs, path, "x.json", Plugin{ID: "x", Name: "X"})
				return nil
			},
		}

		plugins, err := registry.List()
		assert.NoError(t, err)
		assert.Len(t, plugins, 1)
	})
}

func setupDisabledRegistry(t *testing.T) (*Registry, afero.Fs) {
	t.Helper()
	t.Setenv("XDG_CONFIG_HOME", "/xdg")
	fs := afero.NewMemMapFs()
	require.NoError(t, registries.Add(fs, "extra", "https://example.com/extra.git"))
	require.NoError(t, afero.WriteFile(fs, clipolicy.AdminPath, []byte(`{"disable_registries": true}`), 0o644))
	registry, err := NewRegistryWithFs(fs)
	require.NoError(t, err)
	return registry, fs
}

func TestRegistriesDisabledByPolicy(t *testing.T) {
	t.Run("does not clone", func(t *testing.T) {
		registry, _ := setupDisabledRegistry(t)

		var cloned []string
		registry.git = &mockGitClient{
			cloneFunc: func(path string, url string) error {
				cloned = append(cloned, url)
				return nil
			},
		}

		plugins, err := registry.List()
		assert.NoError(t, err)
		assert.Empty(t, plugins)
		assert.Empty(t, cloned)
	})

	t.Run("does not pull a cached clone", func(t *testing.T) {
		registry, fs := setupDisabledRegistry(t)

		origins := make(map[string]string)
		for _, src := range registries.Load(fs) {
			dir := filepath.Join(registry.cacheDir, src.Name)
			require.NoError(t, fs.MkdirAll(dir, 0o755))
			origins[dir] = src.URL
		}
		require.Len(t, origins, 2)

		var pulled []string
		registry.git = &mockGitClient{
			originFunc: func(path string) (string, error) {
				return origins[path], nil
			},
			pullFunc: func(path string) error {
				pulled = append(pulled, path)
				return nil
			},
		}

		plugins, err := registry.List()
		assert.NoError(t, err)
		assert.Empty(t, plugins)
		assert.Empty(t, pulled)
	})

	t.Run("malformed policy fails construction", func(t *testing.T) {
		fs := afero.NewMemMapFs()
		require.NoError(t, afero.WriteFile(fs, clipolicy.AdminPath, []byte("{not json"), 0o644))

		_, err := NewRegistryWithFs(fs)
		assert.Error(t, err)
	})
}

func TestUpdate(t *testing.T) {
	t.Run("skips the pull while the clone is fresh", func(t *testing.T) {
		registry, fs, tmpDir := setupTestRegistry(t)
		dir := filepath.Join(tmpDir, "test")
		require.NoError(t, fs.MkdirAll(dir, 0o755))

		pulls := 0
		registry.git = &mockGitClient{
			originFunc: func(path string) (string, error) {
				return testRegistryURL, nil
			},
			pullFunc: func(path string) error {
				pulls++
				return nil
			},
		}

		require.NoError(t, registry.Update())
		require.NoError(t, registry.Update())
		assert.Equal(t, 1, pulls, "second update within maxAge must reuse the clone")

		require.NoError(t, registry.Refresh())
		assert.Equal(t, 2, pulls, "refresh pulls regardless of age")
	})

	t.Run("pulls when the stamp is dated in the future", func(t *testing.T) {
		registry, fs, tmpDir := setupTestRegistry(t)
		src := registry.registries[0]
		require.NoError(t, fs.MkdirAll(filepath.Join(tmpDir, src.Name), 0o755))
		stamp := filepath.Join(tmpDir, src.Name+".pulled")
		require.NoError(t, afero.WriteFile(fs, stamp, nil, 0o600))
		future := time.Now().Add(24 * time.Hour)
		require.NoError(t, fs.Chtimes(stamp, future, future))

		pulls := 0
		registry.git = &mockGitClient{
			originFunc: func(path string) (string, error) { return testRegistryURL, nil },
			pullFunc: func(path string) error {
				pulls++
				return nil
			},
		}

		require.NoError(t, registry.Update())
		assert.Equal(t, 1, pulls, "a future stamp must not keep the clone fresh forever")
	})

	t.Run("clones repository when cache doesn't exist", func(t *testing.T) {
		registry, fs, tmpDir := setupTestRegistry(t)

		plugin := Plugin{
			Name:         "RepoPlugin",
			Capabilities: []string{"test"},
			Category:     "test",
			Repo:         "https://github.com/test/test",
			Author:       "Test",
			Description:  "Test",
			Compositors:  []string{"niri"},
			Distro:       []string{"any"},
		}

		cloneCalled := false
		registry.git = &mockGitClient{
			cloneFunc: func(path string, url string) error {
				cloneCalled = true
				assert.Equal(t, testRegistryURL, url)
				assert.Equal(t, filepath.Join(tmpDir, "test"), path)
				createTestPlugin(t, fs, path, "plugin.json", plugin)
				return nil
			},
		}

		err := registry.Update()
		assert.NoError(t, err)
		assert.True(t, cloneCalled)
		assert.Len(t, registry.plugins, 1)
		assert.Equal(t, "RepoPlugin", registry.plugins[0].Name)
	})

	t.Run("pulls when cache exists with matching origin", func(t *testing.T) {
		registry, fs, tmpDir := setupTestRegistry(t)

		plugin := Plugin{
			Name:         "UpdatedPlugin",
			Capabilities: []string{"test"},
			Category:     "test",
			Repo:         "https://github.com/test/test",
			Author:       "Test",
			Description:  "Test",
			Compositors:  []string{"niri"},
			Distro:       []string{"any"},
		}

		subdir := filepath.Join(tmpDir, "test")
		require.NoError(t, fs.MkdirAll(subdir, 0o755))

		pullCalled := false
		registry.git = &mockGitClient{
			originFunc: func(path string) (string, error) {
				return testRegistryURL, nil
			},
			pullFunc: func(path string) error {
				pullCalled = true
				assert.Equal(t, subdir, path)
				createTestPlugin(t, fs, path, "plugin.json", plugin)
				return nil
			},
		}

		err := registry.Update()
		assert.NoError(t, err)
		assert.True(t, pullCalled)
		assert.Len(t, registry.plugins, 1)
		assert.Equal(t, "UpdatedPlugin", registry.plugins[0].Name)
	})

	t.Run("re-clones when cached origin does not match configured URL", func(t *testing.T) {
		registry, fs, tmpDir := setupTestRegistry(t)

		subdir := filepath.Join(tmpDir, "test")
		require.NoError(t, fs.MkdirAll(subdir, 0o755))
		require.NoError(t, afero.WriteFile(fs, filepath.Join(subdir, "stale"), []byte("x"), 0o644))

		pullCalled := false
		cloneCalled := false
		registry.git = &mockGitClient{
			originFunc: func(path string) (string, error) {
				return "https://example.com/old-origin.git", nil
			},
			pullFunc: func(path string) error {
				pullCalled = true
				return nil
			},
			cloneFunc: func(path string, url string) error {
				cloneCalled = true
				assert.Equal(t, testRegistryURL, url)
				createTestPlugin(t, fs, path, "x.json", Plugin{ID: "x", Name: "X"})
				return nil
			},
		}

		err := registry.Update()
		assert.NoError(t, err)
		assert.False(t, pullCalled, "stale origin must not be pulled")
		assert.True(t, cloneCalled)
		exists, _ := afero.Exists(fs, filepath.Join(subdir, "stale"))
		assert.False(t, exists, "stale cache contents removed before re-clone")
	})

	t.Run("re-clones when pull fails", func(t *testing.T) {
		registry, fs, tmpDir := setupTestRegistry(t)

		subdir := filepath.Join(tmpDir, "test")
		require.NoError(t, fs.MkdirAll(subdir, 0o755))

		cloneCalled := false
		registry.git = &mockGitClient{
			originFunc: func(path string) (string, error) {
				return testRegistryURL, nil
			},
			pullFunc: func(path string) error {
				return errors.New("shallow clone corruption")
			},
			cloneFunc: func(path string, url string) error {
				cloneCalled = true
				createTestPlugin(t, fs, path, "x.json", Plugin{ID: "x", Name: "X"})
				return nil
			},
		}

		err := registry.Update()
		assert.NoError(t, err)
		assert.True(t, cloneCalled)
	})

	t.Run("aggregates from multiple registries", func(t *testing.T) {
		registry, fs, _ := setupTestRegistry(t)

		pluginA := Plugin{ID: "a", Name: "PluginA", Compositors: []string{"niri"}, Distro: []string{"any"}}
		pluginB := Plugin{ID: "b", Name: "PluginB", Compositors: []string{"niri"}, Distro: []string{"any"}}

		registry.registries = []registries.Source{
			{Name: "official", URL: testRegistryURL},
			{Name: "louzt", URL: "https://example.com/louzt.git"},
		}

		registry.git = &mockGitClient{
			cloneFunc: func(path string, url string) error {
				switch filepath.Base(path) {
				case "official":
					createTestPlugin(t, fs, path, "x.json", pluginA)
				case "louzt":
					createTestPlugin(t, fs, path, "x.json", pluginB)
				}
				return nil
			},
		}

		err := registry.Update()
		assert.NoError(t, err)
		assert.Len(t, registry.plugins, 2)
		assert.Equal(t, "a", registry.plugins[0].ID)
		assert.Equal(t, "b", registry.plugins[1].ID)
	})

	t.Run("dedupes by ID with declaration order priority", func(t *testing.T) {
		registry, fs, _ := setupTestRegistry(t)

		pluginOfficial := Plugin{ID: "weather", Name: "OfficialWeather", Compositors: []string{"niri"}, Distro: []string{"any"}}
		pluginLouzt := Plugin{ID: "weather", Name: "LouztWeather", Compositors: []string{"niri"}, Distro: []string{"any"}}

		registry.registries = []registries.Source{
			{Name: "official", URL: testRegistryURL},
			{Name: "louzt", URL: "https://example.com/louzt.git"},
		}

		registry.git = &mockGitClient{
			cloneFunc: func(path string, url string) error {
				switch filepath.Base(path) {
				case "official":
					createTestPlugin(t, fs, path, "x.json", pluginOfficial)
				case "louzt":
					createTestPlugin(t, fs, path, "x.json", pluginLouzt)
				}
				return nil
			},
		}

		err := registry.Update()
		assert.NoError(t, err)
		assert.Len(t, registry.plugins, 1)
		assert.Equal(t, "OfficialWeather", registry.plugins[0].Name)
	})

	t.Run("continues past failing registry and reports it", func(t *testing.T) {
		registry, fs, _ := setupTestRegistry(t)

		registry.registries = []registries.Source{
			{Name: "broken", URL: "https://example.com/broken.git"},
			{Name: "test", URL: testRegistryURL},
		}
		registry.git = &mockGitClient{
			cloneFunc: func(path string, url string) error {
				if url != testRegistryURL {
					return errors.New("network unreachable")
				}
				createTestPlugin(t, fs, path, "x.json", Plugin{ID: "x", Name: "X"})
				return nil
			},
		}

		err := registry.Update()
		assert.Error(t, err)
		assert.Contains(t, err.Error(), "registry broken")
		assert.Len(t, registry.plugins, 1, "healthy registry still loads")
	})

	t.Run("removes legacy single-clone cache at base", func(t *testing.T) {
		registry, fs, tmpDir := setupTestRegistry(t)

		require.NoError(t, fs.MkdirAll(filepath.Join(tmpDir, ".git"), 0o755))
		createTestPlugin(t, fs, tmpDir, "legacy.json", Plugin{ID: "legacy", Name: "Legacy"})

		registry.git = &mockGitClient{
			cloneFunc: func(path string, url string) error {
				createTestPlugin(t, fs, path, "x.json", Plugin{ID: "x", Name: "X"})
				return nil
			},
		}

		err := registry.Update()
		assert.NoError(t, err)
		exists, _ := afero.DirExists(fs, filepath.Join(tmpDir, ".git"))
		assert.False(t, exists, "legacy clone removed")
		assert.Len(t, registry.plugins, 1)
		assert.Equal(t, "x", registry.plugins[0].ID)
	})
}

func TestRealGitClientChecksUpdatesWithoutFetching(t *testing.T) {
	t.Setenv("GIT_CONFIG_GLOBAL", "")
	t.Setenv("GIT_CONFIG_SYSTEM", "")
	remotePath := t.TempDir()
	remote, err := git.PlainInit(remotePath, false)
	require.NoError(t, err)
	worktree, err := remote.Worktree()
	require.NoError(t, err)
	signature := &object.Signature{Name: "DMS Test", Email: "test@example.com", When: time.Unix(1, 0)}
	commit := func(content string) plumbing.Hash {
		t.Helper()
		require.NoError(t, os.WriteFile(filepath.Join(remotePath, "value.txt"), []byte(content), 0o644))
		_, err := worktree.Add("value.txt")
		require.NoError(t, err)
		hash, err := worktree.Commit(content, &git.CommitOptions{Author: signature})
		require.NoError(t, err)
		return hash
	}
	first := commit("one")
	localPath := t.TempDir()
	local, err := git.PlainClone(localPath, &git.CloneOptions{URL: remotePath})
	require.NoError(t, err)
	client := &realGitClient{}
	updated, localHash, remoteHash, err := client.HasUpdates(localPath)
	require.NoError(t, err)
	assert.False(t, updated)
	assert.Equal(t, first.String(), localHash)
	assert.Equal(t, first.String(), remoteHash)

	second := commit("two")
	updated, localHash, remoteHash, err = client.HasUpdates(localPath)
	require.NoError(t, err)
	assert.True(t, updated)
	assert.Equal(t, first.String(), localHash)
	assert.Equal(t, second.String(), remoteHash)
	_, err = local.CommitObject(second)
	assert.ErrorIs(t, err, plumbing.ErrObjectNotFound)
	require.NoError(t, local.DeleteRemote("origin"))
	_, _, _, err = client.HasUpdates(localPath)
	assert.Error(t, err)
}

func TestRealGitClientHasUpdatesIgnoresLocalAheadAfterRemoteRewind(t *testing.T) {
	t.Setenv("GIT_CONFIG_GLOBAL", "")
	t.Setenv("GIT_CONFIG_SYSTEM", "")
	remotePath := t.TempDir()
	remote, err := git.PlainInit(remotePath, false)
	require.NoError(t, err)
	worktree, err := remote.Worktree()
	require.NoError(t, err)
	signature := &object.Signature{Name: "DMS Test", Email: "test@example.com", When: time.Unix(1, 0)}
	commit := func(content string) plumbing.Hash {
		t.Helper()
		require.NoError(t, os.WriteFile(filepath.Join(remotePath, "value.txt"), []byte(content), 0o644))
		_, err := worktree.Add("value.txt")
		require.NoError(t, err)
		hash, err := worktree.Commit(content, &git.CommitOptions{Author: signature})
		require.NoError(t, err)
		return hash
	}
	first := commit("one")
	second := commit("two")
	localPath := t.TempDir()
	_, err = git.PlainClone(localPath, &git.CloneOptions{URL: remotePath})
	require.NoError(t, err)

	require.NoError(t, remote.Storer.SetReference(plumbing.NewHashReference(plumbing.NewBranchReferenceName("master"), first)))

	client := &realGitClient{}
	updated, localHash, remoteHash, err := client.HasUpdates(localPath)
	require.NoError(t, err)
	assert.False(t, updated)
	assert.Equal(t, second.String(), localHash)
	assert.Equal(t, first.String(), remoteHash)
}

func TestSilentServerTimesOut(t *testing.T) {
	dir := t.TempDir()
	agentSocket, err := net.Listen("unix", filepath.Join(dir, "agent"))
	require.NoError(t, err)
	defer agentSocket.Close()
	go func() {
		for {
			conn, err := agentSocket.Accept()
			if err != nil {
				return
			}
			go agent.ServeAgent(agent.NewKeyring(), conn) //nolint:errcheck
		}
	}()
	knownHosts := filepath.Join(dir, "known_hosts")
	require.NoError(t, os.WriteFile(knownHosts, nil, 0o600))
	t.Setenv("SSH_AUTH_SOCK", agentSocket.Addr().String())
	t.Setenv("SSH_KNOWN_HOSTS", knownHosts)
	silent, err := net.Listen("tcp", "127.0.0.1:0")
	require.NoError(t, err)
	defer silent.Close()
	client := &realGitClient{timeout: 50 * time.Millisecond}

	for _, scheme := range []string{"http", "ssh"} {
		url := scheme + "://" + silent.Addr().String() + "/plugin"
		cloned := filepath.Join(dir, scheme)
		pulled, base := setupUpstream(t, "plugin")
		repo, err := git.PlainOpen(pulled)
		require.NoError(t, err)
		_, err = repo.CreateRemote(&config.RemoteConfig{Name: "origin", URLs: []string{url}})
		require.NoError(t, err)
		calls := map[string]func() error{
			"clone": func() error { return client.PlainClone(cloned, url) },
			"pull":  func() error { return client.Pull(pulled) },
			"fetch": func() error { return client.CheckoutRevision(pulled, testCommit) },
		}
		if scheme == "ssh" {
			calls["list"] = func() error {
				_, _, _, err := client.HasUpdates(pulled)
				return err
			}
		}
		for name, call := range calls {
			t.Run(scheme+" "+name, func(t *testing.T) {
				done := make(chan error, 1)
				go func() { done <- call() }()
				select {
				case err := <-done:
					var netErr net.Error
					require.ErrorAs(t, err, &netErr)
					require.True(t, netErr.Timeout(), err)
				case <-time.After(5 * time.Second):
					t.Fatal("still waiting for a silent server")
				}
			})
		}
		require.NoDirExists(t, cloned)
		require.Equal(t, base, headOf(t, pulled))
	}
}

func TestNewRegistryCachesPerUser(t *testing.T) {
	cache := t.TempDir()
	t.Setenv("XDG_CACHE_HOME", cache)

	registry, err := NewRegistryWithFs(afero.NewMemMapFs())
	require.NoError(t, err)
	assert.Equal(t, filepath.Join(cache, "dms", "registries"), registry.cacheDir)
}

func TestRealGitClientShallowRegistrySync(t *testing.T) {
	gitBin, err := exec.LookPath("git")
	if err != nil {
		t.Skip("git binary not available")
	}
	execPathOut, err := exec.Command(gitBin, "--exec-path").Output()
	require.NoError(t, err)
	httpBackend := filepath.Join(strings.TrimSpace(string(execPathOut)), "git-http-backend")
	if _, err := os.Stat(httpBackend); err != nil {
		t.Skip("git-http-backend not available")
	}

	root := t.TempDir()
	// A git hook exports GIT_DIR and friends, which would point these commands at the outer repo.
	for _, kv := range os.Environ() {
		if name, _, _ := strings.Cut(kv, "="); strings.HasPrefix(name, "GIT_") {
			t.Setenv(name, "")
			os.Unsetenv(name)
		}
	}
	t.Setenv("GIT_CONFIG_GLOBAL", "")
	t.Setenv("GIT_CONFIG_SYSTEM", "")
	t.Setenv("XDG_CONFIG_HOME", root)
	t.Setenv("XDG_CACHE_HOME", root)

	runGit := func(dir string, args ...string) string {
		t.Helper()
		cmd := exec.Command(gitBin, append([]string{"-C", dir}, args...)...)
		out, err := cmd.CombinedOutput()
		require.NoError(t, err, "git %v failed: %s", args, out)
		return strings.TrimSpace(string(out))
	}

	work := filepath.Join(root, "work")
	bare := filepath.Join(root, "repo.git")
	require.NoError(t, os.MkdirAll(work, 0o755))
	runGit(work, "init", "-b", "master")

	commit := func(content string) {
		t.Helper()
		require.NoError(t, os.WriteFile(filepath.Join(work, "value.txt"), []byte(content), 0o644))
		runGit(work, "add", "value.txt")
		runGit(work, "-c", "user.name=DMS Test", "-c", "user.email=test@example.com", "commit", "-m", content)
	}

	commit("v1")
	commit("v2")
	runGit(work, "tag", "v2.0")
	runGit(work, "branch", "other")
	runGit(root, "clone", "--bare", "--quiet", work, bare)

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		(&cgi.Handler{
			Path: httpBackend,
			Env:  []string{"GIT_PROJECT_ROOT=" + root, "GIT_HTTP_EXPORT_ALL=1"},
		}).ServeHTTP(w, r)
	}))
	defer srv.Close()
	url := srv.URL + "/repo.git"

	registry, err := NewRegistryWithFs(afero.NewMemMapFs())
	require.NoError(t, err)

	shallowDir := filepath.Join(t.TempDir(), "shallow")
	require.NoError(t, registry.git.PlainClone(shallowDir, url))
	assert.Equal(t, "1", runGit(shallowDir, "rev-list", "--count", "HEAD"))
	assert.Empty(t, runGit(shallowDir, "tag", "-l"))
	assert.NotContains(t, runGit(shallowDir, "for-each-ref", "--format=%(refname)", "refs/remotes"), "other")

	commit("v3")
	commit("v4")
	runGit(work, "push", "--quiet", bare, "HEAD")
	require.NoError(t, registry.git.Pull(shallowDir))
	assert.Equal(t, "1", runGit(shallowDir, "rev-list", "--count", "HEAD"))
	data, err := os.ReadFile(filepath.Join(shallowDir, "value.txt"))
	require.NoError(t, err)
	assert.Equal(t, "v4", string(data))

	manager, err := NewManagerWithFs(afero.NewMemMapFs())
	require.NoError(t, err)
	pluginDir := filepath.Join(t.TempDir(), "plugin")
	require.NoError(t, manager.gitClient.PlainClone(pluginDir, url))
	assert.Equal(t, "4", runGit(pluginDir, "rev-list", "--count", "HEAD"))
}
