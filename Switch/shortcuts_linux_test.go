package main

import (
	"bufio"
	"context"
	"os/exec"
	"strings"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
)

type mockPortal struct {
	bus  *dbus.Conn
	deny bool
}

const testSession = dbus.ObjectPath("/org/freedesktop/portal/desktop/session/test/conflux")

func (p mockPortal) CreateSession(opts options) (dbus.ObjectPath, *dbus.Error) {
	path := dbus.ObjectPath("/request/create")
	p.bus.Emit(path, requestAPI+".Response", uint32(0), options{"session_handle": dbus.MakeVariant(string(testSession))})
	return path, nil
}

func (p mockPortal) BindShortcuts(session dbus.ObjectPath, keys []portalKey, parent string, opts options) (dbus.ObjectPath, *dbus.Error) {
	path := dbus.ObjectPath("/request/bind")
	if session != testSession || len(keys) != 2 || keys[0].Properties["preferred_trigger"].Value() != "CTRL+LOGO+1" {
		return "/", dbus.NewError("test.invalid", nil)
	}
	if p.deny {
		p.bus.Emit(path, requestAPI+".Response", uint32(1), options{})
		return path, nil
	}
	// The desktop granted only Home and chose a different key.
	bound := []portalKey{{"home", options{"trigger_description": dbus.MakeVariant("Super+7")}}}
	p.bus.Emit(path, requestAPI+".Response", uint32(0), options{"shortcuts": dbus.MakeVariant(bound)})
	p.bus.Emit(desktopPath, shortcutsAPI+".Activated", testSession, "other", uint64(1), options{})
	p.bus.Emit(desktopPath, shortcutsAPI+".Activated", dbus.ObjectPath("/wrong"), "home", uint64(2), options{})
	return path, nil
}

func testSessionBus(t *testing.T) *dbus.Conn {
	t.Helper()
	if _, err := exec.LookPath("dbus-daemon"); err != nil {
		t.Skip("needs dbus-daemon")
	}
	cmd := exec.Command("dbus-daemon", "--session", "--nofork", "--print-address=1")
	out, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err = cmd.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { cmd.Process.Kill(); cmd.Wait() })
	address, err := bufio.NewReader(out).ReadString('\n')
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("DBUS_SESSION_BUS_ADDRESS", strings.TrimSpace(address))
	bus, err := dbus.ConnectSessionBus()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { bus.Close() })
	return bus
}

func TestDesktopPortal(t *testing.T) {
	bus := testSessionBus(t)
	if _, err := bus.RequestName(portalName, 0); err != nil {
		t.Fatal(err)
	}
	for _, deny := range []bool{true, false} {
		if err := bus.Export(mockPortal{bus, deny}, desktopPath, shortcutsAPI); err != nil {
			t.Fatal(err)
		}
		ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
		defer cancel()
		events := make(chan string, 1)
		done := make(chan error, 1)
		keys, _ := bindings(profile, "")
		go func() { done <- portalLoop(ctx, keys, events) }()
		if deny {
			if err := <-done; !strings.Contains(err.Error(), "denied") || len(events) != 0 {
				t.Fatal(err)
			}
			continue
		}
		select {
		case err := <-done:
			t.Fatal(err)
		case id := <-events:
			t.Fatal("unapproved or wrong session", id)
		case <-time.After(150 * time.Millisecond):
		}
		if err := bus.Emit(desktopPath, shortcutsAPI+".Activated", testSession, "home", uint64(3), options{}); err != nil {
			t.Fatal(err)
		}
		select {
		case id := <-events:
			if id != "home" {
				t.Fatal(id)
			}
		case err := <-done:
			t.Fatal(err)
		}
		cancel()
		if err := <-done; err != context.Canceled {
			t.Fatal(err)
		}
	}
}
