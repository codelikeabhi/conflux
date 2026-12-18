package main

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"net"
	"testing"
	"time"
)

func TestPointerHostRequiresOptIn(t *testing.T) {
	var s pointerHostState
	if _, err := s.encode(pointerEvent{kind: "enter"}); err == nil {
		t.Fatal("entered without keyboard")
	}
	s.connected = true
	for _, e := range []pointerEvent{{kind: "move"}, {kind: "scroll"}, {kind: "down", button: 2}, {kind: "up", button: 2}, {kind: "leave"}} {
		if body, err := s.encode(e); err != nil || body != "" {
			t.Fatal("event before consent", e)
		}
	}
	for _, tc := range []struct {
		event pointerEvent
		want  string
	}{
		{pointerEvent{kind: "enter"}, enterPointer},
		{pointerEvent{kind: "move", x: -40000, y: 50000}, "DMRM\x80\x00\x7f\xff"},
		{pointerEvent{kind: "scroll", x: 120, y: -120}, "DMWM\x00\x78\xff\x88"},
		{pointerEvent{kind: "down", button: 5}, "DMDN\x05"},
		{pointerEvent{kind: "up", button: 5}, "DMUP\x05"},
		{pointerEvent{kind: "leave"}, "COUT"},
		{pointerEvent{kind: "move", x: 5}, ""},
	} {
		if got, err := s.encode(tc.event); err != nil || got != tc.want {
			t.Errorf("%v = %q %v", tc.event, got, err)
		}
	}
	for _, bad := range []pointerEvent{{kind: "down", button: 6}, {kind: "up"}, {kind: "DKDN"}, {kind: "TEXT"}} {
		if _, err := s.encode(bad); !errors.Is(err, errPointerFrame) {
			t.Fatalf("accepted %v", bad)
		}
	}
}

type loopbackPointerConn struct{ net.Conn }

func (c loopbackPointerConn) RemoteAddr() net.Addr {
	return &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 24800}
}

type pointerPipe struct{ net.Conn }

func (l pointerPipe) Accept() (net.Conn, error) { return l.Conn, nil }
func (l pointerPipe) Close() error              { return nil }
func (l pointerPipe) Addr() net.Addr            { return l.LocalAddr() }

func TestPointerHostMutualTLSAndKeyboardGate(t *testing.T) {
	for _, badPin := range []bool{false, true} {
		t.Run(map[bool]string{true: "wrong client", false: "paired"}[badPin], func(t *testing.T) {
			ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			server, pin, err := newPointerHostIdentity()
			if err != nil {
				t.Fatal(err)
			}
			cert, err := x509.ParseCertificate(server.Certificate[0])
			if err != nil || len(cert.ExtKeyUsage) != 1 || cert.ExtKeyUsage[0] != x509.ExtKeyUsageServerAuth {
				t.Fatal("wrong host certificate usage")
			}
			identity, clientPin, err := newIdentity()
			if err != nil {
				t.Fatal(err)
			}
			if badPin {
				clientPin = pin
			}
			cfg, err := pinnedTLS(pin, identity)
			if err != nil {
				t.Fatal(err)
			}
			host, receiver := net.Pipe()
			defer receiver.Close()
			defer host.Close()
			limit, _ := ctx.Deadline()
			host.SetDeadline(limit)
			receiver.SetDeadline(limit)
			input := make(chan pointerEvent, 4)
			statuses := make(chan bool, 4)
			done := make(chan error, 1)
			go func() {
				done <- servePointer(ctx, pointerPipe{loopbackPointerConn{host}}, clientPin, server, input, func(on bool) { statuses <- on })
			}()
			peer := tls.Client(receiver, cfg)
			if err := peer.HandshakeContext(ctx); err != nil {
				t.Fatal(err)
			}
			err = pointerHandshake(peer)
			if badPin {
				if err == nil {
					t.Fatal("wrong receiver identity admitted")
				}
				select {
				case err := <-done:
					if err == nil {
						t.Fatal("host did not reject mismatch")
					}
				case <-ctx.Done():
					t.Fatal(ctx.Err())
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			keyboard := func(attached bool) {
				t.Helper()
				msg := "KBRD\x00"
				if attached {
					msg = "KBRD\x01"
				}
				if err := writeFrame(peer, msg); err != nil {
					t.Fatal(err)
				}
			}
			expect := func(text string) {
				t.Helper()
				b, err := readFrame(peer)
				if err != nil || string(b) != text {
					t.Fatalf("want %q got %q %v", text, b, err)
				}
			}
			state := func(attached bool) {
				t.Helper()
				select {
				case got := <-statuses:
					if got != attached {
						t.Fatal("keyboard status mismatch")
					}
				case <-ctx.Done():
					t.Fatal(ctx.Err())
				}
			}
			keyboard(true)
			state(true)
			input <- pointerEvent{kind: "enter"}
			input <- pointerEvent{kind: "down", button: 1}
			expect(enterPointer)
			expect("DMDN\x01")
			keyboard(false)
			expect("COUT")
			state(false)
			keyboard(true)
			state(true)
			input <- pointerEvent{kind: "move", x: 30}
			input <- pointerEvent{kind: "enter"}
			expect("CINN\x03\xc0\x02\x1c\x00\x00\x00\x02\x00\x00")
			close(input)
			if _, err := readFrame(peer); err == nil {
				t.Fatal("stream did not stop")
			}
			select {
			case err := <-done:
				if err != nil {
					t.Fatal(err)
				}
			case <-ctx.Done():
				t.Fatal(ctx.Err())
			}
		})
	}
}

func TestPointerHostRejectsNonLocalPeerBeforeTLS(t *testing.T) {
	// net.Pipe reports a non-TCP address. Only a local TCP peer may advance
	// to the authenticated handshake.
	server, _, err := newPointerHostIdentity()
	if err != nil {
		t.Fatal(err)
	}
	_, pin, err := newIdentity()
	if err != nil {
		t.Fatal(err)
	}
	host, peer := net.Pipe()
	defer peer.Close()
	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	err = servePointer(ctx, pointerPipe{host}, pin, server, nil, nil)
	if err == nil || err.Error() != "pointer receiver must be on the local network" {
		t.Fatal("non-local connection reached TLS", err)
	}
}

type testPointerPad struct{ opened bool }

func (pad *testPointerPad) sharePointer(ctx context.Context, events chan<- pointerEvent) error {
	pad.opened = true
	return nil
}

func TestPointerTripDisplayOptIn(t *testing.T) {
	for _, tc := range []struct {
		name    string
		signals []bool
		fail    string
		expect  string
		opens   bool
	}{
		{"stale", []bool{true}, "", "", false},
		{"arrival", []bool{false, true}, "", "other home ", true},
		{"departure refused", []bool{false, true}, "other", "other ", false},
		{"return refused", []bool{false, true}, "home", "other home ", true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx, cancel := context.WithTimeout(context.Background(), time.Second)
			defer cancel()
			var calls string
			source := new(testPointerPad)
			err := runPointerTrip(ctx, source, func(cmd string) error {
				calls += cmd + " "
				if cmd == tc.fail {
					return errors.New("unconfirmed")
				}
				return nil
			}, func(ctx context.Context, _ <-chan pointerEvent, report func(bool)) error {
				for _, value := range tc.signals {
					report(value)
				}
				if len(tc.signals) > 1 {
					<-ctx.Done()
				}
				return nil
			})
			if calls != tc.expect || source.opened != tc.opens || (err != nil) != (tc.fail != "") {
				t.Fatal(calls, source.opened, err)
			}
		})
	}
}
