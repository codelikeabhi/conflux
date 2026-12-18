package main

import (
	"golang.org/x/sys/windows"
	"syscall"
	"unsafe"
)

func restoreAvailable() bool { return true }

var restoreKey, _ = syscall.UTF16PtrFromString("Conflux.Layout.Instance")

func ordinaryWindow(w uintptr) bool {
	if w == 0 || !windows.IsWindowVisible(windows.HWND(w)) {
		return false
	}
	for _, check := range []string{"IsIconic", "IsZoomed"} {
		if v, _, _ := user.NewProc(check).Call(w); v != 0 {
			return false
		}
	}
	if owner, _, _ := user.NewProc("GetWindow").Call(w, 4); owner != 0 {
		return false
	}
	style, _, _ := user.NewProc("GetWindowLongW").Call(w, uintptr(0xfffffff0))
	if style&0x00c00000 != 0x00c00000 {
		return false
	} // WS_CAPTION
	ex, _, _ := user.NewProc("GetWindowLongW").Call(w, uintptr(0xffffffec))
	if ex&0x08000080 != 0 {
		return false
	}
	var cloaked uint32
	return windows.DwmGetWindowAttribute(windows.HWND(w), 14, unsafe.Pointer(&cloaked), 4) == nil && cloaked == 0
}
func winBounds(w uintptr) windowBounds {
	var r [4]int32
	if ok, _, _ := user.NewProc("GetWindowRect").Call(w, uintptr(unsafe.Pointer(&r[0]))); ok == 0 {
		return windowBounds{}
	}
	return windowBounds{int(r[0]), int(r[1]), int(r[2] - r[0]), int(r[3] - r[1])}
}
func captureWindows(token uint32) []savedWindow {
	if windowsLocked() {
		return nil
	}
	var out []savedWindow
	w, _, _ := user.NewProc("GetTopWindow").Call(0)
	for n := 0; w != 0 && n < 512 && len(out) < maxRestoreWindows; n++ {
		if ordinaryWindow(w) {
			b := winBounds(w)
			if b.valid() {
				if ok, _, _ := user.NewProc("SetPropW").Call(w, uintptr(unsafe.Pointer(restoreKey)), uintptr(token)); ok != 0 {
					out = append(out, savedWindow{uint64(w), b})
				}
			}
		}
		w, _, _ = user.NewProc("GetWindow").Call(w, 2)
	}
	return out
}

func restoreWindows(s restoreSnapshot) {
	if windowsLocked() {
		return
	}
	for _, item := range s.Windows {
		w, b := uintptr(item.ID), item.Bounds
		prop, _, _ := user.NewProc("GetPropW").Call(w, uintptr(unsafe.Pointer(restoreKey)))
		if prop != uintptr(s.Token) {
			continue
		}
		user.NewProc("RemovePropW").Call(w, uintptr(unsafe.Pointer(restoreKey)))
		if !ordinaryWindow(w) || winBounds(w) == b {
			continue
		}
		r := [4]int32{int32(b.X), int32(b.Y), int32(b.X + b.W), int32(b.Y + b.H)}
		h, _, _ := user.NewProc("MonitorFromRect").Call(uintptr(unsafe.Pointer(&r[0])), 0)
		var info monitorInfo
		info.size = uint32(unsafe.Sizeof(info))
		if h == 0 {
			continue
		}
		if ok, _, _ := user.NewProc("GetMonitorInfoW").Call(h, uintptr(unsafe.Pointer(&info))); ok == 0 {
			continue
		}
		a := info.rect
		if !b.fits(windowBounds{int(a[4]), int(a[5]), int(a[6] - a[4]), int(a[7] - a[5])}) {
			continue
		}
		user.NewProc("SetWindowPos").Call(w, 0, uintptr(b.X), uintptr(b.Y), uintptr(b.W), uintptr(b.H), 0x4014)
	}
}
