package main

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"unicode/utf16"
)

func TestWinClipboardText(t *testing.T) {
	for _, sample := range []string{"Hello\r\nworld", "🎁 हाँ", "Ελληνικά", "a\nb"} {
		u := append(utf16.Encode([]rune(sample)), 0)
		if string(clipUTF8(u)) != sample {
			t.Fatal("UTF-16 round trip")
		}
	}
	for _, bad := range [][]uint16{{0}, {'a'}, {0xd800, 0}, {0xdc00, 0}, append(utf16.Encode([]rune(strings.Repeat("z", maxText+1))), 0)} {
		if clipUTF8(bad) != nil {
			t.Fatal("invalid text accepted")
		}
	}
	for _, marker := range []string{"CanIncludeInClipboardHistory", "CanUploadToCloudClipboard", "ExcludeClipboardContentFromMonitorProcessing", "KeePass", "Password manager", "org.nspasteboard.ConcealedType"} {
		if !privateFormat(marker) {
			t.Fatal(marker)
		}
	}
	if privateFormat("HTML Format") {
		t.Fatal("unexpected marker")
	}
}
func TestWinClipboardStartupCommand(t *testing.T) {
	cmd, err := loginCommand(`C:\Program Files\Conflux\Conflux.exe`)
	if err != nil || cmd != `"C:\Program Files\Conflux\Conflux.exe" clipboard run` {
		t.Fatal(cmd, err)
	}
	for _, exe := range []string{"local.exe", `C:\bad" path`, `C:\` + strings.Repeat("x", 256)} {
		if _, e := loginCommand(exe); e == nil {
			t.Fatal("unsafe path", exe)
		}
	}
}
func TestWinClipboardDPAPI(t *testing.T) {
	path := filepath.Join(t.TempDir(), "pair")
	p := windowsPair{Pair: clipPair{"pc.local", "PIN", []byte("test certificate"), []byte("test private key")}, Enabled: true}
	if err := saveWinPair(path, p); err != nil {
		t.Fatal(err)
	}
	got, raw, err := loadWinPair(path)
	if err != nil || bytes.Contains(raw, p.Pair.PrivateKey) || !bytes.Equal(got.Pair.PrivateKey, p.Pair.PrivateKey) || !got.Enabled {
		t.Fatal("DPAPI round trip", err)
	}
	raw[len(raw)-1] ^= 1
	if err = os.WriteFile(path, raw, 0600); err != nil {
		t.Fatal(err)
	}
	if _, _, err = loadWinPair(path); err == nil {
		t.Fatal("accepted tampered pairing")
	}
}
