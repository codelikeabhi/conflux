package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/signal"
	"strings"
	"time"
)

const clipboardUsage = "usage: conflux-switch clipboard [host | pair HOST | temporary [HOST] | address HOST | status | resume | pause | forget]"
const syncNotice = "New plain text replaces the other computer’s clipboard. Unmarked passwords can sync. Pause before copying secrets."

type winClipUI struct{ gui bool }

func (u winClipUI) confirm(title, text, accept, word string) bool {
	if u.gui {
		_, err := (platform{}).show(panel{title, text, nil, accept})
		return err == nil
	}
	fmt.Println(title + "\n" + text)
	answer, err := prompt("Type " + word + " to continue or Enter to cancel.")
	return err == nil && answer == word
}

func (u winClipUI) info(text string) error {
	if !u.gui {
		fmt.Println(text)
		return nil
	}
	_, err := (platform{}).show(panel{"Clipboard Sync", text, nil, ""})
	return err
}

// Pairing and temporary sessions have a visible cancel button. The dialog
// stays open until the network loop has closed its listener and connection.
func (u winClipUI) wait(ctx context.Context, text, button string, run func(context.Context) error) error {
	if !u.gui {
		fmt.Println(text)
		return run(ctx)
	}
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	done := make(chan struct{})
	var err error
	go func() { defer close(done); err = run(ctx) }()
	d := winDialog{panel: panel{title: "Clipboard Sync", details: text, accept: button}, until: done, cancel: cancel}
	if _, e := d.open(); e != nil {
		cancel()
	}
	<-done
	if ctx.Err() != nil {
		return canceled
	}
	return err
}

func (u winClipUI) pair(ctx context.Context, path, host string, temporary bool) error {
	if host != "" && !validHost(host) {
		return errors.New("enter a hostname or IP address without a port")
	}
	if windowsLocked() {
		return errors.New("unlock this computer to pair")
	}
	if p, _, e := loadWinPair(path); e == nil {
		if !temporary {
			return errors.New("forget the current pairing before creating another")
		}
		if p.Enabled {
			return errors.New("pause automatic sync before starting a temporary session")
		}
	} else if !errors.Is(e, os.ErrNotExist) {
		return e
	}
	d, err := localClipboard()
	if err != nil {
		return err
	}
	lifetime := "Save this pairing for your Windows account and start Clipboard Sync automatically at sign-in. It stays active when Conflux closes."
	if temporary {
		lifetime = "Sync for up to 30 minutes without saving a pairing or changing startup settings."
	}
	waiting := "Joining " + host + ". Compare the code on both screens."
	if host == "" {
		waiting = "On the other computer, choose Join and enter this address.\n" + clipboardAddresses() + "\nWaiting up to three minutes."
	}
	if !u.confirm("Start Clipboard Pairing?", lifetime+"\n\n"+syncNotice, "Continue", "SYNC") {
		return canceled
	}
	var pair clipPair
	err = u.wait(ctx, waiting, "Cancel", func(ctx context.Context) error {
		var e error
		frames := persistentFrames
		if temporary {
			frames = temporaryFrames
		}
		pair, e = setupPair(ctx, host, frames, func(code string) bool {
			return !windowsLocked() && ctx.Err() == nil && u.confirm("Compare Both Screens", code+"\n\nConfirm only if every group matches on both computers. Cancel any unexpected request.", "Codes Match", "MATCH")
		})
		return e
	})
	if err != nil {
		return err
	}
	if ctx.Err() != nil || windowsLocked() {
		return canceled
	}
	if !temporary {
		if err = enableWinClip(path, pair); err != nil {
			return err
		}
		return u.info("Paired. Sync starts at sign-in. Open Clipboard Sync to check status, pause or forget this computer.")
	}
	lock, err := acquire("clipboard-worker")
	if err != nil {
		return errors.New("another clipboard session is active")
	}
	defer lock.Close()
	until, stop := context.WithTimeout(ctx, 30*time.Minute)
	defer stop()
	err = u.wait(until, "Temporary Clipboard Sync • up to 30 minutes\n"+syncNotice, "Stop Sync", func(ctx context.Context) error {
		return runPairedClipboard(ctx, pair, d, windowsLocked, func(s string) {
			if !u.gui {
				fmt.Println(s)
			}
		})
	})
	if errors.Is(err, canceled) || until.Err() != nil {
		return nil
	}
	return err
}

func (u winClipUI) command(ctx context.Context, args []string) error {
	path, err := clipStorePath()
	if err != nil {
		return err
	}
	if len(args) == 0 {
		return errors.New(clipboardUsage)
	}
	cmd := args[0]
	if cmd == "run" && len(args) == 1 {
		return runWinClip(ctx, path)
	}
	if cmd == "status" && len(args) == 1 {
		p, _, err := loadWinPair(path)
		if errors.Is(err, os.ErrNotExist) {
			return u.info("No saved clipboard pairing.")
		}
		if err != nil {
			return err
		}
		return u.info(winClipSummary(path, p))
	}
	lock, err := acquire("clipboard-setup")
	if err != nil {
		return errors.New("another clipboard setup or temporary session is active")
	}
	defer lock.Close()
	switch {
	case len(args) == 1 && cmd == "host":
		return u.pair(ctx, path, "", false)
	case len(args) == 2 && cmd == "pair" && validHost(args[1]):
		return u.pair(ctx, path, args[1], false)
	case cmd == "temporary" && len(args) <= 2:
		host := ""
		if len(args) == 2 {
			host = args[1]
			if !validHost(host) {
				return errors.New(clipboardUsage)
			}
		}
		return u.pair(ctx, path, host, true)
	case len(args) == 1 && cmd == "pause":
		if err := pauseWinClip(path, false); err != nil {
			return err
		}
		return u.info("Sync paused. Automatic startup removed.")
	case len(args) == 1 && cmd == "forget":
		if !u.confirm("Forget This Computer?", "Stop Clipboard Sync, remove automatic startup and delete the pairing on this computer.", "Forget", "FORGET") {
			return canceled
		}
		if err := pauseWinClip(path, true); err != nil {
			return err
		}
		return u.info("Pairing deleted on this computer.")
	case len(args) == 1 && cmd == "resume", len(args) == 2 && cmd == "address" && validHost(args[1]):
		p, _, err := loadWinPair(path)
		if err != nil {
			return err
		}
		if cmd == "address" {
			if p.Pair.Host == "" {
				return errors.New("this computer hosts the pairing")
			}
			if !u.confirm("Update Address?", args[1]+"\n\nThe original certificate pin stays in effect.", "Update", "UPDATE") {
				return canceled
			}
			if p.Enabled {
				if err = pauseWinClip(path, false); err != nil {
					return err
				}
			}
			p.Pair.Host = args[1]
			if !p.Enabled {
				return saveWinPair(path, p)
			}
		} else if !u.confirm("Resume at Sign-In?", syncNotice+"\n\nAutomatic sync continues when the app closes.", "Resume", "SYNC") {
			return canceled
		}
		if err = enableWinClip(path, p.Pair); err != nil {
			return err
		}
		return u.info("Automatic Clipboard Sync enabled.")
	default:
		return errors.New(clipboardUsage)
	}
}

func winClipSummary(path string, p windowsPair) string {
	role := "Joined " + p.Pair.Host
	if p.Pair.Host == "" {
		role = "Host • " + clipboardAddresses()
	}
	return winClipStatus(path, p) + "\n" + role + "\nPause before copying secrets."
}

func (platform) syncClipboard(args []string) error {
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt)
	defer cancel()
	return (winClipUI{}).command(ctx, args)
}

func (p platform) clipboardUI() error {
	path, err := clipStorePath()
	if err != nil {
		return err
	}
	current, _, err := loadWinPair(path)
	text := "On a trusted network, host on one computer and join from the other. Compare both codes before syncing."
	var items []trayAction
	if errors.Is(err, os.ErrNotExist) {
		items = []trayAction{{"Host • Start at Sign-In", "host"}, {"Join • Start at Sign-In", "pair"}}
	} else if err != nil {
		text = "Unable to open the saved Windows pairing. Forget it here to start over."
		items = []trayAction{{"Forget Pairing", "forget"}}
	} else {
		text = winClipSummary(path, current)
		if current.Enabled {
			items = append(items, trayAction{"Pause and Remove From Startup", "pause"})
			if strings.Contains(text, "inactive") {
				items = append(items, trayAction{"Restart Sync", "resume"})
			}
		} else {
			items = append(items, trayAction{"Resume at Sign-In", "resume"})
		}
		if current.Pair.Host != "" {
			items = append(items, trayAction{"Update Host Address", "address"})
		}
		items = append(items, trayAction{"Forget Pairing", "forget"})
	}
	if !current.Enabled {
		items = append(items, trayAction{"Host for 30 Minutes", "temporary"}, trayAction{"Join for 30 Minutes", "tempjoin"})
	}
	selected, err := chooseAction(p, "Clipboard Sync", text, "Continue", items)
	if err != nil {
		return err
	}
	cmd := selected.command
	args := []string{cmd}
	if cmd == "pair" || cmd == "address" || cmd == "tempjoin" {
		host := current.Pair.Host
		if cmd == "tempjoin" {
			args[0] = "temporary"
			host = ""
		}
		if cmd != "address" {
			kind := "pair"
			if cmd == "tempjoin" {
				kind = "temporary"
			}
			host, err = pickNearby(p, kind)
			if err != nil {
				return err
			}
		}
		if host == "" || cmd == "address" {
			d := winDialog{panel: panel{title: "Host Address", details: "Enter the local hostname or IP address displayed by the other computer.", accept: "Continue"}, entry: &host}
			if _, err := d.open(); err != nil {
				return err
			}
		}
		if !validHost(host) {
			return errors.New("enter a hostname or IP address without a port")
		}
		args = append(args, host)
	}
	return (winClipUI{true}).command(context.Background(), args)
}
