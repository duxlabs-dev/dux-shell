package thememode

import (
	"testing"
	"testing/synctest"

	"github.com/duxlabs-dev/dux-shell/core/internal/geolocation"
	mocks_geolocation "github.com/duxlabs-dev/dux-shell/core/internal/mocks/geolocation"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestResumeLooksUpLocationInBackground(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		client := mocks_geolocation.NewMockClient(t)
		client.EXPECT().ForgetIPLocation().Return()
		location := geolocation.Location{Latitude: 52.37, Longitude: 4.9}
		release := make(chan struct{}, 10)
		client.EXPECT().GetLocation().RunAndReturn(func() (geolocation.Location, error) {
			<-release
			return location, nil
		})

		config := Config{Enabled: true, Mode: "location", UseIPLocation: true}
		m := &Manager{config: config, updateTrigger: make(chan struct{}, 1)}
		m.geoClient = geolocation.NonBlocking(client, m.TriggerUpdate)

		m.getLocation(config)
		release <- struct{}{}
		release <- struct{}{}
		synctest.Wait()
		lat, _ := m.getLocation(config)
		require.NotNil(t, lat)

		location.Latitude = 40.71
		m.forgetLocation()
		require.Positive(t, m.refreshLocation(), "the lookup must run in the background")
		release <- struct{}{}
		release <- struct{}{}
		synctest.Wait()

		assert.Zero(t, m.refreshLocation(), "the retry must use the finished lookup")
		lat, _ = m.getLocation(config)
		assert.Equal(t, 40.71, *lat)
	})
}
