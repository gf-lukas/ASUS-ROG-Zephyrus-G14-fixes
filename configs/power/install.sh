#!/bin/bash
# Installs the refresh-rate mapping as user services (no root needed):
#   ~/.local/bin/g14-power-mode.sh, ~/.local/bin/g14-set-refresh.py
#   g14-power-acdc-monitor.service  60 Hz on battery, 120 Hz on AC, re-applied after suspend
#   g14-power-startup-eco.service   Power Saver at every login
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BIN_DIR="$HOME/.local/bin"
UNIT_DIR="$HOME/.config/systemd/user"

mkdir -p "$BIN_DIR" "$UNIT_DIR"
install -m 755 "$ROOT_DIR/configs/power/g14-power-mode.sh" "$BIN_DIR/g14-power-mode.sh"
install -m 755 "$ROOT_DIR/configs/power/g14-set-refresh.py" "$BIN_DIR/g14-set-refresh.py"
install -m 644 "$ROOT_DIR/configs/power/systemd-user/g14-power-acdc-monitor.service" "$UNIT_DIR/"
install -m 644 "$ROOT_DIR/configs/power/systemd-user/g14-power-startup-eco.service" "$UNIT_DIR/"

systemctl --user daemon-reload
systemctl --user enable g14-power-acdc-monitor.service g14-power-startup-eco.service
systemctl --user restart g14-power-acdc-monitor.service
"$BIN_DIR/g14-power-mode.sh" apply >/dev/null || true

echo "Installed. Current state:"
"$BIN_DIR/g14-power-mode.sh" status
