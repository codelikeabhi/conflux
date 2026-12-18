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
	cmd := exec.Command("zenity", append([]string{"--title=" + appTitle}, args...)...)
	if locale := os.Getenv("LC_ALL") + os.Getenv("LC_CTYPE") + os.Getenv("LANG"); locale == "" || locale == "C" || locale == "POSIX" {
		cmd.Env = append(os.Environ(), "LC_ALL=C.UTF-8")
	}
	return cmd
}

// Zenity uses the current desktop's GTK theme on X11 and Wayland.
// No shell, no user-provided executable names, and no text parsing for
// consent. An accepted dialog is the only affirmative result.
func (platform) show(p panel) (int, error) {
	args := []string{"--width=470"}
	text := "<b>" + html.EscapeString(p.title) + "</b>\n\n" + html.EscapeString(p.details)
	switch {
	case len(p.items) > 0:
		// The native bottom-left button already quits the app.
		if p.title == "Your Desk" && p.items[len(p.items)-1] == "Quit Conflux" {
			p.items = p.items[:len(p.items)-1]
		}
		// Zenity places the description above the list. Reserve height for
		// each line so the final option is visible on a typical GTK theme.
		lines := 0
		for _, line := range strings.Split(p.details, "\n") {
			lines += max(1, (len([]rune(line))+53)/54)
		}
		height := "--height=" + strconv.Itoa(251+min(lines-1, 5)*21+min(10, max(3, len(p.items)))*33)
		args = append(args, "--list", height, "--text="+text, "--hide-header", "--column=ID", "--column=Action", "--hide-column=1", "--print-column=1", "--ok-label="+p.accept)
		switch p.title {
		case "Your Desk":
			args = append(args, "--cancel-label=Quit")
		case "Background Controls", "Monitor Setup":
			args = append(args, "--cancel-label=Back")
		}
		for i, name := range p.items {
			args = append(args, strconv.Itoa(i+1), " "+html.EscapeString(name))
		}
	case p.accept != "":
		args = append(args, "--question", "--default-cancel", "--text="+text, "--ok-label="+p.accept)
	case len(p.details) < 200 && !strings.Contains(p.details, "\n"):
		args = append(args, "--info", "--text="+text, "--ok-label=Done")
	default:
		args = append(args, "--text-info", "--height=426", "--ok-label=Done")
	}
	cmd := zenity(args...)
	if p.accept == "" && (len(p.details) >= 200 || strings.Contains(p.details, "\n")) {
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
	done := make(chan struct{})
	go func() { defer close(done); task() }()
	if !waitForProgress(done) {
		return
	}
	cmd := zenity("--progress", "--pulsate", "--auto-close", "--no-cancel", "--width=430", "--text="+html.EscapeString(text))
	pipe, err := cmd.StdinPipe()
	if err == nil {
		if cmd.Start() == nil {
			fmt.Fprintln(pipe, "0")
			defer cmd.Wait()
		}
		defer pipe.Close()
	}
	<-done
}
