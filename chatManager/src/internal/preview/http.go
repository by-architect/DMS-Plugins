// Package preview reads a small public web page preview for a visible link.
package preview

import (
	"context"
	"errors"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"strings"
	"syscall"
	"time"
)

var errUnavailable = errors.New("link preview unavailable")

// Global unicast also covers shared, documentation and special-use ranges.
var reserved = []netip.Prefix{
	netip.MustParsePrefix("0.0.0.0/8"),
	netip.MustParsePrefix("100.64.0.0/10"),
	netip.MustParsePrefix("168.63.129.16/32"), // Azure platform services
	netip.MustParsePrefix("192.0.0.0/24"),
	netip.MustParsePrefix("192.0.2.0/24"),
	netip.MustParsePrefix("192.88.99.0/24"),
	netip.MustParsePrefix("198.18.0.0/15"),
	netip.MustParsePrefix("198.51.100.0/24"),
	netip.MustParsePrefix("203.0.113.0/24"),
	netip.MustParsePrefix("240.0.0.0/4"),
	netip.MustParsePrefix("2001::/23"),
	netip.MustParsePrefix("2001:db8::/32"),
	netip.MustParsePrefix("2002::/16"),
	netip.MustParsePrefix("3fff::/20"),
}

func public(ip netip.Addr) bool {
	ip = ip.Unmap()
	if !ip.IsGlobalUnicast() || ip.IsPrivate() || ip.Zone() != "" {
		return false
	}
	// Only globally assigned IPv6 space. This excludes NAT64 translation.
	if ip.Is6() && ip.As16()[0]>>5 != 1 {
		return false
	}
	for _, block := range reserved {
		if block.Contains(ip) {
			return false
		}
	}
	return true
}

func allowed(u *url.URL) bool {
	if u == nil || u.User != nil || len(u.String()) > 4096 {
		return false
	}
	if !(u.Scheme == "http" && (u.Port() == "" || u.Port() == "80") ||
		u.Scheme == "https" && (u.Port() == "" || u.Port() == "443")) {
		return false
	}
	host := strings.TrimSuffix(strings.ToLower(u.Hostname()), ".")
	if ip, err := netip.ParseAddr(host); err == nil {
		return public(ip)
	}
	return strings.Contains(host, ".") && !strings.HasSuffix(host, ".local") &&
		!strings.HasSuffix(host, ".localhost") && !strings.HasSuffix(host, ".internal") &&
		!strings.HasSuffix(host, ".onion") && host != "home.arpa" && !strings.HasSuffix(host, ".home.arpa")
}

// Check the actual socket destination after DNS, for every connection,
// including redirects and thumbnails. No proxy, cookies or referring page.
func checkAddress(_, address string, _ syscall.RawConn) error {
	addr, err := netip.ParseAddrPort(address)
	if err != nil || !public(addr.Addr()) {
		return errUnavailable
	}
	return nil
}

var client = &http.Client{
	Transport: &http.Transport{
		DialContext:            (&net.Dialer{Timeout: 3 * time.Second, Control: checkAddress}).DialContext,
		MaxResponseHeaderBytes: 64 << 10,
		IdleConnTimeout:        15 * time.Second,
	},
	CheckRedirect: func(req *http.Request, via []*http.Request) error {
		req.Header.Del("Referer")
		if len(via) > 3 || !allowed(req.URL) || (via[len(via)-1].URL.Scheme == "https" && req.URL.Scheme != "https") {
			return errUnavailable
		}
		return nil
	},
}

func get(ctx context.Context, c *http.Client, u *url.URL) (*http.Response, error) {
	if !allowed(u) {
		return nil, errUnavailable
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.String(), nil)
	if err != nil {
		return nil, errUnavailable
	}
	resp, err := c.Do(req)
	if err != nil {
		// HTTP errors may contain the full URL and its private query string.
		return nil, errUnavailable
	}
	if resp.StatusCode != http.StatusOK {
		resp.Body.Close()
		return nil, errUnavailable
	}
	return resp, nil
}
