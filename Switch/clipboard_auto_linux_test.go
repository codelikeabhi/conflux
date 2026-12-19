package main

import (
	"context"
	"os"
	"strings"
	"testing"
	"time"
)

func TestClipboardPrivateConfig(t *testing.T) {
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())
	path, unit, err := clipPaths()
	if err != nil {
		t.Fatal(err)
	}
	if err = storePrivate(path, []byte(`{"Host":"mac.local"}`)); err != nil {
		t.Fatal(err)
	}
	if p, e := loadClip(path); e != nil || p.Host != "mac.local" {
		t.Fatal("failed round trip")
	}
	if savedTransferHost() != "mac.local" {
		t.Fatal("missing private host suggestion")
	}
	if err = os.Chmod(path, 0644); err != nil {
		t.Fatal(err)
	}
	if _, e := loadClip(path); e == nil {
		t.Fatal("read unprotected credentials")
	}
	if savedTransferHost() != "" {
		t.Fatal("used insecure host suggestion")
	}
	if err = storePrivate(unit, []byte("other unit")); err != nil {
		t.Fatal(err)
	}
	if manageClip("forget") == nil {
		t.Fatal("changed unrelated service")
	}
	if _, err = os.Stat(path); err != nil {
		t.Fatal(err)
	}
}

func TestClipboardLoginUnit(t *testing.T) {
	for _, p := range []string{"", "bin/Conflux", "/bin/path\nMore"} {
		if _, err := unitContents(p); err == nil {
			t.Fatal("accepted unsafe executable path")
		}
	}
	s, err := unitContents("/home/test User/%h/$HOME/conflux-switch")
	if err != nil || !strings.Contains(s, `ExecStart="/home/test User/%%h/$$HOME/conflux-switch" clipboard run`) || !strings.Contains(s, "WantedBy=graphical-session.target") || !strings.Contains(s, "PartOf=graphical-session.target") {
		t.Fatal(s, err)
	}
	for i, n := range []int{1, 2, 4, 8, 15, 15} {
		if retryDelay(i) != time.Duration(n)*time.Second {
			t.Fatal(i)
		}
	}
}

func TestClipboardLateDesktop(t *testing.T) {
	for _, key := range []string{"DISPLAY", "WAYLAND_DISPLAY", "XAUTHORITY", "CONFLUX_OTHER"} {
		t.Setenv(key, "")
	}
	calls := 0
	err := waitForDesktop(context.Background(), func() []string {
		calls++
		if calls < 3 {
			return nil
		}
		return []string{"CONFLUX_OTHER=ignored", "WAYLAND_DISPLAY=wayland-2", "DISPLAY=:1", "XAUTHORITY=/tmp/auth"}
	}, time.Millisecond)
	if err != nil || calls != 3 || os.Getenv("WAYLAND_DISPLAY") != "wayland-2" || os.Getenv("CONFLUX_OTHER") != "" || os.Getenv("XAUTHORITY") != "/tmp/auth" {
		t.Fatal("failed delayed login")
	}
	if err = waitForDesktop(context.Background(), func() []string { t.Fatal("unneeded query"); return nil }, time.Second); err != nil {
		t.Fatal(err)
	}
	t.Setenv("WAYLAND_DISPLAY", "")
	t.Setenv("DISPLAY", "")
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if waitForDesktop(ctx, func() []string { return nil }, time.Second) != context.Canceled {
		t.Fatal("cancellation ignored")
	}
}
