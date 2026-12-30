#!/usr/bin/env bash
# 20-wifi.sh - the BCM43224 works best with Broadcom's out-of-tree "wl"
# driver on this machine. If "wl" is already the active driver (the case on
# this install), keep it, hard-block the in-kernel alternatives and stop
# NetworkManager from enabling Wi-Fi powersave.
#
# If the machine is currently on brcmsmac/b43 this script does NOT silently
# swap drivers: broadcom-sta-dkms is a DKMS build and can fail after a kernel
# bump, which would leave the laptop without Wi-Fi. It prints the exact
# commands instead and only acts when MBA_INSTALL_WL=1 is set.

set -euo pipefail
# shellcheck source=../lib/common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"

step "20 | Broadcom BCM43224 Wi-Fi"

driver="$(wifi_driver || true)"
if [[ -z "$driver" ]]; then
  if ((DRY_RUN)); then
    warn "no Wi-Fi driver detected (fine for a review run)"
  else
    die "no Wi-Fi driver detected; check 'lspci -nn | grep 14e4:4353' and dmesg"
  fi
elif [[ "$driver" == "wl" ]]; then
  ok "active driver: wl (broadcom-sta)"
  if dkms status 2>/dev/null | grep -i broadcom >/dev/null; then
    info "$(dkms status 2>/dev/null | grep -i broadcom | head -n1)"
  fi
elif [[ "$driver" == "brcmsmac" || "$driver" == "b43" || "$driver" == "bcma" ]]; then
  warn "active driver: $driver (functional, but prone to drops on BCM43224)"
  if [[ "${MBA_INSTALL_WL:-0}" == "1" ]]; then
    info "installing broadcom-sta-dkms as requested (MBA_INSTALL_WL=1)"
    as_root apt-get install -y broadcom-sta-dkms
    as_root modprobe -r brcmsmac bcma ssb b43 2>/dev/null || true
    as_root modprobe wl
  else
    cat <<'EOF'
  To switch to the wl driver manually:

      sudo apt install broadcom-sta-dkms
      sudo modprobe -r brcmsmac bcma ssb b43
      sudo modprobe wl
      # then re-run: sudo ./install.sh --apply --only wifi

  Keep an Ethernet/USB-tether fallback: if the DKMS build fails you can
  boot the previous kernel, or remove the module and use brcmsmac again.
EOF
  fi
else
  warn "unexpected Wi-Fi driver: $driver"
fi

if [[ "$driver" == "wl" ]]; then
  # In-kernel drivers must not race wl for the same PCI function.
  install_content /etc/modprobe.d/mba12-wifi.conf <<'EOF'
# Managed by mba12-linux-config. BCM43224 is driven by Broadcom's "wl"
# (broadcom-sta-dkms); keep the in-kernel alternatives from grabbing it.
blacklist brcmsmac
blacklist bcma
blacklist ssb
blacklist b43
blacklist b43legacy
EOF

  # Powersave on wl is a well-known source of stalls and dropped DHCP leases.
  install_content /etc/NetworkManager/conf.d/99-mba12-wifi-powersave.conf <<'EOF'
# Managed by mba12-linux-config.
# 2 = disable powersave; wl's powersave causes latency spikes and disconnects.
[connection]
wifi.powersave = 2
EOF

  if ((!DRY_RUN)); then
    as_root modprobe -r brcmsmac bcma ssb b43 2>/dev/null || true
    as_root systemctl reload NetworkManager || warn "could not reload NetworkManager"
  fi
fi

if have rfkill; then
  if rfkill list wifi 2>/dev/null | grep 'Soft blocked: yes' >/dev/null; then
    warn "Wi-Fi is soft-blocked; run: rfkill unblock wifi"
  else
    ok "Wi-Fi is not rfkill-blocked"
  fi
fi

# Band matters more than the driver on this chip: channel 2 is shared with
# roughly a dozen APs here, while 5 GHz stays quiet (docs/wifi.md).
wm_link="$(nmcli -t -f IN-USE,SSID,FREQ dev wifi list --rescan no 2>/dev/null |
  awk -F: '$1 == "*" { print $2 "|" $3; exit }' || true)"
if [[ -n "$wm_link" ]]; then
  wm_ssid="${wm_link%%|*}"
  wm_freq="${wm_link##*|}"
  if [[ "$wm_freq" == 24??* ]]; then
    warn "connected on 2.4 GHz ($wm_freq): the 5 GHz AP of the same router is usually much faster"
    info "after connecting to it once: nmcli connection modify '<profile>' connection.autoconnect-priority 10"
  else
    ok "connected on $wm_freq ($wm_ssid)"
  fi
fi

info "after a kernel upgrade run: 'dkms status' and, if needed, 'sudo dkms autoinstall'"
