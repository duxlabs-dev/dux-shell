package tailscale

import (
	"context"
	"io"
	"net"
	"net/http"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestLocalClient_Wire(t *testing.T) {
	type call struct {
		method, uri, body string
	}
	calls := make(chan call, 3)
	mux := http.NewServeMux()
	mux.HandleFunc("/localapi/v0/", func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		calls <- call{r.Method, r.URL.RequestURI(), string(body)}
		switch r.URL.Path {
		case "/localapi/v0/prefs":
			io.WriteString(w, `{"ExitNodeAllowLANAccess":true}`)
		case "/localapi/v0/check-ip-forwarding":
			io.WriteString(w, `{"Warning":"IP forwarding is disabled"}`)
		}
	})
	sock := filepath.Join(t.TempDir(), "ts.sock")
	ln, err := net.Listen("unix", sock)
	require.NoError(t, err)
	srv := &http.Server{Handler: mux}
	go srv.Serve(ln)
	defer srv.Close()

	c := newLocalClient(sock)
	ctx := context.Background()

	p, err := c.GetPrefs(ctx)
	require.NoError(t, err)
	assert.True(t, p.ExitNodeAllowLANAccess)
	assert.Equal(t, call{"GET", "/localapi/v0/prefs", ""}, <-calls)

	require.NoError(t, c.EditPrefs(ctx, &maskedPrefs{ExitNodeIDSet: true, ExitNodeIPSet: true}))
	assert.Equal(t, call{"PATCH", "/localapi/v0/prefs", `{"ExitNodeIDSet":true,"ExitNodeIPSet":true}`}, <-calls)

	require.NoError(t, c.DeleteProfile(ctx, "a/b"))
	assert.Equal(t, call{"DELETE", "/localapi/v0/profiles/a%2Fb", ""}, <-calls)

	assert.EqualError(t, c.CheckIPForwarding(ctx), "IP forwarding is disabled")
	<-calls
}
