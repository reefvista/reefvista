#!/usr/bin/env bash
# Builds the ready-to-run server archive for Linux, so that users need neither Swift nor a build:
#   reefvista-server-<version>-linux-<arch>.tar.gz (+ .sha256) with reefserver, Public/, Data/, install.sh, the service template,
#   LICENSE and README.txt. The Swift runtime is linked statically; the system needs only SQLite, zlib and libcurl
#   (no libxml2: XML is read by the own XMLReader, whose library name differs between distributions).
# Run on Linux from the repository:  Linux/package-server.sh [--output DIR] [--version VERSION]   (default DIR: dist/)
# --version names the archive (e.g. 2026.12.0-beta.1 for a pre-release); default: the version the program reports.
# The program links against the libraries of the build system: build on the oldest distribution it should run on
# (e.g. in the swift:<version>-jammy container, Ubuntu 22.04), newer ones then work too.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=dist
NAME_VERSION=
while [[ $# -gt 0 ]]; do
  case "$1" in
    --output) OUT="$2"; shift 2 ;;
    --version) NAME_VERSION="$2"; shift 2 ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done
[[ "$(uname -s)" == Linux ]] || { echo "Run this on Linux (the archive contains a Linux program)."; exit 1; }
command -v swift >/dev/null || { echo "Swift not found. Install it from https://www.swift.org/install/linux/ (swiftly)."; exit 1; }

# C locale for the build: SwiftPM cannot parse the translated version output of GNU ld (e.g. with LANG=it_IT).
(cd Server && LANGUAGE=en LC_ALL=C.UTF-8 swift build -c release --product reefserver --static-swift-stdlib)
BIN=Server/.build/release/reefserver
VERSION=${NAME_VERSION:-$("$BIN" version | awk '{print $2}')}
ARCH=$(uname -m)
NAME="reefvista-server-$VERSION-linux-$ARCH"

mkdir -p "$OUT"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
D="$STAGE/$NAME"
mkdir -p "$D"
install -m 755 "$BIN" "$D/reefserver"
strip "$D/reefserver" 2>/dev/null || true
cp -R Server/Public "$D/Public"
cp -R Server/Data "$D/Data"
install -m 755 Linux/install-server.sh "$D/install.sh"
cp Linux/reefvista-server.service.template LICENSE "$D/"
cat > "$D/README.txt" <<EOF
ReefVista server $VERSION for Linux ($ARCH)

Install or update (no root needed, systemd user service, port 8585):
    ./install.sh [--port 8585] [--host 0.0.0.0]
Then open http://<this machine>:8585 and create the user (only possible from a private network).
On a server reached only through the internet, create it there: ~/.local/opt/reefvista/reefserver user NAME
Remove:  ./install.sh --uninstall   (the database in ~/.local/share/ReefVista stays)

Needs: systemd, SQLite, zlib and libcurl (present on most systems; install.sh names missing ones).
Documentation: docs/installation.md in the ReefVista repository.
License: GPL-3.0-or-later, see LICENSE.
EOF
tar -C "$STAGE" --owner=0 --group=0 -czf "$OUT/$NAME.tar.gz" "$NAME"
(cd "$OUT" && sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256")
echo "$OUT/$NAME.tar.gz ($(du -h "$OUT/$NAME.tar.gz" | cut -f1))"
echo "Libraries the program needs:"
ldd "$BIN" | awk '/=>/ {print "  " $1}' | grep -E 'sqlite|libz|curl|xml' || true
