# Install, verify, roll back

## Requirements

- Linux Mint 22.x on `MacBookAir5,2` (the scripts warn and continue on other
  machines in dry run; apply mode refuses unless `MBA_FORCE=1`).
- `sudo` access. Apply mode re-executes itself through `sudo`.
- Network access for step 10 (apt). Everything else works offline.

## 1. Review

```bash
./install.sh            # full plan
./install.sh --only display   # plan one step
make check              # syntax + shellcheck + sandboxed dry run
```

The dry run diffs `/etc/default/grub` in place and prints every file it would
write. Nothing is created under `$HOME` or `/etc`.

## 2. Apply

```bash
sudo ./install.sh --apply
# or, step by step:
sudo ./install.sh --apply --only packages,wifi
sudo ./install.sh --apply --only display,xorg,power,dotfiles,desktop
sudo ./install.sh --apply --only ime
```

Step order matters for `packages` (TLP/mbpfan must exist before `power`) and
for `dotfiles` before `desktop` (the idle helper lives in `~/.local/bin`);
`install.sh` runs the canonical order when `--only` is omitted.

Aliases exist for the newer steps: `--only touchpad` and `--only tearfree`
map to `45-xorg`; `--only shortcuts` and `--only firefox` map to
`70-desktop`.

## 3. Reboot

Step 40 adds `acpi_backlight=native` to the kernel command line and runs
`update-grub`; without a reboot the panel still has 15 coarse steps.

Step 30 writes `options hid_apple fnmode=1`, adds it to the initramfs (and
rebuilds the image when the option is missing — the module is loaded from the
initramfs for the LUKS passphrase) and patches the running kernel. A reboot
is still the reliable path.

## 3b. Log out and back in

The Xorg drop-ins from step 45 (touchpad, plus the TearFree file that this
stack logs as "not used") are read at X start; the `xinput` values apply live
but the persistent touchpad curve needs a fresh session.
Step 70's `xfconf` settings apply immediately; its autostart entries start at
the next login.

## 4. Verify

```bash
bash scripts/90-verify.sh        # read-only, exits 0 with warnings-only
MBA_STRICT=1 bash scripts/90-verify.sh   # non-zero if any check fails
mba-config status                # same checks, ad-hoc
```

Expected after the reboot: `intel_backlight` in `/sys/class/backlight`,
`wl` still active, `tlp`/`mbpfan` active, `smc::kbd_backlight` writable by
your user, `DPMS enabled` in the power-manager check, the Firefox `user.js`
containing the VA-API prefs, and the user-level Firefox desktop entry with
`MOZ_USE_XINPUT2=1`.

## Backups and rollback

Every replaced file is copied to:

```
/var/backups/mba12-linux-config/<YYYYmmdd-HHMMSS>/etc/...
/var/backups/mba12-linux-config/<YYYYmmdd-HHMMSS>/usr/...
```

Dotfiles are moved (not copied) to `~/.dotfiles-backup-<timestamp>/` before
being replaced by symlinks.

The optional EFI migration (`scripts/efi-migrate.sh`, see
[docs/boot.md](boot.md)) follows the same scheme: the `/etc/fstab` edit and any
pre-existing ESP `BOOTX64.EFI` are copied under
`/var/backups/mba12-linux-config/<stamp>/`, and
`sudo bash scripts/efi-migrate.sh --rollback --apply` removes what it added.

To roll back one step:

```bash
# restore a system file
sudo cp -a /var/backups/mba12-linux-config/<stamp>/etc/default/grub /etc/default/grub
sudo update-grub

# restore dotfiles (backups keep the leading dot)
mv ~/.dotfiles-backup-<timestamp>/.bashrc ~/.bashrc
```

System files installed by this repo (remove to uninstall):

```
/etc/apt/keyrings/sublimehq-pub.asc
/etc/apt/sources.list.d/sublime-text.sources
/etc/modprobe.d/mba12-wifi.conf
/etc/modprobe.d/mba12-hid-apple.conf
/etc/NetworkManager/conf.d/99-mba12-wifi-powersave.conf
/etc/udev/rules.d/99-mba12-backlight.rules
/usr/lib/systemd/system-sleep/mba12-backlight
/usr/lib/systemd/system-sleep/mba12-lid-guard
/etc/systemd/system/mba12-lid-wake.service
/etc/systemd/system/thermald.service.d/10-mba12.conf
/etc/polkit-1/rules.d/49-mba12-power.rules
/usr/local/libexec/mba12-lid-ac
/etc/systemd/system/mba12-lid-ac.service
/etc/udev/rules.d/99-mba12-lid-ac.rules
/etc/systemd/logind.conf.d/10-mba12-lid.conf
/usr/local/libexec/mba12-power
/etc/systemd/system/mba12-power.service
/etc/udev/rules.d/99-mba12-power.rules
/etc/mba12/power-profile
/etc/sudoers.d/mba12-power
/etc/tlp.d/10-mba12.conf
/etc/UPower/UPower.conf
/etc/mbpfan.conf
/etc/sysctl.d/99-mba12.conf
/etc/default/zramswap
/etc/default/earlyoom
/etc/initramfs-tools/conf.d/resume        # only if it was written
/usr/local/bin/timeshift                  # only if you installed the shim
/etc/X11/xorg.conf.d/40-mba12-touchpad.conf
/etc/X11/xorg.conf.d/20-mba12-tearfree.conf
```

Per-user files written by steps 35, 60 and 70 (remove or edit manually):

```
~/.xinputrc
~/.config/fcitx5/profile
~/.config/autostart/mba12-night-light.desktop
~/.config/autostart/mba12-kbd-idle.desktop
~/.config/autostart/mba12-charge-care.desktop
~/.config/autostart/xfce4-screensaver.desktop  # Hidden=true: light-locker is the locker
~/.config/autostart/mba12-display-wake.desktop  # wake X display after unlock
~/.face                                   # circular fallback avatar
~/.mozilla/firefox/<profile>/user.js      # three user_pref lines
```

The step-70 `xfconf` keys are per-user; reset them in Xfce's settings dialogs
or with `xfconf-query -r` (`docs/desktop.md`).

After removing them: `sudo update-grub`, `sudo update-initramfs -u -k all`,
`sudo systemctl daemon-reload`, `sudo udevadm control --reload-rules`,
`sudo sysctl --system`.

## Kernel upgrades

`broadcom-sta-dkms` rebuilds through DKMS. After a kernel bump:

```bash
dkms status | grep -i broadcom
sudo dkms autoinstall
```

If the build fails, do not reboot into the new kernel without a fallback
(Ethernet/USB tether, or the previous kernel in GRUB). See
[docs/wifi.md](wifi.md).

## After the first install

The post-install maintenance pass (updates, visible GRUB menu, Timeshift
workaround, zram/earlyoom verification and rollback) is documented separately
in [maintenance.md](maintenance.md). It is a runbook, not an automatic step.
