#!/bin/bash
# Builds MacSweep.app and installs it into /Applications.
set -e
cd "$(dirname "$0")"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "Swift is missing. Run: xcode-select --install  — then run this script again."
  exit 1
fi

APP="build/MacSweep.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "▶ Compiling…"
swiftc -O -parse-as-library -target arm64-apple-macos13.0 Sources/*.swift \
  -o "$APP/Contents/MacOS/MacSweep"

cp Info.plist "$APP/Contents/Info.plist"
iconutil -c icns Icon/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

# Sign with your own self-made certificate if you have one (keeps permissions across updates),
# otherwise sign ad-hoc. Set SIGN_CERT="Your Cert Name" to choose one.
CERT="${SIGN_CERT:-}"
if [ -z "$CERT" ]; then
  CERT=$(security find-identity -v -p codesigning 2>/dev/null | grep '"' | head -1 | sed -E 's/.*"(.*)".*/\1/')
fi
if [ -n "$CERT" ]; then
  echo "▶ Signing with: $CERT"
  codesign --force --deep -s "$CERT" "$APP"
else
  echo "▶ Signing ad-hoc"
  codesign --force --deep -s - "$APP"
fi

echo "▶ Installing to /Applications…"
pkill -x MacSweep 2>/dev/null || true
rm -rf /Applications/MacSweep.app
cp -R "$APP" /Applications/
open /Applications/MacSweep.app
echo "✅ Done! MacSweep is in your Applications folder."
