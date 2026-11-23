# Hardware and what Linux sees

## PCI / USB map

```
00:02.0  VGA        Intel HD Graphics 4000            i915
00:1b.0  Audio      Intel 7 Series/C216 HD Audio      snd_hda_intel + snd_hda_codec_cirrus
02:00.0  Network    Broadcom BCM43224 802.11a/b/g/n    wl (broadcom-sta-dkms), 5 GHz preferred
USB      Keyboard   Apple Internal Keyboard / Trackpad 05ac:024c
USB      Trackpad   (same composite device)             bcm5974
USB      Bluetooth  Apple Built-in Bluetooth 2.0+EDR   05ac:821f → hci0
USB      Webcam     FaceTime HD Camera 05ac:8510       uvcvideo (/dev/video0-1)
USB      Reader     Internal Memory Card Reader 05ac:8404
```

Audio codec: **Cirrus Logic CS4206**, subsystem `0x106b5600`; the analog PCM
is named `CS4206 Analog`, HDMI is a separate PCM. The internal mic is exposed
as "Internal Mic" in `alsamixer`; if it is silent, check `Capture` and the
boost, not the codec choice.

## Storage layout

```
sda1   1 MiB  BIOS boot partition
sda2  513 MiB vfat      (unmounted; EFI-style partition left from macOS)
sda3  1.7 GiB ext4      /boot
sda4  1.9 TiB LUKS      → LVM: vgmint/root (ext4, /) + vgmint/swap_1 (1.9 GiB)
sdb1  238 GiB LUKS      (second drive, not part of the boot chain)
```

`/etc/crypttab` unlocks `sdc4_crypt` by UUID; root is on LVM on top of it.
Boot is legacy BIOS, so GRUB lives in the 1 MiB BIOS boot partition and
`/boot` is a plain ext4 filesystem. The unused ESP in `sda2` is only used after
the optional EFI migration in [boot.md](boot.md).

## Battery and thermals

- Battery: 47.5 Wh full of 53.2 Wh design → **89% health**. Expect 3–5 h of
  light use with TLP; the stock profile is much shorter.
- Fan: `applesmc` exposes one fan, 2000–6500 rpm (`fan1_input`). The default
  curve keeps it at 2000 rpm until the chassis is hot; `mbpfan` ramps earlier.
- Sensors: `sensors` shows `TC0P`/`TC0C` CPU proximity/diode plus battery
  (`TB0T`…) and `Exhaust`. The `TC*C` values read high on this generation
  (80–90 °C under short bursts); `TC0P` is the more useful number.

## Re-checking

```bash
inxi -Fz                  # full summary (inxi is preinstalled on Mint)
lspci -nn                 # PCI IDs, especially 14e4:4353 and 8086:0166
lsusb                     # keyboard/trackpad, camera, BT, card reader
ls /sys/class/backlight   # acpi_video0 before the fix, intel_backlight after
cat /sys/power/mem_sleep  # "s2idle [deep]" = S3 is the default
upower -i "$(upower -e | grep BAT)"
sensors
```
