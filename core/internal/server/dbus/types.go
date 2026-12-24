package dbus

import (
	"fmt"
	"strings"
	"sync"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-go/syncmap"
	"github.com/godbus/dbus/v5"
)

type Manager struct {
	systemConn     *dbus.Conn
	sessionConn    *dbus.Conn
	systemSignals  chan *dbus.Signal
	sessionSignals chan *dbus.Signal

	subscriptions     syncmap.Map[string, *signalSubscription]
	subscribersMu     sync.Mutex
	signalSubscribers syncmap.Map[string, chan SignalEvent]
	owners            syncmap.Map[*ipc.ConnWriter, struct{}]
}

type signalSubscription struct {
	Bus       string
	Sender    string
	Path      string
	Interface string
	Member    string
	ClientID  string
	Owner     *ipc.ConnWriter

	senderMu sync.Mutex
	// senderOwner is the connection that has the name Sender, empty while none does.
	senderOwner    string
	senderOwnerSeq dbus.Sequence
}

const busDriver = "org.freedesktop.DBus"

// byName says if Sender is a name that connections take and give up. Signals carry the
// unique name of the connection instead, except for the ones of the bus itself.
func (s *signalSubscription) byName() bool {
	return s.Sender != "" && s.Sender != busDriver && !strings.HasPrefix(s.Sender, ":")
}

// setSenderOwner keeps what the bus said last: its answer to a question and its signals
// arrive on different goroutines.
func (s *signalSubscription) setSenderOwner(unique string, seq dbus.Sequence) {
	s.senderMu.Lock()
	defer s.senderMu.Unlock()
	if seq < s.senderOwnerSeq {
		return
	}
	s.senderOwner = unique
	s.senderOwnerSeq = seq
}

func (s *signalSubscription) isFrom(sender string) bool {
	if s.Sender == "" {
		return true
	}
	if !s.byName() {
		return s.Sender == sender
	}
	s.senderMu.Lock()
	defer s.senderMu.Unlock()
	return s.senderOwner != "" && s.senderOwner == sender
}

func (s *signalSubscription) matchRules() []string {
	parts := []string{"type='signal'"}
	if s.Sender != "" {
		parts = append(parts, fmt.Sprintf("sender='%s'", s.Sender))
	}
	if s.Path != "" {
		parts = append(parts, fmt.Sprintf("path='%s'", s.Path))
	}
	if s.Interface != "" {
		parts = append(parts, fmt.Sprintf("interface='%s'", s.Interface))
	}
	if s.Member != "" {
		parts = append(parts, fmt.Sprintf("member='%s'", s.Member))
	}
	rules := []string{strings.Join(parts, ",")}
	if s.byName() {
		rules = append(rules, fmt.Sprintf("type='signal',sender='%s',path='/org/freedesktop/DBus',interface='%s',member='NameOwnerChanged',arg0='%s'", busDriver, busDriver, s.Sender))
	}
	return rules
}

type SignalEvent struct {
	SubscriptionID string `json:"subscriptionId"`
	Sender         string `json:"sender"`
	Path           string `json:"path"`
	Interface      string `json:"interface"`
	Member         string `json:"member"`
	Body           []any  `json:"body"`
}

type CallResult struct {
	Values []any `json:"values"`
}

type PropertyResult struct {
	Value any `json:"value"`
}

type IntrospectResult struct {
	XML string `json:"xml"`
}

type ListNamesResult struct {
	Names []string `json:"names"`
}

type SubscribeResult struct {
	SubscriptionID string `json:"subscriptionId"`
}
