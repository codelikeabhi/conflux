// The pointer receiver is a TLS client. This protocol has no keyboard, clipboard,
// file or command channel. One in-memory identity per invocation.
package main

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/tls"
	"crypto/x509"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net"
	"strings"
	"time"
)

type pointerDevice interface {
	keyboardConnected() (bool, error)
	move(dx, dy int) error
	scroll(dx, dy int) error
	button(id byte, down bool) error
}

func newIdentity() (tls.Certificate, string, error) {
	return makeIdentity(24 * time.Hour)
}

func makeIdentity(lifetime time.Duration) (tls.Certificate, string, error) {
	return makeTLSIdentity(lifetime, x509.ExtKeyUsageClientAuth)
}

func makeHostIdentity(lifetime time.Duration) (tls.Certificate, string, error) {
	return makeTLSIdentity(lifetime, x509.ExtKeyUsageServerAuth)
}

func makeTLSIdentity(lifetime time.Duration, usage x509.ExtKeyUsage) (tls.Certificate, string, error) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return tls.Certificate{}, "", err
	}
	now := time.Now()
	cert := &x509.Certificate{SerialNumber: big.NewInt(now.UnixNano()), NotBefore: now.Add(-time.Minute), NotAfter: now.Add(lifetime), KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{usage}}
	der, err := x509.CreateCertificate(rand.Reader, cert, cert, &key.PublicKey, key)
	if err != nil {
		return tls.Certificate{}, "", err
	}
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}, fmt.Sprintf("%X", sha256.Sum256(der)), nil
}

func pinnedTLS(pin string, identity tls.Certificate) (*tls.Config, error) {
	digest, err := hex.DecodeString(strings.NewReplacer(":", "", " ", "", "\n", "", "\r", "").Replace(pin))
	if err != nil || len(digest) != sha256.Size {
		return nil, errors.New("check all 64 digits of the peer fingerprint")
	}
	return &tls.Config{
		MinVersion: tls.VersionTLS13, Certificates: []tls.Certificate{identity},
		// Trust only the out-of-band fingerprint, never a system CA or hostname.
		InsecureSkipVerify: true, VerifyConnection: func(s tls.ConnectionState) error {
			if len(s.PeerCertificates) > 0 {
				actual := sha256.Sum256(s.PeerCertificates[0].Raw)
				if subtle.ConstantTimeCompare(actual[:], digest) == 1 {
					return nil
				}
			}
			return errors.New("peer fingerprint mismatch")
		},
	}, nil
}

func receiveLinked(ctx context.Context, host, pin string, identity tls.Certificate, device pointerDevice) error {
	config, err := pinnedTLS(pin, identity)
	if err != nil {
		return err
	}
	dialer := tls.Dialer{NetDialer: &net.Dialer{Timeout: 8 * time.Second}, Config: config}
	conn, err := dialer.DialContext(ctx, "tcp", net.JoinHostPort(strings.TrimSpace(host), "24800"))
	if err != nil {
		return err
	}
	defer conn.Close()
	return pointerSession(ctx, conn, device)
}

func readFrame(r io.Reader) ([]byte, error) {
	return boundedFrame(r, 1024, errPointerFrame)
}

func boundedFrame(r io.Reader, maxSize uint32, invalid error) ([]byte, error) {
	var n uint32
	if err := binary.Read(r, binary.BigEndian, &n); err != nil {
		return nil, err
	}
	if n < 4 || n > maxSize {
		return nil, invalid
	}
	body := make([]byte, n)
	_, err := io.ReadFull(r, body)
	return body, err
}

func writeFrame(c net.Conn, body string) error {
	if err := c.SetWriteDeadline(time.Now().Add(2 * time.Second)); err != nil {
		return err
	}
	packet := binary.BigEndian.AppendUint32(nil, uint32(len(body)))
	n, err := c.Write(append(packet, body...))
	if err == nil && n != len(body)+4 {
		return io.ErrShortWrite
	}
	return err
}

var errPointerFrame = errors.New("unexpected pointer message")

const pointerHello = "Synergy\x00\x01\x00\x06"

var pointerExchange = [][2]string{
	{pointerHello, pointerHello + "\x00\x00\x00\x10ConfluxPointer/1"},
	{"QINF", "DINF\x00\x00\x00\x00\x07\x80\x04\x38\x00\x00\x00\x00\x00\x00"},
	{"CIAK", ""}, {"CROP", ""}, {"DSOP\x00\x00\x00\x02CLPS\x00\x00\x00\x00", ""},
}

func pointerHandshake(c net.Conn) error {
	if err := c.SetReadDeadline(time.Now().Add(6 * time.Second)); err != nil {
		return err
	}
	for _, exchange := range pointerExchange {
		b, err := readFrame(c)
		if err != nil {
			return err
		}
		if string(b) != exchange[0] {
			return errPointerFrame
		}
		if exchange[1] != "" {
			if err = writeFrame(c, exchange[1]); err != nil {
				return err
			}
		}
	}
	return nil
}

type pointerState struct {
	pointerDevice
	connected, active bool
	held              [6]bool
}

func (p *pointerState) stop() error {
	p.active = false
	var err error
	for i, down := range p.held {
		if down {
			if e := p.button(byte(i), false); e != nil {
				err = e
			} else {
				p.held[i] = false
			}
		}
	}
	return err
}

func (p *pointerState) apply(b []byte) error {
	if len(b) < 4 {
		return errPointerFrame
	}
	cmd := string(b[:4])
	switch cmd {
	case "COUT":
		if len(b) != 4 {
			return errPointerFrame
		}
		return p.stop()
	case "CINN":
		if len(b) != 14 || p.active {
			return errPointerFrame
		}
		p.active = p.connected
		return nil
	case "DMDN", "DMUP":
		if len(b) != 5 || b[4] < 1 || b[4] > 5 {
			return errPointerFrame
		}
		id, down := b[4], cmd == "DMDN"
		if !p.active || p.held[id] == down {
			return nil
		}
		if err := p.button(id, down); err != nil {
			return err
		}
		p.held[id] = down
		return nil
	case "DMRM", "DMWM":
		if len(b) != 8 {
			return errPointerFrame
		}
		if !p.active {
			return nil
		}
		x, y := int(int16(binary.BigEndian.Uint16(b[4:]))), int(int16(binary.BigEndian.Uint16(b[6:])))
		if cmd == "DMRM" {
			return p.move(x, y)
		}
		return p.scroll(x, y)
	default:
		return errPointerFrame
	}
}

func pointerSession(ctx context.Context, c net.Conn, d pointerDevice) error {
	stop := context.AfterFunc(ctx, func() { c.Close() })
	defer stop()
	defer c.Close()
	if err := pointerHandshake(c); err != nil {
		return err
	}
	p := pointerState{pointerDevice: d}
	defer p.stop()
	update := func(initial bool) error {
		current, err := d.keyboardConnected()
		if err != nil {
			return err
		}
		if initial || current != p.connected {
			p.connected = current
			value := "\x01"
			if !current {
				value = "\x00"
				if err := p.stop(); err != nil {
					return err
				}
			}
			return writeFrame(c, "KBRD"+value)
		}
		return nil
	}
	if err := update(true); err != nil {
		return err
	}
	frames := make(chan []byte, 16)
	failed := make(chan error, 1)
	done := make(chan struct{})
	defer close(done)
	go func() {
		for {
			b, err := readFrame(c)
			if err != nil {
				failed <- err
				return
			}
			select {
			case frames <- b:
			case <-done:
				return
			}
		}
	}()
	ticker := time.NewTicker(500 * time.Millisecond)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case err := <-failed:
			return err
		case <-ticker.C:
			if err := update(false); err != nil {
				return err
			}
		case b := <-frames:
			if string(b) == "CALV" {
				if err := c.SetReadDeadline(time.Now().Add(6 * time.Second)); err != nil {
					return err
				}
				if err := writeFrame(c, "CALV"); err != nil {
					return err
				}
			} else if err := p.apply(b); err != nil {
				return err
			}
		}
	}
}
