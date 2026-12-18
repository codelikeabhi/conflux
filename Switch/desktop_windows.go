package main

import (
	"runtime"
	"strings"
	"sync"
	"syscall"
	"unsafe"
)

// Native dialog templates use dialog units so Windows scales controls with
// the user's font. Standard buttons and lists provide keyboard navigation.
type dialogWords []uint16

func (d *dialogWords) dword(n uint32) { *d = append(*d, uint16(n), uint16(n>>16)) }
func (d *dialogWords) str(s string) {
	*d = append(*d, syscall.StringToUTF16(strings.ReplaceAll(s, "\x00", ""))...)
}
func (d *dialogWords) item(id, kind, x, y, w, h uint16, style uint32, title string) {
	if len(*d)%2 != 0 {
		*d = append(*d, 0)
	}
	d.dword(style | 0x50000000) // WS_VISIBLE | WS_CHILD
	d.dword(0)
	*d = append(*d, x, y, w, h, id, 0xffff, kind)
	d.str(title)
	*d = append(*d, 0)
}

type winDialog struct {
	panel
	until  <-chan struct{}
	entry  *string
	cancel func()
}

func (d winDialog) template() dialogWords {
	const (
		button = 0x80
		edit   = 0x81
		label  = 0x82
		list   = 0x83
		tab    = 0x10000
	)
	var out dialogWords
	height := uint16(175)
	if len(d.items) > 0 {
		height = uint16(130 + min(10, max(3, len(d.items)))*16)
	}
	if d.accept == "" {
		height = 257
	}
	if d.until != nil {
		height = 130
	}
	out.dword(0x80c808c0) // popup, caption, system menu, centered, set font
	out.dword(0)
	out = append(out, 0, 0, 0, 316, height, 0, 0)
	out.str(appTitle)
	out = append(out, 10)
	out.str("Segoe UI")
	var count uint16
	out.item(10, label, 14, 10, 20, 20, 3, "") // SS_ICON
	out.item(11, label, 40, 14, 260, 18, 0x80, d.title)
	count += 2
	desc := strings.ReplaceAll(d.details, "\n", "\r\n")
	if d.until != nil {
		out.item(12, label, 14, 38, 286, 61, 0x80, desc)
		count++
		if d.cancel != nil {
			out.item(2, button, 209, height-31, 93, 20, tab, d.accept)
			count++
		}
	} else {
		if d.entry != nil {
			out.item(12, label, 14, 38, 286, 43, 0x80, desc)
			out.item(14, edit, 14, 85, 288, 18, 0x00810080, *d.entry)
			count += 2
		} else if len(d.items) > 0 {
			out.item(12, label, 14, 34, 286, 48, 0x80, desc)
			out.item(13, list, 14, 84, 288, height-125, 0x00a10101, "")
			count += 2
		} else {
			out.item(12, edit, 14, 34, 288, height-76, 0x00210844, desc)
			count++
		}
		accept := d.accept
		if accept == "" {
			accept = "Done"
		}
		okStyle := uint32(tab)
		cancelStyle := uint32(tab)
		if len(d.items) == 0 && d.accept != "" && d.entry == nil {
			cancelStyle |= 1
		} else {
			okStyle |= 1
		}
		out.item(1, button, 209, height-31, 93, 20, okStyle, accept)
		count++
		if d.accept != "" {
			cancel := "Cancel"
			if d.title == "Your Desk" {
				cancel = "Quit"
			} else if d.title == "Monitor Setup" || d.title == "Background Controls" {
				cancel = "Back"
			}
			out.item(2, button, 125, height-31, 77, 20, cancelStyle, cancel)
			count++
		}
	}
	out[4] = count
	return out
}

var winDialogs sync.Map
var dialogProc = syscall.NewCallback(func(hwnd, msg, wp, lp uintptr) uintptr {
	const (
		initDialog  = 0x110
		command     = 0x111
		closeWindow = 0x10
		timer       = 0x113
	)
	end := func(result uintptr) uintptr {
		user.NewProc("EndDialog").Call(hwnd, result)
		return 1
	}
	send := user.NewProc("SendDlgItemMessageW")
	if msg == initDialog {
		raw, _ := winDialogs.Load(lp)
		d := raw.(*winDialog)
		winDialogs.Store(hwnd, d)
		icon, _, _ := user.NewProc("CreateIconFromResourceEx").Call(uintptr(unsafe.Pointer(&trayIcon[0])), uintptr(len(trayIcon)), 1, 0x30000, 32, 32, 0)
		if icon != 0 {
			send.Call(hwnd, 10, 0x170, icon, 0)
			user.NewProc("SendMessageW").Call(hwnd, 0x80, 0, icon)
		}
		if d.until != nil {
			user.NewProc("SetTimer").Call(hwnd, 1, 125, 0)
			return 1
		}
		for _, name := range d.items {
			ptr, _ := syscall.UTF16PtrFromString(name)
			send.Call(hwnd, 13, 0x180, 0, uintptr(unsafe.Pointer(ptr)))
		}
		focus := uintptr(1)
		if d.entry != nil {
			focus = 14
		} else if len(d.items) > 0 {
			focus = 13
		} else if d.accept != "" {
			focus = 2
		}
		control, _, _ := user.NewProc("GetDlgItem").Call(hwnd, focus)
		user.NewProc("SetFocus").Call(control)
		return 0
	}
	raw, found := winDialogs.Load(hwnd)
	if !found {
		return 0
	}
	d := raw.(*winDialog)
	switch msg {
	case 2: // WM_DESTROY
		winDialogs.Delete(hwnd)
		icon, _, _ := send.Call(hwnd, 10, 0x171, 0, 0)
		if icon != 0 {
			user.NewProc("DestroyIcon").Call(icon)
		}
	case timer:
		select {
		case <-d.until:
			return end(1)
		default:
		}
	case closeWindow:
		if d.cancel != nil {
			d.cancel()
		}
		if d.until == nil {
			return end(0)
		}
		return 1
	case command:
		if d.until != nil {
			if uint16(wp) == 2 && d.cancel != nil {
				d.cancel()
			}
			return 1
		}
		id := uint16(wp)
		if id == 2 {
			return end(0)
		}
		if id == 1 || id == 13 && wp>>16 == 2 {
			if d.entry != nil {
				var value [512]uint16
				user.NewProc("GetDlgItemTextW").Call(hwnd, 14, uintptr(unsafe.Pointer(&value[0])), uintptr(len(value)))
				*d.entry = strings.TrimSpace(syscall.UTF16ToString(value[:]))
			}
			if len(d.items) == 0 {
				return end(1)
			}
			row, _, _ := send.Call(hwnd, 13, 0x188, 0, 0)
			if row < uintptr(len(d.items)) {
				return end(row + 1)
			}
			return 1
		}
	}
	return 0
})

func (d *winDialog) open() (int, error) {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	template := d.template()
	id := uintptr(unsafe.Pointer(d))
	winDialogs.Store(id, d)
	defer winDialogs.Delete(id)
	result, _, err := user.NewProc("DialogBoxIndirectParamW").Call(0, uintptr(unsafe.Pointer(&template[0])), 0, dialogProc, id)
	if int(result) == -1 {
		return 0, err
	}
	if result == 0 {
		return 0, canceled
	}
	return int(result) - 1, nil
}
func (platform) show(p panel) (int, error) {
	if p.title == "Your Desk" && len(p.items) > 0 && p.items[len(p.items)-1] == "Quit Conflux" {
		p.items = p.items[:len(p.items)-1]
	}
	return (&winDialog{panel: p}).open()
}
func (platform) working(text string, task func()) {
	done := make(chan struct{})
	go func() { defer close(done); task() }()
	if !waitForProgress(done) {
		return
	}
	d := winDialog{panel: panel{title: appTitle, details: text}, until: done}
	d.open()
	<-done
}
