package main

import (
	"os"

	"github.com/duxlabs-dev/dux-shell/core/internal/umbrielconf"
)

func checkUmbrielInclude(filename string) (IncludeResult, error) {
	targetPath := umbrielconf.DMSFragment(filename)
	var result IncludeResult
	if info, err := os.Stat(targetPath); err == nil && !info.IsDir() {
		result.Exists = true
	}
	targetKey := umbrielconf.CanonicalPath(targetPath)
	umbrielconf.WalkFiles(umbrielconf.MainConfig(), func(path, _ string) {
		if umbrielconf.CanonicalPath(path) == targetKey {
			result.Included = true
		}
	})
	return result, nil
}
