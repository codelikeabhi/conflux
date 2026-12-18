#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/Switch"
export CGO_ENABLED=0
for os in windows linux; do
    for arch in amd64 arm64; do
        label="$arch"
        if [[ "$arch" == amd64 ]]; then label=x64; fi
        file=conflux-switch
        if [[ "$os" == windows ]]; then file=conflux-switch.exe; fi
        dest="../dist/portable/$os-$label"
        mkdir -p "$dest"
        GOOS="$os" GOARCH="$arch" go build -trimpath -ldflags '-s -w' -o "$dest/$file" .
        cp ../Docs/Setup.md "$dest/Setup.md"
        (cd "$dest"; zip -qX "../../Conflux-1.5.0-$os-$label.zip" "$file" Setup.md)
    done
done
