package dgop

import (
	"encoding/base64"
	"encoding/json"
	"os"
	"path/filepath"
	"testing"

	"github.com/duxlabs-dev/dux-gop/models"
	"github.com/stretchr/testify/require"
)

func procWith(t *testing.T, name, content string) (*usageReader, string) {
	root := t.TempDir()
	path := filepath.Join(root, name)
	require.NoError(t, os.WriteFile(path, []byte(content), 0o644))
	return &usageReader{procRoot: root}, path
}

func TestUsageReaderCPUBetweenSamples(t *testing.T) {
	// 200 ticks later: 40 busy, 10 of the rest waiting for a disk.
	r, path := procWith(t, "stat", "cpu  1030 0 510 8140 110 0 0 0 0 0\ncpu0 1030 0 510 8140 110 0 0 0 0 0\n")
	cursor, err := json.Marshal(models.CPUCursorData{Total: []float64{10, 0, 5, 79.9, 1, 0, 0, 0}, Cores: [][]float64{{1}}, Timestamp: 1})
	require.NoError(t, err)

	first, err := r.cpu(base64.RawURLEncoding.EncodeToString(cursor))
	require.NoError(t, err)
	require.InDelta(t, 20, first.Usage, 0.01)

	require.NoError(t, os.WriteFile(path, []byte("cpu  1130 0 510 8240 110 0 0 0 0 0\n"), 0o644))
	second, err := r.cpu(first.Cursor)
	require.NoError(t, err)
	require.InDelta(t, 50, second.Usage, 0.01)
}

func TestUsageReaderMemoryCountsLikeGops(t *testing.T) {
	r, _ := procWith(t, "meminfo", `MemTotal:       16000 kB
MemFree:         2000 kB
MemAvailable:    9000 kB
Buffers:          500 kB
Cached:          6000 kB
SwapCached:        77 kB
Shmem:            700 kB
SReclaimable:     500 kB
SwapTotal:       4000 kB
SwapFree:        3000 kB
GPUReclaim:      1000 kB
`)
	got, err := r.memory()
	require.NoError(t, err)
	require.EqualValues(t, 6700, got.Used)
	require.EqualValues(t, 10000, got.Available)
	require.InDelta(t, 41.875, got.UsedPercent, 0.001)
	require.EqualValues(t, 4000, got.SwapTotal)
	require.EqualValues(t, 3000, got.SwapFree)
}
