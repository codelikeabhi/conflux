//go:build linux || darwin

package main

func nearbyFD(fd uintptr) int { return int(fd) }
