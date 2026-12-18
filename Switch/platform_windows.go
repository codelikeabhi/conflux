package main

import (
	"bufio"
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"unsafe"
)

//go:embed connected.ps1
var enumerate string

type platform struct{}

var ps struct {
	cmd *exec.Cmd
	in  io.WriteCloser
	out *bufio.Reader
}

func (platform) devices() ([]Device, error) {
	if ps.cmd == nil {
		cmd := exec.Command(filepath.Join(os.Getenv("SystemRoot"), "System32", "WindowsPowerShell", "v1.0", "powershell.exe"), "-NoLogo", "-NoProfile", "-NonInteractive", "-Command", enumerate)
		cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
		cmd.Stderr = os.Stderr
		input, e := cmd.StdinPipe()
		if e != nil {
			return nil, e
		}
		output, e := cmd.StdoutPipe()
		if e != nil {
			return nil, e
		}
		if e = cmd.Start(); e != nil {
			return nil, e
		}
		ps.cmd = cmd
		ps.in = input
		ps.out = bufio.NewReader(output)
	}
	_, err := fmt.Fprintln(ps.in, "list")
	var line []byte
	if err == nil {
		line, err = ps.out.ReadBytes('\n')
	}
	var devices []Device
	if err != nil || json.Unmarshal(line, &devices) != nil {
		ps.in.Close()
		ps.cmd.Process.Kill()
		ps.cmd.Wait()
		ps.cmd = nil
		return nil, errors.New("Windows Bluetooth enumeration failed")
	}
	for i, d := range devices {
		id := digest(d.ID)
		devices[i] = Device{id, clean(d.Name) + " · " + id[:6]}
	}
	return devices, nil
}

var systemDir = filepath.Join(os.Getenv("SystemRoot"), "System32")
var dx = syscall.NewLazyDLL(filepath.Join(systemDir, "dxva2.dll"))
var user = syscall.NewLazyDLL(filepath.Join(systemDir, "user32.dll"))

type physical struct {
	handle      uintptr
	description [128]uint16
}
type monitorInfo struct {
	size  uint32
	rect  [8]int32
	flags uint32
	name  [32]uint16
}
type displayDevice struct {
	size        uint32
	name        [32]uint16
	description [128]uint16
	flags       uint32
	id, key     [128]uint16
}
type winMonitor struct {
	Screen
	handle uintptr
}

// Display enumeration and all DDC work run on the single command loop.
var found []winMonitor
var callback = syscall.NewCallback(func(h, dc, rect, data uintptr) uintptr {
	var info monitorInfo
	info.size = uint32(unsafe.Sizeof(info))
	if ok, _, _ := user.NewProc("GetMonitorInfoW").Call(h, uintptr(unsafe.Pointer(&info))); ok == 0 {
		return 1
	}
	var dev, extra displayDevice
	dev.size = uint32(unsafe.Sizeof(dev))
	extra.size = dev.size
	enum := user.NewProc("EnumDisplayDevicesW")
	if ok, _, _ := enum.Call(uintptr(unsafe.Pointer(&info.name[0])), 0, uintptr(unsafe.Pointer(&dev)), 1); ok == 0 {
		return 1
	}
	if ok, _, _ := enum.Call(uintptr(unsafe.Pointer(&info.name[0])), 1, uintptr(unsafe.Pointer(&extra)), 1); ok != 0 {
		return 1
	}
	path := strings.ToUpper(syscall.UTF16ToString(dev.id[:]))
	if path == "" || strings.Contains(path, "#GSM787E#") {
		return 1
	}
	var n uint32
	if ok, _, _ := dx.NewProc("GetNumberOfPhysicalMonitorsFromHMONITOR").Call(h, uintptr(unsafe.Pointer(&n))); ok == 0 || n != 1 {
		return 1
	}
	var mon physical
	if ok, _, _ := dx.NewProc("GetPhysicalMonitorsFromHMONITOR").Call(h, 1, uintptr(unsafe.Pointer(&mon))); ok == 0 {
		return 1
	}
	name := syscall.UTF16ToString(mon.description[:]) + " " + syscall.UTF16ToString(info.name[:])
	found = append(found, winMonitor{Screen{digest(path), name}, mon.handle})
	return 1
})

func (platform) screens() ([]Screen, error) {
	var result []Screen
	err := visit("", func(m winMonitor) error { result = append(result, m.Screen); return nil })
	return result, err
}
func visit(id string, fn func(winMonitor) error) error {
	defer func() {
		for _, m := range found {
			dx.NewProc("DestroyPhysicalMonitor").Call(m.handle)
		}
		found = nil
	}()
	if ok, _, _ := user.NewProc("EnumDisplayMonitors").Call(0, 0, callback, 0); ok == 0 {
		return errors.New("Windows display enumeration failed")
	}
	var matches []winMonitor
	for _, m := range found {
		if id == "" || id == m.ID {
			matches = append(matches, m)
		}
	}
	if id != "" && len(matches) != 1 {
		return errors.New("display missing or ambiguous")
	}
	for _, m := range matches {
		if err := fn(m); err != nil {
			return err
		}
	}
	return nil
}
func current(h uintptr) (int, error) {
	var n, max uint32
	ok, _, _ := dx.NewProc("GetVCPFeatureAndVCPFeatureReply").Call(h, 0x60, 0, uintptr(unsafe.Pointer(&n)), uintptr(unsafe.Pointer(&max)))
	if ok == 0 || n > 255 {
		return 0, errors.New("cannot read input. Check DDC/CI")
	}
	return int(n), nil
}
func (platform) read(id string) (Reading, error) {
	var r Reading
	err := visit(id, func(m winMonitor) error {
		var size uint32
		if ok, _, _ := dx.NewProc("GetCapabilitiesStringLength").Call(m.handle, uintptr(unsafe.Pointer(&size))); ok == 0 || size < 2 || size > 65536 {
			return unsupported
		}
		b := make([]byte, size)
		if ok, _, _ := dx.NewProc("CapabilitiesRequestAndCapabilitiesReply").Call(m.handle, uintptr(unsafe.Pointer(&b[0])), uintptr(size)); ok == 0 {
			return unsupported
		}
		r.Caps = strings.TrimRight(string(b), "\x00")
		v, err := current(m.handle)
		r.Current = v
		return err
	})
	return r, err
}
func (platform) set(id string, from, to int) error {
	return visit(id, func(m winMonitor) error {
		v, err := current(m.handle)
		if err != nil {
			return err
		}
		if v != from {
			return errors.New("input changed before write")
		}
		if ok, _, _ := dx.NewProc("SetVCPFeature").Call(m.handle, 0x60, uintptr(to)); ok == 0 {
			return errors.New("Windows rejected the input request")
		}
		return nil
	})
}
