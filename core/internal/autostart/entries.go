// Package autostart decides who starts the XDG autostart entries and selects them when DMS does.
package autostart

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

const (
	maxEntrySize     = 64 << 10
	conditionTimeout = 5 * time.Second
	// conditionBudget caps all start condition checks of one Select; later ones count as not met.
	conditionBudget = 10 * time.Second
)

// Entry is an autostart entry ready to launch. Command is an argv, never a shell string.
type Entry struct {
	ID               string   `json:"id"`
	Name             string   `json:"name"`
	WorkingDirectory string   `json:"workingDirectory"`
	Command          []string `json:"command"`
}

func DefaultDirs() []string {
	dirs := []string{filepath.Join(utils.XDGConfigHome(), "autostart")}
	configDirs := os.Getenv("XDG_CONFIG_DIRS")
	if configDirs == "" {
		configDirs = "/etc/xdg"
	}
	for dir := range strings.SplitSeq(configDirs, ":") {
		if filepath.IsAbs(dir) {
			dirs = append(dirs, filepath.Join(dir, "autostart"))
		}
	}
	return dirs
}

func CurrentDesktops() []string {
	var desktops []string
	for d := range strings.SplitSeq(os.Getenv("XDG_CURRENT_DESKTOP"), ":") {
		if d != "" {
			desktops = append(desktops, d)
		}
	}
	return desktops
}

// Select returns the entries that should start in this session, sorted by file name. A file name
// found in an earlier dir shadows the later ones even when it is skipped, so Hidden=true in the
// user's dir disables the system entry.
func Select(dirs []string, currentDesktops []string, lookPath func(string) (string, error)) []Entry {
	ctx, cancel := context.WithTimeout(context.Background(), conditionBudget)
	defer cancel()
	seen := map[string]bool{}
	entries := []Entry{}
	for _, dir := range dirs {
		files, err := os.ReadDir(dir)
		if err != nil {
			continue
		}
		for _, f := range files {
			// Like the generator: the suffix matches in any case, but only a lowercase one is cut off the id.
			name := f.Name()
			if strings.HasPrefix(name, ".") || !strings.HasSuffix(strings.ToLower(name), ".desktop") {
				continue
			}
			id := strings.TrimSuffix(name, ".desktop")
			if seen[id] {
				continue
			}
			seen[id] = true
			entry, err := loadEntry(ctx, filepath.Join(dir, name), id, currentDesktops, lookPath)
			if err != nil {
				log.Debugf("autostart: skipping %s: %v", id, err)
				continue
			}
			entries = append(entries, entry)
		}
	}
	slices.SortFunc(entries, func(a, b Entry) int { return strings.Compare(a.ID, b.ID) })
	return entries
}

// Keys systemd's xdg-autostart generator parses as strings. Each keeps its first value, and a bad
// escape in any of them drops the entry.
var stringKeys = []string{
	"Type", "Name", "Exec", "TryExec", "Path",
	"AutostartCondition", "X-KDE-autostart-condition", "X-GNOME-Autostart-Phase",
}

func loadEntry(ctx context.Context, path, id string, currentDesktops []string, lookPath func(string) (string, error)) (Entry, error) {
	raw, err := readDesktopEntry(path)
	if err != nil {
		return Entry{}, err
	}
	str := map[string]string{}
	for _, key := range stringKeys {
		if values := raw[key]; len(values) > 0 {
			if str[key], err = unescapeString(values[0]); err != nil {
				return Entry{}, fmt.Errorf("%s: %w", key, err)
			}
		}
	}
	hidden, err := parseBool(raw["Hidden"])
	if err != nil {
		return Entry{}, err
	}
	skip, err := parseBool(raw["X-systemd-skip"])
	if err != nil {
		return Entry{}, err
	}
	_, phased := str["X-GNOME-Autostart-Phase"]
	onlyShowIn, notShowIn := first(raw["OnlyShowIn"]), first(raw["NotShowIn"])

	switch {
	case str["Type"] != "Application":
		return Entry{}, errors.New("not an application")
	case hidden:
		return Entry{}, errors.New("hidden")
	case skip:
		return Entry{}, errors.New("skipped by X-systemd-skip")
	case onlyShowIn != "" && !intersects(onlyShowIn, currentDesktops):
		return Entry{}, errors.New("not shown in this desktop")
	case intersects(notShowIn, currentDesktops):
		return Entry{}, errors.New("hidden in this desktop")
	// GNOME starts phased entries itself, so systemd adds GNOME to their NotShowIn.
	case phased && slices.Contains(currentDesktops, "GNOME"):
		return Entry{}, errors.New("started by GNOME")
	case str["TryExec"] != "" && !executable(str["TryExec"], lookPath):
		return Entry{}, errors.New("missing TryExec binary")
	}

	command, err := parseExec(first(raw["Exec"]))
	if err != nil {
		return Entry{}, err
	}
	if !executable(command[0], lookPath) {
		return Entry{}, errors.New("missing Exec binary")
	}
	if !conditionHolds(ctx, "gnome-systemd-autostart-condition", str["AutostartCondition"], lookPath) ||
		!conditionHolds(ctx, "kde-systemd-start-condition", str["X-KDE-autostart-condition"], lookPath) {
		return Entry{}, errors.New("start condition not met")
	}
	return Entry{
		ID:               id,
		Name:             str["Name"],
		WorkingDirectory: str["Path"],
		Command:          command,
	}, nil
}

// conditionHolds runs a desktop's start condition checker the way the generator's ExecCondition does.
// Without the checker installed the generator writes no condition, so the entry starts.
func conditionHolds(ctx context.Context, checker, condition string, lookPath func(string) (string, error)) bool {
	if condition == "" {
		return true
	}
	bin, err := lookPath(checker)
	if err != nil {
		return true
	}
	if ctx.Err() != nil {
		return false
	}
	ctx, cancel := context.WithTimeout(ctx, conditionTimeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, bin, "--condition", condition)
	cmd.WaitDelay = 500 * time.Millisecond
	return cmd.Run() == nil
}

func readDesktopEntry(path string) (map[string][]string, error) {
	// O_NONBLOCK keeps a FIFO named *.desktop from blocking the open.
	f, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	fi, err := f.Stat()
	if err != nil {
		return nil, err
	}
	if !fi.Mode().IsRegular() {
		return nil, errors.New("not a regular file")
	}
	data, err := io.ReadAll(io.LimitReader(f, maxEntrySize+1))
	if err != nil {
		return nil, err
	}
	if len(data) > maxEntrySize {
		return nil, errors.New("file too large")
	}

	keys := map[string][]string{}
	inEntry := false
	scanner := bufio.NewScanner(bytes.NewReader(data))
	scanner.Buffer(make([]byte, 0, 4096), maxEntrySize+1)
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" || line[0] == '#' {
			continue
		}
		if line[0] == '[' {
			inEntry = line == "[Desktop Entry]"
			continue
		}
		key, value, ok := strings.Cut(line, "=")
		key = strings.TrimSpace(key)
		if !inEntry || !ok {
			continue
		}
		keys[key] = append(keys[key], strings.TrimSpace(value))
	}
	return keys, scanner.Err()
}

func first(values []string) string {
	if len(values) == 0 {
		return ""
	}
	return values[0]
}

// parseBool reads a boolean like systemd does: the last value wins and an unknown one is an error.
func parseBool(values []string) (bool, error) {
	result := false
	for _, v := range values {
		switch strings.ToLower(v) {
		case "1", "yes", "y", "true", "t", "on":
			result = true
		case "0", "no", "n", "false", "f", "off":
			result = false
		default:
			return false, fmt.Errorf("invalid boolean %q", v)
		}
	}
	return result, nil
}

func intersects(list string, desktops []string) bool {
	for item := range strings.SplitSeq(list, ";") {
		if item != "" && slices.Contains(desktops, item) {
			return true
		}
	}
	return false
}

// executable checks a TryExec or Exec binary like the generator: a bare name is looked up in PATH,
// any other relative path is rejected.
func executable(name string, lookPath func(string) (string, error)) bool {
	if !filepath.IsAbs(name) {
		if strings.Contains(name, "/") {
			return false
		}
		_, err := lookPath(name)
		return err == nil
	}
	fi, err := os.Stat(name)
	return err == nil && fi.Mode().IsRegular() && fi.Mode().Perm()&0o111 != 0
}

func unescapeString(s string) (string, error) {
	if !strings.Contains(s, `\`) {
		return s, nil
	}
	var b strings.Builder
	for i := 0; i < len(s); i++ {
		if s[i] != '\\' {
			b.WriteByte(s[i])
			continue
		}
		i++
		if i == len(s) {
			return "", errors.New("trailing backslash")
		}
		switch s[i] {
		case 's':
			b.WriteByte(' ')
		case 'n':
			b.WriteByte('\n')
		case 't':
			b.WriteByte('\t')
		case 'r':
			b.WriteByte('\r')
		case '\\':
			b.WriteByte('\\')
		default:
			return "", fmt.Errorf("undefined escape \\%c", s[i])
		}
	}
	return b.String(), nil
}

// parseExec turns an Exec value into an argv the way systemd's autostart generator does. Words are
// split with shell-like quoting and then C-unescaped. In the arguments, field codes standing as a
// whole word are dropped, %% becomes %, any other % is kept as is, and ~ expands to the home dir.
func parseExec(value string) ([]string, error) {
	s, err := unescapeString(value)
	if err != nil {
		return nil, err
	}
	words := splitExec(s)
	argv := make([]string, 0, len(words))
	for i, word := range words {
		word, err := cunescape(word)
		if err != nil {
			return nil, err
		}
		switch {
		case i == 0:
			argv = append(argv, word)
		case !fieldCodes[word]:
			argv = append(argv, expandHome(strings.ReplaceAll(word, "%%", "%")))
		}
	}
	if len(argv) == 0 || argv[0] == "" {
		return nil, errors.New("empty Exec")
	}
	return argv, nil
}

var fieldCodes = map[string]bool{
	"%f": true, "%F": true, "%u": true, "%U": true, "%d": true, "%D": true, "%n": true,
	"%N": true, "%i": true, "%c": true, "%k": true, "%v": true, "%m": true,
}

// splitExec splits like systemd's extract_first_word in relaxed unquote mode: single and double
// quotes both quote, a backslash takes the next byte literally even inside quotes, and an
// unterminated quote or a trailing backslash ends the word.
func splitExec(s string) []string {
	var words []string
	var cur strings.Builder
	inWord := false
	var quote byte
	for i := 0; i < len(s); i++ {
		c := s[i]
		switch {
		case c == '\\':
			inWord = true
			if i+1 < len(s) {
				i++
				cur.WriteByte(s[i])
			}
		case quote != 0:
			if c == quote {
				quote = 0
			} else {
				cur.WriteByte(c)
			}
		case c == '\'' || c == '"':
			quote = c
			inWord = true
		case strings.IndexByte(" \t\n\r", c) >= 0:
			if inWord {
				words = append(words, cur.String())
				cur.Reset()
				inWord = false
			}
		default:
			cur.WriteByte(c)
			inWord = true
		}
	}
	if inWord {
		words = append(words, cur.String())
	}
	return words
}

// cunescape undoes C escapes like systemd's cunescape, which the generator applies to every word.
func cunescape(s string) (string, error) {
	if !strings.Contains(s, `\`) {
		return s, nil
	}
	var b strings.Builder
	for s != "" {
		switch {
		case s[0] != '\\':
			b.WriteByte(s[0])
			s = s[1:]
			continue
		case strings.HasPrefix(s, `\s`):
			b.WriteByte(' ')
			s = s[2:]
			continue
		case strings.HasPrefix(s, `\'`), strings.HasPrefix(s, `\"`):
			b.WriteByte(s[1])
			s = s[2:]
			continue
		}
		value, multibyte, tail, err := strconv.UnquoteChar(s, 0)
		if err != nil || value == 0 {
			return "", errors.New("invalid escape in Exec")
		}
		if multibyte {
			b.WriteRune(value)
		} else {
			b.WriteByte(byte(value))
		}
		s = tail
	}
	return b.String(), nil
}

func expandHome(word string) string {
	if word != "~" && !strings.HasPrefix(word, "~/") {
		return word
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return word
	}
	return home + word[1:]
}
