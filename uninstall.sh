#!/usr/bin/env bash
# Uninstall IITJ auto-login.

set -u
INSTALL_DIR="${IITJ_INSTALL_DIR:-$HOME/iitj_auto_login}"
SYSTEMD_DIR="$HOME/.config/systemd/user"

echo "==> stopping and disabling timer"
systemctl --user disable --now iitj-login.timer 2>/dev/null || true
rm -f "$SYSTEMD_DIR/iitj-login.timer" "$SYSTEMD_DIR/iitj-login.service"
systemctl --user daemon-reload

echo "==> removing $INSTALL_DIR"
read -rp "    Delete $INSTALL_DIR (including logs and credentials)? [y/N] " ans
case "$ans" in
  y|Y|yes|YES)
    rm -rf "$INSTALL_DIR"
    echo "    removed"
    ;;
  *)
    echo "    kept"
    ;;
esac

echo "Done."
