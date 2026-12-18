package main

import (
	"context"
	"errors"
	"testing"
)

func TestLinuxPointerPadMessages(t *testing.T) {
	for line, want := range map[string]pointerEvent{
		"move -1 12":      {kind: "move", x: -1, y: 12},
		"scroll -120 120": {kind: "scroll", x: -120, y: 120},
		"down 1":          {kind: "down", button: 1},
		"up 5":            {kind: "up", button: 5},
	} {
		got, err := parsePadEvent(line)
		if err != nil || got != want {
			t.Errorf("%q: %v %v", line, got, err)
		}
	}
	for _, bad := range []string{"", "move", "key 32", "input 1 2", "enter", "up 6", "down 0", "down 1 extra", "scroll a b", "move 999999999999 2"} {
		if _, err := parsePadEvent(bad); !errors.Is(err, errPointerFrame) {
			t.Errorf("accepted %q", bad)
		}
	}
}

func TestPointerPadNeedsVisibleDesktop(t *testing.T) {
	t.Setenv("DISPLAY", "")
	t.Setenv("WAYLAND_DISPLAY", "")
	if err := (platform{}).sharePointer(context.Background(), nil); err == nil {
		t.Fatal("started in a headless session")
	}
}
