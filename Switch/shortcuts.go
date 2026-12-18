package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"strings"
	"time"
)

type binding struct {
	id, title string
	key       byte
}

type shortcutProvider interface {
	shortcuts(context.Context, []binding, chan string) error
}

func bindings(p Profile, keys string) ([]binding, error) {
	if !p.Verified || !p.valid() {
		return nil, errors.New("verify inputs before enabling shortcuts")
	}
	if keys == "" {
		keys = "12"
	}
	if len(keys) != 2 || keys[0] == keys[1] || strings.Trim(keys, "0123456789") != "" {
		return nil, errors.New("CONFLUX_KEYS requires two different digits, for example 78")
	}
	result := []binding{{"home", "This Computer", keys[0]}}
	if p.Other != 0 {
		result = append(result, binding{"other", "Other Computer", keys[1]})
	}
	return result, nil
}

// Keep only the latest intent while a DDC transaction is in flight.
// The platform reader is the only producer and never touches the monitor.
func enqueue(events chan string, id string) {
	select {
	case <-events:
	default:
	}
	events <- id
}

func shortcutInput(p Profile, id string) int {
	switch id {
	case "home":
		return p.Home
	case "other":
		return p.Other
	default:
		return 0
	}
}

func listen(hw hardware, p Profile, follow, keys bool) error {
	fmt.Println("Keep this window open. Ctrl+C stops switching.")
	return service(context.Background(), hw, p, follow, keys, func(s string) { fmt.Println(s) })
}

func service(parent context.Context, hw hardware, p Profile, follow, keys bool, notify func(string)) error {
	if follow && p.Manual {
		return errors.New("choose Bluetooth or USB switch setup to enable device following")
	}
	var events chan string
	var stopped chan error
	if keys {
		controls, err := bindings(p, os.Getenv("CONFLUX_KEYS"))
		if err != nil {
			return err
		}
		provider, ok := hw.(shortcutProvider)
		if !ok {
			return errors.New("shortcuts unavailable on this platform")
		}
		ctx, cancel := context.WithCancel(parent)
		defer cancel()
		events = make(chan string, 1)
		stopped = make(chan error, 1)
		go func() { stopped <- provider.shortcuts(ctx, controls, events) }()
	}
	var next <-chan time.Time
	if follow {
		if len(p.USB) > 0 {
			fmt.Println("Following the USB switch. Wait for USB here or USB away before pressing its button.")
		} else {
			fmt.Println("Following devices. Switch them about five seconds apart.")
		}
		next = time.After(0)
	}
	if p.Other == 0 {
		fmt.Println("Arrival Mode selects this input only.")
	}
	var f follower
	var usb usbFollower
	var last string
	for {
		var target int
		var active hardware = hw
		select {
		case <-parent.Done():
			return nil
		case err := <-stopped:
			return err
		case id := <-events:
			target = shortcutInput(p, id)
		case <-next:
			var status string
			if len(p.USB) > 0 {
				target, status = usb.poll(hw, p, time.Now())
				active = usbGuard{hw, p, usb}
			} else {
				devices, err := hw.devices()
				state, matchErr := p.seen(devices)
				if err == nil {
					err = matchErr
				}
				status = []string{"Both away", "Only keyboard here", "Only mouse here", "Both here"}[state]
				if err != nil {
					f = follower{}
					status = "Paused: " + err.Error()
				} else {
					target = f.step(p, state, time.Now().Round(0))
				}
			}
			if status != last {
				notify(status)
				last = status
			}
			next = time.After(1500 * time.Millisecond)
		}
		if parent.Err() != nil {
			return nil
		}
		if target == 0 {
			continue
		}
		notify("Requesting " + label(target))
		transaction, err := acquire("display")
		if err != nil {
			notify(err.Error())
			continue
		}
		preset := "home"
		if target == p.Other {
			preset = "other"
		}
		err = applyPreset(active, p, preset, time.Sleep)
		transaction.Close()
		if err != nil {
			return err
		}

		notify("Monitor reported " + label(target))
		// Preserve a return that happened during a slow DDC readback.
		if usb.stable == usbAway && target == p.Other {
			usb.last = time.Now().Round(0)
		}
		if !f.last.IsZero() {
			f.last = time.Now().Round(0)
		}
	}
}
