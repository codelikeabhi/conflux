package main

import (
	"bytes"
	"context"
	"os"
	"testing"
	"time"
)

func TestTextTargets(t *testing.T) {
	for _, tt := range []struct{ list, want string }{
		{"TARGETS\nUTF8_STRING\n", "UTF8_STRING"},
		{"text/plain;charset=utf-8\ntext/plain", "text/plain;charset=utf-8"},
		{"image/png", ""}, {"UTF8_STRING\ntext/uri-list", ""},
		{"text/plain\nx-kde-passwordManagerHint", ""},
	} {
		if got := textTarget([]byte(tt.list)); got != tt.want {
			t.Errorf("got %q, expected %q", got, tt.want)
		}
	}
}

// Run only in a throwaway graphical session. Never overwrite a real clipboard.
func TestDisposableClipboard(t *testing.T) {
	if os.Getenv("CONFLUX_TEST_DISPOSABLE_DESKTOP") != "1" {
		t.Skip("requires isolated virtual desktop")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	d, err := localClipboard()
	if err != nil {
		t.Fatal(err)
	}
	events, err := d.watch(ctx)
	if err != nil {
		t.Fatal(err)
	}
	time.Sleep(200 * time.Millisecond)
	for _, text := range []string{"space\nλ 👋\n", "-n $(false)\nsecond line", "परीक्षण"} {
		if err := d.write(ctx, []byte(text)); err != nil {
			t.Fatal(err)
		}
		for {
			select {
			case _, ok := <-events:
				if !ok {
					t.Fatal("watcher quit")
				}
				got, err := d.read(ctx)
				if err != nil {
					t.Fatal(err)
				}
				if bytes.Equal(got, []byte(text)) {
					goto next
				}
			case <-ctx.Done():
				t.Fatal("no matching clipboard event")
			}
		}
	next:
	}
}
