//go:build !distro_binary

package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestVerifyChecksum(t *testing.T) {
	path := filepath.Join(t.TempDir(), "dms.gz")
	if err := os.WriteFile(path, []byte("dms"), 0o644); err != nil {
		t.Fatal(err)
	}
	const sum = "18c082269e98051b8aa3f8317f3ceced15ed820d5eb9715ee1e4db9df582759b"

	tests := []struct {
		name     string
		checksum string
		wantErr  bool
	}{
		{"matching sha256sum line", sum + "  dms-cli-amd64.gz\n", false},
		{"empty file", "", true},
		{"whitespace only", " \n\t", true},
		{"mismatch", "deadbeef  dms-cli-amd64.gz\n", true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := verifyChecksum(path, []byte(tt.checksum))
			if (err != nil) != tt.wantErr {
				t.Fatalf("verifyChecksum = %v, wantErr %v", err, tt.wantErr)
			}
		})
	}
}
