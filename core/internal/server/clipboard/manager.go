package clipboard

import (
	"bytes"
	"cmp"
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"image"
	_ "image/gif"
	_ "image/jpeg"
	_ "image/png"
	"io"
	"math"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"runtime/debug"
	"slices"
	"strings"
	"sync/atomic"
	"syscall"
	"time"
	"unicode/utf8"

	"hash/fnv"

	"github.com/fsnotify/fsnotify"
	"github.com/godbus/dbus/v5"
	_ "golang.org/x/image/bmp"
	_ "golang.org/x/image/tiff"
	_ "golang.org/x/image/webp"

	bolt "go.etcd.io/bbolt"
	berrors "go.etcd.io/bbolt/errors"

	wlclient "github.com/duxlabs-dev/dux-go/wayland/client"
	"github.com/duxlabs-dev/dux-go/wayland/ext_data_control"
	"github.com/duxlabs-dev/dux-go/wlclipboard"
	clipboardstore "github.com/duxlabs-dev/dux-shell/core/internal/clipboard"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/proto/virtual_keyboard"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/wlcontext"
)

var errEntryNotFound = errors.New("entry not found")

// These mime types won't be stored in history
var sensitiveMimeTypes = []string{
	"x-kde-passwordManagerHint",
}

func NewManager(wlCtx wlcontext.WaylandContext, config Config) (*Manager, error) {
	display := wlCtx.Display()
	dbPath, err := clipboardstore.GetDBPath()
	if err != nil {
		return nil, fmt.Errorf("failed to get db path: %w", err)
	}

	configPath, _ := getConfigPath()

	db, err := openDB(dbPath)
	if err != nil {
		return nil, fmt.Errorf("failed to open db: %w", err)
	}

	m := &Manager{
		config:         config,
		db:             db,
		configPath:     configPath,
		display:        display,
		wlCtx:          wlCtx,
		stopChan:       make(chan struct{}),
		dirty:          make(chan struct{}, 1),
		offerMimeTypes: make(map[any][]string),
		dbPath:         dbPath,
	}

	if !config.Disabled {
		if err := wlCtx.PostAndWait(m.setupRegistry); err != nil {
			db.Close()
			return nil, err
		}
	}

	m.notifierWg.Add(1)
	go m.notifier()

	go m.watchConfig()

	if err := m.migrateHashes(); err != nil {
		log.Errorf("Failed to migrate hashes: %v", err)
	}

	strayMaxAge := strayFileMaxAge
	if !config.Disabled {
		if config.ClearAtStartup {
			if err := m.clearHistoryInternal(); err != nil {
				log.Errorf("Failed to clear history at startup: %v", err)
			}
			strayMaxAge = 0
		}

		if config.AutoClearDays > 0 {
			if err := m.clearOldEntries(config.AutoClearDays); err != nil {
				log.Errorf("Failed to clear old entries: %v", err)
			}
		}
	}
	m.pruneStore(strayMaxAge)
	cleanupExpiredDragFiles(dragTempDir())

	m.alive = true
	m.updateState()

	if !config.Disabled {
		err := wlCtx.PostAndWait(func() error {
			m.syncTracking()
			return nil
		})
		if err != nil {
			m.Close()
			return nil, fmt.Errorf("failed to enable clipboard tracking: %w", err)
		}
	}

	return m, nil
}

func openDB(path string) (*bolt.DB, error) {
	db, err := tryOpenDB(path)
	if err == nil {
		return db, nil
	}
	if errors.Is(err, berrors.ErrTimeout) {
		return nil, err
	}

	log.Errorf("Clipboard db corrupted, salvaging readable entries: %v", err)

	salvagePath := path + ".salvage"
	os.Remove(salvagePath)
	// chunked commits keep entries copied before the first unreadable page
	if salvageErr := compactInto(path, salvagePath, 64<<10); salvageErr != nil {
		log.Warnf("Clipboard db salvage stopped early: %v", salvageErr)
	}

	corruptPath := path + ".corrupt"
	os.Remove(corruptPath)
	if renameErr := os.Rename(path, corruptPath); renameErr != nil {
		os.Remove(salvagePath)
		return nil, err
	}
	// pruneStore ages it out from the salvage, not from the db's last write
	salvagedAt := time.Now()
	if err := os.Chtimes(corruptPath, salvagedAt, salvagedAt); err != nil {
		log.Warnf("Failed to timestamp corrupt clipboard db: %v", err)
	}

	os.Rename(salvagePath, path)

	db, err = tryOpenDB(path)
	if err == nil {
		return db, nil
	}

	os.Remove(path)
	return tryOpenDB(path)
}

// bbolt reports corrupted pages by panicking (internal/common/verify.go), not
// by returning errors, so every db touchpoint recovers and converts to error.
func recoverDBPanic(err *error) {
	r := recover()
	if r == nil {
		return
	}
	*err = fmt.Errorf("clipboard db panic: %v", r)
}

// a pgid past the mmap end faults instead of panicking; only recoverable while armed
func armDBFaultPanics() func() {
	prev := debug.SetPanicOnFault(true)
	return func() { debug.SetPanicOnFault(prev) }
}

func tryOpenDB(path string) (db *bolt.DB, err error) {
	defer func() {
		r := recover()
		if r == nil {
			return
		}
		if db != nil {
			db.Close()
		}
		db, err = nil, fmt.Errorf("clipboard db panic: %v", r)
	}()
	defer armDBFaultPanics()()

	db, err = bolt.Open(path, 0o600, &bolt.Options{
		Timeout: 1 * time.Second,
	})
	if err != nil {
		return nil, err
	}

	err = db.Update(func(tx *bolt.Tx) error {
		_, err := tx.CreateBucketIfNotExists([]byte("clipboard"))
		return err
	})
	if err != nil {
		db.Close()
		return nil, err
	}

	err = db.View(func(tx *bolt.Tx) error {
		b := tx.Bucket([]byte("clipboard"))
		if b == nil {
			return nil
		}
		return b.ForEach(func(k, v []byte) error { return nil })
	})
	if err != nil {
		db.Close()
		return nil, err
	}

	return db, nil
}

func (m *Manager) dbUpdate(fn func(tx *bolt.Tx) error) (err error) {
	defer recoverDBPanic(&err)
	defer armDBFaultPanics()()
	return m.db.Update(fn)
}

func (m *Manager) dbView(fn func(tx *bolt.Tx) error) (err error) {
	defer recoverDBPanic(&err)
	defer armDBFaultPanics()()
	return m.db.View(fn)
}

func (m *Manager) post(fn func()) {
	m.wlCtx.Post(fn)
}

func (m *Manager) setupRegistry() error {
	ctx := m.display.Context()

	registry, err := m.display.GetRegistry()
	if err != nil {
		return fmt.Errorf("failed to get registry: %w", err)
	}
	m.registry = registry

	registry.SetGlobalHandler(func(e wlclient.RegistryGlobalEvent) {
		switch e.Interface {
		case "ext_data_control_manager_v1":
			if e.Version < 1 {
				return
			}
			dataControlMgr := ext_data_control.NewExtDataControlManagerV1(ctx)
			if err := registry.Bind(e.Name, e.Interface, e.Version, dataControlMgr); err != nil {
				log.Errorf("Failed to bind ext_data_control_manager_v1: %v", err)
				return
			}
			m.dataControlMgr = dataControlMgr
			log.Info("Bound ext_data_control_manager_v1")
		case "wl_seat":
			if m.seat != nil {
				return
			}
			seat := wlclient.NewSeat(ctx)
			if err := registry.Bind(e.Name, e.Interface, e.Version, seat); err != nil {
				log.Errorf("Failed to bind wl_seat: %v", err)
				return
			}
			m.seat = seat
			m.seatName = e.Name
			log.Info("Bound wl_seat")
		case virtual_keyboard.ZwpVirtualKeyboardManagerV1InterfaceName:
			m.pasteSupported = true
		}
	})

	m.display.Roundtrip()
	m.display.Roundtrip()

	if m.dataControlMgr == nil {
		return fmt.Errorf("compositor does not support ext_data_control_manager_v1")
	}

	if m.seat == nil {
		return fmt.Errorf("no seat available")
	}

	return nil
}

// Runs on the dispatcher goroutine; a disabled manager must hold no device so it receives no offers.
func (m *Manager) syncTracking() {
	if m.getConfig().Disabled {
		m.releaseDataDevice()
		return
	}
	if m.dataDevice != nil {
		return
	}
	if m.registry == nil {
		if err := m.setupRegistry(); err != nil {
			log.Errorf("Failed to enable clipboard tracking: %v", err)
			return
		}
	}
	if m.bindDataDevice() {
		log.Info("Data device setup complete")
	}
}

func (m *Manager) releaseDataDevice() {
	m.deviceBound.Store(false)

	if m.currentOffer != nil {
		m.releaseOffer(m.currentOffer)
		m.currentOffer = nil
	}

	if m.dataDevice == nil {
		return
	}
	m.dataDevice.(*ext_data_control.ExtDataControlDeviceV1).Destroy()
	m.dataDevice = nil
	m.mimeTypes = nil
}

func (m *Manager) bindDataDevice() bool {
	if m.dataControlMgr == nil || m.seat == nil {
		return false
	}

	dataMgr := m.dataControlMgr.(*ext_data_control.ExtDataControlManagerV1)

	dataDevice, err := dataMgr.GetDataDevice(m.seat)
	if err != nil {
		log.Errorf("Failed to send get_data_device request: %v", err)
		return false
	}

	dataDevice.SetDataOfferHandler(func(e ext_data_control.ExtDataControlDeviceV1DataOfferEvent) {
		if e.Id == nil {
			return
		}

		m.offerMutex.Lock()
		m.offerMimeTypes[e.Id] = make([]string, 0)
		m.offerMutex.Unlock()

		e.Id.SetOfferHandler(func(me ext_data_control.ExtDataControlOfferV1OfferEvent) {
			m.offerMutex.Lock()
			m.offerMimeTypes[e.Id] = append(m.offerMimeTypes[e.Id], me.MimeType)
			m.offerMutex.Unlock()
		})
	})

	dataDevice.SetSelectionHandler(func(e ext_data_control.ExtDataControlDeviceV1SelectionEvent) {
		// The first event replays the selection that existed before binding.
		if !m.initialized {
			m.initialized = true
			if e.Id != nil {
				m.releaseOffer(e.Id)
			}
			return
		}

		var offer any
		if e.Id != nil {
			offer = e.Id
		}

		m.ownerLock.Lock()
		wasOwner := m.isOwner
		m.ownerLock.Unlock()

		if wasOwner {
			m.releaseOffer(offer)
			return
		}

		prevOffer := m.currentOffer
		m.currentOffer = offer

		if prevOffer != nil && prevOffer != offer {
			m.releaseOffer(prevOffer)
		}

		if offer == nil {
			return
		}

		// An event can land between a runtime disable and the posted release.
		if m.getConfig().Disabled {
			return
		}

		m.offerMutex.RLock()
		mimes := m.offerMimeTypes[offer]
		m.offerMutex.RUnlock()

		m.mimeTypes = mimes

		if len(mimes) == 0 {
			return
		}

		if m.hasSensitiveMimeType(mimes) {
			return
		}

		preferredMime := m.selectMimeType(mimes)
		if preferredMime == "" {
			return
		}
		preferredMime, altMime := selectRichTextMimes(preferredMime, mimes)

		typedOffer := offer.(*ext_data_control.ExtDataControlOfferV1)

		r, w, err := os.Pipe()
		if err != nil {
			return
		}

		if err := typedOffer.Receive(preferredMime, int(w.Fd())); err != nil {
			r.Close()
			w.Close()
			return
		}
		w.Close()

		if altMime == "" && m.isImageMimeType(preferredMime) && !slices.Contains(mimes, "x-special/gnome-copied-files") {
			altMime = selectAltTextMimeType(mimes)
		}
		if altMime == "" {
			go m.readAndStore(r, preferredMime, nil, "")
			return
		}

		altR, altW, err := os.Pipe()
		if err != nil {
			go m.readAndStore(r, preferredMime, nil, "")
			return
		}
		if err := typedOffer.Receive(altMime, int(altW.Fd())); err != nil {
			altR.Close()
			altW.Close()
			go m.readAndStore(r, preferredMime, nil, "")
			return
		}
		altW.Close()

		go m.readAndStore(r, preferredMime, altR, altMime)
	})

	dataDevice.SetPrimarySelectionHandler(func(e ext_data_control.ExtDataControlDeviceV1PrimarySelectionEvent) {
		if e.Id == nil {
			return
		}
		m.releaseOffer(e.Id)
	})

	m.initialized = false
	m.dataDevice = dataDevice
	m.deviceBound.Store(true)
	return true
}

func (m *Manager) releaseOffer(offer any) {
	if offer == nil {
		return
	}
	typedOffer, ok := offer.(*ext_data_control.ExtDataControlOfferV1)
	if !ok {
		return
	}
	m.offerMutex.Lock()
	delete(m.offerMimeTypes, offer)
	m.offerMutex.Unlock()
	typedOffer.Destroy()
}

func (m *Manager) releaseCurrentSource() {
	if m.currentSource == nil {
		return
	}
	source, ok := m.currentSource.(*ext_data_control.ExtDataControlSourceV1)
	m.currentSource = nil
	if !ok {
		return
	}
	source.Destroy()
}

func readPipeTimeout(r *os.File, maxSize int64) []byte {
	done := make(chan []byte, 1)
	go func() {
		data, _ := io.ReadAll(io.LimitReader(r, maxSize+1))
		done <- data
	}()

	select {
	case data := <-done:
		return data
	case <-time.After(500 * time.Millisecond):
		return nil
	}
}

func (m *Manager) readAndStore(r *os.File, mimeType string, altR *os.File, altMime string) {
	defer r.Close()

	cfg := m.getConfig()

	altCh := make(chan []byte, 1)
	switch altR {
	case nil:
		altCh <- nil
	default:
		go func() {
			defer altR.Close()
			altCh <- readPipeTimeout(altR, cfg.MaxEntrySize)
		}()
	}

	data := readPipeTimeout(r, cfg.MaxEntrySize)
	altData := <-altCh

	if len(bytes.TrimSpace(altData)) == 0 || int64(len(altData)) > cfg.MaxEntrySize {
		altData, altMime = nil, ""
	}

	if len(data) == 0 || int64(len(data)) > cfg.MaxEntrySize {
		return
	}
	if len(bytes.TrimSpace(data)) == 0 {
		return
	}

	if !cfg.Disabled && m.db != nil {
		m.storeClipboardEntry(data, mimeType, altData, altMime)
	}

	m.updateState()
	m.notifySubscribers()

	if len(data)+len(altData) >= largeEntryBytes {
		debug.FreeOSMemory()
	}
}

func (m *Manager) storeClipboardEntry(data []byte, mimeType string, altData []byte, altMime string) {
	if mimeType == "text/uri-list" {
		if imgData, imgMime, ok := m.tryReadImageFromURI(data); ok {
			data = imgData
			mimeType = imgMime
		}
	}

	if mimeType == htmlMimeType {
		altData, altMime = richTextAlt(data, altData, altMime)
	}

	entry := m.buildEntry(data, mimeType)
	entry.AltData = altData
	entry.AltMimeType = altMime
	if mimeType == htmlMimeType && altMime != "" {
		entry.Preview = m.textPreview(altData)
	}

	if err := m.storeEntry(entry); err != nil {
		log.Errorf("Failed to store clipboard entry: %v", err)
	}
}

func (m *Manager) buildEntry(data []byte, mimeType string) Entry {
	entry := Entry{
		Data:      data,
		MimeType:  mimeType,
		Size:      len(data),
		Timestamp: time.Now(),
		IsImage:   m.isImageMimeType(mimeType),
	}

	switch {
	case entry.IsImage:
		entry.Preview = m.imagePreview(data, mimeType)
	case mimeType == "text/uri-list":
		entry.Preview, entry.IsImage = m.uriListPreview(data)
	default:
		entry.Preview = m.textPreview(data)
	}

	return entry
}

func (m *Manager) storeEntry(entry Entry) error {
	cfg := m.getConfig()
	if cfg.Disabled {
		return errTrackingDisabled
	}

	entry.Hash = computeHash(entry.Data)

	return m.writeHistory(func(w *historyWriter) error {
		if err := w.deleteUnpinnedWithHash(entry.Hash); err != nil {
			return err
		}

		id, err := w.b.NextSequence()
		if err != nil {
			return err
		}
		entry.ID = id

		if err := w.put(entry); err != nil {
			return err
		}
		return w.trim(cfg)
	})
}

func encodeEntry(e Entry) ([]byte, error) {
	buf := new(bytes.Buffer)

	binary.Write(buf, binary.BigEndian, e.ID)
	binary.Write(buf, binary.BigEndian, uint32(len(e.Data)))
	buf.Write(e.Data)
	binary.Write(buf, binary.BigEndian, uint32(len(e.MimeType)))
	buf.WriteString(e.MimeType)
	binary.Write(buf, binary.BigEndian, uint32(len(e.Preview)))
	buf.WriteString(e.Preview)
	binary.Write(buf, binary.BigEndian, int32(e.Size))
	binary.Write(buf, binary.BigEndian, e.Timestamp.UnixNano())
	if e.IsImage {
		buf.WriteByte(1)
	} else {
		buf.WriteByte(0)
	}
	binary.Write(buf, binary.BigEndian, e.Hash)
	if e.Pinned {
		buf.WriteByte(1)
	} else {
		buf.WriteByte(0)
	}
	if e.AltMimeType != "" {
		binary.Write(buf, binary.BigEndian, uint32(len(e.AltMimeType)))
		buf.WriteString(e.AltMimeType)
		binary.Write(buf, binary.BigEndian, uint32(len(e.AltData)))
		buf.Write(e.AltData)
	}

	return buf.Bytes(), nil
}

func decodeEntry(data []byte) (Entry, error) {
	return decodeEntryFields(data, true)
}

func decodeEntryMeta(data []byte) (Entry, error) {
	return decodeEntryFields(data, false)
}

type entryReader struct {
	data []byte
	off  int
}

func (r *entryReader) remaining() int {
	return len(r.data) - r.off
}

func (r *entryReader) next(n uint32) []byte {
	size := min(int(n), r.remaining())
	b := r.data[r.off : r.off+size]
	r.off += size
	return b
}

func (r *entryReader) uint32() uint32 {
	b := r.next(4)
	if len(b) < 4 {
		return 0
	}
	return binary.BigEndian.Uint32(b)
}

func (r *entryReader) uint64() uint64 {
	b := r.next(8)
	if len(b) < 8 {
		return 0
	}
	return binary.BigEndian.Uint64(b)
}

func (r *entryReader) byte() byte {
	b := r.next(1)
	if len(b) < 1 {
		return 0
	}
	return b[0]
}

func (r *entryReader) bytes(withData bool) []byte {
	b := r.next(r.uint32())
	if !withData {
		return nil
	}
	return slices.Clone(b)
}

func decodeEntryFields(data []byte, withData bool) (Entry, error) {
	r := &entryReader{data: data}
	var e Entry

	e.ID = r.uint64()
	rawData := r.next(r.uint32())
	if withData {
		e.Data = slices.Clone(rawData)
	}
	e.MimeType = string(r.next(r.uint32()))
	e.Preview = string(r.next(r.uint32()))
	e.Size = int(int32(r.uint32()))

	timestamp := int64(r.uint64())
	// Rows written before the switch to nanosecond precision hold seconds;
	// no second-resolution stamp reaches 1e12 until the year 33658.
	if timestamp < 1e12 {
		e.Timestamp = time.Unix(timestamp, 0)
	} else {
		e.Timestamp = time.Unix(0, timestamp)
	}

	e.IsImage = r.byte() == 1
	if !e.IsImage && !utf8.ValidString(e.Preview) && utf8.Valid(rawData) {
		e.Preview = formatTextPreview(rawData)
	}

	if r.remaining() >= 8 {
		e.Hash = r.uint64()
	}

	if r.remaining() >= 1 {
		e.Pinned = r.byte() == 1
	}

	if r.remaining() >= 4 {
		e.AltMimeType = string(r.next(r.uint32()))
		e.AltData = r.bytes(withData)
	}

	return e, nil
}

func itob(v uint64) []byte {
	b := make([]byte, 8)
	binary.BigEndian.PutUint64(b, v)
	return b
}

func computeHash(data []byte) uint64 {
	h := fnv.New64a()
	h.Write(data)
	return h.Sum64()
}

func extractHash(data []byte) uint64 {
	buf := bytes.NewReader(data)
	if _, err := buf.Seek(8, io.SeekStart); err != nil {
		return 0
	}
	for range 3 { // data, mime type, preview
		var length uint32
		if binary.Read(buf, binary.BigEndian, &length) != nil {
			return 0
		}
		if _, err := buf.Seek(int64(length), io.SeekCurrent); err != nil {
			return 0
		}
	}
	if _, err := buf.Seek(4+8+1, io.SeekCurrent); err != nil { // size, timestamp, isImage
		return 0
	}
	var hash uint64
	if binary.Read(buf, binary.BigEndian, &hash) != nil {
		return 0
	}
	return hash
}

func (m *Manager) hasSensitiveMimeType(mimes []string) bool {
	return slices.ContainsFunc(mimes, func(mime string) bool {
		return slices.Contains(sensitiveMimeTypes, mime)
	})
}

func (m *Manager) selectMimeType(mimes []string) string {
	preferredTypes := []string{
		"text/uri-list",
		"image/png",
		"image/jpeg",
		"image/gif",
		"image/bmp",
		"image/tiff",
		"text/plain;charset=utf-8",
		"text/plain",
		"UTF8_STRING",
		"STRING",
		"TEXT",
	}

	for _, pref := range preferredTypes {
		for _, mime := range mimes {
			if mime == pref {
				return mime
			}
		}
	}

	// Skip useless MIME types when falling back
	for _, mime := range mimes {
		switch mime {
		case "application/vnd.portal.filetransfer":
			continue
		default:
			return mime
		}
	}

	return ""
}

var altTextMimeTypes = []string{
	"text/plain;charset=utf-8",
	"text/plain",
	"UTF8_STRING",
	"STRING",
	"TEXT",
}

func selectAltTextMimeType(mimes []string) string {
	for _, pref := range altTextMimeTypes {
		if slices.Contains(mimes, pref) {
			return pref
		}
	}
	return ""
}

func isTextMimeType(mime string) bool {
	if mime == "" || strings.HasPrefix(mime, "text/plain") {
		return true
	}
	return slices.Contains(altTextMimeTypes, mime)
}

func (m *Manager) isImageMimeType(mime string) bool {
	return strings.HasPrefix(mime, "image/")
}

const textPreviewMaxRunes = 100

func formatTextPreview(data []byte) string {
	text := string(data)
	text = strings.TrimSpace(text)
	text = strings.Join(strings.Fields(text), " ")

	count := 0
	for i := range text {
		if count == textPreviewMaxRunes {
			return text[:i] + "…"
		}
		count++
	}
	return text
}

func (m *Manager) textPreview(data []byte) string {
	return formatTextPreview(data)
}

func (m *Manager) imagePreview(data []byte, format string) string {
	config, imgFmt, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil {
		return fmt.Sprintf("[[ image %s %s ]]", sizeStr(len(data)), format)
	}
	return fmt.Sprintf("[[ image %s %s %dx%d ]]", sizeStr(len(data)), imgFmt, config.Width, config.Height)
}

// URI convention: what we store and what we offer on the clipboard are always
// percent-encoded file:// URIs; every read path decodes exactly once through
// pathFromFileURI, so encode and decode stay a true round-trip.
func encodeFileURI(path string) string {
	return (&url.URL{Scheme: "file", Path: path}).String()
}

// pathFromFileURI strips the file:// prefix and decodes once. A raw "%" that
// was never encoded (invalid escape) falls back to the raw remainder rather
// than mangling a real path.
func pathFromFileURI(uri string) string {
	path, ok := strings.CutPrefix(uri, "file://")
	if !ok {
		return ""
	}
	if decoded, err := url.PathUnescape(path); err == nil {
		return decoded
	}
	return path
}

func (m *Manager) uriListPreview(data []byte) (string, bool) {
	text := strings.TrimSpace(string(data))
	uris := strings.Split(text, "\r\n")
	if len(uris) == 0 {
		uris = strings.Split(text, "\n")
	}

	if len(uris) > 1 {
		return fmt.Sprintf("[[ %d files ]]", len(uris)), false
	}

	if len(uris) == 1 && strings.HasPrefix(uris[0], "file://") {
		filePath := pathFromFileURI(uris[0])
		info, err := os.Stat(filePath)
		if err != nil || info.IsDir() {
			return m.textPreview(data), false
		}

		cfg := m.getConfig()
		if info.Size() <= cfg.MaxEntrySize {
			if imgData, err := os.ReadFile(filePath); err == nil {
				if config, imgFmt, err := image.DecodeConfig(bytes.NewReader(imgData)); err == nil {
					return fmt.Sprintf("[[ file %s %s %dx%d ]]", filepath.Base(filePath), imgFmt, config.Width, config.Height), true
				}
			}
		}
		return fmt.Sprintf("[[ file %s ]]", filepath.Base(filePath)), false
	}

	return m.textPreview(data), false
}

func (m *Manager) tryReadImageFromURI(data []byte) ([]byte, string, bool) {
	text := strings.TrimSpace(string(data))
	uris := strings.Split(text, "\r\n")
	if len(uris) == 0 {
		uris = strings.Split(text, "\n")
	}

	if len(uris) != 1 || !strings.HasPrefix(uris[0], "file://") {
		return nil, "", false
	}

	filePath := pathFromFileURI(uris[0])
	info, err := os.Stat(filePath)
	if err != nil || info.IsDir() {
		return nil, "", false
	}

	cfg := m.getConfig()
	if info.Size() > cfg.MaxEntrySize {
		return nil, "", false
	}

	imgData, err := os.ReadFile(filePath)
	if err != nil {
		return nil, "", false
	}

	_, imgFmt, err := image.DecodeConfig(bytes.NewReader(imgData))
	if err != nil {
		return nil, "", false
	}

	return imgData, "image/" + imgFmt, true
}

func sizeStr(size int) string {
	units := []string{"B", "KiB", "MiB"}
	var i int
	fsize := float64(size)
	for fsize >= 1024 && i < len(units)-1 {
		fsize /= 1024
		i++
	}
	return fmt.Sprintf("%.0f %s", fsize, units[i])
}

func (m *Manager) updateState() {
	newState := &State{Enabled: m.alive}
	m.readHistory(func(h *historyIndex) {
		newState.Revision = h.revision
		newState.HistoryCount = len(h.recent)
		newState.PinnedCount = len(h.pinned)
		if newest := h.newest(); newest != nil {
			current := newest.entry()
			newState.Current = &current
		}
	})

	m.stateMutex.Lock()
	m.state = newState
	m.stateMutex.Unlock()
}

func (m *Manager) notifier() {
	defer m.notifierWg.Done()

	for range m.dirty {
		state := m.GetState()

		if m.lastState != nil && stateEqual(m.lastState, &state) {
			continue
		}

		m.lastState = &state

		m.subscribers.Publish(state)
	}
}

func stateEqual(a, b *State) bool {
	if a == nil || b == nil {
		return false
	}
	return a.Enabled == b.Enabled && a.Revision == b.Revision
}

func (m *Manager) GetHistory() []Entry {
	return m.Search(SearchParams{Limit: -1}).Entries
}

func (m *Manager) GetEntry(id uint64) (*Entry, error) {
	if m.db == nil {
		return nil, fmt.Errorf("database not available")
	}

	var entry Entry
	var found bool

	err := m.dbView(func(tx *bolt.Tx) error {
		b := tx.Bucket([]byte("clipboard"))
		if b == nil {
			return nil
		}
		v := b.Get(itob(id))
		if v == nil {
			return nil
		}

		var err error
		entry, err = decodeEntry(v)
		if err != nil {
			return err
		}
		found = true
		return nil
	})

	if err != nil {
		return nil, err
	}
	if !found {
		return nil, errEntryNotFound
	}

	return &entry, nil
}

func (m *Manager) DeleteEntry(id uint64) error {
	err := m.writeHistory(func(w *historyWriter) error {
		return w.delete(id)
	})

	if err == nil {
		removeDragFilesForEntry(dragTempDir(), id)
		m.updateState()
		m.notifySubscribers()
	}

	return err
}

// DeleteEntries removes several entries in one transaction and reports how many
// were actually deleted. Pinned entries are skipped: a bulk delete must never be
// able to take out saved items.
func (m *Manager) DeleteEntries(ids []uint64) (int, error) {
	if len(ids) == 0 {
		return 0, nil
	}

	wanted := make(map[uint64]struct{}, len(ids))
	for _, id := range ids {
		wanted[id] = struct{}{}
	}

	return m.deleteUnpinnedWhere(func(e *entryMeta, _ *bolt.Bucket) bool {
		_, ok := wanted[e.id]
		return ok
	})
}

func (m *Manager) DeleteMatching(params SearchParams) (int, error) {
	return m.deleteUnpinnedWhere(params.matcher(m.getConfig().AutoClearDays))
}

func (m *Manager) deleteUnpinnedWhere(pred entryMatcher) (int, error) {
	deleted := 0
	err := m.writeHistory(func(w *historyWriter) error {
		var err error
		deleted, err = w.deleteWhere(func(e *entryMeta) bool {
			return !e.pinned && pred(e, w.b)
		})
		return err
	})
	if err != nil {
		return 0, err
	}

	if deleted > 0 {
		clearDragTempDir(dragTempDir())
		m.updateState()
		m.notifySubscribers()
	}

	return deleted, nil
}

func (m *Manager) TouchEntry(id uint64) error {
	// storeEntry would dedupe the row against itself and hand out a fresh
	// sequence number, invalidating the id the UI is still holding.
	err := m.writeHistory(func(w *historyWriter) error {
		entry, err := w.get(id)
		if err != nil {
			return err
		}
		entry.Timestamp = time.Now()
		return w.put(entry)
	})
	if err != nil {
		return err
	}

	m.updateState()
	m.notifySubscribers()

	return nil
}

func (m *Manager) CreateHistoryEntryFromPinned(pinnedEntry *Entry) error {
	if m.db == nil {
		return fmt.Errorf("database not available")
	}

	// Create a new unpinned entry with the same data
	newEntry := Entry{
		Data:        pinnedEntry.Data,
		MimeType:    pinnedEntry.MimeType,
		Size:        pinnedEntry.Size,
		Timestamp:   time.Now(),
		IsImage:     pinnedEntry.IsImage,
		Preview:     pinnedEntry.Preview,
		Pinned:      false,
		AltData:     pinnedEntry.AltData,
		AltMimeType: pinnedEntry.AltMimeType,
	}

	if err := m.storeEntry(newEntry); err != nil {
		return err
	}

	m.updateState()
	m.notifySubscribers()

	return nil
}

func (m *Manager) ClearHistory() {
	pinnedCount := 0
	if err := m.writeHistory(func(w *historyWriter) error {
		_, err := w.deleteWhere(func(e *entryMeta) bool { return !e.pinned })
		pinnedCount = len(w.h.pinned)
		return err
	}); err != nil {
		log.Errorf("Failed to clear clipboard history: %v", err)
		return
	}

	if pinnedCount == 0 {
		if err := m.compactDB(); err != nil {
			log.Errorf("Failed to compact database: %v", err)
		}
	}
	m.pruneStore(0)
	clearDragTempDir(dragTempDir())

	m.updateState()
	m.notifySubscribers()
}

const strayFileMaxAge = 7 * 24 * time.Hour

// pruneStore keeps the store owner-only and deletes files beside the db that
// are older than maxAge and that no history entry points at.
func (m *Manager) pruneStore(maxAge time.Duration) {
	if m.dbPath == "" {
		return
	}
	dir := filepath.Dir(m.dbPath)
	files, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	if err := os.Chmod(dir, 0o700); err != nil {
		log.Warnf("Failed to restrict clipboard store: %v", err)
	}

	inHistory := m.historyFiles()
	cutoff := time.Now().Add(-maxAge)
	for _, file := range files {
		info, err := file.Info()
		if err != nil || !info.Mode().IsRegular() {
			continue
		}
		path := filepath.Join(dir, file.Name())
		if path != m.dbPath && !inHistory[path] && !info.ModTime().After(cutoff) {
			os.Remove(path)
			continue
		}
		if err := os.Chmod(path, 0o600); err != nil {
			log.Warnf("Failed to restrict clipboard store: %v", err)
		}
	}
}

func (m *Manager) historyFiles() map[string]bool {
	var ids []uint64
	m.readHistory(func(h *historyIndex) {
		h.eachNewest(nil, func(e *entryMeta) bool {
			if e.mime == "text/uri-list" {
				ids = append(ids, e.id)
			}
			return true
		})
	})

	files := make(map[string]bool, len(ids))
	for _, id := range ids {
		entry, err := m.GetEntry(id)
		if err != nil {
			continue
		}
		for _, path := range m.EntryToFiles(entry) {
			files[path] = true
		}
	}
	return files
}

func (m *Manager) compactDB() error {
	m.db.Close()

	tmpPath := m.dbPath + ".compact"
	defer os.Remove(tmpPath)

	if err := compactInto(m.dbPath, tmpPath, 0); err != nil {
		m.reopenDB()
		return err
	}

	if err := os.Rename(tmpPath, m.dbPath); err != nil {
		m.reopenDB()
		return fmt.Errorf("rename: %w", err)
	}

	m.reopenDB()
	if m.db == nil {
		return fmt.Errorf("reopen failed")
	}

	return nil
}

func compactInto(srcPath, dstPath string, txMaxSize int64) (err error) {
	defer recoverDBPanic(&err)
	defer armDBFaultPanics()()

	srcDB, err := bolt.Open(srcPath, 0o600, &bolt.Options{ReadOnly: true, Timeout: time.Second})
	if err != nil {
		return fmt.Errorf("open source: %w", err)
	}
	defer srcDB.Close()

	dstDB, err := bolt.Open(dstPath, 0o600, &bolt.Options{Timeout: time.Second})
	if err != nil {
		return fmt.Errorf("open destination: %w", err)
	}
	defer dstDB.Close()

	if err := bolt.Compact(dstDB, srcDB, txMaxSize); err != nil {
		return fmt.Errorf("compact: %w", err)
	}
	return nil
}

func (m *Manager) reopenDB() {
	defer m.reloadHistory()

	db, err := openDB(m.dbPath)
	if err != nil {
		log.Errorf("Failed to reopen clipboard db: %v", err)
		m.db = nil
		return
	}
	m.db = db
}

var (
	errSelectionUnavailable = errors.New("clipboard selection unavailable: tracking disabled or no data control protocol")
	errTrackingDisabled     = errors.New("clipboard tracking disabled")
)

// A disabled manager still serves copy requests; failing here lets callers
// such as dms screenshot fall back to their own copy.
func (m *Manager) canTakeSelection() bool {
	return m.deviceBound.Load() && !m.getConfig().Disabled
}

func (m *Manager) SetClipboard(ctx context.Context, data []byte, mimeType string) error {
	if !m.canTakeSelection() {
		return errSelectionUnavailable
	}
	if int64(len(data)) > m.getConfig().MaxEntrySize {
		return fmt.Errorf("data too large")
	}

	dataCopy := make([]byte, len(data))
	copy(dataCopy, data)

	return m.takeSelection(ctx, wlclipboard.ExpandOffers(dataCopy, mimeType))
}

// SetClipboardEntry takes the selection serving the entry's primary
// representation plus its stored alternate, so history restores keep
// both the text and image sides pasteable.
func (m *Manager) SetClipboardEntry(ctx context.Context, entry *Entry) error {
	if !m.canTakeSelection() {
		return errSelectionUnavailable
	}
	if int64(len(entry.Data)) > m.getConfig().MaxEntrySize {
		return fmt.Errorf("data too large")
	}

	offers := wlclipboard.ExpandOffers(slices.Clone(entry.Data), entry.MimeType)
	if entry.AltMimeType != "" {
		offers = append(offers, wlclipboard.ExpandOffers(slices.Clone(entry.AltData), entry.AltMimeType)...)
	}

	return m.takeSelection(ctx, offers)
}

const selectionWriteTimeout = 30 * time.Second

// Runs off the shared dispatcher: a receiver that never drains its pipe
// would otherwise stall every Wayland event in the daemon.
func writeSelection(fd int, data []byte, timeout time.Duration) {
	_ = syscall.SetNonblock(fd, true)
	file := os.NewFile(uintptr(fd), "clipboard-pipe")
	defer file.Close()

	_ = file.SetWriteDeadline(time.Now().Add(timeout))
	if _, err := file.Write(data); err != nil {
		log.Errorf("Failed to write clipboard data: %v", err)
	}
}

var selectionTakeTimeout = 2 * time.Second

var errDispatcherTimeout = errors.New("clipboard dispatcher did not respond")

const (
	selectionPending int32 = iota
	selectionRunning
	selectionCancelled
)

// takeSelection makes the daemon the selection owner, serving the given
// offers until another client claims the clipboard. It returns a definite
// outcome: a timeout or an expired ctx cancels only work that has not
// started, so once the caller sees an error the selection can never be taken
// later, and a CLI copy may safely serve the selection itself.
func (m *Manager) takeSelection(ctx context.Context, offers []wlclipboard.Offer) error {
	done := make(chan error, 1)
	var state atomic.Int32
	m.post(func() {
		if !state.CompareAndSwap(selectionPending, selectionRunning) {
			return
		}
		if err := ctx.Err(); err != nil {
			done <- err
			return
		}
		done <- m.setSelection(offers)
	})

	timer := time.NewTimer(selectionTakeTimeout)
	defer timer.Stop()
	select {
	case err := <-done:
		return err
	case <-timer.C:
	case <-ctx.Done():
	}
	if state.CompareAndSwap(selectionPending, selectionCancelled) {
		if err := ctx.Err(); err != nil {
			return err
		}
		return errDispatcherTimeout
	}
	return <-done
}

// setSelection runs on the dispatcher.
func (m *Manager) setSelection(offers []wlclipboard.Offer) error {
	if !m.canTakeSelection() {
		return errSelectionUnavailable
	}
	if m.dataControlMgr == nil || m.dataDevice == nil {
		return errSelectionUnavailable
	}

	dataMgr := m.dataControlMgr.(*ext_data_control.ExtDataControlManagerV1)

	source, err := dataMgr.CreateDataSource()
	if err != nil {
		return fmt.Errorf("create data source: %w", err)
	}

	offerData := make(map[string][]byte, len(offers))
	for _, offer := range offers {
		if err := source.Offer(offer.MimeType); err != nil {
			source.Destroy()
			return fmt.Errorf("offer %s: %w", offer.MimeType, err)
		}
		offerData[offer.MimeType] = offer.Data
	}

	source.SetSendHandler(func(e ext_data_control.ExtDataControlSourceV1SendEvent) {
		data, ok := offerData[e.MimeType]
		if !ok {
			syscall.Close(e.Fd)
			return
		}
		go writeSelection(e.Fd, data, selectionWriteTimeout)
	})

	// Only the live source may clear ownership, and releasing it here frees
	// the offered data instead of holding it until the next copy.
	source.SetCancelledHandler(func(e ext_data_control.ExtDataControlSourceV1CancelledEvent) {
		if m.currentSource != source {
			return
		}
		m.releaseCurrentSource()
		m.ownerLock.Lock()
		m.isOwner = false
		m.ownerLock.Unlock()
	})

	m.releaseCurrentSource()
	m.currentSource = source

	m.ownerLock.Lock()
	m.isOwner = true
	m.ownerLock.Unlock()

	device := m.dataDevice.(*ext_data_control.ExtDataControlDeviceV1)
	if err := device.SetSelection(source); err != nil {
		m.releaseCurrentSource()
		m.ownerLock.Lock()
		m.isOwner = false
		m.ownerLock.Unlock()
		return fmt.Errorf("set selection: %w", err)
	}
	return nil
}

func (m *Manager) CopyText(ctx context.Context, text string) error {
	return m.CopyData(ctx, []byte(text), "text/plain;charset=utf-8")
}

// CopyData serves the selection from the daemon so the client can exit
// instead of staying alive as the owner.
func (m *Manager) CopyData(ctx context.Context, data []byte, mimeType string) error {
	if err := m.SetClipboard(ctx, data, mimeType); err != nil {
		return err
	}

	if m.db != nil && len(bytes.TrimSpace(data)) > 0 && !m.hasSensitiveMimeType([]string{mimeType}) {
		m.storeClipboardEntry(data, mimeType, nil, "")
	}

	m.updateState()
	m.notifySubscribers()

	if len(data) >= largeEntryBytes {
		debug.FreeOSMemory()
	}
	return nil
}

// CopyFileContents copies the file's bytes as mimeType, unlike CopyFile,
// which copies the file itself.
func (m *Manager) CopyFileContents(ctx context.Context, filePath, mimeType string) error {
	if !m.canTakeSelection() {
		return errSelectionUnavailable
	}
	info, err := os.Stat(filePath)
	if err != nil {
		return fmt.Errorf("file not found: %w", err)
	}
	if !info.Mode().IsRegular() {
		return fmt.Errorf("not a regular file")
	}
	if info.Size() > m.getConfig().MaxEntrySize {
		return fmt.Errorf("data too large")
	}
	data, err := os.ReadFile(filePath)
	if err != nil {
		return fmt.Errorf("read file: %w", err)
	}
	return m.CopyData(ctx, data, mimeType)
}

func (m *Manager) PasteText() (string, error) {
	history := m.GetHistory()
	if len(history) == 0 {
		return "", fmt.Errorf("no clipboard data available")
	}

	entry := history[0]

	fullEntry, err := m.GetEntry(entry.ID)
	if err != nil {
		return "", err
	}

	switch {
	case fullEntry.MimeType == htmlMimeType && fullEntry.AltMimeType != "":
		return string(fullEntry.AltData), nil
	case !fullEntry.IsImage:
		return string(fullEntry.Data), nil
	case fullEntry.AltMimeType != "":
		return string(fullEntry.AltData), nil
	default:
		return "", fmt.Errorf("clipboard contains image, not text")
	}
}

func (m *Manager) Close() {
	if !m.alive {
		return
	}

	m.alive = false
	close(m.stopChan)

	close(m.dirty)
	m.notifierWg.Wait()

	m.subscribers.Close()

	m.releaseCurrentSource()
	m.releaseDataDevice()

	if m.dataControlMgr != nil {
		mgr := m.dataControlMgr.(*ext_data_control.ExtDataControlManagerV1)
		mgr.Destroy()
	}

	if m.registry != nil {
		m.registry.Destroy()
	}

	if m.db != nil {
		m.db.Close()
	}
}

func (m *Manager) clearHistoryInternal() error {
	defer m.reloadHistory()

	return m.dbUpdate(func(tx *bolt.Tx) error {
		if err := tx.DeleteBucket(bucketName); err != nil {
			return err
		}
		_, err := tx.CreateBucket(bucketName)
		return err
	})
}

func (m *Manager) clearOldEntries(days int) error {
	cutoff := time.Now().AddDate(0, 0, -days).UnixNano()

	return m.writeHistory(func(w *historyWriter) error {
		_, err := w.deleteWhere(func(e *entryMeta) bool {
			return !e.pinned && e.ts < cutoff
		})
		return err
	})
}

func (m *Manager) migrateHashes() error {
	if m.db == nil {
		return nil
	}

	var needsMigration bool
	if err := m.dbView(func(tx *bolt.Tx) error {
		b := tx.Bucket([]byte("clipboard"))
		if b == nil {
			return nil
		}
		c := b.Cursor()
		for k, v := c.First(); k != nil; k, v = c.Next() {
			if extractHash(v) == 0 {
				needsMigration = true
				return nil
			}
		}
		return nil
	}); err != nil {
		return err
	}

	if !needsMigration {
		return nil
	}

	log.Info("Migrating clipboard entries to add hashes...")

	return m.dbUpdate(func(tx *bolt.Tx) error {
		b := tx.Bucket([]byte("clipboard"))
		if b == nil {
			return nil
		}

		var updates []struct {
			key   []byte
			entry Entry
		}

		c := b.Cursor()
		for k, v := c.First(); k != nil; k, v = c.Next() {
			entry, err := decodeEntry(v)
			if err != nil {
				continue
			}
			if entry.Hash != 0 {
				continue
			}
			entry.Hash = computeHash(entry.Data)
			keyCopy := make([]byte, len(k))
			copy(keyCopy, k)
			updates = append(updates, struct {
				key   []byte
				entry Entry
			}{keyCopy, entry})
		}

		for _, u := range updates {
			encoded, err := encodeEntry(u.entry)
			if err != nil {
				continue
			}
			if err := b.Put(u.key, encoded); err != nil {
				return err
			}
		}

		log.Infof("Migrated %d clipboard entries", len(updates))
		return nil
	})
}

func (m *Manager) Search(params SearchParams) SearchResult {
	switch {
	case params.Limit == 0:
		params.Limit = 50
	case params.Limit < 0:
		params.Limit = math.MaxInt
	}
	params.Offset = max(params.Offset, 0)

	match := params.matcher(m.getConfig().AutoClearDays)
	result := SearchResult{Entries: []Entry{}}

	m.readHistory(func(h *historyIndex) {
		collect := func(b *bolt.Bucket) {
			h.eachNewest(params.Pinned, func(e *entryMeta) bool {
				if !match(e, b) {
					return true
				}
				if result.Total >= params.Offset && len(result.Entries) < params.Limit {
					result.Entries = append(result.Entries, e.entry())
				}
				result.Total++
				return true
			})
		}

		if m.db == nil || params.Query == "" {
			collect(nil)
			return
		}
		if err := m.dbView(func(tx *bolt.Tx) error {
			collect(tx.Bucket(bucketName))
			return nil
		}); err != nil {
			log.Errorf("Clipboard search failed: %v", err)
		}
	})

	result.HasMore = params.Offset+len(result.Entries) < result.Total
	return result
}

func (m *Manager) SetConfig(cfg Config) error {
	if err := SaveConfig(cfg); err != nil {
		return err
	}
	m.applyConfigChange(cfg)
	return nil
}

func (m *Manager) getConfig() Config {
	m.configMutex.RLock()
	defer m.configMutex.RUnlock()
	return m.config
}

func (m *Manager) watchConfig() {
	if m.configPath == "" {
		return
	}

	watcher, err := fsnotify.NewWatcher()
	if err != nil {
		log.Warnf("Failed to create config watcher: %v", err)
		return
	}
	defer watcher.Close()

	configDir := filepath.Dir(m.configPath)
	if err := watcher.Add(configDir); err != nil {
		log.Warnf("Failed to watch config directory: %v", err)
		return
	}

	for {
		select {
		case <-m.stopChan:
			return
		case event, ok := <-watcher.Events:
			if !ok {
				return
			}
			if event.Name != m.configPath {
				continue
			}
			if event.Op&(fsnotify.Write|fsnotify.Create) == 0 {
				continue
			}
			// os.WriteFile truncates first; parsing that empty read would
			// briefly reset every setting to its default.
			newCfg, err := readConfig()
			if err != nil {
				continue
			}
			m.applyConfigChange(newCfg)
		case err, ok := <-watcher.Errors:
			if !ok {
				return
			}
			log.Warnf("Config watcher error: %v", err)
		}
	}
}

func (m *Manager) applyConfigChange(newCfg Config) {
	m.configMutex.Lock()
	oldCfg := m.config
	m.config = newCfg
	m.configMutex.Unlock()

	if newCfg.Disabled != oldCfg.Disabled {
		log.Infof("Clipboard tracking disabled=%v", newCfg.Disabled)
		m.post(m.syncTracking)
	}

	m.updateState()
	m.notifySubscribers()
}

func (m *Manager) StoreData(data []byte, mimeType string) error {
	cfg := m.getConfig()

	if cfg.Disabled {
		return errTrackingDisabled
	}

	if m.db == nil {
		return fmt.Errorf("database not available")
	}

	if len(data) == 0 {
		return nil
	}

	if int64(len(data)) > cfg.MaxEntrySize {
		return fmt.Errorf("data too large")
	}

	if len(bytes.TrimSpace(data)) == 0 {
		return nil
	}

	if err := m.storeEntry(m.buildEntry(data, mimeType)); err != nil {
		return err
	}

	m.updateState()
	m.notifySubscribers()

	return nil
}

// Import stores many entries in one transaction. An entry keeps its timestamp
// and pin when given; a duplicate of a newer unpinned row is skipped.
func (m *Manager) Import(items []ImportEntry) (int, error) {
	cfg := m.getConfig()
	if cfg.Disabled {
		return 0, errTrackingDisabled
	}

	imported := 0
	err := m.writeHistory(func(w *historyWriter) error {
		newestByHash := make(map[uint64]int64, len(w.h.recent))
		for _, e := range w.h.recent {
			newestByHash[e.hash] = max(newestByHash[e.hash], e.ts)
		}
		keepByHash := make(map[uint64]uint64)

		for _, item := range items {
			if len(bytes.TrimSpace(item.Data)) == 0 || int64(len(item.Data)) > cfg.MaxEntrySize {
				continue
			}

			entry := m.buildEntry(item.Data, cmp.Or(item.MimeType, "text/plain;charset=utf-8"))
			entry.Hash = computeHash(entry.Data)
			if !item.Timestamp.IsZero() {
				entry.Timestamp = item.Timestamp
			}

			switch {
			case item.Pinned && w.h.hasPinnedHash(entry.Hash):
				continue
			case item.Pinned && len(w.h.pinned) < cfg.MaxPinned:
				entry.Pinned = true
			}

			ts := entry.Timestamp.UnixNano()
			if !entry.Pinned {
				if newest, ok := newestByHash[entry.Hash]; ok && newest >= ts {
					continue
				}
				newestByHash[entry.Hash] = ts
			}

			id, err := w.b.NextSequence()
			if err != nil {
				return err
			}
			entry.ID = id

			if err := w.appendUnordered(entry); err != nil {
				return err
			}
			if !entry.Pinned {
				keepByHash[entry.Hash] = id
			}
			imported++
		}

		if len(keepByHash) > 0 {
			if _, err := w.deleteWhere(func(e *entryMeta) bool {
				keep, ok := keepByHash[e.hash]
				return ok && !e.pinned && e.id != keep
			}); err != nil {
				return err
			}
		}

		w.h.sort()
		return w.trim(cfg)
	})
	if err != nil {
		return 0, err
	}

	if imported > 0 {
		m.updateState()
		m.notifySubscribers()
	}

	return imported, nil
}

func (m *Manager) GetEntries(ids []uint64) ([]Entry, error) {
	entries := make([]Entry, 0, len(ids))
	err := m.dbView(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketName)
		if b == nil {
			return nil
		}
		for _, id := range ids {
			v := b.Get(itob(id))
			if v == nil {
				continue
			}
			entry, err := decodeEntry(v)
			if err != nil {
				return err
			}
			entries = append(entries, entry)
		}
		return nil
	})
	return entries, err
}

// OpenStore opens the history without a Wayland connection, for CLI writes
// while no daemon holds the database lock.
func OpenStore() (*Manager, error) {
	dbPath, err := clipboardstore.GetDBPath()
	if err != nil {
		return nil, err
	}

	db, err := openDB(dbPath)
	if err != nil {
		return nil, err
	}

	return &Manager{config: LoadConfig(), db: db, dbPath: dbPath}, nil
}

func (m *Manager) CloseStore() {
	if m.db != nil {
		m.db.Close()
	}
}

func (m *Manager) PinEntry(id uint64) error {
	maxPinned := m.getConfig().MaxPinned

	err := m.writeHistory(func(w *historyWriter) error {
		entry, err := w.get(id)
		if err != nil {
			return err
		}

		if w.h.hasPinnedHash(entry.Hash) {
			return nil
		}

		if len(w.h.pinned) >= maxPinned {
			return fmt.Errorf("maximum pinned entries reached (%d)", maxPinned)
		}

		entry.Pinned = true
		return w.put(entry)
	})

	if err == nil {
		removeDragFilesForEntry(dragTempDir(), id)
		m.updateState()
		m.notifySubscribers()
	}

	return err
}

func (m *Manager) UnpinEntry(id uint64) error {
	err := m.writeHistory(func(w *historyWriter) error {
		entry, err := w.get(id)
		if err != nil {
			return fmt.Errorf("entry not found")
		}

		if entry.Pinned {
			var keepID uint64
			for _, e := range w.h.recent {
				if e.hash == entry.Hash {
					keepID = max(keepID, e.id)
				}
			}

			if keepID != 0 {
				if _, err := w.deleteWhere(func(e *entryMeta) bool {
					return !e.pinned && e.hash == entry.Hash && e.id != keepID
				}); err != nil {
					return err
				}
				return w.delete(id)
			}
		}

		entry.Pinned = false
		return w.put(entry)
	})

	if err == nil {
		removeDragFilesForEntry(dragTempDir(), id)
		m.updateState()
		m.notifySubscribers()
	}

	return err
}

func (m *Manager) EditEntry(ctx context.Context, id uint64, text string) error {
	data := []byte(text)
	mimeType := "text/plain;charset=utf-8"

	if len(bytes.TrimSpace(data)) == 0 {
		return fmt.Errorf("cannot save empty entry")
	}

	cfg := m.getConfig()
	if int64(len(data)) > cfg.MaxEntrySize {
		return fmt.Errorf("data too large")
	}

	newHash := computeHash(data)
	preview := m.textPreview(data)

	err := m.writeHistory(func(w *historyWriter) error {
		existing, err := w.get(id)
		if err != nil {
			return err
		}

		if existing.IsImage {
			return errors.New("cannot edit image entry")
		}

		if !isTextMimeType(existing.MimeType) {
			return errors.New("cannot edit non-text entry")
		}

		if err := w.delete(id); err != nil {
			return err
		}

		if err := w.deleteUnpinnedWithHash(newHash); err != nil {
			return err
		}

		if existing.Pinned && w.h.hasPinnedHash(newHash) {
			return nil
		}

		newID, err := w.b.NextSequence()
		if err != nil {
			return err
		}

		if err := w.put(Entry{
			ID:        newID,
			Data:      data,
			MimeType:  mimeType,
			Preview:   preview,
			Size:      len(data),
			Timestamp: time.Now(),
			Hash:      newHash,
			Pinned:    existing.Pinned,
		}); err != nil {
			return err
		}

		return w.trim(cfg)
	})

	if err != nil {
		return err
	}

	// The edit is saved either way; the error stops the editor pasting the
	// previous clipboard.
	clipErr := m.SetClipboard(ctx, data, mimeType)
	m.updateState()
	m.notifySubscribers()
	return clipErr
}

func (m *Manager) GetPinnedEntries() []Entry {
	pinned := true
	return m.Search(SearchParams{Pinned: &pinned, Limit: -1}).Entries
}

func (m *Manager) GetPinnedCount() int {
	count := 0
	m.readHistory(func(h *historyIndex) {
		count = len(h.pinned)
	})
	return count
}

// CopyFile puts files on the clipboard. A cut offers the real paths, since a
// portal path would turn a same-disk move into a FUSE copy and delete.
func (m *Manager) CopyFile(ctx context.Context, filePaths []string, cut bool) error {
	if !m.canTakeSelection() {
		return errSelectionUnavailable
	}
	if len(filePaths) == 0 {
		return errors.New("no files to copy")
	}
	var firstInfo os.FileInfo
	for i, filePath := range filePaths {
		fileInfo, err := os.Stat(filePath)
		if err != nil {
			return fmt.Errorf("file not found: %w", err)
		}
		if i == 0 {
			firstInfo = fileInfo
		}
	}

	cfg := m.getConfig()
	// Files over MaxEntrySize are no longer read into memory (this used to
	// fail the copy outright): the uri-list / plain path offers below let the
	// paste target read the file itself, and the image probe size-guards
	// internally.
	var fileData []byte
	if len(filePaths) == 1 && !firstInfo.IsDir() && firstInfo.Size() <= cfg.MaxEntrySize {
		var err error
		fileData, err = os.ReadFile(filePaths[0])
		if err != nil {
			return fmt.Errorf("read file: %w", err)
		}
	}

	exportedPaths := filePaths
	if !cut {
		exportedPaths = make([]string, len(filePaths))
		apps := getInstalledFlatpaks()
		for i, filePath := range filePaths {
			if err := ctx.Err(); err != nil {
				return err
			}
			exportedPath, err := m.ExportFileForFlatpak(filePath, apps)
			if err != nil {
				exportedPath = filePath
			}
			exportedPaths[i] = exportedPath
		}
	}
	uris := make([]string, len(filePaths))
	for i, filePath := range filePaths {
		uris[i] = encodeFileURI(filePath)
	}

	if err := m.takeSelection(ctx, clipboardstore.FileOffers(exportedPaths, filePaths, fileData, cut)); err != nil {
		return err
	}

	entryData := []byte(strings.Join(uris, "\r\n") + "\r\n")
	if imgData, imgMime, ok := m.tryReadImageFromURI(entryData); ok {
		entry := Entry{
			Data:      imgData,
			MimeType:  imgMime,
			Size:      len(imgData),
			Timestamp: time.Now(),
			IsImage:   true,
			Preview:   m.imagePreview(imgData, imgMime),
		}
		if err := m.storeEntry(entry); err != nil {
			log.Errorf("Failed to store file entry: %v", err)
		}
	} else {
		preview := fmt.Sprintf("[[ %d files ]]", len(filePaths))
		if len(filePaths) == 1 {
			preview = fmt.Sprintf("[[ file %s ]]", filepath.Base(filePaths[0]))
		}
		entry := Entry{
			Data:      entryData,
			MimeType:  "text/uri-list",
			Size:      len(entryData),
			Timestamp: time.Now(),
			IsImage:   false,
			Preview:   preview,
		}
		if err := m.storeEntry(entry); err != nil {
			log.Errorf("Failed to store file entry: %v", err)
		}
	}

	m.updateState()
	m.notifySubscribers()
	return nil
}

func (m *Manager) EntryToFiles(entry *Entry) []string {
	if entry.MimeType != "text/uri-list" {
		return nil
	}
	var paths []string
	for line := range strings.Lines(string(entry.Data)) {
		uri := strings.TrimSpace(line)
		if !strings.HasPrefix(uri, "file://") {
			continue
		}
		if path := pathFromFileURI(uri); path != "" {
			paths = append(paths, path)
		}
	}
	return paths
}

// A uri-list is served as plain paths because browsers treat any uri-list
// offer as dropped files, which text-only editors paste as nothing.
func textOnlyPayload(entry *Entry) ([]byte, string) {
	if entry.AltMimeType != "" {
		return entry.AltData, entry.AltMimeType
	}
	if entry.MimeType != "text/uri-list" {
		return entry.Data, entry.MimeType
	}

	var lines []string
	for line := range strings.Lines(string(entry.Data)) {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		if path := pathFromFileURI(line); path != "" {
			line = path
		}
		lines = append(lines, line)
	}
	return []byte(strings.Join(lines, "\n")), "text/plain;charset=utf-8"
}

func (m *Manager) dbusConnForFlatpak() (*dbus.Conn, error) {
	m.dbusConnMutex.Lock()
	defer m.dbusConnMutex.Unlock()

	if m.dbusConn != nil {
		return m.dbusConn, nil
	}

	conn, err := dbus.SessionBus()
	if err != nil {
		return nil, fmt.Errorf("connect session bus: %w", err)
	}
	if !conn.SupportsUnixFDs() {
		return nil, fmt.Errorf("D-Bus connection does not support Unix FD passing")
	}
	m.dbusConn = conn
	return conn, nil
}

func (m *Manager) ExportFileForFlatpak(filePath string, apps []string) (string, error) {
	if _, err := os.Stat(filePath); err != nil {
		return "", fmt.Errorf("file not found: %w", err)
	}

	dbusConn, err := m.dbusConnForFlatpak()
	if err != nil {
		return "", err
	}

	file, err := os.Open(filePath)
	if err != nil {
		return "", fmt.Errorf("open file: %w", err)
	}
	fd := int(file.Fd())

	portal := dbusConn.Object("org.freedesktop.portal.Documents", "/org/freedesktop/portal/documents")

	var docIds []string
	var extra map[string]dbus.Variant
	flags := uint32(0)

	err = portal.Call(
		"org.freedesktop.portal.Documents.AddFull",
		0,
		[]dbus.UnixFD{dbus.UnixFD(fd)},
		flags,
		"",
		[]string{},
	).Store(&docIds, &extra)

	file.Close()

	if err != nil {
		return "", fmt.Errorf("AddFull: %w", err)
	}

	if len(docIds) == 0 {
		return "", fmt.Errorf("no doc IDs returned")
	}

	docId := docIds[0]

	for _, app := range apps {
		_ = portal.Call(
			"org.freedesktop.portal.Documents.GrantPermissions",
			0,
			docId,
			app,
			[]string{"read"},
		).Err
	}

	uid := os.Getuid()
	basename := filepath.Base(filePath)
	exportedPath := fmt.Sprintf("/run/user/%d/doc/%s/%s", uid, docId, basename)

	return exportedPath, nil
}

func getInstalledFlatpaks() []string {
	out, err := exec.Command("flatpak", "list", "--app", "--columns=application").Output()
	if err != nil {
		return nil
	}

	var apps []string
	for line := range strings.SplitSeq(strings.TrimSpace(string(out)), "\n") {
		if app := strings.TrimSpace(line); app != "" {
			apps = append(apps, app)
		}
	}
	return apps
}
