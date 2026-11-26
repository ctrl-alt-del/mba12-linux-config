# Power, thermals and sleep

## Sleep state

```
$ cat /sys/power/mem_sleep
s2idle [deep]
```

`deep` (S3) is already selected and is what this machine should use. `s2idle`
works but drains several percent per hour and can wake hot. Step 50 only
touches this if the default is not `deep` (then it adds
`mem_sleep_default=deep`).

Suspend with `systemctl suspend`, the lid, or the XFCE power menu. Lid
behaviour is an XFCE setting (**Power Manager → System → When laptop lid is
closed**); the repo does not override it.

## TLP

`/etc/tlp.d/10-mba12.conf`:

- `powersave` governor and `power` energy-perf policy on battery,
  `performance` on AC.
- **Turbo off on battery.** Ivy Bridge in an 11" chassis heats up fast; the
  last few hundred MHz cost far more heat than they are worth.
- **Wi-Fi powersave off** on both profiles — see [wifi.md](wifi.md).
- `SOUND_POWER_SAVE_ON_BAT=1`, runtime PM, USB autosuspend, SATA ALPM.

TLP conflicts with `power-profiles-daemon`; step 50 disables the latter if it
is enabled.

Apple's SMC does **not** support charge thresholds, so
`START_CHARGE_THRESH_BAT0`/`STOP_CHARGE_THRESH_BAT0` are deliberately absent —
TLP would ignore them on this hardware.

## Fan curve

`/etc/mbpfan.conf` (mbpfan 2.4):

```
[general]
min_fan1_speed = 2000
max_fan1_speed = 6200
low_temp = 60
high_temp = 70
max_temp = 85
polling_interval = 5
```

The stock curve keeps the fan at 2000 rpm until the chassis is already hot.
These values ramp from 60 °C and cap two steps below the hardware maximum
(6500) to avoid a constant high-pitched floor. The machine's `TC*C` sensors
read high on this generation; `TC0P` (CPU proximity) is the better reference.

Tune to taste: `low_temp` up = quieter, `high_temp` down = cooler.

## Hibernate

**Not configured, on purpose.** Swap is 1.9 GiB and RAM is 7.8 GiB; the
kernel cannot write a full image into that, so `systemctl hibernate` will
fail at allocation. Step 50 detects this and skips the resume configuration
instead of leaving a broken one behind.

### Making it work

Free space exists in `vgmint` (root is 1.8 TiB), so growing the swap LV is
safe:

```bash
sudo swapoff /dev/vgmint/swap_1
sudo lvresize -L 9G /dev/vgmint/swap_1     # >= RAM, round up
sudo mkswap /dev/vgmint/swap_1
sudo swapon /dev/vgmint/swap_1
sudo ./install.sh --apply --only power     # writes RESUME= and rebuilds initramfs
systemctl hibernate                        # save your work first
```

Resizing inside the LUKS container does not touch the encryption header; the
image is written to encrypted swap, so hibernation does not leak RAM contents
at rest.

### Why the resume hook matters here

Root is LVM on top of LUKS. The initramfs must unlock the container before the
kernel can read the swap LV. That works because `cryptsetup` is already in the
initramfs (it is how the machine boots), and `/etc/initramfs-tools/conf.d/resume`
only points at the swap LV's UUID. Step 50 checks for the `cryptsetup` hook
and warns if it is missing.

If resume fails, the machine boots normally but the image is still on swap;
test with `systemctl hibernate` only when you can afford a cold boot.

## zram and earlyoom

Step 50 configures both:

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

With 8 GiB of RAM, 25 % gives roughly 1.9 GiB of compressed swap in front of
the 1.9 GiB disk swap. The disk swap remains too small for hibernate, but it is
useful for cold pages; zram absorbs the short browser/IDE spikes. earlyoom
asks the kernel to kill the largest process when free RAM and swap both drop
to 5 %, which is usually better than a desktop-wide OOM freeze. zram is
RAM-backed and is not counted by the hibernate check: only disk swap can hold
a hibernation image.

Verify:

```bash
zramctl
swapon --show
systemctl status earlyoom --no-pager
```

If you do not want either, disable the service and restore the previous
`/etc/default/*` file; `docs/install.md` lists the paths.

## sysctl

`/etc/sysctl.d/99-mba12.conf`: swappiness 10, cache pressure 50, gentler
dirty writeback, and `kernel.nmi_watchdog=0` (measurable idle power saving on
this CPU generation).
