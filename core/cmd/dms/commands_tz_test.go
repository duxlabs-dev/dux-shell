package main

import (
	"testing"

	"github.com/ringsaturn/tzf"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestLookupTimezone(t *testing.T) {
	finder, err := tzf.NewDefaultFinder()
	require.NoError(t, err)

	zone, err := lookupTimezone(finder, 52, 4)
	require.NoError(t, err)
	assert.Equal(t, "Europe/Amsterdam", zone)

	zone, err = lookupTimezone(finder, 40.7128, -74.0060)
	require.NoError(t, err)
	assert.Equal(t, "America/New_York", zone)

	_, err = lookupTimezone(finder, 91, 0)
	assert.Error(t, err)
}
