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

// Private to the local user. The private key never leaves this computer.
type clipPair struct {
	Host        string
	Pin         string
	Certificate []byte
	PrivateKey  []byte
}

func (p clipPair) config() (*tls.Config, error) {
	if p.Host != "" && !validHost(p.Host) {
		return nil, errors.New("invalid saved host address")
	}
	key, err := x509.ParsePKCS8PrivateKey(p.PrivateKey)
	if err != nil {
		return nil, errors.New("invalid clipboard identity")
	}
	cert, err := x509.ParseCertificate(p.Certificate)
	if err != nil || time.Now().After(cert.NotAfter) {
		return nil, errors.New("clipboard identity expired or invalid. Pair again")
	}
	cfg, err := pinnedTLS(p.Pin, tls.Certificate{Certificate: [][]byte{p.Certificate}, PrivateKey: key})
	if err != nil {
		return nil, err
	}
	if p.Host == "" {
		cfg.ClientAuth = tls.RequireAnyClientCert
		cfg.SessionTicketsDisabled = true
	}
	return cfg, nil
}
func validHost(host string) bool {
	if net.ParseIP(host) != nil {
		return true
	}
	if len(host) > 253 {
		return false
	}
	for _, label := range strings.Split(host, ".") {
		if len(label) == 0 || len(label) > 63 || label[0] == '-' || label[len(label)-1] == '-' {
			return false
		}
		for _, c := range label {
			if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-') {
				return false
			}
		}
	}
	return true
}

func comparison(host, joiner string) string {
	sum := sha256.Sum256([]byte("Conflux Clipboard 1|" + host + "|" + joiner))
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
type pairingFrames struct{ request, confirm, complete string }

var persistentFrames = pairingFrames{"PAIR", "SAVE", "DONE"}
var temporaryFrames = pairingFrames{"TEMP", "ONCE", "OK30"}

func pairAt(ctx context.Context, host, port string, approve func(string) bool) (clipPair, error) {
	return joinPair(ctx, host, port, persistentFrames, approve)
}

func joinPair(ctx context.Context, host, port string, frames pairingFrames, approve func(string) bool) (clipPair, error) {
	if !validHost(host) {
		return clipPair{}, errors.New("enter a hostname or IP without a port")
	}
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
		return empty, fmt.Errorf("start hosting on the other computer and check the address: %w", err)
	}
	defer c.Close()
	stop := context.AfterFunc(ctx, func() { c.Close() })
	defer stop()
	c.SetDeadline(time.Now().Add(3 * time.Minute))
	chain := c.(*tls.Conn).ConnectionState().PeerCertificates
	if len(chain) == 0 {
		return empty, errors.New("no host certificate")
	}
	pin := fmt.Sprintf("%X", sha256.Sum256(chain[0].Raw))
	if _, err = c.Write([]byte(frames.request)); err != nil {
		return empty, err
	}
	if !approve(grouped(comparison(pin, own))) {
		return empty, errors.New("pairing canceled")
	}
	if _, err = c.Write([]byte(frames.confirm)); err != nil {
		return empty, err
	}
	var reply [4]byte
	if _, err = io.ReadFull(c, reply[:]); err != nil || string(reply[:]) != frames.complete {
		return empty, errors.New("host did not confirm. Pairing canceled")
	}
	return clipPair{host, pin, id.Certificate[0], key}, nil
}
