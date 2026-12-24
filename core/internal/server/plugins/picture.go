package plugins

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"mime"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-go/ipc/params"
)

// A picture a sandboxed plugin names by its address, for the shell to show. The shell does
// not load it from there itself: that would be a request from this computer's place in its
// network, to whatever the name leads to. It is fetched here as the plugin's own requests
// are, and the shell is handed the file.

const (
	pictureMaxSize = 8 << 20
	pictureMaxAge  = 72 * time.Hour

	// Well above the 200 items a plugin's launcher page has.
	pictureCacheSize  = 64 << 20
	pictureCacheFiles = 1000

	partialPrefix = "partial-"
)

var pictureTypes = map[string]string{
	"image/png":     ".png",
	"image/jpeg":    ".jpg",
	"image/gif":     ".gif",
	"image/webp":    ".webp",
	"image/avif":    ".avif",
	"image/bmp":     ".bmp",
	"image/svg+xml": ".svg",
}

var sweepPictures sync.Once

// pictureCacheMu keeps a picture from being removed between finding and touching it.
var pictureCacheMu sync.Mutex

func pictureDir() (string, error) {
	cache, err := os.UserCacheDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(cache, "dms", "plugin-pictures"), nil
}

// removeOldPictures drops what was fetched long ago: the directory is a cache.
func removeOldPictures(dir string, now time.Time) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	for _, entry := range entries {
		if info, err := entry.Info(); err == nil && now.Sub(info.ModTime()) > pictureMaxAge {
			_ = os.Remove(filepath.Join(dir, entry.Name()))
		}
	}
}

// MakeRoom removes the files of a directory last used longest ago, until one more of a size
// fits in with the rest.
func MakeRoom(dir string, size, maxSize int64, maxFiles int) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	var files []os.FileInfo
	for _, entry := range entries {
		info, err := entry.Info()
		if err != nil || !info.Mode().IsRegular() || strings.HasPrefix(info.Name(), partialPrefix) {
			continue
		}
		files = append(files, info)
		size += info.Size()
	}
	slices.SortFunc(files, func(a, b os.FileInfo) int { return a.ModTime().Compare(b.ModTime()) })
	for len(files) > 0 && (size > maxSize || len(files) >= maxFiles) {
		_ = os.Remove(filepath.Join(dir, files[0].Name()))
		size -= files[0].Size()
		files = files[1:]
	}
}

// cachedPicture finds a picture fetched before, and marks it as used now.
func cachedPicture(base string) string {
	pictureCacheMu.Lock()
	defer pictureCacheMu.Unlock()
	had, _ := filepath.Glob(base + ".*")
	if len(had) == 0 {
		return ""
	}
	now := time.Now()
	_ = os.Chtimes(had[0], now, now)
	return had[0]
}

// picture returns the file holding the picture at an address, fetching it if it is not
// there yet. The address and every redirect has to stay on the hosts.
func picture(ctx context.Context, rawURL string, hosts []string, dir string, transport http.RoundTripper) (string, error) {
	u, err := url.Parse(rawURL)
	if err != nil {
		return "", errors.New("not a URL")
	}
	if err := checkFetchURL(u, hosts); err != nil {
		return "", err
	}

	sum := sha256.Sum256([]byte(rawURL))
	base := filepath.Join(dir, hex.EncodeToString(sum[:16]))
	if had := cachedPicture(base); had != "" {
		return had, nil
	}

	ctx, cancel := context.WithTimeout(ctx, fetchTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.String(), nil)
	if err != nil {
		return "", errors.New("not a request")
	}
	req.Header.Set("User-Agent", "DuxShell-Plugin/1.0")
	req.Header.Set("Accept", "image/*")

	resp, err := fetchClient(transport, hosts).Do(req)
	if err != nil {
		var urlErr *url.Error
		if errors.As(err, &urlErr) {
			return "", urlErr.Err
		}
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("status %d", resp.StatusCode)
	}
	kind, _, _ := mime.ParseMediaType(resp.Header.Get("Content-Type"))
	ext, ok := pictureTypes[kind]
	if !ok {
		return "", fmt.Errorf("not a picture: %s", kind)
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, pictureMaxSize+1))
	if err != nil {
		return "", err
	}
	if len(data) > pictureMaxSize {
		return "", errors.New("picture too large")
	}

	if err := os.MkdirAll(dir, 0o700); err != nil {
		return "", err
	}
	// Whole or not at all: the shell opens the file as soon as it has the name.
	partial, err := os.CreateTemp(dir, partialPrefix)
	if err != nil {
		return "", err
	}
	_, err = partial.Write(data)
	if closeErr := partial.Close(); err == nil {
		err = closeErr
	}
	if err == nil {
		pictureCacheMu.Lock()
		MakeRoom(dir, int64(len(data)), pictureCacheSize, pictureCacheFiles)
		err = os.Rename(partial.Name(), base+ext)
		pictureCacheMu.Unlock()
	}
	if err != nil {
		_ = os.Remove(partial.Name())
		return "", err
	}
	return base + ext, nil
}

// HandlePicture fetches a picture for a sandboxed plugin and answers with the file it is in.
func HandlePicture(conn *ipc.ConnWriter, req ipc.Request) {
	target, err := params.StringNonEmpty(req.Params, "url")
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	dir, err := pictureDir()
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	sweepPictures.Do(func() { removeOldPictures(dir, time.Now()) })

	path, err := picture(context.Background(), target, grantedHosts(req.Params), dir, fetchTransport)
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	conn.Respond(req.ID, map[string]string{"path": path})
}
