package main

import (
	"net"
	"net/http/httptest"
	"testing"
)

func TestMeshBoundary(t *testing.T) {
	for h, ok := range map[string]bool{"100.63.255.255": false, "100.64.0.1": true, "100.127.255.254": true, "100.128.0.1": false, "100.20.0.1": false, "8.8.8.8": false, "10.0.0.1": false, "::1": false} {
		if meshIP(net.ParseIP(h)) != ok {
			t.Error(h)
		}
	}
	if tunnel(net.Interface{Name: "en0"}) || !tunnel(net.Interface{Name: "Tailscale"}) || !tunnel(net.Interface{Name: "utun3"}) {
		t.Fatal("unexpected tunnel classification")
	}
	r := httptest.NewRequest("GET", "/v1/quota", nil)
	for _, h := range []string{"100.84.0.8", "8.8.8.8"} {
		if allowedPeer(net.ParseIP(h), r) {
			t.Fatal("outside tunnel", h)
		}
	}
}
