package main

import (
	"bufio"
	"errors"
	"slices"
	"strings"
	"testing"
	"time"
)

type mockUSB struct {
	fake
	scans []string
}

func (m *mockUSB) usbDevices() ([]Device, error) {
	s := m.scans[0]
	if len(m.scans) > 1 {
		m.scans = m.scans[1:]
	}
	if s == "!" {
		return nil, errors.New("scan failed")
	}
	var out []Device
	for _, c := range s {
		out = append(out, Device{digest(string(c)), string(c)})
	}
	return out, nil
}
func usbProfile() Profile {
	p := profile
	p.Keyboard, p.Mouse = Device{}, Device{}
	p.USB = []string{digest("a"), digest("b")}
	slices.Sort(p.USB)
	return p
}
func TestLearnUSB(t *testing.T) {
	for _, test := range []struct {
		scans   string
		success bool
	}{
		{"abc bc c c c c bc abc abc abc", true},
		{"abc abc abc", false},
		{"abc c c c c ac ac", false},
		{"abc c c c c abc abc !", false},
		{"abc c c c abc abc abc", false},
		{"abc c c c c abcd", false},
		{"abc c c c c ab", false},
		{"abc c c c c aabc", false},
	} {
		hw := &mockUSB{scans: strings.Fields(test.scans)}
		got, err := learnUSB(hw, skip)
		if (err == nil) != test.success || err == nil && !slices.Equal(got, usbProfile().USB) || len(hw.writes) != 0 {
			t.Fatal(test, got, err)
		}
	}
}
func TestUSBFollow(t *testing.T) {
	for _, test := range []struct {
		scans   string
		arrival bool
		want    []int
	}{
		{"abc abc c c c c abc abc abc", false, []int{17, 15}},
		{"abc abc c c abc abc", true, []int{15}},
		{"abc abc bc c c abc abc", false, []int{17, 15}},
		{"abc abc c abc abc", false, nil},
		{"abc abc ! c c", false, nil},
		{"abc abc c sleep c c", false, nil},
		{"abc abc bc bc bc c c", false, nil},
		{"abc abc z z z", false, nil},
		{"abc abc c ! c c", false, nil},
		{"abc abc c c c", true, nil},
		{"abc abc aabc aabc", false, nil},
		{"c c c", false, nil},
	} {
		p := usbProfile()
		if test.arrival {
			p.Other = 0
		}
		var f usbFollower
		var got []int
		now := time.Unix(1, 0)
		for _, code := range strings.Fields(test.scans) {
			if code == "sleep" {
				now = now.Add(time.Minute)
				continue
			}
			hw := &mockUSB{scans: []string{code}}
			v, _ := f.poll(hw, p, now)
			if v != 0 {
				got = append(got, v)
			}
			now = now.Add(3 * time.Second)
		}
		if !slices.Equal(got, test.want) {
			t.Error(test, got)
		}
	}
}
func TestUSBRecheckBeforeWrite(t *testing.T) {
	p := usbProfile()
	for _, test := range []struct {
		state string
		valid bool
	}{{"c", true}, {"abc", false}, {"!", false}, {"d", false}} {
		hw := &mockUSB{fake: fake{current: 15}, scans: []string{test.state}}
		g := usbGuard{hw, p, usbFollower{stable: usbAway, background: []string{digest("c")}}}
		e := applyPreset(g, p, "other", skip)
		if (e == nil) != test.valid || test.valid != (len(hw.writes) == 1) {
			t.Fatal(test, e, hw.writes)
		}
	}
}
func TestUSBConsent(t *testing.T) {
	old := reader
	defer func() { reader = old }()
	reader = bufio.NewReader(strings.NewReader("1\nNO\n"))
	hw := &mockUSB{fake: fake{current: 15}}
	if setup(hw, "setup --usb", skip) == nil || len(hw.writes) != 0 {
		t.Fatal("write before consent")
	}
	p := usbProfile()
	if !p.valid() {
		t.Fatal("invalid usb profile")
	}
	p.Keyboard = profile.Keyboard
	if p.valid() {
		t.Fatal("mixed triggers")
	}
	p = usbProfile()
	p.USB[1] = p.USB[0]
	if p.valid() {
		t.Fatal("duplicate identifiers")
	}
}

func TestUSBSetupAndSecondScreen(t *testing.T) {
	dir := t.TempDir()
	for _, key := range []string{"HOME", "XDG_CONFIG_HOME", "AppData"} {
		t.Setenv(key, dir)
	}
	old := reader
	defer func() { reader = old }()
	for _, confirm := range []string{"NO", "YES"} {
		reader = bufio.NewReader(strings.NewReader("1\nLEARN\nYES\n1\n1\nTEST\n" + confirm + "\n"))
		hw := &mockUSB{fake: fake{current: 15}, scans: strings.Fields("abc c c c c abc abc abc")}
		err := setup(hw, "setup --usb", skip)
		if !slices.Equal(hw.writes, []int{17, 15}) {
			t.Fatal(hw.writes)
		}
		p, loadErr := load()
		if confirm == "NO" {
			if err == nil || loadErr == nil {
				t.Fatal("saved without visual confirmation")
			}
		} else if err != nil || loadErr != nil || !slices.Equal(p.USB, usbProfile().USB) || p.Home != 15 || p.Other != 17 {
			t.Fatal(err, loadErr, p)
		}
	}
	reader = bufio.NewReader(strings.NewReader("1\n1\nTEST\nYES\n"))
	hw := &desk{fake{current: 15}, fake{current: 18}}
	if err := setup(hw, "setup --second", skip); err != nil {
		t.Fatal(err)
	}
	p, err := load()
	if err != nil || !slices.Equal(p.USB, usbProfile().USB) || p.Second == nil || p.Second.Home != 18 || p.Second.Other != 15 || !slices.Equal(hw.second.writes, []int{15, 18}) || len(hw.writes) > 0 {
		t.Fatal(err, p, hw)
	}
}
