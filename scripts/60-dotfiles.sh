#!/usr/bin/env bash
# 60-dotfiles.sh - symlink the repo's dotfiles into $HOME and expose the
# helper scripts on PATH. Existing files are moved to a timestamped backup
# directory first; nothing is deleted.

set -euo pipefail
# shellcheck source=../lib/common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"

step "60 | Dotfiles and helpers"

src="$MBA_REPO_ROOT/dotfiles"
if [[ ! -d "$src" ]]; then
  warn "no dotfiles directory in repo; skipping"
  exit 0
fi

while IFS= read -r file; do
  rel="${file#"$src"/}"
  dest="$HOME/$rel"

  if [[ -L "$dest" && "$(readlink -f -- "$dest")" == "$file" ]]; then
    ok "already linked: ~/$rel"
    continue
  fi

  if ((DRY_RUN)); then
    if [[ -e "$dest" || -L "$dest" ]]; then
      plan "back up ~/$rel and link it to dotfiles/$rel"
    else
      plan "link ~/$rel -> dotfiles/$rel"
    fi
    continue
  fi

  if [[ -e "$dest" || -L "$dest" ]]; then
    mkdir -p -- "$MBA_DOTFILE_BACKUP/$(dirname -- "$rel")"
    mv -- "$dest" "$MBA_DOTFILE_BACKUP/$rel"
    own_for_user "$MBA_DOTFILE_BACKUP" "$MBA_DOTFILE_BACKUP/$rel"
    info "backup: ~/$rel -> $MBA_DOTFILE_BACKUP/$rel"
  fi

  mkdir -p -- "$(dirname -- "$dest")"
  ln -s -- "$file" "$dest"
  own_for_user "$(dirname -- "$dest")" "$dest"
  ok "linked: ~/$rel"
done < <(find "$src" -type f | sort)

# Helpers: ~/.local/bin is on PATH through the managed .profile/.bashrc.
bin="$MBA_REPO_ROOT/bin"
if [[ -d "$bin" ]]; then
  if ((DRY_RUN)); then
    for h in "$bin"/*; do
      plan "install helper ~/.local/bin/$(basename -- "$h")"
    done
  else
    mkdir -p -- "$HOME/.local/bin"
    own_for_user "$HOME/.local/bin"
    for h in "$bin"/*; do
      name="$(basename -- "$h")"
      dest="$HOME/.local/bin/$name"
      chmod 0755 -- "$h"
      if [[ -e "$dest" && ! -L "$dest" ]]; then
        mkdir -p -- "$MBA_DOTFILE_BACKUP/.local/bin"
        mv -- "$dest" "$MBA_DOTFILE_BACKUP/.local/bin/$name"
        own_for_user "$MBA_DOTFILE_BACKUP/.local/bin" "$MBA_DOTFILE_BACKUP/.local/bin/$name"
        info "backup: ~/.local/bin/$name"
      fi
      ln -sfn -- "$h" "$dest"
      own_for_user "$dest"
      ok "helper: ~/.local/bin/$name"
    done
  fi
fi

info "edit ~/.gitconfig and set user.name / user.email"
