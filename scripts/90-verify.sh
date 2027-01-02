#!/usr/bin/env bash
# 90-verify.sh - read-only checks. Run this after a reboot to see whether the
# reboot-dependent steps (backlight, kernel parameters) actually landed.

set -euo pipefail
# shellcheck source=../lib/common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"

step "90 | Verification"

fails=0
vok()   { printf '  %s[ok]%s   %s\n'   "$C_GREEN"  "$C_RESET" "$*"; }
vwarn() { printf '  %s[warn]%s %s\n'   "$C_YELLOW" "$C_RESET" "$*"; MBA_WARNINGS=$((MBA_WARNINGS + 1)); }
vfail() { printf '  %s[fail]%s %s\n'   "$C_RED"    "$C_RESET" "$*"; fails=$((fails + 1)); }

check() { # check DESCRIPTION CONDITION
  local desc="$1" cond="$2"
  if eval "$cond"; then vok "$desc"; else vfail "$desc"; fi
}

# --- identity --------------------------------------------------------------
check "model is $MBA_MODEL" '[[ "$(dmi_field product_name)" == "$MBA_MODEL" ]]'
check "distro is Linux Mint 22.x" '( . /etc/os-release; [[ "$ID" == linuxmint && "$VERSION_ID" == 22* ]] )'

# --- Wi-Fi -----------------------------------------------------------------
check "Wi-Fi runs on the wl driver" '[[ "$(wifi_driver)" == "wl" ]]'
check "brcmsmac is blacklisted" 'grep -q "^blacklist brcmsmac" /etc/modprobe.d/mba12-wifi.conf 2>/dev/null'
check "NetworkManager Wi-Fi powersave is off" 'grep -q "wifi.powersave = 2" /etc/NetworkManager/conf.d/99-mba12-wifi-powersave.conf 2>/dev/null'

# --- input method ----------------------------------------------------------
check "fcitx5 is installed" 'pkg_installed fcitx5'
check "Pinyin addon is installed" 'pkg_installed fcitx5-chinese-addons'
check "im-config selects fcitx5" 'grep -q "run_im fcitx5" "$HOME/.xinputrc" 2>/dev/null'
check "fcitx5 profile has Pinyin enabled" 'grep -q "^DefaultIM=pinyin" "$HOME/.config/fcitx5/profile" 2>/dev/null'

# --- display ---------------------------------------------------------------
if [[ "$(backlight_devices)" == *intel_backlight* ]]; then
  vok "native intel_backlight available"
else
  vwarn "intel_backlight not yet available (acpi_backlight=native needs a reboot?)"
fi
check "keyboard backlight LED exists" 'kbd_led_exists'
if [[ -w /sys/class/leds/smc::kbd_backlight/brightness ]]; then
  vok "keyboard backlight writable without root"
else
  vwarn "keyboard backlight is not writable by $USER (video group / udev rule)"
fi

# --- input -----------------------------------------------------------------
check "hid_apple fnmode matches config" '[[ -f /etc/modprobe.d/mba12-hid-apple.conf ]] && [[ "$(cat /sys/module/hid_apple/parameters/fnmode 2>/dev/null)" == "$(sed -n "s/^options hid_apple fnmode=//p" /etc/modprobe.d/mba12-hid-apple.conf)" ]]'
check "fnmode option is inside the initramfs" 'have lsinitramfs && lsinitramfs "/boot/initrd.img-$(uname -r)" 2>/dev/null | grep "mba12-hid-apple" >/dev/null'
check "trackpad driver bcm5974 loaded" 'lsmod | grep "^bcm5974" >/dev/null'
check "audio codec is CS4206" 'grep -q "Cirrus Logic CS4206" /proc/asound/card0/codec#0 2>/dev/null'

# --- volume keys and HUD ---------------------------------------------------
check "helper mba-volume on PATH" 'command -v mba-volume >/dev/null'
check "helper mba-osd on PATH" 'command -v mba-osd >/dev/null'
check "volume HUD autostart installed" '[[ -f "$HOME/.config/autostart/mba12-osd.desktop" ]]'
audio_plugin="$(as_user xfconf-query -c xfce4-panel -l 2>/dev/null |
  sed -n 's#^/plugins/\(plugin-[0-9]\+\)/enable-keyboard-shortcuts$#\1#p' | head -n1 || true)"
if [[ -n "$audio_plugin" ]]; then
  audio_prop() { as_user xfconf-query -c xfce4-panel -p "/plugins/$audio_plugin/$1" 2>/dev/null || true; }
  check "pulseaudio plugin volume keys released" '[[ "$(audio_prop enable-keyboard-shortcuts)" == "false" ]]'
  check "pulseaudio plugin volume capped at 100%" '[[ "$(audio_prop volume-max)" == "100" ]]'
else
  vwarn "xfce4-pulseaudio-plugin not found; volume keys are not managed"
fi
check "volume-up key bound to mba-volume" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/XF86AudioRaiseVolume" 2>/dev/null)" == *"/mba-volume up" ]]'
check "volume-down key bound to mba-volume" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/XF86AudioLowerVolume" 2>/dev/null)" == *"/mba-volume down" ]]'
check "mute key bound to mba-volume" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/XF86AudioMute" 2>/dev/null)" == *"/mba-volume mute" ]]'
check "mic-mute key bound to mba-volume" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/XF86AudioMicMute" 2>/dev/null)" == *"/mba-volume mic-mute" ]]'

check "helper mba-bright on PATH" 'command -v mba-bright >/dev/null'
check "power-manager brightness keys released" '[[ "$(as_user xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/handle-brightness-keys 2>/dev/null)" == "false" ]]'
check "screen-brightness-up key bound to mba-bright" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/XF86MonBrightnessUp" 2>/dev/null)" == *"/mba-bright step up --osd" ]]'
check "screen-brightness-down key bound to mba-bright" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/XF86MonBrightnessDown" 2>/dev/null)" == *"/mba-bright step down --osd" ]]'
check "keyboard-backlight-up key bound to kbd-backlight" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/XF86KbdBrightnessUp" 2>/dev/null)" == *"/kbd-backlight step up --osd" ]]'
check "keyboard-backlight-down key bound to kbd-backlight" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/XF86KbdBrightnessDown" 2>/dev/null)" == *"/kbd-backlight step down --osd" ]]'

# --- power -----------------------------------------------------------------
check "sleep state is deep" '[[ "$(mem_sleep_mode)" == "deep" ]]'
check "TLP is active" 'systemctl is-active --quiet tlp'
check "TLP config installed" '[[ -f /etc/tlp.d/10-mba12.conf ]]'
check "mbpfan is active" 'systemctl is-active --quiet mbpfan'
check "critical battery shuts down (xfpm)" '[[ "$(as_user xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/critical-power-action 2>/dev/null)" == "4" ]]'
check "critical battery powers off (UPower backstop)" 'grep -q "^CriticalPowerAction=PowerOff" /etc/UPower/UPower.conf'
check "panel shows battery percentage and remaining time" '[[ "$(as_user xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/show-panel-label 2>/dev/null)" == "3" ]]'
check "lid locks on AC" '[[ "$(as_user xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/lid-action-on-ac 2>/dev/null)" == "3" ]]'
check "lid suspends on battery" '[[ "$(as_user xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/lid-action-on-battery 2>/dev/null)" == "1" ]]'
check "light-locker installed" 'command -v light-locker-command >/dev/null'
check "helper mba-display-wake on PATH" 'command -v mba-display-wake >/dev/null'
check "helper mba-screenshot on PATH" 'command -v mba-screenshot >/dev/null'
check "helper mba-similar on PATH" 'command -v mba-similar >/dev/null'
check "helper mba-copy-path on PATH" 'command -v mba-copy-path >/dev/null'
check "fd-find installed" 'command -v fdfind >/dev/null'
check "bat installed" 'command -v batcat >/dev/null'
check "zoxide installed" 'command -v zoxide >/dev/null'
check "fd/bat/zoxide shell integration present" 'grep -q "alias fd=.fdfind" "$HOME/.bash_aliases" 2>/dev/null && grep -q "alias bat=.batcat" "$HOME/.bash_aliases" 2>/dev/null && grep -q "zoxide init bash" "$HOME/.bashrc" 2>/dev/null'
check "Thunar context menu curated" 'grep -q "<name>Copy Path</name>" "$HOME/.config/Thunar/uca.xml" 2>/dev/null && grep -q "<name>Open in Sublime Text</name>" "$HOME/.config/Thunar/uca.xml" 2>/dev/null && ! grep -q "<name>Open as Root</name>" "$HOME/.config/Thunar/uca.xml" 2>/dev/null && ! grep -q "<name>Create a Link</name>" "$HOME/.config/Thunar/uca.xml" 2>/dev/null'
check "Thunar keeps terminal/search/verify actions" 'grep -q "<name>Open in Terminal</name>" "$HOME/.config/Thunar/uca.xml" 2>/dev/null && grep -q "<name>Search</name>" "$HOME/.config/Thunar/uca.xml" 2>/dev/null && grep -q "<name>Verify</name>" "$HOME/.config/Thunar/uca.xml" 2>/dev/null'
check "Clipboard history daemon installed" 'command -v xfce4-clipman >/dev/null && command -v xfce4-popup-clipman >/dev/null'
check "Clipboard history autostart installed" '[[ -f "$HOME/.config/autostart/mba12-clipman.desktop" ]]'
check "Clipboard history persists across logout" '[[ "$(as_user xfconf-query -c xfce4-panel -p /plugins/clipman/settings/save-on-quit 2>/dev/null)" == "true" ]]'
check "Super+Shift+V opens clipboard history" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super><Shift>V" 2>/dev/null)" == *xfce4-popup-clipman* ]]'
check "Super+Shift+3 runs mba-screenshot full" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super><Shift>numbersign" 2>/dev/null)" == *"/mba-screenshot full" ]]'
check "Super+Shift+4 runs mba-screenshot region" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super><Shift>dollar" 2>/dev/null)" == *"/mba-screenshot region" ]]'
check "light-locker autostart uses system default" '[[ ! -e "$HOME/.config/autostart/light-locker.desktop" ]]'
check "light-locker locks on suspend" '[[ "$(as_user gsettings get apps.light-locker lock-on-suspend 2>/dev/null)" == "true" ]]'
check "light-locker locks on lid" '[[ "$(as_user gsettings get apps.light-locker lock-on-lid 2>/dev/null)" == "true" ]]'
check "xfce4-screensaver autostart disabled" 'grep -q "^Hidden=true" "$HOME/.config/autostart/xfce4-screensaver.desktop" 2>/dev/null'
check "display wake autostart installed" '[[ -f "$HOME/.config/autostart/mba12-display-wake.desktop" ]]'
check "lock command uses light-locker" '[[ "$(as_user xfconf-query -c xfce4-session -p /general/LockCommand 2>/dev/null)" == *light-locker-command* ]]'
check "removable drives are not auto-mounted" '[[ "$(as_user xfconf-query -c thunar-volman -p /automount-drives/enabled 2>/dev/null)" == "false" ]]'
check "LID0 wake source disabled" 'grep -q "^LID0.*disabled" /proc/acpi/wakeup'
check "ACPI EC wake disabled" '[[ "$(cat /sys/module/acpi/parameters/ec_no_wakeup 2>/dev/null)" == "Y" ]]'
check "LID0 wake disable service enabled" 'systemctl is-enabled --quiet mba12-lid-wake.service'
check "lid-wake guard sleep hook installed" '[[ -x /usr/lib/systemd/system-sleep/mba12-lid-guard ]]'
check "AC-unplug lid helper installed" '[[ -x /usr/local/libexec/mba12-lid-ac ]]'
check "AC-unplug udev rule installed" '[[ -f /etc/udev/rules.d/99-mba12-lid-ac.rules ]]'
check "logind lid fallback installed" '[[ -f /etc/systemd/logind.conf.d/10-mba12-lid.conf ]]'
check "short power press suspends instead of shutting down" '[[ "$(as_user xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/power-button-action 2>/dev/null)" == "1" ]]'
check "logind power-key fallback is present in the repo config" 'grep -q "^HandlePowerKey=suspend" "$MBA_REPO_ROOT/config/logind.conf.d/10-mba12-lid.conf"'
check "suspend is authorized without authentication" 'pid="$(pgrep -u "$MBA_TARGET_USER" -f "^xfce4-power-manager([[:space:]]|$)" | head -n1)"; [[ -n "$pid" ]] && pkcheck --action-id org.freedesktop.login1.suspend --process "$pid" >/dev/null 2>&1 && pkcheck --action-id org.freedesktop.login1.suspend-multiple-sessions --process "$pid" >/dev/null 2>&1 && pkcheck --action-id org.freedesktop.login1.suspend-ignore-inhibit --process "$pid" >/dev/null 2>&1'
check "redundant NetworkManager sleep call disabled" '[[ "$(as_user xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/network-manager-sleep 2>/dev/null)" == "false" ]]'
check "power-profile helper installed" '[[ -x /usr/local/libexec/mba12-power ]]'
check "power-profile service enabled" 'systemctl is-enabled --quiet mba12-power.service'
check "power profile state file is set" '[[ -s /etc/mba12/power-profile ]]'
check "power-profile sudo rule installed" 'sudo -n /usr/local/libexec/mba12-power show >/dev/null 2>&1'

ram="$(mem_total_mb)"
swap="$(swap_total_mb)"
if ((swap < ram)); then
  vwarn "hibernate disabled: swap ${swap} MiB < RAM ${ram} MiB (see docs/power.md)"
else
  check "initramfs resume points at swap" 'grep -q "^RESUME=UUID=" /etc/initramfs-tools/conf.d/resume 2>/dev/null'
fi

# --- desktop tuning --------------------------------------------------------
check "Xorg touchpad config installed" '[[ -f /etc/X11/xorg.conf.d/40-mba12-touchpad.conf ]]'
check "touchpad custom accel curve installed" 'grep -qs "AccelProfile.*custom" /etc/X11/xorg.conf.d/40-mba12-touchpad.conf && grep -qs "AccelPointsMotion" /etc/X11/xorg.conf.d/40-mba12-touchpad.conf'
check "touchpad custom scroll curve installed" 'grep -qs "AccelStepScroll" /etc/X11/xorg.conf.d/40-mba12-touchpad.conf && grep -qs "AccelPointsScroll" /etc/X11/xorg.conf.d/40-mba12-touchpad.conf'
check "Firefox XInput2 scroll launcher installed" 'grep -qs "MOZ_USE_XINPUT2=1" "$HOME/.local/share/applications/firefox.desktop"'
check "Firefox XInput2 session env installed" 'grep -qs "MOZ_USE_XINPUT2=1" "$HOME/.xsessionrc"'
check "TearFree config installed" '[[ -f /etc/X11/xorg.conf.d/20-mba12-tearfree.conf ]]'
check "Firefox VA-API prefs present" 'grep -rqs "media.ffmpeg.vaapi.enabled" "$HOME/.mozilla/firefox"'
check "DPMS enabled" '[[ "$(as_user xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/dpms-enabled 2>/dev/null)" == "true" ]]'
check "Super+Shift+P opens the power profile picker" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super><Shift>P" 2>/dev/null)" == *"/mba-power menu" ]]'
check "stale lowercase Super+Shift+p shortcut absent" '[[ -z "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super><Shift>p" 2>/dev/null || true)" ]]'
check "battery charge care autostart installed" '[[ -f "$HOME/.config/autostart/mba12-charge-care.desktop" ]]'
check "helper mba-power on PATH" 'command -v mba-power >/dev/null'
check "helper mba-battery on PATH" 'command -v mba-battery >/dev/null'
check "night-light autostart installed" '[[ -f "$HOME/.config/autostart/mba12-night-light.desktop" ]]'
check "keyboard-backlight idle autostart installed" '[[ -f "$HOME/.config/autostart/mba12-kbd-idle.desktop" ]]'
whisker_plugin="$(as_user xfconf-query -c xfce4-panel -l -v 2>/dev/null |
  awk '$2 == "whiskermenu" { sub("^/plugins/", "", $1); print $1; exit }' || true)"
# shellcheck disable=SC2034  # referenced inside the eval check below
apple_icon="$HOME/.local/share/icons/hicolor/scalable/apps/mba12-apple.svg"
if [[ -n "$whisker_plugin" ]]; then
  check "Whisker button uses the Apple icon" '[[ -f "$apple_icon" && "$(as_user xfconf-query -c xfce4-panel -p "/plugins/$whisker_plugin/button-icon" 2>/dev/null)" == "$apple_icon" ]]'
else
  vwarn "Whisker menu plugin not found; panel button icon not checked"
fi
check "rofi installed" 'command -v rofi >/dev/null'
check "helper mba-rofi on PATH" 'command -v mba-rofi >/dev/null'
check "helper mba-rofi-keys on PATH" 'command -v mba-rofi-keys >/dev/null'
check "rofi top-right theme installed" '[[ -f "$HOME/.config/rofi/macos.rasi" ]]'
check "Login Window uses GUI polkit agent" '[[ -f "$HOME/.local/share/applications/lightdm-settings.desktop" ]] && grep -q -- "--disable-internal-agent" "$HOME/.local/share/applications/lightdm-settings.desktop"'
check "show-windows key opens rofi window switcher" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/XF86LaunchA" 2>/dev/null)" == *"/mba-rofi windows" ]]'
check "app-launcher key opens rofi application launcher" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/XF86LaunchB" 2>/dev/null)" == *"/mba-rofi apps" ]]'
check "Super+Space opens rofi combined search" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super>space" 2>/dev/null)" == *"/mba-rofi all" ]]'
check "Super+R opens rofi command runner" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super>r" 2>/dev/null)" == *"/mba-rofi run" ]]'
check "window buttons use macOS-style left layout" '[[ "$(as_user xfconf-query -c xfwm4 -p /general/button_layout 2>/dev/null)" == "CHM|O" ]]'
check "window buttons use macOS-style colored theme" '[[ "$(as_user xfconf-query -c xfwm4 -p /general/theme 2>/dev/null)" == "Mint-Y-Aqua-Mac" && -f "$HOME/.themes/Mint-Y-Aqua-Mac/xfwm4/close-active.png" ]]'
check "Super+Tab opens rofi window switcher" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super>Tab" 2>/dev/null)" == *"/mba-rofi windows" ]]'
check "native Super+Tab shortcut disabled" '[[ -z "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/xfwm4/custom/<Super>Tab" 2>/dev/null || true)" ]]'
check "Alt+Tab still cycles windows" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/xfwm4/custom/<Alt>Tab" 2>/dev/null)" == "cycle_windows_key" ]]'
check "helper mba-window on PATH" 'command -v mba-window >/dev/null'
check "Super+Up maximizes/restores window" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super>Up" 2>/dev/null)" == *"/mba-window maximize" ]]'
check "Super+Down unmaximizes window" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super>Down" 2>/dev/null)" == *"/mba-window unmaximize" ]]'
check "Super+Left/Right tile window halves" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super>Left" 2>/dev/null)" == *"/mba-window tile left" && "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super>Right" 2>/dev/null)" == *"/mba-window tile right" ]]'
check "Super+1..4 switch workspaces" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super>1" 2>/dev/null)" == *"/mba-window workspace 1" && "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super>4" 2>/dev/null)" == *"/mba-window workspace 4" ]]'
check "Super+Alt+1..4 tiles window quarters" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super><Alt>1" 2>/dev/null)" == *"/mba-window tile top-left" && "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super><Alt>2" 2>/dev/null)" == *"/mba-window tile top-right" && "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super><Alt>3" 2>/dev/null)" == *"/mba-window tile bottom-left" && "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/<Super><Alt>4" 2>/dev/null)" == *"/mba-window tile bottom-right" ]]'
check "Super alone no longer opens Whisker" '[[ "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/Super_L" 2>/dev/null)" == "/bin/true" ]]'
check "wrong XF86Tools/XF86Launch5 bindings are absent" '[[ -z "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/XF86Tools" 2>/dev/null || true)" && -z "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/XF86Launch5" 2>/dev/null || true)" ]]'
check "plain F3/F4 are not hijacked" '[[ -z "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/F3" 2>/dev/null || true)" && -z "$(as_user xfconf-query -c xfce4-keyboard-shortcuts -p "/commands/custom/F4" 2>/dev/null || true)" ]]'
panel_plugin_present() {
  local type="$1" id
  while IFS= read -r id; do
    [[ -n "$id" ]] || continue
    if [[ "$(as_user xfconf-query -c xfce4-panel -p "/plugins/plugin-$id" 2>/dev/null || true)" == "$type" ]]; then
      return 0
    fi
  done < <(as_user xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids 2>/dev/null | tail -n +2)
  return 1
}
check "panel notification bell removed" '! panel_plugin_present notification-plugin'
check "panel keeps network/power/volume/clock plugins" 'panel_plugin_present xapp-status-plugin && panel_plugin_present power-manager-plugin && panel_plugin_present pulseaudio && panel_plugin_present clock'
check "notifications top-right, 5s, fade, active monitor" '[[ "$(as_user xfconf-query -c xfce4-notifyd -p /notify-location 2>/dev/null)" == "top-right" && "$(as_user xfconf-query -c xfce4-notifyd -p /expire-timeout 2>/dev/null)" == "5" && "$(as_user xfconf-query -c xfce4-notifyd -p /do-fadeout 2>/dev/null)" == "true" && "$(as_user xfconf-query -c xfce4-notifyd -p /show-notifications-on 2>/dev/null)" == "active-monitor" ]]'
check "irrelevant autostart entries disabled" 'grep -q "^Hidden=true" "$HOME/.config/autostart/nvidia-prime.desktop" 2>/dev/null && grep -q "^Hidden=true" "$HOME/.config/autostart/xscreensaver.desktop" 2>/dev/null'
check "duplicate clipman autostart removed" '[[ ! -e "$HOME/.config/autostart/xfce4-clipman-plugin-autostart.desktop" ]]'
check "gammastep user units masked" '[[ "$(as_user systemctl --user is-enabled gammastep.service 2>/dev/null || true)" == "masked" && "$(as_user systemctl --user is-enabled gammastep-indicator.service 2>/dev/null || true)" == "masked" ]]'
check "ModemManager masked and stopped (no WWAN)" '[[ "$(systemctl is-enabled ModemManager.service 2>/dev/null || true)" == "masked" ]] && ! systemctl is-active --quiet ModemManager.service'
check "thermald polling reduced to 30s" 'grep -q -- "--poll-interval=30" /etc/systemd/system/thermald.service.d/10-mba12.conf 2>/dev/null'
check "battery care poll interval reduced to 5 min" 'grep -q "MBA12_CARE_INTERVAL:-300" "$HOME/.local/bin/mba-battery" 2>/dev/null'

# --- dotfiles --------------------------------------------------------------
check "shell rc is managed by this repo" '[[ -L "$HOME/.bashrc" && "$(readlink -f "$HOME/.bashrc")" == "$MBA_REPO_ROOT/dotfiles/.bashrc" ]]'
check "helper kbd-backlight on PATH" 'command -v kbd-backlight >/dev/null'
check "sublime-text installed" 'pkg_installed sublime-text'
check "sublime-merge installed" 'pkg_installed sublime-merge'
check "Sublime HQ apt key installed" '[[ -s /etc/apt/keyrings/sublimehq-pub.asc ]]'
check "Sublime HQ apt source configured" 'grep -q "download.sublimetext.com" /etc/apt/sources.list.d/sublime-text.sources 2>/dev/null'

printf '\n'
if ((fails == 0)); then
  ok "no failures (${MBA_WARNINGS} warning(s))"
else
  warn "${fails} check(s) failed; see docs/troubleshooting.md"
  if [[ "${MBA_STRICT:-0}" == "1" ]]; then
    exit 1
  fi
fi
