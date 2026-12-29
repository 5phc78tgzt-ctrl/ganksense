#!/usr/bin/env bash
# Run after package.sh so the disk image and zip contain the same app.
set -euo pipefail
cd "$(dirname "$0")/.."
app=dist/ganksense.app
codesign --verify --deep --strict "$app"
lipo -verify_arch arm64 "$app/Contents/MacOS/ganksense"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/ganksense.app"
ln -s /Applications "$stage/Applications"
hdiutil create -ov -format UDZO -fs HFS+ -volname ganksense -srcfolder "$stage" dist/ganksense.dmg
hdiutil verify dist/ganksense.dmg
cd dist
shasum -a 256 ganksense.dmg > ganksense.dmg.sha256
shasum -a 256 -c ganksense.dmg.sha256 ganksense.zip.sha256
