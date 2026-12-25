#!/bin/bash
# Builds ParsDiag.app for macOS (no Xcode required — Command Line Tools only),
# runs the core test suite, renders screenshots and packages a zip + dmg.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
BUILD="$ROOT/build"
APP="$BUILD/ParsDiag.app"
VERSION="1.0.0"
OUT_DIR="$(cd "$ROOT/.." && pwd)"

echo "==> [1/6] Running core protocol tests"
mkdir -p "$BUILD"
swiftc -O Sources/ParsDiagCore/*.swift Tests/main.swift -o "$BUILD/ParsDiagCoreTests"
"$BUILD/ParsDiagCoreTests"

echo "==> [2/6] Compiling ParsDiag (release)"
swiftc -O -whole-module-optimization -parse-as-library -target arm64-apple-macos13.0 \
    Sources/ParsDiagCore/*.swift Sources/ParsDiag/*.swift \
    -o "$BUILD/ParsDiag"

echo "==> [3/6] Assembling ParsDiag.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Fonts"
cp "$BUILD/ParsDiag" "$APP/Contents/MacOS/ParsDiag"
cp Sources/ParsDiag/Resources/codes_fa.properties "$APP/Contents/Resources/"
cp Sources/ParsDiag/Resources/vazirmatn_regular.ttf "$APP/Contents/Resources/Fonts/"
cp Sources/ParsDiag/Resources/vazirmatn_medium.ttf "$APP/Contents/Resources/Fonts/"
cp Sources/ParsDiag/Resources/vazirmatn_bold.ttf "$APP/Contents/Resources/Fonts/"

if [ ! -f "$BUILD/AppIcon.icns" ]; then
    rm -rf "$BUILD/AppIcon.iconset"
    swift Tools/make_icon.swift "$BUILD/AppIcon.iconset"
    iconutil -c icns "$BUILD/AppIcon.iconset" -o "$BUILD/AppIcon.icns"
fi
cp "$BUILD/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> [4/6] Ad-hoc code signing"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

echo "==> [5/6] Rendering screenshots"
if [ "${SKIP_SNAPSHOTS:-0}" != "1" ]; then
    UI_SOURCES=()
    for f in Sources/ParsDiag/*.swift; do
        [ "$f" = "Sources/ParsDiag/ParsDiagApp.swift" ] && continue
        UI_SOURCES+=("$f")
    done
    swiftc -Onone Sources/ParsDiagCore/*.swift "${UI_SOURCES[@]}" Tools/Snapshot/main.swift -o "$BUILD/Snapshot"
    PARSDIAG_SNAPSHOT=1 PARSDIAG_SNAPSHOT_DIR="$ROOT/screenshots" "$BUILD/Snapshot"
fi

echo "==> [6/6] Packaging zip + dmg"
ZIP="$OUT_DIR/ParsDiag-mac-$VERSION.zip"
DMG="$OUT_DIR/ParsDiag-mac-$VERSION.dmg"
rm -f "$ZIP" "$DMG"
ditto -c -k --keepParent "$APP" "$ZIP"

STAGE="$BUILD/dmg"
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "ParsDiag" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null

echo ""
echo "Build complete:"
echo "  App:  $APP"
echo "  Zip:  $ZIP ($(du -h "$ZIP" | cut -f1))"
echo "  DMG:  $DMG ($(du -h "$DMG" | cut -f1))"
