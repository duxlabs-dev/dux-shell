package dgop

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strconv"
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-gop/models"
)

const (
	userHZ       = 100
	statFields   = 8
	meminfoBytes = 8192
)

var (
	usage          = &usageReader{procRoot: "/proc"}
	errUsageFormat = errors.New("unexpected format in /proc")
)

// usageReader reads the numbers a bar widget shows from two files it keeps open. gops reads several files per
// core for a sample.
type usageReader struct {
	mu            sync.Mutex
	procRoot      string
	stat, meminfo *os.File
	buf           [meminfoBytes]byte
}

func (r *usageReader) read(f **os.File, name string, limit int) ([]byte, error) {
	if *f == nil {
		opened, err := os.Open(filepath.Join(r.procRoot, name))
		if err != nil {
			return nil, err
		}
		*f = opened
	}
	n, err := (*f).ReadAt(r.buf[:limit], 0)
	if n == 0 {
		return nil, err
	}
	return r.buf[:n], nil
}

// cpu gives the usage since the sample of the cursor, which may come from gops. The new cursor has no cores.
func (r *usageReader) cpu(cursor string) (*models.CPUInfo, error) {
	var prev models.CPUCursorData
	raw, err := base64.RawURLEncoding.DecodeString(cursor)
	if err != nil {
		return nil, err
	}
	if err := json.Unmarshal(raw, &prev); err != nil {
		return nil, err
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	data, err := r.read(&r.stat, "stat", 256)
	if err != nil {
		return nil, err
	}
	line, _, _ := bytes.Cut(data, []byte("\n"))
	fields := bytes.Fields(line)
	if len(fields) <= statFields || len(prev.Total) != statFields {
		return nil, errUsageFormat
	}

	total := make([]float64, statFields)
	var all, idle float64
	for i := range total {
		ticks, err := strconv.ParseUint(string(fields[i+1]), 10, 64)
		if err != nil {
			return nil, err
		}
		total[i] = float64(ticks) / userHZ
		all += total[i] - prev.Total[i]
		if i == 3 || i == 4 {
			idle += total[i] - prev.Total[i]
		}
	}

	info := &models.CPUInfo{}
	if all > 0 {
		info.Usage = min(max(100*(all-idle)/all, 0), 100)
	}
	next, err := json.Marshal(models.CPUCursorData{Total: total, Timestamp: time.Now().UnixMilli()})
	if err != nil {
		return nil, err
	}
	info.Cursor = base64.RawURLEncoding.EncodeToString(next)
	return info, nil
}

// covers leaves memory to gops on ZFS, which keeps its cache outside meminfo.
func (r *usageReader) covers(module, cpuCursor string) bool {
	switch module {
	case "cpu":
		return cpuCursor != ""
	case "memory":
		_, err := os.Stat(filepath.Join(r.procRoot, "spl/kstat/zfs/arcstats"))
		return err != nil
	default:
		return false
	}
}

// memory counts used and available memory the way gops does.
func (r *usageReader) memory() (*models.MemoryInfo, error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	data, err := r.read(&r.meminfo, "meminfo", meminfoBytes)
	if err != nil {
		return nil, err
	}

	info := &models.MemoryInfo{}
	wanted := map[string]*uint64{
		"MemTotal": &info.Total, "MemFree": &info.Free, "MemAvailable": &info.Available, "Buffers": &info.Buffers,
		"Cached": &info.Cached, "SReclaimable": &info.SReclaimable, "Shmem": &info.Shared, "GPUReclaim": &info.GPUReclaim,
		"SwapTotal": &info.SwapTotal, "SwapFree": &info.SwapFree,
	}
	for line := range bytes.Lines(data) {
		key, value, _ := bytes.Cut(line, []byte(":"))
		field := wanted[string(key)]
		if field == nil {
			continue
		}
		number, _, _ := bytes.Cut(bytes.TrimSpace(value), []byte(" "))
		if *field, err = strconv.ParseUint(string(number), 10, 64); err != nil {
			return nil, err
		}
	}
	if info.Total == 0 {
		return nil, errUsageFormat
	}

	freeOrCache := info.Free + info.Cached + info.SReclaimable + info.Buffers
	allocated := info.Total - min(freeOrCache, info.Total)
	switch {
	case freeOrCache > info.Total:
		info.Used = info.Total - info.Free
	case info.GPUReclaim > allocated:
		info.Used = allocated + info.Shared
	default:
		info.Used = allocated - info.GPUReclaim + info.Shared
		info.Available = min(info.Available+info.GPUReclaim, info.Total)
	}
	info.UsedPercent = float64(info.Used) / float64(info.Total) * 100
	return info, nil
}
