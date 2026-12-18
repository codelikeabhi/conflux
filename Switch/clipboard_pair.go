package main

import (
	"context"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"fmt"
	"io"
	"net"
	"strings"
	"time"
)

// Private to the local user. The private key never goes to the Mac.
type clipPair struct {
	Host        string
	Pin         string
	Certificate []byte
	PrivateKey  []byte
}

func (p clipPair) config() (*tls.Config, error) {
	if !validHost(p.Host) {
		return nil, errors.New("invalid saved Mac address")
	}
	key, err := x509.ParsePKCS8PrivateKey(p.PrivateKey)
	if err != nil {
		return nil, errors.New("invalid clipboard identity")
	}
	cert, err := x509.ParseCertificate(p.Certificate)
	if err != nil || time.Now().After(cert.NotAfter) {
		return nil, errors.New("clipboard identity expired or invalid. Pair again")
	}
	return pinnedTLS(p.Pin, tls.Certificate{Certificate: [][]byte{p.Certificate}, PrivateKey: key})
}
func validHost(host string) bool {
	return len(host) > 0 && len(host) <= 253 && (net.ParseIP(host) != nil || strings.IndexFunc(host, func(c rune) bool {
		return !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '.' || c == '-')
	}) < 0 && !strings.HasPrefix(host, "-"))
}

func comparison(mac, linux string) string {
	sum := sha256.Sum256([]byte("Conflux Clipboard 1|" + mac + "|" + linux))
	return fmt.Sprintf("%X", sum[:12])
}

func grouped(code string) string {
	var groups []string
	for len(code) >= 4 {
		groups = append(groups, code[:4])
		code = code[4:]
	}
	return strings.Join(groups, " ")
}

// No clipboard reads or writes during first contact. Both participants must
// compare the certificate-bound code and explicitly confirm it. The actual
// clipboard connection uses strict mutual pins on a different port.
func pairClipboard(ctx context.Context, host string, approve func(string) bool) (clipPair, error) {
	if !validHost(host) {
		return clipPair{}, errors.New("enter a Mac hostname or IP without a port")
	}
	return pairAt(ctx, host, "24802", approve)
}

func pairAt(ctx context.Context, host, port string, approve func(string) bool) (clipPair, error) {
	var empty clipPair
	id, own, err := makeIdentity(2 * 365 * 24 * time.Hour)
	if err != nil {
		return empty, err
	}
	key, err := x509.MarshalPKCS8PrivateKey(id.PrivateKey)
	if err != nil {
		return empty, err
	}
	config := &tls.Config{MinVersion: tls.VersionTLS13, Certificates: []tls.Certificate{id}, InsecureSkipVerify: true}
	dialer := tls.Dialer{NetDialer: &net.Dialer{Timeout: 8 * time.Second}, Config: config}
	c, err := dialer.DialContext(ctx, "tcp", net.JoinHostPort(host, port))
	if err != nil {
		return empty, fmt.Errorf("open Automatic Sync on the Mac and check the address: %w", err)
	}
	defer c.Close()
	stop := context.AfterFunc(ctx, func() { c.Close() })
	defer stop()
	c.SetDeadline(time.Now().Add(3 * time.Minute))
	chain := c.(*tls.Conn).ConnectionState().PeerCertificates
	if len(chain) == 0 {
		return empty, errors.New("no Mac certificate")
	}
	pin := fmt.Sprintf("%X", sha256.Sum256(chain[0].Raw))
	if _, err = c.Write([]byte("PAIR")); err != nil {
		return empty, err
	}
	if !approve(grouped(comparison(pin, own))) {
		return empty, errors.New("pairing canceled")
	}
	if _, err = c.Write([]byte("SAVE")); err != nil {
		return empty, err
	}
	var reply [4]byte
	if _, err = io.ReadFull(c, reply[:]); err != nil || string(reply[:]) != "DONE" {
		return empty, errors.New("Mac did not confirm. Pairing canceled")
	}
	return clipPair{host, pin, id.Certificate[0], key}, nil
}
