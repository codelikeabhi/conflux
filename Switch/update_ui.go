package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"time"
)

const updateUsage = "conflux-switch update status | check | download | auto off|check|download | channel stable|preview"

type updateSettings struct {
	Auto, Channel     string
	Last              time.Time
	Available, Staged string
	Digest            string
	Size              int64
	Failed            bool
}

func updatePrefs() (updateSettings, error) {
	cfg, err := configPath()
	if err != nil {
		return updateSettings{}, err
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(cfg), "updates.json"))
	if errors.Is(err, os.ErrNotExist) {
		return updateSettings{Auto: "off", Channel: "stable"}, nil
	}
	if err != nil {
		return updateSettings{}, err
	}
	var s updateSettings
	if json.Unmarshal(data, &s) != nil || !slices.Contains([]string{"off", "check", "download"}, s.Auto) ||
		(s.Channel != "stable" && s.Channel != "preview") || (s.Available != "" && updateNumber(s.Available) == nil) ||
		(s.Staged != "" && updateFilename(s.Available, s.Staged, runtime.GOARCH) == "") {
		return updateSettings{}, errors.New("invalid updates.json. Automatic updates are disabled")
	}
	return s, nil
}

// Write under the updates lock. Preferences are separate from the monitor profile.
func (s updateSettings) save() error {
	cfg, err := configPath()
	if err != nil {
		return err
	}
	dir := filepath.Dir(cfg)
	f, err := os.CreateTemp(dir, "updates-")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	err = json.NewEncoder(f).Encode(s)
	closeErr := f.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), filepath.Join(dir, "updates.json"))
}

func stagedMessage(path, format string) string {
	guide := "Quit Conflux and install this local package with your system package manager."
	switch format {
	case "zip":
		guide = "Quit Conflux, extract both executables into a new folder and open Conflux.exe."
	case "tar":
		guide = "Quit Conflux, extract the archive and replace your portable conflux-switch binary."
	}
	return "Verified download\n" + path + "\n\n" + guide
}
func (s updateSettings) summary() string {
	return fmt.Sprintf("Conflux %s  •  %s channel  •  Automatic updates: %s", updateVersion, s.Channel, s.Auto)
}
func (s updateSettings) status() string {
	msg := s.summary()
	if s.Last.IsZero() {
		return msg
	}
	msg += "\nLast automatic attempt " + s.Last.Local().Format("02 Jan 2006 15:04")
	if s.Failed {
		return msg + "\nCheck or download did not finish. Choose Check Now to retry."
	}
	if s.Available == "" {
		return msg
	}
	if slices.Compare(updateNumber(s.Available), updateNumber("v"+updateVersion)) <= 0 {
		return msg + "\nAlready installed or superseded."
	}
	msg += "\n" + s.Available + " available."
	if s.Staged != "" {
		if cache, err := os.UserCacheDir(); err == nil {
			path := filepath.Join(cache, "Conflux", "Updates", updateFilename(s.Available, s.Staged, runtime.GOARCH))
			if st, e := os.Lstat(path); e == nil && st.Mode().IsRegular() {
				if f, e := os.Open(path); e == nil {
					defer f.Close()
					a := updateAsset{Size: s.Size, Digest: s.Digest}
					if a.Size <= 0 || a.Size > maxUpdateSize || a.verify(f, io.Discard) != nil {
						return msg + "\nCached download failed verification. Do not install it."
					}
					msg += "\n" + stagedMessage(path, s.Staged)
				}
			}
		}
	}
	return msg
}

func setUpdatePref(key, value string) (string, error) {
	if !(key == "auto" && slices.Contains([]string{"off", "check", "download"}, value) ||
		key == "channel" && (value == "stable" || value == "preview")) {
		return "", errors.New(updateUsage)
	}
	lock, err := acquire("updates")
	if err != nil {
		return "", err
	}
	defer lock.Close()
	s, err := updatePrefs()
	if err != nil {
		return "", err
	}
	if key == "channel" {
		if value != s.Channel {
			s.Available, s.Staged, s.Failed = "", "", false
		}
		s.Channel = value
	} else {
		s.Auto = value
	}
	return s.status(), s.save()
}

func checkUpdate(ctx context.Context, s *updateSettings, download bool) (string, error) {
	c := updateHTTP()
	r, err := newestUpdate(ctx, c, s.Channel == "preview")
	if err != nil {
		return "", err
	}
	s.Available, s.Staged = r.Tag, ""
	if r.Tag == "" {
		return "No newer release on the " + s.Channel + " channel.", nil
	}
	if !download {
		return r.Tag + " is available. Choose Download Verified Update or run conflux-switch update download.\n\n" + r.URL, nil
	}
	format := updateFormat()
	path, err := r.stage(ctx, c, format, runtime.GOARCH)
	if err != nil {
		return "", err
	}
	a, _ := r.asset(format, runtime.GOARCH)
	s.Staged, s.Digest, s.Size = format, a.Digest, a.Size
	return stagedMessage(path, format), nil
}

func runUpdate(args []string) (string, error) {
	if len(args) == 2 {
		return setUpdatePref(args[0], args[1])
	}
	if len(args) != 1 {
		return "", errors.New(updateUsage)
	}
	s, err := updatePrefs()
	if err != nil {
		return "", err
	}
	switch args[0] {
	case "status":
		return s.status(), nil
	case "check", "download":
		return checkUpdate(context.Background(), &s, args[0] == "download")
	default:
		return "", errors.New(updateUsage)
	}
}
func updateCommand(args []string) error {
	msg, err := runUpdate(args)
	if err == nil {
		fmt.Println(msg)
	}
	return err
}

// Persist the attempt before network I/O so restarting offline cannot cause a retry loop.
func automaticUpdate(ctx context.Context, now time.Time, check func(context.Context, *updateSettings, bool) (string, error)) error {
	due := func(s updateSettings) bool { return s.Auto != "off" && now.Sub(s.Last) >= 24*time.Hour }
	s, err := updatePrefs()
	if err != nil || !due(s) || ctx.Err() != nil {
		return err
	}
	lock, err := acquire("updates")
	if err != nil {
		return err
	}
	defer lock.Close()
	s, err = updatePrefs()
	if err != nil || !due(s) || ctx.Err() != nil {
		return err
	}
	s.Last, s.Failed, s.Available, s.Staged = now, true, "", ""
	if err = s.save(); err != nil {
		return err
	}
	if _, err = check(ctx, &s, s.Auto == "download"); err != nil {
		return err
	}
	s.Failed = false
	return s.save()
}

func startUpdateScheduler() func() {
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		tick := time.NewTicker(time.Hour)
		defer tick.Stop()
		for {
			_ = automaticUpdate(ctx, time.Now(), checkUpdate)
			select {
			case <-ctx.Done():
				return
			case <-tick.C:
			}
		}
	}()
	return func() { cancel(); <-done }
}

func updateUI(view graphical) error {
	s, err := updatePrefs()
	if err != nil {
		return err
	}
	intro := s.summary() + "\nCheck GitHub for updates. Installation is always manual."
	if s.Failed {
		intro += "\nLast automatic attempt failed."
	} else if slices.Compare(updateNumber(s.Available), updateNumber("v"+updateVersion)) > 0 {
		intro += "\n" + s.Available + " available. See Update Status."
	}
	choice, err := chooseAction(view, "Software Updates", intro, "Continue", []trayAction{
		{"Check Now", "check"}, {"Download Verified Update", "download"}, {"Automatic Updates", "auto"}, {"Release Channel", "channel"}, {"Update Status", "status"},
	})
	if err != nil {
		return err
	}
	var result string
	switch choice.command {
	case "status":
		result = s.status()
	case "auto", "channel":
		details := "While Conflux is open, check GitHub at most once a day. Downloads are saved to your cache."
		options := []trayAction{{"Off", "off"}, {"Check Only", "check"}, {"Check and Download", "download"}}
		if choice.command == "channel" {
			details = "Preview includes prereleases for manual and automatic checks."
			options = []trayAction{{"Stable", "stable"}, {"Include Previews", "preview"}}
		}
		option, e := chooseAction(view, choice.title, details, "Save", options)
		if e != nil {
			return e
		}
		result, err = setUpdatePref(choice.command, option.command)
	default:
		view.working("Checking GitHub releases…", func() { result, err = runUpdate([]string{choice.command}) })
	}
	if err != nil {
		return err
	}
	_, err = view.show(panel{title: "Software Updates", details: result})
	return err
}
