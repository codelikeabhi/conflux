// Conflux Switch runs locally on the computer that owns a display input.
// The only DDC write available to this backend is Set VCP 60.
package main

import (
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"
	"unicode"
)

type Device struct{ ID, Name string }
type Screen struct{ ID, Name string }
type Reading struct {
	Caps    string
	Current int
}
type hardware interface {
	devices() ([]Device, error)
	screens() ([]Screen, error)
	read(string) (Reading, error)
	set(string, int, int) error // screen, expected current, target
}
type Profile struct {
	Screen          Screen
	Keyboard, Mouse Device
	Home, Other     int // Other == 0 means claim this input only on arrival
	Verified        bool
	Manual          bool
	USB             []string     `json:",omitempty"`
	Second          *SecondRoute `json:",omitempty"`
}
type SecondRoute struct {
	Screen      Screen
	Home, Other int
	Verified    bool
}

func digest(v string) string { return fmt.Sprintf("%x", sha256.Sum256([]byte(v))) }
func clean(v string) string {
	return strings.TrimSpace(strings.Map(func(r rune) rune {
		if unicode.IsPrint(r) {
			return r
		}
		return -1
	}, v))
}
func run(name string, args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, name, args...)
	cmd.Env = append(os.Environ(), "LC_ALL=C")
	out, err := cmd.Output()
	if ctx.Err() != nil {
		return "", fmt.Errorf("%s timed out", filepath.Base(name))
	}
	if err != nil {
		if errors.Is(err, exec.ErrNotFound) {
			if name == "bluetoothctl" {
				return "", errors.New("install BlueZ with bluetoothctl (bluez-utils on Arch)")
			}
			if name == "ddcutil" {
				return "", errors.New("install ddcutil with your package manager and try again")
			}
		}
		if e, ok := err.(*exec.ExitError); ok && len(e.Stderr) > 0 {
			if name == "ddcutil" && strings.Contains(strings.ToLower(string(e.Stderr)), "permission denied") {
				return "", errors.New("DDC access denied. Check ddcutil detect as your regular user and the distribution’s I²C permissions")
			}
			return "", fmt.Errorf("%s: %.240s", filepath.Base(name), clean(string(e.Stderr)))
		}
		return "", err
	}
	return strings.TrimSpace(string(out)), nil
}

var unsupported = errors.New("monitor must advertise at least two distinct VCP 60 inputs and report the current one")

func hexByte(s string) (int, error) {
	if len(s) != 2 {
		return 0, unsupported
	}
	n, err := strconv.ParseUint(s, 16, 8)
	if err != nil {
		return 0, unsupported
	}
	return int(n), nil
}

// Top-level group parser. A nested '60' under another feature is not an input list.
func group(s string) (string, string, error) {
	if len(s) == 0 || s[0] != '(' {
		return "", "", unsupported
	}
	depth := 0
	for i, c := range s {
		if c == '(' {
			depth++
		}
		if c == ')' {
			depth--
			if depth == 0 {
				return s[1:i], strings.TrimSpace(s[i+1:]), nil
			}
		}
	}
	return "", "", unsupported
}
func field(s, key string, features bool) (string, error) {
	var result string
	found := false
	for s = strings.TrimSpace(s); s != ""; {
		i := strings.IndexAny(s, "( \t\r\n")
		if i < 0 {
			i = len(s)
		}
		if i == 0 {
			return "", unsupported
		}
		name := s[:i]
		s = strings.TrimSpace(s[i:])
		if features {
			if _, err := hexByte(name); err != nil {
				return "", err
			}
		}
		var value string
		if strings.HasPrefix(s, "(") {
			var err error
			value, s, err = group(s)
			if err != nil {
				return "", err
			}
		} else if !features {
			return "", unsupported
		}
		if name == key {
			if found {
				return "", unsupported
			}
			found = true
			result = value
		}
	}
	if !found {
		return "", unsupported
	}
	return result, nil
}
func inputs(r Reading) ([]int, error) {
	if len(r.Caps) > 65536 {
		return nil, unsupported
	}
	body, tail, err := group(strings.ToLower(strings.TrimSpace(r.Caps)))
	if err != nil || tail != "" {
		return nil, unsupported
	}
	vcp, err := field(body, "vcp", false)
	if err != nil {
		return nil, err
	}
	raw, err := field(vcp, "60", true)
	if err != nil {
		return nil, err
	}
	var list []int
	for _, token := range strings.Fields(raw) {
		v, err := hexByte(token)
		if err != nil || v == 0 || v == 255 || slices.Contains(list, v) {
			return nil, unsupported
		}
		list = append(list, v)
	}
	if len(list) < 2 || !slices.Contains(list, r.Current) {
		return nil, unsupported
	}
	return list, nil
}
func label(n int) string {
	names := map[int]string{1: "VGA 1", 2: "VGA 2", 3: "DVI 1", 4: "DVI 2", 15: "DisplayPort 1", 16: "DisplayPort 2", 17: "HDMI 1", 18: "HDMI 2"}
	name := names[n]
	if name == "" {
		name = "Monitor input"
	}
	return fmt.Sprintf("%s (0x%02X)", name, n)
}
func (p Profile) valid() bool {
	if p.Screen.ID == "" || p.Home < 1 || p.Home > 254 || p.Other < 0 || p.Other > 254 || p.Home == p.Other {
		return false
	}
	if p.Second != nil {
		q := p.Second
		if !q.Verified || q.Screen.ID == p.Screen.ID || !q.route().valid() || p.Other == 0 {
			return false
		}
	}
	if len(p.USB) != 0 {
		return !p.Manual && p.Keyboard.ID == "" && p.Mouse.ID == "" && validUSB(p.USB)
	}
	if p.Manual {
		return p.Other != 0 && p.Keyboard.ID == "" && p.Mouse.ID == ""
	}
	return p.Keyboard.ID != "" && p.Mouse.ID != "" && p.Keyboard.ID != p.Mouse.ID
}
func snapshot(hw hardware, id string) (Reading, []int, error) {
	r, err := hw.read(id)
	if err != nil {
		return r, nil, err
	}
	ports, err := inputs(r)
	return r, ports, err
}

// Setup checks two distinct advertised inputs. Each Set has a fresh pre-read,
// a single absolute write, a settling interval and an independent readback.
func change(hw hardware, id string, from, to int, wait func(time.Duration)) error {
	r, ports, err := snapshot(hw, id)
	if err != nil {
		return err
	}
	if r.Current != from || from == to || !slices.Contains(ports, to) {
		return errChanged
	}
	if err = hw.set(id, from, to); err != nil {
		return fmt.Errorf("%w: %w", errWrite, err)
	}
	wait(5 * time.Second)
	after, _, err := snapshot(hw, id)
	if err != nil {
		return fmt.Errorf("%w: %w", errLost, err)
	}
	if after.Current != to {
		return fmt.Errorf("%w: monitor reported %s instead of %s", errStale, label(after.Current), label(to))
	}
	return nil
}

func checkRoute(hw hardware, p Profile, to int) (int, error) {
	if !p.valid() || !p.Verified || to == 0 || (to != p.Home && to != p.Other) {
		return 0, errors.New("no verified route for this input")
	}
	r, ports, err := snapshot(hw, p.Screen.ID)
	if err != nil {
		return 0, err
	}
	if !slices.Contains(ports, p.Home) || (p.Other != 0 && !slices.Contains(ports, p.Other)) {
		return 0, errChanged
	}
	if r.Current == to {
		return to, nil
	}
	if p.Other != 0 && r.Current != p.Home && r.Current != p.Other {
		return 0, errUnmapped
	}
	return r.Current, nil
}

func request(hw hardware, p Profile, to int, wait func(time.Duration)) error {
	_, err := requestResult(hw, p, to, wait)
	return err
}

func requestResult(hw hardware, p Profile, to int, wait func(time.Duration)) (string, error) {
	from, err := checkRoute(hw, p, to)
	if err == nil && from == to {
		return resultAlready, nil
	}
	if err == nil {
		err = change(hw, p.Screen.ID, from, to, wait)
	}
	if err != nil {
		return switchFailure(err), err
	}
	return resultConfirmed, nil
}

type presence uint8

const (
	none     presence = 0
	keyboard presence = 1
	mouse    presence = 2
	both     presence = 3
)

func (p Profile) seen(devices []Device) (presence, error) {
	var result presence
	for _, d := range devices {
		var bit presence
		switch d.ID {
		case p.Keyboard.ID:
			bit = keyboard
		case p.Mouse.ID:
			bit = mouse
		default:
			continue
		}
		if result&bit != 0 {
			return none, errors.New("ambiguous device identity")
		}
		result |= bit
	}
	return result, nil
}

type follower struct {
	previous            presence
	last, first, settle time.Time
	ready, departed     bool
}

// Never infer a switch from startup, a failed scan or a sleep gap.
// In arrival mode only claim after a complete departure and a stable return.
func (f *follower) step(p Profile, s presence, now time.Time) int {
	if f.last.IsZero() || now.Sub(f.last) > 10*time.Second || now.Before(f.last) {
		*f = follower{previous: s, last: now, ready: s == both, departed: p.Other == 0 && s == none}
		return 0
	}
	prev := f.previous
	f.previous = s
	f.last = now
	if f.departed {
		if s != both {
			f.settle = time.Time{}
			return 0
		}
		if f.settle.IsZero() {
			f.settle = now
			return 0
		}
		if now.Sub(f.settle) < 2*time.Second {
			return 0
		}
		*f = follower{previous: both, last: now, ready: true}
		return p.Home
	}
	if s == both {
		f.ready = true
		f.first = time.Time{}
		f.settle = time.Time{}
		return 0
	}
	if p.Other == 0 {
		f.departed = s == none
		return 0
	}
	if !f.ready {
		return 0
	}
	if s != none {
		if prev == both {
			f.first = now
		} else if prev != s || now.Sub(f.first) > 20*time.Second {
			f.ready = false
		}
		return 0
	}
	if prev != none {
		if f.first.IsZero() || now.Sub(f.first) > 20*time.Second {
			f.ready = false
			return 0
		}
		f.settle = now
	}
	if f.settle.IsZero() || now.Sub(f.settle) < 2*time.Second {
		return 0
	}
	f.departed = true
	f.settle = time.Time{}
	return p.Other
}
