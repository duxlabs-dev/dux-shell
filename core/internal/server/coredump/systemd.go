package coredump

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"io"
	"maps"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"time"

	"golang.org/x/sys/unix"
)

const (
	dumpDir         = "/var/lib/systemd/coredump"
	corePatternPath = "/proc/sys/kernel/core_pattern"
	reportTimeout   = 30 * time.Second
	reportRetry     = time.Second
	// How long after a crash its journal entry may still be missing
	reportDelay    = 5 * time.Minute
	reportMaxBytes = 1 << 20
)

// Highest priority first, as in coredump.conf(5).
var configDirs = []string{"/etc/systemd", "/run/systemd", "/usr/local/lib/systemd", "/usr/lib/systemd"}

// Arguments Chromium, Electron and Firefox start their child processes with.
var helperArgs = []string{"--type=zygote", "--type=renderer", "--type=gpu-process", "--type=utility", "-contentproc"}

func checkAvailable() error {
	pattern, err := os.ReadFile(corePatternPath)
	if err != nil {
		return err
	}
	if !strings.Contains(string(pattern), "systemd-coredump") {
		return errors.New("systemd-coredump does not handle core dumps")
	}
	if storage := configuredStorage(configDirs); storage != "external" {
		return fmt.Errorf("core dumps are not stored as files (Storage=%s)", storage)
	}
	return nil
}

func configuredStorage(dirs []string) string {
	var files []string
	for _, dir := range dirs {
		path := filepath.Join(dir, "coredump.conf")
		if _, err := os.Stat(path); err == nil {
			files = append(files, path)
			break
		}
	}
	dropins := map[string]string{}
	for _, dir := range dirs {
		matches, _ := filepath.Glob(filepath.Join(dir, "coredump.conf.d", "*.conf"))
		for _, path := range matches {
			if _, overridden := dropins[filepath.Base(path)]; !overridden {
				dropins[filepath.Base(path)] = path
			}
		}
	}
	for _, name := range slices.Sorted(maps.Keys(dropins)) {
		files = append(files, dropins[name])
	}

	storage := "external"
	for _, path := range files {
		if value := readStorage(path); value != "" {
			storage = value
		}
	}
	return storage
}

func readStorage(path string) string {
	f, err := os.Open(path)
	if err != nil {
		return ""
	}
	defer f.Close()
	storage := ""
	for scanner := bufio.NewScanner(f); scanner.Scan(); {
		key, value, ok := strings.Cut(scanner.Text(), "=")
		if ok && strings.TrimSpace(key) == "Storage" {
			storage = strings.ToLower(strings.TrimSpace(value))
		}
	}
	return storage
}

// parseName reads core.<comm>.<uid>.<boot id>.<pid>.<timestamp in µs>[.<compression>].
func parseName(name string) (crash Crash, uid int, ok bool) {
	rest, ok := strings.CutPrefix(name, "core.")
	if !ok {
		return Crash{}, 0, false
	}
	for _, ext := range []string{".zst", ".xz", ".lz4"} {
		rest = strings.TrimSuffix(rest, ext)
	}
	parts := strings.Split(rest, ".")
	if len(parts) < 5 {
		return Crash{}, 0, false
	}
	comm, fields := parts[:len(parts)-4], parts[len(parts)-4:]
	uid, uidErr := strconv.Atoi(fields[0])
	pid, pidErr := strconv.Atoi(fields[2])
	micros, timeErr := strconv.ParseInt(fields[3], 10, 64)
	if uidErr != nil || pidErr != nil || timeErr != nil {
		return Crash{}, 0, false
	}
	return Crash{
		ID:        name,
		Comm:      strings.Join(comm, "."),
		PID:       pid,
		Timestamp: micros / 1000,
		Count:     1,
	}, uid, true
}

func readXattr(path, name string) string {
	buf := make([]byte, 4096)
	n, err := unix.Getxattr(path, "user.coredump."+name, buf)
	if err != nil {
		return ""
	}
	return string(buf[:n])
}

func addMetadata(crash *Crash, path string, xattr func(path, name string) string) {
	crash.Exe = xattr(path, "exe")
	if comm := xattr(path, "comm"); comm != "" {
		crash.Comm = comm
	}
	signal, err := strconv.Atoi(xattr(path, "signal"))
	if err != nil {
		return
	}
	crash.Signal = signal
	crash.SignalName = unix.SignalName(syscall.Signal(signal))
}

// waitForReport retries because systemd-coredump stores the dump first and logs it only once it has the stack trace,
// which takes a while for a large one. An old crash without an entry never gets one, so wait is false for it.
func waitForReport(ctx context.Context, path string, wait bool) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, reportTimeout)
	defer cancel()
	for {
		report, err := readReport(ctx, path)
		var exitErr *exec.ExitError
		if !wait || !errors.As(err, &exitErr) {
			return report, err
		}
		select {
		case <-time.After(reportRetry):
		case <-ctx.Done():
			return "", err
		}
	}
}

// waitForCmdline follows the journal, as the entry is written only after the dump file.
func waitForCmdline(ctx context.Context, path string) string {
	ctx, cancel := context.WithTimeout(ctx, reportTimeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, "journalctl", "--quiet", "--follow", "--lines=1", "--output=cat",
		"--output-fields=COREDUMP_CMDLINE", "COREDUMP_FILENAME="+path)
	pipe, err := cmd.StdoutPipe()
	if err != nil {
		return ""
	}
	if err := cmd.Start(); err != nil {
		return ""
	}
	line, _ := bufio.NewReader(io.LimitReader(pipe, reportMaxBytes)).ReadString('\n')
	cancel()
	_ = cmd.Wait()
	return line
}

// isHelper takes the command line as systemd-coredump quotes it: each argument, or all of it when the process
// replaced its own title, as Chromium's children do.
func isHelper(cmdline string) bool {
	return slices.ContainsFunc(strings.Fields(cmdline), func(arg string) bool {
		return slices.Contains(helperArgs, strings.Trim(arg, `$'"`))
	})
}

// readReport works from the journal entry, so it outlives the dump file itself.
func readReport(ctx context.Context, path string) (string, error) {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	cmd := exec.CommandContext(ctx, "coredumpctl", "info", "--no-pager", "--quiet", "-1", "COREDUMP_FILENAME="+path)
	cmd.WaitDelay = 2 * time.Second
	pipe, err := cmd.StdoutPipe()
	if err != nil {
		return "", err
	}
	if err := cmd.Start(); err != nil {
		return "", err
	}
	out, readErr := io.ReadAll(io.LimitReader(pipe, reportMaxBytes))
	if len(out) == reportMaxBytes {
		cancel()
		_ = cmd.Wait()
		return strings.ToValidUTF8(string(out), ""), nil
	}
	if err := cmd.Wait(); err != nil {
		return "", fmt.Errorf("coredumpctl: %w", err)
	}
	return string(out), readErr
}
