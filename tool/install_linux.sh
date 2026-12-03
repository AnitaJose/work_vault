#!/usr/bin/env bash
# Installs Work Vault for the current user only (no sudo, nothing system-wide):
#   program   -> ~/.local/opt/work_vault/
#   icon      -> ~/.local/share/icons/hicolor/512x512/apps/work_vault.png
#   launcher  -> ~/.local/share/applications/com.example.work_vault.desktop
#
# Usage:  tool/install_linux.sh               build a release version, install it
#         tool/install_linux.sh --no-build    install the existing release build
#         tool/install_linux.sh --uninstall   remove the program, icon, launcher
#
# This script never reads, moves or deletes your vault file or backups.
set -euo pipefail

APP_ID="com.example.work_vault"   # must match APPLICATION_ID in linux/CMakeLists.txt
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE="${BUNDLE:-$ROOT/build/linux/x64/release/bundle}"
OPT="$HOME/.local/opt/work_vault"
ICON_DIR="$HOME/.local/share/icons/hicolor/512x512/apps"
ICON="$ICON_DIR/work_vault.png"
DESKTOP_DIR="$HOME/.local/share/applications"
DESKTOP="$DESKTOP_DIR/$APP_ID.desktop"

refresh_caches() {
  command -v update-desktop-database >/dev/null && update-desktop-database "$DESKTOP_DIR" 2>/dev/null || true
  command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q -t "$HOME/.local/share/icons/hicolor" 2>/dev/null || true
}

if [[ "${1:-}" == "--uninstall" ]]; then
  rm -rf "$OPT"
  rm -f "$ICON" "$DESKTOP"
  refresh_caches
  echo "Removed the program, icon and launcher."
  echo "Your vault and backups were NOT touched."
  exit 0
fi

if [[ "${1:-}" != "--no-build" ]]; then
  (cd "$ROOT" && flutter build linux --release)
fi

if [[ ! -x "$BUNDLE/work_vault" ]]; then
  echo "No build found at $BUNDLE (run without --no-build)." >&2
  exit 1
fi

# Replace the old program folder with the new build.
rm -rf "$OPT"
mkdir -p "$OPT" "$ICON_DIR" "$DESKTOP_DIR"
cp -r "$BUNDLE"/. "$OPT"/
cp "$ROOT/assets/icon/app_icon.png" "$ICON"

cat > "$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=Work Vault
Comment=Encrypted offline notes for work details
Exec="$OPT/work_vault"
Icon=work_vault
Terminal=false
Categories=Utility;
StartupWMClass=$APP_ID
EOF
chmod 644 "$DESKTOP"

refresh_caches
echo "Installed. Search for \"Work Vault\" in the Ubuntu app launcher."
echo "Program: $OPT"
