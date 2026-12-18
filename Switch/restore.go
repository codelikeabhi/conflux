package main

import (
	"crypto/rand"
	"encoding/binary"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"time"
)

type windowBounds struct{ X, Y, W, H int }
type savedWindow struct {
	ID     uint64
	Bounds windowBounds
}
type restoreSnapshot struct {
	Created time.Time
	Token   uint32
	Windows []savedWindow
}

const maxRestoreWindows = 50

func (b windowBounds) valid() bool {
	return b.W >= 64 && b.H >= 32 && b.W <= 32768 && b.H <= 32768 && b.X >= -65536 && b.X <= 65536 && b.Y >= -65536 && b.Y <= 65536
}

// Preserve the original geometry only if the title bar is still reachable.
// Never maximize, unminimize, activate or reorder windows.
func (b windowBounds) fits(area windowBounds) bool {
	return b.valid() && area.valid() && b.X >= area.X-16 && b.X+b.W <= area.X+area.W+16 && b.Y >= area.Y-8 && b.Y+b.H <= area.Y+area.H+16
}

func (s restoreSnapshot) valid(now time.Time) bool {
	age := now.Sub(s.Created)
	if age < 0 || age > 8*time.Hour || s.Token == 0 || len(s.Windows) == 0 || len(s.Windows) > maxRestoreWindows {
		return false
	}
	ids := map[uint64]bool{}
	for _, w := range s.Windows {
		if w.ID == 0 || ids[w.ID] || !w.Bounds.valid() {
			return false
		}
		ids[w.ID] = true
	}
	return true
}

func restorePaths() (string, string, error) {
	p, err := configPath()
	dir := filepath.Dir(p)
	return filepath.Join(dir, "restore.enabled"), filepath.Join(dir, "restore.json"), err
}

func restoreEnabled() bool {
	p, path, err := restorePaths()
	if err != nil {
		return false
	}
	if info, e := os.Stat(path); e == nil && time.Since(info.ModTime()) > 8*time.Hour {
		_ = os.Remove(path)
	}
	b, err := os.ReadFile(p)
	return err == nil && string(b) == "on"
}

func toggleRestoration() error {
	lock, err := acquire("display")
	if err != nil {
		return err
	}
	defer lock.Close()
	p, path, err := restorePaths()
	if err != nil {
		return err
	}
	_ = os.Remove(path)
	if restoreEnabled() {
		return os.Remove(p)
	}
	if !restoreAvailable() {
		return errors.New("window restoration requires Windows or an X11 desktop with xprop, xdotool and wmctrl")
	}
	return os.WriteFile(p, []byte("on"), 0600)
}

func storeRestoration(path string, s restoreSnapshot) error {
	f, err := os.CreateTemp(filepath.Dir(path), "restore-")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	err = json.NewEncoder(f).Encode(s)
	closeErr := f.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), path)
}

func takeRestoration(path string) restoreSnapshot {
	var s restoreSnapshot
	info, err := os.Stat(path)
	if err != nil {
		return s
	}
	defer os.Remove(path)
	if info.Size() > 16384 {
		return s
	}
	data, err := os.ReadFile(path)
	if err != nil || json.Unmarshal(data, &s) != nil || !s.valid(time.Now()) {
		return restoreSnapshot{}
	}
	return s
}

// Called under the same display lock as the preset. A failed switch must
// never move windows. A saved snapshot is consumed on its first return.
func beginRestoration(p Profile, cmd string) func(error) {
	noop := func(error) {}
	if !p.Verified || !p.valid() || p.Other == 0 || !restoreEnabled() {
		return noop
	}
	_, path, err := restorePaths()
	if err != nil {
		return noop
	}
	if cmd != "home" && cmd != "other" || !restoreAvailable() {
		_ = os.Remove(path)
		return noop
	}
	if cmd == "home" {
		s := takeRestoration(path)
		return func(err error) {
			if err == nil && s.valid(time.Now()) && restoreEnabled() {
				restoreWindows(s)
			}
		}
	}
	if info, e := os.Stat(path); e == nil && time.Since(info.ModTime()) < 8*time.Hour {
		return noop
	}
	var raw [4]byte
	if _, err = rand.Read(raw[:]); err != nil {
		return noop
	}
	s := restoreSnapshot{Created: time.Now(), Token: binary.LittleEndian.Uint32(raw[:]) | 1}
	s.Windows = captureWindows(s.Token)
	return func(err error) {
		if err == nil && s.valid(time.Now()) && restoreEnabled() {
			_ = storeRestoration(path, s)
		}
	}
}
