#!/bin/bash
# Builds the Mac app as a ZIP for a release: neutral settings (nothing from Config/Local.xcconfig), for Apple chips and Intel,
# signed ad hoc (no Apple developer account, no notarization – macOS asks once per version, see docs/installation.md 5).
#
# Usage: macOS/package-app.sh [--output DIR] [--version VERSION]
#   → DIR/ReefVista-<version>-macos.zip and .sha256 (default: dist/). --version names the ZIP (e.g. 2026.12.0-beta.4 for a
#   pre-release, so it differs from the later release); the app itself keeps MARKETING_VERSION. Default: MARKETING_VERSION.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$(pwd)   # replaced in the file paths Swift keeps in the program (no home folder or user name in the app)

OUT=dist
NAME_VERSION=
while [ $# -gt 0 ]; do
  case "$1" in
    --output) OUT="$2"; shift 2 ;;
    --version) NAME_VERSION="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

VERSION=$(sed -n 's/^MARKETING_VERSION = //p' Config/ReefVista.xcconfig)
[ -n "$VERSION" ] || { echo "No MARKETING_VERSION in Config/ReefVista.xcconfig" >&2; exit 1; }
DERIVED=build/package.noindex
rm -rf "$DERIVED"

# Settings on the command line win over Config/Local.xcconfig: neutral bundle ID, no team, no server addresses, ad-hoc signature.
xcodebuild -project ReefVista.xcodeproj -scheme ReefVista -configuration Release -derivedDataPath "$DERIVED" \
  -destination 'generic/platform=macOS' ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  PRODUCT_BUNDLE_IDENTIFIER=com.reefvista.app DEVELOPMENT_TEAM= REEFVISTA_HOME_SERVER= REEFVISTA_INTERNET_SERVER= \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- \
  OTHER_SWIFT_FLAGS="-file-prefix-map $ROOT=/ReefVista -file-prefix-map $ROOT/$DERIVED=/build" \
  DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES STRIP_STYLE=non-global -quiet build

APP="$DERIVED/Build/Products/Release/ReefVista.app"
PLIST="$APP/Contents/Info.plist"
fail() { echo "Check failed: $1" >&2; exit 1; }
[ "$(plutil -extract CFBundleIdentifier raw "$PLIST")" = com.reefvista.app ] || fail "bundle ID"
[ "$(plutil -extract CFBundleShortVersionString raw "$PLIST")" = "$VERSION" ] || fail "version"
[ -z "$(plutil -extract ReefVistaHomeServer raw "$PLIST" 2>/dev/null)" ] || fail "home server address in the app"
[ -z "$(plutil -extract ReefVistaInternetServer raw "$PLIST" 2>/dev/null)" ] || fail "internet address in the app"
ARCHS=$(lipo -archs "$APP/Contents/MacOS/ReefVista")
[[ "$ARCHS" == *arm64* && "$ARCHS" == *x86_64* ]] || fail "architectures ($ARCHS)"
SIGN=$(codesign -dv "$APP" 2>&1)
grep -q "Signature=adhoc" <<< "$SIGN" || fail "not signed ad hoc"
grep -q "TeamIdentifier=not set" <<< "$SIGN" || fail "team in the signature"
codesign --verify --deep --strict "$APP" || fail "signature"
! LC_ALL=C grep -q -a -F "$ROOT" "$APP/Contents/MacOS/ReefVista" || fail "build folder path in the program"

mkdir -p "$OUT"
ZIP="$OUT/ReefVista-${NAME_VERSION:-$VERSION}-macos.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
(cd "$OUT" && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
echo "$ZIP ($ARCHS)"
