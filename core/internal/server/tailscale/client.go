package tailscale

import (
	"sort"
	"strings"
	"time"

	tsapi "github.com/duxlabs-dev/dux-go/tailscale"
)

// convertStatus converts a LocalAPI status into our TailscaleState IPC type.
func convertStatus(status *tsapi.Status) *TailscaleState {
	connected := status.BackendState == "Running"

	state := &TailscaleState{
		Connected:    connected,
		BackendState: status.BackendState,
		Version:      status.Version,
	}

	if status.CurrentTailnet != nil {
		state.TailnetName = status.CurrentTailnet.Name
		state.MagicDNSSuffix = status.CurrentTailnet.MagicDNSSuffix
	}

	if !connected {
		return state
	}

	users := status.User

	if status.Self != nil {
		state.Self = convertPeerStatus(status.Self, users)
		state.Self.Online = true
	}

	if len(status.Peer) > 0 {
		peers := make([]Peer, 0, len(status.Peer))
		for _, ps := range status.Peer {
			peers = append(peers, convertPeerStatus(ps, users))
		}
		sort.Slice(peers, func(i, j int) bool {
			if peers[i].Online != peers[j].Online {
				return peers[i].Online
			}
			return strings.ToLower(peers[i].Hostname) < strings.ToLower(peers[j].Hostname)
		})
		state.Peers = peers
	}

	return state
}

// convertPeerStatus converts a LocalAPI peer status into our Peer IPC type.
func convertPeerStatus(ps *tsapi.PeerStatus, users map[tsapi.UserID]tsapi.UserProfile) Peer {
	dnsName := strings.TrimSuffix(ps.DNSName, ".")

	// DNSName first label is unique per node; OS HostName is not.
	hostname := ps.HostName
	if dnsName != "" {
		parts := strings.SplitN(dnsName, ".", 2)
		if len(parts) > 0 && parts[0] != "" {
			hostname = parts[0]
		}
	}

	peer := Peer{
		ID:             ps.ID,
		Hostname:       hostname,
		DNSName:        dnsName,
		OS:             ps.OS,
		Online:         ps.Online,
		ExitNode:       ps.ExitNode,
		ExitNodeOption: ps.ExitNodeOption,
		Relay:          ps.Relay,
	}

	for _, ip := range ps.TailscaleIPs {
		if ip.Is4() {
			if peer.TailscaleIP == "" {
				peer.TailscaleIP = ip.String()
			}
		} else {
			if peer.TailscaleIPv6 == "" {
				peer.TailscaleIPv6 = ip.String()
			}
		}
	}

	peer.Tags = ps.Tags

	if ps.UserID > 0 {
		if user, ok := users[ps.UserID]; ok {
			peer.Owner = user.LoginName
		}
	}

	if !ps.LastSeen.IsZero() {
		peer.LastSeen = ps.LastSeen.UTC().Format(time.RFC3339)
	}

	return peer
}
