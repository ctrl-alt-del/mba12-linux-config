#!/usr/bin/env bash
# 00-preflight.sh - make sure this is the machine the repo was written for,
# and print the state the later steps depend on.

set -euo pipefail
# shellcheck source=../lib/common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"

step "00 | Preflight"

model="$(dmi_field product_name)"
if [[ "$model" != "$MBA_MODEL" ]]; then
  if ((DRY_RUN)) || [[ "$MBA_FORCE" == "1" ]]; then
    warn "expected $MBA_MODEL ($MBA_MODEL_DESC), found '$model' - continuing because dry run/forced"
  else
    die "expected $MBA_MODEL ($MBA_MODEL_DESC), found '$model' (set MBA_FORCE=1 to override)"
  fi
else
  ok "hardware: $model ($MBA_MODEL_DESC)"
fi

if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  if [[ "${ID:-}" == "linuxmint" ]]; then
    ok "distro: ${PRETTY_NAME:-Linux Mint}"
  else
    warn "distro: ${PRETTY_NAME:-unknown} (repo targets Linux Mint 22.x)"
  fi
  if [[ "${VERSION_ID:-0}" == 22* ]]; then
    ok "release series: 22.x"
  else
    warn "release series: ${VERSION_ID:-unknown} (repo targets 22.x)"
  fi
else
  warn "cannot read /etc/os-release"
fi

if ((!DRY_RUN)) && [[ $EUID -ne 0 ]]; then
  die "apply mode needs root (use sudo ./install.sh --apply)"
fi

for tool in dpkg-query systemctl update-grub; do
  have "$tool" || warn "missing tool: $tool"
done

printf '\nCurrent state:\n'
print_facts

printf '\nNotes for the steps below:\n'
if [[ "$(backlight_devices)" == *intel_backlight* ]]; then
  printf '  - intel_backlight is present; step 40 will only handle permissions.\n'
else
  printf '  - only ACPI video backlight is exposed; step 40 will add acpi_backlight=native\n'
  printf '    to the kernel command line, which needs a reboot before it takes effect.\n'
fi
if [[ "$(mem_sleep_mode)" == "deep" ]]; then
  printf '  - S3 ("deep") is already the default sleep state.\n'
else
  printf '  - sleep state is "%s"; step 50 will switch the default to "deep".\n' "$(mem_sleep_mode)"
fi
if (($(swap_total_mb) < $(mem_total_mb))); then
  printf '  - swap (%s MiB) is smaller than RAM (%s MiB): hibernate is skipped.\n' \
    "$(swap_total_mb)" "$(mem_total_mb)"
fi

ok "preflight passed"
