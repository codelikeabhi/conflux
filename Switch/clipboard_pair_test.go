package main

import (
	"context"
	"crypto/x509"
	"fmt"
	"os"
	"strings"
	"testing"
)

func TestPairComparison(t *testing.T) {
	if grouped(comparison("AAA", "BBB")) != "9307 2916 19B2 8595 7578 CA29" || comparison("AAA", "BBB") == comparison("BBB", "AAA") {
		t.Fatal("comparison must match the Mac and bind both roles")
	}
	for _, host := range []string{"", "bad host", "host:24", "user@host", "abc/path", "-option", "abc..local", "abc-.local", strings.Repeat("x", 64) + ".local", "."} {
		if validHost(host) {
			t.Fatalf("invalid host %q", host)
		}
	}
	for _, host := range []string{"192.168.1.3", "mac.local", "::1"} {
		if !validHost(host) {
			t.Fatalf("invalid rejection %q", host)
		}
	}
	id, pin, err := newIdentity()
	if err != nil {
		t.Fatal(err)
	}
	key, err := x509.MarshalPKCS8PrivateKey(id.PrivateKey)
	if err != nil {
		t.Fatal(err)
	}
	p := clipPair{"mac.local", pin, id.Certificate[0], key}
	if _, err := p.config(); err != nil {
		t.Fatal(err)
	}
	p.PrivateKey = nil
	if _, err := p.config(); err == nil {
		t.Fatal("missing key accepted")
	}
}

// Driven by ClipboardTests with an ephemeral Mac identity and loopback port.
func TestSwiftPairing(t *testing.T) {
	port := os.Getenv("CONFLUX_TEST_PAIR_PORT")
	if port == "" {
		t.Skip("requires the Swift fixture")
	}
	frames := persistentFrames
	if os.Getenv("CONFLUX_TEST_TEMPORARY") == "1" {
		frames = temporaryFrames
	}
	p, err := joinPair(context.Background(), "127.0.0.1", port, frames, func(code string) bool {
		fmt.Println(strings.ReplaceAll(code, " ", ""))
		var decision string
		_, e := fmt.Scanln(&decision)
		return e == nil && decision == "yes"
	})
	if os.Getenv("CONFLUX_TEST_REJECT") != "" {
		if err == nil || len(p.PrivateKey) != 0 {
			t.Fatal("canceled pair saved")
		}
		return
	}
	if err != nil {
		t.Fatal(err)
	}
	if p.Pin != os.Getenv("CONFLUX_TEST_MAC_PIN") {
		t.Fatal("wrong Mac")
	}
	if _, err = p.config(); err != nil {
		t.Fatal(err)
	}
}
