#!/bin/zsh
# Builds Yarrow.app into ./build. Pass --install to copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Yarrow.app"
VERSION="${VERSION:-0.2.0}"

swift build -c release --arch arm64
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/MacBuddy "$APP/Contents/MacOS/MacBuddy"

if [[ ! -f build/AppIcon.icns || assets/yarrow-logo.png -nt build/AppIcon.icns || scripts/make-icon.swift -nt build/AppIcon.icns ]]; then
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp assets/yarrow-logo.png "$APP/Contents/Resources/yarrow-logo.png"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Yarrow</string>
  <key>CFBundleDisplayName</key><string>Yarrow</string>
  <key>CFBundleIdentifier</key><string>com.divyatmaj.macbuddy</string>
  <key>CFBundleExecutable</key><string>MacBuddy</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf "/Applications/Yarrow.app"
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/Yarrow.app"
fi
