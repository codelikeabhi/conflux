package main

import (
	"os"
	"slices"
	"testing"
)

// Run under a private Xvfb display with Zenity and accept the guided test
// manually or with a UI driver. This fixture has no real DDC adapter.
func TestVirtualSetup(t *testing.T) {
	if os.Getenv("CONFLUX_VIRTUAL_TEST") != "yes" {
		t.Skip("requires an isolated virtual display and UI driver")
	}
	localDesktop(t)
	hw := &fake{current: 15}
	g := guide{platform{}}
	if err := g.configure(hw, "setup --manual", skip); err != nil {
		t.Fatal(err)
	}
	p, err := load()
	if err != nil || !slices.Equal(hw.writes, []int{17, 15}) || !p.Manual || !p.Verified {
		t.Fatal(p, hw, err)
	}
}
