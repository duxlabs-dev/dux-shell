package location

import (
	"errors"
	"testing"
	"testing/synctest"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/geolocation"
	mocks_geolocation "github.com/duxlabs-dev/dux-shell/core/internal/mocks/geolocation"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestFailedLookupWaitsForNextSubscriber(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		lookups := 0
		client := mocks_geolocation.NewMockClient(t)
		client.EXPECT().Subscribe("locationManager").Return(make(chan geolocation.Location))
		client.EXPECT().Unsubscribe("locationManager").Return()
		client.EXPECT().ForgetIPLocation().Return()
		client.EXPECT().GetLocation().RunAndReturn(func() (geolocation.Location, error) {
			lookups++
			return geolocation.Location{}, errors.New("offline")
		})

		m, err := NewManager(client)
		require.NoError(t, err)

		ch := m.Subscribe("settings")
		synctest.Wait()
		m.Unsubscribe("settings", ch)
		time.Sleep(time.Hour + time.Second)
		require.Equal(t, 1, lookups)

		m.Subscribe("settings")
		synctest.Wait()
		assert.Equal(t, 2, lookups, "a new subscriber must not wait for a retry timer")

		m.Close()
		synctest.Wait()
	})
}
