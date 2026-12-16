package network

import (
	"crypto/sha256"
	"fmt"
	"os"
	"path/filepath"
	"syscall"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/yeqown/go-qrcode/v2"
	"github.com/yeqown/go-qrcode/writer/standard"
)

func generateTextQRCode(text string) ([2]string, error) {
	qrc, err := qrcode.New(text)
	if err != nil {
		return [2]string{}, fmt.Errorf("failed to create QR code for text: %w", err)
	}

	pathThemed, pathNormal := textQRCodePaths(text)

	if err := saveQRCodePNG(qrc, pathThemed, standard.WithBgTransparent(), standard.WithFgColorRGBHex("#ffffff")); err != nil {
		return [2]string{}, err
	}
	if err := saveQRCodePNG(qrc, pathNormal); err != nil {
		return [2]string{}, err
	}

	return [2]string{pathThemed, pathNormal}, nil
}

// Write to a temp file and rename into place so the shell's Image never
// observes a partially written PNG.
func saveQRCodePNG(qrc *qrcode.QRCode, path string, opts ...standard.ImageOption) error {
	if err := utils.EnsurePrivateDir(filepath.Dir(path)); err != nil {
		return fmt.Errorf("failed to create QR code dir: %w", err)
	}
	tmpPath := path + ".tmp"
	opts = append(opts, standard.WithBuiltinImageEncoder(standard.PNG_FORMAT))

	f, err := os.OpenFile(tmpPath, os.O_WRONLY|os.O_CREATE|os.O_TRUNC|syscall.O_NOFOLLOW, 0o600)
	if err != nil {
		return fmt.Errorf("failed to create QR code file: %w", err)
	}
	if err := qrc.Save(standard.NewWithWriter(f, opts...)); err != nil {
		os.Remove(tmpPath)
		return fmt.Errorf("failed to save QR code: %w", err)
	}
	if err := os.Rename(tmpPath, path); err != nil {
		os.Remove(tmpPath)
		return fmt.Errorf("failed to move QR code into place: %w", err)
	}
	return nil
}

// Paths are unique per generation, not per text: the library's mask selection
// is non-deterministic, so regenerating the same text produces different
// bytes, and reusing a path lets the shell's URL-keyed pixmap cache serve a
// stale pattern over the new file.
func textQRCodePaths(text string) (themed, normal string) {
	hash := fmt.Sprintf("%x", sha256.Sum256([]byte(text)))[:8]
	nonce := time.Now().UnixNano()
	themed = filepath.Join(qrCodeDir(), fmt.Sprintf("text-%s-%d-themed.png", hash, nonce))
	normal = filepath.Join(qrCodeDir(), fmt.Sprintf("text-%s-%d-normal.png", hash, nonce))
	return
}
