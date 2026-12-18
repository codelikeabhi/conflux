package main

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"
)

func restoreAvailable() bool {
	if os.Getenv("DISPLAY") == "" || os.Getenv("WAYLAND_DISPLAY") != "" || !strings.EqualFold(os.Getenv("XDG_SESSION_TYPE"), "x11") {
		return false
	}
	for _, cmd := range []string{"xprop", "xdotool", "wmctrl"} {
		if _, err := exec.LookPath(cmd); err != nil {
			return false
		}
	}
	return true
}

const restoreAtom = "_CONFLUX_RESTORE_TOKEN"

func xcall(ctx context.Context, name string, args ...string) (string, bool) {
	cmd := exec.CommandContext(ctx, name, args...)
	cmd.Env = append(os.Environ(), "LC_ALL=C")
	out, err := cmd.Output()
	return strings.TrimSpace(string(out)), err == nil && len(out) < 65536
}

func xproperties(s string) map[string]string {
	m := map[string]string{}
	for _, line := range strings.Split(s, "\n") {
		key, value, ok := strings.Cut(line, " = ")
		if ok {
			key, _, _ = strings.Cut(key, "(")
			m[key] = value
		}
	}
	return m
}

func desktopArea(ctx context.Context) (string, windowBounds) {
	s, ok := xcall(ctx, "xprop", "-root", "_NET_CURRENT_DESKTOP", "_NET_WORKAREA")
	if !ok {
		return "", windowBounds{}
	}
	props := xproperties(s)
	id := props["_NET_CURRENT_DESKTOP"]
	i, err := strconv.Atoi(id)
	fields := strings.Split(props["_NET_WORKAREA"], ",")
	if err != nil || i < 0 || i >= len(fields)/4 {
		return "", windowBounds{}
	}
	n := [4]int{}
	for j := range n {
		n[j], err = strconv.Atoi(strings.TrimSpace(fields[i*4+j]))
		if err != nil {
			return "", windowBounds{}
		}
	}
	return id, windowBounds{n[0], n[1], n[2], n[3]}
}

func xordinary(ctx context.Context, id, desktop, token string) bool {
	s, ok := xcall(ctx, "xprop", "-id", id, "_NET_WM_WINDOW_TYPE", "_NET_WM_STATE", "_NET_WM_DESKTOP", "WM_STATE", restoreAtom)
	if !ok {
		return false
	}
	props := xproperties(s)
	if props["_NET_WM_DESKTOP"] != desktop || props["_NET_WM_WINDOW_TYPE"] != "_NET_WM_WINDOW_TYPE_NORMAL" || !strings.Contains(s, "window state: Normal") {
		return false
	}
	for _, state := range []string{"MAXIMIZED", "FULLSCREEN", "HIDDEN", "SHADED"} {
		if strings.Contains(props["_NET_WM_STATE"], state) {
			return false
		}
	}
	return token == "" || props[restoreAtom] == token
}

func xbounds(ctx context.Context, id string) windowBounds {
	s, ok := xcall(ctx, "xdotool", "getwindowgeometry", "--shell", id)
	if !ok {
		return windowBounds{}
	}
	fields := map[string]int{}
	for _, line := range strings.Split(s, "\n") {
		k, v, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		n, err := strconv.Atoi(v)
		if err != nil {
			return windowBounds{}
		}
		fields[k] = n
	}
	if _, ok := fields["X"]; !ok {
		return windowBounds{}
	}
	if _, ok := fields["Y"]; !ok {
		return windowBounds{}
	}
	return windowBounds{fields["X"], fields["Y"], fields["WIDTH"], fields["HEIGHT"]}
}

func captureWindows(token uint32) []savedWindow {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	desk, area := desktopArea(ctx)
	if desk == "" || !area.valid() {
		return nil
	}
	raw, ok := xcall(ctx, "xprop", "-root", "_NET_CLIENT_LIST_STACKING")
	if !ok {
		return nil
	}
	var out []savedWindow
	for _, item := range strings.Fields(raw) {
		if !strings.HasPrefix(item, "0x") {
			continue
		}
		n, err := strconv.ParseUint(strings.TrimSuffix(item, ","), 0, 32)
		if err != nil || n == 0 {
			continue
		}
		if ctx.Err() != nil || len(out) == maxRestoreWindows {
			break
		}
		id := fmt.Sprintf("0x%x", n)
		if !xordinary(ctx, id, desk, "") {
			continue
		}
		b := xbounds(ctx, id)
		if !b.fits(area) {
			continue
		}
		if _, ok := xcall(ctx, "xprop", "-id", id, "-f", restoreAtom, "32c", "-set", restoreAtom, strconv.FormatUint(uint64(token), 10)); ok {
			out = append(out, savedWindow{n, b})
		}
	}
	return out
}

func restoreWindows(s restoreSnapshot) {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	desk, area := desktopArea(ctx)
	if desk == "" || !area.valid() {
		return
	}
	token := strconv.FormatUint(uint64(s.Token), 10)
	for _, item := range s.Windows {
		if ctx.Err() != nil {
			return
		}
		id := fmt.Sprintf("0x%x", item.ID)
		b := item.Bounds
		if !b.fits(area) || !xordinary(ctx, id, desk, token) {
			continue
		}
		xcall(ctx, "xprop", "-id", id, "-remove", restoreAtom)
		if xbounds(ctx, id) != b {
			xcall(ctx, "wmctrl", "-ir", id, "-e", fmt.Sprintf("0,%d,%d,%d,%d", b.X, b.Y, b.W, b.H))
		}
	}
}
