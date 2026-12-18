//go:build linux || windows

package main

import (
	"fmt"
	"os"
)

var launcher string

func main() {
	hw := platform{}
	worker := len(os.Args) == 3 && os.Args[1] == "clipboard" && os.Args[2] == "run"
	if (launcher == "desktop" && !worker) || len(os.Args) == 2 && os.Args[1] == "desktop" {
		if err := desktop(hw, hw); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		return
	}
	menu(hw)
}
