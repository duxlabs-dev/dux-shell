package clipboard

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestSelectRichTextMimes(t *testing.T) {
	tests := []struct {
		preferred   string
		mimes       []string
		primary     string
		alternative string
	}{
		{"text/plain;charset=utf-8", []string{"text/html", "text/plain", "text/plain;charset=utf-8"}, "text/html", "text/plain;charset=utf-8"},
		{"UTF8_STRING", []string{"UTF8_STRING", "text/html"}, "text/html", "UTF8_STRING"},
		{"text/plain;charset=utf-8", []string{"text/plain;charset=utf-8"}, "text/plain;charset=utf-8", ""},
		{"image/png", []string{"image/png", "text/html"}, "image/png", ""},
		{"text/uri-list", []string{"text/uri-list", "text/html"}, "text/uri-list", ""},
	}

	for _, tt := range tests {
		primary, alt := selectRichTextMimes(tt.preferred, tt.mimes)
		assert.Equal(t, tt.primary, primary)
		assert.Equal(t, tt.alternative, alt)
	}
}

func TestHTMLToText(t *testing.T) {
	in := `<meta charset="utf-8">
<div style="font-family:Arial">
<p>Hi <strong>Ishita</strong>,</p>
<p>Line one<br>Line two &amp; more</p>
<ul><li>First</li><li>Second <a href="https://x.test">link</a></li></ul>
<table><tr><th>Item</th><th>Cost</th></tr><tr><td>A</td><td>10</td></tr></table>
<style>p{color:red}</style>
</div>`

	want := "Hi Ishita,\n\nLine one\nLine two & more\n\n- First\n- Second link\n\nItem\tCost\nA\t10"
	assert.Equal(t, want, htmlToText([]byte(in)))
}

func TestRichTextAlt(t *testing.T) {
	html := []byte("<p>Hello <b>world</b></p>")

	data, mime := richTextAlt(html, html, "text/plain")
	assert.Equal(t, "Hello world", string(data))
	assert.Equal(t, "text/plain;charset=utf-8", mime)

	data, mime = richTextAlt(html, []byte("Hello world (app text)"), "text/plain")
	assert.Equal(t, "Hello world (app text)", string(data))
	assert.Equal(t, "text/plain", mime)

	data, mime = richTextAlt([]byte("<img src=x>"), nil, "")
	assert.Nil(t, data)
	assert.Empty(t, mime)
}

func TestStoreClipboardEntry_HTMLKeepsFormattingAndText(t *testing.T) {
	m := newTestManagerWithDB(t)
	html := []byte("<meta charset=\"utf-8\"><p>Hello <strong>world</strong></p>")

	m.storeClipboardEntry(html, "text/html", html, "text/plain;charset=utf-8")

	history := m.GetHistory()
	require.Len(t, history, 1)
	assert.Equal(t, "text/html", history[0].MimeType)
	assert.Equal(t, "Hello world", history[0].Preview)

	entry, err := m.GetEntry(history[0].ID)
	require.NoError(t, err)
	assert.Equal(t, html, entry.Data)
	assert.Equal(t, "text/plain;charset=utf-8", entry.AltMimeType)
	assert.Equal(t, "Hello world", string(entry.AltData))

	text, err := m.PasteText()
	require.NoError(t, err)
	assert.Equal(t, "Hello world", text)
}
