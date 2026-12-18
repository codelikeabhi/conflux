package main

import (
	"errors"
	"fmt"
	"html"
	"os"
	"os/exec"
	"strconv"
	"strings"
)

func zenity(args ...string) *exec.Cmd {
	cmd := exec.Command("zenity", args...)
	if locale := os.Getenv("LC_ALL") + os.Getenv("LC_CTYPE") + os.Getenv("LANG"); locale == "" || locale == "C" || locale == "POSIX" {
		cmd.Env = append(os.Environ(), "LC_ALL=C.UTF-8")
	}
	return cmd
}

// Zenity uses the current desktop's GTK theme on X11 and Wayland.
// No shell, no user-provided executable names, and no text parsing for
// consent. An accepted dialog is the only affirmative result.
func (platform) show(p panel) (int, error) {
	args := []string{"--title=Conflux", "--width=470"}
	text := "<b>" + html.EscapeString(p.title) + "</b>\n\n" + html.EscapeString(p.details)
	switch {
	case len(p.items) > 0:
		height := "--height=475"
		if len(p.items) < 7 {
			height = "--height=365"
		}
		args = append(args, "--list", height, "--text="+text, "--hide-header", "--column=ID", "--column=Action", "--hide-column=1", "--print-column=1", "--ok-label="+p.accept)
		if p.title == "Your Desk" {
			args = append(args, "--cancel-label=Quit")
		}
		for i, name := range p.items {
			args = append(args, strconv.Itoa(i+1), " "+html.EscapeString(name))
		}
	case p.accept != "":
		args = append(args, "--question", "--default-cancel", "--text="+text, "--ok-label="+p.accept)
	default:
		args = append(args, "--text-info", "--height=340", "--ok-label=Done")
	}
	cmd := zenity(args...)
	if p.accept == "" {
		cmd.Stdin = strings.NewReader(p.title + "\n\n" + p.details)
	}
	result, err := cmd.Output()
	if err != nil {
		var exit *exec.ExitError
		if errors.As(err, &exit) && exit.ExitCode() == 1 {
			return 0, canceled
		}

		return 0, errors.New("could not show the Conflux dialog. Install Zenity or use conflux-switch in a terminal")
	}
	if len(p.items) == 0 {
		return 0, nil
	}
	n, err := strconv.Atoi(strings.TrimSpace(string(result)))
	if err != nil || n < 1 || n > len(p.items) {
		return 0, canceled
	}
	return n - 1, nil
}
func (platform) working(text string, task func()) {
	cmd := zenity("--progress", "--pulsate", "--auto-close", "--no-cancel", "--title=Conflux", "--width=430", "--text="+html.EscapeString(text))
	pipe, err := cmd.StdinPipe()
	if err == nil {
		if cmd.Start() == nil {
			fmt.Fprintln(pipe, "0")
			defer cmd.Wait()
		}
		defer pipe.Close()
	}
	task()
}
