package main

import (
	"context"
	"slices"
	"strings"
	"testing"
	"time"
)

func TestShortcutBindings(t *testing.T) {
	keys, err := bindings(profile, "")
	if err != nil || len(keys) != 2 || keys[0].key != '1' || keys[1].key != '2' {
		t.Fatal(keys, err)
	}
	for _, bad := range []string{"1", "222", "aa", "1x", "11"} {
		if _, err := bindings(profile, bad); err == nil {
			t.Fatal("accepted", bad)
		}
	}
	local := profile
	local.Other = 0
	keys, err = bindings(local, "78")
	if err != nil || len(keys) != 1 || keys[0].key != '7' || shortcutInput(local, "other") != 0 {
		t.Fatal(keys, err)
	}
	local.Verified = false
	if _, err = bindings(local, ""); err == nil {
		t.Fatal("unverified profile")
	}
}

func TestShortcutRequests(t *testing.T) {
	hw := &fake{current: profile.Home}
	for _, action := range []string{"other", "other", "home"} {
		if err := request(hw, profile, shortcutInput(profile, action), skip); err != nil {
			t.Fatal(err)
		}
	}
	if !slices.Equal(hw.writes, []int{profile.Other, profile.Home}) || shortcutInput(profile, "reset") != 0 {
		t.Fatal(hw)
	}
	pending := make(chan string, 1)
	enqueue(pending, "other")
	enqueue(pending, "home")
	if <-pending != "home" {
		t.Fatal("lost return")
	}
}

func TestOptInRecoveryBindings(t *testing.T) {
	p := pair()
	b, err := bindings(p, "1267")
	if err != nil || len(b) != 4 || b[2].id != "recover1" || b[3].id != "recover2" || b[3].key != '7' {
		t.Fatal(b, err)
	}
	for _, bad := range []string{"122", "1251", "12345", "129X"} {
		if _, err := bindings(p, bad); err == nil {
			t.Fatal("accepted", bad)
		}
	}
	if _, err := bindings(profile, "1234"); err == nil {
		t.Fatal("no second screen")
	}
	arrival := profile
	arrival.Other = 0
	if _, err := bindings(arrival, "123"); err == nil {
		t.Fatal("unverified return route")
	}
}

type rescueKeys struct {
	*unreliableDesk
	next chan struct{}
}

func (h rescueKeys) shortcuts(ctx context.Context, _ []binding, events chan string) error {
	enqueue(events, "home")
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-h.next:
		enqueue(events, "recover2")
	}
	<-ctx.Done()
	return ctx.Err()
}

func TestRecoveryKeySurvivesMissingFirstScreen(t *testing.T) {
	localDesktop(t)
	t.Setenv("CONFLUX_KEYS", "1234")
	if err := save(pair()); err != nil {
		t.Fatal(err)
	}
	h := rescueKeys{fakeRecovery(), make(chan struct{}, 1)}
	// Screen 1 has disappeared. Any whole-desk preset must stop here.
	h.screensOverride = []Screen{{"second", "private name"}}
	h.fake.current = 0
	ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
	defer cancel()
	recovered := false
	err := service(ctx, h, pair(), false, true, func(note string) {
		if strings.HasPrefix(note, "Only display recovery") {
			h.next <- struct{}{}
		}
		if strings.HasPrefix(note, "Return reported") {
			recovered = true
			cancel()
		}
	})
	if !recovered || len(h.writes) != 0 || !slices.Equal(h.second.writes, []int{18}) {
		t.Fatal(err, h, recovered)
	}
}
