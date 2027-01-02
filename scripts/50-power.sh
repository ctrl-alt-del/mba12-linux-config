#!/usr/bin/env bash
# 50-power.sh - sleep state, lid-wake guard, CPU profiles, TLP, fan control
# and (conditionally) hibernate.
#
# Hibernate is only configured when swap is at least as large as RAM. On this
# install swap is ~1.9 GiB against ~7.8 GiB of RAM, so the kernel cannot write
# a full image; the script says so instead of creating a config that fails at
# runtime. docs/power.md has the LVM commands to grow the swap LV.

set -euo pipefail
# shellcheck source=../lib/common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"

step "50 | Power, thermals and sleep"

# --- sleep state -----------------------------------------------------------
mode="$(mem_sleep_mode)"
if [[ "$mode" == "deep" ]]; then
  ok "default sleep state is S3 (deep)"
elif [[ -n "$mode" && "$mode" != "unknown" ]]; then
  warn "default sleep state is '$mode'; requesting deep"
  set_grub_cmdline_param mem_sleep_default=deep
else
  warn "cannot read /sys/power/mem_sleep"
fi

# --- lid wake guard ---------------------------------------------------------
# On this Air LID0 and EC GPE activity wake the machine spuriously a few
# seconds after suspend even with the lid open (the same ACPI/EC activity that
# storms while reading the battery). Disable LID0 as a wake source and suppress
# ACPI EC wake events at boot; the lid switch still drives xfce4-power-manager's
# battery-suspend/AC-lock actions, and keyboard, trackpad or the power button
# wake the machine. Keep mba12-lid-guard installed as a fallback if LID0 wake
# is re-enabled manually. Logind carries the same lid policy as a fallback for
# when xfce4-power-manager is not running.
install_repo_file config/systemd/system/mba12-lid-wake.service \
  /etc/systemd/system/mba12-lid-wake.service 0644
install_repo_file config/systemd/system-sleep/mba12-lid-guard \
  /usr/lib/systemd/system-sleep/mba12-lid-guard 0755
install_repo_file config/logind.conf.d/10-mba12-lid.conf \
  /etc/systemd/logind.conf.d/10-mba12-lid.conf 0644
# Closing the lid on AC locks the screen instead of suspending, and xfpm only
# looks at the lid action when the lid moves. Removing the charger with the
# lid already shut therefore needs its own trigger, or the Air keeps running
# on battery with the panel off.
install_repo_file libexec/mba12-lid-ac /usr/local/libexec/mba12-lid-ac 0755
install_repo_file config/systemd/system/mba12-lid-ac.service \
  /etc/systemd/system/mba12-lid-ac.service 0644
install_repo_file config/udev/rules.d/99-mba12-lid-ac.rules \
  /etc/udev/rules.d/99-mba12-lid-ac.rules 0644
info "logind reads the lid fallback at start, so it applies at the next boot"

# --- TLP -------------------------------------------------------------------
if pkg_installed tlp; then
  if systemctl is-enabled --quiet power-profiles-daemon 2>/dev/null; then
    warn "power-profiles-daemon is enabled and conflicts with TLP; disabling it"
    as_root systemctl disable --now power-profiles-daemon
  fi
  install_repo_file config/tlp.d/10-mba12.conf /etc/tlp.d/10-mba12.conf 0644
  as_root systemctl enable tlp
  # Restart rather than "enable --now": TLP only reads its config at start,
  # and older revisions of this file set the CPU governor (see below).
  as_root systemctl restart tlp
  if ((!DRY_RUN)); then
    systemctl is-active --quiet tlp && ok "tlp active" || warn "tlp did not start"
  fi
else
  warn "tlp is not installed; run ./install.sh --apply --only packages first"
fi

# --- CPU power profiles -----------------------------------------------------
# TLP no longer sets the governor (config/tlp.d/10-mba12.conf); mba-power owns
# it so the desktop choice survives charger plug/unplug. The helper is the
# only command the NOPASSWD rule covers, and mba12-power.service re-applies
# the saved profile at boot and on every AC change.
install_repo_file libexec/mba12-power /usr/local/libexec/mba12-power 0755
install_repo_file config/systemd/system/mba12-power.service \
  /etc/systemd/system/mba12-power.service 0644
install_repo_file config/udev/rules.d/99-mba12-power.rules \
  /etc/udev/rules.d/99-mba12-power.rules 0644

if [[ -e /etc/mba12/power-profile ]]; then
  ok "power profile kept: $(tr -d '[:space:]' </etc/mba12/power-profile 2>/dev/null || printf 'auto')"
else
  install_content /etc/mba12/power-profile 0644 <<EOF
auto
EOF
fi

if [[ -d /etc/sudoers.d ]]; then
  install_content /etc/sudoers.d/mba12-power 0440 <<EOF
# Managed by mba12-linux-config: let $MBA_TARGET_USER switch the CPU profile
# without a password. The helper only accepts auto, performance and saver.
$MBA_TARGET_USER ALL=(root) NOPASSWD: /usr/local/libexec/mba12-power
EOF
  if ((!DRY_RUN)) && have visudo; then
    as_root visudo -cf /etc/sudoers.d/mba12-power >/dev/null ||
      warn "visudo rejected /etc/sudoers.d/mba12-power; profile switching will ask for a password"
  fi
fi

# Suspending from the XFCE menu goes through logind/polkit. The stock policy
# already allows an active local session, but right after unlocking the
# session can briefly look inactive and the menu pops a password dialog. While
# the lock screen is up, the lightdm greeter session makes logind check the
# suspend-multiple-sessions action, and xfce4-power-manager's own block
# inhibitor (for power/lid keys) can make it check suspend-ignore-inhibit.
# Match only the target user: logind and xfce4-power-manager may submit
# system-bus-name/unix-process subjects where subject.local is not reliable.
# Allow the desktop user to suspend and let xfce4-power-manager adjust the
# backlight without prompts; other users/actions keep normal authentication.
install_content /etc/polkit-1/rules.d/49-mba12-power.rules 0644 <<EOF
/* Managed by mba12-linux-config: allow the local desktop user to suspend
 * and adjust the backlight without polkit password prompts. */
polkit.addRule(function(action, subject) {
    if ((action.id == "org.freedesktop.login1.suspend" ||
         action.id == "org.freedesktop.login1.suspend-multiple-sessions" ||
         action.id == "org.freedesktop.login1.suspend-ignore-inhibit" ||
         action.id == "org.xfce.power.xfce4-pm-helper" ||
         action.id == "org.xfce.power.backlight-helper") &&
        subject.user == "$MBA_TARGET_USER") {
        return polkit.Result.YES;
    }
});
EOF

# --- thermald polling -------------------------------------------------------
# thermal_zone0 is BAT0 on this Air, and reading battery temperature triggers
# an EC GPE interrupt burst. Slow thermald polling down; kernel thermal trips
# and mbpfan remain active for safety.
if [[ -f /usr/lib/systemd/system/thermald.service ]]; then
  install_repo_file config/systemd/system/thermald.service.d/10-mba12.conf \
    /etc/systemd/system/thermald.service.d/10-mba12.conf 0644
fi

# --- unused services --------------------------------------------------------
# This MacBook Air has no WWAN/modem hardware; ModemManager only logs scan
# warnings and registers a sleep inhibitor. Mask it; unmask and enable it if
# a USB WWAN modem is ever attached.
if systemctl list-unit-files ModemManager.service >/dev/null 2>&1; then
  mm_state="$(systemctl is-enabled ModemManager.service 2>/dev/null || true)"
  if [[ "$mm_state" == "masked" ]] && ! systemctl is-active --quiet ModemManager.service; then
    ok "ModemManager already masked and stopped"
  elif ((DRY_RUN)); then
    plan "mask and stop ModemManager.service (no WWAN hardware)"
  else
    as_root systemctl disable --now ModemManager.service >/dev/null 2>&1 || true
    as_root systemctl mask ModemManager.service || warn "could not mask ModemManager.service"
  fi
fi

as_root systemctl daemon-reload
as_root systemctl enable mba12-lid-wake.service
as_root systemctl enable mba12-power.service
if ((!DRY_RUN)); then
  as_root systemctl start mba12-lid-wake.service || warn "mba12-lid-wake.service did not start"
  as_root systemctl restart mba12-power.service || warn "mba12-power.service did not start"
  as_root systemctl try-restart thermald || warn "thermald did not restart"
  as_root udevadm control --reload-rules || warn "could not reload udev rules"
  as_root udevadm trigger --subsystem-match=power_supply || true
fi

# --- critical battery -------------------------------------------------------
# Xfce Power Manager shuts down at 5 % (step 70); UPower is the backstop that
# also acts when the desktop is locked or the warning is missed. The stock
# CriticalPowerAction is HybridSleep, which cannot work here: the swap LV is
# smaller than RAM, so the hibernation image write fails and the machine dies
# during it. PowerOff is a clean shutdown and needs no swap.
install_repo_file config/UPower/UPower.conf /etc/UPower/UPower.conf 0644
if ((!DRY_RUN)); then
  as_root systemctl restart upower || warn "could not restart upower"
fi

# --- fan control -----------------------------------------------------------
if pkg_installed mbpfan; then
  install_repo_file config/mbpfan.conf /etc/mbpfan.conf 0644
  as_root systemctl enable --now mbpfan
  if ((!DRY_RUN)); then
    systemctl is-active --quiet mbpfan && ok "mbpfan active" || warn "mbpfan did not start"
  fi
else
  info "mbpfan not installed; applesmc default fan curve stays in charge"
fi

# --- sysctl ----------------------------------------------------------------
install_repo_file config/sysctl.d/99-mba12.conf /etc/sysctl.d/99-mba12.conf 0644
as_root sysctl --system

# --- zram and OOM guard ----------------------------------------------------
# The disk swap is too small for hibernate but still useful for cold pages;
# zram absorbs short spikes, earlyoom avoids a desktop-wide OOM freeze.
if pkg_installed zram-tools; then
  install_repo_file config/default/zramswap /etc/default/zramswap 0644
  as_root systemctl enable zramswap
  if ((!DRY_RUN)); then
    as_root systemctl restart zramswap || warn "could not restart zramswap"
    if systemctl is-active --quiet zramswap; then
      ok "zramswap active"
    else
      warn "zramswap did not start"
    fi
  fi
else
  info "zram-tools not installed; skipping zram"
fi

if pkg_installed earlyoom; then
  install_repo_file config/default/earlyoom /etc/default/earlyoom 0644
  as_root systemctl enable earlyoom
  if ((!DRY_RUN)); then
    as_root systemctl restart earlyoom || warn "could not restart earlyoom"
    if systemctl is-active --quiet earlyoom; then
      ok "earlyoom active"
    else
      warn "earlyoom did not start"
    fi
  fi
else
  info "earlyoom not installed; skipping OOM guard"
fi

# --- hibernation -----------------------------------------------------------
ram="$(mem_total_mb)"
swap="$(swap_total_mb)"
dev="$(swap_device || true)"

if [[ -z "$dev" ]]; then
  warn "no active swap; hibernate unavailable"
elif ((swap < ram)); then
  warn "swap ${swap} MiB < RAM ${ram} MiB: hibernate cannot work, skipping resume setup"
  cat <<EOF
  To enable hibernate later, grow the swap LV and re-run this step:

      sudo lvresize -L 9G /dev/vgmint/swap_1      # adjust to >= RAM
      sudo mkswap /dev/vgmint/swap_1
      sudo swapon --all
      sudo ./install.sh --apply --only power

  Also enable a hibernate button/action in XFCE Power Manager afterwards.
EOF
else
  uuid="$(lsblk -no UUID "$dev" 2>/dev/null || true)"
  if [[ -z "$uuid" ]]; then
    uuid="$(sudo -n blkid -s UUID -o value "$dev" 2>/dev/null || true)"
  fi
  if [[ -z "$uuid" ]]; then
    warn "cannot determine UUID of swap device $dev; skipping resume setup"
  else
    install_content /etc/initramfs-tools/conf.d/resume 0644 <<EOF
# Managed by mba12-linux-config.
# Swap lives on LVM on top of the LUKS container; the initramfs unlocks
# cryptroot first, so UUID-based resume works.
RESUME=UUID=$uuid
EOF
    if have lsinitramfs && ! lsinitramfs "/boot/initrd.img-$(uname -r)" 2>/dev/null | grep cryptsetup >/dev/null; then
      warn "initramfs does not contain cryptsetup; check /etc/crypttab before hibernating"
    fi
    as_root update-initramfs -u -k all
    info "test with: systemctl hibernate  (save work first; swap must unlock cleanly)"
  fi
fi

# --- housekeeping ----------------------------------------------------------
if systemctl list-unit-files fstrim.timer >/dev/null 2>&1; then
  as_root systemctl enable --now fstrim.timer
fi
