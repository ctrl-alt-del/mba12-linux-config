# Chinese input: fcitx5 + Pinyin

This machine runs Xfce on X11 with an English locale: the interface stays
English, and Chinese is typed on demand. Step 35 installs **fcitx5**
with the Pinyin engine and selects it for the session.

## Why fcitx5

| | fcitx5 | ibus-libpinyin |
| --- | --- | --- |
| Session fit | X11 + Xfce, GTK and Qt frontends | GNOME-oriented |
| Pinyin engine | `fcitx5-chinese-addons` (pinyin, shuangpin, table, cloud) | libpinyin |
| Footprint | 41 packages, ~54 MB, no recommends | smaller |
| Status | actively maintained | maintained |

Either is fine; **running both is not**. Two IME daemons exporting
`GTK_IM_MODULE`/`XMODIFIERS` at the same time is the usual reason an input
method "does not start", so the step installs only fcitx5 and never pulls
ibus in.

## What the step does

1. Installs `fcitx5`, `fcitx5-chinese-addons` (Pinyin + table engines),
   frontends for GTK2/3/4 and Qt5/6, `fcitx5-config-qt` and `im-config`,
   with `--no-install-recommends` (54 MB instead of 115 MB).
2. Writes `~/.xinputrc` with `run_im fcitx5`. This is the whole "default
   input method" setting: lightdm runs `/etc/X11/Xsession`, which sources
   `/etc/X11/Xsession.d/70im-config_launch`; that reads `~/.xinputrc`, exports
   `GTK_IM_MODULE=fcitx`, `QT_IM_MODULE=fcitx`, `XMODIFIERS=@im=fcitx` and
   starts `fcitx5 -d`. No `~/.xprofile` or autostart entry is needed.
3. Seeds `~/.config/fcitx5/profile` with a keyboard layout plus Pinyin as the
   default method — only if the file does not exist, so a tuned profile is
   never overwritten.
4. Checks for CJK fonts (already present here via `fonts-noto-cjk`).

```bash
sudo ./install.sh --apply --only ime
# then log out and back in
```

## Using it

| Key | Action |
| --- | --- |
| `Ctrl+Space` | enable / disable the input method |
| `Shift` (left) | switch Chinese / English while Pinyin is active |
| `Space` / number keys | commit the highlighted candidate |
| `,` `.` `-` `=` | page through candidates |
| tray icon | shows `中` / `A`, click to switch |

Pinyin is the default method, so after logging in `Ctrl+Space` then typing
`nihao` gives 你好.

## Configuring

```bash
fcitx5-configtool          # or: Settings -> Fcitx 5
```

- **Input Method** tab: add Shuangpin, Wubi, Cantonese, or extra layouts.
- **Addons** tab: Pinyin settings (fuzzy pinyin, cloud pinyin, candidate
  page size), theme, and the trigger key.
- Config lives in `~/.config/fcitx5/` (`profile`, `conf/pinyin.conf`).

## Verifying

```bash
pgrep -a fcitx5                 # daemon running?
fcitx5-remote -n                # current input method, e.g. pinyin
echo "$GTK_IM_MODULE"           # fcitx after a fresh login
fcitx5-diagnose                 # full report when something is off
```

`scripts/90-verify.sh` checks that the packages are installed, that
`~/.xinputrc` selects fcitx5 and that the profile has Pinyin enabled.

## Troubleshooting

- **No tray icon, Ctrl+Space does nothing.** The daemon is not running:
  `fcitx5 -d &` in a terminal. If that works, the session did not read
  `~/.xinputrc`; log out and back in, and confirm `im-config -m` lists
  `fcitx5`.
- **Works in some apps only.** That app started before fcitx5 — restart it.
  For Qt apps check `QT_IM_MODULE=fcitx` in the app's environment.
- **Chinese shows as boxes.** No CJK font: `sudo apt install fonts-noto-cjk`.
- **Nothing types after an update.** `fcitx5-diagnose` prints the env vars,
  the frontend modules it found, and the D-Bus state.
- **Want ibus instead.** `sudo apt install ibus-libpinyin`, then
  `im-config -n ibus`; do not install both frameworks at once.
