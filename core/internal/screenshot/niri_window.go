package screenshot

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"image"
	"image/png"
	"math"
	"net"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/godbus/dbus/v5"
)

const (
	niriScreenshotTimeout = 5 * time.Second
	niriResizeAttempts    = 3
	logindTimeout         = 250 * time.Millisecond
)

// niri up to 26.04 has no window capture protocol. ScreenshotWindow replies before the
// file is written, and always replaces the clipboard.
func captureNiriWindowImage(id uint64, showPointer bool) (image.Image, error) {
	socket := os.Getenv("NIRI_SOCKET")
	if socket == "" {
		return nil, fmt.Errorf("NIRI_SOCKET not set")
	}

	path := filepath.Join(utils.RuntimeDir(), fmt.Sprintf("dms-window-%d.png", os.Getpid()))

	events, err := subscribeNiriEvents(socket)
	if err != nil {
		return nil, err
	}
	defer events.Close()

	if err := requestNiriWindowScreenshot(socket, path, id, showPointer); err != nil {
		return nil, err
	}
	defer os.Remove(path)

	if err := awaitNiriScreenshot(events, path); err != nil {
		return nil, err
	}

	f, err := os.Open(path)
	if err != nil {
		return nil, fmt.Errorf("open niri screenshot: %w", err)
	}
	defer f.Close()

	img, err := png.Decode(f)
	if err != nil {
		return nil, fmt.Errorf("decode niri screenshot: %w", err)
	}
	return img, nil
}

func subscribeNiriEvents(socket string) (net.Conn, error) {
	conn, err := net.DialTimeout("unix", socket, 2*time.Second)
	if err != nil {
		return nil, fmt.Errorf("connect niri socket: %w", err)
	}
	_ = conn.SetDeadline(time.Now().Add(niriScreenshotTimeout))

	if _, err := conn.Write([]byte("\"EventStream\"\n")); err != nil {
		conn.Close()
		return nil, fmt.Errorf("subscribe niri events: %w", err)
	}
	return conn, nil
}

func awaitNiriScreenshot(events net.Conn, path string) error {
	scanner := bufio.NewScanner(events)
	scanner.Buffer(make([]byte, 0, 64<<10), 1<<20)

	for scanner.Scan() {
		var event struct {
			ScreenshotCaptured *struct {
				Path string `json:"path"`
			} `json:"ScreenshotCaptured"`
		}
		if json.Unmarshal(scanner.Bytes(), &event) != nil {
			continue
		}
		if event.ScreenshotCaptured != nil && event.ScreenshotCaptured.Path == path {
			return nil
		}
	}

	if err := scanner.Err(); err != nil {
		return fmt.Errorf("await niri screenshot: %w", err)
	}
	return fmt.Errorf("niri event stream closed before screenshot completed")
}

func requestNiriWindowScreenshot(socket, path string, id uint64, showPointer bool) error {
	_, err := niriRequest(socket, map[string]any{
		"Action": map[string]any{
			"ScreenshotWindow": map[string]any{
				"id":                id,
				"write_to_disk":     true,
				"show_pointer":      showPointer,
				"send_notification": false,
				"path":              path,
			},
		},
	})
	return err
}

func niriRequest(socket string, request any) (json.RawMessage, error) {
	conn, err := net.DialTimeout("unix", socket, 2*time.Second)
	if err != nil {
		return nil, fmt.Errorf("connect niri socket: %w", err)
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(3 * time.Second))

	if err := json.NewEncoder(conn).Encode(request); err != nil {
		return nil, fmt.Errorf("niri request: %w", err)
	}

	var reply struct {
		Ok  json.RawMessage
		Err *string
	}
	if err := json.NewDecoder(conn).Decode(&reply); err != nil {
		return nil, fmt.Errorf("niri reply: %w", err)
	}
	if reply.Err != nil {
		return nil, fmt.Errorf("niri: %s", *reply.Err)
	}
	return reply.Ok, nil
}

type niriWorkspace struct {
	Output         string  `json:"output"`
	IsFocused      bool    `json:"is_focused"`
	ActiveWindowID *uint64 `json:"active_window_id"`
}

func niriFocusedWorkspace() (niriWorkspace, error) {
	raw, err := niriRequest(os.Getenv("NIRI_SOCKET"), "Workspaces")
	if err != nil {
		return niriWorkspace{}, err
	}

	var response struct {
		Workspaces []niriWorkspace
	}
	if err := json.Unmarshal(raw, &response); err != nil {
		return niriWorkspace{}, fmt.Errorf("parse niri workspaces: %w", err)
	}

	i := slices.IndexFunc(response.Workspaces, func(ws niriWorkspace) bool { return ws.IsFocused })
	if i < 0 {
		return niriWorkspace{}, errors.New("no focused niri workspace")
	}
	return response.Workspaces[i], nil
}

// The active window of a workspace leaves out one that is being dragged, and no window is
// focused while a layer surface holds the keyboard.
func niriTargetWindow(workspace niriWorkspace) (uint64, error) {
	raw, err := niriRequest(os.Getenv("NIRI_SOCKET"), "FocusedWindow")
	if err != nil {
		return 0, err
	}

	var response struct {
		FocusedWindow *struct {
			ID uint64 `json:"id"`
		}
	}
	if err := json.Unmarshal(raw, &response); err != nil {
		return 0, fmt.Errorf("parse niri focused window: %w", err)
	}

	if response.FocusedWindow != nil {
		return response.FocusedWindow.ID, nil
	}
	if workspace.ActiveWindowID != nil {
		return *workspace.ActiveWindowID, nil
	}
	return 0, errors.New("no focused window")
}

func (s *Screenshoter) captureNiriWindow() (*CaptureResult, error) {
	if sessionLocked() {
		return nil, errors.New("session is locked")
	}

	workspace, err := niriFocusedWorkspace()
	if err != nil {
		return nil, err
	}
	id, err := niriTargetWindow(workspace)
	if err != nil {
		return nil, err
	}

	scale := 1.0
	if output := s.findOutputByName(workspace.Output); output != nil {
		scale = output.effectiveScale()
	}

	buf, err := s.captureNiriWindowBuffer(id, scale)
	if err != nil {
		return nil, err
	}

	return &CaptureResult{
		Buffer: buf,
		Region: Region{
			Width:  int32(buf.Width),
			Height: int32(buf.Height),
		},
		YInverted: false,
		Format:    uint32(FormatARGB8888),
		Scale:     scale,
	}, nil
}

func (s *Screenshoter) captureNiriWindowBuffer(id uint64, scale float64) (*ShmBuffer, error) {
	if s.toplevels.supported() {
		buf, err := s.captureNiriToplevel(id)
		if err == nil {
			trimRoundingPadding(buf, scale)
			return buf, nil
		}
		if errors.Is(err, errToplevelGone) {
			return nil, err
		}
		log.Debug("direct window capture failed, asking niri for a screenshot", "err", err)
	}

	img, err := captureNiriWindowImage(id, s.config.Cursor == CursorOn)
	if err != nil {
		return nil, err
	}
	return ImageToBuffer(img)
}

func (s *Screenshoter) captureNiriToplevel(id uint64) (*ShmBuffer, error) {
	var buf *ShmBuffer
	var err error
	for range niriResizeAttempts {
		buf, err = s.captureToplevel(strconv.FormatUint(id, 10))
		if !errors.Is(err, errToplevelResized) {
			break
		}
	}
	return buf, err
}

// niri rounds the capture size up at fractional scales but draws the window rounded to
// nearest, which can leave one undrawn row and column.
func trimRoundingPadding(buf *ShmBuffer, scale float64) {
	data := buf.Data()
	drawn := func(x, y int) bool { return data[y*buf.Stride+x*4+3] != 0 }

	if roundsBelow(buf.Width, scale) && !anyIndex(buf.Height, func(y int) bool { return drawn(buf.Width-1, y) }) {
		buf.Width--
	}
	if roundsBelow(buf.Height, scale) && !anyIndex(buf.Width, func(x int) bool { return drawn(x, buf.Height-1) }) {
		buf.Height--
	}
}

func roundsBelow(size int, scale float64) bool {
	logical := math.Floor(float64(size)/scale + 1e-6)
	return logical >= 1 && int(math.Round(logical*scale)) < size
}

func anyIndex(n int, match func(int) bool) bool {
	for i := range n {
		if match(i) {
			return true
		}
	}
	return false
}

// niri keeps logind's LockedHint in sync and refuses window screenshots while locked, but
// does not check that for capture clients. Without logind the state is unknown.
func sessionLocked() bool {
	conn, err := dbus.ConnectSystemBus()
	if err != nil {
		return false
	}
	defer conn.Close()

	ctx, cancel := context.WithTimeout(context.Background(), logindTimeout)
	defer cancel()

	var locked bool
	err = conn.Object("org.freedesktop.login1", "/org/freedesktop/login1/session/auto").
		CallWithContext(ctx, "org.freedesktop.DBus.Properties.Get", 0, "org.freedesktop.login1.Session", "LockedHint").
		Store(&locked)
	return err == nil && locked
}
