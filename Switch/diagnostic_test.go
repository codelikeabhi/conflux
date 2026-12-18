package main

import (
	"errors"
	"strings"
	"testing"
)

type diagnosticDesk struct {
	*unreliableDesk
	bluetooth []Device
	fail      bool
}

func (diagnosticDesk) monitorCodes() []string           { return []string{"SECRET", "GSM787E"} }
func (diagnosticDesk) diagnosticHints(Profile) []string { return []string{"Fixture tools available"} }
func (d diagnosticDesk) diagnosticDevices() ([]Device, error) {
	if d.fail {
		return nil, errors.New("SECRET-radio")
	}
	return d.bluetooth, nil
}

func TestDiagnosticsRedactAndNeverWrite(t *testing.T) {
	localDesktop(t)
	p := pair()
	p.Screen.Name = "SECRET PERSON"
	p.Keyboard = Device{"SECRET-ID", "SECRET-name"}
	p.Mouse = Device{"AA:BB:CC:DD:EE:FF", "SECRET-mouse"}
	if err := save(p); err != nil {
		t.Fatal(err)
	}
	h := diagnosticDesk{fakeRecovery(), []Device{p.Keyboard}, false}
	for _, failure := range []string{"", "read", "discovery"} {
		h.fail = failure != ""
		if failure == "read" {
			h.failAfter = 1
		}
		if failure == "discovery" {
			h.failScreens = true
		}
		s := deskReport(h)
		for _, private := range []string{"SECRET", "AA:BB", "private name", "secret monitor", caps} {
			if strings.Contains(s, private) {
				t.Fatal("identifier leaked", s)
			}
		}
		if failure == "" && (!strings.Contains(s, "Only the Bluetooth keyboard") || !strings.Contains(s, "LG 34U640B") || strings.Count(s, "available for recovery") != 2) {
			t.Fatal(s)
		}
		if len(h.writes)+len(h.second.writes) != 0 || lastSwitch() != "" {
			t.Fatal("wrote during diagnostics")
		}
	}
}

func TestDiagnosticsUnknownInputs(t *testing.T) {
	localDesktop(t)
	h := fakeRecovery()
	if s := deskReport(h); !strings.Contains(s, "No verified setup") {
		t.Fatal(s)
	}
	if e := save(profile); e != nil {
		t.Fatal(e)
	}
	h.current = 18
	if s := deskReport(h); !strings.Contains(s, "Unmapped input active") {
		t.Fatal(s)
	}
	h.screensOverride = []Screen{profile.Screen, profile.Screen}
	h.reads = 0
	if s := deskReport(h); !strings.Contains(s, "Ambiguous") || h.reads > 0 {
		t.Fatal(s)
	}
}

func TestDiagnosticsUSB(t *testing.T) {
	localDesktop(t)
	p := usbProfile()
	if e := save(p); e != nil {
		t.Fatal(e)
	}
	h := &mockUSB{fake: fake{current: 15}, scans: []string{"a", "ab", "!"}}
	for _, want := range []string{"USB group incomplete", "USB group connected", "USB discovery unavailable"} {
		if s := deskReport(h); !strings.Contains(s, want) || len(h.writes) != 0 {
			t.Fatal(s)
		}
	}
}
