package providers

import (
	"fmt"
	"github.com/duxlabs-dev/dux-shell/core/internal/configfrag"
	"github.com/duxlabs-dev/dux-shell/core/internal/xkbcommon"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"

	"github.com/sblinch/kdl-go"
	"github.com/sblinch/kdl-go/document"
)

type NiriKeyBinding struct {
	Mods              []string
	Key               string
	Action            string
	Args              []string
	QuotedArgs        []bool // set where a string arg reads as a number
	Description       string
	HideOnOverlay     bool
	CooldownMs        int
	AllowWhenLocked   bool
	AllowInhibiting   *bool
	Repeat            *bool
	Trigger           string // "" press, "release", "both"
	ReleaseAction     string // set when Trigger is "both"
	ReleaseArgs       []string
	ReleaseQuotedArgs []bool
	PassThrough       *bool
	Source            string
}

const (
	niriTriggerRelease = "release"
	niriTriggerBoth    = "both"
)

type NiriSection struct {
	Name     string
	Keybinds []NiriKeyBinding
	Children []NiriSection
}

type NiriParser struct {
	configDir          string
	modKey             string
	modKeyNested       string
	processedFiles     map[string]bool
	bindMap            map[string]*NiriKeyBinding
	bindOrder          []string
	currentSource      string
	dmsBindsIncluded   bool
	dmsBindsExists     bool
	includeCount       int
	dmsIncludePos      int
	bindsBeforeDMS     int
	bindsAfterDMS      int
	configBindKeys     map[string]bool
	dmsProcessed       bool
	dmsBindMap         map[string]*NiriKeyBinding
	conflictingConfigs map[string]*NiriKeyBinding
}

func parseKDL(data []byte) (*document.Document, error) {
	return kdl.Parse(strings.NewReader(normalizeKDLBraces(quoteLeadingUnderscoreIdents(string(data)))))
}

func normalizeKDLBraces(input string) string {
	var sb strings.Builder
	sb.Grow(len(input))

	var prev byte
	n := len(input)
	for i := 0; i < n; {
		c := input[i]

		switch {
		case c == '"':
			end := findStringEnd(input, i)
			sb.WriteString(input[i:end])
			prev = '"'
			i = end
		case c == '/' && i+1 < n && input[i+1] == '/':
			end := findLineCommentEnd(input, i)
			sb.WriteString(input[i:end])
			prev = '\n'
			i = end
		case c == '/' && i+1 < n && input[i+1] == '*':
			end := findBlockCommentEnd(input, i)
			sb.WriteString(input[i:end])
			prev = '/'
			i = end
		case c == '{' && prev != 0 && !isBraceAdjacentSpace(prev):
			sb.WriteByte(' ')
			sb.WriteByte(c)
			prev = c
			i++
		default:
			sb.WriteByte(c)
			prev = c
			i++
		}
	}

	return sb.String()
}

// quoteLeadingUnderscoreIdents wraps bare KDL identifiers that begin with '_'
// in double quotes. kdl-go rejects '_' as the first character of a bare
// identifier (e.g. the common `_JAVA_AWT_WM_NONREPARENTING "1"` environment
// node), even though niri's own parser and the KDL spec accept it — so without
// this the whole config fails to parse and no keybinds load. Quoting lets
// kdl-go parse it; this is safe because the niri parser only dispatches on
// fixed node/section names (binds, recent-windows, include, ...) that never
// start with '_', so re-quoting such a name cannot change what DMS reads.
// Underscores elsewhere in an identifier (XDG_CURRENT_DESKTOP) are left
// untouched, and underscores inside strings or comments are skipped. Only a
// leading '_' is handled; other start characters kdl-go over-rejects (e.g. '.'
// or '?') do not occur in niri configs.
func quoteLeadingUnderscoreIdents(input string) string {
	var sb strings.Builder
	sb.Grow(len(input))

	var prev byte
	n := len(input)
	for i := 0; i < n; {
		c := input[i]

		switch {
		case c == '"':
			end := findStringEnd(input, i)
			sb.WriteString(input[i:end])
			prev = '"'
			i = end
		case c == '/' && i+1 < n && input[i+1] == '/':
			end := findLineCommentEnd(input, i)
			sb.WriteString(input[i:end])
			prev = '\n'
			i = end
		case c == '/' && i+1 < n && input[i+1] == '*':
			end := findBlockCommentEnd(input, i)
			sb.WriteString(input[i:end])
			prev = ' '
			i = end
		case c == '/' && i+1 < n && input[i+1] == '-':
			// KDL slashdash: /- comments out the next node/value. Keep the
			// marker but treat what follows as a fresh token start, so a
			// slashdashed leading-underscore node (e.g. `/-_FOO "1"`) still
			// gets quoted instead of crashing kdl-go.
			sb.WriteByte('/')
			sb.WriteByte('-')
			prev = ' '
			i += 2
		case c == '_' && isIdentBoundary(prev):
			end := scanBareIdent(input, i)
			sb.WriteByte('"')
			sb.WriteString(input[i:end])
			sb.WriteByte('"')
			prev = '"'
			i = end
		default:
			sb.WriteByte(c)
			prev = c
			i++
		}
	}

	return sb.String()
}

// isIdentBoundary reports whether the previously emitted byte ends a token, so
// that a following '_' starts a fresh bare identifier rather than sitting in
// the middle of one.
func isIdentBoundary(prev byte) bool {
	switch prev {
	case 0, ' ', '\t', '\n', '\r', '{', '}', ';', '=', '(', ')', ',':
		return true
	}
	return false
}

// scanBareIdent returns the index just past the bare identifier starting at
// start, stopping at whitespace or any KDL delimiter.
func scanBareIdent(s string, start int) int {
	n := len(s)
	for i := start; i < n; i++ {
		switch s[i] {
		case ' ', '\t', '\n', '\r', '"', '{', '}', '(', ')', ';', '=', ',', '/', '\\', '<', '>', '[', ']':
			return i
		}
	}
	return n
}

func findStringEnd(s string, start int) int {
	n := len(s)
	for i := start + 1; i < n; {
		switch s[i] {
		case '\\':
			i += 2
		case '"':
			return i + 1
		default:
			i++
		}
	}
	return n
}

func findLineCommentEnd(s string, start int) int {
	for i := start + 2; i < len(s); i++ {
		if s[i] == '\n' {
			return i
		}
	}
	return len(s)
}

func findBlockCommentEnd(s string, start int) int {
	n := len(s)
	depth := 1
	for i := start + 2; i < n && depth > 0; {
		switch {
		case i+1 < n && s[i] == '/' && s[i+1] == '*':
			depth++
			i += 2
		case i+1 < n && s[i] == '*' && s[i+1] == '/':
			depth--
			i += 2
			if depth == 0 {
				return i
			}
		default:
			i++
		}
	}
	return n
}

func isBraceAdjacentSpace(b byte) bool {
	switch b {
	case ' ', '\t', '\n', '\r', '{':
		return true
	}
	return false
}

func NewNiriParser(configDir string) *NiriParser {
	return &NiriParser{
		configDir:          configDir,
		processedFiles:     make(map[string]bool),
		bindMap:            make(map[string]*NiriKeyBinding),
		bindOrder:          []string{},
		currentSource:      "",
		dmsIncludePos:      -1,
		configBindKeys:     make(map[string]bool),
		dmsBindMap:         make(map[string]*NiriKeyBinding),
		conflictingConfigs: make(map[string]*NiriKeyBinding),
	}
}

// Mirrors the modifier spellings in niri-config/src/binds.rs.
var niriModifierNames = map[string]string{
	"mod":              "mod",
	"super":            "super",
	"win":              "super",
	"ctrl":             "ctrl",
	"control":          "ctrl",
	"alt":              "alt",
	"shift":            "shift",
	"iso_level3_shift": "mod5",
	"mod5":             "mod5",
	"iso_level5_shift": "mod3",
	"mod3":             "mod3",
}

// Imply a modifier (niri ModKey::from_keysym) but stay distinct triggers.
// Resolving the names through xkbcommon keeps aliases on the same keysym.
var niriModifierKeysyms = sync.OnceValue(buildNiriModifierKeysyms)

func buildNiriModifierKeysyms() map[uint32]string {
	names := map[string]string{
		"Control_L": "ctrl",
		"Control_R": "ctrl",
		"Shift_L":   "shift",
		"Shift_R":   "shift",
		"Alt_L":     "alt",
		"Alt_R":     "alt",
		"Super_L":   "super",
		"Super_R":   "super",
	}
	mods := make(map[uint32]string, len(names))
	for name, mod := range names {
		if sym := xkbcommon.FromName(name); sym != xkbcommon.NoSymbol {
			mods[sym] = mod
		}
	}
	return mods
}

var niriModifierOrder = []string{"mod", "super", "ctrl", "alt", "shift", "mod5", "mod3"}

func niriCanonicalKeysym(trigger string) string {
	return strings.ToLower(canonicalKeysymName(trigger))
}

func niriModifierKeysym(trigger string) (string, bool) {
	sym := xkbcommon.FromName(trigger)
	if sym == xkbcommon.NoSymbol {
		return "", false
	}
	mod, ok := niriModifierKeysyms()[sym]
	return mod, ok
}

// niri reads a bare name that is no keysym as XF86<name>; names that are keysyms
// of their own keep the XF86 prefix.
func stripNiriXF86Prefix(trigger string) string {
	bare, ok := strings.CutPrefix(trigger, "xf86")
	if !ok || bare == "" || xkbcommon.FromName(bare) != xkbcommon.NoSymbol {
		return trigger
	}
	return bare
}

// niri merges binds by modifier set plus trigger, so Alt+Shift and Shift+Alt are one bind.
func normalizeNiriBindKey(key string) string {
	parts := strings.Split(key, "+")
	for i := range parts {
		parts[i] = strings.ToLower(strings.TrimSpace(parts[i]))
	}
	trigger := stripNiriXF86Prefix(parts[len(parts)-1])

	mods := make(map[string]bool, len(parts))
	var unknown []string
	for _, part := range parts[:len(parts)-1] {
		if mod, ok := niriModifierNames[part]; ok {
			mods[mod] = true
			continue
		}
		if !slices.Contains(unknown, part) {
			unknown = append(unknown, part)
		}
	}

	genericTrigger := false
	if mod, ok := niriModifierNames[trigger]; ok {
		mods[mod] = true
		genericTrigger = true
	} else if mod, ok := niriModifierKeysym(trigger); ok {
		mods[mod] = true
	}

	out := make([]string, 0, len(parts)+1)
	for _, mod := range niriModifierOrder {
		if mods[mod] {
			out = append(out, mod)
		}
	}
	slices.Sort(unknown)
	out = append(out, unknown...)
	if !genericTrigger {
		out = append(out, niriCanonicalKeysym(trigger))
	}
	return strings.Join(out, "+")
}

// Mirrors niri's Key::conflicts_with: Alt also takes Alt_L and Alt_R, which stay distinct.
func niriBindsConflict(a, b string) bool {
	na, nb := normalizeNiriBindKey(a), normalizeNiriBindKey(b)
	if na == nb {
		return true
	}
	if isNiriGenericModifierTrigger(b) {
		a, b, na, nb = b, a, nb, na
	}
	if !isNiriGenericModifierTrigger(a) {
		return false
	}
	trigger := niriTriggerName(b)
	if _, ok := niriModifierKeysym(trigger); !ok {
		return false
	}
	return nb == na+"+"+trigger
}

func isNiriGenericModifierTrigger(key string) bool {
	_, ok := niriModifierNames[niriTriggerName(key)]
	return ok
}

func isNiriModifierTrigger(key string) bool {
	_, keysym := niriModifierKeysym(niriTriggerName(key))
	return keysym || isNiriGenericModifierTrigger(key)
}

func niriTriggerName(key string) string {
	return strings.ToLower(strings.TrimSpace(key[strings.LastIndex(key, "+")+1:]))
}

func isNiriScrollTrigger(key string) bool {
	trigger := niriTriggerName(key)
	return strings.HasPrefix(trigger, "wheelscroll") || strings.HasPrefix(trigger, "touchpadscroll")
}

func isNiriKeyboardTrigger(key string) bool {
	trigger := niriTriggerName(key)
	for _, prefix := range []string{"mouse", "wheelscroll", "touchpadscroll", "tabletstylusbutton"} {
		if strings.HasPrefix(trigger, prefix) {
			return false
		}
	}
	return true
}

func niriBoundActions(bindNode *document.Node) (press, release *document.Node) {
	for _, child := range bindNode.Children {
		switch child.Name.String() {
		case "press":
			if len(child.Children) > 0 {
				press = child.Children[0]
			}
		case "release":
			if len(child.Children) > 0 {
				release = child.Children[0]
			}
		default:
			if press == nil {
				press = child
			}
		}
	}
	return press, release
}

func niriActionNameArgs(actionNode *document.Node) (string, []string, []bool) {
	action := actionNode.Name.String()
	_, intArgs := niriIntArgActions[action]
	var args []string
	var quoted []bool
	for i, arg := range actionNode.Arguments {
		val := arg.ValueString()
		args = append(args, val)
		// niri reads a bare 3 as workspace index 3 but "3" as the workspace named 3.
		if _, isString := arg.Value.(string); intArgs && isString && isNumericArg(val) {
			if quoted == nil {
				quoted = make([]bool, len(actionNode.Arguments))
			}
			quoted[i] = true
		}
	}
	if actionNode.Properties != nil {
		for _, propName := range niriActionPropertyOrder {
			if val, ok := actionNode.Properties.Get(propName); ok {
				args = append(args, propName+"="+val.String())
			}
		}
	}
	return action, args, quoted
}

func (p *NiriParser) Parse() (*NiriSection, error) {
	dmsBindsPath := filepath.Join(p.configDir, "dms", "binds.kdl")
	if _, err := os.Stat(dmsBindsPath); err == nil {
		p.dmsBindsExists = true
	}

	configPath := filepath.Join(p.configDir, "config.kdl")
	section, err := p.parseFile(configPath, "")
	if err != nil {
		return nil, err
	}

	if p.dmsBindsExists && !p.dmsProcessed {
		p.parseDMSBindsDirectly(dmsBindsPath, section)
	}

	section.Keybinds = p.finalizeBinds()
	return section, nil
}

func (p *NiriParser) parseDMSBindsDirectly(dmsBindsPath string, section *NiriSection) {
	data, err := os.ReadFile(dmsBindsPath)
	if err != nil {
		return
	}

	doc, err := parseKDL(data)
	if err != nil {
		return
	}

	prevSource := p.currentSource
	p.currentSource = dmsBindsPath
	baseDir := filepath.Dir(dmsBindsPath)
	p.processNodes(doc.Nodes, section, baseDir)
	p.currentSource = prevSource
	p.dmsProcessed = true
}

func (p *NiriParser) finalizeBinds() []NiriKeyBinding {
	binds := make([]NiriKeyBinding, 0, len(p.bindOrder))
	for _, key := range p.bindOrder {
		if kb, ok := p.bindMap[key]; ok {
			binds = append(binds, *kb)
		}
	}
	return binds
}

func (p *NiriParser) addBind(kb *NiriKeyBinding) {
	key := p.formatBindKey(kb)
	normalizedKey := normalizeNiriBindKey(key)
	isDMSBind := strings.Contains(kb.Source, "dms/binds.kdl")

	if isDMSBind {
		p.dmsBindMap[normalizedKey] = kb
	} else if dmsKeys := p.conflictingKeys(p.dmsBindMap, key, normalizedKey); len(dmsKeys) > 0 {
		p.bindsAfterDMS++
		for _, dmsKey := range dmsKeys {
			p.conflictingConfigs[dmsKey] = kb
		}
		p.configBindKeys[normalizedKey] = true
		return
	} else {
		p.configBindKeys[normalizedKey] = true
	}

	// niri drops every earlier bind the new one conflicts with, not just its exact identity.
	for _, old := range p.conflictingKeys(p.bindMap, key, normalizedKey) {
		if old != normalizedKey {
			delete(p.bindMap, old)
			p.bindOrder = slices.DeleteFunc(p.bindOrder, func(k string) bool { return k == old })
		}
	}

	if _, exists := p.bindMap[normalizedKey]; !exists {
		p.bindOrder = append(p.bindOrder, normalizedKey)
	}
	p.bindMap[normalizedKey] = kb
}

// Only modifier triggers conflict beyond their own identity.
func (p *NiriParser) conflictingKeys(binds map[string]*NiriKeyBinding, key, normalizedKey string) []string {
	var keys []string
	if _, ok := binds[normalizedKey]; ok {
		keys = append(keys, normalizedKey)
	}
	if !isNiriModifierTrigger(key) {
		return keys
	}
	for other, kb := range binds {
		if other != normalizedKey && niriBindsConflict(key, p.formatBindKey(kb)) {
			keys = append(keys, other)
		}
	}
	return keys
}

func (p *NiriParser) formatBindKey(kb *NiriKeyBinding) string {
	parts := make([]string, 0, len(kb.Mods)+1)
	parts = append(parts, kb.Mods...)
	parts = append(parts, kb.Key)
	return strings.Join(parts, "+")
}

func (p *NiriParser) parseFile(filePath, sectionName string) (*NiriSection, error) {
	absPath, err := filepath.Abs(filePath)
	if err != nil {
		return nil, fmt.Errorf("failed to resolve path %s: %w", filePath, err)
	}

	if p.processedFiles[absPath] {
		return &NiriSection{Name: sectionName}, nil
	}
	p.processedFiles[absPath] = true

	data, err := os.ReadFile(absPath)
	if err != nil {
		return nil, fmt.Errorf("failed to read %s: %w", absPath, err)
	}

	doc, err := parseKDL(data)
	if err != nil {
		return nil, fmt.Errorf("failed to parse KDL in %s: %w", absPath, err)
	}

	section := &NiriSection{
		Name: sectionName,
	}

	prevSource := p.currentSource
	p.currentSource = absPath
	baseDir := filepath.Dir(absPath)
	p.processNodes(doc.Nodes, section, baseDir)
	p.currentSource = prevSource

	return section, nil
}

func (p *NiriParser) processNodes(nodes []*document.Node, section *NiriSection, baseDir string) {
	for _, node := range nodes {
		name := node.Name.String()

		switch name {
		case "include":
			p.handleInclude(node, section, baseDir)
		case "input":
			p.handleInput(node)
		case "binds":
			p.extractBinds(node, "")
		case "recent-windows":
			p.handleRecentWindows(node)
		}
	}
}

func (p *NiriParser) handleInput(node *document.Node) {
	for _, child := range node.Children {
		if len(child.Arguments) == 0 {
			continue
		}
		value := strings.Trim(strings.TrimSpace(child.Arguments[0].String()), "\"")
		if value == "" {
			continue
		}
		switch child.Name.String() {
		case "mod-key":
			p.modKey = value
		case "mod-key-nested":
			p.modKeyNested = value
		}
	}
}

func (p *NiriParser) handleInclude(node *document.Node, section *NiriSection, baseDir string) {
	if len(node.Arguments) == 0 {
		return
	}

	includePath := strings.Trim(node.Arguments[0].String(), "\"")
	fullPath := filepath.Join(baseDir, includePath)
	if filepath.IsAbs(includePath) {
		fullPath = includePath
	}
	isDMSInclude := strings.HasSuffix(fullPath, "/dms/binds.kdl")

	p.includeCount++
	if isDMSInclude {
		p.dmsBindsIncluded = true
		p.dmsIncludePos = p.includeCount
		p.bindsBeforeDMS = len(p.bindMap)
		p.dmsProcessed = true
	}

	includedSection, err := p.parseFile(fullPath, "")
	if err != nil {
		return
	}

	section.Children = append(section.Children, includedSection.Children...)
}

func (p *NiriParser) HasDMSBindsIncluded() bool {
	return p.dmsBindsIncluded
}

func (p *NiriParser) handleRecentWindows(node *document.Node) {
	if node.Children == nil {
		return
	}

	for _, child := range node.Children {
		if child.Name.String() != "binds" {
			continue
		}
		p.extractBinds(child, "Alt-Tab")
	}
}

func (p *NiriParser) extractBinds(node *document.Node, subcategory string) {
	if node.Children == nil {
		return
	}

	for _, child := range node.Children {
		kb := p.parseKeybindNode(child, subcategory)
		if kb == nil {
			continue
		}
		p.addBind(kb)
	}
}

func (p *NiriParser) parseKeybindNode(node *document.Node, _ string) *NiriKeyBinding {
	keyCombo := node.Name.String()
	if keyCombo == "" {
		return nil
	}

	mods, key := p.parseKeyCombo(keyCombo)

	var action, trigger, releaseAction string
	var args, releaseArgs []string
	var quotedArgs, releaseQuotedArgs []bool
	pressNode, releaseNode := niriBoundActions(node)
	switch {
	case pressNode != nil && releaseNode != nil:
		trigger = niriTriggerBoth
		action, args, quotedArgs = niriActionNameArgs(pressNode)
		releaseAction, releaseArgs, releaseQuotedArgs = niriActionNameArgs(releaseNode)
	case releaseNode != nil:
		trigger = niriTriggerRelease
		action, args, quotedArgs = niriActionNameArgs(releaseNode)
	case pressNode != nil:
		action, args, quotedArgs = niriActionNameArgs(pressNode)
	}

	var description string
	var hideOnOverlay bool
	var cooldownMs int
	var allowWhenLocked bool
	var allowInhibiting *bool
	var repeat, passThrough *bool
	if node.Properties != nil {
		if val, ok := node.Properties.Get("hotkey-overlay-title"); ok {
			switch val.ValueString() {
			case "null", "":
				hideOnOverlay = true
			default:
				description = val.ValueString()
			}
		}
		if val, ok := node.Properties.Get("cooldown-ms"); ok {
			cooldownMs, _ = strconv.Atoi(val.String())
		}
		if val, ok := node.Properties.Get("allow-when-locked"); ok {
			allowWhenLocked = val.String() == "true"
		}
		if val, ok := node.Properties.Get("allow-inhibiting"); ok {
			v := val.String() == "true"
			allowInhibiting = &v
		}
		if val, ok := node.Properties.Get("repeat"); ok {
			v := val.String() == "true"
			repeat = &v
		}
		if val, ok := node.Properties.Get("pass-through"); ok {
			v := val.String() == "true"
			passThrough = &v
		}
	}

	return &NiriKeyBinding{
		Mods:              mods,
		Key:               key,
		Action:            action,
		Args:              args,
		QuotedArgs:        quotedArgs,
		Description:       description,
		HideOnOverlay:     hideOnOverlay,
		CooldownMs:        cooldownMs,
		AllowWhenLocked:   allowWhenLocked,
		AllowInhibiting:   allowInhibiting,
		Repeat:            repeat,
		Trigger:           trigger,
		ReleaseAction:     releaseAction,
		ReleaseArgs:       releaseArgs,
		ReleaseQuotedArgs: releaseQuotedArgs,
		PassThrough:       passThrough,
		Source:            p.currentSource,
	}
}

func (p *NiriParser) parseKeyCombo(combo string) ([]string, string) {
	parts := strings.Split(combo, "+")

	switch len(parts) {
	case 0:
		return nil, combo
	case 1:
		return nil, parts[0]
	default:
		return parts[:len(parts)-1], parts[len(parts)-1]
	}
}

type NiriParseResult struct {
	Section            *NiriSection
	ModKey             string
	ModKeyNested       string
	DMSBindsIncluded   bool
	DMSStatus          *configfrag.Status
	ConflictingConfigs map[string]*NiriKeyBinding
}

var niriBindsMessages = configfrag.Messages{
	Missing:     "dms/binds.kdl does not exist",
	NotIncluded: "dms/binds.kdl is not included in config.kdl",
	Overridden:  "Some DMS binds may be overridden by config binds",
	Active:      "DMS binds are active",
}

func (p *NiriParser) buildDMSStatus() *configfrag.Status {
	scan := configfrag.IncludeScan{Count: p.includeCount, DMSPosition: p.dmsIncludePos, DMSSeen: p.dmsBindsIncluded}
	status := configfrag.BuildStatus(scan, p.dmsBindsExists, p.bindsAfterDMS, niriBindsMessages)
	return &status
}

func ParseNiriKeys(configDir string) (*NiriParseResult, error) {
	parser := NewNiriParser(configDir)
	section, err := parser.Parse()
	if err != nil {
		return nil, err
	}
	return &NiriParseResult{
		Section:            section,
		ModKey:             parser.modKey,
		ModKeyNested:       parser.modKeyNested,
		DMSBindsIncluded:   parser.HasDMSBindsIncluded(),
		DMSStatus:          parser.buildDMSStatus(),
		ConflictingConfigs: parser.conflictingConfigs,
	}, nil
}
