package providers

import (
	"bytes"
	"encoding/json"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"

	"github.com/BurntSushi/toml"

	"github.com/duxlabs-dev/dux-shell/core/internal/configfrag"
	"github.com/duxlabs-dev/dux-shell/core/internal/lazyregexp"
	"github.com/duxlabs-dev/dux-shell/core/internal/umbrielconf"
	"github.com/duxlabs-dev/dux-shell/core/internal/windowrules"
)

type UmbrielWindowRule struct {
	ID     string
	Name   string
	Source string
	Fields map[string]any
}

type UmbrielRulesParseResult struct {
	Rules            []UmbrielWindowRule
	DMSRulesIncluded bool
	DMSStatus        *windowrules.DMSRulesStatus
}

var umbrielRuleMetaRegex = lazyregexp.New(`^#\s*@id=(\S*)\s*@name=(.*)$`)

func umbrielDMSRulesPath(configDir string) string {
	return filepath.Join(configDir, "dms", "windowrules.toml")
}

func ParseUmbrielWindowRules(configDir string) (*UmbrielRulesParseResult, error) {
	expandedDir, err := umbrielconf.ResolvePath(configDir, ".")
	if err != nil {
		return nil, err
	}
	mainPath := filepath.Join(expandedDir, "config.toml")
	dmsPath := umbrielDMSRulesPath(expandedDir)
	exists := fileExists(dmsPath)
	dmsKey := umbrielconf.CanonicalPath(dmsPath)

	var rules []UmbrielWindowRule
	included := false
	fileCount := 0
	dmsPosition := 0
	rulesAfterDMS := 0
	seenDMS := false
	externalCounter := 0
	appendRules := func(source string, parsed []UmbrielWindowRule, dms bool) {
		for i := range parsed {
			rule := parsed[i]
			rule.Source = source
			if rule.ID == "" {
				if dms {
					rule.ID = fmt.Sprintf("dms_rule_%d", i)
				} else {
					rule.ID = fmt.Sprintf("rule_%d", externalCounter)
				}
			}
			if !dms {
				externalCounter++
			}
			rules = append(rules, rule)
		}
	}

	umbrielconf.WalkFiles(mainPath, func(path, content string) {
		fileCount++
		isDMS := exists && umbrielconf.CanonicalPath(path) == dmsKey
		if isDMS {
			included = true
			if dmsPosition == 0 {
				dmsPosition = fileCount
			}
		}
		source := filepath.Base(path)
		if isDMS {
			source = "dms/windowrules.toml"
		}
		parsed := parseUmbrielRules(content)
		appendRules(source, parsed, isDMS)
		if isDMS {
			seenDMS = true
		} else if seenDMS {
			rulesAfterDMS += len(parsed)
		}
	})

	if !included {
		if data, err := os.ReadFile(dmsPath); err == nil {
			appendRules("dms/windowrules.toml", parseUmbrielRules(string(data)), true)
		}
	}

	effectiveIncluded := exists && included
	scan := configfrag.NewScan()
	scan.Count = fileCount
	if effectiveIncluded {
		scan.DMSSeen = true
		scan.DMSPosition = dmsPosition
	}
	status := windowrules.DMSRulesStatusFrom(configfrag.BuildStatus(scan, exists, rulesAfterDMS, umbrielRulesMessages))
	return &UmbrielRulesParseResult{
		Rules:            rules,
		DMSRulesIncluded: effectiveIncluded,
		DMSStatus:        status,
	}, nil
}

var umbrielRulesMessages = configfrag.Messages{
	Missing:     "dms/windowrules.toml does not exist",
	NotIncluded: "Add dms/windowrules.toml to [include.optional].files to apply DMS window rules",
	Overridden:  "Some DMS window rules may be overridden by rules later in config.toml",
	Active:      "DMS window rules are included from config.toml",
}

func parseUmbrielRules(content string) []UmbrielWindowRule {
	rules, _, _, err := parseUmbrielFile(content)
	if err == nil {
		return rules
	}
	return parseUmbrielRulesLegacy(content)
}

type umbrielRuleMeta struct {
	id   string
	name string
}

func parseUmbrielFile(content string) ([]UmbrielWindowRule, map[string]any, []string, error) {
	var doc map[string]any
	md, err := toml.Decode(content, &doc)
	if err != nil {
		return nil, nil, nil, err
	}
	metas := extractUmbrielRuleMetadata(content)
	var rules []UmbrielWindowRule
	if rawRules, ok := doc["window_rule"]; ok {
		entries := umbrielRuleMaps(rawRules)
		for i, entry := range entries {
			fields := map[string]any{}
			flattenUmbrielFields(fields, "", entry)
			meta := umbrielRuleMeta{}
			if i < len(metas) {
				meta = metas[i]
			}
			rules = append(rules, UmbrielWindowRule{
				ID:     meta.id,
				Name:   meta.name,
				Fields: fields,
			})
		}
	}
	extras := map[string]any{}
	topOrder := make([]string, 0)
	seen := map[string]bool{}
	for _, key := range md.Keys() {
		if len(key) == 0 {
			continue
		}
		top := key[0]
		if seen[top] {
			continue
		}
		seen[top] = true
		topOrder = append(topOrder, top)
		if top != "window_rule" {
			if value, ok := doc[top]; ok {
				extras[top] = value
			}
		}
	}
	// Empty tables may not appear in md.Keys; keep them too.
	var extraKeys []string
	for key := range doc {
		if key == "window_rule" || seen[key] {
			continue
		}
		extraKeys = append(extraKeys, key)
	}
	sort.Strings(extraKeys)
	for _, key := range extraKeys {
		seen[key] = true
		topOrder = append(topOrder, key)
		extras[key] = doc[key]
	}
	return rules, extras, topOrder, nil
}

func umbrielRuleMaps(value any) []map[string]any {
	switch v := value.(type) {
	case []map[string]any:
		return v
	case []any:
		out := make([]map[string]any, 0, len(v))
		for _, entry := range v {
			if m, ok := entry.(map[string]any); ok {
				out = append(out, m)
			}
		}
		return out
	case map[string]any:
		return []map[string]any{v}
	}
	return nil
}

func flattenUmbrielFields(dst map[string]any, prefix string, value any) {
	switch v := value.(type) {
	case map[string]any:
		if len(v) == 0 && prefix != "" {
			dst[prefix] = map[string]any{}
			return
		}
		for key, child := range v {
			next := key
			if prefix != "" {
				next = prefix + "." + key
			}
			flattenUmbrielFields(dst, next, child)
		}
	case []any:
		allStrings := true
		strs := make([]string, len(v))
		for i, entry := range v {
			s, ok := entry.(string)
			if !ok {
				allStrings = false
				break
			}
			strs[i] = s
		}
		if allStrings {
			dst[prefix] = strs
			return
		}
		dst[prefix] = v
	case []map[string]any:
		dst[prefix] = v
	default:
		if prefix != "" {
			dst[prefix] = value
		}
	}
}

func umbrielWindowRuleHeader(inner string) bool {
	parts := umbrielconf.KeySegments(inner)
	return len(parts) == 1 && parts[0] == "window_rule"
}

func extractUmbrielRuleMetadata(content string) []umbrielRuleMeta {
	lines := strings.Split(content, "\n")
	var metas []umbrielRuleMeta
	pendingID, pendingName := "", ""
	inBasic, inLiteral := false, false
	for _, rawLine := range lines {
		if !inBasic && !inLiteral {
			line := strings.TrimSpace(rawLine)
			if line == "" {
				continue
			}
			if strings.HasPrefix(line, "#") {
				if m := umbrielRuleMetaRegex().FindStringSubmatch(line); m != nil {
					pendingID = m[1]
					pendingName = strings.TrimSpace(m[2])
				}
				continue
			}
			if strings.HasPrefix(line, "[[") {
				inner := strings.TrimPrefix(line, "[[")
				if end := strings.Index(inner, "]]"); end >= 0 {
					inner = inner[:end]
				} else {
					inner = strings.TrimRight(inner, "]")
				}
				if umbrielWindowRuleHeader(inner) {
					metas = append(metas, umbrielRuleMeta{id: pendingID, name: pendingName})
				}
				pendingID, pendingName = "", ""
				continue
			}
			if strings.HasPrefix(line, "[") {
				pendingID, pendingName = "", ""
				continue
			}
		}
		inBasic, inLiteral = scanUmbrielMultilineState(rawLine, inBasic, inLiteral)
	}
	return metas
}

// scanUmbrielMultilineState tracks TOML multiline string state across a line,
// ignoring quote runs inside comments and single-line strings.
func scanUmbrielMultilineState(line string, inBasic, inLiteral bool) (bool, bool) {
	for i := 0; i < len(line); {
		if inBasic {
			if line[i] == '\\' {
				i += 2
				continue
			}
			if strings.HasPrefix(line[i:], `"""`) {
				inBasic = false
				i += 3
				continue
			}
			i++
			continue
		}
		if inLiteral {
			if strings.HasPrefix(line[i:], `'''`) {
				inLiteral = false
				i += 3
				continue
			}
			i++
			continue
		}
		switch line[i] {
		case '#':
			return false, false
		case '"':
			if strings.HasPrefix(line[i:], `"""`) {
				inBasic = true
				i += 3
				continue
			}
			i++
			for i < len(line) {
				if line[i] == '\\' {
					i += 2
					continue
				}
				if line[i] == '"' {
					i++
					break
				}
				i++
			}
		case '\'':
			if strings.HasPrefix(line[i:], `'''`) {
				inLiteral = true
				i += 3
				continue
			}
			i++
			for i < len(line) && line[i] != '\'' {
				i++
			}
			if i < len(line) {
				i++
			}
		default:
			i++
		}
	}
	return inBasic, inLiteral
}

func parseUmbrielRulesLegacy(content string) []UmbrielWindowRule {
	lines := strings.Split(content, "\n")
	var rules []UmbrielWindowRule
	var cur *UmbrielWindowRule
	pendingID, pendingName := "", ""
	active := false
	var stmt string

	flushStmt := func() {
		if stmt == "" {
			return
		}
		if active && cur != nil {
			if key, value, ok := splitUmbrielAssignment(stmt); ok {
				parseUmbrielValue(cur.Fields, key, value)
			}
		}
		stmt = ""
	}
	flushRule := func() {
		flushStmt()
		if cur != nil {
			rules = append(rules, *cur)
			cur = nil
		}
		active = false
	}

	for _, rawLine := range lines {
		rawTrim := strings.TrimSpace(rawLine)
		if stmt == "" && strings.HasPrefix(rawTrim, "#") {
			if m := umbrielRuleMetaRegex().FindStringSubmatch(rawTrim); m != nil {
				pendingID = m[1]
				pendingName = strings.TrimSpace(m[2])
			}
			continue
		}
		code := strings.TrimSpace(umbrielconf.StripComment(rawLine))
		if code == "" {
			continue
		}
		if stmt == "" && strings.HasPrefix(code, "[") {
			flushRule()
			if code == "[[window_rule]]" {
				cur = &UmbrielWindowRule{ID: pendingID, Name: pendingName, Fields: map[string]any{}}
				active = true
				pendingID, pendingName = "", ""
			} else {
				pendingID, pendingName = "", ""
			}
			continue
		}
		if stmt == "" {
			stmt = code
		} else {
			stmt += " " + code
		}
		if umbrielStatementComplete(stmt) {
			flushStmt()
		}
	}
	flushRule()
	return rules
}

func umbrielStatementComplete(stmt string) bool {
	var quote byte
	escaped := false
	depth := 0
	hasEquals := false
	for i := 0; i < len(stmt); i++ {
		c := stmt[i]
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
		case '=':
			if depth == 0 {
				hasEquals = true
			}
		case '[', '{':
			depth++
		case ']', '}':
			if depth > 0 {
				depth--
			}
		}
	}
	return quote == 0 && depth == 0 && hasEquals
}

func splitUmbrielAssignment(stmt string) (string, string, bool) {
	eq := umbrielconf.EqualsIndex(stmt)
	if eq < 0 {
		return "", "", false
	}
	key := strings.Join(umbrielconf.KeySegments(strings.TrimSpace(stmt[:eq])), ".")
	value := strings.TrimSpace(stmt[eq+1:])
	if key == "" || value == "" {
		return "", "", false
	}
	return key, value, true
}

func parseUmbrielValue(fields map[string]any, key, raw string) {
	raw = strings.TrimSpace(raw)
	if strings.HasPrefix(raw, "{") && strings.HasSuffix(raw, "}") {
		inner := strings.TrimSpace(raw[1 : len(raw)-1])
		for _, part := range splitUmbrielTopLevel(inner) {
			if k, v, ok := splitUmbrielAssignment(part); ok {
				parseUmbrielValue(fields, key+"."+k, v)
			}
		}
		return
	}
	if strings.HasPrefix(raw, "[") {
		fields[key] = umbrielconf.StringArray(raw)
		return
	}
	if len(raw) > 0 && (raw[0] == '"' || raw[0] == '\'') {
		if value, _, ok := umbrielconf.QuotedString(raw, 0); ok {
			fields[key] = value
		}
		return
	}
	if raw == "true" {
		fields[key] = true
		return
	}
	if raw == "false" {
		fields[key] = false
		return
	}
	clean := strings.ReplaceAll(raw, "_", "")
	if n, err := strconv.ParseInt(clean, 10, 64); err == nil {
		fields[key] = n
		return
	}
	if f, err := strconv.ParseFloat(clean, 64); err == nil {
		fields[key] = f
		return
	}
	fields[key] = raw
}

func splitUmbrielTopLevel(text string) []string {
	var parts []string
	var quote byte
	escaped := false
	depth := 0
	start := 0
	for i := 0; i < len(text); i++ {
		c := text[i]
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
		case '[', '{':
			depth++
		case ']', '}':
			if depth > 0 {
				depth--
			}
		case ',':
			if depth == 0 {
				parts = append(parts, strings.TrimSpace(text[start:i]))
				start = i + 1
			}
		}
	}
	if tail := strings.TrimSpace(text[start:]); tail != "" {
		parts = append(parts, tail)
	}
	return parts
}

func umbrielBool(fields map[string]any, key string) *bool {
	if v, ok := fields[key].(bool); ok {
		return &v
	}
	return nil
}

func umbrielString(fields map[string]any, key string) string {
	if v, ok := fields[key].(string); ok {
		return v
	}
	return ""
}

func umbrielPattern(fields map[string]any, key string) string {
	switch v := fields[key].(type) {
	case string:
		return v
	case []string:
		if len(v) == 1 {
			return v[0]
		}
		if len(v) > 0 {
			return strings.Join(v, "|")
		}
	}
	return ""
}

func umbrielFloat(fields map[string]any, key string) *float64 {
	switch v := fields[key].(type) {
	case float64:
		return &v
	case int64:
		f := float64(v)
		return &f
	}
	return nil
}

func umbrielInt(fields map[string]any, key string) *int {
	if v, ok := fields[key].(int64); ok {
		n := int(v)
		return &n
	}
	return nil
}

func umbrielInt64(fields map[string]any, key string) (int64, bool) {
	if v, ok := fields[key].(int64); ok {
		return v, true
	}
	return 0, false
}

func umbrielRuleToWindowRule(rule UmbrielWindowRule) windowrules.WindowRule {
	f := rule.Fields
	match := windowrules.MatchCriteria{
		AppID:              umbrielPattern(f, "match.app_id"),
		Title:              umbrielPattern(f, "match.title"),
		IsFloating:         umbrielBool(f, "match.is_floating"),
		IsFocused:          umbrielBool(f, "match.is_focused"),
		Fullscreen:         umbrielBool(f, "match.is_fullscreen"),
		Pinned:             umbrielBool(f, "match.is_pinned"),
		IsWindowCastTarget: umbrielBool(f, "match.is_cast_target"),
		AtStartup:          umbrielBool(f, "match.at_startup"),
		Content:            umbrielString(f, "match.content_type"),
		XdgTag:             umbrielPattern(f, "match.xdg_tag"),
		Modal:              umbrielBool(f, "match.is_dialog"),
	}
	actions := windowrules.Actions{
		Opacity:              umbrielFloat(f, "opacity"),
		OpenFloating:         umbrielBool(f, "default_floating"),
		OpenMaximized:        umbrielBool(f, "default_maximize"),
		OpenMaximizedToEdges: umbrielBool(f, "default_maximize_to_edges"),
		OpenFullscreen:       umbrielBool(f, "default_fullscreen"),
		OpenFocused:          umbrielBool(f, "default_focused"),
		CornerRadius:         umbrielInt(f, "corner_radius"),
		BackgroundBlur:       umbrielBool(f, "blur"),
		FocusOnActivate:      umbrielBool(f, "focus_on_activate"),
		ConfinePointer:       umbrielBool(f, "confine_pointer"),
	}
	if out := umbrielString(f, "default_output"); out != "" {
		actions.OpenOnOutput = windowrules.OutputList{out}
	}
	switch v := f["default_workspace"].(type) {
	case int64:
		actions.OpenOnWorkspace = strconv.FormatInt(v, 10)
	case string:
		actions.OpenOnWorkspace = v
	}
	if v := umbrielFloat(f, "default_scrolling_extent"); v != nil {
		actions.DefaultColumnWidth = "proportion " + strconv.FormatFloat(*v, 'g', -1, 64)
	} else if v, ok := f["default_scrolling_extent_px"].(int64); ok {
		actions.DefaultColumnWidth = "fixed " + strconv.FormatInt(v, 10)
	}
	if w, okW := umbrielInt64(f, "default_floating_size_px.width"); okW {
		if h, okH := umbrielInt64(f, "default_floating_size_px.height"); okH {
			actions.SizeWidth = "fixed " + strconv.FormatInt(w, 10)
			actions.SizeHeight = "fixed " + strconv.FormatInt(h, 10)
		}
	} else if w := umbrielFloat(f, "default_floating_size.width"); w != nil {
		if h := umbrielFloat(f, "default_floating_size.height"); h != nil {
			actions.SizeWidth = "proportion " + strconv.FormatFloat(*w, 'g', -1, 64)
			actions.SizeHeight = "proportion " + strconv.FormatFloat(*h, 'g', -1, 64)
		}
	}
	if shadow, ok := f["shadow"].(bool); ok {
		noShadow := !shadow
		actions.NoShadow = &noShadow
	}
	if blk, ok := f["block_capture"].(bool); ok && blk {
		actions.BlockOutFrom = "screencast"
		actions.BlockOutKind = "hide"
	}
	if pin := umbrielBool(f, "default_pinned"); pin != nil {
		actions.Pin = pin
	}
	if x, ok := umbrielInt64(f, "default_position.x"); ok {
		v := int(x)
		actions.DefaultFloatingX = &v
	}
	if y, ok := umbrielInt64(f, "default_position.y"); ok {
		v := int(y)
		actions.DefaultFloatingY = &v
	}
	if anchor := umbrielString(f, "default_position.anchor"); anchor != "" {
		actions.DefaultFloatingRelativeTo = strings.ReplaceAll(anchor, "_", "-")
	} else if actions.DefaultFloatingX != nil || actions.DefaultFloatingY != nil {
		actions.DefaultFloatingRelativeTo = "center"
	}
	return windowrules.WindowRule{
		ID:            rule.ID,
		Name:          rule.Name,
		Enabled:       true,
		Source:        rule.Source,
		MatchCriteria: match,
		Actions:       actions,
		RawFields:     cloneUmbrielFields(rule.Fields),
	}
}

func cloneUmbrielFields(fields map[string]any) map[string]any {
	if len(fields) == 0 {
		return nil
	}
	out := make(map[string]any, len(fields))
	for key, value := range fields {
		out[key] = value
	}
	return out
}

func normalizeRawFields(raw map[string]any) map[string]any {
	out := map[string]any{}
	for key, value := range raw {
		normalized := normalizeRawValue(value)
		if nested, ok := normalized.(map[string]any); ok && len(nested) > 0 {
			flattenUmbrielFields(out, key, nested)
			continue
		}
		out[key] = normalized
	}
	return out
}

func normalizeRawValue(value any) any {
	switch v := value.(type) {
	case int:
		return int64(v)
	case float64:
		if v == math.Trunc(v) && v >= math.MinInt64 && v <= math.MaxInt64 {
			return int64(v)
		}
		return v
	case []any:
		allStrings := true
		strs := make([]string, len(v))
		for i, entry := range v {
			s, ok := entry.(string)
			if !ok {
				allStrings = false
				break
			}
			strs[i] = s
		}
		if allStrings {
			return strs
		}
		out := make([]any, len(v))
		for i, entry := range v {
			out[i] = normalizeRawValue(entry)
		}
		return out
	case []string, []map[string]any, bool, string, int64:
		return v
	case map[string]any:
		out := make(map[string]any, len(v))
		for key, child := range v {
			out[key] = normalizeRawValue(child)
		}
		return out
	default:
		return value
	}
}

func ConvertUmbrielRulesToWindowRules(rules []UmbrielWindowRule) []windowrules.WindowRule {
	result := make([]windowrules.WindowRule, 0, len(rules))
	for _, rule := range rules {
		result = append(result, umbrielRuleToWindowRule(rule))
	}
	return result
}

type UmbrielWritableProvider struct {
	configDir   string
	rawByID     map[string]map[string]any
	extraTables map[string]any
	extraOrder  []string
}

func NewUmbrielWritableProvider(configDir string) *UmbrielWritableProvider {
	return &UmbrielWritableProvider{configDir: configDir, rawByID: map[string]map[string]any{}}
}

func (p *UmbrielWritableProvider) Name() string { return "umbriel" }

func (p *UmbrielWritableProvider) GetOverridePath() string {
	return umbrielDMSRulesPath(p.configDir)
}

func (p *UmbrielWritableProvider) EnsureWritable() error { return nil }

func (p *UmbrielWritableProvider) SetRule(rule windowrules.WindowRule) error {
	return windowrules.Set(p, rule)
}

func (p *UmbrielWritableProvider) RemoveRule(id string) error {
	return windowrules.Remove(p, id)
}

func (p *UmbrielWritableProvider) ReorderRules(ids []string) error {
	return windowrules.Reorder(p, ids)
}

func (p *UmbrielWritableProvider) GetRuleSet() (*windowrules.RuleSet, error) {
	result, err := ParseUmbrielWindowRules(p.configDir)
	if err != nil {
		return nil, err
	}
	return &windowrules.RuleSet{
		Title:            "Umbriel Window Rules",
		Provider:         "umbriel",
		Rules:            ConvertUmbrielRulesToWindowRules(result.Rules),
		DMSRulesIncluded: result.DMSRulesIncluded,
		DMSStatus:        result.DMSStatus,
	}, nil
}

func (p *UmbrielWritableProvider) LoadDMSRules() ([]windowrules.WindowRule, error) {
	rulesPath := p.GetOverridePath()
	data, err := os.ReadFile(rulesPath)
	if os.IsNotExist(err) {
		return []windowrules.WindowRule{}, nil
	}
	if err != nil {
		return nil, err
	}
	parsed, extras, order, parseErr := parseUmbrielFile(string(data))
	if parseErr != nil {
		parsed = parseUmbrielRulesLegacy(string(data))
		extras, order = nil, nil
	}
	p.rawByID = map[string]map[string]any{}
	p.extraTables = extras
	p.extraOrder = order
	rules := make([]windowrules.WindowRule, 0, len(parsed))
	for i := range parsed {
		rule := parsed[i]
		rule.Source = "dms/windowrules.toml"
		if rule.ID == "" {
			rule.ID = fmt.Sprintf("dms_rule_%d", i)
		}
		p.rawByID[rule.ID] = rule.Fields
		rules = append(rules, umbrielRuleToWindowRule(rule))
	}
	return rules, nil
}

var umbrielModeledKeys = map[string]bool{
	"match.app_id": true, "match.title": true, "match.is_floating": true,
	"match.is_focused": true, "match.is_fullscreen": true, "match.is_pinned": true,
	"match.is_cast_target": true, "match.at_startup": true, "match.content_type": true,
	"match.xdg_tag": true, "match.is_dialog": true,
	"opacity": true, "default_floating": true, "default_maximize": true,
	"default_maximize_to_edges": true, "default_fullscreen": true, "default_focused": true,
	"default_pinned": true, "default_output": true, "default_workspace": true, "default_scrolling_extent": true,
	"default_scrolling_extent_px": true, "default_floating_size.width": true,
	"default_floating_size.height": true, "default_floating_size_px.width": true,
	"default_floating_size_px.height": true, "corner_radius": true, "shadow": true,
	"blur": true, "block_capture": true, "focus_on_activate": true, "confine_pointer": true,
	"default_position.x": true, "default_position.y": true, "default_position.anchor": true,
}

var umbrielContextWarningRegexes = []func() *regexp.Regexp{
	lazyregexp.New(`^ignoring window_rule\[\d+\]\.default_scratchpad \(unknown scratchpad '.*'\)$`),
	lazyregexp.New(`^ignoring window_rule\[\d+\]\.(border_effect|window_effect|backdrop_effect) \(unknown effect '.*'\)$`),
}

func isAllowedUmbrielContextWarning(message string) bool {
	for _, compile := range umbrielContextWarningRegexes {
		if compile().MatchString(message) {
			return true
		}
	}
	return false
}

type umbrielValidationDiagnostic struct {
	Severity string `json:"severity"`
	Message  string `json:"message"`
}

type umbrielValidationResult struct {
	Valid       bool                          `json:"valid"`
	Diagnostics []umbrielValidationDiagnostic `json:"diagnostics"`
}

func evaluateUmbrielValidation(diagnostics []umbrielValidationDiagnostic, valid bool) error {
	var rejected []string
	for _, diagnostic := range diagnostics {
		if diagnostic.Severity == "warning" && isAllowedUmbrielContextWarning(diagnostic.Message) {
			continue
		}
		message := diagnostic.Message
		if diagnostic.Severity != "" {
			message = diagnostic.Severity + ": " + message
		}
		rejected = append(rejected, message)
	}
	if len(rejected) > 0 {
		return fmt.Errorf("umbriel rejected window rules: %s", strings.Join(rejected, "; "))
	}
	if !valid && len(diagnostics) == 0 {
		return fmt.Errorf("umbriel rejected window rules")
	}
	return nil
}

// Overridden in tests to exercise validation failures without requiring the compositor binary.
var validateUmbrielWindowRulesFile = func(path string) error {
	bin, err := exec.LookPath("umbriel")
	if err != nil {
		return nil
	}
	var stdout, stderr bytes.Buffer
	cmd := exec.Command(bin, "config", "validate", "--json", "-c", path)
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	runErr := cmd.Run()
	var result umbrielValidationResult
	if decodeErr := json.Unmarshal(bytes.TrimSpace(stdout.Bytes()), &result); decodeErr != nil {
		message := strings.TrimSpace(stderr.String())
		if message == "" {
			message = strings.TrimSpace(stdout.String())
		}
		if message == "" && runErr != nil {
			message = runErr.Error()
		}
		if runErr != nil {
			return fmt.Errorf("umbriel rejected window rules: %s", message)
		}
		return nil
	}
	return evaluateUmbrielValidation(result.Diagnostics, result.Valid)
}

func umbrielWriteTarget(path string) string {
	info, err := os.Lstat(path)
	if err != nil || info.Mode()&os.ModeSymlink == 0 {
		return path
	}
	if resolved, err := filepath.EvalSymlinks(path); err == nil {
		return resolved
	}
	link, err := os.Readlink(path)
	if err != nil {
		return path
	}
	if !filepath.IsAbs(link) {
		link = filepath.Join(filepath.Dir(path), link)
	}
	return link
}

func (p *UmbrielWritableProvider) WriteDMSRules(rules []windowrules.WindowRule) error {
	rulesPath := p.GetOverridePath()
	target := umbrielWriteTarget(rulesPath)
	dir := filepath.Dir(target)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	var body []string
	wroteRules := false
	writeRules := func() {
		for _, rule := range rules {
			raw := p.rawByID[rule.ID]
			if len(raw) == 0 && len(rule.RawFields) > 0 {
				raw = normalizeRawFields(rule.RawFields)
			}
			body = append(body, formatUmbrielRule(rule, raw)...)
		}
		wroteRules = true
	}
	for _, key := range p.extraOrder {
		if key == "window_rule" {
			if !wroteRules {
				writeRules()
			}
			continue
		}
		value, ok := p.extraTables[key]
		if !ok {
			continue
		}
		body = append(body, formatUmbrielExtra(key, value)...)
	}
	if !wroteRules {
		writeRules()
	}
	seenOrder := map[string]bool{}
	for _, key := range p.extraOrder {
		seenOrder[key] = true
	}
	var remaining []string
	for key := range p.extraTables {
		if !seenOrder[key] {
			remaining = append(remaining, key)
		}
	}
	sort.Strings(remaining)
	for _, key := range remaining {
		body = append(body, formatUmbrielExtra(key, p.extraTables[key])...)
	}
	lines := []string{
		"# DMS Window Rules - managed by Dux Modular Shell",
		"# Do not edit manually; changes may be overwritten",
		"",
	}
	lines = append(lines, body...)
	tmp, err := os.CreateTemp(dir, filepath.Base(target)+".*.tmp")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	defer os.Remove(tmpName)
	if _, err := tmp.Write([]byte(strings.Join(lines, "\n"))); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Chmod(0o644); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	if err := validateUmbrielWindowRulesFile(tmpName); err != nil {
		return err
	}
	return os.Rename(tmpName, target)
}

func formatUmbrielKeyPath(parts []string) string {
	formatted := make([]string, len(parts))
	for i, part := range parts {
		formatted[i] = formatUmbrielKey(part)
	}
	return strings.Join(formatted, ".")
}

func formatUmbrielTableBody(prefix []string, fields map[string]any) []string {
	keys := make([]string, 0, len(fields))
	for key := range fields {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	var lines []string
	for _, key := range keys {
		parts := append(append([]string{}, prefix...), key)
		switch v := fields[key].(type) {
		case map[string]any:
			if len(v) == 0 {
				lines = append(lines, formatUmbrielKeyPath(parts)+" = {}")
				continue
			}
			lines = append(lines, formatUmbrielTableBody(parts, v)...)
		default:
			lines = append(lines, formatUmbrielKeyPath(parts)+" = "+formatUmbrielValue(v))
		}
	}
	return lines
}

func formatUmbrielExtra(key string, value any) []string {
	keyParts := []string{key}
	switch v := value.(type) {
	case []map[string]any:
		var lines []string
		for _, entry := range v {
			lines = append(lines, "[["+formatUmbrielKeyPath(keyParts)+"]]")
			lines = append(lines, formatUmbrielTableBody(nil, entry)...)
			lines = append(lines, "")
		}
		return lines
	case map[string]any:
		lines := []string{"[" + formatUmbrielKeyPath(keyParts) + "]"}
		lines = append(lines, formatUmbrielTableBody(nil, v)...)
		lines = append(lines, "")
		return lines
	default:
		return []string{formatUmbrielKeyPath(keyParts) + " = " + formatUmbrielValue(v), ""}
	}
}

type umbrielSizePair struct {
	proportion bool
	width      float64
	height     float64
}

func parseRawUmbrielFloatingSize(fields map[string]any) (umbrielSizePair, bool) {
	if w, okW := fields["default_floating_size_px.width"].(int64); okW {
		if h, okH := fields["default_floating_size_px.height"].(int64); okH {
			return umbrielSizePair{proportion: false, width: float64(w), height: float64(h)}, true
		}
	}
	if w := umbrielFloat(fields, "default_floating_size.width"); w != nil {
		if h := umbrielFloat(fields, "default_floating_size.height"); h != nil {
			return umbrielSizePair{proportion: true, width: *w, height: *h}, true
		}
	}
	return umbrielSizePair{}, false
}

func hasUmbrielFloatingSizeKey(raw map[string]any) bool {
	for key := range raw {
		if strings.HasPrefix(key, "default_floating_size") {
			return true
		}
	}
	return false
}

func parseActionUmbrielFloatingSize(a windowrules.Actions) (umbrielSizePair, bool) {
	if a.SizeWidth == "" || a.SizeHeight == "" {
		return umbrielSizePair{}, false
	}
	w, okW := parseUmbrielSize(a.SizeWidth)
	h, okH := parseUmbrielSize(a.SizeHeight)
	if !okW || !okH || w.proportion != h.proportion {
		return umbrielSizePair{}, false
	}
	return umbrielSizePair{proportion: w.proportion, width: w.value, height: h.value}, true
}

func sameUmbrielFloatingSize(a, b umbrielSizePair) bool {
	return a.proportion == b.proportion && a.width == b.width && a.height == b.height
}

func formatUmbrielRule(rule windowrules.WindowRule, raw map[string]any) []string {
	a := rule.Actions
	columnSize, hasColumnSize := parseUmbrielSize(a.DefaultColumnWidth)
	newFloatingSize, hasFloatingSize := parseActionUmbrielFloatingSize(a)
	rawFloatingSize, hasRawFloatingSize := parseRawUmbrielFloatingSize(raw)
	hasPosition := a.DefaultFloatingX != nil && a.DefaultFloatingY != nil

	fields := map[string]any{}
	rawSizeFields := map[string]any{}
	for k, v := range raw {
		if strings.HasPrefix(k, "default_floating_size") {
			rawSizeFields[k] = v
			continue
		}
		modeled := umbrielModeledKeys[k]
		if !modeled {
			fields[k] = v
		}
	}
	add := func(key string, value any) {
		fields[key] = value
	}
	addString := func(key, value string) {
		if value != "" {
			fields[key] = value
		}
	}
	addBool := func(key string, value *bool) {
		if value != nil {
			fields[key] = *value
		}
	}
	m := rule.MatchCriteria
	addString("match.app_id", m.AppID)
	addString("match.title", m.Title)
	addBool("match.is_floating", m.IsFloating)
	addBool("match.is_focused", m.IsFocused)
	addBool("match.is_fullscreen", m.Fullscreen)
	addBool("match.is_pinned", m.Pinned)
	addBool("match.is_cast_target", m.IsWindowCastTarget)
	addBool("match.at_startup", m.AtStartup)
	addString("match.content_type", m.Content)
	addString("match.xdg_tag", m.XdgTag)
	addBool("match.is_dialog", m.Modal)

	if a.Opacity != nil {
		add("opacity", *a.Opacity)
	}
	addBool("default_floating", a.OpenFloating)
	addBool("default_maximize", a.OpenMaximized)
	addBool("default_maximize_to_edges", a.OpenMaximizedToEdges)
	addBool("default_fullscreen", a.OpenFullscreen)
	addBool("default_focused", a.OpenFocused)
	addBool("default_pinned", a.Pin)
	if len(a.OpenOnOutput) > 0 && a.OpenOnOutput[0] != "" {
		add("default_output", a.OpenOnOutput[0])
	}
	if a.OpenOnWorkspace != "" {
		rawName, rawString := raw["default_workspace"].(string)
		n, err := strconv.Atoi(a.OpenOnWorkspace)
		canonicalInt := err == nil && strconv.Itoa(n) == a.OpenOnWorkspace
		keepName := rawString && rawName == a.OpenOnWorkspace
		if canonicalInt && !keepName {
			add("default_workspace", int64(n))
		} else {
			add("default_workspace", a.OpenOnWorkspace)
		}
	}
	if hasColumnSize {
		if columnSize.proportion {
			add("default_scrolling_extent", columnSize.value)
		} else {
			add("default_scrolling_extent_px", int64(columnSize.value))
		}
	}
	switch {
	case hasFloatingSize && hasRawFloatingSize && sameUmbrielFloatingSize(newFloatingSize, rawFloatingSize):
		// Effective size is unchanged: keep both representations, including a less-preferred fraction.
		for k, v := range rawSizeFields {
			fields[k] = v
		}
	case hasFloatingSize:
		if newFloatingSize.proportion {
			add("default_floating_size.width", newFloatingSize.width)
			add("default_floating_size.height", newFloatingSize.height)
		} else {
			for k, v := range rawSizeFields {
				if !strings.HasPrefix(k, "default_floating_size_px.") {
					fields[k] = v
				}
			}
			add("default_floating_size_px.width", int64(newFloatingSize.width))
			add("default_floating_size_px.height", int64(newFloatingSize.height))
		}
	// Raw fields sent back without a size mean it was cleared.
	case len(rule.RawFields) == 0 || hasUmbrielFloatingSizeKey(rule.RawFields):
		for k, v := range rawSizeFields {
			fields[k] = v
		}
	}
	if a.CornerRadius != nil {
		add("corner_radius", int64(*a.CornerRadius))
	}
	if a.NoShadow != nil {
		add("shadow", !*a.NoShadow)
	}
	if a.BackgroundBlur != nil {
		add("blur", *a.BackgroundBlur)
	} else if a.NoBlur != nil {
		add("blur", !*a.NoBlur)
	}
	rawBlockCapture, hasRawBlockCapture := raw["block_capture"].(bool)
	if a.BlockOutFrom != "" || a.BlockOutKind == "hide" {
		add("block_capture", true)
	} else if hasRawBlockCapture && !rawBlockCapture {
		add("block_capture", false)
	}
	addBool("focus_on_activate", a.FocusOnActivate)
	addBool("confine_pointer", a.ConfinePointer)
	if hasPosition {
		parts := []string{
			fmt.Sprintf("x = %d", *a.DefaultFloatingX),
			fmt.Sprintf("y = %d", *a.DefaultFloatingY),
		}
		if a.DefaultFloatingRelativeTo != "" {
			parts = append(parts, fmt.Sprintf("anchor = %q", strings.ReplaceAll(a.DefaultFloatingRelativeTo, "-", "_")))
		}
		fields["default_position"] = rawTOML("{" + strings.Join(parts, ", ") + "}")
	}

	lines := []string{fmt.Sprintf("# @id=%s @name=%s", rule.ID, strings.ReplaceAll(rule.Name, "\n", " ")), "[[window_rule]]"}
	keys := make([]string, 0, len(fields))
	for key := range fields {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	for _, key := range keys {
		lines = append(lines, key+" = "+formatUmbrielValue(fields[key]))
	}
	lines = append(lines, "")
	return lines
}

type umbrielSize struct {
	proportion bool
	value      float64
}

func parseUmbrielSize(text string) (umbrielSize, bool) {
	parts := strings.Fields(strings.TrimSpace(text))
	if len(parts) == 2 {
		if parts[0] == "proportion" {
			f, err := strconv.ParseFloat(parts[1], 64)
			return umbrielSize{proportion: true, value: f}, err == nil
		}
		if parts[0] == "fixed" {
			f, err := strconv.ParseFloat(parts[1], 64)
			return umbrielSize{proportion: false, value: f}, err == nil
		}
	}
	if f, err := strconv.ParseFloat(strings.TrimSpace(text), 64); err == nil {
		return umbrielSize{proportion: false, value: f}, true
	}
	return umbrielSize{}, false
}

// rawTOML marks a value already formatted as TOML, such as an inline table.
type rawTOML string

func tomlQuote(value string) string {
	var b strings.Builder
	b.WriteByte('"')
	for _, r := range value {
		switch r {
		case '\\':
			b.WriteString("\\\\")
		case '"':
			b.WriteString("\\\"")
		case '\b':
			b.WriteString("\\b")
		case '\t':
			b.WriteString("\\t")
		case '\n':
			b.WriteString("\\n")
		case '\f':
			b.WriteString("\\f")
		case '\r':
			b.WriteString("\\r")
		default:
			if r < 0x20 || r == 0x7f {
				fmt.Fprintf(&b, "\\u%04X", r)
			} else {
				b.WriteRune(r)
			}
		}
	}
	b.WriteByte('"')
	return b.String()
}

func formatUmbrielKey(key string) string {
	if key != "" {
		bare := true
		for _, r := range key {
			if !((r >= 'A' && r <= 'Z') || (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9') || r == '_' || r == '-') {
				bare = false
				break
			}
		}
		if bare {
			return key
		}
	}
	return tomlQuote(key)
}

func formatUmbrielValue(value any) string {
	switch v := value.(type) {
	case rawTOML:
		return string(v)
	case bool:
		if v {
			return "true"
		}
		return "false"
	case int:
		return strconv.Itoa(v)
	case int64:
		return strconv.FormatInt(v, 10)
	case float64:
		if math.IsNaN(v) {
			return "nan"
		}
		if math.IsInf(v, 1) {
			return "inf"
		}
		if math.IsInf(v, -1) {
			return "-inf"
		}
		formatted := strconv.FormatFloat(v, 'g', -1, 64)
		if !strings.ContainsAny(formatted, ".eE") {
			formatted += ".0"
		}
		return formatted
	case string:
		return tomlQuote(v)
	case []string:
		parts := make([]string, 0, len(v))
		for _, item := range v {
			parts = append(parts, tomlQuote(item))
		}
		return "[" + strings.Join(parts, ", ") + "]"
	case []any:
		parts := make([]string, 0, len(v))
		for _, item := range v {
			parts = append(parts, formatUmbrielValue(item))
		}
		return "[" + strings.Join(parts, ", ") + "]"
	case []map[string]any:
		parts := make([]string, 0, len(v))
		for _, item := range v {
			parts = append(parts, formatUmbrielValue(item))
		}
		return "[" + strings.Join(parts, ", ") + "]"
	case map[string]any:
		keys := make([]string, 0, len(v))
		for key := range v {
			keys = append(keys, key)
		}
		sort.Strings(keys)
		parts := make([]string, 0, len(keys))
		for _, key := range keys {
			parts = append(parts, formatUmbrielKey(key)+" = "+formatUmbrielValue(v[key]))
		}
		return "{" + strings.Join(parts, ", ") + "}"
	default:
		encoded, err := toml.Marshal(map[string]any{"v": value})
		if err == nil {
			trimmed := strings.TrimSpace(string(encoded))
			if strings.HasPrefix(trimmed, "v = ") {
				return strings.TrimPrefix(trimmed, "v = ")
			}
		}
		return fmt.Sprintf("%v", v)
	}
}
