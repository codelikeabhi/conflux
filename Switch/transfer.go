package main

import (
	"context"
	"crypto/sha256"
	"crypto/tls"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

// XFR1 is a one-item connection. It does not use any clipboard pairing,
// long-lived identity, saved address or background service.
const transferPort = "24803"
const transferMax = 256 << 20
const transferNameMax = 128

type transferOffer struct {
	name string // empty only for plain text
	size int64
}

func (o transferOffer) valid() bool {
	if o.name == "" {
		return o.size > 0 && o.size <= maxText
	}
	return o.size >= 0 && o.size <= transferMax && transferName(o.name)
}

func transferName(name string) bool {
	if len(name) == 0 || len(name) > transferNameMax || !utf8.ValidString(name) ||
		name[0] == '.' || strings.Trim(name, " ") != name || strings.HasSuffix(name, ".") {
		return false
	}
	for _, ch := range name {
		if !(unicode.IsLetter(ch) || unicode.IsDigit(ch) || strings.ContainsRune(" -_.,()+[]", ch)) {
			return false
		}
	}
	stem := strings.ToUpper(strings.TrimSpace(strings.SplitN(name, ".", 2)[0]))
	switch stem {
	case "CON", "PRN", "AUX", "NUL":
		return false
	}
	return len(stem) != 4 || ((stem[:3] != "COM" && stem[:3] != "LPT") || stem[3] < '0' || stem[3] > '9')
}

func (o transferOffer) header() ([]byte, error) {
	if !o.valid() {
		return nil, errors.New("choose a regular file up to 256 MiB with a simple name, or plain text up to 64 KiB")
	}
	kind := "FILE"
	if o.name == "" {
		kind = "TEXT"
	}
	h := binary.BigEndian.AppendUint32([]byte(kind), uint32(o.size))
	h = binary.BigEndian.AppendUint16(h, uint16(len(o.name)))
	return append(h, o.name...), nil
}

func transferReadOffer(r io.Reader) (transferOffer, error) {
	var buf [10]byte
	var empty transferOffer
	if _, e := io.ReadFull(r, buf[:]); e != nil {
		return empty, e
	}
	size, n := binary.BigEndian.Uint32(buf[4:]), binary.BigEndian.Uint16(buf[8:])
	if n > transferNameMax || !(n > 0 && string(buf[:4]) == "FILE" || n == 0 && string(buf[:4]) == "TEXT") {
		return empty, errors.New("invalid transfer header")
	}
	b := make([]byte, n)
	if _, e := io.ReadFull(r, b); e != nil {
		return empty, e
	}
	o := transferOffer{string(b), int64(size)}
	if !o.valid() {
		return empty, errors.New("unsafe name or invalid transfer size")
	}
	return o, nil
}

func transferToken(c io.Reader, want string) error {
	var b [4]byte
	if _, err := io.ReadFull(c, b[:]); err != nil {
		return err
	}
	if string(b[:]) != want {
		return errors.New("unexpected transfer message")
	}
	return nil
}

type transferLink struct {
	*tls.Conn
	code string
}

func transferVerify(c *tls.Conn, own string, receiving bool) (*transferLink, error) {
	chain := c.ConnectionState().PeerCertificates
	if len(chain) == 0 {
		return nil, errors.New("missing transfer certificate")
	}
	host, client := own, fmt.Sprintf("%X", sha256.Sum256(chain[0].Raw))
	if host == client {
		return nil, errors.New("duplicate transfer certificate")
	}
	if !receiving {
		host, client = client, host
	}
	sum := sha256.Sum256([]byte("Conflux Transfer 1|" + host + "|" + client))
	return &transferLink{c, grouped(fmt.Sprintf("%X", sum[:12]))}, nil
}

func transferAccept(ctx context.Context, l net.Listener) (*transferLink, error) {
	defer l.Close()
	cert, own, err := makeHostIdentity(time.Hour)
	if err != nil {
		return nil, err
	}
	c, err := acceptClip(ctx, l, &tls.Config{MinVersion: tls.VersionTLS13, Certificates: []tls.Certificate{cert}, ClientAuth: tls.RequireAnyClientCert, SessionTicketsDisabled: true})
	if err != nil {
		return nil, err
	}
	closeOnCancel := context.AfterFunc(ctx, func() { c.Close() })
	defer closeOnCancel()
	c.SetDeadline(time.Now().Add(8 * time.Second))
	link, err := transferVerify(c, own, true)
	if err == nil {
		err = transferToken(c, "XFR1")
	}
	if err == nil {
		_, err = c.Write([]byte("RDY1"))
	}
	if err != nil {
		c.Close()
		return nil, err
	}
	c.SetDeadline(time.Now().Add(3 * time.Minute))
	return link, nil
}

func transferDial(ctx context.Context, host, port string) (*transferLink, error) {
	if !validHost(host) {
		return nil, errors.New("enter the receiver's local IP address or hostname without a port")
	}
	cert, own, err := newIdentity()
	if err != nil {
		return nil, err
	}
	ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	raw, err := new(net.Dialer).DialContext(ctx, "tcp", net.JoinHostPort(host, port))
	if err != nil {
		return nil, err
	}
	if !localPeer(raw.RemoteAddr()) {
		raw.Close()
		return nil, errors.New("choose a receiver on this local network")
	}
	// The user authenticates this exact TLS connection with its two-leaf
	// comparison code before sending the name, length or payload.
	c := tls.Client(raw, &tls.Config{MinVersion: tls.VersionTLS13, Certificates: []tls.Certificate{cert}, InsecureSkipVerify: true})
	stop := context.AfterFunc(ctx, func() { c.Close() })
	defer stop()
	if err = c.HandshakeContext(ctx); err != nil {
		c.Close()
		return nil, err
	}
	link, err := transferVerify(c, own, false)
	if err == nil {
		_, err = c.Write([]byte("XFR1"))
	}
	if err == nil {
		err = transferToken(c, "RDY1")
	}
	if err != nil {
		c.Close()
		return nil, err
	}
	c.SetDeadline(time.Now().Add(3 * time.Minute))
	return link, nil
}

// Called only after the sender has compared all six groups.
func (c *transferLink) send(o transferOffer, src io.Reader) error {
	header, err := o.header()
	if err != nil {
		return err
	}
	if _, err = c.Write(header); err != nil {
		return err
	}
	if err = transferToken(c, "TAKE"); err != nil {
		return err
	}
	c.SetDeadline(time.Now().Add(10 * time.Minute))
	if _, err = io.CopyN(c, src, o.size); err != nil {
		return err
	}
	if err = transferToken(c, "DONE"); err != nil {
		return errors.New("delivery unconfirmed. Check the receiver before retrying")
	}
	return nil
}

func transferFile(path string) (transferOffer, *os.File, error) {
	fi, e := os.Lstat(path)
	if e != nil {
		return transferOffer{}, nil, e
	}
	o := transferOffer{filepath.Base(path), fi.Size()}
	if !fi.Mode().IsRegular() || !o.valid() {
		return transferOffer{}, nil, errors.New("choose one regular file up to 256 MiB with a simple name")
	}
	f, e := os.Open(path)
	if e != nil {
		return transferOffer{}, nil, e
	}
	info, e := f.Stat()
	if e != nil || !os.SameFile(info, fi) || info.Size() != o.size {
		f.Close()
		return transferOffer{}, nil, errors.New("file changed. Choose it again")
	}
	return o, f, nil
}

// Publish only a completed file by linking from a private temporary file
// in the same directory. Link fails atomically if any entry already exists.
func transferSave(dir string, o transferOffer, r io.Reader, ready func() error) error {
	if o.name == "" || !o.valid() {
		return errors.New("invalid file offer")
	}
	info, err := os.Lstat(dir)
	if err != nil || !info.IsDir() {
		return errors.New("choose an existing destination folder")
	}
	dest := filepath.Join(dir, o.name)
	if _, err = os.Lstat(dest); !errors.Is(err, os.ErrNotExist) {
		return errors.New("destination exists or is unavailable. Nothing was replaced")
	}
	file, err := os.CreateTemp(dir, ".conflux-*.part")
	if err != nil {
		return err
	}
	defer os.Remove(file.Name())
	defer file.Close()
	if err = ready(); err != nil {
		return err
	}
	if _, err = io.CopyN(file, r, o.size); err != nil {
		return err
	}
	if err = file.Close(); err != nil {
		return err
	}
	if runtime.GOOS == "windows" {
		if err = os.WriteFile(file.Name()+":Zone.Identifier", []byte("[ZoneTransfer]\r\nZoneId=3\r\n"), 0600); err != nil {
			return errors.New("choose a local NTFS folder that supports Mark of the Web")
		}
	}
	if err = os.Link(file.Name(), dest); err != nil {
		return fmt.Errorf("could not save a new file without replacing an existing one: %w", err)
	}
	return nil
}

func (c *transferLink) receive(o transferOffer, dir string, copyText func([]byte) error) error {
	if !o.valid() {
		return errors.New("invalid offer")
	}
	ready := func() error {
		c.SetDeadline(time.Now().Add(10 * time.Minute))
		_, err := c.Write([]byte("TAKE"))
		return err
	}
	if o.name == "" {
		if copyText == nil {
			return errors.New("clipboard unavailable")
		}
		if e := ready(); e != nil {
			return e
		}
		buf := make([]byte, o.size)
		if _, e := io.ReadFull(c, buf); e != nil {
			return e
		}
		if !validText(buf) {
			return errors.New("invalid plain text")
		}
		if err := copyText(buf); err != nil {
			return err
		}
	} else if err := transferSave(dir, o, c, ready); err != nil {
		return err
	}
	_, err := c.Write([]byte("DONE"))
	if err != nil {
		return errors.New("received, but could not notify the sender")
	}
	return nil
}
