#!/usr/bin/env bash
# wifi-ab.sh - A/B the two BCM43224 drivers on this MacBook Air.
#
#   sudo bash scripts/wifi-ab.sh
#
# Phase A: the driver that is active now (normally wl), on the profile that
#          is active now.
# Phase B: brcmsmac, forced onto the SAME profile. NetworkManager otherwise
#          falls back to the 2.4 GHz twin of the SSID, which turns this into
#          a band comparison and hides the driver difference.
# Phase C: always back to wl, via a trap, even on error or Ctrl-C.
#
# This drops Wi-Fi for a minute or two and taints the kernel with the
# proprietary module in between. Run it from the console, not over SSH.
# Results: /tmp/wifi-ab.txt

set -uo pipefail
[[ ${EUID} -eq 0 ]] || { echo "run with sudo: sudo bash $0" >&2; exit 1; }

for tool in nmcli modprobe curl ping ip; do
  command -v "$tool" >/dev/null 2>&1 || { echo "missing tool: $tool" >&2; exit 1; }
done

OUT=/tmp/wifi-ab.txt
BL=/etc/modprobe.d/zz-wifi-ab.conf
GW=$(ip route show default | awk '/^default/ { print $3; exit }')
[[ -n $GW ]] || { echo "no default route; is Wi-Fi up?" >&2; exit 1; }

: >"$OUT"
log() { printf '%s\n' "$*" | tee -a "$OUT"; }

wifidev() {
  nmcli -t -f DEVICE,TYPE dev status 2>/dev/null |
    awk -F: '$2 == "wifi" { print $1; exit }'
}
have_net() { ping -c1 -W2 "$GW" >/dev/null 2>&1; }
wait_net() { local i; for i in $(seq 1 30); do have_net && return 0; sleep 2; done; return 1; }

# Remember the exact profile in use now; phase B and the revert both use it.
DEV=$(wifidev)
UUID=$(nmcli -g GENERAL.CON-UUID dev show "$DEV" 2>/dev/null | cut -d: -f1)

revert() {
  log ""
  log "== revert -> wl =="
  local d
  d=$(wifidev)
  [[ -n $d ]] && nmcli device disconnect "$d" >/dev/null 2>&1
  modprobe -r brcmsmac 2>/dev/null
  modprobe -r bcma 2>/dev/null
  rm -f "$BL"
  modprobe wl 2>/dev/null
  sleep 2
  systemctl restart NetworkManager >/dev/null 2>&1
  sleep 5
  [[ -n $UUID ]] && nmcli connection up "$UUID" >/dev/null 2>&1
  wait_net || true
  d=$(wifidev)
  log "after revert: dev=${d:-none} driver=$(basename "$(readlink -f "/sys/class/net/${d:-x}/device/driver" 2>/dev/null)" 2>/dev/null) net=$(have_net && echo up || echo DOWN)"
}
trap revert EXIT INT TERM

measure() {
  local tag=$1 d=$2 c0 p0 c1 p1 s
  if [[ -z $d ]]; then log "$tag: NO DEVICE"; return 1; fi
  log ""
  log "########## $tag (dev=$d, driver=$(basename "$(readlink -f "/sys/class/net/$d/device/driver" 2>/dev/null)" 2>/dev/null)) ##########"
  iwconfig "$d" 2>&1 | grep -iE 'ESSID|Frequency|Bit Rate|Power Management' | sed 's/^ *//' | tee -a "$OUT"

  c0=$(cat "/sys/class/net/$d/statistics/rx_crc_errors")
  p0=$(cat "/sys/class/net/$d/statistics/rx_packets")

  log "-- ping gateway x40 --"
  ping -c 40 -i 0.2 -q "$GW" 2>&1 | tail -2 | tee -a "$OUT"

  log "-- single-stream 20 MB --"
  s=$(curl -s -o /dev/null --max-time 60 -w '%{speed_download}' \
        "https://speed.cloudflare.com/__down?bytes=20000000&r=$RANDOM")
  awk -v s="$s" 'BEGIN { printf "  %.2f MB/s (%.1f Mbps)\n", s/1048576, s*8/1e6 }' | tee -a "$OUT"

  log "-- 4x5 MB parallel --"
  local tmps=() pids=() i
  for i in 1 2 3 4; do
    tmps+=("$(mktemp)")
    ( curl -s -o /dev/null --max-time 45 -w '%{speed_download}\n' \
        "https://speed.cloudflare.com/__down?bytes=5000000&r=$RANDOM$i"; echo ) >"${tmps[$((i - 1))]}" &
    pids+=($!)
  done
  wait "${pids[@]}" 2>/dev/null
  cat "${tmps[@]}" | awk 'NF { s += $1 } END { printf "  aggregate %.2f MB/s (%.1f Mbps)\n", s/1048576, s*8/1e6 }' | tee -a "$OUT"
  rm -f "${tmps[@]}"

  c1=$(cat "/sys/class/net/$d/statistics/rx_crc_errors")
  p1=$(cat "/sys/class/net/$d/statistics/rx_packets")
  awk -v c0="$c0" -v c1="$c1" -v p0="$p0" -v p1="$p1" \
    'BEGIN { dc = c1-c0; dp = p1-p0; printf "  rx_crc_errors +%d / +%d rx_packets = %.1f%% bad FCS\n", dc, dp, (dp > 0 ? 100*dc/dp : 0) }' | tee -a "$OUT"
}

# ----------------------------------------------------------------- Phase A
wait_net || { log "FATAL: no connectivity before the test; aborting"; exit 1; }
measure "A: wl (current)" "$DEV"

# ----------------------------------------------------------------- Phase B
log ""
log "== switch to brcmsmac =="
[[ -n $DEV ]] && nmcli device disconnect "$DEV" >/dev/null 2>&1
printf 'blacklist wl\n' >"$BL"
modprobe -r wl || { log "FAIL: cannot unload wl"; exit 1; }
modprobe brcmsmac || { log "FAIL: cannot load brcmsmac"; exit 1; }

nb=""
for i in $(seq 1 30); do
  nb=$(wifidev)
  [[ -n $nb ]] && break
  sleep 2
done
[[ -n $nb && -n $UUID ]] && nmcli connection up "$UUID" >/dev/null 2>&1
wait_net || true
log "brcmsmac: dev=${nb:-none} net=$(have_net && echo up || echo DOWN) after ~$((i * 2))s"
if [[ -n $nb ]]; then
  iwconfig "$nb" 2>&1 | grep -iE 'ESSID|Frequency' | sed 's/^/  /' | tee -a "$OUT"
fi
dmesg 2>/dev/null | tail -n 40 | grep -iE 'brcmsmac|bcma|firmware' | sed 's/^/  /' | tee -a "$OUT"

if [[ -n $nb ]] && have_net; then
  sleep 3
  measure "B: brcmsmac" "$nb"
else
  log "brcmsmac did not get online; nothing to compare, revert will restore wl"
fi

log ""
log "done - original driver restored"
