package main

import (
	"bytes"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestWindowGeometry(t *testing.T) {
	desktop := windowBounds{-1920, 0, 1920, 1080}
	for _, tc := range []struct {
		b  windowBounds
		ok bool
	}{
		{windowBounds{-1500, 90, 800, 640}, true},
		{windowBounds{-1928, -8, 1936, 1096}, true},
		{windowBounds{0, 90, 800, 640}, false},
		{windowBounds{-1500, -200, 800, 640}, false},
		{windowBounds{-1500, 90, 0, 640}, false},
		{windowBounds{-1500, 90, 800, -5}, false},
		{windowBounds{-1500, 90, 9000000, 640}, false},
	} {
		if tc.b.fits(desktop) != tc.ok {
			t.Fatal(tc)
		}
	}
}
func TestRestorationOneShot(t *testing.T) {
	path := filepath.Join(t.TempDir(), "restore.json")
	s := restoreSnapshot{time.Now(), 22, []savedWindow{{42, windowBounds{100, 110, 640, 480}}}}
	if err := storeRestoration(path, s); err != nil {
		t.Fatal(err)
	}
	raw, err := os.ReadFile(path)
	if err != nil || bytes.Contains(raw, []byte("Title")) {
		t.Fatal(err)
	}
	got := takeRestoration(path)
	if !got.valid(time.Now()) || got.Windows[0] != s.Windows[0] {
		t.Fatal(got)
	}
	if takeRestoration(path).valid(time.Now()) {
		t.Fatal("replay")
	}
	if s.valid(s.Created.Add(9*time.Hour)) || s.valid(s.Created.Add(-time.Second)) {
		t.Fatal("stale or future snapshot")
	}
	s.Windows = append(s.Windows, s.Windows[0])
	if s.valid(time.Now()) {
		t.Fatal("duplicate ID")
	}
}
