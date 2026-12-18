package main

import (
	"errors"
	"regexp"
	"strings"
)

var bluezLine = regexp.MustCompile("(?i)^Device ([0-9a-f]{2}(?::[0-9a-f]{2}){5}) (.+)$")

func parseBluez(s string) ([]Device, error) {
	var out []Device
	for _, line := range strings.Split(s, "\n") {
		if strings.TrimSpace(line) == "" {
			continue
		}
		m := bluezLine.FindStringSubmatch(strings.TrimSpace(line))
		if m == nil {
			return nil, errors.New("unexpected BlueZ response, check bluetoothctl devices Connected")
		}
		id := digest(strings.ToUpper(m[1]))
		out = append(out, Device{id, clean(m[2]) + " · " + id[:6]})
	}
	return out, nil
}
func parseVCP(s string) (int, error) {
	f := strings.Fields(strings.ToLower(s))
	if len(f) >= 4 && f[0] == "vcp" && f[1] == "60" {
		if (f[2] == "snc" && len(f) == 4) || (f[2] == "cnc" && len(f) == 7 && strings.TrimPrefix(f[5], "x") == "00") {
			return hexByte(strings.TrimPrefix(f[len(f)-1], "x"))
		}
	}
	return 0, errors.New("unexpected ddcutil input response")
}

// ddcutil versions differ in whether --terse includes this fixed label.
// Strip it once and leave actual capability validation to inputs().
func ddcutilCapabilities(response string) string {
	return strings.TrimSpace(strings.TrimPrefix(strings.TrimSpace(response), "Unparsed capabilities string: "))
}
