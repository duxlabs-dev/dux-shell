package clipboard

import (
	"bytes"
	"image"
	"image/png"
	"testing"

	"github.com/duxlabs-dev/dux-go/wlclipboard"
	"github.com/stretchr/testify/assert"
)

func TestFileOffers(t *testing.T) {
	var buf bytes.Buffer
	assert.NoError(t, png.Encode(&buf, image.NewRGBA(image.Rect(0, 0, 2, 2))))
	pngData := buf.Bytes()

	offers := []wlclipboard.Offer{
		{MimeType: "x-special/gnome-copied-files", Data: []byte("copy\nfile:///exported/shot.png")},
		{MimeType: "text/uri-list", Data: []byte("file:///exported/shot.png\r\n")},
	}
	offers = append(offers, wlclipboard.TextOffers("/home/u/shot.png")...)
	offers = append(offers, wlclipboard.Offer{MimeType: "image/png", Data: pngData})
	assert.Equal(t, offers, FileOffers([]string{"/exported/shot.png"}, []string{"/home/u/shot.png"}, pngData, false))

	offers = []wlclipboard.Offer{
		{MimeType: "x-special/gnome-copied-files", Data: []byte("copy\nfile:///tmp/my%20notes%23.txt")},
		{MimeType: "text/uri-list", Data: []byte("file:///tmp/my%20notes%23.txt\r\n")},
	}
	offers = append(offers, wlclipboard.TextOffers("/tmp/my notes#.txt")...)
	assert.Equal(t, offers, FileOffers([]string{"/tmp/my notes#.txt"}, []string{"/tmp/my notes#.txt"}, []byte("hello"), false))
}

func TestFileOffersMany(t *testing.T) {
	three := []string{"/a/one.txt", "/b/my notes#2.txt", "/c/dir"}
	threeURIs := "file:///a/one.txt\nfile:///b/my%20notes%232.txt\nfile:///c/dir"
	tests := []struct {
		name  string
		paths []string
		cut   bool
		want  []wlclipboard.Offer
	}{
		{"cut one", []string{"/tmp/my notes#.txt"}, true, append([]wlclipboard.Offer{
			{MimeType: "x-special/gnome-copied-files", Data: []byte("cut\nfile:///tmp/my%20notes%23.txt")},
			{MimeType: "text/uri-list", Data: []byte("file:///tmp/my%20notes%23.txt\r\n")},
			{MimeType: "application/x-kde-cutselection", Data: []byte("1")},
		}, wlclipboard.TextOffers("/tmp/my notes#.txt")...)},
		{"copy three", three, false, append([]wlclipboard.Offer{
			{MimeType: "x-special/gnome-copied-files", Data: []byte("copy\n" + threeURIs)},
			{MimeType: "text/uri-list", Data: []byte("file:///a/one.txt\r\nfile:///b/my%20notes%232.txt\r\nfile:///c/dir\r\n")},
		}, wlclipboard.TextOffers("/a/one.txt\n/b/my notes#2.txt\n/c/dir")...)},
		{"cut three", three, true, append([]wlclipboard.Offer{
			{MimeType: "x-special/gnome-copied-files", Data: []byte("cut\n" + threeURIs)},
			{MimeType: "text/uri-list", Data: []byte("file:///a/one.txt\r\nfile:///b/my%20notes%232.txt\r\nfile:///c/dir\r\n")},
			{MimeType: "application/x-kde-cutselection", Data: []byte("1")},
		}, wlclipboard.TextOffers("/a/one.txt\n/b/my notes#2.txt\n/c/dir")...)},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			assert.Equal(t, tc.want, FileOffers(tc.paths, tc.paths, nil, tc.cut))
		})
	}
}
