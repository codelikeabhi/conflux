package main

import (
	"context"
	"errors"
	"fmt"
	"runtime"
	"syscall"
	"unsafe"
)

// Hotkeys without a window belong to the registering thread.
func (platform) shortcuts(ctx context.Context, keys []binding, events chan string) error {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	const (
		modifiers = 0x0001 | 0x0002 | 0x0004 | 0x4000 // Alt, Ctrl, Shift, no repeat
		wmHotkey  = 0x0312
		wmQuit    = 0x0012
	)
	register := user.NewProc("RegisterHotKey")
	unregister := user.NewProc("UnregisterHotKey")
	for i, b := range keys {
		id := uintptr(i + 1)
		if ok, _, err := register.Call(0, id, modifiers, uintptr(b.key)); ok == 0 {
			return fmt.Errorf("Ctrl+Alt+Shift+%c unavailable (%w). Choose different digits with CONFLUX_KEYS", b.key, err)
		}
		defer unregister.Call(0, id)
	}
	// GetMessage blocks until a registered action or shutdown. Post WM_QUIT
	// on cancellation so unregister always runs on this same thread.
	thread, _, _ := syscall.NewLazyDLL(systemDir + "\\kernel32.dll").NewProc("GetCurrentThreadId").Call()
	post := user.NewProc("PostThreadMessageW")
	get := user.NewProc("GetMessageW")
	var msg struct {
		window         uintptr
		message        uint32
		wParam, lParam uintptr
		timestamp      uint32
		x, y           int32
		private        uint32
	}
	// Create the thread message queue before enabling the cancellation callback.
	user.NewProc("PeekMessageW").Call(uintptr(unsafe.Pointer(&msg)), 0, 0, 0, 0)
	stop := context.AfterFunc(ctx, func() { post.Call(thread, wmQuit, 0, 0) })
	defer stop()
	for _, b := range keys {
		fmt.Printf("%s   Ctrl+Alt+Shift+%c\n", b.title, b.key)
	}
	for {
		r, _, err := get.Call(uintptr(unsafe.Pointer(&msg)), 0, 0, 0)
		if int32(r) == -1 {
			return err
		}
		if r == 0 {
			return errors.New("keyboard shortcuts stopped")
		}
		if msg.message == wmHotkey && msg.wParam >= 1 && msg.wParam <= uintptr(len(keys)) {
			b := keys[msg.wParam-1]
			if msg.lParam>>16 == uintptr(b.key) {
				enqueue(events, b.id)
			}
		}
	}
}
