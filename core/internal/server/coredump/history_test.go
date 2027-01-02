package coredump

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func dumpName(comm string, uid int, at time.Time) string {
	return fmt.Sprintf("core.%s.%d.boot.42.%d.zst", comm, uid, at.UnixMicro())
}

func noCmdlines(context.Context, []string) map[string]string { return nil }

func TestHistoryMergesBurstsNewestFirst(t *testing.T) {
	start := time.Now().Add(-48 * time.Hour)
	m := &Manager{options: options{dir: t.TempDir(), uid: 1000, now: time.Now, xattr: func(string, string) string { return "" }, cmdlines: noCmdlines}}
	first := dumpName("kitty", 1000, start)
	newest := dumpName("bash", 1000, start.Add(time.Hour))
	for _, name := range []string{first, dumpName("kitty", 1000, start.Add(5*time.Second)), newest, dumpName("kitty", 0, start.Add(2*time.Hour))} {
		require.NoError(t, os.WriteFile(filepath.Join(m.dir, name), nil, 0o600))
	}

	history, err := m.History(context.Background())
	require.NoError(t, err)
	require.Len(t, history.Crashes, 2)
	assert.Equal(t, newest, history.Crashes[0].ID)
	assert.Equal(t, first, history.Crashes[1].ID)
	assert.Equal(t, 2, history.Crashes[1].Count)

	assert.True(t, m.isStored(first))
	_, err = m.Report(context.Background(), dumpName("kitty", 0, start.Add(2*time.Hour)))
	assert.ErrorIs(t, err, errUnknownCrash)
	assert.False(t, m.isStored("core./../"+first))
}

func TestHistoryListsMainCrashOfBurst(t *testing.T) {
	start := time.Now().Add(-time.Hour)
	helper, browser := dumpName("helium", 1000, start), dumpName("helium", 1000, start.Add(time.Second))
	m := &Manager{options: options{dir: t.TempDir(), uid: 1000, now: time.Now, xattr: func(string, string) string { return "" }}}
	m.options.cmdlines = func(context.Context, []string) map[string]string {
		return parseCmdlines([]byte(fmt.Sprintf("{\"COREDUMP_FILENAME\":%q,\"COREDUMP_CMDLINE\":\"/opt/helium --type=zygote\"}\n{\"COREDUMP_FILENAME\":%q,\"COREDUMP_CMDLINE\":[47,255]}\n",
			filepath.Join(m.dir, helper), filepath.Join(m.dir, browser))))
	}
	for _, name := range []string{helper, browser} {
		require.NoError(t, os.WriteFile(filepath.Join(m.dir, name), nil, 0o600))
	}

	history, err := m.History(context.Background())
	require.NoError(t, err)
	require.Len(t, history.Crashes, 1)
	assert.Equal(t, browser, history.Crashes[0].ID)
	assert.Equal(t, 2, history.Crashes[0].Count)
}

func TestFindIssueURL(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, os.Mkdir(filepath.Join(dir, "metainfo"), 0o755))
	write := func(name, body string) {
		data := `<?xml version="1.0" encoding="UTF-8"?><component>` + body + `</component>`
		require.NoError(t, os.WriteFile(filepath.Join(dir, "metainfo", name), []byte(data), 0o600))
	}
	write("a.xml", `<id>org.example.App</id><provides><binary>example</binary></provides>
		<url type="homepage">https://example.org</url><url type="bugtracker">https://example.org/new?a=1&amp;b=2</url>`)
	write("b.xml", `<id>other</id><launchable type="desktop-id">other-app.desktop</launchable><url type="bugtracker">https://example.org/other</url>`)
	write("c.xml", `<id>evil</id><url type="bugtracker">file:///etc/passwd</url>`)

	dirs := []string{dir}
	assert.Equal(t, "https://example.org/new?a=1&b=2", findIssueURL(dirs, "example", ""))
	assert.Equal(t, "https://example.org/other", findIssueURL(dirs, "x", "other-app"))
	assert.Empty(t, findIssueURL(dirs, "x", "evil"))
	assert.Empty(t, findIssueURL(dirs, "x", ""))
}
