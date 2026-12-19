package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestTransferHeaders(t *testing.T) {
	for _, name := range []string{".", "..", ".bashrc", "../dest", "a/b", `a\b`, "C:dest", "AUX.txt", "con", "Lpt1.ini", "COM9.exe", "x.", " wrap", "tail ", "bad\nname", "x\u202Efdp.exe", strings.Repeat("x", 129)} {
		if transferName(name) {
			t.Errorf("unsafe name %q", name)
		}
	}
	for _, o := range []transferOffer{{"résumé 1 (2).txt", transferMax}, {"empty", 0}, {"", maxText}} {
		b, e := o.header()
		if e != nil {
			t.Fatal(e)
		}
		decoded, e := transferReadOffer(bytes.NewReader(b))
		if e != nil || decoded != o {
			t.Fatal(decoded, e)
		}
		for i := 0; i < len(b); i++ {
			if _, e = transferReadOffer(bytes.NewReader(b[:i])); e == nil {
				t.Fatal("accepted truncated header")
			}
		}
	}
	for _, bad := range []transferOffer{{"", 0}, {"", maxText + 1}, {"file", transferMax + 1}, {"file", -1}} {
		if _, e := bad.header(); e == nil {
			t.Fatal("unsafe size", bad)
		}
	}
	for _, raw := range []string{"FILE\x00\x00\x00\x01\x00\x00", "TEXT\x00\x00\x00\x01\x00\x01x", "FILE\x00\x00\x00\x01\xff\xff", "EXEC\x00\x00\x00\x01\x00\x01x"} {
		if _, e := transferReadOffer(strings.NewReader(raw)); e == nil {
			t.Fatalf("unsafe header %x", raw)
		}
	}
}

func TestTransferAtomicDelivery(t *testing.T) {
	dir := t.TempDir()
	o := transferOffer{"draft 1.pdf", 4}
	dest := filepath.Join(dir, o.name)
	approve := func() error { return nil }
	if e := transferSave(dir, o, strings.NewReader("abc"), approve); !errors.Is(e, io.EOF) {
		t.Fatal("accepted incomplete file", e)
	}
	if files, _ := os.ReadDir(dir); len(files) != 0 {
		t.Fatal("incomplete file retained")
	}
	if e := transferSave(dir, o, strings.NewReader("abcd"), func() error { return os.WriteFile(dest, []byte("prior"), 0600) }); e == nil {
		t.Fatal("destination race")
	}
	if b, e := os.ReadFile(dest); e != nil || string(b) != "prior" {
		t.Fatal("overwrote existing file")
	}
	if e := transferSave(dir, o, strings.NewReader("abcd"), func() error { t.Fatal("approved overwrite"); return nil }); e == nil {
		t.Fatal("overwrote file")
	}
	o.name = "finished.txt"
	if e := transferSave(dir, o, strings.NewReader("abcd"), approve); e != nil {
		t.Fatal(e)
	}
	b, e := os.ReadFile(filepath.Join(dir, o.name))
	if e != nil || string(b) != "abcd" {
		t.Fatal("wrong content", e)
	}
	if linked := filepath.Join(dir, "redirect"); os.Symlink(dest, linked) == nil {
		if _, _, e := transferFile(linked); e == nil {
			t.Fatal("followed sender symlink")
		}
	}
}

func TestTransferPeerApproval(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	for _, reject := range []bool{true, false} {
		l, e := net.Listen("tcp", "127.0.0.1:0")
		if e != nil {
			t.Fatal(e)
		}
		received := make(chan string, 1)
		sent := make(chan error, 1)
		code := make(chan string, 1)
		go func() {
			c, e := transferAccept(ctx, l, true)
			if e != nil {
				sent <- e
				return
			}
			defer c.Close()
			code <- c.code
			o, e := transferReadOffer(c)
			if e != nil {
				sent <- e
				return
			}
			if reject {
				sent <- nil
				return
			}
			sent <- c.receive(o, "", func(b []byte) error { received <- string(b); return nil })
		}()
		conn, e := transferDial(ctx, "127.0.0.1", fmt.Sprint(l.Addr().(*net.TCPAddr).Port), false)
		if e != nil {
			t.Fatal(e)
		}
		select {
		case c := <-code:
			if c != conn.code {
				t.Fatal("code mismatch")
			}
		case err := <-sent:
			t.Fatal(err)
		case <-ctx.Done():
			t.Fatal(ctx.Err())
		}
		content := strings.NewReader("hello")
		e = conn.send(transferOffer{"", 5}, content)
		conn.Close()
		if reject && (e == nil || content.Len() != 5) {
			t.Fatal("sent before approval", e)
		}
		if !reject && (e != nil || <-received != "hello") {
			t.Fatal("delivery failed", e)
		}
		if err := <-sent; err != nil {
			t.Fatal(err)
		}
	}
}

func TestTransferListenerCanceled(t *testing.T) {
	l, e := net.Listen("tcp", "127.0.0.1:0")
	if e != nil {
		t.Fatal(e)
	}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if _, e := transferAccept(ctx, l, true); e == nil {
		t.Fatal("canceled listener accepted a client")
	}
}

func TestTransferRequiresComplementaryRoles(t *testing.T) {
	for _, receiving := range []bool{true, false} {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		l, err := net.Listen("tcp", "127.0.0.1:0")
		if err != nil {
			t.Fatal(err)
		}
		result := make(chan error, 1)
		go func() {
			c, e := transferAccept(ctx, l, receiving)
			if c != nil {
				c.Close()
			}
			result <- e
		}()
		c, err := transferDial(ctx, "127.0.0.1", fmt.Sprint(l.Addr().(*net.TCPAddr).Port), receiving)
		if c != nil {
			c.Close()
		}
		if err == nil || <-result == nil || ctx.Err() != nil {
			t.Fatal("expected immediate role rejection")
		}
	}
}

// Both implementations can listen on a loopback port. Compare the actual
// TLS identities before making an offer in either direction.
func TestSwiftTransfer(t *testing.T) {
	role := os.Getenv("CONFLUX_TEST_TRANSFER")
	if role == "" {
		t.Skip("requires TransferTests")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 12*time.Second)
	defer cancel()
	var c *transferLink
	var err error
	receiving := strings.HasPrefix(role, "receive")
	if receiving != (os.Getenv("CONFLUX_TEST_REVERSE") == "1") {
		l, e := net.Listen("tcp", "127.0.0.1:0")
		if e != nil {
			t.Fatal(e)
		}
		fmt.Println(l.Addr().(*net.TCPAddr).Port)
		c, err = transferAccept(ctx, l, receiving)
	} else {
		c, err = transferDial(ctx, "127.0.0.1", os.Getenv("CONFLUX_TEST_PORT"), receiving)
	}
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	fmt.Println(strings.ReplaceAll(c.code, " ", ""))
	var code string
	if _, e := fmt.Scanln(&code); e != nil || code != strings.ReplaceAll(c.code, " ", "") {
		t.Fatal("verification failed", e)
	}
	payload := []byte("Sync once • x")
	o := transferOffer{"", int64(len(payload))}
	if strings.HasSuffix(role, "file") {
		payload = bytes.Repeat([]byte{0xEF}, 262177)
		o = transferOffer{"Fixture 1.dat", int64(len(payload))}
	}
	if strings.HasPrefix(role, "send") {
		if e := c.send(o, bytes.NewReader(payload)); e != nil {
			t.Fatal(e)
		}
		return
	}
	got, e := transferReadOffer(c)
	if e != nil || got != o {
		t.Fatal("wrong offer", e, got)
	}
	dir := t.TempDir()
	var data []byte
	err = c.receive(got, dir, func(text []byte) error { data = text; return nil })
	if err != nil {
		t.Fatal(err)
	}
	if o.name != "" {
		data, err = os.ReadFile(filepath.Join(dir, o.name))
	}
	if err != nil || !bytes.Equal(payload, data) {
		t.Fatal("content mismatch", err)
	}
}

func TestTransferCommands(t *testing.T) {
	for _, tc := range []struct {
		args []string
		want transferRequest
	}{
		{[]string{"receive"}, transferRequest{receiving: true}},
		{[]string{"receive", "dir"}, transferRequest{receiving: true, path: "dir"}},
		{[]string{"fetch", "pc.local", "dir"}, transferRequest{receiving: true, host: "pc.local", path: "dir"}},
		{[]string{"fetch", "pc.local"}, transferRequest{receiving: true, host: "pc.local"}},
		{[]string{"offer", "f"}, transferRequest{path: "f"}},
		{[]string{"offer-text"}, transferRequest{}},
		{[]string{"send", "pc.local", "f"}, transferRequest{host: "pc.local", path: "f"}},
		{[]string{"text", "pc.local"}, transferRequest{host: "pc.local"}},
	} {
		if got, err := parseTransfer(tc.args); err != nil || got != tc.want {
			t.Fatal(tc.args, got, err)
		}
	}
	for _, args := range [][]string{nil, {"fetch"}, {"fetch", ""}, {"fetch", "x:24803"}, {"send", "", "f"}, {"send", "pc", ""}, {"offer", ""}, {"offer"}, {"receive", "", "dir"}, {"text", "pc", "file"}, {"offer-text", "file"}, {"unknown"}} {
		if _, err := parseTransfer(args); err == nil {
			t.Fatal("unexpected transfer", args)
		}
	}
}
