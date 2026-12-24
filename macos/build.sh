#!/bin/bash
# Builds "KVM Typer.app" in this folder. Needs Xcode Command Line Tools (xcode-select --install).
# Usage: ./build.sh            build only
#        ./build.sh --install  build and copy to ~/Applications
#        ./build.sh --zip      build and pack KVM-Typer-macOS.zip for a release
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
# Universal binary: runs on Apple Silicon and Intel Macs.
for arch in arm64 x86_64; do
  swiftc -swift-version 5 -parse-as-library -O -target "$arch-apple-macos26.0" KVMTyper.swift SpecialKeys.swift Layouts.swift Snippets.swift Screen.swift LineCheck.swift -o "$TMP/KVMTyper-$arch"
done
lipo -create "$TMP/KVMTyper-arm64" "$TMP/KVMTyper-x86_64" -output "$APP/Contents/MacOS/KVMTyper"
# Sign with the project's certificate if this Mac has it (see setup_signing.sh), so macOS keeps the
# Accessibility permission between versions. Otherwise sign without one; the app works the same.
SIGN_AS="-"
if security find-certificate -c "KVM Typer Signing" >/dev/null 2>&1; then SIGN_AS="KVM Typer Signing"; fi
codesign --force --timestamp=none -s "$SIGN_AS" "$APP"
echo "==> Signed as: $SIGN_AS"
echo "==> Built $APP"

if [[ "${1:-}" == "--zip" ]]; then
  rm -f KVM-Typer-macOS.zip
  ditto -c -k --keepParent "$APP" KVM-Typer-macOS.zip
  echo "==> Packed KVM-Typer-macOS.zip"
fi

if [[ "${1:-}" == "--install" ]]; then
  osascript -e 'tell application id "local.kvmtyper" to quit' 2>/dev/null || true
  sleep 1
  mkdir -p ~/Applications
  rm -rf ~/Applications/"$APP"
  cp -R "$APP" ~/Applications/
  echo "==> Installed to ~/Applications/$APP"
fi
