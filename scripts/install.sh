#!/bin/bash
# One-line installer for MacSweep
#   curl -fsSL https://raw.githubusercontent.com/niruvai/macsweep/main/scripts/install.sh | bash
set -euo pipefail
URL="https://github.com/niruvai/macsweep/releases/latest/download/MacSweep.zip"
TMP="$(mktemp -d)"
echo "⬇️  Downloading MacSweep…"
curl -fsSL "$URL" -o "$TMP/MacSweep.zip"
ditto -x -k "$TMP/MacSweep.zip" "$TMP"
pkill -x MacSweep 2>/dev/null || true
rm -rf "/Applications/MacSweep.app"
ditto "$TMP/MacSweep.app" "/Applications/MacSweep.app"
xattr -dr com.apple.quarantine "/Applications/MacSweep.app" 2>/dev/null || true
rm -rf "$TMP"
open "/Applications/MacSweep.app"
echo "✅ MacSweep installed — it will keep itself up to date."
