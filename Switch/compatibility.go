package main

import (
	_ "embed"
	"encoding/json"
	"fmt"
	"strings"
	"unicode"
)

// These observations are strictly advisory. Profile verification, DDC writes
// and recovery never read this database or infer support from model names.
//
//go:embed compatibility.json
var compatibilityJSON []byte

type communityRecord struct {
	Vendor, Model, EDID, Controller                  string
	ControllerInput, OtherInput, Connection, Profile string
	SwitchAway, ReturnHome, InputReadback            string
	Notes, Evidence                                  string
}

type communityDatabase struct {
	SchemaVersion int
	Records       []communityRecord
}

func compatibilityRecords() []communityRecord {
	var db communityDatabase
	if len(compatibilityJSON) > 1<<20 || json.Unmarshal(compatibilityJSON, &db) != nil || db.SchemaVersion != 1 {
		return nil
	}
	return db.Records
}

// Model search accepts punctuation and spacing differences. Hardware
// identification below requires an exact manufacturer/product code match.
func catalogTerm(s string) string {
	return strings.Map(func(r rune) rune {
		if unicode.IsLetter(r) || unicode.IsDigit(r) {
			return unicode.ToLower(r)
		}
		return -1
	}, s)
}
func (r communityRecord) matches(query string) bool {
	if strings.TrimSpace(query) == "" {
		return true
	}
	haystack := catalogTerm(strings.Join([]string{r.Vendor, r.Model, r.EDID, r.Controller, r.Connection, r.ControllerInput, r.OtherInput, r.Profile}, " "))
	var found bool
	for _, term := range strings.Fields(query) {
		term = catalogTerm(term)
		if term == "" {
			continue
		}
		if !strings.Contains(haystack, term) {
			return false
		}
		found = true
	}
	return found
}

func (r communityRecord) summary() string {
	return fmt.Sprintf("%s %s • %s • %s\n%s ↔ %s  ·  Away %s  ·  Return %s  ·  Readback %s\n%s",
		r.Vendor, r.Model, r.Controller, r.Connection, r.ControllerInput, r.OtherInput, r.SwitchAway, r.ReturnHome, r.InputReadback, r.Notes)
}

func compatibilityGuide() string { return searchCompatibility("") }

func searchCompatibility(query string) string {
	var results []string
	for _, r := range compatibilityRecords() {
		if r.matches(query) {
			results = append(results, r.summary()+"\nProduct code • "+r.EDID+"  ·  Source • "+r.Evidence)
		}
	}
	if len(results) == 0 {
		return "No published match. Run the read-only compatibility check and verify both directions for your exact setup."
	}
	return "Community results • exact setups only\n\n" + strings.Join(results, "\n\n") + "\n\nAlways verify both directions with your own monitor, cable and dock. The catalog cannot enable controls."
}
