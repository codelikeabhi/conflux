package main

import (
	"context"
	"crypto/tls"
	"fmt"
	"net"
	"os"
	"sync"
	"testing"
	"time"
)

type clipboardFixture struct {
	mu       sync.Mutex
	text     string
	events   chan struct{}
	imported chan string
}

func testBoard(text string) *clipboardFixture {
	return &clipboardFixture{text: text, events: make(chan struct{}, 10), imported: make(chan string, 10)}
}
func (b *clipboardFixture) read(context.Context) ([]byte, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return []byte(b.text), nil
}
func (b *clipboardFixture) copyText(text string) {
	b.mu.Lock()
	b.text = text
	b.mu.Unlock()
	b.events <- struct{}{}
}
func (b *clipboardFixture) write(_ context.Context, data []byte) error {
	b.copyText(string(data))
	b.imported <- string(data)
	return nil
}
func (b *clipboardFixture) watch(context.Context) (<-chan struct{}, error) { return b.events, nil }

func clipLoopback(t *testing.T) net.Listener {
	t.Helper()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { l.Close() })
	return l
}

func TestSwiftClient(t *testing.T) {
	pin := os.Getenv("CONFLUX_TEST_CLIENT_PIN")
	if pin == "" {
		t.Skip("run from Swift client tests")
	}
	id, own, err := makeHostIdentity(time.Hour)
	if err != nil {
		t.Fatal(err)
	}
	cfg, err := pinnedTLS(pin, id)
	if err != nil {
		t.Fatal(err)
	}
	cfg.ClientAuth = tls.RequireAnyClientCert
	ctx, cancel := context.WithTimeout(context.Background(), 11*time.Second)
	defer cancel()
	l := clipLoopback(t)
	fmt.Printf("%d %s\n", l.Addr().(*net.TCPAddr).Port, own)
	c, err := acceptClip(ctx, l, cfg)
	if err != nil {
		t.Fatal(err)
	}
	d := testBoard("old copy")
	done := make(chan error, 1)
	go func() { done <- clipHostSession(ctx, c, d, d.events, func() {}) }()
	select {
	case got := <-d.imported:
		if got != "Mac → Host" {
			t.Fatal("unexpected copy")
		}
	case err := <-done:
		t.Fatal(err)
	case <-ctx.Done():
		t.Fatal("client timeout")
	}
	d.copyText("Host → Mac")
	select {
	case <-done:
	case <-ctx.Done():
		t.Fatal("client did not disconnect")
	}
}

func TestClipboardHostPairAndExchange(t *testing.T) {
	for _, reject := range []string{"host", "join", ""} {
		t.Run("reject_"+reject, func(t *testing.T) {
			ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
			defer cancel()
			l := clipLoopback(t)
			code := make(chan string, 1)
			hostDone := make(chan error, 1)
			var host clipPair
			go func() {
				var err error
				host, err = hostPair(ctx, l, persistentFrames, func(s string) bool { code <- s; return reject != "host" })
				hostDone <- err
			}()
			peer, err := pairAt(ctx, "127.0.0.1", fmt.Sprint(l.Addr().(*net.TCPAddr).Port), func(s string) bool {
				select {
				case actual := <-code:
					if actual != s {
						t.Error("mismatched code")
						return false
					}
				case <-ctx.Done():
					return false
				}
				return reject != "join"
			})
			he := <-hostDone
			if reject != "" {
				if he == nil || err == nil || len(host.PrivateKey)+len(peer.PrivateKey) != 0 {
					t.Fatal("one-sided approval saved")
				}
				return
			}
			if he != nil || err != nil {
				t.Fatal(he, err)
			}
			serverCfg, err := host.config()
			if err != nil {
				t.Fatal(err)
			}
			clientCfg, err := peer.config()
			if err != nil {
				t.Fatal(err)
			}
			l2 := clipLoopback(t)
			a, b := testBoard("existing host"), testBoard("existing join")
			ready := make(chan bool, 2)
			finished := make(chan error, 2)
			go func() {
				c, e := acceptClip(ctx, l2, serverCfg)
				if e != nil {
					finished <- e
					return
				}
				finished <- clipHostSession(ctx, c, a, a.events, func() { ready <- true })
			}()
			c, err := tls.Dial("tcp", l2.Addr().String(), clientCfg)
			if err != nil {
				t.Fatal(err)
			}
			go func() { finished <- clipSession(ctx, c, b, b.events, func() { ready <- true }) }()
			for range 2 {
				select {
				case <-ready:
				case e := <-finished:
					t.Fatal(e)
				case <-ctx.Done():
					t.Fatal("timeout")
				}
			}
			for _, test := range []struct {
				from, to *clipboardFixture
				text     string
			}{{a, b, "Host → Peer 🔑"}, {b, a, "Peer → Host\nनमस्ते"}, {a, b, "again"}} {
				test.from.copyText(test.text)
				select {
				case got := <-test.to.imported:
					if got != test.text {
						t.Fatal("replay or echo")
					}
				case e := <-finished:
					t.Fatal(e)
				case <-ctx.Done():
					t.Fatal("timeout")
				}
			}
			cancel()
			for range 2 {
				select {
				case <-finished:
				case <-time.After(time.Second):
					t.Fatal("disconnect stuck")
				}
			}
		})
	}
}

func TestHostRejectsUntrustedAddressesAndFrames(t *testing.T) {
	if localPeer(&net.TCPAddr{IP: net.ParseIP("203.0.113.7")}) {
		t.Fatal("off-network address accepted")
	}
	s := clipState{board: testBoard("existing")}
	for _, v := range []string{"", "TEXT\000\000\000\001x", "TEXT\000\000\000\000\xff"} {
		if s.receiveClient(context.Background(), nil, []byte(v)) == nil {
			t.Fatal("malformed or future revision accepted")
		}
	}
}

func TestPairingScope(t *testing.T) {
	for _, clientScope := range []pairingFrames{temporaryFrames, persistentFrames} {
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		defer cancel()
		l := clipLoopback(t)
		hostDone := make(chan error, 1)
		go func() {
			_, err := hostPair(ctx, l, temporaryFrames, func(string) bool { return true })
			hostDone <- err
		}()
		_, err := joinPair(ctx, "127.0.0.1", fmt.Sprint(l.Addr().(*net.TCPAddr).Port), clientScope, func(string) bool { return true })
		hostErr := <-hostDone
		if clientScope == temporaryFrames && (err != nil || hostErr != nil) {
			t.Fatal(err, hostErr)
		}
		if clientScope == persistentFrames && (err == nil || hostErr == nil) {
			t.Fatal("mismatched scope accepted")
		}
	}
}
