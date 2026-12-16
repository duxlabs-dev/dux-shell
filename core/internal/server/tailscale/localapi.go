package tailscale

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/netip"
	"net/url"

	tsapi "github.com/duxlabs-dev/dux-go/tailscale"
)

type prefs struct {
	ExitNodeAllowLANAccess bool
	RouteAll               bool
	CorpDNS                bool
	ShieldsUp              bool
	RunSSH                 bool
	Hostname               string
	OperatorUser           string
	ControlURL             string
	AdvertiseRoutes        []netip.Prefix
}

// maskedPrefs is the slice of ipn.MaskedPrefs this service edits. The *Set
// flags tell tailscaled which fields the PATCH carries.
type maskedPrefs struct {
	WantRunning               bool           `json:",omitempty"`
	WantRunningSet            bool           `json:",omitempty"`
	ExitNodeID                string         `json:",omitempty"`
	ExitNodeIDSet             bool           `json:",omitempty"`
	ExitNodeIPSet             bool           `json:",omitempty"`
	ExitNodeAllowLANAccess    bool           `json:",omitempty"`
	ExitNodeAllowLANAccessSet bool           `json:",omitempty"`
	RouteAll                  bool           `json:",omitempty"`
	RouteAllSet               bool           `json:",omitempty"`
	CorpDNS                   bool           `json:",omitempty"`
	CorpDNSSet                bool           `json:",omitempty"`
	ShieldsUp                 bool           `json:",omitempty"`
	ShieldsUpSet              bool           `json:",omitempty"`
	RunSSH                    bool           `json:",omitempty"`
	RunSSHSet                 bool           `json:",omitempty"`
	Hostname                  string         `json:",omitempty"`
	HostnameSet               bool           `json:",omitempty"`
	AdvertiseRoutes           []netip.Prefix `json:",omitempty"`
	AdvertiseRoutesSet        bool           `json:",omitempty"`
}

// loginProfile is the slice of ipn.LoginProfile this service reads.
type loginProfile struct {
	ID             string
	Name           string
	NetworkProfile networkProfile
}

type networkProfile struct {
	DomainName  string
	DisplayName string
}

// localClient adds the prefs, profile and login calls DMS makes on top of the
// read-only LocalAPI client.
type localClient struct {
	*tsapi.Client
}

func newLocalClient(socketPath string) *localClient {
	return &localClient{tsapi.NewClient(socketPath)}
}

func (c *localClient) WatchIPNBus(ctx context.Context, mask tsapi.NotifyWatchOpt) (ipnBusWatcher, error) {
	w, err := c.Client.WatchIPNBus(ctx, mask)
	if err != nil {
		return nil, err
	}
	return w, nil
}

func (c *localClient) GetPrefs(ctx context.Context) (*prefs, error) {
	var p prefs
	if err := c.GetJSON(ctx, "/localapi/v0/prefs", &p); err != nil {
		return nil, err
	}
	return &p, nil
}

func (c *localClient) EditPrefs(ctx context.Context, mp *maskedPrefs) error {
	body, err := json.Marshal(mp)
	if err != nil {
		return err
	}
	return c.Send(ctx, http.MethodPatch, "/localapi/v0/prefs", body)
}

func (c *localClient) StartLoginInteractive(ctx context.Context) error {
	return c.Send(ctx, http.MethodPost, "/localapi/v0/login-interactive", nil)
}

func (c *localClient) Logout(ctx context.Context) error {
	return c.Send(ctx, http.MethodPost, "/localapi/v0/logout", nil)
}

func (c *localClient) ProfileStatus(ctx context.Context) (current loginProfile, all []loginProfile, err error) {
	if err = c.GetJSON(ctx, "/localapi/v0/profiles/current", &current); err != nil {
		return
	}
	err = c.GetJSON(ctx, "/localapi/v0/profiles/", &all)
	return
}

func (c *localClient) SwitchProfile(ctx context.Context, id string) error {
	return c.Send(ctx, http.MethodPost, "/localapi/v0/profiles/"+url.PathEscape(id), nil)
}

func (c *localClient) DeleteProfile(ctx context.Context, id string) error {
	return c.Send(ctx, http.MethodDelete, "/localapi/v0/profiles/"+url.PathEscape(id), nil)
}

func (c *localClient) SuggestExitNode(ctx context.Context) (ExitNodeSuggestion, error) {
	var s ExitNodeSuggestion
	err := c.GetJSON(ctx, "/localapi/v0/suggest-exit-node", &s)
	return s, err
}

// CheckIPForwarding returns tailscaled's forwarding warning as an error.
func (c *localClient) CheckIPForwarding(ctx context.Context) error {
	var res struct{ Warning string }
	if err := c.GetJSON(ctx, "/localapi/v0/check-ip-forwarding", &res); err != nil {
		return err
	}
	if res.Warning != "" {
		return errors.New(res.Warning)
	}
	return nil
}
