package main

import (
	"context"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"strings"
	"time"
)

type clipboardEndpoint interface {
	clipboardDevice
	watch(context.Context) (<-chan struct{}, error)
}

func clipboardAddresses() string {
	var list []string
	addrs, _ := net.InterfaceAddrs()
	for _, a := range addrs {
		if subnet, ok := a.(*net.IPNet); ok && subnet.IP.IsPrivate() && subnet.IP.To4() != nil {
			list = append(list, subnet.IP.String())
		}
	}
	if len(list) == 0 {
		return "Use this computer’s local address"
	}
	return strings.Join(list, "  ·  ")
}

// Match the Mac listener's local-only policy. Publicly routed peers are
// never accepted, even if the user accidentally forwards the service port.
func localPeer(addr net.Addr) bool {
	tcp, ok := addr.(*net.TCPAddr)
	if !ok {
		return false
	}
	if tcp.IP.IsLoopback() {
		return true
	}
	if !tcp.IP.IsPrivate() && !tcp.IP.IsLinkLocalUnicast() {
		return false
	}
	addrs, _ := net.InterfaceAddrs()
	for _, a := range addrs {
		if subnet, ok := a.(*net.IPNet); ok && subnet.Contains(tcp.IP) {
			return true
		}
	}
	return false
}

func acceptClip(ctx context.Context, l net.Listener, cfg *tls.Config) (*tls.Conn, error) {
	stop := context.AfterFunc(ctx, func() { l.Close() })
	defer stop()
	for {
		c, err := l.Accept()
		if err != nil {
			return nil, err
		}
		if !localPeer(c.RemoteAddr()) {
			c.Close()
			continue
		}
		peer := tls.Server(c, cfg)
		h, cancel := context.WithTimeout(ctx, 7*time.Second)
		err = peer.HandshakeContext(h)
		cancel()
		if err != nil {
			c.Close()
			return nil, err
		}
		return peer, nil
	}
}

func setupNetworkPair(ctx context.Context, host string, approve func(string) bool) (clipPair, error) {
	return setupPair(ctx, host, persistentFrames, approve)
}

func setupPair(ctx context.Context, host string, frames pairingFrames, approve func(string) bool) (clipPair, error) {
	ctx, cancel := context.WithTimeout(ctx, 3*time.Minute)
	defer cancel()
	if host != "" {
		return joinPair(ctx, host, "24802", frames, approve)
	}
	l, err := net.Listen("tcp", ":24802")
	if err != nil {
		return clipPair{}, fmt.Errorf("cannot open the pairing port: %w", err)
	}
	defer l.Close()
	kind := "pair"
	if frames == temporaryFrames {
		kind = "temporary"
	}
	announce, stop := context.WithCancel(ctx)
	defer stop()
	advertiseNearby(announce, kind)
	return hostPair(ctx, l, frames, func(code string) bool { stop(); return approve(code) })
}

func hostPair(ctx context.Context, l net.Listener, frames pairingFrames, approve func(string) bool) (clipPair, error) {
	var empty clipPair
	id, own, err := makeHostIdentity(730 * 24 * time.Hour)
	if err != nil {
		return empty, err
	}
	key, err := x509.MarshalPKCS8PrivateKey(id.PrivateKey)
	if err != nil {
		return empty, err
	}
	// This untrusted socket only accepts the two fixed approval frames.
	c, err := acceptClip(ctx, l, &tls.Config{MinVersion: tls.VersionTLS13, Certificates: []tls.Certificate{id}, ClientAuth: tls.RequireAnyClientCert, SessionTicketsDisabled: true})
	if err != nil {
		return empty, err
	}
	defer c.Close()
	stop := context.AfterFunc(ctx, func() { c.Close() })
	defer stop()
	c.SetDeadline(time.Now().Add(3 * time.Minute))
	pin := fmt.Sprintf("%X", sha256.Sum256(c.ConnectionState().PeerCertificates[0].Raw))
	var frame [4]byte
	if _, err = io.ReadFull(c, frame[:]); err != nil || string(frame[:]) != frames.request || own == pin {
		return empty, errors.New("choose the same sync duration on both computers")
	}
	if !approve(grouped(comparison(own, pin))) || ctx.Err() != nil {
		return empty, errors.New("pairing canceled")
	}
	if _, err = io.ReadFull(c, frame[:]); err != nil || string(frame[:]) != frames.confirm {
		return empty, errors.New("other computer did not confirm")
	}
	if _, err = c.Write([]byte(frames.complete)); err != nil {
		return empty, err
	}
	return clipPair{"", pin, id.Certificate[0], key}, nil
}

func (s *clipState) publish(ctx context.Context, c net.Conn, baseline bool) error {
	frame, err := s.sample(ctx, baseline)
	if err != nil || frame == "" {
		return err
	}
	s.revision++
	if s.revision == 0 {
		return errClip
	}
	payload := []byte(frame)
	binary.BigEndian.PutUint32(payload[4:8], s.revision)
	return writeFrame(c, string(payload))
}

func (s *clipState) receiveClient(ctx context.Context, c net.Conn, frame []byte) error {
	if len(frame) <= 8 || string(frame[:4]) != "TEXT" || !validText(frame[8:]) {
		return errClip
	}
	revision := binary.BigEndian.Uint32(frame[4:8])
	if revision > s.revision {
		return errClip
	}
	// The host's newer local copy wins simultaneous edits on both peers.
	if err := s.publish(ctx, c, false); err != nil {
		return err
	}
	if s.revision != revision {
		return nil
	}
	if err := s.board.write(ctx, frame[8:]); err != nil {
		return err
	}
	s.last = sha256.Sum256(frame[8:])
	return nil
}

func clipHostSession(ctx context.Context, c net.Conn, d clipboardDevice, events <-chan struct{}, ready func()) error {
	stop := context.AfterFunc(ctx, func() { c.Close() })
	defer stop()
	defer c.Close()
	s := clipState{board: d}
	c.SetReadDeadline(time.Now().Add(10 * time.Second))
	if err := writeFrame(c, "CLP1"); err != nil {
		return err
	}
	if b, err := boundedFrame(c, 4, errClip); err != nil || string(b) != "RDY1" {
		return errClip
	}
	if err := s.publish(ctx, c, true); err != nil {
		return err
	}
	if err := writeFrame(c, "SYNC"); err != nil {
		return err
	}
	ready()
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	frames := make(chan []byte)
	failure := make(chan error, 1)
	go func() {
		for {
			b, err := boundedFrame(c, maxText+8, errClip)
			if err != nil {
				failure <- err
				return
			}
			select {
			case frames <- b:
			case <-ctx.Done():
				return
			}
		}
	}()
	ping := time.NewTicker(3 * time.Second)
	defer ping.Stop()
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case err := <-failure:
			return err
		case <-ping.C:
			if err := writeFrame(c, "PING"); err != nil {
				return err
			}
		case _, ok := <-events:
			if !ok {
				return errors.New("clipboard watcher stopped")
			}
			if err := s.publish(ctx, c, false); err != nil {
				return err
			}
		case b := <-frames:
			if string(b) == "PONG" {
				c.SetReadDeadline(time.Now().Add(12 * time.Second))
				continue
			}
			if err := s.receiveClient(ctx, c, b); err != nil {
				return err
			}
		}
	}
}

func connectClipboard(ctx context.Context, host string, config *tls.Config) (net.Conn, error) {
	if host != "" {
		dial := tls.Dialer{NetDialer: &net.Dialer{Timeout: 5 * time.Second}, Config: config}
		return dial.DialContext(ctx, "tcp", net.JoinHostPort(host, "24801"))
	}
	l, err := net.Listen("tcp", ":24801")
	if err != nil {
		return nil, err
	}
	defer l.Close()
	return acceptClip(ctx, l, config)
}

func runPairedClipboard(ctx context.Context, p clipPair, d clipboardEndpoint, locked func() bool, status func(string)) error {
	config, err := p.config()
	if err != nil {
		return err
	}
	delay := 0
	for ctx.Err() == nil {
		if locked() {
			status("Desktop locked")
			select {
			case <-ctx.Done():
				return nil
			case <-time.After(2 * time.Second):
				continue
			}
		}
		status("Waiting for peer")
		conn, e := connectClipboard(ctx, p.Host, config)
		if e == nil {
			started := time.Now()
			e = func() error {
				defer conn.Close()
				if locked() {
					return nil
				}
				connected, cancel := context.WithCancel(ctx)
				defer cancel()
				events, err := d.watch(connected)
				if err != nil {
					return err
				}
				go func() {
					tick := time.NewTicker(time.Second)
					defer tick.Stop()
					for {
						select {
						case <-connected.Done():
							return
						case <-tick.C:
							if locked() {
								cancel()
								return
							}
						}
					}
				}()
				session := clipSession
				if p.Host == "" {
					session = clipHostSession
				}
				return session(connected, conn, d, events, func() { status("Syncing") })
			}()
			if time.Since(started) > 8*time.Second {
				delay = 0
			}
		}
		msg := "Waiting for peer"
		if e != nil && strings.Contains(e.Error(), "fingerprint mismatch") {
			msg = "Identity changed. Check pairing."
		}
		if e != nil && strings.Contains(e.Error(), "clipboard watcher") {
			msg = "Check clipboard tools and desktop support."
		}
		status(msg)
		if p.Host == "" {
			delay = 0
		}
		select {
		case <-ctx.Done():
			return nil
		case <-time.After(retryDelay(delay)):
			delay++
		}
	}
	return nil
}

func retryDelay(n int) time.Duration { return time.Second * time.Duration(min(15, 1<<min(n, 4))) }
