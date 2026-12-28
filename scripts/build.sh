#!/bin/bash
# Build Doppel.app from source into .build/, or with --install into ~/Applications.
# Needs only Apple's command line tools (xcode-select --install). No Xcode project, no packages.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
build="$root/.build"
app="$build/Doppel.app"
version="$(sed -n 's/^let version = "\(.*\)"/\1/p' "$root/Sources/Doppel/App.swift")"

mkdir -p "$build"
echo "Compiling Doppel $version…"
swiftc -O -parse-as-library -target "$(uname -m)-apple-macos14.0" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement \
  "$root"/Sources/Doppel/*.swift -o "$build/Doppel"

# App icon, drawn by the binary itself.
iconset="$build/AppIcon.iconset"
rm -rf "$iconset"; mkdir -p "$iconset"
for b in 16 32 128 256 512; do
  "$build/Doppel" --render-icon "$iconset/icon_${b}x${b}.png" "$b"
  "$build/Doppel" --render-icon "$iconset/icon_${b}x${b}@2x.png" "$((b * 2))"
done
iconutil -c icns "$iconset" -o "$build/AppIcon.icns"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$build/Doppel" "$app/Contents/MacOS/Doppel"
cp "$build/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>app.doppel.Doppel</string>
  <key>CFBundleName</key><string>Doppel</string>
  <key>CFBundleExecutable</key><string>Doppel</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict></plist>
PLIST

# Sign with the local identity when setup made one: a stable signature keeps the Accessibility
# permission across rebuilds. Otherwise sign ad hoc.
# DOPPEL_SIGN_IDENTITY, or the identity named under "copies" in the config, can stand in for it.
name="${DOPPEL_SIGN_IDENTITY:-Doppel Local Signing}"
identity="$(security find-identity -p codesigning 2>/dev/null | awk -v n="\"$name\"" 'index($0, n) {print $2; exit}')"
if [ -z "$identity" ] && [ -f "$HOME/.config/doppel/config.json" ]; then
  name="$(/usr/bin/plutil -extract copies.identity raw -o - "$HOME/.config/doppel/config.json" 2>/dev/null || true)"
  [ -n "$name" ] && identity="$(security find-identity -p codesigning 2>/dev/null | awk -v n="\"$name\"" 'index($0, n) {print $2; exit}')"
fi
codesign --force --sign "${identity:--}" "$app" >/dev/null
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
  dest="$HOME/Applications/Doppel.app"
  mkdir -p "$HOME/Applications"
  pkill -x Doppel 2>/dev/null && sleep 0.5 || true
  rm -rf "$dest"
  cp -R "$app" "$dest"
  echo "Installed $dest"
fi
