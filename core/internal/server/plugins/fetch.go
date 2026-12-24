package plugins

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"strings"
	"syscall"
	"time"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-go/ipc/params"
)

const (
	fetchTimeout      = 15 * time.Second
	fetchMaxResponse  = 2 << 20
	fetchMaxBody      = 256 << 10
	fetchMaxRedirects = 5
	fetchMaxHeaders   = 32
)

// FetchResult is what a sandboxed plugin gets back for a request the shell made for it.
type FetchResult struct {
	Status      int    `json:"status"`
	Body        string `json:"body"`
	ContentType string `json:"contentType,omitempty"`
	Truncated   bool   `json:"truncated,omitempty"`
}

type fetchRequest struct {
	URL     string
	Method  string
	Headers map[string]string
	Body    string
	// Hosts the plugin was granted: a name, or "*.name" for its subdomains.
	Hosts []string
}

// Headers a plugin does not get to set: they belong to the connection or would speak for the user.
var fetchBlockedHeaders = map[string]bool{
	"host": true, "content-length": true, "connection": true, "transfer-encoding": true,
	"upgrade": true, "te": true, "trailer": true, "cookie": true, "proxy-authorization": true,
	"proxy-connection": true, "keep-alive": true,
}

var fetchMethods = map[string]bool{"GET": true, "HEAD": true, "POST": true, "PUT": true, "PATCH": true, "DELETE": true}

func fetchHostGranted(host string, hosts []string) bool {
	host = strings.ToLower(host)
	for _, pattern := range hosts {
		pattern = strings.ToLower(pattern)
		// "*" alone is every host. Which addresses it may be at is the dialer's to say.
		if pattern == host || pattern == "*" {
			return true
		}
		if suffix, ok := strings.CutPrefix(pattern, "*"); ok && strings.HasPrefix(suffix, ".") && strings.HasSuffix(host, suffix) && len(host) > len(suffix) {
			return true
		}
	}
	return false
}

// publicAddress says if an address is one on the internet: not this computer, not a
// private or link-local network, not a range set aside for something else.
func publicAddress(ip net.IP) bool {
	if four := ip.To4(); four != nil {
		ip = four
		if four[0] == 0 || four[0] >= 224 || (four[0] == 100 && four[1]&0xc0 == 64) || (four[0] == 192 && four[1] == 0 && four[2] == 0) || (four[0] == 198 && four[1]&0xfe == 18) {
			return false
		}
	} else if ip[0]&0xe0 != 0x20 || ip[0] == 0x20 && (ip[1] == 0x01 && (ip[2] == 0 && ip[3] == 0 || ip[2] == 0x0d && ip[3] == 0xb8) || ip[1] == 0x02) {
		// Only what is handed out as global (2000::/3), and of that not Teredo, documentation
		// and 6to4, which carry or stand for other addresses.
		return false
	}
	return ip.IsGlobalUnicast() && !ip.IsPrivate() && !ip.IsLoopback() && !ip.IsLinkLocalUnicast() && !ip.IsUnspecified()
}

// publicTransport connects only to public addresses: a granted name that resolves to this
// computer or the local network is refused where the connection is made, so that what was
// checked is what is dialed.
func publicTransport() http.RoundTripper {
	dialer := &net.Dialer{
		Timeout: fetchTimeout,
		Control: func(network, address string, _ syscall.RawConn) error {
			host, _, err := net.SplitHostPort(address)
			if err != nil {
				return err
			}
			if ip := net.ParseIP(host); ip == nil || !publicAddress(ip) {
				return fmt.Errorf("not a public address: %s", host)
			}
			return nil
		},
	}
	return &http.Transport{
		// No proxy of the environment's: it would be the one to connect.
		DialContext:           dialer.DialContext,
		TLSHandshakeTimeout:   fetchTimeout,
		ResponseHeaderTimeout: fetchTimeout,
		MaxIdleConns:          4,
		IdleConnTimeout:       30 * time.Second,
	}
}

var fetchTransport = publicTransport()

// PublicClient makes requests the way a plugin's are made: https to public hosts, also
// after a redirect. For the shell's other programs that fetch an address a plugin named.
func PublicClient(timeout time.Duration) *http.Client {
	client := fetchClient(fetchTransport, []string{"*"})
	client.Timeout = timeout
	return client
}

// fetchClient follows redirects only where the first request could have gone. No cookie
// jar: nothing carries over from one request to the next.
func fetchClient(transport http.RoundTripper, hosts []string) *http.Client {
	return &http.Client{
		Transport: transport,
		CheckRedirect: func(next *http.Request, via []*http.Request) error {
			if len(via) >= fetchMaxRedirects {
				return errors.New("too many redirects")
			}
			return checkFetchURL(next.URL, hosts)
		},
	}
}

// CheckPublicURL says why an address is not one PublicClient may be asked for.
func CheckPublicURL(rawURL string) error {
	u, err := url.Parse(rawURL)
	if err != nil {
		return errors.New("not a URL")
	}
	return checkFetchURL(u, []string{"*"})
}

// checkFetchURL holds for the first request and for every redirect after it.
func checkFetchURL(u *url.URL, hosts []string) error {
	if u.Scheme != "https" {
		return errors.New("only https can be fetched")
	}
	if u.User != nil {
		return errors.New("URLs with credentials cannot be fetched")
	}
	if port := u.Port(); port != "" && port != "443" {
		return errors.New("only the default https port can be used")
	}
	host := u.Hostname()
	if host == "" || net.ParseIP(host) != nil {
		return errors.New("only host names can be fetched")
	}
	if !fetchHostGranted(host, hosts) {
		return fmt.Errorf("host not granted: %s", host)
	}
	return nil
}

func fetch(ctx context.Context, req fetchRequest, transport http.RoundTripper) (FetchResult, error) {
	u, err := url.Parse(req.URL)
	if err != nil {
		return FetchResult{}, errors.New("not a URL")
	}
	if err := checkFetchURL(u, req.Hosts); err != nil {
		return FetchResult{}, err
	}

	method := strings.ToUpper(req.Method)
	if method == "" {
		method = http.MethodGet
	}
	if !fetchMethods[method] {
		return FetchResult{}, fmt.Errorf("method not allowed: %s", req.Method)
	}
	if len(req.Body) > fetchMaxBody {
		return FetchResult{}, errors.New("request body too large")
	}
	if len(req.Headers) > fetchMaxHeaders {
		return FetchResult{}, errors.New("too many headers")
	}

	ctx, cancel := context.WithTimeout(ctx, fetchTimeout)
	defer cancel()

	var body io.Reader
	if req.Body != "" {
		body = strings.NewReader(req.Body)
	}
	httpReq, err := http.NewRequestWithContext(ctx, method, u.String(), body)
	if err != nil {
		return FetchResult{}, errors.New("not a request")
	}
	for name, value := range req.Headers {
		if fetchBlockedHeaders[strings.ToLower(name)] || strings.ContainsAny(name+value, "\r\n") {
			continue
		}
		httpReq.Header.Set(name, value)
	}
	if httpReq.Header.Get("User-Agent") == "" {
		httpReq.Header.Set("User-Agent", "DuxShell-Plugin/1.0")
	}

	resp, err := fetchClient(transport, req.Hosts).Do(httpReq)
	if err != nil {
		var urlErr *url.Error
		if errors.As(err, &urlErr) {
			return FetchResult{}, urlErr.Err
		}
		return FetchResult{}, err
	}
	defer resp.Body.Close()

	data, err := io.ReadAll(io.LimitReader(resp.Body, fetchMaxResponse+1))
	if err != nil {
		return FetchResult{}, err
	}
	result := FetchResult{Status: resp.StatusCode, ContentType: resp.Header.Get("Content-Type")}
	if len(data) > fetchMaxResponse {
		data = data[:fetchMaxResponse]
		result.Truncated = true
	}
	result.Body = string(data)
	return result, nil
}

func stringMap(value any) map[string]string {
	raw, ok := value.(map[string]any)
	if !ok {
		return nil
	}
	out := make(map[string]string, len(raw))
	for key, entry := range raw {
		if text, ok := entry.(string); ok {
			out[key] = text
		}
	}
	return out
}

// grantedHosts are the hosts the shell says the plugin was granted. None is no host at all.
func grantedHosts(values map[string]any) []string {
	list, _ := params.Get[[]any](values, "hosts")
	hosts := make([]string, 0, len(list))
	for _, entry := range list {
		if host, ok := entry.(string); ok && host != "" {
			hosts = append(hosts, host)
		}
	}
	return hosts
}

// HandleFetch makes one https request for a sandboxed plugin. The shell passes the hosts the
// plugin was granted; the request and every redirect has to stay on them.
func HandleFetch(conn *ipc.ConnWriter, req ipc.Request) {
	target, err := params.StringNonEmpty(req.Params, "url")
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	result, err := fetch(context.Background(), fetchRequest{
		URL:     target,
		Method:  params.StringOpt(req.Params, "method", http.MethodGet),
		Headers: stringMap(req.Params["headers"]),
		Body:    params.StringOpt(req.Params, "body", ""),
		Hosts:   grantedHosts(req.Params),
	}, fetchTransport)
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	conn.Respond(req.ID, result)
}
