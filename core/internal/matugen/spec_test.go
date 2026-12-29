package matugen

import (
	"encoding/json"
	"math"
	"strconv"
	"strings"
	"testing"

	"github.com/duxlabs-dev/dux-go/material/color"
	"github.com/stretchr/testify/require"
)

func TestNormalizeHexColor(t *testing.T) {
	for _, in := range []string{"#FF3D00", "ff3d00", " #ff3d00 "} {
		got, err := NormalizeHexColor(in)
		require.NoError(t, err, in)
		require.Equal(t, "#ff3d00", got, in)
	}
	for _, in := range []string{"", "#fff", "#ff3d00aa", "red", "#gg3d00", "#ff3d00; rm -rf"} {
		_, err := NormalizeHexColor(in)
		require.Error(t, err, in)
	}
}

func TestGenerateSpecColorsRejectsSmart(t *testing.T) {
	_, err := GenerateSpecColors("#1e88e5", "scheme-smart", 0, ColorModeDark, Spec2025, "")
	require.Error(t, err)
	require.False(t, SpecSupportsScheme("scheme-smart"))
	require.True(t, SpecSupportsScheme("scheme-vibrant"))
}

func TestGenerateSpecColors2025IsBolderThan2021(t *testing.T) {
	colors2021 := decodeSpecColors(t, "#ff3d00", "scheme-vibrant", Spec2021)
	colors2025 := decodeSpecColors(t, "#ff3d00", "scheme-vibrant", Spec2025)
	require.Equal(t, "#ffb4a2", colors2021["primary"].Dark.Color)
	require.Equal(t, "#ff8f73", colors2025["primary"].Dark.Color)
	require.Equal(t, colors2025["primary"].Dark.Color, colors2025["primary"].Default.Color)
	require.Equal(t, "#ff3d00", colors2025["source_color"].Dark.Color)
}

func TestGenerateSpecColorsDefaultFollowsMode(t *testing.T) {
	colors := decodeSpecColorsMode(t, "#1e88e5", "scheme-tonal-spot", Spec2021, ColorModeLight)
	require.Equal(t, colors["primary"].Light.Color, colors["primary"].Default.Color)
	require.NotEqual(t, colors["primary"].Dark.Color, colors["primary"].Default.Color)
}

func maxChannelDelta(t *testing.T, a, b string) int {
	t.Helper()
	require.Len(t, a, 7)
	require.Len(t, b, 7)
	delta := 0
	for i := 1; i < 7; i += 2 {
		x, err := strconv.ParseInt(a[i:i+2], 16, 0)
		require.NoError(t, err)
		y, err := strconv.ParseInt(b[i:i+2], 16, 0)
		require.NoError(t, err)
		if d := int(x - y); d > delta {
			delta = d
		} else if -d > delta {
			delta = -d
		}
	}
	return delta
}

type specShade struct {
	Color string `json:"color"`
}

type specRole struct {
	Dark    specShade `json:"dark"`
	Light   specShade `json:"light"`
	Default specShade `json:"default"`
}

func decodeSpecColors(t *testing.T, seed, scheme, version string) map[string]specRole {
	return decodeSpecColorsMode(t, seed, scheme, version, ColorModeDark)
}

func decodeSpecColorsMode(t *testing.T, seed, scheme, version string, mode ColorMode) map[string]specRole {
	t.Helper()
	raw, err := GenerateSpecColors(seed, scheme, 0, mode, version, "")
	require.NoError(t, err)
	var roles map[string]specRole
	require.NoError(t, json.Unmarshal([]byte(raw), &roles))
	return roles
}

func TestGenerateSpecColorsDMSKeepsVibrantAccentsOnTonalSpotSurfaces(t *testing.T) {
	dms := decodeSpecColors(t, "#1c7ecc", "scheme-vibrant", SpecDMS)
	vibrant := decodeSpecColors(t, "#1c7ecc", "scheme-vibrant", Spec2025)
	tonalSpot := decodeSpecColors(t, "#1c7ecc", "scheme-tonal-spot", Spec2025)
	require.Equal(t, vibrant["primary"].Dark.Color, dms["primary"].Dark.Color)
	require.Equal(t, vibrant["secondary_container"].Dark.Color, dms["secondary_container"].Dark.Color)
	require.Equal(t, vibrant["primary"].Light.Color, dms["primary"].Light.Color)
	require.NotEqual(t, vibrant["surface"].Dark.Color, dms["surface"].Dark.Color)
	require.LessOrEqual(t, maxChannelDelta(t, tonalSpot["surface"].Dark.Color, dms["surface"].Dark.Color), 4)
	tonalSpotDMS := decodeSpecColors(t, "#1c7ecc", "scheme-tonal-spot", SpecDMS)
	require.NotEqual(t, tonalSpot["primary"].Dark.Color, tonalSpotDMS["primary"].Dark.Color)
	require.NotEqual(t, dms["primary"].Dark.Color, tonalSpotDMS["primary"].Dark.Color)
	require.True(t, UsesSpecGenerator(SpecDMS, "scheme-vibrant"))
	require.False(t, UsesSpecGenerator(SpecDMS, "scheme-content"))
}

func TestSurfaceTintScalesOnlyTheNeutrals(t *testing.T) {
	chroma := func(hex string) float64 { return color.ARGBFromHexMust(hex).ToHct().Chroma }
	byTint := map[string]map[string]specRole{}
	for _, tint := range []string{"off", "low", "", "high"} {
		raw, err := GenerateSpecColors("#e03030", "scheme-vibrant", 0, ColorModeDark, SpecDMS, tint)
		require.NoError(t, err, tint)
		var roles map[string]specRole
		require.NoError(t, json.Unmarshal([]byte(raw), &roles))
		byTint[tint] = roles
	}
	for _, role := range []string{"surface", "surface_container", "outline"} {
		gray := byTint["off"][role].Dark.Color
		require.True(t, gray[1:3] == gray[3:5] && gray[3:5] == gray[5:7], role+" "+gray)
		require.Less(t, chroma(byTint["low"][role].Dark.Color), chroma(byTint[""][role].Dark.Color), role)
		require.Greater(t, chroma(byTint["high"][role].Dark.Color), chroma(byTint[""][role].Dark.Color), role)
	}
	require.Equal(t, byTint[""]["primary"], byTint["off"]["primary"])
	require.Equal(t, byTint[""]["primary"], byTint["high"]["primary"])

	_, err := GenerateSpecColors("#e03030", "scheme-vibrant", 0, ColorModeDark, SpecDMS, "loud")
	require.Error(t, err)
}

func wcagContrast(a, b string) float64 {
	luminance := func(hex string) float64 {
		linear := func(channel uint8) float64 {
			v := float64(channel) / 255
			if v <= 0.04045 {
				return v / 12.92
			}
			return math.Pow((v+0.055)/1.055, 2.4)
		}
		c := color.ARGBFromHexMust(hex)
		return 0.2126*linear(c.Red()) + 0.7152*linear(c.Green()) + 0.0722*linear(c.Blue())
	}
	x, y := luminance(a), luminance(b)
	return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

func TestDMSTextOutContrastsTheOtherSpecs(t *testing.T) {
	for _, scheme := range []string{"scheme-tonal-spot", "scheme-vibrant", "scheme-expressive", "scheme-neutral"} {
		for _, seed := range []string{"#36599d", "#dd204e", "#449777", "#e0b020"} {
			dms := decodeSpecColors(t, seed, scheme, SpecDMS)
			for _, spec := range []string{Spec2021, Spec2025} {
				other := decodeSpecColors(t, seed, scheme, spec)
				for _, text := range []string{"on_surface", "on_background", "on_surface_variant"} {
					msg := strings.Join([]string{scheme, seed, spec, text}, " ")
					require.Greater(t, wcagContrast(dms[text].Dark.Color, dms["surface"].Dark.Color),
						wcagContrast(other[text].Dark.Color, other["surface"].Dark.Color), msg+" dark")
					require.Greater(t, wcagContrast(dms[text].Light.Color, dms["surface"].Light.Color),
						wcagContrast(other[text].Light.Color, other["surface"].Light.Color), msg+" light")
				}
			}
		}
	}
}

func TestDMSNeutralSecondaryIsAsReadableAsPrimary(t *testing.T) {
	roles := decodeSpecColors(t, "#36599d", "scheme-neutral", SpecDMS)
	surface := roles["surface"].Dark.Color
	require.InDelta(t, wcagContrast(roles["primary"].Dark.Color, surface), wcagContrast(roles["secondary"].Dark.Color, surface), 0.5)
}

func TestDMSExpressiveKeepsMaterialHues(t *testing.T) {
	hct := func(hex string) color.Hct { return color.ARGBFromHexMust(hex).ToHct() }
	for _, seed := range []string{"#36599d", "#dd204e", "#449777", "#e0b020", "#6c5589"} {
		dms := decodeSpecColors(t, seed, "scheme-expressive", SpecDMS)
		material := decodeSpecColors(t, seed, "scheme-expressive", Spec2025)
		for _, role := range []string{"primary", "secondary", "tertiary"} {
			ours, theirs := hct(dms[role].Light.Color), hct(material[role].Light.Color)
			apart := math.Abs(ours.Hue - theirs.Hue)
			require.Less(t, min(apart, 360-apart), 8.0, seed+" "+role)
		}
		require.Greater(t, hct(dms["primary"].Dark.Color).Chroma, hct(material["primary"].Dark.Color).Chroma, seed)
	}
}
