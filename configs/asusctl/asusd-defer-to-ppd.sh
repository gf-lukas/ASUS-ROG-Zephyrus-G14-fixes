#!/bin/bash
# Keeps Ubuntu's power menu (power-profiles-daemon) in charge of platform_profile and CPU EPP when asusd runs.
#
# asusd's defaults switch the platform profile on AC/battery changes (Performance on AC, Quiet on battery) and link
# EPP to it. With power-profiles-daemon also writing both, they race (asusctl docs, Ubuntu page) and the power menu
# stops meaning anything. This turns asusd's three switches off; asusd keeps doing keyboard, fans and charge limit.
#
#   bash asusd-defer-to-ppd.sh --check     show the three settings
#   sudo bash asusd-defer-to-ppd.sh        set them to false, restart asusd (backup: asusd.ron.bak)
set -euo pipefail

CONF=/etc/asusd/asusd.ron
KEYS="change_platform_profile_on_ac change_platform_profile_on_battery platform_profile_linked_epp"

[[ -f "$CONF" ]] || { echo "$CONF not found: start asusd once first (sudo systemctl enable --now asusd)" >&2; exit 1; }

show() { for k in $KEYS; do grep -E "^\s*$k:" "$CONF" | sed 's/^\s*/  /'; done; }

if [[ "${1:-}" == "--check" ]]; then
  show
  exit 0
fi
[[ $EUID -eq 0 ]] || { echo "run with sudo (or pkexec)" >&2; exit 1; }

cp -n "$CONF" "$CONF.bak" || true
# asusd rewrites its config from memory on exit: stop it before editing
systemctl stop asusd.service
for k in $KEYS; do
  sed -i -E "s/^(\s*$k:)\s*true,/\1 false,/" "$CONF"
done
systemctl start asusd.service
show
