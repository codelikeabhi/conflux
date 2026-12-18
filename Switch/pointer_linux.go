package main

import (
	"bufio"
	"context"
	"errors"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"
)

// GTK owns the visible foreground window. Only local widget signals produce
// mouse deltas. A short edge glide gives Wayland users a way to travel beyond
// the local screen without grabbing the pointer or requesting global input.
const pointerPad = `
import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
from gi.repository import Gtk, Gdk, GLib

window = Gtk.Window(title='Conflux — Sharing Mouse')
window.set_default_size(760, 480)
window.set_border_width(0)
pad = Gtk.EventBox()
pad.add(Gtk.Label(label='Conflux · Sharing Mouse\n\nMove to an edge to keep moving.\nPress Escape or both mouse buttons to stop.', justify=Gtk.Justification.CENTER))
window.add(pad)
pad.add_events(Gdk.EventMask.POINTER_MOTION_MASK | Gdk.EventMask.BUTTON_PRESS_MASK |
               Gdk.EventMask.BUTTON_RELEASE_MASK | Gdk.EventMask.SCROLL_MASK |
               Gdk.EventMask.SMOOTH_SCROLL_MASK | Gdk.EventMask.LEAVE_NOTIFY_MASK)
previous = None
glide = (0, 0)
buttons = set()

def stop(*args):
    Gtk.main_quit()
    return True

def leave(*args):
    global previous, glide
    previous = None
    glide = (0, 0)
    if buttons:
        stop()

def edge(pos, size):
    return -12 if pos < 4 else 12 if pos >= size - 4 else 0

def tick():
    if window.is_active() and glide != (0, 0):
        print('move', *glide)
    return True

def motion(widget, event):
    global previous, glide
    if not window.is_active():
        return
    x, y = round(event.x), round(event.y)
    if previous is not None:
        print('move', x - previous[0], y - previous[1])
    previous = (x, y)
    glide = (edge(x, widget.get_allocated_width()), edge(y, widget.get_allocated_height()))

def button(widget, event):
    if not window.is_active():
        return
    n = {1:1, 2:2, 3:3, 8:4, 9:5}.get(event.button)
    if n is None:
        return
    if event.type == Gdk.EventType.BUTTON_PRESS:
        buttons.add(n)
        if 1 in buttons and 3 in buttons:
            return stop()
        print('down', n)
    elif n in buttons:
        buttons.discard(n)
        print('up', n)

def scroll(widget, event):
    if not window.is_active():
        return
    ok, dx, dy = event.get_scroll_deltas()
    if not ok:
        D = Gdk.ScrollDirection
        dx, dy = {D.UP:(0,-1), D.DOWN:(0,1), D.LEFT:(-1,0), D.RIGHT:(1,0)}.get(event.direction,(0,0))
    print('scroll', round(-120 * dx), round(-120 * dy))

pad.connect('motion-notify-event', motion)
pad.connect('leave-notify-event', leave)
pad.connect('button-press-event', button)
pad.connect('button-release-event', button)
pad.connect('scroll-event', scroll)
window.connect('destroy', stop)
window.connect('focus-out-event', stop)
window.connect('key-press-event', lambda _, e: stop() if e.keyval == Gdk.KEY_Escape else False)
window.fullscreen()
window.show_all()
window.present()
GLib.timeout_add(16, tick)
Gtk.main()
`

func parsePadEvent(line string) (pointerEvent, error) {
	v := strings.Fields(line)
	if len(v) == 2 && (v[0] == "down" || v[0] == "up") {
		n, err := strconv.Atoi(v[1])
		if err == nil && n >= 1 && n <= 5 {
			return pointerEvent{kind: v[0], button: byte(n)}, nil
		}
	}
	if len(v) == 3 && (v[0] == "move" || v[0] == "scroll") {
		x, e1 := strconv.ParseInt(v[1], 10, 32)
		y, e2 := strconv.ParseInt(v[2], 10, 32)
		if e1 == nil && e2 == nil {
			return pointerEvent{kind: v[0], x: int(x), y: int(y)}, nil
		}
	}
	return pointerEvent{}, errPointerFrame
}

func (platform) sharePointer(ctx context.Context, events chan<- pointerEvent) error {
	if os.Getenv("DISPLAY") == "" && os.Getenv("WAYLAND_DISPLAY") == "" {
		return errors.New("open a graphical desktop to share your mouse")
	}
	child, stop := context.WithCancel(ctx)
	defer stop()
	cmd := exec.CommandContext(child, "/usr/bin/python3", "-I", "-u", "-c", pointerPad)
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	unavailable := errors.New("could not open the mouse window. Check Python 3, PyGObject, GTK 3 and your display")
	if err := cmd.Start(); err != nil {
		return unavailable
	}
	input := bufio.NewScanner(stdout)
	for input.Scan() {
		event, err := parsePadEvent(input.Text())
		if err != nil {
			stop()
			cmd.Wait()
			return err
		}
		select {
		case <-ctx.Done():
			stop()
			cmd.Wait()
			return nil
		case events <- event:
		case <-time.After(250 * time.Millisecond):
			stop()
			cmd.Wait()
			return errors.New("pointer connection stalled")
		}
	}
	err = cmd.Wait()
	if ctx.Err() != nil {
		return nil
	}
	if err != nil || input.Err() != nil {
		return unavailable
	}
	return nil
}
