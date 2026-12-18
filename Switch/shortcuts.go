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
	if follow && p.Manual {
		return errors.New("choose Set Up Devices and Monitor to enable Bluetooth Follow")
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
		ctx, cancel := context.WithCancel(context.Background())
		defer cancel()
		events = make(chan string, 1)
		stopped = make(chan error, 1)
		go func() { stopped <- provider.shortcuts(ctx, controls, events) }()
	}
	fmt.Println("Keep this window open. Ctrl+C stops switching.")
	var next <-chan time.Time
	if follow {
		fmt.Println("Following devices. Switch them about five seconds apart.")
		next = time.After(0)
	}
	if p.Other == 0 {
		fmt.Println("Arrival Mode selects this input only.")
	}
	var f follower
	var last string
	for {
		var target int
		select {
		case err := <-stopped:
			return err
		case id := <-events:
			target = shortcutInput(p, id)
		case <-next:
			devices, err := hw.devices()
			state, matchErr := p.seen(devices)
			if err == nil {
				err = matchErr
			}
			status := []string{"Both away", "Only keyboard here", "Only mouse here", "Both here"}[state]
			if err != nil {
				f = follower{}
				status = "Paused: " + err.Error()
			} else {
				target = f.step(p, state, time.Now())
			}
			if status != last {
				fmt.Println(status)
				last = status
			}
			next = time.After(1500 * time.Millisecond)
		}
		if target == 0 {
			continue
		}
		fmt.Println("Requesting", label(target))
		transaction, err := acquire("display")
		if err != nil {
			fmt.Println(err)
			continue
		}
		err = request(hw, p, target, time.Sleep)
		transaction.Close()
		if err != nil {
			return fmt.Errorf("%w. Switching stopped. Recover with the monitor's Input menu", err)
		}
		fmt.Println("Monitor reports", label(target))
		// Preserve a return that happened during a slow DDC readback.
		if !f.last.IsZero() {
			f.last = time.Now()
		}
	}
}
