package main

import (
	"net"
	"testing"
)

func TestNearbyHints(t *testing.T) {
	_, subnet, _ := net.ParseCIDR("192.168.86.0/24")
	subnet.IP = net.ParseIP("192.168.86.2")
	for _, tc := range []struct {
		kind, frame, host string
		ok                bool
	}{
		{"transfer", "CONFLUX/1 transfer", "192.168.86.3", true},
		{"temporary", "CONFLUX/1 temporary", "192.168.86.3", true},
		{"pair", "CONFLUX/1 temporary", "192.168.86.3", false},
		{"pair", "CONFLUX/1 pair 10.0.0.20", "192.168.86.3", false},
		{"pair", "CONFLUX/1 pair", "192.168.86.2", false},
		{"pair", "CONFLUX/1 pair", "192.168.85.3", false},
		{"pair", "CONFLUX/1 pair", "8.8.8.8", false},
		{"invalid", "", "192.168.86.4", false},
	} {
		if acceptsNearby(tc.kind, tc.frame, net.ParseIP(tc.host), []*net.IPNet{subnet}) != tc.ok {
			t.Fatal(tc)
		}
	}
}

func TestNearbyBroadcastLimits(t *testing.T) {
	for cidr, want := range map[string]string{"172.22.0.33/16": "172.22.255.255", "10.0.1.10/25": "10.0.1.127", "10.0.0.7/8": "<nil>", "192.168.1.4/32": "<nil>", "203.0.113.4/24": "<nil>"} {
		ip, network, _ := net.ParseCIDR(cidr)
		network.IP = ip
		if got := nearbyBroadcast(network).String(); got != want {
			t.Fatal(cidr, got)
		}
	}
}
