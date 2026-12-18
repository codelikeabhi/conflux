package main

import (
	"errors"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

var usbRoot = "/sys/bus/usb/devices"

func (platform) usbDevices() ([]Device, error) {
	entries, err := os.ReadDir(usbRoot)
	if err != nil {
		return nil, errors.New("USB discovery unavailable, check sysfs access")
	}
	var devices []Device
	controller := false
	for _, e := range entries {
		name := e.Name()
		if strings.HasPrefix(name, "usb") {
			controller = true
			continue
		}
		if strings.Contains(name, ":") || !strings.Contains(name, "-") {
			continue // interfaces are children of their physical device
		}
		dir := filepath.Join(usbRoot, name)
		var ids []string
		for _, field := range []string{"idVendor", "idProduct"} {
			raw, err := os.ReadFile(filepath.Join(dir, field))
			val := strings.TrimSpace(string(raw))
			if _, parseErr := strconv.ParseUint(val, 16, 16); err != nil || parseErr != nil || len(val) != 4 {
				return nil, errors.New("incomplete USB scan, check connections")
			}
			ids = append(ids, val)
		}
		product, _ := os.ReadFile(filepath.Join(dir, "product"))
		model := strings.Join(ids, ":")
		devices = append(devices, Device{digest(name + "/" + model), clean(string(product)) + " · " + model + " · port " + name})
	}
	if !controller {
		return nil, errors.New("no USB controller detected")
	}
	return devices, nil
}
