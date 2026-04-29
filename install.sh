#!/usr/bin/env bash
# IITJ auto-login installer.
# Usage:  bash install.sh        (interactive)
#         curl -sSL https://raw.githubusercontent.com/sudhirpratapyadav/iitj_auto_login/main/install.sh | bash

set -euo pipefail

INSTALL_DIR="${IITJ_INSTALL_DIR:-$HOME/iitj_auto_login}"
SYSTEMD_DIR="$HOME/.config/systemd/user"
REPO_RAW="https://raw.githubusercontent.com/sudhirpratapyadav/iitj_auto_login/main"

echo "==> IITJ auto-login installer"
echo "    install dir: $INSTALL_DIR"
echo

for cmd in curl python3 systemctl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: required command '$cmd' not found. Install it first." >&2
    exit 1
  fi
done

mkdir -p "$INSTALL_DIR/logs" "$SYSTEMD_DIR"

# Fetch script from the repo if we're not running from a checkout
if [ -f "$(dirname "$0")/iitj_login.sh" ]; then
  cp "$(dirname "$0")/iitj_login.sh" "$INSTALL_DIR/iitj_login.sh"
else
  echo "==> downloading iitj_login.sh"
  curl -sSL "$REPO_RAW/iitj_login.sh" -o "$INSTALL_DIR/iitj_login.sh"
fi
chmod +x "$INSTALL_DIR/iitj_login.sh"

CRED_FILE="$INSTALL_DIR/.credentials.json"
if [ -f "$CRED_FILE" ]; then
  echo "==> credentials file already exists at $CRED_FILE -- keeping it"
else
  echo "==> please enter your IITJ portal credentials"
  # </dev/tty ensures prompts work even when the script is piped via curl | bash
  read -rp "    Username (e.g. p23irm001): " USERNAME </dev/tty
  read -rsp "    Password: " PASSWORD </dev/tty; echo
  if [ -z "$USERNAME" ] || [ -z "$PASSWORD" ]; then
    echo "ERROR: username and password cannot be empty" >&2
    exit 1
  fi
  python3 - "$CRED_FILE" "$USERNAME" "$PASSWORD" <<'PYEOF'
import json, sys, os
path, user, pw = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, "w") as f:
    json.dump({
        "username": user,
        "password": pw,
        "portal_host": "gateway.iitj.ac.in",
        "portal_port": "1003",
    }, f, indent=2)
os.chmod(path, 0o600)
PYEOF
  echo "==> wrote $CRED_FILE (chmod 600)"
fi

cat > "$SYSTEMD_DIR/iitj-login.service" <<EOF
[Unit]
Description=IITJ FortiGate captive portal auto-login (one-shot)
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=$INSTALL_DIR/iitj_login.sh
TimeoutStartSec=60
EOF

cat > "$SYSTEMD_DIR/iitj-login.timer" <<'EOF'
[Unit]
Description=Run IITJ auto-login every minute

[Timer]
OnBootSec=30
OnUnitActiveSec=60
AccuracySec=5s
Unit=iitj-login.service
Persistent=true

[Install]
WantedBy=timers.target
EOF

systemctl --user daemon-reload
systemctl --user enable --now iitj-login.timer >/dev/null

echo
echo "==> installed and timer started"

if loginctl show-user "$USER" 2>/dev/null | grep -q "Linger=yes"; then
  echo "==> linger already enabled (service runs even when logged out)"
else
  echo
  echo "    NOTE: to keep auto-login running when you are not SSH'd in, run:"
  echo "        sudo loginctl enable-linger $USER"
  echo
fi

echo
echo "==> running once now..."
systemctl --user start iitj-login.service
sleep 3
echo
echo "==> recent log:"
tail -5 "$INSTALL_DIR/logs/iitj_login.log" 2>/dev/null || echo "(no log yet)"
echo
echo "Done. Useful commands:"
echo "    tail -f $INSTALL_DIR/logs/iitj_login.log"
echo "    systemctl --user status iitj-login.timer"
echo "    systemctl --user stop iitj-login.timer        # disable temporarily"
