package tailscale

import (
	"net/netip"
	"testing"
	"time"

	tsapi "github.com/duxlabs-dev/dux-go/tailscale"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func makeTestStatus() *tsapi.Status {
	return &tsapi.Status{
		Version:      "1.94.2",
		BackendState: "Running",
		CurrentTailnet: &tsapi.TailnetStatus{
			Name:           "user@example.com",
			MagicDNSSuffix: "example.ts.net",
		},
		Self: &tsapi.PeerStatus{
			ID:       "node1",
			HostName: "cachyos",
			DNSName:  "cachyos.example.ts.net.",
			OS:       "linux",
			TailscaleIPs: []netip.Addr{
				netip.MustParseAddr("100.85.254.40"),
				netip.MustParseAddr("fd7a:115c:a1e0::1"),
			},
			Online: true,
			UserID: 12345,
		},
		Peer: map[string]*tsapi.PeerStatus{
			"nodekey:01": {
				ID:       "node2",
				HostName: "thinkpad-x390",
				DNSName:  "thinkpad-x390.example.ts.net.",
				OS:       "linux",
				TailscaleIPs: []netip.Addr{
					netip.MustParseAddr("100.97.21.17"),
					netip.MustParseAddr("fd7a:115c:a1e0::2"),
				},
				Online:   true,
				Relay:    "fra",
				UserID:   12345,
				ExitNode: false,
				LastSeen: time.Date(2026, 3, 1, 12, 0, 0, 0, time.UTC),
			},
		},
		User: map[tsapi.UserID]tsapi.UserProfile{
			12345: {
				ID:        12345,
				LoginName: "user@example.com",
			},
		},
	}
}

func TestConvertStatus_Running(t *testing.T) {
	status := makeTestStatus()
	state := convertStatus(status)

	require.NotNil(t, state)
	assert.True(t, state.Connected)
	assert.Equal(t, "1.94.2", state.Version)
	assert.Equal(t, "Running", state.BackendState)
	assert.Equal(t, "example.ts.net", state.MagicDNSSuffix)
	assert.Equal(t, "user@example.com", state.TailnetName)

	// Self
	assert.Equal(t, "cachyos", state.Self.Hostname)
	assert.Equal(t, "cachyos.example.ts.net", state.Self.DNSName)
	assert.Equal(t, "100.85.254.40", state.Self.TailscaleIP)
	assert.Equal(t, "fd7a:115c:a1e0::1", state.Self.TailscaleIPv6)
	assert.Equal(t, "linux", state.Self.OS)
	assert.True(t, state.Self.Online)

	// Peers
	require.Len(t, state.Peers, 1)
	peer := state.Peers[0]
	assert.Equal(t, "thinkpad-x390", peer.Hostname)
	assert.Equal(t, "100.97.21.17", peer.TailscaleIP)
	assert.Equal(t, "fra", peer.Relay)
	assert.Equal(t, "user@example.com", peer.Owner)
	assert.True(t, peer.Online)
}

func TestConvertStatus_NotRunning(t *testing.T) {
	status := &tsapi.Status{
		BackendState: "Stopped",
	}

	state := convertStatus(status)
	assert.False(t, state.Connected)
	assert.Equal(t, "Stopped", state.BackendState)
	assert.Empty(t, state.Peers)
}

func TestConvertStatus_NilSelf(t *testing.T) {
	status := &tsapi.Status{
		BackendState: "Running",
	}

	state := convertStatus(status)
	assert.True(t, state.Connected)
	assert.Equal(t, Peer{}, state.Self)
}

func TestConvertPeerStatus_HostnameFromDNS(t *testing.T) {
	// Hostname should always be derived from DNSName, not OS HostName
	ps := &tsapi.PeerStatus{
		HostName: "GL-MT6000",
		DNSName:  "gl-mt6000-2.example.ts.net.",
	}
	users := map[tsapi.UserID]tsapi.UserProfile{}

	peer := convertPeerStatus(ps, users)
	assert.Equal(t, "gl-mt6000-2", peer.Hostname)
}

func TestConvertPeerStatus_FallbackToHostName(t *testing.T) {
	// When DNSName is empty, fall back to OS HostName
	ps := &tsapi.PeerStatus{
		HostName: "my-device",
	}
	users := map[tsapi.UserID]tsapi.UserProfile{}

	peer := convertPeerStatus(ps, users)
	assert.Equal(t, "my-device", peer.Hostname)
}

func TestPeerSorting(t *testing.T) {
	status := &tsapi.Status{
		BackendState: "Running",
		Peer: map[string]*tsapi.PeerStatus{
			"k1": {HostName: "zebra", Online: false},
			"k2": {HostName: "alpha", Online: true},
			"k3": {HostName: "beta", Online: true},
		},
	}

	state := convertStatus(status)

	// Online peers first (alpha, beta), then offline (zebra)
	require.Len(t, state.Peers, 3)
	assert.True(t, state.Peers[0].Online)
	assert.True(t, state.Peers[1].Online)
	assert.False(t, state.Peers[2].Online)
	assert.Equal(t, "alpha", state.Peers[0].Hostname)
	assert.Equal(t, "beta", state.Peers[1].Hostname)
	assert.Equal(t, "zebra", state.Peers[2].Hostname)
}
