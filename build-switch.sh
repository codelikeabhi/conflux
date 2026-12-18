#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export CGO_ENABLED=0 VERSION=1.8.0
case "${1:-}" in
    --packages) command -v nfpm >/dev/null || { echo "Install nFPM to build Linux packages." >&2; exit 1; } ;;
    "") ;;
    *) echo "Usage: $0 [--packages]" >&2; exit 1 ;;
esac
# Keep the build account out of portable archives on macOS and Linux.
if tar --version | grep -q bsdtar; then
    owner=(--uid 0 --gid 0 --uname root --gname root)
else
    owner=(--owner=0 --group=0 --numeric-owner)
fi
guides=(Setup.md Linked.md Transfers.md Diagnostics.md CompatibilityDatabase.md Updates.md Preview18.md)
for os in windows linux; do
    for arch in amd64 arm64; do
        label="$arch"
        if [[ "$arch" == amd64 ]]; then label=x64; fi
        file=conflux-switch
        if [[ "$os" == windows ]]; then file=conflux-switch.exe; fi
        dest="dist/portable/$os-$label"
        archive="Conflux-$VERSION-$os-$label"
        mkdir -p "$dest"
        (cd Switch; GOOS="$os" GOARCH="$arch" go build -trimpath -ldflags '-s -w' -o "../$dest/$file" .)
        files=("$file" "${guides[@]}" Notices.txt LICENSE)
        if [[ "$os" == windows ]]; then
            (cd Switch; GOOS="$os" GOARCH="$arch" go build -trimpath -ldflags '-s -w -H=windowsgui -X main.launcher=desktop' -o "../$dest/Conflux.exe" .)
            files+=(Conflux.exe)
        fi
        cp Packaging/Notices.txt LICENSE "$dest/"
        for guide in "${guides[@]}"; do
            cp "Docs/$guide" "$dest/"
        done
        # The source guide also serves the previous published release.
        sed "s/1\.7\.0/$VERSION/g" Docs/Setup.md > "$dest/Setup.md"
        (cd "$dest"; zip -qX - "${files[@]}" > "../../$archive.zip")
        if [[ "$os" == linux ]]; then
            COPYFILE_DISABLE=1 tar "${owner[@]}" -czf "dist/$archive.tar.gz" -C "$dest" "${files[@]}"
            if [[ "${1:-}" == --packages ]]; then
                # nFPM expands version and arch variables, but treats src as a literal path.
                sed "s|@BINARY@|$dest/$file|;s|@GUIDES@|$dest|" Packaging/nfpm.yaml > "dist/portable/nfpm-$arch.yaml"
                for format in deb rpm archlinux; do
                    GOARCH="$arch" nfpm package \
                        --config "dist/portable/nfpm-$arch.yaml" --packager "$format" --target dist/
                done
            fi
        fi
    done
done

if [[ "${1:-}" == --packages ]]; then
    cd dist
    hash=(sha256sum)
    if ! command -v sha256sum >/dev/null; then hash=(shasum -a 256); fi
    "${hash[@]}" Conflux-"$VERSION"-linux-*.{zip,tar.gz} \
        conflux-switch_"$VERSION"-1_*.deb conflux-switch-"$VERSION"-1.*.rpm \
        conflux-switch-"$VERSION"-1-*.pkg.tar.zst > "Conflux-$VERSION-linux-SHA256SUMS"
fi
