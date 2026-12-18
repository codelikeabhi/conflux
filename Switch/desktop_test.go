package main

import (
	"context"
	"errors"
	"slices"
	"strings"
	"testing"
	"time"
)

type scriptedPanel struct {
	t     *testing.T
	steps []string
}

func (v *scriptedPanel) show(p panel) (int, error) {
	v.t.Helper()
	if len(v.steps) == 0 {
		v.t.Fatalf("unexpected panel %q", p.title)
	}
	step := v.steps[0]
	v.steps = v.steps[1:]
	if step == "cancel" {
		return 0, canceled
	}
	if len(p.items) > 0 {
		for i, name := range p.items {
			if strings.HasPrefix(name, step) {
				return i, nil
			}
		}
		v.t.Fatalf("%q not offered in %q: %v", step, p.title, p.items)
	}
	if step != p.title && step != p.accept {
		v.t.Fatalf("unexpected prompt %v, want %s", p, step)
	}
	return 0, nil
}
func (v *scriptedPanel) working(_ string, task func()) { task() }

func localDesktop(t *testing.T) {
	dir := t.TempDir()
	for _, key := range []string{"HOME", "AppData", "XDG_CONFIG_HOME"} {
		t.Setenv(key, dir)
	}
}

func TestGuidedConsent(t *testing.T) {
	localDesktop(t)
	for _, test := range []struct {
		steps  []string
		writes []int
		saved  bool
	}{
		{[]string{"Test display", "HDMI 1", "cancel"}, nil, false},
		{[]string{"Test display", "HDMI 1", "Run Test", "cancel"}, []int{17, 15}, false},
		{[]string{"Test display", "HDMI 1", "Run Test", "Save Setup"}, []int{17, 15}, true},
	} {
		ui := &scriptedPanel{t, test.steps}
		hw := &fake{current: 15}
		err := (guide{ui}).configure(hw, "setup --manual", skip)
		profile, loadErr := load()
		if test.saved != (err == nil) || test.saved != (loadErr == nil) || profile.Verified != test.saved || !slices.Equal(hw.writes, test.writes) || len(ui.steps) != 0 {
			t.Fatal(test, hw, err, loadErr)
		}
	}
}
func TestGuidedDevices(t *testing.T) {
	localDesktop(t)
	hw := &mockUSB{fake: fake{current: 15}, scans: strings.Fields("abc c c c c abc abc abc")}
	ui := &scriptedPanel{t, []string{"Test display", "Start Learning", "Use This Group", "Two Computers", "HDMI 1", "Run Test", "Save Setup"}}
	if err := (guide{ui}).configure(hw, "setup --usb", skip); err != nil {
		t.Fatal(err)
	}
	got, err := load()
	if err != nil || !slices.Equal(got.USB, usbProfile().USB) {
		t.Fatal(got, err)
	}
	ui.steps = []string{"Test display", "Keyboard", "Mouse", "Arrival Mode", "HDMI 1", "Run Test", "Save Setup"}
	if err := (guide{ui}).configure(hw, "setup", skip); err != nil {
		t.Fatal(err)
	}
	got, err = load()
	if err != nil || got.Other != 0 || len(got.USB) != 0 || got.Keyboard != profile.Keyboard {
		t.Fatal(got, err)
	}
	ui.steps = []string{"Compatibility Report", "Compatibility Report", "Quit Conflux"}
	if err := desktop(hw, ui); err != nil || len(ui.steps) > 0 || len(hw.writes) != 4 {
		t.Fatal(ui, hw, err)
	}
}

type desktopStub struct {
	fake
	shortcut chan struct{}
}

func (s *desktopStub) shortcuts(ctx context.Context, _ []binding, _ chan string) error {
	close(s.shortcut)
	<-ctx.Done()
	return ctx.Err()
}
func (s *desktopStub) tray(m *trayMenu) error {
	go m.choose(len(m.items)-1, func() {})
	select {
	case <-m.quit:
		return nil
	case <-time.After(time.Second):
		return errors.New("tray did not reopen")
	}
}
func TestDesktopBackgroundControls(t *testing.T) {
	localDesktop(t)
	if err := save(profile); err != nil {
		t.Fatal(err)
	}
	hw := &desktopStub{fake{current: 15}, make(chan struct{})}
	ui := &scriptedPanel{t, []string{"Background Controls", "Follow Devices +", "Enable", "Minimize to Tray", "Pause Follow", "Quit Conflux"}}
	if err := desktop(hw, ui); err != nil || len(ui.steps) != 0 || len(hw.writes) != 0 {
		t.Fatal(ui, hw, err)
	}
	select {
	case <-hw.shortcut:
	case <-time.After(time.Second):
		t.Fatal("shortcut never registered")
	}
	lock, err := acquire("session")
	if err != nil {
		t.Fatal(err)
	}
	lock.Close()
}

func TestDesktopBackDoesNotEditSetup(t *testing.T) {
	localDesktop(t)
	if err := save(profile); err != nil {
		t.Fatal(err)
	}
	hw := &fake{current: 15}
	ui := &scriptedPanel{t, []string{"Monitor Setup", "cancel", "Background Controls", "cancel", "Quit Conflux"}}
	if err := desktop(hw, ui); err != nil || len(ui.steps) > 0 || len(hw.writes) > 0 {
		t.Fatal(err, ui.steps, hw)
	}
	done := make(chan struct{})
	close(done)
	if waitForProgress(done) {
		t.Fatal("fast operation triggered a popup")
	}
}

func TestToolsConsentAndCatalogSelection(t *testing.T) {
	localDesktop(t)
	p := pair()
	if err := save(p); err != nil {
		t.Fatal(err)
	}
	for _, steps := range [][]string{
		{"Monitor Database", "LG 34U640B • Arch Linux", "Monitor Database"},
		{"Recover Displays", "Continue", "Hand Back Display 1", "cancel"},
		{"Recover Displays", "Continue", "Display 2", "cancel"},
		{"Software Updates", "Update Status", "Software Updates"},
	} {
		h := fakeRecovery()
		ui := &scriptedPanel{t, steps}
		err := deskTools(h, p, ui)
		if (steps[len(steps)-1] == "cancel") != errors.Is(err, canceled) || len(h.writes)+len(h.second.writes) != 0 || len(ui.steps) != 0 {
			t.Fatal(steps, err)
		}
	}
}
