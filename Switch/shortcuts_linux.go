package main

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/godbus/dbus/v5"
)

const (
	portalName   = "org.freedesktop.portal.Desktop"
	desktopPath  = dbus.ObjectPath("/org/freedesktop/portal/desktop")
	shortcutsAPI = "org.freedesktop.portal.GlobalShortcuts"
	requestAPI   = "org.freedesktop.portal.Request"
	sessionAPI   = "org.freedesktop.portal.Session"
)

type options = map[string]dbus.Variant
type portalKey struct {
	ID         string
	Properties options
}

// Subscribe before making either request. The portal can emit Response
// before returning the request handle, including on permission denial.
func portalRequest(ctx context.Context, bus *dbus.Conn, signals <-chan *dbus.Signal, api, method string, args ...any) (options, string, error) {
	var path dbus.ObjectPath
	desktop := bus.Object(portalName, desktopPath)
	if err := desktop.CallWithContext(ctx, api+"."+method, 0, args...).Store(&path); err != nil {
		return nil, "", err
	}
	var owner string
	if err := bus.BusObject().CallWithContext(ctx, "org.freedesktop.DBus.GetNameOwner", 0, portalName).Store(&owner); err != nil {
		return nil, "", err
	}
	for {
		select {
		case <-ctx.Done():
			return nil, "", ctx.Err()
		case s, ok := <-signals:
			if !ok {
				return nil, "", errors.New("desktop disconnected")
			}
			if s.Sender == owner && s.Name == sessionAPI+".Closed" && len(args) > 0 && s.Path == args[0] {
				return nil, "", errors.New("desktop session closed during setup")
			}
			if s.Sender != owner || s.Path != path || s.Name != requestAPI+".Response" {
				continue
			}
			var code uint32
			var result options
			if err := dbus.Store(s.Body, &code, &result); err != nil {
				return nil, "", err
			}
			if code != 0 {
				return nil, "", fmt.Errorf("%s permission canceled or denied", api)
			}
			return result, owner, nil
		}
	}
}

func (platform) shortcuts(ctx context.Context, keys []binding, events chan string) error {
	err := portalLoop(ctx, keys, events)
	return fmt.Errorf("desktop shortcuts unavailable (%w). Use your desktop’s custom shortcuts for conflux-switch home or run the menu", err)
}

func portalLoop(ctx context.Context, keys []binding, events chan string) error {
	bus, err := dbus.ConnectSessionBus()
	if err != nil {
		return err
	}
	defer bus.Close() // The session belongs to this private D-Bus connection.
	setup, cancel := context.WithTimeout(ctx, 2*time.Minute)
	defer cancel()
	signals := make(chan *dbus.Signal, 32)
	bus.Signal(signals)
	for _, iface := range []string{requestAPI, sessionAPI, shortcutsAPI} {
		if err := bus.AddMatchSignalContext(setup, dbus.WithMatchSender(portalName), dbus.WithMatchInterface(iface)); err != nil {
			return err
		}
	}
	info, owner, err := portalRequest(setup, bus, signals, shortcutsAPI, "CreateSession", options{
		"session_handle_token": dbus.MakeVariant("conflux"),
	})
	if err != nil {
		return err
	}
	path, _ := info["session_handle"].Value().(string)
	session := dbus.ObjectPath(path)
	if !session.IsValid() {
		return errors.New("invalid portal session")
	}
	var offered []portalKey
	for _, b := range keys {
		offered = append(offered, portalKey{b.id, options{
			"description":       dbus.MakeVariant("Switch to " + b.title),
			"preferred_trigger": dbus.MakeVariant(fmt.Sprintf("CTRL+LOGO+%c", b.key)),
		}})
	}
	fmt.Println("Approve the shortcuts in your desktop’s dialog if prompted.")
	result, sender, err := portalRequest(setup, bus, signals, shortcutsAPI, "BindShortcuts", session, offered, "", options{})
	if err != nil {
		return err
	}
	var bound []portalKey
	if sender != owner || result["shortcuts"].Store(&bound) != nil || len(bound) == 0 {
		return errors.New("no shortcuts approved")
	}
	allowed := map[string]bool{}
	for _, b := range keys {
		for _, item := range bound {
			if b.id != item.ID {
				continue
			}
			allowed[b.id] = true
			description, _ := item.Properties["trigger_description"].Value().(string)
			if description == "" {
				description = "See desktop settings"
			}
			fmt.Printf("%s   %s\n", b.title, clean(description))
		}
		if !allowed[b.id] {
			fmt.Println(b.title, "unassigned")
		}
	}
	if len(allowed) == 0 {
		return errors.New("no matching shortcuts")
	}
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case s, ok := <-signals:
			if !ok {
				return errors.New("desktop disconnected")
			}
			if s.Sender != owner {
				continue
			}
			if s.Name == sessionAPI+".Closed" && s.Path == session {
				return errors.New("desktop session closed")
			}
			if s.Path != desktopPath || len(s.Body) < 2 || s.Body[0] != session {
				continue
			}
			if s.Name == shortcutsAPI+".ShortcutsChanged" {
				return errors.New("bindings changed, restart shortcuts")
			}
			id, _ := s.Body[1].(string)
			if s.Name == shortcutsAPI+".Activated" && allowed[id] {
				enqueue(events, id)
			}
		}
	}
}
