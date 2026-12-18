package main

import (
	"errors"
	"os"
	"slices"
	"strings"
	"testing"
)

type unreliableDesk struct {
	desk
	screensOverride []Screen
	failScreens     bool
	reads           int
	failAfter       int
	changedAfter    int
}

func (h *unreliableDesk) screens() ([]Screen, error) {
	if h.failScreens {
		return nil, errors.New("SECRET-device-discovery")
	}
	if h.screensOverride != nil {
		return h.screensOverride, nil
	}
	return h.desk.screens()
}
func (h *unreliableDesk) read(id string) (Reading, error) {
	h.reads++
	if h.failAfter > 0 && h.reads >= h.failAfter {
		return Reading{}, errors.New("SECRET-device-path")
	}
	if h.changedAfter > 0 && h.reads >= h.changedAfter {
		return Reading{caps, 18}, nil
	}
	return h.desk.read(id)
}
func fakeRecovery() *unreliableDesk {
	return &unreliableDesk{desk: desk{fake{current: 17}, fake{current: 15}}}
}
func TestRecoverySelectionAndIdempotence(t *testing.T) {
	localDesktop(t)
	p := pair()
	if err := save(p); err != nil {
		t.Fatal(err)
	}
	h := fakeRecovery()
	if s := recoveryPlan(h); strings.Count(s, "available for recovery") != 2 || len(h.writes)+len(h.second.writes) != 0 || lastSwitch() != "" {
		t.Fatal(s)
	}
	for _, i := range []int{-1, 0, 3} {
		if recoverScreen(h, i) == nil || len(h.writes)+len(h.second.writes) != 0 {
			t.Fatal(i)
		}
	}
	if e := recoverVerified(h, p, 2, skip); e != nil || len(h.writes) != 0 || !slices.Equal(h.second.writes, []int{18}) {
		t.Fatal(e, h)
	}
	if !strings.Contains(lastSwitch(), "Screen 1 not selected") {
		t.Fatal(lastSwitch())
	}
	if e := recoverVerified(h, p, 0, skip); e != nil || !slices.Equal(h.writes, []int{15}) || len(h.second.writes) != 1 {
		t.Fatal(e, h)
	}
	if e := recoverDesk(h); e != nil || len(h.writes)+len(h.second.writes) != 2 || strings.Count(lastSwitch(), "already on target") != 2 {
		t.Fatal(e, h)
	}
}
func TestRecoveryRejectsUnsafeRoutes(t *testing.T) {
	localDesktop(t)
	h := fakeRecovery()
	if recoverDesk(h) == nil {
		t.Fatal("without setup")
	}
	arrival := profile
	arrival.Other = 0
	invalid := profile
	invalid.Verified = false
	for _, p := range []Profile{arrival, invalid, {}} {
		if recoverVerified(h, p, 0, skip) == nil || h.reads > 0 || len(h.writes) > 0 {
			t.Fatal(p)
		}
	}
	for _, test := range []struct {
		reason  string
		prepare func(*unreliableDesk)
	}{
		{resultRead, func(h *unreliableDesk) { h.failScreens = true }},
		{resultRead, func(h *unreliableDesk) { h.failAfter = 1 }},
		{resultChanged, func(h *unreliableDesk) { h.changedAfter = 2 }},
		{resultMissing, func(h *unreliableDesk) { h.screensOverride = []Screen{} }},
		{resultAmbiguous, func(h *unreliableDesk) { h.screensOverride = []Screen{profile.Screen, profile.Screen} }},
		{resultUnmapped, func(h *unreliableDesk) { h.current = 18 }},
	} {
		h := fakeRecovery()
		test.prepare(h)
		err := recoverVerified(h, profile, 0, skip)
		if err == nil || !strings.Contains(err.Error(), test.reason) || strings.Contains(err.Error(), "SECRET") || len(h.writes) != 0 {
			t.Fatal(test.reason, err, h)
		}
	}
}
func TestPartialSwitchAndRecovery(t *testing.T) {
	localDesktop(t)
	p := pair()
	if e := save(p); e != nil {
		t.Fatal(e)
	}
	h := fakeRecovery()
	h.current = 15
	h.second.current = 18
	h.second.fail = true
	if applyPreset(h, p, "other", skip) == nil {
		t.Fatal("failed second screen reported success")
	}
	if s := lastSwitch(); !strings.Contains(s, "Screen 1 confirmed by readback") || !strings.Contains(s, "Screen 2 write unconfirmed") {
		t.Fatal(s)
	}
	if h.current != 17 || h.second.current != 18 {
		t.Fatal("unexpected rollback")
	}
	if e := recoverVerified(h, p, 0, skip); e != nil || h.current != 15 || len(h.second.writes) != 1 {
		t.Fatal(e, h)
	}
	h = fakeRecovery()
	h.screensOverride = []Screen{p.Second.Screen}
	if e := recoverVerified(h, p, 0, skip); e == nil || len(h.writes) != 0 || h.second.current != 18 {
		t.Fatal(e, h)
	}
	if !strings.Contains(lastSwitch(), resultMissing) {
		t.Fatal(lastSwitch())
	}
}
func TestRecoveryStopsAfterUnconfirmedWrite(t *testing.T) {
	localDesktop(t)
	if err := save(pair()); err != nil {
		t.Fatal(err)
	}
	for _, outcome := range []string{resultWrite, resultStale, resultLost} {
		h := fakeRecovery()
		switch outcome {
		case resultWrite:
			h.fail = true
		case resultStale:
			h.stale = true
		case resultLost:
			h.failAfter = 3
		}
		if err := recoverVerified(h, pair(), 0, skip); err == nil || !strings.Contains(lastSwitch(), outcome) || !strings.Contains(lastSwitch(), resultPending) || len(h.writes) != 1 || len(h.second.writes) != 0 {
			t.Fatal(err, h, lastSwitch())
		}
	}
}
func TestRecoveryLogRejectsFreeText(t *testing.T) {
	localDesktop(t)
	if err := save(profile); err != nil {
		t.Fatal(err)
	}
	for _, raw := range []string{`{"Operation":"SECRET","Screens":["already on target"]}`, `{"Operation":"home","Screens":["SECRET"]}`, strings.Repeat("X", 513)} {
		if err := os.WriteFile(activityFile(), []byte(raw), 0600); err != nil {
			t.Fatal(err)
		}
		if lastSwitch() != "" {
			t.Fatal("untrusted status displayed")
		}
	}
}

func TestRecoveryEntryPoints(t *testing.T) {
	localDesktop(t)
	p := pair()
	if err := save(p); err != nil {
		t.Fatal(err)
	}
	h := fakeRecovery()
	for _, args := range [][]string{{"diagnostics"}, {"compatibility"}, {"compatibility", "LG", "34u640b"}, {"recover"}} {
		if ok, err := extraCommand(h, args); !ok || err != nil {
			t.Fatal(args, err)
		}
	}
	for _, args := range [][]string{{"recover", "0"}, {"recover", "all", "1"}, {"recover", "3"}, {"recover", "02"}, {"recover", "-1"}} {
		if ok, err := extraCommand(h, args); !ok || err == nil {
			t.Fatal(args, err)
		}
	}
	ui := &scriptedPanel{t, []string{"Recover Displays", "cancel"}}
	if err := deskTools(h, p, ui); !errors.Is(err, canceled) {
		t.Fatal(err)
	}
	if len(h.writes)+len(h.second.writes) != 0 || lastSwitch() != "" {
		t.Fatal("changes before explicit recovery")
	}
}

func TestRecoveryUnchangedCapabilities(t *testing.T) {
	localDesktop(t)
	h := fakeRecovery()
	// A new monitor response after the initial plan must still invalidate
	// the route. The recovery command always performs its own pre-read.
	if err := save(profile); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(recoveryPlan(h), "available for recovery") {
		t.Fatal("bad fixture")
	}
	h.current = 18
	if e := recoverScreen(h, 1); e == nil || len(h.writes) != 0 {
		t.Fatal("trusted an old plan", e)
	}
}

func TestActiveSideHandBack(t *testing.T) {
	localDesktop(t)
	p := pair()
	h := fakeRecovery()
	h.second.current = p.Second.Home
	h.screensOverride = []Screen{p.Second.Screen}
	if err := returnVerified(h, p, 2, true, skip); err != nil || !slices.Equal(h.second.writes, []int{p.Second.Other}) || len(h.writes) != 0 {
		t.Fatal(err, h)
	}
	if err := returnVerified(h, p, 2, true, skip); err != nil || len(h.second.writes) != 1 {
		t.Fatal("repeated write", err)
	}
	h.second.current = 17
	for _, i := range []int{-1, 0, 1, 2, 3} {
		if returnVerified(h, p, i, true, skip) == nil {
			t.Fatal("allowed missing, unknown or unverified screen", i)
		}
	}
	if len(h.second.writes) != 1 || len(h.writes) != 0 {
		t.Fatal("unexpected write")
	}
	changed := pair()
	if !sameRoutes(changed, p) {
		t.Fatal("same profile")
	}
	changed.Second.Other = 17
	if sameRoutes(changed, p) {
		t.Fatal("changed secondary")
	}
}
