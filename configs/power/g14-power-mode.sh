#!/bin/bash
# g14-power-mode.sh - display refresh rate follows the power source (Ubuntu 26.04, GNOME Wayland),
# keyboard colour follows the battery charge.
#
#   battery -> 60 Hz, AC -> 120 Hz on the built-in panel (measured: 60 Hz saves ~1.5 W at idle).
#   keyboard: static colour, continuous red (0 %) -> yellow (50 %) -> green (100 % or Full), via asusctl.
#             Only the colour is set; the backlight level stays manual. G14_KBD_CHARGE_COLOUR=0 disables it.
#
# Everything else is left to the stock services on purpose:
#   - power-profiles-daemon (Ubuntu's power menu) sets platform_profile (quiet/balanced/performance) and CPU EPP.
#   - CPU boost is not touched: switching it off made no measurable difference at idle (2026-12-01).
#   - The dGPU stays in Hybrid; NVIDIA runtime D3 powers it off when idle. Ubuntu's nvidia package sets
#     power/control=auto itself (/usr/lib/udev/rules.d/71-nvidia.rules). No supergfxctl.
#
# Usage:
#   g14-power-mode.sh apply      set the refresh rate for the current power source
#   g14-power-mode.sh startup    login: select Power Saver in the power menu, then apply
#   g14-power-mode.sh watch      re-apply on AC/battery change and after suspend, keyboard colour (user service)
#   g14-power-mode.sh kbd        set the keyboard colour for the current charge once
#   g14-power-mode.sh status     print power source, profile, refresh rate and dGPU state
#
# Overrides: G14_REFRESH_DC_HZ (60), G14_REFRESH_AC_HZ (120). Log: ~/.local/state/g14-power/apply.log
set -uo pipefail

REFRESH_DC_HZ="${G14_REFRESH_DC_HZ:-60}"
REFRESH_AC_HZ="${G14_REFRESH_AC_HZ:-120}"
REFRESH_HELPER="${G14_REFRESH_HELPER:-$HOME/.local/bin/g14-set-refresh.py}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/g14-power"
LOG_FILE="$STATE_DIR/apply.log"
WATCH_INTERVAL=5

mkdir -p "$STATE_DIR"

log() {
  local line
  line="$(date '+%F %T') $*"
  echo "$line"
  echo "$line" >> "$LOG_FILE"
}

# Reads AC state from sysfs without forking (runs every few seconds in watch mode).
power_source() {
  local f v
  for f in /sys/class/power_supply/AC*/online /sys/class/power_supply/ACAD/online /sys/class/power_supply/ADP*/online; do
    [[ -r "$f" ]] || continue
    read -r v < "$f"
    [[ "$v" == "1" ]] && echo ac || echo dc
    return
  done
  echo dc
}

apply() {
  local source hz out
  source="$(power_source)"
  [[ "$source" == "ac" ]] && hz="$REFRESH_AC_HZ" || hz="$REFRESH_DC_HZ"
  if ! out="$(/usr/bin/python3 "$REFRESH_HELPER" --hz "$hz" 2>&1)"; then
    log "refresh: could not set ${hz} Hz ($source): $out"
    return 1
  fi
  # the helper prints "applied ..." or "unchanged ..."; only log real changes
  [[ "$out" == applied* ]] && log "refresh: ${hz} Hz ($source)"
  return 0
}

startup() {
  local i
  # GNOME/power-profiles-daemon may not be reachable right after login
  for i in $(seq 1 30); do
    powerprofilesctl set power-saver 2>/dev/null && break
    sleep 2
  done
  # Mutter may not accept monitor configs yet either
  for i in $(seq 1 15); do
    apply >/dev/null && return 0
    sleep 2
  done
  return 1
}

# Keyboard colour from the battery charge: hue 0 (red) at 0 % -> 60 (yellow) at 50 % -> 120 (green) at 100 %,
# continuous, same while charging. "Full" / "Not charging" (e.g. stopped at a charge limit) counts as full = green.
# Prints RRGGBB. No forks: runs every WATCH_INTERVAL.
kbd_colour() {
  local bat cap=100 st="" h r g
  for bat in /sys/class/power_supply/BAT*; do
    [[ -r "$bat/capacity" ]] || continue
    read -r cap < "$bat/capacity"
    read -r st < "$bat/status"
    break
  done
  [[ "$st" == "Full" || "$st" == "Not charging" ]] && cap=100
  (( cap < 0 )) && cap=0
  (( cap > 100 )) && cap=100
  h=$(( cap * 120 / 100 ))
  if (( h <= 60 )); then r=255; g=$(( h * 255 / 60 )); else r=$(( (120 - h) * 255 / 60 )); g=255; fi
  printf '%02x%02x00' "$r" "$g"
}

KBD_LAST_COLOUR=""
apply_kbd_colour() {
  local c asusctl
  [[ "${G14_KBD_CHARGE_COLOUR:-1}" == "1" ]] || return 0
  asusctl="$(command -v asusctl || echo /home/linuxbrew/.linuxbrew/bin/asusctl)"
  [[ -x "$asusctl" ]] || return 0
  c="$(kbd_colour)"
  [[ "$c" == "$KBD_LAST_COLOUR" && "${1:-}" != "force" ]] && return 0
  if "$asusctl" aura effect static -c "$c" >/dev/null 2>&1; then
    KBD_LAST_COLOUR="$c"
  else
    log "keyboard: asusctl could not set colour $c (asusd running?)"
    KBD_LAST_COLOUR=""   # retry next tick
  fi
}

watch_loop() {
  local last="" now tick prev_tick resumed
  prev_tick="$(date +%s)"
  while true; do
    now="$(power_source)"
    printf -v tick '%(%s)T' -1
    # a gap much longer than the interval means the machine was suspended: Mutter can reset the mode on resume
    resumed=0
    (( tick - prev_tick > WATCH_INTERVAL * 4 )) && resumed=1
    if [[ "$now" != "$last" ]] || (( resumed )); then
      apply >/dev/null
      last="$now"
    fi
    if (( resumed )); then apply_kbd_colour force; else apply_kbd_colour; fi
    prev_tick="$tick"
    sleep "$WATCH_INTERVAL"
  done
}

status() {
  local bdf="" dev hz
  for dev in /sys/bus/pci/devices/*; do
    [[ "$(cat "$dev/vendor" 2>/dev/null)" == "0x10de" && "$(cat "$dev/class" 2>/dev/null)" == 0x03* ]] && { bdf="$dev"; break; }
  done
  hz="$(gdbus call --session --dest org.gnome.Mutter.DisplayConfig --object-path /org/gnome/Mutter/DisplayConfig \
        --method org.gnome.Mutter.DisplayConfig.GetCurrentState 2>/dev/null \
        | grep -o "'[0-9]*x[0-9]*@[0-9.]*', [0-9]*, [0-9]*, [0-9.]*, [0-9.]*, \[[^]]*\], {'is-current'" \
        | head -1 | cut -d"'" -f2)"
  echo "power_source=$(power_source)"
  echo "power_profile=$(powerprofilesctl get 2>/dev/null || echo unknown)"
  echo "platform_profile=$(cat /sys/firmware/acpi/platform_profile 2>/dev/null || echo unknown)"
  echo "display_mode=${hz:-unknown} (target: dc ${REFRESH_DC_HZ} Hz, ac ${REFRESH_AC_HZ} Hz)"
  if [[ -n "$bdf" ]]; then
    echo "dgpu=$(basename "$bdf") runtime_status=$(cat "$bdf/power/runtime_status") control=$(cat "$bdf/power/control")"
  else
    echo "dgpu=not on PCI bus (dgpu_disable=1?)"
  fi
  echo "kbd_colour=$(kbd_colour) (for the current charge)"
  echo "watch_service=$(systemctl --user is-active g14-power-acdc-monitor.service 2>/dev/null)"
}

case "${1:-}" in
  apply)   apply ;;
  startup) startup ;;
  watch)   watch_loop ;;
  kbd)     apply_kbd_colour force ;;
  status)  status ;;
  *) sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
