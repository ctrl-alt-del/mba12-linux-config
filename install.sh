#!/usr/bin/env bash
# install.sh - entry point for mba12-linux-config.
#
# Defaults to a dry run. Nothing on the system is modified until you pass
# --apply, and --apply escalates to root through sudo.
#
#   ./install.sh                 # show the plan
#   sudo ./install.sh --apply    # do it
#   ./install.sh --list          # list steps
#   sudo ./install.sh --apply --only power,dotfiles

set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ORIG_ARGS=("$@")

DRY_RUN=1
ASSUME_YES=0
ONLY=""
SHOW_LIST=0

STEPS=(
  00-preflight
  10-packages
  20-wifi
  30-input
  35-ime
  40-display
  45-xorg
  50-power
  60-dotfiles
  70-desktop
  90-verify
)

step_desc() {
  case "$1" in
    00-preflight) printf 'Verify model, distro, privileges and current hardware state' ;;
    10-packages)  printf 'Install small CLI + power/brightness packages from apt' ;;
    20-wifi)      printf 'Pin the BCM43224 to the working wl driver, disable Wi-Fi powersave' ;;
    30-input)     printf 'Configure hid_apple Fn-key behaviour; check bcm5974 trackpad' ;;
    35-ime)       printf 'Install fcitx5 with Chinese Pinyin and select it for the session' ;;
    40-display)   printf 'Expose intel_backlight, fix keyboard backlight permissions' ;;
    45-xorg)      printf 'Persist touchpad tuning and enable TearFree rendering' ;;
    50-power)     printf 'TLP, mbpfan, deep sleep and (only if swap is large enough) hibernate' ;;
    60-dotfiles)  printf 'Symlink dotfiles and helper scripts into $HOME' ;;
    70-desktop)   printf 'Idle/DPMS policy, Mac-style shortcuts, Firefox VA-API/pixel scroll, night light' ;;
    90-verify)    printf 'Read-only post-install checks with actionable hints' ;;
    *)            printf 'Unknown step' ;;
  esac
}

usage() {
  cat <<EOF
Usage: ./install.sh [options]

Options:
  --apply            Actually change the system (requires root; uses sudo).
  --dry-run          Print what would change. This is the default.
  --only LIST        Comma-separated steps, e.g. --only wifi,power.
  --list             List available steps and exit.
  -y, --yes          Do not ask anything (all prompts are avoided anyway).
  -h, --help         Show this help.

Environment:
  FNMODE=1|2|3       hid_apple Fn behaviour for step 30 (default: 2).
  MBA_FORCE=1        Allow running on a machine that is not a MacBookAir5,2.
EOF
}

while (($#)); do
  case "$1" in
    --apply)      DRY_RUN=0 ;;
    --dry-run)    DRY_RUN=1 ;;
    --only)       ONLY="${2:?--only needs a value}"; shift ;;
    --only=*)     ONLY="${1#*=}" ;;
    --yes|-y)     ASSUME_YES=1 ;;
    --list)       SHOW_LIST=1 ;;
    -h|--help)    usage; exit 0 ;;
    *)            printf 'unknown argument: %s\n\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

export DRY_RUN ASSUME_YES

# shellcheck source=lib/common.sh
source "$ROOT/lib/common.sh"

if ((SHOW_LIST)); then
  printf 'Available steps:\n\n'
  for s in "${STEPS[@]}"; do
    printf '  %-12s %s\n' "$s" "$(step_desc "$s")"
  done
  exit 0
fi

# Root is needed to write under /etc, run dpkg and update grub/initramfs.
if ((!DRY_RUN)) && [[ $EUID -ne 0 ]]; then
  have sudo || die "apply mode needs root, but sudo is not installed"
  info "apply mode needs root, re-executing through sudo"
  exec sudo -E -- bash "$ROOT/install.sh" "${ORIG_ARGS[@]}"
fi

resolve_step() {
  local q="$1" s matches=()
  # Friendly aliases for the steps added for the desktop tuning.
  case "$q" in
    touchpad|tearfree|xorg)        q="45-xorg" ;;
    desktop|shortcuts|firefox)     q="70-desktop" ;;
  esac
  for s in "${STEPS[@]}"; do
    [[ "$s" == *"$q"* ]] && matches+=("$s")
  done
  if ((${#matches[@]} != 1)); then
    die "step '$q' is ambiguous or unknown; see --list"
  fi
  printf '%s' "${matches[0]}"
}

run_steps=("${STEPS[@]}")
if [[ -n "$ONLY" ]]; then
  run_steps=()
  IFS=',' read -r -a wanted <<<"$ONLY"
  for w in "${wanted[@]}"; do
    w="${w//[[:space:]]/}"
    [[ -n "$w" ]] || continue
    run_steps+=("$(resolve_step "$w")")
  done
fi

MBA_STATE_FILE="$(mktemp)"
export MBA_STATE_FILE
trap 'rm -f -- "$MBA_STATE_FILE" "$MBA_STATE_FILE.reboot"' EXIT INT TERM

printf '%s\n' "${C_BOLD}mba12-linux-config${C_RESET} - $(distro_pretty) on $(dmi_field product_name)"
if ((DRY_RUN)); then
  printf 'Mode: %sdry run%s (no changes)\n' "$C_YELLOW" "$C_RESET"
else
  printf 'Mode: %sapply%s\n' "$C_GREEN" "$C_RESET"
fi

for s in "${run_steps[@]}"; do
  if ((DRY_RUN)) && [[ "$s" == "90-verify" ]]; then
    info "skipping $s in dry-run mode (it describes the post-apply state)"
    continue
  fi
  script="$ROOT/scripts/$s.sh"
  [[ -f "$script" ]] || die "missing script: $script"
  DRY_RUN="$DRY_RUN" ASSUME_YES="$ASSUME_YES" \
    MBA_REPO_ROOT="$ROOT" bash "$script"
done

summary
