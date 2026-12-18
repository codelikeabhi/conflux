package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

// This bounded, local activity summary never contains identifiers, errors,
// raw readings or credentials. It is never used to authorize a DDC write.
type switchResult struct {
	Operation string
	Screens   []string
}

const (
	resultSkipped   = "not selected"
	resultPending   = "not attempted"
	resultConfirmed = "confirmed by readback"
	resultAlready   = "already on target"
	resultMissing   = "not connected"
	resultAmbiguous = "ambiguous monitor"
	resultRead      = "reading unavailable"
	resultUnmapped  = "outside saved inputs"
	resultChanged   = "route changed"
	resultWrite     = "write unconfirmed"
	resultStale     = "readback mismatch"
	resultLost      = "lost readback"
)

var (
	errUnmapped = errors.New("unmapped input active, leaving it alone")
	errChanged  = errors.New("input changed or unavailable, switch canceled")
	errWrite    = errors.New("write unconfirmed")
	errStale    = errors.New("readback mismatch")
	errLost     = errors.New("readback failed")
)

func switchFailure(err error) string {
	switch {
	case errors.Is(err, errUnmapped):
		return resultUnmapped
	case errors.Is(err, errChanged):
		return resultChanged
	case errors.Is(err, errWrite):
		return resultWrite
	case errors.Is(err, errStale):
		return resultStale
	case errors.Is(err, errLost):
		return resultLost
	default:
		return resultRead
	}
}
func newResult(operation string, count int) switchResult {
	r := switchResult{operation, make([]string, count)}
	for i := range r.Screens {
		r.Screens[i] = resultPending
	}
	return r
}
func (r switchResult) summary() string {
	if !slices.Contains([]string{"home", "other", "mixed", "reverse-mixed", "recover", "handback"}, r.Operation) || len(r.Screens) < 1 || len(r.Screens) > 2 {
		return ""
	}
	var summary []string
	for i, outcome := range r.Screens {
		switch outcome {
		case resultConfirmed, resultAlready, resultSkipped, resultPending, resultMissing, resultAmbiguous, resultRead, resultUnmapped, resultChanged, resultWrite, resultStale, resultLost:
			summary = append(summary, fmt.Sprintf("Screen %d %s", i+1, outcome))
		default:
			return ""
		}
	}
	return "Last request • " + r.Operation + "\n" + strings.Join(summary, "\n")
}
func activityFile() string {
	path, err := configPath()
	if err != nil {
		return ""
	}
	return filepath.Join(filepath.Dir(path), "last-switch.json")
}
func (r switchResult) save(p Profile) {
	path := activityFile()
	if path == "" || r.summary() == "" {
		return
	}
	saved, err := load()
	if err != nil || saved.Screen.ID != p.Screen.ID {
		return
	}
	f, err := os.CreateTemp(filepath.Dir(path), "last-switch-")
	if err != nil {
		return
	}
	defer os.Remove(f.Name())
	err = json.NewEncoder(f).Encode(r)
	if closeErr := f.Close(); err == nil && closeErr == nil {
		_ = os.Rename(f.Name(), path)
	}
}
func lastSwitch() string {
	path := activityFile()
	info, err := os.Stat(path)
	if err != nil || info.Size() > 512 {
		return ""
	}
	config, err := configPath()
	if err != nil {
		return ""
	}
	if profile, e := os.Stat(config); e != nil || profile.ModTime().After(info.ModTime()) {
		return ""
	}
	var r switchResult
	b, err := os.ReadFile(path)
	if err != nil || json.Unmarshal(b, &r) != nil {
		return ""
	}
	return r.summary()
}

func savedRoutes(p Profile) []Profile {
	routes := []Profile{p}
	if p.Second != nil {
		routes = append(routes, p.Second.route())
	}
	return routes
}
func screenCounts(screens []Screen) map[string]int {
	counts := map[string]int{}
	for _, s := range screens {
		counts[s.ID]++
	}
	return counts
}

func recoveryPlan(hw hardware) string {
	const intro = "Display recovery • read only\n"
	p, err := load()
	if err != nil || p.Other == 0 {
		return intro + "A saved two-way setup is required. Use the monitor’s Input menu."
	}
	displays, err := hw.screens()
	if err != nil {
		return intro + "Display discovery failed. Use the monitor’s Input menu."
	}
	counts := screenCounts(displays)
	var b strings.Builder
	b.WriteString(intro)
	for i, route := range savedRoutes(p) {
		fmt.Fprintf(&b, "\nDisplay %d • local %s\n", i+1, label(route.Home))
		switch counts[route.Screen.ID] {
		case 0:
			b.WriteString("Disconnected. Check the cable.\n")
		case 1:
			b.WriteString(screenSummary(hw, route) + "\n")
		default:
			b.WriteString("Ambiguous identity. Disconnect the duplicate.\n")
		}
	}
	b.WriteString("\nNo input changed. Pause Follow before requesting a local return. If a screen stops responding, use its Input menu.")
	return b.String()
}

// Only wired to a local user action under the display lock. Never called
// from discovery, Follow, a network peer or an automatic retry loop.
func recoverDesk(hw hardware) error { return recoverLocal(hw, 0) }
func recoverScreen(hw hardware, index int) error {
	if index < 1 {
		return errors.New("choose a display number starting at 1")
	}
	return recoverLocal(hw, index)
}
func recoverLocal(hw hardware, index int) error {
	p, err := load()
	if err != nil {
		return errors.New("set up and verify both pictures before using recovery")
	}
	if err := recoverVerified(hw, p, index, time.Sleep); err != nil {
		return err
	}
	fmt.Println("Monitor reports the requested local input. Confirm the picture before continuing.")
	return nil
}

func recoverVerified(hw hardware, p Profile, index int, wait func(time.Duration)) error {
	return returnVerified(hw, p, index, false, wait)
}

// The user at the active computer can restore the other picture if the
// original controller lost DDC. No network session authorizes a switch.
func handBack(hw hardware, index int) error {
	p, err := load()
	if err != nil {
		return errors.New("verify both pictures here before using Hand Back")
	}
	if err := returnVerified(hw, p, index, true, time.Sleep); err != nil {
		return err
	}
	fmt.Println("Display reports the other input. Check the picture.")
	return nil
}

func returnVerified(hw hardware, p Profile, index int, other bool, wait func(time.Duration)) error {
	if !p.valid() || !p.Verified || p.Other == 0 {
		return errors.New("recovery requires a verified two-way setup. Use the monitor’s Input menu")
	}
	routes := savedRoutes(p)
	if index < 0 || index > len(routes) || (other && index == 0) {
		return errors.New("display number outside the saved setup")
	}
	operation := "recover"
	if other {
		operation = "handback"
		route := &routes[index-1]
		route.Home, route.Other = route.Other, route.Home
	}
	result := newResult(operation, len(routes))
	defer result.save(p)
	displays, err := hw.screens()
	counts := screenCounts(displays)
	complete := true
	for i, route := range routes {
		if index != 0 && index != i+1 {
			result.Screens[i] = resultSkipped
			continue
		}
		if err != nil {
			result.Screens[i] = resultRead
			complete = false
			continue
		}
		switch counts[route.Screen.ID] {
		case 0:
			result.Screens[i] = resultMissing
		case 1:
			from, e := checkRoute(hw, route, route.Home)
			switch {
			case e != nil:
				result.Screens[i] = switchFailure(e)
			case from == route.Home:
				result.Screens[i] = resultAlready
				continue
			case from == route.Other:
				if e = change(hw, route.Screen.ID, from, route.Home, wait); e != nil {
					result.Screens[i] = switchFailure(e)
					return fmt.Errorf("%s. Stopped. Use the monitor’s Input menu", result.summary())
				}
				result.Screens[i] = resultConfirmed
				continue
			default:
				result.Screens[i] = resultUnmapped
			}
		default:
			result.Screens[i] = resultAmbiguous
		}
		complete = false
	}
	if !complete {
		return fmt.Errorf("%s. Check the cable or return manually using the monitor’s Input menu", result.summary())
	}
	return nil
}

func sameRoutes(a, b Profile) bool {
	first, second := savedRoutes(a), savedRoutes(b)
	if len(first) != len(second) {
		return false
	}
	for i, p := range first {
		q := second[i]
		if p.Screen.ID != q.Screen.ID || p.Home != q.Home || p.Other != q.Other || p.Verified != q.Verified {
			return false
		}
	}
	return true
}
