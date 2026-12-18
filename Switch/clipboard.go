package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"fmt"
	"net"
	"time"
	"unicode/utf8"
)

const maxText = 64 * 1024

var errClip = errors.New("invalid clipboard message")

type clipboardDevice interface {
	read(context.Context) ([]byte, error)
	write(context.Context, []byte) error
}

func validText(b []byte) bool {
	return len(b) > 0 && len(b) <= maxText && bytes.IndexByte(b, 0) < 0 && utf8.Valid(b)
}

// Never keep a local clipboard history. A digest suppresses the initial copy
// and our own writes. A Mac revision resolves simultaneous copies.
type clipState struct {
	board    clipboardDevice
	last     [sha256.Size]byte
	revision uint32
}

func (s *clipState) sample(ctx context.Context, baseline bool) (string, error) {
	b, err := s.board.read(ctx)
	if err != nil {
		return "", err
	}
	if !validText(b) {
		return "", nil
	}
	digest := sha256.Sum256(b)
	if digest == s.last {
		return "", nil
	}
	s.last = digest
	if baseline {
		return "", nil
	}
	return string(append(binary.BigEndian.AppendUint32([]byte("TEXT"), s.revision), b...)), nil
}

func (s *clipState) apply(ctx context.Context, b []byte) error {
	if len(b) <= 8 || string(b[:4]) != "TEXT" || !validText(b[8:]) {
		return errClip
	}
	seq := binary.BigEndian.Uint32(b[4:8])
	if seq != s.revision+1 {
		return errClip
	}
	if err := s.board.write(ctx, b[8:]); err != nil {
		return err
	}
	s.last = sha256.Sum256(b[8:])
	s.revision = seq
	return nil
}

func clipSession(ctx context.Context, c net.Conn, board clipboardDevice, changes <-chan struct{}, ready func()) error {
	stop := context.AfterFunc(ctx, func() { c.Close() })
	defer stop()
	defer c.Close()
	s := clipState{board: board}
	if err := c.SetReadDeadline(time.Now().Add(10 * time.Second)); err != nil {
		return err
	}
	for _, greeting := range []string{"CLP1", "SYNC"} {
		b, err := boundedFrame(c, 4, errClip)
		if err != nil {
			return err
		}
		if string(b) != greeting {
			return errClip
		}
		if greeting == "CLP1" {
			if _, err := s.sample(ctx, true); err != nil {
				return err
			}
			if err := writeFrame(c, "RDY1"); err != nil {
				return err
			}
		}
	}
	ready()
	frames := make(chan []byte)
	failed := make(chan error, 1)
	done := make(chan struct{})
	defer close(done)
	go func() {
		for {
			b, err := boundedFrame(c, maxText+8, errClip)
			if err != nil {
				failed <- err
				return
			}
			select {
			case frames <- b:
			case <-done:
				return
			}
		}
	}()
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case err := <-failed:
			return err
		case _, ok := <-changes:
			if !ok {
				return errors.New("clipboard watcher stopped. Check desktop clipboard support")
			}
			data, err := s.sample(ctx, false)
			if err != nil {
				return err
			}
			if data != "" {
				if err := writeFrame(c, data); err != nil {
					return err
				}
			}
		case b := <-frames:
			if string(b) == "PING" {
				if err := c.SetReadDeadline(time.Now().Add(10 * time.Second)); err != nil {
					return err
				}
				if err := writeFrame(c, "PONG"); err != nil {
					return err
				}
			} else if err := s.apply(ctx, b); err != nil {
				return fmt.Errorf("clipboard update failed: %w", err)
			}
		}
	}
}
