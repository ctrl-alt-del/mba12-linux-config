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
| Lid | On battery / on AC | suspend / lock screen (keep running) |
| Critical battery | Action | shut down (hibernate is unavailable) |
| Panel battery label | Percentage + remaining time | shown on battery/discharging; hidden by XFCE when full/AC |
| Clipboard history | Clipman daemon + `Super+Shift+V` | 30 text entries, 5 images, saved across logout |
| Panel / notifications | Remove redundant notification bell; keep app indicators | Popups top-right, 5 s, fade, active monitor |
| Power profile | `mba-power` picker | `auto` at install, `Super+Shift+P` |
| Battery care | 80 % charge notification | once per AC plug-in |
| Lock screen | `light-locker` → LightDM `slick-greeter` | same UI as cold-boot login; `mba-display-wake` recovers the display |
| Display | `Xft/DPI` | 96 (stock) |
| Window buttons | xfwm4 layout + theme | close/min/max (red/yellow/green) on the left, menu on the right |
| Trackpad | Xorg/libinput options | see below |
| Rendering | TearFree | installed, but ignored on this Xorg stack |
| Firefox | VA-API | on (i965) |
| Night light | clock-based helper | 20:00–07:00, 4000 K |
| Keyboard light | idle off | 60 s |
| Volume keys | HUD + 16 steps | unmute on up/down, cap 100% |

## Idle and lid policy

Step 70 sets:

```bash
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/dpms-on-battery-sleep -s 5
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/dpms-on-battery-off   -s 10
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/inactivity-on-battery  -s 20
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/critical-power-level   -s 5
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/critical-power-action  -s 4
```

The action is the `XfpmShutdownRequest` enum: `0` nothing, `1` suspend,
`2` hibernate, `3` ask, `4` shut down (the settings dialog lists the choices
in a different order). `4` shuts down cleanly at 5 %; hibernate is not usable
on this install (swap 1.9 GiB < 8 GiB RAM). If you later grow swap
(`docs/power.md`), change the action to `2` and the level to taste. UPower
carries the same policy as a backstop (`docs/power.md`); the old value `3`
(ask) is deliberately abandoned because the dialog can be invisible while the
screen is locked.

Lid actions are asymmetric: suspend on battery (value `1`), lock the screen
and keep running on AC (value `3`, "lock screen"). On the charger the Air is
used with the lid shut, so closing it there must not end the session; the
lock screen still asks for the password when the lid opens. Both values
are written explicitly so a manual change is reset on the next run. "Lock
screen when going to sleep" stays enabled. Removing the charger while the lid
is already shut suspends through a udev helper, so the machine does not keep
running on battery with the panel off. The lid-close wake bug and the
hook that fixes it are described in [power.md](power.md).

Change anything in **Settings → Power Manager**, or with `xfconf-query`; the
step is idempotent and reports `unchanged:` for keys that already match.

## Screen locking

Locking uses Linux Mint's default `light-locker`, which hands the screen to
the LightDM greeter (`slick-greeter`) on a second VT. Locking and unlocking
therefore show the same greeter UI as a cold boot: Mint-Y-Aqua theme with the
macOS wallpaper configured in `/etc/lightdm/slick-greeter.conf`.

Step 70 configures:

- The old `~/.config/autostart/light-locker.desktop` (`Hidden=true` override)
  is removed so Mint's stock `/etc/xdg/autostart/light-locker.desktop` starts
  the locker; `lock-on-suspend` and `lock-on-lid` are enabled in GSettings.
- `~/.config/autostart/xfce4-screensaver.desktop` keeps `xfce4-screensaver`
  disabled so two lockers do not compete; its idle activation is also off in
  xfconf.
- `/general/LockCommand` (used by `xflock4` and Super+L) is set to
  `light-locker-command -l`.

### Display recovery after unlock

On this Air the VT hand-off back to the session X server has sometimes left
the panel dark while the session kept running. `mba-display-wake` (autostart
entry `mba12-display-wake.desktop`) watches the session's logind `Unlock`
signal, the session `Active=true` property change after LightDM exits the
greeter, and light-locker's ScreenSaver `ActiveChanged` signal; it debounces
the burst and runs `xset dpms force on`, `xset s reset`, `xrandr --auto` and
`xrefresh` on the session display. The same recovery can be run by hand:

```bash
mba-display-wake --wake
```

If the panel still stays dark, switch to a text console with `Ctrl+Alt+F2` and
back with `Ctrl+Alt+F7`; the session is still running. As a last-resort
workaround, stop locking before sleep (lock with Super+L after the screen is
back):

```bash
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/lock-screen-suspend-hibernate -s false
gsettings set apps.light-locker lock-on-suspend false
```

That trades the password prompt on wake for a reliably returning screen; it
is a workaround, not a fix. Check the lock setup with:

```bash
xfconf-query -c xfce4-session -p /general/LockCommand
gsettings get apps.light-locker lock-on-suspend
pgrep -af 'light-locker|mba-display-wake'
```

Removable drives are deliberately **not** auto-mounted
(`/thunar-volman/automount-drives/enabled false`). Thunar's volume manager
mounts every partition that appears and does not honour the udisks auto-mount
hint; after resume the SD card reader re-enumerates and thunar-volman popped
the LUKS passphrase dialog on top of the lock screen. The locker holds the
input grab, so neither the dialog nor the password field behind it could be
used. Mount a drive by clicking it in Thunar; optical media still automounts.
If you would rather have USB drives mounted automatically, set
`/thunar-volman/automount-drives/enabled` back to `true`; the encrypted SD
card will then prompt again after resume.

### Look

Locking now shows the same `slick-greeter` as a cold boot: it follows the
system Mint‑Y‑Aqua theme and reads its background from
`/etc/lightdm/slick-greeter.conf` (kept at the macOS wallpaper). The old
macOS-inspired CSS skin for `xfce4-screensaver` was removed, so login and
unlock stay on stock Mint styling.

The circular fallback avatar remains at `~/.face` (symlink to
`dotfiles/.face`); AccountsService pictures in Settings → Users take
precedence. To use a real photo instead:

```bash
rm ~/.face && cp ~/Pictures/me.jpg ~/.face
```

### Rejected alternatives

- **i3lock, betterlockscreen or swaylock.** They do not integrate with
  `xfce4-power-manager`'s lock-on-suspend or with `xflock4`, need another
  suspend hook, and would not match the cold-boot `slick-greeter` UI.
- **A global macOS GTK theme (WhiteSur and similar).** Restyles every GTK
  application and adds a large external dependency just for the greeter.
- **Setting the avatar through AccountsService.** It works, but the picture
  lives outside the repo and would have to be redone on every reinstall.
  AccountsService still wins over `~/.face` when a picture is set.

## Touchpad

The rationale and unit details are in
[touchpad-tuning.md](touchpad-tuning.md).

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
| `AccelProfile` | `custom` | use the macOS-style curve below |
| `AccelStepMotion` | 2.0 | curve x-spacing, in bcm5974 units/ms |
| `AccelPointsMotion` | 22 values | pointer gain ~0.25x at slow, ~0.90x at fast |
| `AccelStepScroll` | 1.0 | scroll curve x-spacing, ~10.8 mm/s per point |
| `AccelPointsScroll` | 48 values | scroll gain ~0.11x slow, ~0.25x fling |
| `ScrollPixelDistance` | 20 | scrolling distance; lower = faster (15 was too fast) |

The pointer curve is tuned for this panel, not a generic 1000-dpi mouse.
bcm5974 is ~92.8 units/mm. The custom filter works in raw units on both
sides, but the X server consumes its output as 1000-dpi pixels, so the
effective normalized gain is `(y/x) * 92.8/39.37 ≈ (y/x) * 2.36`. The curve
is ~0.25x at 20 mm/s, rising to ~0.90x at fast flicks. Scroll is the same
raw-unit domain, so its gain is just `y/x`; the old adaptive filter's 0.267x
was normalized and is only ~0.113x in raw units. The scroll curve starts at
~0.11x for slow, precise movement and rises to ~0.25x for a fling; it is
deliberately capped well below the pointer curve.
`AccelProfile custom` ignores `AccelSpeed`, so that option is deliberately
absent; adding it back does nothing. The same profile also owns scrolling:
without `AccelStepScroll`/`AccelPointsScroll`, libinput's scroll filter falls
back to 1:1 and two-finger scrolling is roughly 3.7x too fast.

X11 scroll events are still wheel-sized unless the client consumes XInput2;
Firefox needs `MOZ_USE_XINPUT2=1` for that (see below).

Step 45 also applies the live equivalents with `xinput`, so the current
session feels it before you log out. The Xorg file is what survives a reboot.

To tune live:

```bash
xinput set-prop bcm5974 "libinput Accel Custom Motion Step" 2.0
xinput set-prop bcm5974 "libinput Accel Custom Motion Points" \
  0.000 0.216 0.490 1.034 1.731 2.598 3.550 4.546 5.541 6.493 7.360 8.255 \
  9.092 9.943 10.709 11.474 12.238 13.003 13.768 14.533 15.298 16.063
xinput set-prop bcm5974 "libinput Accel Custom Scroll Step" 1.0
xinput set-prop bcm5974 "libinput Accel Custom Scroll Points" \
  0.000 0.110 0.221 0.332 0.444 0.558 0.674 0.792 0.913 1.037 1.165 1.296 \
  1.432 1.572 1.718 1.868 2.025 2.188 2.358 2.534 2.718 2.910 3.109 3.318 \
  3.535 3.761 3.998 4.244 4.501 4.769 5.048 5.339 5.641 5.956 6.284 6.626 \
  6.980 7.349 7.732 8.130 8.543 8.972 9.416 9.877 10.354 10.849 11.361 \
  11.891
xinput set-prop bcm5974 "libinput Accel Profile Enabled" 0 0 1
xinput set-prop bcm5974 "libinput Scrolling Pixel Distance" 20
xinput list-props bcm5974 | grep -E 'Accel Custom|Scrolling Pixel'
```

X11/libinput has no momentum/inertial scrolling and no three-finger drag;
the curve and scroll distance above get the pointer and scroll feel as close
as this stack allows. The Apple touch-size quirk already handles palm
rejection.

To revert just the curve, set `libinput Accel Profile Enabled` back to
`1 0 0` for the current session, remove `AccelProfile`, `AccelStepMotion`,
`AccelPointsMotion`, `AccelStepScroll`, and `AccelPointsScroll` from
`/etc/X11/xorg.conf.d/40-mba12-touchpad.conf`, and log out/back in. To drop
all touchpad tuning, delete that file and log out/back in.

## Mac-style shortcuts

Command stays `Super` (the Mac layout is unchanged); these are added on top of
the existing `Super+E/P/R` bindings:

| Keys | Action |
| --- | --- |
| `Super+Space` | rofi combined search: apps + commands + windows (top-right) |
| `Super+Tab` | rofi window switcher (top-right); `Alt+Tab` stays XFWM's native cycle |
| Show windows key | rofi window switcher (top-right) |
| App launcher key | rofi application launcher (top-right) |
| `Super+R` | rofi command runner |
| `Super+Return` | terminal |
| `Super+Q` | close active window |
| `Super+H` | minimize active window |
| `Super+L` | lock screen |
| `Super+1..4` | switch workspace |
| `Super+Left/Right` | tile window left/right |
| `Super+Up` | maximize / restore active window |
| `Super+Down` | unmaximize active window |
| `Super+Alt+1..4` | tile window to top-left / top-right / bottom-left / bottom-right |
| `Super+Shift+3` | full-screen screenshot → `~/Desktop` + clipboard + notification |
| `Super+Shift+4` | region screenshot → `~/Desktop` + clipboard + notification |
| `Super+Shift+P` | power profile picker (`mba-power menu`; xfconf key uses uppercase `P`) |

`wmctrl` and `xflock4` do the window/lock work. Change or remove them in
**Settings → Keyboard → Application Shortcuts**; they are ordinary
`/commands/custom/...` and `/xfwm4/custom/...` entries in the
`xfce4-keyboard-shortcuts` channel.

Workspace and window-management shortcuts (`Super+1..4`, `Super+Left/Right`,
`Super+Up/Down`, `Super+Alt+1..4`) call `bin/mba-window` through
`/commands/custom` rather than xfwm4's own Super grabs: the XFCE `Super_L`
single-key shortcut intercepts Super combos before xfwm4 sees them. The
helper uses `wmctrl` and the current workspace work area.

Step 70 also sets the xfwm4 window-button layout to `CHM|O`: close,
minimize and maximize on the left, matching macOS, with the window menu on
the right. It builds a per-user theme `~/.themes/Mint-Y-Aqua-Mac` that
symlinks Mint-Y-Aqua's assets and overlays red/yellow/green button PNGs from
`config/xfwm4-macos/`; the system Mint-Y-Aqua theme is untouched. The stock
layout/theme are `O|HMC` and `Mint-Y-Aqua`; revert with:

```bash
xfconf-query -c xfwm4 -p /general/button_layout -s 'O|HMC'
xfconf-query -c xfwm4 -p /general/theme -s 'Mint-Y-Aqua'
rm -rf ~/.themes/Mint-Y-Aqua-Mac
```

The screenshot shortcuts call `bin/mba-screenshot` (symlinked to
`~/.local/bin/mba-screenshot`). It saves a timestamped PNG to `~/Desktop`
(override with `MBA_SCREENSHOT_DIR`), copies it to the clipboard with `xclip`,
and sends a notification; a cancelled region selection exits quietly. On the
US keymap xfce4-keyboard-shortcuts stores the bindings as
`<Super><Shift>numbersign` and `<Super><Shift>dollar`. If the helper is missing
(desktop-only run before dotfiles), step 70 falls back to the plain
`xfce4-screenshooter -f` / `-r` shortcuts. Run it manually with
`mba-screenshot full` or `mba-screenshot region`.

`Super+Space` does not clash with the fcitx5 default (`Ctrl+Space`).

Pressing Super alone no longer opens the Whisker menu. Xfce ships a read-only
`/commands/default/Super_L` binding for that menu, so step 70 overrides the
user-level `/commands/custom/Super_L` with `/bin/true`; Super still works as
a modifier for every `Super+...` shortcut. An empty value is deliberately not
used: xfsettingsd shows a “Failed to launch shortcut” dialog for an empty
command. To restore the old behaviour, set
`/commands/custom/Super_L` to `xfce4-popup-whiskermenu` (or delete the custom
entry) and restart xfsettingsd.

## Rofi launcher

`rofi` is the primary Spotlight-like launcher, installed by step 10. Step 60
symlinks the configuration:

| Path | Purpose |
| --- | --- |
| `dotfiles/.config/rofi/config.rasi` | window/run modes plus the drun app launcher, Papirus icons, fuzzy sorting |
| `dotfiles/.config/rofi/macos.rasi` | top-right Spotlight-style theme |
| `bin/mba-rofi` | mode wrapper used by the shortcuts |
| `bin/mba-rofi-keys` | raw-XInput2 watcher for same-key close / cross-key switch |

`XF86LaunchA` (the top-row show-windows key) runs `mba-rofi windows`,
`XF86LaunchB` (the app-launcher key) runs `mba-rofi apps`, `Super+Space`
runs `mba-rofi all` (rofi `combi` across `drun`, `run` and `window`),
`Super+R` runs `mba-rofi run`, and `Super+Tab` runs `mba-rofi windows` (the
xfwm4 default binding for that key is disabled with an empty custom value,
leaving `Alt+Tab` on the native cycle). Every mode uses the same top-right
Spotlight-style panel (`macos.rasi`).

The application launcher uses rofi's built-in `drun` mode. Matching is
restricted to `name`, `generic`, and `exec` (`drun-match-fields`), not rofi's
default keywords/categories: Xfce's Appearance entry carries a very large
`Keywords=` list, so the default made it appear for almost any query.

The plain `F3`/`F4` keysyms emitted by `Fn+F3`/`Fn+F4` are intentionally
left unbound, so the hardware labels drive rofi and the function-key
combinations stay free. The wrapper passes the
theme explicitly, so it also works before the desktop's first session. The stock
`xfce4-appfinder` is kept as the `Alt+F2`/`Alt+F3` fallback; nothing removes
it, and the menu entries still work normally.

Pressing the show-windows key again closes rofi; pressing the app-launcher key
while the window switcher is open switches to the application launcher (and
the reverse also works). Rofi grabs the keyboard while it is open, so the Xfce
shortcuts cannot see that second press. `bin/mba-rofi` starts
`bin/mba-rofi-keys` for the lifetime of each rofi process; the watcher reads
raw XInput2 key events, which are still delivered while rofi holds the grab.

All modes use the same top-right panel. Rofi cannot reproduce the macOS
material blur, so the panel uses a translucent dark surface instead; the
window switcher shows window titles and icons, and the app launcher shows
Papirus icons.

The watcher uses the two keycodes captured on this machine: `128`
(`XF86LaunchA`, show windows) and `212` (`XF86LaunchB`, app launcher). It needs
`xinput` (xcffib/X11 utilities are already part of the desktop packages). If the
physical keys are remapped, update `KEY_WINDOWS`/`KEY_APPS` in
`bin/mba-rofi-keys` to match `xinput test-xi2 --root`. The `Super+Space` and
`Super+R` entries get the same close/switch behaviour while they are open;
`run` has no same-key mode, so either key switches to windows/apps.

The panel deliberately has no blurred backdrop: Xfce's compositor does not
provide the macOS material blur, so it uses a translucent dark surface. To
revert the `Super+Space` combined search alone, set
`/commands/custom/<Super>space` back to `$HOME/.local/bin/mba-rofi apps`. To
remove the launcher entirely, remove the
`XF86LaunchA`/`XF86LaunchB`/`Super+Space`/`Super+R` custom entries, remove the
`/commands/custom/Super_L` override, and delete the `~/.config/rofi` symlinks;
then restart xfsettingsd.

## Thunar context menu

Step 60 links `dotfiles/.config/Thunar/uca.xml`, backed up if a local file
already exists. The curated menu keeps:

- **Open in Terminal** (`exo-open` in the selected folder)
- **Search** (Catfish, local only, launched on the selected folder)
- **Verify** (`mint-iso-verify`, only shown on ISO files)
- **Copy Path** (new helper `mba-copy-path`, copies selected path(s) with xclip)
- **Open in Sublime Text** (`subl`, opens selected files/folders)

The risky or rarely useful `Open as Root` and `Create a Link` actions are
removed. To restore the previous menu, restore the backup copy from
`~/.dotfiles-backup-*/config/Thunar/uca.xml` over the symlink.

## Panel and notifications

The extra `notification-plugin` panel item (the permanent bell button) is
removed from `/panels/panel-1/plugin-ids`; actual notifications still come
from `xfce4-notifyd`, configured top-right, 5 second timeout, fading, and on
the active monitor. The network, Bluetooth, battery, volume and clock plugins
stay untouched. To restore the bell, append `9` back to the `plugin-ids` array
and run `xfce4-panel -r`.

## Clipboard history

Step 10 installs `xfce4-clipman-plugin` (which pulls in the `xfce4-clipman`
daemon and the `xfce4-popup-clipman` command). Its packaged autostart entry is
`Hidden=true` because it normally expects the Xfce panel plugin to start it,
so step 70 installs `~/.config/autostart/mba12-clipman.desktop` instead and
configures the daemon through the `xfce4-panel` channel:

```text
/plugins/clipman/settings/save-on-quit                  true
/plugins/clipman/settings/max-texts-in-history          30
/plugins/clipman/settings/max-images-in-history         5
/plugins/clipman/settings/add-primary-clipboard         false
/plugins/clipman/settings/persistent-primary-clipboard  false
/plugins/clipman/settings/history-ignore-primary-clipboard true
/plugins/clipman/tweaks/popup-at-pointer                true
```

`Super+Shift+V` runs `xfce4-popup-clipman`, opening the history menu at the
mouse pointer; clicking an entry copies it back to the clipboard. If the
helper is missing, step 70 warns and skips the configuration. To remove it,
delete `~/.config/autostart/mba12-clipman.desktop`, remove the
`/commands/custom/<Super><Shift>V` shortcut, and optionally
`sudo apt remove xfce4-clipman-plugin`.

## Whisker menu icon

Step 70 gives the Whisker menu button an Apple-style silhouette instead of the
Mint distributor logo:

| Path | Purpose |
| --- | --- |
| `dotfiles/.local/share/icons/hicolor/scalable/apps/mba12-apple.svg` | white 24 px Apple mark |
| `scripts/70-desktop.sh` | sets `/plugins/<whisker>/button-icon` to that absolute path and restarts the panel once |

The icon is referenced by absolute path, so it does not depend on a user
`hicolor` cache. The glyph is white for the dark panel; if you switch to a light
panel theme, change its `fill` or use a dark variant.

This changes only the Whisker menu button. The LightDM login greeter, GRUB/boot
splash, Mint Welcome/Update Manager/About dialogs and the Mint-Y
`distributor-logo` are system or theme assets. Changing those needs root,
touches more than this repo's per-user desktop settings, and is not done here.

To revert, remove the property and restart the panel:

```bash
xfconf-query -c xfce4-panel -p /plugins/plugin-1/button-icon -r
xfce4-panel -r
```

If the Whisker plugin is not `plugin-1`, find it with
`xfconf-query -c xfce4-panel -l -v | awk '$2 == "whiskermenu"'`.

## Volume keys and HUD

The XFCE panel's pulseaudio plugin grabs `XF86Audio*` through keybinder, not
through `xfce4-keyboard-shortcuts`, so it owns the keys even though no shortcut
entry is visible. Step 70 disables that one switch and rebinds the keys through
`xfsettingsd`:

| Keys | Action |
| --- | --- |
| `F11` / `XF86AudioLowerVolume` | lower one 1/16 step; at the bottom, mute |
| `F12` / `XF86AudioRaiseVolume` | unmute, then raise one 1/16 step |
| `F10` / `XF86AudioMute` | toggle sink mute |
| `XF86AudioMicMute` | toggle the default microphone mute |

`mba-volume` uses exactly 16 steps (6.25% each), never exceeds 100%, and
unmutes on either volume key. That last part is the macOS behaviour: pressing
up while muted restores sound and raises the level in one press. At the bottom
of the scale the sink is muted, so the HUD switches to its `Mute` view; pressing
down again at zero keeps that view. Pressing mute at zero restores the level
that was showing before the transition to zero (or one step if no level was saved).
The panel slider and scroll wheel are capped at 100% through the plugin's
`volume-max`.

`mba-osd` is a small resident GTK3 daemon. It draws a 176×176 translucent
rounded HUD in the centre of the screen, with a speaker icon and 16 white
blocks; the mute state replaces the blocks with `Mute`. The HUD holds for
1.5 s and fades when the compositor supports it. It is autostarted with
`mba12-osd.desktop`; if it is not running yet, `mba-volume` starts it on the
first key press.

Useful checks:

```bash
mba-volume status                  # 56% muted=no blocks=9/16
mba-volume set 40                  # absolute, rounded to a 1/16 step
mba-volume mute
MBA_NO_OSD=1 mba-volume up         # change volume without the HUD
pgrep -af mba-osd
```

The helper is `~/.local/bin/mba-volume`; `mba-osd` is the daemon beside it.
The shortcut values are ordinary `/commands/custom/XF86Audio*` entries in
`xfce4-keyboard-shortcuts`.

To revert to the panel plugin's built-in keys, re-enable its shortcuts, remove
the custom entries, and drop the HUD autostart:

```bash
xfconf-query -c xfce4-panel -p /plugins/plugin-12/enable-keyboard-shortcuts -s true
for key in XF86AudioRaiseVolume XF86AudioLowerVolume XF86AudioMute XF86AudioMicMute; do
  xfconf-query -c xfce4-keyboard-shortcuts -r -p "/commands/custom/$key"
done
rm ~/.config/autostart/mba12-osd.desktop
```

`plugin-12` is the pulseaudio plugin on this install; if the panel layout
changes, find the plugin with:

```bash
xfconf-query -c xfce4-panel -l | grep enable-keyboard-shortcuts
```

## Screen brightness and keyboard backlight

F1/F2 change the screen backlight and F5/F6 change the keyboard backlight in
the same 16-step style as the volume keys. `xfce4-power-manager` normally
grabs `XF86MonBrightness*` (and the keyboard brightness keys) itself and shows
its own notification bubble. Step 70 sets
`/xfce4-power-manager/handle-brightness-keys` to `false`, rebinds the keys
through `xfsettingsd`, and restarts the running power manager so it releases
the old keybinder grabs. Without that restart the first apply keeps the old
behaviour until the next login.

| Keys | Action |
| --- | --- |
| `F1` / `XF86MonBrightnessDown` | lower the screen backlight one 1/16 step (minimum one segment) |
| `F2` / `XF86MonBrightnessUp` | raise the screen backlight one 1/16 step |
| `F5` / `XF86KbdBrightnessDown` | lower the keyboard backlight one 1/16 step (0 = off) |
| `F6` / `XF86KbdBrightnessUp` | raise the keyboard backlight one 1/16 step |
| `XF86KbdLightOnOff` | toggle the keyboard backlight |

The helpers keep their older percentage-style commands for scripts:
`mba-bright up|down [percent]` and `kbd-backlight up|down [step]`. The key
bindings use `step`, which is exactly one 1/16 HUD segment:

```bash
mba-bright blocks                  # 9/16
mba-bright step up --osd
kbd-backlight blocks               # 4/16
kbd-backlight step down --osd
```

`mba-osd` switches its icon and state file by mode: a sun for screen
brightness, a keyboard for the keyboard backlight, and the speaker for volume.
The same resident daemon serves all three.

To revert to the power manager's built-in brightness keys:

```bash
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/handle-brightness-keys -s true
for key in XF86MonBrightnessUp XF86MonBrightnessDown XF86KbdBrightnessUp XF86KbdBrightnessDown XF86KbdLightOnOff; do
  xfconf-query -c xfce4-keyboard-shortcuts -r -p "/commands/custom/$key"
done
xfce4-power-manager --restart
```

## Font scaling

`/Xft/DPI` is left at the stock `96`. The panel is ~141 PPI, so 110 can be
used if you prefer larger text, but it was a little too large here. Xfce
clamps values above 500, so do **not** use the old `110 × 1024 = 112640`
form here; xfsettingsd would publish a 500 DPI XSETTINGS value and every GTK
window would render huge. Adjust in **Settings → Appearance → Fonts → Custom
DPI**, or:

```bash
xfconf-query -c xsettings -p /Xft/DPI -s 96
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

## Firefox pixel scrolling

Firefox's X11 backend only consumes XInput2 scroll valuators when
`MOZ_USE_XINPUT2=1` is in its environment. Step 70 installs a user-level
`~/.local/share/applications/firefox.desktop` override whose `Exec` lines
start with `env MOZ_USE_XINPUT2=1`, so menu launches use pixel scrolling.
Without it, the same libinput deltas arrive as legacy wheel clicks — about
three lines per click — even when `general.smoothScroll` is `true`.

A pinned Xfce panel launcher is a **cached copy** of its source desktop
entry, so installing the override alone does not change an existing panel
icon. Step 70 also rewrites any `~/.config/xfce4/panel/launcher-*/*.desktop`
that still starts plain `firefox`. After running it, restart the panel (or
re-login) and **fully quit and reopen Firefox**; opening only a new window
reuses the old process, whose environment cannot change.

Session restore is a separate path: Xfce launches Firefox from its saved
session command (`/usr/bin/firefox ...`), bypassing the desktop entry. The
repo's `dotfiles/.xsessionrc`, linked to `~/.xsessionrc` by step 60, exports
`MOZ_USE_XINPUT2=1` for the whole X session. `/etc/X11/Xsession` sources it
before `xfce4-session` starts, so a browser restored after a crash or an
unexpected shutdown keeps pixel scrolling. Log out and back in once after
installing; the line does not affect an already-running session.

Check or launch manually:

```bash
grep MOZ_USE_XINPUT2 ~/.xsessionrc
grep MOZ_USE_XINPUT2 ~/.local/share/applications/firefox.desktop
grep MOZ_USE_XINPUT2 ~/.config/xfce4/panel/launcher-*/*.desktop
tr '\0' '\n' < /proc/$(pgrep -n xfce4-session)/environ | grep MOZ_USE_XINPUT2
MOZ_USE_XINPUT2=1 firefox
```

To revert, delete the user-level desktop entry, restore the launcher backup,
and restart Firefox and the panel; the system entry returns.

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

Step 70 masks the packaged `gammastep.service` and
`gammastep-indicator.service` user units (they are enabled globally in
`/etc/systemd/user`) so `night-light` is the only controller of colour
temperature. Disable or remove the autostart entry to turn the feature off.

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
