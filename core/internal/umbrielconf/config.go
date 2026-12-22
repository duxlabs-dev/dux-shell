package umbrielconf

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

func Dir() string {
	return filepath.Join(utils.XDGConfigHome(), "umbriel")
}

func MainConfig() string {
	return filepath.Join(Dir(), "config.toml")
}

func DMSDir() string {
	return filepath.Join(Dir(), "dms")
}

func DMSFragment(name string) string {
	return filepath.Join(DMSDir(), name)
}

func ResolvePath(baseDir, raw string) (string, error) {
	expanded, err := utils.ExpandPath(raw)
	if err != nil {
		return "", err
	}
	if !filepath.IsAbs(expanded) {
		expanded = filepath.Join(baseDir, expanded)
	}
	return filepath.Abs(expanded)
}

const maxIncludeDepth = 32

// CanonicalPath resolves symlinks like std::filesystem::weakly_canonical: existing
// prefixes are resolved, and a missing tail is kept lexically normalized.
func CanonicalPath(path string) string {
	absPath, err := filepath.Abs(path)
	if err != nil {
		absPath = filepath.Clean(path)
	}
	if resolved, err := filepath.EvalSymlinks(absPath); err == nil {
		return resolved
	}
	cur := absPath
	var tail []string
	for {
		parent := filepath.Dir(cur)
		if parent == cur {
			break
		}
		tail = append([]string{filepath.Base(cur)}, tail...)
		cur = parent
		if resolved, err := filepath.EvalSymlinks(cur); err == nil {
			return filepath.Join(append([]string{resolved}, tail...)...)
		}
	}
	return filepath.Clean(absPath)
}

// WalkFiles visits configured files in Umbriel's apply order: includes first in
// list order, then the including file. A file included twice, or through a cycle,
// is visited once, matching Umbriel's duplicate/cycle skip. Includes below
// maxIncludeDepth are skipped, matching Umbriel's include depth limit.
func WalkFiles(filePath string, visit func(absPath, content string)) {
	visited := map[string]bool{}
	var walk func(string, int)
	walk = func(path string, depth int) {
		absPath, err := filepath.Abs(path)
		if err != nil {
			absPath = filepath.Clean(path)
		}
		key := CanonicalPath(absPath)
		if visited[key] {
			return
		}
		visited[key] = true
		data, err := os.ReadFile(absPath)
		if err != nil {
			visit(absPath, "")
			return
		}
		if depth < maxIncludeDepth {
			for _, raw := range IncludeFiles(string(data)) {
				resolved, err := ResolvePath(filepath.Dir(absPath), raw)
				if err == nil {
					walk(resolved, depth+1)
				}
			}
		}
		visit(absPath, string(data))
	}
	walk(filePath, 0)
}

func keySegments(raw string) []string {
	var parts []string
	var quote byte
	escaped := false
	start := 0
	flush := func(end int) {
		part := strings.TrimSpace(raw[start:end])
		if len(part) >= 2 && (part[0] == '"' || part[0] == '\'') && part[len(part)-1] == part[0] {
			if unquoted, _, ok := QuotedString(part, 0); ok {
				part = unquoted
			}
		}
		if part != "" {
			parts = append(parts, part)
		}
	}
	for i := 0; i < len(raw); i++ {
		c := raw[i]
		if quote != 0 {
			if quote == '"' && c == '\\' && !escaped {
				escaped = true
				continue
			}
			if c == quote && !escaped {
				quote = 0
			}
			escaped = false
			continue
		}
		if c == '"' || c == '\'' {
			quote = c
			continue
		}
		if c == '.' {
			flush(i)
			start = i + 1
		}
	}
	flush(len(raw))
	return parts
}

func sameSegments(got []string, want ...string) bool {
	if len(got) != len(want) {
		return false
	}
	for i := range want {
		if got[i] != want[i] {
			return false
		}
	}
	return true
}

// IncludeFiles reads required [include].files first, then optional
// [include.optional].files (or [include] optional.files), matching Umbriel's
// merge order regardless of where each section appears in the file.
func IncludeFiles(content string) []string {
	lines := strings.Split(content, "\n")
	var section []string
	inRoot := true
	var required, optional []string
	for i := 0; i < len(lines); i++ {
		trimmed := strings.TrimSpace(StripComment(lines[i]))
		if trimmed == "" {
			continue
		}
		if strings.HasPrefix(trimmed, "[[") {
			section = nil
			inRoot = false
			continue
		}
		if strings.HasPrefix(trimmed, "[") {
			if end := strings.IndexByte(trimmed, ']'); end > 0 {
				section = keySegments(trimmed[1:end])
			}
			inRoot = false
			continue
		}
		eq := EqualsIndex(trimmed)
		if eq < 0 {
			continue
		}
		key := keySegments(trimmed[:eq])
		var isRequired, isOptional bool
		switch {
		case inRoot:
			isRequired = sameSegments(key, "include", "files")
			isOptional = sameSegments(key, "include", "optional", "files")
		default:
			isRequired = sameSegments(section, "include") && sameSegments(key, "files")
			isOptional = (sameSegments(section, "include", "optional") && sameSegments(key, "files")) ||
				(sameSegments(section, "include") && sameSegments(key, "optional", "files"))
		}
		if !isRequired && !isOptional {
			continue
		}
		value := trimmed[eq+1:]
		for !ArrayComplete(value) && i+1 < len(lines) {
			i++
			value += "\n" + lines[i]
		}
		if isRequired {
			required = append(required, StringArray(value)...)
		} else {
			optional = append(optional, StringArray(value)...)
		}
	}
	return append(required, optional...)
}

func StripComment(line string) string {
	var quote byte
	escaped := false
	for i := 0; i < len(line); i++ {
		c := line[i]
		if quote != 0 {
			if quote == '"' && c == '\\' && !escaped {
				escaped = true
				continue
			}
			if c == quote && !escaped {
				quote = 0
			}
			escaped = false
			continue
		}
		if c == '"' || c == '\'' {
			quote = c
			continue
		}
		if c == '#' {
			return line[:i]
		}
	}
	return line
}

func EqualsIndex(line string) int {
	var quote byte
	escaped := false
	for i := 0; i < len(line); i++ {
		c := line[i]
		if quote != 0 {
			if quote == '"' && c == '\\' && !escaped {
				escaped = true
				continue
			}
			if c == quote && !escaped {
				quote = 0
			}
			escaped = false
			continue
		}
		if c == '"' || c == '\'' {
			quote = c
			continue
		}
		if c == '=' {
			return i
		}
	}
	return -1
}

func ArrayComplete(text string) bool {
	var quote byte
	escaped := false
	comment := false
	depth := 0
	opened := false
	for i := 0; i < len(text); i++ {
		c := text[i]
		if comment {
			if c == '\n' {
				comment = false
			}
			continue
		}
		if quote != 0 {
			if quote == '"' && c == '\\' && !escaped {
				escaped = true
				continue
			}
			if c == quote && !escaped {
				quote = 0
			}
			escaped = false
			continue
		}
		switch c {
		case '"', '\'':
			quote = c
		case '#':
			comment = true
		case '[':
			opened = true
			depth++
		case ']':
			if depth > 0 {
				depth--
			}
			if opened && depth == 0 {
				return true
			}
		}
	}
	return false
}

func SkipSpaceAndComments(text string, i int) int {
	for i < len(text) {
		switch text[i] {
		case ' ', '\t', '\r', '\n':
			i++
		case '#':
			for i < len(text) && text[i] != '\n' {
				i++
			}
		default:
			return i
		}
	}
	return i
}

func StringArray(text string) []string {
	start := strings.IndexByte(text, '[')
	if start < 0 {
		return nil
	}
	var out []string
	i := start + 1
	for i < len(text) {
		i = SkipSpaceAndComments(text, i)
		if i >= len(text) {
			break
		}
		if text[i] == ']' {
			return out
		}
		if text[i] == '"' || text[i] == '\'' {
			value, next, ok := QuotedString(text, i)
			if !ok {
				break
			}
			out = append(out, value)
			i = next
		} else {
			break
		}
		i = SkipSpaceAndComments(text, i)
		if i < len(text) && text[i] == ',' {
			i++
			continue
		}
		if i < len(text) && text[i] == ']' {
			return out
		}
		break
	}
	return out
}

func QuotedString(text string, start int) (string, int, bool) {
	quote := text[start]
	if quote == '\'' {
		end := strings.IndexByte(text[start+1:], '\'')
		if end < 0 {
			return "", start, false
		}
		return text[start+1 : start+1+end], start + 1 + end + 1, true
	}
	escaped := false
	for i := start + 1; i < len(text); i++ {
		c := text[i]
		if c == '"' && !escaped {
			raw := text[start : i+1]
			if value, err := strconv.Unquote(raw); err == nil {
				return value, i + 1, true
			}
			return text[start+1 : i], i + 1, true
		}
		if c == '\\' && !escaped {
			escaped = true
		} else {
			escaped = false
		}
	}
	return "", start, false
}
