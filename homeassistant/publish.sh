#!/bin/bash
# Copies the add-on (this folder) into the add-on repository https://github.com/reefvista/home-assistant-addon, which Home Assistant
# reads (it needs repository.yaml at the top of a repository). Run it after a release, once the images of the new version exist:
# Home Assistant offers the update as soon as config.yaml there has the new version.
#
# Usage: homeassistant/publish.sh            shows what would change
#        homeassistant/publish.sh --push     commits and pushes it
set -euo pipefail
cd "$(dirname "$0")/.."

REPO=https://github.com/reefvista/home-assistant-addon.git
PUSH=false
case "${1:-}" in
  --push) PUSH=true ;;
  "") ;;
  *) echo "Unknown option: $1" >&2; exit 2 ;;
esac

VERSION=$(sed -n 's/^version: "\(.*\)"/\1/p' homeassistant/reefvista/config.yaml)
[ -n "$VERSION" ] || { echo "No version in homeassistant/reefvista/config.yaml" >&2; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
git clone --quiet "$REPO" "$WORK/repo"

# the add-on repository holds exactly this folder (without this script) and the license
find "$WORK/repo" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
rsync -a --exclude publish.sh homeassistant/ "$WORK/repo/"
cp LICENSE "$WORK/repo/LICENSE"

cd "$WORK/repo"
git add -A
if git diff --cached --quiet; then echo "The add-on repository is up to date ($VERSION)."; exit 0; fi
git diff --cached --stat
if ! $PUSH; then echo "Not pushed (run with --push)."; exit 0; fi
git -c user.name="$(git -C "$OLDPWD" config user.name)" -c user.email="$(git -C "$OLDPWD" config user.email)" \
  commit --quiet -m "ReefVista add-on $VERSION" -m "Copied from homeassistant/ of https://github.com/reefvista/reefvista."
git push --quiet origin HEAD
echo "Pushed the add-on $VERSION."
