package main

import (
	"strings"
	"testing"
)

func TestSlotResult(t *testing.T) {
	pair := slotResult{Key: strings.Repeat("a1", 32), Keyboard: "Keys", Mouse: "Mouse", Slots: []int{1, 3}}
	if !pair.valid() {
		t.Fatal("valid pair rejected")
	}
	for _, invalid := range [][]int{nil, {0}, {1, 1}, {4}, {3, 2}, {1, 2, 3}} {
		pair.Slots = invalid
		if pair.valid() {
			t.Fatal("invalid destinations", invalid)
		}
	}
}
