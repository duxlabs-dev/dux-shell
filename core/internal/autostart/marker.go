package autostart

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

var bootIDPath = "/proc/sys/kernel/random/boot_id"

// Claim records that the entries were started for this compositor instance and reports whether
// this call was the first. The runtime dir can outlive a login under linger, or a reboot where it
// lives on disk, so the marker is keyed by the boot and the instance. Other instances' markers stay,
// since two compositors can run under one runtime dir.
func Claim(runtimeDir, instance string) (bool, error) {
	if runtimeDir == "" {
		return false, errors.New("XDG_RUNTIME_DIR is not set")
	}
	if instance == "" {
		return false, errors.New("no compositor instance to claim autostart for")
	}
	bootID, err := os.ReadFile(bootIDPath)
	if err != nil {
		return false, fmt.Errorf("read boot id: %w", err)
	}
	dir := filepath.Join(runtimeDir, "dms")
	if err := utils.EnsurePrivateDir(dir); err != nil {
		return false, err
	}
	sum := sha256.Sum256([]byte(strings.TrimSpace(string(bootID)) + "\x00" + instance))
	marker := filepath.Join(dir, "autostart-"+hex.EncodeToString(sum[:])[:16])
	f, err := os.OpenFile(marker, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if errors.Is(err, os.ErrExist) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if err := f.Close(); err != nil {
		return false, err
	}

	return true, nil
}
