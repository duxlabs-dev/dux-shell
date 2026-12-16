package colorseed

import (
	"image"
	imgcolor "image/color"
	"math"
	"testing"

	"github.com/duxlabs-dev/dux-go/material/color"
	"github.com/duxlabs-dev/dux-go/material/num"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestPixelsAlpha(t *testing.T) {
	img := image.NewNRGBA(image.Rect(0, 0, 3, 1))
	img.SetNRGBA(0, 0, imgcolor.NRGBA{R: 200, G: 40, B: 40, A: 255})
	img.SetNRGBA(1, 0, imgcolor.NRGBA{R: 200, G: 40, B: 40, A: 160})
	img.SetNRGBA(2, 0, imgcolor.NRGBA{R: 200, G: 40, B: 40, A: 40})

	assert.Len(t, Pixels(img, 64, Opaque), 1, "the wallpaper sampler keeps only opaque pixels")
	half := Pixels(img, 64, HalfOpaque)
	require.Len(t, half, 2)
	for _, p := range half {
		assert.InDelta(t, 200, int(p.Red()), 2, "translucent pixels are unpremultiplied")
		assert.InDelta(t, 40, int(p.Green()), 2)
	}
}

func TestPixelsDownscale(t *testing.T) {
	img := image.NewNRGBA(image.Rect(0, 0, 400, 200))
	for y := range 200 {
		for x := range 400 {
			img.SetNRGBA(x, y, imgcolor.NRGBA{R: 10, G: 120, B: 200, A: 255})
		}
	}
	assert.Len(t, Pixels(img, 100, Opaque), 100*50)
}

func TestScoreAndCommon(t *testing.T) {
	red := color.NewARGB(255, 0xe5, 0x39, 0x35)
	gray := color.NewARGB(255, 0x80, 0x80, 0x80)
	teal := color.NewARGB(255, 0x00, 0x89, 0x7b)
	navy := color.NewARGB(255, 0x0d, 0x1b, 0x4f)
	pink := color.NewARGB(255, 0xf4, 0x8f, 0xb1)
	tests := []struct {
		name       string
		population map[color.ARGB]int
		common     color.ARGB
		commonOK   bool
		score      color.ARGB
		scoreOK    bool
	}{
		{name: "empty", population: map[color.ARGB]int{}},
		{name: "gray dominates, red is the color", population: map[color.ARGB]int{gray: 900, red: 100}, common: red, commonOK: true, score: red, scoreOK: true},
		{name: "the biggest chromatic cluster wins Common, the most colorful Score", population: map[color.ARGB]int{red: 100, teal: 300, gray: 900}, common: teal, commonOK: true, score: red, scoreOK: true},
		{name: "a tie resolves the same way every run", population: map[color.ARGB]int{red: 300, teal: 300}, common: teal, commonOK: true, score: red, scoreOK: true},
		{name: "only gray", population: map[color.ARGB]int{gray: 900}, score: gray, scoreOK: true},
		// Navy scores highest, but at tone 12 it fails the bar until the cutoff walks down past where pink clears it.
		{name: "the cutoff bar prefers a well-lit color", population: map[color.ARGB]int{navy: 900, pink: 50}, common: navy, commonOK: true, score: pink, scoreOK: true},
		{name: "the bar walks down until a dark color clears it", population: map[color.ARGB]int{navy: 900}, common: navy, commonOK: true, score: navy, scoreOK: true},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			for range 20 {
				common, ok := Common(tc.population, 8)
				assert.Equal(t, tc.commonOK, ok)
				if ok {
					assert.Equal(t, tc.common.ToHct(), common)
				}
				score, ok := Score(tc.population)
				require.Equal(t, tc.scoreOK, ok)
				if ok {
					// No color here is disliked, so FixIfDisliked leaves the pick as it is.
					assert.Equal(t, tc.score.ToHct(), score)
				}
			}
		})
	}
}

func TestScoreIconChromeLikeCenterFocus(t *testing.T) {
	const size = 128
	img := image.NewNRGBA(image.Rect(0, 0, size, size))
	blue := imgcolor.NRGBA{R: 0x1A, G: 0x73, B: 0xE8, A: 255}
	white := imgcolor.NRGBA{R: 0xFF, G: 0xFF, B: 0xFF, A: 255}
	red := imgcolor.NRGBA{R: 0xEA, G: 0x43, B: 0x35, A: 255}
	yellow := imgcolor.NRGBA{R: 0xFB, G: 0xBC, B: 0x05, A: 255}
	green := imgcolor.NRGBA{R: 0x34, G: 0xA8, B: 0x53, A: 255}

	center := float64(size-1) / 2
	pop := map[color.ARGB]int{}
	for y := range size {
		for x := range size {
			dx, dy := float64(x)-center, float64(y)-center
			r := math.Hypot(dx, dy) / center
			var c imgcolor.NRGBA
			switch {
			case r <= 0.32:
				c = blue
			case r <= 0.40:
				c = white
			case r <= 0.95:
				angle := math.Atan2(dy, dx)
				switch {
				case angle < -math.Pi/3:
					c = red
				case angle < math.Pi/3:
					c = yellow
				default:
					c = green
				}
			default:
				continue
			}
			img.SetNRGBA(x, y, c)
			pop[color.NewARGB(255, c.R, c.G, c.B)]++
		}
	}

	got, ok := ScoreIcon(img, pop, 8)
	require.True(t, ok)
	blueHct := color.NewARGB(255, blue.R, blue.G, blue.B).ToHct()
	greenHct := color.NewARGB(255, green.R, green.G, green.B).ToHct()
	assert.InDelta(t, blueHct.Hue, got.Hue, 5.0)
	assert.Greater(t, num.DifferenceDegrees(got.Hue, greenHct.Hue), 60.0)

	// Wallpaper Score rejects dark/mid-tone blue and red and lands on green instead.
	wallpaper, ok := Score(pop)
	require.True(t, ok)
	assert.Less(t, num.DifferenceDegrees(wallpaper.Hue, greenHct.Hue), 10.0)
}

func TestScoreIconKeepsDarkBrandColors(t *testing.T) {
	highlight := color.NewARGB(255, 0xDC, 0xFF, 0x9D)
	for _, tc := range []struct {
		name  string
		brand color.ARGB
	}{
		{name: "neovim blue", brand: color.NewARGB(255, 0x00, 0x4D, 0x87)},
		{name: "kitty brown", brand: color.NewARGB(255, 0x78, 0x44, 0x21)},
		{name: "virt-viewer navy", brand: color.NewARGB(255, 0x00, 0x00, 0x38)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			pop := map[color.ARGB]int{tc.brand: 900, highlight: 100}
			got, ok := ScoreIcon(nil, pop, 8)
			require.True(t, ok)
			assert.Equal(t, tc.brand.ToHct(), got)
		})
	}
}

func TestScoreIconPrefersVividAccentOverPaleHighlight(t *testing.T) {
	pale := color.NewARGB(255, 0xDC, 0xFF, 0x9D)
	vividGreen := color.NewARGB(255, 0x76, 0xB9, 0x00)
	mutedSage := color.NewARGB(255, 0x95, 0xA8, 0x8E)

	got, ok := ScoreIcon(nil, map[color.ARGB]int{pale: 500, vividGreen: 500}, 8)
	require.True(t, ok)
	assert.Equal(t, vividGreen.ToHct(), got)

	got, ok = ScoreIcon(nil, map[color.ARGB]int{mutedSage: 800, vividGreen: 200}, 8)
	require.True(t, ok)
	assert.Equal(t, vividGreen.ToHct(), got)
}

func TestScoreIconPureGrayReturnsFalse(t *testing.T) {
	img := image.NewNRGBA(image.Rect(0, 0, 32, 32))
	gray := imgcolor.NRGBA{R: 0x80, G: 0x80, B: 0x80, A: 255}
	for y := range 32 {
		for x := range 32 {
			img.SetNRGBA(x, y, gray)
		}
	}
	pop := map[color.ARGB]int{color.NewARGB(255, gray.R, gray.G, gray.B): 32 * 32}
	_, ok := ScoreIcon(img, pop, 8)
	assert.False(t, ok)
}
