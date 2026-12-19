package main

import (
	"errors"
	"fmt"
	"strings"
	"time"
)

func extraCommand(hw hardware, args []string) (bool, error) {
	switch args[0] {
	case "update":
		return true, updateCommand(args[1:])
	case "slots":
		if len(args) != 1 {
			return true, errors.New("run slots to review the pair first")
		}
		return true, slotsUI(nil)
	case "transfer":
		return true, transferCommand(args[1:])
	case "nearby":
		if len(args) == 3 && nearbyQuery(args[1]) != "" {
			return true, nearbyCommand(args[1], args[2])
		}
		if len(args) != 2 {
			return true, errors.New("choose pair, temporary, transfer or offer")
		}
		return true, nearbyCommand(args[1], "")
	case "diagnostics":
		if len(args) != 1 {
			return true, errors.New("diagnostics takes no additional arguments")
		}
		return true, withDisplay(func() error { fmt.Println(deskReport(hw)); return nil })
	case "compatibility":
		if len(args) == 1 {
			fmt.Println(compatibilityGuide())
		} else {
			fmt.Println(searchCompatibility(strings.Join(args[1:], " ")))
		}
		return true, nil
	case "handback":
		if len(args) != 2 || (args[1] != "1" && args[1] != "2") {
			return true, errors.New("choose one verified display, 1 or 2")
		}
		return true, withDisplay(func() error { return handBack(hw, int(args[1][0]-'0')) })
	case "recover":
		if len(args) == 1 {
			return true, withDisplay(func() error { fmt.Println(recoveryPlan(hw)); return nil })
		}
		if len(args) != 2 {
			return true, errors.New("choose display 1, 2 or all")
		}
		switch args[1] {
		case "1", "2":
			return true, withDisplay(func() error { return recoverScreen(hw, int(args[1][0]-'0')) })
		case "all":
			return true, withDisplay(func() error { return recoverDesk(hw) })
		default:
			return true, errors.New("choose display 1, 2 or all")
		}
	}
	return false, nil
}

func deskTools(hw hardware, p Profile, view graphical) error {
	actions := []trayAction{{"Desk Diagnostics", "diagnostics"}, {"Monitor Database", "catalog"}, {"Recover Displays", "recover"}, {"Switch Pair", "slots"}, {"Software Updates", "updates"}}
	tool, err := chooseAction(view, "Tools", "Check your desk, recover displays or manage Conflux.", "Open", actions)
	if err != nil {
		return err
	}
	var text string
	switch tool.command {
	case "updates":
		return updateUI(view)
	case "slots":
		return slotsUI(view)
	case "catalog":
		entries := compatibilityRecords()
		names := make([]string, 0, len(entries))
		for _, r := range entries {
			names = append(names, r.Vendor+" "+r.Model+" • "+r.Controller+" • "+r.Connection)
		}
		n, e := (guide{view}).pick(tool.title, "Choose the controller and cable that match your desk.", names)
		if e != nil {
			return e
		}
		r := entries[n]
		text = r.summary() + "\n\nProduct code • " + r.EDID + "\nSource • " + r.Evidence + "\n\nVerify both directions on your own desk."
	case "diagnostics", "recover":
		view.working("Checking displays…", func() {
			err = withDisplay(func() error {
				if tool.command == "recover" {
					text = recoveryPlan(hw)
				} else {
					text = deskReport(hw)
				}
				return nil
			})
		})
		if err != nil {
			return err
		}
		if tool.command == "recover" && p.Verified && p.valid() && p.Other != 0 {
			destinations := []trayAction{{"Display 1", "1"}}
			if p.Second != nil {
				destinations = append(destinations, trayAction{"Display 2", "2"}, trayAction{"All Displays", "all"})
			}
			if _, e := view.show(panel{title: "Recovery Plan", details: text, accept: "Continue"}); e != nil {
				return e
			}
			for i, q := range savedRoutes(p) {
				destinations = append(destinations, trayAction{fmt.Sprintf("Hand Back Display %d • %s", i+1, label(q.Other)), fmt.Sprintf("back%d", i+1)})
			}
			dest, e := chooseAction(view, tool.title, "Return a display here or hand one back to the other computer.", "Review", destinations)
			if e != nil {
				return e
			}
			action, id := "recover", dest.command
			details, confirm := "Return "+dest.title+" to this computer?", "Return Here"
			if strings.HasPrefix(id, "back") {
				action, id = "handback", strings.TrimPrefix(id, "back")
				details, confirm = dest.title+" to the other computer? This computer may lose its picture.", "Hand Back"
			}
			if _, e := view.show(panel{title: tool.title, details: details, accept: confirm}); e != nil {
				return e
			}
			view.working("Requesting the verified input…", func() {
				err = withDisplay(func() error {
					latest, e := load()
					if e != nil || !sameRoutes(p, latest) {
						return errors.New("the setup changed. Review the saved inputs again")
					}
					if action == "handback" {
						return returnVerified(hw, latest, int(id[0]-'0'), true, time.Sleep)
					}
					if id == "all" {
						return recoverVerified(hw, latest, 0, time.Sleep)
					}
					return recoverVerified(hw, latest, int(id[0]-'0'), time.Sleep)
				})
			})
			if err != nil {
				return err
			}
			text = "Return requested. Confirm the picture before continuing."
		}
	}
	_, err = view.show(panel{title: tool.title, details: text})
	return err
}
