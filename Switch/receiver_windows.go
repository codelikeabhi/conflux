package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"unsafe"
)

// Normal desktop mouse input only. SendInput respects Windows integrity
// boundaries. Never elevate or attempt to interact with a secure desktop.
type mousePacket struct {
	x, y              int32
	data, flags, time uint32
	extra             uintptr
}
type mouseInput struct {
	kind  uint32
	mouse mousePacket
}

var sendMouseInput = user.NewProc("SendInput")

type windowsPointer struct {
	ctx        context.Context
	keyboardID string
}

func (w windowsPointer) keyboardConnected() (bool, error) {
	if err := w.ctx.Err(); err != nil {
		return false, err
	}
	devices, err := (platform{}).devices()
	if err != nil {
		return false, err
	}
	count := 0
	for _, device := range devices {
		if device.ID == w.keyboardID {
			count++
		}
	}
	if count > 1 {
		return false, errors.New("ambiguous Bluetooth keyboard")
	}
	return count == 1, nil
}

func (w windowsPointer) send(packet mousePacket, release bool) error {
	if !release && w.ctx.Err() != nil {
		return w.ctx.Err()
	}
	input := mouseInput{mouse: packet}
	n, _, _ := sendMouseInput.Call(1, uintptr(unsafe.Pointer(&input)), unsafe.Sizeof(input))
	if n != 1 {
		return errors.New("Windows blocked pointer input. Return to the normal desktop and retry")
	}
	return nil
}

func (w windowsPointer) move(x, y int) error {
	return w.send(mousePacket{x: int32(x), y: int32(y), flags: 1}, false)
}
func (w windowsPointer) scroll(x, y int) error {
	if y != 0 {
		if err := w.send(mousePacket{data: uint32(y), flags: 0x800}, false); err != nil {
			return err
		}
	}
	if x != 0 {
		return w.send(mousePacket{data: uint32(-x), flags: 0x1000}, false)
	}
	return nil
}
func (w windowsPointer) button(id byte, down bool) error {
	// Left, middle, right, XBUTTON1, XBUTTON2. UP is DOWN shifted one bit.
	flags := [...]uint32{0, 2, 0x20, 8, 0x80, 0x80}
	if id < 1 || id > 5 {
		return errPointerFrame
	}
	packet := mousePacket{flags: flags[id]}
	if !down {
		packet.flags <<= 1
	}
	if id > 3 {
		packet.data = uint32(id - 3)
	}
	return w.send(packet, !down)
}

func (p platform) receivePointer(args []string) error {
	if len(args) != 0 {
		return errors.New("usage: conflux-switch receive-pointer")
	}
	var mode uint32
	if syscall.GetConsoleMode(syscall.Stdin, &mode) != nil || syscall.GetConsoleMode(syscall.Stdout, &mode) != nil {
		return errors.New("open an interactive Windows terminal to approve pointer sharing")
	}
	devices, err := p.devices()
	if err != nil {
		return err
	}
	if len(devices) == 0 {
		return errors.New("connect your paired Bluetooth keyboard to Windows first")
	}
	names := make([]string, len(devices))
	for i, d := range devices {
		names[i] = d.Name
	}
	index, err := choose("Choose the Bluetooth keyboard paired to both computers. Windows may list other devices.", names)
	if err != nil {
		return err
	}
	identity, fingerprint, err := newIdentity()
	if err != nil {
		return err
	}
	fmt.Println("Windows SHA-256 fingerprint for this session")
	fmt.Println(fingerprint)
	fmt.Println("Enter this in Conflux on the sender. Verify both fingerprints directly.")
	host, err := prompt("Sender name or IP address (without port)")
	if err != nil {
		return err
	}
	host = strings.TrimSpace(host)
	if host == "" || clean(host) != host {
		return errors.New("enter a valid sender address")
	}
	pin, err := prompt("Sender SHA-256 fingerprint (64 hex digits)")
	if err != nil {
		return err
	}
	if _, err := pinnedTLS(pin, identity); err != nil {
		return err
	}
	details := fmt.Sprintf("Allow %s to move, click and scroll while the selected Bluetooth keyboard is connected to Windows?\n\nVerify the sender fingerprint first\n%s\n\nKeep this terminal open. Press Ctrl+C there to stop.", host, pin)
	if _, err := p.show(panel{title: "Receive Mouse for This Session", details: details, accept: "Allow Mouse"}); err != nil {
		return err
	}
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt)
	defer cancel()
	fmt.Println("Mouse receiver approved for this session. Press Ctrl+C in this terminal to stop.")
	err = receiveLinked(ctx, host, pin, identity, windowsPointer{ctx, devices[index].ID})
	if ctx.Err() != nil {
		return nil
	}
	return err
}
