package main

import (
	"context"
	"errors"
	"runtime"
	"syscall"
	"time"
	"unsafe"
)

const endPointerWindow = 0x8007

// Only messages belonging to this visible, focused window are forwarded.
// No hooks, keyboard recording, background input or desktop-wide capture.
var pointerWindowProc = syscall.NewCallback(func(hwnd, msg, wp, lp uintptr) uintptr {
	switch msg {
	case 0x08, 0x10: // WM_KILLFOCUS, WM_CLOSE
		user.NewProc("PostMessageW").Call(hwnd, endPointerWindow, 0, 0)
		return 0
	case 0x0f: // WM_PAINT
		var ps struct {
			dc              uintptr
			erase           int32
			rect            [4]int32
			restore, update int32
			reserved        [32]byte
		}
		dc, _, _ := user.NewProc("BeginPaint").Call(hwnd, uintptr(unsafe.Pointer(&ps)))
		var bounds [4]int32
		user.NewProc("GetClientRect").Call(hwnd, uintptr(unsafe.Pointer(&bounds[0])))
		label, _ := syscall.UTF16PtrFromString("Conflux  •  Sharing Mouse     |     Escape or both mouse buttons to stop")
		user.NewProc("DrawTextW").Call(dc, uintptr(unsafe.Pointer(label)), 0xffffffff, uintptr(unsafe.Pointer(&bounds[0])), 0x25)
		user.NewProc("EndPaint").Call(hwnd, uintptr(unsafe.Pointer(&ps)))
		return 0
	}
	r, _, _ := user.NewProc("DefWindowProcW").Call(hwnd, msg, wp, lp)
	return r
})

func (platform) sharePointer(ctx context.Context, events chan<- pointerEvent) error {
	if ctx.Err() != nil {
		return ctx.Err()
	}
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	instance, _, _ := syscall.NewLazyDLL(systemDir + "\\kernel32.dll").NewProc("GetModuleHandleW").Call(0)
	name, _ := syscall.UTF16PtrFromString("ConfluxPointerWindow")
	cursor, _, _ := user.NewProc("LoadCursorW").Call(0, 32512)
	class := trayClass{callback: pointerWindowProc, instance: instance, className: name, cursor: cursor, background: 6}
	atom, _, err := user.NewProc("RegisterClassW").Call(uintptr(unsafe.Pointer(&class)))
	if atom == 0 {
		return err
	}
	defer user.NewProc("UnregisterClassW").Call(atom, instance)
	title, _ := syscall.UTF16PtrFromString("Conflux — Sharing Mouse · Escape to stop")
	window, _, err := user.NewProc("CreateWindowExW").Call(0, atom, uintptr(unsafe.Pointer(title)), 0x00cf0000, 0x80000000, 0, 900, 540, 0, 0, instance, 0)
	if window == 0 {
		return err
	}
	defer user.NewProc("DestroyWindow").Call(window)
	user.NewProc("ShowWindow").Call(window, 3)
	user.NewProc("SetForegroundWindow").Call(window)
	if timer, _, err := user.NewProc("SetTimer").Call(window, 1, 100, 0); timer == 0 {
		return err
	}
	defer user.NewProc("KillTimer").Call(window, 1)
	get := user.NewProc("GetMessageW")
	foreground := user.NewProc("GetForegroundWindow")
	dispatch := user.NewProc("DispatchMessageW")
	cursorPos := user.NewProc("GetCursorPos")
	centerCursor := user.NewProc("SetCursorPos")
	var msg struct {
		window         uintptr
		message        uint32
		wParam, lParam uintptr
		timestamp      uint32
		x, y           int32
		private        uint32
	}
	var bounds [4]int32
	if ok, _, err := user.NewProc("GetClientRect").Call(window, uintptr(unsafe.Pointer(&bounds[0]))); ok == 0 {
		return err
	}
	center := [2]int32{bounds[2] / 2, bounds[3] / 2}
	if ok, _, err := user.NewProc("ClientToScreen").Call(window, uintptr(unsafe.Pointer(&center[0]))); ok == 0 {
		return err
	}
	var original [2]int32
	if ok, _, err := cursorPos.Call(uintptr(unsafe.Pointer(&original[0]))); ok == 0 {
		return err
	}
	if fg, _, _ := foreground.Call(); fg != window {
		return errors.New("Conflux could not focus the sharing window")
	}
	if ok, _, err := centerCursor.Call(uintptr(center[0]), uintptr(center[1])); ok == 0 {
		return err
	}
	defer func() {
		if fg, _, _ := foreground.Call(); fg == window {
			centerCursor.Call(uintptr(original[0]), uintptr(original[1]))
		}
	}()
	for {
		result, _, err := get.Call(uintptr(unsafe.Pointer(&msg)), 0, 0, 0)
		if int32(result) == -1 {
			return err
		}
		if result == 0 || ctx.Err() != nil {
			return nil
		}
		if fg, _, _ := foreground.Call(); fg != window {
			return nil
		}
		if msg.window != window {
			dispatch.Call(uintptr(unsafe.Pointer(&msg)))
			continue
		}
		if msg.message == endPointerWindow || msg.message == 0x10 || msg.message == 0x100 && msg.wParam == 27 {
			return nil
		}
		if msg.message >= 0x200 && msg.message <= 0x20e && msg.wParam&3 == 3 {
			return nil
		}
		var e pointerEvent
		switch msg.message {
		case 0x200: // Query once per foreground move to coalesce queued center events.
			var at [2]int32
			if ok, _, err := cursorPos.Call(uintptr(unsafe.Pointer(&at[0]))); ok == 0 {
				return err
			}
			if at == center {
				continue
			}
			e = pointerEvent{kind: "move", x: int(at[0] - center[0]), y: int(at[1] - center[1])}
			if ok, _, err := centerCursor.Call(uintptr(center[0]), uintptr(center[1])); ok == 0 {
				return err
			}
		case 0x20a:
			e = pointerEvent{kind: "scroll", y: int(int16(msg.wParam >> 16))}
		case 0x20e:
			e = pointerEvent{kind: "scroll", x: -int(int16(msg.wParam >> 16))}
		case 0x201, 0x202, 0x204, 0x205, 0x207, 0x208, 0x20b, 0x20c:
			e.kind = "down"
			if msg.message == 0x202 || msg.message == 0x205 || msg.message == 0x208 || msg.message == 0x20c {
				e.kind = "up"
			}
			switch msg.message {
			case 0x201, 0x202:
				e.button = 1
			case 0x207, 0x208:
				e.button = 2
			case 0x204, 0x205:
				e.button = 3
			default:
				e.button = 3 + byte(msg.wParam>>16)
			}
		default:
			dispatch.Call(uintptr(unsafe.Pointer(&msg)))
			continue
		}
		select {
		case events <- e:
		case <-ctx.Done():
			return nil
		case <-time.After(250 * time.Millisecond):
			return errors.New("pointer connection stalled")
		}
	}
}
