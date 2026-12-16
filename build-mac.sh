#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -s)" == Darwin ]] || { echo "Build on macOS"; exit 1; }
command -v go >/dev/null || { echo "Install Go first"; exit 1; }
go test ./cmd/guard-mac
mkdir -p release/mac-intel
tmp="$(mktemp -d "$PWD/release/mac-intel/build.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
app="$tmp/Extension Guard.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -target x86_64-apple-macosx12.0 installer/macos/main.swift installer/macos/Controls.swift -o "$app/Contents/MacOS/ExtensionGuard"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>LSUIElement</key><true/>
<key>CFBundleIdentifier</key><string>com.extensionguard.local.app</string>
<key>CFBundleExecutable</key><string>ExtensionGuard</string>
<key>CFBundleName</key><string>Extension Guard</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>12.0</string>
</dict></plist>
PLIST
CGO_ENABLED=0 GOOS=darwin GOARCH=amd64 go build -o "$app/Contents/Resources/guard-mac" ./cmd/guard-mac
cp extension-ids.default.json "$app/Contents/Resources/extension-ids.json"
/usr/bin/codesign --force --sign - "$app/Contents/Resources/guard-mac"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --deep --strict "$app"
/usr/bin/ditto -c -k --keepParent "$app" release/mac-intel/ExtensionGuard-Intel.zip
echo "Built release/mac-intel/ExtensionGuard-Intel.zip (locally signed, not notarized)"
