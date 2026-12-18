package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"runtime"
	"strings"
	"sync"
	"time"
)

// Text and graphical setup share one state machine, including both explicit
// confirmations, the verified round trip, and the single atomic profile save.
type panel struct {
	title, details string
	items          []string
	accept         string
}
type graphical interface {
	show(panel) (int, error)
	working(string, func())
}
type guide struct{ view graphical }

var canceled = errors.New("canceled")

func (g guide) pick(title, details string, items []string) (int, error) {
	if g.view == nil {
		fmt.Println(details)
		return choose(title, items)
	}
	if len(items) == 0 {
		return 0, errors.New("no available choices")
	}
	names := make([]string, len(items))
	for i, s := range items {
		names[i] = clean(s)
	}
	v, err := g.view.show(panel{title, details, names, "Continue"})
	if err == nil && (v < 0 || v >= len(items)) {
		return 0, canceled
	}
	return v, err
}
func (g guide) confirm(title, details, accept, token string) (string, error) {
	if g.view == nil {
		fmt.Println(details)
		return prompt("Type " + token + " to continue or Enter to cancel.")
	}
	_, err := g.view.show(panel{title, details, nil, accept})
	if err != nil {
		return "", err
	}
	return token, nil
}
func (g guide) working(text string, task func()) {
	if g.view == nil {
		task()
		return
	}
	g.view.working(text, task)
}

type desktopAgent struct {
	mu      sync.Mutex
	running bool
	text    string
	stop    context.CancelFunc
	done    chan struct{}
}

func (a *desktopAgent) state() (bool, string) {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.running, a.text
}

func (a *desktopAgent) start(hw hardware, p Profile, follow, keys bool) {
	ctx, cancel := context.WithCancel(context.Background())
	a.stop = cancel
	a.done = make(chan struct{})
	a.mu.Lock()
	a.running = true
	a.text = ""
	a.mu.Unlock()
	go func() {
		defer close(a.done)
		err := service(ctx, hw, p, follow, keys, func(text string) {
			a.mu.Lock()
			a.text = text
			a.mu.Unlock()
		})
		a.mu.Lock()
		a.running = false
		a.text = "Paused"
		if err != nil && ctx.Err() == nil {
			a.text = err.Error()
		}
		a.mu.Unlock()
	}()
}
func (a *desktopAgent) pause() {
	if a.stop != nil {
		a.stop()
		<-a.done
		a.stop = nil
	}
}

func desktopActions(p Profile, active bool) []trayAction {
	var items []trayAction
	if active {
		items = append(items, trayAction{"Check Background Status", "status"}, trayAction{"Pause Follow and Shortcuts", "pause"})
	}
	if p.Verified && p.valid() {
		items = append(items, trayAction{"Minimize to Tray", "minimize"})
		if !active {
			if !p.Manual {
				items = append(items, trayAction{"Follow Devices", "watch"}, trayAction{"Follow Devices + Keyboard Shortcuts", "watch --shortcuts"})
			}
			items = append(items, trayAction{"Keyboard Shortcuts", "shortcuts"})
		}
		tray := newTray(p, nil)
		items = append(items, tray.items[:len(tray.items)-1]...)
	}
	items = append(items, trayAction{"Compatibility Report", "report"})
	if !active {
		items = append(items, trayAction{"Set Up Bluetooth Follow", "setup"}, trayAction{"Set Up USB Switch", "setup --usb"}, trayAction{"Set Up Monitor Only", "setup --manual"})
		if p.Verified && p.Other != 0 {
			items = append(items, trayAction{"Set Up Second Monitor", "setup --second"})
		}
	}
	return append(items, trayAction{"Quit Conflux", "quit"})
}

func desktop(hw hardware, view graphical) error {
	g := guide{view}
	info := func(title, details string) error {
		_, err := view.show(panel{title, details, nil, ""})
		if errors.Is(err, canceled) {
			return nil
		}
		return err
	}
	lock, err := acquire("session")
	if err != nil {
		return info("Conflux Is Busy", "Check the system tray for Conflux. Close any other active session before starting setup.")
	}
	defer lock.Close()
	var a desktopAgent
	defer a.pause()
	for {
		p, loadErr := load()
		active, status := a.state()
		intro := "Check your monitor or choose how to switch."
		if loadErr == nil {
			intro = clean(p.Screen.Name) + "  •  " + label(p.Home)
			if p.Second != nil {
				intro += "  •  Two monitors"
			}
			if p.Other == 0 {
				intro += "  •  Arrival Mode"
			}
			if active {
				intro += "\nBackground controls enabled. Pause before editing your setup."
			}
			if status != "" && !active {
				intro += "\n" + status
			}
		}
		actions := desktopActions(p, active)
		clipboard, hasClipboard := hw.(interface{ clipboardUI() error })
		if hasClipboard {
			actions = append([]trayAction{{"Clipboard Sync", "clipboard"}}, actions...)
		}
		labels := make([]string, len(actions))
		for i, item := range actions {
			labels[i] = item.title
		}
		n, err := view.show(panel{"Your Desk", intro, labels, "Open"})
		if errors.Is(err, canceled) {
			return nil
		}
		if err != nil {
			return err
		}
		if n < 0 || n >= len(actions) {
			return canceled
		}
		cmd := actions[n].command
		switch cmd {
		case "clipboard":
			err = clipboard.clipboardUI()
		case "quit":
			return nil
		case "status":
			running, text := a.state()
			if running && text == "" {
				text = "Waiting for the desktop to register shortcuts."
			}
			err = info("Background Status", text)
		case "pause":
			view.working("Pausing after the current operation…", a.pause)
		case "watch", "watch --shortcuts", "shortcuts":
			var how []string
			if cmd != "shortcuts" {
				if len(p.USB) > 0 {
					how = append(how, "Allow a few seconds for the USB switch to settle. Losing power to the group can also switch the picture.")
				} else {
					how = append(how, "Move the keyboard and mouse about five seconds apart. Sleeping devices can resemble a switch.")
				}
			}
			if cmd != "watch" {
				keyset, e := bindings(p, os.Getenv("CONFLUX_KEYS"))
				if e != nil {
					err = e
					break
				}
				for _, k := range keyset {
					how = append(how, k.title+"   "+keyHint(k.key))
				}
			}
			how = append(how, "Minimize to Tray for background control. Closing Conflux stops these controls.")
			_, err = view.show(panel{actions[n].title, strings.Join(how, "\n\n"), nil, "Enable"})
			if err == nil {
				a.pause()
				a.start(hw, p, cmd != "shortcuts", cmd != "watch")
			}
		case "minimize":
			var quit bool
			quit, err = desktopTray(hw, p, view, &a)
			if quit {
				return nil
			}
		case "report":
			var b strings.Builder
			err = withDisplay(func() error {
				var e error
				view.working("Checking monitor compatibility without changing the picture…", func() { e = report(hw, p, &b) })
				return e
			})
			if err == nil {
				err = info("Compatibility Report", b.String())
			}
		case "home", "other", "mixed", "reverse-mixed":
			view.working("Verifying the monitor input…", func() { err = action(hw, cmd) })
		default:
			err = withDisplay(func() error { return g.configure(hw, cmd, time.Sleep) })
			if err == nil {
				err = info("Setup Saved", "Choose a destination or enable background controls in Conflux.")
			}
		}
		if err != nil && !errors.Is(err, canceled) {
			if e := info("Conflux", err.Error()); e != nil {
				return e
			}
		}
	}
}

func withDisplay(run func() error) error {
	lock, err := acquire("display")
	if err != nil {
		return err
	}
	defer lock.Close()
	return run()
}

func desktopTray(hw hardware, p Profile, view graphical, agent *desktopAgent) (bool, error) {
	provider, ok := hw.(trayProvider)
	if !ok {
		return false, errors.New("tray unavailable")
	}
	lock, err := acquire("tray")
	if err != nil {
		return false, err
	}
	defer lock.Close()
	m := newTray(p, func(cmd string) error {
		err := action(hw, cmd)
		if err != nil {
			view.show(panel{"Switch Stopped", err.Error(), nil, ""})
		}
		return err
	})
	m.desktop = true
	m.items = append(m.items[:len(m.items)-1], trayAction{"Open Conflux", "open"}, trayAction{"Quit Conflux", "quit"})
	m.agent = agent
	err = provider.tray(m)
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.closed && !m.reopen, err
}

func keyHint(key byte) string {
	if runtime.GOOS == "windows" {
		return "Ctrl + Alt + Shift + " + string(key)
	}
	return "Ctrl + Super + " + string(key) + " (subject to desktop approval)"
}
