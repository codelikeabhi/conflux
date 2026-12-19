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

func transferCommand(args []string) error {
	req, err := parseTransfer(args)
	if err != nil {
		return err
	}
	return runTransfer(nil, req)
}

func transferUI(view graphical) error {
	saved := savedTransferHost()
	joining := saved != ""
	for {
		title, instructions, toggle := "Host Here", "Choose Join a Host on the other computer.", "Join a Host…"
		if joining {
			title, instructions, toggle = "Join a Host", "Choose Host Here on the other computer first.", "Host Here…"
		}
		n, err := (guide{view}).pick("Send & Receive · "+title, instructions, []string{"Receive", "Send a File", "Send Clipboard Once", toggle})
		if err != nil {
			return err
		}
		if n == 3 {
			joining = !joining
			continue
		}
		var host string
		if joining {
			kind := "transfer"
			if n == 0 {
				kind = "offer"
			}
			host, err = pickNearbyWithHint(view, kind, saved)
			if err == nil && host == "" {
				host, err = transferAddress()
			}
			if err != nil {
				return err
			}
			if !validHost(host) {
				return errors.New("enter the host address without a port")
			}
		}
		task := transferRequest{host: host, receiving: n == 0}
		if n == 1 {
			task.path, err = transferPickFile()
			if err != nil {
				return err
			}
			if task.path == "" {
				return canceled
			}
		}
		return runTransfer(view, task)
	}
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

func runTransfer(view graphical, req transferRequest) error {
	err := transferSession(view, req)
	switch {
	case errors.Is(err, context.DeadlineExceeded), errors.Is(err, os.ErrDeadlineExceeded):
		return errors.New("transfer timed out. Try Host Here on the other computer and compare the new codes")
	case errors.Is(err, context.Canceled):
		return canceled
	case errors.Is(err, io.EOF), errors.Is(err, io.ErrUnexpectedEOF):
		return errors.New("the other computer ended the transfer before delivery. Check both screens")
	default:
		return err
	}
}

func transferSession(view graphical, req transferRequest) error {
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
	if req.receiving {
		if req.path != "" {
			dir, err = filepath.Abs(req.path)
		} else {
			dir, err = transferDownloads()
		}
		if err != nil {
			return err
		}
	} else {
		if req.path == "" {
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
			offer, file, err = transferFile(req.path)
			if err != nil {
				return err
			}
			defer file.Close()
			stream = file
		}
	}
	if req.host == "" {
		listener, e := net.Listen("tcp", ":"+transferPort)
		if e != nil {
			return fmt.Errorf("could not listen on TCP %s: %w", transferPort, e)
		}
		defer listener.Close()
		err = transferWait(ctx, gui, "Choose Join a Host on the other computer within 3 minutes.\n"+clipboardAddresses(), func(step context.Context) error {
			probe, stop := context.WithCancel(step)
			defer stop()
			kind := "transfer"
			if !req.receiving {
				kind = "offer"
			}
			advertiseNearby(probe, kind)
			conn, e = transferAccept(step, listener, req.receiving)
			return e
		})
		if err != nil {
			return err
		}
	} else {
		err = transferWait(ctx, gui, "Connecting to "+req.host+"…", func(step context.Context) error {
			var e error
			conn, e = transferDial(step, req.host, transferPort, req.receiving)
			return e
		})
		if err != nil {
			return fmt.Errorf("check the host address and TCP %s, or try Host Here on the other computer: %w", transferPort, err)
		}
	}
	if req.receiving {
		var e error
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
	} else {
		peer, _, _ := net.SplitHostPort(conn.RemoteAddr().String())
		details := offer.describe() + "\nSend once to " + peer + "?"
		if offer.name == "" {
			details += " Unmarked passwords can be included."
		}
		if err = transferConfirm(ctx, view, conn, details, "Send Once"); err != nil {
			return err
		}
		message = "Delivery confirmed."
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
