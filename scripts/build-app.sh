#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --arch arm64 -Xswiftc -Osize
bin=$(swift build -c release --arch arm64 --show-bin-path)
app="dist/AW-Commander.app"
mkdir -p "$app/Contents/MacOS"
cp "$bin/Commander" "$app/Contents/MacOS/AW-Commander"
strip -x "$app/Contents/MacOS/AW-Commander"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AW-Commander</string>
<key>CFBundleIdentifier</key><string>de.aw.commander</string>
<key>CFBundleName</key><string>AW-Commander</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.0.1a</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSLocalNetworkUsageDescription</key><string>AW-Commander zeigt SMB-Server im lokalen Netzwerk und öffnet ausgewählte Freigaben.</string>
<key>NSBonjourServices</key><array><string>_smb._tcp</string></array>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
du -sh "$app"
