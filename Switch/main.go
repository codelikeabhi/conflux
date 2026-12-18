package main

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

var reader = bufio.NewReader(os.Stdin)

func prompt(title string) (string, error) {
	fmt.Print(title + " ")
	s, e := reader.ReadString('\n')
	return strings.TrimSpace(s), e
}
func choose(title string, items []string) (int, error) {
	if len(items) == 0 {
		return 0, fmt.Errorf("%s — no choices available", title)
	}
	fmt.Println("\n" + title)
	for i, v := range items {
		fmt.Printf("  %d. %s\n", i+1, clean(v))
	}
	for {
		s, err := prompt("Number (Enter cancels)")
		if err != nil {
			return 0, err
		}
		if s == "" {
			return 0, errors.New("canceled")
		}
		n, err := strconv.Atoi(s)
		if err == nil && n >= 1 && n <= len(items) {
			return n - 1, nil
		}
	}
}
func configPath() (string, error) {
	dir, err := os.UserConfigDir()
	return filepath.Join(dir, "Conflux", "switch.json"), err
}
func load() (Profile, error) {
	var p Profile
	path, err := configPath()
	if err != nil {
		return p, err
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return p, errors.New("run setup first")
	}
	if json.Unmarshal(data, &p) != nil || !p.valid() || !p.Verified {
		return Profile{}, errors.New("invalid profile, run setup again")
	}
	return p, nil
}
func save(p Profile) error {
	if !p.valid() || !p.Verified {
		return errors.New("incomplete setup")
	}
	path, err := configPath()
	if err != nil {
		return err
	}
	if err = os.MkdirAll(filepath.Dir(path), 0700); err != nil {
		return err
	}
	f, err := os.CreateTemp(filepath.Dir(path), "switch-")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	err = json.NewEncoder(f).Encode(p)
	closeErr := f.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), path)
}
func setup(hw hardware) error {
	fmt.Println("Connect both devices here and use full screen.")
	displays, err := hw.screens()
	if err != nil {
		return err
	}
	var names []string
	for _, s := range displays {
		names = append(names, s.Name)
	}
	n, err := choose("Choose a Monitor", names)
	if err != nil {
		return err
	}
	p := Profile{Screen: displays[n]}
	r, ports, err := snapshot(hw, p.Screen.ID)
	if err != nil {
		return err
	}
	p.Home = r.Current
	devices, err := hw.devices()
	if err != nil {
		return err
	}
	if len(devices) < 2 {
		return errors.New("connect a Bluetooth keyboard and mouse, then try again")
	}
	names = nil
	for _, d := range devices {
		names = append(names, d.Name)
	}
	n, err = choose("Choose a Keyboard", names)
	if err != nil {
		return err
	}
	p.Keyboard = devices[n]
	names = append(names[:n], names[n+1:]...)
	devices = append(devices[:n], devices[n+1:]...)
	n, err = choose("Choose a Mouse", names)
	if err != nil {
		return err
	}
	p.Mouse = devices[n]
	if !p.valid() {
		return errors.New("choose two distinct devices with stable identities")
	}
	mode, err := choose("How should switching work?", []string{
		"Two Computers — switch both ways from here",
		"Arrival Mode — switch only when both devices arrive here",
	})
	if err != nil {
		return err
	}
	fmt.Println("Current input", label(p.Home))
	fmt.Println("Check the port. USB-C can appear as DisplayPort.")
	var others []int
	names = nil
	for _, port := range ports {
		if port != p.Home {
			others = append(others, port)
			names = append(names, label(port))
		}
	}
	n, err = choose("Choose a Second Connected Input", names)
	if err != nil {
		return err
	}
	target := others[n]
	if mode == 0 {
		p.Other = target
	}
	fmt.Printf("\nTest %s → %s → %s. Keep both devices here.\n", label(p.Home), label(target), label(p.Home))
	fmt.Println("If the test stalls, return via the monitor’s Input menu.")
	fmt.Println("Automatic return requires a reply from the monitor.")
	answer, err := prompt("Type TEST to switch away and back, or Enter to cancel.")
	if err != nil || answer != "TEST" {
		return errors.New("setup canceled without a write")
	}
	if err = roundTrip(hw, p, target, time.Sleep); err != nil {
		return fmt.Errorf("%w. Restore this computer with the monitor controls. No new profile saved", err)
	}
	answer, err = prompt("Did the other picture appear and this one return? Type YES to save.")
	if err != nil || answer != "YES" {
		return errors.New("no new profile saved")
	}
	p.Verified = true
	if err = save(p); err != nil {
		return err
	}
	fmt.Println("Saved. Choose Follow Devices to start.")
	return nil
}
func roundTrip(hw hardware, p Profile, target int, wait func(time.Duration)) error {
	if !p.valid() || target == p.Home || target == 0 {
		return errors.New("invalid test")
	}
	if err := change(hw, p.Screen.ID, p.Home, target, wait); err != nil {
		return err
	}
	wait(4 * time.Second)
	return change(hw, p.Screen.ID, target, p.Home, wait)
}
func watch(hw hardware, p Profile) error {
	fmt.Println("Following devices. Ctrl+C stops switching.")
	if p.Other == 0 {
		fmt.Println("Arrival Mode selects this input only.")
	} else {
		fmt.Println("Switch devices about five seconds apart.")
	}
	var f follower
	var last string
	for {
		d, err := hw.devices()
		state, matchErr := p.seen(d)
		if err == nil {
			err = matchErr
		}
		if err != nil {
			f = follower{}
			if last != err.Error() {
				fmt.Println("Paused:", err)
				last = err.Error()
			}
		} else {
			status := []string{"Both away", "Only keyboard here", "Only mouse here", "Both here"}[state]
			if status != last {
				fmt.Println(status)
				last = status
			}
			target := f.step(p, state, time.Now())
			if target != 0 {
				fmt.Println("Requesting", label(target))
				if err = request(hw, p, target, time.Sleep); err != nil {
					return fmt.Errorf("%w. Follow stopped. Recover with the monitor's Input menu", err)
				}
				fmt.Println("Monitor reports", label(target))
				// Preserve a return that happened during a slow DDC readback.
				f.last = time.Now()
			}
		}
		time.Sleep(1500 * time.Millisecond)
	}
}

func action(hw hardware, cmd string) error {
	switch cmd {
	case "setup":
		return setup(hw)
	case "scan":
		displays, err := hw.screens()
		if err != nil {
			return err
		}
		if len(displays) == 0 {
			fmt.Println("No eligible external display. Check DDC/CI and the display cable.")
		}
		for _, s := range displays {
			fmt.Println("Monitor:", clean(s.Name))
			r, ports, e := snapshot(hw, s.ID)
			if e != nil {
				fmt.Println("  Unavailable:", e)
				continue
			}
			for _, v := range ports {
				mark := ""
				if v == r.Current {
					mark = " • current"
				}
				fmt.Println(" ", label(v)+mark)
			}
		}
		d, err := hw.devices()
		if err != nil {
			return err
		}
		for _, v := range d {
			fmt.Println("Connected:", clean(v.Name))
		}
		return nil
	case "watch", "home", "other", "status":
		p, err := load()
		if err != nil {
			return err
		}
		switch cmd {
		case "watch":
			return watch(hw, p)
		case "home":
			return request(hw, p, p.Home, time.Sleep)
		case "other":
			return request(hw, p, p.Other, time.Sleep)
		default:
			fmt.Println("Monitor:", clean(p.Screen.Name), "• local:", label(p.Home))
			if p.Other > 0 {
				fmt.Println("Other:", label(p.Other))
			} else {
				fmt.Println("Arrival Mode")
			}
			fmt.Println("Devices:", clean(p.Keyboard.Name), "/", clean(p.Mouse.Name))
			r, _, err := snapshot(hw, p.Screen.ID)
			if err != nil {
				return err
			}
			fmt.Println("Monitor reports", label(r.Current))
			return nil
		}
	default:
		return errors.New("usage: conflux-switch [scan | setup | status | watch | home | other]")
	}
}
func menu(hw hardware) {
	args := os.Args[1:]
	if len(args) == 1 && (args[0] == "--help" || args[0] == "help") {
		fmt.Println("conflux-switch [scan | setup | status | watch | home | other]")
		return
	}
	if len(args) > 0 {
		if len(args) != 1 {
			fmt.Fprintln(os.Stderr, "Pass one command at a time.")
			os.Exit(1)
		}
		if err := action(hw, args[0]); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		return
	}
	fmt.Println("Conflux • Bluetooth Monitor Switching")
	for {
		n, err := choose("Choose an Action", []string{"Check Compatibility (Read Only)", "Set Up Devices and Monitor", "Follow Devices", "View Setup", "This Computer", "Other Computer", "Quit"})
		if err != nil || n == 6 {
			return
		}
		if err = action(hw, []string{"scan", "setup", "watch", "status", "home", "other"}[n]); err != nil {
			if errors.Is(err, io.EOF) {
				return
			}
			fmt.Println(err)
		}
	}
}
