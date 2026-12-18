package main

import (
	"errors"
	"path/filepath"
	"runtime"
	"syscall"
	"unsafe"

	"golang.org/x/sys/windows"
)

// Win32 layouts for WNDCLASSW and NOTIFYICONDATAW on x64 and ARM64.
type trayClass struct {
	style                              uint32
	callback                           uintptr
	classExtra, windowExtra            int32
	instance, icon, cursor, background uintptr
	menuName, className                *uint16
}

type trayData struct {
	size                uint32
	window              uintptr
	id, flags, callback uint32
	icon                uintptr
	tip                 [128]uint16
	state, mask         uint32
	info                [256]uint16
	version             uint32
	title               [64]uint16
	infoFlags           uint32
	guid                windows.GUID
	balloonIcon         uintptr
}

const trayMessage = 0x8001

var trayOwner *trayMenu
var trayCallback = syscall.NewCallback(func(hwnd, msg, wp, lp uintptr) uintptr {
	const (
		wmLeftUp  = 0x202
		wmRightUp = 0x205
		wmClose   = 0x10
	)
	if msg == trayMessage && (lp == wmLeftUp || lp == wmRightUp) {
		showPopup(hwnd, trayOwner)
		return 0
	}
	if msg == wmClose {
		user.NewProc("PostQuitMessage").Call(0)
		return 0
	}
	v, _, _ := user.NewProc("DefWindowProcW").Call(hwnd, msg, wp, lp)
	return v
})

func showPopup(hwnd uintptr, m *trayMenu) {
	menu, _, _ := user.NewProc("CreatePopupMenu").Call()
	if menu == 0 {
		return
	}
	defer user.NewProc("DestroyMenu").Call(menu)
	add := func(id int, label string, disabled bool) {
		flags := uintptr(0)
		if disabled {
			flags = 1
		}
		text, _ := syscall.UTF16PtrFromString(label)
		user.NewProc("AppendMenuW").Call(menu, flags, uintptr(id), uintptr(unsafe.Pointer(text)))
	}
	status, busy := m.state()
	add(0, status, true)
	for i, item := range m.items {
		add(i+1, item.title, busy)
	}
	var pt struct{ x, y int32 }
	user.NewProc("GetCursorPos").Call(uintptr(unsafe.Pointer(&pt)))
	user.NewProc("SetForegroundWindow").Call(hwnd)
	id, _, _ := user.NewProc("TrackPopupMenu").Call(menu, 0x102, uintptr(pt.x), uintptr(pt.y), 0, hwnd, 0)
	user.NewProc("PostMessageW").Call(hwnd, 0, 0, 0)
	m.choose(int(id), func() {})
	select {
	case <-m.quit:
		user.NewProc("PostQuitMessage").Call(0)
	default:
	}
}

func (platform) tray(m *trayMenu) error {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	trayOwner = m
	defer func() { trayOwner = nil }()
	instance, _, _ := syscall.NewLazyDLL(filepath.Join(systemDir, "kernel32.dll")).NewProc("GetModuleHandleW").Call(0)
	name, _ := syscall.UTF16PtrFromString("ConfluxTray")
	class := trayClass{callback: trayCallback, instance: instance, className: name}
	atom, _, err := user.NewProc("RegisterClassW").Call(uintptr(unsafe.Pointer(&class)))
	if atom == 0 {
		return err
	}
	defer user.NewProc("UnregisterClassW").Call(atom, instance)
	window, _, err := user.NewProc("CreateWindowExW").Call(0, atom, 0, 0, 0, 0, 0, 0, 0, 0, instance, 0)
	if window == 0 {
		return err
	}
	defer user.NewProc("DestroyWindow").Call(window)
	icon, _, err := user.NewProc("CreateIconFromResourceEx").Call(uintptr(unsafe.Pointer(&trayIcon[0])), uintptr(len(trayIcon)), 1, 0x30000, 0, 0, 0)
	if icon == 0 {
		return err
	}
	defer user.NewProc("DestroyIcon").Call(icon)
	data := trayData{window: window, id: 1, flags: 7, callback: trayMessage, icon: icon}
	data.size = uint32(unsafe.Sizeof(data))
	copy(data.tip[:], syscall.StringToUTF16("Conflux"))
	notify := syscall.NewLazyDLL(filepath.Join(systemDir, "shell32.dll")).NewProc("Shell_NotifyIconW")
	if ok, _, _ := notify.Call(0, uintptr(unsafe.Pointer(&data))); ok == 0 {
		return errors.New("Windows tray unavailable, use the console menu")
	}
	defer notify.Call(2, uintptr(unsafe.Pointer(&data)))
	var msg struct {
		window         uintptr
		message        uint32
		wParam, lParam uintptr
		timestamp      uint32
		x, y           int32
		private        uint32
	}
	for {
		result, _, err := user.NewProc("GetMessageW").Call(uintptr(unsafe.Pointer(&msg)), 0, 0, 0)
		if int32(result) == -1 {
			return err
		}
		if result == 0 {
			return nil
		}
		user.NewProc("DispatchMessageW").Call(uintptr(unsafe.Pointer(&msg)))
	}
}
