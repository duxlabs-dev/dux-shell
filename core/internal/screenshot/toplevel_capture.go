package screenshot

import (
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/duxlabs-dev/dux-go/wayland/client"
	proto "github.com/duxlabs-dev/dux-shell/core/internal/proto/ext_image_capture"
)

const toplevelCaptureTimeout = time.Second

var (
	errToplevelGone    = errors.New("window is no longer available")
	errToplevelResized = errors.New("window size changed during capture")
)

type toplevelCapturer struct {
	list    *proto.ExtForeignToplevelListV1
	sources *proto.ExtForeignToplevelImageCaptureSourceManagerV1
	copier  *proto.ExtImageCopyCaptureManagerV1
	handles map[string]*proto.ExtForeignToplevelHandleV1
}

func (s *Screenshoter) bindToplevelCapture(e client.RegistryGlobalEvent) {
	t := &s.toplevels
	switch e.Interface {
	case proto.ExtForeignToplevelListV1InterfaceName:
		list := proto.NewExtForeignToplevelListV1(s.ctx)
		list.SetToplevelHandler(func(e proto.ExtForeignToplevelListV1ToplevelEvent) {
			handle := e.Toplevel
			handle.SetIdentifierHandler(func(e proto.ExtForeignToplevelHandleV1IdentifierEvent) {
				if t.handles == nil {
					t.handles = make(map[string]*proto.ExtForeignToplevelHandleV1)
				}
				t.handles[e.Identifier] = handle
			})
		})
		if err := s.registry.Bind(e.Name, e.Interface, 1, list); err == nil {
			t.list = list
		}

	case proto.ExtForeignToplevelImageCaptureSourceManagerV1InterfaceName:
		sources := proto.NewExtForeignToplevelImageCaptureSourceManagerV1(s.ctx)
		if err := s.registry.Bind(e.Name, e.Interface, 1, sources); err == nil {
			t.sources = sources
		}

	case proto.ExtImageCopyCaptureManagerV1InterfaceName:
		copier := proto.NewExtImageCopyCaptureManagerV1(s.ctx)
		if err := s.registry.Bind(e.Name, e.Interface, 1, copier); err == nil {
			t.copier = copier
		}
	}
}

func (t *toplevelCapturer) supported() bool {
	return t.list != nil && t.sources != nil && t.copier != nil
}

// The returned buffer is premultiplied ARGB8888.
func (s *Screenshoter) captureToplevel(identifier string) (*ShmBuffer, error) {
	_ = s.ctx.SetReadDeadline(time.Now().Add(toplevelCaptureTimeout))
	defer func() { _ = s.ctx.SetReadDeadline(time.Time{}) }()

	if _, ok := s.toplevels.handles[identifier]; !ok {
		if err := s.roundtrip(); err != nil {
			return nil, fmt.Errorf("await toplevels: %w", err)
		}
	}
	handle, ok := s.toplevels.handles[identifier]
	if !ok {
		return nil, fmt.Errorf("no toplevel with identifier %q", identifier)
	}

	source, err := s.toplevels.sources.CreateSource(handle)
	if err != nil {
		return nil, fmt.Errorf("create capture source: %w", err)
	}
	defer source.Destroy()

	var options uint32
	if s.config.Cursor == CursorOn {
		options = uint32(proto.ExtImageCopyCaptureManagerV1OptionsPaintCursors)
	}
	session, err := s.toplevels.copier.CreateSession(source, options)
	if err != nil {
		return nil, fmt.Errorf("create capture session: %w", err)
	}
	defer session.Destroy()

	var width, height int
	var formats []PixelFormat
	var constrained, stopped bool
	session.SetBufferSizeHandler(func(e proto.ExtImageCopyCaptureSessionV1BufferSizeEvent) {
		width, height = int(e.Width), int(e.Height)
	})
	session.SetShmFormatHandler(func(e proto.ExtImageCopyCaptureSessionV1ShmFormatEvent) {
		formats = append(formats, PixelFormat(e.Format))
	})
	session.SetDoneHandler(func(proto.ExtImageCopyCaptureSessionV1DoneEvent) { constrained = true })
	session.SetStoppedHandler(func(proto.ExtImageCopyCaptureSessionV1StoppedEvent) { stopped = true })

	for !constrained && !stopped {
		if err := s.ctx.Dispatch(); err != nil {
			return nil, fmt.Errorf("await capture constraints: %w", err)
		}
	}
	if stopped {
		return nil, errToplevelGone
	}
	if width <= 0 || height <= 0 || !slices.Contains(formats, FormatARGB8888) {
		return nil, fmt.Errorf("unusable capture constraints: %dx%d %v", width, height, formats)
	}

	buf, err := CreateShmBuffer(width, height, width*4)
	if err != nil {
		return nil, fmt.Errorf("create buffer: %w", err)
	}
	buf.Format = FormatARGB8888

	if err := s.copyToplevelFrame(session, buf); err != nil {
		buf.Close()
		return nil, err
	}
	return buf, nil
}

func (s *Screenshoter) copyToplevelFrame(session *proto.ExtImageCopyCaptureSessionV1, buf *ShmBuffer) error {
	pool, err := s.shm.CreatePool(buf.Fd(), int32(buf.Size()))
	if err != nil {
		return fmt.Errorf("create pool: %w", err)
	}
	defer pool.Destroy()

	wlBuf, err := pool.CreateBuffer(0, int32(buf.Width), int32(buf.Height), int32(buf.Stride), uint32(buf.Format))
	if err != nil {
		return fmt.Errorf("create wl_buffer: %w", err)
	}
	defer wlBuf.Destroy()

	frame, err := session.CreateFrame()
	if err != nil {
		return fmt.Errorf("create frame: %w", err)
	}
	defer frame.Destroy()

	var ready bool
	var failure error
	frame.SetReadyHandler(func(proto.ExtImageCopyCaptureFrameV1ReadyEvent) { ready = true })
	frame.SetFailedHandler(func(e proto.ExtImageCopyCaptureFrameV1FailedEvent) {
		switch proto.ExtImageCopyCaptureFrameV1FailureReason(e.Reason) {
		case proto.ExtImageCopyCaptureFrameV1FailureReasonStopped:
			failure = errToplevelGone
		case proto.ExtImageCopyCaptureFrameV1FailureReasonBufferConstraints:
			failure = errToplevelResized
		default:
			failure = errors.New("frame capture failed")
		}
	})

	if err := errors.Join(
		frame.AttachBuffer(wlBuf),
		frame.DamageBuffer(0, 0, int32(buf.Width), int32(buf.Height)),
		frame.Capture(),
	); err != nil {
		return fmt.Errorf("request frame: %w", err)
	}

	for !ready && failure == nil {
		if err := s.ctx.Dispatch(); err != nil {
			return fmt.Errorf("await frame: %w", err)
		}
	}
	return failure
}
