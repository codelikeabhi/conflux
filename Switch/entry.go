//go:build linux || windows

package main

import (
	"fmt"
	"os"
)

var launcher string

func main() {
	hw := platform{}
	if launcher == "desktop" || len(os.Args) == 2 && os.Args[1] == "desktop" {
		if err := desktop(hw, hw); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		return
	}
	menu(hw)
}
