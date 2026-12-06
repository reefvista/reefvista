#!/usr/bin/env bash
# Installs the ReefVista desktop client for the current user (no root needed):
#   ~/.local/opt/reefvista-client/reefvista.py, starter ~/.local/bin/reefvista,
#   menu entry ~/.local/share/applications/com.reefvista.linux.desktop and icons.
# Run from the repository:  Linux/install-client.sh        Remove:  Linux/install-client.sh --uninstall
set -euo pipefail
cd "$(dirname "$0")/.."

ID=com.reefvista.linux
OLD_ID=app.reefvista.ReefVista   # app ID until 2026-12-01: its menu entry and icons are removed
OPT="$HOME/.local/opt/reefvista-client"
BIN="$HOME/.local/bin/reefvista"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
ICONS="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor"

if [[ "${1:-}" == "--uninstall" ]]; then
  rm -rf "$OPT" "$BIN" "$APPS/$ID.desktop" "$ICONS"/*/apps/$ID.png "$APPS/$OLD_ID.desktop" "$ICONS"/*/apps/$OLD_ID.png
  echo "ReefVista client removed (settings in ~/.config/reefvista and login data in ~/.local/share/reefvista-client stay)."
  exit 0
fi

# Python bindings for GTK 4, libadwaita and WebKitGTK 6
if ! python3 -c 'import gi; gi.require_version("Gtk","4.0"); gi.require_version("Adw","1"); gi.require_version("WebKit","6.0")' 2>/dev/null; then
  echo "Missing: GTK 4, libadwaita or WebKitGTK 6 for Python. Install first, e.g. on Ubuntu/Debian:"
  echo "  sudo apt install python3-gi gir1.2-gtk-4.0 gir1.2-adw-1 gir1.2-webkit-6.0"
  echo "Fedora: sudo dnf install python3-gobject gtk4 libadwaita webkitgtk6.0"
  exit 1
fi

mkdir -p "$OPT" "$(dirname "$BIN")" "$APPS"
install -m 755 Linux/client/reefvista.py "$OPT/reefvista.py"
ln -sf "$OPT/reefvista.py" "$BIN"
# quoted: a home folder with a space would otherwise break the menu entry (code review 55)
sed "s|@BIN@|\"$OPT/reefvista.py\"|" Linux/client/$ID.desktop > "$APPS/$ID.desktop"
# Rounded icons for the desktop (Linux/client/icons, drawn by Ops/Icon/draw-icon.swift … linux); older installs had square ones
rm -f "$ICONS"/*/apps/$ID.png "$ICONS"/*/apps/$OLD_ID.png "$APPS/$OLD_ID.desktop"
for size in 64 128 256 512; do
  mkdir -p "$ICONS/${size}x${size}/apps"
  install -m 644 "Linux/client/icons/icon-$size.png" "$ICONS/${size}x${size}/apps/$ID.png"
done
command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" 2>/dev/null || true
command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q -t "$ICONS" 2>/dev/null || true
echo "ReefVista client installed: start it from the applications menu or with 'reefvista'."
