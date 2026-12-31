package screenshot

import (
	"bytes"
	"encoding/binary"
	"errors"
	"image"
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

func TestEncodeBufferPPMMatchesEncodePPM(t *testing.T) {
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

			var want, got bytes.Buffer
			if err := EncodePPM(&want, BufferToImageWithFormat(buf, uint32(tc.format))); err != nil {
				t.Fatal(err)
			}
			if err := EncodeBufferPPM(&got, buf, uint32(tc.format)); err != nil {
				t.Fatal(err)
			}
			if !bytes.Equal(got.Bytes(), want.Bytes()) {
				t.Fatalf("EncodeBufferPPM output differs from EncodePPM for %s", tc.name)
			}
		})
	}
}

func TestEncodePPMEdgeCases(t *testing.T) {
	// Empty / invalid dimensions return an error before writing anything.
	var empty bytes.Buffer
	if err := EncodePPM(&empty, image.NewRGBA(image.Rectangle{})); err == nil || empty.Len() != 0 {
		t.Fatalf("EncodePPM empty: err=%v len=%d", err, empty.Len())
	}
	if err := EncodeBufferPPM(&empty, &ShmBuffer{Width: 0, Height: 2}, uint32(FormatXRGB8888)); err == nil || empty.Len() != 0 {
		t.Fatalf("EncodeBufferPPM zero width: err=%v len=%d", err, empty.Len())
	}

	// SubImage with non-zero Min matches full crop.
	full := image.NewRGBA(image.Rect(0, 0, 4, 4))
	for i := range full.Pix {
		full.Pix[i] = byte(i)
	}
	sub := full.SubImage(image.Rect(1, 1, 3, 4)).(*image.RGBA)
	var subOut bytes.Buffer
	if err := EncodePPM(&subOut, sub); err != nil {
		t.Fatal(err)
	}
	wantSub := []byte("P6\n2 3\n255\n")
	for y := 1; y < 4; y++ {
		for x := 1; x < 3; x++ {
			off := y*full.Stride + x*4
			wantSub = append(wantSub, full.Pix[off+0], full.Pix[off+1], full.Pix[off+2])
		}
	}
	if !bytes.Equal(subOut.Bytes(), wantSub) {
		t.Fatalf("subimage output = % x, want % x", subOut.Bytes(), wantSub)
	}

	// Truncated buffer and negative stride zero-fill without panicking.
	var truncOut bytes.Buffer
	if err := writePPMStream(&truncOut, []byte{1, 2, 3, 4, 5}, 2, 2, 8, packBGRX); err != nil {
		t.Fatal(err)
	}
	wantTrunc := append([]byte("P6\n2 2\n255\n"), 3, 2, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0)
	if !bytes.Equal(truncOut.Bytes(), wantTrunc) {
		t.Fatalf("truncated output = % x, want % x", truncOut.Bytes(), wantTrunc)
	}
	var negOut bytes.Buffer
	if err := writePPMStream(&negOut, []byte{1, 2, 3, 4}, 2, 1, -8, packBGRX); err != nil {
		t.Fatal(err)
	}
	wantNeg := append([]byte("P6\n2 1\n255\n"), 0, 0, 0, 0, 0, 0)
	if !bytes.Equal(negOut.Bytes(), wantNeg) {
		t.Fatalf("negative stride output = % x, want % x", negOut.Bytes(), wantNeg)
	}

	// Round-trip with ReadPPM.
	buf, err := CreateShmBuffer(2, 1, 8)
	if err != nil {
		t.Fatal(err)
	}
	defer buf.Close()
	copy(buf.Data(), []byte{0x10, 0x20, 0x30, 0xFF, 0xAA, 0xBB, 0xCC, 0xFF})
	var rt bytes.Buffer
	if err := EncodeBufferPPM(&rt, buf, uint32(FormatXRGB8888)); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(t.TempDir(), "rt.ppm")
	if err := os.WriteFile(path, rt.Bytes(), 0o600); err != nil {
		t.Fatal(err)
	}
	loaded, err := ReadPPM(path)
	if err != nil {
		t.Fatal(err)
	}
	defer loaded.Close()
	if !bytes.Equal(loaded.Data()[:8], buf.Data()[:8]) {
		t.Fatalf("round-trip mismatch: got % x, want % x", loaded.Data()[:8], buf.Data()[:8])
	}

	// Writer error propagates on flush.
	wantErr := errors.New("boom")
	if err := EncodeBufferPPM(errWriter{err: wantErr}, buf, uint32(FormatXRGB8888)); !errors.Is(err, wantErr) {
		t.Fatalf("err = %v, want %v", err, wantErr)
	}
}

type errWriter struct{ err error }

func (w errWriter) Write([]byte) (int, error) { return 0, w.err }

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
