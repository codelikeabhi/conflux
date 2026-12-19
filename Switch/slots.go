package main

import (
	"context"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os/exec"
	"strings"
	"time"
)

//go:embed slots.py
var slotProgram string

type slotResult struct {
	Key, Keyboard, Mouse, Error, Message string
	Slots                                []int
}

func (s slotResult) valid() bool {
	key, err := hex.DecodeString(s.Key)
	if err != nil || len(key) != 32 || s.Keyboard == "" || s.Mouse == "" || len(s.Slots) == 0 || len(s.Slots) > 2 {
		return false
	}
	prev := 0
	for _, n := range s.Slots {
		if n <= prev || n > 3 {
			return false
		}
		prev = n
	}
	return true
}

func runSlots(arguments ...string) (slotResult, error) {
	var result slotResult
	path, err := exec.LookPath("python3")
	if err != nil {
		return result, errors.New("direct Bluetooth switching requires Python 3 and HIDAPI")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 35*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, path, append([]string{"-I", "-S", "-B", "-"}, arguments...)...)
	prepareHelper(cmd)
	cmd.Stdin = strings.NewReader(slotProgram)
	data, err := cmd.Output()
	if err != nil || json.Unmarshal(data, &result) != nil {
		return result, errors.New("could not verify devices. Check the hardware slots before continuing")
	}
	if result.Error != "" {
		return result, errors.New(result.Error)
	}
	return result, nil
}
func slotsUI(view graphical) error {
	lock, err := acquire("switch-pair")
	if err != nil {
		return err
	}
	defer lock.Close()
	g := guide{view}
	var pair slotResult
	g.working("Checking Logitech Bluetooth slots…", func() { pair, err = runSlots("check") })
	if err != nil {
		return err
	}
	if !pair.valid() {
		return errors.New("the keyboard and mouse could not be verified")
	}
	choices := []string{}
	for _, n := range pair.Slots {
		choices = append(choices, fmt.Sprintf("Move Both to Slot %d", n))
	}
	index, err := g.pick("Switch Pair", clean(pair.Keyboard)+" + "+clean(pair.Mouse)+"\nCheck the slot points to the same computer on both devices. Use the hardware buttons to return.", choices)
	if err != nil {
		return err
	}
	var sent slotResult
	g.working("Moving keyboard, then mouse…", func() { sent, err = runSlots("move", fmt.Sprint(pair.Slots[index]), pair.Key) })
	if err != nil {
		return err
	}
	if sent.Message == "" {
		return errors.New("departure unconfirmed. Check both hardware slots")
	}
	if view == nil {
		fmt.Println(sent.Message)
		return nil
	}
	_, err = view.show(panel{title: "Switch Pair", details: sent.Message})
	return err
}
