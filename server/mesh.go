package main

import (
	"net"
	"net/http"
	"strings"
)

// Only offer shared-space IPv4 assigned to a tunnel, never a carrier's WAN
// address. Both endpoints of an incoming overlay request must be in that range.
func meshIP(ip net.IP) bool {
	v := ip.To4()
	return v != nil && v[0] == 100 && v[1] >= 64 && v[1] <= 127
}
func tunnel(dev net.Interface) bool {
	n := strings.ToLower(dev.Name)
	return dev.Flags&net.FlagPointToPoint != 0 || strings.Contains(n, "tailscale") || strings.HasPrefix(n, "utun") || strings.HasPrefix(n, "tun")
}
func meshHost(ip net.IP) bool {
	if !meshIP(ip) {
		return false
	}
	for _, h := range hosts() {
		if ip.Equal(net.ParseIP(h)) {
			return true
		}
	}
	return false
}
func allowedPeer(ip net.IP, r *http.Request) bool {
	if ip.IsPrivate() || ip.IsLoopback() {
		return true
	}
	if !meshIP(ip) {
		return false
	}
	dst, ok := r.Context().Value(http.LocalAddrContextKey).(*net.TCPAddr)
	return ok && meshHost(dst.IP)
}
