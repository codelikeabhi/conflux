package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"image/png"
	"os"
	"sync/atomic"
	"time"

	"github.com/godbus/dbus/v5"
	"github.com/godbus/dbus/v5/prop"
)

const (
	trayAPI    = "org.kde.StatusNotifierItem"
	menuAPI    = "com.canonical.dbusmenu"
	watcherAPI = "org.kde.StatusNotifierWatcher"
	itemPath   = dbus.ObjectPath("/StatusNotifierItem")
	menuPath   = dbus.ObjectPath("/Menu")
)

type trayLayout struct {
	ID       int32
	Props    options
	Children []dbus.Variant
}

type linuxMenu struct {
	tray     *trayMenu
	bus      *dbus.Conn
	revision atomic.Uint32
}

func (m *linuxMenu) GetLayout(parent, depth int32, properties []string) (uint32, trayLayout, *dbus.Error) {
	layout := trayLayout{ID: 0, Props: options{"children-display": dbus.MakeVariant("submenu")}}
	status, busy := m.tray.state()
	// ID 0 is the root. The status row is informational only.
	line := func(id int32, label string, enabled bool) {
		row := trayLayout{ID: id, Props: options{"label": dbus.MakeVariant(label), "enabled": dbus.MakeVariant(enabled)}}
		layout.Children = append(layout.Children, dbus.MakeVariant(row))
	}
	line(int32(len(m.tray.items)+1), status, false)
	for i, item := range m.tray.items {
		line(int32(i+1), item.title, !busy)
	}
	return m.revision.Load(), layout, nil
}
func (m *linuxMenu) AboutToShow(id int32) (bool, *dbus.Error) { return true, nil }
func (m *linuxMenu) Event(id int32, event string, data dbus.Variant, timestamp uint32) *dbus.Error {
	if event == "clicked" {
		m.tray.choose(int(id), func() {
			m.bus.Emit(menuPath, menuAPI+".LayoutUpdated", m.revision.Add(1), int32(0))
		})
	}
	return nil
}

func (platform) tray(t *trayMenu) error {
	bus, err := dbus.ConnectSessionBus()
	if err != nil {
		return errors.New("desktop session bus unavailable, use the console menu")
	}
	defer bus.Close()
	name := fmt.Sprintf("org.kde.StatusNotifierItem-%d-1", os.Getpid())
	if r, e := bus.RequestName(name, dbus.NameFlagDoNotQueue); e != nil || r != dbus.RequestNameReplyPrimaryOwner {
		return errors.New("cannot reserve a tray name")
	}
	img, err := png.Decode(bytes.NewReader(trayIcon))
	if err != nil {
		return err
	}
	w, h := img.Bounds().Dx(), img.Bounds().Dy()
	var argb []byte
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			r, g, b, a := img.At(x, y).RGBA()
			argb = append(argb, byte(a>>8), byte(r>>8), byte(g>>8), byte(b>>8))
		}
	}
	icon := []struct {
		W, H   int32
		Pixels []byte
	}{{int32(w), int32(h), argb}}
	_, err = prop.Export(bus, itemPath, prop.Map{trayAPI: {
		"Category": {Value: "Hardware"}, "Id": {Value: "conflux"}, "Title": {Value: "Conflux"},
		"Status": {Value: "Active"}, "IconName": {Value: "conflux-switch"}, "IconPixmap": {Value: icon},
		"ItemIsMenu": {Value: true}, "Menu": {Value: menuPath},
	}})
	if err != nil {
		return err
	}
	_, err = prop.Export(bus, menuPath, prop.Map{menuAPI: {"Version": {Value: uint32(3)}, "TextDirection": {Value: "ltr"}, "Status": {Value: "normal"}}})
	if err != nil {
		return err
	}
	m := &linuxMenu{tray: t, bus: bus}
	m.revision.Store(1)
	if err = bus.Export(m, menuPath, menuAPI); err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	watcher := bus.Object(watcherAPI, "/StatusNotifierWatcher")
	if call := watcher.CallWithContext(ctx, watcherAPI+".RegisterStatusNotifierItem", 0, name); call.Err != nil {
		return errors.New("no compatible tray host. Use a StatusNotifierItem desktop or the console menu")
	}
	select {
	case <-t.quit:
		return nil
	case <-bus.Context().Done():
		return errors.New("desktop disconnected")
	}
}
