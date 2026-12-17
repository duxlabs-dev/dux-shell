package coredump

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

const (
	debuginfodConfigDir = "/etc/debuginfod"
	symbolsTimeout      = 3 * time.Minute
	maxCoreSize         = 2 << 30
)

var (
	errNoDebuginfod = errors.New("debuginfod is not available")
	stackFrame      = regexp.MustCompile(`^#\d+\s+(0x[0-9a-f]+)(?: (.+))?$`)
)

// debuginfodURLs reads the config too: login shells export it, but dms may not be started from one.
func debuginfodURLs(configDir string) string {
	if urls := strings.TrimSpace(os.Getenv("DEBUGINFOD_URLS")); urls != "" {
		return urls
	}
	var urls []string
	files, _ := filepath.Glob(filepath.Join(configDir, "*.urls"))
	for _, path := range files {
		if data, err := os.ReadFile(path); err == nil {
			urls = append(urls, strings.Fields(string(data))...)
		}
	}
	return strings.Join(urls, " ")
}

func availableDebuginfod() string {
	if _, err := exec.LookPath("eu-stack"); err != nil {
		return ""
	}
	return debuginfodURLs(debuginfodConfigDir)
}

// Symbols looks up the frames of a stored dump with downloaded debug symbols. Only one lookup runs at a time.
func (m *Manager) Symbols(ctx context.Context, id string) (Symbols, error) {
	if m.debuginfod == "" {
		return Symbols{}, errNoDebuginfod
	}
	if !m.isStored(id) {
		return Symbols{}, errUnknownCrash
	}
	ctx, cancel := context.WithTimeout(ctx, symbolsTimeout)
	defer cancel()
	m.replaceSymbolsCancel(cancel)

	core, err := unpackCore(ctx, filepath.Join(m.dir, id))
	if err != nil {
		return Symbols{}, err
	}
	defer core.Close()
	cmd := exec.CommandContext(ctx, "eu-stack", "--source", "--core=/proc/self/fd/3")
	cmd.ExtraFiles = []*os.File{core}
	cmd.Env = append(os.Environ(), "DEBUGINFOD_URLS="+m.debuginfod)
	cmd.WaitDelay = 2 * time.Second
	out, err := cmd.Output()
	if ctx.Err() != nil {
		return Symbols{}, ctx.Err()
	}
	// It also fails when only some of the frames could be read.
	if err != nil && len(out) == 0 {
		return Symbols{}, fmt.Errorf("eu-stack: %w", err)
	}
	return Symbols{Frames: parseStack(string(out))}, nil
}

func (m *Manager) CancelSymbols() {
	m.replaceSymbolsCancel(nil)
}

func (m *Manager) replaceSymbolsCancel(cancel context.CancelFunc) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.symbolsCancel != nil {
		m.symbolsCancel()
	}
	m.symbolsCancel = cancel
}

// unpackCore returns an already unlinked file, so a dump of gigabytes cannot be left behind.
func unpackCore(ctx context.Context, path string) (_ *os.File, err error) {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	// Not the temp dir, which is often in memory.
	dir := filepath.Join(utils.XDGCacheHome(), "dms")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, err
	}
	core, err := os.CreateTemp(dir, "core-*")
	if err != nil {
		return nil, err
	}
	defer func() {
		if err != nil {
			_ = core.Close()
		}
	}()
	if err := os.Remove(core.Name()); err != nil {
		return nil, err
	}

	cmd := exec.CommandContext(ctx, "coredumpctl", "dump", "--quiet", "-1", "COREDUMP_FILENAME="+path)
	cmd.WaitDelay = 2 * time.Second
	pipe, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	if err := cmd.Start(); err != nil {
		return nil, err
	}
	size, copyErr := io.Copy(core, io.LimitReader(pipe, maxCoreSize+1))
	if copyErr != nil || size > maxCoreSize {
		cancel()
		_ = cmd.Wait()
		if copyErr != nil {
			return nil, copyErr
		}
		return nil, errors.New("core dump is too large")
	}
	if err := cmd.Wait(); err != nil {
		return nil, fmt.Errorf("coredumpctl: %w", err)
	}
	return core, nil
}

// parseStack returns the frames by address, or none when no debug symbols were found for any of them.
func parseStack(out string) map[string]Symbol {
	frames := map[string]Symbol{}
	hasSource := false
	address := ""
	for line := range strings.Lines(out) {
		line = strings.TrimRight(line, "\n")
		if match := stackFrame.FindStringSubmatch(line); match != nil {
			address = match[1]
			frames[address] = Symbol{Name: match[2]}
			continue
		}
		if source := strings.TrimSpace(line); address != "" && source != "" && strings.HasPrefix(line, " ") {
			frames[address] = Symbol{Name: frames[address].Name, Source: source}
			hasSource = true
		}
		address = ""
	}
	if !hasSource {
		return map[string]Symbol{}
	}
	return frames
}
