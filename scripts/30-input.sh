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

FNMODE="${FNMODE:-2}"
case "$FNMODE" in
  0|1|2|3) ;;
  *) die "FNMODE must be 0, 1, 2 or 3 (got: $FNMODE)" ;;
esac

# 0 = disabled, 1 = media keys first (Fn for F1-F12), 2 = F-keys first,
# 3 = kernel "auto" (what this install currently uses).
install_content /etc/modprobe.d/mba12-hid-apple.conf <<EOF
# Managed by mba12-linux-config.
# fnmode: 0 disabled, 1 media keys first, 2 F-keys first, 3 auto.
options hid_apple fnmode=$FNMODE
EOF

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

if lsmod | grep -q '^bcm5974'; then
  ok "trackpad driver bcm5974 is loaded (Apple Internal Keyboard / Trackpad)"
else
  warn "bcm5974 not loaded; trackpad may fall back to generic HID handling"
fi

cat <<'EOF'
  Trackpad tuning lives in Xfce (Settings -> Mouse and Touchpad):
  tapping, two-finger scrolling and palm rejection are libinput defaults.
  Avoid synclient/synaptics tweaks here: Mint 22 drives bcm5974 via libinput.
EOF
