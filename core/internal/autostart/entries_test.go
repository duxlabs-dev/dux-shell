package autostart

import (
	"errors"
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestParseExec(t *testing.T) {
	tests := []struct {
		name, exec string
		want       []string
	}{
		{"plain args, tab and carriage return separate", "app --flag value\\tb\\rc", []string{"app", "--flag", "value", "b", "c"}},
		{"quoted args keep spaces, empty args and the other quote", `app "two words" "it's" 'it\\'s' "" ''`, []string{"app", "two words", "it's", "it's", "", ""}},
		{"single quotes quote too", `sh -c 'echo a b' x`, []string{"sh", "-c", "echo a b", "x"}},
		{"quotes join with the rest of the word", `app a"b c"d`, []string{"app", "ab cd"}},
		{"escapes inside quotes", `sh -c "echo \\"hi\\" \\$HOME"`, []string{"sh", "-c", `echo "hi" $HOME`}},
		{"second unescape of each word", `app a\\\\x41 \\\\u00e9`, []string{"app", "aA", "é"}},
		{"escaped spaces", `app a\\ b "a\sb"`, []string{"app", "a b", "a b"}},
		{"unterminated quote runs to the end", `app "open end`, []string{"app", "open end"}},
		{"tilde expands to home", `app ~ ~/x "~/q" a~ ~x`, []string{"app", "/home/t", "/home/t/x", "/home/t/q", "a~", "~x"}},
		{"file, icon and name codes dropped like systemd", "app %U --x %f %i %c %k", []string{"app", "--x"}},
		{"other percent signs kept, double percent is one", "app 100%% --file=%f %x 50%", []string{"app", "100%", "--file=%f", "%x", "50%"}},
	}
	t.Setenv("HOME", "/home/t")
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := parseExec(tt.exec)
			require.NoError(t, err)
			assert.Equal(t, tt.want, got)
		})
	}

	for _, bad := range []string{"", "   ", `""`, `app a\q`, `app a\\\\q`, `app \\\\x00`, `app a\\\\`} {
		_, err := parseExec(bad)
		assert.Error(t, err, bad)
	}
}

func TestSelect(t *testing.T) {
	home, sys := t.TempDir(), t.TempDir()
	write := func(dir, name, body string) {
		require.NoError(t, os.WriteFile(filepath.Join(dir, name+".desktop"), []byte("[Desktop Entry]\nType=Application\nName="+name+"\n"+body), 0o644))
	}
	write(sys, "override", "Exec=system-version\n")
	write(home, "override", "Exec=home-version\n")
	write(sys, "hidden", "Exec=hidden\n")
	write(home, "hidden", "Hidden=true\nExec=hidden\n")
	write(sys, "kde-only", "OnlyShowIn=KDE;\nExec=app\n")
	write(sys, "not-niri", "NotShowIn=niri;\nExec=app\n")
	write(sys, "tryexec", "TryExec=missing-binary\nExec=app\n")
	write(sys, "missing-exec", "Exec=missing-binary\n")
	write(sys, "hidden-yes", "Hidden=Yes\nExec=app\n")
	write(sys, "bad-bool", "Hidden=maybe\nExec=app\n")
	write(sys, "bad-escape", "Path=/a\\q\nExec=app\n")
	write(sys, "dup", "Hidden=true\nHidden=false\nPath=/w\nPath=/a\\q\nExec=first\nExec=second\n")
	write(sys, "phase", "X-GNOME-Autostart-Phase=Applications\nExec=app\n")
	write(sys, "kde-pass", "X-KDE-autostart-condition=pass\nExec=app\n")
	write(sys, "kde-fail", "X-KDE-autostart-condition=fail\nExec=app\n")
	write(sys, "gnome-cond", "AutostartCondition=GSettings org.x y\nExec=app\n")
	write(sys, "skipped", "X-systemd-skip=true\nExec=app\n")
	write(sys, "link", "Exec=app\n[Desktop Action x]\nType=Link\nHidden=true\n")
	require.NoError(t, os.WriteFile(filepath.Join(sys, "z-link.desktop"), []byte("[Desktop Entry]\nType=Link\nExec=app\n"), 0o644))
	write(sys, "plain", "Path=/work\nTerminal=On\nExec=app \"a b\"\n# comment\n[Other]\nExec=other\n")
	require.NoError(t, os.Mkdir(filepath.Join(sys, "dir.desktop"), 0o755))

	kdeCondition := filepath.Join(t.TempDir(), "kde-systemd-start-condition")
	require.NoError(t, os.WriteFile(kdeCondition, []byte("#!/bin/sh\n[ \"$1 $2\" = \"--condition pass\" ]\n"), 0o755))

	lookPath := func(file string) (string, error) {
		switch file {
		case "missing-binary", "gnome-systemd-autostart-condition":
			return "", errors.New("not found")
		case "kde-systemd-start-condition":
			return kdeCondition, nil
		}
		return "/usr/bin/" + file, nil
	}
	got := Select([]string{home, filepath.Join(home, "absent"), sys}, []string{"niri", "GNOME"}, lookPath)

	want := []Entry{
		{ID: "dup", Name: "dup", WorkingDirectory: "/w", Command: []string{"first"}},
		{ID: "gnome-cond", Name: "gnome-cond", Command: []string{"app"}},
		{ID: "kde-pass", Name: "kde-pass", Command: []string{"app"}},
		{ID: "link", Name: "link", Command: []string{"app"}},
		{ID: "override", Name: "override", Command: []string{"home-version"}},
		{ID: "plain", Name: "plain", WorkingDirectory: "/work", Command: []string{"app", "a b"}},
	}
	assert.Equal(t, want, got)
}

func TestClaimOncePerInstance(t *testing.T) {
	runtime := t.TempDir()
	prevBootID := bootIDPath
	bootIDPath = filepath.Join(t.TempDir(), "boot_id")
	t.Cleanup(func() { bootIDPath = prevBootID })
	require.NoError(t, os.WriteFile(bootIDPath, []byte("boot-1\n"), 0o644))

	ok, err := Claim(runtime, "instance-a")
	require.NoError(t, err)
	assert.True(t, ok)

	ok, err = Claim(runtime, "instance-a")
	require.NoError(t, err)
	assert.False(t, ok)

	ok, err = Claim(runtime, "instance-b")
	require.NoError(t, err)
	assert.True(t, ok)

	require.NoError(t, os.WriteFile(bootIDPath, []byte("boot-2\n"), 0o644))
	ok, err = Claim(runtime, "instance-a")
	require.NoError(t, err, "a runtime dir that survived a reboot claims again")
	assert.True(t, ok)

	require.NoError(t, os.Remove(bootIDPath))
	ok, err = Claim(runtime, "instance-c")
	assert.Error(t, err, "an unreadable boot id never claims")
	assert.False(t, ok)

	for _, args := range [][2]string{{"", "x"}, {runtime, ""}} {
		ok, err = Claim(args[0], args[1])
		assert.Error(t, err)
		assert.False(t, ok)
	}
}
