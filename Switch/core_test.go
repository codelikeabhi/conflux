package main

import (
	"bufio"
	"errors"
	"slices"
	"strings"
	"testing"
	"time"
)

const caps = "(prot(monitor)model(any 60(aa))vcp(10 12 60(0f 11 12) D6(01 04)))"

var profile = Profile{Screen: Screen{"display", "Test display"}, Keyboard: Device{"key", "Keyboard"}, Mouse: Device{"mouse", "Mouse"}, Home: 15, Other: 17, Verified: true}

type fake struct {
	current     int
	writes      []int
	fail, stale bool
}

func (f *fake) read(id string) (Reading, error) {
	if id != "display" {
		return Reading{}, errors.New("unknown display")
	}
	return Reading{caps, f.current}, nil
}
func (f *fake) set(id string, from, to int) error {
	if from != f.current || id != "display" {
		return errors.New("wrong target")
	}
	f.writes = append(f.writes, to)
	if f.fail {
		return errors.New("no reply")
	}
	if !f.stale {
		f.current = to
	}
	return nil
}
func (*fake) devices() ([]Device, error) { return []Device{profile.Keyboard, profile.Mouse}, nil }
func (*fake) screens() ([]Screen, error) { return []Screen{profile.Screen}, nil }
func skip(time.Duration)                 {}
func TestInputList(t *testing.T) {
	v, e := inputs(Reading{caps, 17})
	if e != nil || !slices.Equal(v, []int{15, 17, 18}) {
		t.Fatal(v, e)
	}
	for _, s := range []string{"(vcp(60))", "(vcp(60(00 12)))", "(vcp(60(11 11)))", "(vcp(60(11)))", "(vcp(60(11 1z)))", "(vcp(01(60(11 12))))", "(vcp(60(11 12)60(11 12)))", "(vcp(60(11 12))"} {
		if _, e := inputs(Reading{s, 17}); e == nil {
			t.Error(s)
		}
	}
	if _, e := inputs(Reading{caps, 20}); e == nil {
		t.Fatal("unadvertised current")
	}
}
func TestRoundTrip(t *testing.T) {
	f := &fake{current: 15}
	if e := roundTrip(f, profile, 17, skip); e != nil || !slices.Equal(f.writes, []int{17, 15}) {
		t.Fatal(e, f)
	}
	for _, f := range []*fake{{current: 15, stale: true}, {current: 15, fail: true}} {
		if roundTrip(f, profile, 17, skip) == nil || len(f.writes) != 1 {
			t.Error("repeated write after failure", f)
		}
	}
}
func TestProfileGuards(t *testing.T) {
	f := &fake{current: 15}
	for _, p := range []Profile{profile, {}, func() Profile { p := profile; p.Verified = false; return p }()} {
		if request(f, p, 19, skip) == nil {
			t.Error("unmapped request")
		}
		if !p.Verified && request(f, p, 17, skip) == nil {
			t.Error("unverified profile")
		}
	}
	if request(f, profile, 15, skip) != nil {
		t.Error("idempotent request")
	}
	f.current = 18
	if request(f, profile, 17, skip) == nil || len(f.writes) != 0 {
		t.Fatal("overrode unrelated input")
	}
	p := profile
	p.Other = 0
	if request(f, p, 15, skip) != nil || !slices.Equal(f.writes, []int{15}) {
		t.Fatal("arrival")
	}
}
func TestFollow(t *testing.T) {
	for _, test := range []struct {
		arrival bool
		seq     []presence
		want    []int
	}{
		{false, []presence{both, mouse, none, none, keyboard, both, both}, []int{17, 15}},
		{false, []presence{both, none, none, both, both}, nil},
		{false, []presence{both, keyboard, none, mouse, both}, nil},
		{false, []presence{none, keyboard, both, both}, nil},
		{true, []presence{both, both, keyboard, both, both}, nil},
		{true, []presence{none, both, mouse, both, both, both}, []int{15}},
		{true, []presence{both, keyboard, none, none, both, both}, []int{15}},
	} {
		p := profile
		if test.arrival {
			p.Other = 0
		}
		var f follower
		var got []int
		for i, s := range test.seq {
			if v := f.step(p, s, time.Unix(int64(i*3), 0)); v != 0 {
				got = append(got, v)
			}
		}
		if !slices.Equal(got, test.want) {
			t.Error(test.seq, got)
		}
	}
}
func TestBluezAndDDC(t *testing.T) {
	v, e := parseBluez("Device AA:BB:CC:DD:EE:FF Vendor keyboard\nDevice AA:BB:CC:DD:EE:FE Other mouse")
	if e != nil || len(v) != 2 || strings.Contains(v[0].ID, "AA:") {
		t.Fatal(v, e)
	}
	if _, e := parseBluez("No default controller available"); e == nil {
		t.Fatal("controller loss treated as departure")
	}
	for _, s := range []string{"VCP 60 SNC x11", "VCP 60 CNC x00 xFF x00 x11"} {
		if v, e := parseVCP(s); e != nil || v != 17 {
			t.Error(v, e)
		}
	}
	if _, e := parseVCP("VCP 60 ERR"); e == nil {
		t.Error("unsupported")
	}
}
func TestSetupCancellation(t *testing.T) {
	old := reader
	defer func() { reader = old }()
	reader = bufio.NewReader(strings.NewReader("1\n1\n1\n1\n1\nNO\n"))
	f := &fake{current: 15}
	if setup(f, "setup", skip) == nil || len(f.writes) != 0 {
		t.Fatal("unexpected setup write")
	}
}

func TestSetupMenus(t *testing.T) {
	_, first := menuOptions(Profile{})
	if !slices.Equal(first, []string{"scan", "report", "setup", "setup --usb", "setup --manual", "quit"}) {
		t.Fatal(first)
	}
	p := profile
	p.Other = 0
	_, arrival := menuOptions(p)
	if slices.Contains(arrival, "other") || !slices.Contains(arrival, "watch") {
		t.Fatal(arrival)
	}
	p = Profile{Screen: profile.Screen, Home: 15, Other: 17, Manual: true, Verified: true}
	_, manual := menuOptions(p)
	if slices.Contains(manual, "watch") || !slices.Contains(manual, "shortcuts") {
		t.Fatal(manual)
	}
	f := &fake{current: 15}
	if listen(f, p, true, false) == nil || len(f.writes) != 0 {
		t.Fatal("manual watcher")
	}
	if request(f, p, 17, skip) != nil || !slices.Equal(f.writes, []int{17}) {
		t.Fatal(f)
	}
	p.Other = 0
	if p.valid() {
		t.Fatal("manual profile cannot claim unrelated inputs")
	}
}

func TestSessionLock(t *testing.T) {
	dir := t.TempDir()
	for _, key := range []string{"HOME", "XDG_CONFIG_HOME", "AppData"} {
		t.Setenv(key, dir)
	}
	a, err := acquire("session")
	if err != nil {
		t.Fatal(err)
	}
	if b, e := acquire("session"); e == nil {
		b.Close()
		t.Error("duplicate listener")
	}
	a.Close()
	c, err := acquire("session")
	if err != nil {
		t.Fatal(err)
	}
	c.Close()
}

func TestMissingTools(t *testing.T) {
	t.Setenv("PATH", t.TempDir())
	for _, tool := range []string{"ddcutil", "bluetoothctl"} {
		if _, err := run(tool); err == nil || !strings.Contains(err.Error(), "install") {
			t.Fatal(err)
		}
	}
}
