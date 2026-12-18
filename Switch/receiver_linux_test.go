package main

import (
	"context"
	"fmt"
	"reflect"
	"sync/atomic"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
)

type blueMock struct{ state atomic.Int32 }

func (m *blueMock) GetAll(iface string) (options, *dbus.Error) {
	if iface != blueDevice {
		return nil, dbus.NewError("test.invalid", nil)
	}
	state := m.state.Load()
	return options{"Alias": dbus.MakeVariant("Keys"), "Paired": dbus.MakeVariant(state >= 0),
		"Connected": dbus.MakeVariant(state == 1), "Icon": dbus.MakeVariant("input-keyboard")}, nil
}

func (m *blueMock) GetManagedObjects() (blueObjects, *dbus.Error) {
	attrs, _ := m.GetAll(blueDevice)
	return blueObjects{
		"/keyboard": {blueDevice: attrs},
		"/mouse":    {blueDevice: options{"Paired": dbus.MakeVariant(true), "Icon": dbus.MakeVariant("input-mouse")}},
	}, nil
}

func TestLinuxLinkedKeyboard(t *testing.T) {
	bus := testSessionBus(t)
	if _, err := bus.RequestName("org.bluez", 0); err != nil {
		t.Fatal(err)
	}
	mock := new(blueMock)
	if err := bus.Export(mock, "/", "org.freedesktop.DBus.ObjectManager"); err != nil {
		t.Fatal(err)
	}
	if err := bus.Export(mock, "/keyboard", "org.freedesktop.DBus.Properties"); err != nil {
		t.Fatal(err)
	}
	devices, err := keyboards(bus)
	if err != nil || len(devices) != 1 || devices[0].device.Path() != "/keyboard" {
		t.Fatal(devices, err)
	}
	for _, state := range []int32{0, 1, 0, -1} {
		mock.state.Store(state)
		connected, err := devices[0].keyboardConnected()
		if (err != nil) != (state < 0) || connected != (state == 1) {
			t.Fatal(state, connected, err)
		}
	}
	if _, err := keyboards(bus); err == nil {
		t.Fatal("unpaired device accepted")
	}
}

func TestLinuxLinkedKeyboardClassification(t *testing.T) {
	for _, tc := range []struct {
		key   string
		value any
		want  bool
	}{
		{"Icon", "input-keyboard", true}, {"Class", uint32(0x2540), true}, {"Class", uint32(0x0580), false},
		{"Appearance", uint16(0x03c1), true}, {"Appearance", uint16(0x03c2), false}, {"Alias", "Keyboard", false},
	} {
		props := options{tc.key: dbus.MakeVariant(tc.value)}
		if isKeyboard(props) {
			t.Fatal("missing pairing", tc)
		}
		props["Paired"] = dbus.MakeVariant(true)
		if isKeyboard(props) != tc.want {
			t.Fatal(tc)
		}
	}
}

type remoteMock struct {
	mockPortal
	grant  uint32
	events chan string
}

func (m remoteMock) SelectDevices(session dbus.ObjectPath, opts options) (dbus.ObjectPath, *dbus.Error) {
	if session != testSession || len(opts) != 1 || opts["types"].Value() != uint32(2) {
		return "/", dbus.NewError("test.overbroad", nil)
	}
	path := dbus.ObjectPath("/request/devices")
	m.bus.Emit(path, requestAPI+".Response", uint32(0), options{})
	return path, nil
}

func (m remoteMock) Start(session dbus.ObjectPath, parent string, opts options) (dbus.ObjectPath, *dbus.Error) {
	if session != testSession || parent != "" || len(opts) != 0 {
		return "/", dbus.NewError("test.invalid", nil)
	}
	path := dbus.ObjectPath("/request/start")
	var code uint32
	if m.deny {
		code = 1
	}
	m.bus.Emit(path, requestAPI+".Response", code, options{"devices": dbus.MakeVariant(m.grant)})
	return path, nil
}

func (m remoteMock) NotifyPointerButton(session dbus.ObjectPath, opts options, button int32, state uint32) *dbus.Error {
	if session != testSession {
		return dbus.NewError("test.invalid", nil)
	}
	m.events <- fmt.Sprintf("button %x %d", button, state)
	return nil
}
func (m remoteMock) NotifyPointerMotion(session dbus.ObjectPath, opts options, x, y float64) *dbus.Error {
	m.events <- fmt.Sprintf("move %g %g", x, y)
	return nil
}
func (m remoteMock) NotifyPointerAxis(session dbus.ObjectPath, opts options, x, y float64) *dbus.Error {
	m.events <- fmt.Sprintf("scroll %g %g", x, y)
	return nil
}
func (m remoteMock) Close() *dbus.Error {
	m.events <- "close"
	return nil
}

func TestLinuxLinkedPointerPortal(t *testing.T) {
	server := testSessionBus(t)
	if _, err := server.RequestName(portalName, 0); err != nil {
		t.Fatal(err)
	}
	for _, grant := range []uint32{0, 1, 3, 2} {
		t.Run(fmt.Sprintf("grant-%d", grant), func(t *testing.T) {
			client, err := dbus.ConnectSessionBus()
			if err != nil {
				t.Fatal(err)
			}
			defer client.Close()
			m := remoteMock{mockPortal{server, grant == 0}, grant, make(chan string, 20)}
			if err = server.Export(m, desktopPath, remoteDesktop); err != nil {
				t.Fatal(err)
			}
			if err = server.Export(m, testSession, sessionAPI); err != nil {
				t.Fatal(err)
			}
			ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
			defer cancel()
			p, done, err := startPointer(ctx, client, pairedKeyboard{})
			if grant != 2 {
				if err == nil {
					done()
					t.Fatal("incorrect grant accepted", grant)
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			if p.button(0, true) == nil || p.button(6, true) == nil {
				t.Fatal("invalid button")
			}
			for _, err := range []error{p.move(12, -20), p.scroll(4, 120), p.button(1, true), p.button(1, false), p.button(2, true), p.button(3, true)} {
				if err != nil {
					t.Fatal(err)
				}
			}
			if err = server.Emit(testSession, sessionAPI+".Closed", options{}); err != nil {
				t.Fatal(err)
			}
			select {
			case <-p.ctx.Done():
			case <-time.After(time.Second):
				t.Fatal("session revocation ignored")
			}
			if p.move(1, 1) == nil || p.button(1, true) == nil {
				t.Fatal("forwarded after cancellation")
			}
			if err = p.button(2, false); err != nil {
				t.Fatal(err)
			}
			if err = p.button(3, false); err != nil {
				t.Fatal(err)
			}
			done()
			var got []string
			for len(m.events) > 0 {
				got = append(got, <-m.events)
			}
			want := []string{"move 12 -20", "scroll -1 -30", "button 110 1", "button 110 0", "button 112 1", "button 111 1", "button 112 0", "button 111 0", "close"}
			if !reflect.DeepEqual(got, want) {
				t.Fatal(got)
			}
		})
	}
}
