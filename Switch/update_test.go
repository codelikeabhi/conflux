package main

import (
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
)

type updateTransport func(*http.Request) *http.Response

func (f updateTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r), nil }
func updateResponse(data string) *http.Response {
	return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(data)), ContentLength: -1}
}

func TestUpdateVersionSelection(t *testing.T) {
	for _, s := range []string{"", "v.1.0", "v+1.1.0", "v2", "v2.0.0.1", "v2.0.0-beta", "2.0.0", "v2.0.0 ", "v02.0.0", "v4294967296.0.0"} {
		if updateNumber(s) != nil {
			t.Errorf("accepted %q", s)
		}
	}
	c := updateHTTP()
	c.Transport = updateTransport(func(req *http.Request) *http.Response {
		if req.URL.String() != releaseAPI+"1" {
			t.Fatal(req.URL)
		}
		return updateResponse(fmt.Sprintf(`[
   {"draft":false,"prerelease":false,"tag_name":"v1.7.0"},
   {"draft":false,"prerelease":false,"tag_name":"v1.10.0","html_url":"%s/tag/v1.10.0"},
   {"draft":false,"prerelease":false,"tag_name":"v1.9.0","html_url":"%s/tag/v1.9.0"},
   {"draft":false,"tag_name":"v2.0.0","prerelease":true,"html_url":"%s/tag/v2.0.0"},
   {"tag_name":"v3.0.0","draft":true,"prerelease":false},
   {"draft":false,"prerelease":false,"tag_name":"v5.0.0-extra"}
  ]`, releaseRoot, releaseRoot, releaseRoot))
	})
	for preview, want := range map[bool]string{false: "v1.10.0", true: "v2.0.0"} {
		got, err := newestUpdate(context.Background(), c, preview)
		if err != nil || got.Tag != want {
			t.Fatal(preview, got, err)
		}
	}
	for _, body := range []string{"null", "bad", `[{"draft":false,"prerelease":false,"tag_name":"v2.0.0","html_url":"https://example.org"}]`, strings.Repeat(" ", maxReleaseList) + "[]"} {
		c.Transport = updateTransport(func(*http.Request) *http.Response { return updateResponse(body) })
		if _, err := newestUpdate(context.Background(), c, false); err == nil {
			t.Fatal("allowed invalid release metadata")
		}
	}
}

func TestUpdateRedirects(t *testing.T) {
	request := func(url string) *http.Request {
		r, e := http.NewRequest("GET", url, nil)
		if e != nil {
			t.Fatal(e)
		}
		return r
	}
	via := []*http.Request{request(releaseRoot + "/download/v2.0.0/example.zip")}
	good := "https://release-assets.githubusercontent.com/github-production-release-asset/123/abc?token=sample"
	if updateRedirect(request(good), via) != nil || updateRedirect(request(good), []*http.Request{request(releaseAPI + "1")}) == nil {
		t.Fatal("redirect scope")
	}
	for _, u := range []string{"https://example.org/", strings.Replace(good, "https", "http", 1), strings.Replace(good, ".com/", ".com.attacker.org/", 1), strings.Replace(good, "//", "//foo@", 1), strings.Replace(good, "github-production", "other", 1)} {
		if updateRedirect(request(u), via) == nil {
			t.Fatal(u)
		}
	}
}

func TestUpdateNames(t *testing.T) {
	for _, tc := range []struct{ format, arch, name string }{
		{"zip", "amd64", "Conflux-2.0.0-windows-x64.zip"},
		{"zip", "arm64", "Conflux-2.0.0-windows-arm64.zip"},
		{"tar", "arm64", "Conflux-2.0.0-linux-arm64.tar.gz"},
		{"deb", "amd64", "conflux-switch_2.0.0-1_amd64.deb"},
		{"rpm", "amd64", "conflux-switch-2.0.0-1.x86_64.rpm"},
		{"arch", "arm64", "conflux-switch-2.0.0-1-aarch64.pkg.tar.zst"},
		{"unknown", "arm64", ""}, {"zip", "riscv", ""},
	} {
		if got := updateFilename("v2.0.0", tc.format, tc.arch); got != tc.name {
			t.Fatal(tc, got)
		}
	}
}

func TestUpdateStaging(t *testing.T) {
	localDesktop(t)
	for _, key := range []string{"LocalAppData", "XDG_CACHE_HOME"} {
		t.Setenv(key, t.TempDir())
	}
	name := "Conflux-2.0.0-windows-x64.zip"
	a := updateAsset{Name: name, URL: releaseRoot + "/download/v2.0.0/" + name, Digest: fmt.Sprintf("sha256:%x", sha256.Sum256([]byte("abc"))), State: "uploaded", Size: 3}
	release := updateRelease{Tag: "v2.0.0", URL: releaseRoot + "/tag/v2.0.0", Assets: []updateAsset{a}}
	for _, change := range []func(*updateAsset){
		func(b *updateAsset) { b.URL += "?foo" }, func(b *updateAsset) { b.Name = "../" + name },
		func(b *updateAsset) { b.Digest = "" }, func(b *updateAsset) { b.Digest = b.Digest[7:] },
		func(b *updateAsset) { b.Size = maxUpdateSize + 1 }, func(b *updateAsset) { b.Size = 0 }, func(b *updateAsset) { b.State = "pending" },
	} {
		b := a
		change(&b)
		release.Assets = []updateAsset{b}
		if _, err := release.asset("zip", "amd64"); err == nil {
			t.Fatal("accepted invalid asset", b)
		}
	}
	release.Assets = []updateAsset{a, a}
	if _, err := release.asset("zip", "amd64"); err == nil {
		t.Fatal("ambiguous")
	}
	release.Assets = []updateAsset{a}
	c := updateHTTP()
	calls := 0
	data := ""
	c.Transport = updateTransport(func(req *http.Request) *http.Response {
		calls++
		if req.URL.String() != a.URL {
			t.Fatal(req.URL)
		}
		return updateResponse(data)
	})
	stage := func() (string, error) { return release.stage(context.Background(), c, "zip", "amd64") }
	dir, err := updateDirectory()
	if err != nil {
		t.Fatal(err)
	}
	for _, bad := range []string{"ab", "abd", "abcd"} {
		data = bad
		if _, e := stage(); e == nil {
			t.Fatal("accepted", bad)
		}
		if entries, e := os.ReadDir(dir); e != nil || len(entries) != 0 {
			t.Fatal(entries, e)
		}
	}
	data = "abc"
	path, err := stage()
	if err != nil || path != filepath.Join(dir, name) {
		t.Fatal(path, err)
	}
	if runtime.GOOS == "windows" {
		if zone, e := os.ReadFile(path + ":Zone.Identifier"); e != nil || !strings.Contains(string(zone), "ZoneId=3") {
			t.Fatal("missing Internet zone marker", e)
		}
	}
	if path2, e := stage(); e != nil || path2 != path || calls != 4 {
		t.Fatal(path2, e, calls)
	}
	if err = os.WriteFile(path, []byte("bad"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, e := stage(); e == nil {
		t.Fatal("trusted stale download")
	}
	if got, e := os.ReadFile(path); e != nil || string(got) != "bad" {
		t.Fatal("overwrote existing download")
	}
}

func TestUpdateOptInAndCadence(t *testing.T) {
	localDesktop(t)
	start := time.Now()
	calls := 0
	ctx := context.Background()
	check := func(_ context.Context, s *updateSettings, download bool) (string, error) {
		calls++
		if !download || s.Channel != "preview" {
			t.Fatal(s)
		}
		if calls == 1 {
			return "", errors.New("offline")
		}
		s.Available = "v2.0.0"
		return "", nil
	}
	if e := automaticUpdate(ctx, start, check); e != nil || calls != 0 {
		t.Fatal(calls, e)
	}
	if _, e := runUpdate([]string{"auto", "yes"}); e == nil {
		t.Fatal("invalid mode")
	}
	ui := &scriptedPanel{t, []string{"Software Updates", "Automatic Updates", "cancel"}}
	if e := deskTools(&fake{}, Profile{}, ui); !errors.Is(e, canceled) {
		t.Fatal(e)
	}
	cfg, _ := configPath()
	if _, e := os.Stat(filepath.Dir(cfg)); !os.IsNotExist(e) {
		t.Fatal("default or canceled action persisted")
	}
	ui.steps = []string{"Automatic Updates", "Check and Download", "Software Updates"}
	if e := updateUI(ui); e != nil {
		t.Fatal(e)
	}
	if _, e := runUpdate([]string{"channel", "preview"}); e != nil {
		t.Fatal(e)
	}
	if e := automaticUpdate(ctx, start, check); e == nil || calls != 1 {
		t.Fatal(e, calls)
	}
	for _, hours := range []int{1, 23, 24, 25} {
		if e := automaticUpdate(ctx, start.Add(time.Duration(hours)*time.Hour), check); e != nil {
			t.Fatal(e)
		}
		if (hours < 24 && calls != 1) || (hours >= 24 && calls != 2) {
			t.Fatal(hours, calls)
		}
	}
	if got, e := runUpdate([]string{"status"}); e != nil || !strings.Contains(got, "v2.0.0 available") {
		t.Fatal(got, e)
	}
	if _, e := runUpdate([]string{"auto", "off"}); e != nil {
		t.Fatal(e)
	}
	if e := automaticUpdate(ctx, start.Add(72*time.Hour), check); e != nil || calls != 2 {
		t.Fatal(calls, e)
	}
	if e := os.WriteFile(filepath.Join(filepath.Dir(cfg), "updates.json"), []byte("bad"), 0600); e != nil {
		t.Fatal(e)
	}
	if e := automaticUpdate(ctx, start.Add(72*time.Hour), check); e == nil || calls != 2 {
		t.Fatal(calls, e)
	}
}
