# Boot time: the white screen before the LUKS prompt

> **Status:** the migration has been applied on this machine. It boots via
> UEFI (`/sys/firmware/efi` exists and `/boot/efi` is mounted from `sda2`);
> the legacy entry remains available as a fallback. The diagnosis below records
> the pre-migration symptom and the procedure that fixed it.

## Symptom

Power on → blank **white screen for 10–15 s** → LUKS passphrase prompt →
Linux. The screen stays white until the prompt appears; there is no Apple
logo, no GRUB menu and no Mint splash before it.

## Where the time goes

GRUB and the kernel are not the cause:

- GRUB is silent by design: `GRUB_TIMEOUT=0`, `GRUB_TIMEOUT_STYLE=hidden`, and
  `/boot/grub/grubenv` has no `recordfail`, so there is no 30 s wait either.
- The kernel log starts at t=0 and the LUKS prompt appears at about t=3 s. The
  ~4.4 s gap later in the log is the time spent *waiting for the passphrase* —
  that is after the white screen, with a visible prompt.
- `systemd-analyze` counts from kernel start, so it cannot see the white
  screen at all: `7.8 s kernel + 15.2 s userspace ≈ 23 s` on this machine.

What is left is the **Apple firmware before it hands control to GRUB**. Before
the migration, this machine booted through the legacy BIOS/CSM path, but the
MacBookAir5,2 is a native EFI machine (`CONFIG_EFI=y`, EFI firmware), and `sda2`
was an unused 513 MiB EFI System Partition left over from macOS. It is now the
mounted ESP. Legacy/CSM init on these Macs is exactly the "white screen for
~10 s" behaviour, and unlike GRUB it has no timeout that can be tuned.

Part of the delay may also be the firmware looking for a blessed startup
volume. Booting through EFI and blessing the EFI entry addresses both
possibilities.

## The fix: boot the same kernel through EFI

`scripts/efi-migrate.sh` installs an EFI GRUB next to the existing BIOS one.
It changes:

| Where | What |
| --- | --- |
| `sda2` (ESP) | `EFI/mint/grubx64.efi` + `EFI/mint/grub.cfg` (a stub that finds `/boot` by UUID and loads `/boot/grub/grub.cfg`), and `EFI/BOOT/BOOTX64.EFI` — the fixed path the Apple startup manager lists as **EFI Boot** |
| `/etc/fstab` | one `UUID=… /boot/efi vfat umask=0077,nofail 0 1` line |
| packages | `grub-efi-amd64-bin` (GRUB x86_64-efi modules; no shim or signed packages — this machine has no Secure Boot) |

It does **not** touch `sda1`, the MBR, `grub-pc`, `/boot` or the kernel
command line. The legacy entry therefore keeps working and stays in the Apple
picker, which is the escape hatch.

## Procedure

From the repo root:

```bash
sudo bash scripts/efi-migrate.sh          # prints the plan, changes nothing
sudo bash scripts/efi-migrate.sh --apply
sudo reboot
```

At the chime, **hold Option (⌥)** until the startup manager appears, choose
**EFI Boot**, and **hold Ctrl while selecting it**. Ctrl stores it as the
default startup disk (the icon then shows a circular arrow); selecting it
without Ctrl boots it once and leaves the old default in place.

## Verify

```bash
[ -d /sys/firmware/efi ] && echo "booted via EFI"
systemd-analyze                  # kernel + userspace split
systemd-analyze critical-chain
journalctl -k -b | grep -i efi   # EFI stub / efifb messages
cat /proc/cmdline
```

Expected: `/sys/firmware/efi` exists and the wall-clock time from power-on to
the LUKS prompt drops to a few seconds. `systemd-analyze` does not measure the
firmware, so its kernel/userspace numbers barely move — measure the white
screen with a stopwatch, not with `systemd-analyze`.

After the switch, keep the boot facts in sync: the `Boot` row in `README.md`,
the storage table in `docs/hardware.md`, the status at the top of this page and
the white-screen row in `docs/troubleshooting.md` all describe the same boot
mode. They were updated when this machine switched; update them together if the
boot mode changes again.

## If it does not work

| Symptom | What to do |
| --- | --- |
| "EFI Boot" is not listed | Check the file exists: `sudo mount /dev/sda2 /mnt && find /mnt/EFI -maxdepth 2; sudo umount /mnt`. The script also prints the ESP contents when it runs. |
| It is listed but hangs or black-screens | Power off, hold Option, pick the legacy entry (the one without "EFI Boot") and boot normally. |
| The Mac keeps choosing the broken EFI entry | Hold Option, pick the legacy entry and hold Ctrl while selecting it to make it the default again. |

Undo from Linux (legacy or EFI):

```bash
sudo bash scripts/efi-migrate.sh --rollback          # plan
sudo bash scripts/efi-migrate.sh --rollback --apply  # remove files + fstab line
```

`grub-efi-amd64-bin` can stay installed; without the ESP files it is inert.
The BIOS GRUB in `sda1` was never modified, so nothing else needs restoring.

## Notes

- Kernel updates do not refresh the ESP copy: `grub-pc` regenerates
  `/boot/grub/grub.cfg`, which the EFI stub loads by UUID, so kernels keep
  working. Re-run `scripts/efi-migrate.sh --apply` only after a GRUB major
  upgrade if you want the ESP binary refreshed.
- The ESP still holds the old macOS `/EFI/APPLE` files; they are left alone.
- With `nofail`, a damaged ESP cannot block boot.
- The migration is one-way in the Apple picker only in the sense of the
  default; both entries remain until you run `--rollback`.
