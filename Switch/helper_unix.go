//go:build linux || darwin

package main

import "os/exec"

// Unix helper processes do not create a terminal window.
func prepareHelper(*exec.Cmd) {}
