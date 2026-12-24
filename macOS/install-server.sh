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
# An update keeps port and address unless given again; if the new version does not start, the previous one comes back with
# the database copied before the update.
# The server backs up the database daily at 03:00 into ~/Library/Application Support/ReefVista/backups (30 kept).
# Same folders and service name as Ops/deploy.sh: on a Mac set up with that script, this one replaces its server.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"

OPT="$HOME/.local/opt/reefvista"
DATA="$HOME/Library/Application Support/ReefVista"
LABEL=com.reefvista.server
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SESSION="gui/$(id -u)"
PORT=""
HOST=""

# launchctl bootout returns before launchd has removed the service, and a bootstrap right after it fails with
# "5: Input/output error" (seen at an update through the update button): wait until the service is gone, and try the
# bootstrap again a few times.
stop_service() {
  launchctl bootout "$SESSION/$LABEL" 2>/dev/null || true
  for _ in $(seq 1 40); do
    launchctl print "$SESSION/$LABEL" >/dev/null 2>&1 || return 0
    sleep 0.5
  done
  return 0
}
start_service() {
  for _ in $(seq 1 5); do
    launchctl bootstrap "$SESSION" "$PLIST" 2>/dev/null && return 0
    launchctl print "$SESSION/$LABEL" >/dev/null 2>&1 && return 0   # loaded after all
    sleep 2
  done
  launchctl bootstrap "$SESSION" "$PLIST"   # the last try shows launchd's error
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --port) PORT="${2:?--port needs a number}"; shift 2 ;;
    --host) HOST="${2:?--host needs an address}"; shift 2 ;;
    --uninstall)
      stop_service
      rm -f "$PLIST"
      rm -rf "$OPT"
      echo "ReefVista server removed (the database in $DATA stays)."
      exit 0 ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done
# An update keeps the port and address of the installed server unless given again.
if [[ -f "$PLIST" ]]; then
  [[ -n "$PORT" ]] || PORT=$(grep -o -- '--port [0-9]*' "$PLIST" | head -1 | awk '{print $2}' || true)
  [[ -n "$HOST" ]] || HOST=$(grep -o -- '--host [0-9A-Fa-f.:]*' "$PLIST" | head -1 | awk '{print $2}' || true)
fi
PORT=${PORT:-8585}; HOST=${HOST:-0.0.0.0}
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

# Version as the apps show it ("2026.12.0 Beta 5"); the old one only when this is an update
label() { "$1" version 2>/dev/null | sed -e 's/^reefserver //' -e 's/ (API.*//'; }
NEW_VERSION=$(label "$SRC_BIN")
# An update that was cut off (power failure, killed) while the program was replaced: the version put aside is the installed one.
if [[ -x "$OPT/previous/reefserver" && ! -x "$OPT/reefserver" ]]; then
  for f in reefserver Public Data; do if [[ -e "$OPT/previous/$f" ]]; then rm -rf "${OPT:?}/$f"; mv "$OPT/previous/$f" "$OPT/$f"; fi; done
fi
OLD_VERSION=$([[ -x "$OPT/reefserver" ]] && label "$OPT/reefserver" || true)
stop_service

# Update: copy the database first (the new version may migrate it when it starts; it also copies before a migration itself).
UPDATE=0; BACKUP_FILE=""
if [[ -f "$DATA/reefvista.sqlite" ]]; then
  UPDATE=1
  # reefserver reports the file name on stderr
  if out=$("$SRC_BIN" backup --db "$DATA/reefvista.sqlite" --to "$DATA/backups" --prefix reefvista-before-update- --keep 10 2>&1); then
    BACKUP_FILE=$(sed -n 's/^Backup: //p' <<<"$out" | tail -1)
  else
    echo "$out"
    echo "Note: the database could not be copied before the update."
  fi
fi

mkdir -p "$OPT" "$DATA" "$(dirname "$PLIST")"
chmod 700 "$DATA"
# Address for the checks: the loopback address when the server listens on all addresses, else the one it listens on
case "$HOST" in 0.0.0.0|::|127.*|::1) CHECK=127.0.0.1 ;; *:*) CHECK="[$HOST]" ;; *) CHECK=$HOST ;; esac
running() {
  for _ in $(seq 1 30); do
    curl -fsS -o /dev/null "http://$CHECK:$PORT/api/health" 2>/dev/null && return 0
    sleep 0.5
  done
  return 1
}

# Until the new version runs, any failure brings the previous one back: when it does not start, but also when copying it stops in the
# middle (a full disk; code review 2026-12-24). Only what was moved away is replaced.
STARTED=0
go_back() {
  trap - EXIT
  [[ -d "$OPT/previous" ]] || return 0
  echo "Going back to ${OLD_VERSION:-the version installed before} …"
  stop_service
  for f in reefserver Public Data; do
    if [[ -e "$OPT/previous/$f" ]]; then rm -rf "${OPT:?}/$f"; mv "$OPT/previous/$f" "$OPT/$f"; fi
  done
  if [[ -f "$OPT/previous/service" ]]; then mv -f "$OPT/previous/service" "$PLIST"; fi
  rm -rf "$OPT/previous" "$OPT/reefserver.new"
  # the new version may have migrated the database before it failed: back to the copy from before the update. Copied beside it first,
  # so that a full disk cannot leave half a database
  if (( STARTED )) && [[ -n "$BACKUP_FILE" && -f "$BACKUP_FILE" ]]; then
    if cp -p "$BACKUP_FILE" "$DATA/reefvista.sqlite.back"; then
      rm -f "$DATA/reefvista.sqlite-wal" "$DATA/reefvista.sqlite-shm"
      mv -f "$DATA/reefvista.sqlite.back" "$DATA/reefvista.sqlite"
    else
      rm -f "$DATA/reefvista.sqlite.back"
      echo "The database could not be copied back: copy $BACKUP_FILE to $DATA/reefvista.sqlite yourself."
    fi
  fi
  if start_service && running; then echo "${OLD_VERSION:-The previous version} runs again; nothing was changed."
  else echo "The previous version does not start either: see ~/Library/Logs/ReefVista/server.err.log"; fi
}

# Keep the installed version until the new one runs: if it does not start, it comes back (with the database from before).
rm -rf "$OPT/previous"
if (( UPDATE )) && [[ -x "$OPT/reefserver" ]]; then
  mkdir -p "$OPT/previous"
  trap go_back EXIT
  for f in reefserver Public Data; do [[ -e "$OPT/$f" ]] && mv "$OPT/$f" "$OPT/previous/$f"; done
  cp "$PLIST" "$OPT/previous/service" 2>/dev/null || true
fi
install -m 755 "$SRC_BIN" "$OPT/reefserver.new" && mv -f "$OPT/reefserver.new" "$OPT/reefserver"
rm -rf "$OPT/Public" "$OPT/Data"
cp -R "$SRC_PUBLIC" "$OPT/Public"
cp -R "$SRC_DATA" "$OPT/Data"
sed -e "s|@HOST@|$HOST|" -e "s|@PORT@|$PORT|" "$TEMPLATE" > "$PLIST"
plutil -lint -s "$PLIST" || { echo "The LaunchAgent file is not valid: $PLIST"; exit 1; }

# a failed bootstrap must not end the script (set -e) before the previous version comes back
STARTED=1
if ! start_service || ! running; then
  echo "The server did not start: see ~/Library/Logs/ReefVista/server.err.log"
  exit 1   # go_back runs now
fi
trap - EXIT
rm -rf "$OPT/previous"

# the address other devices use (only this Mac when bound to 127.0.0.1)
if [[ "$HOST" == 127.* || "$HOST" == ::1 ]]; then IP=127.0.0.1
elif [[ "$HOST" != 0.0.0.0 && "$HOST" != :: ]]; then IP=$HOST
else IP=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true); fi
echo "ReefVista server $NEW_VERSION runs on port $PORT (launchctl print $SESSION/$LABEL)."
# First start only while the server has no user yet (also after an update of a server that was never set up);
# without an answer from the server a new database counts as a first start
setup=$(curl -fsS "http://$CHECK:$PORT/api/setup" 2>/dev/null || true)
if [[ "$setup" =~ \"needsSetup\"\ *:\ *true ]] || { [[ -z "$setup" ]] && (( ! UPDATE )); }; then
  echo "First start: open http://${IP:-<this Mac>}:$PORT and create the user."
elif (( UPDATE )); then
  echo "Updated${OLD_VERSION:+ from $OLD_VERSION} to $NEW_VERSION: your data is kept${BACKUP_FILE:+ (backup before the update: $BACKUP_FILE)}."
fi
echo "If macOS asks whether reefserver may accept incoming connections, allow it, otherwise other devices cannot reach it."
