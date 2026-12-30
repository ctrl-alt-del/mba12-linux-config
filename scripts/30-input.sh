#!/usr/bin/env bash
# 30-input.sh - built-in keyboard and trackpad.
#
# This Air (2012) uses the USB bcm5974 trackpad and hid-apple for the
# keyboard; the applespi driver is for 2015+ models and is deliberately not
# involved here.

set -euo pipefail
# shellcheck source=../lib/common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"

step "30 | Keyboard and trackpad"

FNMODE="${FNMODE:-1}"
case "$FNMODE" in
  0|1|2|3) ;;
  *) die "FNMODE must be 0, 1, 2 or 3 (got: $FNMODE)" ;;
esac

# 0 = disabled, 1 = media keys first (Fn for F1-F12), 2 = F-keys first,
# 3 = kernel "auto". Default to 1: the top row is then brightness/keyboard
# backlight/volume without Fn, matching the macOS-style key bindings.
#
# hid_apple is normally loaded from the initramfs (the LUKS passphrase needs
# the Apple keyboard), so the module option has to be inside the initramfs as
# well. Without it the kernel loads the module with fnmode=3 and the top row
# silently reverts to F-keys on every boot, even though the file is right.
conf=/etc/modprobe.d/mba12-hid-apple.conf
desired="# Managed by mba12-linux-config.
# fnmode: 0 disabled, 1 media keys first, 2 F-keys first, 3 auto.
options hid_apple fnmode=$FNMODE"

need_initramfs=0
if [[ "$(cat "$conf" 2>/dev/null || true)" != "$desired" ]]; then
  printf '%s\n' "$desired" | install_content "$conf" 0644
  need_initramfs=1
fi
initrd="/boot/initrd.img-$(uname -r)"
if ((!need_initramfs)) && have lsinitramfs && [[ -r "$initrd" ]] &&
  ! lsinitramfs "$initrd" 2>/dev/null | grep 'mba12-hid-apple' >/dev/null; then
  need_initramfs=1
fi
if ((need_initramfs)); then
  if have update-initramfs; then
    as_root update-initramfs -u -k all
  else
    warn "update-initramfs is missing; fnmode will not apply at boot"
  fi
fi

current="$(cat /sys/module/hid_apple/parameters/fnmode 2>/dev/null || printf 'unknown')"
if [[ "$current" == "$FNMODE" ]]; then
  ok "hid_apple fnmode is already $FNMODE"
elif ((DRY_RUN)); then
  plan "set /sys/module/hid_apple/parameters/fnmode to $FNMODE (root, this session)"
else
  printf '%s\n' "$FNMODE" | as_root tee /sys/module/hid_apple/parameters/fnmode >/dev/null
  if [[ "$(cat /sys/module/hid_apple/parameters/fnmode)" == "$FNMODE" ]]; then
    ok "hid_apple fnmode set to $FNMODE for this session"
  else
    warn "could not change fnmode at runtime; takes effect after reboot"
    flag_reboot
  fi
fi

if lsmod | grep '^bcm5974' >/dev/null; then
  ok "trackpad driver bcm5974 is loaded (Apple Internal Keyboard / Trackpad)"
else
  warn "bcm5974 not loaded; trackpad may fall back to generic HID handling"
fi

cat <<'EOF'
  Trackpad tuning lives in Xfce (Settings -> Mouse and Touchpad):
  tapping, two-finger scrolling and palm rejection are libinput defaults.
  Avoid synclient/synaptics tweaks here: Mint 22 drives bcm5974 via libinput.
EOF
