#!/usr/bin/env python3
# Idle power logger: every 2 s logs battery draw, dGPU runtime state and the top CPU consumers
# (CPU time used in that interval, in % of one core). Read-only, no root, never touches the NVIDIA driver.
#
#   python3 g14-idle-power-log.py 300 idle.txt     log 5 minutes (minimize the terminal, don't touch the laptop)
#
# Notes for reading the log: the battery reports a smoothed value that lags ~20-30 s behind real changes;
# a dGPU wake (runtime_status active) shows as +8-9 W for ~40 s.
import os, sys, time

DUR = float(sys.argv[1]) if len(sys.argv) > 1 else 300
OUT = sys.argv[2] if len(sys.argv) > 2 else "idle-power-log.txt"
INTERVAL = 2.0
BAT = next((f"/sys/class/power_supply/{b}" for b in sorted(os.listdir("/sys/class/power_supply"))
            if b.startswith("BAT")), "/sys/class/power_supply/BAT1")


def find_gpu():
    base = "/sys/bus/pci/devices"
    for d in sorted(os.listdir(base)):
        try:
            if open(f"{base}/{d}/vendor").read().strip() == "0x10de" and \
               open(f"{base}/{d}/class").read().strip().startswith("0x03"):
                return f"{base}/{d}/power/runtime_status"
        except OSError:
            pass
    return "/nonexistent"


GPU = find_gpu()
HZ = os.sysconf("SC_CLK_TCK")


def rd(p, d=""):
    try:
        with open(p) as f:
            return f.read().strip()
    except OSError:
        return d


def watts():
    try:
        return int(rd(f"{BAT}/current_now")) * int(rd(f"{BAT}/voltage_now")) / 1e12
    except ValueError:
        return float("nan")


def proc_times():
    t = {}
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        s = rd(f"/proc/{pid}/stat")
        if not s:
            continue
        r = s.rfind(")")
        name = s[s.find("(") + 1:r]
        f = s[r + 2:].split()
        t[pid] = (name, int(f[11]) + int(f[12]))
    return t


prev = proc_times()
end = time.monotonic() + DUR
with open(OUT, "w") as out:
    out.write("time      watts  gpu        top CPU (% of one core over interval)\n")
    while time.monotonic() < end:
        time.sleep(INTERVAL)
        cur = proc_times()
        deltas = []
        for pid, (name, tt) in cur.items():
            if pid in prev and prev[pid][0] == name:
                d = tt - prev[pid][1]
                if d > 0:
                    deltas.append((d, name, pid))
        prev = cur
        deltas.sort(reverse=True)
        top = "  ".join(f"{n}:{100.0 * d / HZ / INTERVAL:.0f}" for d, n, p in deltas[:4])
        out.write(f"{time.strftime('%H:%M:%S')}  {watts():5.1f}  {rd(GPU, 'off'):9}  {top}\n")
        out.flush()
