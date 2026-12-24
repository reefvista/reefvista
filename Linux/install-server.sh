#!/usr/bin/env bash
# Installs reefserver on Linux for the current user as a systemd user service (no root needed):
#   ~/.local/opt/reefvista/{reefserver,Public,Data}, database ~/.local/share/ReefVista/reefvista.sqlite,
#   service ~/.config/systemd/user/reefvista-server.service.
# Two ways, same script:
#   - from the server archive (reefvista-server-<version>-linux-<arch>.tar.gz, made by Linux/package-server.sh): ./install.sh
#     installs the program in the archive, no Swift needed;
#   - from the repository: Linux/install-server.sh builds first (Swift 6.2 or later, development packages of SQLite and zlib).
# Options: [--port 8585] [--host 0.0.0.0] [--no-linger]     Remove: --uninstall
# Running it again updates: program, web app and catalogues are replaced, the database stays (copied before).
# An update keeps port and address unless given again; if the new version does not start, the previous one comes back with
# the database copied before the update.
# The service backs up the database daily at 03:00 into ~/.local/share/ReefVista/backups (30 kept; reefserver serve --backup-dir).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"

OPT="$HOME/.local/opt/reefvista"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}/ReefVista"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
UNIT=reefvista-server.service
# An update keeps the database the installed service uses, whatever XDG_DATA_HOME says in this shell: named in its unit, or (units
# written before 2026-12-24) where the service itself looks for it.
if [[ -f "$UNIT_DIR/$UNIT" ]]; then
  used=$(sed -n 's/.*--db "\([^"]*\)\/reefvista\.sqlite".*/\1/p' "$UNIT_DIR/$UNIT" | head -1)
  if [[ -z "$used" ]]; then
    base=$(systemctl --user show-environment 2>/dev/null | sed -n 's/^XDG_DATA_HOME=//p' | head -1 || true)
    used="${base:-$HOME/.local/share}/ReefVista"
  fi
  DATA="$used"
fi
PORT=""
HOST=""
LINGER=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    --port) PORT="${2:?--port needs a number}"; shift 2 ;;
    --host) HOST="${2:?--host needs an address}"; shift 2 ;;
    --no-linger) LINGER=0; shift ;;
    --uninstall)
      systemctl --user disable --now "$UNIT" 2>/dev/null || true
      rm -f "$UNIT_DIR/$UNIT"; systemctl --user daemon-reload
      rm -rf "$OPT"
      echo "ReefVista server removed (the database in $DATA stays)."
      exit 0 ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done
# An update keeps the port and address of the installed server unless given again.
if [[ -f "$UNIT_DIR/$UNIT" ]]; then
  [[ -n "$PORT" ]] || PORT=$(grep -o -- '--port [0-9]*' "$UNIT_DIR/$UNIT" | head -1 | awk '{print $2}' || true)
  [[ -n "$HOST" ]] || HOST=$(grep -o -- '--host [0-9A-Fa-f.:]*' "$UNIT_DIR/$UNIT" | head -1 | awk '{print $2}' || true)
fi
PORT=${PORT:-8585}; HOST=${HOST:-0.0.0.0}
[[ "$PORT" =~ ^[0-9]+$ ]] || { echo "--port needs a number"; exit 1; }
command -v systemctl >/dev/null || { echo "systemd not found: start $OPT/reefserver serve yourself (see docs/installation.md)."; exit 1; }

if [[ -x "$HERE/reefserver" ]]; then
  # From the archive: everything lies next to this script.
  SRC_BIN="$HERE/reefserver"; SRC_PUBLIC="$HERE/Public"; SRC_DATA="$HERE/Data"
  TEMPLATE="$HERE/reefvista-server.service.template"
  # Libraries the program needs and the system lacks
  missing=$(ldd "$SRC_BIN" 2>&1 | awk '/not found/ {print $1}' || true)
  if ! "$SRC_BIN" version >/dev/null 2>&1 || [[ -n "$missing" ]]; then
    echo "The program does not start on this system.${missing:+ Missing libraries: $(echo $missing)}"
    echo "Ubuntu/Debian: sudo apt install libsqlite3-0 zlib1g libcurl4 (Ubuntu 24.04 and later: libcurl4t64)   Fedora: sqlite-libs zlib libcurl"
    echo "If they are installed and it still fails, the system is older than the build system: use Docker or build from source."
    exit 1
  fi
else
  # From the repository: build first.
  cd "$HERE/.."
  [[ -d Server/Sources ]] || { echo "Neither an archive nor the repository: reefserver not found next to $0."; exit 1; }
  command -v swift >/dev/null || { echo "Swift not found. Install it from https://www.swift.org/install/linux/ (swiftly)."; exit 1; }
  missing=()
  pkg-config --exists sqlite3 2>/dev/null || missing+=(libsqlite3-dev)
  pkg-config --exists zlib 2>/dev/null || missing+=(zlib1g-dev)
  if (( ${#missing[@]} )); then
    echo "Missing development packages: ${missing[*]} (Ubuntu/Debian: sudo apt install ${missing[*]}; Fedora: sqlite-devel zlib-devel)"
    exit 1
  fi
  # Statically linked Swift runtime: the service does not depend on the installed toolchain.
  # C locale for the build: SwiftPM cannot parse the translated version output of GNU ld (e.g. with LANG=it_IT).
  (cd Server && LANGUAGE=en LC_ALL=C.UTF-8 swift build -c release --product reefserver --static-swift-stdlib)
  SRC_BIN="$PWD/Server/.build/release/reefserver"; SRC_PUBLIC="$PWD/Server/Public"; SRC_DATA="$PWD/Server/Data"
  TEMPLATE="$PWD/Linux/reefvista-server.service.template"
fi

# Version as the apps show it ("2026.12.0 Beta 5"); the old one only when this is an update
label() { "$1" version 2>/dev/null | sed -e 's/^reefserver //' -e 's/ (API.*//'; }
NEW_VERSION=$(label "$SRC_BIN")
# An update that was cut off (power failure, killed) while the program was replaced: the version put aside is the installed one.
if [[ -x "$OPT/previous/reefserver" && ! -x "$OPT/reefserver" ]]; then
  for f in reefserver Public Data; do if [[ -e "$OPT/previous/$f" ]]; then rm -rf "${OPT:?}/$f"; mv "$OPT/previous/$f" "$OPT/$f"; fi; done
fi
OLD_VERSION=$([[ -x "$OPT/reefserver" ]] && label "$OPT/reefserver" || true)
systemctl --user stop "$UNIT" 2>/dev/null || true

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

mkdir -p "$OPT" "$UNIT_DIR"
# Address for the checks: the loopback address when the server listens on all addresses, else the one it listens on
case "$HOST" in 0.0.0.0|::|127.*|::1) CHECK=127.0.0.1 ;; *:*) CHECK="[$HOST]" ;; *) CHECK=$HOST ;; esac
HAVE_CURL=0; command -v curl >/dev/null && HAVE_CURL=1
running() {
  if (( HAVE_CURL )); then
    for _ in $(seq 1 30); do
      curl -fsS -o /dev/null "http://$CHECK:$PORT/api/health" 2>/dev/null && return 0
      sleep 0.5
    done
    return 1
  fi
  sleep 3; systemctl --user is-active --quiet "$UNIT"
}

# Until the new version runs, any failure brings the previous one back: when it does not start, but also when copying it stops in the
# middle (a full disk; code review 2026-12-24). Only what was moved away is replaced.
STARTED=0
go_back() {
  trap - EXIT
  [[ -d "$OPT/previous" ]] || return 0
  echo "Going back to ${OLD_VERSION:-the version installed before} …"
  systemctl --user stop "$UNIT" 2>/dev/null || true
  for f in reefserver Public Data; do
    if [[ -e "$OPT/previous/$f" ]]; then rm -rf "${OPT:?}/$f"; mv "$OPT/previous/$f" "$OPT/$f"; fi
  done
  if [[ -f "$OPT/previous/service" ]]; then mv -f "$OPT/previous/service" "$UNIT_DIR/$UNIT"; systemctl --user daemon-reload; fi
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
  sync
  if systemctl --user restart "$UNIT" && running; then echo "${OLD_VERSION:-The previous version} runs again; nothing was changed."
  else echo "The previous version does not start either: journalctl --user -u $UNIT"; fi
}

# Keep the installed version until the new one runs: if it does not start, it comes back (with the database from before).
rm -rf "$OPT/previous"
if (( UPDATE )) && [[ -x "$OPT/reefserver" ]]; then
  mkdir -p "$OPT/previous"
  trap go_back EXIT
  for f in reefserver Public Data; do [[ -e "$OPT/$f" ]] && mv "$OPT/$f" "$OPT/previous/$f"; done
  cp "$UNIT_DIR/$UNIT" "$OPT/previous/service" 2>/dev/null || true
fi
install -m 755 "$SRC_BIN" "$OPT/reefserver.new" && mv -f "$OPT/reefserver.new" "$OPT/reefserver"
rm -rf "$OPT/Public" "$OPT/Data"
cp -R "$SRC_PUBLIC" "$OPT/Public"
cp -R "$SRC_DATA" "$OPT/Data"
sed -e "s|@OPT@|$OPT|" -e "s|@HOST@|$HOST|" -e "s|@PORT@|$PORT|" -e "s|@BACKUPS@|$DATA/backups|" -e "s|@DATABASE@|$DATA/reefvista.sqlite|" "$TEMPLATE" > "$UNIT_DIR/$UNIT"
# Write everything to disk now: a reboot shortly after installing otherwise leaves empty files (seen on ext4 in a VM).
sync

systemctl --user daemon-reload
systemctl --user enable "$UNIT"
STARTED=1
systemctl --user restart "$UNIT" || true
if ! running; then
  echo "The service did not start: journalctl --user -u $UNIT"
  exit 1   # go_back runs now
fi
trap - EXIT
rm -rf "$OPT/previous"

# A user service stops when the user logs out; "linger" keeps it running from boot without a login.
if (( LINGER )) && [[ "$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null)" != yes ]]; then
  if loginctl enable-linger "$(id -un)" 2>/dev/null; then
    echo "The server now also runs without a login (loginctl enable-linger; undo: loginctl disable-linger)."
  else
    echo "So that the server runs after boot without a login, ask an administrator for: sudo loginctl enable-linger $(id -un)"
  fi
fi

echo "ReefVista server $NEW_VERSION runs on port $PORT (systemctl --user status $UNIT)."
# First start only while the server has no user yet (also after an update of a server that was never set up);
# without an answer from the server a new database counts as a first start
setup=$( (( HAVE_CURL )) && curl -fsS "http://$CHECK:$PORT/api/setup" 2>/dev/null || true)
if [[ "$setup" =~ \"needsSetup\"\ *:\ *true ]] || { [[ -z "$setup" ]] && (( ! UPDATE )); }; then
  echo "First start: open http://<this machine>:$PORT and create the user."
elif (( UPDATE )); then
  echo "Updated${OLD_VERSION:+ from $OLD_VERSION} to $NEW_VERSION: your data is kept${BACKUP_FILE:+ (backup before the update: $BACKUP_FILE)}."
fi
