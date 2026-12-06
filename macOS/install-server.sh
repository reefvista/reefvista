#!/bin/bash
# Installs reefserver on macOS for the current user as a LaunchAgent (no administrator needed):
#   ~/.local/opt/reefvista/{reefserver,Public,Data}, database ~/Library/Application Support/ReefVista/reefvista.sqlite,
#   LaunchAgent ~/Library/LaunchAgents/com.reefvista.server.plist, logs ~/Library/Logs/ReefVista.
# Two ways, same script:
#   - from the server archive (reefvista-server-<version>-macos.tar.gz, made by macOS/package-server.sh): ./install.sh
#     installs the program in the archive, no Xcode needed;
#   - from the repository: macOS/install-server.sh builds first (Xcode or the Command Line Tools with Swift 6.2 or later).
# Options: [--port 8585] [--host 0.0.0.0]     Remove: --uninstall
# Running it again updates: program, web app and catalogues are replaced, the database stays (copied before).
# The server backs up the database daily at 03:00 into ~/Library/Application Support/ReefVista/backups (30 kept).
# Same folders and service name as Ops/deploy.sh: on a Mac set up with that script, this one replaces its server.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"

OPT="$HOME/.local/opt/reefvista"
DATA="$HOME/Library/Application Support/ReefVista"
LABEL=com.reefvista.server
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SESSION="gui/$(id -u)"
PORT=8585
HOST=0.0.0.0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --port) PORT="${2:?--port needs a number}"; shift 2 ;;
    --host) HOST="${2:?--host needs an address}"; shift 2 ;;
    --uninstall)
      launchctl bootout "$SESSION/$LABEL" 2>/dev/null || true
      rm -f "$PLIST"
      rm -rf "$OPT"
      echo "ReefVista server removed (the database in $DATA stays)."
      exit 0 ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done
[[ "$PORT" =~ ^[0-9]+$ ]] && (( PORT >= 1 && PORT <= 65535 )) || { echo "--port needs a number from 1 to 65535"; exit 1; }
[[ "$HOST" =~ ^[0-9A-Fa-f.:]+$ ]] || { echo "--host needs an IP address (e.g. 0.0.0.0 for all, 127.0.0.1 for this Mac only)"; exit 1; }
[[ "$(uname -s)" == Darwin ]] || { echo "This script is for macOS (Linux: Linux/install-server.sh)."; exit 1; }

if [[ -f "$HERE/reefserver" ]]; then
  # From the archive: everything lies next to this script. A downloaded archive carries Apple's quarantine mark, and the
  # program is signed ad hoc only (no paid developer account), so macOS would refuse to start it: remove the mark from the
  # files of this archive, nothing else.
  xattr -dr com.apple.quarantine "$HERE" 2>/dev/null || true
  SRC_BIN="$HERE/reefserver"; SRC_PUBLIC="$HERE/Public"; SRC_DATA="$HERE/Data"
  TEMPLATE="$HERE/reefvista-server.plist.template"
  "$SRC_BIN" version >/dev/null 2>&1 || { echo "The program does not start on this Mac (macOS 26 or later needed)."; exit 1; }
else
  # From the repository: build first.
  cd "$HERE/.."
  [[ -d Server/Sources ]] || { echo "Neither an archive nor the repository: reefserver not found next to $0."; exit 1; }
  command -v swift >/dev/null || { echo "Swift not found: install Xcode or the Command Line Tools (xcode-select --install)."; exit 1; }
  (cd Server && swift build -c release --product reefserver)
  SRC_BIN="$PWD/Server/.build/release/reefserver"; SRC_PUBLIC="$PWD/Server/Public"; SRC_DATA="$PWD/Server/Data"
  TEMPLATE="$PWD/macOS/reefvista-server.plist.template"
fi

NEW_VERSION=$("$SRC_BIN" version 2>/dev/null | awk '{print $2}')
launchctl bootout "$SESSION/$LABEL" 2>/dev/null || true

# Update: copy the database first (the new version may migrate it when it starts; it also copies before a migration itself).
if [[ -f "$DATA/reefvista.sqlite" ]]; then
  "$SRC_BIN" backup --db "$DATA/reefvista.sqlite" --to "$DATA/backups" --prefix reefvista-before-update- --keep 10 \
    || echo "Note: the database could not be copied before the update."
fi

mkdir -p "$OPT" "$DATA" "$(dirname "$PLIST")"
chmod 700 "$DATA"
install -m 755 "$SRC_BIN" "$OPT/reefserver.new" && mv -f "$OPT/reefserver.new" "$OPT/reefserver"
rm -rf "$OPT/Public" "$OPT/Data"
cp -R "$SRC_PUBLIC" "$OPT/Public"
cp -R "$SRC_DATA" "$OPT/Data"
sed -e "s|@HOST@|$HOST|" -e "s|@PORT@|$PORT|" "$TEMPLATE" > "$PLIST"
plutil -lint -s "$PLIST" || { echo "The LaunchAgent file is not valid: $PLIST"; exit 1; }
launchctl bootstrap "$SESSION" "$PLIST"

for _ in $(seq 1 20); do
  curl -fsS -o /dev/null "http://127.0.0.1:$PORT/api/health" 2>/dev/null && break
  sleep 0.5
done
if curl -fsS -o /dev/null "http://127.0.0.1:$PORT/api/health" 2>/dev/null; then
  # the address other devices use (only this Mac when bound to 127.0.0.1)
  if [[ "$HOST" == 127.* || "$HOST" == ::1 ]]; then IP=127.0.0.1
  else IP=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true); fi
  echo "ReefVista server $NEW_VERSION runs on port $PORT (launchctl print $SESSION/$LABEL)."
  echo "First start: open http://${IP:-<this Mac>}:$PORT and create the user."
  echo "If macOS asks whether reefserver may accept incoming connections, allow it, otherwise other devices cannot reach it."
else
  echo "The server did not start: see ~/Library/Logs/ReefVista/server.err.log"
  exit 1
fi
