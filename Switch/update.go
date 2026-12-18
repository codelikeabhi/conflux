package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"slices"
	"strconv"
	"strings"
	"time"
)

const (
	updateVersion  = "1.8.0"
	releaseRoot    = "https://github.com/codelikeabhi/conflux/releases"
	releaseAPI     = "https://api.github.com/repos/codelikeabhi/conflux/releases?per_page=100&page="
	maxUpdateSize  = 128 << 20
	maxReleaseList = 8 << 20
)

type updateAsset struct {
	Name, Digest, State string
	Size                int64
	URL                 string `json:"browser_download_url"`
}
type updateRelease struct {
	Tag               string `json:"tag_name"`
	URL               string `json:"html_url"`
	Draft, Prerelease *bool
	Assets            []updateAsset
}

func updateNumber(tag string) []uint32 {
	if !strings.HasPrefix(tag, "v") {
		return nil
	}
	parts := strings.Split(tag[1:], ".")
	if len(parts) != 3 {
		return nil
	}
	nums := make([]uint32, 3)
	for i, p := range parts {
		if len(p) > 6 {
			return nil
		}
		n, err := strconv.ParseUint(p, 10, 32)
		if err != nil || strconv.FormatUint(n, 10) != p {
			return nil
		}
		nums[i] = uint32(n)
	}
	return nums
}

// The release list never redirects. GitHub serves release files through signed CDN URLs.
func updateRedirect(req *http.Request, via []*http.Request) error {
	u := req.URL
	if len(via) == 1 && strings.HasPrefix(via[0].URL.String(), releaseRoot+"/download/") &&
		u.Scheme == "https" && u.User == nil && (u.Host == "release-assets.githubusercontent.com" || u.Host == "objects.githubusercontent.com") &&
		strings.HasPrefix(u.Path, "/github-production-release-asset/") {
		return nil
	}
	return errors.New("unexpected GitHub redirect")
}
func updateHTTP() *http.Client {
	return &http.Client{Timeout: 90 * time.Second, CheckRedirect: updateRedirect}
}

func updateGET(ctx context.Context, c *http.Client, url string, limit int64) (io.ReadCloser, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "Conflux/"+updateVersion)
	req.Header.Set("Accept-Encoding", "identity")
	resp, err := c.Do(req)
	if err != nil {
		return nil, errors.New("could not reach the official GitHub release. Check your connection and try again")
	}
	if resp.StatusCode != http.StatusOK || resp.ContentLength > limit {
		resp.Body.Close()
		return nil, fmt.Errorf("GitHub release request failed or exceeded the size limit (HTTP %d)", resp.StatusCode)
	}
	return resp.Body, nil
}
func newestUpdate(ctx context.Context, c *http.Client, preview bool) (updateRelease, error) {
	var best updateRelease
	current := updateNumber("v" + updateVersion)
	for page := 1; page <= 5; page++ {
		body, err := updateGET(ctx, c, releaseAPI+strconv.Itoa(page), maxReleaseList)
		if err != nil {
			return updateRelease{}, err
		}
		data, err := io.ReadAll(io.LimitReader(body, maxReleaseList+1))
		body.Close()
		var releases []updateRelease
		if err != nil || len(data) > maxReleaseList || json.Unmarshal(data, &releases) != nil || releases == nil || len(releases) > 100 {
			return updateRelease{}, errors.New("invalid GitHub release list")
		}
		for _, r := range releases {
			n := updateNumber(r.Tag)
			if r.Draft == nil || r.Prerelease == nil {
				return updateRelease{}, errors.New("unknown GitHub release channel")
			}
			if *r.Draft || (*r.Prerelease && !preview) || slices.Compare(n, current) <= 0 {
				continue
			}
			current, best = n, r
		}
		if len(releases) < 100 {
			if best.Tag != "" && best.URL != releaseRoot+"/tag/"+best.Tag {
				return updateRelease{}, errors.New("unexpected release URL")
			}
			return best, nil
		}
	}
	return updateRelease{}, errors.New("release list too large to verify")
}

func updateFormat() string {
	if runtime.GOOS == "windows" {
		return "zip"
	}
	path, err := os.Executable()
	if err != nil || runtime.GOOS != "linux" {
		return ""
	}
	if filepath.Dir(path) != "/usr/bin" && filepath.Dir(path) != "/bin" {
		return "tar"
	}
	ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
	defer cancel()
	for _, q := range []struct {
		format, tool string
		flags        []string
	}{
		{"deb", "/usr/bin/dpkg-query", []string{"-S"}},
		{"rpm", "/usr/bin/rpm", []string{"-qf", "--qf", "%{NAME}"}},
		{"arch", "/usr/bin/pacman", []string{"-Qqo"}},
	} {
		out, e := exec.CommandContext(ctx, q.tool, append(q.flags, path)...).Output()
		if e == nil && (strings.TrimSpace(string(out)) == "conflux-switch" || string(out) == "conflux-switch: "+path+"\n") {
			return q.format
		}
	}
	return ""
}

func updateFilename(tag, format, arch string) string {
	if updateNumber(tag) == nil || (arch != "amd64" && arch != "arm64") {
		return ""
	}
	portable, pkg := "x64", "x86_64"
	if arch == "arm64" {
		portable, pkg = "arm64", "aarch64"
	}
	v := tag[1:]
	switch format {
	case "zip":
		return "Conflux-" + v + "-windows-" + portable + ".zip"
	case "tar":
		return "Conflux-" + v + "-linux-" + portable + ".tar.gz"
	case "deb":
		return "conflux-switch_" + v + "-1_" + arch + ".deb"
	case "rpm":
		return "conflux-switch-" + v + "-1." + pkg + ".rpm"
	case "arch":
		return "conflux-switch-" + v + "-1-" + pkg + ".pkg.tar.zst"
	}
	return ""
}

func (r updateRelease) asset(format, arch string) (updateAsset, error) {
	name := updateFilename(r.Tag, format, arch)
	if name == "" {
		return updateAsset{}, errors.New("cannot identify this installation. Update through your package manager")
	}
	var match updateAsset
	for _, a := range r.Assets {
		if a.Name != name {
			continue
		}
		digest, err := hex.DecodeString(strings.TrimPrefix(a.Digest, "sha256:"))
		if match.Name != "" || r.URL != releaseRoot+"/tag/"+r.Tag || a.State != "uploaded" || a.URL != releaseRoot+"/download/"+r.Tag+"/"+name ||
			a.Size <= 0 || a.Size > maxUpdateSize || err != nil || len(digest) != sha256.Size || "sha256:"+hex.EncodeToString(digest) != a.Digest {
			return updateAsset{}, errors.New("could not verify the update metadata. Download refused")
		}
		match = a
	}
	if match.Name == "" {
		return updateAsset{}, fmt.Errorf("no matching release file for %s", name)
	}
	return match, nil
}

func updateDirectory() (string, error) {
	cache, err := os.UserCacheDir()
	if err != nil {
		return "", err
	}
	dir := filepath.Join(cache, "Conflux", "Updates")
	for _, d := range []string{filepath.Dir(dir), dir} {
		if err = os.MkdirAll(d, 0700); err != nil {
			return "", err
		}
		if st, e := os.Lstat(d); e != nil || !st.IsDir() {
			return "", errors.New("unsafe updates folder")
		}
	}
	return dir, nil
}

func (a updateAsset) verify(src io.Reader, dst io.Writer) error {
	h := sha256.New()
	n, err := io.Copy(io.MultiWriter(dst, h), io.LimitReader(src, a.Size+1))
	if err != nil {
		return err
	}
	if n != a.Size || "sha256:"+hex.EncodeToString(h.Sum(nil)) != a.Digest {
		return errors.New("update size or SHA-256 mismatch. Do not install this file")
	}
	return nil
}

// Derive the name locally. Link only a complete verified file, without replacing
// an existing download, symlink or unrelated file.
func (r updateRelease) stage(ctx context.Context, c *http.Client, format, arch string) (string, error) {
	a, err := r.asset(format, arch)
	if err != nil {
		return "", err
	}
	dir, err := updateDirectory()
	if err != nil {
		return "", err
	}
	target := filepath.Join(dir, a.Name)
	if st, e := os.Lstat(target); !errors.Is(e, os.ErrNotExist) {
		if e != nil {
			return "", e
		}
		if !st.Mode().IsRegular() {
			return "", errors.New("unsafe update file")
		}
		f, e := os.Open(target)
		if e != nil {
			return "", e
		}
		defer f.Close()
		if e = a.verify(f, io.Discard); e != nil {
			return "", e
		}
		return target, nil
	}
	body, err := updateGET(ctx, c, a.URL, a.Size)
	if err != nil {
		return "", err
	}
	defer body.Close()
	f, err := os.CreateTemp(dir, "pending-")
	if err != nil {
		return "", err
	}
	defer os.Remove(f.Name())
	err = a.verify(body, f)
	closeErr := f.Close()
	if err != nil {
		return "", err
	}
	if closeErr != nil {
		return "", closeErr
	}
	// Preserve Windows Internet-zone protections on the final ZIP. Its
	// alternate data stream belongs to the file and follows the hard link.
	if runtime.GOOS == "windows" {
		zone := "[ZoneTransfer]\r\nZoneId=3\r\nHostUrl=" + a.URL + "\r\n"
		if err = os.WriteFile(f.Name()+":Zone.Identifier", []byte(zone), 0600); err != nil {
			return "", errors.New("cannot mark this download as Internet content. Use a browser to download the official release")
		}
	}
	if err = os.Link(f.Name(), target); err != nil {
		return "", err
	}
	return target, nil
}
