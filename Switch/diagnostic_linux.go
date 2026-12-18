package main

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
)

// Keep only manufacturer and product. Matching also works for a known
// nonstandard display excluded by the standard DDC discovery adapter.
func productCode(edid []byte) string {
	if len(edid) < 128 || !bytes.Equal(edid[:8], []byte{0, 255, 255, 255, 255, 255, 255, 0}) {
		return ""
	}
	var sum byte
	for _, v := range edid[:128] {
		sum += v
	}
	if sum != 0 {
		return ""
	}
	code := binary.BigEndian.Uint16(edid[8:10])
	if code&0x8000 != 0 {
		return ""
	}
	var letters [3]byte
	for i := range letters {
		n := byte(code>>(10-5*i)) & 31
		if n < 1 || n > 26 {
			return ""
		}
		letters[i] = 'A' + n - 1
	}
	return fmt.Sprintf("%s%04X", letters, binary.LittleEndian.Uint16(edid[10:12]))
}
func (platform) monitorCodes() []string {
	files, _ := filepath.Glob(filepath.Join(drmRoot, "card*-*/edid"))
	var result []string
	for _, path := range files {
		if !externalConnector(filepath.Dir(path)) {
			continue
		}
		edid, e := os.ReadFile(path)
		if e == nil {
			if code := productCode(edid); code != "" {
				result = append(result, code)
			}
		}
	}
	return result
}
func (platform) diagnosticHints(p Profile) []string {
	var result []string
	files, _ := filepath.Glob(filepath.Join(drmRoot, "card*-*/edid"))
	for _, path := range files {
		dir := filepath.Dir(path)
		if !externalConnector(dir) {
			continue
		}
		if edid, err := os.ReadFile(path); err == nil && splitLG(dir, edid) {
			result = append(result, splitDisplayHint)
			break
		}
	}
	if _, err := exec.LookPath("ddcutil"); err != nil {
		result = append(result, "Install ddcutil for monitor access.")
	} else {
		result = append(result, "ddcutil found • verify I²C permissions if DDC fails.")
	}
	if !p.Manual && len(p.USB) == 0 {
		if _, err := exec.LookPath("bluetoothctl"); err != nil {
			result = append(result, "Install bluetoothctl to use Bluetooth Follow.")
		}
	}
	if _, err := exec.LookPath("zenity"); err != nil {
		result = append(result, "Install Zenity to use graphical setup.")
	}
	if !restoreAvailable() {
		result = append(result, "Window restoration requires X11, xprop, xdotool and wmctrl.")
	}
	return result
}
