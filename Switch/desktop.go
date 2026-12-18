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

const appTitle = "Conflux"

// Keep the first screen focused on destinations. Only the initial setup
// shows all of the ways to configure a monitor.
func setupActions(p Profile) []trayAction {
	a := []trayAction{{"Set Up Bluetooth Follow", "setup"}, {"Set Up USB Switch", "setup --usb"}, {"Set Up Monitor Only", "setup --manual"}}
	if p.Verified && p.Other != 0 {
		a = append(a, trayAction{"Set Up Second Monitor", "setup --second"})
	}
	return a
}

func backgroundActions(p Profile) []trayAction {
	var a []trayAction
	if !p.Manual {
		a = append(a, trayAction{"Follow Devices", "watch"}, trayAction{"Follow Devices + Keyboard Shortcuts", "watch --shortcuts"})
	}
	a = append(a, trayAction{"Keyboard Shortcuts", "shortcuts"})
	if p.Other != 0 && (restoreAvailable() || restoreEnabled()) {
		title := "Enable Window Restoration"
		if restoreEnabled() {
			title = "Disable Window Restoration"
		}
		a = append(a, trayAction{title, "restore"})
	}
	return a
}

func desktopActions(p Profile, active bool) []trayAction {
	var items []trayAction
	if p.Verified && p.valid() {
		tray := newTray(p, nil)
		items = append(items, tray.items[:len(tray.items)-1]...)
		if active {
			items = append(items, trayAction{"Check Background Status", "status"}, trayAction{"Pause Follow and Shortcuts", "pause"})
		} else {
			items = append(items, trayAction{"Background Controls…", "background"}, trayAction{"Monitor Setup…", "settings"})
		}
		items = append(items, trayAction{"Minimize to Tray", "minimize"})
	} else if !active {
		items = setupActions(p)
	} else {
		items = append(items, trayAction{"Pause Follow and Shortcuts", "pause"})
	}
	return append(items, trayAction{"Compatibility Report", "report"}, trayAction{"Quit Conflux", "quit"})
}

func chooseAction(view graphical, title, details, accept string, actions []trayAction) (trayAction, error) {
	labels := make([]string, len(actions))
	for i, item := range actions {
		labels[i] = item.title
	}
	n, err := view.show(panel{title, details, labels, accept})
	if err != nil {
		return trayAction{}, err
	}
	if n < 0 || n >= len(actions) {
		return trayAction{}, canceled
	}
	return actions[n], nil
}

func waitForProgress(done <-chan struct{}) bool {
	// A quick refresh should not flash a separate window.
	timer := time.NewTimer(400 * time.Millisecond)
	defer timer.Stop()
	select {
	case <-done:
		return false
	case <-timer.C:
		return true
	}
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
	if _, ok := hw.(interface{ clipboardUI() error }); ok {
		stopUpdates := startUpdateScheduler()
		defer stopUpdates()
	}
	var a desktopAgent
	defer a.pause()
	for {
		p, loadErr := load()
		active, status := a.state()
		intro := "Choose a tool or set up your monitor."
		if loadErr == nil {
			intro = clean(p.Screen.Name) + "  •  " + label(p.Home)
			if p.Second != nil {
				intro += "  •  Two monitors"
			}
			if p.Other == 0 {
				intro += "  •  Arrival Mode"
			}
			if active {
				intro += "\nPause background controls to edit setup."
			}
			if status != "" && !active {
				intro += "\n" + status
			}
		}
		actions := desktopActions(p, active)
		clipboard, hasClipboard := hw.(interface{ clipboardUI() error })
		if hasClipboard {
			actions = append([]trayAction{{"Clipboard Sync", "clipboard"}, {"Send or Receive…", "transfer"}, {"Tools…", "tools"}}, actions...)
		}
		selected, err := chooseAction(view, "Your Desk", intro, "Open", actions)
		if errors.Is(err, canceled) {
			return nil
		}
		if err != nil {
			return err
		}
		switch selected.command {
		case "background":
			selected, err = chooseAction(view, "Background Controls", "Choose what stays active while Conflux is open.", "Next", backgroundActions(p))
		case "settings":
			selected, err = chooseAction(view, "Monitor Setup", "Your saved setup stays in place until you confirm a new one.", "Next", setupActions(p))
		}
		if errors.Is(err, canceled) {
			continue
		}
		if err != nil {
			return err
		}
		cmd := selected.command
		switch cmd {
		case "transfer":
			err = transferUI(view)
		case "tools":
			err = deskTools(hw, p, view)
		case "restore":
			if !restoreEnabled() {
				_, err = view.show(panel{"Restore Windows", "Save window positions on this computer when switching away. Restore eligible windows on return. Positions expire after eight hours.", nil, "Enable"})
			}
			if err == nil {
				err = toggleRestoration()
			}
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
					how = append(how, "Wait a few seconds after switching. USB power loss can also switch the display.")
				} else {
					how = append(how, "Switch devices five seconds apart. Sleeping devices can also trigger a switch.")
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
			if cmd != "watch" && runtime.GOOS == "linux" {
				how = append(how, "Allow shortcuts when your desktop asks.")
			}
			how = append(how, "Use Minimize to Tray to keep controls active.")
			_, err = view.show(panel{selected.title, strings.Join(how, "\n\n"), nil, "Enable"})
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
				view.working("Checking compatibility…", func() { e = report(hw, p, &b) })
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
				err = info("Setup Saved", "Switch inputs or choose Background Controls.")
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
	return "Ctrl + Super + " + string(key)
}
