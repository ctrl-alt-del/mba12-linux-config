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

Suspend with `systemctl suspend`, the lid, or the XFCE power menu.

## Power button

Xfce's default `power-button-action` is `3` (shut down). While the desktop is
running, `xfce4-power-manager` takes the `handle-power-key` inhibitor, so
logind never sees the key. The result on this machine was: after the display
blanked, a short power press **shut the machine down**, which then looked like
a restart after pressing the button again.

Step 70 sets the action to `1` (suspend). A short press now suspends; a second
short press resumes. The logind fallback is also `HandlePowerKey=suspend`
(`config/logind.conf.d/10-mba12-lid.conf`), with
`HandlePowerKeyLongPress=ignore`.

What macOS actually does is different from “long press restarts”:

- Short press while asleep **wakes**; while awake it **sleeps** (on Touch ID
  Macs it locks/sleeps).
- Holding the power button forces a **hard shutdown** after several seconds.
  It is not a graceful restart.
- A graceful restart is Apple menu → Restart, or `Control+Command+Power`; the
  power button alone is not a restart gesture.

One limitation is the two-stage XFCE idle policy: the panel can blank via
DPMS before the machine actually suspends (10 minutes DPMS vs 20 minutes
suspend on battery; on AC only DPMS runs). If the system is still awake when
the screen is dark, a power press now suspends it; the next press wakes it.
Keyboard or mouse input lights the panel immediately. Mapping the power button
to “wake the display only” is not exposed by xfce4-power-manager's ACPI
handler without replacing it, which is not worth the fragility here.

On this hardware a very long press may still cut power in the embedded
controller, below anything Linux can intercept. That is a hardware safety
behaviour, not a configured restart.

## Lid behaviour

The lid policy is deliberately asymmetric (step 70):

```bash
$ xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/lid-action-on-battery
1          # suspend
$ xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/lid-action-on-ac
3          # lock screen
```

The values are `XfpmLidTriggerAction` from xfce4-power-manager 4.18: `0`
nothing, `1` suspend, `2` hibernate, `3` lock screen. Newer releases add a
leading DPMS value, so do not apply their numbering to the 4.18.3 on this
install.

On battery, closing the lid suspends, like macOS. On AC the machine keeps
running with the lid shut: the Air is used that way on the charger (long
downloads, an external display), so the lid must not end the session. It
locks the session instead, so opening the lid asks for the password. Step 70
writes both values explicitly so a manual change is reset on the next run.
Change them in **Settings → Power Manager → System**.

Closing the lid on AC locks the session but keeps the machine awake, so the
lid action alone does not cover removing the charger while the lid is already
shut: xfce4-power-manager only looks at the action when the lid moves. A udev
rule (`config/udev/rules.d/99-mba12-lid-ac.rules`) starts
`mba12-lid-ac.service` on AC removal; the helper reads `LID0` and suspends
when the lid is closed, the same end state as closing the lid on battery.
Opening the lid wakes the machine as usual.

`/etc/systemd/logind.conf.d/10-mba12-lid.conf` repeats the policy for logind
(`HandleLidSwitch=suspend` on battery, `HandleLidSwitchExternalPower=ignore`
on AC). XFCE takes a `handle-lid-switch` inhibitor, so logind only acts when
the desktop is not running; it reads the drop-in at start, so that fallback
takes effect at the next boot.

## The lid-close wake and the black screen

On this Air, closing the lid while the machine is **already in S3** wakes it
through the `LID0` GPE. It then keeps running with the panel dark — the
"resume failed, the screen stays black" report. The kernel is fine (resume
takes ~200 ms); the display never comes back because the embedded controller
still thinks the lid is shut.

Wake-on-lid-open is worth keeping, so `LID0` stays armed and step 50 installs
a sleep hook instead:

`/usr/lib/systemd/system-sleep/mba12-lid-guard` — after a resume, if the lid
is still closed, it starts a 10 s transient timer. If the lid is still closed
then, the timer suspends the machine again. Opening the lid wakes it normally,
panel on. Six re-suspends per 10 minutes are allowed, so a misbehaving device
cannot keep the machine in a wake loop.

```bash
journalctl -t mba12-lid-guard -b
cat /proc/acpi/button/lid/LID0/state
```

If the guard is not enough, the documented fallback is to stop the lid from
waking the machine at all; the keyboard (or the power button, if `XHC1` is
disabled too) then wakes it:

```bash
echo LID0 | sudo tee /proc/acpi/wakeup     # temporary, until reboot
```

Persist it with a one-shot unit:

```ini
[Unit]
Description=Disable lid wake on the MacBook Air
[Service]
Type=oneshot
ExecStart=/bin/sh -c 'echo LID0 > /proc/acpi/wakeup'
[Install]
WantedBy=multi-user.target
```

`LID0` is only a wake source; the lid switch itself keeps working.

## Power profiles

`mba-power` switches the CPU governor, turbo and frequency cap at runtime:

```bash
$ mba-power status
profile:  auto
mode:     performance (ac)
governor: performance
max-freq: 2800000
turbo:    on
```

| Profile | On AC | On battery |
| --- | --- | --- |
| `auto` | performance, turbo on | schedutil, turbo off, full range |
| `performance` | performance, turbo on | same |
| `saver` | schedutil, turbo off, 1.6 GHz cap | same |

`mba-power auto|performance|saver`, or `mba-power menu` for a rofi picker
(**Super+Shift+P**). The choice is stored in `/etc/mba12/power-profile` and
survives reboots and charger plug/unplug: `/usr/local/libexec/mba12-power` is
run by `mba12-power.service` at boot and by a udev rule on AC changes.

Why not TLP? TLP re-applies its AC/battery governor on every power-source
change, overwriting the user's choice a second later. TLP therefore no longer
sets `CPU_SCALING_GOVERNOR_*`, `CPU_ENERGY_PERF_POLICY_*` or `CPU_BOOST_*`
(step 50 restarts it so old values are forgotten); it still handles Wi-Fi,
sound, runtime PM, USB autosuspend and SATA APM.

Switching needs no password: step 50 installs `/etc/sudoers.d/mba12-power`, a
`NOPASSWD` rule for exactly that helper (validated with `visudo -c`). The
helper accepts only `auto`, `performance` and `saver` and only writes cpufreq
sysfs files.

## Battery care

The pack is 47.5 Wh of 53.2 Wh design; `mba-battery status` reports the
current health, cycle count and temperature. There is **no charge limit on
this hardware**: mainline `applesmc` exposes `key_at_index_data`
read-only, so the SMC `BCLM` key cannot be written, and `BAT0` has no
`charge_control_end_threshold`. macOS holds the pack near 80% on AC; Linux
cannot, so this repo does the next best thing:

- `mba-battery status` reports charge, health, cycles, temperature, current
  and a one-line recommendation.
- The `mba-battery care` autostart watcher sends one notification per AC
  plug-in when the pack reaches 80%: unplugging then is the main avoidable
  wear factor. Below 80% and on battery it stays quiet.
- The thermal policy (fan curve, turbo off on battery, restricted CPU in
  `saver`) keeps the pack cooler, which matters as much as the charge level
  on this chassis.

## Critical battery

Two layers make sure a flat pack ends in a clean shutdown instead of a dead
machine:

| Layer | Setting | Effect |
| --- | --- | --- |
| Xfce Power Manager | `critical-power-level=5`, `critical-power-action=4` | shuts down at 5 % |
| UPower | `PercentageAction=5`, `CriticalPowerAction=PowerOff` | powers off at 5 % as a backstop |

The xfpm action is the `XfpmShutdownRequest` enum: `0` nothing, `1` suspend,
`2` hibernate, `3` ask, `4` shut down. The settings dialog lists the choices
in a different order, so edit xfconf or re-run the installer rather than
reading the labels. Action `3` (ask) is what the repo used to write and is
deliberately abandoned: the dialog can be invisible while the screen is
locked or nobody is at the machine.

Why not hibernate or hybrid sleep? The swap LV is 1.9 GiB against 7.8 GiB of
RAM, so the hibernation image cannot be written. UPower's stock
`CriticalPowerAction` on Mint is `HybridSleep`; when the pack runs flat it
attempts hybrid sleep, the image write fails and the machine cuts off instead
of shutting down. `PowerOff` is the only action that works with this swap, and
a clean shutdown needs seconds, not minutes.

`/etc/UPower/UPower.conf` is managed by step 50. The three percentage values
must be in descending order (`20 > 10 > 5`) or UPower ignores them and falls
back to its defaults (20 / 5 / 2).

```
grep CriticalPowerAction /etc/UPower/UPower.conf   # PowerOff
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/critical-power-action  # 4
```

## TLP

`/etc/tlp.d/10-mba12.conf` keeps the non-CPU settings:

- **Wi-Fi powersave off** on both profiles — see [wifi.md](wifi.md).
- `SOUND_POWER_SAVE_ON_BAT=1`, runtime PM, USB autosuspend, SATA ALPM.
- CPU policy is not here; `mba-power` owns it (above).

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

## Rejected alternatives

The choices above are deliberate; each one has a plausible alternative that
was tried or considered and rejected.

- **`s2idle` instead of `deep`.** s2idle needs no firmware support and
  survives kernels where S3 is broken, but on this Air it kept the machine
  warm and drained several percent per hour. `deep` resumes in ~200 ms.
- **Suspend on AC as well (macOS behaviour).** macOS sleeps on both power
  sources. The Air is used on the charger with the lid shut — long downloads,
  an external display — so the AC action locks the screen instead of ending
  the session. Change `lid-action-on-ac` in step 70 if that is wrong for you.
- **Disable `LID0` wake (the Arch MacBook fix).** It fixes the spurious wake,
  but opening the lid no longer resumes the machine; the keyboard (or the
  power button, with `XHC1` also disabled) has to. The sleep hook keeps
  wake-on-lid-open instead; the LID0 fallback is above.
- **Hibernate with a larger swap.** Possible (the LV commands are above), but
  9 GiB of swap costs SSD space and this machine does not need hibernation.
  Leaving a `RESUME=` that fails at allocation would be worse than no setup.
- **TLP or power-profiles-daemon for the CPU policy.** TLP reapplies its
  governor on every charger change and would erase the user's choice; PPD
  needs `platform_profile` and EPP, neither of which this CPU exposes. The
  `mba-power` helper is the smallest mechanism that survives both.
- **A battery charge limiter.** It would need the SMC `BCLM` key, which
  mainline `applesmc` does not expose for writing, and `BAT0` has no
  `charge_control_end_threshold`. A patched driver is kernel work, not a
  configuration file; the notification at 80% is the honest software lever.
