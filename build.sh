#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
out="$(swift build -c release --show-bin-path)"
dest="${CONFLUX_OUTPUT:-dist}"
app="$dest/Conflux.app"
mkdir -p "$app/Contents/MacOS"
resources="$app/Contents/Resources"
icons=.build/Conflux.iconset
mkdir -p "$resources" "$icons"
for width in 16 32 128 256 512; do
    sips -Z "$width" Sources/ConfluxMenu/Assets/Conflux.png --out "$icons/icon_${width}x${width}.png" >/dev/null
    sips -Z "$((width*2))" Sources/ConfluxMenu/Assets/Conflux.png --out "$icons/icon_${width}x${width}@2x.png" >/dev/null
done
iconutil --convert icns "$icons" -o "$resources/Conflux.icns"
cp "$icons/icon_128x128.png" "$resources/Mark.png"
cp "$out/ConfluxMenu" "$app/Contents/MacOS/Conflux"
cp "$out/conflux" "$dest/conflux"
cp LICENSE "$resources/LICENSE"
cp Switch/compatibility.json Switch/slots.py "$resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Conflux</string>
<key>CFBundleIdentifier</key><string>local.conflux.monitor</string>
<key>CFBundleName</key><string>Conflux</string>
<key>CFBundleDisplayName</key><string>Conflux</string>
<key>CFBundleIconFile</key><string>Conflux.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.8.0</string>
<key>CFBundleVersion</key><string>23</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Conflux uses your local network to find nearby computers and share text, files or mouse input when you choose.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Conflux saves files you accept to Downloads.</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
# The Mac firewall identifies the process that opens the listener. Keep the
# installed app's display name and executable aligned, even on incremental builds.
for key in CFBundleName CFBundleDisplayName CFBundleExecutable; do
    if [[ "$(plutil -extract "$key" raw "$app/Contents/Info.plist")" != Conflux ]]; then
        echo "Unexpected Conflux app identity in $key." >&2
        exit 1
    fi
done
if [[ ! -x "$app/Contents/MacOS/Conflux" || -n "$(find "$app/Contents/MacOS" -mindepth 1 ! -name Conflux -print -quit)" ]]; then
    echo "Unexpected executable layout. Build Conflux into a clean output directory." >&2
    exit 1
fi
# SwiftPM compiles the intent types but doesn't install their discovery metadata.
find "$PWD/Sources/ConfluxMenu" -name '*.swift' > .build/MenuSources
find "$PWD/.build" -path '*/Release/ConfluxMenu*.build/*' -name '*.swiftconstvalues' > .build/MenuValues
xcrun appintentsmetadataprocessor --output "$resources" \
    --toolchain-dir "$(dirname "$(dirname "$(dirname "$(xcrun --find swiftc)")")")" \
    --module-name ConfluxMenu --sdk-root "$(xcrun --show-sdk-path)" \
    --xcode-version "$(xcodebuild -version | awk '/Build version/{print $3}')" \
    --platform-family macOS --deployment-target 13.0 --target-triple arm64-apple-macosx13.0 \
    --source-file-list .build/MenuSources --swift-const-vals-list .build/MenuValues --force
for intent in SwitchDisplayIntent CheckDisplayIntent; do
    grep -q "$intent" "$resources/Metadata.appintents/extract.actionsdata" || {
        echo "Missing $intent metadata. Build with Xcode and Swift Build." >&2
        exit 1
    }
done
# macOS can index ad hoc actions but decline runtime registration without a Team ID.
identity="${CONFLUX_SIGN_IDENTITY:--}"
codesign --force --sign "$identity" "$app"
codesign --verify --strict "$app"
