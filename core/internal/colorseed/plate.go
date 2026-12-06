package colorseed

import (
	"image"
	imgcolor "image/color"

	"github.com/duxlabs-dev/dux-go/material/color"
	duxicons "github.com/duxlabs-dev/dux-icons"
)

const (
	plateMinAlpha    = 250
	plateShapeAlpha  = 128
	plateSquareInner = 0.8
	plateSquareOuter = 0.95
	plateRoundInner  = 0.8
	plateRoundOuter  = 0.93
	plateNearDist    = 48.0
	plateMinCover    = 0.3
	plateMinFill     = 0.72
	// SpreadBuckets splits the eighth of a turn from an axis to a diagonal that Spread measures.
	SpreadBuckets = duxicons.SpreadBuckets
)

type plateMeasure struct {
	plate         color.ARGB
	plated        bool
	rim           bool
	square, round float64
	band, cover   float64
	outer         float64
}

func (m plateMeasure) fill() float64 {
	return max(m.square, m.round)
}

// Plate returns the color of the plate the icon is drawn on, if it has one.
func Plate(img image.Image) (color.ARGB, bool) {
	m := duxicons.MeasurePlate(img)
	return color.NewARGB(255, m.Plate[0], m.Plate[1], m.Plate[2]), m.Plated
}

func measurePlate(img *image.NRGBA) plateMeasure {
	m := duxicons.MeasurePlate(img)
	return plateMeasure{
		plate:  color.NewARGB(255, m.Plate[0], m.Plate[1], m.Plate[2]),
		plated: m.Plated,
		rim:    m.Rim,
		square: m.Square,
		round:  m.Round,
		band:   m.Band,
		cover:  m.Cover,
		outer:  m.Outer,
	}
}

// Spread returns Reach in each of SpreadBuckets slices of the angle between an axis and a diagonal.
func Spread(img image.Image) []float64 {
	return duxicons.Spread(img)
}

// Reach returns how far the icon's at least half-opaque pixels reach from center in half-side units.
func Reach(img image.Image) float64 {
	return duxicons.Reach(img)
}

func nrgbaOf(img image.Image) *image.NRGBA {
	if n, ok := img.(*image.NRGBA); ok {
		return n
	}
	b := img.Bounds()
	n := image.NewNRGBA(b)
	for y := b.Min.Y; y < b.Max.Y; y++ {
		for x := b.Min.X; x < b.Max.X; x++ {
			n.SetNRGBA(x, y, imgcolor.NRGBAModel.Convert(img.At(x, y)).(imgcolor.NRGBA))
		}
	}
	return n
}

func opaqueBounds(img *image.NRGBA) image.Rectangle {
	b := img.Bounds()
	minX, minY, maxX, maxY := b.Max.X, b.Max.Y, b.Min.X-1, b.Min.Y-1
	for y := b.Min.Y; y < b.Max.Y; y++ {
		for x := b.Min.X; x < b.Max.X; x++ {
			if img.NRGBAAt(x, y).A >= plateShapeAlpha {
				minX, minY, maxX, maxY = min(minX, x), min(minY, y), max(maxX, x), max(maxY, y)
			}
		}
	}
	if maxX < minX {
		return image.Rectangle{}
	}
	return image.Rect(minX, minY, maxX+1, maxY+1)
}

func sq(v float64) float64 {
	return v * v
}
