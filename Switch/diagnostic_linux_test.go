package main

import "testing"

func TestCatalogEDIDCode(t *testing.T) {
	b := make([]byte, 128)
	copy(b, []byte{0, 255, 255, 255, 255, 255, 255, 0, 0x1e, 0x6d, 0x7e, 0x78})
	for _, v := range b[:127] {
		b[127] -= v
	}
	if s := productCode(b); s != "GSM787E" {
		t.Fatal(s)
	}
	b[13]++
	if productCode(b) != "" || productCode(b[:12]) != "" {
		t.Fatal("accepted invalid EDID")
	}
}
