package main

import (
	"fmt"
	"runtime"
	"slices"
	"strings"
)

// Only add fixed vocabulary, local build facts, numeric input codes and
// reviewed catalog text to a report. Device labels, network information,
// identifiers, clipboard data and raw error strings must never reach it.
const splitDisplayHint = "LG HDMI • Full-width timing missing. Leave PBP before testing inputs. This display is read-only."

type deskPlatform interface {
	monitorCodes() []string
	diagnosticHints(Profile) []string
}

func deskReport(hw hardware) string {
	p, err := load()
	if err != nil {
		p = Profile{}
	}
	var b strings.Builder
	fmt.Fprintf(&b, "Desk Diagnostics • %s %s\nRead only • no input change or upload\n", runtime.GOOS, runtime.GOARCH)
	if p.Verified {
		b.WriteString("\nSaved Setup\n")
		if p.Other == 0 {
			b.WriteString("Arrival Mode • local input only\n")
		} else {
			b.WriteString("Two-way input test confirmed at setup\n")
		}
		b.WriteString(triggerSummary(hw, p) + "\n")
		if last := lastSwitch(); last != "" {
			b.WriteString("\n" + last + "\n")
		}
	} else {
		b.WriteString("\nNo verified setup found. Complete a two-way input test before using recovery.\n")
	}
	split := false
	if platform, ok := hw.(deskPlatform); ok {
		for _, line := range platform.diagnosticHints(p) {
			split = split || line == splitDisplayHint
			b.WriteString(line + "\n")
		}
		codes := platform.monitorCodes()
		for _, r := range compatibilityRecords() {
			if r.EDID != "" && slices.Contains(codes, r.EDID) {
				fmt.Fprintf(&b, "\nCommunity Model Match • check the exact cable and controller\n%s\n", r.summary())
			}
		}
	}
	displays, e := hw.screens()
	if e != nil {
		b.WriteString("\nDisplay discovery failed. Wake the screens and reconnect the video cables.")
		return b.String()
	}
	counts := screenCounts(displays)
	// Show saved screens in profile order, independent of enumeration order.
	var ordered []Profile
	if p.Verified {
		ordered = savedRoutes(p)
	}
	for _, s := range displays {
		if slices.ContainsFunc(ordered, func(r Profile) bool { return r.Screen.ID == s.ID }) {
			continue
		}
		ordered = append(ordered, Profile{Screen: s})
	}
	if len(ordered) == 0 {
		if split {
			return strings.TrimSpace(b.String())
		}
		b.WriteString("\nNo standard monitor detected. Enable DDC/CI, try a direct video connection and check the compatibility guide.")
		return b.String()
	}
	for i, r := range ordered {
		fmt.Fprintf(&b, "\nScreen %d\n", i+1)
		if r.Verified {
			fmt.Fprintf(&b, "Saved local input • %s\n", label(r.Home))
			if r.Other != 0 {
				fmt.Fprintf(&b, "Saved other input • %s\n", label(r.Other))
			}
		}
		if r.Screen.ID == "" || counts[r.Screen.ID] > 1 {
			b.WriteString("Ambiguous monitor identity. Disconnect the duplicate before testing.\n")
			continue
		}
		if counts[r.Screen.ID] == 0 {
			b.WriteString("Saved monitor missing. Reconnect the original display and cable.\n")
			continue
		}
		b.WriteString(screenSummary(hw, r) + "\n")
	}
	if p.Verified && p.Other != 0 {
		b.WriteString("\nRecovery is manual. Pause Follow, then choose Recover to request verified local inputs. If the monitor stops responding, use its Input menu.")
	}
	return strings.TrimSpace(b.String())
}

func screenSummary(hw hardware, p Profile) string {
	r, err := hw.read(p.Screen.ID)
	if err != nil {
		return "DDC read failed. Check monitor power, DDC/CI, cable and dock."
	}
	ports, err := inputs(r)
	if err != nil {
		return "No usable VCP 60 input list or current reading. Standard switching unavailable."
	}
	text := fmt.Sprintf("Monitor reports %s • %d advertised inputs. ", label(r.Current), len(ports))
	switch {
	case !p.Verified:
		return text + "No saved route. Verify both pictures."
	case !slices.Contains(ports, p.Home) || p.Other != 0 && !slices.Contains(ports, p.Other):
		return text + "Saved inputs changed. Run setup again."
	case r.Current == p.Home:
		return text + "Already on the local input."
	case p.Other == 0:
		return text + "Arrival Mode. Return manually if needed."
	case r.Current == p.Other:
		return text + "Local input available for recovery."
	default:
		return text + "Unmapped input active. Return manually."
	}
}

type diagnosticBluetooth interface{ diagnosticDevices() ([]Device, error) }

func triggerSummary(hw hardware, p Profile) string {
	if p.Manual {
		return "Monitor only • no device trigger configured"
	}
	if len(p.USB) > 0 {
		set, e := usbScan(hw)
		if e != nil {
			return "USB discovery unavailable. Check device access."
		}
		state, _ := usbState(p, set)
		switch state {
		case usbHere:
			return "USB group connected here"
		case usbAway:
			return "USB group absent. Check switch position or power."
		default:
			return "USB group incomplete. Return all devices or relearn the group."
		}
	}
	discover := hw.devices
	if checker, ok := hw.(diagnosticBluetooth); ok {
		discover = checker.diagnosticDevices
	}
	devices, e := discover()
	if e != nil {
		return "Bluetooth discovery unavailable. Check the radio and permissions."
	}
	state, e := p.seen(devices)
	if e != nil {
		return "Bluetooth identities ambiguous. Repeat device setup."
	}
	switch state {
	case both:
		return "Bluetooth keyboard and mouse connected here"
	case keyboard:
		return "Only the Bluetooth keyboard is here. Check the mouse."
	case mouse:
		return "Only the Bluetooth mouse is here. Check the keyboard."
	default:
		return "Both Bluetooth devices absent. They may also be asleep."
	}
}
