package main

import (
	"errors"
	"testing"
	"time"
)

func TestTrayEntries(t *testing.T) {
	p := profile
	p.Other = 0
	for _, test := range []struct {
		p     Profile
		count int
	}{
		{Profile{}, 1}, {p, 2}, {profile, 3}, {pair(), 5},
	} {
		m := newTray(test.p, nil)
		if title, _ := m.state(); title != "Conflux" {
			t.Fatal(title)
		}
		if len(m.items) != test.count || m.items[test.count-1].command != "quit" {
			t.Fatal(m.items)
		}
	}
}

func TestTrayActions(t *testing.T) {
	calls := make(chan string, 2)
	allow := make(chan struct{})
	defer close(allow)
	m := newTray(pair(), func(cmd string) error {
		calls <- cmd
		<-allow
		return errors.New("test failure")
	})
	done := make(chan struct{}, 2)
	changed := func() { done <- struct{}{} }
	for _, id := range []int{-1, 0, 6} {
		m.choose(id, changed)
	}
	m.choose(3, changed)
	if title, busy := m.state(); !busy || title != "Conflux • Switching…" {
		t.Fatal("tray not busy")
	}
	select {
	case c := <-calls:
		if c != "mixed" {
			t.Fatal(c)
		}
	case <-time.After(time.Second):
		t.Fatal("no command")
	}
	m.choose(2, changed)
	m.choose(5, changed)
	select {
	case <-m.quit:
		t.Fatal("quit while switching")
	default:
	}
	allow <- struct{}{}
	for i := 0; i < 2; i++ {
		select {
		case <-done:
		case <-time.After(time.Second):
			t.Fatal("no update")
		}
	}
	if s, busy := m.state(); busy || s != "Conflux • Check the terminal" {
		t.Fatal(s, busy)
	}
	m.choose(5, changed)
	m.choose(1, changed)
	if len(calls) > 0 {
		t.Fatal("late command")
	}
}
