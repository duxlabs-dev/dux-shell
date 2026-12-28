package server

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"sync"
	"testing"
	"testing/synctest"
	"time"

	"github.com/duxlabs-dev/dux-go/files"
	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/apppicker"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/wlroutput"
	"github.com/duxlabs-dev/dux-shell/core/pkg/ipp"
	"github.com/stretchr/testify/require"
)

func TestSubscribeStreams(t *testing.T) {
	for _, snapshot := range []bool{false, true} {
		t.Run(fmt.Sprintf("snapshot=%t", snapshot), func(t *testing.T) {
			synctest.Test(t, func(t *testing.T) {
				originalPicker, originalOutput := appPickerManager, wlrOutputManager
				appPickerManager = apppicker.NewManager()
				wlrOutputManager = &wlroutput.Manager{}
				defer func() {
					appPickerManager.Close()
					appPickerManager, wlrOutputManager = originalPicker, originalOutput
				}()

				services := []any{"browser", 123, "unavailable"}
				if snapshot {
					services = append(services, "wlroutput")
				}
				serverConn, clientConn := net.Pipe()
				defer serverConn.Close()
				defer clientConn.Close()
				writer := ipc.NewConnWriter(serverConn)
				done := make(chan struct{})
				go func() {
					defer close(done)
					handleSubscribe(context.Background(), writer, ipc.Request{ID: 24, Params: map[string]any{"services": services}})
				}()

				decoder := json.NewDecoder(clientConn)
				readEvent := func(service string, expected any) {
					t.Helper()
					var response ipc.Response[struct {
						Service string          `json:"service"`
						Data    json.RawMessage `json:"data"`
					}]
					require.NoError(t, decoder.Decode(&response))
					require.Equal(t, 24, response.ID)
					require.Empty(t, response.Error)
					require.NotNil(t, response.Result)
					require.Equal(t, service, response.Result.Service)
					data, err := json.Marshal(expected)
					require.NoError(t, err)
					require.JSONEq(t, string(data), string(response.Result.Data))
				}

				readEvent("server", getServerInfo())
				if snapshot {
					readEvent("wlroutput", wlrOutputManager.GetState())
				}
				event := apppicker.OpenEvent{Target: "https://example.com", RequestType: "url"}
				appPickerManager.RequestOpen(event)
				readEvent("browser.open_requested", event)

				notifyCapabilityChange()
				readEvent("server", getServerInfo())
				require.NoError(t, clientConn.Close())
				appPickerManager.RequestOpen(event)
				<-done
				synctest.Wait()
				require.False(t, capabilitySubscribers.Has(fmt.Sprintf("meta-client-%p-capabilities", writer)))
			})
		})
	}
}

func TestSubscribeInitialWriteFailure(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		serverConn, clientConn := net.Pipe()
		defer serverConn.Close()
		require.NoError(t, clientConn.Close())
		writer := ipc.NewConnWriter(serverConn)
		handleSubscribe(context.Background(), writer, ipc.Request{Params: map[string]any{"services": []any{"unavailable"}}})
		synctest.Wait()
		require.False(t, capabilitySubscribers.Has(fmt.Sprintf("meta-client-%p-capabilities", writer)))
	})
}

func TestSubscribeFilesDeliversWatchBatches(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		original := filesService
		filesService = files.NewService(&filesEvents, t.TempDir(), nil)
		defer func() {
			filesService.Close()
			filesService = original
		}()

		type stream struct {
			conn    net.Conn
			decoder *json.Decoder
			cancel  context.CancelFunc
			done    chan struct{}
		}
		subscribe := func(services ...any) stream {
			serverConn, clientConn := net.Pipe()
			ctx, cancel := context.WithCancel(context.Background())
			s := stream{conn: clientConn, decoder: json.NewDecoder(clientConn), cancel: cancel, done: make(chan struct{})}
			go func() {
				defer close(s.done)
				defer serverConn.Close()
				handleSubscribe(ctx, ipc.NewConnWriter(serverConn), ipc.Request{ID: 25, Params: map[string]any{"services": services}})
			}()
			var first ipc.Response[ServiceEvent]
			require.NoError(t, s.decoder.Decode(&first))
			require.Equal(t, "server", first.Result.Service)
			return s
		}
		next := func(s stream) (ipc.Response[json.RawMessage], error) {
			require.NoError(t, s.conn.SetReadDeadline(time.Now().Add(time.Second)))
			var response ipc.Response[json.RawMessage]
			return response, s.decoder.Decode(&response)
		}

		subscriber := subscribe("browser", "files")
		bystander := subscribe("browser")

		payload := map[string]any{"watchId": "w1", "kind": "batch", "seq": float64(1), "removed": []any{"old.txt"}}
		filesEvents.Publish("files:w1", payload)
		filesEvents.Publish("sizes", map[string]any{"scanId": "s1", "done": true})

		response, err := next(subscriber)
		require.NoError(t, err)
		require.Equal(t, 25, response.ID)
		require.JSONEq(t, `{"service":"files","data":{"watchId":"w1","kind":"batch","seq":1,"removed":["old.txt"]}}`, string(*response.Result))

		_, err = next(subscriber)
		require.True(t, errors.Is(err, os.ErrDeadlineExceeded), "the sizes topic is not forwarded, got %v", err)
		_, err = next(bystander)
		require.True(t, errors.Is(err, os.ErrDeadlineExceeded), "a client without the files service gets no batches, got %v", err)

		for _, s := range []stream{subscriber, bystander} {
			s.cancel()
			<-s.done
			require.NoError(t, s.conn.Close())
		}
		synctest.Wait()
		require.Zero(t, filesEvents.broker.Len(), "no channel outlives its subscription")
	})
}

func stallCups(t *testing.T) (requested <-chan struct{}, answer func()) {
	t.Helper()
	arrived := make(chan struct{}, 1)
	release := make(chan struct{})
	answer = sync.OnceFunc(func() { close(release) })
	noPrinters, err := ipp.NewResponse(ipp.StatusErrorNotFound, 1).Encode()
	require.NoError(t, err)
	fake := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		select {
		case arrived <- struct{}{}:
		default:
		}
		<-release
		_, _ = w.Write(noPrinters)
	}))
	t.Cleanup(fake.Close)
	t.Cleanup(answer)

	address, err := url.Parse(fake.URL)
	require.NoError(t, err)
	t.Setenv("DMS_IPP_HOST", address.Hostname())
	t.Setenv("DMS_IPP_PORT", address.Port())
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", "unix:path="+t.TempDir()+"/absent")

	original := cupsEverAvailable
	cupsEverAvailable = false
	t.Cleanup(func() { cupsEverAvailable = original })
	return arrived, answer
}

func TestSubscribeAnswersBeforeCups(t *testing.T) {
	_, answer := stallCups(t)

	serverConn, clientConn := net.Pipe()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		handleSubscribe(ctx, ipc.NewConnWriter(serverConn), ipc.Request{ID: 26, Params: map[string]any{"services": []any{"cups"}}})
	}()
	defer func() {
		answer()
		cancel()
		clientConn.Close()
		<-done
	}()

	decoder := json.NewDecoder(clientConn)
	next := func() ServiceEvent {
		require.NoError(t, clientConn.SetReadDeadline(time.Now().Add(5*time.Second)))
		var response ipc.Response[ServiceEvent]
		require.NoError(t, decoder.Decode(&response))
		return *response.Result
	}
	capabilities := func(event ServiceEvent) any {
		require.Equal(t, "server", event.Service)
		return event.Data.(map[string]any)["capabilities"]
	}

	require.NotContains(t, capabilities(next()), "cups")
	answer()
	require.Equal(t, "cups", next().Service, "a capability that arrives before the state makes DMSService re-dial")
	require.Contains(t, capabilities(next()), "cups")
}

func TestCupsConstructionOutlivesItsSubscriber(t *testing.T) {
	requested, answer := stallCups(t)

	var wg sync.WaitGroup
	events := make(chan ServiceEvent, 1)
	stop := make(chan struct{})
	subscribed := make(chan struct{})
	go func() {
		defer close(subscribed)
		subscribeCups(&wg, events, stop, "gone")
	}()
	<-requested

	probed := make(chan struct{})
	go func() {
		defer close(probed)
		getServerInfo()
	}()
	select {
	case <-probed:
	case <-time.After(5 * time.Second):
		t.Error("another client's capability list waits for CUPS")
	}

	close(stop)
	answer()
	<-subscribed
	wg.Wait()
	close(events)
	require.Empty(t, events)
	require.Nil(t, cupsManager)
	require.Zero(t, cupsSubscriberCount)
}
