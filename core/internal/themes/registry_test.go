package themes

import (
	"net/http"
	"net/http/cgi"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/duxlabs-dev/dux-shell/core/internal/clipolicy"
	"github.com/duxlabs-dev/dux-shell/core/internal/registries"
	"github.com/spf13/afero"
)

func TestLoadThemeWCAGInvalidJSON(t *testing.T) {
	fs := afero.NewMemMapFs()
	if err := afero.WriteFile(fs, "/themes/bad/wcag.json", []byte("{"), 0o644); err != nil {
		t.Fatal(err)
	}

	if wcag := loadThemeWCAG(fs, "/themes/bad"); wcag != nil {
		t.Fatalf("expected nil for invalid wcag.json, got %+v", wcag)
	}
}

type stubGitClient struct {
	cloneFunc func(path string, url string) error
}

func (s *stubGitClient) PlainClone(path string, url string) error {
	if s.cloneFunc != nil {
		return s.cloneFunc(path, url)
	}
	return nil
}
func (s *stubGitClient) Pull(path string) error                { return nil }
func (s *stubGitClient) OriginURL(path string) (string, error) { return "", os.ErrNotExist }

func writeTestTheme(t *testing.T, fs afero.Fs, registryDir, themeID, name string) {
	dir := registryDir + "/themes/" + themeID
	if err := fs.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	themeJSON := `{"id":"` + themeID + `","name":"` + name + `","version":"1.0","author":"a","description":"d"}`
	if err := afero.WriteFile(fs, dir+"/theme.json", []byte(themeJSON), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestUpdateMultiRegistry(t *testing.T) {
	fs := afero.NewMemMapFs()
	base := "/test-cache"
	r := &Registry{
		fs:       fs,
		cacheDir: base,
		registries: []registries.Source{
			{Name: "official", URL: "https://example.com/official.git"},
			{Name: "extra", URL: "https://example.com/extra.git"},
		},
		themes: []Theme{},
	}
	r.git = &stubGitClient{
		cloneFunc: func(path string, url string) error {
			switch path {
			case base + "/official":
				writeTestTheme(t, fs, path, "shared", "OfficialShared")
				writeTestTheme(t, fs, path, "one", "One")
			case base + "/extra":
				writeTestTheme(t, fs, path, "shared", "ExtraShared")
				writeTestTheme(t, fs, path, "two", "Two")
			}
			return nil
		},
	}

	if err := r.Update(); err != nil {
		t.Fatalf("Update: %v", err)
	}
	if len(r.themes) != 3 {
		t.Fatalf("expected 3 themes after dedupe, got %d", len(r.themes))
	}
	for _, theme := range r.themes {
		if theme.ID == "shared" && theme.Name != "OfficialShared" {
			t.Fatalf("first registry should win for duplicate ID, got %q", theme.Name)
		}
	}

	if dir := r.GetThemeDir("two"); dir != base+"/extra/themes/two" {
		t.Fatalf("expected theme dir under extra registry, got %q", dir)
	}
	if path := r.GetThemeSourcePath("one"); path != base+"/official/themes/one/theme.json" {
		t.Fatalf("expected theme source under official registry, got %q", path)
	}
}

func TestRegistriesDisabledByPolicy(t *testing.T) {
	t.Setenv("XDG_CONFIG_HOME", "/xdg")
	fs := afero.NewMemMapFs()
	if err := registries.Add(fs, "extra", "https://example.com/extra.git"); err != nil {
		t.Fatal(err)
	}
	if err := afero.WriteFile(fs, clipolicy.AdminPath, []byte(`{"disable_registries": true}`), 0o644); err != nil {
		t.Fatal(err)
	}

	r, err := NewRegistryWithFs(fs)
	if err != nil {
		t.Fatalf("NewRegistryWithFs: %v", err)
	}
	var cloned []string
	r.git = &stubGitClient{
		cloneFunc: func(path string, url string) error {
			cloned = append(cloned, url)
			return nil
		},
	}

	list, err := r.List()
	if err != nil {
		t.Fatalf("List: %v", err)
	}
	if len(list) != 0 {
		t.Fatalf("expected no themes, got %d", len(list))
	}
	if len(cloned) != 0 {
		t.Fatalf("expected no registry clone, got %v", cloned)
	}
}

func TestNewRegistryWithFsMalformedPolicy(t *testing.T) {
	fs := afero.NewMemMapFs()
	if err := afero.WriteFile(fs, clipolicy.AdminPath, []byte("{not json"), 0o644); err != nil {
		t.Fatal(err)
	}

	if _, err := NewRegistryWithFs(fs); err == nil {
		t.Fatal("expected an error for a malformed policy file")
	}
}

func TestNewRegistryCachesPerUser(t *testing.T) {
	cache := t.TempDir()
	t.Setenv("XDG_CACHE_HOME", cache)

	r, err := NewRegistryWithFs(afero.NewMemMapFs())
	if err != nil {
		t.Fatal(err)
	}
	if want := filepath.Join(cache, "dms", "registries"); r.cacheDir != want {
		t.Fatalf("cacheDir = %s, want %s", r.cacheDir, want)
	}
}

func TestRealGitClientShallowRegistrySync(t *testing.T) {
	gitBin, err := exec.LookPath("git")
	if err != nil {
		t.Skip("git binary not available")
	}
	execPathOut, err := exec.Command(gitBin, "--exec-path").Output()
	if err != nil {
		t.Fatalf("git --exec-path: %v", err)
	}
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
		if err != nil {
			t.Fatalf("git %v failed: %v: %s", args, err, out)
		}
		return strings.TrimSpace(string(out))
	}

	work := filepath.Join(root, "work")
	bare := filepath.Join(root, "repo.git")
	if err := os.MkdirAll(work, 0o755); err != nil {
		t.Fatal(err)
	}
	runGit(work, "init", "-b", "master")

	commit := func(content string) {
		t.Helper()
		if err := os.WriteFile(filepath.Join(work, "value.txt"), []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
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
	if err != nil {
		t.Fatalf("NewRegistryWithFs: %v", err)
	}
	dir := filepath.Join(t.TempDir(), "shallow")
	if err := registry.git.PlainClone(dir, url); err != nil {
		t.Fatalf("PlainClone: %v", err)
	}
	if count := runGit(dir, "rev-list", "--count", "HEAD"); count != "1" {
		t.Fatalf("rev-list --count HEAD = %q, want %q", count, "1")
	}
	if tags := runGit(dir, "tag", "-l"); tags != "" {
		t.Fatalf("tag -l = %q, want empty", tags)
	}
	if remotes := runGit(dir, "for-each-ref", "--format=%(refname)", "refs/remotes"); strings.Contains(remotes, "other") {
		t.Fatalf("remotes = %q, expected single branch", remotes)
	}

	if err := registry.git.Pull(dir); err != nil {
		t.Fatalf("Pull (already up to date): %v", err)
	}

	commit("v3")
	commit("v4")
	runGit(work, "push", "--quiet", bare, "HEAD")
	if err := registry.git.Pull(dir); err != nil {
		t.Fatalf("Pull: %v", err)
	}
	if count := runGit(dir, "rev-list", "--count", "HEAD"); count != "1" {
		t.Fatalf("rev-list --count HEAD after Pull = %q, want %q", count, "1")
	}
	data, err := os.ReadFile(filepath.Join(dir, "value.txt"))
	if err != nil {
		t.Fatal(err)
	}
	if string(data) != "v4" {
		t.Fatalf("value.txt = %q, want %q", data, "v4")
	}
}
