#!/bin/bash
# Builds KoiPond.app in this folder.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
bin="$(swift build -c release --show-bin-path)/KoiPond"
app=KoiPond.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/KoiPond"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.koipond</string>
<key>CFBundleName</key><string>Koi Pond</string>
<key>CFBundleExecutable</key><string>KoiPond</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSAudioCaptureUsageDescription</key><string>So the koi can dance to the beat. Sound is never recorded or sent anywhere.</string>
</dict></plist>
P
# A steady signature lets macOS remember the sound permission between builds.
id="$(security find-identity -v -p codesigning | awk 'NR==1 && $2 ~ /^[0-9A-F]{40}$/ {print $2}')"
codesign --force --sign "${id:--}" "$app"
echo "Built $PWD/$app"
