package main

import (
	"slices"
	"testing"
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
