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
/usr/bin/osacompile -o "$app" installer/macos/ExtensionGuard.applescript
CGO_ENABLED=0 GOOS=darwin GOARCH=amd64 go build -o "$app/Contents/Resources/guard-mac" ./cmd/guard-mac
cp extension-ids.json "$app/Contents/Resources/"
/usr/bin/codesign --force --sign - "$app/Contents/Resources/guard-mac"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --deep --strict "$app"
/usr/bin/ditto -c -k --keepParent "$app" release/mac-intel/ExtensionGuard-Intel.zip
echo "Built release/mac-intel/ExtensionGuard-Intel.zip (locally signed, not notarized)"
