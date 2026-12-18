package main

import (
	"encoding/json"
	"regexp"
	"slices"
	"strings"
	"testing"
)

func TestCatalogSchema(t *testing.T) {
	var raw struct {
		SchemaVersion int                 `json:"schemaVersion"`
		Records       []map[string]string `json:"records"`
	}
	if err := json.Unmarshal(compatibilityJSON, &raw); err != nil || raw.SchemaVersion != 1 || len(raw.Records) == 0 {
		t.Fatal(err)
	}
	keys := strings.Fields("vendor model edid controller controllerInput otherInput connection profile switchAway returnHome inputReadback notes evidence")
	code := regexp.MustCompile("^[A-Z]{3}[A-F0-9]{4}$")
	evidence := regexp.MustCompile(`^(Docs/[A-Za-z0-9_-]+\.md(#[a-z0-9-]+)?|https://github\.com/codelikeabhi/conflux/issues/[0-9]+)$`)
	for n, row := range raw.Records {
		if len(row) != len(keys) {
			t.Fatalf("record %d has unknown/missing fields", n)
		}
		for _, key := range keys {
			v, ok := row[key]
			if !ok || v == "" || v != clean(v) {
				t.Fatal(n, key)
			}
		}
		if !code.MatchString(row["edid"]) {
			t.Fatal("invalid manufacturer/product ID")
		}
		if !evidence.MatchString(row["evidence"]) {
			t.Fatal("invalid evidence link")
		}
		for _, key := range []string{"switchAway", "returnHome"} {
			if !slices.Contains([]string{"confirmed", "failed", "unknown"}, row[key]) {
				t.Fatal(key)
			}
		}
		if !slices.Contains([]string{"accurate", "stale", "unavailable", "unknown"}, row["inputReadback"]) {
			t.Fatal("readback")
		}
	}
}

func TestCatalogReadOnlySearch(t *testing.T) {
	for _, query := range []string{"", "LG", "34u640b", "gsm787e", "34-U640B USB-C", "lg HDMI 1", "macOS 34U"} {
		s := searchCompatibility(query)
		for _, fact := range []string{"LG 34U640B", "Return confirmed", "Readback stale", "Direct USB-C", "Docs/Compatibility.md#hardware-results"} {
			if !strings.Contains(s, fact) {
				t.Fatal(query, fact, s)
			}
		}
	}
	for _, query := range []string{"#%", "secret-machine", "LG Windows 9999"} {
		s := searchCompatibility(query)
		if !strings.Contains(s, "No published match") || strings.Contains(s, query) {
			t.Fatal(s)
		}
	}
}

func TestSeparateHDMIObservation(t *testing.T) {
	s := searchCompatibility("GSM787C")
	if !strings.Contains(s, "Arch Linux") || !strings.Contains(s, "Return unknown") || strings.Contains(s, "Return confirmed") {
		t.Fatal(s)
	}
}

func TestDDCUtilTerseCapabilities(t *testing.T) {
	const data = "(prot(monitor)type(lcd)model(WK95U)cmds(01 02 03 0C E3 F3)vcp(02 04 05 08 10 12 14(05 08 0B ) 16 18 1A 52 60(11 12 0F 10 ) AC AE B2 B6 C0 C6 C8 C9 D6(01 04) DF 62 8D F4 F5(01 02 03 04) F6(00 01 02) 4D 4E 4F 15(01 06 11 13 14 15 18 19 20 22 23 24 28 29 32 48) F7(00 01 02 03) F8(00 01) F9 EF FA(00 01) FD(00 01) FE(00 01 02) FF)mccs_ver(2.1)mswhql(1))"
	const prefix = "Unparsed capabilities string: "
	for _, input := range []string{data, prefix + data} {
		ports, err := inputs(Reading{ddcutilCapabilities(input), 15})
		if err != nil || !slices.Equal(ports, []int{17, 18, 15, 16}) {
			t.Fatal(ports, err)
		}
	}
	for _, input := range []string{prefix + prefix + data, "warning " + data, data + " extra", data + data} {
		if _, err := inputs(Reading{ddcutilCapabilities(input), 15}); err == nil {
			t.Fatal("ambiguous response")
		}
	}
}
