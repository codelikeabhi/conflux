package main

import (
	"os/exec"
	"syscall"
)

// The desktop app owns the UI. Its command-line helpers communicate over
// pipes and must not open separate console windows when launched from the tray.
func prepareHelper(cmd *exec.Cmd) {
	if cmd.SysProcAttr == nil {
		cmd.SysProcAttr = &syscall.SysProcAttr{}
	}
	cmd.SysProcAttr.HideWindow = true
}
