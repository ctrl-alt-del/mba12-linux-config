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
  jq ripgrep fzf fd-find bat zoxide tree unzip
  pciutils usbutils lm-sensors smartmontools iw
  wmctrl xprintidle gammastep rofi
  python3-gi gir1.2-gtk-3.0 python3-cairo python3-pil pulseaudio-utils xinput
  light-locker xfce4-clipman-plugin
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

# The Mint import component carries stale builds. Use Sublime HQ's signed apt
# repository so `apt install`/`apt upgrade` tracks stable releases. Both
# packages share the same source and package names as the Mint copies.
SUBLIME_PKGS=(sublime-text sublime-merge)
SUBLIME_KEY=/etc/apt/keyrings/sublimehq-pub.asc
SUBLIME_KEY_URL=https://download.sublimetext.com/sublimehq-pub.gpg
SUBLIME_SOURCE=/etc/apt/sources.list.d/sublime-text.sources

repo_changed=0
sublime_repo_ok=1
if [[ ! -s "$SUBLIME_KEY" ]]; then
  repo_changed=1
  if ((DRY_RUN)); then
    plan "download Sublime HQ APT signing key to $SUBLIME_KEY"
  else
    tmp_key="$(mktemp)"
    if have curl && curl -fsSL --max-time 30 "$SUBLIME_KEY_URL" -o "$tmp_key"; then
      install_content "$SUBLIME_KEY" 0644 <"$tmp_key"
    else
      warn "could not download the Sublime HQ APT signing key; skipping Sublime repository"
      sublime_repo_ok=0
    fi
    rm -f -- "$tmp_key"
  fi
fi

desired_source="$(printf '%s\n' \
  'Types: deb' \
  'URIs: https://download.sublimetext.com/' \
  'Suites: apt/stable/' \
  'Signed-By: /etc/apt/keyrings/sublimehq-pub.asc')"
if ((sublime_repo_ok)); then
  if [[ "$(cat "$SUBLIME_SOURCE" 2>/dev/null || true)" != "$desired_source" ]]; then
    repo_changed=1
    install_content "$SUBLIME_SOURCE" 0644 <<<"$desired_source"
  else
    ok "unchanged: $SUBLIME_SOURCE"
  fi
fi

missing=()
for p in "${CORE_PKGS[@]}" "${POWER_PKGS[@]}"; do
  pkg_installed "$p" || missing+=("$p")
done

sublime_missing=0
for p in "${SUBLIME_PKGS[@]}"; do
  pkg_installed "$p" || sublime_missing=1
done

wanted=("${missing[@]}")
if ((sublime_repo_ok)) && ((repo_changed || sublime_missing)); then
  for p in "${SUBLIME_PKGS[@]}"; do
    [[ " ${wanted[*]} " == *" $p "* ]] || wanted+=("$p")
  done
fi

if ((${#wanted[@]} == 0)); then
  ok "all packages already installed"
  exit 0
fi

# Drop packages apt cannot resolve (e.g. mbpfan is not in every mirror).
available=()
for p in "${wanted[@]}"; do
  if [[ " ${SUBLIME_PKGS[*]} " != *" $p "* ]] &&
    apt-cache policy "$p" 2>/dev/null | grep 'Candidate: (none)' >/dev/null; then
    warn "package not available in configured mirrors, skipping: $p"
  else
    available+=("$p")
  fi
done

if ((${#available[@]} == 0)); then
  warn "nothing installable from: ${wanted[*]}"
  exit 0
fi

info "packages to install/update: ${available[*]}"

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
