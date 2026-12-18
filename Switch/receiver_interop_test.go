package main

import (
	"context"
	"crypto/tls"
	"fmt"
	"io"
	"net"
	"os"
	"slices"
	"testing"
	"time"
)

// Test peer invoked over pipes by LinkedTests on a Mac, never a real HID device.
func TestSwiftSender(t *testing.T) {
	pin := os.Getenv("CONFLUX_TEST_MAC_PIN")
	if pin == "" {
		t.Skip("run from LinkedTests")
	}
	identity, fingerprint, err := newIdentity()
	if err != nil {
		t.Fatal(err)
	}
	config, err := pinnedTLS(pin, identity)
	if err != nil {
		t.Fatal(err)
	}
	fmt.Print(fingerprint)
	var port uint16
	if _, err := fmt.Fscan(os.Stdin, &port); err != nil {
		t.Fatal(err)
	}
	c, err := tls.DialWithDialer(&net.Dialer{Timeout: 4 * time.Second}, "tcp", fmt.Sprintf("127.0.0.1:%d", port), config)
	if err != nil {
		t.Fatal(err)
	}
	d := new(pointerRecorder)
	time.AfterFunc(time.Second, func() { d.connected.Store(true) })
	ctx, cancel := context.WithTimeout(context.Background(), 7*time.Second)
	defer cancel()
	err = pointerSession(ctx, c, d)
	if err != io.EOF && err != io.ErrUnexpectedEOF {
		t.Fatal(err)
	}
	if !slices.Equal(d.events, []string{"move -25 16", "button 1 true", "scroll 0 -120", "button 1 false"}) {
		t.Fatal(d.events)
	}
}
