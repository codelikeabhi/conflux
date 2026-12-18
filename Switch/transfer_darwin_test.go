package main

import "errors"

// macOS uses TransferPane. This test target links only the portable protocol.
func transferUI(graphical) error     { return errors.New("use TransferPane on macOS") }
func transferCommand([]string) error { return errors.New("use TransferPane on macOS") }
