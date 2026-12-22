package wlroutput

import (
	"encoding/binary"
	"io"
	"net"
	"path/filepath"
	"testing"
	"testing/synctest"
	"time"

	wlclient "github.com/duxlabs-dev/dux-go/wayland/client"
	mocks_wlcontext "github.com/duxlabs-dev/dux-shell/core/internal/mocks/wlcontext"
	"github.com/duxlabs-dev/dux-shell/core/internal/proto/wlr_output_management"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"
)

// Compositors treat a request on an already destroyed object as a protocol
// error and disconnect the client.
func TestApplyConfiguration_UnknownHead(t *testing.T) {
	sock := filepath.Join(t.TempDir(), "wayland-test")
	ln, err := net.ListenUnix("unix", &net.UnixAddr{Name: sock, Net: "unix"})
	require.NoError(t, err)
	t.Cleanup(func() { ln.Close() })

	display, err := wlclient.Connect(sock)
	require.NoError(t, err)

	wlCtx := mocks_wlcontext.NewMockWaylandContext(t)
	wlCtx.EXPECT().PostAndWait(mock.Anything).RunAndReturn(func(fn func() error) error { return fn() })
	m := &Manager{
		wlCtx:   wlCtx,
		manager: wlr_output_management.NewZwlrOutputManagerV1(display.Context()),
	}

	synctest.Test(t, func(t *testing.T) {
		err := m.ApplyConfiguration([]HeadConfig{{Name: "NOPE-1", Enabled: true}}, true)
		assert.EqualError(t, err, "head not found: NOPE-1")
		time.Sleep(time.Minute)
	})

	display.Context().Close()
	conn, err := ln.Accept()
	require.NoError(t, err)
	defer conn.Close()
	data, err := io.ReadAll(conn)
	require.NoError(t, err)

	const destroyOpcode = 4
	destroys := 0
	for len(data) >= 8 {
		header := binary.LittleEndian.Uint32(data[4:8])
		if header&0xffff == destroyOpcode {
			destroys++
		}
		data = data[header>>16:]
	}
	assert.Equal(t, 1, destroys)
}
