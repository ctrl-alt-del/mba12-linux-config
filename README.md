# mba12-linux-config

Reproducible setup for **Linux Mint 22.3 Xfce on a MacBook Air 11" (Mid-2012,
`MacBookAir5,2`)** — the small fixes that make an unmodified Mint install
behave like it was meant for this chassis, plus a few sane dotfiles.

Everything was written against the real machine; the numbers below were read
from it, not from a spec sheet.

| Component | This machine |
| --- | --- |
| Model | `MacBookAir5,2` (11", Mid-2012) |
| CPU | Intel Core i5-3427U (2C/4T, 1.8–2.8 GHz, Ivy Bridge) |
| RAM | 8 GiB (7849 MiB visible) |
| GPU | Intel HD Graphics 4000 (i915) |
| Display | 1440×900, 11.6" |
| Wi-Fi | Broadcom BCM43224 `[14e4:4353]` → `wl` (broadcom-sta-dkms), 5 GHz preferred |
| Bluetooth | Apple BCM2046B1 `[05ac:821f]` → `hci0` |
| Audio | Cirrus Logic CS4206 (snd_hda_codec_cirrus) |
| Trackpad | `bcm5974` (USB) |
| Keyboard | `hid_apple` (USB) |
| Webcam | FaceTime HD `[05ac:8510]`, uvcvideo |
| Storage | 2 TB SATA SSD, LUKS → LVM: `vgmint/root` ext4 + 1.9 GiB swap |
| Boot | UEFI, separate `/boot` ext4 + ESP (migration in [docs/boot.md](docs/boot.md)) |
| Kernel | 7.0.0-44-generic (at the time of writing) |
| Battery | 47.5 Wh of 53.2 Wh design (health from `mba-battery status`) |

## Quick start

```bash
./install.sh               # dry run: prints every planned change, touches nothing
./install.sh --list        # what each step does
sudo ./install.sh --apply  # do it (backs up every file it replaces)
sudo reboot                # needed for the backlight kernel parameter
# log out and back in      # needed for the Xorg touchpad settings
bash scripts/90-verify.sh  # read-only checks after the reboot
```

`make check` runs the offline test suite (syntax, shellcheck when installed,
and a sandboxed dry run with a `sudo` shim that fails if dry run escalates).

The post-install maintenance pass (updates, Timeshift baseline/workaround,
zram and earlyoom) is a separate runbook: [docs/maintenance.md](docs/maintenance.md).

## What it changes

| Step | Effect | Reboot? |
| --- | --- | --- |
| `00-preflight` | Confirms model/distro/root; prints current state | – |
| `10-packages` | Adds `tlp`, `mbpfan`, `brightnessctl`, `zram-tools`, `gammastep`, `xprintidle`, `xinput`, `wmctrl`, `rofi`, `git`, `tmux`, `vim`, `jq`, `ripgrep`, `fzf`, `smartmontools`, `light-locker`…; adds Sublime HQ's apt repo and `sublime-text`/`sublime-merge` | – |
| `20-wifi` | Pins BCM43224 to `wl`, blacklists `brcmsmac`/`bcma`/`ssb`, disables NM Wi-Fi powersave | – |
| `30-input` | Writes `options hid_apple fnmode=1`, rebuilds the initramfs when the option is missing, applies it to the running kernel | on the next boot |
| `35-ime` | fcitx5 + Pinyin (`fcitx5-chinese-addons`), GTK2/3/4 and Qt5/6 frontends, `im-config` selection and a seeded Pinyin profile | logout |
| `40-display` | Adds `acpi_backlight=native` (this machine only exposes the 15-step ACPI backlight), udev permissions for the keyboard backlight, sleep/resume restore hook | yes |
| `45-xorg` | Persists libinput touchpad tuning; installs a TearFree drop-in (no-op on this Xorg stack, see `docs/desktop.md`) | re-login |
| `50-power` | TLP profile (Wi-Fi powersave off), UPower critical-battery backstop, lid-wake guard, AC-unplug lid guard, `mba-power` CPU profiles, mbpfan curve, sysctl, zram 25% zstd, earlyoom, fstrim; hibernate **only** if swap ≥ RAM | – |
| `60-dotfiles` | Symlinks `.bashrc`/`.bash_aliases`/`.inputrc`/`.profile`/`.gitconfig`/`.tmux.conf`/`.vimrc`/`.face` (lock-screen avatar) and `.config/rofi`, installs `mba-bright`, `kbd-backlight`, `kbd-backlight-idle`, `mba-config`, `mba-volume`, `mba-osd`, `mba-rofi`, `mba-rofi-keys`, `mba-power`, `mba-battery`, `mba-display-wake` into `~/.local/bin` | – |
| `70-desktop` | Idle/DPMS policy, lid suspends on battery and locks on AC (stays awake), lock screen via `light-locker`/LightDM `slick-greeter` (same UI as cold-boot login; `xfce4-screensaver` disabled; `mba-display-wake` recovers the display after unlock), removable drives not auto-mounted (encrypted SD would prompt over the lock screen), Mac-style shortcuts (show-windows/app-launcher keys open rofi; Super+Space opens rofi; Super+Shift+P picks the power profile), 96 DPI (stock), Firefox VA-API + XInput2 pixel scrolling, clock-based night light, F1/F2/F5/F6/F10–F12 keys with a centred HUD | re-login |
| `90-verify` | Post-install checks with actionable hints | – |

User settings (step 70) are written through the running session's D-Bus, so
run the installer from the desktop session, not over SSH without a session.

## Safety model

- **Dry run by default.** `./install.sh` prints a plan; only `--apply` writes.
- **No destructive commands.** Replaced system files go to
  `/var/backups/mba12-linux-config/<timestamp>/…`, replaced dotfiles to
  `~/.dotfiles-backup-<timestamp>/…`; nothing is deleted.
- **No silent driver swap.** If the machine were on `brcmsmac` instead of
  `wl`, step 20 prints manual commands rather than risking a DKMS build that
  could leave the laptop without Wi-Fi.
- **Hibernate is refused, not half-configured.** Swap here is 1.9 GiB against
  7.8 GiB of RAM; the kernel cannot write a full image, so the resume config
  is skipped until the swap LV is grown (`docs/power.md`).
- **Idempotent.** Re-running `--apply` says `unchanged:` and does nothing.

## Layout

```
install.sh              entry point (dry run unless --apply)
lib/common.sh           logging, backups, idempotent file installs, facts
scripts/00..90          one concern per step, run in order
scripts/wifi-ab.sh      manual A/B recipe for the two Wi-Fi drivers (root)
config/                 static files installed into /etc, /usr/lib, udev
dotfiles/               files symlinked into $HOME
bin/                    helper commands (mba-bright, kbd-backlight, kbd-backlight-idle, mba-config, mba-power, mba-battery)
libexec/                root helpers (mba12-power: CPU profile applier)
docs/                   hardware, wifi, ime, desktop, backlight, power, install, maintenance, troubleshooting
tests/run.sh            offline checks used by CI
```

## Known limitations

- Wi-Fi speed here is dominated by the band, not the driver: 2.4 GHz channel 2
  is heavily congested (≈50 % bad FCS, 30 ms+ latency spikes), while 5 GHz
  reaches ~1 ms RTT and <1 % errors. Keep the 5 GHz profile's
  `connection.autoconnect-priority` above its 2.4 GHz twin; `docs/wifi.md` has
  the numbers and the A/B harness.
- The upstream WAN is the bottleneck at 13–20 Mbps, so Wi-Fi benchmarks
  mostly measure the WAN, not the radio.
- `intel_backlight` only appears after a reboot with `acpi_backlight=native`.
  If your panel stays dark at boot, remove the parameter from
  `/etc/default/grub` and run `sudo update-grub` (see `docs/backlight.md`).
- Default `fnmode=1` makes the top row media keys first (brightness, keyboard
  backlight, volume) with Fn for F1–F12. Set `FNMODE=2` for F-keys primary, or
  `FNMODE=3` for the kernel's auto mode.
- Hibernate needs a larger swap LV; the LVM commands are in `docs/power.md`.
- UPower's stock hybrid-sleep action cannot work with this swap; the critical
  battery action is a clean shutdown at 5 % (`docs/power.md`).
- The battery has no charge limit under Linux: mainline `applesmc` cannot
  write the SMC `BCLM` key, so `mba-battery care` can only remind you to
  unplug at 80 % (`docs/power.md`).
- Closing the lid while the Air is already asleep wakes it through `LID0`;
  the sleep hook re-suspends a few seconds later. Without it the machine runs
  with the lid shut and the panel off (`docs/power.md`).
- `mbpfan` is optional and is only configured if the package is available.
- The Xorg touchpad settings need a logout, not just a logoff of the app; the
  live `xinput` values apply immediately. TearFree is installed but this Xorg
  stack logs `Option "TearFree" is not used`; do not rely on it for tearing.
- Step 70 installs a user-level Firefox desktop entry with
  `MOZ_USE_XINPUT2=1`; that is what makes two-finger scrolling pixel-precise.
  Restart Firefox after step 70 (no logout needed for this part).
- Night light is clock-based (20:00–07:00) and never performs a location
  lookup; override the window with `NIGHT_START`/`NIGHT_END` in its autostart
  `Exec=` (`docs/desktop.md`).
- `install.sh` does not migrate the boot mode; the optional EFI migration in
  [docs/boot.md](docs/boot.md) is explicit, and the repo still works with the
  legacy-BIOS layout.

## Docs

- [docs/install.md](docs/install.md) — apply, verify, roll back
- [docs/hardware.md](docs/hardware.md) — what Linux sees, driver map, thermals
- [docs/boot.md](docs/boot.md) — the pre-LUKS white screen, EFI migration, rollback
- [docs/wifi.md](docs/wifi.md) — BCM43224, `wl` vs `brcmsmac` measured, 2.4 vs 5 GHz, kernel upgrades
- [docs/ime.md](docs/ime.md) — fcitx5 + Pinyin, trigger keys, troubleshooting
- [docs/desktop.md](docs/desktop.md) — idle policy, screen locking, touchpad, shortcuts, VA-API, night light
- [docs/touchpad-tuning.md](docs/touchpad-tuning.md) — pointer/scroll curve rationale, units, Firefox XInput2
- [docs/terminal.md](docs/terminal.md) — bash history search, prompt, fzf, tmux
- [docs/opencode.md](docs/opencode.md) — OpenCode v2: package names, native install, PATH, completions
- [docs/backlight.md](docs/backlight.md) — panel and keyboard backlight
- [docs/power.md](docs/power.md) — TLP, CPU profiles, lid/suspend, battery care, critical battery, fan curve, zram, earlyoom, hibernate
- [docs/maintenance.md](docs/maintenance.md) — post-install updates, Timeshift shim, rollback
- [docs/troubleshooting.md](docs/troubleshooting.md) — symptom → fix index
