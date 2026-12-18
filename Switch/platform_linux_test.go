package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestLinuxAdapter(t *testing.T) {
	root := t.TempDir()
	old := drmRoot
	drmRoot = root
	defer func() { drmRoot = old }()
	write := func(path string, data []byte) {
		if err := os.WriteFile(filepath.Join(root, path), data, 0700); err != nil {
			t.Fatal(err)
		}
	}
	connector := func(name string) {
		path := filepath.Join(root, name)
		if err := os.MkdirAll(filepath.Join(path, "i2c-5"), 0700); err != nil {
			t.Fatal(err)
		}
		if err := os.Symlink("i2c-5", filepath.Join(path, "ddc")); err != nil {
			t.Fatal(err)
		}
		edid := make([]byte, 128)
		copy(edid, []byte{0, 255, 255, 255, 255, 255, 255, 0, 0x1e, 0x6d, 3, 4})
		for _, x := range edid[:127] {
			edid[127] -= x
		}
		write(name+"/edid", edid)
	}
	connector("card0-DP-1")
	for _, name := range []string{"card0-eDP-1", "card1-LVDS-1", "card1-DSI-1", "card1-Virtual-1", "card1-Writeback-1"} {
		connector(name)
	}
	// The HDMI product ID on this LG differs from the USB-C side.
	const split = "card0-HDMI-A-1"
	connector(split)
	bSplit := make([]byte, 128)
	copy(bSplit, []byte{0, 255, 255, 255, 255, 255, 255, 0, 0x1e, 0x6d, 0x7c, 0x78})
	for _, x := range bSplit[:127] {
		bSplit[127] -= x
	}
	write(split+"/edid", bSplit)
	write(split+"/modes", []byte("1720x1440\n1920x1080\n"))
	if !splitLG(filepath.Join(root, split), bSplit) {
		t.Fatal("LG split display not guarded")
	}
	codes := platform{}.monitorCodes()
	if len(codes) != 2 {
		t.Fatal(codes)
	}
	if !strings.Contains(strings.Join(platform{}.diagnosticHints(Profile{}), " "), splitDisplayHint) {
		t.Fatal("split-screen hint missing")
	}
	t.Setenv("PATH", root+":"+os.Getenv("PATH"))
	t.Setenv("FIXTURE", root)
	write("bluetoothctl", []byte("#!/bin/sh\necho 'Device AA:BB:CC:DD:EE:FF Wireless Keyboard'\n"))
	write("current", []byte("0f"))
	write("ddcutil", []byte(`#!/bin/sh
[ "$1 $2" = "--bus 5" ] || exit 2
shift 2
case "$*" in
 "capabilities --terse") echo 'Unparsed capabilities string: (prot(monitor)vcp(60(0f 11)))' ;;
 "getvcp 60 --terse") echo "VCP 60 SNC x$(cat "$FIXTURE/current")" ;;
 "--noverify --maxtries 1,3,3 setvcp 60 0x"*) echo "${6#0x}" > "$FIXTURE/current"; echo "$6" >> "$FIXTURE/writes" ;;
 *) exit 3 ;;
esac
`))
	hw := platform{}
	displays, err := hw.screens()
	if err != nil || len(displays) != 1 {
		t.Fatal(displays, err)
	}
	devices, err := hw.devices()
	if err != nil || len(devices) != 1 {
		t.Fatal(devices, err)
	}
	p := profile
	p.Screen = displays[0]
	if err = roundTrip(hw, p, 17, skip); err != nil {
		t.Fatal(err)
	}
	b, err := os.ReadFile(filepath.Join(root, "writes"))
	if err != nil || strings.TrimSpace(string(b)) != "0x11\n0x0f" {
		t.Fatal(string(b), err)
	}
	write(split+"/modes", []byte("3440x1440\n1720x1440\n"))
	if splitLG(filepath.Join(root, split), bSplit) {
		t.Fatal("full-width monitor wrongly hidden")
	}
	connector("card1-DP-1")
	if _, err = busFor(p.Screen.ID); err == nil {
		t.Fatal("ambiguous display")
	}
}
