package main

import (
	_ "embed"
	"errors"
	"fmt"
	"reflect"
	"sync"
	"time"
)

//go:embed Tray.png
var trayIcon []byte

type trayProvider interface {
	tray(*trayMenu) error
}

type trayAction struct{ title, command string }
type trayMenu struct {
	agent           *desktopAgent
	items           []trayAction
	run             func(string) error
	quit            chan struct{}
	mu              sync.Mutex
	busy, closed    bool
	desktop, reopen bool
	status          string
}

func newTray(p Profile, run func(string) error) *trayMenu {
	m := &trayMenu{run: run, quit: make(chan struct{})}
	if p.Verified && p.valid() {
		m.items = append(m.items, trayAction{"This Computer", "home"})
		if p.Other != 0 {
			m.items = append(m.items, trayAction{"Other Computer", "other"})
		}
		if p.Second != nil {
			m.items = append(m.items, trayAction{"Mixed", "mixed"}, trayAction{"Reverse Mixed", "reverse-mixed"})
		}
	}
	m.items = append(m.items, trayAction{"Quit Tray", "quit"})
	return m
}

func (m *trayMenu) state() (string, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if !m.busy && m.agent != nil {
		if active, s := m.agent.state(); active {
			if s != "" {
				return appTitle + " • " + s, false
			}
			return appTitle + " • Background Controls", false
		} else if s != "" && s != "Paused" {
			return appTitle + " • Controls stopped", false
		}
	}
	if m.status == "" {
		return appTitle, m.busy
	}
	return appTitle + " • " + m.status, m.busy
}

// Menus provide only a numeric selection. Ignore duplicate clicks during a
// switch and refuse to quit before readback completes.
func (m *trayMenu) choose(id int, changed func()) {
	m.mu.Lock()
	if id < 1 || id > len(m.items) || m.busy || m.closed {
		m.mu.Unlock()
		return
	}
	action := m.items[id-1]
	if action.command == "quit" || action.command == "open" {
		m.reopen = action.command == "open"
		m.closed = true
		close(m.quit)
		m.mu.Unlock()
		return
	}
	m.busy = true
	m.status = "Switching…"
	m.mu.Unlock()
	changed()
	go func() {
		err := m.run(action.command)
		m.mu.Lock()
		m.busy = false
		m.status = "Monitor reported • " + action.title
		if err != nil {
			fmt.Println(err)
			m.status = "Check the terminal"
			if m.desktop {
				m.status = "Switch stopped"
			}
		}
		m.mu.Unlock()
		changed()
	}()
}

func runTray(hw hardware) error {
	provider, ok := hw.(trayProvider)
	if !ok {
		return errors.New("tray unavailable, use the console menu")
	}
	lock, err := acquire("tray")
	if err != nil {
		return err
	}
	defer lock.Close()
	p, err := load()
	if err != nil {
		return err
	}
	m := newTray(p, func(cmd string) error {
		transaction, err := acquire("display")
		if err != nil {
			return err
		}
		defer transaction.Close()
		current, err := load()
		if err != nil || !reflect.DeepEqual(current, p) {
			return errors.New("setup changed, restart the tray")
		}
		return applyPreset(hw, p, cmd, time.Sleep)
	})
	fmt.Println("Keep this window open. Right-click the tray icon to switch. Quit Tray closes the menu.")
	return provider.tray(m)
}
