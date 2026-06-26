#!/bin/bash
#
# Build a distributable WakeyWake: a UNIVERSAL (arm64 + x86_64) .app, packaged
# as both a .zip and a .dmg under ./dist/.
#
# Signing:
#   • If a "Developer ID Application" certificate is installed, it is used with
#     the hardened runtime + a secure timestamp (ready for notarization).
#   • Otherwise the app is ad-hoc signed — it still runs, but recipients must
#     clear Gatekeeper once (see the printed note / README).
#
set -euo pipefail
cd "$(dirname "$0")"

APP="WakeyWake.app"
DIST="dist"
EXEC_DIR="$APP/Contents/MacOS"
RES_DIR="$APP/Contents/Resources"
MIN_OS="13.0"

echo "› Cleaning…"
rm -rf "$APP" "$DIST"
mkdir -p "$EXEC_DIR" "$RES_DIR" "$DIST"

echo "› Compiling universal binary (arm64 + x86_64)…"
swiftc -O -parse-as-library WakeyWake.swift \
	-target "arm64-apple-macosx$MIN_OS" \
	-framework Cocoa -framework ServiceManagement \
	-o "$DIST/.WakeyWake-arm64"
swiftc -O -parse-as-library WakeyWake.swift \
	-target "x86_64-apple-macosx$MIN_OS" \
	-framework Cocoa -framework ServiceManagement \
	-o "$DIST/.WakeyWake-x86_64"
lipo -create -output "$EXEC_DIR/WakeyWake" "$DIST/.WakeyWake-arm64" "$DIST/.WakeyWake-x86_64"
rm -f "$DIST/.WakeyWake-arm64" "$DIST/.WakeyWake-x86_64"
echo "  archs: $(lipo -archs "$EXEC_DIR/WakeyWake")"

cp Info.plist "$APP/Contents/Info.plist"

if [ ! -f AppIcon.icns ]; then
	echo "› Generating app icon…"
	swift make_icon.swift AppIcon.iconset
	iconutil -c icns AppIcon.iconset -o AppIcon.icns
	rm -rf AppIcon.iconset
fi
cp AppIcon.icns "$RES_DIR/AppIcon.icns"

DEVID=$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/{print $2; exit}' || true)
if [ -n "${DEVID:-}" ]; then
	echo "› Signing with Developer ID: $DEVID (hardened runtime, timestamped)"
	codesign --force --options runtime --timestamp --sign "$DEVID" "$APP"
	SIGNED="developer-id"
else
	echo "› No Developer ID cert found — ad-hoc signing."
	codesign --force --sign - "$APP"
	SIGNED="adhoc"
fi
codesign --verify --strict --verbose=1 "$APP"

echo "› Creating zip…"
ditto -c -k --keepParent "$APP" "$DIST/WakeyWake.zip"

echo "› Creating dmg…"
STAGE=$(mktemp -d)
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "WakeyWake" -srcfolder "$STAGE" -ov -format UDZO "$DIST/WakeyWake.dmg" >/dev/null
rm -rf "$STAGE"

echo
echo "✓ Built ($SIGNED-signed):"
echo "    $DIST/WakeyWake.zip"
echo "    $DIST/WakeyWake.dmg"
if [ "$SIGNED" = "adhoc" ]; then
	cat <<'NOTE'

⚠️  Ad-hoc signed. When someone downloads this, macOS will block it once.
    Tell recipients to either:
      • System Settings ▸ Privacy & Security ▸ "Open Anyway", or
      • run:  xattr -dr com.apple.quarantine /Applications/WakeyWake.app
NOTE
fi
