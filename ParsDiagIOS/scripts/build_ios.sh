#!/usr/bin/env bash
# Build the ParsDiag iOS app as an UNSIGNED IPA (iphoneos, Release).
# Output: build/ParsDiag-ios-1.0.0-unsigned.ipa (Payload/ParsDiag.app).
# Requires Xcode with the iOS SDK. On a Mac without Xcode it falls back to
# running the shared core tests and snapshot rendering, then exits non-zero.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

PROJECT="$ROOT_DIR/ParsDiag.xcodeproj"
SCHEME="ParsDiag"
APP_NAME="ParsDiag"
VERSION="1.0.0"
BUILD_DIR="$ROOT_DIR/build"
DERIVED="$BUILD_DIR/DerivedData"
STAGE="$BUILD_DIR/ipa"
IPA_NAME="ParsDiag-ios-${VERSION}-unsigned.ipa"
IPA_PATH="$BUILD_DIR/$IPA_NAME"

# Allow Xcode installed in the user's Applications folder without sudo / xcode-select.
if ! xcodebuild -version >/dev/null 2>&1; then
  for candidate in "/Applications/Xcode.app/Contents/Developer" "$HOME/Applications/Xcode.app/Contents/Developer"; do
    if [[ -x "$candidate/usr/bin/xcodebuild" ]]; then
      export DEVELOPER_DIR="$candidate"
      break
    fi
  done
fi

has_ios_toolchain() {
  command -v xcodebuild >/dev/null 2>&1 || return 1
  xcodebuild -version >/dev/null 2>&1 || return 1
  xcodebuild -showsdks 2>/dev/null | grep -q "iphoneos" || return 1
  return 0
}

run_mac_checks() {
  if [[ "$(uname -s)" == "Darwin" ]] && command -v swiftc >/dev/null 2>&1; then
    echo "▶ Mac-side check 1/2: compiling and running the shared core tests…"
    bash "$SCRIPT_DIR/run_core_tests.sh" || echo "⚠️  Core tests failed (fallback mode)."
    echo "▶ Mac-side check 2/2: rendering iPhone-sized snapshots…"
    bash "$SCRIPT_DIR/make_snapshots.sh" || echo "⚠️  Snapshot rendering failed (fallback mode)."
  fi
}

if ! has_ios_toolchain; then
  echo ""
  echo "❌ Xcode with the iOS SDK (iphoneos) was not found on this machine."
  echo "   Building the real ParsDiag iOS app requires Xcode 15+ (or Xcode 14.3+)."
  echo "   Install Xcode from the App Store, then run:"
  echo "     sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
  echo "   open Xcode once to accept the license, and re-run this script."
  echo ""
  if [[ "${SKIP_MAC_CHECKS:-0}" != "1" ]]; then
    echo "ℹ️  Falling back to Mac-side verification (no iOS app or IPA is produced):"
    run_mac_checks
  fi
  echo ""
  echo "ℹ️  For a real unsigned IPA, use GitHub Actions (workflow 'iOS Unsigned IPA')"
  echo "    or a Mac with Xcode. See README.md."
  exit 1
fi

if [[ ! -d "$PROJECT" ]]; then
  echo "▶ ParsDiag.xcodeproj is missing; generating it with XcodeGen…"
  if command -v xcodegen >/dev/null 2>&1; then
    xcodegen generate --spec "$ROOT_DIR/project.yml"
  elif [[ -x "$ROOT_DIR/Tools/xcodegen/xcodegen/bin/xcodegen" ]]; then
    "$ROOT_DIR/Tools/xcodegen/xcodegen/bin/xcodegen" generate --spec "$ROOT_DIR/project.yml"
  else
    echo "❌ ParsDiag.xcodeproj is missing and XcodeGen is not available."
    echo "   Install XcodeGen (brew install xcodegen) and run: xcodegen generate"
    exit 1
  fi
fi

echo "▶ Building $SCHEME (Release, iphoneos, unsigned)…"
rm -rf "$STAGE"
mkdir -p "$STAGE"
SCHEME_LOG="$BUILD_DIR/xcodebuild-scheme.log"
set +e
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  clean build > "$SCHEME_LOG" 2>&1
BUILD_STATUS=$?
set -e
APP_PATH="$DERIVED/Build/Products/Release-iphoneos/${APP_NAME}.app"

if [[ $BUILD_STATUS -ne 0 ]]; then
  echo "⚠️  Scheme build failed (log: $SCHEME_LOG):"
  tail -n 20 "$SCHEME_LOG" || true
  # Xcode 15+ can build for iphoneos without any simulator runtime installed, but
  # actool refuses to compile Assets.xcassets unless the matching simulator runtime
  # is present ("Failed to locate any simulator runtime matching options"). In that
  # case build the target directly and supply legacy PNG app icons + Info.plist keys.
  if grep -qE "simulator runtime matching options|is not installed\. To use with Xcode" "$SCHEME_LOG"; then
    echo "▶ No simulator runtime found for actool; using direct iphoneos target build with PNG app icons…"
    TARGET_OUT="$BUILD_DIR/target-build"
    TARGET_OBJ="$BUILD_DIR/target-obj"
    TARGET_SYM="$BUILD_DIR/target-sym"
    rm -rf "$TARGET_OUT" "$TARGET_OBJ" "$TARGET_SYM"
    xcodebuild \
      -project "$PROJECT" \
      -target "$SCHEME" \
      -configuration Release \
      -sdk iphoneos \
      -arch arm64 \
      OBJROOT="$TARGET_OBJ/" \
      SYMROOT="$TARGET_SYM/" \
      CONFIGURATION_BUILD_DIR="$TARGET_OUT" \
      CODE_SIGNING_ALLOWED=NO \
      CODE_SIGNING_REQUIRED=NO \
      CODE_SIGN_IDENTITY="" \
      DEVELOPMENT_TEAM="" \
      EXCLUDED_SOURCE_FILE_NAMES="Assets.xcassets" \
      build
    APP_PATH="$TARGET_OUT/${APP_NAME}.app"

    ICON_SRC="$ROOT_DIR/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
    if [[ -f "$ICON_SRC" && -d "$APP_PATH" ]]; then
      echo "▶ Generating PNG app icons and Info.plist icon keys for the fallback bundle…"
      sips -z 60 60 "$ICON_SRC" --out "$APP_PATH/AppIcon60x60.png" >/dev/null
      sips -z 120 120 "$ICON_SRC" --out "$APP_PATH/AppIcon60x60@2x.png" >/dev/null
      sips -z 180 180 "$ICON_SRC" --out "$APP_PATH/AppIcon60x60@3x.png" >/dev/null
      PLIST="$APP_PATH/Info.plist"
      /usr/libexec/PlistBuddy -c "Add :CFBundleIcons dict" "$PLIST" 2>/dev/null || true
      /usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon dict" "$PLIST" 2>/dev/null || true
      /usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles array" "$PLIST" 2>/dev/null || true
      /usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles:0 string AppIcon60x60" "$PLIST" 2>/dev/null || true
      # No Assets.car in the fallback bundle: use the legacy CFBundleIconFiles path only.
      /usr/libexec/PlistBuddy -c "Delete :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName" "$PLIST" 2>/dev/null || true
      # No compiled Assets.car in the fallback bundle, so drop the named launch color.
      /usr/libexec/PlistBuddy -c "Delete :UILaunchScreen:UIColorName" "$PLIST" 2>/dev/null || true
    fi
  else
    exit $BUILD_STATUS
  fi
fi

if [[ ! -d "$APP_PATH" ]]; then
  echo "❌ Build finished but ${APP_NAME}.app was not found at $APP_PATH"
  exit 1
fi

echo "▶ Packaging Payload/${APP_NAME}.app → $IPA_PATH"
rm -rf "$STAGE/Payload"
mkdir -p "$STAGE/Payload"
cp -R "$APP_PATH" "$STAGE/Payload/${APP_NAME}.app"
xattr -cr "$STAGE/Payload/${APP_NAME}.app" 2>/dev/null || true
rm -f "$IPA_PATH"
# Relative "../$IPA_NAME" from build/ipa resolves to build/$IPA_NAME.
( cd "$STAGE" && zip -qry "../${IPA_NAME}" Payload )

echo "✅ Unsigned IPA created: $IPA_PATH"
ls -lh "$IPA_PATH"
