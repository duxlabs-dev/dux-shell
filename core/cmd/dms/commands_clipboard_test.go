package main

import (
	"os"
	"path/filepath"
	"strconv"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestPublicDownloadEviction(t *testing.T) {
	cache := t.TempDir()
	t.Setenv("XDG_CACHE_HOME", cache)
	t.Setenv("HOME", cache) // macOS
	age := func(path string, minutes int) {
		t.Helper()
		used := time.Now().Add(-time.Duration(minutes) * time.Minute)
		require.NoError(t, os.Chtimes(path, used, used))
	}

	own, err := saveDownload([]byte("own"), ".png", false)
	require.NoError(t, err)
	age(own, 10000)
	first, err := saveDownload([]byte("first"), ".png", true)
	require.NoError(t, err)
	age(first, 9000)
	dir := filepath.Dir(first)
	require.NotEqual(t, filepath.Dir(own), dir)

	for i := range 2 {
		path := filepath.Join(dir, "big-"+strconv.Itoa(i))
		require.NoError(t, os.WriteFile(path, nil, 0o600))
		require.NoError(t, os.Truncate(path, publicDownloadsSize/2))
		age(path, 8000-i)
	}
	added, err := saveDownload([]byte("added"), ".png", true)
	require.NoError(t, err)
	assert.NoFileExists(t, first)
	assert.NoFileExists(t, filepath.Join(dir, "big-0"))
	assert.FileExists(t, filepath.Join(dir, "big-1"))
	assert.FileExists(t, added)

	for range publicDownloadsFiles + 5 {
		added, err = saveDownload([]byte("small"), ".png", true)
		require.NoError(t, err)
	}
	entries, err := os.ReadDir(dir)
	require.NoError(t, err)
	assert.Len(t, entries, publicDownloadsFiles)
	assert.FileExists(t, added)
	assert.FileExists(t, own)
}
