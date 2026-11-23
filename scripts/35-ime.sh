#!/usr/bin/env bash
# 35-ime.sh - Chinese Pinyin input method (fcitx5 on Xfce/X11).
#
# Why fcitx5: it is the maintained stack for Pinyin on X11, it has a native
# GTK frontend for Xfce apps and a Qt frontend for the few Qt apps here, and
# im-config on this image already knows how to launch it. ibus-libpinyin is
# the alternative; installing both is the usual cause of "the input method
# does not start", so this step never pulls ibus in.
#
# The session hand-off matters more than the packages: lightdm runs
# /etc/X11/Xsession, which sources /etc/X11/Xsession.d/70im-config_launch.
# That reads ~/.xinputrc, exports GTK_IM_MODULE/QT_IM_MODULE/XMODIFIERS and
# starts `fcitx5 -d`. Writing ~/.xinputrc is therefore the whole "default
# input method" setting; no ~/.xprofile or autostart entry is needed.

set -euo pipefail
# shellcheck source=../lib/common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"

step "35 | Chinese Pinyin input (fcitx5)"

PKGS=(
  fcitx5
  fcitx5-chinese-addons
  fcitx5-frontend-gtk2
  fcitx5-frontend-gtk3
  fcitx5-frontend-gtk4
  fcitx5-frontend-qt5
  fcitx5-frontend-qt6
  fcitx5-config-qt
  im-config
)

# --- packages ---------------------------------------------------------------
missing=()
for p in "${PKGS[@]}"; do
  pkg_installed "$p" || missing+=("$p")
done

if ((${#missing[@]} == 0)); then
  ok "fcitx5 and the Pinyin addon are already installed"
elif ((DRY_RUN)); then
  plan "apt-get install --no-install-recommends ${missing[*]}"
else
  info "installing ${#missing[@]} package(s) (no recommends, ~54 MB)"
  as_root apt-get install -y --no-install-recommends "${missing[@]}"
  if pkg_installed fcitx5 && pkg_installed fcitx5-chinese-addons; then
    ok "installed fcitx5 + Pinyin"
  else
    die "fcitx5 did not install cleanly; check 'apt-get install -f'"
  fi
fi

# --- sanity checks ----------------------------------------------------------
zh_font="$(fc-list :lang=zh 2>/dev/null | head -n1 || true)"
if [[ -n "$zh_font" ]]; then
  ok "CJK fonts present (Chinese text will render)"
else
  warn "no CJK font found; install fonts-noto-cjk or Chinese text shows as boxes"
fi

if pkg_installed ibus && pgrep -x ibus-daemon >/dev/null 2>&1; then
  warn "ibus is installed and running; two IME frameworks in one session race on start-up"
  info "pick one: im-config -n fcitx5 (both may be installed, only one selected)"
fi

# --- session selection ------------------------------------------------------
install_content "$HOME/.xinputrc" 0644 <<'EOF'
# Managed by mba12-linux-config.
# im-config reads this from /etc/X11/Xsession.d/70im-config_launch, exports
# GTK_IM_MODULE/QT_IM_MODULE/XMODIFIERS and starts 'fcitx5 -d'.
run_im fcitx5
EOF
own_for_user "$HOME/.xinputrc"

# --- seed a profile with Pinyin enabled -------------------------------------
# Only when there is none: never clobber a profile the user has tuned.
profile="$HOME/.config/fcitx5/profile"
if [[ -e "$profile" ]]; then
  ok "existing fcitx5 profile kept: $profile"
else
  install_content "$profile" 0644 <<'EOF'
[Groups/0]
Name=Default
Default Layout=us
DefaultIM=pinyin

[Groups/0/Items/0]
Name=keyboard-us
Layout=

[Groups/0/Items/1]
Name=pinyin
Layout=

[GroupOrder]
0=Default
EOF
  if [[ $EUID -eq 0 && -d "$HOME/.config/fcitx5" ]]; then
    chown -R -- "$MBA_TARGET_USER:$MBA_TARGET_GROUP" "$HOME/.config/fcitx5" 2>/dev/null || true
  fi
fi

cat <<'EOF'
  To finish:
    1. log out and back in - im-config starts fcitx5 with the session
       (or run `fcitx5 -d` once in a terminal to try it immediately)
    2. Ctrl+Space toggles English / Pinyin; the tray icon shows the mode
    3. add or reorder input methods with `fcitx5-configtool`
       (Settings -> Fcitx 5), where Pinyin settings live too
EOF
