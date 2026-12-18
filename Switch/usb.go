package main

import (
	"errors"
	"fmt"
	"slices"
	"strings"
	"time"
)

// A USB switch physically moves a group of peripherals, including a hub if
// present. Learn the whole group rather than guessing from a single VID/PID.
// IDs are local hashes. No serial numbers or input events are saved.
type usbProvider interface {
	usbDevices() ([]Device, error)
}

type usbSet map[string]string

func usbScan(hw hardware) (usbSet, error) {
	provider, ok := hw.(usbProvider)
	if !ok {
		return nil, errors.New("USB discovery unavailable")
	}
	devices, err := provider.usbDevices()
	if err != nil {
		return nil, err
	}
	set := usbSet{}
	for _, d := range devices {
		if _, found := set[d.ID]; found || d.ID == "" {
			return nil, errors.New("ambiguous USB identity")
		}
		set[d.ID] = clean(d.Name)
	}
	return set, nil
}

func (s usbSet) minus(other usbSet) []string {
	var ids []string
	for id := range s {
		if _, present := other[id]; !present {
			ids = append(ids, id)
		}
	}
	slices.Sort(ids)
	return ids
}

// Require a stable departure followed by the exact original USB topology.
// No keyboard input is needed while the switch is pointing at the other host.
func learnUSB(hw hardware, wait func(time.Duration)) ([]string, error) {
	return captureUSB(hw, wait, nil)
}

func captureUSB(hw hardware, wait func(time.Duration), names *[]string) ([]string, error) {
	before, err := usbScan(hw)
	if err != nil {
		return nil, err
	}
	if len(before) == 0 {
		return nil, errors.New("connect the USB switch to this computer first")
	}
	fmt.Println("Press the USB switch now. Wait 8 seconds, then press it again.")
	var group []string
	stable, returned := 0, 0
	for i := 0; i < 35; i++ {
		wait(time.Second)
		current, err := usbScan(hw)
		if err != nil {
			return nil, err
		}
		if len(current.minus(before)) > 0 {
			return nil, errors.New("unexpected USB connection, check the switch and try again")
		}
		missing := before.minus(current)
		if len(missing) == 0 {
			if stable < 4 {
				stable = 0
				continue
			}
			returned++
			if returned == 3 {
				fmt.Println("Moved with the USB switch")
				for _, id := range group {
					if names != nil {
						*names = append(*names, before[id])
					} else {
						fmt.Println(" •", before[id])
					}
				}
				return group, nil
			}
			continue
		}
		returned = 0
		if stable >= 4 {
			// Devices may reappear at different times. A new departure
			// does not belong to the learned group.
			for _, id := range missing {
				if !slices.Contains(group, id) {
					return nil, errors.New("USB group changed during learning, try again")
				}
			}
		} else if slices.Equal(missing, group) {
			stable++
		} else {
			stable = 1
			group = missing
		}
	}
	return nil, errors.New("no stable USB round trip detected in 35 seconds. Check that the switch actually disconnects the devices")
}

func (g guide) setupUSB(hw hardware, wait func(time.Duration)) ([]string, error) {
	answer, err := g.confirm("Learn Your USB Switch", "Start with the USB switch connected here. Eject storage safely. After starting, press the switch, wait eight seconds and press it again. Keep other USB connections unchanged.", "Start Learning", "LEARN")
	if err != nil || answer != "LEARN" {
		return nil, errors.New("USB setup canceled")
	}
	var names, group []string
	g.working("Press the switch now. Wait eight seconds, then press again. The picture stays here.", func() { group, err = captureUSB(hw, wait, &names) })
	if err != nil {
		return nil, err
	}
	answer, err = g.confirm("Confirm USB Devices", strings.Join(names, "\n")+"\n\nDid all of these devices move together? Losing power to this group can also trigger a switch.", "Use This Group", "YES")
	if err != nil || answer != "YES" {
		return nil, errors.New("USB setup canceled")
	}
	return group, nil
}

func validUSB(ids []string) bool {
	if !slices.IsSorted(ids) {
		return false
	}
	for i, id := range ids {
		if len(id) != 64 || strings.Trim(id, "0123456789abcdef") != "" || i > 0 && id == ids[i-1] {
			return false
		}
	}
	return len(ids) != 0
}

type usbPresence uint8

const (
	usbPartial usbPresence = iota
	usbAway
	usbHere
)

type usbFollower struct {
	background        []string
	last, since       time.Time
	candidate, stable usbPresence
}

func usbState(p Profile, current usbSet) (usbPresence, []string) {
	group := usbSet{}
	for _, id := range p.USB {
		group[id] = ""
	}
	others := current.minus(group)
	switch len(group.minus(current)) {
	case 0:
		return usbHere, others
	case len(group):
		return usbAway, others
	default:
		return usbPartial, others // partial USB group
	}
}

// Time comparisons use wall time because the monotonic clock may pause
// during suspend. A scan failure, sleep gap or unrelated device change
// disarms pending transfers. Never infer direction from the first sample.
func (f *usbFollower) poll(hw hardware, p Profile, now time.Time) (int, string) {
	now = now.Round(0)
	current, err := usbScan(hw)
	if err != nil {
		*f = usbFollower{}
		return 0, "USB paused • " + err.Error()
	}
	s, others := usbState(p, current)
	if f.last.IsZero() || now.Sub(f.last) > 5*time.Second || now.Before(f.last) || !slices.Equal(f.background, others) {
		*f = usbFollower{background: others, stable: usbPartial}
	}
	f.last = now
	if s != f.candidate || f.since.IsZero() {
		f.candidate, f.since = s, now
	}
	if s != usbAway && s != usbHere {
		if now.Sub(f.since) > 5*time.Second {
			f.stable = usbPartial
		}
		return 0, "USB group incomplete"
	}
	if now.Sub(f.since) < 3*time.Second {
		return 0, "Checking USB switch…"
	}
	prev := f.stable
	f.stable = s
	if s == usbHere {
		if prev == usbAway {
			return p.Home, "USB here"
		}
		return 0, "USB here"
	}
	if prev == usbHere {
		return p.Other, "USB away"
	}
	return 0, "USB away"
}

// DDC reads can take several seconds. Recheck the USB group immediately
// before each write so a reversed switch cancels pending monitor changes.
type usbGuard struct {
	hardware
	profile  Profile
	expected usbFollower
}

func (g usbGuard) set(id string, from, to int) error {
	current, err := usbScan(g.hardware)
	if err != nil {
		return err
	}
	s, others := usbState(g.profile, current)
	if s != g.expected.stable || !slices.Equal(others, g.expected.background) {
		return errors.New("USB changed during verification, request canceled")
	}
	return g.hardware.set(id, from, to)
}
