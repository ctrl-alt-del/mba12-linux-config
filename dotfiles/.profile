# ~/.profile - managed by mba12-linux-config.
# shellcheck shell=sh

# OpenCode v2 CLI (native install).  Added before the ~/.local/bin block so
# user-local shims still take precedence; .bashrc repeats this for terminals.
if [ -d "$HOME/.opencode/bin" ]; then
  PATH="$HOME/.opencode/bin:$PATH"
  export PATH
fi

if [ -d "$HOME/.local/bin" ]; then
  PATH="$HOME/.local/bin:$PATH"
  export PATH
fi

if [ -n "${BASH_VERSION:-}" ] && [ -f "$HOME/.bashrc" ]; then
  . "$HOME/.bashrc"
fi
