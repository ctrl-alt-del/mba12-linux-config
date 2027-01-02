# Troubleshooting index

| Symptom | Likely cause | Section |
| --- | --- | --- |
| Wi-Fi drops, high latency, slow DHCP | `wl` powersave | [Wi-Fi](#wi-fi) |
| Wi-Fi slow but stable (few ms → tens of ms) | 2.4 GHz congestion, not the driver | [Wi-Fi](#wi-fi) |
| No Wi-Fi after kernel update | DKMS build missing for the kernel | [Wi-Fi](#wi-fi) |
| Brightness only has 15 coarse steps | `intel_backlight` not registered | [Backlight](#backlight) |
| Panel dark right after GRUB | `acpi_backlight=native` not accepted | [Backlight](#backlight) |
| Blank white screen for 10–15 s before the LUKS prompt (pre-EFI migration) | legacy BIOS/CSM boot; fixed by the EFI migration | [Boot time](boot.md) |
| F1–F12 / media keys swapped | `hid_apple fnmode` | [Keyboard](#keyboard) |
| Keyboard backlight off after resume | applesmc reset | [Backlight](#backlight) |
| Tap-to-click / scrolling not working | libinput defaults in XFCE | [Trackpad](#trackpad) |
| Fan loud, chassis hot at idle | stock fan curve, turbo on battery | [Thermals](#thermals) |
| Internal mic silent | capture/boost muted | [Audio](#audio) |
| Webcam missing | uvcvideo not bound | [Webcam](#webcam) |
| Bluetooth device not pairing | adapter rfkill or service | [Bluetooth](#bluetooth) |
| Hibernate fails immediately | swap < RAM | [Hibernate](#hibernate) |
| Battery runs to 0 and the machine cuts off | critical action was hybrid sleep (swap < RAM) | [Critical battery](power.md#critical-battery) |
| Suspend wakes itself after a few seconds, even on battery | `LID0`/EC GPE wake source | [Suspend](#suspend) |
| Suspending from the XFCE menu asks for a password | polkit treats the session as briefly inactive after unlock | [Suspend](#suspend) |
| Lid closed, machine hot, screen stays black after resume | old `LID0` lid-close wake path (fallback guard installed) | [Suspend](#suspend) |
| Unlock after resume leaves a black screen | `light-locker` returns from the greeter VT with the panel dark | [Suspend](#suspend) |
| After resume, an SD-card passphrase prompt appears and clicks do nothing | encrypted media auto-mounted over the lock screen | [Suspend](#suspend) |
| Wake from suspend needs two presses | USB/PCI wake configuration | [Suspend](#suspend) |
| Touchpad feel unchanged after install | Xorg defaults need a logout | [Desktop tuning](#desktop-tuning) |
| Tearing still visible | TearFree is ignored on this Xorg stack; try a compositor | [Desktop tuning](#desktop-tuning) |
| Firefox still uses CPU for video | VA-API prefs not active / no restart | [Desktop tuning](#desktop-tuning) |
| Firefox scrolls in 3-line jumps | XInput2 pixel scrolling not enabled | [Desktop tuning](#desktop-tuning) |
| Night light never turns on | night-light helper not running | [Desktop tuning](#desktop-tuning) |
| Keyboard backlight stays on | idle helper lacks `video`/udev access | [Desktop tuning](#desktop-tuning) |
| New Super shortcuts do nothing | xfconf not applied in this session | [Desktop tuning](#desktop-tuning) |

## Wi-Fi

```bash
nmcli device status
iw dev wlp2s0 link
rfkill list wifi
dkms status | grep -i broadcom
journalctl -k -b | grep -iE 'wl |brcm|firmware'
```

- Powersave is already disabled by the repo; verify with
  `iw dev wlp2s0 get power_save` (needs `iw`, installed by step 10) or
  `iwconfig wlp2s0` (`Power Management: off`).
- Slow but stable? Check which band you are on (`iwconfig wlp2s0`). 2.4 GHz
  channel 2 here sees ~50 % bad FCS and 30 ms+ latency spikes; 5 GHz gives
  ~1 ms RTT. Prefer the 5 GHz AP and give its profile a higher
  `connection.autoconnect-priority` — numbers in [wifi.md](wifi.md).
- No `installed:` line in `dkms status` → `sudo dkms autoinstall`. Never
  reboot into a kernel without a working module.
- Blacklist file removed plus `modprobe brcmsmac` is the emergency fallback;
  see [wifi.md](wifi.md).

## Backlight

```bash
ls /sys/class/backlight
cat /proc/cmdline | tr ' ' '\n' | grep acpi_backlight
journalctl -k -b | grep -i backlight
```

- Only `acpi_video0` → the GRUB parameter is not active yet (reboot) or the
  edit did not reach `/boot/grub/grub.cfg` (`sudo update-grub`).
- Panel dark at boot: at the GRUB menu press `e`, remove
  `acpi_backlight=native`, boot, then:
  `sudo sed -i 's/ acpi_backlight=native//' /etc/default/grub && sudo update-grub`.
- Details and the keyboard backlight helper: [backlight.md](backlight.md).

## Keyboard

```bash
cat /sys/module/hid_apple/parameters/fnmode
sudo ./install.sh --apply --only input          # FNMODE=1|2|3
```

- `2` = F1–F12 first, `Fn` for media.
- `1` = media keys first, `Fn` for F1–F12 (repo default, Apple-like).
- `3` = kernel auto (what the machine had before this repo).
- To change permanently: `FNMODE=2 sudo ./install.sh --apply --only input`.

## Trackpad

The `bcm5974` device is handled by libinput. XFCE's **Mouse and Touchpad**
panel controls tapping, natural scrolling and disable-while-typing. Do not use
`synclient`/`synaptics` recipes: this Mint release does not run the synaptics
driver for it.

If the pointer jumps while typing, enable "Disable touchpad while typing" and
reduce the pointer speed slightly. If the trackpad is missing entirely:

```bash
lsmod | grep bcm5974
dmesg | grep -i bcm5974
```

## Thermals

```bash
sensors
cat /sys/devices/platform/applesmc.768/fan1_input
systemctl status tlp mbpfan
```

- Fan pinned at 2000 rpm while hot → `mbpfan` not running.
- Fan loud at idle → raise `low_temp` in `/etc/mbpfan.conf`.
- Hot at idle on battery → TLP not active, or turbo not disabled
  (`cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor`).
- `TC*C` sensors read 80–90 °C on this generation even when `TC0P` is much
  lower; use `TC0P` and the fan RPM as your reference.

## Audio

Codec is CS4206 (`snd_hda_codec_cirrus`). Analog playback is `CS4206 Analog`.

```bash
alsamixer -c 0
pactl list short sinks
pactl list short sources
```

- Silent internal mic: `alsamixer` → `F4` (capture) → raise `Capture` and
  `Internal Mic Boost`, then unmute.
- Headphones not switching: check `Auto-Mute Mode` in `alsamixer`.
- HDMI audio appears as a separate PCM and is only usable with a cable.

Volume keys or the HUD not working:

```bash
mba-volume status
pgrep -af mba-osd
mba-osd --show
xfconf-query -c xfce4-keyboard-shortcuts -p /commands/custom/XF86AudioRaiseVolume
xfconf-query -c xfce4-panel -p /plugins/plugin-12/enable-keyboard-shortcuts
```

- No key action at all: `mba-volume` must be executable in `~/.local/bin`,
  the custom `/commands/custom/XF86Audio*` entries must exist, and the
  pulseaudio plugin's `enable-keyboard-shortcuts` must be `false`. Re-run
  `install.sh --only dotfiles` and then `--only desktop` if the helpers are
  missing.
- Volume changes by two steps per press: the panel plugin still owns the
  keys; set `enable-keyboard-shortcuts` to `false`.
- Volume changes but no HUD: run `mba-osd --show` in a terminal and check for
  GTK/PulseAudio errors; `pactl info` must work. `MBA_NO_OSD=1` is only for
  intentional silent operation.
- HUD stuck or duplicated: `pkill mba-osd`, then press a volume key or run
  `mba-osd --quiet` to restart it.
- Restore the old panel-plugin behaviour: see
  [desktop.md](desktop.md#volume-keys-and-hud).

## Brightness keys show the Xfce popup or do nothing

F1/F2 and F5/F6 should show the centred `mba-osd` HUD, not the
`xfce4-power-manager` bubble in the top-right corner. That bubble means the
power manager still owns the key; it keeps its keybinder grabs until it is
restarted, even after `handle-brightness-keys` is set to `false`:

```bash
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/handle-brightness-keys
xfce4-power-manager --restart
mba-bright blocks
kbd-backlight blocks
xfconf-query -c xfce4-keyboard-shortcuts -p /commands/custom/XF86MonBrightnessDown
xfconf-query -c xfce4-keyboard-shortcuts -p /commands/custom/XF86KbdBrightnessDown
```

- Xfce bubble and no HUD: the power manager has not restarted. Run
  `xfce4-power-manager --restart`, or log out and back in. Step 70 does this
  automatically when it applies the setting.
- No key action for screen brightness: check that `mba-bright` is executable
  in `~/.local/bin`, that both `XF86MonBrightness*` entries point at it, and
  that the `handle-brightness-keys` value is `false`.
- F1 at the lowest segment does nothing by design: the screen keeps one
  segment on. Use **Settings → Power Manager** or `mba-bright set 0` to turn
  the panel off completely.
- HUD shows the wrong icon: the state files and mode are separate;
  `mba-osd --show --mode brightness` and `mba-osd --show --mode keyboard`
  exercise each mode. To reset a stale daemon, kill it first, then remove its
  runtime files and press a key again:
  `pkill mba-osd; rm -f /run/user/$UID/mba12-hud-*`.
- Keyboard backlight turns itself off after a minute: that is
  `kbd-backlight-idle`, not a key failure. It deliberately does not show the
  HUD.

## Firefox two-finger scrolling is choppy

If scrolling is smooth in other apps but coarse or jerky only in Firefox,
the browser is not consuming XInput2 scroll events. It needs
`MOZ_USE_XINPUT2=1` in its environment at process start:

```bash
grep MOZ_USE_XINPUT2 ~/.local/share/applications/firefox.desktop
grep MOZ_USE_XINPUT2 ~/.config/xfce4/panel/launcher-*/*.desktop
```

The user desktop entry is not enough for a pinned panel icon: Xfce caches a
copy under `~/.config/xfce4/panel/launcher-*`. Re-run the desktop step, then
restart the panel and **fully quit and reopen Firefox**. Opening a new window
reuses the old process and keeps the old environment. Launching manually for
a quick test:

```bash
MOZ_USE_XINPUT2=1 firefox
```

After a crash or an unexpected shutdown, Xfce session restore starts
Firefox from its saved `RestartCommand` (`/usr/bin/firefox ...`), which
bypasses the desktop entry. Step 60 links `dotfiles/.xsessionrc` to
`~/.xsessionrc`; it exports `MOZ_USE_XINPUT2=1` for the whole X session.
Log out and back in after installing it, then check both the file and the
running session:

```bash
grep MOZ_USE_XINPUT2 ~/.xsessionrc
tr '\0' '\n' < /proc/$(pgrep -n xfce4-session)/environ | grep MOZ_USE_XINPUT2
```

Also check `general.smoothScroll` in `about:config`; it should be `true`.

## Webcam

```bash
ls /dev/video*
v4l2-ctl --list-devices        # if v4l-utils is installed
```

Two nodes are normal (capture + metadata). FaceTime HD is UVC, no extra driver
or firmware needed.

## Bluetooth

```bash
rfkill list bluetooth
systemctl status bluetooth
bluetoothctl show
```

The adapter is the Apple BCM2046 (`hci0`). If `hci0` is missing, check
`dmesg | grep -i bluetooth` and `rfkill unblock bluetooth`.

## Desktop tuning

Touchpad and TearFree live in `/etc/X11/xorg.conf.d/` and are read at X start;
a logout is not optional. The live `xinput` values only last for the session.

```bash
ls /etc/X11/xorg.conf.d/40-mba12-touchpad.conf /etc/X11/xorg.conf.d/20-mba12-tearfree.conf
grep -i tearfree /var/log/Xorg.0.log
grep -E 'AccelProfile|AccelPoints(Motion|Scroll)' /etc/X11/xorg.conf.d/40-mba12-touchpad.conf
xinput list-props bcm5974 | grep -E 'Accel Custom|Accel Profile|Scrolling Pixel|Middle Emulation'
```

If X fails to start after installing the TearFree drop-in, switch to a TTY (`Ctrl+Alt+F2`)
and remove the file:

```bash
sudo rm /etc/X11/xorg.conf.d/20-mba12-tearfree.conf
sudo systemctl restart lightdm
```

Firefox VA-API:

```bash
vainfo | grep -i 'i965'
ls ~/.mozilla/firefox/*/user.js
grep vaapi ~/.mozilla/firefox/*/user.js
```

The i965 driver is the one that works here (iHD fails on Ivy Bridge). Restart
Firefox after the prefs are written and check `about:support` → Media.

Firefox pixel scrolling:

```bash
grep MOZ_USE_XINPUT2 ~/.local/share/applications/firefox.desktop
```

Step 70 installs that launcher override. Without it, two-finger scrolling
arrives as 3-line wheel clicks even with `general.smoothScroll` enabled; a
terminal launch needs `MOZ_USE_XINPUT2=1 firefox`.

Night light and the backlight idle helper are autostart entries:

```bash
ls ~/.config/autostart/
pgrep -af night-light
pgrep -a gammastep      # transient: one-shot per state change
pgrep -af kbd-backlight-idle
xprintidle          # must exist for the idle helper
```

If the keyboard backlight never turns off, the helper probably cannot write
the LED: re-run step 40 (udev rule) and make sure you are in `video`.

Shortcuts are ordinary xfconf keys; check one and re-run step 70:

```bash
xfconf-query -c xfce4-keyboard-shortcuts -p '/commands/custom/<Super>space'
xfconf-query -c xfce4-keyboard-shortcuts -p '/xfwm4/custom/<Super>Left'
```

## Rofi launcher

```bash
rofi -version
ls -l ~/.config/rofi/config.rasi ~/.config/rofi/macos.rasi
xfconf-query -c xfce4-keyboard-shortcuts -p /commands/custom/XF86LaunchA
xfconf-query -c xfce4-keyboard-shortcuts -p /commands/custom/XF86LaunchB
xfconf-query -c xfce4-keyboard-shortcuts -p '/commands/custom/<Super>space'
```

- If `mba-rofi apps` prints “rofi is not installed”, install the `rofi`
  package (step 10) or point `MBA_ROFI_BIN` at the binary.
- If launching an application does nothing, check the application entry with
  `gio launch /path/to/app.desktop` from a terminal. `mba-rofi apps` uses
  rofi's built-in `drun` mode, which reports launch failures only on stderr.
- If the window opens but looks like the stock theme, the config
  symlinks are missing; re-run step 60 or link them by hand.
- If pressing the show-windows/app-launcher key again does not close rofi, or
  the other key does not switch modes, check the per-window watcher:
  `pgrep -af mba-rofi-keys` while rofi is open and
  `xinput test-xi2 --root` should report raw keycodes 128/212 when the physical
  keys are pressed. `mba-rofi` starts the watcher itself; it needs `xinput`
  and `python3` (both installed by the desktop packages).
- **“Login Window” does nothing and no authentication dialog appears.**
  `lightdm-settings.desktop` runs `pkexec lightdm-settings`. When launched
  from rofi, rofi exits immediately and `pkexec` loses its parent; its
  internal agent then prints `Refusing to render service to dead parents.`
  and no dialog is shown. Step 60 installs a user override at
  `~/.local/share/applications/lightdm-settings.desktop` with
  `Exec=/bin/sh -c "pkexec --disable-internal-agent lightdm-settings; :"`.
  The shell stays alive as `pkexec`'s parent, and the flag uses the running
  `polkit-gnome` agent. Verify:

  ```bash
  grep '^Exec=' ~/.local/share/applications/lightdm-settings.desktop
  pgrep -af polkit-gnome-authentication-agent
  ```

  Any other desktop entry that calls `pkexec` from an application which exits
  immediately needs the same wrapper.
- If Super alone still opens the Whisker menu, check that
  `/commands/custom/Super_L` is `/bin/true` and restart xfsettingsd once:
  `xfsettingsd --replace --daemon`. Do not set it to an empty string;
  xfsettingsd then raises a “Failed to launch shortcut” dialog.
- To restore the menu, remove the custom Super_L entry or set it to
  `xfce4-popup-whiskermenu`.
- The top-row show-windows key emits `XF86LaunchA` (keycode 128); the
  app-launcher key emits `XF86LaunchB` (keycode 212). `Fn+F3`/`Fn+F4` emits
  plain `F3`/`F4`, which is intentionally unbound. Do not replace `Ctrl+F3`/`Ctrl+F4` (workspace switching) or
  `Alt+F4` (close window); those are xfwm4 bindings.

## Hibernate

`systemctl hibernate` failing with "Not enough swap space" is expected here:
swap is 1.9 GiB, RAM 7.8 GiB. Grow the swap LV as described in
[power.md](power.md), then re-run step 50.

## Suspend

```bash
cat /sys/power/mem_sleep            # expect s2idle [deep]
journalctl -b -1 | grep -iE 'PM: suspend|ACPI: Waking'
```

- **Suspend wakes itself after a few seconds, even with the lid open and on
  battery.** On this Air `LID0` and the ACPI EC GPE family can wake the
  machine shortly after a manual suspend. Step 50 installs and enables
  `mba12-lid-wake.service`, which disables `LID0` as a wake source and sets
  `ec_no_wakeup=Y` at boot. Verify:

  ```bash
  grep LID0 /proc/acpi/wakeup                  # LID0 ... *disabled
  cat /sys/module/acpi/parameters/ec_no_wakeup # Y
  systemctl status mba12-lid-wake.service
  ```

  Opening the lid still resumed the machine in testing; the keyboard,
  trackpad and power button also wake it. `/usr/lib/systemd/system-sleep/mba12-lid-guard`
  stays installed as a fallback if `LID0` wake is re-enabled manually: it
  re-suspends when the lid is still closed a few seconds after such a wake.
- **Closing the lid while already asleep used to wake the machine and leave
  the panel dark.** That was the old `LID0` lid-close wake path and is fixed
  by the same service. Check `journalctl -t mba12-lid-guard -b` if the guard
  had to intervene.
- **Choosing Suspend from the XFCE menu asks for authentication.** The menu
  goes through logind/polkit; right after unlocking, the session can briefly
  look inactive. Step 50 installs
  `/etc/polkit-1/rules.d/49-mba12-power.rules`, which lets the local desktop
  user suspend and lets `xfce4-power-manager` adjust the backlight without a
  prompt. Verify with the `suspend is authorized without authentication`
  check in `90-verify.sh`.
- **After idling on battery, the screen stays locked/black and unlocking shows
  “Power Manager: GDBus.Error:org.freedesktop.DBus.Error.AccessDenied:
  Permission denied”.** The greeter session makes logind use
  `org.freedesktop.login1.suspend-multiple-sessions`, and xfce4-power-manager's
  block inhibitor for power/lid keys can make it use
  `org.freedesktop.login1.suspend-ignore-inhibit`; the old polkit rule also
  required `subject.local`, which is not reliable for the subjects submitted
  by logind/xfce4-power-manager. Idle/manual suspend therefore failed after
  locking the screen, leaving the lock page visible. The rule now matches the
  target user and covers all three suspend actions. The toast was accompanied
  by `Rejected send message ... xfce4-power-manager ... NetworkManager ... Sleep`;
  step 70 sets `/xfce4-power-manager/network-manager-sleep` to `false` to stop
  that redundant call. Verify:

  ```bash
  xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/network-manager-sleep
  journalctl -b -k -g 'PM: suspend'
  journalctl -b -t dbus-daemon -g 'NetworkManager|Sleep'
  ```
- **Unlocking after a resume leaves the screen black.** `light-locker` asks
  LightDM to switch to the `slick-greeter` X server and back; on this Air the
  return switch has occasionally left the panel dark while the session kept
  running. Step 70 keeps this UI (so lock/unlock matches the cold-boot login
  window) and installs `mba-display-wake` as an autostart watcher. It watches
  logind's session `Unlock` / `Active=true` signals and light-locker's
  ScreenSaver `ActiveChanged`, then forces the session display back on (`xset
  dpms force on`, `xset s reset`, `xrandr --auto`, `xrefresh`). Run the same
  recovery manually if the panel is still dark:

  ```bash
  mba-display-wake --wake
  ```

  If that does not wake it, switch to a text console with `Ctrl+Alt+F2` and
  back to the X session with `Ctrl+Alt+F7`. As a last-resort workaround, turn
  off lock-before-sleep and lock with Super+L after resume:

  ```bash
  xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/lock-screen-suspend-hibernate -s false
  gsettings set apps.light-locker lock-on-suspend false
  ```

  That trades the password prompt on wake for a reliably returning screen.
  More detail in [desktop.md](desktop.md#screen-locking).
- **After resume, an encrypted SD card asks for its passphrase and nothing is
  clickable.** The SD reader re-enumerates on resume and `thunar-volman`
  auto-mounted the LUKS partition; its passphrase dialog appeared on top of
  the lock screen, whose input grab made the dialog (and the password field
  behind it) unusable. Step 70 disables
  `/thunar-volman/automount-drives/enabled`; unlock the card by clicking it in
  Thunar, when the session is unlocked. If a session is already stuck, switch
  to a text console with Ctrl+Alt+F2 and back to the X session with
  Ctrl+Alt+F7 instead of rebooting.
- If the machine wakes immediately with the lid **open**, a USB device is
  armed for wakeup: `grep . /sys/bus/usb/devices/*/power/wakeup`.
- Reading battery attributes (`BAT0/capacity`, `BAT0/status`, battery
  temperature via `thermal_zone0`) while awake triggers a burst of about
  126–329 EC GPE interrupts on `/sys/firmware/acpi/interrupts/gpe17`. This is
  the battery query path through this Air's embedded controller, not a fault;
  `ec_no_wakeup=Y` keeps it from waking S3. Step 50 slows `thermald` polling
  to 30s and `mba-battery care` to 300s to reduce the runtime churn. See
  [power.md](power.md).
- If a key press is required twice, the first press is consumed by the
  embedded controller; this is a hardware quirk, not a configuration error.
- After resume, Wi-Fi may take a few seconds to reassociate; `nmcli` shows it.
