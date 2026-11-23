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
  user_apply xinput set-prop bcm5974 "libinput Accel Speed" 0.2
  user_apply xinput set-prop bcm5974 "libinput Scroll Pixel Distance" 20
  user_apply xinput set-prop bcm5974 "libinput Middle Emulation Enabled" 1
else
  info "no live X session found; settings apply at next login"
fi

info "log out and back in for TearFree (and the Xorg touchpad defaults)"
