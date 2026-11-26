# Desktop tuning: idle, touchpad, shortcuts, video, night light

These are the per-user and Xorg-level changes added for daily use. System
files come from step 45, everything else from step 70, which writes through
the running session's `xfconf` (so it needs the desktop session to be up).

## What gets set

| Area | Setting | Value |
| --- | --- | --- |
| Idle | DPMS standby/off on battery | 5 / 10 min |
| Idle | DPMS standby/off on AC | 10 / 20 min |
| Idle | Suspend after inactivity, battery | 20 min |
| Idle | Suspend after inactivity, AC | never |
| Lid | On battery | suspend (already the case) |
| Lid | On AC | **left untouched** |
| Critical battery | Action | shut down (hibernate is unavailable) |
| Display | `Xft/DPI` | 110 (96 default) |
| Trackpad | Xorg/libinput options | see below |
| Rendering | TearFree | installed, but ignored on this Xorg stack |
| Firefox | VA-API | on (i965) |
| Night light | clock-based helper | 20:00–07:00, 4000 K |
| Keyboard light | idle off | 60 s |

## Idle and lid policy

Step 70 sets:

```bash
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/dpms-on-battery-sleep -s 5
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/dpms-on-battery-off   -s 10
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/inactivity-on-battery  -s 20
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/critical-power-action  -s 3
```

`3` is *shut down*. Hibernate is not usable on this install (swap 1.9 GiB <
8 GiB RAM), so a critical battery shuts down cleanly instead of failing to
hibernate. If you later grow swap (`docs/power.md`), change this to `2`.

The AC lid action is deliberately not written: closing the lid on AC keeps the
current default. The battery action stays at suspend (value `1`), and
"lock screen when going to sleep" stays enabled.

Change anything in **Settings → Power Manager**, or with `xfconf-query`; the
step is idempotent and reports `unchanged:` for keys that already match.

## Touchpad

`/etc/X11/xorg.conf.d/40-mba12-touchpad.conf` applies libinput options to the
`bcm5974` device at X start:

| Option | Value | Effect |
| --- | --- | --- |
| `Tapping` | on | one-finger tap = left click |
| `TappingButtonMap` | `lrm` | two-finger tap = right click, three = middle |
| `TappingDrag` | on | tap-and-drag |
| `NaturalScrolling` | true | content follows fingers |
| `DisableWhileTyping` | true | palm/typing rejection |
| `ClickMethod` | `clickfinger` | two-finger click = right click |
| `MiddleEmulation` | true | three-finger click = middle |
| `AccelSpeed` | 0.2 | slightly faster than the neutral default |
| `ScrollPixelDistance` | 20 | smoother two-finger scrolling |

Step 45 also applies the live equivalents with `xinput`, so the current
session feels it before you log out. The Xorg file is what survives a reboot.

To tune live:

```bash
xinput set-prop bcm5974 "libinput Accel Speed" 0.3
xinput list-props bcm5974 | grep libinput
```

To revert: delete the file, log out and back in.

## Mac-style shortcuts

Command stays `Super` (the Mac layout is unchanged); these are added on top of
the existing `Super+E/P/R` bindings:

| Keys | Action |
| --- | --- |
| `Super+Space` | application finder (Spotlight-like) |
| `Super+Return` | terminal |
| `Super+Q` | close active window |
| `Super+H` | minimize active window |
| `Super+L` | lock screen |
| `Super+1..4` | switch workspace |
| `Super+Left/Right` | tile window left/right |
| `Super+Shift+3` | full-screen screenshot |
| `Super+Shift+4` | region screenshot |

`wmctrl` and `xflock4` do the window/lock work. Change or remove them in
**Settings → Keyboard → Application Shortcuts**; they are ordinary
`/commands/custom/...` and `/xfwm4/custom/...` entries in the
`xfce4-keyboard-shortcuts` channel.

`Super+Space` does not clash with the fcitx5 default (`Ctrl+Space`).

## Font scaling

`/Xft/DPI` is set to `112640` (110 × 1024). The panel is ~141 PPI, so 96 DPI
looks small; 110 is a moderate step that does not break panel layouts. Adjust
in **Settings → Appearance → Fonts → Custom DPI**, or:

```bash
xfconf-query -c xsettings -p /Xft/DPI -s 120
```

## TearFree

`/etc/X11/xorg.conf.d/20-mba12-tearfree.conf` installs the modesetting driver's
`TearFree` option. On the current stack Xorg logs
`(WW) modeset(0): Option "TearFree" is not used`, so the file is harmless but
does **not** remove tearing. The maintenance pass left it in place rather than
pretending it works; if tearing matters, try a compositor (`picom`) instead.
The drop-in only takes effect after a logout/X restart.

If X fails to start after installing it, switch to a TTY
(`Ctrl+Alt+F2`), log in, and remove the file:

```bash
sudo rm /etc/X11/xorg.conf.d/20-mba12-tearfree.conf
sudo systemctl restart lightdm
```

## Firefox hardware video decode

Step 70 writes this into the default profile's `user.js`:

```js
user_pref("media.ffmpeg.vaapi.enabled", true);
user_pref("gfx.x11-egl.force-enabled", true);
user_pref("widget.dmabuf.force-enabled", true);
```

Ivy Bridge has no iHD support; the working driver is the legacy **i965**
(verified with `vainfo`: iHD init fails, i965 loads). Restart Firefox, then
check `about:support` — the Media section should report hardware decoding, and
a 1080p video should cost far less CPU than before.

If video shows corruption, set `media.ffmpeg.vaapi.enabled` to `false` in
`about:config` and remove the line from `user.js`; playback falls back to the
software decoder.

## Night light

`~/.config/autostart/mba12-night-light.desktop` runs
`~/.local/bin/night-light`, which switches gammastep between a neutral
6500 K and a warm 4000 K **by local clock time** (20:00–07:00). Nothing is
looked up and no coordinates are stored.

The window and strength are environment overrides; put them in the autostart
`Exec=`:

```bash
Exec=sh -c 'NIGHT_START=21:00 NIGHT_END=06:30 NIGHT_TEMP=3500 night-light'
```

Disable or remove the autostart entry to turn it off.

## Keyboard backlight idle

`~/.local/bin/kbd-backlight-idle` (autostarted) turns the keyboard backlight
off after 60 s without input and restores the previous level on the next
event. It needs the udev rule and `video` group from step 40; without them it
exits silently.

To change the timeout, edit the autostart `Exec=` line:

```
Exec=sh -c 'KBD_IDLE_TIMEOUT=120 kbd-backlight-idle'
```

## Reverting

```bash
# per-user settings back to defaults
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/dpms-on-battery-sleep -r
# remove the desktop files
rm /etc/X11/xorg.conf.d/40-mba12-touchpad.conf /etc/X11/xorg.conf.d/20-mba12-tearfree.conf
rm ~/.config/autostart/mba12-night-light.desktop ~/.config/autostart/mba12-kbd-idle.desktop
# Firefox: remove the three user_pref lines from user.js
```

Log out and back in afterwards.
