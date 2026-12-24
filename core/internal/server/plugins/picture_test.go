package plugins

import (
	"context"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestPicture(t *testing.T) {
	transport := fetchTestServer(t, func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/cat.gif":
			w.Header().Set("Content-Type", "image/gif; charset=binary")
			_, _ = w.Write([]byte("GIF89a"))
		case "/page":
			w.Header().Set("Content-Type", "text/html")
			_, _ = w.Write([]byte("<html>"))
		case "/huge.png":
			w.Header().Set("Content-Type", "image/png")
			_, _ = w.Write(make([]byte, pictureMaxSize+1))
		case "/missing.png":
			w.Header().Set("Content-Type", "image/png")
			w.WriteHeader(http.StatusNotFound)
		case "/to-lan":
			http.Redirect(w, r, "https://router.lan/cat.gif", http.StatusFound)
		case "/to-http":
			http.Redirect(w, r, "http://cdn.example.com/cat.gif", http.StatusFound)
		}
	})
	dir := filepath.Join(t.TempDir(), "pictures")
	hosts := []string{"cdn.example.com"}
	get := func(address string) (string, error) {
		return picture(context.Background(), address, hosts, dir, transport)
	}

	path, err := get("https://cdn.example.com/cat.gif")
	require.NoError(t, err)
	assert.Equal(t, dir, filepath.Dir(path))
	assert.Equal(t, ".gif", filepath.Ext(path))
	data, err := os.ReadFile(path)
	require.NoError(t, err)
	assert.Equal(t, "GIF89a", string(data))

	again, err := get("https://cdn.example.com/cat.gif")
	require.NoError(t, err)
	assert.Equal(t, path, again)
	assert.Len(t, transport.urls, 1)

	for _, address := range []string{"https://cdn.example.com/page", "https://cdn.example.com/huge.png", "https://cdn.example.com/missing.png", "https://cdn.example.com/to-lan", "https://cdn.example.com/to-http"} {
		_, err := get(address)
		assert.Error(t, err, address)
	}
	entries, err := os.ReadDir(dir)
	require.NoError(t, err)
	assert.Len(t, entries, 1)

	// A cached picture still needs the grant.
	transport.urls = nil
	_, err = picture(context.Background(), "https://cdn.example.com/cat.gif", []string{"other.example.com"}, dir, transport)
	assert.Error(t, err)
	assert.Empty(t, transport.urls)
}

func TestOldPicturesAreRemoved(t *testing.T) {
	dir := t.TempDir()
	now := time.Now()
	for name, age := range map[string]time.Duration{"new.png": time.Hour, "old.png": pictureMaxAge + time.Hour} {
		path := filepath.Join(dir, name)
		require.NoError(t, os.WriteFile(path, []byte("x"), 0o600))
		require.NoError(t, os.Chtimes(path, now.Add(-age), now.Add(-age)))
	}
	removeOldPictures(dir, now)
	entries, err := os.ReadDir(dir)
	require.NoError(t, err)
	require.Len(t, entries, 1)
	assert.Equal(t, "new.png", entries[0].Name())
}

func TestPictureCacheEviction(t *testing.T) {
	transport := fetchTestServer(t, func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "image/png")
		_, _ = w.Write([]byte("png"))
	})
	dir := t.TempDir()
	get := func(name string) string {
		t.Helper()
		path, err := picture(context.Background(), "https://cdn.example.com/"+name, []string{"cdn.example.com"}, dir, transport)
		require.NoError(t, err)
		return path
	}
	age := func(path string, age time.Duration) {
		t.Helper()
		used := time.Now().Add(-age)
		require.NoError(t, os.Chtimes(path, used, used))
	}
	fill := func(name string, used time.Duration) string {
		t.Helper()
		path := filepath.Join(dir, name)
		require.NoError(t, os.WriteFile(path, nil, 0o600))
		require.NoError(t, os.Truncate(path, pictureMaxSize))
		age(path, used)
		return path
	}

	reused := get("reused")
	age(reused, 3*time.Hour)
	unfinished := fill(partialPrefix+"1", 4*time.Hour)
	oldest := fill("oldest.png", 2*time.Hour)
	var newer []string
	for i := range pictureCacheSize/pictureMaxSize - 1 {
		newer = append(newer, fill(strconv.Itoa(i)+".png", time.Hour))
	}

	require.Equal(t, reused, get("reused"))
	added := get("added")
	assert.NoFileExists(t, oldest)
	for _, path := range append(newer, added, reused, unfinished) {
		assert.FileExists(t, path)
	}
}
