#!/usr/bin/env bash
# tests/run.sh - offline checks for the repo. Nothing here modifies the
# system: the installer is exercised in dry-run mode with a throw-away HOME
# and a sudo shim that fails loudly if dry run ever tries to escalate.

set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
hw=""
pw=""

section() { printf '\n== %s ==\n' "$*"; }
bad()     { printf '  FAIL: %s\n' "$*"; fail=1; }

# ---------------------------------------------------------------------------
section "shell syntax"
while IFS= read -r file; do
  first="$(head -n1 -- "$file" 2>/dev/null || true)"
  case "$first" in
    '#!/usr/bin/env bash'|'#!/bin/bash')
      bash -n -- "$file" || bad "bash -n $file"
      ;;
    '#!/bin/sh'|'#!/bin/dash')
      sh -n -- "$file" || bad "sh -n $file"
      ;;
  esac
done < <(find "$ROOT" -type f -not -path '*/.git/*' -not -path '*/.research/*' -not -path '*/__pycache__/*' | sort)

# ---------------------------------------------------------------------------
section "shellcheck"
if command -v shellcheck >/dev/null 2>&1; then
  mapfile -t scripts < <(
    find "$ROOT/scripts" "$ROOT/lib" "$ROOT/bin" "$ROOT/libexec" -type f | sort |
      while IFS= read -r file; do
        case "$(head -n1 -- "$file" 2>/dev/null || true)" in
          '#!/usr/bin/env bash'|'#!/bin/bash'|'#!/bin/sh'|'#!/bin/dash')
            printf '%s\n' "$file"
            ;;
        esac
      done
  )
  scripts+=("$ROOT/install.sh")
  if ! shellcheck -x -S error "${scripts[@]}"; then
    bad "shellcheck reported errors"
  fi
  shellcheck -x -S warning "${scripts[@]}" || true
else
  printf '  shellcheck not installed, skipping (apt install shellcheck)\n'
fi

# ---------------------------------------------------------------------------
section "python helpers"
if ! python3 -c 'import sys; p = sys.argv[1]; compile(open(p, encoding="utf-8").read(), p, "exec")' "$ROOT/bin/mba-osd"; then
  bad "bin/mba-osd does not compile"
fi
if ! python3 -c 'import sys; p = sys.argv[1]; compile(open(p, encoding="utf-8").read(), p, "exec")' "$ROOT/bin/mba-rofi-keys"; then
  bad "bin/mba-rofi-keys does not compile"
fi
if ! NO_AT_BRIDGE=1 "$ROOT/bin/mba-osd" --help >/dev/null 2>&1; then
  bad "bin/mba-osd --help failed"
fi
if ! "$ROOT/bin/mba-volume" --help >/dev/null; then
  bad "bin/mba-volume --help failed"
fi
if ! "$ROOT/bin/mba-rofi" --help | grep -q 'all'; then
  bad "bin/mba-rofi --help does not mention the combined search mode"
fi
if ! "$ROOT/bin/mba-display-wake" --help >/dev/null; then
  bad "bin/mba-display-wake --help failed"
fi

section "rofi theme"
if command -v rofi >/dev/null; then
  if ! rofi -no-config -theme "$ROOT/dotfiles/.config/rofi/macos.rasi" -dump-theme >/dev/null 2>&1; then
    bad "rofi theme does not parse"
  fi
else
  printf '  rofi not installed, skipping theme check\n'
fi

# ---------------------------------------------------------------------------
section "brightness/backlight helpers"
hw="$(mktemp -d)"
mkdir -p "$hw/bright" "$hw/kbd"
printf '1600\n' >"$hw/bright/max_brightness"
printf '800\n' >"$hw/bright/brightness"
printf '160\n' >"$hw/kbd/max_brightness"
printf '80\n' >"$hw/kbd/brightness"

if ! "$ROOT/bin/mba-bright" --help >/dev/null; then
  bad "mba-bright --help failed"
fi
if ! MBA_KBD_LED_DIR="$hw/kbd" "$ROOT/bin/kbd-backlight" --help >/dev/null; then
  bad "kbd-backlight --help failed"
fi

bright() { MBA_BACKLIGHT_DIR="$hw/bright" "$ROOT/bin/mba-bright" "$@"; }
keyboard() { MBA_KBD_LED_DIR="$hw/kbd" "$ROOT/bin/kbd-backlight" "$@"; }

[[ "$(bright blocks)" == "8/16" ]] || bad "mba-bright blocks: expected 8/16"
[[ "$(bright step up --no-osd)" == "900" ]] || bad "mba-bright step up: expected 900"
[[ "$(bright step down --no-osd)" == "800" ]] || bad "mba-bright step down: expected 800"
printf '0\n' >"$hw/bright/brightness"
[[ "$(bright step down --no-osd)" == "0" ]] || bad "mba-bright step down at 0: expected 0"
[[ "$(bright step up --no-osd)" == "100" ]] || bad "mba-bright step up at 0: expected 100"
[[ "$(bright set 0 --no-osd)" == "0" ]] || bad "mba-bright set 0: expected 0"

[[ "$(keyboard blocks)" == "8/16" ]] || bad "kbd-backlight blocks: expected 8/16"
[[ "$(keyboard step up --no-osd)" == "90" ]] || bad "kbd-backlight step up: expected 90"
[[ "$(keyboard step down --no-osd)" == "80" ]] || bad "kbd-backlight step down: expected 80"
[[ "$(keyboard off --no-osd)" == "0" ]] || bad "kbd-backlight off: expected 0"
[[ "$(keyboard step down --no-osd)" == "0" ]] || bad "kbd-backlight step down at 0: expected 0"
[[ "$(keyboard step up --no-osd)" == "10" ]] || bad "kbd-backlight step up at 0: expected 10"
[[ "$(keyboard on --no-osd)" == "160" ]] || bad "kbd-backlight on: expected 160"

# ---------------------------------------------------------------------------
section "power profiles and battery"
pw="$(mktemp -d)"
mkdir -p "$pw/cpufreq/policy0" "$pw/ps/BAT0" "$pw/ps/ADP1"
printf 'performance\n' >"$pw/profile"
printf 'performance\n' >"$pw/cpufreq/policy0/scaling_governor"
printf '2800000\n' >"$pw/cpufreq/policy0/scaling_max_freq"
printf '2800000\n' >"$pw/cpufreq/policy0/cpuinfo_max_freq"
printf '0\n' >"$pw/no_turbo"
printf 'Battery\n' >"$pw/ps/BAT0/type"
printf '85\n' >"$pw/ps/BAT0/capacity"
printf 'Charging\n' >"$pw/ps/BAT0/status"
printf '6000000\n' >"$pw/ps/BAT0/charge_full"
printf '7000000\n' >"$pw/ps/BAT0/charge_full_design"
printf '0\n' >"$pw/ps/BAT0/cycle_count"
printf '275\n' >"$pw/ps/BAT0/temp"
printf '12000000\n' >"$pw/ps/BAT0/voltage_now"
printf '920000\n' >"$pw/ps/BAT0/current_now"
printf 'Mains\n' >"$pw/ps/ADP1/type"
printf '1\n' >"$pw/ps/ADP1/online"

if ! "$ROOT/bin/mba-power" --help >/dev/null; then
  bad "mba-power --help failed"
fi
if ! "$ROOT/bin/mba-battery" --help >/dev/null; then
  bad "mba-battery --help failed"
fi

power_env=(MBA12_POWER_STATE="$pw/profile" MBA12_POWER_CPUFREQ="$pw/cpufreq" MBA12_POWER_NO_TURBO="$pw/no_turbo")
if ! env "${power_env[@]}" "$ROOT/bin/mba-power" status >"$pw/power-status" 2>&1; then
  bad "mba-power status failed"
fi
grep -q '^profile:  performance' "$pw/power-status" || bad "mba-power status did not report the stored profile"
if ! env "${power_env[@]}" "$ROOT/libexec/mba12-power" show >"$pw/helper-show" 2>&1; then
  bad "mba12-power show failed"
fi
grep -q '^profile:  performance' "$pw/helper-show" || bad "mba12-power show did not report the stored profile"

if ! MBA12_POWER_SUPPLY="$pw/ps" "$ROOT/bin/mba-battery" status >"$pw/battery-status" 2>&1; then
  bad "mba-battery status failed"
fi
grep -q '^health    85.7 %' "$pw/battery-status" || bad "mba-battery status: expected 85.7 % health"
grep -q '^advice    unplug' "$pw/battery-status" || bad "mba-battery status: expected unplug advice at 85 % on AC"
if ! MBA12_POWER_SUPPLY="$pw/ps" "$ROOT/bin/mba-battery" care --once >"$pw/care.log" 2>&1; then
  bad "mba-battery care --once failed"
fi
grep -q 'Unplug the charger' "$pw/care.log" || bad "mba-battery care --once did not warn at 85 % on AC"
printf '50\n' >"$pw/ps/BAT0/capacity"
if ! MBA12_POWER_SUPPLY="$pw/ps" "$ROOT/bin/mba-battery" care --once >"$pw/care-quiet.log" 2>&1; then
  bad "mba-battery care --once failed below the threshold"
fi
if [[ -s "$pw/care-quiet.log" ]]; then
  cat "$pw/care-quiet.log"
  bad "mba-battery care --once should stay quiet at 50 %"
fi

# ---------------------------------------------------------------------------
section "AC unplug with the lid closed"
mkdir -p "$pw/lidac/ps/ADP1"
printf 'Mains\n' >"$pw/lidac/ps/ADP1/type"
printf '0\n' >"$pw/lidac/ps/ADP1/online"
printf 'state:      closed\n' >"$pw/lidac/state"
printf '100.00 200.00\n' >"$pw/lidac/uptime"
cat >"$pw/lidac/systemctl" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$pw/lidac/calls"
EOF
chmod +x "$pw/lidac/systemctl"

lidac() {
  env MBA12_LID_STATE="$pw/lidac/state" \
    MBA12_POWER_SUPPLY="$pw/lidac/ps" \
    MBA12_UPTIME="$pw/lidac/uptime" \
    MBA12_SYSTEMCTL="$pw/lidac/systemctl" \
    "$ROOT/libexec/mba12-lid-ac"
}

rm -f "$pw/lidac/calls"
if ! lidac; then
  bad "mba12-lid-ac failed"
fi
grep -q 'suspend' "$pw/lidac/calls" 2>/dev/null || bad "mba12-lid-ac did not suspend with the lid closed and AC offline"

rm -f "$pw/lidac/calls"
printf 'state:      open\n' >"$pw/lidac/state"
if ! lidac; then
  bad "mba12-lid-ac failed with the lid open"
fi
if [[ -e "$pw/lidac/calls" ]]; then
  bad "mba12-lid-ac suspended with the lid open"
fi

printf 'state:      closed\n' >"$pw/lidac/state"
printf '1\n' >"$pw/lidac/ps/ADP1/online"
rm -f "$pw/lidac/calls"
if ! lidac; then
  bad "mba12-lid-ac failed with AC online"
fi
if [[ -e "$pw/lidac/calls" ]]; then
  bad "mba12-lid-ac suspended while a mains supply was online"
fi

printf '0\n' >"$pw/lidac/ps/ADP1/online"
printf '5.00 10.00\n' >"$pw/lidac/uptime"
rm -f "$pw/lidac/calls"
if ! lidac; then
  bad "mba12-lid-ac failed during early boot"
fi
if [[ -e "$pw/lidac/calls" ]]; then
  bad "mba12-lid-ac suspended during early boot"
fi

# ---------------------------------------------------------------------------
section "display wake helper"
wt="$(mktemp -d)"
mkdir -p "$wt/bin" "$wt/run"
for cmd in xset xrandr xrefresh logger; do
  printf '#!/bin/sh\necho "%s $*" >>"%s/calls"\n' "$cmd" "$wt" >"$wt/bin/$cmd"
  chmod +x "$wt/bin/$cmd"
done
if ! PATH="$wt/bin:$PATH" XDG_RUNTIME_DIR="$wt/run" "$ROOT/bin/mba-display-wake" --wake; then
  bad "mba-display-wake --wake failed"
fi
grep -q '^xset dpms force on' "$wt/calls" || bad "mba-display-wake did not force DPMS on"
grep -q '^xrandr --auto' "$wt/calls" || bad "mba-display-wake did not re-apply xrandr"
rm -f "$wt/calls"
cat >"$wt/bin/dbus-monitor" <<'EOF'
#!/bin/sh
echo "signal time=1 sender=:1.1 path=/org/freedesktop/ScreenSaver; interface=org.freedesktop.ScreenSaver; member=ActiveChanged"
echo "   boolean false"
sleep 0.2
EOF
chmod +x "$wt/bin/dbus-monitor"
cat >"$wt/bin/gdbus" <<'EOF'
#!/bin/sh
sleep 0.1
EOF
chmod +x "$wt/bin/gdbus"
if ! PATH="$wt/bin:$PATH" XDG_RUNTIME_DIR="$wt/run" MBA_WAKE_DELAY=0 "$ROOT/bin/mba-display-wake"; then
  bad "mba-display-wake watcher failed"
fi
grep -q '^xrandr --auto' "$wt/calls" || bad "mba-display-wake watcher did not wake on unlock"
rm -rf -- "$wt"

# ---------------------------------------------------------------------------
section "screenshot helper"
if ! "$ROOT/bin/mba-screenshot" --help >/dev/null; then
  bad "mba-screenshot --help failed"
fi
if ! "$ROOT/bin/mba-window" --help >/dev/null; then
  bad "mba-window --help failed"
fi
if ! "$ROOT/bin/mba-copy-path" --help >/dev/null; then
  bad "mba-copy-path --help failed"
fi
if ! grep -q 'fdfind' "$ROOT/dotfiles/.bash_aliases" || ! grep -q 'batcat' "$ROOT/dotfiles/.bash_aliases"; then
  bad "fd/bat aliases missing from .bash_aliases"
fi
if ! grep -q 'zoxide init bash' "$ROOT/dotfiles/.bashrc"; then
  bad "zoxide shell integration missing from .bashrc"
fi
sc="$(mktemp -d)"
mkdir -p "$sc/bin" "$sc/shots"
cat >"$sc/bin/xfce4-screenshooter" <<'EOF'
#!/bin/sh
flag="$1"; shift
[ "${1:-}" = "-s" ] && shift
file="$1"
printf 'PNG' >"$file"
printf '%s %s\n' "$flag" "$file" >>"$SC_LOG"
EOF
cat >"$sc/bin/xclip" <<'EOF'
#!/bin/sh
printf 'xclip %s\n' "$*" >>"$SC_LOG"
EOF
cat >"$sc/bin/notify-send" <<'EOF'
#!/bin/sh
printf 'notify %s\n' "$*" >>"$SC_LOG"
EOF
cat >"$sc/cancel-screenshooter" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$sc/bin/xfce4-screenshooter" "$sc/bin/xclip" "$sc/bin/notify-send" "$sc/cancel-screenshooter"
scrun() {
  PATH="$sc/bin:$PATH" DISPLAY=:0 SC_LOG="$sc/log" \
    MBA_SCREENSHOT_DIR="$sc/shots" "$ROOT/bin/mba-screenshot" "$@"
}
rm -f "$sc/log"
if ! out="$(scrun full)"; then
  bad "mba-screenshot full failed"
fi
[[ -s "$out" ]] || bad "mba-screenshot full did not create a file"
[[ "$(basename -- "$out")" == Screenshot-*.png ]] || bad "mba-screenshot full used an unexpected filename"
grep -q "^-f $sc/shots/Screenshot-" "$sc/log" || bad "mba-screenshot full did not call xfce4-screenshooter -f"
grep -q "xclip -selection clipboard -t image/png -i $out" "$sc/log" || bad "mba-screenshot did not copy the image to the clipboard"
grep -q "^notify .*Screenshot saved" "$sc/log" || bad "mba-screenshot did not send a notification"
rm -f "$sc/log"
if ! out="$(scrun region)"; then
  bad "mba-screenshot region failed"
fi
grep -q "^-r $sc/shots/Screenshot-" "$sc/log" || bad "mba-screenshot region did not call xfce4-screenshooter -r"
rm -f "$sc/log"
if ! MBA_SCREENSHOT_BIN="$sc/cancel-screenshooter" DISPLAY=:0 SC_LOG="$sc/log" \
  MBA_SCREENSHOT_DIR="$sc/shots" "$ROOT/bin/mba-screenshot" region >/dev/null; then
  bad "mba-screenshot cancel should succeed quietly"
fi
if [[ -s "$sc/log" ]]; then
  bad "mba-screenshot cancel should not copy or notify"
fi
rm -rf -- "$sc"

# ---------------------------------------------------------------------------
section "similar file helper"
if ! "$ROOT/bin/mba-similar" --help >/dev/null; then
  bad "mba-similar --help failed"
fi
sim="$(mktemp -d)"
mkdir -p "$sim/data/sub"
printf 'alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu\n' >"$sim/data/a.txt"
printf 'alpha beta gamma delta epsilon zeta eta theta iota kappa lambda nu\n' >"$sim/data/b.txt"
printf 'completely unrelated words apple orange banana cherry melon grape pear\n' >"$sim/data/c.txt"
cp "$sim/data/a.txt" "$sim/data/dup.txt"
if ! "$ROOT/bin/mba-similar" --json --min-score 0 "$sim/data/a.txt" >"$sim/text.json"; then
  bad "mba-similar text query failed"
fi
if ! python3 - "$sim/text.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
by_name = {r["path"].rsplit("/", 1)[-1]: r for r in data["results"]}
assert "a.txt" not in by_name
assert by_name["dup.txt"]["score"] == 100.0 and by_name["dup.txt"]["kind"] == "duplicate"
assert by_name["b.txt"]["kind"] == "text" and by_name["b.txt"]["score"] > by_name["c.txt"]["score"]
assert by_name["b.txt"]["score"] > 60
PY
then
  bad "mba-similar text similarity results are wrong"
fi
if python3 -c 'from PIL import Image' 2>/dev/null; then
  python3 - "$sim/data" <<'PY'
import sys
from PIL import Image, ImageDraw
base = sys.argv[1]
im = Image.new("RGB", (96, 96), "white")
d = ImageDraw.Draw(im)
d.rectangle((15, 15, 80, 80), fill="black")
im.save(f"{base}/q.png")
im.resize((64, 64)).save(f"{base}/similar.png")
Image.eval(im, lambda v: 255 - v).save(f"{base}/different.png")
PY
  if ! "$ROOT/bin/mba-similar" --json --min-score 0 "$sim/data/q.png" >"$sim/image.json"; then
    bad "mba-similar image query failed"
  fi
  if ! python3 - "$sim/image.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
by_name = {r["path"].rsplit("/", 1)[-1]: r for r in data["results"]}
assert "q.png" not in by_name
assert by_name["similar.png"]["kind"] == "image"
assert by_name["similar.png"]["score"] > by_name["different.png"]["score"]
PY
  then
    bad "mba-similar image similarity results are wrong"
  fi
else
  printf '  Python PIL not installed, skipping image similarity check\n'
fi
rm -rf -- "$sim"

# ---------------------------------------------------------------------------
section "installer dry run"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"; if [[ -n "$hw" ]]; then rm -rf -- "$hw"; fi; if [[ -n "$pw" ]]; then rm -rf -- "$pw"; fi' EXIT INT TERM

mkdir -p "$tmp/home/.local/bin" "$tmp/bin"
printf '#!/bin/sh\necho "sudo was called during a dry run" >&2\nexit 99\n' >"$tmp/bin/sudo"
chmod +x "$tmp/bin/sudo"
# Pretend the LightDM locker command is installed so step 70 takes its
# light-locker branch even on a CI box without light-locker.
printf '#!/bin/sh\nexit 0\n' >"$tmp/bin/light-locker-command"
chmod +x "$tmp/bin/light-locker-command"
# Pretend the repo helpers are installed in the temporary HOME so the
# mba-rofi shortcut branch is exercised without writing the real HOME.
printf '#!/bin/sh\nexit 0\n' >"$tmp/home/.local/bin/mba-rofi"
chmod +x "$tmp/home/.local/bin/mba-rofi"
printf '#!/bin/sh\nexit 0\n' >"$tmp/home/.local/bin/mba-power"
chmod +x "$tmp/home/.local/bin/mba-power"
printf '#!/bin/sh\nexit 0\n' >"$tmp/home/.local/bin/mba-window"
chmod +x "$tmp/home/.local/bin/mba-window"
# Pretend clipman is installed so step 70 exercises its config branch.
printf '#!/bin/sh\nexit 0\n' >"$tmp/bin/xfce4-clipman"
chmod +x "$tmp/bin/xfce4-clipman"

if ! PATH="$tmp/bin:$PATH" HOME="$tmp/home" \
  bash "$ROOT/install.sh" --dry-run >"$tmp/plan.log" 2>&1; then
  cat "$tmp/plan.log"
  bad "dry run exited non-zero"
fi

if ! grep -q 'Dry run complete' "$tmp/plan.log"; then
  cat "$tmp/plan.log"
  bad "dry run did not reach its summary"
fi

if ! grep -q '\[plan\]' "$tmp/plan.log"; then
  cat "$tmp/plan.log"
  bad "dry run printed no planned actions"
fi

if ! grep -q 'mba12-lid-guard' "$tmp/plan.log"; then
  bad "dry run does not install the lid-wake guard"
fi
if ! grep -q 'mba12-lid-wake.service' "$tmp/plan.log"; then
  bad "dry run does not install the LID0 wake-disable service"
fi
if ! grep -q 'mba12-power.service' "$tmp/plan.log"; then
  bad "dry run does not install the power-profile service"
fi
if ! grep -q 'mba12-lid-ac' "$tmp/plan.log"; then
  bad "dry run does not install the AC-unplug lid helper"
fi
if ! grep -q '49-mba12-power.rules' "$tmp/plan.log"; then
  bad "dry run does not install the suspend polkit rule"
fi
if ! grep -Eq 'write /etc/apt/sources.list.d/sublime-text.sources|unchanged: /etc/apt/sources.list.d/sublime-text.sources' "$tmp/plan.log"; then
  bad "dry run does not configure the Sublime HQ apt source"
fi
if ! grep -q 'xfce4-screensaver.desktop' "$tmp/plan.log"; then
  bad "dry run does not disable the stock xfce4-screensaver autostart"
fi
if ! grep -q 'mba12-display-wake.desktop' "$tmp/plan.log"; then
  bad "dry run does not install the display-wake autostart"
fi
if ! grep -Eq 'LockCommand = light-locker-command -l|unchanged: xfce4-session /general/LockCommand' "$tmp/plan.log"; then
  bad "dry run does not point LockCommand at light-locker"
fi
if ! grep -Eq 'xfconf: xfce4-keyboard-shortcuts /commands/custom/<Super>Tab =|unchanged: xfce4-keyboard-shortcuts /commands/custom/<Super>Tab' "$tmp/plan.log"; then
  bad "dry run does not configure Super+Tab"
fi
if ! grep -Eq 'xfconf: xfce4-keyboard-shortcuts /commands/custom/<Super>space =|unchanged: xfce4-keyboard-shortcuts /commands/custom/<Super>space' "$tmp/plan.log"; then
  bad "dry run does not configure Super+Space"
fi
if ! grep -Eq 'xfconf: xfce4-keyboard-shortcuts /commands/custom/<Super><Shift>P =|unchanged: xfce4-keyboard-shortcuts /commands/custom/<Super><Shift>P' "$tmp/plan.log"; then
  bad "dry run does not configure Super+Shift+P"
fi
if ! grep -Eq 'xfconf: xfce4-keyboard-shortcuts /commands/custom/<Super>Up =|unchanged: xfce4-keyboard-shortcuts /commands/custom/<Super>Up' "$tmp/plan.log"; then
  bad "dry run does not configure Super+Up"
fi
if ! grep -Eq 'xfconf: xfwm4 /general/button_layout =|unchanged: xfwm4 /general/button_layout' "$tmp/plan.log"; then
  bad "dry run does not configure the window button layout"
fi
if ! grep -q 'Mint-Y-Aqua-Mac' "$tmp/plan.log"; then
  bad "dry run does not configure the macOS-style window button theme"
fi
if ! grep -Eq 'xfce4-power-manager /xfce4-power-manager/show-panel-label =|unchanged: xfce4-power-manager /xfce4-power-manager/show-panel-label' "$tmp/plan.log"; then
  bad "dry run does not configure the panel battery label"
fi
if ! grep -q 'org.freedesktop.login1.suspend-multiple-sessions' "$ROOT/scripts/50-power.sh"; then
  bad "polkit rule does not cover suspend-multiple-sessions"
fi
if ! grep -q 'org.freedesktop.login1.suspend-ignore-inhibit' "$ROOT/scripts/50-power.sh"; then
  bad "polkit rule does not cover suspend-ignore-inhibit"
fi
if ! grep -Eq 'xfce4-power-manager /xfce4-power-manager/network-manager-sleep =|unchanged: xfce4-power-manager /xfce4-power-manager/network-manager-sleep' "$tmp/plan.log"; then
  bad "dry run does not disable the redundant NetworkManager sleep call"
fi
if ! grep -q 'mba12-clipman.desktop' "$tmp/plan.log"; then
  bad "dry run does not install the clipboard history autostart"
fi
if ! grep -Eq 'remove notification-plugin from panel|panel notification bell already removed' "$tmp/plan.log"; then
  bad "dry run does not handle the panel notification bell"
fi
if ! grep -q 'nvidia-prime.desktop' "$tmp/plan.log" || ! grep -q 'xscreensaver.desktop' "$tmp/plan.log"; then
  bad "dry run does not hide irrelevant autostart entries"
fi
if ! grep -q 'gammastep' "$tmp/plan.log"; then
  bad "dry run does not handle gammastep user units"
fi
if ! grep -q 'thermald.service.d/10-mba12.conf' "$tmp/plan.log"; then
  bad "dry run does not install the thermald polling drop-in"
fi
if ! grep -Eq 'ModemManager|mask and stop ModemManager' "$tmp/plan.log"; then
  bad "dry run does not handle ModemManager"
fi
if ! grep -q 'MBA12_CARE_INTERVAL:-300' "$ROOT/bin/mba-battery"; then
  bad "battery care interval is not 300s"
fi
if ! grep -Eq 'xfce4-keyboard-shortcuts /commands/custom/<Super><Shift>V =|unchanged: xfce4-keyboard-shortcuts /commands/custom/<Super><Shift>V' "$tmp/plan.log"; then
  bad "dry run does not configure the clipboard history shortcut"
fi

if [[ -n "$(find "$tmp/home" -mindepth 1 \
  ! -path "$tmp/home/.local" \
  ! -path "$tmp/home/.local/bin" \
  ! -path "$tmp/home/.local/bin/mba-rofi" \
  ! -path "$tmp/home/.local/bin/mba-power" \
  ! -path "$tmp/home/.local/bin/mba-window" \
  -print -quit)" ]]; then
  find "$tmp/home"
  bad "dry run wrote into HOME"
fi

# ---------------------------------------------------------------------------
section "targeted dry runs"
for only in wifi ime "power,dotfiles" display xorg desktop; do
  if ! PATH="$tmp/bin:$PATH" HOME="$tmp/home" \
    bash "$ROOT/install.sh" --dry-run --only "$only" >/dev/null 2>&1; then
    bad "dry run --only $only failed"
  fi
done

if ! bash "$ROOT/install.sh" --list >/dev/null; then
  bad "--list failed"
fi

# ---------------------------------------------------------------------------
section "verification script"
if ! bash "$ROOT/scripts/90-verify.sh" >/dev/null 2>&1; then
  bad "90-verify.sh exits non-zero without MBA_STRICT"
fi

# ---------------------------------------------------------------------------
section "dotfiles apply into a temporary HOME"
home2="$tmp/dotfiles-home"
mkdir -p "$home2"
printf 'pre-existing rc\n' >"$home2/.bashrc"

if ! HOME="$home2" DRY_RUN=0 bash "$ROOT/scripts/60-dotfiles.sh" >"$tmp/dotfiles.log" 2>&1; then
  cat "$tmp/dotfiles.log"
  bad "dotfiles step failed in a temporary HOME"
fi

for f in .bashrc .bash_aliases .inputrc .gitconfig .tmux.conf .vimrc .profile .face; do
  [[ -L "$home2/$f" ]] || bad "missing symlink: $f"
done
[[ -x "$home2/.local/bin/kbd-backlight" ]] || bad "helper not installed: kbd-backlight"
[[ -x "$home2/.local/bin/kbd-backlight-idle" ]] || bad "helper not installed: kbd-backlight-idle"
[[ -x "$home2/.local/bin/night-light" ]] || bad "helper not installed: night-light"
[[ -x "$home2/.local/bin/mba-config" ]] || bad "helper not installed: mba-config"
[[ -x "$home2/.local/bin/mba-volume" ]] || bad "helper not installed: mba-volume"
[[ -x "$home2/.local/bin/mba-osd" ]] || bad "helper not installed: mba-osd"
[[ -x "$home2/.local/bin/mba-bright" ]] || bad "helper not installed: mba-bright"
[[ -x "$home2/.local/bin/mba-rofi" ]] || bad "helper not installed: mba-rofi"
[[ -x "$home2/.local/bin/mba-rofi-keys" ]] || bad "helper not installed: mba-rofi-keys"
[[ -x "$home2/.local/bin/mba-power" ]] || bad "helper not installed: mba-power"
[[ -x "$home2/.local/bin/mba-battery" ]] || bad "helper not installed: mba-battery"
[[ -x "$home2/.local/bin/mba-display-wake" ]] || bad "helper not installed: mba-display-wake"
[[ -x "$home2/.local/bin/mba-copy-path" ]] || bad "helper not installed: mba-copy-path"
[[ -L "$home2/.config/Thunar/uca.xml" ]] || bad "missing symlink: .config/Thunar/uca.xml"
[[ -L "$home2/.config/rofi/config.rasi" ]] || bad "missing symlink: .config/rofi/config.rasi"
[[ -L "$home2/.config/rofi/macos.rasi" ]] || bad "missing symlink: .config/rofi/macos.rasi"

# The fallback avatar must stay a circular, transparent-cornered SVG: the
# dialog crops a circle out of it, so a square canvas would show corners.
if python3 -c 'import gi; gi.require_version("GdkPixbuf", "2.0")' 2>/dev/null; then
  if ! python3 - "$ROOT/dotfiles/.face" <<'PY'
import sys

import gi

gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf

pixbuf = GdkPixbuf.Pixbuf.new_from_file_at_scale(sys.argv[1], 80, 80, False)
if pixbuf.get_width() != 80 or not pixbuf.get_has_alpha():
    sys.exit("not an 80x80 RGBA avatar")
alpha = pixbuf.get_pixels()[3]
if alpha != 0:
    sys.exit("corner pixel is not transparent, so the canvas is not circular")
PY
  then
    bad "dotfiles/.face is not a circular avatar"
  fi
fi
[[ -L "$home2/.local/share/applications/lightdm-settings.desktop" ]] || bad "missing symlink: .local/share/applications/lightdm-settings.desktop"
[[ -f "$home2/.local/share/icons/hicolor/scalable/apps/mba12-apple.svg" ]] || bad "missing icon: .local/share/icons/hicolor/scalable/apps/mba12-apple.svg"
grep -q -- "--disable-internal-agent" "$home2/.local/share/applications/lightdm-settings.desktop" || bad "Login Window override does not use the GUI polkit agent"

# The pre-existing file must be preserved in a timestamped backup.
if ! compgen -G "$home2/.dotfiles-backup-*/.bashrc" >/dev/null; then
  bad "pre-existing .bashrc was not backed up"
fi

# Re-running must be idempotent.
if ! HOME="$home2" DRY_RUN=0 bash "$ROOT/scripts/60-dotfiles.sh" >"$tmp/dotfiles2.log" 2>&1; then
  cat "$tmp/dotfiles2.log"
  bad "second dotfiles run failed"
fi
if ! grep -q 'already linked' "$tmp/dotfiles2.log"; then
  cat "$tmp/dotfiles2.log"
  bad "dotfiles step is not idempotent"
fi

# ---------------------------------------------------------------------------
section "status command"
if ! HOME="$tmp/home" bash "$ROOT/bin/mba-config" status >/dev/null; then
  bad "mba-config status failed"
fi

# ---------------------------------------------------------------------------
printf '\n'
if ((fail == 0)); then
  printf 'All tests passed.\n'
else
  printf 'Tests failed.\n'
  exit 1
fi
