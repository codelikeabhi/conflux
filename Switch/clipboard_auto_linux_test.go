package main

import (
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
	if err = os.Chmod(path, 0644); err != nil {
		t.Fatal(err)
	}
	if _, e := loadClip(path); e == nil {
		t.Fatal("read unprotected credentials")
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
