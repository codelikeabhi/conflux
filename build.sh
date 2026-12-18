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
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Conflux</string>
<key>CFBundleIdentifier</key><string>local.conflux.monitor</string>
<key>CFBundleName</key><string>Conflux</string>
<key>CFBundleIconFile</key><string>Conflux.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.6.0</string>
<key>CFBundleVersion</key><string>15</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Connect to the paired Linux receiver when you start keyboard and mouse sharing.</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
