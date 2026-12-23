package weather

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestParseRequestAirQuality(t *testing.T) {
	request, err := parseRequest(map[string]any{"latitude": 1.0, "longitude": 2.0, "air_quality": true})
	require.NoError(t, err)
	assert.True(t, request.AirQuality)
}
