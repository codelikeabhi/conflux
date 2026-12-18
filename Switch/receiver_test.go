package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"testing/iotest"
	"time"
)

func TestPointerFrameBoundaries(t *testing.T) {
	// A stream can fragment each byte or concatenate multiple frames.
	wire := "\x00\x00\x00\x04CALV\x00\x00\x04\x00" + strings.Repeat("x", 1024)
	r := iotest.OneByteReader(strings.NewReader(wire))
	for _, want := range []string{"CALV", strings.Repeat("x", 1024)} {
		got, err := readFrame(r)
		if err != nil || string(got) != want {
			t.Fatalf("readFrame returned %d bytes, %v", len(got), err)
		}
	}
	for _, n := range []uint32{0, 1, 3, 1025, 0xffffffff} {
		_, err := readFrame(bytes.NewReader(binary.BigEndian.AppendUint32(nil, n)))
		if !errors.Is(err, errPointerFrame) {
			t.Errorf("length %d: %v", n, err)
		}
	}
	for _, partial := range []string{"\x00\x00", "\x00\x00\x00\x04CAL"} {
		if _, err := readFrame(strings.NewReader(partial)); !errors.Is(err, io.ErrUnexpectedEOF) {
			t.Errorf("incomplete frame: %v", err)
		}
	}
}

type shortPointerWriter struct{ net.Conn }

func (shortPointerWriter) Write(packet []byte) (int, error) { return len(packet) - 1, nil }

func TestPointerRejectsShortWrite(t *testing.T) {
	client, server := net.Pipe()
	defer client.Close()
	defer server.Close()
	if err := writeFrame(shortPointerWriter{client}, "CALV"); !errors.Is(err, io.ErrShortWrite) {
		t.Fatalf("short write: %v", err)
	}
}

type pointerRecorder struct {
	connected atomic.Bool
	events    []string
	failOnce  string
}

func (d *pointerRecorder) keyboardConnected() (bool, error) { return d.connected.Load(), nil }

func (d *pointerRecorder) record(event string) error {
	d.events = append(d.events, event)
	if event == d.failOnce {
		d.failOnce = ""
		return errors.New("test portal failure")
	}
	return nil
}

func (d *pointerRecorder) move(x, y int) error   { return d.record(fmt.Sprintf("move %d %d", x, y)) }
func (d *pointerRecorder) scroll(x, y int) error { return d.record(fmt.Sprintf("scroll %d %d", x, y)) }
func (d *pointerRecorder) button(id byte, down bool) error {
	return d.record(fmt.Sprintf("button %d %t", id, down))
}

const enterPointer = "CINN\x03\xc0\x02\x1c\x00\x00\x00\x01\x00\x00"

func applyPointer(t *testing.T, p *pointerState, frames ...string) {
	t.Helper()
	for _, frame := range frames {
		if err := p.apply([]byte(frame)); err != nil {
			t.Fatalf("applying %q: %v", frame, err)
		}
	}
}

func TestPointerRequiresKeyboardAndEnter(t *testing.T) {
	device := &pointerRecorder{}
	p := pointerState{pointerDevice: device}
	const move = "DMRM\x80\x00\x7f\xff"
	const scroll = "DMWM\x00\x01\xff\xfe"
	applyPointer(t, &p, enterPointer, move, scroll, "DMDN\x01")
	p.connected = true
	applyPointer(t, &p, move, scroll, "DMDN\x01")
	if p.active || len(device.events) != 0 {
		t.Fatal("events before a connected enter", device.events)
	}
	applyPointer(t, &p, enterPointer, move, scroll)
	if !errors.Is(p.apply([]byte(enterPointer)), errPointerFrame) {
		t.Fatal("accepted a second enter while active")
	}
	applyPointer(t, &p, "COUT", move, scroll, "DMDN\x01")
	if p.active || !slices.Equal(device.events, []string{"move -32768 32767", "scroll 1 -2"}) {
		t.Fatal(device.events)
	}
}

func TestPointerRejectsMalformedAndNonPointerMessages(t *testing.T) {
	device := &pointerRecorder{}
	p := pointerState{pointerDevice: device, connected: true, active: true}
	for _, frame := range []string{
		"", "DM", "COUTx", "CINN", "DMDN", "DMDN\x00", "DMUP\x06", "DMDN\x02x",
		"DMRM\x01", "DMWM12345", "DMMV1234", "DKDN123456", "DKUP123456", "DCLP", "KBRD\x01",
	} {
		if !errors.Is(p.apply([]byte(frame)), errPointerFrame) {
			t.Errorf("accepted %q", frame)
		}
	}
	if !p.active || len(device.events) > 0 {
		t.Fatal("invalid data changed pointer state")
	}
}

func TestPointerButtonCleanupAndRetry(t *testing.T) {
	device := &pointerRecorder{}
	p := pointerState{pointerDevice: device, connected: true}
	applyPointer(t, &p, enterPointer, "DMUP\x02", "DMDN\x01", "DMDN\x01", "DMDN\x05",
		"DMDN\x02", "DMUP\x02", "DMUP\x02")
	device.failOnce = "button 1 false"
	if err := p.apply([]byte("COUT")); err == nil || p.active || !p.held[1] || p.held[5] {
		t.Fatal("cleanup must attempt every button and retain failed releases")
	}
	if err := p.stop(); err != nil || p.held[1] {
		t.Fatal("release retry failed", err)
	}
	applyPointer(t, &p, "COUT")
	want := []string{"button 1 true", "button 5 true", "button 2 true", "button 2 false",
		"button 1 false", "button 5 false", "button 1 false"}
	if !slices.Equal(device.events, want) {
		t.Fatal(device.events)
	}
}

func TestPointerPinnedTLS(t *testing.T) {
	client, local, err := newIdentity()
	if err != nil {
		t.Fatal(err)
	}
	server, pin, err := newIdentity()
	if err != nil {
		t.Fatal(err)
	}
	if pin == local || pin != fmt.Sprintf("%X", sha256.Sum256(server.Certificate[0])) {
		t.Fatal("expected distinct per-session certificate fingerprints")
	}
	for _, bad := range []string{"", pin[:62], pin + "00", pin[:63] + "Z"} {
		if _, err := pinnedTLS(bad, client); err == nil {
			t.Error("accepted malformed pin")
		}
	}
	config, err := pinnedTLS(" "+pin[:8]+":"+strings.ToLower(pin[8:])+"\r\n", client)
	if err != nil {
		t.Fatal(err)
	}
	if config.MinVersion != tls.VersionTLS13 || config.VerifyConnection == nil ||
		len(config.Certificates) != 1 || !bytes.Equal(config.Certificates[0].Certificate[0], client.Certificate[0]) {
		t.Fatal("expected a TLS 1.3 client with peer validation and the local identity")
	}
	peer, err := x509.ParseCertificate(server.Certificate[0])
	if err != nil {
		t.Fatal(err)
	}
	other, err := x509.ParseCertificate(client.Certificate[0])
	if err != nil {
		t.Fatal(err)
	}
	if err := config.VerifyConnection(tls.ConnectionState{PeerCertificates: []*x509.Certificate{peer}}); err != nil {
		t.Fatal(err)
	}
	// A matching certificate elsewhere in the chain cannot replace the leaf.
	for _, chain := range [][]*x509.Certificate{nil, {other}, {other, peer}} {
		if err := config.VerifyConnection(tls.ConnectionState{PeerCertificates: chain}); err == nil {
			t.Fatal("accepted absent or mismatched peer certificate")
		}
	}
}

// Exercise the actual reader loop with no network sockets or OS input access.
func TestPointerSessionDisarmsOnKeyboardLossAndDisconnect(t *testing.T) {
	device := &pointerRecorder{}
	device.connected.Store(true)
	client, mac := net.Pipe()
	defer mac.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	result := make(chan error, 1)
	go func() { result <- pointerSession(ctx, client, device) }()
	send := func(body string) {
		t.Helper()
		if err := writeFrame(mac, body); err != nil {
			t.Fatal(err)
		}
	}
	expect := func(want string) {
		t.Helper()
		if err := mac.SetReadDeadline(time.Now().Add(2 * time.Second)); err != nil {
			t.Fatal(err)
		}
		body, err := readFrame(mac)
		if err != nil || string(body) != want {
			t.Fatalf("got %q, %v, want %q", body, err, want)
		}
	}
	const hello = "Synergy\x00\x01\x00\x06"
	send(hello)
	expect(hello + "\x00\x00\x00\x10ConfluxPointer/1")
	send("QINF")
	expect("DINF\x00\x00\x00\x00\x07\x80\x04\x38\x00\x00\x00\x00\x00\x00")
	send("CIAK")
	send("CROP")
	send("DSOP\x00\x00\x00\x02CLPS\x00\x00\x00\x00")
	expect("KBRD\x01")
	send(enterPointer)
	send("DMDN\x03")
	send("CALV")
	expect("CALV")
	device.connected.Store(false)
	expect("KBRD\x00")
	send(enterPointer)
	send("DMDN\x04")
	send("CALV")
	expect("CALV")
	device.connected.Store(true)
	expect("KBRD\x01")
	send("DMDN\x04")
	send(enterPointer)
	send("DMDN\x02")
	send("CALV")
	expect("CALV")
	mac.Close()
	select {
	case err := <-result:
		if !errors.Is(err, io.EOF) {
			t.Fatalf("disconnect: %v", err)
		}
	case <-ctx.Done():
		t.Fatal("session did not exit")
	}
	want := []string{"button 3 true", "button 3 false", "button 2 true", "button 2 false"}
	if !slices.Equal(device.events, want) {
		t.Fatal(device.events)
	}
}
