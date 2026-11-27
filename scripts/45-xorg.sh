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
    0.000 0.216 0.490 1.034 1.731 2.598 3.550 4.546 5.541 6.493 7.360 8.255 \
    9.092 9.943 10.709 11.474 12.238 13.003 13.768 14.533 15.298 16.063
  user_apply xinput set-prop bcm5974 "libinput Accel Custom Scroll Step" 1.0
  user_apply xinput set-prop bcm5974 "libinput Accel Custom Scroll Points" \
    0.000 0.110 0.221 0.332 0.444 0.558 0.674 0.792 0.913 1.037 1.165 1.296 \
    1.432 1.572 1.718 1.868 2.025 2.188 2.358 2.534 2.718 2.910 3.109 3.318 \
    3.535 3.761 3.998 4.244 4.501 4.769 5.048 5.339 5.641 5.956 6.284 6.626 \
    6.980 7.349 7.732 8.130 8.543 8.972 9.416 9.877 10.354 10.849 11.361 \
    11.891
  user_apply xinput set-prop bcm5974 "libinput Accel Profile Enabled" 0 0 1
  # xinput spells this Scrolling; the Xorg option is ScrollPixelDistance.
  user_apply xinput set-prop bcm5974 "libinput Scrolling Pixel Distance" 20
  user_apply xinput set-prop bcm5974 "libinput Middle Emulation Enabled" 1
else
  info "no live X session found; settings apply at next login"
fi

info "log out and back in for TearFree (and the Xorg touchpad settings)"
