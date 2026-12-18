package main

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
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
		return p, errors.New("Choose a setup option to get started.")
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

func setup(hw hardware, mode string, wait func(time.Duration)) error {
	return guide{}.configure(hw, mode, wait)
}

func (g guide) configure(hw hardware, mode string, wait func(time.Duration)) error {
	manual := mode == "setup --manual"
	usb := mode == "setup --usb"
	add := mode == "setup --second"
	var primary Profile
	if add {
		var err error
		primary, err = load()
		if err != nil {
			return err
		}
		if primary.Other == 0 {
			return errors.New("adding a second monitor requires a two-way setup")
		}
		manual = true
	}
	intro := "Use full screen here. Wake both computers. Saving replaces the old setup."
	if !manual && !usb {
		intro += " Connect both Bluetooth devices here."
	}
	displays, err := hw.screens()
	if err != nil {
		return err
	}
	if add {
		displays = slices.DeleteFunc(displays, func(s Screen) bool { return s.ID == primary.Screen.ID })
		if len(displays) == 0 {
			return errors.New("no distinct second monitor detected")
		}
		intro = "Show this computer full screen. Choose the same second computer as on your first monitor. Saving replaces the previous second monitor."
	} else if len(displays) == 0 {
		return errors.New(missingDisplay)
	}
	var names []string
	for _, s := range displays {
		names = append(names, s.Name)
	}
	n, err := g.pick("Choose a Monitor", intro, names)
	if err != nil {
		return err
	}
	p := Profile{Screen: displays[n]}
	var r Reading
	var ports []int
	g.working("Reading the monitor’s inputs…", func() { r, ports, err = snapshot(hw, p.Screen.ID) })
	if err != nil {
		return err
	}
	p.Home = r.Current
	arrival := 0
	if usb {
		p.USB, err = g.setupUSB(hw, wait)
		if err != nil {
			return err
		}
		arrival, err = g.pick("Follow Mode", "Two computers need one awake controller. For three or more, set Arrival Mode on each.", []string{"Two Computers — switch both ways from here", "Arrival Mode — switch only when the USB group arrives here"})
		if err != nil {
			return err
		}
	} else if !manual {
		var devices []Device
		g.working("Looking for connected Bluetooth devices…", func() { devices, err = hw.devices() })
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
		n, err = g.pick("Choose a Keyboard", "Choose the connected Bluetooth keyboard to follow.", names)
		if err != nil {
			return err
		}
		p.Keyboard = devices[n]
		names = append(names[:n], names[n+1:]...)
		devices = append(devices[:n], devices[n+1:]...)
		n, err = g.pick("Choose a Mouse", "Choose the matching Bluetooth mouse.", names)
		if err != nil {
			return err
		}
		p.Mouse = devices[n]
		if !p.valid() {
			return errors.New("choose two distinct devices with stable identities")
		}
		arrival, err = g.pick("Follow Mode", "Two computers need one awake controller. For three or more, set Arrival Mode on each.", []string{
			"Two Computers — switch both ways from here",
			"Arrival Mode — switch only when both devices arrive here",
		})
		if err != nil {
			return err
		}
	} else {
		p.Manual = true
	}

	var others []int
	names = nil
	for _, port := range ports {
		if port != p.Home {
			others = append(others, port)
			names = append(names, label(port))
		}
	}
	n, err = g.pick("Other Input", "This computer uses "+label(p.Home)+". Select the port for the other computer. USB-C can appear as DisplayPort.", names)
	if err != nil {
		return err
	}
	target := others[n]
	if arrival == 0 {
		p.Other = target
	}
	details := fmt.Sprintf("%s → %s → %s.\n\nKeep your devices here during the test. If the picture stays away, restore the first input in the monitor’s Input menu.", label(p.Home), label(target), label(p.Home))
	answer, err := g.confirm("Test Both Inputs", details, "Run Test", "TEST")
	if err != nil || answer != "TEST" {
		return errors.New("setup canceled without a write")
	}
	g.working("Testing both inputs. If the picture does not return, use the monitor’s Input menu.", func() { err = roundTrip(hw, p, target, wait) })
	if err != nil {
		return fmt.Errorf("%w. Restore this computer with the monitor controls. No new profile saved", err)
	}
	answer, err = g.confirm("Confirm Both Pictures", "Save only if you saw the other computer and then this one.", "Save Setup", "YES")
	if err != nil || answer != "YES" {
		return errors.New("no new profile saved")
	}
	p.Verified = true
	if add {
		primary.Second = &SecondRoute{p.Screen, p.Home, p.Other, true}
		if err = save(primary); err != nil {
			return err
		}
		fmt.Println("Saved. Home and Other now apply to both monitors. Choose Mixed to split the desk.")
		return nil
	}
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

const usage = "conflux-switch [desktop | scan | report | setup [--manual | --usb | --second] | status | tray | watch [--shortcuts] | shortcuts | home | other | mixed | reverse-mixed]"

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
		if name == "updates" {
			return nil, errors.New("another update operation is in progress. Try again shortly")
		}
		if name == "tray" {
			return nil, errors.New("Conflux tray already running")
		}
		if name == "session" {
			return nil, errors.New("another Conflux session is active. Stop it with Ctrl+C before starting setup or another listener")
		}
		return nil, errors.New("monitor busy. Wait for the current switch to finish")
	}
	return file, nil
}

func action(hw hardware, cmd string) error {
	if cmd == "tray" {
		return runTray(hw)
	}
	listener := cmd == "watch" || cmd == "shortcuts" || cmd == "watch --shortcuts"
	if listener || cmd == "setup" || strings.HasPrefix(cmd, "setup --") {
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
	case "setup", "setup --manual", "setup --usb", "setup --second":
		return setup(hw, cmd, time.Sleep)
	case "report":
		p, _ := load()
		return report(hw, p, os.Stdout)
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
			fmt.Println("Bluetooth unavailable •", err, "• USB Switch Follow and monitor-only setup work without Bluetooth.")
			return nil
		}
		if len(d) < 2 {
			fmt.Println("Bluetooth Follow needs two connected devices. For manual control choose Set Up Monitor Only.")
		}
		for _, v := range d {
			fmt.Println("Connected:", clean(v.Name))
		}
		return nil
	case "watch", "home", "other", "mixed", "reverse-mixed", "status", "shortcuts", "watch --shortcuts":
		p, err := load()
		if err != nil {
			return err
		}
		switch cmd {
		case "watch", "shortcuts", "watch --shortcuts":
			return listen(hw, p, cmd != "shortcuts", cmd != "watch")
		case "home", "other", "mixed", "reverse-mixed":
			return applyPreset(hw, p, cmd, time.Sleep)
		default:
			fmt.Println("Monitor:", clean(p.Screen.Name), "• local:", label(p.Home))
			if p.Other > 0 {
				fmt.Println("Other:", label(p.Other))
			} else {
				fmt.Println("Arrival Mode")
			}
			if p.Second != nil {
				q := p.Second
				fmt.Println("Second monitor:", clean(q.Screen.Name), "• local:", label(q.Home), "• other:", label(q.Other))
				r, _, e := snapshot(hw, q.Screen.ID)
				if e != nil {
					return e
				}
				fmt.Println("Second monitor reports", label(r.Current))
			}
			if len(p.USB) > 0 {
				fmt.Println("USB Switch Follow • learned devices", len(p.USB))
			} else if !p.Manual {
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
	if len(args) > 0 {
		if handled, err := extraCommand(hw, args); handled {
			if err != nil {
				fmt.Fprintln(os.Stderr, err)
				os.Exit(1)
			}
			return
		}
	}
	if len(args) > 0 && args[0] == "clipboard" {
		if client, ok := hw.(interface{ syncClipboard([]string) error }); ok {
			if err := client.syncClipboard(args[1:]); err != nil {
				fmt.Fprintln(os.Stderr, err)
				os.Exit(1)
			}
			return
		}
	}
	if (len(args) == 1 || (len(args) == 2 && args[1] == "--switch")) && args[0] == "send-pointer" {
		if sender, ok := hw.(pointerSource); ok {
			if err := sendPointer(sender, hw, len(args) == 2); err != nil {
				fmt.Fprintln(os.Stderr, err)
				os.Exit(1)
			}
			return
		}
	}
	if len(args) > 0 && args[0] == "receive-pointer" {
		if receiver, ok := hw.(interface{ receivePointer([]string) error }); ok {
			if err := receiver.receivePointer(os.Args[2:]); err != nil {
				fmt.Fprintln(os.Stderr, err)
				os.Exit(1)
			}
			return
		}
	}
	if len(args) == 1 && (args[0] == "--help" || args[0] == "help") {
		fmt.Println(usage)
		fmt.Println(updateUsage)
		fmt.Println("conflux-switch slots | diagnostics | compatibility [QUERY] | recover [1 | 2 | all] | handback 1 | 2")
		fmt.Println("conflux-switch nearby pair | temporary | transfer")
		fmt.Println("conflux-switch transfer receive [FOLDER] | send HOST FILE | text HOST")
		if _, ok := hw.(interface{ receivePointer([]string) error }); ok {
			fmt.Println("conflux-switch clipboard [host | pair HOST | temporary [HOST] | address HOST | status | pause | resume | forget]")
			fmt.Println("conflux-switch send-pointer [--switch]  Share the mouse, optionally follow a verified route")
			fmt.Println("conflux-switch receive-pointer   Receive the other computer’s pointer")
		}
		return
	}
	if len(args) == 2 && ((args[0] == "watch" && args[1] == "--shortcuts") || (args[0] == "setup" && slices.Contains([]string{"--manual", "--usb", "--second"}, args[1]))) {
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
			follow := "Bluetooth Follow"
			if len(p.USB) > 0 {
				follow = "USB Switch Follow"
			}
			option, e := choose("Keyboard Shortcuts", []string{"Shortcuts Only", "Shortcuts + " + follow})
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
			if p.Second != nil {
				add("Mixed — This Computer on Screen 1", "mixed")
				add("Reverse Mixed — This Computer on Screen 2", "reverse-mixed")
			}
			add("Set Up Second Monitor", "setup --second")
		}
		add("Show Tray Menu", "tray")
		add("Keyboard Shortcuts", "shortcuts")
		if !p.Manual {
			add("Follow Devices", "watch")
		}
		add("View Setup", "status")
	}
	add("Check Compatibility (Read Only)", "scan")
	add("Compatibility Report (Read Only)", "report")
	add("Set Up Devices and Monitor", "setup")
	add("Set Up USB Switch", "setup --usb")
	add("Set Up Monitor Only", "setup --manual")
	add("Quit", "quit")
	return
}
