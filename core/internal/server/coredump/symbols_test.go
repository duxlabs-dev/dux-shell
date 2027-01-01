package coredump

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestParseStack(t *testing.T) {
	out := "PID 1 - core\nTID 1:\n#0  0x00007f01 kill\n    ../sysdeps/template.S:120\n#1  0x00007f02\n#2  0x00007f03 ns::run(int, char)\nTID 2:\n"
	assert.Equal(t, map[string]Symbol{
		"0x00007f01": {Name: "kill", Source: "../sysdeps/template.S:120"},
		"0x00007f02": {},
		"0x00007f03": {Name: "ns::run(int, char)"},
	}, parseStack(out))
	assert.Empty(t, parseStack("TID 1:\n#0  0x00007f01 kill\n"))
}

func TestDebuginfodURLsFallBackToConfig(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, os.WriteFile(filepath.Join(dir, "a.urls"), []byte("https://a.example\n"), 0o600))
	require.NoError(t, os.WriteFile(filepath.Join(dir, "b.urls"), []byte("https://b.example https://c.example\n"), 0o600))
	t.Setenv("DEBUGINFOD_URLS", "")
	assert.Equal(t, "https://a.example https://b.example https://c.example", debuginfodURLs(dir))
	t.Setenv("DEBUGINFOD_URLS", "https://env.example ")
	assert.Equal(t, "https://env.example", debuginfodURLs(dir))
}
