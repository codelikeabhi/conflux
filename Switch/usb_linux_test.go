package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestUSBTopology(t *testing.T) {
	root := t.TempDir()
	old := usbRoot
	usbRoot = root
	defer func() { usbRoot = old }()
	hw := platform{}
	if _, err := hw.usbDevices(); err == nil {
		t.Fatal("missing controller")
	}
	for _, name := range []string{"usb1", "1-1:1.0", "1-1", "1-1.2"} {
		if err := os.Mkdir(filepath.Join(root, name), 0700); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := hw.usbDevices(); err == nil {
		t.Fatal("incomplete scan")
	}
	for _, name := range []string{"1-1", "1-1.2"} {
		for _, field := range []string{"idProduct", "idVendor"} {
			if err := os.WriteFile(filepath.Join(root, name, field), []byte("12ab\n"), 0600); err != nil {
				t.Fatal(err)
			}
		}
	}
	set, err := usbScan(hw)
	if err != nil || len(set) != 2 {
		t.Fatal(set, err)
	}
	if _, ok := set[digest("1-1/12ab:12ab")]; !ok {
		t.Fatal("missing hub")
	}
}
