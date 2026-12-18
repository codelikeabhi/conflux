package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/signal"
	"sort"
	"syscall"
	"time"

	"github.com/godbus/dbus/v5"
)

const (
	blueDevice           = "org.bluez.Device1"
	remoteDesktop        = "org.freedesktop.portal.RemoteDesktop"
	pointerOnly   uint32 = 2
)

type blueObjects = map[dbus.ObjectPath]map[string]options

type pairedKeyboard struct {
	device dbus.BusObject
	label  string
}

func isKeyboard(props options) bool {
	icon, _ := props["Icon"].Value().(string)
	class, _ := props["Class"].Value().(uint32)
	appearance, _ := props["Appearance"].Value().(uint16)
	// Bluetooth peripheral class with the keyboard bit, or LE HID keyboard.
	return props["Paired"].Value() == true && (icon == "input-keyboard" ||
		class&0x1f40 == 0x0540 || appearance == 0x03c1)
}

func keyboards(bus *dbus.Conn) ([]pairedKeyboard, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	var owner string
	if err := bus.BusObject().CallWithContext(ctx, "org.freedesktop.DBus.GetNameOwner", 0, "org.bluez").Store(&owner); err != nil {
		return nil, fmt.Errorf("BlueZ unavailable: %w", err)
	}
	var objects blueObjects
	if err := bus.Object(owner, "/").CallWithContext(ctx, "org.freedesktop.DBus.ObjectManager.GetManagedObjects", 0).Store(&objects); err != nil {
		return nil, err
	}
	var result []pairedKeyboard
	for path, obj := range objects {
		props := obj[blueDevice]
		if !isKeyboard(props) {
			continue
		}
		name, _ := props["Alias"].Value().(string)
		if clean(name) == "" {
			name = "Keyboard"
		}
		result = append(result, pairedKeyboard{bus.Object(owner, path), clean(name) + " · " + digest(string(path))[:6]})
	}
	if len(result) == 0 {
		return nil, errors.New("pair a keyboard with Linux first. BlueZ must identify it as a keyboard")
	}
	sort.Slice(result, func(i, j int) bool { return result[i].label < result[j].label })
	return result, nil
}

func (k pairedKeyboard) keyboardConnected() (bool, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 500*time.Millisecond)
	defer cancel()
	var props options
	if err := k.device.CallWithContext(ctx, "org.freedesktop.DBus.Properties.GetAll", 0, blueDevice).Store(&props); err != nil {
		return false, err
	}
	connected, ok := props["Connected"].Value().(bool)
	if !ok || !isKeyboard(props) {
		return false, errors.New("keyboard pairing or connection state unavailable")
	}
	return connected, nil
}

type portalPointer struct {
	pairedKeyboard
	ctx     context.Context
	desktop dbus.BusObject
	session dbus.ObjectPath
}

func (p *portalPointer) send(method string, release bool, args ...any) error {
	base := p.ctx
	if release {
		base = context.WithoutCancel(base)
	}
	if err := base.Err(); err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(base, 350*time.Millisecond)
	defer cancel()
	values := append([]any{p.session, options{}}, args...)
	return p.desktop.CallWithContext(ctx, remoteDesktop+"."+method, 0, values...).Err
}

func (p *portalPointer) move(dx, dy int) error {
	return p.send("NotifyPointerMotion", false, float64(dx), float64(dy))
}

func (p *portalPointer) scroll(dx, dy int) error {
	// Mac positive deltas scroll toward the origin. The portal uses the opposite
	// sign. Preserve partial trackpad deltas rather than rounding to wheel clicks.
	return p.send("NotifyPointerAxis", false, -float64(dx)/4, -float64(dy)/4)
}

func (p *portalPointer) button(id byte, down bool) error {
	// evdev BTN_LEFT, BTN_MIDDLE, BTN_RIGHT, BTN_SIDE and BTN_EXTRA.
	codes := [...]int32{0, 0x110, 0x112, 0x111, 0x113, 0x114}
	if id == 0 || int(id) >= len(codes) {
		return errors.New("unknown mouse button")
	}
	var state uint32
	if down {
		state = 1
	}
	return p.send("NotifyPointerButton", !down, codes[id], state)
}

// A private bus connection owns this nonpersistent session. Closing the
// connection tears it down even if the portal rejects Session.Close.
func startPointer(ctx context.Context, bus *dbus.Conn, keyboard pairedKeyboard) (*portalPointer, context.CancelFunc, error) {
	setup, cancel := context.WithTimeout(ctx, 2*time.Minute)
	defer cancel()
	signals := make(chan *dbus.Signal, 32)
	bus.Signal(signals)
	for _, iface := range []string{requestAPI, sessionAPI} {
		if err := bus.AddMatchSignalContext(setup, dbus.WithMatchSender(portalName), dbus.WithMatchInterface(iface)); err != nil {
			return nil, nil, err
		}
	}
	if err := bus.AddMatchSignalContext(setup, dbus.WithMatchSender("org.freedesktop.DBus"),
		dbus.WithMatchInterface("org.freedesktop.DBus"), dbus.WithMatchMember("NameOwnerChanged"),
		dbus.WithMatchArg(0, portalName)); err != nil {
		return nil, nil, err
	}
	info, owner, err := portalRequest(setup, bus, signals, remoteDesktop, "CreateSession", options{
		"session_handle_token": dbus.MakeVariant("confluxpointer"),
	})
	if err != nil {
		return nil, nil, err
	}
	path, _ := info["session_handle"].Value().(string)
	session := dbus.ObjectPath(path)
	if !session.IsValid() || session == "/" {
		return nil, nil, errors.New("invalid pointer session")
	}
	_, sender, err := portalRequest(setup, bus, signals, remoteDesktop, "SelectDevices", session,
		options{"types": dbus.MakeVariant(pointerOnly)})
	if err != nil {
		return nil, nil, err
	}
	if sender != owner {
		return nil, nil, errors.New("desktop changed during setup")
	}
	result, sender, err := portalRequest(setup, bus, signals, remoteDesktop, "Start", session, "", options{})
	if err != nil {
		return nil, nil, err
	}
	if sender != owner || result["devices"].Value() != pointerOnly {
		return nil, nil, errors.New("the desktop did not grant pointer-only access")
	}
	live, stop := context.WithCancel(ctx)
	p := &portalPointer{keyboard, live, bus.Object(owner, desktopPath), session}
	go func() {
		defer stop()
		for {
			select {
			case <-live.Done():
				return
			case <-bus.Context().Done():
				return
			case event, ok := <-signals:
				if !ok {
					return
				}
				if event.Name == sessionAPI+".Closed" && event.Sender == owner && event.Path == session {
					return
				}
				if event.Name == "org.freedesktop.DBus.NameOwnerChanged" && event.Sender == "org.freedesktop.DBus" &&
					len(event.Body) == 3 && event.Body[0] == portalName && event.Body[1] == owner {
					return
				}
			}
		}
	}()
	cleanup := func() {
		stop()
		closeCtx, done := context.WithTimeout(context.Background(), 350*time.Millisecond)
		defer done()
		bus.Object(owner, session).CallWithContext(closeCtx, sessionAPI+".Close", 0)
	}
	return p, cleanup, nil
}

func (platform) receivePointer(args []string) error {
	if len(args) != 0 {
		return errors.New("usage: conflux-switch receive-pointer")
	}
	system, err := dbus.ConnectSystemBus()
	if err != nil {
		return err
	}
	defer system.Close()
	keys, err := keyboards(system)
	if err != nil {
		return err
	}
	items := make([]string, len(keys))
	for i, k := range keys {
		items[i] = k.label
	}
	index, err := choose("Choose the keyboard paired to both computers", items)
	if err != nil {
		return err
	}
	identity, fingerprint, err := newIdentity()
	if err != nil {
		return err
	}
	fmt.Println("Linux SHA-256 fingerprint for this session")
	fmt.Println(fingerprint)
	fmt.Println("Enter this fingerprint in Conflux on the sender. Verify both fingerprints on your own devices.")
	host, err := prompt("Sender name or IP address (without port)")
	if err != nil {
		return err
	}
	if host == "" {
		return errors.New("canceled")
	}
	pin, err := prompt("Sender SHA-256 fingerprint (64 hex digits)")
	if err != nil {
		return err
	}
	if _, err = pinnedTLS(pin, identity); err != nil {
		return err
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	session, err := dbus.ConnectSessionBus()
	if err != nil {
		return err
	}
	defer session.Close()
	fmt.Println("Approve pointer access only in the Linux desktop dialog. Press Ctrl+C to stop.")
	pointer, closeSession, err := startPointer(ctx, session, keys[index])
	if err != nil {
		return fmt.Errorf("XDG Remote Desktop portal: %w", err)
	}
	defer closeSession()
	fmt.Println("Connecting to the sender…")
	err = receiveLinked(pointer.ctx, host, pin, identity, pointer)
	if ctx.Err() != nil {
		return nil
	}
	if pointer.ctx.Err() != nil {
		return errors.New("desktop closed the pointer session")
	}
	return err
}
