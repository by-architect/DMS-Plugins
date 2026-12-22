package preview

import (
	"bytes"
	"context"
	"encoding/base64"
	"image"
	"image/jpeg"
	"image/png"
	"io"
	"net/http"
	"net/url"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

func TestOnlyPublicWebDestinations(t *testing.T) {
	for _, raw := range []string{
		"file:///tmp/page", "ftp://example.com/file", "http://server", "https://user@site.example",
		"http://localhost/", "http://printer.local/", "http://test.localhost./", "https://example.net:8443",
		"http://home.arpa", "http://router.home.arpa", "http://hidden.onion", "http://192.0.2.3",
		"http://127.0.0.1", "https://[::1]/", "https://[::ffff:10.0.0.1]/",
		"http://100.64.0.1", "http://169.254.169.254", "http://192.168.1.1", "http://168.63.129.16",
		"https://[fd00::1]/", "http://[64:ff9b::7f00:1]", "http://[2002:7f00:1::]/",
	} {
		u, err := url.Parse(raw)
		require.NoError(t, err)
		require.False(t, allowed(u), raw)
	}
	for _, addr := range []string{"127.0.0.1:443", "[::ffff:192.168.1.1]:80", "172.16.0.1:80", "[fe80::1]:443", "192.0.2.1:80"} {
		require.Error(t, checkAddress("tcp", addr, nil), addr)
	}
	require.NoError(t, checkAddress("tcp", "93.184.216.34:443", nil))
	require.NoError(t, checkAddress("tcp", "[2606:4700:4700::1111]:443", nil))
}

type transport func(*http.Request) *http.Response

func (f transport) RoundTrip(req *http.Request) (*http.Response, error) {
	r := f(req)
	r.Request = req
	return r, nil
}

func reply(kind, body string) *http.Response {
	return &http.Response{StatusCode: 200, Header: http.Header{"Content-Type": {kind}}, Body: io.NopCloser(strings.NewReader(body))}
}

func TestPreviewResolvesThumbnailAndBoundsTheResult(t *testing.T) {
	var buf bytes.Buffer
	require.NoError(t, png.Encode(&buf, image.NewRGBA(image.Rect(0, 0, 480, 320))))
	var calls []string
	c := &http.Client{CheckRedirect: client.CheckRedirect, Transport: transport(func(r *http.Request) *http.Response {
		calls = append(calls, r.URL.String())
		require.Empty(t, r.Header.Get("Referer"))
		require.Empty(t, r.Header.Get("Cookie"))
		switch r.URL.Path {
		case "/start":
			return &http.Response{StatusCode: 302, Header: http.Header{"Location": {"/blog/post"}}, Body: http.NoBody}
		case "/blog/post":
			return reply("text/html; charset=utf-8", `<title>Fallback</title><meta name="twitter:title" content="Tweet">
                <meta content="News &amp;   views" property="og:title">
                <meta name="description" content="Today's news">
                <meta property="og:image" content="cover.png"><body><meta property="og:title" content="ignored">`)
		default:
			return reply("image/png", buf.String())
		}
	})}
	card, err := fetch(context.Background(), c, "https://site.example/start")
	require.NoError(t, err)
	require.Equal(t, []string{"https://site.example/start", "https://site.example/blog/post", "https://site.example/blog/cover.png"}, calls)
	require.Equal(t, "News & views", card.Title)
	require.Equal(t, "Today's news", card.Description)
	data, err := base64.StdEncoding.DecodeString(strings.TrimPrefix(card.Image, "data:image/jpeg;base64,"))
	require.NoError(t, err)
	size, err := jpeg.DecodeConfig(bytes.NewReader(data))
	require.NoError(t, err)
	require.Equal(t, 192, size.Width)
	require.Equal(t, 128, size.Height)
}

func TestRedirectsAndImagesHaveTheSameRestrictions(t *testing.T) {
	c := &http.Client{CheckRedirect: client.CheckRedirect, Transport: transport(func(r *http.Request) *http.Response {
		require.Equal(t, "site.example", r.URL.Host)
		if r.URL.Path == "/page" {
			return reply("text/html", `<title>A &amp; B</title><meta property="og:image" content="https://10.1.2.3/pic">`)
		}
		return &http.Response{StatusCode: 302, Header: http.Header{"Location": {"https://127.0.0.1/"}}, Body: http.NoBody}
	})}
	_, err := fetch(context.Background(), c, "https://site.example/?secret=private")
	require.ErrorIs(t, err, errUnavailable)
	require.NotContains(t, err.Error(), "private")
	card, err := fetch(context.Background(), c, "https://site.example/page")
	require.NoError(t, err)
	require.Equal(t, Card{Title: "A & B"}, card)
}

func TestMissingAndOversizedContent(t *testing.T) {
	c := &http.Client{Transport: transport(func(r *http.Request) *http.Response {
		return reply("text/html", strings.Repeat(" ", 256<<10)+"<title>too late</title>")
	})}
	_, err := fetch(context.Background(), c, "https://site.example/")
	require.ErrorIs(t, err, errUnavailable)
	require.Empty(t, thumbnail(strings.NewReader("<svg/>")))
	require.Empty(t, thumbnail(strings.NewReader(strings.Repeat("x", 3<<20))))
	require.Equal(t, "你好…", compact("你好世界", 3))
}

func TestNoHTTPSDowngradeOrRedirectLoop(t *testing.T) {
	for _, target := range []string{"http://site.example/", "https://site.example/loop"} {
		calls := 0
		c := &http.Client{CheckRedirect: client.CheckRedirect, Transport: transport(func(r *http.Request) *http.Response {
			calls++
			require.Equal(t, "https", r.URL.Scheme)
			require.LessOrEqual(t, calls, 4)
			return &http.Response{StatusCode: 302, Header: http.Header{"Location": {target}}, Body: http.NoBody}
		})}
		_, err := fetch(context.Background(), c, "https://site.example/start")
		require.ErrorIs(t, err, errUnavailable)
	}
}
