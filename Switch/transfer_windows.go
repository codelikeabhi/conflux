package main

import (
	"context"
	"fmt"
	"golang.org/x/sys/windows"
	"path/filepath"
	"strings"
	"syscall"
	"unsafe"
)

// An address hint only. Transfers always need a fresh code and two approvals.
func savedTransferHost() string {
	path, err := clipStorePath()
	if err != nil {
		return ""
	}
	saved, _, err := loadWinPair(path)
	if err != nil || !validHost(saved.Pair.Host) {
		return ""
	}
	return saved.Pair.Host
}

func transferAddress() (string, error) {
	var host string
	d := winDialog{panel: panel{"Join a Host", "Enter the address shown on the host.", nil, "Continue"}, entry: &host}
	_, err := d.open()
	return strings.TrimSpace(host), err
}

func transferPickFile() (string, error) {
	// OPENFILENAMEW, without a hook or template. Do not change the process CWD.
	type picker struct {
		size                            uint32
		owner, instance                 uintptr
		filter, custom                  *uint16
		maxCustom, index                uint32
		file                            *uint16
		maxFile                         uint32
		title                           *uint16
		maxTitle                        uint32
		dir, caption                    *uint16
		flags                           uint32
		offset, extension               uint16
		defExt                          *uint16
		param, hook, template, reserved uintptr
		reservedFlags, flagsEx          uint32
	}
	buf := make([]uint16, 32768)
	caption, err := syscall.UTF16PtrFromString(appTitle)
	if err != nil {
		return "", err
	}
	p := picker{caption: caption, file: &buf[0], maxFile: uint32(len(buf)), flags: 0x00080000 | 0x1000 | 0x800 | 0x8 | 0x02000000}
	p.size = uint32(unsafe.Sizeof(p))
	ok, _, _ := syscall.NewLazyDLL(filepath.Join(systemDir, "comdlg32.dll")).NewProc("GetOpenFileNameW").Call(uintptr(unsafe.Pointer(&p)))
	if ok == 0 {
		return "", canceled
	}
	return syscall.UTF16ToString(buf), nil
}
func transferDownloads() (string, error) {
	return windows.KnownFolderPath(windows.FOLDERID_Downloads, 0)
}
func transferWait(ctx context.Context, gui bool, text string, run func(context.Context) error) error {
	if !gui {
		fmt.Println(text + "\nCtrl+C to cancel.")
		return run(ctx)
	}
	step, cancel := context.WithCancel(ctx)
	defer cancel()
	done := make(chan struct{})
	var err error
	go func() { defer close(done); err = run(step) }()
	d := winDialog{panel: panel{title: "Send & Receive", details: text, accept: "Cancel"}, until: done, cancel: cancel}
	if _, e := d.open(); e != nil {
		cancel()
	}
	<-done
	if step.Err() != nil {
		return canceled
	}
	return err
}
