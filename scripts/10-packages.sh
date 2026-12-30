#!/usr/bin/env bash
# 10-packages.sh - install the small set of packages this setup relies on.
# Everything here is optional for basic use; nothing replaces a desktop
# component or pulls in a second display manager.

set -euo pipefail
# shellcheck source=../lib/common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"

step "10 | Packages"

# Daily drivers, diagnostics and the screen locker.
# light-locker hands the lock screen to the LightDM greeter (slick-greeter),
# matching the cold-boot login UI; mba-display-wake recovers the display if
# the VT hand-off returns dark (see docs/desktop.md, "Screen locking").
CORE_PKGS=(
  git curl ca-certificates htop tmux vim
  jq ripgrep fzf tree unzip
  pciutils usbutils lm-sensors smartmontools iw
  wmctrl xprintidle gammastep rofi
  python3-gi gir1.2-gtk-3.0 python3-cairo pulseaudio-utils xinput
  light-locker
)

# Power, thermals and backlight control. tlp-rdw (the TLP radio wizard) is
# never configured and powertop is a manual diagnostic that no step uses; the
# CPU side is owned by mba-power, so both stay out of the install set.
POWER_PKGS=(
  tlp
  mbpfan
  zram-tools
  earlyoom
  brightnessctl
)

missing=()
for p in "${CORE_PKGS[@]}" "${POWER_PKGS[@]}"; do
  pkg_installed "$p" || missing+=("$p")
done

if ((${#missing[@]} == 0)); then
  ok "all packages already installed"
  exit 0
fi

# Drop packages apt cannot resolve (e.g. mbpfan is not in every mirror).
available=()
for p in "${missing[@]}"; do
  if apt-cache policy "$p" 2>/dev/null | grep 'Candidate: (none)' >/dev/null; then
    warn "package not available in configured mirrors, skipping: $p"
  else
    available+=("$p")
  fi
done

if ((${#available[@]} == 0)); then
  warn "nothing installable from: ${missing[*]}"
  exit 0
fi

info "missing packages: ${available[*]}"

if ((DRY_RUN)); then
  plan "apt-get update"
  plan "apt-get install -y --no-install-recommends ${available[*]}"
  exit 0
fi

as_root apt-get update -qq
DEBIAN_FRONTEND=noninteractive as_root \
  apt-get install -y --no-install-recommends "${available[@]}"

for p in "${available[@]}"; do
  pkg_installed "$p" && ok "installed: $p" || warn "install did not complete: $p"
done
