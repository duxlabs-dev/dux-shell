package clipboard

import (
	"bytes"
	"regexp"
	"slices"
	"strings"

	"golang.org/x/net/html"
)

const htmlMimeType = "text/html"

// selectRichTextMimes keeps formatted text formatted: when a text copy also
// offers text/html, the HTML is stored as the entry and the plain text as its
// alternate, so a history restore serves both and pastes formatted in rich
// editors and as plain text everywhere else.
func selectRichTextMimes(preferred string, mimes []string) (primary, alt string) {
	if !slices.Contains(altTextMimeTypes, preferred) || !slices.Contains(mimes, htmlMimeType) {
		return preferred, ""
	}
	return htmlMimeType, preferred
}

// richTextAlt returns the plain-text alternate for an HTML entry. Tools like
// wl-copy serve the HTML source under the text/plain aliases too, so an
// alternate that is missing or identical to the HTML is derived from it.
func richTextAlt(data, altData []byte, altMime string) ([]byte, string) {
	if len(bytes.TrimSpace(altData)) > 0 && !bytes.Equal(altData, data) {
		return altData, altMime
	}
	text := htmlToText(data)
	if strings.TrimSpace(text) == "" {
		return nil, ""
	}
	return []byte(text), "text/plain;charset=utf-8"
}

var (
	htmlBlockTags = map[string]bool{
		"p": true, "div": true, "li": true, "tr": true, "table": true,
		"ul": true, "ol": true, "blockquote": true, "pre": true,
		"h1": true, "h2": true, "h3": true, "h4": true, "h5": true, "h6": true,
	}
	htmlSkipTags     = map[string]bool{"head": true, "script": true, "style": true, "title": true}
	blankLineRunsRe  = regexp.MustCompile(`\n{3,}`)
	trailingSpacesRe = regexp.MustCompile(`[ \t]+\n`)
)

// htmlToText flattens an HTML fragment to readable plain text: block
// elements and <br> become line breaks, list items get a "- " marker and
// table cells are tab separated.
func htmlToText(data []byte) string {
	z := html.NewTokenizer(bytes.NewReader(data))
	var b strings.Builder
	skip := 0
	pre := 0
	cellOpen := false
	pendingSpace := false

	for {
		tt := z.Next()
		switch tt {
		case html.ErrorToken:
			out := trailingSpacesRe.ReplaceAllString(b.String(), "\n")
			out = blankLineRunsRe.ReplaceAllString(out, "\n\n")
			return strings.TrimSpace(out)
		case html.TextToken:
			if skip > 0 {
				continue
			}
			raw := z.Text()
			if pre > 0 {
				b.Write(raw)
				continue
			}
			text := strings.Join(strings.Fields(string(raw)), " ")
			if text == "" {
				pendingSpace = pendingSpace || len(raw) > 0
				continue
			}
			if (pendingSpace || isHTMLSpace(raw[0])) && needsSeparator(&b) {
				b.WriteByte(' ')
			}
			b.WriteString(text)
			pendingSpace = isHTMLSpace(raw[len(raw)-1])
		case html.StartTagToken, html.SelfClosingTagToken:
			name, _ := z.TagName()
			tag := string(name)
			switch {
			case htmlSkipTags[tag]:
				if tt == html.StartTagToken {
					skip++
				}
			case tag == "br":
				b.WriteByte('\n')
			case tag == "pre":
				pre++
				b.WriteByte('\n')
			case tag == "li":
				b.WriteString("\n- ")
			case tag == "tr":
				b.WriteByte('\n')
				cellOpen = false
			case tag == "td" || tag == "th":
				if cellOpen {
					b.WriteByte('\t')
				}
				cellOpen = true
			case htmlBlockTags[tag]:
				b.WriteByte('\n')
			}
		case html.EndTagToken:
			name, _ := z.TagName()
			tag := string(name)
			switch {
			case htmlSkipTags[tag]:
				skip = max(skip-1, 0)
			case tag == "pre":
				pre = max(pre-1, 0)
				b.WriteByte('\n')
			case tag == "li" || tag == "tr":
				// The next item's start tag already breaks the line.
			case tag == "p" || tag == "blockquote" || (len(tag) == 2 && tag[0] == 'h' && tag[1] >= '1' && tag[1] <= '6'):
				b.WriteString("\n\n")
			case htmlBlockTags[tag]:
				b.WriteByte('\n')
			}
		}
	}
}

func isHTMLSpace(c byte) bool {
	return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f'
}

func needsSeparator(b *strings.Builder) bool {
	s := b.String()
	return s != "" && !isHTMLSpace(s[len(s)-1])
}
