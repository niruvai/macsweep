#!/bin/bash
# Build MacSweep.app
# Usage: ./scripts/build.sh [version] [--install]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
INSTALL=false
for a in "$@"; do [ "$a" = "--install" ] && INSTALL=true; done
[ "$VERSION" = "--install" ] && VERSION=""

if ! command -v swiftc >/dev/null 2>&1; then
  echo "Swift is missing. Run: xcode-select --install  — then run this again."
  exit 1
fi

APP="MacSweep.app"
OUT="build/$APP"
rm -rf build dist && mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources" dist

echo "⏳ Compiling…"
BINS=()
for arch in arm64 x86_64; do
  if swiftc -O -parse-as-library -target "$arch-apple-macos13.0" Sources/*.swift -o "build/MacSweep-$arch" 2> "build/err-$arch.log"; then
    BINS+=("build/MacSweep-$arch")
  else
    echo "⚠️  $arch build failed:"; cat "build/err-$arch.log"
  fi
done
[ ${#BINS[@]} -gt 0 ] || { echo "❌ Build failed"; exit 1; }
lipo -create "${BINS[@]}" -output "$OUT/Contents/MacOS/MacSweep"

cp Info.plist "$OUT/Contents/Info.plist"
iconutil -c icns Icon/AppIcon.iconset -o "$OUT/Contents/Resources/AppIcon.icns"
if [ -n "$VERSION" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$OUT/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$OUT/Contents/Info.plist"
fi

# Local installs use your own signing certificate if you have one (keeps permissions across rebuilds).
CERT="${SIGN_IDENTITY:-${SIGN_CERT:-}}"
if $INSTALL && [ -z "$CERT" ]; then
  CERT=$(security find-identity -v -p codesigning 2>/dev/null | grep '"' | head -1 | sed -E 's/.*"(.*)".*/\1/' || true)
fi
if [ -n "$CERT" ]; then
  echo "🔏 Signing with: $CERT"
  codesign --force --deep -s "$CERT" "$OUT"
else
  codesign --force --deep -s - "$OUT"
fi

ditto -c -k --keepParent "$OUT" dist/MacSweep.zip
echo "✅ Built $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$OUT/Contents/Info.plist") → dist/MacSweep.zip"

if $INSTALL; then
  pkill -x MacSweep 2>/dev/null || true
  sleep 1
  rm -rf "/Applications/$APP"
  ditto "$OUT" "/Applications/$APP"
  open "/Applications/$APP"
  echo "✅ Installed to /Applications"
fi
