package main

import (
	"bytes"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

type platform struct{}

func (platform) devices() ([]Device, error) {
	s, err := run("bluetoothctl", "devices", "Connected")
	if err != nil {
		return nil, err
	}
	if s == "" {
		c, err := run("bluetoothctl", "show")
		if err != nil || !strings.Contains(c, "Powered: yes") {
			return nil, errors.New("Bluetooth controller unavailable")
		}
	}
	return parseBluez(s)
}

type connector struct {
	Screen
	bus string
}

var drmRoot = "/sys/class/drm"

// eDP, LVDS and DSI panels can have a real EDID and I²C bus even
// though they are built into the laptop. Do not send DDC to those panels.
func externalConnector(dir string) bool {
	_, kind, ok := strings.Cut(filepath.Base(dir), "-")
	if !ok {
		return false
	}
	for _, prefix := range []string{"eDP-", "LVDS-", "DSI-", "Virtual-", "Writeback-"} {
		if strings.HasPrefix(kind, prefix) {
			return false
		}
	}
	return true
}

// On the tested HDMI path the split EDID advertised 1720x1440 first
// and reported DP 1 over HDMI. Withhold this path unless the full-size
// timing returns. A full-size timing still requires a visual setup test.
func splitLG(dir string, edid []byte) bool {
	if productCode(edid) != "GSM787C" {
		return false
	}
	b, err := os.ReadFile(filepath.Join(dir, "modes"))
	first, _, _ := strings.Cut(string(b), "\n")
	return err != nil || strings.TrimSpace(first) != "3440x1440"
}

func connectors() []connector {
	var out []connector
	paths, _ := filepath.Glob(filepath.Join(drmRoot, "card*-*/edid"))
	for _, path := range paths {
		dir := filepath.Dir(path)
		if !externalConnector(dir) {
			continue
		}
		b, err := os.ReadFile(path)
		if err != nil || len(b) < 128 || !bytes.Equal(b[:8], []byte{0, 255, 255, 255, 255, 255, 255, 0}) {
			continue
		}
		var sum byte
		for _, x := range b[:128] {
			sum += x
		}
		if sum != 0 || splitLG(dir, b) {
			continue
		}
		ddc, err := filepath.EvalSymlinks(filepath.Join(dir, "ddc"))
		if err != nil || !strings.HasPrefix(filepath.Base(ddc), "i2c-") {
			continue
		}
		bus := strings.TrimPrefix(filepath.Base(ddc), "i2c-")
		if _, err = strconv.ParseUint(bus, 10, 16); err != nil {
			continue
		}
		if bytes.Equal(b[8:12], []byte{0x1e, 0x6d, 0x7e, 0x78}) {
			continue
		} // stale 60 on the tested LG
		name := filepath.Base(dir)
		for off := 54; off <= 108; off += 18 {
			if bytes.Equal(b[off:off+4], []byte{0, 0, 0, 0xfc}) {
				name += " " + clean(string(b[off+5:off+18]))
			}
		}
		out = append(out, connector{Screen{digest(string(b[:128])), name}, bus})
	}
	return out
}
func (platform) screens() ([]Screen, error) {
	var out []Screen
	for _, c := range connectors() {
		out = append(out, c.Screen)
	}
	return out, nil
}
func busFor(id string) (string, error) {
	bus := ""
	for _, c := range connectors() {
		if c.ID == id {
			if bus != "" {
				return "", errors.New("duplicate EDID, disconnect the duplicate monitor")
			}
			bus = c.bus
		}
	}
	if bus == "" {
		return "", errors.New("monitor unavailable or EDID changed")
	}
	return bus, nil
}
func (platform) read(id string) (Reading, error) {
	bus, err := busFor(id)
	if err != nil {
		return Reading{}, err
	}
	caps, err := run("ddcutil", "--bus", bus, "capabilities", "--terse")
	if err != nil {
		return Reading{}, err
	}
	value, err := run("ddcutil", "--bus", bus, "getvcp", "60", "--terse")
	if err != nil {
		return Reading{}, err
	}
	n, err := parseVCP(value)
	return Reading{ddcutilCapabilities(caps), n}, err
}
func (platform) set(id string, from, to int) error {
	bus, err := busFor(id)
	if err != nil {
		return err
	}
	value, err := run("ddcutil", "--bus", bus, "getvcp", "60", "--terse")
	if err != nil {
		return err
	}
	n, err := parseVCP(value)
	if err != nil || n != from {
		return errors.New("input changed before write")
	}
	if check, e := busFor(id); e != nil || check != bus {
		return errors.New("display moved before write")
	}
	_, err = run("ddcutil", "--bus", bus, "--noverify", "--maxtries", "1,3,3", "setvcp", "60", fmt.Sprintf("0x%02x", to))
	return err
}
