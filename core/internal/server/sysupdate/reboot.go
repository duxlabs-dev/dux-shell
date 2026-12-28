package sysupdate

import (
	"os"
	"strings"

	"github.com/duxlabs-dev/dux-shell/core/internal/lazyregexp"
)

// Upgrades that only take effect after a reboot: kernels (linux*, kernel*, linux-image-*), systemd, glibc, firmware.
var rebootPackageRe = lazyregexp.New(`^(linux(-[a-z0-9]+)*|linux-image-.*|kernel(-.*)?|systemd(-[a-z]+)?|glibc|libc6|linux-firmware|dracut|mesa)$`)

type RebootInfo struct {
	Recommended bool     `json:"recommended"`
	Packages    []string `json:"packages,omitempty"`
}

func needsReboot(p Package) bool {
	if p.Uninstall || p.Repo == RepoFlatpak || p.Repo == RepoAUR || p.Repo == RepoHomebrew {
		return false
	}
	name := strings.ToLower(p.Name)
	// linux-pam is a userspace library, not a kernel.
	return !strings.HasPrefix(name, "linux-pam") && rebootPackageRe().MatchString(name)
}

func markRebootPackages(pkgs []Package) {
	for i := range pkgs {
		pkgs[i].NeedsReboot = needsReboot(pkgs[i])
	}
}

func rebootPackages(pkgs []Package) []string {
	var out []string
	for _, p := range pkgs {
		if needsReboot(p) {
			out = append(out, p.Name)
		}
	}
	return out
}

func bootID() string {
	data, err := os.ReadFile("/proc/sys/kernel/random/boot_id")
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(data))
}
