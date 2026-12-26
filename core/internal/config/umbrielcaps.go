package config

import (
	"context"
	"encoding/json"
	"os"
	"os/exec"
	"sync"
	"time"
)

const (
	UmbrielCapTypeInOverview = "umbriel.type-in-overview"

	umbrielFocusOnTypeSchemaPath = "layer_rule[].focus_on_type_in_overview"
	umbrielProbeTimeout          = 5 * time.Second
)

var umbrielCaps struct {
	once sync.Once
	caps []string
}

// UmbrielCapabilities lists optional config keys the installed umbriel CLI schema accepts.
func UmbrielCapabilities() []string {
	if os.Getenv("UMBRIEL_SOCKET") == "" {
		return nil
	}
	umbrielCaps.once.Do(func() { umbrielCaps.caps = loadUmbrielCapabilities() })
	return umbrielCaps.caps
}

func loadUmbrielCapabilities() []string {
	if _, err := exec.LookPath("umbriel"); err != nil {
		return nil
	}
	return probeUmbrielCapabilities(func() ([]byte, error) {
		ctx, cancel := context.WithTimeout(context.Background(), umbrielProbeTimeout)
		defer cancel()
		return exec.CommandContext(ctx, "umbriel", "config", "schema", "--json").Output()
	})
}

func probeUmbrielCapabilities(runSchema func() ([]byte, error)) []string {
	out, err := runSchema()
	if err != nil {
		return nil
	}
	return umbrielCapabilitiesFromSchema(out)
}

func umbrielCapabilitiesFromSchema(out []byte) []string {
	var schema struct {
		Options []struct {
			Path string `json:"path"`
		} `json:"options"`
	}
	if err := json.Unmarshal(out, &schema); err != nil {
		return nil
	}
	for _, option := range schema.Options {
		if option.Path == umbrielFocusOnTypeSchemaPath {
			return []string{UmbrielCapTypeInOverview}
		}
	}
	return nil
}
