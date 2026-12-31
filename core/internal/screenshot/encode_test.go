package screenshot

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"io"
	"os"
	"path/filepath"
	"testing"
)

func newTenBitBuffer(t *testing.T, format PixelFormat, v uint32) *ShmBuffer {
	t.Helper()
	buf, err := CreateShmBuffer(1, 1, 4)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { buf.Close() })
	buf.Format = format
	binary.LittleEndian.PutUint32(buf.Data(), v)
	return buf
}

func TestBufferToImageWithFormat10Bit(t *testing.T) {
	const r10, g10, b10 = uint32(1023), uint32(512), uint32(0)

	cases := []struct {
		name   string
		format PixelFormat
		v      uint32
	}{
		{"XRGB2101010", FormatXRGB2101010, r10<<20 | g10<<10 | b10},
		{"XBGR2101010", FormatXBGR2101010, b10<<20 | g10<<10 | r10},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			buf := newTenBitBuffer(t, tc.format, tc.v)
			img := BufferToImageWithFormat(buf, uint32(tc.format))

			want := [4]uint8{255, 128, 0, 255}
			var got [4]uint8
			copy(got[:], img.Pix)
			if got != want {
				t.Errorf("pixel = %v, want %v", got, want)
			}
		})
	}
}

func TestGetOutputDirWithoutUserDirs(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())
	t.Setenv("XDG_PICTURES_DIR", "")
	t.Setenv("DMS_SCREENSHOT_DIR", "")

	want := filepath.Join(home, "Pictures", "Screenshots")
	if got := GetOutputDir(); got != want {
		t.Fatalf("GetOutputDir() = %q, want %q", got, want)
	}
}

func TestReadPPM(t *testing.T) {
	path := filepath.Join(t.TempDir(), "in.ppm")
	// Pixel bytes that are themselves whitespace must not be eaten as header padding.
	if err := os.WriteFile(path, []byte("P6\n2 1\n255\n\n\x01\x02\x10\x20\x30"), 0o600); err != nil {
		t.Fatal(err)
	}
	buf, err := ReadPPM(path)
	if err != nil {
		t.Fatal(err)
	}
	defer buf.Close()

	want := []byte{0x02, 0x01, '\n', 0xFF, 0x30, 0x20, 0x10, 0xFF}
	if buf.Width != 2 || buf.Height != 1 || !bytes.Equal(buf.Data()[:8], want) {
		t.Fatalf("got %dx%d % x, want 2x1 % x", buf.Width, buf.Height, buf.Data()[:8], want)
	}
}

func TestEncodeBufferPPM(t *testing.T) {
	cases := []struct {
		name   string
		format PixelFormat
		stride int
	}{
		{"XRGB8888", FormatXRGB8888, 16},
		{"ARGB8888", FormatARGB8888, 16},
		{"XBGR8888", FormatXBGR8888, 16},
		{"ABGR8888", FormatABGR8888, 16},
		{"XRGB2101010", FormatXRGB2101010, 16},
		{"ARGB2101010", FormatARGB2101010, 16},
		{"XBGR2101010", FormatXBGR2101010, 16},
		{"ABGR2101010", FormatABGR2101010, 16},
		{"XRGB8888_padded_stride", FormatXRGB8888, 24},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			buf, err := CreateShmBuffer(4, 3, tc.stride)
			if err != nil {
				t.Fatal(err)
			}
			defer buf.Close()
			buf.Format = tc.format
			data := buf.Data()
			for i := 0; i < len(data); i += 4 {
				binary.LittleEndian.PutUint32(data[i:], uint32(i*2654435761))
			}

			img := BufferToImageWithFormat(buf, uint32(tc.format))
			want := []byte(fmt.Sprintf("P6\n%d %d\n255\n", buf.Width, buf.Height))
			for y := range buf.Height {
				for x := range buf.Width {
					off := y*img.Stride + x*4
					want = append(want, img.Pix[off+0], img.Pix[off+1], img.Pix[off+2])
				}
			}

			var got bytes.Buffer
			if err := EncodeBufferPPM(&got, buf, uint32(tc.format)); err != nil {
				t.Fatal(err)
			}
			if !bytes.Equal(got.Bytes(), want) {
				t.Fatalf("EncodeBufferPPM output mismatch for %s:\ngot:  % x\nwant: % x", tc.name, got.Bytes(), want)
			}
		})
	}
}

func TestEncodeBufferPPMEmpty(t *testing.T) {
	var out bytes.Buffer
	if err := EncodeBufferPPM(&out, &ShmBuffer{Width: 0, Height: 2}, uint32(FormatXRGB8888)); err == nil || out.Len() != 0 {
		t.Fatalf("zero width: err=%v len=%d", err, out.Len())
	}
}

func BenchmarkEncodeBufferPPM4K(b *testing.B) {
	buf, err := CreateShmBuffer(3840, 2160, 3840*4)
	if err != nil {
		b.Fatal(err)
	}
	defer buf.Close()
	for _, tc := range []struct {
		name   string
		format PixelFormat
	}{
		{"8bit", FormatXRGB8888},
		{"10bit", FormatXRGB2101010},
	} {
		b.Run(tc.name, func(b *testing.B) {
			for b.Loop() {
				if err := EncodeBufferPPM(io.Discard, buf, uint32(tc.format)); err != nil {
					b.Fatal(err)
				}
			}
		})
	}
}

func TestTrimRoundingPadding(t *testing.T) {
	drawnBuffer := func(w, h, drawnW, drawnH int) *ShmBuffer {
		buf, err := CreateShmBuffer(w, h, w*4)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { buf.Close() })
		for y := range drawnH {
			for x := range drawnW {
				copy(buf.Data()[y*buf.Stride+x*4:], []byte{byte(x), byte(y), 200, 255})
			}
		}
		return buf
	}

	padded := drawnBuffer(127, 7, 126, 6)
	trimRoundingPadding(padded, 1.25)
	var out bytes.Buffer
	if err := EncodeBufferPNG(&out, padded, uint32(FormatARGB8888), nil); err != nil {
		t.Fatal(err)
	}
	img, err := png.Decode(&out)
	if err != nil {
		t.Fatal(err)
	}
	if got := img.Bounds().Size(); got != image.Pt(126, 6) {
		t.Fatalf("padded size = %v, want 126x6", got)
	}
	if got := color.NRGBAModel.Convert(img.At(125, 5)); got != (color.NRGBA{R: 200, G: 5, B: 125, A: 255}) {
		t.Fatalf("last pixel = %v", got)
	}

	exact := drawnBuffer(125, 5, 124, 4)
	trimRoundingPadding(exact, 1.25)
	if exact.Width != 125 || exact.Height != 5 {
		t.Fatalf("exact size trimmed to %dx%d", exact.Width, exact.Height)
	}
}
