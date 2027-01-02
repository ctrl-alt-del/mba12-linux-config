#!/usr/bin/env bash
# 70-desktop.sh - the user-session half of the setup: idle/DPMS policy,
# Mac-style shortcuts, font scaling, Firefox hardware video decode, night
# light and the keyboard-backlight idle helper.
#
# Everything here is per-user and is written through the running session's
# D-Bus (xfconf). When install.sh runs under sudo, commands are re-executed
# as the invoking user with that user's session bus.

set -euo pipefail
# shellcheck source=../lib/common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"

step "70 | Desktop: idle policy, shortcuts, Firefox, night light"

if ! user_session_bus; then
  warn "no desktop session bus for '$MBA_TARGET_USER'; user settings need a logged-in session"
fi

# --- idle / DPMS / lid -----------------------------------------------------
# Deliberate lid policy: closing the lid suspends on battery and locks the
# screen on AC. On the charger the Air is used with the lid shut for long
# downloads or an external display, so AC must keep the session alive -- but
# it should still be locked when the lid opens again. Both values are written
# explicitly so a manual change is reset on the next run.
xfconf_set xfce4-power-manager /xfce4-power-manager/dpms-enabled bool true
xfconf_set xfce4-power-manager /xfce4-power-manager/dpms-on-battery-sleep uint 5
xfconf_set xfce4-power-manager /xfce4-power-manager/dpms-on-battery-off uint 10
xfconf_set xfce4-power-manager /xfce4-power-manager/dpms-on-ac-sleep uint 10
xfconf_set xfce4-power-manager /xfce4-power-manager/dpms-on-ac-off uint 20
xfconf_set xfce4-power-manager /xfce4-power-manager/inactivity-on-battery uint 20
xfconf_set xfce4-power-manager /xfce4-power-manager/inactivity-on-ac uint 0
# NetworkManager registers its own logind sleep inhibitor delay and sleeps
# itself. xfce4-power-manager's extra NetworkManager.Sleep D-Bus call is
# denied for non-root users by NM's D-Bus policy and produces the
# "Power Manager: AccessDenied: Permission denied" error; disable it.
xfconf_set xfce4-power-manager /xfce4-power-manager/network-manager-sleep bool false
xfconf_set xfce4-power-manager /xfce4-power-manager/lid-action-on-ac uint 3
xfconf_set xfce4-power-manager /xfce4-power-manager/lid-action-on-battery uint 1
xfconf_set xfce4-power-manager /xfce4-power-manager/lock-screen-suspend-hibernate bool true
# Critical battery: shut down cleanly instead of showing a dialog nobody may
# see. The values are the XfpmShutdownRequest enum: 0 nothing, 1 suspend,
# 2 hibernate, 3 ask, 4 shutdown. 5 % mirrors UPower's backstop in step 50.
xfconf_set xfce4-power-manager /xfce4-power-manager/critical-power-level uint 5
xfconf_set xfce4-power-manager /xfce4-power-manager/critical-power-action uint 4
# Panel battery label: 0 none, 1 percentage, 2 remaining time,
# 3 percentage and remaining time. XFCE hides the label by design while the
# battery reports Fully charged / AC-adapter; on battery it shows e.g.
# "77% - 3h 20m".
xfconf_set xfce4-power-manager /xfce4-power-manager/show-panel-label int 3
# A short power-button press should sleep/wake, not shut the machine down.
# Xfce's default (3) is shutdown; it takes the handle-power-key inhibitor so
# logind never gets the chance to act while the desktop is running.
xfconf_set xfce4-power-manager /xfce4-power-manager/power-button-action uint 1

# --- screen locking --------------------------------------------------------
# Use Linux Mint's light-locker (LightDM/slick-greeter) so locking and the
# cold-boot login window share the same greeter UI. light-locker's VT hand-off
# has historically left the panel dark after unlock/resume on this Air;
# mba-display-wake listens for light-locker's unlock signal and wakes the
# session display as soon as light-locker returns.
if command -v light-locker-command >/dev/null 2>&1; then
  # Older revisions hid Mint's system light-locker autostart; remove that
  # override so /etc/xdg/autostart/light-locker.desktop runs again.
  if [[ -e "$HOME/.config/autostart/light-locker.desktop" ]]; then
    if ((DRY_RUN)); then
      plan "remove obsolete override $HOME/.config/autostart/light-locker.desktop"
    else
      rm -f -- "$HOME/.config/autostart/light-locker.desktop"
      ok "removed: $HOME/.config/autostart/light-locker.desktop"
      _count change
    fi
  else
    ok "light-locker autostart: system default"
  fi
  if gsettings list-keys apps.light-locker >/dev/null 2>&1; then
    user_apply gsettings set apps.light-locker lock-on-suspend true
    user_apply gsettings set apps.light-locker lock-on-lid true
  else
    info "light-locker GSettings schema not installed; skipping its lock switches"
  fi
  xfconf_set xfce4-session /general/LockCommand string 'light-locker-command -l'

  # Keep xfce4-screensaver out of the session so two lockers do not compete.
  install_user_file "$HOME/.config/autostart/xfce4-screensaver.desktop" 0644 <<'EOF'
[Desktop Entry]
Type=Application
Name=Xfce Screensaver
Comment=Disabled by mba12-linux-config; light-locker uses the LightDM greeter.
Hidden=true
X-GNOME-Autostart-enabled=false
EOF
  # Older revision's supervisor entry is obsolete.
  if [[ -e "$HOME/.config/autostart/mba12-screensaver.desktop" ]]; then
    if ((DRY_RUN)); then
      plan "remove obsolete override $HOME/.config/autostart/mba12-screensaver.desktop"
    else
      rm -f -- "$HOME/.config/autostart/mba12-screensaver.desktop"
      ok "removed: $HOME/.config/autostart/mba12-screensaver.desktop"
      _count change
    fi
  fi
  # Keep the screensaver's idle path off in case something launches it by hand.
  xfconf_set xfce4-screensaver /saver/idle-activation/enabled bool false

  # Recover the display if light-locker's VT switch back leaves it dark.
  if [[ -x "$MBA_REPO_ROOT/bin/mba-display-wake" ]]; then
    install_user_file "$HOME/.config/autostart/mba12-display-wake.desktop" 0644 <<EOF
[Desktop Entry]
Type=Application
Name=Display wake after unlock
Comment=Wake the X display after light-locker unlocks (mba12-linux-config)
Exec=$HOME/.local/bin/mba-display-wake
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF
  else
    warn "mba-display-wake helper missing from the repo"
  fi
  if pgrep -u "$(user_uid)" -f '[x]fce4-screensaver' >/dev/null 2>&1; then
    warn "xfce4-screensaver still runs in this session; log out and back in to switch to light-locker"
  fi
else
  warn "light-locker is not installed; cannot use the LightDM greeter as the lock screen"
fi

# --- removable drives ------------------------------------------------------
# Thunar's volume manager mounts every partition that appears and does not
# honour the udisks auto-mount hint. After resume the SD card reader
# re-enumerates and thunar-volman asked for the LUKS passphrase on top of the
# lock screen; the locker holds the input grab, so neither the dialog nor the
# password field behind it could be used. Mount removable drives by hand from
# Thunar instead; optical media still automounts.
xfconf_set thunar-volman /automount-drives/enabled bool false

# --- window decorations ----------------------------------------------------
# macOS places close/minimize/maximize on the left with red/yellow/green
# circles. Build a per-user XFWM theme that symlinks Mint-Y-Aqua's assets and
# replaces only the close/hide/maximize PNGs from config/xfwm4-macos; the
# system theme stays untouched.
mac_theme="$HOME/.themes/Mint-Y-Aqua-Mac"
theme_src=/usr/share/themes/Mint-Y-Aqua/xfwm4
button_src="$MBA_REPO_ROOT/config/xfwm4-macos"
if [[ -d "$theme_src" && -d "$button_src" ]]; then
  if ((DRY_RUN)); then
    plan "build macOS-style xfwm4 button theme at $mac_theme"
  else
    mkdir -p -- "$mac_theme/xfwm4"
    for src in "$theme_src"/*; do
      name="${src##*/}"
      case "$name" in
        close-*.png|hide-*.png|maximize-*.png) continue ;;
      esac
      ln -sfn -- "$src" "$mac_theme/xfwm4/$name"
    done
    for src in "$button_src"/*.png; do
      install -m 0644 -- "$src" "$mac_theme/xfwm4/${src##*/}"
    done
    if [[ $EUID -eq 0 ]]; then
      chown -R -h -- "$MBA_TARGET_USER:$MBA_TARGET_GROUP" "$HOME/.themes" 2>/dev/null || true
    fi
    ok "built xfwm4 theme: Mint-Y-Aqua-Mac"
  fi
  xfconf_set xfwm4 /general/theme string 'Mint-Y-Aqua-Mac'
else
  warn "Mint-Y-Aqua xfwm4 theme or macOS button assets missing; keeping current theme"
fi
# XFWM's layout string lists buttons left-to-right with "|" as the title
# separator; keep the window menu button on the right so right-click access
# is preserved.
xfconf_set xfwm4 /general/button_layout string 'CHM|O'

# --- Mac-style shortcuts ---------------------------------------------------
keybind() { xfconf_set xfce4-keyboard-shortcuts "$1" string "$2"; }

# unbind PROP - disable an xfwm4 shortcut with an explicit empty custom value.
# Removing the custom key would fall back to the read-only default, so the
# empty string override is what lets xfsettingsd own the key instead.
unbind() {
  local prop="$1" current
  if as_user xfconf-query -c xfce4-keyboard-shortcuts -p "$prop" >/dev/null 2>&1; then
    current="$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "$prop" 2>/dev/null || true)"
    if [[ -z "$current" ]]; then
      ok "disabled: xfce4-keyboard-shortcuts $prop"
      return 0
    fi
    if ((DRY_RUN)); then
      plan "xfconf: xfce4-keyboard-shortcuts $prop = (disabled)"
      return 0
    fi
    as_user xfconf-query -c xfce4-keyboard-shortcuts -p "$prop" -s ''
  else
    if ! user_session_bus; then
      warn "no active session for '$MBA_TARGET_USER'; re-run after login: xfce4-keyboard-shortcuts $prop"
      return 0
    fi
    if ((DRY_RUN)); then
      plan "xfconf: xfce4-keyboard-shortcuts $prop = (disabled)"
      return 0
    fi
    as_user xfconf-query -c xfce4-keyboard-shortcuts -p "$prop" -n -t string -s ''
  fi
  ok "disabled: xfce4-keyboard-shortcuts $prop"
  _count change
}

# Command is Super (Mac layout preserved). Super+Space is wired with the
# rofi block below so a dotfiles-only run keeps the old appfinder fallback.
keybind '/commands/custom/<Super>Return'  'x-terminal-emulator'
keybind '/commands/custom/<Super>q'       'wmctrl -c :ACTIVE:'
keybind '/commands/custom/<Super>h'       'wmctrl -r :ACTIVE: -b add,hidden'
keybind '/commands/custom/<Super>l'       'xflock4'

# macOS-style screenshots: save to the Desktop, copy to the clipboard and
# notify. Keep the plain screenshooter commands as the fallback when the
# helper is not installed yet (a desktop-only run before dotfiles).
# On the US keymap Shift+3 is the numbersign keysym and Shift+4 is dollar;
# xfce4-keyboard-shortcuts matches those keysyms, not the unshifted digits.
if [[ -x "$HOME/.local/bin/mba-screenshot" ]]; then
  keybind '/commands/custom/<Super><Shift>numbersign' "$HOME/.local/bin/mba-screenshot full"
  keybind '/commands/custom/<Super><Shift>dollar' "$HOME/.local/bin/mba-screenshot region"
else
  warn "mba-screenshot missing; run --only dotfiles for the macOS-style screenshots"
  keybind '/commands/custom/<Super><Shift>numbersign' 'xfce4-screenshooter -f'
  keybind '/commands/custom/<Super><Shift>dollar' 'xfce4-screenshooter -r'
fi
# Older revisions used the unshifted digit names, which never matched a
# physical Shift+3/4 key press. Remove those stale entries.
for stale in '/commands/custom/<Super><Shift>3' '/commands/custom/<Super><Shift>4'; do
  if as_user xfconf-query -c xfce4-keyboard-shortcuts -p "$stale" >/dev/null 2>&1; then
    if ((DRY_RUN)); then
      plan "xfconf-query: remove stale shortcut $stale"
    else
      as_user xfconf-query -c xfce4-keyboard-shortcuts -p "$stale" -r
      ok "removed stale shortcut: $stale"
      _count change
    fi
  fi
done

# Power profile picker: Super+Shift+P opens the mba-power rofi menu.
# XFCE matches the shifted letter by its uppercase keysym (<Super><Shift>P),
# not the unshifted lowercase letter.
if [[ -x "$HOME/.local/bin/mba-power" ]]; then
  keybind '/commands/custom/<Super><Shift>P' "$HOME/.local/bin/mba-power menu"
  # Remove the old lowercase entry that never matched a physical Shift+P.
  if as_user xfconf-query -c xfce4-keyboard-shortcuts -p '/commands/custom/<Super><Shift>p' >/dev/null 2>&1; then
    if ((DRY_RUN)); then
      plan "remove stale shortcut /commands/custom/<Super><Shift>p"
    else
      as_user xfconf-query -c xfce4-keyboard-shortcuts -p '/commands/custom/<Super><Shift>p' -r
      ok "removed stale shortcut: /commands/custom/<Super><Shift>p"
      _count change
    fi
  fi
else
  warn "mba-power missing; run --only dotfiles to install the profile picker"
fi

# --- rofi launcher ---------------------------------------------------------
# The top-row show-windows key emits XF86LaunchA; the app-launcher key emits
# XF86LaunchB. Fn+F3/F4 emits the plain F3/F4 keysyms, which are intentionally
# left unbound so the hardware labels, not the Fn combinations, drive rofi.
# Super+Space mirrors the macOS Spotlight key; Super+R is the command runner.
# Keep xfce4-appfinder installed as the Alt+F2/Alt+F3 fallback.
#
# Xfce ships a read-only /commands/default/Super_L binding for the Whisker
# menu. Overriding it with a no-op is the only way to stop Super alone from
# opening that menu while leaving Super usable as a modifier for all the
# Super+... shortcuts above and below. /bin/true is intentional: an empty
# value makes xfsettingsd pop up "Failed to launch shortcut" on every press.
if [[ -x "$HOME/.local/bin/mba-rofi" ]]; then
  keybind '/commands/custom/XF86LaunchA'    "$HOME/.local/bin/mba-rofi windows"
  keybind '/commands/custom/XF86LaunchB'    "$HOME/.local/bin/mba-rofi apps"
  keybind '/commands/custom/<Super>space'   "$HOME/.local/bin/mba-rofi all"
  keybind '/commands/custom/<Super>r'       "$HOME/.local/bin/mba-rofi run"
  # macOS Cmd+Tab: use the same rofi window switcher as the show-windows key.
  # The system default binds <Super>Tab to xfwm4's switch_window_key, so clear
  # that custom action before xfsettingsd owns the command shortcut. Alt+Tab
  # remains xfwm4's native cycle_windows_key.
  keybind '/commands/custom/<Super>Tab'     "$HOME/.local/bin/mba-rofi windows"
  unbind '/xfwm4/custom/<Super>Tab'
  keybind '/commands/custom/Super_L'        '/bin/true'
  # Remove entries left by older revisions: plain F3/F4 hijacked the Fn
  # combinations, and XF86Tools/XF86Launch5 were the wrong F13/F14 aliases.
  for stale in /commands/custom/F3 /commands/custom/F4 \
               /commands/custom/XF86Tools /commands/custom/XF86Launch5; do
    if as_user xfconf-query -c xfce4-keyboard-shortcuts -p "$stale" >/dev/null 2>&1; then
      user_apply xfconf-query -c xfce4-keyboard-shortcuts -p "$stale" -r
    fi
  done
else
  warn "$HOME/.local/bin/mba-rofi missing; run --only dotfiles before desktop"
  warn "falling back to xfce4-appfinder on Super+Space"
  keybind '/commands/custom/<Super>space' 'xfce4-appfinder -c'
fi

# Workspaces/window management: command shortcuts through mba-window.
# XFCE's Super_L menu shortcut grab intercepts Super combos before xfwm4's
# own grabs, so use xfsettingsd commands (wmctrl) instead of xfwm4 actions.
if [[ -x "$HOME/.local/bin/mba-window" ]]; then
  for i in 1 2 3 4; do
    keybind "/commands/custom/<Super>$i" "$HOME/.local/bin/mba-window workspace $i"
  done
  keybind '/commands/custom/<Super>Left'  "$HOME/.local/bin/mba-window tile left"
  keybind '/commands/custom/<Super>Right' "$HOME/.local/bin/mba-window tile right"
  keybind '/commands/custom/<Super>Up'    "$HOME/.local/bin/mba-window maximize"
  keybind '/commands/custom/<Super>Down'  "$HOME/.local/bin/mba-window unmaximize"
  keybind '/commands/custom/<Super><Alt>1' "$HOME/.local/bin/mba-window tile top-left"
  keybind '/commands/custom/<Super><Alt>2' "$HOME/.local/bin/mba-window tile top-right"
  keybind '/commands/custom/<Super><Alt>3' "$HOME/.local/bin/mba-window tile bottom-left"
  keybind '/commands/custom/<Super><Alt>4' "$HOME/.local/bin/mba-window tile bottom-right"
  # Remove the old xfwm4 Super grabs that were shadowed by Super_L.
  for stale in '/xfwm4/custom/<Super>1' '/xfwm4/custom/<Super>2' \
               '/xfwm4/custom/<Super>3' '/xfwm4/custom/<Super>4' \
               '/xfwm4/custom/<Super>Left' '/xfwm4/custom/<Super>Right' \
               '/xfwm4/custom/<Super>Up' \
               '/xfwm4/custom/<Super><Alt>1' '/xfwm4/custom/<Super><Alt>2' \
               '/xfwm4/custom/<Super><Alt>3' '/xfwm4/custom/<Super><Alt>4'; do
    if as_user xfconf-query -c xfce4-keyboard-shortcuts -p "$stale" >/dev/null 2>&1; then
      if ((DRY_RUN)); then
        plan "remove stale xfwm4 shortcut $stale"
      else
        as_user xfconf-query -c xfce4-keyboard-shortcuts -p "$stale" -r
        ok "removed stale shortcut: $stale"
        _count change
      fi
    fi
  done
else
  warn "mba-window missing; run --only dotfiles for window management shortcuts"
  for i in 1 2 3 4; do
    keybind "/xfwm4/custom/<Super>$i" "workspace_${i}_key"
  done
  keybind '/xfwm4/custom/<Super>Left'  'tile_left_key'
  keybind '/xfwm4/custom/<Super>Right' 'tile_right_key'
  keybind '/xfwm4/custom/<Super>Up' 'maximize_window_key'
  keybind '/commands/custom/<Super>Down' 'wmctrl -r :ACTIVE: -b remove,maximized_vert,maximized_horz'
  keybind '/xfwm4/custom/<Super><Alt>1' 'tile_up_left_key'
  keybind '/xfwm4/custom/<Super><Alt>2' 'tile_up_right_key'
  keybind '/xfwm4/custom/<Super><Alt>3' 'tile_down_left_key'
  keybind '/xfwm4/custom/<Super><Alt>4' 'tile_down_right_key'
fi

# Screen brightness (F1/F2) and keyboard backlight (F5/F6). Use absolute
# paths: application shortcuts do not run a login shell.
#
# xfce4-power-manager grabs XF86MonBrightness* with keybinder and steps the
# backlight itself. It releases both display and keyboard brightness keys when
# handle-brightness-keys is false. Only do that when both helpers are present;
# a desktop-only run must not leave the machine with no brightness keys.
if [[ -x "$HOME/.local/bin/mba-bright" && -x "$HOME/.local/bin/kbd-backlight" ]]; then
  xfconf_set xfce4-power-manager /xfce4-power-manager/handle-brightness-keys bool false
  # A running instance keeps its keybinder grabs until it restarts; without
  # this, xfsettingsd never receives F1/F2/F5/F6 on the first apply.
  if ((!DRY_RUN)); then
    as_user xfce4-power-manager --restart >/dev/null 2>&1 ||
      as_user xfce4-power-manager --daemon >/dev/null 2>&1 || true
    # Give the restarted instance a moment to drop its old keybinder grabs;
    # xfsettingsd's grabs below fail silently if the power manager still owns
    # the keys.
    sleep 1
  fi
  keybind '/commands/custom/XF86MonBrightnessUp'   "$HOME/.local/bin/mba-bright step up --osd"
  keybind '/commands/custom/XF86MonBrightnessDown' "$HOME/.local/bin/mba-bright step down --osd"
  keybind '/commands/custom/XF86KbdBrightnessUp'   "$HOME/.local/bin/kbd-backlight step up --osd"
  keybind '/commands/custom/XF86KbdBrightnessDown' "$HOME/.local/bin/kbd-backlight step down --osd"
  keybind '/commands/custom/XF86KbdLightOnOff'     "$HOME/.local/bin/kbd-backlight toggle --osd"
else
  warn "$HOME/.local/bin/mba-bright or kbd-backlight missing; run --only dotfiles before desktop"
  warn "leaving xfce4-power-manager's brightness keys enabled"
fi

# --- volume keys -----------------------------------------------------------
# The panel plugin binds XF86Audio* through keybinder, not xfconf, so it has
# to release them before xfsettingsd can use our helper. Its shortcuts are a
# single all-or-nothing switch, hence the mic-mute key is rebound below too.
# Do not release them unless the helper is installed: on a desktop-only run
# that would leave the machine with no working volume keys at all.
audio_plugin="$(as_user xfconf-query -c xfce4-panel -l 2>/dev/null |
  sed -n 's#^/plugins/\(plugin-[0-9]\+\)/enable-keyboard-shortcuts$#\1#p' | head -n1 || true)"
if [[ -x "$HOME/.local/bin/mba-volume" ]]; then
  if [[ -n "$audio_plugin" ]]; then
    xfconf_set xfce4-panel "/plugins/$audio_plugin/enable-keyboard-shortcuts" bool false
    # The panel slider/scroll must not overdrive the sink to 150%.
    xfconf_set xfce4-panel "/plugins/$audio_plugin/volume-max" uint 100
  else
    warn "xfce4-pulseaudio-plugin not found; its keys may still be grabbed"
  fi
  keybind '/commands/custom/XF86AudioRaiseVolume' "$HOME/.local/bin/mba-volume up"
  keybind '/commands/custom/XF86AudioLowerVolume' "$HOME/.local/bin/mba-volume down"
  keybind '/commands/custom/XF86AudioMute'        "$HOME/.local/bin/mba-volume mute"
  keybind '/commands/custom/XF86AudioMicMute'     "$HOME/.local/bin/mba-volume mic-mute"
else
  warn "$HOME/.local/bin/mba-volume missing; run --only dotfiles before desktop"
  warn "leaving the panel plugin's volume keys enabled"
fi

# --- clipboard history -----------------------------------------------------
# Clipman's packaged autostart entry is Hidden=true (it expects a panel
# plugin to start the daemon). Start the daemon from a user autostart entry
# so clipboard history works without adding another panel icon. Settings live
# in the xfce4-panel channel under /plugins/clipman.
if command -v xfce4-clipman >/dev/null 2>&1; then
  install_user_file "$HOME/.config/autostart/mba12-clipman.desktop" 0644 <<'EOF'
[Desktop Entry]
Type=Application
Name=Clipboard history
Comment=Clipman clipboard history daemon (mba12-linux-config)
Exec=xfce4-clipman
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF
  xfconf_set xfce4-panel /plugins/clipman/settings/save-on-quit bool true
  xfconf_set xfce4-panel /plugins/clipman/settings/max-texts-in-history uint 30
  xfconf_set xfce4-panel /plugins/clipman/settings/max-images-in-history uint 5
  xfconf_set xfce4-panel /plugins/clipman/settings/add-primary-clipboard bool false
  xfconf_set xfce4-panel /plugins/clipman/settings/persistent-primary-clipboard bool false
  xfconf_set xfce4-panel /plugins/clipman/settings/history-ignore-primary-clipboard bool true
  xfconf_set xfce4-panel /plugins/clipman/tweaks/popup-at-pointer bool true
  keybind '/commands/custom/<Super><Shift>V' 'xfce4-popup-clipman'
  if ((!DRY_RUN)) && ! pgrep -u "$(user_uid)" -x xfce4-clipman >/dev/null 2>&1; then
    as_user nohup xfce4-clipman >/dev/null 2>&1 </dev/null &
    ok "started xfce4-clipman daemon"
  fi
else
  warn "xfce4-clipman is not installed; run --only packages for clipboard history"
fi

# --- panel and notification cleanup ----------------------------------------
# The notification-plugin only adds a permanent bell button to the panel;
# xfce4-notifyd still shows the actual popups. Remove that redundant plugin
# from the panel while leaving network/Bluetooth/power/volume/clock intact.
if have xfconf-query; then
  if user_session_bus; then
    mapfile -t panel_ids < <(
      as_user xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids 2>/dev/null | tail -n +2 || true
    )
    if ((${#panel_ids[@]} > 0)); then
      new_panel_ids=()
      removed_bell=0
      for id in "${panel_ids[@]}"; do
        [[ "$id" =~ ^[0-9]+$ ]] || continue
        if [[ "$(as_user xfconf-query -c xfce4-panel -p "/plugins/plugin-$id" 2>/dev/null || true)" == "notification-plugin" ]]; then
          removed_bell=1
          continue
        fi
        new_panel_ids+=("$id")
      done
      if ((removed_bell)); then
        if ((DRY_RUN)); then
          plan "remove notification-plugin from panel plugin-ids"
        else
          set_args=()
          for id in "${new_panel_ids[@]}"; do
            set_args+=(-t int -s "$id")
          done
          as_user xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids "${set_args[@]}"
          as_user xfce4-panel -r >/dev/null 2>&1 || true
          ok "removed notification bell from panel"
          _count change
        fi
      else
        ok "panel notification bell already removed"
      fi
    fi
  else
    warn "no active session for '$MBA_TARGET_USER'; panel cleanup needs a logged-in session"
  fi
fi

# Keep notification popups predictable and mac-like: top-right, fade out,
# short timeout, only on the active monitor.
xfconf_set xfce4-notifyd /notify-location string top-right
xfconf_set xfce4-notifyd /expire-timeout int 5
xfconf_set xfce4-notifyd /do-fadeout bool true
xfconf_set xfce4-notifyd /show-notifications-on string active-monitor

# --- startup / autostart audit --------------------------------------------
# Hide startup entries that cannot do anything useful on this MacBook Air:
# - nvidia-prime: no NVIDIA GPU (Intel HD 4000 only)
# - xscreensaver: wrapper/binary not installed; light-locker is the locker
for name in nvidia-prime.desktop xscreensaver.desktop; do
  install_user_file "$HOME/.config/autostart/$name" 0644 <<EOF
[Desktop Entry]
Type=Application
Name=${name%.desktop} (disabled)
Comment=Disabled by mba12-linux-config: not applicable/installed on this machine.
Hidden=true
X-GNOME-Autostart-enabled=false
EOF
done

# Clipman's packaged autostart is Hidden=true by default; a stale user copy
# with Hidden=false would start a second entry. mba12-clipman.desktop is the
# single daemon starter, so remove the stale duplicate if present.
dup="$HOME/.config/autostart/xfce4-clipman-plugin-autostart.desktop"
if [[ -e "$dup" ]]; then
  if ((DRY_RUN)); then
    plan "remove duplicate autostart $dup"
  else
    rm -f -- "$dup"
    ok "removed duplicate autostart: $dup"
    _count change
  fi
fi

# Mask the packaged gammastep user services: they are enabled globally in
# /etc/systemd/user, so user-scope disable cannot stop them. The repo's
# clock-based night-light helper already owns colour temperature, and
# masking in ~/.config/systemd/user overrides the global wants symlinks.
if have systemctl && user_session_bus; then
  all_gammastep_masked=1
  for unit in gammastep.service gammastep-indicator.service; do
    if ! as_user systemctl --user list-unit-files "$unit" 2>/dev/null | grep -q "^$unit"; then
      continue
    fi
    state="$(as_user systemctl --user is-enabled "$unit" 2>/dev/null || true)"
    if [[ "$state" == "masked" ]]; then
      continue
    fi
    all_gammastep_masked=0
    if ((DRY_RUN)); then
      plan "mask user unit $unit (night-light owns colour temperature)"
    else
      if as_user systemctl --user mask --now "$unit" >/dev/null 2>&1; then
        ok "masked user unit: $unit"
        _count change
      else
        warn "could not mask user unit: $unit"
      fi
    fi
  done
  ((all_gammastep_masked)) && ok "gammastep user units already masked"
fi

# --- Apple mark on the Whisker menu -----------------------------------------
# Whisker's button-icon accepts an absolute path. Using the path avoids
# depending on a user hicolor icon cache (which may not exist on a fresh
# account) and keeps the icon independent of the Mint-Y distributor logo.
apple_icon="$HOME/.local/share/icons/hicolor/scalable/apps/mba12-apple.svg"
whisker_plugin="$(as_user xfconf-query -c xfce4-panel -l -v 2>/dev/null |
  awk '$2 == "whiskermenu" { sub("^/plugins/", "", $1); print $1; exit }' || true)"
if [[ -f "$apple_icon" && -n "$whisker_plugin" ]]; then
  current_icon="$(as_user xfconf-query -c xfce4-panel \
    -p "/plugins/$whisker_plugin/button-icon" 2>/dev/null || true)"
  if [[ "$current_icon" != "$apple_icon" ]]; then
    xfconf_set xfce4-panel "/plugins/$whisker_plugin/button-icon" string "$apple_icon"
    if ((!DRY_RUN)) && have xfce4-panel; then
      # The panel does not reload button-icon live; restart it after the write.
      as_user xfce4-panel -r >/dev/null 2>&1 || true
      sleep 1
    fi
  else
    ok "Whisker button already uses the Apple icon"
  fi
elif [[ -z "$whisker_plugin" ]]; then
  warn "Whisker menu plugin not found; leaving the panel button icon unchanged"
else
  warn "$apple_icon missing; run --only dotfiles before desktop"
fi

# --- font scaling ----------------------------------------------------------
# Keep the stock 96 DPI: 110 looked a little too large on this panel.
# Raise it in Settings -> Appearance -> Fonts if larger text is wanted.
xfconf_set xsettings /Xft/DPI int 96

# --- Firefox hardware video decode -----------------------------------------
firefox_profile_dir() {
  local base="$HOME/.mozilla/firefox" def=""
  [[ -d "$base" ]] || return 1
  if [[ -r "$base/installs.ini" ]]; then
    def="$(sed -n 's/^Default=//p' "$base/installs.ini" | head -n1)"
  fi
  if [[ -z "$def" ]]; then
    def="$(find "$base" -maxdepth 1 -type d -name '*.default-release' -printf '%f\n' 2>/dev/null | head -n1)"
  fi
  if [[ -z "$def" ]]; then
    def="$(find "$base" -maxdepth 1 -type d -name '*.default' -printf '%f\n' 2>/dev/null | head -n1)"
  fi
  [[ -n "$def" && -d "$base/$def" ]] || return 1
  printf '%s' "$base/$def"
}

ff_profile="$(firefox_profile_dir || true)"
if [[ -z "$ff_profile" ]]; then
  warn "no Firefox profile found; skipping VA-API prefs"
elif grep -qs 'media.ffmpeg.vaapi.enabled' "$ff_profile/user.js"; then
  ok "Firefox VA-API already configured"
elif ((DRY_RUN)); then
  plan "append VA-API prefs to ${ff_profile#"$HOME"/}/user.js"
else
  {
    [[ -f "$ff_profile/user.js" ]] && cat "$ff_profile/user.js"
    cat <<'EOF'

// mba12-linux-config: hardware video decode on Ivy Bridge (i965 VA-API)
user_pref("media.ffmpeg.vaapi.enabled", true);
user_pref("gfx.x11-egl.force-enabled", true);
user_pref("widget.dmabuf.force-enabled", true);
EOF
  } >"$ff_profile/user.js.new"
  mv "$ff_profile/user.js.new" "$ff_profile/user.js"
  own_for_user "$ff_profile" "$ff_profile/user.js"
  ok "Firefox VA-API prefs written"
  _count change
fi
info "restart Firefox to use it; verify in about:support (Compositing / VA-API)"

# --- Firefox: XInput2 pixel scrolling --------------------------------------
# Firefox's X11 backend only consumes XInput2 scroll valuators when
# MOZ_USE_XINPUT2=1 is in its environment. Without it, libinput's smooth
# deltas become legacy wheel clicks (~3 lines each), even with
# general.smoothScroll=true. A user-level desktop entry override makes
# menu launches use it; terminal launches need the variable explicitly.
ff_desktop_src="/usr/share/applications/firefox.desktop"
ff_desktop_dst="$HOME/.local/share/applications/firefox.desktop"
if [[ ! -f "$ff_desktop_src" ]]; then
  warn "Firefox desktop entry not found; skipping XInput2 scroll override"
else
  sed 's|^Exec=firefox|Exec=env MOZ_USE_XINPUT2=1 firefox|' "$ff_desktop_src" |
    install_user_file "$ff_desktop_dst" 0644
  if ((!DRY_RUN)) && have update-desktop-database; then
    as_user update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true
  fi
fi

# Pinned panel launchers are cached copies of the system desktop entry, so
# they keep calling firefox without the environment even after the override
# above exists. Patch those caches too; a panel restart or re-login reloads
# them. The user still has to restart Firefox, because environment variables
# are fixed when the process starts.
while IFS= read -r -d '' ff_launcher; do
  if grep -qE '^Exec=(/usr/bin/)?firefox([[:space:]]|$)' "$ff_launcher"; then
    replace_in_file "$ff_launcher" \
      's#^Exec=(/usr/bin/)?firefox([[:space:]]|$)#Exec=env MOZ_USE_XINPUT2=1 firefox\2#'
  fi
done < <(find "$HOME/.config/xfce4/panel" -type f -name '*.desktop' -print0 2>/dev/null)

# --- night light -----------------------------------------------------------
# Clock-based, no coordinates or geolocation service.
if [[ -x "$MBA_REPO_ROOT/bin/night-light" ]]; then
  install_user_file "$HOME/.config/autostart/mba12-night-light.desktop" 0644 <<EOF
[Desktop Entry]
Type=Application
Name=Night light
Comment=Warm colour temperature 20:00-07:00 (mba12-linux-config)
Exec=$HOME/.local/bin/night-light
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF
else
  warn "night-light helper missing from the repo"
fi

# --- keyboard backlight idle helper ----------------------------------------
if [[ -x "$MBA_REPO_ROOT/bin/kbd-backlight-idle" ]]; then
  install_user_file "$HOME/.config/autostart/mba12-kbd-idle.desktop" 0644 <<EOF
[Desktop Entry]
Type=Application
Name=Keyboard backlight idle helper
Comment=Turn the keyboard backlight off after 60s idle (mba12-linux-config)
Exec=$HOME/.local/bin/kbd-backlight-idle
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF
else
  warn "kbd-backlight-idle not installed yet; run --only dotfiles first"
fi

# --- battery charge care ---------------------------------------------------
# This Air's SMC is not writable under mainline applesmc, so there is no
# charge limit to set (see docs/power.md). The watcher is the honest
# alternative: one notification per AC plug-in when the pack reaches 80 %.
if [[ -x "$MBA_REPO_ROOT/bin/mba-battery" ]]; then
  install_user_file "$HOME/.config/autostart/mba12-charge-care.desktop" 0644 <<EOF
[Desktop Entry]
Type=Application
Name=Battery charge care
Comment=Notify at 80 % on AC, where macOS would stop charging (mba12-linux-config)
Exec=$HOME/.local/bin/mba-battery care
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF
else
  warn "mba-battery helper missing from the repo"
fi

# --- volume HUD daemon -----------------------------------------------------
# Resident so the first key press only maps an already-warm GTK window; the
# helper also starts it on demand if autostart has not run yet.
if [[ -x "$HOME/.local/bin/mba-osd" ]]; then
  install_user_file "$HOME/.config/autostart/mba12-osd.desktop" 0644 <<EOF
[Desktop Entry]
Type=Application
Name=Volume and brightness HUD
Comment=macOS-style volume, brightness and keyboard backlight overlay (mba12-linux-config)
Exec=$HOME/.local/bin/mba-osd --quiet
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF
else
  warn "mba-osd not installed yet; run --only dotfiles first"
fi

info "user settings take effect in the running session now; autostart entries at next login"
