package iconfolders

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"

	"github.com/duxlabs-dev/dux-go/atomicfile"
	"github.com/duxlabs-dev/dux-shell/core/internal/lazyregexp"
)

// buildKeyVersion changes whenever ownKey's inputs change, so no earlier key can match.
const buildKeyVersion = 2

var fingerprintHex = lazyregexp.New(`^[0-9a-f]{64}$`)

// executableState covers DMS and its linked dux-icons engine.
var executableState = sync.OnceValue(func() string {
	path, err := os.Executable()
	if err != nil {
		return ""
	}
	return path + "\x00" + fileState(path)
})

func fileState(path string) string {
	info, err := os.Stat(path)
	if err != nil {
		return "-"
	}
	return strconv.FormatInt(info.Size(), 10) + ":" + strconv.FormatInt(info.ModTime().UnixNano(), 10)
}

// ownKey digests DMS options, colors, and the running binary for the self-built pack.
func (o *Options) ownKey() string {
	colors, err := os.ReadFile(filepath.Join(o.StateDir, "dms-colors.json"))
	if err != nil {
		return ""
	}
	// Every exported field, so a field added later is covered without a change here.
	opts, err := json.Marshal(o)
	if err != nil {
		return ""
	}
	sum := sha256.New()
	for _, part := range []string{strconv.Itoa(buildKeyVersion), executableState(), o.selfBuiltEngine().salt(), string(opts), string(colors)} {
		fmt.Fprintf(sum, "%d\x00%s", len(part), part)
	}
	return hex.EncodeToString(sum.Sum(nil)[:16])
}

// builtKey is the key of a build that took own and reported fingerprint, or "" when either is missing.
func builtKey(own, fingerprint string) string {
	if own == "" || !fingerprintHex().MatchString(fingerprint) {
		return ""
	}
	return own + "-" + fingerprint
}

// unchangedSince reports whether prev matches today's inputs and is still on disk.
func (o *Options) unchangedSince(prev State, own string) bool {
	if own == "" || !strings.HasPrefix(prev.Key, own+"-") || !o.unchanged(prev) {
		return false
	}
	fp, err := o.selfBuiltEngine().fingerprint()
	return err == nil && prev.Key == builtKey(own, strings.TrimSpace(fp))
}

// unchanged reports whether prev is the self-built pack in this icons dir, still there as it was committed.
func (o *Options) unchanged(prev State) bool {
	return prev.Base == SelfBuilt && prev.Applied != "" && prev.Dir == filepath.Join(o.IconsDir, prev.Applied) &&
		isGenerated(prev.Dir) && hasBare(prev.Dir) == prev.Bare
}

func readPrevState(stateDir string) State {
	if stateDir == "" {
		return State{}
	}
	var state State
	data, err := os.ReadFile(filepath.Join(stateDir, prevStateFile))
	if err != nil {
		return State{}
	}
	if json.Unmarshal(data, &state) != nil || state.Base != SelfBuilt || state.Applied != appliedName(state.Base, state.Inputs) {
		return State{}
	}
	return state
}

func writePrevState(stateDir string, state State) {
	if stateDir == "" {
		return
	}
	data, err := json.Marshal(state)
	if err != nil {
		return
	}
	_ = atomicfile.WriteFileMkdir(filepath.Join(stateDir, prevStateFile), append(data, '\n'), 0o644, 0o755)
}
