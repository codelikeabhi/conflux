package main

import (
	"bufio"
	"bytes"
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"os/signal"
	"strings"
	"syscall"
	"time"
)

type desktopClipboard struct{ wayland bool }

func localClipboard() (desktopClipboard, error) {
	d := desktopClipboard{wayland: os.Getenv("WAYLAND_DISPLAY") != ""}
	tools := []string{"xclip"}
	if d.wayland {
		tools = []string{"wl-paste", "wl-copy", "printenv"}
	} else if os.Getenv("DISPLAY") == "" {
		return d, errors.New("run clipboard sync inside a Linux desktop session")
	}
	for _, tool := range tools {
		if _, err := exec.LookPath(tool); err != nil {
			return d, fmt.Errorf("missing %s. Install wl-clipboard on Wayland or xclip on X11", tool)
		}
	}
	return d, nil
}

func (d desktopClipboard) watch(ctx context.Context) (<-chan struct{}, error) {
	events := make(chan struct{}, 1)
	notify := func() {
		select {
		case events <- struct{}{}:
		default:
		}
	}
	if !d.wayland {
		go func() {
			defer close(events)
			tick := time.NewTicker(850 * time.Millisecond)
			defer tick.Stop()
			for {
				select {
				case <-ctx.Done():
					return
				case <-tick.C:
					notify()
				}
			}
		}()
		return events, nil
	}
	// Use the data-control change stream. Avoid continuously opening an
	// invisible Wayland window. printenv receives no clipboard data in argv.
	cmd := exec.CommandContext(ctx, "wl-paste", "--watch", "printenv", "CLIPBOARD_STATE")
	pipe, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	if err = cmd.Start(); err != nil {
		return nil, err
	}
	go func() {
		defer close(events)
		scanner := bufio.NewScanner(pipe)
		for scanner.Scan() {
			if scanner.Text() == "data" {
				notify()
			}
		}
		cmd.Wait()
	}()
	return events, nil
}

func clipboardCommand(ctx context.Context, args ...string) ([]byte, error) {
	ctx, cancel := context.WithTimeout(ctx, 1500*time.Millisecond)
	defer cancel()
	cmd := exec.CommandContext(ctx, args[0], args[1:]...)
	pipe, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	if err = cmd.Start(); err != nil {
		return nil, err
	}
	data, readErr := io.ReadAll(io.LimitReader(pipe, maxText+1))
	if len(data) > maxText {
		cancel()
		cmd.Wait()
		return nil, nil
	}
	err = cmd.Wait()
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	if readErr != nil {
		return nil, readErr
	}
	if err != nil {
		// Empty selections return non-zero on both wl-paste and xclip.
		var exit *exec.ExitError
		if errors.As(err, &exit) && exit.ExitCode() == 1 {
			return nil, nil
		}
		return nil, err
	}
	return data, nil
}

func textTarget(types []byte) string {
	best := ""
	for _, line := range strings.Split(string(types), "\n") {
		target := strings.TrimSpace(line)
		switch strings.ToLower(target) {
		case "x-kde-passwordmanagerhint", "application/x-kde-passwordmanagerhint", "text/uri-list", "x-special/gnome-copied-files", "application/x-kde-cutselection":
			return ""
		case "text/plain;charset=utf-8", "text/plain; charset=utf-8", "utf8_string":
			best = target
		case "text/plain":
			if best == "" {
				best = target
			}
		}
	}
	return best
}

func (d desktopClipboard) read(ctx context.Context) ([]byte, error) {
	args := []string{"xclip", "-selection", "clipboard", "-out", "-target", "TARGETS"}
	if d.wayland {
		args = []string{"wl-paste", "--list-types"}
	}
	types, err := clipboardCommand(ctx, args...)
	if err != nil {
		return nil, err
	}
	target := textTarget(types)
	if target == "" {
		return nil, nil
	}
	var data []byte
	if d.wayland {
		data, err = clipboardCommand(ctx, "wl-paste", "--no-newline", "--type", target)
	} else {
		data, err = clipboardCommand(ctx, "xclip", "-selection", "clipboard", "-out", "-target", target)
	}
	if err != nil || len(data) == 0 {
		return nil, err
	}
	// A new clipboard owner may have arrived during the read. Do not
	// forward a selection whose advertised formats or privacy hints changed.
	after, err := clipboardCommand(ctx, args...)
	if err != nil || !bytes.Equal(after, types) {
		return nil, err
	}
	return data, nil
}

func (d desktopClipboard) write(ctx context.Context, b []byte) error {
	ctx, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	args := []string{"xclip", "-selection", "clipboard", "-in", "-target", "UTF8_STRING"}
	if d.wayland {
		args = []string{"wl-copy", "--type", "text/plain;charset=utf-8"}
	}
	cmd := exec.CommandContext(ctx, args[0], args[1:]...)
	cmd.Stdin = bytes.NewReader(b)
	if err := cmd.Run(); err != nil {
		return errors.New("cannot set the desktop clipboard")
	}
	return nil
}

func (platform) syncClipboard() error {
	d, err := localClipboard()
	if err != nil {
		return err
	}
	identity, fingerprint, err := newIdentity()
	if err != nil {
		return err
	}
	fmt.Println("Clipboard Sync • Mac ↔ Linux • 30 minutes")
	fmt.Println("New plain text replaces the other clipboard. Unmarked passwords can sync.")
	fmt.Println("Enter this session fingerprint under Clipboard Sync on your Mac:")
	fmt.Println(fingerprint)
	host, err := prompt("Mac hostname or IP (without port):")
	if err != nil || host == "" {
		return errors.New("pairing canceled")
	}
	pin, err := prompt("Mac SHA-256 fingerprint (verify all 64 digits):")
	if err != nil {
		return err
	}
	config, err := pinnedTLS(pin, identity)
	if err != nil {
		return err
	}
	answer, err := prompt("Type SYNC to share new text both ways, or press Enter to cancel:")
	if err != nil || answer != "SYNC" {
		return errors.New("pairing canceled")
	}
	parent, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	ctx, cancel := context.WithTimeout(parent, 30*time.Minute)
	defer cancel()
	dialer := tls.Dialer{NetDialer: &net.Dialer{Timeout: 8 * time.Second}, Config: config}
	c, err := dialer.DialContext(ctx, "tcp", net.JoinHostPort(host, "24801"))
	if err != nil {
		return err
	}
	defer c.Close()
	events, err := d.watch(ctx)
	if err != nil {
		return err
	}
	err = clipSession(ctx, c, d, events, func() { fmt.Println("Syncing new text. Press Ctrl+C to stop.") })
	if ctx.Err() != nil || errors.Is(err, io.EOF) {
		fmt.Println("Sync stopped.")
		return nil
	}
	return err
}
