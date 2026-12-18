//go:build linux || windows

package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"os/signal"
	"path/filepath"
	"time"
)

const transferUsage = "usage: conflux-switch transfer receive [FOLDER] | send HOST FILE | text HOST"

func transferCommand(args []string) error { return runTransfer(nil, args) }

func transferUI(view graphical) error {
	n, err := (guide{view}).pick("Send & Receive", "Choose Receive on the destination computer first.", []string{"Receive", "Send a File", "Send Clipboard Once"})
	if err != nil {
		return err
	}
	if n == 0 {
		return runTransfer(view, []string{"receive"})
	}
	host, err := pickNearby(view, "transfer")
	if err == nil && host == "" {
		host, err = transferAddress()
	}
	if err != nil {
		return err
	}
	if n == 2 {
		return runTransfer(view, []string{"text", host})
	}
	path, err := transferPickFile()
	if err != nil {
		return err
	}
	return runTransfer(view, []string{"send", host, path})
}
func (o transferOffer) describe() string {
	if o.name == "" {
		return fmt.Sprintf("Plain text • %d bytes", o.size)
	}
	return fmt.Sprintf("%s • %d bytes", o.name, o.size)
}

func transferConfirm(ctx context.Context, view graphical, conn *transferLink, details, action string) error {
	// A native dialog can outlive the pairing window. Close its socket at
	// expiry and reject any delayed click even if the dialog is still visible.
	expire := context.AfterFunc(ctx, func() { conn.Close() })
	defer expire()
	check := func() error {
		answer, err := (guide{view}).confirm("Compare All Six Groups", conn.code+"\n\n"+details+"\nConfirm only if every group matches.", action, "MATCH")
		if err != nil || answer != "MATCH" {
			return canceled
		}
		return ctx.Err()
	}
	if view != nil {
		return check()
	}
	done := make(chan error, 1)
	go func() { done <- check() }()
	select {
	case err := <-done:
		return err
	case <-ctx.Done():
		return ctx.Err()
	}
}

func runTransfer(view graphical, args []string) error {
	err := transferSession(view, args)
	switch {
	case errors.Is(err, context.DeadlineExceeded), errors.Is(err, os.ErrDeadlineExceeded):
		return errors.New("transfer timed out. Start Receive again and compare the new codes")
	case errors.Is(err, context.Canceled):
		return canceled
	case errors.Is(err, io.EOF), errors.Is(err, io.ErrUnexpectedEOF):
		return errors.New("the other computer ended the transfer before delivery. Check both screens")
	default:
		return err
	}
}

func transferSession(view graphical, args []string) error {
	if len(args) == 0 {
		return errors.New(transferUsage)
	}
	signalCtx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	ctx, cancel := context.WithTimeout(signalCtx, 3*time.Minute)
	defer cancel()
	gui := view != nil
	var conn *transferLink
	defer func() {
		if conn != nil {
			conn.Close()
		}
	}()
	var offer transferOffer
	var stream io.Reader
	var message, dir string
	var err error
	var board clipboardDevice
	openBoard := func() (*os.File, error) {
		lock, e := acquire("clipboard-worker")
		if e != nil {
			return nil, errors.New("pause Clipboard Sync before sending or receiving text once")
		}
		board, e = localClipboard()
		if e != nil {
			lock.Close()
			return nil, e
		}
		return lock, nil
	}
	switch {
	case args[0] == "receive" && len(args) <= 2:
		if len(args) == 2 {
			dir, err = filepath.Abs(args[1])
		} else {
			dir, err = transferDownloads()
		}
		if err != nil {
			return err
		}
		listener, e := net.Listen("tcp", ":"+transferPort)
		if e != nil {
			return fmt.Errorf("could not listen on TCP %s: %w", transferPort, e)
		}
		defer listener.Close()
		err = transferWait(ctx, gui, "Enter this address on the sender. Waiting up to 3 minutes.\n"+clipboardAddresses(), func(step context.Context) error {
			probe, stop := context.WithCancel(step)
			defer stop()
			advertiseNearby(probe, "transfer")
			conn, e = transferAccept(step, listener)
			return e
		})
		if err != nil {
			return err
		}
		err = transferWait(ctx, gui, conn.code+"\nCompare all six groups on the sender, then choose Send there.", func(step context.Context) error {
			stop := context.AfterFunc(step, func() { conn.Close() })
			defer stop()
			offer, e = transferReadOffer(conn)
			return e
		})
		if err != nil {
			return err
		}
		details := offer.describe() + "\nSave in " + dir + " without replacing files."
		action := "Save File"
		message = "Saved " + filepath.Join(dir, offer.name)
		if offer.name == "" {
			lock, e := openBoard()
			if e != nil {
				return e
			}
			defer lock.Close()
			details = offer.describe() + "\nReplace your clipboard with this text?"
			message = "Copied plain text to your clipboard."
			action = "Copy Text"
		}
		if err = transferConfirm(ctx, view, conn, details, action); err != nil {
			return err
		}
	case args[0] == "text" && len(args) == 2, args[0] == "send" && len(args) == 3:
		if !validHost(args[1]) {
			return errors.New("enter the receiver's address without a port")
		}
		if args[0] == "text" {
			lock, e := openBoard()
			if e != nil {
				return e
			}
			defer lock.Close()
			b, e := board.read(ctx)
			if e != nil {
				return e
			}
			if !validText(b) {
				return errors.New("copy plain text up to 64 KiB first. Protected copies are excluded")
			}
			offer = transferOffer{"", int64(len(b))}
			stream = bytes.NewReader(b)
		} else {
			var file *os.File
			offer, file, err = transferFile(args[2])
			if err != nil {
				return err
			}
			defer file.Close()
			stream = file
		}
		err = transferWait(ctx, gui, "Connecting to "+args[1]+"…", func(step context.Context) error {
			var e error
			conn, e = transferDial(step, args[1], transferPort)
			return e
		})
		if err != nil {
			return err
		}
		details := offer.describe() + "\nSend once to " + args[1] + "?"
		if offer.name == "" {
			details += " Unmarked passwords can be included."
		}
		if err = transferConfirm(ctx, view, conn, details, "Send Once"); err != nil {
			return err
		}
		message = "Delivery confirmed."
	default:
		return errors.New(transferUsage)
	}
	if ctx.Err() != nil {
		return ctx.Err()
	}
	run, finish := context.WithTimeout(signalCtx, 13*time.Minute)
	defer finish()
	label := "Receiving…"
	if stream != nil {
		label = "Waiting for approval and delivery…"
	}
	err = transferWait(run, gui, label, func(step context.Context) error {
		stop := context.AfterFunc(step, func() { conn.Close() })
		defer stop()
		if stream != nil {
			return conn.send(offer, stream)
		}
		return conn.receive(offer, dir, func(b []byte) error { return board.write(step, b) })
	})
	if err != nil {
		return err
	}
	conn.Close()
	if gui {
		_, err = view.show(panel{"Transfer Complete", message, nil, ""})
	} else {
		fmt.Println(message)
	}
	return err
}
