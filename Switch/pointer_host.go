package main

import (
	"context"
	"crypto/tls"
	"encoding/binary"
	"errors"
	"net"
	"time"
)

// A visible local pointer window owns this stream. Only that window can
// provide motion/button events. A keyboard state alone cannot start sharing.
type pointerEvent struct {
	kind   string
	x, y   int
	button byte
}

func newPointerHostIdentity() (tls.Certificate, string, error) {
	return makeHostIdentity(24 * time.Hour)
}

// Serve one explicitly paired receiver and close the listener immediately
// after accepting it. This is independent of any clipboard pairing.
func servePointer(ctx context.Context, listener net.Listener, pin string, identity tls.Certificate, events <-chan pointerEvent, status func(bool)) error {
	defer listener.Close()
	if ctx.Err() != nil {
		return ctx.Err()
	}
	cfg, err := pinnedTLS(pin, identity)
	if err != nil {
		return err
	}
	server := &tls.Config{MinVersion: tls.VersionTLS13, Certificates: []tls.Certificate{identity},
		ClientAuth: tls.RequireAnyClientCert, VerifyConnection: cfg.VerifyConnection, SessionTicketsDisabled: true}
	setup, cancel := context.WithTimeout(ctx, 2*time.Minute)
	defer cancel()
	stop := context.AfterFunc(setup, func() { listener.Close() })
	raw, err := listener.Accept()
	stop()
	if err != nil {
		return err
	}
	listener.Close()
	defer raw.Close()
	if !localPeer(raw.RemoteAddr()) {
		return errors.New("pointer receiver must be on the local network")
	}
	conn := tls.Server(raw, server)
	hs, finish := context.WithTimeout(setup, 8*time.Second)
	defer finish()
	if err := conn.HandshakeContext(hs); err != nil {
		return err
	}
	return pointerHostSession(ctx, conn, events, status)
}

func pointerHostHandshake(conn net.Conn) error {
	if err := conn.SetReadDeadline(time.Now().Add(6 * time.Second)); err != nil {
		return err
	}
	for _, step := range pointerExchange {
		if err := writeFrame(conn, step[0]); err != nil {
			return err
		}
		if step[1] != "" {
			b, err := readFrame(conn)
			if err != nil {
				return err
			}
			if string(b) != step[1] {
				return errPointerFrame
			}
		}
	}
	return nil
}

type pointerHostState struct {
	connected, active bool
	sequence          uint32
}

func (s *pointerHostState) encode(e pointerEvent) (string, error) {
	switch e.kind {
	case "enter":
		if !s.connected || s.active {
			return "", errors.New("receiver keyboard not ready or sharing already active")
		}
		s.active = true
		s.sequence++
		body := binary.BigEndian.AppendUint32([]byte("CINN\x03\xc0\x02\x1c"), s.sequence)
		return string(body) + "\x00\x00", nil
	case "leave":
		if !s.active {
			return "", nil
		}
		s.active = false
		return "COUT", nil
	case "move", "scroll":
		if !s.active {
			return "", nil
		}
		cmd := "DMRM"
		if e.kind == "scroll" {
			cmd = "DMWM"
		}
		body := []byte(cmd)
		for _, d := range []int{e.x, e.y} {
			body = binary.BigEndian.AppendUint16(body, uint16(min(32767, max(-32768, d))))
		}
		return string(body), nil
	case "down", "up":
		if e.button < 1 || e.button > 5 {
			return "", errPointerFrame
		}
		if !s.active {
			return "", nil
		}
		if e.kind == "down" {
			return "DMDN" + string(e.button), nil
		}
		return "DMUP" + string(e.button), nil
	default:
		return "", errPointerFrame
	}
}

func pointerHostSession(ctx context.Context, conn net.Conn, events <-chan pointerEvent, status func(bool)) error {
	stop := context.AfterFunc(ctx, func() { conn.Close() })
	defer stop()
	defer conn.Close()
	if err := pointerHostHandshake(conn); err != nil {
		return err
	}
	incoming := make(chan string)
	failed := make(chan error, 1)
	done := make(chan struct{})
	defer close(done)
	go func() {
		for {
			msg, err := boundedFrame(conn, 5, errPointerFrame)
			if err != nil {
				failed <- err
				return
			}
			select {
			case incoming <- string(msg):
			case <-done:
				return
			}
		}
	}()
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()
	var state pointerHostState
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case err := <-failed:
			return err
		case <-ticker.C:
			if err := writeFrame(conn, "CALV"); err != nil {
				return err
			}
		case msg := <-incoming:
			switch msg {
			case "CALV":
				if err := conn.SetReadDeadline(time.Now().Add(6 * time.Second)); err != nil {
					return err
				}
			case "KBRD\x00", "KBRD\x01":
				state.connected = msg[4] == 1
				if !state.connected && state.active {
					state.active = false
					if err := writeFrame(conn, "COUT"); err != nil {
						return err
					}
				}
				if status != nil {
					status(state.connected)
				}
			default:
				return errPointerFrame
			}
		case event, ok := <-events:
			if !ok {
				return nil
			}
			body, err := state.encode(event)
			if err != nil {
				return err
			}
			if body != "" {
				if err := writeFrame(conn, body); err != nil {
					return err
				}
			}
		}
	}
}
