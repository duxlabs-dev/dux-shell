package brightness

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestDDCBackend_PercentConversions(t *testing.T) {
	tests := []struct {
		name      string
		max       int
		percent   int
		wantValue int
	}{
		{
			name:      "0% should map to minValue=1",
			max:       100,
			percent:   0,
			wantValue: 1,
		},
		{
			name:      "50% should be ~50",
			max:       100,
			percent:   50,
			wantValue: 50,
		},
		{
			name:      "100% should be max",
			max:       100,
			percent:   100,
			wantValue: 100,
		},
	}

	b := &DDCBackend{}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := b.percentToValue(tt.percent, tt.max, false)
			diff := got - tt.wantValue
			if diff < 0 {
				diff = -diff
			}
			if diff > 1 {
				t.Errorf("percentToValue() = %v, want %v (±1)", got, tt.wantValue)
			}
		})
	}
}

func TestDDCBackend_ValueToPercent(t *testing.T) {
	tests := []struct {
		name        string
		max         int
		value       int
		wantPercent int
		tolerance   int
	}{
		{
			name:        "min value should be 1%",
			max:         100,
			value:       1,
			wantPercent: 1,
			tolerance:   0,
		},
		{
			name:        "mid value should be ~50%",
			max:         100,
			value:       50,
			wantPercent: 50,
			tolerance:   2,
		},
		{
			name:        "max value should be 100%",
			max:         100,
			value:       100,
			wantPercent: 100,
			tolerance:   0,
		},
	}

	b := &DDCBackend{}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := b.valueToPercent(tt.value, tt.max, false)
			diff := got - tt.wantPercent
			if diff < 0 {
				diff = -diff
			}
			if diff > tt.tolerance {
				t.Errorf("valueToPercent() = %v, want %v (±%d)", got, tt.wantPercent, tt.tolerance)
			}
		})
	}
}

func TestDDCBackend_GetDevicesReportsRequestedBrightness(t *testing.T) {
	const id = "ddc:i2c-9001"
	b := &DDCBackend{
		scanInterval:    time.Hour,
		lastScan:        time.Now(),
		debounceTimers:  make(map[string]*time.Timer),
		debouncePending: make(map[string]ddcPendingSet),
		writing:         make(map[string]ddcPendingSet),
	}
	b.devices.Store(id, &ddcDevice{bus: 9001, max: 200, lastBrightness: 100})
	reported := func() [2]int {
		devices, err := b.GetDevices()
		require.NoError(t, err)
		require.Len(t, devices, 1)
		return [2]int{devices[0].Current, devices[0].CurrentPercent}
	}

	b.writing[id] = ddcPendingSet{percent: 60, generation: 2}
	b.finishWrite(id, 1)
	assert.Equal(t, [2]int{120, 60}, reported(), "an older write must not clear a newer one")

	b.finishWrite(id, 2)
	assert.Equal(t, [2]int{100, 50}, reported())

	require.NoError(t, b.SetBrightness(id, 140, false, nil))
	assert.Equal(t, [2]int{200, 100}, reported())

	b.WaitPending()
	assert.Empty(t, b.writing, "a failed write must not leave its value behind")
}

func TestStateChanged_DDCPercentCorrection(t *testing.T) {
	state := func(class DeviceClass, percent int) State {
		return State{Devices: []Device{{Class: class, ID: "a", Current: 46, Max: 80, CurrentPercent: percent}}}
	}
	assert.True(t, stateChanged(state(ClassDDC, 57), state(ClassDDC, 58)))
	assert.False(t, stateChanged(state(ClassBacklight, 57), state(ClassBacklight, 58)), "the exponential curve reports its own percent")
}
