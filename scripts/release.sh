#!/bin/bash
# Makes the files of one release in build/release: the app as a zip, its signed description, and prints how to publish them.
# Usage: raise the number in VERSION, then scripts/release.sh. With SIGN_ID and TEAM_ID the app is signed with that Developer ID.
set -euo pipefail
cd "$(dirname "$0")/.."
K=${SLIPSTREAM_UPDATE_KEY:-$HOME/.slipstream/update-key}
[ -f "$K" ] || { echo "No update key at $K. Make one with: Slipstream update-key $K > scripts/update-key.pub"; exit 1; }
V=$(cat VERSION); OUT=build/release; A=build/Slipstream.app
[ -z "${SIGN_ID:-}" ] || [ -n "${TEAM_ID:-}" ] || { echo "SIGN_ID needs TEAM_ID too"; exit 1; }
RELEASE=1 ./scripts/app.sh
codesign --verify --strict --deep "$A"
rm -rf "$OUT"; mkdir -p "$OUT"
Z=$OUT/Slipstream-$V.zip
ditto -c -k --keepParent "$A" "$Z"
python3 - "$V" "$Z" "${TEAM_ID:-}" > "$OUT/slipstream-update.json" <<'P'
import datetime, hashlib, json, os, sys
v, z, team = sys.argv[1:]
print(json.dumps({"schema": 1, "version": v, "tag": "v" + v, "published": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "assets": {"macos-arm64": {"name": os.path.basename(z), "sha256": hashlib.sha256(open(z, "rb").read()).hexdigest(), "size": os.path.getsize(z), "team_id": team or None}}}))
P
PUB=$("$A/Contents/MacOS/Slipstream" update-sign "$K" "$OUT/slipstream-update.json")
[ "$PUB" = "$(cat scripts/update-key.pub)" ] || { echo "The private key does not belong to scripts/update-key.pub. Installed copies would refuse this release."; exit 1; }
(cd "$OUT" && shasum -a 256 "$(basename "$Z")" > SHA256SUMS)
ls -l "$OUT"
echo "Publish with: gh release create v$V $OUT/* --title \"Slipstream $V\" --generate-notes"
