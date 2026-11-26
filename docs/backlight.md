# Backlight: panel and keyboard

## What this machine exposes

Before the fix, `/sys/class/backlight` contains only `acpi_video0`:

```
$ ls /sys/class/backlight
acpi_video0
$ cat /sys/class/backlight/acpi_video0/max_brightness
15
```

and the kernel log says:

```
i915 0000:00:02.0: [drm] Skipping intel_backlight registration
```

i915 deliberately stays out of the way because ACPI video claimed the panel
backlight. Fifteen steps are coarse and the bottom of the range is not linear,
which is why brightness keys feel like an on/off switch.

## The fix

Step 40 adds one kernel parameter and regenerates GRUB:

```
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash acpi_backlight=native"
```

`acpi_backlight=native` tells the ACPI video driver to hand control to i915,
which then registers `intel_backlight` with the panel's real range.

After a reboot:

```bash
ls /sys/class/backlight          # expect intel_backlight
cat /sys/class/backlight/intel_backlight/max_brightness
brightnessctl --list
```

`brightnessctl` and `mba-bright` then control the panel; the XFCE brightness
keys (`XF86MonBrightnessUp`/`Down`) are handled by `xfce4-power-manager` and
work with either device.

### If the panel stays dark

Boot with the previous kernel or add `acpi_backlight=video` at the GRUB menu
(press `e` to edit the entry), then remove the parameter:

```bash
sudo sed -i 's/ acpi_backlight=native//' /etc/default/grub
sudo update-grub
```

`acpi_backlight=vendor` is **not** the right value for this model: there is no
`apple_gmux` device (that is for dual-GPU MacBook Pros), so it would leave you
with no backlight at all.

## Keyboard backlight

The keyboard backlight is `smc::kbd_backlight` (max 255), provided by
`applesmc`. It is root-owned and off by default:

```
-rw-r--r-- root root /sys/class/leds/smc::kbd_backlight/brightness
```

Step 40 installs a udev rule that makes it group `video`, mode `0664`, and
prints the `usermod -aG video` reminder. Then:

```bash
kbd-backlight on          # full
kbd-backlight up          # +20%
kbd-backlight down
kbd-backlight toggle
kbd-backlight get
```

Step 70 binds these automatically when `~/.local/bin/kbd-backlight` exists
(they usually arrive as `XF86KbdBrightnessUp`/`XF86KbdBrightnessDown`, plus
`XF86KbdLightOnOff`):

```
XF86KbdBrightnessUp    $HOME/.local/bin/kbd-backlight up
XF86KbdBrightnessDown  $HOME/.local/bin/kbd-backlight down
XF86KbdLightOnOff      $HOME/.local/bin/kbd-backlight toggle
```

Use the absolute path: application shortcuts do not run a login shell. If you
skipped step 70, add the same entries under **Settings → Keyboard →
Application Shortcuts**. The panel's `XF86MonBrightnessUp`/`Down` keys are
handled separately by `xfce4-power-manager`.

`/usr/lib/systemd/system-sleep/mba12-backlight` saves the level before suspend
and restores it on resume, because applesmc otherwise comes back at 0.

## Permissions, not sudo

If `kbd-backlight` says it cannot write the file:

```bash
sudo ./install.sh --apply --only display
sudo usermod -aG video "$USER"     # log out and back in
ls -l /sys/class/leds/smc::kbd_backlight/brightness
```

Do not chmod the sysfs file by hand: udev re-applies the rule on every boot
and on every device re-add.

## Safety

Writing `0` to the panel backlight makes the display unreadable but does not
power off the machine. Recovery: switch to a TTY (`Ctrl+Alt+F2`) and run
`mba-bright set 50`, or reboot. The udev rule does not let a user write outside
the range.
