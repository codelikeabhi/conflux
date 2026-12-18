package main

import (
	"context"
	"errors"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"time"
	"unicode/utf16"
	"unsafe"

	"golang.org/x/sys/windows"
)

type desktopClipboard struct{}

const unicodeText = 13

var clipKernel = syscall.NewLazyDLL(filepath.Join(systemDir, "kernel32.dll"))
var moveBytes = clipKernel.NewProc("RtlMoveMemory")

func localClipboard() (desktopClipboard, error) {
	return desktopClipboard{}, user.NewProc("AddClipboardFormatListener").Find()
}

// Access only the active console session's normal interactive desktop. A
// disconnected session, secure desktop, UAC dialog or failed check pauses sync.
func windowsLocked() bool {
	var session uint32
	if windows.ProcessIdToSessionId(windows.GetCurrentProcessId(), &session) != nil || session != windows.WTSGetActiveConsoleSessionId() {
		return true
	}
	const desktopReadObjects = 1
	h, _, _ := user.NewProc("OpenInputDesktop").Call(0, 0, desktopReadObjects)
	if h == 0 {
		return true
	}
	defer user.NewProc("CloseDesktop").Call(h)
	var name [128]uint16
	var size uint32
	ok, _, _ := user.NewProc("GetUserObjectInformationW").Call(h, 2, uintptr(unsafe.Pointer(&name[0])), uintptr(unsafe.Sizeof(name)), uintptr(unsafe.Pointer(&size)))
	return ok == 0 || !strings.EqualFold(syscall.UTF16ToString(name[:]), "Default")
}

func clipWindow() (uintptr, error) {
	class, _ := syscall.UTF16PtrFromString("STATIC")
	const messageOnly = ^uintptr(2)
	w, _, err := user.NewProc("CreateWindowExW").Call(0, uintptr(unsafe.Pointer(class)), 0, 0, 0, 0, 0, 0, messageOnly, 0, 0, 0)
	if w == 0 {
		return 0, err
	}
	return w, nil
}

func (desktopClipboard) watch(ctx context.Context) (<-chan struct{}, error) {
	events := make(chan struct{}, 1)
	ready := make(chan error, 1)
	go func() {
		runtime.LockOSThread()
		defer runtime.UnlockOSThread()
		defer close(events)
		w, err := clipWindow()
		if err != nil {
			ready <- err
			return
		}
		defer user.NewProc("DestroyWindow").Call(w)
		if ok, _, err := user.NewProc("AddClipboardFormatListener").Call(w); ok == 0 {
			ready <- err
			return
		}
		defer user.NewProc("RemoveClipboardFormatListener").Call(w)
		stop := context.AfterFunc(ctx, func() { user.NewProc("PostMessageW").Call(w, 0x10, 0, 0) })
		defer stop()
		ready <- nil
		var msg struct {
			window         uintptr
			message        uint32
			wParam, lParam uintptr
			timestamp      uint32
			x, y           int32
			private        uint32
		}
		for ctx.Err() == nil {
			result, _, _ := user.NewProc("GetMessageW").Call(uintptr(unsafe.Pointer(&msg)), w, 0, 0)
			if int32(result) <= 0 || msg.message == 0x10 {
				return
			}
			if msg.message == 0x31d { // WM_CLIPBOARDUPDATE
				select {
				case events <- struct{}{}:
				default:
				}
			} else {
				user.NewProc("DispatchMessageW").Call(uintptr(unsafe.Pointer(&msg)))
			}
		}
	}()
	return events, <-ready
}

func withClipboard(ctx context.Context, fn func() error) error {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	w, err := clipWindow()
	if err != nil {
		return err
	}
	defer user.NewProc("DestroyWindow").Call(w)
	for i := 0; i < 10; i++ {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if ok, _, _ := user.NewProc("OpenClipboard").Call(w); ok != 0 {
			defer user.NewProc("CloseClipboard").Call()
			if windowsLocked() {
				return errors.New("desktop locked")
			}
			return fn()
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(20 * time.Millisecond):
		}
	}
	return errors.New("Windows clipboard busy")
}

// Do not forward items marked private, excluded from clipboard history or
// excluded from roaming. Some password managers use their own marker.
func privateFormat(name string) bool {
	lower := strings.ToLower(name)
	for _, marker := range []string{"excludeclipboardcontentfrommonitorprocessing", "canincludeinclipboardhistory", "canuploadtocloudclipboard", "clipboard viewer ignore", "password", "secret", "sensitive", "confidential", "concealed", "keepass", "bitwarden", "dashlane"} {
		if strings.Contains(lower, marker) {
			return true
		}
	}
	return false
}

func canShareText() bool {
	available, _, _ := user.NewProc("IsClipboardFormatAvailable").Call(unicodeText)
	if available == 0 {
		return false
	}
	var format uintptr
	for n := 0; n < 256; n++ {
		next, _, err := user.NewProc("EnumClipboardFormats").Call(format)
		if next == 0 {
			return err == syscall.Errno(0)
		}
		format = next
		if format == 15 || format >= 0x200 && format <= 0x3ff {
			return false
		} // file drop or private formats
		if format >= 0xc000 {
			var name [256]uint16
			length, _, _ := user.NewProc("GetClipboardFormatNameW").Call(format, uintptr(unsafe.Pointer(&name[0])), uintptr(len(name)))
			if length == 0 || privateFormat(syscall.UTF16ToString(name[:length])) {
				return false
			}
		}
	}
	return false
}

func clipUTF8(units []uint16) []byte {
	for i, n := range units {
		if n == 0 {
			b := []byte(string(utf16.Decode(units[:i])))
			if validText(b) {
				return b
			}
			return nil
		}
		if utf16.IsSurrogate(rune(n)) {
			if n < 0xdc00 && (i+1 >= len(units) || units[i+1] < 0xdc00 || units[i+1] >= 0xe000) {
				return nil
			}
			if n >= 0xdc00 && (i == 0 || units[i-1] < 0xd800 || units[i-1] >= 0xdc00) {
				return nil
			}
		}
	}
	return nil
}

func (desktopClipboard) read(ctx context.Context) ([]byte, error) {
	var b []byte
	err := withClipboard(ctx, func() error {
		if !canShareText() {
			return nil
		}
		h, _, _ := user.NewProc("GetClipboardData").Call(unicodeText)
		if h == 0 {
			return errors.New("cannot read Windows clipboard")
		}
		size, _, _ := clipKernel.NewProc("GlobalSize").Call(h)
		if size < 2 || size > 2*(maxText+16) {
			return nil
		}
		ptr, _, err := clipKernel.NewProc("GlobalLock").Call(h)
		if ptr == 0 {
			return err
		}
		defer clipKernel.NewProc("GlobalUnlock").Call(h)
		units := make([]uint16, size/2)
		defer clear(units)
		moveBytes.Call(uintptr(unsafe.Pointer(&units[0])), ptr, uintptr(len(units)*2))
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if !windowsLocked() {
			b = clipUTF8(units)
		}
		return nil
	})
	return b, err
}

func (desktopClipboard) write(ctx context.Context, b []byte) error {
	if !validText(b) {
		return errClip
	}
	units, err := syscall.UTF16FromString(string(b))
	if err != nil {
		return errClip
	}
	defer clear(units)
	return withClipboard(ctx, func() error {
		size := uintptr(len(units) * 2)
		h, _, err := clipKernel.NewProc("GlobalAlloc").Call(0x42, size) // movable, zeroed
		if h == 0 {
			return err
		}
		owned := true
		defer func() {
			if owned {
				clipKernel.NewProc("GlobalFree").Call(h)
			}
		}()
		ptr, _, err := clipKernel.NewProc("GlobalLock").Call(h)
		if ptr == 0 {
			return err
		}
		moveBytes.Call(ptr, uintptr(unsafe.Pointer(&units[0])), size)
		clipKernel.NewProc("GlobalUnlock").Call(h)
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if ok, _, err := user.NewProc("EmptyClipboard").Call(); ok == 0 {
			return err
		}
		if ok, _, err := user.NewProc("SetClipboardData").Call(unicodeText, h); ok == 0 {
			return err
		}
		owned = false // ownership transferred to Windows
		return nil
	})
}
