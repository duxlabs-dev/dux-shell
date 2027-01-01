package coredump

import (
	"context"
	"path/filepath"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestIsHelper(t *testing.T) {
	for cmdline, want := range map[string]bool{
		"$'/opt/helium-browser-bin/helium --type=zygote --enable-crash-reporter=,Arch Linux'\n": true,
		"$'/opt/app/electron --lang=en --type=gpu-process'\n":                                   true,
		`/usr/lib/firefox/firefox "-contentproc" "-isForBrowser" 3 tab`:                         true,
		"/opt/helium-browser-bin/helium https://example.org/?a=--type=renderer\n":               false,
		"/usr/bin/rg --type=go main\n":                                                          false,
		"":                                                                                      false,
	} {
		assert.Equal(t, want, isHelper(cmdline), cmdline)
	}
}

func TestHelperCrashDoesNotHideMainCrash(t *testing.T) {
	now := time.Now()
	helper, browser := dumpName("helium", 1000, now), dumpName("helium", 1000, now.Add(time.Second))
	m := &Manager{options: options{
		dir: t.TempDir(), uid: 1000, now: time.Now,
		xattr: func(string, string) string { return "" },
		cmdline: func(_ context.Context, path string) (string, error) {
			if filepath.Base(path) == helper {
				return "/opt/helium --type=zygote", nil
			}
			return "/opt/helium", nil
		},
	}}
	check := func(name string) {
		crash, ok := m.parse(name)
		require.True(t, ok)
		m.check(context.Background(), crash)
	}

	check(helper)
	assert.Empty(t, m.GetState().Crashes)
	check(browser)
	require.Len(t, m.GetState().Crashes, 1)
	assert.Equal(t, browser, m.GetState().Crashes[0].ID)
}

func TestSlowJournalIsCheckedAgain(t *testing.T) {
	now := time.Now()
	m := &Manager{unchecked: make(chan Crash, 1), options: options{
		dir: t.TempDir(), uid: 1000, now: func() time.Time { return now },
		cmdline: func(context.Context, string) (string, error) { return "", context.DeadlineExceeded },
	}}
	crash := Crash{ID: dumpName("helium", 1000, now), Comm: "helium", Timestamp: now.UnixMilli()}

	m.check(context.Background(), crash)
	assert.Empty(t, m.GetState().Crashes)
	require.Len(t, m.unchecked, 1)

	<-m.unchecked
	now = now.Add(reportDelay)
	m.check(context.Background(), crash)
	assert.Empty(t, m.GetState().Crashes)
	assert.Empty(t, m.unchecked)
}

func TestQuitProgramOnlyRefreshesHistory(t *testing.T) {
	m := &Manager{unchecked: make(chan Crash, 1), options: options{
		dir: t.TempDir(), uid: 1000, now: time.Now,
		xattr: func(_, name string) string { return map[string]string{"signal": "3"}[name] },
	}}
	updates := m.Subscribe("test")
	m.handleCreated(context.Background(), dumpName("sleep", 1000, time.Now()))
	assert.Empty(t, m.unchecked)
	require.Len(t, updates, 1)
	assert.Empty(t, (<-updates).Crashes)
}

func TestCrashAfterDismissalIsReported(t *testing.T) {
	now := time.Now().Truncate(time.Second)
	start := now
	cmdline := "/opt/helium"
	m := &Manager{options: options{
		dir: t.TempDir(), statePath: filepath.Join(t.TempDir(), "coredump.json"), uid: 1000,
		now:     func() time.Time { return now },
		xattr:   func(string, string) string { return "" },
		cmdline: func(context.Context, string) (string, error) { return cmdline, nil },
	}}
	check := func(at time.Time) string {
		crash, ok := m.parse(dumpName("helium", 1000, at))
		require.True(t, ok)
		m.check(context.Background(), crash)
		return crash.ID
	}

	first := check(start)
	now = start.Add(2500 * time.Millisecond)
	require.NoError(t, m.Dismiss(first))

	check(start.Add(time.Second))
	assert.Empty(t, m.GetState().Crashes, "late dump of the dismissed burst")

	cmdline = "/opt/helium --type=zygote"
	check(start.Add(4 * time.Second))
	assert.Empty(t, m.GetState().Crashes, "helper of the reopened app")

	cmdline = "/opt/helium"
	again := check(start.Add(5 * time.Second))
	require.Len(t, m.GetState().Crashes, 1)
	assert.Equal(t, again, m.GetState().Crashes[0].ID)
}
