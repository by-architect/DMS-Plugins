package preview

import (
	"bytes"
	"context"
	"encoding/base64"
	"image"
	_ "image/gif"
	"image/jpeg"
	_ "image/png"
	"io"
	"mime"
	"net/http"
	"net/url"
	"strings"
	"time"

	"golang.org/x/image/draw"
	_ "golang.org/x/image/webp"
	"golang.org/x/net/html"
)

// The shell gets only plain text and a reduced JPEG. A page cannot choose
// the card's click target or make the shell load arbitrary image sources.
type Card struct {
	Title       string `json:"title,omitempty"`
	Description string `json:"description,omitempty"`
	Image       string `json:"image,omitempty"`
}

// Fetch returns nil for an unavailable preview. An ordinary page with no
// metadata should leave the link usable without filling the shell's log.
func Fetch(ctx context.Context, raw string) *Card {
	ctx, cancel := context.WithTimeout(ctx, 7*time.Second)
	defer cancel()
	card, err := fetch(ctx, client, raw)
	if err != nil {
		return nil
	}
	return &card
}

func fetch(ctx context.Context, c *http.Client, raw string) (Card, error) {
	u, err := url.Parse(raw)
	if err != nil {
		return Card{}, errUnavailable
	}
	resp, err := get(ctx, c, u)
	if err != nil {
		return Card{}, err
	}
	defer resp.Body.Close()
	var card Card
	kind, _, _ := mime.ParseMediaType(resp.Header.Get("Content-Type"))
	switch {
	case kind == "text/html" || kind == "application/xhtml+xml":
		var src string
		card, src = metadata(io.LimitReader(resp.Body, 256<<10))
		if src != "" {
			base := resp.Request.URL
			if img, err := base.Parse(src); err == nil && (base.Scheme != "https" || img.Scheme == "https") {
				if r, err := get(ctx, c, img); err == nil {
					defer r.Body.Close()
					card.Image = thumbnail(r.Body)
				}
			}
		}
	case strings.HasPrefix(kind, "image/"):
		card.Image = thumbnail(resp.Body)
	}
	if card == (Card{}) {
		return Card{}, errUnavailable
	}
	return card, nil
}

// Read only the head. Open Graph wins over Twitter cards and HTML defaults.
func metadata(r io.Reader) (Card, string) {
	z := html.NewTokenizer(r)
	values := make(map[string]string)
	for {
		kind := z.Next()
		if kind == html.ErrorToken {
			break
		}
		if kind != html.StartTagToken && kind != html.SelfClosingTagToken && kind != html.EndTagToken {
			continue
		}
		t := z.Token()
		if t.Data == "body" || (t.Data == "head" && kind == html.EndTagToken) {
			break
		}
		if kind == html.EndTagToken {
			continue
		}
		switch t.Data {
		case "title":
			if z.Next() == html.TextToken {
				values["title"] = string(z.Text())
			}
		case "meta":
			var key, value string
			for _, a := range t.Attr {
				switch a.Key {
				case "property", "name":
					key = strings.ToLower(a.Val)
				case "content":
					value = strings.TrimSpace(a.Val)
				}
			}
			if key != "" && values[key] == "" {
				values[key] = value
			}
		}
	}
	first := func(keys ...string) string {
		for _, k := range keys {
			if v := values[k]; v != "" {
				return v
			}
		}
		return ""
	}
	return Card{
		Title:       compact(first("og:title", "twitter:title", "title"), 160),
		Description: compact(first("og:description", "twitter:description", "description"), 320),
	}, first("og:image:secure_url", "og:image", "twitter:image", "twitter:image:src")
}

func compact(s string, limit int) string {
	text := []rune(strings.Join(strings.Fields(s), " "))
	if len(text) > limit {
		return string(text[:limit-1]) + "…"
	}
	return string(text)
}

func thumbnail(r io.Reader) string {
	const maxBytes = 2 << 20
	data, err := io.ReadAll(io.LimitReader(r, maxBytes+1))
	if err != nil || len(data) > maxBytes {
		return ""
	}
	cfg, _, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil || cfg.Width < 1 || cfg.Height < 1 || cfg.Width > 8192 || cfg.Height > 8192 || cfg.Width*cfg.Height > 6_000_000 {
		return ""
	}
	img, _, err := image.Decode(bytes.NewReader(data))
	if err != nil {
		return ""
	}
	const size = 192
	long := max(cfg.Width, cfg.Height)
	if long > size {
		small := image.NewRGBA(image.Rect(0, 0, max(1, cfg.Width*size/long), max(1, cfg.Height*size/long)))
		draw.ApproxBiLinear.Scale(small, small.Bounds(), img, img.Bounds(), draw.Src, nil)
		img = small
	}
	var b bytes.Buffer
	if jpeg.Encode(&b, img, nil) != nil {
		return ""
	}
	return "data:image/jpeg;base64," + base64.StdEncoding.EncodeToString(b.Bytes())
}
