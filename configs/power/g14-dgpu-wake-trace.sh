#!/bin/bash
# Finds out what wakes the NVIDIA dGPU: traces runtime-PM resume/suspend of the dGPU with a kernel stack
# trace per resume. Uses its own ftrace instance, so other tracing is untouched.
#   sudo bash g14-dgpu-wake-trace.sh start   begin tracing (returns immediately)
#   ... wait for at least one wake (on battery: the next 1 % battery step) ...
#   sudo bash g14-dgpu-wake-trace.sh stop    print events + stacks, remove the instance
# (from Claude Code's "!" prompt use pkexec instead of sudo: sudo needs a terminal for the password)
#
# Reading it: the task name on the rpm_resume line is the waker. A user process (nvidia-smi, nvtop, an app)
# shows its own name; a kworker means kernel work, the stack names it. Known as of 2026-12-01:
#   acpi_ev_notify_dispatch -> nv_acpi_nvpcf_event -> rm_acpi_nvpcf_notify -> os_ref_dynamic_power
#   = firmware NVPCF notify on every 1 % battery step, NVIDIA bug (see README "Open issues").
set -euo pipefail
DEV=""
for d in /sys/bus/pci/devices/*; do
  [[ "$(cat "$d/vendor")" == 0x10de && "$(cat "$d/class")" == 0x03* ]] && { DEV="$(basename "$d")"; break; }
done
[[ -n "$DEV" ]] || { echo "no NVIDIA GPU on the PCI bus" >&2; exit 1; }
T=/sys/kernel/tracing
[[ -d $T/events ]] || T=/sys/kernel/debug/tracing
I=$T/instances/g14-dgpu-wake

case "${1:-}" in
  start)
    [[ -d $I ]] || mkdir "$I"
    for ev in rpm_resume rpm_suspend; do
      echo "name == \"$DEV\"" > "$I/events/rpm/$ev/filter"
      echo 1 > "$I/events/rpm/$ev/enable"
    done
    # kernel call chain for every resume, to see which kernel work item wakes the GPU
    echo "stacktrace if name == \"$DEV\"" > "$I/events/rpm/rpm_resume/trigger"
    echo 1 > "$I/tracing_on"
    echo "Tracing runtime PM of $DEV since $(date +%T). Run with 'stop' later."
    ;;
  stop)
    [[ -d $I ]] || { echo "not tracing"; exit 1; }
    echo 0 > "$I/tracing_on"
    echo "boot-relative seconds; uptime now: $(cut -d' ' -f1 /proc/uptime) at $(date +%T)"
    grep -v '^#' "$I/trace" || true
    echo "!stacktrace if name == \"$DEV\"" > "$I/events/rpm/rpm_resume/trigger" 2>/dev/null || true
    for ev in rpm_resume rpm_suspend; do echo 0 > "$I/events/rpm/$ev/enable"; done
    rmdir "$I"
    ;;
  *)
    echo "usage: $0 start|stop" >&2; exit 1 ;;
esac
