#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
out="$(swift build -c release --show-bin-path)"
app=dist/Conflux.app
mkdir -p "$app/Contents/MacOS"
cp "$out/ConfluxMenu" "$app/Contents/MacOS/Conflux"
cp "$out/conflux" dist/conflux
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Conflux</string>
<key>CFBundleIdentifier</key><string>local.conflux.monitor</string>
<key>CFBundleName</key><string>Conflux</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.4.1</string>
<key>CFBundleVersion</key><string>7</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Connect to the paired Linux receiver when you start keyboard and mouse sharing.</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
