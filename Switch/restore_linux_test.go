package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestX11Restoration(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("HOME", dir)
	t.Setenv("XDG_CONFIG_HOME", dir)
	t.Setenv("DISPLAY", ":fake")
	t.Setenv("XDG_SESSION_TYPE", "x11")
	t.Setenv("WAYLAND_DISPLAY", "wayland-0")
	t.Setenv("PATH", dir) // Never reach real display tools.
	if restoreAvailable() {
		t.Fatal("Wayland")
	}
	t.Setenv("WAYLAND_DISPLAY", "")
	if restoreAvailable() {
		t.Fatal("missing tools")
	}
	tool := func(name, body string) {
		if err := os.WriteFile(filepath.Join(dir, name), []byte("#!/bin/sh\n"+body), 0700); err != nil {
			t.Fatal(err)
		}
	}
	tool("xprop", `case "$*" in
	"-root _NET_CURRENT_DESKTOP _NET_WORKAREA") echo '_NET_CURRENT_DESKTOP(CARDINAL) = 0'; echo '_NET_WORKAREA(CARDINAL) = 0, 0, 1920, 1080';;
	"-root _NET_CLIENT_LIST_STACKING") echo '_NET_CLIENT_LIST_STACKING(WINDOW): window id # 0x25, 0x29';;
	*"-set "*) echo "$8" > "$HOME/token";;
	*"-remove "*) :;;
	*) echo '_NET_WM_DESKTOP(CARDINAL) = 0';echo '_NET_WM_WINDOW_TYPE(ATOM) = _NET_WM_WINDOW_TYPE_NORMAL';echo 'window state: Normal';if [ -f "$HOME/token" ];then read mark <"$HOME/token";if [ "$2" = "0x25" ];then echo "_CONFLUX_RESTORE_TOKEN(CARDINAL) = $mark";fi;fi;;
	esac`)
	tool("xdotool", `echo X=${POS:-200}; echo Y=80; echo WIDTH=400; echo HEIGHT=300`)
	tool("wmctrl", `echo "$*" >> "$HOME/moves"`)
	if !restoreAvailable() || restoreEnabled() {
		t.Fatal("must opt in")
	}
	if err := toggleRestoration(); err != nil {
		t.Fatal(err)
	}
	beginRestoration(profile, "other")(nil)
	t.Setenv("POS", "500")
	beginRestoration(profile, "home")(nil)
	beginRestoration(profile, "home")(nil)
	writes, err := os.ReadFile(filepath.Join(dir, "moves"))
	if err != nil || strings.TrimSpace(string(writes)) != "-ir 0x25 -e 0,200,80,400,300" {
		t.Fatal(string(writes), err)
	}
	if err := toggleRestoration(); err != nil || restoreEnabled() {
		t.Fatal(err)
	}
}
