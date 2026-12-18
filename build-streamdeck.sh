#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
plugin=StreamDeck/io.github.codelikeabhi.conflux.sdPlugin
version=$(node -p "require('./$plugin/manifest.json').Version.split('.').slice(0,3).join('.')")
node --test StreamDeck/plugin.test.js
mkdir -p dist
output=$(mktemp -d dist/.streamdeck.XXXXXXXX)
trap 'rm -rf "$output"' EXIT
stage="$output/${plugin##*/}"
mkdir -p "$stage/images"
cp "$plugin"/{plugin.js,choices.js,inspector.html,inspector.js,manifest.json} LICENSE "$stage/"
cp "$plugin/images/"{action,key}{,@2x}.svg "$plugin/images/"plugin{,@2x}.png "$stage/images/"
if command -v streamdeck >/dev/null; then
    cli=(streamdeck)
else
    cli=(npx --yes @elgato/cli@1.10.7)
fi
# Elgato validates the manifest and the icon sizes before creating the installer.
"${cli[@]}" pack "$stage" --output "$output"
mv "$output"/*.streamDeckPlugin "dist/Conflux-$version.streamDeckPlugin"
echo "Built dist/Conflux-$version.streamDeckPlugin"
