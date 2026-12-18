package main

import (
	"bufio"
	"slices"
	"strings"
	"testing"
)

type desk struct {
	fake
	second fake
}

func (d *desk) read(id string) (Reading, error) {
	if id == "second" {
		return d.second.read("display")
	}
	return d.fake.read(id)
}
func (d *desk) set(id string, from, to int) error {
	if id == "second" {
		return d.second.set("display", from, to)
	}
	return d.fake.set(id, from, to)
}
func (d *desk) screens() ([]Screen, error) {
	return []Screen{{"display", "private name"}, {"second", "secret monitor"}}, nil
}
func pair() Profile {
	p := profile
	p.Second = &SecondRoute{Screen{"second", "private name"}, 18, 15, true}
	return p
}
func TestPresets(t *testing.T) {
	p := pair()
	hw := &desk{fake{current: 15}, fake{current: 18}}
	for _, test := range []struct {
		cmd           string
		first, second int
	}{
		{"mixed", 15, 15}, {"reverse-mixed", 17, 18}, {"other", 17, 15}, {"home", 15, 18},
	} {
		if e := applyPreset(hw, p, test.cmd, skip); e != nil || hw.current != test.first || hw.second.current != test.second {
			t.Fatal(test, e, hw)
		}
	}
	if !slices.Equal(hw.writes, []int{17, 15}) || !slices.Equal(hw.second.writes, []int{15, 18, 15, 18}) {
		t.Fatal(hw)
	}
}
func TestPresetStops(t *testing.T) {
	p := pair()
	hw := &desk{fake{current: 15}, fake{current: 17}}
	if applyPreset(hw, p, "other", skip) == nil || len(hw.writes) > 0 {
		t.Fatal("unrelated second input")
	}
	hw.second.current = 18
	hw.stale = true
	if applyPreset(hw, p, "other", skip) == nil || len(hw.second.writes) > 0 {
		t.Fatal("ignored first failure")
	}
	hw.stale = false
	hw.second.fail = true
	if applyPreset(hw, p, "other", skip) == nil || hw.current != 17 || len(hw.second.writes) != 1 {
		t.Fatal("unconfirmed partial failure")
	}
	p.Second.Screen = p.Screen
	if p.valid() {
		t.Fatal("duplicate identity")
	}
	p = pair()
	p.Second.Verified = false
	if p.valid() {
		t.Fatal("unverified route")
	}
}
func TestReport(t *testing.T) {
	hw := &desk{fake{current: 15}, fake{current: 18}}
	var b strings.Builder
	if e := report(hw, pair(), &b); e != nil || len(hw.writes)+len(hw.second.writes) != 0 {
		t.Fatal(e)
	}
	s := b.String()
	for _, v := range []string{"private", "secret", "display", "second", "Keyboard", caps} {
		if strings.Contains(s, v) {
			t.Fatal("disclosed", v, s)
		}
	}
	if !strings.Contains(s, "0x12 → 0x0F → 0x12") || strings.Count(s, "Visually confirmed") != 2 {
		t.Fatal(s)
	}
	b.Reset()
	hw.second.current = 0
	if e := report(hw, Profile{}, &b); e != nil || !strings.Contains(b.String(), "unavailable") || strings.Contains(b.String(), "Visually confirmed") {
		t.Fatal(e, b.String())
	}
}
func TestProfilePersistence(t *testing.T) {
	dir := t.TempDir()
	for _, key := range []string{"HOME", "XDG_CONFIG_HOME", "AppData"} {
		t.Setenv(key, dir)
	}
	p := usbProfile()
	p.Second = pair().Second
	if err := save(p); err != nil {
		t.Fatal(err)
	}
	got, err := load()
	if err != nil || !slices.Equal(got.USB, p.USB) || got.Second == nil || *got.Second != *p.Second {
		t.Fatal(err, got)
	}
	old := reader
	defer func() { reader = old }()
	reader = bufio.NewReader(strings.NewReader("1\n1\nNO\n"))
	hw := &desk{fake{current: 15}, fake{current: 18}}
	if setup(hw, "setup --second", skip) == nil || len(hw.second.writes) > 0 {
		t.Fatal("second test without consent")
	}
}
