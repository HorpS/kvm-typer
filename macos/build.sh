#!/bin/bash
# Builds "KVM Typer.app" in this folder. Needs Xcode Command Line Tools (xcode-select --install).
# Usage: ./build.sh            build only
#        ./build.sh --install  build and copy to ~/Applications
set -euo pipefail
cd "$(dirname "$0")"
APP="KVM Typer.app"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> Drawing icon"
swift make_icon.swift "$TMP/icon.png"
mkdir "$TMP/AppIcon.iconset"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done

echo "==> Building app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
iconutil -c icns "$TMP/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
cp Info.plist "$APP/Contents/Info.plist"
swiftc -swift-version 5 -parse-as-library -O KVMTyper.swift -o "$APP/Contents/MacOS/KVMTyper"
codesign --force -s - "$APP"
echo "==> Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  osascript -e 'tell application id "local.kvmtyper" to quit' 2>/dev/null || true
  sleep 1
  mkdir -p ~/Applications
  rm -rf ~/Applications/"$APP"
  cp -R "$APP" ~/Applications/
  echo "==> Installed to ~/Applications/$APP"
fi
