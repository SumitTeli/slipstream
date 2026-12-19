#!/bin/sh
# Builds build/Slipstream.app
set -e
cd "$(dirname "$0")/.."
V=$(cat VERSION)
# Where this build looks for updates, and the key they must be signed with. Without either it never looks.
REPO=$(git remote get-url origin 2>/dev/null | sed -nE 's#^(https://([^@/]*@)?github\.com/|git@github\.com:)([A-Za-z0-9-]+/[A-Za-z0-9._-]+)$#\3#p' | sed 's/\.git$//')
KEY=$(cat scripts/update-key.pub 2>/dev/null || true)
swift build -c release --product Slipstream
A=build/Slipstream.app
rm -rf "$A"
mkdir -p "$A/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/Slipstream" "$A/Contents/MacOS/Slipstream"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.slipstream.app</string>
<key>CFBundleName</key><string>Slipstream</string>
<key>CFBundleExecutable</key><string>Slipstream</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$V</string>
<key>SLUpdateRepo</key><string>$REPO</string>
<key>SLUpdateKey</key><string>$KEY</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Slipstream listens when you talk to it. Speech is turned into text on this Mac.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Slipstream turns your speech into text on this Mac.</string>
</dict></plist>
P
if [ -n "$SIGN_ID" ]; then
  codesign --force --sign "$SIGN_ID" "$A"
elif [ -n "$RELEASE" ]; then
  # Published without a certificate: macOS asks for the permissions again after each update.
  codesign --force --sign - "$A"
else
  # Local builds have no certificate. Matching by name keeps your permissions across rebuilds,
  # but another local app could claim the same name. Never ship a build signed this way.
  codesign --force --sign - -r='designated => identifier "dev.slipstream.app"' "$A"
fi
echo "Built $A"
