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
	if errors.Is(err, os.ErrNotExist) {
		return p, errors.New("Choose Set Up Devices and Monitor or Set Up Monitor Only to get started.")
	}
	if err != nil {
		return p, fmt.Errorf("cannot open saved setup: %w", err)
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

const missingDisplay = "No compatible display. Enable DDC/CI, wake the screen and check the cable. For the LG 34U640B, use Conflux on Mac."

func setup(hw hardware, manual bool) error {
	fmt.Println("Show this computer full screen and wake the other computer.")
	if !manual {
		fmt.Println("Connect your Bluetooth keyboard and mouse here before continuing.")
	}
	displays, err := hw.screens()
	if err != nil {
		return err
	}
	if len(displays) == 0 {
		return errors.New(missingDisplay)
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
	mode := 0
	if !manual {
		devices, err := hw.devices()
		if err != nil {
			return fmt.Errorf("%w. For shortcuts without Bluetooth, choose Set Up Monitor Only", err)
		}
		if len(devices) < 2 {
			return errors.New("connect a Bluetooth keyboard and mouse or choose Set Up Monitor Only")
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
		mode, err = choose("How should switching work?", []string{
			"Two Computers — switch both ways from here",
			"Arrival Mode — switch only when both devices arrive here",
		})
		if err != nil {
			return err
		}
	} else {
		p.Manual = true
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
	fmt.Printf("\nTest %s → %s → %s.\n", label(p.Home), label(target), label(p.Home))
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
	if manual {
		fmt.Println("Saved. Choose Keyboard Shortcuts or switch from the menu.")
	} else {
		fmt.Println("Saved. Choose Follow Devices to start.")
	}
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

const usage = "conflux-switch [scan | setup [--manual] | status | watch [--shortcuts] | shortcuts | home | other]"

// An OS lock is released even when a terminal closes or the process crashes.
func acquire(name string) (*os.File, error) {
	path, err := configPath()
	if err != nil {
		return nil, err
	}
	dir := filepath.Dir(path)
	if err = os.MkdirAll(dir, 0700); err != nil {
		return nil, err
	}
	file, err := os.OpenFile(filepath.Join(dir, name+".lock"), os.O_CREATE|os.O_RDWR, 0600)
	if err != nil {
		return nil, err
	}
	if err = lockFile(file); err != nil {
		file.Close()
		if name == "session" {
			return nil, errors.New("another Conflux session is active. Stop it with Ctrl+C before starting setup or another listener")
		}
		return nil, errors.New("monitor busy. Wait for the current switch to finish")
	}
	return file, nil
}

func action(hw hardware, cmd string) error {
	listener := cmd == "watch" || cmd == "shortcuts" || cmd == "watch --shortcuts"
	if listener || cmd == "setup" || cmd == "setup --manual" {
		session, err := acquire("session")
		if err != nil {
			return err
		}
		defer session.Close()
	}
	if !listener {
		transaction, err := acquire("display")
		if err != nil {
			return err
		}
		defer transaction.Close()
	}
	switch cmd {
	case "setup", "setup --manual":
		return setup(hw, cmd == "setup --manual")
	case "scan":
		displays, err := hw.screens()
		if err != nil {
			return err
		}
		if len(displays) == 0 {
			fmt.Println(missingDisplay)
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
			return fmt.Errorf("Bluetooth unavailable: %w. Set Up Monitor Only works without Bluetooth", err)
		}
		if len(d) < 2 {
			fmt.Println("Bluetooth Follow needs two connected devices. For manual control choose Set Up Monitor Only.")
		}
		for _, v := range d {
			fmt.Println("Connected:", clean(v.Name))
		}
		return nil
	case "watch", "home", "other", "status", "shortcuts", "watch --shortcuts":
		p, err := load()
		if err != nil {
			return err
		}
		switch cmd {
		case "watch", "shortcuts", "watch --shortcuts":
			return listen(hw, p, cmd != "shortcuts", cmd != "watch")
		case "home":
			return request(hw, p, p.Home, time.Sleep)
		case "other":
			if p.Other == 0 {
				return errors.New("Arrival Mode only selects this computer")
			}
			return request(hw, p, p.Other, time.Sleep)
		default:
			fmt.Println("Monitor:", clean(p.Screen.Name), "• local:", label(p.Home))
			if p.Other > 0 {
				fmt.Println("Other:", label(p.Other))
			} else {
				fmt.Println("Arrival Mode")
			}
			if !p.Manual {
				fmt.Println("Devices:", clean(p.Keyboard.Name), "/", clean(p.Mouse.Name))
			}
			r, _, err := snapshot(hw, p.Screen.ID)
			if err != nil {
				return err
			}
			fmt.Println("Monitor reports", label(r.Current))
			return nil
		}
	default:
		return errors.New(usage)
	}
}
func menu(hw hardware) {
	args := os.Args[1:]
	if len(args) == 1 && (args[0] == "--help" || args[0] == "help") {
		fmt.Println(usage)
		return
	}
	if len(args) == 2 && ((args[0] == "watch" && args[1] == "--shortcuts") || (args[0] == "setup" && args[1] == "--manual")) {
		args = []string{strings.Join(args, " ")}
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
	fmt.Println("Conflux Switch")
	for {
		p, loadErr := load()
		if loadErr != nil {
			fmt.Println(loadErr)
		}
		labels, commands := menuOptions(p)
		n, err := choose("Choose an Action", labels)
		if err != nil || commands[n] == "quit" {
			return
		}
		if commands[n] == "shortcuts" && !p.Manual {
			option, e := choose("Keyboard Shortcuts", []string{"Shortcuts Only", "Shortcuts + Bluetooth Follow"})
			if e != nil {
				continue
			}
			if option == 1 {
				commands[n] = "watch --shortcuts"
			}
		}
		if err = action(hw, commands[n]); err != nil {
			if errors.Is(err, io.EOF) {
				return
			}
			fmt.Println(err)
		}
	}
}

func menuOptions(p Profile) (labels, commands []string) {
	add := func(label, cmd string) { labels = append(labels, label); commands = append(commands, cmd) }
	if p.Verified && p.valid() {
		add("This Computer", "home")
		if p.Other != 0 {
			add("Other Computer", "other")
		}
		add("Keyboard Shortcuts", "shortcuts")
		if !p.Manual {
			add("Follow Devices", "watch")
		}
		add("View Setup", "status")
	}
	add("Check Compatibility (Read Only)", "scan")
	add("Set Up Devices and Monitor", "setup")
	add("Set Up Monitor Only", "setup --manual")
	add("Quit", "quit")
	return
}
