package network

import (
	"fmt"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/systembus"
	"github.com/godbus/dbus/v5"
)

var networkdMatchRules = [][]dbus.MatchOption{
	{dbus.WithMatchInterface("org.freedesktop.DBus.Properties"), dbus.WithMatchMember("PropertiesChanged"), dbus.WithMatchPathNamespace("/org/freedesktop/network1")},
	{dbus.WithMatchInterface("org.freedesktop.network1.Manager")},
}

func (b *SystemdNetworkdBackend) StartMonitoring(onStateChange func()) error {
	b.onStateChange = onStateChange

	signals, err := systembus.Subscribe(b.conn, networkdMatchRules)
	if err != nil {
		return fmt.Errorf("add match rules: %w", err)
	}
	b.signals = signals
	b.sigWG.Add(1)
	go b.signalLoop()

	return nil
}

func (b *SystemdNetworkdBackend) StopMonitoring() {
	b.sigWG.Wait()
}

func (b *SystemdNetworkdBackend) signalLoop() {
	defer b.sigWG.Done()

	for {
		select {
		case <-b.stopChan:
			return
		case sig, ok := <-b.signals:
			if !ok {
				return
			}

			if sig.Name == "org.freedesktop.DBus.Properties.PropertiesChanged" {
				if len(sig.Body) < 2 {
					continue
				}
				iface, ok := sig.Body[0].(string)
				if !ok || iface != networkdLinkIface {
					continue
				}

				b.enumerateLinks()
				if err := b.updateState(); err != nil {
					log.Warnf("networkd state update failed: %v", err)
				}
				if b.onStateChange != nil {
					b.onStateChange()
				}
			}
		}
	}
}
