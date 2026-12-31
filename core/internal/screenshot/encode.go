package screenshot

import (
	"bufio"
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"image"
	"image/jpeg"
	"io"
	"os"
	"path/filepath"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

func BufferToImage(buf *ShmBuffer) *image.RGBA {
	return BufferToImageWithFormat(buf, uint32(FormatARGB8888))
}

func tenBitSwapRB(format uint32) bool {
	return format == uint32(FormatARGB2101010) || format == uint32(FormatXRGB2101010)
}

func tenBitRowsToRGBA(buf *ShmBuffer, format uint32, y0, y1 int) *image.RGBA {
	img := image.NewRGBA(image.Rect(0, 0, buf.Width, y1-y0))
	data := buf.Data()
	swapRB := tenBitSwapRB(format)

	for y := y0; y < y1; y++ {
		srcOff := y * buf.Stride
		dstOff := (y - y0) * img.Stride
		for x := 0; x < buf.Width; x++ {
			si := srcOff + x*4
			di := dstOff + x*4
			if si+4 > len(data) || di+4 > len(img.Pix) {
				continue
			}
			v := binary.LittleEndian.Uint32(data[si:])
			c0, c1, c2 := uint8(v>>2), uint8(v>>12), uint8(v>>22)
			if swapRB {
				c0, c2 = c2, c0
			}
			img.Pix[di+0], img.Pix[di+1], img.Pix[di+2], img.Pix[di+3] = c0, c1, c2, 255
		}
	}
	return img
}

func BufferToImageWithFormat(buf *ShmBuffer, format uint32) *image.RGBA {
	return bufferRowsToRGBA(buf, format, 0, buf.Height)
}

func bufferRowsToRGBA(buf *ShmBuffer, format uint32, y0, y1 int) *image.RGBA {
	if PixelFormat(format).Is10Bit() {
		return tenBitRowsToRGBA(buf, format, y0, y1)
	}

	img := image.NewRGBA(image.Rect(0, 0, buf.Width, y1-y0))
	data := buf.Data()

	var swapRB bool
	switch format {
	case uint32(FormatABGR8888), uint32(FormatXBGR8888):
		swapRB = false
	default:
		swapRB = true
	}

	for y := y0; y < y1; y++ {
		srcOff := y * buf.Stride
		dstOff := (y - y0) * img.Stride
		for x := 0; x < buf.Width; x++ {
			si := srcOff + x*4
			di := dstOff + x*4
			if si+3 >= len(data) || di+3 >= len(img.Pix) {
				continue
			}
			if swapRB {
				img.Pix[di+0] = data[si+2]
				img.Pix[di+1] = data[si+1]
				img.Pix[di+2] = data[si+0]
			} else {
				img.Pix[di+0] = data[si+0]
				img.Pix[di+1] = data[si+1]
				img.Pix[di+2] = data[si+2]
			}
			img.Pix[di+3] = 255
		}
	}
	return img
}

func ImageToBuffer(img image.Image) (*ShmBuffer, error) {
	bounds := img.Bounds()
	w, h := bounds.Dx(), bounds.Dy()
	buf, err := CreateShmBuffer(w, h, w*4)
	if err != nil {
		return nil, err
	}

	data := buf.Data()
	switch src := img.(type) {
	case *image.NRGBA:
		for y := range h {
			srcOff := y * src.Stride
			dstOff := y * buf.Stride
			for x := range w {
				si, di := srcOff+x*4, dstOff+x*4
				a := uint32(src.Pix[si+3])
				data[di+0] = uint8(uint32(src.Pix[si+2]) * a / 255)
				data[di+1] = uint8(uint32(src.Pix[si+1]) * a / 255)
				data[di+2] = uint8(uint32(src.Pix[si+0]) * a / 255)
				data[di+3] = uint8(a)
			}
		}
	case *image.RGBA:
		for y := range h {
			srcOff := y * src.Stride
			dstOff := y * buf.Stride
			for x := range w {
				si, di := srcOff+x*4, dstOff+x*4
				data[di+0] = src.Pix[si+2]
				data[di+1] = src.Pix[si+1]
				data[di+2] = src.Pix[si+0]
				data[di+3] = src.Pix[si+3]
			}
		}
	default:
		for y := range h {
			dstOff := y * buf.Stride
			for x := range w {
				cr, cg, cb, ca := img.At(bounds.Min.X+x, bounds.Min.Y+y).RGBA()
				di := dstOff + x*4
				data[di+0] = uint8(cb >> 8)
				data[di+1] = uint8(cg >> 8)
				data[di+2] = uint8(cr >> 8)
				data[di+3] = uint8(ca >> 8)
			}
		}
	}
	buf.Format = FormatARGB8888
	return buf, nil
}

func EncodeJPEG(w io.Writer, img image.Image, quality int) error {
	return jpeg.Encode(w, img, &jpeg.Options{Quality: quality})
}

func packPPM2101010(swapRB bool) func(dst, src []byte) {
	return func(dst, src []byte) {
		for x := range len(dst) / 3 {
			v := binary.LittleEndian.Uint32(src[x*4:])
			c0, c1, c2 := uint8(v>>2), uint8(v>>12), uint8(v>>22)
			if swapRB {
				c0, c2 = c2, c0
			}
			d := dst[x*3 : x*3+3]
			d[0], d[1], d[2] = c0, c1, c2
		}
	}
}

func writePPMStream(w io.Writer, data []byte, width, height, stride int, pack func(dst, src []byte)) error {
	if width <= 0 || height <= 0 {
		return errors.New("ppm: empty image")
	}
	header := fmt.Sprintf("P6\n%d %d\n255\n", width, height)
	rowBytes := width * 3
	bw := bufio.NewWriterSize(w, min(256*1024, max(4096, len(header)+height*rowBytes)))
	if _, err := bw.WriteString(header); err != nil {
		return err
	}
	row := make([]byte, rowBytes)
	for y := range height {
		srcOff := y * stride
		avail := 0
		if stride >= 0 && srcOff >= 0 && srcOff < len(data) {
			avail = min(width, (len(data)-srcOff)/4)
		}
		if avail > 0 {
			pack(row[:avail*3], data[srcOff:srcOff+avail*4])
		}
		if avail < width {
			clear(row[avail*3:])
		}
		if _, err := bw.Write(row); err != nil {
			return err
		}
	}
	return bw.Flush()
}

func EncodePPM(w io.Writer, img *image.RGBA) error {
	bounds := img.Bounds()
	return writePPMStream(w, img.Pix, bounds.Dx(), bounds.Dy(), img.Stride, packRGBX)
}

// EncodeBufferPPM writes an 8-bit binary P6 PPM directly from the capture buffer without allocating an intermediate RGBA image.
func EncodeBufferPPM(w io.Writer, buf *ShmBuffer, format uint32) error {
	var pack func(dst, src []byte)
	switch {
	case PixelFormat(format).Is10Bit():
		pack = packPPM2101010(tenBitSwapRB(format))
	case format == uint32(FormatABGR8888) || format == uint32(FormatXBGR8888):
		pack = packRGBX
	default:
		pack = packBGRX
	}
	return writePPMStream(w, buf.Data(), buf.Width, buf.Height, buf.Stride, pack)
}

// ReadPPM loads a binary 8-bit PPM, the uncompressed image Qt writes fastest.
func ReadPPM(path string) (*ShmBuffer, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var magic string
	var w, h, maxVal int
	r := bytes.NewReader(data)
	if _, err := fmt.Fscan(r, &magic, &w, &h, &maxVal); err != nil {
		return nil, err
	}
	// One whitespace byte separates the header from the pixels.
	pix := data[min(len(data), len(data)-r.Len()+1):]
	if magic != "P6" || maxVal != 255 || w <= 0 || h <= 0 || w > 1<<15 || h > 1<<15 || len(pix) < w*h*3 {
		return nil, fmt.Errorf("not an 8-bit binary PPM: %s", path)
	}

	buf, err := CreateShmBuffer(w, h, w*4)
	if err != nil {
		return nil, err
	}
	dst := buf.Data()
	for i := range w * h {
		dst[i*4+0] = pix[i*3+2]
		dst[i*4+1] = pix[i*3+1]
		dst[i*4+2] = pix[i*3+0]
		dst[i*4+3] = 0xFF
	}
	buf.Format = FormatXRGB8888
	return buf, nil
}

func GenerateFilename(format Format) string {
	t := time.Now()
	ext := "png"
	switch format {
	case FormatJPEG:
		ext = "jpg"
	case FormatPPM:
		ext = "ppm"
	}
	return fmt.Sprintf("screenshot_%s.%s", t.Format("2006-01-02_15-04-05"), ext)
}

func GetOutputDir() string {
	if dir := os.Getenv("DMS_SCREENSHOT_DIR"); dir != "" {
		return dir
	}

	home, _ := os.UserHomeDir()
	pictures := utils.XDGPicturesDir()
	// Without user-dirs.dirs, match the ~/Pictures that Qt and the settings page assume.
	if pictures == "" && home != "" {
		pictures = filepath.Join(home, "Pictures")
	}
	if pictures != "" {
		screenshotDir := filepath.Join(pictures, "Screenshots")
		if err := os.MkdirAll(screenshotDir, 0o755); err == nil {
			return screenshotDir
		}
		if info, err := os.Stat(pictures); err == nil && info.IsDir() {
			return pictures
		}
	}

	if home != "" {
		return home
	}
	return "."
}

func WriteToFile(buf *ShmBuffer, path string, format Format, quality int) error {
	return WriteToFileWithFormat(buf, path, format, quality, uint32(FormatARGB8888), nil)
}

func WriteToFileWithFormat(buf *ShmBuffer, path string, format Format, quality int, pixelFormat uint32, cicp *CICP) error {
	f, err := os.Create(path)
	if err != nil {
		return err
	}
	defer f.Close()

	switch format {
	case FormatJPEG:
		return EncodeBufferJPEG(f, buf, pixelFormat, quality)
	case FormatPPM:
		return EncodeBufferPPM(f, buf, pixelFormat)
	default:
		return EncodeBufferPNG(f, buf, pixelFormat, cicp)
	}
}
