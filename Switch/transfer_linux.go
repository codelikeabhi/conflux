package main

import (
	"context"
	"fmt"
	"html"
	"os"
	"path/filepath"
	"strings"
)

func transferAddress() (string, error) {
	raw, e := zenity("--entry", "--text=Enter the address shown on the receiving computer.").Output()
	if e != nil {
		return "", canceled
	}
	return strings.TrimSpace(string(raw)), nil
}

func transferPickFile() (string, error) {
	raw, e := zenity("--file-selection", "--title=Conflux • Choose One File").Output()
	if e != nil {
		return "", canceled
	}
	return strings.TrimSuffix(string(raw), "\n"), nil
}

func transferDownloads() (string, error) {
	home, e := os.UserHomeDir()
	return filepath.Join(home, "Downloads"), e
}

func transferWait(ctx context.Context, gui bool, text string, run func(context.Context) error) error {
	if !gui {
		fmt.Println(text + "\nCtrl+C to cancel.")
		return run(ctx)
	}
	step, cancel := context.WithCancel(ctx)
	defer cancel()
	finish, e := clipProgress(cancel, html.EscapeString(text))
	if e != nil {
		return e
	}
	e = run(step)
	finish()
	if step.Err() != nil {
		return canceled
	}
	return e
}
