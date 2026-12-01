# ASUS ROG Zephyrus G14 (GA403WR) on Ubuntu 26.04

Working notes, scripts and measurements for the ASUS ROG Zephyrus G14 GA403WR (late 2025 / early 2026: AMD Ryzen AI 9
HX 370 with Radeon 890M iGPU, NVIDIA RTX 5070 Ti Laptop dGPU, MediaTek MT7925 Wi-Fi 7 + Bluetooth, 2880x1800 120 Hz
panel). Written so the next person (or the next session) can pick up without re-deriving anything: what is installed,
why, what was measured, and what is still open. Measurements were taken on this machine on the dates given.

Paths such as the dGPU PCI address (`0000:64:00.0`) may differ on another unit; the scripts detect them.

## Current state (2026-12-01, fresh Ubuntu 26.04.1)

The machine was reinstalled with Ubuntu 26.04.1 LTS (kernel 7.0, GNOME 50 Wayland). The goal was a **minimal** setup:
only what is measured to be needed. Everything from the Ubuntu 24.04 era that 26.04 already handles was removed from
this repo (git history has it, see "Removed" at the end).

| Area | State | How |
|---|---|---|
| NVIDIA driver | `nvidia-driver-580-open` (580.178) from apt | `sudo apt install nvidia-driver-580-open` |
| GPU mode | permanently Hybrid, dGPU powers off via runtime D3 | firmware `dgpu_disable=0`, no supergfxctl |
| Idle power on battery | **5.5-5.9 W** (60 Hz, keyboard backlight off, dGPU asleep) | see "Power" |
| Refresh rate | 60 Hz on battery, 120 Hz on AC, automatic | `configs/power/install.sh` (user services) |
| Keyboard colour | follows battery charge, red -> yellow -> green, continuous | same service, via asusctl |
| Panel monitor | Vitals 86 with GPU sensor through a power-safe `nvidia-smi` wrapper | `configs/gnome/` |
| asusctl / ROG Control Center | 6.5.0 via Homebrew, profile switching handed to Ubuntu's power menu | see "asusctl" |
| Wi-Fi / Bluetooth | stock 26.04 firmware, no workarounds active | fixes kept as troubleshooting |

## Quick setup on a fresh 26.04

```bash
# 1) dGPU on (only if lspci shows no NVIDIA device: the firmware setting survives reinstalls)
cat /sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value   # 1 = off
echo 0 | sudo tee /sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value
sudo reboot

# 2) NVIDIA driver (Secure Boot: Ubuntu's modules are pre-signed, no MOK needed)
sudo apt install nvidia-driver-580-open && sudo reboot

# 3) refresh-rate mapping + Power Saver at login (no root)
bash configs/power/install.sh

# 3b) asusctl (see "asusctl"), then hand profiles back to the power menu
sudo bash configs/asusctl/asusd-defer-to-ppd.sh

# 4) Vitals: install the extension, log out/in once, then
sudo bash configs/gnome/install-nvidia-smi-powersafe.sh
bash configs/gnome/vitals-setup.sh        # applies the N/A patch; log out/in again

# 5) verify (on battery, idle, 1-2 min)
bash configs/power/g14-dgpu-sleep-check.sh   # want: status=suspended power_state=D3cold, Video Memory: Off
```

Do **not** install the `.run` driver from nvidia.com: Secure Boot is on (unsigned module), kernel updates would break
it, and it fights apt. Ubuntu's packages are signed and rebuilt per kernel.

Vitals has no apt package on 26.04: download the GNOME 50 build from extensions.gnome.org
(`https://extensions.gnome.org/extension-info/?uuid=Vitals@CoreCoding.com&shell_version=50` gives the download URL),
`gnome-extensions install --force <zip>`, add it to `org.gnome.shell enabled-extensions`, log out/in. On Wayland a
newly installed extension is invisible to `gnome-extensions` until the next login, so `vitals-setup.sh` fails before that.

## Power

### Measurements (2026-12-01, battery, idle desktop, brightness 80 %)

| Change | Draw |
|---|---|
| Vitals GPU sensor with the stock `nvidia-smi` (polls every 5 s, dGPU never sleeps) | 18-19 W |
| Sensor through the power-safe wrapper, dGPU in D3cold, 120 Hz | ~8.5 W |
| 60 Hz instead of 120 Hz | ~7 W (-1.5 W) |
| CPU boost off (`/sys/devices/system/cpu/cpufreq/boost=0`) | no measurable change, so not used |
| Keyboard backlight off (was 3/3) | 5.9 W, later 5.5 W (-1 W) |
| Remaining: dGPU wakes on every 1 % battery step (NVIDIA bug, below) | ~+2 W average while it happens |

The battery's `current_now` is smoothed by the firmware: changes show up 20-30 s late and flattened. Measure over
minutes, not single readings, and keep brightness fixed. A terminal with Claude Code open costs measurably by itself
(terminal + GNOME Shell redraw), so minimize it while logging.

Tools (all read-only):

- `configs/power/g14-dgpu-sleep-check.sh [--watch]`: dGPU runtime PM state, battery draw, processes holding
  `/dev/nvidia*`. Never calls `nvidia-smi`.
- `configs/power/g14-idle-power-log.py <seconds> <file>`: every 2 s the draw, dGPU state and top CPU consumers.
  Spikes with `active` in the gpu column are dGPU wakes.
- `configs/power/g14-dgpu-wake-trace.sh start|stop` (root): ftrace of dGPU runtime resumes with kernel stack, names
  the waker. Use it to check whether a new NVIDIA driver fixed the NVPCF wake.

### What runs, and what deliberately does not

- **power-profiles-daemon** (Ubuntu's power menu) is the only profile selector. It sets `platform_profile`
  (`quiet` / `balanced` / `performance`) and CPU EPP itself on kernel 7.0. Nothing else may write those (see asusctl).
- **`g14-power-mode.sh`** (user services from `configs/power/install.sh`) does three things: refresh rate follows
  AC/battery (`watch`, re-applied after suspend), the keyboard colour follows the battery charge (same loop), and
  Power Saver is selected at every login (`startup`). `status` prints the state. Log:
  `~/.local/state/g14-power/apply.log`, only real changes and errors.
- **Keyboard colour:** hue 0 -> 120 (red `ff0000` at 0 %, yellow `ffff00` at 50 %, green `00ff00` at 100 %),
  continuous, the same while charging; battery status `Full` / `Not charging` (charge limit reached) is green. Read
  from sysfs every 5 s without forks, `asusctl aura effect static -c RRGGBB` only when the colour changes (about once
  per percent) and after resume. Only the colour is set: the backlight level stays manual and an off backlight stays
  off (verified). The GA403WR firmware has no charge-level effect of its own (asusd's `aura_support.ron`: Static,
  Breathe, RainbowCycle, RainbowWave, Pulse); the Windows effect was computed by software too.
  `G14_KBD_CHARGE_COLOUR=0` turns it off, `g14-power-mode.sh kbd` sets it once.
- **No supergfxctl.** Staying in Hybrid needs no mode switching; runtime D3 turns the dGPU off. Integrated mode
  (dGPU off the bus) measured no better (11 W vs 10 W in Sep 2026) and costs a logout per switch.
- **No root helpers.** Ubuntu's nvidia package sets `power/control=auto` for the dGPU
  (`/usr/lib/udev/rules.d/71-nvidia.rules`); CPU boost made no difference.
- **nvidia-powerd** is shipped *and enabled* by Ubuntu 26.04's driver package (on 24.04 it had to be installed by
  hand). It gives the dGPU Dynamic Boost (80 W base TGP -> 100-110 W) but only in the `performance` profile. It is
  not what wakes the dGPU (traced, see below), so it stays on.

### What keeps the dGPU awake

1. **Anything calling `nvidia-smi` or opening the GPU for work**: Vitals' GPU sensor, `nvtop`, a loop in a terminal.
   One call keeps it in D0 for ~20 s. Fix for Vitals: the wrapper in `configs/gnome/` answers looping queries from
   sysfs while the GPU sleeps and rate-limits real queries while it is awake. `holders:` in the sleep check lists
   processes with `/dev/nvidia*` open; GNOME Shell and a terminal are normal there (open handles do not block
   runtime D3 in fine-grained mode, only work does).
2. **HDMI monitor**: the HDMI port is wired to the dGPU, it cannot sleep with HDMI connected. USB-C/DP outputs are
   on the iGPU.
3. **NVPCF notify on every 1 % battery step** (open issue, below).

Per-app dGPU use needs no logout: *Launch using Discrete Graphics Card* in the app grid, or
`__NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia <program>`.

## Open issues

### dGPU wakes for ~20 s on every 1 % of battery discharge (NVIDIA driver bug)

Found 2026-12-01 with `g14-dgpu-wake-trace.sh`: the waker is a kernel worker, stack

```
acpi_ev_notify_dispatch -> nv_acpi_nvpcf_event -> rm_acpi_nvpcf_notify -> os_ref_dynamic_power -> rpm_resume
```

The firmware sends an ACPI notify to the NVPCF (Dynamic Boost platform) device whenever the battery percentage
changes; the driver resumes the whole GPU to handle it. Wake times matched upower's percentage steps exactly
(constant 29 s offset, 4 of 4). Each wake is ~+8-9 W for ~40 s as seen by the battery, about +2 W average at idle,
and it shortens the time to the next step. Not seen on AC (no discharge). Stopping nvidia-powerd does not help
(reported upstream).

- Upstream: [NVIDIA/open-gpu-kernel-modules#1300](https://github.com/NVIDIA/open-gpu-kernel-modules/issues/1300).
  NVIDIA (2026-11-02): fix "incorporated in the driver and will be included in a future release", internal bug
  4084236. Reported on 595/610/615; 580.178 is affected too (our trace).
- Community patch [PR #1299](https://github.com/NVIDIA/open-gpu-kernel-modules/pull/1299) defers the notify until
  the next real wake (~95 lines, reported working on GA403UV/GA605); not merged. ACPI table override is not an option
  here: Secure Boot lockdown blocks it.
- **Decision: wait for NVIDIA's release.** After each NVIDIA driver update, run the wake trace across a 1 % battery
  step on battery; no `nv_acpi_nvpcf_event` stack = fixed.

### asusctl via Homebrew

G-Helper-like control (keyboard backlight + timeout on battery, fan curves, battery charge limit, CPU/GPU power
limits) comes from asusctl + ROG Control Center. The kernel already exposes everything through `asus-armoury`
(`/sys/class/firmware-attributes/asus-armoury/attributes/`: `ppt_pl1_spl`, `ppt_pl2_sppt`, `ppt_pl3_fppt`, `nv_tgp`,
`nv_dynamic_boost`, `nv_temp_target`, `panel_overdrive`, `charge_mode`, ...), hwmon `asus_custom_fan_curve`,
`asus::kbd_backlight` and `BAT1/charge_control_end_threshold`; asusd is the most mature front end.

The documented route for 26.04 is Homebrew
([OpenGamingCollective asusctl, Ubuntu page](https://opengamingcollective.github.io/asusctl/distributions/ubuntu.html)).
The casks (`ublue-os/tap`: `asusctl-linux`, `rog-control-center-linux`, asusctl 6.5.0, binaries prebuilt by
`daegalus/linux-app-builds`) put asusd in `/opt/ublue-asusctl`, units in `/etc/systemd/system`, the GUI in `~`.
`brew uninstall --cask` removes all of it.

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
echo 'eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"' >> ~/.bashrc && eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
brew tap ublue-os/tap
brew install --cask asusctl-linux rog-control-center-linux
sudo systemctl enable --now asusd.service asus-shutdown.service
sudo udevadm control --reload && sudo udevadm trigger
```

Then keep power-profiles-daemon in charge: `sudo bash configs/asusctl/asusd-defer-to-ppd.sh` (`--check` first).
asusd's defaults are `change_platform_profile_on_ac/on_battery: true` (Performance on AC, Quiet on battery) and
`platform_profile_linked_epp: true`; running that next to power-profiles-daemon races over `platform_profile` and
EPP (asusctl docs). The script sets all three to `false` with asusd stopped (it rewrites its config on exit).

Installed and working since 2026-12-01: `asusctl info` reports board GA403WR, `aura_support.ron` knows the GA403WR
(keyboard power zone, basic modes), the keyboard colour is driven by `g14-power-mode.sh`. Fan curves and charge limit
are not configured yet. On 26.04 `asusctl` lives in `/home/linuxbrew/.linuxbrew/bin` (not in systemd's user PATH;
the script falls back to that path). Updates come with `brew upgrade --cask`, not apt.

### Bluetooth headset microphone on 26.04 (not re-tested)

On 24.04 the headset microphone worked once per connection (PipeWire issue
[#5506](https://gitlab.freedesktop.org/pipewire/pipewire/-/issues/5506), present up to at least 1.6.9; analysis in
[diagnostics/bt-msbc-esco-mt7925-2026-10-02.md](diagnostics/bt-msbc-esco-mt7925-2026-10-02.md)). 26.04 ships
PipeWire 1.6.2 and WirePlumber 0.5.13, so the bug is expected to be back. `install-spa-bluez5-fix.sh` only knows the
1.0.5 tarball: it needs the 1.6.2 tarball + checksum in `KNOWN_TARBALLS`, and the patch in `pipewire-hfp-atbcc-fix/`
checked against 1.6.2 (the original fix in abrus861/pipewire-hfp-atbcc-fix targets current PipeWire). The 24.04
WirePlumber 0.4 autoswitch override was removed; 0.5 has its own `bluetooth.autoswitch-to-headset-profile`, untested
with HDMI as default output. Test with `bt-headset-mic-test.sh -n 8` before changing anything.

Still valid: `import-bt-linkkey.sh` (one pairing for Windows and Linux, dual boot), and the "connected but missing
from Sound" fix: `bluetoothctl connect <MAC>`.

## Troubleshooting kept from 24.04 (not active)

**MT7925 Wi-Fi drops / rate collapse.** 26.04 ships MT7925 firmware build 20260605 (Wi-Fi and BT); no problems seen
yet, Wi-Fi power save is on (Ubuntu default). If it comes back, in this order:

```bash
bash configs/mt76-pm-fix/apply-mt7925-upstream-firmware.sh --check   # loaded vs packaged vs override
sudo bash configs/mt76-pm-fix/apply-mt7925-upstream-firmware.sh      # pin upstream tag 20260916 (build 20260813); --revert
sudo bash configs/mt76-pm-fix/apply-mt7925-aspm-off.sh               # last resort: ASPM off, NM powersave off
bash configs/mt76-pm-fix/recover-wifi.sh --reconnect-only            # or --full-reload, no reboot
```

An override in `/lib/firmware/updates/` beats the package forever; `--revert` once the package catches up.
`configs/NetworkManager/wifi-powersave-off.conf` was the 24.04 stability setting; it costs power, use only with
Wi-Fi problems.

**Random hard freeze (`hw_done or flip_done timed out`).** On 24.04 a Sep 2026 `linux-firmware` update downgraded the
Radeon 890M DMUB firmware to `0x09000D00` and froze the machine
([diagnostics/amdgpu-dmcub-freeze-2026-09-14.md](diagnostics/amdgpu-dmcub-freeze-2026-09-14.md)). 26.04 loads
`0x09003F00`, newer than the known-good `0x09002C01`, so the pin script was removed. Check after firmware updates:
`journalctl -k -b | grep -i "DMUB hardware initialized"`. If it drops below `0x09002C01` again, restore
`configs/amdgpu/amdgpu-dmub-fix.sh` from git history (commit `a709091`).

## Removed (Ubuntu 24.04 era, in git history)

- supergfxctl integration, Integrated/Hybrid switching with logouts, GPU policy file, desktop notifications
- root helpers + sudoers rules for CPU boost/EPP/governor and dGPU runtime PM (`configs/power/root/`)
- `nvidia-dynamic-boost/` (26.04's package installs and enables nvidia-powerd)
- `configs/grub/grub` (`nvidia-drm.modeset=1` is the default now; it also overwrote `/etc/default/grub` wholesale).
  For dual boot the GRUB menu is hidden on 26.04 (`GRUB_TIMEOUT_STYLE=hidden`); Windows is reachable through the
  firmware boot menu.
- `configs/cirrus/` (speaker firmware ships in `linux-firmware`, `Calibration applied` in the kernel log)
- `configs/amdgpu/amdgpu-dmub-fix.sh` (see freeze note above)
- WirePlumber 0.4 Bluetooth autoswitch override, `revert-to-stock-oem.sh` (installed 24.04 OEM kernels)

## License

GPL-3.0, see [LICENSE](LICENSE). No warranty; read each script before running it with `sudo`.
