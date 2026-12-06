#!/bin/bash
# Only for PROXY=apache: sets up the HTTPS name from Ops/local.env (DOMAIN) in the server's Apache, or updates the vhost (needs sudo).
# Usage from the development Mac:  ssh -t <HOST> 'bash ~/.local/opt/reefvista/setup-apache.sh'
# The app handles login itself; set the password with  ssh -t <HOST> '~/.local/opt/reefvista/reefserver user NAME'
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
[ -f "${HERE}/apache.env" ] || { echo "No apache.env – set PROXY=apache and DOMAIN in Ops/local.env and run Ops/deploy.sh."; exit 1; }
source "${HERE}/apache.env"     # DOMAIN, written by Ops/deploy.sh

TARGET="/private/etc/apache2/other/${DOMAIN}.conf"
# Keep the previous vhost: a configuration that fails the test is taken back at once, otherwise all vhosts would be gone at the
# next restart of Apache
BACKUP="$(mktemp)"
had_old=0
if sudo test -f "$TARGET"; then sudo cp "$TARGET" "$BACKUP"; had_old=1; fi
sudo cp "${HERE}/${DOMAIN}.conf" "$TARGET"
if ! sudo apachectl configtest; then
  if [ "$had_old" = 1 ]; then sudo cp "$BACKUP" "$TARGET"; else sudo rm -f "$TARGET"; fi
  rm -f "$BACKUP"
  echo "The new configuration fails the test; the previous one is back. Nothing was changed."
  exit 1
fi
rm -f "$BACKUP"
sudo apachectl graceful
echo "Done: https://${DOMAIN} (login in the app)"
