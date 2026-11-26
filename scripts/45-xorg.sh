#!/usr/bin/env bash
# 45-xorg.sh - Xorg defaults that cannot be set at runtime: libinput trackpad
# behaviour and TearFree. Live values are applied to the running session too,
# but the Xorg files are the persistent source of truth.
#
# "TearFree" is a modesetting-driver option; Intel hardware needs a logout
# (or an X restart) before it takes effect.

set -euo pipefail
# shellcheck source=../lib/common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"

step "45 | Xorg: touchpad and tear-free rendering"

install_repo_file config/xorg/40-mba12-touchpad.conf \
  /etc/X11/xorg.conf.d/40-mba12-touchpad.conf 0644
install_repo_file config/xorg/20-mba12-tearfree.conf \
  /etc/X11/xorg.conf.d/20-mba12-tearfree.conf 0644

# Live equivalents, so the current session feels the change immediately.
if have xinput && user_session_bus; then
  # Keep the curve in sync with config/xorg/40-mba12-touchpad.conf.
  user_apply xinput set-prop bcm5974 "libinput Accel Custom Motion Step" 2.0
  user_apply xinput set-prop bcm5974 "libinput Accel Custom Motion Points" \
    0.000 0.216 0.576 1.217 2.037 3.056 4.177 5.348 6.519 7.639 8.659 9.712 \
    10.696 11.698 12.599 13.498 14.398 15.298 16.198 17.098 17.998 18.898
  user_apply xinput set-prop bcm5974 "libinput Accel Custom Scroll Step" 1.0
  user_apply xinput set-prop bcm5974 "libinput Accel Custom Scroll Points" \
    0.000 0.250 0.500 0.750 1.000 1.250 1.500 1.750 2.000 2.250 2.500 3.581 \
    4.661 5.742 6.822 7.903 8.983 10.064 11.144 12.225 13.306 14.386 15.467 \
    16.547 17.628 18.708 19.789 20.869 21.950 23.031 24.111 25.192 26.272 \
    27.353 28.433 29.514 30.594 31.675 32.756 33.836 34.917 35.997 37.078 \
    38.158 39.239 40.319 41.400 42.300
  user_apply xinput set-prop bcm5974 "libinput Accel Profile Enabled" 0 0 1
  # xinput spells this Scrolling; the Xorg option is ScrollPixelDistance.
  user_apply xinput set-prop bcm5974 "libinput Scrolling Pixel Distance" 20
  user_apply xinput set-prop bcm5974 "libinput Middle Emulation Enabled" 1
else
  info "no live X session found; settings apply at next login"
fi

info "log out and back in for TearFree (and the Xorg touchpad settings)"
