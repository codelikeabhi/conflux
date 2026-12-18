//go:build !windows && !linux

package main

func restoreAvailable() bool              { return false }
func captureWindows(uint32) []savedWindow { return nil }
func restoreWindows(restoreSnapshot)      {}
