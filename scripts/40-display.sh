#!/usr/bin/env bash
# 40-display.sh - the panel backlight and the keyboard backlight.
#
# On this Air the kernel only exposes the coarse ACPI video backlight
# (15 steps). Asking i915 for its native interface gives a much finer range
# and is what brightnessctl / the XFCE brightness keys expect. That needs one
# reboot, so it is flagged rather than silently "fixed".

set -euo pipefail
# shellcheck source=../lib/common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"

step "40 | Display and keyboard backlight"

devices="$(backlight_devices)"
if [[ " $devices " == *" intel_backlight "* ]]; then
  ok "native backlight available: intel_backlight"
else
  if [[ " $devices " == *" acpi_video0 "* ]]; then
    warn "only acpi_video0 exposed ($(cat /sys/class/backlight/acpi_video0/max_brightness 2>/dev/null || echo '?') steps); requesting intel_backlight"
  else
    warn "no backlight device found; requesting the native i915 backlight"
  fi
  # Must be a kernel parameter: i915 decides at probe time.
  set_grub_cmdline_param acpi_backlight=native
  info "after reboot expect: /sys/class/backlight/intel_backlight"
fi

install_repo_file config/udev/rules.d/99-mba12-backlight.rules \
  /etc/udev/rules.d/99-mba12-backlight.rules 0644

if kbd_led_exists; then
  ok "keyboard backlight LED present: smc::kbd_backlight"
else
  warn "smc::kbd_backlight missing; applesmc may not have loaded"
fi

# The kbd LED is root-only by default; the udev rule grants group video.
if ((DRY_RUN)); then
  plan "reload udev rules and re-trigger backlight/leds devices"
else
  as_root udevadm control --reload-rules
  as_root udevadm trigger --subsystem-match=backlight
  as_root udevadm trigger --subsystem-match=leds
fi

user="${SUDO_USER:-$USER}"
if id -nG "$user" 2>/dev/null | grep -w video >/dev/null; then
  ok "user '$user' is in the video group"
else
  warn "user '$user' is not in the video group; run: sudo usermod -aG video $user"
fi

install_repo_file config/systemd/system-sleep/mba12-backlight \
  /usr/lib/systemd/system-sleep/mba12-backlight 0755

info "bind keys: XFCE Settings -> Keyboard -> Application Shortcuts"
info "  XF86KbdBrightnessUp   -> kbd-backlight up"
info "  XF86KbdBrightnessDown -> kbd-backlight down"
