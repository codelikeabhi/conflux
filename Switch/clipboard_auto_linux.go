package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/godbus/dbus/v5"
)

const clipUnit = "conflux-clipboard.service"

func clipPaths() (string, string, error) {
	root, err := os.UserConfigDir()
	if err != nil {
		return "", "", err
	}
	return filepath.Join(root, "Conflux", "clipboard.json"), filepath.Join(root, "systemd", "user", clipUnit), nil
}

func storePrivate(path string, data []byte) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	f, err := os.CreateTemp(dir, ".conflux-")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	_, err = f.Write(data)
	closeErr := f.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), path)
}

func loadClip(path string) (clipPair, error) {
	var p clipPair
	info, err := os.Lstat(path)
	if err != nil {
		return p, err
	}
	if !info.Mode().IsRegular() || info.Mode().Perm()&0077 != 0 || info.Size() > 16384 {
		return p, errors.New("clipboard settings must be private to your account")
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return p, err
	}
	if json.Unmarshal(data, &p) != nil {
		return p, errors.New("invalid clipboard settings")
	}
	return p, nil
}

func clipControl(args ...string) error {
	ctx, cancel := context.WithTimeout(context.Background(), 12*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "systemctl", append([]string{"--user"}, args...)...)
	if b, err := cmd.CombinedOutput(); err != nil {
		return fmt.Errorf("clipboard service: %s (%w)", strings.TrimSpace(string(b)), err)
	}
	return nil
}

func unitContents(exe string) (string, error) {
	if !filepath.IsAbs(exe) || strings.ContainsAny(exe, "\r\n") {
		return "", errors.New("invalid Conflux executable path")
	}
	quoted := strings.NewReplacer("\\", "\\\\", "\"", "\\\"", "%", "%%", "$", "$$").Replace(exe)
	return `# Managed by Conflux
[Unit]
Description=Conflux Clipboard Sync
PartOf=graphical-session.target
After=graphical-session-pre.target

[Service]
ExecStart="` + quoted + `" clipboard run
Restart=on-failure
RestartSec=12
UMask=0077
NoNewPrivileges=yes

[Install]
WantedBy=graphical-session.target
`, nil
}

func manageClip(action string) error {
	path, unit, err := clipPaths()
	if err != nil {
		return err
	}
	if data, e := os.ReadFile(unit); e == nil && !strings.HasPrefix(string(data), "# Managed by Conflux\n") {
		return errors.New("existing service file is not managed by Conflux")
	} else if e != nil && !errors.Is(e, os.ErrNotExist) {
		return e
	}
	switch action {
	case "pause", "forget":
		if _, e := os.Stat(unit); e == nil {
			if err = clipControl("disable", "--now", clipUnit); err != nil {
				return err
			}
		}
		if action == "forget" {
			for _, f := range []string{unit, path} {
				if err = os.Remove(f); err != nil && !errors.Is(err, os.ErrNotExist) {
					return err
				}
			}
			return clipControl("daemon-reload")
		}
		return nil
	case "resume":
		p, e := loadClip(path)
		if e != nil {
			return e
		}
		if _, err = p.config(); err != nil {
			return err
		}
		exe, e := os.Executable()
		if e != nil {
			return e
		}
		contents, e := unitContents(exe)
		if e != nil {
			return e
		}
		if err = storePrivate(unit, []byte(contents)); err != nil {
			return err
		}
		if err = clipControl("daemon-reload"); err != nil {
			return err
		}
		return clipControl("enable", "--now", clipUnit)
	}
	return errors.New("unknown clipboard action")
}

func setupClip(ctx context.Context, host string, approve func(string) bool) error {
	path, _, err := clipPaths()
	if err != nil {
		return err
	}
	lock, err := acquire("clipboard-setup")
	if err != nil {
		return err
	}
	defer lock.Close()
	if _, err = os.Lstat(path); !errors.Is(err, os.ErrNotExist) {
		return errors.New("already paired. Forget the current computer before pairing again")
	}
	if _, err = localClipboard(); err != nil {
		return err
	}
	if err = clipControl("show", "--property=Version"); err != nil {
		return errors.New("sign in to the Linux desktop with systemd user services")
	}
	p, err := setupNetworkPair(ctx, host, approve)
	if err != nil {
		return err
	}
	raw, err := json.Marshal(p)
	if err != nil {
		return err
	}
	if err = storePrivate(path, raw); err != nil {
		return err
	}
	if err = manageClip("resume"); err != nil {
		return fmt.Errorf("paired but could not start. Try conflux-switch clipboard resume: %w", err)
	}
	return nil
}

// DHCP can change the route. Keep the existing trust anchor and paused state.
func changeClipHost(host string) error {
	if !validHost(host) {
		return errors.New("enter a hostname or IP without a port")
	}
	path, _, err := clipPaths()
	if err != nil {
		return err
	}
	p, err := loadClip(path)
	if err != nil {
		return err
	}
	if p.Host == "" {
		return errors.New("this computer is the host")
	}
	p.Host = host
	if _, err = p.config(); err != nil {
		return err
	}
	raw, err := json.Marshal(p)
	if err != nil {
		return err
	}
	if err = storePrivate(path, raw); err != nil {
		return err
	}
	return clipControl("try-restart", clipUnit)
}

func clipStatus(text string) {
	if dir := os.Getenv("XDG_RUNTIME_DIR"); dir != "" {
		path := filepath.Join(dir, "conflux-clipboard.status")
		if old, err := os.ReadFile(path); err == nil && string(old) == text {
			return
		}
		_ = storePrivate(path, []byte(text))
	}
}

func clipSummary() string {
	if clipControl("is-active", "--quiet", clipUnit) != nil {
		if clipControl("is-enabled", "--quiet", clipUnit) != nil {
			return "Paused"
		}
		if clipControl("is-active", "--quiet", "graphical-session.target") != nil {
			return "Waiting for desktop"
		}
		return "Reconnecting"
	}
	if dir := os.Getenv("XDG_RUNTIME_DIR"); dir != "" {
		if data, err := os.ReadFile(filepath.Join(dir, "conflux-clipboard.status")); err == nil {
			return clean(string(data))
		}
	}
	return "Connecting"
}

func screenLocked(bus *dbus.Conn) bool {
	if bus == nil {
		return false
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	var active bool
	err := bus.Object("org.freedesktop.ScreenSaver", "/ScreenSaver").CallWithContext(ctx, "org.freedesktop.ScreenSaver.GetActive", dbus.FlagNoAutoStart).Store(&active)
	return err == nil && active
}

// KDE can activate graphical-session.target before it publishes the display
// to the user service manager. Wait for that session instead of guessing a
// socket or using the SSH session that installed the service.
func sessionDisplay(ctx context.Context, bus *dbus.Conn) []string {
	if bus == nil {
		return nil
	}
	request, cancel := context.WithTimeout(ctx, time.Second)
	defer cancel()
	var env dbus.Variant
	manager := bus.Object("org.freedesktop.systemd1", "/org/freedesktop/systemd1")
	if manager.CallWithContext(request, "org.freedesktop.DBus.Properties.Get", 0, "org.freedesktop.systemd1.Manager", "Environment").Store(&env) != nil {
		return nil
	}
	values, _ := env.Value().([]string)
	return values
}

func waitForDesktop(ctx context.Context, read func() []string, interval time.Duration) error {
	if os.Getenv("WAYLAND_DISPLAY") != "" || os.Getenv("DISPLAY") != "" {
		return nil
	}
	ctx, cancel := context.WithTimeout(ctx, 45*time.Second)
	defer cancel()
	for ctx.Err() == nil {
		// Only import display connection fields. Never log session data.
		for _, entry := range read() {
			name, value, ok := strings.Cut(entry, "=")
			if !ok || value == "" {
				continue
			}
			switch name {
			case "WAYLAND_DISPLAY", "DISPLAY", "XAUTHORITY":
				if err := os.Setenv(name, value); err != nil {
					return err
				}
			}
		}
		if os.Getenv("WAYLAND_DISPLAY") != "" || os.Getenv("DISPLAY") != "" {
			return nil
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(interval):
		}
	}
	return ctx.Err()
}

func runClipboard(ctx context.Context) error {
	path, _, err := clipPaths()
	if err != nil {
		return err
	}
	p, err := loadClip(path)
	if err != nil {
		return err
	}
	_, err = p.config()
	if err != nil {
		return err
	}
	lock, err := acquire("clipboard-worker")
	if err != nil {
		return err
	}
	defer lock.Close()
	bus, _ := dbus.ConnectSessionBus()
	if bus != nil {
		defer bus.Close()
	}
	clipStatus("Waiting for desktop")
	if err = waitForDesktop(ctx, func() []string { return sessionDisplay(ctx, bus) }, time.Second); err != nil {
		if ctx.Err() != nil {
			return nil
		}
		return errors.New("desktop did not publish a display")
	}
	d, err := localClipboard()
	if err != nil {
		return err
	}
	clipStatus("Connecting")
	defer clipStatus("Paused")
	return runPairedClipboard(ctx, p, d, func() bool { return screenLocked(bus) }, clipStatus)
}

func temporaryClipboard(ctx context.Context, host string, approve func(string) bool, gui bool) error {
	d, e := localClipboard()
	if e != nil {
		return e
	}
	lock, e := acquire("clipboard-worker")
	if e != nil {
		return errors.New("pause the active session first")
	}
	defer lock.Close()
	pair, e := setupPair(ctx, host, temporaryFrames, approve)
	if e != nil {
		return e
	}
	ctx, stop := context.WithTimeout(ctx, 30*time.Minute)
	defer stop()
	bus, _ := dbus.ConnectSessionBus()
	if bus != nil {
		defer bus.Close()
	}
	const label = "Temporary Sync • 30 minutes"
	if gui {
		closeDialog, e := clipProgress(stop, label+"\nCancel to end this session.")
		if e != nil {
			return e
		}
		defer closeDialog()
	} else {
		fmt.Println(label + " • Ctrl+C to stop")
	}
	return runPairedClipboard(ctx, pair, d, func() bool { return screenLocked(bus) }, func(s string) {
		if !gui {
			fmt.Println(s)
		}
	})
}

func (platform) syncClipboard(args []string) error {
	if len(args) == 0 {
		host, e := prompt("Temporary Sync • Enter host address to join, or type HOST to host:")
		if e != nil || host == "" {
			return canceled
		}
		args = []string{"temporary"}
		if host != "HOST" {
			args = append(args, host)
		}
	}
	if len(args) == 2 && args[0] == "address" {
		return changeClipHost(args[1])
	}
	if (len(args) == 1 && (args[0] == "host" || args[0] == "temporary")) || (len(args) == 2 && (args[0] == "pair" || args[0] == "temporary")) {
		ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
		defer cancel()
		host := ""
		if len(args) == 2 {
			host = strings.TrimSpace(args[1])
			if !validHost(host) {
				return errors.New("enter a hostname or IP address")
			}
		} else {
			fmt.Println("On the other computer, join", clipboardAddresses())
		}
		approve := func(code string) bool {
			fmt.Println("Compare every group on both computers:", code)
			fmt.Println("New plain text may include passwords.")
			answer, e := prompt("Only if the codes match, confirm there and type PAIR here:")
			return e == nil && answer == "PAIR"
		}
		if args[0] == "temporary" {
			fmt.Println("Share plain text for up to 30 minutes. Pairing will not be saved.")
			return temporaryClipboard(ctx, host, approve, false)
		}
		fmt.Println("Automatic Sync starts at login after both computers confirm.")
		err := setupClip(ctx, host, approve)
		if err == nil {
			fmt.Println("Paired. Pause with conflux-switch clipboard pause.")
		}
		return err
	}
	if len(args) == 1 {
		switch args[0] {
		case "run":
			ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
			defer cancel()
			return runClipboard(ctx)
		case "status":
			path, _, err := clipPaths()
			if err != nil {
				return err
			}
			if _, err = loadClip(path); errors.Is(err, os.ErrNotExist) {
				fmt.Println("Not paired")
				return nil
			} else if err != nil {
				return err
			}
			fmt.Println(clipSummary())
			return nil
		case "resume", "pause", "forget":
			return manageClip(args[0])
		}
	}
	return errors.New("usage: conflux-switch clipboard [host | pair HOST | temporary [HOST] | address HOST | status | pause | resume | forget]")
}

// While listening for a new peer, keep the address visible and give the
// user a way to cancel without waiting for the pairing timeout.
func clipProgress(cancel context.CancelFunc, label string) (func(), error) {
	progress := zenity("--progress", "--pulsate", "--auto-close", "--width=420", "--text="+label)
	pipe, e := progress.StdinPipe()
	if e != nil {
		return nil, e
	}
	if e = progress.Start(); e != nil {
		pipe.Close()
		return nil, e
	}
	closed := make(chan struct{})
	go func() {
		if progress.Wait() != nil {
			cancel()
		}
		close(closed)
	}()
	return func() { pipe.Close(); <-closed }, nil
}

func (p platform) clipboardUI() error {
	path, _, err := clipPaths()
	if err != nil {
		return err
	}
	saved, err := loadClip(path)
	if errors.Is(err, os.ErrNotExist) {
		choice, e := p.show(panel{"Clipboard Sync", "Choose one host. Plain text moves both ways.", []string{"Host • Start at Login", "Join • Start at Login", "Host for 30 Minutes", "Join for 30 Minutes"}, "Next"})
		if e != nil {
			return e
		}
		host := ""
		ctx, cancel := context.WithCancel(context.Background())
		defer cancel()
		finish := func() {}
		if choice%2 == 0 {
			finish, e = clipProgress(cancel, "Join from the other computer using this address.\n\n"+clipboardAddresses())
			if e != nil {
				return e
			}
			defer finish()
		} else {
			kind := "pair"
			if choice >= 2 {
				kind = "temporary"
			}
			host, e = pickNearby(p, kind)
			if e != nil {
				return e
			}
			if host == "" {
				result, e := zenity("--entry", "--text=Enter the address shown on the host.", "--entry-text=").Output()
				if e != nil {
					return canceled
				}
				host = strings.TrimSpace(string(result))
			}
			if !validHost(host) {
				return errors.New("enter a hostname or IP address")
			}
		}
		scope := "Sync starts at login."
		if choice >= 2 {
			scope = "Sync lasts up to 30 minutes."
		}
		approve := func(code string) bool {
			finish()
			if ctx.Err() != nil {
				return false
			}
			_, e := p.show(panel{"Compare All Six Groups", code + "\n\nConfirm only if all groups match. " + scope + " Unmarked passwords can sync.", nil, "Codes Match"})
			return e == nil
		}
		if choice >= 2 {
			return temporaryClipboard(ctx, host, approve, true)
		}
		e = setupClip(ctx, host, approve)
		if ctx.Err() != nil {
			return canceled
		}
		if e != nil {
			return e
		}
		_, e = p.show(panel{"Paired", "Clipboard Sync will reconnect automatically at login.", nil, "Done"})
		return e
	}
	if err != nil {
		return err
	}
	status := clipSummary()
	action, label := "pause", "Pause Sync"
	if status == "Paused" {
		action, label = "resume", "Resume Sync"
	}
	address := "Hosting here"
	items := []string{label, "Forget Computer…"}
	if saved.Host != "" {
		address = saved.Host
		items = append(items, "Update Host Address…")
	}
	n, err := p.show(panel{"Clipboard Sync", status + " • " + address + "\n\nPause before copying secrets.", items, "Choose"})
	if err != nil {
		return err
	}
	switch n {
	case 0:
		return manageClip(action)
	case 1:
		if _, err = p.show(panel{"Forget This Computer?", "Stop sharing and remove this pairing and login service.", nil, "Forget Computer"}); err != nil {
			return err
		}
		return manageClip("forget")
	case 2:
		result, e := zenity("--entry", "--text=Enter the new address for the same computer.", "--entry-text="+saved.Host).Output()
		if e != nil {
			return canceled
		}
		return changeClipHost(strings.TrimSpace(string(result)))
	}
	return nil
}
