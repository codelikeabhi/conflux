package main

import (
	"errors"
	"fmt"
	"io"
	"runtime"
	"slices"
	"time"
)

func (q SecondRoute) route() Profile {
	return Profile{Screen: q.Screen, Home: q.Home, Other: q.Other, Manual: true, Verified: q.Verified}
}

// A preset is a choice between already verified routes, never raw input numbers.
// Check both screens up front, then re-read before every individual write.
func applyPreset(hw hardware, p Profile, cmd string, wait func(time.Duration)) (err error) {
	if !p.valid() || !p.Verified {
		return errors.New("verify the monitor setup first")
	}
	if p.Other == 0 && cmd != "home" {
		return errors.New("Arrival Mode only selects this computer")
	}
	switch cmd {
	case "home", "other":
	case "mixed", "reverse-mixed":
		if p.Second == nil {
			return errors.New("set up a second monitor first")
		}
	default:
		return errors.New("unknown preset")
	}
	routes := savedRoutes(p)
	result := newResult(cmd, len(routes))
	defer result.save(p)
	var targets []int
	for i, route := range routes {
		target := route.Home
		if cmd == "other" || (cmd == "reverse-mixed" && i == 0) || (cmd == "mixed" && i == 1) {
			target = route.Other
		}
		if len(routes) > 1 {
			if _, err := checkRoute(hw, route, target); err != nil {
				result.Screens[i] = switchFailure(err)
				return fmt.Errorf("screen %d unavailable, no changes made: %w", i+1, err)
			}
		}
		targets = append(targets, target)
	}
	finish := beginRestoration(p, cmd)
	defer func() { finish(err) }()
	for i, route := range routes {
		result.Screens[i], err = requestResult(hw, route, targets[i], wait)
		if err != nil {
			return fmt.Errorf("screen %d unconfirmed: %w. Switching stopped. Recover with the monitor's Input menu", i+1, err)
		}
		fmt.Printf("Screen %d reports %s\n", i+1, label(targets[i]))
	}
	return nil
}

// Print only allowlisted data. Monitor names, EDID, capability strings,
// device IDs and raw errors can contain identifying information.
func report(hw hardware, p Profile, w io.Writer) error {
	fmt.Fprintln(w, "Conflux Switch •", runtime.GOOS, "• read-only DDC/CI check")
	displays, err := hw.screens()
	if err != nil {
		return errors.New("display discovery failed")
	}
	if len(displays) == 0 {
		fmt.Fprintln(w, "No standard displays detected. Enable DDC/CI and check the cable and dock.")
		return nil
	}
	for i, d := range displays {
		fmt.Fprintf(w, "\nScreen %d\n", i+1)
		r, ports, err := snapshot(hw, d.ID)
		if err != nil {
			fmt.Fprintln(w, "VCP 60 input list or current input unavailable")
			continue
		}
		fmt.Fprint(w, "Advertised VCP 60 inputs")
		for _, port := range ports {
			fmt.Fprintf(w, " 0x%02X", port)
		}
		fmt.Fprintln(w, "\nMonitor reports", label(r.Current))
		var route Profile
		if p.valid() && p.Verified {
			if p.Screen.ID == d.ID {
				route = p
			} else if p.Second != nil && p.Second.Screen.ID == d.ID {
				route = p.Second.route()
			}
		}
		switch {
		case !route.Verified:
			fmt.Fprintln(w, "No saved visual confirmation")
		case !slices.Contains(ports, route.Home) || route.Other != 0 && !slices.Contains(ports, route.Other):
			fmt.Fprintln(w, "Saved route unavailable. Repeat setup.")
		case route.Other == 0:
			fmt.Fprintln(w, "Arrival Mode • return visually confirmed at setup for", label(route.Home))
		default:
			fmt.Fprintf(w, "Visually confirmed at setup • 0x%02X → 0x%02X → 0x%02X\n", route.Home, route.Other, route.Home)
		}
	}
	fmt.Fprintln(w, "No switch performed. If sharing, add monitor model, cable, dock and observed outcome. Omit serial numbers.")
	return nil
}
