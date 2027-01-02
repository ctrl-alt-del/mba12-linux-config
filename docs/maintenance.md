# Post-install maintenance pass

This is the runbook for the maintenance pass done after the base install:
kernel and package updates, a visible GRUB menu, the native panel backlight,
boot-time trimming, Wi-Fi powersave, Firefox VA-API, zram/earlyoom and the
Timeshift baseline. It is deliberately **not** part of `install.sh` – distro
updates, snapshots and OOM policy are maintenance, not first-time setup.

The examples use placeholders. Do not commit real output containing a
username, home directory, hostname, filesystem UUID, Wi-Fi SSID or snapshot
identifier:

| Placeholder | Replace with |
| --- | --- |
| `<backup-dir>` | the repo's timestamped backup root, e.g. `/var/backups/mba12-linux-config/<timestamp>` |
| `<snapshot-name>` | a snapshot name printed by `timeshift --list` |
| `<kernel>` | the running kernel, e.g. `$(uname -r)` |
| `$HOME` | the desktop user's home directory (never hard-code it) |

## Before changing anything

1. Take a Timeshift snapshot (see [section 8](#8-timeshift-baseline-and-the-shim))
   or another backup you trust.
2. Run the offline checks:

   ```bash
   make check
   ```

3. Keep a second TTY available (`Ctrl+Alt+F2`) while changing the backlight
   or GRUB. A bad `acpi_backlight=` value can leave the panel dark.
4. Do the work from the desktop session, not over SSH: step 70 writes xfconf
   through the session bus.

## 1. Updates and the kernel

Snapshot first, then update:

```bash
sudo apt-get -o Acquire::ForceIPv4=true update
sudo apt-get -o Acquire::ForceIPv4=true full-upgrade
```

If `apt` cannot resolve the mirror, fix DNS/connectivity and retry; do not
continue with a half-fetched upgrade. When the kernel package changes, make
sure the out-of-tree Wi-Fi module was rebuilt:

```bash
dkms status | grep -i broadcom
sudo dkms autoinstall
```

Reboot when the upgrade is complete and verify:

```bash
uname -r
apt list --upgradable          # expect no upgradable packages
systemctl --failed             # expect no failed units
```

Keep the previous kernel installed until the new one has booted and Wi-Fi,
backlight and suspend have been checked.

## 2. Make the GRUB menu visible

A hidden/zero-second menu is convenient until a kernel parameter needs to be
removed. Set a short menu instead:

```bash
sudo sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=3/' /etc/default/grub
sudo sed -i 's/^GRUB_TIMEOUT_STYLE=.*/GRUB_TIMEOUT_STYLE=menu/' /etc/default/grub
sudo update-grub
```

Verify with `grep -E '^GRUB_TIMEOUT' /etc/default/grub`. If your file has no
`GRUB_TIMEOUT_STYLE` line, add one. Do not set the timeout to `0` while
experimenting with backlight parameters.

## 3. Panel and keyboard backlight

Step 40 already adds `acpi_backlight=native`, installs the keyboard-LED udev
rule and the suspend/resume hook. After the reboot:

```bash
cat /proc/cmdline | tr ' ' '\n' | grep acpi_backlight
ls /sys/class/backlight            # expect intel_backlight
cat /sys/class/backlight/intel_backlight/max_brightness
ls -l /sys/class/leds/smc::kbd_backlight/brightness
id -nG                            # expect video in the list
```

Make the desktop user a member of `video` once, then log out and back in:

```bash
sudo usermod -aG video "$USER"
```

Step 70 binds the keyboard-backlight keys to the helper installed by step 60
(`$HOME/.local/bin/kbd-backlight`). Verify:

```bash
xfconf-query -c xfce4-keyboard-shortcuts \
  -p /commands/custom/XF86KbdBrightnessUp
kbd-backlight get
```

The panel brightness keys are handled by `xfce4-power-manager`; the
`org.xfce.power.backlight-helper` policy action is `allow_active=yes`, so no
password prompt should appear. If the keys do nothing, run the helper
directly (`mba-bright up`, `mba-bright down`) to separate a key-binding
problem from a permission problem.

Recovery if the panel stays dark: at the GRUB menu press `e`, remove
`acpi_backlight=native` from the kernel line, boot, then:

```bash
sudo sed -i 's/ acpi_backlight=native//' /etc/default/grub
sudo update-grub
```

`acpi_backlight=vendor` is not correct for this machine (there is no
`apple_gmux` device).

## 4. Boot time: wait-online and casper

The two fixed delays worth removing are:

```bash
sudo systemctl disable --now NetworkManager-wait-online.service
sudo systemctl mask casper-md5check.service
```

`NetworkManager-wait-online` delays `network-online.target` and the graphical
target even when the desktop does not need the network to start.
`casper-md5check` is a live-installer check and fails on an installed system.

Verify:

```bash
systemctl is-enabled NetworkManager-wait-online.service   # disabled
systemctl is-enabled casper-md5check.service              # masked
systemd-analyze blame | head
systemd-analyze critical-chain graphical.target
```

Do not chase a large "kernel" time when the disk is LUKS-encrypted: the
passphrase prompt is counted in kernel time, so it is user input, not a
service regression. Compare userspace times and the graphical target instead.

### Autostart audit (2026-12-31)

Baseline on this MacBook Air:

```text
Startup finished in 16.199s (kernel) + 6.451s (userspace) = 22.650s
graphical.target reached after 6.166s in userspace.
user session: 307ms
```

The kernel time includes the LUKS passphrase prompt and firmware/initramfs,
not a service regression. The top blame entries `plocate-updatedb.service`
and `apt-daily-upgrade.service` are background timers and do not block the
graphical target. Step 70 now hides autostart entries that cannot do anything
useful on this hardware and removes a duplicate Clipman entry:

- `~/.config/autostart/nvidia-prime.desktop` → `Hidden=true` (Intel GPU only)
- `~/.config/autostart/xscreensaver.desktop` → `Hidden=true` (not installed;
  light-locker is the locker)
- `~/.config/autostart/xfce4-clipman-plugin-autostart.desktop` removed
  (`mba12-clipman.desktop` is the single Clipman starter)

Step 50 masks `ModemManager.service` because this MacBook Air has no
WWAN/modem hardware (verified with `mmcli -L`). Unmask and enable it if a USB
WWAN modem is ever attached. Other optional service trim still under review:
CUPS/Avahi/fwupd/thermald if their features are not needed.

## 5. Wi-Fi powersave

The driver-level setting can stay "on" even when the NetworkManager config
says otherwise, because a connection profile can override the global default.
Turn it off for the running link and make it persistent with a dispatcher:

```bash
IFACE="$(iw dev | awk '/Interface/ {print $2; exit}')"
sudo iw dev "$IFACE" set power_save off
iw dev "$IFACE" get power_save        # expect "Power save: off"
```

Create `/etc/NetworkManager/dispatcher.d/99-mba12-wifi-powersave`:

```sh
#!/bin/sh
# Managed by mba12-linux-config: keep wl powersave off after reconnects.
case "$2" in
  up|connectivity-change)
    iw dev "$1" set power_save off 2>/dev/null || true
    ;;
esac
```

Then `sudo chmod 0755` the file. Verify after a reconnect with
`iw dev "$IFACE" get power_save`. If powersave comes back, check the
per-connection value:

```bash
nmcli -f 802-11-wireless.powersave connection show
```

The global `wifi.powersave = 2` in
`/etc/NetworkManager/conf.d/99-mba12-wifi-powersave.conf` is not enough on
its own when a profile stores `0` (default); prefer the dispatcher for the
active link.

## 6. Firefox VA-API

The profile gets three prefs at the end of `user.js`:

```js
user_pref("media.ffmpeg.vaapi.enabled", true);
user_pref("gfx.x11-egl.force-enabled", true);
user_pref("widget.dmabuf.force-enabled", true);
```

Step 70 writes them if a profile exists. Restart Firefox completely, then
check:

```bash
vainfo | grep -i i965
grep vaapi "$HOME"/.mozilla/firefox/*/user.js
```

On Ivy Bridge the i965 driver is the one that initializes; iHD fails. Check
`about:support` → Media for the decoder in use. This pass verified that
`vainfo` exposes i965 and that the prefs are present; it did **not** benchmark
1080p CPU usage, so measure before claiming a win on a particular video.

## 7. zram and earlyoom

Step 50 now installs both configs. zram is RAM-backed, so the hibernate check
counts only disk swap (the helpers ignore `/dev/zram*`):

`/etc/default/zramswap`

```sh
ALGO=zstd
PERCENT=25
PRIORITY=100
```

`/etc/default/earlyoom`

```sh
EARLYOOM_ARGS="-m 5 -s 5"
```

Apply and verify:

```bash
sudo systemctl restart zramswap
zramctl
swapon --show
sudo systemctl enable --now earlyoom
systemctl status earlyoom --no-pager
```

On 8 GiB, 25 % gives roughly 1.9 GiB of compressed swap in front of the disk
swap; `-m 5 -s 5` asks earlyoom to act before the kernel OOM killer freezes
the desktop. Both are optional: if you prefer no zram, stop/disable
`zramswap` and restore the previous `/etc/default/zramswap`.

## 8. Timeshift baseline and the shim

Timeshift is the pre-upgrade safety net. Configure it from the GUI or with
`timeshift-gtk`; the important settings are:

- weekly snapshots, keep 3;
- snapshot the root filesystem, not `$HOME` (the Timeshift
  configuration used here excludes user data);
- snapshot device on the same disk is acceptable for rollback, but it does
  **not** survive disk failure. Keep a separate backup for real disasters.

Take a manual snapshot before a kernel/update pass:

```bash
sudo timeshift --create --comments "pre-maintenance" --tags O --yes --rsync
sudo timeshift --list
```

Timeshift writes `backup_device_uuid` and `parent_device_uuid` itself from the
block devices. Never paste those values into the repo; derive them at runtime
with `findmnt -no UUID /` if you must inspect them.

### The `--scripted` segfault

With Timeshift 25.12.x, `timeshift --create ... --scripted` can crash after
`Estimating system size...` with:

```text
GLib-GObject-CRITICAL: g_type_free_instance: assertion ... failed
Segmentation fault (core dumped)
```

The same create without `--scripted` succeeds, and a test with
`G_SLICE=always-malloc` also succeeds. This matches the upstream GLib
thread-pool race described in
[linuxmint/timeshift#530](https://github.com/linuxmint/timeshift/issues/530).
Two consequences:

1. A one-off manual snapshot should omit `--scripted` if it crashes.
2. The hourly cron uses `--scripted`, so install the shim below to force
   `always-malloc` for every CLI invocation.

The shim is kept at `config/timeshift/timeshift-shim`:

```bash
sudo install -Dm755 config/timeshift/timeshift-shim /usr/local/bin/timeshift
command -v timeshift          # /usr/local/bin/timeshift
timeshift --version
```

Do not edit `/etc/cron.d/timeshift-hourly` directly: Timeshift rewrites it on
create/delete. The stock line calls `timeshift --check --scripted`, and cron's
`PATH` resolves `/usr/local/bin` first. To remove the workaround:

```bash
sudo rm /usr/local/bin/timeshift
```

Then `timeshift` resolves to `/usr/bin/timeshift` again. This is a
workaround, not an upstream fix; remove it after Timeshift ships a fix and a
`--scripted` snapshot has been tested.

## 9. Housekeeping

```bash
# netplan's global file should not be world-readable
sudo chmod 0600 /etc/netplan/01-network-manager-all.yaml

# noatime on the root filesystem (less write amplification on the SSD)
sudo sed -i 's|errors=remount-ro|errors=remount-ro,noatime|' /etc/fstab
sudo mount -o remount,noatime /
findmnt -no OPTIONS /
```

The empty login keyring can be moved aside if `gkr-pam` keeps logging
"couldn't unlock the login keyring":

```bash
mv "$HOME/.local/share/keyrings/login.keyring" \
   "$HOME/.local/share/keyrings/login.keyring.bak"
```

This loses any secrets stored in that keyring; back it up first. On this
machine the residual message came from the lightdm greeter session, not from
the desktop user, so it is cosmetic unless it produces a prompt. Prefer
`seahorse` or the PAM/keyring reset flow over deleting a populated keyring.

## 10. Verification checklist

```bash
uname -r
cat /proc/cmdline
ls /sys/class/backlight
iw dev "$(iw dev | awk '/Interface/ {print $2; exit}')" get power_save
zramctl
systemctl is-active earlyoom tlp mbpfan
timeshift --list
apt list --upgradable
systemctl --failed
```

Expected: current kernel, `acpi_backlight=native` in the command line,
`intel_backlight`, `Power save: off`, a zram device with zstd, earlyoom/TLP/
mbpfan active, at least one Timeshift snapshot, no upgradable packages and no
failed units.

## 11. Rollback

| Change | Undo |
| --- | --- |
| GRUB timeout | restore `/etc/default/grub` from `<backup-dir>` or set `GRUB_TIMEOUT=0` + `GRUB_TIMEOUT_STYLE=hidden`, then `sudo update-grub` |
| `acpi_backlight=native` | remove it from `GRUB_CMDLINE_LINUX_DEFAULT`, `sudo update-grub`, reboot |
| wait-online disabled | `sudo systemctl enable --now NetworkManager-wait-online.service` |
| casper masked | `sudo systemctl unmask casper-md5check.service` |
| Wi-Fi dispatcher | remove `/etc/NetworkManager/dispatcher.d/99-mba12-wifi-powersave` |
| Firefox VA-API | remove the three `user_pref` lines from `user.js` |
| zram | restore the previous `/etc/default/zramswap`; `sudo systemctl disable --now zramswap` |
| earlyoom | `sudo systemctl disable --now earlyoom`; remove `/etc/default/earlyoom` |
| Timeshift shim | `sudo rm /usr/local/bin/timeshift` |
| noatime | remove `,noatime` from `/etc/fstab`; `sudo mount -o remount /` |
| netplan mode | `sudo chmod 0644 /etc/netplan/01-network-manager-all.yaml` (the warning returns) |

For files installed by the repo itself, use the rollback list in
[docs/install.md](install.md). For a bad update, boot the previous kernel from
the GRUB menu or restore a Timeshift snapshot.

## 12. Lessons learned and residual notes

- The white screen was the legacy/CSM boot path; the EFI migration fixed it.
  If the boot mode changes again, update the `Boot` row in `README.md`, the
  storage table in `docs/hardware.md`, the status in `docs/boot.md` and the
  white-screen row in `docs/troubleshooting.md` together.
- Keep PII out of the repo: use placeholders rather than real usernames, home
  directories, hostnames, UUIDs, SSIDs, snapshots, coordinates, install
  timestamps or upstream topology. The regulatory-domain example is `XX`, not
  a real country code.
- The local and upstream histories were unrelated. The safe reconciliation is
  to replay only the local commits onto `origin/main`, verify with
  `git range-diff` and `make check`, and never force-push; keep a local backup
  until the result is verified.
- The `gkr-pam` message came from the greeter session, not from the desktop
  user; do not reset a populated keyring to silence a cosmetic line.
- Load temperatures on this 17 W Ivy Bridge are high by modern standards; the
  fan ramps and TLP/mbpfan are working. If noise matters more than peak
  performance, use `mba-power saver` (`mba-power performance` goes the other
  way); the governor belongs to the profile helper, not to TLP.
- The F1/F2 and F5/F6 key **presses** were not physically exercised; the
  sysfs write, helper and xfconf bindings were verified. Test the keys after
  the next login and bind `mba-bright` manually if the panel keys do not
  arrive as `XF86MonBrightnessUp`/`Down`.
- VA-API was verified with `vainfo` and the prefs, not with a 1080p CPU
  measurement.
- The Timeshift shim is a local workaround; re-check it after a Timeshift
  upgrade.
