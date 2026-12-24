package plugins

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// recorder keeps the URLs it was asked for, also those the server never sees.
type recorder struct {
	http.RoundTripper
	urls []string
}

func (r *recorder) RoundTrip(request *http.Request) (*http.Response, error) {
	r.urls = append(r.urls, request.URL.String())
	return r.RoundTripper.RoundTrip(request)
}

// fetchTestServer answers for every host name on one TLS listener, so redirects between
// names can be followed without DNS.
func fetchTestServer(t *testing.T, handler http.HandlerFunc) *recorder {
	t.Helper()
	server := httptest.NewTLSServer(handler)
	t.Cleanup(server.Close)

	pool := x509.NewCertPool()
	pool.AddCert(server.Certificate())
	address := server.Listener.Addr().String()
	return &recorder{RoundTripper: &http.Transport{
		TLSClientConfig: &tls.Config{RootCAs: pool, ServerName: "example.com"},
		DialContext: func(ctx context.Context, network, _ string) (net.Conn, error) {
			return (&net.Dialer{}).DialContext(ctx, network, address)
		},
	}}
}

func TestCheckFetchURL(t *testing.T) {
	hosts := []string{"api.example.com", "*.cdn.example.com"}
	allowed := []string{"https://api.example.com/v1", "https://API.example.com:443/", "https://a.cdn.example.com/x", "https://a.b.cdn.example.com/"}
	refused := []string{
		"http://api.example.com/", "https://api.example.com:8443/", "https://user:pw@api.example.com/",
		"https://evil.example/", "https://api.example.com.evil.example/", "https://cdn.example.com/",
		"https://xcdn.example.com/", "https://127.0.0.1/", "https://[::1]/", "ftp://api.example.com/", "https:///path",
	}
	for _, raw := range allowed {
		u, err := url.Parse(raw)
		require.NoError(t, err)
		assert.NoError(t, checkFetchURL(u, hosts), raw)
	}
	for _, raw := range refused {
		u, err := url.Parse(raw)
		require.NoError(t, err)
		assert.Error(t, checkFetchURL(u, hosts), raw)
	}
	u, _ := url.Parse("https://api.example.com/")
	assert.Error(t, checkFetchURL(u, nil))
	assert.NoError(t, checkFetchURL(u, []string{"*"}))
}

func TestFetchRedirects(t *testing.T) {
	transport := fetchTestServer(t, func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/to-granted":
			http.Redirect(w, r, "https://img.cdn.example.com/final", http.StatusFound)
		case "/to-other":
			http.Redirect(w, r, "https://internal.example/secret", http.StatusFound)
		case "/to-http":
			http.Redirect(w, r, "http://api.example.com/final", http.StatusFound)
		case "/loop":
			http.Redirect(w, r, "https://api.example.com/loop", http.StatusFound)
		default:
			_, _ = io.WriteString(w, "body of "+r.Host)
		}
	})
	hosts := []string{"api.example.com", "*.cdn.example.com"}
	get := func(path string) (FetchResult, error) {
		transport.urls = nil
		return fetch(context.Background(), fetchRequest{URL: "https://api.example.com" + path, Hosts: hosts}, transport)
	}

	result, err := get("/to-granted")
	require.NoError(t, err)
	assert.Equal(t, FetchResult{Status: 200, Body: "body of img.cdn.example.com", ContentType: "text/plain; charset=utf-8"}, result)

	for _, path := range []string{"/to-other", "/to-http"} {
		_, err := get(path)
		assert.Error(t, err, path)
		assert.Equal(t, []string{"https://api.example.com" + path}, transport.urls)
	}
	_, err = get("/loop")
	assert.Error(t, err)
	assert.Len(t, transport.urls, fetchMaxRedirects)

	transport.urls = nil
	_, err = fetch(context.Background(), fetchRequest{URL: "https://internal.example/secret", Hosts: hosts}, transport)
	assert.Error(t, err)
	assert.Empty(t, transport.urls)
}

func TestFetchRequestAndResponseLimits(t *testing.T) {
	type received struct {
		*http.Request
		body string
	}
	requests := make(chan received, 1)
	transport := fetchTestServer(t, func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/big" {
			_, _ = w.Write(make([]byte, fetchMaxResponse+100))
			return
		}
		data, _ := io.ReadAll(r.Body)
		requests <- received{r, string(data)}
		w.WriteHeader(http.StatusTeapot)
	})
	hosts := []string{"api.example.com"}

	result, err := fetch(context.Background(), fetchRequest{
		URL:    "https://api.example.com/submit",
		Method: "post",
		Headers: map[string]string{
			"Authorization": "Bearer key", "Cookie": "session=1", "Host": "evil.example",
			"X-Injected": "a\r\nX-Other: b", "Content-Type": "application/json",
		},
		Body:  `{"a":1}`,
		Hosts: hosts,
	}, transport)
	require.NoError(t, err)
	assert.Equal(t, http.StatusTeapot, result.Status)
	got := <-requests
	assert.Equal(t, http.MethodPost, got.Method)
	assert.Equal(t, `{"a":1}`, got.body)
	assert.Equal(t, "api.example.com", got.Host)
	assert.Equal(t, "Bearer key", got.Header.Get("Authorization"))
	assert.Equal(t, "application/json", got.Header.Get("Content-Type"))
	assert.Empty(t, got.Header.Get("Cookie"))
	assert.Empty(t, got.Header.Get("X-Injected"))
	assert.Empty(t, got.Header.Get("X-Other"))

	result, err = fetch(context.Background(), fetchRequest{URL: "https://api.example.com/big", Hosts: hosts}, transport)
	require.NoError(t, err)
	assert.True(t, result.Truncated)
	assert.Len(t, result.Body, fetchMaxResponse)

	for _, request := range []fetchRequest{
		{URL: "https://api.example.com/", Method: "CONNECT", Hosts: hosts},
		{URL: "https://api.example.com/", Method: "POST", Body: strings.Repeat("x", fetchMaxBody+1), Hosts: hosts},
	} {
		_, err := fetch(context.Background(), request, transport)
		assert.Error(t, err, request.Method)
	}
}

func TestFetchConnectsOnlyToPublicAddresses(t *testing.T) {
	for _, address := range []string{"127.0.0.1", "10.1.2.3", "192.168.1.1", "172.16.0.1", "169.254.169.254", "100.64.0.1", "0.0.0.0", "224.0.0.1", "::1", "fe80::1", "fc00::1", "::ffff:127.0.0.1", "::ffff:10.0.0.1", "64:ff9b::7f00:1", "2002:7f00:1::1", "2001:db8::1", "2001::1", "::127.0.0.1", "::ffff:0:7f00:1", "fec0::1", "ff02::1"} {
		if publicAddress(net.ParseIP(address)) {
			t.Errorf("%s was taken for a public address", address)
		}
	}
	for _, address := range []string{"1.1.1.1", "93.184.216.34", "2606:4700:4700::1111", "2a01:4f8::1", "2001:4860:4860::8888"} {
		if !publicAddress(net.ParseIP(address)) {
			t.Errorf("%s was not taken for a public address", address)
		}
	}

	// Checked where the connection is made, whatever name it was made for.
	server := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		t.Error("the request reached a server on this computer")
	}))
	defer server.Close()
	port := server.Listener.Addr().(*net.TCPAddr).Port
	transport := publicTransport().(*http.Transport)
	for _, host := range []string{"127.0.0.1", "localhost"} {
		_, err := transport.DialContext(context.Background(), "tcp", net.JoinHostPort(host, strconv.Itoa(port)))
		assert.ErrorContains(t, err, "not a public address", host)
	}
}
