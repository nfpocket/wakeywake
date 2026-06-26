#!/bin/bash
#
# Build WakeyWake.app from the single Swift source file.
#
#   ./build.sh            # build the .app bundle
#   ./build.sh --run      # build, then launch it
#   ./build.sh --install  # build, then copy to /Applications
#
set -euo pipefail
cd "$(dirname "$0")"

APP="WakeyWake.app"
EXEC_DIR="$APP/Contents/MacOS"
RES_DIR="$APP/Contents/Resources"

echo "› Compiling…"
rm -rf "$APP"
mkdir -p "$EXEC_DIR" "$RES_DIR"

swiftc -O -parse-as-library WakeyWake.swift \
	-o "$EXEC_DIR/WakeyWake" \
	-framework Cocoa \
	-framework ServiceManagement

cp Info.plist "$APP/Contents/Info.plist"

# App icon — regenerate from the Swift source if it's missing.
if [ ! -f AppIcon.icns ]; then
	echo "› Generating app icon…"
	swift make_icon.swift AppIcon.iconset
	iconutil -c icns AppIcon.iconset -o AppIcon.icns
	rm -rf AppIcon.iconset
fi
cp AppIcon.icns "$RES_DIR/AppIcon.icns"

echo "› Signing (ad-hoc)…"
codesign --force --deep --sign - "$APP"

echo "✓ Built $APP"

case "${1:-}" in
	--run)
		echo "› Launching…"
		open "$APP"
		;;
	--install)
		echo "› Installing to /Applications…"
		rm -rf "/Applications/$APP"
		cp -R "$APP" /Applications/
		echo "✓ Installed. Launch it from Spotlight or /Applications."
		;;
esac
