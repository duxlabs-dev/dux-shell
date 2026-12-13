package network

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/duxlabs-dev/dux-shell/core/internal/lazyregexp"
	"github.com/duxlabs-dev/dux-shell/core/internal/qrcode"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

// qrCodeDir is private to the user: a WiFi QR code carries the network password.
func qrCodeDir() string {
	if dir := os.Getenv("XDG_RUNTIME_DIR"); dir != "" {
		return filepath.Join(dir, utils.AppDirName, "qrcode")
	}
	return filepath.Join(utils.XDGCacheHome(), utils.AppDirName, "qrcode")
}

func FormatWiFiQRString(securityType, ssid, password string) string {
	return qrcode.WiFiString(securityType, ssid, password, false)
}

func qrCodePaths(ssid string) (themed, normal string) {
	safe := sanitizeSSIDForPath(ssid)
	themed = filepath.Join(qrCodeDir(), fmt.Sprintf("wifi-%s-themed.png", safe))
	normal = filepath.Join(qrCodeDir(), fmt.Sprintf("wifi-%s-normal.png", safe))
	return
}

func isValidQRCodePath(path string) bool {
	clean := filepath.Clean(path)
	return filepath.Dir(clean) == qrCodeDir() && strings.HasSuffix(clean, ".png")
}

var safePathChar = lazyregexp.New(`[^a-zA-Z0-9_-]`)

func sanitizeSSIDForPath(ssid string) string {
	return safePathChar().ReplaceAllString(ssid, "_")
}

var iwdVerbatimSSID = lazyregexp.New(`^[a-zA-Z0-9 _-]+$`)

func iwdConfigPath(ssid string) string {
	switch {
	case iwdVerbatimSSID().MatchString(ssid):
		return fmt.Sprintf("/var/lib/iwd/%s.psk", ssid)
	default:
		return fmt.Sprintf("/var/lib/iwd/=%x.psk", []byte(ssid))
	}
}

func parseIWDPassphrase(data string) (string, error) {
	inSecurity := false
	for line := range strings.SplitSeq(data, "\n") {
		line = strings.TrimSpace(line)
		switch {
		case line == "[Security]":
			inSecurity = true
		case strings.HasPrefix(line, "["):
			inSecurity = false
		case inSecurity && strings.HasPrefix(line, "Passphrase="):
			return strings.TrimPrefix(line, "Passphrase="), nil
		}
	}
	return "", fmt.Errorf("no passphrase found in iwd config")
}
