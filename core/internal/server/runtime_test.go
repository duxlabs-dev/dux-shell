package server

import "testing"

func TestPprofAddr(t *testing.T) {
	tests := map[string]string{
		"":               "",
		":6060":          "127.0.0.1:6060",
		"localhost:6060": "localhost:6060",
		"0.0.0.0:6060":   "0.0.0.0:6060",
		"[::1]:6060":     "[::1]:6060",
	}
	for in, want := range tests {
		if got := pprofAddr(in); got != want {
			t.Errorf("pprofAddr(%q) = %q, want %q", in, got, want)
		}
	}
}
