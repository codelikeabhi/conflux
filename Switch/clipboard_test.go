package main

import (
	"context"
	"crypto/tls"
	"encoding/binary"
	"fmt"
	"net"
	"os"
	"strings"
	"testing"
	"time"
)

type clipFixture struct {
	text string
	done chan string
}

func (d *clipFixture) read(context.Context) ([]byte, error) { return []byte(d.text), nil }
func (d *clipFixture) write(_ context.Context, b []byte) error {
	d.text = string(b)
	if d.done != nil {
		d.done <- d.text
	}
	return nil
}

func TestClipBaselineAndEcho(t *testing.T) {
	ctx := context.Background()
	d := &clipFixture{text: "existing"}
	s := clipState{board: d}
	for _, baseline := range []bool{true, false} {
		if b, err := s.sample(ctx, baseline); err != nil || b != "" {
			t.Fatal("initial data leaked")
		}
	}
	d.text = "new\nλ"
	if b, err := s.sample(ctx, false); err != nil || b != "TEXT\x00\x00\x00\x00new\nλ" {
		t.Fatal("missing update")
	}
	if err := s.apply(ctx, []byte("TEXT\x00\x00\x00\x01received")); err != nil {
		t.Fatal(err)
	}
	if b, err := s.sample(ctx, false); err != nil || b != "" {
		t.Fatal("echo")
	}
	d.text = "another"
	if b, err := s.sample(ctx, false); err != nil || b != "TEXT\x00\x00\x00\x01another" {
		t.Fatal("revision lost")
	}
}

func TestClipRejectsMalformedOrReplayedFrames(t *testing.T) {
	d := &clipFixture{text: "original"}
	s := clipState{board: d}
	prefix := "TEXT\x00\x00\x00\x01"
	for _, raw := range []string{"", "KBRD\x01", "TEXT\x00\x00\x00\x00old", "TEXT\x00\x00\x00\x02future", prefix, prefix + "x\x00z", prefix + "\xff", prefix + strings.Repeat("x", maxText+1)} {
		if s.apply(context.Background(), []byte(raw)) == nil || d.text != "original" {
			t.Fatal("invalid frame accepted")
		}
	}
	if s.apply(context.Background(), []byte(prefix+strings.Repeat("x", maxText))) != nil {
		t.Fatal("limit")
	}
	if s.apply(context.Background(), []byte(prefix+"replay")) == nil {
		t.Fatal("replay")
	}
	if _, err := boundedFrame(strings.NewReader(string(binary.BigEndian.AppendUint32(nil, maxText+9))), maxText+8, errClip); err != errClip {
		t.Fatal("frame size")
	}
}

// Run with ClipboardTests over authenticated loopback. Uses no real clipboard.
func TestSwiftClipboard(t *testing.T) {
	pin := os.Getenv("CONFLUX_TEST_MAC_PIN")
	if pin == "" {
		t.Skip("run from ClipboardTests")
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
	d := &clipFixture{text: "old Linux", done: make(chan string, 2)}
	changes := make(chan struct{}, 1)
	ctx, cancel := context.WithTimeout(context.Background(), 9*time.Second)
	defer cancel()
	err = clipSession(ctx, c, d, changes, func() {
		d.text = "Arch → Mac\nनमस्ते"
		changes <- struct{}{}
	})
	if ctx.Err() != nil {
		t.Fatal(err)
	}
	close(d.done)
	if got := <-d.done; got != "Mac → Arch\n🍊" {
		t.Fatal("unexpected first update")
	}
	if _, ok := <-d.done; ok {
		t.Fatal("unexpected extra update")
	}
}
