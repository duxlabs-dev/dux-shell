package iconfolders

import (
	"fmt"
	"math"
	"strings"

	"github.com/duxlabs-dev/dux-go/material/color"
	"github.com/duxlabs-dev/dux-go/material/contrast"
	"github.com/duxlabs-dev/dux-go/material/num"
	duxicons "github.com/duxlabs-dev/dux-icons"
)

// Tile colors: the theme's for every icon; one per app from its own logo; the plate the logo is
// drawn on (edge-match), or its seed where it has none; or a neutral tile with a ring in the app's color.
const (
	TileTheme = "theme"
	TileApp   = "app"
	TileEdge  = "edge"
	TileRing  = "ring"
)

// Color sources: Score picks the most colorful prominent color, the way wallpapers are seeded;
// Common picks the color that covers the most of the logo.
const (
	SourceScore  = "score"
	SourceCommon = "common"
)

// File styles: files and folders on the theme tile, or colored folders and file types without it.
const (
	FilesStandard = "standard"
	FilesColor    = "color"
)

// Own tiles: the pack's own Dux apps on a deep tile under their light art, on the tile every other app wears with
// the art retoned to it, or whichever the pack picks.
const (
	OwnTileAuto  = "auto"
	OwnTileDeep  = "deep"
	OwnTileTheme = "theme"
)

// App styles: each logo in its own colors; each logo repainted in its tile's tones; every app a glyph
// on one theme-hue tile, on one neutral tile, or on one tile of tinted glass.
const (
	AppColor      = "color"
	AppTinted     = "tinted"
	AppThemed     = "themed"
	AppMonochrome = "monochrome"
	AppGlass      = "glass"
)

// Tile styles cap how much of the logo's chroma reaches its tile.
const (
	StyleTonal   = "tonal"
	StyleContent = "content"
	StyleNeutral = "neutral"
)

// ToneAuto leaves TileTone and OwnTone to the pack and the theme.
const ToneAuto = -1

const (
	// Material Blend.harmonize: at most this far, and half the distance, toward the key hue.
	harmonizeMaxDegrees = 15.0
	tonalMaxChroma      = 36.0
	neutralMaxChroma    = 10.0
	// The glyph sits on the tile in a quiet tint of its hue.
	glyphMaxChroma = 12.0

	appTileToneDark  = 30
	appTileToneLight = 90

	// Themed: every app a glyph on one tile in the theme hue, like Android's themed icons.
	themedTileToneDark    = 36
	themedTileToneLight   = 84
	themedTileMaxChroma   = 40
	themedGlyphToneDark   = 94
	themedGlyphMaxDark    = 16
	themedGlyphToneLight  = 24
	themedGlyphMaxLight   = 42
	monochromeTileDark    = 26
	monochromeTileLight   = 88
	monochromeGlyphDark   = 90
	monochromeGlyphLight  = 20
	monochromeMaxChroma   = 4
	uniformBackDropDark   = 10
	uniformBackDropLight  = 12
	uniformLightTileAbove = 60
	// The glyph of a uniform app's tile-free copy sits on the panel, not the tile, so it keeps a mode tone.
	bareToneDark  = 80
	bareToneLight = 40
	// Glass: the tint of the glass under a frosted glyph; the pack sets how opaque it is for the glyph to read.
	glassTintToneDark   = 18
	glassTintToneLight  = 90
	glassTintMaxChroma  = 28
	glassGlyphToneDark  = 96
	glassGlyphToneLight = 18
	glassGlyphMaxChroma = 8

	ringTileToneDark  = 17
	ringTileToneLight = 98
	ringTileMaxChroma = 4
	ringChroma        = 60
	ringToneDark      = 70
	ringToneLight     = 50
	// The shell icons' glyph on a ring tile, and a tinted logo's tones on its tile.
	ringGlyphToneDark  = 80
	ringGlyphToneLight = 30
	// Tinted: like Android's first themed icons, a dark or light tile under the logo in duotone.
	tintedTileToneDark  = 20
	tintedTileToneLight = 90

	// WCAG ratio for graphics against their background.
	minTileContrast = 3.0
	guardToneStep   = 2.0
	guardToneLow    = 10.0
	guardToneHigh   = 96.0
)

// clampTone makes a user tone 0–100, or ToneAuto for anything negative.
func clampTone(tone int) int {
	if tone < 0 {
		return ToneAuto
	}
	return min(tone, 100)
}

func (o *Options) tileColor() string {
	switch strings.ToLower(o.TileColor) {
	case TileApp:
		return TileApp
	case TileEdge:
		return TileEdge
	case TileRing:
		return TileRing
	}
	return TileTheme
}

func (o *Options) colorSource() string {
	if strings.EqualFold(o.ColorSource, SourceCommon) {
		return SourceCommon
	}
	return SourceScore
}

func (o *Options) tileStyle() string {
	switch strings.ToLower(o.TileStyle) {
	case StyleContent:
		return StyleContent
	case StyleNeutral:
		return StyleNeutral
	}
	return StyleTonal
}

func (o *Options) fileStyle() string {
	if strings.EqualFold(o.FileStyle, FilesColor) {
		return FilesColor
	}
	return FilesStandard
}

// ParseFileStyle checks a file style named on a command line; empty means FilesStandard.
func ParseFileStyle(style string) (string, error) {
	switch strings.ToLower(style) {
	case "", FilesStandard:
		return FilesStandard, nil
	case FilesColor:
		return FilesColor, nil
	}
	return "", fmt.Errorf("bad file style %q: want %s or %s", style, FilesStandard, FilesColor)
}

func (o *Options) ownTile() string {
	switch strings.ToLower(o.OwnTile) {
	case OwnTileAuto:
		return OwnTileAuto
	case OwnTileDeep:
		return OwnTileDeep
	}
	return OwnTileTheme
}

// ParseOwnTile checks an own tile named on a command line; empty means OwnTileAuto.
func ParseOwnTile(tile string) (string, error) {
	switch strings.ToLower(tile) {
	case "", OwnTileAuto:
		return OwnTileAuto, nil
	case OwnTileDeep:
		return OwnTileDeep, nil
	case OwnTileTheme:
		return OwnTileTheme, nil
	}
	return "", fmt.Errorf("bad own tile %q: want %s, %s or %s", tile, OwnTileAuto, OwnTileDeep, OwnTileTheme)
}

func (o *Options) appStyle() string {
	switch strings.ToLower(o.AppStyle) {
	case AppTinted:
		return AppTinted
	case AppThemed:
		return AppThemed
	case AppMonochrome:
		return AppMonochrome
	case AppGlass:
		return AppGlass
	}
	return AppColor
}

// ParseAppStyle checks an app style named on a command line; empty means AppColor.
func ParseAppStyle(style string) (string, error) {
	switch strings.ToLower(style) {
	case "", AppColor:
		return AppColor, nil
	case AppTinted:
		return AppTinted, nil
	case AppThemed:
		return AppThemed, nil
	case AppMonochrome:
		return AppMonochrome, nil
	case AppGlass:
		return AppGlass, nil
	}
	return "", fmt.Errorf("bad app style %q: want %s, %s, %s, %s or %s", style, AppColor, AppTinted, AppThemed, AppMonochrome, AppGlass)
}

func (o *Options) dark() bool {
	return o.Mode != "light"
}

// themeRamp is the ramp from primary, or primary's hue and chroma at TileTone.
func (o *Options) themeRamp(primary, onPrimary string) (Ramp, error) {
	tone := clampTone(o.TileTone)
	if tone == ToneAuto {
		return NewRamp(primary, onPrimary)
	}
	hct, err := parseHct(primary)
	if err != nil {
		return Ramp{}, fmt.Errorf("primary: %w", err)
	}
	return tileRamp(color.Hct{Hue: hct.Hue, Chroma: hct.Chroma, Tone: float64(tone)}), nil
}

func parseHct(hex string) (color.Hct, error) {
	var c color.ARGB
	if err := c.UnmarshalText([]byte(strings.TrimSpace(hex))); err != nil {
		return color.Hct{}, err
	}
	return c.ToHct(), nil
}

// tileRamp derives the back plate and glyph from the tile color the way NewRamp does without on_primary.
func tileRamp(tile color.Hct) Ramp {
	return Ramp{Front: hexOf(tile.ToARGB()), Back: hexOf(backOf(tile).ToARGB()), Glyph: hexOf(glyphOf(tile).ToARGB())}
}

func glyphOf(tile color.Hct) color.Hct {
	glyphTone := 90.0
	if tile.Tone >= 60 {
		glyphTone = 20
	}
	return color.Hct{Hue: tile.Hue, Chroma: min(tile.Chroma, glyphMaxChroma), Tone: glyphTone}
}

func backOf(tile color.Hct) color.Hct {
	return color.Hct{Hue: tile.Hue, Chroma: tile.Chroma, Tone: max(tile.Tone-backToneDrop, backToneFloor)}
}

// harmonize turns hue toward keyHue by half the distance, at most 15 degrees, the shorter way round.
func harmonize(hue, keyHue float64) float64 {
	rotation := min(num.DifferenceDegrees(hue, keyHue)*0.5, harmonizeMaxDegrees)
	// Material's sanitizeDegrees: [0, 360), so a full turn lands on 0.
	turned := math.Mod(hue+rotation*num.RotationDirection(hue, keyHue), 360)
	if turned < 0 {
		turned += 360
	}
	return turned
}

func styleChroma(chroma float64, style string) float64 {
	switch style {
	case StyleContent:
		return chroma
	case StyleNeutral:
		return min(chroma, neutralMaxChroma)
	}
	return min(chroma, tonalMaxChroma)
}

// guardTone moves the tile away from the tone that sits on it until they reach a 3:1 contrast,
// stopping at tone 10 or 96. A tie moves toward the mode's own side: darker in dark mode.
func guardTone(tone, against float64, dark bool) float64 {
	dir := 1.0
	if against > tone || (against == tone && dark) {
		dir = -1
	}
	return guardToward(tone, against, dir)
}

// guardEither is guardTone that turns the other way when its own side runs out of tones before 3:1.
func guardEither(tone, against float64, dark bool) float64 {
	guarded := guardTone(tone, against, dark)
	if contrast.RatioOfTones(guarded, against) >= minTileContrast {
		return guarded
	}
	dir := 1.0
	if guarded > against {
		dir = -1
	}
	other := guardToward(tone, against, dir)
	if contrast.RatioOfTones(other, against) > contrast.RatioOfTones(guarded, against) {
		return other
	}
	return guarded
}

func guardToward(tone, against, dir float64) float64 {
	for contrast.RatioOfTones(tone, against) < minTileContrast {
		if dir < 0 {
			if tone <= guardToneLow {
				break
			}
			tone = max(tone-guardToneStep, guardToneLow)
		} else {
			if tone >= guardToneHigh {
				break
			}
			tone = min(tone+guardToneStep, guardToneHigh)
		}
	}
	return tone
}

// tileSpec is what every app tile shares; only the logo differs per app.
type tileSpec struct {
	color   string
	primary color.Hct
	keyHue  float64
	style   string
	tone    int
	dark    bool
	app     string
	shape   string
}

func (o *Options) tileSpec(primary string) (tileSpec, error) {
	hct, err := parseHct(primary)
	if err != nil {
		return tileSpec{}, fmt.Errorf("primary: %w", err)
	}
	return tileSpec{
		color: o.tileColor(), primary: hct, keyHue: hct.Hue, style: o.tileStyle(),
		tone: clampTone(o.TileTone), dark: o.dark(), app: o.appStyle(), shape: o.Shape,
	}, nil
}

// logo is what sampling an app's icon found: a seed color, the plate it is drawn on, or neither.
type logo struct {
	seed   color.Hct
	seeded bool
	plate  color.ARGB
	plated bool
	reach  float64
	// spread is reach in each slice of the eighth of a turn from an axis to a diagonal, as colorseed.Spread.
	spread []float64
}

func tilesEmpty(cfg duxicons.TilesConfig) bool {
	return len(cfg.Apps) == 0 && cfg.Shell == nil && cfg.Dux == nil
}

func tileOf(r Ramp) duxicons.Tile {
	return duxicons.Tile{Tile: r.Front, Glyph: r.Glyph, Back: r.Back}
}

// tileFor colors one app. Without a seed of its own an app takes the theme primary, so the set doesn't mix tile tones.
func (s tileSpec) tileFor(l logo) duxicons.Tile {
	seed := s.primary
	if l.seeded {
		seed = l.seed
	}
	switch {
	case s.color == TileRing:
		return ringTile(seed, s, s.app == AppTinted)
	// A tinted logo is repainted, so its own plate or color would not match the tile.
	case s.color == TileEdge && s.app != AppTinted && l.plated:
		return edgeTile(l, s.shape)
	case s.color == TileEdge && s.app != AppTinted && l.seeded:
		return tileOf(seedTile(l.seed, s))
	}
	return tileOf(appTile(seed, s))
}

// uniform reports whether every app, the shell and dux icons alike, wears one tile whatever its logo.
func (s tileSpec) uniform() bool {
	return s.app == AppThemed || s.app == AppMonochrome || s.app == AppGlass
}

// uniformTile is the one tile of the themed styles: the theme hue, or a near-neutral tinted by it, under a light
// or dark glyph. A set tile tone moves the tile, and the glyph turns to whichever side of it reads; the bare
// glyph stays at the mode's tone, since the panel under it does not move.
func (s tileSpec) uniformTile() duxicons.Tile {
	if s.app == AppGlass {
		return s.glassTile()
	}
	tileTone, tileChroma := float64(themedTileToneDark), min(s.primary.Chroma, themedTileMaxChroma)
	if !s.dark {
		tileTone = themedTileToneLight
	}
	if s.app == AppMonochrome {
		tileChroma, tileTone = min(s.primary.Chroma, monochromeMaxChroma), monochromeTileDark
		if !s.dark {
			tileTone = monochromeTileLight
		}
	}
	if s.tone != ToneAuto {
		tileTone = float64(s.tone)
	}

	glyph := color.Hct{Hue: s.primary.Hue}
	switch {
	case s.app == AppMonochrome && tileTone < uniformLightTileAbove:
		glyph.Chroma, glyph.Tone = tileChroma, monochromeGlyphDark
	case s.app == AppMonochrome:
		glyph.Chroma, glyph.Tone = tileChroma, monochromeGlyphLight
	case tileTone < uniformLightTileAbove:
		glyph.Chroma, glyph.Tone = min(s.primary.Chroma, themedGlyphMaxDark), themedGlyphToneDark
	default:
		glyph.Chroma, glyph.Tone = min(s.primary.Chroma, themedGlyphMaxLight), themedGlyphToneLight
	}

	drop := float64(uniformBackDropDark)
	if !s.dark {
		drop = uniformBackDropLight
	}
	bare := color.Hct{Hue: s.primary.Hue, Chroma: tileChroma, Tone: bareToneDark}
	if !s.dark {
		bare.Tone = bareToneLight
	}
	tile := color.Hct{Hue: s.primary.Hue, Chroma: tileChroma, Tone: tileTone}
	back := color.Hct{Hue: s.primary.Hue, Chroma: tileChroma, Tone: max(tileTone-drop, 0)}
	return duxicons.Tile{Tile: hexOf(tile.ToARGB()), Glyph: hexOf(glyph.ToARGB()), Back: hexOf(back.ToARGB()), Bare: hexOf(bare.ToARGB())}
}

// glassTile is the Glass style's tile: a deep tint under a frosted glyph in dark mode, a pale one under a deep
// glyph in light mode, both in the theme hue. A set tile tone moves the tint and the glyph turns to whichever side
// of it reads. The bare glyph is the tiled one, which reads on the mode's panels too.
func (s tileSpec) glassTile() duxicons.Tile {
	tintTone := float64(glassTintToneDark)
	if !s.dark {
		tintTone = glassTintToneLight
	}
	if s.tone != ToneAuto {
		tintTone = float64(s.tone)
	}
	glyphTone := float64(glassGlyphToneDark)
	if tintTone >= uniformLightTileAbove {
		glyphTone = glassGlyphToneLight
	}
	tint := color.Hct{Hue: s.primary.Hue, Chroma: min(s.primary.Chroma, glassTintMaxChroma), Tone: tintTone}
	glyph := hexOf(color.Hct{Hue: s.primary.Hue, Chroma: min(s.primary.Chroma, glassGlyphMaxChroma), Tone: glyphTone}.ToARGB())
	back := tint
	back.Tone = max(tintTone-uniformBackDropDark, 0)
	return duxicons.Tile{Tile: hexOf(tint.ToARGB()), Glyph: glyph, Back: hexOf(back.ToARGB()), Bare: glyph}
}

// edgeTile is the plate the logo is drawn on, exactly, so the tile and the logo's own plate read as one.
func edgeTile(l logo, shape string) duxicons.Tile {
	plate := l.plate.ToHct()
	return duxicons.Tile{
		Tile:  hexOf(l.plate),
		Glyph: hexOf(glyphOf(plate).ToARGB()),
		Back:  hexOf(backOf(plate).ToARGB()),
		Reach: math.Round(fitReach(l, shape)*1000) / 1000,
	}
}

// tileOutlines is how far each tile shape symmetric about its axes and diagonals reaches from its center at an
// angle from an axis, up to a diagonal, as a fraction of the inset circle the generator grows a logo into.
var tileOutlines = map[string]func(phi float64) float64{
	"circle": func(float64) float64 { return 1 },
	// Within half a percent of the template's outline.
	"squircle": func(phi float64) float64 {
		return math.Pow(math.Pow(math.Cos(phi), 4)+math.Pow(math.Sin(phi), 4), -0.25)
	},
	"rounded": roundedOutline(14.0 / 32),
	"square":  func(phi float64) float64 { return 1 / math.Cos(phi) },
}

// roundedOutline is the outline of a square with corners of this radius, as a fraction of its half-side.
func roundedOutline(radius float64) func(phi float64) float64 {
	return func(phi float64) float64 {
		c, s := math.Cos(phi), math.Sin(phi)
		if s/c <= 1-radius {
			return 1 / c
		}
		// Where the ray meets the corner circle centered on the diagonal at 1-radius.
		k := 1 - radius
		b := k * (c + s)
		return b + math.Sqrt(b*b-2*k*k+radius*radius)
	}
}

// fitReach is the reach a logo is grown by: how far it spreads against the tile's own outline rather than the
// inset circle, so a rounded square grows into a squircle's corners and still stays inside it. A shape with no
// known outline, or a logo sampled without a spread, keeps its plain reach.
func fitReach(l logo, shape string) float64 {
	outline, ok := tileOutlines[shape]
	if !ok || len(l.spread) == 0 {
		return l.reach
	}
	fit := 0.0
	for i, spread := range l.spread {
		// Every outline is nearest the center at a slice's side toward the axis.
		fit = max(fit, spread/outline(float64(i)/float64(len(l.spread))*math.Pi/4))
	}
	return fit
}

// seedTile is the seed itself, unharmonized and uncapped, only moved off the logo's tone until it reads.
func seedTile(seed color.Hct, s tileSpec) Ramp {
	return tileRamp(color.Hct{Hue: seed.Hue, Chroma: seed.Chroma, Tone: guardEither(seed.Tone, seed.Tone, s.dark)})
}

// ringTile is a near-neutral tile in the theme's hue, ringed in the logo's own hue. A painted glyph, the shell
// icons', is drawn in the ring glyph tone, so that is what the tile must clear instead of the logo.
func ringTile(seed color.Hct, s tileSpec, painted bool) duxicons.Tile {
	tone, ringTone := float64(ringTileToneDark), float64(ringToneDark)
	glyphTone := float64(ringGlyphToneDark)
	if !s.dark {
		tone, ringTone, glyphTone = ringTileToneLight, ringToneLight, ringGlyphToneLight
	}
	if s.tone != ToneAuto {
		tone = float64(s.tone)
	}
	chroma := min(s.primary.Chroma, ringTileMaxChroma)
	against := seed.Tone
	if painted {
		against = glyphTone
	}
	tile := color.Hct{Hue: s.primary.Hue, Chroma: chroma, Tone: guardTone(tone, against, s.dark)}
	// A gray seed, only ever a gray theme primary, has an arbitrary hue; at full chroma that rings in a stray color.
	ringC := float64(ringChroma)
	if seed.Chroma < minSeedChroma {
		ringC = min(seed.Chroma, ringTileMaxChroma)
	}
	ring := color.Hct{Hue: seed.Hue, Chroma: ringC, Tone: guardEither(ringTone, tile.Tone, s.dark)}
	r := tileRamp(tile)
	if painted {
		r.Glyph = hexOf(color.Hct{Hue: tile.Hue, Chroma: chroma, Tone: glyphTone}.ToARGB())
	}
	p := tileOf(r)
	p.Ring = hexOf(ring.ToARGB())
	return p
}

// appTile colors an app's tile from its logo's seed, harmonized toward the theme so a dock still reads as one set.
func appTile(seed color.Hct, s tileSpec) Ramp {
	hue := harmonize(seed.Hue, s.keyHue)
	chroma := styleChroma(seed.Chroma, s.style)
	if s.app == AppTinted {
		return tintedTile(hue, chroma, s)
	}
	tone := float64(appTileToneDark)
	if !s.dark {
		tone = appTileToneLight
	}
	if s.tone != ToneAuto {
		tone = float64(s.tone)
	}
	// The logo keeps its own colors, and the seed stands for them.
	return tileRamp(color.Hct{Hue: hue, Chroma: chroma, Tone: guardTone(tone, seed.Tone, s.dark)})
}

// tintedTile is a tinted app's tile: the pack repaints the logo in the glyph's tones, so the glyph is what
// must read on it.
func tintedTile(hue, chroma float64, s tileSpec) Ramp {
	tone, glyphTone := float64(tintedTileToneDark), float64(ringGlyphToneDark)
	if !s.dark {
		tone, glyphTone = tintedTileToneLight, ringGlyphToneLight
	}
	if s.tone != ToneAuto {
		tone = float64(s.tone)
	}
	tile := color.Hct{Hue: hue, Chroma: chroma, Tone: guardTone(tone, glyphTone, s.dark)}
	glyph := color.Hct{Hue: hue, Chroma: chroma, Tone: glyphTone}
	return Ramp{Front: hexOf(tile.ToARGB()), Back: hexOf(backOf(tile).ToARGB()), Glyph: hexOf(glyph.ToARGB())}
}

// ownPalettes colors the pack's own icons in the color and tinted styles: the DMS shell icons and the tiled
// dev.duxlabs.* apps. Ring tiles put both on the vendor apps' neutral tile, ringed in the theme hue, with
// both retoned identically to the theme tile when not tinted. Otherwise tinted puts both on an unseeded
// vendor app's tile and color lets both wear the theme tile. When vendorTiled is false, both keep the theme tile.
func (s tileSpec) ownPalettes(ramp Ramp, vendorTiled bool) (shell, dux *duxicons.Tile) {
	if !vendorTiled {
		return nil, nil
	}
	tinted := s.app == AppTinted
	if s.color != TileRing {
		if tinted {
			p := s.tileFor(logo{})
			d := p
			return &p, &d
		}
		return nil, nil
	}

	// Both art sets keep their own tones, retoned to the tile hue, on an unseeded vendor app's tile.
	d := ringTile(s.primary, s, tinted)
	if !tinted {
		d.Tint = ramp.Front
	}

	glyphTone := float64(ringGlyphToneDark)
	if !s.dark {
		glyphTone = ringGlyphToneLight
	}
	g := ringTile(s.primary, s, true)
	g.Glyph = hexOf(color.Hct{Hue: s.primary.Hue, Chroma: s.primary.Chroma, Tone: glyphTone}.ToARGB())
	if !tinted {
		g.Tint = ramp.Front
	}
	return &g, &d
}

// uniformPalettes puts the shell icons and the dux apps on the themed styles' one tile, the dux art in its glyph color.
func (s tileSpec) uniformPalettes() (shell, dux *duxicons.Tile) {
	t := s.uniformTile()
	d := t
	d.Tint = t.Glyph
	return &t, &d
}
