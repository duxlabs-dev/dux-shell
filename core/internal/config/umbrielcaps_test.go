package config

import (
	"errors"
	"testing"

	"github.com/stretchr/testify/assert"
)

func TestUmbrielCapabilitiesRequiresSocket(t *testing.T) {
	t.Setenv("UMBRIEL_SOCKET", "")
	assert.Nil(t, UmbrielCapabilities())
}

func TestProbeUmbrielCapabilities(t *testing.T) {
	const supported = `{"version":"1.1.0","options":[{"path":"layer_rule","type":"array_of_tables"},{"path":"layer_rule[].focus_on_type_in_overview","type":"bool"}]}`
	const unsupported = `{"version":"1.1.0","options":[{"path":"layer_rule","type":"array_of_tables"},{"path":"layer_rule[].blur","type":"bool"}]}`

	cases := []struct {
		name string
		out  []byte
		err  error
		want []string
	}{
		{"supported schema", []byte(supported), nil, []string{UmbrielCapTypeInOverview}},
		{"unsupported schema", []byte(unsupported), nil, nil},
		{"malformed json", []byte(`{"options":[`), nil, nil},
		{"empty output", nil, nil, nil},
		{"nonzero exit", []byte(supported), errors.New("exit status 1"), nil},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := probeUmbrielCapabilities(func() ([]byte, error) { return tc.out, tc.err })
			assert.Equal(t, tc.want, got)
		})
	}
}
