package main

import (
	"context"
	"errors"
	"fmt"
	"net"
	"os"
	"os/signal"
	"time"
)

type pointerSource interface {
	sharePointer(context.Context, chan<- pointerEvent) error
}

// Sending requires a separate, one-trip foreground session. Nothing about
// clipboard pairing enables pointer input or trusts that peer for control.
func sendPointer(source pointerSource, hw hardware, follow bool) error {
	var route func(string) error
	if follow {
		session, err := acquire("session")
		if err != nil {
			return err
		}
		defer session.Close()
		profile, err := load()
		if err != nil || profile.Other == 0 {
			return errors.New("set up a verified two-way monitor route before using --switch")
		}
		route = func(cmd string) error {
			display, err := acquire("display")
			if err != nil {
				return err
			}
			defer display.Close()
			return applyPreset(hw, profile, cmd, time.Sleep)
		}
		fmt.Println("The verified displays will switch on keyboard arrival and return when sharing ends. Keep the monitor Input menu accessible.")
	}
	identity, own, err := newPointerHostIdentity()
	if err != nil {
		return err
	}
	fmt.Println("On the other computer, start receive-pointer and select the shared keyboard.")
	pin, err := prompt("Receiver SHA-256 fingerprint (verify all 64 digits):")
	if err != nil {
		return err
	}
	if _, err = pinnedTLS(pin, identity); err != nil {
		return err
	}
	fmt.Println("Only mouse motion, buttons and scrolling will be sent. Escape or loss of window focus stops sharing.")
	answer, err := prompt("Type SHARE to allow this one trip:")
	if err != nil || answer != "SHARE" {
		return errors.New("sharing canceled")
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	l, err := net.Listen("tcp", ":24800")
	if err != nil {
		return err
	}
	fmt.Println("Enter this address and fingerprint on the receiver:", clipboardAddresses())
	fmt.Println(own)
	fmt.Println("Start with the keyboard here, then switch to the receiver. Press Ctrl+C to cancel while waiting.")
	return runPointerTrip(ctx, source, route, func(ctx context.Context, events <-chan pointerEvent, status func(bool)) error {
		return servePointer(ctx, l, pin, identity, events, status)
	})
}

func runPointerTrip(ctx context.Context, source pointerSource, route func(string) error, serve func(context.Context, <-chan pointerEvent, func(bool)) error) (result error) {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	events := make(chan pointerEvent, 32)
	done := make(chan error, 1)
	ready := make(chan struct{}, 1)
	go func() {
		started := false
		// A stale connection report must never cause a monitor write.
		armed := route == nil
		done <- serve(ctx, events, func(connected bool) {
			if !connected {
				armed = true
			}
			if connected && !started && armed {
				started = true
				ready <- struct{}{}
			}
			if !connected && started {
				cancel()
			}
		})
		cancel()
	}()
	select {
	case <-ready:
	case <-ctx.Done():
		return <-done
	case <-time.After(3 * time.Minute):
		cancel()
		<-done
		return errors.New("no connected keyboard reported within three minutes")
	}
	if ctx.Err() != nil {
		return <-done
	}
	if route != nil {
		if err := route("other"); err != nil {
			cancel()
			<-done
			return err
		}
		defer func() {
			if err := route("home"); err != nil {
				result = errors.Join(result, fmt.Errorf("return unconfirmed, select this computer using the monitor Input menu: %w", err))
			}
		}()
		if ctx.Err() != nil {
			return <-done
		}
	}
	events <- pointerEvent{kind: "enter"}
	err := source.sharePointer(ctx, events)
	cancel()
	serveErr := <-done
	if err != nil && !errors.Is(err, context.Canceled) {
		return err
	}
	if serveErr != nil && !errors.Is(serveErr, context.Canceled) && !errors.Is(serveErr, net.ErrClosed) {
		return serveErr
	}
	return nil
}
