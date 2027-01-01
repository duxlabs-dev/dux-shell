package coredump

import (
	"context"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestScriptName(t *testing.T) {
	for _, tt := range []struct{ program, cmdline, want string }{
		{"python3.14", "python3 /usr/share/arch-update/lib/tray.py", "tray.py"},
		{"python3.14", "/usr/bin/python3 -Es -W ignore /usr/bin/bottles --gui", "bottles"},
		{"python3.14", "python -m gunicorn immich_ml.main:app", "gunicorn"},
		{"python3.14", "$'gunicorn: worker [app]'", ""},
		{"python3.14", `python3 -c $'import os; os.abort()' x`, ""},
		{"python3.14", "python3", ""},
		{"bash", "bash -lc $'kill -SEGV $$'", ""},
		{"electron37", "/usr/lib/electron37/electron --ozone-platform=wayland /usr/lib/foo/resources/app.asar", "foo"},
		{"electron37", "electron .", ""},
		{"java", "java -Xmx2g -cp /opt/a.jar:/opt/b.jar org.example.Main", "org.example.Main"},
		{"java", `java -jar $'/opt/It\'s mine/My App.jar'`, "My App.jar"},
	} {
		in := findInterpreter(tt.program)
		require.NotNil(t, in, tt.program)
		assert.Equal(t, tt.want, in.scriptName(tt.cmdline), tt.cmdline)
	}
	assert.Nil(t, findInterpreter("shotwell"))
}

func TestAppsOfOneInterpreterAreSeparate(t *testing.T) {
	now := time.Now()
	tray, bottles := dumpName("python3", 1000, now), dumpName("python3", 1000, now.Add(time.Second))
	dir := t.TempDir()
	cmdlines := map[string]string{
		filepath.Join(dir, tray):    "python3 /usr/lib/tray.py",
		filepath.Join(dir, bottles): "python3 /usr/bin/bottles",
	}
	m := &Manager{options: options{
		dir: dir, uid: 1000, now: time.Now,
		xattr:    func(_, name string) string { return map[string]string{"exe": "/usr/bin/python3.14"}[name] },
		cmdline:  func(_ context.Context, path string) (string, error) { return cmdlines[path], nil },
		cmdlines: func(context.Context, []string) map[string]string { return cmdlines },
	}}
	for _, name := range []string{tray, bottles} {
		require.NoError(t, os.WriteFile(filepath.Join(dir, name), nil, 0o600))
		crash, ok := m.parse(name)
		require.True(t, ok)
		m.check(context.Background(), crash)
	}

	pending := m.GetState().Crashes
	require.Len(t, pending, 2)
	assert.Equal(t, "tray.py", pending[0].Script)
	assert.Equal(t, "bottles", pending[1].Script)

	history, err := m.History(context.Background())
	require.NoError(t, err)
	require.Len(t, history.Crashes, 2)
	assert.Equal(t, "bottles", history.Crashes[0].Script)
	assert.Equal(t, "tray.py", history.Crashes[1].Script)
}
