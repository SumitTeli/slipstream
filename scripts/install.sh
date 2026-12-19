#!/bin/bash
# Installs the newest Slipstream into /Applications:
#   curl -fsSL https://raw.githubusercontent.com/SumitTeli/slipstream/main/scripts/install.sh | bash
# It checks the download against the release's checksum before removing the macOS download flag,
# so the app opens without the "cannot be checked" warning. Read it first if you like: it is short.
set -euo pipefail
REPO=${SLIPSTREAM_REPO:-SumitTeli/slipstream}
BASE="https://github.com/$REPO/releases/latest/download"
[ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ] || { echo "Slipstream needs a Mac with Apple silicon."; exit 1; }
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || { echo "Slipstream needs macOS 26 or newer."; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
echo "Looking up the newest release..."
curl -fsSL "$BASE/SHA256SUMS" -o "$T/SHA256SUMS"
Z=$(awk 'NR==1 {print $2}' "$T/SHA256SUMS")
case "$Z" in Slipstream-*.zip) ;; *) echo "Unexpected release file: $Z"; exit 1;; esac
echo "Downloading $Z..."
curl -fL --progress-bar "$BASE/$Z" -o "$T/$Z"
(cd "$T" && shasum -a 256 -c SHA256SUMS) >/dev/null || { echo "The download does not match its checksum. Nothing was installed."; exit 1; }
ditto -x -k "$T/$Z" "$T/app"
[ -d "$T/app/Slipstream.app" ] || { echo "The download has no Slipstream.app in it."; exit 1; }
pkill -x Slipstream 2>/dev/null && sleep 1 || true
rm -rf /Applications/Slipstream.app
ditto "$T/app/Slipstream.app" /Applications/Slipstream.app
xattr -dr com.apple.quarantine /Applications/Slipstream.app 2>/dev/null || true
echo "Installed. Opening Slipstream..."
open /Applications/Slipstream.app
