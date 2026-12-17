package screenshot

import (
	"encoding/binary"
	"fmt"
	"hash/crc32"

	"github.com/duxlabs-dev/dux-shell/core/internal/proto/wp_color_management"
)

// CICP holds H.273 coding-independent code points describing the color
// encoding of a capture (e.g. BT.2020 primaries + PQ transfer for HDR).
type CICP struct {
	Primaries uint8
	TF        uint8
	// cd/m² of SDR white, 0 when the compositor does not say; not part of the encoding.
	RefLum float64
}

func (c *CICP) sameEncoding(o *CICP) bool {
	return o != nil && c.Primaries == o.Primaries && c.TF == o.TF
}

func (c *CICP) isPQ2020() bool {
	return c.Primaries == 9 && c.TF == 16
}

// SRGBBuffer returns the capture for consumers without color management: Buffer itself when
// it already is sRGB, a converted copy for HDR.
func (r *CaptureResult) SRGBBuffer() (*ShmBuffer, uint32, error) {
	if r.CICP == nil {
		return r.Buffer, r.Format, nil
	}
	if !r.CICP.isPQ2020() || !PixelFormat(r.Format).Is10Bit() {
		return nil, 0, fmt.Errorf("no sRGB conversion for color primaries %d, transfer %d", r.CICP.Primaries, r.CICP.TF)
	}
	buf, err := CreateShmBuffer(r.Buffer.Width, r.Buffer.Height, r.Buffer.Stride)
	if err != nil {
		return nil, 0, err
	}
	copy(buf.Data(), r.Buffer.Data())
	buf.Format = PixelFormat(r.Format)
	buf.ConvertPQ2020ToSRGB(r.CICP.RefLum)
	return buf, uint32(buf.Format), nil
}

// wp_color_manager_v1 named encoding -> ITU-T H.273 code point
var cicpPrimaries = map[wp_color_management.WpColorManagerV1Primaries]uint8{
	wp_color_management.WpColorManagerV1PrimariesSrgb:        1,
	wp_color_management.WpColorManagerV1PrimariesPalM:        4,
	wp_color_management.WpColorManagerV1PrimariesPal:         5,
	wp_color_management.WpColorManagerV1PrimariesNtsc:        6,
	wp_color_management.WpColorManagerV1PrimariesGenericFilm: 8,
	wp_color_management.WpColorManagerV1PrimariesBt2020:      9,
	wp_color_management.WpColorManagerV1PrimariesCie1931Xyz:  10,
	wp_color_management.WpColorManagerV1PrimariesDciP3:       11,
	wp_color_management.WpColorManagerV1PrimariesDisplayP3:   12,
}

var cicpTF = map[wp_color_management.WpColorManagerV1TransferFunction]uint8{
	wp_color_management.WpColorManagerV1TransferFunctionBt1886:    1,
	wp_color_management.WpColorManagerV1TransferFunctionGamma22:   4,
	wp_color_management.WpColorManagerV1TransferFunctionGamma28:   5,
	wp_color_management.WpColorManagerV1TransferFunctionSt240:     7,
	wp_color_management.WpColorManagerV1TransferFunctionExtLinear: 8,
	wp_color_management.WpColorManagerV1TransferFunctionLog100:    9,
	wp_color_management.WpColorManagerV1TransferFunctionLog316:    10,
	wp_color_management.WpColorManagerV1TransferFunctionXvycc:     11,
	wp_color_management.WpColorManagerV1TransferFunctionSrgb:      13,
	wp_color_management.WpColorManagerV1TransferFunctionExtSrgb:   13,
	wp_color_management.WpColorManagerV1TransferFunctionSt2084Pq:  16,
	wp_color_management.WpColorManagerV1TransferFunctionSt428:     17,
	wp_color_management.WpColorManagerV1TransferFunctionHlg:       18,
}

// cicpFromNamed maps a named output color encoding to CICP. Plain SDR/sRGB
// encodings return nil: untagged PNG already means sRGB, and tagging adds
// only compatibility risk.
func cicpFromNamed(primaries, tf uint32) *CICP {
	p, okP := cicpPrimaries[wp_color_management.WpColorManagerV1Primaries(primaries)]
	t, okT := cicpTF[wp_color_management.WpColorManagerV1TransferFunction(tf)]
	if !okP || !okT {
		return nil
	}

	hdr := false
	switch wp_color_management.WpColorManagerV1TransferFunction(tf) {
	case wp_color_management.WpColorManagerV1TransferFunctionSt2084Pq,
		wp_color_management.WpColorManagerV1TransferFunctionHlg:
		hdr = true
	}

	wide := false
	switch wp_color_management.WpColorManagerV1Primaries(primaries) {
	case wp_color_management.WpColorManagerV1PrimariesBt2020,
		wp_color_management.WpColorManagerV1PrimariesCie1931Xyz,
		wp_color_management.WpColorManagerV1PrimariesDciP3,
		wp_color_management.WpColorManagerV1PrimariesDisplayP3:
		wide = true
	}

	if !hdr && !wide {
		return nil
	}
	return &CICP{Primaries: p, TF: t}
}

func (c *CICP) chunks() [][]byte {
	if c == nil {
		return nil
	}
	return [][]byte{c.chunk()}
}

func (c *CICP) chunk() []byte {
	payload := []byte{'c', 'I', 'C', 'P', c.Primaries, c.TF, 0, 1} // matrix=RGB, full range
	chunk := binary.BigEndian.AppendUint32(make([]byte, 0, 16), 4)
	chunk = append(chunk, payload...)
	return binary.BigEndian.AppendUint32(chunk, crc32.ChecksumIEEE(payload))
}

// an 8-bit screencopy of an HDR output can hold plain sRGB, so only deep captures get tagged
func (s *Screenshoter) outputCICP(output *WaylandOutput, deep bool) *CICP {
	if s.colorMgr == nil || !deep {
		return nil
	}

	desc, ok := wp_color_management.QueryOutputDescription(s.colorMgr, output.wlOutput, s.roundtrip)
	if !ok {
		return nil
	}
	cicp := cicpFromNamed(desc.Primaries, desc.TF)
	if cicp != nil {
		cicp.RefLum = float64(desc.ReferenceLum)
	}
	return cicp
}
