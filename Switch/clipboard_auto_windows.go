package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

type windowsPair struct {
	Pair    clipPair
	Enabled bool
}

func clipStorePath() (string, error) {
	root, err := os.UserCacheDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(root, "Conflux", "clipboard.dpapi"), nil
}

// DPAPI's default scope binds this data to the current Windows user. No
// machine-wide credential or decryption key is written next to the file.
func protectPair(b []byte, encrypt bool) ([]byte, error) {
	if len(b) == 0 || len(b) > 64*1024 {
		return nil, errors.New("invalid clipboard settings")
	}
	in := windows.DataBlob{Size: uint32(len(b)), Data: &b[0]}
	var out windows.DataBlob
	var err error
	if encrypt {
		err = windows.CryptProtectData(&in, nil, nil, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN, &out)
	} else {
		err = windows.CryptUnprotectData(&in, nil, nil, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN, &out)
	}
	if err != nil {
		return nil, fmt.Errorf("Windows could not protect or read clipboard settings: %w", err)
	}
	defer windows.LocalFree(windows.Handle(unsafe.Pointer(out.Data)))
	raw := unsafe.Slice(out.Data, out.Size)
	defer clear(raw)
	return bytes.Clone(raw), nil
}

func writeClipFile(path string, b []byte) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	f, err := os.CreateTemp(dir, "clip-")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	_, err = f.Write(b)
	e := f.Close()
	if err != nil {
		return err
	}
	if e != nil {
		return e
	}
	return os.Rename(f.Name(), path)
}

func saveWinPair(path string, p windowsPair) error {
	b, err := json.Marshal(p)
	if err != nil {
		return err
	}
	defer clear(b)
	encrypted, err := protectPair(b, true)
	if err != nil {
		return err
	}
	return writeClipFile(path, encrypted)
}

func loadWinPair(path string) (windowsPair, []byte, error) {
	var p windowsPair
	encrypted, err := os.ReadFile(path)
	if err != nil {
		return p, nil, err
	}
	b, err := protectPair(encrypted, false)
	if err != nil {
		return p, nil, err
	}
	defer clear(b)
	if json.Unmarshal(b, &p) != nil || p.Pair.Pin == "" || len(p.Pair.Certificate) == 0 || len(p.Pair.PrivateKey) == 0 || p.Pair.Host != "" && !validHost(p.Pair.Host) {
		return windowsPair{}, nil, errors.New("invalid clipboard pairing. Forget this pairing and try again")
	}
	return p, encrypted, nil
}

func loginCommand(exe string) (string, error) {
	if !filepath.IsAbs(exe) || strings.ContainsAny(exe, "\"\r\n\x00") {
		return "", errors.New("invalid Conflux location")
	}
	command := `"` + exe + `" clipboard run`
	encoded, err := syscall.UTF16FromString(command)
	if err != nil || len(encoded) > 260 {
		return "", errors.New("move Conflux to a shorter path before enabling login")
	}
	return command, nil
}

// Only explicit, approved automatic pairings register a current-user startup
// entry. Pause and Forget remove exactly this entry.
func clipboardLogin(exe string) error {
	const path = `Software\Microsoft\Windows\CurrentVersion\Run`
	const name = "Conflux Clipboard Sync"
	if exe == "" {
		key, err := registry.OpenKey(registry.CURRENT_USER, path, registry.SET_VALUE)
		if errors.Is(err, registry.ErrNotExist) {
			return nil
		}
		if err != nil {
			return err
		}
		defer key.Close()
		err = key.DeleteValue(name)
		if errors.Is(err, registry.ErrNotExist) {
			return nil
		}
		return err
	}
	cmd, err := loginCommand(exe)
	if err != nil {
		return err
	}
	key, _, err := registry.CreateKey(registry.CURRENT_USER, path, registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer key.Close()
	return key.SetStringValue(name, cmd)
}

func waitClipboardStop() error {
	for i := 0; i < 40; i++ {
		if f, err := acquire("clipboard-worker"); err == nil {
			f.Close()
			return nil
		}
		time.Sleep(100 * time.Millisecond)
	}
	return errors.New("the clipboard worker is still closing. Check status before continuing")
}

func pauseWinClip(path string, forget bool) error {
	p, _, err := loadWinPair(path)
	if forget {
		err = os.Remove(path)
		if errors.Is(err, os.ErrNotExist) {
			err = nil
		}
	} else if err == nil {
		p.Enabled = false
		err = saveWinPair(path, p)
	}
	if err != nil {
		return err
	}
	loginErr := clipboardLogin("")
	_ = os.Remove(path + ".status")
	return errors.Join(loginErr, waitClipboardStop())
}

func enableWinClip(path string, p clipPair) error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	if err = waitClipboardStop(); err != nil {
		return err
	}
	if err = saveWinPair(path, windowsPair{p, true}); err != nil {
		return err
	}
	if err = clipboardLogin(exe); err == nil {
		cmd := exec.Command(exe, "clipboard", "run")
		cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
		err = cmd.Start()
		if err == nil {
			cmd.Process.Release()
			return nil
		}
	}
	return errors.Join(err, pauseWinClip(path, false))
}

func winClipStatus(path string, p windowsPair) string {
	if !p.Enabled {
		return "Paused"
	}
	if info, e := os.Stat(path + ".status"); e == nil && time.Since(info.ModTime()) < 10*time.Second {
		if b, e := os.ReadFile(path + ".status"); e == nil {
			return clean(string(b))
		}
	}
	return "Login enabled • worker inactive or starting"
}

func runWinClip(ctx context.Context, path string) error {
	lock, err := acquire("clipboard-worker")
	if err != nil {
		return errors.New("clipboard worker already active")
	}
	defer lock.Close()
	saved, generation, err := loadWinPair(path)
	if err != nil || !saved.Enabled {
		return err
	}
	d, err := localClipboard()
	if err != nil {
		return err
	}
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	done := make(chan struct{})
	var state string
	var mu sync.Mutex
	setStatus := func(s string) {
		mu.Lock()
		state = clean(s)
		mu.Unlock()
	}
	setStatus("Connecting…")
	go func() {
		defer close(done)
		ticker := time.NewTicker(500 * time.Millisecond)
		defer ticker.Stop()
		last := ""
		var savedAt time.Time
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				if b, e := os.ReadFile(path); e != nil || !bytes.Equal(b, generation) {
					cancel()
					return
				}
				mu.Lock()
				text := state
				mu.Unlock()
				if text != last || time.Since(savedAt) > 4*time.Second {
					_ = writeClipFile(path+".status", []byte(text))
					last, savedAt = text, time.Now()
				}
			}
		}
	}()
	err = runPairedClipboard(ctx, saved.Pair, d, windowsLocked, setStatus)
	cancel()
	<-done
	_ = os.Remove(path + ".status")
	return err
}
