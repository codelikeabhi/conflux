package main

import (
	"context"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
)

type mockWatcher struct{ registered chan string }

func (w mockWatcher) RegisterStatusNotifierItem(name string) *dbus.Error {
	w.registered <- name
	return nil
}

func TestTrayDBus(t *testing.T) {
	bus := testSessionBus(t)
	if _, err := bus.RequestName(watcherAPI, 0); err != nil {
		t.Fatal(err)
	}
	w := mockWatcher{make(chan string, 1)}
	if err := bus.Export(w, "/StatusNotifierWatcher", watcherAPI); err != nil {
		t.Fatal(err)
	}
	events := make(chan string, 2)
	m := newTray(pair(), func(cmd string) error { events <- cmd; return nil })
	done := make(chan error, 1)
	go func() { done <- platform{}.tray(m) }()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	var name string
	select {
	case name = <-w.registered:
	case err := <-done:
		t.Fatal(err)
	case <-ctx.Done():
		t.Fatal("registration timeout")
	}
	item := bus.Object(name, itemPath)
	path, err := item.GetProperty(trayAPI + ".Menu")
	if err != nil || path.Value() != menuPath {
		t.Fatal(path, err)
	}
	menu := bus.Object(name, menuPath)
	var revision uint32
	var layout trayLayout
	if err := menu.CallWithContext(ctx, menuAPI+".GetLayout", 0, int32(0), int32(-1), []string{}).Store(&revision, &layout); err != nil || len(layout.Children) != 6 {
		t.Fatal(err, layout)
	}
	click := func(id int32, kind string) {
		err := menu.CallWithContext(ctx, menuAPI+".Event", 0, id, kind, dbus.MakeVariant(int32(0)), uint32(1)).Err
		if err != nil {
			t.Fatal(err)
		}
	}
	click(1, "hovered")
	click(6, "clicked")
	click(2, "clicked")
	select {
	case v := <-events:
		if v != "other" {
			t.Fatal(v)
		}
	case <-ctx.Done():
		t.Fatal("no action")
	}
	for {
		if _, busy := m.state(); !busy {
			break
		}
		if ctx.Err() != nil {
			t.Fatal("busy")
		}
		time.Sleep(time.Millisecond)
	}
	m.choose(5, func() {})
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-ctx.Done():
		t.Fatal("tray quit timeout")
	}
}
