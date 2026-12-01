# Notes for Claude sessions in this repo

The README is the source of truth for what is installed, what was measured and what is open. Read its
"Current state" and "Open issues" first. This file is about how to work here.

## Machine and setup

- ASUS ROG Zephyrus G14 GA403WR, Ubuntu 26.04.1, kernel 7.0, GNOME 50 Wayland, Secure Boot on, dual boot with
  Windows (BitLocker).
- Minimal setup on purpose. Add something only when a measurement or a reproducible problem calls for it. Don't
  bring back 24.04 workarounds from git history by default; check whether 26.04 still needs them (read-only
  `--check` first).

## Working with the user

- Measure, don't assume (power: `g14-idle-power-log.py`, one setting at a time, minutes not single readings). When
  the user reports a past measurement, take it as given.
- When asked to review or "discuss first", report findings and change nothing.
- `sudo` needs a password and fails from the `!` prompt ("a terminal is required"). Give commands with `pkexec`
  (GNOME password dialog) for `!`, or plain `sudo` for the user's own terminal. Interactive installers (apt with
  prompts, Homebrew) belong in the user's terminal.
- Long one-line commands get wrapped when the user copies them and break (`sh: Syntax error: newline unexpected`).
  Put multi-step root actions in a small script and give one `pkexec bash /path/script.sh` line: a single path
  survives wrapping.
- Commit or push only when asked.

## Traps seen here

- Never run `nvidia-smi` (or anything that opens the GPU for work) in a power investigation: one call keeps the dGPU
  in D0 for ~20 s. Read `/sys/bus/pci/devices/0000:64:00.0/power/runtime_status` instead. Vitals' GPU sensor must go
  through `/usr/local/bin/nvidia-smi` (the wrapper).
- The firmware attribute `dgpu_disable` persists across reinstalls; with `1` the NVIDIA GPU is not on the PCI bus
  and `ubuntu-drivers` finds nothing. Sysfs path ends in `/current_value`.
- On Wayland, newly installed GNOME extensions only appear after a logout; extension code (and the Vitals N/A patch)
  also loads once per session.
- The battery's draw reading lags 20-30 s and is smoothed; a GPU wake shows up as a slow ramp to 16-17 W.
- Keyboard backlight (`asus::kbd_backlight`) at full brightness costs ~1 W; check it before hunting deeper.
