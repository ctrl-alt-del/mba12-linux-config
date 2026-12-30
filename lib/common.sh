#!/usr/bin/env bash
# lib/common.sh - shared helpers for mba12-linux-config.
#
# Sourced by install.sh, scripts/*.sh and bin/mba-config. This file only
# defines functions and reads environment variables; sourcing it must never
# modify the system.
#
# Safety model: DRY_RUN defaults to 1. Every mutating helper below either
# prints a plan (dry run) or records a backup before writing (apply mode).

set -euo pipefail

: "${DRY_RUN:=1}"
: "${ASSUME_YES:=0}"
: "${MBA_FORCE:=0}"
: "${VERBOSE:=0}"
: "${REBOOT_NEEDED:=0}"

# install.sh is normally started with sudo; make sure $HOME points at the
# invoking user's home, not /root, so dotfiles land in the right place.
MBA_TARGET_USER="${SUDO_USER:-$(id -un)}"
MBA_TARGET_GROUP="$(id -gn "$MBA_TARGET_USER" 2>/dev/null || id -gn)"
if [[ $EUID -eq 0 && -n "${SUDO_USER:-}" ]]; then
  _target_home="$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6)"
  if [[ -n "$_target_home" ]]; then
    HOME="$_target_home"
    export HOME
  fi
  unset _target_home
fi

# shellcheck disable=SC2034  # shared with scripts/*.sh via `source`
MBA_MODEL="MacBookAir5,2"
# shellcheck disable=SC2034
MBA_MODEL_DESC="MacBook Air 11\" (Mid-2012)"
MBA_REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
MBA_STAMP="$(date +%Y%m%d-%H%M%S)"
MBA_BACKUP_ROOT="${MBA_BACKUP_ROOT:-/var/backups/mba12-linux-config}"
MBA_BACKUP_DIR="$MBA_BACKUP_ROOT/$MBA_STAMP"
# shellcheck disable=SC2034  # used by scripts/60-dotfiles.sh
MBA_DOTFILE_BACKUP="$HOME/.dotfiles-backup-$MBA_STAMP"

MBA_CHANGED=0
MBA_SKIPPED=0
MBA_WARNINGS=0
# When install.sh runs the steps it points all of them at one file so the
# final summary can aggregate counters across the child processes.
MBA_STATE_FILE="${MBA_STATE_FILE:-}"

if [[ -t 1 ]]; then
  C_RESET=$'\033[0m' C_BOLD=$'\033[1m' C_DIM=$'\033[2m'
  C_RED=$'\033[31m' C_GREEN=$'\033[32m' C_YELLOW=$'\033[33m' C_BLUE=$'\033[34m'
else
  C_RESET='' C_BOLD='' C_DIM='' C_RED='' C_GREEN='' C_YELLOW='' C_BLUE=''
fi

_count() {
  local kind="$1"
  case "$kind" in
    change) MBA_CHANGED=$((MBA_CHANGED + 1)) ;;
    skip)   MBA_SKIPPED=$((MBA_SKIPPED + 1)) ;;
    warn)   MBA_WARNINGS=$((MBA_WARNINGS + 1)) ;;
  esac
  if [[ -n "$MBA_STATE_FILE" ]]; then
    printf '%s\n' "$kind" >>"$MBA_STATE_FILE"
  fi
}

log()  { printf '%s\n' "$*"; }
info() { printf '%s[i]%s %s\n' "$C_BLUE" "$C_RESET" "$*"; }
ok()   { printf '%s[ok]%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '%s[!]%s %s\n' "$C_YELLOW" "$C_RESET" "$*"; _count warn; }
die()  { printf '%s[x]%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; exit 1; }
step() { printf '\n%s==> %s%s\n' "$C_BOLD" "$*" "$C_RESET"; }
plan() { printf '  %s[plan]%s %s\n' "$C_YELLOW" "$C_RESET" "$*"; _count skip; }

# own_for_user PATH... - hand root-created files back to the invoking user.
own_for_user() {
  [[ $EUID -eq 0 ]] || return 0
  chown -h -- "$MBA_TARGET_USER:$MBA_TARGET_GROUP" "$@" 2>/dev/null || true
}

have() { command -v -- "$1" >/dev/null 2>&1; }

# run CMD... - show the command, execute it unless this is a dry run.
run() {
  if ((DRY_RUN)); then
    plan "$*"
  else
    ((VERBOSE)) && printf '  %s$ %s%s\n' "$C_DIM" "$*" "$C_RESET"
    "$@"
    _count change
  fi
}

# as_root CMD... - run(), escalating through sudo when not already root.
as_root() {
  if [[ $EUID -eq 0 ]]; then
    run "$@"
  else
    run sudo -n -- "$@"
  fi
}

pkg_installed() {
  dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep 'install ok installed' >/dev/null
}

# backup_file PATH - copy PATH into the run's backup tree (apply mode only).
backup_file() {
  local src="$1" dest
  [[ -e "$src" ]] || return 0
  dest="$MBA_BACKUP_DIR$src"
  mkdir -p -- "$(dirname -- "$dest")"
  cp -a -- "$src" "$dest"
  info "backup: $src -> $dest"
}

# install_content DEST [MODE] - read content from stdin and install it.
install_content() {
  local dest="$1" mode="${2:-0644}" tmp
  tmp="$(mktemp)"
  cat >"$tmp"

  if [[ -e "$dest" ]] && cmp -s -- "$tmp" "$dest"; then
    ok "unchanged: $dest"
    rm -f -- "$tmp"
    return 0
  fi

  if ((DRY_RUN)); then
    plan "write $dest (mode $mode)"
    if [[ -e "$dest" ]] && have diff; then
      diff -u -- "$dest" "$tmp" | sed 's/^/    /' || true
    fi
    rm -f -- "$tmp"
    return 0
  fi

  backup_file "$dest"
  install -D -m "$mode" -- "$tmp" "$dest"
  ok "wrote: $dest"
  _count change
  rm -f -- "$tmp"
}

# ------------------------- user-session helpers ----------------------------
user_uid() { id -u "$MBA_TARGET_USER" 2>/dev/null || printf ''; }

user_session_bus() {
  local uid
  uid="$(user_uid)"
  [[ -n "$uid" && -S "/run/user/$uid/bus" ]]
}

# as_user CMD... - run CMD as the desktop user (used when install.sh is root).
as_user() {
  local uid
  uid="$(user_uid)"
  if [[ $EUID -eq 0 && "$MBA_TARGET_USER" != "root" ]]; then
    runuser -u "$MBA_TARGET_USER" -- env \
      HOME="$HOME" USER="$MBA_TARGET_USER" LOGNAME="$MBA_TARGET_USER" \
      DISPLAY="${DISPLAY:-:0.0}" \
      XAUTHORITY="$HOME/.Xauthority" \
      XDG_RUNTIME_DIR="/run/user/$uid" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
      "$@"
  else
    "$@"
  fi
}

# user_apply CMD... - a mutating command in the user session; honours DRY_RUN.
user_apply() {
  if ((DRY_RUN)); then
    plan "$*"
  else
    as_user "$@"
    _count change
  fi
}

# xfconf_set CHANNEL PROPERTY TYPE VALUE - idempotent per-user xfconf write.
xfconf_set() {
  local channel="$1" prop="$2" type="$3" value="$4" current
  if ! have xfconf-query; then
    warn "xfconf-query not installed; cannot set $channel $prop"
    return 0
  fi
  current="$(as_user xfconf-query -c "$channel" -p "$prop" 2>/dev/null || true)"
  if [[ "$current" == "$value" ]]; then
    ok "unchanged: $channel $prop"
    return 0
  fi
  if ! user_session_bus; then
    warn "no active session for $MBA_TARGET_USER; re-run after login: $channel $prop"
    return 0
  fi
  if ((DRY_RUN)); then
    plan "xfconf: $channel $prop = $value"
    return 0
  fi
  if [[ -n "$current" ]]; then
    as_user xfconf-query -c "$channel" -p "$prop" -s "$value"
  else
    as_user xfconf-query -c "$channel" -p "$prop" -n -t "$type" -s "$value"
  fi
  ok "xfconf: $channel $prop = $value"
  _count change
}

# install_user_file DEST [MODE] - install_content + hand ownership to user.
install_user_file() {
  local dest="$1" mode="${2:-0644}"
  install_content "$dest" "$mode"
  ((DRY_RUN)) && return 0
  own_for_user "$(dirname -- "$dest")" "$dest"
}

# install_repo_file REL_PATH DEST [MODE] - install a file from this repo.
install_repo_file() {
  local rel="$1" dest="$2" mode="${3:-0644}" src
  src="$MBA_REPO_ROOT/$rel"
  if [[ ! -f "$src" ]]; then
    warn "missing repo file: $rel"
    return 0
  fi
  install_content "$dest" "$mode" <"$src"
}

# replace_in_file FILE SED_EXPR - rewrite FILE in place, keeping its mode.
replace_in_file() {
  local file="$1" expr="$2" tmp mode
  if [[ ! -f "$file" ]]; then
    warn "not present, skipping: $file"
    return 0
  fi
  tmp="$(mktemp)"
  sed -E -- "$expr" "$file" >"$tmp"

  if cmp -s -- "$tmp" "$file"; then
    ok "unchanged: $file"
    rm -f -- "$tmp"
    return 0
  fi

  if ((DRY_RUN)); then
    plan "edit $file"
    if have diff; then diff -u -- "$file" "$tmp" | sed 's/^/    /' || true; fi
    rm -f -- "$tmp"
    return 0
  fi

  mode="$(stat -c '%a' -- "$file")"
  backup_file "$file"
  cat -- "$tmp" >"$file"
  chmod -- "$mode" "$file"
  ok "updated: $file"
  _count change
  rm -f -- "$tmp"
}

# set_grub_cmdline_param KEY=VALUE - idempotently add/replace a kernel
# parameter in GRUB_CMDLINE_LINUX_DEFAULT and regenerate grub.cfg.
set_grub_cmdline_param() {
  local param="$1" key="${1%%=*}" file=/etc/default/grub
  local line current new tokens=() out=() t

  if [[ ! -f "$file" ]]; then
    warn "no $file - cannot set kernel parameter '$param'"
    return 0
  fi

  line="$(grep -E '^GRUB_CMDLINE_LINUX_DEFAULT=' "$file" | tail -n1 || true)"
  if [[ -z "$line" ]]; then
    warn "GRUB_CMDLINE_LINUX_DEFAULT not found in $file"
    return 0
  fi

  current="${line#*=}"
  current="${current#\"}"
  current="${current%\"}"
  read -r -a tokens <<<"$current" || true

  for t in "${tokens[@]}"; do
    if [[ "$t" == "$key" || "$t" == "$key="* ]]; then
      continue
    fi
    out+=("$t")
  done
  out+=("$param")

  new="GRUB_CMDLINE_LINUX_DEFAULT=\"${out[*]}\""
  if [[ "$new" == "$line" ]]; then
    ok "kernel parameter already set: $param"
    return 0
  fi

  info "kernel command line: '$param'"
  replace_in_file "$file" "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|$new|"
  as_root update-grub
  flag_reboot
}

# flag_reboot - mark the run as needing a reboot (survives step boundaries).
flag_reboot() {
  REBOOT_NEEDED=1
  if [[ -n "$MBA_STATE_FILE" ]]; then
    : >"$MBA_STATE_FILE.reboot"
  fi
}

# ------------------------------- facts ------------------------------------

distro_pretty() {
  (. /etc/os-release 2>/dev/null; printf '%s' "${PRETTY_NAME:-unknown}")
}

dmi_field() {
  local f="/sys/class/dmi/id/$1"
  [[ -r "$f" ]] && cat "$f" || printf 'unknown'
}

net_driver() {
  local dev name
  for dev in /sys/class/net/*; do
    [[ -e "$dev/device/driver" ]] || continue
    name="$(basename -- "$dev")"
    printf '%s:%s\n' "$name" "$(basename -- "$(readlink -f -- "$dev/device/driver")")"
  done
}

wifi_driver() {
  net_driver | awk -F: '/^(wl|wlan|wlp|wlo)/ { print $2; exit }'
}

# wifi_active_link - "SSID @ 5240 MHz (ch 48)" for the connected Wi-Fi device.
wifi_active_link() {
  command -v nmcli >/dev/null 2>&1 || return 0
  nmcli -t -f IN-USE,SSID,FREQ,CHAN device wifi list --rescan no 2>/dev/null |
    awk -F: '$1 == "*" { printf "%s @ %s (ch %s)", $2, $3, $4; exit }' || true
}

backlight_devices() {
  ls /sys/class/backlight 2>/dev/null | tr '\n' ' ' | sed 's/ $//'
}

kbd_led_exists() { [[ -e /sys/class/leds/smc::kbd_backlight/brightness ]]; }

mem_sleep_mode() {
  local raw mode
  [[ -r /sys/power/mem_sleep ]] || { printf 'unknown'; return 0; }
  raw="$(cat /sys/power/mem_sleep)"
  mode="$(printf '%s' "$raw" | sed -n 's/.*\[\([a-z]*\)\].*/\1/p')"
  # Kernels with a single supported state print it without brackets.
  [[ -n "$mode" ]] || mode="$(printf '%s' "$raw" | tr -d '[:space:]')"
  printf '%s' "$mode"
}

# zram is RAM-backed: it can hold anonymous pages but not a hibernation image.
# Count only disk/swapfile devices for the hibernate checks and the swap line.
swap_device() {
  swapon --show=NAME --noheadings 2>/dev/null | awk '$1 !~ /^\/dev\/zram/ { print; exit }'
}

mem_total_mb() { awk '/^MemTotal:/ { print int($2 / 1024) }' /proc/meminfo; }
swap_total_mb() {
  awk 'NR > 1 && $1 !~ /^\/dev\/zram/ { sum += $3 } END { print int(sum / 1024) }' /proc/swaps 2>/dev/null
}

# print_facts - human-readable inventory used by preflight and status.
print_facts() {
  local boot="BIOS" drv bl kbd
  [[ -d /sys/firmware/efi ]] && boot="EFI"

  drv="$(wifi_driver || true)"
  bl="$(backlight_devices)"
  kbd="(absent)"
  if kbd_led_exists; then
    kbd="smc::kbd_backlight (max $(cat /sys/class/leds/smc::kbd_backlight/max_brightness 2>/dev/null))"
  fi

  printf '  %-12s %s\n' \
    "model" "$(dmi_field product_name) / $(dmi_field board_name)" \
    "distro" "$(distro_pretty)" \
    "kernel" "$(uname -r)" \
    "boot" "$boot" \
    "wifi" "${drv:-none}" \
    "backlight" "${bl:-none}" \
    "kbd-led" "$kbd" \
    "sleep" "$(mem_sleep_mode)" \
    "ram" "$(mem_total_mb) MiB" \
    "swap" "$(swap_total_mb) MiB on $(swap_device || true)"
}

# summary - one-liner closing the run; reboot hint when relevant.
summary() {
  local changed="$MBA_CHANGED" skipped="$MBA_SKIPPED" warnings="$MBA_WARNINGS"
  local reboot="$REBOOT_NEEDED"

  if [[ -n "$MBA_STATE_FILE" && -f "$MBA_STATE_FILE" ]]; then
    changed="$(grep -c '^change$' "$MBA_STATE_FILE" || true)"
    skipped="$(grep -c '^skip$' "$MBA_STATE_FILE" || true)"
    warnings="$(grep -c '^warn$' "$MBA_STATE_FILE" || true)"
    if [[ -f "$MBA_STATE_FILE.reboot" ]]; then
      reboot=1
    fi
  fi

  printf '\n'
  if ((DRY_RUN)); then
    log "Dry run complete: ${skipped} planned action(s), 0 changes made."
    log "Review the plan above, then run: sudo ./install.sh --apply"
  else
    ok "Applied: ${changed} change(s), ${skipped} skipped, ${warnings} warning(s)."
    if ((reboot)); then
      warn "Reboot required (kernel command line or driver changes)."
    fi
    log "Backups (if any): $MBA_BACKUP_DIR"
  fi
}
