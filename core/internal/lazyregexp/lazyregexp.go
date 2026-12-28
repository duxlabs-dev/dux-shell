package lazyregexp

import (
	"regexp"
	"sync"
)

// New defers compiling to first use: every package-level pattern otherwise runs on each `dms` start, `ipc call` included.
func New(pattern string) func() *regexp.Regexp {
	return sync.OnceValue(func() *regexp.Regexp { return regexp.MustCompile(pattern) })
}
