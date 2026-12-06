#!/bin/bash
# Builds the ready-to-run server archive for macOS, so that users need neither Xcode nor a build:
#   reefvista-server-<version>-macos.tar.gz (+ .sha256) with reefserver (Apple chips and Intel), Public/, Data/, install.sh,
#   the LaunchAgent template, LICENSE and README.txt. Signed ad hoc (no developer account): install.sh removes the quarantine mark.
# Run on a Mac from the repository:  macOS/package-server.sh [--output DIR] [--version VERSION]   (default DIR: dist/)
# --version names the archive (e.g. 2026.12.0-beta.1 for a pre-release); default: the version the program reports.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$(pwd)   # replaced in the file paths Swift keeps in the program (no home folder or user name in it)

OUT=dist
NAME_VERSION=
while [[ $# -gt 0 ]]; do
  case "$1" in
    --output) OUT="$2"; shift 2 ;;
    --version) NAME_VERSION="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done
[[ "$(uname -s)" == Darwin ]] || { echo "Run this on a Mac (the archive contains a macOS program)." >&2; exit 1; }

BUILD=(swift build -c release --product reefserver --arch arm64 --arch x86_64 -Xswiftc -file-prefix-map -Xswiftc "$ROOT=/ReefVista")
(cd Server && "${BUILD[@]}")
BIN="$(cd Server && "${BUILD[@]}" --show-bin-path)/reefserver"   # the folder differs between SwiftPM versions
VERSION=${NAME_VERSION:-$("$BIN" version | awk '{print $2}')}
NAME="reefvista-server-$VERSION-macos"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
D="$STAGE/$NAME"
mkdir -p "$D"
install -m 755 "$BIN" "$D/reefserver"
strip -x "$D/reefserver"
codesign --force --sign - "$D/reefserver"

fail() { echo "Check failed: $1" >&2; exit 1; }
ARCHS=$(lipo -archs "$D/reefserver")
[[ "$ARCHS" == *arm64* && "$ARCHS" == *x86_64* ]] || fail "architectures ($ARCHS)"
codesign --verify --strict "$D/reefserver" || fail "signature"
! LC_ALL=C grep -q -a -F "$ROOT" "$D/reefserver" || fail "build folder path in the program"
"$D/reefserver" version >/dev/null || fail "the program does not start"

cp -R Server/Public "$D/Public"
cp -R Server/Data "$D/Data"
install -m 755 macOS/install-server.sh "$D/install.sh"
cp macOS/reefvista-server.plist.template LICENSE "$D/"
cat > "$D/README.txt" <<EOF
ReefVista server $VERSION for macOS (Apple chips and Intel, macOS 26 or later)

Install or update (no administrator needed, LaunchAgent of your user, port 8585):
    ./install.sh [--port 8585] [--host 0.0.0.0]
Then open http://<this Mac>:8585 and create the user (only possible from a private network).
The server runs while you are logged in; for a Mac that serves without anyone at it, turn on automatic login.
Remove:  ./install.sh --uninstall   (the database in ~/Library/Application Support/ReefVista stays)

The program is not notarized by Apple (ReefVista has no paid developer account); install.sh removes the quarantine mark
from these files so that macOS starts it.
Documentation: docs/installation.md in the ReefVista repository.
License: GPL-3.0-or-later, see LICENSE.
EOF

mkdir -p "$OUT"
COPYFILE_DISABLE=1 tar -C "$STAGE" --uid 0 --gid 0 --uname root --gname wheel -czf "$OUT/$NAME.tar.gz" "$NAME"
(cd "$OUT" && shasum -a 256 "$NAME.tar.gz" > "$NAME.tar.gz.sha256")
echo "$OUT/$NAME.tar.gz ($(du -h "$OUT/$NAME.tar.gz" | cut -f1), $ARCHS)"
