package log

import (
	"os"
	"testing"
)

func TestFileLoggerIsPrivate(t *testing.T) {
	t.Setenv("DUXINSTALL_LOG_DIR", t.TempDir())

	logger, err := NewFileLogger()
	if err != nil {
		t.Fatal(err)
	}
	logger.StartListening(nil)
	defer logger.Close()

	info, err := os.Stat(logger.GetLogPath())
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode().Perm() != 0o600 {
		t.Fatalf("log mode = %v, want 0600", info.Mode().Perm())
	}
}
