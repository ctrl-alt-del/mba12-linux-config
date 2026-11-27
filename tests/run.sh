#!/usr/bin/env bash
# tests/run.sh - offline checks for the repo. Nothing here modifies the
# system: the installer is exercised in dry-run mode with a throw-away HOME
# and a sudo shim that fails loudly if dry run ever tries to escalate.

set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
hw=""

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
  mapfile -t scripts < <(find "$ROOT/scripts" "$ROOT/lib" "$ROOT/bin" -type f | sort)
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
if ! "$ROOT/bin/mba-rofi" --help >/dev/null; then
  bad "bin/mba-rofi --help failed"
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
section "installer dry run"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"; if [[ -n "$hw" ]]; then rm -rf -- "$hw"; fi' EXIT INT TERM

mkdir -p "$tmp/home" "$tmp/bin"
printf '#!/bin/sh\necho "sudo was called during a dry run" >&2\nexit 99\n' >"$tmp/bin/sudo"
chmod +x "$tmp/bin/sudo"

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

if [[ -n "$(find "$tmp/home" -mindepth 1 -print -quit)" ]]; then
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

for f in .bashrc .bash_aliases .inputrc .gitconfig .tmux.conf .vimrc .profile; do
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
[[ -L "$home2/.config/rofi/config.rasi" ]] || bad "missing symlink: .config/rofi/config.rasi"
[[ -L "$home2/.config/rofi/macos.rasi" ]] || bad "missing symlink: .config/rofi/macos.rasi"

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
