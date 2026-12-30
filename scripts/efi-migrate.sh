#!/usr/bin/env bash
# efi-migrate.sh - move this MacBook Air from legacy BIOS/CSM boot to EFI,
# keeping the existing BIOS GRUB as the fallback.
#
#   sudo bash scripts/efi-migrate.sh                     # print the plan
#   sudo bash scripts/efi-migrate.sh --apply             # do it
#   sudo bash scripts/efi-migrate.sh --rollback          # print the undo plan
#   sudo bash scripts/efi-migrate.sh --rollback --apply  # undo it
#
# The 10-15 s blank white screen before the LUKS prompt is the Apple
# firmware's legacy CSM path: GRUB is silent (GRUB_TIMEOUT=0,
# GRUB_TIMEOUT_STYLE=hidden, no recordfail) and this machine is native EFI.
# Reaching the same kernel through an EFI GRUB skips the CSM. See docs/boot.md.
#
# apply changes:
#   * installs grub-efi-amd64-bin (modules only; no shim - no Secure Boot here)
#   * writes EFI/mint/{grubx64.efi,grub.cfg} and EFI/BOOT/BOOTX64.EFI to the
#     unused macOS ESP on /dev/sda2; the second path is what the Apple
#     startup manager lists as "EFI Boot"
#   * adds one /etc/fstab line mounting that ESP at /boot/efi (nofail)
#
# It never touches sda1, the MBR, grub-pc, /boot or the kernel command line,
# so the BIOS entry keeps working and holding Option at power-on still shows
# it. The dry run mounts the ESP read-only and unmounts it again.

set -euo pipefail

ESP_DEV="${ESP_DEV:-/dev/sda2}"
ESP_MNT="${ESP_MNT:-/boot/efi}"
BOOTLOADER_ID="${BOOTLOADER_ID:-mint}"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR="/var/backups/mba12-linux-config/$STAMP"

DRY_RUN=1
ROLLBACK=0
MOUNTED_BY_US=0

if [[ -t 1 ]]; then
  C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YLW=$'\033[33m'
  C_BLU=$'\033[34m'; C_DIM=$'\033[2m';  C_RST=$'\033[0m'
else
  C_RED=''; C_GRN=''; C_YLW=''; C_BLU=''; C_DIM=''; C_RST=''
fi

info() { printf '%s[i]%s %s\n' "$C_BLU" "$C_RST" "$*"; }
ok()   { printf '%s[ok]%s %s\n' "$C_GRN" "$C_RST" "$*"; }
warn() { printf '%s[!]%s %s\n' "$C_YLW" "$C_RST" "$*" >&2; }
die()  { printf '%s[x]%s %s\n' "$C_RED" "$C_RST" "$*" >&2; exit 1; }
step() { printf '\n%s==> %s%s\n' "$C_BLU" "$*" "$C_RST"; }
plan() { printf '  %s[plan] %s%s\n' "$C_DIM" "$*" "$C_RST"; }

usage() {
  cat <<'EOF'
Usage: sudo bash scripts/efi-migrate.sh [--apply] [--rollback] [--help]

  (no option)         show the plan for installing the EFI loader
  --apply             install it (the default without --apply is a dry run)
  --rollback          show the plan for removing it again
  --rollback --apply  remove the EFI files and the /etc/fstab line

Environment overrides:
  ESP_DEV=/dev/sda2   the EFI System Partition to use
  ESP_MNT=/boot/efi   where to mount it
  BOOTLOADER_ID=mint  directory name under EFI/

Read docs/boot.md first. After --apply: reboot, hold Option at the chime,
pick "EFI Boot" and hold Ctrl while selecting it to make it the default.
EOF
}

have() { command -v -- "$1" >/dev/null 2>&1; }

do_cmd() {
  if (( DRY_RUN )); then
    plan "$*"
  else
    printf '  %s$ %s%s\n' "$C_DIM" "$*" "$C_RST"
    "$@"
  fi
}

pkg_installed() {
  dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep 'install ok installed' >/dev/null
}

fstab_has_mount() {
  awk -v m="$1" '$1 !~ /^#/ && $2 == m { found = 1 } END { exit !found }' /etc/fstab
}

backup_file() {
  local src="$1" dest
  [[ -e "$src" ]] || return 0
  if (( DRY_RUN )); then
    plan "back up $src"
    return 0
  fi
  dest="$BACKUP_DIR$src"
  mkdir -p -- "$(dirname -- "$dest")"
  cp -a -- "$src" "$dest"
  info "backup: $src -> $dest"
}

cleanup() {
  if (( MOUNTED_BY_US )) && mountpoint -q -- "$ESP_MNT"; then
    umount -- "$ESP_MNT" || warn "could not unmount $ESP_MNT"
  fi
}
trap cleanup EXIT

ensure_mount() {
  local src
  if mountpoint -q -- "$ESP_MNT"; then
    src="$(findmnt -n -o SOURCE --target "$ESP_MNT")"
    [[ "$src" == "$ESP_DEV" ]] || die "$ESP_MNT is mounted from $src, not $ESP_DEV"
    ok "$ESP_MNT is already mounted"
    return 0
  fi
  [[ -d "$ESP_MNT" ]] || mkdir -p -- "$ESP_MNT"
  if (( DRY_RUN )); then
    mount -o ro -t vfat "$ESP_DEV" "$ESP_MNT"
    ok "mounted $ESP_DEV at $ESP_MNT (read-only, dry run)"
  else
    mount -t vfat "$ESP_DEV" "$ESP_MNT"
    ok "mounted $ESP_DEV at $ESP_MNT"
  fi
  MOUNTED_BY_US=1
}

write_stub() {
  local dest="$1" uuid rel
  uuid="$(grub-probe --target=fs_uuid /boot/grub)" ||
    die "grub-probe could not read the UUID of /boot"
  rel="$(grub-mkrelpath /boot/grub)"
  {
    printf 'search.fs_uuid %s root \n' "$uuid"
    printf "set prefix=(\$root)'%s'\n" "$rel"
    # shellcheck disable=SC2016 # GRUB variable, not a shell one
    printf 'configfile %s\n' '$prefix/grub.cfg'
  } > "$dest"
  ok "wrote $dest (boot UUID $uuid, GRUB prefix $rel)"
}

add_fstab_entry() {
  local uuid="$1" tmp
  if fstab_has_mount "$ESP_MNT"; then
    ok "/etc/fstab already mounts $ESP_MNT"
    return 0
  fi
  if (( DRY_RUN )); then
    plan "append to /etc/fstab: UUID=$uuid $ESP_MNT vfat umask=0077,nofail 0 1"
    return 0
  fi
  tmp="$(mktemp)"
  cat /etc/fstab > "$tmp"
  if [[ -s "$tmp" ]] && [[ -n "$(tail -c 1 "$tmp")" ]]; then
    printf '\n' >> "$tmp"
  fi
  printf 'UUID=%s %s vfat umask=0077,nofail 0 1\n' "$uuid" "$ESP_MNT" >> "$tmp"
  backup_file /etc/fstab
  cat "$tmp" > /etc/fstab
  rm -f -- "$tmp"
  ok "added $ESP_MNT to /etc/fstab"
}

remove_fstab_entry() {
  local tmp
  if ! fstab_has_mount "$ESP_MNT"; then
    ok "/etc/fstab has no $ESP_MNT line"
    return 0
  fi
  if (( DRY_RUN )); then
    plan "remove the $ESP_MNT line from /etc/fstab"
    return 0
  fi
  tmp="$(mktemp)"
  awk -v m="$ESP_MNT" '!($1 !~ /^#/ && $2 == m)' /etc/fstab > "$tmp"
  backup_file /etc/fstab
  cat "$tmp" > /etc/fstab
  rm -f -- "$tmp"
  ok "removed the $ESP_MNT line from /etc/fstab"
}

print_reboot_steps() {
  cat <<'EOF'

Next:
  1. sudo reboot
  2. At the chime, hold Option (Alt) until the startup manager appears.
  3. Pick "EFI Boot" and hold Ctrl while selecting it; Ctrl stores it as the
     default startup disk (the icon then shows a circular arrow). Without
     Ctrl the Mac boots it once and keeps the old default.
  4. After Linux is up, confirm with:
       [ -d /sys/firmware/efi ] && echo "booted via EFI"
       systemd-analyze
       cat /proc/cmdline

  If "EFI Boot" does not appear or does not boot: power off, hold Option,
  select the legacy entry, and run:
     sudo bash scripts/efi-migrate.sh --rollback --apply
EOF
}

print_rollback_steps() {
  cat <<'EOF'

Rollback removes the EFI loader files and the /etc/fstab line. The BIOS GRUB
in sda1 was never touched, so the legacy entry still boots.

If the firmware still defaults to the now-removed EFI loader: reboot, hold
Option, pick the legacy entry, and hold Ctrl while selecting it to make it the
default again. The grub-efi-amd64-bin package can stay installed; without the
ESP files it is inert.
EOF
}

# --- argument parsing (before the root check, so --help works anywhere) ------

while (( $# )); do
  case "$1" in
    --apply)    DRY_RUN=0 ;;
    --dry-run)  DRY_RUN=1 ;;
    --rollback) ROLLBACK=1 ;;
    --help|-h)  usage; exit 0 ;;
    *)          die "unknown argument: $1 (try --help)" ;;
  esac
  shift
done

[[ $EUID -eq 0 ]] || die "run as root: sudo bash $0 [--apply|--rollback]"

# --- preflight ---------------------------------------------------------------

step "preflight"
model="$(cat /sys/class/dmi/id/product_name 2>/dev/null || echo unknown)"
if [[ "$model" != "MacBookAir5,2" ]]; then
  [[ "${MBA_FORCE:-0}" == "1" ]] ||
    die "expected MacBookAir5,2, found '$model' (set MBA_FORCE=1 to override)"
  warn "unexpected model '$model' (MBA_FORCE=1)"
fi
ok "model: $model"

if [[ -d /sys/firmware/efi ]] && (( ! ROLLBACK )); then
  ok "already booted via EFI; nothing to migrate (use --rollback --apply to undo)"
  exit 0
fi
if [[ -d /sys/firmware/efi ]]; then
  info "currently booted via EFI; rollback will remove the EFI loader"
else
  info "currently booted via legacy BIOS/CSM"
fi

for tool in lsblk blkid findmnt mountpoint mount umount dpkg-query apt-get \
            grub-install grub-probe grub-mkrelpath cmp install; do
  have "$tool" || die "missing tool: $tool"
done

[[ -e /boot/grub/grub.cfg ]] || die "/boot/grub/grub.cfg not found (is /boot mounted?)"
mountpoint -q -- /boot || warn "/boot is not a separate mountpoint; assuming it is on /"

[[ -b "$ESP_DEV" ]] || die "$ESP_DEV is not a block device (override with ESP_DEV=...)"
esp_fstype="$(lsblk -dno FSTYPE "$ESP_DEV" | tr -d ' \n')"
case "$esp_fstype" in
  vfat|fat|fat32) ;;
  *) die "$ESP_DEV is '$esp_fstype', not FAT; refusing to use it as an ESP" ;;
esac
esp_parttype="$(lsblk -dno PARTTYPE "$ESP_DEV" | tr -d ' \n')"
if [[ "${esp_parttype,,}" != "c12a7328-f81f-11d2-ba4b-00a0c93ec93b" ]]; then
  die "$ESP_DEV is not an EFI System Partition (PARTTYPE='$esp_parttype')"
fi
ok "ESP: $ESP_DEV (vfat, $esp_parttype)"

ensure_mount

step "inspect $ESP_MNT"
df -h --output=source,size,used,avail,pcent "$ESP_MNT" | sed 's/^/  /'
avail_kb="$(df --output=avail -k "$ESP_MNT" | tail -n1 | tr -d ' ')"
(( avail_kb >= 32768 )) || die "only ${avail_kb} KiB free on the ESP; need >= 32768 KiB"
if [[ -d "$ESP_MNT/EFI" ]]; then
  find "$ESP_MNT/EFI" -maxdepth 2 -mindepth 1 -printf '  %y %p\n' | sort | sed -n '1,30p'
else
  info "no EFI/ directory yet"
fi

# --- rollback ----------------------------------------------------------------

if (( ROLLBACK )); then
  step "rollback: remove the EFI loader"
  fallback="$ESP_MNT/EFI/BOOT/BOOTX64.EFI"
  efi_dir="$ESP_MNT/EFI/$BOOTLOADER_ID"
  if [[ -f "$fallback" ]]; then
    do_cmd rm -f -- "$fallback"
  else
    info "already gone: $fallback"
  fi
  if [[ -d "$ESP_MNT/EFI/BOOT" ]]; then
    do_cmd rmdir -- "$ESP_MNT/EFI/BOOT" 2>/dev/null || info "EFI/BOOT not empty, kept"
  fi
  if [[ -d "$efi_dir" ]]; then
    do_cmd rm -rf -- "$efi_dir"
  else
    info "already gone: $efi_dir"
  fi

  step "rollback: /etc/fstab"
  remove_fstab_entry

  if (( DRY_RUN )); then
    printf '\n(dry run - nothing was changed)\n'
  else
    ok "rollback complete (backups: $BACKUP_DIR)"
  fi
  print_rollback_steps
  exit 0
fi

# --- apply -------------------------------------------------------------------

step "package: grub-efi-amd64-bin"
if pkg_installed grub-efi-amd64-bin; then
  ok "grub-efi-amd64-bin already installed"
else
  do_cmd apt-get install -y --no-install-recommends grub-efi-amd64-bin
fi
if (( ! DRY_RUN )); then
  [[ -d /usr/lib/grub/x86_64-efi ]] ||
    die "x86_64-efi modules missing after install (/usr/lib/grub/x86_64-efi)"
  ok "x86_64-efi GRUB modules present"
fi

step "EFI loader on the ESP"
do_cmd grub-install --target=x86_64-efi --efi-directory="$ESP_MNT" \
  --bootloader-id="$BOOTLOADER_ID" --no-nvram --no-extra-removable --recheck

efi_dir="$ESP_MNT/EFI/$BOOTLOADER_ID"
if (( DRY_RUN )); then
  plan "verify $efi_dir/grubx64.efi"
else
  [[ -f "$efi_dir/grubx64.efi" ]] ||
    die "grub-install did not create $efi_dir/grubx64.efi"
  ok "installed $efi_dir/grubx64.efi"
  if [[ ! -s "$efi_dir/grub.cfg" ]]; then
    info "grub-install left no stub; writing one that loads /boot/grub/grub.cfg"
    write_stub "$efi_dir/grub.cfg"
  fi
  info "stub $efi_dir/grub.cfg:"
  sed 's/^/    /' "$efi_dir/grub.cfg"
fi

step "Apple startup-manager entry"
fallback="$ESP_MNT/EFI/BOOT/BOOTX64.EFI"
if (( DRY_RUN )); then
  plan "install -D -m 0644 $efi_dir/grubx64.efi $fallback"
else
  if [[ -f "$fallback" ]] && ! cmp -s -- "$efi_dir/grubx64.efi" "$fallback"; then
    mkdir -p -- "$BACKUP_DIR/esp/EFI/BOOT"
    cp -a -- "$fallback" "$BACKUP_DIR/esp/EFI/BOOT/BOOTX64.EFI"
    warn "existing $fallback differs; backed up to $BACKUP_DIR/esp/EFI/BOOT/"
  fi
  install -D -m 0644 -- "$efi_dir/grubx64.efi" "$fallback"
  ok "installed $fallback (listed as \"EFI Boot\" by the Apple picker)"
fi

step "/etc/fstab"
esp_uuid="$(blkid -s UUID -o value "$ESP_DEV" 2>/dev/null || true)"
[[ -n "$esp_uuid" ]] || die "cannot read the UUID of $ESP_DEV"
add_fstab_entry "$esp_uuid"

if (( DRY_RUN )); then
  printf '\n(dry run - nothing was changed; re-run with --apply)\n'
else
  ok "EFI loader installed (backups: $BACKUP_DIR)"
fi
print_reboot_steps
